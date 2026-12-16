#!/usr/bin/env python3
"""The potions' texture atlas (request: "Make the potions look better, with
unique models for different types and actual texture"): painted here, soft
and low in contrast like the game's other textures, with no streaks, no hard
lines and nothing that repeats where it shows.

    python3 tools/shop/potion_atlas.py          # writes tools/shop/potion_atlas.png

1024 x 1024 px:

  rows 0-2   twelve 256 px material cells, each painted to wrap seamlessly
             both ways (a bottle's round surface wears one cell once round,
             so the wrap's seam can't show): cork, wax, twine, gold, iron,
             leather, wood, liquid, glass, gem, parchment, pale (feathers,
             porcelain). Liquid, wax, glass, gem and pale are near white, to
             be tinted by the meshes' corner colours; the rest are painted
             in their own colours.
  row 3      sixteen 128 px cells: one label per potion kind, its emblem
             painted on a parchment tag, a gold medal, an iron plate or an
             enamel disc (`KINDS`), then plain white (for highlights).

Every cell keeps a border of its own colours (PAD) so mipmaps don't bleed
between cells. tools/shop/potions.py maps faces into the cells with `uv`.

Needs numpy and Pillow.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
OUT = HERE / "potion_atlas.png"

SIZE = 1024
CELL = 256
PAD = 10  # px kept round every material cell
LABEL = 128
LABEL_PAD = 6

# material cells: name -> (column, row) of 256 px
CELLS = {
    "cork": (0, 0), "wax": (1, 0), "twine": (2, 0), "gold": (3, 0),
    "iron": (0, 1), "leather": (1, 1), "wood": (2, 1), "liquid": (3, 1),
    "glass": (0, 2), "gem": (1, 2), "parchment": (2, 2), "pale": (3, 2),
}

# Config.POTION_KINDS: id -> (colour, emblem, label style)
KINDS = {
    "luck": ("#5FD16B", "clover", "tag"),
    "power": ("#FF7A45", "hammer", "tag"),
    "reach": ("#5AA8FF", "chevrons", "tag"),
    "midas": ("#FFD34D", "coin", "medal"),
    "haste": ("#7FE8D8", "spark4", "tag"),
    "twin": ("#FFB347", "cubes", "tag"),
    "steady": ("#B6A6AA", "nail", "tag"),
    "overdrive": ("#FF4D6D", "spark4", "plate"),
    "sledge": ("#FF8A3A", "hammer", "plate"),
    "fortune": ("#FFE27A", "clover", "medal"),
    "instant": ("#FFFFFF", "nail", "plate"),
    "blessing": ("#FFE38A", "clover", "enamel"),
    "elixir": ("#FF8FD8", "star", "enamel"),
}
LABELS = list(KINDS) + ["blank", "spare", "white"]


def hexrgb(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


# ------------------------------------------------------------------ where things are


def cell_box(name: str) -> tuple[int, int, int, int]:
    """(x, y, size, pad) of a cell in atlas pixels, y from the top."""
    if name in CELLS:
        cx, cy = CELLS[name]
        return cx * CELL, cy * CELL, CELL, PAD
    i = LABELS.index(name)
    return (i % 8) * LABEL, 3 * CELL + (i // 8) * LABEL, LABEL, LABEL_PAD


def uv(name: str, u, v) -> np.ndarray:
    """Atlas UVs of (u, v) in 0..1 across cell `name`'s inside (v up), as
    the FBX wants them (v from the bottom of the image)."""
    x, y, s, pad = cell_box(name)
    inner = s - 2 * pad
    u, v = np.asarray(u, float), np.asarray(v, float)
    px = x + pad + u * inner
    py = y + pad + (1 - v) * inner
    return np.stack([px / SIZE, 1 - py / SIZE], axis=-1)


# ------------------------------------------------------------------ noise


def pnoise(n: int, rng: np.random.Generator, beta: float = 2.0, stretch=(1.0, 1.0), low: float = 1.0,
           angle: float = 0.0) -> np.ndarray:
    """Fractal noise that wraps both ways (n x n), mean 0, deviation 1:
    `beta` steeper is softer; `stretch` makes it longer one way, turned by
    `angle` degrees; frequencies under `low` are left out."""
    f = np.fft.fftfreq(n) * n
    fx, fy = np.meshgrid(f, f)
    a = np.radians(angle)
    gx = (fx * np.cos(a) + fy * np.sin(a)) * stretch[0]
    gy = (-fx * np.sin(a) + fy * np.cos(a)) * stretch[1]
    k = np.sqrt(gx ** 2 + gy ** 2)
    amp = np.where(k >= low, np.maximum(k, 1e-9) ** (-beta / 2), 0.0)
    spec = amp * (rng.standard_normal((n, n)) + 1j * rng.standard_normal((n, n)))
    img = np.real(np.fft.ifft2(spec))
    return (img - img.mean()) / (img.std() + 1e-12)


def spots(n: int, rng: np.random.Generator, count: int, r0: float, r1: float, stretch: float = 1.0) -> np.ndarray:
    """Soft round spots (0..1) scattered so they wrap both ways."""
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    out = np.zeros((n, n))
    for _ in range(count):
        cx, cy, r = rng.uniform(0, n), rng.uniform(0, n), rng.uniform(r0, r1)
        a = rng.uniform(0, np.pi)
        dx = (xx - cx + n / 2) % n - n / 2
        dy = (yy - cy + n / 2) % n - n / 2
        u = dx * np.cos(a) + dy * np.sin(a)
        w = -dx * np.sin(a) + dy * np.cos(a)
        d2 = (u / (r * stretch)) ** 2 + (w / r) ** 2
        out = np.maximum(out, np.exp(-d2 * 1.6) * rng.uniform(0.6, 1.0))
    return out


def tint(lum: np.ndarray, col) -> np.ndarray:
    return np.clip(lum[..., None] * np.asarray(col, float), 0, 1)


def soften(img: np.ndarray, k: int = 1) -> np.ndarray:
    """A small wrap-round box blur, k passes."""
    for _ in range(k):
        img = (img + np.roll(img, 1, 0) + np.roll(img, -1, 0) + np.roll(img, 1, 1) + np.roll(img, -1, 1)) / 5
    return img


# ------------------------------------------------------------------ material cells


def paint_cork(n, rng):
    base = np.array([0.79, 0.62, 0.44])
    lum = 1 + 0.035 * pnoise(n, rng, 3.2) + 0.03 * pnoise(n, rng, 1.6, low=8)
    lum -= 0.13 * spots(n, rng, 160, 1.0, 3.2, stretch=1.6)
    lum += 0.05 * spots(n, rng, 70, 0.8, 2.0)
    warm = 0.02 * pnoise(n, rng, 3.0)
    img = tint(lum, base)
    img[..., 0] += warm
    img[..., 2] -= warm
    return soften(np.clip(img, 0, 1))


def paint_wax(n, rng):
    lum = 0.93 + 0.035 * pnoise(n, rng, 3.4) + 0.015 * pnoise(n, rng, 1.8, low=6)
    lum += 0.03 * spots(n, rng, 30, 4, 12)
    return soften(tint(lum, [1.0, 0.98, 0.97]), 2)


def paint_twine(n, rng):
    base = np.array([0.82, 0.66, 0.44])
    fib = pnoise(n, rng, 2.2, stretch=(0.25, 1.0), angle=30, low=2)
    lum = 1 + 0.06 * fib + 0.04 * pnoise(n, rng, 3.0)
    return soften(np.clip(tint(lum, base), 0, 1))


def dents(n: int, rng: np.random.Generator, count: int, r0: float, r1: float) -> np.ndarray:
    """Soft hammer dents that wrap: each lit on its upper left and shaded
    on its lower right, so the surface reads as beaten metal."""
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    out = np.zeros((n, n))
    for _ in range(count):
        cx, cy, r = rng.uniform(0, n), rng.uniform(0, n), rng.uniform(r0, r1)
        dx = (xx - cx + n / 2) % n - n / 2
        dy = (yy - cy + n / 2) % n - n / 2
        g = np.exp(-(dx ** 2 + dy ** 2) / (r * r))
        out += g * (-(dx + dy) / r) * rng.uniform(0.6, 1.0)
    return out / max(np.abs(out).max(), 1e-9)


def metal(n, rng, base, hue):
    lum = 1 + 0.05 * pnoise(n, rng, 3.6) + 0.025 * pnoise(n, rng, 1.8, low=6)
    lum += 0.07 * dents(n, rng, 70, 7, 16)
    lum -= 0.05 * spots(n, rng, 30, 1.0, 2.6)
    lum += 0.05 * spots(n, rng, 30, 1.0, 2.5, stretch=1.8)
    img = tint(lum, base)
    shift = hue * pnoise(n, rng, 3.4)
    img[..., 0] += shift
    img[..., 1] += shift * 0.5
    return soften(np.clip(img, 0, 1), 2)


def paint_gold(n, rng):
    return metal(n, rng, [0.88, 0.68, 0.30], 0.015)


def paint_iron(n, rng):
    return metal(n, rng, [0.55, 0.57, 0.61], 0.01)


def paint_leather(n, rng):
    base = np.array([0.58, 0.38, 0.25])
    lum = 1 + 0.07 * pnoise(n, rng, 3.2) + 0.025 * pnoise(n, rng, 1.2, low=10)
    lum += 0.07 * spots(n, rng, 14, 8, 20)
    return soften(np.clip(tint(lum, base), 0, 1))


def paint_wood(n, rng):
    base = np.array([0.68, 0.48, 0.29])
    yy = np.mgrid[0:n, 0:n][0] / n
    warp = pnoise(n, rng, 3.4)
    grain = np.sin(2 * np.pi * (3 * yy + 0.35 * warp))
    lum = 1 + 0.045 * grain + 0.03 * pnoise(n, rng, 2.0, stretch=(0.15, 1.0), low=2) + 0.04 * pnoise(n, rng, 3.2)
    return soften(np.clip(tint(lum, base), 0, 1))


def paint_liquid(n, rng):
    swirl = pnoise(n, rng, 3.4)
    lum = 0.9 + 0.03 * swirl + 0.015 * pnoise(n, rng, 2.4, low=3)
    yy, xx = np.mgrid[0:n, 0:n].astype(float)
    for _ in range(46):
        cx, cy, r = rng.uniform(0, n), rng.uniform(0, n), rng.uniform(1.6, 7.0)
        dx = (xx - cx + n / 2) % n - n / 2
        dy = (yy - cy + n / 2) % n - n / 2
        d = np.sqrt(dx ** 2 + dy ** 2) / r
        rim = np.exp(-((d - 0.85) / 0.18) ** 2) * (d < 1.4)
        glint = np.exp(-(((dx + r * 0.35) ** 2 + (dy + r * 0.35) ** 2) / (r * 0.28) ** 2))
        lum += 0.07 * rim + 0.02 * (d < 0.85) + 0.09 * glint * (r > 2.4)
    return soften(tint(np.clip(lum, 0, 1), [1, 1, 1]))


def paint_glass(n, rng):
    lum = 0.97 + 0.015 * pnoise(n, rng, 3.4)
    lum += 0.025 * spots(n, rng, 25, 0.8, 1.8)
    return soften(tint(np.clip(lum, 0, 1), [1, 1, 1]), 2)


def paint_gem(n, rng):
    lum = 0.9 + 0.04 * pnoise(n, rng, 3.4) + 0.015 * pnoise(n, rng, 2.0, low=4)
    lum += 0.08 * spots(n, rng, 40, 1.0, 3.0)
    return soften(tint(np.clip(lum, 0, 1), [1, 1, 1]))


def paint_parchment(n, rng):
    base = np.array([0.93, 0.86, 0.70])
    lum = 1 + 0.045 * pnoise(n, rng, 3.2) + 0.02 * pnoise(n, rng, 1.6, low=8)
    lum -= 0.05 * spots(n, rng, 12, 4, 14)
    return soften(np.clip(tint(lum, base), 0, 1))


def paint_pale(n, rng):
    lum = 0.95 + 0.03 * pnoise(n, rng, 3.4) + 0.012 * pnoise(n, rng, 1.8, low=6)
    return soften(tint(np.clip(lum, 0, 1), [1.0, 0.985, 0.96]), 2)


PAINT = {
    "cork": paint_cork, "wax": paint_wax, "twine": paint_twine, "gold": paint_gold,
    "iron": paint_iron, "leather": paint_leather, "wood": paint_wood, "liquid": paint_liquid,
    "glass": paint_glass, "gem": paint_gem, "parchment": paint_parchment, "pale": paint_pale,
}


# ------------------------------------------------------------------ labels


def _rot(pts, deg, about=(0.0, 0.0)):
    a = np.radians(deg)
    p = np.asarray(pts, float) - about
    return p @ np.array([[np.cos(a), np.sin(a)], [-np.sin(a), np.cos(a)]]) + about


def _circle(cx, cy, r, k=40):
    t = np.linspace(0, 2 * np.pi, k, endpoint=False)
    return np.column_stack([cx + r * np.cos(t), cy + r * np.sin(t)])


def _rect(cx, cy, w, h, deg=0.0):
    p = np.array([[-w / 2, -h / 2], [w / 2, -h / 2], [w / 2, h / 2], [-w / 2, h / 2]])
    return _rot(p, deg) + [cx, cy]


def emblem(name: str) -> list[tuple[np.ndarray, float]]:
    """An emblem as filled shapes in -1..1 (y up), each with a tone (1 is
    the kind's colour, more lighter, less darker), drawn in order."""
    if name == "clover":
        out = []
        stem = [(0.05, -0.05), (0.16, -0.32), (0.34, -0.66), (0.44, -0.62), (0.26, -0.3), (0.14, -0.02)]
        out.append((np.array(stem), 0.8))
        for k in range(4):
            deg = 45 + 90 * k
            for side in (-1, 1):
                out.append((_rot(_circle(side * 0.17, 0.4, 0.21), deg), 1.0))
            out.append((_rot(np.array([[0, 0.02], [-0.36, 0.44], [0.36, 0.44]]), deg), 1.0))
        out.append((_circle(0, 0, 0.1), 0.85))
        return out
    if name == "hammer":
        top, bottom = np.array([-0.22, 0.3]), np.array([0.44, -0.62])
        d = (top - bottom) / np.linalg.norm(top - bottom)
        side = np.array([d[1], -d[0]])
        return [(_bar(bottom, top - d * 0.05, 0.2), 0.75),
                (_bar(top - side * 0.5, top + side * 0.46, 0.38), 1.0),
                (_bar(top - side * 0.5, top - side * 0.36, 0.44), 0.82)]
    if name == "crosshair":
        ring = [(_circle(0, 0, 0.66), 1.0), (_circle(0, 0, 0.5), -1.0)]
        ticks = [(_rect(0, 0.62, 0.14, 0.5), 1.0), (_rect(0, -0.62, 0.14, 0.5), 1.0),
                 (_rect(0.62, 0, 0.5, 0.14), 1.0), (_rect(-0.62, 0, 0.5, 0.14), 1.0)]
        return ring + ticks + [(_circle(0, 0, 0.12), 1.0)]
    if name == "coin":
        star = _star(4, 0.36, 0.12, 45)
        return [(_circle(0, 0, 0.74), 1.0), (_circle(0, 0, 0.6), 0.86), (star, 1.18)]
    if name == "spark4":
        return [(_star(4, 0.86, 0.24, 0), 1.0), (_star(4, 0.3, 0.09, 0) + [0.52, 0.5], 1.1)]
    if name == "cubes":
        out = []
        for cx, cy, s in ((-0.32, -0.22, 0.42), (0.32, 0.18, 0.42)):
            top = np.array([[0, 0.5], [0.87, 0.0], [0, -0.5], [-0.87, 0.0]]) * s + [cx, cy + s]
            left = np.array([[-0.87, 0.0], [0, -0.5], [0, -1.5], [-0.87, -1.0]]) * s + [cx, cy + s]
            right = np.array([[0.87, 0.0], [0, -0.5], [0, -1.5], [0.87, -1.0]]) * s + [cx, cy + s]
            out += [(left, 0.86), (right, 0.7), (top, 1.15)]
        return out
    if name == "nail":
        top, tip = np.array([-0.34, 0.66]), np.array([0.4, -0.76])
        d = (top - tip) / np.linalg.norm(top - tip)
        side = np.array([d[1], -d[0]])
        neck = tip + d * 0.3
        point = np.array([neck + side * 0.075, neck - side * 0.075, tip])
        return [(_bar(neck, top, 0.15), 0.9), (point, 0.9), (_bar(top - side * 0.26, top + side * 0.26, 0.12), 1.12)]
    if name == "star":
        return [(_star(5, 0.86, 0.38, 90), 1.0)]
    if name == "chevrons":
        # two chevrons pointing up, the upper one lighter: reaching further
        out = []
        for cy, tone in ((-0.36, 0.85), (0.2, 1.08)):
            out.append((np.array([[-0.7, cy - 0.16], [0.0, cy + 0.5], [0.7, cy - 0.16], [0.7, cy - 0.46],
                                  [0.0, cy + 0.14], [-0.7, cy - 0.46]]), tone))
        return out
    raise KeyError(name)


def _bar(p0, p1, w):
    """A rectangle from p0 to p1, w wide."""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    d = (p1 - p0) / np.linalg.norm(p1 - p0)
    n = np.array([-d[1], d[0]]) * w / 2
    return np.array([p0 - n, p0 + n, p1 + n, p1 - n])


def _star(k, r0, r1, deg):
    t = np.radians(deg) + np.arange(2 * k) * np.pi / k
    r = np.where(np.arange(2 * k) % 2 == 0, r0, r1)
    return np.column_stack([r * np.cos(t), r * np.sin(t)])


def _mask(shapes, n, scale=0.62, offset=(0.0, 0.0)):
    """Rasterise shapes (-1..1, y up) at n px: the union mask and a tone
    map, antialiased by drawing 4x larger."""
    from PIL import Image, ImageDraw

    big = n * 4
    union = Image.new("L", (big, big), 0)
    tone = Image.new("F", (big, big), 0.0)
    du, dt = ImageDraw.Draw(union), ImageDraw.Draw(tone)

    def px(p):
        q = (np.asarray(p) * scale + offset)
        return [(float((x + 1) / 2 * big), float((1 - y) / 2 * big)) for x, y in q]

    for poly, t in shapes:
        if t < 0:  # a hole
            du.polygon(px(poly), fill=0)
            dt.polygon(px(poly), fill=0.0)
        else:
            du.polygon(px(poly), fill=255)
            dt.polygon(px(poly), fill=float(t))
    m = np.asarray(union.resize((n, n), Image.LANCZOS), float) / 255
    t = np.asarray(tone.resize((n, n), Image.BILINEAR), float)
    t = np.where(m > 0.05, t / np.maximum(m, 0.05), 1.0)
    return np.clip(m, 0, 1), np.clip(t, 0.4, 1.4)


def _blur(a: np.ndarray, r: float) -> np.ndarray:
    from PIL import Image, ImageFilter

    img = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
    return np.asarray(img.filter(ImageFilter.GaussianBlur(r)), float) / 255


def _grow(a: np.ndarray, px: int) -> np.ndarray:
    from PIL import Image, ImageFilter

    img = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
    return np.asarray(img.filter(ImageFilter.MaxFilter(2 * px + 1)), float) / 255


def paint_label(kind: str, n: int, rng) -> np.ndarray:
    colour, mark, style = KINDS[kind]
    kc = hexrgb(colour)
    yy, xx = (np.mgrid[0:n, 0:n] + 0.5) / n * 2 - 1
    yy = -yy
    rad = np.sqrt(xx ** 2 + yy ** 2)
    noise = pnoise(n, rng, 3.0)
    shapes = emblem(mark)
    ink = np.array([0.30, 0.19, 0.13])
    if style == "tag":
        img = tint(1 + 0.04 * noise + 0.015 * pnoise(n, rng, 1.6, low=8), [0.93, 0.86, 0.70])
        edge = np.maximum(np.abs(xx), np.abs(yy))
        age = np.clip((edge - 0.72 + 0.06 * noise) / 0.28, 0, 1) ** 1.5
        img *= (1 - 0.2 * age)[..., None]
        border = np.exp(-((edge - 0.84) / 0.025) ** 2) * 0.45
        img = img * (1 - border[..., None]) + ink * border[..., None]
        body = np.clip(kc * 0.86 + 0.02, 0, 1) if kind != "instant" else np.array([0.72, 0.76, 0.82])
        m, t = _mask(shapes, n, 0.6)
        out = _grow(m, max(1, n // 40))
        fill = np.clip(body * t[..., None], 0, 1)
        img = img * (1 - out[..., None]) + ink * out[..., None]
        img = img * (1 - m[..., None]) + fill * m[..., None]
        return img
    if style in ("medal", "plate"):
        if style == "medal":
            base = np.array([0.88, 0.68, 0.30])
            light = 1 + 0.16 * (-xx * 0.6 + yy * 0.8) * 0.5 + 0.04 * noise
            img = tint(light, base)
            rim = np.clip(1 - np.abs(rad - 0.86) / 0.07, 0, 1)
            img = img * (1 + 0.16 * rim[..., None])
            groove = np.exp(-((rad - 0.77) / 0.018) ** 2) * 0.35
            img *= (1 - groove)[..., None]
            m, t = _mask(shapes, n, 0.56)
            shadow = np.roll(np.roll(_blur(m, n / 90), n // 64, 0), n // 64, 1)
            hi = np.roll(np.roll(_blur(m, n / 90), -n // 80, 0), -n // 80, 1)
            img *= (1 - 0.3 * np.clip(shadow - m, 0, 1))[..., None]
            img = img + 0.18 * np.clip(hi - m, 0, 1)[..., None]
            out = _grow(m, max(1, n // 48))
            img = img * (1 - 0.55 * out[..., None]) + np.array([0.36, 0.22, 0.08]) * 0.55 * out[..., None]
            enamel = {"midas": np.array([0.98, 0.84, 0.46]), "fortune": np.array([0.50, 0.76, 0.30])}
            fill = np.clip(enamel.get(kind, kc) * (1 + 0.14 * (t[..., None] - 1)), 0, 1)
            img = img * (1 - m[..., None]) + fill * m[..., None] * (1 + 0.04 * noise[..., None])
            return np.clip(img, 0, 1)
        base = np.array([0.53, 0.56, 0.61])
        light = 1 + 0.12 * (-xx * 0.6 + yy * 0.8) * 0.5 + 0.05 * noise
        img = tint(light, base)
        edge = np.maximum(np.abs(xx), np.abs(yy))
        bevel = np.clip((edge - 0.82) / 0.1, 0, 1)
        img = img * (1 + 0.14 * bevel[..., None] * np.sign(yy - xx)[..., None])
        for sx in (-1, 1):
            for sy in (-1, 1):
                d = np.sqrt((xx - sx * 0.7) ** 2 + (yy - sy * 0.7) ** 2)
                head = np.clip(1 - d / 0.075, 0, 1)
                img = img * (1 + 0.25 * head[..., None] * np.clip(0.5 - (xx - sx * 0.7) + (yy - sy * 0.7), 0, 1)[..., None])
                img *= (1 - 0.2 * np.exp(-((d - 0.08) / 0.02) ** 2))[..., None]
        body = np.clip(kc * 0.95, 0, 1) if kind != "instant" else np.array([0.93, 0.94, 0.96])
        m, t = _mask(shapes, n, 0.52)
        out = _grow(m, max(1, n // 40))
        img = img * (1 - out[..., None]) + np.array([0.22, 0.2, 0.2]) * out[..., None]
        img = img * (1 - m[..., None]) + np.clip(body * t[..., None], 0, 1) * m[..., None]
        return np.clip(img, 0, 1)
    if style == "enamel":
        gold = np.array([0.88, 0.68, 0.30])
        inner = np.clip(kc * (0.92 + 0.08 * yy[..., None]) * (1 + 0.03 * noise[..., None]), 0, 1)
        if kind == "blessing":
            inner = np.clip(np.array([0.96, 0.95, 0.92]) * (0.94 + 0.06 * yy[..., None]), 0, 1)
        ring = np.clip((rad - 0.7) / 0.04, 0, 1)
        goldc = tint(1 + 0.15 * (-xx * 0.6 + yy * 0.8) * 0.5 + 0.04 * noise, gold)
        img = inner * (1 - ring[..., None]) + goldc * ring[..., None]
        m, t = _mask(shapes, n, 0.5)
        out = _grow(m, max(1, n // 48))
        img = img * (1 - 0.5 * out[..., None]) + np.array([0.4, 0.26, 0.12]) * 0.5 * out[..., None]
        fill = np.clip(gold * (1.05 + 0.15 * (t[..., None] - 1)), 0, 1) * (1 + 0.04 * noise[..., None])
        img = img * (1 - m[..., None]) + fill * m[..., None]
        return np.clip(img, 0, 1)
    raise KeyError(style)


# ------------------------------------------------------------------ the atlas


def paint() -> np.ndarray:
    atlas = np.ones((SIZE, SIZE, 3))
    for i, name in enumerate(CELLS):
        rng = np.random.default_rng(100 + i)
        inner = CELL - 2 * PAD
        tile = PAINT[name](inner, rng)
        x, y, s, pad = cell_box(name)
        atlas[y:y + s, x:x + s] = np.pad(tile, ((pad, pad), (pad, pad), (0, 0)), mode="wrap")
    for i, name in enumerate(LABELS):
        x, y, s, pad = cell_box(name)
        inner = s - 2 * pad
        if name in KINDS:
            img = paint_label(name, inner, np.random.default_rng(200 + i))
        elif name == "white":
            img = np.ones((inner, inner, 3))
        else:
            img = paint_parchment(inner, np.random.default_rng(300 + i))
        atlas[y:y + s, x:x + s] = np.pad(img, ((pad, pad), (pad, pad), (0, 0)), mode="edge")
    return atlas


def main() -> None:
    from PIL import Image

    atlas = paint()
    Image.fromarray((np.clip(atlas, 0, 1) * 255 + 0.5).astype(np.uint8)).save(OUT)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    sys.exit(main())
