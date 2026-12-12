"""Cosmic materials (tools/catalogue.py, family "cosmic"): moon rock and
star stones, comet and meteor rock, nebula and galaxy crystals, stones
holding an eclipse, a vortex, a ringed planet or a burst of light.

Each is painted as solid stuff like the rest (materials.py): the figure a
stone is known for (a sunburst, a crescent, a galaxy, an eclipse ring) is
part of it, a structure running through the block whose section shows on
the faces that look up or down (the slab's top, a hammer head's sides),
and the glow comes from that structure: the needles round a sunburst, a
core, sparkling flakes, the crystals filling a seam or a shell.
"""

from __future__ import annotations

import numpy as np
from scipy.spatial import cKDTree

from materials import _ones, gem, gem_weather, metal_weather, recipe, stone_weather
from more import hue
from noise import Noise, hash01, smoothstep
from paint import Out, hexc, mix, ramp, saturate, wear

TAU = 2 * np.pi


# =================================================================== helpers


def _q(s) -> np.ndarray:
    """(x, z): where a texel sits across the slab's top."""
    return s.p[:, [0, 2]]


def _flat(s, lo: float = 0.35, hi: float = 0.8) -> np.ndarray:
    """1 where a texel faces up or down: where a figure that runs through
    the stone shows whole (the slab's top, a hammer head's sides)."""
    return smoothstep(lo, hi, np.abs(s.n[:, 1]))


def _polar(q, c=(0.0, 0.0), turn: float = 0.0, squash: float = 1.0):
    """(r, angle, u, v) about c, turned by `turn`, v stretched by 1/squash
    (a disc seen at a slant)."""
    d = q - np.asarray(c, float)
    ca, sa = np.cos(turn), np.sin(turn)
    u = d[:, 0] * ca + d[:, 1] * sa
    v = (-d[:, 0] * sa + d[:, 1] * ca) / squash
    return np.hypot(u, v), np.arctan2(v, u), u, v


def _rays(q, c, rays, soft: bool = False) -> np.ndarray:
    """0..1 along tapering rays from c: rays = [(angle, length, width)]."""
    d = q - np.asarray(c, float)
    out = np.zeros(len(q))
    for a, L, w in rays:
        u = np.array([np.cos(a), np.sin(a)])
        t = d @ u
        perp = np.abs(d @ np.array([-u[1], u[0]]))
        left = np.clip(1 - t / L, 0, 1)
        wt = w * left + 1e-4
        v = 1 / (1 + (perp / wt) ** 2) ** 2 if soft else np.exp(-(perp / wt) ** 2)
        v = np.where(t > -w, v * np.sqrt(left), 0.0)
        out = np.maximum(out, v)
    return out


def _local2(s, d) -> tuple[np.ndarray, np.ndarray]:
    """A 3D offset laid in the plane a texel mostly faces."""
    ax = np.argmax(np.abs(s.n), 1)
    a = np.where(ax == 0, d[:, 2], d[:, 0])
    b = np.where(ax == 1, d[:, 2], d[:, 1])
    return a, b


def _twinkles(s, N: Noise, size: float, share: float, *, arm: float = 3.0, r: float = 0.07, seed: int = 0):
    """Little four-pointed sparkles, about one in `share` cells `size`
    studs across: (mask 0..1, id)."""
    _, _, ids, cen = N.cells(s.p, size, 0.8)
    keep = hash01(ids, N.seed + seed) < share
    a, b = _local2(s, s.p - cen)
    r0 = size * r * (0.6 + 0.8 * hash01(ids, N.seed + seed + 1))
    core = np.exp(-(np.hypot(a, b) / r0) ** 2)
    L = r0 * arm
    arms = (np.exp(-np.abs(a) / (0.22 * r0)) * np.exp(-np.abs(b) / L)
            + np.exp(-np.abs(b) / (0.22 * r0)) * np.exp(-np.abs(a) / L))
    return np.clip(core + 0.85 * arms, 0, 1) * keep, ids


def _star_inside(q, c, points, inner: float, turn: float = 0.0) -> np.ndarray:
    """How far inside a star outline a point is (studs, < 0 outside):
    points [(angle, length)] with notches `inner` from c between them."""
    r, th, _, _ = _polar(q, c, turn)
    pts = sorted(points)
    verts = []
    for i, (a, L) in enumerate(pts):
        a2 = pts[(i + 1) % len(pts)][0] + (TAU if i == len(pts) - 1 else 0.0)
        verts.append((a, L))
        verts.append(((a + a2) / 2, inner))
    verts.append((verts[0][0] + TAU, verts[0][1]))
    ang = np.array([v[0] for v in verts])
    rad = np.array([v[1] for v in verts])
    t = np.mod(th - ang[0], TAU) + ang[0]
    k = np.clip(np.searchsorted(ang, t) - 1, 0, len(ang) - 2)
    a0, a1, r0, r1 = ang[k], ang[k + 1], rad[k], rad[k + 1]
    # the straight edge between two corners, met along the ray at angle t
    p0 = np.column_stack([np.cos(a0) * r0, np.sin(a0) * r0])
    p1 = np.column_stack([np.cos(a1) * r1, np.sin(a1) * r1])
    dirn = np.column_stack([np.cos(t), np.sin(t)])
    e = p1 - p0
    num = p0[:, 0] * e[:, 1] - p0[:, 1] * e[:, 0]
    den = dirn[:, 0] * e[:, 1] - dirn[:, 1] * e[:, 0]
    R = num / np.where(np.abs(den) < 1e-9, 1e-9, den)
    return R - r


def _plane_pts(s) -> np.ndarray:
    """Each texel laid in the plane it mostly faces, as 3D points (one
    plane per facing axis), for marks made on a surface, not through it."""
    ax = np.argmax(np.abs(s.n), 1)
    a, b = _local2(s, s.p)
    return np.column_stack([a, ax * 3.0, b])


def _segments_field(q, segs, step: float = 0.004):
    """Distance from 2D points to polylines given as (a, b, width,
    strength) segments: (distance / width, strength) at the nearest."""
    pts, wid, stren = [], [], []
    for a, b, w, k in segs:
        a = np.asarray(a, float)
        b = np.asarray(b, float)
        n = max(2, int(np.linalg.norm(b - a) / step))
        t = np.linspace(0, 1, n)[:, None]
        pts.append(a + (b - a) * t)
        wid.append(np.full(n, w))
        stren.append(np.full(n, k))
    pts = np.concatenate(pts)
    wid = np.concatenate(wid)
    stren = np.concatenate(stren)
    d, i = cKDTree(pts).query(q, k=4, workers=-1)
    rel = d / wid[i]
    j = np.argmin(rel, axis=1)
    pick = i[np.arange(len(q)), j]
    return rel[np.arange(len(q)), j], stren[pick]


# =================================================================== stones


@recipe("moonrock")
def moonrock(s, N):
    p = s.p
    # regolith: a fine pale grain, dark specks of glass, broad grey maria
    d1, _, ids, _ = N.cells(p, 0.018, 1.0)
    gt = hash01(ids, N.seed)
    maria = smoothstep(0.05, 0.6, N.fbm(N.warp(p, 0.25, 0.5, 2) * 0.42, 4))
    col = ramp(0.5 + 0.28 * N.fbm(p * 1.3, 4) + 0.14 * (gt - 0.5),
               [(0, "#8C8C94"), (0.5, "#B4B4BC"), (1, "#D6D6DC")])
    col = mix(col, hexc("#7C7E88"), maria * 0.55)
    col = mix(col, hexc("#5A5A62"), (gt < 0.025) * 0.35)
    h = 0.0006 * N.fbm(p * 70, 2) + 0.0004 * (gt - 0.5)
    # craters at three sizes, struck into the surface: a bowl, a raised
    # rim, bright ejecta round the young ones
    fresh_ej = np.zeros(len(s))
    pl = _plane_pts(s)
    for k, (size, share, depth) in enumerate(((1.1, 0.4, 0.05), (0.4, 0.35, 0.022), (0.14, 0.3, 0.008))):
        c1, _, cid, _ = N.cells(N.warp(pl, 0.03 * size, 3.0 / size, 2), size, 0.6)
        keep = hash01(cid, N.seed + 11 + k) < share
        R = 0.2 + 0.2 * hash01(cid, N.seed + 21 + k)
        r = c1 / R
        bowl = np.where(r < 1, r * r - 1, 0.0)
        rim = np.exp(-((r - 1) / 0.22) ** 2)
        young = hash01(cid, N.seed + 31 + k) < 0.35
        ej = np.where(r > 0.9, np.exp(-(r - 1) / 0.5), 0.0) * young
        h = h + keep * depth * (bowl + 0.45 * rim)
        col = mix(col, col * 0.86, keep * np.clip(-bowl, 0, 1) * 0.5)
        col = mix(col, np.clip(col * 1.12, 0, 1), keep * rim * 0.5)
        fresh_ej = np.maximum(fresh_ej, keep * ej)
    col = mix(col, hexc("#E4E4E8"), fresh_ej * 0.35)
    rgh = 0.9 - 0.04 * fresh_ej
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#DADAE0", chip=0.07, reach=0.08, dirt=0.15)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("starstone")
def starstone(s, N):
    p = s.p
    # lapis: deep blue lazurite, pale calcite clouding through it, pyrite
    # flecks; and one star in it, lit from inside
    q3 = N.warp(p, 0.12, 1.2, 3)
    col = ramp(0.5 + 0.3 * N.fbm(p * [0.9, 1.4, 0.9], 4) + 0.08 * N.fbm(p * 12, 2),
               [(0, "#1C1C52"), (0.5, "#2E2E70"), (0.8, "#3A3A7A"), (1, "#4E4E9C")])
    calc = smoothstep(0.45, 0.85, N.fbm(q3 * [0.7, 1.6, 1.0], 5))
    col = mix(col, hexc("#9A9EC8"), calc * 0.45)
    clus = smoothstep(-0.3, 0.6, N.fbm(p * 1.2, 3))
    pyr, pid = N.specks(p, 0.028, 0.06 + 0.4 * clus, 0.4)
    dust, _ = N.specks(p, 0.012, 0.05 + 0.35 * clus, 0.35)
    gold = np.clip(pyr + 0.6 * dust * smoothstep(-0.2, 0.5, N.fbm(p * 1.5, 3)), 0, 1)
    col = mix(col, ramp(hash01(pid, N.seed + 2), [(0, "#B8902A"), (1, "#F0D070")]), gold * 0.9)
    q = _q(s)
    fl = _flat(s)
    rays = [(k * np.pi / 2, (1.55, 1.05)[k % 2], 0.085) for k in range(4)]
    rays += [(k * np.pi / 2 + np.pi / 4, 0.5, 0.05) for k in range(4)]
    star = _rays(q, (0.0, 0.0), rays) * fl
    r = np.hypot(q[:, 0], q[:, 1])
    halo = np.exp(-r / 0.55) * fl
    core = np.exp(-(r / 0.12) ** 2) * fl
    col = mix(col, hexc("#6A70C8"), halo * 0.35)
    col = mix(col, hexc("#FFF0B0"), np.clip(star + core, 0, 1))
    h = 0.0008 * N.fbm(p * 30, 3) + 0.0006 * pyr - 0.0006 * calc
    rgh = 0.5 - 0.2 * gold + 0.1 * calc - 0.25 * star
    met = 0.85 * gold * (1 - star)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#5A5EA8", dirt=0.12)
    emit = np.clip(star + core + 0.25 * halo + 0.3 * dust * gold, 0, 1)
    return Out(col, h, rgh, met, emit, (1.0, 0.9, 0.55), 1.3)


