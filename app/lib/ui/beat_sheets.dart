/// What opens from below in the drum computer: ready-made beats, volumes, patterns, and the sequence.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../analysis/signal.dart';
import '../audio/drums.dart';
import '../audio/wav.dart';
import '../library.dart';
import '../music/beat.dart';
import '../music/grooves.dart';
import '../music/techno.dart';
import 'look.dart';
import 'texts.dart';

final _random = math.Random();

void _open(Library library, Beat beat) {
  final playing = library.beats.playing;
  library.beats.stop();
  library.change(() {
    library.beats
      ..beat = beat.copy()
      ..wholeChain = beat.chain.length > 1
      ..pattern = 0;
  });
  if (playing) library.beats.play();
}

/// Own beats and ready-made ones.
Future<void> showBeats(BuildContext context, Library library) => showSheet(
  context,
  (context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final t = Texts.of(context), own = library.savedBeats;
      return SheetBody(
        title: 'Beats',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (own.isNotEmpty) ...[
              Text(t('Deine Beats', 'Your beats'), style: labelText),
              for (final b in own)
                Row(
                  children: [
                    Expanded(
                      child: ActionRow(
                        icon: Icons.graphic_eq,
                        title: b.name,
                        text: '${b.bpm} BPM, ${b.kit.name}',
                        onTap: () {
                          _open(library, b);
                          Navigator.pop(context);
                        },
                      ),
                    ),
                    IconButton(
                      tooltip: t('Löschen', 'Delete'),
                      icon: const Icon(Icons.delete_outline, color: Palette.muted),
                      onPressed: () async {
                        if (await confirm(context, title: t('„${b.name}“ löschen?', 'Delete "${b.name}"?'), yes: t('Löschen', 'Delete'), no: t('Abbrechen', 'Cancel'))) library.change(() => own.remove(b));
                      },
                    ),
                  ],
                ),
              const SizedBox(height: 14),
            ],
            ActionRow(
              icon: Icons.casino_outlined,
              title: t('Zufälliger Techno', 'Random techno'),
              text: t('Jedes Tippen würfelt einen neuen Beat mit Bass', 'Every tap rolls a new beat with a bass line'),
              onTap: () {
                _open(library, randomTechno(1 + _random.nextInt(99999)));
                if (!library.beats.playing) library.beats.play();
              },
            ),
            const SizedBox(height: 14),
            for (final (title, beats) in [(t('Von Schlagzeugern gespielt', 'Played by drummers'), played), (t('Für Drumcomputer', 'For drum machines'), programmed)]) ...[
              Text(title, style: labelText),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in beats)
                    Pill(
                      '${g.name}  ${g.bpm}',
                      selected: library.beat.name == g.name,
                      onTap: () {
                        _open(library, g);
                        if (!library.beats.playing) library.beats.play();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 18),
            ],
            OutlinedButton.icon(
              onPressed: () {
                _open(library, Beat(bpm: library.beat.bpm, kit: library.beat.kit));
                Navigator.pop(context);
              },
              icon: const Icon(Icons.add),
              label: Text(t('Leer anfangen', 'Start empty')),
            ),
          ],
        ),
      );
    },
  ),
);

Future<void> showMixer(BuildContext context, Library library) => showSheet(
  context,
  (context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final t = Texts.of(context), beat = library.beat;
      return SheetBody(
        title: t('Klang', 'Sound'),
        child: Column(
          children: [
            if (beat.patterns[library.beats.pattern].perBeat == 4)
              Row(
                children: [
                  SizedBox(width: 96, child: Text('Swing', style: const TextStyle(fontWeight: FontWeight.w600))),
                  Expanded(child: Slider(value: beat.swing, label: t.percent(beat.swing), onChanged: (v) => library.change(() => beat.swing = v))),
                  SizedBox(width: 48, child: Text(t.percent(beat.swing), textAlign: TextAlign.right, style: const TextStyle(fontFeatures: figures))),
                ],
              ),
            const Divider(height: 20),
            for (final d in Drum.values)
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: InkWell(
                      onTap: () => library.hit(d),
                      child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(t(d.de, d.en), style: TextStyle(color: beat.muted.contains(d) ? Palette.muted : Palette.text))),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: beat.volumes[d]!.clamp(0, 1.5),
                      max: 1.5,
                      activeColor: beat.muted.contains(d) ? Palette.muted : Palette.ofDrum(d),
                      onChanged: (v) => library.change(() => beat.volumes[d] = v),
                      onChangeEnd: (_) {
                        if (!library.beats.playing) library.hit(d);
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: beat.muted.contains(d) ? t('Einschalten', 'Unmute') : t('Stumm', 'Mute'),
                    icon: Icon(beat.muted.contains(d) ? Icons.volume_off : Icons.volume_up, size: 20, color: beat.muted.contains(d) ? Palette.contra : Palette.muted),
                    onPressed: () => library.change(() => beat.muted.contains(d) ? beat.muted.remove(d) : beat.muted.add(d)),
                  ),
                ],
              ),
          ],
        ),
      );
    },
  ),
);

Future<void> showBeatMenu(BuildContext context, Library library) => showSheet(context, (sheet) {
  final t = Texts.of(context);
  return SheetBody(
    title: library.beat.name.isEmpty ? 'Beat' : library.beat.name,
    child: Column(
      children: [
        ActionRow(
          icon: Icons.bookmark_add_outlined,
          title: t('Beat speichern', 'Save the beat'),
          onTap: () async {
            Navigator.pop(sheet);
            await _save(context, library);
          },
        ),
        ActionRow(
          icon: Icons.audio_file_outlined,
          title: t('Als Audiodatei sichern', 'Keep as an audio file'),
          text: t('WAV, zum Beispiel für eine Aufnahme', 'WAV, for a recording, for example'),
          onTap: () async {
            Navigator.pop(sheet);
            await _export(context, library);
          },
        ),
        ActionRow(
          icon: Icons.grid_on,
          title: t('Muster ${'ABCD'[library.beats.pattern]} ändern', 'Change pattern ${'ABCD'[library.beats.pattern]}'),
          text: t('Länge, Triolen, kopieren, leeren', 'Length, triplets, copy, clear'),
          onTap: () {
            Navigator.pop(sheet);
            showPatternMenu(context, library, library.beats.pattern);
          },
        ),
      ],
    ),
  );
});

