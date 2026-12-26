/// A song: tablature, chords or words, and everything needed to practise it.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../analysis/signal.dart';
import '../audio/song_player.dart';
import '../library.dart';
import '../music/accompany.dart';
import '../music/lyrics.dart';
import '../music/score.dart';
import 'chord_diagram.dart';
import 'look.dart';
import 'motion.dart';
import 'song_sheets.dart';
import 'songs_page.dart';
import 'tab_view.dart';
import 'texts.dart';

enum _View { tab, chords, words }

class SongPage extends StatefulWidget {
  const SongPage({super.key, required this.library, required this.open});

  final Library library;
  final OpenSong open;

  @override
  State<SongPage> createState() => _SongPageState();
}

class _SongPageState extends State<SongPage> {
  late var _view = widget.open.track.notes.isEmpty && widget.open.track.chords.isNotEmpty ? _View.chords : _View.tab;

  /// The first bar of a part to repeat, while its end is still being chosen.
  int? _from;
  bool _choosing = false, _soundMissing = false;

  Library get _library => widget.library;
  OpenSong get _open => widget.open;
  Song get _song => _open.song;
  SongPlayer get _player => _library.player;

  @override
  void initState() {
    super.initState();
    _library.stage.silence();
    _player
      ..setRecording(null)
      ..loop = null
      ..beat = null
      ..position.value = 0
      ..load(_open.score, tuning: _open.transcript?.tuning ?? 0)
      ..speed = _song.speed
      ..recordingVolume = 1;
    if (_song.kind == SongKind.recording) {
      // First the original alone; the guitar can be added.
      for (final t in _open.score.tracks) {
        _player.setVolume(t, 0);
      }
      unawaited(_loadSound());
    }
  }

  Future<void> _loadSound() async {
    try {
      final sound = await _library.soundOf(_song);
      if (!mounted) return;
      _player.setRecording(sound);
      setState(() => _peaks = _loudness(sound));
    } on Object catch (e) {
      debugPrint('sound: $e');
      if (mounted) setState(() => _soundMissing = true);
    }
  }

  @override
  void dispose() {
    _player
      ..stop()
      ..setRecording(null);
    super.dispose();
  }

  /// Loudness along the song: at first guessed from the notes, then from the recording itself.
  late List<double> _peaks = _guess();

  List<double> _guess() {
    const count = 110;
    final score = _open.score, sums = List.filled(count, 0.0), seconds = math.max(1.0, score.seconds);
    for (final track in score.tracks) {
      for (final n in track.notes) {
        final i = (score.time.secondsAt(n.at) / seconds * count).floor();
        if (i >= 0 && i < count) sums[i] += n.velocity;
        if (i >= 0 && i + 1 < count) sums[i + 1] += n.velocity * 0.4;
      }
    }
    return _scaled(sums);
  }

  static List<double> _scaled(List<double> values) {
    final top = values.fold(1e-9, math.max);
    return [for (final v in values) math.pow(v / top, 0.7).toDouble()];
  }

  static List<double> _loudness(Pcm sound) {
    const count = 160, looks = 400;
    final piece = sound.samples.length ~/ count;
    return _scaled([
      for (var i = 0; i < count; i++) [for (var k = 0; k < looks; k++) sound.samples[i * piece + k * piece ~/ looks].abs()].fold(0, (a, b) => a + b) / looks,
    ]);
  }

  int _beatNow = 0;

  /// 1 on every beat, then falling.
  double _pulse() {
    if (!_player.playing) return 0;
    final at = _player.position.value, score = _open.score, bar = score.bars[score.barAt(at)], step = SongPlayer.beatsOf(bar);
    final i = step.lastIndexWhere((b) => b <= at + 1e-6);
    if (i < 0) return 0;
    _beatNow = i;
    return math.exp(-(at - step[i]) * 4.5);
  }

