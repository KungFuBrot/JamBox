import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/analysis/recording.dart';
import 'package:jambox/audio/bass.dart';
import 'package:jambox/audio/choir.dart';
import 'package:jambox/audio/drums.dart';
import 'package:jambox/audio/speaker.dart';
import 'package:jambox/files/device.dart';
import 'package:jambox/library.dart';
import 'package:jambox/main.dart';
import 'package:jambox/music/beat.dart';
import 'package:jambox/music/chords.dart';
import 'package:jambox/ui/bass_view.dart';
import 'package:jambox/ui/beat_page.dart';
import 'package:jambox/ui/choir_view.dart';
import 'package:jambox/ui/look.dart';
import 'package:jambox/ui/song_page.dart';
import 'package:jambox/ui/tab_view.dart';
import 'package:jambox/ui/texts.dart';
import 'package:material_ui/material_ui.dart';

/// Pictures of the pages, if a folder is given: PICTURES=folder flutter test test/app_test.dart
final _pictures = Platform.environment['PICTURES'];

Future<void> _picture(WidgetTester tester, String name) async {
  if (_pictures == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('all')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2), data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_pictures/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _fonts() async {
  for (final (family, files) in [
    ('Roboto', ['assets/fonts/roboto-regular.ttf', 'assets/fonts/roboto-medium.ttf', 'assets/fonts/roboto-bold.ttf']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await loader.load();
  }
  final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/materialicons-regular.otf');
  if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
}

class _App {
  _App(this.library, this.device, this.speaker);
  final Library library;
  final MemoryDevice device;
  final SilentSpeaker speaker;
}

Future<_App> _start(WidgetTester tester, {Size size = const Size(412, 880), Lang lang = Lang.de, double text = 1, MemoryDevice? device}) async {
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final speaker = SilentSpeaker(), own = device ?? MemoryDevice(), library = Library(device: own, speaker: speaker, deviceLang: () => lang);
  await tester.runAsync(library.open);
  await library.openKits((asset) async => File(asset).readAsBytesSync());
  await tester.runAsync(() => library.openChoir((asset) async => File(asset).readAsBytesSync()));
  addTearDown(library.stage.silence);
  await tester.pumpWidget(RepaintBoundary(key: const ValueKey('all'), child: JamBoxApp(library: library)));
  await tester.pump();
  return _App(library, own, speaker);
}

Future<void> _wait(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

/// A recording that has already been listened to.
Future<void> _addRecording(WidgetTester tester, _App app) async {
  final heard = Transcript(
    seconds: 32,
    tuning: 0,
    beats: [for (var i = 0; i < 64; i++) i * 0.5],
    bars: [for (var i = 0; i < 64; i += 4) i],
    chords: [for (var i = 0; i < 64; i++) Chord.parse(const ['F', 'C', 'Dm', 'Bb'][i ~/ 4 % 4])],
  );
  final song = Song(id: 'aufnahme', kind: SongKind.recording, title: 'Meine Aufnahme', artist: 'Ich', fileName: 'a.mp3', opened: 5);
  app.device.files['song-aufnahme.json'] = utf8.encode(jsonEncode(heard.toJson()));
  app.library.change(() => app.library.songs.add(song));
  await _wait(tester);
}

void main() {
  setUpAll(_fonts);

  testWidgets('drum computer: set steps, change tempo and pattern, play', (tester) async {
    final app = await _start(tester), beat = app.library.beat;
    expect(find.text('Rock'), findsNWidgets(2), reason: 'the beat and the kit');
    await _picture(tester, '1-beats');

    // The first key of the chosen drum is on; a tap turns it off and on again.
    final key = find.bySemanticsLabel('Bassdrum, Schritt 1');
    await tester.tap(key);
    await tester.pump();
    expect(beat.patterns[0].steps[Drum.kick]![0], Hit.none);
    await tester.tap(key);
    await tester.pump();
    expect(beat.patterns[0].steps[Drum.kick]![0], Hit.normal);
    expect(app.speaker.fired, [Drum.kick.index]);
    await tester.longPress(key);
    expect(beat.patterns[0].steps[Drum.kick]![0], Hit.accent);

    await tester.tap(find.byTooltip('Schneller'));
    await tester.pump();
    expect(beat.bpm, 121);
    await tester.tap(find.text('B').first);
    await tester.pump();
    expect(app.library.beats.pattern, 1);

    await tester.tap(find.byType(PlayButton));
    await tester.pump(const Duration(milliseconds: 100));
    expect(app.library.beats.playing, isTrue);
    expect(app.speaker.written, greaterThan(0));
    await tester.tap(find.byType(PlayButton));
    await tester.pump();
    expect(app.speaker.running, isFalse);
    await _wait(tester);
    expect(jsonDecode(utf8.decode(app.device.files['library.json']!))['beat']['bpm'], 121);
  });

  /// Lets the sound be heard as time passes.
  Future<void> listen(WidgetTester tester, SilentSpeaker speaker, int milliseconds) async {
    for (var t = 0; t < milliseconds; t += 16) {
      speaker.heard = math.min(speaker.written.toDouble(), speaker.heard + 0.016 * soundRate);
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('what sounds lights up, and goes dark again', (tester) async {
    final app = await _start(tester), lights = tester.widget<BeatPage>(find.byType(BeatPage)).lights;
    await tester.tap(find.byType(PlayButton));
    await listen(tester, app.speaker, 30);
    expect(lights.level(Drum.kick), greaterThan(0.4));
    expect(lights.level(Drum.cowbell), 0);
    expect(lights.pulse, greaterThan(0.5));
    await listen(tester, app.speaker, 540);
    await _picture(tester, '1b-playing');
    await tester.tap(find.text('Pads'));
    await listen(tester, app.speaker, 1050);
    await _picture(tester, '2b-pads-playing');
    await tester.tap(find.byType(PlayButton));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(lights.level(Drum.kick), 0);
    expect(tester.hasRunningAnimations, isFalse, reason: 'nothing is drawn while nothing happens');
    await _wait(tester);
  });

  testWidgets('without animations if the phone says so', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _start(tester);
    await tester.tap(find.text('Lieder'));
    await _wait(tester);
    await tester.tap(find.text('Greensleeves'));
    await _wait(tester);
    await tester.tap(find.text('Akkorde').first);
    await tester.pump();
    expect(find.byType(ChordChart), findsOneWidget);
    expect(find.byType(TabView), findsNothing);
    await _wait(tester);
  });

  testWidgets('a song that plays', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.text('Lieder'));
    await _wait(tester);
    await tester.tap(find.text('Amazing Grace'));
    await _wait(tester);
    await tester.tap(find.byType(PlayButton));
    await listen(tester, app.speaker, 4650);
    expect(app.library.player.position.value, closeTo(4.6 * 92 / 60, 0.5));
    await _picture(tester, '5b-playing');
    app.library.stage.silence();
    await _wait(tester);
  });

  testWidgets('pads sound at once', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.text('Pads'));
    await tester.pump();
    await _picture(tester, '2-pads');
    await tester.tap(find.widgetWithText(DrumPad, 'Snare'));
    expect(app.speaker.fired, [Drum.snare.index]);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('bass: set notes, accents and slides, and turn the knobs', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.text('Bass'));
    await _wait(tester);
    final grid = find.byType(BassGrid), area = tester.getRect(grid), steps = app.library.beat.patterns[0].bass;
    // The third step in the row of the lowest note, and the switches below.
    final x = area.left + 62 + (area.width - 62) / 16 * 2.5;
    await tester.tapAt(Offset(x, area.top + 12.5 * 22));
    await tester.pump();
    expect(steps[2], const BassStep(0));
    expect(app.speaker.fired.last, 101);
    await tester.tapAt(Offset(x, area.top + 13 * 22 + 8 + 14));
    await tester.tapAt(Offset(x, area.top + 13 * 22 + 8 + 42));
    await tester.pump();
    expect(steps[2], const BassStep(0, true, true));
    await tester.tapAt(Offset(x, area.top + 12.5 * 22));
    await tester.pump();
    expect(steps[2], BassStep.none);

    await tester.dragUntilVisible(find.text('Sub'), find.byType(ListView).first, const Offset(0, -60));
    await tester.tap(find.text('Sub'));
    await tester.pump();
    expect(app.library.beat.bass.sound, BassSound.sub);
    await _wait(tester);
    expect(jsonDecode(utf8.decode(app.device.files['library.json']!))['beat']['bass']['sound'], 'sub');

    app.library.change(() {
      app.library.beats
        ..beat = programmed.firstWhere((b) => b.name == 'Acid').copy()
        ..pattern = 0;
    });
    await tester.drag(find.byType(ListView).first, const Offset(0, 900));
    await _wait(tester);
    await _picture(tester, '2c-bass');
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await _wait(tester);
    await _picture(tester, '2d-bass-knobs');
  });

  testWidgets('choir: set a chord, hold it, and choose who sings', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.text('Chor'));
    await _wait(tester);
    final grid = find.byType(ChoirGrid), area = tester.getRect(grid), steps = app.library.beat.patterns[0].choir;
    // The third step in the rows of the lowest note and of the fifth, and the switch below.
    final x = area.left + 62 + (area.width - 62) / 16 * 2.5;
    await tester.tapAt(Offset(x, area.top + 12.5 * 22));
    await tester.tapAt(Offset(x, area.top + 5.5 * 22));
    await tester.pump();
    expect(steps[2].chord, [0, 7]);
    expect(app.speaker.fired.last, 102);
    await tester.tapAt(Offset(x, area.top + 13 * 22 + 8 + 14));
    await tester.tapAt(Offset(x, area.top + 5.5 * 22));
    await tester.pump();
    expect(steps[2], const ChoirStep(1, true));

    await tester.dragUntilVisible(find.text('Frauen'), find.byType(ListView).first, const Offset(0, -60));
    await tester.tap(find.text('Frauen'));
    await _wait(tester);
    expect(jsonDecode(utf8.decode(app.device.files['library.json']!))['beat']['choir']['sound'], ChoirSound.women.name);

    app.library.change(() {
      app.library.beats
        ..beat = programmed.firstWhere((b) => b.name == 'Rave').copy()
        ..pattern = 3;
    });
    await tester.drag(find.byType(ListView).first, const Offset(0, 900));
    await _wait(tester);
    await _picture(tester, '2e-choir');
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await _wait(tester);
    await _picture(tester, '2f-choir-knobs');
  });

  testWidgets('the new kits can be chosen', (tester) async {
    final app = await _start(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await _wait(tester);
    await tester.tap(find.text('Industrial'));
    await _wait(tester);
    expect(app.library.beat.kit, Kit.industrial);
    await _picture(tester, '1c-kits');
  });

  testWidgets('techno can be rolled again and again, and kept', (tester) async {
    final app = await _start(tester), names = <String>{};
    await tester.tap(find.text('Rock').first);
    await _wait(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Zufälliger Techno'));
      await _wait(tester);
      names.add(app.library.beat.name);
      expect(app.library.beats.playing, isTrue);
      expect(app.library.beats.wholeChain, isTrue);
    }
    expect(names.length, greaterThan(1));
    await _picture(tester, '3b-random-techno');
    app.library.stage.silence();
    await tester.pump(const Duration(seconds: 1));
    final kept = jsonDecode(utf8.decode(app.device.files['library.json']!))['beat'] as Map<String, Object?>;
    expect(kept, app.library.beat.toJson());
  });

  testWidgets('beats can be saved and chosen', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.byTooltip('Mehr'));
    await _wait(tester);
    await tester.tap(find.text('Beat speichern'));
    await _wait(tester);
    await tester.enterText(find.byType(TextField), 'Mein Beat');
    await tester.tap(find.text('Speichern'));
    await _wait(tester);
    expect(app.library.savedBeats.single.name, 'Mein Beat');
    await tester.tap(find.text('Mein Beat').first);
    await _wait(tester);
    expect(find.text('Deine Beats'), findsOneWidget);
    await _picture(tester, '3-beat-list');
    await tester.ensureVisible(find.textContaining('House'));
    await tester.pump();
    await tester.tap(find.textContaining('House'));
    await _wait(tester);
    expect(app.library.beat.name, 'House');
    expect(app.library.beats.playing, isTrue);
    app.library.stage.silence();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a starter: tablature, speed, chords, words', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.text('Lieder'));
    await _wait(tester);
    await _picture(tester, '4-songs');
    await tester.tap(find.text('Greensleeves'));
    await _wait(tester);
    expect(find.byType(TabView), findsOneWidget);
    await _picture(tester, '5-tab');
    final player = app.library.player;
    await tester.tap(find.byTooltip('Langsamer'));
    await tester.pump();
    expect(player.speed, closeTo(0.95, 1e-9));

    await tester.tap(find.text('Text'));
    await _wait(tester);
    await tester.tap(find.text('Text einfügen'));
    await _wait(tester);
    await tester.enterText(find.byType(TextField), 'la la la\nlu lu lu');
    await tester.tap(find.text('Speichern'));
    await _wait(tester);
    expect(find.text('lu lu lu'), findsOneWidget);
    await _picture(tester, '6-words');
    await tester.tap(find.text('Akkorde').first);
    await _wait(tester);
    expect(find.byType(ChordChart), findsOneWidget);

    // Repeat bars 2 to 3.
    await tester.tap(find.byTooltip('Abschnitt wiederholen'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Takt 2:')));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Takt 3:')));
    await _wait(tester);
    expect(player.loop, (1.0, 7.0));
    await _picture(tester, '7-chords-loop');
    await tester.tap(find.byType(BackButton));
    await _wait(tester);
    expect(app.library.songs.firstWhere((s) => s.id == 'greensleeves').lyrics, 'la la la\nlu lu lu');
  });

  testWidgets('a recording: capo, corrections, other chord', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.text('Lieder'));
    await _wait(tester);
    await _addRecording(tester, app);
    await tester.tap(find.text('Meine Aufnahme'));
    await _wait(tester);
    await _picture(tester, '8-recording');
    final open = tester.widget<SongPage>(find.byType(SongPage)).open;

    await tester.tap(find.text('Kapo'));
    await _wait(tester);
    await _picture(tester, '9-capo');
    await tester.tap(find.textContaining('Leichter mit Kapo'));
    await _wait(tester);
    expect(open.song.capo, greaterThan(0));
    // It still sounds the same.
    final first = open.score.tracks.last.notes.where((n) => n.at < 4);
    expect(first.map((n) => n.pitch % 12).toSet().difference(Chord.parse('F')!.notes.toSet()), isEmpty);
    await tester.tap(find.text('Zupfen').last);
    await _wait(tester);
    await tester.tapAt(const Offset(200, 60));
    await _wait(tester);

    await tester.tap(find.byTooltip('Mehr').last);
    await _wait(tester);
    await tester.tap(find.text('Takt korrigieren'));
    await _wait(tester);
    await _picture(tester, '10-correct');
    await tester.tap(find.text('Halb so schnell'));
    await _wait(tester);
    expect(open.transcript!.beats.length, 32);
    await tester.tapAt(const Offset(200, 60));
    await _wait(tester);

    // The large chord on top opens its grips; there it can be replaced.
    final before = open.transcript!.chords.first;
    await tester.tapAt(tester.getTopLeft(find.byType(NowPlaying)) + const Offset(60, 60));
    await _wait(tester);
    await _picture(tester, '11-chord');
    await tester.scrollUntilVisible(find.textContaining('Falsch erkannt'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.textContaining('Falsch erkannt'));
    await _wait(tester);
    await tester.tap(find.text('Moll').last);
    await _wait(tester);
    await tester.tap(find.textContaining('Überall'));
    await _wait(tester);
    expect(open.transcript!.chords.first, isNot(before));
    expect(open.transcript!.chords.first!.type, ChordType.minor);
  });

  testWidgets('a Guitar Pro file is taken in and opened', (tester) async {
    final device = MemoryDevice()..toPick = Picked('riff.gp5', File('test/fixtures/riff.gp5').readAsBytesSync());
    final app = await _start(tester, device: device);
    await tester.tap(find.text('Lieder'));
    await _wait(tester);
    await tester.tap(find.text('Lied vom Gerät laden'));
    await _wait(tester);
    await _wait(tester);
    expect(find.byType(SongPage), findsOneWidget);
    expect(find.text('Riff'), findsWidgets);
    await _picture(tester, '12-riff');
    expect(app.library.songs.where((s) => s.kind == SongKind.sheet).single.title, 'Riff');
    await tester.tap(find.byType(BackButton));
    await _wait(tester);
  });

  testWidgets('a file that is no song is refused with an explanation', (tester) async {
    final device = MemoryDevice()..toPick = Picked('kaputt.mid', Uint8List.fromList([...'MThd'.codeUnits, ...List.filled(40, 0)]));
    await _start(tester, device: device);
    await tester.tap(find.text('Lieder'));
    await _wait(tester);
    await tester.tap(find.text('Lied vom Gerät laden'));
    await _wait(tester);
    expect(find.textContaining('kann JamBox nicht lesen'), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('looking up a chord, and naming a grip', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.text('Akkorde'));
    await _wait(tester);
    await tester.tap(find.text('A').first);
    await tester.pump();
    await tester.tap(find.text('Moll'));
    await _wait(tester);
    await _picture(tester, '13-chord-book');
    expect(find.text('Am'), findsOneWidget);
    expect(find.text('Töne: A  C  E'), findsOneWidget);
    await _picture(tester, '13-chord-book');
    await tester.tap(find.text('Üblich'));
    expect(app.speaker.fired, [100]);
    await tester.tap(find.text('Griff erkennen'));
    await _wait(tester);
    expect(find.text('C'), findsWidgets);
    await _picture(tester, '14-grip');
  });

  testWidgets('settings: English and German note names', (tester) async {
    final app = await _start(tester);
    await tester.tap(find.byTooltip('Einstellungen'));
    await _wait(tester);
    await _picture(tester, '15-settings');
    await tester.tap(find.text('English'));
    await _wait(tester);
    expect(find.text('Settings'), findsOneWidget);
    await tester.tap(find.text('German: H, B'));
    await _wait(tester);
    expect(app.library.texts.chord(Chord.parse('Bm')!), 'Hm');
  });

  for (final (name, size, text) in [('small phone', const Size(320, 568), 1.0), ('large letters', const Size(390, 800), 1.6), ('across', const Size(880, 400), 1.0), ('tablet', const Size(900, 1200), 1.0)]) {
    testWidgets('everything fits: $name', (tester) async {
      final app = await _start(tester, size: size, text: text, lang: name == 'tablet' ? Lang.en : Lang.de);
      final english = name == 'tablet';
      await _picture(tester, 'x-$name-beats');
      await tester.dragUntilVisible(find.text('Bass'), find.byType(ListView).first, const Offset(0, -60));
      await tester.pump();
      await tester.tap(find.text('Bass'));
      await _wait(tester);
      await _picture(tester, 'x-$name-bass');
      await tester.tap(find.text(english ? 'Choir' : 'Chor'));
      await _wait(tester);
      await _picture(tester, 'x-$name-choir');
      app.library.change(() => app.library.beats.wholeChain = true);
      await _wait(tester);
      await tester.tap(find.byIcon(Icons.library_music_outlined));
      await _wait(tester);
      await _addRecording(tester, app);
      await tester.tap(find.text('Meine Aufnahme'));
      await _wait(tester);
      await _picture(tester, 'x-$name-song');
      await tester.tap(find.byTooltip(english ? 'Mixer' : 'Mischpult'));
      await _wait(tester);
      await tester.tapAt(Offset(size.width / 2, 20));
      await _wait(tester);
      await tester.tap(find.byType(BackButton));
      await _wait(tester);
      await tester.tap(find.byIcon(Icons.menu_book_outlined));
      await _wait(tester);
      await _picture(tester, 'x-$name-chords');
    });
  }

  test('times and numbers', () {
    const de = Texts(Lang.de), en = Texts(Lang.en);
    expect(de.clock(83.9), '1:23');
    expect(de.percent(0.75), '75\u00a0%');
    expect(en.percent(0.75), '75%');
    expect(de.decimal(math.pi), '3,1');
  });
}
