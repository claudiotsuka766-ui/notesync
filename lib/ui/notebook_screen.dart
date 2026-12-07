import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/geometry.dart';
import '../core/models.dart';
import 'dialogs.dart';
import 'home_screen.dart';
import 'page_editor.dart';
import 'painters.dart';
import 'scope.dart';

class NotebookScreen extends StatelessWidget {
  final String notebookId;
  const NotebookScreen({super.key, required this.notebookId});

  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context).app;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final nb = app.notebook(notebookId);
        if (nb == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('Caderno excluído.')));
        }
        final open = app.canOpen(notebookId);
        final pages = open ? app.pagesOf(notebookId) : const <PageInfo>[];
        return Scaffold(
          appBar: AppBar(
            title: Text(nb.title),
            actions: [
              if (open)
                IconButton(
                  tooltip: 'Exportar PDF',
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  onPressed: () => exportNotebookPdf(context, app, notebookId),
                ),
              if (nb.isProtected && open)
                IconButton(
                  tooltip: 'Bloquear agora',
                  icon: const Icon(Icons.lock_outline),
                  onPressed: () => app.lock(notebookId),
                ),
              IconButton(
                tooltip: 'Opções',
                icon: const Icon(Icons.more_vert),
                onPressed: () => showNotebookMenu(context, app, nb),
              ),
            ],
          ),
          floatingActionButton: open
              ? FloatingActionButton.extended(
                  onPressed: () async {
                    final id = await app.addPage(notebookId);
                    if (context.mounted) _openPage(context, id);
                  },
                  icon: const Icon(Icons.note_add_outlined),
                  label: const Text('Nova página'),
                )
              : null,
          body: !open
              ? _LockedView(onUnlock: () => ensureUnlocked(context, app, nb))
              : pages.isEmpty
                  ? const Center(child: Text('Nenhuma página. Toque em "Nova página".'))
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        childAspectRatio: 1 / PageGeometry.aspect * 0.92,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                      ),
                      itemCount: pages.length,
                      itemBuilder: (context, i) => _PageTile(
                        app: app,
                        info: pages[i],
                        number: i + 1,
                        onOpen: () => _openOrRecover(context, app, pages[i]),
                      ),
                    ),
        );
      },
    );
  }

  void _openPage(BuildContext context, String pageId) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PageEditorScreen(pageId: pageId, notebookId: notebookId)),
    );
  }

  Future<void> _openOrRecover(BuildContext context, AppState app, PageInfo p) async {
    if (app.isStale(p.id)) {
      final pw = await askPassword(
        context,
        title: 'Página com senha anterior',
        message: 'Esta página foi protegida com uma senha antiga do caderno. '
            'Digite essa senha para recuperá-la.',
      );
      if (pw == null || !context.mounted) return;
      final ok = await runBusy(context, () => app.unlockStalePage(p.id, pw));
      if (!context.mounted) return;
      if (!ok) {
        showSnack(context, 'Senha incorreta.');
        return;
      }
    }
    if (context.mounted) _openPage(context, p.id);
  }
}

class _LockedView extends StatelessWidget {
  final VoidCallback onUnlock;
  const _LockedView({required this.onUnlock});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.lock, size: 64, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 12),
        const Text('Caderno protegido'),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onUnlock,
          icon: const Icon(Icons.lock_open),
          label: const Text('Desbloquear'),
        ),
      ]),
    );
  }
}

class _PageTile extends StatelessWidget {
  final AppState app;
  final PageInfo info;
  final int number;
  final VoidCallback onOpen;

  const _PageTile({required this.app, required this.info, required this.number, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final content = app.contentOf(info.id);
    final stale = app.isStale(info.id);
    final title = (content?.title.isNotEmpty ?? false) ? content!.title : 'Página $number';
    return Column(children: [
      Expanded(
        child: Material(
          elevation: 2,
          borderRadius: BorderRadius.circular(4),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpen,
            onLongPress: () => _menu(context),
            onSecondaryTap: () => _menu(context),
            child: AspectRatio(
              aspectRatio: 1 / PageGeometry.aspect,
              child: content == null
                  ? Container(
                      color: paperColor,
                      alignment: Alignment.center,
                      child: stale
                          ? const Icon(Icons.key_off_outlined)
                          : const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : Stack(fit: StackFit.expand, children: [
                      CustomPaint(painter: PaperPainter(content.paper)),
                      CustomPaint(painter: InkPainter(content.strokes, info.updatedAt)),
                      if (content.text.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(22, 26, 8, 8),
                          child: Text(
                            content.text,
                            overflow: TextOverflow.fade,
                            style: const TextStyle(fontSize: 6.5, height: 1.5, color: Color(0xFF1E2A38)),
                          ),
                        ),
                    ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Row(children: [
        if (info.conflictOf != null)
          const Padding(
            padding: EdgeInsets.only(right: 4),
            child: Icon(Icons.call_split, size: 16, color: Colors.orange),
          ),
        Expanded(
          child: Text(
            info.conflictOf != null ? '$title (cópia de conflito)' : title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ]),
    ]);
  }

  Future<void> _menu(BuildContext context) async {
    final ok = await confirm(
      context,
      title: 'Excluir página $number?',
      message: 'A página será apagada em todos os aparelhos.',
      ok: 'Excluir',
      danger: true,
    );
    if (ok) app.deletePage(info.id);
  }
}
