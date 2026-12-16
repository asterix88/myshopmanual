import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The Home tool icons, drawn here rather than taken from an icon set so
/// they look like MyManual's own: white strokes with one orange part, on a
/// navy square. Both are drawn on a 24 x 24 grid.
class ToolIcon extends StatelessWidget {
  const ToolIcon.gauge({super.key, this.size = 48}) : _painter = const _GaugePainter();
  const ToolIcon.box({super.key, this.size = 48}) : _painter = const _BoxPainter();
  const ToolIcon.clipboard({super.key, this.size = 48}) : _painter = const _ClipboardPainter();
  const ToolIcon.checklist({super.key, this.size = 48}) : _painter = const _ChecklistPainter();
  const ToolIcon.sheet({super.key, this.size = 48}) : _painter = const _SheetPainter(Colors.white);

  final double size;
  final CustomPainter _painter;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: const Color(0xFF1E3A64), borderRadius: BorderRadius.circular(size * 0.29)),
      alignment: Alignment.center,
      child: CustomPaint(size: Size.square(size * 0.56), painter: _painter),
    );
  }
}

const _orange = Color(0xFFF08A1C);
const _navy = Color(0xFF1E3A64);

Paint _stroke(double unit, double width, Color color) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width * unit
  ..strokeCap = StrokeCap.round;

/// Konversi: a pressure gauge dial with an orange needle.
class _GaugePainter extends CustomPainter {
  const _GaugePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    // The dial fills the upper part of the grid: grow it and centre it.
    canvas.translate(-1.8 * u, -3.12 * u);
    canvas.scale(1.15);
    final hub = Offset(12 * u, 16 * u);
    canvas.drawArc(Rect.fromCircle(center: hub, radius: 7.5 * u), math.pi, math.pi, false, _stroke(u, 2, Colors.white));
    for (final a in [math.pi * 1.25, math.pi * 1.5, math.pi * 1.75]) {
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(hub + dir * 4.6 * u, hub + dir * 5.6 * u, _stroke(u, 1.4, Colors.white));
    }
    canvas.drawLine(hub, Offset(16 * u, 11 * u), _stroke(u, 2.2, _orange));
    canvas.drawCircle(hub, 1.8 * u, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_GaugePainter oldDelegate) => false;
}

/// Cetok Online: a parts box with an orange tag, for the parts stock.
class _BoxPainter extends CustomPainter {
  const _BoxPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final line = _stroke(u, 1.8, Colors.white)..strokeJoin = StrokeJoin.round;
    final box = Path()
      ..moveTo(4 * u, 8 * u)
      ..lineTo(12 * u, 3.5 * u)
      ..lineTo(20 * u, 8 * u)
      ..lineTo(20 * u, 16.5 * u)
      ..lineTo(12 * u, 21 * u)
      ..lineTo(4 * u, 16.5 * u)
      ..close();
    final edges = Path()
      ..moveTo(4 * u, 8 * u)
      ..lineTo(12 * u, 12.5 * u)
      ..lineTo(20 * u, 8 * u)
      ..moveTo(12 * u, 12.5 * u)
      ..lineTo(12 * u, 21 * u);
    canvas.drawPath(box, line);
    canvas.drawPath(edges, line);
    final tag = Offset(17.5 * u, 17 * u);
    canvas.drawCircle(tag, 3.2 * u, Paint()..color = _navy);
    canvas.drawCircle(tag, 3.2 * u, _stroke(u, 1.8, _orange));
  }

  @override
  bool shouldRepaint(_BoxPainter oldDelegate) => false;
}

