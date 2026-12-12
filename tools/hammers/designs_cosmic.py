"""The cosmic hammers added with tools/catalogue.py (tools/maps/fam_cosmic.py
paints their heads): mostly legendary and mythic, each a one-off piece. A
moon rock pocked with craters, a sunstone with a rising sun on its crown,
a moonstone egg with a crescent for a peen, a black hole's ogive wound
round with its accretion spiral, a stella octangula of origin crystal, a
nautilus of genesis stone, an orrery of astral stone...

Each function builds into a Mesh in hammer space (+X from the face to the
back, +Y sideways, +Z down the handle) and returns body(...), as in
designs.py; they are added to designs.DESIGNS by id, with their LOOKS and
FITTINGS."""

from __future__ import annotations

import numpy as np

import designs
from designs import (
    PI,
    SIDE,
    X,
    aim,
    blade,
    body,
    crescent,
    eye,
    facet_lathe,
    flared,
    forged_face,
    leaf,
    lump,
    point,
    spike,
    star3d,
    tube,
    unit,
    xs,
)
from shapes import (
    ACCENT,
    ENGRAVE,
    FIT,
    GEM,
    HEAD,
    Rx,
    Ry,
    Rz,
    T,
    chamfered_rect,
    head_section,
    hoop,
    outline,
    regular,
    ring_x,
    sphere,
    tag,
)

# ---------------------------------------------------------------- pieces


def _orb(m, c, r: float, region: int, n: int = 14, rings: int = 8) -> None:
    """A ball anywhere."""
    a = np.linspace(-PI / 2, PI / 2, rings)
    m.lathe(T(*c), [(max(r * np.cos(t), 0.0), r * np.sin(t)) for t in a], n, tag(region))


def _cab(m, frame, r: float, h: float, region: int, n: int = 16) -> None:
    """A domed cabochon on the frame's XY plane, rising along local +Z."""
    a = np.linspace(0, PI / 2, 6)
    m.lathe(frame, [(r * np.cos(t), h * np.sin(t)) for t in a], n, tag(region), caps=(True, False))


def _bead(m, frame, r: float, h: float, region: int, n: int = 6) -> None:
    """A cut bead: two points back to back along local Z."""
    facet_lathe(m, frame, [(0.0, -h, 0), (r, 0.0, 0.5), (0.0, h, 0)], n, tag(region), caps=(False, False))


def _yz(at) -> np.ndarray:
    """A frame at `at` whose XY plane is the hammer's YZ plane (local x
    sideways, local y up, local z toward the face)."""
    f = np.eye(4)
    f[:3, 0], f[:3, 1], f[:3, 2], f[:3, 3] = (0, 1, 0), (0, 0, -1), (-1, 0, 0), at
    return f


def _tri(m, pts, centre, region: int) -> None:
    """One flat face, turned to look away from `centre`."""
    pts = np.asarray(pts, float)
    n = np.cross(pts[1] - pts[0], pts[2] - pts[0])
    if n @ (pts.mean(0) - np.asarray(centre, float)) < 0:
        pts = pts[::-1]
    m.polygon(np.eye(4), pts, tag(region))


def _facet_path(m, path, radii, region: int, n: int = 8) -> None:
    """A cut crystal along a bent path: rings of n corners, each turned half
    a step from the last, joined by flat facets."""
    P = np.asarray(path, float)
    loops = []
    u_prev = None
    for i in range(len(P)):
        d = unit(P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)])
        ref = np.array([0.0, 0.0, -1.0]) if u_prev is None else u_prev
        u = unit(ref - d * (ref @ d))
        v = np.cross(d, u)
        a = (np.arange(n) + 0.5 * (i % 2)) * 2 * PI / n
        loops.append(P[i] + max(radii[i], 0.003) * (np.cos(a)[:, None] * u + np.sin(a)[:, None] * v))
        u_prev = u
    m.loft(np.eye(4), loops, tag(region), caps=(True, True), flat=True)


def _fibonacci(k: int) -> np.ndarray:
    i = np.arange(k) + 0.5
    z = 1 - 2 * i / k
    a = PI * (1 + 5 ** 0.5) * i
    r = np.sqrt(1 - z * z)
    return np.column_stack([r * np.cos(a), r * np.sin(a), z])


def _round_rect(a: float, b: float, p: float = 4.0, k: int = 24) -> np.ndarray:
    """A squircle (up, sideways), anticlockwise."""
    t = np.linspace(0, 2 * PI, k, endpoint=False) + PI / k
    c, s = np.cos(t), np.sin(t)
    return np.column_stack([a * np.sign(c) * np.abs(c) ** (2 / p), b * np.sign(s) * np.abs(s) ** (2 / p)])


# ---------------------------------------------------------------- stones


def moonrock(m, rng):
    """A moon rock: a rounded boulder pocked with the raised rims of
    craters, a band round its face end, a silver crescent set upright on
    its crown."""
    x0, x1, R, rnd = -1.25, 1.15, 0.62, 0.55
    secs = lump(m, x0, x1, R, rng, sides=16, rings=9, jag=0.04, rounding=rnd, flat=False)

    def rad(x):
        t = 2 * (x - x0) / (x1 - x0) - 1
        return R * np.sqrt(max(1 - rnd * t * t, 0.05))

    for x, phi, size in ((-0.72, 0.5, 0.17), (-0.2, -0.95, 0.12), (0.35, 0.25, 0.21), (0.82, -0.45, 0.13),
                         (0.05, 1.45, 0.15), (-0.55, -1.75, 0.1), (0.7, 1.95, 0.11), (-0.95, 2.3, 0.08),
                         (0.45, -1.9, 0.09)):
        r = rad(x)
        slope = (rad(x + 0.01) - rad(x - 0.01)) / 0.02
        nrm = unit([-slope, np.sin(phi), -np.cos(phi)])
        at = np.array([x, np.sin(phi) * r, -np.cos(phi) * r]) - nrm * 0.02
        m.torus(aim(at, nrm) @ np.diag([1, 1, 0.7, 1]), size, size * 0.2, tag(HEAD), n=16, k=6)
    hoop(m, secs[1][1], secs[1][0], 0.14, FIT)
    top = rad(0.15)
    blade(m, T(0.15, 0.0, -(top + 0.22)) @ SIDE @ Rz(90), crescent(0.3, 0.13), 0.07, tag(ACCENT), edge=0.7)
    eye(m, 0.6, cap=False, collar="band", pommel="knob")
    return body(-0.6, 0.6, 0.6, 0.6, 0.41)


