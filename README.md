# JamBox 🎸🥁

**A drum computer, and your songs as guitar tablature.** An Android app and website that listens to a recording, writes down the chords and lets you play along at any speed. In **German and English**.

### ➜ [Open in the browser](https://kungfubrot.github.io/JamBox/) or [install the Android app](#install)

<img src="docs/beats.png" alt="The drum computer with twelve drums and sixteen steps" width="200"> <img src="docs/tab.png" alt="A song as tablature with the current and the next chord" width="200"> <img src="docs/chords.png" alt="Grips for A minor" width="200">

## Install

1. On the phone, download [JamBox-1.0.0.apk](https://github.com/KungFuBrot/JamBox/releases/download/v1.0.0/JamBox-1.0.0.apk) (Android 8 or newer).
2. Open the file. Android asks once whether your browser may install apps: allow it.
3. If Play Protect warns about an unknown developer, choose **More details → Install anyway**. The app is not in the Play Store, so Google does not know it.

## What it does

- **Beats:** sixteen steps or triplets, twelve drums, four drum kits, pads to play and record, twelve grooves to start from. Beats can be kept as WAV files.
- **Songs from recordings:** MP3, M4A, WAV and more. JamBox finds beat, bars and chords and makes an accompaniment for the guitar. If only one guitar plays, it also writes down the single notes.
- **Songs from files:** Guitar Pro 3 to 8, MusicXML and MIDI, with all their tracks.
- **Practising:** 25 to 150 % speed at the same pitch, repeat a part, metronome, count-in, a beat of your own, capo. Your own lyrics scroll along.
- **Chords:** every grip to look up, listen to and use in a song. Or tap a grip and get its name.

## Good to know

- **Everything stays on your device.** No account, no tracking, no ads, and the Android app cannot even use the internet. The website keeps your songs in the browser.
- **The recognition is not perfect.** Chords of band recordings are mostly right, single notes are a good start. Both can be corrected.
- It loads your own files only, nothing from Spotify, YouTube or tablature websites.

## Run it yourself

```sh
cd app && flutter test && flutter build apk
```

How it works, how well it recognises, and releases: [docs/technical.md](docs/technical.md)

## Sources

Single notes: [Basic Pitch](https://github.com/spotify/basic-pitch) by Spotify (Apache 2.0). Font: Roboto (Apache 2.0). All sounds are calculated, all starter songs are in the public domain.
