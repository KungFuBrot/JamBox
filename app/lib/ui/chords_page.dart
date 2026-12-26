/// Looking up chords, and finding the name of a grip.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../library.dart';
import '../music/chords.dart';
import '../music/shapes.dart';
import 'chord_diagram.dart';
import 'look.dart';
import 'motion.dart';
import 'texts.dart';

/// These come first, the others after a tap on "Mehr".
const usualTypes = [ChordType.major, ChordType.minor, ChordType.seventh, ChordType.minorSeventh, ChordType.majorSeventh, ChordType.sus2, ChordType.sus4, ChordType.power];

class ChordsPage extends StatefulWidget {
  const ChordsPage({super.key, required this.library});

  final Library library;

  @override
  State<ChordsPage> createState() => _ChordsPageState();
}

class _ChordsPageState extends State<ChordsPage> with AutomaticKeepAliveClientMixin {
  bool _search = false;
  Chord _chord = const Chord(7, ChordType.major);

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = Texts.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Choice<bool>(selected: _search, options: {false: t('Akkord nachschlagen', 'Look up a chord'), true: t('Griff erkennen', 'Name a grip')}, onChanged: (v) => setState(() => _search = v)),
        const SizedBox(height: 16),
        if (_search) GripFinder(library: widget.library) else ...[
          ChordPicker(chord: _chord, onChanged: (c) => setState(() => _chord = c)),
          const SizedBox(height: 20),
          ChordView(library: widget.library, chord: _chord),
        ],
      ],
    );
  }
}

/// Root and kind of a chord.
class ChordPicker extends StatefulWidget {
  const ChordPicker({super.key, required this.chord, required this.onChanged});

  final Chord chord;
  final ValueChanged<Chord> onChanged;

  @override
  State<ChordPicker> createState() => _ChordPickerState();
}

class _ChordPickerState extends State<ChordPicker> {
  late bool _all = !usualTypes.contains(widget.chord.type);

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), chord = widget.chord;
    final types = _all ? [...usualTypes, for (final type in ChordType.values) if (!usualTypes.contains(type)) type] : usualTypes;
    String rootName(int root) {
      final sharp = t.notes(root), flat = t.notes(root, flat: true);
      return sharp == flat ? sharp : '$sharp/$flat';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var row = 0; row < 2; row++)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 7),
            child: Row(
              children: [
                for (var i = 0; i < 6; i++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                      child: _Key(text: rootName(row * 6 + i), selected: chord.root == row * 6 + i, onTap: () => widget.onChanged(Chord(row * 6 + i, chord.type))),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final type in types)
              Pill(type == ChordType.major ? t('Dur', 'Major') : (type == ChordType.minor ? t('Moll', 'Minor') : type.suffix), selected: chord.type == type, onTap: () => widget.onChanged(Chord(chord.root, type))),
            if (!_all) Pill(t('Mehr', 'More'), icon: Icons.add, selected: false, onTap: () => setState(() => _all = true)),
          ],
        ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.text, required this.selected, required this.onTap});

  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      animationDuration: const Duration(milliseconds: 180),
      color: selected ? Palette.accent : Palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? Palette.accent : const Color(0x26FFFFFF))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(text, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: selected ? Palette.background : Palette.text)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A chord with its notes and all grips. A tap on a grip lets it sound.
class ChordView extends StatelessWidget {
  const ChordView({super.key, required this.library, required this.chord, this.chosen, this.onChoose, this.capo = 0});

  final Library library;
  final Chord chord;

