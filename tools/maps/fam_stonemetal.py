"""The stone and metal families of the later materials (tools/catalogue.py):
plain fieldstone up to cosmic alloy.

As in materials.py, each recipe paints the stuff itself: a fieldstone's
knapped facets, sandstone's beds, basalt's columns, slate's cleavage steps,
a casting's skin, forged hammer marks, rust blisters, a twill's tows. The
emblems some of them carry (an eye, a magic circle, a clock face, a sun)
are carved or inlaid into the stone or metal, and where a material glows
the light comes from what it is made of: crystals, veins, a core, sparkle,
the inlay in its carving. Emblems sit in the middle of the faces that look
up or down, so on a hammer they land on both cheeks of the head.
"""

from __future__ import annotations

import numpy as np
from scipy.spatial import cKDTree

from materials import _ones, brushed, metal_weather, recipe, stone_weather
from more import GLYPHS
from noise import hash01, smoothstep
from paint import Out, chips, dents, facing, fresh, grime, hexc, mix, planar, ramp, rounded, saturate, wear

PI = np.pi


# =================================================================== helpers


def _tint(h: str) -> tuple[float, float, float]:
    c = hexc(h)
    return (float(c[0]), float(c[1]), float(c[2]))


def cheeks(s) -> np.ndarray:
    """0..1: texels looking up or down (the slab's top, a head's cheeks)."""
    return facing(s, 1)


def lines(q, strokes, step: float = 0.004, reach: float = 0.4):
    """Distance from 2D points q to polylines, and the line's half-width
    there. strokes: [(points (n, 2), half-width scalar or (n,)), ...]."""
    P, W = [], []
    for pts, w in strokes:
        pts = np.asarray(pts, float)
        w = np.broadcast_to(np.asarray(w, float), (len(pts),))
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            k = max(2, int(np.ceil(np.linalg.norm(b - a) / step)) + 1)
            t = np.linspace(0, 1, k)
            P.append(a + (b - a) * t[:, None])
            W.append(w[i] + (w[i + 1] - w[i]) * t)
    P = np.concatenate(P)
    W = np.concatenate(W)
    d, i = cKDTree(P).query(q, distance_upper_bound=reach, workers=-1)
    far = ~np.isfinite(d)
    return np.where(far, reach, d), W[np.where(far, 0, i)]


def groove(q, strokes, step: float = 0.004) -> np.ndarray:
    """0..1 depth of grooves cut along strokes (1 on the line)."""
    d, w = lines(q, strokes, step)
    return np.clip(1 - d / np.maximum(w, 1e-6), 0, 1)


def arc(c, r, a0=0.0, a1=2 * PI, n=None) -> np.ndarray:
    n = n or max(12, int(abs(a1 - a0) * r / 0.02))
    a = np.linspace(a0, a1, n)
    return np.column_stack([c[0] + r * np.cos(a), c[1] + r * np.sin(a)])


def glyph(i: int, c, size: float, ang: float = 0.0, glyphs=GLYPHS) -> list:
    """Glyph i's strokes (more.GLYPHS), centred at c, `size` tall, turned."""
    ca, sa = np.cos(ang), np.sin(ang)
    rot = np.array([[ca, sa], [-sa, ca]])
    out = []
    for a, b in glyphs[i % len(glyphs)]:
        pts = (np.array([a, b], float) - [0.3, 0.5]) * size
        out.append(pts @ rot + np.asarray(c, float))
    return out


def domes(q, pts, r: float):
    """Round heads (rivets, studs) of radius r at pts on a plane: the
    head's dome 0..1, the dark ring round its foot, and the head's index."""
    pts = np.asarray(pts, float)
    d, i = cKDTree(pts).query(q, distance_upper_bound=r * 3, workers=-1)
    far = ~np.isfinite(d)
    d = np.where(far, r * 3, d)
    head = np.clip(1 - (d / r) ** 2, 0, 1)
    rim = np.exp(-((d - r * 1.05) / (0.14 * r)) ** 2)
    return head, rim, np.where(far, -1, i)


def capsule(q, a, b, r) -> np.ndarray:
    """Signed distance to a rounded slot from a to b, radius r."""
    a = np.asarray(a, float)
    b = np.asarray(b, float)
    ab = b - a
    t = np.clip(((q - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(q - (a + t[:, None] * ab), axis=1) - r


def polar(q, c=(0.0, 0.0)):
    rel = q - np.asarray(c, float)
    return np.linalg.norm(rel, axis=1), np.arctan2(rel[:, 1], rel[:, 0])


def fit_scale(q, w, R: float) -> float:
    """How much a design R across (slab studs, centred on the middle of a
    face) must shrink to fit the faces it is painted on: about 1 on a
    slab, less on a hammer's cheeks."""
    sel = w > 0.5
    if sel.sum() < 64:
        return 1.0
    half = min(-np.percentile(q[sel, 1], 2), np.percentile(q[sel, 1], 98),
               -np.percentile(q[sel, 0], 2), np.percentile(q[sel, 0], 98))
    return float(np.clip(0.9 * half / R, 0.25, 1.0))


def kgroove(q, k: float, strokes) -> np.ndarray:
    """groove() for a design shrunk by k (fit_scale): its lines kept bolder
    than the shrink, so they still read on a small face."""
    return groove(q, [(pts, np.asarray(w, float) * k ** -1.6) for pts, w in strokes])


def carved(col, h, rgh, g, *, cut="#1A1A1A", depth=0.008, k=0.55):
    """Grooves g (0..1) cut into the face: darker, rougher, lower."""
    col = mix(col, hexc(cut), g * k)
    return col, h - depth * g, rgh + 0.12 * g


def grain(s, N, size, dark=0.08, light=0.1, k=0.35):
    """Mineral grains: a share dark, a share pale."""
    _, _, ids, _ = N.cells(s.p, size, 1.0)
    pick = hash01(ids, N.seed + 61)
    return (pick < dark) * k, (pick > 1 - light) * k


def moss_cover(s, N, where, *, lo=0.55, hi=0.85, stops=None):
    """Moss growing where `where` is high: (cover 0..1, colour, tuft)."""
    p = s.p
    tuft = N.fbm(p * 55, 2)
    m = smoothstep(lo, hi, where + 0.25 * tuft)
    stops = stops or [(0, "#34521A"), (0.5, "#62842A"), (1, "#9AB84A")]
    return m, ramp(0.5 + 0.5 * tuft, stops), tuft


def _stone(s, N, col, h, rgh, inner, **kw):
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner=inner, **kw)
    return col, h, rgh


# =================================================================== stone


@recipe("stone")
def stone(s, N):
    """Fieldstone: broad flat facets where it was knapped and split, fine
    grain, a few hairline cracks and lichen spots."""
    p = s.p
    q = N.warp(p, 0.16, 0.6, 2)
    d1, d2, ids, cen = N.cells(q, 2.2, 1.0, (1.0, 1.0, 0.8))
    g = np.column_stack([hash01(ids, N.seed + k) - 0.5 for k in (1, 2, 3)])
    g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-9
    gap = (d2 - d1) * 0.9  # studs to the facet's border, about
    tilt = 0.006 + 0.01 * hash01(ids, N.seed + 4)
    # each facet a plane of its own; where two meet, a worn crease
    facet = tilt * np.sum((q - cen) * g, 1) * smoothstep(0.0, 0.05, gap) - 0.004 * (1 - smoothstep(0.0, 0.05, gap))
    ridge = (1 - smoothstep(0.0, 0.02, gap)) * smoothstep(0.05, 0.45, N.fbm(p * 1.3, 2))
    tone = hash01(ids, N.seed + 5)
    mott = N.fbm(p * 1.1, 3)
    col = ramp(0.45 + 0.1 * tone + 0.25 * mott, [(0, "#66646E"), (0.5, "#8C8A94"), (1, "#ACAAB2")])
    dk, lt = grain(s, N, 0.025, 0.1, 0.12, 0.5)
    col = col * (1 - 0.45 * dk + 0.25 * lt)[:, None]
    fine = N.fbm(p * 70, 2)
    col *= (1 + 0.05 * fine)[:, None]
    # a few hairline cracks
    c1, c2, cid, _ = N.cells(q * [1.0, 1.0, 1.4], 1.7, 0.9)
    crack = (1 - smoothstep(0.002, 0.007, (c2 - c1) * 0.85)) * smoothstep(0.1, 0.45, N.fbm(p * 0.9, 2))
    crack *= hash01(cid, N.seed + 7) < 0.3
    col = mix(col, hexc("#38363E"), crack * 0.75)
    col = mix(col, col * 0.85, ridge * 0.3)
    # lichen: pale grey-green rosettes and a few orange ones
    lm, lid = N.specks(p, 0.1, 0.14, 0.55)
    lc = np.where((hash01(lid, N.seed + 8) < 0.75)[:, None], hexc("#A6AC94"), hexc("#C8964A"))
    lichen = lm * smoothstep(-0.2, 0.4, N.fbm(p * 0.7, 2)) * (0.7 + 0.3 * fine)
    col = mix(col, lc, lichen * 0.6)
    h = facet - 0.003 * ridge + 0.0006 * fine - 0.003 * crack + 0.0012 * lichen
    rgh = 0.78 + 0.06 * mott + 0.08 * lichen
    col, h, rgh = _stone(s, N, col, h, rgh, "#B4B2BA", chip=0.07, reach=0.09, dirt=0.2)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("sandstone")
def sandstone(s, N):
    """Desert sandstone cut across its beds: wavy strata in creams, oranges
    and rust, harder beds standing proud, soft grainy surface."""
    p = s.p
    nb = np.array([0.22, 1.0, 0.8])
    nb /= np.linalg.norm(nb)
    q = N.warp(p, 0.1, 0.55, 2)
    b = q @ nb
    layer = b * 2.3 + 0.45 * N.fbm(p * [0.35, 0.2, 0.35], 2)
    k = np.floor(layer)
    f = layer - k
    kid = k.astype(np.int64) + 1000
    lt = hash01(kid, N.seed)
    hard = hash01(kid, N.seed + 1)
    # each bed's colour soft and blotchy, its boundary diffuse
    nxt = hash01(kid + 1, N.seed)
    lt = lt + (nxt - lt) * smoothstep(0.75, 1.0, f + 0.15 * N.fbm(p * 3, 2))
    blot = N.fbm(p * [1.2, 2.0, 1.2], 3)
    col = ramp(0.12 + 0.66 * lt + 0.18 * blot,
               [(0, "#B86A34"), (0.3, "#D08C48"), (0.6, "#E2A866"), (0.85, "#ECC08A"), (1, "#F4D6A6")])
    gr = N.fbm(p * 140, 2)
    coarse = N.fbm(p * 38, 2)
    dk, ltg = grain(s, N, 0.03, 0.07, 0.1, 0.45)
    col = col * (1 + 0.06 * gr + 0.05 * coarse - 0.3 * dk + 0.15 * ltg)[:, None]
    pit, _ = N.specks(p, 0.05, 0.1, 0.4)
    col = mix(col, col * 0.72, pit * 0.6)
    # hard beds stand proud, soft ones weather back in a soft step
    step = smoothstep(0.0, 0.18, f) * (1 - smoothstep(0.82, 1.0, f))
    h = 0.008 * hard * step + 0.0012 * gr + 0.0012 * coarse - 0.004 * pit
    rgh = 0.88 + 0.05 * gr
    col, h, rgh = _stone(s, N, col, h, rgh, "#F2D2A0", chip=0.07, reach=0.08, wear_w=0.07, dirt=0.15)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("limestone")
def limestone(s, N):
    """Chalky limestone: faint bedding, a hash of tiny shell fragments,
    pits, and a stylolite seam wandering across."""
    p = s.p
    base = N.fbm(p * 0.8, 3)
    bed = np.sin((p[:, 1] * 0.9 + p[:, 2] * 0.3 + 0.08 * N.fbm(p * 0.5, 2)) * 16)
    col = ramp(0.5 + 0.28 * base + 0.06 * bed, [(0, "#BEB29A"), (0.5, "#D8CDB8"), (1, "#ECE4D4")])
    # shell fragments: little arcs of shell, pale or grey, at all angles
    d1, d2, ids, cen = N.cells(p, 0.11, 1.0)
    keep = hash01(ids, N.seed + 1) < 0.45
    R = 0.22 + 0.22 * hash01(ids, N.seed + 2)
    u = np.column_stack([hash01(ids, N.seed + 3) - 0.5, 0.15 * (hash01(ids, N.seed + 4) - 0.5),
                         hash01(ids, N.seed + 5) - 0.5])
    side = smoothstep(0.0, 0.25, np.sum((p - cen) * u, 1) / (0.11 * np.linalg.norm(u, axis=1) * R + 1e-6))
    shell = np.exp(-((d1 - R) / 0.07) ** 2) * keep * side
    pale = hash01(ids, N.seed + 6) < 0.55
    col = mix(col, np.where(pale[:, None], hexc("#FAF8F2"), hexc("#9A8E78")), shell * 0.7)
    # pits, a few larger vugs
    pit, pid = N.specks(p, 0.06, 0.09, 0.4)
    pit = pit * (0.5 + 0.5 * hash01(pid, N.seed + 9))
    col = mix(col, col * 0.6, pit * 0.8)
    fine = N.fbm(p * 90, 2)
    col *= (1 + 0.035 * fine)[:, None]
    # a stylolite: a jagged pressure seam, faint grey
    sty = p[:, 2] - 0.3 * p[:, 0] - 0.5 + 0.3 * N.fbm(p * [0.5, 0.5, 0.5], 3) + 0.03 * np.abs(N.fbm(p * 14, 2))
    seam = np.exp(-(sty / 0.007) ** 2) * smoothstep(-0.2, 0.3, N.fbm(p * 0.4, 2))
    col = mix(col, hexc("#7A705E"), seam * 0.45)
    h = 0.0006 * bed + 0.0012 * base + 0.0012 * shell - 0.005 * pit + 0.0005 * fine
    rgh = 0.9 - 0.06 * shell
    col, h, rgh = _stone(s, N, col, h, rgh, "#F4EEE2", chip=0.06, reach=0.08, wear_w=0.05, dirt=0.24)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("slate")
def slate_slab(s, N):
    """Blue-grey slate split along its cleavage: thin flakes stepping down
    across the face, their broken edges paler, fine lamination."""
    p = s.p
    ang = np.radians(-32)
    u = p[:, 0] * np.cos(ang) + p[:, 2] * np.sin(ang)
    v = -p[:, 0] * np.sin(ang) + p[:, 2] * np.cos(ang)
    field = 1.5 * N.fbm(np.column_stack([u * 0.3, p[:, 1] * 1.5, v * 0.9]), 4) + v * 1.9 \
        + 0.12 * N.fbm(p * 5, 2)
    lev = np.floor(field)
    f = field - lev
    riser = 1 - smoothstep(0.0, 0.1, f)
    lid = lev.astype(np.int64) + 500
    tone = hash01(lid, N.seed)
    lam = np.sin((p[:, 1] * 0.95 + v * 0.12) * 170 + 3 * N.fbm(p * 1.5, 2))
    col = ramp(0.38 + 0.28 * tone + 0.2 * N.fbm(p * [0.5, 2, 0.8], 3) + 0.04 * lam,
               [(0, "#363C48"), (0.5, "#4F5664"), (1, "#68707E")])
    # flake edges paler (fresh stone), a little rust and olive in places
    col = mix(col, hexc("#7C8492"), riser * 0.45)
    stain = smoothstep(0.35, 0.8, N.fbm(p * 0.6, 3))
    col = mix(col, hexc("#6A5E4A"), stain * 0.2)
    sp, _ = N.specks(p, 0.03, 0.2, 0.3)  # mica glints
    col = mix(col, hexc("#9AA2B0"), sp * 0.35)
    h = 0.0045 * (lev + smoothstep(0.0, 0.1, f)) + 0.0004 * lam
    rgh = 0.5 + 0.12 * riser - 0.18 * sp + 0.05 * stain
    col, h, rgh = _stone(s, N, col, h, rgh, "#7E8694", chip=0.08, reach=0.1, dirt=0.18)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("basalt")
def basalt(s, N):
    """Near-black basalt: the tops of tight columns, five- to seven-sided,
    their joints dark and stained, a few gas pockets."""
    p = s.p
    q = p + 0.05 * np.column_stack([N.fbm(p * 0.7, 2), np.zeros(len(p)), N.fbm(p * 0.7 + 9.0, 2)])
    d1, d2, ids, cen = N.cells(q, 0.58, 0.72, (1.0, 60.0, 1.0))
    gap = (d2 - d1) * 0.29
    jw = 0.004 + 0.008 * hash01(ids, N.seed + 9)
    joint = (1 - smoothstep(jw, jw + 0.01, gap))
    tone = hash01(ids, N.seed)
    col = ramp(0.35 + 0.3 * tone + 0.18 * N.fbm(p * 2.0, 3), [(0, "#202026"), (0.5, "#33323A"), (1, "#4C4A54")])
    # each column's rim weathered a little brown
    col = mix(col, hexc("#4A3E38"), np.exp(-gap / 0.025) * 0.35 * (1 - joint))
    dk, lt = grain(s, N, 0.022, 0.0, 0.08, 0.6)
    col = mix(col, hexc("#7A7884"), lt * 0.4)
    ves, _ = N.specks(p, 0.09, 0.025, 0.5)
    frac = N.fbm(p * 9, 3)
    col = mix(col, hexc("#141418"), ves * 0.8)
    fine = N.fbm(p * 80, 2)
    col *= (1 + 0.08 * frac)[:, None]
    h = 0.006 * hash01(ids, N.seed + 1) + 0.004 * (1 - d1 ** 2) - 0.014 * joint - 0.008 * ves + 0.0006 * fine \
        + 0.003 * frac
    rgh = 0.72 + 0.06 * fine + 0.1 * joint
    col, h, rgh = _stone(s, N, col, h, rgh, "#5A5862", chip=0.07, reach=0.08, dirt=0.14)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("mossstone")
def mossstone(s, N):
    """Grey stone blocks, cracked apart, soft green moss in the joints and
    spreading over the blocks in cushions."""
    p = s.p
    q = N.warp(p, 0.14, 0.6, 2)
    d1, d2, ids, cen = N.cells(q, 1.5, 1.0, stretch=(1.3, 1.0, 0.9))
    gap = (d2 - d1) * 0.65
    jw = 0.012 + 0.025 * smoothstep(-0.3, 0.5, N.fbm(p * 1.2, 2))
    joint = 1 - smoothstep(jw, jw + 0.015, gap)
    cr = np.abs(N.fbm(N.warp(p, 0.1, 1.0, 2) * 0.8, 3))
    crack = (1 - smoothstep(0.004, 0.014, cr)) * smoothstep(0.15, 0.4, N.fbm(p * 0.6, 2))
    joint = np.maximum(joint, crack)
    tone = hash01(ids, N.seed)
    col = ramp(0.4 + 0.12 * tone + 0.3 * N.fbm(p * 1.1, 3), [(0, "#5C5C60"), (0.5, "#7A787A"), (1, "#9A9894")])
    dk, lt = grain(s, N, 0.03, 0.08, 0.08, 0.35)
    col = col * (1 - 0.4 * dk + 0.2 * lt)[:, None]
    fine = N.fbm(p * 30, 2)
    h = 0.012 * smoothstep(0.0, 0.12, gap) - 0.004 * crack + 0.003 * N.fbm(p * 3, 3) + 0.0015 * fine
    rgh = 0.82
    col, h, rgh = _stone(s, N, col, h, rgh, "#A8A6A4", chip=0.07, reach=0.08, dirt=0.25)
    here = smoothstep(-0.35, 0.25, N.fbm(p * 0.7, 3))
    cush = smoothstep(0.0, 0.6, N.fbm(p * 2.0, 3))
    near = np.exp(-gap / 0.1)
    m, mcol, tuft = moss_cover(s, N, joint * 0.95 + near * here * 0.55 + here * cush * 0.45 + 0.1 * facing(s, 1, 1),
                               lo=0.5, hi=0.75, stops=[(0, "#34501C"), (0.5, "#5A782A"), (1, "#88A04A")])
    mcol = mix(mcol, hexc("#8A9A3A"), smoothstep(0.2, 0.7, N.fbm(p * 1.3, 2)) * 0.35)
    col = mix(col, mcol, m)
    h = h + m * (0.005 + 0.005 * cush + 0.003 * tuft)
    rgh = np.maximum(rgh, m * 0.95)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0, 1), _ones(s, 0))


