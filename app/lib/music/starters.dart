/// Songs that are there from the beginning. All of them are old enough to belong to everybody; the tablature
/// is made for this app.
library;

import 'accompany.dart';
import 'chords.dart';
import 'fretting.dart';
import 'score.dart';

class Starter {
  const Starter(this.id, this.de, this.en, this.fromDe, this.fromEn, {required this.bpm, this.beats = 4, required this.chords, this.melody = '', this.style = Style.pick, this.pickup = 0});

  final String id, de, en;

  /// Where it comes from.
  final String fromDe, fromEn;
  final double bpm;
  final int beats;

  /// One group per bar; several chords share it evenly. "." goes on with the one before.
  final String chords;

  /// "note:quarters", such as "E4:1.5"; "r" is a rest. Begins with the pick-up.
  final String melody;
  final Style style;

  /// Length of the pick-up in quarters.
  final double pickup;

  Score score({required bool german, Style? style, int capo = 0, Map<String, String> grips = const {}}) {
    final groups = chords.split('|').map((g) => g.trim().split(RegExp(r'\s+'))).toList();
    final bars = [if (pickup > 0) Bar(0, pickup, beats: beats), for (var i = 0; i < groups.length; i++) Bar(pickup + i * beats, beats.toDouble(), beats: beats)];
    final spans = <Span>[];
    for (final (i, group) in groups.indexed) {
      final length = beats / group.length;
      for (final (k, name) in group.indexed) {
        final from = pickup + i * beats + k * length;
        final chord = name == '.' ? spans.last.chord : Chord.parse(name)!;
        if (spans.isNotEmpty && spans.last.chord == chord) {
          spans.last = Span(spans.last.from, from + length, chord);
        } else {
          spans.add(Span(from, from + length, chord));
        }
      }
    }
    final accompaniment = accompany(spans, bars, style: style ?? this.style, capo: capo, grips: grips, name: german ? 'Begleitung' : 'Accompaniment');
    final notes = <TabNote>[];
    var at = 0.0;
    for (final word in melody.split(RegExp(r'\s+')).where((w) => w.isNotEmpty)) {
      final parts = word.split(':'), length = double.parse(parts[1]);
      if (parts[0] != 'r') notes.add(TabNote(at, length, _pitch(parts[0]), velocity: 0.85));
      at += length;
    }
    return Score(
      title: german ? de : en,
      artist: german ? fromDe : fromEn,
      bars: bars,
      tracks: [
        if (notes.isNotEmpty) Track(name: german ? 'Melodie' : 'Melody', notes: findFrets(notes, capo: capo), capo: capo, chords: accompaniment.chords),
        accompaniment,
      ],
      time: Timeline.ofTempos([(0, bpm)], bars.last.end),
    );
  }

  static int _pitch(String name) {
    final m = RegExp(r'^([A-G])([#b]?)(\d)$').firstMatch(name)!;
    return (int.parse(m[3]!) + 1) * 12 + Chord.parse('${m[1]}${m[2]}')!.root;
  }
}

const starters = [
  Starter(
    'four-chords', 'Vier Akkorde zum Üben', 'Four chords to practise', 'G, D, Em und C im Wechsel', 'G, D, Em and C in turn', //
    bpm: 84, style: Style.strum, chords: 'G | D | Em | C | G | D | Em | C | G | D | C | C | G | D | C | G',
  ),
  Starter(
    'ode', 'Ode an die Freude', 'Ode to Joy', 'Ludwig van Beethoven, 1824', 'Ludwig van Beethoven, 1824', //
    bpm: 108, chords: 'C | G | C | G | C | G | C | G C | G | G C | G E7 | Am G | C | G | C | G C',
    melody:
        'E4:1 E4:1 F4:1 G4:1  G4:1 F4:1 E4:1 D4:1  C4:1 C4:1 D4:1 E4:1  E4:1.5 D4:0.5 D4:2 '
        'E4:1 E4:1 F4:1 G4:1  G4:1 F4:1 E4:1 D4:1  C4:1 C4:1 D4:1 E4:1  D4:1.5 C4:0.5 C4:2 '
        'D4:1 D4:1 E4:1 C4:1  D4:1 E4:0.5 F4:0.5 E4:1 C4:1  D4:1 E4:0.5 F4:0.5 E4:1 D4:1  C4:1 D4:1 G3:2 '
        'E4:1 E4:1 F4:1 G4:1  G4:1 F4:1 E4:1 D4:1  C4:1 C4:1 D4:1 E4:1  D4:1.5 C4:0.5 C4:2',
  ),
  Starter(
    'greensleeves', 'Greensleeves', 'Greensleeves', 'England, 16. Jahrhundert', 'England, 16th century', //
    bpm: 132, beats: 3, pickup: 1,
    chords: 'Am | . | G | . | Am | . | E | . | Am | . | G | . | Am | E | Am | . | C | . | G | . | Am | . | E | . | C | . | G | . | Am | E | Am | .',
    melody:
        'A3:1 C4:2 D4:1 E4:1.5 F#4:0.5 E4:1 D4:2 B3:1 G3:1.5 A3:0.5 B3:1 C4:2 A3:1 A3:1.5 G#3:0.5 A3:1 B3:2 G#3:1 E3:2 '
        'A3:1 C4:2 D4:1 E4:1.5 F#4:0.5 E4:1 D4:2 B3:1 G3:1.5 A3:0.5 B3:1 C4:1.5 B3:0.5 A3:1 G#3:1.5 F#3:0.5 G#3:1 A3:3 A3:3 '
        'G4:3 G4:1.5 F#4:0.5 E4:1 D4:2 B3:1 G3:1.5 A3:0.5 B3:1 C4:2 A3:1 A3:1.5 G#3:0.5 A3:1 B3:2 G#3:1 E3:3 '
        'G4:3 G4:1.5 F#4:0.5 E4:1 D4:2 B3:1 G3:1.5 A3:0.5 B3:1 C4:1.5 B3:0.5 A3:1 G#3:1.5 F#3:0.5 G#3:1 A3:3 A3:3',
  ),
  Starter(
    'amazing-grace', 'Amazing Grace', 'Amazing Grace', 'Melodie „New Britain“, USA 1829', 'Tune "New Britain", USA 1829', //
    bpm: 92, beats: 3, pickup: 1, chords: 'G | . | C | G | . | . | D | . | G | . | C | G | Em | D | G | .',
    melody:
        'D3:1 G3:2 B3:0.5 G3:0.5 B3:2 A3:1 G3:2 E3:1 D3:2 D3:1 G3:2 B3:0.5 G3:0.5 B3:2 A3:1 D4:3 D4:2 '
        'B3:1 D4:2 B3:0.5 G3:0.5 B3:2 A3:1 G3:2 E3:1 D3:2 D3:1 G3:2 B3:0.5 G3:0.5 B3:2 A3:1 G3:3 G3:3',
  ),
  Starter(
    'rising-sun', 'House of the Rising Sun', 'House of the Rising Sun', 'Volkslied aus den USA', 'Folk song from the USA', //
    bpm: 116, beats: 3, chords: 'Am | C | D | F | Am | C | E | E | Am | C | D | F | Am | E | Am | E | Am | C | D | F | Am | C | E | E | Am | C | D | F | Am | E | Am | Am',
  ),
  Starter(
    'blues', 'Blues in A', 'Blues in A', 'Zwölf Takte zum Üben', 'Twelve bars to practise', //
    bpm: 96, style: Style.strum, chords: 'A7 | D7 | A7 | . | D7 | . | A7 | . | E7 | D7 | A7 | E7',
  ),
];
