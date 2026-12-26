/// What opens from below while a song is open.
library;

import 'package:material_ui/material_ui.dart';

import '../audio/song_player.dart';
import '../library.dart';
import '../music/accompany.dart';
import '../music/beat.dart';
import '../music/chords.dart';
import '../music/score.dart';
import '../music/shapes.dart';
import 'chords_page.dart';
import 'look.dart';
import 'texts.dart';

String trackName(Texts t, Track track, int index) => track.name.isEmpty ? (track.drums ? t('Schlagzeug', 'Drums') : t('Spur ${index + 1}', 'Track ${index + 1}')) : track.name;

/// Speed as a slider with the usual steps.
Future<void> showSpeed(BuildContext context, SongPlayer player, ValueChanged<double> onChanged) => showSheet(
  context,
  (context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final t = Texts.of(context), score = player.score!, bpm = score.time.tempoAt(player.position.value + 0.5) * player.speed;
      return SheetBody(
        title: '${t('Tempo', 'Speed')} ${t.percent(player.speed)}',
        text: t('Etwa ${bpm.round()} Schläge pro Minute. Die Tonhöhe bleibt gleich.', 'About ${bpm.round()} beats per minute. The pitch stays the same.'),
        child: Column(
          children: [
            Slider(value: player.speed, min: SongPlayer.slowest, max: SongPlayer.fastest, divisions: 25, onChanged: onChanged),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final v in [0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.25]) Pill(t.percent(v), selected: (player.speed - v).abs() < 0.01, onTap: () => onChanged(v))],
            ),
          ],
        ),
      );
    },
  ),
);

/// Volumes, which track is shown, metronome and beat.
Future<void> showMixerOf(BuildContext context, OpenSong open) => showSheet(context, (context) {
  final player = open.library.player;
  return ListenableBuilder(
    listenable: Listenable.merge([player, open]),
    builder: (context, _) {
      final t = Texts.of(context), tracks = open.score.tracks, beat = player.beat;
      Widget line(String name, double volume, ValueChanged<double> onChanged, {bool? shown, VoidCallback? onShow}) => Row(
        children: [
          Expanded(
            flex: 5,
            child: InkWell(
              onTap: onShow,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    if (shown != null) ...[Icon(shown ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: shown ? Palette.accent : Palette.muted), const SizedBox(width: 9)],
                    Expanded(child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: (shown ?? false) ? FontWeight.w700 : FontWeight.w500))),
                  ],
                ),
              ),
            ),
          ),
          Expanded(flex: 5, child: Slider(value: volume.clamp(0, 1), onChanged: onChanged)),
        ],
      );
      return SheetBody(
        title: t('Mischpult', 'Mixer'),
        text: tracks.length > 1 ? t('Tippe auf eine Spur, um ihre Tabulatur zu sehen.', 'Tap a track to see its tablature.') : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (player.hasRecording) line(t('Original', 'Original'), player.recordingVolume, (v) => player.recordingVolume = v),
            for (final (i, track) in tracks.indexed)
              line(
                trackName(t, track, i),
                player.volumeOf(track),
                (v) => player.setVolume(track, v),
                shown: tracks.length > 1 ? track == open.track : null,
                onShow: tracks.length > 1 ? () => open.change(() => open.song.track = i) : null,
              ),
            line(t('Metronom', 'Metronome'), player.clickVolume, (v) => player.clickVolume = v),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t('Einen Takt einzählen', 'Count in one bar'), style: const TextStyle(fontSize: 15)),
              value: player.countIn,
              onChanged: (v) => player.countIn = v,
            ),
            const SizedBox(height: 8),
            Text(t('Beat dazu', 'Add a beat'), style: labelText),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Pill(t('Keiner', 'None'), selected: beat == null, onTap: () => player.beat = null),
                for (final b in <Beat>[...open.library.savedBeats, ...grooves]) Pill(b.name, selected: beat == b, onTap: () => player.beat = b),
              ],
            ),
          ],
        ),
      );
    },
  );
});

