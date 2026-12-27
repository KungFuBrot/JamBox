/// The way out to the loudspeaker: takes finished sound piece by piece and tells how much of it has been heard.
library;

import 'dart:typed_data';

import 'drums.dart';
import 'speaker_none.dart' if (dart.library.js_interop) 'speaker_web.dart' if (dart.library.io) 'speaker_phone.dart' as platform;

abstract class Speaker {
  /// The one for this device.
  factory Speaker() = platform.DeviceSpeaker;
  Speaker.base();

  /// Begins from silence. [heard] counts from 0 again.
  void start();
  void stop();

  /// Adds sound at the end of what is waiting. Both channels between -1 and 1.
  void write(Float32List left, Float32List right);

  /// Frames given to [write] since [start].
  int get written;

  /// Frames that have left the loudspeaker since [start], as exactly as the device can tell.
  double get heard;

  /// A single sound, as fast as possible, next to everything else. For the pads.
  void prepare(int id, Float32List left, [Float32List? right]);
  void fire(int id, double volume);

  /// Another app wants to play, or the headphones were pulled out.
  void Function()? onLost;

  /// Keeps the screen on while playing.
  void keepAwake(bool on);

  double get rate => soundRate.toDouble();
}

/// Makes no sound, but time passes as if it did. For tests.
class SilentSpeaker extends Speaker {
  SilentSpeaker() : super.base();

  @override
  int written = 0;
  @override
  double heard = 0;
  final fired = <int>[], ready = <int>{};
  bool running = false;

  @override
  void start() {
    written = 0;
    heard = 0;
    running = true;
  }

  @override
  void stop() => running = false;
  @override
  void write(Float32List left, Float32List right) => written += left.length;
  @override
  void prepare(int id, Float32List left, [Float32List? right]) => ready.add(id);
  @override
  void fire(int id, double volume) => fired.add(id);
  @override
  void keepAwake(bool on) {}
}