def sunstone(m, rng):
    """A block of sunstone banded in gold, a domed cabochon in a gold bezel
    on either side, and a fan of gold rays rising off its crown like the
    sun coming up."""
    sec = chamfered_rect(0.46, 0.4, 0.16)
    head_section(m, sec, -1.25, 1.1, HEAD, 0.05, 0.05)
    for x in (-1.02, 0.88):
        hoop(m, sec, x, 0.13, FIT)
    for sy in (-1, 1):
        f = aim((0.0, sy * 0.39, 0.0), (0, sy, 0))
        _cab(m, f, 0.27, 0.13, GEM, n=20)
        m.torus(f @ T(0, 0, 0.015), 0.28, 0.035, tag(FIT), n=28, k=6)
    hub = T(0.0, 0.0, -0.42)
    blade(m, hub @ SIDE, np.array([[np.cos(a) * 0.3, np.sin(a) * 0.3] for a in np.linspace(0, PI, 11)]),
          0.12, tag(FIT), edge=0.8)
    for k, a in enumerate(np.linspace(0.18, PI - 0.18, 9)):
        L = 0.5 if k % 2 == 0 else 0.32
        ray = np.array([[0.28, -0.07], [0.28 + L, 0.0], [0.28, 0.07]])
        blade(m, hub @ SIDE @ Rz(np.degrees(a)), ray, 0.07, tag(FIT), edge=0.55)
    eye(m, 0.46, cap=False, collar="langets", pommel="gem")
    return body(-0.5, 0.5, 0.4, 0.46, 0.42)


def moonstone(m, rng):
    """A moonstone egg held in four silver prongs, a silver crescent moon
    for its peen, its horns reaching back, a bead of moonstone at each."""
    prof = [(0.36, -1.26), (0.43, -1.22), (0.5, -1.05), (0.56, -0.7), (0.57, -0.3), (0.52, 0.05),
            (0.4, 0.3), (0.22, 0.46), (0.0, 0.52)]
    ring_x(m, prof, HEAD, 24)
    m.torus(T(-1.12, 0, 0) @ X, 0.47, 0.04, tag(FIT), n=32, k=8)
    m.torus(T(-0.2, 0, 0) @ X @ np.diag([1, 1, 1.8, 1]), 0.575, 0.022, tag(FIT), n=32, k=6)
    rx = [q[1] for q in prof][::-1]
    rr = [q[0] for q in prof][::-1]
    for a in (PI / 4, 3 * PI / 4, 5 * PI / 4, 7 * PI / 4):
        pts = []
        for x in np.linspace(-1.12, -0.42, 6):
            r = np.interp(x, rx, rr) + 0.012
            pts.append((x, np.sin(a) * r, -np.cos(a) * r))
        tube(m, pts, [0.04, 0.036, 0.032, 0.028, 0.022, 0.008], FIT, k=6)
        _orb(m, pts[-2], 0.035, FIT, n=8, rings=5)
    blade(m, T(0.82, 0, 0) @ SIDE, crescent(0.58, 0.22, n=18), 0.13, tag(FIT), edge=0.8)
    for sz in (-1, 1):
        _orb(m, (0.82 + 0.58 * np.cos(PI / 4) - 0.04, 0.0, sz * 0.58 * np.sin(PI / 4) * 0.93), 0.075, GEM)
    eye(m, 0.55, cap=False, collar="band", shaft="oct", pommel="ring")
    return body(-0.55, 0.45, 0.57, 0.55, 0.36)


def starstone(m, rng):
    """A pillowed block of starstone, its corners capped in orichalcum, a
    gold star standing out of either side."""
    sec = chamfered_rect(0.48, 0.42, 0.14)
    m.loft(X, [xs(sec, x, s) for x, s in ((-1.25, 0.9), (-1.2, 1.0), (-0.6, 1.04), (0.0, 1.06), (0.6, 1.04),
                                           (1.2, 1.0), (1.25, 0.9))], tag(HEAD), flat=True)
    for x in (-1.04, 1.04):
        hoop(m, sec, x, 0.14, FIT)
    for sy in (-1, 1):
        for sz in (-1, 1):
            spike(m, (1.12, sy * 0.36, sz * 0.42), (0.6, sy, sz), 0.11, 0.2, FIT, n=4)
        pts = [(a, 0.44 if k % 2 == 0 else 0.36) for k, a in enumerate(np.arange(4) * PI / 2)]
        pts += [(a + PI / 4, 0.17) for a in np.arange(4) * PI / 2]
        star3d(m, T(0, sy * 0.44, 0) @ SIDE, pts, 0.07, 0.1, tag(ACCENT))
    eye(m, 0.5, cap=True, collar="band", grip="ridged", pommel="knob")
    return body(-0.6, 0.6, 0.45, 0.51, 0.42)


def meteor(m, rng):
    """A meteor coming in: a knapped lump of rock ground flat in front, and
    flames of molten rock streaming back off it, curling up."""
    lump(m, -1.25, 0.55, 0.6, rng, sides=10, rings=7, jag=0.12, rounding=0.5)
    for y, z0, L, W, bend, roll in ((0.0, -0.22, 1.8, 0.4, 0.36, 0), (0.27, -0.02, 1.5, 0.34, 0.32, -16),
                                    (-0.27, -0.02, 1.5, 0.34, 0.32, 16), (0.16, 0.22, 1.15, 0.28, 0.22, -24),
                                    (-0.16, 0.22, 1.15, 0.28, 0.22, 24), (0.0, -0.45, 1.0, 0.26, 0.5, 0)):
        f = T(0.0, y, z0) @ SIDE @ Rx(roll)
        blade(m, f, leaf(L, W, n=15, bend=bend), 0.08, tag(ACCENT), edge=0.4)
    eye(m, 0.56, cap=False, collar="band", shaft="knot", pommel="knob")
    return body(-0.6, 0.5, 0.58, 0.56, 0.4)


def astralsigil(m, rng):
    """A tall block of astral sigil framed in gold along its edges, two
    rings of gold-inlaid runes floating round it, tilted."""
    hz, hy = 0.6, 0.4
    sec = chamfered_rect(hz, hy, 0.08)
    head_section(m, sec, -1.2, 1.2, HEAD, 0.05, 0.05)
    for sy in (-1, 1):
        for sz in (-1, 1):
            m.prism(T(0, sy * (hy - 0.015), sz * (hz - 0.015)) @ X, regular(4, 0.05, PI / 4),
                    [(-1.17, 0.02), (-1.15, 0.0), (1.15, 0.0), (1.17, 0.02)], tag(FIT))
    for x in (-1.08, 1.08):
        hoop(m, sec, x, 0.1, FIT)
    for xc, tilt in ((-0.66, -13), (0.66, 13)):
        m.torus(T(xc, 0, 0) @ Ry(tilt) @ X @ np.diag([1, 1, 3.4, 1]), 0.84, 0.028, tag(ENGRAVE), n=40, k=8)
    eye(m, hz, cap=True, collar="langets", pommel="gem")
    return body(-0.6, 0.6, hy, hz, 0.45)


