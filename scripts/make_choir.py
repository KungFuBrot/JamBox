"""Builds the choir of the app from epic-choir (CC BY 4.0), which is made of the 20 singers of VocalSet: app/assets/kits/choir.kit

    python scripts/make_choir.py <folder with the unpacked samples of the parts S, A, T and B>

Source: https://github.com/thepok/epic-choir/releases/tag/v1.0
Uses the same dependencies and file format as make_kits.py: notes instead of drums, and the four groups of singers as layers.
"""
import struct
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from scipy import signal

from make_kits import RATE, eq, load, loudness, pack

# In the same order as in choir.dart. Each note serves two semitones to both sides.
WOMEN, MEN = [58, 62, 66, 70, 74, 78], [46, 50, 54, 58, 62, 66]
GROUPS = [(WOMEN, 'ah', 'f'), (MEN, 'ah', 'f'), (WOMEN, 'oo', 'mf'), (MEN, 'oh', 'mf')]
# Stored at half the playback rate. From LOOP to its end a recording repeats.
HALF, LOOP = RATE // 2, 15435
FADE, LENGTH = 9000, 35000


def sing(folder, women, note, vowel, strength):
    who = ('A' if note < 60 else 'S') if women else ('B' if note < 56 else 'T')
    name = 'C Cs D Ds E F Fs G Gs A As B'.split()[note % 12] + str(note // 12 - 1)
    # One of them exists only loud. That is no matter, as all become equally loud.
    x = load(str(next(p for p in (folder / who / f'{who}_{vowel}_{s}_{name}.wav' for s in (strength, 'f')) if p.exists())))
    x = eq(x, ('hp', 90 if note > 52 else 70), ('high', 6000, -2))
    # The singers begin one after the other. For a chord on the beat it starts when most of them are there.
    level = np.sqrt(np.convolve((x ** 2).sum(1), np.ones(3528) / 3528, 'valid'))
    steady = np.median(level[int(0.8 * RATE):int(3 * RATE)])
    start = int(np.argmax(level > 0.7 * steady))
    x = x[start: start + int(6 * RATE)]
    # Slow changes of the strength would be heard as pumping when it repeats.
    slow = np.sqrt(signal.sosfiltfilt(signal.butter(1, 1.2, fs=RATE, output='sos'), (x ** 2).sum(1)).clip(1e-9))
    t = np.arange(len(x)) / RATE
    x = x * (1 + np.clip((t - 0.2) / 0.3, 0, 1) * (steady / np.maximum(slow, 0.3 * steady) - 1))[:, None]
    x = signal.resample_poly(x, 1, 2, axis=0)
    # Repeat where the sound fits best to what came before the loop, and blend over so that nothing jumps.
    before = x[LOOP - FADE: LOOP]

    def fit(length):
        after = x[LOOP + length - FADE: LOOP + length]
        return (before * after).sum() / np.sqrt((before ** 2).sum() * (after ** 2).sum())

    length = max(range(LENGTH - 3000, LENGTH + 3000), key=fit)
    alike = max(0.0, fit(length))
    f = np.linspace(0, 1, FADE)[:, None]
    # Equally loud on the way, however much alike both are.
    a, b = 1 - f, f
    k = 1 / np.sqrt(a * a + b * b + 2 * alike * a * b)
    x = x[: LOOP + length].copy()
    x[-FADE:] = (x[-FADE:] * a + before * b) * k
    x[:220] *= np.linspace(0, 1, 220)[:, None]
    # All equally loud, measured at the full rate.
    x *= 10 ** ((-17 - loudness(np.repeat(x, 2, axis=0)[RATE // 2:])) / 20)
    top = np.abs(x).max()
    return np.round(x * min(1, 0.95 / top) * 32767).astype(np.int64), alike, top


def build(job):
    folder, women, note, vowel, strength = job
    x, alike, top = sing(folder, women, note, vowel, strength)
    side = x[:, 0] - x[:, 1]
    return len(x), [pack(x[:, 1] + (side >> 1)), pack(side)], f'{note} {vowel}: loop fits {alike:.2f}, top {top:.2f}'


def save(folder):
    head, body = [struct.pack('<4sB', b'JBK1', len(WOMEN))], []
    jobs = [(folder, notes is WOMEN, notes[i], vowel, strength) for i in range(len(WOMEN)) for notes, vowel, strength in GROUPS]
    with ProcessPoolExecutor() as pool:
        made = list(pool.map(build, jobs))
    for n, (frames, parts, text) in enumerate(made):
        if n % len(GROUPS) == 0:
            head.append(struct.pack('<B', len(GROUPS)))
        head.append(struct.pack('<BIB', 1, frames, 2) + struct.pack('<2I', *map(len, parts)))
        body += parts
        print(text)
    path = Path(__file__).resolve().parents[1] / 'app/assets/kits/choir.kit'
    path.write_bytes(b''.join(head) + b''.join(body))
    print(f'{path.name}: {path.stat().st_size / 1e6:.2f} MB')


if __name__ == '__main__':
    save(Path(sys.argv[1]))
