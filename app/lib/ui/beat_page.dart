/// The drum computer.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../audio/beat_player.dart';
import '../audio/drums.dart';
import '../library.dart';
import '../music/beat.dart';
import 'bass_view.dart';
import 'beat_sheets.dart';
import 'choir_view.dart';
import 'look.dart';
import 'motion.dart';
import 'texts.dart';

enum _View { steps, bass, choir, pads }

class BeatPage extends StatefulWidget {
  const BeatPage({super.key, required this.library, required this.lights});

  final Library library;
  final DrumLights lights;

  @override
  State<BeatPage> createState() => _BeatPageState();
}

class _BeatPageState extends State<BeatPage> with AutomaticKeepAliveClientMixin {
  Drum _drum = Drum.kick;
  _View _view = _View.steps;
  bool _recording = false;

  /// Which bar of a pattern with two bars is shown.
  int _half = 0;

  Library get _library => widget.library;
  BeatPlayer get _player => _library.beats;
  Beat get _beat => _player.beat;
  Pattern get _pattern => _beat.patterns[_player.pattern];

  @override
  bool get wantKeepAlive => true;

  void _set(VoidCallback change) => _library.change(change);

  void _setHit(Drum drum, int step, Hit hit) {
    if (hit != Hit.none && !_player.playing) _library.hit(drum, hit.velocity);
    _set(() => _pattern.steps[drum]![step] = hit);
  }

  void _tapStep(Drum drum, int step) => _setHit(drum, step, _pattern.steps[drum]![step] == Hit.none ? Hit.normal : Hit.none);

  /// Holding a step changes how loud it is.
  void _holdStep(Drum drum, int step) {
    HapticFeedback.selectionClick();
    _setHit(drum, step, switch (_pattern.steps[drum]![step]) { Hit.normal || Hit.none => Hit.accent, Hit.accent => Hit.soft, Hit.soft => Hit.normal });
  }

  void _pad(Drum drum) {
    _library.hit(drum);
    widget.lights.strike(drum);
    if (!_recording || !_player.playing) return;
    final now = _player.now.value;
    if (now == null) return;
    final step = _player.nearestStep(), pattern = _beat.patterns[now.pattern];
    _set(() => pattern.steps[drum]![step] = Hit.normal);
  }

  final _taps = <DateTime>[];

