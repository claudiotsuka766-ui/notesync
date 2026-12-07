import 'package:flutter/material.dart';

import '../core/geometry.dart';
import '../core/models.dart';

const paperColor = Color(0xFFFDFBF4);
const _lineColor = Color(0xFFB9D3E6);
const _marginColor = Color(0xFFE8A3A3);

class PaperPainter extends CustomPainter {
  final PaperStyle style;
  const PaperPainter(this.style);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final s = PageGeometry.lineSpacing * w;
    canvas.drawRect(Offset.zero & size, Paint()..color = paperColor);
    final line = Paint()
      ..color = _lineColor
      ..strokeWidth = (w / 700).clamp(0.6, 1.4);
    switch (style) {
      case PaperStyle.lined:
        for (var y = PageGeometry.firstLine * w; y < h - PageGeometry.bottomMargin * w * 0.5; y += s) {
          canvas.drawLine(Offset(0, y), Offset(w, y), line);
        }
        canvas.drawLine(
          Offset(PageGeometry.leftMargin * w, 0),
          Offset(PageGeometry.leftMargin * w, h),
          Paint()
            ..color = _marginColor
            ..strokeWidth = line.strokeWidth * 1.2,
        );
      case PaperStyle.grid:
        final g = s * 0.75;
        final thin = Paint()
          ..color = _lineColor.withValues(alpha: 0.8)
          ..strokeWidth = line.strokeWidth * 0.7;
        for (var y = g; y < h; y += g) {
          canvas.drawLine(Offset(0, y), Offset(w, y), thin);
        }
        for (var x = g; x < w; x += g) {
          canvas.drawLine(Offset(x, 0), Offset(x, h), thin);
        }
      case PaperStyle.dotted:
        final g = s * 0.75;
        final dot = Paint()..color = _lineColor;
        final r = (w / 500).clamp(0.8, 1.8);
        for (var y = g; y < h; y += g) {
          for (var x = g; x < w; x += g) {
            canvas.drawCircle(Offset(x, y), r, dot);
          }
        }
      case PaperStyle.blank:
        break;
    }
  }

  @override
  bool shouldRepaint(PaperPainter old) => old.style != style;
}

double strokeWidthFor(Stroke s, double pressure, double pageWidth) {
  final base = s.width * pageWidth;
  if (!s.pressure || s.highlighter) return base;
  return base * (0.35 + 1.3 * pressure);
}

void paintStroke(Canvas canvas, Size size, Stroke s) {
  if (s.points.isEmpty) return;
  final w = size.width;
  final h = size.height;
  final color = Color(s.color);
  final paint = Paint()
    ..color = s.highlighter ? color.withValues(alpha: 0.35) : color
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  if (s.points.length == 1) {
    final p = s.points.first;
    canvas.drawCircle(
      Offset(p.x * w, p.y * h),
      strokeWidthFor(s, p.p, w) / 2,
      Paint()..color = paint.color,
    );
    return;
  }
  if (!s.pressure || s.highlighter) {
    paint.strokeWidth = strokeWidthFor(s, 0.5, w);
    final path = Path()..moveTo(s.points.first.x * w, s.points.first.y * h);
    for (var i = 1; i < s.points.length; i++) {
      final a = s.points[i - 1];
      final b = s.points[i];
      // curva suave pelo ponto médio
      path.quadraticBezierTo(a.x * w, a.y * h, (a.x + b.x) / 2 * w, (a.y + b.y) / 2 * h);
    }
    path.lineTo(s.points.last.x * w, s.points.last.y * h);
    canvas.drawPath(path, paint);
    return;
  }
  for (var i = 1; i < s.points.length; i++) {
    final a = s.points[i - 1];
    final b = s.points[i];
    paint.strokeWidth = strokeWidthFor(s, (a.p + b.p) / 2, w);
    canvas.drawLine(Offset(a.x * w, a.y * h), Offset(b.x * w, b.y * h), paint);
  }
}

class InkPainter extends CustomPainter {
  final List<Stroke> strokes;
  final int revision;
  const InkPainter(this.strokes, this.revision);

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      paintStroke(canvas, size, s);
    }
  }

  @override
  bool shouldRepaint(InkPainter old) => old.revision != revision || old.strokes != strokes;
}

class ActiveStrokePainter extends CustomPainter {
  final Stroke? stroke;
  final ValueNotifier<int> tick;
  ActiveStrokePainter(this.stroke, this.tick) : super(repaint: tick);

  @override
  void paint(Canvas canvas, Size size) {
    final s = stroke;
    if (s != null) paintStroke(canvas, size, s);
  }

  @override
  bool shouldRepaint(ActiveStrokePainter old) => old.stroke != stroke;
}
