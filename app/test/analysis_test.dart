import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/analysis/note_model.dart';
import 'package:jambox/analysis/recording.dart';
import 'package:jambox/analysis/signal.dart';
import 'package:jambox/audio/drums.dart';
import 'package:jambox/audio/player.dart';
import 'package:jambox/audio/song_player.dart';
import 'package:jambox/audio/speaker.dart';
import 'package:jambox/music/accompany.dart';
import 'package:jambox/music/beat.dart';
import 'package:jambox/music/chords.dart';
import 'package:jambox/music/score.dart';

import 'kits.dart';

/// Lets the app play a song and returns the sound, as if it had been recorded.
Pcm _record(Score score, {Beat? beat}) {
  final speaker = SilentSpeaker(), player = SongPlayer(Stage(speaker))
    ..load(score)
    ..beat = beat
    ..begin();
  final frames = (score.seconds * soundRate).ceil(), out = Int16List(frames);
  for (var at = 0; at < frames; at += 1024) {
    final l = Float32List(1024), r = Float32List(1024);
    player.render(l, r, at);
    for (var i = 0; i < 1024 && at + i < frames; i++) {
      out[at + i] = ((l[i] + r[i]) * 14000).round().clamp(-32768, 32767);
    }
  }
  return Pcm(out, 1, soundRate);
}

Uint8List _model() => File('assets/notes.bin').readAsBytesSync();

void main() {
  setUpAll(openKits);

  test('the network calculates what the original calculates', () {
    // Two seconds of three sine waves; the numbers were calculated with nmp.onnx and onnxruntime.
    final window = Float32List.fromList([
      for (var i = 0; i < 43844; i++) 0.3 * math.sin(2 * math.pi * 220 * i / 22050) + 0.2 * math.sin(2 * math.pi * 440 * i / 22050) + (i > 22050 ? 0.3 * math.sin(2 * math.pi * 329.63 * i / 22050) : 0),
    ]);
    final (notes, onsets) = NoteModel(ByteData.sublistView(_model())).predict(window);
    double at(Float32List x, int frame, int pitch) => x[frame * 88 + pitch - 21];
    for (final (frame, pitch, note, onset) in _expected) {
      expect(at(notes, frame, pitch), closeTo(note, 1e-3), reason: 'note $pitch at $frame');
      expect(at(onsets, frame, pitch), closeTo(onset, 1e-3), reason: 'onset $pitch at $frame');
    }
  });

  test('beat, bars and chords of a band', () async {
    const names = ['G', 'D', 'Em', 'C', 'G', 'D', 'C', 'C', 'Am', 'Em', 'F', 'G', 'Am', 'Em', 'D', 'G'];
    final spans = [for (final (i, c) in names.indexed) Span(i * 4, i * 4 + 4, Chord.parse(c)!)], bars = [for (var i = 0; i < names.length; i++) Bar(i * 4, 4)];
    final song = Score(title: '', bars: bars, tracks: [accompany(spans, bars, style: Style.strum)], time: Timeline.ofTempos([(0, 108)], names.length * 4));
    final heard = await transcribe(_record(song, beat: grooves.first), single: false, model: _model, progress: (_) {}, stopped: () => false);
    expect(heard.bpm, closeTo(108, 1));
    expect(heard.notes, isNull);
    var right = 0;
    for (final (i, beat) in heard.beats.indexed) {
      final at = (beat * 108 / 60 + 0.3).floor() ~/ 4;
      if (at < names.length && '${heard.chords[i]}'.startsWith(names[at])) right++;
    }
    expect(right / heard.beats.length, greaterThan(0.85));
    // The ones are where they were played.
    final ones = [for (final b in heard.bars) heard.beats[b] * 108 / 60 / 4];
    expect(ones.where((x) => (x - x.round()).abs() < 0.06).length / ones.length, greaterThan(0.85));
  });

  test('single notes of one guitar', () async {
    final pitches = [40, 47, 52, 55, 59, 55, 52, 47, 45, 52, 57, 60, 64, 60, 57, 52];
    final notes = [for (final (i, p) in pitches.indexed) TabNote(i * 0.5, 0.5, p, string: 0, fret: 0)];
    final song = Score(title: '', bars: [const Bar(0, 4), const Bar(4, 4)], tracks: [Track(name: '', notes: notes)], time: Timeline.ofTempos([(0, 90)], 8));
    // The display holds things that cannot be sent to another isolate, such as this one. It must stay out of it.
    final port = ReceivePort(), steps = <double>[];
    addTearDown(port.close);
    final heard = await transcribe(
      _record(song),
      single: true,
      model: _model,
      progress: (v) => steps.add(v + port.hashCode * 0),
      stopped: () => port.hashCode < 0,
    );
    expect(steps.last, 1);
    expect(steps, orderedEquals([...steps]..sort()));
    var found = 0;
    for (final n in notes) {
      if (heard.notes!.any((h) => h.pitch == n.pitch && (h.start - n.at * 60 / 90).abs() < 0.06)) found++;
    }
    expect(found, greaterThanOrEqualTo(14));
    final score = heard.toScore(title: '', artist: '', style: Style.pick, capo: 0, grips: const {}, chordTrack: 'a', noteTrack: 'b');
    expect(score.tracks.length, 2);
    expect(score.tracks.first.notes.every((n) => n.fret >= 0 && n.fret < 13), isTrue);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('listening can be stopped', () {
    expect(() => transcribe(Pcm(Int16List(soundRate * 6), 1, soundRate), single: false, model: _model, progress: (_) {}, stopped: () => true), throwsA(isA<Cancelled>()));
  });

  test('changing the sample rate keeps the pitch', () {
    final sine = Float32List.fromList([for (var i = 0; i < 48000; i++) math.sin(2 * math.pi * 440 * i / 48000)]);
    final out = resample(sine, 48000, 22050);
    expect(out.length, 22050);
    for (var i = 2000; i < 20000; i += 501) {
      expect(out[i], closeTo(math.sin(2 * math.pi * 440 * i / 22050), 0.01));
    }
    final stereo = Pcm(Int16List.fromList([for (var i = 0; i < 48000; i++) ...[(sine[i] * 10000).round(), 0]]), 2, 48000).stereo(44100);
    expect((stereo.channels, stereo.frames), (2, 44100));
    expect(stereo.samples[2 * 10000], closeTo(10000 * math.sin(2 * math.pi * 440 * 10000 / 44100), 40));
  });
}

const _expected = <(int, int, double, double)>[
  (20, 57, 0.66477, 0.18373),
  (20, 64, 0.09977, 0.10328),
  (20, 69, 0.36332, 0.13129),
  (60, 57, 0.70675, 0.10614),
  (60, 64, 0.09637, 0.09297),
  (60, 69, 0.33499, 0.13357),
  (86, 57, 0.53556, 0.56178),
  (86, 64, 0.36932, 0.62488),
  (86, 69, 0.46174, 0.40294),
  (88, 57, 0.60523, 0.04214),
  (88, 64, 0.52344, 0.05048),
  (88, 69, 0.55782, 0.03608),
  (120, 57, 0.76769, 0.10981),
  (120, 64, 0.63576, 0.13118),
  (120, 69, 0.43604, 0.13912),
];
