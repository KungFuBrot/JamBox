import 'dart:math' as math;

import 'package:jambox/audio/drums.dart';

/// The frequency of a steady sound, from the distance after which it repeats.
double pitchOf(List<double> x, int from, {double low = 60, double high = 1500}) {
  double alike(int lag) {
    var dot = 0.0, a = 1e-12, b = 1e-12;
    for (var i = from; i < from + 4096; i++) {
      dot += x[i] * x[i + lag];
      a += x[i] * x[i];
      b += x[i + lag] * x[i + lag];
    }
    return dot / math.sqrt(a * b);
  }

  final values = {for (var lag = (soundRate / high).floor(); lag <= soundRate / low; lag++) lag: alike(lag)};
  final top = values.values.reduce(math.max);
  final lag = values.keys.firstWhere((l) => values[l]! > top * 0.97 && values[l]! >= (values[l + 1] ?? -1));
  final a = values[lag - 1] ?? 0, b = values[lag]!, c = values[lag + 1] ?? 0;
  return soundRate / (lag + 0.5 * (a - c) / (a - 2 * b + c));
}