@recipe("meteor")
def meteor(s, N):
    p = s.p
    # a stony meteor still burning: chondrules in a dark matrix, a fused
    # crust thumbed by the air, and the rock incandescent where it led,
    # the heat trailing back along its flight
    d1, _, cid, _ = N.cells(p, 0.05, 0.9)
    chond = (1 - smoothstep(0.22, 0.34, d1)) * (hash01(cid, N.seed) < 0.55)
    mtx = ramp(0.5 + 0.3 * N.fbm(p * 3, 3), [(0, "#2A1A16"), (0.5, "#3E2A22"), (1, "#5A3E30")])
    ccol = ramp(hash01(cid, N.seed + 1), [(0, "#4E4038"), (1, "#7A6A58")])
    col = mix(mtx, ccol, chond * 0.8)
    flecks, _ = N.specks(p, 0.02, 0.15, 0.35)
    col = mix(col, hexc("#A8A098"), flecks * 0.6)
    e1, _, _, _ = N.cells(p * [0.6, 1.0, 1.0], 0.22, 0.9)
    thumb = e1 ** 2
    flow = N.fbm(p * [0.6, 6.0, 6.0], 3)
    crust = ramp(0.5 + 0.3 * flow - 0.25 * thumb, [(0, "#120C0A"), (0.5, "#24160F"), (1, "#3A2418")])
    # the heat: a teardrop led by its head at -x, widening and cooling
    q = _q(s)
    x, z = q[:, 0], q[:, 1]
    hx, hz = -2.3, 0.25
    t = np.clip((x - hx) / 5.8, -1, 1)
    axis = hz - 0.25 * t * t + 0.12 * N.fbm(np.column_stack([x * 0.4, x * 0, x * 0 + 3.1]), 2)
    width = 0.55 + 0.75 * np.clip(t, 0, 1) ** 0.7
    across = (z - axis) / width
    lead = np.where(t < 0, np.exp(-(t * 5.8 / 0.55) ** 2), 1.0)
    along = np.where(t >= 0, np.exp(-t * 2.4), lead)
    # the melt is drawn out along the flight: streaked, a few bubbles in it
    streak = N.fbm(N.warp(p, 0.06, 1.5, 2) * [0.3, 7.0, 7.0], 4)
    bub, _ = N.specks(p * [0.5, 1.0, 1.0], 0.03, 0.2, 0.3)
    heat = np.exp(-across ** 2 * 1.6) * along * (0.78 + 0.22 * streak)
    heat = np.clip(heat * 1.15, 0, 1)
    burnt = smoothstep(0.02, 0.25, heat)
    col = mix(col, crust, (1 - burnt) * 0.55 * (1 - _flat(s) * 0.4))
    hot = ramp(heat, [(0, "#3A1408"), (0.25, "#8A2408"), (0.5, "#E0541A"), (0.75, "#FF9A3A"), (1, "#FFE6A0")])
    col = mix(col, hot, smoothstep(0.08, 0.5, heat))
    col = mix(col, col * 0.7, bub * burnt * 0.6)
    heat = heat * (1 - 0.3 * bub * burnt)
    h = (1 - burnt) * (0.006 * thumb + 0.002 * flow) + 0.0008 * chond * (1 - burnt) - 0.002 * burnt \
        + 0.0006 * streak * burnt - 0.0015 * bub * burnt
    rgh = 0.86 - 0.45 * burnt
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#5A4436", dirt=0.08)
    return Out(col, h, rgh, _ones(s, 0), np.clip(heat * 1.1, 0, 1), (1.0, 0.48, 0.14), 1.8)


@recipe("astralsigil")
def astralsigil(s, N):
    p = s.p
    # charoite: violet fibres swirled round each other, silky across them;
    # a star sigil inlaid in gold, worn, a stone set at its heart
    q3 = N.warp(p, 0.5, 0.42, 3)
    q3 = N.warp(q3, 0.08, 2.0, 2)
    fib = N.fbm(q3 * [1.0, 24.0, 24.0], 2)
    bund = N.fbm(q3 * [0.5, 2.5, 2.5], 3)
    silk = smoothstep(-0.1, 0.9, fib) * smoothstep(-0.4, 0.5, bund)
    col = ramp(0.42 + 0.22 * bund + 0.2 * fib,
               [(0, "#20143E"), (0.45, "#3C2A70"), (0.8, "#5E46A0"), (1, "#8C74C8")])
    col = mix(col, hexc("#A890E0"), silk * 0.3)
    col = mix(col, hexc("#141020"), smoothstep(0.55, 0.9, N.fbm(p * 2.5, 3)) * 0.3)
    q = _q(s)
    fl = _flat(s, 0.5, 0.85)
    pts = [(k * np.pi / 2, 1.2) for k in range(4)] + [(k * np.pi / 2 + np.pi / 4, 0.6) for k in range(4)]
    inside = _star_inside(q, (0.0, 0.0), pts, 0.28)
    r = np.hypot(q[:, 0], q[:, 1])
    ring = np.abs(r - 0.86)
    star_fill = smoothstep(-0.012, 0.012, inside)
    half = np.sin(8 * np.arctan2(q[:, 1], q[:, 0])) > 0  # each point bevelled: one half lit
    star_cut = np.zeros(len(s))
    ring_m = 1 - smoothstep(0.018, 0.03, ring)
    dots = np.zeros(len(s))
    for k in range(8):
        a = k * np.pi / 4 + np.pi / 8
        c = np.array([np.cos(a), np.sin(a)]) * (1.06 if k % 2 else 1.0)
        dd = np.hypot(q[:, 0] - c[0], q[:, 1] - c[1])
        dots = np.maximum(dots, 1 - smoothstep(0.035, 0.05, dd))
    for cx in (-2.7, 2.7):  # crescents beyond the ring, horns toward the star
        d1 = np.hypot(q[:, 0] - cx, q[:, 1])
        d2 = np.hypot(q[:, 0] - cx - np.sign(cx) * 0.11, q[:, 1])
        dots = np.maximum(dots, (1 - smoothstep(0.2, 0.22, d1)) * smoothstep(0.17, 0.19, d2))
    inlay = np.clip(np.maximum.reduce([star_fill * (1 - 0.8 * star_cut), ring_m, dots]), 0, 1) * fl
    # worn: the gold rubbed through to the stone in places, its edges soft
    worn = smoothstep(0.5, 0.85, N.fbm(p * 5, 3)) * 0.6
    inlay = inlay * (1 - worn * smoothstep(0.02, 0.3, np.abs(inside)))
    gold = ramp(0.5 + 0.35 * N.fbm(p * 6, 3), [(0, "#B07A1E"), (0.5, "#E0AE40"), (1, "#FFE08A")])
    gold = np.where((half & (star_fill > 0.5) & (ring_m < 0.5))[:, None], gold * 0.78, gold)
    col = mix(col, gold, inlay)
    gemd = r / 0.11
    stone = (1 - smoothstep(0.85, 1.0, gemd)) * fl
    gcol = ramp(gemd, [(0, "#FFFFFF"), (0.4, "#FFF2B8"), (1, "#F0B848")])
    col = mix(col, gcol, stone)
    h = 0.0006 * silk + 0.0015 * inlay - 0.003 * star_cut * star_fill * fl + 0.004 * stone * (1 - gemd ** 2)
    rgh = 0.45 - 0.1 * silk - 0.2 * inlay - 0.35 * stone
    met = 0.95 * inlay * (1 - stone)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#7A62B0", dirt=0.15)
    emit = np.clip(stone * (1.1 - 0.4 * gemd) + np.exp(-r / 0.14) * 0.4 * fl, 0, 1)
    return Out(col, h, rgh, met, emit, (1.0, 0.88, 0.5), 1.4)


