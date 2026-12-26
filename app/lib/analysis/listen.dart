/// From the recording of a song to beats, bars and chords.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../music/chords.dart';
import 'beats.dart';
import 'harmony.dart';

/// What was heard in a recording.
class Heard {
  const Heard({required this.beats, required this.bars, required this.chords});

  /// Times in seconds.
  final List<double> beats;

  /// Which of the [beats] begin a bar.
  final List<int> bars;

  /// One per beat; null where no chord sounds.
  final List<Chord?> chords;

  double get bpm => beats.length < 2 ? 0 : 60 * (beats.length - 1) / (beats.last - beats.first);
}

/// [tempo]: in beats per minute, if it is known. [perBar]: beats per bar, if known.
Heard hear(Attacks attacks, Chroma chroma, double seconds, {double? tempo, int? perBar}) {
  final pulse = coverAll(findBeats(attacks.all, tempo ?? findTempo(attacks.all)), seconds);
  if (pulse.length < 4) return Heard(beats: pulse, bars: [if (pulse.isNotEmpty) 0], chords: [for (final _ in pulse) null]);
  final grid = [
    for (var i = 0; i < pulse.length; i++) ...[pulse[i], if (i + 1 < pulse.length) (pulse[i] + pulse[i + 1]) / 2],
  ];
  final news = _changes(chroma, grid, (pulse.last - pulse.first) / (pulse.length - 1));
  var found = findBars(grid, attacks, news, perBar ?? 4);
  if (perBar == null) {
    // Waltzes are rare, so they have to be much clearer.
    final waltz = findBars(grid, attacks, news, 3);
    if (waltz.fit > found.fit * 1.25 + 0.05) found = waltz;
  }
  final beats = [for (final i in found.beats) grid[i]], at = {for (final (n, i) in found.beats.indexed) i: n};
  final bars = [for (final i in found.bars) at[i]!], starts = bars.toSet();
  return Heard(beats: beats, bars: bars, chords: findChords(perBeat(chroma, beats, seconds), starts.contains));
}

/// How much the harmony changes at each of the [times]: the beat before compared with the beat after.
List<double> _changes(Chroma chroma, List<double> times, double beat) {
  final frames = (beat * Chroma.fps).clamp(2, 12).round();
  Float64List around(int from) {
    final sum = Float64List(24);
    for (var t = math.max(0, from); t < from + frames && t < chroma.frames; t++) {
      for (var n = 0; n < 12; n++) {
        sum[n] += math.sqrt(chroma.treble[t * 12 + n]);
        sum[n + 12] += math.sqrt(chroma.bass[t * 12 + n]);
      }
    }
    return sum;
  }

  // A new chord is already heard a little before it begins, as each moment of the analysis is 0.37 seconds wide.
  const early = -1;
  return [
    for (final time in times)
      if ((time * Chroma.fps).round() + early case final at) 1 - _alike(around(at - frames), around(at)),
  ];
}

double _alike(Float64List a, Float64List b) {
  var dot = 0.0, x = 0.0, y = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    x += a[i] * a[i];
    y += b[i] * b[i];
  }
  return x > 0 && y > 0 ? dot / math.sqrt(x * y) : 1;
}
