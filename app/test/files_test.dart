import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart' hide Tags;
import 'package:jambox/files/open.dart';
import 'package:jambox/files/sheet.dart';
import 'package:jambox/files/tags.dart';
import 'package:jambox/music/score.dart';

Uint8List _zip(Map<String, String> files) {
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile.bytes(e.key, utf8.encode(e.value)));
  }
  return ZipEncoder().encodeBytes(archive);
}

const _gpif = '''
<GPIF><Score><Title><![CDATA[Neu]]></Title><Artist>Ich</Artist></Score>
<MasterTrack><Automations><Automation><Type>Tempo</Type><Bar>0</Bar><Position>0</Position><Value>60 3</Value></Automation></Automations></MasterTrack>
<Tracks><Track id="0"><Name>Git</Name><Sounds><Sound><MIDI><Program>27</Program></MIDI></Sound></Sounds><Staves><Staff><Properties>
<Property name="Tuning"><Pitches>38 45 50 55 59 64</Pitches></Property><Property name="CapoFret"><Fret>2</Fret></Property>
<Property name="DiagramCollection"><Items><Item id="7" name="Am"><Diagram stringCount="6" baseFret="0"><Fret string="1" fret="0"/><Fret string="2" fret="2"/><Fret string="3" fret="2"/><Fret string="4" fret="1"/><Fret string="5" fret="0"/></Diagram></Item></Items></Property>
</Properties></Staff></Staves></Track></Tracks>
<MasterBars><MasterBar><Time>3/4</Time><Bars>0</Bars></MasterBar></MasterBars>
<Bars><Bar id="0"><Voices>0 -1 -1 -1</Voices></Bar></Bars><Voices><Voice id="0"><Beats>0 1</Beats></Voice></Voices>
<Beats><Beat id="0"><Rhythm ref="0"/><Chord>7</Chord><Notes>0</Notes></Beat><Beat id="1"><Rhythm ref="1"/><Notes>1</Notes></Beat></Beats>
<Notes><Note id="0"><Properties><Property name="String"><String>0</String></Property><Property name="Fret"><Fret>5</Fret></Property></Properties></Note>
<Note id="1"><Properties><Property name="String"><String>5</String></Property><Property name="Fret"><Fret>3</Fret></Property><Property name="HopoDestination"><Enable/></Property></Properties></Note></Notes>
<Rhythms><Rhythm id="0"><NoteValue>Quarter</NoteValue><AugmentationDot count="1"/></Rhythm><Rhythm id="1"><NoteValue>Eighth</NoteValue></Rhythm></Rhythms></GPIF>''';

const _musicXml = '''<?xml version="1.0"?>
<score-partwise><work><work-title>Lied</work-title></work><part-list><score-part id="P1"><part-name>Gesang</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>2</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
<direction><sound tempo="90"/></direction><harmony><root><root-step>A</root-step></root><kind>minor-seventh</kind></harmony>
<note><pitch><step>A</step><octave>4</octave></pitch><duration>4</duration><tie type="start"/></note><note><pitch><step>C</step><alter>1</alter><octave>5</octave></pitch><duration>4</duration></note>
<barline><repeat direction="backward"/></barline></measure></part></score-partwise>''';

Uint8List _midi() {
  List<int> chunk(String name, List<int> data) => [...name.codeUnits, 0, 0, data.length >> 8, data.length & 255, ...data];
  return Uint8List.fromList([
    ...chunk('MThd', [0, 1, 0, 2, 0, 96]),
    ...chunk('MTrk', [0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20, 0, 0xff, 0x58, 4, 3, 2, 24, 8, 0, 0xff, 0x2f, 0]),
    // Two notes with running status, the second ended by a note-on without strength; then a drum.
    ...chunk('MTrk', [0, 0xc0, 24, 0, 0x90, 64, 100, 96, 60, 90, 0, 64, 0, 96, 60, 0, 0, 0x99, 38, 120, 48, 38, 0, 0, 0xff, 0x2f, 0]),
  ]);
}

