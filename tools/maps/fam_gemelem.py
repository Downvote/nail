"""Gems and elemental stones (tools/catalogue.py, families gem and
elemental), painted as solid stuff like the first fifty (materials.py,
more.py).

Clear crystals are painted as if seen into: fractures, flames, sparks and
cores sit at a depth under the face and fade with it. Fire, storm and
lightning glow only from things in the stone (molten pockets under a
crust, glowing pores, charged crystals, fused glass, embers), never from
lines drawn across it. Emblems the catalogue asks for (a snowflake, a moon,
a clock face, a star of light) sit on the faces looking along Y: the
slab's top, a hammer's cheeks; frost, grass and moss gather on whatever
faces up (+Y on a slab, -Z on a hammer).
"""

from __future__ import annotations

import numpy as np
from scipy.spatial import cKDTree

from materials import _ones, gem, gem_weather, metal_weather, recipe, stone_weather
from more import hue, ice_body
from noise import Noise, hash01, smoothstep
from paint import Out, hexc, mix, planar, ramp

# =================================================================== helpers


def _unit(v) -> np.ndarray:
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def _is_slab(s) -> bool:
    return bool(np.ptp(s.p[:, 0]) > 6.5 and np.ptp(s.p[:, 1]) < 0.8)


def _up(s) -> np.ndarray:
    """Which way is up: +Y on a slab, -Z on a hammer (its head's top)."""
    return np.array([0.0, 1.0, 0.0]) if _is_slab(s) else np.array([0.0, 0.0, -1.0])


def _cheek(s):
    """(x, z) on the faces looking along Y (a slab's top, a hammer's
    cheeks) about the middle, the radius an emblem there may have, and
    how squarely each texel faces that way."""
    sel = np.abs(s.n[:, 1]) > 0.8
    q = s.p[:, [0, 2]]
    R = 1.0
    if sel.sum() > 200:
        R = float(min(np.percentile(np.abs(q[sel, 1]), 98), np.percentile(np.abs(q[sel, 0]), 98)))
    return q, max(R, 0.2), smoothstep(0.55, 0.85, np.abs(s.n[:, 1]))


def _fbm(seed: int, p, octaves: int = 3) -> np.ndarray:
    """The same fBm field every call (Noise.fbm takes a fresh offset each
    time; a fresh Noise starts them over)."""
    return Noise(seed).fbm(p, octaves)


def _p3(q2: np.ndarray) -> np.ndarray:
    return np.column_stack([q2[:, 0], q2[:, 1], np.zeros(len(q2))])


def _segments(q2: np.ndarray, segs, step: float = 0.004, k: int = 6):
    """2D distances from points q2 to segments [(a, b, width)]: (d, w),
    each (K, k) for the k nearest samples along them."""
    pts, wid = [], []
    for a, b, w in segs:
        a = np.asarray(a, float)
        b = np.asarray(b, float)
        n = max(2, int(np.linalg.norm(b - a) / step) + 1)
        t = np.linspace(0, 1, n)[:, None]
        pts.append(a + (b - a) * t)
        wid.append(np.full(n, w))
    pts = np.concatenate(pts)
    wid = np.concatenate(wid)
    d, i = cKDTree(pts).query(q2, k=k)
    return d, wid[i]


def _stroke(q2, segs, soft: float = 1.0, step: float = 0.004) -> np.ndarray:
    """How much of each point the segments cover, 0..1 (soft-edged)."""
    if not segs:
        return np.zeros(len(q2))
    d, w = _segments(q2, segs, step)
    return np.max(np.exp(-(d / (w * soft)) ** 2), axis=1)


def _cells3(p, size: float, seed: int, jitter: float = 0.9, stretch=(1.0, 1.0, 1.0)):
    """Worley cells as Noise.cells, with the third-nearest distance too
    (where three cells meet)."""
    p = np.asarray(p, float)
    st = np.asarray(stretch, float)
    q = p / (size * st)
    lo = np.floor(q.min(0)) - 2
    hi = np.floor(q.max(0)) + 3
    g = np.stack(np.meshgrid(*[np.arange(lo[k], hi[k]) for k in range(3)], indexing="ij"), -1).reshape(-1, 3)
    gi = g.astype(np.int64)
    ids = ((gi[:, 0] * 73856093) ^ (gi[:, 1] * 19349663) ^ (gi[:, 2] * 83492791)) & 0x7FFFFFFF
    jit = np.column_stack([hash01(ids, seed + k) for k in range(3)])
    seeds = g + 0.5 + (jit - 0.5) * jitter
    d, idx = cKDTree(seeds).query(q, k=3)
    return d[:, 0], d[:, 1], d[:, 2], ids[idx[:, 0]], seeds[idx[:, 0]] * size * st


def _planes(s, rng, count: int, size: float, depth: float, jag=None, broad: float = 0.5):
    """Flat fractures inside a clear stone, seen straight into it: for each
    texel the strongest one met within `depth` studs, and how deep it is.
    Each is a disc about `size` across, its rim ragged by `jag`."""
    p, nin = s.p, -s.n
    lo, hi = p.min(0), p.max(0)
    best = np.zeros(len(p))
    deep = np.full(len(p), depth)
    which = np.zeros(len(p))
    for i in range(count):
        c = rng.uniform(lo, hi)
        k = _unit(rng.normal(size=3))
        R = size * rng.uniform(0.45, 1.0)
        rate = nin @ k
        rate = np.where(np.abs(rate) < 1e-3, 1e-3, rate)
        t = -((p - c) @ k) / rate
        hit = (t >= 0) & (t < depth)
        if not hit.any():
            continue
        tc = np.clip(t, 0, depth)
        q = p + nin * tc[:, None]
        r = np.linalg.norm(q - c, axis=1) / R
        if jag is not None:
            r = r * (1 + 0.5 * jag)
        # a sheet met square on shows broad; one met edge on, only as a hairline
        seen = smoothstep(broad - 0.2, broad + 0.15, np.abs(rate)) + 0.25 * (1 - smoothstep(0.0, 0.004, tc))
        fade = np.exp(-tc / (0.45 * depth)) * (1 - tc / depth) ** 2
        v = hit * (1 - smoothstep(0.55, 1.0, r)) * fade * rng.uniform(0.5, 1.0)
        v = v * np.clip(seen, 0, 1)
        up = v > best
        best = np.where(up, v, best)
        deep = np.where(up, t, deep)
        which = np.where(up, i / max(count - 1, 1), which)
    return best, deep, which


def _sparks(s, seed: int, size: float, density: float, radius: float, depths, fade: float):
    """Points of light inside a stone, seen at several depths, the deeper
    the dimmer and the bigger: (brightness, a tone per point)."""
    tot = np.zeros(len(s))
    tone = np.zeros(len(s))
    for i, d in enumerate(depths):
        m, ids = Noise(seed + 13 * i).specks(s.p - s.n * d, size * (1 + 0.5 * i), density, radius)
        m = m * np.exp(-d / fade)
        up = m > tot
        tot = np.where(up, m, tot)
        tone = np.where(up, hash01(ids, seed + 7), tone)
    return tot, tone


def _fern(rng, start, ang: float, length: float, width: float, level: int = 0) -> list:
    """Frost feathers: a stem wandering out from `start`, its barbs
    leaving it at sixty degrees (ice is hexagonal), theirs again."""
    segs = []
    p = np.asarray(start, float)
    step = 0.022 if level == 0 else 0.016
    n = max(2, int(length / step))
    every = (1, 2, 3)[level]
    for i in range(n):
        ang += rng.normal(0, 0.07 if level == 0 else 0.04)
        q = p + step * np.array([np.cos(ang), np.sin(ang)])
        f = i / n
        w = width * (1 - 0.65 * f)
        segs.append((p, q, w))
        if level < 2 and i % every == 0 and f < 0.92:
            for side in (-1, 1):
                if rng.random() < 0.85:
                    bl = length * (0.32 if level == 0 else 0.4) * (1 - f) ** 0.8 * rng.uniform(0.6, 1.0)
                    if bl > 0.02:
                        segs += _fern(rng, q, ang + side * np.pi / 3, bl, w * 0.55, level + 1)
        p = q
    return segs


def _snowflake(rng, R: float, c=(0.0, 0.0), rot: float = 0.0, w0: float = 0.04) -> list:
    """A stellar dendrite: six arms the same (they grew together), each
    with side branches at sixty degrees, those with twigs, round a small
    hexagonal plate."""
    c = np.asarray(c, float)
    k = int(rng.integers(4, 7))
    at = np.sort(rng.uniform(0.2, 0.85, k))
    lens = rng.uniform(0.18, 0.42, k) * (1 - at * 0.55)
    twigs = rng.uniform(0, 1, k) < 0.6
    segs = []
    for arm in range(6):
        a = rot + arm * np.pi / 3
        u = np.array([np.cos(a), np.sin(a)])
        tip = c + u * R
        segs.append((c, c + u * R * 0.5, w0 * R))
        segs.append((c + u * R * 0.5, tip, w0 * R * 0.7))
        for t, L, tw in zip(at, lens, twigs):
            base = c + u * R * t
            for side in (-1, 1):
                b = side * np.pi / 3
                d = np.array([np.cos(a + b), np.sin(a + b)])
                end = base + d * L * R
                segs.append((base, end, w0 * R * 0.55))
                if tw:
                    for tt in (0.4, 0.7):
                        mid = base + d * L * R * tt
                        segs.append((mid, mid + u * L * R * 0.3 * (1 - tt), w0 * R * 0.4))
    for i in range(6):  # the plate in the middle
        a0, a1 = rot + i * np.pi / 3 + np.pi / 6, rot + (i + 1) * np.pi / 3 + np.pi / 6
        r = R * 0.16
        segs.append((c + r * np.array([np.cos(a0), np.sin(a0)]), c + r * np.array([np.cos(a1), np.sin(a1)]),
                     w0 * R * 0.5))
    return segs


def _veins(rng, start, ang: float, steps: int, width: float, level: int = 0) -> list:
    """A forked vein: straight runs turning sharply, forking now and then,
    thinning as it goes (the way wire gold and dykes branch)."""
    segs = []
    p = np.asarray(start, float)
    for i in range(steps):
        ang += rng.normal(0, 0.45)
        L = rng.uniform(0.04, 0.11)
        q = p + L * np.array([np.cos(ang), np.sin(ang)])
        segs.append((p, q, width))
        width *= 0.975
        if level < 3 and rng.random() < 0.16 and width > 0.004:
            segs += _veins(rng, q, ang + rng.choice([-1, 1]) * rng.uniform(0.35, 0.8), int(steps * 0.45),
                           width * 0.6, level + 1)
        p = q
    return segs


def _hexd(q2) -> np.ndarray:
    """Distance to the middle in a hexagonal norm (flats across)."""
    x, y = q2[:, 0], q2[:, 1]
    return np.maximum.reduce([np.abs(y), np.abs(0.866 * x + 0.5 * y), np.abs(0.866 * x - 0.5 * y)])


