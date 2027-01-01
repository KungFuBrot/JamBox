/// Writes the ready-made beats as WAV files, to listen to them and to measure them:
///
///     WAV=<folder> flutter test tool/render_test.dart            all of them
///     WAV=<folder> ONLY=Rock,House flutter test tool/render_test.dart
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/analysis/signal.dart';
import 'package:jambox/audio/beat_player.dart';
import 'package:jambox/audio/choir.dart';
import 'package:jambox/audio/drums.dart';
import 'package:jambox/audio/player.dart';
import 'package:jambox/audio/speaker.dart';
import 'package:jambox/audio/wav.dart';
import 'package:jambox/music/beat.dart';

void main() {
  test('beats as files', () async {
    final folder = Platform.environment['WAV'];
    if (folder == null) return;
    for (final kit in Kit.values) {
      kit.open(File(kit.asset).readAsBytesSync());
    }
    await ChoirSynth.open(File(ChoirSynth.asset).readAsBytesSync());
    final only = Platform.environment['ONLY']?.split(',');
    for (final beat in grooves.where((g) => only == null || only.contains(g.name))) {
      final player = BeatPlayer(Stage(SilentSpeaker()))
        ..beat = beat
        ..wholeChain = true;
      final sound = player.toSound(1), data = Int16List.fromList([for (final v in sound) (v.clamp(-1.0, 1.0) * 32767).round()]);
      File('$folder/${beat.name}.wav').writeAsBytesSync(writeWav(Pcm(data, 2, soundRate)));
    }
  });
}
