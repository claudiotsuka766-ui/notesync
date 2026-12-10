import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/study_models.dart';
import 'dialogs.dart';
import 'study_flows.dart';

IconData mediaIcon(MediaType m) => switch (m) {
      MediaType.video => Icons.play_circle_outline,
      MediaType.pdf => Icons.picture_as_pdf_outlined,
      MediaType.slides => Icons.slideshow,
      MediaType.document => Icons.description_outlined,
      MediaType.image => Icons.image_outlined,
      MediaType.link => Icons.link,
      MediaType.other => Icons.attach_file,
    };

String mediaLabel(MediaType m) => switch (m) {
      MediaType.video => 'Vídeo',
      MediaType.pdf => 'PDF',
      MediaType.slides => 'Slides',
      MediaType.document => 'Documento',
      MediaType.image => 'Imagem',
      MediaType.link => 'Link',
      MediaType.other => 'Arquivo',
    };

Color alertColor(BuildContext context, AlertLevel level) {
  final cs = Theme.of(context).colorScheme;
  return switch (level) {
    AlertLevel.overdue => cs.error,
    AlertLevel.today => const Color(0xFFB7791F),
    AlertLevel.soon => cs.primary,
  };
}

String alertLabel(AlertLevel level) => switch (level) {
      AlertLevel.overdue => 'Atrasada',
      AlertLevel.today => 'Hoje',
      AlertLevel.soon => 'Em breve',
    };

/// Linha de um material (vídeo, PDF, slides, link...).
class MaterialTile extends StatelessWidget {
  final AppState app;
  final StudyItem item;
  const MaterialTile({super.key, required this.app, required this.item});

  @override
  Widget build(BuildContext context) {
    final here = app.attachmentPath(item.id) != null || item.url != null;
    final parts = <String>[
      mediaLabel(item.media),
      if (item.fileSize > 0) formatSize(item.fileSize),
      if (!here) 'só o nome está aqui (anexado em outro aparelho)',
    ];
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Icon(mediaIcon(item.media), color: Theme.of(context).colorScheme.onPrimaryContainer),
        ),
        title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(parts.join(' • ')),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'rename') {
              final t = await askText(context, title: 'Renomear material', initial: item.title);
              if (t != null) app.updateItem(item.id, title: t);
            } else if (v == 'delete') {
              final ok = await confirm(
                context,
                title: 'Excluir "${item.title}"?',
                message: 'O material sai da pasta em todos os aparelhos.',
                ok: 'Excluir',
                danger: true,
              );
              if (ok) app.deleteItem(item.id);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'rename', child: Text('Renomear')),
            PopupMenuItem(value: 'delete', child: Text('Excluir')),
          ],
        ),
        onTap: () => openMaterial(context, app, item),
      ),
    );
  }
}

/// Linha de uma atividade ou prova.
class TaskTile extends StatelessWidget {
  final AppState app;
  final StudyItem item;
  final String? folderName;
  final DateTime now;
  const TaskTile({super.key, required this.app, required this.item, required this.now, this.folderName});

  @override
  Widget build(BuildContext context) {
    final isExam = item.kind == ItemKind.exam;
    final due = item.due;
    final overdue = !item.done && due != null && due.isBefore(now) && !isExam;
    final subtitle = <String>[
      if (folderName != null) folderName!,
      if (due != null) '${weekdayName(due)}, ${formatDate(due)} às ${formatTime(due)}',
      if (due != null && !item.done) relativeDay(now, due),
      if (item.notes.isNotEmpty) item.notes,
    ].join(' • ');
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: ListTile(
        leading: isExam
            ? CircleAvatar(
                backgroundColor: cs.tertiaryContainer,
                child: Icon(Icons.event_note, color: cs.onTertiaryContainer),
              )
            : Checkbox(
                value: item.done,
                onChanged: (v) => app.updateItem(item.id, done: v ?? false),
              ),
        title: Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            decoration: item.done ? TextDecoration.lineThrough : null,
            color: overdue ? cs.error : null,
            fontWeight: isExam ? FontWeight.w600 : null,
          ),
        ),
        subtitle: Text(subtitle, maxLines: 3, overflow: TextOverflow.ellipsis),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'edit') {
              await editTaskFlow(context, app, existing: item);
            } else if (v == 'done') {
              app.updateItem(item.id, done: !item.done);
            } else if (v == 'delete') {
              final ok = await confirm(
                context,
                title: 'Excluir "${item.title}"?',
                message: 'Some da agenda em todos os aparelhos.',
                ok: 'Excluir',
                danger: true,
              );
              if (ok) app.deleteItem(item.id);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'edit', child: Text('Editar')),
            PopupMenuItem(
              value: 'done',
              child: Text(item.done ? 'Marcar como pendente' : (isExam ? 'Marcar como realizada' : 'Marcar como feita')),
            ),
            const PopupMenuItem(value: 'delete', child: Text('Excluir')),
          ],
        ),
        onTap: () => editTaskFlow(context, app, existing: item),
      ),
    );
  }
}