  bool get _waiting => _song.kind == SongKind.recording && !_player.hasRecording && !_soundMissing;

  void _setSpeed(double speed) {
    final next = ((speed * 20).round() / 20).clamp(SongPlayer.slowest, SongPlayer.fastest).toDouble();
    _player.speed = next;
    _library.change(() => _song.speed = next);
  }

  void _loopButton() {
    if (_player.loop != null) {
      _player.loop = null;
      setState(() => _choosing = false);
    } else {
      setState(() {
        _choosing = !_choosing;
        _from = null;
      });
    }
  }

  void _chooseBar(int bar) {
    final from = _from;
    if (from == null) return setState(() => _from = bar);
    final bars = _open.score.bars, a = math.min(from, bar), b = math.max(from, bar);
    _player.loop = (bars[a].at, bars[b].end);
    if (!_player.playing) _player.seek(bars[a].at);
    setState(() => _choosing = false);
  }

  void _chord(ChordMark mark) => showChord(context, _open, mark);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_open, _player, _library]),
    builder: (context, _) {
      final t = Texts.of(context), track = _open.track, artist = _library.artistOf(_song);
      final narrow = MediaQuery.sizeOf(context).height < 560;
      return Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(
            children: [
              artOf(_song, size: 38),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _library.titleOf(_song),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    if (artist.isNotEmpty)
                      Text(
                        artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: Palette.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            PopupMenuButton<VoidCallback>(
              tooltip: t('Mehr', 'More'),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                if (_open.transcript != null) PopupMenuItem(value: () => showCorrections(context, _open), child: Text(t('Takt korrigieren', 'Correct the beat'))),
                PopupMenuItem(value: _editWords, child: Text(_song.lyrics.isEmpty ? t('Liedtext einfügen', 'Paste the lyrics') : t('Liedtext ändern', 'Change the lyrics'))),
                PopupMenuItem(value: () => renameSong(context, _library, _song), child: Text(t('Umbenennen', 'Rename'))),
                PopupMenuItem(value: _delete, child: Text(t('Löschen', 'Delete'))),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Choice<_View>(
                      selected: _view,
                      options: {_View.tab: 'Tab', _View.chords: t('Akkorde', 'Chords'), _View.words: t('Text', 'Lyrics')},
                      onChanged: (v) => setState(() => _view = v),
                    ),
                  ),
                ],
              ),
            ),
            if (_view != _View.words && track.chords.isNotEmpty && !narrow) NowPlaying(track: track, position: _player.position, onChord: _chord),
            if (_choosing) _hint(context),
            Expanded(
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: calm(context) ? 0 : 240),
                switchInCurve: Curves.easeOutCubic,
                child: KeyedSubtree(
                  key: ValueKey(_view),
                  child: switch (_view) {
                    _View.tab => TabView(
                      score: _open.score,
                      track: track,
                      position: _player.position,
                      playing: _player.playing,
                      loop: _player.loop,
                      onSeek: _player.seek,
                      onBar: _choosing ? _chooseBar : null,
                      onChord: _chord,
                      top: _trackLine(context),
                    ),
                    _View.chords =>
                      track.chords.isEmpty
                          ? Center(
                              child: EmptyNote(icon: Icons.music_off, title: t('In dieser Spur stehen keine Akkorde.', 'This track has no chords.')),
                            )
                          : ChordChart(score: _open.score, track: track, position: _player.position, loop: _player.loop, onSeek: _player.seek, onBar: _choosing ? _chooseBar : null, onChord: _chord),
                    _View.words => WordsView(text: _song.lyrics, score: _open.score, player: _player, onEdit: _editWords),
                  },
                ),
              ),
            ),
            _controls(context),
          ],
        ),
      );
    },
  );

  Widget _hint(BuildContext context) {
    final t = Texts.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(color: Palette.tint, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _from == null ? t('Tippe auf den ersten Takt, der wiederholt werden soll.', 'Tap the first bar to repeat.') : t('Und jetzt auf den letzten.', 'And now the last one.'),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          TextButton(onPressed: () => setState(() => _choosing = false), child: Text(t('Abbrechen', 'Cancel'))),
        ],
      ),
    );
  }

  /// Which track is shown, and how the accompaniment is played.
  Widget _trackLine(BuildContext context) {
    final t = Texts.of(context), track = _open.track, score = _open.score, note = track.capo > 0 || !track.drums;
    final own = _open.arranged && track == score.tracks.last;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PillRow(
            padding: 0,
            children: [
              if (score.tracks.length > 1) Pill(trackName(t, track, _song.track), icon: Icons.queue_music, selected: false, onTap: () => showMixerOf(context, _open)),
              if (own) Pill(t(_song.style.de, _song.style.en), icon: Icons.back_hand_outlined, selected: false, onTap: () => showArrangement(context, _open)),
              if (_open.arranged)
                Pill(
                  _song.capo == 0 ? t('Kapo', 'Capo') : t('Kapo ${_song.capo}', 'Capo ${_song.capo}'),
                  icon: Icons.vertical_align_bottom,
                  selected: _song.capo > 0,
                  onTap: () => showArrangement(context, _open),
                ),
            ],
          ),
          if (note)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TuningNote(track: track),
            ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context) {
    final t = Texts.of(context), score = _open.score, first = math.min(0.0, score.time.positionAt(0)), slow = _player.speed;
    return Container(
      decoration: const BoxDecoration(
        color: Palette.surface,
        border: Border(top: BorderSide(color: Palette.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _Clock(position: _player.position, text: (at) => t.clock(score.time.secondsAt(at))),
                  Expanded(
                    child: WaveSeek(
                      peaks: _peaks,
                      position: _player.position,
                      fraction: (at) => score.time.secondsAt(at) / math.max(1, score.seconds),
                      onSeek: (v) => _player.seek(math.max(first, score.time.positionAt(v * score.seconds))),
                      label: (at) => t.clock(score.time.secondsAt(at)),
                      loop: _player.loop,
                    ),
                  ),
                  SizedBox(
                    width: 46,
                    child: Text(
                      t.clock(score.seconds),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, color: Palette.muted, fontFeatures: figures),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  IconButton(
                    tooltip: _player.loop == null ? t('Abschnitt wiederholen', 'Repeat a part') : t('Wiederholung beenden', 'End the repetition'),
                    isSelected: _player.loop != null || _choosing,
                    icon: const Icon(Icons.repeat),
                    selectedIcon: const Icon(Icons.repeat_on, color: Palette.accent),
                    onPressed: _loopButton,
                  ),
                  // On very small phones it is only in the mixer.
                  if (MediaQuery.sizeOf(context).width >= 360)
                    IconButton(
                      tooltip: t('Metronom', 'Metronome'),
                      isSelected: _player.clickVolume > 0,
                      icon: const Icon(Icons.timer_outlined),
                      selectedIcon: const Icon(Icons.timer, color: Palette.accent),
                      onPressed: () => _player.clickVolume = _player.clickVolume > 0 ? 0 : 0.8,
                    ),
                  const Spacer(),
                  _waiting
                      ? const SizedBox.square(
                          dimension: 60,
                          child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 3)),
                        )
                      : PulseRing(
                          source: _player.position,
                          level: _pulse,
                          color: () => Palette.beats[_beatNow % 4],
                          child: PlayButton(playing: _player.playing, label: _player.playing ? t('Stopp', 'Stop') : t('Abspielen', 'Play'), onTap: _player.toggle),
                        ),
                  const Spacer(),
                  Container(
                    height: 48,
                    decoration: BoxDecoration(color: Palette.raised, borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      children: [
                        _small(Icons.remove, t('Langsamer', 'Slower'), slow > SongPlayer.slowest ? () => _setSpeed(slow - 0.05) : null),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => showSpeed(context, _player, _setSpeed),
                          child: SizedBox(
                            width: 52,
                            height: 48,
                            child: Center(
                              child: Text(
                                t.percent(slow),
                                semanticsLabel: '${t('Tempo', 'Speed')} ${t.percent(slow)}',
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, fontFeatures: figures, color: slow == 1 ? Palette.text : Palette.accent),
                              ),
                            ),
                          ),
                        ),
                        _small(Icons.add, t('Schneller', 'Faster'), slow < SongPlayer.fastest ? () => _setSpeed(slow + 0.05) : null),
                      ],
                    ),
                  ),
                  IconButton(tooltip: t('Mischpult', 'Mixer'), icon: const Icon(Icons.tune), onPressed: () => showMixerOf(context, _open)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _small(IconData icon, String label, VoidCallback? onTap) =>
      IconButton(tooltip: label, iconSize: 20, constraints: const BoxConstraints(minWidth: 38, minHeight: 48), padding: EdgeInsets.zero, icon: Icon(icon), onPressed: onTap);

  Future<void> _editWords() async {
    final text = await editWords(context, _song.lyrics);
    if (text == null) return;
    _library.change(() => _song.lyrics = text);
    if (text.isNotEmpty && mounted) setState(() => _view = _View.words);
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    if (await deleteSong(context, _library, _song)) navigator.pop();
  }
}

/// The chord that sounds now, large, and the one that comes next.
class NowPlaying extends StatelessWidget {
  const NowPlaying({super.key, required this.track, required this.position, required this.onChord});

  final Track track;
  final ValueNotifier<double> position;
  final ValueChanged<ChordMark> onChord;

  @override
  Widget build(BuildContext context) => _Selected<(int, int)>(
    source: position,
    // Only what changes the picture: the chord, and the beats until the next one.
    select: (at) {
      final i = track.chords.lastIndexWhere((c) => c.at <= at + 0.05), next = i + 1 < track.chords.length ? track.chords[i + 1].at : null;
      return (i, next == null ? 0 : (next - at).ceil());
    },
    builder: (context, value) {
      final t = Texts.of(context);
      final (i, left) = value;
      final now = i < 0 ? null : track.chords[i], next = i + 1 < track.chords.length ? track.chords[i + 1] : null;
      return Container(
        height: 108,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        decoration: BoxDecoration(
          color: Palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Palette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          foregroundPainter: _UntilPainter(position, now?.at ?? 0, next?.at),
          child: Row(
            children: [
              Expanded(flex: 3, child: now == null ? const SizedBox() : _side(t, now, large: true)),
              Container(width: 1, height: 72, color: Palette.border),
              Expanded(flex: 2, child: next == null ? const SizedBox() : _side(t, next, large: false, caption: left <= 0 ? '' : (left > 8 ? t('danach', 'next') : t('in $left', 'in $left')))),
            ],
          ),
        ),
      );
    },
  );

  Widget _side(Texts t, ChordMark mark, {required bool large, String caption = ''}) {
    final shape = mark.shape ?? (mark.chord == null ? null : gripFor(mark.chord!, const {}));
    return InkWell(
      onTap: () => onChord(mark),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (caption.isNotEmpty) Text(caption, style: labelText),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Swap(
                      child: Text(
                        t.mark(mark),
                        key: ValueKey(mark.name),
                        style: TextStyle(fontSize: large ? 38 : 22, height: 1.15, fontWeight: FontWeight.w700, color: large ? Palette.accent : Palette.text),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (shape != null) ChordDiagram(shape, width: large ? 78 : 52, fingers: large, color: large ? Palette.accent : Palette.muted),
          ],
        ),
      ),
    );
  }
}

/// A line below the chords that runs full until the next one.
class _UntilPainter extends CustomPainter {
  _UntilPainter(this.position, this.from, this.to) : super(repaint: position);

  final ValueNotifier<double> position;
  final double from;
  final double? to;

  @override
  void paint(Canvas canvas, Size size) {
    final end = to;
    if (end == null || end <= from) return;
    final v = ((position.value - from) / (end - from)).clamp(0.0, 1.0), bar = Rect.fromLTWH(0, size.height - 3, size.width * v, 3);
    if (bar.width > 0) canvas.drawRect(bar, Paint()..shader = const LinearGradient(colors: [Color(0xFFF4604F), Palette.accent]).createShader(Rect.fromLTWH(0, 0, size.width, 1)));
  }

  @override
  bool shouldRepaint(_UntilPainter old) => old.from != from || old.to != to;
}

/// The time that has passed; draws itself anew only once a second.
class _Clock extends StatelessWidget {
  const _Clock({required this.position, required this.text});

  final ValueNotifier<double> position;
  final String Function(double) text;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 46,
    child: _Selected<String>(
      source: position,
      select: text,
      builder: (context, now) => Text(
        now,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, fontFeatures: figures),
      ),
    ),
  );
}

