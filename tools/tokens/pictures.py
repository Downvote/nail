#!/usr/bin/env python3
"""The menu pictures of the tokens and the augments, on two sheets: the four
tokens and the twelve augments, and Christmas's one and three.

A token's picture is the token itself, lit from the upper left. An
augment's is a medallion struck in its tier's own metal: that token with
its emblem levelled out of the dish and the augment's symbol stood there
instead. The symbols are drawn here (SYMBOLS; Christmas's in snow.py), as
outlines given a bevelled height; nothing is generated.

    python3 tools/tokens/tokens.py            # first: the tokens
    python3 tools/tokens/pictures.py          # the sheets and a preview

Writes assets/maps/tokens/TokenPictures.png (SIDE by SIDE cells of CELL
pixels, in the order of ORDER), TokenPicturesSnow.png (one row, going on
from there) and tools/tokens/out/pictures.png.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).resolve().parent))
from tokens import GLB, MAPS, OUT, T, TOKENS, look_down, mended, pick, rounded, shape  # noqa: E402

CELL, SIDE = 256, 4
DISH = 0.70  # how far out the dish is flat, as a share of the token's radius
TIERS = {
    "Bronze": ("cushion", "tipjar", "longarm"),
    "Silver": ("headstart", "safetypin", "pouch"),
    "Gold": ("domino", "haymaker", "streak"),
    "Prismatic": ("secondlook", "ironwill", "destiny"),
}
ORDER = [f"token{t.lower()}" for t in TIERS] + [a for row in TIERS.values() for a in row]


# ---------------------------------------------------------------------------
# The symbols: `up` is drawn standing, `down` cut back into it. Coordinates
# are -1..1 across the dish, y downwards.
# ---------------------------------------------------------------------------
class Pen:
    def __init__(self) -> None:
        self.up = Image.new("L", (T, T), 0)
        self.down = Image.new("L", (T, T), 0)

    def _at(self, p) -> tuple[float, float]:
        k = T / 2 / 1.04 * DISH
        return T / 2 + p[0] * k, T / 2 + p[1] * k

    def _on(self, cut: bool):
        return ImageDraw.Draw(self.down if cut else self.up)

    def poly(self, pts, cut=False, fill=255) -> None:
        self._on(cut).polygon([self._at(p) for p in pts], fill=fill)

    def dot(self, x, y, rx, ry=None, cut=False, fill=255) -> None:
        ry = ry or rx
        a, b = self._at((x - rx, y - ry)), self._at((x + rx, y + ry))
        self._on(cut).ellipse([a, b], fill=fill)

    def box(self, x0, y0, x1, y1, r=0.0, cut=False, fill=255) -> None:
        a, b = self._at((x0, y0)), self._at((x1, y1))
        self._on(cut).rounded_rectangle([a, b], radius=(self._at((r, 0))[0] - T / 2), fill=fill)

    def line(self, pts, w, cut=False, fill=255) -> None:
        k = self._at((w, 0))[0] - T / 2
        q = [self._at(p) for p in pts]
        d = self._on(cut)
        d.line(q, fill=fill, width=int(round(k)), joint="curve")
        for x, y in (q[0], q[-1]):
            d.ellipse([x - k / 2, y - k / 2, x + k / 2, y + k / 2], fill=fill)


def turned(pts, deg, about=(0.0, 0.0)):
    c, s = np.cos(np.radians(deg)), np.sin(np.radians(deg))
    return [(about[0] + (x - about[0]) * c - (y - about[1]) * s,
             about[1] + (x - about[0]) * s + (y - about[1]) * c) for x, y in pts]


def arc(cx, cy, r, a0, a1, n=40, ry=None):
    a = np.radians(np.linspace(a0, a1, n))
    return [(cx + r * np.cos(t), cy + (ry or r) * np.sin(t)) for t in a]


def cushion(p: Pen) -> None:
    n = 40
    side = [(-0.62 + 1.24 * i / n, -0.62 + 0.13 * np.sin(np.pi * i / n)) for i in range(n)]
    pts = []
    for k in range(4):
        pts += turned(side, 90 * k)
    p.poly(pts)
    for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        p.dot(x * 0.655, y * 0.655, 0.10)
    p.dot(0, 0, 0.085, cut=True)
    for d in range(45, 360, 90):
        p.line(turned([(0.15, 0), (0.42, 0)], d), 0.055, cut=True)


def tipjar(p: Pen) -> None:
    p.box(-0.40, -0.40, 0.40, 0.74, 0.17)
    p.box(-0.34, -0.60, 0.34, -0.30, 0.05)
    p.line([(-0.36, -0.36), (0.36, -0.36)], 0.045, cut=True)
    for x, y in ((-0.17, 0.52), (0.17, 0.52), (0.0, 0.26)):
        p.dot(x, y, 0.155, cut=True)
        p.dot(x, y, 0.105, cut=True, fill=0)
    p.dot(0.0, -0.80, 0.155)
    p.dot(0.0, -0.80, 0.085, cut=True)


def longarm(p: Pen) -> None:
    # a grabber on lazy tongs, reaching up to the right
    n, step, w = 3, 0.36, 0.19
    for i in range(n):
        x = -0.82 + i * step
        p.line(turned([(x, -w), (x + step, w)], -45), 0.12)
        p.line(turned([(x, w), (x + step, -w)], -45), 0.12)
    e = -0.82 + n * step
    for s in (-1, 1):
        p.line(turned([(e, s * w), (e + 0.17, s * 0.36), (e + 0.42, s * 0.33), (e + 0.58, s * 0.10)], -45), 0.15)
    for i in range(n + 1):
        for s in (-1, 1):
            p.dot(*turned([(-0.82 + i * step, s * w)], -45)[0], 0.092)
    for i in range(n):
        p.dot(*turned([(-0.82 + (i + 0.5) * step, 0)], -45)[0], 0.04, cut=True)


def headstart(p: Pen) -> None:
    # a nail already part way into its slab
    p.box(-0.72, 0.20, 0.72, 0.66, 0.05)
    p.box(-0.105, -0.44, 0.105, 0.24)
    p.box(-0.32, -0.62, 0.32, -0.40, 0.06)
    p.poly([(-0.105, 0.26), (0.105, 0.26), (0.105, 0.42), (0, 0.58), (-0.105, 0.42)], cut=True)
    p.line([(-0.60, 0.32), (-0.24, 0.32)], 0.04, cut=True)
    p.line([(0.24, 0.32), (0.60, 0.32)], 0.04, cut=True)
    for s in (-1, 1):
        p.poly([(s * 0.44, -0.34), (s * 0.66, -0.34), (s * 0.66, -0.14), (s * 0.78, -0.14),
                (s * 0.55, 0.10), (s * 0.32, -0.14), (s * 0.44, -0.14)])


def safetypin(p: Pen) -> None:
    q = lambda pts: turned(pts, -38)  # noqa: E731
    p.line(q([(-0.54, 0.12), (0.52, 0.20)]), 0.115)
    p.line(q([(-0.60, -0.12), (0.10, -0.42), (0.40, -0.55)]), 0.095)  # its point, open
    p.poly(q([(0.40, -0.58), (0.62, -0.655), (0.40, -0.50)]))
    p.dot(*q([(-0.62, 0.0)])[0], 0.225)
    p.dot(*q([(-0.62, 0.0)])[0], 0.105, fill=0)
    cap = [(0.42, -0.14), (0.60, -0.17), (0.74, -0.06), (0.78, 0.10), (0.74, 0.27), (0.60, 0.37), (0.42, 0.34)]
    p.poly(q(cap))
    p.line(q([(0.55, -0.04), (0.55, 0.24)]), 0.055, cut=True)


def pouch(p: Pen) -> None:
    # a flask
    p.dot(0, 0.24, 0.50)
    p.box(-0.16, -0.58, 0.16, 0.0)
    p.box(-0.26, -0.64, 0.26, -0.47, 0.05)
    p.box(-0.12, -0.88, 0.12, -0.66, 0.04)
    wave = [(-0.37 + 0.74 * i / 30, 0.17 + 0.045 * np.sin(i / 30 * 2 * np.pi)) for i in range(31)]
    p.poly(wave + arc(0, 0.24, 0.38, 0, 180), cut=True)
    for x, y, r in ((-0.10, 0.36, 0.075), (0.13, 0.27, 0.05), (0.08, 0.47, 0.055)):
        p.dot(x, y, r, cut=True, fill=0)


def domino(p: Pen) -> None:
    for dx, deg, pips in ((-0.30, 0, ((0, -0.29), (-0.11, 0.17), (0.11, 0.41))),
                          (0.31, 24, ((-0.11, -0.41), (0.11, -0.17), (-0.11, 0.17), (0.11, 0.41)))):
        about = (dx, 0.02)
        body = [(dx - 0.25, -0.60), (dx + 0.25, -0.60), (dx + 0.25, 0.64), (dx - 0.25, 0.64)]
        p.poly(turned(body, deg, about))
        p.line(turned([(dx - 0.17, 0.02), (dx + 0.17, 0.02)], deg, about), 0.045, cut=True)
        for x, y in pips:
            p.dot(*turned([(dx + x, y)], deg, about)[0], 0.062, cut=True)


def haymaker(p: Pen) -> None:
    # a sledge coming down, and the blow it lands
    q = lambda pts: turned(pts, 38, (0.0, 0.0))  # noqa: E731
    p.poly(q([(-0.075, -0.30), (0.075, -0.30), (0.09, -0.95), (-0.09, -0.95)]))
    p.poly(q([(-0.40, -0.30), (0.40, -0.30), (0.40, 0.10), (-0.40, 0.10)]))
    for s in (-1, 1):
        p.poly(q([(s * 0.36, -0.36), (s * 0.54, -0.36), (s * 0.54, 0.16), (s * 0.36, 0.16)]))
        p.line(q([(s * 0.345, -0.27), (s * 0.345, 0.07)]), 0.04, cut=True)
    for d, far in ((62, 0.86), (92, 0.92), (122, 0.94), (152, 0.92), (182, 0.86)):
        p.line(turned([(0.60, 0), (far, 0)], d + 6), 0.085)


def streak(p: Pen) -> None:
    # a four-leaf clover
    for d in (45, 135, 225, 315):
        for s in (-1, 1):
            p.dot(*turned([(0.50, s * 0.165)], d)[0], 0.225)
        p.poly(turned([(0.03, 0), (0.335, 0.32), (0.56, 0.0), (0.335, -0.32)], d))
    for d in (0, 90, 180, 270):
        p.line(turned([(0.12, 0), (0.95, 0)], d), 0.075, fill=0)
    for d in (45, 135, 225, 315):
        p.line(turned([(0.15, 0), (0.46, 0)], d), 0.045, cut=True)
    p.line([(0.0, 0.0), (0.03, 0.42), (0.20, 0.86)], 0.10)


def secondlook(p: Pen) -> None:
    lid = arc(0, 0.62, 1.0, 218, 322, 50)
    low = arc(0, -0.61, 1.0, 38, 142, 50)
    p.poly(lid + low)
    inner = [(x * 0.80, y * 0.70) for x, y in lid + low]
    p.poly(inner, cut=True)
    p.dot(0, 0, 0.275, cut=True, fill=0)
    p.dot(0, 0, 0.125, cut=True)
    for x, y0, y1 in ((-0.42, -0.50, -0.66), (0.0, -0.56, -0.76), (0.42, -0.50, -0.66)):
        p.line([(x, y0), (x * 1.22, y1)], 0.085)


def ironwill(p: Pen) -> None:
    def shield(k):
        half = [(0, -0.72), (0.30, -0.60), (0.58, -0.56), (0.58, -0.05), (0.50, 0.28), (0.30, 0.55), (0, 0.76)]
        return [(x * k, y * k) for x, y in half] + [(-x * k, y * k) for x, y in half[::-1]]
    p.poly(shield(1.0))
    p.poly(shield(0.80), cut=True)
    # an upright nail on it
    p.box(-0.22, -0.38, 0.22, -0.22, 0.04, cut=True, fill=0)
    p.poly([(-0.075, -0.24), (0.075, -0.24), (0.075, 0.26), (0, 0.44), (-0.075, 0.26)], cut=True, fill=0)


def destiny(p: Pen) -> None:
    # an hourglass
    for y in (-0.66, 0.66):
        p.box(-0.46, y - 0.095, 0.46, y + 0.095, 0.05)
    glass = [(-0.36, -0.58), (0.36, -0.58), (0.36, -0.42), (0.06, 0.0), (0.36, 0.42), (0.36, 0.58),
             (-0.36, 0.58), (-0.36, 0.42), (-0.06, 0.0), (-0.36, -0.42)]
    p.poly(glass)
    p.poly([(-0.20, -0.36), (0.20, -0.36), (0.0, -0.09)], cut=True)
    p.poly([(-0.26, 0.50), (0.26, 0.50), (0.20, 0.40), (0.0, 0.26), (-0.20, 0.40)], cut=True)
    p.line([(0, -0.02), (0, 0.22)], 0.03, cut=True)


SYMBOLS = {k: globals()[k] for row in TIERS.values() for k in row}


# ---------------------------------------------------------------------------
# Striking and lighting
# ---------------------------------------------------------------------------
def slopes(h: np.ndarray, k: float) -> np.ndarray:
    gy, gx = np.gradient(h)
    n = np.stack([-gx * k, gy * k, np.ones_like(h)], -1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True)


def levelled(m: dict, h: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The token's paint and slopes with the emblem gone from its dish."""
    r = m["r"]
    dish = r < DISH
    floor = np.median(h[(r > 0.5) & (r < 0.66)])
    raised = ndimage.binary_dilation((np.abs(h - floor) > 0.006) & (r < DISH * 0.96), iterations=16)
    # the emblem's own drawn edges reach further than its height does
    raised |= r < 0.52
    good = dish & ~raised
    # what is left of the dish, spread over the middle: near things first,
    # and from further off where nothing is near
    smooth = np.zeros_like(m["color"])
    have = np.zeros_like(r)
    for sigma, much in ((42, 1.0), (110, 0.02)):
        have += much * cv2.GaussianBlur(good.astype(np.float32), (0, 0), sigma)
        smooth += much * cv2.GaussianBlur((m["color"] * good[..., None]).astype(np.float32), (0, 0), sigma)
    smooth = smooth / np.maximum(have, 1e-7)[..., None]
    # the bare dish's own grain, carried in from the ring that is left
    ang = np.arctan2(*np.meshgrid(np.arange(T) - T / 2 + 0.5, np.arange(T) - T / 2 + 0.5, indexing="ij"))
    ring = 0.53 + 0.13 * np.clip(r / 0.52, 0, 1)
    px = ring * T / 2 / 1.04
    mx, my = (T / 2 + np.cos(ang) * px).astype(np.float32), (T / 2 + np.sin(ang) * px).astype(np.float32)
    fine = m["color"] - cv2.GaussianBlur(m["color"].astype(np.float32), (0, 0), 14)
    grain = cv2.remap(fine.astype(np.float32), mx, my, cv2.INTER_LINEAR)
    grain *= np.clip(r / 0.35, 0.15, 1)[..., None] * 0.6
    k = ndimage.gaussian_filter((raised & dish).astype(np.float32), 6)[..., None]
    paint = m["color"] * (1 - k) + np.clip(smooth + grain, 0, 1) * k
    n = np.stack([m["normal"][..., 0], -m["normal"][..., 2], m["normal"][..., 1]], -1)
    n = n * (1 - k) + np.array([0, 0, 1.0]) * k
    return paint, n / np.linalg.norm(n, axis=-1, keepdims=True), r


