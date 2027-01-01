/// The bass of a beat: notes on a grid, and the knobs of the synthesiser.
library;

import 'package:material_ui/material_ui.dart';

import '../audio/bass.dart';
import '../library.dart';
import '../music/beat.dart';
import 'look.dart';
import 'note_grid.dart';
import 'texts.dart';

/// One bar. Below the notes, two rows switch accent and slide of a step.
class BassGrid extends StatelessWidget {
  const BassGrid({super.key, required this.library, required this.pattern, required this.half});

  final Library library;
  final Pattern pattern;
  final int half;

  void _change(int step, BassStep next) {
    library.change(() => pattern.bass[step] = next);
    if (next.note != null && !library.beats.playing) library.hearBass(next.note!, accent: next.accent);
  }

  List<NoteColumn> _columns() {
    final steps = pattern.bass, perBar = pattern.perBeat * 4, columns = <NoteColumn>[];
    int? held;
    for (final (i, step) in steps.indexed) {
      if (i % perBar == 0) held = null;
      held = step.note ?? held;
      final next = (i + 1) % perBar == 0 ? null : steps[i + 1].note;
      columns.add((notes: [?step.note], accent: step.accent, switches: [step.accent && step.note != null, step.slide], lines: [if (held != null && step.slide) (held, next ?? held)]));
      if (!step.slide) held = null;
    }
    return columns;
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), bass = library.beat.bass;
    return NoteGrid(
      library: library,
      pattern: pattern,
      half: half,
      label: t('Notenraster für den Bass', 'Grid of notes for the bass'),
      root: bass.root,
      columns: _columns(),
      switches: [t('Akzent', 'Accent'), 'Slide'],
      color: Palette.bass,
      muted: bass.muted,
      onName: library.hearBass,
      onNote: (step, note) {
        final here = pattern.bass[step];
        _change(step, here.note == note ? BassStep.none : here.withNote(note));
      },
      onSwitch: (step, index) {
        final here = pattern.bass[step];
        if (index == 1) {
          _change(step, here.withSlide(!here.slide));
        } else if (here.note != null) {
          _change(step, here.withAccent(!here.accent));
        }
      },
    );
  }
}

/// Sound, key and knobs of the bass.
class BassKnobs extends StatelessWidget {
  const BassKnobs({super.key, required this.library});

  final Library library;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), bass = library.beat.bass;
    void hear() {
      if (!library.beats.playing) library.hearBass(0);
    }

    void set(VoidCallback change) {
      library.change(change);
      hear();
    }

    Widget slider(String title, double value, ValueChanged<double> onChanged, {double top = 1}) => Knob(title, value, top: top, color: Palette.bass, onChanged: (v) => library.change(() => onChanged(v)), onDone: hear);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (i, s) in BassSound.values.indexed)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                  child: Pill(t(s.de, s.en), width: double.infinity, color: Palette.bass, selected: bass.sound == s, onTap: () => set(() => bass.sound = s)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        RootRow(
          bass: bass,
          shown: bass.root,
          onRoot: (root) => set(() => bass.root = root),
          muted: bass.muted,
          silence: bass.muted ? t('Bass einschalten', 'Unmute the bass') : t('Bass stumm', 'Mute the bass'),
          onMute: () => library.change(() => bass.muted = !bass.muted),
        ),
        slider('Filter', bass.cutoff, (v) => bass.cutoff = v),
        slider(t('Resonanz', 'Resonance'), bass.resonance, (v) => bass.resonance = v),
        slider(t('Filterfahrt', 'Sweep'), bass.sweep, (v) => bass.sweep = v),
        slider(t('Pumpen', 'Pumping'), bass.pump, (v) => bass.pump = v),
        slider(t('Lautstärke', 'Volume'), bass.volume, (v) => bass.volume = v, top: 1.5),
        const SizedBox(height: 4),
        Text(
          t(
            'Filterfahrt: Der Filter öffnet und schließt sich in acht Takten von selbst. Pumpen: Der Bass macht der Bassdrum Platz. Slide: Der Ton gleitet zum nächsten.',
            'Sweep: the filter opens and closes by itself within eight bars. Pumping: the bass makes way for the bass drum. Slide: the tone glides on to the next one.',
          ),
          style: mutedText,
        ),
      ],
    );
  }
}
