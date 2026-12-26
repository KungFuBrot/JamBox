// Measures how well beats, chords and notes are recognised, against recordings whose solution is known.
//
//     dart compile exe tool/measure.dart -o measure.exe
//     measure.exe <folder> [notes] [part of a name]
//
// <folder>/truth/*.json holds the solutions: audio (WAV, relative to the folder), beats, down (first beats of bars),
// chords ([from, to, "C:maj"]) and notes ([from, to, pitch, string]). See docs/technical.md.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:jambox/analysis/beats.dart';
import 'package:jambox/analysis/harmony.dart';
import 'package:jambox/analysis/listen.dart';
import 'package:jambox/analysis/note_model.dart';
import 'package:jambox/analysis/signal.dart';
import 'package:jambox/audio/wav.dart';
import 'package:jambox/music/chords.dart';

Future<void> main(List<String> args) async {
  final folder = args.first, notes = args.contains('notes');
  final filter = args.skip(1).where((a) => a != 'notes').firstOrNull;
  final files = [
    for (final f in Directory('$folder/truth').listSync().whereType<File>())
      if ((filter == null || f.path.contains(filter)) && (!notes || !f.path.contains('Track'))) f.path,
  ]..sort();
  final results = List<List<double>?>.filled(files.length, null);
  final watch = Stopwatch()..start();
  var next = 0;
  Future<void> work() async {
    while (next < files.length) {
      final i = next++, path = files[i];
      final (line, values) = await Isolate.run(() => notes ? _notes(folder, path) : _song(folder, path));
      stdout.writeln('${path.split(RegExp(r'[/\\]')).last.padRight(32)} $line');
      results[i] = values;
    }
  }

  await Future.wait([for (var w = 0; w < 4; w++) work()]);
  final all = results.nonNulls.toList();
  for (var k = 0; k < all.first.length; k++) {
    final v = [for (final r in all) if (!r[k].isNaN) r[k]];
    stdout.write('${(v.fold(0.0, (a, b) => a + b) / v.length).toStringAsFixed(3)}  ');
  }
  stdout.writeln('mean, ${watch.elapsed.inSeconds} s');
}

List<double> _list(Object? x) => [for (final v in x! as List) (v as num).toDouble()];

(String, List<double>) _song(String folder, String path) {
  final truth = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
  final pcm = readWav(File('$folder/${truth['audio']}').readAsBytesSync())!;
  final attacks = _attacks(folder, path, pcm), chroma = _chroma(folder, path, pcm);
  final heard = hear(attacks, chroma, pcm.seconds), beats = heard.beats, chords = heard.chords;
  final real = _list(truth['beats']), down = _list(truth['down']);
  final realBpm = 60 * (real.length - 1) / (real.last - real.first);
  final inside = beats.where((b) => b > real.first - 0.1 && b < real.last + 0.1).toList();
  final beatF = _f(real, inside, 0.07);
  final downF = _f(down, [for (final i in heard.bars) if (beats[i] > real.first - 0.1 && beats[i] < real.last + 0.1) beats[i]], 0.1);

  // Share of the time with the right root and kind of chord.
  var right = 0, roots = 0, total = 0;
  for (var t = 0.05; t < pcm.seconds; t += 0.1) {
    final label = (truth['chords']! as List).cast<List>().where((c) => t >= c[0] && t < c[1]).firstOrNull?[2] as String?;
    if (label == null || label == 'X' || label == 'N') continue;
    total++;
    var i = beats.lastIndexWhere((b) => b <= t);
    if (i < 0) i = 0;
    final chord = chords.isEmpty ? null : chords[i], parts = label.split(':');
    if (chord == null || Chord.parse(parts[0])!.root != chord.root) continue;
    roots++;
    final minor = parts[1].startsWith('min') || parts[1].contains('dim');
    if (minor == chord.type.steps.contains(3)) right++;
  }
  if (Platform.environment['SHOW'] != null) {
    final names = [for (final c in chords) c?.toString() ?? '-'];
    stdout.writeln('found ${[for (var i = 0; i < names.length; i++) if (i == 0 || names[i] != names[i - 1]) '${beats[i].toStringAsFixed(1)} ${names[i]}'].join(', ')}');
    double off(double b) => [for (final r in real) b - r].reduce((x, y) => x.abs() < y.abs() ? x : y);
    stdout.writeln('beats off by ${[for (final b in beats) (off(b) * 100).round()].join(' ')}');
    stdout.writeln('real  ${[for (final c in (truth['chords']! as List).cast<List>()) '${(c[0] as num).toStringAsFixed(1)} ${c[2]}'].join(', ')}');
  }
  return (
    'bpm ${heard.bpm.toStringAsFixed(1).padLeft(5)} (${realBpm.toStringAsFixed(1)})  beats ${beatF.toStringAsFixed(2)}  bars ${downF.toStringAsFixed(2)}  chords ${(right / total).toStringAsFixed(2)}  roots ${(roots / total).toStringAsFixed(2)}  ${(beats.length / heard.bars.length).toStringAsFixed(1)} per bar  tuning ${chroma.tuning.toStringAsFixed(2)}',
    [beatF, downF, right / total, roots / total],
  );
}