@recipe("dunestone")
def dunestone(s, N):
    """Sand packed into soft stone, its top rippled by wind: sinuous crests,
    steep lee slopes, dark mineral grains collected in the troughs; cross
    beds on the sides."""
    p = s.p
    q = N.warp(p, 0.12, 0.7, 2)
    dirv = np.array([0.3, 0.0, 1.0])
    dirv /= np.linalg.norm(dirv)
    phase = (q @ dirv) / 0.5 + 1.0 * N.fbm(p * 0.3, 3) + 0.2 * N.fbm(p * 1.2, 2)
    f = phase - np.floor(phase)
    prof = np.where(f < 0.72, f / 0.72, (1 - f) / 0.28)
    prof = smoothstep(0.0, 1.0, prof)
    top = cheeks(s)
    gr = N.fbm(p * 150, 2)
    blot = N.fbm(p * [0.5, 0.9, 0.5], 3)
    col = ramp(0.45 + 0.12 * prof * top + 0.2 * blot + 0.05 * gr,
               [(0, "#C0965A"), (0.5, "#E2BE78"), (1, "#F2D8A2")])
    col = mix(col, hexc("#D8A472"), smoothstep(0.1, 0.6, N.fbm(p * 0.35 + 7.0, 3)) * 0.35)
    heavy, _ = N.specks(p, 0.025, 0.3, 0.35)
    trough = (1 - prof) * top + 0.3 * (1 - top)
    col = mix(col, hexc("#6A5236"), heavy * smoothstep(0.5, 0.95, trough) * 0.35)
    dk, lt = grain(s, N, 0.018, 0.12, 0.1, 0.35)
    col = col * (1 - 0.45 * dk + 0.15 * lt)[:, None]
    # cross beds on the sides: thin laminae dipping one way, cut off above
    xb = (p[:, 1] + 0.12 * p[:, 0] + 0.05 * N.fbm(p * [0.6, 2.0, 0.6], 2)) * 60
    lam = np.sin(xb) * (1 - top) * smoothstep(-0.4, 0.4, N.fbm(p * 0.9, 2))
    h = 0.012 * prof * top + 0.0008 * gr + 0.0004 * lam
    rgh = 0.9 - 0.04 * prof * top
    col, h, rgh = _stone(s, N, col, h, rgh, "#F6E2B0", chip=0.05, reach=0.06, wear_w=0.07, dirt=0.15)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("geode")
def geode(s, N):
    """A grey rock rind split open on a cavity: bands of chalcedony lining
    it, and amethyst points crowded inside, their tips catching light."""
    p = s.p
    c = np.array([0.35, 0.0, 0.05])
    R = np.array([2.25, 0.42, 1.1])
    t = np.linalg.norm((p - c) / R, axis=1) + 0.11 * N.fbm(p * 0.9, 3) + 0.015 * N.fbm(p * 6, 2)
    rock = ramp(0.5 + 0.3 * N.fbm(p * 1.3, 3), [(0, "#5C5862"), (0.5, "#78747E"), (1, "#96929C")])
    dk, lt = grain(s, N, 0.03, 0.08, 0.1, 0.4)
    rock = rock * (1 - 0.4 * dk + 0.2 * lt)[:, None]
    rough_r = N.fbm(p * 25, 3)
    crust = smoothstep(0.2, 0.7, N.fbm(p * 2.0, 3))
    rock = mix(rock, hexc("#6A6058"), crust * 0.35)
    # agate lining
    bt = (t - 1.0) / 0.17
    bw = bt + 0.25 * N.fbm(p * 3.0, 2)
    bands = np.sin(bw * 9 + 1.5 * np.sin(bw * 4)) * 0.5 + 0.5
    acol = ramp(bands, [(0, "#9A96AE"), (0.5, "#B6B2C8"), (0.85, "#D2D0DE"), (1, "#E2E0EA")])
    acol = mix(acol, hexc("#4E4A5E"), (1 - smoothstep(0.0, 0.12, bt)) * 0.6)
    acol = mix(acol, hexc("#5E5470"), smoothstep(0.8, 1.0, bt) * 0.5)
    # amethyst points: big ones in the deep middle, small ones crowding the rim
    deep = np.clip((1 - t) / 0.45, 0, 1)
    wp = N.warp(p, 0.02, 3.0, 1)
    A = N.cells(wp, 0.2, 0.95)
    B = N.cells(wp, 0.09, 0.95)
    big = (deep + 0.25 * N.fbm(p * 1.5, 2)) > 0.45
    d1, d2, ids, cen = [np.where(big if x.ndim == 1 else big[:, None], a, b) for x, a, b in zip(A, A, B)]
    rel = p - cen
    ang = np.arctan2(rel[:, 2], rel[:, 0]) + hash01(ids, N.seed) * 2 * PI
    face = np.floor((ang / (2 * PI) % 1.0) * 6)
    fa = (face + 0.5) / 6 * 2 * PI - hash01(ids, N.seed) * 2 * PI
    lit = 0.5 + 0.5 * np.cos(fa - 2.4)
    ft = hash01(ids * 7 + face.astype(np.int64), N.seed + 1)
    tip = np.clip(1 - d1, 0, 1)
    ccol = ramp(0.1 + 0.25 * deep + 0.3 * lit + 0.1 * ft + 0.25 * tip ** 2,
                [(0, "#22093E"), (0.35, "#4E2084"), (0.7, "#8E58CE"), (1, "#E6CCFF")])
    border = 1 - smoothstep(0.0, 0.12, d2 - d1)
    ccol = mix(ccol, hexc("#160828"), border * 0.7)
    inc = 1 - smoothstep(0.985, 1.0, t)
    rind = smoothstep(1.15, 1.17, t)
    ag = (1 - inc) * (1 - rind)
    col = rock * rind[:, None] + acol * ag[:, None] + ccol * inc[:, None]
    h = rind * (0.003 * rough_r + 0.003 * crust) + ag * (0.003 * bands - 0.004) + inc * (-0.012 - 0.008 * deep + 0.018 * tip ** 1.5 - 0.004 * border)
    rgh = rind * (0.85 + 0.05 * rough_r) + ag * 0.3 + inc * (0.08 + 0.1 * border)
    col, h, rgh = _stone(s, N, col, h, rgh, "#B0ACB8", chip=0.07, reach=0.08, dirt=0.18)
    emit = inc * (0.2 + 0.5 * ft + 0.3 * lit) * smoothstep(0.45, 1.0, tip) * (0.4 + 0.6 * deep)
    return Out(col, h, rgh, _ones(s, 0), np.clip(emit, 0, 1), _tint("#B88AFF"), 0.8)


_KEY = None


def _key_tree():
    global _KEY
    if _KEY is None:
        pts = [np.array([-1.0, -1.0])]
        dirs = [np.array([1.0, 0.0]), np.array([0.0, 1.0]), np.array([-1.0, 0.0]), np.array([0.0, -1.0])]
        lens = [2.0, 2.0, 2.0]
        L = 2.0 - 0.4
        while L > 0.2:
            lens += [L, L]
            L -= 0.4
        for k, L in enumerate(lens):
            pts.append(pts[-1] + dirs[k % 4] * L)
        P = []
        for a, b in zip(pts[:-1], pts[1:]):
            n = max(2, int(np.linalg.norm(b - a) / 0.01) + 1)
            P.append(a + (b - a) * np.linspace(0, 1, n)[:, None])
        _KEY = cKDTree(np.concatenate(P))
    return _KEY


@recipe("ruinstone")
def ruinstone(s, N):
    """Weathered temple masonry: blocks in courses, some carved with
    squared spirals, edges worn round, moss in the joints."""
    p = s.p
    q = planar(s)
    a, b = q[:, 0], q[:, 1]
    H = 0.8
    rowf = (b + 1.7) / H
    row = np.floor(rowf)
    fb = rowf - row
    rid = row.astype(np.int64) + 50
    L = 1.0 + 0.7 * hash01(rid, N.seed)
    aw = a + 0.22 * L * np.sin(a * 1.3 + row * 2.1)
    colf = (aw + hash01(rid, N.seed + 1) * L) / L
    k = np.floor(colf)
    fa = colf - k
    bid = (rid * 7919 + k.astype(np.int64) + 99991) & 0x7FFFFFFF
    jit = 0.008 * N.fbm(p * 18, 2)
    border = np.minimum(np.minimum(fa, 1 - fa) * L, np.minimum(fb, 1 - fb) * H) + jit
    joint = 1 - smoothstep(0.012, 0.03, border)
    tone = hash01(bid, N.seed + 2)
    col = ramp(0.3 + 0.35 * tone + 0.22 * N.fbm(p * 1.4, 3), [(0, "#7E786A"), (0.5, "#A09A88"), (1, "#BEB8A6")])
    dk, lt = grain(s, N, 0.03, 0.07, 0.08, 0.3)
    col = col * (1 - 0.4 * dk + 0.2 * lt)[:, None]
    pit, _ = N.specks(p, 0.05, 0.12, 0.4)
    col = mix(col, col * 0.7, pit * 0.7)
    stain = smoothstep(0.1, 0.7, N.fbm(p * [0.8, 0.8, 1.6], 3))
    col = mix(col, hexc("#5E5A4C"), stain * 0.3)
    # squared spirals on some blocks
    S = 0.34 * np.minimum(L, H)
    lx = (fa - 0.5) * L / S
    ly = (fb - 0.5) * H / S
    r = np.floor(hash01(bid, N.seed + 3) * 4)
    mir = np.where(hash01(bid, N.seed + 4) < 0.5, -1.0, 1.0)
    lx = lx * mir
    ux = np.select([r == 0, r == 1, r == 2], [lx, -ly, -lx], ly)
    uy = np.select([r == 0, r == 1, r == 2], [ly, lx, -ly], -lx)
    carvedb = (hash01(bid, N.seed + 5) < 0.5) & (np.abs(ux) < 1.25) & (np.abs(uy) < 1.25)
    d = np.full(len(p), 9.0)
    if carvedb.any():
        d[carvedb], _ = _key_tree().query(np.column_stack([ux[carvedb], uy[carvedb]]), workers=-1)
    wear_c = 0.65 + 0.35 * smoothstep(-0.4, 0.4, N.fbm(p * 1.8, 2))
    g = np.clip(1 - d * S / 0.03, 0, 1) * carvedb * wear_c
    h = 0.014 * smoothstep(0.0, 0.1, border) + 0.0015 * N.fbm(p * 25, 2) - 0.005 * pit
    rgh = 0.86 + 0.0 * h
    col, h, rgh = carved(col, h, rgh, g, cut="#4A4438", depth=0.009, k=0.5)
    col, h, rgh = _stone(s, N, col, h, rgh, "#C8C2B0", chip=0.08, reach=0.1, dirt=0.28)
    spread = smoothstep(-0.1, 0.7, N.fbm(p * 1.1, 3))
    here = smoothstep(-0.3, 0.3, N.fbm(p * 0.7, 2))
    m, mcol, tuft = moss_cover(s, N, joint * here * 1.1 + 0.55 * spread * here + 0.3 * g * spread - 0.1,
                               lo=0.55, hi=0.88)
    col = mix(col, mcol, m)
    h = h + m * (0.005 + 0.004 * tuft)
    rgh = np.maximum(rgh, m * 0.95)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0, 1), _ones(s, 0))


