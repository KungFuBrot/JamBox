/// Guitar Pro 6 (.gpx), 7 and 8 (.gp): both hold the song as XML, only packed differently.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../music/chords.dart';
import '../music/score.dart';
import '../music/shapes.dart';
import 'sheet.dart';

/// Takes the XML out of a .gpx file.
String unpackGpx(Uint8List bytes) {
  var data = bytes;
  final head = latin1.decode(bytes.sublist(0, math.min(4, bytes.length)));
  if (head == 'BCFZ') {
    data = _inflate(bytes);
  } else if (head != 'BCFS') {
    throw const BadFile('not a Guitar Pro 6 file');
  }
  // A tiny file system: sectors of 4096 bytes, after the four letters "BCFS".
  const sector = 4096;
  final view = ByteData.sublistView(data, 4), size = view.lengthInBytes;
  int number(int at) => at + 4 <= size ? view.getInt32(at, Endian.little) : 0;
  for (var at = sector; at + 148 < size; at += sector) {
    if (number(at) != 2) continue;
    final name = String.fromCharCodes([for (var i = at + 4; i < at + 131 && view.getUint8(i) != 0; i++) view.getUint8(i)]);
    if (!name.endsWith('score.gpif')) continue;
    final out = BytesBuilder(), length = number(at + 140);
    for (var i = 0; i < size ~/ sector; i++) {
      final from = number(at + 148 + 4 * i) * sector;
      if (from <= 0 || from >= size) break;
      out.add(Uint8List.sublistView(view, from, math.min(size, from + sector)));
    }
    final file = out.takeBytes();
    return utf8.decode(file.sublist(0, length.clamp(0, file.length)), allowMalformed: true);
  }
  throw const BadFile('no song in it');
}

Uint8List _inflate(Uint8List bytes) {
  final length = ByteData.sublistView(bytes).getInt32(4, Endian.little);
  if (length < 0 || length > 100 << 20) throw const BadFile('size');
  final out = Uint8List(length);
  var at = 0, bit = 64;
  int next() {
    if (bit >> 3 >= bytes.length) throw const BadFile('unexpected end');
    final b = (bytes[bit >> 3] >> (7 - (bit & 7))) & 1;
    bit++;
    return b;
  }

  int bits(int count) => [for (var i = 0; i < count; i++) next()].fold(0, (a, b) => a << 1 | b);
  int reversed(int count) => [for (var i = 0; i < count; i++) next() << i].fold(0, (a, b) => a | b);
  try {
    while (at < length) {
      if (next() == 1) {
        final width = bits(4), back = reversed(width), count = math.min(back, reversed(width));
        final from = at - back;
        if (from < 0) throw const BadFile('broken');
        for (var i = 0; i < count && at < length; i++) {
          out[at++] = out[from + i];
        }
      } else {
        for (var n = reversed(2); n > 0 && at < length; n--) {
          out[at++] = bits(8);
        }
      }
    }
  } on BadFile {
    if (at < 4096) rethrow; // the last bits are often missing
  }
  return out;
}

Sheet readGpif(String text) {
  final XmlElement root;
  try {
    root = XmlDocument.parse(text).rootElement;
  } on XmlException catch (e) {
    throw BadFile('$e');
  }
  return _Gpif(root).sheet();
}

extension on XmlElement {
  XmlElement? child(String name) => getElement(name);
  String textOf(String name) => getElement(name)?.innerText.trim() ?? '';
  Iterable<XmlElement> all(String group, String name) => getElement(group)?.findElements(name) ?? const [];
  XmlElement? property(String name) => getElement('Properties')?.childElements.where((p) => p.getAttribute('name') == name).firstOrNull;
}

Iterable<int> _numbers(String text) => text.split(RegExp(r'\s+')).map(int.tryParse).nonNulls;

class _Staff {
  _Staff(this.track, this.diagrams, this.articulations);
  final SheetTrack track;
  final Map<String, (String, Shape?)> diagrams;
  final List<int> articulations;
}

class _Gpif {
  _Gpif(this.root);

  final XmlElement root;
  final _sheet = Sheet();

