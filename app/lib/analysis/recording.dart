/// From a recording to a song the app can play and show.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../music/accompany.dart';
import '../music/chords.dart';
import '../music/fretting.dart';
import '../music/score.dart';
import 'beats.dart';
import 'harmony.dart';
import 'listen.dart';
import 'note_model.dart';
import 'signal.dart';

/// Everything that was found out about a recording. The user can correct it.
class Transcript {
  Transcript({required this.seconds, required this.tuning, required this.beats, required this.bars, required this.chords, this.notes});

  final double seconds, tuning;

  /// Times of the beats, and which of them begin a bar.
  List<double> beats;
  List<int> bars;

  /// One per beat.
  List<Chord?> chords;

  /// Single notes, only for recordings of one guitar.
  final List<HeardNote>? notes;

  double get bpm => beats.length < 2 ? 0 : 60 * (beats.length - 1) / (beats.last - beats.first);

  Transcript copy() => Transcript(seconds: seconds, tuning: tuning, beats: [...beats], bars: [...bars], chords: [...chords], notes: notes);

  /// Counts twice as fast: a beat between every two.
  void twiceAsFast() {
    final old = beats, last = old.length - 1;
    beats = [for (var i = 0; i <= last; i++) ...[old[i], i < last ? (old[i] + old[i + 1]) / 2 : old[i] + (old[i] - old[i - 1]) / 2]];
    chords = [for (final c in chords) ...[c, c]];
    final starts = <int>{for (final b in bars) 2 * b};
    // Bars of four beats stay bars of four beats.
    for (final (i, b) in bars.indexed) {
      final next = i + 1 < bars.length ? bars[i + 1] : last + 1;
      if (next - b >= 4) starts.add(2 * b + (next - b));
    }
    bars = starts.toList()..sort();
  }

  /// Counts half as fast: every second beat is left out.
  void halfAsFast() {
    final first = bars.isEmpty ? 0 : bars.first % 2;
    final kept = [for (var i = first; i < beats.length; i += 2) i];
    final starts = <int>[];
    for (final (n, i) in kept.indexed) {
      if (bars.contains(i) && (starts.isEmpty || n - starts.last >= 4)) starts.add(n);
    }
    chords = [for (final i in kept) chords[i]];
    beats = [for (final i in kept) beats[i]];
    bars = starts;
  }

  /// All bars begin one beat later.
  void shiftBars() {
    final length = bars.length > 1 ? bars[1] - bars[0] : 4;
    bars = [for (final b in bars) b + 1]..removeWhere((b) => b >= beats.length);
    if (bars.isNotEmpty && bars.first >= length) bars.insert(0, bars.first - length);
  }

  /// All bars get this many beats.
  void setPerBar(int count) {
    final first = bars.isEmpty ? 0 : bars.first % count;
    bars = [for (var b = first; b < beats.length; b += count) b];
  }

  Map<String, Object?> toJson() => {
    'seconds': seconds,
    'tuning': _short(tuning),
    'beats': [for (final b in beats) _short(b)],
    'bars': bars,
    'chords': [for (final c in chords) c?.toString() ?? ''],
    if (notes != null) 'notes': [for (final n in notes!) [_short(n.start), _short(n.end), n.pitch, _short(n.strength)]],
  };

  static double _short(double v) => (v * 1000).roundToDouble() / 1000;

  factory Transcript.fromJson(Map<String, Object?> json) {
    List<Object?> list(String key) => json[key] is List ? json[key]! as List<Object?> : const [];
    final beats = [for (final b in list('beats')) (b! as num).toDouble()], chords = list('chords');
    return Transcript(
      seconds: (json['seconds']! as num).toDouble(),
      tuning: (json['tuning'] as num?)?.toDouble() ?? 0,
      beats: beats,
      bars: [for (final b in list('bars')) (b! as num).toInt()]..removeWhere((b) => b < 0 || b >= beats.length),
      chords: [for (var i = 0; i < beats.length; i++) i < chords.length ? Chord.parse('${chords[i]}') : null],
      notes: json['notes'] == null ? null : [for (final n in list('notes').cast<List<Object?>>()) HeardNote((n[0]! as num).toDouble(), (n[1]! as num).toDouble(), (n[2]! as num).toInt(), (n[3]! as num).toDouble())],
    );
  }

  /// Which chord lasts how long, in beats.
  List<Span> get spans {
    final out = <Span>[];
    for (var i = 0; i < chords.length;) {
      var k = i + 1;
      while (k < chords.length && chords[k] == chords[i]) {
        k++;
      }
      final chord = chords[i];
      if (chord != null) out.add(Span(i.toDouble(), k.toDouble(), chord));
      i = k;
    }
    return out;
  }

  /// The song as tablature. [title] and the rest are what the user has chosen.
  Score toScore({required String title, required String artist, required Style style, required int capo, required Map<String, String> grips, required String chordTrack, required String noteTrack}) {
    final n = beats.length;
    final starts = [if (bars.isEmpty || bars.first > 0) 0, ...bars];
    final list = [
      for (final (i, b) in starts.indexed)
        if (i + 1 < starts.length ? starts[i + 1] : n case final end) Bar(b.toDouble(), (end - b).toDouble(), beats: end - b),
    ];
    final step = n > 1 ? beats[n - 1] - beats[n - 2] : 0.5;
    final time = Timeline([for (var i = 0; i < n; i++) (i.toDouble(), beats[i]), (n.toDouble(), math.max(seconds, n > 0 ? beats.last + step * 0.5 : 1))]);
    return Score(
      title: title,
      artist: artist,
      bars: list,
      tracks: [
        if (notes != null) Track(name: noteTrack, notes: findFrets(_onGrid(notes!, time, n), capo: capo), capo: capo, chords: accompany(spans, list, style: Style.once, capo: capo, grips: grips).chords, fretted: false),
        accompany(spans, list, style: style, capo: capo, grips: grips, name: chordTrack),
      ],
      time: time,
    );
  }

