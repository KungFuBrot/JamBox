import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jambox/ui/settings_page.dart';

/// What makes the app keep to itself, and what has to be changed together.
void main() {
  test('the page talks to nobody', () {
    final page = File('web/index.html').readAsStringSync(), policy = RegExp(r'Content-Security-Policy" content="([^"]+)"').firstMatch(page)![1]!;
    expect(policy, startsWith("default-src 'none'"));
    expect(policy, isNot(contains('http')));
    expect(File('web/flutter_bootstrap.js').readAsStringSync(), contains("fontFallbackBaseUrl: 'no-other-fonts/'"));
  });

  test('the website is built without anything from Google', () {
    expect(File('../.github/workflows/publish.yml').readAsStringSync(), contains('--no-web-resources-cdn'));
  });

  test('the Android app asks for no permission', () {
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), isNot(contains('uses-permission')));
  });

  test('no signs in the texts that the font lacks: arrows, symbols, emojis', () {
    final sign = RegExp(r'[\u2190-\u21ff\u2300-\u2bff\u{1f000}-\u{1faff}]', unicode: true);
    for (final file in Directory('lib/ui').listSync().whereType<File>()) {
      for (final line in file.readAsLinesSync()) {
        if (!line.trimLeft().startsWith('//') && sign.hasMatch(line)) fail('${file.path}: $line');
      }
    }
  });

  test('the version is the same everywhere', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: $appVersion+'));
    expect(File('../README.md').readAsStringSync(), contains('releases/download/v$appVersion/JamBox-$appVersion.apk'));
  });
}