void main() {
  test('the same riff from Guitar Pro 3, 4 and 5', () {
    for (final ending in ['gp3', 'gp4', 'gp5']) {
      final score = readScore(File('test/fixtures/riff.$ending').readAsBytesSync(), 'x.$ending'), track = score.tracks.single;
      expect((score.title, score.artist), ('Riff', 'JamBox'));
      // Two bars are repeated once, then comes the third.
      expect(score.bars.length, 5, reason: ending);
      expect(track.notes.length, 5 * 7);
      expect(track.notes.take(7).map((n) => n.fret), [0, 3, 5, 0, 3, 6, 5]);
      expect(track.notes.take(3).map((n) => n.at), [0, 0.5, 1]);
      expect(track.notes.first.pitch, 40);
      expect(track.notes[2].has(Way.hammer), isTrue, reason: 'the note that is reached');
      expect(track.notes.first.has(Way.palmMute), ending != 'gp3');
      expect(score.time.tempoAt(2), closeTo(96, 0.1));
      expect(track.program, 29);
    }
  });

  test('Guitar Pro 7', () {
    final score = readScore(_zip({'Content/score.gpif': _gpif}), 'neu.gp'), track = score.tracks.single;
    expect((score.title, track.capo, track.program), ('Neu', 2, 27));
    expect(score.bars.single.length, 3);
    // Tempo 60 counted in dotted quarters
    expect(score.time.tempoAt(1), closeTo(90, 0.1));
    expect([for (final n in track.notes) (n.at, n.string, n.fret, n.pitch)], [(0.0, 5, 5, 45), (1.5, 0, 3, 69)]);
    expect(track.notes.last.has(Way.hammer), isTrue);
    expect('${track.chords.single.shape}', 'x02210');
  });

  test('MusicXML, plain and packed', () {
    for (final bytes in [utf8.encode(_musicXml), _zip({'META-INF/container.xml': '<container><rootfiles><rootfile full-path="lied.xml"/></rootfiles></container>', 'lied.xml': _musicXml})]) {
      final score = readScore(bytes, 'lied.mxl'), track = score.tracks.single;
      expect((score.title, score.bars.length), ('Lied', 2));
      expect(track.notes.map((n) => n.pitch), [69, 73, 69, 73]);
      expect(track.fretted, isFalse);
      expect(track.notes.every((n) => n.string >= 0 && n.fret >= 0), isTrue);
      expect(track.chords.first.name, 'Am7');
      expect(score.time.tempoAt(1), closeTo(90, 0.1));
    }
  });

  test('MIDI', () {
    final score = readScore(_midi(), 'stück_eins.mid');
    expect(score.title, 'stück eins');
    expect(score.bars.first.length, 3);
    final guitar = score.tracks.firstWhere((t) => !t.drums), drums = score.tracks.firstWhere((t) => t.drums);
    expect([for (final n in guitar.notes) (n.at, n.length, n.pitch)], [(0.0, 1.0, 64), (1.0, 1.0, 60)]);
    expect(guitar.program, 24);
    expect(drums.notes.single.pitch, 38);
    expect(score.time.tempoAt(1), closeTo(120, 0.1));
  });

  test('broken files are refused, and quickly', () {
    final whole = [
      File('test/fixtures/riff.gp5').readAsBytesSync(),
      _zip({'Content/score.gpif': _gpif}),
      _midi(),
      Uint8List.fromList(utf8.encode(_musicXml)),
      Uint8List.fromList([...'BCFZ'.codeUnits, 255, 255, 0, 0, for (var i = 0; i < 300; i++) (i * 73) & 255]),
    ];
    for (final file in whole) {
      for (var cut = 0; cut < file.length; cut += file.length ~/ 23 + 1) {
        for (final bytes in [Uint8List.sublistView(file, 0, cut), Uint8List.fromList(file)..[cut] ^= 0x5a]) {
          try {
            readScore(bytes, 'x');
          } on BadFile {
            continue;
          }
        }
      }
    }
  });

  test('repeats with different endings', () {
    SheetBar bar({bool open = false, int plays = 0, int rounds = 0}) => SheetBar(4, 4)
      ..open = open
      ..plays = plays
      ..rounds = rounds;
    expect(playOrder([bar(), bar(plays: 3), bar()]), [0, 1, 0, 1, 0, 1, 2]);
    expect(playOrder([bar(), bar(open: true), bar(plays: 2, rounds: 1), bar(rounds: 2), bar()]), [0, 1, 2, 1, 3, 4]);
    expect(playOrder([bar(open: true, plays: 2), bar(open: true), bar(plays: 2)]), [0, 0, 1, 2, 1, 2]);
  });

  test('sound files are told from song files', () {
    expect(looksLikeSheet(File('test/fixtures/riff.gp4').readAsBytesSync()), isTrue);
    expect(looksLikeSheet(_midi()), isTrue);
    expect(looksLikeSheet(Uint8List.fromList(utf8.encode(_musicXml))), isTrue);
    expect(looksLikeSheet(Uint8List.fromList([0x49, 0x44, 0x33, 4, ...List.filled(40, 0)])), isFalse);
    expect(looksLikeSheet(Uint8List.fromList([...'RIFF....WAVEfmt '.codeUnits, ...List.filled(40, 0)])), isFalse);
  });

  test('title, artist and words inside an MP3', () {
    List<int> frame(String name, List<int> data) => [...name.codeUnits, 0, 0, 0, data.length, 0, 0, ...data];
    final frames = [
      ...frame('TIT2', [3, ...utf8.encode('Übung')]),
      ...frame('TPE1', [1, 0xff, 0xfe, 0x49, 0, 0x63, 0, 0x68, 0]),
      ...frame('USLT', [3, ...'deu'.codeUnits, 0, ...utf8.encode('la la\nla')]),
    ];
    final tags = Tags.read(Uint8List.fromList([...'ID3'.codeUnits, 3, 0, 0, 0, 0, frames.length >> 7, frames.length & 127, ...frames, ...List.filled(30, 0)]));
    expect((tags.title, tags.artist, tags.lyrics), ('Übung', 'Ich', 'la la\nla'));
    expect(Tags.read(Uint8List(50)).title, isNull);
  });
}
