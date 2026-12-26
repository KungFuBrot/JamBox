/// A beat of the drum computer: up to four patterns and the order in which they are played.
library;

import 'dart:math' as math;

import '../audio/drums.dart';

/// How loud a step is.
enum Hit {
  none(0),
  soft(0.4),
  normal(0.75),
  accent(1);

  const Hit(this.velocity);
  final double velocity;
}

/// One or two bars.
class Pattern {
  Pattern({this.bars = 1, this.perBeat = 4, Map<Drum, List<Hit>>? steps}) : steps = {for (final d in Drum.values) d: _fit(steps?[d] ?? const [], bars * 4 * perBeat)};

  /// Steps per beat: 4 for sixteenths, 3 for triplets.
  final int bars, perBeat;
  final Map<Drum, List<Hit>> steps;

  int get length => bars * 4 * perBeat;
  bool get isEmpty => steps.values.every((s) => s.every((h) => h == Hit.none));

  static List<Hit> _fit(List<Hit> steps, int length) => [for (var i = 0; i < length; i++) i < steps.length ? steps[i] : Hit.none];

  Pattern copy() => Pattern(bars: bars, perBeat: perBeat, steps: steps);

  /// With one bar more or less. A new bar begins as a copy of the first.
  Pattern withBars(int count) => count == bars ? this : Pattern(bars: count, perBeat: perBeat, steps: {for (final e in steps.entries) e.key: count > bars ? [...e.value, ...e.value] : e.value});