@recipe("flowerstone")
def flowerstone(s, N):
    """Pale stone with fine cracks, little pink and white five-petalled
    flowers and their leaves growing out of the cracks."""
    p = s.p
    q = planar(s)
    K = len(q)
    rng = np.random.default_rng(N.seed + 3)
    gx, gz = np.meshgrid(np.arange(-4.1, 4.11, 0.1), np.arange(-1.8, 1.81, 0.1))
    cand = np.column_stack([gx.ravel(), gz.ravel()]) + rng.uniform(-0.04, 0.04, (gx.size, 2))
    allq = np.vstack([q, cand])
    A = np.column_stack([allq[:, 0], np.zeros(len(allq)), allq[:, 1]])
    W = N.warp(A, 0.12, 0.8, 2)
    d1, d2, ids, _ = N.cells(W, 1.15, 0.9)
    gap = (d2 - d1) * 0.575
    openm = smoothstep(-0.1, 0.3, N.fbm(A * 0.8, 2))
    crack = (1 - smoothstep(0.003, 0.009, gap[:K])) * openm[:K]
    near = np.exp(-gap[:K] / 0.03) * openm[:K]
    keep = (gap[K:] < 0.05) & (openm[K:] > 0.45) & (rng.random(len(cand)) < 0.5)
    F = cand[keep] + rng.normal(0, 0.015, (int(keep.sum()), 2))
    col = ramp(0.5 + 0.3 * N.fbm(p * 0.9, 3), [(0, "#AE9CA6"), (0.5, "#C8B8C0"), (1, "#DED2D6")])
    dk, lt = grain(s, N, 0.03, 0.06, 0.1, 0.3)
    col = col * (1 - 0.35 * dk + 0.15 * lt)[:, None]
    col = mix(col, hexc("#5A5048"), crack * 0.7)
    col = mix(col, hexc("#7A8A5A"), near * 0.25)  # a little green along the cracks
    h = 0.0012 * N.fbm(p * 20, 2) - 0.004 * crack
    rgh = 0.8 + 0.0 * h
    col, h, rgh = _stone(s, N, col, h, rgh, "#E6DCE0", chip=0.06, reach=0.08, dirt=0.18)
    if len(F):
        n = len(F)
        rad = rng.uniform(0.045, 0.09, n)
        rot = rng.uniform(0, 2 * PI, n)
        kind = rng.random(n)
        # leaves beside about half the flowers
        Lc, Ld, Ls = [], [], []
        for i in range(n):
            if rng.random() < 0.6:
                a0 = rng.uniform(0, 2 * PI)
                for a in (a0, a0 + rng.uniform(2.0, 3.6)):
                    dv = np.array([np.cos(a), np.sin(a)])
                    Lc.append(F[i] + dv * rad[i] * 1.25)
                    Ld.append(dv)
                    Ls.append(rad[i] * rng.uniform(0.9, 1.2))
        leaf = np.zeros(K)
        if Lc:
            Lc, Ld, Ls = np.array(Lc), np.array(Ld), np.array(Ls)
            dist, idx = cKDTree(Lc).query(q, k=2, distance_upper_bound=0.15, workers=-1)
            for j in range(2):
                ok = np.isfinite(dist[:, j])
                ii = idx[ok, j]
                rel = q[ok] - Lc[ii]
                al = np.sum(rel * Ld[ii], 1) / Ls[ii]
                ac = (rel[:, 0] * Ld[ii][:, 1] - rel[:, 1] * Ld[ii][:, 0]) / (Ls[ii] * 0.42)
                m = 1 - smoothstep(0.85, 1.0, np.sqrt(al ** 2 + ac ** 2))
                leaf[ok] = np.maximum(leaf[ok], m)
        lcol = ramp(0.5 + 0.4 * N.fbm(p * 20, 2), [(0, "#3E6A26"), (1, "#7AA84A")])
        col = mix(col, lcol, leaf)
        h = h + 0.003 * leaf
        rgh = np.where(leaf > 0.5, 0.6, rgh)
        petal = np.zeros(K)
        rr = np.zeros(K)
        kk = np.zeros(K)
        dist, idx = cKDTree(F).query(q, k=3, distance_upper_bound=0.1, workers=-1)
        for j in range(3):
            ok = np.isfinite(dist[:, j])
            ii = idx[ok, j]
            rel = q[ok] - F[ii]
            r = np.linalg.norm(rel, axis=1) / rad[ii]
            th = np.arctan2(rel[:, 1], rel[:, 0]) - rot[ii]
            c5 = np.abs(np.cos(2.5 * th))
            edge = 0.5 + 0.5 * c5 ** 0.6 - 0.12 * np.exp(-((c5 - 1.0) / 0.015) ** 2)
            m = 1 - smoothstep(edge - 0.08, edge, r)
            take = m > petal[ok]
            sel = np.nonzero(ok)[0][take]
            petal[sel] = m[take]
            rr[sel] = (r / edge)[take]
            kk[sel] = kind[ii][take]
        pink = ramp(rr, [(0, "#D0587E"), (0.4, "#EC8AAA"), (1, "#FFD2E2")])
        white = ramp(rr, [(0, "#D8C0CC"), (0.4, "#F4EAF0"), (1, "#FFFFFF")])
        lilac = ramp(rr, [(0, "#B07AC0"), (0.4, "#D8B0E4"), (1, "#F4E6FA")])
        fcol = np.where((kk < 0.55)[:, None], pink, np.where((kk < 0.85)[:, None], white, lilac))
        eye = (1 - smoothstep(0.16, 0.24, rr)) * petal
        fcol = mix(fcol, hexc("#F2C040"), eye)
        col = mix(col, fcol, petal)
        h = h + petal * (0.004 + 0.002 * (1 - rr)) + 0.001 * eye
        rgh = mix(rgh[:, None], np.full((K, 1), 0.55), petal)[:, 0]
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0, 1), _ones(s, 0))


@recipe("verdant")
def verdant(s, N):
    """Dark rock buried in thick moss cushions, fern fronds lying over it."""
    p = s.p
    q = planar(s)
    K = len(q)
    rock = ramp(0.5 + 0.3 * N.fbm(p * 1.4, 3), [(0, "#26241E"), (0.5, "#3A3830"), (1, "#545046")])
    here = N.fbm(p * 0.9, 3) + 0.25 * cheeks(s)
    cush = np.clip(0.5 + 0.6 * N.fbm(N.warp(p, 0.06, 1.5, 2) * 4.0, 3), 0, 1)
    cover = smoothstep(-0.5, -0.1, here) * smoothstep(0.1, 0.35, cush + 0.3 * smoothstep(-0.2, 0.4, here))
    tuft = N.fbm(p * 60, 2)
    spr = N.fbm(p * 13, 2)
    spore, _ = N.specks(p, 0.03, 0.08, 0.5)
    mcol = ramp(0.15 + 0.5 * cush + 0.2 * tuft + 0.15 * spr,
                [(0, "#1E3A10"), (0.4, "#3E6A1E"), (0.75, "#5E9030"), (1, "#8EB848")])
    mcol = mix(mcol, hexc("#B8C860"), spore * 0.6)
    col = mix(rock, mcol, cover)
    h = 0.0015 * N.fbm(p * 20, 2) + cover * (0.009 * cush + 0.003 * tuft)
    rgh = 0.82 + 0.12 * cover
    col, h, rgh = _stone(s, N, col, h, rgh, "#5A5850", chip=0.06, reach=0.06, dirt=0.15)
    # fern fronds: a curved stem, leaflets in pairs shrinking to the tip
    rng = np.random.default_rng(N.seed + 9)
    Pc, Pd, Pl = [], [], []
    stems = []
    for k, (x0, z0, a0, L) in enumerate(((-3.3, 1.2, -0.5, 2.6), (-0.6, -1.3, 0.75, 2.2), (1.0, 1.35, -0.3, 2.4),
                                         (2.4, -1.1, 0.4, 1.9))):
        bend = rng.uniform(-0.35, 0.35)
        t = np.linspace(0, 1, 40)
        ang = a0 + bend * t
        dx = np.cos(ang) * L / 40
        dz = np.sin(ang) * L / 40
        pts = np.column_stack([x0 + np.cumsum(dx), z0 + np.cumsum(dz)])
        stems.append((pts, 0.012 * (1 - 0.7 * t) + 0.003))
        for i in range(3, 40, 2):
            tt = i / 40
            d = np.array([np.cos(ang[i]), np.sin(ang[i])])
            nrm = np.array([-d[1], d[0]])
            for side in (-1, 1):
                ln = 0.34 * L / 2.4 * (1 - tt) ** 0.7 * (0.6 + 0.4 * np.sin(PI * min(tt * 1.6, 1.0)))
                dv = nrm * side * 0.85 + d * 0.5
                dv /= np.linalg.norm(dv)
                Pc.append(pts[i] + dv * ln * 0.55)
                Pd.append(dv)
                Pl.append(ln * 0.55)
    Pc, Pd, Pl = np.array(Pc), np.array(Pd), np.array(Pl)
    fern = np.zeros(K)
    vein = np.zeros(K)
    dist, idx = cKDTree(Pc).query(q, k=3, distance_upper_bound=0.25, workers=-1)
    for j in range(3):
        ok = np.isfinite(dist[:, j])
        ii = idx[ok, j]
        rel = q[ok] - Pc[ii]
        al = np.sum(rel * Pd[ii], 1) / Pl[ii]
        ac = (rel[:, 0] * Pd[ii][:, 1] - rel[:, 1] * Pd[ii][:, 0]) / (Pl[ii] * 0.3)
        # a leaflet: lobed edges
        lob = 1 + 0.12 * np.sin(al * 9)
        m = 1 - smoothstep(0.82, 1.0, np.sqrt(al ** 2 + (ac / lob) ** 2))
        fern[ok] = np.maximum(fern[ok], m)
        vein[ok] = np.maximum(vein[ok], m * np.exp(-(ac / 0.12) ** 2))
    stem = groove(q, stems)
    fern = np.maximum(fern, stem) * cheeks(s)
    fcol = ramp(0.5 + 0.3 * N.fbm(p * 8, 2), [(0, "#3E7A22"), (1, "#7AB83E")])
    fcol = mix(fcol, hexc("#A8D068"), np.maximum(vein, stem) * 0.5)
    col = mix(col, fcol, fern)
    h = h + 0.006 * fern
    rgh = np.where(fern > 0.5, 0.55, rgh)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0, 1), _ones(s, 0))


@recipe("crystalstone")
def crystalstone(s, N):
    """Blue-grey stone with blue crystal shards breaking through it: each a
    six-sided prism cut by the face, lit from inside along its axis."""
    p = s.p
    rng = np.random.default_rng(N.seed + 4)
    rock = ramp(0.5 + 0.3 * N.fbm(p * 1.2, 3), [(0, "#545C6C"), (0.5, "#6E7686"), (1, "#8A92A2")])
    dk, lt = grain(s, N, 0.025, 0.08, 0.1, 0.4)
    rock = rock * (1 - 0.4 * dk + 0.2 * lt)[:, None]
    base = np.array([[-3.0, 0.2, -0.7], [-1.6, 0.2, 0.9], [0.1, 0.2, -0.4], [1.5, 0.2, 1.0], [2.9, 0.2, -0.8],
                     [-3.6, 0.05, 1.45], [3.7, 0.05, 1.3], [-0.8, 0.05, -1.5], [0.9, 0.05, 1.5]])
    base[:, 0] += rng.uniform(-0.25, 0.25, len(base))
    base[:, 2] += rng.uniform(-0.2, 0.2, len(base))
    C, D, Lh, Rr = [], [], [], []
    for b in base:
        out = np.array([rng.normal(0, 1), 0.0, rng.normal(0, 1)])
        out /= np.linalg.norm(out)
        up = np.array([0.0, 1.0, 0.0]) if b[1] > 0.1 else np.array([0.0, 0.0, np.sign(b[2])])
        for _ in range(int(rng.integers(3, 6))):
            d = up * rng.uniform(0.5, 1.0) + (out + rng.normal(0, 0.6, 3)) * rng.uniform(0.3, 0.8)
            d /= np.linalg.norm(d)
            L = rng.uniform(0.25, 0.55)
            C.append(b - up * 0.12 + rng.normal(0, 0.12, 3) * (1 - np.abs(up)))
            D.append(d)
            Lh.append(L)
            Rr.append(rng.uniform(0.06, 0.15))
    C, D, Lh, Rr = np.array(C), np.array(D), np.array(Lh), np.array(Rr)
    n = len(C)
    S, I = [], []
    for i in range(n):
        t = np.linspace(-Lh[i], Lh[i], max(3, int(2 * Lh[i] / 0.02)))
        S.append(C[i] + t[:, None] * D[i])
        I.append(np.full(len(t), i))
    S, I = np.concatenate(S), np.concatenate(I)
    dist, idx = cKDTree(S).query(p, distance_upper_bound=0.3, workers=-1)
    near = np.isfinite(dist)
    ci = I[np.where(near, idx, 0)]
    rel = p - C[ci]
    along = np.sum(rel * D[ci], 1)
    perp = rel - along[:, None] * D[ci]
    # a frame round each axis, for the hexagon's facets
    ref = np.where(np.abs(D[ci][:, 1:2]) < 0.9, np.array([[0.0, 1.0, 0.0]]), np.array([[1.0, 0.0, 0.0]]))
    e1 = ref - np.sum(ref * D[ci], 1, keepdims=True) * D[ci]
    e1 /= np.linalg.norm(e1, axis=1, keepdims=True)
    e2 = np.cross(D[ci], e1)
    th = np.arctan2(np.sum(perp * e2, 1), np.sum(perp * e1, 1)) + hash01(ci, N.seed) * PI
    sector = np.floor((th / (2 * PI) % 1.0) * 6)
    rad = np.linalg.norm(perp, axis=1) * np.cos(((th / (2 * PI) % 1.0) * 6 - sector - 0.5) * PI / 3)
    tipr = Rr[ci] * np.clip((Lh[ci] - np.abs(along)) / (0.9 * Rr[ci]), 0, 1)
    inside = (rad < tipr) & near
    u = np.where(inside, rad / np.maximum(tipr, 1e-6), 1.0)
    ft = hash01(ci * 11 + sector.astype(np.int64), N.seed + 2)
    ccol = ramp(0.2 + 0.35 * (1 - u) + 0.3 * ft, [(0, "#1E4A9A"), (0.4, "#3A7AD6"), (0.75, "#7EB8F4"), (1, "#D8F0FF")])
    m = inside * (1 - smoothstep(0.85, 1.0, u))
    halo = near * np.exp(-np.maximum(rad - tipr, 0) / 0.02) * (1 - m)
    rock = mix(rock, hexc("#9AA6BC"), halo * 0.4)
    col = mix(rock, ccol, m)
    fine = N.fbm(p * 40, 2)
    h = 0.0015 * fine + m * (0.006 + 0.008 * (1 - u)) + 0.002 * halo
    rgh = 0.8 * (1 - m) + m * (0.08 + 0.06 * ft)
    col, h, rgh = _stone(s, N, col, h, rgh, "#A4ACBA", chip=0.07, reach=0.08, dirt=0.2)
    emit = m * (0.3 + 0.7 * (1 - u) ** 2) * (0.5 + 0.5 * ft)
    return Out(col, h, rgh, _ones(s, 0), np.clip(emit, 0, 1), _tint("#8AC8FF"), 0.9)


