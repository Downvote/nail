#!/usr/bin/env python3
"""Paint the six forge themes' backdrops: the view over the courtyard wall
that a theme upgrade (Config.THEMES) puts behind your bench in place of
assets/textures/Backdrop.png.

Each is a 1024x384 sheet like the stock one (184x69 studs, 78 studs behind
the bench; the courtyard's ground, y = 0, is row 350.6), painted here from
noise and shapes in the same soft cartoon style: a sky from the theme's
`sky` colours, the theme's landmark in the middle third (what shows through
the gate), layered ridges fading into the horizon's haze, and a strip of
ground under the ground line.

    ember     Autumn: a low sun, pink-lit clouds, rolling hills of red and
              gold trees
    moonlit   a big moon, stars, blue hills and dark pines with a cold rim
    volcano   a smoking volcano with lava runs, ash clouds, black ridges
    frost     snow-capped peaks, pines, drifting snow
    canyon    red mesas with banded cliffs under a warm sky
    starfall  a purple nebula, falling stars and crystal spires

    python3 tools/workshop/themes.py [--out DIR]     # DIR/Backdrop<Theme>.png

Only numpy and Pillow are used; the same seed paints the same picture.
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
OUT = HERE / "out" / "themes"

W, H = 1024, 384
GROUND = 350.6
ROWS = np.arange(H, dtype=np.float64)[:, None] + 0.5
COLS = np.arange(W, dtype=np.float64)[None, :] + 0.5


def rgb(h: str) -> np.ndarray:
    return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], float) / 255.0


def smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3 - 2 * t)


def noise1(rng: np.random.Generator, n: int, octaves: int = 4) -> np.ndarray:
    """Smooth 1-D fractal noise over the sheet's columns, -1..1."""
    out = np.zeros(W)
    amp, total = 1.0, 0.0
    for o in range(octaves):
        cells = n * 2 ** o
        pts = rng.uniform(-1, 1, cells + 3)
        x = np.linspace(0, cells, W, endpoint=False)
        i = x.astype(int)
        f = smooth(x - i)
        out += amp * (pts[i] * (1 - f) + pts[i + 1] * f)
        total += amp
        amp *= 0.5
    return out / total


def noise2(rng: np.random.Generator, cells: int, octaves: int = 4) -> np.ndarray:
    """Smooth 2-D fractal noise over the sheet, 0..1."""
    out = np.zeros((H, W))
    amp, total = 1.0, 0.0
    for o in range(octaves):
        c = cells * 2 ** o
        grid = rng.uniform(0, 1, (max(2, int(c * H / W) + 2), c + 2)).astype(np.float32)
        im = Image.fromarray(grid, mode="F").resize((W, H), Image.BICUBIC)
        out += amp * np.asarray(im, float)
        total += amp
        amp *= 0.5
    out /= total
    return (out - out.min()) / max(1e-6, out.max() - out.min())


def mix(img: np.ndarray, col, a) -> np.ndarray:
    a = np.asarray(a, float)
    if a.ndim == 2:
        a = a[..., None]
    col = np.asarray(col, float)
    return img * (1 - a) + col * a


def blur(a: np.ndarray, r: float) -> np.ndarray:
    """Gaussian blur of radius r (a separable kernel, so no extra library)."""
    k = np.arange(-int(3 * r) - 1, int(3 * r) + 2)
    g = np.exp(-(k / max(r, 1e-3)) ** 2 / 2)
    g /= g.sum()
    p = len(k) // 2
    a = np.pad(a, p, mode="edge")
    a = np.apply_along_axis(lambda v: np.convolve(v, g, mode="valid"), 1, a)
    return np.apply_along_axis(lambda v: np.convolve(v, g, mode="valid"), 0, a)


def sky(top: str, horizon: str, bend: float = 1.4) -> np.ndarray:
    t = smooth((ROWS / GROUND) ** bend)
    img = rgb(top)[None, None, :] * (1 - t[..., None]) + rgb(horizon)[None, None, :] * t[..., None]
    return np.broadcast_to(img, (H, W, 3)).copy()