  /// Every beat in four or in three steps, the hits where they fit best.
  Pattern withPerBeat(int count) {
    if (count == perBeat) return this;
    final next = Pattern(bars: bars, perBeat: count);
    for (final MapEntry(:key, :value) in steps.entries) {
      for (final (i, hit) in value.indexed) {
        if (hit == Hit.none) continue;
        final part = count == 3 ? const [0, 1, 1, 2][i % 4] : const [0, 1, 3][i % 3], at = i ~/ perBeat * count + part;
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
  };

  factory Pattern.fromJson(Map<String, Object?> json) {
    final steps = json['steps'];
    return Pattern(
      bars: ((json['bars'] as num?)?.toInt() ?? 1).clamp(1, 2),
      perBeat: json['perBeat'] == 3 ? 3 : 4,
      steps: {
        if (steps is Map)
          for (final d in Drum.values)
            if (steps[d.name] is String) d: parse(steps[d.name] as String),
      },
    );
  }

  /// "x--o" -> normal, none, none, soft; "*" is an accent.
  static List<Hit> parse(String text) => [for (final c in text.split('')) if (c != ' ' && c != '|') Hit.values[math.max(0, _signs.indexOf(c))]];
}

class Beat {
  Beat({this.name = '', this.bpm = 100, this.swing = 0, this.kit = Kit.studio, List<Pattern>? patterns, List<int>? chain, Map<Drum, double>? volumes, Set<Drum>? muted})
    : patterns = [for (var i = 0; i < 4; i++) patterns != null && i < patterns.length ? patterns[i] : Pattern()],
      chain = chain ?? [0],
      volumes = {for (final d in Drum.values) d: volumes?[d] ?? 1},
      muted = muted ?? {};

  static const slowest = 40, fastest = 240;

  String name;
  int bpm;

  /// 0 straight, 1 as in a shuffle: how much later every second sixteenth comes.
  double swing;
  Kit kit;

  /// Always four: A, B, C and D.
  final List<Pattern> patterns;

  /// Indexes of [patterns].
  List<int> chain;
  final Map<Drum, double> volumes;
  final Set<Drum> muted;

  Beat copy() => Beat.fromJson(toJson());

  /// When a step comes, in beats from the beginning of the pattern.
  double positionOf(Pattern pattern, int step) => step / pattern.perBeat + (pattern.perBeat == 4 && step.isOdd ? swing / 12 : 0);

  Map<String, Object?> toJson() => {
    'name': name,
    'bpm': bpm,
    'swing': swing,
    'kit': kit.name,
    'patterns': [for (final p in patterns) p.toJson()],
    'chain': chain,
    'volumes': {for (final e in volumes.entries) if (e.value != 1) e.key.name: e.value},
    'muted': [for (final d in muted) d.name],
  };

  factory Beat.fromJson(Map<String, Object?> json) {
    final patterns = json['patterns'], volumes = json['volumes'], muted = json['muted'], chain = json['chain'];
    return Beat(
      name: json['name'] as String? ?? '',
      bpm: ((json['bpm'] as num?)?.round() ?? 100).clamp(slowest, fastest),
      swing: ((json['swing'] as num?)?.toDouble() ?? 0).clamp(0, 1),
      kit: Kit.values.firstWhere((k) => k.name == json['kit'], orElse: () => Kit.studio),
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

/// Ready-made beats to start from.
final grooves = [
  _groove('Rock', 112, Kit.studio, {
    Drum.kick: 'x---|----|x-x-|----', Drum.snare: '----|*---|----|*---', Drum.hat: 'x-o-|x-o-|x-o-|x-o-', //
  }, {
    Drum.kick: 'x---|----|x-x-|----', Drum.snare: '----|*---|--xx|x---', Drum.highTom: '----|----|----|-xx-', Drum.lowTom: '----|----|----|---*', Drum.hat: 'x-o-|x-o-|x---|----', //
  }),
  _groove('Pop', 104, Kit.studio, {
    Drum.kick: 'x---|---x|--x-|----', Drum.snare: '----|*---|----|*---', Drum.hat: 'xoxo|xoxo|xoxo|xoxo', Drum.shaker: '--o-|--o-|--o-|--o-', //
  }, {
    Drum.kick: 'x---|---x|--x-|----', Drum.snare: '----|*---|----|*-xx', Drum.clap: '----|x---|----|x---', Drum.hat: 'xoxo|xoxo|xoxo|x---', Drum.openHat: '----|----|----|--x-', //
  }),
  _groove('Boom Bap', 88, Kit.lofi, {
    Drum.kick: 'x--x|----|--x-|----', Drum.snare: '----|*---|----|*--o', Drum.hat: 'x-x-|x-x-|x-x-|x-xo', //
  }, {
    Drum.kick: 'x--x|----|-xx-|---x', Drum.snare: '----|*--o|-o--|*---', Drum.hat: 'x-x-|x-x-|x-x-|x---', Drum.openHat: '----|----|----|--x-', //
  }, swing: 0.55),
  _groove('Trap', 140, Kit.tr808, {
    Drum.kick: 'x---|----|--x-|----', Drum.snare: '----|----|*---|----', Drum.clap: '----|----|x---|----', Drum.hat: 'x-x-|x-x-|x-xx|xxx-', //
  }, {
    Drum.kick: 'x---|--x-|--x-|-x--', Drum.snare: '----|----|*---|----', Drum.clap: '----|----|x---|----', Drum.hat: 'xxxx|x-x-|xxxx|xxxx', Drum.openHat: '----|----|----|--x-', //
  }),
  _groove('House', 124, Kit.tr909, {
    Drum.kick: '*---|*---|*---|*---', Drum.clap: '----|x---|----|x---', Drum.hat: 'o-o-|o-o-|o-o-|o-o-', Drum.openHat: '--x-|--x-|--x-|--x-', //
  }, {
    Drum.kick: '*---|*---|*---|*---', Drum.clap: '----|x---|----|x-xx', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.shaker: 'xoxo|xoxo|xoxo|xoxo', Drum.rim: '---x|--x-|-x--|x---', //
  }),
  _groove('Disco', 118, Kit.studio, {
    Drum.kick: '*---|*---|*---|*---', Drum.snare: '----|x---|----|x---', Drum.openHat: '--x-|--x-|--x-|--x-', Drum.hat: 'x---|x---|x---|x---', //
  }, {
    Drum.kick: '*---|*---|*---|*---', Drum.snare: '----|x---|----|xxxx', Drum.openHat: '--x-|--x-|--x-|----', Drum.hat: 'x---|x---|x---|x---', Drum.cowbell: 'x-xx|-xx-|x-xx|-xx-', //
  }),
  _groove('Funk', 98, Kit.studio, {
    Drum.kick: '*-x-|----|--x-|-x--', Drum.snare: '----|*--o|-o-o|*--o', Drum.hat: 'xoxo|xoxo|xoxo|xoxo', //
  }, {
    Drum.kick: '*-x-|---x|--x-|-x--', Drum.snare: '-o--|*--o|-o-o|*-xx', Drum.hat: 'xoxo|xo--|xoxo|xoxo', Drum.openHat: '----|--x-|----|----', //
  }, swing: 0.15),
  _groove('Reggae', 76, Kit.studio, {
    Drum.kick: '----|----|*---|----', Drum.rim: '----|----|x---|----', Drum.hat: 'x-xo|x-xo|x-xo|x-xo', //
  }, {
    Drum.kick: '----|----|*---|----', Drum.rim: '---x|--x-|x---|----', Drum.hat: 'x-xo|x-xo|x-xo|x---', Drum.openHat: '----|----|----|--x-', //
  }, swing: 0.5),
  _groove('Bossa Nova', 128, Kit.studio, {
    Drum.kick: 'x--x|x--x|x--x|x--x', Drum.rim: 'x--x|--x-|--x-|-x--', Drum.hat: 'xoxo|xoxo|xoxo|xoxo', //
  }, {
    Drum.kick: 'x--x|x--x|x--x|x--x', Drum.rim: '--x-|x---|x--x|--x-', Drum.shaker: 'xoxo|xoxo|xoxo|xoxo', //
  }),
  _groove('Blues Shuffle', 92, Kit.studio, {
    Drum.kick: 'x--|--x|x--|---', Drum.snare: '---|*--|---|*--', Drum.ride: 'x-x|x-x|x-x|x-x', //
  }, {
    Drum.kick: 'x--|--x|x--|---', Drum.snare: '---|*--|--x|*xx', Drum.ride: 'x-x|x-x|x-x|x--', //
  }, perBeat: 3),
  _groove('Metal', 160, Kit.studio, {
    Drum.kick: 'xxxx|xxxx|xxxx|xxxx', Drum.snare: '----|*---|----|*---', Drum.ride: 'x---|x---|x---|x---', //
  }, {
    Drum.kick: 'x-xx|x-xx|x-xx|x-xx', Drum.snare: '----|*---|----|*-xx', Drum.crash: 'x---|----|x---|----', //
  }),
  _groove('Slow', 68, Kit.studio, {
    Drum.kick: 'x---|----|x-o-|----', Drum.rim: '----|x---|----|x---', Drum.hat: 'x-o-|x-o-|x-o-|x-o-', //
  }, {
    Drum.kick: 'x---|----|x-o-|--o-', Drum.snare: '----|x---|----|x---', Drum.hat: 'x-o-|x-o-|x-o-|x-o-', Drum.crash: 'o---|----|----|----', //
  }),
];

/// Pattern A is the groove, B the same with a small change for the end of a line.
Beat _groove(String name, int bpm, Kit kit, Map<Drum, String> a, Map<Drum, String> b, {double swing = 0, int perBeat = 4}) => Beat(
  name: name,
  bpm: bpm,
  kit: kit,
  swing: swing,
  patterns: [
    for (final p in [a, b]) Pattern(perBeat: perBeat, steps: {for (final e in p.entries) e.key: Pattern.parse(e.value)}),
  ],
  chain: [0, 0, 0, 1],
);
