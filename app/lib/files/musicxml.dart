/// MusicXML (.musicxml, .xml, packed as .mxl): what nearly all notation programs can export.
library;

import 'dart:math' as math;

import 'package:xml/xml.dart';

import '../music/chords.dart';
import '../music/score.dart';
import '../music/shapes.dart';
import 'sheet.dart';

Sheet readMusicXml(String text) {
  final XmlElement root;
  try {
    root = XmlDocument.parse(text).rootElement;
  } on XmlException catch (e) {
    throw BadFile('$e');
  }
  final name = root.name.local;
  if (name != 'score-partwise' && name != 'score-timewise') throw BadFile('XML with $name');
  final sheet = Sheet()
    ..title = _text(root.getElement('work')?.getElement('work-title')) ?? _text(root.getElement('movement-title')) ?? ''
    ..artist = [for (final c in root.getElement('identification')?.findElements('creator') ?? const <XmlElement>[]) if (c.getAttribute('type') != 'lyricist') c.innerText.trim()].firstOrNull ?? '';
  final parts = <String, List<XmlElement>>{};
  if (name == 'score-partwise') {
    for (final p in root.findElements('part')) {
      parts[p.getAttribute('id') ?? ''] = p.findElements('measure').toList();
    }
  } else {
    for (final m in root.findElements('measure')) {
      for (final p in m.findElements('part')) {
        parts.putIfAbsent(p.getAttribute('id') ?? '', () => []).add(p);
      }
    }
  }
  final list = {for (final p in root.getElement('part-list')?.findElements('score-part') ?? const <XmlElement>[]) p.getAttribute('id') ?? '': p};
  for (final (i, MapEntry(:key, :value)) in parts.entries.indexed) {
    _Part(sheet, list[key], first: i == 0).read(value);
  }
  return sheet;
}

String? _text(XmlElement? e) {
  final t = e?.innerText.trim();
  return t == null || t.isEmpty ? null : t;
}

double? _number(XmlElement? e) => double.tryParse(e?.innerText.trim() ?? '');
int? _whole(XmlElement? e) => _number(e)?.round();

const _steps = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};

class _Part {
  _Part(this.sheet, XmlElement? about, {required this.first}) : track = SheetTrack(_text(about?.getElement('part-name')) ?? '') {
    for (final m in about?.findElements('midi-instrument') ?? const <XmlElement>[]) {
      final id = m.getAttribute('id') ?? '', key = _whole(m.getElement('midi-unpitched')), program = _whole(m.getElement('midi-program'));
      if (key != null) _drums[id] = key - 1;
      if (program != null) track.program = (program - 1).clamp(0, 127);
      if (_whole(m.getElement('midi-channel')) == 10) track.drums = true;
    }
  }

  final Sheet sheet;
  final bool first;
  final SheetTrack track;
  final _drums = <String, int>{};
  double _divisions = 1;
  int _transpose = 0;

  /// The staff with the tablature, if there is one. The other shows the same notes once more.
  String? _tab;

  void read(List<XmlElement> measures) {
    for (final m in measures) {
      for (final a in m.findElements('attributes')) {
        for (final c in a.findElements('clef')) {
          if (_text(c.getElement('sign'))?.toUpperCase() == 'TAB') _tab ??= c.getAttribute('number') ?? '1';
        }
      }
    }
    sheet.tracks.add(track);
    var beats = 4, unit = 4;
    for (final (index, m) in measures.indexed) {
      var at = 0.0, end = 0.0, start = 0.0;
      for (final a in m.findElements('attributes')) {
        final time = a.getElement('time');
        if (time != null) {
          beats = _text(time.getElement('beats'))?.split('+').map(int.tryParse).nonNulls.fold<int>(0, (x, y) => x + y) ?? beats;
          unit = _whole(time.getElement('beat-type')) ?? unit;
        }
      }
      if (first || index >= sheet.bars.length) sheet.bars.add(SheetBar(beats.clamp(1, 64), unit.clamp(1, 64)));
      final bar = sheet.bars[index];
      for (final e in m.childElements) {
        switch (e.name.local) {
          case 'attributes':
            _attributes(e);
          case 'backup':
            at = math.max(0, at - (_number(e.getElement('duration')) ?? 0) / _divisions);
          case 'forward':
            at += (_number(e.getElement('duration')) ?? 0) / _divisions;
          case 'note':
            final grace = e.getElement('grace') != null, chord = e.getElement('chord') != null;
            final length = grace ? 0.0 : (_number(e.getElement('duration')) ?? 0) / _divisions;
            if (!chord) start = at;
            _note(index, e, grace ? math.max(0, start - 0.1) : start, grace ? 0.1 : length, grace);
            if (!chord) at += length;
          case 'harmony':
            _harmony(index, e, at);
          case 'direction' || 'sound':
            _direction(bar, e, at);
          case 'barline' when first:
            _barline(bar, e);
        }
        end = math.max(end, at);
      }
      // Chants without bars put everything into one.
      if (first && end > bar.length + 0.01) bar.length = end;
      // Pick-up bars are shorter than the time signature says.
      if (first && end > 0 && end < bar.length - 0.01 && (index == 0 || m.getAttribute('implicit') == 'yes')) bar.length = end;
    }
  }

