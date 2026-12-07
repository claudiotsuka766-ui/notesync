import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/geometry.dart';
import '../core/models.dart';
import '../export/deliver.dart';
import '../export/pdf_export.dart';
import 'dialogs.dart';
import 'painters.dart';
import 'scope.dart';

enum Tool { text, pen, highlighter, eraser }

const _penColors = <int>[0xFF1A1A1A, 0xFF1E4FA8, 0xFFC62828, 0xFF2E7D32, 0xFF6A1B9A];
const _highlightColors = <int>[0xFFFFE066, 0xFF8BE38B, 0xFFFF9EC7, 0xFF8FD3FF];
const _penWidths = <double>[0.0022, 0.0035, 0.0060];

class PageEditorScreen extends StatefulWidget {
  final String pageId;
  final String notebookId;
  const PageEditorScreen({super.key, required this.pageId, required this.notebookId});

  @override
  State<PageEditorScreen> createState() => _PageEditorScreenState();
}

class _PageEditorScreenState extends State<PageEditorScreen> {
  AppState? _app;
  PageContent? _c;
  int _version = 0;
  bool _dirty = false;
  bool _saving = false;
  Timer? _saveTimer;
  Future<void> _queue = Future.value();

  final _title = TextEditingController();
  final _body = TextEditingController();
  final _undo = <List<Stroke>>[];
  final _redo = <List<Stroke>>[];

  Tool _tool = Tool.text;
  int _penColor = _penColors.first;
  int _hlColor = _highlightColors.first;
  double _penWidth = _penWidths[1];

  Stroke? _active;
  int? _pointer;
  bool _erasing = false;
  bool _eraseChanged = false;
  final _tick = ValueNotifier<int>(0);
  int _rev = 0;
  bool _leaving = false;