def _turned(q2, a: float) -> np.ndarray:
    c, s_ = np.cos(a), np.sin(a)
    return np.column_stack([q2[:, 0] * c - q2[:, 1] * s_, q2[:, 0] * s_ + q2[:, 1] * c])


def _kd(p, seed: int, size: float, levels: int = 16):
    """Space cut into boxes by planes square to the axes, each box cut
    near its middle across its longest side, down to about `size`:
    (box id, box low corner, box high corner) per point."""
    K = len(p)
    lo = np.tile(p.min(0) - 0.01, (K, 1))
    hi = np.tile(p.max(0) + 0.01, (K, 1))
    node = np.ones(K, np.int64)
    ar = np.arange(K)
    for _ in range(levels):
        ext = hi - lo
        big = ext.max(1) > size
        if not big.any():
            break
        order = np.argsort(-ext, axis=1)
        axis = np.where(hash01(node, seed + 1) < 0.8, order[:, 0], order[:, 1])
        cut = lo[ar, axis] + (0.36 + 0.28 * hash01(node, seed)) * ext[ar, axis]
        right = p[ar, axis] > cut
        a = big & right
        b = big & ~right
        lo[ar[a], axis[a]] = cut[a]
        hi[ar[b], axis[b]] = cut[b]
        node = np.where(big, node * 2 + right, node)
    return node, lo, hi


def _rimfrost(s, N, reach: float, strength: float) -> np.ndarray:
    """Frost feathers creeping in from some stretches of the edges (as
    more.frost, kept finite where it does not reach)."""
    fern = N.ridged(N.warp(s.p, 0.01, 20.0, 2) * 60, 3)
    patch = smoothstep(-0.1, 0.5, N.fbm(s.p * 1.3, 3))
    m = smoothstep(reach * patch + 1e-3, 0.0, s.edge - 0.04 * fern) * smoothstep(0.72, 0.92, fern)
    rim = smoothstep(0.02, 0.0, s.edge) * 0.4
    return np.clip(np.nan_to_num(m * strength * patch) + rim, 0, 1)


# =================================================================== gems (rare)


@recipe("aquamarine")
def aquamarine(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#2A8A9C"), (0.4, "#52B8C6"), (0.75, "#82D6DC"), (1, "#C8F2F0")],
                      grain=0.7, cloud=0.12)
    # a bundle of long hexagonal prisms along the length, each its own
    # depth of colour, its six faces catching the light differently
    d1, d2, ids, cen = N.cells(p, 0.5, 0.85, (12.0, 1.0, 1.0))
    t = hash01(ids, N.seed + 1)
    rel = p - cen
    ang = np.arctan2(rel[:, 2], rel[:, 1]) + t * 2 * np.pi
    face = np.floor((ang / (2 * np.pi)) % 1.0 * 6).astype(np.int64)
    ft = hash01(ids * 7 + face, N.seed + 2)
    col = col * (0.92 + 0.14 * (t - 0.5) + 0.12 * (ft - 0.5))[:, None]
    seam = 1 - smoothstep(0.0, 0.03, d2 - d1)
    col = mix(col, hexc("#E4FCFC"), seam * 0.3)
    # growth striations down the prisms, and fine liquid "rain" along them
    stri = np.sin((p[:, 2] + 0.6 * p[:, 1]) * 260 + 4 * N.fbm(p * [0.3, 2, 2], 2))
    col = col * (1 + 0.025 * stri)[:, None]
    e1, _, eid, _ = N.cells(p, 0.025, 1.0, (40.0, 1.0, 1.0))
    rain = (1 - smoothstep(0.08, 0.2, e1)) * (hash01(eid, N.seed + 3) < 0.12)
    rain *= smoothstep(-0.2, 0.5, N.fbm(p * 0.8, 2))
    col = mix(col, hexc("#F0FFFF"), rain * 0.3)
    h = h + 0.0004 * stri - 0.002 * seam
    rgh = rgh + 0.02 * seam
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#E2FAF8")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("rosequartz")
def rosequartz(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#BC6288"), (0.4, "#DE8AAA"), (0.72, "#F0AAC2"), (1, "#FAD8E4")],
                      grain=0.8, cloud=0.45)
    # milky veils drifting through it, one layer behind another
    for d, k in ((0.08, 0.3), (0.0, 0.5)):
        q = Noise(N.seed + 11).warp(p - s.n * d, 0.3, 0.7, 3)
        veil = smoothstep(0.1, 0.85, Noise(N.seed + 12).fbm(q * [0.5, 1.4, 0.9], 5))
        col = mix(col, hexc("#FCE6EE"), veil * k)
    silk = smoothstep(0.97, 1.0, np.abs(np.sin(p @ _unit([1.0, 0.0, 0.58]) * 260 + 6 * N.fbm(p * 2, 2))))
    col = mix(col, hexc("#FFF4F8"), silk * smoothstep(0.0, 0.6, N.fbm(p * 0.9, 2)) * 0.12)
    rgh = rgh + 0.05 * smoothstep(0.2, 0.8, N.fbm(p * 1.5, 3))
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFE6EE")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("jade")
def jade(s, N):
    p = s.p
    q = N.warp(p, 0.4, 0.45, 4)
    f = N.fbm(q * [0.8, 1.3, 1.1], 5)
    swirl = 0.5 + 0.5 * np.sin(f * 7.0 + q[:, 0] * 0.5)
    mott = N.fbm(p * 2.2, 4)
    col = ramp(0.4 + 0.3 * mott + 0.25 * (swirl - 0.5),
               [(0, "#245E3C"), (0.35, "#3A8C5C"), (0.65, "#4FAE7A"), (1, "#86CC9E")])
    pale = smoothstep(0.62, 0.95, swirl) * smoothstep(-0.3, 0.4, N.fbm(p * 0.7, 3))
    col = mix(col, hexc("#B8E4C4"), pale * 0.6)
    col = mix(col, hexc("#E2F4E4"), smoothstep(0.88, 1.0, swirl) * pale * 0.5)
    # felted fibres under the polish, and a few black specks
    fib = N.fbm(N.warp(p, 0.02, 8.0, 2) * 70, 2)
    col = col * (1 + 0.035 * fib)[:, None]
    sp, _ = N.specks(p, 0.06, 0.06, 0.22)
    col = mix(col, hexc("#0E2A1A"), sp * 0.8)
    h = 0.0003 * fib + 0.0004 * pale
    rgh = 0.24 + 0.04 * fib + 0.04 * (1 - pale)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#D6EEDC", chip=0.04, reach=0.03)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("clearcrystal")
def clearcrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#8CB2DA"), (0.45, "#B8D4F2"), (0.8, "#DAEAFC"), (1, "#F4FAFF")],
                      grain=0.8, cloud=0.08)
    # internal fractures: flat sheets running in from the faces, catching
    # the light white with a thin film's colours at their rims
    jag = N.fbm(p * 2.5, 2)
    v, t, which = _planes(s, np.random.default_rng(N.seed + 3), 28, 1.4, 0.8, jag, broad=0.7)
    film = hue(which * 3.1 + t * 4 + 0.3 * N.fbm(p * 1.5, 2))
    sheet = mix(hexc("#FFFFFF"), film, 0.35 * smoothstep(0.05, 0.5, t / 0.8))
    finger = 0.55 + 0.45 * smoothstep(-0.3, 0.6, N.fbm(p * 9, 3))
    col = mix(col, sheet, np.clip(v * 0.95 * finger, 0, 1))
    trace = v * (1 - smoothstep(0.0, 0.006, t))
    h = h - 0.001 * trace
    rgh = rgh + 0.04 * trace
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#F4FAFF")
    return Out(col, h, rgh, _ones(s, 0))


# =================================================================== elemental (rare)


@recipe("froststone")
def froststone(s, N):
    p = s.p
    d1, d2, ids, _ = N.cells(p, 0.02, 1.0)
    gt = hash01(ids, N.seed)
    col = ramp(0.45 + 0.25 * N.fbm(p * 0.8, 4) + 0.2 * (gt - 0.5),
               [(0, "#566C84"), (0.5, "#7690A8"), (1, "#98B2C6")])
    col = mix(col, hexc("#34404E"), (gt > 0.92) * 0.6)
    h = 0.0008 * gt + 0.0018 * N.fbm(p * 7, 3)
    rgh = 0.8 + 0.05 * gt
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#A8BCCC", dirt=0.1)
    # frost feathers grown across it in sprays, as on a cold window
    rng = np.random.default_rng(N.seed + 7)
    q2 = planar(s)
    lo, hi = q2.min(0), q2.max(0)
    segs = []
    for _ in range(int(6 + 1.6 * np.ptp(q2[:, 0]))):
        c = rng.uniform(lo, hi)
        a0 = rng.uniform(0, 2 * np.pi)
        for _ in range(int(rng.integers(2, 5))):
            segs += _fern(rng, c + rng.normal(0, 0.05, 2), a0 + rng.normal(0, 0.7), rng.uniform(0.5, 1.3), 0.012)
    fern = _stroke(q2, segs, 1.0)
    patch = smoothstep(-0.35, 0.3, N.fbm(p * 0.5, 3))
    up = _up(s)
    top = smoothstep(0.4, 0.9, s.n @ up)
    hoar = smoothstep(0.35, 0.85, N.fbm(p * 7, 3)) * (0.25 + 0.5 * top)
    rim = _rimfrost(s, N, 0.07, 0.7)
    f = np.clip(fern * (0.45 + 0.55 * patch) + hoar * 0.4 + rim, 0, 1)
    g, gt2 = N.specks(p, 0.012, 0.3, 0.35)
    fcol = mix(hexc("#D6E8F6"), hexc("#FAFDFF"), smoothstep(0.3, 1.0, f))
    fcol = mix(fcol, hexc("#FFFFFF"), g[:, None] * 0.6)
    col = mix(col, fcol, f * 0.92)
    h = h + 0.0016 * f
    rgh = np.clip(rgh * (1 - f) + (0.55 - 0.25 * g) * f, 0, 1)
    return Out(np.clip(col, 0, 1), h, rgh, _ones(s, 0))


