#!/usr/bin/env python3
"""Fine detail for a slab's top at its full size (request: "The material on
the hammer looks low resolution").

Every top is drawn from a swatch cut from the reference sheets, about
190 px deep, and enlarged to the top's 400 (sheet70.DEPTH_PX), then framed
a little closer by a material's view: one pixel drawn is about SCALE
pixels on the slab, so the finest detail a top has is SCALE pixels across
and up close (a hammer's head) it reads soft. Nothing finer was ever drawn,
so it is made from the top itself: its own finest grain, as it was before
it was enlarged (the top shrunk by SCALE, what is finer than SIGMA there),
laid at full size in random patches (flipped, never turned, so a wood's
grain keeps its way), each patch faded in and out so the grain is equally
strong everywhere and no patch's square shows. It is laid on the top's
light (not its colour) and on its relief with the same patches, so the
normal map has the same grain as the colour, at STRENGTH of the top's own
detail just coarser than it.
"""

from __future__ import annotations

import cv2
import numpy as np

SCALE = 2.3  # slab pixels to one drawn pixel
SIGMA = 1.0  # of the shrunk top, px: what is finer than this is its grain
PATCH = 40  # px of the shrunk top
# of the top's own detail at SCALE px: its light (0.8 drew faint webs of
# fine lines on granite and emerald), its relief (which the light shows as
# a rough surface, not as lines)
STRENGTH = 0.5
RELIEF = 0.6  # (0.8 left faint dashes on sandstone)
POLISHED = 0.4  # a gem's share of both (polished: its surface is smooth)
LIMIT = 1.0  # of the grain's spread: its strongest marks held to about this


def _band(a: np.ndarray, H: int, W: int, scale: float) -> np.ndarray:
    small = cv2.resize(a, (max(8, int(W / scale)), max(8, int(H / scale))), interpolation=cv2.INTER_AREA)
    band = small - cv2.GaussianBlur(small, (0, 0), SIGMA)
    # its strongest marks are the edges of the top's bigger shapes (a dune's
    # ridge, a vein's side), which laid elsewhere would be stray short
    # lines: softly held to LIMIT of its spread, so only the even grain goes
    s = LIMIT * max(float(band.std()), 1e-6)
    return s * np.tanh(band / s)


def detail(top: np.ndarray, height: np.ndarray, seed: int, polished: bool = False,
           scale: float = SCALE) -> tuple[np.ndarray, np.ndarray]:
    """(top, height) with the grain laid on; top (H, W, 3) 0..1, height
    (H, W) in any range, the same size; less of it if `polished`; `scale`
    slab pixels to a drawn one (less once zoomed out, zoomout.py)."""
    if scale <= 1.05:
        return top, height
    top = top.astype(np.float32)
    height = height.astype(np.float32)
    H, W = height.shape
    light = top.mean(axis=2)
    bands = np.stack([_band(light, H, W, scale), _band(height, H, W, scale)], -1)
    sh, sw = bands.shape[:2]
    p = min(PATCH, sh - 1, sw - 1)
    step = p // 2
    edge = np.sin(np.pi * (np.arange(p) + 0.5) / p).astype(np.float32)
    window = np.outer(edge, edge)[..., None]  # squares sum to 1 at half overlap
    rng = np.random.default_rng(seed)
    grain = np.zeros((H + 2 * p, W + 2 * p, 2), np.float32)
    for y in range(0, H + p, step):
        for x in range(0, W + p, step):
            sy, sx = int(rng.integers(0, sh - p)), int(rng.integers(0, sw - p))
            c = bands[sy:sy + p, sx:sx + p]
            if rng.random() < 0.5:
                c = c[:, ::-1]
            if rng.random() < 0.5:
                c = c[::-1]
            grain[y:y + p, x:x + p] += c * window
    grain = grain[p // 2:p // 2 + H, p // 2:p // 2 + W]
    out = []
    for k, (own, amount) in enumerate(((light, STRENGTH), (height, RELIEF))):
        g = grain[..., k]
        near = own - cv2.GaussianBlur(own, (0, 0), scale)
        amount *= POLISHED if polished else 1.0
        out.append(g * (amount * float(near.std()) / max(float(g.std()), 1e-6)))
    return np.clip(top + out[0][..., None], 0, 1), height + out[1]
