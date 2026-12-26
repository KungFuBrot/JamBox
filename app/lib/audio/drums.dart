/// The sounds of the drum computer. All of them are calculated, there are no recordings.
library;

import 'dart:math' as math;
import 'dart:typed_data';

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
  studio('Studio'),
  tr808('808'),
  tr909('909'),
  lofi('Lo-Fi');

  const Kit(this.name);
  final String name;

  static final _made = <(Kit, Drum), Float32List>{};

  /// One channel, [soundRate].
  Float32List sound(Drum drum) => _made.putIfAbsent((this, drum), () => _make(this, drum));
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

Float32List _make(Kit kit, Drum drum) {
  final random = math.Random(drum.index * 7 + kit.index);
  double noise() => random.nextDouble() * 2 - 1;

  Float32List build(double seconds, double Function(double t) wave) {
    final out = Float32List((seconds * soundRate).round());
    for (var i = 0; i < out.length; i++) {
      final left = out.length - i;
      out[i] = wave(i / soundRate) * (left < 200 ? left / 200 : 1);
    }
    return out;
  }

  double fade(double t, double time) => math.exp(-t / time);

  /// A tone whose pitch falls from [from] to [to].
  double Function(double) drop(double from, double to, double time) {
    var phase = 0.0;
    return (t) {
      phase += 2 * math.pi * (to + (from - to) * fade(t, time)) / soundRate;
      return math.sin(phase);
    };
  }

  /// Six square waves that do not fit together, as in the old drum computers: metal.
  double Function(double) metal(double scale) {
    const tones = [205.3, 304.4, 369.6, 522.7, 540.0, 800.0];
    return (t) {
      var sum = 0.0;
      for (final f in tones) {
        sum += (t * f * scale) % 1 < 0.5 ? 1 : -1;
      }
      return sum / 6;
    };
  }

  Float32List made;
  switch (drum) {
    case Drum.kick:
      final (from, to, time, length, click) = switch (kit) {
        Kit.studio => (170.0, 58.0, 0.018, 0.13, 0.5),
        Kit.tr808 => (130.0, 47.0, 0.022, 0.42, 0.12),
        Kit.tr909 => (260.0, 52.0, 0.028, 0.21, 0.4),
        Kit.lofi => (150.0, 62.0, 0.020, 0.12, 0.3),
      };
      final body = drop(from, to, time), beater = Biquad.low(kit == Kit.studio ? 3200 : 5000);
      made = build(length * 5, (t) => _soft(1.6 * body(t) * fade(t, length)) + click * beater(noise()) * fade(t, 0.004));
    case Drum.snare:
      final (low, high, body, tail, wires) = switch (kit) {
        Kit.studio => (186.0, 332.0, 0.07, 0.11, 0.9),
        Kit.tr808 => (176.0, 331.0, 0.09, 0.09, 0.55),
        Kit.tr909 => (190.0, 340.0, 0.06, 0.13, 1.0),
        Kit.lofi => (172.0, 300.0, 0.07, 0.09, 0.8),
      };
      final a = drop(low * 1.5, low, 0.01), b = drop(high * 1.3, high, 0.01), rattle = Biquad.high(1500), bright = Biquad.low(kit == Kit.lofi ? 5000 : 9500);
      made = build(tail * 6, (t) => (0.7 * a(t) + 0.35 * b(t)) * fade(t, body) + wires * bright(rattle(noise())) * fade(t, tail));
    case Drum.clap:
      final band = Biquad.band(kit == Kit.tr808 ? 1000 : 1300, 1.4), high = Biquad.high(500);
      made = build(0.45, (t) {
        // Several hands, not quite at the same time.
        final early = t < 0.03 ? fade(t % 0.0105, 0.0035) : 0.0;
        return 2.6 * high(band(noise())) * (early + (t >= 0.021 ? 0.8 * fade(t - 0.021, 0.075) : 0));
      });
    case Drum.rim:
      final knock = Biquad.band(1750, 4);
      made = build(0.12, (t) => 0.8 * math.sin(2 * math.pi * 480 * t) * fade(t, 0.008) + 0.9 * math.sin(2 * math.pi * 1720 * t) * fade(t, 0.012) + 1.5 * knock(noise()) * fade(t, 0.006));
    case Drum.hat || Drum.openHat:
      final open = drum == Drum.openHat, m = metal(kit == Kit.tr808 ? 1.0 : 1.35), high = Biquad.high(kit == Kit.lofi ? 5200 : 7000), high2 = Biquad.high(6000), top = Biquad.low(kit == Kit.lofi ? 9000 : 15000);
      final amount = kit == Kit.studio || kit == Kit.lofi ? 0.75 : 0.35, time = open ? (kit == Kit.tr808 ? 0.22 : 0.17) : (kit == Kit.studio ? 0.028 : 0.022);
      made = build(open ? 0.9 : 0.2, (t) => top(high2(high((1 - amount) * 2 * m(t) + amount * noise()))) * fade(t, time));
    case Drum.lowTom || Drum.highTom:
      final f = (drum == Drum.lowTom ? 92.0 : 158.0) * (kit == Kit.tr808 ? 0.95 : 1), time = kit == Kit.tr808 ? 0.22 : 0.16;
      final body = drop(f * 1.55, f, 0.03), skin = Biquad.low(2200);
      made = build(time * 5, (t) => _soft(1.3 * body(t)) * fade(t, time) + 0.35 * skin(noise()) * fade(t, 0.02));
    case Drum.ride:
      final m = metal(2.1), high = Biquad.high(5200), bell = Biquad.band(3300, 3);
      made = build(1.6, (t) => high(0.8 * m(t) + 0.25 * noise()) * (0.7 * fade(t, 0.32) + 0.6 * fade(t, 0.02)) + 0.35 * bell(m(t)) * fade(t, 0.14));
    case Drum.crash:
      final m = metal(1.7), high = Biquad.high(3200);
      made = build(2.2, (t) => high(0.5 * m(t) + 0.8 * noise()) * (0.85 * fade(t, 0.48) + 0.4 * fade(t, 0.05)));
    case Drum.cowbell:
      final band = Biquad.band(850, 1.2);
      made = build(0.5, (t) => band(((t * 540) % 1 < 0.5 ? 1 : -1) + ((t * 800) % 1 < 0.5 ? 1 : -1)) * (0.7 * fade(t, 0.012) + 0.6 * fade(t, 0.09)));
    case Drum.shaker:
      final band = Biquad.band(6800, 1.1);
      made = build(0.16, (t) => band(noise()) * math.min(1, t / 0.018) * fade(math.max(0, t - 0.018), 0.026));
  }
  if (kit == Kit.lofi) {
    // As from an old sampler: coarse steps and fewer of them.
    final low = Biquad.low(7000);
    var held = 0.0;
    for (var i = 0; i < made.length; i++) {
      if (i % 3 == 0) held = (made[i] * 40).roundToDouble() / 40;
      made[i] = low(held);
    }
  }
  final top = made.fold(1e-6, (a, v) => math.max(a, v.abs())), level = _levels[drum]!;
  for (var i = 0; i < made.length; i++) {
    made[i] *= level / top;
  }
  return made;
}

const _levels = {
  Drum.kick: 0.95, Drum.snare: 0.72, Drum.clap: 0.6, Drum.rim: 0.5, Drum.hat: 0.34, Drum.openHat: 0.36, //
  Drum.lowTom: 0.72, Drum.highTom: 0.66, Drum.ride: 0.34, Drum.crash: 0.46, Drum.cowbell: 0.4, Drum.shaker: 0.3,
};

/// Loud, but never beyond 1.
double _soft(double x) => x / (1 + x.abs()) * 1.6;
