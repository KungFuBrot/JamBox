/// The bass of the drum computer: a synthesiser for one voice, as the machines behind techno and acid house were.
/// An oscillator, a filter with resonance that a short envelope opens, and slides from note to note.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'drums.dart';

enum BassSound {
  /// Saw wave with a sharp filter, after the TB-303.
  acid('Acid', 'Acid', filter: 1, open: 2.7, decay: 0.2, bite: 1, drive: 2.1, gate: 0.55, level: 0.33),

  /// The same with a square wave.
  hollow('Hohl', 'Hollow', filter: 0.95, open: 2.3, decay: 0.24, bite: 0.9, drive: 1.7, gate: 0.6, level: 0.32),

  /// Three saw waves slightly out of tune with each other.
  dark('Dunkel', 'Dark', filter: 0.8, open: 1.5, decay: 0.16, bite: 0.6, drive: 1.9, gate: 0.8, level: 0.36),

  /// Little more than the root, warmed up so that small loudspeakers have something to play.
  sub('Sub', 'Sub', filter: 0.6, open: 0.9, decay: 0.14, bite: 0.25, drive: 2.4, gate: 0.85, level: 0.4);

  const BassSound(this.de, this.en, {required this.filter, required this.open, required this.decay, required this.bite, required this.drive, required this.gate, required this.level});
  final String de, en;

  /// How far the filter reaches, by how many octaves the envelope opens it, and how quickly it closes again in seconds.
  final double filter, open, decay;

  /// Share of the resonance, distortion, how much of a step a note lasts, and volume.
  final double bite, drive, gate, level;
}

class _Event {
  _Event(this.at, this.kind, [this.pitch = 0, this.accent = false]);
  int at;
  final _Kind kind;
  final double pitch;
  final bool accent;
}

enum _Kind { strike, glide, release, duck }

/// Makes way for the bass drum and comes back, as if a compressor were listening to it.
class Pump {
  /// How much, from 0 to 1, and for how many frames.
  double amount = 0, frames = 10000;
  double _level = 1, _since = 1e9;
  static final _speed = 1 - math.exp(-1 / (0.0018 * soundRate));

  void hit() => _since = 0;

  void clear() {
    _level = 1;
    _since = 1e9;
  }

  /// How loud the next frame may be.
  double next() {
    _since++;
    final way = amount == 0 || _since >= frames ? 1.0 : 1 - amount * (1 - _since / frames) * (1 - 0.25 * _since / frames);
    return _level += (way - _level) * _speed;
  }
}

class BassSynth {
  BassSound sound = BassSound.acid;

  /// From 0 to 1: how open the filter is, and how much it whistles.
  double cutoff = 0.4, resonance = 0.5;

  final pump = Pump();

  final _events = <_Event>[];

  /// Begins a note [at] frames after the beginning of the next piece. [glide]: slides on from the note before.
  void play(int at, double pitch, {bool accent = false, bool glide = false}) => _add(_Event(at, glide && _held ? _Kind.glide : _Kind.strike, pitch, accent));

  void release(int at) => _add(_Event(at, _Kind.release));

  /// The bass drum sounds.
  void duck(int at) => _add(_Event(at, _Kind.duck));

  /// Whether a note is still sounding after everything that is planned.
  bool _held = false;

  void _add(_Event e) {
    if (e.kind != _Kind.duck) _held = e.kind != _Kind.release;
    var i = _events.length;
    while (i > 0 && _events[i - 1].at > e.at) {
      i--;
    }
    _events.insert(i, e);
  }

  void clear() {
    _events.clear();
    _held = _on = _accent = false;
    _p1 = 0;
    _p2 = 0.37;
    _p3 = 0.71;
    _amp = _env = _strength = _s1 = _s2 = _s3 = _s4 = _dcIn = _dcOut = 0;
    pump.clear();
    _open = _bite = null;
  }

  static const _twice = soundRate * 2;

  double _pitch = 33, _target = 33, _p1 = 0, _p2 = 0.37, _p3 = 0.71;
  double _amp = 0, _env = 0, _strength = 0;
  double _s1 = 0, _s2 = 0, _s3 = 0, _s4 = 0, _dcIn = 0, _dcOut = 0;

  /// The settings, reached softly, so that nothing crackles while a finger moves them.
  double? _open, _bite;
  bool _on = false, _accent = false;

  /// Rounds off the corner of a wave where it jumps, or it would sound like a cheap toy (polyBLEP).
  static double _corner(double phase, double step) {
    if (phase < step) {
      final t = phase / step;
      return t + t - t * t - 1;
    }
    if (phase > 1 - step) {
      final t = (phase - 1) / step;
      return t * t + t + t + 1;
    }
    return 0;
  }

  static double _saw(double phase, double step) => 2 * phase - 1 - _corner(phase, step);

  static double _tanh(double x) {
    if (x > 3) return 1;
    if (x < -3) return -1;
    final x2 = x * x;
    return x * (27 + x2) / (27 + 9 * x2);
  }

