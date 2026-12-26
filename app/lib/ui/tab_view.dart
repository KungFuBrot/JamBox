/// The tablature: lines of bars that scroll along while the song plays.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../audio/drums.dart';
import '../music/score.dart';
import '../music/shapes.dart';
import 'look.dart';
import 'texts.dart';

/// A moment in a bar at which something is played.
class _Slot {
  _Slot(this.at);

  /// In quarters from the beginning of the song.
  final double at;
  final notes = <TabNote>[];
  double x = 0, width = 0;
}

class _BarBox {
  _BarBox(this.index, this.bar);

  final int index;
  final Bar bar;
  final slots = <_Slot>[];
  final chords = <ChordMark>[];
  double x = 0, width = 0;

  /// From a position in the song to a place on the line.
  double xOf(double at) {
    if (slots.isEmpty) return x + _pad + (at - bar.at) / bar.length * (width - 2 * _pad);
    if (at <= slots.first.at) return slots.first.x;
    for (var i = 0; i < slots.length; i++) {
      final next = i + 1 < slots.length ? slots[i + 1] : null, end = next?.at ?? bar.end, right = next?.x ?? x + width;
      if (at <= end) return slots[i].x + (at - slots[i].at) / math.max(1e-6, end - slots[i].at) * (right - slots[i].x);
    }
    return x + width;
  }
}

const _pad = 9.0;

class _System {
  final bars = <_BarBox>[];
  bool chords = false, sections = false;
  double height = 0, top = 0;
}

/// Which lines there are, and which bars stand on each.
class TabLayout {
  TabLayout(Score score, this.track, double width) : rows = track.drums ? 0 : track.tuning.length {
    if (track.drums) {
      drums.addAll({for (final n in track.notes) Drum.ofMidi(n.pitch)}.toList()..sort((a, b) => _drumOrder.indexOf(a) - _drumOrder.indexOf(b)));
    }
    final lines = track.drums ? math.max(1, drums.length) : rows;
    staff = (lines - 1) * gap;
    final boxes = [for (final (i, b) in score.bars.indexed) _BarBox(i, b)];
    for (final n in track.notes) {
      final box = boxes[score.barAt(n.at)];
      if (box.slots.isEmpty || n.at - box.slots.last.at > 0.02) box.slots.add(_Slot(n.at));
      box.slots.last.notes.add(n);
    }
    for (final c in track.chords) {
      boxes[score.barAt(c.at)].chords.add(c);
    }
    final room = width - margin * 2;
    var system = _System(), used = 0.0;
    void finish({bool last = false}) {
      if (system.bars.isEmpty) return;
      // Bars fill the line; a last one alone does not have to.
      final stretch = last ? math.min(1.6, room / used) : room / used;
      var x = margin;
      for (final b in system.bars) {
        b
          ..x = x
          ..width *= stretch;
        var at = x + _pad;
        final inner = b.slots.fold(0.0, (a, s) => a + s.width), scale = inner > 0 ? (b.width - 2 * _pad) / inner : 1;
        for (final s in b.slots) {
          s.x = at + 6;
          at += s.width * scale;
        }
        x += b.width;
      }
      system
        ..chords = track.chords.isNotEmpty
        ..sections = system.bars.any((b) => b.bar.section != null)
        ..top = height
        ..height = (system.sections ? 20 : 0) + (system.chords ? 24 : 12) + staff + 44;
      height += system.height;
      systems.add(system);
      system = _System();
      used = 0;
    }

    for (final b in boxes) {
      var sum = 2 * _pad;
      for (final (i, s) in b.slots.indexed) {
        final next = i + 1 < b.slots.length ? b.slots[i + 1].at : b.bar.end;
        s.width = math.max(15, 21 * math.sqrt(math.max(0.02, next - s.at) * 2)) + (s.notes.any((n) => n.fret > 9) ? 4 : 0);
        sum += s.width;
      }
      b.width = math.max(sum, b.chords.length * 46.0 + 12).clamp(52, room);
      if (used > 0 && used + b.width > room) finish();
      system.bars.add(b);
      used += b.width;
    }
    finish(last: true);
  }

  static const gap = 15.0, margin = 12.0;
  static const _drumOrder = [Drum.crash, Drum.ride, Drum.openHat, Drum.hat, Drum.shaker, Drum.cowbell, Drum.highTom, Drum.snare, Drum.clap, Drum.rim, Drum.lowTom, Drum.kick];

