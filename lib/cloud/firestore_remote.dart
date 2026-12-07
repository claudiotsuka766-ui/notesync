import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/local_store.dart';
import '../core/sync_engine.dart';

/// Nuvem real: Cloud Firestore, em users/{uid}/{colecao}/{id}.
class FirestoreRemote implements RemoteStore {
  final FirebaseFirestore db;
  final String uid;

  /// Firestore aceita até 1 MiB por documento; deixamos folga.
  static const maxBytes = 900 * 1024;

  FirestoreRemote(this.db, this.uid);

  CollectionReference<Map<String, dynamic>> _col(String c) =>
      db.collection('users').doc(uid).collection(c);

  static SyncRecord _fromDoc(String c, String id, Map<String, dynamic> d) => SyncRecord(
        collection: c,
        id: id,
        data: Map<String, dynamic>.from((d['data'] as Map?) ?? const {}),
        updatedAt: (d['updatedAt'] as num?)?.toInt() ?? 0,
        deviceId: d['deviceId'] as String? ?? '',
        deleted: d['deleted'] == true,
      );

  @override
  Stream<List<SyncRecord>> watch(String collection) {
    return _col(collection).snapshots().map((qs) => [
          for (final ch in qs.docChanges)
            if (ch.type != DocumentChangeType.removed && ch.doc.data() != null)
              _fromDoc(collection, ch.doc.id, ch.doc.data()!),
        ]);
  }

  @override
  Future<PutOutcome> putIfBase(SyncRecord r, int? expectedBase) async {
    final payload = {
      'data': r.data,
      'updatedAt': r.updatedAt,
      'deviceId': r.deviceId,
      'deleted': r.deleted,
      'serverTime': FieldValue.serverTimestamp(),
    };
    final size = utf8.encode(jsonEncode(r.data)).length;
    if (size > maxBytes) {
      throw PermanentSyncError(
        'Uma página passou do limite da nuvem (${(size / 1024).round()} KB). '
        'Divida o conteúdo em mais páginas.',
      );
    }
    final ref = _col(r.collection).doc(r.id);
    return db.runTransaction<PutOutcome>((tx) async {
      final snap = await tx.get(ref);
      final data = snap.data();
      if (snap.exists && data != null) {
        final cur = _fromDoc(r.collection, snap.id, data);
        final sameVersion = cur.updatedAt == r.updatedAt && cur.deviceId == r.deviceId;
        if (!sameVersion && cur.updatedAt != expectedBase) {
          return PutOutcome.conflict(cur);
        }
      }
      tx.set(ref, payload);
      return const PutOutcome.ok();
    }, timeout: const Duration(seconds: 20));
  }
}
