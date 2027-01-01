/// Colours, theme and the small building blocks that all pages share.
library;

import 'package:material_ui/material_ui.dart';

import '../audio/drums.dart';

abstract final class Palette {
  static const background = Color(0xFF0A0C11);
  static const surface = Color(0xFF12151C);
  static const raised = Color(0xFF1A1E27);
  static const border = Color(0x17FFFFFF);
  static const text = Color(0xFFEEF0F6);
  static const muted = Color(0xFFA3ABBB);
  static const accent = Color(0xFFFF9D42);
  static const tint = Color(0x26FF9D42);
  static const grid = Color(0xFF262B36);
  static const contra = Color(0xFFFF6B5E);
  static const bass = Color(0xFFB79CFF);
  static const choir = Color(0xFF6FD9BE);

  /// The four beats of a bar, as on the drum computers of the eighties.
  static const beats = [Color(0xFFF4604F), Color(0xFFFF9D42), Color(0xFFF7D154), Color(0xFFEEF0F6)];

  /// Drums that belong together have the same colour: skins, snares, cymbals, the rest.
  static Color ofDrum(Drum drum) => switch (drum) {
    Drum.kick || Drum.lowTom || Drum.highTom => const Color(0xFFF4604F),
    Drum.snare || Drum.clap || Drum.rim => const Color(0xFFFF9D42),
    Drum.hat || Drum.openHat || Drum.ride || Drum.crash => const Color(0xFFF7D154),
    Drum.cowbell || Drum.shaker => const Color(0xFF7FC8E8),
  };
}

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Palette.accent, brightness: Brightness.dark).copyWith(
    primary: Palette.accent,
    onPrimary: Palette.background,
    surface: Palette.background,
    onSurface: Palette.text,
    onSurfaceVariant: Palette.muted,
    outline: const Color(0x40FFFFFF),
    outlineVariant: Palette.border,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.background,
    fontFamily: 'Roboto',
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.background,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(fontFamily: 'Roboto', color: Palette.text, fontSize: 20, fontWeight: FontWeight.w700),
    ),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: Palette.surface, indicatorColor: Color(0x33FF9D42)),
    dividerTheme: const DividerThemeData(color: Palette.border, space: 1, thickness: 1),
    sliderTheme: const SliderThemeData(trackHeight: 4, inactiveTrackColor: Palette.grid, overlayShape: RoundSliderOverlayShape(overlayRadius: 18)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.raised,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0x33FFFFFF))),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 50), shape: shape, textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 16, fontWeight: FontWeight.w700)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(64, 46), shape: shape, foregroundColor: Palette.text, side: const BorderSide(color: Color(0x33FFFFFF))),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Palette.surface, showDragHandle: true),
    dialogTheme: const DialogThemeData(backgroundColor: Palette.raised),
    popupMenuTheme: const PopupMenuThemeData(color: Palette.raised),
    snackBarTheme: const SnackBarThemeData(backgroundColor: Palette.raised, contentTextStyle: TextStyle(color: Palette.text), behavior: SnackBarBehavior.floating),
  );
}

const mutedText = TextStyle(color: Palette.muted, fontSize: 14, height: 1.4);
const titleText = TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.3);
const labelText = TextStyle(color: Palette.muted, fontSize: 13, fontWeight: FontWeight.w500);
const figures = [FontFeature.tabularFigures()];

/// A rounded surface; tappable if [onTap] is set.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.onTap, this.onLongPress, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: Palette.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Palette.border)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: onTap, onLongPress: onLongPress, child: Padding(padding: padding, child: child)),
  );
}

/// Two to four views side by side; the mark slides to the chosen one. Equal widths, large targets.
class Choice<T> extends StatelessWidget {
  const Choice({super.key, required this.selected, required this.options, required this.onChanged});

  final T selected;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final at = options.keys.toList().indexOf(selected), n = options.length;
    final time = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 260);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Palette.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: Palette.border)),
      child: Stack(
        children: [
          if (at >= 0)
            Positioned.fill(
              child: AnimatedAlign(
                duration: time,
                curve: Curves.easeOutCubic,
                alignment: Alignment(n < 2 ? 0 : 2 * at / (n - 1) - 1, 0),
                child: FractionallySizedBox(
                  widthFactor: 1 / n,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFAE5C), Color(0xFFFF8F33)]),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final MapEntry(key: value, value: name) in options.entries)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: value == selected,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(value),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedDefaultTextStyle(
                            duration: time,
                            style: TextStyle(fontFamily: 'Roboto', fontSize: 14.5, fontWeight: FontWeight.w600, color: value == selected ? Palette.background : Palette.muted),
                            child: Text(name),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One of several values in a row.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.selected, required this.onTap, this.onLongPress, this.icon, this.color = Palette.accent, this.width});

  final String text;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final IconData? icon;
  final Color color;
  final double? width;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      animationDuration: const Duration(milliseconds: 180),
      color: selected ? color : Palette.surface,
      shape: StadiumBorder(side: BorderSide(color: selected ? color : const Color(0x26FFFFFF))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          width: width,
          constraints: const BoxConstraints(minHeight: 40),
          padding: EdgeInsets.symmetric(horizontal: width == null ? 14 : 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[Icon(icon, size: 18, color: selected ? Palette.background : color), const SizedBox(width: 7)],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(text, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: selected ? Palette.background : Palette.text)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Pills side by side that can be pushed sideways.
class PillRow extends StatelessWidget {
  const PillRow({super.key, required this.children, this.padding = 16});

  final List<Widget> children;
  final double padding;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(horizontal: padding),
    child: Row(children: [for (final (i, child) in children.indexed) Padding(padding: EdgeInsets.only(left: i == 0 ? 0 : 8), child: child)]),
  );
}

/// Content of a sheet from below. The button always stays visible.
class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.title, required this.child, this.text, this.done, this.onDone});

  final String title;
  final String? text, done;
  final Widget child;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), child: Heading(title)),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [if (text != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(text!, style: mutedText)), child],
              ),
            ),
          ),
          if (done != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: FilledButton(onPressed: onDone ?? () => Navigator.pop(context), child: Text(done!)),
            ),
        ],
      ),
    ),
  );
}

Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(context: context, isScrollControlled: true, useSafeArea: true, constraints: const BoxConstraints(maxWidth: 640), builder: builder);

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(header: true, child: Text(text, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.2)));
}

