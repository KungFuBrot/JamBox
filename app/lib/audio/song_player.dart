/// Plays songs: the calculated instruments, the recording if there is one, metronome and beat, all at any speed.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../analysis/signal.dart';
import '../music/beat.dart';
import '../music/score.dart';
import 'drums.dart';
import 'guitar.dart';
import 'player.dart';
import 'stretch.dart';
import 'strings.dart';

class _Event {
  const _Event(this.second, this.drum, this.velocity, this.kit, [this.volume = 1]);
  final double second, velocity, volume;
  final Drum drum;
  final Kit kit;
}

/// One track while it plays.
class _Line {
  _Line(this.track, Timeline time) : tone = Tone.ofProgram(track.program), starts = Float64List.fromList([for (final n in track.notes) time.secondsAt(n.at)]);

  final Track track;
  final Tone tone;
  final Float64List starts;
  Amp? amp;
  Body? body;
  SteelGuitar? guitar;
  final voices = <StringVoice>[];
  int next = 0;

  /// How loud it was at the end of the last piece.
  double? volume;

  void begin(SteelGuitar? steel) {
    voices.clear();
    // Keep the same sound throughout playback, even if the recordings finish loading mid-song.
    guitar = track.program == 25 ? steel : null;
    if (tone.drive) amp = Amp();
    body = track.program >= 24 && track.program < 27 ? Body() : null;
  }

  void seek(double second) {
    for (final v in voices) {
      v.stop();
    }
    next = _firstAfter(starts, second);
  }
}

int _firstAfter(List<double> sorted, double value) {
  var low = 0, high = sorted.length;
  while (low < high) {
    final middle = (low + high) ~/ 2;
    sorted[middle] < value - 1e-4 ? low = middle + 1 : high = middle;
  }
  return low;
}

class SongPlayer extends Player {
  SongPlayer(super.stage);

  static const slowest = 0.25, fastest = 1.5;

  SteelGuitar? guitar;

  Score? _score;
  Pcm? _recording;
  Stretcher? _stretcher;
  var _lines = <_Line>[];
  var _drumEvents = <_Event>[], _clicks = <_Event>[], _beatEvents = <_Event>[];
  final _nextOf = <List<_Event>, int>{};

  /// How much higher than 440 Hz the recording is tuned, in semitones, so that the guitar fits.
  double tuning = 0;

  final _volumes = Expando<double>();
  double volumeOf(Track track) => _volumes[track] ?? 1;
  void setVolume(Track track, double volume) {
    _volumes[track] = volume;
    notifyListeners();
  }

  double? _recordingBefore;
  double _recordingVolume = 1, _clickVolume = 0, _speed = 1;
  double get recordingVolume => _recordingVolume;
  set recordingVolume(double v) => _change(() => _recordingVolume = v);
  double get clickVolume => _clickVolume;
  set clickVolume(double v) => _change(() => _clickVolume = v);

  /// Clicks for one bar before it begins.
  bool get countIn => _countIn;
  set countIn(bool v) => _change(() => _countIn = v);
  bool _countIn = false;

  void _change(VoidCallback change) {
    change();
    notifyListeners();
  }

  double get speed => _speed;
  set speed(double value) => _change(() {
    _speed = value.clamp(slowest, fastest);
    _mark = true;
  });

  Beat? _beat;
  Beat? get beat => _beat;
  set beat(Beat? value) => _change(() {
    _beat = value;
    _planBeat();
  });

  /// Part to repeat, in quarters.
  (double, double)? _loop;
  (double, double)? get loop => _loop;
  set loop((double, double)? value) => _change(() => _loop = value);

  /// Position in quarters that is heard now.
  final position = ValueNotifier<double>(0);

  Score? get score => _score;
  bool get hasRecording => _recording != null;

