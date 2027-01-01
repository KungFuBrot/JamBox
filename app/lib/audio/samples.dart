/// Reads the drum kits and guitar in assets/kits, written by scripts/make_kits.py and scripts/make_guitar.py.
///
/// A kit holds for each drum some layers from soft to hard, and for each layer some takes of the
/// same hit, so that no two hits in a row are the same. The sound is packed in blocks of 256 samples: each
/// sample is guessed from the two before it, and only the difference is stored, with Rice coding.
///
/// In the browser, shifting a negative number gives a different result than on the phone. So nothing negative is shifted here.
library;

import 'dart:typed_data';

/// One recorded hit in 16 bits. For one channel, [left] and [right] are the same list.
class Take {
  const Take(this.left, this.right);
  final Int16List left, right;

  int get length => left.length;
}

class _Packed {
  _Packed(this.frames, this.parts);
  final int frames;
  final List<Uint8List> parts;
  Take? take;
}

class SampleKit {
  /// Throws a [FormatException] if [file] is no kit.
  SampleKit(Uint8List file) {
    final data = ByteData.sublistView(file);
    if (file.length < 5 || String.fromCharCodes(file, 0, 4) != 'JBK1') throw const FormatException('no drum kit');
    var at = 5;
    final sizes = <(int, List<int>)>[], shape = <List<int>>[];
    for (var d = 0; d < file[4]; d++) {
      final layers = file[at++];
      shape.add([]);
      for (var l = 0; l < layers; l++) {
        final takes = file[at++];
        shape.last.add(takes);
        for (var t = 0; t < takes; t++) {
          final frames = data.getUint32(at, Endian.little), parts = file[at + 4];
          sizes.add((frames, [for (var p = 0; p < parts; p++) data.getUint32(at + 5 + 4 * p, Endian.little)]));
          at += 5 + 4 * parts;
        }
      }
    }
    var next = 0;
    _drums = [
      for (final layers in shape)
        [
          for (final takes in layers)
            [
              for (var t = 0; t < takes; t++, next++)
                _Packed(sizes[next].$1, [for (final size in sizes[next].$2) Uint8List.sublistView(file, at, at += size)]),
            ],
        ],
    ];
  }

  late final List<List<List<_Packed>>> _drums;

  int layersOf(int drum) => _drums[drum].length;
  int takesOf(int drum, int layer) => _drums[drum][layer].length;

  /// Unpacked when it is needed for the first time.
  Take take(int drum, int layer, int round) {
    final takes = _drums[drum][layer], packed = takes[round % takes.length];
    return packed.take ??= _unpack(packed);
  }

  /// Everything of one drum, so that nothing has to be unpacked while playing.
  void ready(int drum) {
    for (var l = 0; l < layersOf(drum); l++) {
      for (var t = 0; t < takesOf(drum, l); t++) {
        take(drum, l, t);
      }
    }
  }

  static Take _unpack(_Packed packed) {
    final a = _channel(packed.parts[0], packed.frames);
    if (packed.parts.length == 1) return Take(a, a);
    // The middle and the difference between the sides.
    final side = _channel(packed.parts[1], packed.frames), right = Int16List(a.length);
    for (var i = 0; i < a.length; i++) {
      right[i] = (a[i] - (side[i] / 2).floor()).clamp(-32768, 32767);
      a[i] = (right[i] + side[i]).clamp(-32768, 32767);
    }
    return Take(a, right);
  }

  /// Written out without helper functions: this runs millions of times, and the user waits for it.
  static Int16List _channel(Uint8List bytes, int frames) {
    final out = Int16List(frames), size = bytes.length;
    // [word] holds the next [left] bits, never more than 24.
    var at = 0, left = 0, word = 0, a = 0, b = 0;
    for (var start = 0; start < frames; start += 256) {
      while (left <= 16) {
        word = (word & 0xffff) << 8 | (at < size ? bytes[at] : 0);
        at++;
        left += 8;
      }
      left -= 10;
      final head = word >> left, order = head >> 8 & 3, step = 1 << (head >> 4 & 15), k = head & 15, mask = (1 << k) - 1;
      final end = start + 256 < frames ? start + 256 : frames;
      for (var i = start; i < end; i++) {
        var high = 0;
        for (;;) {
          if (left == 0) {
            word = at < size ? bytes[at] : 0;
            at++;
            left = 8;
          }
          left--;
          if (word >> left & 1 == 0) break;
          high++;
        }
        while (left < k) {
          word = (word & 0xffff) << 8 | (at < size ? bytes[at] : 0);
          at++;
          left += 8;
        }
        left -= k;
        final folded = high << k | word >> left & mask, rest = folded & 1 == 0 ? folded >> 1 : -(folded >> 1) - 1;
        final value = (order == 0 ? 0 : (order == 1 ? a : 2 * a - b)) + rest * step;
        b = a;
        a = value;
        out[i] = value < -32768 ? -32768 : (value > 32767 ? 32767 : value);
      }
    }
    return out;
  }
}
