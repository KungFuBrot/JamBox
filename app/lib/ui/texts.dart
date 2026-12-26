/// Everything that depends on the language.
///
/// Texts stand where they are used, as pairs: `t('Lieder', 'Songs')`. So a missing translation cannot happen,
/// and both versions are always changed together.
library;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:material_ui/material_ui.dart';

import '../music/chords.dart';
import '../music/score.dart';

enum Lang { de, en }

class Texts {
  const Texts(this.lang, {this.notes = const NoteNames()});

  final Lang lang;

  /// How notes and chords are called; many German books write H for B.
  final NoteNames notes;

  bool get german => lang == Lang.de;

  String call(String de, String en) => german ? de : en;

  /// 7.85 -> "7,9" or "7.9"
  String decimal(double value, [int digits = 1]) => value.toStringAsFixed(digits).replaceAll('.', german ? ',' : '.');

  /// 0.75 -> "75 %" or "75%"
  String percent(double fraction) => '${(fraction * 100).round()}${german ? '\u00a0%' : '%'}';

  /// 83.4 -> "1:23"
  String clock(double seconds) {
    final s = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
    return '${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}';
  }

  String chord(Chord chord) => chord.name(notes);

  /// The name of a mark: understood chords as the user wants to read them, others as they stand in the file.
  String mark(ChordMark mark) => mark.chord == null ? mark.name : chord(mark.chord!);

  static Texts of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<TextsScope>()!.texts;
}

class TextsScope extends InheritedWidget {
  const TextsScope({super.key, required this.texts, required super.child});

  final Texts texts;

  @override
  bool updateShouldNotify(TextsScope old) => old.texts.lang != texts.lang || old.texts.notes.german != texts.notes.german;
}

/// German labels for the few texts that come from Flutter itself, mostly for screen readers.
class GermanLabels extends DefaultMaterialLocalizations {
  const GermanLabels();

  static const delegates = <LocalizationsDelegate<Object>>[_LabelsDelegate(), _CupertinoDelegate()];

  @override
  String get backButtonTooltip => 'Zurück';
  @override
  String get closeButtonTooltip => 'Schließen';
  @override
  String get closeButtonLabel => 'Schließen';
  @override
  String get cancelButtonLabel => 'Abbrechen';
  @override
  String get okButtonLabel => 'OK';
  @override
  String get copyButtonLabel => 'Kopieren';
  @override
  String get cutButtonLabel => 'Ausschneiden';
  @override
  String get pasteButtonLabel => 'Einfügen';
  @override
  String get selectAllButtonLabel => 'Alles auswählen';
  @override
  String get modalBarrierDismissLabel => 'Schließen';
  @override
  String get licensesPageTitle => 'Lizenzen';
  @override
  String get viewLicensesButtonLabel => 'Lizenzen ansehen';
  @override
  String get expandedIconTapHint => 'Zuklappen';
  @override
  String get collapsedIconTapHint => 'Aufklappen';
  @override
  String get refreshIndicatorSemanticLabel => 'Aktualisieren';
  @override
  String licensesPackageDetailText(int licenseCount) => licenseCount == 1 ? '1 Lizenz' : '$licenseCount Lizenzen';
  @override
  String tabLabel({required int tabIndex, required int tabCount}) => 'Tab $tabIndex von $tabCount';
}

class _LabelsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _LabelsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'de';
  @override
  Future<MaterialLocalizations> load(Locale locale) async => const GermanLabels();
  @override
  bool shouldReload(_LabelsDelegate old) => false;
}

/// Flutter insists on these for every language; the app uses no such widgets itself.
class _CupertinoDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const _CupertinoDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'de';
  @override
  Future<CupertinoLocalizations> load(Locale locale) => DefaultCupertinoLocalizations.load(locale);
  @override
  bool shouldReload(_CupertinoDelegate old) => false;
}
