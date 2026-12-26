/// Finds the beat of a recording: its tempo, every single beat, and where the bars begin.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'signal.dart';

const beatRate = 22050, _hop = 256;
const _fps = beatRate / _hop;

/// How strongly something new begins at each moment, separately for all pitches and for the lowest ones (bass, kick drum).
class Attacks {
  Attacks(this.all, this.low);
  final Float32List all, low;

  static double secondsOf(num frame) => (frame * _hop + 512) / beatRate;

  /// The strongest of [x] around a moment.
  double near(Float32List x, double seconds) {
    final center = (seconds * _fps - 2).round();
    var top = 0.0;
    for (var t = math.max(0, center - 4); t <= center + 4 && t < x.length; t++) {
      top = math.max(top, x[t]);
    }
    return top;
  }

  static Attacks of(Float32List audio) {
    const size = 1024;
    final fft = Fft(size), window = hannWindow(size), spectrum = Float64List(size ~/ 2 + 1);
    // Bands that get wider upwards, as the ear hears them.
    final edges = <int>[];
    for (var f = 40.0; f < 10000; f *= math.pow(2, 1 / 4)) {
      final bin = math.max(1, (f * size / beatRate).round());
      if (edges.isEmpty || bin > edges.last) edges.add(bin);
    }
    final bands = edges.length - 1, frames = math.max(1, audio.length ~/ _hop);
    final all = Float32List(frames), low = Float32List(frames);
    var before = Float64List(bands), before2 = Float64List(bands);
    for (var t = 0; t < frames; t++) {
      fft.magnitudes(audio, t * _hop, window, spectrum);
      final now = Float64List(bands);
      for (var b = 0; b < bands; b++) {
        var sum = 0.0;
        for (var k = edges[b]; k < edges[b + 1]; k++) {
          sum += spectrum[k];
        }
        now[b] = math.log(1 + 10 * sum);
        final rise = now[b] - math.max(before[b], before2[b] * 0.98);
        if (rise > 0 && t > 0) {
          all[t] += rise;
          if (edges[b] * beatRate / size < 160) low[t] += rise;
        }
      }
      before2 = before;
      before = now;
    }
    return Attacks(_even(all), _even(low));
  }

  /// Without the slow ups and downs, so that quiet passages count as much as loud ones.
  static Float32List _even(Float32List x) {
    const reach = 86; // one second to each side
    final out = Float32List(x.length);
    var sum = 0.0, squares = 0.0, count = 0;
    void put(int i, int sign) {
      if (i < 0 || i >= x.length) return;
      sum += sign * x[i];
      squares += sign * x[i] * x[i];
      count += sign;
    }

    for (var i = 0; i < reach; i++) {
      put(i, 1);
    }
    for (var t = 0; t < x.length; t++) {
      put(t + reach, 1);
      put(t - reach - 1, -1);
      final mean = sum / count, spread = math.sqrt(math.max(0, squares / count - mean * mean));
      out[t] = math.max(0, (x[t] - mean) / (spread + 0.15));
    }
    return out;
  }
}

/// Beats per minute that fit [attacks] best. Between 50 and 210, the usual tempos are preferred.
double findTempo(Float32List attacks) {
  final longest = (_fps * 60 / 40).ceil() * 4, n = attacks.length;
  final similar = Float64List(longest + 2);
  // In pieces of twelve seconds, so that a tempo that drifts a little does not blur.
  const piece = 1024;
  for (var from = 0; from == 0 || from + piece ~/ 2 < n; from += piece ~/ 2) {
    final to = math.min(n, from + piece), part = Float64List(longest + 2);
    for (var lag = 0; lag < part.length; lag++) {
      var sum = 0.0;
      for (var t = from + lag; t < to; t++) {
        sum += attacks[t] * attacks[t - lag];
      }
      part[lag] = sum / math.max(1, to - from - lag * 0.5);
    }
    if (part[0] <= 0) continue;
    for (var lag = 0; lag < part.length; lag++) {
      similar[lag] += part[lag] / part[0];
    }
  }
  double at(double lag) {
    final i = lag.floor(), f = lag - i;
    return i + 1 < similar.length ? similar[i] * (1 - f) + similar[i + 1] * f : 0;
  }

  final mean = similar.fold(0.0, (a, b) => a + b) / similar.length;
  var best = 120.0, bestScore = double.negativeInfinity;
  for (var bpm = 50.0; bpm <= 210; bpm *= 1.004) {
    final lag = _fps * 60 / bpm;
    // After one beat, two, three ... the music resembles itself.
    var fit = 0.0, weights = 0.0;
    for (var k = 1; k * lag < longest; k++) {
      final w = k == 1 || k == 2 || k == 4 || k == 8 ? 1.0 : 0.5;
      fit += w * (at(k * lag) - mean);
      weights += w;
    }
    final octaves = math.log(bpm / 112) / math.ln2;
    final score = fit / weights * math.exp(-0.5 * octaves * octaves / (0.75 * 0.75));
    if (score > bestScore) {
      bestScore = score;
      best = bpm;
    }
  }
  return best;
}

