"""Slab recipes for the later woods and organic materials (tools/catalogue.py,
families wood and organic): timbers, bark, roots and vines, bone, shell,
hide, fur, feathers, scales and plates, amber and slime.

Things that lie on a surface (leaves, blossoms, mushrooms, crystals, knobs,
stars) are scattered by solid cells and drawn in the plane each texel
faces, so they sit on any face of a slab or a hammer head; things that run
across it (vines, roots, brambles, seams) follow curves laid over the
slab's top. Loaded by more.py (_load_families).
"""

from __future__ import annotations

from dataclasses import replace
from itertools import product

import numpy as np
from scipy.spatial import cKDTree

from materials import _ones, _wood_out, gem, gem_weather, recipe, stone_weather, wood, wood_weather
from more import TOP, glitter, hue, scales
from noise import Noise, hash01, smoothstep
from paint import Out, facing, grime, hexc, lum, mix, planar, ramp, rounded, saturate, wear

PI = np.pi


# =================================================================== helpers


def _slab(s) -> bool:
    """Whether a surface is the slab (long and flat) rather than a hammer part."""
    p = s.p
    if not len(p):
        return False
    ax = np.abs(p)
    return bool(np.percentile(ax[:, 1], 99) < 0.23 and ax[:, 0].max() > 3.0 and ax[:, 2].max() > 1.3)


def _flat(s) -> np.ndarray:
    """2D places for things lying across the top: (x, z) on a slab, whose
    sides take what lies along the edge above them, as if draped over it;
    elsewhere the plane each texel mostly faces."""
    if _slab(s):
        return s.p[:, [0, 2]].copy()
    return planar(s)


def _warped(s, N, amount, scale, octaves=3):
    """The surface with its points pushed about, for grain that wanders."""
    return replace(s, p=N.warp(s.p, amount, scale, octaves))


class _Layers:
    """Things laid one over another: premultiplied colour, height and glow,
    each new thing going over or under what is there by its priority."""

    def __init__(self, K: int):
        self.A = np.zeros(K)
        self.C = np.zeros((K, 3))
        self.H = np.zeros(K)
        self.E = np.zeros(K)
        self.S = np.zeros(K)
        self.P = np.full(K, -1.0)
        self.I = np.full(K, -1, np.int64)
        self.extra: dict[str, np.ndarray] = {}

    def add(self, ii, out: dict, prio, ids=None) -> None:
        m = np.clip(out["alpha"], 0, 1)
        Ai, Pi = self.A[ii], self.P[ii]
        over = prio > Pi
        w_new = np.where(over, m, m * (1 - Ai))
        w_old = np.where(over, 1 - m, 1.0)
        self.C[ii] = self.C[ii] * w_old[:, None] + out["col"] * w_new[:, None]
        self.H[ii] = self.H[ii] * w_old + out.get("h", 0.0) * w_new
        self.E[ii] = self.E[ii] * w_old + out.get("emit", 0.0) * w_new
        for k, v in out.items():
            if k.startswith("x_"):
                arr = self.extra.setdefault(k, np.zeros(len(self.A)))
                arr[ii] = arr[ii] * w_old + v * w_new
        self.A[ii] = Ai * w_old + w_new
        top = over & (m > 0.35)
        self.P[ii] = np.where(top, prio, Pi)
        if ids is not None:
            self.I[ii] = np.where(top, ids, self.I[ii])
        if "shadow" in out:
            self.S[ii] = np.maximum(self.S[ii], out["shadow"])

    def colour(self) -> np.ndarray:
        return self.C / np.maximum(self.A, 1e-6)[:, None]

    def over(self, col, h, shadow=0.35):
        """Lays the things over a base colour and height."""
        col = col * (1 - shadow * self.S * (1 - self.A))[:, None]
        col = mix(col, self.colour(), self.A)
        return col, h + self.H


def _frame(n: np.ndarray):
    ref = np.where((np.abs(n[:, 0]) > 0.8)[:, None], np.array([0.0, 0.0, 1.0]), np.array([1.0, 0.0, 0.0]))
    t1 = ref - n * np.sum(ref * n, 1, keepdims=True)
    t1 /= np.maximum(np.linalg.norm(t1, axis=1, keepdims=True), 1e-9)
    return t1, np.cross(n, t1)


def _scatter(s, N, size, share, fn, *, seed=0, jitter=0.9, gate=0.5, reach=0.8, density=None, spin=1.0,
             angle=0.0, layers=None) -> _Layers:
    """Things lying on the surface, at most one in each solid cell `size`
    studs across, in `share` of the cells (times density(centre) if given).
    Each is drawn by fn(a, b, rnd) round its cell's point, in the plane the
    texel faces: (a, b) is the texel's place in the thing's own frame, in
    units of `size`, turned by angle + spin * a random half turn either
    way; rnd(k) gives the thing's own random numbers. fn returns a dict:
    alpha, col (K, 3), and optionally h, emit, shadow."""
    p, n = s.p, s.n
    K = len(p)
    L = layers if layers is not None else _Layers(K)
    base = np.floor(p / size).astype(np.int64)
    t1, t2 = _frame(n)
    sd = N.seed * 31 + seed * 977
    for o in product((-1, 0, 1), repeat=3):
        cell = base + np.array(o)
        ids = ((cell[:, 0] * 73856093) ^ (cell[:, 1] * 19349663) ^ (cell[:, 2] * 83492791)) & 0x7FFFFFFF
        keep = hash01(ids, sd) < share
        idx = np.nonzero(keep)[0]
        if not len(idx):
            continue
        idk = ids[idx]
        jit = np.column_stack([hash01(idk, sd + 1 + k) for k in range(3)])
        c = (cell[idx] + 0.5 + (jit - 0.5) * jitter) * size
        if density is not None:
            ok = hash01(idk, sd + 9) < density(c)
            idx, idk, c = idx[ok], idk[ok], c[ok]
            if not len(idx):
                continue
        d = p[idx] - c
        hn = np.abs(np.sum(d * n[idx], 1))
        g = smoothstep(gate * size, gate * size * 0.7, hn)
        th = angle + spin * PI * (hash01(idk, sd + 5) * 2 - 1)
        u, v = np.sum(d * t1[idx], 1), np.sum(d * t2[idx], 1)
        a = (u * np.cos(th) + v * np.sin(th)) / size
        b = (-u * np.sin(th) + v * np.cos(th)) / size
        sel = (a * a + b * b < reach * reach) & (g > 0)
        if not sel.any():
            continue
        ii, ik = idx[sel], idk[sel]

        def rnd(k, ik=ik):
            return hash01(ik, sd + 20 + k)

        out = fn(a[sel], b[sel], rnd)
        out["alpha"] = out["alpha"] * g[sel]
        if "shadow" in out:
            out["shadow"] = out["shadow"] * g[sel]
        L.add(ii, out, hash01(ik, sd + 4), ik)
    return L


def _stamp(q, items, fn, layers=None, reach=1.0) -> _Layers:
    """Things placed by hand on the 2D plane q: items are (x, z, angle,
    size, *extra), later ones over earlier; fn(a, b, item) as for
    _scatter."""
    L = layers if layers is not None else _Layers(len(q))
    tree = cKDTree(q)
    for k, it in enumerate(items):
        cx, cz, ang, size = it[:4]
        ii = np.asarray(tree.query_ball_point([cx, cz], size * reach), np.int64)
        if not len(ii):
            continue
        d = q[ii] - [cx, cz]
        a = (d[:, 0] * np.cos(ang) + d[:, 1] * np.sin(ang)) / size
        b = (-d[:, 0] * np.sin(ang) + d[:, 1] * np.cos(ang)) / size
        out = fn(a, b, it)
        L.add(ii, out, 1.0 + k, np.full(len(ii), k))
    return L


def _path(rng, start, heading, steps, step, turn, bias=0.0, box=(4.6, 2.2)):
    """A wandering 2D path: `steps` steps of `step`, turning by up to
    `turn` (radians, smooth), drifting by `bias` per step."""
    pts = [np.asarray(start, float)]
    a = heading
    da = 0.0
    for _ in range(steps):
        da = 0.75 * da + rng.normal(0, turn)
        a += da + bias
        nxt = pts[-1] + step * np.array([np.cos(a), np.sin(a)])
        if abs(nxt[0]) > box[0] or abs(nxt[1]) > box[1]:
            break
        pts.append(nxt)
    return np.array(pts)


def _smooth_path(pts, k=4):
    """A polyline resampled finely (Chaikin's corner cutting)."""
    P = np.asarray(pts, float)
    for _ in range(k):
        Q = 0.75 * P[:-1] + 0.25 * P[1:]
        R = 0.25 * P[:-1] + 0.75 * P[1:]
        P = np.vstack([P[:1], np.column_stack([Q, R]).reshape(-1, 2), P[-1:]])
    return P


def _tubes(q, paths, fn, layers=None, step=0.006, reach=2.2) -> _Layers:
    """Round things lying along paths on the plane q (vines, roots,
    brambles): paths are (points (n, 2), radii (n,)), later ones over
    earlier. fn(u, t, side, along, k) draws one: u is the distance from its
    middle line in radii (0..1 inside, more outside), t its arc length,
    side which side of it (+1 left of its way, -1 right), along the
    texel's place along it 0..1, k its index; returns a dict as for
    _scatter."""
    L = layers if layers is not None else _Layers(len(q))
    for k, (pts, radii) in enumerate(paths):
        P = np.asarray(pts, float)
        seg = np.linalg.norm(np.diff(P, axis=0), axis=1)
        arc = np.concatenate([[0], np.cumsum(seg)])
        total = arc[-1]
        m = max(int(total / step), 2)
        tt = np.linspace(0, total, m)
        S = np.column_stack([np.interp(tt, arc, P[:, 0]), np.interp(tt, arc, P[:, 1])])
        R = np.interp(tt, arc, np.asarray(radii, float))
        reachr = float(R.max()) * reach
        tree = cKDTree(S)
        d, i = tree.query(q, distance_upper_bound=reachr)
        ok = np.isfinite(d)
        ii = np.nonzero(ok)[0]
        if not len(ii):
            continue
        j = i[ok]
        tan = S[np.minimum(j + 1, m - 1)] - S[np.maximum(j - 1, 0)]
        rel = q[ii] - S[j]
        side = np.sign(tan[:, 0] * rel[:, 1] - tan[:, 1] * rel[:, 0] + 1e-12)
        u = d[ok] / np.maximum(R[j], 1e-4)
        out = fn(u, tt[j], side, tt[j] / total, k)
        L.add(ii, out, 1.0 + k, np.full(len(ii), k))
    return L


def _round(u):
    """Height of a round thing across it (u in radii): 1 in the middle, 0 at its rim."""
    return np.sqrt(np.clip(1 - u * u, 0, 1))


def _edge(x, w=0.06):
    """Alpha from a signed inside distance x (>0 inside), soft over w."""
    return smoothstep(-w, w, x)


# ---------------------------------------------------------------- shapes


def _leaf(a, b, width=0.36, stalk=0.12):
    """A simple leaf from its stalk (a = 0) to its tip (a = 1), b across, in
    units of its length: (alpha, rim 0..1 toward its edge, vein)."""
    t = np.clip(a, 0, 1)
    w = 0.5 * width * np.sin(PI * t) ** 0.7 * (1 - 0.3 * t) + 1e-4
    ins = (w - np.abs(b)) / w
    alpha = _edge(w - np.abs(b), 0.012) * (a >= 0) * (a <= 1)
    st = (np.abs(b) < 0.012) * (a < 0) * (a > -stalk)
    alpha = np.maximum(alpha, st.astype(float))
    lat = np.abs(((a - np.abs(b) * 1.4) * 7.0) % 1.0 - 0.5)
    vein = np.maximum(1 - smoothstep(0.004, 0.014, np.abs(b)), (1 - smoothstep(0.03, 0.09, lat)) * (ins > 0.12) * 0.6)
    return alpha, np.clip(1 - ins, 0, 1), vein * (a > 0)


def _polar_leaf(a, b, lobes, depth, sharp, R=0.5, teeth=0.0, notch=0.0):
    """A lobed leaf round (0, 0), its stalk toward -a: (alpha, rim, vein)."""
    r = np.hypot(a, b)
    ph = np.arctan2(b, a)
    lo = np.abs(np.cos(ph * lobes / 2)) ** sharp
    rr = R * (1 - depth + depth * lo) * (1 + teeth * np.abs(np.cos(ph * lobes * 3 / 2)) ** 4)
    rr = rr * (1 - notch * np.exp(-((np.abs(ph) - PI) / 0.35) ** 2))
    alpha = _edge(rr - r, 0.01)
    # veins out to the lobes' points
    k = np.round(ph * lobes / (2 * PI))
    to_lobe = np.abs(ph - k * 2 * PI / lobes) * r
    vein = (1 - smoothstep(0.006, 0.016, to_lobe)) * (r < rr * 0.9)
    stalk = (np.abs(b) < 0.014) * (a < 0) * (a > -R * 1.2)
    return np.maximum(alpha, stalk), np.clip(r / np.maximum(rr, 1e-4), 0, 1), np.maximum(vein, stalk * 1.0)


def _blossom(a, b, petals=5, R=0.5, notch=0.18, turn=0.0):
    """A five-petalled blossom round (0, 0): (alpha, place 0..1 out from the
    middle, petal index)."""
    r = np.hypot(a, b)
    ph = np.arctan2(b, a) + turn
    k = np.round(ph * petals / (2 * PI))
    rel = ph - k * 2 * PI / petals
    shape = R * (0.35 + 0.65 * np.cos(np.clip(rel * petals / 2, -PI / 2, PI / 2)) ** 0.6)
    shape = shape * (1 - notch * np.exp(-(rel / 0.12) ** 2))
    alpha = _edge(shape - r, 0.012)
    return alpha, np.clip(r / np.maximum(shape, 1e-4), 0, 1), k


def _bark(s, N, stops, *, scale=1.0, plate=0.2, depth=0.02, lichen=0.0):
    """Furrowed bark running along X: (col, h, furrow)."""
    p = s.p
    q = N.warp(p, 0.05, 1.5, 3)
    f1 = np.abs(N.perlin(q * np.array([0.7, 7.0, 7.0]) * scale))
    f2 = np.abs(N.perlin(q * np.array([1.1, 11.0, 11.0]) * scale + 7.7))
    furrow = np.maximum(1 - smoothstep(0.0, 0.16, f1), 0.7 * (1 - smoothstep(0.0, 0.12, f2)))
    d1, d2, ids, _ = N.cells(q, plate / scale, 0.9, (4.0, 1.0, 1.0))
    crack = (1 - smoothstep(0.0, 0.08, d2 - d1)) * 0.5
    furrow = np.clip(np.maximum(furrow, crack), 0, 1)
    ridge = N.fbm(p * np.array([3, 40, 40]) * scale, 3)
    col = ramp(0.35 + 0.3 * hash01(ids, N.seed + 41) + 0.25 * ridge, stops)
    if lichen:
        lc = smoothstep(0.55, 0.9, N.fbm(p * 1.2, 4)) * (1 - furrow)
        col = mix(col, hexc("#7A8466"), lc * lichen)
    col = mix(col, col * 0.3, furrow * 0.8)
    h = depth * (1 - furrow) + 0.003 * ridge
    return col, h, furrow


# =================================================================== woods


@recipe("birch")
def birch(s, N):
    p = s.p
    col, h, rgh, late = wood(s, N, "#F2E3C6", "#DCC49C", spacing=0.07, depth=2.6, arch=0.3, contrast=0.65,
                             fibre=0.05, tone=0.05, pores=0.12, rough=(0.52, 0.66), end="#806040")
    # medullary flecks: small satin dashes along the grain
    d1, _, ids, _ = N.cells(p, 0.03, 1.0, (4.0, 1.0, 1.0))
    fleck = (1 - smoothstep(0.15, 0.4, d1)) * (hash01(ids, N.seed + 2) < 0.18)
    col = mix(col, hexc("#F8EEDA"), fleck * 0.35)
    # bark eyes: dark almond scars where twigs grew, near the board's ends
    q = _flat(s)
    rng = np.random.default_rng(N.seed + 3)
    eyes = []
    for sx in (-1, 1):
        for _ in range(2):
            eyes.append((sx * rng.uniform(2.5, 3.7), rng.uniform(-1.3, 1.3), rng.normal(0, 0.08),
                         rng.uniform(0.22, 0.4)))

    def eye(a, b, it):
        # a lens of dark bark caught in the wood, long with the grain, a
        # brown stain bleeding from it along the grain
        w = 0.16 * (1 - np.clip(np.abs(a) / 0.5, 0, 1) ** 1.8)
        ins = w - np.abs(b)
        al = _edge(ins, 0.012) * (np.abs(a) < 0.5)
        stain = np.exp(-(b / 0.07) ** 2) * np.exp(-(a / 1.1) ** 2) * (1 - al)
        c = ramp(np.clip(ins / 0.12, 0, 1), [(0, "#7A6044"), (0.4, "#4E3A2A"), (1, "#3A2A1E")])
        c = mix(c, hexc("#1A120C"), (np.abs(b) < 0.02) * al * 0.5)
        return {"alpha": np.maximum(al, stain * 0.55), "col": mix(hexc("#B8966A") * np.ones_like(c), c, al),
                "h": -0.002 * al}

    lay = _stamp(q, eyes, eye, reach=1.6)
    col, h = lay.over(col, h, 0.0)
    rgh = rgh + 0.1 * lay.A
    return _wood_out(s, N, col, h, rgh, pale="#FBF2E0", dent=0.07)


