/// A beat of the drum computer: up to four patterns and the order in which they are played.
library;

import 'dart:math' as math;

import '../audio/bass.dart';
import '../audio/choir.dart';
import '../audio/drums.dart';
import 'grooves.dart';

/// How loud a step is.
enum Hit {
  none(0),
  soft(0.4),
  normal(0.75),
  accent(1);

  const Hit(this.velocity);
  final double velocity;

  static Hit of(double velocity) => velocity < 0.5 ? soft : (velocity < 0.88 ? normal : accent);
}

/// How a drummer played a hit: how hard, from 0 to 1, and how much later than its step, in beats.
typedef Touch = ({double velocity, double late});

/// A step of the bass: a note in semitones above the lowest one, or none.
///
/// With [slide] the tone does not end with the step but slides on to the next note. On a step without a note it
/// makes the note before longer.
class BassStep {
  const BassStep([this.note, this.accent = false, this.slide = false]);

  static const none = BassStep(), highest = 12;

  final int? note;
  final bool accent, slide;

  BassStep withNote(int? note) => BassStep(note, accent, slide);
  BassStep withAccent(bool accent) => BassStep(note, accent, slide);
  BassStep withSlide(bool slide) => BassStep(note, accent, slide);

  /// "7as": note 7 with accent and slide; "-": nothing, "s": the note before goes on.
  factory BassStep.parse(String text) => BassStep(switch (int.tryParse(text.replaceAll(RegExp('[^0-9]'), ''))) { final n? when n <= highest => n, _ => null }, text.contains('a'), text.contains('s'));

  @override
  String toString() {
    final text = '${note ?? ''}${accent ? 'a' : ''}${slide ? 's' : ''}';
    return text.isEmpty ? '-' : text;
  }

  @override
  bool operator ==(Object other) => other is BassStep && other.note == note && other.accent == accent && other.slide == slide;
  @override
  int get hashCode => Object.hash(note, accent, slide);
}

/// A step of the choir: the notes that begin here, in semitones above the lowest one.
///
/// With [hold] the chord does not end with the step. On a step without notes it makes the chord before longer.
class ChoirStep {
  const ChoirStep([this.notes = 0, this.hold = false]);

  static const none = ChoirStep(), highest = BassStep.highest;

  /// One bit for each note, the lowest first.
  final int notes;
  final bool hold;

  bool has(int note) => notes >> note & 1 == 1;
  List<int> get chord => [for (var n = 0; n <= highest; n++) if (has(n)) n];

  /// With a note more or less.
  ChoirStep toggle(int note) => ChoirStep(notes ^ 1 << note, hold);
  ChoirStep withHold(bool hold) => ChoirStep(notes, hold);

  /// "0.3.7h": a minor chord that goes on; "-": nothing, "h": the chord before goes on.
  factory ChoirStep.parse(String text) {
    var notes = 0;
    for (final part in text.replaceAll('h', '').split('.')) {
      final n = int.tryParse(part);
      if (n != null && n >= 0 && n <= highest) notes |= 1 << n;
    }
    return ChoirStep(notes, text.contains('h'));
  }

  @override
  String toString() {
    final text = '${chord.join('.')}${hold ? 'h' : ''}';
    return text.isEmpty ? '-' : text;
  }

  @override
  bool operator ==(Object other) => other is ChoirStep && other.notes == notes && other.hold == hold;
  @override
  int get hashCode => Object.hash(notes, hold);
}

/// One or two bars.
class Pattern {
  Pattern({this.bars = 1, this.perBeat = 4, Map<Drum, List<Hit>>? steps, Map<Drum, Map<int, Touch>>? played, List<BassStep>? bass, List<ChoirStep>? choir})
    : steps = {for (final d in Drum.values) d: _fit(steps?[d] ?? const [], bars * 4 * perBeat)},
      played = played ?? {},
      bass = [for (var i = 0; i < bars * 4 * perBeat; i++) bass != null && i < bass.length ? bass[i] : BassStep.none],
      choir = [for (var i = 0; i < bars * 4 * perBeat; i++) choir != null && i < choir.length ? choir[i] : ChoirStep.none];

