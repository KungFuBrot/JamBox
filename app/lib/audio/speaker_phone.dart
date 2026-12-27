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

  int _round = 0, _heard = 0, _taken = 0;

  /// How often the phone had run out of sound, null before the first answer.
  int? _gaps;
  final _since = Stopwatch();
  Timer? _ask;

  @override
  int written = 0;

  void _call(String method, [Object? arguments]) => unawaited(_channel.invokeMethod<void>(method, arguments).catchError((Object _) {}));

  @override
  void start() {
    _round++;
    written = 0;
    _heard = _taken = 0;
    _gaps = null;
    _since
      ..stop()
      ..reset();
    _call('start');
    // The position also has to be known while nothing new is written, or everything would wait for everything.
    _ask?.cancel();
    final round = _round;
    _ask = Timer.periodic(const Duration(milliseconds: 40), (_) => unawaited(_send('where', null, round)));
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
      data[2 * i] = (left[i].clamp(-1.0, 1.0) * 32767 * Speaker.steadyLevel).round();
      data[2 * i + 1] = (right[i].clamp(-1.0, 1.0) * 32767 * Speaker.steadyLevel).round();
    }
    written += left.length;
    unawaited(_send('write', Uint8List.sublistView(data), _round));
  }

  /// Both ways of asking are answered with the frames heard, the frames taken, the number of gaps so far and the
  /// frames that fit into the phone, which only begins when they are full.
  Future<void> _send(String method, Uint8List? data, int round) async {
    final Int64List? answer;
    try {
      answer = await _channel.invokeMethod<Int64List>(method, data);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
    if (answer == null || round != _round) return;
    final [heard, taken, gaps, room] = answer;
    cushion = math.max(cushion, room / rate - 0.15);
    if (taken <= 0) return;
    if (gaps > (_gaps ?? gaps)) cushion = math.max(cushion, math.min(cushion + 0.1, 0.5));
    _gaps = gaps;
    _heard = heard;
    _taken = taken;
    _since
      ..reset()
      ..start();
  }

  /// Between two answers of the phone the clock goes on.
  double _now(int known) => known > 0 ? math.min(written.toDouble(), known + _since.elapsedMicroseconds * rate / 1e6) : 0;

  @override
  double get heard => _now(_heard);
  @override
  double get taken => _now(_taken);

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
  void fire(int id, double volume) => _call('fire', {'id': id, 'volume': volume * Speaker.singleLevel});

  @override
  void keepAwake(bool on) => _call('awake', on);
}
