import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:notesync/core/local_store.dart';
import 'package:notesync/core/models.dart';
import 'package:notesync/core/study_models.dart';
import 'package:notesync/core/sync_engine.dart';

/// Nuvem em memória que se comporta como o Firestore para o motor.
class FakeRemote implements RemoteStore {
  final docs = <String, Map<String, SyncRecord>>{for (final c in LocalStore.collections) c: {}};
  final _bus = <String, StreamController<List<SyncRecord>>>{};
  bool online = true;
  bool holdEvents = false; // simula atraso nas notificações em tempo real
  final _held = <SyncRecord>[];

  StreamController<List<SyncRecord>> _c(String col) =>
      _bus.putIfAbsent(col, () => StreamController<List<SyncRecord>>.broadcast());

  @override
  Stream<List<SyncRecord>> watch(String col) {
    late StreamController<List<SyncRecord>> out;
    StreamSubscription<List<SyncRecord>>? sub;
    out = StreamController<List<SyncRecord>>(
      onListen: () {
        out.add(docs[col]!.values.toList());
        sub = _c(col).stream.listen(out.add);
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Future<PutOutcome> putIfBase(SyncRecord r, int? base) async {
    if (!online) throw Exception('unavailable');
    final cur = docs[r.collection]![r.id];
    if (cur != null) {
      final same = cur.updatedAt == r.updatedAt && cur.deviceId == r.deviceId;
      if (!same && cur.updatedAt != base) return PutOutcome.conflict(cur);
    }
    final copy = SyncRecord(
      collection: r.collection,
      id: r.id,
      data: Map<String, dynamic>.from(jsonDecode(jsonEncode(r.data)) as Map),
      updatedAt: r.updatedAt,
      deviceId: r.deviceId,
      deleted: r.deleted,
    );
    docs[r.collection]![r.id] = copy;
    if (holdEvents) {
      _held.add(copy);
    } else {
      _c(r.collection).add([copy]);
    }
    return const PutOutcome.ok();
  }

  void release() {
    holdEvents = false;
    for (final r in _held) {
      _c(r.collection).add([r]);
    }
    _held.clear();
  }
}

class Device {
  final String name;
  late final LocalStore store;
  late final SyncEngine engine;

  Device(this.name, FakeRemote remote) {
    store = LocalStore(MemoryBackend(), name);
    engine = SyncEngine(
      local: store,
      remote: remote,
      deviceId: name,
      mergers: const {'notebooks': mergeNotebookData, 'folders': mergeNewest, 'items': mergeNewest},
      pushDelay: Duration.zero,
      retryDelay: const Duration(hours: 1),
    );
  }

  List<StoredRecord> pages() => store.records('pages').where((r) => !r.deleted).toList();
  String textOf(StoredRecord r) => (r.data['content'] as Map)['text'] as String;

  void writePage(String id, String text, {String nb = 'nb1'}) {
    store.writeLocal('pages', id, {
      'notebookId': nb,
      'order': 1.0,
      'content': PageContent(text: text).toJson(),
    });
  }
}

Future<void> settle() async {
  for (var i = 0; i < 80; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeRemote cloud;
  late Device phone;
  late Device pc;

  setUp(() async {
    cloud = FakeRemote();
    phone = Device('celular', cloud);
    pc = Device('pc', cloud);
    phone.engine.start();
    pc.engine.start();
    await settle();
  });

  tearDown(() async {
    await phone.engine.stop();
    await pc.engine.stop();
  });

  test('página criada no celular aparece no PC', () async {
    phone.store.writeLocal('notebooks', 'nb1', {'title': 'Redes', 'color': 1, 'createdAt': 1});
    phone.writePage('p1', 'Modelo OSI');
    await settle();

    expect(pc.store.get('notebooks', 'nb1')!.data['title'], 'Redes');
    expect(pc.textOf(pc.store.get('pages', 'p1')!), 'Modelo OSI');
    expect(phone.store.dirtyRecords(), isEmpty);
    expect(phone.pages(), hasLength(1), reason: 'o eco do envio não pode gerar cópia');
    expect(phone.engine.state, SyncState.synced);
  });

  test('pastas e atividades sincronizam sem gerar cópias', () async {
    phone.store.writeLocal('folders', 'f1', {'title': 'Cálculo', 'color': 1, 'createdAt': 1});
    phone.store.writeLocal('items', 'i1', {'folderId': 'f1', 'kind': 'activity', 'title': 'Lista 1', 'dueAt': 5, 'createdAt': 1});
    await settle();
    expect(pc.store.get('folders', 'f1')!.data['title'], 'Cálculo');
    expect(pc.store.get('items', 'i1')!.data['title'], 'Lista 1');
    expect(phone.store.records('items').where((r) => !r.deleted), hasLength(1));

    // Edição nos dois aparelhos ao mesmo tempo: vale a mais recente, sem duplicar.
    phone.store.writeLocal('items', 'i1', {'folderId': 'f1', 'kind': 'activity', 'title': 'Lista 1 (celular)', 'dueAt': 5, 'createdAt': 1});
    pc.store.writeLocal('items', 'i1', {'folderId': 'f1', 'kind': 'activity', 'title': 'Lista 1 (PC)', 'dueAt': 5, 'createdAt': 1, 'done': true});
    await settle();
    expect(phone.store.records('items').where((r) => !r.deleted), hasLength(1));
    expect(pc.store.records('items').where((r) => !r.deleted), hasLength(1));
    expect(phone.store.get('items', 'i1')!.data['title'], pc.store.get('items', 'i1')!.data['title']);
  });

  test('edição no PC volta para o celular', () async {
    phone.writePage('p1', 'v1');
    await settle();
    pc.writePage('p1', 'v2 editada no PC');
    await settle();

    expect(phone.textOf(phone.store.get('pages', 'p1')!), 'v2 editada no PC');
    expect(phone.pages(), hasLength(1));
    expect(pc.pages(), hasLength(1));
  });

  test('edição simultânea offline preserva as duas versões', () async {
    phone.writePage('p1', 'original');
    await settle();

    await phone.engine.stop(); // celular sem internet
    phone.writePage('p1', 'versão do celular');
    pc.writePage('p1', 'versão do PC');
    await settle();

    phone.engine.start(); // internet voltou
    await settle();

    for (final d in [phone, pc]) {
      final texts = d.pages().map(d.textOf).toSet();
      expect(texts, {'versão do PC', 'versão do celular'}, reason: d.name);
      final copy = d.pages().singleWhere((r) => r.data['conflictOf'] != null);
      expect(copy.data['conflictOf'], 'p1');
      expect(d.textOf(copy), 'versão do celular');
    }
  });

  test('conflito detectado no envio (notificação atrasada)', () async {
    phone.writePage('p1', 'original');
    await settle();

    cloud.holdEvents = true;
    pc.writePage('p1', 'PC primeiro');
    await settle();
    phone.writePage('p1', 'celular depois');
    await settle();
    cloud.release();
    await settle();

    for (final d in [phone, pc]) {
      expect(d.pages().map(d.textOf).toSet(), {'PC primeiro', 'celular depois'}, reason: d.name);
    }
  });

  test('apagar num aparelho e editar no outro mantém a edição', () async {
    phone.writePage('p1', 'original');
    await settle();

    await phone.engine.stop();
    final r = phone.store.get('pages', 'p1')!;
    phone.store.writeLocal('pages', 'p1', Map<String, dynamic>.from(r.data), deleted: true);
    pc.writePage('p1', 'editada no PC');
    await settle();
    phone.engine.start();
    await settle();

    expect(phone.store.get('pages', 'p1')!.deleted, isFalse);
    expect(phone.textOf(phone.store.get('pages', 'p1')!), 'editada no PC');
  });

  test('exclusão se propaga', () async {
    phone.writePage('p1', 'x');
    await settle();
    final r = pc.store.get('pages', 'p1')!;
    pc.store.writeLocal('pages', 'p1', Map<String, dynamic>.from(r.data), deleted: true);
    await settle();
    expect(phone.store.get('pages', 'p1')!.deleted, isTrue);
  });

  test('senha definida offline não se perde com renomeação no outro aparelho', () async {
    phone.store.writeLocal('notebooks', 'nb1', {'title': 'Antigo', 'color': 1, 'createdAt': 1});
    await settle();

    await phone.engine.stop();
    final d = phone.store.get('notebooks', 'nb1')!.data;
    phone.store.writeLocal('notebooks', 'nb1', {
      ...d,
      'lock': {'salt': 's', 'it': 1, 'check': 'c'},
      'lockAt': 50,
    });
    await settle();
    final d2 = pc.store.get('notebooks', 'nb1')!.data;
    pc.store.writeLocal('notebooks', 'nb1', {...d2, 'title': 'Novo nome'});
    await settle();
    phone.engine.start();
    await settle();

    for (final dev in [phone, pc]) {
      final data = dev.store.get('notebooks', 'nb1')!.data;
      expect(data['lock'], isNotNull, reason: dev.name);
      expect(data['lockAt'], 50, reason: dev.name);
    }
    expect(phone.store.get('notebooks', 'nb1')!.data, pc.store.get('notebooks', 'nb1')!.data);
  });

  test('sem internet guarda e envia depois', () async {
    cloud.online = false;
    phone.writePage('p1', 'escrito no ônibus');
    await settle();
    expect(phone.engine.state, SyncState.offline);
    expect(phone.store.dirtyRecords(), hasLength(1));
    expect(pc.store.get('pages', 'p1'), isNull);

    cloud.online = true;
    await phone.engine.syncNow();
    await settle();
    expect(pc.textOf(pc.store.get('pages', 'p1')!), 'escrito no ônibus');
    expect(phone.store.dirtyRecords(), isEmpty);
  });

  test('dados locais sobrevivem a reabrir o aplicativo', () async {
    final backend = MemoryBackend();
    final s1 = LocalStore(backend, 'x');
    s1.writeLocal('pages', 'p9', {'notebookId': 'n', 'order': 1.0, 'content': PageContent(text: 'oi').toJson()});
    await s1.flush();
    final s2 = LocalStore(backend, 'x');
    await s2.load();
    expect(s2.get('pages', 'p9')!.dirty, isTrue);
    expect((s2.get('pages', 'p9')!.data['content'] as Map)['text'], 'oi');
  });
}
