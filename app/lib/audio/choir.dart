/// The choir of the drum computer: recorded singers, held as long as a chord lasts, in a large hall.
/// Where the recordings come from says assets/licenses/choir.txt, how they were cut scripts/make_choir.py.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'bass.dart';
import 'drums.dart';
import 'samples.dart';

/// Groups of singers as in choir.kit: 0 women "ah", 1 men "ah", 2 women "oo", 3 men "oh".
enum ChoirSound {
  /// Women and men an octave apart, loud.
  full('Voll', 'Full', [0, 1], 0.5),

  /// The same, soft and dark.
  soft('Weich', 'Soft', [2, 3], 0.56),
  women('Frauen', 'Women', [0], 0.7),
  men('Männer', 'Men', [3], 0.8);

  const ChoirSound(this.de, this.en, this.groups, this.level);
  final String de, en;
  final List<int> groups;
  final double level;
}

class _Event {
  _Event(this.at, [this.pitches, this.duck = false]);
  int at;

  /// Null: the chord ends.
  final List<double>? pitches;
  final bool duck;
}

/// One recording that is being sung.
class _Singers {
  _Singers(this._take, this._step);
  final Take _take;

  /// How far it moves on for each frame of the loudspeaker.
  final double _step;
  double _at = 1, _level = 0;
  bool held = true;

  bool get done => !held && _level < 1e-4;

  static final _up = 1 - math.exp(-1 / (0.004 * soundRate)), _down = math.exp(-1 / (0.085 * soundRate));

  void render(Float64List left, Float64List right, int from, int to, double gain) {
    final l = _take.left, r = _take.right, n = l.length, round = n - ChoirSynth._loop;
    gain /= 32768;
    for (var i = from; i < to; i++) {
      final k = _at.floor(), f = _at - k;
      // Behind the last sample follows the first one of the loop.
      final next = k + 1 < n ? k + 1 : k + 1 - round, last = k + 2 < n ? k + 2 : k + 2 - round;
      _level = held ? _level + (1 - _level) * _up : _level * _down;
      final v = gain * _level;
      left[i] += v * _between(l[k - 1], l[k], l[next], l[last], f);
      right[i] += v * _between(r[k - 1], r[k], r[next], r[last], f);
      _at += _step;
      if (_at >= n) _at -= round;
    }
  }

  static double _between(int a, int b, int c, int d, double f) => b + 0.5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)));
}

class ChoirSynth {
  static const asset = 'assets/kits/choir.kit';

  /// The recorded notes, and where a recording begins to repeat.
  static const _women = [58, 62, 66, 70, 74, 78], _men = [46, 50, 54, 58, 62, 66], _loop = 15435;

  static List<List<Take>>? _takes;

  /// Until its file is there, the choir is silent.
  static bool get isReady => _takes != null;

  /// Unpacks everything, giving the player time to feed the loudspeaker in between.
  static Future<void> open(Uint8List file) async {
    final kit = SampleKit(file), takes = <List<Take>>[];
    for (var group = 0; group < 4; group++) {
      takes.add([]);
      for (var note = 0; note < _women.length; note++) {
        takes[group].add(kit.take(note, group, 0));
        await Future<void>.delayed(Duration.zero);
      }
    }
    _takes = takes;
  }

  ChoirSound sound = ChoirSound.full;

  /// From 0 to 1: how bright it is, and how much of the hall is heard.
  double cutoff = 1, hall = 0.4;
  final pump = Pump();

  final _events = <_Event>[], _singers = <_Singers>[], _hall = Hall(), _left = _Lowpass(), _right = _Lowpass();

  /// The settings, reached softly, so that nothing crackles while a finger moves them.
  double? _open, _wet;

  /// Begins a chord [at] frames after the beginning of the next piece. The one before ends.
  void play(int at, List<double> pitches) => _add(_Event(at, pitches));
  void release(int at) => _add(_Event(at));

  /// The bass drum sounds.
  void duck(int at) => _add(_Event(at, null, true));

  void _add(_Event e) {
    var i = _events.length;
    while (i > 0 && _events[i - 1].at > e.at) {
      i--;
    }
    _events.insert(i, e);
  }

  void clear() {
    _events.clear();
    _singers.clear();
    _hall.clear();
    _left.clear();
    _right.clear();
    pump.clear();
    _open = _wet = null;
  }

  void _sing(List<double> pitches) {
    final takes = _takes;
    if (takes == null) return;
    for (final group in sound.groups) {
      final men = group.isOdd, notes = men ? _men : _women;
      for (final p in pitches) {
        final pitch = men ? p - 12 : p;
        var i = 0;
        while (i + 1 < notes.length && pitch > (notes[i] + notes[i + 1]) / 2) {
          i++;
        }
        // Each recording is at half the output rate.
        _singers.add(_Singers(takes[group][i], 0.5 * math.pow(2, (pitch - notes[i]) / 12)));
      }
    }
  }