def ridge(img, line, col, shade=0.18, rim=None, rim_w=3.0, haze=None, haze_a=0.0, tex=None):
    """Fill everything under `line` (a row per column) with `col`: darker
    lower down, a lit rim along the top, faded toward `haze`."""
    cover = np.clip(ROWS - line[None, :] + 0.5, 0, 1)
    depth = np.clip((ROWS - line[None, :]) / 80.0, 0, 1)
    c = rgb(col)[None, None, :] * (1 - shade * depth[..., None])
    if tex is not None:
        c = c * (1 + tex[..., None])
    if rim is not None:
        r = np.exp(-np.clip(ROWS - line[None, :], 0, None) / rim_w) * cover
        c = mix(c, rgb(rim), r * 0.7)
    if haze is not None:
        c = mix(c, rgb(haze), haze_a)
    return mix(img, c, cover)


def blobs(img, rng, centres, col, shadow, alpha=1.0, light=None, soft=1.5):
    """Cartoon clouds or smoke: clusters of round puffs, lit from above."""
    m = np.zeros((H, W))
    under = np.zeros((H, W))
    for cx, cy, w in centres:
        n = max(3, int(w / 14))
        for k in range(n):
            px = cx + (k - (n - 1) / 2) * w / n * 1.3 + rng.uniform(-4, 4)
            r = w / n * rng.uniform(0.9, 1.6) * (1.25 - abs(k - (n - 1) / 2) / n)
            py = cy - r * 0.35 + rng.uniform(-3, 3)
            d = np.hypot(COLS - px, ROWS - py)
            m = np.maximum(m, np.clip(r - d + 0.5, 0, 1))
            under = np.maximum(under, np.clip((ROWS - py) / r, 0, 1) * np.clip(r - d + 0.5, 0, 1))
        base = np.clip(1 - np.abs(COLS - cx) / (w * 0.75), 0, 1) * np.clip(1 - np.abs(ROWS - cy) / 6, 0, 1)
        m = np.maximum(m, (base > 0.05).astype(float))
    m = blur(m, soft)
    shade = blur(under, 3.0)
    c = mix(np.broadcast_to(rgb(col), (H, W, 3)), rgb(shadow), shade * 0.8)
    if light is not None:
        c = mix(c, rgb(light), np.clip(1 - shade * 3, 0, 1) * 0.35)
    return mix(img, c, m * alpha)


def disc(img, cx, cy, r, col, glow=None, glow_r=0.0, glow_a=0.6):
    d = np.hypot(COLS - cx, ROWS - cy)
    if glow is not None:
        img = mix(img, rgb(glow), np.exp(-np.clip(d - r, 0, None) / glow_r) * glow_a * (d > r - 1))
    return mix(img, rgb(col), np.clip(r - d + 0.5, 0, 1))


def stars(img, rng, n, top_bias=1.6, col="#FFFFFF", max_row=GROUND - 40):
    for _ in range(n):
        x = rng.uniform(0, W)
        y = max_row * rng.uniform(0, 1) ** top_bias
        b = rng.uniform(0.35, 1.0)
        r = rng.uniform(0.6, 1.4) if rng.uniform() > 0.06 else rng.uniform(1.6, 2.4)
        d = np.hypot(COLS - x, ROWS - y)
        a = np.exp(-(d / r) ** 2) * b
        if r > 1.5:  # a few bright ones with a four-point glint
            a = np.maximum(a, b * 0.5 * np.exp(-np.abs(COLS - x) / 0.6 - np.abs(ROWS - y) / (r * 3)))
            a = np.maximum(a, b * 0.5 * np.exp(-np.abs(ROWS - y) / 0.6 - np.abs(COLS - x) / (r * 3)))
        sl = (slice(max(0, int(y) - 12), int(y) + 13), slice(max(0, int(x) - 12), int(x) + 13))
        img[sl] = mix(img[sl], rgb(col), a[sl])
    return img


