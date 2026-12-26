/// The basic tools of signal processing: Fourier transform, changing the sample rate, mixing down.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Fourier transform of a real signal whose length is a power of two.
class Fft {
  Fft(this.size) : _cos = Float64List(size ~/ 2), _sin = Float64List(size ~/ 2), _re = Float64List(size), _im = Float64List(size), _order = Int32List(size) {
    assert(size > 1 && size & (size - 1) == 0);
    for (var i = 0; i < size ~/ 2; i++) {
      _cos[i] = math.cos(2 * math.pi * i / size);
      _sin[i] = math.sin(2 * math.pi * i / size);
    }
    final bits = size.bitLength - 1;
    for (var i = 0; i < size; i++) {
      var reversed = 0;
      for (var b = 0; b < bits; b++) {
        if (i & (1 << b) != 0) reversed |= 1 << (bits - 1 - b);
      }
      _order[i] = reversed;
    }
  }

  final int size;
  final Float64List _cos, _sin, _re, _im;
  final Int32List _order;

  /// The strengths of the frequencies 0 ... size/2 of [signal] from [start], after multiplying with [window].
  /// What lies outside of the signal counts as silence.
  void magnitudes(Float32List signal, int start, Float64List window, Float64List out) {
    for (var i = 0; i < size; i++) {
      final at = start + i;
      _re[_order[i]] = at >= 0 && at < signal.length ? signal[at] * window[i] : 0;
      _im[i] = 0;
    }
    for (var half = 1; half < size; half *= 2) {
      final step = size ~/ (2 * half);
      for (var base = 0; base < size; base += 2 * half) {
        for (var k = 0, w = 0; k < half; k++, w += step) {
          final a = base + k, b = a + half;
          final re = _re[b] * _cos[w] + _im[b] * _sin[w];
          final im = _im[b] * _cos[w] - _re[b] * _sin[w];
          _re[b] = _re[a] - re;
          _im[b] = _im[a] - im;
          _re[a] += re;
          _im[a] += im;
        }
      }
    }
    for (var i = 0; i <= size ~/ 2; i++) {
      out[i] = math.sqrt(_re[i] * _re[i] + _im[i] * _im[i]);
    }
  }
}

Float64List hannWindow(int size) => Float64List.fromList([for (var i = 0; i < size; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / size)]);

/// Sound as whole numbers of 16 bits, the channels interleaved: the form in which phones and browsers decode files.
class Pcm {
  const Pcm(this.samples, this.channels, this.rate);

  final Int16List samples;
  final int channels, rate;

  int get frames => samples.length ~/ channels;
  double get seconds => frames / rate;

  /// At most two channels at [target] samples per second. A curve through four neighbours is good enough to listen to.
  Pcm stereo(int target) {
    final used = math.min(2, channels);
    if (rate == target && used == channels) return this;
    final step = rate / target, count = (frames * target / rate).round(), out = Int16List(count * used), last = frames - 1;
    for (var i = 0, to = 0; i < count; i++) {
      final at = i * step, k = at.floor(), f = at - k;
      for (var c = 0; c < used; c++) {
        double v(int j) => samples[(j < 0 ? 0 : (j > last ? last : j)) * channels + c].toDouble();
        final a = v(k - 1), b = v(k), d = v(k + 1), e = v(k + 2);
        out[to++] = (b + 0.5 * f * (d - a + f * (2 * a - 5 * b + 4 * d - e + f * (3 * (b - d) + e - a)))).round().clamp(-32768, 32767);
      }
    }
    return Pcm(out, used, target);
  }

  /// One channel at [target] samples per second, between -1 and 1.
  Float32List mono(int target) {
    final mixed = Float32List(frames);
    for (var i = 0, at = 0; i < mixed.length; i++) {
      var sum = 0;
      for (var c = 0; c < channels; c++) {
        sum += samples[at++];
      }
      mixed[i] = sum / (32768 * channels);
    }
    return resample(mixed, rate, target);
  }
}

/// Changes the sample rate with a windowed sinc filter, which keeps out what the new rate cannot carry.
Float32List resample(Float32List input, int from, int to) {
  if (from == to) return input;
  const zeros = 16, steps = 256;
  final ratio = to / from, cutoff = math.min(1.0, ratio) * 0.95;
  final reach = zeros / cutoff;
  // Half of the symmetric filter, [steps] entries per input sample.
  final table = Float64List((reach * steps).ceil() + 2);
  for (var i = 0; i < table.length; i++) {
    final x = i / steps;
    if (x >= reach) break;
    final sinc = x == 0 ? 1.0 : math.sin(math.pi * x * cutoff) / (math.pi * x * cutoff);
    table[i] = cutoff * sinc * (0.5 + 0.5 * math.cos(math.pi * x / reach));
  }
  final out = Float32List((input.length * ratio).floor());
  for (var i = 0; i < out.length; i++) {
    final center = i / ratio;
    final first = math.max(0, (center - reach).ceil()), last = math.min(input.length - 1, (center + reach).floor());
    var sum = 0.0;
    for (var k = first; k <= last; k++) {
      sum += input[k] * table[((k - center).abs() * steps).round()];
    }
    out[i] = sum;
  }
  return out;
}
