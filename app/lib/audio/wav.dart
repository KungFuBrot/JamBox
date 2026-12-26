/// Reads and writes WAV files.
library;

import 'dart:typed_data';

import '../analysis/signal.dart';

/// Sound of a WAV file with 8 to 32 bits; null if it is none or compressed.
Pcm? readWav(Uint8List bytes) {
  if (bytes.length < 44) return null;
  final data = ByteData.sublistView(bytes);
  String name(int at) => String.fromCharCodes(bytes, at, at + 4);
  if (name(0) != 'RIFF' || name(8) != 'WAVE') return null;
  var format = 0, channels = 0, rate = 0, bits = 0;
  for (var at = 12; at + 8 <= bytes.length;) {
    final size = data.getUint32(at + 4, Endian.little), start = at + 8;
    if (name(at) == 'fmt ' && size >= 16 && start + size <= bytes.length) {
      format = data.getUint16(start, Endian.little);
      channels = data.getUint16(start + 2, Endian.little);
      rate = data.getUint32(start + 4, Endian.little);
      bits = data.getUint16(start + 14, Endian.little);
      if (format == 0xFFFE && size >= 26) format = data.getUint16(start + 24, Endian.little);
    } else if (name(at) == 'data') {
      if (channels < 1 || channels > 8 || rate < 4000 || rate > 400000) return null;
      final width = bits ~/ 8, end = start + size > bytes.length || size == 0 ? bytes.length : start + size;
      if (!(format == 1 && const [8, 16, 24, 32].contains(bits)) && !(format == 3 && bits == 32)) return null;
      final count = (end - start) ~/ (width * channels) * channels, out = Int16List(count);
      for (var i = 0, p = start; i < count; i++, p += width) {
        out[i] = switch (bits) {
          8 => (bytes[p] - 128) << 8,
          16 => data.getInt16(p, Endian.little),
          24 => data.getInt16(p + 1, Endian.little),
          _ => format == 3 ? _finite(data.getFloat32(p, Endian.little)) : data.getInt16(p + 2, Endian.little),
        };
      }
      return Pcm(out, channels, rate);
    }
    at = start + size + (size & 1);
  }
  return null;
}

int _finite(double v) => v.isFinite ? (v * 32767).round().clamp(-32768, 32767) : 0;

Uint8List writeWav(Pcm sound) {
  final size = sound.samples.length * 2, out = ByteData(44 + size);
  void name(int at, String text) {
    for (var i = 0; i < 4; i++) {
      out.setUint8(at + i, text.codeUnitAt(i));
    }
  }

  name(0, 'RIFF');
  out.setUint32(4, 36 + size, Endian.little);
  name(8, 'WAVE');
  name(12, 'fmt ');
  out.setUint32(16, 16, Endian.little);
  out.setUint16(20, 1, Endian.little);
  out.setUint16(22, sound.channels, Endian.little);
  out.setUint32(24, sound.rate, Endian.little);
  out.setUint32(28, sound.rate * sound.channels * 2, Endian.little);
  out.setUint16(32, sound.channels * 2, Endian.little);
  out.setUint16(34, 16, Endian.little);
  name(36, 'data');
  out.setUint32(40, size, Endian.little);
  for (var i = 0; i < sound.samples.length; i++) {
    out.setInt16(44 + i * 2, sound.samples[i], Endian.little);
  }
  return out.buffer.asUint8List();
}