/// The times of all beats in seconds, near [bpm] and on the strongest attacks (after Ellis, 2007).
List<double> findBeats(Float32List attacks, double bpm) {
  final period = _fps * 60 / bpm, n = attacks.length;
  if (n < period * 2) return [];
  // Somewhat blurred, as nobody plays exactly on the dot.
  final soft = Float64List(n), width = period / 32;
  final reach = (width * 3).ceil();
  for (var t = 0; t < n; t++) {
    for (var d = -reach; d <= reach; d++) {
      if (t + d >= 0 && t + d < n) soft[t] += attacks[t + d] * math.exp(-0.5 * d * d / (width * width));
    }
  }
  const strict = 800.0;
  final score = Float64List(n), previous = Int32List(n)..fillRange(0, n, -1);
  final near = (period / 2).round(), far = (period * 2).round();
  final cost = Float64List(far + 1);
  for (var d = near; d <= far; d++) {
    final l = math.log(d / period);
    cost[d] = strict * l * l;
  }
  for (var t = 0; t < n; t++) {
    var best = 0.0, from = -1;
    for (var d = near; d <= far && t - d >= 0; d++) {
      final s = score[t - d] - cost[d];
      if (s > best) {
        best = s;
        from = t - d;
      }
    }
    score[t] = soft[t] + best;
    previous[t] = from;
  }
  var last = n - 1;
  for (var t = math.max(0, n - period.round() - 1); t < n; t++) {
    if (score[t] > score[last]) last = t;
  }
  final frames = <int>[];
  for (var t = last; t >= 0; t = previous[t]) {
    frames.add(t);
  }
  return _calm([for (final t in frames.reversed) Attacks.secondsOf(t)]);
}

/// Every beat a little towards where its neighbours expect it. Playing along feels steadier then.
List<double> _calm(List<double> beats) {
  if (beats.length < 5) return beats;
  final out = <double>[];
  for (var i = 0; i < beats.length; i++) {
    final from = math.max(0, i - 4), to = math.min(beats.length - 1, i + 4);
    var n = 0, x = 0.0, y = 0.0, xx = 0.0, xy = 0.0;
    for (var j = from; j <= to; j++) {
      final d = (j - i).toDouble();
      n++;
      x += d;
      y += beats[j];
      xx += d * d;
      xy += d * beats[j];
    }
    final slope = (n * xy - x * y) / (n * xx - x * x);
    out.add((y - slope * x) / n);
  }
  return out;
}

/// Adds beats at the same distance before the first and after the last one, so that they cover the whole recording.
List<double> coverAll(List<double> beats, double seconds) {
  if (beats.length < 2) return beats;
  final k = math.min(8, beats.length - 1);
  final first = (beats[k] - beats[0]) / k, last = (beats.last - beats[beats.length - 1 - k]) / k;
  return [
    for (var i = (beats.first / first).floor(); i > 0; i--) beats.first - i * first,
    ...beats,
    for (var i = 1; beats.last + i * last < seconds; i++) beats.last + i * last,
  ];
}

/// Where beats and bars are, on a [grid] of half beats that may begin anywhere.
///
/// The steady pulse found before could just as well lie on the "and" between the beats, and songs have a bar that is
/// shorter now and then. So this looks for the most likely way through the whole song: bass, kick drum and changes of
/// the harmony ([news], one value per point of the grid) speak for the first beat of a bar.
({List<int> beats, List<int> bars, double fit}) findBars(List<double> grid, Attacks attacks, List<double> news, int perBar) {
  final low = _normal([for (final t in grid) attacks.near(attacks.low, t)]);
  final all = _normal([for (final t in grid) attacks.near(attacks.all, t)]);
  final change = _normal(news), states = perBar * 2;
  // What usually happens on each half beat of a bar, as measured in recordings with known bars (tool/measure.dart).
  final (changes, lows, attack) = perBar == 4
      ? (const [1.0, 0.0, -0.3, -0.3, -0.3, -0.35, -0.2, 0.0], const [0.4, -0.3, 0.0, -0.05, 0.1, 0.0, 0.0, -0.2], const [0.35, -0.3, 0.2, -0.1, 0.0, -0.1, 0.2, -0.2])
      : (const [1.0, 0.0, -0.3, -0.35, -0.2, 0.2], const [0.4, -0.3, 0.0, -0.1, 0.0, -0.2], const [0.35, -0.3, 0.1, -0.1, 0.1, -0.2]);
  double fits(int i, int state) => changes[state] * change[i] + lows[state] * low[i] + attack[state] * all[i];

  const slip = 9.0;
  var score = List.filled(states, 0.0);
  final back = <List<int>>[];
  for (var i = 0; i < grid.length; i++) {
    var top = 0;
    for (var s = 1; s < states; s++) {
      if (score[s] > score[top]) top = s;
    }
    final next = List.filled(states, 0.0), from = List.filled(states, 0);
    for (var s = 0; s < states; s++) {
      final before = (s - 1) % states;
      // Something new after a slip can only be the beginning of a bar.
      final jump = s == 0 && score[top] - slip > score[before];
      from[s] = jump ? top : before;
      next[s] = (jump ? score[top] - slip : score[before]) + fits(i, s);
    }
    back.add(from);
    score = next;
  }
  var s = 0;
  for (var k = 1; k < states; k++) {
    if (score[k] > score[s]) s = k;
  }
  final fit = score[s] / grid.length, beats = <int>[], bars = <int>[];
  for (var i = grid.length - 1; i >= 0; i--) {
    if (s.isEven) beats.add(i);
    if (s == 0) bars.add(i);
    s = back[i][s];
  }
  return (beats: beats.reversed.toList(), bars: bars.reversed.toList(), fit: fit);
}

List<double> _normal(List<double> x) {
  final mean = x.fold(0.0, (a, b) => a + b) / x.length;
  final spread = math.sqrt(x.fold(0.0, (a, b) => a + (b - mean) * (b - mean)) / x.length);
  return [for (final v in x) ((v - mean) / (spread + 1e-9)).clamp(-2.0, 3.0)];
}
