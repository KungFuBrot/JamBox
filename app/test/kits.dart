import 'dart:io';

import 'package:jambox/audio/choir.dart';
import 'package:jambox/audio/drums.dart';

/// The drum kits and the choir, as the app loads them when it starts.
Future<void> openKits() async {
  for (final kit in Kit.values) {
    kit.open(File(kit.asset).readAsBytesSync());
  }
  await ChoirSynth.open(File(ChoirSynth.asset).readAsBytesSync());
}
