/// Guitar Pro 3, 4 and 5 (.gp3, .gp4, .gp5): a chain of numbers without any marks in between,
/// so everything has to be read, needed or not.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../music/chords.dart';
import '../music/score.dart';
import '../music/shapes.dart';
import 'sheet.dart';

Sheet readGuitarPro(Uint8List bytes) => _Reader(bytes).sheet();

class _Reader {
  _Reader(Uint8List bytes) : _data = ByteData.sublistView(bytes), _bytes = bytes;

  final ByteData _data;
  final Uint8List _bytes;
  int _at = 0;

  /// 300, 400 ... 510
  late final int _version;
  final _sheet = Sheet();
  late List<int> _programs;
  final _hammer = <(SheetTrack, int), bool>{};

  Never _bad(String reason) => throw BadFile('$reason at byte $_at');

  void _need(int count) {
    if (count < 0 || _at + count > _bytes.length) _bad('unexpected end');
  }

  int _u8() {
    _need(1);
    return _bytes[_at++];
  }

  int _i8() => _u8().toSigned(8);
  bool _bool() => _u8() != 0;
  int _i16() {
    _need(2);
    return _data.getInt16((_at += 2) - 2, Endian.little);
  }

  int _i32() {
    _need(4);
    return _data.getInt32((_at += 4) - 4, Endian.little);
  }

  double _f64() {
    _need(8);
    return _data.getFloat64((_at += 8) - 8, Endian.little);
  }

  void _skip(int count) {
    _need(count);
    _at += count;
  }

  String _text(int length) {
    _need(length);
    return String.fromCharCodes(_bytes, _at, _at += length);
  }

  /// A text in a field of fixed size.
  String _field(int size) {
    final length = _u8(), text = _text(size);
    return text.substring(0, math.min(length, size));
  }

  /// A text with the size of its field in front.
  String _string() {
    final size = _i32() - 1;
    if (size < 0) {
      _u8();
      return '';
    }
    return _field(size);
  }

  bool get _gp5 => _version >= 500;
  bool get _gp4 => _version >= 400;

  /// 5.1 and later have some values more than 5.0.
  bool get _late => _version > 500;

  Sheet sheet() {
    final head = _field(30), match = RegExp(r'v(\d)\.(\d\d)').firstMatch(head);
    if (match == null || !head.contains('GUITAR PRO')) _bad('not a Guitar Pro file');
    _version = int.parse(match[1]!) * 100 + int.parse(match[2]!);
    if (_version < 300 || _version > 511) _bad('version $_version');
    if (head.startsWith('CLIPBOARD')) _skip(_gp5 ? 28 : 16);
    _sheet.title = _string();
    _string(); // subtitle
    _sheet.artist = _string();
    for (var i = 0; i < (_gp5 ? 6 : 5); i++) {
      _string(); // album, words, music, copyright, tab, instructions
    }
    for (var n = _i32(); n > 0; n--) {
      _string(); // remarks
    }
    if (!_gp5) _bool(); // triplet feel
    if (_gp4) {
      _i32();
      for (var i = 0; i < 5; i++) {
        _i32();
        _text(_i32()); // lyrics
      }
    }
    if (_gp5) {
      if (_late) _skip(8 + 11);
      _skip(7 * 4 + 2);
      for (var i = 0; i < 10; i++) {
        _string(); // headers and footers
      }
      _string(); // name of the tempo
    }
    _sheet.tempo = _i32().toDouble();
    if (_late) _bool();
    if (_gp5) {
      _skip(1 + 4);
    } else {
      _skip(_gp4 ? 5 : 4);
    }
    _programs = [
      for (var i = 0; i < 64; i++) ...[_i32(), if (_nothing(8)) 0],
    ];
    if (_gp5) _skip(19 * 2 + 4); // directions and reverb
    final bars = _i32(), tracks = _i32();
    if (bars < 1 || bars > 5000 || tracks < 1 || tracks > 256) _bad('$bars bars, $tracks tracks');
    for (var i = 0; i < bars; i++) {
      _bar(i);
    }
    for (var i = 0; i < tracks; i++) {
      _track(i);
    }
    if (_gp5) _skip(_late ? 1 : 2);
    for (var bar = 0; bar < bars; bar++) {
      for (final track in _sheet.tracks) {
        track.notes.add([]);
        track.chords.add([]);
        for (var voice = 0; voice < (_gp5 ? 2 : 1); voice++) {
          _voice(track, bar);
        }
        if (_gp5 && _at < _bytes.length) _u8(); // line break
      }
    }
    return _sheet;
  }

  bool _nothing(int count) {
    _skip(count);
    return false;
  }

