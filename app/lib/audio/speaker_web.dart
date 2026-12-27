/// Sound in the browser.
library;

import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'speaker.dart';

/// All sound of the page goes through this one. Browsers only let it run after a tap.
final audioContext = web.AudioContext(web.AudioContextOptions(sampleRate: 44100, latencyHint: 'interactive'.toJS));

class DeviceSpeaker extends Speaker {
  DeviceSpeaker() : super.base();

  final _playing = <web.AudioBufferSourceNode>[];
  final _shots = <int, web.AudioBuffer>{};
  final _steady = audioContext.createGain()
    ..gain.value = Speaker.steadyLevel
    ..connect(audioContext.destination);
  double? _begin;

  @override
  int written = 0;

  @override
  void start() {
    stop();
    written = 0;
    audioContext.resume();
  }

  @override
  void stop() {
    for (final p in _playing) {
      p.stop();
    }
    _playing.clear();
    _begin = null;
  }

  web.AudioBuffer _buffer(List<Float32List> channels) {
    final buffer = audioContext.createBuffer(channels.length, channels.first.length, rate);
    for (final (i, c) in channels.indexed) {
      buffer.copyToChannel(c.toJS, i);
    }
    return buffer;
  }


  @override
  void write(Float32List left, Float32List right) {
    final now = audioContext.currentTime;
    var begin = _begin ??= now + 0.04;
    var at = begin + written / rate;
    if (at < now + 0.005) {
      // Too late: the page was busy. Everything after moves back, and from now on more is kept ready.
      cushion = math.min(cushion + 0.05, 0.3);
      begin = _begin = begin + now + 0.03 - at;
      at = now + 0.03;
    }
    _playing.add(
      audioContext.createBufferSource()
        ..buffer = _buffer([left, right])
        ..connect(_steady)
        ..start(at),
    );
    if (_playing.length > 200) _playing.removeRange(0, 100);
    written += left.length;
  }

  double _until(double time) {
    final begin = _begin;
    return begin == null ? 0 : ((time - begin) * rate).clamp(0, math.max(0, written)).toDouble();
  }

  @override
  double get heard => _until(audioContext.currentTime - audioContext.baseLatency);
  @override
  double get taken => _until(audioContext.currentTime);

  @override
  void prepare(int id, Float32List left, [Float32List? right]) => _shots[id] = _buffer([left, ?right]);

  @override
  void fire(int id, double volume) {
    audioContext.resume();
    final shot = _shots[id];
    if (shot == null) return;
    final gain = audioContext.createGain()
      ..gain.value = volume * Speaker.singleLevel
      ..connect(audioContext.destination);
    audioContext.createBufferSource()
      ..buffer = shot
      ..connect(gain)
      ..start();
  }

  @override
  void keepAwake(bool on) {}
}