def voidstone(m, rng):
    """A monolith of voidstone, eight-sided, its face sunk into a funnel
    with a violet light round its lip, its back a point, three shards of it
    drifting up off its crown."""
    sec = regular(8, 0.56, PI / 8)
    m.prism(X, sec, [(-1.2, 0.0), (0.95, 0.0)], tag(HEAD), caps=(False, False))
    m.pyramid(X, sec, 0.95, 1.5, tag(HEAD), cap=False)
    loops = []
    for t in np.linspace(0, 1, 6):
        r = 0.56 * (1 - t) ** 1.25 + 0.004
        loops.append(xs(regular(8, r, PI / 8)[::-1], -1.2 + 0.32 * t ** 0.75))
    m.loft(X, loops, tag(HEAD), caps=(False, False))
    m.torus(T(-1.2, 0, 0) @ X, 0.53, 0.045, tag(ACCENT), n=32, k=8)
    for x in (-0.92, 0.7):
        hoop(m, sec, x, 0.12, FIT)
    for (x, z, s, a) in ((-0.45, -0.86, 0.15, 20), (0.15, -1.02, 0.12, -35), (0.72, -1.14, 0.08, 50)):
        _bead(m, T(x, 0, z) @ Ry(a) @ Rx(a * 0.7), s * 0.6, s, HEAD, n=4)
    eye(m, 0.52, cap=False, collar="band", shaft="oct", pommel="spike")
    return body(-0.6, 0.6, 0.52, 0.52, 0.54)


def stardust(m, rng):
    """A soft-cornered block of stardust ore banded in mithril, and a
    stream of little gold stars shed off its back, smaller as they rise
    and drift away."""
    sec = _round_rect(0.48, 0.4)
    m.loft(X, [xs(sec, x, s) for x, s in ((-1.25, 0.86), (-1.2, 0.97), (-1.1, 1.0), (0.55, 1.0), (0.78, 0.95),
                                           (0.86, 0.82))], tag(HEAD))
    for x in (-0.98, 0.6):
        hoop(m, sec, x, 0.13, FIT)
    for i, t in enumerate(np.linspace(0.05, 1.0, 9)):
        c = (0.85 + 1.05 * t, 0.22 * np.sin(4 * t), -0.3 - 1.05 * t ** 1.2)
        s = 0.3 * (1 - 0.65 * t)
        n = 4 if i % 2 == 0 else 5
        pts = [(a, s) for a in np.arange(n) * 2 * PI / n + rng.uniform(0, PI)]
        if n == 4:
            pts += [(a + PI / 4, s * 0.45) for a, _ in pts]
        star3d(m, T(*c) @ SIDE @ Rx(rng.uniform(-30, 30)) @ Ry(rng.uniform(-30, 30)), pts, s * 0.3, s * 0.4,
               tag(ACCENT))
    eye(m, 0.48, cap=True, collar="band", pommel="gem")
    return body(-0.6, 0.55, 0.4, 0.48, 0.4)


def nebulaore(m, rng):
    """A miner's pick of nebula ore: a knapped lump strapped in iron for a
    face, and a long iron pick curving down behind."""
    secs = lump(m, -1.25, 0.5, 0.56, rng, sides=7, rings=6, jag=0.1, rounding=0.45)
    for x, sec in (secs[1], secs[-2]):
        hoop(m, sec, x, 0.14, FIT)
    t = np.linspace(0, 1, 10)
    path = np.column_stack([0.3 + 1.5 * t, np.zeros_like(t), -0.12 + 0.62 * t ** 2.2])
    tube(m, path, 0.21 * (1 - t) ** 0.85 + 0.008, FIT, k=4, flat=True)
    ring_x(m, [(0.3, 0.32), (0.34, 0.36), (0.34, 0.5), (0.3, 0.54)], FIT, 8)
    eye(m, 0.55, cap=False, collar="langets", grip="ridged", pommel="knob")
    return body(-0.6, 0.5, 0.56, 0.55, 0.4)


def aurorastone(m, rng):
    """Aurora stone split along its beds into three slates, bound in
    mithril, and the aurora itself hanging over it: a curtain of light,
    folded, rising and falling along its length."""
    for zc, hh, hy, x0, x1, dy in ((0.33, 0.17, 0.42, -1.25, 1.05, 0.0), (-0.03, 0.19, 0.4, -1.25, 1.15, 0.02),
                                   (-0.36, 0.14, 0.36, -1.05, 0.92, -0.02)):
        m.prism(T(0, dy, zc) @ X, chamfered_rect(hh, hy, 0.05), [(x0, 0.03), (x0 + 0.03, 0.0), (x1 - 0.03, 0.0),
                                                                    (x1, 0.03)], tag(HEAD))
    for x in (-0.88, 0.72):
        hoop(m, chamfered_rect(0.5, 0.42, 0.1), x, 0.12, FIT)
    xa, xb = -1.1, 1.05
    loops = []
    for x in np.linspace(xa, xb, 64):
        t = (x - xa) / (xb - xa)
        y = 0.07 * np.sin(9.5 * x + 0.4) + 0.06 * np.sin(2.1 * x)
        h = 0.62 * np.sin(PI * (0.02 + 0.96 * t)) ** 0.4 * (0.82 + 0.18 * np.sin(2.7 * x + 1.0))
        u0 = 0.54
        th = 0.012
        loops.append(xs(np.array([[u0, y - th], [u0 + h, y - th], [u0 + h, y + th], [u0, y + th]]), x))
    m.loft(X, loops, tag(ACCENT))
    eye(m, 0.5, cap=False, collar="band", pommel="flare")
    return body(-0.6, 0.6, 0.42, 0.5, 0.4)


