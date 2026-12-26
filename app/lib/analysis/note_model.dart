/// Finds the single notes in a recording.
///
/// This is Spotify's Basic Pitch (https://github.com/spotify/basic-pitch, Copyright 2022 Spotify AB, Apache 2.0),
/// a small neural network, written out in Dart. Its weights come from scripts/export_model.py. So it runs on
/// every device without a further library, and nothing leaves the phone.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// How likely a note sounds ([notes]) or begins ([onsets]), for each moment and each of the 88 keys of a piano.
class NoteMap {
  NoteMap(this.frames) : notes = Float32List(frames * keys), onsets = Float32List(frames * keys);

  static const keys = 88, lowest = 21, rate = 22050, hop = 256;

  final int frames;
  final Float32List notes, onsets;

  static double secondsOf(num frame) => frame * hop / rate;

  /// Takes over what was calculated elsewhere, from frame [at] on.
  void put(int at, Float32List notes, Float32List onsets) {
    final from = at * keys, count = math.min(notes.length, this.notes.length - from);
    if (count <= 0) return;
    this.notes.setRange(from, from + count, notes);
    this.onsets.setRange(from, from + count, onsets);
  }
}

/// A note as heard: from [start] to [end] in seconds, [pitch] as in MIDI.
class HeardNote {
  const HeardNote(this.start, this.end, this.pitch, this.strength);

  final double start, end, strength;
  final int pitch;
}

class _Layer {
  _Layer(_Reader r, this.outs, this.ins, this.high, this.wide, {this.stride = 1, required this.padHigh, required this.padWide}) : weights = Float32List(outs * ins * high * wide) {
    // From [out][in][time][pitch] to [time][pitch][in][out], the order in which they are used.
    for (var o = 0; o < outs; o++) {
      for (var i = 0; i < ins; i++) {
        for (var t = 0; t < high; t++) {
          for (var f = 0; f < wide; f++) {
            weights[((t * wide + f) * ins + i) * outs + o] = r.next();
          }
        }
      }
    }
    bias = r.take(outs);
  }

  final int outs, ins, high, wide, stride, padHigh, padWide;
  final Float32List weights;
  late final Float32List bias;
}

class _Reader {
  _Reader(this.data);
  final Float32List data;
  int at = 0;

  double next() => data[at++];
  Float32List take(int count) => Float32List.fromList(Float32List.sublistView(data, at, at += count));
}

class NoteModel {
  NoteModel(ByteData data) : this._(_Reader(Float32List.fromList([for (var i = 0; i + 4 <= data.lengthInBytes; i += 4) data.getFloat32(i, Endian.little)])));

  NoteModel._(_Reader r)
    : _real = r.take(_bins * _kernel),
      _imag = r.take(_bins * _kernel),
      _lowpass = r.take(_kernel),
      _lengths = r.take(_pitches),
      _scale = r.next(),
      _shift = r.next(),
      _contour1 = _Layer(r, 8, 8, 3, 39, padHigh: 1, padWide: 19),
      _contour2 = _Layer(r, 1, 8, 5, 5, padHigh: 2, padWide: 2),
      _note1 = _Layer(r, 32, 1, 7, 7, stride: 3, padHigh: 3, padWide: 2),
      _note2 = _Layer(r, 1, 32, 7, 3, padHigh: 3, padWide: 1),
      _onset1 = _Layer(r, 32, 8, 5, 5, stride: 3, padHigh: 2, padWide: 1),
      _onset2 = _Layer(r, 1, 33, 3, 3, padHigh: 1, padWide: 1);

  static const _bins = 36, _kernel = 256, _pitches = 309, _octaves = 9;
  static const _frames = 172, _samples = 43844, _margin = 15, _kept = _frames - 2 * _margin, _columns = 264;

  /// Browsers calculate with single numbers only, phones with four at once.
  static const _simd = !identical(0, 0.0);

  final Float32List _real, _imag, _lowpass, _lengths;
  final double _scale, _shift;
  final _Layer _contour1, _contour2, _note1, _note2, _onset1, _onset2;

  /// How many steps [run] needs for a recording, and how long a step is.
  static int steps(int samples) => (samples / stepSize).ceil();
  static const framesPerStep = _kept, stepSize = _kept * NoteMap.hop;