/// How the chords are played, and the capo.
Future<void> showArrangement(BuildContext context, OpenSong open) => showSheet(
  context,
  (context) => ListenableBuilder(
    listenable: open,
    builder: (context, _) {
      final t = Texts.of(context), song = open.song;
      final sounding = [for (final c in open.score.tracks.last.chords) if (c.chord != null) c.chord!.transposed(song.capo)];
      final best = bestCapo(sounding);
      final chords = {for (final c in sounding) c.transposed(-song.capo)};
      return SheetBody(
        title: t('Begleitung', 'Accompaniment'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Choice<Style>(selected: song.style, options: {for (final s in Style.values) s: s == Style.once ? t('Einmal', 'Once') : t(s.de, s.en)}, onChanged: (s) => open.change(() => song.style = s)),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(child: Text(song.capo == 0 ? t('Kein Kapodaster', 'No capo') : t('Kapodaster im ${song.capo}. Bund', 'Capo on fret ${song.capo}'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                IconButton.outlined(tooltip: t('Tiefer', 'Lower'), onPressed: song.capo > 0 ? () => open.change(() => song.capo--) : null, icon: const Icon(Icons.remove)),
                const SizedBox(width: 8),
                IconButton.outlined(tooltip: t('Höher', 'Higher'), onPressed: song.capo < 9 ? () => open.change(() => song.capo++) : null, icon: const Icon(Icons.add)),
              ],
            ),
            const SizedBox(height: 6),
            Text('${t('Du greifst', 'You grip')}: ${chords.map(t.chord).join(', ')}', style: mutedText),
            if (best.fret != song.capo && best.after < best.before) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => open.change(() => song.capo = best.fret),
                icon: const Icon(Icons.auto_awesome),
                label: Text(t('Leichter mit Kapo ${best.fret}: ${best.after} statt ${best.before} Barrégriffe', 'Easier with capo ${best.fret}: ${best.after} instead of ${best.before} barre grips')),
              ),
            ],
          ],
        ),
      );
    },
  ),
);

/// For recordings: what the app may have misheard.
Future<void> showCorrections(BuildContext context, OpenSong open) => showSheet(
  context,
  (context) => ListenableBuilder(
    listenable: open,
    builder: (context, _) {
      final t = Texts.of(context), heard = open.transcript!, perBar = heard.bars.length > 1 ? heard.bars[heard.bars.length ~/ 2] - heard.bars[heard.bars.length ~/ 2 - 1] : 4;
      return SheetBody(
        title: t('Takt korrigieren', 'Correct the beat'),
        text: t('Erkannt: ${heard.bpm.round()} Schläge pro Minute. Das Metronom hilft beim Prüfen.', 'Recognised: ${heard.bpm.round()} beats per minute. The metronome helps to check.'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('Das Tempo fühlt sich falsch an', 'The tempo feels wrong'), style: labelText),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: heard.bpm > 60 ? () => open.correct((x) => x.halfAsFast()) : null, child: Text(t('Halb so schnell', 'Half as fast')))),
                const SizedBox(width: 10),
                Expanded(child: OutlinedButton(onPressed: heard.bpm < 200 ? () => open.correct((x) => x.twiceAsFast()) : null, child: Text(t('Doppelt so schnell', 'Twice as fast')))),
              ],
            ),
            const SizedBox(height: 16),
            Text(t('Die Eins liegt daneben', 'The first beat is in the wrong place'), style: labelText),
            const SizedBox(height: 6),
            OutlinedButton(onPressed: () => open.correct((x) => x.shiftBars()), child: Text(t('Alle Takte einen Schlag später', 'All bars one beat later'))),
            const SizedBox(height: 16),
            Text(t('Schläge pro Takt', 'Beats per bar'), style: labelText),
            const SizedBox(height: 6),
            Choice<int>(selected: perBar, options: const {2: '2', 3: '3', 4: '4', 6: '6'}, onChanged: (n) => open.correct((x) => x.setPerBar(n))),
          ],
        ),
      );
    },
  ),
);

/// A chord of the song: its grips, and for recordings the possibility to correct it.
Future<void> showChord(BuildContext context, OpenSong open, ChordMark mark) => showSheet(context, (_) => _ChordSheet(open: open, mark: mark));

