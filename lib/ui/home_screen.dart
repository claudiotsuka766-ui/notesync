import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../export/deliver.dart';
import '../export/pdf_export.dart';
import 'account_screen.dart';
import 'dialogs.dart';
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

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = Scope.of(context);
    final app = scope.app;
    return Scaffold(
      appBar: AppBar(
        title: const Text('NoteSync'),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(context, app),
        icon: const Icon(Icons.add),
        label: const Text('Novo caderno'),
      ),
      body: ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final books = app.notebooks;
          if (books.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.menu_book_outlined, size: 72, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 16),
                  const Text('Nenhum caderno ainda.', style: TextStyle(fontSize: 18)),
                  const SizedBox(height: 8),
                  const Text('Crie o primeiro para começar a escrever.', textAlign: TextAlign.center),
                ]),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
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
        },
      ),
    );
  }

  Future<void> _create(BuildContext context, AppState app) async {
    final title = await askText(context, title: 'Novo caderno', hint: 'Ex.: Redes de Computadores', ok: 'Criar');
    if (title == null) return;
    final color = notebookColors[app.notebooks.length % notebookColors.length];
    final id = app.createNotebook(title, color);
    await app.addPage(id);
  }
}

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
      final picked = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cor da capa'),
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
      if (picked != null) app.updateNotebook(nb.id, color: picked);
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