  /// Listens to [audio] (one channel, [NoteMap.rate]) from [offset] on, about 1.6 seconds per step.
  void run(Float32List audio, NoteMap map, int step, {int offset = 0}) {
    final window = Float32List(_samples), start = offset + step * stepSize - _margin * NoteMap.hop;
    for (var i = math.max(0, -start); i < _samples && start + i < audio.length; i++) {
      window[i] = audio[start + i];
    }
    final (notes, onsets) = predict(window);
    for (var t = 0; t < _kept && step * _kept + t < map.frames; t++) {
      final from = (t + _margin) * NoteMap.keys, to = (step * _kept + t) * NoteMap.keys;
      map.notes.setRange(to, to + NoteMap.keys, notes, from);
      map.onsets.setRange(to, to + NoteMap.keys, onsets, from);
    }
  }

  /// The network itself: two seconds of sound in, notes and onsets for 172 moments out.
  (Float32List notes, Float32List onsets) predict(Float32List window) {
    final stacked = _stack(_constantQ(window));
    final contour = _sigmoid(_conv(_relu(_conv(stacked, _columns, _contour1)), _columns, _contour2));
    const keys = NoteMap.keys;
    final notes = _sigmoid(_conv(_relu(_conv(contour, _columns, _note1)), keys, _note2));
    final features = _relu(_conv(stacked, _columns, _onset1));
    final joined = Float32List(_frames * keys * 33);
    for (var i = 0; i < _frames * keys; i++) {
      joined[i * 33] = notes[i];
      joined.setRange(i * 33 + 1, i * 33 + 33, features, i * 32);
    }
    return (notes, _sigmoid(_conv(joined, keys, _onset2)));
  }

  /// Strength of the pitches, three per semitone, on a logarithmic scale from 0 to 1.
  Float32List _constantQ(Float32List window) {
    final out = Float32List(_frames * _pitches);
    var signal = window, stride = 256;
    for (var octave = 0; octave < _octaves; octave++) {
      final first = _pitches - _bins * (octave + 1);
      const pad = _kernel ~/ 2;
      final n = signal.length, padded = Float32List(n + 2 * pad);
      padded.setRange(pad, pad + n, signal);
      for (var i = 1; i <= pad; i++) {
        padded[pad - i] = signal[i];
        padded[pad + n - 1 + i] = signal[n - 1 - i];
      }
      for (var t = 0; t < _frames; t++) {
        final from = t * stride;
        for (var b = math.max(0, -first); b < _bins; b++) {
          var re = 0.0, im = 0.0;
          for (var k = 0, w = b * _kernel; k < _kernel; k++, w++) {
            final x = padded[from + k];
            re += x * _real[w];
            im += x * _imag[w];
          }
          out[t * _pitches + first + b] = (re * re + im * im) * _lengths[first + b] * _lengths[first + b];
        }
      }
      if (octave < _octaves - 1) signal = _halve(signal);
      stride ~/= 2;
    }
    var low = double.infinity, high = double.negativeInfinity;
    for (var i = 0; i < out.length; i++) {
      final v = 10 * math.log(out[i] + 1e-10) / math.ln10;
      out[i] = v;
      if (v < low) low = v;
      if (v > high) high = v;
    }
    final range = high - low;
    for (var i = 0; i < out.length; i++) {
      out[i] = (range > 0 ? (out[i] - low) / range : 0) * _scale + _shift;
    }
    return out;
  }

  Float32List _halve(Float32List signal) {
    const pad = 127;
    final out = Float32List((signal.length + 2 * pad - _kernel) ~/ 2 + 1);
    for (var i = 0; i < out.length; i++) {
      final from = i * 2 - pad;
      var sum = 0.0;
      for (var k = math.max(0, -from); k < _kernel && from + k < signal.length; k++) {
        sum += signal[from + k] * _lowpass[k];
      }
      out[i] = sum;
    }
    return out;
  }

  /// Lays the overtones of each pitch behind one another: an octave below, the pitch, its overtones 2 to 7.
  static Float32List _stack(Float32List q) {
    const shifts = [-36, 0, 36, 57, 72, 84, 93, 101];
    final out = Float32List(_frames * _columns * 8);
    for (var t = 0; t < _frames; t++) {
      for (var f = 0; f < _columns; f++) {
        for (var h = 0; h < 8; h++) {
          final from = f + shifts[h];
          if (from >= 0 && from < _pitches) out[(t * _columns + f) * 8 + h] = q[t * _pitches + from];
        }
      }
    }
    return out;
  }