  /// From a performance: for each drum "step:strength:late ...", strength in hundredths and lateness in thousandths of a beat.
  factory Pattern.played(int perBeat, Map<Drum, String> hits) {
    final played = {for (final MapEntry(:key, :value) in hits.entries) key: _touches(value)};
    final length = 8 * perBeat;
    return Pattern(
      bars: 2,
      perBeat: perBeat,
      played: played,
      steps: {
        for (final MapEntry(:key, :value) in played.entries) key: [for (var i = 0; i < length; i++) value[i] == null ? Hit.none : Hit.of(value[i]!.velocity)],
      },
    );
  }

  /// Steps per beat: 4 for sixteenths, 3 for triplets.
  final int bars, perBeat;
  final Map<Drum, List<Hit>> steps;

  /// Only in beats played by a drummer. Counts for a step as long as its [Hit] was not changed.
  final Map<Drum, Map<int, Touch>> played;

  final List<BassStep> bass;
  final List<ChoirStep> choir;
  bool get hasBass => bass.any((b) => b.note != null);
  bool get hasChoir => choir.any((c) => c.notes != 0);

  Touch? touchOf(Drum drum, int step) {
    final touch = played[drum]?[step];
    return touch != null && Hit.of(touch.velocity) == steps[drum]![step] ? touch : null;
  }

  int get length => bars * 4 * perBeat;
  bool get isEmpty => !hasBass && !hasChoir && steps.values.every((s) => s.every((h) => h == Hit.none));

  static List<Hit> _fit(List<Hit> steps, int length) => [for (var i = 0; i < length; i++) i < steps.length ? steps[i] : Hit.none];

  Pattern copy() => Pattern(bars: bars, perBeat: perBeat, steps: steps, played: played, bass: bass, choir: choir);

  /// With one bar more or less. A new bar begins as a copy of the first.
  Pattern withBars(int count) {
    if (count == bars) return this;
    final longer = count > bars;
    return Pattern(
      bars: count,
      perBeat: perBeat,
      steps: {for (final e in steps.entries) e.key: longer ? [...e.value, ...e.value] : e.value},
      bass: longer ? [...bass, ...bass] : bass,
      choir: longer ? [...choir, ...choir] : choir,
      played: {
        for (final e in played.entries)
          e.key: {
            for (final MapEntry(key: step, value: touch) in e.value.entries)
              if (step < math.min(length, count * 4 * perBeat)) ...{step: touch, if (longer) step + length: touch},
          },
      },
    );
  }

  /// Every beat in four or in three steps, the hits where they fit best.
  Pattern withPerBeat(int count) {
    if (count == perBeat) return this;
    final next = Pattern(bars: bars, perBeat: count);
    int place(int i) => i ~/ perBeat * count + (count == 3 ? const [0, 1, 1, 2][i % 4] : const [0, 1, 3][i % 3]);
    for (final (i, step) in bass.indexed) {
      if (next.bass[place(i)] == BassStep.none) next.bass[place(i)] = step;
    }
    for (final (i, step) in choir.indexed) {
      if (next.choir[place(i)] == ChoirStep.none) next.choir[place(i)] = step;
    }
    for (final MapEntry(:key, :value) in steps.entries) {
      for (final (i, hit) in value.indexed) {
        if (hit == Hit.none) continue;
        final at = place(i);
        if (next.steps[key]![at].index < hit.index) next.steps[key]![at] = hit;
      }
    }
    return next;
  }

  static const _signs = '-ox*';