@recipe("oceanstone")
def oceanstone(s, N):
    p = s.p
    q = N.warp(p, 0.35, 0.45, 4)
    f = N.fbm(q * [0.4, 1.0, 0.7], 4) * 2.4 + q[:, 0] * 0.2
    k = f * 1.7
    fr = k - np.floor(k)
    crest = smoothstep(0.8, 0.95, fr) * (1 - smoothstep(0.96, 1.0, fr))
    behind = smoothstep(0.15, 0.95, fr)
    active = smoothstep(-0.3, 0.45, N.fbm(p * 0.5, 3))
    base = ramp(0.5 + 0.35 * N.fbm(p * 0.9, 4), [(0, "#0E3466"), (0.5, "#1C5A98"), (1, "#2C7EBE")])
    col = mix(base, hexc("#3CA4D6"), behind * active * 0.4)
    col = mix(col, hexc("#EEF8FF"), crest * active * 0.85)
    # foam: little orbs (the stone grew them as spheres), thickest by the crests
    d1, _, ids, _ = N.cells(p, 0.06, 0.9)
    r = 0.18 + 0.2 * hash01(ids, N.seed + 4)
    keep = hash01(ids, N.seed + 5) < 0.55 * smoothstep(0.4, 0.95, fr) * active + 0.04
    ring = np.exp(-((d1 - r) / 0.05) ** 2) * keep
    core = (1 - smoothstep(r * 0.4, r * 0.9, d1)) * keep
    col = mix(col, hexc("#9EE6FA"), core * 0.5)
    col = mix(col, hexc("#F4FCFF"), ring * 0.75)
    h = 0.0012 * crest + 0.0008 * ring + 0.0008 * N.fbm(p * 30, 2)
    rgh = 0.3 - 0.06 * crest
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#8CC8E8", dirt=0.12)
    emit = core * 0.6
    return Out(col, h, rgh, _ones(s, 0), np.clip(emit, 0, 1), (0.42, 0.88, 1.0), 0.5)


@recipe("windstone")
def windstone(s, N):
    p = s.p
    q = N.warp(p, 0.22, 0.35, 3)
    # wind-laid sand: sets of curved laminae, each set cut off by the next
    # (cross-bedding), then scoured by the wind
    g = (q @ np.array([0.05, 1.0, 0.32])) * 1.7 + 0.5 * N.fbm(p * [0.3, 0.5, 0.3], 3)
    sid = np.floor(g)
    sr = hash01((sid + 1000).astype(np.int64), N.seed)
    a = sr * 2 * np.pi
    u = q[:, 0] * np.cos(a) + q[:, 2] * np.sin(a)
    loc = g - sid
    lam = u * 1.4 + 2.2 * loc ** 1.6 * np.where(sr > 0.5, 1, -1) + 0.35 * N.fbm(q * 1.5, 3)
    ph = lam * 14 + 1.2 * N.fbm(p * 2, 2)
    band = np.sin(ph)
    bk = np.floor(ph / (2 * np.pi)).astype(np.int64)
    bt = hash01(bk + 7919 * sid.astype(np.int64), N.seed + 3)
    soft = smoothstep(-0.3, 0.7, band)
    tone = 0.45 + 0.2 * (sr - 0.5) + 0.2 * N.fbm(p * 0.6, 3) + 0.22 * (bt - 0.5)
    col = ramp(tone + 0.16 * (soft - 0.5), [(0, "#6A8C88"), (0.45, "#9ABAB2"), (0.75, "#B8D2CA"), (1, "#D8E8E0")])
    col = mix(col, hexc("#C8C4A8"), smoothstep(0.55, 0.9, bt) * smoothstep(0.0, 0.6, N.fbm(p * 0.4, 2)) * 0.5)
    fine = np.sin(lam * 70 + 2 * N.fbm(p * 4, 2))
    col = col * (1 + 0.02 * fine)[:, None]
    grain = N.fbm(p * 110, 2)
    col = col * (1 + 0.04 * grain)[:, None]
    # scallops scoured by the wind, long along it
    d1, _, _, _ = N.cells(p, 0.38, 0.9, (2.2, 1.0, 1.0))
    h = 0.009 * d1 ** 2 - 0.0035 * soft + 0.0006 * fine + 0.0004 * grain
    rgh = 0.72 + 0.06 * soft
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#D8E8E2", dirt=0.12)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("volcanicrock")
def volcanicrock(s, N):
    p = s.p
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.2, 4), [(0, "#2A2022"), (0.5, "#3E3234"), (1, "#5A4644")])
    col = mix(col, hexc("#6A3626"), smoothstep(0.2, 0.8, N.fbm(p * 0.7, 3)) * 0.35)
    col = col * (1 + 0.08 * N.fbm(p * 60, 2))[:, None]

    def pores(size, share, k):
        d1, _, ids, _ = N.cells(p, size, 1.0, (1.3, 1.0, 1.0))
        r = 0.22 + 0.32 * hash01(ids, N.seed + k)
        keep = hash01(ids, N.seed + k + 1) < share
        hole = keep * (1 - smoothstep(r * 0.82, r, d1))
        depth = keep * np.clip(1 - d1 / r, 0, 1)
        return hole, depth, hash01(ids, N.seed + k + 2)

    h1, dp1, g1 = pores(0.1, 0.42, 10)
    h2, dp2, g2 = pores(0.036, 0.5, 20)
    hole = np.maximum(h1, h2)
    hot = smoothstep(-0.3, 0.5, N.fbm(p * 0.8, 3))
    ember = np.maximum(h1 * (g1 < 0.45) * smoothstep(0.35, 0.85, dp1),
                       h2 * (g2 < 0.25) * smoothstep(0.4, 0.9, dp2)) * (0.35 + 0.65 * hot)
    col = mix(col, hexc("#120C0C"), hole * 0.85)
    col = mix(col, ramp(ember, [(0, "#5A1A0C"), (0.5, "#D2401A"), (1, "#FF8A3A")]), smoothstep(0.0, 0.3, ember))
    h = 0.004 * N.fbm(p * 8, 3) - 0.02 * dp1 * h1 - 0.008 * dp2 * h2
    rgh = 0.92 - 0.1 * ember
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#5E4C4A", dirt=0.05)
    return Out(col, h, rgh, _ones(s, 0), np.clip(ember, 0, 1), (1.0, 0.42, 0.16), 1.6)


def _soil(s, N, p):
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.5, 4) + 0.15 * N.fbm(p * 12, 2),
               [(0, "#40291A"), (0.5, "#664630"), (1, "#8C6A48")])
    d1, _, ids, _ = N.cells(p, 0.012, 1.0)
    col = col * (0.92 + 0.16 * hash01(ids, N.seed + 3))[:, None]
    return col


def _grass(s, N, p):
    """Grass seen from above: blades every way, darker down among them."""
    b1 = N.ridged(N.warp(p, 0.012, 25.0, 2) * [70, 70, 70], 2)
    b2 = N.fbm(p * 140, 2)
    blades = np.clip(0.6 * b1 + 0.3 * (b2 * 0.5 + 0.5), 0, 1)
    tone = smoothstep(-0.4, 0.6, N.fbm(p * 1.1, 3))
    col = ramp(blades * 0.8 + 0.2 * tone, [(0, "#1E3A10"), (0.4, "#3E6A1C"), (0.75, "#66A02E"), (1, "#A8C858")])
    col = mix(col, hexc("#B8B060"), smoothstep(0.6, 0.95, N.fbm(p * 0.7, 2)) * 0.25)
    return col, blades


@recipe("earthcore")
def earthcore(s, N):
    p = s.p
    up = _up(s)
    ht = p @ up
    lvl = np.percentile(ht, 99.5)
    top = smoothstep(0.45, 0.85, s.n @ up)
    col = _soil(s, N, p)
    strata = np.sin(ht * 46 + 3 * N.fbm(p * 0.8, 3)) * smoothstep(-0.2, 0.5, N.fbm(p * 2.0, 2))
    col = col * (1 + 0.03 * strata)[:, None]
    # pebbles pressed into the earth
    d1, _, ids, _ = N.cells(p, 0.15, 0.9)
    r = 0.15 + 0.3 * hash01(ids, N.seed + 5) ** 2
    keep = hash01(ids, N.seed + 6) < 0.16
    peb = keep * (1 - smoothstep(r * 0.85, r, d1))
    dome = keep * np.sqrt(np.clip(1 - (d1 / r) ** 2, 0, 1))
    pcol = ramp(hash01(ids, N.seed + 7), [(0, "#5A564E"), (0.35, "#7E776A"), (0.7, "#7A5C44"), (1, "#A89C88")])
    pcol = pcol * (0.75 + 0.3 * dome)[:, None]
    pcol = mix(pcol, col, 0.35 * smoothstep(0.0, 0.6, N.fbm(p * 30, 2)))
    col = mix(col, pcol, peb)
    h = 0.003 * N.fbm(p * 9, 3) + 0.012 * dome * peb
    rgh = 0.92 - 0.25 * peb
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#8C6A48", chip=0.07, reach=0.05, dirt=0.1)
    # grass over the top, hanging a little over its edges
    gcol, blades = _grass(s, N, p)
    hang = smoothstep(0.06, 0.0, lvl - ht + 0.025 * N.fbm(p * 12, 2)) * (1 - top)
    clump = N.fbm(p * 1.0, 4) + 0.35 * N.fbm(p * 5, 2) + 0.18 * N.fbm(p * 40, 2)
    cover = np.clip(smoothstep(-0.05, 0.3, clump) * top + hang * smoothstep(-0.3, 0.1, clump), 0, 1)
    gcol = gcol * (0.75 + 0.3 * smoothstep(-0.05, 0.6, clump))[:, None]
    cover *= 1 - smoothstep(0.55, 0.9, peb * dome) * 0.7
    col = mix(col, gcol, cover)
    h = h + cover * (0.004 + 0.004 * blades)
    rgh = np.maximum(rgh, cover * 0.9)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0, 1), _ones(s, 0))


@recipe("earthstone")
def earthstone(s, N):
    p = s.p
    up = _up(s)
    ht = p @ up
    lvl = np.percentile(ht, 99.5)
    top = smoothstep(0.35, 0.8, s.n @ up)
    bed = np.sin(ht * 30 + 2.5 * N.fbm(p * [0.4, 0.8, 0.4], 3))
    col = ramp(0.5 + 0.25 * bed + 0.2 * N.fbm(p * 0.9, 4),
               [(0, "#5E5232"), (0.4, "#7E6E44"), (0.7, "#9A8A5C"), (1, "#B8A878")])
    col = col * (1 + 0.06 * N.fbm(p * 70, 2))[:, None]
    # joints: the rock in blocks, each standing a touch proud
    q = N.warp(p, 0.04, 2.0, 2)
    d1, d2, ids, _ = N.cells(q, 0.55, 0.85)
    joint = 1 - smoothstep(0.0, 0.035, (d2 - d1) * 0.55)
    col = mix(col, hexc("#3A3220"), joint * 0.6)
    col = col * (0.94 + 0.12 * hash01(ids, N.seed + 2))[:, None]
    h = 0.006 * smoothstep(0.0, 0.08, (d2 - d1) * 0.55) + 0.002 * N.fbm(p * 10, 3) + 0.001 * bed
    rgh = 0.86
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#C8B88A", dirt=0.2)
    # cushion moss over the top, spilling over the edges
    e1, _, eid, _ = N.cells(p, 0.13, 0.9)
    dome = np.sqrt(np.clip(1 - e1 ** 2, 0, 1))
    fuzz = N.fbm(p * 120, 2)
    patch = N.fbm(p * 0.9, 4) + 0.3 * top + 0.35 * smoothstep(0.08, 0.0, lvl - ht) + 0.25 * N.fbm(p * 4, 2)
    moss = smoothstep(0.38, 0.6, patch + 0.12 * dome) * (0.3 + 0.7 * top + 0.5 * smoothstep(0.08, 0.0, lvl - ht))
    moss = np.clip(moss, 0, 1)
    mcol = ramp(0.35 + 0.4 * dome + 0.2 * fuzz + 0.1 * (hash01(eid, N.seed + 4) - 0.5),
                [(0, "#2E4214"), (0.45, "#56761E"), (0.8, "#86A232"), (1, "#B2C452")])
    col = mix(col, mcol, moss)
    h = h * (1 - moss) + moss * (0.008 + 0.006 * dome + 0.0015 * fuzz)
    rgh = np.maximum(rgh, moss * 0.95)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0, 1), _ones(s, 0))


