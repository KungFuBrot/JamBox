/// The words of a song, as the user has pasted them. With times as in LRC files, "[01:23.45] ...", they follow exactly.
library;

class Lyrics {
  Lyrics._(this.lines, this.times);

  final List<String> lines;

  /// The second at which each line begins, or null if the text has no times.
  final List<double>? times;

  factory Lyrics.parse(String text) {
    final stamp = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
    final rows = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final timed = <(double, String)>[];
    for (final row in rows) {
      final line = row.replaceAll(stamp, '').trim();
      for (final m in stamp.allMatches(row)) {
        timed.add((int.parse(m[1]!) * 60 + int.parse(m[2]!) + (m[3] == null ? 0 : double.parse('0.${m[3]}')), line));
      }
    }
    if (timed.length >= 2) {
      timed.sort((a, b) => a.$1.compareTo(b.$1));
      return Lyrics._([for (final t in timed) t.$2], [for (final t in timed) t.$1]);
    }
    return Lyrics._([for (final r in rows) r.trimRight()], null);
  }

  bool get isEmpty => lines.every((l) => l.trim().isEmpty);

  /// Which line belongs to a moment. Without times the lines are spread over the song, which is only roughly right.
  int lineAt(double second, double seconds) {
    final known = times;
    if (known != null) {
      final i = known.lastIndexWhere((t) => t <= second + 0.05);
      return i < 0 ? 0 : i;
    }
    if (lines.isEmpty || seconds <= 0) return 0;
    return (second / seconds * lines.length).floor().clamp(0, lines.length - 1);
  }
}
