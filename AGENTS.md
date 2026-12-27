# Working on JamBox

Flutter app in `app/`, the website is the same app built for the browser. `analysis`, `files`, `music` and most of `audio` are plain Dart, so they can be measured from the command line.

## Read first, only what you need

- [docs/SPEC.md](docs/SPEC.md): what it is for, and decisions that stand
- [docs/technical.md](docs/technical.md): files, recognition and its measured quality, playing, drums, bass, songs, releases

## Commands

| Command | Purpose |
| --- | --- |
| `cd app && flutter test` | All tests |
| `cd app && flutter build web --no-web-resources-cdn` | Website, then serve `app/build/web` |
| `cd app && WAV=<folder> flutter test tool/render_test.dart` | All ready-made beats as WAV files (`ONLY=Rock,House` picks some) |
| `cd app && dart run tool/measure.dart <folder>` | Recognition against recordings with known solutions |

## Rules

- Nobody can judge a sound by numbers alone. Measure it against a good example, then let the owner listen before it goes live.
- Measure sound changes in the web build too: bit shifts of negative numbers differ from the phone.
- Test playing against a simulated phone with a realistic delay (`app/test/phone_test.dart`).
- Changes to the recognition are measured before and after with `tool/measure.dart`.
- Recordings only with CC0 or CC BY, with credit in the README. No stated licence means do not use.
- No protected songs, tablatures or lyrics in the app or the repository.
- The Android app has no internet access, and it stays that way.
- The version stands in `pubspec.yaml`, `settings_page.dart` and the README, a test compares them.
- App texts exist in German and English.
- A push to `main` tests and publishes the website, the app needs a release by hand. Push and release only after the owner has said yes.
- Signing keys stay outside the repository. Never print or commit them. Without the same key no installed app can be updated.
- No private data in tracked files or packages: no folder paths of a computer, names, addresses or mail. Commit with a GitHub noreply address. Flutter and other build tools write the build folder into the app, so releases are built in a neutral folder and checked with `scripts/check_release.py`.
- Docs are English and short. When behaviour changes, update `docs/SPEC.md` in the same change.
