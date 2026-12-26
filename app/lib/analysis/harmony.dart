/// Finds the chords of a recording.
///
/// The way there: the strength of each pitch over time, cleaned from noise and drums; which notes explain
/// it together with their overtones (after Mauch and Dixon, "NNLS Chroma", 2010); then the most likely
/// sequence of chords.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../music/chords.dart';
import 'signal.dart';

const harmonyRate = 11025;

/// How much of each of the twelve notes sounds, in the bass and above. One row per moment.
class Chroma {
  Chroma(this.treble, this.bass, this.loudness, this.tuning);

  static const hop = 1024;
  static const fps = harmonyRate / hop;

  final Float32List treble, bass, loudness;

  /// How far the instruments are tuned away from 440 Hz, in semitones.
  final double tuning;

  int get frames => loudness.length;
}

const _perSemitone = 3, _lowest = 24, _notes = 80, _bands = _notes * _perSemitone;

/// [audio]: one channel at [harmonyRate].
Chroma findChroma(Float32List audio) {
  const size = 4096;
  final fft = Fft(size), window = hannWindow(size), spectrum = Float64List(size ~/ 2 + 1);
  final frames = math.max(1, audio.length ~/ Chroma.hop);

  // From evenly spaced frequencies to thirds of semitones.
  final first = Int32List(_bands), weights = <Float64List>[];
  for (var b = 0; b < _bands; b++) {
    final pitch = _lowest + (b - 1) / _perSemitone, f = 440 * math.pow(2, (pitch - 69) / 12) * size / harmonyRate;
    final width = math.max(1.0, f * (math.pow(2, 1 / 36) - 1));
    first[b] = math.max(1, (f - width).ceil());
    weights.add(Float64List.fromList([for (var k = first[b]; k <= (f + width).floor() && k <= size ~/ 2; k++) 1 - (k - f).abs() / width]));
  }
  final raw = Float32List(frames * _bands), loudness = Float32List(frames);
  for (var t = 0; t < frames; t++) {
    fft.magnitudes(audio, t * Chroma.hop + Chroma.hop ~/ 2 - size ~/ 2, window, spectrum);
    for (var b = 0; b < _bands; b++) {
      var sum = 0.0, total = 1e-9;
      final w = weights[b];
      for (var k = 0; k < w.length; k++) {
        sum += spectrum[first[b] + k] * w[k];
        total += w[k];
      }
      raw[t * _bands + b] = sum / math.sqrt(total);
      loudness[t] += sum * sum;
    }
    loudness[t] = math.sqrt(loudness[t]);
  }

  // Are the instruments tuned higher or lower? The strongest thirds of the semitones tell.
  var x = 0.0, y = 0.0;
  for (var i = 0; i < raw.length; i++) {
    final angle = 2 * math.pi * (i % _bands % _perSemitone - 1) / _perSemitone;
    x += raw[i] * math.cos(angle);
    y += raw[i] * math.sin(angle);
  }
  final tuning = math.atan2(y, x) / (2 * math.pi), shift = tuning * _perSemitone;

  final (profile, gram) = _overtones();
  final treble = Float32List(frames * 12), bass = Float32List(frames * 12);
  final row = Float64List(_bands), clean = Float64List(_bands), found = Float64List(_notes), target = Float64List(_notes), explained = Float64List(_notes);
  for (var t = 0; t < frames; t++) {
    for (var b = 0; b < _bands; b++) {
      final at = b + shift, i = at.floor(), f = at - i;
      double v(int j) => j >= 0 && j < _bands ? raw[t * _bands + j] : 0.0;
      row[b] = v(i) * (1 - f) + v(i + 1) * f;
    }
    _whiten(row, clean);

    // Which notes, each with its overtones, add up to this? Only positive amounts make sense.
    for (var n = 0; n < _notes; n++) {
      var sum = 0.0;
      for (final (band, amount) in profile[n]) {
        sum += clean[band] * amount;
      }
      target[n] = sum;
      found[n] = sum;
    }
    for (var round = 0; round < 20; round++) {
      for (var n = 0; n < _notes; n++) {
        var sum = 1e-6;
        for (var m = 0, g = n * _notes; m < _notes; m++, g++) {
          sum += gram[g] * found[m];
        }
        explained[n] = sum;
      }
      for (var n = 0; n < _notes; n++) {
        found[n] *= target[n] / explained[n];
      }
    }
    for (var n = 0; n < _notes; n++) {
      final pitch = n + _lowest, at = t * 12 + pitch % 12;
      treble[at] += found[n] * _ramp(pitch, 43, 55, 79, 96);
      bass[at] += found[n] * _ramp(pitch, 24, 30, 45, 57);
    }
  }
  return Chroma(treble, bass, loudness, tuning);
}