@recipe("voidstone")
def voidstone(s, N):
    p = s.p
    # black vesicular stone, its glassy flow bands drawn round into a
    # vortex: violet where they run thin and hot toward its eye
    ves, _ = N.specks(p, 0.035, 0.35, 0.4)
    mtx = ramp(0.5 + 0.3 * N.fbm(p * 2.2, 4), [(0, "#08060C"), (0.5, "#140E1E"), (1, "#22182E")])
    q = _q(s) + 0.1 * np.column_stack([N.fbm(p * 0.9, 3), N.fbm(p * 0.9 + 9.0, 3)])
    r, th, _, _ = _polar(q)
    swirl = th * 3 + 6.0 * np.log(np.maximum(r, 0.02) / 0.3) + 0.9 * N.fbm(p * [1.2, 0.5, 1.2], 3)
    # many thin bands, not a few broad arms: flow banding pulled round
    fine = 0.5 + 0.5 * np.cos(swirl * 4 + 1.5 * N.fbm(p * [3, 1, 3], 2))
    broad = 0.5 + 0.5 * np.cos(swirl)
    band = smoothstep(0.5, 0.95, fine) * (0.25 + 0.75 * smoothstep(0.2, 0.9, broad))
    band = band * (0.5 + 0.5 * smoothstep(-0.3, 0.4, N.fbm(p * 2.2, 3)))
    near = np.exp(-np.maximum(r - 0.25, 0) / 0.9)
    eye = 1 - smoothstep(0.16, 0.26, r)
    fl = _flat(s, 0.2, 0.7) * 0.75 + 0.25
    glass = band * smoothstep(0.18, 0.4, r) * (0.3 + 0.55 * near) * fl
    gcol = ramp(near, [(0, "#2A1250"), (0.5, "#5A22A8"), (1, "#A86AFF")])
    col = mix(mtx, gcol, np.clip(glass * 1.2, 0, 1))
    col = col * (1 - 0.55 * ves * (1 - glass))[:, None]
    col = mix(col, hexc("#020104"), eye * _flat(s))
    h = 0.002 * N.fbm(p * 14, 3) - 0.004 * ves * (1 - glass) + 0.0015 * glass - 0.004 * eye * _flat(s)
    rgh = 0.85 - 0.6 * glass - 0.75 * eye * _flat(s)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#3A2A50", dirt=0.08)
    haze = np.exp(-np.maximum(r - 0.22, 0) / 0.35) * (1 - eye) * _flat(s)
    col = mix(col, hexc("#6A30C0"), haze * 0.35)
    emit = np.clip(glass * near ** 2 * 0.9 + 0.35 * haze, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.6, 0.3, 1.0), 1.3)


@recipe("stardust")
def stardust(s, N):
    p = s.p
    # dark violet ore glittering with flakes, thickest in drifting lanes,
    # a few flakes big enough to flash like stars
    col = ramp(0.5 + 0.3 * N.fbm(p * [1.0, 2.0, 1.0], 4), [(0, "#221A4A"), (0.5, "#3A2E72"), (1, "#5A4A9A")])
    lanes = smoothstep(-0.2, 0.6, N.fbm(N.warp(p, 0.3, 0.6, 3) * [0.5, 1.0, 1.2], 4))
    col = mix(col, hexc("#5E4EA8"), lanes * 0.25)
    g1, i1 = N.specks(p, 0.012, 0.25 + 0.45 * lanes, 0.35)
    g2, i2 = N.specks(p, 0.03, 0.08 + 0.25 * lanes, 0.3)
    tw, it = _twinkles(s, N, 0.22, 0.12 + 0.25 * lanes, arm=3.5, r=0.06, seed=40)
    palette = [(0, "#FFF0C8"), (0.35, "#FFD88A"), (0.6, "#FFC0E8"), (0.8, "#C8D8FF"), (1, "#FFFFFF")]
    b1 = g1 * (0.35 + 0.65 * hash01(i1, N.seed + 3))
    col = mix(col, ramp(hash01(i1, N.seed + 4), palette), np.clip(b1, 0, 1))
    col = mix(col, ramp(hash01(i2, N.seed + 5), palette), g2)
    col = mix(col, ramp(hash01(it, N.seed + 6), palette), tw)
    spark = np.clip(b1 * 0.6 + g2 + tw, 0, 1)
    h = 0.0012 * N.fbm(p * 20, 3) + 0.0005 * spark
    rgh = 0.62 - 0.45 * spark
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#6A5AA8", dirt=0.15)
    return Out(col, h, rgh, 0.3 * spark, spark, (1.0, 0.94, 0.82), 1.1)


@recipe("nebulaore")
def nebulaore(s, N):
    p = s.p
    # dark granular rock, its ore in pods strung along a few seams: each
    # pod filled with a clouded pink-violet crystal, starred with tiny
    # flakes, its walls lined with pale comb quartz
    d1, d2, ids, _ = N.cells(p, 0.025, 1.0)
    gt = hash01(ids, N.seed)
    col = ramp(0.45 + 0.25 * N.fbm(p * 1.2, 4) + 0.2 * (gt - 0.5), [(0, "#120A1E"), (0.5, "#24163C"), (1, "#3A2A58")])
    col = mix(col, hexc("#5A4A6E"), (gt > 0.93) * 0.5)
    rot = np.array([[np.cos(0.35), 0, np.sin(0.35)], [0, 1, 0], [-np.sin(0.35), 0, np.cos(0.35)]])
    pr = N.warp(p @ rot.T, 0.12, 0.8, 3)
    seamline = smoothstep(-0.25, 0.35, N.fbm(pr * [0.15, 1.2, 1.6], 3))
    st3 = np.array([2.8, 1.0, 1.0])
    seam = np.zeros(len(s))
    inner = np.zeros(len(s))
    wall = np.zeros(len(s))
    for k, size in enumerate((0.5, 0.24)):
        c1, _, cid, cen = N.cells(pr, size, 0.75, st3)
        rel = (pr - cen) / (size * st3)
        e = np.linalg.norm(rel, axis=1) + 0.06 * N.fbm(p * (6 + 4 * k), 2)
        R = (0.18 + 0.22 * hash01(cid, N.seed + 40 + k)) * (hash01(cid, N.seed + 50 + k) < 0.25 + 0.7 * seamline)
        pod = 1 - smoothstep(R - 0.035, R, e)
        rim = (1 - smoothstep(R, R + 0.05, e)) * (1 - pod) * (R > 0)
        inner = np.maximum(inner, pod * np.clip(1 - e / np.maximum(R, 1e-3), 0, 1))
        seam = np.maximum(seam, pod)
        wall = np.maximum(wall, rim)
    wall = wall * (1 - seam)
    cloud = smoothstep(-0.3, 0.7, N.fbm(N.warp(p, 0.1, 3, 2) * 4, 4))
    ncol = ramp(cloud, [(0, "#5A1E8A"), (0.4, "#A848E0"), (0.7, "#E070E8"), (1, "#FFB0F0")])
    ncol = mix(ncol, hexc("#7A7AFF"), smoothstep(0.4, 0.9, N.fbm(p * 6 + 3.3, 3)) * 0.35)
    st, _ = N.specks(p, 0.014, 0.25, 0.3)
    ncol = mix(ncol, hexc("#FFFFFF"), st * 0.8)
    col = mix(col, ncol, seam)
    col = mix(col, hexc("#C8B8E0"), wall * 0.7)
    h = 0.0016 * N.fbm(p * 30, 3) + 0.001 * (gt - 0.5) - 0.002 * seam + 0.001 * wall
    rgh = 0.82 - 0.6 * seam - 0.2 * wall
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#4A3A68", dirt=0.12)
    emit = np.clip(seam * (0.35 + 0.65 * cloud) * (0.5 + 0.5 * inner) + st * seam, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.85, 0.45, 1.0), 1.4)


@recipe("aurorastone")
def aurorastone(s, N):
    p = s.p
    # labradorite: dark teal feldspar with fine twin lamellae, its schiller
    # hanging in folded curtains, green at the hem, violet above
    lam = np.sin(p @ np.array([0.3, 0.2, 0.93]) * 340 + 4 * N.fbm(p * 1.4, 2))
    col = ramp(0.5 + 0.3 * N.fbm(p * [0.8, 1.5, 0.8], 4) + 0.05 * lam,
               [(0, "#10222C"), (0.5, "#22404E"), (1, "#36606E")])
    q = _q(s)
    x, z = q[:, 0], q[:, 1]
    fl = 0.35 + 0.65 * _flat(s)
    cur = np.zeros(len(s))
    tone = np.zeros(len(s))
    for k, (z0, amp, H) in enumerate(((-1.15, 0.35, 1.3), (-0.05, 0.5, 1.6), (1.0, 0.3, 0.9))):
        line = z0 + amp * N.fbm(np.column_stack([x * 0.28, np.full(len(x), k * 3.7), np.full(len(x), 1.3)]), 3)
        line += 0.06 * np.sin(x * 2.3 + k) + 0.03 * N.fbm(np.column_stack([x * 3, z * 0, z * 0 + k]), 2)
        dz = z - line
        up = np.clip(dz / H, 0, 1)
        sharp = 0.02 + 0.06 * smoothstep(-0.3, 0.5, N.fbm(np.column_stack([x * 0.9, z * 0 + 7 + k, z * 0]), 2))
        hem = smoothstep(-sharp, sharp * 0.5, dz)
        rays = 0.4 + 0.6 * smoothstep(-0.4, 0.7, N.fbm(np.column_stack([x * 7, z * 0.5, np.full(len(x), k * 2.1)]), 3))
        fade = smoothstep(-0.2, 0.6, N.fbm(np.column_stack([x * 0.45, np.full(len(x), k + 0.5), z * 0.2]), 2))
        c = hem * (1 - up) ** 1.2 * rays * fade * (1.0 if k != 2 else 0.6)
        tone = np.where(c > cur, up, tone)
        cur = np.maximum(cur, c)
    cur *= fl
    acol = ramp(tone, [(0, "#8AFFC8"), (0.2, "#3AE8A8"), (0.45, "#2AB0B8"), (0.7, "#5A6AD8"), (1, "#A05AE8")])
    col = mix(col, acol, np.clip(cur * 1.1, 0, 1))
    # labradorite's other flashes, faint, in patches between
    flash = smoothstep(0.35, 0.8, N.fbm(N.warp(p, 0.3, 0.7, 3) * [1.0, 2.0, 1.0], 4)) * 0.3
    col = mix(col, hexc("#3A8AB0"), flash * (1 - cur))
    h = 0.0005 * lam + 0.0012 * N.fbm(p * 12, 3)
    rgh = 0.42 - 0.12 * cur
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#4A7A86", dirt=0.12)
    return Out(col, h, rgh, _ones(s, 0), np.clip(cur, 0, 1), (0.45, 1.0, 0.8), 1.0)


