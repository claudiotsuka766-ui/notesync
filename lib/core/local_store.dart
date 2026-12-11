import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

/// Versão de um registro trocada com a nuvem.
class SyncRecord {
  final String collection;
  final String id;
  final Map<String, dynamic> data;
  final int updatedAt;
  final String deviceId;
  final bool deleted;

  const SyncRecord({
    required this.collection,
    required this.id,
    required this.data,
    required this.updatedAt,
    required this.deviceId,
    this.deleted = false,
  });
}

/// Registro guardado no aparelho, com o estado de sincronização.
class StoredRecord {
  final String collection;
  final String id;
  Map<String, dynamic> data;
  int updatedAt;
  String deviceId;
  bool deleted;

  /// Há alterações locais ainda não confirmadas na nuvem.
  bool dirty;

  /// Versão da nuvem sobre a qual a cópia local foi construída.
  int base;

  StoredRecord({
    required this.collection,
    required this.id,
    required this.data,
    required this.updatedAt,
    required this.deviceId,
    this.deleted = false,
    this.dirty = false,
    this.base = 0,
  });

  SyncRecord toSync() => SyncRecord(
        collection: collection,
        id: id,
        data: data,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deleted: deleted,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'data': data,
        'u': updatedAt,
        'd': deviceId,
        if (deleted) 'x': true,
        if (dirty) 'dirty': true,
        'b': base,
      };

  factory StoredRecord.fromJson(String collection, Map<String, dynamic> j) => StoredRecord(
        collection: collection,
        id: j['id'] as String,
        data: Map<String, dynamic>.from(j['data'] as Map),
        updatedAt: (j['u'] as num).toInt(),
        deviceId: j['d'] as String? ?? '',
        deleted: j['x'] == true,
        dirty: j['dirty'] == true,
        base: (j['b'] as num?)?.toInt() ?? 0,
      );
}

abstract class StoreBackend {
  Future<String?> read();
  Future<void> write(String contents);
}

class MemoryBackend implements StoreBackend {
  String? contents;
  @override
  Future<String?> read() async => contents;
  @override
  Future<void> write(String c) async => contents = c;
}

/// Grava em arquivo de forma atômica (arquivo temporário + renomear),
/// para não corromper os cadernos se o aparelho desligar no meio.
class FileBackend implements StoreBackend {
  final File file;
  FileBackend(this.file);

  @override
  Future<String?> read() async {
    if (await file.exists()) return file.readAsString();
    final bak = File('${file.path}.bak');
    if (await bak.exists()) return bak.readAsString();
    return null;
  }

  @override
  Future<void> write(String contents) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(contents, flush: true);
    if (await file.exists()) {
      await file.copy('${file.path}.bak');
    }
    await tmp.rename(file.path);
  }
}

/// Banco local (offline-first). Toda alteração fica aqui primeiro;
/// a nuvem é atualizada depois pelo SyncEngine.
class LocalStore extends ChangeNotifier {
  static const collections = ['notebooks', 'pages', 'folders', 'items'];

  final StoreBackend backend;
  final String deviceId;
  final int Function() clock;
  final Map<String, Map<String, StoredRecord>> _data = {
    for (final c in collections) c: <String, StoredRecord>{},
  };
  Timer? _saveTimer;
  Future<void>? _saving;
  bool _disposed = false;

  LocalStore(this.backend, this.deviceId, {int Function()? clock})
      : clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  Future<void> load() async {
    final raw = await backend.read();
    if (raw == null || raw.isEmpty) return;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    for (final c in collections) {
      final list = (j[c] as List?) ?? const [];
      for (final item in list) {
        final r = StoredRecord.fromJson(c, Map<String, dynamic>.from(item as Map));
        _data[c]![r.id] = r;
      }
    }
  }

  Iterable<StoredRecord> records(String c) => _data[c]!.values;
  StoredRecord? get(String c, String id) => _data[c]![id];
  bool get isEmpty => _data.values.every((m) => m.isEmpty);
  List<StoredRecord> dirtyRecords() => [
        for (final c in collections)
          for (final r in _data[c]!.values)
            if (r.dirty) r,
      ];

