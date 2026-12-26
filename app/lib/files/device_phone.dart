/// Files on Android, see MainActivity.kt.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../analysis/signal.dart';
import '../audio/drums.dart';
import 'device.dart';

class ThisDevice extends Device {
  ThisDevice() : super.base();

  static const _channel = MethodChannel('jambox/files');
  late final Directory _folder;

  @override
  Future<void> open() async => _folder = await getApplicationSupportDirectory();

  File _file(String name) => File('${_folder.path}/$name');

  @override
  Future<Uint8List?> read(String name) async {
    final file = _file(name);
    return await file.exists() ? file.readAsBytes() : null;
  }

  /// First under another name: if the phone runs out of battery meanwhile, the old file is still there.
  @override
  Future<void> write(String name, Uint8List bytes) async {
    final next = _file('$name.new');
    await next.writeAsBytes(bytes, flush: true);
    await next.rename(_file(name).path);
  }

  @override
  Future<void> delete(String name) async {
    final file = _file(name);
    if (await file.exists()) await file.delete();
  }

  /// All kinds of files, as Android does not know most of the endings. What it is shows in its content.
  @override
  Future<Picked?> pick() async {
    final file = await openFile(acceptedTypeGroups: const [XTypeGroup(label: 'JamBox', mimeTypes: ['*/*'])]);
    return file == null ? null : Picked(file.name, await file.readAsBytes());
  }

  @override
  Future<Decoded> decode(String name) async {
    final about = (await _channel.invokeMapMethod<String, Object?>('decode', {'source': _file(name).path}))!;
    final path = about['path']! as String, rate = about['rate']! as int, channels = about['channels']! as int;
    final sound = await Isolate.run(() {
      final file = File(path), bytes = file.readAsBytesSync();
      file.deleteSync();
      return Pcm(Int16List.sublistView(bytes, 0, bytes.length ~/ (2 * channels) * 2 * channels), channels, rate).stereo(soundRate);
    });
    return Decoded(sound, title: about['title'] as String?, artist: about['artist'] as String?);
  }

  @override
  Future<bool> save(String name, String type, Uint8List bytes) async => await _channel.invokeMethod<bool>('save', {'name': name, 'type': type, 'data': bytes}) ?? false;

  @override
  void listenForShared(void Function(Picked file) onFile) {
    Future<void> hand(Object? file) async {
      if (file is! Map) return;
      final path = File('${file['path']}');
      if (await path.exists()) onFile(Picked('${file['name']}', await path.readAsBytes()));
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await hand(call.arguments);
    });
    unawaited(_channel.invokeMethod<Object?>('take').then(hand));
  }
}
