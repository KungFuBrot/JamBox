/// The choir of a beat: chords on a grid, and how they sound.
library;

import 'package:material_ui/material_ui.dart';

import '../audio/choir.dart';
import '../library.dart';
import '../music/beat.dart';
import 'look.dart';
import 'note_grid.dart';
import 'texts.dart';

/// One bar. A step can have several notes; the row below lets them sound on into the next step.
class ChoirGrid extends StatelessWidget {
  const ChoirGrid({super.key, required this.library, required this.pattern, required this.half});

  final Library library;
  final Pattern pattern;
  final int half;

  List<NoteColumn> _columns() {
    final steps = pattern.choir, perBar = pattern.perBeat * 4, columns = <NoteColumn>[];
    var held = <int>[];
    for (final (i, step) in steps.indexed) {
      // The other bar is not shown, but what it holds sounds on.
      if (step.notes != 0) held = step.chord;
      final follows = (i + 1) % perBar != 0 && steps[i + 1].notes != 0;
      // A new chord ends the one before, so no line leads into it.
      columns.add((notes: step.chord, accent: false, switches: [step.hold], lines: [if (step.hold && !follows) for (final n in held) (n, n)]));
      if (!step.hold) held = [];
    }
    return columns;
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), beat = library.beat;
    return NoteGrid(
      library: library,
      pattern: pattern,
      half: half,
      label: t('Notenraster für den Chor', 'Grid of notes for the choir'),
      root: beat.choirRoot,
      columns: _columns(),
      switches: [t('Halten', 'Hold')],
      color: Palette.choir,
      muted: beat.choir.muted,
      onName: (note) => library.hearChoir([note]),
      onNote: (step, note) {
        final next = pattern.choir[step].toggle(note);
        library.change(() => pattern.choir[step] = next);
        if (next.has(note) && !library.beats.playing) library.hearChoir(next.chord);
      },
      onSwitch: (step, _) => library.change(() => pattern.choir[step] = pattern.choir[step].withHold(!pattern.choir[step].hold)),
    );
  }
}

/// Voices, key and knobs of the choir.
class ChoirKnobs extends StatelessWidget {
  const ChoirKnobs({super.key, required this.library});

  final Library library;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), beat = library.beat, choir = beat.choir;
    void hear() {
      if (!library.beats.playing) library.hearChoir(const [0, 3, 7]);
    }

    void set(VoidCallback change) {
      library.change(change);
      hear();
    }

    Widget slider(String title, double value, ValueChanged<double> onChanged, {double top = 1}) => Knob(title, value, top: top, color: Palette.choir, onChanged: (v) => library.change(() => onChanged(v)), onDone: hear);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (i, s) in ChoirSound.values.indexed)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                  child: Pill(t(s.de, s.en), width: double.infinity, color: Palette.choir, selected: choir.sound == s, onTap: () => set(() => choir.sound = s)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        RootRow(
          bass: beat.bass,
          shown: beat.choirRoot,
          onRoot: (root) => set(() => beat.bass.root = root),
          muted: choir.muted,
          silence: choir.muted ? t('Chor einschalten', 'Unmute the choir') : t('Chor stumm', 'Mute the choir'),
          onMute: () => library.change(() => choir.muted = !choir.muted),
        ),
        slider('Filter', choir.cutoff, (v) => choir.cutoff = v),
        slider(t('Hall', 'Reverb'), choir.hall, (v) => choir.hall = v),
        slider(t('Pumpen', 'Pumping'), choir.pump, (v) => choir.pump = v),
        slider(t('Lautstärke', 'Volume'), choir.volume, (v) => choir.volume = v, top: 1.5),
        const SizedBox(height: 4),
        Text(
          t(
            'Mehrere Töne in einer Spalte ergeben einen Akkord. Halten: Er klingt im nächsten Schritt weiter. Der Grundton gilt auch für den Bass.',
            'Several notes in a column make a chord. Hold: it sounds on into the next step. The root note is also that of the bass.',
          ),
          style: mutedText,
        ),
      ],
    );
  }
}
