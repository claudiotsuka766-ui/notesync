import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'local_store.dart';
import 'models.dart';
import 'study_models.dart';
import 'vault.dart';

class SaveOutcome {
  final int version;

  /// Preenchido quando outra versão chegou de outro aparelho durante a
  /// edição: o texto deste aparelho foi salvo nesta página-cópia.
  final String? copyId;
  const SaveOutcome(this.version, [this.copyId]);
}

class LockedNotebookException implements Exception {
  @override
  String toString() => 'O caderno está bloqueado. Desbloqueie para continuar.';
}

/// Estado do aplicativo: cadernos, páginas, senhas e preferências.
class AppState extends ChangeNotifier {
  AppState._(this.prefs, this.deviceId, this._backendFor);

  final SharedPreferences prefs;
  final String deviceId;
  final Future<StoreBackend> Function(String namespace) _backendFor;
  static const _uuid = Uuid();

  late LocalStore store;
  String _ns = 'local';
  bool _disposed = false;

  final Map<String, SecretKey> _keyBySalt = {};
  final Set<String> _unlocked = {};
  final Map<String, (int, PageContent)> _cache = {};
  final Set<String> _decrypting = {};
  final Set<String> _stale = {};
  final List<Future<void> Function()> _beforeLock = [];

  static Future<AppState> create(
    SharedPreferences prefs, {
    Future<StoreBackend> Function(String namespace)? backendFor,
  }) async {
    var id = prefs.getString('deviceId');
    if (id == null) {
      id = _uuid.v4();
      await prefs.setString('deviceId', id);
    }
    final s = AppState._(prefs, id, backendFor ?? _fileBackend);
    await s._open('local');
    return s;
  }

  static Future<StoreBackend> _fileBackend(String ns) async {
    final dir = await getApplicationSupportDirectory();
    return FileBackend(File('${dir.path}${Platform.pathSeparator}notesync_$ns.json'));
  }

  Future<void> _open(String ns) async {
    final st = LocalStore(await _backendFor(ns), deviceId);
    await st.load();
    st.addListener(_onStore);
    store = st;
    _ns = ns;
  }

  String get namespace => _ns;

  /// Troca o banco local ao entrar ou sair de uma conta. Na primeira
  /// entrada, os cadernos criados sem conta são levados para a conta.
  Future<void> switchNamespace(String? uid) async {
    final ns = uid == null ? 'local' : 'u_$uid';
    if (ns == _ns) return;
    final old = store;
    final oldNs = _ns;
    await old.flush();
    old.removeListener(_onStore);
    _clearSecrets();
    _cache.clear();
    await _open(ns);
    if (oldNs == 'local' && ns != 'local' && !old.isEmpty) {
      store.importFrom(old);
      old.clearAll();
      await old.flush();
    }
    old.dispose();
    notifyListeners();
  }

  void _onStore() {
    // Se a senha de um caderno aberto mudou em outro aparelho, bloqueia.
    for (final id in _unlocked.toList()) {
      final nb = notebook(id);
      final salt = nb?.lock?.salt;
      if (nb == null || (salt != null && !_keyBySalt.containsKey(salt))) {
        _unlocked.remove(id);
      }
    }
    if (!_disposed) notifyListeners();
  }

  // ---------- Preferências ----------

  bool get stylusOnly => prefs.getBool('stylusOnly') ?? false;
  set stylusOnly(bool v) {
    prefs.setBool('stylusOnly', v);
    notifyListeners();
  }

  bool get pressureEnabled => prefs.getBool('pressure') ?? true;
  set pressureEnabled(bool v) {
    prefs.setBool('pressure', v);
    notifyListeners();
  }

  // ---------- Leitura ----------

