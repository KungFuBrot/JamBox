/// What all playing has in common: it keeps the loudspeaker supplied and knows what is being heard right now.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'drums.dart';
import 'samples.dart';
import 'speaker.dart';

/// Only one plays at a time: starting one stops the other.
class Stage {
  Stage(this.speaker) {
    speaker.onLost = silence;
  }

  final Speaker speaker;
  Player? _current;

  void _enter(Player player) {
    if (_current != player) _current?.stop();
    _current = player;
    speaker
      ..start()
      ..keepAwake(true);
  }

  void _leave(Player player) {
    if (_current != player) return;
    _current = null;
    speaker
      ..stop()
      ..keepAwake(false);
  }

  /// For leaving the app.
  void silence() => _current?.stop();
}

abstract class Player extends ChangeNotifier {
  Player(this.stage);

  final Stage stage;
  Timer? _timer;

  /// So many seconds are calculated ahead. Longer than the pauses that drawing the screen can cause.
  double get ahead => 0.35;

  /// The bass filter follows the beat once per block. Use the same size for playback and export.
  static const block = 512;

  bool get playing => _timer != null;

  void play() {
    if (playing) return;
    begin();
    stage._enter(this);
    _timer = Timer.periodic(const Duration(milliseconds: 15), (_) => _fill());
    _fill();
    notifyListeners();
  }

  void stop() {
    if (!playing) return;
    _timer?.cancel();
    _timer = null;
    end();
    stage._leave(this);
    notifyListeners();
  }

  void toggle() => playing ? stop() : play();

  /// Throws away what is waiting, after a jump.
  @protected
  void restart() {
    if (!playing) return;
    begin();
    stage.speaker.start();
    _fill();
  }

  void _fill() {
    final speaker = stage.speaker;
    for (var i = 0; i < 40 && playing && speaker.written - speaker.taken < (ahead + speaker.cushion) * speaker.rate; i++) {
      final left = Float32List(block), right = Float32List(block);
      final more = render(left, right, speaker.written);
      speaker.write(left, right);
      if (!more) _over ??= speaker.written;
    }
    update(speaker.heard);
    if (_over != null && speaker.heard >= _over! - 1) {
      _over = null;
      finished();
    }
  }

  int? _over;

  /// Before the first sound, also after a jump.
  @protected
  void begin() => _over = null;

  /// After the last one.
  @protected
  void end() {}

  /// When everything has been heard.
  @protected
  void finished() => stop();

  /// Calculates the next piece, which begins [at] frames after the start. False if nothing follows.
  @protected
  bool render(Float32List left, Float32List right, int at);

  /// Brings the display up to what is [heard] now, in frames after the start.
  @protected
  void update(double heard);

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

/// Plays drum sounds at given moments.
class DrumMixer {
  final _open = <_Hit>[], _rounds = <(Kit, Drum), int>{};

  /// [at]: frames from the beginning of the next piece, which may be shorter than that.
  void hit(Kit kit, Drum drum, double velocity, double volume, int at) {
    final round = _rounds.update((kit, drum), (n) => n + 1, ifAbsent: () => 0), take = kit.take(drum, velocity, round);
    if (take == null) return;
    // A closed hi-hat ends an open one.
    if (drum == Drum.hat || drum == Drum.openHat) {
      for (final h in _open) {
        if (h.drum == Drum.openHat && h.until == null) h.until = at;
      }
    }
    _open.add(_Hit(drum, take, Kit.gain(velocity) * volume / 32768, at));
  }

  void clear() {
    _open.clear();
    _rounds.clear();
  }

  static const _fade = 1200;

  void render(Float64List left, Float64List right) {
    final n = left.length;
    for (final h in _open) {
      final l = h.take.left, r = h.take.right, until = h.until;
      for (var i = math.max(0, h.at), k = i - h.at; i < n && k < l.length; i++, k++) {
        var v = h.volume;
        if (until != null && i > until) {
          final gone = 1 - (i - until) / _fade;
          if (gone <= 0) break;
          v *= gone;
        }
        left[i] += v * l[k];
        right[i] += v * r[k];
      }
      h.at -= n;
      if (until != null) h.until = until - n;
    }
    _open.removeWhere((h) => -h.at >= h.take.length || (h.until ?? 0) < -_fade);
  }
}

class _Hit {
  _Hit(this.drum, this.take, this.volume, this.at);
  final Drum drum;
  final Take take;
  final double volume;
  int at;
  int? until;
}

/// Presses the loudest moments together, as at the end of a mixing desk: everything sounds closer and more like one piece.
class Glue {
  static const _from = 0.22, _slope = -0.6, _makeUp = 1.9;
  static final _up = math.exp(-1 / (0.009 * soundRate)), _down = math.exp(-1 / (0.16 * soundRate));
  double _level = 0;

  void clear() => _level = 0;

  void call(Float64List left, Float64List right) {
    for (var i = 0; i < left.length; i++) {
      final now = math.max(left[i].abs(), right[i].abs()), keep = now > _level ? _up : _down;
      _level = keep * _level + (1 - keep) * now;
      final gain = _level > _from ? _makeUp * math.pow(_level / _from, _slope) : _makeUp;
      left[i] *= gain;
      right[i] *= gain;
    }
  }
}

/// Remembers what belongs to which moment, until that moment is heard.
class Moments<T> {
  final _waiting = Queue<(int, T)>();

  void add(int frame, T value) => _waiting.add((frame, value));
  void clear() => _waiting.clear();

  /// The next moment that is still to come.
  int? get peek => _waiting.isEmpty ? null : _waiting.first.$1;

  /// The newest value whose moment has come, or null if none is new.
  T? reach(double heard) {
    T? value;
    while (_waiting.isNotEmpty && _waiting.first.$1 <= heard) {
      value = _waiting.removeFirst().$2;
    }
    return value;
  }
}

/// Mixes down to the loudspeaker: loud parts are pressed together a little instead of cracking.
void master(Float64List left, Float64List right, Float32List outLeft, Float32List outRight, [double gain = 1]) {
  double press(double x) {
    final a = x.abs();
    if (a <= 0.7) return x;
    final over = a - 0.7;
    return x.sign * (0.7 + 0.3 * over / (over + 0.3));
  }

  for (var i = 0; i < left.length; i++) {
    outLeft[i] = press(left[i] * gain);
    outRight[i] = press(right[i] * gain);
  }
}
