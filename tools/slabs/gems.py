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
         what is left is softer clouding, not the source's small shapes
         (no pools of light painted in: they were the same few in every
         gem).
FACETS   (optional) large flat cells, each tilted a little and a little
         lighter or darker, as the planes of a cut or broken gem: soft
         at their borders, so no hard lines.
POLISH   its relief flattened (a polished stone) and its roughness low,
         so the shine comes from the light, not from glints painted in.

Which materials are made this way, and from which plain top, is
tools/slabs/remake.py's table; the slab painter (tools/maps/sheetpaint.py)
takes their top, height and roughness from there, and wears their edges
as every other slab's (sheetpaint.weather, by its kind).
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

DEFAULTS = {
    # "Fix those as well for all textures": its clouding was airbrushed and
    # its light pools painted in, the same three in every gem, and the
    # strongest colours neon; now calmed less, no pools, and no stronger
    # than max_chroma (Lab chroma)
    # "Why are there still blotches on the emerald and other hammers?": the
    # plain top's broad light and dark (marble's slabs, rose quartz's
    # pockets, sea glass's band), stretched to the full range and through the
    # gradient map, read as blotches; only this share of what is broader than
    # broad_size is kept (EVEN)
    # (0.45 still left them; 0.25 leaves one even colour with its grain)
    "broad": 0.25,
    "broad_size": 0.03,  # of the top's width
    # how far its light goes toward the soft copy (BODY): 0.35 until the
    # blotches went, now 0.15 so the grain an overlay lays on still shows
    "calm": 0.15,
    "soft": 0.06,  # the soft copy's blur, as a share of the top's width
    "pools": 0,  # round pools of light inside it
    "max_chroma": 58.0,
    "pool_size": 0.16,  # their size, as a share of the top's width
    "pool_light": 0.3,  # how much lighter they are
    "contrast": 1.15,  # its light spread round the middle before the gradient map (1.5 was too harsh once unlit)
    # the gradient map's stops: (where, (lightness, chroma, hue shift in
    # degrees) from the material's colour, and lightness at least this much
    # above it, so a near-black gem still shows its clouding): deep and
    # strongly coloured in the dark, the colour itself, a brighter one as
    # strongly coloured, and only the very lightest paler
    # (a pale gem's dark end stays within 38 of its lightness, so it does not
    # get a near-black streak)
    "stops": ((0.0, (0.2, 1.05, -4.0, -38.0)), (0.45, (0.85, 1.0, -2.0, -8.0)),
              (0.85, (1.15, 0.96, -5.0, 8.0)), (1.0, (1.45, 0.75, -10.0, 22.0))),
    "facets": 0.0,  # 0 for none, else how strongly the planes show
    "facet_size": 0.22,  # a plane's size, as a share of the top's width
    "play": 0.0,  # an opal's play of colour: broad soft patches turned this far round the hue wheel (x 70 degrees)
    "play_size": 0.12,  # their size, as a share of the top's width
    "relief": 0.35,  # its relief kept (POLISH)
    "rough": 0.08,  # its roughness, a little more in its cloudy light parts
}


def _lch(colour: str) -> tuple[float, float, float]:
    L, a, b = rgb2lab(variants._hex(colour).astype(np.float64).reshape(1, 1, 3)).reshape(3)
    return float(L), float(np.hypot(a, b)), float(np.degrees(np.arctan2(b, a)))


def _lab_of(L: float, C: float, h: float) -> np.ndarray:
    r = np.radians(h)
    return np.array([L, C * np.cos(r), C * np.sin(r)])


def _ramp(t: np.ndarray, colour: str, g: dict, turn: np.ndarray | None = None) -> np.ndarray:
    """The gradient map: t (0 dark .. 1 light) onto its stops (DEPTH); with
    `turn` (degrees, per pixel) its hue turned that far, and given at least
    a little colour where it is turned (an opal's play of colour)."""
    L, C, h = _lch(colour)
    C = min(C, g.get("max_chroma", C))
    at = np.array([s[0] for s in g["stops"]])
    labs = np.array([_lab_of(min(max(L * lm, L + up), 90.0), C * cm, h + dh) for _, (lm, cm, dh, up) in g["stops"]])
    lab = np.stack([np.interp(t, at, labs[:, k]) for k in range(3)], -1)
    if turn is not None:
        a, b = lab[..., 1], lab[..., 2]
        chroma = np.maximum(np.hypot(a, b), 16.0 * np.clip(np.abs(turn) / 40.0, 0, 1))
        ang = np.arctan2(b, a) + np.radians(turn)
        lab = np.stack([lab[..., 0], chroma * np.cos(ang), chroma * np.sin(ang)], -1)
    return np.clip(lab2rgb(lab), 0, 1)