def eclipsestone(m, rng):
    """An eclipse: a dark disc for a face, a ring of gold fire round it
    with the corona streaming off it, and one bright bead where the sun
    breaks through; a dark tapering body behind."""
    ring_x(m, [(0.5, -1.28), (0.56, -1.24), (0.58, -1.12), (0.5, -1.04)], HEAD, 32)
    ring_x(m, [(0.48, -1.06), (0.46, -0.6), (0.44, 0.0), (0.42, 0.5), (0.34, 0.85), (0.18, 1.05), (0.0, 1.12)],
           HEAD, 24)
    m.torus(T(-1.17, 0, 0) @ X, 0.63, 0.05, tag(ACCENT), n=44, k=8)
    for k in range(14):
        a = k * 2 * PI / 14 + 0.12
        L = (0.42 if k % 2 == 0 else 0.26) * rng.uniform(0.85, 1.15)
        pts = []
        for s in np.linspace(0, 1, 5):
            rr = 0.64 + L * s
            aa = a + 0.18 * s * s
            pts.append((-1.17 + 0.12 * s, np.cos(aa) * rr, -np.sin(aa) * rr))
        tube(m, pts, [0.04, 0.03, 0.02, 0.01, 0.003], ACCENT, k=6)
    _orb(m, (-1.17, 0.63 * np.cos(2.3), -0.63 * np.sin(2.3)), 0.08, GEM)
    ring_x(m, [(0.45, 0.38), (0.48, 0.42), (0.48, 0.56), (0.45, 0.6)], FIT, 24)
    eye(m, 0.46, cap=False, collar="band", shaft="oct", pommel="gem")
    return body(-0.5, 0.5, 0.46, 0.46, 0.5)


def constellation(m, rng):
    """A slim block of constellation stone strung with silver wire from
    star to star down either side, a crown of five silver prongs on its
    head, each tipped with a star."""
    hz, hy = 0.44, 0.38
    head_section(m, chamfered_rect(hz, hy, 0.14), -1.25, 1.25, HEAD, 0.05, 0.05)
    figs = {1: [(-0.98, -0.1), (-0.66, -0.2), (-0.34, -0.06), (-0.02, 0.06), (0.2, 0.22), (0.56, 0.17), (0.66, -0.08),
                (0.98, -0.16)],
            -1: [(-0.95, 0.16), (-0.6, -0.14), (-0.22, 0.1), (0.22, -0.18), (0.6, 0.06), (0.94, -0.2)]}
    for sy, fig in figs.items():
        y = sy * (hy + 0.004)
        for (xa, za), (xb, zb) in zip(fig[:-1], fig[1:]):
            tube(m, [(xa, y, za), (xb, y, zb)], [0.014, 0.014], FIT, k=5)
        for i, (x, z) in enumerate(fig):
            s = 0.07 + 0.04 * ((i * 7) % 3) / 2
            pts = [(a, s) for a in np.arange(4) * PI / 2] + [(a + PI / 4, s * 0.4) for a in np.arange(4) * PI / 2]
            star3d(m, T(x, y, z) @ SIDE, pts, s * 0.22, s * 0.6, tag(GEM))
    for x, h in ((-0.62, 0.36), (-0.31, 0.5), (0.0, 0.64), (0.31, 0.5), (0.62, 0.36)):
        tip = (x * 1.3, 0.0, -hz - h)
        tube(m, [(x, 0, -hz + 0.05), (x * 1.12, 0, -hz - h * 0.5), tip], [0.045, 0.032, 0.022], FIT, k=8)
        s = 0.12 + 0.05 * (h > 0.6)
        pts = [(a, s) for a in np.arange(4) * PI / 2] + [(a + PI / 4, s * 0.45) for a in np.arange(4) * PI / 2]
        star3d(m, T(tip[0], 0, tip[2] - s * 0.6) @ SIDE, pts, s * 0.25, s * 0.55, tag(GEM))
    eye(m, hz, cap=False, collar="band", grip="ridged", pommel="gem")
    return body(-0.6, 0.6, hy, hz, 0.42)


def planetarycore(m, rng):
    """A world of planetary core: a banded planet with a broad ring round
    it, tilted, its molten core drawn out through a neck to strike with."""
    sphere(m, 0.35, 0.62, HEAD, n=26)
    ring_x(m, [(0.22, -0.82), (0.24, -0.6), (0.3, -0.36), (0.36, -0.22)], FIT, 18)
    ring_x(m, [(0.34, -1.25), (0.4, -1.21), (0.43, -1.06), (0.38, -0.9), (0.24, -0.78)], GEM, 22)
    m.torus(T(-0.86, 0, 0) @ X, 0.3, 0.035, tag(FIT), n=24, k=6)
    m.torus(T(0.35, 0, 0) @ Rx(20) @ Ry(-6) @ np.diag([1, 1, 0.12, 1]), 1.0, 0.22, tag(ACCENT), n=56, k=10)
    eye(m, 0.5, cap=False, collar="band", grip="wrap", pommel="knob")
    return body(-0.3, 0.97, 0.62, 0.5, 0.42)


def genesis(m, rng):
    """Genesis stone: a round head whose back curls up into a nautilus,
    gold at its sutures, gold round its face."""
    ring_x(m, [(0.4, -1.25), (0.46, -1.2), (0.5, -1.0), (0.52, -0.4), (0.5, 0.0), (0.46, 0.22)], HEAD, 24)
    C = np.array([0.62, 0.42])  # (x, up)
    th0 = np.arctan2(-0.42, -0.42)
    rho0 = np.hypot(0.42, 0.42)
    th = th0 + np.linspace(0, 1.65 * 2 * PI, 46)
    rho = rho0 * np.exp(-0.2 * (th - th0))
    rad = 0.47 * np.exp(-0.225 * (th - th0)) + 0.01
    path = np.column_stack([C[0] + rho * np.cos(th), np.zeros_like(th), -(C[1] + rho * np.sin(th))])
    tube(m, path, rad, HEAD, k=18)
    for i in range(3, 36, 3):
        d = unit(path[i + 1] - path[i - 1])
        m.torus(aim(path[i], d) @ np.diag([1, 1, 1.6, 1]), rad[i] * 1.0, 0.012 + 0.012 * rad[i], tag(FIT),
                n=22, k=5)
    m.torus(T(-1.17, 0, 0) @ X, 0.43, 0.035, tag(FIT), n=30, k=6)
    for sy in (-1, 1):
        f = aim((-0.62, sy * 0.505, 0.0), (0, sy, 0))
        _cab(m, f, 0.1, 0.06, GEM)
        m.torus(f, 0.11, 0.02, tag(FIT), n=16, k=5)
    eye(m, 0.5, cap=False, collar="band", pommel="gem")
    return body(-0.55, 0.45, 0.5, 0.5, 0.4)


