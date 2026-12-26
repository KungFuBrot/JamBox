/// Finds strings and frets for notes of which only the pitch is known.
library;

import 'dart:math' as math;

import 'score.dart';
import 'shapes.dart';

const _frets = 19;

/// The same notes with a string and a fret each, so that the hand has to move as little as possible.
/// Notes that no string has are moved by octaves; notes too many for one hand are left out.
List<TabNote> findFrets(List<TabNote> notes, {List<int> tuning = standardTuning, int capo = 0}) {
  final low = tuning.reduce(math.min) + capo, high = tuning.reduce(math.max) + _frets;
  final groups = <List<TabNote>>[];
  for (final note in notes) {
    var pitch = note.pitch;
    while (pitch < low) {
      pitch += 12;
    }
    while (pitch > high) {
      pitch -= 12;
    }
    final fitting = TabNote(note.at, note.length, pitch, velocity: note.velocity, ways: note.ways, bend: note.bend);
    if (groups.isNotEmpty && (groups.last.first.at - note.at).abs() < 0.03) {
      if (groups.last.every((n) => n.pitch != pitch)) groups.last.add(fitting);
    } else {
      groups.add([fitting]);
    }
  }

  // Several good grips per moment, then the easiest way through all of them.
  final layers = <List<_Grip>>[];
  for (final (i, group) in groups.indexed) {
    var grips = _grips(group, tuning, capo);
    // Too many at once: the quiet ones have to go, but not the lowest and the highest.
    while (grips.isEmpty && group.length > 1) {
      final sorted = [...group]..sort((a, b) => a.pitch - b.pitch);
      final inner = sorted.length > 2 ? sorted.sublist(1, sorted.length - 1) : sorted;
      group.remove(inner.reduce((a, b) => a.velocity <= b.velocity ? a : b));
      grips = _grips(group, tuning, capo);
    }
    if (i > 0) {
      final before = layers.last, gap = group.first.at - groups[i - 1].first.at;
      // With more time the hand gets further.
      final haste = 1 / (0.6 + gap);
      for (final g in grips) {
        var best = double.infinity;
        for (final (k, b) in before.indexed) {
          final move = g.hand == null || b.hand == null ? 0.0 : (g.hand! - b.hand!).abs();
          final cost = b.total + move * 0.55 * haste;
          if (cost < best) {
            best = cost;
            g.from = k;
          }
        }
        // Open strings leave the hand where it was.
        g.hand ??= before[g.from].hand;
        g.total = best + g.cost;
      }
    }
    layers.add(grips);
  }
  final out = <TabNote>[];
  var k = layers.isEmpty || layers.last.isEmpty ? -1 : [for (var i = 0; i < layers.last.length; i++) i].reduce((a, b) => layers.last[a].total <= layers.last[b].total ? a : b);
  for (var i = layers.length - 1; i >= 0 && k >= 0; i--) {
    final grip = layers[i][k];
    for (final (n, note) in groups[i].indexed) {
      out.add(note.on(grip.strings[n], note.pitch - tuning[grip.strings[n]] - capo));
    }
    k = grip.from;
  }
  return out..sort((a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.string - b.string);
}

class _Grip {
  _Grip(this.strings, this.hand, this.cost) : total = cost;

  final List<int> strings;

  /// Where the hand is, null for open strings only.
  double? hand;
  final double cost;
  double total;
  int from = 0;
}

List<_Grip> _grips(List<TabNote> group, List<int> tuning, int capo) {
  final found = <_Grip>[], strings = List.filled(group.length, -1);
  void place(int n, int used, int low, int high) {
    if (n == group.length) {
      final open = low > high;
      var pressed = 0, sum = 0;
      for (var i = 0; i < n; i++) {
        final f = group[i].pitch - tuning[strings[i]] - capo;
        if (f > 0) pressed++;
        sum += f;
      }
      final hand = open ? null : low.toDouble();
      found.add(_Grip([...strings], hand, (open ? 0 : (high - low) * 0.45 + low * 0.09) + sum / n * 0.02 + math.max(0, pressed - 4) * 0.8));
      return;
    }
    for (var s = 0; s < tuning.length; s++) {
      final f = group[n].pitch - tuning[s] - capo;
      if (used & (1 << s) != 0 || f < 0 || f > _frets) continue;
      final l = f == 0 ? low : math.min(low, f), h = f == 0 ? high : math.max(high, f);
      if (h - l > 4) continue;
      strings[n] = s;
      place(n + 1, used | (1 << s), l, h);
    }
  }

  place(0, 0, 99, 0);
  found.sort((a, b) => a.cost.compareTo(b.cost));
  return found.take(16).toList();
}