double _ramp(int pitch, int a, int b, int c, int d) => pitch <= a || pitch >= d ? 0 : (pitch < b ? (pitch - a) / (b - a) : (pitch > c ? (d - pitch) / (d - c) : 1));

/// Only what stands out from its surroundings of an octave, as loud where little sounds as where much sounds.
void _whiten(Float64List x, Float64List out) {
  const reach = 18;
  var sum = 0.0, squares = 0.0, count = 0;
  void put(int i, int sign) {
    if (i < 0 || i >= _bands) return;
    sum += sign * x[i];
    squares += sign * x[i] * x[i];
    count += sign;
  }

  for (var i = 0; i < reach; i++) {
    put(i, 1);
  }
  for (var b = 0; b < _bands; b++) {
    put(b + reach, 1);
    put(b - reach - 1, -1);
    final mean = sum / count, spread = math.sqrt(math.max(0, squares / count - mean * mean));
    out[b] = spread > 1e-9 && x[b] > mean ? (x[b] - mean) / spread : 0;
  }
}

/// What a note looks like: it and its overtones, each weaker than the one before. And how alike two notes look.
(List<List<(int, double)>>, Float64List) _overtones() {
  final full = [for (var n = 0; n < _notes; n++) Float64List(_bands)];
  final sparse = <List<(int, double)>>[];
  for (var n = 0; n < _notes; n++) {
    for (var h = 1; h <= 16; h++) {
      final center = n * _perSemitone + 1 + 12 * _perSemitone * math.log(h) / math.ln2;
      for (var b = (center - 1.5).ceil(); b <= center + 1.5; b++) {
        if (b >= 0 && b < _bands) full[n][b] += math.pow(0.72, h - 1) * (0.5 + 0.5 * math.cos(math.pi * (b - center) / 1.5));
      }
    }
    final length = math.sqrt(full[n].fold(0.0, (a, v) => a + v * v));
    for (var b = 0; b < _bands; b++) {
      full[n][b] /= length;
    }
    sparse.add([for (var b = 0; b < _bands; b++) if (full[n][b] > 0) (b, full[n][b])]);
  }
  final gram = Float64List(_notes * _notes);
  for (var a = 0; a < _notes; a++) {
    for (var b = 0; b < _notes; b++) {
      for (final (band, v) in sparse[a]) {
        gram[a * _notes + b] += v * full[b][band];
      }
    }
  }
  return (sparse, gram);
}

/// Which notes sound during each beat.
class BeatHarmony {
  BeatHarmony(this.treble, this.bass, this.loudness);
  final List<Float64List> treble, bass;
  final List<double> loudness;
}

/// [beats] and the end of the recording, in seconds, limit the beats.
BeatHarmony perBeat(Chroma chroma, List<double> beats, double end) {
  final treble = <Float64List>[], bass = <Float64List>[], loudness = <double>[];
  for (var i = 0; i < beats.length; i++) {
    final to = i + 1 < beats.length ? beats[i + 1] : end;
    // A frame looks at 0.37 seconds around it. Right after a beat it still hears the chord before.
    final from = beats[i] + (to - beats[i]) * 0.15;
    var a = (from * Chroma.fps).floor(), b = math.max((to * Chroma.fps).floor(), 0);
    a = a.clamp(0, chroma.frames - 1);
    b = b.clamp(a + 1, chroma.frames);
    final high = Float64List(12), low = Float64List(12);
    var loud = 0.0;
    for (var t = a; t < b; t++) {
      loud += chroma.loudness[t] / (b - a);
      for (var n = 0; n < 12; n++) {
        high[n] += math.sqrt(chroma.treble[t * 12 + n]); // the root: quiet notes belong to the chord as much as loud ones
        low[n] += chroma.bass[t * 12 + n];
      }
    }
    treble.add(_unit(high));
    bass.add(_unit(low));
    loudness.add(loud);
  }
  return BeatHarmony(treble, bass, loudness);
}

Float64List _unit(Float64List x) {
  final length = math.sqrt(x.fold(0.0, (a, v) => a + v * v));
  if (length > 0) {
    for (var i = 0; i < x.length; i++) {
      x[i] /= length;
    }
  }
  return x;
}

/// The key of a song: its root, and whether it is minor.
class Key {
  const Key(this.root, {required this.minor});
  final int root;
  final bool minor;

