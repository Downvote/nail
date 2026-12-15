#!/usr/bin/env python3
"""Gem-like materials made by modifying and recolouring a plainer top.

Request: "Can you try to make gem like materials by modifying and
recoloring the simpler materials? Try doing it for ruby".

A gem's top is a calm drawn top (its simplified top and height,
tools/slabs/simplify.py), framed by the gem's own view, and then made to
read as a polished stone you look into rather than a painted picture:

DEPTH    its light and dark become the gem's colour through a gradient
         map (deep -> body -> light, all from the material's own colour
         in LCh): the dark parts deep and strongly coloured, as the
         thicker parts of a gem are; the light parts paler and a little
         less coloured, as light caught near its face is. The source's
         own hue is dropped, so no other colour comes through.
BODY     its light is calmed toward a much softer copy of itself, so
         what is left is large, soft clouding, not the source's small
         shapes; a few soft round pools of light (glow only from round
         things) sit inside it.
FACETS   (optional) large flat cells, each tilted a little and a little
         lighter or darker, as the planes of a cut or broken gem: soft
         at their borders, so no hard lines.
POLISH   its relief flattened (a polished stone) and its roughness low,
         so the shine comes from the light, not from glints painted in.

The slab painter (tools/maps/sheetpaint.py) takes a gem's top, height
and roughness from here when has() says so, and wears its edges as
every other slab's (sheetpaint.weather, by its kind).

    python3 tools/slabs/gems.py [ids]   # tools/slabs/out/gems_review.png (before/after tops)
"""

from __future__ import annotations

import sys
import zlib
from pathlib import Path

import cv2
import numpy as np
from skimage.color import lab2rgb, rgb2lab

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import simplify  # noqa: E402
import simplify2  # noqa: E402
import variants  # noqa: E402

# material -> how its gem top is made: the plain top it starts from, and
# how strong each step is
GEMS: dict[str, dict] = {
    "ruby": {"source": "rosequartz", "facets": 0.0},
}

DEFAULTS = {
    "calm": 0.55,  # how far its light goes toward the soft copy (BODY)
    "soft": 0.06,  # the soft copy's blur, as a share of the top's width
    "pools": 3,  # round pools of light inside it
    "pool_size": 0.16,  # their size, as a share of the top's width
    "pool_light": 0.3,  # how much lighter they are
    "contrast": 1.5,  # its light spread round the middle before the gradient map
    # the gradient map's stops: (where, (lightness, chroma, hue shift in
    # degrees) from the material's colour): deep and strongly coloured in
    # the dark, the colour itself, a brighter one as strongly coloured, and
    # only the very lightest paler
    "stops": ((0.0, (0.2, 1.1, -4.0)), (0.45, (0.85, 1.08, -2.0)), (0.85, (1.15, 1.05, -5.0)),
              (1.0, (1.45, 0.8, -10.0))),
    "facets": 0.0,  # 0 for none, else how strongly the planes show
    "facet_size": 0.22,  # a plane's size, as a share of the top's width
    "relief": 0.35,  # its relief kept (POLISH)
    "rough": 0.08,  # its roughness, a little more in its cloudy light parts
}

CACHE = simplify.CACHE
OUT = HERE / "out"
_MADE: dict[str, tuple[np.ndarray, np.ndarray, np.ndarray]] = {}


def has(mid: str) -> bool:
    return mid in GEMS


def settings(mid: str) -> dict:
    return {**DEFAULTS, **GEMS[mid]}


def _lch(colour: str) -> tuple[float, float, float]:
    L, a, b = rgb2lab(variants._hex(colour).astype(np.float64).reshape(1, 1, 3)).reshape(3)
    return float(L), float(np.hypot(a, b)), float(np.degrees(np.arctan2(b, a)))


def _lab_of(L: float, C: float, h: float) -> np.ndarray:
    r = np.radians(h)
    return np.array([L, C * np.cos(r), C * np.sin(r)])


def _ramp(t: np.ndarray, colour: str, g: dict) -> np.ndarray:
    """The gradient map: t (0 dark .. 1 light) onto its stops (DEPTH)."""
    L, C, h = _lch(colour)
    at = np.array([s[0] for s in g["stops"]])
    labs = np.array([_lab_of(min(L * lm, 90.0), C * cm, h + dh) for _, (lm, cm, dh) in g["stops"]])
    lab = np.stack([np.interp(t, at, labs[:, k]) for k in range(3)], -1)
    return np.clip(lab2rgb(lab), 0, 1)


