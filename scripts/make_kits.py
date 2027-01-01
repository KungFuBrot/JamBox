"""Mixes the drum kits of the app from free recordings: app/assets/kits/*.kit

    python scripts/make_kits.py <folder with the recordings> [kit ...]

Needs numpy, scipy and soundfile. The folder holds (sources and licences: app/assets/licenses/drums.txt):
    vd/    github.com/sfzinstruments/virtuosity_drums
    brd/   github.com/sfzinstruments/karoryfer.big-rusty-drums
    vcsl/  the claps of github.com/sgossner/VCSL as clap1.wav to clap6.wav
    808/   the folder "tube" of archive.org/details/808_variations
    sonic/ the folder etc/samples of github.com/sonic-pi-net/sonic-pi
The kits techno and industrial need only vcsl and sonic.
Format of the result: app/lib/audio/samples.dart
"""
import glob
import os
import struct
import sys
from functools import lru_cache
from math import gcd

import numpy as np
import soundfile as sf
from scipy import signal

RATE = 44100
DRUMS = ['kick', 'snare', 'clap', 'rim', 'hat', 'openHat', 'lowTom', 'highTom', 'ride', 'crash', 'cowbell', 'shaker']
# How loud a full hit of each drum is, in dB against the bass drum.
LEVELS = dict(kick=-1, snare=0, clap=-2.5, rim=-2, hat=-8, openHat=-7, lowTom=-1.5, highTom=-2, ride=-8.5, crash=-4, cowbell=-8, shaker=-12)


# --- tools ---