  /// Adds the next piece to [out].
  void render(Float64List out) {
    final glide = 1 - math.exp(-1 / (0.028 * soundRate)), up = 1 - math.exp(-1 / (0.0012 * soundRate)), down = math.exp(-1 / (0.007 * soundRate));
    final strengthSpeed = 1 - math.exp(-1 / (0.004 * soundRate));
    final bite = 3.95 * resonance * sound.bite;
    var opened = _open ?? cutoff, bites = _bite ?? bite;
    var next = 0, step = 0.0, g = 0.0, big = 0.0, k = 0.0, norm = 0.0;
    for (var i = 0; i < out.length; i++) {
      var changed = i % 16 == 0;
      for (; next < _events.length && _events[next].at <= i; next++) {
        final e = _events[next];
        changed = true;
        switch (e.kind) {
          case _Kind.strike:
            _pitch = _target = e.pitch;
            _accent = e.accent;
            _env = 1;
            _on = true;
          case _Kind.glide:
            _target = e.pitch;
            if (e.accent) _env = 1;
            _accent = e.accent;
          case _Kind.release:
            _on = false;
          case _Kind.duck:
            pump.hit();
        }
      }
      _pitch += (_target - _pitch) * glide;
      _amp = _on ? _amp + (1 - _amp) * up : _amp * down;
      _strength += ((_accent ? 1.0 : 0.0) - _strength) * strengthSpeed;
      _env *= math.exp(-1 / ((_accent ? 0.6 : 1) * sound.decay * soundRate));
      final duck = pump.next();
      if (_amp < 1e-5 && !_on) continue;
      if (changed) {
        opened += (cutoff - opened) * 0.03;
        bites += (bite - bites) * 0.03;
        final hertz = 440 * math.pow(2, (_pitch - 69) / 12).toDouble();
        step = hertz / _twice;
        // The filter follows the pitch a little, so that high notes are not dull.
        final octaves = 5.4 * (0.05 + 0.95 * opened) * sound.filter + (sound.open + 1.1 * _strength) * _env * (0.35 + 0.65 * opened) + (_pitch - 33) / 12 * 0.4;
        final w = math.tan(math.pi * math.min(0.42, 62 * math.pow(2, octaves) / _twice));
        g = w / (1 + w);
        k = math.min(4.1, bites * (1 + 0.12 * _strength));
        big = 1 / (1 + w);
        norm = 1 / (1 + k * g * g * g * g);
      }
      var sum = 0.0;
      for (var half = 0; half < 2; half++) {
        _p1 += step;
        if (_p1 >= 1) _p1 -= 1;
        final double wave;
        switch (sound) {
          case BassSound.acid:
            wave = _saw(_p1, step);
          case BassSound.hollow:
            final other = _p1 < 0.5 ? _p1 + 0.5 : _p1 - 0.5;
            wave = 0.75 * (_saw(_p1, step) - _saw(other, step));
          case BassSound.dark:
            _p2 += step * 1.0065;
            if (_p2 >= 1) _p2 -= 1;
            _p3 += step * 0.9938;
            if (_p3 >= 1) _p3 -= 1;
            wave = 0.5 * (_saw(_p1, step) + _saw(_p2, step * 1.0065) + _saw(_p3, step * 0.9938));
          case BassSound.sub:
            wave = math.sin(2 * math.pi * _p1) + 0.18 * _saw(_p1, step);
        }
        // Four steps of a filter with feedback, solved without delay (after Zavarishin). The curve keeps the whistling in check.
        final rest = big * (g * (g * (g * _s1 + _s2) + _s3) + _s4);
        var x = _tanh((wave * (1 + 0.45 * k) - k * rest) * norm);
        var v = (x - _s1) * g;
        x = v + _s1;
        _s1 = x + v;
        v = (x - _s2) * g;
        x = v + _s2;
        _s2 = x + v;
        v = (x - _s3) * g;
        x = v + _s3;
        _s3 = x + v;
        v = (x - _s4) * g;
        x = v + _s4;
        _s4 = x + v;
        sum += _tanh(x * sound.drive * (1 + 0.35 * _strength));
      }
      final v = 0.5 * sum * _amp * (1 + 0.3 * _strength);
      _dcOut = v - _dcIn + 0.9968 * _dcOut;
      _dcIn = v;
      out[i] += _dcOut * sound.level * duck;
    }
    _open = opened;
    _bite = bites;
    _events.removeRange(0, next);
    for (final e in _events) {
      e.at -= out.length;
    }
  }

  /// One note alone, to hear it while choosing.
  static Float32List note(BassSound sound, double pitch, {required double cutoff, required double resonance, bool accent = false}) {
    final out = Float64List((0.42 * soundRate).round());
    BassSynth()
      ..sound = sound
      ..cutoff = cutoff
      ..resonance = resonance
      ..play(0, pitch, accent: accent)
      ..release((0.28 * soundRate).round())
      ..render(out);
    return Float32List.fromList(out);
  }
}