  /// The tempo from the last taps.
  void _tapTempo() {
    final now = DateTime.now();
    if (_taps.isNotEmpty && now.difference(_taps.last).inMilliseconds > 2000) _taps.clear();
    _taps.add(now);
    if (_taps.length > 6) _taps.removeAt(0);
    HapticFeedback.selectionClick();
    if (_taps.length < 3) return setState(() {});
    final gap = now.difference(_taps.first).inMicroseconds / (_taps.length - 1);
    _set(() => _beat.bpm = (60e6 / gap).round().clamp(Beat.slowest, Beat.fastest));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_library, _player]),
      builder: (context, _) {
        final half = math.min(_half, _pattern.bars - 1);
        return LayoutBuilder(
          builder: (context, size) {
            final wide = size.maxWidth > 620;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
              children: [
                _header(context),
                const SizedBox(height: 8),
                _transport(context),
                const SizedBox(height: 10),
                _patterns(context),
                const SizedBox(height: 8),
                if (_view == _View.bass)
                  BassGrid(library: _library, pattern: _pattern, half: half)
                else if (_view == _View.choir)
                  ChoirGrid(library: _library, pattern: _pattern, half: half)
                else if (_view == _View.steps) ...[
                  StepGrid(
                    beat: _beat,
                    pattern: _pattern,
                    half: half,
                    selected: _drum,
                    player: _player,
                    lights: widget.lights,
                    rowHeight: wide ? 34 : 23,
                    onStep: (drum, step) {
                      setState(() => _drum = drum);
                      _tapStep(drum, step);
                    },
                    onHold: (drum, step) {
                      setState(() => _drum = drum);
                      _holdStep(drum, step);
                    },
                    onDrum: (drum) {
                      setState(() => _drum = drum);
                      _library.hit(drum);
                    },
                    onDrumHold: (drum) => showMixer(context, _library),
                  ),
                  if (!wide) ...[const SizedBox(height: 8), _keys(context, half)],
                ] else
                  _padGrid(context, wide),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Choice<_View>(selected: _view, options: {_View.steps: Texts.of(context)('Schritte', 'Steps'), _View.bass: 'Bass', _View.choir: Texts.of(context)('Chor', 'Choir'), _View.pads: 'Pads'}, onChanged: (v) => setState(() => _view = v)),
                    ),
                    if (_pattern.bars > 1 && _view != _View.pads) ...[
                      const SizedBox(width: 10),
                      for (var i = 0; i < 2; i++) Padding(padding: const EdgeInsets.only(left: 6), child: Pill('${i + 1}', width: 40, selected: half == i, onTap: () => setState(() => _half = i))),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                switch (_view) { _View.bass => BassKnobs(library: _library), _View.choir => ChoirKnobs(library: _library), _ => _kits(context, wide) },
              ],
            );
          },
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final t = Texts.of(context);
    return Row(
      children: [
        Expanded(
          child: Panel(
            padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
            onTap: () => showBeats(context, _library),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t('Beat', 'Beat'), style: labelText),
                      Text(_beat.name.isEmpty ? t('Ohne Namen', 'Untitled') : _beat.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const Icon(Icons.expand_more, color: Palette.muted),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(tooltip: t('Lautstärken', 'Volumes'), icon: const Icon(Icons.tune), onPressed: () => showMixer(context, _library)),
        IconButton(tooltip: t('Mehr', 'More'), icon: const Icon(Icons.more_vert), onPressed: () => showBeatMenu(context, _library)),
      ],
    );
  }

  Widget _transport(BuildContext context) {
    final t = Texts.of(context);
    return Row(
      children: [
        PulseRing(
          source: widget.lights,
          level: () => _player.playing ? widget.lights.pulse : 0,
          color: () => Palette.beats[widget.lights.beat],
          child: PlayButton(playing: _player.playing, label: _player.playing ? t('Stopp', 'Stop') : t('Abspielen', 'Play'), onTap: _player.toggle),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: TempoWheel(bpm: _beat.bpm, onChanged: (bpm) => _set(() => _beat.bpm = bpm)),
        ),
        const SizedBox(width: 10),
        OutlinedButton(
          onPressed: _tapTempo,
          style: OutlinedButton.styleFrom(minimumSize: const Size(64, 60), padding: const EdgeInsets.symmetric(horizontal: 10)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [const Text('TAP', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)), Text(t('im Takt', 'in time'), style: const TextStyle(fontSize: 11.5, color: Palette.muted))],
          ),
        ),
      ],
    );
  }

  Widget _patterns(BuildContext context) {
    final t = Texts.of(context), chain = _player.wholeChain;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < 4; i++)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Pill(
                  'ABCD'[i],
                  width: 44,
                  selected: _player.pattern == i,
                  color: _beat.patterns[i].isEmpty && _player.pattern != i ? Palette.muted : Palette.accent,
                  onTap: () => _set(() => _player.pattern = i),
                  onLongPress: () => showPatternMenu(context, _library, i),
                ),
              ),
            const Spacer(),
            Flexible(
              flex: 6,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Pill(t('Ablauf', 'Sequence'), icon: Icons.repeat, selected: chain, onTap: () => _set(() => _player.wholeChain = !chain)),
              ),
            ),
          ],
        ),
        if (chain) ...[const SizedBox(height: 10), ChainEditor(library: _library)],
      ],
    );
  }

  /// The steps of the chosen drum as large keys.
  Widget _keys(BuildContext context, int half) {
    final t = Texts.of(context), pattern = _pattern, perBar = pattern.perBeat * 4, perRow = perBar ~/ 2, name = t(_drum.de, _drum.en);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: Palette.ofDrum(_drum), shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const Spacer(),
            Text(t('Halten: lauter oder leiser', 'Hold: louder or softer'), style: const TextStyle(color: Palette.muted, fontSize: 12.5)),
          ],
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder(
          valueListenable: _player.now,
          builder: (context, now, _) => Column(
            children: [
              for (var row = 0; row < 2; row++)
                Padding(
                  padding: EdgeInsets.only(top: row == 0 ? 0 : 6),
                  child: Row(
                    children: [
                      for (var i = row * perRow; i < (row + 1) * perRow; i++)
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(left: i % perRow == 0 ? 0 : (i % pattern.perBeat == 0 ? 8 : 4)),
                            child: _StepKey(
                              hit: pattern.steps[_drum]![half * perBar + i],
                              color: Palette.beats[i ~/ pattern.perBeat],
                              now: now != null && now.pattern == _player.pattern && now.step == half * perBar + i,
                              glow: (widget.lights, () => now != null && now.pattern == _player.pattern ? widget.lights.levelAt(_drum, half * perBar + i) : 0),
                              label: '$name, ${t('Schritt', 'step')} ${i + 1}',
                              onTap: () => _tapStep(_drum, half * perBar + i),
                              onHold: () => _holdStep(_drum, half * perBar + i),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _padGrid(BuildContext context, bool wide) {
    final t = Texts.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GridView.count(
          crossAxisCount: wide ? 4 : 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.45,
          children: [for (final d in Drum.values) DrumPad(drum: d, name: t(d.de, d.en), lights: widget.lights, onHit: () => _pad(d))],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Pill(
              t('Aufnehmen', 'Record'),
              icon: Icons.fiber_manual_record,
              color: Palette.contra,
              selected: _recording,
              onTap: () {
                setState(() => _recording = !_recording);
                if (_recording && !_player.playing) _player.play();
              },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _recording ? t('Was du spielst, kommt in Muster ${'ABCD'[_player.pattern]}.', 'What you play goes into pattern ${'ABCD'[_player.pattern]}.') : t('Einfach spielen, auch zum laufenden Beat.', 'Just play, also along with the beat.'),
                style: mutedText,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// All in one row, or in two if that would be too narrow.
  Widget _kits(BuildContext context, bool wide) {
    final perRow = wide ? Kit.values.length : (Kit.values.length + 1) ~/ 2;
    return Column(
      children: [
        for (var from = 0; from < Kit.values.length; from += perRow)
          Padding(
            padding: EdgeInsets.only(top: from == 0 ? 0 : 6),
            child: Row(
              children: [
                for (var i = from; i < from + perRow; i++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: i == from ? 0 : 6),
                      child: i < Kit.values.length ? _kit(Kit.values[i]) : const SizedBox(),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _kit(Kit kit) => Pill(
    kit.name,
    width: double.infinity,
    selected: _beat.kit == kit,
    onTap: () {
      _set(() => _beat.kit = kit);
      _player.playing ? unawaited(_library.loadKit()) : _library.hit(_drum);
    },
  );
}

/// The tempo: tap for one more or less, push sideways for more.
class TempoWheel extends StatefulWidget {
  const TempoWheel({super.key, required this.bpm, required this.onChanged});

  final int bpm;
  final ValueChanged<int> onChanged;

  @override
  State<TempoWheel> createState() => _TempoWheelState();
}

class _TempoWheelState extends State<TempoWheel> {
  double _rest = 0;
  Timer? _repeat;

  void _add(int by) {
    final next = (widget.bpm + by).clamp(Beat.slowest, Beat.fastest);
    if (next != widget.bpm) widget.onChanged(next);
  }

  void _hold(int by) => _repeat = Timer.periodic(const Duration(milliseconds: 70), (_) => _add(by));
  void _release() => _repeat?.cancel();

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context);
    Widget button(IconData icon, int by, String label) => GestureDetector(
      onLongPressStart: (_) => _hold(by),
      onLongPressEnd: (_) => _release(),
      onLongPressCancel: _release,
      child: IconButton(tooltip: label, icon: Icon(icon), onPressed: () => _add(by)),
    );
    return Container(
      height: 60,
      decoration: BoxDecoration(color: Palette.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: Palette.border)),
      child: Row(
        children: [
          button(Icons.remove, -1, t('Langsamer', 'Slower')),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (d) {
                _rest += d.delta.dx / 5;
                final whole = _rest.truncate();
                _rest -= whole;
                if (whole != 0) _add(whole);
              },
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Swap(alignment: Alignment.center, milliseconds: 130, child: Text('${widget.bpm}', key: ValueKey(widget.bpm), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.1, fontFeatures: figures))),
                    const Text('BPM', style: TextStyle(fontSize: 11.5, color: Palette.muted, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ),
          ),
          button(Icons.add, 1, t('Schneller', 'Faster')),
        ],
      ),
    );
  }
}

class _StepKey extends StatelessWidget {
  const _StepKey({required this.hit, required this.color, required this.now, required this.label, required this.onTap, required this.onHold, required this.glow});

  final Hit hit;
  final Color color;
  final bool now;
  final String label;
  final VoidCallback onTap, onHold;

  /// How brightly it shines, and what tells when that changes.
  final (Listenable, double Function()) glow;

  @override
  Widget build(BuildContext context) {
    final on = hit != Hit.none, base = on ? color.withValues(alpha: hit == Hit.soft ? 0.45 : 1) : Color.lerp(Palette.raised, color, 0.1)!;
    return Semantics(
      button: true,
      toggled: on,
      label: label,
      child: Press(
        onTap: onTap,
        onLongPress: onHold,
        child: ListenableBuilder(
          listenable: glow.$1,
          builder: (context, child) {
            final v = on && !calm(context) ? glow.$2() : 0.0;
            return Transform.scale(
              scale: 1 + 0.09 * v,
              child: AnimatedContainer(
                duration: Duration(milliseconds: v > 0 ? 0 : 160),
                height: 46,
                decoration: BoxDecoration(
                  color: Color.lerp(base, Colors.white, 0.55 * v),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: now ? Palette.text : (on ? Colors.transparent : Palette.border), width: now ? 2.5 : 1),
                  boxShadow: [if (v > 0.03) BoxShadow(color: color.withValues(alpha: 0.75 * v), blurRadius: 18 * v)],
                ),
                alignment: Alignment.topCenter,
                padding: const EdgeInsets.only(top: 7),
                child: child,
              ),
            );
          },
          // An accent has a dark bar on top.
          child: hit == Hit.accent ? Container(width: 16, height: 4, decoration: BoxDecoration(color: Palette.background, borderRadius: BorderRadius.circular(2))) : const SizedBox(),
        ),
      ),
    );
  }
}

/// A pad to play. It also lights up when the running beat hits its drum.
class DrumPad extends StatefulWidget {
  const DrumPad({super.key, required this.drum, required this.name, required this.lights, required this.onHit});

  final Drum drum;
  final String name;
  final DrumLights lights;
  final VoidCallback onHit;

  @override
  State<DrumPad> createState() => _DrumPadState();
}

class _DrumPadState extends State<DrumPad> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final color = Palette.ofDrum(widget.drum);
    return Semantics(
      button: true,
      label: widget.name,
      onTap: widget.onHit,
      excludeSemantics: true,
      // A listener reacts when the finger comes down, not when it goes up again.
      child: Listener(
        onPointerDown: (_) {
          widget.onHit();
          setState(() => _down = true);
        },
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: AnimatedScale(
          scale: _down && !calm(context) ? 0.94 : 1,
          duration: Duration(milliseconds: _down ? 40 : 260),
          curve: _down ? Curves.easeOut : Curves.easeOutBack,
          child: ListenableBuilder(
            listenable: widget.lights,
            builder: (context, _) {
              final v = calm(context) ? (_down ? 0.85 : 0.0) : widget.lights.level(widget.drum);
              return CustomPaint(
                painter: _PadPainter(color, v),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(widget.name, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: v > 0.55 ? Palette.background : Palette.text)),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PadPainter extends CustomPainter {
  _PadPainter(this.color, this.level);

  final Color color;
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size, shape = RRect.fromRectAndRadius(area, const Radius.circular(14));
    if (level > 0.03) {
      canvas.drawRRect(
        shape.inflate(2),
        Paint()
          ..color = color.withValues(alpha: 0.6 * level)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 12 * level),
      );
    }
    // The light sits in the middle and runs outwards.
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = RadialGradient(
          radius: 0.9,
          colors: [Color.lerp(Color.lerp(Palette.raised, color, 0.22), Colors.white, 0.15 * level)!, Color.lerp(Palette.raised, color, 0.08)!].map((c) => Color.lerp(c, color, 0.9 * level)!).toList(),
        ).createShader(area),
    );
    canvas.drawRRect(
      shape.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.lerp(color.withValues(alpha: 0.5), Colors.white, 0.6 * level)!,
    );
    if (level > 0.05) {
      canvas
        ..save()
        ..clipRRect(shape)
        ..drawCircle(
          area.center,
          size.width * (0.15 + 0.55 * (1 - level)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5 * level
            ..color = Colors.white.withValues(alpha: 0.5 * level),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_PadPainter old) => old.level != level || old.color != color;
}

/// All drums and steps of a bar at a glance.
class StepGrid extends StatelessWidget {
  const StepGrid({super.key, required this.beat, required this.pattern, required this.half, required this.selected, required this.player, required this.lights, required this.rowHeight, required this.onStep, required this.onHold, required this.onDrum, required this.onDrumHold});

  final Beat beat;
  final Pattern pattern;
  final int half;
  final Drum selected;
  final BeatPlayer player;
  final DrumLights lights;
  final double rowHeight;
  final void Function(Drum drum, int step) onStep, onHold;
  final void Function(Drum drum) onDrum, onDrumHold;

  static const _names = 84.0;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), perBar = pattern.perBeat * 4;
    return LayoutBuilder(
      builder: (context, size) {
        final step = (size.maxWidth - _names) / perBar;
        Drum drumAt(Offset p) => Drum.values[(p.dy / rowHeight).floor().clamp(0, Drum.values.length - 1)];
        void act(Offset p, void Function(Drum, int) onStep, void Function(Drum) onDrum) =>
            p.dx < _names ? onDrum(drumAt(p)) : onStep(drumAt(p), half * perBar + ((p.dx - _names) / step).floor().clamp(0, perBar - 1));
        return GestureDetector(
          onTapUp: (d) => act(d.localPosition, onStep, onDrum),
          onLongPressStart: (d) => act(d.localPosition, onHold, onDrumHold),
          child: ValueListenableBuilder(
            valueListenable: player.now,
            builder: (context, now, _) => CustomPaint(
              size: Size(size.maxWidth, rowHeight * Drum.values.length),
              painter: _GridPainter(
                beat: beat,
                pattern: pattern,
                from: half * perBar,
                selected: selected,
                now: now != null && now.pattern == player.pattern ? now.step - half * perBar : -1,
                showing: now != null && now.pattern == player.pattern,
                names: [for (final d in Drum.values) t(d.de, d.en)],
                left: _names,
                lights: calm(context) ? null : lights,
                state: Object.hashAll([for (final s in pattern.steps.values) ...s, ...beat.muted]),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({required this.beat, required this.pattern, required this.from, required this.selected, required this.now, required this.showing, required this.names, required this.left, required this.state, this.lights}) : super(repaint: lights);

  final DrumLights? lights;

  final Beat beat;
  final Pattern pattern;
  final int from, now, state;

  /// Whether the pattern that sounds is the one shown.
  final bool showing;
  final Drum selected;
  final List<String> names;
  final double left;

  @override
  void paint(Canvas canvas, Size size) {
    final perBar = pattern.perBeat * 4, w = (size.width - left) / perBar, h = size.height / Drum.values.length;
    final row = Drum.values.indexOf(selected);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, row * h, size.width, h), const Radius.circular(6)), Paint()..color = Palette.raised);
    if (now >= 0 && now < perBar) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left + now * w, 0, w, size.height), const Radius.circular(4)), Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Palette.beats[now ~/ pattern.perBeat].withValues(alpha: 0.5), Palette.beats[now ~/ pattern.perBeat].withValues(alpha: 0.12)]).createShader(Rect.fromLTWH(0, 0, 1, size.height)));
    for (final (r, drum) in Drum.values.indexed) {
      final muted = beat.muted.contains(drum);
      final name = TextPainter(
        text: TextSpan(
          text: names[r],
          style: TextStyle(fontFamily: 'Roboto', fontSize: 12.5, fontWeight: drum == selected ? FontWeight.w700 : FontWeight.w400, color: muted ? const Color(0x66A3ABBB) : (drum == selected ? Palette.text : Palette.muted), decoration: muted ? TextDecoration.lineThrough : null),
        ),
        maxLines: 1,
        ellipsis: '...',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: left - 10);
      name.paint(canvas, Offset(6, r * h + (h - name.height) / 2));
      name.dispose();
      final hits = pattern.steps[drum]!, color = Palette.ofDrum(drum);
      for (var i = 0; i < perBar; i++) {
        final hit = hits[from + i], beatIndex = i ~/ pattern.perBeat;
        final cell = RRect.fromRectAndRadius(Rect.fromLTWH(left + i * w + 1.5, r * h + 2.5, w - 3, h - 5), const Radius.circular(3.5));
        canvas.drawRRect(cell, Paint()..color = beatIndex.isEven ? const Color(0xFF232834) : const Color(0xFF191D26));
        if (hit == Hit.none) continue;
        // What sounds shines, and glows on for a moment after the playhead has passed.
        final glow = muted || !showing ? 0.0 : lights?.levelAt(drum, from + i) ?? (i == now ? 0.8 : 0.0);
        if (glow > 0.03) {
          canvas.drawRRect(
            cell.inflate(1 + 2.5 * glow),
            Paint()
              ..color = color.withValues(alpha: 0.55 * glow)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * glow),
          );
        }
        final lit = Color.lerp(color, Colors.white, 0.6 * glow)!;
        canvas.drawRRect(cell.inflate(1.2 * glow), Paint()..color = lit.withValues(alpha: muted ? 0.25 : (hit == Hit.soft ? 0.42 : (hit == Hit.normal ? 0.82 : 1))));
        if (hit == Hit.accent) {
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(left + (i + 0.5) * w, r * h + 7), width: math.min(8, w * 0.45), height: 2.5), const Radius.circular(1.5)), Paint()..color = Palette.background);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.now != now || old.selected != selected || old.from != from || old.state != state || old.pattern != pattern || old.names.first != names.first;
}