  /// The seven notes of its scale.
  Set<int> get scale => {for (final s in minor ? const [0, 2, 3, 5, 7, 8, 10] : const [0, 2, 4, 5, 7, 9, 11]) (root + s) % 12};
}

/// The key whose typical mixture of notes (Krumhansl and Kessler, 1982) is most like the song.
Key findKey(BeatHarmony harmony) {
  const major = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88];
  const minor = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17];
  final sum = Float64List(12);
  for (var i = 0; i < harmony.treble.length; i++) {
    for (var n = 0; n < 12; n++) {
      sum[n] += harmony.treble[i][n] + 0.5 * harmony.bass[i][n];
    }
  }
  final mean = sum.fold(0.0, (a, b) => a + b) / 12;
  var best = const Key(0, minor: false), top = double.negativeInfinity;
  for (final profile in [major, minor]) {
    final middle = profile.fold(0.0, (a, b) => a + b) / 12, size = math.sqrt(profile.fold(0.0, (a, b) => a + (b - middle) * (b - middle)));
    for (var root = 0; root < 12; root++) {
      var fit = 0.0;
      for (var n = 0; n < 12; n++) {
        fit += (sum[(root + n) % 12] - mean) * (profile[n] - middle) / size;
      }
      if (fit > top) {
        top = fit;
        best = Key(root, minor: profile == minor);
      }
    }
  }
  return best;
}

/// Chords the detection knows, and how much evidence the rarer ones need.
const _known = {
  ChordType.major: 0.0,
  ChordType.minor: 0.0,
  ChordType.seventh: 0.035,
  ChordType.minorSeventh: 0.035,
  ChordType.majorSeventh: 0.045,
  ChordType.sus4: 0.12,
  ChordType.sus2: 0.14,
  ChordType.diminished: 0.10,
  ChordType.halfDiminished: 0.10,
  ChordType.augmented: 0.15,
};

/// The most likely chord for each beat, null where nothing sounds. [barStart] tells whether a bar begins with a beat:
/// chords rather change there.
List<Chord?> findChords(BeatHarmony harmony, bool Function(int beat) barStart, {double inertia = 0.22}) {
  final n = harmony.treble.length;
  if (n == 0) return const [];
  final chords = [for (var root = 0; root < 12; root++) for (final type in _known.keys) Chord(root, type)];
  final masks = [
    for (final c in chords) _unit(Float64List.fromList([for (var i = 0; i < 12; i++) c.type.steps.any((s) => (c.root + s) % 12 == i) ? ((i - c.root) % 12 == 0 ? 1.0 : 0.9) : 0])),
  ];
  // Where the third is missing, the key of the song tells whether major or minor is meant.
  final scale = findKey(harmony).scale;
  final foreign = [for (final c in chords) 0.03 * c.notes.where((note) => !scale.contains(note)).length];
  final sorted = [...harmony.loudness]..sort();
  final silence = sorted[(n * 0.9).floor().clamp(0, n - 1)] * 0.04;
  final states = chords.length + 1;
  var score = Float64List(states);
  final back = <Int16List>[];
  for (var i = 0; i < n; i++) {
    final change = inertia * (barStart(i) ? 0.55 : 1.0);
    var top = 0;
    for (var s = 1; s < states; s++) {
      if (score[s] > score[top]) top = s;
    }
    final next = Float64List(states), from = Int16List(states);
    final quiet = harmony.loudness[i] < silence;
    for (var s = 0; s < states; s++) {
      final stay = score[s], jump = score[top] - change;
      from[s] = i == 0 || stay >= jump ? s : top;
      next[s] = i == 0 ? 0 : math.max(stay, jump);
      if (s == chords.length) {
        next[s] += quiet ? 1.2 : 0.3;
        continue;
      }
      final c = chords[s], mask = masks[s], treble = harmony.treble[i], bass = harmony.bass[i];
      var fit = 0.0;
      for (var k = 0; k < 12; k++) {
        fit += treble[k] * mask[k];
      }
      var deep = bass[c.root];
      for (final step in c.type.steps.skip(1)) {
        deep = math.max(deep, bass[(c.root + step) % 12] * 0.55);
      }
      next[s] += fit + 0.3 * deep - _known[c.type]! - foreign[s];
    }
    back.add(from);
    score = next;
  }
  var s = 0;
  for (var i = 1; i < states; i++) {
    if (score[i] > score[s]) s = i;
  }
  final out = List<Chord?>.filled(n, null);
  for (var i = n - 1; i >= 0; i--) {
    out[i] = s < chords.length ? chords[s] : null;
    s = back[i][s];
  }
  return out;
}