  Map<String, XmlElement> _byId(String group, String name) => {for (final e in root.all(group, name)) e.getAttribute('id') ?? '': e};
  late final _bars = _byId('Bars', 'Bar'), _voices = _byId('Voices', 'Voice'), _beats = _byId('Beats', 'Beat'), _notes = _byId('Notes', 'Note');
  late final _rhythms = {for (final MapEntry(:key, :value) in _byId('Rhythms', 'Rhythm').entries) key: _length(value)};

  Sheet sheet() {
    final about = root.child('Score');
    _sheet
      ..title = about?.textOf('Title') ?? ''
      ..artist = about?.textOf('Artist') ?? '';
    final staves = [for (final t in root.all('Tracks', 'Track')) ..._track(t)];
    for (final bar in root.all('MasterBars', 'MasterBar')) {
      _bar(bar);
    }
    for (final a in root.child('MasterTrack')?.all('Automations', 'Automation') ?? const <XmlElement>[]) {
      if (a.textOf('Type') != 'Tempo') continue;
      final parts = a.textOf('Value').split(' '), bpm = double.tryParse(parts.first), bar = int.tryParse(a.textOf('Bar')) ?? 0;
      if (bpm == null || bar < 0 || bar >= _sheet.bars.length) continue;
      // Which note is counted: eighth, quarter, dotted quarter, half, dotted half
      final unit = const {'1': 0.5, '3': 1.5, '4': 2.0, '5': 3.0}[parts.length > 1 ? parts[1] : ''] ?? 1.0;
      final target = _sheet.bars[bar];
      target.tempos.add(((double.tryParse(a.textOf('Position')) ?? 0) * target.length, bpm * unit));
      if (bar == 0 && target.tempos.length == 1) _sheet.tempo = bpm * unit;
    }

    for (final (index, master) in root.all('MasterBars', 'MasterBar').indexed) {
      final ids = master.textOf('Bars').split(RegExp(r'\s+'));
      for (var s = 0; s < ids.length && s < staves.length; s++) {
        final bar = _bars[ids[s]];
        if (bar == null) continue;
        final notes = staves[s].track.notes;
        final again = switch (bar.textOf('SimileMark')) { 'Simple' => 1, 'FirstOfDouble' || 'SecondOfDouble' => 2, _ => 0 };
        if (again > 0) {
          if (index - again >= 0 && index - again < notes.length) {
            for (final n in [...notes[index - again]]) {
              staves[s].track.add(index, n);
            }
          }
          continue;
        }
        for (final voice in bar.textOf('Voices').split(RegExp(r'\s+'))) {
          _voice(staves[s], index, _voices[voice]);
        }
      }
      if (index == 0 && master.child('Anacrusis') != null) _shorten(staves);
    }
    return _sheet;
  }

  /// A pick-up bar is only as long as its notes.
  void _shorten(List<_Staff> staves) {
    var end = 0.0;
    for (final s in staves) {
      for (final n in s.track.notes.firstOrNull ?? const <TabNote>[]) {
        end = math.max(end, n.at + n.length);
      }
    }
    if (end > 0 && end < _sheet.bars.first.length) _sheet.bars.first.length = end;
  }

  static double _length(XmlElement rhythm) {
    var length = const {'Whole': 4.0, 'Half': 2.0, 'Quarter': 1.0, 'Eighth': 0.5, '16th': 0.25, '32nd': 0.125, '64th': 0.0625, '128th': 0.03125, '256th': 0.015625, 'Long': 16.0, 'DoubleWhole': 8.0}[rhythm.textOf('NoteValue')] ?? 1.0;
    final dots = int.tryParse(rhythm.child('AugmentationDot')?.getAttribute('count') ?? '') ?? 0;
    length *= dots == 1 ? 1.5 : (dots >= 2 ? 1.75 : 1);
    for (final name in ['PrimaryTuplet', 'SecondaryTuplet']) {
      final t = rhythm.child(name), n = int.tryParse(t?.getAttribute('num') ?? ''), d = int.tryParse(t?.getAttribute('den') ?? '');
      if (n != null && d != null && n > 0 && d > 0) length *= d / n;
    }
    return length;
  }

