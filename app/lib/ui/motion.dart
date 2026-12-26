/// Movement: what lights up, swings and slides. Nothing here is needed to understand the app, so all of it
/// stays still if somebody has turned animations off on the phone.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../audio/beat_player.dart';
import '../audio/drums.dart';
import '../music/beat.dart';
import 'look.dart';

bool calm(BuildContext context) => MediaQuery.disableAnimationsOf(context);

/// How brightly each drum shines: at once when it sounds, then fading.
class DrumLights extends ChangeNotifier {
  DrumLights(TickerProvider provider, this.player) {
    _ticker = provider.createTicker(_tick);
    player.now.addListener(_step);
  }

  final BeatPlayer player;
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  final _levels = {for (final d in Drum.values) d: 0.0}, _steps = {for (final d in Drum.values) d: -1};

  /// The pulse of the beat, and which beat of the bar it was.
  double pulse = 0;
  int beat = 0;

  double level(Drum drum) => _levels[drum]!;

  /// The same, but only for the step that has just sounded.
  double levelAt(Drum drum, int step) => _steps[drum] == step ? _levels[drum]! : 0;

  void strike(Drum drum, [double level = 1]) {
    _levels[drum] = math.max(_levels[drum]!, level);
    _wake();
  }

  void _step() {
    final now = player.now.value;
    if (now == null) return;
    final beatNow = player.beat, pattern = beatNow.patterns[now.pattern];
    if (now.step >= pattern.length) return;
    for (final d in Drum.values) {
      final hit = pattern.steps[d]![now.step];
      if (hit == Hit.none || beatNow.muted.contains(d)) continue;
      _levels[d] = 0.45 + 0.55 * hit.velocity;
      _steps[d] = now.step;
    }
    if (now.step % pattern.perBeat == 0) {
      pulse = 1;
      beat = now.step ~/ pattern.perBeat % 4;
    }
    _wake();
  }

  void _wake() {
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
    notifyListeners();
  }

  void _tick(Duration time) {
    final seconds = (time - _last).inMicroseconds / 1e6, fade = math.exp(-seconds / 0.13);
    _last = time;
    var top = 0.0;
    for (final d in Drum.values) {
      _levels[d] = _levels[d]! * fade;
      top = math.max(top, _levels[d]!);
    }
    pulse *= math.exp(-seconds / 0.17);
    // Dark again: nothing has to be drawn until the next hit.
    if (math.max(top, pulse) < 0.015) {
      for (final d in Drum.values) {
        _levels[d] = 0;
      }
      pulse = 0;
      _ticker.stop();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    player.now.removeListener(_step);
    _ticker.dispose();
    super.dispose();
  }
}

/// A ring that spreads from behind [child] with every beat.
class PulseRing extends StatelessWidget {
  const PulseRing({super.key, required this.source, required this.level, required this.color, required this.child});

  final Listenable source;

  /// 1 on the beat, then falling to 0.
  final double Function() level;
  final Color Function() color;
  final Widget child;

  @override
  Widget build(BuildContext context) => calm(context) ? child : CustomPaint(painter: _RingPainter(source, level, color), child: RepaintBoundary(child: child));
}

class _RingPainter extends CustomPainter {
  _RingPainter(Listenable source, this.level, this.color) : super(repaint: source);

  final double Function() level;
  final Color Function() color;

  @override
  void paint(Canvas canvas, Size size) {
    final v = level();
    if (v < 0.02) return;
    final radius = size.shortestSide / 2, center = size.center(Offset.zero), spread = (1 - v) * radius * 0.42;
    canvas
      ..drawCircle(center, radius + spread, Paint()..color = color().withValues(alpha: v * 0.28))
      ..drawCircle(
        center,
        radius + spread,
        Paint()
          ..color = color().withValues(alpha: v * 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 + 2 * v,
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) => true;
}

/// A shimmer at the top of the page that breathes with the beat.
class BeatGlow extends StatelessWidget {
  const BeatGlow({super.key, required this.lights});

  final DrumLights lights;

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _GlowPainter(lights, still: calm(context))));
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.lights, {required this.still}) : super(repaint: still ? null : lights);

  final DrumLights lights;
  final bool still;