  void load(Score score, {double tuning = 0}) {
    final at = _score == null ? 0.0 : position.value;
    _score = score;
    this.tuning = tuning;
    _lines = [for (final t in score.tracks) if (!t.drums) _Line(t, score.time)];
    _drumEvents = [
      for (final t in score.tracks)
        if (t.drums)
          for (final n in t.notes) _Event(score.time.secondsAt(n.at), Drum.ofMidi(n.pitch), n.velocity, Kit.studio),
    ]..sort((a, b) => a.second.compareTo(b.second));
    _drumTrack = score.tracks.where((t) => t.drums).firstOrNull;
    _clicks = [
      for (final bar in score.bars)
        for (final (i, at) in beatsOf(bar).indexed) _Event(score.time.secondsAt(at), i == 0 ? Drum.cowbell : Drum.rim, i == 0 ? 1 : 0.8, Kit.tr808),
    ];
    _planBeat();
    position.value = at.clamp(_firstPosition, score.end);
    _second = score.time.secondsAt(position.value);
    if (playing) restart();
    notifyListeners();
  }

  Track? _drumTrack;

  void setRecording(Pcm? sound) {
    _recording = sound;
    _stretcher = sound == null ? null : Stretcher(sound);
    if (playing) restart();
    notifyListeners();
  }

  /// Where the beats of a bar are. Bars such as 6/8 have two of them.
  static List<double> beatsOf(Bar bar) {
    final step = 4 / bar.unit * (bar.unit >= 8 && bar.beats % 3 == 0 ? 3 : 1);
    return [for (var at = 0.0; at < bar.length - 0.01; at += step) bar.at + at];
  }

  void _planBeat() {
    final score = _score, beat = _beat;
    _beatEvents = [];
    if (score == null || beat == null) return;
    final parts = [
      for (final i in beat.chain)
        for (var b = 0; b < beat.patterns[i].bars; b++) (beat.patterns[i], b),
    ];
    for (final (n, bar) in score.bars.indexed) {
      final (pattern, half) = parts[n % parts.length];
      final perBar = pattern.perBeat * 4;
      for (var s = 0; s < perBar; s++) {
        final at = beat.positionOf(pattern, s);
        if (at >= bar.length - 0.01) break;
        for (final MapEntry(:key, :value) in pattern.steps.entries) {
          final step = half * perBar + s;
          if (value[step] == Hit.none || beat.muted.contains(key)) continue;
          final (:velocity, :late) = beat.touchOf(pattern, key, step);
          _beatEvents.add(_Event(score.time.secondsAt(bar.at + math.max(0, at + late)), key, velocity, beat.kit, beat.volumes[key]!));
        }
      }
    }
    _beatEvents.sort((a, b) => a.second.compareTo(b.second));
    _nextOf[_beatEvents] = _find(_beatEvents, _second);
  }

  int _find(List<_Event> events, double second) => _firstAfter([for (final e in events) e.second], second);

  double get _firstPosition => math.min(0, _recording == null ? 0 : _score!.time.positionAt(0));

  /// Jumps to a position in quarters.
  void seek(double at) {
    final score = _score;
    if (score == null) return;
    position.value = at.clamp(_firstPosition, score.end).toDouble();
    if (playing) restart();
    notifyListeners();
  }

  /// Where the calculation is, in seconds of the song.
  double _second = 0;

  /// Frames of the count-in that are left, with its clicks.
  int _wait = 0;
  bool _mark = true, _started = false;

  final _drums = DrumMixer(), _marks = Moments<(int, double, double)>();
  (int, double, double)? _reached;
  late Room _room;

  @override
  void begin() {
    super.begin();
    for (final (kit, drum) in {for (final e in [..._drumEvents, ..._clicks, ..._beatEvents]) (e.kit, e.drum)}) {
      kit.prepare(drum);
    }
    final score = _score!;
    var at = position.value;
    final loop = _loop;
    if (loop != null && (at < loop.$1 - 0.01 || at >= loop.$2 - 0.01)) at = loop.$1;
    if (at >= score.end - 0.01) at = _firstPosition;
    position.value = at;
    for (final l in _lines) {
      l.begin(guitar);
    }
    // A restart discards the old position's tail. A continuous loop keeps it.
    _room = Room();
    _drums.clear();
    _marks.clear();
    _reached = null;
    _jump(score.time.secondsAt(at));
    _wait = 0;
    if (_countIn && !_started) {
      final bar = score.bars[score.barAt(at)], beats = beatsOf(bar).length, step = 60 / score.time.tempoAt(at + 0.5) * bar.length / beats / _speed;
      for (var i = 0; i < beats; i++) {
        _drums.hit(Kit.tr808, i == 0 ? Drum.cowbell : Drum.rim, 1, 0.9, (i * step * stage.speaker.rate).round());
      }
      _wait = (beats * step * stage.speaker.rate).round();
    }
    _started = true;
  }