@recipe("bamboo")
def bamboo(s, N):
    p = s.p
    x, y, z = p.T
    rng = np.random.default_rng(N.seed + 1)
    # a raft of canes along X across Z, each its own width
    w = rng.uniform(0.85, 1.15, 8)
    w = w / w.sum() * 3.28
    edges = np.concatenate([[-1.64], -1.64 + np.cumsum(w)])
    zc = (edges[:-1] + edges[1:]) / 2
    slab = _slab(s)
    i = np.clip(np.searchsorted(edges, z) - 1, 0, len(zc) - 1)
    R = w[i] / 2
    u = np.clip((z - zc[i]) / R, -1, 1)
    if not slab:  # a hammer's canes are its own pieces: one cane's skin
        i = np.zeros(len(p), np.int64) + int(hash01(np.array([7]), N.seed)[0] * 5)
        u = np.zeros(len(p))
    prof = _round(u)
    # nodes: a raised ring at each, staggered cane to cane
    pitch = 1.1 + 0.5 * hash01(i + 300, N.seed)
    off = hash01(i + 400, N.seed) * pitch
    xn = (x + off) / pitch
    f = (xn - np.round(xn)) * pitch
    node = np.exp(-(f / 0.035) ** 2)
    ridge = np.exp(-((f - 0.03) / 0.012) ** 2)
    bloom = smoothstep(0.0, -0.12, f) * smoothstep(-0.3, -0.12, f)  # waxy pale ring under each node
    streak = N.fbm(p * [0.6, 45, 45], 2)
    tone = 0.5 + 0.25 * N.fbm(p * [0.25, 1.5, 1.5], 3) + 0.2 * (hash01(i + 500, N.seed) - 0.5)
    col = ramp(tone + 0.06 * streak + 0.18 * prof, [(0, "#7E8A26"), (0.5, "#B2BE44"), (1, "#D6DC74")])
    col = mix(col, hexc("#6E6A26"), node * 0.4 + ridge * 0.25)
    col = mix(col, hexc("#DCE0A8"), bloom * 0.3)
    col = mix(col, col * 0.55, smoothstep(0.75, 1.0, np.abs(u)))
    h = 0.03 * prof + 0.004 * node + 0.002 * ridge + 0.0004 * streak
    rgh = 0.34 + 0.1 * (1 - prof) + 0.2 * node
    # the ends: each cane's ring wall and hollow
    endf = facing(s, 0)
    if endf.any():
        rr = np.hypot((z - zc[i]) / R, y / 0.205) if slab else np.full(len(p), 0.8)
        wall = smoothstep(0.62, 0.7, rr) * (1 - smoothstep(0.96, 1.02, rr))
        fib, _ = N.specks(p, 0.012, 0.6, 0.4)
        ecol = ramp(0.5 + 0.3 * N.fbm(p * 20, 2), [(0, "#C8B870"), (1, "#E2D69A")])
        ecol = mix(ecol, hexc("#8A7A3A"), fib * 0.5)
        ecol = mix(ecol, hexc("#5A6A1E"), smoothstep(0.9, 1.0, rr))
        hollow = 1 - smoothstep(0.6, 0.66, rr)
        ecol = mix(ecol, hexc("#2A2410"), hollow * 0.85)
        col = mix(col, ecol, endf)
        h = h * (1 - endf) + endf * (-0.02 * hollow + 0.002 * wall)
        rgh = rgh * (1 - endf) + endf * 0.8
    # lashing: twine wound round the raft near both ends and off the middle
    for xb in (-3.25, 0.6, 3.25):
        dx = x - xb
        band = 1 - smoothstep(0.1, 0.115, np.abs(dx))
        if not band.any():
            continue
        turn = np.sin((dx / 0.034 + z * 1.6) * PI)
        strand = 0.5 + 0.5 * turn
        tw = ramp(0.4 + 0.4 * strand + 0.15 * N.fbm(p * 60, 2), [(0, "#6E4C26"), (0.6, "#A07A44"), (1, "#C49C62")])
        col = mix(col, tw, band)
        h = h + band * (0.012 + 0.004 * strand - 0.03 * prof * 0.6)
        rgh = rgh * (1 - band) + band * 0.88
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#E8ECB0", dent=0.03)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("cherrywood")
def cherrywood(s, N):
    p = s.p
    # curly grain: long rings with a gentle ripple
    w = replace(s, p=p + np.column_stack([np.zeros(len(p)), 0.012 * np.sin(p[:, 0] * 7 + 2 * N.fbm(p * 0.8, 2)),
                                          0.03 * N.fbm(p * [0.8, 2, 2], 3)]))
    col, h, rgh, late = wood(w, N, "#A04C36", "#6C2416", spacing=0.08, depth=1.6, arch=0.7, contrast=0.8,
                             fibre=0.07, tone=0.1, pores=0.12, rough=(0.36, 0.52), end="#401008")
    # fiddleback: bands of light across the grain that shift as it turns
    fid = np.sin(p[:, 0] * 30 + 3 * N.fbm(p * [0.6, 3, 3], 3))
    fade = smoothstep(-0.3, 0.5, N.fbm(p * 0.5, 2))
    col *= (1 + 0.07 * fid * fade)[:, None]
    # gum flecks and pin knots
    d1, _, ids, _ = N.cells(p, 0.05, 1.0, (6.0, 1.0, 1.0))
    gum = (1 - smoothstep(0.08, 0.2, d1)) * (hash01(ids, N.seed + 5) < 0.12)
    col = mix(col, hexc("#3A120A"), gum * 0.6)
    pin, _ = N.specks(p, 0.22, 0.25, 0.12)
    ring = np.clip(pin * 4 - 2.5, 0, 1)
    col = mix(col, hexc("#2A0C06"), np.clip(pin * 2, 0, 1) * 0.75)
    col = mix(col, hexc("#A04A30"), ring * 0.2)
    h = h - 0.0015 * gum + 0.001 * np.clip(pin * 2, 0, 1)
    return _wood_out(s, N, col, h, rgh, pale="#E0A080", dent=0.04)


@recipe("willow")
def willow(s, N):
    p = s.p
    # long wavy grain: the rings swaying along the board
    wav = 0.2 * np.sin(p[:, 0] * 1.1 + 1.6 * N.fbm(p * [0.3, 0.5, 0.5], 2)) + 0.08 * N.fbm(p * [0.6, 1, 1], 2)
    w = replace(s, p=p + np.column_stack([np.zeros(len(p)), 0.3 * wav, wav]))
    col, h, rgh, late = wood(w, N, "#AE9862", "#7C6A3C", spacing=0.1, depth=1.8, arch=0.25, contrast=0.8,
                             fibre=0.07, tone=0.07, rough=(0.5, 0.68), end="#403418")

    def leaf(a, b, rnd):
        L = 0.75 + 0.35 * rnd(0)
        A = a / L + 0.5
        bend = 0.12 * (rnd(1) - 0.5) * (A ** 2)
        al, rim, vein = _leaf(A, (b / L) - bend, width=0.22, stalk=0.08)
        g = 0.3 + 0.5 * rnd(2)
        c = ramp(g + 0.25 * (A - 0.5), [(0, "#4E5A22"), (0.5, "#76862E"), (1, "#B4B456")])
        c = mix(c, hexc("#C8C888"), vein * 0.35)
        c = mix(c, c * 0.8, rim * 0.4)
        sh = _edge(0.14 - np.abs(b / L - bend), 0.08) * (A > -0.1) * (A < 1.1)
        return {"alpha": al, "col": c, "h": al * (0.003 + 0.003 * rim) - 0.001 * vein, "shadow": sh * 0.6}

    lay = _scatter(s, N, 0.9, 0.22, leaf, seed=3, spin=0.3, angle=0.2, reach=0.85)
    col, h = lay.over(col, h, 0.3)
    rgh = rgh * (1 - lay.A) + lay.A * 0.55
    return _wood_out(s, N, col, h, rgh, pale="#D6C89A", dent=0.05)


@recipe("palmwood")
def palmwood(s, N):
    p = s.p
    x, y, z = p.T
    q = N.warp(p, 0.03, 2.0, 2)
    col = ramp(0.5 + 0.3 * N.fbm(p * [0.3, 2, 2], 3) + 0.1 * N.fbm(p * [2, 30, 30], 2),
               [(0, "#9A6C40"), (0.5, "#BA8C58"), (1, "#D6AE78")])
    # vascular bundles: dark fibres drawn out along the trunk, thicker
    # toward its outside
    outer = smoothstep(0.2, 1.6, np.abs(z)) if _slab(s) else _ones(s, 0.5)
    d1, _, ids, _ = N.cells(q, 0.028, 1.0, (8.0, 1.0, 1.0))
    bundle = (1 - smoothstep(0.1, 0.28, d1)) * (hash01(ids, N.seed + 2) < 0.3 + 0.4 * outer)
    strand = N.fbm(q * [1.0, 70, 70], 2)
    col = mix(col, hexc("#4A2C16"), bundle * 0.75)
    col *= (1 + 0.08 * strand)[:, None]
    h = 0.0015 * bundle + 0.0008 * strand
    # ring scars where the old fronds fell, wavering round the trunk
    rng = np.random.default_rng(N.seed + 4)
    xs_ = np.cumsum(rng.uniform(0.5, 1.3, 24)) - 6.0
    xw = x + 0.09 * np.sin(z * 1.7 + 1.3) + 0.07 * N.fbm(p * [0.5, 2.5, 2.5], 3)
    j = np.clip(np.searchsorted(xs_, xw), 1, len(xs_) - 1)
    dx = np.minimum(np.abs(xw - xs_[j - 1]), np.abs(xw - xs_[j]))
    brk = smoothstep(-0.3, 0.3, N.fbm(p * [1.5, 2.5, 2.5], 3))
    scar = np.exp(-(dx / 0.03) ** 2) * (0.35 + 0.65 * brk)
    lip = np.exp(-((dx - 0.06) / 0.035) ** 2) * brk
    col = mix(col, hexc("#6E4624"), scar * 0.5)
    col = mix(col, hexc("#D8B484"), lip * 0.25)
    h = h - 0.004 * scar + 0.003 * lip
    rgh = 0.72 + 0.1 * scar - 0.05 * bundle
    # the ends: the trunk's cross-section, dark dots in pale pith
    endf = facing(s, 0)
    if endf.any():
        dots, _ = N.specks(p, 0.03, 0.55, 0.35)
        ecol = ramp(0.5 + 0.4 * N.fbm(p * 8, 2), [(0, "#C8A274"), (1, "#E0C092")])
        ecol = mix(ecol, hexc("#3A2210"), dots * 0.85)
        col = mix(col, ecol, endf)
        h = h * (1 - endf) + endf * (-0.002 * dots)
    return _wood_out(s, N, col, h, rgh, pale="#E2C69A", dent=0.05)


@recipe("ebonwood")
def ebonwood(s, N):
    p = s.p
    col, h, rgh, late = wood(s, N, "#3C2C32", "#1A1216", spacing=0.055, depth=1.4, arch=0.45, contrast=0.9,
                             fibre=0.05, tone=0.08, pores=0.25, rough=(0.2, 0.32), end="#000000")
    # Macassar streaks: broad paler bands of purple-brown with the grain
    q = N.warp(p, 0.06, 0.8, 3)
    band = smoothstep(0.35, 0.7, N.fbm(q * [0.22, 4.5, 4.5], 4))
    col = mix(col, hexc("#5C4250") * (0.85 + 0.3 * late)[:, None], band * 0.55)
    # a deep polish: the pores filled, the late wood glassy
    rgh = rgh - 0.06 * band
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#5A4650", dent=0.03)
    return Out(col, h, rgh, _ones(s, 0))


# =================================================================== bone, shell, hide


@recipe("bone")
def bone(s, N):
    p = s.p
    q = N.warp(p, 0.12, 0.8, 3)
    tone = N.fbm(q * 0.9, 4)
    mott = N.fbm(q * 4.0, 3)
    col = ramp(0.5 + 0.3 * tone + 0.12 * mott, [(0, "#B8A078"), (0.45, "#DACAA4"), (1, "#F4EAD2")])
    # pores and the odd larger foramen, dark in their depths
    d1, _, ids, _ = N.cells(p, 0.02, 1.0, (1.6, 1.0, 1.0))
    pore = (1 - smoothstep(0.12, 0.3, d1)) * (hash01(ids, N.seed + 3) < 0.22)
    col = mix(col, hexc("#7A6446"), pore * 0.6)

    def foramen(a, b, rnd):  # a little hole where a vessel went in, with a soft lip
        r = np.hypot(a / (1.6 + 0.8 * rnd(0)), b) / (0.03 + 0.025 * rnd(1))
        al = _edge(1.6 - r, 0.25)
        c = ramp(np.clip(r, 0, 1.6) / 1.6, [(0, "#2E2214"), (0.45, "#5A4630"), (0.62, "#C2AE86"), (1, "#D8C8A2")])
        return {"alpha": al, "col": c, "h": -0.004 * (1 - smoothstep(0.5, 1.0, r)) + 0.0008 * _edge(1.6 - r, 0.4)}

    lay = _scatter(s, N, 0.5, 0.16, foramen, seed=31, reach=0.6, spin=0.2)
    col, h0 = lay.over(col, np.zeros(len(p)), 0.0)
    # old bone crazes: a fine net of shallow cracks, and here and there a deep one
    e1, e2, _, _ = N.cells(N.warp(p, 0.03, 3.0, 2), 0.22, 1.0)
    craze = (1 - smoothstep(0.0, 0.035, e2 - e1)) * smoothstep(0.0, 0.5, N.fbm(p * 0.8 + 4.0, 2))
    col = mix(col, col * 0.72, craze * 0.7)
    cr = N.ridged(N.warp(p, 0.1, 1.2, 2) * [0.8, 2.2, 2.2], 3)
    crack = smoothstep(0.93, 0.98, cr) * smoothstep(0.1, 0.5, N.fbm(p * 0.5, 2))
    col = mix(col, hexc("#4A3A26"), crack * 0.85)
    # the surface undulates, smooth and a little polished where handled
    und = N.fbm(p * 1.3, 3)
    stain = smoothstep(0.3, 0.9, N.fbm(p * 0.7 + 9.0, 3))
    col = mix(col, hexc("#B89468"), stain * 0.3)
    h = h0 + 0.008 * und + 0.0008 * mott - 0.003 * pore - 0.002 * craze - 0.008 * crack
    rgh = 0.38 + 0.08 * mott + 0.2 * pore + 0.1 * craze
    # the ends: spongy bone, a honeycomb of struts
    endf = facing(s, 0)
    if endf.any():
        e1, e2, _, _ = N.cells(N.warp(p, 0.01, 8.0, 2), 0.035, 1.0)
        strut = 1 - smoothstep(0.02, 0.12, e2 - e1)
        ecol = mix(hexc("#6A5A42"), hexc("#E8DCC0"), strut)
        col = mix(col, ecol, endf)
        h = h * (1 - endf) + endf * (0.004 * strut - 0.004)
        rgh = rgh * (1 - endf) + endf * 0.85
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#F8F2E4", chip=0.05, reach=0.05, dirt=0.18)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("shell")
def shell(s, N):
    p = s.p
    q = _flat(s)
    hinge = np.array([0.0, 2.25]) if _slab(s) else np.array([0.0, 1.4])
    d = q - hinge
    r = np.hypot(d[:, 0], d[:, 1])
    th = np.arctan2(d[:, 0], -d[:, 1]) + 0.015 * N.fbm(p * 1.5, 2)
    k = 48.0
    rib_i = np.round(th * k / (2 * PI))
    ph = th * k / (2 * PI) - rib_i
    rib = np.cos(ph * PI) ** 2
    # growth lines: fine rings out from the hinge, a few strong checks
    gl = 0.5 + 0.5 * np.sin(r * 70 + 2 * N.fbm(p * 0.6, 2))
    check = np.exp(-(((r + 0.1 * N.fbm(p * 0.8, 2)) % 0.62 - 0.31) / 0.012) ** 2)
    ray = hash01(rib_i.astype(np.int64) + 50, N.seed)
    tone = 0.45 + 0.25 * smoothstep(0.6, 4.0, r) + 0.15 * (ray > 0.7) + 0.1 * N.fbm(p * 0.8, 3)
    col = ramp(tone + 0.12 * rib, [(0, "#E2B4A2"), (0.5, "#F2D2C4"), (1, "#FCEAE0")])
    col = mix(col, hexc("#E6A8A0"), (ray > 0.82) * 0.35 * (0.5 + 0.5 * rib))
    col = mix(col, hexc("#C8A090"), check * 0.4)
    # pearly: a faint drifting play of colour
    sheen = hue(0.3 * th + 0.25 * r + 0.4 * N.fbm(p * 0.7, 3))
    col = mix(col, saturate(sheen, 0.45) * 0.35 + col * 0.75, 0.55 * smoothstep(-0.3, 0.5, N.fbm(p * 0.9, 3)))
    h = 0.02 * rib - 0.002 * check + 0.0008 * gl
    rgh = 0.26 + 0.1 * (1 - rib) + 0.1 * check
    # the ends and sides: thin layers of shell
    side = 1 - on_top_or(s)
    lay = 0.5 + 0.5 * np.sin(p[:, 1] * 260 + 3 * N.fbm(p * 2, 2))
    col = mix(col, mix(hexc("#F0DCD4"), hexc("#FFF6F4"), lay), side * 0.6)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#FFF4F6", chip=0.05, reach=0.04, dirt=0.1)
    return Out(col, h, rgh, _ones(s, 0))


def on_top_or(s):
    """How much a texel faces up on a slab; everywhere on other things."""
    return facing(s, 1, 1) if _slab(s) else _ones(s, 1.0)