Future<void> _save(BuildContext context, Library library) async {
  final t = Texts.of(context), messenger = ScaffoldMessenger.of(context), beat = library.beat;
  final name = await askText(context, title: t('Beat speichern', 'Save the beat'), value: beat.name, done: t('Speichern', 'Save'), hint: t('Name', 'Name'));
  if (name == null || name.isEmpty) return;
  library.change(() {
    beat.name = name;
    final at = library.savedBeats.indexWhere((b) => b.name == name);
    at < 0 ? library.savedBeats.insert(0, beat.copy()) : library.savedBeats[at] = beat.copy();
  });
  messenger.showSnackBar(SnackBar(content: Text(t('„$name“ gespeichert.', 'Saved "$name".'))));
}

Future<void> _export(BuildContext context, Library library) async {
  final t = Texts.of(context), messenger = ScaffoldMessenger.of(context), beats = library.beats;
  // One pattern alone would be very short.
  final sound = beats.toSound(beats.wholeChain ? 2 : 4), data = Int16List(sound.length);
  for (var i = 0; i < sound.length; i++) {
    data[i] = (sound[i] * 32767).round();
  }
  final name = library.beat.name.isEmpty ? 'Beat' : library.beat.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '');
  final saved = await library.device.save('$name ${library.beat.bpm} BPM.wav', 'audio/wav', writeWav(Pcm(data, 2, soundRate)));
  if (saved) messenger.showSnackBar(SnackBar(content: Text(t('Audiodatei gesichert.', 'Audio file saved.'))));
}

Future<void> showPatternMenu(BuildContext context, Library library, int index) => showSheet(
  context,
  (context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final t = Texts.of(context), beat = library.beat, pattern = beat.patterns[index], letter = 'ABCD'[index];
      void replace(Pattern next) => library.change(() => beat.patterns[index] = next);
      return SheetBody(
        title: t('Muster $letter', 'Pattern $letter'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('Länge', 'Length'), style: labelText),
            const SizedBox(height: 6),
            Choice<int>(selected: pattern.bars, options: {1: t('1 Takt', '1 bar'), 2: t('2 Takte', '2 bars')}, onChanged: (n) => replace(pattern.withBars(n))),
            const SizedBox(height: 16),
            Text(t('Schritte pro Schlag', 'Steps per beat'), style: labelText),
            const SizedBox(height: 6),
            Choice<int>(selected: pattern.perBeat, options: {4: t('4, gerade', '4, straight'), 3: t('3, Triolen', '3, triplets')}, onChanged: (n) => replace(pattern.withPerBeat(n))),
            const SizedBox(height: 16),
            Text(t('Kopieren nach', 'Copy to'), style: labelText),
            const SizedBox(height: 6),
            Row(
              children: [
                for (var i = 0; i < 4; i++)
                  if (i != index)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Pill(
                        'ABCD'[i],
                        width: 48,
                        selected: false,
                        onTap: () {
                          library.change(() {
                            beat.patterns[i] = pattern.copy();
                            library.beats.pattern = i;
                          });
                          Navigator.pop(context);
                        },
                      ),
                    ),
              ],
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: pattern.isEmpty ? null : () => replace(Pattern(bars: pattern.bars, perBeat: pattern.perBeat)), icon: const Icon(Icons.layers_clear), label: Text(t('Muster leeren', 'Clear the pattern'))),
          ],
        ),
      );
    },
  ),
);

/// The order in which the patterns are played.
class ChainEditor extends StatelessWidget {
  const ChainEditor({super.key, required this.library});

  final Library library;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), beat = library.beat;
    return ValueListenableBuilder(
      valueListenable: library.beats.now,
      builder: (context, now, _) => Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (place, i) in beat.chain.indexed)
            _Link(
              letter: 'ABCD'[i],
              now: library.beats.wholeChain && now?.place == place,
              label: t('Stelle ${place + 1}', 'Place ${place + 1}'),
              items: [
                for (var k = 0; k < 4; k++) (t('Muster ${'ABCD'[k]}', 'Pattern ${'ABCD'[k]}'), () => library.change(() => beat.chain[place] = k)),
                if (beat.chain.length > 1) (t('Entfernen', 'Remove'), () => library.change(() => beat.chain.removeAt(place))),
              ],
            ),
          if (beat.chain.length < 32)
            IconButton.outlined(tooltip: t('Muster anhängen', 'Add a pattern'), iconSize: 20, icon: const Icon(Icons.add), onPressed: () => library.change(() => beat.chain.add(library.beats.pattern))),
        ],
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link({required this.letter, required this.now, required this.label, required this.items});

  final String letter, label;
  final bool now;
  final List<(String, VoidCallback)> items;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: label,
    onSelected: (action) => action(),
    itemBuilder: (_) => [for (final (text, action) in items) PopupMenuItem(value: action, child: Text(text))],
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 40,
      height: 40,
      transform: Matrix4.translationValues(0, now ? -3 : 0, 0),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: now ? Palette.accent : Palette.raised, borderRadius: BorderRadius.circular(10), border: Border.all(color: Palette.border)),
      child: Text(letter, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: now ? Palette.background : Palette.text)),
    ),
  );
}
