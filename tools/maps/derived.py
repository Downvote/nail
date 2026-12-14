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
from recolour import GREY, HUED, recolour  # noqa: E402,F401  (moved; sheetpaint imports it from here)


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