  @override
  void paint(Canvas canvas, Size size) {
    final v = still ? 0.0 : lights.pulse, color = Color.lerp(Palette.accent, Palette.beats[lights.beat], v)!, area = Offset.zero & size;
    canvas.drawRect(
      area,
      Paint()..shader = RadialGradient(center: const Alignment(-0.75, -0.4), radius: 2.6, colors: [color.withValues(alpha: 0.10 + 0.20 * v), color.withValues(alpha: 0)]).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.still != still;
}

/// Gives way under the finger.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, this.onTap, this.onLongPress, this.depth = 0.92});

  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final double depth;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;

  void _set(bool down) {
    if (mounted && _down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onLongPress: widget.onLongPress,
    onTapDown: (_) => _set(true),
    onTapUp: (_) => _set(false),
    onTapCancel: () => _set(false),
    onLongPressEnd: (_) => _set(false),
    child: AnimatedScale(
      scale: _down && !calm(context) ? widget.depth : 1,
      duration: Duration(milliseconds: _down ? 60 : 260),
      curve: _down ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    ),
  );
}

/// Slides in from below when it appears; those with a higher [order] a little later.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.child, this.order = 0});

  final Widget child;
  final int order;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final int _wait = math.min(widget.order, 9) * 45;
  late final _controller = AnimationController(vsync: this, duration: Duration(milliseconds: 340 + _wait));
  late final _in = CurvedAnimation(parent: _controller, curve: Interval(_wait / (340 + _wait), 1, curve: Curves.easeOutCubic));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (calm(context)) {
      _controller.value = 1;
    } else if (_controller.status == AnimationStatus.dismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _in,
    child: SlideTransition(position: Tween(begin: const Offset(0, 0.22), end: Offset.zero).animate(_in), child: widget.child),
  );
}

/// Exchanges [child] with a short slide upwards, if its key has changed.
class Swap extends StatelessWidget {
  const Swap({super.key, required this.child, this.alignment = Alignment.centerLeft, this.distance = 0.35, this.milliseconds = 220});

  final Widget child;
  final Alignment alignment;
  final double distance;
  final int milliseconds;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: calm(context) ? Duration.zero : Duration(milliseconds: milliseconds),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    layoutBuilder: (now, before) => Stack(alignment: alignment, children: [...before, ?now]),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(position: Tween(begin: Offset(0, distance), end: Offset.zero).animate(animation), child: child),
    ),
    child: child,
  );
}

/// Six strings that swing, while the app listens to a song.
class SwingingStrings extends StatefulWidget {
  const SwingingStrings({super.key, this.height = 84});

  final double height;

  @override
  State<SwingingStrings> createState() => _SwingingStringsState();
}

class _SwingingStringsState extends State<SwingingStrings> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(seconds: 12));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    calm(context) ? _controller.stop() : _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: RepaintBoundary(child: CustomPaint(size: Size(double.infinity, widget.height), painter: _StringsPainter(_controller))));
}

class _StringsPainter extends CustomPainter {
  _StringsPainter(this.time) : super(repaint: time);

  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value * 12;
    for (var s = 0; s < 6; s++) {
      final y = size.height * (s + 0.5) / 6;
      // Each string is plucked again and again, at its own times.
      final since = (t * 0.75 + s * 0.31) % 1, strength = time.isAnimating ? math.exp(-since * 3.2) : 0.0;
      final path = Path()..moveTo(0, y);
      for (var x = 4.0; x <= size.width; x += 4) {
        final along = x / size.width;
        path.lineTo(x, y + math.sin(math.pi * along) * math.sin(2 * math.pi * (along * (2 + s % 3) - t * 6)) * strength * size.height * 0.075);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6 - s * 0.3
          ..color = Color.lerp(const Color(0xFF454D5E), Palette.beats[s % 4], strength)!,
      );
    }
  }

  @override
  bool shouldRepaint(_StringsPainter old) => false;
}

/// A small picture of its own for every song: colours and shape follow from its [seed].
class SongArt extends StatelessWidget {
  const SongArt({super.key, required this.seed, required this.icon, this.size = 48});