def struck(m: dict, paint: np.ndarray, n: np.ndarray, symbol) -> tuple[np.ndarray, np.ndarray]:
    pen = Pen()
    symbol(pen)
    up = np.asarray(pen.up) > 127
    down = (np.asarray(pen.down) > 127) & up
    out = ndimage.distance_transform_edt(up)
    cut = ndimage.distance_transform_edt(down)
    h = np.minimum(out / 15, 1) ** 0.7 * 26 - np.minimum(cut / 8, 1) ** 0.8 * 13
    h = ndimage.gaussian_filter(h, 1.4)
    s = slopes(h, 0.55)
    on = ndimage.gaussian_filter(up.astype(np.float32), 1.1)
    # the metal the rim is made of, its grain with it
    rim = (m["r"] > 0.80) & (m["r"] < 0.90)
    metal = np.median(m["color"][rim], 0)
    if metal.mean() < 0.4:  # bronze is dark: its symbols stand out as its worn edges do
        metal = np.clip(metal * 1.55 + 0.03, 0, 1)
    fine = paint - cv2.GaussianBlur(paint.astype(np.float32), (0, 0), 14)
    body = np.clip(metal * 1.06 + fine * 0.5, 0, 1)
    lip = np.exp(-((out - 7) / 5.0) ** 2) * up + np.exp(-((ndimage.distance_transform_edt(~down) - 4) / 3.5) ** 2) * (up & ~down) * 0.7
    lip = ndimage.gaussian_filter(np.clip(lip, 0, 1), 0.8)[..., None] * 0.55
    body = body * (1 - lip) + np.clip(metal * 0.55 + 0.52, 0, 1) * lip
    inner = ndimage.gaussian_filter(down.astype(np.float32), 1.5)[..., None]
    body = body * (1 - 0.52 * inner)
    # its shadow on the dish, down to the right, and the dark line at its foot
    fall = ndimage.gaussian_filter(np.roll(up.astype(np.float32), (14, 9), (0, 1)), 9)
    foot = np.exp(-ndimage.distance_transform_edt(~up) / 7.0)
    shade = np.clip(1 - 0.50 * fall - 0.38 * foot, 0.25, 1)[..., None]
    c = paint * shade * (1 - on[..., None]) + body * on[..., None]
    nn = n * (1 - on[..., None]) + s * on[..., None]
    return c, nn / np.linalg.norm(nn, axis=-1, keepdims=True)


