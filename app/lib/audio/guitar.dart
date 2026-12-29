/// Steel-string guitar recorded at three strengths. See scripts/make_guitar.py.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'samples.dart';

class SteelGuitar {
  SteelGuitar._(this._notes);

  static const asset = 'assets/kits/steel.kit';
  static const _keys = [40, 42, 45, 48, 50, 53, 56, 59, 62, 64, 67, 70, 73, 77, 79, 82];
  final List<List<Int16List>> _notes;

  /// Unpack before the first chord, giving the player time to feed the speaker between notes.
  static Future<SteelGuitar> load(Uint8List bytes) async {
    final kit = SampleKit(bytes), notes = <List<Int16List>>[];
    for (var i = 0; i < _keys.length; i++) {
      notes.add([for (var layer = 0; layer < 3; layer++) kit.take(i, layer, 0).left]);
      await Future<void>.delayed(Duration.zero);
    }
    return SteelGuitar._(notes);
  }

  GuitarNote pluck(double pitch, double velocity) {
    var i = 0;
    while (i + 1 < _keys.length && pitch > (_keys[i] + _keys[i + 1]) / 2) {
      i++;
    }
    final layer = velocity < 0.56 ? 0 : (velocity < 0.82 ? 1 : 2);
    // Each recording is at half the output rate.
    final step = 0.5 * math.pow(2, (pitch - _keys[i]) / 12);
    return GuitarNote._(_notes[i][layer], step);
  }
}

/// One playback position per vibrating string, including bends, slides and vibrato.
class GuitarNote {
  GuitarNote._(this._samples, this._step);
  final Int16List _samples;
  final double _step;
  double _at = 1;

  bool get done => _at >= _samples.length - 2;

  double next(double ratio) {
    if (done) return 0;
    final i = _at.floor(), f = _at - i;
    _at += _step * ratio;
    final a = _samples[i - 1], b = _samples[i], c = _samples[i + 1], d = _samples[i + 2];
    final v = b + 0.5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)));
    return v * (1.55 / 32768);
  }
}
