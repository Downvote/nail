"""How each look paints a texel, from where it sits in 3D.

`paint(look, ...)` gives a texel's colour (0..1) from its place in the
model (`P`), in its chart's own space (`L`: a plank's grain runs along its
x), its normal (`N`) and its layout (`uv`, studs). `worn(look, ...)` is
how the same texel looks where an edge has worn (bare wood, rubbed metal,
frayed cloth). The bake (tools/stall/stallbake.py) blends the two by how near
an outside edge the texel is, then darkens the hollows.

Everything here is soft and broad: grain and folds darken, nothing is a
thin bright line (request: "Avoid using these types of streaks
everywhere").
"""

from __future__ import annotations

import math

import numpy as np

# The ViewportFrames' light comes from the upper left, in front (its
# LightDirection, reversed): highlights painted into metal and glass sit
# where that light would catch them.
LIGHT = np.array([-0.55, 1.0, 0.7])
LIGHT = LIGHT / np.linalg.norm(LIGHT)


def hexrgb(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], float) / 255


def col(v) -> np.ndarray:
    return hexrgb(v) if isinstance(v, str) else np.asarray(v, float)


# ---------------------------------------------------------------- noise


def _hash(ix: np.ndarray, iy: np.ndarray, iz: np.ndarray, seed: int) -> np.ndarray:
    with np.errstate(over="ignore"):
        h = (ix.astype(np.int64).astype(np.uint32) * np.uint32(0x8DA6B343)) ^ \
            (iy.astype(np.int64).astype(np.uint32) * np.uint32(0xD8163841)) ^ \
            (iz.astype(np.int64).astype(np.uint32) * np.uint32(0xCB1AB31F)) ^ \
            np.uint32((seed * 0x9E3779B9) & 0xFFFFFFFF)
        h ^= h >> np.uint32(15)
        h *= np.uint32(0x2C1B3C6D)
        h ^= h >> np.uint32(12)
        h *= np.uint32(0x297A2D39)
        h ^= h >> np.uint32(15)
    return h.astype(np.float64) / 4294967296.0


def noise(p: np.ndarray, seed: int = 0) -> np.ndarray:
    """Smooth value noise in 0..1 at points p (n, 3)."""
    p = np.asarray(p, float)
    i = np.floor(p)
    f = p - i
    w = f * f * f * (f * (f * 6 - 15) + 10)
    ix, iy, iz = i[:, 0], i[:, 1], i[:, 2]
    out = 0.0
    for dx in (0, 1):
        wx = w[:, 0] if dx else 1 - w[:, 0]
        for dy in (0, 1):
            wy = w[:, 1] if dy else 1 - w[:, 1]
            for dz in (0, 1):
                wz = w[:, 2] if dz else 1 - w[:, 2]
                out = out + wx * wy * wz * _hash(ix + dx, iy + dy, iz + dz, seed)
    return out


def fbm(p: np.ndarray, octaves: int = 4, seed: int = 0, gain: float = 0.5) -> np.ndarray:
    """Layered noise, 0..1 (about 0.5 on average)."""
    total, amp, norm = 0.0, 1.0, 0.0
    q = np.asarray(p, float)
    for o in range(octaves):
        total = total + amp * noise(q, seed + 17 * o)
        norm += amp
        amp *= gain
        # turned a little each octave, so the layers' grids don't line up
        q = q @ np.array([[0.0, 1.6, 1.2], [-1.6, 0.72, -0.96], [-1.2, -0.96, 1.28]]) * 1.25
    return total / norm


def smooth(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t) -> np.ndarray:
    t = np.asarray(t, float)
    if t.ndim == 1:
        t = t[:, None]
    return a * (1 - t) + b * t


def grey(c: np.ndarray) -> np.ndarray:
    return (c @ np.array([0.3, 0.55, 0.15]))[:, None]


# ---------------------------------------------------------------- looks


