/// How to grip a chord on the guitar.
library;

import 'dart:math' as math;

import 'chords.dart';

/// The open strings from the highest (string 1) to the lowest, as in MIDI: E4 B3 G3 D3 A2 E2.
const standardTuning = [64, 59, 55, 50, 45, 40];

/// A grip: for each string from the lowest to the highest the fret, 0 for open, -1 for not played.
/// This is the order in which grips are usually written, as in "x32010" for C.
class Shape {
  Shape(this.frets) : fingers = _fingers(frets);

  factory Shape.parse(String text) => Shape([for (final c in text.split(text.contains(' ') ? ' ' : '')) c == 'x' ? -1 : int.parse(c)]);

  final List<int> frets;

  /// Which finger (1 = index finger) presses each string, 0 for none.
  final List<int> fingers;

  Iterable<int> get _pressed => frets.where((f) => f > 0);
  int get lowest => _pressed.isEmpty ? 0 : _pressed.reduce(math.min);
  int get highest => _pressed.isEmpty ? 0 : _pressed.reduce(math.max);

  /// The first fret to draw: 1 for grips near the head of the guitar.
  int get base => highest <= 4 ? 1 : lowest;

  /// The fret on which one finger presses several strings, or null.
  int? get barre {
    final f = lowest;
    return [for (var i = 0; i < frets.length; i++) if (fingers[i] == 1 && frets[i] == f) i].length > 1 ? f : null;
  }

  /// The notes from the lowest to the highest string, null for strings not played.
  List<int?> pitches([List<int> tuning = standardTuning]) => [for (var i = 0; i < frets.length; i++) frets[i] < 0 ? null : tuning[tuning.length - 1 - i] + frets[i]];

  @override
  String toString() => [for (final f in frets) f < 0 ? 'x' : '$f'].join(frets.any((f) => f > 9) ? ' ' : '');

  @override
  bool operator ==(Object other) => other is Shape && '$other' == '$this';
  @override
  int get hashCode => '$this'.hashCode;

  static List<int> _fingers(List<int> frets) {
    final out = List.filled(frets.length, 0);
    final pressed = [for (var i = 0; i < frets.length; i++) if (frets[i] > 0) i];
    if (pressed.isEmpty) return out;
    final low = pressed.map((i) => frets[i]).reduce(math.min);
    final onLow = [for (final i in pressed) if (frets[i] == low) i];
    // One finger across the strings, if there are too few fingers otherwise and no open string lies below it.
    final across = onLow.length > 1 && pressed.length > 4 && ![for (var i = onLow.first; i <= onLow.last; i++) frets[i]].contains(0);
    var finger = 1;
    if (across) {
      for (final i in onLow) {
        out[i] = 1;
      }
      finger = 2;
    }
    final rest = [for (final i in pressed) if (out[i] == 0) i]..sort((a, b) => frets[a] != frets[b] ? frets[a] - frets[b] : a - b);
    for (final (n, i) in rest.indexed) {
      // A gap between the frets is a gap between the fingers, as far as there are enough of them.
      final reach = frets[i] - low + 1, left = 4 - (rest.length - n - 1);
      if (across && frets[i] > low) finger = math.max(finger, math.min(math.min(reach, left), 4));
      out[i] = math.min(finger++, 4);
    }
    return out;
  }
}

/// Grips everybody learns first. The rest is found by [shapesFor].
const _usual = {
  'C': 'x32010', 'D': 'xx0232', 'E': '022100', 'F': '133211', 'G': '320003', 'A': 'x02220', 'B': 'x24442', 'Bb': 'x13331', 'F#': '244322', 'C#': 'x46664', 'Ab': '466544', 'Eb': 'x68886', //
  'Cm': 'x35543', 'Dm': 'xx0231', 'Em': '022000', 'Fm': '133111', 'Gm': '355333', 'Am': 'x02210', 'Bm': 'x24432', 'F#m': '244222', 'C#m': 'x46654', 'G#m': '466444', 'Bbm': 'x13321', 'Ebm': 'x68876', //
  'C7': 'x32310', 'D7': 'xx0212', 'E7': '020100', 'F7': '131211', 'G7': '320001', 'A7': 'x02020', 'B7': 'x21202', //
  'Am7': 'x02010', 'Bm7': 'x24232', 'Dm7': 'xx0211', 'Em7': '022030', 'Gm7': '353333', 'F#m7': '242222', //
  'Cmaj7': 'x32000', 'Dmaj7': 'xx0222', 'Emaj7': '021100', 'Fmaj7': 'xx3210', 'Gmaj7': '320002', 'Amaj7': 'x02120', //
  'Csus2': 'x30033', 'Dsus2': 'xx0230', 'Asus2': 'x02200', 'Dsus4': 'xx0233', 'Esus4': '022200', 'Asus4': 'x02230', 'Gsus4': '330013', 'Csus4': 'x33011', //
  'Cadd9': 'x32030', 'Gadd9': '320203', 'E7#9': '076780', 'C9': 'x32330', 'Am6': 'x02212', 'Em6': '022020', 'E9': '020102', 'A9': 'x02423', //
  'Bdim': 'x2343x', 'Bm7b5': 'x2323x', 'Bdim7': 'x2313x', 'Eaug': '032110', 'Caug': 'x32110', 'Aaug': 'x03221', 'Gaug': '321003', //
};

final _usualShapes = {for (final e in _usual.entries) Chord.parse(e.key)!: Shape.parse(e.value)};