  /// The grip a song uses, and what to do when another one is wanted.
  final Shape? chosen;
  final ValueChanged<Shape>? onChoose;
  final int capo;

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), shapes = shapesFor(chord);
    final notes = [for (final n in chord.notes) t.notes(n, flat: chord.name(const NoteNames()).contains('b') && !chord.type.suffix.contains('b'))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Swap(child: Text(t.chord(chord), key: ValueKey(chord), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -0.5))),
            const SizedBox(width: 12),
            Expanded(child: Text(t(chord.type.de, chord.type.en), style: mutedText)),
          ],
        ),
        const SizedBox(height: 2),
        Text('${t('Töne', 'Notes')}: ${notes.join('  ')}', style: const TextStyle(fontSize: 15)),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, size) {
            final columns = math.max(3, (size.maxWidth / 132).floor()), width = (size.maxWidth - (columns - 1) * 10) / columns;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (i, shape) in shapes.indexed)
                  Appear(
                    key: ValueKey('$chord$shape'),
                    order: i,
                    child: SizedBox(
                      width: width,
                      child: _GripCard(
                        shape: shape,
                        chosen: shape == chosen,
                        width: width - 22,
                        name: i == 0
                            ? t('Üblich', 'Usual')
                            : (shape.barre != null
                                  ? t('Barré ${shape.barre}. Bund', 'Barre, fret ${shape.barre}')
                                  : (shape.lowest <= 1 || shape.frets.contains(0) ? t('Offen', 'Open') : t('${shape.lowest}. Bund', 'Fret ${shape.lowest}'))),
                        onTap: () {
                          library.strum([for (final p in shape.pitches()) p == null ? null : p + capo]);
                          onChoose?.call(shape);
                        },
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (shapes.isEmpty) Text(t('Dafür habe ich keinen spielbaren Griff gefunden.', 'No playable grip was found for this.'), style: mutedText),
      ],
    );
  }
}

class _GripCard extends StatefulWidget {
  const _GripCard({required this.shape, required this.chosen, required this.width, required this.name, required this.onTap});

  final Shape shape;
  final bool chosen;
  final double width;
  final String name;
  final VoidCallback onTap;

  @override
  State<_GripCard> createState() => _GripCardState();
}

class _GripCardState extends State<_GripCard> {
  int _strums = 0;

  @override
  Widget build(BuildContext context) => Press(
    depth: 0.96,
    onTap: () {
      setState(() => _strums++);
      widget.onTap();
    },
    child: Semantics(
      button: true,
      selected: widget.chosen,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
        decoration: BoxDecoration(
          color: widget.chosen ? Palette.tint : Palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: widget.chosen ? Palette.accent : Palette.border),
        ),
        child: Column(
          children: [
            ChordDiagram(widget.shape, width: widget.width, strums: _strums),
            const SizedBox(height: 4),
            Text(widget.name, style: const TextStyle(fontSize: 12.5, color: Palette.muted)),
          ],
        ),
      ),
    ),
  );
}

/// Tap the frets, and the app says which chord it is.
class GripFinder extends StatefulWidget {
  const GripFinder({super.key, required this.library});

  final Library library;

  @override
  State<GripFinder> createState() => _GripFinderState();
}

class _GripFinderState extends State<GripFinder> {
  var _frets = [-1, 3, 2, 0, 1, 0];
  int _first = 1;

  static const _rows = 5;