def coin(color: np.ndarray, n: np.ndarray, m: dict) -> Image.Image:
    """A coin facing you, tipped back a little: its face lit from the upper
    left, its edge showing below. A CELL-pixel picture with nothing round it."""
    sun = np.array([-0.42, 0.62, 0.66])
    sun /= np.linalg.norm(sun)
    half = sun + (0, 0, 1)
    half /= np.linalg.norm(half)
    lit = 0.60 + 0.62 * np.clip(n @ sun, 0, 1)
    gloss = np.clip(n @ half, 0, 1) ** 26 * 0.20
    face = np.clip(color * lit[..., None] * 1.04 + gloss[..., None], 0, 1)
    S, tip, thick = 1024, 0.95, 62
    big = np.zeros((S, S, 4), np.float32)
    k = (S - 56) / (T / 1.04)  # the token's own width across the picture
    top = (S - (T / 1.04 * k * tip + thick)) / 2
    M = np.float32([[k, 0, S / 2 - T / 2 * k], [0, k * tip, top + (T / 1.04 * k * tip) / 2 - T / 2 * k * tip]])
    alpha = np.clip((1.0 - m["r"]) * T / 2 / 1.04 + 0.5, 0, 1).astype(np.float32)
    edge_ring = np.clip((m["r"] - 0.93) / 0.05, 0, 1)
    side = np.median(color[(m["r"] > 0.86) & (m["r"] < 0.95)], 0)
    disc = cv2.warpAffine(alpha, M, (S, S), flags=cv2.INTER_AREA)
    # the edge: the same outline pushed down, darker lower and at its ends
    xs = np.abs(np.arange(S) - S / 2) / (S / 2)
    for d in range(thick, 0, -1):
        a = np.roll(disc, d, 0)[..., None]
        t = d / thick
        tone = (0.80 - 0.34 * t) * (1 - 0.35 * xs[None, :, None] ** 3)
        if t < 0.12 or t > 0.93:
            tone = tone * 1.22  # worn light along both its rims
        col = np.broadcast_to(np.clip(side * tone, 0, 1), (S, S, 3))
        # the notches round the edge, as on the token
        big[..., :3] = big[..., :3] * (1 - a) + col * a
        big[..., 3:] = np.maximum(big[..., 3:], a)
    f = cv2.warpAffine((face * (1 - 0.10 * edge_ring[..., None])).astype(np.float32), M, (S, S), flags=cv2.INTER_AREA,
                       borderMode=cv2.BORDER_REPLICATE)
    a = disc[..., None]
    big[..., :3] = big[..., :3] * (1 - a) + f * a
    big[..., 3:] = np.maximum(big[..., 3:], a)
    # shrunk with its colour weighted by its cover, so no dark fringe
    pm = big.copy()
    pm[..., :3] *= pm[..., 3:]
    small = cv2.resize(pm, (CELL, CELL), interpolation=cv2.INTER_AREA)
    rgb = small[..., :3] / np.maximum(small[..., 3:], 1e-4)
    bleed = cv2.resize(big[..., :3], (CELL, CELL), interpolation=cv2.INTER_AREA)
    rgb = np.where(small[..., 3:] > 0.02, rgb, np.where(bleed.sum(-1, keepdims=True) > 0, bleed, side))
    out = np.concatenate([np.clip(rgb, 0, 1), small[..., 3:]], -1)
    return Image.fromarray((out * 255 + 0.5).astype(np.uint8), "RGBA")


