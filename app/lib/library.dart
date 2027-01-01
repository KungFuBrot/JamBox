/// Everything the app keeps: beats, songs and settings. Also opens and imports songs.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'analysis/recording.dart';
import 'analysis/signal.dart';
import 'audio/bass.dart';
import 'audio/beat_player.dart';
import 'audio/choir.dart';
import 'audio/drums.dart';
import 'audio/guitar.dart';
import 'audio/player.dart';
import 'audio/song_player.dart';
import 'audio/speaker.dart';
import 'audio/strings.dart';
import 'files/device.dart';
import 'files/open.dart';
import 'files/sheet.dart';
import 'files/tags.dart';
import 'music/accompany.dart';
import 'music/beat.dart';
import 'music/chords.dart';
import 'music/score.dart';
import 'music/starters.dart';
import 'ui/texts.dart';

enum SongKind { starter, sheet, recording }

/// A song in the list, with what the user has set for it.
class Song {
  Song({required this.id, required this.kind, required this.title, this.artist = '', this.fileName = '', this.opened = 0, this.style = Style.pick, this.capo = 0, Map<String, String>? grips, this.lyrics = '', this.speed = 1, this.track = 0})
    : grips = grips ?? {};

  final String id;
  final SongKind kind;
  String title, artist, fileName, lyrics;

  /// When it was last opened, for the order of the list.
  int opened;
  Style style;
  int capo;

  /// Grips chosen instead of the usual ones, by the name of the chord.
  final Map<String, String> grips;
  double speed;
  int track;

  Map<String, Object?> toJson() => {
    'id': id, 'kind': kind.name, 'title': title, 'artist': artist, 'file': fileName, 'opened': opened, //
    'style': style.name, 'capo': capo, 'grips': grips, 'lyrics': lyrics, 'speed': speed, 'track': track,
  };

  static Song? fromJson(Map<String, Object?> json) {
    final kind = SongKind.values.where((k) => k.name == json['kind']).firstOrNull, id = json['id'];
    if (kind == null || id is! String) return null;
    return Song(
      id: id,
      kind: kind,
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      fileName: json['file'] as String? ?? '',
      opened: (json['opened'] as num?)?.toInt() ?? 0,
      style: Style.values.firstWhere((s) => s.name == json['style'], orElse: () => Style.pick),
      capo: ((json['capo'] as num?)?.toInt() ?? 0).clamp(0, 9),
      grips: {if (json['grips'] is Map) for (final e in (json['grips']! as Map).entries) '${e.key}': '${e.value}'},
      lyrics: json['lyrics'] as String? ?? '',
      speed: ((json['speed'] as num?)?.toDouble() ?? 1).clamp(SongPlayer.slowest, SongPlayer.fastest),
      track: (json['track'] as num?)?.toInt() ?? 0,
    );
  }

  String get _data => 'song-$id.json';
  String get _original => 'song-$id.${fileName.contains('.') ? fileName.split('.').last.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '') : 'bin'}';
}

/// Why a file could not become a song.
enum Trouble { unreadable, silent, long }

class ImportFailed implements Exception {
  const ImportFailed(this.trouble);
  final Trouble trouble;
}

class Library extends ChangeNotifier {
  Library({required this.device, required Speaker speaker, required this.deviceLang}) : stage = Stage(speaker) {
    beats = BeatPlayer(stage);
    player = SongPlayer(stage);
  }

  final Device device;
  final Stage stage;
  late final BeatPlayer beats;
  late final SongPlayer player;

  /// The language of the phone.
  final Lang Function() deviceLang;

  /// Null: as the phone.
  Lang? _lang;
  bool _germanNotes = false;
  final savedBeats = <Beat>[];
  final songs = <Song>[];

  Lang? get lang => _lang;
  set lang(Lang? value) => change(() => _lang = value);
  bool get germanNotes => _germanNotes;
  set germanNotes(bool value) => change(() => _germanNotes = value);

  Texts get texts => Texts(_lang ?? deviceLang(), notes: NoteNames(german: _germanNotes));

  Beat get beat => beats.beat;

  // ---------------------------------------------------------------- keeping

  static const _file = 'library.json';