  String get _id => widget.pageId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_app == null) {
      final app = Scope.of(context).app;
      _app = app;
      app.addListener(_onApp);
      app.addBeforeLock(_flush);
      _tryLoad();
    }
  }

  @override
  void dispose() {
    final app = _app;
    if (app != null) {
      app.removeListener(_onApp);
      app.removeBeforeLock(_flush);
      _flush();
    }
    _saveTimer?.cancel();
    _tick.dispose();
    super.dispose();
  }

  void _tryLoad() {
    if (_c != null) return;
    final c = _app!.contentOf(_id);
    if (c != null) _load(c);
  }

  void _load(PageContent c) {
    _c = c.copy();
    _version = _app!.versionOf(_id);
    _title.text = c.title;
    _body.text = c.text;
    _undo.clear();
    _redo.clear();
    _rev++;
    if (mounted) setState(() {});
  }

  void _onApp() {
    if (!mounted || _leaving) return;
    final app = _app!;
    if (app.page(_id) == null || !app.canOpen(widget.notebookId)) {
      _leaving = true;
      _dirty = false;
      Navigator.of(context).maybePop();
      return;
    }
    if (_c == null) {
      _tryLoad();
      setState(() {});
      return;
    }
    final v = app.versionOf(_id);
    if (v != _version && !_dirty && !_saving && app.lastEditorOf(_id) != app.deviceId) {
      final c = app.contentOf(_id);
      if (c != null) {
        _load(c);
        showSnack(context, 'Página atualizada por outro aparelho.');
      }
    }
  }

  // ---------- Salvamento ----------

  void _changed() {
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), _flush);
  }

  Future<void> _flush() {
    _saveTimer?.cancel();
    return _queue = _queue.then((_) => _save());
  }

  Future<void> _save() async {
    final c = _c;
    final app = _app;
    if (!_dirty || c == null || app == null) return;
    c
      ..title = _title.text
      ..text = _body.text;
    _dirty = false;
    _saving = true;
    try {
      final out = await app.savePage(_id, c, expectedVersion: _version);
      if (out.copyId != null) {
        final remote = await app.loadContent(_id);
        if (remote != null) _load(remote);
        if (mounted) {
          showSnack(
            context,
            'Outro aparelho alterou esta página. Sua versão foi salva como cópia.',
          );
        }
      } else {
        _version = out.version;
      }
    } on LockedNotebookException {
      _dirty = true;
    } catch (e) {
      _dirty = true;
      if (mounted) showSnack(context, 'Não foi possível salvar: $e');
    } finally {
      _saving = false;
    }
  }

  // ---------- Desenho ----------

  bool get _inkMode => _tool != Tool.text;

  static bool _isStylus(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;

  double _pressure(PointerEvent e) {
    if (!_isStylus(e)) return 0.5;
    final lo = e.pressureMin;
    final hi = e.pressureMax;
    if (hi <= lo) return 0.5;
    return ((e.pressure - lo) / (hi - lo)).clamp(0.0, 1.0);
  }

  InkPoint _point(PointerEvent e, Size size) => InkPoint(
        (e.localPosition.dx / size.width).clamp(0.0, 1.0),
        (e.localPosition.dy / size.height).clamp(0.0, 1.0),
        _pressure(e),
      );

  void _pushUndo() {
    _undo.add(List.of(_c!.strokes));
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  void _down(PointerDownEvent e, Size size) {
    final app = _app!;
    if (_c == null || _pointer != null || !_inkMode) return;
    if (app.stylusOnly && !_isStylus(e)) return;
    _pointer = e.pointer;
    final eraser = _tool == Tool.eraser ||
        e.kind == PointerDeviceKind.invertedStylus ||
        (e.buttons & kSecondaryStylusButton) != 0;
    if (eraser) {
      _erasing = true;
      _eraseChanged = false;
      _pushUndo();
      _eraseAt(e.localPosition, size);
      return;
    }
    final hl = _tool == Tool.highlighter;
    _active = Stroke(
      points: [_point(e, size)],
      color: hl ? _hlColor : _penColor,
      width: hl ? 0.022 : _penWidth,
      highlighter: hl,
      pressure: !hl && app.pressureEnabled && _isStylus(e),
    );
    setState(() {});
  }

  void _move(PointerMoveEvent e, Size size) {
    if (e.pointer != _pointer) return;
    if (_erasing) {
      _eraseAt(e.localPosition, size);
      return;
    }
    final s = _active;
    if (s == null) return;
    final p = _point(e, size);
    final last = s.points.last;
    final dx = (p.x - last.x) * size.width;
    final dy = (p.y - last.y) * size.height;
    if (dx * dx + dy * dy < 1.2) return;
    s.points.add(p);
    _tick.value++;
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_erasing) {
      _erasing = false;
      if (_eraseChanged) {
        _changed();
      } else if (_undo.isNotEmpty) {
        _undo.removeLast();
      }
      setState(() {});
      return;
    }
    final s = _active;
    _active = null;
    if (s == null) return;
    _pushUndo();
    _c!.strokes = [..._c!.strokes, Stroke(
      points: List.unmodifiable(s.points),
      color: s.color,
      width: s.width,
      highlighter: s.highlighter,
      pressure: s.pressure,
    )];
    _rev++;
    _changed();
    setState(() {});
  }

  void _eraseAt(Offset pos, Size size) {
    final c = _c!;
    final radius = 0.012 * size.width;
    final keep = <Stroke>[];
    var removed = false;
    for (final s in c.strokes) {
      final reach = radius + s.width * size.width / 2;
      final hit = s.points.any((p) {
        final dx = p.x * size.width - pos.dx;
        final dy = p.y * size.height - pos.dy;
        return dx * dx + dy * dy <= reach * reach;
      });
      if (hit) {
        removed = true;
      } else {
        keep.add(s);
      }
    }
    if (removed) {
      c.strokes = keep;
      _eraseChanged = true;
      _rev++;
      setState(() {});
    }
  }

  void _undoInk() {
    if (_undo.isEmpty || _c == null) return;
    _redo.add(List.of(_c!.strokes));
    setState(() {
      _c!.strokes = _undo.removeLast();
      _rev++;
    });
    _changed();
  }

  void _redoInk() {
    if (_redo.isEmpty || _c == null) return;
    _undo.add(List.of(_c!.strokes));
    setState(() {
      _c!.strokes = _redo.removeLast();
      _rev++;
    });
    _changed();
  }

  // ---------- Ações ----------

  Future<void> _exportPdf() async {
    final c = _c;
    if (c == null) return;
    c
      ..title = _title.text
      ..text = _body.text;
    final name = c.title.isEmpty ? 'Página NoteSync' : c.title;
    final bytes = await runBusy(
      context,
      () => PdfExporter.build(title: name, pages: [c.copy()]),
      label: 'Gerando o PDF…',
    );
    if (mounted) await deliverPdf(context, bytes, name);
  }

  Future<void> _menu(String action) async {
    final app = _app!;
    switch (action) {
      case 'stylus':
        app.stylusOnly = !app.stylusOnly;
      case 'pressure':
        app.pressureEnabled = !app.pressureEnabled;
      case 'resolved':
        await _flush();
        app.markResolved(_id);
        _version = app.versionOf(_id);
      case 'delete':
        final ok = await confirm(
          context,
          title: 'Excluir página?',
          message: 'A página será apagada em todos os aparelhos.',
          ok: 'Excluir',
          danger: true,
        );
        if (ok) {
          _dirty = false;
          app.deletePage(_id);
        }
      default:
        if (action.startsWith('paper:') && _c != null) {
          setState(() => _c!.paper = paperFromName(action.substring(6)));
          _changed();
        }
    }
    if (mounted) setState(() {});
  }

  // ---------- Interface ----------

  @override
  Widget build(BuildContext context) {
    final app = _app!;
    final c = _c;
    final conflict = app.page(_id)?.conflictOf != null;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) => _flush(),
      child: Scaffold(
        backgroundColor: const Color(0xFFE7E4DC),
        appBar: AppBar(
          title: const Text('Página'),
          actions: [
            IconButton(
              tooltip: 'Desfazer traço',
              onPressed: _undo.isEmpty ? null : _undoInk,
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              tooltip: 'Refazer traço',
              onPressed: _redo.isEmpty ? null : _redoInk,
              icon: const Icon(Icons.redo),
            ),
            IconButton(
              tooltip: 'Exportar PDF',
              onPressed: c == null ? null : _exportPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined),
            ),
            PopupMenuButton<String>(
              onSelected: _menu,
              itemBuilder: (_) => [
                for (final p in PaperStyle.values)
                  CheckedPopupMenuItem(
                    value: 'paper:${p.name}',
                    checked: c?.paper == p,
                    child: Text(const {
                      PaperStyle.lined: 'Papel pautado',
                      PaperStyle.grid: 'Papel quadriculado',
                      PaperStyle.dotted: 'Papel pontilhado',
                      PaperStyle.blank: 'Papel liso',
                    }[p]!),
                  ),
                const PopupMenuDivider(),
                CheckedPopupMenuItem(
                  value: 'stylus',
                  checked: app.stylusOnly,
                  child: const Text('Desenhar só com caneta (ignorar a palma)'),
                ),
                CheckedPopupMenuItem(
                  value: 'pressure',
                  checked: app.pressureEnabled,
                  child: const Text('Espessura pela pressão da caneta'),
                ),
                const PopupMenuDivider(),
                if (conflict)
                  const PopupMenuItem(value: 'resolved', child: Text('Marcar conflito como resolvido')),
                const PopupMenuItem(value: 'delete', child: Text('Excluir página')),
              ],
            ),
          ],
        ),
        body: c == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                if (conflict)
                  MaterialBanner(
                    content: const Text(
                      'Esta é uma cópia criada quando dois aparelhos editaram a mesma página. '
                      'Compare com a original e apague a que não quiser.',
                    ),
                    leading: const Icon(Icons.call_split, color: Colors.orange),
                    actions: [
                      TextButton(onPressed: () => _menu('resolved'), child: const Text('Resolvido')),
                    ],
                  ),
                Expanded(
                  child: LayoutBuilder(builder: (context, box) {
                    final w = math.max(
                      120.0,
                      math.min(box.maxWidth - 16, (box.maxHeight - 16) / PageGeometry.aspect),
                    );
                    final size = Size(w, w * PageGeometry.aspect);
                    return Center(child: SizedBox.fromSize(size: size, child: _sheet(c, size)));
                  }),
                ),
                _toolbar(),
              ]),
      ),
    );
  }

  Widget _sheet(PageContent c, Size size) {
    final w = size.width;
    final s = PageGeometry.lineSpacing * w;
    final font = s * PageGeometry.fontRatio;
    final left = PageGeometry.leftMargin * w + 0.01 * w;
    final right = PageGeometry.rightMargin * w;
    const ink = Color(0xFF1E2A38);
    final editable = _tool == Tool.text;

    return Material(
      elevation: 3,
      color: paperColor,
      child: ClipRect(
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: PaperPainter(c.paper))),
          Positioned(
            left: left,
            right: right,
            top: PageGeometry.titleTop * w,
            height: s * 1.7,
            child: TextField(
              controller: _title,
              readOnly: !editable,
              maxLines: 1,
              style: TextStyle(fontSize: font * 1.25, fontWeight: FontWeight.w700, color: ink),
              decoration: const InputDecoration.collapsed(hintText: 'Título'),
              onChanged: (_) => _changed(),
            ),
          ),
          Positioned(
            left: left,
            right: right,
            top: PageGeometry.firstLine * w - s,
            bottom: PageGeometry.bottomMargin * w,
            child: TextField(
              controller: _body,
              readOnly: !editable,
              maxLines: null,
              expands: true,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              style: TextStyle(fontSize: font, height: s / font, color: ink),
              strutStyle: StrutStyle(fontSize: font, height: s / font, forceStrutHeight: true),
              decoration: const InputDecoration.collapsed(hintText: 'Escreva aqui…'),
              onChanged: (_) => _changed(),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !_inkMode,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _down(e, size),
                onPointerMove: (e) => _move(e, size),
                onPointerUp: _up,
                onPointerCancel: _up,
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: size,
                    painter: InkPainter(c.strokes, _rev),
                    foregroundPainter: ActiveStrokePainter(_active, _tick),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _toolbar() {
    final scheme = Theme.of(context).colorScheme;
    Widget colorDot(int color, bool selected, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Color(color),
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? scheme.primary : Colors.black12,
                  width: selected ? 3 : 1,
                ),
              ),
            ),
          ),
        );

    return Material(
      color: scheme.surface,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            SegmentedButton<Tool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: Tool.text, icon: Icon(Icons.text_fields), tooltip: 'Texto'),
                ButtonSegment(value: Tool.pen, icon: Icon(Icons.edit), tooltip: 'Caneta'),
                ButtonSegment(value: Tool.highlighter, icon: Icon(Icons.border_color), tooltip: 'Marca-texto'),
                ButtonSegment(value: Tool.eraser, icon: Icon(Icons.cleaning_services_outlined), tooltip: 'Borracha'),
              ],
              selected: {_tool},
              onSelectionChanged: (s) {
                FocusScope.of(context).unfocus();
                setState(() => _tool = s.first);
              },
            ),
            const SizedBox(width: 12),
            if (_tool == Tool.pen) ...[
              for (final col in _penColors)
                colorDot(col, col == _penColor, () => setState(() => _penColor = col)),
              const SizedBox(width: 10),
              for (final wd in _penWidths)
                IconButton(
                  tooltip: 'Espessura',
                  isSelected: wd == _penWidth,
                  onPressed: () => setState(() => _penWidth = wd),
                  icon: Container(
                    width: 22,
                    height: 4 + wd * 1400,
                    decoration: BoxDecoration(
                      color: wd == _penWidth ? scheme.primary : scheme.outline,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
            if (_tool == Tool.highlighter)
              for (final col in _highlightColors)
                colorDot(col, col == _hlColor, () => setState(() => _hlColor = col)),
            if (_tool == Tool.eraser)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('Passe sobre o traço para apagar'),
              ),
          ]),
        ),
      ),
    );
  }
}