  int _stamp(int previous) => math.max(clock(), previous + 1);

  /// Alteração feita neste aparelho.
  StoredRecord writeLocal(String c, String id, Map<String, dynamic> data, {bool deleted = false}) {
    final existing = _data[c]![id];
    if (existing == null) {
      final r = StoredRecord(
        collection: c,
        id: id,
        data: data,
        updatedAt: _stamp(0),
        deviceId: deviceId,
        deleted: deleted,
        dirty: true,
      );
      _data[c]![id] = r;
      _changed();
      return r;
    }
    existing
      ..data = data
      ..updatedAt = _stamp(existing.updatedAt)
      ..deviceId = deviceId
      ..deleted = deleted
      ..dirty = true;
    _changed();
    return existing;
  }

  /// Versão vinda da nuvem substitui a local.
  void applyRemote(SyncRecord r) {
    final existing = _data[r.collection]![r.id];
    if (existing == null) {
      _data[r.collection]![r.id] = StoredRecord(
        collection: r.collection,
        id: r.id,
        data: Map<String, dynamic>.from(r.data),
        updatedAt: r.updatedAt,
        deviceId: r.deviceId,
        deleted: r.deleted,
        base: r.updatedAt,
      );
    } else {
      existing
        ..data = Map<String, dynamic>.from(r.data)
        ..updatedAt = r.updatedAt
        ..deviceId = r.deviceId
        ..deleted = r.deleted
        ..dirty = false
        ..base = r.updatedAt;
    }
    _changed();
  }

  /// A nuvem confirmou a versão [version].
  void markPushed(String c, String id, int version) {
    final r = _data[c]![id];
    if (r == null) return;
    r.base = version;
    if (r.updatedAt == version) r.dirty = false;
    _changed(notify: false);
  }

  /// Mantém a alteração local, mas passa a considerá-la feita sobre a
  /// versão [base] da nuvem. Com [data], substitui o conteúdo (mesclagem).
  void rebase(String c, String id, {required int base, Map<String, dynamic>? data, bool? deleted}) {
    final r = _data[c]![id];
    if (r == null) return;
    r.base = base;
    if (data != null) r.data = data;
    if (deleted != null) r.deleted = deleted;
    r.updatedAt = _stamp(math.max(r.updatedAt, base));
    r.deviceId = deviceId;
    r.dirty = true;
    _changed();
  }

  /// Guarda a versão local como página separada quando dois aparelhos
  /// alteraram a mesma página ao mesmo tempo. Nada se perde.
  String createConflictCopy(StoredRecord original) {
    final id = const Uuid().v4();
    final data = Map<String, dynamic>.from(original.data)..['conflictOf'] = original.id;
    writeLocal(original.collection, id, data);
    return id;
  }

  /// Copia registros de outro banco (por exemplo, do uso sem conta para
  /// a conta recém-conectada). Tudo é marcado para envio à nuvem.
  void importFrom(LocalStore other) {
    for (final c in collections) {
      for (final r in other.records(c)) {
        if (r.deleted) continue;
        _data[c]![r.id] = StoredRecord(
          collection: c,
          id: r.id,
          data: Map<String, dynamic>.from(r.data),
          updatedAt: _stamp(r.updatedAt),
          deviceId: deviceId,
          dirty: true,
        );
      }
    }
    _changed();
  }

  void clearAll() {
    for (final m in _data.values) {
      m.clear();
    }
    _changed();
  }

  void _changed({bool notify = true}) {
    _scheduleSave();
    if (notify && !_disposed) notifyListeners();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () => flush());
  }

  String _serialize() => jsonEncode({
        'v': 2,
        for (final c in collections) c: [for (final r in _data[c]!.values) r.toJson()],
      });

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    while (_saving != null) {
      await _saving;
    }
    final f = backend.write(_serialize());
    _saving = f;
    try {
      await f;
    } finally {
      _saving = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    super.dispose();
  }
}
