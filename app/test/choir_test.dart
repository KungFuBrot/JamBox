import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/audio/beat_player.dart';
import 'package:jambox/audio/choir.dart';
import 'package:jambox/audio/drums.dart';
import 'package:jambox/audio/player.dart';
import 'package:jambox/audio/speaker.dart';
import 'package:jambox/files/device.dart';
import 'package:jambox/library.dart';
import 'package:jambox/music/beat.dart';
import 'package:jambox/ui/texts.dart';

import 'pitch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final speaker = SilentSpeaker(), library = Library(device: MemoryDevice(), speaker: speaker, deviceLang: () => Lang.en);

  setUpAll(() => library.openChoir((asset) async => Uint8List.sublistView(await rootBundle.load(asset))));

  /// The left channel, calculated in pieces as the player does.
  Float64List sing(void Function(ChoirSynth) play, {ChoirSound sound = ChoirSound.full, double seconds = 1, double hall = 0, double cutoff = 1}) {
    final synth = ChoirSynth()
      ..sound = sound
      ..hall = hall
      ..cutoff = cutoff;
    play(synth);
    final all = Float64List((seconds * soundRate).round());
    for (var at = 0; at < all.length; at += 512) {
      final left = Float64List(math.min(512, all.length - at));
      synth.render(left, Float64List(left.length));
      all.setAll(at, left);
    }
    return all;
  }

  double loud(List<double> x, int from, int to) => math.sqrt(x.sublist(from, to).fold(0.0, (a, v) => a + v * v) / (to - from));

  test('women and men are in tune on every note, as far as a choir ever is', () {
    for (final sound in [ChoirSound.women, ChoirSound.men]) {
      final octave = sound == ChoirSound.men ? 12 : 0;
      for (var key = 57; key <= 80; key++) {
        final x = sing((c) => c.play(0, [key.toDouble()]), sound: sound, seconds: 1.4), wanted = 440 * math.pow(2, (key - octave - 69) / 12);
        // Many voices beat against each other, so one moment says little.
        final cents = [for (var at = 8000; at < 52000; at += 4000) 1200 * math.log(pitchOf(x, at, low: wanted * 0.9, high: wanted * 1.1) / wanted) / math.ln2]..sort();
        expect(cents[cents.length ~/ 2], closeTo(0, 30), reason: '$sound $key: $cents');
      }
    }
  });

  test('a chord comes at once, lasts as long as it is held without a hole or a click, and ends', () {
    for (final sound in ChoirSound.values) {
      final x = sing(
        (c) => c
          ..play(0, [60, 63, 67])
          ..release(soundRate * 7),
        sound: sound,
        seconds: 8,
      );
      final usual = loud(x, soundRate, soundRate * 7);
      expect(usual, inInclusiveRange(0.06, 0.3), reason: '$sound');
      expect(loud(x, 0, 2200), greaterThan(usual * 0.4), reason: '$sound: on the beat');
      for (var at = 2200; at + 8820 < soundRate * 7; at += 2205) {
        expect(loud(x, at, at + 8820), inInclusiveRange(usual * 0.5, usual * 1.7), reason: '$sound at ${at / soundRate} s');
      }
      // A click is a corner far steeper than all others around it.
      final corners = [for (var i = 2; i < soundRate * 7; i++) (x[i] - 2 * x[i - 1] + x[i - 2]).abs()], sorted = [...corners]..sort();
      expect(sorted.last, lessThan(sorted[(sorted.length * 0.999).floor()] * 3.5), reason: '$sound');
      expect(x.fold(0.0, (a, v) => math.max(a, v.abs())), lessThan(1), reason: '$sound');
      expect(loud(x, (soundRate * 7.8).round(), soundRate * 8), lessThan(0.0005), reason: '$sound');
    }
  });

  test('the hall sounds on after the chord and dies away, and nothing of it is left at the next start', () {
    void play(ChoirSynth c) => c
      ..play(0, [60])
      ..release(10000);
    final dry = sing(play, seconds: 5), wet = sing(play, hall: 1, seconds: 5);
    expect(loud(dry, 40000, 60000), lessThan(0.0005));
    expect(loud(wet, 40000, 60000), greaterThan(0.005));
    expect(loud(wet, soundRate * 4, soundRate * 5), lessThan(loud(wet, 40000, 60000) * 0.1));

    final synth = ChoirSynth()..hall = 1, left = Float64List(40000), again = Float64List(40000);
    play(synth);
    synth
      ..render(left, Float64List(40000))
      ..clear()
      ..render(again, Float64List(40000));
    expect(again.every((v) => v == 0), isTrue);
  });

  test('the filter makes it darker, and it makes way for the bass drum', () {
    double highs(Float64List x) => math.sqrt([for (var i = 4001; i < 30000; i++) math.pow(x[i] - x[i - 1], 2)].reduce((a, b) => a + b) / 26000) / loud(x, 4000, 30000);
    void play(ChoirSynth c) => c.play(0, [64]);
    expect(highs(sing(play, cutoff: 0.2)), lessThan(highs(sing(play)) * 0.7));
    final x = sing(play, seconds: 2), pumped = sing(
      (c) => c
        ..pump.amount = 0.9
        ..pump.frames = 12000
        ..play(0, [64])
        ..duck(20000),
      seconds: 2,
    );
    expect(loud(pumped, 20500, 22500), lessThan(loud(x, 20500, 22500) * 0.35));
    expect(loud(pumped, 40000, 60000), closeTo(loud(x, 40000, 60000), 0.001));
  });

  test('chords are read, stored and played where they stand', () {
    final steps = Pattern.parseChoir('0.3.7 - 12h h | h - - 7');
    expect(steps.join(' '), '0.3.7 - 12h h h - - 7');
    expect(steps[0].chord, [0, 3, 7]);
    expect(steps[0].toggle(3).toggle(10).chord, [0, 7, 10]);
    expect(ChoirStep.parse('99.-4.x'), ChoirStep.none);
    final pattern = Pattern(choir: steps);
    expect(pattern.isEmpty, isFalse);
    expect(Pattern.fromJson(pattern.toJson()).choir, pattern.choir);
    expect(pattern.copy().choir, pattern.choir);
    expect(pattern.withBars(2).choir.sublist(16), pattern.choir);
    expect(pattern.withPerBeat(3).choir.where((c) => c.notes != 0).length, 3);
    final choir = Choir(sound: ChoirSound.men, cutoff: 0.3, hall: 0.2, pump: 0.1, volume: 1.4, muted: true);
    expect(Choir.fromJson(choir.toJson()).toJson(), choir.toJson());
    // A beat from before there was a choir.
    expect(Beat.fromJson(Beat().toJson()..remove('choir')).choir.toJson(), Choir().toJson());

    // At 60 beats per minute a step lasts a quarter of a second.
    final player = BeatPlayer(Stage(SilentSpeaker()))..beat = Beat(bpm: 60, patterns: [pattern], choir: Choir(hall: 0, pump: 0));
    final x = player.toSound(1), left = [for (var i = 0; i < x.length; i += 2) x[i]], step = soundRate ~/ 4;
    double level(int s) => loud(left, s * step + step * 3 ~/ 4, (s + 1) * step - 200);
    // Measured towards the end of each step, as a choir does not stop like a machine.
    for (final (s, on) in [true, false, true, true, true, false, false, true, false].indexed) {
      expect(level(s), on ? greaterThan(0.04) : lessThan(0.01), reason: 'step $s');
    }
    player.beat.choir.muted = true;
    expect(player.toSound(1).every((v) => v.abs() < 1e-6), isTrue);
  });

  test('its key is that of the bass, within what the singers can reach', () {
    for (var root = Bass.lowest; root <= Bass.highest; root++) {
      final beat = Beat(bass: Bass(root: root));
      expect((beat.choirRoot - root) % 12, 0);
      expect(beat.choirRoot, inInclusiveRange(57, 68));
    }
  });

  test('a chord can be heard while choosing', () {
    library.hearChoir([0, 3, 7]);
    expect(speaker.fired.last, 102);
    final (left, right) = ChoirSynth.chord(ChoirSound.full, [60, 63, 67], cutoff: 1, hall: 1);
    expect(left.every((v) => v.abs() < 1), isTrue);
    expect(left, isNot(right));
    expect(left.last.abs(), lessThan(0.001));
  });
}
