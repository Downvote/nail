# The menus' own sounds from the mockups' sound tour, synthesised here (no samples):
# python3 tools/sounds/synth.py assets/sounds writes one .wav per cue.
import numpy as np, wave, sys
SR = 44100
OUT = sys.argv[1]
rng = np.random.default_rng(7)

def t(d): return np.arange(int(SR * d)) / SR
def env(x, dec, att=0.002):
    tt = np.arange(len(x)) / SR
    return x * np.minimum(1, tt / att) * np.exp(-tt / dec)
def bandnoise(d, lo, hi):
    n = rng.standard_normal(int(SR * d))
    f = np.fft.rfft(n); fr = np.fft.rfftfreq(len(n), 1 / SR)
    f[(fr < lo) | (fr > hi)] = 0
    return np.fft.irfft(f, len(n))
def partials(d, fs, decs, amps, det=0.0):
    tt = t(d); y = np.zeros_like(tt)
    for f, dc, a in zip(fs, decs, amps):
        f2 = f * (1 + det * rng.uniform(-1, 1))
        y += a * np.sin(2 * np.pi * f2 * tt + rng.uniform(0, 6.28)) * np.exp(-tt / dc)
    return y
def norm(y, peak=0.7):
    y = y - np.mean(y)
    fade = np.ones_like(y); n = min(len(y), int(0.02 * SR)); fade[-n:] = np.linspace(1, 0, n)
    return y * fade * (peak / (np.max(np.abs(y)) + 1e-9))
def mix(total, parts):
    y = np.zeros(int(SR * total))
    for start, s, g in parts:
        i = int(start * SR); j = min(len(y), i + len(s)); y[i:j] += g * s[: j - i]
    return y
def save(name, y):
    y16 = (np.clip(y, -1, 1) * 32767).astype(np.int16)
    with wave.open(f"{OUT}/{name}.wav", "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(y16.tobytes())
    return y

def knock():
    d = 0.2
    body = partials(d, [175, 330, 610], [0.045, 0.03, 0.018], [1.0, 0.6, 0.3])
    tick = env(bandnoise(d, 500, 2500), 0.008)
    return norm(body + 0.9 * tick, 0.75)
def clink():
    d = 0.9
    def one(g):
        p = partials(d, [2830, 4120, 6310, 8870], [0.38, 0.27, 0.18, 0.10], [1.0, 0.7, 0.45, 0.25], det=0.01)
        return p + 0.5 * env(bandnoise(d, 3000, 9000), 0.004) * g
    return norm(mix(1.0, [(0, one(1), 1.0), (0.075, one(0.6), 0.45)]), 0.6)
def jingle():
    parts = []
    for k, st in enumerate([0, 0.045, 0.09, 0.15, 0.21, 0.27]):
        base = rng.uniform(0.94, 1.08)
        p = partials(0.5, [3150 * base, 4720 * base, 6900 * base, 9150 * base], [0.16, 0.12, 0.08, 0.05], [1, 0.7, 0.5, 0.3])
        p += 0.4 * env(bandnoise(0.5, 4000, 12000), 0.003)
        parts.append((st, p, 1.0 if k < 2 else rng.uniform(0.4, 0.8)))
    return norm(mix(0.8, parts), 0.6)
def anvil():
    d = 2.2
    p = partials(d, [622, 627, 1482, 2391, 3705, 5210], [1.4, 1.3, 1.0, 0.75, 0.45, 0.3], [0.9, 0.5, 0.7, 0.55, 0.35, 0.2])
    hit = env(bandnoise(d, 800, 7000), 0.006) * 1.2
    thud = partials(d, [95], [0.05], [0.8])
    return norm(p + hit + thud, 0.7)
def tick():
    d = 0.06
    return norm(env(bandnoise(d, 1800, 7000), 0.004) + 0.6 * partials(d, [2250], [0.012], [1.0]), 0.5)
def stone():
    d = 0.25
    a = env(bandnoise(d, 700, 4000), 0.012) + partials(d, [880, 1430], [0.03, 0.02], [0.6, 0.4])
    return norm(mix(0.3, [(0, a, 1.0), (0.05, a, 0.55)]), 0.6)
def chime():
    d = 1.6
    n1 = partials(d, [1318.5, 2637, 3955], [0.7, 0.45, 0.25], [1, 0.4, 0.15])
    n2 = partials(d, [1975.5, 3951, 5926], [0.8, 0.5, 0.3], [1, 0.4, 0.15])
    return norm(mix(1.9, [(0, n1, 1.0), (0.14, n2, 0.9)]), 0.55)

# the polish pass's three (each new sound goes after the ones before it, so
# their draws from `rng`, and so their files, stay as they were)
def bell():
    # a little brass shop bell: the clapper strikes, bounces and strikes again
    d = 1.3
    def strike():
        p = partials(d, [1395, 2790, 3348, 4185, 5860], [0.55, 0.42, 0.33, 0.24, 0.15], [0.5, 1.0, 0.45, 0.35, 0.2], det=0.004)
        return p + 0.35 * env(bandnoise(d, 2500, 8000), 0.003)
    return norm(mix(1.6, [(0, strike(), 1.0), (0.15, strike(), 0.55), (0.31, strike(), 0.28)]), 0.55)
def stamp():
    # a rubber stamp brought down on a wooden counter
    d = 0.32
    thump = partials(d, [105, 182], [0.07, 0.04], [1.0, 0.5])
    thock = env(bandnoise(d, 300, 1800), 0.022)
    slap = env(bandnoise(d, 2000, 6000), 0.005)
    return norm(thump + 0.8 * thock + 0.25 * slap, 0.7)
def fanfare():
    # a short brass call up the major chord, the last note held, a shimmer over it
    def horn(f, d, hold):
        tt = t(d)
        y = np.zeros_like(tt)
        # a gentle vibrato, easing in after the first fifth of a second
        vib = 0.12 * np.clip((tt - 0.2) / 0.3, 0, 1) * np.sin(2 * np.pi * 5.2 * tt)
        for n in range(1, 9):
            y += np.sin(2 * np.pi * n * f * tt + n * vib) / n ** 1.6
        att = np.minimum(1, tt / 0.025)
        return y * att * np.exp(-tt / hold)
    last = horn(1046.5, 1.3, 0.55) + 0.55 * horn(784.0, 1.3, 0.5) + 0.4 * horn(659.3, 1.3, 0.5)
    shimmer = partials(1.2, [5274, 6272, 7040, 8372], [0.35, 0.3, 0.25, 0.2], [0.5, 0.4, 0.3, 0.2])
    return norm(mix(1.9, [(0, horn(523.3, 0.2, 0.09), 0.8), (0.12, horn(659.3, 0.2, 0.09), 0.85),
                          (0.24, horn(784.0, 0.2, 0.09), 0.9), (0.38, last, 1.0), (0.38, shimmer, 0.12)]), 0.6)

sounds = {"tab_knock": knock(), "potion_clink": clink(), "coin_jingle": jingle(), "anvil_ping": anvil(),
          "wheel_tick": tick(), "materials_stone_tap": stone(), "wheel_win_chime": chime(),
          "shop_bell": bell(), "sold_stamp": stamp(), "prize_fanfare": fanfare()}
for k, v in sounds.items():
    save(k, v)
print("ok", list(sounds))
