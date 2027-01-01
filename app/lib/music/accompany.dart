/// Turns a sequence of chords into something to play on the guitar.
library;

import 'dart:math' as math;

import 'chords.dart';
import 'score.dart';
import 'shapes.dart';

enum Style {
  pick('Zupfen', 'Picking'),
  strum('Schlagen', 'Strumming'),
  once('Einmal anschlagen', 'Once per chord');

  const Style(this.de, this.en);
  final String de, en;
}

/// A chord and how long it lasts, in quarters.
class Span {
  const Span(this.from, this.to, this.chord);
  final double from, to;
  final Chord chord;
}

/// The grip for a chord: the one the user has chosen, else the easiest.
Shape? gripFor(Chord chord, Map<String, String> chosen) {
  final own = chosen['$chord'];
  if (own != null) {
    try {
      return Shape.parse(own);
    } on FormatException {
      // Not readable: take the usual one.
    }
  }
  return _easiest.putIfAbsent(chord, () => shapesFor(chord, limit: 1).firstOrNull);
}

final _easiest = <Chord, Shape?>{};

/// [spans] with the chords as they sound. With a [capo] the hand grips lower ones.
Track accompany(List<Span> spans, List<Bar> bars, {required Style style, int capo = 0, Map<String, String> grips = const {}, String name = ''}) {
  final notes = <TabNote>[], marks = <ChordMark>[];
  Chord? last;
  for (final span in spans) {
    final chord = span.chord.transposed(-capo), shape = gripFor(chord, grips);
    if (chord != last) marks.add(ChordMark(span.from, '$chord', chord: chord, shape: shape));
    last = chord;
    if (shape == null) continue;
    // From the lowest to the highest string that sounds: string of the track and fret.
    final strings = [for (var i = 0; i < 6; i++) if (shape.frets[i] >= 0) (5 - i, shape.frets[i])];
    void hit(double at, double length, List<(int, int)> which, double velocity) {
      for (final (string, fret) in which.reversed) {
        notes.add(TabNote(at, length, standardTuning[string] + fret + capo, string: string, fret: fret, velocity: velocity));
      }
    }

    // Every bar begins anew.
    for (var from = span.from; from < span.to - 0.01;) {
      final bar = bars.where((b) => b.end > from + 0.01).firstOrNull;
      final to = math.min(span.to, bar?.end ?? span.to), eighths = ((to - from) * 2).round();
      switch (style) {
        case Style.once:
          hit(from, to - from, strings, 0.8);
        case Style.strum:
          final top = strings.length > 4 ? strings.sublist(strings.length - 4) : strings;
          // Downstrokes cover the chord, upstrokes brush the top strings. _noOverlap stops
          // each string at its next stroke, so the bass can ring through the upstrokes.
          const strengths = [0.85, 0.0, 0.65, 0.5, 0.0, 0.58, 0.72, 0.5];
          for (var k = 0; k < eighths; k++) {
            final at = from + k / 2, velocity = strengths[k % strengths.length];
            if (velocity > 0) hit(at, to - at, k.isEven ? strings : top, velocity);
          }
        case Style.pick:
          final n = strings.length, low = strings[0], second = n > 4 ? strings[1] : low;
          final high = strings[n - 1], middle = strings[math.max(0, n - 2)], inner = strings[math.max(0, n - 3)];
          final round = eighths % 8 == 6 ? [low, inner, middle, high, middle, inner] : [low, inner, middle, high, second, inner, middle, inner];
          for (var k = 0; k < eighths; k++) {
            hit(from + k / 2, math.min(2.0, to - from - k / 2), [round[k % round.length]], k == 0 ? 0.85 : (k.isEven ? 0.65 : 0.55));
          }
      }
      from = to;
    }
  }
  notes.sort((a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.string - b.string);
  return Track(name: name, notes: _noOverlap(notes), capo: capo, chords: marks);
}

/// A string can only sound once at a time.
List<TabNote> _noOverlap(List<TabNote> notes) {
  final last = <int, int>{}, out = <TabNote>[];
  for (final n in notes) {
    final k = last[n.string];
    if (k != null && out[k].at + out[k].length > n.at) out[k] = out[k].lasting(n.at - out[k].at);
    last[n.string] = out.length;
    out.add(n);
  }
  return out;
}

/// With which capo the [chords] are easiest to play: the fret, and how many barre grips are left without and with it.
({int fret, int before, int after}) bestCapo(Iterable<Chord> chords) {
  final all = chords.toSet();
  int hard(int capo) => all.where((c) => gripFor(c.transposed(-capo), const {})?.barre != null).length;
  final before = hard(0);
  var fret = 0, after = before;
  for (var capo = 1; capo <= 7; capo++) {
    final h = hard(capo);
    if (h < after) {
      after = h;
      fret = capo;
    }
  }
  return (fret: fret, before: before, after: after);
}