def paint(look: str, P: np.ndarray, L: np.ndarray, N: np.ndarray, uv: np.ndarray, prm: dict) -> np.ndarray:
    n = len(P)
    seed = int(prm.get("seed", 0))
    if look == "wood":
        light, dark = col(prm.get("light", "#C9783F")), col(prm.get("dark", "#7A3F1E"))
        freq = float(prm.get("rings", 3.2))
        # the log's heart, off to one side and below, so rings show as
        # broad gentle bands along the board
        rng = np.random.default_rng(seed)
        oy, oz = rng.uniform(-2.5, -1.2), rng.uniform(-1.5, 1.5)
        # the log lies a little askew in the board, so its rings drift
        # across the face along the length instead of running dead straight
        ty, tz = rng.uniform(-0.05, 0.05, 2)
        warp = (fbm(L * np.array([0.35, 2.2, 2.2]) + seed, 3, seed) - 0.5) * 0.9
        r = np.hypot(L[:, 1] - oy - L[:, 0] * ty, L[:, 2] - oz - L[:, 0] * tz) + warp
        ring = 0.5 + 0.5 * np.sin(r * freq * 2 * np.pi)
        ring = smooth(0.15, 0.95, ring)
        broad = fbm(L * np.array([0.25, 1.1, 1.1]) + 3.1 * seed, 3, seed + 5)
        tone = np.clip(0.55 * ring + 0.45 * broad, 0, 1)
        c = mix(dark, light, 0.25 + 0.6 * tone)
        # a thin darker line in each ring, fading in and out over studs
        ph = np.mod(r * freq, 1.0)
        line = np.exp(-(((ph - 0.5) / 0.07) ** 2))
        fade = smooth(0.4, 0.7, fbm(L * np.array([0.3, 1.0, 1.0]) + 7.7 * seed, 2, seed + 13))
        c *= (1 - 0.2 * line * fade)[:, None]
        # fibres along the grain, long ones: they only darken, faintly
        fib = fbm(L * np.array([0.12, 14.0, 14.0]) + seed * 1.7, 3, seed + 9)
        c *= (1 - 0.1 * smooth(0.45, 0.8, fib))[:, None]
        # each board its own shade
        c *= float(prm.get("tint", 1.0)) * (0.93 + 0.14 * rng.random())
        return np.clip(c, 0, 1)
    if look == "paint":
        base = col(prm.get("color", "#B03A2E"))
        v = fbm(P * 3.0 + seed, 4, seed)
        c = base * (0.9 + 0.2 * v)[:, None]
        return np.clip(c, 0, 1)
    if look == "cloth":
        base = col(prm.get("color", "#2E8C8C"))
        big = fbm(P * np.array([1.2, 1.2, 1.2]) + seed, 3, seed)
        weave = noise(np.stack([uv[:, 0] * 40, uv[:, 1] * 40, np.zeros(n)], 1), seed + 3)
        c = base * (0.92 + 0.12 * big + 0.025 * (weave - 0.5))[:, None]
        return np.clip(c, 0, 1)
    if look == "metal":
        base = col(prm.get("color", "#E0A93A"))
        light = col(prm.get("light", "#FFE9A0"))
        dark = col(prm.get("dark", "#8A5A16"))
        # a painted reflection: sky above, warm ground below, a band
        # between; the light's own catch on top
        up = N[:, 1]
        c = mix(dark, base, smooth(-0.7, 0.35, up))
        c = mix(c, light, 0.55 * smooth(0.55, 0.98, up))
        catch = np.clip(N @ LIGHT, 0, 1) ** 6
        c = mix(c, light, 0.6 * catch)
        smudge = fbm(P * 5.0 + seed, 3, seed)
        c *= (0.92 + 0.12 * smudge)[:, None]
        return np.clip(c, 0, 1)
    if look == "iron":
        base = col(prm.get("color", "#4A4440"))
        rust = col(prm.get("rust", "#7A4426"))
        v = fbm(P * 2.5 + seed, 4, seed)
        spots = smooth(0.58, 0.75, fbm(P * 4.0 + seed * 3, 3, seed + 1))
        c = base * (0.85 + 0.3 * v)[:, None]
        c = mix(c, rust, 0.55 * spots)
        c = mix(c, base * 1.5, 0.25 * smooth(0.5, 0.95, N[:, 1]))
        return np.clip(c, 0, 1)
    if look == "glass":
        tint = col(prm.get("color", "#CFEFEA"))
        if prm.get("below"):
            # tinted like what it holds up to its level, so the glass does
            # not pale what shows through it
            under = 1 - smooth(prm["below_y"] - 0.04, prm["below_y"] + 0.04, P[:, 1])
            tint = mix(np.broadcast_to(tint, P.shape), col(prm["below"]), under)
        rim = 1 - np.abs(N[:, 2])
        c = mix(tint, np.ones(3), 0.35 * rim)
        catch = np.clip(N @ LIGHT, 0, 1) ** 12
        return np.clip(mix(c, np.ones(3), 0.8 * catch), 0, 1)
    if look == "liquid":
        base = col(prm.get("color", "#F08A1C"))
        deep = col(prm.get("deep", "#B4410E"))
        v = fbm(P * 2.2 + seed, 3, seed)
        # lighter where it faces you, deeper round its sides and below
        face = smooth(-0.2, 0.9, N[:, 2]) * smooth(-0.9, 0.4, N[:, 1])
        c = mix(deep, base, 0.35 + 0.55 * face + 0.1 * v)
        return np.clip(c, 0, 1)
    if look == "sand":
        base = col(prm.get("color", "#3FC4B6"))
        grain = noise(P * 60.0 + seed, seed)
        big = fbm(P * 4.0 + seed, 3, seed + 1)
        c = base * (0.86 + 0.18 * big + 0.12 * (grain - 0.5))[:, None]
        return np.clip(c, 0, 1)
    if look == "gem":
        base = col(prm.get("color", "#27C6C0"))
        light = col(prm.get("light", "#B8FFF6"))
        dark = col(prm.get("dark", "#0C6B73"))
        # each facet its own brightness (its normal, hashed)
        k = np.round(N * 7)
        facet = _hash(k[:, 0], k[:, 1], k[:, 2], seed)
        c = mix(dark, base, 0.35 + 0.65 * facet)
        catch = np.clip(N @ LIGHT, 0, 1) ** 4
        return np.clip(mix(c, light, 0.7 * catch), 0, 1)
    if look == "straw":
        base = col(prm.get("color", "#E2B85A"))
        fib = fbm(P * np.array([2.0, 18.0, 2.0]) + seed, 3, seed)
        fib2 = fbm(P * np.array([18.0, 2.0, 2.0]) + seed * 2, 3, seed + 3)
        c = base * (0.78 + 0.18 * fib + 0.14 * fib2)[:, None]
        return np.clip(c, 0, 1)
    if look == "cork":
        base = col(prm.get("color", "#B9875A"))
        dots = smooth(0.62, 0.75, noise(P * 40.0 + seed, seed))
        c = base * (0.95 + 0.1 * fbm(P * 6.0, 3, seed))[:, None]
        c = mix(c, base * 0.6, 0.6 * dots)
        return np.clip(c, 0, 1)
    if look == "paper":
        base = col(prm.get("color", "#F1E2B8"))
        v = fbm(P * 4.0 + seed, 3, seed)
        c = base * (0.92 + 0.1 * v)[:, None]
        mark = prm.get("mark")
        if mark:
            inside = decal(mark, uv, prm)
            c = mix(c, col(prm.get("ink", "#D9481C")), inside)
        return np.clip(c, 0, 1)
    if look == "stone":
        # dressed stone, after the courtyard's: soft broad blotches, a fine
        # grain, a few darker flecks; lighter on its tops
        base = col(prm.get("color", "#A690B0"))
        big = fbm(P * 1.3 + seed, 3, seed)
        grain = noise(P * 22.0 + seed, seed + 2)
        flecks = smooth(0.7, 0.8, noise(P * 9.0 + seed * 5, seed + 4))
        c = base * (0.86 + 0.22 * big + 0.06 * (grain - 0.5))[:, None]
        c *= (1 - 0.16 * flecks)[:, None]
        c = mix(c, base * 1.12, 0.3 * smooth(0.6, 0.98, N[:, 1]))
        return np.clip(c, 0, 1)
    if look == "flat":
        return np.tile(col(prm.get("color", "#FFFFFF")), (n, 1))
    raise ValueError(f"no look {look}")