@recipe("livingrock")
def livingrock(s, N):
    """Rough warm-grey rock shot through with veins of gold-bearing quartz;
    round nuggets of glowing gold in the rock beside them (the veins
    themselves don't glow: no glowing cracks)."""
    p = s.p
    lump = N.fbm(N.warp(p, 0.1, 0.8, 2) * 1.6, 4)
    rough_r = N.fbm(p * 7, 3)
    tone = N.fbm(p * 0.6, 3)
    rock = ramp(0.45 + 0.25 * tone + 0.2 * rough_r + 0.15 * lump,
                [(0, "#4A4236"), (0.5, "#6A6050"), (1, "#8A806C")])
    dk, lt = grain(s, N, 0.025, 0.1, 0.08, 0.4)
    rock = rock * (1 - 0.4 * dk + 0.2 * lt)[:, None]
    # veins: sheets through the rock, swelling and pinching
    vein = np.zeros(len(p))
    halo = np.zeros(len(p))
    rng = np.random.default_rng(N.seed + 5)
    w0 = N.warp(p, 0.35, 0.5, 3)
    edge = 0.012 * N.fbm(p * 9, 2)
    for k, (w_lo, w_hi) in enumerate(((0.004, 0.1), (0.003, 0.05))):
        nrm = np.array([rng.normal(0, 1), rng.normal(0, 0.3), rng.normal(0, 1)])
        nrm /= np.linalg.norm(nrm)
        d = np.abs(w0 @ nrm - rng.uniform(-0.8, 0.8)) + edge
        w = w_lo + (w_hi - w_lo) * smoothstep(-0.15, 0.5, N.fbm(p * 0.8 + k * 7.0, 2))
        vein = np.maximum(vein, 1 - smoothstep(w * 0.8, w, d))
        halo = np.maximum(halo, np.exp(-np.maximum(d - w, 0) / 0.05))
    g1, g2, gid, _ = N.cells(p, 0.05, 1.0)
    gt = hash01(gid, N.seed + 7)
    qn = N.fbm(p * 6, 2)
    qtz = ramp(0.5 + 0.4 * qn, [(0, "#A89C80"), (0.6, "#D4C8A8"), (1, "#ECE2C8")])
    gold = ramp(0.5 + 0.5 * gt, [(0, "#C8901E"), (1, "#FFD25A")])
    nug = (gt < 0.3) * (1 - smoothstep(0.3 + 1.2 * gt, 0.5 + 1.2 * gt, g1))
    nug = np.maximum(nug, (gt < 0.6) * smoothstep(0.3, 0.6, N.fbm(p * 2.2, 2)) * (1 - smoothstep(0.5, 0.9, g1)))
    # the veins are dull quartz, close to the rock: no bright line across the
    # stone (gold shows only in the round nuggets, not along the veins)
    del gold
    rock = mix(rock, hexc("#7A6A4E"), halo * (1 - vein) * 0.2)
    col = mix(rock, qtz * 0.85, vein * 0.45)
    h = 0.004 * rough_r + 0.009 * lump + vein * (0.002 + 0.002 * nug)
    rgh = 0.88 - 0.15 * vein
    col, h, rgh = _stone(s, N, col, h, rgh, "#9A907C", chip=0.08, reach=0.09, dirt=0.22)
    orb, oid = N.specks(p, 0.1, 0.25, 0.4)
    orb = orb * (1 - vein) * smoothstep(0.15, 0.6, halo) * (hash01(oid, N.seed + 9) < 0.8)
    col = mix(col, ramp(orb, [(0, "#C8901E"), (1, "#FFE08A")]), smoothstep(0.0, 0.35, orb))
    h = h + 0.002 * orb
    met = np.clip(orb * 0.8, 0, 1)
    emit = orb * (0.6 + 0.4 * hash01(oid, N.seed + 10))
    return Out(col, h, rgh, met, np.clip(emit, 0, 1), _tint("#FFC040"), 1.1)


@recipe("lightstone")
def lightstone(s, N):
    """Pale golden alabaster lit from within: big translucent grains, the
    light strongest at the heart of the stone and through the clearest
    grains, milky veils between."""
    p = s.p
    q = N.warp(p, 0.25, 0.5, 3)
    cloud = N.fbm(q * 1.4, 4)
    gt = 0.5 + 0.5 * N.fbm(q * 4.0, 3)
    clear = smoothstep(0.55, 0.9, gt) * smoothstep(-0.2, 0.3, cloud)
    veil = smoothstep(0.1, 0.8, N.fbm(N.warp(p, 0.3, 0.7, 2) * [0.8, 2.0, 1.4], 3))
    core = np.exp(-(np.sum((p * [0.5, 1.0, 0.9]) ** 2, 1) / 1.6))
    sp, _ = N.specks(p, 0.03, 0.12, 0.35)
    col = ramp(0.4 + 0.2 * cloud + 0.15 * gt + 0.25 * core, [(0, "#DCC28A"), (0.5, "#F4E2B0"), (1, "#FFF6DC")])
    col = mix(col, hexc("#FFFCF0"), veil * 0.4)
    col = mix(col, hexc("#C8A868"), smoothstep(0.4, 0.8, -cloud) * 0.35)
    col = mix(col, hexc("#FFFFF4"), sp * 0.5)
    border = np.zeros(len(p))
    h = 0.002 * cloud + 0.0004 * N.fbm(p * 50, 2)
    rgh = 0.3 + 0.12 * veil - 0.1 * clear
    col, h, rgh = _stone(s, N, col, h, rgh, "#FFF8E8", chip=0.06, reach=0.07, dirt=0.1)
    emit = np.clip(0.5 * core + 0.3 * clear * (0.4 + core) + 0.1 * veil + 0.3 * sp, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, _tint("#FFF0A8"), 0.8)


@recipe("shadowstone")
def shadowstone(s, N):
    """Purple-black stone, polished, with wisps of violet smoke caught deep
    inside it, curling through the stone; their thickest coils glow."""
    p = s.p
    base = ramp(0.5 + 0.3 * N.fbm(p * 0.9, 3), [(0, "#120E1A"), (0.5, "#221A2E"), (1, "#342842")])
    q = N.warp(p, 0.4, 0.6, 3)
    wisp = smoothstep(0.45, 0.95, N.ridged(q * [1.0, 2.2, 1.4], 4))
    body = smoothstep(-0.1, 0.6, N.fbm(q * 0.7, 2))
    smoke = wisp * body * (0.6 + 0.4 * smoothstep(-0.3, 0.5, N.fbm(p * 3, 2)))
    col = mix(base, hexc("#4A3272"), smoke * 0.55)
    col = mix(col, hexc("#8A6AC0"), smoothstep(0.6, 1.0, smoke) * 0.25)
    # a few natural fractures, dark, healed
    c1, c2, _, _ = N.cells(N.warp(p, 0.1, 1.2, 2), 1.4, 0.9)
    frac = (1 - smoothstep(0.003, 0.008, (c2 - c1) * 0.7)) * smoothstep(0.3, 0.6, N.fbm(p, 2))
    col = mix(col, hexc("#06040A"), frac * 0.7)
    h = 0.0003 * N.fbm(p * 30, 2) - 0.002 * frac
    rgh = 0.18 + 0.1 * N.fbm(p * 4, 2)
    col, h, rgh = _stone(s, N, col, h, rgh, "#4A3A5E", chip=0.06, reach=0.07, dirt=0.1)
    emit = smoothstep(0.35, 1.0, smoke) * 0.4
    return Out(col, h, rgh, _ones(s, 0), emit, _tint("#8A4AFF"), 0.9)


@recipe("cursedstone")
def cursedstone(s, N):
    """Dark plum stone broken into blocky plates, cinnabar grains in it, and
    a carved eye whose crimson iris and grooves glow."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    kk = fit_scale(q, w, 1.5)
    q = q / kk
    lump = N.fbm(N.warp(p, 0.1, 0.8, 2) * 1.8, 4)
    col = ramp(0.45 + 0.25 * N.fbm(p * 0.8, 3) + 0.2 * lump, [(0, "#24182A"), (0.5, "#3A2A3A"), (1, "#54404E")])
    dk, lt = grain(s, N, 0.025, 0.1, 0.06, 0.4)
    col = col * (1 - 0.4 * dk + 0.2 * lt)[:, None]
    cin, _ = N.specks(p, 0.035, 0.08, 0.35)
    col = mix(col, hexc("#9A1E2E"), cin * 0.5)
    gap = np.ones(len(p))
    # the eye: an almond, its iris, a slit pupil, a broken ring and marks round it
    W, Hh = 1.05, 0.5
    xs = np.linspace(-W, W, 60)
    up = np.column_stack([xs, Hh * (1 - (xs / W) ** 2) ** 0.9])
    dn = np.column_stack([xs, -Hh * (1 - (xs / W) ** 2) ** 0.9])
    rr, th = polar(q)
    ring = [(arc((0, 0), 1.45, a + 0.12, a + PI / 3 - 0.12), 0.03) for a in np.arange(6) * PI / 3]
    ticks = [(np.array([[np.cos(a) * 1.15, np.sin(a) * 1.15], [np.cos(a) * 1.32, np.sin(a) * 1.32]]), 0.025)
             for a in np.arange(12) * PI / 6 + PI / 12]
    g_eye = kgroove(q, kk, [(up, 0.035), (dn, 0.035), (arc((0, 0), 0.34), 0.03)]) * w
    g_ring = kgroove(q, kk, ring + ticks) * w
    g = np.maximum(g_eye, g_ring)
    iris = (1 - smoothstep(0.3, 0.33, rr)) * w
    pupil = (1 - smoothstep(0.045, 0.06, np.abs(q[:, 0]) / np.sqrt(np.clip(1 - (q[:, 1] / 0.3) ** 2, 0.01, 1)))) * iris
    icol = ramp(rr / 0.33, [(0, "#FF8AA0"), (0.5, "#E8304E"), (1, "#7A0E22")])
    col = mix(col, icol, iris)
    col = mix(col, hexc("#12040A"), pupil)
    h = 0.006 * lump + 0.0012 * N.fbm(p * 25, 2) - 0.004 * iris * (1 - rr / 0.33)
    rgh = 0.8 - 0.5 * iris
    col, h, rgh = carved(col, h, rgh, g, cut="#1A0810", depth=0.009, k=0.6)
    glow = smoothstep(0.3, 0.9, g_eye) + 0.45 * smoothstep(0.3, 0.9, g_ring)
    col = mix(col, hexc("#FF3A6A"), glow * 0.65)
    col, h, rgh = _stone(s, N, col, h, rgh, "#5A4656", chip=0.08, reach=0.09, dirt=0.15)
    emit = np.clip(glow * 0.85 + iris * (1 - pupil) * (0.5 + 0.5 * (1 - rr / 0.33)) + cin * 0.15, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, _tint("#FF3A6A"), 1.4)


def spiral_flame(r: float = 0.52, H: float = 1.35) -> list:
    """A flame: a round bulb drawing up into a tip that bends like a
    flicker, and a spiral curling in the bulb whose tail rises into the
    flame. Drawn tip up (toward -z on the slab)."""
    ys = np.linspace(-r, H, 90)
    w = np.where(ys < 0, r * np.sqrt(np.clip(1 - (ys / r) ** 2, 0, 1)), r * np.clip(1 - ys / H, 0, 1) ** 1.25)
    w = w * (1 + 0.12 * np.sin(np.clip(ys, 0, None) / H * 2.2 * PI) * (ys > 0))
    xc = 0.2 * r * np.sin(np.clip(ys / H, 0, 1) * PI * 1.2) * np.clip(ys / H, 0, 1) * 2.2
    left = np.column_stack([xc - w, ys])
    right = np.column_stack([xc + w, ys])
    outline = np.vstack([left[::-1], right])
    t = np.linspace(0, 1, 120)
    th = -t * 3.6 * PI
    rad = 0.04 + 0.56 * r * t
    sp = np.column_stack([np.cos(th) * rad, np.sin(th) * rad])
    end = sp[-1]
    tail_y = np.linspace(end[1], 0.62 * H, 14)[1:]
    tail = np.column_stack([np.interp(tail_y, ys, xc) + (end[0] - np.interp(end[1], ys, xc)) * np.linspace(1, 0, 13) ** 2,
                            tail_y])
    curl = np.vstack([sp, tail])
    lw = np.concatenate([0.016 + 0.02 * t, np.linspace(0.036, 0.008, 13)])
    shift = -(H - r) / 2
    out = []
    for pts, wd in ((outline, 0.034), (curl, lw)):
        pts = pts.copy()
        pts[:, 1] = -(pts[:, 1] + shift)
        out.append((pts, wd))
    return out


@recipe("spiritstone")
def spiritstone(s, N):
    """Blue-grey stone with a spirit flame inlaid in gold: a spiral curling
    up into a tongue of flame; the gold glows warm."""
    p = s.p
    q = planar(s)
    kk = fit_scale(q, cheeks(s), 0.98)
    q = q / kk
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.1, 3), [(0, "#46547E"), (0.5, "#5A6A9A"), (1, "#7684B2")])
    dk, lt = grain(s, N, 0.025, 0.08, 0.1, 0.4)
    col = col * (1 - 0.35 * dk + 0.25 * lt)[:, None]
    cl = smoothstep(0.3, 0.9, N.fbm(p * 0.7, 3))
    col = mix(col, hexc("#8E9CC4"), cl * 0.25)
    g = kgroove(q, kk, spiral_flame()) * cheeks(s)
    h = 0.0012 * N.fbm(p * 30, 2)
    rgh = 0.7 + 0.0 * h
    col, h, rgh = _stone(s, N, col, h, rgh, "#9AA6C8", chip=0.07, reach=0.08, dirt=0.18)
    inl = smoothstep(0.05, 0.25, g)
    goldc = ramp(0.5 + 0.4 * N.fbm(p * 12, 2), [(0, "#C88A2A"), (1, "#FFD88A")])
    col = mix(col, goldc, inl)
    h = h - 0.002 * inl
    rgh = rgh * (1 - inl) + 0.25 * inl
    met = inl * 0.9
    emit = inl * (0.55 + 0.45 * g)
    return Out(col, h, rgh, met, np.clip(emit, 0, 1), _tint("#FFC86A"), 1.1)


@recipe("enchantedstone")
def enchantedstone(s, N):
    """Violet stone glittering with mica, a magic circle cut into it: rings,
    a six-pointed star and runes between the rings, glowing."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    kk = fit_scale(q, w, 1.45)
    q = q / kk
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.0, 3), [(0, "#3E2666"), (0.5, "#5A3A8A"), (1, "#7A58AA")])
    vn = smoothstep(0.55, 0.95, N.ridged(N.warp(p, 0.2, 0.8, 2) * 1.2, 3))
    col = mix(col, hexc("#2E1A4E"), vn * 0.4)
    g_, gt = N.specks(p, 0.03, 0.25, 0.3)
    col = mix(col, hexc("#C8B0F0"), g_ * 0.4)
    strokes = [(arc((0, 0), 1.42), 0.028), (arc((0, 0), 1.3), 0.02), (arc((0, 0), 0.86), 0.026),
               (arc((0, 0), 0.22), 0.02)]
    for k in (0, 1):
        tri = [(np.cos(a) * 0.86, np.sin(a) * 0.86) for a in np.arange(4) * 2 * PI / 3 + PI / 2 + k * PI]
        strokes.append((np.array(tri), 0.022))
    rng = np.random.default_rng(N.seed + 3)
    for a in np.arange(10) * 2 * PI / 10:
        c = (np.cos(a) * 1.08, np.sin(a) * 1.08)
        for st in glyph(int(rng.integers(len(GLYPHS))), c, 0.26, a - PI / 2):
            strokes.append((st, 0.016))
    g = kgroove(q, kk, strokes) * w
    h = 0.001 * N.fbm(p * 30, 2) - 0.002 * vn
    rgh = 0.6 - 0.25 * g_
    col, h, rgh = carved(col, h, rgh, g, cut="#1E0E30", depth=0.008, k=0.6)
    glow = smoothstep(0.25, 0.9, g)
    col = mix(col, hexc("#E0A8FF"), glow * 0.7)
    col, h, rgh = _stone(s, N, col, h, rgh, "#8A6AB4", chip=0.07, reach=0.08, dirt=0.14)
    emit = np.clip(glow + g_ * gt * 0.25, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, _tint("#C86AFF"), 1.3)


