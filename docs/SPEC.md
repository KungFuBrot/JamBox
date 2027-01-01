# JamBox: specification

What it is supposed to be. How it is built is in [technical.md](technical.md). Planned changes are GitHub issues, not part of this file.

## Purpose

For guitarists who want to play along with their own songs, and for making beats. Website and Android app, German and English.

## Areas

| Area | Content |
| --- | --- |
| Beats | Seven kits with twelve drums (Studio, Rock, 808, 909, Lo-Fi, Techno, Industrial), 36 ready-made beats, 23 of them played by real drummers, and techno beats with a bass line rolled by chance. Sixteen steps or triplets, pads, export as WAV |
| Bass | Synthesiser with four sounds, accents, slides, a moving filter, pumping along with the bass drum. WAV export follows the same filter motion as playback |
| Choir | Recorded singers in four groupings, several notes per step, short or held, with filter, reverb and pumping. Shares its root note with the bass |
| Songs from recordings | Beat, bars and chords are recognised and become an accompaniment for the guitar. With a single guitar also the single notes |
| Songs from files | Guitar Pro 3 to 8, MusicXML, MIDI, with all tracks |
| Practising | 25 to 150 % speed at the same pitch, repeat, metronome, count-in, own beat, capo, own lyrics |
| Chords | Look up every grip, listen to it, use it, or tap a grip and get its name |

## Rules

- Everything stays on the device. No account, no tracking, no ads. No permission is needed.
- Only the user's own files, nothing from streaming services or tablature websites.
- What was recognised can be corrected. The original file is never changed.
- Starter songs are in the public domain. Lyrics are pasted by the user.

## Decisions that stand

- For recordings of a band: chords and a playable accompaniment, not every single note.
- No microphone input and no pasted tablature (offered, not chosen).
- Drums are recordings and played beats. Calculated drums were rejected.
- Chord previews and steel-string guitar tracks use the same recorded guitar with three picking strengths. The string model, with a wooden body of its own, covers special articulations and plays while the recordings load.
- In generated accompaniment, strummed strings ring until played again and picked notes can last two beats. Both stop at a chord change or bar line.
- Starting playback or seeking clears old reverb. Reverb carries across loop boundaries.
- Real recordings are no blanket rule for sounds: decide case by case, generating better ones is welcome.
- Lively look with lights and moving grips. It keeps still when animations are turned off on the phone.
