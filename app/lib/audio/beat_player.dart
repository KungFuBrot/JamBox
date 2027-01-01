/// Plays the beats of the drum computer.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../music/beat.dart';
import 'bass.dart';
import 'choir.dart';
import 'drums.dart';
import 'player.dart';

class BeatPlayer extends Player {
  BeatPlayer(super.stage);

  Beat beat = Beat();

  /// Pattern to play again and again, or the whole [Beat.chain].
  int pattern = 0;
  bool wholeChain = false;

  /// Where the sound is now: place in the chain, pattern and step. Null while nothing plays.
  final now = ValueNotifier<({int place, int pattern, int step})?>(null);

  final _drums = DrumMixer(), _bass = BassSynth(), _choir = ChoirSynth(), _glue = Glue(), _moments = Moments<({int place, int pattern, int step})>();
  int _place = 0, _step = 0;

  /// The pattern being played, and frames until its next step and since its beginning.
  int _current = 0;
  double _until = 0;

  /// Shorter than for songs, because changes to the beat should be heard soon.
  @override
  double get ahead => 0.25;

  @override
  void begin() {
    super.begin();
    _place = 0;
    _step = 0;
    _until = 0;
    _drums.clear();
    _bass.clear();
    _choir.clear();
    _bassVolume.clear();
    _choirVolume.clear();
    _slides = _holds = false;
    _quarters = 0;
    _glue.clear();
    _moments.clear();
    _current = wholeChain ? beat.chain.first : pattern;
    prepare();
  }

  /// Unpacks the recordings the beat needs. Takes a moment, so it is good to have it done before playing.
  void prepare([List<Drum> drums = Drum.values]) {
    for (final drum in drums) {
      if (beat.patterns.any((p) => p.steps[drum]!.any((h) => h != Hit.none))) beat.kit.prepare(drum);
    }
  }

  @override
  void end() => now.value = null;

  /// Hits are planned so long before their step, because a hand may also be early.
  static const _early = 0.05;

  /// Whether the last step of the bass slides on into the next one.
  bool _slides = false;

  /// Whether the choir holds its chord into the next step.
  bool _holds = false;

  /// How much has been played since the beginning, for the filter that moves by itself.
  double _quarters = 0;

  final _bassVolume = _Fader(), _choirVolume = _Fader();

  double get _perBeat => stage.speaker.rate * 60 / beat.bpm;

  @override
  bool render(Float32List left, Float32List right, int at) {
    final n = left.length, l = Float64List(n), r = Float64List(n);
    while (_until < n + _early * stage.speaker.rate) {
      final p = beat.patterns[_current];
      if (_step >= p.length) {
        _advance();
        continue;
      }
      for (final MapEntry(key: drum, value: steps) in p.steps.entries) {
        if (steps[_step] == Hit.none || beat.muted.contains(drum)) continue;
        final (:velocity, :late) = beat.touchOf(p, drum, _step);
        final when = math.max(0, (_until + late * _perBeat).round());
        _drums.hit(beat.kit, drum, velocity, beat.volumes[drum]!, when);
        if (drum == Drum.kick) {
          _bass.duck(when);
          _choir.duck(when);
        }
      }
      _moments.add(at + _until.round(), (place: _place, pattern: _current, step: _step));
      final here = beat.positionOf(p, _step);
      _step++;
      final next = _step < p.length ? beat.positionOf(p, _step) : p.bars * 4.0, frames = (next - here) * _perBeat;
      _planBass(p.bass[_step - 1], frames);
      _planChoir(p.choir[_step - 1], frames);
      _until += frames;
    }
    _until -= n;
    _drums.render(l, r);
    _addBass(l, r);
    _addChoir(l, r);
    _glue(l, r);
    master(l, r, left, right, 0.9);
    return true;
  }

  void _planBass(BassStep step, double frames) {
    final at = _until.round(), note = step.note;
    if (note != null) {
      _bass.play(at, (beat.bass.root + note).toDouble(), accent: step.accent, glide: _slides);
      _slides = true;
    } else if (!_slides) {
      return;
    }
    if (step.slide) return;
    // A step without a note only ends the slide.
    _bass.release(note == null ? at : (_until + frames * beat.bass.sound.gate).round());
    _slides = false;
  }