# =================================================================== gems (epic)


@recipe("diamond")
def diamond(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#C4D2E6"), (0.5, "#E2ECF8"), (1, "#FFFFFF")], grain=0.9, cloud=0.05)
    # light thrown back by facets inside: angular patches, mostly bright,
    # a few dark, some tinted by the stone's dispersion
    q = N.warp(p, 0.02, 2.0, 2)
    d1, d2, ids, _ = N.cells(q, 0.6, 0.9)
    e1, e2, ids2, _ = N.cells(q + 3.3, 0.3, 0.9)
    tone = 0.55 * hash01(ids, N.seed) + 0.45 * hash01(ids2, N.seed + 1)
    facet = ramp(tone, [(0, "#3E4A62"), (0.25, "#98A8C2"), (0.55, "#E6EEF9"), (1, "#FFFFFF")])
    col = mix(col, facet, 0.8)
    tint = hue(hash01(ids2 * 3 + ids, N.seed + 6) + 0.3 * N.fbm(p * 0.8, 2))
    col = mix(col, tint, (hash01(ids2, N.seed + 7) < 0.12) * (0.15 + 0.15 * tone))
    edge = np.minimum(d2 - d1, (e2 - e1) * 0.6)
    col = mix(col, hexc("#FFFFFF"), (1 - smoothstep(0.0, 0.02, edge)) * 0.35)
    # fire: little flashes split into colours, most by the facet edges
    m, sid = N.specks(p, 0.06, 0.4, 0.36)
    fire = m * (1 - smoothstep(0.0, 0.16, edge)) * (hash01(sid, N.seed + 3) < 0.7)
    col = mix(col, hue(hash01(sid, N.seed + 4)), fire * 0.85)
    pin, _ = N.specks(p, 0.09, 0.04, 0.12)
    col = mix(col, hexc("#3A4050"), pin * 0.6)
    rgh = 0.03 + 0.01 * tone
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    emit = fire * 0.9 + smoothstep(0.85, 1.0, tone) * 0.15
    return Out(col, h, rgh, _ones(s, 0), np.clip(emit, 0, 1), (1.0, 1.0, 1.0), 0.7)


@recipe("blackopal")
def blackopal(s, N):
    p = s.p
    base = ramp(0.5 + 0.35 * N.fbm(p * 0.8, 4), [(0, "#0C0C1A"), (0.5, "#1A1A32"), (1, "#2A2A4A")])
    # play of colour: broad flashes rolling across it, broken into patches
    # (harlequin) and pinfire, the colour shifting as the stone turns
    q = N.warp(p, 0.18, 0.9, 4)
    shift = 0.12 * (s.n @ _unit([0.3, 0.8, 0.5]))
    hsel = 0.66 + 0.24 * N.fbm(q * 0.7, 3) + shift
    hsel = 0.45 + np.abs(((hsel - 0.45) % 0.9) - 0.45) * 1.0
    d1, d2, ids, _ = N.cells(N.warp(p, 0.12, 1.2, 3), 0.3, 1.0)
    patch = smoothstep(0.1, 0.95, hash01(ids, N.seed + 5)) ** 0.8
    hsel = hsel + 0.22 * (hash01(ids, N.seed + 6) - 0.5)
    zone = smoothstep(-0.45, 0.35, N.fbm(p * 0.55, 3))
    roll = 0.75 + 0.25 * np.sin(q @ _unit([0.6, 0.2, 0.77]) * 14 + 2 * N.fbm(q * 2, 2))
    pin, _ = N.specks(p, 0.018, 0.35, 0.35)
    play = np.clip(zone * (0.75 * patch + 0.35 * pin) * roll, 0, 1)
    col = mix(base, hue(hsel), play * 0.9)
    col = mix(col, hexc("#E0FFF0"), smoothstep(0.85, 1.0, play) * 0.2)
    h = 0.0002 * N.fbm(p * 30, 2)
    rgh = 0.04 + 0.02 * (1 - play)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#3A3A58")
    return Out(col, h, rgh, _ones(s, 0), np.clip(play * 0.4, 0, 1), (0.6, 1.0, 0.85), 0.6)


# =================================================================== elemental (epic)


@recipe("watercrystal")
def watercrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#0C3484"), (0.45, "#2264C4"), (0.75, "#3A8AE8"), (1, "#96CCFF")],
                      grain=0.6, cloud=0.1)
    # frozen ripples: rings out from where drops fell, and a swell across
    rng = np.random.default_rng(N.seed + 2)
    lo, hi = p.min(0), p.max(0)
    rip = 0.4 * np.sin(p @ _unit([0.9, 0.1, 0.4]) * 20 + 2 * N.fbm(p * 0.6, 2))
    for _ in range(5):
        c = rng.uniform(lo, hi)
        r = np.linalg.norm(p - c, axis=1)
        rip += np.cos(r * 40 - rng.uniform(0, 6)) * np.exp(-r * 1.1)
    h = h + 0.002 * rip
    # light gathered by the ripples' crests, thrown into the blue below
    caus = smoothstep(0.3, 1.4, rip) * smoothstep(-0.4, 0.5, N.fbm(p * 0.8, 3))
    col = mix(col, hexc("#B4E4FF"), caus * 0.4)
    col = mix(col, hexc("#123E92"), smoothstep(-0.3, -1.4, rip) * 0.25)
    b, _ = N.specks(p, 0.05, 0.1, 0.2)
    col = mix(col, hexc("#E8F6FF"), b * 0.5)
    deep = smoothstep(0.1, 0.8, _fbm(N.seed + 9, p * 0.6, 4))
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#DCEEFF")
    return Out(col, h, rgh, _ones(s, 0), np.clip(deep * 0.4 + caus * 0.1, 0, 1), (0.42, 0.85, 1.0), 0.5)


@recipe("frostcrystal")
def frostcrystal(s, N):
    p = s.p
    col, h, rgh = ice_body(s, N, [(0, "#78A6D6"), (0.5, "#AED2F2"), (1, "#E8F6FF")], bubbles=0.14)
    q2, R, face = _cheek(s)
    rng = np.random.default_rng(N.seed + 3)
    sel = face > 0.01
    big = np.zeros(len(s))
    small = np.zeros(len(s))
    if sel.any():
        big[sel] = _stroke(q2[sel], _snowflake(rng, R * 0.88, rot=np.pi / 2))
        segs = []
        lo, hi = q2[sel].min(0), q2[sel].max(0)
        for _ in range(int(10 + 4 * (hi[0] - lo[0]))):
            c = rng.uniform(lo, hi)
            if np.linalg.norm(c) < R * 1.05:
                continue
            segs += _snowflake(rng, rng.uniform(0.06, 0.2), c, rng.uniform(0, np.pi), 0.06)
        if segs:
            small[sel] = _stroke(q2[sel], segs) * 0.75
    flake = np.clip(np.maximum(big, small) * face, 0, 1)
    rime = 0.8 + 0.2 * N.fbm(p * 40, 2)
    col = mix(col, hexc("#F6FBFF") * rime[:, None], flake * 0.9)
    halo = smoothstep(0.0, 1.0, big * 0.6) * face
    col = mix(col, hexc("#D8EEFF"), halo * 0.2)
    h = h + 0.0015 * flake
    rgh = rgh + 0.3 * flake
    f = _rimfrost(s, N, 0.07, 0.6)
    col = mix(col, hexc("#F8FDFF"), f * 0.7)
    rgh = rgh + 0.5 * f
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0), np.clip(big * face * 0.6, 0, 1), (0.85, 0.95, 1.0), 0.5)


@recipe("flamecrystal")
def flamecrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#5A0E04"), (0.4, "#A8280C"), (0.72, "#DC4E16"), (1, "#FF8030")],
                      grain=0.6, cloud=0.1)
    # flames caught inside: tongues rising (toward -Z: the back of a slab,
    # the top of a hammer), flickering, hottest at their roots
    M = Noise(N.seed + 50)
    q = M.warp(p, 0.12, 1.6, 4)
    size, tall = 0.7, 2.0
    d1, _, ids, cen = M.cells(q, size, 0.9, (1.0, 1.0, tall))
    rel = q - cen
    t = np.clip(-rel[:, 2] / (size * tall) + 0.5, 0, 1)
    sway = 0.08 * np.sin(t * 6 + hash01(ids, N.seed + 1) * 6)
    lat = np.sqrt((rel[:, 0] + sway) ** 2 + 0.7 * rel[:, 1] ** 2)
    split = 0.65 + 0.7 * smoothstep(-0.5, 0.6, M.fbm(q * [3.0, 3.0, 0.9], 3))
    wid = size * 0.5 * (1 - t) ** 0.7 * smoothstep(0.0, 0.45, t) * split
    tongue = 1 - smoothstep(wid * 0.3, wid, lat)
    inner = 1 - smoothstep(wid * 0.05, wid * 0.5, lat)
    lit = 0.3 + 0.7 * hash01(ids, N.seed + 2)
    deep = smoothstep(-0.6, 0.5, M.fbm(p * 0.8, 2))
    fl = np.clip(tongue * lit * (0.5 + 0.5 * deep), 0, 1)
    col = mix(col, hexc("#FF8E2C"), fl * 0.7)
    col = mix(col, hexc("#FFD27A"), inner * lit * deep * 0.6)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFD8B0")
    emit = np.clip(0.15 + fl * 0.7 + inner * lit * deep * 0.3, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (1.0, 0.62, 0.22), 1.3)


