import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'audio/speaker.dart';
import 'files/device.dart';
import 'library.dart';
import 'ui/beat_page.dart';
import 'ui/chords_page.dart';
import 'ui/look.dart';
import 'ui/motion.dart';
import 'ui/settings_page.dart';
import 'ui/songs_page.dart';
import 'ui/texts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Palette.surface,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Basic Pitch'], await rootBundle.loadString('assets/licenses/basic-pitch.txt'));
    yield LicenseEntryWithLineBreaks(['Roboto'], await rootBundle.loadString('assets/fonts/LICENSE.txt'));
    yield LicenseEntryWithLineBreaks(['Drum recordings and beats'], await rootBundle.loadString('assets/licenses/drums.txt'));
    yield LicenseEntryWithLineBreaks(['Choir recordings'], await rootBundle.loadString('assets/licenses/choir.txt'));
    yield LicenseEntryWithLineBreaks(['Meta Steel Guitar'], await rootBundle.loadString('assets/licenses/guitar.txt'));
  });
  final library = Library(device: Device(), speaker: Speaker(), deviceLang: () => WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'de' ? Lang.de : Lang.en);
  await library.open();
  Future<Uint8List> read(String asset) async => Uint8List.sublistView(await rootBundle.load(asset));
  unawaited(library.openKits(read));
  unawaited(library.openGuitar(read));
  unawaited(library.openChoir(read));
  runApp(JamBoxApp(library: library));
}

class JamBoxApp extends StatefulWidget {
  const JamBoxApp({super.key, required this.library});

  final Library library;

  @override
  State<JamBoxApp> createState() => _JamBoxAppState();
}

class _JamBoxAppState extends State<JamBoxApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => setState(() {}); // the phone's language changed

  /// Leaving the app: no sound from a pocket, and do not wait with saving.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      widget.library
        ..stage.silence()
        ..save();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.library,
    builder: (context, _) {
      final texts = widget.library.texts;
      return TextsScope(
        texts: texts,
        child: MaterialApp(
          title: 'JamBox',
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          locale: Locale(texts.lang.name),
          supportedLocales: const [Locale('de'), Locale('en')],
          localizationsDelegates: GermanLabels.delegates,
          scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          // Lines that run across a whole computer screen are hard to read.
          builder: (context, child) => ColoredBox(
            color: Palette.background,
            child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: child)),
          ),
          home: HomePage(library: widget.library),
        ),
      );
    },
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.library});

  final Library library;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  final _pages = PageController();
  late final _lights = DrumLights(this, widget.library.beats);
  int _tab = 0;

  static const _songsTab = 1;

  @override
  void initState() {
    super.initState();
    widget.library.device.listenForShared(_shared);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(widget.library.loadKit()));
  }

  @override
  void dispose() {
    _pages.dispose();
    _lights.dispose();
    super.dispose();
  }

  /// A file from another app.
  void _shared(Picked file) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    Navigator.popUntil(context, (route) => route.isFirst);
    _pages.jumpToPage(_songsTab);
    unawaited(takeIn(context, widget.library, file));
  });

  @override
  Widget build(BuildContext context) {
    final t = Texts.of(context), library = widget.library;
    final tabs = [
      ('Beats', t('Drumcomputer', 'Drum computer'), Icons.grid_view_outlined, Icons.grid_view_rounded),
      (t('Lieder', 'Songs'), t('Lieder', 'Songs'), Icons.library_music_outlined, Icons.library_music),
      (t('Akkorde', 'Chords'), t('Akkorde', 'Chords'), Icons.menu_book_outlined, Icons.menu_book),
    ];
    return PopScope(
      canPop: _tab == 0, // back leads to the first tab before it leaves the app
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _pages.jumpToPage(0);
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          flexibleSpace: BeatGlow(lights: _lights),
          title: Row(
            children: [
              ListenableBuilder(listenable: _lights, builder: (context, _) => calm(context) || !library.beats.playing ? const JamMark() : JamMark(pulse: _lights.pulse, beat: _lights.beat)),
              const SizedBox(width: 10),
              Flexible(child: Swap(child: Text(tabs[_tab].$2, key: ValueKey(_tab), overflow: TextOverflow.ellipsis))),
            ],
          ),
          actions: [
            IconButton(
              tooltip: t('Einstellungen', 'Settings'),
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SettingsPage(library: library))),
            ),
          ],
        ),
        body: PageView(
          controller: _pages,
          onPageChanged: (i) => setState(() => _tab = i),
          children: [BeatPage(library: library, lights: _lights), SongsPage(library: library), ChordsPage(library: library)],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => (i - _tab).abs() == 1 ? _pages.animateToPage(i, duration: const Duration(milliseconds: 250), curve: Curves.easeOut) : _pages.jumpToPage(i),
          destinations: [for (final (name, _, icon, selected) in tabs) NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: name)],
        ),
      ),
    );
  }
}