@recipe("eclipsestone")
def eclipsestone(s, N):
    p = s.p
    # a black stone holding one great orb: its dark core shelled in golden
    # sulphide, a corona of golden fibres radiating out round it
    mtx = ramp(0.5 + 0.3 * N.fbm(p * 1.6, 4), [(0, "#0C0C14"), (0.5, "#16161F"), (1, "#24242F")])
    gl, _ = N.specks(p, 0.015, 0.2, 0.3)
    mtx = mix(mtx, hexc("#5A5A6A"), gl * 0.4)
    q = _q(s)
    fl = _flat(s, 0.3, 0.8)
    r, th, _, _ = _polar(q)
    R = 0.88 + 0.015 * N.fbm(np.column_stack([np.cos(th) * 3, np.sin(th) * 3, np.full(len(th), 0.7)]), 2)
    core = 1 - smoothstep(R - 0.02, R, r)
    ring = np.exp(-((r - R) / 0.028) ** 2)
    ang = np.column_stack([np.cos(th) * 9, np.sin(th) * 9, np.full(len(th), 2.0)])
    fib = 0.35 + 0.65 * smoothstep(-0.3, 0.7, N.fbm(ang, 3) + 0.4 * N.fbm(ang * 3.5, 2))
    out = np.clip(r - R, 0, None)
    corona = np.exp(-out / (0.12 + 0.3 * fib)) * (r > R) * fib
    bead = np.exp(-(np.hypot(q[:, 0] - R * np.cos(2.3), q[:, 1] - R * np.sin(2.3)) / 0.07) ** 2)
    ccol = ramp(0.5 + 0.3 * N.fbm(p * 4, 3), [(0, "#020206"), (1, "#0C0A12")])
    col = mix(mtx, hexc("#6A4A1A"), corona * fl * 0.5)
    col = mix(col, hexc("#E8B850"), corona * fl * 0.45 * fib)
    col = mix(col, ccol, core * fl)
    col = mix(col, hexc("#FFE6A0"), np.clip(ring + bead, 0, 1) * fl)
    h = 0.001 * N.fbm(p * 25, 3) + 0.0012 * ring * fl - 0.001 * core * fl
    rgh = 0.7 - 0.55 * core * fl - 0.3 * ring * fl + 0.1 * corona * fl
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#3A3A48", dirt=0.08)
    emit = np.clip(ring * 1.2 + bead + corona * 0.55, 0, 1) * fl
    return Out(col, h, rgh, 0.4 * ring * fl, emit, (1.0, 0.8, 0.38), 1.5)


@recipe("constellation")
def constellation(s, N):
    p = s.p
    # sodalite: navy, mottled with pale calcite; bright crystals strung
    # into figures along hair-thin quartz veinlets, fainter crystals
    # strewn between
    col = ramp(0.5 + 0.3 * N.fbm(p * [0.9, 1.5, 0.9], 4), [(0, "#0E1838"), (0.5, "#1A2A5A"), (1, "#2C4080")])
    calc = smoothstep(0.55, 0.9, N.fbm(N.warp(p, 0.15, 1.5, 3) * 1.6, 4))
    col = mix(col, hexc("#7A86B0"), calc * 0.35)
    rng = np.random.default_rng(N.seed + 3)
    stars, segs = [], []
    for cx, cz in ((-3.0, 0.5), (-1.6, -0.9), (-0.3, 0.55), (1.0, -0.6), (2.3, 0.7), (3.2, -0.7), (-2.9, -1.1),
                   (0.6, 1.25)):
        n = int(rng.integers(4, 8))
        pts = [np.array([cx, cz])]
        for _ in range(n - 1):
            base = pts[int(rng.integers(len(pts)))]
            a = rng.uniform(0, TAU)
            c = base + rng.uniform(0.35, 0.7) * np.array([np.cos(a), np.sin(a) * 0.8])
            c[1] = np.clip(c[1], -1.45, 1.45)
            segs.append((base, c, 0.012, 1.0))
            pts.append(c)
        stars += [(c, rng.uniform(0.4, 1.0)) for c in pts]
    q = _q(s)
    fl = _flat(s, 0.5, 0.85)
    rel, _ = _segments_field(q + 0.012 * np.column_stack([N.fbm(p * 8, 2), N.fbm(p * 8 + 5, 2)]), segs)
    vein = np.exp(-rel ** 2) * fl * (0.55 + 0.45 * smoothstep(-0.4, 0.4, N.fbm(p * 4, 2)))
    sc = np.array([c for c, _ in stars])
    sb = np.array([b for _, b in stars])
    d, i = cKDTree(sc).query(q, workers=-1)
    b = sb[i]
    loc = q - sc[i]
    r0 = 0.03 + 0.04 * b
    core = np.exp(-(d / r0) ** 2)
    arms = (np.exp(-np.abs(loc[:, 0]) / (0.2 * r0)) * np.exp(-np.abs(loc[:, 1]) / (r0 * 3.5 * b))
            + np.exp(-np.abs(loc[:, 1]) / (0.2 * r0)) * np.exp(-np.abs(loc[:, 0]) / (r0 * 3.5 * b)))
    star = np.clip(core + 0.8 * arms * b, 0, 1) * fl
    faint, _ = _twinkles(s, N, 0.16, 0.3, arm=2.0, r=0.05, seed=60)
    faint = faint * 0.6
    col = mix(col, hexc("#A8B8E8"), vein * 0.7)
    col = mix(col, hexc("#F4F8FF"), np.clip(star + faint, 0, 1))
    h = 0.0012 * N.fbm(p * 20, 3) - 0.0008 * vein + 0.0008 * star
    rgh = 0.55 - 0.1 * calc - 0.3 * star
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#3A4A80", dirt=0.12)
    emit = np.clip(star * (0.6 + 0.4 * b) + 0.3 * vein + 0.6 * faint, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.85, 0.92, 1.0), 1.2)


@recipe("planetarycore")
def planetarycore(s, N):
    p = s.p
    # molten rock in swirling bands, a banded orb in it with a ring of
    # gold crystal round it, the hottest bands still glowing
    q3 = N.warp(p, 0.18, 0.6, 4)
    phase = p[:, 2] * 3.0 + 1.1 * N.fbm(q3 * [0.35, 0.8, 0.5], 4) + 0.25 * N.fbm(q3 * [1.5, 3, 4], 2)
    band = 0.5 + 0.5 * np.sin(phase * 3)
    col = ramp(0.25 + 0.6 * band + 0.1 * N.fbm(p * 6, 2),
               [(0, "#3A0E06"), (0.3, "#8A2610"), (0.55, "#C84A2A"), (0.8, "#F08A3A"), (1, "#FFC870")])
    hotb = smoothstep(0.75, 0.98, band) * smoothstep(-0.2, 0.5, N.fbm(p * 0.8, 3))
    q = _q(s)
    fl = _flat(s, 0.4, 0.85)
    c = (0.35, 0.1)
    tilt = np.radians(-18)
    r, th, u, v = _polar(q, c, tilt)
    Rp = 0.92
    orb = (1 - smoothstep(Rp - 0.02, Rp, r)) * fl
    lat = v / Rp
    obands = 0.5 + 0.5 * np.sin(lat * 11 + 0.6 * N.fbm(p * [3, 1, 6], 3))
    ocol = ramp(0.2 + 0.6 * obands, [(0, "#6A2A14"), (0.4, "#C86A30"), (0.7, "#F0B070"), (1, "#FFE8C0")])
    limb = smoothstep(0.6, 1.0, r / Rp)
    ocol = mix(ocol, hexc("#5A1A0A"), limb * 0.5)
    # the ring: an ellipse round the orb, its far side behind it
    e = np.hypot(u, v / 0.3)
    ringm = smoothstep(1.28, 1.32, e) * (1 - smoothstep(1.62, 1.66, e))
    gap = np.exp(-((e - 1.5) / 0.012) ** 2)
    ringm = ringm * (1 - 0.8 * gap) * (1 - orb * (v < 0)) * fl
    rcol = ramp(np.clip((e - 1.3) / 0.35, 0, 1), [(0, "#FFE8A0"), (0.5, "#F8C060"), (1, "#E09A40")])
    col = mix(col, ocol, orb * (1 - ringm))
    col = mix(col, rcol, ringm)
    halo = np.exp(-np.maximum(r - Rp, 0) / 0.12) * (1 - orb) * fl
    col = mix(col, hexc("#FFB040"), halo * 0.25)
    h = 0.0012 * band + 0.0012 * N.fbm(p * 20, 2) + 0.002 * orb + 0.0015 * ringm
    rgh = 0.55 - 0.25 * hotb - 0.2 * ringm
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#E07A40", dirt=0.08)
    emit = np.clip(hotb * 0.8 * (1 - orb) + orb * 0.3 * obands + ringm * 0.5 + halo * 0.3, 0, 1)
    return Out(col, h, rgh, 0.3 * ringm, emit, (1.0, 0.55, 0.2), 1.4)


@recipe("genesis")
def genesis(s, N):
    p = s.p
    # pale gold marble, and in it a great sectioned shell: its spiral wall
    # and chamber walls golden, the chambers grown full of clear calcite
    # that holds the light, brightest at the coil's heart
    q3 = N.warp(p, 0.4, 0.6, 5)
    vein = 1 - smoothstep(0.0, 0.05, np.abs(N.perlin(q3 * [0.5, 1.0, 1.0])))
    vein *= smoothstep(-0.3, 0.5, N.fbm(p * 1.1, 2))
    col = ramp(0.5 + 0.3 * N.fbm(p * 0.9, 4), [(0, "#C8A46A"), (0.5, "#E8C88A"), (1, "#F8E6BE")])
    col = mix(col, hexc("#FFF6E0"), vein * 0.55)
    q = _q(s)
    fl = _flat(s, 0.4, 0.85)
    r, th, _, _ = _polar(q, (0.3, 0.0), 0.3)
    b = 0.17
    r0 = 0.05
    whorl = np.log(np.maximum(r, 1e-4) / r0) / (TAU * b) - th / TAU
    k = np.floor(whorl)
    frac = whorl - k
    inside = (whorl < 3.0) * (r > 0.02)
    wall = np.exp(-(np.minimum(frac, 1 - frac) / 0.04) ** 2)
    # chamber walls: curved septa every so often round the coil
    turn = (th / TAU + k) * 13
    sep_f = turn + 0.6 * frac ** 1.5
    sep = np.exp(-((sep_f - np.round(sep_f)) / 0.06) ** 2) * (1 - wall) * 0.85
    shell = inside * fl
    depth = np.clip(1 - whorl / 3.0, 0, 1)
    fill = shell * (1 - np.maximum(wall, sep))
    ccol = ramp(depth * 0.8 + 0.2 * smoothstep(0.2, 0.8, frac),
                [(0, "#F0D8A8"), (0.5, "#FFF0D0"), (1, "#FFFFFF")])
    col = mix(col, ccol, fill * 0.9)
    wcol = ramp(0.5 + 0.3 * N.fbm(p * 8, 2), [(0, "#9A6A20"), (1, "#D8A040")])
    col = mix(col, wcol, shell * np.maximum(wall, sep))
    outer = (1 - smoothstep(0.0, 0.08, np.abs(whorl - 3.0))) * fl * (r > 0.3)
    col = mix(col, wcol, outer * 0.8)
    h = -0.0006 * vein + shell * (0.0015 * np.maximum(wall, sep) - 0.0008 * fill) + 0.0012 * outer
    rgh = 0.22 + 0.06 * vein - 0.1 * fill + 0.15 * shell * np.maximum(wall, sep)
    met = 0.6 * shell * np.maximum(wall, sep) + 0.6 * outer
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#FFF4DC", chip=0.05, reach=0.05, dirt=0.1)
    emit = np.clip(fill * (0.25 + 0.75 * depth ** 1.5) + np.exp(-r / 0.15) * fl * 0.6, 0, 1)
    return Out(col, h, rgh, met, emit, (1.0, 0.94, 0.78), 1.1)


