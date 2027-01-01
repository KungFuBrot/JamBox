/// Recorded steel strings and synthesised instruments. The plucked string model follows Karplus and Strong.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'drums.dart';
import 'guitar.dart';

/// How an instrument sounds.
class Tone {
  const Tone({this.ring = 4, this.dull = 0.35, this.pick = 0.13, this.bright = 0.55, this.held = false, this.gain = 1, this.drive = false});

  /// Seconds until a string in the middle has faded away.
  final double ring;

  /// How fast the high overtones disappear, how bright the beginning is, and where along the string it is plucked.
  final double dull, bright, pick;

  /// Sounds steadily as long as the note lasts, such as an organ or a violin.
  final bool held;
  final double gain;

  /// Goes through the distortion of an electric guitar.
  final bool drive;

  static const steel = Tone(), bass = Tone(ring: 3.2, dull: 0.5, pick: 0.2, bright: 0.25, gain: 1.35);

  /// The nearest sound for an instrument number of General MIDI.
  static Tone ofProgram(int program) => switch (program) {
    24 => const Tone(ring: 2.6, dull: 0.5, pick: 0.2, bright: 0.35), // nylon strings
    25 => steel,
    26 => const Tone(ring: 3.4, dull: 0.52, pick: 0.25, bright: 0.3), // jazz guitar
    27 => const Tone(ring: 5, dull: 0.32, pick: 0.17, bright: 0.5), // clean electric guitar
    28 => const Tone(ring: 0.5, dull: 0.6, pick: 0.15, bright: 0.4), // muted
    29 || 30 => const Tone(ring: 7, dull: 0.4, pick: 0.15, bright: 0.5, drive: true, gain: 0.8),
    31 => const Tone(ring: 6, dull: 0.2, pick: 0.5, bright: 0.6),
    >= 32 && < 40 => bass,
    104 || 105 || 106 || 107 || 45 || 46 => const Tone(ring: 1.6, dull: 0.3, pick: 0.12, bright: 0.7), // banjo, sitar, harp
    < 16 => const Tone(ring: 3.5, dull: 0.42, pick: 0.12, bright: 0.45), // piano, bells
    _ => const Tone(held: true, gain: 0.5),
  };
}

/// One sounding note.
class StringVoice {
  StringVoice(this.key, this.group, Tone tone, double pitch, double velocity, {required this.frames, SteelGuitar? guitar, bool muted = false, bool dead = false, bool harmonic = false, bool soft = false, this.bend = 0, this.vibrato = false})
    : _held = tone.held,
      _gain = tone.gain * (0.25 + 0.75 * velocity) {
    frequency = 440 * math.pow(2, (pitch - 69) / 12).toDouble();
    if (_held) return;
    // Keep the model for articulations for which there is no recording.
    if (guitar != null && !dead && !muted && !harmonic && pitch >= 34 && pitch <= 88) {
      _recording = guitar.pluck(pitch, soft ? 0 : velocity);
      return;
    }
    final ring = dead ? 0.05 : (muted ? 0.22 : tone.ring * math.pow(196 / frequency, 0.35).toDouble());
    _damp = (dead || muted ? 0.75 : tone.dull) * 0.62;
    final period = soundRate / frequency;
    // The same loss per second, no matter how often the wave passes.
    _loss = math.pow(0.001, 1 / (frequency * ring)).toDouble();
    _line = Float64List(4096);
    // Pluck: noise for one round, duller if softly played or only hammered on.
    final n = period.ceil() + 4, random = math.Random(key * 31 + pitch.round());
    final cut = (tone.bright * (0.45 + 0.55 * velocity) * (soft ? 0.45 : 1)).clamp(0.08, 0.95);
    final raw = Float64List(n);
    var low = 0.0, mean = 0.0;
    for (var i = 0; i < n; i++) {
      low += cut * (random.nextDouble() * 2 - 1 - low);
      raw[i] = low;
      mean += low / n;
    }
    final gap = math.max(1, (period * (harmonic ? 0.5 : tone.pick)).round());
    var power = 0.0;
    for (var i = 0; i < n; i++) {
      final v = raw[i] - mean - (raw[(i - gap) % n] - mean) * 0.9;
      _line[i] = v;
      power += v * v;
    }
    final scale = 0.32 / math.sqrt(power / n + 1e-9);
    for (var i = 0; i < n; i++) {
      _line[i] *= scale;
    }
    _write = n;
  }

  /// Which note this is, and its string or key: a new note there ends this one.
  final int key, group;

  /// Where in the next piece of sound it begins.
  int start = 0;