/// Daily Inspection: a clipboard with check lines and an orange tick.
class _ClipboardPainter extends CustomPainter {
  const _ClipboardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final line = _stroke(u, 1.8, Colors.white)..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(RRect.fromLTRBR(5 * u, 4.5 * u, 19 * u, 21.5 * u, Radius.circular(2.2 * u)), line);
    canvas.drawRRect(
      RRect.fromLTRBR(9 * u, 2.5 * u, 15 * u, 6.5 * u, Radius.circular(1.2 * u)),
      Paint()..color = _navy,
    );
    canvas.drawRRect(RRect.fromLTRBR(9 * u, 2.5 * u, 15 * u, 6.5 * u, Radius.circular(1.2 * u)), line);
    canvas.drawLine(Offset(8.5 * u, 11 * u), Offset(15.5 * u, 11 * u), _stroke(u, 1.6, Colors.white));
    canvas.drawLine(Offset(8.5 * u, 14.5 * u), Offset(12.5 * u, 14.5 * u), _stroke(u, 1.6, Colors.white));
    final tick = Path()
      ..moveTo(12.5 * u, 18 * u)
      ..lineTo(14.5 * u, 20 * u)
      ..lineTo(18.5 * u, 15.5 * u);
    canvas.drawPath(tick, _stroke(u, 2.2, _orange)..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_ClipboardPainter oldDelegate) => false;
}

/// Daily Check (the website): a web page with two ticked rows, the last
/// tick orange.
class _ChecklistPainter extends CustomPainter {
  const _ChecklistPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final line = _stroke(u, 1.8, Colors.white)..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(RRect.fromLTRBR(3 * u, 3.5 * u, 21 * u, 20.5 * u, Radius.circular(2.4 * u)), line);
    canvas.drawLine(Offset(3 * u, 8 * u), Offset(21 * u, 8 * u), _stroke(u, 1.6, Colors.white));
    for (final x in [5.6, 7.6]) {
      canvas.drawCircle(Offset(x * u, 5.8 * u), 0.7 * u, Paint()..color = Colors.white);
    }
    Path tick(double y) => Path()
      ..moveTo(6.2 * u, y)
      ..lineTo(7.8 * u, y + 1.6 * u)
      ..lineTo(10.6 * u, y - 1.4 * u);
    canvas.drawPath(tick(11.8 * u), _stroke(u, 1.8, Colors.white)..strokeJoin = StrokeJoin.round);
    canvas.drawLine(Offset(13 * u, 12.4 * u), Offset(18 * u, 12.4 * u), _stroke(u, 1.6, Colors.white));
    canvas.drawPath(tick(16.4 * u), _stroke(u, 2.2, _orange)..strokeJoin = StrokeJoin.round);
    canvas.drawLine(Offset(13 * u, 17 * u), Offset(18 * u, 17 * u), _stroke(u, 1.6, Colors.white));
  }

  @override
  bool shouldRepaint(_ChecklistPainter oldDelegate) => false;
}

/// APL: a spreadsheet with a part-number column and an orange lens.
/// The APL sheet drawn as a line icon in [color] (no navy tile), for
/// empty states on a light background.
class SheetGlyph extends StatelessWidget {
  const SheetGlyph({super.key, this.size = 30, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _SheetPainter(color));
}

class _SheetPainter extends CustomPainter {
  const _SheetPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 24;
    final line = _stroke(u, 1.8, color)..strokeJoin = StrokeJoin.round;
    // Sheet outline, open at the bottom right where the orange lens sits.
    final sheet = Path()
      ..moveTo(12 * u, 20.5 * u)
      ..lineTo(6 * u, 20.5 * u)
      ..arcToPoint(Offset(4 * u, 18.5 * u), radius: Radius.circular(2 * u))
      ..lineTo(4 * u, 5.5 * u)
      ..arcToPoint(Offset(6 * u, 3.5 * u), radius: Radius.circular(2 * u))
      ..lineTo(18 * u, 3.5 * u)
      ..arcToPoint(Offset(20 * u, 5.5 * u), radius: Radius.circular(2 * u))
      ..lineTo(20 * u, 10.5 * u);
    canvas.drawPath(sheet, line);
    canvas.drawLine(Offset(4 * u, 8.5 * u), Offset(20 * u, 8.5 * u), line);
    canvas.drawLine(Offset(9.5 * u, 8.5 * u), Offset(9.5 * u, 20.5 * u), line);
    final lens = _stroke(u, 1.8, _orange);
    canvas.drawCircle(Offset(16.5 * u, 16 * u), 3 * u, lens);
    canvas.drawLine(Offset(18.7 * u, 18.2 * u), Offset(21 * u, 20.5 * u), lens);
  }

  @override
  bool shouldRepaint(_SheetPainter oldDelegate) => oldDelegate.color != color;
}
