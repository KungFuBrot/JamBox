import 'dart:io';

import 'package:jambox/audio/drums.dart';

/// The drum kits, as the app loads them when it starts.
void openKits() {
  for (final kit in Kit.values) {
    kit.open(File(kit.asset).readAsBytesSync());
  }
}