  /// How long it sounds; then it fades out quickly.
  int frames;
  late final double frequency;

  /// In semitones: how far it is bent, and whether it trembles.
  final double bend;
  final bool vibrato, _held;

  final double _gain;
  GuitarNote? _recording;
  double _loss = 1, _damp = 0.3;
  late final Float64List _line;
  int _write = 0, _age = 0;
  double _filter = 0, _release = 1, _phase = 0, _phase2 = 0, _tone = 0;

  /// Moves the pitch, for slides; a factor.
  double glideTo = 1;
  double _glide = 1;

  /// Whether it comes from a recording, which already has the wooden body in it.
  bool get recorded => _recording != null;

  bool get done => _release < 0.001 || (_recording?.done ?? false);
  int get age => _age;
  void stop() => frames = math.min(frames, _age);


  /// Adds the next samples to [out].
  void render(Float64List out, int from, int to) {
    for (var i = from; i < to; i++) {
      var ratio = 1.0;
      if (bend > 0 || vibrato || glideTo != 1) {
        final t = _age / soundRate;
        var semitones = bend > 0 ? bend * math.min(1, t / 0.18) : 0.0;
        if (vibrato && t > 0.12) semitones += 0.22 * math.sin(2 * math.pi * 5.5 * t);
        final left = frames - _age;
        if (glideTo != 1 && left < soundRate * 0.09) _glide += (glideTo - _glide) * 0.0012;
        ratio = math.pow(2, semitones / 12) * _glide;
      }
      final v = _recording?.next(ratio) ?? (_held ? _organ(ratio) : _string(ratio));
      if (_age >= frames) _release *= _held ? 0.9985 : 0.9975;
      _age++;
      out[i] += v * _gain * _release;
    }
  }

  double _string(double ratio) {
    const mask = 4095;
    final w = 2 * math.pi * frequency / soundRate;
    final late = _late ??= math.atan2(_damp * math.sin(w), 1 - _damp * math.cos(w)) / w;
    final delay = math.max(3.0, soundRate / (frequency * ratio) - late);
    final at = _write - delay, i = at.floor(), f = at - i;
    // Between the samples: a curve through four of them.
    final a = _line[(i - 1) & mask], b = _line[i & mask], c = _line[(i + 1) & mask], d = _line[(i + 2) & mask];
    final v = b + 0.5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)));
    _filter = v * (1 - _damp) + _filter * _damp;
    _line[_write & mask] = _filter * _loss;
    _write++;
    return v;
  }

  double? _late;

  double _organ(double ratio) {
    final step = frequency * ratio / soundRate;
    _phase = (_phase + step) % 1;
    _phase2 = (_phase2 + step * 1.004) % 1;
    final cut = math.min(0.5, step * 5 + 0.02);
    _tone += cut * ((_phase + _phase2 - 1) - _tone);
    return _tone * math.min(1, _age / 1500);
  }
}

/// Distortion and loudspeaker of an electric guitar, for all notes of a track together.
class Amp {
  final _before = Biquad.high(140), _low = Biquad.low(4200, 0.8), _low2 = Biquad.low(5200), _middle = Biquad.peak(900, 0.8, 4);

  double call(double x) {
    final v = _before(x) * 9;
    return _middle(_low2(_low(v / (1 + v.abs())))) * 0.34;
  }
}

/// The wooden body of an acoustic guitar.
class Body {
  final _air = Biquad.peak(108, 2.2, 5), _top = Biquad.peak(215, 2.5, 4), _mud = Biquad.peak(420, 1.2, -2.5), _air2 = Biquad.peak(5200, 0.8, 2.5), _rumble = Biquad.high(62);

  double call(double x) => _rumble(_air2(_mud(_top(_air(x)))));
}

/// A small room, so that it does not sound as if inside the head (after Schroeder).
class Room {
  static const _delays = [1557, 1617, 1491, 1422], _passes = [225, 556];
  final _lines = [for (final d in _delays) Float64List(d)], _through = [for (final d in _passes) Float64List(d)];
  final _dull = Float64List(4);
  int _at = 0;

  double call(double x) {
    var sum = 0.0;
    for (var i = 0; i < 4; i++) {
      final line = _lines[i], k = _at % line.length, v = line[k];
      _dull[i] = v * 0.7 + _dull[i] * 0.3;
      line[k] = x + _dull[i] * 0.72;
      sum += v;
    }
    for (var i = 0; i < 2; i++) {
      final line = _through[i], k = _at % line.length, v = line[k], y = v - 0.5 * sum;
      line[k] = sum + 0.5 * y;
      sum = y;
    }
    _at++;
    return sum * 0.25;
  }
}