# a second set of glyphs: rounder signs (eyes, suns, waves) for glyph columns
ROUND_GLYPHS = [
    [((0, 0.2), (0.6, 0.2)), ((0.3, 0.2), (0.3, 1.0)), ((0.05, 0.75), (0.55, 0.75))],
    [((0, 0), (0.3, 0.35)), ((0.3, 0.35), (0.6, 0)), ((0.3, 0.35), (0.3, 1.0)), ((0.0, 1.0), (0.6, 1.0))],
    [((0, 0.5), (0.15, 0.7)), ((0.15, 0.7), (0.3, 0.5)), ((0.3, 0.5), (0.45, 0.7)), ((0.45, 0.7), (0.6, 0.5)),
     ((0, 0.15), (0.15, 0.35)), ((0.15, 0.35), (0.3, 0.15)), ((0.3, 0.15), (0.45, 0.35)), ((0.45, 0.35), (0.6, 0.15))],
    [((0, 0), (0.6, 0)), ((0.6, 0), (0.6, 1.0)), ((0.6, 1.0), (0, 1.0)), ((0.15, 0.5), (0.45, 0.5))],
    [((0.3, 0), (0.3, 0.6)), ((0.3, 0.6), (0, 1.0)), ((0.3, 0.6), (0.6, 1.0)), ((0.1, 0.25), (0.5, 0.25))],
]


@recipe("glyphstone")
def glyphstone(s, N):
    """A dark stone tablet, finely polished, columns of glyphs cut down it
    between ruled lines; the glyphs glow blue, some faded."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    col = ramp(0.5 + 0.25 * N.fbm(p * 0.8, 3), [(0, "#34344C"), (0.5, "#4A4A6A"), (1, "#606284")])
    fine = N.fbm(p * 60, 2)
    col *= (1 + 0.03 * fine)[:, None]
    rng = np.random.default_rng(N.seed + 3)
    strokes, rules = [], []
    gl = GLYPHS + ROUND_GLYPHS
    colx = np.arange(-3.3, 3.31, 0.55)
    for cx in colx:
        if abs(cx) < 0.3:
            continue
        for cz in np.arange(-1.12, 1.13, 0.45):
            if rng.random() < 0.12:
                continue
            for st in glyph(int(rng.integers(len(gl))), (cx + rng.uniform(-0.02, 0.02), cz), 0.3, 0.0, gl):
                strokes.append((st, 0.017))
        rules.append((np.array([[cx + 0.275, -1.4], [cx + 0.275, 1.4]]), 0.008))
    rules.append((np.array([[-3.6, -1.42], [3.6, -1.42]]), 0.01))
    rules.append((np.array([[-3.6, 1.42], [3.6, 1.42]]), 0.01))
    g = groove(q, strokes) * w
    r = groove(q, rules) * w
    life = smoothstep(-0.45, 0.35, N.fbm(np.column_stack([q[:, 0] * 1.4, q[:, 1] * 0.5, np.zeros(len(q))]), 2))
    h = 0.0003 * fine
    rgh = 0.32 + 0.04 * fine
    col, h, rgh = carved(col, h, rgh, np.maximum(g, r * 0.8), cut="#16161E", depth=0.008, k=0.6)
    glow = smoothstep(0.3, 0.9, g) * (0.25 + 0.75 * life)
    col = mix(col, hexc("#A8CCFF"), glow * 0.7)
    col, h, rgh = _stone(s, N, col, h, rgh, "#7A7C98", chip=0.06, reach=0.07, dirt=0.15)
    return Out(col, h, rgh, _ones(s, 0), glow, _tint("#8AB8FF"), 1.2)


@recipe("arcanestone")
def arcanestone(s, N):
    """Dark indigo stone, crystalline and glittering, a circle of runes cut
    round its face, turned to follow it, and one great rune in the middle;
    the runes glow violet."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    kk = fit_scale(q, w, 1.45)
    q = q / kk
    col = ramp(0.5 + 0.3 * N.fbm(p * 0.9, 3), [(0, "#2A1E58"), (0.5, "#4A3A8A"), (1, "#6656A8")])
    cl = smoothstep(0.2, 0.9, N.fbm(N.warp(p, 0.3, 0.6, 2) * 0.9, 3))
    col = mix(col, hexc("#6A4AB0"), cl * 0.3)
    sp, st = N.specks(p, 0.025, 0.22, 0.3)
    col = mix(col, hexc("#B8A8FF"), sp * 0.45)
    rng = np.random.default_rng(N.seed + 3)
    strokes = [(arc((0, 0), 0.82), 0.012), (arc((0, 0), 1.4), 0.012)]
    for a in np.arange(14) * 2 * PI / 14:
        for g_ in glyph(int(rng.integers(len(GLYPHS))), (np.cos(a) * 1.11, np.sin(a) * 1.11), 0.34, a - PI / 2):
            strokes.append((g_, 0.02))
    for g_ in glyph(5, (0.0, 0.0), 0.9, 0.0):
        strokes.append((g_, 0.034))
    g = kgroove(q, kk, strokes) * w
    h = 0.0008 * N.fbm(p * 30, 2)
    rgh = 0.55 - 0.3 * sp
    col, h, rgh = carved(col, h, rgh, g, cut="#140C2A", depth=0.009, k=0.6)
    glow = smoothstep(0.3, 0.9, g)
    col = mix(col, hexc("#D4B8FF"), glow * 0.7)
    col, h, rgh = _stone(s, N, col, h, rgh, "#7A6AB8", chip=0.07, reach=0.08, dirt=0.12)
    emit = np.clip(glow + sp * st * 0.3, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, _tint("#B88AFF"), 1.3)


@recipe("soulstone")
def soulstone(s, N):
    """Dark magenta stone with a heart-shaped core of rose crystal set deep
    in it, glowing from its middle out, and pink flecks scattered round."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    kk = fit_scale(q, w, 1.0)
    q = q / kk
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.0, 3), [(0, "#2E1030"), (0.5, "#5A2A5A"), (1, "#7A4278")])
    mot = smoothstep(0.3, 0.9, N.fbm(N.warp(p, 0.3, 0.7, 2) * 1.1, 3))
    col = mix(col, hexc("#1E0A22"), mot * 0.4)
    fl, fid = N.specks(p, 0.04, 0.04, 0.3)
    ft = hash01(fid, N.seed + 9)
    col = mix(col, hexc("#E87ACC"), fl * 0.4)
    # the heart: how far out along its own shape each texel is (1 on its rim)
    a = np.linspace(0, 2 * PI, 400, endpoint=False)
    hx = 16 * np.sin(a) ** 3 / 17
    hy = -(13 * np.cos(a) - 5 * np.cos(2 * a) - 2 * np.cos(3 * a) - np.cos(4 * a)) / 17
    c0 = np.array([0.0, -0.1])
    ha = np.arctan2(hy - c0[1], hx - c0[0])
    hr = np.hypot(hx - c0[0], hy - c0[1])
    order = np.argsort(ha)
    S = 0.95
    r, th = polar(q / S, c0)
    t = r / np.interp(th, ha[order], hr[order], period=2 * PI)
    t = t + 0.03 * N.fbm(p * 6, 2)
    core = (1 - smoothstep(0.96, 1.0, t)) * w
    rim = np.exp(-((t - 1.04) / 0.04) ** 2) * w
    hcol = ramp(t, [(0, "#FFE0F6"), (0.3, "#FF8AE0"), (0.7, "#D03AA0"), (1, "#6A1050")])
    facets, _, fid, _ = N.cells(p, 0.12, 0.9)
    hcol = hcol * (0.85 + 0.25 * hash01(fid, N.seed + 3))[:, None]
    col = mix(col, hexc("#140612"), rim * 0.7)
    col = mix(col, hcol, core)
    h = 0.0012 * N.fbm(p * 25, 2) - 0.006 * rim + core * (0.004 * (1 - t))
    rgh = 0.6 * (1 - core) + core * 0.08 - 0.2 * fl
    col, h, rgh = _stone(s, N, col, h, rgh, "#8A5A88", chip=0.07, reach=0.08, dirt=0.14)
    emit = np.clip(core * np.clip(1 - t, 0, 1) ** 0.7 + fl * ft * 0.4, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, _tint("#FF6AD8"), 1.4)


@recipe("sealstone")
def sealstone(s, N):
    """Pale stone with a binding seal cut into it and filled with red
    lacquer: a double ring, a square turned in it, a sign in the middle and
    bars binding it to the edges; the lacquer worn in places."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    kk = fit_scale(q, w, 1.15)
    q = q / kk
    col = ramp(0.5 + 0.3 * N.fbm(p * 0.9, 3), [(0, "#CCBCAA"), (0.5, "#E8D8C8"), (1, "#F6EEE4")])
    dk, lt = grain(s, N, 0.025, 0.05, 0.1, 0.3)
    col = col * (1 - 0.3 * dk + 0.08 * lt)[:, None]
    c1, c2, _, _ = N.cells(N.warp(p, 0.1, 1.2, 2), 1.5, 0.9)
    crack = (1 - smoothstep(0.002, 0.006, (c2 - c1) * 0.75)) * smoothstep(0.2, 0.5, N.fbm(p * 0.8, 2))
    col = mix(col, hexc("#8A7A6A"), crack * 0.6)
    sq = [(np.cos(a) * 0.8, np.sin(a) * 0.8) for a in np.arange(5) * PI / 2 + PI / 4]
    strokes = [(arc((0, 0), 1.1), 0.035), (arc((0, 0), 0.98), 0.02), (np.array(sq), 0.026),
               (arc((0, 0), 0.4), 0.022)]
    sign = [[(-0.22, -0.25), (0.22, -0.25)], [(0.0, -0.25), (0.0, 0.28)], [(-0.2, 0.05), (0.2, 0.05)],
            [(-0.16, 0.28), (0.16, 0.28)]]
    strokes += [(np.array(st), 0.024) for st in sign]
    for a in np.arange(4) * PI / 2:
        d = np.array([np.cos(a), np.sin(a)])
        strokes.append((np.array([d * 1.1, d * np.array([3.7, 1.55])]), 0.02))
    for a in np.arange(8) * PI / 4 + PI / 8:
        d = np.array([np.cos(a), np.sin(a)])
        strokes.append((np.array([d * 0.98, d * 1.1]), 0.014))
    g = kgroove(q, kk, strokes) * w
    h = 0.001 * N.fbm(p * 30, 2) - 0.003 * crack
    rgh = 0.75 + 0.0 * h
    col, h, rgh = carved(col, h, rgh, g, cut="#5A3A30", depth=0.008, k=0.4)
    keep = smoothstep(-0.55, -0.1, N.fbm(p * 2.2, 2))
    lac = smoothstep(0.15, 0.4, g) * keep
    col = mix(col, ramp(0.5 + 0.4 * N.fbm(p * 10, 2), [(0, "#9A1A22"), (1, "#E04A4A")]), lac)
    rgh = rgh * (1 - lac) + 0.3 * lac
    col, h, rgh = _stone(s, N, col, h, rgh, "#FFF6EC", chip=0.07, reach=0.08, dirt=0.18)
    return Out(col, h, rgh, _ones(s, 0), lac * 0.6, _tint("#FF6A6A"), 0.8)


@recipe("dreamstone")
def dreamstone(s, N):
    """Soft periwinkle stone with puffy white clouds drifting in it and a
    crescent moon of mother-of-pearl set in, glowing pale; a few stars."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    col = ramp(0.5 + 0.3 * N.fbm(p * 0.7, 3), [(0, "#6A78BC"), (0.5, "#8A9AD8"), (1, "#AAB8EC")])
    # clouds: rows of round billows on a flat base, shaded top to bottom
    rng = np.random.default_rng(N.seed + 5)
    puffs = []
    for cx, cz, L in ((-2.6, -0.7, 1.5), (0.1, 0.85, 1.7), (2.7, -0.35, 1.3), (-1.2, 1.15, 0.9), (1.7, -1.25, 0.9)):
        nb = int(L / 0.22) + 2
        xs = np.linspace(cx - L / 2, cx + L / 2, nb)
        for i, x in enumerate(xs):
            rr = (0.16 + 0.16 * np.sin(PI * (i + 0.5) / nb)) * rng.uniform(0.85, 1.15) * min(1.0, L / 1.2 + 0.3)
            puffs.append((x, cz - rr * 0.3, rr))
    puffs = np.array(puffs)
    d, i = cKDTree(puffs[:, :2]).query(q, k=4, distance_upper_bound=0.6, workers=-1)
    cloud = np.zeros(len(q))
    shade = np.zeros(len(q))
    for j in range(4):
        ok = np.isfinite(d[:, j])
        ii = i[ok, j]
        rr = puffs[ii, 2]
        u = d[ok, j] / rr
        m = 1 - smoothstep(0.85, 1.0, u)
        # the flat underside of a cloud
        base = puffs[ii, 1] + rr * 0.55
        m = m * (1 - smoothstep(-0.02, 0.02, q[ok, 1] - base))
        sh = np.clip(1 - u, 0, 1) * 0.5 + 0.5 * np.clip((base - q[ok, 1]) / (2 * rr), 0, 1)
        better = m > cloud[ok]
        idx = np.nonzero(ok)[0]
        cloud[idx[better]] = m[better]
        shade[idx[better]] = sh[better]
    cloud = cloud * w * (0.8 + 0.2 * smoothstep(-0.3, 0.3, N.fbm(p * 3, 2)))
    ccol = ramp(shade, [(0, "#B8C4EC"), (0.5, "#E4EAFA"), (1, "#FFFFFF")])
    col = mix(col, ccol, cloud * 0.9)
    # the moon
    mc = np.array([-0.2, -0.15])
    r1, _ = polar(q, mc)
    r2, _ = polar(q, mc + np.array([0.24, -0.16]))
    moon = (1 - smoothstep(0.52, 0.55, r1)) * smoothstep(0.42, 0.45, r2) * w
    pearl = 0.5 + 0.5 * N.fbm(p * [3, 3, 3], 3)
    mcol = mix(ramp(pearl, [(0, "#DCD8F4"), (1, "#FFFFFF")]), hexc("#F4E8FF"), smoothstep(0.4, 0.8, pearl) * 0.4)
    rim = np.exp(-((r1 - 0.56) / 0.012) ** 2) * smoothstep(0.42, 0.45, r2) * w
    col = mix(col, hexc("#4A5294"), rim * 0.5)
    col = mix(col, mcol, moon)
    st, stt = N.specks(p, 0.06, 0.12, 0.25)
    st = st * (1 - cloud) * (1 - moon)
    col = mix(col, hexc("#F4F4FF"), st * 0.7)
    h = 0.0008 * N.fbm(p * 20, 2) + 0.006 * cloud * (0.5 + 0.5 * shade) + 0.004 * moon - 0.004 * rim
    rgh = 0.6 - 0.2 * cloud - 0.45 * moon
    col, h, rgh = _stone(s, N, col, h, rgh, "#C4CCF4", chip=0.06, reach=0.07, dirt=0.1)
    emit = np.clip(moon * (0.6 + 0.4 * pearl) + st * stt * 0.8 + cloud * 0.1, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, _tint("#E8E8FF"), 1.0)


@recipe("timewornrelic")
def timewornrelic(s, N):
    """A worn tan stone tablet with a clock face cut in: rings, hour marks,
    two hands and a boss; traces of gilding left in the cuts; weathered,
    pitted and spotted with lichen."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    kk = fit_scale(q, w, 1.42)
    q = q / kk
    col = ramp(0.5 + 0.3 * N.fbm(p * 1.0, 3), [(0, "#7A6A4E"), (0.5, "#9A8A6A"), (1, "#B8A888")])
    gr = N.fbm(p * 120, 2)
    col *= (1 + 0.06 * gr)[:, None]
    pit, _ = N.specks(p, 0.05, 0.07, 0.45)
    pit2, _ = N.specks(p, 0.14, 0.04, 0.4)
    pit = np.maximum(pit, pit2)
    col = mix(col, col * 0.65, pit * 0.7)
    ero = smoothstep(0.2, 0.8, N.fbm(p * 2.5, 3))
    strokes = [(arc((0, 0), 1.38), 0.03), (arc((0, 0), 1.24), 0.018), (arc((0, 0), 0.55), 0.02)]
    for k in range(12):
        a = k * PI / 6
        d = np.array([np.cos(a), np.sin(a)])
        t = np.array([-d[1], d[0]])
        n = 3 if k % 3 == 0 else 1
        for j in range(n):
            o = (j - (n - 1) / 2) * 0.06
            strokes.append((np.array([d * 0.9 + t * o, d * 1.16 + t * o]), 0.022 if n == 3 else 0.02))
    for a, L, wd in ((PI * 0.82, 0.62, 0.04), (PI * 1.7, 1.0, 0.03)):
        d = np.array([np.cos(a), np.sin(a)])
        t = np.array([-d[1], d[0]])
        strokes.append((np.array([-d * 0.12, d * L * 0.7, d * L]), np.array([wd, wd, 0.008])))
        strokes.append((np.array([d * L * 0.55 + t * 0.06, d * L * 0.7, d * L * 0.55 - t * 0.06]), 0.016))
    g = kgroove(q, kk, strokes) * w * (0.55 + 0.45 * (1 - ero))
    rr, _ = polar(q)
    boss = (1 - smoothstep(0.08, 0.1, rr)) * w
    h = 0.002 * gr * 0.5 - 0.006 * pit - 0.002 * ero + 0.004 * boss
    rgh = 0.85 + 0.0 * h
    col, h, rgh = carved(col, h, rgh, g, cut="#3A3022", depth=0.009, k=0.5)
    gild = smoothstep(0.4, 0.9, g) * smoothstep(-0.2, 0.4, N.fbm(p * 3, 2))
    gold = ramp(0.5 + 0.5 * N.fbm(p * 20, 2), [(0, "#A87A22"), (1, "#F2CC66")])
    col = mix(col, gold, np.maximum(gild, boss * 0.8) * 0.85)
    rgh = rgh * (1 - gild) + 0.3 * gild
    met = np.maximum(gild, boss * 0.8) * 0.85
    col, h, rgh = _stone(s, N, col, h, rgh, "#C8B898", chip=0.09, reach=0.11, dirt=0.3)
    lm, lid = N.specks(p, 0.09, 0.15, 0.55)
    lc = np.where((hash01(lid, N.seed + 8) < 0.6)[:, None], hexc("#A8A884"), hexc("#D0A040"))
    col = mix(col, lc, lm * 0.5 * (1 - gild))
    emit = np.clip(gild * 0.5 + boss * 0.4, 0, 1)
    return Out(col, h, rgh, met, emit, _tint("#FFD86A"), 0.5)


