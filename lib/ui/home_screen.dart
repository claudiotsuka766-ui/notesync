import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/study_models.dart';
import '../export/deliver.dart';
import '../export/pdf_export.dart';
import 'account_screen.dart';
import 'agenda_screen.dart';
import 'dialogs.dart';
import 'folder_screen.dart';
import 'notebook_screen.dart';
import 'scope.dart';
import 'sync_badge.dart';

const notebookColors = <int>[
  0xFF1F3A5F, // azul-marinho
  0xFF2E7D6B, // verde
  0xFF8E3B46, // vinho
  0xFFB7791F, // mostarda
  0xFF5B4B8A, // roxo
  0xFF37474F, // grafite
  0xFFC0563B, // terracota
  0xFF2B6CB0, // azul
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Ao voltar para o app, os avisos (que dependem da hora) são recalculados.
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scope = Scope.of(context);
    final app = scope.app;
    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 ? 'NoteSync' : 'Agenda'),
        actions: [
          SyncBadge(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AccountScreen()),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: _tab == 0
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              FloatingActionButton.small(
                heroTag: 'nova-pasta',
                tooltip: 'Nova pasta',
                onPressed: () => _createFolder(context, app),
                child: const Icon(Icons.create_new_folder_outlined),
              ),
              const SizedBox(height: 12),
              FloatingActionButton.extended(
                heroTag: 'novo-caderno',
                onPressed: () => _create(context, app),
                icon: const Icon(Icons.add),
                label: const Text('Novo caderno'),
              ),
            ])
          : FloatingActionButton.extended(
              heroTag: 'nova-tarefa',
              onPressed: () => newTaskFromAgenda(context, app),
              icon: const Icon(Icons.add_task),
              label: const Text('Atividade ou prova'),
            ),
      bottomNavigationBar: ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final n = app.alerts().length;
          return NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              const NavigationDestination(icon: Icon(Icons.folder_outlined), selectedIcon: Icon(Icons.folder), label: 'Pastas'),
              NavigationDestination(
                icon: Badge(label: Text('$n'), isLabelVisible: n > 0, child: const Icon(Icons.event_note_outlined)),
                selectedIcon: Badge(label: Text('$n'), isLabelVisible: n > 0, child: const Icon(Icons.event_note)),
                label: 'Agenda',
              ),
            ],
          );
        },
      ),
      body: _tab == 0
          ? _Library(app: app, onOpenAgenda: () => setState(() => _tab = 1))
          : const AgendaView(),
    );
  }

  Future<void> _create(BuildContext context, AppState app) async {
    final title = await askText(context, title: 'Novo caderno', hint: 'Ex.: Redes de Computadores', ok: 'Criar');
    if (title == null) return;
    final color = notebookColors[app.notebooks.length % notebookColors.length];
    final id = app.createNotebook(title, color);
    await app.addPage(id);
  }

  Future<void> _createFolder(BuildContext context, AppState app) async {
    final title = await askText(context, title: 'Nova pasta', hint: 'Ex.: Cálculo II', ok: 'Criar');
    if (title == null) return;
    final color = notebookColors[app.folders.length % notebookColors.length];
    final id = app.createFolder(title, color);
    if (context.mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => FolderScreen(folderId: id)));
    }
  }
}

/// Aba "Pastas": avisos, pastas do usuário e cadernos soltos.
class _Library extends StatelessWidget {
  final AppState app;
  final VoidCallback onOpenAgenda;
  const _Library({required this.app, required this.onOpenAgenda});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final folders = app.folders;
        final loose = app.notebooksIn(null);
        if (folders.isEmpty && loose.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.menu_book_outlined, size: 72, color: Theme.of(context).colorScheme.outline),
                const SizedBox(height: 16),
                const Text('Nenhum caderno ainda.', style: TextStyle(fontSize: 18)),
                const SizedBox(height: 8),
                const Text(
                  'Crie o primeiro para começar a escrever, ou uma pasta para organizar uma disciplina '
                  'com materiais, atividades e provas.',
                  textAlign: TextAlign.center,
                ),
              ]),
            ),
          );
        }
        final alerts = app.alerts();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 150),
          children: [
            if (alerts.isNotEmpty) _AlertsBanner(app: app, alerts: alerts, onTap: onOpenAgenda),
            if (folders.isNotEmpty) ...[
              const _SectionTitle('Pastas'),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 320,
                  mainAxisExtent: 96,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: folders.length,
                itemBuilder: (context, i) => _FolderCard(app: app, folder: folders[i]),
              ),
            ],
            if (loose.isNotEmpty) ...[
              _SectionTitle(folders.isEmpty ? 'Cadernos' : 'Cadernos soltos'),
              NotebookGrid(app: app, books: loose, shrink: true),
            ],
          ],
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 10),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
      );
}