@recipe("astralstone")
def astralstone(s, N):
    p = s.p
    # deep blue stone with a lilac haze through it and a scatter of bright
    # flakes; in it a pale world in its own haze, two small moons by it
    col = ramp(0.5 + 0.3 * N.fbm(p * [0.8, 1.6, 0.8], 4), [(0, "#1A1E54"), (0.5, "#2C3078"), (1, "#464CA0")])
    haze = smoothstep(0.1, 0.8, N.fbm(N.warp(p, 0.35, 0.5, 3) * 0.9, 5))
    col = mix(col, hexc("#7A6AC8"), haze * 0.35)
    fl_, _ = N.specks(p, 0.016, 0.18, 0.3)
    col = mix(col, hexc("#C8C0FF"), fl_ * 0.6)
    tw, _ = _twinkles(s, N, 0.3, 0.16, arm=3.5, r=0.06, seed=50)
    q = _q(s)
    fl = _flat(s, 0.4, 0.85)
    c = (-0.15, 0.05)
    tilt = np.radians(24)
    r, th, u, v = _polar(q, c, tilt)
    Rp = 0.5
    orb = (1 - smoothstep(Rp - 0.015, Rp, r)) * fl
    shade = smoothstep(-0.9, 0.9, (u * 0.6 - v * 0.8) / Rp)
    ocol = ramp(0.35 + 0.5 * shade + 0.15 * N.fbm(p * [2, 1, 8], 2), [(0, "#6A5AB0"), (0.5, "#B0A0F0"), (1, "#E8E0FF")])
    tw = tw * (1 - orb)
    halo = np.exp(-np.maximum(r - Rp, 0) / 0.09) * (r > Rp - 0.01) * fl
    limb = smoothstep(0.6, 1.0, r / Rp) * orb
    moons = np.zeros(len(s))
    mshade = np.zeros(len(s))
    for (mx, mz, mr) in ((0.85, -0.42, 0.075), (-0.95, 0.55, 0.05)):
        d = q - np.array([c[0] + mx, c[1] + mz])
        rr = np.hypot(d[:, 0], d[:, 1])
        on = (1 - smoothstep(mr - 0.008, mr, rr)) * fl
        moons = np.maximum(moons, on)
        mshade = np.where(on > 0, smoothstep(-1.0, 1.0, (d[:, 0] * 0.6 - d[:, 1] * 0.8) / mr), mshade)
    col = mix(col, hexc("#9A8AE8"), halo * 0.45)
    col = mix(col, ocol, orb)
    col = mix(col, hexc("#D8D0FF"), limb * 0.35)
    col = mix(col, ramp(mshade, [(0, "#4A4A80"), (1, "#E0DCF0")]), moons)
    col = mix(col, hexc("#FFFFFF"), tw)
    h = 0.0012 * N.fbm(p * 18, 3) + 0.0015 * orb + 0.001 * moons
    rgh = 0.58 - 0.25 * orb - 0.2 * moons - 0.3 * tw
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#5A5EB0", dirt=0.12)
    emit = np.clip(orb * (0.3 + 0.5 * shade) + halo * 0.4 + moons * mshade * 0.5 + tw + fl_ * 0.4, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.82, 0.76, 1.0), 1.0)


# =================================================================== crystals


@recipe("sunstone")
def sunstone(s, N):
    p = s.p
    # orange feldspar glittering with copper platelets (aventurescence),
    # and at its heart a spray of golden needles radiating from a core
    col, h, rgh = gem(s, N, [(0, "#B0400C"), (0.45, "#E2701C"), (0.75, "#F8A83A"), (1, "#FFD27A")],
                      cloud=0.35, grain=0.45, zoning=0.08)
    pl, pid = N.specks(p, 0.016, 0.3, 0.35, stretch=(1.0, 0.35, 1.0))
    col = mix(col, ramp(hash01(pid, N.seed + 1), [(0, "#C83A10"), (0.6, "#FF7A30"), (1, "#FFD8A0")]), pl * 0.85)
    q = _q(s)
    fl = _flat(s)
    rng = np.random.default_rng(N.seed + 7)
    rays = []
    for k in range(28):
        a = k * TAU / 28 + rng.uniform(-0.05, 0.05)
        long = k % 2 == 0
        rays.append((a, rng.uniform(1.15, 1.65) if long else rng.uniform(0.55, 0.9), 0.045 if long else 0.03))
    needles = _rays(q, (0.0, 0.0), rays) * fl
    r = np.hypot(q[:, 0], q[:, 1])
    ring = np.exp(-((r - 0.42) / 0.025) ** 2) * fl * 0.6
    core = np.exp(-(r / 0.24) ** 2) * fl
    glow = np.exp(-r / 0.7) * fl
    col = mix(col, hexc("#FFB050"), glow * 0.4)
    col = mix(col, hexc("#FFE8A0"), np.clip(needles * (1 - 0.4 * smoothstep(0.3, 1.5, r)) + ring, 0, 1))
    col = mix(col, hexc("#FFFBE8"), core)
    h = h + 0.0004 * pl
    rgh = rgh + 0.08 * pl
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFE8C8")
    emit = np.clip(core + needles * np.exp(-r / 1.0) + ring + 0.35 * glow + 0.3 * pl, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (1.0, 0.72, 0.3), 1.5)


@recipe("moonstone")
def moonstone(s, N):
    p = s.p
    # milky orthoclase in fine lamellae; the blue sheen gathered in a
    # crescent, softer billows of it drifting elsewhere
    col, h, rgh = gem(s, N, [(0, "#A8B0D4"), (0.5, "#D0D6F2"), (1, "#F4F6FF")], cloud=0.7, grain=0.7)
    lam = np.sin(p @ np.array([0.15, 0.95, 0.25]) * 120 + 3 * N.fbm(p * 2, 2))
    col *= (1 + 0.01 * lam)[:, None]
    q3 = N.warp(p, 0.3, 0.7, 4)
    billow = smoothstep(0.25, 0.85, N.fbm(q3 * [0.9, 1.4, 1.2], 5))
    col = mix(col, hexc("#9AB8FF"), billow * 0.3)
    q = _q(s)
    fl = _flat(s)
    dA = np.hypot(q[:, 0], q[:, 1])
    dB = np.hypot(q[:, 0] - 0.42, q[:, 1] + 0.26)
    wob = 0.03 * N.fbm(p * 3, 2)
    cres = (1 - smoothstep(1.0, 1.06, dA + wob)) * smoothstep(0.9, 1.0, dB - wob) * fl
    lit = np.clip((dB - 0.9) / 0.6, 0, 1)
    halo = np.exp(-np.maximum(dA - 1.0, 0) / 0.18) * smoothstep(0.7, 1.2, dB) * fl
    ccol = ramp(lit, [(0, "#B8D0FF"), (0.5, "#D8E6FF"), (1, "#F8FBFF")])
    col = mix(col, hexc("#A8C4FF"), halo * 0.45)
    col = mix(col, ccol, cres * 0.92)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    emit = np.clip(cres * (0.55 + 0.45 * lit) + halo * 0.4 + billow * 0.18, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.72, 0.84, 1.0), 0.9)


@recipe("starlite")
def starlite(s, N):
    p = s.p
    # periwinkle crystal grown round a bright star of light, a phantom of
    # an earlier crystal ringing it, smaller stars and glints about
    col, h, rgh = gem(s, N, [(0, "#3A3A84"), (0.45, "#5A5AA8"), (0.8, "#8888D0"), (1, "#C4C4F0")],
                      cloud=0.35, grain=0.5, zoning=0.15)
    q = _q(s)
    fl = _flat(s)
    rays = [(k * np.pi / 2, (1.0, 0.7)[k % 2], 0.06) for k in range(4)]
    rays += [(k * np.pi / 2 + np.pi / 4, 0.3, 0.03) for k in range(4)]
    star = _rays(q, (0.0, 0.0), rays) * fl
    r, th, u, v = _polar(q, (0.0, 0.0), np.radians(-16), 0.42)
    phantom = np.exp(-((r - 1.35) / 0.03) ** 2) * fl
    phantom *= 0.45 + 0.55 * smoothstep(-0.5, 0.5, N.fbm(np.column_stack([np.cos(th) * 2, np.sin(th) * 2, th * 0 + 4.0]), 2))
    small = np.zeros(len(s))
    for cx, cz, L in ((1.15, -0.75, 0.32), (-1.25, 0.7, 0.26), (2.4, 0.5, 0.2), (-2.6, -0.55, 0.22), (0.6, 1.0, 0.14)):
        small = np.maximum(small, _rays(q, (cx, cz), [(k * np.pi / 2, L, 0.035) for k in range(4)]))
    small *= fl
    glints, _ = _twinkles(s, N, 0.12, 0.2, arm=2.5, r=0.06, seed=70)
    rr = np.hypot(q[:, 0], q[:, 1])
    core = np.exp(-(rr / 0.1) ** 2) * fl
    halo = np.exp(-rr / 0.5) * fl
    col = mix(col, hexc("#9A9AE8"), halo * 0.4)
    col = mix(col, hexc("#E8E4FF"), phantom * 0.55)
    col = mix(col, hexc("#FFF8C8"), np.clip(star + small + core + glints * 0.8, 0, 1))
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#EEEEFF")
    emit = np.clip(star + small + core + 0.3 * halo + 0.25 * phantom + glints * 0.7, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (1.0, 0.96, 0.8), 1.2)


