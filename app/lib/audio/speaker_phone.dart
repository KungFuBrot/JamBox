/// Sound on Android, see SoundOut.kt.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'speaker.dart';

class DeviceSpeaker extends Speaker {
  DeviceSpeaker() : super.base() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'lost') onLost?.call();
    });
  }

  static const _channel = MethodChannel('jambox/sound');

  int _round = 0, _known = 0;
  final _since = Stopwatch();
  Timer? _ask;

  @override
  int written = 0;

  void _call(String method, [Object? arguments]) => unawaited(_channel.invokeMethod<void>(method, arguments).catchError((Object _) {}));

  @override
  void start() {
    _round++;
    written = 0;
    _known = 0;
    _since
      ..stop()
      ..reset();
    _call('start');
    // The position also has to be known while nothing new is written, or everything would wait for everything.
    _ask?.cancel();
    final round = _round;
    _ask = Timer.periodic(const Duration(milliseconds: 40), (_) => unawaited(_send('heard', null, round)));
  }

  @override
  void stop() {
    _round++;
    _ask?.cancel();
    _since.stop();
    _call('stop');
  }

  @override
  void write(Float32List left, Float32List right) {
    final data = Int16List(left.length * 2);
    for (var i = 0; i < left.length; i++) {
      data[2 * i] = (left[i].clamp(-1.0, 1.0) * 32767).round();
      data[2 * i + 1] = (right[i].clamp(-1.0, 1.0) * 32767).round();
    }
    written += left.length;
    unawaited(_send('write', Uint8List.sublistView(data), _round));
  }

  /// Both ways of asking are answered with the number of frames heard.
  Future<void> _send(String method, Uint8List? data, int round) async {
    final int? heard;
    try {
      heard = await _channel.invokeMethod<int>(method, data);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
    if (heard == null || round != _round || heard <= 0) return;
    _known = heard;
    _since
      ..reset()
      ..start();
  }

  /// Between two answers of the phone the clock goes on.
  @override
  double get heard => math.min(written.toDouble(), _known + (_known > 0 ? _since.elapsedMicroseconds * rate / 1e6 : 0));

  @override
  void prepare(int id, Float32List left, [Float32List? right]) {
    final channels = [left, ?right], data = Int16List(left.length * channels.length);
    for (final (c, channel) in channels.indexed) {
      for (var i = 0; i < left.length; i++) {
        data[i * channels.length + c] = (channel[i].clamp(-1.0, 1.0) * 32767).round();
      }
    }
    _call('prepare', {'id': id, 'channels': channels.length, 'data': Uint8List.sublistView(data)});
  }

  @override
  void fire(int id, double volume) => _call('fire', {'id': id, 'volume': volume});

  @override
  void keepAwake(bool on) => _call('awake', on);
}
