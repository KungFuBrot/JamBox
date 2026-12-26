/// MIDI files (.mid): notes of all instruments, without strings and frets.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../music/score.dart';
import 'sheet.dart';

Sheet readMidi(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  if (bytes.length < 14 || String.fromCharCodes(bytes, 0, 4) != 'MThd') throw const BadFile('not a MIDI file');
  final division = data.getUint16(12);
  if (division & 0x8000 != 0 || division == 0) throw const BadFile('time code');
  final tempos = <(int, double)>[], signatures = <(int, int, int)>[(0, 4, 4)], parts = <(int, int), _Part>{};
  final sheet = Sheet();
  var end = 0;

  var chunk = 8 + data.getUint32(4);
  for (var index = 0; chunk + 8 <= bytes.length; index++) {
    final start = chunk + 8, stop = math.min(bytes.length, start + data.getUint32(chunk + 4));
    final isTrack = String.fromCharCodes(bytes, chunk, chunk + 4) == 'MTrk';
    chunk = stop;
    if (!isTrack) continue;
    var at = start, tick = 0, status = 0, name = '';
    final sounding = <int, List<(int, int)>>{};
    int next() {
      if (at >= stop) throw const BadFile('unexpected end');
      return bytes[at++];
    }

    int variable() {
      var value = 0;
      for (var i = 0; i < 4; i++) {
        final b = next();
        value = value << 7 | b & 0x7f;
        if (b < 0x80) break;
      }
      return value;
    }

    _Part part(int channel) => parts.putIfAbsent((index, channel), () => _Part(channel));
    try {
      while (at < stop) {
        tick += variable();
        var first = next();
        if (first == 0xff) {
          final kind = next(), length = variable(), from = at;
          at = math.min(stop, at + length);
          if (kind == 0x2f) break;
          if (kind == 0x51 && length == 3) {
            final micros = bytes[from] << 16 | bytes[from + 1] << 8 | bytes[from + 2];
            if (micros > 0) tempos.add((tick, 60e6 / micros));
          } else if (kind == 0x58 && length >= 2) {
            signatures.add((tick, math.max(1, bytes[from]), 1 << math.min(6, bytes[from + 1])));
          } else if (kind == 0x03) {
            name = String.fromCharCodes(bytes.sublist(from, at)).trim();
            if (index == 0) sheet.title = name;
          }
          continue;
        }
        if (first == 0xf0 || first == 0xf7) {
          at += variable();
          continue;
        }
        if (first >= 0x80) {
          status = first;
          first = next();
        } else if (status < 0x80) {
          throw const BadFile('no status');
        }
        final channel = status & 15, kind = status >> 4;
        if (kind == 0xc) {
          part(channel).program ??= first;
        } else if (kind != 0xd) {
          final second = next();
          if (kind == 9 && second > 0) {
            sounding.putIfAbsent(channel << 7 | first, () => []).add((tick, second));
          } else if (kind == 8 || kind == 9) {
            final open = sounding[channel << 7 | first];
            if (open != null && open.isNotEmpty) {
              final (from, velocity) = open.removeAt(0);
              part(channel).notes.add(TabNote(from / division, math.max(tick - from, 1) / division, first & 127, velocity: velocity / 127));
              end = math.max(end, tick);
            }
          }
        }
      }
    } on BadFile {
      // The rest of the track is damaged; keep what could be read.
    }
    for (final p in parts.entries) {
      if (p.key.$1 == index && p.value.name.isEmpty) p.value.name = name;
    }
  }

  // Bars
  signatures.sort((a, b) => a.$1.compareTo(b.$1));
  final starts = <double>[];
  var tick = 0.0, s = 0;
  while (tick < end && sheet.bars.length < 5000) {
    while (s + 1 < signatures.length && signatures[s + 1].$1 <= tick) {
      s++;
    }
    final bar = SheetBar(signatures[s].$2, signatures[s].$3);
    sheet.bars.add(bar);
    starts.add(tick / division);
    tick += bar.length * division;
  }
  if (sheet.bars.isEmpty) throw const BadFile('no notes');
  int barAt(double position) {
    var low = 0, high = starts.length - 1;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      starts[middle] <= position + 1e-6 ? low = middle : high = middle - 1;
    }
    return low;
  }

  tempos.sort((a, b) => a.$1.compareTo(b.$1));
  if (tempos.isNotEmpty) sheet.tempo = tempos.first.$2;
  for (final (at, bpm) in tempos) {
    final position = at / division, bar = barAt(position);
    sheet.bars[bar].tempos.add((math.max(0, position - starts[bar]), bpm));
  }
  for (final part in parts.values) {
    if (part.notes.isEmpty) continue;
    final drums = part.channel == 9, program = part.program ?? 0;
    final track = SheetTrack(part.name.isEmpty ? '' : part.name, program: program, drums: drums);
    for (final n in part.notes) {
      final bar = barAt(n.at);
      track.add(bar, TabNote(n.at - starts[bar], n.length, n.pitch, velocity: n.velocity));
    }
    sheet.tracks.add(track);
  }
  return sheet;
}

class _Part {
  _Part(this.channel);
  final int channel;
  int? program;
  String name = '';
  final notes = <TabNote>[];
}
