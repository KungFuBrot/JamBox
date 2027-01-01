library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../library.dart';
import 'look.dart';
import 'texts.dart';

/// Must match `version` in pubspec.yaml; a test checks that.
const appVersion = '1.2.0';

const repoUrl = 'https://github.com/KungFuBrot/JamBox';
const appSite = 'https://kungfubrot.github.io/JamBox/';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.library});

  final Library library;

  Future<void> _open(BuildContext context, String url) async {
    final t = Texts.of(context), messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } on Object {
      opened = false;
    }
    if (!opened) messenger.showSnackBar(SnackBar(content: Text(t('Der Link ließ sich nicht öffnen.', 'The link could not be opened.'))));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final t = Texts.of(context);
      return Scaffold(
        appBar: AppBar(title: Text(t('Einstellungen', 'Settings'))),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            Text(t('Sprache', 'Language'), style: titleText),
            const SizedBox(height: 10),
            Choice<Lang?>(
              selected: library.lang,
              options: {null: kIsWeb ? t('Automatisch', 'Automatic') : t('Wie das Handy', 'Like the phone'), Lang.de: 'Deutsch', Lang.en: 'English'},
              onChanged: (lang) => library.lang = lang,
            ),
            const SizedBox(height: 24),
            Text(t('Notennamen', 'Names of the notes'), style: titleText),
            const SizedBox(height: 10),
            Choice<bool>(selected: library.germanNotes, options: {false: t('International: B, Bb', 'International: B, Bb'), true: t('Deutsch: H, B', 'German: H, B')}, onChanged: (v) => library.germanNotes = v),
            const SizedBox(height: 24),
            Text(t('Wie genau ist die Erkennung?', 'How exact is the recognition?'), style: titleText),
            const SizedBox(height: 6),
            Text(
              t(
                'Akkorde stimmen bei Bandaufnahmen meist, aber nicht immer. Bei Jazz und ungewöhnlichen Akkorden liegt JamBox öfter daneben. Einzelne Töne sind ein guter Anfang, kein fertiges Notenblatt. Akkorde und Takt lassen sich im Lied korrigieren.',
                'Chords in band recordings are mostly right, but not always. With jazz and unusual chords JamBox is wrong more often. Single notes are a good start, not a finished score. Chords and beat can be corrected in the song.',
              ),
              style: const TextStyle(height: 1.5),
            ),
            const SizedBox(height: 24),
            Text(t('Datenschutz', 'Privacy'), style: titleText),
            const SizedBox(height: 6),
            Text(t('Kein Konto, kein Tracking, keine Werbung, kein Internet. Lieder, Texte und Beats bleiben auf diesem Gerät.', 'No account, no tracking, no ads, no internet. Songs, lyrics and beats stay on this device.'), style: const TextStyle(height: 1.5)),
            const SizedBox(height: 28),
            Row(
              children: [
                const JamMark(size: 40),
                const SizedBox(width: 12),
                Expanded(child: Text(t('JamBox $appVersion\nEin privates Projekt.', 'JamBox $appVersion\nA private project.'), style: const TextStyle(height: 1.45))),
              ],
            ),
            const SizedBox(height: 8),
            Text(t('Einzelne Töne erkennt „Basic Pitch“ von Spotify (Apache 2.0).', 'Single notes are recognised by "Basic Pitch" by Spotify (Apache 2.0).'), style: mutedText),
            const SizedBox(height: 6),
            Text(
              t(
                'Das Schlagzeug ist echt aufgenommen: „Virtuosity Drums“, „Big Rusty Drums“ und „VCSL“ (CC0), 808 von Chris Beckstrom (CC BY 4.0), Techno und Industrial aus „Sonic Pi“ (CC0). Im Chor singen die Stimmen aus „VocalSet“, zusammengestellt als „epic-choir“ von thepok (CC BY 4.0). Die gespielten Beats stammen aus dem „Groove MIDI Dataset“ von Google (CC BY 4.0).',
                'The drums are real recordings: "Virtuosity Drums", "Big Rusty Drums" and "VCSL" (CC0), 808 by Chris Beckstrom (CC BY 4.0), Techno and Industrial from "Sonic Pi" (CC0). The choir are the voices of "VocalSet", put together as "epic-choir" by thepok (CC BY 4.0). The played beats come from the "Groove MIDI Dataset" by Google (CC BY 4.0).',
              ),
              style: mutedText,
            ),
            for (final (icon, text, action) in [
              kIsWeb
                  ? (Icons.android, t('Als App für Android holen', 'Get the Android app'), () => _open(context, '$repoUrl#install'))
                  : (Icons.open_in_new, t('Im Browser öffnen, auch am Computer', 'Open in the browser, also on a computer'), () => _open(context, appSite)),
              (Icons.new_releases_outlined, t('Neue Versionen und Quellcode', 'New versions and source code'), () => _open(context, '$repoUrl/releases')),
              (Icons.description_outlined, t('Lizenzen der verwendeten Software', 'Licences of the software used'), () => showLicensePage(context: context, applicationName: 'JamBox', applicationVersion: appVersion)),
            ])
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)), onPressed: action, icon: Icon(icon, size: 18), label: Text(text)),
              ),
          ],
        ),
      );
    },
  );
}
