/// What the app needs from the phone or browser: keeping files, choosing files, understanding MP3 and the like.
library;

import 'dart:typed_data';

import '../analysis/signal.dart';
import 'device_none.dart' if (dart.library.js_interop) 'device_web.dart' if (dart.library.io) 'device_phone.dart' as platform;

/// A file the user has chosen or another app has shared.
class Picked {
  const Picked(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

/// The sound of a file, and what the file says about itself.
class Decoded {
  const Decoded(this.sound, {this.title, this.artist});
  final Pcm sound;
  final String? title, artist;
}

abstract class Device {
  factory Device() = platform.ThisDevice;
  Device.base();

  Future<void> open() async {}

  Future<Uint8List?> read(String name);
  Future<void> write(String name, Uint8List bytes);
  Future<void> delete(String name);

  /// Lets the user choose a file, null if nothing was chosen.
  Future<Picked?> pick();

  /// The sound of a file stored with [write]. Throws if it cannot be understood.
  Future<Decoded> decode(String name);

  /// Lets the user keep a file outside of the app. False if it was not saved.
  Future<bool> save(String name, String type, Uint8List bytes);

  /// Files that other apps share with this one.
  void listenForShared(void Function(Picked file) onFile) {}
}

/// Forgets everything at the end. For tests.
class MemoryDevice extends Device {
  MemoryDevice() : super.base();

  final files = <String, Uint8List>{};
  Picked? toPick;
  Decoded? toDecode;

  @override
  Future<Uint8List?> read(String name) async => files[name];
  @override
  Future<void> write(String name, Uint8List bytes) async => files[name] = bytes;
  @override
  Future<void> delete(String name) async => files.remove(name);
  @override
  Future<Picked?> pick() async => toPick;
  @override
  Future<Decoded> decode(String name) async => toDecode ?? (throw const FormatException('no sound'));
  @override
  Future<bool> save(String name, String type, Uint8List bytes) async => true;
}