@recipe("blazestone")
def blazestone(s, N):
    p = s.p
    # the stone itself red hot: granular, hottest in broad patches and down
    # in its pits, cooled dark flakes lying on the high points
    d1, _, ids, _ = N.cells(p, 0.025, 1.0)
    gt = hash01(ids, N.seed)
    heat = smoothstep(-0.45, 0.55, N.fbm(p * 0.8, 4)) * 0.75 + 0.25 * N.fbm(p * 4, 3)
    heat = np.clip(heat + 0.08 * (gt - 0.5), 0, 1)
    hot = ramp(heat, [(0, "#8A1E0C"), (0.35, "#D23E14"), (0.65, "#F2701E"), (0.88, "#FFA040"), (1, "#FFD278")])
    q = N.warp(p, 0.08, 1.5, 3)
    e1, e2, fid, _ = N.cells(q, 0.34, 0.9)
    keep = hash01(fid, N.seed + 3) < 0.35 + 0.6 * (1 - heat)
    shrink = 0.05 + 0.09 * hash01(fid, N.seed + 2) + 0.03 * N.fbm(p * 8, 2)
    flake = keep * smoothstep(shrink * 0.6, shrink, (e2 - e1) * 0.34)
    fcol = ramp(0.5 + 0.4 * N.fbm(p * 6, 3), [(0, "#3A1610"), (0.6, "#5E2418"), (1, "#7E3420")])
    fcol = mix(fcol, hexc("#B8401A"), (1 - smoothstep(shrink, shrink * 2.5, (e2 - e1) * 0.34)) * 0.6)
    col = mix(hot, fcol, flake)
    pits, _ = N.specks(p, 0.05, 0.3, 0.35)
    col = mix(col, hexc("#FFD890"), pits * (1 - flake) * 0.5)
    h = 0.008 * flake + 0.002 * N.fbm(p * 12, 3) - 0.004 * pits + 0.0006 * gt
    rgh = 0.75 + 0.15 * flake - 0.15 * heat * (1 - flake)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#E06A2A", dirt=0.04)
    emit = (0.15 + 0.85 * heat) * (1 - flake) + pits * (1 - flake) * 0.3 + 0.08 * flake
    return Out(col, h, rgh, _ones(s, 0), np.clip(emit, 0, 1), (1.0, 0.5, 0.16), 1.5)


@recipe("emberstone")
def emberstone(s, N):
    p = s.p
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.2, 4), [(0, "#160C0A"), (0.5, "#2E1612"), (1, "#4E2618")])
    # charred: the surface checked into small blocks, soot in the checks
    q = N.warp(p, 0.03, 3.0, 2)
    d1, d2, ids, _ = N.cells(q, 0.11, 0.9, (1.5, 1.0, 1.0))
    check = 1 - smoothstep(0.0, 0.05, d2 - d1)
    col = col * (0.85 + 0.25 * hash01(ids, N.seed + 1))[:, None]
    col = mix(col, hexc("#0A0606"), check * 0.7)
    ash = smoothstep(0.5, 0.9, N.fbm(p * 1.3, 4)) * (1 - check)
    col = mix(col, hexc("#7E7672"), ash * 0.4)
    # embers: grains still alight, gathered in drifts
    drift = smoothstep(-0.15, 0.55, N.fbm(p * 0.9, 3))
    m1, i1 = N.specks(p, 0.022, 0.3, 0.42)
    m2, i2 = N.specks(p + 7.0, 0.07, 0.12, 0.34)
    e = np.maximum(m1 * (0.4 + 0.6 * hash01(i1, N.seed + 2)), m2) * drift
    halo, _ = N.specks(p, 0.022, 0.3, 0.9)
    col = mix(col, hexc("#5A1A0A"), halo * drift * 0.5)
    col = mix(col, ramp(e, [(0, "#6A1A06"), (0.45, "#E0501A"), (1, "#FFB050")]), smoothstep(0.0, 0.4, e))
    h = 0.003 * N.fbm(p * 10, 3) - 0.005 * check + 0.001 * ash
    rgh = 0.9 - 0.2 * e
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#3A2220", dirt=0.05)
    return Out(col, h, rgh, _ones(s, 0), np.clip(e * 1.1, 0, 1), (1.0, 0.42, 0.1), 1.6)


@recipe("lavastone")
def lavastone(s, N):
    p = s.p
    # crust rafts on molten rock: where they have drifted apart the melt
    # shows in rounded pools, part skinned over; where they still touch, a
    # dark joint
    q = N.warp(p, 0.1, 1.0, 3)
    d1, d2, ids, _ = N.cells(q, 0.55, 0.95)
    gap = (d2 - d1) * 0.55
    joint = 1 - smoothstep(0.0, 0.01, gap)
    pf = _fbm(N.seed + 20, p * 0.75, 4) + 0.07 * (1 - smoothstep(0.0, 0.05, gap))
    t0 = 0.3
    pool = smoothstep(t0, t0 + 0.05, pf)
    inner = smoothstep(t0 + 0.02, t0 + 0.2, pf)
    lip = np.exp(-np.maximum(t0 - pf, 0) / 0.05) * (1 - pool)
    # the crust: lumpy, blistered, each raft a little different
    lump = N.fbm(q * 5, 4)
    ves, _ = N.specks(p, 0.022, 0.5, 0.45)
    tone = 0.45 + 0.28 * lump + 0.12 * N.fbm(p * 22, 2) + 0.12 * (hash01(ids, N.seed + 1) - 0.5)
    crust = ramp(tone, [(0, "#120A0A"), (0.5, "#2C1A18"), (1, "#4E3029")])
    crust = mix(crust, hexc("#080404"), ves * 0.7)
    crust = mix(crust, hexc("#6A2412"), lip * 0.6)
    # the melt: dark skin floating on it near the edges, brightest deep in
    skin = smoothstep(0.1, 0.55, _fbm(N.seed + 21, q * 6, 3) + 0.5 * (1 - inner)) * 0.85
    heat = (1 - skin) * (0.45 + 0.55 * inner)
    mcol = ramp(heat, [(0, "#2A0E08"), (0.3, "#8A240A"), (0.6, "#E05414"), (0.85, "#FF9A30"), (1, "#FFD070")])
    col = mix(crust, mcol, pool)
    col = mix(col, hexc("#060303"), joint * (1 - pool) * 0.7)
    h = (0.012 * (1 - pool) * smoothstep(0.0, 0.04, gap) + 0.003 * lump * (1 - pool) - 0.0012 * ves
         + 0.0025 * skin * pool)
    rgh = 0.86 - 0.45 * pool * (1 - skin)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#3C2420", dirt=0.05)
    emit = pool * heat + 0.1 * lip
    return Out(col, h, rgh, _ones(s, 0), np.clip(emit, 0, 1), (1.0, 0.38, 0.08), 1.8)


@recipe("stormstone")
def stormstone(s, N):
    p = s.p
    d1, _, ids, _ = N.cells(p, 0.02, 1.0)
    col = ramp(0.5 + 0.25 * N.fbm(p * 0.9, 4) + 0.12 * (hash01(ids, N.seed) - 0.5),
               [(0, "#5A587E"), (0.5, "#6E6E9C"), (1, "#8A88B4")])
    # storm clouds in the stone (as plumes in agate): billows with their
    # tops lit and their bellies dark, swirled about an eye
    rot = N.warp(p, 0.7, 0.35, 4)
    L = _unit([-0.5, 0.45, -0.75]) * 0.07

    def dens(x):
        return _fbm(N.seed + 30, x * [0.55, 0.8, 0.7], 5) + 0.18 * np.abs(_fbm(N.seed + 31, x * 2.2, 3)) - 0.05

    d0 = dens(rot)
    dl = dens(rot + L)
    cloud = smoothstep(-0.12, 0.42, d0)
    lit = smoothstep(0.0, 0.1, d0 - dl) * smoothstep(-0.15, 0.1, d0) * (1 - 0.5 * cloud)
    shade = smoothstep(0.0, 0.12, dl - d0) * cloud
    col = mix(col, hexc("#34324E"), cloud * 0.7)
    col = mix(col, hexc("#201E34"), shade * 0.5)
    col = mix(col, hexc("#CCC8EC"), lit * 0.7)
    # charged grains: violet glints in the thick of the clouds
    sp, st = _sparks(s, N.seed + 40, 0.035, 0.12, 0.3, (0.0, 0.05), 0.06)
    sp = sp * smoothstep(0.3, 0.7, cloud) * (st < 0.8)
    col = mix(col, hexc("#D8CCFF"), sp)
    h = 0.0012 * N.fbm(p * 20, 2) + 0.0008 * lit - 0.0008 * cloud
    rgh = 0.44 + 0.08 * cloud
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#A4A2C8", dirt=0.12)
    return Out(col, h, rgh, _ones(s, 0), np.clip(sp, 0, 1), (0.74, 0.66, 1.0), 1.3)


@recipe("thunderstone")
def thunderstone(s, N):
    p = s.p
    fine = N.fbm(p * 60, 2)
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.0, 4) + 0.08 * fine, [(0, "#1C1434"), (0.5, "#30265A"), (1, "#4A3A7C")])
    # muted mineral veins (violet quartz and fluorite) wandering through,
    # each pinching and swelling, with thin veinlets off them; the charge
    # sits in round crystal vugs scattered through the rock (nothing along
    # the veins glows: no streaks)
    rng = np.random.default_rng(N.seed + 50)
    q2 = planar(s)
    lo, hi = q2.min(0) - 0.3, q2.max(0) + 0.3
    span = float(np.linalg.norm(hi - lo))
    segs = []
    for k in range(int(3 + 0.8 * np.ptp(q2[:, 0]))):
        ang = (0.35 if k % 2 else -0.5) + rng.normal(0, 0.2) + (np.pi / 2 if k % 4 == 3 else 0.0)
        u = np.array([np.cos(ang), np.sin(ang)])
        pt = rng.uniform(lo, hi) - u * span * 0.5
        w0 = rng.uniform(0.012, 0.04)
        n = int(span / 0.05)
        ph = rng.uniform(0, 6.3)
        for i in range(n):
            ang += rng.normal(0, 0.12)
            ang2 = ang + rng.normal(0, 0.1)
            q = pt + 0.05 * np.array([np.cos(ang2), np.sin(ang2)])
            w = w0 * (0.35 + 0.65 * (0.5 + 0.5 * np.sin(i * 0.37 + ph)) ** 1.5)
            segs.append((pt, q, w))
            if rng.random() < 0.025:
                segs += _veins(rng, q, ang2 + rng.choice([-1, 1]) * rng.uniform(0.6, 1.2), 7, w * 0.45, 2)
            pt = q
    d, w = _segments(q2, segs, 0.005, 4)
    dn = np.min(d / w, axis=1)
    vein = 1 - smoothstep(0.6, 1.0, dn * (1 + 0.3 * N.fbm(p * 30, 2)))
    vcol = ramp(0.5 + 0.4 * N.fbm(p * 15, 2), [(0, "#5E4E8E"), (0.5, "#76669E"), (1, "#9282B8")])
    col = mix(col, vcol, vein * 0.8)
    # bleached halo in the rock beside them
    halo = (1 - smoothstep(1.0, 4.0, dn)) * (1 - vein)
    col = mix(col, hexc("#5A4A8A"), halo * 0.3)
    m, sid = N.specks(p, 0.2, 0.12, 0.36)
    glint = m * (0.6 + 0.4 * hash01(sid, N.seed + 51)) * (1 - 0.5 * vein)
    col = mix(col, ramp(glint, [(0, "#B8A0F0"), (1, "#FAF4FF")]), smoothstep(0.0, 0.3, glint))
    h = 0.0012 * vein + 0.0006 * fine + 0.0015 * glint
    rgh = 0.62 - 0.3 * vein
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#6A5A96", dirt=0.12)
    return Out(col, h, rgh, _ones(s, 0), np.clip(glint, 0, 1), (0.78, 0.66, 1.0), 1.4)


