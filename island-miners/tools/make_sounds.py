"""Synthesizes every sound in ../sounds. Needs Python 3 and numpy.

Run after changing something here:  python3 tools/make_sounds.py
"""
import pathlib
import wave

import numpy as np

RATE = 22050
OUT = pathlib.Path(__file__).resolve().parent.parent / "sounds"
rng = np.random.default_rng(7)


def t(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def save(name, x, peak):
    x = x / np.max(np.abs(x)) * peak
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def band_noise(n, low, high):
    """Noise between two frequencies. It repeats seamlessly after n samples."""
    spectrum = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1 / RATE)
    spectrum *= (f > low) / np.sqrt(1 + (f / high) ** 4)
    x = np.fft.irfft(spectrum, n)
    return x / np.max(np.abs(x))


def note(freq, seconds, decay, harmonics=(1, 0.35, 0.12)):
    s = t(seconds)
    x = sum(a * np.sin(2 * np.pi * freq * (i + 1) * s) for i, a in enumerate(harmonics))
    return x * np.exp(-s * decay) * np.minimum(s / 0.006, 1)


def tune(notes, decay=5.0, tail=0.7):
    """notes: (start time, frequency, volume)"""
    out = np.zeros(int(RATE * (max(n[0] for n in notes) + tail)))
    for start, freq, volume in notes:
        x = note(freq, tail, decay) * volume
        i = int(start * RATE)
        x = x[: len(out) - i]
        out[i:i + len(x)] += x
    return fade_out(out)


def fade_out(x, seconds=0.03):
    n = int(RATE * seconds)
    x[-n:] *= np.linspace(1, 0, n)
    return x


def engine():
    # All parts have a whole number of cycles per second, so 1 s loops cleanly.
    s = t(1.0)
    x = sum(a * np.sin(2 * np.pi * f * s + p) for f, a, p in
            [(60, 0.8, 0), (120, 1.0, 0.5), (180, 0.7, 1.1), (240, 0.6, 2.0), (360, 0.4, 0.3), (480, 0.25, 0.9), (720, 0.1, 0.4)])
    chug = 0.7 + 0.3 * np.sin(2 * np.pi * 30 * s)
    save("engine", np.tanh(x * chug * 0.8) + 0.12 * band_noise(len(s), 100, 900) * chug, 0.7)


def sea():
    s = t(8.0)
    swell = 0.55 + 0.3 * np.sin(2 * np.pi * s / 8) + 0.15 * np.sin(2 * np.pi * 3 * s / 8 + 1)
    save("sea", band_noise(len(s), 80, 500) * swell + 0.25 * band_noise(len(s), 900, 2500) * swell ** 3, 0.6)


def surf():
    # Two waves break and draw back through the sand. Loops.
    s = t(11.0)
    out = 0.12 * band_noise(len(s), 200, 1500)
    for start, volume in [(0.6, 1.0), (6.0, 0.8)]:
        age = (s - start) % 11.0
        crash = np.minimum(age / 0.9, 1) ** 2 * np.exp(-age * 0.85)
        hiss = np.minimum(age / 2.0, 1) ** 2 * np.exp(-age * 0.75)
        out += volume * (crash * band_noise(len(s), 90, 900) + 0.7 * hiss * band_noise(len(s), 1500, 5000))
    save("surf", out, 0.7)


def gull():
    # A few falling "kyow" calls, each shorter than the one before.
    out = np.zeros(int(RATE * 2.2))
    for start, length, pitch, volume in [(0.0, 0.62, 1.0, 0.8), (0.68, 0.42, 1.08, 1.0), (1.14, 0.34, 1.05, 0.8), (1.52, 0.3, 1.0, 0.55)]:
        s = t(length)
        u = s / length
        freq = pitch * (820 + 620 * np.sin(np.pi * np.minimum(u * 1.5 + 0.12, 1)) - 260 * u) * (1 + 0.012 * np.sin(2 * np.pi * 34 * s))
        phase = 2 * np.pi * np.cumsum(freq) / RATE
        x = sum(a * np.sin(phase * (k + 1)) for k, a in enumerate((0.7, 1.0, 0.55, 0.3, 0.12)))
        x *= np.sin(np.pi * u) ** 0.6 * volume
        i = int(start * RATE)
        out[i:i + len(x)] += x
    # A little echo over the water.
    d = int(0.19 * RATE)
    out[d:] += 0.22 * out[:-d]
    save("gull", fade_out(out), 0.55)


def splash():
    s = t(0.8)
    x = band_noise(len(s), 250, 2200) * np.exp(-s * 6) * np.minimum(s / 0.02, 1)
    save("splash", fade_out(x), 0.7)


def build():
    # Two hammer blows and a heavy thud.
    out = np.zeros(int(RATE * 0.9))
    for start, pitch, volume in [(0.0, 900, 0.5), (0.16, 980, 0.6)]:
        x = (note(pitch, 0.2, 30, (1, 0.6, 0.5)) + 0.5 * band_noise(int(RATE * 0.2), 800, 4000) * np.exp(-t(0.2) * 60)) * volume
        i = int(start * RATE)
        out[i:i + len(x)] += x
    s = t(0.5)
    thud = np.sin(2 * np.pi * (55 * s + 45 * (1 - np.exp(-s * 25)) / 25)) * np.exp(-s * 9)
    i = int(0.34 * RATE)
    out[i:i + len(s)] += thud * 1.3 + 0.3 * band_noise(len(s), 60, 700) * np.exp(-s * 14)
    save("build", fade_out(out), 0.8)


def boom(name, seconds, low, decay, noise_top):
    s = t(seconds)
    thump = np.sin(2 * np.pi * (low * s + low * 2 * (1 - np.exp(-s * 18)) / 18)) * np.exp(-s * decay)
    crack = band_noise(len(s), 60, noise_top) * np.exp(-s * decay * 1.3)
    x = np.tanh((thump + 1.4 * crack) * 1.8) * np.minimum(s / 0.003, 1)
    save(name, fade_out(x, 0.1), 0.85)


C, D, E, G, A = 523.25, 587.33, 659.25, 783.99, 880.0

if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    engine()
    sea()
    splash()
    build()
    boom("cannon", 0.9, 75, 7, 1800)
    boom("explosion", 1.5, 50, 3.5, 1000)
    boom("eruption", 3.0, 45, 1.5, 600)
    save("click", fade_out(note(700, 0.07, 60)), 0.5)
    save("denied", tune([(0, 196, 1), (0.12, 156, 1)], 14, 0.25), 0.5)
    save("claim", tune([(0, C, 0.8), (0.1, E, 0.9), (0.2, G, 1), (0.3, C * 2, 1)]), 0.6)
    save("rival_claim", tune([(0, E / 2, 1), (0.14, C / 2, 1)], 7), 0.5)
    save("join", tune([(0, G, 0.8), (0.12, C * 2, 1)], 8, 0.4), 0.5)
    save("win", tune([(0, C, 1), (0.15, E, 1), (0.3, G, 1), (0.45, C * 2, 1), (0.7, A, 0.8), (0.85, C * 2, 1), (0.85, E, 0.7), (0.85, G, 0.7)], 3, 1.4), 0.7)
    save("lose", tune([(0, G / 2, 1), (0.22, E / 2, 1), (0.44, D / 2, 1), (0.7, C / 2, 1)], 3.5, 1.1), 0.6)
    surf()
    gull()