  final Track track;

  /// Number of strings; drums have a line each instead.
  final int rows;
  final drums = <Drum>[];
  final systems = <_System>[];
  late final double staff;
  double height = 0;

  int rowOf(TabNote n) => track.drums ? drums.indexOf(Drum.ofMidi(n.pitch)) : n.string;

  int systemAt(double at) {
    for (final (i, s) in systems.indexed) {
      if (at < s.bars.last.bar.end - 1e-6) return i;
    }
    return systems.length - 1;
  }
}

class TabView extends StatefulWidget {
  const TabView({super.key, required this.score, required this.track, required this.position, required this.playing, required this.onSeek, required this.onBar, required this.onChord, this.loop, this.top});

  final Score score;
  final Track track;
  final ValueListenable<double> position;
  final bool playing;
  final ValueChanged<double> onSeek;

  /// If set, taps choose bars instead of jumping there.
  final ValueChanged<int>? onBar;
  final ValueChanged<ChordMark> onChord;
  final (double, double)? loop;

  /// Stands above the first line and scrolls away with it.
  final Widget? top;

  @override
  State<TabView> createState() => _TabViewState();
}

class _TabViewState extends State<TabView> {
  final _scroll = ScrollController();
  TabLayout? _layout;
  double _width = 0;
  int _line = -1;

  /// After the user has scrolled, the page does not run away for a while.
  DateTime _leave = DateTime(2000);

  @override
  void initState() {
    super.initState();
    widget.position.addListener(_follow);
  }

