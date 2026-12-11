import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/study_models.dart';
import 'dialogs.dart';
import 'home_screen.dart';
import 'scope.dart';
import 'study_flows.dart';
import 'study_widgets.dart';

/// Uma pasta (disciplina): cadernos, materiais de aula e atividades/provas.
class FolderScreen extends StatefulWidget {
  final String folderId;
  const FolderScreen({super.key, required this.folderId});

  @override
  State<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends State<FolderScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this)..addListener(_onTab);

  void _onTab() {
    if (!_tabs.indexIsChanging) setState(() {});
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context).app;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final folder = app.folder(widget.folderId);
        if (folder == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('Pasta excluída.')));
        }
        final now = DateTime.now();
        final books = app.notebooksIn(folder.id);
        final materials = app.itemsOf(folder.id, kind: ItemKind.material);
        final tasks = [
          for (final it in app.itemsOf(folder.id))
            if (!it.isMaterial) it,
        ];
        final pending = tasks.where((t) => !t.done).length;
        return Scaffold(
          appBar: AppBar(
            title: Text(folder.title),
            actions: [
              IconButton(
                tooltip: 'Opções da pasta',
                icon: const Icon(Icons.more_vert),
                onPressed: () => _folderMenu(context, app, folder),
              ),
            ],
            bottom: TabBar(
              controller: _tabs,
              tabs: [
                Tab(icon: const Icon(Icons.menu_book_outlined), text: 'Cadernos (${books.length})'),
                Tab(icon: const Icon(Icons.folder_copy_outlined), text: 'Materiais (${materials.length})'),
                Tab(icon: const Icon(Icons.checklist), text: 'Atividades e provas ($pending)'),
              ],
            ),
          ),
          floatingActionButton: _fab(context, app, folder),
          body: TabBarView(
            controller: _tabs,
            children: [
              _BooksTab(app: app, books: books),
              _list(
                empty: 'Nenhum material ainda.\nAnexe vídeos, PDFs, slides ou links das aulas.',
                icon: Icons.folder_copy_outlined,
                children: [for (final m in materials) MaterialTile(app: app, item: m)],
              ),
              _list(
                empty: 'Nenhuma atividade ou prova.\nCadastre prazos e datas: o app avisa quando chegarem.',
                icon: Icons.checklist,
                children: [for (final t in tasks) TaskTile(app: app, item: t, now: now)],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _fab(BuildContext context, AppState app, FolderInfo folder) {
    switch (_tabs.index) {
      case 0:
        return FloatingActionButton.extended(
          onPressed: () async {
            final title = await askText(context, title: 'Novo caderno em "${folder.title}"', hint: 'Ex.: Aula 1', ok: 'Criar');
            if (title == null) return;
            final id = app.createNotebook(title, folder.color);
            app.moveNotebook(id, folder.id);
            await app.addPage(id);
          },
          icon: const Icon(Icons.add),
          label: const Text('Novo caderno'),
        );
      case 1:
        return FloatingActionButton.extended(
          onPressed: () => addMaterialFlow(context, app, folder.id),
          icon: const Icon(Icons.attach_file),
          label: const Text('Anexar material'),
        );
      default:
        return FloatingActionButton.extended(
          onPressed: () => editTaskFlow(context, app, folderId: folder.id),
          icon: const Icon(Icons.add_task),
          label: const Text('Atividade ou prova'),
        );
    }
  }

  Widget _list({required String empty, required IconData icon, required List<Widget> children}) {
    if (children.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 64, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(empty, textAlign: TextAlign.center),
          ]),
        ),
      );
    }
    return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: children);
  }

  Future<void> _folderMenu(BuildContext context, AppState app, FolderInfo folder) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Renomear'), onTap: () => Navigator.pop(ctx, 'rename')),
          ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('Mudar cor'), onTap: () => Navigator.pop(ctx, 'color')),
          ListTile(
            leading: Icon(Icons.delete_outline, color: Theme.of(ctx).colorScheme.error),
            title: const Text('Excluir pasta'),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ]),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'rename':
        final t = await askText(context, title: 'Renomear pasta', initial: folder.title);
        if (t != null) app.updateFolder(folder.id, title: t);
      case 'color':
        final c = await pickColor(context, 'Cor da pasta');
        if (c != null) app.updateFolder(folder.id, color: c);
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Excluir "${folder.title}"?',
          message: 'Materiais, atividades e provas da pasta serão apagados em todos os aparelhos. '
              'Os cadernos não são apagados: voltam para a tela inicial.',
          ok: 'Excluir pasta',
          danger: true,
        );
        if (ok) {
          app.deleteFolder(folder.id);
          if (context.mounted) Navigator.pop(context);
        }
    }
  }
}

class _BooksTab extends StatelessWidget {
  final AppState app;
  final List<NotebookInfo> books;
  const _BooksTab({required this.app, required this.books});

  @override
  Widget build(BuildContext context) {
    if (books.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.menu_book_outlined, size: 64, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            const Text(
              'Nenhum caderno nesta pasta.\nCrie um aqui ou mova um existente pelo menu do caderno.',
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      );
    }
    return NotebookGrid(app: app, books: books);
  }
}
