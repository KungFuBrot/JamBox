/// What all playing has in common: it keeps the loudspeaker supplied and knows what is being heard right now.
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'drums.dart';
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

  /// So much is calculated ahead. Longer than the pauses that drawing the screen can cause.
  double get ahead => 0.18;

  static const _block = 512;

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
    for (var i = 0; i < 40 && playing && speaker.written - speaker.heard < ahead * speaker.rate; i++) {
      final left = Float32List(_block), right = Float32List(_block);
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
  final _open = <_Hit>[];

  /// [at]: frames from the beginning of the next piece.
  void hit(Kit kit, Drum drum, double volume, int at) {
    // A closed hi-hat ends an open one.
    if (drum == Drum.hat) {
      for (final h in _open) {
        if (h.drum == Drum.openHat && h.until == null) h.until = at;
      }
    }
    _open.add(_Hit(drum, kit.sound(drum), volume, at));
  }

  void clear() => _open.clear();

  void render(Float64List left, Float64List right) {
    final n = left.length;
    for (final h in _open) {
      final pan = _pans[h.drum] ?? 0.0, l = h.volume * (1 - pan.clamp(0, 1)), r = h.volume * (1 + pan.clamp(-1, 0));
      for (var i = h.at < 0 ? 0 : h.at; i < n; i++) {
        final k = i - h.at;
        if (k >= h.sound.length) break;
        var v = h.sound[k];
        final until = h.until;
        if (until != null && i > until) {
          final gone = 1 - (i - until) / 500;
          if (gone <= 0) break;
          v *= gone;
        }
        left[i] += v * l;
        right[i] += v * r;
      }
      h.at -= n;
      if (h.until != null) h.until = h.until! - n;
    }
    _open.removeWhere((h) => -h.at >= h.sound.length || (h.until ?? 0) < -500);
  }

  static const _pans = {Drum.hat: 0.25, Drum.openHat: 0.25, Drum.ride: -0.3, Drum.crash: 0.3, Drum.lowTom: 0.3, Drum.highTom: -0.25, Drum.shaker: -0.35, Drum.cowbell: 0.2};
}

class _Hit {
  _Hit(this.drum, this.sound, this.volume, this.at);
  final Drum drum;
  final Float32List sound;
  final double volume;
  int at;
  int? until;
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