  void _bar(XmlElement master) {
    final time = master.textOf('Time').split('/').map(int.tryParse).toList();
    final bar = SheetBar(math.max(1, time.firstOrNull ?? 4), math.max(1, time.length > 1 ? time[1] ?? 4 : 4));
    final repeat = master.child('Repeat');
    bar.open = repeat?.getAttribute('start') == 'true';
    if (repeat?.getAttribute('end') == 'true') bar.plays = int.tryParse(repeat?.getAttribute('count') ?? '') ?? 2;
    for (final n in _numbers(master.textOf('AlternateEndings'))) {
      if (n >= 1 && n <= 16) bar.rounds |= 1 << (n - 1);
    }
    final section = master.child('Section');
    if (section != null) {
      final name = [section.textOf('Letter'), section.textOf('Text')].where((s) => s.isNotEmpty).join(' ');
      if (name.isNotEmpty) bar.section = name;
    }
    _sheet.bars.add(bar);
  }

  List<_Staff> _track(XmlElement track) {
    final program = int.tryParse(track.child('GeneralMidi')?.textOf('Program') ?? '') ?? int.tryParse(track.child('Sounds')?.findElements('Sound').firstOrNull?.child('MIDI')?.textOf('Program') ?? '') ?? 25;
    final set = track.child('InstrumentSet');
    final drums =
        set?.textOf('Type') == 'drumKit' ||
        track.child('GeneralMidi')?.getAttribute('table') == 'Percussion' ||
        track.child('MidiConnection')?.textOf('PrimaryChannel') == '9' && set?.textOf('Type') != 'electricGuitar';
    final articulations = [
      for (final e in set?.all('Elements', 'Element') ?? const <XmlElement>[])
        for (final a in e.all('Articulations', 'Articulation')) int.tryParse(a.textOf('OutputMidiNumber')) ?? 38,
    ];
    final staves = track.all('Staves', 'Staff').toList();
    SheetTrack? own;
    final out = <_Staff>[];
    for (final holder in staves.isEmpty ? [track] : staves) {
      final pitches = _numbers(holder.property('Tuning')?.textOf('Pitches') ?? '').toList().reversed.toList();
      final capo = int.tryParse(holder.property('CapoFret')?.textOf('Fret') ?? '') ?? 0;
      if (own == null) {
        own = SheetTrack(track.textOf('Name'), tuning: pitches.isEmpty ? standardTuning : pitches, program: program.clamp(0, 127), drums: drums, capo: capo.clamp(0, 12));
        _sheet.tracks.add(own);
      }
      out.add(_Staff(own, _diagrams(holder), articulations));
    }
    return out;
  }

  Map<String, (String, Shape?)> _diagrams(XmlElement holder) {
    final out = <String, (String, Shape?)>{};
    for (final list in ['DiagramCollection', 'ChordCollection']) {
      for (final item in holder.property(list)?.all('Items', 'Item') ?? const <XmlElement>[]) {
        final id = item.getAttribute('id') ?? '', name = item.getAttribute('name') ?? '';
        if (name.isEmpty || out.containsKey(id)) continue;
        final diagram = item.child('Diagram');
        Shape? shape;
        if (diagram != null) {
          final frets = List.filled((int.tryParse(diagram.getAttribute('stringCount') ?? '') ?? 6).clamp(1, 12), -1);
          final base = int.tryParse(diagram.getAttribute('baseFret') ?? '') ?? 0;
          for (final f in diagram.findElements('Fret')) {
            final s = int.tryParse(f.getAttribute('string') ?? ''), fret = int.tryParse(f.getAttribute('fret') ?? '');
            if (s != null && fret != null && s >= 0 && s < frets.length) frets[s] = fret == 0 ? 0 : fret + base;
          }
          if (frets.any((f) => f > 0)) shape = Shape(frets);
        }
        out[id] = (name, shape);
      }
    }
    return out;
  }