@recipe("abyssalstone")
def abyssalstone(s, N):
    """Dark violet stone in slow swirling layers, an eye carved into it:
    a round eye with a glowing iris and a black slit, a ring of spikes
    round it and tentacles curling off into the stone."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    kk = fit_scale(q, w, 1.4)
    q = q / kk
    sw = N.fbm(N.warp(p, 0.45, 0.6, 3) * 1.0, 3)
    col = ramp(0.5 + 0.35 * sw, [(0, "#1A0A24"), (0.5, "#3A1A4A"), (1, "#5A2E6E")])
    lay = np.sin(sw * 18) * 0.5 + 0.5
    col = mix(col, hexc("#24102E"), smoothstep(0.7, 1.0, lay) * 0.35)
    rr, th = polar(q)
    W, Hh = 0.8, 0.5
    xs = np.linspace(-W, W, 50)
    up = np.column_stack([xs, Hh * (1 - (xs / W) ** 2) ** 0.75])
    dn = np.column_stack([xs, -Hh * (1 - (xs / W) ** 2) ** 0.75])
    strokes = [(up, 0.03), (dn, 0.03), (arc((0, 0), 1.0), 0.022)]
    for k in range(16):
        a = k * PI / 8
        d = np.array([np.cos(a), np.sin(a)])
        t = np.array([-d[1], d[0]])
        L = 1.36 if k % 2 == 0 else 1.22
        strokes.append((np.array([d * 1.04 + t * 0.07, d * L, d * 1.04 - t * 0.07]), 0.018))
    for k, a0 in enumerate((PI / 4, 3 * PI / 4, 5 * PI / 4, 7 * PI / 4)):
        sgn = 1 if k % 2 == 0 else -1
        t = np.linspace(0, 1, 60)
        a = a0 + sgn * 1.9 * t ** 1.4
        r = 1.45 + 1.0 * t - 0.6 * t ** 3
        base = np.column_stack([np.cos(a0) * r * 1.6, np.sin(a0) * r * 0.75])
        curl = np.column_stack([np.cos(a), np.sin(a)]) * (0.35 * (1 - t) + 0.05)[:, None]
        path = base * np.array([1.0, 1.0]) + curl - np.column_stack([np.cos(a0), np.sin(a0)]) * 0.35
        strokes.append((path, 0.035 * (1 - t) + 0.006))
    g = kgroove(q, kk, strokes) * w
    iris = (1 - smoothstep(0.27, 0.3, rr)) * w
    slit = (1 - smoothstep(0.04, 0.055, np.abs(q[:, 0]) / np.sqrt(np.clip(1 - (q[:, 1] / 0.28) ** 2, 0.01, 1)))) * iris
    icol = ramp(rr / 0.3, [(0, "#F4D0FF"), (0.5, "#C83AFF"), (1, "#5A0E86")])
    col = mix(col, icol, iris)
    col = mix(col, hexc("#06020A"), slit)
    h = 0.001 * N.fbm(p * 25, 2) + 0.002 * lay - 0.004 * iris * (1 - rr / 0.3)
    rgh = 0.4 - 0.25 * iris
    col, h, rgh = carved(col, h, rgh, g, cut="#0E0414", depth=0.009, k=0.6)
    glow = smoothstep(0.3, 0.9, g)
    col = mix(col, hexc("#D88AFF"), glow * 0.6)
    col, h, rgh = _stone(s, N, col, h, rgh, "#6A4A7A", chip=0.07, reach=0.08, dirt=0.12)
    emit = np.clip(glow * 0.8 + iris * (1 - slit), 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, _tint("#C83AFF"), 1.4)


# =================================================================== metal


@recipe("iron")
def iron(s, N):
    """Forged iron plate: broad shallow hammer marks over blue-black mill
    scale, a rivet at each corner."""
    p = s.p
    q = N.warp(p, 0.03, 2.0, 2)
    d1, d2, ids, cen = N.cells(q, 0.24, 0.85)
    dimple = d1 ** 2
    depth = 0.4 + 0.6 * hash01(ids, N.seed + 3)
    mott = N.fbm(p * [0.9, 2.2, 1.4], 3)
    col = ramp(0.5 + 0.3 * mott - 0.12 * (dimple - 0.5), [(0, "#4C4E56"), (0.5, "#6E717A"), (1, "#8E919A")])
    blue = smoothstep(0.2, 0.75, N.fbm(p * 1.3, 3))
    col = mix(col, hexc("#3A4050"), blue * 0.45)
    fine = N.fbm(p * 70, 2)
    h = 0.009 * depth * dimple + 0.0005 * fine
    rgh = 0.46 + 0.14 * blue + 0.05 * fine - 0.06 * (1 - dimple)
    q2 = planar(s)
    head, rim, _ = domes(q2, [(sx * 3.62, sz * 1.3) for sx in (-1, 1) for sz in (-1, 1)], 0.1)
    head, rim = head * cheeks(s), rim * cheeks(s)
    col = mix(col, ramp(head, [(0, "#4A4C54"), (1, "#8C8F98")]), (head > 0) * 0.9)
    col = mix(col, hexc("#24262C"), rim * 0.6)
    h = h + 0.014 * np.sqrt(head) - 0.002 * rim
    rgh = rgh - 0.12 * head
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, 0.9 - 0.15 * blue, dull="#5A3A2A", dull_k=0.08)
    return Out(col, h, rgh, met)


@recipe("copper")
def copper(s, N):
    """Rolled copper planished with a small hammer: shallow overlapping
    facets, a warm polish in streaks, verdigris creeping in from the edges
    behind a band of brown oxide."""
    p = s.p
    d1, d2, ids, _ = N.cells(N.warp(p, 0.012, 4.0, 1), 0.15, 0.9)
    plan = d1 ** 2
    ft = hash01(ids, N.seed + 2)
    crest = 1 - smoothstep(0.0, 0.1, d2 - d1)
    ang = np.radians(35)
    u = p[:, 0] * np.cos(ang) + p[:, 2] * np.sin(ang)
    v = -p[:, 0] * np.sin(ang) + p[:, 2] * np.cos(ang)
    streak = N.fbm(np.column_stack([u * 0.6, p[:, 1] * 6, v * 7]), 3)
    tone = N.fbm(p * 0.6, 3)
    col = ramp(0.5 + 0.2 * tone - 0.16 * plan + 0.07 * streak + 0.08 * (ft - 0.5),
               [(0, "#86391E"), (0.45, "#BE6038"), (0.75, "#D8825A"), (1, "#F0A684")])
    ox = smoothstep(0.25, 0.8, N.fbm(p * 1.1, 3))
    col = mix(col, hexc("#7A3A26"), ox * 0.35)
    col = mix(col, hexc("#F2B08A"), crest * 0.3)
    h = 0.009 * plan + 0.0015 * crest + 0.0003 * N.fbm(p * 90, 2)
    rgh = 0.26 + 0.1 * plan + 0.12 * ox - 0.06 * streak
    # verdigris from the edges, a brown band ahead of it
    reach = 0.22 * smoothstep(0.0, 0.7, N.fbm(p * 0.9, 2))
    e = s.edge + 0.03 * N.fbm(p * 14, 3)
    verd = (1 - smoothstep(0.3 * reach, reach + 0.01, e)) * smoothstep(0.02, 0.06, reach)
    # and in the deepest of the hammer marks
    verd = np.maximum(verd, smoothstep(0.7, 0.95, plan) * smoothstep(0.3, 0.6, N.fbm(p * 2.2, 2)) * 0.8)
    band = (1 - smoothstep(reach, reach * 1.6, e)) * (1 - verd)
    gr = N.fbm(p * 60, 2)
    vcol = ramp(0.5 + 0.5 * gr, [(0, "#2E6450"), (0.5, "#4A8A72"), (1, "#7EB49C")])
    col = mix(col, hexc("#5A2E1E"), band * 0.55)
    col = mix(col, vcol, verd * 0.9)
    h = h + verd * (0.002 + 0.002 * gr)
    rgh = rgh + band * 0.2 + verd * (0.85 - rgh)
    met = 1 - 0.9 * verd - 0.25 * band
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.1, polish=0.1)
    return Out(col, h, rgh, met)


@recipe("bronze")
def bronze(s, N):
    """Sand-cast bronze: a soft, gently undulating skin, a few casting pits,
    dark chocolate patina gathered in the hollows and the high spots rubbed
    back to golden metal."""
    p = s.p
    cast = N.fbm(p * 0.7, 4)
    mott = N.fbm(p * 3.5, 3)
    skin = N.fbm(p * 45, 2)
    pits, pid = N.specks(p, 0.08, 0.025, 0.4)
    pits = pits * (0.4 + 0.6 * hash01(pid, N.seed + 3))
    col = ramp(0.5 + 0.15 * N.fbm(p * 0.5, 3) + 0.08 * cast + 0.08 * mott + 0.03 * skin,
               [(0, "#86582A"), (0.5, "#AE783A"), (1, "#D09E5C")])
    high = smoothstep(0.15, 0.6, cast + 0.3 * mott)
    col = mix(col, hexc("#DCAE6A"), high * 0.3)
    low = smoothstep(0.15, 0.7, -0.6 * cast - 0.6 * mott)
    pat = ramp(0.5 + 0.5 * N.fbm(p * 6, 2), [(0, "#4A3018"), (1, "#6A4622")])
    col = mix(col, pat, low * 0.4)
    col = mix(col, hexc("#3A3020"), pits * 0.5)
    h = 0.005 * cast + 0.0005 * skin - 0.006 * pits
    rgh = 0.3 + 0.2 * low + 0.06 * skin - 0.08 * high + 0.3 * pits
    met = 1 - 0.35 * low - 0.6 * pits
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, dull="#3A2614", dull_k=0.08)
    return Out(col, h, rgh, met)


@recipe("brass")
def brass(s, N):
    """Brushed yellow brass, rubbed bright and smooth where hands have
    polished it, tarnished darker and spotted elsewhere."""
    p = s.p
    b = brushed(s, N, 1.2)
    b2 = N.fbm(p * [3, 90, 90], 2)
    tone = N.fbm(p * 0.5, 3)
    col = ramp(0.55 + 0.22 * tone + 0.1 * b + 0.06 * b2, [(0, "#94702A"), (0.5, "#C9A048"), (1, "#EECC72")])
    rub = smoothstep(0.1, 0.7, N.fbm(p * [0.45, 1.0, 0.8], 3))
    tarn = smoothstep(-0.4, 0.9, N.fbm(p * 0.45, 4)) * (1 - rub)
    spots, _ = N.specks(p, 0.05, 0.05, 0.35)
    col = mix(col, hexc("#FADE90"), rub * 0.35)
    col = mix(col, ramp(0.5 + 0.5 * N.fbm(p * 3, 2), [(0, "#6E5424"), (1, "#9A7834")]),
              np.clip(tarn * 0.32 + spots * tarn * 0.35, 0, 1))
    h = 0.0005 * b + 0.0002 * b2
    rgh = 0.26 + 0.06 * b - 0.16 * rub + 0.22 * tarn
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, 1 - 0.15 * tarn, bright=0.08, dull="#4A3A1A", dull_k=0.05)
    return Out(col, h, rgh, met)


@recipe("rustyiron")
def rustyiron(s, N):
    """Iron plate eaten by rust: blisters lifting the scale, some burst into
    pits, flakes peeling in layers, grey iron showing between; rusty
    rivets along the rims."""
    p = s.p
    iron = ramp(0.5 + 0.3 * N.fbm(p * 2, 3), [(0, "#38383E"), (1, "#5C5C62")])
    field = N.fbm(N.warp(p, 0.2, 1.0, 2) * 1.3, 4) + 0.35 * (1 - smoothstep(0, 0.25, s.edge))
    cover = smoothstep(-0.3, 0.1, field)
    d1, d2, ids, cen = N.cells(p, 0.09, 0.9)
    bl = hash01(ids, N.seed + 1)
    blister = (bl < 0.4) * np.clip(1 - d1 / 0.65, 0, 1) ** 1.5 * cover
    burst = (bl < 0.1) * (1 - smoothstep(0.22, 0.36, d1)) * cover
    lay = N.fbm(p * 2.6, 3) * 3.0
    flk = lay - np.floor(lay)
    flake = smoothstep(0.0, 0.06, flk) * cover
    rt = N.fbm(p * 8, 3)
    rust = ramp(0.45 + 0.3 * rt + 0.25 * blister, [(0, "#4A2010"), (0.35, "#7A3418"), (0.7, "#B05A24"), (1, "#D8842E")])
    rust = mix(rust, hexc("#2A1208"), burst * 0.85)
    col = mix(iron, rust, cover)
    h = cover * (0.003 + 0.006 * blister + 0.002 * np.floor(lay) * 0.3 + 0.001 * rt) - 0.006 * burst
    h = h - 0.002 * (1 - flake) * cover
    rgh = 0.5 * (1 - cover) + cover * (0.88 + 0.06 * rt)
    met = 0.85 * (1 - cover)
    q = planar(s)
    pts = [(x, z) for x in np.arange(-3.6, 3.61, 0.6) for z in (-1.42, 1.42)]
    pts += [(x, z) for x in (-3.72, 3.72) for z in np.arange(-0.9, 0.91, 0.6)]
    head, rim, _ = domes(q, pts, 0.07)
    head, rim = head * cheeks(s), rim * cheeks(s)
    col = mix(col, ramp(head, [(0, "#5A2A14"), (1, "#A8582A")]), (head > 0) * 0.85)
    col = mix(col, hexc("#2A140A"), rim * 0.5)
    h = h + 0.012 * np.sqrt(head)
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.12, polish=0.1, dull="#3A1A0A", dull_k=0.1)
    return Out(col, h, rgh, met)


@recipe("platinum")
def platinum(s, N):
    """Platinum polished almost to a mirror, cool and white, with soft
    brushing running across it at a slant and a few buffed patches."""
    p = s.p
    ang = np.radians(28)
    u = p[:, 0] * np.cos(ang) + p[:, 2] * np.sin(ang)
    v = -p[:, 0] * np.sin(ang) + p[:, 2] * np.cos(ang)
    brush = N.fbm(np.column_stack([u * 1.2, p[:, 1] * 220, v * 220]), 2)
    coarse = N.fbm(np.column_stack([u * 0.5, p[:, 1] * 40, v * 40]), 2)
    zone = smoothstep(-0.2, 0.4, N.fbm(np.column_stack([u * 0.25, p[:, 1], v * 1.1]), 3))
    tone = N.fbm(p * 0.5, 3)
    col = ramp(0.45 + 0.15 * tone + 0.25 * zone + (0.14 * brush + 0.08 * coarse) * zone,
               [(0, "#9CA2AE"), (0.5, "#C4C8D0"), (1, "#E6E8EE")])
    h = (0.0006 * brush + 0.0003 * coarse) * zone
    rgh = 0.07 + 0.22 * zone * (0.7 + 0.4 * brush + 0.2 * coarse)
    # fine scratches, a few long, most short, in any direction
    rng = np.random.default_rng(N.seed + 3)
    q = planar(s)
    strokes = []
    for _ in range(40):
        a = rng.uniform(-4, 4, 2) * [1, 0.42]
        th = rng.uniform(0, PI) if rng.random() < 0.3 else ang + rng.normal(0, 0.12)
        L = rng.choice([rng.uniform(0.1, 0.5), rng.uniform(0.6, 1.8)], p=[0.75, 0.25])
        bend = rng.normal(0, 0.15)
        t = np.linspace(0, 1, 8)
        dirs = np.column_stack([np.cos(th + bend * t), np.sin(th + bend * t)])
        pts = a + np.cumsum(dirs * L / 8, 0)
        strokes.append((pts, rng.uniform(0.003, 0.006)))
    d, wd = lines(q, strokes, step=0.003, reach=0.03)
    sc = (1 - smoothstep(wd * 0.4, wd, d)) * cheeks(s)
    col = mix(col, hexc("#9AA0AC"), sc * 0.25)
    rgh = rgh + 0.3 * sc
    h = h - 0.0004 * sc
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 1.0), bright=0.03, polish=0.04)
    return Out(col, h, rgh, met)


@recipe("plating")
def plating(s, N):
    """A ship's hull: steel plates lapped over each other and riveted in
    double rows, painted grey, the paint chipped to red primer and bare
    steel; one panel of diamond tread."""
    p = s.p
    q = planar(s)
    a, b = q[:, 0], q[:, 1]
    w = cheeks(s)
    seams_x = (-1.55, 1.25)
    # lapped joints: the plate on the far side of each seam lies over it
    lap = np.zeros(len(p))
    seam = np.zeros(len(p))
    for sx in seams_x:
        d = a - sx
        lap += smoothstep(-0.004, 0.004, d) * 0.006
        seam = np.maximum(seam, np.exp(-(d / 0.008) ** 2))
    left = a < seams_x[0]
    d = b - 0.15
    lap += np.where(left, smoothstep(-0.004, 0.004, d) * 0.005, 0.0)
    seam = np.maximum(seam, np.where(left, np.exp(-(d / 0.008) ** 2), 0.0))
    # diamond tread on the panel past the second seam
    tread_on = smoothstep(seams_x[1] + 0.12, seams_x[1] + 0.16, a) * w
    P = 0.16
    i = np.floor(a / P)
    j = np.floor(b / P)
    fa = a / P - i - 0.5
    fb = b / P - j - 0.5
    o = ((i + j) % 2) * 2 - 1
    lu = (fa + o * fb) / np.sqrt(2)
    lv = (fa - o * fb) / np.sqrt(2)
    lug = np.clip(1 - (lu / 0.4) ** 2 - (lv / 0.1) ** 2, 0, 1) * tread_on
    # rivets: double rows along the seams, a row round the rim
    pts = []
    for sx in seams_x:
        for off in (-0.1, 0.1):
            pts += [(sx + off, z) for z in np.arange(-1.5, 1.51, 0.2)]
    pts += [(x, 0.15 + off) for x in np.arange(-3.8, seams_x[0] - 0.15, 0.2) for off in (-0.1, 0.1)]
    pts += [(x, z) for x in np.arange(-3.8, 3.81, 0.2) for z in (-1.5, 1.5)]
    head, rim, hid = domes(q, pts, 0.045)
    head, rim = head * w, rim * w
    tone = N.fbm(p * 0.7, 3)
    paint_c = ramp(0.5 + 0.25 * tone, [(0, "#5C6470"), (0.5, "#6C7480"), (1, "#7E8692")])
    # chips: paint lost to primer, the deepest to bare steel; more on the tread and rims
    ch = N.fbm(p * 3.0, 3) + 0.35 * tread_on * lug + 0.3 * head + 0.5 * (1 - smoothstep(0.0, 0.05, s.edge))
    primer = smoothstep(0.55, 0.62, ch)
    bare = smoothstep(0.75, 0.8, ch + 0.2 * lug)
    steel = ramp(0.5 + 0.3 * N.fbm(p * 20, 2), [(0, "#7A7E86"), (1, "#A4A8B0")])
    col = mix(paint_c, hexc("#8A3A26"), primer)
    col = mix(col, steel, bare)
    rring = np.exp(-((rim - 0.5) / 0.4) ** 2) * (hash01(np.maximum(hid, 0), N.seed + 3) < 0.3)
    col = mix(col, hexc("#6A3A22"), rring * 0.4)
    col = mix(col, hexc("#2A2E34"), seam * 0.6 * w)
    h = lap * w + 0.006 * np.sqrt(lug) + 0.01 * np.sqrt(head) - 0.0015 * (primer - bare * 0.5) + 0.0003 * N.fbm(p * 40, 2)
    rgh = 0.62 - 0.1 * head + 0.1 * primer - 0.25 * bare
    met = 0.12 + 0.78 * bare
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.06, polish=0.05, dull="#4A2A1A", dull_k=0.1)
    return Out(col, h, rgh, met)


def gear(q, c, R, n, rot, spokes=5):
    """A cog at c: (solid 0..1, window 0..1, axle 0..1, radius fraction)."""
    r, th = polar(q, c)
    th = th - rot
    f = (th * n / (2 * PI)) % 1.0
    tooth = smoothstep(0.1, 0.22, f) * (1 - smoothstep(0.55, 0.67, f))
    Ro = R + 0.1 * tooth
    body = 1 - smoothstep(Ro - 0.01, Ro, r)
    rim = smoothstep(R * 0.68, R * 0.7, r)
    hub = 1 - smoothstep(R * 0.28, R * 0.3, r)
    fs = ((th * spokes / (2 * PI)) % 1.0 - 0.5) * 2 * PI / spokes * r
    spoke = 1 - smoothstep(0.05 * R, 0.07 * R, np.abs(np.abs(fs) - PI / spokes * r))
    solid = body * np.maximum(np.maximum(rim, hub), spoke)
    window = body * (1 - solid)
    axle = 1 - smoothstep(0.08 * R, 0.1 * R, r)
    return solid, window, axle, r / R


@recipe("gearplate")
def gearplate(s, N):
    """Dark steel plate with bronze cogs set into it, meshed tooth to
    tooth, the plate showing through their spokes; screws at the corners."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    tone = N.fbm(p * [0.5, 1.5, 1.2], 3)
    b = brushed(s, N, 0.8)
    col = ramp(0.5 + 0.25 * tone + 0.06 * b, [(0, "#4A4644"), (0.5, "#625C58"), (1, "#7A7470")])
    oil = smoothstep(0.3, 0.8, N.fbm(p * 1.2, 3))
    col = mix(col, hexc("#2E2A2A"), oil * 0.35)
    h = 0.0003 * b
    rgh = 0.42 + 0.15 * oil + 0.04 * b
    met = _ones(s, 0.9)
    gears = [((-2.05, 0.25), 1.0, 16, 0.1, 5), ((-0.45, -0.47), 0.85, 13, 0.32, 4),
             ((1.0, 0.1), 0.75, 12, 0.0, 5), ((2.35, -0.52), 0.6, 9, 0.2, 3), ((3.05, 0.95), 0.42, 7, 0.4, 3)]
    solid = np.zeros(len(p))
    window = np.zeros(len(p))
    axle = np.zeros(len(p))
    rf = np.ones(len(p))
    for c, R, n, rot, sp in gears:
        so, wi, ax, f = gear(q, c, R, n, rot, sp)
        solid = np.maximum(solid, so * w)
        window = np.maximum(window, wi * w)
        axle = np.maximum(axle, ax * w)
        rf = np.where(so > 0.5, f, rf)
    pat = smoothstep(0.3, 0.8, N.fbm(p * 3, 2))
    bz = ramp(0.5 + 0.3 * N.fbm(p * 2, 2) + 0.2 * (1 - rf), [(0, "#7A4E20"), (0.5, "#B07A3A"), (1, "#DAA862")])
    bz = mix(bz, hexc("#4A4A2A"), pat * 0.3)
    col = mix(col, col * 0.45, window)
    col = mix(col, bz, solid)
    col = mix(col, hexc("#8A8A90"), axle)
    ring = np.exp(-((rf - 1.0) / 0.03) ** 2) * (1 - solid) * w
    h = h + 0.006 * solid - 0.008 * window + 0.004 * axle - 0.002 * ring
    rgh = rgh * (1 - solid) + solid * (0.3 + 0.2 * pat) - 0.15 * axle
    head, rim, _ = domes(q, [(sx * 3.62, sz * 1.3) for sx in (-1, 1) for sz in (-1, 1)], 0.08)
    slot = (np.abs(q[:, 1] - np.round(q[:, 1] / 2.6) * 1.3) < 0.012) * (head > 0)
    col = mix(col, hexc("#8A8A90"), (head > 0) * w * 0.8)
    col = mix(col, hexc("#1A1A1A"), slot * w)
    h = h + 0.006 * np.sqrt(head) * w
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, dull="#2A2420", dull_k=0.1)
    return Out(col, h, rgh, met)