@recipe("windcrystal")
def windcrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#6CC2D0"), (0.5, "#A8E6EE"), (1, "#E4FCFF")], grain=0.7, cloud=0.15)
    # wind caught in it: misty veils drawn out along the way the air
    # swirled as it froze, at two depths, with a few strings of bubbles
    veil = np.zeros(len(s))
    for depth, k in ((0.12, 0.6), (0.0, 1.0)):
        x = p - s.n * depth
        sw = N.warp(x, 0.5, 0.35, 3)
        a = 0.9 * _fbm(N.seed + 60 + int(depth * 100), x * 0.3, 2)
        u = sw[:, 0] * np.cos(a) + sw[:, 2] * np.sin(a)
        v = -sw[:, 0] * np.sin(a) + sw[:, 2] * np.cos(a)
        st = np.column_stack([u * 0.9, sw[:, 1] * 3, v * 9])
        f = _fbm(N.seed + 62 + int(depth * 100), st, 4)
        gate = smoothstep(-0.1, 0.45, _fbm(N.seed + 64 + int(depth * 100), x * 0.6, 2))
        veil = np.maximum(veil, smoothstep(0.05, 0.6, f) * gate * k)
    bub, _ = N.specks(N.warp(p, 0.3, 0.35, 3), 0.018, 0.5, 0.35)
    bub = bub * smoothstep(0.25, 0.6, veil)
    col = mix(col, hexc("#F2FEFF"), veil * 0.4 + bub * 0.5)
    h = h + 0.0004 * bub
    rgh = rgh + 0.05 * veil
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#F4FFFF")
    # only the round bubbles glow, faintly (the veils would read as streaks)
    return Out(col, h, rgh, _ones(s, 0), np.clip(bub * 0.35, 0, 1), (0.88, 1.0, 1.0), 0.4)


@recipe("aqualite")
def aqualite(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#064C7A"), (0.4, "#1286BC"), (0.72, "#2AA8D8"), (1, "#7AE6F8")],
                      grain=0.5, cloud=0.1)
    # swirls of glowing silt caught in eddies as it grew: a big one in the
    # middle, a few smaller each its own way round, seen at two depths
    q2 = planar(s)
    _, R, face = _cheek(s)
    rng = np.random.default_rng(N.seed + 5)
    lo, hi = q2.min(0), q2.max(0)
    centres = [(np.zeros(2), R * 1.15, 1.0, 1, 2)]
    for _ in range(int(2 + 0.4 * np.ptp(q2[:, 0]))):
        centres.append((rng.uniform(lo, hi), rng.uniform(0.35, 0.7), rng.uniform(0.35, 0.7),
                        rng.choice([-1, 1]), int(rng.integers(1, 3))))
    glit, _ = _sparks(s, N.seed + 70, 0.016, 0.45, 0.35, (0.0, 0.04), 0.08)
    haze = 0.55 + 0.45 * N.fbm(p * 4, 3)
    sw = np.zeros(len(s))
    for c, Rc, k, hand, arms in centres:
        d = q2 - c
        r = np.linalg.norm(d, axis=1) / Rc
        ang = np.arctan2(d[:, 1], d[:, 0]) * hand
        wob = 1.5 * _fbm(N.seed + 71, p * 0.9, 2)
        band = 0.5 + 0.5 * np.cos(arms * ang - np.log(r + 0.05) * 3.2 + wob)
        env = np.exp(-r ** 2 * 1.8) * smoothstep(0.0, 0.25, r)
        sw = np.maximum(sw, smoothstep(0.35, 0.95, band) * env * k)
    core = sw * haze
    lum = np.clip(core * 0.6 + glit * sw * 1.4, 0, 1)
    col = mix(col, hexc("#9AF6FF"), lum * 0.8)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#D8F8FF")
    return Out(col, h, rgh, _ones(s, 0), lum, (0.48, 0.94, 1.0), 1.0)


@recipe("stormore")
def stormore(s, N):
    p = s.p
    # blue-black ore in grains, each cleavage face catching the light its
    # own way, some tarnished peacock blue
    q = N.warp(p, 0.02, 3.0, 2)
    d1, d2, ids, _ = N.cells(q, 0.07, 0.9)
    gt = hash01(ids, N.seed)
    g = _unit(np.column_stack([hash01(ids, N.seed + k) - 0.5 for k in (1, 2, 3)]))
    sheen = np.abs(np.sum(s.n * g, 1)) ** 4
    col = ramp(0.3 + 0.35 * gt + 0.35 * sheen, [(0, "#0E1424"), (0.4, "#1C2A4E"), (0.75, "#2A4A8A"), (1, "#7A96CC")])
    peacock = (hash01(ids, N.seed + 4) < 0.18) * smoothstep(-0.2, 0.5, N.fbm(p * 1.5, 2))
    col = mix(col, hue(0.62 + 0.2 * hash01(ids, N.seed + 5)) * 0.7, peacock * 0.35)
    border = 1 - smoothstep(0.0, 0.05, d2 - d1)
    col = mix(col, hexc("#080A12"), border * 0.5)
    # charged crystals: clusters of blue blades in pockets along a few
    # seams through the ore
    seamf = _fbm(N.seed + 80, N.warp(p, 0.15, 0.6, 3) * 0.8, 3)
    seam = (1 - smoothstep(0.03, 0.09, np.abs(seamf))) * smoothstep(-0.3, 0.3, _fbm(N.seed + 81, p * 0.9, 2))
    pocket = np.maximum(seam * smoothstep(0.3, 0.6, _fbm(N.seed + 82, p * 2.2, 2)),
                        smoothstep(0.55, 0.75, _fbm(N.seed + 83, p * 1.7, 2)))
    m, sid = N.specks(p, 0.034, 0.85, 0.6, (2.2, 1.0, 1.0))
    xt = m * pocket * (0.5 + 0.5 * hash01(sid, N.seed + 6))
    col = mix(col, hexc("#0A1A34"), seam * 0.4)
    col = mix(col, ramp(xt, [(0, "#2A5AA0"), (0.6, "#6AC8FF"), (1, "#E0F6FF")]), smoothstep(0.0, 0.35, xt))
    h = 0.001 * gt - 0.0015 * border + 0.004 * xt - 0.001 * seam
    rgh = 0.28 + 0.2 * (1 - sheen) - 0.12 * xt
    met = 0.8 - 0.7 * smoothstep(0.0, 0.35, xt)
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.1, polish=0.1)
    return Out(col, h, rgh, met, np.clip(xt * 1.2, 0, 1), (0.42, 0.78, 1.0), 1.5)


@recipe("stormrock")
def stormrock(s, N):
    p = s.p
    fine = N.fbm(p * 70, 2)
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.1, 4) + 0.1 * fine, [(0, "#1A1E24"), (0.5, "#2E343C"), (1, "#464E58")])
    # split by the strike into angular blocks, each set a little off
    q = N.warp(p, 0.03, 2.0, 2)
    d1, d2, d3, ids, _ = _cells3(q, 0.85, N.seed + 1, 0.95)
    joint = 1 - smoothstep(0.0, 0.02, d2 - d1)
    col = col * (0.88 + 0.22 * hash01(ids, N.seed + 2))[:, None]
    col = mix(col, hexc("#0A0C10"), joint * 0.7)
    # round beads of blue glass fused by the strike, still lit, scattered
    # over the blocks (the joints themselves stay dark: no lit cracks)
    lump_ = 0.07 + 0.07 * smoothstep(-0.3, 0.6, N.fbm(p * 5, 2))
    pod, pid = N.specks(p, 0.16, 0.18, 0.4)
    pod = pod * (hash01(pid, N.seed + 3) < 0.8) * (1 - joint)
    bead, bid = N.specks(p, 0.03, 0.12, 0.4)
    bead = bead * smoothstep(0.1, 0.4, N.fbm(p * 1.3, 2) + 0.3) * (hash01(bid, N.seed + 4) < 0.5) * (1 - joint)
    glass = np.clip(np.maximum(pod, bead), 0, 1)
    scorch = np.clip(1 - smoothstep(0.0, 0.4, d3 - d1), 0, 1) * (1 - glass)
    col = mix(col, hexc("#101418"), scorch * 0.5)
    col = mix(col, ramp(glass, [(0, "#1A3A7A"), (0.5, "#4A90F0"), (1, "#CCE8FF")]), smoothstep(0.0, 0.3, glass))
    h = 0.006 * hash01(ids, N.seed + 5) + 0.0015 * fine - 0.004 * joint + 0.002 * glass
    rgh = 0.82 - 0.7 * smoothstep(0.0, 0.3, glass)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#4A525C", dirt=0.1)
    return Out(col, h, rgh, _ones(s, 0), np.clip(glass * 1.1, 0, 1), (0.36, 0.66, 1.0), 1.6)


@recipe("lightningore")
def lightningore(s, N):
    p = s.p
    d1, _, ids, _ = N.cells(p, 0.03, 1.0)
    gt = hash01(ids, N.seed)
    col = ramp(0.45 + 0.3 * N.fbm(p * 1.1, 4) + 0.2 * (gt - 0.5), [(0, "#1A1622"), (0.5, "#363044"), (1, "#56506A")])
    mica = (gt > 0.9) * smoothstep(0.6, 0.9, np.abs(s.n @ _unit([0.3, 1.0, 0.2])))
    col = mix(col, hexc("#8A86A0"), mica * 0.4)
    # native gold in forked veins (wire gold), standing a hair proud
    rng = np.random.default_rng(N.seed + 3)
    q2 = planar(s)
    lo, hi = q2.min(0), q2.max(0)
    segs = []
    for _ in range(int(3 + 0.8 * np.ptp(q2[:, 0]))):
        a = rng.uniform(lo, hi)
        segs += _veins(rng, a, rng.uniform(0, 2 * np.pi), 26, 0.016)
    d, w = _segments(q2, segs, 0.004, 4)
    dn = np.min(d / w, axis=1)
    vein = 1 - smoothstep(0.55, 1.0, dn)
    alter = (1 - smoothstep(1.0, 5.0, dn)) * (1 - vein)
    col = mix(col, hexc("#6A5A48"), alter * 0.35)
    gold = ramp(0.5 + 0.4 * N.fbm(p * 20, 2), [(0, "#B07A1A"), (0.5, "#E8B23E"), (1, "#FFE08A")])
    col = mix(col, gold, vein)
    nug, nid = N.specks(p, 0.024, 0.3, 0.45)
    nug = nug * (1 - smoothstep(1.0, 3.0, dn)) * (hash01(nid, N.seed + 5) < 0.6)
    col = mix(col, hexc("#FFE89A"), nug)
    gm = np.maximum(vein, nug)
    h = 0.0015 * gm + 0.001 * gt
    rgh = 0.6 - 0.38 * gm
    met = 0.25 + 0.75 * gm
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.06, polish=0.1)
    # only the round nuggets glow (lit veins would read as glowing cracks)
    return Out(col, h, rgh, met, np.clip(nug * 0.9, 0, 1), (1.0, 0.85, 0.3), 1.1)


