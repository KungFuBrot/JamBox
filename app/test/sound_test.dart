import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/analysis/signal.dart';
import 'package:jambox/audio/bass.dart';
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
import 'package:jambox/music/techno.dart';

import 'kits.dart';
import 'pitch.dart';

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
  setUpAll(openKits);

  test('strings sound at the right pitch', () {
    for (final midi in [40, 45, 50, 55, 59, 64, 76, 88]) {
      final voice = StringVoice(1, 0, Tone.steel, midi.toDouble(), 0.8, frames: soundRate), out = Float64List(soundRate);
      voice.render(out, 0, out.length);
      final wanted = 440 * math.pow(2, (midi - 69) / 12);
      final cents = 1200 * math.log(pitchOf(out, 6000) / wanted) / math.ln2;
      expect(cents.abs(), lessThan(6), reason: 'note $midi is off by $cents cents');
    }
  });

  test('all drums of all kits begin with a hit, fade away and do not crack', () {
    for (final kit in Kit.values) {
      for (final drum in Drum.values) {
        for (final velocity in [0.1, 0.4, 0.6, 1.0]) {
          for (var round = 0; round < 4; round++) {
            final take = kit.take(drum, velocity, round)!, where = '$kit $drum $velocity $round';
            for (final x in {take.left, take.right}) {
              final loud = [for (final v in x) v.abs()], top = loud.reduce(math.max);
              expect(top, inInclusiveRange(1500, 32000), reason: where);
              expect(x.first.abs(), lessThan(700), reason: where);
              expect(loud.skip(x.length - 50).reduce(math.max), lessThan(120), reason: where);
              expect(loud.indexWhere((v) => v > top * 0.3) / soundRate, lessThan(0.03), reason: '$where: the hit comes at once');
            }
          }
        }
      }
    }
  });

  test('a softer hit is quieter, and two hits in a row are not the same', () {
    double energy(Drum drum, double velocity) {
      final mixer = DrumMixer()..hit(Kit.studio, drum, velocity, 1, 0), l = Float64List(8192), r = Float64List(8192);
      mixer.render(l, r);
      return math.sqrt(l.fold(0.0, (a, v) => a + v * v) / l.length);
    }

    for (final drum in Drum.values) {
      final soft = energy(drum, 0.2), middle = energy(drum, 0.6), hard = energy(drum, 1);
      expect(soft * 2, lessThan(middle), reason: '$drum');
      expect(middle * 1.3, lessThan(hard), reason: '$drum');
    }
    for (final kit in Kit.values.where((k) => k.hands)) {
      for (final drum in [Drum.kick, Drum.snare, Drum.hat]) {
        expect(kit.take(drum, 1, 0), isNot(same(kit.take(drum, 1, 1))), reason: '$kit $drum');
      }
    }
  });

  test('an open hi-hat is closed by the next hit', () {
    final mixer = DrumMixer()
      ..hit(Kit.studio, Drum.openHat, 1, 1, 0)
      ..hit(Kit.studio, Drum.hat, 0.05, 1, 10000);
    final l = Float64List(30000), r = Float64List(30000);
    mixer.render(l, r);
    double top(int from, int to) => l.sublist(from, to).fold(0, (a, v) => math.max(a, v.abs()));
    expect(top(9000, 10000), greaterThan(0.01));
    expect(top(20000, 30000), lessThan(top(9000, 10000) * 0.25));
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

  test('jumping into a rest leaves no reverb from the previous position', () {
    final speaker = SilentSpeaker(), player = SongPlayer(Stage(speaker))..load(_song());
    final chord = _run(player, speaker, 0.7).left;
    expect(chord.any((v) => v.abs() > 0.05), isTrue);
    // At 120 bpm, the next eighth note after quarter 2.1 is still 200 ms away.
    player.seek(2.1);
    final rest = _run(player, speaker, 0.15).left;
    expect(rest.fold(0.0, (peak, v) => math.max(peak, v.abs())), 0);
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
    expect(sound.length / 2 / soundRate, closeTo(8, 0.01));
    player.begin();
    final steps = <int>[];
    for (var at = 0; at < soundRate * 4; at += 512) {
      player
        ..render(Float32List(512), Float32List(512), at)
        ..update(at.toDouble());
      final now = player.now.value;
      if (now != null && (steps.isEmpty || steps.last != now.step)) steps.add(now.step);
    }
    expect(steps, [for (var i = 0; i < 32; i++) i]);
  });

  test('no ready-made beat is silent, cracks or is much louder than the others', () {
    final speaker = SilentSpeaker(), levels = <String, double>{};
    for (final g in grooves) {
      final x = (BeatPlayer(Stage(speaker))..beat = g).toSound(1);
      expect(x.fold(0.0, (a, v) => math.max(a, v.abs())), inInclusiveRange(0.5, 1), reason: g.name);
      levels[g.name] = 10 * math.log(x.fold(0.0, (a, v) => a + v * v) / x.length) / math.ln10;
    }
    final middle = (levels.values.toList()..sort())[levels.length ~/ 2];
    for (final MapEntry(:key, :value) in levels.entries) {
      expect(value, closeTo(middle, 6), reason: '$key: $levels');
    }
  });

  test('random techno always has its bass drum and a bass, and never the same beat twice', () {
    final seen = <String>{};
    for (var number = 1; number <= 2000; number++) {
      final beat = randomTechno(number), json = beat.toJson();
      expect(randomTechno(number).toJson(), json, reason: 'the number decides');
      expect(Beat.fromJson(json).toJson(), json);
      for (final p in beat.patterns) {
        expect(p.hasBass, isTrue, reason: beat.name);
        expect([p.steps[Drum.kick]![0], p.steps[Drum.kick]![4]], everyElement(Hit.accent), reason: beat.name);
        for (var i = 0; i < p.length; i++) {
          expect(p.steps[Drum.hat]![i] != Hit.none && p.steps[Drum.openHat]![i] != Hit.none, isFalse, reason: '${beat.name}: the closed hat cuts off the open one');
        }
      }
      expect(beat.patterns[0].bass, isNot(beat.patterns[1].bass), reason: beat.name);
      seen.add('${{...json}..remove('name')}');
    }
    expect(seen.length, 2000);
  });

  test('random techno is about as loud as the ready-made beats and does not crack', () {
    double level(Beat beat) {
      final x = (BeatPlayer(Stage(SilentSpeaker()))
            ..beat = beat
            ..wholeChain = true)
          .toSound(1);
      expect(x.fold(0.0, (a, v) => math.max(a, v.abs())), inInclusiveRange(0.5, 1), reason: beat.name);
      return 10 * math.log(x.fold(0.0, (a, v) => a + v * v) / x.length) / math.ln10;
    }

    final example = level(programmed.firstWhere((b) => b.name == 'Techno'));
    for (var number = 1; number <= 24; number++) {
      expect(level(randomTechno(number)), closeTo(example, 4), reason: 'number $number');
    }
  });

  test('the exported beat matches playback, including the moving filter and a restart', () {
    for (final name in ['Acid', 'Techno', 'Dark Techno', 'Rave']) {
      final player = BeatPlayer(Stage(SilentSpeaker()))..beat = programmed.firstWhere((b) => b.name == name);
      final export = player.toSound(1);
      for (var run = 0; run < 2; run++) {
        player.begin();
        final l = Float32List(Player.block), r = Float32List(Player.block);
        for (var at = 0; at < export.length ~/ 2; at += Player.block) {
          player.render(l, r, at);
          for (var i = 0; i < Player.block && at + i < export.length ~/ 2; i++) {
            final k = (at + i) * 2;
            if (l[i] != export[k] || r[i] != export[k + 1]) fail('$name differs at frame ${at + i} on run $run');
          }
        }
      }
    }
  });

  test('pads on top of a beat do not overload the loudspeaker', () {
    for (final ready in [grooves.first, for (final name in ['Acid', 'Dark Techno', 'Industrial']) programmed.firstWhere((b) => b.name == name)]) {
      final player = BeatPlayer(Stage(SilentSpeaker()))..beat = ready.copy(), sound = player.toSound(2);
      final out = [for (var i = 0; i < sound.length; i += 2) sound[i] * Speaker.steadyLevel], perBeat = soundRate * 60 / ready.bpm;
      for (var beat = 0; (beat + 2) * perBeat < out.length; beat++) {
        final hit = ready.kit.take(beat.isEven ? Drum.kick : Drum.snare, 0.9)!, at = (beat * perBeat).round();
        for (var i = 0; i < hit.length && at + i < out.length; i++) {
          out[at + i] += hit.left[i] / 32768 * Kit.gain(0.9) * Speaker.singleLevel;
        }
      }
      expect(out.where((v) => v.abs() > 1).length / out.length, lessThan(0.0002), reason: ready.name);
    }
  });

  test('a volume moved while playing does not click', () {
    /// The largest corner in the sound, compared with the usual ones, when [change] happens between two pieces.
    double corner(void Function() begin, bool Function(Float32List, Float32List, int) render, void Function() change) {
      begin();
      final out = <double>[];
      for (var at = 0; at < 40 * 512; at += 512) {
        if (at == 30 * 512) change();
        final l = Float32List(512), r = Float32List(512);
        render(l, r, at);
        out.addAll(l);
      }
      double steepest(int from, int to) => [for (var i = from; i < to; i++) (out[i] - out[i - 1]).abs()].reduce(math.max);
      return steepest(30 * 512 - 2, 30 * 512 + 3) / steepest(20 * 512, 30 * 512 - 2);
    }

    final tone = Int16List.fromList([for (var i = 0; i < soundRate; i++) (20000 * math.cos(2 * math.pi * 86.1328125 * i / soundRate)).round()]);
    final song = SongPlayer(Stage(SilentSpeaker()))..load(_song());
    for (final t in song.score!.tracks) {
      song.setVolume(t, 0);
    }
    song.setRecording(Pcm(tone, 1, soundRate));
    expect(corner(song.begin, song.render, () => song.recordingVolume = 0), lessThan(1.5));

    final beat = BeatPlayer(Stage(SilentSpeaker()))..beat = programmed.firstWhere((b) => b.name == 'Acid').copy();
    beat.beat.muted.addAll(Drum.values);
    expect(corner(beat.begin, beat.render, () => beat.beat.bass.muted = true), lessThan(1.5));
  });

  test('beats survive being stored', () {
    expect({for (final g in grooves) g.name}.length, grooves.length);
    for (final g in grooves) {
      expect(Beat.fromJson(g.toJson()).toJson(), g.toJson());
      expect(g.patterns.first.isEmpty, isFalse);
    }
    final p = Pattern(steps: {Drum.kick: Pattern.parse('x---|----|x-x-|----'), Drum.snare: Pattern.parse('----|*---|----|*---')});
    expect(p.withPerBeat(3).steps[Drum.kick]!.where((h) => h != Hit.none).length, 3);
    expect(p.withBars(2).steps[Drum.snare]!.where((h) => h != Hit.none).length, 4);
  });

  test('a played beat keeps how it was played, until a step is changed', () {
    final beat = grooves.first.copy(), p = beat.patterns.first, step = p.steps[Drum.snare]!.indexWhere((h) => h != Hit.none), touch = beat.touchOf(p, Drum.snare, step);
    expect(p.touchOf(Drum.snare, step), touch);
    expect(p.withBars(1).withBars(2).touchOf(Drum.snare, step + 16), touch);
    final before = p.steps[Drum.snare]![step];
    p.steps[Drum.snare]![step] = Hit.soft;
    expect(p.touchOf(Drum.snare, step), isNull);
    expect(beat.touchOf(p, Drum.snare, step).velocity, closeTo(0.4, 0.05));
    p.steps[Drum.snare]![step] = before;
    expect(p.touchOf(Drum.snare, step), touch);
    // A machine is exact.
    final machine = programmed.first;
    expect(machine.touchOf(machine.patterns.first, Drum.kick, 0), (velocity: 1.0, late: 0.0));
  });

  group('bass', () {
    Float64List sound(void Function(BassSynth) play, {BassSound kind = BassSound.acid, double seconds = 1, double cutoff = 0.4, double resonance = 0.3}) {
      final synth = BassSynth()
        ..sound = kind
        ..cutoff = cutoff
        ..resonance = resonance;
      play(synth);
      final all = Float64List((seconds * soundRate).round());
      // In pieces, as the player does.
      for (var at = 0; at < all.length; at += 512) {
        final piece = Float64List(math.min(512, all.length - at));
        synth.render(piece);
        all.setAll(at, piece);
      }
      return all;
    }

    double loud(List<double> x, int from, int to) => math.sqrt(x.sublist(from, to).fold(0.0, (a, v) => a + v * v) / (to - from));

    test('every sound is in tune, and slides arrive at the next note', () {
      for (final kind in [BassSound.acid, BassSound.hollow, BassSound.sub]) {
        for (final midi in [28, 33, 40, 52]) {
          final x = sound((b) => b.play(0, midi.toDouble()), kind: kind), wanted = 440 * math.pow(2, (midi - 69) / 12);
          expect(1200 * math.log(pitchOf(x, 12000, low: 30, high: 400) / wanted) / math.ln2, closeTo(0, 8), reason: '$kind $midi');
        }
      }
      final x = sound(
        (b) => b
          ..play(0, 33)
          ..play(10000, 45, glide: true),
      );
      expect(pitchOf(x, 4000, low: 30, high: 400), closeTo(55, 0.5));
      expect(pitchOf(x, 22000, low: 30, high: 400), closeTo(110, 1));
    });

    test('at every setting it stays within bounds and falls silent after the note', () {
      for (final kind in BassSound.values) {
        for (final cutoff in [0.0, 0.5, 1.0]) {
          for (final resonance in [0.0, 0.5, 1.0]) {
            final x = sound(
              (b) => b
                ..play(0, 40, accent: true)
                ..release(15000),
              kind: kind,
              cutoff: cutoff,
              resonance: resonance,
            );
            expect(x.fold(0.0, (a, v) => math.max(a, v.abs())), inInclusiveRange(0.1, 1.1), reason: '$kind $cutoff $resonance');
            expect(loud(x, 25000, 44100), lessThan(0.002), reason: '$kind $cutoff $resonance');
          }
        }
      }
    });

    test('no tones appear that do not belong to the note', () {
      // E5 would show folded overtones best: everything between the overtones has to be far below them.
      final x = sound((b) => b.play(0, 76), cutoff: 1, resonance: 0), wanted = 440.0 * math.pow(2, 7 / 12);
      double at(double hertz) {
        var re = 0.0, im = 0.0;
        for (var i = 0; i < 16384; i++) {
          final window = 0.5 - 0.5 * math.cos(2 * math.pi * i / 16384), a = 2 * math.pi * hertz * i / soundRate;
          re += window * x[20000 + i] * math.cos(a);
          im += window * x[20000 + i] * math.sin(a);
        }
        return math.sqrt(re * re + im * im);
      }

      final root = at(wanted);
      for (var n = 1; n < 6; n++) {
        for (final part in [0.35, 0.5, 0.65]) {
          expect(at(wanted * (n + part)) / root, lessThan(0.004), reason: 'between overtone $n and ${n + 1}');
        }
      }
    });

    test('it makes way for the bass drum', () {
      final x = sound(
        (b) => b
          ..pump.amount = 0.9
          ..pump.frames = 12000
          ..play(0, 45)
          ..duck(20000),
        kind: BassSound.sub,
      );
      expect(loud(x, 20500, 22500), lessThan(loud(x, 15000, 19000) * 0.35));
      expect(loud(x, 34000, 40000), closeTo(loud(x, 15000, 19000), loud(x, 15000, 19000) * 0.1));
    });

    test('steps are read, stored and played where they stand', () {
      final steps = Pattern.parseBass('0a - 7s s | - 12 - -');
      expect(steps.join(' '), '0a - 7s s - 12 - -');
      expect(steps[0], const BassStep(0, true));
      final pattern = Pattern(bass: steps);
      expect(pattern.isEmpty, isFalse);
      expect(Pattern.fromJson(pattern.toJson()).bass, pattern.bass);
      expect(pattern.withBars(2).bass.sublist(16), pattern.bass);
      expect(pattern.withPerBeat(3).bass.where((b) => b.note != null).length, 3);
      expect(Bass.fromJson(Bass(sound: BassSound.sub, root: 30, muted: true).toJson()).toJson(), Bass(sound: BassSound.sub, root: 30, muted: true).toJson());

      // Only the bass, at 60 beats per minute: a step lasts a quarter of a second.
      final player = BeatPlayer(Stage(SilentSpeaker()))..beat = Beat(bpm: 60, patterns: [pattern]);
      final x = player.toSound(1), left = [for (var i = 0; i < x.length; i += 2) x[i]], step = soundRate ~/ 4;
      double level(int s) => loud(left, s * step + step ~/ 8, s * step + step ~/ 3);
      for (final (s, on) in [true, false, true, true, false, true, false, false].indexed) {
        on ? expect(level(s), greaterThan(0.04), reason: 'step $s') : expect(level(s), lessThan(0.004), reason: 'step $s');
      }
      player.beat.bass.muted = true;
      expect(player.toSound(1).every((v) => v.abs() < 1e-6), isTrue);
    });
  });

  test('WAV files can be written and read again', () {
    final sound = Pcm(Int16List.fromList([for (var i = 0; i < 2000; i++) (i * 37) % 30000 - 15000]), 2, 44100), again = readWav(writeWav(sound))!;
    expect(again.samples, sound.samples);
    expect((again.channels, again.rate), (2, 44100));
    expect(readWav(Uint8List(100)), isNull);
  });
}
