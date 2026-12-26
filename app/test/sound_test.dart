import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/analysis/signal.dart';
import 'package:jambox/audio/beat_player.dart';
import 'package:jambox/audio/drums.dart';
import 'package:jambox/audio/player.dart';
import 'package:jambox/audio/song_player.dart';
import 'package:jambox/audio/speaker.dart';
import 'package:jambox/audio/stretch.dart';
import 'package:jambox/audio/strings.dart';
import 'package:jambox/audio/wav.dart';
import 'package:jambox/music/accompany.dart';
import 'package:jambox/music/beat.dart';
import 'package:jambox/music/chords.dart';
import 'package:jambox/music/score.dart';

/// The frequency of a steady sound, from the distance after which it repeats.
double pitchOf(List<double> x, int from, {double low = 60, double high = 1500}) {
  double alike(int lag) {
    var dot = 0.0, a = 1e-12, b = 1e-12;
    for (var i = from; i < from + 4096; i++) {
      dot += x[i] * x[i + lag];
      a += x[i] * x[i];
      b += x[i + lag] * x[i + lag];
    }
    return dot / math.sqrt(a * b);
  }

  final values = {for (var lag = (soundRate / high).floor(); lag <= soundRate / low; lag++) lag: alike(lag)};
  final top = values.values.reduce(math.max);
  final lag = values.keys.firstWhere((l) => values[l]! > top * 0.97 && values[l]! >= (values[l + 1] ?? -1));
  final a = values[lag - 1] ?? 0, b = values[lag]!, c = values[lag + 1] ?? 0;
  return soundRate / (lag + 0.5 * (a - c) / (a - 2 * b + c));
}

Score _song() {
  final spans = [
    for (final (i, c) in ['G', 'D', 'Em', 'C'].indexed) Span(i * 4, i * 4 + 4, Chord.parse(c)!),
  ];
  final bars = [for (var i = 0; i < 4; i++) Bar(i * 4, 4)];
  return Score(title: 'Test', bars: bars, tracks: [accompany(spans, bars, style: Style.pick)], time: Timeline.ofTempos([(0, 120)], 16));
}

/// Lets a player calculate without a clock: everything written counts as heard.
({Float32List left, List<double> positions}) _run(SongPlayer player, SilentSpeaker speaker, double seconds) {
  player.begin();
  final out = Float32List((seconds * soundRate).round()), positions = <double>[];
  for (var at = 0; at + 512 <= out.length; at += 512) {
    final l = Float32List(512), r = Float32List(512);
    player.render(l, r, at);
    out.setAll(at, l);
    player.update((at + 512).toDouble());
    positions.add(player.position.value);
  }
  return (left: out, positions: positions);
}