def astralstone(m, rng):
    """An orrery of astral stone: an eight-sided head, and on its crown a
    post with a glowing orb, three arms off it each carrying a world on
    its own silver orbit."""
    head_section(m, regular(8, 0.5, PI / 8), -1.25, 1.2, HEAD, 0.06, 0.06)
    for x in (-1.0, 0.95):
        hoop(m, regular(8, 0.5, PI / 8), x, 0.1, FIT)
    tube(m, [(0, 0, -0.4), (0, 0, -0.75), (0, 0, -1.05)], [0.06, 0.05, 0.045], FIT, k=10)
    _orb(m, (0, 0, -1.16), 0.15, GEM, n=18, rings=10)
    for z, a, rr, s in ((-0.62, 0.35, 0.78, 0.13), (-0.8, 2.55, 0.6, 0.1), (-0.96, 4.4, 0.42, 0.075)):
        pts = [(r * np.cos(a), r * np.sin(a), z + 0.04 * (r / rr) ** 2) for r in np.linspace(0, rr, 4)]
        tube(m, pts, [0.025, 0.022, 0.02, 0.018], FIT, k=6)
        c = np.array(pts[-1])
        tube(m, [c, c + (0, 0, -0.08)], [0.015, 0.015], FIT, k=5)
        _orb(m, c + (0, 0, -0.08 - s), s, ACCENT, n=14)
        m.torus(T(0, 0, z + 0.04), rr, 0.012, tag(FIT), n=44, k=5)
    eye(m, 0.46, cap=False, collar="langets", shaft="oct", pommel="gem")
    return body(-0.6, 0.6, 0.46, 0.46, 0.46)


# ---------------------------------------------------------------- crystals


def starlite(m, rng):
    """A starlite crystal, six-sided and pointed behind, ground flat in
    front, clasped in gold, a star of it shining on a gold spire above."""
    def hexa(r):
        return regular(6, r, 0.0)

    m.loft(X, [xs(hexa(0.32), -1.25), xs(hexa(0.5), -0.88), xs(hexa(0.5), 0.72), xs(hexa(0.015), 1.5)],
           tag(HEAD), caps=(True, False), flat=True)
    for x in (-0.62, 0.42):
        m.prism(X, hexa(0.54), bevelled_ring(x, 0.13), tag(FIT))
    tube(m, [(0, 0, -0.44), (0, 0, -0.75), (0, 0, -1.0)], [0.06, 0.045, 0.035], FIT, k=8)
    _orb(m, (0, 0, -1.0), 0.06, FIT)
    pts = [(a, 0.4 if k % 2 == 0 else 0.32) for k, a in enumerate(np.arange(4) * PI / 2)]
    pts += [(a + PI / 4, 0.16) for a in np.arange(4) * PI / 2]
    star3d(m, T(0, 0, -1.3) @ SIDE, pts, 0.07, 0.14, tag(ACCENT))
    eye(m, 0.5, cap=False, collar="band", grip="ridged", pommel="gem")
    return body(-0.6, 0.5, 0.5, 0.5, 0.32)


def bevelled_ring(x: float, w: float) -> list:
    return [(x - w / 2, 0.025), (x - w / 2 + 0.025, 0.0), (x + w / 2 - 0.025, 0.0), (x + w / 2, 0.025)]


def cometcrystal(m, rng):
    """A comet of crystal: a cut head swept back into a long faceted tail
    bending up, gold round its neck, chips of it trailing after."""
    t = np.linspace(0, 1, 15)
    x = -1.25 + 2.85 * t
    path = np.column_stack([x, np.zeros_like(x), -0.35 * np.clip((x + 0.3) / 1.9, 0, None) ** 2])
    r = np.where(x < -0.75, 0.32 + 0.3 * np.sqrt(np.clip((x + 1.25) / 0.5, 0, 1)),
                 0.62 * (1 - np.clip((x + 0.75) / 2.35, 0, 1)) ** 1.2) + 0.01
    _facet_path(m, path, r, HEAD, n=8)
    m.torus(T(0.25, 0, -0.02) @ X, 0.47, 0.04, tag(FIT), n=32, k=6)
    for i, s in enumerate(np.linspace(0, 1, 5)):
        c = np.array([1.75 + 0.3 * s, 0.1 * np.sin(4 * s + 1), -0.48 - 0.2 * s - 0.08 * np.cos(7 * s)])
        h = 0.13 * (1 - 0.55 * s)
        _bead(m, T(*c) @ Ry(70 + 30 * s) @ Rx(25 * i), h * 0.55, h, HEAD, n=5)
    eye(m, 0.56, cap=False, collar="band", pommel="gem")
    return body(-0.6, 0.5, 0.6, 0.56, 0.32)


def nebulacrystal(m, rng):
    """A cloud of nebula crystal, billowing, crystals breaking out of it,
    its front ground flat and rimmed in adamantite."""
    sphere(m, -0.65, 0.58, HEAD, n=24, start=-0.776)
    for c, r in (((0.0, 0.0, -0.04), 0.56), ((0.56, 0.05, 0.03), 0.46), ((0.2, 0.33, -0.26), 0.36),
                 ((0.25, -0.34, -0.22), 0.36), ((-0.36, 0.02, -0.4), 0.34), ((0.96, -0.05, -0.14), 0.3),
                 ((-0.25, -0.3, 0.12), 0.3), ((0.7, 0.3, 0.12), 0.28)):
        _orb(m, c, r, HEAD, n=18, rings=10)
    m.torus(T(-1.09, 0, 0) @ X, 0.37, 0.04, tag(FIT), n=28, k=6)
    for at, d, r, L in (((0.1, 0.2, -0.45), (0.1, 0.4, -1), 0.11, 0.34), ((0.62, -0.2, -0.3), (0.6, -0.3, -0.8), 0.1, 0.3),
                        ((1.0, 0.1, -0.1), (1, 0.25, -0.3), 0.09, 0.28), ((-0.3, -0.35, -0.3), (-0.2, -0.8, -0.6), 0.08, 0.22),
                        ((0.3, 0.45, -0.05), (0.15, 1, -0.2), 0.08, 0.25), ((-0.45, 0.25, -0.5), (-0.4, 0.5, -1), 0.07, 0.2)):
        point(m, at, d, r, L, r * 1.8, GEM, n=6)
    eye(m, 0.56, cap=False, collar="band", shaft="twist", pommel="gem")
    return body(-0.6, 0.6, 0.56, 0.56, 0.36)


def galaxycrystal(m, rng):
    """A cut crystal holding a galaxy, and the galaxy itself wheeling at its
    back: a bright core, three arms wound round it."""
    facet_lathe(m, X, [(0.36, -1.25, 0), (0.5, -1.12, 0.5), (0.56, -0.7, 0), (0.56, -0.1, 0.5), (0.46, 0.35, 0),
                       (0.3, 0.62, 0.5)], 8, tag(HEAD))
    ring_x(m, [(0.0, 0.58), (0.2, 0.62), (0.27, 0.72), (0.2, 0.82), (0.0, 0.86)], GEM, 18)
    F = _yz((0.72, 0.0, 0.0))
    for k in range(3):
        t = np.linspace(0, 1, 12)
        th = k * 2 * PI / 3 + 0.4 + 2.5 * t
        r = 0.14 + 0.95 * t
        pts = np.column_stack([np.cos(th) * r, np.sin(th) * r])
        poly = outline(pts, 0.38 * (1 - t) ** 0.7 + 0.03)
        blade(m, F, poly, 0.08, tag(ACCENT), edge=0.7)
    eye(m, 0.56, cap=False, collar="band", grip="ridged", pommel="gem")
    return body(-0.6, 0.5, 0.56, 0.56, 0.36)