@recipe("cometcrystal")
def cometcrystal(s, N):
    p = s.p
    # clear blue crystal with comet inclusions: a bright crystal grain and
    # the trail of fine bubbles streaming from it, all one way; one large
    col, h, rgh = gem(s, N, [(0, "#1C4896"), (0.45, "#3A78D0"), (0.75, "#5A9AE8"), (1, "#B8E2FF")],
                      cloud=0.3, grain=0.5)
    q = _q(s)
    fl = _flat(s, 0.3, 0.8)
    dirn = np.array([np.cos(np.radians(-14)), np.sin(np.radians(-14))])
    side = np.array([-dirn[1], dirn[0]])
    head = np.zeros(len(s))
    tail = np.zeros(len(s))
    for (hx, hz), R, L in (((-1.9, -0.45), 0.2, 5.2), ((1.3, 0.95), 0.07, 1.6), ((0.4, -1.2), 0.05, 1.1),
                           ((-3.2, 0.85), 0.06, 1.3), ((2.6, -0.4), 0.05, 1.0)):
        d = q - np.array([hx, hz])
        t = d @ dirn
        w = d @ side
        hd = np.exp(-(np.hypot(t, w) / R) ** 2)
        width = R * (0.8 + 3.2 * np.clip(t / L, 0, 1) ** 0.8)
        tl = np.where(t > 0, np.exp(-(w / width) ** 2) * np.exp(-t / (0.45 * L)), 0.0)
        head = np.maximum(head, hd)
        tail = np.maximum(tail, tl * (0.4 + 0.6 * smoothstep(0.0, R * 2, t)))
    # the trail is fine bubbles, strung out along it
    rot = np.array([[dirn[0], 0, dirn[1]], [0, 1, 0], [-dirn[1], 0, dirn[0]]])
    bub, _ = N.specks(p @ rot.T, 0.02, 0.5, 0.35, stretch=(4.0, 1.0, 1.0))
    streak = smoothstep(-0.2, 0.6, N.fbm((p @ rot.T) * [0.5, 6, 6], 3))
    trail = tail * (0.35 + 0.4 * streak + 0.5 * bub) * fl
    head = head * fl
    col = mix(col, hexc("#A8E0FF"), np.clip(trail * 0.9, 0, 1))
    col = mix(col, hexc("#F4FCFF"), np.clip(head + bub * tail * fl * 0.5, 0, 1))
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#E8F6FF")
    emit = np.clip(head * 1.2 + trail * 0.8, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.7, 0.92, 1.0), 1.4)


@recipe("nebulacrystal")
def nebulacrystal(s, N):
    p = s.p
    # violet crystal grown in grains, each catching the light its own way;
    # pink veils of nebula drifting through them, a few stars caught in it
    q = N.warp(p, 0.03, 3.0, 2)
    d1, d2, ids, cen = N.cells(q, 0.32, 0.95)
    gt = hash01(ids, N.seed)
    rel = q - cen
    ang = np.arctan2(rel[:, 2], rel[:, 0]) + gt * TAU
    facet = np.floor((ang / TAU % 1.0) * 5)
    ft = hash01(ids * 7 + facet.astype(np.int64), N.seed + 1)
    col = ramp(0.3 + 0.3 * gt + 0.2 * ft + 0.15 * N.fbm(p * 1.2, 3),
               [(0, "#2E1460"), (0.45, "#5A30A0"), (0.75, "#7A48C0"), (1, "#A880E0")])
    border = 1 - smoothstep(0.0, 0.03, d2 - d1)
    col = mix(col, hexc("#B090E0"), border * 0.12 * smoothstep(-0.3, 0.5, N.fbm(p * 3, 2)))
    w = N.warp(p, 0.4, 0.5, 4)
    veil = smoothstep(0.55, 0.95, N.ridged(w * [0.7, 1.2, 1.0], 4)) * smoothstep(-0.3, 0.4, N.fbm(p * 0.6, 3))
    gas = smoothstep(0.1, 0.8, N.fbm(w * 1.3, 4))
    col = mix(col, hexc("#D860C8"), gas * 0.35)
    col = mix(col, ramp(N.fbm(p * 2, 2) * 0.5 + 0.5, [(0, "#FF70D8"), (1, "#FFB8F0")]), veil * 0.8)
    col = mix(col, hexc("#7A9AFF"), smoothstep(0.4, 0.9, N.fbm(w * 2.2 + 7, 3)) * 0.2)
    st, sid = N.specks(p, 0.04, 0.07, 0.25)
    big, _ = _twinkles(s, N, 0.4, 0.12, arm=3.0, r=0.05, seed=80)
    stars = np.clip(st * (0.5 + 0.5 * hash01(sid, N.seed + 3)) + big, 0, 1)
    col = mix(col, hexc("#FFFFFF"), stars)
    h = 0.012 * (1 - d1) * 0.4 - 0.002 * border
    rgh = 0.06 + 0.06 * ft
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#F0E0FF")
    emit = np.clip(veil * 0.8 + gas * 0.25 + stars, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (1.0, 0.55, 0.95), 1.1)


@recipe("galaxycrystal")
def galaxycrystal(s, N):
    p = s.p
    # deep violet crystal holding a spiral galaxy seen aslant: a bright
    # core, two arms wound round it with dark dust on their inner edges,
    # pink knots along them, stars all about
    col, h, rgh = gem(s, N, [(0, "#140C40"), (0.5, "#2C2070"), (0.8, "#3A2A8A"), (1, "#5A48B0")],
                      cloud=0.2, grain=0.45)
    q = _q(s) + 0.05 * np.column_stack([N.fbm(p * 1.5, 2), N.fbm(p * 1.5 + 3, 2)])
    fl = _flat(s)
    r, th, u, v = _polar(q, (0.0, 0.0), np.radians(20), 0.5)
    lr = np.log(np.maximum(r, 0.03) / 0.18)
    arm_phase = 2 * th - 2.0 * lr + 0.6 * N.fbm(p * [1.2, 1, 1.2], 2)
    arm = (0.5 + 0.5 * np.cos(arm_phase)) ** 3
    dust = (0.5 + 0.5 * np.cos(arm_phase - 0.9)) ** 6
    disc = np.exp(-r / 1.15) * smoothstep(3.2, 1.6, r)
    core = np.exp(-(r / 0.24) ** 2)
    bulge = np.exp(-(r / 0.6) ** 2)
    knots, _ = N.specks(p, 0.06, 0.35, 0.3)
    arms = arm * disc * (0.7 + 0.3 * smoothstep(-0.4, 0.6, N.fbm(p * 3, 3)))
    gal = np.clip(arms * 1.6 + bulge * 0.6 - dust * disc * 0.5, 0, 1) * fl
    gcol = ramp(np.clip(bulge + 0.3 * arm, 0, 1), [(0, "#7A5AD8"), (0.45, "#C090F0"), (0.8, "#F0C8FF"), (1, "#FFF4FF")])
    col = mix(col, hexc("#0A0620"), np.clip(dust * disc * 0.6, 0, 1) * fl)
    col = mix(col, gcol, gal)
    col = mix(col, hexc("#FF8AD8"), knots * arms * fl * 0.8)
    col = mix(col, hexc("#FFFFFF"), core * fl)
    st, _ = N.specks(p, 0.035, 0.08, 0.25)
    tw, _ = _twinkles(s, N, 0.45, 0.1, arm=3.0, r=0.05, seed=90)
    stars = np.clip(st + tw, 0, 1)
    col = mix(col, hexc("#F0E8FF"), stars)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#D8C8FF")
    emit = np.clip(gal * 0.9 + core * fl + knots * arms * fl * 0.6 + stars, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.95, 0.78, 1.0), 1.3)


@recipe("blackhole")
def blackhole(s, N):
    p = s.p
    # black glass, hardly a star in it; at its middle a hole blacker than
    # the glass, ringed tight with light, its disc of violet fire wound in
    # toward it and bent up over the top behind
    col, h, rgh = gem(s, N, [(0, "#040308"), (0.6, "#0C0818"), (1, "#1E1434")], cloud=0.1, grain=0.6)
    st, _ = N.specks(p, 0.05, 0.05, 0.2)
    q = _q(s)
    fl = _flat(s)
    r, th, u, v = _polar(q, (0.0, 0.0), np.radians(-12))
    Rh = 0.42
    hole = (1 - smoothstep(Rh - 0.015, Rh, r)) * fl
    photon = np.exp(-((r - Rh - 0.02) / 0.022) ** 2) * fl
    e = np.hypot(u, v / 0.3)
    ea = np.arctan2(v / 0.3, u)
    spiral = 0.5 + 0.5 * np.cos(ea * 2 + 7 * np.log(np.maximum(e, 0.1)) + 0.8 * N.fbm(p * [2, 1, 2], 3))
    discm = smoothstep(0.5, 0.62, e) * (1 - smoothstep(1.4, 2.1, e))
    heat = np.clip(1.3 - (e - 0.55) / 1.1, 0, 1)
    doppler = 0.65 + 0.35 * np.cos(ea - 0.4)
    accr = discm * (0.45 + 0.55 * spiral) * heat * doppler
    accr = accr * (1 - hole * (v < 0))  # the far side is behind the hole
    lens = np.exp(-((r - Rh - 0.12) / 0.06) ** 2) * smoothstep(0.0, -0.3, v / max(Rh, 1e-3)) * 0.7
    glow = np.clip(accr + lens, 0, 1) * fl
    dcol = ramp(np.clip(heat * (0.6 + 0.4 * spiral), 0, 1),
                [(0, "#2A0A4A"), (0.35, "#7A2AC8"), (0.7, "#C86AFF"), (1, "#F4E0FF")])
    col = mix(col, hexc("#C8B0FF"), st * 0.5)
    col = mix(col, dcol, glow)
    col = mix(col, hexc("#000000"), hole * (1 - glow))
    col = mix(col, hexc("#F8F0FF"), photon)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#2A1E3A")
    rgh = rgh * (1 - 0.6 * hole)
    emit = np.clip(glow * 1.1 + photon + st * 0.4, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.78, 0.45, 1.0), 1.7)


