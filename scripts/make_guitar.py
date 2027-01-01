"""Build the steel-string guitar from the ogg folder of Meta Steel Guitar (CC0).

    python scripts/make_guitar.py <ogg folder>

Source: https://github.com/facebookincubator/Meta-open-sound/tree/a35af6ccc89efbb119778d41d12db03ecafb3889/systems/instruments/meta-steel-guitar
Uses the same dependencies and file format as make_kits.py.
"""
import struct
import sys
from pathlib import Path

import numpy as np
from scipy import signal

from make_kits import RATE, cut, eq, load, pack

# MIDI notes, in the same order as in guitar.dart. Use the lowest available fret.
NOTES = [40, 42, 45, 48, 50, 53, 56, 59, 62, 64, 67, 70, 73, 77, 79, 82]
STRINGS = [(64, 'HighE'), (59, 'B'), (55, 'G'), (50, 'D'), (45, 'A'), (40, 'LowE')]


def period(x, note):
    """Measure one cycle after the pick noise, close to the expected pitch."""
    expected = RATE / (440 * 2 ** ((note - 69) / 12))
    # High partials on a steel string run sharp, so favour the first six.
    low = signal.butter(2, 6 * RATE / expected, fs=RATE, output='sos')
    y = signal.sosfilt(low, x)[int(0.1 * RATE):int(0.4 * RATE)]
    corr = signal.correlate(y, y, mode='full')[len(y) - 1:]
    start, end = int(0.97 * expected), int(1.03 * expected) + 2
    i = start + np.argmax(corr[start:end])
    a, b, c = corr[i - 1:i + 2]
    return (i + 0.5 * (a - c) / (a - 2 * b + c)) / expected


def pluck(folder, note, layer):
    string = next(name for key, name in STRINGS if key <= note)
    name = 'C Cs D Ds E F Fs G Gs A As B'.split()[note % 12] + str(note // 12 - 1)
    x = load(folder / f'INSGuitarSteel_String{string}_Vel0{layer}_{name}_01.ogg')
    x = eq(x, ('hp', 55))
    seconds = 4.2 if note < 54 else 3.4 if note < 68 else 2.6
    x = cut(x, seconds, fade=0.28, early=0.002).mean(axis=1)
    # Store mono at half the playback rate. Tune while resampling, keeping the natural pitch drift.
    x = signal.resample(x, round(len(x) / (2 * period(x, note))))
    # Match the first 300 ms. The player supplies the dynamics.
    rms = np.sqrt(np.mean(x[:int(0.15 * RATE)] ** 2))
    x *= min(0.11 / rms, 0.95 / np.abs(x).max())
    return np.round(x * 32767).astype(np.int64)


def save(folder):
    head = bytearray(struct.pack('<4sB', b'JBK1', len(NOTES)))
    body = bytearray()
    for note in NOTES:
        head.append(3)
        for layer in (1, 2, 3):
            x = pluck(folder, note, layer)
            data = pack(x)
            head.extend(struct.pack('<BIBI', 1, len(x), 1, len(data)))
            body.extend(data)
    path = Path(__file__).resolve().parents[1] / 'app/assets/kits/steel.kit'
    path.write_bytes(head + body)
    print(f'{path.name}: {path.stat().st_size / 1e6:.2f} MB')


if __name__ == '__main__':
    save(Path(sys.argv[1]))
