"""Slab recipes painted from the user's slab sheet (tools/slabs/sheet_cut.py).

Request: "Use these as new slab textures. Cut them out and refine them,
fixing imperfections or weird details. Use it as refence for future slab
matwerials too".

A material the sheet draws takes its own refined top. Every other material
(the 500 of tools/catalogue2.py) takes its base's top (derived.py names
each one's base), mirrored, shifted and zoomed by its name so no two look
alike, and recoloured to its own colour the way derived.py recolours
(its light and dark kept, its hues turned onto the new colour).

The image lies across the top by (x, z): its columns along the slab, its
rows from the back (-Z) to the front (+Z), as the sheet draws it. The
painter's unfold() carries the top's (x, z) on down the sides, so the
picture runs over the edges at the same size; past the top's edge it is
mirrored, so a side carries on what the edge shows.

The other maps come from the picture and from the material's old recipe:
  height     the picture's fine light and dark: its dark lines (grain, seams,
             cracks) sunk a little, its light bits raised;
  roughness, metalness   the old recipe's average, a little rougher and
             less metal down the dark lines;
  glow       only for a material whose old recipe glows: the picture's
             brightest bits, judged round or not by paint.round_glow as
             every glow is, in the old recipe's colour and strength (not
             on a 70-sheet top, whose glow is only as drawn).
"""

from __future__ import annotations

import sys
import zlib
from functools import lru_cache
from pathlib import Path

import cv2
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "slabs"))

import mend  # noqa: E402
import sheet70  # noqa: E402
import sheet_cut  # noqa: E402
import variants  # noqa: E402
from catalogue2 import ITEMS  # noqa: E402
from derived import recolour  # noqa: E402
from paint import Out  # noqa: E402

LENGTH, DEPTH = 7.92, 3.28  # the block's top (block.SIZE x, z)
RELIEF = 0.006  # studs: the height a line of full contrast is sunk or raised
GLOW_FROM = 0.72  # lightness (0..1) where the glow starts...
# "refine and add more detail to the slab textures so they are readable as
# that material": the material's own structure from its old recipe (grain
# and pores, speckle, seams and rivets, cracks, scratches, edge wear),
# what is finer than DETAIL px of it, laid over the picture as light and
# dark, relief, roughness and metal; the picture keeps its colours
DETAIL = 22.0  # px (sigma): the recipe's structure finer than this goes on the picture
DETAIL_LIGHT = 1.0  # how much of the recipe's light and dark it takes
DETAIL_COLOUR = 0.35  # and of its colour there (a rust pit's brown, a vein's tint)
DETAIL_RELIEF = 1.0  # and of its relief
SOFTEN = 2.0  # px: the picture's crisp contour bands softened a little under the detail
# paused by the user ("stop the slab texture work for now"): off, the slabs
# stay as uploaded; set True to paint the detail above
DETAIL_ON = False
GLOW_FULL = 0.9  # ...and where it is full

_BY_ID = {v: k for k, v in sheet_cut.match().items()}
_ITEMS = {it.id: it for it in ITEMS}


def drawn(name: str) -> bool:
    """Whether a sheet draws this material (the old one or the 70-sheet
    set), or the base it derives from, or it has a top made from the
    70-sheet set's (tools/slabs/variants.py)."""
    return (name in sheet70.drawn() or variants.planned(name) or name in _BY_ID
            or (name in _ITEMS and _ITEMS[name].base in _BY_ID))


def from70(name: str) -> bool:
    """Whether its top comes from the 70-sheet set: drawn there, or made
    from tops drawn there (tools/slabs/variants.py)."""
    return name in sheet70.drawn() or variants.planned(name)


@lru_cache(maxsize=8)
def _picture(k: int) -> tuple[np.ndarray, np.ndarray]:
    """Sheet slab k's refined top and its relief (-1..1: dark lines low)."""
    img = sheet_cut.top(k).astype(np.float32)
    L = img @ np.array([0.299, 0.587, 0.114], np.float32)
    hp = L - cv2.GaussianBlur(L, (0, 0), 9)
    return img, np.tanh(hp / 0.08).astype(np.float32)


@lru_cache(maxsize=8)
def _picture70(name: str) -> tuple[np.ndarray, np.ndarray]:
    """A material the 70-sheet set draws: its top (tools/slabs/sheet70.py:
    the swatch as drawn, fitted to the slab) as colour, and its relief
    (-1..1) from sheet70's height map, which the slab's normal map is
    baked from. (With sheet70.REFINE on, the colour has the painted light
    on its relief mostly taken out, since the normal map lights it.) A
    material with flaws mended (tools/slabs/mend.py) has its mended top,
    and the height taken from that, so a flaw is in neither."""
    if mend.has(name):
        img = mend.top(name)
        return img, (2.0 * sheet70.height(name, img) - 1.0).astype(np.float32)
    if name not in sheet70.drawn():
        # a variant: its top and height made from drawn ones'
        img = variants.top(name).astype(np.float32)
        return img, (2.0 * variants.height(name) - 1.0).astype(np.float32)
    img = sheet70.top(name).astype(np.float32)
    colour = sheet70.albedo(img) if sheet70.REFINE else img
    return colour, (2.0 * sheet70.height(name, img) - 1.0).astype(np.float32)


