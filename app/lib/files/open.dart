/// Recognises song files by their content, not by their name.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../music/score.dart';
import 'gp_binary.dart';
import 'gpif.dart';
import 'midi.dart';
import 'musicxml.dart';
import 'sheet.dart';

/// Endings of files with notes, for the file dialog.
const sheetEndings = ['gp', 'gp3', 'gp4', 'gp5', 'gpx', 'mxl', 'musicxml', 'xml', 'mid', 'midi'];
const audioEndings = ['mp3', 'm4a', 'aac', 'wav', 'ogg', 'oga', 'opus', 'flac', 'mp4', 'webm'];

/// Whether a file holds notes rather than sound.
bool looksLikeSheet(Uint8List bytes) {
  if (bytes.length < 16) return false;
  bool begins(String text, [int at = 0]) => String.fromCharCodes(bytes, at, at + text.length) == text;
  return begins('PK') || begins('BCF') || begins('MThd') || begins('FICHIER GUITAR PRO', 1) || begins('CLIPBOARD', 1) || _asXml(bytes) != null;
}

/// Reads a file with notes. Throws [BadFile] if that is impossible.
Score readScore(Uint8List bytes, String fileName) {
  final title = fileName.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,8}$'), '').replaceAll('_', ' ').trim();
  try {
    return assemble(_read(bytes), fallbackTitle: title);
  } on BadFile {
    rethrow;
  } on Object catch (e) {
    // Damaged files can break a reader anywhere.
    throw BadFile('$e');
  }
}

Sheet _read(Uint8List bytes) {
  if (bytes.length < 16) throw const BadFile('too short');
  final head = String.fromCharCodes(bytes, 0, 4);
  if (head.startsWith('PK')) return _zip(bytes);
  if (head == 'BCFZ' || head == 'BCFS') return readGpif(unpackGpx(bytes));
  if (head == 'MThd') return readMidi(bytes);
  final xml = _asXml(bytes);
  if (xml != null) return readMusicXml(xml);
  return readGuitarPro(bytes);
}

Sheet _zip(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  String? content(String name) {
    final file = archive.findFile(name);
    if (file == null) return null;
    if (file.size > 100 << 20) throw const BadFile('too large');
    return _decode(file.readBytes()!);
  }

  final song = content('Content/score.gpif');
  if (song != null) return readGpif(song);
  final container = content('META-INF/container.xml');
  final path = RegExp('full-path="([^"]+)"').firstMatch(container ?? '')?[1] ?? archive.files.map((f) => f.name).where((n) => RegExp(r'\.(musicxml|xml)$').hasMatch(n) && !n.startsWith('META-INF')).firstOrNull;
  final text = path == null ? null : content(path);
  if (text == null) throw const BadFile('no song in it');
  return readMusicXml(text);
}

String _decode(Uint8List bytes) {
  if (bytes.length > 2 && (bytes[0] == 0xff && bytes[1] == 0xfe || bytes[0] == 0xfe && bytes[1] == 0xff)) {
    final little = bytes[0] == 0xff;
    return String.fromCharCodes([for (var i = 2; i + 1 < bytes.length; i += 2) little ? bytes[i] | bytes[i + 1] << 8 : bytes[i] << 8 | bytes[i + 1]]);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

String? _asXml(Uint8List bytes) {
  final start = _decode(Uint8List.sublistView(bytes, 0, bytes.length < 2000 ? bytes.length & ~1 : 2000));
  if (!start.replaceFirst('\ufeff', '').trimLeft().startsWith('<')) return null;
  return _decode(bytes).replaceFirst('\ufeff', '');
}