@recipe("leather")
def leather(s, N):
    p = s.p
    q = _flat(s)
    slab = _slab(s)
    # pebbled grain: a fine net of creases between little pebbles
    d1, d2, _, _ = N.cells(N.warp(p, 0.004, 20.0, 2), 0.016, 0.9)
    net = 1 - smoothstep(0.0, 0.14, d2 - d1)
    tone = N.fbm(p * [0.9, 1.4, 1.4], 4)
    col = ramp(0.55 + 0.18 * tone + 0.08 * N.fbm(p * 12, 2), [(0, "#4E2A18"), (0.5, "#7A4A2E"), (1, "#9A6640")])
    col = mix(col, col * 0.62, net * 0.55)
    # folds: long soft creases where it has been bent
    fold = smoothstep(0.86, 0.97, N.ridged(N.warp(p, 0.15, 0.6, 2) * [0.6, 0.9, 0.9], 2))
    col = mix(col, col * 0.7, fold * 0.6)
    h = 0.0012 * (1 - net) - 0.004 * fold
    rgh = 0.6 + 0.12 * net
    if slab:
        x, z = q.T
        e = np.minimum(3.96 - np.abs(x), 1.64 - np.abs(z))
        along = np.where(3.96 - np.abs(x) < 1.64 - np.abs(z), z, x)
        panels = [e]
        # a seam across: two panels stitched together
        xs = 0.35 + 0.04 * np.sin(z * 1.3)
        e2 = np.abs(x - xs)
        step = smoothstep(-0.004, 0.004, x - xs)
        h = h + 0.003 * step
        col = mix(col, col * 0.55, np.exp(-(e2 / 0.008) ** 2) * 0.8)
        for ee, aa, off in ((e, along, 0.2), (e2, z, 0.1)):
            # a tooled line pressed in, then a row of stitches
            tool = np.exp(-((ee - off - 0.13) / 0.01) ** 2) if off > 0.15 else 0.0
            f = (aa / 0.13) % 1.0
            dash = (np.abs(ee - off) < 0.016) * (f > 0.15) * (f < 0.85)
            hole = np.exp(-((np.abs(f - 0.5) - 0.38) / 0.04) ** 2) * (np.abs(ee - off) < 0.02)
            thread = dash * (0.6 + 0.4 * np.cos((f - 0.5) * PI * 1.6))
            col = mix(col, col * 0.5, np.clip(tool * 0.8 + hole * 0.5, 0, 1))
            col = mix(col, ramp(thread, [(0, "#A08A62"), (1, "#E2D2A8")]), dash * 0.95)
            h = h - 0.003 * tool + 0.004 * thread - 0.002 * hole
            rgh = rgh * (1 - dash) + dash * 0.75
        # burnished, darker edges
        burn = 1 - smoothstep(0.0, 0.12, e)
        col = mix(col, col * 0.55, burn * 0.7)
    else:  # a hammer: stitched panels round its head
        a, b = q.T
        k = np.round(a / 0.9)
        ee = np.abs(a - k * 0.9)
        f = (b / 0.12) % 1.0
        dash = (np.abs(ee - 0.07) < 0.015) * (f > 0.15) * (f < 0.85)
        col = mix(col, col * 0.5, np.exp(-(ee / 0.01) ** 2))
        col = mix(col, hexc("#D8C49C"), dash * 0.9)
        h = h + 0.004 * dash - 0.003 * np.exp(-(ee / 0.01) ** 2)
    w = wear(s, N, 0.03)
    col = mix(col, col * 0.6, w * 0.5)
    rgh = rgh - 0.2 * w
    h = h + rounded(s, 0.05, 0.01)
    g = grime(s, N, 0.3)
    col = col * (1 - 0.2 * g)[:, None]
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0.05, 1), _ones(s, 0))


@recipe("hide")
def hide(s, N):
    p = s.p
    slab = _slab(s)
    tone = N.fbm(p * 0.8, 4)
    col = ramp(0.5 + 0.3 * tone + 0.1 * N.fbm(p * 4, 3), [(0, "#7A4C2A"), (0.5, "#9C6C44"), (1, "#BC8E60")])
    # thin places let the light through: paler, a little orange
    thin = smoothstep(0.3, 0.85, N.fbm(p * [0.5, 1.2, 1.2] + 3.3, 3))
    col = mix(col, hexc("#CC9A64"), thin * 0.3)
    # spots: the animal's markings, ragged-edged
    qw = N.warp(p, 0.22, 1.1, 3)
    spot = smoothstep(0.3, 0.38, N.fbm(qw * 1.3, 4))
    col = mix(col, ramp(0.5 + 0.5 * N.fbm(p * 3, 2), [(0, "#3A2010"), (1, "#5E3A20")]), spot * 0.85)
    # wrinkles and pores
    wr = smoothstep(0.86, 0.97, N.ridged(N.warp(p, 0.05, 2.0, 2) * [3.0, 3.0, 3.0], 3))
    pores, _ = N.specks(p, 0.014, 0.25, 0.3)
    col = mix(col, col * 0.7, wr * 0.5 + pores * 0.3)
    h = -0.003 * wr - 0.001 * pores + 0.0015 * N.fbm(p * 6, 3)
    rgh = 0.55 + 0.15 * spot + 0.1 * wr
    if slab:  # a thong laced through holes along both long edges
        x = p[:, 0]
        t_in = np.where(np.abs(s.n[:, 2]) > 0.7, -(TOP - p[:, 1]), 1.64 - np.abs(p[:, 2]))
        pitch = 0.34
        k = np.round(x / pitch)
        xl = x - k * pitch
        d = np.full(len(p), 9.0)
        for o in (-1, 0, 1):
            pts = np.column_stack([xl - o * pitch, t_in])
            d = np.minimum(d, _segd(pts, (0.0, 0.16), (0.17, -0.24)))
        thong = 1 - smoothstep(0.026, 0.034, d)
        hole = 1 - smoothstep(0.03, 0.04, np.hypot(xl, t_in - 0.16))
        twist = 0.5 + 0.5 * np.cos(d / 0.03 * PI)
        tcol = ramp(twist * 0.8 + 0.2 * N.fbm(p * 30, 2), [(0, "#8A5A30"), (1, "#D4A672")])
        col = mix(col, hexc("#1E120A"), hole * 0.9)
        col = mix(col, tcol, thong)
        h = h - 0.006 * hole + thong * (0.006 * twist + 0.002)
        rgh = rgh * (1 - thong) + thong * 0.4
    col, h, rgh = _soft_weather(s, N, col, h, rgh)
    return Out(col, h, rgh, _ones(s, 0))