/// An icon on a soft patch of its colour.
class IconPatch extends StatelessWidget {
  const IconPatch(this.icon, this.color, {super.key, this.size = 44});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(size * 0.28)),
      child: Icon(icon, color: color, size: size * 0.52),
    ),
  );
}

/// A line in a sheet that does something.
class ActionRow extends StatelessWidget {
  const ActionRow({super.key, required this.icon, required this.title, this.text, required this.onTap, this.color = Palette.accent, this.selected = false});

  final IconData icon;
  final String title;
  final String? text;
  final VoidCallback onTap;
  final Color color;
  final bool selected;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          IconPatch(icon, color, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, height: 1.3)),
                if (text != null) Text(text!, style: const TextStyle(fontSize: 13.5, height: 1.35, color: Palette.muted)),
              ],
            ),
          ),
          if (selected) const Icon(Icons.check, color: Palette.accent),
        ],
      ),
    ),
  );
}

/// The large round button that starts and stops.
class PlayButton extends StatelessWidget {
  const PlayButton({super.key, required this.playing, required this.onTap, required this.label, this.size = 60});

  final bool playing;
  final VoidCallback? onTap;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: label,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: onTap == null ? null : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFB86B), Color(0xFFFF8526)]),
        color: onTap == null ? Palette.grid : null,
        boxShadow: [if (onTap != null) BoxShadow(color: Palette.accent.withValues(alpha: playing ? 0.45 : 0.22), blurRadius: playing ? 22 : 12)],
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AnimatedSwitcher(
            duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220),
            switchInCurve: Curves.easeOutBack,
            transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: RotationTransition(turns: Tween(begin: 0.75, end: 1.0).animate(animation), child: child)),
            child: Icon(playing ? Icons.stop_rounded : Icons.play_arrow_rounded, key: ValueKey(playing), size: size * 0.6, color: Palette.background),
          ),
        ),
      ),
    ),
  );
}

Future<bool> confirm(BuildContext context, {required String title, String? text, required String yes, required String no}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: text == null ? null : Text(text),
        actions: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(no)), TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(yes))],
      ),
    ) ??
    false;

/// Asks for a line of text, null if cancelled.
Future<String?> askText(BuildContext context, {required String title, required String value, required String done, String? hint}) => showSheet<String>(context, (_) => _AskText(title: title, value: value, done: done, hint: hint));

class _AskText extends StatefulWidget {
  const _AskText({required this.title, required this.value, required this.done, this.hint});
  final String title, value, done;
  final String? hint;

  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _text = TextEditingController(text: widget.value)..selection = TextSelection(baseOffset: 0, extentOffset: widget.value.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _finish() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) => SheetBody(
    title: widget.title,
    done: widget.done,
    onDone: _finish,
    child: TextField(controller: _text, autofocus: true, maxLength: 80, onSubmitted: (_) => _finish(), decoration: InputDecoration(hintText: widget.hint, counterText: '')),
  );
}

/// What to say when there is nothing to show.
class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.icon, required this.title, this.text, this.action, this.onAction});

  final IconData icon;
  final String title;
  final String? text, action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 42, color: Palette.muted),
        const SizedBox(height: 12),
        Text(title, style: titleText, textAlign: TextAlign.center),
        if (text != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(text!, style: mutedText, textAlign: TextAlign.center)),
        if (action != null) Padding(padding: const EdgeInsets.only(top: 16), child: FilledButton(onPressed: onAction, child: Text(action!))),
      ],
    ),
  );
}

/// The app's sign: a plectrum with three steps of a beat. While a beat plays, its light walks along.
class JamMark extends StatelessWidget {
  const JamMark({super.key, this.size = 28, this.pulse = 0, this.beat = 2});

  final double size, pulse;
  final int beat;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Transform.scale(scale: 1 + 0.10 * pulse, child: CustomPaint(size: Size.square(size), painter: _MarkPainter(pulse, beat))),
  );
}

/// The same drawing as web/icon.svg and the Android icon.
class _MarkPainter extends CustomPainter {
  _MarkPainter(this.pulse, this.beat);

  final double pulse;
  final int beat;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 32, 32), const Radius.circular(8)), Paint()..color = Palette.raised);
    canvas.drawPath(
      Path()
        ..moveTo(16, 27.2)
        ..cubicTo(10.6, 22.4, 5.6, 15, 5.6, 10.6)
        ..cubicTo(5.6, 6.9, 10.9, 5.4, 16, 5.4)
        ..cubicTo(21.1, 5.4, 26.4, 6.9, 26.4, 10.6)
        ..cubicTo(26.4, 15, 21.4, 22.4, 16, 27.2)
        ..close(),
      Paint()..color = Color.lerp(Palette.accent, const Color(0xFFFFC68A), pulse)!,
    );
    for (final (i, x) in const [8.8, 14.0, 19.2].indexed) {
      final lit = i == beat % 3 || beat == 3;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 9.3, 4, 4), const Radius.circular(1)), Paint()..color = lit ? const Color(0xFFFFF1DC) : const Color(0xFF14171F));
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.pulse != pulse || old.beat != beat;
}
