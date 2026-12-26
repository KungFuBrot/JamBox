/// A song as the app plays and shows it, no matter where it comes from.
///
/// Positions are counted in quarter notes from the beginning, repeats are written out.
library;

import 'dart:math' as math;

import 'chords.dart';
import 'shapes.dart';

/// How a note is played.
enum Way { hammer, slide, bend, vibrato, dead, palmMute, harmonic, letRing, tied, staccato, grace }

class TabNote {
  const TabNote(this.at, this.length, this.pitch, {this.string = -1, this.fret = -1, this.velocity = 0.75, this.ways = const {}, this.bend = 0});

  final double at, length;

  /// As in MIDI; for drums the number of the instrument.
  final int pitch;

  /// Index into the tuning of the track: 0 is the highest string. -1 if it is not known.
  final int string, fret;

  /// 0 to 1
  final double velocity;
  final Set<Way> ways;

  /// How far a bent note rises, in semitones.
  final double bend;

  bool has(Way way) => ways.contains(way);

  TabNote on(int string, int fret) => TabNote(at, length, pitch, string: string, fret: fret, velocity: velocity, ways: ways, bend: bend);
  TabNote lasting(double length) => TabNote(at, length, pitch, string: string, fret: fret, velocity: velocity, ways: ways, bend: bend);
}

/// A chord name above the staff.
class ChordMark {
  const ChordMark(this.at, this.name, {this.chord, this.shape});

  final double at;
  final String name;

  /// Null if the name could not be understood.
  final Chord? chord;
  final Shape? shape;
}

class Track {
  Track({required this.name, required this.notes, this.tuning = standardTuning, this.program = 25, this.drums = false, this.capo = 0, this.chords = const [], this.fretted = true});

  final String name;

  /// Sorted by their beginning.
  final List<TabNote> notes;

  /// Open strings, the highest first.
  final List<int> tuning;

  /// The instrument as in General MIDI, 0 to 127.
  final int program;
  final bool drums;
  final int capo;
  final List<ChordMark> chords;

  /// Whether strings and frets come from the file. Otherwise the app has chosen them.
  final bool fretted;

  bool get isBass => !drums && (program >= 32 && program < 40 || tuning.length <= 5 && tuning.last < 36);
  bool get isGuitar => !drums && program >= 24 && program < 32;
}

class Bar {
  const Bar(this.at, this.length, {this.beats = 4, this.unit = 4, this.section});

  final double at, length;

  /// Time signature: [beats] / [unit]
  final int beats, unit;

  /// "Refrain", "Solo" ...
  final String? section;

  double get end => at + length;
}

/// Turns positions in the song into seconds and back.
class Timeline {
  /// [points]: position and the second at which it is reached, both rising.
  Timeline(this.points) : assert(points.length > 1);

  /// From changes of the tempo: position and beats (quarters) per minute from there on.
  factory Timeline.ofTempos(List<(double, double)> tempos, double end) {
    final points = <(double, double)>[(0, 0)];
    var bpm = tempos.isEmpty ? 120.0 : tempos.first.$2;
    for (final (at, next) in tempos) {
      if (at > points.last.$1) points.add((at, points.last.$2 + (at - points.last.$1) * 60 / bpm));
      bpm = next;
    }
    final last = math.max(end, points.last.$1 + 1);
    points.add((last, points.last.$2 + (last - points.last.$1) * 60 / bpm));
    return Timeline(points);
  }

  final List<(double, double)> points;

  double secondsAt(double at) => _map(at, (p) => p.$1, (p) => p.$2);
  double positionAt(double seconds) => _map(seconds, (p) => p.$2, (p) => p.$1);

  /// Quarters per minute at a position.
  double tempoAt(double at) => 60 / math.max(1e-6, secondsAt(at + 0.5) - secondsAt(at - 0.5));

  double _map(double x, double Function((double, double)) from, double Function((double, double)) to) {
    var low = 0, high = points.length - 2;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (from(points[middle]) <= x) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    final a = points[low], b = points[low + 1], width = from(b) - from(a);
    return width <= 0 ? to(a) : to(a) + (x - from(a)) / width * (to(b) - to(a));
  }
}

class Score {
  Score({required this.title, this.artist = '', required this.bars, required this.tracks, required this.time});

  final String title, artist;
  final List<Bar> bars;
  final List<Track> tracks;
  final Timeline time;

  double get end => bars.isEmpty ? 0 : bars.last.end;
  double get seconds => time.secondsAt(end);

  int barAt(double position) {
    var low = 0, high = bars.length - 1;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (bars[middle].at <= position + 1e-6) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }
}
