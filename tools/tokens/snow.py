"""The Snow Token's top and the symbols of its three augments (Config.
SNOW_TOKEN, Config.SNOW_AUGMENTS), modelled here, nothing generated.

Request: "make snow tokens. these tokens come in 1 in 200, and can be
exchanged for a new row of limited auguments". It is one of the family: the
gold token's own top (tools/tokens/tokens.py) with the crown levelled out
of its dish, turned to ice by its light and dark, a snowflake stood in the
dish and snow lying in lumps round the rim. tokens.py meshes it with the
others; pictures.py strikes its medallions.
"""

from __future__ import annotations

import cv2
import numpy as np
from scipy import ndimage

from tokens import T

# ice from its darkest to its lightest, and snow in its own shade and lit
ICE = np.array([(0.13, 0.27, 0.42), (0.29, 0.50, 0.68), (0.50, 0.71, 0.86), (0.74, 0.88, 0.96), (0.95, 0.985, 1.0)])
SNOW_SHADE, SNOW_LIT = np.array((0.64, 0.75, 0.88)), np.array((0.93, 0.955, 0.985))
SNOW_DEEP = 0.034  # studs: how thick it lies on the rim
# where a half's cut side finds plain ice between two arms of the snowflake
# (tokens.solid's `plain`)
PLAIN = (0.80, 5.0, 12.0)


def snowflake(p) -> None:
    """Six arms, each with two pairs of twigs, round a six-sided heart."""
    from pictures import turned

    for d in range(0, 360, 60):
        p.line(turned([(0, 0), (0, -0.86)], d), 0.105)
        for at, long in ((0.38, 0.25), (0.62, 0.20)):
            for s in (-1, 1):
                p.line(turned([(0, -at), (s * long * 0.80, -at - long * 0.62)], d), 0.080)
    p.poly([(0.21 * np.sin(np.radians(a)), -0.21 * np.cos(np.radians(a))) for a in range(30, 390, 60)])
    p.poly([(0.095 * np.sin(np.radians(a)), -0.095 * np.cos(np.radians(a))) for a in range(30, 390, 60)], cut=True)


def snowball(p) -> None:
    """A snowball rolling down a slope, bigger each time you see it."""
    from pictures import arc

    slope = np.radians(17)
    for along, r in ((-0.72, 0.135), (-0.29, 0.235), (0.40, 0.42)):
        x, y = along * np.cos(slope), along * np.sin(slope) + 0.36
        x, y = x + np.sin(slope) * (r + 0.075), y - np.cos(slope) * (r + 0.075)
        p.dot(x, y, r)
        p.line(arc(x, y, r * 0.64, 205, 285), 0.05 if r > 0.3 else 0.04, cut=True)
    p.line([(-0.82, 0.36 - 0.82 * np.tan(slope)), (0.78, 0.36 + 0.78 * np.tan(slope))], 0.080)


def sack(p) -> None:
    """A full sack, tied at the neck, a star on it."""
    body = [(-0.17, -0.36), (-0.44, -0.10), (-0.62, 0.24), (-0.60, 0.56), (-0.42, 0.74), (0, 0.79),
            (0.42, 0.74), (0.60, 0.56), (0.62, 0.24), (0.44, -0.10), (0.17, -0.36)]
    # rounded: the same corners smoothed twice
    q = np.array(body)
    for _ in range(3):
        q = np.concatenate([q[:1]] + [np.stack([a * 0.75 + b * 0.25, a * 0.25 + b * 0.75]) for a, b in zip(q[:-1], q[1:])] + [q[-1:]])
    p.poly([tuple(v) for v in q])
    p.poly([(-0.15, -0.44), (-0.38, -0.80), (-0.14, -0.72), (0.0, -0.84), (0.14, -0.72), (0.38, -0.80), (0.15, -0.44)])
    p.box(-0.24, -0.50, 0.24, -0.32, 0.07)
    p.line([(-0.18, -0.30), (0.18, -0.30)], 0.040, cut=True)
    star = []
    for i in range(10):
        r = 0.27 if i % 2 == 0 else 0.115
        a = np.radians(36 * i)
        star.append((r * np.sin(a), 0.27 - r * np.cos(a)))
    p.poly(star, cut=True)
    for s in (-1, 1):
        p.line([(s * 0.20, -0.18), (s * 0.31, -0.02)], 0.040, cut=True)


def twelvedays(p) -> None:
    """A round of twelve lights, and the twelve."""
    from pictures import turned

    for i in range(12):
        p.dot(*turned([(0, -0.80)], 30 * i)[0], 0.105)
    p.line([(-0.30, -0.20), (-0.17, -0.36), (-0.17, 0.36)], 0.135)
    p.line([(-0.34, 0.36), (0.0, 0.36)], 0.125)
    two = [(0.14, -0.20), (0.19, -0.31), (0.31, -0.365), (0.43, -0.31), (0.47, -0.19), (0.42, -0.05), (0.15, 0.33)]
    p.line(two, 0.135)
    p.line([(0.15, 0.36), (0.50, 0.36)], 0.125)


SYMBOLS = {"snowball": snowball, "sack": sack, "twelvedays": twelvedays}


def _noise(rng, sigma: float) -> np.ndarray:
    n = ndimage.gaussian_filter(rng.standard_normal((T, T)), sigma)
    return n / n.std()