def _segd(q, a, b):
    a = np.asarray(a, float)
    b = np.asarray(b, float)
    ab = b - a
    t = np.clip(((q - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(q - (a + t[:, None] * ab), axis=1)


def _soft_weather(s, N, col, h, rgh, *, dark=0.35, polish=0.15):
    """Hide and hair: edges rounded and rubbed darker and smoother, grime
    in the hollows and underneath; no chips."""
    w = wear(s, N, 0.035)
    col = mix(col, col * (1 - dark), w * 0.6)
    rgh = rgh - polish * w
    h = h + rounded(s, 0.06, 0.012)
    g = grime(s, N, 0.3)
    col = col * (1 - 0.22 * g)[:, None]
    return np.clip(col, 0, 1), h, np.clip(rgh, 0.04, 1)


# =================================================================== feather and fur


def _locks(s, N, *, pitch, row, length, width, tip=0.4, sharp=1.0, curve=0.0, wobble=0.06, flow=0.0):
    """Things lying along X in staggered rows (feathers, locks of hair),
    their tips toward -X, each lying over the base of the one before it
    like shingles. Returns per texel (u, v, id, shadow, hw): u along its
    one from the tip (0) to the base (1), v across it in its half widths
    (-1..1), shadow from the ones lying over it, hw its half width there in
    studs. sharp 1 rounds the tips, more makes them pointed; flow turns
    the rows with the surface's lie by up to that many radians."""
    q = planar(s)
    q = q + 0.12 * pitch * np.column_stack([N.fbm(s.p * 0.5, 2), N.fbm(s.p * 0.5 + 9.0, 2)])
    if flow:
        ang = flow * N.fbm(s.p * 0.35 + 4.0, 3)
        c, sn = np.cos(ang), np.sin(ang)
        q = np.column_stack([q[:, 0] * c + q[:, 1] * sn, -q[:, 0] * sn + q[:, 1] * c])
    K = len(q)
    r0 = np.floor(q[:, 1] / row)
    span = int(np.ceil(1.3 * length / pitch)) + 1

    def each():
        for dr in (-2, -1, 0, 1, 2):
            rr = r0 + dr
            off = (rr % 2) * 0.5 * pitch + 0.3 * pitch * np.sin(rr * 2.3)
            c0 = np.floor((q[:, 0] - off) / pitch)
            for dc in range(-span, 2):
                cc = c0 + dc
                ids = (rr.astype(np.int64) * 7919 + cc.astype(np.int64)) & 0x7FFFFFFF
                jl = length * (0.85 + 0.3 * hash01(ids, N.seed + 31))
                bend = curve * (hash01(ids, N.seed + 32) - 0.5)
                cx = cc * pitch + off + 0.25 * pitch * (hash01(ids, N.seed + 34) - 0.5)
                u = (q[:, 0] - cx) / jl
                hw = width / 2 * (0.85 + 0.3 * hash01(ids, N.seed + 35))
                cz = (rr + 0.5) * row + 0.3 * row * (hash01(ids, N.seed + 33) - 0.5)
                vv = (q[:, 1] - cz) / hw - bend * np.clip(1 - u, 0, 1) ** 2 * 2
                ut = np.clip(u / tip, 0, 1)
                w = (1 - (1 - ut) ** 2) ** (0.5 * sharp) * (1 - 0.3 * np.clip(u, 0, 1))
                w = w * (1 + wobble * N.perlin(np.column_stack([u * 9, vv * 0.8, (ids % 97) * 1.37])))
                yield cx, u, vv, w, ids, jl, hw

    best = np.full(K, -np.inf)
    U = np.ones(K)
    V = np.zeros(K)
    I = np.zeros(K, np.int64)
    HW = np.full(K, width / 2)
    for cx, u, vv, w, ids, jl, hw in each():
        take = (u >= 0) & (u <= 1) & (np.abs(vv) < w) & (cx > best)
        best = np.where(take, cx, best)
        U = np.where(take, u, U)
        V = np.where(take, vv / np.maximum(w, 1e-3), V)
        I = np.where(take, ids, I)
        HW = np.where(take, hw * np.maximum(w, 0.05), HW)
    sh = np.zeros(K)
    for cx, u, vv, w, ids, jl, hw in each():
        up = cx > best + 1e-6
        dx = np.maximum(-u, 0) * jl
        dz = np.maximum(np.abs(vv) - w, 0) * hw
        d = np.hypot(dx, dz) + 1e9 * (u > 1)
        sh = np.maximum(sh, up * np.exp(-d / (0.25 * width)))
    return U, V, I, sh, HW


def _barbs(U, V, I, hw, length, N, freq=26.0, slope=1.0, seed=0):
    """A feather's vanes: barbs running out from its shaft toward its tip.
    Returns (barb 0..1 lines, rachis, split gaps between barbs)."""
    along = U * length + slope * np.abs(V) * hw
    ph = along * freq + 0.6 * N.perlin(np.column_stack([U * 20, V * 3, (I % 89) * 1.1]))
    barb = 0.5 + 0.5 * np.cos(2 * PI * ph)
    raw = 0.06 + 0.05 * U
    rachis = 1 - smoothstep(raw, raw + 0.05, np.abs(V))
    gap = hash01((I * 131 + np.floor(ph).astype(np.int64) * 7 + (V > 0)) & 0x7FFFFFFF, N.seed + seed)
    split = (gap < 0.07) * smoothstep(0.15, 0.3, np.abs(V)) * (np.abs((ph % 1.0) - 0.5) > 0.38)
    return barb, rachis, split


@recipe("feather")
def feather(s, N):
    L = 1.5
    u, v, sid, sh, hw = _locks(s, N, pitch=0.55, row=0.34, length=L, width=0.62, tip=0.45, sharp=1.0,
                               curve=0.25)
    barb, rachis, split = _barbs(u, v, sid, hw, L, N, freq=24.0, slope=1.1)
    t = hash01(sid, N.seed)
    shade = ramp(t, [(0, "#D2D0DA"), (0.35, "#E2E0E8"), (0.7, "#F0EEF4"), (1, "#FCFBFE")])
    # a soft grey bar across some, near the tip
    bar = (hash01(sid, N.seed + 2) < 0.3) * np.exp(-((u - 0.12) / 0.04) ** 2)
    col = mix(shade, shade * 0.82, bar)
    col = col * (0.9 + 0.1 * barb)[:, None]
    col = mix(col, hexc("#FBF8F0"), rachis * 0.8)
    col = mix(col, col * 0.62, split * 0.8)
    edge = smoothstep(0.75, 1.0, np.abs(v))
    col = mix(col, col * 0.88, edge * 0.5)
    col = col * (1 - 0.25 * sh)[:, None]
    # high where it lies over the one before, sinking under the next
    h = 0.014 * (1 - u) * (1 - 0.5 * edge) + 0.0015 * barb + 0.0025 * rachis - 0.003 * split - 0.006 * sh
    rgh = 0.8 - 0.35 * rachis
    col, h, rgh = _soft_weather(s, N, col, h, rgh, dark=0.1, polish=0.05)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("fur")
def fur(s, N):
    L = 0.75
    u, v, sid, sh, hw = _locks(s, N, pitch=0.2, row=0.085, length=L, width=0.2, tip=0.55, sharp=2.6,
                               curve=0.7, wobble=0.15, flow=0.5)
    t = hash01(sid, N.seed)
    # hairs running the length of each lock, gathering toward its tip
    k = 9 + np.floor(4 * hash01(sid, N.seed + 3))
    hair = 0.5 + 0.5 * np.cos(PI * v * k + 2 * N.perlin(np.column_stack([u * 8, v * 2, (sid % 83) * 1.3])))
    fine = N.perlin(np.column_stack([u * L * 6, v * 14, (sid % 61) * 0.9]))
    col = ramp(0.45 + 0.25 * t + 0.2 * hair + 0.1 * N.fbm(s.p * 0.6, 3),
               [(0, "#86705A"), (0.4, "#B49A7E"), (0.75, "#D0B898"), (1, "#EADCC2")])
    tipc = ramp(hash01(sid, N.seed + 4), [(0, "#6A5440"), (1, "#8A7058")])
    col = mix(col, tipc, (1 - smoothstep(0.03, 0.25, u)) * 0.7)
    col = col * (0.88 + 0.12 * fine)[:, None] * (1 - 0.45 * sh)[:, None]
    col = mix(col, col * 0.8, smoothstep(0.7, 1.0, np.abs(v)) * 0.5)
    h = 0.016 * (1 - u) + 0.003 * hair + 0.001 * fine - 0.008 * sh
    rgh = 0.86 + 0.06 * sh
    g = grime(s, N, 0.25)
    col = col * (1 - 0.2 * g)[:, None]
    h = h + rounded(s, 0.08, 0.012)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0, 1), _ones(s, 0))


# =================================================================== woods with things on them


_AUTUMN = [(0, "#7E1E10"), (0.2, "#B0301A"), (0.4, "#D2561C"), (0.6, "#E68A22"), (0.8, "#E8B030"),
           (1, "#C89A3A")]


@recipe("autumnwood")
def autumnwood(s, N):
    col, h, rgh, late = wood(s, N, "#C47A3E", "#8A4620", spacing=0.1, depth=1.5, arch=0.5, contrast=0.85,
                             fibre=0.06, tone=0.08, pores=0.3, rough=(0.48, 0.64), end="#3A1A08")

    def leaf(a, b, rnd):
        kind = (rnd(0) < 0.55)[:, None]
        R = 0.32 + 0.12 * rnd(1)
        # a maple leaf, five pointed lobes, or an elm or beech leaf
        m = np.column_stack(_polar_leaf(a / R * 0.5, b / R * 0.5, 5, 0.5, 1.8, R=0.5, teeth=0.1, notch=0.2))
        e = np.column_stack(_leaf(a / (2.2 * R) + 0.5, b / (2.2 * R), width=0.55, stalk=0.1))
        al, rim, vein = np.where(kind, m, e).T
        t = rnd(2)
        c = ramp(t + 0.12 * (rim - 0.5), _AUTUMN)
        c = mix(c, hexc("#5A2A10"), smoothstep(0.75, 1.0, rim) * 0.35 * rnd(3))  # browning rims
        spots = smoothstep(0.45, 0.6, N.perlin(np.column_stack([a * 9 + rnd(4) * 40, b * 9, rnd(5) * 40])))
        c = mix(c, hexc("#4A2008"), spots * 0.5)
        c = mix(c, saturate(c * 1.15, 0.8), vein * 0.4)
        curl = 0.004 + 0.006 * rim ** 2
        sh = _edge(R * 1.05 - np.hypot(a, b), 0.12)
        return {"alpha": al, "col": c, "h": al * curl - 0.001 * vein, "shadow": sh * 0.7}

    lay = _scatter(s, N, 0.6, 0.38, leaf, seed=5, reach=0.8)
    col, h = lay.over(col, h, 0.35)
    rgh = rgh * (1 - lay.A) + lay.A * 0.62
    return _wood_out(s, N, col, h, rgh, pale="#E0A870", dent=0.05)


def _boards(s, N, early, late, *, widths, seed=0, **kw):
    """Planks side by side across Z (round a hammer: across its faces),
    each sawn from its own log: (col, h, rgh, late, gap)."""
    q = _flat(s)
    rng = np.random.default_rng(N.seed + seed)
    w = rng.uniform(0.8, 1.2, widths)
    w = w / w.sum() * 3.28
    edges = np.concatenate([[-1.64], -1.64 + np.cumsum(w)])
    zz = q[:, 1] if _slab(s) else ((q[:, 1] + 1.64) % 3.28) - 1.64
    i = np.clip(np.searchsorted(edges, zz) - 1, 0, widths - 1)
    # each board its own log: mirrored or not, and its pith somewhere
    # else under it (small moves only: the noise's cells span the block)
    flip = np.where(hash01(i + 70, N.seed + seed) < 0.5, -1.0, 1.0)
    u = (hash01(i + 80, N.seed + seed) - 0.5) * 0.9
    zc = (edges[i] + edges[i + 1]) / 2 if _slab(s) else 0.0
    p = s.p
    ws = replace(s, p=np.column_stack([p[:, 0] * flip + 0.4 * i, p[:, 1], p[:, 2] - zc + u]))
    col, h, rgh, late = wood(ws, N, early, late, **kw)
    d = np.minimum(zz - edges[i], edges[i + 1] - zz)
    gap = 1 - smoothstep(0.008, 0.02, d)
    bev = 1 - smoothstep(0.0, 0.05, d)
    col = mix(col, col * 0.85, bev * 0.5)
    col = mix(col, hexc("#1E140C"), gap * 0.9)
    h = h - 0.012 * gap - 0.003 * bev
    return col, h, rgh, late, gap


def _ivy(a, b, rnd):
    R = 0.5
    al, rim, vein = _polar_leaf(a, b, 3, 0.32, 1.2, R=R, notch=0.35)
    t = rnd(0)
    c = ramp(0.35 + 0.35 * t + 0.2 * (1 - rim), [(0, "#1E3A12"), (0.5, "#33602A"), (1, "#5E8E3A")])
    c = mix(c, hexc("#A8C888"), vein * 0.45)
    gloss = 0.3
    sh = _edge(R * 1.05 - np.hypot(a, b), 0.12)
    return {"alpha": al, "col": c, "h": al * (0.006 + 0.004 * rim) - 0.0012 * vein, "shadow": sh * 0.7,
            "x_rough": np.full(len(a), gloss)}


@recipe("vinewood")
def vinewood(s, N):
    col, h, rgh, late, gap = _boards(s, N, "#B08A58", "#7E5A34", widths=4, spacing=0.09, depth=1.3, arch=0.5,
                                     contrast=0.8, fibre=0.07, tone=0.08, rough=(0.52, 0.7), end="#3A2410")
    q = _flat(s)
    rng = np.random.default_rng(N.seed + 8)
    paths, leaves = [], []
    starts = [(-4.3, rng.uniform(-1.0, 1.0), rng.uniform(-0.2, 0.2)), (4.3, rng.uniform(-1.0, 1.0), PI + rng.uniform(-0.2, 0.2)),
              (rng.uniform(-2, 2), 2.0, -PI / 2 + rng.uniform(-0.3, 0.3))]
    for sx, sz, hd in starts:
        pts = _smooth_path(_path(rng, (sx, sz), hd, 70, 0.15, 0.12, box=(4.6, 2.4)))
        if len(pts) < 10:
            continue
        r = np.full(len(pts), 0.028)
        paths.append((pts, r))
        arc = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
        tpos = np.arange(0.2, arc[-1], 0.3) + rng.uniform(-0.05, 0.05)
        for k, t in enumerate(tpos):
            j = int(np.searchsorted(arc, t))
            j = min(max(j, 1), len(pts) - 2)
            tg = pts[j + 1] - pts[j - 1]
            ang = np.arctan2(tg[1], tg[0]) + (1 if k % 2 else -1) * rng.uniform(0.7, 1.3)
            size = rng.uniform(0.24, 0.36)
            c = pts[j] + np.array([np.cos(ang), np.sin(ang)]) * size * 0.75
            leaves.append((c[0], c[1], ang, size))

    def stem(u, t, side, along, k):
        al = 1 - smoothstep(0.85, 1.05, u)
        c = ramp(0.5 + 0.3 * np.sin(t * 40) * 0, [(0, "#4A3A1E"), (1, "#6A5A2A")]) * (0.8 + 0.25 * _round(u))[:, None]
        return {"alpha": al, "col": c, "h": 0.006 * _round(u) * al, "shadow": np.exp(-((u - 1.2) / 0.5) ** 2) * 0.6}

    lay = _tubes(q, paths, stem)
    lay = _stamp(q, leaves, lambda a, b, it: _ivy(a, b, lambda k: hash01(np.full(len(a), int(it[0] * 1000)), k)),
                 layers=lay, reach=0.7)
    col, h = lay.over(col, h, 0.4)
    rgh = rgh * (1 - lay.A) + lay.A * 0.35
    return _wood_out(s, N, col, h, rgh, pale="#D8BC92", dent=0.05)


@recipe("mosswood")
def mosswood(s, N):
    p = s.p
    col, h, furrow = _bark(s, N, [(0, "#2A1C12"), (0.5, "#46301E"), (1, "#6A4C32")], scale=0.8, plate=0.25,
                           depth=0.018)
    rgh = 0.85 - 0.05 * furrow
    up = facing(s, 1, 1) if _slab(s) else smoothstep(-0.5, 0.6, -s.n[:, 2])
    # a thick cushion of moss over most of the top, thinning down the sides
    cover = N.fbm(p * 0.8, 4) + 0.35 * N.fbm(p * 3, 3) + 0.7 * up - 0.75 + 0.25 * furrow
    moss = smoothstep(0.0, 0.25, cover)
    d1, d2, ids, _ = N.cells(N.warp(p, 0.004, 25.0, 2), 0.016, 1.0)
    tuft = 1 - d1
    frond = N.fbm(p * 140, 2)
    t = hash01(ids, N.seed + 3)
    patch = N.fbm(p * 1.7 + 3.0, 3)
    mcol = ramp(0.25 + 0.3 * tuft + 0.2 * frond + 0.15 * t + 0.25 * patch,
                [(0, "#1E300C"), (0.35, "#3A5616"), (0.65, "#6A8A24"), (0.85, "#9AAE3A"), (1, "#C4C660")])
    mcol = mix(mcol, hexc("#2A3A10"), (1 - smoothstep(0.0, 0.25, d2 - d1)) * 0.4)
    # here and there a capsule on its red stalk
    cap, _ = N.specks(p, 0.05, 0.12, 0.18)
    mcol = mix(mcol, hexc("#8A4A22"), cap * 0.8)
    col = mix(col, mcol, moss)
    h = h * (1 - moss) + moss * (0.02 + 0.012 * smoothstep(0.0, 0.5, cover) + 0.004 * tuft + 0.002 * frond)
    rgh = rgh * (1 - moss) + moss * 0.95
    # the ends: the log's rings inside its bark
    wcol, wh, wr, _ = wood(s, N, "#8A6A48", "#5A3E28", spacing=0.07, depth=0.6, centre=0.0, arch=0.1)
    endf = facing(s, 0) * smoothstep(0.03, 0.08, s.edge)
    col = mix(col, wcol, endf)
    h = h * (1 - endf) + wh * endf
    rgh = rgh * (1 - endf) + wr * endf
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#6A5A3A", dent=0.0)
    return Out(col, h, rgh, _ones(s, 0))


# =================================================================== chitin, amber, slime


@recipe("chitin")
def chitin(s, N):
    p = s.p
    q = N.warp(p, 0.03, 1.5, 2)
    d1, d2, ids, cen = N.cells(q, 0.42, 0.85, (1.5, 1.0, 1.0))
    seam = 1 - smoothstep(0.0, 0.05, d2 - d1)
    dome = np.clip(1 - d1 ** 2, 0, 1)
    tone = hash01(ids, N.seed)
    base = ramp(0.35 + 0.25 * tone + 0.2 * N.fbm(p * 1.5, 3), [(0, "#1E1620"), (0.5, "#382C3C"), (1, "#54465A")])
    # the oily sheen of a beetle's back: a thin film shifting violet to blue,
    # green and bronze across each plate
    t = 0.5 + 0.35 * N.fbm(q * 1.1, 3) + 0.3 * (d1 - 0.5) + 0.2 * (tone - 0.5)
    film = ramp(t, [(0, "#3A2A6A"), (0.3, "#6A3AA8"), (0.55, "#3A5AA0"), (0.75, "#2A7A70"), (1, "#8A6A30")])
    on = smoothstep(0.0, 0.8, N.fbm(q * 0.7 + 2.0, 3)) * (0.4 + 0.6 * dome)
    col = mix(base, film, on * 0.5)
    # fine punctures in rows along each plate, and growth lines near its rim
    pits, _ = N.specks(p, 0.02, 0.4, 0.3)
    col = mix(col, col * 0.5, pits * 0.5)
    rim = np.exp(-((d2 - d1 - 0.12) / 0.04) ** 2)
    col = mix(col, col * 1.25, rim * 0.25)
    h = 0.014 * dome - 0.01 * seam - 0.0012 * pits + 0.002 * rim
    rgh = 0.12 + 0.12 * seam + 0.05 * pits
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#7A6A82", chip=0.05, reach=0.04)
    return Out(col, h, rgh, _ones(s, 0))


def _insect(a, b):
    """A small fly seen from above, head toward +a (units of its length)."""
    body = (a / 0.42) ** 2 + (b / 0.12) ** 2 < 1
    thorax = ((a - 0.12) / 0.14) ** 2 + (b / 0.11) ** 2 < 1
    head = ((a - 0.3) / 0.07) ** 2 + (b / 0.08) ** 2 < 1
    abd = ((a + 0.18) / 0.24) ** 2 + (b / 0.12) ** 2 < 1
    dark = (thorax | head | abd) & body | head
    legs = np.zeros(len(a), bool)
    for la, ang in ((0.16, 0.9), (0.1, 1.6), (0.04, 2.2)):
        for sg in (-1, 1):
            q = np.column_stack([a, b])
            e = np.array([la + 0.2 * np.cos(ang), sg * 0.22 * np.sin(ang) + sg * 0.05])
            legs |= _segd(q, (la, sg * 0.05), e) < 0.012
    wing = np.zeros(len(a), bool)
    for sg in (-1, 1):
        wing |= ((a + 0.12) / 0.3) ** 2 + ((b - sg * 0.2) / 0.11) ** 2 < 1
    return dark.astype(float), legs.astype(float), wing.astype(float)


@recipe("amber")
def amber(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#6A2E04"), (0.35, "#B4600C"), (0.7, "#EC9A26"), (1, "#FFD078")], grain=0.7,
                      cloud=0.2, inclusions=0.12)
    # flow layers from the resin's running
    fl = np.sin(N.fbm(N.warp(p, 0.3, 0.7, 3) * [0.6, 1.2, 0.8], 3) * 14)
    col *= (1 + 0.05 * fl)[:, None]
    # bubbles: little bright rings, some with a dark speck of grit
    d1, _, ids, _ = N.cells(p, 0.05, 1.0)
    keep = hash01(ids, N.seed + 8) < 0.12
    r = 0.12 + 0.2 * hash01(ids, N.seed + 9)
    ring = np.exp(-((d1 - r) / 0.045) ** 2) * keep
    inner = (d1 < r) * keep
    col = mix(col, hexc("#FFE6A8"), ring * 0.7)
    col = mix(col, col * 1.12, inner * 0.5)
    grit, _ = N.specks(p, 0.06, 0.15, 0.12)
    col = mix(col, hexc("#3A1A04"), grit * 0.7)
    # a leaf and a fly caught in it long ago, seen through the amber
    q = _flat(s)

    def caught(a, b, it):
        if it[4] == "leaf":
            al, rim, vein = _leaf(a + 0.5, b, width=0.5, stalk=0.15)
            c = mix(hexc("#5A3008"), hexc("#7A4A10"), vein)
            return {"alpha": al * 0.75, "col": c * np.ones((len(a), 1)), "h": 0.0 * a}
        body, legs, wing = _insect(a, b)
        c = np.where(body[:, None] > 0, hexc("#2A1404"), hexc("#3A1C06"))
        c = np.where((wing > 0)[:, None] & (body[:, None] == 0), hexc("#E8B060"), c)
        al = np.maximum(np.maximum(body, legs) * 0.85, wing * 0.35)
        return {"alpha": al, "col": c, "h": 0.0 * a}

    lay = _stamp(q, [(-1.1, 0.35, 0.6, 1.0, "leaf"), (1.2, -0.45, 2.4, 0.6, "fly")], caught, reach=0.75)
    col = mix(col, lay.colour(), lay.A)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFE8B8", chip=0.05, reach=0.05)
    glow = np.clip((lum(col) - 0.45) * 1.6, 0, 1) * (1 - lay.A)
    return Out(col, h, rgh, _ones(s, 0), glow * 0.6, (1.0, 0.62, 0.2), 0.5)


@recipe("slime")
def slime(s, N):
    p = s.p
    q = N.warp(p, 0.2, 0.9, 3)
    goo = N.fbm(q * 1.2, 4)
    deep = smoothstep(-0.4, 0.6, N.fbm(p * 0.7, 3))
    col = ramp(0.45 + 0.3 * goo - 0.2 * deep, [(0, "#245A0C"), (0.45, "#4E9E1C"), (0.8, "#86D040"),
                                             (1, "#C4F486")])
    # things suspended in it
    mote, _ = N.specks(p, 0.03, 0.2, 0.2)
    col = mix(col, hexc("#1A3A08"), mote * 0.5)

    def bubble(a, b, rnd):
        R = 0.18 + 0.3 * rnd(0) ** 2
        r = np.hypot(a, b) / R
        al = _edge(1 - r, 0.06)
        dome = _round(np.clip(r, 0, 1))
        hl = np.exp(-(((a / R + 0.35) ** 2 + (b / R - 0.35) ** 2) / 0.05))
        c = mix(hexc("#A8E870") * np.ones((len(a), 1)), hexc("#E8FFD0"), np.clip(smoothstep(0.75, 1.0, r) * 0.6 + hl, 0, 1))
        return {"alpha": al, "col": c, "h": 0.012 * R * dome}

    lay = _scatter(s, N, 0.28, 0.3, bubble, seed=4, reach=0.6)
    col, h = lay.over(col, 0.012 * goo, 0.0)
    if _slab(s):  # drips running down the sides
        x, y, z = p.T
        side = 1 - facing(s, 1)
        along = np.where(np.abs(s.n[:, 0]) > 0.7, z, x)
        k = np.round(along / 0.22)
        off = along - k * 0.22
        L = 0.06 + 0.32 * hash01(k.astype(np.int64) + 900, N.seed) ** 2
        down = TOP - y
        wdt = 0.035 + 0.02 * hash01(k.astype(np.int64) + 950, N.seed)
        stream = (np.abs(off) < wdt) * (down < L)
        bulb = np.hypot(off / (wdt * 1.5), (down - L) / (wdt * 1.5)) < 1
        drip = np.clip(stream + bulb, 0, 1) * side
        col = mix(col, hexc("#8ADA4A"), drip * 0.6)
        h = h + 0.008 * drip
    rgh = 0.04 + 0.04 * N.fbm(p * 8, 2)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#C8F0A0", chip=0.03, reach=0.03)
    emit = np.clip(0.25 + 0.5 * (goo + 0.3) * (1 - deep), 0, 1) * 0.6
    return Out(col, h, rgh, _ones(s, 0), emit, (0.62, 1.0, 0.3), 0.55)


@recipe("petrifiedwood")
def petrifiedwood(s, N):
    p = s.p
    col, h, rgh, late = wood(s, N, "#A8806A", "#6A4234", spacing=0.085, depth=1.1, arch=0.45, contrast=1.0,
                             fibre=0.05, tone=0.12, rough=(0.3, 0.42), end="#2A1A14")
    # turned to stone in patches of red-brown and grey
    q = N.warp(p, 0.2, 0.7, 3)
    grey = smoothstep(0.0, 0.5, N.fbm(q * 0.7, 3))
    col = mix(col, saturate(col, 0.15) * 1.05, grey * 0.65)
    red = smoothstep(0.2, 0.7, N.fbm(q * 1.1 + 4, 3))
    col = mix(col, col * np.array([1.12, 0.82, 0.72]), red * 0.5)
    # agate: banded chalcedony filling the old hollows
    f = N.fbm(N.warp(p, 0.08, 1.4, 2) * 0.9, 4)
    hollow = smoothstep(0.42, 0.5, f)
    bands = 0.5 + 0.5 * np.sin((f - 0.42) * 120)
    agate = ramp(bands * 0.6 + 0.4 * smoothstep(0.5, 0.75, f),
                 [(0, "#7A3A2A"), (0.35, "#B8806A"), (0.6, "#D8D0CA"), (0.8, "#8A8A92"), (1, "#F0ECE6")])
    col = mix(col, agate, hollow)
    rgh = rgh * (1 - hollow) + hollow * 0.12
    # glassy cracks: splits healed with clear quartz
    d1, d2, _, _ = N.cells(N.warp(p, 0.05, 1.5, 2), 0.5, 0.9)
    split = (1 - smoothstep(0.0, 0.025, d2 - d1)) * smoothstep(0.1, 0.6, N.fbm(p * 0.6 + 7, 2))
    col = mix(col, hexc("#E8E2DC"), split * 0.75)
    rgh = rgh * (1 - split) + split * 0.06
    h = h * 0.6 + 0.001 * hollow + 0.0005 * split
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#C8B4A8", chip=0.06, reach=0.06, dirt=0.15)
    return Out(col, h, rgh, _ones(s, 0))


def _field(seed):
    """A steady density field over cell centres (plain gradient noise, so
    every texel of a thing sees the same value)."""
    F = Noise(seed)

    def f(c, scale=0.5):
        return F.perlin(c * scale) + 0.5 * F.perlin(c * scale * 2.3 + 7.1)
    return f


@recipe("blossomwood")
def blossomwood(s, N):
    col, h, rgh, late = wood(s, N, "#F2C4CC", "#DC94A4", spacing=0.1, depth=1.8, arch=0.4, contrast=0.7,
                             fibre=0.05, tone=0.07, rough=(0.45, 0.6), end="#804050")
    dens = _field(N.seed + 77)

    def bloom(a, b, rnd):
        R = 0.4 + 0.18 * rnd(0)
        al, rr, k = _blossom(a / R, b / R, R=0.5, notch=0.25, turn=rnd(1) * 2 * PI)
        pt = hash01((k.astype(np.int64) + 10) * 31 + (rnd(2) * 1000).astype(np.int64), 3)
        c = ramp(rr * 0.85 + 0.12 * pt, [(0, "#B82E5E"), (0.22, "#F08AAE"), (0.55, "#FAC8D8"), (1, "#FFEEF4")])
        c = mix(c, hexc("#FFF8FA"), (rnd(3) < 0.3) * 0.5)  # some nearly white
        r = np.hypot(a, b) / R
        ang = np.arctan2(b, a)
        stamen = np.exp(-((r - 0.2) / 0.04) ** 2) * (np.cos(ang * 11) > 0.3)
        c = mix(c, hexc("#F2C84A"), np.clip(stamen, 0, 1) * 0.9)
        c = mix(c, hexc("#E87AA0"), np.exp(-((np.abs(((ang + rnd(1) * 2 * PI) * 5 / (2 * PI)) % 1 - 0.5)) / 0.02) ** 2) * (r < 0.45) * 0.3)
        sh = _edge(R * 0.55 - np.hypot(a, b), 0.1)
        return {"alpha": al, "col": c, "h": al * (0.004 + 0.005 * rr) + 0.002 * stamen, "shadow": sh * 0.7}

    lay = _scatter(s, N, 0.26, 0.75, bloom, seed=6, reach=0.6,
                   density=lambda c: smoothstep(-0.35, 0.25, dens(c, 0.55)))
    # fallen petals between the blooms
    def petal(a, b, rnd):
        al, rim, vein = _leaf(a / 0.5 + 0.5, b / 0.5, width=0.7, stalk=0.0)
        c = ramp(0.4 + 0.5 * rnd(0) + 0.2 * rim, [(0, "#F08AAE"), (1, "#FFF0F4")])
        return {"alpha": al * 0.95, "col": c, "h": al * 0.003}

    lay = _scatter(s, N, 0.22, 0.25, petal, seed=7, reach=0.35, layers=lay)
    col, h = lay.over(col, h, 0.3)
    rgh = rgh * (1 - lay.A) + lay.A * 0.6
    return _wood_out(s, N, col, h, rgh, pale="#FBE0E6", dent=0.05)


@recipe("thornwood")
def thornwood(s, N):
    col, h, rgh, late = wood(s, N, "#5A3828", "#2C1A12", spacing=0.075, depth=1.2, arch=0.5, contrast=0.9,
                             fibre=0.06, tone=0.1, pores=0.3, rough=(0.5, 0.66), end="#100804")
    q = _flat(s)
    rng = np.random.default_rng(N.seed + 12)
    paths = []
    for k in range(7):
        sx = -4.6 if k % 2 == 0 else 4.6
        hd = (0.0 if sx < 0 else PI) + rng.uniform(-0.55, 0.55)
        start = (sx, rng.uniform(-1.6, 1.6)) if k < 6 else (rng.uniform(-3, 3), -2.2)
        if k == 6:
            hd = PI / 2 + rng.uniform(-0.4, 0.4)
        pts = _smooth_path(_path(rng, start, hd, 70, 0.15, 0.07, box=(4.7, 2.4)))
        if len(pts) < 40:
            continue
        r = np.full(len(pts), rng.uniform(0.045, 0.065))
        paths.append((pts, r))
    sp = 0.19

    def bramble(u, t, side, along, k):
        R = 0.055
        j = np.round(t / sp + 0.5 * k)
        dt = t - (j - 0.5 * k) * sp
        which = np.where(j % 2 == 0, 1.0, -1.0)
        e = (u - 0.85) * R
        Lt = 0.13
        hw = 0.045 * np.clip(1 - e / Lt, 0, 1)
        thorn = (side == which) * (e > 0) * (e < Lt) * (np.abs(dt + 0.55 * e) < hw)
        stem = 1 - smoothstep(0.9, 1.05, u)
        stri = N.perlin(np.column_stack([t * 4, u * side * 6, np.full(len(u), k * 3.7)]))
        lent = smoothstep(0.55, 0.7, N.perlin(np.column_stack([t * 30, u * side * 3, np.full(len(u), k + 0.5)])))
        sc = ramp(0.5 + 0.25 * stri + 0.3 * _round(np.clip(u, 0, 1)) - 0.2,
                  [(0, "#3E140C"), (0.5, "#7A2C1C"), (1, "#A8503A")])
        sc = mix(sc, hexc("#C8987A"), lent * 0.4 * stem)
        tc = ramp(np.clip(e / Lt, 0, 1), [(0, "#5A1A10"), (0.6, "#8A3A26"), (1, "#E0C8A0")])
        c = np.where((thorn > 0)[:, None] & (stem < 0.5)[:, None], tc, sc)
        al = np.maximum(stem, thorn)
        hh = 0.016 * _round(np.clip(u, 0, 1)) * stem + thorn * 0.006 * (1 - e / Lt)
        sh = np.exp(-((u - 1.3) / 0.6) ** 2)
        return {"alpha": al, "col": c, "h": hh, "shadow": sh * 0.7, "x_rough": 0.45 * stem + 0.6 * thorn}

    lay = _tubes(q, paths, bramble, reach=3.0)
    col, h = lay.over(col, h, 0.5)
    rgh = rgh * (1 - lay.A) + lay.A * 0.45
    return _wood_out(s, N, col, h, rgh, pale="#8A6A50", dent=0.04)


@recipe("funguswood")
def funguswood(s, N):
    p = s.p
    col, h, rgh, late = wood(s, N, "#5E4C5E", "#382838", spacing=0.085, depth=1.3, arch=0.5, contrast=0.85,
                             fibre=0.06, tone=0.1, rough=(0.55, 0.72), end="#140A14")
    # mycelium: pale fuzz spreading in the damp around the clusters
    dens = _field(N.seed + 91)
    fuzz = smoothstep(0.25, 0.6, dens(p, 0.55)) * smoothstep(0.4, 0.8, N.fbm(p * 6, 3))
    col = mix(col, hexc("#C8C4D8"), fuzz * 0.35)

    def cluster(a, b, rnd):
        # mushrooms leaning out of the wood, seen from above and a little
        # aslant: a pale stalk, the gills under the cap, the cap
        K = len(a)
        col_ = np.zeros((K, 3))
        al_ = np.zeros(K)
        h_ = np.zeros(K)
        e_ = np.zeros(K)
        sh_ = np.zeros(K)
        base_ang = 2 * PI * rnd(40)
        order = []
        for j in range(5):
            show = rnd(5 * j + 4) < (0.95 if j < 2 else 0.55)
            R = 0.07 + 0.11 * rnd(5 * j) ** 1.4
            ang = base_ang + (j - 2) * 0.9 + 0.5 * (rnd(5 * j + 1) - 0.5)
            Ls = R * (0.9 + 0.9 * rnd(5 * j + 2))
            bx = 0.08 * (rnd(5 * j + 3) - 0.5)
            order.append((R, j, show, ang, Ls, bx))
        for R, j, show, ang, Ls, bx in order:
            ca, sa = np.cos(ang), np.sin(ang)
            # along / across the mushroom's lean
            al_d = (a - bx) * ca + b * sa
            ac_d = -(a - bx) * sa + b * ca
            # stalk
            st_w = 0.28 * R
            st = show * (al_d > -0.02) * (al_d < Ls) * (np.abs(ac_d) < st_w * (1 + 0.3 * (al_d / np.maximum(Ls, 1e-3))))
            st = st.astype(float) * _edge(st_w * 1.3 - np.abs(ac_d), 0.01)
            sc = ramp(0.5 + 0.5 * (1 - np.abs(ac_d) / st_w), [(0, "#7A90B8"), (1, "#D8E8FF")])
            # gills: an ellipse under the cap's near edge
            gx = al_d - (Ls - 0.15 * R)
            gr = np.hypot(gx / (0.62 * R), ac_d / R)
            gil = show * _edge(1 - gr, 0.05)
            th = np.arctan2(ac_d, gx)
            gl = 0.5 + 0.5 * np.cos(th * 26)
            gc = ramp(0.4 + 0.5 * gl * (1 - gr), [(0, "#2A5AA0"), (1, "#A8E8FF")])
            # cap top
            cx_ = al_d - (Ls + 0.18 * R)
            cr = np.hypot(cx_ / (0.72 * R), ac_d / R)
            cap = show * _edge(1 - cr, 0.04)
            dome = _round(np.clip(cr, 0, 1))
            sp = smoothstep(0.6, 0.72, N.perlin(np.column_stack([cx_ / R * 3, ac_d / R * 3, np.full(K, j * 5.1) + rnd(41) * 30])))
            cc = ramp(0.2 + 0.5 * dome + 0.2 * rnd(5 * j + 1), [(0, "#123A86"), (0.4, "#2A6CC8"), (0.75, "#4A9AE8"),
                                                                 (1, "#8ACCFF")])
            cc = mix(cc, hexc("#0C2868"), smoothstep(0.75, 1.0, cr) * 0.45)
            cc = mix(cc, hexc("#D8F4FF"), sp * (cr < 0.85) * 0.75)
            for m, c, hh, ee in ((st, sc, 0.004 + 0.004 * np.clip(al_d / np.maximum(Ls, 1e-3), 0, 1), 0.25),
                                 (gil, gc, 0.01 * R / 0.18 + 0.004, 0.55 + 0.4 * gl),
                                 (cap, cc, (0.012 + 0.018 * dome) * R / 0.18 + 0.006, 0.45 + 0.3 * dome + 0.4 * sp)):
                col_ = col_ * (1 - m)[:, None] + c * m[:, None]
                h_ = h_ * (1 - m) + hh * m
                e_ = e_ * (1 - m) + ee * m
                al_ = np.maximum(al_, m)
            sh_ = np.maximum(sh_, show * _edge(1.35 - cr, 0.3) * 0.7)
        return {"alpha": al_, "col": col_, "h": h_, "emit": np.clip(e_, 0, 1) * al_, "shadow": sh_}

    lay = _scatter(s, N, 1.5, 0.55, cluster, seed=8, reach=0.7, density=lambda c: smoothstep(-0.6, 0.2, dens(c, 0.55)))
    # spores fallen round them, a few still glowing
    spore, _ = N.specks(p, 0.03, 0.2, 0.25)
    spore = spore * smoothstep(0.0, 0.5, dens(p, 0.55))
    col = mix(col, hexc("#8AD8FF"), spore * 0.6)
    col, h = lay.over(col, h, 0.4)
    rgh = rgh * (1 - lay.A) + lay.A * 0.35
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#9A88A0", dent=0.04)
    emit = np.clip(lay.E + spore * 0.6, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.42, 0.78, 1.0), 1.1)