/// Grips for [chord], the most common first, then up the neck.
List<Shape> shapesFor(Chord chord, {List<int> tuning = standardTuning, int limit = 6}) {
  if (chord.type == ChordType.power && tuning == standardTuning) return _powerChords(chord.root);
  final found = <(double, Shape)>[];
  final notes = chord.notes.toSet(), bass = chord.bass ?? chord.root, strings = tuning.length;
  if (chord.bass != null) notes.add(bass);
  // With more than three notes, the fifth may be missing.
  final needed = {...notes};
  if (chord.type.steps.length > 3 && chord.type.steps.contains(7)) needed.remove((chord.root + 7) % 12);
  final least = math.min(strings, 4);

  for (var low = 1; low <= 12; low++) {
    final options = [
      for (var s = 0; s < strings; s++)
        [-1, for (final f in [0, for (var k = low; k < low + 4; k++) k]) if (notes.contains((tuning[strings - 1 - s] + f) % 12)) f],
    ];
    final frets = List.filled(strings, -1);
    void choose(int s) {
      if (s == strings) {
        final score = _rate(frets, low, tuning, needed, bass, least);
        if (score != null) found.add((score, Shape([...frets])));
        return;
      }
      for (final f in options[s]) {
        frets[s] = f;
        choose(s + 1);
      }
    }

    choose(0);
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  final usual = tuning == standardTuning ? _usualShapes[chord] : null;
  final out = <Shape>[?usual];
  for (final (_, shape) in found) {
    if (out.length >= limit) break;
    // Not the same place of the neck twice: neither the same grip with a string more or less.
    if (out.any((o) => _alike(o, shape))) continue;
    out.add(shape);
  }
  final first = out.isEmpty ? <Shape>[] : [out.first];
  return [...first, ...out.skip(1).toList()..sort((a, b) => (a.lowest + a.highest).compareTo(b.lowest + b.highest))];
}

/// Power chords are always the same three notes, on the lowest strings.
List<Shape> _powerChords(int root) {
  final e = (root - 4) % 12, a = (root - 9) % 12, d = (root - 2) % 12;
  return [
    Shape([e, e + 2, e + 2, -1, -1, -1]),
    Shape([-1, a, a + 2, a + 2, -1, -1]),
    Shape([-1, -1, d, d + 2, d + 3, -1]),
  ]..sort((x, y) => x.highest - y.highest);
}

bool _alike(Shape a, Shape b) {
  var different = 0;
  for (var i = 0; i < a.frets.length; i++) {
    if (a.frets[i] >= 0 && b.frets[i] >= 0 && a.frets[i] != b.frets[i]) different++;
  }
  return different < 2;
}

/// How hard a grip is and how thin it sounds; null if it is impossible or not this chord.
double? _rate(List<int> frets, int low, List<int> tuning, Set<int> needed, int bass, int least) {
  final n = frets.length;
  var first = -1, last = -1, count = 0, open = 0, pressed = 0, lowest = 99, highest = 0;
  for (var s = 0; s < n; s++) {
    final f = frets[s];
    if (f < 0) continue;
    if (first < 0) first = s;
    last = s;
    count++;
    if (f == 0) {
      open++;
    } else {
      pressed++;
      lowest = math.min(lowest, f);
      highest = math.max(highest, f);
    }
  }
  if (count < least || pressed == 0 && low > 1 || pressed > 0 && lowest != low) return null;
  if ((tuning[n - 1 - first] + frets[first]) % 12 != bass) return null;
  final sounding = {for (var s = 0; s < n; s++) if (frets[s] >= 0) (tuning[n - 1 - s] + frets[s]) % 12};
  if (!sounding.containsAll(needed)) return null;

  final shape = Shape([...frets]);
  final fingers = shape.fingers.where((f) => f > 0).toSet().length, single = [for (var s = 0; s < n; s++) if (frets[s] > 0 && !(shape.barre != null && shape.fingers[s] == 1)) s].length;
  if (single + (shape.barre != null ? 1 : 0) > 4) return null;
  var inner = 0;
  for (var s = first; s < last; s++) {
    if (frets[s] < 0) inner++;
  }
  // A silent string in the middle is hard to play; only large chords need it.
  if (inner > (needed.length > 3 ? 1 : 0)) return null;
  // Open strings under a hand up the neck are possible, but unusual.
  if (open > 0 && (lowest > 2 || highest > 4)) return null;
  return fingers * 0.5 + (shape.barre != null ? 1.2 : 0) + (highest - (pressed > 0 ? lowest : 0)) * 0.7 + (pressed > 0 ? lowest - 1 : 0) * 0.35 + inner * 2.5 + (n - 1 - last) * 1.3 + (n - count) * 0.6;
}

/// Which chord a grip is. The simplest names first.
List<Chord> namesFor(List<int?> pitches) {
  final sounding = [for (final p in pitches) ?p];
  if (sounding.isEmpty) return const [];
  final notes = {for (final p in sounding) p % 12}, bass = sounding.reduce(math.min) % 12;
  if (notes.length < 2) return const [];
  final found = <(int, Chord)>[];
  for (final root in notes) {
    for (final type in ChordType.values) {
      final own = {for (final s in type.steps) (root + s) % 12};
      if (!own.containsAll(notes)) continue;
      final missing = own.difference(notes);
      // Only the fifth of larger chords may be missing.
      if (missing.isNotEmpty && !(type.steps.length > 3 && missing.length == 1 && missing.single == (root + 7) % 12)) continue;
      found.add((type.index + (root == bass ? 0 : 30) + missing.length * 12, Chord(root, type, bass: root == bass ? null : bass)));
    }
  }
  found.sort((a, b) => a.$1 - b.$1);
  return [for (final (_, c) in found.take(4)) c];
}