  void _tap(int string, int fret) {
    HapticFeedback.selectionClick();
    setState(() => _frets = [for (var i = 0; i < 6; i++) i == string ? (_frets[i] == fret ? (fret == 0 ? -1 : 0) : fret) : _frets[i]]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), shape = Shape(_frets), pitches = shape.pitches(), names = namesFor(pitches);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 74,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Swap(child: Text(names.isEmpty ? t('Kein bekannter Akkord', 'No known chord') : t.chord(names.first), key: ValueKey(names.firstOrNull), style: TextStyle(fontSize: names.isEmpty ? 20 : 34, fontWeight: FontWeight.w700))),
                    if (names.length > 1) Text('${t('auch', 'also')} ${names.skip(1).map(t.chord).join(', ')}', style: mutedText, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              IconButton.filledTonal(tooltip: t('Anhören', 'Listen'), iconSize: 28, icon: const Icon(Icons.volume_up), onPressed: () => widget.library.strum(pitches)),
              const SizedBox(width: 6),
              IconButton(tooltip: t('Alles leeren', 'Clear all'), icon: const Icon(Icons.backspace_outlined), onPressed: () => setState(() => _frets = List.filled(6, 0))),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, size) {
            final left = 44.0, w = (math.min(size.maxWidth, 460) - left) / 6;
            return SizedBox(
              height: 44 + _rows * 58.0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  final s = ((d.localPosition.dx - left) / w).floor();
                  if (s < 0 || s > 5) return;
                  final row = ((d.localPosition.dy - 44) / 58).floor();
                  _tap(s, row < 0 ? 0 : _first + row.clamp(0, _rows - 1));
                },
                child: CustomPaint(painter: _NeckPainter(_frets, _first, _rows, left, w, [for (var s = 0; s < 6; s++) t.notes(standardTuning[5 - s])])),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(t('Ab Bund', 'From fret'), style: labelText),
            Expanded(child: Slider(value: _first.toDouble(), min: 1, max: 12, divisions: 11, label: '$_first', onChanged: (v) => setState(() => _first = v.round()))),
            SizedBox(width: 24, child: Text('$_first', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600))),
          ],
        ),
        Text(t('Tippe auf die Bünde. Über dem Sattel: leere Saite, noch einmal: nicht gespielt.', 'Tap the frets. Above the nut: open string, once more: not played.'), style: mutedText),
      ],
    );
  }
}

class _NeckPainter extends CustomPainter {
  _NeckPainter(this.frets, this.first, this.rows, this.left, this.w, this.names);

  final List<int> frets;
  final int first, rows;
  final double left, w;
  final List<String> names;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 44.0, h = 58.0;
    double x(int s) => left + (s + 0.5) * w;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(left, top, left + 6 * w, top + rows * h), const Radius.circular(6)), Paint()..color = const Color(0xFF191D26));
    void write(String text, Offset at, double size, Color color) {
      final p = TextPainter(text: TextSpan(text: text, style: TextStyle(fontFamily: 'Roboto', fontSize: size, color: color, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout();
      p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
      p.dispose();
    }

    for (var r = 0; r < rows; r++) {
      final fret = first + r;
      write('$fret', Offset(left / 2 - 4, top + (r + 0.5) * h), 15, Palette.muted);
      if (const {3, 5, 7, 9, 15, 17}.contains(fret)) canvas.drawCircle(Offset(left + 3 * w, top + (r + 0.5) * h), 6, Paint()..color = const Color(0xFF2C3341));
      if (fret == 12) {
        for (final d in [-1, 1]) {
          canvas.drawCircle(Offset(left + (3 + d) * w, top + (r + 0.5) * h), 6, Paint()..color = const Color(0xFF2C3341));
        }
      }
    }
    for (var r = 0; r <= rows; r++) {
      final nut = r == 0 && first == 1;
      canvas.drawLine(
        Offset(left, top + r * h),
        Offset(left + 6 * w, top + r * h),
        Paint()
          ..color = nut ? Palette.text : const Color(0xFF596275)
          ..strokeWidth = nut ? 5 : 2,
      );
    }
    for (var s = 0; s < 6; s++) {
      canvas.drawLine(
        Offset(x(s), top),
        Offset(x(s), top + rows * h),
        Paint()
          ..color = const Color(0xFF98A1B3)
          ..strokeWidth = 3.2 - s * 0.4,
      );
      final f = frets[s];
      if (f == 0) {
        canvas.drawCircle(Offset(x(s), 22), 14, Paint()..color = Palette.accent);
        write(names[s], Offset(x(s), 22), 14, Palette.background);
      } else {
        write(f < 0 ? 'x' : names[s], Offset(x(s), 22), 16, f < 0 ? Palette.contra : const Color(0xFF596275));
      }
      if (f >= first && f < first + rows) {
        canvas.drawCircle(Offset(x(s), top + (f - first + 0.5) * h), 18, Paint()..color = Palette.accent);
        write('$f', Offset(x(s), top + (f - first + 0.5) * h), 15, Palette.background);
      }
    }
  }

  @override
  bool shouldRepaint(_NeckPainter old) => true;
}