class _AlertsBanner extends StatelessWidget {
  final AppState app;
  final List<StudyAlert> alerts;
  final VoidCallback onTap;
  const _AlertsBanner({required this.app, required this.alerts, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final names = {for (final f in app.folders) f.id: f.title};
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.notifications_active_outlined),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  alerts.length == 1 ? '1 aviso' : '${alerts.length} avisos',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const Icon(Icons.chevron_right),
            ]),
            const SizedBox(height: 6),
            for (final a in alerts.take(3)) AlertLine(alert: a, folderName: names[a.item.folderId], now: now),
            if (alerts.length > 3) Text('…e mais ${alerts.length - 3} na Agenda'),
          ]),
        ),
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  final AppState app;
  final FolderInfo folder;
  const _FolderCard({required this.app, required this.folder});

  @override
  Widget build(BuildContext context) {
    final color = Color(folder.color);
    final books = app.notebooksIn(folder.id).length;
    final items = app.itemsOf(folder.id);
    final materials = items.where((i) => i.isMaterial).length;
    final pending = items.where((i) => !i.isMaterial && !i.done).length;
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHigh,
      elevation: 1,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => FolderScreen(folderId: folder.id))),
        child: Row(children: [
          Container(width: 8, color: color),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Row(children: [
                  Icon(Icons.folder, color: color, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(folder.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  ),
                ]),
                const SizedBox(height: 6),
                Text(
                  '${books == 1 ? '1 caderno' : '$books cadernos'} • ${materials == 1 ? '1 material' : '$materials materiais'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (pending > 0)
                  Text(
                    pending == 1 ? '1 pendência' : '$pending pendências',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Grade de capas de cadernos.
class NotebookGrid extends StatelessWidget {
  final AppState app;
  final List<NotebookInfo> books;
  final bool shrink;
  const NotebookGrid({super.key, required this.app, required this.books, this.shrink = false});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: shrink,
      physics: shrink ? const NeverScrollableScrollPhysics() : null,
      padding: shrink ? EdgeInsets.zero : const EdgeInsets.fromLTRB(16, 16, 16, 96),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        childAspectRatio: 0.72,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
      ),
      itemCount: books.length,
      itemBuilder: (context, i) {
        final nb = books[i];
        return NotebookCover(
          notebook: nb,
          pages: app.pagesOf(nb.id).length,
          unlocked: app.isUnlocked(nb.id),
          onTap: () => openNotebook(context, app, nb),
          onLongPress: () => showNotebookMenu(context, app, nb),
        );
      },
    );
  }
}

Future<int?> pickColor(BuildContext context, String title) => showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Wrap(spacing: 12, runSpacing: 12, children: [
          for (final col in notebookColors)
            InkWell(
              onTap: () => Navigator.pop(ctx, col),
              customBorder: const CircleBorder(),
              child: CircleAvatar(backgroundColor: Color(col), radius: 20),
            ),
        ]),
      ),
    );

Future<void> openNotebook(BuildContext context, AppState app, NotebookInfo nb) async {
  if (!await ensureUnlocked(context, app, nb)) return;
  if (!context.mounted) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => NotebookScreen(notebookId: nb.id)));
}

/// Pede a senha se o caderno estiver protegido. Devolve true se liberado.
Future<bool> ensureUnlocked(BuildContext context, AppState app, NotebookInfo nb) async {
  if (app.canOpen(nb.id)) return true;
  while (context.mounted) {
    final pw = await askPassword(context, title: 'Abrir "${nb.title}"');
    if (pw == null || !context.mounted) return false;
    final ok = await runBusy(context, () => app.unlock(nb.id, pw), label: 'Conferindo a senha…');
    if (ok) return true;
    if (context.mounted) showSnack(context, 'Senha incorreta.');
  }
  return false;
}