  static Float32List _relu(Float32List x) {
    for (var i = 0; i < x.length; i++) {
      if (x[i] < 0) x[i] = 0;
    }
    return x;
  }

  static Float32List _sigmoid(Float32List x) {
    for (var i = 0; i < x.length; i++) {
      x[i] = 1 / (1 + math.exp(-x[i]));
    }
    return x;
  }

  /// A layer of the network. Both sides are ordered [time][pitch][channel].
  static Float32List _conv(Float32List x, int width, _Layer l) {
    final columns = (width + 2 * l.padWide - l.wide) ~/ l.stride + 1;
    final out = Float32List(_frames * columns * l.outs);
    final fast = _simd && l.outs > 1;
    final weights4 = fast ? Float32x4List.sublistView(l.weights) : Float32x4List(0);
    final bias4 = fast ? Float32x4List.sublistView(l.bias) : weights4, out4 = fast ? Float32x4List.sublistView(out) : weights4;
    for (var t = 0; t < _frames; t++) {
      final t0 = math.max(0, l.padHigh - t), t1 = math.min(l.high, _frames + l.padHigh - t);
      for (var f = 0; f < columns; f++) {
        final left = f * l.stride - l.padWide;
        final f0 = math.max(0, -left), f1 = math.min(l.wide, width - left);
        final to = (t * columns + f) * l.outs;
        if (l.outs == 1) {
          var sum = l.bias[0];
          for (var kt = t0; kt < t1; kt++) {
            var at = ((t + kt - l.padHigh) * width + left + f0) * l.ins, w = (kt * l.wide + f0) * l.ins;
            for (final end = w + (f1 - f0) * l.ins; w < end; w++, at++) {
              sum += x[at] * l.weights[w];
            }
          }
          out[to] = sum;
        } else if (_simd) {
          _eight(x, width, l, t, left, t0, t1, f0, f1, weights4, bias4, out4, to ~/ 4);
        } else {
          _single(x, width, l, t, left, t0, t1, f0, f1, out, to);
        }
      }
    }
    return out;
  }

  /// Eight output channels at a time, in two groups of four.
  static void _eight(Float32List x, int width, _Layer l, int t, int left, int t0, int t1, int f0, int f1, Float32x4List weights, Float32x4List bias, Float32x4List out, int to) {
    final groups = l.outs ~/ 4, ins = l.ins;
    for (var g = 0; g < groups; g += 2) {
      var a = bias[g], b = bias[g + 1];
      for (var kt = t0; kt < t1; kt++) {
        var at = ((t + kt - l.padHigh) * width + left + f0) * ins, w = (kt * l.wide + f0) * ins * groups + g;
        for (final end = at + (f1 - f0) * ins; at < end; at++, w += groups) {
          final v = Float32x4.splat(x[at]);
          a += v * weights[w];
          b += v * weights[w + 1];
        }
      }
      out[to + g] = a;
      out[to + g + 1] = b;
    }
  }

  static void _single(Float32List x, int width, _Layer l, int t, int left, int t0, int t1, int f0, int f1, Float32List out, int to) {
    final weights = l.weights, outs = l.outs, ins = l.ins;
    for (var o = 0; o < outs; o += 4) {
      var a = l.bias[o], b = l.bias[o + 1], c = l.bias[o + 2], d = l.bias[o + 3];
      for (var kt = t0; kt < t1; kt++) {
        var at = ((t + kt - l.padHigh) * width + left + f0) * ins, w = (kt * l.wide + f0) * ins * outs + o;
        for (final end = at + (f1 - f0) * ins; at < end; at++, w += outs) {
          final v = x[at];
          a += v * weights[w];
          b += v * weights[w + 1];
          c += v * weights[w + 2];
          d += v * weights[w + 3];
        }
      }
      out[to + o] = a;
      out[to + o + 1] = b;
      out[to + o + 2] = c;
      out[to + o + 3] = d;
    }
  }
}

