import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/study_models.dart';
import 'scope.dart';
import 'study_flows.dart';
import 'study_widgets.dart';

/// Agenda geral: avisos e todas as atividades e provas, de todas as pastas.
class AgendaView extends StatelessWidget {
  const AgendaView({super.key});

  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context).app;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final now = DateTime.now();
        final folders = {for (final f in app.folders) f.id: f.title};
        final tasks = [
          for (final it in app.items)
            if (!it.isMaterial && folders.containsKey(it.folderId)) it,
        ];
        if (tasks.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.event_available_outlined, size: 72),
                SizedBox(height: 16),
                Text('Agenda vazia.', style: TextStyle(fontSize: 18)),
                SizedBox(height: 8),
                Text(
                  'Cadastre atividades e provas dentro de uma pasta, ou toque em "Atividade ou prova" abaixo.',
                  textAlign: TextAlign.center,
                ),
              ]),
            ),
          );
        }

        final alerts = computeAlerts(tasks, now);
        final alertIds = {for (final a in alerts) a.item.id};
        final pending = tasks.where((t) => !t.done).toList()..sort((a, b) => a.dueAt.compareTo(b.dueAt));
        final overdue = pending.where((t) => t.kind == ItemKind.activity && t.hasDate && t.due!.isBefore(now)).toList();
        final upcoming = pending.where((t) => !overdue.contains(t) && !(t.kind == ItemKind.exam && t.due!.isBefore(now))).toList();
        final closed = [
          ...tasks.where((t) => t.done),
          ...pending.where((t) => t.kind == ItemKind.exam && t.hasDate && t.due!.isBefore(now)),
        ]..sort((a, b) => b.dueAt.compareTo(a.dueAt));

        Widget tile(StudyItem t) => TaskTile(app: app, item: t, now: now, folderName: folders[t.folderId]);

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          children: [
            if (alerts.isNotEmpty) _AlertsCard(alerts: alerts, folders: folders, now: now),
            if (overdue.isNotEmpty) ...[
              _Header('Atrasadas', color: Theme.of(context).colorScheme.error),
              for (final t in overdue) tile(t),
            ],
            if (upcoming.isNotEmpty) ...[
              const _Header('Próximas'),
              for (final t in upcoming) tile(t),
            ],
            if (closed.isNotEmpty)
              ExpansionTile(
                title: Text('Concluídas e provas passadas (${closed.length})'),
                shape: const Border(),
                collapsedShape: const Border(),
                children: [for (final t in closed) tile(t)],
              ),
            if (alertIds.isEmpty && overdue.isEmpty && upcoming.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Tudo em dia. Nada pendente.')),
              ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  final String text;
  final Color? color;
  const _Header(this.text, {this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color, fontWeight: FontWeight.bold)),
      );
}

class _AlertsCard extends StatelessWidget {
  final List<StudyAlert> alerts;
  final Map<String, String> folders;
  final DateTime now;
  const _AlertsCard({required this.alerts, required this.folders, required this.now});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.notifications_active_outlined),
            const SizedBox(width: 8),
            Text(
              alerts.length == 1 ? '1 aviso' : '${alerts.length} avisos',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ]),
          const SizedBox(height: 8),
          for (final a in alerts.take(6)) AlertLine(alert: a, folderName: folders[a.item.folderId], now: now),
          if (alerts.length > 6) Text('…e mais ${alerts.length - 6}'),
        ]),
      ),
    );
  }
}

/// Uma linha de aviso: "Atrasada • Lista 3 (Cálculo) — há 2 dias".
class AlertLine extends StatelessWidget {
  final StudyAlert alert;
  final String? folderName;
  final DateTime now;
  const AlertLine({super.key, required this.alert, required this.now, this.folderName});

  @override
  Widget build(BuildContext context) {
    final it = alert.item;
    final isExam = it.kind == ItemKind.exam;
    final due = it.due!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(isExam ? Icons.event_note : Icons.task_alt, size: 18, color: alertColor(context, alert.level)),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(
              text: isExam ? 'Prova: ' : '${alertLabel(alert.level)}: ',
              style: TextStyle(fontWeight: FontWeight.bold, color: alertColor(context, alert.level)),
            ),
            TextSpan(text: it.title),
            if (folderName != null) TextSpan(text: ' ($folderName)'),
            TextSpan(text: ' — ${relativeDay(now, due)}, ${formatTime(due)}'),
          ])),
        ),
      ]),
    );
  }
}

/// Botão da agenda: abre a criação de atividade ou prova.
Future<void> newTaskFromAgenda(BuildContext context, AppState app) => editTaskFlow(context, app);
