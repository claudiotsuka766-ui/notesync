import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/geometry.dart';
import '../core/models.dart';

/// Gera PDF fiel ao caderno: papel, texto e desenhos em vetor
/// (os traços continuam nítidos em qualquer zoom e na impressão).
class PdfExporter {
  static const _paperColor = PdfColor.fromInt(0xFFFDFBF4);
  static const _lineColor = PdfColor.fromInt(0xFFB9D3E6);
  static const _marginColor = PdfColor.fromInt(0xFFE8A3A3);

  static Future<Uint8List> build({
    required String title,
    required List<PageContent> pages,
  }) async {
    final doc = pw.Document(title: title, creator: 'NoteSync', author: 'NoteSync');
    const fmt = PdfPageFormat.a4;
    for (final page in pages) {
      final overflow = _estimateLines(page.text, fmt.width) > PageGeometry.linesPerPage();
      doc.addPage(pw.Page(
        pageFormat: fmt,
        margin: pw.EdgeInsets.zero,
        build: (ctx) => _sheet(page, fmt),
      ));
      if (overflow) {
        doc.addPage(pw.MultiPage(
          pageFormat: fmt,
          margin: const pw.EdgeInsets.all(48),
          build: (ctx) => [
            pw.Text(
              page.title.isEmpty ? 'Continuação do texto' : '${page.title} — texto completo',
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 12),
            for (final para in page.text.split('\n'))
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Text(para.isEmpty ? ' ' : para, style: const pw.TextStyle(fontSize: 11)),
              ),
          ],
        ));
      }
    }
    return doc.save();
  }

  static int _estimateLines(String text, double pageWidth) {
    final w = pageWidth;
    final font = PageGeometry.lineSpacing * w * PageGeometry.fontRatio;
    final usable = w * (1 - PageGeometry.leftMargin - PageGeometry.rightMargin - 0.01);
    final charsPerLine = (usable / (font * 0.5)).floor().clamp(10, 400);
    var lines = 0;
    for (final para in text.split('\n')) {
      lines += para.isEmpty ? 1 : (para.length / charsPerLine).ceil();
    }
    return lines;
  }

  static pw.Widget _sheet(PageContent page, PdfPageFormat fmt) {
    final w = fmt.width;
    final h = fmt.height;
    final s = PageGeometry.lineSpacing * w;
    final font = s * PageGeometry.fontRatio;
    final left = PageGeometry.leftMargin * w + 0.01 * w;
    final right = PageGeometry.rightMargin * w;
    final bodyTop = PageGeometry.firstLine * w - s + (s - font) * 0.55;
    final lines = PageGeometry.linesPerPage();

    return pw.SizedBox(
      width: w,
      height: h,
      child: pw.Stack(children: [
        pw.CustomPaint(
          size: PdfPoint(w, h),
          painter: (canvas, size) => _paintPaper(canvas, size, page.paper),
        ),
        if (page.title.isNotEmpty)
          pw.Positioned(
            left: left,
            top: PageGeometry.titleTop * w,
            child: pw.SizedBox(
              width: w - left - right,
              child: pw.Text(
                page.title,
                maxLines: 1,
                overflow: pw.TextOverflow.clip,
                style: pw.TextStyle(fontSize: font * 1.25, fontWeight: pw.FontWeight.bold),
              ),
            ),
          ),
        if (page.text.isNotEmpty)
          pw.Positioned(
            left: left,
            top: bodyTop,
            child: pw.SizedBox(
              width: w - left - right,
              child: pw.Text(
                page.text,
                maxLines: lines,
                overflow: pw.TextOverflow.clip,
                style: pw.TextStyle(fontSize: font, lineSpacing: s - font * 1.16),
              ),
            ),
          ),
        pw.CustomPaint(
          size: PdfPoint(w, h),
          painter: (canvas, size) => _paintInk(canvas, size, page.strokes),
        ),
      ]),
    );
  }

  static void _paintPaper(PdfGraphics c, PdfPoint size, PaperStyle style) {
    final w = size.x;
    final h = size.y;
    final s = PageGeometry.lineSpacing * w;
    c
      ..setFillColor(_paperColor)
      ..drawRect(0, 0, w, h)
      ..fillPath();
    switch (style) {
      case PaperStyle.lined:
        c
          ..setStrokeColor(_lineColor)
          ..setLineWidth(0.6);
        for (var y = PageGeometry.firstLine * w; y < h - PageGeometry.bottomMargin * w * 0.5; y += s) {
          c
            ..moveTo(0, h - y)
            ..lineTo(w, h - y)
            ..strokePath();
        }
        c
          ..setStrokeColor(_marginColor)
          ..setLineWidth(0.8)
          ..moveTo(PageGeometry.leftMargin * w, 0)
          ..lineTo(PageGeometry.leftMargin * w, h)
          ..strokePath();
      case PaperStyle.grid:
        final g = s * 0.75;
        c
          ..setStrokeColor(_lineColor)
          ..setLineWidth(0.4);
        for (var y = g; y < h; y += g) {
          c
            ..moveTo(0, h - y)
            ..lineTo(w, h - y)
            ..strokePath();
        }
        for (var x = g; x < w; x += g) {
          c
            ..moveTo(x, 0)
            ..lineTo(x, h)
            ..strokePath();
        }
      case PaperStyle.dotted:
        final g = s * 0.75;
        c.setFillColor(_lineColor);
        for (var y = g; y < h; y += g) {
          for (var x = g; x < w; x += g) {
            c
              ..drawEllipse(x, h - y, 0.9, 0.9)
              ..fillPath();
          }
        }
      case PaperStyle.blank:
        break;
    }
  }

  static PdfColor _color(int argb) => PdfColor(
        ((argb >> 16) & 0xFF) / 255,
        ((argb >> 8) & 0xFF) / 255,
        (argb & 0xFF) / 255,
      );

  static double strokeWidthAt(Stroke s, double pressure, double pageWidth) {
    final base = s.width * pageWidth;
    if (!s.pressure || s.highlighter) return base;
    return base * (0.35 + 1.3 * pressure);
  }

  static void _paintInk(PdfGraphics c, PdfPoint size, List<Stroke> strokes) {
    final w = size.x;
    final h = size.y;
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      final color = _color(s.color);
      c.saveContext();
      if (s.highlighter) c.setGraphicState(PdfGraphicState(opacity: 0.35));
      c
        ..setStrokeColor(color)
        ..setFillColor(color)
        ..setLineCap(PdfLineCap.round)
        ..setLineJoin(PdfLineJoin.round);
      if (s.points.length == 1) {
        final p = s.points.first;
        final r = strokeWidthAt(s, p.p, w) / 2;
        c
          ..drawEllipse(p.x * w, h - p.y * h, r, r)
          ..fillPath();
      } else if (!s.pressure || s.highlighter) {
        c
          ..setLineWidth(strokeWidthAt(s, 0.5, w))
          ..moveTo(s.points.first.x * w, h - s.points.first.y * h);
        for (final p in s.points.skip(1)) {
          c.lineTo(p.x * w, h - p.y * h);
        }
        c.strokePath();
      } else {
        for (var i = 1; i < s.points.length; i++) {
          final a = s.points[i - 1];
          final b = s.points[i];
          c
            ..setLineWidth(strokeWidthAt(s, (a.p + b.p) / 2, w))
            ..moveTo(a.x * w, h - a.y * h)
            ..lineTo(b.x * w, h - b.y * h)
            ..strokePath();
        }
      }
      c.restoreContext();
    }
  }
}