@recipe("mushroomwood")
def mushroomwood(s, N):
    p = s.p
    # the stalk's flesh: pale, fibrous, running along X
    fib = N.fbm(p * [1.0, 40, 40], 3)
    flesh = ramp(0.55 + 0.25 * N.fbm(p * [0.4, 1.5, 1.5], 3) + 0.15 * fib,
                 [(0, "#C8B48E"), (0.5, "#E6D6B6"), (1, "#F6ECD8")])
    fh = 0.002 * fib
    # the cap's skin over most of the top, torn back in places
    up = on_top_or(s)
    cover = N.fbm(N.warp(p, 0.1, 1.0, 2) * 0.6, 4) + 0.55 * up - 0.15
    skin = smoothstep(-0.02, 0.02, cover)
    torn = np.exp(-(cover / 0.025) ** 2)
    streak = N.fbm(p * [3, 12, 12], 3)
    cap = ramp(0.5 + 0.3 * N.fbm(p * 0.7, 3) + 0.1 * streak, [(0, "#7A1A12"), (0.45, "#B0301E"), (0.75, "#D2482E"),
                                                               (1, "#E8744A")])
    col = mix(flesh, cap, skin)
    col = mix(col, hexc("#F2E2C8"), torn * 0.6)
    h = fh * (1 - skin) + skin * (0.008 + 0.002 * streak)

    def wart(a, b, rnd):
        R = 0.22 + 0.25 * rnd(0)
        r = np.hypot(a, b) / R
        jag = 0.12 * N.perlin(np.column_stack([a * 18, b * 18, rnd(1) * 40]))
        al = _edge(1 + jag - r, 0.08)
        c = ramp(0.6 + 0.3 * rnd(2) + 0.2 * N.perlin(np.column_stack([a * 40, b * 40, rnd(3) * 40])),
                 [(0, "#C8BAA2"), (0.6, "#EEE6D6"), (1, "#FCF8EE")])
        return {"alpha": al, "col": c, "h": al * 0.008 * _round(np.clip(r, 0, 1)) ** 0.5}

    lay = _scatter(s, N, 0.3, 0.55, wart, seed=9, reach=0.75)
    lay.A *= skin
    lay.H *= skin
    col, h = lay.over(col, h, 0.0)
    rgh = 0.3 * skin + 0.75 * (1 - skin) + 0.4 * lay.A
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#F2E6D0", dent=0.05)
    return Out(col, h, rgh, _ones(s, 0))