def main() -> None:
    import snow
    import trimesh

    mesh = trimesh.load(GLB, force="mesh", process=False)
    mat = mesh.visual.material
    grab = lambda tex: np.asarray(tex.convert("RGB"), np.float32) / 255  # noqa: E731
    mr = grab(mat.metallicRoughnessTexture)
    maps = {"color": grab(mat.baseColorTexture), "normal": grab(mat.normalTexture) * 2 - 1,
            "rough": mr[..., 1], "metal": mr[..., 2]}
    cells: dict[str, Image.Image] = {}
    for tier, augments in TIERS.items():
        m = mended(rounded(look_down(mesh, pick(mesh, *TOKENS[tier]), maps)))
        h = shape(m)
        n = np.stack([m["normal"][..., 0], -m["normal"][..., 2], m["normal"][..., 1]], -1)
        cells[f"token{tier.lower()}"] = coin(m["color"], n, m)
        paint, flat, _ = levelled(m, h)
        for a in augments:
            cells[a] = coin(*struck(m, paint, flat, SYMBOLS[a]), m)
        if tier == "Gold":  # Christmas's, on the gold token's top turned to ice
            ice = snow.bare(m)
            flat = np.stack([ice["normal"][..., 0], -ice["normal"][..., 2], ice["normal"][..., 1]], -1)
            for a, symbol in snow.SYMBOLS.items():
                cells[a] = coin(*struck(ice, ice["color"], flat, symbol), ice)
            m = snow.top(m)
            n = np.stack([m["normal"][..., 0], -m["normal"][..., 2], m["normal"][..., 1]], -1)
            cells["tokensnow"] = coin(m["color"], n, m)
    order = ORDER + ["tokensnow", *snow.SYMBOLS]
    whole = Image.new("RGBA", (CELL * SIDE, CELL * (SIDE + 1)), (0, 0, 0, 0))
    for i, key in enumerate(order):
        whole.paste(cells[key], (i % SIDE * CELL, i // SIDE * CELL))
    whole.crop((0, 0, CELL * SIDE, CELL * SIDE)).save(MAPS / "TokenPictures.png")
    whole.crop((0, CELL * SIDE, CELL * SIDE, CELL * (SIDE + 1))).save(MAPS / "TokenPicturesSnow.png")
    look = Image.new("RGBA", whole.size, (38, 27, 22, 255))
    look.alpha_composite(whole)
    look.convert("RGB").save(OUT / "pictures.png")
    (OUT / "pictures.json").write_text(json.dumps({"cell": CELL, "side": SIDE, "order": order}, indent=1) + "\n")
    print(f"{len(cells)} pictures")


if __name__ == "__main__":
    main()
