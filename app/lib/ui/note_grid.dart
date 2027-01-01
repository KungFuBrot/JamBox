/// The grid of notes that bass and choir share.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../library.dart';
import '../music/beat.dart';
import 'look.dart';
import 'motion.dart';
import 'texts.dart';

/// What stands in one column: its notes, whether they are stressed, which of the switches below are on, and lines to the
/// next column, from note to note.
typedef NoteColumn = ({List<int> notes, bool accent, List<bool> switches, List<(int, int)> lines});

/// One bar: each column a step, each row a note. Below, two rows of switches for each step.
class NoteGrid extends StatelessWidget {
  const NoteGrid({super.key, required this.library, required this.pattern, required this.half, required this.label, required this.root, required this.columns, required this.switches, required this.color, required this.muted, required this.onName, required this.onNote, required this.onSwitch});

  final Library library;
  final Pattern pattern;
  final int half;
  final String label;

  /// The lowest note as a MIDI number.
  final int root;

  /// For all steps of the pattern.
  final List<NoteColumn> columns;
  final List<String> switches;
  final Color color;
  final bool muted;

  final ValueChanged<int> onName;
  final void Function(int step, int note) onNote;
  final void Function(int step, int index) onSwitch;

  static const _names = 62.0, _row = 22.0, _notes = BassStep.highest + 1, _gap = 8.0, _switch = 28.0;