def _roots(rng, n, rmax, rmin=0.035, box=(4.6, 2.3), turn=0.22):
    """Roots wandering across the top, each tapering as it goes, some
    with thin rootlets off them."""
    paths = []
    for k in range(n):
        side = rng.integers(4)
        if side < 2:
            start = ((-4.6 if side == 0 else 4.6), rng.uniform(-1.8, 1.8))
            hd = (0.0 if side == 0 else PI) + rng.uniform(-0.6, 0.6)
        else:
            start = (rng.uniform(-4, 4), (-2.2 if side == 2 else 2.2))
            hd = (PI / 2 if side == 2 else -PI / 2) + rng.uniform(-0.7, 0.7)
        pts = _smooth_path(_path(rng, start, hd, 70, 0.14, turn, box=box), 3)
        if len(pts) < 8:
            continue
        r0 = rng.uniform(rmin * 1.6, rmax)
        t = np.linspace(0, 1, len(pts))
        radii = r0 * (1 - 0.65 * t) + rmin * 0.3
        radii = radii * (1 + 0.15 * np.sin(t * rng.uniform(8, 20) + rng.uniform(0, 6)))
        paths.append((pts, radii))
        for _ in range(rng.integers(1, 3)):  # rootlets
            j = rng.integers(len(pts) // 4, len(pts) * 3 // 4)
            tg = pts[min(j + 1, len(pts) - 1)] - pts[j - 1]
            a0 = np.arctan2(tg[1], tg[0]) + rng.choice([-1, 1]) * rng.uniform(0.5, 1.1)
            sub = _smooth_path(_path(rng, pts[j], a0, 14, 0.09, 0.35, box=box), 3)
            if len(sub) > 4:
                tt = np.linspace(0, 1, len(sub))
                paths.append((sub, radii[j] * 0.45 * (1 - 0.8 * tt) + 0.006))
    return paths


@recipe("rootwood")
def rootwood(s, N):
    p = s.p
    # dark soil, crumbly, a few small stones
    d1, d2, ids, _ = N.cells(p, 0.05, 0.9)
    crumb = np.clip(1 - d1, 0, 1)
    soil = ramp(0.35 + 0.35 * hash01(ids, N.seed) + 0.2 * crumb, [(0, "#140E0A"), (0.5, "#2A1E16"), (1, "#46342A")])
    peb, pid = N.specks(p, 0.09, 0.12, 0.45)
    soil = mix(soil, ramp(hash01(pid, N.seed + 1), [(0, "#5A5650"), (1, "#8A847A")]), peb * 0.8)
    h = 0.006 * crumb + 0.006 * peb
    q = _flat(s)
    rng = np.random.default_rng(N.seed + 21)
    paths = _roots(rng, 14, 0.15)

    def root(u, t, side, along, k):
        al = 1 - smoothstep(0.88, 1.02, u)
        wr = N.perlin(np.column_stack([t * 5, u * side * 5, np.full(len(u), k * 2.3)]))
        crease = np.exp(-((((t + 0.04 * wr) / 0.13) % 1.0 - 0.5) / 0.04) ** 2) * (hash01(k * 31 + np.round(t / 0.13).astype(np.int64), 5) < 0.5)
        tone = 0.45 + 0.2 * wr + 0.25 * _round(np.clip(u, 0, 1)) + 0.15 * (hash01(np.array([k]), 6)[0] - 0.5)
        c = ramp(tone, [(0, "#3A2412"), (0.45, "#6A4626"), (0.75, "#8E6A42"), (1, "#B08E64")])
        c = mix(c, c * 0.6, crease * 0.6 + smoothstep(0.6, 1.0, u) * 0.4)
        hh = 0.03 * _round(np.clip(u, 0, 1)) * al - 0.002 * crease
        sh = np.exp(-((u - 1.2) / 0.5) ** 2)
        return {"alpha": al, "col": c, "h": hh + 0.008 * k / 14, "shadow": sh * 0.85}

    lay = _tubes(q, paths, root)
    col, h = lay.over(soil, h, 0.5)
    rgh = 0.9 - 0.25 * lay.A
    # here and there a speck of glowing fungus on the soil
    spark, _ = N.specks(p, 0.06, 0.05, 0.2)
    spark = spark * (1 - lay.A)
    col = mix(col, hexc("#B8FF7A"), spark * 0.7)
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#9A7A58", dent=0.0)
    return Out(col, h, rgh, _ones(s, 0), spark, (0.66, 1.0, 0.42), 0.6)


@recipe("twistedvine")
def twistedvine(s, N):
    col, h, rgh, late = wood(s, N, "#865C3A", "#54341E", spacing=0.09, depth=1.4, arch=0.5, contrast=0.85,
                             fibre=0.07, tone=0.1, rough=(0.52, 0.7), end="#2A180A")
    q = _flat(s)
    rng = np.random.default_rng(N.seed + 4)
    paths = []
    for k in range(2):
        xs_ = np.linspace(-4.8, 4.8, 120)
        ph = rng.uniform(0, 2 * PI)
        zs = (0.75 * np.sin(xs_ * rng.uniform(0.7, 0.95) + ph) + (0.55 if k else -0.55)) * 1.0
        zs = zs + 0.15 * np.sin(xs_ * 2.3 + ph * 2)
        paths.append((np.column_stack([xs_, zs]), np.full(len(xs_), rng.uniform(0.11, 0.14))))
    # a few curling tendrils
    for _ in range(5):
        c = np.array([rng.uniform(-3.5, 3.5), rng.uniform(-1.3, 1.3)])
        a = np.linspace(0, rng.uniform(2.5, 4) * PI, 60)
        r = 0.22 * np.exp(-a * 0.12)
        sg = rng.choice([-1, 1])
        pts = c + np.column_stack([np.cos(sg * a), np.sin(sg * a)]) * r[:, None]
        paths.insert(0, (pts, np.full(len(a), 0.018)))

    def vine(u, t, side, along, k):
        al = 1 - smoothstep(0.9, 1.03, u)
        uu = np.clip(u, 0, 1)
        # two strands twisted round each other
        ph = t / 0.32 + side * np.arccos(np.clip(uu, -1, 1)) / PI
        groove = np.exp(-(((ph % 1.0) - 0.5) / 0.08) ** 2)
        stri = N.perlin(np.column_stack([t * 3, uu * side * 4, np.full(len(u), k * 1.7)]))
        c = ramp(0.45 + 0.35 * _round(uu) + 0.15 * stri, [(0, "#24420E"), (0.45, "#3E6E1C"), (0.75, "#6E9E34"),
                                                         (1, "#A6C85A")])
        c = mix(c, c * 0.5, groove * 0.6)
        hh = 0.035 * _round(uu) * al * (1 - 0.25 * groove)
        sh = np.exp(-((u - 1.2) / 0.5) ** 2)
        return {"alpha": al, "col": c, "h": hh, "shadow": sh * 0.8}

    lay = _tubes(q, paths, vine)
    # small purple flowers by the vines
    flowers = []
    for pts, rad in paths[-2:]:
        for t in rng.uniform(0.05, 0.95, 7):
            j = int(t * (len(pts) - 1))
            off = rng.normal(0, 0.12, 2)
            flowers.append((pts[j, 0] + off[0], pts[j, 1] + off[1], rng.uniform(0, 6.3), rng.uniform(0.13, 0.19)))

    def flower(a, b, it):
        al, rr, k = _blossom(a, b, R=0.5, notch=0.1, turn=it[2])
        c = ramp(rr, [(0, "#F2D24A"), (0.2, "#E8B83A"), (0.3, "#6A2AA0"), (0.6, "#9A5AD8"), (1, "#C8A0F4")])
        return {"alpha": al, "col": c, "h": al * 0.01 * (1 - rr * 0.3), "shadow": _edge(0.55 - np.hypot(a, b), 0.1) * 0.6}

    lay = _stamp(q, flowers, flower, layers=lay, reach=0.7)
    col, h = lay.over(col, h, 0.45)
    rgh = rgh * (1 - lay.A) + lay.A * 0.5
    return _wood_out(s, N, col, h, rgh, pale="#B89068", dent=0.04)


# =================================================================== scales and plates


@recipe("coralscale")
def coralscale(s, N):
    from more import scaled_skin
    col, h, dome, k, tone, rr = scaled_skin(
        s, N, 0.34, 0.24, 0.23, [(0, "#A8303E"), (0.5, "#E0646E"), (1, "#FF9EA2")], "#7A1E2A", keel=False)
    # porous like coral: the cups of tiny polyps all over each scale
    d1, _, ids, _ = N.cells(s.p, 0.02, 1.0)
    pore = (1 - smoothstep(0.18, 0.4, d1)) * (hash01(ids, N.seed + 2) < 0.7)
    col = mix(col, hexc("#8A2230"), pore * 0.45)
    rim = smoothstep(0.7, 0.92, rr)
    col = mix(col, hexc("#FFC4C2"), rim * (1 - smoothstep(0.95, 1.0, rr)) * 0.45)
    h = h - 0.003 * pore + 0.002 * rim
    rgh = 0.72 + 0.1 * pore
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#FFD2D2", chip=0.05, reach=0.05, dirt=0.15)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("shellplate")
def shellplate(s, N):
    q = planar(s)
    q = q + 0.1 * np.column_stack([N.fbm(s.p * 0.5, 2), N.fbm(s.p * 0.5 + 5.0, 2)])
    loc, sid = scales(q, 0.86, 0.56, 0.6)
    rr = np.sqrt(0.8 * loc[:, 0] ** 2 + loc[:, 1] ** 2)
    t = hash01(sid, N.seed)
    # growth lines parallel to each plate's free edge
    gl = 0.5 + 0.5 * np.cos(rr * 34 + 2 * N.fbm(s.p * 2, 2))
    col = ramp(0.45 + 0.3 * t + 0.2 * (1 - rr), [(0, "#A894C0"), (0.5, "#D2C2E4"), (1, "#F2EAFA")])
    col = col * (0.95 + 0.06 * gl)[:, None]
    # nacre: soft colour drifting over each plate
    sheen = hue(0.75 + 0.35 * N.fbm(s.p * 0.8, 3) + 0.4 * rr + 0.3 * t)
    col = mix(col, saturate(sheen, 0.5) * 0.4 + col * 0.65, 0.4 * smoothstep(-0.3, 0.6, N.fbm(s.p * 1.1, 3)))
    rim = smoothstep(0.85, 0.98, rr)
    col = mix(col, hexc("#8A74A8"), rim * 0.5)
    h = 0.016 * (0.4 + 0.6 * (1 - loc[:, 0] * 0.5 - 0.5)) * (1 - smoothstep(0.9, 1.0, rr)) + 0.0008 * gl
    rgh = 0.14 + 0.08 * rim
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#F6F0FF", chip=0.05, reach=0.05)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("pearl")
def pearl(s, N):
    p = s.p
    # nacre: smooth, flowing, its lustre in soft bands of pink, lavender and
    # blue where the layers catch the light
    q = N.warp(p, 0.35, 0.5, 4)
    f = N.fbm(q * 0.8, 4)
    col = ramp(0.55 + 0.35 * f, [(0, "#DCCEE0"), (0.5, "#EEE4F0"), (1, "#FFF8FF")])
    band = N.fbm(N.warp(p, 0.2, 0.9, 3) * [0.5, 1.2, 1.2], 4)
    iri = hue(0.75 + 0.9 * band)
    k = smoothstep(-0.2, 0.55, N.fbm(q * 0.7 + 1.0, 3))
    col = mix(col, saturate(iri, 0.35) * 0.4 + col * 0.66, 0.25 + 0.5 * k)
    # fine growth lines, and the surface rolling in low swells
    lev = band * 9
    terr = np.abs(lev - np.round(lev))
    col = col * (0.97 + 0.04 * smoothstep(0.0, 0.2, terr))[:, None]
    swell = N.fbm(N.warp(p, 0.15, 0.6, 2) * 0.9, 3)
    h = 0.012 * swell + 0.0008 * smoothstep(0.0, 0.15, terr)

    def blister(a, b, rnd):
        R = 0.3 + 0.25 * rnd(0)
        r = np.hypot(a, b) / R
        dome = np.clip(1 - r * r, 0, 1)
        al = smoothstep(0.0, 0.1, dome)
        tint = hue(0.8 + 0.6 * rnd(1) + 0.4 * r)
        c = mix(hexc("#FFFAFF") * np.ones((len(a), 1)), saturate(tint, 0.3) * 0.35 + 0.68, smoothstep(0.3, 1.0, r) * 0.6)
        return {"alpha": al, "col": c, "h": 0.03 * R * dome}

    lay = _scatter(s, N, 1.1, 0.15, blister, seed=11, reach=0.6)
    col, h = lay.over(col, h, 0.0)
    rgh = 0.1 + 0.04 * N.fbm(p * 12, 2) - 0.03 * lay.A
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF", chip=0.04, reach=0.04)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("amberwood")
def amberwood(s, N):
    w = _warped(s, N, 0.22, 0.45, 3)
    col, h, rgh, late = wood(w, N, "#DC9440", "#A4581E", spacing=0.08, depth=1.0, arch=0.6, contrast=0.9,
                             fibre=0.06, tone=0.1, knots=2, rough=(0.4, 0.58), end="#4A2008")
    # resin pockets: lenses of amber sap caught in the swirling grain
    zone = smoothstep(-0.1, 0.5, N.fbm(s.p * 0.6, 3))
    d1, _, ids, cen = N.cells(w.p, 0.16, 1.0, (2.2, 1.0, 1.0))
    keep = hash01(ids, N.seed + 13) < 0.05 + 0.22 * zone
    pocket = (1 - smoothstep(0.25, 0.55, d1)) * keep
    core = (1 - smoothstep(0.0, 0.3, d1)) * keep
    sap = ramp(core, [(0, "#B85A0E"), (0.5, "#F09A24"), (1, "#FFD47A")])
    col = mix(col, sap, pocket * 0.9)
    col = mix(col, col * 0.7, np.exp(-((d1 - 0.58) / 0.06) ** 2) * keep * 0.5)
    h = h - 0.002 * pocket
    rgh = rgh * (1 - pocket) + pocket * 0.08
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#F0C080", dent=0.04)
    rgh = np.minimum(rgh, rgh * (1 - pocket) + 0.1 * pocket)
    return Out(col, h, rgh, _ones(s, 0), np.clip(pocket * (0.45 + 0.55 * core), 0, 1), (1.0, 0.62, 0.18), 1.0)


@recipe("ancientwood")
def ancientwood(s, N):
    p = s.p
    w = _warped(s, N, 0.16, 0.55, 3)
    col, h, rgh, late = wood(w, N, "#8E6E50", "#4A3220", spacing=0.12, depth=0.9, arch=0.5, contrast=1.0,
                             fibre=0.08, tone=0.12, knots=2, rough=(0.62, 0.8), end="#1A1008")
    # weathered for centuries: soft wood worn away, the late wood standing
    # proud, gone silver-grey on top
    h = h + 0.016 * late - 0.008
    grey = smoothstep(-0.2, 0.6, N.fbm(p * 0.6, 3)) * on_top_or(s)
    col = mix(col, saturate(col, 0.3) * 1.05 + 0.04, grey * 0.35)
    cr = N.ridged(N.warp(p, 0.06, 1.0, 2) * [0.4, 4.0, 4.0], 3)
    check = smoothstep(0.93, 0.98, cr) * smoothstep(0.0, 0.5, N.fbm(p * 0.5 + 3, 2))
    col = mix(col, hexc("#140C06"), check * 0.85)
    h = h - 0.012 * check
    # moss in the worn grain and the checks
    patch = smoothstep(0.1, 0.6, N.fbm(p * 0.9 + 5, 4))
    moss = smoothstep(0.35, 0.8, patch * (1 - late) + 0.6 * check) * (0.5 + 0.5 * on_top_or(s))
    tuft = N.fbm(p * 90, 2)
    mcol = ramp(0.5 + 0.4 * tuft, [(0, "#2A3E12"), (0.5, "#4A6A1E"), (1, "#7A9A36")])
    col = mix(col, mcol, moss * 0.9)
    h = h + moss * (0.006 + 0.002 * tuft)

    def leaf(a, b, rnd):
        L = 0.7 + 0.3 * rnd(0)
        al, rim, vein = _leaf(a / L + 0.5, b / L, width=0.48, stalk=0.12)
        c = ramp(0.3 + 0.5 * rnd(1) + 0.15 * (1 - rim), [(0, "#2E5A16"), (0.5, "#4E8A24"), (1, "#86B840")])
        c = mix(c, hexc("#B8D888"), vein * 0.35)
        return {"alpha": al, "col": c, "h": al * (0.004 + 0.004 * rim), "shadow": _edge(0.3 - np.abs(b / L), 0.1) * (np.abs(a / L) < 0.55) * 0.7}

    lay = _scatter(s, N, 0.7, 0.14, leaf, seed=13, reach=0.6)
    col, h = lay.over(col, h, 0.35)
    rgh = np.maximum(rgh, moss * 0.95) * (1 - lay.A) + lay.A * 0.45
    return _wood_out(s, N, col, h, rgh, pale="#A89478", dent=0.06)


@recipe("wyvernscale")
def wyvernscale(s, N):
    from more import scaled_skin
    col, h, dome, k, tone, rr = scaled_skin(
        s, N, 0.42, 0.3, 0.3, [(0, "#283866"), (0.5, "#5070AA"), (1, "#86A2D6")], "#1A2444")
    # pale horn along each scale's rim, a pale keel ridge down its middle
    rim = smoothstep(0.7, 0.9, rr) * (1 - smoothstep(0.96, 1.0, rr))
    col = mix(col, hexc("#D2DCEE"), rim * 0.65)
    col = mix(col, hexc("#A8BCE2"), k * 0.4)
    col *= (1 + 0.05 * N.fbm(s.p * 40, 2))[:, None]
    h = h + 0.002 * rim
    rgh = 0.38 - 0.1 * dome + 0.1 * rim
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#DCE6F6", chip=0.06, reach=0.05)
    return Out(col, h, rgh, _ones(s, 0.05))


@recipe("serpentscale")
def serpentscale(s, N):
    q = planar(s)
    q = q + 0.06 * np.column_stack([N.fbm(s.p * 0.6, 2), N.fbm(s.p * 0.6 + 5.0, 2)])
    # small diamond scales in a lattice, each overlapping the next toward +X
    sz = 0.2
    u = (q[:, 0] + q[:, 1]) / sz
    v = (q[:, 0] - q[:, 1]) / sz
    iu, iv = np.floor(u), np.floor(v)
    fu, fv = u - iu - 0.5, v - iv - 0.5
    cx = (iu + iv + 1.0) * sz / 2  # each scale's middle, back on the plane
    cz = (iu - iv) * sz / 2
    sid = ((iu.astype(np.int64) * 7919) ^ (iv.astype(np.int64) * 104729)) & 0x7FFFFFFF
    t = hash01(sid, N.seed)
    dia = np.abs(fu) + np.abs(fv)  # 0 middle .. 1 corners
    lean = (fu + fv) / 2  # toward +X
    # the snake's pattern, read once per scale: a chain of dark blotches
    # down its back, pale-edged, wandering and each its own size
    F = Noise(N.seed + 5)
    c2 = np.column_stack([cx, np.zeros_like(cx), cz])
    wx = cx + 0.35 * F.perlin(c2 * 0.6)
    wz = cz + 0.3 * F.perlin(c2 * 0.6 + 4.0)
    P = 1.25
    k = np.floor(wx / P)
    pu = (wx / P - k - 0.5) * P
    W = 0.62 + 0.18 * hash01(k.astype(np.int64) & 0x7FFFFFFF, N.seed + 6)
    lane = (wz + 0.82 * (k % 2)) % 1.64 - 0.82
    big = np.abs(pu) / (0.55 * W / 0.62) + np.abs(lane) / W
    big = big + 0.15 * F.perlin(c2 * 3.0)
    base = ramp(0.4 + 0.3 * t + 0.2 * F.perlin(c2 * 0.4), [(0, "#1A5E48"), (0.5, "#2A8A6A"), (1, "#4AA88A")])
    dark = ramp(0.4 + 0.4 * t, [(0, "#0A3226"), (1, "#14503C")])
    pale = ramp(0.4 + 0.4 * t, [(0, "#7AB894"), (1, "#A8D8B4")])
    m_dark = smoothstep(0.82, 0.78, big)
    m_pale = smoothstep(0.76, 0.8, big) * smoothstep(1.0, 0.94, big)
    col = mix(mix(base, pale, m_pale * 0.85), dark, m_dark)
    # each scale: lit across its rise, a fine keel, dark where it tucks under
    col = col * (0.86 + 0.22 * (0.5 - lean))[:, None]
    keel = np.exp(-((fu - fv) / 0.08) ** 2) * smoothstep(0.9, 0.2, dia)
    col = mix(col, np.minimum(col * 1.3, 1), keel * 0.3)
    edge = smoothstep(0.8, 0.98, dia)
    col = mix(col, col * 0.4, edge * 0.75)
    h = 0.008 * (0.6 - lean) * (1 - smoothstep(0.85, 1.0, dia)) + 0.003 * (1 - dia) + 0.0015 * keel
    rgh = 0.25 + 0.12 * edge
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#B4E8D0", chip=0.05, reach=0.04)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("basiliskhide")
def basiliskhide(s, N):
    p = s.p
    d1, d2, ids, _ = N.cells(N.warp(p, 0.01, 6.0, 2), 0.035, 0.9)
    peb = np.clip(1 - d1 ** 2, 0, 1)
    fold = 1 - smoothstep(0.0, 0.1, d2 - d1)
    tone = N.fbm(p * 0.9, 4)
    col = ramp(0.45 + 0.25 * tone + 0.15 * hash01(ids, N.seed), [(0, "#24241C"), (0.5, "#3E3E2E"), (1, "#5A5840")])
    # deep creases across the hide
    cr = N.ridged(N.warp(p, 0.1, 0.8, 2) * [0.8, 2.5, 2.5], 3)
    crease = smoothstep(0.86, 0.96, cr)
    col = mix(col, col * 0.55, fold * 0.6)
    col = mix(col, hexc("#16160E"), crease * 0.6)
    h = 0.004 * peb - 0.003 * fold - 0.008 * crease

    def knob(a, b, rnd):
        # a bony spike: horn at its root going amber to its tip, leaning back
        R = 0.3 + 0.2 * rnd(0)
        A = a + 0.25 * R
        r = np.hypot(A * 1.15, b) / R
        al = _edge(1 - r, 0.1)
        cone = np.clip(1 - r, 0, 1)
        tip = np.exp(-((a - 0.1 * R) ** 2 + b ** 2) / (0.22 * R) ** 2)
        c = ramp(cone ** 1.4 + 0.08 * rnd(1), [(0, "#3E3A2A"), (0.35, "#6E6448"), (0.7, "#A89068"), (1, "#C8AA70")])
        c = mix(c, hexc("#E89A3A"), smoothstep(0.2, 0.8, tip) * 0.8)
        return {"alpha": al, "col": c, "h": al * 0.05 * R * cone ** 1.2,
                "shadow": _edge(1.35 - np.hypot(a - 0.25 * R, b) / R, 0.2) * 0.7}

    lay = _scatter(s, N, 0.36, 0.3, knob, seed=14, reach=0.6, spin=0.25)
    lay = _scatter(s, N, 0.14, 0.3, lambda a, b, rnd: {
        "alpha": _edge(0.3 - np.hypot(a, b), 0.06),
        "col": ramp(np.clip(1 - np.hypot(a, b) / 0.3, 0, 1), [(0, "#34342A"), (1, "#5E5A44")]),
        "h": 0.006 * np.clip(1 - np.hypot(a, b) / 0.3, 0, 1)}, seed=15, reach=0.4, layers=lay)
    col, h = lay.over(col, h, 0.45)
    rgh = 0.72 - 0.3 * lay.A
    col, h, rgh = _soft_weather(s, N, col, h, rgh, dark=0.2, polish=0.15)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("chimeraplate")
def chimeraplate(s, N):
    """Banded armour: rows of bone plates across the slab, each row lying
    over the back of the next, tawny fur bristling out from under them."""
    p = s.p
    q = planar(s)
    q = q + 0.05 * np.column_stack([N.fbm(p * 0.7, 2), N.fbm(p * 0.7 + 3.0, 2)])
    bw = 0.62
    X_ = q[:, 0] + 0.1 * N.fbm(p * [0.2, 0.6, 0.6] + 1.0, 2)
    band = np.floor(X_ / bw)
    u = X_ / bw - band  # 0 where the row comes out from under the last, 1 at its rolled edge
    bid = band.astype(np.int64)
    pw = 0.5 + 0.25 * hash01(bid & 0x7FFFFFFF, N.seed + 1)
    Z_ = q[:, 1] + hash01(bid & 0x7FFFFFFF, N.seed + 2) * 1.3
    plate = np.floor(Z_ / pw)
    v = Z_ / pw - plate
    pid = ((bid * 7919) ^ plate.astype(np.int64)) & 0x7FFFFFFF
    t = hash01(pid, N.seed)
    dv = np.minimum(v, 1 - v) * pw
    # each plate's front edge is rounded, so its corners stop short of the next
    # row and the fur underneath shows in the notches between them
    vv = 2 * v - 1
    e = 1 - (0.22 + 0.1 * t) * vv ** 2
    ue = u / e
    notch = smoothstep(0.985, 1.0, ue)
    ue = np.minimum(ue, 1.0)
    lip = smoothstep(0.8, 0.96, ue) * (1 - notch)
    under = 1 - smoothstep(0.0, 0.16 + 0.06 * N.fbm(p * 3, 2), u)
    groove = 1 - smoothstep(0.008, 0.022, dv)
    # fur in the gap under each row, in the notches and a little between plates
    furgap = under * smoothstep(-0.2, 0.3, N.fbm(p * 2.5 + 5.0, 2) + 0.3)
    fur_m = np.clip(np.maximum.reduce([furgap * (1 - smoothstep(0.02, 0.1, u)), groove * 0.6, notch]), 0, 1)
    tone = N.fbm(p * 1.4, 3)
    # faint growth lines parallel to the front edge
    lines = 0.5 + 0.5 * np.cos(ue * 2 * PI * (6 + 3 * t) + 0.8 * N.fbm(p * 2.0, 2))
    col = ramp(0.4 + 0.2 * t + 0.2 * tone + 0.15 * ue, [(0, "#A08A64"), (0.5, "#C8B690"), (1, "#E8DCC0")])
    col = col * (0.98 + 0.03 * lines * (1 - lip))[:, None]
    col = mix(col, np.minimum(col * 1.1, 1), lip * 0.5)
    col = mix(col, col * 0.55, under * 0.55)
    pores, _ = N.specks(p, 0.02, 0.15, 0.2)
    col = mix(col, hexc("#8A7656"), pores * 0.45)
    crk = smoothstep(0.94, 0.985, N.ridged(N.warp(p, 0.05, 2.0, 2) * 2.5, 3)) * (1 - under)
    col = mix(col, hexc("#6A5A40"), crk * 0.6)
    along = np.column_stack([q[:, 0] * 70, p[:, 1] * 20, q[:, 1] * 16])
    strands = N.fbm(along, 3)
    fcol = ramp(0.4 + 0.35 * strands + 0.2 * N.fbm(p * 30, 2),
                [(0, "#4A2E14"), (0.4, "#8A5A26"), (0.75, "#BE8A44"), (1, "#E0B070")])
    fcol = fcol * (1 - 0.35 * notch * (1 - smoothstep(0.0, 0.5, np.abs(vv))))[:, None]
    col = mix(col, fcol, fur_m)
    dome = 1 - 0.6 * vv ** 2  # each plate is a little higher along its middle
    h = (0.026 * ue ** 0.8 * (0.7 + 0.3 * dome) + 0.004 * lip - 0.008 * groove) * (1 - fur_m) \
        + fur_m * (0.004 + 0.004 * strands) + 0.0005 * lines - 0.002 * crk - 0.002 * pores
    rgh = (0.48 - 0.1 * lip) * (1 - fur_m) + 0.92 * fur_m
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#F2EAD6", chip=0.04, reach=0.05, dirt=0.2)
    return Out(col, h, rgh, _ones(s, 0))


def _spiral(a, b, R=0.45, pitch=0.075, w=0.018, turn=0.0):
    """A carved spiral (Archimedes') round (0, 0): groove 0..1."""
    r = np.hypot(a, b)
    th = np.arctan2(b, a) + turn
    k = r / pitch - th / (2 * PI)
    d = np.abs(k - np.round(k)) * pitch
    g = (1 - smoothstep(w * 0.5, w, d)) * (r < R) * (r > pitch * 0.5)
    ring = (1 - smoothstep(w * 0.5, w, np.abs(r - R - pitch * 0.6)))
    return np.clip(np.maximum(g, ring), 0, 1)


@recipe("spiritwood")
def spiritwood(s, N):
    col, h, rgh, late = wood(s, N, "#4E5C7C", "#283252", spacing=0.08, depth=1.3, arch=0.5, contrast=0.9,
                             fibre=0.06, tone=0.1, rough=(0.45, 0.62), end="#0A0E1E")
    col = mix(col, hexc("#6A7CA8"), late * 0.15)

    def rune(a, b, rnd):
        g = _spiral(a, b, R=0.36 + 0.08 * rnd(0), pitch=0.105 + 0.02 * rnd(1), w=0.024, turn=rnd(2) * 2 * PI)
        lit = 0.4 + 0.6 * rnd(3)
        c = mix(hexc("#0E1630") * np.ones((len(a), 1)), hexc("#8ADCFF"), smoothstep(0.4, 1.0, g) * lit)
        return {"alpha": g, "col": c, "h": -0.008 * g, "emit": g * lit}

    lay = _scatter(s, N, 1.25, 0.7, rune, seed=16, reach=0.55, spin=1.0, jitter=0.5)
    col, h = lay.over(col, h, 0.0)
    rgh = rgh * (1 - lay.A) + lay.A * 0.5
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#8A98BC", dent=0.04)
    return Out(col, h, rgh, _ones(s, 0), np.clip(lay.E, 0, 1), (0.42, 0.8, 1.0), 1.3)


def _crystals(a, b, rnd, n, spread, Lmin, Lmax, Wmin, Wmax):
    """A cluster of crystal prisms lying out from (0, 0), seen from above:
    (alpha, facet shade -1..1, ridge, height, along 0..1)."""
    K = len(a)
    best = np.full(K, -1.0)
    fac = np.zeros(K)
    ridge = np.zeros(K)
    al = np.zeros(K)
    alo = np.zeros(K)
    for j in range(n):
        ang = 2 * PI * rnd(4 * j)
        L = Lmin + (Lmax - Lmin) * rnd(4 * j + 1)
        W = Wmin + (Wmax - Wmin) * rnd(4 * j + 2)
        o = spread * (rnd(4 * j + 3) - 0.5)
        d = np.array([np.cos(ang), np.sin(ang)])
        t = (a - o * d[1]) * d[0] + (b + o * d[0]) * d[1]
        w = -(a - o * d[1]) * d[1] + (b + o * d[0]) * d[0]
        tip = 0.35 * L
        hw = W * np.clip((L - t) / tip, 0, 1)
        ins = (t > -W * 0.3) & (np.abs(w) < hw)
        height = W * (1 - np.abs(w) / np.maximum(hw, 1e-4)) * 0.5 + 0.4 * W + 0.3 * W * (1 - t / L)
        take = ins & (height > best)
        best = np.where(take, height, best)
        fac = np.where(take, np.sign(w) * (0.6 * np.sin(ang) - 0.8 * np.cos(ang)), fac)
        ridge = np.where(take, np.exp(-(w / (0.12 * np.maximum(hw, 1e-3))) ** 2), ridge)
        alo = np.where(take, np.clip(t / L, 0, 1), alo)
        al = np.maximum(al, _edge(hw - np.abs(w), 0.006) * (t > -W * 0.3))
    return al, fac, ridge, np.maximum(best, 0), alo


@recipe("crystalbark")
def crystalbark(s, N):
    col, h, furrow = _bark(s, N, [(0, "#34282C"), (0.5, "#584448"), (1, "#84706E")], scale=0.9, plate=0.22,
                           depth=0.016, lichen=0.2)
    rgh = 0.85 - 0.05 * furrow
    dens = _field(N.seed + 33)

    def cluster(a, b, rnd):
        al, fac, ridge, top, alo = _crystals(a, b, rnd, 7, 0.2, 0.3, 0.7, 0.06, 0.12)
        lit = np.where(fac > 0, 0.75 + 0.2 * fac, 0.3 + 0.15 * (1 + fac))
        c = ramp(np.clip(lit + 0.2 * alo, 0, 1), [(0, "#3A2266"), (0.35, "#6A4AA8"), (0.6, "#9A7ADA"),
                                                  (0.85, "#C8B0F8"), (1, "#F4EEFF")])
        c = mix(c, hexc("#FFFFFF"), ridge * 0.45)
        glow = al * (0.25 + 0.45 * alo + 0.25 * ridge) * (0.6 + 0.4 * lit)
        sh = _edge(0.5 - np.hypot(a, b), 0.2)
        return {"alpha": al, "col": c, "h": al * top * 0.12, "emit": glow, "shadow": sh * 0.8, "x_rough": 0.08 * al}

    lay = _scatter(s, N, 1.2, 0.5, cluster, seed=17, reach=0.8,
                   density=lambda c: smoothstep(-0.5, 0.2, dens(c, 0.6)))
    col, h = lay.over(col, h, 0.45)
    rgh = rgh * (1 - lay.A) + lay.A * 0.08
    wcol, wh, wr, _ = wood(s, N, "#8A6A50", "#5A3E2C", spacing=0.07, depth=0.6, centre=0.0, arch=0.1)
    endf = facing(s, 0) * smoothstep(0.03, 0.08, s.edge) * (1 - lay.A)
    col = mix(col, wcol, endf)
    h = h * (1 - endf) + wh * endf
    rgh = rgh * (1 - endf) + wr * endf
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#8A7060", dent=0.0)
    return Out(col, h, rgh, _ones(s, 0), np.clip(lay.E, 0, 1), (0.78, 0.66, 1.0), 1.2)


@recipe("leviathanscale")
def leviathanscale(s, N):
    from more import scaled_skin
    col, h, dome, k, tone, rr = scaled_skin(
        s, N, 0.32, 0.23, 0.22, [(0, "#0A2050"), (0.5, "#1C4888"), (1, "#3A74BC")], "#061430")
    # wet, with an aqua sheen at each scale's rim
    q = planar(s)
    loc, sid = scales(q + 0.25 * 0.32 * np.stack([N.fbm(s.p * 0.6, 2), N.fbm(s.p * 0.6 + 17.0, 2)], axis=1),
                      0.32, 0.23, 0.22)
    rim = smoothstep(0.66, 0.9, rr) * (1 - smoothstep(0.95, 1.0, rr))
    col = mix(col, hexc("#46C4DC"), rim * 0.55)
    # photophores: a few lights along each scale's free edge
    ph = np.arctan2(loc[:, 1], loc[:, 0])
    dots = np.zeros(len(rr))
    for a0 in (PI - 0.55, PI, -PI + 0.55):
        dp = np.hypot(np.cos(ph) * rr - 0.78 * np.cos(a0), np.sin(ph) * rr - 0.78 * np.sin(a0))
        dots = np.maximum(dots, np.exp(-(dp / 0.09) ** 2))
    dots = dots * (hash01(sid, N.seed + 3) < 0.55)
    col = mix(col, hexc("#C8FAFF"), dots * 0.8)
    h = h + 0.002 * dots
    rgh = 0.1 + 0.08 * (1 - dome)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#A8E4F4", chip=0.05, reach=0.04)
    return Out(col, h, rgh, _ones(s, 0.05), dots, (0.42, 0.88, 1.0), 1.4)


@recipe("phoenixplume")
def phoenixplume(s, N):
    L = 1.6
    u, v, sid, sh, hw = _locks(s, N, pitch=0.5, row=0.3, length=L, width=0.5, tip=0.5, sharp=1.8,
                               curve=0.9, wobble=0.1, flow=0.25)
    barb, rachis, split = _barbs(u, v, sid, hw, L, N, freq=22.0, slope=1.3)
    t = hash01(sid, N.seed)
    d = u * L  # studs back from the tip
    fire = ramp(d * 0.95 + 0.15 * t - 0.06 * barb + 0.2 * np.abs(v) ** 2,
                [(0, "#FFF0A0"), (0.1, "#FFC448"), (0.3, "#FF8A2A"), (0.6, "#F05A1E"), (0.85, "#C0301A"),
                 (1, "#7A1A0C")])
    col = fire * (0.86 + 0.16 * barb)[:, None]
    col = mix(col, hexc("#FFE0A0"), rachis * 0.6)
    col = mix(col, col * 0.55, split * 0.7)
    edge = smoothstep(0.75, 1.0, np.abs(v))
    col = col * (1 - 0.45 * sh)[:, None]
    h = 0.014 * (1 - u) * (1 - 0.5 * edge) + 0.0015 * barb + 0.0025 * rachis - 0.003 * split - 0.006 * sh
    rgh = 0.6 - 0.3 * rachis
    col, h, rgh = _soft_weather(s, N, col, h, rgh, dark=0.15, polish=0.05)
    # the tips burn: the glow fades back along each feather from its tip
    glow = (1 - smoothstep(0.0, 0.3, d)) * (0.65 + 0.35 * barb) * (1 - split) * (1 - 0.7 * sh)
    return Out(col, h, rgh, _ones(s, 0), np.clip(glow, 0, 1), (1.0, 0.62, 0.2), 1.5)


@recipe("abyssalscale")
def abyssalscale(s, N):
    from more import scaled_skin
    col, h, dome, k, tone, rr = scaled_skin(
        s, N, 0.3, 0.22, 0.21, [(0, "#0E0824"), (0.5, "#24184A"), (1, "#3E2C70")], "#06031A")
    q = planar(s)
    loc, sid = scales(q + 0.25 * 0.3 * np.stack([N.fbm(s.p * 0.6, 2), N.fbm(s.p * 0.6 + 17.0, 2)], axis=1),
                      0.3, 0.22, 0.21)
    lx, ly = loc[:, 0], loc[:, 1]
    # a spine down each scale, rising to a point at its free edge
    spine = np.exp(-(ly / (0.07 + 0.05 * (lx + 1) / 2)) ** 2) * smoothstep(0.9, -0.6, lx) * (rr < 1)
    col = mix(col, hexc("#6A54A8"), spine * 0.35)
    # the thin free edge lets the light under the scales through
    thin = smoothstep(0.55, 0.95, rr) * smoothstep(0.3, -0.6, lx) * (rr < 1)
    col = mix(col, hexc("#A86AF0"), thin * 0.35)
    h = h + 0.008 * spine
    rgh = 0.18 + 0.1 * (1 - dome)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#8A70C0", chip=0.05, reach=0.04)
    return Out(col, h, rgh, _ones(s, 0.05), thin * 0.8, (0.69, 0.42, 1.0), 1.2)


def _star(a, b, points=4, R=0.5, inner=0.18, turn=0.0, sharp=1.5):
    """A star round (0, 0): alpha, and brightness toward its middle."""
    r = np.hypot(a, b)
    th = np.arctan2(b, a) + turn
    f = (th * points / (2 * PI)) % 1.0
    d = np.abs(f - 0.5) * 2  # 1 at the points, 0 between them
    rad = R * (inner + (1 - inner) * d ** sharp)
    al = _edge(rad - r, 0.01)
    return al, np.clip(1 - r / np.maximum(rad, 1e-4), 0, 1)


@recipe("spellwood")
def spellwood(s, N):
    p = s.p
    col, h, rgh, late = wood(s, N, "#5A4430", "#2E2216", spacing=0.08, depth=1.3, arch=0.5, contrast=0.9,
                             fibre=0.06, tone=0.1, knots=1, rough=(0.45, 0.62), end="#120A04")

    def star(a, b, rnd, R=0.45):
        # gold stars inlaid in the wood: five-pointed, or four-pointed sparkles
        pts = np.where(rnd(0) < 0.45, 4, 5)
        al4, c4 = _star(a, b, 4, R=R, inner=0.2, turn=rnd(1) * PI, sharp=2.2)
        al5, c5 = _star(a, b, 5, R=R, inner=0.42, turn=rnd(1) * PI, sharp=1.0)
        al = np.where(pts == 4, al4, al5)
        cc = np.where(pts == 4, c4, c5)
        c = ramp(cc, [(0, "#B87A18"), (0.45, "#EAB840"), (1, "#FFF0B8")])
        halo = np.exp(-(np.hypot(a, b) / (0.7 * R)) ** 2) * (1 - al)
        return {"alpha": np.maximum(al, halo * 0.25), "col": mix(c, hexc("#E8B850") * np.ones((len(a), 1)), 1 - al),
                "h": al * 0.003, "emit": al * (0.4 + 0.6 * cc) + halo * 0.3, "x_metal": al}

    lay = _scatter(s, N, 0.38, 0.16, star, seed=18, reach=0.55)
    lay = _scatter(s, N, 1.1, 0.12, lambda a, b, rnd: star(a, b, rnd, R=0.42), seed=19, reach=0.6, layers=lay)
    g, gt = glitter(s, N, 0.02, 0.12, 0.3)
    col = mix(col, hexc("#F8D670"), g * 0.6)
    col, h = lay.over(col, h, 0.0)
    met = np.clip(lay.extra.get("x_metal", np.zeros(len(p))) + g * 0.5, 0, 1)
    rgh = rgh * (1 - lay.A) + lay.A * 0.25
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#8A7454", dent=0.04)
    return Out(col, h, rgh, met, np.clip(lay.E + g * gt * 0.5, 0, 1), (1.0, 0.85, 0.42), 1.1)


@recipe("witchwood")
def witchwood(s, N):
    col, h, rgh, late = wood(s, N, "#4E3660", "#24162E", spacing=0.07, depth=1.2, arch=0.5, contrast=0.9,
                             fibre=0.06, tone=0.12, rough=(0.5, 0.66), end="#0A040E")
    q = _flat(s)
    rng = np.random.default_rng(N.seed + 23)
    paths = []
    for k in range(4):  # crooked branches: straight runs and sharp turns, forking
        sx = -4.7 if k % 2 == 0 else 4.7
        hd = (0.0 if sx < 0 else PI) + rng.uniform(-0.5, 0.5)
        pts = [np.array([sx, rng.uniform(-1.4, 1.4)])]
        a = hd
        for _ in range(14):
            a += rng.uniform(-0.8, 0.8)
            nxt = pts[-1] + rng.uniform(0.25, 0.55) * np.array([np.cos(a), np.sin(a)])
            if abs(nxt[1]) > 2.0:
                a = -a
                continue
            pts.append(nxt)
        pts = np.array(pts)
        t = np.linspace(0, 1, len(pts))
        paths.append((pts, 0.07 * (1 - 0.6 * t) + 0.015))
        for j in rng.choice(np.arange(2, len(pts) - 1), 3, replace=False):
            b0 = a0 = np.arctan2(*(pts[j + 1] - pts[j])[::-1]) + rng.choice([-1, 1]) * rng.uniform(0.6, 1.2)
            tw = [pts[j]]
            for _ in range(4):
                b0 += rng.uniform(-0.7, 0.7)
                tw.append(tw[-1] + rng.uniform(0.12, 0.25) * np.array([np.cos(b0), np.sin(b0)]))
            tw = np.array(tw)
            paths.append((tw, 0.035 * (1 - 0.7 * np.linspace(0, 1, len(tw))) + 0.008))

    def branch(u, t, side, along, k):
        al = 1 - smoothstep(0.88, 1.03, u)
        bark = N.perlin(np.column_stack([t * 12, u * side * 3, np.full(len(u), k * 1.3)]))
        c = ramp(0.4 + 0.3 * _round(np.clip(u, 0, 1)) + 0.25 * bark, [(0, "#140A18"), (0.5, "#2E1E36"), (1, "#5A4466")])
        sh = np.exp(-((u - 1.2) / 0.5) ** 2)
        return {"alpha": al, "col": c, "h": 0.02 * _round(np.clip(u, 0, 1)) * al, "shadow": sh * 0.8}

    lay = _tubes(q, paths, branch)

    def knot(a, b, rnd):
        A = a / (1.0 + 0.6 * rnd(0))
        r = np.hypot(A * 0.7, b)
        R = 0.3 + 0.12 * rnd(1)
        rings = 0.5 + 0.5 * np.cos(r / R * 7 * PI)
        al = _edge(R * 1.25 - r, 0.05)
        core = 1 - smoothstep(0.0, R * 0.38, r)
        c = mix(ramp(rings, [(0, "#1A0E20"), (1, "#3E2A4A")]), hexc("#D6A8FF"), core)
        c = mix(c, hexc("#8A4ADA"), np.exp(-((r - R * 0.42) / (R * 0.12)) ** 2) * 0.7)
        return {"alpha": al, "col": c, "h": al * 0.002 - 0.004 * core, "emit": core + 0.4 * np.exp(-((r - R * 0.42) / (R * 0.15)) ** 2)}

    lay = _scatter(s, N, 1.0, 0.32, knot, seed=20, reach=0.6, spin=0.15, layers=lay)
    col, h = lay.over(col, h, 0.5)
    rgh = rgh * (1 - lay.A) + lay.A * 0.55
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#7A6488", dent=0.04)
    return Out(col, h, rgh, _ones(s, 0), np.clip(lay.E, 0, 1), (0.66, 0.42, 1.0), 1.3)


@recipe("dreamroot")
def dreamroot(s, N):
    p = s.p
    soil = ramp(0.4 + 0.3 * N.fbm(p * 1.2, 4) + 0.15 * N.fbm(p * 12, 2), [(0, "#1A1430"), (0.5, "#2C2448"),
                                                                    (1, "#443A66")])
    dust, _ = N.specks(p, 0.03, 0.15, 0.2)
    soil = mix(soil, hexc("#C8B8FF"), dust * 0.4)
    h = 0.003 * N.fbm(p * 8, 3)
    q = _flat(s)
    rng = np.random.default_rng(N.seed + 31)
    paths = _roots(rng, 18, 0.11, turn=0.09)

    def root(u, t, side, along, k):
        al = 1 - smoothstep(0.88, 1.02, u)
        wr = N.perlin(np.column_stack([t * 5, u * side * 5, np.full(len(u), k * 2.9)]))
        fib = N.perlin(np.column_stack([t * 40, u * side * 2.5, np.full(len(u), k * 1.7)]))
        c = ramp(0.35 + 0.2 * wr + 0.3 * _round(np.clip(u, 0, 1)) + 0.08 * fib,
                 [(0, "#3A2C66"), (0.45, "#6E5EA8"), (0.8, "#9A8ACC"), (1, "#C4B8EC")])
        hh = 0.024 * _round(np.clip(u, 0, 1)) * al
        sh = np.exp(-((u - 1.2) / 0.5) ** 2)
        return {"alpha": al, "col": c, "h": hh + 0.006 * k / 18, "shadow": sh * 0.8}

    lay = _tubes(q, paths, root)
    col, h = lay.over(soil, h, 0.5)
    # bulbs swelling on the roots here and there, glowing softly
    items = []
    for pts, radii in paths:
        seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
        arc = np.concatenate([[0], np.cumsum(seg)])
        for d in np.arange(rng.uniform(0.2, 0.6), arc[-1] - 0.1, rng.uniform(0.6, 0.9)):
            if rng.uniform() < 0.55:
                j = int(np.searchsorted(arc, d))
                r = float(radii[min(j, len(radii) - 1)])
                if r > 0.03:
                    items.append((pts[j][0], pts[j][1], 0.0, r * rng.uniform(1.5, 2.1)))

    def bulb(a, b, it):
        r = np.hypot(a, b)
        dome = np.clip(1 - r * r, 0, 1)
        al = smoothstep(0.0, 0.2, dome)
        c = ramp(dome, [(0, "#7A68BC"), (0.5, "#B0A0E8"), (1, "#E2D8FF")])
        return {"alpha": al, "col": c, "h": 0.03 * it[3] / 0.1 * dome + 0.02, "emit": al * (0.25 + 0.55 * dome),
                "shadow": np.exp(-((r - 1.1) / 0.3) ** 2) * 0.6}

    bl = _stamp(q, items, bulb, reach=1.3)
    up = on_top_or(s)  # the bulbs sit on top; draped down a side they would only be streaks
    for k in ("A", "H", "E", "S"):
        setattr(bl, k, getattr(bl, k) * up)
    bl.C *= up[:, None]
    col, h = bl.over(col, h, 0.4)
    A = np.maximum(lay.A, bl.A)
    rgh = 0.85 - 0.4 * lay.A - 0.25 * bl.A
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#9A8AC8", dent=0.0)
    return Out(col, h, rgh, _ones(s, 0), np.clip(bl.E + dust * 0.25 * (1 - A), 0, 1), (0.8, 0.68, 1.0), 1.0)


@recipe("goldenwood")
def goldenwood(s, N):
    p = s.p
    col, h, rgh, late = wood(s, N, "#DCA444", "#9A6418", spacing=0.085, depth=1.5, arch=0.55, contrast=0.85,
                             fibre=0.06, tone=0.1, pores=0.2, rough=(0.36, 0.5), end="#4A2A04")
    # gold leaf laid over it in patches, crazed into flakes, some lifted away
    q = N.warp(p, 0.15, 0.8, 3)
    cover = N.fbm(q * 0.7, 4)
    d1, d2, ids, _ = N.cells(N.warp(p, 0.015, 4.0, 2), 0.12, 0.85)
    keep = hash01(ids, N.seed + 5) < smoothstep(-0.1, 0.3, cover + 0.15 * N.fbm(p * 3, 2))
    craze = 1 - smoothstep(0.0, 0.03, d2 - d1)
    leaf = keep * (1 - craze)
    gold = ramp(0.55 + 0.3 * N.fbm(p * 2, 3) + 0.15 * hash01(ids, N.seed + 6), [(0, "#A87A16"), (0.5, "#D8A82C"),
                                                                              (1, "#F2CC5A")])
    col = mix(col, gold, leaf)
    col = mix(col, col * 0.7, keep * craze * 0.6)
    h = h + 0.0015 * leaf
    rgh = rgh * (1 - leaf) + leaf * (0.16 + 0.08 * hash01(ids, N.seed + 7))
    met = leaf * 1.0
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#F2D488", dent=0.04)
    return Out(col, h, rgh, met)


@recipe("voidwood")
def voidwood(s, N):
    col, h, rgh, late = wood(s, N, "#2E2038", "#120A1A", spacing=0.065, depth=1.2, arch=0.5, contrast=0.9,
                             fibre=0.05, tone=0.1, pores=0.3, rough=(0.3, 0.45), end="#000000")
    col = mix(col, hexc("#3E2460"), late * 0.25)

    def hole(a, b, rnd):
        R = 0.3 + 0.12 * rnd(0)
        r = np.hypot(a / (1.0 + 0.25 * rnd(1)), b) / R
        jag = 0.08 * N.perlin(np.column_stack([a * 12, b * 12, rnd(2) * 30]))
        rr = r + jag
        al = _edge(1.18 - rr, 0.04)
        inside = _edge(1 - rr, 0.02)
        wall = np.exp(-((rr - 0.82) / 0.12) ** 2) * inside
        deep = 1 - smoothstep(0.0, 0.85, rr)
        stars = smoothstep(0.72, 0.8, N.perlin(np.column_stack([a * 60, b * 60, rnd(3) * 50]))) * inside
        c = ramp(1 - deep, [(0, "#06020E"), (0.6, "#1A0A34"), (1, "#3A1A6A")])
        c = mix(c, hexc("#C890FF"), wall * 0.8)
        c = mix(c, hexc("#F0E4FF"), stars)
        char = (1 - inside) * al
        c = mix(c, hexc("#08040C"), char * 0.8)
        return {"alpha": al, "col": c, "h": -0.02 * inside * (0.4 + 0.6 * deep) + 0.002 * char,
                "emit": np.clip(wall * 0.55 + stars + 0.25 * inside * deep, 0, 1)}

    lay = _scatter(s, N, 0.9, 0.3, hole, seed=21, reach=0.6, spin=0.12)
    col, h = lay.over(col, h, 0.0)
    rgh = rgh * (1 - lay.A) + lay.A * 0.2
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#4A3A5A", dent=0.04)
    return Out(col, h, rgh, _ones(s, 0), np.clip(lay.E, 0, 1), (0.66, 0.3, 1.0), 1.4)


# =================================================================== hammer parts
# Not materials of their own: what leaves, petals, moss and mushroom caps
# on this family's hammers are painted with. They are not registered here
# (so the slab painter does not paint them as materials):
# tools/hammers/designs_woodorg.py adds PARTS to RECIPES.


def _leafy(s, N, stops, vein="#D8E8A0", gloss=0.45):
    p = s.p
    q = N.warp(p, 0.02, 4.0, 2)
    tone = N.fbm(p * 1.5, 3)
    col = ramp(0.5 + 0.35 * tone, stops)
    # a net of veins
    v1 = N.ridged(q * 6.0, 3)
    v2 = N.ridged(q * 18.0 + 3.0, 2)
    veins = np.maximum(smoothstep(0.9, 0.97, v1), 0.6 * smoothstep(0.93, 0.98, v2))
    col = mix(col, hexc(vein), veins * 0.45)
    blotch = smoothstep(0.45, 0.75, N.fbm(p * 3 + 7.0, 3))
    col = mix(col, col * 0.75, blotch * 0.35)
    h = 0.002 * veins + 0.001 * tone
    rgh = gloss + 0.15 * blotch - 0.1 * veins
    w = wear(s, N, 0.02)
    col = mix(col, col * 0.8, w * 0.4)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0.05, 1), _ones(s, 0))