  Map<String, Object?> toJson() => {
    'bars': bars,
    'perBeat': perBeat,
    'steps': {
      for (final MapEntry(:key, :value) in steps.entries)
        if (value.any((h) => h != Hit.none)) key.name: [for (final h in value) _signs[h.index]].join(),
    },
    if (bass.any((b) => b != BassStep.none)) 'bass': bass.join(' '),
    if (choir.any((c) => c != ChoirStep.none)) 'choir': choir.join(' '),
    if (played.isNotEmpty)
      'played': {
        for (final MapEntry(:key, :value) in played.entries) key.name: [for (final MapEntry(key: step, value: t) in value.entries) '$step:${(t.velocity * 100).round()}:${(t.late * 1000).round()}'].join(' '),
      },
  };

  factory Pattern.fromJson(Map<String, Object?> json) {
    final steps = json['steps'], played = json['played'], bass = json['bass'], choir = json['choir'];
    return Pattern(
      bars: ((json['bars'] as num?)?.toInt() ?? 1).clamp(1, 2),
      perBeat: json['perBeat'] == 3 ? 3 : 4,
      steps: {
        if (steps is Map)
          for (final d in Drum.values)
            if (steps[d.name] is String) d: parse(steps[d.name] as String),
      },
      played: {
        if (played is Map)
          for (final d in Drum.values)
            if (played[d.name] case final String text) d: _touches(text),
      },
      bass: bass is String ? parseBass(bass) : null,
      choir: choir is String ? parseChoir(choir) : null,
    );
  }

  static Iterable<String> _words(String text) => text.split(' ').where((s) => s.isNotEmpty && s != '|');
  static List<BassStep> parseBass(String text) => [for (final s in _words(text)) BassStep.parse(s)];
  static List<ChoirStep> parseChoir(String text) => [for (final s in _words(text)) ChoirStep.parse(s)];

  static Map<int, Touch> _touches(String text) {
    final touches = <int, Touch>{};
    for (final h in text.split(' ')) {
      final parts = [for (final p in h.split(':')) int.tryParse(p)];
      if (parts case [final int step, final int strength, final int late]) touches[step] = (velocity: (strength / 100).clamp(0, 1), late: (late / 1000).clamp(-0.5, 0.5));
    }
    return touches;
  }

  /// "x--o" -> normal, none, none, soft; "*" is an accent.
  static List<Hit> parse(String text) => [for (final c in text.split('')) if (c != ' ' && c != '|') Hit.values[math.max(0, _signs.indexOf(c))]];
}

/// How the bass of a beat sounds. All settings from 0 to 1, the volume up to 1.5.
class Bass {
  Bass({this.sound = BassSound.acid, this.root = 33, this.cutoff = 0.45, this.resonance = 0.6, this.sweep = 0, this.pump = 0.6, this.volume = 1, this.muted = false});

  BassSound sound;

  /// The lowest note as a MIDI number.
  int root;
  static const lowest = 28, highest = 40;

  /// How open the filter is, how much it whistles, how far it opens and closes by itself within eight bars, and how much
  /// the bass makes way for the bass drum.
  double cutoff, resonance, sweep, pump, volume;
  bool muted;

  /// The filter after so many quarters.
  double cutoffAt(double quarters) => (cutoff - 0.42 * sweep * math.cos(2 * math.pi * quarters / 32)).clamp(0, 1);

  Map<String, Object?> toJson() => {'sound': sound.name, 'root': root, 'cutoff': cutoff, 'resonance': resonance, 'sweep': sweep, 'pump': pump, 'volume': volume, if (muted) 'muted': true};

  factory Bass.fromJson(Map<String, Object?> json) {
    double value(String key, double usual, [double top = 1]) => ((json[key] as num?)?.toDouble() ?? usual).clamp(0, top);
    return Bass(
      sound: BassSound.values.firstWhere((s) => s.name == json['sound'], orElse: () => BassSound.acid),
      root: ((json['root'] as num?)?.toInt() ?? 33).clamp(lowest, highest),
      cutoff: value('cutoff', 0.45),
      resonance: value('resonance', 0.6),
      sweep: value('sweep', 0),
      pump: value('pump', 0.6),
      volume: value('volume', 1, 1.5),
      muted: json['muted'] == true,
    );
  }
}

