/// Files in the browser. They stay in its own storage (IndexedDB) and never leave the device.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:web/web.dart' as web;

import '../analysis/signal.dart';
import '../audio/speaker_web.dart';
import 'device.dart';
import 'open.dart';

class ThisDevice extends Device {
  ThisDevice() : super.base();

  web.IDBDatabase? _data;

  /// In private windows some browsers refuse to keep anything.
  final _memory = <String, Uint8List>{};

  static const _store = 'files';

  @override
  Future<void> open() async {
    try {
      final request = web.window.indexedDB.open('jambox', 1);
      request.onupgradeneeded = ((web.Event _) {
        (request.result! as web.IDBDatabase).createObjectStore(_store);
      }).toJS;
      _data = await _done(request) as web.IDBDatabase?;
    } on Object {
      _data = null;
    }
  }

  Future<JSAny?> _done(web.IDBRequest request) {
    final done = Completer<JSAny?>();
    request
      ..onsuccess = ((web.Event _) => done.complete(request.result)).toJS
      ..onerror = ((web.Event _) => done.completeError(StateError('storage'))).toJS;
    return done.future;
  }

  web.IDBObjectStore? _files(String mode) => _data?.transaction(_store.toJS, mode).objectStore(_store);

  @override
  Future<Uint8List?> read(String name) async {
    final files = _files('readonly');
    if (files == null) return _memory[name];
    final found = await _done(files.get(name.toJS));
    return found == null ? null : (found as JSUint8Array).toDart;
  }

  @override
  Future<void> write(String name, Uint8List bytes) async {
    final files = _files('readwrite');
    if (files == null) {
      _memory[name] = bytes;
    } else {
      await _done(files.put(bytes.toJS, name.toJS));
    }
  }

  @override
  Future<void> delete(String name) async {
    _memory.remove(name);
    final files = _files('readwrite');
    if (files != null) await _done(files.delete(name.toJS));
  }

  @override
  Future<Picked?> pick() async {
    final file = await openFile(acceptedTypeGroups: const [XTypeGroup(label: 'JamBox', extensions: [...audioEndings, ...sheetEndings])]);
    return file == null ? null : Picked(file.name, await file.readAsBytes());
  }

  @override
  Future<Decoded> decode(String name) async {
    final bytes = await read(name);
    if (bytes == null) throw StateError('missing');
    // The browser takes the numbers away while decoding, so it gets a copy.
    final buffer = await audioContext.decodeAudioData(Uint8List.fromList(bytes).buffer.toJS).toDart;
    final channels = math.min(2, buffer.numberOfChannels), out = Int16List(buffer.length * channels);
    for (var c = 0; c < channels; c++) {
      final data = buffer.getChannelData(c).toDart;
      for (var i = 0, at = c; i < data.length; i++, at += channels) {
        out[at] = (data[i].clamp(-1.0, 1.0) * 32767).round();
      }
    }
    return Decoded(Pcm(out, channels, buffer.sampleRate.round()));
  }

  @override
  Future<bool> save(String name, String type, Uint8List bytes) async {
    final url = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type)));
    web.HTMLAnchorElement()
      ..href = url
      ..download = name
      ..click();
    Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
    return true;
  }
}
