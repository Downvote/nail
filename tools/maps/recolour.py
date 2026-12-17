"""A colour moved onto another, its light and dark and its other colours
kept: how a derived material's slab takes its own colour (derived.py) and
a 70-sheet variant its (tools/slabs/variants.py)."""

from __future__ import annotations

import numpy as np

from paint import hexc
from style import to_lab

GREY = 4.0  # a base this colourful (Lab chroma) or less has no hue to turn...
HUED = 16.0  # ...and one this colourful or more is turned whole


def _rgb(lab: np.ndarray) -> np.ndarray:
    from skimage.color import lab2rgb

    return np.clip(lab2rgb(lab.reshape(-1, 1, 3)).reshape(lab.shape), 0, 1)


def recolour(albedo: np.ndarray, color: str) -> np.ndarray:
    """albedo (K, 3) moved onto `color`, its variation kept."""
    lab = to_lab(albedo.reshape(-1, 1, 3)).reshape(-1, 3)
    want = to_lab(hexc(color).reshape(1, 1, 3)).reshape(3)
    return move(albedo, np.median(lab, axis=0), want)


def median_lab(albedo: np.ndarray) -> np.ndarray:
    """The median of albedo (..., 3) in Lab, one value a channel."""
    return np.median(to_lab(albedo.reshape(-1, 1, 3)).reshape(-1, 3), axis=0)


def move(albedo: np.ndarray, base: np.ndarray, want: np.ndarray) -> np.ndarray:
    """albedo (..., 3) moved the way that takes the Lab colour `base` (its
    median, or the median of the paint it was cut from) onto the Lab colour
    `want`, its variation kept: the same move for every map one paint was
    laid on, however much of it each shows."""
    lab = to_lab(albedo.reshape(-1, 1, 3)).reshape(-1, 3)
    L, a, b = lab.T
    L0, a0, b0 = (float(v) for v in base)
    Lt, at, bt = (float(v) for v in want)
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
