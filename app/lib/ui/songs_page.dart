/// The list of songs, and taking in new ones.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../analysis/recording.dart' show Cancelled;
import '../files/device.dart';
import '../files/open.dart';
import '../library.dart';
import 'look.dart';
import 'motion.dart';
import 'song_page.dart';
import 'texts.dart';

class SongsPage extends StatefulWidget {
  const SongsPage({super.key, required this.library});

  final Library library;

  @override
  State<SongsPage> createState() => _SongsPageState();
}

class _SongsPageState extends State<SongsPage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = Texts.of(context), library = widget.library;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final songs = library.ordered;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            FilledButton.icon(onPressed: () => pickSong(context, library), icon: const Icon(Icons.add), label: Text(t('Lied vom Gerät laden', 'Load a song from the device'))),
            const SizedBox(height: 8),
            Text(t('MP3, M4A, WAV und mehr, oder Guitar Pro, MusicXML und MIDI', 'MP3, M4A, WAV and more, or Guitar Pro, MusicXML and MIDI'), textAlign: TextAlign.center, style: mutedText),
            const SizedBox(height: 18),
            for (final (i, song) in songs.indexed) Appear(key: ValueKey(song.id), order: i, child: Padding(padding: const EdgeInsets.only(bottom: 9), child: _SongRow(library: library, song: song))),
          ],
        );
      },
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({required this.library, required this.song});

  final Library library;
  final Song song;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), artist = library.artistOf(song);
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      onTap: () => openSongPage(context, library, song),
      child: Row(
        children: [
          artOf(song),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(library.titleOf(song), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                if (artist.isNotEmpty) Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, color: Palette.muted)),
              ],
            ),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: t('Mehr', 'More'),
            icon: const Icon(Icons.more_vert, color: Palette.muted),
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(value: () => renameSong(context, library, song), child: Text(t('Umbenennen', 'Rename'))),
              PopupMenuItem(value: () => deleteSong(context, library, song), child: Text(t('Löschen', 'Delete'))),
            ],
          ),
        ],
      ),
    );
  }
}

/// The picture of a song; it flies along when the song is opened.
Widget artOf(Song song, {double size = 48}) => Hero(
  tag: song.id,
  child: SongArt(
    seed: song.id,
    size: size,
    icon: switch (song.kind) { SongKind.recording => Icons.graphic_eq, SongKind.sheet => Icons.library_music, SongKind.starter => Icons.music_note },
  ),
);

Future<void> renameSong(BuildContext context, Library library, Song song) async {
  final t = Texts.of(context);
  final title = await askText(context, title: t('Titel', 'Title'), value: library.titleOf(song), done: t('Weiter', 'Next'));
  if (title == null || !context.mounted) return;
  final artist = await askText(context, title: t('Künstler', 'Artist'), value: library.artistOf(song), done: t('Speichern', 'Save'));
  library.change(() {
    if (title.isNotEmpty) song.title = title;
    if (artist != null) song.artist = artist;
  });
}

Future<bool> deleteSong(BuildContext context, Library library, Song song) async {
  final t = Texts.of(context);
  final sure = await confirm(
    context,
    title: t('„${library.titleOf(song)}“ löschen?', 'Delete "${library.titleOf(song)}"?'),
    text: song.kind == SongKind.starter ? null : t('Nur in JamBox. Deine Originaldatei bleibt, wo sie ist.', 'Only in JamBox. Your original file stays where it is.'),
    yes: t('Löschen', 'Delete'),
    no: t('Abbrechen', 'Cancel'),
  );
  if (sure) await library.remove(song);
  return sure;
}

Future<void> openSongPage(BuildContext context, Library library, Song song) async {
  final t = Texts.of(context), messenger = ScaffoldMessenger.of(context), navigator = Navigator.of(context);
  try {
    final open = await library.openSong(song);
    await navigator.push(MaterialPageRoute<void>(builder: (_) => SongPage(library: library, open: open)));
  } on Object catch (e) {
    debugPrint('open: $e');
    messenger.showSnackBar(SnackBar(content: Text(t('Das Lied lässt sich nicht mehr öffnen.', 'The song can no longer be opened.'))));
  }
}

Future<void> pickSong(BuildContext context, Library library) async {
  final t = Texts.of(context), messenger = ScaffoldMessenger.of(context);
  final Picked? file;
  try {
    file = await library.device.pick();
  } on Object catch (e) {
    debugPrint('pick: $e');
    messenger.showSnackBar(SnackBar(content: Text(t('Die Datei ließ sich nicht lesen.', 'The file could not be read.'))));
    return;
  }
  if (file != null && context.mounted) await takeIn(context, library, file);
}

