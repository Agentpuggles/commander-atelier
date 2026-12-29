#!/usr/bin/env python3
"""Makes every sound of the game and the fireplace. Usage: sounds.py <folder>
Each sound is set to a loudness as the ear weighs it (its loudest eighth of a second), so that none jumps out.
Needs numpy, scipy and ffmpeg. turn.ogg and win.ogg are older and not made here."""
import subprocess, sys, wave
import numpy as np
from scipy.signal import lfilter
R = 44100; rng = np.random.default_rng(3)


def write(path, x):
    x = np.atleast_2d(x)
    with wave.open(path, "wb") as w:
        w.setnchannels(len(x)); w.setsampwidth(2); w.setframerate(R)
        w.writeframes((x.T * 32767).round().astype("<i2").tobytes())


def heard(x):
    """Loudness in dB of the loudest eighth of a second, weighted as in ITU-R BS.1770 (made for 48 kHz, close enough here)."""
    x = np.pad(np.atleast_2d(x), ((0, 0), (0, R // 8)))
    y = lfilter([1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, .73248077421585], x)
    y = lfilter([1, -2, 1], [1, -1.99004745483398, .99007225036621], y)
    p = np.cumsum((y ** 2).mean(0)); k = R // 8
    return 10 * np.log10((p[k:] - p[:-k]).max() / k)


def save(name, x, loud, ogg=False):
    x = np.atleast_2d(x) * 10 ** ((loud - heard(x)) / 20)
    fade = int(.01 * R); x[:, -fade:] *= np.linspace(1, 0, fade)
    top = 20 * np.log10(np.abs(x).max())
    print(f"{name:10} {x.shape[1] / R:5.2f} s   heard {heard(x):6.1f} dB   highest {top:6.1f} dB")
    assert top < -6, name + " comes too near to clipping"
    path = f"{sys.argv[1]}/{name}"
    write(path + ".wav", x)
    if ogg: to_ogg(path, 5)


def to_ogg(path, quality):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path + ".wav", "-map_metadata", "-1", "-fflags", "+bitexact", "-c:a", "libvorbis", "-q:a", str(quality), path + ".ogg"], check=True)
    subprocess.run(["rm", path + ".wav"], check=True)


def band(n, low, high):
    f = np.fft.rfftfreq(n, 1 / R)
    return np.fft.irfft(np.fft.rfft(rng.normal(size=n)) * np.exp(-((np.log(np.maximum(f, 1)) - np.log((low * high) ** .5)) / np.log(high / low)) ** 2 * 2), n)


def time(seconds): return np.arange(int(seconds * R)) / R


def note(t, at, f, long, parts=((1, 1, 1), (2, .3, 1.7), (3, .08, 3)), soft=.006):
    """A struck note: each part is (times the pitch, how loud, how much faster it fades)."""
    s = np.maximum(t - at, 0)
    return sum(g * np.sin(2 * np.pi * f * m * s) * np.exp(-s * d / long) for m, g, d in parts) * np.minimum(1, s / soft)


def room(x, wet=.2):
    """A little room around it, a bit different left and right."""
    out = np.stack([x, x])
    for d, g, side in ((.031, .7, 0), (.043, .7, 1), (.071, .5, 1), (.089, .5, 0), (.127, .35, 0), (.149, .35, 1), (.211, .2, 1), (.233, .2, 0)):
        k = int(d * R); out[side, k:] += wet * g * x[:-k]
    return out


WOOD = ((1, 1, 1), (3.9, .18, 4), (9.2, .04, 9))

# A card sliding and landing, and a soft click.
t = time(.24); n = len(t)
slide = band(n, 1800, 7000) * np.exp(-((t - .06) / .035) ** 2) * .5
land = band(n, 180, 1400) * np.where(t > .10, np.exp(-(t - .10) / .014), 0)
save("card", slide / 3 + land, -22)
t = time(.09)
save("click", np.sin(2 * np.pi * 620 * t) * np.exp(-t / .012) + .3 * np.sin(2 * np.pi * 1240 * t) * np.exp(-t / .006), -29)

# Attack: a cloak of air that rises, then a soft drum.
t = time(.55); n = len(t); x = np.clip(t / .3, 0, 1)
air = band(n, 250, 900) * (1 - x) + band(n, 600, 2000) * x * .8
air *= np.sin(np.clip(t / .34, 0, 1) * np.pi) ** 2
drum = np.sin(2 * np.pi * (70 * t + 2.2 * (1 - np.exp(-np.maximum(t - .26, 0) / .03)))) * np.where(t > .26, np.exp(-(t - .26) / .07), 0) * np.clip((t - .26) / .004, 0, 1)
save("attack", air / np.abs(air).max() * .5 + drum, -20)

# Damage: a hand on a big felt drum.
t = time(.45); n = len(t)
save("damage", np.sin(2 * np.pi * (88 * t + 1.6 * (1 - np.exp(-t / .025)))) * np.exp(-t / .09) * np.minimum(1, t / .003) + .5 * band(n, 150, 700) * np.exp(-t / .02) * np.minimum(1, t / .002), -20)

# A creature dies: two low wooden notes going down, with a breath.
t = time(1.1); n = len(t)
save("death", room(note(t, 0, 220, .22, WOOD) + note(t, .15, 164.81, .3, WOOD) + .1 * band(n, 300, 1200) * np.sin(np.clip(t / .8, 0, 1) * np.pi) ** 2), -21)

# A spell: a few small bells upwards.
t = time(1.3)
save("spell", room(sum(g * note(t, .055 * i, f, .28) for i, (f, g) in enumerate(((523.25, .8), (659.25, .8), (783.99, .7), (1046.5, .5)))), .3), -21)

# A commander comes: a warm chord that swells like quiet horns.
t = time(2.4); x = 0
for i, (f, g) in enumerate(((130.81, .9), (196.0, .8), (261.63, .8), (329.63, .55), (392.0, .4))):
    s = np.maximum(t - .05 * i, 0)
    for m in range(1, 6):
        x = x + g / m ** 1.8 * np.sin(2 * np.pi * f * m * s + .06 * np.sin(2 * np.pi * 4.6 * s)) * (1 - np.exp(-s / (.07 + .03 * m))) * np.exp(-np.maximum(s - .5, 0) * (1 + .3 * m) / .5)
save("commander", room(x, .25), -17, True)

# Your turn: two round bells.
t = time(1.7)
save("your_turn", room(note(t, 0, 392.0, .4) + note(t, .17, 587.33, .6), .25), -17, True)

# A friend joins: two wooden notes going up.
t = time(.8)
save("join", room(note(t, 0, 329.63, .16, WOOD) + note(t, .12, 493.88, .22, WOOD)), -20)

# Lost: the bells of the win, slow and downwards, into a mild chord.
t = time(4.6); x = 0
for i, f in enumerate((523.25, 440.0, 349.23, 329.63)): x = x + .7 * note(t, .3 * i, f, .8)
for i, f in enumerate((110.0, 220.0, 261.63, 329.63)): x = x + (.7, .6, .5, .4)[i] * note(t, 1.35, f, 1.2, soft=.03)
save("lose", room(x, .3) * np.minimum(1, (4.6 - t) / 1.2), -18, True)

# The fireplace: made as a circle (noise from a Fourier row, whole waves, crackles that run over the end into the start), so that it has no seam.
LONG = 120; n = R * LONG; t = np.arange(n) / R
rng = np.random.default_rng(11)


def circle(low, high, tilt):
    f = np.fft.rfftfreq(n, 1 / R)
    x = np.fft.irfft(np.fft.rfft(rng.standard_normal(n)) / np.maximum(f, 20) ** tilt * (f ** 2 / (f ** 2 + low ** 2)) / (1 + (f / high) ** 4), n)
    return x / x.std()


def slow(waves):
    """Goes up and down slowly between about 0 and 1, a whole number of times."""
    return .5 + .5 * sum(np.sin(2 * np.pi * (w * t / LONG + rng.random())) for w in waves) / len(waves)


out = np.zeros((2, n))
for side in (0, 1):
    out[side] += .8 * circle(45, 260, .5) * (.55 + .45 * slow((5, 13, 31)))   # the draught
    out[side] += .22 * circle(300, 2200, .5) * (.4 + .6 * slow((7, 17, 41)))  # the flames
crack = np.zeros((2, n)); at = 0.0; busy = slow((3, 8, 19))
while True:
    at += rng.exponential(.28)
    if at >= LONG: break
    if rng.random() > .25 + .75 * busy[int(at * R)]: continue
    for _ in range(1 if rng.random() < .7 else rng.integers(2, 6)):  # one, or a small rattle
        size = int(rng.uniform(.006, .035) * R); s = np.arange(size)
        f = rng.uniform(500, 2600)
        snap = (rng.standard_normal(size) * .6 + np.sin(2 * np.pi * f * s / R)) * np.exp(-s / (size / 6)) * np.minimum(1, s / 20)
        snap = np.convolve(snap, np.ones(7) / 7, "same") * rng.uniform(.25, 1) ** 2
        k = (int((at + rng.exponential(.05)) * R) + s) % n; where = rng.uniform(.25, .75)
        crack[0, k] += snap * np.sqrt(1 - where); crack[1, k] += snap * np.sqrt(where)
out += crack * 9
out *= 10 ** (-26 / 20) / out.std()
out = .35 * np.tanh(out / .35)  # no crackle may startle anyone
print(f"fireplace  {LONG:5.2f} s   heard {heard(out):6.1f} dB   highest {20 * np.log10(np.abs(out).max()):6.1f} dB   step over the seam {np.abs(out[:, 0] - out[:, -1]).max():.4f}, usual step {np.abs(np.diff(out)).mean():.4f}")
write(sys.argv[1] + "/fireplace.wav", out)
to_ogg(sys.argv[1] + "/fireplace", 3)