def _iced(color: np.ndarray, r: np.ndarray) -> np.ndarray:
    """A metal's paint as ice: its own light and dark on ICE."""
    light = cv2.cvtColor(np.clip(color, 0, 1).astype(np.float32), cv2.COLOR_RGB2GRAY)
    lo, mid, hi = np.percentile(light[r < 0.98], (2, 50, 99))
    t = np.where(light < mid, 0.5 * (light - lo) / (mid - lo), 0.5 + 0.5 * (light - mid) / (hi - mid))
    t = np.clip(t, 0, 1)
    out = np.stack([np.interp(t, np.linspace(0, 1, len(ICE)), ICE[:, k]) for k in range(3)], -1)
    return out


def _tilt(n: np.ndarray, h: np.ndarray) -> np.ndarray:
    """The token's normals (x across, y up, z toward you) with a height in
    studs laid over them."""
    from tokens import SPAN

    gz, gx = np.gradient(h * T / SPAN)
    out = n + np.stack([-gx, np.zeros_like(gx), -gz], -1)
    return out / np.linalg.norm(out, axis=-1, keepdims=True)


def bare(gold: dict) -> dict:
    """The gold token's top as ice, its dish empty."""
    from pictures import DISH, levelled

    from tokens import RELIEF, shape

    h = shape(gold)
    paint, flat, r = levelled(gold, h)
    # (levelled gives map normals: red across, green up the map)
    n = np.stack([flat[..., 0], flat[..., 2], -flat[..., 1]], -1)
    floor = np.median(h[(r > 0.5) & (r < 0.66)])
    raised = ndimage.gaussian_filter((r < DISH * 0.97).astype(np.float32), 3)
    height = h * (1 - raised) + np.minimum(h, floor) * raised
    height = np.where(r < DISH * 0.9, floor, height)
    color = _iced(paint, r)
    # the dish is the deeper ice
    dish = np.clip((DISH + 0.02 - r) / 0.03, 0, 1)[..., None]
    color = color * (1 - dish) + np.clip(color * (0.62, 0.78, 0.90), 0, 1) * dish
    return {"r": r, "a": gold["a"], "color": color, "normal": n, "studs": height, "floor": floor,
            "rough": np.full((T, T), 0.42), "metal": np.zeros((T, T)), "relief": RELIEF}


def top(gold: dict) -> dict:
    """The Snow Token's top (tokens.py's maps: height, colour, the whole
    surface normal, roughness, metalness)."""
    from pictures import Pen

    m = bare(gold)
    rng = np.random.default_rng(1225)
    r, h, color = m["r"], m["studs"].copy(), m["color"].copy()
    # the snowflake, as high as the rim
    pen = Pen()
    snowflake(pen)
    up = np.asarray(pen.up) > 127
    down = (np.asarray(pen.down) > 127) & up
    out, cut = ndimage.distance_transform_edt(up), ndimage.distance_transform_edt(down)
    tall = m["relief"] * 0.82
    stand = np.minimum(out / 13, 1) ** 0.7 * tall - np.minimum(cut / 8, 1) * tall * 0.4
    stand = ndimage.gaussian_filter(stand, 1.6)
    on = ndimage.gaussian_filter(up.astype(np.float32), 1.2)[..., None]
    fall = ndimage.gaussian_filter(np.roll(up.astype(np.float32), (13, 8), (0, 1)), 9)
    foot = np.exp(-ndimage.distance_transform_edt(~up) / 7.0)
    color *= np.clip(1 - 0.42 * fall - 0.34 * foot, 0.3, 1)[..., None]
    lip = ndimage.gaussian_filter(np.exp(-((out - 7) / 5.0) ** 2) * up, 0.8)[..., None]
    flake = np.array((0.80, 0.90, 0.97)) * (1 - 0.8 * lip) + np.array((0.99, 1.0, 1.0)) * 0.8 * lip
    color = color * (1 - on) + flake * on
    # snow in lumps: round the rim, and drifted up inside the dish's wall
    lumps = 0.75 * _noise(rng, 30) + 0.5 * _noise(rng, 13)
    ring = np.exp(-((r - 0.86) / 0.085) ** 2) * 1.30
    drift = np.exp(-((r - 0.69) / 0.035) ** 2) * 0.85
    lie = lumps + np.maximum(ring, drift) * 1.7 - 1.95
    lie = np.minimum(lie, (0.985 - r) * 40)
    lie[on[..., 0] > 0.02] = np.minimum(lie[on[..., 0] > 0.02], -0.2)
    thick = np.clip(ndimage.gaussian_filter(lie, 1.5) / 0.55, 0, 1)
    thick = np.sqrt(1 - (1 - thick) ** 2)  # rounded over at its edge
    snow = ndimage.gaussian_filter(np.clip(lie / 0.10, 0, 1), 1.0)[..., None]
    grain = np.clip(0.5 + 0.10 * _noise(rng, 1.6) + 0.10 * _noise(rng, 6), 0, 1)
    lit = np.clip(0.35 + 0.65 * thick + (grain - 0.5) * 0.5, 0, 1)[..., None]
    shade = ndimage.gaussian_filter(np.roll((lie > 0).astype(np.float32), (7, 5), (0, 1)), 5)[..., None]
    color *= 1 - 0.30 * shade * (1 - snow)
    color = color * (1 - snow) + (SNOW_SHADE * (1 - lit) + SNOW_LIT * lit) * snow
    laid = stand + thick * SNOW_DEEP * snow[..., 0]
    m["normal"] = _tilt(m["normal"] * (1 - snow) + np.array((0, 1.0, 0)) * snow, laid * 0.62)
    m["height"] = h + laid
    m["color"] = np.clip(color, 0, 1)
    m["rough"] = 0.40 * (1 - snow[..., 0]) + 0.82 * snow[..., 0]
    return m