/// How the choir of a beat sounds. All settings from 0 to 1, the volume up to 1.5. Its key is that of the [Bass].
class Choir {
  Choir({this.sound = ChoirSound.full, this.cutoff = 0.85, this.hall = 0.5, this.pump = 0.4, this.volume = 1, this.muted = false});

  ChoirSound sound;

  /// How bright it is, how much of the hall is heard, and how much it makes way for the bass drum.
  double cutoff, hall, pump, volume;
  bool muted;

  Map<String, Object?> toJson() => {'sound': sound.name, 'cutoff': cutoff, 'hall': hall, 'pump': pump, 'volume': volume, if (muted) 'muted': true};

  factory Choir.fromJson(Map<String, Object?> json) {
    final usual = Choir();
    double value(String key, double usual, [double top = 1]) => ((json[key] as num?)?.toDouble() ?? usual).clamp(0, top);
    return Choir(
      sound: ChoirSound.values.firstWhere((s) => s.name == json['sound'], orElse: () => usual.sound),
      cutoff: value('cutoff', usual.cutoff),
      hall: value('hall', usual.hall),
      pump: value('pump', usual.pump),
      volume: value('volume', usual.volume, 1.5),
      muted: json['muted'] == true,
    );
  }
}

class Beat {
  Beat({this.name = '', this.bpm = 100, this.swing = 0, this.kit = Kit.studio, Bass? bass, Choir? choir, List<Pattern>? patterns, List<int>? chain, Map<Drum, double>? volumes, Set<Drum>? muted})
    : patterns = [for (var i = 0; i < 4; i++) patterns != null && i < patterns.length ? patterns[i] : Pattern()],
      bass = bass ?? Bass(),
      choir = choir ?? Choir(),
      chain = chain ?? [0],
      volumes = {for (final d in Drum.values) d: volumes?[d] ?? 1},
      muted = muted ?? {};

  static const slowest = 40, fastest = 240;

  String name;
  int bpm;

  /// 0 straight, 1 as in a shuffle: how much later every second sixteenth comes.
  double swing;
  Kit kit;
  final Bass bass;
  final Choir choir;

  /// The lowest note of the choir: the root of the bass, where women and men can sing it and the octave above.
  int get choirRoot => 57 + (bass.root - 57) % 12;

  /// Always four: A, B, C and D.
  final List<Pattern> patterns;

  /// Indexes of [patterns].
  List<int> chain;
  final Map<Drum, double> volumes;
  final Set<Drum> muted;

  Beat copy() => Beat.fromJson(toJson());

  /// When a step comes, in beats from the beginning of the pattern.
  double positionOf(Pattern pattern, int step) => step / pattern.perBeat + (pattern.perBeat == 4 && step.isOdd ? swing / 12 : 0);

  /// How a hit sounds. Set by hand it is a little uneven, as a drummer would play it; a machine is exact.
  Touch touchOf(Pattern pattern, Drum drum, int step) {
    final played = pattern.touchOf(drum, step), velocity = pattern.steps[drum]![step].velocity;
    if (played != null) return played;
    if (!kit.hands) return (velocity: velocity, late: 0);
    // Always the same for the same step, so that a beat sounds as it did before.
    final random = math.Random(drum.index * 1000 + step * 7 + pattern.length);
    final between = step % pattern.perBeat != 0 && const {Drum.hat, Drum.ride, Drum.shaker}.contains(drum);
    return (
      velocity: (velocity * (between ? 0.84 : 1) * (0.93 + 0.12 * random.nextDouble())).clamp(0.05, 1),
      late: (random.nextDouble() - 0.4) * 0.012 * bpm / 100,
    );
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'bpm': bpm,
    'swing': swing,
    'kit': kit.name,
    'bass': bass.toJson(),
    'choir': choir.toJson(),
    'patterns': [for (final p in patterns) p.toJson()],
    'chain': chain,
    'volumes': {for (final e in volumes.entries) if (e.value != 1) e.key.name: e.value},
    'muted': [for (final d in muted) d.name],
  };

