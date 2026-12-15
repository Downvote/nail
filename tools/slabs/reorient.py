#!/usr/bin/env python3
"""Every top turned its own way, so the drawn tops' one shared slant does
not show on every slab.

Request: "Looking at the fixed and simpler materials, what other ai tells
are there?", then "Fix those as well for all textures" and "Do a pilot
with one material first".

Nearly every drawn top (tools/slabs/sheet70.py) has its strata, grain,
plates or flakes running the same way, rising to the right at about 40
degrees to the slab's length (measured with grain(): 128 of the 224 drawn
tops have a clear grain, and 120 of those lie within 20 degrees of that). A slab's flips only mirror that, so
across the hundreds of materials made from a few plain tops it reads as one
picture-maker's habit, not as stone, metal and wood.

Here a top is turned instead, by its own amount (turn_of(), by the
material's id): FEWEST_TURN to MAX_TURN either way, and a wood toward the
slab's length (a plank's grain runs along it). It is turned whole and ZOOM
larger (turned()), so every line and plate runs on unbroken. (Quilting a
turned top from patches, tried first, broke bands and ledges off wherever
two patches met across the grain.) The two corners a turn leaves past the
top's edges are its own picture moved along its grain, as far as lines it
up best with what is beside it, and blended in. A top with no clear grain
(coherence under GRAINLESS: granite, basalt) is left as it is.

The light baked into a picture (a highlight on one side of every ridge)
is taken out too (unlit()): the part of its lightness that follows its
own slope toward one side, fitted and subtracted. It is small in these
tops (under 3% of their lightness's spread in all but a few metals), but
it is what makes every ridge read as lit from the same side. And every
ledge in these tops is drawn with a thin lit rim over a dark one, an emboss:
those rims (thinner than RIM_PX) are taken down to RIM_KEPT, in the colour
(soften()) and the height (soften_height()) alike.

    python3 tools/slabs/reorient.py [ids]   # tools/slabs/out/reorient_<id>.png (top before, after)
"""

from __future__ import annotations

import sys
import zlib
from functools import lru_cache
from pathlib import Path

import cv2
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import sheet70  # noqa: E402
import simplify  # noqa: E402

WOOD_TURN = 4.0  # degrees: a wood's grain lies within this of the slab's length (as far as MAX_TURN allows)
FEWEST_TURN = 7.5  # degrees: any other top is turned at least this far
GRAINLESS = 0.3  # coherence under this: no clear grain, not turned
MIN_TURN = 3.0  # degrees: a top already this near its angle is left as it is
MAX_TURN = 25.0  # degrees: a top is turned at most this far (more leaves too much past its edges)
ZOOM = 1.2  # a turned top is this much larger, so little of the slab lies past its edges
BLEND = 24.0  # drawn px: a corner's moved picture is blended in over this
SHIFTS = tuple(range(120, 900, 6))  # drawn px: how far along its grain a corner's picture may be moved
LIGHT_SCALES = (0.01, 0.03)  # of the width: the slopes the baked light is fitted on
RIM_PX = 9  # px: rims thinner than this (a lit edge over a dark one) are softened
RIM_KEPT = 0.45  # of a rim's light and dark kept
# one-off features taken out of a plain top before it is used, as ellipses
# (centre x, y, radius x, y in drawn px of the 966 x 400 top): pine's two
# knots, the same perfect eye twice, which tells of a picture-maker
SPOTS: dict[str, tuple[tuple[float, float, float, float], ...]] = {
    "pine": ((388.0, 165.0, 88.0, 76.0), (612.0, 318.0, 84.0, 72.0)),
}
SPOT_FADE = 0.35  # of its radius: an erased spot is blended in over this

CACHE = sheet70.CACHE


def _lightness(img: np.ndarray) -> np.ndarray:
    lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    return lab[..., 0]


def grain(img: np.ndarray) -> tuple[float, float]:
    """(angle, coherence) of a picture's grain: the way its stripes run, in
    degrees from the slab's length (x right, y down, so positive runs down
    to the right), and how clearly (0 none .. 1 all one way), from the
    structure tensor of its middle-sized light and dark."""
    L = _lightness(img)
    W = L.shape[1]
    band = cv2.GaussianBlur(L, (0, 0), 0.004 * W) - cv2.GaussianBlur(L, (0, 0), 0.05 * W)
    gx = cv2.Sobel(band, cv2.CV_32F, 1, 0)
    gy = cv2.Sobel(band, cv2.CV_32F, 0, 1)
    jxx, jxy, jyy = float((gx * gx).mean()), float((gx * gy).mean()), float((gy * gy).mean())
    across = 0.5 * np.degrees(np.arctan2(2 * jxy, jxx - jyy))  # the way light changes fastest
    coh = float(np.hypot(jxx - jyy, 2 * jxy) / max(jxx + jyy, 1e-9))
    along = (across + 90.0 + 90.0) % 180.0 - 90.0  # stripes run across that, -90..90
    return float(along), coh


