/// Techno beats put together by chance, each with a bass line of its own.
///
/// Chance only chooses between things that belong to the style, so that every throw can be used: the bass drum stays on
/// the beat, the bass leaves room for it, and the notes come from one scale.
library;

import 'dart:math' as math;

import '../audio/bass.dart';
import '../audio/drums.dart';
import 'beat.dart';

/// The same [number] always gives the same beat. It is also part of the name, so beats that are kept do not replace each other.
///
/// The patterns are A: the beat, B: with one more instrument and another bass line, C: with a fill, D: the beat with a
/// crash to begin with. Together they last eight bars, as long as the filter of the bass takes to open and close.
Beat randomTechno(int number) {
  final chance = _Chance(number), kit = chance.of(0.75) ? Kit.tr909 : Kit.tr808;
  final a = <Drum, List<Hit>>{Drum.kick: Pattern.parse('*---|*---|*---|*---')};
  if (chance.of(0.25)) a[Drum.kick]![chance.pick(const [7, 11, 14, 15])] = Hit.soft;

  // Between the beats something open answers the bass drum.
  a[chance.of(0.8) ? Drum.openHat : Drum.ride] = Pattern.parse('--x-|--x-|--x-|--x-');
  if (chance.of(0.8)) a[Drum.hat] = Pattern.parse(chance.pick(const ['o--o|o--o|o--o|o--o', 'oxox|oxox|oxox|oxox', 'xo-o|xo-o|xo-o|xo-o', '-o-o|-o-o|-o-o|-o-o', 'o-oo|o-oo|o-oo|o-oo', '---o|-o--|---o|-o-o']));
  if (chance.of(0.8)) a[chance.pick(const [Drum.clap, Drum.clap, Drum.snare])] = Pattern.parse(chance.pick(const ['----|*---|----|*---', '----|x---|----|x---', '----|x---|----|x--o', '----|----|----|x---']));

  // One or two instruments go against the beat, a third one waits for pattern B.
  final extra = [Drum.rim, Drum.lowTom, Drum.highTom, Drum.cowbell, Drum.shaker]..shuffle(chance.random);
  for (final drum in extra.take(chance.of(0.5) ? 2 : 1)) {
    a[drum] = chance.scattered(drum);
  }
  final b = {...a, extra.last: chance.scattered(extra.last)};
  if (!a.containsKey(Drum.ride) && chance.of(0.5)) b[Drum.ride] = Pattern.parse(chance.pick(const ['x-o-|x-o-|x-o-|x-o-', 'x-x-|x-x-|x-x-|x-x-']));

  final fill = chance.pick(const [
    {Drum.kick: '*---|*---|*---|----', Drum.snare: '----|----|----|oxx*'},
    {Drum.kick: '*---|*---|*---|x-xx', Drum.snare: '----|----|oooo|xxx*'},
    {Drum.kick: '*---|*---|----|----', Drum.clap: '----|x---|--x-|x-xx'},
    {Drum.kick: '*---|*---|*---|*---', Drum.highTom: '----|----|--x-|xx--', Drum.lowTom: '----|----|----|--x*'},
  ]);
  final c = {...b, for (final e in fill.entries) e.key: Pattern.parse(e.value)};
  final d = {...a, Drum.crash: Pattern.parse('x---')};

  final (bass, line) = _bass(chance);
  final other = _varied(line, chance);
  return Beat(
    name: 'Techno $number',
    bpm: 126 + chance.random.nextInt(21),
    kit: kit,
    swing: chance.of(0.6) ? 0 : 0.1 + 0.05 * chance.random.nextInt(4),
    bass: bass,
    patterns: [for (final (steps, notes) in [(a, line), (b, other), (c, other), (d, line)]) Pattern(steps: _closed(steps), bass: notes)],
    chain: [3, 0, 0, 0, 1, 1, 1, 2],
  );
}

/// A closed hi-hat would cut off an open one on the same step.
Map<Drum, List<Hit>> _closed(Map<Drum, List<Hit>> steps) => {
  for (final MapEntry(:key, :value) in steps.entries) key: key != Drum.hat ? value : [for (final (i, h) in value.indexed) (steps[Drum.openHat]?[i] ?? Hit.none) == Hit.none ? h : Hit.none],
};

(Bass, List<BassStep>) _bass(_Chance chance) {
  final random = chance.random, root = 28 + random.nextInt(8);
  double between(double low, double high) => low + (high - low) * random.nextDouble();
  // The root counts most. Minor, or darker with the note right above the root.
  final scale = chance.of(0.5) ? const [0, 0, 0, 0, 3, 7, 10, 12] : const [0, 0, 0, 0, 1, 3, 7, 12];
  if (chance.of(0.35)) {
    // Acid: a dense line with accents and slides, also on the beat.
    final line = [for (var i = 0; i < 16; i++) chance.of(0.72) ? BassStep(chance.pick(scale), chance.of(0.25), chance.of(0.2)) : BassStep.none];
    line[0] = const BassStep(0, true);
    return (Bass(sound: chance.pick(const [BassSound.acid, BassSound.acid, BassSound.hollow]), root: root, cutoff: between(0.45, 0.6), resonance: between(0.6, 0.85), sweep: between(0.3, 0.65), pump: between(0.3, 0.5)), line);
  }
  // Rolling: always the same few steps between the beats, mostly on the root.
  final shape = chance.pick(const ['-xxx', '--x-', '--xx', '-x-x', '-xx-']);
  final line = [for (var i = 0; i < 16; i++) shape[i % 4] == 'x' ? BassStep(chance.of(0.85) ? 0 : chance.pick(scale), i % 4 == 3 && chance.of(0.3)) : BassStep.none];
  return (Bass(sound: chance.pick(const [BassSound.dark, BassSound.dark, BassSound.sub, BassSound.hollow]), root: root, cutoff: between(0.5, 0.68), resonance: between(0.35, 0.55), sweep: between(0.1, 0.45), pump: between(0.6, 0.85)), line);
}

/// The same line with another ending.
List<BassStep> _varied(List<BassStep> line, _Chance chance) {
  final next = [...line], ending = [for (var i = 9; i < 16; i++) if (line[i].note != null) i];
  for (final i in ending.reversed.take(2)) {
    next[i] = line[i].withNote(chance.pick([for (final n in const [0, 1, 3, 7, 10, 12]) if (n != line[i].note) n]));
  }
  return next;
}

class _Chance {
  _Chance(int number) : random = math.Random(number);

  final math.Random random;

  bool of(double share) => random.nextDouble() < share;
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];

  /// A few hits spread as evenly as sixteen steps allow (after Euclid), moved by chance and never on the bass drum.
  List<Hit> scattered(Drum drum) {
    if (drum == Drum.shaker) return Pattern.parse(pick(const ['o-oo|o-oo|o-oo|o-oo', 'oxox|oxox|oxox|oxox', '--o-|--oo|--o-|--oo']));
    final count = pick(const [3, 5, 7]), moved = random.nextInt(16);
    return [for (var i = 0; i < 16; i++) i % 4 != 0 && (i + moved) * count % 16 < count ? (of(0.4) ? Hit.normal : Hit.soft) : Hit.none];
  }
}
