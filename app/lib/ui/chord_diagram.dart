/// Pictures of grips.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../music/shapes.dart';
import 'look.dart';
import 'motion.dart';
import 'texts.dart';

/// The neck of the guitar seen from the front, as chord books draw it. If the grip changes, the fingers move to
/// their new places; if [strums] rises, the strings swing.
class ChordDiagram extends StatefulWidget {
  const ChordDiagram(this.shape, {super.key, this.width = 96, this.color = Palette.accent, this.fingers = true, this.strums = 0});

  final Shape shape;
  final double width;
  final Color color;

  /// Whether the numbers of the fingers stand in the dots.
  final bool fingers;
  final int strums;

  @override
  State<ChordDiagram> createState() => _ChordDiagramState();
}

class _ChordDiagramState extends State<ChordDiagram> with TickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 280), value: 1);
  late final _ring = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500), value: 1);
  late Shape _before = widget.shape;

  @override
  void didUpdateWidget(ChordDiagram old) {
    super.didUpdateWidget(old);
    if (calm(context)) {
      _before = widget.shape;
      return;
    }
    if (old.shape != widget.shape) {
      _before = old.shape;
      _move.forward(from: 0);
    }
    if (old.strums != widget.strums) _ring.forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context);
    return Semantics(
      label: '${t('Griff von der tiefen zur hohen Saite', 'Grip from the lowest to the highest string')}: ${[for (final f in widget.shape.frets) f < 0 ? t('stumm', 'muted') : (f == 0 ? t('leer', 'open') : '$f')].join(', ')}',
      child: RepaintBoundary(
        child: CustomPaint(size: Size(widget.width, widget.width * 1.18), painter: _DiagramPainter(widget.shape, _before, widget.color, widget.fingers, _move, _ring)),
      ),
    );
  }
}

class _DiagramPainter extends CustomPainter {
  _DiagramPainter(this.shape, this.before, this.color, this.fingers, this.move, this.ring) : super(repaint: Listenable.merge([move, ring]));

  final Shape shape, before;
  final Color color;
  final bool fingers;
  final AnimationController move, ring;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutCubic.transform(move.value), old = t < 1 && before.frets.length == shape.frets.length ? before : shape;
    final strings = shape.frets.length, base = shape.base, rows = math.max(4, shape.highest - base + 1);
    final unit = size.width / (strings + 1.1), left = unit * 1.25, top = unit * 1.25, w = unit * (strings - 1), h = (size.height - top - unit * 0.35) / rows;
    final line = Paint()
      ..color = const Color(0xFF6B7488)
      ..strokeWidth = math.max(1, unit * 0.07);
    for (var f = 0; f <= rows; f++) {
      canvas.drawLine(Offset(left, top + f * h), Offset(left + w, top + f * h), line);
    }
    for (var s = 0; s < strings; s++) {
      _string(canvas, s, left + s * unit, top, top + rows * h, unit, line);
    }
    if (base == 1) {
      canvas.drawRect(Rect.fromLTWH(left - unit * 0.05, top - unit * 0.16, w + unit * 0.1, unit * 0.2), Paint()..color = Palette.text);
    } else {
      _write(canvas, '$base', Offset(left - unit * 0.72, top + h / 2), unit * 0.72, Palette.text, FontWeight.w700);
    }
    final radius = math.min(unit * 0.42, h * 0.42);

    /// The middle of the dot on a string, in rows from the top; null if no finger is there.
    double? rowOf(Shape x, int s) => x.frets[s] <= 0 ? null : (x.frets[s] - x.base + 0.5).clamp(0.0, rows + 0.5);
    bool lying(Shape x, int s) => x.barre != null && x.fingers[s] == 1 && x.frets[s] == x.barre;
    void bar(Shape x, double alpha) {
      final on = [for (var s = 0; s < strings; s++) if (lying(x, s)) s];
      if (on.isEmpty || alpha <= 0) return;
      final y = top + (x.barre! - x.base + 0.5) * h, middle = left + (on.first + on.last) / 2 * unit, half = ((on.last - on.first) / 2 * unit) * alpha + radius;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(middle - half, y - radius, middle + half, y + radius), Radius.circular(radius)), Paint()..color = color.withValues(alpha: alpha));
      if (fingers && x == shape && alpha > 0.7) _write(canvas, '1', Offset(left + on.first * unit, y), radius * 1.45, Palette.background, FontWeight.w700);
    }

    if (old != shape) bar(old, 1 - t);
    bar(shape, old == shape ? 1 : t);
    for (var s = 0; s < strings; s++) {
      final f = shape.frets[s], x = left + s * unit;
      if (f <= 0) {
        final center = Offset(x, top - unit * 0.62), r = unit * 0.23;
        final pen = Paint()
          ..color = (f == 0 ? Palette.text : Palette.muted).withValues(alpha: old.frets[s] <= 0 ? 1 : t)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, unit * 0.09);
        if (f == 0) {
          canvas.drawCircle(center, r, pen);
        } else {
          canvas
            ..drawLine(center + Offset(-r, -r), center + Offset(r, r), pen)
            ..drawLine(center + Offset(r, -r), center + Offset(-r, r), pen);
        }
      }
      if (lying(shape, s) && (old == shape || lying(old, s))) continue;
      final to = lying(shape, s) ? null : rowOf(shape, s), from = lying(old, s) ? null : rowOf(old, s);
      if (to == null && from == null) continue;
      // From string to nut and back, or straight to the new fret.
      final row = to == null ? from! : (from == null ? to - (1 - t) * 0.6 : from + (to - from) * t), alpha = to == null ? 1 - t : (from == null ? t : 1.0);
      if (alpha <= 0) continue;
      final center = Offset(x, top + row * h);
      canvas.drawCircle(center, radius, Paint()..color = color.withValues(alpha: alpha));
      if (fingers && to != null && t > 0.6 && shape.fingers[s] > 0) _write(canvas, '${shape.fingers[s]}', center, radius * 1.45, Palette.background, FontWeight.w700);
    }
  }

  /// A string; after a strum it swings, the lowest first.
  void _string(Canvas canvas, int s, double x, double top, double bottom, double unit, Paint line) {
    final since = ring.isAnimating ? ring.value * 1.5 - s * 0.045 : -1.0;
    final swing = since < 0 || shape.frets[s] < 0 ? 0.0 : unit * 0.24 * math.exp(-since * 3.6);
    if (swing < 0.12) return canvas.drawLine(Offset(x, top), Offset(x, bottom), line);
    final path = Path()..moveTo(x, top), phase = math.sin(since * 2 * math.pi * (11 + s * 1.7));
    path.quadraticBezierTo(x + 2 * swing * phase, (top + bottom) / 2, x, bottom);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = line.strokeWidth * 1.5
        ..color = Color.lerp(line.color, Palette.text, math.min(1, swing / unit * 5))!,
    );
  }

  @override
  bool shouldRepaint(_DiagramPainter old) => old.shape != shape || old.before != before || old.color != color || old.fingers != fingers;
}

void _write(Canvas canvas, String text, Offset center, double size, Color color, FontWeight weight) {
  final p = TextPainter(
    text: TextSpan(text: text, style: TextStyle(fontFamily: 'Roboto', fontSize: size, color: color, fontWeight: weight, height: 1)),
    textDirection: TextDirection.ltr,
  )..layout();
  p.paint(canvas, center - Offset(p.width / 2, p.height / 2));
  p.dispose();
}
