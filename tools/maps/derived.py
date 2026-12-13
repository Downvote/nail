"""Slab recipes for the 500 materials added after the first 200
(tools/catalogue2.py).

Each is an existing material's recipe (its `base`: grain, strata, facets,
scales...) painted again under the new material's name, so its noise is
seeded afresh (paint_slabs.py seeds a recipe's noise from the name it
paints) and the pattern is its own, then recoloured to the new material's
colour: its light and dark kept (scaled to the new colour's lightness),
its hues turned and stretched so the base's own colour lands on the new
one and its other colours keep their places around it. Its glow (round
bits only, as every recipe's) is shown in the new `accent`, the paint
under it leaning that way; a material without an accent does not glow.
The height, roughness and metal are the base's.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from catalogue2 import ITEMS  # noqa: E402
from materials import RECIPES  # noqa: E402
from paint import Out, hexc  # noqa: E402
from style import to_lab  # noqa: E402

GREY = 4.0  # a base this colourful (Lab chroma) or less has no hue to turn...
HUED = 16.0  # ...and one this colourful or more is turned whole


def _rgb(lab: np.ndarray) -> np.ndarray:
    from skimage.color import lab2rgb

    return np.clip(lab2rgb(lab.reshape(-1, 1, 3)).reshape(lab.shape), 0, 1)


def recolour(albedo: np.ndarray, color: str) -> np.ndarray:
    """albedo (K, 3) moved onto `color`, its variation kept."""
    lab = to_lab(albedo.reshape(-1, 1, 3)).reshape(-1, 3)
    want = to_lab(hexc(color).reshape(1, 1, 3)).reshape(3)
    L, a, b = lab.T
    L0, a0, b0 = np.median(L), np.median(a), np.median(b)
    Lt, at, bt = want
    # lightness: about the new colour, the base's contrast a little
    # stronger or softer as the new colour is lighter or darker
    s = float(np.clip(np.sqrt(max(Lt, 1.0) / max(L0, 1.0)), 0.6, 1.3))
    L2 = np.clip(Lt + (L - L0) * s, 2.0, 98.0)
    # hue: the whole (a, b) plane turned and stretched so (a0, b0) lands on
    # (at, bt)...
    c0, ct = np.hypot(a0, b0), np.hypot(at, bt)
    turn = np.arctan2(bt, at) - np.arctan2(b0, a0)
    k = float(np.clip(ct / max(c0, 1e-3), 0.0, 2.5))
    cos, sin = np.cos(turn), np.sin(turn)
    ar = (a * cos - b * sin) * k
    br = (a * sin + b * cos) * k
    # ...or, for a grey base, its colour shifts moved onto the new colour
    am = at + (a - a0)
    bm = bt + (b - b0)
    w = float(np.clip((c0 - GREY) / (HUED - GREY), 0, 1))
    out = np.column_stack([L2, w * ar + (1 - w) * am, w * br + (1 - w) * bm])
    return _rgb(out).reshape(albedo.shape)


def make(item):
    base = RECIPES[item.base]
    accent = hexc(item.accent) if item.accent else None

    def paint(s, N):
        o = base(s, N)
        albedo = recolour(o.albedo, item.color)
        if accent is None or o.emit is None:
            return Out(albedo, o.height, o.rough, o.metal)
        glow = np.clip(o.emit * 1.5, 0, 1)[:, None]
        light = np.clip(accent * 0.55 + 0.45, 0, 1)
        albedo = albedo * (1 - 0.6 * glow) + light * (0.6 * glow)
        return Out(albedo, o.height, o.rough, o.metal, o.emit, tuple(float(v) for v in accent),
                   o.strength if o.strength > 0 else 1.2)

    return paint


for _item in ITEMS:
    RECIPES[_item.id] = make(_item)