def trees(img, rng, xs, base, col, trunk, size=(9, 15), rim=None, kind="round", rows_lit=None):
    """A line of cartoon trees standing on row `base`: round crowns on a
    trunk, or pines (stacked triangles)."""
    for x in xs:
        s = rng.uniform(*size)
        y0 = base + rng.uniform(-1.5, 1.5)
        if kind == "pine":
            m = np.zeros((H, W))
            for k in range(3):
                top = y0 - s * 2.4 + k * s * 0.55
                bot = y0 - s * 0.25 - (2 - k) * s * 0.42
                half = s * (0.45 + 0.22 * k)
                t = np.clip((ROWS - top) / max(1, bot - top), 0, 1)
                inside = (ROWS >= top) & (ROWS <= bot) & (np.abs(COLS - x) <= half * t)
                m = np.maximum(m, inside.astype(float))
            tr = (np.abs(COLS - x) < s * 0.09) & (ROWS > y0 - s * 0.5) & (ROWS < y0)
            img = mix(img, rgb(trunk), tr.astype(float))
            m = blur(m, 0.6)
            c = np.broadcast_to(rgb(col), (H, W, 3))
            if rim is not None:
                lit = np.clip((x - COLS) / (s * 0.5), 0, 1) * 0.0 + np.clip((COLS - x) / (s * 0.6), 0, 1)
                c = mix(c, rgb(rim), lit * 0.45)
            img = mix(img, c, m)
        else:
            tr = (np.abs(COLS - x) < s * 0.1) & (ROWS > y0 - s * 1.1) & (ROWS < y0)
            img = mix(img, rgb(trunk), tr.astype(float))
            m = np.zeros((H, W))
            hi = np.zeros((H, W))
            for k in range(4):
                px = x + rng.uniform(-0.45, 0.45) * s
                py = y0 - s * 1.55 + rng.uniform(-0.35, 0.3) * s
                r = s * rng.uniform(0.5, 0.72)
                d = np.hypot(COLS - px, ROWS - py)
                m = np.maximum(m, np.clip(r - d + 0.5, 0, 1))
                hi = np.maximum(hi, np.clip(1 - np.hypot(COLS - px + r * 0.3, ROWS - py + r * 0.35) / r, 0, 1))
            c = mix(np.broadcast_to(rgb(col), (H, W, 3)), rgb(rim or "#FFFFFF"), hi * 0.55)
            img = mix(img, c, blur(m, 0.6))
    return img


def ground(img, col, top_col, tex=None):
    t = np.clip((ROWS - GROUND) / (H - GROUND), 0, 1)
    c = rgb(top_col)[None, None, :] * (1 - t[..., None]) + rgb(col)[None, None, :] * t[..., None]
    c = np.broadcast_to(c, (H, W, 3))
    if tex is not None:
        c = c * (1 + tex[..., None])
    return mix(img, c, np.clip(ROWS - GROUND + 0.5, 0, 1))


def haze(img, col, a=0.35, height=60.0):
    t = np.exp(-np.clip(GROUND - ROWS, 0, None) / height) * (ROWS < GROUND + 2)
    return mix(img, rgb(col), t * a)


# ---------------------------------------------------------------- themes


def ember(rng):
    img = sky("#E98A4F", "#F6C892", 1.1)
    img = mix(img, rgb("#FFE6B0"), np.exp(-np.hypot((COLS - 610) / 260, (ROWS - 300) / 90)) * 0.7)
    img = disc(img, 610, 268, 30, "#FFF1C9", glow="#FFD48A", glow_r=40, glow_a=0.55)
    img = blobs(img, rng, [(150, 90, 150), (420, 60, 110), (820, 110, 170), (980, 50, 90), (300, 175, 120),
                          (720, 190, 140)], "#FFC7A3", "#D8736B", 0.95, light="#FFF0D6")
    far = 300 + 18 * noise1(rng, 3)
    img = ridge(img, far, "#C98A6B", rim="#F4B98B", haze="#F6C892", haze_a=0.45)
    mid = 322 + 14 * noise1(rng, 4)
    img = ridge(img, mid, "#9A5A3C", rim="#E59A63", haze="#F0B27A", haze_a=0.2)
    xs = np.sort(rng.uniform(0, W, 46))
    xs = xs[(xs < 455) | (xs > 575) | (rng.uniform(size=len(xs)) > 0.6)]
    for x in xs:
        col = rng.choice(["#C2402A", "#D9672B", "#E8A33A", "#B8352B", "#D98A2E"])
        img = trees(img, rng, [x], float(np.interp(x, np.arange(W), mid)) + 6, col, "#5A3424",
                    size=(8, 13), rim="#FFD9A0")
    img = haze(img, "#F6C892", 0.25, 30)
    tex = (noise2(rng, 40, 3) - 0.5) * 0.12
    img = ground(img, "#7E5A2E", "#A9783A", tex)
    for _ in range(60):  # leaves on the wind
        x, y = rng.uniform(0, W), rng.uniform(40, 330)
        col = rgb(rng.choice(["#E0592A", "#F2A23A", "#C9452C"]))
        a = rng.uniform(0, math.pi)
        d = (((COLS - x) * math.cos(a) + (ROWS - y) * math.sin(a)) / 2.6) ** 2 + \
            (((COLS - x) * -math.sin(a) + (ROWS - y) * math.cos(a)) / 1.4) ** 2
        img = mix(img, col, np.clip(1.2 - d, 0, 1) * 0.9)
    return img