/// Reads single notes from [map], as `output_to_notes_polyphonic` of Basic Pitch does.
///
/// [onset]: how sure the beginning of a note has to be. [frame]: how sure it has to be that it still sounds.
/// [shortest]: in moments of 11.6 ms.
List<HeardNote> readNotes(NoteMap map, {double onset = 0.5, double frame = 0.3, int shortest = 11, int lowest = 21, int highest = 108}) {
  const keys = NoteMap.keys, patience = 11;
  final n = map.frames, low = lowest - NoteMap.lowest, high = highest - NoteMap.lowest;
  if (n < 4) return const [];
  bool inside(int key) => key >= low && key <= high;

  // A sudden rise of a note counts as a beginning, too.
  var topOnset = 0.0, topRise = 0.0;
  final rise = Float32List(n * keys);
  for (var t = 0; t < n; t++) {
    for (var k = 0; k < keys; k++) {
      if (!inside(k)) continue;
      final i = t * keys + k;
      topOnset = math.max(topOnset, map.onsets[i]);
      if (t < 2) continue;
      final r = math.min(map.notes[i] - map.notes[i - keys], map.notes[i] - map.notes[i - 2 * keys]);
      if (r > 0) rise[i] = r;
      topRise = math.max(topRise, rise[i]);
    }
  }
  final onsets = Float32List(n * keys), left = Float32List(n * keys);
  for (var i = 0; i < onsets.length; i++) {
    if (!inside(i % keys)) continue;
    onsets[i] = math.max(map.onsets[i], topRise > 0 ? topOnset * rise[i] / topRise : 0);
    left[i] = map.notes[i];
  }

  final found = <HeardNote>[];
  void add(int start, int end, int key) {
    var sum = 0.0;
    for (var t = start; t < end; t++) {
      sum += map.notes[t * keys + key];
    }
    found.add(HeardNote(NoteMap.secondsOf(start), NoteMap.secondsOf(end), key + NoteMap.lowest, sum / (end - start)));
  }

  void clear(int t, int key) {
    left[t * keys + key] = 0;
    if (key < keys - 1) left[t * keys + key + 1] = 0;
    if (key > 0) left[t * keys + key - 1] = 0;
  }

  // From the end to the beginning, so that a note stops where the next one of the same pitch begins.
  for (var t = n - 2; t > 0; t--) {
    for (var k = keys - 1; k >= 0; k--) {
      final i = t * keys + k, v = onsets[i];
      if (v < onset || v <= onsets[i - keys] || v <= onsets[i + keys]) continue;
      var end = t + 1, quiet = 0;
      while (end < n - 1 && quiet < patience) {
        quiet = left[end * keys + k] < frame ? quiet + 1 : 0;
        end++;
      }
      end -= quiet;
      if (end - t <= shortest) continue;
      for (var j = t; j < end; j++) {
        clear(j, k);
      }
      add(t, end, k);
    }
  }

  // What still sounds clearly, but had no clear beginning. Strongest first.
  final rest = [for (var i = 0; i < left.length; i++) if (left[i] > frame) i]..sort((a, b) => left[b].compareTo(left[a]));
  for (final i in rest) {
    if (left[i] <= frame) continue; // used up by a stronger one
    final t = i ~/ keys, k = i % keys;
    left[i] = 0;
    var end = t + 1, quiet = 0;
    while (end < n - 1 && quiet < patience) {
      quiet = left[end * keys + k] < frame ? quiet + 1 : 0;
      clear(end++, k);
    }
    end = end - 1 - quiet;
    var start = t - 1;
    quiet = 0;
    while (start > 0 && quiet < patience) {
      quiet = left[start * keys + k] < frame ? quiet + 1 : 0;
      clear(start--, k);
    }
    start = start + 1 + quiet;
    if (end - start > shortest) add(start, end, k);
  }
  return found..sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : a.pitch - b.pitch);
}

/// Without overtones that were taken for notes of their own: weak ones that begin together with a much stronger
/// note an octave, a twelfth or two octaves below.
List<HeardNote> withoutGhosts(List<HeardNote> notes, {double weaker = 0.6}) => [
  for (final (i, n) in notes.indexed)
    if (![
      for (var k = i - 1; k >= 0 && n.start - notes[k].start < 0.06; k--) notes[k],
      for (var k = i + 1; k < notes.length && notes[k].start - n.start < 0.06; k++) notes[k],
    ].any((m) => const {12, 19, 24, 28, 31, 36}.contains(n.pitch - m.pitch) && n.strength < m.strength * weaker))
      n,
];