def _pools(shape: tuple[int, int], seed: int, g: dict) -> np.ndarray:
    H, W = shape
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    out = np.zeros(shape, np.float32)
    r = g["pool_size"] * W
    for _ in range(int(g["pools"])):
        cx, cy = rng.uniform(0.1, 0.9) * W, rng.uniform(0.15, 0.85) * H
        rr = r * rng.uniform(0.7, 1.3)
        out = np.maximum(out, np.exp(-((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * rr * rr)) * rng.uniform(0.6, 1.0))
    return out


def _facets(shape: tuple[int, int], seed: int, g: dict) -> tuple[np.ndarray, np.ndarray]:
    """Soft flat cells: (light change, height change) over the top."""
    H, W = shape
    rng = np.random.default_rng(seed + 7)
    size = g["facet_size"] * W
    n = max(4, int(round(W * H / (size * size))))
    pts = np.stack([rng.uniform(0, W, n), rng.uniform(0, H, n)], 1)
    tilt = rng.normal(0, 1, (n, 2))
    shade = rng.uniform(-1, 1, n)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    # nearest cell at a coarse step, then the planes softened across borders
    step = 4
    ys, xs = yy[::step, ::step], xx[::step, ::step]
    d = (xs[..., None] - pts[:, 0]) ** 2 + (ys[..., None] - pts[:, 1]) ** 2
    idx = np.argmin(d, -1)
    idx = cv2.resize(idx.astype(np.float32), (W, H), interpolation=cv2.INTER_NEAREST).astype(int)
    cx, cy = pts[idx, 0], pts[idx, 1]
    plane = (tilt[idx, 0] * (xx - cx) + tilt[idx, 1] * (yy - cy)) / size
    light = shade[idx].astype(np.float32)
    soft = max(1.0, 0.04 * size)
    return cv2.GaussianBlur(light, (0, 0), soft), cv2.GaussianBlur(plane.astype(np.float32), (0, 0), soft)


def _make(mid: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    g = settings(mid)
    colour = variants.materials()[mid]["color"]
    view = simplify2._view(mid)
    src = variants._frame(simplify.top(g["source"]), view)
    h = variants._frame(simplify.height(g["source"]), view)
    H, W = src.shape[:2]
    seed = zlib.crc32(mid.encode()) & 0x7FFFFFFF
    L = rgb2lab(np.clip(src, 0, 1).astype(np.float64))[..., 0].astype(np.float32)
    lo, hi = np.percentile(L, [2, 98])
    t = np.clip((L - lo) / max(hi - lo, 1e-3), 0, 1)
    # BODY: calmed toward a soft copy, with round pools of light
    soft = cv2.GaussianBlur(t, (0, 0), g["soft"] * W)
    t = t + (soft - t) * g["calm"]
    t = t + g["pool_light"] * _pools((H, W), seed, g)
    if g["facets"] > 0:
        fl, fh = _facets((H, W), seed, g)
        t = t + 0.2 * g["facets"] * fl
    t = np.clip(0.5 + (t - float(np.median(t))) * g["contrast"], 0, 1)
    top = _ramp(t, colour, g).astype(np.float32)
    # POLISH: flatter relief (and the facets' planes in it), low roughness
    height = 0.5 + g["relief"] * (h - float(np.median(h)))
    if g["facets"] > 0:
        height = height + 0.12 * g["facets"] * fh
    rough = (g["rough"] + 0.08 * np.clip(t - 0.5, 0, 1)).astype(np.float32)
    return top, np.clip(height, 0, 1).astype(np.float32), rough


def made(mid: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """(top, height 0..1, roughness), the same size as simplify.top."""
    if mid not in _MADE:
        _MADE[mid] = _make(mid)
    return _MADE[mid]


def top(mid: str) -> np.ndarray:
    return made(mid)[0]


def height(mid: str) -> np.ndarray:
    return made(mid)[1]


def roughness(mid: str) -> np.ndarray:
    return made(mid)[2]


def review(ids: list[str], path: Path, width: int = 560) -> None:
    """Before (the top it has now) and after, side by side, a row each."""
    from PIL import Image, ImageDraw, ImageFont

    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 20)
    rows = []
    for mid in ids:
        a = simplify2.top(mid) if simplify2.has(mid) else simplify.top(mid)
        b = top(mid)
        hh = int(round(width * a.shape[0] / a.shape[1]))
        pair = [Image.fromarray((np.clip(x, 0, 1) * 255).astype(np.uint8)).resize((width, hh), Image.LANCZOS)
                for x in (a, b)]
        row = Image.new("RGB", (2 * width + 12, hh + 30), (16, 14, 18))
        d = ImageDraw.Draw(row)
        d.text((4, 3), f"{mid}: now", fill=(230, 226, 218), font=font)
        d.text((width + 16, 3), f"gem, from {settings(mid)['source']}", fill=(230, 226, 218), font=font)
        row.paste(pair[0], (0, 30))
        row.paste(pair[1], (width + 12, 30))
        rows.append(row)
    sheet = Image.new("RGB", (rows[0].width, sum(r.height for r in rows)), (16, 14, 18))
    y = 0
    for r in rows:
        sheet.paste(r, (0, y))
        y += r.height
    sheet.save(path)
    print("review:", path)


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    review(sys.argv[1:] or list(GEMS), OUT / "gems_review.png")