  /// Adds the next piece to both channels.
  void render(Float64List outLeft, Float64List outRight) {
    final n = outLeft.length, left = Float64List(n), right = Float64List(n), ways = Float64List(n);
    var at = 0, next = 0;
    void until(int end) {
      for (final s in _singers) {
        s.render(left, right, at, end, sound.level);
      }
      for (; at < end; at++) {
        ways[at] = pump.next();
      }
    }

    for (; next < _events.length && _events[next].at < n; next++) {
      final e = _events[next];
      until(math.max(at, e.at));
      if (e.duck) {
        pump.hit();
        continue;
      }
      for (final s in _singers) {
        s.held = false;
      }
      if (e.pitches case final pitches?) _sing(pitches);
    }
    until(n);
    _events.removeRange(0, next);
    for (final e in _events) {
      e.at -= n;
    }

    final wet = 0.9 * hall * hall;
    var open = _open ?? cutoff, wets = _wet ?? wet;
    final hold = _singers.isNotEmpty;
    if (hold || _hall.sounds) {
      for (var i = 0; i < n; i++) {
        if (i % 16 == 0) {
          open += (cutoff - open) * 0.03;
          wets += (wet - wets) * 0.03;
          final hertz = 250 * math.pow(2, 5.8 * open).toDouble();
          _left.set(hertz);
          _right.set(hertz);
        }
        final l = _left(left[i]), r = _right(right[i]);
        final (a, b) = _hall(l, r);
        outLeft[i] += (l * (1 - 0.3 * hall) + a * wets) * ways[i];
        outRight[i] += (r * (1 - 0.3 * hall) + b * wets) * ways[i];
      }
      _hall.rest(n, hold);
    }
    _open = open;
    _wet = wets;
    _singers.removeWhere((s) => s.done);
  }

  /// A chord alone, to hear it while choosing.
  static (Float32List, Float32List) chord(ChoirSound sound, List<double> pitches, {required double cutoff, required double hall}) {
    final left = Float64List((1.6 * soundRate).round()), right = Float64List(left.length);
    ChoirSynth()
      ..sound = sound
      ..cutoff = cutoff
      ..hall = hall
      ..play(0, pitches)
      ..release((0.6 * soundRate).round())
      ..render(left, right);
    Float32List faded(Float64List x) => Float32List.fromList([for (final (i, v) in x.indexed) (v * math.min(1, (x.length - i) / 12000)).clamp(-1.0, 1.0)]);
    return (faded(left), faded(right));
  }
}

/// A filter of second order that can be turned while it sounds (after Zavarishin).
class _Lowpass {
  double _g = 0, _h = 0, _a = 0, _b = 0;
  static const _damp = 1.3;

  void set(double hertz) {
    _g = math.tan(math.pi * math.min(0.45, hertz / soundRate));
    _h = 1 / (1 + _g * (_g + _damp));
  }

  void clear() => _a = _b = 0;

  double call(double x) {
    final band = _h * (_g * (x - _b) + _a), low = _b + _g * band;
    _a = 2 * band - _a;
    _b = 2 * low - _b;
    return low;
  }
}

/// A large hall: eight echoes that feed each other (after Jot), with the highs fading first.
class Hall {
  static const _delays = [1499, 1801, 2111, 2393, 2741, 3067, 3449, 3767], _seconds = 2.6;
  final _lines = [for (final d in _delays) Float64List(d)], _dull = Float64List(8), _out = Float64List(8);
  final _keep = [for (final d in _delays) math.pow(10, -3 * d / (_seconds * soundRate)).toDouble()];
  int _at = 0, _quiet = 1 << 30;

  /// Whether something may still be heard after the last sound has gone in.
  bool get sounds => _quiet < _seconds * 1.4 * soundRate;

  void rest(int frames, bool fed) {
    _quiet = fed ? 0 : _quiet + frames;
    // Nothing old may sound when it is used again.
    if (!sounds) clear();
  }

  void clear() {
    for (final line in _lines) {
      line.fillRange(0, line.length, 0);
    }
    _dull.fillRange(0, 8, 0);
    _at = 0;
    _quiet = 1 << 30;
  }

  (double, double) call(double left, double right) {
    var sum = 0.0;
    for (var i = 0; i < 8; i++) {
      final line = _lines[i];
      _dull[i] += 0.62 * (line[_at % line.length] - _dull[i]);
      sum += _out[i] = _dull[i] * _keep[i];
    }
    for (var i = 0; i < 8; i++) {
      final line = _lines[i];
      line[_at % line.length] = (i.isEven ? left : right) + _out[i] - 0.25 * sum;
    }
    _at++;
    return (0.5 * (_out[0] - _out[2] + _out[4] - _out[6]) + 0.25 * (_out[1] - _out[3]), 0.5 * (_out[1] - _out[3] + _out[5] - _out[7]) + 0.25 * (_out[0] - _out[2]));
  }
}