  void _attributes(XmlElement e) {
    final divisions = _number(e.getElement('divisions'));
    if (divisions != null && divisions > 0) _divisions = divisions;
    final transpose = e.getElement('transpose');
    if (transpose != null) _transpose = (_whole(transpose.getElement('chromatic')) ?? 0) + 12 * (_whole(transpose.getElement('octave-change')) ?? 0);
    for (final d in e.findElements('staff-details')) {
      final tuning = <int, int>{};
      for (final t in d.findElements('staff-tuning')) {
        final line = int.tryParse(t.getAttribute('line') ?? ''), step = _steps[_text(t.getElement('tuning-step'))], octave = _whole(t.getElement('tuning-octave'));
        if (line != null && step != null && octave != null) tuning[line] = (octave + 1) * 12 + step + (_whole(t.getElement('tuning-alter')) ?? 0);
      }
      // Line 1 is the lowest one.
      if (tuning.length >= 3) track.tuning = [for (final line in tuning.keys.toList()..sort((a, b) => b - a)) tuning[line]!];
      track.capo = (_whole(d.getElement('capo')) ?? track.capo).clamp(0, 12);
    }
  }

  void _note(int bar, XmlElement e, double at, double length, bool grace) {
    if (e.getElement('rest') != null || e.getElement('cue') != null) return;
    if (_tab != null && (_text(e.getElement('staff')) ?? '1') != _tab) return;
    final technical = [for (final n in e.findElements('notations')) ...n.findElements('technical')];
    XmlElement? sign(String name) => technical.map((t) => t.getElement(name)).nonNulls.firstOrNull;
    bool stop(String name) => technical.any((t) => t.findElements(name).any((x) => x.getAttribute('type') == 'stop'));
    bool begin(String name) => e.findElements('notations').any((n) => n.findElements(name).any((x) => x.getAttribute('type') == 'start'));
    final head = _text(e.getElement('notehead'));
    final rise = _number(sign('bend')?.getElement('bend-alter')) ?? 0;
    final ways = {
      if (grace) Way.grace,
      if (e.findElements('tie').any((t) => t.getAttribute('type') == 'stop')) Way.tied,
      if (stop('hammer-on') || stop('pull-off')) Way.hammer,
      if (begin('slide') || begin('glissando')) Way.slide,
      if (sign('harmonic') != null) Way.harmonic,
      if (head == 'x' && !track.drums) Way.dead,
      if (rise > 0) Way.bend,
      if (e.findElements('notations').any((n) => n.findElements('articulations').any((a) => a.getElement('staccato') != null))) Way.staccato,
    };
    final velocity = ((double.tryParse(e.getAttribute('dynamics') ?? '') ?? 85) / 110).clamp(0.2, 1.0);
    if (e.getElement('unpitched') != null) {
      track.drums = true;
      track.add(bar, TabNote(at, length, _drums[e.getElement('instrument')?.getAttribute('id')] ?? 38, velocity: velocity, ways: ways));
      return;
    }
    final pitch = e.getElement('pitch'), step = _steps[_text(pitch?.getElement('step'))], octave = _whole(pitch?.getElement('octave'));
    if (step == null || octave == null) return;
    var sounding = (octave + 1) * 12 + step + (_whole(pitch!.getElement('alter')) ?? 0) + _transpose;
    var string = (_whole(sign('string')) ?? 0) - 1;
    final fret = _whole(sign('fret')) ?? -1;
    if (string >= 0 && string < track.tuning.length && fret >= 0) {
      sounding = track.tuning[string] + track.capo + fret;
    } else {
      string = -1;
    }
    track.add(bar, TabNote(at, length, sounding.clamp(0, 127), string: string, fret: string < 0 ? -1 : fret, velocity: velocity, ways: ways, bend: rise.clamp(0, 6)));
  }