# =================================================================== legendary


@recipe("lavacrystal")
def lavacrystal(s, N):
    p = s.p
    q = N.warp(p, 0.1, 1.0, 3)
    d1, d2, ids, cen = N.cells(q, 0.55, 1.0)
    t = hash01(ids, N.seed)
    col = ramp(0.3 + 0.35 * t + 0.35 * N.fbm(p * 1.3, 3),
               [(0, "#4A0A05"), (0.4, "#8A1E0C"), (0.75, "#C23818"), (1, "#E05A26")])
    border = 1 - smoothstep(0.0, 0.025, d2 - d1)
    col = mix(col, hexc("#3A0804"), border * 0.25)
    # molten cores caught in some of the crystals as they grew, each
    # lumpy, off centre and at its own depth: the deeper, the dimmer and
    # the softer
    has = hash01(ids, N.seed + 2) < 0.42
    depth = 0.02 + 0.1 * hash01(ids, N.seed + 3)
    off = np.column_stack([hash01(ids, N.seed + 4 + k) - 0.5 for k in range(3)]) * 0.2
    x = q - s.n * depth[:, None]
    rc = (0.06 + 0.08 * hash01(ids, N.seed + 1)) * (1 + 0.4 * N.fbm(p * 7, 3))
    dist = np.linalg.norm(x - cen - off, axis=1) / np.maximum(rc, 0.02) * (1 + 0.6 * depth / 0.12)
    core = np.exp(-dist ** 2) * has * np.exp(-depth / 0.12)
    halo = np.exp(-(dist / 2.6) ** 2) * has * np.exp(-depth / 0.15)
    col = mix(col, hexc("#E8501E"), halo * 0.45)
    col = mix(col, ramp(core, [(0, "#E8501A"), (0.5, "#FF9A36"), (1, "#FFF0B0")]), smoothstep(0.05, 0.5, core))
    h = 0.0004 * t - 0.001 * border
    rgh = 0.06 + 0.04 * t
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFB890")
    emit = np.clip(core * (0.7 + 0.3 * t) + halo * 0.25, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (1.0, 0.54, 0.16), 1.6)


@recipe("spiritglass")
def spiritglass(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#5C9CC6"), (0.5, "#8AC8E8"), (1, "#CCEEFF")], grain=1.0, cloud=0.04)
    cord = np.sin((p @ _unit([0.15, 0.4, 1.0])) * 40 + 3 * N.fbm(p * 0.8, 3))
    col = col * (1 + 0.01 * cord)[:, None]
    b, _ = N.specks(p, 0.06, 0.08, 0.18)
    col = mix(col, hexc("#F0FAFF"), b * 0.5)
    # a ghostly wisp: smoke caught in the glass, twirled round the middle
    q2, R, face = _cheek(s)
    r = np.linalg.norm(q2, axis=1)
    twirl = 3.2 * np.exp(-(r / (R * 1.1)) ** 2)
    qq = _turned(q2, twirl)
    w3 = np.column_stack([qq[:, 0], s.p[:, 1] * 0.5, qq[:, 1]])
    smoke = smoothstep(0.7, 0.96, N.ridged(N.warp(w3, 0.12, 1.2, 3) * 1.6, 4))
    smoke = smoke * (0.6 + 0.4 * N.fbm(p * 2, 2))
    env = np.exp(-(r / (R * 1.5)) ** 2) * face + 0.25 * smoothstep(0.2, 0.8, N.fbm(p * 0.5, 2))
    wisp = np.clip(smoke * env, 0, 1)
    col = mix(col, hexc("#F2FBFF"), wisp * 0.65)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#EAF8FF")
    rgh = np.clip(rgh * 0.6, 0.02, 1)
    return Out(col, h, rgh, _ones(s, 0), np.clip(wisp * 0.8, 0, 1), (0.78, 0.94, 1.0), 0.9)


@recipe("manacrystal")
def manacrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#0C1866"), (0.4, "#1C3AAE"), (0.72, "#3A6AE8"), (1, "#7CA2FF")],
                      grain=0.5, cloud=0.12, zoning=0.08)
    # sparks of mana drifting in streams through it, some deep, some near
    drift = smoothstep(-0.2, 0.6, N.fbm(N.warp(p, 0.3, 0.6, 3) * 1.2, 3))
    sp, st = _sparks(s, N.seed + 20, 0.03, 0.22, 0.3, (0.0, 0.04, 0.1), 0.08)
    sp = sp * (0.25 + 0.75 * drift)
    big, _ = _sparks(s, N.seed + 50, 0.12, 0.08, 0.16, (0.0, 0.06), 0.08)
    sp = np.clip(np.maximum(sp, big), 0, 1)
    col = mix(col, hexc("#6A9AFF"), drift * 0.15)
    col = mix(col, ramp(st, [(0, "#9AC0FF"), (1, "#FFFFFF")]), sp)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#C8D8FF")
    return Out(col, h, rgh, _ones(s, 0), sp, (0.56, 0.72, 1.0), 1.4)


@recipe("holycrystal")
def holycrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#D6C8A2"), (0.5, "#EEE4CA"), (1, "#FFFAEE")], grain=0.8, cloud=0.5)
    # golden silk in two directions square to each other: where it is
    # thickest it throws a four-rayed star of light (asterism)
    q2, R, face = _cheek(s)
    sk = np.zeros(len(s))
    for ax in (0, 2):
        sk += smoothstep(0.965, 1.0, np.abs(np.sin(p[:, ax] * 230 + 5 * N.fbm(p * 2.5, 2))))
    patchy = smoothstep(-0.3, 0.5, N.fbm(p * 1.1, 3))
    col = mix(col, hexc("#E8C870"), np.clip(sk, 0, 1) * patchy * 0.35)
    r = np.linalg.norm(q2, axis=1)
    w = 0.05 * R + 0.035 * r
    ray = np.exp(-(q2[:, 1] / w) ** 2) * np.exp(-(np.abs(q2[:, 0]) / (0.85 * R)) ** 1.5) + \
        np.exp(-(q2[:, 0] / w) ** 2) * np.exp(-(np.abs(q2[:, 1]) / (0.75 * R)) ** 1.5)
    core = np.exp(-(r / (0.24 * R)) ** 2)
    core = np.exp(-(r / (0.17 * R)) ** 2)
    star = np.clip(ray * 1.1 + core, 0, 1) * face * (0.75 + 0.25 * np.clip(sk, 0, 1)) * (0.8 + 0.2 * patchy)
    col = mix(col, hexc("#EED080"), star * 0.7)
    col = mix(col, hexc("#FFFAE8"), core * face * 0.6)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFDF4")
    emit = core * face + 0.35 * star * np.exp(-r / (0.45 * R))
    return Out(col, h, rgh, _ones(s, 0), np.clip(emit, 0, 1), (1.0, 0.9, 0.55), 1.0)


@recipe("arcanecrystal")
def arcanecrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#341664"), (0.4, "#6636AC"), (0.72, "#A86AE8"), (1, "#E0B8FF")],
                      grain=0.5, cloud=0.18)
    # phantoms: the crystal's earlier faces, hexagons inside hexagons, seen
    # at their depths; a few of the growth layers hold light
    q2 = planar(s)
    _, R, face = _cheek(s)
    rng = np.random.default_rng(N.seed + 6)
    lo, hi = q2.min(0), q2.max(0)
    centres = [(np.zeros(2), R * 0.95, 0.0, face)]
    for _ in range(int(1 + 0.4 * np.ptp(q2[:, 0]))):
        centres.append((rng.uniform(lo, hi), rng.uniform(0.35, 0.7), rng.uniform(0, np.pi / 3), 1.0))
    zone = np.zeros(len(s))
    on_ = np.zeros(len(s))
    wob = 0.04 * N.fbm(p * 3, 2)
    for c, Rc, a, wgt in centres:
        hd = _hexd(_turned(q2 - c, a)) / Rc + wob
        inside = 1 - smoothstep(0.9, 1.0, hd)
        layers = hd * 4.0
        fr = layers - np.floor(layers)
        band = np.exp(-((fr - 0.5) / 0.2) ** 2) * inside * wgt
        k = np.floor(layers).astype(np.int64)
        on = hash01(k + 31 * int(a * 100), N.seed + 7) < 0.45
        zone = np.maximum(zone, band * (0.5 + 0.5 * N.fbm(p * 4, 2)))
        on_ = np.maximum(on_, smoothstep(0.4, 0.9, band) * on * (1 - 0.5 * hd))
    col = mix(col, hexc("#C8A0F4"), np.clip(zone, 0, 1) * 0.22)
    # the light is held by specks of crystal strewn on some of those
    # earlier faces (and a few through the rest)
    sp, _ = _sparks(s, N.seed + 60, 0.026, 0.55, 0.35, (0.0, 0.03), 0.06)
    lit = np.clip(sp * (on_ + 0.12), 0, 1)
    col = mix(col, hexc("#F6E2FF"), lit * 0.85)
    # trigons: small triangular pits etched on its faces
    d1, _, tid, cen = N.cells(p, 0.07, 0.9)
    tq = planar(s) - planar_cen(s, cen)
    tri = _trigon(tq, 0.012 + 0.012 * hash01(tid, N.seed + 8)) * (hash01(tid, N.seed + 9) < 0.18)
    h = h - 0.002 * tri
    col = mix(col, hexc("#5A2E90"), tri * 0.3)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#EEDCFF")
    return Out(col, h, rgh, _ones(s, 0), np.clip(lit, 0, 1), (0.88, 0.66, 1.0), 1.1)


def planar_cen(s, cen) -> np.ndarray:
    """A 3D point per texel (a cell's middle) in the texel's planar coordinates."""
    ax = np.argmax(np.abs(s.n), 1)
    x, y, z = cen.T
    a = np.where(ax == 0, z, x)
    b = np.where(ax == 1, z, y)
    return np.column_stack([a, b])


def _trigon(q, r) -> np.ndarray:
    """1 inside an equilateral triangle of inradius r about the origin."""
    x, y = q[:, 0], q[:, 1]
    d = np.maximum.reduce([-y, 0.866 * x + 0.5 * y, -0.866 * x + 0.5 * y])
    return 1 - smoothstep(r * 0.85, r, d)