@recipe("carbonfiber")
def carbonfiber(s, N):
    """2x2 twill of carbon tows under a glossy lacquer: tows running one
    way catch the light, the crossing ones lie dark, each tow a little
    domed and dipping where it goes under."""
    p = s.p
    q = planar(s)
    w = 0.065
    a = q[:, 0] + 0.012 * N.fbm(p * 1.4, 2)
    b = q[:, 1] + 0.012 * N.fbm(p * 1.4 + 5.0, 2)
    i = np.floor(a / w)
    j = np.floor(b / w)
    fa = a / w - i
    fb = b / w - j
    pos = (i.astype(np.int64) - j.astype(np.int64)) % 4
    warp_up = pos < 2
    prof = np.where(warp_up, np.sin(PI * fb), np.sin(PI * fa))
    # where a tow dives under its neighbour
    along = np.where(warp_up, np.where(pos == 0, fa, 1 - fa), np.where((pos == 2), fb, 1 - fb))
    dive = 1 - smoothstep(0.0, 0.25, along)
    zero = np.zeros(len(p))
    fib_w = N.fbm(np.column_stack([a * 3, b * 420, zero]), 2)
    fib_f = N.fbm(np.column_stack([a * 420, b * 3, zero + 3.0]), 2)
    fib = np.where(warp_up, fib_w, fib_f)
    tid = np.where(warp_up, j, i + 10000).astype(np.int64) + 50000
    tt = hash01(tid, N.seed)
    lightc = ramp(0.45 + 0.3 * prof + 0.1 * fib + 0.1 * tt, [(0, "#24262C"), (0.5, "#3E4148"), (1, "#5A5E66")])
    darkc = ramp(0.45 + 0.25 * prof + 0.1 * fib + 0.1 * tt, [(0, "#121316"), (0.5, "#1E2024"), (1, "#2C2E34")])
    col = np.where(warp_up[:, None], lightc, darkc)
    col = col * (1 - 0.3 * dive)[:, None]
    h = 0.0025 * prof - 0.0015 * dive + 0.0003 * fib + 0.00025 * N.fbm(p * 30, 2)
    rgh = 0.1 + 0.03 * N.fbm(p * 8, 2)
    # lacquer worn matte at the edges, fibres a little paler there
    wv = wear(s, N, 0.035)
    col = mix(col, col * 1.3 + 0.03, wv * 0.5)
    rgh = rgh + 0.35 * wv
    h = h + rounded(s, 0.02, 0.004)
    g = grime(s, N, 0.3)
    col = col * (1 - 0.15 * g)[:, None]
    br = fresh(s)
    if br.any():
        col = mix(col, ramp(0.5 + 0.5 * N.fbm(p * 60, 2), [(0, "#1A1A1E"), (1, "#3A3A40")]), br)
        h = np.where(br > 0, 0.004 * N.fbm(p * 40, 3), h)
        rgh = np.where(br > 0, 0.7, rgh)
    return Out(np.clip(col, 0, 1), h, np.clip(rgh, 0.03, 1), _ones(s, 0.12))