def _reflect(t: np.ndarray) -> np.ndarray:
    t = np.mod(t, 2.0)
    return np.where(t > 1.0, 2.0 - t, t)


def _sample(img: np.ndarray, u: np.ndarray, v: np.ndarray) -> np.ndarray:
    h, w = img.shape[:2]
    x = np.clip(_reflect(u) * (w - 1), 0, w - 1)
    y = np.clip(_reflect(v) * (h - 1), 0, h - 1)
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    x1, y1 = np.minimum(x0 + 1, w - 1), np.minimum(y0 + 1, h - 1)
    fx, fy = x - x0, y - y0
    if img.ndim == 3:
        fx, fy = fx[:, None], fy[:, None]
    return (img[y0, x0] * (1 - fx) * (1 - fy) + img[y0, x1] * fx * (1 - fy)
            + img[y1, x0] * (1 - fx) * fy + img[y1, x1] * fx * fy)


def _view(name: str, own: bool) -> tuple[bool, bool, float, float, float]:
    """(mirror x, mirror z, shift u, shift v, zoom) for a material: none for
    one the sheet draws itself, its own for one that borrows a top."""
    if own:
        return False, False, 0.0, 0.0, 1.0
    h = zlib.crc32(name.encode())
    return bool(h & 1), bool(h & 2), ((h >> 2) % 997) / 997 * 0.3, ((h >> 12) % 991) / 991 * 0.3, \
        0.72 + ((h >> 22) % 101) / 101 * 0.18


def _low(s, values: np.ndarray, sigma: float) -> np.ndarray:
    """values (K[, C]) blurred over the texture (sigma px), each chart's
    gutter first taking its nearest texel so charts do not bleed."""
    from paint import _fill

    img = _fill(s.image(values), s.near).astype(np.float32)
    return s.sample(cv2.GaussianBlur(img, (0, 0), sigma)).astype(np.float64)


def detail(s, o, albedo: np.ndarray, relief: np.ndarray):
    """The picture (albedo, relief) with the old recipe's (o) fine
    structure on it: (albedo, height, rough, metal)."""
    luma = np.array([0.299, 0.587, 0.114])
    if SOFTEN > 0:
        albedo = _low(s, albedo, SOFTEN)
    L = o.albedo @ luma
    Ll = _low(s, L, DETAIL)
    ratio = np.clip(L / np.maximum(Ll, 0.03), 0.35, 1.8) ** DETAIL_LIGHT
    tint = o.albedo / np.maximum(L, 0.03)[:, None] - _low(s, o.albedo, DETAIL) / np.maximum(Ll, 0.03)[:, None]
    out = albedo * ratio[:, None] * (1 + DETAIL_COLOUR * np.clip(tint, -0.6, 0.6))
    height = RELIEF * relief + DETAIL_RELIEF * (o.height - _low(s, o.height, DETAIL))
    rough = float(np.mean(o.rough)) + (o.rough - _low(s, o.rough, DETAIL))
    metal = float(np.mean(o.metal)) + (o.metal - _low(s, o.metal, DETAIL))
    return np.clip(out, 0, 1), height, rough, metal


def make(name: str, old):
    """The image recipe for `name`; `old` is its old (procedural) recipe."""
    new = from70(name)  # its own top from the 70-sheet set (drawn, or a variant)
    own = new or name in _BY_ID
    k = None if new else _BY_ID[name] if own else _BY_ID[_ITEMS[name].base]
    fx, fz, su, sv, zoom = _view(name, own)

    def paint(s, N):
        o = old(s, N)  # roughness, metal and glow as the material had them
        u = s.p[:, 0] / LENGTH + 0.5
        v = s.p[:, 2] / DEPTH + 0.5
        if fx:
            u = 1.0 - u
        if fz:
            v = 1.0 - v
        u, v = su + u * zoom, sv + v * zoom
        img, rel = _picture70(name) if new else _picture(k)
        albedo = _sample(img, u, v)
        relief = _sample(rel, u, v)
        if not own:
            albedo = recolour(albedo, _ITEMS[name].color)
        groove = np.clip(-relief, 0, 1)
        if DETAIL_ON:
            albedo, height, rough, metal = detail(s, o, albedo, relief)
        else:
            # the sheet70 height spans its material's DISPLACE studs
            amp = sheet70.displace(name) / 2 if new else RELIEF
            height, rough, metal = amp * relief, float(np.mean(o.rough)), float(np.mean(o.metal))
        rough = np.clip(rough + 0.12 * groove, 0.05, 1.0)
        metal = np.clip(metal * (1 - 0.4 * groove), 0.0, 1.0)
        emit = None
        # a 70-sheet top glows only as drawn ("leave the textures as is"):
        # no glow mask, so paint.round_glow neither darkens its colour nor
        # leaves round blobs of its glare (diamond's, opal's)
        if o.emit is not None and o.strength > 0 and not new:
            L = albedo @ np.array([0.299, 0.587, 0.114])
            emit = np.clip((L - GLOW_FROM) / (GLOW_FULL - GLOW_FROM), 0, 1)
        return Out(albedo, height, rough, metal, emit, o.tint, o.strength)

    return paint