@recipe("antimatter")
def antimatter(s, N):
    p = s.p
    # pale lilac crystal, milky round a core of magenta fire whose
    # tendrils wander out through it, now and then forking
    col, h, rgh = gem(s, N, [(0, "#B4A4DA"), (0.5, "#E4DCFA"), (1, "#FFFFFF")], cloud=0.55, grain=0.6)
    rng = np.random.default_rng(N.seed + 5)
    segs = []
    starts = np.linspace(0, TAU, 15)[:-1] + rng.uniform(-0.15, 0.15, 14)
    todo = [(np.zeros(2), a, 0.045, 42, 1.0) for a in starts]
    while todo:
        pt, ang, w, steps, k = todo.pop()
        turn = 0.0
        for _ in range(steps):
            turn = 0.85 * turn + rng.normal(0, 0.07)
            ang += turn
            nxt = pt + 0.06 * np.array([np.cos(ang), np.sin(ang) * 0.8])
            segs.append((pt, nxt, w, k))
            pt = nxt
            w *= 0.975
            k *= 0.972
            if rng.random() < 0.05 and w > 0.022:
                todo.append((pt, ang + rng.choice([-1, 1]) * rng.uniform(0.5, 0.9), w * 0.7, int(steps * 0.4), k * 0.85))
            if abs(pt[1]) > 1.6 or abs(pt[0]) > 3.9:
                break
    q = _q(s)
    fl = _flat(s, 0.3, 0.8)
    rel, k = _segments_field(q, segs)
    thread = np.exp(-(rel / 0.5) ** 2) * k
    halo = np.exp(-rel / 2.5) * k * 0.45
    rr = np.hypot(q[:, 0], q[:, 1])
    core = np.exp(-(rr / 0.22) ** 2)
    bloom = np.exp(-rr / 0.5)
    fire = np.clip(thread + halo + core + 0.45 * bloom, 0, 1) * fl
    col = mix(col, hexc("#F0A0F8"), np.clip(halo + 0.5 * bloom, 0, 1) * fl * 0.7)
    col = mix(col, hexc("#FF30E0"), np.clip(thread * 1.3, 0, 1) * fl)
    col = mix(col, hexc("#FFF0FF"), np.clip(core + thread * smoothstep(0.7, 1.0, k), 0, 1) * fl)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0), fire, (1.0, 0.4, 1.0), 1.6)


@recipe("supernova")
def supernova(s, N):
    p = s.p
    # orange-red crystal round a white-hot core; a ragged shell of bright
    # filaments thrown out round it, fibres of fire streaming between
    col, h, rgh = gem(s, N, [(0, "#7A1408"), (0.4, "#C83A14"), (0.7, "#F06A28"), (1, "#FFA860")],
                      cloud=0.3, grain=0.4)
    q = _q(s)
    fl = _flat(s, 0.3, 0.8)
    r, th, _, _ = _polar(q, (-0.1, 0.05))
    ang = np.column_stack([np.cos(th) * 2.5, np.sin(th) * 2.5, np.full(len(th), 1.0)])
    R = 1.2 * (1 + 0.14 * N.fbm(ang, 3))
    fil = N.ridged(N.warp(p, 0.08, 2.0, 2) * 3.2, 3)
    shell = np.exp(-((r - R) / (0.16 + 0.08 * N.fbm(ang * 2, 2))) ** 2) * (0.35 + 0.65 * smoothstep(0.6, 0.95, fil))
    fib = smoothstep(0.2, 0.9, N.fbm(np.column_stack([np.cos(th) * 14, np.sin(th) * 14, r * 0.8]), 3))
    streams = fib * np.exp(-r / 0.7) * (r < R)
    core = np.exp(-(r / 0.22) ** 2)
    bloom = np.exp(-r / 0.45)
    fire = np.clip(core + 0.7 * bloom + streams + shell, 0, 1) * fl
    fcol = ramp(np.clip(core + 0.8 * bloom + 0.3 * streams, 0, 1),
                [(0, "#E04A1A"), (0.3, "#FF8A3A"), (0.6, "#FFC860"), (0.85, "#FFE8A8"), (1, "#FFFFF0")])
    col = mix(col, fcol, np.clip(fire * 1.1, 0, 1))
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFD8B8")
    return Out(col, h, rgh, _ones(s, 0), np.clip(fire * 1.15, 0, 1), (1.0, 0.6, 0.25), 1.9)


@recipe("aetherium")
def aetherium(s, N):
    p = s.p
    # pearly white crystal grown in phantoms: each earlier crystal left a
    # milky skin on its faces, ghosted inside the next, the haze thicker
    # toward the pale core, which still glows
    col, h, rgh = gem(s, N, [(0, "#AEBAD2"), (0.5, "#D2DCF0"), (1, "#F2F6FF")], cloud=0.45, grain=0.6)
    pearl = N.fbm(N.warp(p, 0.2, 0.8, 3) * 0.7, 3)
    col = mix(col, hue(0.55 + 0.35 * pearl), 0.06 + 0.06 * smoothstep(0.2, 0.8, pearl))
    q = _q(s)
    fl = _flat(s, 0.3, 0.8)
    skin = np.zeros(len(s))
    haze = np.zeros(len(s))
    for k, R in enumerate((0.45, 0.85, 1.3, 1.8)):
        off = np.array([0.06 * k, -0.04 * k])
        a = np.radians(8 + 3 * k)
        d = q - off
        u = d[:, 0] * np.cos(a) + d[:, 1] * np.sin(a)
        v = -d[:, 0] * np.sin(a) + d[:, 1] * np.cos(a)
        hx = np.maximum(np.abs(v) * 0.866 + np.abs(u / 1.7) * 0.5, np.abs(u / 1.7))
        hx = hx + 0.05 * N.fbm(p * 1.5 + k, 3)
        patchy = 0.3 + 0.7 * smoothstep(-0.5, 0.4, N.fbm(p * 1.3 + k * 3, 3))
        skin = np.maximum(skin, np.exp(-((hx - R) / 0.07) ** 2) * patchy
                          * smoothstep(R + 0.12, R - 0.02, hx) * (1.0 - 0.12 * k))
        haze = haze + smoothstep(R + 0.06, R - 0.1, hx) * 0.18
    skin *= fl
    haze *= fl
    rr = np.hypot(q[:, 0] / 1.4, q[:, 1])
    core = np.exp(-(rr / 0.15) ** 2) * fl
    glow = np.exp(-rr / 0.35) * fl
    col = mix(col, hexc("#EEF4FF"), np.clip(haze, 0, 0.6))
    col = mix(col, hexc("#FFFFFF"), skin * 0.75)
    col = mix(col, hexc("#D0F0FF"), glow * 0.5)
    col = mix(col, hexc("#F4FFFF"), core)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    rgh = rgh + 0.08 * skin
    emit = np.clip(core + 0.45 * glow + 0.12 * skin * haze, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.78, 0.96, 1.0), 1.0)


@recipe("realityshard")
def realityshard(s, N):
    p = s.p
    # blue crystal with a few flat healed fractures inside; each fracture
    # throws back a thin-film flash, and the piece it parts off holds a
    # faint light of its own, a dawn, a sea, a dusk, as if from elsewhere
    col, h, rgh = gem(s, N, [(0, "#163E98"), (0.45, "#2C66C8"), (0.75, "#4482E0"), (1, "#A8D0FF")],
                      cloud=0.3, grain=0.5)
    rng = np.random.default_rng(N.seed + 9)
    code = np.zeros(len(s), np.int64)
    dmin = np.full(len(s), 9.0)
    edge = np.zeros(len(s))
    for i in range(8):
        a = rng.uniform(0, np.pi)
        n = np.array([np.cos(a), rng.uniform(-0.6, 0.6), np.sin(a)])
        n /= np.linalg.norm(n)
        c = np.array([rng.uniform(-3.2, 3.2), rng.uniform(-0.2, 0.2), rng.uniform(-1.0, 1.0)])
        d = (p - c) @ n
        reach = np.linalg.norm((p - c) - np.outer(d, n), axis=1)
        Rd = rng.uniform(0.8, 1.6) * (1 + 0.3 * N.fbm(p * 0.9 + i, 3))
        on = smoothstep(Rd, Rd - 0.35, reach)
        code |= ((d > 0) & (on > 0.5)).astype(np.int64) << i
        dm = np.abs(d) / np.maximum(on, 1e-3)
        dmin = np.minimum(dmin, dm)
    t = hash01(code, N.seed)
    pal = [(0, "#70C8FF"), (0.2, "#58E0C8"), (0.4, "#A890FF"), (0.6, "#FFD8A8"), (0.8, "#FFA0CC"), (1, "#D8F0FF")]
    tint = ramp(t, pal)
    ga = hash01(code, N.seed + 1) * TAU
    grad = smoothstep(0.0, 1.0, 0.5 + 0.5 * np.sin(p[:, 0] * np.cos(ga) * 1.4 + p[:, 2] * np.sin(ga) * 1.4 + t * 6))
    show = (0.12 + 0.25 * hash01(code, N.seed + 3)) * (code > 0) * (0.6 + 0.4 * grad)
    col = mix(col, tint, show)
    film = np.exp(-dmin / 0.05)
    col = mix(col, hue(dmin * 14 + t + 0.3 * N.fbm(p * 2, 2)), film * 0.35)
    line = np.exp(-(dmin / 0.004) ** 2)
    col = mix(col, hexc("#D8ECFF"), line * 0.45)
    h = h - 0.0006 * line
    rgh = rgh * (1 - 0.3 * film)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#E8F4FF")
    emit = np.clip(show * 0.9, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (0.85, 0.95, 1.0), 1.0)