  factory Beat.fromJson(Map<String, Object?> json) {
    final patterns = json['patterns'], volumes = json['volumes'], muted = json['muted'], chain = json['chain'], bass = json['bass'], choir = json['choir'];
    return Beat(
      name: json['name'] as String? ?? '',
      bpm: ((json['bpm'] as num?)?.round() ?? 100).clamp(slowest, fastest),
      swing: ((json['swing'] as num?)?.toDouble() ?? 0).clamp(0, 1),
      kit: Kit.values.firstWhere((k) => k.name == json['kit'], orElse: () => Kit.studio),
      bass: bass is Map<String, Object?> ? Bass.fromJson(bass) : null,
      choir: choir is Map<String, Object?> ? Choir.fromJson(choir) : null,
      patterns: [if (patterns is List) for (final p in patterns.whereType<Map<String, Object?>>().take(4)) Pattern.fromJson(p)],
      chain: [if (chain is List) for (final c in chain.whereType<num>().take(64)) c.toInt().clamp(0, 3)].ifEmpty([0]),
      volumes: {if (volumes is Map) for (final d in Drum.values) if (volumes[d.name] is num) d: (volumes[d.name] as num).toDouble().clamp(0, 1.5)},
      muted: {if (muted is List) for (final d in Drum.values) if (muted.contains(d.name)) d},
    );
  }
}

extension<T> on List<T> {
  List<T> ifEmpty(List<T> other) => isEmpty ? other : this;
}

/// Ready-made beats to start from: played by drummers, and made for drum machines.
final grooves = [...played, ...programmed];

/// The patterns are A: the beat, B: a variation, C: with a fill, D: the beat with a crash to begin with.
///
/// [volume] raises beats that are played softly, so that all are about equally loud.
Beat playedBeat(String name, int bpm, Kit kit, int perBeat, double volume, List<Map<Drum, String>> patterns) {
  final made = [for (final p in [...patterns, patterns.first]) Pattern.played(perBeat, p)], d = made.last;
  d.steps[Drum.crash]![0] = Hit.normal;
  for (final drum in const [Drum.hat, Drum.openHat, Drum.ride]) {
    d.steps[drum]![0] = Hit.none;
  }
  return Beat(name: name, bpm: bpm, kit: kit, patterns: made, chain: [3, 0, 1, 2], volumes: {for (final d in Drum.values) d: volume});
}

