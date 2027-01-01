# Technical notes

| Path | What |
| --- | --- |
| `app/lib/analysis/` | listening: beat, bars, chords, single notes |
| `app/lib/audio/` | sounds, mixing, changing the speed, and the way to the loudspeaker |
| `app/lib/files/` | reading Guitar Pro, MusicXML and MIDI; files on phone and browser |
| `app/lib/music/` | chords, grips, the model of a song, beats, starter songs |
| `app/lib/ui/` | the pages; `motion.dart` holds everything that moves, and keeps still if animations are turned off on the phone |
| `app/lib/library.dart` | everything that is kept, and taking in songs |
| `app/android/.../SoundOut.kt`, `AudioFile.kt` | sound output and decoding on Android |
| `app/tool/measure.dart` | measures the recognition against recordings with known solutions |
| `.github/workflows/publish.yml` | tests, builds and publishes the website after every push to `main` |
| `scripts/export_model.py` | turns Basic Pitch's `nmp.onnx` into `app/assets/notes.bin` |
| `scripts/make_kits.py` | mixes the drum kits in `app/assets/kits` from the free recordings |
| `scripts/make_choir.py` | builds `choir.kit` from epic-choir |
| `scripts/make_guitar.py` | builds `steel.kit` from the Meta Steel Guitar recordings |
| `scripts/make_grooves.py` | takes the played beats from the Groove MIDI Dataset |
| `app/tool/render_test.dart` | writes all ready-made beats as WAV files, to listen and measure |
| `scripts/make_fixtures.py` | writes the Guitar Pro files for the tests |
| `scripts/check_release.py` | looks for local folder names in a finished APK |

`analysis`, `files`, `music` and most of `audio` are plain Dart without Flutter, so they can be measured from the command line.

## Listening

1. **Beat** (`beats.dart`): rises in 30 bands, tempo from self-similarity, beats after Ellis (2007). The pulse may lie between the beats, so beats and bars are then found together on a grid of half beats: changes of the harmony, bass and attacks speak for the first beat. The weights were measured with the recordings below.
2. **Chords** (`harmony.dart`): strength of each pitch, whitened, explained by notes with overtones (after "NNLS Chroma", Mauch and Dixon 2010), one profile per beat, then the most likely sequence of 120 chords. The key decides where the third is missing.
3. **Single notes** (`note_model.dart`): Basic Pitch written out in Dart. It calculates the same as the original (difference below 0.00002) and needs no native library. Overtones taken for notes are removed, the rest goes onto sixteenths or triplets, and `fretting.dart` finds strings and frets with little movement of the hand.

### How well it works

Measured on 26 December 2026 with `tool/measure.dart`:

| Recordings | Beats | Bars | Chords (major or minor right) |
| --- | --- | --- | --- |
| 5 songs with band from [BabySlakh](https://zenodo.org/records/4603870) | 98 to 100 % | 79 to 100 % | 79 to 96 % |
| 8 pieces of rhythm guitar from [GuitarSet](https://zenodo.org/records/3371780) | 6 of 8 right | 6 of 8 right | 50 to 93 %, a funk piece with unusual chords 8 % |

One of the band songs has no usable beat in its file, so beats and bars are from the other four. Where beats are wrong, the tempo is right but lies between the beats.

Single notes in 16 GuitarSet pieces: 83 % of the notes written down are right, 78 % of those played are found (pitch right, beginning within 50 ms).

BabySlakh consists of synthesised instruments, and its chords were derived from the MIDI files. So these numbers are a guide, not a promise for real records. The weights were chosen with the same recordings.

The recordings (CC BY 4.0) are not part of this repository. The tool explains the format it needs.

## Playing

Audio is mixed in blocks of 512 frames on the main thread, 0.25 s ahead for beats and 0.35 s for songs. WSOLA stretches imported recordings. The cursor follows what the loudspeaker reports as heard. On Android a thread feeds an `AudioTrack` and pads have tracks of their own for short delays. The browser uses Web Audio.

"Ahead" counts from what the device has fetched, not from what is heard: between the two lie 40 to 150 ms, over Bluetooth more than 200. Until 1.1.0 the app counted from what is heard, so on many phones nothing was left in reserve and the sound crackled. If a phone runs dry all the same, it reports that and the app keeps more ready. `test/phone_test.dart` plays against a phone with such delays.

### Guitar

Chord previews and General MIDI program 25 share 16 notes at three strengths, packed like the drums in mono at 22050 Hz. `guitar.dart` shifts the nearest recording to the wanted pitch, including bends, slides and vibrato. The Karplus–Strong model in `strings.dart` plays muted, dead and harmonic notes, pitches outside MIDI 34–88 and songs started before the recordings are ready. Only these calculated notes go through the `Body` filter, as the recordings already contain the wooden body.

Run `flutter test --platform chrome test/guitar_test.dart` to check tuning, levels and preview in the browser.

### Drums

Until 1.0.0 the drums were calculated. They sounded hollow: between 500 and 4000 Hz they had almost 30 dB less than below. Since 1.1.0 they are recordings.

- A kit file (`samples.dart`) holds for each drum layers from soft to hard and several takes of the same hit. A soft hit is a recording of a soft hit, and two hits in a row are never the same one.
- `make_kits.py` mixes close, overhead and room microphones, equalises and compresses. Skins, clicks and claps of the 909 are still calculated, no recording with a clear licence was found; its cymbals are recordings in six bits, as in the original.
- Techno and Industrial are made of free electronic sounds from Sonic Pi, layered and distorted. The rumble after the bass drum of Techno is part of its recording. Loudness, attack and spectrum were compared with the 808 and 909.
- `make_grooves.py` looks for two bars that are typical of a performance and fit the grid, for a variation and for a fill. For every hit it keeps strength and timing. Changing a step in the app drops what was played there.
- Steps set by hand sound a little uneven in the acoustic kits, always in the same way, and exact in the electronic ones.
- Random techno (`techno.dart`): chance chooses kit, tempo, rhythms and bass within the limits of the style, the sounds are the same recordings. The number in the name decides everything, the same on phone and website. Measured with 360 numbers: peaks from 0.83 to 0.94, loudness within 4 dB.
- At the end a compressor holds everything together (`Glue` in `player.dart`).

### Bass

`bass.dart` is a synthesiser for one voice after the TB-303: band-limited waves, a filter of four steps with resonance (solved without delay, twice the sample rate), a short envelope and slides. `Pattern.bass` holds a note, accent and slide for each step; `Bass` in `beat.dart` the settings of a beat. A step without a note but with a slide makes the note before longer. Tests check that it is in tune and that no folded overtones appear. When a beat accompanies a song, only its drums play, as bass and choir would be in the wrong key.

### Choir

`choir.kit` has the format of the drum kits: six notes, four groups of singers (women "ah", men "ah", women "oo", men "oh"), in stereo at 22050 Hz. `make_choir.py` lets each recording begin where most of the singers are there, evens out its strength and blends its end into an earlier place, so that it can be repeated from `LOOP` on. `choir.dart` shifts the nearest recording by two semitones at most, and adds filter and hall. `Pattern.choir` holds the notes of each step and whether they are held. The lowest note follows the root of the bass, between MIDI 57 and 68.

## Songs

- `Score` counts in quarters, repeats are written out. `Timeline` turns positions into seconds; for recordings every beat is a point of it, so the tablature follows a band that does not keep time.
- Guitar Pro 3 to 5: compared note by note with [PyGuitarPro](https://github.com/Perlence/PyGuitarPro) on 101 files of [alphaTab](https://github.com/CoderLine/alphaTab), 100 are the same. Guitar Pro 6 to 8 and MusicXML: the same songs give the same notes in all formats. Jumps such as "D.S. al Coda" are not followed.
- Original files are kept unchanged in the app's folder. For recordings, what was heard lies next to them as JSON and can be corrected.
- The app contains no lyrics and no protected songs. Users paste lyrics themselves; an MP3 may bring its own (ID3 `USLT`).

## App

- No permission is needed: files come through the system's file dialog or by sharing.
- Browser: `flutter build web --no-web-resources-cdn`, then serve `app/build/web`. The Content Security Policy in `web/index.html` allows nothing from elsewhere.
- Pictures of all pages: `PICTURES=<folder> flutter test test/app_test.dart`
- The version is in `pubspec.yaml`, `settings_page.dart` and the README; a test compares them.

## Making a release

Flutter writes the folder it builds in into the app. So a release is built from a fresh copy in a neutral folder:

1. Raise the version, run the tests, commit.
2. `git clone <this folder> C:/src/JamBox`, there in `app`: `flutter build apk --release`
3. `python scripts/check_release.py <app-release.apk>` must find no folders. It also prints the checksum.
4. Name the file `JamBox-<version>.apk`, upload it as a draft release, push, then publish the draft.

The release key lives outside the repository, in `keys/jambox` in the home folder. Without it, a release build is signed with the debug key.