/// Rebuilds only when the part of a value that matters has changed.
class _Selected<T> extends StatefulWidget {
  const _Selected({super.key, required this.source, required this.select, required this.builder});

  final ValueNotifier<double> source;
  final T Function(double) select;
  final Widget Function(BuildContext, T) builder;

  @override
  State<_Selected<T>> createState() => _SelectedState<T>();
}

class _SelectedState<T> extends State<_Selected<T>> {
  late T _value = widget.select(widget.source.value);

  void _check() {
    final next = widget.select(widget.source.value);
    if (next != _value) setState(() => _value = next);
  }

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_check);
  }

  @override
  void didUpdateWidget(_Selected<T> old) {
    super.didUpdateWidget(old);
    _value = widget.select(widget.source.value);
  }

  @override
  void dispose() {
    widget.source.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

/// All bars with their chords, four in a row, as band musicians write them down.
class ChordChart extends StatefulWidget {
  const ChordChart({super.key, required this.score, required this.track, required this.position, required this.onSeek, required this.onBar, required this.onChord, this.loop});

  final Score score;
  final Track track;
  final ValueNotifier<double> position;
  final ValueChanged<double> onSeek;
  final ValueChanged<int>? onBar;
  final ValueChanged<ChordMark> onChord;
  final (double, double)? loop;

  @override
  State<ChordChart> createState() => _ChordChartState();
}

class _ChordChartState extends State<ChordChart> {
  final _scroll = ScrollController();
  static const _height = 62.0;
  int _row = -1, _columns = 4;

  @override
  void initState() {
    super.initState();
    widget.position.addListener(_follow);
  }

  @override
  void dispose() {
    widget.position.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  void _follow() {
    if (!_scroll.hasClients) return;
    final row = widget.score.barAt(widget.position.value) ~/ _columns;
    if (row == _row) return;
    _row = row;
    unawaited(_scroll.animateTo((row * _height - _height).clamp(0, _scroll.position.maxScrollExtent).toDouble(), duration: const Duration(milliseconds: 350), curve: Curves.easeInOut));
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), score = widget.score;
    final marks = <int, List<ChordMark>>{};
    for (final c in widget.track.chords) {
      marks.putIfAbsent(score.barAt(c.at), () => []).add(c);
    }
    return LayoutBuilder(
      builder: (context, size) {
        _columns = size.maxWidth > 620 ? 8 : 4;
        return _Selected<int>(
          source: widget.position,
          select: score.barAt,
          builder: (context, now) => GridView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: _columns, mainAxisExtent: _height),
            itemCount: score.bars.length,
            itemBuilder: (context, i) {
              final bar = score.bars[i], own = marks[i] ?? const <ChordMark>[], loop = widget.loop;
              final inside = loop != null && bar.at >= loop.$1 - 0.01 && bar.end <= loop.$2 + 0.01;
              // A chord that goes on from the bar before is shown weakly.
              final before = own.isEmpty || own.first.at > bar.at + 0.05 ? widget.track.chords.where((c) => c.at < bar.at + 0.05).lastOrNull : null;
              return Semantics(
                button: true,
                label: '${t('Takt', 'Bar')} ${i + 1}: ${own.isEmpty ? (before == null ? '' : t.mark(before)) : own.map(t.mark).join(', ')}',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onBar == null ? widget.onSeek(bar.at) : widget.onBar!(i),
                  onLongPress: () {
                    final c = own.firstOrNull ?? before;
                    if (c != null) widget.onChord(c);
                  },
                  child: AnimatedContainer(
                    duration: Duration(milliseconds: i == now ? 80 : 450),
                    margin: const EdgeInsets.all(2),
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
                    decoration: BoxDecoration(
                      color: i == now ? Palette.tint : (inside ? const Color(0x12FF9D42) : Palette.surface),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: i == now ? Palette.accent : Palette.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bar.section ?? '${i + 1}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: bar.section == null ? Palette.muted : Palette.beats[2]),
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              children: [
                                if (before != null)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Text(
                                      own.isEmpty ? '%' : t.mark(before),
                                      style: const TextStyle(fontSize: 19, color: Color(0x99A3ABBB), fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                for (final c in own)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Text(t.mark(c), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// The words of the song, which scroll along.
class WordsView extends StatefulWidget {
  const WordsView({super.key, required this.text, required this.score, required this.player, required this.onEdit});

  final String text;
  final Score score;
  final SongPlayer player;
  final VoidCallback onEdit;

  @override
  State<WordsView> createState() => _WordsViewState();
}

class _WordsViewState extends State<WordsView> {
  final _scroll = ScrollController();
  late var _words = Lyrics.parse(widget.text);
  late var _keys = [for (final _ in _words.lines) GlobalKey()];

  @override
  void didUpdateWidget(WordsView old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _words = Lyrics.parse(widget.text);
      _keys = [for (final _ in _words.lines) GlobalKey()];
    }
  }

  @override
  void initState() {
    super.initState();
    widget.player.position.addListener(_follow);
  }

  @override
  void dispose() {
    widget.player.position.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  int _shown = -1;

  int _lineAt(double at) => _words.lineAt(widget.score.time.secondsAt(at), widget.score.seconds);

  void _follow() {
    if (!widget.player.playing || !_scroll.hasClients || _words.isEmpty) return;
    final line = _lineAt(widget.player.position.value);
    if (line == _shown) return;
    _shown = line;
    final target = _keys[line].currentContext;
    if (target != null) unawaited(Scrollable.ensureVisible(target, alignment: 0.35, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut));
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context);
    if (_words.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: EmptyNote(
            icon: Icons.lyrics_outlined,
            title: t('Noch kein Liedtext', 'No lyrics yet'),
            text: t('Füge ihn hier ein. Er bleibt auf deinem Gerät und läuft beim Spielen mit.', 'Paste them here. They stay on your device and scroll along while playing.'),
            action: t('Text einfügen', 'Paste text'),
            onAction: widget.onEdit,
          ),
        ),
      );
    }
    final timed = _words.times != null;
    return _Selected<int>(
      source: widget.player.position,
      select: _lineAt,
      builder: (context, now) => SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 60),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, line) in _words.lines.indexed)
              GestureDetector(
                key: _keys[i],
                behavior: HitTestBehavior.opaque,
                onTap: timed ? () => widget.player.seek(widget.score.time.positionAt(_words.times![i])) : null,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 250),
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: 19,
                      height: 1.4,
                      fontWeight: timed && i == now ? FontWeight.w700 : FontWeight.w400,
                      color: timed && i == now ? Palette.accent : Palette.text,
                    ),
                    child: Text(line.isEmpty ? ' ' : line),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