@lru_cache(maxsize=4000)
def load(path):
    x, rate = sf.read(path, always_2d=True, dtype='float64')
    x = np.repeat(x, 2, axis=1) if x.shape[1] == 1 else x[:, :2]
    if rate != RATE:
        g = gcd(rate, RATE)
        x = signal.resample_poly(x, RATE // g, rate // g, axis=0)
    return x


def biquad(b, a, x):
    return signal.lfilter(np.array(b) / a[0], np.array(a) / a[0], x, axis=0)


def eq(x, *bands):
    """Bands: ('peak', Hz, dB, Q), ('low'/'high' shelf, Hz, dB), ('hp'/'lp', Hz)."""
    for kind, f, *rest in bands:
        w = 2 * np.pi * f / RATE
        c, s = np.cos(w), np.sin(w)
        if kind in ('hp', 'lp'):
            x = signal.sosfilt(signal.butter(2, f, 'high' if kind == 'hp' else 'low', fs=RATE, output='sos'), x, axis=0)
        elif kind == 'peak':
            g, al = 10 ** (rest[0] / 40), s / (2 * rest[1])
            x = biquad([1 + al * g, -2 * c, 1 - al * g], [1 + al / g, -2 * c, 1 - al / g], x)
        else:
            g = 10 ** (rest[0] / 40)
            al, r, sign = s / np.sqrt(2), 2 * np.sqrt(g) * s / np.sqrt(2), 1 if kind == 'low' else -1
            x = biquad([g * ((g + 1) - sign * (g - 1) * c + r), sign * 2 * g * ((g - 1) - sign * (g + 1) * c), g * ((g + 1) - sign * (g - 1) * c - r)],
                       [(g + 1) + sign * (g - 1) * c + r, -sign * 2 * ((g - 1) + sign * (g + 1) * c), (g + 1) + sign * (g - 1) * c - r], x)
    return x


def loudness(x, window=0.1):
    """Loudest moment in dB, weighted as the ear does (ITU-R BS.1770)."""
    k = signal.lfilter([1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, 0.73248077421585], x, axis=0)
    k = signal.lfilter([1, -2, 1], [1, -1.99004745483398, 0.99007225036621], k, axis=0)
    n = int(window * RATE)
    p = np.concatenate([(k ** 2).sum(1), np.zeros(n)])
    return 10 * np.log10(np.convolve(p, np.ones(n) / n)[: len(p)].max() + 1e-12)


def squeeze(x, amount, attack=0.004, release=0.09, depth=9):
    """Mixes a strongly compressed copy underneath: more body, the attack stays."""
    env = np.abs(x).max(1)
    up, down, level, gain = np.exp(-1 / (attack * RATE)), np.exp(-1 / (release * RATE)), 0.0, np.empty(len(env))
    top = env.max() + 1e-9
    for i, v in enumerate(env):
        k = up if v > level else down
        level = k * level + (1 - k) * v
        gain[i] = level
    gain = np.minimum(1, (10 ** (-depth * 2 / 20) * top / np.maximum(gain, 1e-9))) ** 0.75
    return x + amount * x * gain[:, None] * 10 ** (depth / 20)


def warm(x, drive):
    """Soft saturation, adds overtones that small loudspeakers can play."""
    top = np.abs(x).max() + 1e-9
    return np.tanh(x / top * drive) / np.tanh(drive) * top


def cut(x, seconds, fade=0.35, early=0.0008, begin=0.06):
    """From just before the hit, which is where the sound reaches [begin] of its height, and faded out at the end."""
    env = np.abs(x).max(1)
    start = max(0, int(np.argmax(env > env.max() * begin)) - int(early * RATE))
    x = x[start: start + int(seconds * RATE)].copy()
    n = int(len(x) * fade)
    x[-n:] *= (np.cos(np.linspace(0, np.pi, n)) * 0.5 + 0.5)[:, None] ** 1.5
    k = int(early * RATE)
    x[:k] *= np.linspace(0, 1, k)[:, None]
    return x


def tune(x, factor):
    """Tightens or loosens the skin: 0.8 is a fifth lower in frequency."""
    return signal.resample_poly(x, 100, round(100 * factor), axis=0)


def tame(x, knee=0.42, top=0.84):
    """Rounds off sharp tips, or they alone would decide how loud the whole can be. Four times finer, so that no new tones appear."""
    y = signal.resample_poly(x, 4, 1, axis=0)
    a = np.abs(y)
    y = np.sign(y) * np.where(a > knee, knee + (top - knee) * np.tanh((a - knee) / (top - knee)), a)
    return signal.resample_poly(y, 1, 4, axis=0)


def width(x, amount):
    mid, side = x.mean(1, keepdims=True), (x[:, :1] - x[:, 1:]) / 2
    return np.concatenate([mid + amount * side, mid - amount * side], 1)


def pan(x, place):
    """-1 is left, 1 is right."""
    a = (place + 1) * np.pi / 4
    return x * np.array([np.cos(a), np.sin(a)]) * np.sqrt(2)


def room(x, amount, time=0.32, seed=1, low=300, high=7000):
    """A small room, for recordings that were made without a microphone for it."""
    r = np.random.default_rng(seed)
    n = int(time * 1.6 * RATE)
    t = np.arange(n) / RATE
    ir = r.standard_normal((n, 2)) * np.exp(-6.9 * t / time)[:, None] * np.minimum(1, np.maximum(0, t - 0.006) / 0.012)[:, None]
    for d in (0.007, 0.0113, 0.0171, 0.0239, 0.031):
        ir[int(d * RATE), int(r.integers(2))] += 9 * np.exp(-d / 0.05)
    ir = eq(ir, ('hp', low), ('lp', high))
    ir /= np.sqrt((ir ** 2).sum(0).mean())
    wet = signal.fftconvolve(np.concatenate([x, np.zeros((n, 2))]), ir, axes=0)[: len(x) + n]
    return np.concatenate([x, np.zeros((n, 2))]) + amount * wet


def together(*parts):
    """Several microphones of one hit: (sound, how loud)."""
    n = max(len(p) for p, _ in parts)
    out = np.zeros((n, 2))
    for p, g in parts:
        out[: len(p)] += g * p
    return out


# --- the kits: for each drum a list of layers from soft to loud, each a list of takes ---

class Kit:
    def __init__(self, root):
        self.root = root

    def studio(self):
        """A modern jazz kit in a good room, mixed for pop."""
        v = lambda mic, drum, name: load(f'{self.root}/vd/Samples/{mic}/{drum}/{mic}_{drum}_{name}.flac')

        def kick(vl, rr):
            n = f'snoff_vl{vl}_rr{rr}'
            x = together((v('kickmic', 'kick', n), 1.0), (v('oh', 'kick', n), 0.7), (v('room', 'kick', n), 0.4))
            x = eq(tune(x, 0.78), ('hp', 32), ('peak', 64, 2, 1.1), ('peak', 320, -7, 0.9), ('peak', 3600, 9, 0.8), ('high', 8000, 3))
            return cut(width(warm(squeeze(x, 0.35), 1.5), 0.5), 0.6)

        def snare(vl, art='center'):
            n = f'{art}_vl{vl}'
            x = together((v('snaremic', 'snare', n), 0.7), (v('oh', 'snare', n), 0.8), (v('room', 'snare', n), 0.42))
            x = eq(x, ('hp', 90), ('peak', 210, 2.5, 1.2), ('peak', 520, -3.5, 1.2), ('peak', 4500, 7, 0.7), ('high', 9000, 7))
            return cut(warm(squeeze(x, 0.45), 1.4), 0.62)

        def rim(vl):
            n = f'crossstick_vl{vl}'
            return cut(eq(together((v('snaremic', 'snare', n), 1), (v('oh', 'snare', n), 0.8), (v('room', 'snare', n), 0.4)), ('hp', 160), ('peak', 1700, 2, 1), ('high', 7000, 3)), 0.4)

        def hat(vl, rr, art='closed', length=0.3):
            n = f'{art}_vl{vl}_rr{rr}'
            x = together((v('oh', 'hh', n), 1), (v('room', 'hh', n), 0.3))
            return cut(pan(width(eq(x, ('hp', 420), ('peak', 900, -3, 1), ('high', 8000, 4)), 0.8), 0.28), length)

        def tom(drum, vl, place):
            n = f'center_vl{vl}'
            x = together((v('oh', drum, n), 1), (v('snaremic', drum, n), 0.5), (v('room', drum, n), 0.45))
            x = eq(tune(x, 0.85), ('hp', 50), ('peak', 98 if drum == 'ltom' else 155, 3, 1), ('peak', 450, -5, 0.9), ('peak', 4200, 7, 0.8))
            return cut(pan(width(warm(squeeze(x, 0.35), 1.3), 0.7), place), 1.1)

        def cymbal(kind, n, length, place):
            x = together((v('oh', kind, n), 1), (v('room', kind, n), 0.35))
            return cut(pan(width(eq(x, ('hp', 260), ('peak', 700, -3, 1), ('high', 8000, 4)), 0.9), place), length, fade=0.55)

        return dict(
            kick=[[kick(2, 1), kick(2, 2)], [kick(3, 1), kick(3, 2)], [kick(4, 1), kick(4, 2), kick(4, 3)]],
            snare=[[snare(4), snare(8)], [snare(16), snare(20)], [snare(28), snare(30)], [snare(34), snare(35), snare(36)]],
            rim=[[rim(8), rim(11)], [rim(15), rim(16)]],
            hat=[[hat(1, 1), hat(1, 2), hat(1, 3)], [hat(2, 1), hat(2, 2), hat(2, 3)], [hat(3, 1), hat(3, 2), hat(3, 3)]],
            openHat=[[hat(1, 1, 'half', 0.9), hat(1, 2, 'half', 0.9)], [hat(3, 1, 'half', 1.0), hat(3, 2, 'half', 1.0)]],
            lowTom=[[tom('ltom', 8, 0.3)], [tom('ltom', 13, 0.3), tom('ltom', 15, 0.3)]],
            highTom=[[tom('htom', 8, -0.25)], [tom('htom', 13, -0.25), tom('htom', 15, -0.25)]],
            ride=[[cymbal('ride', 'ride_vl1_rr1', 1.8, -0.3), cymbal('ride', 'ride_vl1_rr2', 1.8, -0.3)], [cymbal('ride', 'ride_vl2_rr1', 2.0, -0.3), cymbal('ride', 'ride_vl2_rr2', 2.0, -0.3)]],
            crash=[[cymbal('crash', 'crash_vl2_rr1', 2.4, 0.25)], [cymbal('crash', 'crash_vl3_rr1', 2.8, 0.25)]],
            **self.extras(),
        )

    def clap(self, *numbers):
        """A few people: takes on top of each other, not quite together."""
        x = np.zeros((int(0.8 * RATE), 2))
        for i, n in enumerate(numbers):
            c, at = load(f'{self.root}/vcsl/clap{n}.wav'), int([0, 0.007, 0.013][i] * RATE)
            c = pan(width(c, 0.6), [-0.2, 0.35, -0.5][i])[: len(x) - at]
            x[at: at + len(c)] += c * [1, 0.7, 0.55][i]
        return cut(room(eq(x, ('hp', 350), ('peak', 1300, 3, 1), ('high', 7000, 2)), 0.22, 0.28, 5), 0.45)

    def extras(self):
        """What does not belong to a drum kit: hands, cowbell and shaker."""
        def perc(folder, name):
            p = lambda mic, folder2: load(glob.glob(f'{self.root}/vd/Samples/perc/{folder2}/{folder}/{name}_{mic}.wav')[0])
            return together((p('Close', 'close'), 1), (p('Overhead', 'oh'), 0.4), (p('Far', 'room'), 0.35))

        return dict(
            clap=[[self.clap(1, 3, 5), self.clap(2, 4, 6), self.clap(5, 1, 4)]],
            cowbell=[[cut(pan(eq(perc('cowbell', f'Cowbell1_Normal_v{v}_rr{r}'), ('hp', 300)), 0.2), 0.4) for r in (1, 2)] for v in (2, 3)],
            shaker=[[cut(pan(eq(perc('shaker', f'LShaker_Shake1{d}_rr{r}'), ('hp', 1500), ('high', 9000, 2)), -0.35), 0.2, early=0.012, begin=0.5) for d, r in (('D', 1), ('U', 1), ('D', 2), ('U', 2))]],
        )

    def rock(self):
        """A large old kit, hit hard and squeezed."""
        b = lambda path: load(f'{self.root}/brd/Samples/{path}.flac')

        def kick(vl, rr):
            x = together((b(f'kick_24/kick/kick/k_vl{vl}_rr{rr}'), 1.0), (b(f'kick_24/kick/sn/k_vl{vl}_rr{rr}'), 0.35), (b(f'kick_24/kick/oh/k_vl{vl}_rr{rr}'), 0.7))
            x = eq(tune(x, 0.74), ('hp', 32), ('peak', 63, 2.5, 1), ('peak', 340, -7, 0.8), ('peak', 3200, 11, 0.8), ('high', 7000, 4))
            return cut(width(room(warm(squeeze(x, 0.5), 1.9), 0.10, 0.35, 2), 0.6), 0.6)

        def snare(folder, name, vl, rr):
            top, under, over = (b(f'snare_14/{folder}/{m}/{name}_vl{vl}_rr{rr}') for m in ('top', 'btm', 'oh'))
            n = min(len(top), len(under), 4000)
            # The microphone below hears the skin move the other way round.
            turn = -1 if (top[:n, 0] * under[:n, 0]).sum() < 0 else 1
            x = eq(together((top, 0.9), (under, 0.5 * turn), (over, 0.9)), ('hp', 95), ('peak', 200, 3, 1.2), ('peak', 480, -4, 1), ('peak', 4200, 6, 0.7), ('high', 8000, 7))
            return cut(room(warm(squeeze(x, 0.6), 1.7), 0.17, 0.42, 3), 0.7)

        def hat(folder, name, vl, rr, length):
            x = together((b(f'hihat_14/{folder}/oh/{name}_vl{vl}_rr{rr}'), 1), (b(f'hihat_14/{folder}/cl/{name}_vl{vl}_rr{rr}'), 0.6))
            return cut(pan(width(eq(x, ('hp', 380), ('peak', 800, -3, 1), ('high', 8000, 4)), 0.8), 0.28), length)

        def tom(n, vl, rr, place):
            x = together((b(f'tom_{n}/center/cl/t{n}_vl{vl}_rr{rr}'), 0.9), (b(f'tom_{n}/center/oh/t{n}_vl{vl}_rr{rr}'), 0.9))
            x = eq(x, ('hp', 50), ('peak', 95 if n == 18 else 130, 3, 1), ('peak', 420, -6, 0.8), ('peak', 3800, 9, 0.8))
            return cut(pan(room(width(warm(squeeze(x, 0.5), 1.6), 0.7), 0.12, 0.45, 4), place), 1.1)

        def cymbal(path, name, length, place):
            x = together((b(f'{path}/oh/{name}'), 1), (b(f'{path}/cl/{name}'), 0.4))
            return cut(pan(width(eq(x, ('hp', 260), ('peak', 650, -3, 1), ('high', 7000, 5)), 0.9), place), length, fade=0.55)

        return dict(
            kick=[[kick(5, 1), kick(5, 2)], [kick(8, 1), kick(8, 2)], [kick(13, 1), kick(13, 2), kick(13, 3)]],
            snare=[[snare('center', 'sn_center', 2, 1), snare('center', 'sn_center', 2, 2)], [snare('center', 'sn_center', 6, 1), snare('center', 'sn_center', 6, 2)],
                   [snare('center', 'sn_center', 10, 1), snare('center', 'sn_center', 10, 2)], [snare('rimshot', 'sn_rims', 6, 1), snare('rimshot', 'sn_rims', 6, 2)]],
            rim=[[snare('sidestick', 'sn_ss', 2, 1), snare('sidestick', 'sn_ss', 2, 2)], [snare('sidestick', 'sn_ss', 4, 1), snare('sidestick', 'sn_ss', 4, 2)]],
            hat=[[hat('tc', 'ht_tc', vl, rr, 0.3) for rr in (1, 2, 3)] for vl in (2, 4, 8)],
            openHat=[[hat('ho', 'ht_ho', vl, rr, 1.0) for rr in (1, 2)] for vl in (2, 4)],
            lowTom=[[tom(18, 4, 1, 0.3)], [tom(18, 8, 1, 0.3), tom(18, 8, 2, 0.3)]],
            highTom=[[tom(14, 4, 1, -0.25)], [tom(14, 6, 1, -0.25), tom(14, 6, 2, -0.25)]],
            ride=[[cymbal('ride_22/rd', f'rd_vl{vl}_rr{rr}', 2.0, -0.3) for rr in (1, 2)] for vl in (4, 9)],
            crash=[[cymbal('crash_17/cr', 'cr_vl3_rr1', 2.4, 0.25)], [cymbal('crash_17/cr', 'cr_vl5_rr1', 2.8, 0.25)]],
            **self.extras(),
        )

    def lofi(self):
        """The studio kit through an old microphone and an old sampler."""
        v = lambda mic, drum, name: load(f'{self.root}/vd/Samples/{mic}/{drum}/{mic}_{drum}_{name}.flac')

        def old(x, seconds, drive=2.2, low=60, high=7500):
            x = warm(squeeze(eq(x, ('hp', low), ('lp', high)), 0.5), drive).mean(1)
            x = signal.resample_poly(x, 26040, RATE)[:, None]
            x = np.round(x / np.abs(x).max() * 1100) / 1100
            x = signal.resample_poly(x, RATE, 26040, axis=0)
            return cut(np.repeat(eq(x, ('lp', 10500)), 2, 1), seconds)

        kick = lambda rr, vl=4: old(tune(together((eq(v('kickmic', 'kick', f'snoff_vl{vl}_rr{rr}'), ('peak', 80, 4, 1), ('peak', 300, -4, 1)), 1), (v('lofi', 'kick', f'snoff_vl{vl}_rr{rr}'), 3.2)), 0.78), 0.45, 2.6, 36)
        snare = lambda vl, art='center': old(together((v('lofi', 'snare', f'{art}_vl{vl}'), 1), (v('snaremic', 'snare', f'{art}_vl{vl}'), 0.6)), 0.4, 2.4, 120)
        hat = lambda vl, rr, art='closed', s=0.22: old(v('lofi', 'hh', f'{art}_vl{vl}_rr{rr}') + 0.4 * v('oh', 'hh', f'{art}_vl{vl}_rr{rr}'), s, 1.6, 500, 9500)
        extra = self.extras()
        return dict(
            kick=[[kick(1, 3), kick(2, 3)], [kick(1), kick(2), kick(3)]],
            snare=[[snare(8), snare(12)], [snare(28), snare(30)], [snare(34), snare(36)]],
            rim=[[old(v('lofi', 'snare', f'crossstick_vl{n}'), 0.3, 1.8, 200) for n in (13, 15)]],
            hat=[[hat(1, 1), hat(1, 2)], [hat(3, 1), hat(3, 2)]],
            openHat=[[hat(2, 1, 'half', 0.7), hat(2, 2, 'half', 0.7)]],
            lowTom=[[old(v('lofi', 'ltom', f'center_vl{n}'), 0.8, 2, 60) for n in (13, 15)]],
            highTom=[[old(v('lofi', 'htom', f'center_vl{n}'), 0.7, 2, 80) for n in (13, 15)]],
            ride=[[old(v('lofi', 'ride', f'ride_vl2_rr{n}'), 1.4, 1.5, 400, 9000) for n in (1, 2)]],
            crash=[[old(v('lofi', 'crash', 'crash_vl3_rr1'), 2.0, 1.6, 300, 9000)]],
            clap=[[old(x, 0.35, 1.8, 400) for x in extra['clap'][0][:2]]],
            cowbell=[[old(extra['cowbell'][1][0], 0.3, 1.8, 300)]],
            shaker=[[old(x, 0.2, 1.4, 1200, 9500) for x in extra['shaker'][0][:2]]],
        )

    def tr808(self):
        """The real machine, recorded through a valve amplifier."""
        r = lambda name: load(f'{self.root}/808/{name}.wav')
        mono = lambda x: np.repeat(x.mean(1, keepdims=True), 2, 1)
        one = lambda name, seconds, *bands, place=0.0, fade=0.5: [[cut(pan(eq(mono(r(name)), *bands), place), seconds, fade)]]
        return dict(
            kick=[[cut(warm(eq(mono(r('BD')), ('hp', 28), ('peak', 3000, 4, 0.8)), 1.8), 1.1, 0.6)]],
            snare=one('SD', 0.4, ('hp', 100), ('high', 6000, 2)),
            clap=one('CP', 0.5, ('hp', 250)),
            rim=one('RIM', 0.15, ('hp', 250)),
            hat=one('HH', 0.12, ('hp', 3000), place=0.2),
            openHat=one('OHH', 0.75, ('hp', 3000), place=0.2),
            lowTom=one('TOM3', 0.8, ('hp', 50), place=0.3),
            highTom=one('TOM1', 0.6, ('hp', 80), place=-0.25),
            ride=one('CYMBAL', 0.9, ('hp', 5000), place=-0.3, fade=0.8),
            crash=one('CYMBAL', 2.4, ('hp', 2500), place=0.25),
            cowbell=one('CB', 0.45, ('hp', 350), place=0.2),
            shaker=one('MAR', 0.12, ('hp', 2500), place=-0.35),
        )

    def tr909(self):
        """After the 909: skins calculated, as that machine did, cymbals recorded and stored in six bits, as that machine did."""
        t = lambda seconds: np.arange(int(seconds * RATE)) / RATE
        noise = lambda n, seed: np.random.default_rng(seed).standard_normal(n)
        both = lambda x: np.repeat(np.asarray(x)[:, None], 2, 1)
        osc = lambda f: np.sin(2 * np.pi * np.cumsum(f) / RATE)

        def kick():
            x = t(0.75)
            body = osc(49 + 190 * np.exp(-x / 0.011) + 48 * np.exp(-x / 0.055)) * np.where(x < 0.05, 1, np.exp(-(x - 0.05) / 0.135))
            click = eq(both(noise(len(x), 1) * np.exp(-x / 0.0022)), ('hp', 900), ('lp', 7000))[:, 0]
            knock = np.sin(2 * np.pi * 330 * x) * np.exp(-x / 0.006)
            return cut(warm(both(1.0 * body + 0.35 * click + 0.4 * knock), 2.4), 0.7)

        def snare(seed):
            x = t(0.5)
            a = osc(188 + 130 * np.exp(-x / 0.014)) * np.exp(-x / 0.075)
            b = osc(335 + 160 * np.exp(-x / 0.010)) * np.exp(-x / 0.045)
            wires = eq(both(noise(len(x), seed)), ('hp', 1100), ('peak', 5200, 5, 0.7), ('lp', 11000))[:, 0] * (0.75 * np.exp(-x / 0.085) + 0.9 * np.exp(-x / 0.014))
            return cut(room(warm(both(0.8 * a + 0.45 * b + 0.42 * wires), 1.6), 0.08, 0.25, 6), 0.5)

        def tom(f, place):
            x = t(0.8)
            body = osc(f * (1 + 0.55 * np.exp(-x / 0.03))) * np.exp(-x / 0.17)
            skin = eq(both(noise(len(x), 3)), ('hp', 300), ('lp', 3500))[:, 0] * np.exp(-x / 0.018)
            return cut(pan(room(warm(both(body + 0.18 * skin), 1.7), 0.08, 0.3, 7), place), 0.8)

        def six(path, length, place, up=1.0, low=1200, fade=0.55):
            x = load(f'{self.root}/vd/Samples/oh/{path}.flac').mean(1)
            if up != 1:
                x = signal.resample_poly(x, 100, int(100 * up))
            x = x[: int(length * 1.2 * RATE)]
            # The volume curve is taken out, stored coarsely, and put back: as with the original's converter.
            env = np.maximum(signal.filtfilt([0.003], [1, -0.997], np.abs(x)), 1e-5)
            y = np.round(np.clip(x / env / 4, -1, 1) * 31) / 31 * env * 4
            return cut(pan(eq(both(y), ('hp', low), ('high', 8000, 3), ('lp', 15000)), place), length, fade)

        clap = self.tr808()['clap'][0][0]
        real = self.extras()['clap'][0][0]
        n = max(len(clap), len(real))
        mixed = np.zeros((n, 2))
        mixed[: len(clap)] += clap / np.abs(clap).max()
        mixed[: len(real)] += 0.45 * real / np.abs(real).max()
        rim = lambda: cut(both((np.sin(2 * np.pi * 500 * t(0.12)) * 0.5 + np.sin(2 * np.pi * 1000 * t(0.12)) * 0.4 + np.sin(2 * np.pi * 2210 * t(0.12))) * np.exp(-t(0.12) / 0.011)), 0.11)
        e808 = self.tr808()
        return dict(
            kick=[[kick()]], snare=[[snare(2), snare(9)]], clap=[[cut(mixed, 0.5)]], rim=[[rim()]],
            hat=[[six('hh/oh_hh_closed_vl4_rr1', 0.14, 0.2, 1.15, 3500), six('hh/oh_hh_closed_vl4_rr2', 0.14, 0.2, 1.15, 3500)]],
            openHat=[[six('hh/oh_hh_half_vl4_rr1', 0.55, 0.2, 1.15, 3000)]],
            lowTom=[[tom(88, 0.3)]], highTom=[[tom(150, -0.25)]],
            ride=[[six('ride/oh_ride_ride_vl3_rr1', 1.3, -0.3, 1.1, 2500)]], crash=[[six('crash/oh_crash_crash_vl3_rr1', 2.4, 0.25, 1.1, 1200)]],
            cowbell=e808['cowbell'], shaker=e808['shaker'],
        )

    def sonic(self, name, seconds, *bands, up=1.0, drive=0.0, place=0.0, sides=0.5, fade=0.5):
        """A free electronic sound from Sonic Pi: [up] raises the pitch, [drive] distorts."""
        x = load(f'{self.root}/sonic/{name}.flac')
        x = np.concatenate([x, np.zeros((int(0.02 * RATE), 2))])
        if up != 1:
            x = signal.resample_poly(x, 1000, round(1000 * up), axis=0)
        x = eq(x, *bands)
        return cut(pan(width(warm(x, drive) if drive else x, sides), place), seconds, fade)

    def techno(self):
        """Deep and dry, for dark and melodic techno. The bass drum trails a low rumble, as if it stood in a large hall."""
        s = self.sonic

        def kick():
            body = s('bd_haus', 0.32, ('peak', 240, -4, 1), sides=0)
            click = s('elec_soft_kick', 0.05, ('hp', 700), ('high', 4000, 6), sides=0)
            x = warm(together((body / np.abs(body).max(), 1), (click / np.abs(click).max(), 0.22)), 2.2)
            # The rumble: a long room without highs, which swells only after the hit.
            hall = eq(room(x, 1, 0.9, 11, 30, 190), ('lp', 130), ('hp', 34)).mean(1, keepdims=True)[: int(0.44 * RATE)]
            t = np.arange(len(hall)) / RATE
            hall = hall / np.abs(hall).max() * np.clip((t - 0.1) / 0.12, 0, 1)[:, None]
            return cut(eq(together((x, 1), (np.repeat(hall, 2, 1), 0.3)), ('hp', 30), ('peak', 3000, 5, 0.8)), 0.44, 0.3)

        return dict(
            kick=[[kick()]],
            snare=[[s('sn_zome', 0.4, ('hp', 130), ('peak', 420, -3, 1), ('high', 6000, 3), drive=1.5)]],
            clap=[[cut(room(warm(self.clap(1, 3, 5), 2.2), 0.3, 0.5, 12), 0.5), cut(room(warm(self.clap(2, 4, 6), 2.2), 0.3, 0.5, 12), 0.5)]],
            rim=[[cut(room(s('tbd_perc_tap_2', 0.1, ('hp', 300), drive=1.5, place=-0.2), 0.16, 0.3, 13), 0.25)]],
            hat=[[s('hat_gem', 0.12, ('hp', 4000), place=0.2)]],
            openHat=[[s('hat_gump', 0.34, ('hp', 3500), ('peak', 9000, 2, 1), place=0.2)]],
            lowTom=[[s('elec_fuzz_tom', 0.38, ('hp', 50), ('peak', 90, 2, 1), drive=1.4, place=0.25)]],
            highTom=[[cut(room(s('elec_bong', 0.34, ('hp', 90), up=0.62, drive=1.5, place=-0.25), 0.14, 0.4, 14), 0.5)]],
            ride=[[s('ride_tri', 1.1, ('hp', 1800), ('high', 7000, 6), place=-0.3, fade=0.8)]],
            crash=[[s('drum_splash_hard', 2.4, ('hp', 900), ('high', 8000, 3), up=0.86, place=0.25, fade=0.7)]],
            cowbell=[[cut(room(s('elec_blip2', 0.18, ('hp', 350), place=0.25), 0.3, 0.6, 15), 0.6)]],
            shaker=[[s('hat_psych', 0.16, ('hp', 3500), place=-0.35)]],
        )

    def industrial(self):
        """Hard, metallic and distorted."""
        s = self.sonic

        def kick():
            x = s('bd_tek', 0.26, ('peak', 60, 3, 1), up=0.78, sides=0)
            x = np.concatenate([x, np.zeros((int(0.1 * RATE), 2))]) / np.abs(x).max()
            # Folded back instead of only rounded off: that is where the growl comes from. Four times finer, as in tame.
            y = signal.resample_poly(x, 4, 1, axis=0)
            growl = signal.resample_poly(np.sin(np.tanh(y * 2.6) * 2.5), 1, 4, axis=0)
            growl = eq(growl, ('hp', 38), ('peak', 420, -4, 0.8), ('peak', 1800, 5, 0.8), ('lp', 7000))
            return cut(room(warm(together((warm(x, 2.6), 0.8), (growl, 0.5)), 1.8), 0.08, 0.3, 21), 0.36, 0.4)

        return dict(
            kick=[[kick()]],
            snare=[[cut(room(s('sn_dub', 0.28, ('hp', 150), ('peak', 1900, 4, 0.8), drive=3.5), 0.2, 0.4, 22), 0.42)]],
            clap=[[cut(room(warm(together((self.clap(1, 3, 5), 1), (s('perc_snap', 0.3, ('hp', 500)), 0.25)), 5), 0.25, 0.35, 23), 0.45)]],
            rim=[[s('elec_tick', 0.05, ('hp', 250), drive=2.5, place=-0.2)]],
            hat=[[s('hat_raw', 0.14, ('hp', 3000), drive=3, place=0.2)]],
            openHat=[[s('elec_cymbal', 0.42, ('hp', 2500), ('high', 8000, 4), drive=2.5, place=0.2)]],
            lowTom=[[cut(eq(s('perc_impact1', 0.9, ('hp', 50), drive=3, place=0.25), ('peak', 104, 2, 1)), 0.6)]],
            highTom=[[s('perc_impact2', 0.6, ('hp', 110), drive=2.5, place=-0.25)]],
            ride=[[s('ride_via', 1.0, ('hp', 1500), ('high', 6000, 7), drive=3, place=-0.3, fade=0.8)]],
            crash=[[s('drum_cymbal_hard', 2.0, ('hp', 700), ('high', 7000, 3), up=0.8, drive=2.5, place=0.25, fade=0.7)]],
            cowbell=[[s('perc_bell', 0.9, ('hp', 400), drive=2, place=0.25, fade=0.8)]],
            shaker=[[s('hat_cats', 0.2, ('hp', 3000), drive=2, place=-0.35)]],
        )


# --- the file ---

BLOCK = 256


def pack(x):
    """One channel of whole numbers. Every sample is guessed from those before it, only the difference is stored, coarsely where it is loud."""
    bits, past = [], [0, 0]
    x = np.asarray(x, dtype=np.int64)
    for at in range(0, len(x), BLOCK):
        part = x[at: at + BLOCK]
        full = np.concatenate([past, part])
        guesses = [part, full[2:] - full[1:-1], full[2:] - 2 * full[1:-1] + full[:-2]]
        order = int(np.argmin([np.abs(g).sum() for g in guesses]))
        spread = np.sqrt((guesses[order] ** 2.0).mean())
        shift = int(np.clip(np.floor(np.log2(max(spread, 1e-9) / 7)), 0, 12))
        a, b = past[1], past[0]
        rests, half = [], (1 << shift) >> 1
        for v in part.tolist():
            guess = 0 if order == 0 else a if order == 1 else 2 * a - b
            r = (v - guess + half) >> shift
            rests.append(r)
            a, b = guess + (r << shift), a
        past = [b, a]
        folded = [2 * r if r >= 0 else -2 * r - 1 for r in rests]
        k = min(range(12), key=lambda k: sum((f >> k) + 1 + k for f in folded))
        bits.append(f'{order:02b}{shift:04b}{k:04b}')
        for f in folded:
            bits.append('1' * (f >> k) + '0' + (format(f & ((1 << k) - 1), f'0{k}b') if k else ''))
    text = ''.join(bits)
    text += '0' * (-len(text) % 8)
    return int(text, 2).to_bytes(len(text) // 8, 'big') if text else b''


def save(path, kit, stereo):
    head, body = [struct.pack('<4sB', b'JBK1', len(DRUMS))], []
    seconds = 0
    for drum in DRUMS:
        layers = kit[drum]
        # Every take as loud as the others of its drum: how hard it is hit decides the player.
        goal = LEVELS[drum]
        head.append(struct.pack('<B', len(layers)))
        for layer in layers:
            head.append(struct.pack('<B', len(layer)))
            for take in layer:
                take = tame(take * 10 ** ((goal - 10.5 - loudness(take)) / 20))
                whole = np.round(take * 32767).astype(np.int64)
                two = stereo and np.abs(whole[:, 0] - whole[:, 1]).max() > 8
                if two:
                    side = whole[:, 0] - whole[:, 1]
                    parts = [pack(whole[:, 1] + (side >> 1)), pack(side)]
                else:
                    parts = [pack(np.round(whole.mean(1)).astype(np.int64))]
                seconds += len(whole) / RATE
                head.append(struct.pack('<IB', len(whole), len(parts)) + b''.join(struct.pack('<I', len(p)) for p in parts))
                body += parts
    data = b''.join(head) + b''.join(body)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(data)
    print(f'{os.path.basename(path):12} {len(data) / 1e6:.2f} MB, {seconds:.0f} seconds')


if __name__ == '__main__':
    kits, root = Kit(sys.argv[1].replace('\\', '/')), os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    for name in sys.argv[2:] or ['studio', 'rock', 'tr808', 'tr909', 'lofi', 'techno', 'industrial']:
        save(f'{root}/app/assets/kits/{name}.kit', getattr(kits, name)(), name != 'lofi')
