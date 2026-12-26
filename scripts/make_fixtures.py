"""Writes small Guitar Pro files for the tests: the same made-up riff in versions 3, 4 and 5.

    pip install PyGuitarPro
    python scripts/make_fixtures.py app/test/fixtures
"""

import sys
from pathlib import Path

import guitarpro as gp


def song():
    s = gp.Song()
    s.title, s.artist, s.tempo = "Riff", "JamBox", 96
    track = s.tracks[0]
    track.name = "Gitarre"
    track.channel.instrument = 29
    s.measureHeaders[0].isRepeatOpen = True
    for number in range(2, 4):
        header = gp.MeasureHeader(number=number, start=960 + (number - 1) * 3840)
        s.measureHeaders.append(header)
        track.measures.append(gp.Measure(track, header))
    s.measureHeaders[1].repeatClose = 1
    # Fret and string of eight eighths per bar; None is a rest.
    riff = [(0, 6), (3, 6), (5, 6), None, (0, 6), (3, 6), (6, 6), (5, 6)]
    for measure in track.measures:
        voice = measure.voices[0]
        voice.beats.clear()
        for i, note in enumerate(riff):
            beat = gp.Beat(voice, duration=gp.Duration(value=8), status=gp.BeatStatus.normal if note else gp.BeatStatus.rest)
            if note:
                n = gp.Note(beat, value=note[0], string=note[1], type=gp.NoteType.normal)
                n.effect.palmMute = i == 0
                n.effect.hammer = i == 1
                beat.notes.append(n)
            voice.beats.append(beat)
    return s


if __name__ == "__main__":
    for version, ending in (((3, 0, 0), "gp3"), ((4, 0, 6), "gp4"), ((5, 1, 0), "gp5")):
        gp.write(song(), str(Path(sys.argv[1]) / f"riff.{ending}"), version=version)