  void _planChoir(ChoirStep step, double frames) {
    final at = _until.round(), root = beat.choirRoot;
    if (step.notes != 0) {
      _choir.play(at, [for (final note in step.chord) (root + note).toDouble()]);
      _holds = true;
    } else if (!_holds) {
      return;
    }
    if (step.hold) return;
    // A step without notes only ends the chord.
    _choir.release(step.notes == 0 ? at : (_until + frames * 0.85).round());
    _holds = false;
  }

  void _addChoir(Float64List left, Float64List right) {
    final settings = beat.choir, l = Float64List(left.length), r = Float64List(left.length);
    _choir
      ..sound = settings.sound
      ..cutoff = settings.cutoff
      ..hall = settings.hall
      ..pump.amount = settings.pump
      ..pump.frames = 0.62 * _perBeat
      ..render(l, r);
    _choirVolume(settings.muted ? 0.0 : settings.volume, [l, r]);
    for (var i = 0; i < l.length; i++) {
      left[i] += l[i];
      right[i] += r[i];
    }
  }

  void _addBass(Float64List left, Float64List right) {
    final settings = beat.bass, out = Float64List(left.length);
    _bass
      ..sound = settings.sound
      ..cutoff = settings.cutoffAt(_quarters)
      ..resonance = settings.resonance
      ..pump.amount = settings.pump
      ..pump.frames = 0.62 * _perBeat
      ..render(out);
    _quarters += left.length / _perBeat;
    _bassVolume(settings.muted ? 0.0 : settings.volume, [out]);
    for (var i = 0; i < out.length; i++) {
      left[i] += out[i];
      right[i] += out[i];
    }
  }

  void _advance() {
    _step = 0;
    if (wholeChain) {
      _place = (_place + 1) % beat.chain.length;
      _current = beat.chain[_place];
    } else {
      _place = 0;
      _current = pattern;
    }
  }

  @override
  void update(double heard) {
    final reached = _moments.reach(heard);
    if (reached != null) now.value = reached;
  }

  /// The step nearest to this moment, for recording with the pads.
  int nearestStep() {
    final current = now.value;
    if (current == null) return 0;
    final p = beat.patterns[current.pattern], since = _sinceStep();
    return (current.step + (since > 0.5 ? 1 : 0)) % p.length;
  }

  /// How far the current step has passed, 0 to 1.
  double _sinceStep() {
    final next = _moments.peek, heard = stage.speaker.heard;
    if (next == null) return 0;
    final step = _perBeat / beat.patterns[_current].perBeat;
    return (1 - (next - heard) / step).clamp(0, 1);
  }

  /// The beat as a sound file, played through [rounds] times.
  Float32List toSound(int rounds) {
    final chain = wholeChain ? beat.chain : [pattern];
    final beats = chain.fold(0, (sum, i) => sum + beat.patterns[i].bars * 4) * rounds;
    final frames = (beats * _perBeat).round(), out = Float32List(frames * 2);
    final copy = BeatPlayer(stage)
      ..beat = beat
      ..pattern = pattern
      ..wholeChain = wholeChain
      ..begin();
    final left = Float32List(Player.block), right = Float32List(Player.block);
    for (var at = 0; at < frames; at += Player.block) {
      copy.render(left, right, at);
      for (var i = 0; i < math.min(Player.block, frames - at); i++) {
        out[2 * (at + i)] = left[i];
        out[2 * (at + i) + 1] = right[i];
      }
    }
    return out;
  }
}

/// A volume, reached softly, so that nothing crackles while a finger moves it.
class _Fader {
  double? _now;
  void clear() => _now = null;

  void call(double to, List<Float64List> channels) {
    final from = _now ?? to;
    for (final x in channels) {
      for (var i = 0; i < x.length; i++) {
        x[i] *= from + (to - from) * i / x.length;
      }
    }
    _now = to;
  }
}