  void _voice(_Staff staff, int bar, XmlElement? voice) {
    if (voice == null) return;
    var at = 0.0;
    for (final id in voice.textOf('Beats').split(RegExp(r'\s+'))) {
      final beat = _beats[id];
      if (beat == null) continue;
      final length = _rhythms[beat.child('Rhythm')?.getAttribute('ref')] ?? 1.0;
      final grace = beat.child('GraceNotes') != null;
      final diagram = staff.diagrams[beat.textOf('Chord')];
      if (diagram != null) staff.track.mark(bar, ChordMark(at, diagram.$1, chord: Chord.parse(diagram.$1), shape: diagram.$2));
      final velocity = const {'PPP': 0.2, 'PP': 0.3, 'P': 0.42, 'MP': 0.55, 'MF': 0.68, 'F': 0.8, 'FF': 0.9, 'FFF': 1.0}[beat.textOf('Dynamic')] ?? 0.75;
      for (final n in beat.textOf('Notes').split(RegExp(r'\s+'))) {
        final note = _notes[n];
        if (note != null) _note(staff, bar, grace ? math.max(0, at - 0.1) : at, grace ? 0.1 : length, velocity, note, grace);
      }
      if (!grace) at += length;
    }
  }

  void _note(_Staff staff, int bar, double at, double length, double velocity, XmlElement note, bool grace) {
    final track = staff.track;
    int? value(String property, String kind) => int.tryParse(note.property(property)?.textOf(kind) ?? '');
    double bend(String property) => double.tryParse(note.property(property)?.textOf('Float') ?? '') ?? 0;
    final ways = {
      if (grace) Way.grace,
      if (note.child('Tie')?.getAttribute('destination') == 'true') Way.tied,
      if (note.property('HopoDestination') != null) Way.hammer,
      if (note.property('Muted') != null) Way.dead,
      if (note.property('PalmMuted') != null) Way.palmMute,
      if (note.child('LetRing') != null) Way.letRing,
      if (note.child('Vibrato') != null) Way.vibrato,
      if (note.property('Harmonic') != null || note.property('HarmonicType') != null) Way.harmonic,
      if (((value('Slide', 'Flags') ?? 0) & 3) != 0) Way.slide,
      if ((int.tryParse(note.textOf('Accent')) ?? 0) & 1 != 0) Way.staccato,
    };
    final top = ['BendOriginValue', 'BendMiddleValue', 'BendDestinationValue'].map(bend).reduce(math.max) / 50;
    if (note.property('Bended') != null && top > 0) ways.add(Way.bend);

    final string = value('String', 'String'), fret = value('Fret', 'Fret');
    if (track.drums) {
      final element = value('Element', 'Element'), articulation = int.tryParse(note.textOf('InstrumentArticulation'));
      var pitch = 38;
      if (element != null) {
        pitch = _oldDrums[element.clamp(0, _oldDrums.length - 1)][(value('Variation', 'Variation') ?? 0).clamp(0, 2)];
      } else if (articulation != null && articulation >= 0 && articulation < staff.articulations.length) {
        pitch = staff.articulations[articulation];
      }
      track.add(bar, TabNote(at, length, pitch, velocity: velocity, ways: ways));
      return;
    }
    if (string != null && fret != null && string >= 0 && string < track.tuning.length) {
      final s = track.tuning.length - 1 - string;
      track.add(bar, TabNote(at, length, (track.tuning[s] + fret + track.capo).clamp(0, 127), string: s, fret: fret, velocity: velocity, ways: ways, bend: top.clamp(0, 6)));
      return;
    }
    final tone = value('Tone', 'Step'), octave = value('Octave', 'Number');
    final pitch = value('Midi', 'Number') ?? (tone != null && octave != null ? octave * 12 + tone : null);
    if (pitch != null) track.add(bar, TabNote(at, length, pitch.clamp(0, 127), velocity: velocity, ways: ways));
  }

  /// Drums of Guitar Pro 6: element and variation, as numbers of General MIDI.
  static const _oldDrums = [
    [35, 35, 35], [38, 38, 37], [56, 56, 56], [56, 56, 56], [56, 56, 56], [43, 43, 43], [45, 45, 45], [47, 47, 47], [48, 48, 48], [50, 50, 50], //
    [42, 46, 46], [44, 44, 44], [57, 57, 57], [49, 49, 49], [55, 55, 55], [51, 51, 53], [52, 52, 52],
  ];
}