  void _tap(Offset at, double width) {
    final perBar = pattern.perBeat * 4, step = half * perBar + ((at.dx - _names) / (width - _names) * perBar).floor().clamp(0, perBar - 1);
    final inNotes = at.dy < _notes * _row, note = BassStep.highest - (at.dy / _row).floor().clamp(0, BassStep.highest);
    if (at.dx < _names) {
      if (inNotes) onName(note);
    } else if (inNotes) {
      onNote(step, note);
    } else {
      onSwitch(step, ((at.dy - _notes * _row - _gap) / _switch).floor().clamp(0, switches.length - 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), player = library.beats;
    return Semantics(
      label: label,
      child: LayoutBuilder(
        builder: (context, size) => GestureDetector(
          onTapUp: (d) => _tap(d.localPosition, size.maxWidth),
          child: ValueListenableBuilder(
            valueListenable: player.now,
            builder: (context, now, _) => CustomPaint(
              size: Size(size.maxWidth, _notes * _row + _gap + switches.length * _switch),
              painter: _NotePainter(
                columns: columns,
                perBeat: pattern.perBeat,
                from: half * pattern.perBeat * 4,
                now: now != null && now.pattern == player.pattern ? now.step : -1,
                names: [for (var n = BassStep.highest; n >= 0; n--) t.notes.pitch(root + n)],
                switches: switches,
                color: muted ? Palette.muted : color,
                muted: muted,
                still: calm(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotePainter extends CustomPainter {
  _NotePainter({required this.columns, required this.perBeat, required this.from, required this.now, required this.names, required this.switches, required this.color, required this.muted, required this.still});

  final List<NoteColumn> columns;
  final int perBeat, from, now;
  final List<String> names, switches;
  final Color color;
  final bool muted, still;

  /// The notes of the minor scale, which nearly all techno is made of.
  static const _minor = {0, 2, 3, 5, 7, 8, 10, 12};

  void _text(Canvas canvas, String text, double middle, {required bool strong}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontFamily: 'Roboto', fontSize: 12.5, fontWeight: strong ? FontWeight.w700 : FontWeight.w400, color: strong ? Palette.text : Palette.muted)),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: NoteGrid._names - 6);
    painter.paint(canvas, Offset(6, middle - painter.height / 2));
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = NoteGrid._names, h = NoteGrid._row, rows = NoteGrid._notes;
    final perBar = perBeat * 4, w = (size.width - left) / perBar;
    Rect cell(int column, double top, double height) => Rect.fromLTWH(left + column * w + 1.5, top + 1.5, w - 3, height - 3);
    double topOf(int note) => (BassStep.highest - note) * h;

    for (var r = 0; r < rows; r++) {
      final note = BassStep.highest - r, inScale = _minor.contains(note), root = note % 12 == 0;
      if (inScale) _text(canvas, names[r], (r + 0.5) * h, strong: root);
      for (var c = 0; c < perBar; c++) {
        final light = (c ~/ perBeat).isEven;
        final back = inScale ? (light ? const Color(0xFF262C39) : const Color(0xFF1C212B)) : (light ? const Color(0xFF161A22) : const Color(0xFF11141B));
        canvas.drawRRect(RRect.fromRectAndRadius(cell(c, r * h, h), const Radius.circular(3)), Paint()..color = back);
      }
    }
    final column = now - from;
    if (now >= 0 && column >= 0 && column < perBar) {
      final light = Palette.beats[column ~/ perBeat];
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left + column * w, 0, w, size.height), const Radius.circular(4)), Paint()..color = light.withValues(alpha: 0.22));
    }

    // Lines first, so that they lie behind the notes.
    final line = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 5;
    for (var c = 0; c < perBar; c++) {
      for (final (here, next) in columns[from + c].lines) {
        // Held notes go straight on, and round ends would show as dots where the pieces meet.
        line.strokeCap = here == next ? StrokeCap.butt : StrokeCap.round;
        canvas.drawLine(Offset(left + (c + 0.5) * w, topOf(here) + h / 2), Offset(left + math.min(c + 1.5, perBar.toDouble()) * w, topOf(next) + h / 2), line);
      }
    }
    for (var c = 0; c < perBar; c++) {
      final step = columns[from + c], playing = now == from + c && !muted;
      for (final note in step.notes) {
        final shape = RRect.fromRectAndRadius(cell(c, topOf(note), h), const Radius.circular(4));
        if (playing && !still) {
          canvas.drawRRect(
            shape.inflate(3),
            Paint()
              ..color = color.withValues(alpha: 0.6)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
          );
        }
        canvas.drawRRect(shape, Paint()..color = Color.lerp(color.withValues(alpha: step.accent ? 1 : 0.72), Colors.white, playing ? 0.5 : 0)!);
        if (step.accent) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(left + (c + 0.5) * w, topOf(note) + 6), width: math.min(8, w * 0.45), height: 2.5), const Radius.circular(1.5)), Paint()..color = Palette.background);
      }
      for (final (i, on) in step.switches.indexed) {
        final top = rows * h + NoteGrid._gap + i * NoteGrid._switch;
        final area = RRect.fromRectAndRadius(cell(c, top, NoteGrid._switch), const Radius.circular(5));
        canvas.drawRRect(area, Paint()..color = on ? color : ((c ~/ perBeat).isEven ? const Color(0xFF232834) : const Color(0xFF191D26)));
      }
    }
    for (final (i, name) in switches.indexed) {
      _text(canvas, name, rows * h + NoteGrid._gap + (i + 0.5) * NoteGrid._switch, strong: false);
    }
  }

  // The columns are written anew whenever something changes, so only the moving playhead leaves them the same.
  @override
  bool shouldRepaint(_NotePainter old) => old.now != now || old.columns != columns || old.from != from || old.color != color || old.names.first != names.first;
}

/// A row with a name, a slider and its value. Names and numbers keep their place, also with large letters.
class Knob extends StatelessWidget {
  const Knob(this.title, this.value, {super.key, required this.color, required this.onChanged, required this.onDone, this.top = 1});

  final String title;
  final double value, top;
  final Color color;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;

  static Widget fit(double width, Alignment side, Widget child) => SizedBox(width: width, child: FittedBox(fit: BoxFit.scaleDown, alignment: side, child: child));
  static Widget name(String text) => fit(92, Alignment.centerLeft, Text(text));

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context);
    return Row(
      children: [
        name(title),
        Expanded(child: Slider(value: value, max: top, activeColor: color, label: t.percent(value), onChanged: onChanged, onChangeEnd: (_) => onDone())),
        fit(48, Alignment.centerRight, Text(t.percent(value), style: const TextStyle(fontFeatures: figures))),
      ],
    );
  }
}

/// The root note, which bass and choir share, and a switch for silence next to it.
class RootRow extends StatelessWidget {
  const RootRow({super.key, required this.bass, required this.shown, required this.onRoot, required this.muted, required this.silence, required this.onMute});

  final Bass bass;

  /// The note to write down, as a MIDI number.
  final int shown;
  final ValueChanged<int> onRoot;
  final bool muted;

  /// What the switch does now.
  final String silence;
  final VoidCallback onMute;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context);
    return Row(
      children: [
        Knob.name(t('Grundton', 'Root note')),
        IconButton(tooltip: t('Tiefer', 'Lower'), icon: const Icon(Icons.remove), onPressed: bass.root > Bass.lowest ? () => onRoot(bass.root - 1) : null),
        Knob.fit(44, Alignment.center, Text(t.notes.pitch(shown), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
        IconButton(tooltip: t('Höher', 'Higher'), icon: const Icon(Icons.add), onPressed: bass.root < Bass.highest ? () => onRoot(bass.root + 1) : null),
        const Spacer(),
        IconButton(tooltip: silence, icon: Icon(muted ? Icons.volume_off : Icons.volume_up, color: muted ? Palette.contra : Palette.muted), onPressed: onMute),
      ],
    );
  }
}
