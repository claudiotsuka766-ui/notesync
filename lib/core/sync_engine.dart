import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import 'local_store.dart';

/// Resultado de um envio condicional para a nuvem.
class PutOutcome {
  final bool ok;
  final SyncRecord? current; // versão da nuvem, quando houve conflito
  const PutOutcome.ok()
      : ok = true,
        current = null;
  const PutOutcome.conflict(this.current) : ok = false;
}

/// Nuvem abstrata: Firestore no aplicativo, memória nos testes.
abstract class RemoteStore {
  /// Lista de registros alterados; a primeira emissão traz todos.
  Stream<List<SyncRecord>> watch(String collection);

  /// Grava [r] somente se a versão na nuvem ainda for [expectedBase]
  /// (null = o registro ainda não existe). Evita sobrescrever o trabalho
  /// feito em outro aparelho.
  Future<PutOutcome> putIfBase(SyncRecord r, int? expectedBase);
}

/// Erro de envio que não adianta repetir (ex.: página grande demais).
class PermanentSyncError implements Exception {
  final String message;
  PermanentSyncError(this.message);
  @override
  String toString() => message;
}

enum SyncState { idle, syncing, synced, offline, error }

typedef DataMerger = Map<String, dynamic> Function(
  Map<String, dynamic> local,
  int localUpdatedAt,
  Map<String, dynamic> remote,
  int remoteUpdatedAt,
);

/// Motor de sincronização bidirecional:
/// - recebe mudanças em tempo real da nuvem;
/// - envia alterações locais com controle de versão;
/// - quando dois aparelhos editam a mesma página, guarda as duas versões.
class SyncEngine extends ChangeNotifier {
  final LocalStore local;
  final RemoteStore remote;
  final String deviceId;
  final Map<String, DataMerger> mergers;
  final Duration pushDelay;
  final Duration retryDelay;

  SyncEngine({
    required this.local,
    required this.remote,
    required this.deviceId,
    this.mergers = const {},
    this.pushDelay = const Duration(milliseconds: 800),
    this.retryDelay = const Duration(seconds: 20),
  });

  SyncState state = SyncState.idle;
  String? message;
  DateTime? lastSync;
  int conflictsResolved = 0;

  final List<StreamSubscription<List<SyncRecord>>> _subs = [];
  final Set<String> _ready = {};
  final Set<String> _blocked = {}; // registros com erro permanente
  Timer? _pushTimer;
  Timer? _retryTimer;
  bool _pushing = false;
  bool _pushAgain = false;
  bool _running = false;
  static const _eq = DeepCollectionEquality();

  bool get running => _running;

  void start() {
    if (_running) return;
    _running = true;
    _setState(SyncState.syncing);
    for (final c in LocalStore.collections) {
      _subs.add(remote.watch(c).listen(
        (recs) {
          for (final r in recs) {
            _resolve(r);
          }
          _ready.add(c);
          _schedulePush(immediate: true);
        },
        onError: (Object e) => _setState(SyncState.error, _describe(e)),
      ));
    }
    local.addListener(_onLocalChange);
  }

  Future<void> stop() async {
    _running = false;
    local.removeListener(_onLocalChange);
    _pushTimer?.cancel();
    _retryTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _ready.clear();
    _setState(SyncState.idle);
  }

  /// Envia tudo que estiver pendente agora e aguarda.
  Future<void> syncNow() async {
    _blocked.clear();
    await _pushPending();
  }

  void _onLocalChange() {
    if (local.dirtyRecords().isNotEmpty) _schedulePush();
  }

  void _schedulePush({bool immediate = false}) {
    if (!_running) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(immediate ? Duration.zero : pushDelay, _pushPending);
  }

  bool get _allReady => LocalStore.collections.every(_ready.contains);

  /// Decide o que fazer com uma versão vinda da nuvem.
  void _resolve(SyncRecord r) {
    final l = local.get(r.collection, r.id);
    if (l == null) {
      local.applyRemote(r);
      return;
    }
    // Exatamente a versão que já temos (inclui o "eco" do próprio envio).
    if (r.updatedAt == l.updatedAt && r.deviceId == l.deviceId) {
      local.markPushed(r.collection, r.id, r.updatedAt);
      return;
    }
    // A nuvem não mudou desde a última sincronização.
    if (r.updatedAt == l.base) return;
    // Versão antiga deste mesmo aparelho (envio cuja confirmação se perdeu).
    if (r.deviceId == deviceId && r.updatedAt < l.updatedAt) {
      local.rebase(r.collection, r.id, base: r.updatedAt);
      return;
    }
    if (!l.dirty) {
      local.applyRemote(r);
      return;
    }
    // Os dois lados mudaram.
    if (l.deleted == r.deleted && _eq.equals(l.data, r.data)) {
      local.applyRemote(r);
      return;
    }
    conflictsResolved++;
    if (r.deleted && !l.deleted) {
      // Apagado lá, editado aqui: a edição vence.
      local.rebase(r.collection, r.id, base: r.updatedAt);
      return;
    }
    if (l.deleted && !r.deleted) {
      // Apagado aqui, editado lá: recupera a versão editada.
      local.applyRemote(r);
      return;
    }
    final merger = mergers[r.collection];
    if (merger != null) {
      final merged = merger(l.data, l.updatedAt, r.data, r.updatedAt);
      if (_eq.equals(merged, r.data)) {
        local.applyRemote(r);
      } else {
        local.rebase(r.collection, r.id, base: r.updatedAt, data: merged);
      }
      return;
    }
    // Páginas: guarda a versão deste aparelho como cópia e aceita a da nuvem.
    local.createConflictCopy(l);
    local.applyRemote(r);
  }

  Future<void> _pushPending() async {
    if (!_running || !_allReady) return;
    if (_pushing) {
      _pushAgain = true;
      return;
    }
    _pushing = true;
    _retryTimer?.cancel();
    try {
      do {
        _pushAgain = false;
        final pending = local
            .dirtyRecords()
            .where((r) => !_blocked.contains('${r.collection}/${r.id}'))
            .toList();
        if (pending.isEmpty) break;
        _setState(SyncState.syncing);
        for (final rec in pending) {
          if (!_running) return;
          final version = rec.updatedAt;
          final snapshot = rec.toSync();
          try {
            final out = await remote.putIfBase(snapshot, rec.base == 0 ? null : rec.base);
            if (out.ok) {
              local.markPushed(rec.collection, rec.id, version);
            } else if (out.current != null) {
              _resolve(out.current!);
              _pushAgain = true;
            }
          } on PermanentSyncError catch (e) {
            _blocked.add('${rec.collection}/${rec.id}');
            message = e.message;
          }
        }
      } while (_pushAgain && _running);
      lastSync = DateTime.now();
      if (_blocked.isEmpty) {
        _setState(SyncState.synced);
      } else {
        _setState(SyncState.error, message);
      }
    } catch (e) {
      _setState(SyncState.offline, _describe(e));
      _retryTimer = Timer(retryDelay, _pushPending);
    } finally {
      _pushing = false;
    }
  }

  String _describe(Object e) {
    final s = e.toString();
    if (s.contains('permission-denied')) {
      return 'A nuvem recusou o acesso. Verifique as regras do Firestore.';
    }
    if (s.contains('unavailable') || s.contains('network') || s.contains('deadline')) {
      return 'Sem conexão. As alterações ficam guardadas e sobem quando a internet voltar.';
    }
    return s;
  }

  void _setState(SyncState s, [String? msg]) {
    state = s;
    message = msg;
    notifyListeners();
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }
}