/// Machines play these exactly as they are written, that is their style.
final programmed = [
  _groove('House', 124, Kit.tr909, {
    Drum.kick: '*---|*---|*---|*---', Drum.clap: '----|*---|----|*---', Drum.hat: 'o-oo|o-oo|o-oo|o-oo', Drum.openHat: '--x-|--x-|--x-|--x-', //
  }, {
    Drum.kick: '*---|*---|*---|*---', Drum.clap: '----|*---|----|*--o', Drum.hat: 'o-oo|o-oo|o-oo|o-oo', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.rim: '---x|--x-|---x|--x-', Drum.shaker: 'oxox|oxox|oxox|oxox', //
  }, swing: 0.2, bass: Bass(sound: BassSound.hollow, root: 33, cutoff: 0.52, resonance: 0.4, sweep: 0.2, pump: 0.5), lines: ('- - 0 - | - - 0 0 | - - 3 - | - 5 - 7', '- - 0 - | - - 0 0 | - - 10 - | 7 - 5 3')),
  _groove('Techno', 132, Kit.tr909, {
    Drum.kick: '*---|*---|*---|*---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.lowTom: '---o|---o|---o|--oo', Drum.clap: '----|x---|----|x---', //
  }, {
    Drum.kick: '*---|*---|*---|*---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.lowTom: '---o|---o|---o|--oo', Drum.clap: '----|x---|----|x---', Drum.ride: 'x-o-|x-o-|x-o-|x-o-', Drum.snare: '----|----|----|--oo', //
  }, bass: Bass(sound: BassSound.dark, root: 29, cutoff: 0.62, resonance: 0.5, sweep: 0.45, pump: 0.75), lines: ('- 0 0 0a | - 0 0 0 | - 0 0 0a | - 0 0 3', '- 0 0 0a | - 0 0 0 | - 0 0 0a | - 3 1 0a')),
  _groove('Acid', 130, Kit.tr909, {
    Drum.kick: '*---|*---|*---|*---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.clap: '----|x---|----|x---', Drum.hat: 'o--o|o--o|o--o|o--o', //
  }, {
    Drum.kick: '*---|*---|*---|*---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.clap: '----|x---|----|x--x', Drum.hat: 'o--o|o--o|o--o|o---', Drum.snare: '----|----|----|-oxx', //
  }, bass: Bass(sound: BassSound.acid, root: 33, cutoff: 0.57, resonance: 0.85, sweep: 0.65, pump: 0.35), lines: ('0a - 0 12s | 0 3 - 0a | 0s 12 0 - | 10as 0 3 -', '0a - 0 12s | 0 3 - 0a | 0s 12 0 7s | 10as 12 0 3a')),
  _groove('Hard Techno', 145, Kit.tr909, {
    Drum.kick: '*---|*---|*---|*---', Drum.ride: '--x-|--x-|--x-|--x-', Drum.hat: 'oxox|oxox|oxox|oxox', Drum.clap: '----|*---|----|*---', //
  }, {
    Drum.kick: '*---|*---|*---|x-xx', Drum.ride: '--x-|--x-|--x-|----', Drum.hat: 'oxox|oxox|oxox|----', Drum.clap: '----|*---|----|*---', Drum.snare: '----|----|oooo|xxx*', //
  }, bass: Bass(sound: BassSound.dark, root: 30, cutoff: 0.7, resonance: 0.55, sweep: 0.3, pump: 0.85), lines: ('- 0 0a 0 | - 0 0a 0 | - 0 0a 0 | - 0 0a 1', '- 0 0a 0 | - 0 0a 0 | - 0 0a 0 | - 3 1a -')),
  _groove('Minimal', 126, Kit.tr909, {
    Drum.kick: '*---|*---|*---|*---', Drum.hat: '--x-|--xo|--x-|-ox-', Drum.rim: '---x|----|-x--|--o-', Drum.shaker: 'o-oo|o-oo|o-oo|o-oo', //
  }, {
    Drum.kick: '*---|*---|*---|*---', Drum.hat: '--x-|--xo|--x-|-ox-', Drum.rim: '---x|--o-|-x--|--ox', Drum.clap: '----|x---|----|x--o', Drum.shaker: 'o-oo|o-oo|o-oo|o-oo', Drum.highTom: '----|----|---o|-o--', //
  }, swing: 0.25, bass: Bass(sound: BassSound.sub, root: 33, cutoff: 0.6, resonance: 0.4, pump: 0.6), lines: ('- - 0 - | - 0 - 12 | - - 0 - | - 3 - -', '- - 0 - | - 0 - 12 | - - 0 - | 7s 5 - 3')),
  _groove('Detroit', 128, Kit.tr909, {
    Drum.kick: '*---|*---|*---|*---', Drum.clap: '----|*---|----|*---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.hat: 'xo-o|xo-o|xo-o|xo-o', Drum.cowbell: '---o|--o-|-o--|o---', //
  }, {
    Drum.kick: '*---|*---|*---|*--o', Drum.clap: '----|*---|----|*---', Drum.snare: '-o-o|---o|-o--|--ox', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.ride: 'x-x-|x-x-|x-x-|x-x-', Drum.cowbell: '---o|--o-|-o--|o---', //
  }, swing: 0.15, bass: Bass(sound: BassSound.dark, root: 31, cutoff: 0.64, resonance: 0.5, sweep: 0.35, pump: 0.5), lines: ('0 - 0 10s | 12 - - 0 | - 0 - 7 | - 10 - -', '0 - 0 10s | 12 - - 0 | - 8 - 7 | - 5 3s -')),
  _groove('Dark Techno', 134, Kit.techno, {
    Drum.kick: '*---|*---|*---|*---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.shaker: 'oxox|oxox|oxox|oxox', Drum.clap: '----|x---|----|x---', Drum.cowbell: '---o|----|--o-|----', //
  }, {
    Drum.kick: '*---|*---|*---|*--o', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.shaker: 'oxox|oxox|oxox|oxox', Drum.clap: '----|x---|----|x--o', Drum.ride: 'x-x-|x-x-|x-x-|x-x-', Drum.rim: '---x|--x-|-x--|x-x-', //
  }, bass: Bass(sound: BassSound.dark, root: 33, cutoff: 0.5, resonance: 0.45, sweep: 0.3, pump: 0.8), lines: ('- 0 0 0 | - 0 0 0a | - 0 0 0 | - 0 0 0a', '- 0 0 0 | - 0 0 0a | - 0 0 0 | - 3 1 0a'),
      choir: Choir(sound: ChoirSound.soft, hall: 0.7, pump: 0.6, volume: 0.8), chords: ['0.3.7h h h h | h h h h | h h h h | h h h h', '0.3.8h h h h | h h h h | h h h h | h h h h', '0.5.8h h h h | h h h h | h h h h | h h h h', '0.3.7h h h h | h h h h | 1.5.8h h h h | h h h h']),
  _groove('Rave', 142, Kit.techno, {
    Drum.kick: '*---|*---|*---|*---', Drum.clap: '----|*---|----|*---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.hat: 'xo-o|xo-o|xo-o|xo-o', //
  }, {
    Drum.kick: '*---|*---|*---|*-x-', Drum.clap: '----|*---|----|*---', Drum.openHat: '--x-|--x-|--x-|----', Drum.hat: 'xo-o|xo-o|xo-o|xo--', Drum.snare: '----|----|--o-|oxx*', Drum.ride: 'x-x-|x-x-|x-x-|x-x-', //
  }, bass: Bass(sound: BassSound.acid, root: 31, cutoff: 0.5, resonance: 0.75, sweep: 0.5, pump: 0.5), lines: ('- 0 0 12s | 0 - 0a 0 | - 0 0 12s | 0 3 0a 0', '- 0 0 12s | 0 - 0a 0 | - 0 0 12s | 10s 7 3a 0'),
      choir: Choir(hall: 0.45, pump: 0.25), chords: ['0.3.7 - - 0.3.7 | - - 0.3.7 - | - - - - | - - - -', '0.3.8 - - 0.3.8 | - - 0.3.8 - | - - - - | - - - -', '2.5.10 - - 2.5.10 | - - 2.5.10 - | - - - - | - - - -', '2.5.10 - - 2.5.10 | - - 0.5.9h h | h h h h | h h - -']),
  _groove('Industrial', 145, Kit.industrial, {
    Drum.kick: '*---|*---|*---|*---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.highTom: '---o|----|-o--|--o-', Drum.clap: '----|x---|----|x---', //
  }, {
    Drum.kick: '*---|*---|*--x|*-x-', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.highTom: '---o|----|-o--|--o-', Drum.snare: '----|*---|----|*-ox', Drum.cowbell: '--o-|----|--o-|----', Drum.shaker: 'oxox|oxox|oxox|oxox', //
  }, bass: Bass(sound: BassSound.dark, root: 29, cutoff: 0.55, resonance: 0.6, sweep: 0.4, pump: 0.9), lines: ('- 0 0 0 | - 0 0 0 | - 0 0 0 | - 0 1 0a', '- 0 0 0 | - 0 0 0 | - 0 0 0 | - 1 6 1a')),
  _groove('Melodic Techno', 124, Kit.techno, {
    Drum.kick: '*---|*---|*---|*---', Drum.clap: '----|x---|----|x---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.shaker: 'o-oo|o-oo|o-oo|o-oo', //
  }, {
    Drum.kick: '*---|*---|*---|*---', Drum.clap: '----|x---|----|x--o', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.shaker: 'o-oo|o-oo|o-oo|o-oo', Drum.highTom: '----|----|---o|-o-x', Drum.lowTom: '----|----|----|--x-', //
  }, bass: Bass(sound: BassSound.hollow, root: 33, cutoff: 0.48, resonance: 0.35, sweep: 0.35, pump: 0.6), lines: ('0 - 0 12 | - 0 7 - | 0 - 0 12 | - 7 10 -', '0 - 0 12 | - 0 7 - | 0 - 0 12 | 10 7 5 3'),
      choir: Choir(sound: ChoirSound.women, hall: 0.65, pump: 0.5), chords: ['7.12h h h h | h h h h | 7.10h h h h | h h h h', '8.12h h h h | h h h h | 8.10h h h h | h h h h', '3.7h h h h | h h h h | 3.5h h h h | h h h h', '2.7h h h h | h h h h | 2.5h h h h | h h h h']),
  _groove('Trap', 140, Kit.tr808, {
    Drum.kick: '*---|----|--x-|----', Drum.clap: '----|----|*---|----', Drum.hat: 'x-o-|x-o-|x-oo|xoxo', //
  }, {
    Drum.kick: '*---|--x-|----|-x--', Drum.clap: '----|----|*---|----', Drum.snare: '----|----|----|---o', Drum.hat: 'xooo|x-o-|xoxo|xooo', Drum.openHat: '----|----|----|--x-', //
  }),
  _groove('Electro', 112, Kit.tr808, {
    Drum.kick: '*---|--x-|--x-|----', Drum.snare: '----|*---|----|*---', Drum.hat: 'xoxo|xoxo|xoxo|xoxo', Drum.cowbell: '--x-|-x--|----|----', //
  }, {
    Drum.kick: '*---|--x-|--x-|---x', Drum.snare: '----|*---|----|*---', Drum.clap: '----|x---|----|x-x-', Drum.hat: 'xoxo|xoxo|xoxo|xo--', Drum.openHat: '----|----|----|--x-', //
  }, bass: Bass(sound: BassSound.hollow, root: 33, cutoff: 0.5, resonance: 0.45, pump: 0.4), lines: ('0 - - 0 | - - 0 - | 3 - - 0 | - - 10 -', '0 - - 0 | - - 0 - | 3 - 5 - | 7s 5 3 -')),
  _groove('Lo-Fi', 78, Kit.lofi, {
    Drum.kick: '*---|---o|--x-|----', Drum.snare: '----|x---|----|x---', Drum.hat: 'x-x-|x-xo|x-x-|x-x-', //
  }, {
    Drum.kick: '*---|---o|-xx-|---o', Drum.snare: '----|x--o|-o--|x---', Drum.hat: 'x-x-|x-xo|x-x-|x---', Drum.openHat: '----|----|----|--x-', //
  }, swing: 0.6),
];

/// Pattern A is the groove, B the same with a small change for the end of a line. With four [chords] for the choir, A comes
/// three times, each time with another chord.
Beat _groove(String name, int bpm, Kit kit, Map<Drum, String> a, Map<Drum, String> b, {double swing = 0, Bass? bass, (String, String)? lines, Choir? choir, List<String>? chords}) => Beat(
  name: name,
  bpm: bpm,
  kit: kit,
  swing: swing,
  bass: bass,
  choir: choir,
  patterns: [
    for (final (i, (p, line)) in [if (chords != null) ...[(a, lines?.$1), (a, lines?.$1)], (a, lines?.$1), (b, lines?.$2)].indexed)
      Pattern(
        steps: {for (final e in p.entries) e.key: Pattern.parse(e.value)},
        bass: line == null ? null : Pattern.parseBass(line),
        choir: chords == null ? null : Pattern.parseChoir(chords[i]),
      ),
  ],
  chain: chords == null ? [0, 0, 0, 1] : [0, 1, 2, 3],
);