def moonlit(rng):
    img = sky("#141C3D", "#3E4C86", 1.2)
    neb = noise2(rng, 6, 4)
    img = mix(img, rgb("#3B4F9A"), smooth((neb - 0.55) / 0.4) * 0.25 * (ROWS < 260))
    img = stars(img, rng, 420, col="#EAF0FF")
    cx, cy, r = 560, 95, 38
    img = disc(img, cx, cy, r, "#F4F1DE", glow="#9FB6FF", glow_r=55, glow_a=0.45)
    d = np.hypot(COLS - cx, ROWS - cy) < r
    for _ in range(9):  # craters
        a, rr = rng.uniform(0, 2 * math.pi), rng.uniform(0, r * 0.7)
        px, py, cr = cx + rr * math.cos(a), cy + rr * math.sin(a), rng.uniform(3, 8)
        cd = np.hypot(COLS - px, ROWS - py)
        img = mix(img, rgb("#D9D4BC"), (np.clip(cr - cd + 0.5, 0, 1) * d) * 0.8)
    img = blobs(img, rng, [(240, 150, 150), (850, 120, 180), (420, 210, 100)], "#4A5A92", "#28335E", 0.75,
                light="#8C9CD4")
    far = 296 + 20 * noise1(rng, 3)
    img = ridge(img, far, "#2E3B6E", rim="#6F86D0", haze="#3E4C86", haze_a=0.35)
    mid = 320 + 12 * noise1(rng, 5)
    img = ridge(img, mid, "#1D2650", rim="#5A71C2", haze="#28335E", haze_a=0.15)
    xs = np.sort(rng.uniform(0, W, 60))
    for x in xs:
        img = trees(img, rng, [x], float(np.interp(x, np.arange(W), mid)) + 7, "#121937", "#0D1229",
                    size=(8, 14), rim="#7E95E0", kind="pine")
    img = haze(img, "#3E4C86", 0.3, 25)
    for _ in range(40):  # fireflies over the meadow
        x, y = rng.uniform(0, W), rng.uniform(300, 345)
        dd = np.hypot(COLS - x, ROWS - y)
        img = mix(img, rgb("#E6F7A0"), np.exp(-(dd / 1.6) ** 2) * 0.9 + np.exp(-dd / 5) * 0.15)
    tex = (noise2(rng, 40, 3) - 0.5) * 0.1
    return ground(img, "#141B34", "#26305C", tex)