  /// The heard notes where they were probably meant to be: on sixteenths, or on triplets if a whole beat fits better.
  static List<TabNote> _onGrid(List<HeardNote> notes, Timeline time, int beats) {
    final byBeat = <int, List<double>>{};
    for (final n in notes) {
      final at = time.positionAt(n.start);
      byBeat.putIfAbsent((at + 0.12).floor(), () => []).add(at);
    }
    double miss(List<double> all, int parts) => all.fold(0.0, (a, x) => a + (x * parts - (x * parts).round()).abs() / parts);
    final triplet = {for (final e in byBeat.entries) if (e.value.length > 1 && miss(e.value, 3) < miss(e.value, 4) * 0.6) e.key};
    final out = <TabNote>[], seen = <(int, double)>{};
    for (final n in notes) {
      final raw = time.positionAt(n.start), parts = triplet.contains((raw + 0.12).floor()) ? 3 : 4;
      final at = math.max(0.0, (raw * parts).round() / parts);
      if (at >= beats || !seen.add((n.pitch, at))) continue;
      final end = (time.positionAt(n.end) * parts).round() / parts;
      out.add(TabNote(at, math.max(1 / parts, end - at), n.pitch, velocity: (0.35 + n.strength * 0.8).clamp(0.3, 1)));
    }
    return out..sort((a, b) => a.at != b.at ? a.at.compareTo(b.at) : b.pitch - a.pitch);
  }
}

/// Runs next to the display on phones. Browsers cannot do that, so there it only lets the display breathe before.
Future<T> _aside<T>(T Function() work) => kIsWeb ? Future.delayed(const Duration(milliseconds: 5), work) : Isolate.run(work);

// What is sent to another isolate takes everything along that its surroundings hold on to, in the end the whole
// display, and that fails. So these stand on their own and hold nothing but what they need.
Future<Float32List> _mono(Pcm sound) => _aside(() => sound.mono(beatRate));
Future<Attacks> _attacks(Float32List audio) => _aside(() => Attacks.of(audio));
Future<Chroma> _chroma(Float32List audio) => _aside(() => findChroma(resample(audio, beatRate, harmonyRate)));
Future<Heard> _hear(Attacks attacks, Chroma chroma, double seconds) => _aside(() => hear(attacks, chroma, seconds));
Future<(Float32List, Float32List)> _notes(Uint8List weights, Float32List audio, int offset, int steps) => _aside(() => _listen(weights, audio, offset, steps));

/// Listens to a whole recording. [single]: only one guitar plays, so look for single notes, too; this takes longer.
/// [progress] gets values from 0 to 1. [stopped] is asked now and then.
Future<Transcript> transcribe(Pcm sound, {required bool single, required Uint8List Function() model, required void Function(double) progress, required bool Function() stopped}) async {
  void check() {
    if (stopped()) throw const Cancelled();
  }

  final share = single ? 0.25 : 0.9;
  progress(0.02);
  final audio = await _mono(sound);
  check();
  progress(share * 0.2);
  final attacks = _attacks(audio);
  final chroma = _chroma(audio);
  final a = await attacks;
  progress(share * 0.55);
  final c = await chroma;
  check();
  progress(share);
  final seconds = sound.seconds, heard = await _hear(a, c, seconds);
  check();

  List<HeardNote>? notes;
  if (single) {
    final weights = model(), map = NoteMap(audio.length ~/ NoteMap.hop), steps = NoteModel.steps(audio.length);
    var next = 0, done = 0;
    final size = kIsWeb ? 1 : 4;
    Future<void> work() async {
      while (next < steps) {
        check();
        final from = next, to = next = math.min(steps, from + size);
        // Only this part of the recording has to be handed over.
        final margin = 16 * NoteMap.hop, first = from * NoteModel.stepSize, last = to * NoteModel.stepSize;
        final a = math.max(0, first - margin), part = Float32List.fromList(Float32List.sublistView(audio, a, math.min(audio.length, last + margin + 4096)));
        final (n, o) = await _notes(weights, part, first - a, to - from);
        map.put(from * NoteModel.framesPerStep, n, o);
        done += to - from;
        progress(share + (1 - share) * 0.97 * done / steps);
      }
    }

    await Future.wait([for (var i = 0; i < (kIsWeb ? 1 : 4); i++) work()]);
    check();
    notes = withoutGhosts(readNotes(map, onset: 0.6, frame: 0.4, shortest: 8, lowest: 38, highest: 84));
  }
  progress(1);
  return Transcript(seconds: seconds, tuning: c.tuning.abs() < 0.03 ? 0 : c.tuning, beats: heard.beats, bars: heard.bars, chords: heard.chords, notes: notes);
}

(Float32List, Float32List) _listen(Uint8List weights, Float32List audio, int offset, int steps) {
  final model = _model ??= NoteModel(ByteData.sublistView(weights));
  final map = NoteMap(steps * NoteModel.framesPerStep);
  for (var s = 0; s < steps; s++) {
    model.run(audio, map, s, offset: offset);
  }
  return (map.notes, map.onsets);
}

NoteModel? _model;

class Cancelled implements Exception {
  const Cancelled();
}