def greenleaf(s, N):
    return _leafy(s, N, [(0, "#2A5214"), (0.45, "#3E7A1E"), (0.75, "#5E9A2C"), (1, "#8AB848")])


def autumnleaf(s, N):
    return _leafy(s, N, [(0, "#9A2410"), (0.35, "#CC4A16"), (0.65, "#E2801E"), (1, "#EEB236")], vein="#F2C870",
                  gloss=0.55)


def _petals(s, N, stops, vein):
    p = s.p
    tone = N.fbm(p * 1.2, 3)
    col = ramp(0.5 + 0.4 * tone, stops)
    streak = N.fbm(np.column_stack([p[:, 0] * 2, p[:, 1] * 40, p[:, 2] * 40]), 2)
    col = mix(col, hexc(vein), smoothstep(0.2, 0.6, streak) * 0.25)
    sheen = smoothstep(0.3, 0.8, N.fbm(p * 4 + 2.0, 2))
    col = mix(col, np.minimum(col * 1.15, 1), sheen * 0.4)
    h = 0.0015 * streak
    rgh = 0.5 - 0.15 * sheen
    return Out(np.clip(col, 0, 1), h, rgh, _ones(s, 0))


def petal(s, N):
    return _petals(s, N, [(0, "#E07A9E"), (0.5, "#F4AEC6"), (1, "#FFE4EE")], "#D0507E")


