"""Takes the ready-made beats of the app from performances of real drummers: app/lib/music/grooves.dart

    python scripts/make_grooves.py <folder "groove" of the dataset> [show]

Needs numpy and mido. The performances are the Groove MIDI Dataset by Google (CC BY 4.0),
magenta.tensorflow.org/datasets/groove. From each the script takes two bars that are typical and
fit the grid, a variation, and a passage with a fill. How hard and when each hit came is kept.
"""
import csv
import glob
import os
import sys

import mido
import numpy as np

# Name, performance, steps per beat, kit, and the tempo if it is not the one that was played.
CHOICE = [
    ('Rock', 'drummer9/session1/14', 4, 'rock', None),
    ('Hard Rock', 'drummer1/session3/13', 4, 'rock', None),
    ('Indie', 'drummer8/session2/39', 4, 'rock', None),
    ('Punk', 'drummer1/session2/32', 4, 'rock', None),
    ('Slow Rock', 'drummer1/eval_session/8', 4, 'rock', None),
    ('Pop', 'drummer7/session2/103', 4, 'studio', 116),
    ('Ballad', 'drummer7/session3/11', 4, 'studio', None),
    ('Funk', 'drummer8/session2/11', 4, 'studio', 92),
    ('Soul', 'drummer7/eval_session/3', 4, 'studio', None),
    ('Motown', 'drummer7/session2/54', 4, 'studio', None),
    ('Disco', 'drummer8/session2/27', 4, 'studio', 120),
    ('Hip-Hop', 'drummer1/eval_session/6', 4, 'lofi', None),
    ('Breakbeat', 'drummer1/session1/81', 4, 'lofi', None),
    ('New Orleans', 'drummer8/session1/10', 4, 'studio', None),
    ('Shuffle', 'drummer8/session1/21', 3, 'studio', None),
    ('Halftime Shuffle', 'drummer1/session1/239', 3, 'studio', None),
    ('Jazz', 'drummer1/session1/47', 3, 'studio', None),
    ('Country', 'drummer1/session2/10', 4, 'studio', None),
    ('Reggae', 'drummer1/session1/184', 4, 'studio', None),
    ('Reggaeton', 'drummer1/session1/79', 4, 'tr808', None),
    ('Bossa Nova', 'drummer5/session1/2', 4, 'studio', None),
    ('Samba', 'drummer1/session1/28', 4, 'studio', None),
    ('Afrobeat', 'drummer8/session2/3', 4, 'studio', None),
]
# Beats that are played softly are raised, or they would be much quieter than the others.
VOLUME = {'Jazz': 1.5, 'Reggae': 1.45, 'Bossa Nova': 1.4, 'Ballad': 1.35, 'Slow Rock': 1.25, 'Indie': 1.25, 'Disco': 1.15}
DRUMS = ['kick', 'snare', 'clap', 'rim', 'hat', 'openHat', 'lowTom', 'highTom', 'ride', 'crash', 'cowbell', 'shaker']
# The pads of the electronic kit the drummers played.
PADS = {36: 'kick', 38: 'snare', 40: 'snare', 37: 'rim', 42: 'hat', 22: 'hat', 44: 'hat', 46: 'openHat', 26: 'openHat', 43: 'lowTom', 58: 'lowTom', 45: 'lowTom', 47: 'highTom',
        48: 'highTom', 50: 'highTom', 49: 'crash', 55: 'crash', 57: 'crash', 52: 'crash', 51: 'ride', 59: 'ride', 53: 'ride'}
# How hard the strong hits of each drum are to be, whatever its pad was set to.
STRONG = dict(kick=.88, snare=.95, rim=.85, hat=.78, openHat=.8, lowTom=.95, highTom=.95, ride=.8, crash=.85)
BARS = 2


def read(path):
    file, notes = mido.MidiFile(path), []
    for track in file.tracks:
        tick = 0
        for e in track:
            tick += e.time
            if e.type == 'note_on' and e.velocity > 0 and e.note in PADS:
                notes.append((tick / file.ticks_per_beat, PADS[e.note], e.velocity))
    return sorted(notes)


def passage(notes, bar, per):
    """Two bars on the grid: {(drum, step): (strength, how much later in beats)}, how far off on average, and how many hits found no place."""
    grid, off, lost = {}, [], 0
    for at, drum, strength in notes:
        x = (at - bar * 4) * per
        if not -0.5 <= x < BARS * 4 * per - 0.5:
            continue
        step = round(x)
        if (drum, step) in grid:
            lost += min(strength, grid[drum, step][0]) > 30
            if strength <= grid[drum, step][0]:
                continue
        grid[drum, step] = (strength, (x - step) / per)
        off.append(abs(x - step) / per)
    return grid, float(np.mean(off)) if off else 1.0, lost


def picture(grid, per, half=None):
    m = np.zeros((len(DRUMS), BARS * 4 * per))
    for (drum, step), (strength, _) in grid.items():
        m[DRUMS.index(drum), step] = np.sqrt(strength / 127)
    n = m.shape[1] // 2
    return (m if half is None else m[:, half * n:(half + 1) * n]).ravel()


def like(a, b):
    return float(a @ b / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-9))