  @override
  void didUpdateWidget(TabView old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_follow);
      widget.position.addListener(_follow);
    }
    if (old.score != widget.score || old.track != widget.track) _layout = null;
  }

  @override
  void dispose() {
    widget.position.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  void _follow() {
    final layout = _layout;
    if (layout == null || !_scroll.hasClients) return;
    final line = layout.systemAt(widget.position.value);
    if (line == _line) return;
    _line = line;
    if (DateTime.now().isBefore(_leave)) return;
    // The line being played stands near the top, so that the next ones can be seen.
    final view = _scroll.position.viewportDimension, s = layout.systems[line];
    final goal = (s.top - math.max(0, math.min(view * 0.28, view - s.height * 2))).clamp(0.0, _scroll.position.maxScrollExtent).toDouble();
    if ((goal - _scroll.offset).abs() < 4) return;
    unawaited(_scroll.animateTo(goal, duration: const Duration(milliseconds: 420), curve: Curves.easeInOutCubic));
  }

  void _tap(_System system, Offset at) {
    final bar = system.bars.lastWhere((b) => b.x <= at.dx, orElse: () => system.bars.first);
    final onBar = widget.onBar;
    if (onBar != null) return onBar(bar.index);
    final chords = system.chords ? (system.sections ? 20 : 0) + 24 : 0;
    if (at.dy < chords + 2) {
      final hit = bar.chords.where((c) => (bar.xOf(c.at) + 10 - at.dx).abs() < 32).firstOrNull;
      if (hit != null) return widget.onChord(hit);
    }
    // To the nearest note, or to the beginning of the bar.
    var best = bar.bar.at, distance = (bar.x - at.dx).abs();
    for (final s in bar.slots) {
      if ((s.x - at.dx).abs() < distance) {
        distance = (s.x - at.dx).abs();
        best = s.at;
      }
    }
    widget.onSeek(best);
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context);
    return LayoutBuilder(
      builder: (context, size) {
        if (_layout == null || _width != size.maxWidth) {
          _width = size.maxWidth;
          _layout = TabLayout(widget.score, widget.track, _width);
          _line = -1;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _follow();
          });
        }
        final layout = _layout!;
        return NotificationListener<UserScrollNotification>(
          onNotification: (n) {
            if (n.direction != ScrollDirection.idle) _leave = DateTime.now().add(const Duration(seconds: 4));
            return false;
          },
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              if (widget.top != null) SliverToBoxAdapter(child: widget.top),
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 28),
                sliver: SliverVariedExtentList.builder(
                  itemCount: layout.systems.length,
                  itemExtentBuilder: (i, _) => i < layout.systems.length ? layout.systems[i].height : null,
                  itemBuilder: (context, i) {
                    final system = layout.systems[i];
                    return Semantics(
                      label: '${t('Takt', 'Bar')} ${system.bars.first.index + 1} ${t('bis', 'to')} ${system.bars.last.index + 1}',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _tap(system, d.localPosition),
                        // The cursor moves behind the numbers, on a layer of its own, so that they need not be drawn again.
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            RepaintBoundary(child: CustomPaint(painter: _CursorPainter(layout, system, widget.position))),
                            RepaintBoundary(child: CustomPaint(painter: _SystemPainter(layout, system, t, loop: widget.loop))),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CursorPainter extends CustomPainter {
  _CursorPainter(this.layout, this.system, this.position) : super(repaint: position);

  final TabLayout layout;
  final _System system;
  final ValueListenable<double> position;

  @override
  void paint(Canvas canvas, Size size) {
    final at = position.value;
    final first = system.bars.first.bar.at, last = system.bars.last.bar.end;
    if (at < (first <= 0 ? -99 : first) || at >= last) return;
    final bar = system.bars.lastWhere((b) => b.bar.at <= at + 1e-6, orElse: () => system.bars.first), x = bar.xOf(math.max(at, first));
    final staff = (system.sections ? 20.0 : 0.0) + (system.chords ? 24 : 12), top = staff - 8;
    // What has just been struck glows on for a moment.
    const glow = 0.75;
    for (final b in system.bars) {
      if (b.bar.at > at || b.bar.end < at - glow) continue;
      for (final s in b.slots) {
        final since = (at - s.at) / glow;
        if (since < -0.01 || since >= 1) continue;
        final left = 1.0 - math.max(0.0, since);
        for (final n in s.notes) {
          final row = layout.rowOf(n);
          if (row < 0) continue;
          final color = layout.track.drums ? Palette.ofDrum(Drum.ofMidi(n.pitch)) : Palette.accent, center = Offset(s.x, staff + row * TabLayout.gap);
          canvas
            ..drawCircle(center, 10 + 9 * (1 - left), Paint()..color = color.withValues(alpha: 0.42 * left * left))
            ..drawCircle(center, 9, Paint()..color = color.withValues(alpha: 0.75 * left * left));
        }
      }
    }
    // The cursor draws a trail behind it.
    final trail = Rect.fromLTRB(math.max(system.bars.first.x, x - 34), top, x, top + layout.staff + 16);
    if (trail.width > 0) canvas.drawRect(trail, Paint()..shader = const LinearGradient(colors: [Color(0x00FF9D42), Color(0x3DFF9D42)]).createShader(trail));
    final line = Rect.fromLTWH(x - 1.25, top, 2.5, layout.staff + 16);
    canvas.drawRRect(RRect.fromRectAndRadius(line, const Radius.circular(2)), Paint()..color = Palette.accent);
  }

  @override
  bool shouldRepaint(_CursorPainter old) => old.system != system;
}

class _SystemPainter extends CustomPainter {
  _SystemPainter(this.layout, this.system, this.texts, {required this.loop});

  final TabLayout layout;
  final _System system;
  final Texts texts;
  final (double, double)? loop;

  static const _gap = TabLayout.gap;

  double get _top => (system.sections ? 20.0 : 0.0) + (system.chords ? 24 : 12);

  void _write(Canvas canvas, String text, Offset at, double size, Color color, {FontWeight weight = FontWeight.w500, bool center = true, bool italic = false}) {
    final p = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontFamily: 'Roboto', fontSize: size, color: color, fontWeight: weight, height: 1, fontStyle: italic ? FontStyle.italic : null, fontFeatures: figures)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final from = center ? at - Offset(p.width / 2, p.height / 2) : at;
    p.paint(canvas, from);
    p.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final lines = layout.track.drums ? math.max(1, layout.drums.length) : layout.rows, top = _top, bottom = top + layout.staff;
    final left = system.bars.first.x, right = system.bars.last.x + system.bars.last.width;
    final loop = this.loop;
    if (loop != null) {
      for (final b in system.bars) {
        if (b.bar.at >= loop.$1 - 0.01 && b.bar.end <= loop.$2 + 0.01) canvas.drawRect(Rect.fromLTRB(b.x, top - 7, b.x + b.width, bottom + 7), Paint()..color = const Color(0x1AFF9D42));
      }
    }
    final thin = Paint()
      ..color = const Color(0xFF454D5E)
      ..strokeWidth = 1;
    // The lines leave room for the numbers, so that the glow of the cursor can shine through behind them.
    final gaps = [for (var r = 0; r < lines; r++) <(double, double)>[]];
    if (!layout.track.drums) {
      for (final b in system.bars) {
        for (final s in b.slots) {
          for (final n in s.notes) {
            final row = layout.rowOf(n), half = _textOf(n).length * (n.has(Way.grace) ? 2.9 : 3.9) + 2.5;
            if (row >= 0 && row < lines) gaps[row].add((s.x - half, s.x + half));
          }
        }
      }
    }
    for (var r = 0; r < lines; r++) {
      var from = left;
      final y = top + r * _gap;
      for (final (a, b) in gaps[r]) {
        if (a > from) canvas.drawLine(Offset(from, y), Offset(a, y), thin);
        from = math.max(from, b);
      }
      if (from < right) canvas.drawLine(Offset(from, y), Offset(right, y), thin);
    }
    final wall = Paint()
      ..color = const Color(0xFF7A8397)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(left, top), Offset(left, bottom), wall);
    for (final b in system.bars) {
      canvas.drawLine(Offset(b.x + b.width, top), Offset(b.x + b.width, bottom), wall);
      _write(canvas, '${b.index + 1}', Offset(b.x + 1, top - 13), 9.5, const Color(0xFF7A8397), center: false);
      if (b.bar.section != null) _write(canvas, b.bar.section!, Offset(b.x + 1, 3), 13, Palette.beats[2], weight: FontWeight.w700, center: false);
      for (final c in b.chords) {
        _write(canvas, texts.mark(c), Offset(b.xOf(c.at) - 5, top - 27), 15, Palette.accent, weight: FontWeight.w700, center: false);
      }
      _notes(canvas, b, top, bottom);
    }
  }

  static String _textOf(TabNote n) => n.has(Way.dead) ? 'x' : (n.has(Way.harmonic) ? '<${n.fret}>' : '${n.fret}');

  void _notes(Canvas canvas, _BarBox b, double top, double bottom) {
    final track = layout.track;
    for (final s in b.slots) {
      for (final n in s.notes) {
        final row = layout.rowOf(n), y = top + row * _gap;
        if (row < 0) continue;
        if (track.drums) {
          final color = Palette.ofDrum(Drum.ofMidi(n.pitch));
          canvas.drawCircle(Offset(s.x, y), n.velocity > 0.8 ? 5 : 4, Paint()..color = color);
          continue;
        }
        _write(canvas, _textOf(n), Offset(s.x, y), n.has(Way.grace) ? 10 : 13.5, Palette.text, weight: FontWeight.w700);
        _ways(canvas, b, s, n, y);
      }
      if (!track.drums && s.notes.any((n) => n.has(Way.palmMute))) _write(canvas, 'PM', Offset(s.x, bottom + 10), 8.5, Palette.muted);
    }
    if (!track.drums) _rhythm(canvas, b, bottom + 16);
  }

  /// The note on the same string after or before [n], if it is in this line.
  (_Slot, TabNote)? _neighbour(_BarBox b, _Slot s, TabNote n, int step) {
    final all = [for (final bar in system.bars) ...bar.slots];
    for (var i = all.indexOf(s) + step; i >= 0 && i < all.length; i += step) {
      for (final other in all[i].notes) {
        if (other.string == n.string) return (all[i], other);
      }
    }
    return null;
  }

  void _ways(Canvas canvas, _BarBox b, _Slot s, TabNote n, double y) {
    final pen = Paint()
      ..color = Palette.muted
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    if (n.has(Way.hammer)) {
      final before = _neighbour(b, s, n, -1);
      if (before != null) {
        final from = before.$1.x, middle = (from + s.x) / 2;
        canvas.drawPath(Path()..moveTo(from + 3, y - 8)..quadraticBezierTo(middle, y - 14, s.x - 3, y - 8), pen);
      }
    }
    if (n.has(Way.slide)) {
      final next = _neighbour(b, s, n, 1), to = next == null ? s.x + 16 : next.$1.x, up = next == null || next.$2.fret >= n.fret;
      if (to - s.x > 14) canvas.drawLine(Offset(s.x + 8, y + (up ? 4 : -4)), Offset(math.min(to - 8, s.x + 40), y + (up ? -4 : 4)), pen);
    }
    if (n.has(Way.bend)) {
      final half = (n.bend * 2).round() / 2, text = half == 2 ? texts('ganz', 'full') : (half == 1 ? '1/2' : (half == 0.5 ? '1/4' : (half == 3 ? '1 1/2' : texts.decimal(half / 2))));
      final x = s.x + 8, peak = math.max(8.0, y - 17);
      canvas
        ..drawPath(Path()..moveTo(x, y - 2)..quadraticBezierTo(x + 7, y - 3, x + 7, peak + 3), pen)
        ..drawPath(Path()..moveTo(x + 4, peak + 5)..lineTo(x + 7, peak)..lineTo(x + 10, peak + 5), pen);
      _write(canvas, text, Offset(x + 8, peak - 5), 8.5, Palette.muted);
    }
    if (n.has(Way.vibrato)) {
      final path = Path()..moveTo(s.x - 6, y - 10);
      for (var i = 0; i < 4; i++) {
        path.relativeQuadraticBezierTo(1.7, i.isEven ? -4 : 4, 3.4, 0);
      }
      canvas.drawPath(path, pen);
    }
  }

  /// Stems and beams below the lines tell how long the notes are.
  void _rhythm(Canvas canvas, _BarBox b, double y) {
    final slots = [for (final s in b.slots) if (!s.notes.every((n) => n.has(Way.grace))) s];
    if (slots.isEmpty) return;
    final pen = Paint()
      ..color = const Color(0xFF8D96A8)
      ..strokeWidth = 1.4;
    final lengths = [
      for (final (i, s) in slots.indexed) math.min((i + 1 < slots.length ? slots[i + 1].at : b.bar.end) - s.at, s.notes.map((n) => n.length).reduce(math.max) + 0.02),
    ];
    bool triplet(double v) => [1 / 3, 2 / 3, 1 / 6].any((t) => (v - t).abs() < 0.025);
    int beams(double v) => v > 0.8 || (v - 2 / 3).abs() < 0.03 ? 0 : (v > 0.3 ? 1 : (v > 0.14 ? 2 : 3));
    const height = 12.0;
    for (final (i, s) in slots.indexed) {
      final v = lengths[i];
      if (v > 3.4) continue; // whole notes have no stem
      canvas.drawLine(Offset(s.x, y + (v > 1.7 ? height * 0.5 : 0)), Offset(s.x, y + height), pen);
      if ([0.375, 0.75, 1.5, 3.0].any((d) => (v - d).abs() < 0.03)) canvas.drawCircle(Offset(s.x + 4, y + height - 2), 1.3, Paint()..color = pen.color);
      final count = beams(v), beat = ((s.at - b.bar.at) + 1e-3).floor();
      final next = i + 1 < slots.length ? slots[i + 1] : null;
      final joined = next != null && ((next.at - b.bar.at) + 1e-3).floor() == beat ? beams(lengths[i + 1]) : 0;
      final before = i > 0 && ((slots[i - 1].at - b.bar.at) + 1e-3).floor() == beat ? beams(lengths[i - 1]) : 0;
      for (var k = 0; k < count; k++) {
        final line = Offset(0, y + height - k * 3.4);
        if (k < joined) {
          canvas.drawLine(line + Offset(s.x - 0.7, 0), line + Offset(next!.x + 0.7, 0), pen..strokeWidth = 2.2);
        } else if (k >= before) {
          canvas.drawLine(line + Offset(s.x - 0.7, 0), line + Offset(s.x + 5, 0), pen..strokeWidth = 2.2);
        }
      }
      pen.strokeWidth = 1.4;
      if (triplet(v) && (i == 0 || before == 0)) _write(canvas, '3', Offset(s.x + 8, y + height + 7), 9, Palette.muted, italic: true);
    }
  }

  @override
  bool shouldRepaint(_SystemPainter old) => old.system != system || old.loop != loop || old.texts.lang != texts.lang || old.texts.notes.german != texts.notes.german;
}

/// Names of the open strings if the guitar is tuned differently, and the capo.
class TuningNote extends StatelessWidget {
  const TuningNote({super.key, required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), other = !track.drums && !listEquals(track.tuning, standardTuning);
    if (track.drums || !other && track.capo == 0) return const SizedBox.shrink();
    return Text(
      [
        if (track.capo > 0) t('Kapodaster im ${track.capo}. Bund', 'Capo on fret ${track.capo}'),
        if (other) '${t('Stimmung', 'Tuning')} ${[for (final p in track.tuning.reversed) t.notes(p)].join(' ')}',
      ].join(', '),
      style: labelText,
    );
  }
}
