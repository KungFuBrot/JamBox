/// Plays a recording slower or faster without changing its pitch.
///
/// Short pieces overlap; each is taken from where it fits best to the end of the piece before (WSOLA, after
/// Verhelst and Roucos, 1993).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../analysis/signal.dart';

class Stretcher {
  Stretcher(this.sound) : _hop = (sound.rate * 0.036).round(), _reach = (sound.rate * 0.011).round() {
    _fade = Float64List.fromList([for (var i = 0; i < _hop; i++) 0.5 - 0.5 * math.cos(math.pi * (i + 0.5) / _hop)]);
    _left = Float64List(_hop);
    _right = Float64List(_hop);
  }

  final Pcm sound;
  final int _hop, _reach;
  late final Float64List _fade, _left, _right;

  /// Where the next piece should come from, in samples of the recording.
  double _wanted = 0;

  /// Where the last piece came from.
  int _last = 0, _used = 0;
  bool _fresh = true;

  /// Continues at [seconds].
  void seek(double seconds) {
    _wanted = seconds * sound.rate;
    _fresh = true;
    _used = _hop;
  }

  int _sample(int frame, int channel) => frame < 0 || frame >= sound.frames ? 0 : sound.samples[frame * sound.channels + math.min(channel, sound.channels - 1)];

  /// Adds the next samples to both channels, [gain] times as loud, or on the way from there to [gainAfter].
  void render(Float64List left, Float64List right, int from, int to, double speed, double gain, [double? gainAfter]) {
    final change = ((gainAfter ?? gain) - gain) / (to - from);
    for (var i = from; i < to; i++) {
      if (_used >= _hop) _next(speed);
      final now = gain + change * (i - from);
      left[i] += _left[_used] * now;
      right[i] += _right[_used] * now;
      _used++;
    }
  }

  void _next(double speed) {
    if (_used == 0 && !_fresh) return;
    final goal = _wanted.round();
    var start = goal;
    if (_fresh) {
      for (var i = 0; i < _hop; i++) {
        // Fade in, or there would be a click.
        _left[i] = _sample(start + i, 0) * _fade[i] / 32768;
        _right[i] = _sample(start + i, 1) * _fade[i] / 32768;
      }
      _fresh = false;
    } else {
      final before = _last + _hop;
      start = (goal - before).abs() <= 1 ? before : _best(goal, before);
      for (var i = 0; i < _hop; i++) {
        final a = 1 - _fade[i], b = _fade[i];
        _left[i] = (_sample(before + i, 0) * a + _sample(start + i, 0) * b) / 32768;
        _right[i] = (_sample(before + i, 1) * a + _sample(start + i, 1) * b) / 32768;
      }
    }
    _last = start;
    _wanted += _hop * speed;
    _used = 0;
  }

  /// The place near [goal] that looks most like what would have followed at [before].
  int _best(int goal, int before) {
    double alike(int start, int step) {
      var dot = 0.0, power = 1.0;
      for (var i = 0; i < _hop; i += step) {
        final a = _sample(before + i, 0), b = _sample(start + i, 0);
        dot += a * b;
        power += b * b;
      }
      return dot / math.sqrt(power);
    }

    var best = goal, top = double.negativeInfinity;
    for (var d = -_reach; d <= _reach; d += 6) {
      final v = alike(goal + d, 8);
      if (v > top) {
        top = v;
        best = goal + d;
      }
    }
    final rough = best;
    top = double.negativeInfinity;
    for (var d = -5; d <= 5; d++) {
      final v = alike(rough + d, 4);
      if (v > top) {
        top = v;
        best = rough + d;
      }
    }
    return best;
  }
}