def worn(look: str, c: np.ndarray, P: np.ndarray, prm: dict) -> np.ndarray:
    """How texels of colour c look worn down to the bare stuff."""
    if look == "wood":
        raw = col(prm.get("raw", "#E0A86C"))
        # bare wood, a little of the board's own tone left in it
        return np.clip(mix(c, raw * (0.8 + 0.5 * grey(c)), 0.7), 0, 1)
    if look == "paint":
        return mix(c, col(prm.get("under", "#C08A55")), 0.8)
    if look == "cloth":
        return np.clip(mix(c, c * 1.25 + 0.06, 0.7), 0, 1)
    if look == "metal":
        return np.clip(mix(c, col(prm.get("light", "#FFE9A0")), 0.55), 0, 1)
    if look == "iron":
        return np.clip(mix(c, col(prm.get("bare", "#9A948C")), 0.7), 0, 1)
    if look == "cork":
        return np.clip(c * 1.12, 0, 1)
    if look == "stone":
        return np.clip(mix(c, col(prm.get("light", "#D9CADF")), 0.5), 0, 1)
    return c


def decal(mark: str, uv: np.ndarray, prm: dict) -> np.ndarray:
    """A shape painted in a chart's own layout (studs): 1 inside."""
    cx, cy = prm.get("mark_at", (0.0, 0.0))
    s = float(prm.get("mark_size", 0.3))
    x = (uv[:, 0] - cx) / s
    y = (uv[:, 1] - cy) / s
    if mark == "bolt":
        # a lightning bolt: two slanted bars offset, pointed ends
        pts = np.array([[0.15, 1.0], [-0.45, -0.05], [-0.02, -0.05], [-0.2, -1.0], [0.48, 0.2], [0.05, 0.2], [0.3, 1.0]])
        return _inside_soft(x, y, pts, 0.04)
    if mark == "hammers":
        # two hammers crossed, heads up
        handle = np.array([[-0.07, -0.95], [0.07, -0.95], [0.07, 0.5], [-0.07, 0.5]])
        head = np.array([[-0.4, 0.42], [0.3, 0.42], [0.42, 0.5], [0.42, 0.78], [0.3, 0.86], [-0.4, 0.86]])
        out = np.zeros(len(x))
        for a in (math.radians(38), math.radians(-38)):
            ca, sa = math.cos(a), math.sin(a)
            # the shape turned by a: sample the point turned back
            xr, yr = ca * x + sa * y, -sa * x + ca * y
            hx = xr if a > 0 else -xr  # the second hammer mirrored, its face outward too
            out = np.maximum(out, np.maximum(_inside_soft(hx, yr, handle, 0.04), _inside_soft(hx, yr, head, 0.04)))
        return out
    if mark == "anvil":
        pts = np.array([[-1.0, 0.55], [0.75, 0.55], [0.75, 0.25], [0.35, 0.1], [0.28, -0.3], [0.6, -0.52],
                        [0.6, -0.7], [-0.6, -0.7], [-0.6, -0.52], [-0.28, -0.3], [-0.35, 0.1], [-0.62, 0.22],
                        [-0.85, 0.36]])
        return _inside_soft(x, y, pts, 0.04)
    if mark == "keyhole":
        ring = smooth(-0.04, 0.04, 0.3 - np.hypot(x, y - 0.25))
        slot = _inside_soft(x, y, np.array([[-0.13, 0.15], [0.13, 0.15], [0.22, -0.7], [-0.22, -0.7]]), 0.04)
        return np.maximum(ring, slot)
    raise ValueError(mark)


def _inside_soft(x: np.ndarray, y: np.ndarray, poly: np.ndarray, soft: float) -> np.ndarray:
    """1 inside the polygon, 0 outside, softened over `soft` near its edge."""
    inside = np.zeros(len(x), bool)
    dmin = np.full(len(x), np.inf)
    n = len(poly)
    for i in range(n):
        ax, ay = poly[i]
        bx, by = poly[(i + 1) % n]
        cond = ((ay > y) != (by > y)) & (x < (bx - ax) * (y - ay) / (by - ay + 1e-12) + ax)
        inside ^= cond
        ex, ey = bx - ax, by - ay
        t = np.clip(((x - ax) * ex + (y - ay) * ey) / (ex * ex + ey * ey), 0, 1)
        d = np.hypot(x - ax - t * ex, y - ay - t * ey)
        dmin = np.minimum(dmin, d)
    sd = np.where(inside, dmin, -dmin)
    return smooth(-soft, soft, sd)
