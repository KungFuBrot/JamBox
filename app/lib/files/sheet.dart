/// The common ground of all song files: bars with repeats, and tracks with their notes per bar.
/// [assemble] writes the repeats out and makes a [Score] of it.
library;

import '../music/fretting.dart';
import '../music/score.dart';
import '../music/shapes.dart';

/// Thrown if a file cannot be read. The user gets a plain message instead.
class BadFile implements Exception {
  const BadFile(this.reason);
  final String reason;

  @override
  String toString() => 'BadFile: $reason';
}

class SheetBar {
  SheetBar(this.beats, this.unit);

  int beats, unit;

  /// In quarters; shorter for pick-up bars.
  late double length = beats * 4 / unit;
  bool open = false;

  /// How often the part that ends here is played, 0 if nothing is repeated.
  int plays = 0;

  /// For which rounds this bar is meant, one bit each; 0 for all.
  int rounds = 0;
  String? section;

  /// Changes of the tempo: position in the bar and quarters per minute.
  final tempos = <(double, double)>[];
}

class SheetTrack {
  SheetTrack(this.name, {this.tuning = standardTuning, this.program = 25, this.drums = false, this.capo = 0});

  String name;
  List<int> tuning;
  int program, capo;
  bool drums;

  /// Notes per bar, counted from the beginning of the bar.
  final notes = <List<TabNote>>[];
  final chords = <List<ChordMark>>[];

  void add(int bar, TabNote note) {
    while (notes.length <= bar) {
      notes.add([]);
    }
    notes[bar].add(note);
  }

  void mark(int bar, ChordMark chord) {
    while (chords.length <= bar) {
      chords.add([]);
    }
    chords[bar].add(chord);
  }
}

class Sheet {
  String title = '', artist = '';
  double tempo = 120;
  final bars = <SheetBar>[];
  final tracks = <SheetTrack>[];
}

/// The order in which the bars are played.
List<int> playOrder(List<SheetBar> bars) {
  final order = <int>[];
  var start = 0, round = 1, ending = false;
  for (var i = 0; i < bars.length && order.length < 5000;) {
    final bar = bars[i];
    if (bar.open && i != start || bar.rounds == 0 && ending) {
      start = i;
      round = 1;
    }
    ending = false;
    if (bar.rounds != 0 && bar.rounds & (1 << (round - 1)) == 0) {
      // Not for this round. If no ending is meant for it, go on as if nothing had been there.
      ending = !_laterRound(bars, i, round);
      i++;
      continue;
    }
    order.add(i);
    final again = bar.plays > 1 && (bar.rounds == 0 ? round < bar.plays : round < bar.plays || _laterRound(bars, i + 1, round + 1) || bar.rounds >> round != 0);
    if (again) {
      round++;
      i = start;
      continue;
    }
    ending = bar.rounds != 0;
    if (bar.plays > 1) {
      start = i + 1;
      round = 1;
      ending = false;
    }
    i++;
  }
  return order;
}

/// Whether one of the endings from [i] on is for this [round].
bool _laterRound(List<SheetBar> bars, int i, int round) {
  for (var k = i; k < bars.length && bars[k].rounds != 0; k++) {
    if (bars[k].rounds & (1 << (round - 1)) != 0) return true;
  }
  return false;
}

/// Limits what a damaged or hostile file can do to the phone.
const _mostNotes = 200000;

Score assemble(Sheet sheet, {required String fallbackTitle}) {
  if (sheet.bars.isEmpty) throw const BadFile('no bars');
  final order = playOrder(sheet.bars);
  final bars = <Bar>[], tempos = <(double, double)>[(0, _sane(sheet.tempo))];
  var at = 0.0;
  for (final i in order) {
    final bar = sheet.bars[i];
    bars.add(Bar(at, bar.length, beats: bar.beats, unit: bar.unit, section: bar.section));
    for (final (offset, bpm) in bar.tempos) {
      tempos.add((at + offset, _sane(bpm)));
    }
    at += bar.length;
  }
  tempos.sort((a, b) => a.$1.compareTo(b.$1));

  final tracks = <Track>[];
  var total = 0;
  for (final track in sheet.tracks) {
    final notes = <TabNote>[], chords = <ChordMark>[];
    for (final (n, i) in order.indexed) {
      final start = bars[n].at;
      if (i < track.notes.length) {
        for (final note in track.notes[i]) {
          notes.add(TabNote(start + note.at, note.length, note.pitch, string: note.string, fret: note.fret, velocity: note.velocity, ways: note.ways, bend: note.bend));
        }
      }
      if (i < track.chords.length) {
        for (final c in track.chords[i]) {
          chords.add(ChordMark(start + c.at, c.name, chord: c.chord, shape: c.shape));
        }
      }
    }
    if ((total += notes.length) > _mostNotes) throw const BadFile('too many notes');
    if (notes.isEmpty) continue;
    notes.sort((a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.string - b.string);
    var joined = _joinTies(notes);
    final known = track.drums || joined.every((n) => n.string >= 0);
    var tuning = track.tuning;
    if (!known) {
      if (joined.any((n) => n.string >= 0)) joined = [for (final n in joined) n.on(-1, -1)];
      final bass = track.program >= 32 && track.program < 40;
      if (bass && tuning == standardTuning) tuning = const [43, 38, 33, 28];
      joined = findFrets(joined, tuning: tuning, capo: track.capo);
    }
    tracks.add(Track(name: track.name.trim(), notes: joined, tuning: tuning, program: track.program, drums: track.drums, capo: track.capo, chords: _withoutRepeats(chords), fretted: known));
  }
  if (tracks.isEmpty) throw const BadFile('no notes');
  return Score(
    title: sheet.title.trim().isEmpty ? fallbackTitle : sheet.title.trim(),
    artist: sheet.artist.trim(),
    bars: bars,
    tracks: tracks,
    time: Timeline.ofTempos(tempos, at),
  );
}

double _sane(double bpm) => bpm.isFinite ? bpm.clamp(10, 600).toDouble() : 120;

/// A tied note only makes the one before it longer.
List<TabNote> _joinTies(List<TabNote> notes) {
  final out = <TabNote>[], last = <int, int>{};
  for (final note in notes) {
    final key = note.string >= 0 ? note.string : 1000 + note.pitch, before = last[key];
    if (note.has(Way.tied) && before != null) {
      final first = out[before];
      out[before] = first.lasting(note.at + note.length - first.at);
      continue;
    }
    last[key] = out.length;
    out.add(note);
  }
  return out;
}

List<ChordMark> _withoutRepeats(List<ChordMark> chords) {
  chords.sort((a, b) => a.at.compareTo(b.at));
  return [
    for (var i = 0; i < chords.length; i++)
      if (i == 0 || chords[i].name != chords[i - 1].name) chords[i],
  ];
}
