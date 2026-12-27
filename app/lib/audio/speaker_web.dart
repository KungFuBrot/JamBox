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

  void _play(web.AudioBuffer buffer, double at, double volume, {bool keep = true}) {
    final source = audioContext.createBufferSource()..buffer = buffer;
    if (volume == 1) {
      source.connect(audioContext.destination);
    } else {
      final gain = audioContext.createGain()..gain.value = volume;
      source.connect(gain);
      gain.connect(audioContext.destination);
    }
    source.start(at);
    if (!keep) return;
    _playing.add(source);
    if (_playing.length > 200) _playing.removeRange(0, 100);
  }

  @override
  void write(Float32List left, Float32List right) {
    final now = audioContext.currentTime;
    var begin = _begin ??= now + 0.04;
    var at = begin + written / rate;
    if (at < now + 0.005) {
      // Too late: the page was busy. Everything after moves back.
      begin = _begin = begin + now + 0.03 - at;
      at = now + 0.03;
    }
    _play(_buffer([left, right]), at, 1);
    written += left.length;
  }

  @override
  double get heard {
    final begin = _begin;
    if (begin == null) return 0;
    return ((audioContext.currentTime - audioContext.baseLatency - begin) * rate).clamp(0, math.max(0, written)).toDouble();
  }

  @override
  void prepare(int id, Float32List left, [Float32List? right]) => _shots[id] = _buffer([left, ?right]);

  @override
  void fire(int id, double volume) {
    audioContext.resume();
    final shot = _shots[id];
    if (shot != null) _play(shot, 0, volume, keep: false);
  }

  @override
  void keepAwake(bool on) {}
}