def _play(shape: tuple[int, int], seed: int, g: dict) -> np.ndarray:
    """Broad soft patches, -1..1, for an opal's play of colour."""
    H, W = shape
    rng = np.random.default_rng(seed + 13)
    n = cv2.GaussianBlur(rng.normal(0, 1, (H, W)).astype(np.float32), (0, 0), g["play_size"] * W)
    return np.tanh(n / max(float(n.std()), 1e-6))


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


MIX_FINE = 0.03  # of the top's width: what is finer than this is a top's grain (an overlay)
MIX_OVERLAY = 0.6  # how strongly an overlaid top's grain is laid on


def second_view(view: dict) -> dict:
    """The view a second top is framed by: the first's crop moved halfway
    across, but not mirrored, so a grain (wood's, a metal's flakes) still
    runs the same way as the first's and never crosses it."""
    return {**view, "u": round((view["u"] + 0.5) % 1.0, 3), "v": round((view["v"] + 0.5) % 1.0, 3)}


def mix(a: np.ndarray, ha: np.ndarray, b: np.ndarray, hb: np.ndarray, how: str | None,
        seed: int, strength: float | None = None, fine: float | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Two tops (values a, b: H x W or H x W x 3, and heights ha, hb) mixed:
    "parts", b in broad soft patches over a, kept to a's hollows (as a
    blended variant's second top is: variants._mask); "overlay", b's grain
    (what is finer than `fine`, MIX_FINE if None) laid over a, `strength`
    strong (MIX_OVERLAY if None); None, a alone."""
    if how is None:
        return a, ha
    if how == "parts":
        m = variants._mask(a.shape[:2], seed, ha)
        mm = m[..., None] if a.ndim == 3 else m
        return a * (1 - mm) + b * mm, ha * (1 - m) + hb * m
    sigma = (MIX_FINE if fine is None else fine) * a.shape[1]
    k = MIX_OVERLAY if strength is None else strength

    def grain(x: np.ndarray) -> np.ndarray:
        return x - cv2.GaussianBlur(x.astype(np.float32), (0, 0), sigma)

    return a + k * grain(b), ha + k * grain(hb)


def _light(source: str, view: dict, load=None) -> tuple[np.ndarray, np.ndarray]:
    """A plain top's light (0..1, its 2-98% spread) and height, framed;
    `load(source)` gives the top and height (simplify's if None)."""
    top, h = load(source) if load is not None else (simplify.top(source), simplify.height(source))
    src = variants._frame(top, view)
    h = variants._frame(h, view)
    L = rgb2lab(np.clip(src, 0, 1).astype(np.float64))[..., 0].astype(np.float32)
    lo, hi = np.percentile(L, [2, 98])
    return np.clip((L - lo) / max(hi - lo, 1e-3), 0, 1), h.astype(np.float32)


def transform(mid: str, source: str, colour: str | None = None, second: str | None = None,
              how: str | None = None, load=None, **settings) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Material mid's gem (top, height 0..1, roughness) in `colour` (hex; its
    catalogue colour if None), made from the plain drawn top `source`
    framed by mid's own view (and the top `second` mixed in, how: see
    mix()), the same size as simplify.top."""
    g = {**DEFAULTS, **settings}
    colour = colour or variants.materials()[mid]["color"]
    view = simplify2._view(mid)
    seed = zlib.crc32(mid.encode()) & 0x7FFFFFFF
    t, h = _light(source, view, load)
    if second is not None and how is not None:
        tb, hb = _light(second, second_view(view), load)
        t, h = mix(t, h, tb, hb, how, seed)
        t = np.clip(t, 0, 1)
    H, W = t.shape
    # EVEN: only a share of its broad light and dark kept (the rest of it is
    # the grain, kept whole)
    if g["broad"] < 1.0:
        lo = cv2.GaussianBlur(t, (0, 0), g["broad_size"] * W)
        t = float(lo.mean()) + g["broad"] * (lo - float(lo.mean())) + (t - lo)
    # BODY: calmed toward a soft copy, with round pools of light
    soft = cv2.GaussianBlur(t, (0, 0), g["soft"] * W)
    t = t + (soft - t) * g["calm"]
    t = t + g["pool_light"] * _pools((H, W), seed, g)
    if g["facets"] > 0:
        fl, fh = _facets((H, W), seed, g)
        t = t + 0.2 * g["facets"] * fl
    t = np.clip(0.5 + (t - float(np.median(t))) * g["contrast"], 0, 1)
    turn = 70.0 * g["play"] * _play((H, W), seed, g) if g["play"] > 0 else None
    top = _ramp(t, colour, g, turn).astype(np.float32)
    # POLISH: flatter relief (and the facets' planes in it), low roughness
    height = 0.5 + g["relief"] * (h - float(np.median(h)))
    if g["facets"] > 0:
        height = height + 0.12 * g["facets"] * fh
    rough = (g["rough"] + 0.08 * np.clip(t - 0.5, 0, 1)).astype(np.float32)
    return top, np.clip(height, 0, 1).astype(np.float32), rough
