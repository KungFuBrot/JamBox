@Tags(['clock'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/audio/beat_player.dart';
import 'package:jambox/audio/guitar.dart';
import 'package:jambox/audio/player.dart';
import 'package:jambox/audio/song_player.dart';
import 'package:jambox/audio/speaker_phone.dart';
import 'package:jambox/music/accompany.dart';
import 'package:jambox/music/beat.dart';
import 'package:jambox/music/chords.dart';
import 'package:jambox/music/score.dart';

import 'kits.dart';

/// Behaves like SoundOut.kt: begins when [room] is full, fetches sound in real time, and lets it be heard [delay]
/// milliseconds later. A phone needs 40 to 150, and with Bluetooth more than 200.
class _Phone {
  _Phone({this.delay = 60, this.room = 4410}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('jambox/sound'), _answer);
  }

  final int delay, room;
  final _clock = Stopwatch(), _past = <(int, int)>[];
  int written = 0, taken = 0, starts = 0, gaps = 0, _last = 0;

  void _go() {
    final now = _clock.elapsedMicroseconds, wanted = ((now - _last) * 0.0441).round();
    _last = now;
    if (!_clock.isRunning || taken == 0 && written < room) return;
    if (wanted > written - taken) gaps++;
    taken += wanted.clamp(0, written - taken);
    _past.add((now, taken));
  }

  int get heard {
    _go();
    final then = _clock.elapsedMicroseconds - delay * 1000;
    return _past.lastWhere((p) => p.$1 <= then, orElse: () => (0, 0)).$2;
  }

  Future<Object?> _answer(MethodCall call) async {
    switch (call.method) {
      case 'start':
        starts++;
        written = taken = _last = 0;
        _past.clear();
        _clock
          ..reset()
          ..start();
      case 'stop':
        _clock.stop();
      case 'write' || 'where':
        _go();
        if (call.method == 'write') written += (call.arguments as Uint8List).length ~/ 4;
        return Int64List.fromList([heard, taken, gaps, room]);
    }
    return null;
  }
}

BeatPlayer _player() => BeatPlayer(Stage(DeviceSpeaker()))..beat = grooves.first.copy();

Future<void> _wait(int milliseconds) => Future.delayed(Duration(milliseconds: milliseconds));

/// Keeps the app busy again and again, as drawing the screen does.
Timer _busy(int milliseconds) => Timer.periodic(const Duration(milliseconds: 300), (_) {
  final watch = Stopwatch()..start();
  while (watch.elapsedMilliseconds < milliseconds) {}
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(openKits);

  test('the display follows the sound', () async {
    final phone = _Phone(), player = _player(), steps = <int>{};
    player.now.addListener(() {
      if (player.now.value != null) steps.add(player.now.value!.step);
    });
    player.play();
    await _wait(1500);
    expect(phone.heard, greaterThan(44100));
    expect(phone.gaps, 0);
    expect(steps.length, inInclusiveRange(8, 13));
    player.stop();
    final before = phone.written;
    await _wait(100);
    expect(phone.written, before);
    player.play();
    await _wait(400);
    expect(phone.starts, 2);
    expect(phone.heard, greaterThan(4000));
    player.stop();
  });

  for (final (delay, busy) in [(40, 80), (120, 80), (250, 120)]) {
    test('no gaps if it is heard $delay ms late and the app is busy for $busy ms', () async {
      final phone = _Phone(delay: delay), player = _player(), work = _busy(busy);
      player.play();
      await _wait(2000);
      work.cancel();
      expect(phone.gaps, 0);
      expect(phone.taken, greaterThan(44100 * 1.5));
      expect(phone.written - phone.taken, lessThan(44100 * 0.45), reason: 'changes to the beat are still heard soon');
      player.stop();
    });
  }

  test('a phone that takes a lot before it begins does begin', () async {
    final phone = _Phone(room: 20000), player = _player()..play();
    await _wait(900);
    expect(phone.heard, greaterThan(4410));
    expect(phone.gaps, 0);
    player.stop();
  });

  test('a choir in a hall on top of bass and drums keeps playing over Bluetooth', () async {
    final phone = _Phone(delay: 250), work = _busy(120), player = _player()
      ..beat = programmed.firstWhere((b) => b.name == 'Dark Techno').copy()
      ..wholeChain = true
      ..play();
    await _wait(4000);
    work.cancel();
    expect(phone.gaps, 0);
    expect(phone.taken, greaterThan(44100 * 3.5));
    player.stop();
  });

  test('strumming along with a beat keeps playing over Bluetooth', () async {
    final guitar = await SteelGuitar.load(File(SteelGuitar.asset).readAsBytesSync());
    final bars = [const Bar(0, 4), const Bar(4, 4)];
    final track = accompany([Span(0, 8, Chord.parse('Em')!)], bars, style: Style.strum);
    final phone = _Phone(delay: 250), player = SongPlayer(Stage(DeviceSpeaker()))
      ..guitar = guitar
      ..load(Score(title: '', bars: bars, tracks: [track], time: Timeline.ofTempos([(0, 144)], 8)))
      ..beat = grooves.first;
    final work = _busy(120);
    addTearDown(work.cancel);
    addTearDown(player.dispose);
    player.play();
    await _wait(2000);
    expect(phone.gaps, 0);
    expect(phone.heard, greaterThan(44100));
    expect(player.position.value, greaterThan(2.4));
  });

  test('after gaps more is kept ready, until there are none', () async {
    final phone = _Phone(), player = _player(), work = _busy(290);
    player.play();
    await _wait(3000);
    final before = phone.gaps;
    await _wait(1500);
    work.cancel();
    expect(before, greaterThan(0), reason: 'the app was too busy for the usual reserve');
    expect(phone.gaps, before);
    expect(player.stage.speaker.cushion, inInclusiveRange(0.1, 0.5));
    player.stop();
  });
}