@lru_cache(maxsize=None)
def erased(src: str) -> tuple[np.ndarray, np.ndarray]:
    """Plain top src and its height with its SPOTS taken out: each covered
    with the same top moved along its grain, as far as lines up best with
    what is round it (and clear of every spot), blended in over SPOT_FADE."""
    top, height = simplify.top(src), simplify.height(src)
    spots = SPOTS.get(src, ())
    if not spots:
        return top, height
    along, _ = grain(top)
    g = np.array([np.cos(np.radians(along)), np.sin(np.radians(along))], np.float32)
    H, W = top.shape[:2]
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    L = _lightness(top)
    top, height = top.astype(np.float32).copy(), height.astype(np.float32).copy()
    for cx, cy, rx, ry in spots:
        e = np.sqrt(((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2)
        w = np.clip((1.0 + SPOT_FADE - e) / SPOT_FADE, 0, 1)
        ring = (e > 1.0) & (e < 1.0 + SPOT_FADE)
        best, best_err = None, np.inf
        for d in range(-760, 761, 4):
            ox, oy = cx + d * g[0], cy + d * g[1]
            k = 1.0 + SPOT_FADE
            if not (k * rx <= ox <= W - 1 - k * rx and k * ry <= oy <= H - 1 - k * ry):
                continue
            if any(np.hypot((ox - sx) / (k * rx + sr), (oy - sy) / (k * ry + sq)) < 1.0
                   for sx, sy, sr, sq in spots):
                continue
            mx, my = xx + (ox - cx), yy + (oy - cy)
            err = float(((cv2.remap(L, mx, my, cv2.INTER_LINEAR)[ring] - L[ring]) ** 2).mean())
            if err < best_err:
                best, best_err = (ox - cx, oy - cy), err
        if best is None:
            continue
        mx, my = (xx + best[0]).astype(np.float32), (yy + best[1]).astype(np.float32)
        top = _join(top, xx, yy, mx, my, w)
        height = _join(height, xx, yy, mx, my, w)
    return np.clip(top, 0, 1).astype(np.float32), np.clip(height, 0, 1).astype(np.float32)


@lru_cache(maxsize=None)
def stripes(src: str) -> tuple[float, float]:
    """grain() of a plain top."""
    return grain(erased(src)[0])


def _room(H: int, W: int, deg: float) -> tuple[int, int]:
    """The size of the box an H x W picture turned `deg` fits in."""
    r = np.radians(abs(deg))
    return int(np.ceil(W * np.sin(r) + H * np.cos(r))), int(np.ceil(W * np.cos(r) + H * np.sin(r)))


def turn_of(mid: str, kind: str, src: str) -> float | None:
    """How far mid's top is turned from its plain top src (degrees, positive
    turning the grain down to the right), or None to leave it as drawn (no
    clear grain): a wood toward the slab's length or across it, whichever
    its grain is nearer (a plank's grain runs along it, bamboo's stalks
    across), anything else FEWEST_TURN to MAX_TURN either way, by its id."""
    along, coh = stripes(src)
    if coh < GRAINLESS:
        return None
    u = ((zlib.crc32(("turn:" + mid).encode()) >> 4) % 1001) / 1000.0 * 2.0 - 1.0  # -1..1, by id
    if kind == "wood":
        to = 0.0 if abs(along) <= 45.0 else float(np.sign(along)) * 90.0
        return float(np.clip(to - along + WOOD_TURN * u, -MAX_TURN, MAX_TURN))
    return float(np.sign(u) * (FEWEST_TURN + (MAX_TURN - FEWEST_TURN) * abs(u)))


def _join(img: np.ndarray, mx: np.ndarray, my: np.ndarray, sx: np.ndarray, sy: np.ndarray,
          w: np.ndarray) -> np.ndarray:
    """img sampled at (mx, my), and at (sx, sy) where w (0..1) says."""
    a = cv2.remap(img, mx, my, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT_101)
    b = cv2.remap(img, sx, sy, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT_101)
    ww = w[..., None] if img.ndim == 3 else w
    return a * (1 - ww) + b * ww


def turned(mid: str, src: str, kind: str) -> tuple[np.ndarray, np.ndarray]:
    """Plain top `src`, and its height, turned for material mid (turn_of()),
    the same size as simplify.top; as it is if it has no clear grain or is
    turned less than MIN_TURN. The top is turned whole and ZOOM larger, so
    every line and plate runs on unbroken; the two corners a turn leaves
    past its edge are the top's own picture moved along its grain (as far
    as lines it up best with what is beside it, SHIFTS), blended in over
    BLEND px."""
    top, height = erased(src)
    turn = turn_of(mid, kind, src)
    if turn is None or abs(turn) < MIN_TURN:
        return top, height
    along, _ = stripes(src)
    H, W = top.shape[:2]
    # where each slab pixel is in the drawn top: turned back and ZOOM smaller
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    r = np.radians(turn)
    px, py = xx - W / 2, yy - H / 2
    mx = ((np.cos(r) * px + np.sin(r) * py) / ZOOM + W / 2).astype(np.float32)
    my = ((-np.sin(r) * px + np.cos(r) * py) / ZOOM + H / 2).astype(np.float32)
    # the grain's way in the drawn top, pointing down the picture
    g = np.array([np.cos(np.radians(along)), np.sin(np.radians(along))], np.float32)
    if g[1] < 0:
        g = -g
    L = _lightness(top)
    sx, sy = mx.copy(), my.copy()
    w = np.zeros((H, W), np.float32)
    m = 2.0
    for side in (-1, 1):  # past the top edge (moved down along the grain), past the bottom (up)
        past = (my < m) if side < 0 else (my > H - 1 - m)
        if not past.any():
            continue
        depth = (m - my) if side < 0 else (my - (H - 1 - m))  # how far past, in drawn px
        near = (depth > -BLEND) & (depth <= 0)  # just inside: where the two are compared
        best, best_err = None, np.inf
        for t in SHIFTS:
            d = -side * t
            ox, oy = mx + d * g[0], my + d * g[1]
            ok = (ox[past | near] >= m) & (ox[past | near] <= W - 1 - m) & \
                (oy[past | near] >= m) & (oy[past | near] <= H - 1 - m)
            if not ok.all():
                continue
            a = cv2.remap(L, mx, my, cv2.INTER_LINEAR)[near]
            b = cv2.remap(L, ox, oy, cv2.INTER_LINEAR)[near]
            err = float(((a - b) ** 2).mean())
            if err < best_err:
                best, best_err = d, err
        if best is None:  # no room to move it: mirrored at the edge instead
            continue
        region = past | near
        sx[region] = mx[region] + best * g[0]
        sy[region] = my[region] + best * g[1]
        w = np.maximum(w, np.clip((depth + BLEND) / BLEND, 0, 1) * region)
    w = cv2.GaussianBlur(w, (0, 0), 2.0)
    out = _join(top.astype(np.float32), mx, my, sx, sy, w)
    outh = _join(height.astype(np.float32), mx, my, sx, sy, w)
    return np.clip(out, 0, 1).astype(np.float32), np.clip(outh, 0, 1).astype(np.float32)


def unlit(img: np.ndarray) -> np.ndarray:
    """The picture with the light baked into it taken out: the part of its
    lightness that follows its own slope (at LIGHT_SCALES) toward one side,
    fitted by least squares and subtracted. An unlit picture has none (its
    lightness is as likely to rise as to fall toward any side), so what is
    fitted is the painted light."""
    lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    L = lab[..., 0]
    W = L.shape[1]
    cols = []
    for s in LIGHT_SCALES:
        g = cv2.GaussianBlur(L, (0, 0), s * W)
        cols += [cv2.Sobel(g, cv2.CV_32F, 1, 0) / 8.0, cv2.Sobel(g, cv2.CV_32F, 0, 1) / 8.0]
    X = np.stack([c.ravel() for c in cols], 1).astype(np.float64)
    coef, *_ = np.linalg.lstsq(X, (L - L.mean()).ravel().astype(np.float64), rcond=None)
    lab[..., 0] = np.clip(L - (X @ coef).reshape(L.shape).astype(np.float32), 0, 100)
    return np.clip(cv2.cvtColor(lab, cv2.COLOR_LAB2RGB), 0, 1).astype(np.float32)


def soften(img: np.ndarray) -> np.ndarray:
    """Thin rims taken down: every ledge in these tops is drawn with a lit
    edge over a dark one (an emboss, all lit from one side); what a median
    RIM_PX across takes out of its lightness (lines thinner than that, not
    the steps between plates) is kept at RIM_KEPT."""
    lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    L = lab[..., 0]
    med = cv2.medianBlur(np.clip(L * 2.55, 0, 255).astype(np.uint8), RIM_PX).astype(np.float32) / 2.55
    med = cv2.GaussianBlur(med, (0, 0), 1.0)
    lab[..., 0] = np.clip(med + RIM_KEPT * (L - med), 0, 100)
    return np.clip(cv2.cvtColor(lab, cv2.COLOR_LAB2RGB), 0, 1).astype(np.float32)


def soften_height(h: np.ndarray) -> np.ndarray:
    """The height's thin ridges and grooves (thinner than RIM_PX: the rims
    soften() takes down in the colour) kept at RIM_KEPT, so the normal map
    does not light them as an emboss either."""
    med = cv2.medianBlur(np.clip(h * 255.0, 0, 255).astype(np.uint8), RIM_PX).astype(np.float32) / 255.0
    med = cv2.GaussianBlur(med, (0, 0), 1.0)
    return np.clip(med + RIM_KEPT * (h - med), 0, 1).astype(np.float32)


if __name__ == "__main__":
    from PIL import Image

    OUT = HERE / "out"
    OUT.mkdir(exist_ok=True)
    for mid in sys.argv[1:]:
        kd = sheet70.kind(mid)
        a, (b, hb) = simplify.top(mid), turned(mid, mid, kd)
        b = soften(unlit(b))
        print(mid, "drawn grain", stripes(mid), "now", grain(b), "turned", turn_of(mid, kd, mid))
        pair = np.concatenate([a, np.ones((a.shape[0], 8, 3), np.float32) * 0.07, b], 1)
        Image.fromarray((np.clip(pair, 0, 1) * 255).astype(np.uint8)).save(OUT / f"reorient_{mid}.png")