/// Makes a song of a file, chosen here or shared by another app, and opens it.
Future<void> takeIn(BuildContext context, Library library, Picked file) async {
  final t = Texts.of(context), messenger = ScaffoldMessenger.of(context);
  library.stage.silence();
  try {
    Song? song;
    if (looksLikeSheet(file.bytes)) {
      song = await library.addSheet(file);
    } else {
      final single = await _askKind(context, file.name);
      if (single == null || !context.mounted) return;
      song = await showDialog<Song>(context: context, barrierDismissible: false, builder: (_) => _Listening(library: library, file: file, single: single));
    }
    if (song != null && context.mounted) await openSongPage(context, library, song);
  } on ImportFailed catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(troubleText(t, e.trouble)), duration: const Duration(seconds: 6)));
  }
}

String troubleText(Texts t, Trouble trouble) => switch (trouble) {
  Trouble.unreadable => t('Diese Datei kann JamBox nicht lesen. Es gehen Audiodateien ohne Kopierschutz, Guitar Pro, MusicXML und MIDI.', 'JamBox cannot read this file. Audio files without copy protection, Guitar Pro, MusicXML and MIDI work.'),
  Trouble.silent => t('Darin war keine Musik mit erkennbarem Takt zu hören.', 'No music with a recognisable beat was found in it.'),
  Trouble.long => t('Die Aufnahme ist zu lang. Es gehen bis zu 15 Minuten.', 'The recording is too long. Up to 15 minutes work.'),
};

/// Whether only one guitar plays; null if cancelled.
Future<bool?> _askKind(BuildContext context, String name) => showSheet<bool>(context, (context) {
  final t = Texts.of(context);
  return SheetBody(
    title: t('Was ist zu hören?', 'What can be heard?'),
    text: name,
    child: Column(
      children: [
        ActionRow(icon: Icons.groups_outlined, title: t('Band oder Gesang', 'Band or singing'), text: t('Akkorde und eine Begleitung zum Mitspielen', 'Chords and an accompaniment to play along'), onTap: () => Navigator.pop(context, false)),
        ActionRow(icon: Icons.person_outline, title: t('Nur eine Gitarre', 'Only one guitar'), text: t('Dazu die einzelnen Töne als Tabulatur, dauert länger', 'Also the single notes as tablature, takes longer'), onTap: () => Navigator.pop(context, true)),
      ],
    ),
  );
});

/// Shows how far the listening has got.
class _Listening extends StatefulWidget {
  const _Listening({required this.library, required this.file, required this.single});

  final Library library;
  final Picked file;
  final bool single;

  @override
  State<_Listening> createState() => _ListeningState();
}

class _ListeningState extends State<_Listening> {
  double _progress = 0;
  bool _stopped = false;
  Trouble? _trouble;

  @override
  void initState() {
    super.initState();
    unawaited(_work());
  }

  Future<void> _work() async {
    try {
      final song = await widget.library.addRecording(
        widget.file,
        single: widget.single,
        progress: (v) {
          if (mounted) setState(() => _progress = v);
        },
        stopped: () => _stopped,
        model: () async => Uint8List.sublistView(await rootBundle.load('assets/notes.bin')),
      );
      if (mounted) Navigator.pop(context, song);
    } on Cancelled {
      if (mounted) Navigator.pop(context);
    } on ImportFailed catch (e) {
      if (mounted) setState(() => _trouble = e.trouble);
    } on Object catch (e) {
      debugPrint('listen: $e');
      if (mounted) setState(() => _trouble = Trouble.unreadable);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), trouble = _trouble;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(trouble != null ? t('Das hat nicht geklappt', 'That did not work') : t('JamBox hört zu', 'JamBox is listening')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trouble != null ? troubleText(t, trouble) : widget.file.name, maxLines: 5, overflow: TextOverflow.ellipsis, style: mutedText),
            if (trouble == null) ...[
              const SizedBox(height: 14),
              const SwingingStrings(),
              const SizedBox(height: 14),
              // In between the known steps the bar moves on softly.
              TweenAnimationBuilder<double>(
                tween: Tween(end: _progress),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOut,
                builder: (context, v, _) => LinearProgressIndicator(value: v, minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: Palette.grid),
              ),
              const SizedBox(height: 10),
              Text(_stopped ? t('Wird abgebrochen', 'Stopping') : (_progress < (widget.single ? 0.25 : 0.9) ? t('Takt und Harmonien', 'Beat and harmonies') : (widget.single ? t('Einzelne Töne', 'Single notes') : t('Akkorde', 'Chords'))), style: const TextStyle(fontSize: 14)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _stopped && trouble == null
                ? null
                : () {
                    if (trouble != null) return Navigator.pop(context);
                    setState(() => _stopped = true);
                  },
            child: Text(trouble != null ? t('Schließen', 'Close') : t('Abbrechen', 'Cancel')),
          ),
        ],
      ),
    );
  }
}
