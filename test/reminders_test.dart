import 'package:flutter_test/flutter_test.dart';
import 'package:notesync/core/reminders.dart';
import 'package:notesync/core/study_models.dart';

StudyItem _item(String id, ItemKind kind, DateTime? due, {bool done = false, String folderId = 'f1'}) => StudyItem(
      id: id,
      folderId: folderId,
      kind: kind,
      title: 'Item $id',
      dueAt: due?.millisecondsSinceEpoch ?? 0,
      done: done,
    );

void main() {
  // Quinta-feira, 10/12/2026, 10h.
  final now = DateTime(2026, 12, 10, 10);
  String folder(String id) => id == 'f1' ? 'Cálculo' : '';

  test('atividade: véspera às 18h, no dia às 8h e 1 hora antes', () {
    final due = DateTime(2026, 12, 15, 23, 59);
    final r = planReminders([_item('a', ItemKind.activity, due)], now, folderName: folder);
    expect(r.map((e) => e.at), [DateTime(2026, 12, 14, 18), DateTime(2026, 12, 15, 8), DateTime(2026, 12, 15, 22, 59)]);
    expect(r[0].title, 'Atividade para amanhã');
    expect(r[0].body, 'Item a · Cálculo — entrega às 23:59');
    expect(r[1].title, 'Atividade vence hoje às 23:59');
    expect(r[2].title, 'Atividade vence em 1 hora');
  });

  test('prova: uma semana antes, véspera, no dia e 1 hora antes', () {
    final due = DateTime(2026, 12, 21, 14);
    final r = planReminders([_item('p', ItemKind.exam, due)], now, folderName: folder);
    expect(r.map((e) => e.at), [
      DateTime(2026, 12, 14, 9),
      DateTime(2026, 12, 20, 18),
      DateTime(2026, 12, 21, 7),
      DateTime(2026, 12, 21, 13),
    ]);
    expect(r.first.title, 'Prova em uma semana');
    expect(r.first.body, contains('segunda, 21/12/2026 às 14:00'));
    expect(r[2].title, 'Prova hoje às 14:00');
    expect(r.last.title, 'Prova daqui a 1 hora');
  });

  test('prazo cedo: sem lembrete da manhã, só o de 1 hora antes', () {
    final due = DateTime(2026, 12, 12, 9);
    final r = planReminders([_item('a', ItemKind.activity, due)], now);
    expect(r.map((e) => e.at), [DateTime(2026, 12, 11, 18), DateTime(2026, 12, 12, 8)]);
    expect(r.last.title, 'Atividade vence em 1 hora');
    expect(r.first.body, 'Item a — entrega às 09:00'); // sem pasta
  });

  test('só horários futuros e anteriores ao prazo', () {
    // Prova amanhã às 9h: a semana antes já passou; restam hoje às 18h,
    // amanhã às 7h e às 8h.
    final r = planReminders([_item('p', ItemKind.exam, DateTime(2026, 12, 11, 9))], now);
    expect(r.map((e) => e.at), [DateTime(2026, 12, 10, 18), DateTime(2026, 12, 11, 7), DateTime(2026, 12, 11, 8)]);
    // Atividade hoje às 10h40: 1 hora antes já passou, nada a avisar.
    expect(planReminders([_item('a', ItemKind.activity, DateTime(2026, 12, 10, 10, 40))], now), isEmpty);
    // Atividade hoje às 11h05: só o de 1 hora antes (10h05).
    final soon = planReminders([_item('a', ItemKind.activity, DateTime(2026, 12, 10, 11, 5))], now);
    expect(soon.map((e) => e.at), [DateTime(2026, 12, 10, 10, 5)]);
  });

  test('ignora concluídas, vencidas, sem data e materiais', () {
    final r = planReminders([
      _item('1', ItemKind.activity, DateTime(2026, 12, 20), done: true),
      _item('2', ItemKind.activity, DateTime(2026, 12, 1)),
      _item('3', ItemKind.exam, null),
      _item('4', ItemKind.material, DateTime(2026, 12, 20)),
    ], now);
    expect(r, isEmpty);
  });

  test('ordena por horário e respeita o limite', () {
    final items = [
      for (var i = 0; i < 40; i++) _item('a$i', ItemKind.activity, DateTime(2026, 12, 12 + i, 20)),
    ];
    final r = planReminders(items.reversed, now, max: 10);
    expect(r, hasLength(10));
    for (var i = 1; i < r.length; i++) {
      expect(r[i].at.isAfter(r[i - 1].at), isTrue);
    }
    expect(r.first.itemId, 'a0');
  });
}