  Future<void> open() async {
    await device.open();
    Map<String, Object?> json = const {};
    try {
      final bytes = await device.read(_file);
      if (bytes != null) json = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    } on Object catch (e) {
      debugPrint('library: $e');
    }
    List<Map<String, Object?>> list(String key) => json[key] is List ? (json[key]! as List).whereType<Map<String, Object?>>().toList() : const [];
    _lang = Lang.values.where((l) => l.name == json['lang']).firstOrNull;
    _germanNotes = json['germanNotes'] == true;
    savedBeats.addAll(list('beats').map(Beat.fromJson));
    songs.addAll(list('songs').map(Song.fromJson).nonNulls);
    for (final s in starters) {
      if (songs.every((x) => x.id != s.id) && !(json['removed'] is List && (json['removed']! as List).contains(s.id))) {
        songs.add(Song(id: s.id, kind: SongKind.starter, title: '', style: s.style));
      }
    }
    if (json['removed'] is List) _removed.addAll((json['removed']! as List).whereType<String>());
    beats
      ..beat = json['beat'] is Map<String, Object?> ? Beat.fromJson(json['beat']! as Map<String, Object?>) : grooves.first.copy()
      ..wholeChain = json['wholeChain'] == true || json['beat'] == null;
    notifyListeners();
  }

  final _removed = <String>{};
  Timer? _timer;