Future<void> showNotebookMenu(BuildContext context, AppState app, NotebookInfo nb) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text(nb.title, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        ListTile(
          leading: const Icon(Icons.edit_outlined),
          title: const Text('Renomear'),
          onTap: () => Navigator.pop(ctx, 'rename'),
        ),
        ListTile(
          leading: const Icon(Icons.palette_outlined),
          title: const Text('Mudar cor'),
          onTap: () => Navigator.pop(ctx, 'color'),
        ),
        ListTile(
          leading: const Icon(Icons.drive_file_move_outlined),
          title: const Text('Mover para pasta'),
          onTap: () => Navigator.pop(ctx, 'move'),
        ),
        ListTile(
          leading: Icon(nb.isProtected ? Icons.key_outlined : Icons.lock_outline),
          title: Text(nb.isProtected ? 'Trocar senha' : 'Proteger com senha'),
          onTap: () => Navigator.pop(ctx, 'password'),
        ),
        if (nb.isProtected)
          ListTile(
            leading: const Icon(Icons.lock_open_outlined),
            title: const Text('Remover senha'),
            onTap: () => Navigator.pop(ctx, 'unprotect'),
          ),
        ListTile(
          leading: const Icon(Icons.picture_as_pdf_outlined),
          title: const Text('Exportar PDF'),
          onTap: () => Navigator.pop(ctx, 'pdf'),
        ),
        ListTile(
          leading: Icon(Icons.delete_outline, color: Theme.of(ctx).colorScheme.error),
          title: const Text('Excluir caderno'),
          onTap: () => Navigator.pop(ctx, 'delete'),
        ),
      ]),
    ),
  );
  if (action == null || !context.mounted) return;

  switch (action) {
    case 'rename':
      final t = await askText(context, title: 'Renomear caderno', initial: nb.title);
      if (t != null) app.updateNotebook(nb.id, title: t);
    case 'color':
      final picked = await pickColor(context, 'Cor da capa');
      if (picked != null) app.updateNotebook(nb.id, color: picked);
    case 'move':
      final folders = app.folders;
      if (folders.isEmpty) {
        showSnack(context, 'Crie uma pasta primeiro (botão de pasta na tela inicial).');
        return;
      }
      final target = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Mover para'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Row(children: [Icon(Icons.home_outlined), SizedBox(width: 12), Text('Sem pasta (tela inicial)')]),
            ),
            for (final f in folders)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, f.id),
                child: Row(children: [Icon(Icons.folder, color: Color(f.color)), const SizedBox(width: 12), Expanded(child: Text(f.title))]),
              ),
          ],
        ),
      );
      if (target != null) app.moveNotebook(nb.id, target.isEmpty ? null : target);
    case 'password':
      if (!await ensureUnlocked(context, app, nb) || !context.mounted) return;
      final pw = await askPassword(
        context,
        title: nb.isProtected ? 'Nova senha' : 'Proteger "${nb.title}"',
        message: 'O conteúdo será cifrado neste aparelho e na nuvem. '
            'Se esquecer a senha, ninguém conseguirá recuperar as páginas.',
        confirmField: true,
      );
      if (pw == null || !context.mounted) return;
      await runBusy(context, () => app.setPassword(nb.id, pw), label: 'Cifrando as páginas…');
      if (context.mounted) showSnack(context, 'Caderno protegido com senha.');
    case 'unprotect':
      if (!await ensureUnlocked(context, app, nb) || !context.mounted) return;
      final remove = await confirm(
        context,
        title: 'Remover senha?',
        message: 'As páginas voltarão a ficar sem cifra, no aparelho e na nuvem.',
        ok: 'Remover',
      );
      if (!remove || !context.mounted) return;
      await runBusy(context, () => app.removePassword(nb.id), label: 'Removendo a proteção…');
    case 'pdf':
      if (!await ensureUnlocked(context, app, nb) || !context.mounted) return;
      await exportNotebookPdf(context, app, nb.id);
    case 'delete':
      final del = await confirm(
        context,
        title: 'Excluir "${nb.title}"?',
        message: 'O caderno e todas as páginas serão apagados em todos os aparelhos.',
        ok: 'Excluir',
        danger: true,
      );
      if (del) app.deleteNotebook(nb.id);
  }
}

Future<void> exportNotebookPdf(BuildContext context, AppState app, String notebookId) async {
  final nb = app.notebook(notebookId);
  if (nb == null) return;
  final bytes = await runBusy(context, () async {
    final pages = <PageContent>[];
    for (final p in app.pagesOf(notebookId)) {
      final c = await app.loadContent(p.id);
      if (c != null) pages.add(c);
    }
    return PdfExporter.build(title: nb.title, pages: pages);
  }, label: 'Gerando o PDF…');
  if (context.mounted) await deliverPdf(context, bytes, nb.title);
}

class NotebookCover extends StatelessWidget {
  final NotebookInfo notebook;
  final int pages;
  final bool unlocked;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const NotebookCover({
    super.key,
    required this.notebook,
    required this.pages,
    required this.unlocked,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final color = Color(notebook.color);
    return Material(
      color: color,
      elevation: 3,
      borderRadius: const BorderRadius.horizontal(left: Radius.circular(6), right: Radius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onLongPress,
        child: Stack(children: [
          Positioned(
            left: 10,
            top: 0,
            bottom: 0,
            child: Container(width: 3, color: Colors.black.withValues(alpha: 0.18)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDFBF4),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  notebook.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF1E2A38)),
                ),
              ),
              const Spacer(),
              Row(children: [
                Text(
                  pages == 1 ? '1 página' : '$pages páginas',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12),
                ),
                const Spacer(),
                if (notebook.isProtected)
                  Icon(unlocked ? Icons.lock_open : Icons.lock, color: Colors.white, size: 18),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