@recipe("machinealloy")
def machinealloy(s, N):
    """Machined alloy panels: seams turning at 45 degrees, fly-cut arcs on
    each face, socket screws, a row of vent slots, and an orange status
    light set in a slot."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    seams = [
        np.array([[-4.0, 0.62], [-1.9, 0.62], [-1.32, 1.2], [-1.32, 1.7]]),
        np.array([[-1.9, -1.7], [-1.9, -0.42], [-1.38, 0.1], [0.95, 0.1], [1.5, 0.65], [1.5, 1.7]]),
        np.array([[0.95, 0.1], [0.95, -1.7]]),
        np.array([[2.55, -1.7], [2.55, -0.25], [2.98, 0.18], [4.0, 0.18]]),
    ]
    sg = groove(q, [(sm, 0.016) for sm in seams]) * w
    d1, d2, ids, cen = N.cells(p, 1.6, 0.8)
    rr = np.linalg.norm(p - cen, axis=1)
    arcs = np.sin(rr / 0.05 * 2 * PI) * 0.5 + 0.5
    tone = hash01(ids, N.seed)
    col = ramp(0.5 + 0.15 * tone + 0.12 * N.fbm(p * 0.8, 2) + 0.05 * arcs,
               [(0, "#6E747E"), (0.5, "#8A9098"), (1, "#A8AEB6")])
    rgh = 0.26 + 0.06 * arcs + 0.04 * tone
    h = 0.00015 * arcs
    # vents
    vent = np.zeros(len(p))
    for k in range(6):
        z = -1.32 + k * 0.17
        vent = np.maximum(vent, 1 - smoothstep(-0.008, 0.0, capsule(q, (-3.45, z), (-2.3, z), 0.045)))
    vent *= w
    # status light
    sd = capsule(q, (1.95, -1.0), (3.3, -1.0), 0.06)
    light = (1 - smoothstep(-0.006, 0.0, sd)) * w
    bezel = (1 - smoothstep(0.0, 0.03, np.abs(sd - 0.015))) * w * (1 - light)
    # screws
    pts = [(-2.12, 0.9), (-1.62, -0.25), (0.7, -0.15), (1.25, 0.35), (2.3, -0.5), (3.2, 0.42), (-3.7, 1.4),
           (-3.7, -1.42), (3.7, -1.42), (0.3, 1.42)]
    head, rim, hi = domes(q, pts, 0.075)
    cpos = np.asarray(pts)[np.maximum(hi, 0)]
    rel = q - cpos
    hexd = np.max(np.abs(np.column_stack([rel @ [1, 0], rel @ [0.5, 0.866], rel @ [-0.5, 0.866]])), 1)
    socket = (1 - smoothstep(0.026, 0.032, hexd)) * (hi >= 0)
    head, socket, rim = head * w, socket * w, rim * w
    col = mix(col, hexc("#2A2E34"), sg * 0.7)
    col = mix(col, hexc("#141618"), vent * 0.9)
    col = mix(col, hexc("#2A2A2E"), bezel * 0.8)
    lc = ramp(0.5 + 0.5 * np.clip(-sd / 0.06, 0, 1), [(0, "#E86A1A"), (1, "#FFC07A")])
    col = mix(col, lc, light)
    col = mix(col, hexc("#9AA0A8"), (head > 0) * 0.8)
    col = mix(col, hexc("#101214"), socket)
    h = h - 0.008 * sg - 0.012 * vent - 0.004 * bezel + 0.004 * (head > 0) - 0.006 * socket - 0.002 * light
    rgh = rgh + 0.3 * vent - 0.1 * light
    met = 0.92 * (1 - light) * (1 - vent * 0.5)
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.06, polish=0.08)
    return Out(col, h, rgh, met, light, _tint("#FF9A3A"), 1.6)


@recipe("circuitalloy")
def circuitalloy(s, N):
    """Dark blue anodised metal with circuit traces inlaid in it: lines
    running square and at 45 degrees between pads and vias, the traces
    dim cyan, only the round pads and vias glowing (lit lines would read
    as streaks)."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    b = brushed(s, N, 1.0)
    col = ramp(0.5 + 0.25 * N.fbm(p * 0.7, 3) + 0.05 * b, [(0, "#1C2840"), (0.5, "#2A3A5A"), (1, "#3C5076")])
    rng = np.random.default_rng(N.seed + 7)
    G = 0.09
    dirs = [np.array([np.cos(a), np.sin(a)]) for a in np.arange(8) * PI / 4]
    strokes, pads, vias = [], [], []
    taken = set()

    def cells_of(path):
        out = set()
        for a, b in zip(path[:-1], path[1:]):
            n = max(2, int(np.linalg.norm(b - a) / (G * 0.5)) + 1)
            for t in np.linspace(0, 1, n):
                c = a + (b - a) * t
                out.add((int(np.round(c[0] / G)), int(np.round(c[1] / G))))
        return out

    for _try in range(400):
        if len(strokes) >= 30:
            break
        pt = np.array([np.round(rng.uniform(-3.7, 3.7) / G) * G, np.round(rng.uniform(-1.45, 1.45) / G) * G])
        k = int(rng.integers(4)) * 2
        path = [pt.copy()]
        for _seg in range(int(rng.integers(2, 4))):
            L = int(rng.integers(4, 14)) * G
            pt = pt + dirs[k] * L * (np.sqrt(2) if k % 2 else 1.0)
            path.append(pt.copy())
            k = (k + rng.choice([-1, 1])) % 8
        path = np.array(path)
        if np.any(np.abs(path[:, 0]) > 3.8) or np.any(np.abs(path[:, 1]) > 1.5):
            continue
        nb = int(rng.choice([1, 1, 2, 3]))
        dv = path[1] - path[0]
        perp = np.array([-dv[1], dv[0]]) / np.linalg.norm(dv)
        bus = [path + perp * G * 1.4 * j for j in range(nb)]
        occ = [cells_of(t) for t in bus]
        halo_c = set()
        for o in occ:
            for (a, c) in o:
                halo_c |= {(a + i, c + j) for i in (-1, 0, 1) for j in (-1, 0, 1)}
        if halo_c & taken:
            continue
        taken |= set().union(*occ)
        for t in bus:
            strokes.append((t, 0.016))
            pads.append(t[0])
            (pads if rng.random() < 0.4 else vias).append(t[-1])
    d, wd = lines(q, strokes)
    trace = (1 - smoothstep(wd * 0.75, wd, d)) * w
    core = np.exp(-(d / (wd * 0.45)) ** 2) * w
    pd, _, _ = domes(q, pads, 0.045)
    vd, vr, _ = domes(q, vias, 0.04)
    pad = (pd > 0) * w
    via = (vd > 0) * w
    hole = (vd > 0.75) * w
    col = mix(col, hexc("#102030"), np.exp(-(d / 0.05) ** 2) * w * 0.4 * (1 - trace))
    tc = ramp(core, [(0, "#1E8AA0"), (1, "#7EE8F4")])
    tc = mix(tc, hexc("#C8FCFF"), np.clip(pad + via, 0, 1))
    col = mix(col, tc, np.clip(trace + pad + via, 0, 1))
    col = mix(col, hexc("#0A1018"), hole)
    h = 0.0003 * b + 0.002 * trace + 0.003 * pad + 0.002 * via - 0.004 * hole
    rgh = 0.3 + 0.04 * b - 0.1 * trace
    met = 0.85 + 0.1 * trace
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.08, polish=0.08)
    emit = np.clip(0.95 * pad + 0.75 * via * (1 - hole), 0, 1)
    return Out(col, h, rgh, met, emit, _tint("#3AE8FF"), 1.3)


@recipe("asteroidiron")
def asteroidiron(s, N):
    """Pitted dark iron from space: craters of every size with raised rims,
    the floors of the biggest still glowing hot; polished bright on the
    rims, scaly between."""
    p = s.p
    base = ramp(0.5 + 0.3 * N.fbm(p * 1.2, 3), [(0, "#3A3232"), (0.5, "#5A5050"), (1, "#786C6A")])
    h = 0.002 * N.fbm(p * 12, 3)
    bowl = np.zeros(len(p))
    rim = np.zeros(len(p))
    hot = np.zeros(len(p))
    for size, share, depth, kh in ((0.9, 0.45, 0.03, 1), (0.32, 0.5, 0.018, 0), (0.1, 0.45, 0.008, 0)):
        d1, _, ids, _ = N.cells(p, size, 0.8)
        keep = hash01(ids, N.seed + int(size * 100)) < share
        R = 0.22 + 0.26 * hash01(ids, N.seed + int(size * 100) + 1)
        u = d1 / R
        inside = (u < 1) * keep
        b_ = np.clip(1 - u ** 2, 0, 1) * inside
        r_ = np.exp(-((u - 1.0) / 0.16) ** 2) * keep
        h = h - depth * b_ + depth * 0.35 * r_
        bowl = np.maximum(bowl, b_)
        rim = np.maximum(rim, r_)
        if kh:
            hot = np.maximum(hot, b_ ** 2 * (hash01(ids, N.seed + 5) < 0.5))
    col = mix(base, base * 0.7, bowl * 0.5)
    col = mix(col, hexc("#9A8C88"), rim * 0.3)
    hc = ramp(hot, [(0, "#4A2018"), (0.6, "#A0401A"), (1, "#FF8A3A")])
    col = mix(col, hc, smoothstep(0.15, 0.8, hot))
    rgh = 0.55 + 0.2 * bowl - 0.2 * rim
    met = 0.85 - 0.3 * bowl
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.1, polish=0.12, dull="#2A1E1A", dull_k=0.1)
    return Out(col, h, rgh, met, np.clip(hot * 0.65, 0, 1) ** 1.5, _tint("#FF8A3A"), 1.0)


@recipe("enchantedore")
def enchantedore(s, N):
    """Dark ore from a wizard's cellar: violet-grey host rock with cubes of
    bright metallic ore in it and magenta crystal flecks that glow,
    gathered in clouds."""
    p = s.p
    lump = N.fbm(N.warp(p, 0.1, 0.8, 2) * 1.5, 4)
    rock = ramp(0.45 + 0.25 * N.fbm(p * 0.9, 3) + 0.2 * N.fbm(p * 4, 3),
                [(0, "#2A2438"), (0.5, "#443C5A"), (1, "#5E5478")])
    dk, lt = grain(s, N, 0.03, 0.12, 0.06, 0.45)
    rock = rock * (1 - 0.4 * dk + 0.15 * lt)[:, None]
    h = 0.012 * lump + 0.003 * N.fbm(p * 15, 2)
    # ore: cubic metal grains, square cuts at any angle, gathered in pods
    g1, g2, gid, gc = N.cells(p, 0.09, 0.8)
    rel = p - gc
    ga = hash01(gid, N.seed + 6) * PI / 2
    ca, sa = np.cos(ga), np.sin(ga)
    rx = rel[:, 0] * ca - rel[:, 2] * sa
    rz = rel[:, 0] * sa + rel[:, 2] * ca
    cube = np.maximum(np.maximum(np.abs(rx), np.abs(rz)), np.abs(rel[:, 1])) / 0.09
    gs = 0.18 + 0.2 * hash01(gid, N.seed + 8)
    oz = smoothstep(0.2, 0.55, N.fbm(p * 0.7, 3))
    ore = (hash01(gid, N.seed + 2) < 0.7 * oz) * (1 - smoothstep(gs - 0.03, gs, cube))
    oc = ramp(hash01(gid, N.seed + 3), [(0, "#8A8CA0"), (1, "#C4C8D8")])
    col = mix(rock, oc, ore)
    # magenta flecks, in clouds
    cl = smoothstep(0.15, 0.6, N.fbm(p * 1.1 + 3.0, 3))
    fl, fid = N.specks(p, 0.035, 0.6 * cl, 0.35)
    ft = hash01(fid, N.seed + 4)
    fc = ramp(ft, [(0, "#B83AD8"), (0.6, "#E06AFF"), (1, "#FFD0FF")])
    col = mix(col, fc, fl)
    col = mix(col, hexc("#6A3A8A"), cl * 0.15 * (1 - fl))
    h = h + 0.003 * ore + 0.002 * fl
    rgh = 0.78 * (1 - ore) + 0.25 * ore - 0.5 * fl
    met = 0.9 * ore
    col, h, rgh = _stone(s, N, col, h, rgh, "#6A6280", chip=0.07, reach=0.08, dirt=0.15)
    emit = np.clip(fl * (0.5 + 0.5 * ft) + cl * 0.06, 0, 1)
    return Out(col, h, rgh, met, emit, _tint("#E06AFF"), 1.3)


def sun(q, rays: int = 16, r0: float = 0.36, k: float = 1.0):
    """An engraved sun: a disc, a ring, straight rays between wavy ones."""
    strokes = [(arc((0, 0), r0), 0.022), (arc((0, 0), r0 * 0.72), 0.014)]
    for i in range(rays):
        a = i * 2 * PI / rays
        d = np.array([np.cos(a), np.sin(a)])
        t = np.array([-d[1], d[0]])
        if i % 2 == 0:
            L = 1.25
            strokes.append((np.array([d * (r0 + 0.06) + t * 0.08, d * L, d * (r0 + 0.06) - t * 0.08]), 0.016))
        else:
            ts = np.linspace(0, 1, 20)
            path = d[None] * (r0 + 0.08 + 0.6 * ts)[:, None] + t[None] * (0.05 * np.sin(ts * 3 * PI))[:, None]
            strokes.append((path, 0.018 * (1 - ts) + 0.006))
    return kgroove(q, k, strokes)


@recipe("aurumalloy")
def aurumalloy(s, N):
    """Gold alloyed hard: a rich satin gold, finely brushed, a sun engraved
    in it with its disc polished and faintly alight."""
    p = s.p
    q = planar(s)
    w = cheeks(s)
    kk = fit_scale(q, w, 1.25)
    q = q / kk
    b = brushed(s, N, 1.0)
    tone = N.fbm(p * 0.55, 3)
    col = ramp(0.55 + 0.25 * tone + 0.06 * b, [(0, "#B88420"), (0.5, "#E2B444"), (1, "#FAD884")])
    rr, _ = polar(q)
    disc = (1 - smoothstep(0.24, 0.26, rr)) * w
    g = sun(q, k=kk) * w
    h = 0.0003 * b + 0.003 * disc * np.sqrt(np.clip(1 - (rr / 0.26) ** 2, 0, 1))
    rgh = 0.26 + 0.05 * b - 0.16 * disc
    col = mix(col, hexc("#FFE89A"), disc * 0.35)
    col, h, rgh = carved(col, h, rgh, g, cut="#7A5410", depth=0.006, k=0.45)
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 1.0), bright=0.06)
    emit = np.clip(disc * (0.5 + 0.5 * (1 - rr / 0.26)), 0, 1)
    return Out(col, h, rgh, met, emit, _tint("#FFE88A"), 0.6)


@recipe("astralalloy")
def astralalloy(s, N):
    """Blue-violet metal forged under starlight: its sheen drifting from
    blue to violet to pearl, and stars caught in it, tiny and bright."""
    p = s.p
    q = N.warp(p, 0.3, 0.6, 3)
    sheen = N.fbm(q * [0.7, 1.2, 1.0], 4)
    b = brushed(s, N, 1.0)
    col = ramp(0.5 + 0.4 * sheen + 0.04 * b,
               [(0, "#5A62C8"), (0.35, "#7A7EE4"), (0.65, "#A08AEA"), (1, "#D4CCFF")])
    g, gt = N.specks(p, 0.02, 0.25, 0.3)
    big, bt = N.specks(p, 0.09, 0.05, 0.22)
    stars = np.clip(g * (0.4 + 0.6 * gt) + big, 0, 1)
    col = mix(col, ramp(gt, [(0, "#C8D0FF"), (1, "#FFFFFF")]), stars)
    h = 0.0003 * b + 0.0003 * stars
    rgh = 0.2 + 0.04 * b - 0.12 * stars
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 0.95), bright=0.06)
    return Out(col, h, rgh, met, stars, _tint("#C8C8FF"), 0.9)


@recipe("obsidianmetal")
def obsidianmetal(s, N):
    """Volcanic glass folded like steel: wide flow folds swirled through the
    black glass, a violet sheen lying along some of them, polished glassy."""
    p = s.p
    q = N.warp(p, 0.5, 0.32, 3)
    d = np.array([0.25, 1.0, 0.45])
    d /= np.linalg.norm(d)
    phase = 9.0 * (q @ d) + 3.2 * N.fbm(q * 0.45, 3)
    band = np.sin(phase)
    layer = smoothstep(-0.9, 0.9, band)
    patch = smoothstep(-0.25, 0.45, N.fbm(p * 0.35 + 3.0, 3))
    sheen = smoothstep(0.35, 1.0, band) * patch
    col = mix(hexc("#100C16"), hexc("#282038"), layer * 0.7 + 0.3 * smoothstep(-0.5, 0.6, N.fbm(p * 0.8, 3)))
    col = mix(col, hexc("#5A3A8C"), sheen * 0.5)
    col = mix(col, hexc("#8A6AC0"), sheen ** 3 * 0.25)
    # tiny bright inclusions caught in the glass
    st, sid = N.specks(p, 0.012, 0.06, 0.2)
    col = mix(col, hexc("#B8A0E0"), st * hash01(sid, 3) * 0.5)
    h = 0.0003 * layer
    rgh = 0.05 + 0.06 * (1 - layer) * (1 - sheen)
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, 0.5 + 0.35 * layer, bright=0.2, polish=0.02)
    return Out(col, h, rgh, met)


@recipe("cosmicalloy")
def cosmicalloy(s, N):
    """Dark violet metal forged in a dying star: nebula swirls in magenta
    and blue drifting through its sheen, and stars in it."""
    p = s.p
    q = N.warp(p, 0.5, 0.55, 4)
    gas1 = smoothstep(0.0, 0.85, N.fbm(q * 0.9, 5))
    gas2 = smoothstep(0.1, 0.85, N.fbm(q * 1.6 + 4.0, 4))
    b = brushed(s, N, 0.9)
    col = ramp(0.45 + 0.25 * N.fbm(p * 0.5, 3) + 0.04 * b, [(0, "#1E1446"), (0.5, "#3A2A7A"), (1, "#54449A")])
    col = mix(col, hexc("#C84AC8"), gas1 * 0.55)
    col = mix(col, hexc("#3A6AE0"), gas2 * 0.4)
    col = mix(col, hexc("#FFB8EC"), gas1 * gas2 * 0.45)
    st, sid = N.specks(p, 0.03, 0.14, 0.22)
    big, _ = N.specks(p, 0.18, 0.05, 0.1)
    stars = np.clip(st * (0.4 + 0.6 * hash01(sid, 7)) + big, 0, 1)
    col = mix(col, hexc("#FFFFFF"), stars)
    h = 0.0003 * b + 0.0003 * gas1
    rgh = 0.18 + 0.04 * b - 0.08 * stars
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 0.85) - 0.2 * gas1, bright=0.05)
    emit = np.clip(stars + gas1 * gas2 * 0.35, 0, 1)
    return Out(col, h, rgh, met, emit, _tint("#E06AFF"), 0.9)
