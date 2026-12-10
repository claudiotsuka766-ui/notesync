import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/attachments.dart';
import '../core/study_models.dart';
import 'dialogs.dart';

/// Anexa um material (arquivo do aparelho ou link) a uma pasta.
Future<void> addMaterialFlow(BuildContext context, AppState app, String folderId) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.upload_file_outlined),
          title: const Text('Arquivo do aparelho'),
          subtitle: const Text('Vídeo, PDF, slides, documento, imagem…'),
          onTap: () => Navigator.pop(ctx, 'file'),
        ),
        ListTile(
          leading: const Icon(Icons.link),
          title: const Text('Link'),
          subtitle: const Text('YouTube, Google Drive, site da disciplina…'),
          onTap: () => Navigator.pop(ctx, 'link'),
        ),
      ]),
    ),
  );
  if (choice == null || !context.mounted) return;

  if (choice == 'file') {
    final picked = await pickStudyFile();
    if (picked == null || !context.mounted) return;
    final dot = picked.name.lastIndexOf('.');
    final base = dot > 0 ? picked.name.substring(0, dot) : picked.name;
    final title = await askText(context, title: 'Nome do material', initial: base, ok: 'Anexar');
    if (title == null || !context.mounted) return;
    final id = app.addItem(
      folderId: folderId,
      kind: ItemKind.material,
      title: title,
      media: mediaTypeForFile(picked.name),
      fileName: picked.name,
      fileSize: picked.size,
    );
    try {
      final kept = await runBusy(context, () => keepAttachment(picked, id), label: 'Guardando o arquivo…');
      await app.setAttachmentPath(id, kept);
    } catch (e) {
      app.deleteItem(id);
      if (context.mounted) showSnack(context, 'Não consegui guardar o arquivo: $e');
    }
  } else {
    final raw = await askText(context, title: 'Link do material', hint: 'https://…', ok: 'Continuar');
    if (raw == null || raw.trim().isEmpty || !context.mounted) return;
    final url = normalizeUrl(raw);
    final host = Uri.tryParse(url)?.host ?? '';
    final title = await askText(
      context,
      title: 'Nome do material',
      initial: host.replaceFirst('www.', ''),
      ok: 'Anexar',
    );
    if (title == null) return;
    app.addItem(folderId: folderId, kind: ItemKind.material, title: title, media: MediaType.link, url: url);
  }
}

/// Abre o material: o arquivo guardado neste aparelho ou o link.
Future<void> openMaterial(BuildContext context, AppState app, StudyItem it) async {
  final path = app.attachmentPath(it.id);
  if (path == null && it.url == null) {
    // Veio de outro aparelho: só o nome chegou pela nuvem.
    final again = await confirm(
      context,
      title: 'Arquivo em outro aparelho',
      message: '"${it.fileName ?? it.title}" foi anexado em outro aparelho. '
          'Arquivos grandes não vão para a nuvem. Deseja anexá-lo aqui também?',
      ok: 'Escolher arquivo',
    );
    if (!again || !context.mounted) return;
    final picked = await pickStudyFile();
    if (picked == null || !context.mounted) return;
    final kept = await runBusy(context, () => keepAttachment(picked, it.id), label: 'Guardando o arquivo…');
    await app.setAttachmentPath(it.id, kept);
    return;
  }
  final err = await openStudyContent(path: path, url: path == null ? it.url : null);
  if (err != null && context.mounted) showSnack(context, err);
}

class ItemDraft {
  final String folderId;
  final ItemKind kind;
  final String title;
  final String notes;
  final DateTime due;
  const ItemDraft(this.folderId, this.kind, this.title, this.notes, this.due);
}

/// Cria ou edita uma atividade ou prova. Com [folderId] fixo, a pasta não é
/// perguntada (uso dentro de uma pasta); sem ele, o usuário escolhe.
Future<void> editTaskFlow(
  BuildContext context,
  AppState app, {
  String? folderId,
  StudyItem? existing,
  ItemKind kind = ItemKind.activity,
}) async {
  final folders = app.folders;
  if (folders.isEmpty) {
    showSnack(context, 'Crie uma pasta primeiro para guardar atividades e provas.');
    return;
  }
  final draft = await showDialog<ItemDraft>(
    context: context,
    builder: (_) => _TaskDialog(
      folders: folders,
      fixedFolderId: folderId,
      existing: existing,
      initialKind: existing?.kind ?? kind,
    ),
  );
  if (draft == null) return;
  if (existing == null) {
    app.addItem(
      folderId: draft.folderId,
      kind: draft.kind,
      title: draft.title,
      notes: draft.notes,
      dueAt: draft.due.millisecondsSinceEpoch,
    );
  } else {
    app.updateItem(
      existing.id,
      folderId: draft.folderId,
      kind: draft.kind,
      title: draft.title,
      notes: draft.notes,
      dueAt: draft.due.millisecondsSinceEpoch,
      done: false,
    );
  }
}

class _TaskDialog extends StatefulWidget {
  final List<FolderInfo> folders;
  final String? fixedFolderId;
  final StudyItem? existing;
  final ItemKind initialKind;
  const _TaskDialog({
    required this.folders,
    required this.fixedFolderId,
    required this.existing,
    required this.initialKind,
  });

  @override
  State<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<_TaskDialog> {
  late final TextEditingController _title;
  late final TextEditingController _notes;
  late ItemKind _kind;
  late String _folderId;
  late DateTime _date;
  late TimeOfDay _time;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _title = TextEditingController(text: e?.title ?? '');
    _notes = TextEditingController(text: e?.notes ?? '');
    _kind = widget.initialKind == ItemKind.exam ? ItemKind.exam : ItemKind.activity;
    _folderId = widget.fixedFolderId ?? e?.folderId ?? widget.folders.first.id;
    final due = e?.due ?? DateTime.now().add(const Duration(days: 1));
    _date = DateTime(due.year, due.month, due.day);
    _time = e?.due != null ? TimeOfDay(hour: due.hour, minute: due.minute) : const TimeOfDay(hour: 9, minute: 0);
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  @override
  Widget build(BuildContext context) {
    final isExam = _kind == ItemKind.exam;
    final due = DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);
    return AlertDialog(
      title: Text(widget.existing == null ? 'Nova atividade ou prova' : 'Editar'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SegmentedButton<ItemKind>(
            segments: const [
              ButtonSegment(value: ItemKind.activity, icon: Icon(Icons.task_alt), label: Text('Atividade')),
              ButtonSegment(value: ItemKind.exam, icon: Icon(Icons.event_note), label: Text('Prova')),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            autofocus: true,
            decoration: InputDecoration(
              labelText: isExam ? 'Prova' : 'Atividade',
              hintText: isExam ? 'Ex.: Prova 1 — Capítulos 1 a 4' : 'Ex.: Lista de exercícios 3',
            ),
          ),
          if (widget.fixedFolderId == null) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _folderId,
              decoration: const InputDecoration(labelText: 'Pasta'),
              items: [
                for (final f in widget.folders) DropdownMenuItem(value: f.id, child: Text(f.title)),
              ],
              onChanged: (v) => setState(() => _folderId = v ?? _folderId),
            ),
          ],
          const SizedBox(height: 12),
          Text(isExam ? 'Data e hora da prova' : 'Prazo de entrega', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text('${weekdayName(due)}, ${formatDate(due)}'),
            ),
            OutlinedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule, size: 18),
              label: Text(formatTime(due)),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Observações (opcional)'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (_title.text.trim().isEmpty) return;
            Navigator.pop(context, ItemDraft(_folderId, _kind, _title.text, _notes.text, due));
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
