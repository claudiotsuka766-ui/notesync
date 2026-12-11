import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notesync/cloud/cloud_controller.dart';
import 'package:notesync/core/app_state.dart';
import 'package:notesync/core/local_store.dart';
import 'package:notesync/core/models.dart';
import 'package:notesync/core/vault.dart';
import 'package:notesync/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> newApp([Map<String, MemoryBackend>? disks]) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final d = disks ?? {};
  return AppState.create(prefs, backendFor: (ns) async => d.putIfAbsent(ns, MemoryBackend.new));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Vault.defaultIterations = 1000);

  test('criar caderno, página e salvar conteúdo', () async {
    final app = await newApp();
    final nb = app.createNotebook('Banco de Dados', 0xFF1F3A5F);
    final p = await app.addPage(nb);
    final out = await app.savePage(p, PageContent(title: 'SQL', text: 'SELECT * FROM'), expectedVersion: app.versionOf(p));
    expect(out.copyId, isNull);
    expect(app.contentOf(p)!.text, 'SELECT * FROM');
    expect(app.pagesOf(nb), hasLength(1));
  });

  test('caderno com senha fica cifrado e só abre com a senha', () async {
    final app = await newApp();
    final nb = app.createNotebook('Diário', 0xFF8E3B46);
    final p = await app.addPage(nb);
    await app.savePage(p, PageContent(text: 'texto secreto'), expectedVersion: app.versionOf(p));

    await app.setPassword(nb, 'abcd1234');
    final raw = jsonEncode(app.store.get('pages', p)!.data);
    expect(raw.contains('texto secreto'), isFalse, reason: 'nada em texto puro no disco/nuvem');
    expect(app.store.get('pages', p)!.data['cipher'], isA<String>());

    await app.lockAll();
    expect(app.canOpen(nb), isFalse);
    expect(app.contentOf(p), isNull);
    expect(await app.unlock(nb, 'errada'), isFalse);
    expect(await app.unlock(nb, 'abcd1234'), isTrue);
    expect((await app.loadContent(p))!.text, 'texto secreto');

    // edição continua cifrada
    await app.savePage(p, PageContent(text: 'nova linha'), expectedVersion: app.versionOf(p));
    expect(jsonEncode(app.store.get('pages', p)!.data).contains('nova linha'), isFalse);

    await app.removePassword(nb);
    expect((app.store.get('pages', p)!.data['content'] as Map)['text'], 'nova linha');
    expect(app.notebook(nb)!.isProtected, isFalse);
  });

  test('troca de senha mantém o conteúdo', () async {
    final app = await newApp();
    final nb = app.createNotebook('C', 1);
    final p = await app.addPage(nb);
    await app.savePage(p, PageContent(text: 'abc'), expectedVersion: app.versionOf(p));
    await app.setPassword(nb, 'senha1');
    await app.setPassword(nb, 'senha2');
    await app.lockAll();
    expect(await app.unlock(nb, 'senha1'), isFalse);
    expect(await app.unlock(nb, 'senha2'), isTrue);
    expect((await app.loadContent(p))!.text, 'abc');
  });

  test('edição de outro aparelho durante a edição vira cópia, sem perda', () async {
    final app = await newApp();
    final nb = app.createNotebook('C', 1);
    final p = await app.addPage(nb);
    final v = app.versionOf(p);
    final rec = app.store.get('pages', p)!;
    app.store.applyRemote(SyncRecord(
      collection: 'pages',
      id: p,
      data: {...rec.data, 'content': PageContent(text: 'do PC').toJson()},
      updatedAt: v + 1000,
      deviceId: 'outro',
    ));
    final out = await app.savePage(p, PageContent(text: 'do celular'), expectedVersion: v);
    expect(out.copyId, isNotNull);
    expect(app.contentOf(p)!.text, 'do PC');
    expect(app.contentOf(out.copyId!)!.text, 'do celular');
    expect(app.page(out.copyId!)!.conflictOf, p);
  });

  test('cadernos feitos sem conta vão para a conta ao entrar', () async {
    final disks = <String, MemoryBackend>{};
    final app = await newApp(disks);
    app.createNotebook('Sem conta', 1);
    await app.switchNamespace('usuario1');
    expect(app.notebooks.single.title, 'Sem conta');
    expect(app.store.dirtyRecords(), isNotEmpty);
    await app.switchNamespace(null);
    expect(app.notebooks, isEmpty);
  });

  testWidgets('tela inicial cria um caderno', (tester) async {
    final app = await newApp();
    final cloud = CloudController(app.prefs, app);
    await tester.pumpWidget(NoteSyncApp(app: app, cloud: cloud));
    await tester.pumpAndSettle(); // carrega os textos em português
    expect(find.text('Nenhum caderno ainda.'), findsOneWidget);

    await tester.tap(find.text('Novo caderno'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Algoritmos');
    await tester.tap(find.text('Criar'));
    await tester.pumpAndSettle();

    expect(find.text('Algoritmos'), findsOneWidget);
    expect(find.text('1 página'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2)); // deixa o salvamento automático terminar
  });

  testWidgets('cria uma pasta, abre suas abas e vê a agenda', (tester) async {
    final app = await newApp();
    final cloud = CloudController(app.prefs, app);
    await tester.pumpWidget(NoteSyncApp(app: app, cloud: cloud));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Nova pasta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cálculo II');
    await tester.tap(find.text('Criar'));
    await tester.pumpAndSettle();

    // Entra direto na pasta recém-criada, com as três abas.
    expect(find.text('Cadernos (0)'), findsOneWidget);
    expect(find.text('Materiais (0)'), findsOneWidget);
    expect(find.text('Atividades e provas (0)'), findsOneWidget);
    await tester.tap(find.text('Atividades e provas (0)'));
    await tester.pumpAndSettle();
    expect(find.text('Atividade ou prova'), findsOneWidget);

    // Volta e abre a agenda (ainda vazia).
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.text('Cálculo II'), findsOneWidget);
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(find.text('Agenda vazia.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });
}