void main() {
  test('strings sound at the right pitch', () {
    for (final midi in [40, 45, 50, 55, 59, 64, 76, 88]) {
      final voice = StringVoice(1, 0, Tone.steel, midi.toDouble(), 0.8, frames: soundRate), out = Float64List(soundRate);
      voice.render(out, 0, out.length);
      final wanted = 440 * math.pow(2, (midi - 69) / 12);
      final cents = 1200 * math.log(pitchOf(out, 6000) / wanted) / math.ln2;
      expect(cents.abs(), lessThan(6), reason: 'note $midi is off by $cents cents');
    }
  });

  test('all drums of all kits make a sound that ends and does not crack', () {
    for (final kit in Kit.values) {
      for (final drum in Drum.values) {
        final sound = kit.sound(drum), top = sound.fold(0.0, (a, v) => math.max(a, v.abs()));
        expect(top, inInclusiveRange(0.2, 1), reason: '$kit $drum');
        expect(sound.last.abs(), lessThan(0.01), reason: '$kit $drum');
        expect(sound.every((v) => v.isFinite), isTrue);
      }
    }
  });

  test('slower or faster playing keeps the pitch and takes as long as it should', () {
    final tone = Int16List.fromList([for (var i = 0; i < soundRate * 4; i++) (12000 * math.sin(2 * math.pi * 220 * i / soundRate)).round()]);
    for (final speed in [0.5, 0.8, 1.0, 1.3]) {
      final stretcher = Stretcher(Pcm(tone, 1, soundRate))..seek(0);
      final n = (soundRate * 3.5 / speed).round(), left = Float64List(n), right = Float64List(n);
      for (var at = 0; at < n; at += 512) {
        stretcher.render(left, right, at, math.min(n, at + 512), speed, 1);
      }
      expect(pitchOf(left, soundRate), closeTo(220, 1), reason: 'speed $speed');
      final quiet = left.sublist(soundRate).where((v) => v.abs() > 0.3).length / (n - soundRate);
      expect(quiet, greaterThan(0.2), reason: 'no holes at speed $speed');
    }
    // At its own speed, nothing is changed.
    final same = Stretcher(Pcm(tone, 1, soundRate))..seek(0);
    final left = Float64List(20000), right = Float64List(20000);
    same.render(left, right, 0, 20000, 1, 1);
    for (var i = 5000; i < 20000; i += 777) {
      expect(left[i], closeTo(tone[i] / 32768, 1e-6));
    }
  });

  test('a song moves on with the speed that was chosen, and repeats a part', () {
    final speaker = SilentSpeaker(), player = SongPlayer(Stage(speaker))..load(_song());
    // 120 beats per minute: two per second.
    expect(_run(player, speaker, 2).positions.last, closeTo(4, 0.06));
    player
      ..position.value = 0
      ..speed = 0.5;
    expect(_run(player, speaker, 2).positions.last, closeTo(2, 0.06));
    player
      ..speed = 1
      ..loop = (4, 8);
    final positions = _run(player, speaker, 5).positions;
    expect(positions.reduce(math.min), greaterThanOrEqualTo(3.99));
    expect(positions.reduce(math.max), lessThanOrEqualTo(8.05));
    // Five seconds are ten beats: two and a half times through the four.
    expect(positions.last, closeTo(6, 0.1));
  });

  test('the song is neither silent nor distorted', () {
    final speaker = SilentSpeaker(), player = SongPlayer(Stage(speaker))
      ..load(_song())
      ..clickVolume = 1
      ..beat = grooves.first;
    final sound = _run(player, speaker, 6).left;
    final top = sound.fold(0.0, (a, v) => math.max(a, v.abs()));
    expect(top, inInclusiveRange(0.25, 1));
    if (Platform.environment['WAV'] case final folder?) {
      File('$folder/song.wav').writeAsBytesSync(writeWav(Pcm(Int16List.fromList([for (final v in sound) (v * 32767).round()]), 1, soundRate)));
    }
  });

  test('counting in delays the song by one bar', () {
    final speaker = SilentSpeaker(), player = SongPlayer(Stage(speaker))
      ..load(_song())
      ..countIn = true;
    expect(_run(player, speaker, 3).positions.last, closeTo(2, 0.1));
  });

  test('a beat is as long as its bars, and steps come on time', () {
    final speaker = SilentSpeaker(), player = BeatPlayer(Stage(speaker))..beat = grooves.first.copy();
    player.beat.bpm = 120;
    final sound = player.toSound(2);
    expect(sound.length / 2 / soundRate, closeTo(4, 0.01));
    player.begin();
    final steps = <int>[];
    for (var at = 0; at < soundRate * 2; at += 512) {
      player
        ..render(Float32List(512), Float32List(512), at)
        ..update(at.toDouble());
      final now = player.now.value;
      if (now != null && (steps.isEmpty || steps.last != now.step)) steps.add(now.step);
    }
    expect(steps, [for (var i = 0; i < 16; i++) i]);
    if (Platform.environment['WAV'] case final folder?) {
      for (final g in grooves) {
        final x = (BeatPlayer(Stage(speaker))
              ..beat = g
              ..wholeChain = true)
            .toSound(1);
        File('$folder/beat_${g.name}.wav').writeAsBytesSync(writeWav(Pcm(Int16List.fromList([for (final v in x) (v * 32767).round()]), 2, soundRate)));
      }
    }
  });

  test('beats survive being stored', () {
    for (final g in grooves) {
      expect(Beat.fromJson(g.toJson()).toJson(), g.toJson());
      expect(g.patterns.first.isEmpty, isFalse);
    }
    final p = grooves.first.patterns.first;
    expect(p.withPerBeat(3).steps[Drum.kick]!.where((h) => h != Hit.none).length, 3);
    expect(p.withBars(2).steps[Drum.snare]!.where((h) => h != Hit.none).length, 4);
  });

  test('WAV files can be written and read again', () {
    final sound = Pcm(Int16List.fromList([for (var i = 0; i < 2000; i++) (i * 37) % 30000 - 15000]), 2, 44100), again = readWav(writeWav(sound))!;
    expect(again.samples, sound.samples);
    expect((again.channels, again.rate), (2, 44100));
    expect(readWav(Uint8List(100)), isNull);
  });
}
