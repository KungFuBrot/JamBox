/// The bass of a beat: notes on a grid, and the knobs of the synthesiser.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../audio/bass.dart';
import '../library.dart';
import '../music/beat.dart';
import 'look.dart';
import 'motion.dart';
import 'texts.dart';

/// One bar: each column a step, each row a note. Below, two rows switch accent and slide of a step.
class BassGrid extends StatelessWidget {
  const BassGrid({super.key, required this.library, required this.pattern, required this.half});

  final Library library;
  final Pattern pattern;
  final int half;

  static const _names = 62.0, _row = 22.0, _notes = BassStep.highest + 1, _gap = 8.0, _switch = 28.0, height = _notes * _row + _gap + 2 * _switch;

  void _tap(Offset at, double width) {
    final perBar = pattern.perBeat * 4, step = half * perBar + ((at.dx - _names) / (width - _names) * perBar).floor().clamp(0, perBar - 1);
    final here = pattern.bass[step], notes = at.dy < _notes * _row, note = BassStep.highest - (at.dy / _row).floor().clamp(0, BassStep.highest);
    if (at.dx < _names) {
      if (notes) library.hearBass(note);
      return;
    }
    final BassStep next;
    if (notes) {
      next = here.note == note ? BassStep.none : here.withNote(note);
    } else if (at.dy < _notes * _row + _gap + _switch) {
      if (here.note == null) return;
      next = here.withAccent(!here.accent);
    } else {
      next = here.withSlide(!here.slide);
    }
    library.change(() => pattern.bass[step] = next);
    if (next.note != null && !library.beats.playing) library.hearBass(next.note!, accent: next.accent);
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), beat = library.beat, player = library.beats;
    return Semantics(
      label: t('Notenraster für den Bass', 'Grid of notes for the bass'),
      child: LayoutBuilder(
        builder: (context, size) => GestureDetector(
          onTapUp: (d) => _tap(d.localPosition, size.maxWidth),
          child: ValueListenableBuilder(
            valueListenable: player.now,
            builder: (context, now, _) => CustomPaint(
              size: Size(size.maxWidth, height),
              painter: _BassPainter(
                steps: pattern.bass,
                perBeat: pattern.perBeat,
                from: half * pattern.perBeat * 4,
                now: now != null && now.pattern == player.pattern ? now.step : -1,
                names: [for (var n = BassStep.highest; n >= 0; n--) t.notes.pitch(beat.bass.root + n)],
                switches: [t('Akzent', 'Accent'), 'Slide'],
                muted: beat.bass.muted,
                still: calm(context),
                state: Object.hashAll(pattern.bass),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BassPainter extends CustomPainter {
  _BassPainter({required this.steps, required this.perBeat, required this.from, required this.now, required this.names, required this.switches, required this.muted, required this.still, required this.state});

  final List<BassStep> steps;
  final int perBeat, from, now, state;
  final List<String> names, switches;
  final bool muted, still;

  /// The notes of the minor scale, which nearly all techno is made of.
  static const _minor = {0, 2, 3, 5, 7, 8, 10, 12};

  void _text(Canvas canvas, String text, double middle, {required bool strong}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontFamily: 'Roboto', fontSize: 12.5, fontWeight: strong ? FontWeight.w700 : FontWeight.w400, color: strong ? Palette.text : Palette.muted)),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: BassGrid._names - 6);
    painter.paint(canvas, Offset(6, middle - painter.height / 2));
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = BassGrid._names, h = BassGrid._row, rows = BassGrid._notes;
    final perBar = perBeat * 4, w = (size.width - left) / perBar, color = muted ? Palette.muted : Palette.bass;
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

    // Slides first, so that they lie behind the notes.
    int? held;
    for (var c = 0; c < perBar; c++) {
      final step = steps[from + c];
      held = step.note ?? held;
      if (held == null || !step.slide) {
        held = step.slide ? held : null;
        continue;
      }
      final next = c + 1 < perBar ? steps[from + c + 1].note ?? held : held, line = Paint()
        ..color = color.withValues(alpha: 0.6)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(left + (c + 0.5) * w, topOf(held) + h / 2), Offset(left + math.min(c + 1.5, perBar.toDouble()) * w, topOf(next) + h / 2), line);
    }
    for (var c = 0; c < perBar; c++) {
      final step = steps[from + c], note = step.note, playing = now == from + c && !muted;
      if (note != null) {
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
      for (final (i, on) in [step.accent && note != null, step.slide].indexed) {
        final top = rows * h + BassGrid._gap + i * BassGrid._switch;
        final area = RRect.fromRectAndRadius(cell(c, top, BassGrid._switch), const Radius.circular(5));
        canvas.drawRRect(area, Paint()..color = on ? color : ((c ~/ perBeat).isEven ? const Color(0xFF232834) : const Color(0xFF191D26)));
      }
    }
    for (final (i, name) in switches.indexed) {
      _text(canvas, name, rows * h + BassGrid._gap + (i + 0.5) * BassGrid._switch, strong: false);
    }
  }

  @override
  bool shouldRepaint(_BassPainter old) => old.now != now || old.state != state || old.from != from || old.muted != muted || old.names.first != names.first || old.steps != steps;
}

/// Sound, key and knobs of the bass.
class BassKnobs extends StatelessWidget {
  const BassKnobs({super.key, required this.library});

  final Library library;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), bass = library.beat.bass;
    void set(VoidCallback change) {
      library.change(change);
      if (!library.beats.playing) library.hearBass(0);
    }

    // Names and numbers keep their place, also with large letters.
    Widget fit(double width, Alignment side, Widget child) => SizedBox(width: width, child: FittedBox(fit: BoxFit.scaleDown, alignment: side, child: child));
    Widget name(String text) => fit(92, Alignment.centerLeft, Text(text));

    Widget slider(String title, double value, ValueChanged<double> onChanged, {double top = 1}) => Row(
      children: [
        name(title),
        Expanded(child: Slider(value: value, max: top, activeColor: Palette.bass, label: t.percent(value), onChanged: (v) => library.change(() => onChanged(v)), onChangeEnd: (_) => library.beats.playing ? null : library.hearBass(0))),
        fit(48, Alignment.centerRight, Text(t.percent(value), style: const TextStyle(fontFeatures: figures))),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (i, s) in BassSound.values.indexed)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                  child: Pill(t(s.de, s.en), width: double.infinity, color: Palette.bass, selected: bass.sound == s, onTap: () => set(() => bass.sound = s)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            name(t('Grundton', 'Root note')),
            IconButton(tooltip: t('Tiefer', 'Lower'), icon: const Icon(Icons.remove), onPressed: bass.root > Bass.lowest ? () => set(() => bass.root--) : null),
            fit(44, Alignment.center, Text(t.notes.pitch(bass.root), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
            IconButton(tooltip: t('Höher', 'Higher'), icon: const Icon(Icons.add), onPressed: bass.root < Bass.highest ? () => set(() => bass.root++) : null),
            const Spacer(),
            IconButton(
              tooltip: bass.muted ? t('Bass einschalten', 'Unmute the bass') : t('Bass stumm', 'Mute the bass'),
              icon: Icon(bass.muted ? Icons.volume_off : Icons.volume_up, color: bass.muted ? Palette.contra : Palette.muted),
              onPressed: () => library.change(() => bass.muted = !bass.muted),
            ),
          ],
        ),
        slider('Filter', bass.cutoff, (v) => bass.cutoff = v),
        slider(t('Resonanz', 'Resonance'), bass.resonance, (v) => bass.resonance = v),
        slider(t('Filterfahrt', 'Sweep'), bass.sweep, (v) => bass.sweep = v),
        slider(t('Pumpen', 'Pumping'), bass.pump, (v) => bass.pump = v),
        slider(t('Lautstärke', 'Volume'), bass.volume, (v) => bass.volume = v, top: 1.5),
        const SizedBox(height: 4),
        Text(
          t(
            'Filterfahrt: Der Filter öffnet und schließt sich in acht Takten von selbst. Pumpen: Der Bass macht der Bassdrum Platz. Slide: Der Ton gleitet zum nächsten.',
            'Sweep: the filter opens and closes by itself within eight bars. Pumping: the bass makes way for the bass drum. Slide: the tone glides on to the next one.',
          ),
          style: mutedText,
        ),
      ],
    );
  }
}
