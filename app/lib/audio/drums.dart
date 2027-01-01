/// The drums and the kits. The sounds are recordings, where they come from says assets/licenses/drums.txt.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'samples.dart';

const soundRate = 44100;

enum Drum {
  kick('Bassdrum', 'Kick'),
  snare('Snare', 'Snare'),
  clap('Clap', 'Clap'),
  rim('Rimshot', 'Rim shot'),
  hat('Hi-Hat zu', 'Closed hat'),
  openHat('Hi-Hat offen', 'Open hat'),
  lowTom('Tom tief', 'Low tom'),
  highTom('Tom hoch', 'High tom'),
  ride('Ride', 'Ride'),
  crash('Crash', 'Crash'),
  cowbell('Cowbell', 'Cowbell'),
  shaker('Shaker', 'Shaker');

  const Drum(this.de, this.en);
  final String de, en;

  /// The drum for an instrument number of General MIDI.
  static Drum ofMidi(int number) => switch (number) {
    35 || 36 => kick,
    38 || 40 || 91 => snare,
    39 => clap,
    31 || 37 || 75 || 76 || 77 => rim,
    42 || 44 => hat,
    46 || 92 => openHat,
    41 || 43 || 45 || 61 || 64 || 66 || 68 => lowTom,
    47 || 48 || 50 || 60 || 62 || 63 || 65 || 67 => highTom,
    51 || 53 || 59 => ride,
    49 || 52 || 55 || 57 => crash,
    56 || 80 || 81 => cowbell,
    54 || 69 || 70 || 82 => shaker,
    _ => rim,
  };
}

enum Kit {
  studio('Studio', 'studio', hands: true),
  rock('Rock', 'rock', hands: true),
  tr808('808', 'tr808'),
  tr909('909', 'tr909'),
  lofi('Lo-Fi', 'lofi', hands: true),
  techno('Techno', 'techno'),
  industrial('Industrial', 'industrial');

  const Kit(this.name, this.file, {this.hands = false});
  final String name, file;

  /// Played by a person and therefore never quite even, other than a machine.
  final bool hands;

  String get asset => 'assets/kits/$file.kit';

  static final _kits = <Kit, SampleKit>{};

  /// Until its file is there, a kit is silent.
  bool get isReady => _kits.containsKey(this);
  void open(Uint8List file) => _kits[this] = SampleKit(file);

  /// The recording for a hit between 0 and 1. A soft hit is not only quieter, it is a recording of a soft hit.
  Take? take(Drum drum, double velocity, [int round = 0]) {
    final kit = _kits[this];
    if (kit == null) return null;
    final layers = kit.layersOf(drum.index);
    return kit.take(drum.index, (velocity * layers).ceil().clamp(1, layers) - 1, round);
  }

  /// Unpacks all recordings of a drum, which would take too long while playing.
  void prepare(Drum drum) => _kits[this]?.ready(drum.index);

  /// All recordings of a drum are equally loud, this gives them their strength.
  static double gain(double velocity) => math.pow(velocity.clamp(0, 1), 1.5).toDouble();
}

/// A filter of second order after the "Audio EQ Cookbook" by Robert Bristow-Johnson.
class Biquad {
  Biquad.low(double f, [double q = 0.707]) {
    final (c, a) = _angle(f, q);
    _set((1 - c) / 2, 1 - c, (1 - c) / 2, c, a);
  }

  Biquad.high(double f, [double q = 0.707]) {
    final (c, a) = _angle(f, q);
    _set((1 + c) / 2, -1 - c, (1 + c) / 2, c, a);
  }

  Biquad.band(double f, [double q = 1]) {
    final (c, a) = _angle(f, q);
    _set(a, 0, -a, c, a);
  }

  /// Raises or lowers what is around [f] by [db].
  Biquad.peak(double f, double q, double db) {
    final (c, a) = _angle(f, q);
    final g = math.pow(10, db / 40).toDouble();
    final a0 = 1 + a / g;
    _b0 = (1 + a * g) / a0;
    _b1 = -2 * c / a0;
    _b2 = (1 - a * g) / a0;
    _a1 = -2 * c / a0;
    _a2 = (1 - a / g) / a0;
  }

  static (double, double) _angle(double f, double q) {
    final w = 2 * math.pi * f / soundRate;
    return (math.cos(w), math.sin(w) / (2 * q));
  }

  void _set(double b0, double b1, double b2, double c, double a) {
    _b0 = b0 / (1 + a);
    _b1 = b1 / (1 + a);
    _b2 = b2 / (1 + a);
    _a1 = -2 * c / (1 + a);
    _a2 = (1 - a) / (1 + a);
  }

  double _b0 = 0, _b1 = 0, _b2 = 0, _a1 = 0, _a2 = 0;
  double _z1 = 0, _z2 = 0;

  double call(double x) {
    final y = _b0 * x + _z1;
    _z1 = _b1 * x - _a1 * y + _z2;
    _z2 = _b2 * x - _a2 * y;
    return y;
  }
}
