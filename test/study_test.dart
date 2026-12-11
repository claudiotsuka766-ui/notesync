import 'package:flutter_test/flutter_test.dart';
import 'package:notesync/core/app_state.dart';
import 'package:notesync/core/local_store.dart';
import 'package:notesync/core/study_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> newApp() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return AppState.create(prefs, backendFor: (ns) async => MemoryBackend());
}

StudyItem item(
  String id,
  ItemKind kind,
  DateTime? due, {
  bool done = false,
}) =>
    StudyItem(
      id: id,
      folderId: 'f',
      kind: kind,
      title: id,
      dueAt: due?.millisecondsSinceEpoch ?? 0,
      done: done,
    );

void main() {
  group('tipo do material pela extensão', () {
    test('reconhece vídeo, pdf, slides, documento e imagem', () {
      expect(mediaTypeForFile('aula 1.MP4'), MediaType.video);
      expect(mediaTypeForFile('apostila.pdf'), MediaType.pdf);
      expect(mediaTypeForFile('slides.pptx'), MediaType.slides);
      expect(mediaTypeForFile('resumo.docx'), MediaType.document);
      expect(mediaTypeForFile('quadro.jpeg'), MediaType.image);
      expect(mediaTypeForFile('semextensao'), MediaType.other);
    });
  });

  group('avisos', () {
    final now = DateTime(2026, 12, 10, 12);

    test('atividade atrasada, de hoje e próxima geram aviso; distante e concluída não', () {
      final alerts = computeAlerts([
        item('atrasada', ItemKind.activity, DateTime(2026, 12, 8, 23)),
        item('hoje', ItemKind.activity, DateTime(2026, 12, 10, 18)),
        item('amanha', ItemKind.activity, DateTime(2026, 12, 11, 9)),
        item('longe', ItemKind.activity, DateTime(2026, 12, 30, 9)),
        item('feita', ItemKind.activity, DateTime(2026, 12, 9, 9), done: true),
        item('sem-data', ItemKind.activity, null),
      ], now);
      expect(alerts.map((a) => a.item.id), ['atrasada', 'hoje', 'amanha']);
      expect(alerts.map((a) => a.level), [AlertLevel.overdue, AlertLevel.today, AlertLevel.soon]);
    });

    test('prova avisa com até 7 dias de antecedência e some depois que passa', () {
      final alerts = computeAlerts([
        item('p-hoje', ItemKind.exam, DateTime(2026, 12, 10, 19)),
        item('p-semana', ItemKind.exam, DateTime(2026, 12, 17, 8)),
        item('p-longe', ItemKind.exam, DateTime(2026, 12, 18, 8)),
        item('p-passada', ItemKind.exam, DateTime(2026, 12, 9, 8)),
      ], now);
      expect(alerts.map((a) => a.item.id), ['p-hoje', 'p-semana']);
    });

    test('material nunca gera aviso', () {
      expect(computeAlerts([item('m', ItemKind.material, DateTime(2026, 12, 10, 18))], now), isEmpty);
    });

    test('textos em português', () {
      expect(relativeDay(now, DateTime(2026, 12, 11, 8)), 'amanhã');
      expect(relativeDay(now, DateTime(2026, 12, 8, 8)), 'há 2 dias');
      expect(relativeDay(now, DateTime(2026, 12, 13, 8)), 'em 3 dias');
      expect(formatDate(DateTime(2026, 3, 5)), '05/03/2026');
      expect(formatTime(DateTime(2026, 3, 5, 9, 7)), '09:07');
      expect(formatSize(1536 * 1024), '1.5 MB');
    });
  });

  group('pastas e itens no app', () {
    test('cria pasta, guarda caderno, material, atividade e prova', () async {
      final app = await newApp();
      final f = app.createFolder('Cálculo II', 0xFF2E7D6B);
      final nb = app.createNotebook('Aula 1', 0xFF2E7D6B);
      app.moveNotebook(nb, f);
      app.addItem(folderId: f, kind: ItemKind.material, title: 'Slides da aula 1', media: MediaType.slides, fileName: 'a.pptx', fileSize: 10);
      app.addItem(folderId: f, kind: ItemKind.activity, title: 'Lista 1', dueAt: DateTime(2026, 12, 20).millisecondsSinceEpoch);
      app.addItem(folderId: f, kind: ItemKind.exam, title: 'P1', dueAt: DateTime(2026, 12, 15).millisecondsSinceEpoch);

      expect(app.folders.single.title, 'Cálculo II');
      expect(app.notebooksIn(f).map((n) => n.title), ['Aula 1']);
      expect(app.notebooksIn(null), isEmpty);
      expect(app.itemsOf(f, kind: ItemKind.material), hasLength(1));
      // Provas e atividades saem por data.
      expect(app.itemsOf(f).where((i) => !i.isMaterial).map((i) => i.title), ['P1', 'Lista 1']);
    });

    test('marcar atividade como feita preserva o resto e tira o aviso', () async {
      final app = await newApp();
      final f = app.createFolder('Física', 1);
      final soon = DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch;
      final id = app.addItem(folderId: f, kind: ItemKind.activity, title: 'Relatório', notes: 'laboratório 2', dueAt: soon);
      expect(app.alerts(), hasLength(1));
      app.updateItem(id, done: true);
      final it = app.item(id)!;
      expect(it.done, isTrue);
      expect(it.title, 'Relatório');
      expect(it.notes, 'laboratório 2');
      expect(it.dueAt, soon);
      expect(app.alerts(), isEmpty);
    });

    test('excluir pasta apaga os itens e solta os cadernos, sem apagá-los', () async {
      final app = await newApp();
      final f = app.createFolder('Química', 1);
      final nb = app.createNotebook('Aula', 1);
      app.moveNotebook(nb, f);
      final i = app.addItem(folderId: f, kind: ItemKind.exam, title: 'P1', dueAt: 1);
      app.deleteFolder(f);

      expect(app.folder(f), isNull);
      expect(app.item(i), isNull);
      expect(app.notebook(nb), isNotNull);
      expect(app.notebooksIn(null).map((n) => n.id), [nb]);
    });

    test('caderno de pasta que sumiu volta a aparecer como solto', () async {
      final app = await newApp();
      final nb = app.createNotebook('Órfão', 1);
      app.moveNotebook(nb, 'pasta-que-nao-existe');
      expect(app.notebooksIn(null).map((n) => n.id), [nb]);
    });

    test('caminho do anexo é guardado só neste aparelho', () async {
      final app = await newApp();
      final f = app.createFolder('Redes', 1);
      final id = app.addItem(folderId: f, kind: ItemKind.material, title: 'Aula', media: MediaType.video, fileName: 'aula.mp4');
      expect(app.attachmentPath(id), isNull);
      await app.setAttachmentPath(id, '/x/aula.mp4');
      expect(app.attachmentPath(id), '/x/aula.mp4');
      app.deleteItem(id);
      expect(app.attachmentPath(id), isNull);
    });
  });
}