def volcano(rng):
    img = sky("#3A1612", "#B5462A", 1.0)
    img = mix(img, rgb("#FF8A3D"), np.exp(-np.hypot((COLS - 512) / 320, (ROWS - 330) / 70)) * 0.45)
    img = blobs(img, rng, [(140, 70, 180), (420, 40, 160), (900, 60, 200), (720, 120, 120), (260, 150, 110)],
                "#5A2A24", "#2A0F0C", 0.9, light="#C0583A")
    # the volcano: a broad cone, its crater just right of the gate's middle
    cx, top, base_w = 540, 150, 330
    t = np.abs(COLS[0] - cx) / base_w
    cone = top + (GROUND - top) * np.clip(t, 0, 1) ** 0.75 + 10 * noise1(rng, 8, 3) * t
    cone = np.where(np.abs(COLS[0] - cx) < 26, top + 6 + 3 * np.cos((COLS[0] - cx) / 26 * math.pi), cone)
    tex = (noise2(rng, 24, 4) - 0.5) * 0.25
    img = ridge(img, cone, "#3B2224", shade=0.35, rim="#E0663A", rim_w=4, tex=tex)
    # lava runs from the crater down the flanks
    for k in range(7):
        x0 = cx + rng.uniform(-18, 18)
        wob = noise1(rng, 6, 3)
        side = rng.choice([-1, 1])
        drift = side * rng.uniform(0.15, 0.6)
        for y in np.arange(top + 6, GROUND - rng.uniform(10, 90), 1.0):
            x = x0 + drift * (y - top) + 14 * wob[int(min(W - 1, max(0, y * 2.6)))]
            w = 1.2 + 2.2 * (1 - (y - top) / (GROUND - top))
            sl = (slice(int(y) - 1, int(y) + 2), slice(max(0, int(x - 9)), int(x + 10)))
            dd = np.abs(COLS[:, sl[1]] - x)
            a = np.clip(w - dd + 0.5, 0, 1)
            img[sl] = mix(img[sl], rgb("#FFB347"), a * 0.95)
            img[sl] = mix(img[sl], rgb("#FF5A1F"), np.exp(-dd / 5) * 0.25)
    img = mix(img, rgb("#FFC266"), np.exp(-np.hypot((COLS - cx) / 30, (ROWS - top - 4) / 10)) * 0.9)
    # the plume
    for i, (dx, dy, w) in enumerate([(0, -20, 60), (-15, -55, 90), (10, -95, 120), (-5, -130, 150)]):
        img = blobs(img, rng, [(cx + dx, top + dy, w)], "#4A3634", "#1E1212", 0.92 - i * 0.12, light="#B5583A",
                    soft=2.5)
    side = 318 + 16 * noise1(rng, 5)
    side = side + 26 * smooth(1 - np.abs(COLS[0] - cx) / 240)  # dips in front of the cone
    img = ridge(img, side, "#1E1214", rim="#C4492A", rim_w=2)
    img = haze(img, "#B5462A", 0.25, 30)
    for _ in range(120):  # embers in the air
        x, y = rng.uniform(0, W), rng.uniform(40, 340)
        dd = np.hypot(COLS - x, ROWS - y)
        img = mix(img, rgb("#FFB347"), np.exp(-(dd / 0.9) ** 2) * rng.uniform(0.4, 1))
    gtex = (noise2(rng, 50, 3) - 0.5) * 0.2
    img = ground(img, "#140C0C", "#2C1A18", gtex)
    cracks = noise2(rng, 30, 4)
    line = np.exp(-np.abs(cracks - 0.5) / 0.012) * (ROWS > GROUND + 3)
    return mix(img, rgb("#FF6A22"), line * 0.7)