def blackhole(m, rng):
    """A black hole: a dark ogive of a head with a ring of light round its
    face, its accretion wound round it in a glowing spiral, drawing chips
    of rock in after it."""
    def rad(x):
        t = (x + 1.25) / 2.75
        return 0.6 * (1 - np.clip(t, 0, 1) ** 2.2)

    xs_ = np.linspace(-1.1, 1.5, 12)
    ring_x(m, [(0.52, -1.25), (0.58, -1.2)] + [(rad(x) + 0.004, x) for x in xs_], HEAD, 24)
    m.torus(T(-1.19, 0, 0) @ X, 0.56, 0.04, tag(ACCENT), n=36, k=8)
    xa, xb, turns = -0.95, 1.3, 2.5
    phi0 = -2 * PI * turns * (0 - xa) / (xb - xa)
    x = np.linspace(xa, xb, 64)
    phi = phi0 + 2 * PI * turns * (x - xa) / (xb - xa)
    rr = np.array([rad(v) for v in x]) + 0.03
    path = np.column_stack([x, np.sin(phi) * rr, -np.cos(phi) * rr])
    s = (x - xa) / (xb - xa)
    tube(m, path, 0.05 * (1 - s) ** 0.6 + 0.006, ACCENT, k=8)
    for i, s0 in enumerate(np.linspace(0.62, 0.97, 6)):
        j = int(s0 * 63)
        out = unit([0.0, path[j, 1], path[j, 2]])
        c = path[j] + out * (0.12 + 0.12 * (1 - s0)) + np.array([-0.06, 0, 0])
        h = 0.085 * (1.2 - s0)
        _bead(m, T(*c) @ Rx(40 * i) @ Ry(25 * i), h * 0.6, h, HEAD, n=4)
    eye(m, 0.55, cap=False, collar="band", shaft="twist", pommel="spike")
    return body(-0.6, 0.6, 0.55, 0.55, 0.52)


def antimatter(m, rng):
    """Antimatter held in a cage: a burning orb between two hexagonal caps
    of titanium, five bars round it, a crystal for a pommel behind."""
    sphere(m, 0.0, 0.42, HEAD, n=24)
    hexa = regular(6, 0.6, PI / 6)
    m.prism(X, hexa, [(-1.25, 0.05), (-1.2, 0.0), (-0.66, 0.0), (-0.56, 0.06)], tag(FIT))
    m.prism(X, hexa, [(0.56, 0.06), (0.66, 0.0), (0.84, 0.0), (0.9, 0.05)], tag(FIT))
    for k in range(5):
        a = k * 2 * PI / 5
        y, z = 0.54 * np.sin(a), -0.54 * np.cos(a)
        tube(m, [(-0.6, y, z), (0.0, y * 1.04, z * 1.04), (0.6, y, z)], [0.04, 0.045, 0.04], FIT, k=8)
    for x in (-0.9, -0.75):
        m.torus(T(x, 0, 0) @ X, 0.62, 0.03, tag(FIT), n=6, k=4)
    for x in (-0.57, 0.57):
        m.torus(T(x, 0, 0) @ X, 0.4, 0.035, tag(ACCENT), n=28, k=6)
    point(m, (0.86, 0, 0), (1, 0, 0), 0.2, 0.25, 0.3, GEM, n=6)
    eye(m, 0.42, cap=False, collar="band", grip="ridged", pommel="ring")
    return body(-0.55, 0.55, 0.42, 0.42, 0.55)


def supernova(m, rng):
    """A star going supernova: its core, and a shell of crystal blown out
    of it in every direction, a gold face to strike with."""
    sphere(m, 0.0, 0.45, HEAD, n=24)
    dirs = _fibonacci(40)
    for d in dirs:
        if d @ np.array([-1.0, 0, 0]) > 0.72 or d @ np.array([0, 0, 1.0]) > 0.5:
            continue
        s = rng.uniform(0.75, 1.35)
        dist = rng.uniform(0.6, 0.82)
        f = aim(d * dist, d) @ Rz(rng.uniform(0, 360))
        facet_lathe(m, f, [(0.0, -0.06 * s, 0), (0.06 * s, 0.0, 0.5), (0.0, 0.2 * s, 0)], 5, tag(ACCENT),
                    caps=(False, False))
    flared(m, -1.25, -0.4, 0.42, 0.2, FIT, -1)
    eye(m, 0.45, cap=False, collar="band", grip="wrap", pommel="spike")
    return body(-0.45, 0.45, 0.45, 0.45, 0.42)


def aetherium(m, rng):
    """A pearl of aetherium on great wings of mithril, swept up and back,
    a gold halo floating over it."""
    ring_x(m, [(0.4, -1.27), (0.46, -1.21), (0.5, -0.9), (0.55, -0.3), (0.53, 0.35), (0.44, 0.85), (0.24, 1.18),
               (0.0, 1.3)], HEAD, 26)
    m.torus(T(-1.18, 0, 0) @ X, 0.46, 0.035, tag(FIT), n=30, k=6)
    feathers = ((8, 0.95), (20, 1.2), (32, 1.4), (44, 1.48), (56, 1.4), (68, 1.22), (80, 0.98))
    for sy in (-1, 1):
        for k, (ang, L) in enumerate(feathers):
            t = k / (len(feathers) - 1)
            f = T(-0.12 + 0.42 * t, sy * (0.44 + 0.05 * t), -0.04 - 0.22 * t) @ SIDE @ Rx(-sy * 8) @ Rz(ang)
            blade(m, f, leaf(L, 0.34, n=13, bend=-0.1), 0.035, tag(ACCENT), edge=0.5)
    m.torus(T(-0.15, 0, -1.02), 0.3, 0.03, tag(FIT), n=32, k=6)
    eye(m, 0.54, cap=False, collar="band", grip="wrap", pommel="flare")
    return body(-0.6, 0.6, 0.55, 0.54, 0.42)


