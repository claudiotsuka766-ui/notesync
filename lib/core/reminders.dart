// Planejamento dos lembretes do sistema (notificações do Android).
// Dart puro, sem plugin: decide QUANDO avisar e O QUE dizer; quem agenda de
// fato é o NotificationService.

import 'study_models.dart';

class Reminder {
  final DateTime at;
  final String title;
  final String body;
  final String itemId;
  const Reminder({required this.at, required this.title, required this.body, required this.itemId});

  /// Identifica o lembrete para saber se o plano mudou.
  String get key => '$itemId@${at.millisecondsSinceEpoch}|$title|$body';

  @override
  String toString() => 'Reminder(${at.toIso8601String()} $title — $body)';
}

/// Horários fixos dos lembretes.
const int reminderEveningHour = 18; // véspera
const int reminderMorningHour = 8; // no dia (atividade)
const int examMorningHour = 7; // no dia (prova)
const int examWeekHour = 9; // uma semana antes

/// Limite de lembretes agendados de uma vez (o Android aceita até 500 alarmes
/// por app; os mais próximos têm prioridade e o plano é refeito sempre).
const int maxReminders = 64;

DateTime _at(DateTime day, int hour) => DateTime(day.year, day.month, day.day, hour);

/// Lembrete "no dia", de manhã; só se o prazo for bem depois disso (senão
/// o lembrete de 1 hora antes já cobre).
DateTime? _morning(DateTime due, int hour) {
  final morning = _at(due, hour);
  return morning.isBefore(due.subtract(const Duration(minutes: 90))) ? morning : null;
}

/// Gera os lembretes futuros das atividades e provas pendentes.
/// [folderName] devolve o nome da pasta para o texto (pode ser vazio).
List<Reminder> planReminders(
  Iterable<StudyItem> items,
  DateTime now, {
  String Function(String folderId)? folderName,
  int max = maxReminders,
}) {
  final out = <Reminder>[];
  for (final it in items) {
    if (it.isMaterial || it.done || !it.hasDate) continue;
    final due = it.due!;
    if (!due.isAfter(now)) continue;
    final folder = folderName?.call(it.folderId) ?? '';
    final where = folder.isEmpty ? '' : ' · $folder';
    final hour = formatTime(due);

    void add(DateTime? at, String title, String body) {
      if (at != null && at.isAfter(now) && at.isBefore(due)) {
        out.add(Reminder(at: at, title: title, body: body, itemId: it.id));
      }
    }

    final eve = _at(due.subtract(const Duration(days: 1)), reminderEveningHour);
    final hourBefore = due.subtract(const Duration(hours: 1));
    if (it.kind == ItemKind.exam) {
      final week = _at(due.subtract(const Duration(days: 7)), examWeekHour);
      add(week, 'Prova em uma semana', '${it.title}$where — ${weekdayName(due)}, ${formatDate(due)} às $hour');
      add(eve, 'Prova amanhã', '${it.title}$where — às $hour');
      add(_morning(due, examMorningHour), 'Prova hoje às $hour', '${it.title}$where');
      add(hourBefore, 'Prova daqui a 1 hora', '${it.title}$where — às $hour');
    } else {
      add(eve, 'Atividade para amanhã', '${it.title}$where — entrega às $hour');
      add(_morning(due, reminderMorningHour), 'Atividade vence hoje às $hour', '${it.title}$where');
      add(hourBefore, 'Atividade vence em 1 hora', '${it.title}$where — entrega às $hour');
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.length > max ? out.sublist(0, max) : out;
}
