/// What an MP3 says about itself: title, artist and sometimes the words of the song (ID3v2).
library;

import 'dart:convert';
import 'dart:typed_data';

class Tags {
  const Tags({this.title, this.artist, this.lyrics});
  final String? title, artist, lyrics;

  static Tags read(Uint8List bytes) {
    if (bytes.length < 20 || bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) return const Tags();
    final version = bytes[3], old = version < 3;
    if (bytes[5] & 0x80 != 0 && version < 4 || version > 4) return const Tags();
    int size(int at, int count, {required bool seven}) {
      var value = 0;
      for (var i = 0; i < count; i++) {
        value = value << (seven ? 7 : 8) | bytes[at + i];
      }
      return value;
    }

    final end = (10 + size(6, 4, seven: true)).clamp(0, bytes.length);
    var at = 10;
    if (bytes[5] & 0x40 != 0 && version >= 3 && at + 4 <= end) at += size(at, 4, seven: version == 4) + (version == 3 ? 4 : 0);
    final found = <String, String>{};
    final head = old ? 6 : 10;
    while (at + head < end) {
      final name = latin1.decode(bytes.sublist(at, at + (old ? 3 : 4)));
      if (!RegExp(r'^[A-Z0-9]{3,4}$').hasMatch(name)) break;
      final length = old ? size(at + 3, 3, seven: false) : size(at + 4, 4, seven: version == 4);
      final from = at + head, to = from + length;
      if (length <= 0 || to > end) break;
      final frame = Uint8List.sublistView(bytes, from, to);
      switch (name) {
        case 'TIT2' || 'TT2':
          found['title'] = _text(frame[0], frame.sublist(1)).$1;
        case 'TPE1' || 'TP1':
          found['artist'] = _text(frame[0], frame.sublist(1)).$1;
        case 'USLT' || 'ULT' when frame.length > 5:
          // Language, a description, then the words.
          final rest = frame.sublist(4), used = _text(frame[0], rest).$2;
          found['lyrics'] = _text(frame[0], rest.sublist(used), whole: true).$1;
      }
      at = to;
    }
    String? get(String key) => found[key]?.trim().isEmpty ?? true ? null : found[key]!.trim();
    return Tags(title: get('title'), artist: get('artist'), lyrics: get('lyrics'));
  }

  /// A text up to its end mark, and how many bytes it takes with it.
  static (String, int) _text(int coding, Uint8List data, {bool whole = false}) {
    if (coding == 1 || coding == 2) {
      var end = data.length & ~1, used = end;
      for (var i = 0; !whole && i + 1 < data.length; i += 2) {
        if (data[i] == 0 && data[i + 1] == 0) {
          end = i;
          used = i + 2;
          break;
        }
      }
      var little = coding == 1, from = 0;
      if (end >= 2 && data[0] == 0xff && data[1] == 0xfe) {
        from = 2;
      } else if (end >= 2 && data[0] == 0xfe && data[1] == 0xff) {
        little = false;
        from = 2;
      }
      return (String.fromCharCodes([for (var i = from; i + 1 < end; i += 2) little ? data[i] | data[i + 1] << 8 : data[i] << 8 | data[i + 1]]).replaceAll('\u0000', ''), used);
    }
    final stop = whole ? -1 : data.indexOf(0), end = stop < 0 ? data.length : stop;
    final part = data.sublist(0, end);
    return ((coding == 3 ? utf8.decode(part, allowMalformed: true) : latin1.decode(part)).replaceAll('\u0000', ''), stop < 0 ? end : end + 1);
  }
}