def realityshard(m, rng):
    """A reality shard broken into slices that hang apart, each turned a
    little out of true, threaded on a gold rod."""
    bounds = ((-1.25, -0.86), (-0.66, -0.32), (-0.13, 0.2), (0.39, 0.72), (0.91, 1.2))
    for i, (x0, x1) in enumerate(bounds):
        k = 6
        a = np.arange(k) * 2 * PI / k + rng.uniform(-0.3, 0.3, k) + rng.uniform(0, PI)
        r = 0.52 * rng.uniform(0.78, 1.12, k) * (1 - 0.08 * abs(i - 2))
        sec = np.column_stack([np.cos(a) * r, np.sin(a) * r])
        roll = np.radians(rng.uniform(-16, 16))
        sec = sec @ np.array([[np.cos(roll), np.sin(roll)], [-np.sin(roll), np.cos(roll)]])
        off = rng.uniform(-0.03, 0.03, 2)
        s0 = np.zeros(2) if i == 0 else rng.uniform(-0.06, 0.06, 2)
        s1 = rng.uniform(-0.06, 0.06, 2)
        loops = []
        for x, sl, sc in ((x0, s0, 1.0), ((x0 + x1) / 2, (s0 + s1) / 2, 1.05), (x1, s1, 0.97)):
            p = sec * sc + off
            loops.append(np.column_stack([p, x + p @ sl]))
        m.loft(X, loops, tag(HEAD), flat=True)
    tube(m, [(-0.9, 0, 0), (0.0, 0, 0), (0.95, 0, 0)], [0.1, 0.1, 0.1], FIT, k=12)
    for x0, x1 in zip([b[1] for b in bounds[:-1]], [b[0] for b in bounds[1:]]):
        m.torus(T((x0 + x1) / 2, 0, 0) @ X, 0.15, 0.035, tag(FIT), n=16, k=6)
    for x, y, z in ((-0.74, 0.32, -0.34), (-0.22, -0.4, -0.2), (0.28, 0.2, -0.45), (0.78, -0.3, -0.3)):
        _bead(m, T(x, y * 1.15, z * 1.2) @ Rx(rng.uniform(0, 90)) @ Ry(rng.uniform(0, 90)), 0.06, 0.1, GEM, n=4)
    eye(m, 0.5, cap=False, collar="band", shaft="oct", pommel="gem")
    return body(-0.6, 0.6, 0.5, 0.5, 0.45)


def origincrystal(m, rng):
    """Origin crystal grown as a stella octangula, two tetrahedra through
    each other, one point ground flat to strike with, thin needles of
    light between the points."""
    u = -np.ones(3) / np.sqrt(3)
    e = np.array([-1.0, 0, 0])
    v = np.cross(u, e)
    c = u @ e
    K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    Rm = np.eye(3) + K + K @ K / (1 + c)
    dirs = [Rm @ np.array(sg) / np.sqrt(3) for sg in np.array(np.meshgrid([-1, 1], [-1, 1], [-1, 1])).T.reshape(-1, 3)]
    off = [d for d in dirs if abs(d[0]) < 0.9]
    a0 = np.arctan2(off[0][1], -off[0][2])
    roll = PI / 6 - a0
    Rx_ = np.array([[1, 0, 0], [0, np.cos(roll), -np.sin(roll)], [0, np.sin(roll), np.cos(roll)]])
    R = Rx_ @ Rm
    s = 0.62
    centre = np.zeros(3)
    for sg in np.array(np.meshgrid([-1, 1], [-1, 1], [-1, 1])).T.reshape(-1, 3):
        base = [R @ (s * sg[i] * np.eye(3)[i]) for i in range(3)]
        d = R @ sg / np.sqrt(3)
        mid = sum(base) / 3
        if d[0] < -0.9:  # the face: cut off square to the head
            apex = mid + d * 2.6
            tau = (-1.25 - mid[0]) / (apex[0] - mid[0])
            top = [b + (apex - b) * tau for b in base]
            for i in range(3):
                j = (i + 1) % 3
                _tri(m, [base[i], base[j], top[j]], centre, HEAD)
                _tri(m, [base[i], top[j], top[i]], centre, HEAD)
            _tri(m, top, centre, HEAD)
            continue
        L = 1.55 if d[0] > 0.9 else 1.2
        apex = d * L
        for i in range(3):
            _tri(m, [base[i], base[(i + 1) % 3], apex], centre, HEAD)
    for i in range(3):
        for sgn in (-1, 1):
            d = R @ (sgn * np.eye(3)[i])
            if d[2] > 0.55 or d[0] < -0.75:
                continue
            spike(m, d * 0.45, d, 0.03, 0.95, ACCENT, n=4)
    eye(m, 0.42, cap=False, collar="band", grip="wrap", pommel="gem")
    return body(-0.45, 0.45, 0.45, 0.42, 0.3)


def abyssalcore(m, rng):
    """An abyssal core: a cut crimson crystal with its dark heart showing
    through a stone either side, gripped from behind by black claws."""
    facet_lathe(m, X, [(0.36, -1.25, 0), (0.5, -1.1, 0.5), (0.56, -0.6, 0), (0.56, 0.3, 0.5), (0.5, 0.8, 0),
                       (0.3, 1.12, 0.5), (0.0, 1.34, 0)], 8, tag(HEAD), caps=(True, False))
    for sy in (-1, 1):
        f = aim((0.0, sy * 0.5, 0.0), (0, sy, 0))
        _cab(m, f, 0.2, 0.12, GEM)
        m.torus(f @ T(0, 0, 0.01), 0.21, 0.035, tag(ACCENT), n=22, k=6)
    prof = [(0.98, 0.3), (0.76, 0.62), (0.44, 0.77), (0.08, 0.77), (-0.24, 0.7), (-0.45, 0.55), (-0.54, 0.38)]
    for psi in (-62, -22, 22, 62):
        pts = []
        for i, (x, r) in enumerate(prof):
            a = np.radians(psi) * (1 + 0.06 * i)
            pts.append((x, np.sin(a) * r, -np.cos(a) * r))
        tube(m, pts, [0.16, 0.13, 0.1, 0.075, 0.05, 0.028, 0.006], ACCENT, k=8)
    m.torus(T(-1.17, 0, 0) @ X, 0.45, 0.035, tag(FIT), n=28, k=6)
    eye(m, 0.56, cap=False, collar="band", shaft="twist", grip="ridged", pommel="spike")
    return body(-0.6, 0.6, 0.56, 0.56, 0.4)


# ---------------------------------------------------------------- metals


