import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/audio/drums.dart';
import 'package:jambox/audio/guitar.dart';
import 'package:jambox/audio/speaker.dart';
import 'package:jambox/audio/strings.dart';
import 'package:jambox/files/device.dart';
import 'package:jambox/library.dart';
import 'package:jambox/music/score.dart';
import 'package:jambox/ui/texts.dart';

import 'pitch.dart';

class _Speaker extends SilentSpeaker {
  late Float32List preview;

  @override
  void prepare(int id, Float32List left, [Float32List? right]) => preview = left;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final speaker = _Speaker(), library = Library(device: MemoryDevice(), speaker: speaker, deviceLang: () => Lang.en);
  late SteelGuitar guitar;

  setUpAll(() async {
    await library.openGuitar((asset) async => Uint8List.sublistView(await rootBundle.load(asset)));
    guitar = library.player.guitar!;
  });

  test('recorded notes and the frets between them stay in tune at all three strengths', () {
    for (var key = 40; key <= 84; key++) {
      final wanted = 440 * math.pow(2, (key - 69) / 12);
      var previous = 0.0;
      for (final velocity in [0.35, 0.65, 0.95]) {
        final x = Float64List(13230), where = 'note $key, velocity $velocity';
        StringVoice(0, 0, Tone.steel, key.toDouble(), velocity, guitar: guitar, frames: x.length).render(x, 0, x.length);
        final pitch = pitchOf(x, 6000, low: wanted * 0.9, high: wanted * 1.1);
        expect(1200 * math.log(pitch / wanted) / math.ln2, closeTo(0, 9), reason: where);
        expect(x.first.abs(), lessThan(0.01), reason: where);
        final power = x.fold(0.0, (a, v) => a + v * v) / x.length;
        expect(power, greaterThan(previous * 1.1), reason: where);
        previous = power;
      }
    }
  });

  test('bends move the recording, and a stopped string falls silent', () {
    final x = Float64List(soundRate), voice = StringVoice(0, 0, Tone.steel, 55, 0.75, guitar: guitar, frames: x.length, bend: 2);
    voice.render(x, 0, 18000);
    expect(pitchOf(x, 11000, low: 180, high: 260), closeTo(220, 1.5));
    voice.stop();
    voice.render(x, 18000, x.length);
    expect(voice.done, isTrue);
    expect(x.skip(23000).every((v) => v.abs() < 0.001), isTrue);
  });

  test('chord preview and song start on the same recorded string', () {
    library.strum([40, 47, 52, 55, 59, 64]);
    final track = Track(name: '', notes: [const TabNote(0, 1, 40, velocity: 0.8)]);
    final left = Float32List(512), right = Float32List(512);
    library.player
      ..load(Score(title: '', bars: [const Bar(0, 4)], tracks: [track], time: Timeline.ofTempos([(0, 120)], 4)))
      ..begin()
      ..render(left, right, 0);
    final note = guitar.pluck(40, 0.8);
    for (var i = 0; i < left.length; i++) {
      final sample = note.next(1) * 0.85;
      expect(speaker.preview[i], closeTo(sample * 0.42, 1e-6));
      expect(left[i], closeTo(sample * 0.62 * 0.85, 1e-6));
    }
    expect(speaker.preview.every((v) => v.abs() < 1), isTrue);
  });

  test('notes without a recording keep the wooden body when the recordings are loaded', () {
    addTearDown(() => library.player.guitar = guitar);
    Float32List song(SteelGuitar? steel, Way way) {
      final track = Track(name: '', notes: [TabNote(0, 1, 45, string: 4, fret: way == Way.harmonic ? 12 : 0, velocity: 0.8, ways: {way})]);
      final out = Float32List(512 * 40), left = Float32List(512), right = Float32List(512);
      library.player
        ..guitar = steel
        ..load(Score(title: '', bars: [const Bar(0, 4)], tracks: [track], time: Timeline.ofTempos([(0, 120)], 4)))
        ..position.value = 0
        ..begin();
      for (var at = 0; at < out.length; at += 512) {
        library.player.render(left, right, at);
        out.setAll(at, left);
      }
      return out;
    }

    for (final way in [Way.palmMute, Way.dead, Way.harmonic]) {
      final sound = song(guitar, way);
      expect(sound.any((v) => v.abs() > 0.01), isTrue, reason: '$way');
      expect(sound, song(null, way), reason: '$way');
    }

    // Too low for the recordings.
    Float32List preview(SteelGuitar? steel) {
      library.player.guitar = steel;
      library.strum([30]);
      return speaker.preview;
    }

    expect(preview(guitar), preview(null));
  });
}