  final String seed;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.26),
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _ArtPainter(seed.codeUnits.fold(7, (a, c) => (a * 31 + c) & 0x3fffffff)),
          child: Align(
            alignment: const Alignment(0.82, 0.86),
            child: Icon(icon, size: size * 0.3, color: Colors.white.withValues(alpha: 0.92)),
          ),
        ),
      ),
    ),
  );
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.seed);
  final int seed;

  static const _pairs = [
    (Color(0xFFF4604F), Color(0xFF7A2A5E)), (Color(0xFFFF9D42), Color(0xFFB3363E)), (Color(0xFFF2B53A), Color(0xFFA9481F)), //
    (Color(0xFF3FA79B), Color(0xFF1C4A6E)), (Color(0xFF5B8DEF), Color(0xFF47308A)), (Color(0xFFD9609A), Color(0xFF5B2B86)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed), area = Offset.zero & size;
    final (a, b) = _pairs[seed % _pairs.length];
    canvas.drawRect(area, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]).createShader(area));
    // A few bars of sound across the picture.
    const count = 9;
    final gap = size.width / count, phase = random.nextDouble() * 6, wide = 0.5 + random.nextDouble();
    for (var i = 0; i < count; i++) {
      final h = size.height * (0.16 + 0.42 * (math.sin(phase + i * wide).abs() * 0.7 + random.nextDouble() * 0.3));
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset((i + 0.5) * gap, size.height * 0.44), width: gap * 0.5, height: h), Radius.circular(gap * 0.25)),
        Paint()..color = Colors.white.withValues(alpha: 0.30),
      );
    }
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.seed != seed;
}

/// The whole song as a wave; what has been played shines. Tap or push to jump.
class WaveSeek extends StatelessWidget {
  const WaveSeek({super.key, required this.peaks, required this.position, required this.fraction, required this.onSeek, required this.label, this.loop});

  /// Loudness along the song, 0 to 1.
  final List<double> peaks;
  final ValueListenable<double> position;

  /// From a position to its place, 0 to 1.
  final double Function(double) fraction;

  /// Gets the place, 0 to 1.
  final ValueChanged<double> onSeek;
  final String Function(double) label;
  final (double, double)? loop;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      void jump(Offset at) => onSeek((at.dx / size.maxWidth).clamp(0, 1));
      return ValueListenableBuilder(
        valueListenable: position,
        builder: (context, at, child) {
          final now = fraction(at).clamp(0.0, 1.0);
          return Semantics(
            slider: true,
            value: label(at),
            increasedValue: label(at),
            decreasedValue: label(at),
            onIncrease: () => onSeek(math.min(1, now + 0.05)),
            onDecrease: () => onSeek(math.max(0, now - 0.05)),
            child: child,
          );
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => jump(d.localPosition),
          onHorizontalDragUpdate: (d) => jump(d.localPosition),
          // From the estimate to the real loudness, once the recording has been loaded.
          child: TweenAnimationBuilder<List<double>>(
            tween: _PeaksTween(peaks),
            duration: Duration(milliseconds: calm(context) ? 0 : 600),
            curve: Curves.easeOutCubic,
            builder: (context, now, _) => RepaintBoundary(child: CustomPaint(size: Size(size.maxWidth, 44), painter: _WavePainter(now, position, fraction, loop))),
          ),
        ),
      );
    },
  );
}

class _PeaksTween extends Tween<List<double>> {
  _PeaksTween(List<double> peaks) : super(begin: [for (final _ in peaks) 0.04], end: peaks);

  @override
  List<double> lerp(double t) => [for (var i = 0; i < end!.length; i++) begin![i % begin!.length] + (end![i] - begin![i % begin!.length]) * t];
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.peaks, this.position, this.fraction, this.loop) : super(repaint: position);

  final List<double> peaks;
  final ValueListenable<double> position;
  final double Function(double) fraction;
  final (double, double)? loop;

  @override
  void paint(Canvas canvas, Size size) {
    final count = (size.width / 4.2).floor(), gap = size.width / count, now = fraction(position.value).clamp(0.0, 1.0) * size.width, loop = this.loop;
    if (loop != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(fraction(loop.$1) * size.width, 1, fraction(loop.$2) * size.width, size.height - 1), const Radius.circular(8)),
        Paint()..color = const Color(0x26FF9D42),
      );
    }
    final played = Paint()..shader = const LinearGradient(colors: [Color(0xFFF4604F), Palette.accent, Color(0xFFF7D154)]).createShader(Offset.zero & size), rest = Paint()..color = const Color(0xFF3A4252);
    for (var i = 0; i < count; i++) {
      final x = (i + 0.5) * gap, peak = peaks.isEmpty ? 0.1 : peaks[(i * peaks.length / count).floor()];
      // The bars rise a little where the song is now.
      final near = math.max(0, 1 - (x - now).abs() / 14), h = math.max(3.0, peak * (size.height - 14)) + near * 7;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, size.height / 2), width: gap * 0.6, height: h), Radius.circular(gap * 0.3)), x <= now ? played : rest);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(now, size.height / 2), width: 2.5, height: size.height - 4), const Radius.circular(2)), Paint()..color = Palette.text);
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.peaks != peaks || old.loop != loop;
}