  void _bar(int index) {
    if (_gp5 && index > 0) _skip(1);
    final flags = _u8(), before = index == 0 ? null : _sheet.bars.last;
    final beats = flags & 1 != 0 ? _i8() : before?.beats ?? 4, unit = flags & 2 != 0 ? _i8() : before?.unit ?? 4;
    if (beats < 1 || unit < 1) _bad('time signature $beats/$unit');
    final bar = SheetBar(beats, unit)..open = flags & 4 != 0;
    // From version 5 on, how often it is played; before, how often it is repeated.
    if (flags & 8 != 0) bar.plays = _i8() + (_gp5 ? 0 : 1);
    void ending() {
      final value = _u8();
      if (_gp5) {
        bar.rounds = value;
        return;
      }
      var known = 0;
      for (final b in _sheet.bars.reversed) {
        known |= b.rounds;
        if (b.open) break;
      }
      bar.rounds = ((1 << value.clamp(0, 8)) - 1) & ~known;
    }

    if (!_gp5 && flags & 16 != 0) ending();
    if (flags & 32 != 0) {
      bar.section = _string();
      _skip(4);
    }
    if (flags & 64 != 0) _skip(2);
    if (_gp5) {
      if (flags & 16 != 0) ending();
      if (flags & 3 != 0) _skip(4);
      if (flags & 16 == 0) _skip(1);
      _skip(1);
    }
    _sheet.bars.add(bar);
  }

  void _track(int index) {
    if (_gp5 && (index == 0 || !_late)) _skip(1);
    final flags = _u8(), name = _field(40), count = _i32();
    final strings = [for (var i = 0; i < 7; i++) _i32()];
    if (count < 1 || count > 7) _bad('$count strings');
    _i32(); // port
    final channel = _i32() - 1;
    _i32();
    _i32(); // number of frets
    final capo = _i32();
    _skip(4);
    if (_gp5) {
      _skip(2 + 3 + 12 + 12);
      _skip(12); // sound
      if (_late) {
        _skip(4 + 4);
        _string();
        _string();
      } else {
        _skip(3);
      }
    }
    final program = channel >= 0 && channel < _programs.length ? _programs[channel] : 25;
    _sheet.tracks.add(SheetTrack(name, tuning: strings.take(count).toList(), program: program.clamp(0, 127), drums: flags & 1 != 0 || channel % 16 == 9, capo: math.max(0, capo)));
  }

  void _voice(SheetTrack track, int bar) {
    var at = 0.0;
    final count = _i32();
    if (count < 0 || count > 1000) _bad('$count beats');
    for (var i = 0; i < count; i++) {
      at += _beat(track, bar, at);
    }
  }

  double _beat(SheetTrack track, int bar, double at) {
    final flags = _u8();
    final empty = flags & 64 != 0 && _u8() == 0;
    var length = 4 / math.pow(2, _i8() + 2);
    if (flags & 1 != 0) length *= 1.5;
    if (flags & 32 != 0) {
      final n = _i32();
      if (n > 2) length *= (n <= 3 ? 2 : (n <= 7 ? 4 : 8)) / n;
    }
    if (flags & 2 != 0) _chord(track, bar, at);
    if (flags & 4 != 0) _string();
    final ways = <Way>{};
    if (flags & 8 != 0) _beatEffects(ways);
    if (flags & 16 != 0) _mix(bar, at);
    final played = _u8();
    for (var s = 0; s < track.tuning.length; s++) {
      if (played & (1 << (6 - s)) != 0) _note(track, bar, at, length, s, {...ways});
    }
    if (_gp5 && _i16() & 2048 != 0) _u8();
    return empty ? 0 : length;
  }

  void _chord(SheetTrack track, int bar, double at) {
    final modern = _bool();
    late final String name;
    late final int first;
    final frets = <int>[];
    if (!modern) {
      name = _string();
      first = _i32();
      if (first != 0) {
        for (var i = 0; i < 6; i++) {
          frets.add(_i32());
        }
      }
    } else if (_gp4) {
      _skip(1 + 3 + 3 + 4 + 4 + 1);
      name = _field(22);
      _skip(3);
      first = _i32();
      for (var i = 0; i < 7; i++) {
        frets.add(_i32());
      }
      _skip(1 + 15 + 7 + 1 + 7 + 1);
    } else {
      _skip(1 + 3 + 5 * 4 + 1);
      name = _field(22);
      _skip(12);
      first = _i32();
      for (var i = 0; i < 6; i++) {
        frets.add(_i32());
      }
      _skip(4 + 24 + 7 + 1);
    }
    if (name.trim().isEmpty) return;
    final own = frets.take(track.tuning.length).toList();
    final shape = own.length == track.tuning.length && own.any((f) => f > 0) ? Shape(own.reversed.toList()) : null;
    track.mark(bar, ChordMark(at, name.trim(), chord: Chord.parse(name), shape: shape));
  }

