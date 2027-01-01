import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/analysis/recording.dart';
import 'package:jambox/music/accompany.dart';
import 'package:jambox/music/chords.dart';
import 'package:jambox/music/fretting.dart';
import 'package:jambox/music/lyrics.dart';
import 'package:jambox/music/score.dart';
import 'package:jambox/music/shapes.dart';
import 'package:jambox/music/starters.dart';

void main() {
  test('the grips everybody knows come first', () {
    const known = {'C': 'x32010', 'G': '320003', 'D': 'xx0232', 'A': 'x02220', 'E': '022100', 'F': '133211', 'Am': 'x02210', 'Em': '022000', 'Dm': 'xx0231', 'Bm': 'x24432', 'E7': '020100', 'A7': 'x02020'};
    for (final MapEntry(:key, :value) in known.entries) {
      expect('${shapesFor(Chord.parse(key)!).first}', value, reason: key);
    }
  });

  test('every chord has grips, and they contain the right notes', () {
    for (var root = 0; root < 12; root++) {
      for (final type in ChordType.values) {
        final chord = Chord(root, type), shapes = shapesFor(chord);
        expect(shapes, isNotEmpty, reason: '$chord');
        for (final s in shapes) {
          final sounding = [for (final p in s.pitches()) ?p];
          expect(sounding.map((p) => p % 12).toSet().difference(chord.notes.toSet()), isEmpty, reason: '$chord $s');
          expect(sounding.first % 12, root, reason: '$chord $s has its root in the bass');
          expect(s.fingers.reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(4));
          expect(s.highest - s.lowest, lessThanOrEqualTo(4), reason: '$chord $s');
        }
      }
    }
  });

  test('the usual grips written down are right', () {
    for (final root in [for (var i = 0; i < 12; i++) i]) {
      for (final type in ChordType.values) {
        final chord = Chord(root, type), first = shapesFor(chord).first;
        final notes = {for (final p in first.pitches()) if (p != null) p % 12};
        // Only the fifth may be missing.
        expect(chord.notes.toSet().difference(notes).difference({(root + 7) % 12}), isEmpty, reason: '$chord $first');
      }
    }
  });

  test('fingers', () {
    expect(Shape.parse('133211').fingers, [1, 3, 4, 2, 1, 1]);
    expect(Shape.parse('133211').barre, 1);
    expect(Shape.parse('xx0232').fingers, [0, 0, 0, 1, 3, 2]);
    expect(Shape.parse('x32010').barre, isNull);
  });

  test('grips are recognised', () {
    String name(String shape) => '${namesFor(Shape.parse(shape).pitches()).first}';
    expect(name('x32010'), 'C');
    expect(name('x02210'), 'Am');
    expect(name('020100'), 'E7');
    expect(name('200232'), 'D/F#');
    expect(name('xx0212'), 'D7');
    expect(name('022xxx'), 'E5');
    expect(namesFor(Shape.parse('xxxxx0').pitches()), isEmpty);
  });

  test('names of chords are read and written', () {
    for (final name in ['C', 'F#m', 'Bbmaj7', 'Ebm7b5', 'D/F#', 'Gsus4', 'A7', 'C#dim7', 'Em(maj7)']) {
      expect('${Chord.parse(name)}', name);
    }
    expect('${Chord.parse('Hm')}', 'Bm');
    expect(Chord.parse('Bb')!.name(const NoteNames(german: true)), 'B');
    expect(Chord.parse('B7')!.name(const NoteNames(german: true)), 'H7');
    for (final wrong in ['', 'Refrain', 'X', 'N.C.', 'C?']) {
      expect(Chord.parse(wrong), isNull, reason: wrong);
    }
  });

  test('frets for given notes are playable and near one another', () {
    final notes = [for (final (i, p) in [40, 43, 45, 47, 50, 52, 55, 57, 59, 62, 64, 67].indexed) TabNote(i * 0.5, 0.5, p)];
    final found = findFrets(notes);
    expect(found.length, notes.length);
    for (final n in found) {
      expect(standardTuning[n.string] + n.fret, n.pitch);
      expect(n.fret, lessThanOrEqualTo(4), reason: 'this scale fits into the first position');
    }
    // A chord: one note per string.
    final chord = findFrets([for (final p in [40, 47, 52, 56, 59, 64]) TabNote(0, 1, p)]);
    expect(chord.map((n) => n.string).toSet().length, 6);
    // Ten notes at once are too many, too deep ones move up.
    final many = findFrets([for (var p = 30; p < 70; p += 4) TabNote(0, 1, p)]);
    expect(many.length, lessThanOrEqualTo(6));
    expect(many.every((n) => n.fret >= 0), isTrue);
  });

  test('a capo makes barre chords easier', () {
    final best = bestCapo([for (final c in ['F', 'Bb', 'C', 'Dm']) Chord.parse(c)!]);
    expect(best.after, lessThan(best.before));
    final track = accompany([Span(0, 4, Chord.parse('F')!)], [const Bar(0, 4)], style: Style.once, capo: 1);
    expect(track.chords.single.name, 'E');
    expect(track.notes.map((n) => n.pitch % 12).toSet(), Chord.parse('F')!.notes.toSet());
  });

  test('strumming keeps the bass ringing through upstrokes and stops each string at the next stroke', () {
    final notes = accompany([Span(0, 4, Chord.parse('Em')!)], [const Bar(0, 4)], style: Style.strum).notes;
    List<(double, double)> strokes(int string) => [for (final n in notes) if (n.string == string) (n.at, n.length)];
    expect(strokes(5), [(0, 1), (1, 2), (3, 1)]);
    expect(strokes(0), [(0, 1), (1, 0.5), (1.5, 1), (2.5, 0.5), (3, 0.5), (3.5, 0.5)]);
  });

  test('picked notes can ring for two beats, but neither style crosses a chord change', () {
    final spans = [Span(0, 2.25, Chord.parse('Em')!), Span(2.25, 4, Chord.parse('D')!)];
    for (final style in [Style.pick, Style.strum]) {
      final notes = accompany(spans, [const Bar(0, 4)], style: style).notes;
      if (style == Style.pick) expect(notes.first.length, 2);
      for (final note in notes) {
        expect(note.length, greaterThan(0));
        expect(note.at + note.length, lessThanOrEqualTo(note.at < 2.25 ? 2.25 : 4.0));
      }
    }
  });

  test('the starters are complete and end with their last bar', () {
    for (final s in starters) {
      final score = s.score(german: true);
      expect(score.bars.last.end, closeTo(s.pickup + s.chords.split('|').length * s.beats, 1e-9));
      for (final t in score.tracks) {
        expect(t.notes, isNotEmpty);
        expect(t.notes.map((n) => n.at + n.length).reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(score.end + 1e-6), reason: '${s.id} ${t.name}');
      }
      if (s.melody.isNotEmpty) {
        final m = score.tracks.first.notes.last;
        expect(m.at + m.length, closeTo(score.end, 1e-6), reason: '${s.id}: the melody fills all bars');
      }
    }
  });

  test('words with and without times', () {
    final timed = Lyrics.parse('[ti:Test]\n[00:01.50] eins\n[00:04.00][00:10.00] zwei\n');
    expect(timed.lines, ['eins', 'zwei', 'zwei']);
    expect(timed.times, [1.5, 4, 10]);
    expect(timed.lineAt(5, 20), 1);
    expect(timed.lineAt(0, 20), 0);
    final plain = Lyrics.parse('a\nb\nc\nd');
    expect(plain.times, isNull);
    expect(plain.lineAt(11, 20), 2);
    expect(Lyrics.parse('  \n').isEmpty, isTrue);
  });

  group('corrections of what was heard', () {
    Transcript make() => Transcript(
      seconds: 8.2,
      tuning: 0,
      beats: [for (var i = 0; i < 16; i++) i * 0.5],
      bars: [0, 4, 8, 12],
      chords: [for (final c in ['C', 'G', 'Am', 'F']) for (var i = 0; i < 4; i++) Chord.parse(c)],
    );

    test('twice and half as fast', () {
      final t = make()..twiceAsFast();
      expect(t.beats.length, 32);
      expect(t.chords.length, 32);
      expect(t.bars, [0, 4, 8, 12, 16, 20, 24, 28]);
      expect(t.bpm, closeTo(240, 1));
      t.halfAsFast();
      expect(t.beats.length, 16);
      expect(t.bars, [0, 4, 8, 12]);
      expect('${t.chords[5]}', 'G');
    });

    test('bars later, and with three beats', () {
      final t = make()..shiftBars();
      expect(t.bars, [1, 5, 9, 13]);
      for (var i = 0; i < 3; i++) {
        t.shiftBars();
      }
      expect(t.bars.first, lessThan(4));
      t.setPerBar(3);
      expect(t.bars[1] - t.bars[0], 3);
    });

    test('nothing is lost when stored', () {
      final again = Transcript.fromJson(make().toJson());
      expect(again.toJson(), make().toJson());
      final score = again.toScore(title: 'T', artist: '', style: Style.strum, capo: 0, grips: const {}, chordTrack: 'B', noteTrack: 'N');
      expect(score.bars.length, 4);
      expect(score.tracks.single.chords.map((c) => c.name), ['C', 'G', 'Am', 'F']);
      expect(score.time.secondsAt(4), closeTo(2, 1e-6));
    });
  });
}
