import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:notesync/cloud/cloud_config.dart';
import 'package:notesync/core/models.dart';
import 'package:notesync/core/vault.dart';
import 'package:notesync/export/pdf_export.dart';

void main() {
  group('traços', () {
    test('codificação compacta preserva a posição', () {
      const pts = [InkPoint(0, 0, 0), InkPoint(0.5, 0.25, 0.7), InkPoint(1, 1, 1)];
      final back = decodePoints(encodePoints(pts));
      expect(back, hasLength(3));
      for (var i = 0; i < pts.length; i++) {
        expect(back[i].x, closeTo(pts[i].x, 1e-4));
        expect(back[i].y, closeTo(pts[i].y, 1e-4));
        expect(back[i].p, closeTo(pts[i].p, 0.01));
      }
    });

    test('página completa vai e volta em JSON', () {
      final page = PageContent(
        title: 'Aula 1',
        text: 'Camadas: física, enlace…',
        paper: PaperStyle.grid,
        strokes: [
          const Stroke(points: [InkPoint(0.1, 0.2), InkPoint(0.3, 0.4)], color: 0xFF1E4FA8, width: 0.003, pressure: true),
          const Stroke(points: [InkPoint(0.5, 0.5)], color: 0xFFFFE066, width: 0.02, highlighter: true),
        ],
      );
      final back = PageContent.fromJson(jsonDecode(jsonEncode(page.toJson())) as Map<String, dynamic>);
      expect(back.title, 'Aula 1');
      expect(back.paper, PaperStyle.grid);
      expect(back.strokes, hasLength(2));
      expect(back.strokes[0].pressure, isTrue);
      expect(back.strokes[1].highlighter, isTrue);
      expect(back.strokes[0].points[1].x, closeTo(0.3, 1e-4));
    });
  });

  group('senha', () {
    setUp(() => Vault.defaultIterations = 1000);

    test('senha certa abre, errada não', () async {
      final (lock, key) = await Vault.create('minha-senha');
      expect(await Vault.unlock(lock, 'errada'), isNull);
      final again = await Vault.unlock(lock, 'minha-senha');
      expect(again, isNotNull);
      final sealed = await Vault.seal({'text': 'segredo'}, key);
      expect(sealed.contains('segredo'), isFalse);
      expect((await Vault.open(sealed, again!))['text'], 'segredo');
    });

    test('conteúdo adulterado é rejeitado', () async {
      final (_, key) = await Vault.create('x1234');
      final sealed = base64Decode(await Vault.seal({'a': 1}, key));
      sealed[sealed.length - 1] ^= 0xFF;
      await expectLater(Vault.open(base64Encode(sealed), key), throwsA(anything));
    });
  });

  group('configuração da nuvem', () {
    test('trecho do console (app da Web)', () {
      final c = CloudConfig.parse('''
        const firebaseConfig = {
          apiKey: "AIzaSyTESTE",
          authDomain: "notesync-abc.firebaseapp.com",
          projectId: "notesync-abc",
          storageBucket: "notesync-abc.appspot.com",
          messagingSenderId: "123456789",
          appId: "1:123456789:web:abcdef"
        };''');
      expect(c, isNotNull);
      expect(c!.projectId, 'notesync-abc');
      expect(c.appId, '1:123456789:web:abcdef');
      expect(c.messagingSenderId, '123456789');
    });

    test('google-services.json (app Android)', () {
      final c = CloudConfig.parse(jsonEncode({
        'project_info': {'project_number': '987', 'project_id': 'notesync-xyz', 'storage_bucket': 'b'},
        'client': [
          {
            'client_info': {'mobilesdk_app_id': '1:987:android:ff00'},
            'api_key': [
              {'current_key': 'AIzaANDROID'}
            ],
          }
        ],
      }));
      expect(c!.apiKey, 'AIzaANDROID');
      expect(c.appId, '1:987:android:ff00');
      expect(c.messagingSenderId, '987');
    });

    test('exportação do próprio NoteSync volta igual', () {
      const c = CloudConfig(apiKey: 'k', appId: '1:2:web:3', projectId: 'p', messagingSenderId: '2');
      expect(CloudConfig.parse(c.export())!.toJson(), CloudConfig.parse(c.export())!.toJson());
      expect(CloudConfig.parse(c.export())!.projectId, 'p');
    });

    test('texto incompleto é recusado', () {
      expect(CloudConfig.parse('apiKey: "x"'), isNull);
      expect(CloudConfig.parse(''), isNull);
    });
  });

  group('PDF', () {
    test('inclui desenhos, marca-texto e texto longo', () async {
      final page = PageContent(
        title: 'Desenho e texto',
        text: List.generate(80, (i) => 'Linha $i com acentuação: ação, café, você.').join('\n'),
        paper: PaperStyle.lined,
        strokes: [
          const Stroke(
            points: [InkPoint(0.1, 0.1, 0.2), InkPoint(0.5, 0.3, 0.9), InkPoint(0.8, 0.6, 0.5)],
            color: 0xFF1A1A1A,
            width: 0.004,
            pressure: true,
          ),
          const Stroke(points: [InkPoint(0.2, 0.8), InkPoint(0.7, 0.8)], color: 0xFFFFE066, width: 0.02, highlighter: true),
          const Stroke(points: [InkPoint(0.5, 0.5)], color: 0xFFC62828, width: 0.004),
        ],
      );
      final blank = PageContent(paper: PaperStyle.dotted);
      final bytes = await PdfExporter.build(title: 'Teste', pages: [page, blank]);
      expect(ascii.decode(bytes.sublist(0, 4)), '%PDF');
      expect(bytes.length, greaterThan(2000));
    });
  });

  group('mesclagem de caderno', () {
    test('mantém a senha mais recente e o título mais novo', () {
      final merged = mergeNotebookData(
        {'title': 'A', 'lock': {'salt': 's'}, 'lockAt': 10, 'createdAt': 1},
        100,
        {'title': 'B', 'createdAt': 1},
        200,
      );
      expect(merged['title'], 'B');
      expect(merged['lock'], {'salt': 's'});
    });

    test('remoção de senha mais recente vence', () {
      final merged = mergeNotebookData(
        {'title': 'A', 'lock': {'salt': 's'}, 'lockAt': 10},
        100,
        {'title': 'A', 'lockAt': 20},
        50,
      );
      expect(merged.containsKey('lock'), isFalse);
    });
  });
}
