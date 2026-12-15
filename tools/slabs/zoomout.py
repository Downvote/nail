#!/usr/bin/env python3
"""A slab's top zoomed out (request: "Could you try to zoom out?", after
"The material on the hammer looks low resolution").

A top is a sheet swatch about 190 px deep enlarged about 2.3x (crisp.py),
so its shapes are large and soft. Zoomed out, the top is shrunk to
1/zoom of its size (its shapes that many times smaller, nearer the size they
were drawn) and the whole top is filled again from that by image
quilting: square patches of it laid in rows, each one of the best fits to
what it overlaps (the colour and relief together) of every place in it,
its tone eased halfway to its neighbours, joined along the least visible
seam of each overlap, a place taken before costing more so no part shows
twice where it can be helped. Patches are only
flipped across, never turned, so a wood's grain keeps its way.
"""

from __future__ import annotations

import cv2
import numpy as np

# Slabs are not zoomed out ("Dont zoom out for slab textures"; emerald's was
# 1.5 for a while). The basic hammer's parts, which wear maps of their own
# (paint_slabs.py --hammer), are, every material's by HAMMER_ZOOM ("1.5x
# zoom is better. Make it such for all materials, but only for the hammer
# texture"; emerald's was 2 before that).
ZOOMS: dict[str, float] = {}
HAMMER_ZOOM = 1.5
PATCH = 0.45  # of the shrunk top's depth
OVERLAP = 0.25  # of a patch
REUSE = 0.3  # extra cost (in the overlap error's median) of a place used before


def _seam(err: np.ndarray) -> np.ndarray:
    """Per row, the column of the least-cost path down err (h, o): left
    of it is the old picture, right of it the new patch."""
    h, o = err.shape
    cost = err.copy()
    for y in range(1, h):
        prev = cost[y - 1]
        left = np.r_[np.inf, prev[:-1]]
        right = np.r_[prev[1:], np.inf]
        cost[y] += np.minimum(np.minimum(left, prev), right)
    path = np.zeros(h, int)
    path[-1] = int(np.argmin(cost[-1]))
    for y in range(h - 2, -1, -1):
        x = path[y + 1]
        lo, hi = max(0, x - 1), min(o, x + 2)
        path[y] = lo + int(np.argmin(cost[y, lo:hi]))
    return path


def _cost(src: np.ndarray, out: np.ndarray, y: int, x: int, P: int, O: int, left: bool, up: bool) -> np.ndarray:
    """Overlap error (h-P+1, w-P+1) of a patch at every place in src."""
    h, w = src.shape[:2]
    cost = np.zeros((h - P + 1, w - P + 1), np.float32)
    if left:
        r = cv2.matchTemplate(src, np.ascontiguousarray(out[y:y + P, x:x + O]), cv2.TM_SQDIFF)
        cost += r[:h - P + 1, :w - P + 1]
    if up:
        r = cv2.matchTemplate(src, np.ascontiguousarray(out[y:y + O, x:x + P]), cv2.TM_SQDIFF)
        cost += r[:h - P + 1, :w - P + 1]
    return cost


def quilt(src: np.ndarray, H: int, W: int, seed: int) -> np.ndarray:
    """A new (H, W, C) picture from src (h, w, C) by image quilting: every
    place in src (and in src flipped across) is tried for each patch."""
    h, w, C = src.shape
    P = max(16, min(int(round(PATCH * h)), h - 1, w - 1))
    O = max(4, int(round(OVERLAP * P)))
    step = P - O
    ny, nx = int(np.ceil((H - O) / step)), int(np.ceil((W - O) / step))
    out = np.zeros((ny * step + O, nx * step + O, C), np.float32)
    rng = np.random.default_rng(seed)
    srcs = (np.ascontiguousarray(src), np.ascontiguousarray(src[:, ::-1]))
    used = [np.zeros((h - P + 1, w - P + 1), np.float32) for _ in srcs]
    for j in range(ny):
        for i in range(nx):
            y, x = j * step, i * step
            if i == 0 and j == 0:
                f, cy, cx = 0, int(rng.integers(0, h - P + 1)), int(rng.integers(0, w - P + 1))
            else:
                costs = [_cost(sv, out, y, x, P, O, i > 0, j > 0) for sv in srcs]
                spread = max(float(np.median(costs[0])), 1e-6)
                costs = [c / spread + REUSE * u for c, u in zip(costs, used)]
                lo = min(float(c.min()) for c in costs)
                # one of the places within a little of the best, at random
                pick = [(f, yy, xx) for f, c in enumerate(costs) for yy, xx in zip(*np.nonzero(c <= lo + 0.1 * (1 + lo)))]
                f, cy, cx = pick[int(rng.integers(0, len(pick)))]
            c = srcs[f][cy:cy + P, cx:cx + P].copy()
            used[f][max(0, cy - P // 2):cy + P // 2, max(0, cx - P // 2):cx + P // 2] += 1.0
            mask = np.ones((P, P), bool)
            region = np.zeros((P, P), bool)
            if i > 0:  # the seam down the left overlap
                err = ((c[:, :O] - out[y:y + P, x:x + O]) ** 2).sum(-1)
                for r, s in enumerate(_seam(err)):
                    mask[r, :s] = False
                region[:, :O] = True
            if j > 0:  # and across the top one
                err = ((c[:O] - out[y:y + O, x:x + P]) ** 2).sum(-1).T
                for r, s in enumerate(_seam(err)):
                    mask[:s, r] = False
                region[:O] = True
            if region.any():  # its tone eased halfway to what it overlaps
                c += 0.5 * (out[y:y + P, x:x + P][region].mean(0) - c[region].mean(0))
            soft = cv2.GaussianBlur(mask.astype(np.float32), (0, 0), 1.2)[..., None]
            if i == 0 and j == 0:
                soft = np.ones((P, P, 1), np.float32)
            out[y:y + P, x:x + P] = soft * c + (1 - soft) * out[y:y + P, x:x + P]
    return out[:H, :W]


def zoom(name: str, hammer: bool = False) -> float:
    """How far a material's top is zoomed out (1: not at all) on its slab,
    or on the basic hammer's parts if `hammer`."""
    return HAMMER_ZOOM if hammer else ZOOMS.get(name, 1.0)


def wider(top: np.ndarray, rel: np.ndarray, seed: int, z: float) -> tuple[np.ndarray, np.ndarray]:
    """(top, relief) zoomed out by z, the same size."""
    if z <= 1.0:
        return top, rel
    H, W = rel.shape
    both = np.concatenate([top.astype(np.float32), rel.astype(np.float32)[..., None]], -1)
    small = cv2.resize(both, (int(round(W / z)), int(round(H / z))), interpolation=cv2.INTER_AREA)
    # the relief weighs in the fit as much as the colour does
    k = float(small[..., :3].std()) / max(float(small[..., 3].std()), 1e-6)
    small[..., 3] *= k
    big = quilt(small, H, W, seed)
    return np.clip(big[..., :3], 0, 1), big[..., 3] / k
