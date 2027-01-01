# JamBox 🎸🥁

**A drum computer, and your songs as guitar tablature.** An Android app and website that listens to a recording, writes down the chords and lets you play along at any speed. In **German and English**.

### ➜ [Open in the browser](https://kungfubrot.github.io/JamBox/) or [install the Android app](#install)

<img src="docs/beats.png" alt="The drum computer with twelve drums and sixteen steps" width="200"> <img src="docs/bass.png" alt="The bass: notes, accents and slides on a grid" width="200"> <img src="docs/tab.png" alt="A song as tablature with the current and the next chord" width="200"> <img src="docs/chords.png" alt="Grips for A minor" width="200">

## Install

1. On the phone, download [JamBox-1.2.0.apk](https://github.com/KungFuBrot/JamBox/releases/download/v1.2.0/JamBox-1.2.0.apk) (Android 8 or newer).
2. Open the file. Android asks once whether your browser may install apps: allow it.
3. If Play Protect warns about an unknown developer, choose **More details → Install anyway**. The app is not in the Play Store, so Google does not know it.

## What it does

- **Beats:** seven kits with twelve drums each, almost all of them real recordings, and 36 ready-made beats, 23 of them played by real drummers and the rest for techno, acid, house, trap and more. Random techno: every tap rolls a new beat with a bass line. Sixteen steps or triplets, pads to play and record. Beats can be kept as WAV files.
- **Bass for techno and more:** a synthesiser with four sounds, notes on a grid, accents, slides, a filter that moves by itself, and pumping along with the bass drum.
- **Choir:** real singers for chords, short or held: women, men or both, in a hall as large as you like.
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

What it is meant to be: [docs/SPEC.md](docs/SPEC.md). How it works, how well it recognises, and releases: [docs/technical.md](docs/technical.md)

## Sources

- **Drums:** [Virtuosity Drums](https://github.com/sfzinstruments/virtuosity_drums), [Big Rusty Drums](https://github.com/sfzinstruments/karoryfer.big-rusty-drums) and [VCSL](https://github.com/sgossner/VCSL) (CC0), [808](https://archive.org/details/808_variations) by Chris Beckstrom (CC BY 4.0), samples of [Sonic Pi](https://github.com/sonic-pi-net/sonic-pi/tree/dev/etc/samples) (CC0)
- **Choir:** [epic-choir](https://github.com/thepok/epic-choir) by thepok, derived from [VocalSet](https://doi.org/10.5281/zenodo.1442513) by Wilkins, Seetharaman, Wahl and Pardo (CC BY 4.0), shortened, looped and resampled
- **Played beats:** [Groove MIDI Dataset](https://magenta.tensorflow.org/datasets/groove) by Google (CC BY 4.0), adapted
- **Steel-string guitar:** [Meta Steel Guitar](https://github.com/facebookincubator/Meta-open-sound/tree/main/systems/instruments/meta-steel-guitar) from Meta Open Sound (CC0 1.0), trimmed, tuned and resampled
- **Single notes:** [Basic Pitch](https://github.com/spotify/basic-pitch) by Spotify (Apache 2.0)
- Font: Roboto (Apache 2.0). The bass and other melodic instruments are synthesised. All starter songs are in the public domain.