/// The slow first steps are kept in `cache` inside the folder, if there is such a folder. Empty it after changing them.
Float32List _cached(String folder, String path, String kind, Float32List Function() make) {
  final file = File('$folder/cache/${path.split(RegExp(r'[/\\]')).last}.$kind');
  if (file.existsSync()) return Float32List.sublistView(file.readAsBytesSync());
  final made = make();
  if (file.parent.existsSync()) file.writeAsBytesSync(Uint8List.sublistView(made));
  return made;
}

Attacks _attacks(String folder, String path, Pcm pcm) {
  final both = _cached(folder, path, 'attacks', () {
    final a = Attacks.of(pcm.mono(beatRate));
    return Float32List.fromList([...a.all, ...a.low]);
  });
  final half = both.length ~/ 2;
  return Attacks(Float32List.sublistView(both, 0, half), Float32List.sublistView(both, half));
}

Chroma _chroma(String folder, String path, Pcm pcm) {
  final x = _cached(folder, path, 'chroma', () {
    final c = findChroma(pcm.mono(harmonyRate));
    return Float32List.fromList([c.tuning, ...c.treble, ...c.bass, ...c.loudness]);
  });
  final n = (x.length - 1) ~/ 25;
  return Chroma(Float32List.sublistView(x, 1, 1 + 12 * n), Float32List.sublistView(x, 1 + 12 * n, 1 + 24 * n), Float32List.sublistView(x, 1 + 24 * n), x[0]);
}

double _f(List<double> real, List<double> found, double tolerance) {
  var hits = 0;
  final used = <int>{};
  for (final r in real) {
    for (var i = 0; i < found.length; i++) {
      if (!used.contains(i) && (found[i] - r).abs() <= tolerance) {
        used.add(i);
        hits++;
        break;
      }
    }
  }
  return real.isEmpty || found.isEmpty ? 0 : 2 * hits / (real.length + found.length);
}

(String, List<double>) _notes(String folder, String path) {
  final truth = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
  final audio = readWav(File('$folder/${truth['audio']}').readAsBytesSync())!.mono(NoteMap.rate);
  final model = NoteModel(ByteData.sublistView(File('assets/notes.bin').readAsBytesSync()));
  final map = NoteMap(audio.length ~/ NoteMap.hop);
  final watch = Stopwatch()..start();
  final both = _cached(folder, path, 'notes', () {
    for (var s = 0; s < NoteModel.steps(audio.length); s++) {
      model.run(audio, map, s);
    }
    return Float32List.fromList([...map.notes, ...map.onsets]);
  });
  map.put(0, Float32List.sublistView(both, 0, map.notes.length), Float32List.sublistView(both, map.notes.length));
  final real = [for (final n in (truth['notes']! as List).cast<List>()) HeardNote((n[0] as num).toDouble(), (n[1] as num).toDouble(), n[2] as int, 1)];
  final parts = <String>[], values = <double>[];
  for (final (onset, frame, shortest, weaker) in [(0.6, 0.3, 8, 0.0), (0.6, 0.3, 8, 0.7), (0.6, 0.35, 8, 0.6), (0.6, 0.4, 8, 0.6), (0.6, 0.4, 8, 0.7)]) {
    final found = withoutGhosts(readNotes(map, onset: onset, frame: frame, shortest: shortest, lowest: 38, highest: 84), weaker: weaker);
    var hits = 0;
    final used = <int>{};
    for (final r in real) {
      for (var i = 0; i < found.length; i++) {
        if (!used.contains(i) && found[i].pitch == r.pitch && (found[i].start - r.start).abs() <= 0.05) {
          used.add(i);
          hits++;
          break;
        }
      }
    }
    final f = 2 * hits / math.max(1, real.length + found.length);
    parts.add('F ${f.toStringAsFixed(2)} (right ${(hits / math.max(1, found.length)).toStringAsFixed(2)}, found ${(hits / real.length).toStringAsFixed(2)})');
    values.add(f);
  }
  return ('${parts.join('  ')}  ${watch.elapsed.inSeconds} s', values);
}