@recipe("origincrystal")
def origincrystal(s, N):
    p = s.p
    # pale rose crystal, cloudy, its silk catching the light at its heart in
    # a six-rayed star that runs right across it
    col, h, rgh = gem(s, N, [(0, "#DCB8D4"), (0.5, "#F6E4F4"), (1, "#FFFFFF")], cloud=0.55, grain=0.55,
                      silk=0.25)
    q = _q(s)
    fl = _flat(s, 0.3, 0.8)
    turn = np.radians(4)
    rays = [(turn + k * np.pi / 3, 1.75 if k % 3 == 0 else 1.3, 0.07) for k in range(6)]
    rays += [(turn + k * np.pi / 3 + np.pi / 6, 0.65, 0.04) for k in range(6)]
    lightr = _rays(q, (0.0, 0.0), rays, soft=True) * fl
    rr = np.hypot(q[:, 0], q[:, 1])
    core = np.exp(-(rr / 0.2) ** 2) * fl
    bloom = np.exp(-rr / 0.6) * fl
    ang = np.arctan2(q[:, 1], q[:, 0])
    fire = hue(ang / TAU * 3 + rr * 0.4)
    col = mix(col, hexc("#FFC8E8"), bloom * 0.45)
    col = mix(col, mix(hexc("#FFFFFF"), fire, 0.18), np.clip(lightr, 0, 1) * 0.9)
    col = mix(col, hexc("#FFFFFF"), core)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    emit = np.clip(core + lightr * 0.9 + bloom * 0.45, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (1.0, 0.9, 1.0), 1.4)


@recipe("abyssalcore")
def abyssalcore(s, N):
    p = s.p
    # deep magenta crystal grown in uneven bands round a dark core, as
    # rhodochrosite grows: pale and dark bands of every width, drawn round
    # into a slow whirl toward the middle, which alone still glows
    col, h, rgh = gem(s, N, [(0, "#1E0418"), (0.5, "#3A0830"), (1, "#5A1048")], cloud=0.15, grain=0.5)
    q = _q(s) + 0.2 * np.column_stack([N.fbm(p * 0.6, 3), N.fbm(p * 0.6 + 4, 3)])
    fl = _flat(s, 0.25, 0.75)
    r, th, _, _ = _polar(q, (0.0, 0.0), 0.0, 0.8)
    tw = th + 1.6 * np.exp(-r / 0.7)
    lr = np.log(np.maximum(r, 0.05) / 0.25)
    wob = 1.1 * N.fbm(np.column_stack([np.cos(tw) * 1.1, np.sin(tw) * 1.1, lr * 0.4]), 3)
    phase = lr * 3.2 + wob + 0.2 * np.sin(3 * tw + 1.0)
    k = np.floor(phase).astype(np.int64) + 100
    f = phase - np.floor(phase)
    bw = 0.2 + 0.45 * hash01(k, N.seed)
    tone = hash01(k, N.seed + 1)
    band = smoothstep(0.0, 0.08, f) * (1 - smoothstep(bw, bw + 0.12, f))
    fine = 0.5 + 0.5 * np.cos(phase * TAU * 3.0 + 2 * N.fbm(p * 2, 2))
    reach = np.exp(-np.maximum(r - 0.3, 0) / 1.8)
    bcol = ramp(tone, [(0, "#6A0C44"), (0.4, "#A8186A"), (0.75, "#D43A96"), (1, "#F07ABE")])
    col = mix(col, hexc("#280520"), (1 - band) * reach * fl * 0.5)
    col = mix(col, bcol, band * reach * fl * (0.45 + 0.4 * tone) * (0.8 + 0.2 * fine))
    core = 1 - smoothstep(0.16, 0.26, r)
    halo = np.exp(-((r - 0.22) / 0.08) ** 2)
    pin = np.exp(-(r / 0.04) ** 2)
    col = mix(col, hexc("#FF5AB8"), halo * fl * 0.7)
    col = mix(col, hexc("#08010A"), core * fl)
    col = mix(col, hexc("#FFC0E8"), pin * fl)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#C860A0")
    h = h + 0.0003 * band * fl
    emit = np.clip(band * tone * np.exp(-r / 0.45) * 0.8 + halo + pin, 0, 1) * fl * (1 - core + pin)
    return Out(col, h, rgh, _ones(s, 0), emit, (1.0, 0.25, 0.72), 1.4)


# =================================================================== metals


@recipe("cometore")
def cometore(s, N):
    p = s.p
    # dark blue metallic ore, its grains etched by the cold, full of ice
    # inclusions all drawn out the one way: each a rounded head and a
    # streaky tapering tail
    q = N.warp(p, 0.02, 3.0, 2)
    d1, d2, ids, _ = N.cells(q, 0.07, 0.9)
    gt = hash01(ids, N.seed)
    col = ramp(0.4 + 0.25 * gt + 0.2 * N.fbm(p * 1.1, 4), [(0, "#14203E"), (0.5, "#24407A"), (1, "#4466B0")])
    border = 1 - smoothstep(0.0, 0.03, d2 - d1)
    col = mix(col, hexc("#0C1428"), border * 0.4)
    ang = np.radians(-12)
    rot = np.array([[np.cos(ang), 0, np.sin(ang)], [0, 1, 0], [-np.sin(ang), 0, np.cos(ang)]])
    pr = p @ rot.T
    ice = np.zeros(len(s))
    head = np.zeros(len(s))
    st = np.array([3.0, 1.0, 1.0])
    for k, (size, share) in enumerate(((0.28, 0.3), (0.55, 0.35), (1.1, 0.45))):
        prw = N.warp(pr, 0.06 * size, 2.0 / size, 2)
        c1, _, cid, cen = N.cells(prw, size, 0.7, st)
        keep = hash01(cid, N.seed + 20 + k) < share
        loc = (prw - cen) / (size * st)
        lx = loc[:, 0] / 0.5
        lr = np.hypot(loc[:, 1], loc[:, 2]) / 0.5
        R = 0.22 + 0.16 * hash01(cid, N.seed + 30 + k)
        lump = 1 + 0.35 * N.fbm(p * (4.0 / size), 2)
        hx = -0.55
        t = np.clip((lx - hx) / 1.3, 0, 1)
        width = R * lump * (0.7 + 1.1 * t) + 1e-4
        streak = 0.5 + 0.5 * smoothstep(-0.4, 0.5, N.fbm(prw * np.array([0.5, 10, 10]) / size, 2))
        body = smoothstep(1.0, 0.3, lr / width) * (lx > hx) * (lx < hx + 1.3) * streak * (1 - t) ** 1.6 * 0.8
        hd = smoothstep(1.0, 0.55, np.hypot((lx - hx) * 1.2, lr) / (R * lump))
        ice = np.maximum(ice, keep * np.maximum(body, hd))
        head = np.maximum(head, keep * hd)
    icol = ramp(ice, [(0, "#3A6A9A"), (0.5, "#8EC4E0"), (1, "#E8F8FF")])
    col = mix(col, icol, smoothstep(0.05, 0.45, ice))
    h = 0.0006 * gt - 0.0012 * border + 0.0008 * ice
    rgh = 0.34 + 0.08 * gt - 0.18 * ice
    met = 0.9 * (1 - smoothstep(0.1, 0.5, ice))
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.1)
    return Out(col, h, rgh, met, np.clip(head * 0.5 + ice * 0.15, 0, 1), (0.55, 0.88, 1.0), 1.1)


@recipe("solarite")
def solarite(s, N):
    p = s.p
    # brilliant golden metal cast with the sun's own grain: bright cells
    # in darker lanes, brighter network round larger cells, and a couple
    # of groups of dark spots, each with a fibrous rim
    q = N.warp(p, 0.02, 3.0, 2)
    d1, d2, ids, _ = N.cells(q, 0.085, 0.95)
    lane = 1 - smoothstep(0.0, 0.1, d2 - d1)
    cell = np.clip(1 - d1 * 1.2, 0, 1)
    gt = hash01(ids, N.seed)
    e1, e2, _, _ = N.cells(N.warp(p, 0.1, 1.0, 2), 0.7, 0.9)
    net = 1 - smoothstep(0.0, 0.12, e2 - e1)
    col = ramp(0.38 + 0.35 * cell + 0.15 * gt + 0.12 * N.fbm(p * 0.8, 3) + 0.1 * net,
               [(0, "#B87212"), (0.4, "#E0981E"), (0.75, "#F8B83A"), (1, "#FFE69A")])
    col = mix(col, hexc("#A0600E"), lane * 0.35)
    q2 = _q(s) + 0.03 * np.column_stack([N.fbm(p * 4, 2), N.fbm(p * 4 + 2, 2)])
    fl = _flat(s, 0.3, 0.8)
    field = np.zeros(len(s))
    near = np.full(len(s), 9.0)
    ang = np.zeros(len(s))
    spots = [(-1.75, 0.35, 0.2), (-1.35, 0.5, 0.09), (-1.2, 0.2, 0.07), (-1.0, 0.42, 0.05),
             (1.7, -0.45, 0.14), (2.15, -0.3, 0.09), (0.45, 0.95, 0.05)]
    for cx, cz, R in spots:
        d = q2 - np.array([cx, cz])
        rr = np.hypot(d[:, 0], d[:, 1])
        field = field + np.exp(-(rr / R) ** 2)
        closer = rr / R < near
        ang = np.where(closer, np.arctan2(d[:, 1], d[:, 0]), ang)
        near = np.minimum(near, rr / R)
    field = field * (1 + 0.25 * N.fbm(p * 3, 3))
    umbra = smoothstep(0.62, 0.72, field) * fl
    pen = smoothstep(0.12, 0.2, field) * fl
    fil = 0.5 + 0.5 * np.sin(ang * 40 + 3 * N.fbm(p * 6, 2))
    col = mix(col, ramp(fil, [(0, "#7A4410"), (1, "#B87020")]), pen * (1 - umbra) * 0.9)
    col = mix(col, hexc("#2E1804"), umbra)
    fac = np.exp(-np.maximum(near - 1.5, 0) / 1.5) * (1 - pen) * fl
    col = mix(col, hexc("#FFF2B8"), fac * 0.25)
    h = 0.0012 * cell - 0.0015 * lane - 0.003 * umbra - 0.0012 * pen
    rgh = 0.2 + 0.1 * lane + 0.25 * umbra + 0.1 * pen
    met = _ones(s, 1.0) - 0.3 * umbra
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.08)
    emit = np.clip(cell * (1 - lane) * 0.35 + net * 0.1 + fac * 0.25, 0, 1) * (1 - pen)
    return Out(col, h, rgh, met, emit, (1.0, 0.78, 0.32), 0.9)