class _ChordSheet extends StatefulWidget {
  const _ChordSheet({required this.open, required this.mark});

  final OpenSong open;
  final ChordMark mark;

  @override
  State<_ChordSheet> createState() => _ChordSheetState();
}

class _ChordSheetState extends State<_ChordSheet> {
  bool _change = false;
  late Chord? _next = widget.mark.chord;

  OpenSong get _open => widget.open;

  /// Replaces what was heard, at this place or everywhere. The capo is taken into account.
  void _apply({required bool everywhere}) {
    final old = widget.mark.chord!.transposed(_open.song.capo), next = _next!.transposed(_open.song.capo), at = widget.mark.at.round();
    _open.correct((heard) {
      if (everywhere) {
        heard.chords = [for (final c in heard.chords) c == old ? next : c];
      } else {
        for (var i = at; i < heard.chords.length && heard.chords[i] == old; i++) {
          heard.chords[i] = next;
        }
      }
    });
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), chord = widget.mark.chord, song = _open.song;
    if (chord == null) {
      return SheetBody(title: widget.mark.name, text: t('Diesen Akkord kennt JamBox nicht.', 'JamBox does not know this chord.'), child: const SizedBox());
    }
    if (_change) {
      return SheetBody(
        title: t('Was ist es wirklich?', 'What is it really?'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChordPicker(
              chord: _next!,
              onChanged: (c) {
                setState(() => _next = c);
                _open.library.strum([for (final p in gripFor(c, const {})?.pitches() ?? const <int?>[]) p == null ? null : p + song.capo]);
              },
            ),
            const SizedBox(height: 18),
            FilledButton(onPressed: _next == chord ? null : () => _apply(everywhere: true), child: Text(t('Überall ${t.chord(_next!)} statt ${t.chord(chord)}', '${t.chord(_next!)} instead of ${t.chord(chord)} everywhere'))),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _next == chord ? null : () => _apply(everywhere: false), child: Text(t('Nur an dieser Stelle', 'Only here'))),
          ],
        ),
      );
    }
    return ListenableBuilder(
      listenable: _open,
      builder: (context, _) => SheetBody(
        title: _open.arranged ? t('Welcher Griff?', 'Which grip?') : t('Griffe', 'Grips'),
        text: _open.arranged ? t('Der gewählte Griff steht danach auch in der Tabulatur.', 'The grip you choose is then used in the tablature, too.') : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ChordView(
              library: _open.library,
              chord: chord,
              capo: song.capo,
              chosen: _open.arranged ? gripFor(chord, song.grips) : null,
              onChoose: _open.arranged ? (Shape s) => _open.change(() => song.grips['$chord'] = '$s') : null,
            ),
            if (_open.transcript != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(onPressed: () => setState(() => _change = true), icon: const Icon(Icons.edit_outlined), label: Text(t('Falsch erkannt? Akkord ändern', 'Misheard? Change the chord'))),
            ],
          ],
        ),
      ),
    );
  }
}

/// Lets the user paste or change the words; null if cancelled.
Future<String?> editWords(BuildContext context, String text) => showSheet<String>(context, (_) => _WordsSheet(text));

class _WordsSheet extends StatefulWidget {
  const _WordsSheet(this.text);
  final String text;

  @override
  State<_WordsSheet> createState() => _WordsSheetState();
}

class _WordsSheetState extends State<_WordsSheet> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context);
    return SheetBody(
      title: t('Liedtext', 'Lyrics'),
      text: t('Mit Zeitangaben wie [01:23.45] (LRC) läuft er genau mit, sonst ungefähr. Er bleibt auf deinem Gerät.', 'With times such as [01:23.45] (LRC) they follow exactly, otherwise roughly. They stay on your device.'),
      done: t('Speichern', 'Save'),
      onDone: () => Navigator.pop(context, _text.text.trim()),
      child: TextField(controller: _text, minLines: 8, maxLines: 14, style: const TextStyle(fontSize: 15, height: 1.45), decoration: InputDecoration(hintText: t('Hier einfügen', 'Paste here'))),
    );
  }
}
