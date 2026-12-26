/// Notes and chords: their names and what they consist of.
library;

const _sharps = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
const _flats = ['C', 'Db', 'D', 'Eb', 'E', 'F', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B'];

/// Names of the twelve notes. In German books B is called H, and Bb is called B.
class NoteNames {
  const NoteNames({this.german = false});

  final bool german;

  String call(int note, {bool flat = false}) {
    final name = (flat ? _flats : _sharps)[note % 12];
    if (!german) return name;
    return switch (name) { 'B' => 'H', 'Bb' => 'B', _ => name };
  }

  /// With the octave, as in "E2" for the lowest string of a guitar.
  String pitch(int midi) => '${call(midi)}${midi ~/ 12 - 1}';
}

enum ChordType {
  major('', [0, 4, 7], 'Dur', 'Major'),
  minor('m', [0, 3, 7], 'Moll', 'Minor'),
  seventh('7', [0, 4, 7, 10], 'Dominantseptakkord', 'Dominant seventh'),
  minorSeventh('m7', [0, 3, 7, 10], 'Moll mit kleiner Septime', 'Minor seventh'),
  majorSeventh('maj7', [0, 4, 7, 11], 'Dur mit großer Septime', 'Major seventh'),
  sus4('sus4', [0, 5, 7], 'Quarte statt Terz', 'Fourth instead of third'),
  sus2('sus2', [0, 2, 7], 'Sekunde statt Terz', 'Second instead of third'),
  power('5', [0, 7], 'Powerchord, ohne Terz', 'Power chord, no third'),
  add9('add9', [0, 4, 7, 2], 'Dur mit None', 'Major with ninth'),
  sixth('6', [0, 4, 7, 9], 'Dur mit Sexte', 'Major sixth'),
  minorSixth('m6', [0, 3, 7, 9], 'Moll mit Sexte', 'Minor sixth'),
  ninth('9', [0, 4, 7, 10, 2], 'Septakkord mit None', 'Dominant ninth'),
  minorNinth('m9', [0, 3, 7, 10, 2], 'Moll 7 mit None', 'Minor ninth'),
  majorNinth('maj9', [0, 4, 7, 11, 2], 'Dur, große Septime und None', 'Major ninth'),
  seventhSus4('7sus4', [0, 5, 7, 10], 'Septakkord mit Quarte', 'Seventh with fourth'),
  sharpNinth('7#9', [0, 4, 7, 10, 3], 'Septakkord mit übermäßiger None', 'Seventh sharp ninth'),
  flatNinth('7b9', [0, 4, 7, 10, 1], 'Septakkord mit kleiner None', 'Seventh flat ninth'),
  thirteenth('13', [0, 4, 7, 10, 9], 'Septakkord mit Tredezime', 'Dominant thirteenth'),
  diminished('dim', [0, 3, 6], 'Vermindert', 'Diminished'),
  diminishedSeventh('dim7', [0, 3, 6, 9], 'Vermindert mit Septime', 'Diminished seventh'),
  halfDiminished('m7b5', [0, 3, 6, 10], 'Halbvermindert', 'Half diminished'),
  augmented('aug', [0, 4, 8], 'Übermäßig', 'Augmented'),
  minorMajorSeventh('m(maj7)', [0, 3, 7, 11], 'Moll mit großer Septime', 'Minor major seventh');

  const ChordType(this.suffix, this.steps, this.de, this.en);

  final String suffix, de, en;

  /// Semitones above the root.
  final List<int> steps;
}

class Chord {
  const Chord(this.root, this.type, {this.bass});

  /// 0 = C ... 11 = B
  final int root;
  final ChordType type;

  /// The lowest note, if it is not the root, as in "D/F#".
  final int? bass;

  List<int> get notes => [for (final s in type.steps) (root + s) % 12];

  Chord transposed(int semitones) => Chord((root + semitones) % 12, type, bass: bass == null ? null : (bass! + semitones) % 12);

  /// Keys such as F and Bb are written with flats.
  bool get _flat => switch (type) {
    ChordType.minor || ChordType.minorSeventh || ChordType.minorSixth || ChordType.minorNinth || ChordType.minorMajorSeventh => const {0, 2, 5, 7, 10, 3}.contains(root),
    ChordType.diminished || ChordType.diminishedSeventh || ChordType.halfDiminished => const {3, 10}.contains(root),
    _ => const {5, 10, 3, 8, 1}.contains(root),
  };

  String name(NoteNames names, {bool? flat}) {
    final f = flat ?? _flat;
    return '${names(root, flat: f)}${type.suffix}${bass == null || bass == root ? '' : '/${names(bass!, flat: f)}'}';
  }

  @override
  bool operator ==(Object other) => other is Chord && other.root == root && other.type == type && other.bass == bass;
  @override
  int get hashCode => Object.hash(root, type, bass);
  @override
  String toString() => name(const NoteNames());

  /// Reads names such as "Am7", "F#m", "Bbmaj7/D". Null if it is none.
  static Chord? parse(String text) {
    final match = RegExp(r'^\s*([A-Ha-h])([#b♯♭]?)([^/\s]*)(?:/([A-Ha-h])([#b♯♭]?))?\s*$').firstMatch(text);
    if (match == null) return null;
    int note(String letter, String sign) {
      final base = const {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11, 'H': 11}[letter.toUpperCase()]!;
      return (base + (sign == '#' || sign == '♯' ? 1 : (sign.isEmpty ? 0 : 11))) % 12;
    }

    final type = _typeOf(match[3]!);
    if (type == null) return null;
    return Chord(note(match[1]!, match[2]!), type, bass: match[4] == null ? null : note(match[4]!, match[5]!));
  }

  static ChordType? _typeOf(String text) {
    final s = text.replaceAll('♯', '#').replaceAll('♭', 'b').replaceAll(RegExp('[()]'), '');
    for (final t in ChordType.values) {
      if (t.suffix.replaceAll(RegExp('[()]'), '') == s) return t;
    }
    return switch (s) {
      'M' || 'maj' || 'major' => ChordType.major,
      'min' || '-' || 'mi' || 'minor' => ChordType.minor,
      'min7' || '-7' || 'mi7' => ChordType.minorSeventh,
      'M7' || 'Maj7' || 'ma7' || 'j7' || '7M' || '7maj' => ChordType.majorSeventh,
      'sus' || '4' => ChordType.sus4,
      '2' => ChordType.sus2,
      '9add' || 'add2' => ChordType.add9,
      'o' || '°' || 'mb5' => ChordType.diminished,
      'o7' || '°7' => ChordType.diminishedSeventh,
      'ø' || 'ø7' || 'min7b5' || '-7b5' => ChordType.halfDiminished,
      '+' || '#5' => ChordType.augmented,
      'M9' => ChordType.majorNinth,
      'min9' || '-9' => ChordType.minorNinth,
      'min6' || '-6' => ChordType.minorSixth,
      'mM7' || 'mmaj7' || 'm7M' => ChordType.minorMajorSeventh,
      '7sus' || '9sus4' || '11' => ChordType.seventhSus4,
      _ => null,
    };
  }
}