def cometore(m, rng):
    """A forged comet-ore hammer: a round face on a squared body, a silver
    ring at its neck, and a comet's tail of ice crystals streaming off its
    back."""
    forged_face(m, -1.25, 0.42, 0.3, -0.45, HEAD)
    head_section(m, chamfered_rect(0.44, 0.36, 0.12), -0.5, 0.75, HEAD, 0.03, 0.04)
    m.torus(T(-0.52, 0, 0) @ X, 0.33, 0.04, tag(FIT), n=28, k=6)
    for dy, dz, L, r in ((0.0, -0.12, 1.0, 0.13), (0.24, -0.04, 0.8, 0.1), (-0.24, -0.04, 0.8, 0.1),
                         (0.12, -0.34, 0.72, 0.09), (-0.12, -0.34, 0.72, 0.09), (0.16, 0.12, 0.58, 0.08),
                         (-0.16, 0.12, 0.58, 0.08), (0.0, -0.5, 0.5, 0.07)):
        d = unit([1.0, dy, dz])
        point(m, (0.5, dy * 0.6, dz * 0.6), d, r * 1.1, L * 1.3, r * 2.4, ACCENT, n=6)
    eye(m, 0.44, cap=True, collar="band", grip="ridged", pommel="knob")
    return body(-0.5, 0.75, 0.36, 0.44, 0.42)


def solarite(m, rng):
    """A double-faced sledge of solarite, its faces flared and banded, and
    loops of its fire arching off its crown from foot to foot, as they do
    off the sun."""
    sec = chamfered_rect(0.4, 0.36, 0.13)
    head_section(m, sec, -0.85, 0.85, HEAD, 0.03, 0.03)
    forged_face(m, -1.25, 0.44, 0.3, -0.8, HEAD)
    ring_x(m, [(0.29, 0.8), (0.3, 0.9), (0.35, 1.04), (0.37, 1.13), (0.35, 1.18), (0.3, 1.22)], HEAD, 20)
    for x in (-0.72, 0.72):
        hoop(m, sec, x, 0.12, FIT)
    for (cx, psi, hw, H, w, lean) in ((-0.5, 30, 0.2, 0.36, 0.04, 28), (0.02, -20, 0.32, 0.62, 0.05, -18),
                                      (0.48, 70, 0.24, 0.46, 0.045, 32), (-0.15, 110, 0.18, 0.3, 0.035, -35)):
        d = np.array([np.cos(np.radians(psi)), np.sin(np.radians(psi)), 0.0])
        side = np.array([-d[1], d[0], 0.0])
        up = np.array([0, 0, -1.0]) * np.cos(np.radians(lean)) + side * np.sin(np.radians(lean))
        s_ = np.linspace(0, 1, 22)
        pts = [np.array([cx, 0, -0.38]) + d * hw * np.cos(PI * v) + up * H * np.sin(PI * v)
               + side * 0.08 * np.sin(2 * PI * v) for v in s_]
        tube(m, pts, w * (0.45 + 0.55 * np.sin(PI * s_)) + 0.008, ACCENT, k=8)
    eye(m, 0.4, cap=False, collar="band", grip="ridged", pommel="flare")
    return body(-0.85, 0.85, 0.36, 0.4, 0.44)


for _f in (moonrock, sunstone, moonstone, starstone, starlite, cometore, meteor, astralsigil, voidstone, stardust,
           cometcrystal, nebulacrystal, nebulaore, galaxycrystal, aurorastone, eclipsestone, constellation,
           planetarycore, blackhole, antimatter, supernova, aetherium, realityshard, origincrystal, genesis,
           solarite, astralstone, abyssalcore):
    designs.DESIGNS[_f.__name__] = _f

designs.LOOKS.update({
    "moonrock": {"accent": "silver"},
    "sunstone": {"gem_glow": 0.8},
    "moonstone": {"gem_glow": 0.7},
    "starstone": {"accent": "gold"},
    "starlite": {"cut": True, "accent_glow": 0.9},
    "cometore": {"accent": "ice", "accent_glow": 0.5},
    "meteor": {"accent": "molten", "accent_glow": 1.0},
    "astralsigil": {"etch": "runes", "fill": "gold"},
    "voidstone": {"accent": "amethyst", "accent_glow": 1.0},
    "stardust": {"accent": "gold", "accent_glow": 0.8},
    "cometcrystal": {"cut": True},
    "nebulacrystal": {"gem_glow": 0.6},
    "galaxycrystal": {"cut": True, "accent_glow": 0.7, "gem_glow": 1.0},
    "aurorastone": {"accent_glow": 0.6},
    "eclipsestone": {"accent": "solarite", "accent_glow": 1.0, "gem": "origincrystal", "gem_glow": 1.0},
    "constellation": {"gem": "starlite", "gem_glow": 1.0},
    "planetarycore": {"accent": "moonstone", "gem": "molten", "gem_glow": 1.0},
    "blackhole": {"accent": "nebulacrystal", "accent_glow": 1.0},
    "antimatter": {"gem_glow": 1.0, "accent_glow": 1.0},
    "supernova": {"accent_glow": 1.0},
    "aetherium": {"accent": "mithril"},
    "realityshard": {"cut": True, "gem_glow": 0.8},
    "origincrystal": {"cut": True, "accent_glow": 1.0},
    "genesis": {"gem": "origincrystal", "gem_glow": 1.0},
    "astralstone": {"accent": "planetarycore", "gem_glow": 1.0},
    "solarite": {"accent": "supernova", "accent_glow": 1.0},
    "abyssalcore": {"accent": "obsidian", "cut": True, "gem_glow": 1.0},
})

designs.FITTINGS.update({
    "moonrock": ("titanium", "moonwood"),
    "sunstone": ("gold", "heartwood"),
    "moonstone": ("silver", "balsa"),
    "starstone": ("orichalcum", "soulsteel"),
    "starlite": ("solarite", "moonwood"),
    "cometore": ("silver", "titanium"),
    "meteor": ("meteorite", "oak"),
    "astralsigil": ("gold", "soulsteel"),
    "voidstone": ("damascus", "soulsteel"),
    "stardust": ("mithril", "enchantedbark"),
    "cometcrystal": ("cometore", "moonwood"),
    "nebulacrystal": ("adamantite", "moonwood"),
    "nebulaore": ("guardianiron", "oak"),
    "galaxycrystal": ("titanium", "soulsteel"),
    "aurorastone": ("mithril", "pine"),
    "eclipsestone": ("solarite", "soulsteel"),
    "constellation": ("silver", "heartwood"),
    "planetarycore": ("orichalcum", "guardianiron"),
    "blackhole": ("guardianiron", "soulsteel"),
    "antimatter": ("titanium", "titanium"),
    "supernova": ("gold", "guardianiron"),
    "aetherium": ("gold", "moonwood"),
    "realityshard": ("solarite", "titanium"),
    "origincrystal": ("mithril", "moonwood"),
    "genesis": ("gold", "oak"),
    "solarite": ("orichalcum", "gold"),
    "astralstone": ("silver", "soulsteel"),
    "abyssalcore": ("damascus", "heartwood"),
})