  void _beatEffects(Set<Way> ways) {
    final flags = _u8(), more = _gp4 ? _u8() : 0;
    if (flags & 3 != 0) ways.add(Way.vibrato);
    if (_gp4) {
      if (flags & 32 != 0) _u8();
      if (more & 4 != 0) _bend();
    } else {
      if (flags & 12 != 0) ways.add(Way.harmonic);
      if (flags & 32 != 0) _skip(5);
    }
    if (flags & 64 != 0) _skip(2);
    if (more & 2 != 0) _u8();
  }

  void _mix(int bar, double at) {
    _i8();
    if (_gp5) _skip(16); // sound
    final values = [for (var i = 0; i < 6; i++) _i8()];
    if (_gp5) _string();
    final tempo = _i32();
    for (final v in values) {
      if (v >= 0) _u8();
    }
    if (tempo >= 0) {
      _u8();
      if (_late) _bool();
      _sheet.bars[bar].tempos.add((at, tempo.toDouble()));
    }
    if (_gp4) _u8();
    if (_gp5) {
      _u8(); // wah-wah
      if (_late) {
        _string();
        _string();
      }
    }
  }

  void _note(SheetTrack track, int bar, double at, double length, int string, Set<Way> ways) {
    final flags = _u8();
    var fret = 0, velocity = 6, own = 1.0, sounds = false;
    if (flags & 32 != 0) {
      final kind = _u8();
      sounds = kind != 0;
      if (kind == 2) ways.add(Way.tied);
      if (kind == 3) ways.add(Way.dead);
    }
    if (!_gp5 && flags & 1 != 0) _skip(2);
    if (flags & 16 != 0) velocity = _i8();
    if (flags & 32 != 0) fret = _i8().clamp(0, 99);
    if (flags & 128 != 0) _skip(2);
    if (_gp5) {
      if (flags & 1 != 0) own = _f64();
      _u8();
    }
    // The file marks the note from which the finger hammers on or pulls off, the app the one that is reached.
    final reached = _hammer.remove((track, string)) ?? false;
    if (reached && !ways.contains(Way.tied)) ways.add(Way.hammer);
    var bend = 0.0, hammered = false;
    if (flags & 8 != 0) {
      final effects = _u8(), more = _gp4 ? _u8() : 0;
      if (effects & 1 != 0) {
        bend = _bend();
        if (bend > 0) ways.add(Way.bend);
      }
      if (effects & 2 != 0) hammered = true;
      if (effects & 8 != 0) ways.add(Way.letRing);
      if (effects & 16 != 0) _grace(track, bar, at, string);
      if (_gp4) {
        if (more & 1 != 0) ways.add(Way.staccato);
        if (more & 2 != 0) ways.add(Way.palmMute);
        if (more & 4 != 0) _u8();
        if (more & 8 != 0) {
          _u8();
          ways.add(Way.slide);
        }
        if (more & 16 != 0) {
          ways.add(Way.harmonic);
          final kind = _u8();
          if (_gp5) _skip(kind == 2 ? 3 : (kind == 3 ? 1 : 0));
        }
        if (more & 32 != 0) _skip(2);
        if (more & 64 != 0) ways.add(Way.vibrato);
      } else if (effects & 4 != 0) {
        ways.add(Way.slide);
      }
    }
    if (!sounds) return;
    if (hammered) _hammer[(track, string)] = true;
    final pitch = track.drums ? fret : (track.tuning[string] + fret + track.capo).clamp(0, 127);
    track.add(bar, TabNote(at, length * (own > 0 && own <= 1 ? own : 1), pitch, string: string, fret: fret, velocity: (velocity / 8).clamp(0.15, 1), ways: ways, bend: bend));
  }

  double _bend() {
    _skip(5);
    final points = _i32();
    var top = 0;
    if (points < 0 || points > 1000) _bad('$points points');
    for (var i = 0; i < points; i++) {
      _i32();
      top = math.max(top, _i32());
      _u8();
    }
    return (top / 50).clamp(0, 6);
  }

  void _grace(SheetTrack track, int bar, double at, int string) {
    final fret = _u8();
    _skip(_gp5 ? 4 : 3);
    if (track.drums || fret > 40) return;
    track.add(bar, TabNote(math.max(0, at - 0.1), 0.1, track.tuning[string] + fret + track.capo, string: string, fret: fret, velocity: 0.6, ways: const {Way.grace}));
  }
}