def frost(rng):
    img = sky("#6F9BD6", "#DCE9F7", 1.2)
    img = blobs(img, rng, [(170, 80, 160), (520, 50, 120), (860, 90, 190), (340, 160, 110)], "#FFFFFF",
                "#B8CDE6", 0.9)
    tex = (noise2(rng, 30, 4) - 0.5) * 0.12

    def peaks(n, lo, hi, seed_off):
        xs = np.sort(rng.uniform(-60, W + 60, n))
        hs = rng.uniform(lo, hi, n)
        line = np.full(W, GROUND)
        for x, h in zip(xs, hs):
            w = h * rng.uniform(1.0, 1.5)
            line = np.minimum(line, GROUND - h + np.abs(COLS[0] - x) * h / w + 6 * noise1(rng, 12, 2))
        return line

    back = peaks(9, 160, 230, 0)
    back = np.minimum(back, GROUND - 205 + np.abs(COLS[0] - 512) * 0.95)  # the tall one in the gate
    img = ridge(img, back, "#8FA9CF", shade=0.15, rim="#FFFFFF", haze="#DCE9F7", haze_a=0.35, tex=tex)
    snow = (ROWS < back[None, :] + 34 + 14 * noise1(rng, 30, 3)[None, :]) & (ROWS >= back[None, :])
    lit = np.clip((COLS - 0) / W, 0, 1)
    img = mix(img, mix(np.broadcast_to(rgb("#F6FAFF"), (H, W, 3)), rgb("#C9D8EE"), lit * 0.0), snow * 0.92)
    mid = peaks(12, 60, 110, 1)
    img = ridge(img, mid, "#6C86B0", shade=0.2, rim="#EAF2FF", haze="#DCE9F7", haze_a=0.2, tex=tex)
    snow = (ROWS < mid[None, :] + 16 + 8 * noise1(rng, 40, 3)[None, :]) & (ROWS >= mid[None, :])
    img = mix(img, rgb("#EEF4FC"), snow * 0.9)
    near = 330 + 8 * noise1(rng, 6)
    img = ridge(img, near, "#E4EDF8", shade=0.1, rim="#FFFFFF")
    xs = np.sort(rng.uniform(0, W, 55))
    for x in xs:
        img = trees(img, rng, [x], float(np.interp(x, np.arange(W), near)) + 6, "#2F5A57", "#3A2A22",
                    size=(8, 15), rim="#FFFFFF", kind="pine")
    img = haze(img, "#DCE9F7", 0.3, 25)
    img = ground(img, "#C9D8EA", "#F2F7FD", (noise2(rng, 50, 3) - 0.5) * 0.06)
    for _ in range(260):  # falling snow
        x, y = rng.uniform(0, W), rng.uniform(0, H)
        dd = np.hypot(COLS - x, ROWS - y)
        img = mix(img, rgb("#FFFFFF"), np.exp(-(dd / rng.uniform(0.7, 1.4)) ** 2) * 0.85)
    return img


def canyon(rng):
    img = sky("#4D8FD1", "#F2C98E", 1.3)
    img = blobs(img, rng, [(200, 70, 130), (640, 45, 110), (900, 100, 150)], "#FFF6EA", "#E9B98E", 0.85)
    tex = (noise2(rng, 20, 4) - 0.5) * 0.18
    bands = 0.5 + 0.5 * np.sin(ROWS / 4.2 + 2.0 * noise2(rng, 8, 2) * math.pi)

    def mesas(n, lo, hi, col, rim, haze_a, centre=None):
        line = np.full(W, GROUND + 5)
        spots = list(rng.uniform(-40, W + 40, n))
        if centre is not None:
            spots.append(centre)
        for x in spots:
            w = rng.uniform(50, 140)
            h = rng.uniform(lo, hi) if x != centre else hi * 1.1
            slope = rng.uniform(0.9, 1.6)
            edge = np.abs(COLS[0] - x) - w / 2
            top = GROUND - h + 2.0 * noise1(rng, 60, 2)
            shape = np.where(edge < 0, top, top + edge * slope * h / 25)
            line = np.minimum(line, shape)
        img2 = ridge(np.zeros((H, W, 3)), line, col, shade=0.25, rim=rim, rim_w=2.5, tex=tex,
                     haze="#F2C98E", haze_a=haze_a)
        m = np.clip(ROWS - line[None, :] + 0.5, 0, 1)
        img2 = img2 * (1 - 0.12 * bands[..., None])
        return img2, m

    for n, lo, hi, col, rim, ha, cen in ((7, 90, 150, "#C9805A", "#F7C59A", 0.45, 520),
                                         (6, 50, 95, "#B4583A", "#F0A06A", 0.2, None),
                                         (5, 18, 40, "#94442E", "#E08A55", 0.05, None)):
        layer, m = mesas(n, lo, hi, col, rim, ha, cen)
        img = mix(img, layer, m)
    img = haze(img, "#F2C98E", 0.25, 30)
    for x in rng.uniform(0, W, 14):  # cacti
        s = rng.uniform(6, 11)
        body = (np.abs(COLS - x) < s * 0.22) & (ROWS > GROUND - s * 1.6) & (ROWS < GROUND + 2)
        arm = (np.abs(COLS - x - s * 0.45) < s * 0.16) & (ROWS > GROUND - s * 1.1) & (ROWS < GROUND - s * 0.55)
        arm2 = (np.abs(ROWS - GROUND + s * 0.6) < s * 0.14) & (COLS > x) & (COLS < x + s * 0.5)
        img = mix(img, rgb("#4E7A3A"), blur((body | arm | arm2).astype(float), 0.5))
    return ground(img, "#9C5A36", "#D08A55", (noise2(rng, 50, 3) - 0.5) * 0.14)