  List<NotebookInfo> get notebooks => [
        for (final r in store.records('notebooks'))
          if (!r.deleted) NotebookInfo.fromData(r.id, r.data),
      ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  NotebookInfo? notebook(String id) {
    final r = store.get('notebooks', id);
    if (r == null || r.deleted) return null;
    return NotebookInfo.fromData(id, r.data);
  }

  PageInfo _pageInfo(StoredRecord r) => PageInfo(
        id: r.id,
        notebookId: r.data['notebookId'] as String? ?? '',
        order: (r.data['order'] as num?)?.toDouble() ?? 0,
        updatedAt: r.updatedAt,
        encrypted: r.data['cipher'] is String,
        conflictOf: r.data['conflictOf'] as String?,
      );

  List<PageInfo> pagesOf(String notebookId) => [
        for (final r in store.records('pages'))
          if (!r.deleted && r.data['notebookId'] == notebookId) _pageInfo(r),
      ]..sort((a, b) => a.order.compareTo(b.order));

  PageInfo? page(String id) {
    final r = store.get('pages', id);
    if (r == null || r.deleted) return null;
    return _pageInfo(r);
  }

  int versionOf(String pageId) => store.get('pages', pageId)?.updatedAt ?? 0;
  String? lastEditorOf(String pageId) => store.get('pages', pageId)?.deviceId;

  bool isUnlocked(String notebookId) => _unlocked.contains(notebookId);

  bool canOpen(String notebookId) {
    final nb = notebook(notebookId);
    return nb != null && (!nb.isProtected || isUnlocked(notebookId));
  }

  /// A página foi cifrada com uma senha antiga do caderno.
  bool isStale(String pageId) => _stale.contains(pageId);

  /// Conteúdo pronto para exibir; null enquanto decifra ou se bloqueado.
  PageContent? contentOf(String pageId) {
    final r = store.get('pages', pageId);
    if (r == null || r.deleted) return null;
    final cached = _cache[pageId];
    if (cached != null && cached.$1 == r.updatedAt) return cached.$2;
    final plain = r.data['content'];
    if (plain is Map) {
      final c = PageContent.fromJson(Map<String, dynamic>.from(plain));
      _cache[pageId] = (r.updatedAt, c);
      return c;
    }
    if (r.data['cipher'] is String) _decryptInBackground(r);
    return null;
  }

  SecretKey? _keyFor(Map<String, dynamic> data) {
    final kdf = data['kdf'];
    if (kdf is Map) return _keyBySalt[kdf['salt']];
    return null;
  }

  void _decryptInBackground(StoredRecord r) {
    final nbId = r.data['notebookId'] as String?;
    if (nbId == null || !_unlocked.contains(nbId)) return;
    final key = _keyFor(r.data);
    if (key == null) {
      _stale.add(r.id);
      return;
    }
    final tag = '${r.id}@${r.updatedAt}';
    if (_decrypting.contains(tag)) return;
    _decrypting.add(tag);
    (() async {
      try {
        final j = await Vault.open(r.data['cipher'] as String, key);
        _cache[r.id] = (r.updatedAt, PageContent.fromJson(j));
        _stale.remove(r.id);
      } catch (_) {
        _stale.add(r.id);
      } finally {
        _decrypting.remove(tag);
        if (!_disposed) notifyListeners();
      }
    })();
  }

  /// Carrega o conteúdo, aguardando a decifragem se necessário.
  Future<PageContent?> loadContent(String pageId) async {
    final r = store.get('pages', pageId);
    if (r == null || r.deleted) return null;
    final c = contentOf(pageId);
    if (c != null) return c;
    final cipher = r.data['cipher'];
    final key = _keyFor(r.data);
    if (cipher is! String || key == null) return null;
    try {
      final pc = PageContent.fromJson(await Vault.open(cipher, key));
      _cache[pageId] = (r.updatedAt, pc);
      return pc;
    } catch (_) {
      _stale.add(pageId);
      return null;
    }
  }

  // ---------- Escrita ----------

  Future<Map<String, dynamic>> _pageData(
    String notebookId,
    double order,
    PageContent c, {
    String? conflictOf,
  }) async {
    final base = <String, dynamic>{
      'notebookId': notebookId,
      'order': order,
      if (conflictOf != null) 'conflictOf': conflictOf,
    };
    final lock = notebook(notebookId)?.lock;
    if (lock == null) return {...base, 'content': c.toJson()};
    final key = _keyBySalt[lock.salt];
    if (key == null || !_unlocked.contains(notebookId)) throw LockedNotebookException();
    return {
      ...base,
      'cipher': await Vault.seal(c.toJson(), key),
      'kdf': {'salt': lock.salt, 'it': lock.iterations},
    };
  }

  String createNotebook(String title, int color) {
    final id = _uuid.v4();
    store.writeLocal('notebooks', id, {
      'title': title.trim().isEmpty ? 'Caderno' : title.trim(),
      'color': color,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    return id;
  }

  void updateNotebook(String id, {String? title, int? color}) {
    final r = store.get('notebooks', id);
    if (r == null) return;
    store.writeLocal('notebooks', id, {
      ...r.data,
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (color != null) 'color': color,
    });
  }

  void deleteNotebook(String id) {
    final r = store.get('notebooks', id);
    if (r == null) return;
    for (final p in pagesOf(id)) {
      final pr = store.get('pages', p.id)!;
      store.writeLocal('pages', p.id, Map<String, dynamic>.from(pr.data), deleted: true);
    }
    store.writeLocal('notebooks', id, Map<String, dynamic>.from(r.data), deleted: true);
    _unlocked.remove(id);
  }

  Future<String> addPage(String notebookId, {PaperStyle? paper}) async {
    final pages = pagesOf(notebookId);
    final order = pages.isEmpty ? 1.0 : pages.last.order.floorToDouble() + 1;
    PaperStyle style = paper ?? PaperStyle.lined;
    if (paper == null && pages.isNotEmpty) {
      style = contentOf(pages.last.id)?.paper ?? PaperStyle.lined;
    }
    final content = PageContent(paper: style);
    final data = await _pageData(notebookId, order, content);
    final id = _uuid.v4();
    final rec = store.writeLocal('pages', id, data);
    _cache[id] = (rec.updatedAt, content);
    return id;
  }

  Future<SaveOutcome> savePage(String pageId, PageContent content, {required int expectedVersion}) async {
    final r = store.get('pages', pageId);
    if (r == null) throw StateError('Página não encontrada');
    final nbId = r.data['notebookId'] as String;
    final order = (r.data['order'] as num?)?.toDouble() ?? 0;
    final conflictOf = r.data['conflictOf'] as String?;
    final snapshot = content.copy();

    if (r.updatedAt != expectedVersion && r.deviceId != deviceId) {
      // Outro aparelho alterou esta página enquanto ela estava aberta aqui.
      final copyId = _uuid.v4();
      final data = await _pageData(nbId, order + 0.5, snapshot, conflictOf: pageId);
      final rec = store.writeLocal('pages', copyId, data);
      _cache[copyId] = (rec.updatedAt, snapshot);
      return SaveOutcome(r.updatedAt, copyId);
    }
    final data = await _pageData(nbId, order, snapshot, conflictOf: conflictOf);
    final rec = store.writeLocal('pages', pageId, data);
    _cache[pageId] = (rec.updatedAt, snapshot);
    return SaveOutcome(rec.updatedAt);
  }

  /// Remove a marca de "cópia de conflito" depois que o usuário revisou.
  void markResolved(String pageId) {
    final r = store.get('pages', pageId);
    if (r == null) return;
    final data = Map<String, dynamic>.from(r.data)..remove('conflictOf');
    final cached = _cache[pageId];
    final rec = store.writeLocal('pages', pageId, data);
    if (cached != null) _cache[pageId] = (rec.updatedAt, cached.$2);
  }

  void deletePage(String pageId) {
    final r = store.get('pages', pageId);
    if (r == null) return;
    store.writeLocal('pages', pageId, Map<String, dynamic>.from(r.data), deleted: true);
  }

  // ---------- Pastas, materiais, atividades e provas ----------

  List<FolderInfo> get folders => [
        for (final r in store.records('folders'))
          if (!r.deleted) FolderInfo.fromData(r.id, r.data),
      ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  FolderInfo? folder(String id) {
    final r = store.get('folders', id);
    if (r == null || r.deleted) return null;
    return FolderInfo.fromData(id, r.data);
  }

  String createFolder(String title, int color) {
    final id = _uuid.v4();
    store.writeLocal('folders', id, {
      'title': title.trim().isEmpty ? 'Pasta' : title.trim(),
      'color': color,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    return id;
  }

  void updateFolder(String id, {String? title, int? color}) {
    final r = store.get('folders', id);
    if (r == null) return;
    store.writeLocal('folders', id, {
      ...r.data,
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      if (color != null) 'color': color,
    });
  }

  /// Exclui a pasta e seus materiais, atividades e provas. Os cadernos
  /// dela não são apagados: voltam a ficar soltos.
  void deleteFolder(String id) {
    final r = store.get('folders', id);
    if (r == null) return;
    for (final it in itemsOf(id)) {
      deleteItem(it.id);
    }
    for (final nb in notebooksIn(id)) {
      moveNotebook(nb.id, null);
    }
    store.writeLocal('folders', id, Map<String, dynamic>.from(r.data), deleted: true);
  }

  /// Cadernos de uma pasta; com [folderId] nulo, os cadernos soltos.
  List<NotebookInfo> notebooksIn(String? folderId) => [
        for (final nb in notebooks)
          if (nb.folderId == folderId || (folderId == null && folder(nb.folderId ?? '') == null)) nb,
      ];

  void moveNotebook(String notebookId, String? folderId) {
    final r = store.get('notebooks', notebookId);
    if (r == null) return;
    final data = Map<String, dynamic>.from(r.data);
    if (folderId == null) {
      data.remove('folderId');
    } else {
      data['folderId'] = folderId;
    }
    store.writeLocal('notebooks', notebookId, data);
  }

  List<StudyItem> get items => [
        for (final r in store.records('items'))
          if (!r.deleted) StudyItem.fromData(r.id, r.data),
      ];

  StudyItem? item(String id) {
    final r = store.get('items', id);
    if (r == null || r.deleted) return null;
    return StudyItem.fromData(id, r.data);
  }

  /// Itens de uma pasta. Atividades e provas saem por data (as sem data por
  /// último); materiais, do mais novo para o mais antigo.
  List<StudyItem> itemsOf(String folderId, {ItemKind? kind}) {
    final list = [
      for (final it in items)
        if (it.folderId == folderId && (kind == null || it.kind == kind)) it,
    ];
    list.sort((a, b) {
      if (a.isMaterial && b.isMaterial) return b.createdAt.compareTo(a.createdAt);
      if (a.hasDate != b.hasDate) return a.hasDate ? -1 : 1;
      return a.dueAt.compareTo(b.dueAt);
    });
    return list;
  }

  String addItem({
    required String folderId,
    required ItemKind kind,
    required String title,
    String notes = '',
    int dueAt = 0,
    MediaType media = MediaType.other,
    String? url,
    String? fileName,
    int fileSize = 0,
  }) {
    final id = _uuid.v4();
    final it = StudyItem(
      id: id,
      folderId: folderId,
      kind: kind,
      title: title.trim().isEmpty ? 'Sem título' : title.trim(),
      notes: notes.trim(),
      dueAt: dueAt,
      media: media,
      url: url,
      fileName: fileName,
      fileSize: fileSize,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    store.writeLocal('items', id, it.toData());
    return id;
  }

  /// Altera os campos informados; o restante fica como está.
  void updateItem(
    String id, {
    String? folderId,
    ItemKind? kind,
    String? title,
    String? notes,
    int? dueAt,
    bool? done,
    String? url,
    String? fileName,
    int? fileSize,
    MediaType? media,
  }) {
    final cur = item(id);
    if (cur == null) return;
    final next = StudyItem(
      id: id,
      folderId: folderId ?? cur.folderId,
      kind: kind ?? cur.kind,
      title: (title != null && title.trim().isNotEmpty) ? title.trim() : cur.title,
      notes: notes?.trim() ?? cur.notes,
      dueAt: dueAt ?? cur.dueAt,
      done: done ?? cur.done,
      media: media ?? cur.media,
      url: url ?? cur.url,
      fileName: fileName ?? cur.fileName,
      fileSize: fileSize ?? cur.fileSize,
      createdAt: cur.createdAt,
    );
    store.writeLocal('items', id, next.toData());
  }

  void deleteItem(String id) {
    final r = store.get('items', id);
    if (r == null) return;
    store.writeLocal('items', id, Map<String, dynamic>.from(r.data), deleted: true);
    final path = prefs.getString('att_$id');
    prefs.remove('att_$id');
    // Só apaga cópias feitas pelo próprio app; nunca o arquivo original.
    final sep = Platform.pathSeparator;
    if (path != null && path.contains('${sep}anexos$sep')) {
      File(path).delete().catchError((Object _) => File(path));
    }
  }

  /// Caminho do arquivo anexado NESTE aparelho (null se ainda não foi
  /// anexado aqui). Arquivos grandes não vão para a nuvem: só o nome vai.
  String? attachmentPath(String itemId) => prefs.getString('att_$itemId');

  Future<void> setAttachmentPath(String itemId, String? path) async {
    if (path == null) {
      await prefs.remove('att_$itemId');
    } else {
      await prefs.setString('att_$itemId', path);
    }
    notifyListeners();
  }

  /// Avisos de atividades atrasadas, de hoje ou próximas e de provas.
  List<StudyAlert> alerts([DateTime? now]) => computeAlerts(items, now ?? DateTime.now());

  // ---------- Senhas ----------

  /// Protege (ou troca a senha de) um caderno, cifrando todas as páginas.
  Future<void> setPassword(String notebookId, String password) async {
    final nb = notebook(notebookId);
    if (nb == null) return;
    if (nb.isProtected && !isUnlocked(notebookId)) throw LockedNotebookException();
    final contents = <String, PageContent>{};
    for (final p in pagesOf(notebookId)) {
      final c = await loadContent(p.id);
      if (c != null) contents[p.id] = c;
    }
    final (lock, key) = await Vault.create(password);
    _keyBySalt[lock.salt] = key;
    final nbRec = store.get('notebooks', notebookId)!;
    store.writeLocal('notebooks', notebookId, {
      ...nbRec.data,
      'lock': lock.toJson(),
      'lockAt': DateTime.now().millisecondsSinceEpoch,
    });
    _unlocked.add(notebookId);
    await _rewritePages(notebookId, contents);
  }

  /// Remove a senha; as páginas voltam a ficar sem cifra.
  Future<void> removePassword(String notebookId) async {
    final nb = notebook(notebookId);
    if (nb == null || !nb.isProtected) return;
    if (!isUnlocked(notebookId)) throw LockedNotebookException();
    final contents = <String, PageContent>{};
    for (final p in pagesOf(notebookId)) {
      final c = await loadContent(p.id);
      if (c != null) contents[p.id] = c;
    }
    final nbRec = store.get('notebooks', notebookId)!;
    final data = Map<String, dynamic>.from(nbRec.data)
      ..remove('lock')
      ..['lockAt'] = DateTime.now().millisecondsSinceEpoch;
    store.writeLocal('notebooks', notebookId, data);
    await _rewritePages(notebookId, contents);
  }

  Future<void> _rewritePages(String notebookId, Map<String, PageContent> contents) async {
    for (final e in contents.entries) {
      final r = store.get('pages', e.key)!;
      final data = await _pageData(
        notebookId,
        (r.data['order'] as num?)?.toDouble() ?? 0,
        e.value,
        conflictOf: r.data['conflictOf'] as String?,
      );
      final rec = store.writeLocal('pages', e.key, data);
      _cache[e.key] = (rec.updatedAt, e.value);
    }
  }

  /// Desbloqueia um caderno. Devolve false se a senha estiver errada.
  Future<bool> unlock(String notebookId, String password) async {
    final nb = notebook(notebookId);
    if (nb == null) return false;
    final lock = nb.lock;
    if (lock == null) return true;
    final key = await Vault.unlock(lock, password);
    if (key == null) return false;
    _keyBySalt[lock.salt] = key;
    _unlocked.add(notebookId);
    // Páginas cifradas com uma senha anterior: tenta a mesma senha.
    final others = <String, int>{};
    for (final r in store.records('pages')) {
      if (r.deleted || r.data['notebookId'] != notebookId) continue;
      final kdf = r.data['kdf'];
      if (kdf is Map && kdf['salt'] != lock.salt && !_keyBySalt.containsKey(kdf['salt'])) {
        others[kdf['salt'] as String] = (kdf['it'] as num).toInt();
      }
    }
    for (final e in others.entries) {
      _keyBySalt[e.key] = await Vault.deriveKey(password, e.key, e.value);
    }
    _stale.clear();
    notifyListeners();
    return true;
  }

  /// Abre uma página cifrada com senha antiga e a recifra com a atual.
  Future<bool> unlockStalePage(String pageId, String oldPassword) async {
    final r = store.get('pages', pageId);
    final kdf = r?.data['kdf'];
    if (r == null || kdf is! Map) return false;
    final salt = kdf['salt'] as String;
    final key = await Vault.deriveKey(oldPassword, salt, (kdf['it'] as num).toInt());
    try {
      final pc = PageContent.fromJson(await Vault.open(r.data['cipher'] as String, key));
      _keyBySalt[salt] = key;
      final nbId = r.data['notebookId'] as String;
      final data = await _pageData(
        nbId,
        (r.data['order'] as num?)?.toDouble() ?? 0,
        pc,
        conflictOf: r.data['conflictOf'] as String?,
      );
      final rec = store.writeLocal('pages', pageId, data);
      _cache[pageId] = (rec.updatedAt, pc);
      _stale.remove(pageId);
      return true;
    } catch (_) {
      return false;
    }
  }

  void addBeforeLock(Future<void> Function() hook) => _beforeLock.add(hook);
  void removeBeforeLock(Future<void> Function() hook) => _beforeLock.remove(hook);

  bool get hasUnlocked => _unlocked.isNotEmpty;

  /// Bloqueia todos os cadernos (ex.: ao minimizar o aplicativo).
  Future<void> lockAll() async {
    if (_unlocked.isEmpty) return;
    for (final h in List.of(_beforeLock)) {
      await h();
    }
    _clearSecrets();
    notifyListeners();
  }

  Future<void> lock(String notebookId) async {
    for (final h in List.of(_beforeLock)) {
      await h();
    }
    _unlocked.remove(notebookId);
    final salt = notebook(notebookId)?.lock?.salt;
    if (salt != null) _keyBySalt.remove(salt);
    for (final p in pagesOf(notebookId)) {
      _cache.remove(p.id);
    }
    notifyListeners();
  }

  void _clearSecrets() {
    _unlocked.clear();
    _keyBySalt.clear();
    _stale.clear();
    _cache.removeWhere((id, _) => store.get('pages', id)?.data['cipher'] is String);
  }

  @override
  void dispose() {
    _disposed = true;
    store.removeListener(_onStore);
    super.dispose();
  }
}