@recipe("illusionstone")
def illusionstone(s, N):
    p = s.p
    # cubic cleavage: the stone breaks in boxes and steps; each block's
    # lamellae flash a different colour as it turns (like labradorite)
    node, lo, hi = _kd(p, N.seed + 1, 0.5)
    t = hash01(node, N.seed + 2)
    g = _unit(np.column_stack([hash01(node, N.seed + k) - 0.5 for k in (3, 4, 5)]))
    flash = np.abs(np.sum(s.n * g, 1)) ** 2 * (0.6 + 0.4 * np.sin(np.sum(p * g, 1) * 50 + 6 * t))
    base = ramp(0.35 + 0.4 * t + 0.15 * N.fbm(p * 1.2, 3),
                [(0, "#6E6AA8"), (0.4, "#9890D2"), (0.7, "#B8A8E8"), (1, "#D8CCF6")])
    fc = ramp((t * 1.7 + 0.25 * N.fbm(p * 2, 2)) % 1.0,
              [(0, "#7A9CFF"), (0.33, "#B89AF8"), (0.66, "#F0B4F0"), (1, "#8AE0F4")])
    col = mix(base, fc, smoothstep(0.15, 0.85, flash) * 0.65)
    rel = (p - lo) / np.maximum(hi - lo, 1e-6)
    ax = np.argmax(np.abs(s.n), 1)
    inner = np.ones(len(s))
    for k in range(3):
        e = np.minimum(rel[:, k], 1 - rel[:, k]) * (hi[:, k] - lo[:, k])
        inner = np.where(ax == k, inner, np.minimum(inner, smoothstep(0.0, 0.012, e)))
    col = mix(col, hexc("#3E3870"), (1 - inner) * 0.5)
    h = 0.004 * t - 0.002 * (1 - inner)
    rgh = 0.06 + 0.08 * hash01(node, N.seed + 6)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#ECE6FF")
    return Out(col, h, rgh, _ones(s, 0), np.clip(smoothstep(0.5, 1.0, flash) * 0.5, 0, 1), (0.9, 0.85, 1.0), 0.6)


@recipe("luminite")
def luminite(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#B4A4DE"), (0.5, "#DED2F8"), (1, "#FFFFFF")], grain=0.7, cloud=0.35)
    # zoned pink and blue, as in bicoloured tourmaline, glowing softly
    # from within, brightest in its cores
    z = N.fbm(N.warp(p, 0.3, 0.5, 3) * [0.5, 0.9, 0.7], 4)
    pink = smoothstep(0.05, 0.4, z)
    blue = smoothstep(-0.05, -0.4, z)
    col = mix(col, hexc("#F6BEE2"), pink * 0.6)
    col = mix(col, hexc("#B4D2FF"), blue * 0.6)
    cores = smoothstep(0.25, 0.85, _fbm(N.seed + 70, p * 0.9, 3))
    col = mix(col, hexc("#FFFFFF"), cores * 0.35)
    g, gt = N.specks(p, 0.02, 0.25, 0.3)
    col = mix(col, hexc("#FFFFFF"), g * 0.6)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    emit = 0.3 + 0.5 * cores + 0.2 * g
    return Out(col, h, rgh, _ones(s, 0), np.clip(emit, 0, 1), (1.0, 0.95, 1.0), 0.8)


@recipe("celestialcrystal")
def celestialcrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#121A66"), (0.4, "#2836A6"), (0.72, "#5A6AE8"), (1, "#A2B0FF")],
                      grain=0.5, cloud=0.1)
    neb = smoothstep(0.2, 0.9, N.fbm(N.warp(p, 0.3, 0.6, 3) * 0.9, 4))
    col = mix(col, hexc("#6A4AC8"), neb * 0.3)
    sp, st = _sparks(s, N.seed + 10, 0.05, 0.12, 0.22, (0.0, 0.05), 0.06)
    big, _ = _sparks(s, N.seed + 40, 0.25, 0.06, 0.08, (0.0,), 0.06)
    stars = np.clip(np.maximum(sp, big), 0, 1)
    col = mix(col, ramp(st, [(0, "#C8D4FF"), (1, "#FFFFFF")]), stars)
    # a crescent moon set in it
    q2, R, face = _cheek(s)
    Rm = 0.62 * R
    a = np.linalg.norm(q2 - [-0.1 * R, 0.0], axis=1)
    b = np.linalg.norm(q2 - [0.2 * R, -0.12 * R], axis=1)
    moon = (1 - smoothstep(Rm * 0.97, Rm, a)) * smoothstep(Rm * 0.86, Rm * 0.9, b) * face
    halo = np.exp(-(np.maximum(a - Rm, 0) / (0.25 * R)) ** 2) * (1 - moon) * face * smoothstep(Rm * 0.7, Rm * 1.1, b)
    col = mix(col, hexc("#8E9CF8"), halo * 0.35)
    col = mix(col, ramp(np.clip(1 - a / Rm, 0, 1), [(0, "#DCE4FF"), (1, "#FFFFFF")]), moon * 0.95)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#D0D8FF")
    return Out(col, h, rgh, _ones(s, 0), np.clip(stars + moon * 0.9 + halo * 0.3, 0, 1), (0.9, 0.94, 1.0), 1.1)


# =================================================================== mythic


@recipe("dreamcrystal")
def dreamcrystal(s, N):
    p = s.p
    # soft colour bands drawn out and swirled as the crystal grew, a deeper
    # layer showing through the nearer one
    band = np.zeros(len(s))
    f = np.zeros(len(s))
    for depth, k in ((0.1, 0.4), (0.0, 0.6)):
        x = p - s.n * depth
        q = N.warp(N.warp(x, 0.4, 0.3, 3), 0.15, 0.9, 2)
        g = _fbm(N.seed + 40 + int(depth * 100), q * [0.5, 0.8, 0.9], 3)
        band = band + k * (0.5 + 0.5 * np.sin(g * 4.0 + q[:, 0] * 0.6))
        f = f + k * g
    col = ramp(band, [(0, "#F2B0DA"), (0.35, "#E6B6F0"), (0.65, "#C6C2F6"), (1, "#B0D8F8")])
    milk = smoothstep(0.2, 0.9, N.fbm(p * 1.1, 4))
    col = mix(col, hexc("#FFF4FC"), milk * 0.3)
    b, bt = _sparks(s, N.seed + 30, 0.08, 0.2, 0.35, (0.0, 0.05), 0.08)
    d1, _, _, _ = N.cells(p, 0.08, 1.0)
    rim = np.clip(b * 2.5, 0, 1) * (1 - np.clip(b * 1.6, 0, 1)) + b * 0.2
    col = mix(col, hexc("#FFFFFF"), np.clip(rim, 0, 1) * 0.6)
    h = 0.0003 * f
    rgh = 0.05 + 0.03 * milk
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFF0FF")
    return Out(col, h, rgh, _ones(s, 0), np.clip(0.15 + 0.35 * milk + rim * 0.3, 0, 1), (1.0, 0.88, 1.0), 0.6)


@recipe("chaoscrystal")
def chaoscrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#42062C"), (0.4, "#86105E"), (0.72, "#C82A8A"), (1, "#FF78D6")],
                      grain=0.4, cloud=0.1)
    # shattered and healed many ways: shards, each lit at its own angle,
    # fracture sheets across them, some shards' hearts still burning
    q = N.warp(p, 0.03, 2.0, 2)
    d1, d2, ids, cen = N.cells(q, 0.42, 1.0, (1.9, 1.0, 0.8))
    g = _unit(np.column_stack([hash01(ids, N.seed + k) - 0.5 for k in (1, 2, 3)]))
    tone = 0.75 + 0.45 * (g @ _unit([-0.4, 0.8, 0.45]))
    col = col * tone[:, None]
    edge = 1 - smoothstep(0.0, 0.025, d2 - d1)
    col = mix(col, hexc("#FFC0EC"), edge * 0.3)
    jag = N.fbm(p * 3, 2)
    v, t, _ = _planes(s, np.random.default_rng(N.seed + 4), 30, 1.0, 0.4, jag)
    col = mix(col, hexc("#FFD6F4"), v * 0.55)
    dep = 0.03 + 0.08 * hash01(ids, N.seed + 6)
    far = np.linalg.norm(q - s.n * dep[:, None] - cen, axis=1)
    hot = (hash01(ids, N.seed + 5) < 0.16) * np.exp(-(far / 0.1) ** 2) * np.exp(-dep / 0.1)
    col = mix(col, hexc("#FF8AE8"), np.clip(hot * 1.2, 0, 1) * 0.7)
    h = h - 0.0012 * edge
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFD0F0")
    return Out(col, h, rgh, _ones(s, 0), np.clip(hot * 1.1 + v * 0.25, 0, 1), (1.0, 0.36, 0.86), 1.3)


@recipe("timecrystal")
def timecrystal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#6A3808"), (0.4, "#A8701C"), (0.72, "#C8A458"), (1, "#F2DA96")],
                      grain=0.6, cloud=0.15)
    flow = np.sin(N.warp(p, 0.2, 0.6, 3) @ _unit([0.3, 0.2, 1.0]) * 34)
    col = col * (1 + 0.04 * flow)[:, None]
    b, _ = N.specks(p, 0.05, 0.12, 0.2)
    col = mix(col, hexc("#FFF2C8"), b * 0.45)
    dirt, _ = N.specks(p + 3.0, 0.09, 0.05, 0.12)
    col = mix(col, hexc("#2A1806"), dirt * 0.7)
    # a clock face sealed inside, as if it grew round one
    q2, R, face = _cheek(s)
    Rc = 0.8 * R
    r = np.linalg.norm(q2, axis=1)
    ang = np.arctan2(q2[:, 1], q2[:, 0])
    ring = np.exp(-((r - Rc) / (0.035 * R)) ** 2) + 0.6 * np.exp(-((r - 0.88 * Rc) / (0.015 * R)) ** 2)
    k = np.round(ang / (np.pi / 6)) * (np.pi / 6)
    tick_c = np.column_stack([np.cos(k), np.sin(k)]) * 0.76 * Rc
    major = (np.abs(np.round(ang / (np.pi / 6))) % 3 == 0)
    tick = np.exp(-(np.linalg.norm(q2 - tick_c, axis=1) / np.where(major, 0.06, 0.035) / R) ** 2)
    hands = 0.0
    for a, L, w in ((-0.9, 0.42, 0.045), (1.25, 0.66, 0.03)):
        u = np.array([np.cos(a), np.sin(a)])
        along = q2 @ u
        across = q2 @ np.array([-u[1], u[0]])
        ww = w * R * (1 - 0.6 * np.clip(along / (L * Rc), 0, 1))
        hands = np.maximum(hands, (along > -0.08 * Rc) * (along < L * Rc) * np.exp(-(across / ww) ** 2))
    hub = np.exp(-(r / (0.06 * R)) ** 2)
    clock = np.clip(ring + tick + hands + hub, 0, 1) * face
    dial = (1 - smoothstep(Rc * 0.98, Rc * 1.02, r)) * face
    col = mix(col, hexc("#E8C878"), dial * 0.18)
    col = mix(col, hexc("#FFEAA8"), clock * 0.85)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFF2D0")
    return Out(col, h, rgh, _ones(s, 0), np.clip(clock * 0.9 + dial * 0.12, 0, 1), (1.0, 0.9, 0.62), 1.0)