def starfall(rng):
    img = sky("#07061A", "#3A2370", 1.0)
    n1, n2 = noise2(rng, 5, 5), noise2(rng, 7, 5)
    band = np.exp(-((ROWS - (120 + 80 * (COLS - 512) / 512)) / 90) ** 2)
    img = mix(img, rgb("#7B3FC4"), smooth((n1 - 0.35) / 0.5) * band * 0.55)
    img = mix(img, rgb("#3FA9D8"), smooth((n2 - 0.6) / 0.35) * band * 0.35)
    img = mix(img, rgb("#FF7AC8"), smooth((n1 * n2 - 0.35) / 0.3) * band * 0.3)
    img = stars(img, rng, 700, top_bias=1.2, col="#F2E8FF")
    for _ in range(9):  # falling stars
        x0, y0 = rng.uniform(80, W - 80), rng.uniform(20, 200)
        ln = rng.uniform(40, 110)
        a = math.radians(rng.uniform(20, 40)) * rng.choice([-1, 1])
        dx, dy = math.sin(a), math.cos(a)
        u = ((COLS - x0) * dx + (ROWS - y0) * dy)
        v = np.abs((COLS - x0) * dy - (ROWS - y0) * dx)
        along = np.clip(u / ln, 0, 1) * (u >= 0) * (u <= ln)
        img = mix(img, rgb("#D9C8FF"), along ** 2 * np.exp(-(v / (0.6 + along)) ** 2))
        head = np.hypot(COLS - (x0 + dx * ln), ROWS - (y0 + dy * ln))
        img = mix(img, rgb("#FFFFFF"), np.exp(-(head / 2.0) ** 2) + np.exp(-head / 6) * 0.25)
    far = 312 + 14 * noise1(rng, 4)
    img = ridge(img, far, "#24164A", rim="#9C7BFF", haze="#3A2370", haze_a=0.3)
    # crystal spires: tall facetted shards, one pair framing the gate
    for x, h, w in [(470, 150, 16), (560, 120, 13), (515, 90, 10)] + \
                   [(rng.uniform(0, W), rng.uniform(40, 110), rng.uniform(7, 14)) for _ in range(9)]:
        base = float(np.interp(x, np.arange(W), far)) + 10
        t = np.clip((base - ROWS) / h, 0, 1)
        inside = (np.abs(COLS - x) < w * (1 - t) ** 0.7) & (ROWS < base) & (ROWS > base - h)
        face = np.where(COLS < x, 0.0, 1.0)
        col = mix(np.broadcast_to(rgb("#7F5BE8"), (H, W, 3)), rgb("#C9B6FF"), face * 0.6)
        col = mix(col, rgb("#FFFFFF"), np.exp(-np.abs(COLS - x) / 1.2) * 0.4)
        img = mix(img, rgb("#B08CFF"), np.exp(-np.hypot((COLS - x) / (w * 2), (ROWS - base + h * 0.5) / h)) * 0.25)
        img = mix(img, col, blur(inside.astype(float), 0.5))
    near = 330 + 8 * noise1(rng, 6)
    img = ridge(img, near, "#170E33", rim="#7E5CE0")
    img = haze(img, "#3A2370", 0.25, 25)
    return ground(img, "#0E0A22", "#1E1540", (noise2(rng, 50, 3) - 0.5) * 0.15)


THEMES = {"ember": ember, "moonlit": moonlit, "volcano": volcano, "frost": frost, "canyon": canyon,
          "starfall": starfall}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, default=OUT)
    parser.add_argument("--only", nargs="*")
    a = parser.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    for i, (name, paint) in enumerate(THEMES.items()):
        if a.only and name not in a.only:
            continue
        img = paint(np.random.default_rng(4100 + i))
        out = a.out / f"Backdrop{name.capitalize()}.png"
        Image.fromarray((np.clip(img, 0, 1) * 255).round().astype(np.uint8)).save(out)
        print(f"wrote {out}")


if __name__ == "__main__":
    main()
