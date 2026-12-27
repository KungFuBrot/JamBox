@Tags(['clock'])
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/audio/beat_player.dart';
import 'package:jambox/audio/player.dart';
import 'package:jambox/audio/speaker_phone.dart';
import 'package:jambox/music/beat.dart';

import 'kits.dart';

/// Behaves like SoundOut.kt: plays what it is given in real time, and begins a little late.
class _Phone {
  final _clock = Stopwatch();
  int written = 0, starts = 0;
  bool dry = false;

  int get heard {
    final played = (_clock.elapsedMilliseconds - 60) * 44100 ~/ 1000;
    if (_clock.isRunning && played > written && written > 0) dry = true;
    return played.clamp(0, written);
  }

  Future<Object?> answer(MethodCall call) async {
    switch (call.method) {
      case 'start':
        starts++;
        written = 0;
        _clock
          ..reset()
          ..start();
      case 'stop':
        _clock.stop();
      case 'write':
        written += (call.arguments as Uint8List).length ~/ 4;
        return heard;
      case 'heard':
        return heard;
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sound goes on without gaps, and the display follows it', () async {
    final phone = _Phone();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('jambox/sound'), phone.answer);
    openKits();
    final player = BeatPlayer(Stage(DeviceSpeaker()))..beat = grooves.first.copy();
    final steps = <int>{};
    player.now.addListener(() {
      if (player.now.value != null) steps.add(player.now.value!.step);
    });
    player.play();
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    // More than a second has been heard, and never more than a moment was waiting.
    expect(phone.heard, greaterThan(44100));
    expect(phone.written - phone.heard, lessThan(44100 * 0.3));
    expect(phone.dry, isFalse, reason: 'the phone never ran out of sound');
    expect(steps.length, inInclusiveRange(8, 13));
    player.stop();
    final before = phone.written;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(phone.written, before);
    player.play();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(phone.starts, 2);
    expect(phone.heard, greaterThan(4000));
    player.stop();
  });
}