  /// Changes something and keeps it a little later, as changes often come in rows.
  void change(VoidCallback action) {
    action();
    notifyListeners();
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 600), save);
  }

  Future<void> save() async {
    _timer?.cancel();
    _timer = null;
    final json = {
      'lang': _lang?.name,
      'germanNotes': _germanNotes,
      'beat': beat.toJson(),
      'wholeChain': beats.wholeChain,
      'beats': [for (final b in savedBeats) b.toJson()],
      'songs': [for (final s in songs) s.toJson()],
      'removed': [..._removed],
    };
    try {
      await device.write(_file, utf8.encode(jsonEncode(json)));
    } on Object catch (e) {
      debugPrint('library: $e');
    }
  }

  // ---------------------------------------------------------------- drums

  Kit? _loaded;
  final _pads = <Drum>{};

  /// Fetches the recordings of all kits, first those that are needed first.
  Future<void> openKits(Future<Uint8List> Function(String asset) read) async {
    for (final kit in {beat.kit, Kit.studio, Kit.tr808, ...Kit.values}) {
      if (kit.isReady) continue;
      try {
        kit.open(await read(kit.asset));
      } on Object catch (e) {
        debugPrint('${kit.asset}: $e');
        continue;
      }
      if (kit == beat.kit) unawaited(loadKit());
    }
  }

  /// Loads the sounds of the kit, so that the first touch of a pad is not late. One drum after the other: all at once
  /// would take so long that a beat which is playing breaks off.
  Future<void> loadKit() async {
    final kit = beat.kit;
    if (_loaded == kit || !kit.isReady) return;
    _loaded = kit;
    _pads.clear();
    for (final d in Drum.values) {
      _loadPad(d);
      beats.prepare([d]);
      await Future<void>.delayed(Duration.zero);
      if (_loaded != kit) return;
    }
  }

  void _loadPad(Drum d) {
    final kit = _loaded;
    if (kit == null || !_pads.add(d)) return;
    for (var round = 0; round < _roundsOf(d); round++) {
      final take = kit.take(d, _padStrength, round)!;
      Float32List sound(Int16List x) => Float32List.fromList([for (final v in x) v / 32768]);
      stage.speaker.prepare(d.index + 20 * round, sound(take.left), identical(take.left, take.right) ? null : sound(take.right));
    }
  }

  /// As hard as a finger hits a pad. The drums that come most often have two recordings that take turns.
  static const _padStrength = 0.9;
  static int _roundsOf(Drum drum) => const {Drum.kick, Drum.snare, Drum.hat}.contains(drum) ? 2 : 1;
  int _touches = 0;

  /// Plays a drum at once, next to whatever is playing.
  void hit(Drum drum, [double velocity = _padStrength]) {
    unawaited(loadKit());
    _loadPad(drum);
    stage.speaker.fire(drum.index + 20 * (_touches++ % _roundsOf(drum)), (Kit.gain(velocity) * beat.volumes[drum]!).clamp(0, 1));
  }

  /// Plays a note of the bass, in semitones above its root.
  void hearBass(int note, {bool accent = false}) {
    const id = 101;
    final bass = beat.bass;
    stage.speaker.prepare(id, BassSynth.note(bass.sound, (bass.root + note).toDouble(), cutoff: bass.cutoff, resonance: bass.resonance, accent: accent));
    stage.speaker.fire(id, bass.volume.clamp(0, 1).toDouble());
  }

  /// Plays a chord of the choir, in semitones above its root.
  void hearChoir(List<int> notes) {
    if (!ChoirSynth.isReady || notes.isEmpty) return;
    const id = 102;
    final choir = beat.choir;
    final (left, right) = ChoirSynth.chord(choir.sound, [for (final n in notes) (beat.choirRoot + n).toDouble()], cutoff: choir.cutoff, hall: choir.hall);
    stage.speaker.prepare(id, left, right);
    stage.speaker.fire(id, choir.volume.clamp(0, 1).toDouble());
  }

  Future<void> openChoir(Future<Uint8List> Function(String asset) read) async {
    if (ChoirSynth.isReady) return;
    try {
      await ChoirSynth.open(await read(ChoirSynth.asset));
    } on Object catch (e) {
      debugPrint('${ChoirSynth.asset}: $e');
    }
  }

  /// The string model also works if the recordings are still loading or unavailable.
  Future<void> openGuitar(Future<Uint8List> Function(String asset) read) async {
    try {
      player.guitar = await SteelGuitar.load(await read(SteelGuitar.asset));
    } on Object catch (e) {
      debugPrint('${SteelGuitar.asset}: $e');
    }
  }

  /// Lets a grip sound, from the lowest to the highest string.
  void strum(List<int?> pitches) {
    const id = 100, seconds = 3;
    // Only calculated strings go through the wooden body, the recordings already have one.
    final out = Float64List(soundRate * seconds), wood = Float64List(out.length), body = Body();
    for (final (i, p) in [for (final p in pitches) ?p].indexed) {
      final voice = StringVoice(i, i, Tone.steel, p.toDouble(), 0.8, guitar: player.guitar, frames: out.length);
      voice.render(voice.recorded ? out : wood, i * 900, out.length);
    }
    stage.speaker.prepare(id, Float32List.fromList([for (final (i, v) in out.indexed) ((v + body(wood[i])) * 0.42 * math.min(1, (out.length - i) / 4000)).clamp(-1.0, 1.0)]));
    stage.speaker.fire(id, 1);
  }

  // ---------------------------------------------------------------- songs

  Starter? starterOf(Song song) => song.kind == SongKind.starter ? starters.where((s) => s.id == song.id).firstOrNull : null;

  String titleOf(Song song) {
    if (song.title.isNotEmpty) return song.title;
    final starter = starterOf(song);
    return starter == null ? song.fileName : texts(starter.de, starter.en);
  }

  String artistOf(Song song) {
    if (song.artist.isNotEmpty) return song.artist;
    final starter = starterOf(song);
    return starter == null ? '' : texts(starter.fromDe, starter.fromEn);
  }

  /// The ones opened last come first.
  List<Song> get ordered => [...songs]..sort((a, b) => b.opened.compareTo(a.opened));

  Future<void> remove(Song song) async {
    change(() {
      songs.remove(song);
      if (song.kind == SongKind.starter) _removed.add(song.id);
    });
    if (song.kind == SongKind.starter) return;
    await device.delete(song._data);
    await device.delete(song._original);
  }

  String _newId() => '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1296).toRadixString(36)}';

  static const longest = 15 * 60;

  /// Takes in a file with notes. Throws [ImportFailed].
  Future<Song> addSheet(Picked file) async {
    final Score score;
    try {
      score = readScore(file.bytes, file.name);
    } on BadFile catch (e) {
      debugPrint('$e');
      throw const ImportFailed(Trouble.unreadable);
    }
    final song = Song(id: _newId(), kind: SongKind.sheet, title: score.title, artist: score.artist, fileName: file.name, opened: DateTime.now().millisecondsSinceEpoch, track: bestTrack(score));
    await device.write(song._original, file.bytes);
    change(() => songs.add(song));
    return song;
  }

  /// The track to show first: a guitar with chords or many notes, not the drums.
  static int bestTrack(Score score) {
    var best = 0, top = -1;
    for (final (i, t) in score.tracks.indexed) {
      final points = (t.drums ? 0 : 1000) + (t.isGuitar ? 2000 : 0) + (t.fretted ? 500 : 0) - (t.isBass ? 700 : 0) + math.min<int>(400, t.notes.length);
      if (points > top) {
        top = points;
        best = i;
      }
    }
    return best;
  }

  /// Listens to a recording and makes a song of it. Throws [ImportFailed] or [Cancelled].
  Future<Song> addRecording(Picked file, {required bool single, required void Function(double) progress, required bool Function() stopped, required Future<Uint8List> Function() model}) async {
    final tags = Tags.read(file.bytes);
    final song = Song(id: _newId(), kind: SongKind.recording, title: '', fileName: file.name, opened: DateTime.now().millisecondsSinceEpoch, lyrics: tags.lyrics ?? '');
    var kept = false;
    try {
      await device.write(song._original, file.bytes);
      final Decoded decoded;
      try {
        decoded = await device.decode(song._original);
      } on Object catch (e) {
        debugPrint('decode: $e');
        throw const ImportFailed(Trouble.unreadable);
      }
      if (decoded.sound.seconds < 5 || _silent(decoded.sound)) throw const ImportFailed(Trouble.silent);
      if (decoded.sound.seconds > longest) throw const ImportFailed(Trouble.long);
      final weights = single ? await model() : Uint8List(0);
      final transcript = await transcribe(decoded.sound, single: single, model: () => weights, progress: progress, stopped: stopped);
      if (transcript.beats.length < 8) throw const ImportFailed(Trouble.silent);
      final (title, artist) = _nameOf(file.name);
      song
        ..title = tags.title ?? decoded.title?.trim().nullIfEmpty ?? title
        ..artist = tags.artist ?? decoded.artist?.trim().nullIfEmpty ?? artist;
      await _keep(song, transcript);
      _sounds = (song.id, decoded.sound);
      change(() => songs.add(song));
      kept = true;
      return song;
    } finally {
      if (!kept) await device.delete(song._original);
    }
  }

  static bool _silent(Pcm sound) {
    for (var i = 0; i < sound.samples.length; i += 97) {
      if (sound.samples[i].abs() > 300) return false;
    }
    return true;
  }

  /// "Artist - Title.mp3" -> title and artist
  static (String, String) _nameOf(String file) {
    final name = file.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '').replaceAll('_', ' ').replaceFirst(RegExp(r'^\d{1,3}[ .-]+'), '').trim();
    final parts = name.split(RegExp(r'\s+[-–]\s+'));
    return parts.length == 2 ? (parts[1].trim(), parts[0].trim()) : (name, '');
  }

  Future<void> _keep(Song song, Transcript transcript) => device.write(song._data, utf8.encode(jsonEncode(transcript.toJson())));

  /// The sound of the last song, so that opening it again right after the import is quick.
  (String, Pcm)? _sounds;

  Future<OpenSong> openSong(Song song) async {
    change(() => song.opened = DateTime.now().millisecondsSinceEpoch);
    switch (song.kind) {
      case SongKind.starter:
        return OpenSong(this, song);
      case SongKind.sheet:
        final bytes = await device.read(song._original);
        if (bytes == null) throw const ImportFailed(Trouble.unreadable);
        return OpenSong(this, song, sheet: readScore(bytes, song.fileName));
      case SongKind.recording:
        final bytes = await device.read(song._data);
        if (bytes == null) throw const ImportFailed(Trouble.unreadable);
        return OpenSong(this, song, transcript: Transcript.fromJson(jsonDecode(utf8.decode(bytes)) as Map<String, Object?>));
    }
  }

  Future<Pcm> soundOf(Song song) async {
    final known = _sounds;
    if (known != null && known.$1 == song.id) return known.$2;
    final sound = (await device.decode(song._original)).sound;
    _sounds = (song.id, sound);
    return sound;
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// A song that is open: its notes as they are played and shown now.
class OpenSong extends ChangeNotifier {
  OpenSong(this.library, this.song, {this.sheet, this.transcript}) {
    _build();
  }

  final Library library;
  final Song song;
  final Score? sheet;
  Transcript? transcript;
  late Score score;

  /// Whether the app has made the accompaniment itself, so that style and capo can be chosen.
  bool get arranged => sheet == null;

  Track get track => score.tracks[song.track.clamp(0, score.tracks.length - 1)];

  void _build() {
    final t = library.texts, starter = library.starterOf(song);
    score =
        sheet ??
        starter?.score(german: t.german, style: song.style, capo: song.capo, grips: song.grips) ??
        transcript!.toScore(title: library.titleOf(song), artist: library.artistOf(song), style: song.style, capo: song.capo, grips: song.grips, chordTrack: t('Begleitung', 'Accompaniment'), noteTrack: t('Einzelne Töne', 'Single notes'));
  }

  /// Changes settings of the song and brings everything up to date.
  void change(VoidCallback action) {
    library.change(action);
    _build();
    library.player.load(score, tuning: transcript?.tuning ?? 0);
    notifyListeners();
  }

  /// Changes what was heard: beats, bars or chords.
  void correct(void Function(Transcript transcript) action) {
    final next = transcript!.copy();
    action(next);
    if (next.beats.length < 4 || next.bars.isEmpty) return;
    transcript = next;
    unawaited(library._keep(song, next));
    change(() {});
  }
}