  @override
  void end() => _started = false;

  void _jump(double second) {
    _second = second;
    _mark = true;
    for (final l in _lines) {
      l.seek(second);
    }
    for (final events in [_drumEvents, _clicks, _beatEvents]) {
      _nextOf[events] = _find(events, second);
    }
    _stretcher?.seek(second);
  }

  @override
  void finished() {
    stop();
    position.value = _firstPosition;
  }

  @override
  bool render(Float32List left, Float32List right, int at) {
    final score = _score!, n = left.length, rate = stage.speaker.rate;
    final l = Float64List(n), r = Float64List(n), wet = Float64List(n);
    final loop = _loop, loopEnd = loop == null ? double.infinity : score.time.secondsAt(loop.$2);
    final end = math.max(score.seconds, _recording?.seconds ?? 0) + 0.3;
    var from = 0;
    if (_wait > 0) {
      from = math.min(n, _wait);
      _wait -= from;
    }
    while (from < n) {
      if (_second >= loopEnd - 1e-6 && loop != null) _jump(score.time.secondsAt(loop.$1));
      if (_mark) {
        _marks.add(at + from, (at + from, _second, _speed));
        _mark = false;
      }
      // Up to the end of this piece or of the part to repeat.
      final frames = math.max(1, math.min(n - from, ((loopEnd - _second) / _speed * rate).clamp(0, 1e9).ceil()));
      final until = _second + frames / rate * _speed;
      int frameOf(double second) => from + math.max(0, ((second - _second) / _speed * rate).round());

      for (final (i, line) in _lines.indexed) {
        final volume = volumeOf(line.track);
        while (line.next < line.starts.length && line.starts[line.next] < until) {
          line.next = volume > 0 ? _strike(line, i, frameOf) : line.next + 1;
        }
        _sound(line, volume, l, r, wet, from, from + frames, i);
      }
      void drums(List<_Event> events, double volume) {
        var next = _nextOf[events] ?? 0;
        for (; next < events.length && events[next].second < until; next++) {
          final e = events[next];
          if (volume > 0) _drums.hit(e.kit, e.drum, e.velocity, e.volume * volume, frameOf(e.second));
        }
        _nextOf[events] = next;
      }

      drums(_drumEvents, (_drumTrack == null ? 1 : volumeOf(_drumTrack!)) * 0.8);
      drums(_clicks, _clickVolume);
      drums(_beatEvents, 0.8);
      final before = _recordingBefore ?? _recordingVolume;
      if (before > 0 || _recordingVolume > 0) {
        _stretcher?.render(l, r, from, from + frames, _speed, before * 0.9, _recordingVolume * 0.9);
      } else {
        _stretcher?.seek(until);
      }
      _recordingBefore = _recordingVolume;
      _second = until;
      from += frames;
    }
    for (var i = 0; i < n; i++) {
      final v = _room(wet[i]);
      l[i] += v;
      r[i] += v * 0.92;
    }
    _drums.render(l, r);
    master(l, r, left, right, 0.85);
    return loop != null || _second < end;
  }