def choose(notes, per):
    count = max(1, min(int(notes[-1][0] // 4), 100))
    all_ = [passage(notes, b, per) for b in range(count)]
    pictures = [picture(g, per) for g, _, _ in all_]
    usual = np.mean(pictures, 0)

    def beats(i):
        drums = [d for d, _ in all_[i][0]]
        return drums.count('kick') >= 2 and drums.count('snare') + drums.count('rim') >= 2

    good = sorted((i for i in range(count) if beats(i) and all_[i][2] == 0), key=lambda i: 6 * all_[i][1] - like(pictures[i], usual))
    main = good[0]
    other = [i for i in good if 0.75 < like(pictures[i], pictures[main]) < 0.96]
    other = other[0] if other else good[min(1, len(good) - 1)]
    a = [picture(all_[main][0], per, h) for h in (0, 1)]

    def skins(i):
        return sum(1 for (d, s) in all_[i][0] if s >= BARS * 2 * per and d in ('snare', 'lowTom', 'highTom'))

    def fill(i):
        first, second = (like(picture(all_[i][0], per, h), a[h]) for h in (0, 1))
        return (first if first > 0.8 else first - 1) - 1.2 * second + 0.07 * min(skins(i) - skins(main), 7) - 4 * all_[i][1] - 0.3 * all_[i][2]

    last = max(range(count), key=fill)
    # The crash comes only with the first round, see playedBeat in beat.dart.
    a = dict(all_[main][0])
    if a.pop(('crash', 0), None) and not any((d, 0) in a for d in ('hat', 'openHat', 'ride')):
        beat = next((k for k in ((d, s) for s in (4 * per, per, 2 * per) for d in ('hat', 'ride', 'openHat')) if k in a), None)
        if beat:
            a[beat[0], 0] = a[beat]
    return [(a, *all_[main][1:]), all_[other], all_[last]], skins(last) - skins(main)


def fills(root, per):
    """The single bars the drummers played as a fill, by style."""
    found = {}
    for r in csv.DictReader(open(f'{root}/info.csv')):
        if r['beat_type'] != 'fill' or r['time_signature'] != '4-4':
            continue
        notes = read(f"{root}/{r['midi_filename']}")
        if not notes:
            continue
        grid, off, lost = passage(notes, 0, per)
        grid = {k: v for k, v in grid.items() if k[1] < 4 * per}
        skins = sum(1 for d, _ in grid if d in ('snare', 'lowTom', 'highTom'))
        toms = sum(1 for d, _ in grid if d in ('lowTom', 'highTom'))
        late = sum(1 for d, s in grid if s >= 3 * per)
        if 5 <= skins <= 14 and toms >= 2 and late >= 2 and lost == 0 and not any(d == 'crash' for d, _ in grid):
            found.setdefault(r['style'].split('/')[0], []).append((off, r['id'], grid, notes))
    return {style: sorted(f, key=lambda x: x[0]) for style, f in found.items()}


def main():
    root, show = sys.argv[1], len(sys.argv) > 2
    out = ['/// Beats played by real drummers. Written by scripts/make_grooves.py.', '///', '/// From the Groove MIDI Dataset by Google LLC, CC BY 4.0, magenta.tensorflow.org/datasets/groove. Changed: two bars at a',
           '/// time were taken out and put on a grid, strengths and some tempos were adapted.', 'library;', '',
           "import '../audio/drums.dart';", "import 'beat.dart';", '', 'final played = [']
    spare, used = {4: fills(root, 4)}, set()
    for name, id_, per, kit, tempo in CHOICE:
        folder, number = id_.rsplit('/', 1)
        path = glob.glob(f'{root}/{folder}/{number}_*.mid')[0]
        bpm = tempo or int(os.path.basename(path).split('_')[2])
        notes = read(path)

        def scaled(grid, of):
            scale = {}
            for d in STRONG:
                v = [s for _, x, s in of if x == d]
                if v:
                    scale[d] = min(STRONG[d] / (np.percentile(v, 90) / 127), 5)
            return {(d, s): (int(np.clip(round(v / 127 * scale[d] * 100), 6, 100)), late) for (d, s), (v, late) in grid.items()}

        parts, more = choose(notes, per)
        parts = [scaled(g, notes) for g, _, _ in parts]
        if more < 3 and per in spare:
            style = os.path.basename(path).split('_')[1].split('-')[0]
            choice = [f for f in spare[per].get(style, []) + spare[per]['rock'] if f[1] not in used]
            _, id2, grid, own = choice[0]
            used.add(id2)
            bar = 4 * per
            # Until the fill begins, the beat goes on.
            begin = bar + min(s for _, s in grid)
            parts[2] = {k: v for k, v in parts[0].items() if k[1] < begin} | {(d, s + bar): v for (d, s), v in scaled(grid, own).items()}
            if show:
                print('   fill from', id2)
        out.append(f"  playedBeat('{name}', {bpm}, Kit.{kit}, {per}, {VOLUME.get(name, 1)}, [")
        if show:
            print('##', name, bpm)
        for label, grid in zip('ABC', parts):
            lines = []
            for d in DRUMS:
                hits = sorted((s, v, late) for (x, s), (v, late) in grid.items() if x == d)
                if hits:
                    text = ' '.join(f'{s}:{v}:{round(late * 1000)}' for s, v, late in hits)
                    lines.append(f"Drum.{d}: '{text}'")
                    if show:
                        row = {s: v / 100 for s, v, _ in hits}
                        print(label if len(lines) == 1 else ' ', f'{d:8}', '|'.join(''.join('.' if i not in row else 'o' if row[i] < .5 else 'x' if row[i] < .88 else '*' for i in range(b, b + per)) for b in range(0, BARS * 4 * per, per)))
            out.append('    {' + ', '.join(lines) + '},')
        out.append('  ]),')
    out += ['];', '']
    with open(os.path.join(os.path.dirname(__file__), '../app/lib/music/grooves.dart'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(out))


main()