  void _harmony(int bar, XmlElement e, double at) {
    int? note(XmlElement? holder, String kind) {
      final step = _steps[_text(holder?.getElement('$kind-step'))];
      return step == null ? null : (step + (_whole(holder!.getElement('$kind-alter')) ?? 0)) % 12;
    }

    final root = note(e.getElement('root'), 'root');
    if (root == null) return;
    final kind = _text(e.getElement('kind')) ?? 'major';
    if (kind == 'none') return;
    final type = switch (kind) {
      'major' => ChordType.major,
      'minor' => ChordType.minor,
      'augmented' || 'augmented-seventh' => ChordType.augmented,
      'diminished' => ChordType.diminished,
      'dominant' => ChordType.seventh,
      'major-seventh' => ChordType.majorSeventh,
      'minor-seventh' => ChordType.minorSeventh,
      'diminished-seventh' => ChordType.diminishedSeventh,
      'half-diminished' => ChordType.halfDiminished,
      'major-minor' => ChordType.minorMajorSeventh,
      'major-sixth' => ChordType.sixth,
      'minor-sixth' => ChordType.minorSixth,
      'dominant-ninth' => ChordType.ninth,
      'major-ninth' => ChordType.majorNinth,
      'minor-ninth' => ChordType.minorNinth,
      'dominant-13th' => ChordType.thirteenth,
      'suspended-second' => ChordType.sus2,
      'suspended-fourth' => ChordType.sus4,
      'power' => ChordType.power,
      _ => Chord.parse('C${e.getElement('kind')?.getAttribute('text') ?? ''}')?.type ?? ChordType.major,
    };
    final chord = Chord(root, type, bass: note(e.getElement('bass'), 'bass'));
    track.mark(bar, ChordMark(at, '$chord', chord: chord, shape: _frame(e.getElement('frame'))));
  }

  Shape? _frame(XmlElement? frame) {
    if (frame == null) return null;
    final frets = List.filled((_whole(frame.getElement('frame-strings')) ?? 6).clamp(1, 12), -1);
    for (final n in frame.findElements('frame-note')) {
      final s = _whole(n.getElement('string')), f = _whole(n.getElement('fret'));
      if (s != null && f != null && s >= 1 && s <= frets.length) frets[frets.length - s] = f;
    }
    return frets.any((f) => f > 0) ? Shape(frets) : null;
  }

  void _direction(SheetBar bar, XmlElement e, double at) {
    final sound = e.name.local == 'sound' ? e : e.getElement('sound');
    var tempo = double.tryParse(sound?.getAttribute('tempo') ?? '');
    for (final type in e.findElements('direction-type')) {
      final section = _text(type.getElement('rehearsal'));
      if (section != null && first) bar.section = section;
      final m = type.getElement('metronome');
      if (tempo == null && m != null) {
        final unit = const {'whole': 4.0, 'half': 2.0, 'quarter': 1.0, 'eighth': 0.5, '16th': 0.25}[_text(m.getElement('beat-unit'))] ?? 1.0;
        final count = _number(m.getElement('per-minute'));
        if (count != null) tempo = count * unit * (m.getElement('beat-unit-dot') != null ? 1.5 : 1);
      }
    }
    if (tempo == null || tempo <= 0) return;
    if (first && bar == sheet.bars.first && bar.tempos.isEmpty) sheet.tempo = tempo;
    if (!bar.tempos.contains((at, tempo))) bar.tempos.add((at, tempo));
  }

  void _barline(SheetBar bar, XmlElement e) {
    final repeat = e.getElement('repeat');
    if (repeat?.getAttribute('direction') == 'forward') bar.open = true;
    if (repeat?.getAttribute('direction') == 'backward') bar.plays = int.tryParse(repeat?.getAttribute('times') ?? '') ?? 2;
    final ending = e.getElement('ending');
    if (ending != null && ending.getAttribute('type') != 'start' && bar.rounds != 0) _ending = 0;
    if (ending?.getAttribute('type') == 'start') {
      _ending = 0;
      for (final n in (ending?.getAttribute('number') ?? '').split(RegExp(r'[,\s]+')).map(int.tryParse).nonNulls) {
        if (n >= 1 && n <= 16) _ending |= 1 << (n - 1);
      }
      bar.rounds = _ending;
    }
  }

  int _ending = 0;
}