  /// Starts the notes that begin together, and returns the index of the next one.
  int _strike(_Line line, int index, int Function(double) frameOf) {
    final notes = line.track.notes, first = line.next, time = _score!.time;
    var last = first;
    while (last + 1 < notes.length && notes[last + 1].at - notes[first].at < 0.02) {
      last++;
    }
    final count = last - first + 1;
    // A chord is struck string by string: downwards on the beat, upwards between the beats.
    final spread = count >= 3 && !line.tone.held && line.track.program >= 24 && line.track.program < 32, down = (notes[first].at * 2).round().isEven;
    for (var k = first; k <= last; k++) {
      final note = notes[k], rank = spread ? (down ? last - k : k - first) : 0;
      final start = frameOf(line.starts[k]) + (rank * 0.009 * stage.speaker.rate).round();
      final string = note.string >= 0 ? note.string : 100 + note.pitch;
      for (final v in line.voices) {
        if (v.group == string) v.frames = math.min(v.frames, v.age + math.max(0, start));
      }
      var pitch = note.pitch.toDouble(), harmonic = false;
      if (note.has(Way.harmonic)) {
        harmonic = true;
        final open = note.pitch - math.max(0, note.fret);
        pitch = (open + (const {12: 12, 7: 19, 19: 19, 5: 24, 24: 24, 4: 28, 9: 28, 16: 28, 3: 31}[note.fret] ?? note.fret + 12)).toDouble();
      }
      final seconds = (time.secondsAt(note.at + note.length) - line.starts[k]) / _speed;
      // Plucked strings may ring a little longer than written, unless they are damped.
      final ring = note.has(Way.letRing) ? math.max(seconds, 2.5) : (note.has(Way.staccato) ? seconds * 0.5 : seconds + (line.tone.held ? 0 : 0.03));
      final voice = StringVoice(
        index * 1000 + k, string, line.tone, pitch + tuning, note.velocity, //
        frames: (ring * stage.speaker.rate).round(), guitar: line.guitar, muted: note.has(Way.palmMute), dead: note.has(Way.dead), //
        harmonic: harmonic, soft: note.has(Way.hammer), bend: note.bend, vibrato: note.has(Way.vibrato),
      );
      voice.start = start;
      if (note.has(Way.slide)) {
        for (var j = last + 1; j < notes.length && j < last + 12; j++) {
          if (notes[j].string != note.string) continue;
          voice.glideTo = math.pow(2, (notes[j].pitch - note.pitch) / 12).toDouble();
          break;
        }
      }
      line.voices.add(voice);
    }
    for (var k = 0; k < line.voices.length - 24; k++) {
      line.voices[k].stop();
    }
    return last + 1;
  }

  void _sound(_Line line, double volume, Float64List left, Float64List right, Float64List wet, int from, int to, int index) {
    // Changes are reached softly, so that nothing crackles while a finger moves the slider.
    final before = line.volume ?? volume, change = (volume - before) / (to - from);
    line.volume = volume;
    if (line.voices.isEmpty && line.amp == null && line.body == null) return;
    final amp = line.amp, body = line.body;
    // Only calculated strings go through the wooden body, the recordings already have one.
    final bus = Float64List(left.length), wood = body == null ? bus : Float64List(left.length);
    for (final v in line.voices) {
      final start = math.max(from, v.start);
      if (start < to) v.render(v.recorded ? bus : wood, start, to);
      v.start = math.max(0, v.start - (to == left.length ? left.length : 0));
    }
    line.voices.removeWhere((v) => v.done);
    // The first in the middle, the others beside it.
    final pan = _lines.length < 2 || line.track.isBass ? 0.0 : const [0.0, 0.35, -0.35, 0.55, -0.55, 0.2, -0.2][index % 7];
    final a = 0.62 * (1 - math.max(0, pan)), b = 0.62 * (1 + math.min(0, pan)), room = line.track.isBass ? 0.02 : 0.1;
    for (var i = from; i < to; i++) {
      var v = bus[i];
      if (amp != null) v = amp(v);
      if (body != null) v += body(wood[i]);
      v *= before + change * (i - from);
      left[i] += v * a;
      right[i] += v * b;
      wet[i] += v * room;
    }
  }

  @override
  void update(double heard) {
    _reached = _marks.reach(heard) ?? _reached;
    final mark = _reached, score = _score;
    if (mark == null || score == null) return;
    final (frame, second, speed) = mark;
    position.value = math.min(score.time.positionAt(second + math.max(0, heard - frame) / stage.speaker.rate * speed), score.end);
  }
}