def violetpetal(s, N):
    return _petals(s, N, [(0, "#5A2A8A"), (0.5, "#8A4EC0"), (1, "#C2A0EE")], "#3A1460")


def glowcap(s, N):
    """A glowing mushroom's flesh: blue, paler in spots and toward its gills."""
    p = s.p
    tone = N.fbm(p * 1.5, 3)
    col = ramp(0.5 + 0.35 * tone, [(0, "#14408A"), (0.4, "#2A70C8"), (0.75, "#4CA0EA"), (1, "#9AD8FF")])
    d1, _, ids, _ = N.cells(p, 0.09, 0.9)
    spot = (1 - smoothstep(0.25, 0.45, d1)) * (hash01(ids, N.seed) < 0.35)
    col = mix(col, hexc("#DDF6FF"), spot * 0.8)
    h = 0.003 * spot + 0.002 * tone
    rgh = 0.35 - 0.1 * spot
    glow = np.clip(0.45 + 0.3 * tone + 0.5 * spot, 0, 1)
    return Out(np.clip(col, 0, 1), h, rgh, _ones(s, 0), glow, (0.42, 0.78, 1.0), 1.1)


def dreambulb(s, N):
    """A dreamroot's bulb: lavender, translucent, lit from inside, palest
    in its middle."""
    p = s.p
    tone = N.fbm(p * 1.2, 3)
    vein = smoothstep(0.9, 0.97, N.ridged(N.warp(p, 0.03, 3.0, 2) * 5.0, 3))
    col = ramp(0.55 + 0.35 * tone, [(0, "#6A58AC"), (0.5, "#A494DC"), (1, "#D8CCF8")])
    col = mix(col, hexc("#5A4898"), vein * 0.4)
    glow = np.clip(0.45 + 0.4 * tone - 0.3 * vein, 0, 1)
    return Out(np.clip(col, 0, 1), 0.002 * tone - 0.001 * vein, np.full(len(p), 0.3), _ones(s, 0), glow,
               (0.8, 0.68, 1.0), 1.0)


def moss(s, N):
    """A cushion of moss all over."""
    p = s.p
    d1, d2, ids, _ = N.cells(N.warp(p, 0.004, 25.0, 2), 0.02, 1.0)
    tuft = 1 - d1
    frond = N.fbm(p * 90, 2)
    t = hash01(ids, N.seed + 3)
    patch = N.fbm(p * 1.7 + 3.0, 3)
    col = ramp(0.25 + 0.3 * tuft + 0.2 * frond + 0.15 * t + 0.25 * patch,
               [(0, "#1E300C"), (0.35, "#3A5616"), (0.65, "#6A8A24"), (0.85, "#9AAE3A"), (1, "#C4C660")])
    col = mix(col, hexc("#2A3A10"), (1 - smoothstep(0.0, 0.25, d2 - d1)) * 0.4)
    cap, _ = N.specks(p, 0.05, 0.12, 0.18)
    col = mix(col, hexc("#8A4A22"), cap * 0.8)
    h = 0.004 * tuft + 0.002 * frond
    g = grime(s, N, 0.3)
    col = col * (1 - 0.25 * g)[:, None]
    return Out(np.clip(col, 0, 1), h, np.full(len(p), 0.95), _ones(s, 0))


# The hammers' own recipes, by name. "leather_slab" is the leather slab
# again: on the hammers RECIPES["leather"] is the grips' wrap
# (tools/hammers/recipes.py, imported after this), so the leather hammer's
# head asks for this name.
PARTS = {
    "leather_slab": leather,
    "greenleaf": greenleaf,
    "autumnleaf": autumnleaf,
    "petal": petal,
    "violetpetal": violetpetal,
    "glowcap": glowcap,
    "moss": moss,
    "dreambulb": dreambulb,
}
