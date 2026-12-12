"""Hammers of the gem and elemental families (tools/catalogue.py): cut
stones in their settings, elemental rocks bound in iron, and the rarest
grown into one-off pieces (a frozen splash, wind fins, a moon with an
orbiting star, an hourglass in clock rings). Built in hammer space as
designs.py: the face at -X, +Z down the handle, +Y sideways."""

from __future__ import annotations

import numpy as np

import designs
from designs import (
    PI,
    aim,
    blade,
    body,
    crescent,
    eye,
    facet_lathe,
    leaf,
    lump,
    point,
    side_at,
    spike,
    star3d,
    tube,
    unit,
    xs,
)
from shapes import (
    ACCENT,
    FIT,
    GEM,
    HEAD,
    X,
    Rx,
    Ry,
    Rz,
    T,
    bevelled,
    chamfered_rect,
    head_section,
    hoop,
    regular,
    ring_x,
    tag,
)

# ---------------------------------------------------------------- pieces


def _ball(m, c, r: float, region: int, n: int = 12, rings: int = 7, squash=(1.0, 1.0, 1.0)) -> None:
    """A ball (or a squashed one) at c."""
    a = np.linspace(-PI / 2, PI / 2, rings)
    prof = [(r * np.cos(t), r * np.sin(t)) for t in a]
    m.lathe(T(*c) @ np.diag([*squash, 1.0]), prof, n, tag(region), caps=(False, False))


def _bipyramid(m, at, d, r: float, l0: float, l1: float, region: int, n: int = 6, phase: float = 0.0) -> None:
    """A shard pointed both ways: l1 along d, l0 back."""
    f = aim(np.asarray(at, float), np.asarray(d, float))
    poly = regular(n, r, phase)
    m.pyramid(f, poly, 0.0, l1, tag(region), cap=False)
    m.pyramid(f, poly, 0.0, -l0, tag(region), cap=False)


def _sweep(m, path, ref, secs, region: int, caps=(True, True), closed: bool = False, flat: bool = False) -> None:
    """Sections (k, 2) swept along a path: each laid out in (U, V), U the
    ref direction at that point squared to the path, V = path x U (so an
    anticlockwise section faces on along the path)."""
    P = np.asarray(path, float)
    n = len(P)
    loops = []
    for i in range(n):
        if closed:
            d = unit(P[(i + 1) % n] - P[(i - 1) % n])
        else:
            d = unit(P[min(i + 1, n - 1)] - P[max(i - 1, 0)])
        u = np.asarray(ref[i], float)
        u = unit(u - d * (u @ d))
        v = np.cross(d, u)
        s = np.asarray(secs[i], float)
        loops.append(P[i] + s[:, :1] * u + s[:, 1:2] * v)
    m.loft(np.eye(4), loops, tag(region), caps=caps, closed=closed, flat=flat)


def _ellipse(a: float, b: float, k: int = 8, turn: float = 0.0) -> np.ndarray:
    t = np.linspace(0, 2 * PI, k, endpoint=False)
    e = np.column_stack([np.cos(t) * a, np.sin(t) * b])
    c, s = np.cos(turn), np.sin(turn)
    return e @ np.array([[c, s], [-s, c]])


def _loop_tube(m, path, r: float, region: int, k: int = 6) -> None:
    """A closed round tube along a closed path."""
    P = np.asarray(path, float)
    c = P.mean(0)
    ref = [p - c for p in P]
    _sweep(m, P, ref, [_ellipse(r, r, k)] * len(P), region, closed=True)


def _superellipse(h: float, w: float, e: float = 2.5, k: int = 16) -> np.ndarray:
    t = np.linspace(0, 2 * PI, k, endpoint=False)
    c, s = np.cos(t), np.sin(t)
    return np.column_stack([h * np.sign(c) * np.abs(c) ** (2 / e), w * np.sign(s) * np.abs(s) ** (2 / e)])


def _flame(H: float, W: float, lean: float, wave: float = 0.0, n: int = 9) -> np.ndarray:
    """A flame's outline rising from (0, 0) to its tip at height H, swaying
    `wave` and leaning `lean` (as a share of H) toward +x at the top."""
    t = np.linspace(0, 1, n)
    c = lean * H * t ** 2 + wave * H * np.sin(2 * PI * t) * t
    w = W / 2 * (1 - t) ** 0.85 * (1 + 0.55 * np.sin(PI * t))
    right = np.column_stack([c + w, t * H])[:-1]
    left = np.column_stack([c - w, t * H])[:-1][::-1]
    return np.vstack([right, [[c[-1], H]], left])


def _spiral(c, r0: float, r1: float, turns: float, a0: float, n: int, sense: int = 1) -> np.ndarray:
    """(x, z) points along a spiral from radius r0 out to r1."""
    t = np.linspace(0, 1, n)
    a = a0 + sense * 2 * PI * turns * t
    r = r0 + (r1 - r0) * t
    return np.column_stack([c[0] + np.cos(a) * r, c[1] + np.sin(a) * r])


def _on_cheek(q2, y: float) -> np.ndarray:
    """(x, z) points onto the cheek at y."""
    q2 = np.asarray(q2, float)
    return np.column_stack([q2[:, 0], np.full(len(q2), y), q2[:, 1]])


def _blade_at(m, base, d, L: float, W: float, spin: float, region: int, bend: float = 0.0, depth: float = 0.035,
              tilt: float = 0.0) -> None:
    """A leaf-shaped blade (grass, a feather) from base along d."""
    f = aim(np.asarray(base, float), np.asarray(d, float)) @ Ry(-90) @ Rx(spin) @ Rz(tilt)
    blade(m, f, leaf(L, W, bend=bend), depth, tag(region), edge=0.6)


def _drip(m, at, L: float, r: float, region: int, n: int = 6) -> None:
    """A crystal drip hanging from `at`: a neck, a swelling, a point."""
    prof = [(r * 0.75, -0.04), (r * 0.55, L * 0.3), (r, L * 0.62), (r * 0.85, L * 0.78), (0.0, L)]
    m.lathe(aim(np.asarray(at, float), (0.0, 0.0, 1.0)), prof, n, tag(region), caps=(False, False), flat=True)


# ---------------------------------------------------------------- gems (rare)


def aquamarine(m, rng):
    """A long six-sided aquamarine, step cut at both ends, in a silver
    cage: a bar down each edge, banded at both ends and the waist."""
    R = 0.52
    hexa = regular(6, R, 0.0)  # an edge along the top and the bottom, flat cheeks
    m.prism(X, hexa, [(-1.3, 0.16), (-1.26, 0.09), (-1.2, 0.03), (-1.14, 0.0), (1.06, 0.0), (1.13, 0.05),
                      (1.2, 0.12), (1.25, 0.2)], tag(HEAD))
    for x0, x1 in ((-1.0, -0.88), (-0.26, 0.26), (0.8, 0.92)):
        m.prism(X, regular(6, R + 0.055, 0.0), bevelled(x0, x1, 0.02, 0.02), tag(FIT))
    for k in range(6):
        if k == 3:
            continue  # the handle comes up through the bottom edge
        a = k * PI / 3
        off = np.array([0.0, np.sin(a), -np.cos(a)]) * (R + 0.035)
        tube(m, [np.array([x, 0, 0]) + off for x in (-0.94, -0.3, 0.3, 0.86)], [0.03] * 4, FIT, k=6)
    eye(m, R, cap=False, collar="band", pommel="gem", shaft="oct")
    return body(-0.26, 0.26, R * 0.87, R, 0.38)


def rosequartz(m, rng):
    """A rose quartz egg cut as a rounded brilliant, tables at both ends,
    in a gold collar and two fine rings."""
    xsq = np.array([-1.25, -1.16, -1.0, -0.74, -0.4, 0.0, 0.4, 0.74, 1.0, 1.14, 1.2])
    rad = np.array([0.32, 0.46, 0.56, 0.62, 0.64, 0.64, 0.62, 0.56, 0.44, 0.32, 0.22])
    rings = [(r, x, 0.5 * (i % 2)) for i, (r, x) in enumerate(zip(rad, xsq))]
    facet_lathe(m, X, rings, 14, tag(HEAD))
    ring_x(m, [(0.6, -0.2), (0.68, -0.16), (0.68, 0.16), (0.6, 0.2)], FIT, 24)
    for x, r in ((-0.6, 0.63), (0.6, 0.63)):
        m.torus(T(x, 0, 0) @ X, r, 0.022, tag(FIT), n=28, k=6)
    eye(m, 0.64, cap=False, collar="band", pommel="knob")
    return body(-0.2, 0.2, 0.64, 0.64, 0.32)


def jade(m, rng):
    """A carved jade block with raised collars at both ends and a cloud
    scroll in relief on each cheek."""
    hz, hy = 0.5, 0.4
    sec = chamfered_rect(hz, hy, 0.14)
    m.prism(X, sec, [(-1.25, 0.08), (-1.19, 0.0), (-0.92, 0.0), (-0.86, 0.04), (0.78, 0.04), (0.84, 0.0),
                     (1.12, 0.0), (1.2, 0.08)], tag(HEAD))
    # a ruyi cloud: two curls joined by a sweep, the left one curling up
    # (x, z) on the cheek, z down: each curl turns the same way, the left
    # one out to its top, the right one in from its top, an arch between
    a = _spiral((-0.4, 0.06), 0.03, 0.16, 1.25, -PI / 2 - 2 * PI * 1.25, 28, 1)
    b = _spiral((0.36, 0.06), 0.16, 0.03, 1.25, -PI / 2, 28, 1)
    mid = np.array([a[-1] + (b[0] - a[-1]) * t + np.array([0.0, -0.07 * np.sin(PI * t)])
                    for t in np.linspace(0.12, 0.88, 7)])
    path = np.vstack([a, mid, b])
    rr = 0.016 + 0.022 * np.sin(PI * np.linspace(0, 1, len(path))) ** 0.5
    for sy in (-1, 1):
        tube(m, _on_cheek(path, sy * (hy - 0.04 + 0.006)), rr, HEAD, k=7)
    eye(m, hz, cap=False, collar="band", pommel="ring", grip="none")
    return body(-0.3, 0.3, hy, hz, 0.4)


def clearcrystal(m, rng):
    """A square step cut turned on its corner, sitting in a silver saddle
    with a prong over each upper face at both ends."""
    R = 0.66
    m.prism(X, regular(4, R, 0.0), [(-1.28, 0.18), (-1.24, 0.11), (-1.18, 0.05), (-1.12, 0.0), (1.1, 0.0),
                                     (1.16, 0.05), (1.22, 0.11), (1.26, 0.18)], tag(HEAD))
    t = 0.07
    n1 = np.array([-1.0, 1.0]) / np.sqrt(2)  # out of the lower faces (local up, sideways)
    n2 = np.array([-1.0, -1.0]) / np.sqrt(2)
    p1 = np.array([-0.24, R - 0.24])
    p2 = np.array([-0.24, -(R - 0.24)])
    saddle = np.array([p1, [-R, 0.0], p2, p2 + t * n2, [-R - t * 1.414, 0.0], p1 + t * n1])
    m.prism(X, saddle, bevelled(-0.62, 0.62, 0.03, 0.03), tag(FIT))
    for x in (-0.48, 0.48):
        for sy in (-1, 1):
            r_ = 0.034
            k_ = r_ / np.sqrt(2)
            pth = [(x, sy * (R - 0.24 + 0.05), 0.22), (x, sy * (R + r_), 0.0), (x, sy * (R - 0.1 + k_), -0.1 - k_),
                   (x, sy * (R - 0.2 + k_), -0.2 - k_)]
            tube(m, pth, [0.04, r_, r_, r_ * 0.9], FIT, k=6)
            _ball(m, pth[-1], 0.042, FIT, n=8, rings=5)
    eye(m, R + t * 1.414, cap=False, collar="band", pommel="gem")
    return body(-0.4, 0.4, R, R, 0.36)


# ---------------------------------------------------------------- elemental (rare)


def froststone(m, rng):
    """A hewn stone block in two iron bands, icicles hanging all along its
    lower edges."""
    hz, hy = 0.52, 0.44
    sec = chamfered_rect(hz, hy, 0.08) + rng.normal(0, 0.012, (8, 2))
    m.prism(X, sec, [(-1.22, 0.05), (-1.17, 0.0), (1.12, 0.0), (1.18, 0.06)], tag(HEAD))
    for x in (-0.62, 0.62):
        hoop(m, sec, x, 0.18, FIT)
    for sy in (-1, 1):
        for x in np.concatenate([np.linspace(-1.05, -0.78, 2), np.linspace(-0.45, 0.42, 4), np.linspace(0.8, 1.06, 2)]):
            x += rng.uniform(-0.04, 0.04)
            L = rng.uniform(0.14, 0.42) * (0.7 if abs(x) < 0.3 else 1.0)
            spike(m, (x, sy * (hy - 0.05), hz - 0.04), (0.0, sy * 0.12, 1.0), rng.uniform(0.045, 0.07), L, HEAD, n=6,
                  phase=rng.uniform(0, 1))
    for x in (1.0, 1.1):  # and off the back
        spike(m, (x + 0.08, rng.uniform(-0.2, 0.2), hz - 0.06), (0.3, 0.0, 1.0), 0.06, rng.uniform(0.2, 0.32), HEAD,
              n=6)
    eye(m, hz, cap=True, collar="band", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.42)


def oceanstone(m, rng):
    """A blue stone with a wave rearing up from its back and curling over
    its top, spray flying off the crest, and a bronze band at the face."""
    hz, hy = 0.48, 0.42
    m.prism(X, chamfered_rect(hz, hy, 0.16), [(-1.24, 0.06), (-1.18, 0.0), (1.0, 0.0), (1.08, 0.06)], tag(HEAD))
    head_section(m, chamfered_rect(hz + 0.04, hy + 0.04, 0.18), -1.02, -0.86, FIT, 0.02, 0.02)
    # the wave seen from the side (x along the head, y up): its back
    # rising off the stone, the crest, the lip curling over and down, the
    # hollow under it, and its foot sunk in the top of the stone
    wave = np.array([[1.04, 0.3], [0.9, 0.5], [0.66, 0.72], [0.38, 0.88], [0.08, 0.98], [-0.2, 0.98],
                     [-0.42, 0.9], [-0.56, 0.76], [-0.6, 0.62], [-0.54, 0.52], [-0.46, 0.56], [-0.44, 0.66],
                     [-0.34, 0.76], [-0.18, 0.78], [-0.04, 0.7], [0.04, 0.56], [0.08, 0.4], [0.2, 0.32], [1.0, 0.3]])
    m.extrude(side_at(0.0), wave, 0.62, tag(HEAD))
    for c, r in (((-0.62, 0.14, -0.86), 0.06), ((-0.72, -0.12, -0.74), 0.045), ((-0.58, -0.04, -1.0), 0.04),
                 ((-0.8, 0.06, -0.9), 0.03), ((-0.5, 0.24, -0.66), 0.035)):
        _ball(m, c, r, HEAD, n=8, rings=5)
    eye(m, hz, cap=True, collar="band", pommel="knob", grip="ridged")
    return body(-0.5, 0.5, hy, hz, 0.4)


def _twisted_ring(m, frame, R: float, a: float, b: float, twist: float, region: int, n: int = 28, k: int = 8) -> None:
    """A ring round the frame's local Z, its section an ellipse that turns
    `twist` times as it goes round."""
    loops = []
    for i, t in enumerate(np.linspace(0, 2 * PI, n, endpoint=False)):
        radial = np.array([np.cos(t), np.sin(t), 0.0])
        psi = twist * t
        sec = _ellipse(a, b, k, psi)
        loops.append(np.array([radial * (R + u) - np.array([0, 0, w]) for u, w in sec]))
    m.loft(frame, loops, tag(region), closed=True)


def windstone(m, rng):
    """A wind-worn stone with a twisting tunnel blown through its back."""
    secs = lump(m, -1.22, 0.36, 0.55, rng, sides=10, rings=5, jag=0.06, rounding=0.3, flat=False)
    _twisted_ring(m, T(0.76, 0, 0) @ Rx(90), 0.44, 0.17, 0.27, 1.0, HEAD)
    hoop(m, secs[1][1], secs[1][0], 0.16, FIT)
    eye(m, 0.52, cap=True, collar="none", pommel="knob")
    return body(-0.45, 0.3, 0.52, 0.52, 0.4)


def volcanicrock(m, rng):
    """A lump of scoria, bubbly knobs fused on, in a rusted iron strap."""
    secs = lump(m, -1.2, 1.08, 0.6, rng, sides=11, rings=7, jag=0.16, rounding=0.45, flat=False)
    for _ in range(6):
        x = rng.uniform(-0.6, 0.9)
        ang = rng.uniform(-PI * 0.65, PI * 0.65)
        d = np.array([0.0, np.sin(ang), -np.cos(ang)])
        r = rng.uniform(0.12, 0.22)
        _ball(m, np.array([x, 0, 0]) + d * (0.5 - r * 0.3), r, HEAD, n=10, rings=6,
              squash=(rng.uniform(0.8, 1.2), 1.0, rng.uniform(0.7, 1.0)))
    hoop(m, secs[1][1], secs[1][0] + 0.12, 0.2, FIT)
    eye(m, 0.56, cap=False, collar="band", pommel="none")
    return body(-0.45, 0.45, 0.58, 0.58, 0.44)


def earthcore(m, rng):
    """A clod of packed earth, pebbles pressed in its top and tufts of
    grass growing out of it."""
    secs = lump(m, -1.2, 1.05, 0.58, rng, sides=9, rings=6, jag=0.15, rounding=0.5, flat=False, squash=(0.92, 1.05))
    for _ in range(7):  # pebbles half sunk in the top and sides
        x = rng.uniform(-0.8, 0.8)
        ang = rng.uniform(-PI * 0.55, PI * 0.55)
        d = np.array([0.0, np.sin(ang), -np.cos(ang)])
        r = rng.uniform(0.07, 0.12)
        _ball(m, np.array([x, 0, 0]) + d * 0.5, r, GEM, n=9, rings=5, squash=(1.3, 1.0, 0.65))
    for _ in range(7):  # tufts
        x = rng.uniform(-0.85, 0.85)
        y = rng.uniform(-0.25, 0.25)
        base = np.array([x, y, -np.sqrt(max(0.5 ** 2 - y * y, 0.05)) + 0.03])
        for _ in range(int(rng.integers(3, 6))):
            d = unit([rng.normal(0, 0.3), rng.normal(0, 0.3), -1.0])
            _blade_at(m, base + rng.normal(0, 0.025, 3) * [1, 1, 0], d, rng.uniform(0.2, 0.42), rng.uniform(0.05, 0.07),
                      rng.uniform(0, 180), ACCENT, bend=rng.uniform(-0.25, 0.25), depth=0.025)
    hoop(m, secs[1][1], secs[1][0], 0.16, FIT)
    eye(m, 0.56, cap=False, collar="band", pommel="knob", shaft="knot")
    return body(-0.45, 0.45, 0.58, 0.56, 0.42)


def earthstone(m, rng):
    """A knapped tan rock with a mossy hump on its back, grass in it."""
    secs = lump(m, -1.2, 1.1, 0.58, rng, sides=8, rings=6, jag=0.11, rounding=0.42)
    dome = aim(np.array([0.15, 0.0, -0.42]), (0.0, 0.0, -1.0)) @ np.diag([1.0, 1.55, 1.0, 1.0])
    m.lathe(dome, [(0.5, -0.05), (0.48, 0.08), (0.4, 0.2), (0.27, 0.29), (0.12, 0.33), (0.0, 0.34)], 16, tag(ACCENT),
            caps=(False, False))
    for _ in range(5):
        a = rng.uniform(0, 2 * PI)
        r = rng.uniform(0.0, 0.25)
        base = np.array([0.15 + np.cos(a) * r * 1.5, np.sin(a) * r, -0.74 + r * 0.45])
        for _ in range(3):
            d = unit([rng.normal(0, 0.3), rng.normal(0, 0.3), -1.0])
            _blade_at(m, base, d, rng.uniform(0.16, 0.3), 0.05, rng.uniform(0, 180), ACCENT, bend=0.2, depth=0.022)
    hoop(m, secs[1][1], secs[1][0], 0.18, FIT)
    eye(m, 0.55, cap=False, collar="langets", pommel="knob")
    return body(-0.45, 0.45, 0.58, 0.55, 0.42)


# ---------------------------------------------------------------- epic


def diamond(m, rng):
    """Two brilliants culet to culet, held in a platinum collar by six
    claws over each girdle: a table to strike with at either end."""
    front = [(0.36, -1.26, 0), (0.52, -1.15, 0.5), (0.64, -0.98, 0), (0.66, -0.92, 0), (0.66, -0.86, 0),
             (0.36, -0.34, 0.5), (0.24, -0.16, 0)]
    back = [(0.24, 0.16, 0), (0.36, 0.34, 0.5), (0.62, 0.8, 0), (0.62, 0.86, 0), (0.6, 0.92, 0), (0.48, 1.06, 0.5),
            (0.32, 1.16, 0)]
    facet_lathe(m, X, front, 16, tag(HEAD), caps=(True, False))
    facet_lathe(m, X, back, 16, tag(HEAD), caps=(False, True))
    ring_x(m, [(0.3, -0.4), (0.4, -0.36), (0.36, -0.2), (0.34, 0.0), (0.36, 0.2), (0.4, 0.36), (0.3, 0.4)], FIT, 24)
    for sx, girdle, r in ((-1, 0.89, 0.66), (1, 0.83, 0.62)):
        for k in range(6):
            a = (k + 0.5) * PI / 3
            d = np.array([0.0, np.sin(a), -np.cos(a)])
            pth = [np.array([sx * 0.36, 0, 0]) + d * 0.38, np.array([sx * 0.62, 0, 0]) + d * (0.52),
                   np.array([sx * (girdle - 0.02), 0, 0]) + d * (r + 0.035),
                   np.array([sx * (girdle + 0.06), 0, 0]) + d * (r - 0.03)]
            tube(m, pth if sx > 0 else pth, [0.04, 0.038, 0.035, 0.018], FIT, k=6)
    eye(m, 0.4, cap=False, collar="band", pommel="gem", shaft="oct")
    return body(-0.4, 0.4, 0.4, 0.4, 0.36)


def blackopal(m, rng):
    """A thick polished tablet of black opal, a soulsteel frame inlaid
    round each cheek and a soulsteel cap on its back."""
    xsq = np.linspace(-1.25, 1.22, 14)
    loops = []
    for x in xsq:
        f = max(1 - (abs(x) / 1.34) ** 4, 0.02) ** 0.25
        loops.append(xs(_superellipse(0.6 * f, 0.4 * (0.8 + 0.2 * f), 3.0, 18), x))
    m.loft(X, loops, tag(HEAD), caps=(True, True))
    cap = [xs(_superellipse(0.6 * max(1 - (x / 1.34) ** 4, 0.02) ** 0.25 + 0.035,
                            0.4 * (0.8 + 0.2 * max(1 - (x / 1.34) ** 4, 0.02) ** 0.25) + 0.035, 3.0, 18), x)
           for x in (0.86, 0.9, 1.0, 1.04)]
    m.loft(X, cap, tag(FIT), caps=(False, False))
    t = np.linspace(0, 2 * PI, 40, endpoint=False)
    c, s = np.cos(t), np.sin(t)
    fx = 0.84 * np.sign(c) * np.abs(c) ** (2 / 4) - 0.05
    fz = 0.36 * np.sign(s) * np.abs(s) ** (2 / 4)
    fo = np.maximum(1 - (np.abs(fx) / 1.34) ** 4, 0.02) ** 0.25
    hw, ww = 0.6 * fo, 0.4 * (0.8 + 0.2 * fo)
    fy = ww * np.clip(1 - np.abs(fz / hw) ** 3, 0, 1) ** (1 / 3)
    for sy in (-1, 1):
        path = np.column_stack([fx, sy * (fy + 0.004), fz])
        _loop_tube(m, path, 0.03, FIT, k=6)
    eye(m, 0.6, cap=False, collar="band", pommel="gem")
    return body(-0.4, 0.4, 0.4, 0.6, 0.38)


def watercrystal(m, rng):
    """An octagonal blue crystal whose back has burst into a frozen
    splash: a crown of spouts, each throwing off a drop, and a jet."""
    R = 0.55
    m.prism(X, regular(8, R, PI / 8), [(-1.26, 0.1), (-1.21, 0.04), (-1.15, 0.0), (0.6, 0.0), (0.66, 0.06)],
            tag(HEAD), caps=(True, True))
    for x0, x1 in ((-0.98, -0.86), (-0.22, 0.22)):
        m.prism(X, regular(8, R + 0.05, PI / 8), bevelled(x0, x1, 0.02, 0.02), tag(FIT))
    # the splash: a thin crown flaring out of the back, its rim breaking
    # into spouts that throw off drops, a jet rising in the middle
    crown = [(0.44, 0.6), (0.47, 0.72), (0.52, 0.86), (0.58, 0.98), (0.63, 1.06), (0.61, 1.09), (0.55, 1.02),
             (0.49, 0.92), (0.43, 0.82), (0.0, 0.76)]
    m.lathe(X, [(r, x) for r, x in crown], 18, tag(ACCENT), caps=(False, False), flat=True)
    k = 10
    for i in range(k):
        a = 2 * PI * (i + 0.5) / k + rng.uniform(-0.1, 0.1)
        d = np.array([0.0, np.sin(a), -np.cos(a)])
        L = rng.uniform(0.8, 1.2)
        pth = [np.array([1.04, 0, 0]) + d * 0.6, np.array([1.12, 0, 0]) + d * (0.64 + 0.04 * L),
               np.array([1.18 + 0.04 * L, 0, 0]) + d * (0.68 + 0.09 * L)]
        tube(m, pth, [0.04, 0.026, 0.008], ACCENT, k=6)
        if rng.uniform() < 0.7:
            _ball(m, np.array([1.25 + 0.06 * L, 0, 0]) + d * (0.72 + 0.13 * L), rng.uniform(0.028, 0.04), ACCENT,
                  n=8, rings=5)
    tube(m, [(0.76, 0, 0), (1.0, 0, 0), (1.2, 0, 0), (1.34, 0, 0)], [0.12, 0.08, 0.05, 0.015], ACCENT, k=9)
    _ball(m, (1.44, 0.0, 0.0), 0.055, ACCENT, n=10, rings=6)
    eye(m, R * 0.92, cap=False, collar="band", pommel="gem")
    return body(-0.22, 0.22, R * 0.92, R * 0.92, 0.42)


def frostcrystal(m, rng):
    """A six-sided ice plate standing on edge, a twelve-pointed snowflake
    raised on each cheek, frost spikes fanning from its rim, and a squared
    ice nose to strike with."""
    R, th, cx = 0.8, 0.34, 0.12
    m.prism(side_at(0.0, cx), regular(6, R, PI / 6), [(-th, 0.06), (-th + 0.06, 0.0), (th - 0.06, 0.0), (th, 0.06)],
            tag(HEAD))
    head_section(m, chamfered_rect(0.4, 0.3, 0.1), -1.26, -0.5, HEAD, 0.06, 0.0)
    pts = [(k * PI / 6, 0.6 if k % 2 == 0 else 0.26) for k in range(12)]
    for sy in (-1, 1):
        star3d(m, side_at(sy * (th - 0.01), cx), pts, 0.07, 0.12, tag(HEAD))
    for ang in (30, 90, -30):
        a = np.radians(ang)
        d = np.array([np.cos(a), 0.0, -np.sin(a)])
        at = np.array([cx, 0, 0]) + d * (R - 0.1)
        point(m, at, d, 0.09, 0.2, 0.28, HEAD, n=6)
        side = unit(np.cross(d, [0.0, 1.0, 0.0]))
        for s_ in (-1, 1):
            dd = unit(d + s_ * 0.5 * side)
            point(m, at - d * 0.04, dd, 0.06, 0.12, 0.2, HEAD, n=6)
    eye(m, 0.7, cap=False, collar="langets", pommel="spike")
    return body(-0.45, 0.45, th, 0.7, 0.34)


def flamecrystal(m, rng):
    """A cut orange crystal with flame-shaped crystal tongues licking up
    from its top, leaning back as if it were being swung."""
    hz, hy = 0.46, 0.4
    m.prism(X, chamfered_rect(hz, hy, 0.14), [(-1.26, 0.14), (-1.22, 0.07), (-1.16, 0.0), (1.08, 0.0), (1.14, 0.07),
                                               (1.18, 0.14)], tag(HEAD))
    # flames in clumps: a tall tongue and lesser ones beside it, each
    # swaying, all leaning back as if the hammer were swung
    for x, H in ((-0.78, 0.5), (-0.22, 0.85), (0.38, 0.75), (0.9, 0.5)):
        H *= rng.uniform(0.9, 1.1)
        for dx, dy, k, lean in ((0.0, 0.0, 1.0, 0.45), (-0.16, 0.12, 0.55, 0.65), (0.15, -0.12, 0.6, 0.3),
                                (0.06, 0.16, 0.4, 0.8)):
            flame = _flame(H * k, 0.34 * (0.6 + 0.4 * k), lean, rng.uniform(-0.16, 0.16), 12)
            f = side_at(dy, x + dx, -(hz - 0.1)) @ Ry(rng.uniform(-40, 40)) @ Rx(rng.uniform(-10, 10))
            blade(m, f, flame, 0.09 * (0.6 + 0.4 * k), tag(HEAD), edge=0.5)
    for sy in (-1, 1):
        flame = _flame(0.4, 0.22, 0.7, 0.06, 9)
        blade(m, side_at(sy * 0.22, 1.05, -0.1) @ Rz(-35), flame, 0.07, tag(HEAD), edge=0.5)
    eye(m, hz, cap=False, collar="band", pommel="gem", grip="ridged")
    return body(-0.4, 0.4, hy, hz, 0.38)


def blazestone(m, rng):
    """A red stone block with three chimney vents on its back, each
    with a molten pool and a flame standing out of it."""
    hz, hy = 0.5, 0.44
    m.prism(X, chamfered_rect(hz, hy, 0.1), [(-1.24, 0.05), (-1.19, 0.0), (1.1, 0.0), (1.16, 0.05)], tag(HEAD))
    for at, d in (((0.62, 0.0, -0.46), (0.25, 0.0, -1.0)), ((1.1, 0.18, -0.12), (1.0, 0.2, -0.45)),
                  ((1.1, -0.2, 0.16), (1.0, -0.2, -0.25))):
        f = aim(np.array(at), np.array(d))
        m.lathe(f, [(0.22, -0.14), (0.225, 0.12), (0.19, 0.25), (0.15, 0.265)], 12, tag(HEAD), caps=(False, False))
        m.lathe(f, [(0.155, 0.245), (0.0, 0.25)], 12, tag(ACCENT))
        g = f @ Ry(-90)
        for spin, k in ((0, 1.0), (90, 0.7)):
            blade(m, g @ T(0.24, 0, 0) @ Rx(spin) @ Rz(-90), _flame(0.48 * k, 0.24 * k, 0.3, 0.06, 9), 0.06,
                  tag(ACCENT), edge=0.55)
    head_section(m, chamfered_rect(hz + 0.04, hy + 0.04, 0.12), -1.0, -0.88, FIT, 0.02, 0.02)
    eye(m, hz, cap=True, collar="band", pommel="knob", shaft="oct")
    return body(-0.5, 0.5, hy, hz, 0.42)


def emberstone(m, rng):
    """A charred block studded with glowing coals in iron cups, iron
    bands at both ends."""
    hz, hy = 0.5, 0.45
    sec = chamfered_rect(hz, hy, 0.16)
    m.prism(X, sec, [(-1.22, 0.06), (-1.16, 0.0), (1.1, 0.0), (1.16, 0.06)], tag(HEAD))
    for x0 in (-1.02, 0.86):
        head_section(m, chamfered_rect(hz + 0.04, hy + 0.04, 0.18), x0, x0 + 0.16, FIT, 0.02, 0.02)
    spots = [(x, sy * hy, z) for x in (-0.55, 0.0, 0.55) for z in (-0.2, 0.18) for sy in (-1, 1)]
    spots += [(x, 0.0, -hz) for x in (-0.55, 0.0, 0.55)]
    for x, y, z in spots:
        x += rng.uniform(-0.04, 0.04)
        n = np.array([0.0, np.sign(y), 0.0]) if y else np.array([0.0, 0.0, -1.0])
        f = aim(np.array([x, y, z]), n)
        m.lathe(f, [(0.1, -0.03), (0.125, 0.0), (0.125, 0.02), (0.1, 0.035)], 10, tag(FIT), caps=(False, False))
        m.lathe(f, [(0.095, -0.02), (0.09, 0.03), (0.06, 0.07), (0.0, 0.085)], 10, tag(GEM), caps=(False, False))
    eye(m, hz, cap=False, collar="langets", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.42)


def lavastone(m, rng):
    """A crusted lava bomb, molten rock bulging out through its crust in
    places, a molten drip off its tail."""
    secs = lump(m, -1.22, 1.12, 0.6, rng, sides=10, rings=7, jag=0.12, rounding=0.5, twist=0.6)
    for _ in range(5):
        x = rng.uniform(-0.7, 0.85)
        ang = rng.uniform(-PI * 0.7, PI * 0.7)
        d = np.array([0.0, np.sin(ang), -np.cos(ang)])
        r = rng.uniform(0.13, 0.2)
        _ball(m, np.array([x, 0, 0]) + d * (0.52 - r * 0.45), r, ACCENT, n=10, rings=6, squash=(1.3, 1.0, 1.0))
    m.lathe(aim(np.array([1.0, 0.0, 0.22]), (0.3, 0.0, 1.0)),
            [(0.12, -0.05), (0.1, 0.12), (0.13, 0.22), (0.1, 0.3), (0.0, 0.36)], 10, tag(ACCENT), caps=(False, False))
    eye(m, 0.55, cap=False, collar="band", pommel="spike", shaft="oct")
    return body(-0.45, 0.45, 0.58, 0.55, 0.42)


def stormstone(m, rng):
    """A grey-violet stone, a swirl of cloud puffs wrapping round its back
    and spinning off behind it."""
    hz, hy = 0.46, 0.42
    m.prism(X, chamfered_rect(hz, hy, 0.15), [(-1.24, 0.05), (-1.19, 0.0), (0.82, 0.0), (0.92, 0.1)], tag(HEAD))
    for i in range(22):  # a ring of cloud wound round its back, puffs on puffs, swirling as it goes
        a = 2 * PI * i / 22 + rng.uniform(-0.08, 0.08)
        R = 0.6 + 0.05 * np.sin(3 * a)
        x = 0.62 + 0.12 * np.sin(a + 0.6)
        c = np.array([x, np.sin(a) * R, -np.cos(a) * R]) + rng.normal(0, 0.025, 3)
        r = rng.uniform(0.15, 0.22) * (0.8 if np.cos(a) < -0.5 else 1.0)
        _ball(m, c, r, ACCENT, n=10, rings=6, squash=(1.15, 1.0, 1.0))
        if rng.uniform() < 0.5:
            _ball(m, c * [1, 1.12, 1.12] + [rng.uniform(-0.12, 0.12), 0, 0], r * 0.6, ACCENT, n=8, rings=5)
    head_section(m, chamfered_rect(hz + 0.04, hy + 0.04, 0.17), -0.98, -0.86, FIT, 0.02, 0.02)
    eye(m, hz, cap=False, collar="band", pommel="knob")
    return body(-0.4, 0.4, hy, hz, 0.4)


def thunderstone(m, rng):
    """A dark six-sided head with forked lightning prongs jagging up off
    its top and back."""
    R = 0.55
    m.prism(X, regular(6, R, 0.0), [(-1.24, 0.08), (-1.18, 0.0), (1.0, 0.0), (1.08, 0.08)], tag(HEAD))

    def fork(start, d, L, r0, depth=0):
        pts = [np.asarray(start, float)]
        side = unit(np.cross(d, [0.0, 1.0, 0.0]) + 1e-6)
        for j in range(5):
            off = side * (0.16 if j % 2 == 0 else -0.16) * L * rng.uniform(0.7, 1.1)
            pts.append(pts[-1] + d * L / 5 + off + rng.normal(0, 0.015, 3) * [1, 0.5, 1])
        tube(m, pts, np.linspace(r0, 0.01, len(pts)), ACCENT, k=6)
        if depth == 0:
            for s_ in (-1, 1):
                dd = unit(d + s_ * 0.55 * side + rng.normal(0, 0.1, 3) * [0, 1, 0])
                fork(pts[2], dd, L * 0.45, r0 * 0.55, 1)

    fork((-0.55, 0.0, -0.4), unit([-0.15, 0.0, -1.0]), 0.75, 0.085)
    fork((0.2, 0.0, -0.4), unit([0.25, 0.1, -1.0]), 0.95, 0.095)
    fork((0.95, 0.0, -0.2), unit([0.8, -0.05, -0.6]), 0.8, 0.09)
    eye(m, R, cap=False, collar="band", pommel="spike", grip="ridged")
    return body(-0.45, 0.45, R * 0.87, R, 0.4)


def windcrystal(m, rng):
    """An octagonal crystal tapering to a point behind, three fins wound
    round its back half like the vanes of a gust."""
    R = 0.5
    oct8 = regular(8, R, PI / 8)
    m.prism(X, oct8, [(-1.26, 0.12), (-1.2, 0.05), (-1.14, 0.0), (0.95, 0.0)], tag(HEAD), caps=(True, False))
    m.pyramid(T(0.95, 0, 0) @ X, oct8, 0.0, 0.45, tag(HEAD), cap=False)
    for k in range(3):
        n = 30
        t = np.linspace(0, 1, n)
        ph = 2 * PI * k / 3
        a = ph + 2 * PI * 1.0 * t
        x = 0.3 + 1.05 * t
        rr = R * (1 - np.clip((x - 0.95) / 0.45, 0, 1) * 0.85) - 0.04
        path = np.column_stack([x, np.zeros(n), np.zeros(n)])
        out = np.column_stack([np.zeros(n), np.cos(a), np.sin(a)])
        reach = 0.2 * np.sin(PI * np.clip(t * 1.05, 0, 1)) ** 0.5 + 0.02
        secs = [np.array([[r0, -0.03], [r0 + h, -0.012], [r0 + h, 0.012], [r0, 0.03]]) for r0, h in zip(rr, reach)]
        _sweep(m, path, out, secs, ACCENT)
    m.prism(X, regular(8, R + 0.05, PI / 8), bevelled(-0.24, 0.24, 0.02, 0.02), tag(FIT))
    eye(m, R * 0.92, cap=False, collar="band", pommel="gem", shaft="twist")
    return body(-0.24, 0.24, R * 0.92, R * 0.92, 0.38)


def aqualite(m, rng):
    """A cushion of lagoon-blue crystal, a glowing swirl set in each
    cheek, silver rims at both ends."""
    xsq = np.linspace(-1.22, 1.15, 12)
    loops = []
    for x in xsq:
        f = max(1 - (abs(x + 0.03) / 1.3) ** 6, 0.02) ** 0.3
        loops.append(xs(_superellipse(0.5 * f, 0.42 * f, 3.2, 18), x))
    m.loft(X, loops, tag(HEAD), caps=(True, True))
    for x in (-1.0, 0.95):
        f = max(1 - (abs(x + 0.03) / 1.3) ** 6, 0.02) ** 0.3
        sec = _superellipse(0.5 * f + 0.03, 0.42 * f + 0.03, 3.2, 18)
        m.loft(X, [xs(sec * 0.96, x - 0.06), xs(sec, x - 0.04), xs(sec, x + 0.04), xs(sec * 0.96, x + 0.06)], tag(FIT),
               caps=(False, False))
    sw = _spiral((0.0, 0.0), 0.02, 0.3, 2.3, 0.0, 60, 1)
    ys = 0.42 * np.clip(1 - np.abs(sw[:, 1] / 0.5) ** 3.2, 0, 1) ** (1 / 3.2)
    for sy in (-1, 1):
        pth = np.column_stack([sw[:, 0], sy * (ys + 0.004), sw[:, 1]])
        tube(m, pth, np.linspace(0.015, 0.038, len(sw)), ACCENT, k=7)
    eye(m, 0.5, cap=False, collar="band", pommel="gem")
    return body(-0.4, 0.4, 0.42, 0.5, 0.4)


def stormore(m, rng):
    """A knapped lump of blue-black ore in copper straps, charged crystals
    breaking out of it in three clusters."""
    secs = lump(m, -1.2, 1.1, 0.58, rng, sides=9, rings=6, jag=0.13, rounding=0.42)
    for x, sec in (secs[1], secs[4]):
        hoop(m, sec, x, 0.14, FIT)
    for x, ang in ((-0.3, -0.25), (0.35, 0.55), (0.85, -0.6)):
        d0 = unit([0.3 * (x > 0.6), np.sin(ang), -np.cos(ang)])
        for _ in range(4):
            d = unit(d0 + rng.normal(0, 0.3, 3))
            r = rng.uniform(0.05, 0.1)
            point(m, np.array([x, 0, 0]) + d0 * 0.42, d, r, rng.uniform(0.12, 0.3), r * 1.6, GEM)
    eye(m, 0.55, cap=False, collar="band", pommel="knob", grip="ridged")
    return body(-0.45, 0.45, 0.58, 0.55, 0.44)


def stormrock(m, rng):
    """A dark rock split in two by a strike, a blue crystal bolt standing
    in the split, iron straps holding the halves together."""
    lump(m, -1.22, 0.24, 0.6, rng, sides=9, rings=5, jag=0.12, rounding=0.3)
    lump(m, 0.62, 1.3, 0.56, rng, sides=9, rings=4, jag=0.12, rounding=0.45)
    bolt = np.array([[0.2, 0.86], [0.5, 0.86], [0.4, 0.2], [0.6, 0.24], [0.34, -0.72], [0.4, -0.04],
                     [0.18, -0.08]])
    m.extrude(side_at(0.0), bolt, 0.26, tag(ACCENT), bevel=0.0)
    for sy in (-1, 1):
        strap = np.array([[-0.7, -0.06], [0.95, -0.06], [0.95, 0.06], [-0.7, 0.06]])
        m.extrude(side_at(sy * 0.56), strap, 0.06, tag(FIT))
        for x in (-0.55, 0.85):
            designs.rivet(m, (x, sy * 0.59, 0.0), (0, sy, 0))
    eye(m, 0.56, cap=False, collar="band", pommel="knob")
    return body(-0.45, 0.2, 0.58, 0.56, 0.44)


def lightningore(m, rng):
    """A dark ore block with a golden bolt inlaid along each cheek, gold
    caps on its ends."""
    hz, hy = 0.5, 0.42
    m.prism(X, chamfered_rect(hz, hy, 0.1), [(-1.22, 0.05), (-1.17, 0.0), (1.12, 0.0), (1.18, 0.05)], tag(HEAD))
    bolt = np.array([[0.0, 0.12], [0.85, 0.2], [0.78, 0.02], [1.9, 0.0], [1.02, -0.18], [1.1, -0.02], [0.0, -0.04]])
    for sy in (-1, 1):
        m.extrude(side_at(sy * (hy + 0.004), -0.98, 0.0) @ Rz(-5), bolt, 0.05, tag(FIT))
    for x0 in (-1.06, 0.98):
        head_section(m, chamfered_rect(hz + 0.035, hy + 0.035, 0.13), x0, x0 + 0.1, FIT, 0.015, 0.015)
    eye(m, hz, cap=False, collar="langets", pommel="spike", shaft="oct")
    return body(-0.5, 0.5, hy, hz, 0.42)


# ---------------------------------------------------------------- legendary


def lavacrystal(m, rng):
    """A cut red crystal crowned with three points, molten crystal drips
    hanging off its underside."""
    R = 0.56
    oct8 = regular(8, R, PI / 8)
    m.prism(X, oct8, [(-1.26, 0.16), (-1.22, 0.09), (-1.16, 0.03), (-1.1, 0.0), (1.06, 0.0), (1.12, 0.06),
                      (1.18, 0.14)], tag(HEAD))
    for x in (-0.86, 0.8):
        m.prism(X, regular(8, R + 0.05, PI / 8), bevelled(x - 0.06, x + 0.06, 0.02, 0.02), tag(FIT))
    for x, d, L in ((-0.25, (-0.2, 0, -1), 0.45), (0.25, (0.25, 0.05, -1), 0.6), (0.65, (0.6, -0.05, -1), 0.4)):
        point(m, (x, 0, -0.4), unit(d), 0.13, L * 0.5, L * 0.6, HEAD, n=6)
    zb = R * np.cos(PI / 8)
    for sy in (-1, 1):
        for x in (-1.0, -0.55, 0.45, 0.72, 1.0):
            x += rng.uniform(-0.04, 0.04)
            _drip(m, (x, sy * 0.24, zb - 0.06), rng.uniform(0.22, 0.42), rng.uniform(0.06, 0.08), HEAD)
    eye(m, zb, cap=False, collar="band", pommel="gem", shaft="twist")
    return body(-0.3, 0.3, zb, zb, 0.4)


def spiritglass(m, rng):
    """A glass capsule in a silver frame, a glowing wisp coiling round its
    back and curling up off it."""
    ring_x(m, [(0.3, -1.25), (0.42, -1.22), (0.5, -1.12), (0.54, -0.95), (0.55, -0.6), (0.55, 0.6), (0.53, 0.9),
               (0.46, 1.08), (0.32, 1.2), (0.0, 1.25)], HEAD, 22)
    for x in (-0.95, 0.95):
        m.torus(T(x, 0, 0) @ X, 0.56, 0.035, tag(FIT), n=24, k=6)
    for k in range(6):
        a = (k + 0.5) * PI / 3
        if np.cos(a) < -0.8:
            continue
        d = np.array([0.0, np.sin(a), -np.cos(a)])
        tube(m, [d * 0.575 + [x, 0, 0] for x in (-0.95, -0.3, 0.3, 0.95)], [0.022] * 4, FIT, k=5)
    n = 40
    t = np.linspace(0, 1, n)
    a = -PI / 2 + 2 * PI * 1.6 * t
    R = 0.72 - 0.56 * t ** 3
    path = np.column_stack([0.42 + 1.1 * t, np.cos(a) * R, np.sin(a) * R])
    rr = 0.05 * np.sin(PI * np.linspace(0.04, 1, n)) ** 0.7 + 0.008
    tube(m, path, rr, ACCENT, k=7)
    eye(m, 0.55, cap=False, collar="band", pommel="ring")
    return body(-0.35, 0.35, 0.55, 0.55, 0.32)


def manacrystal(m, rng):
    """A cut blue crystal with a tall spire and two lesser points rising
    from it, mana shards floating round the spire."""
    R = 0.52
    oct8 = regular(8, R, PI / 8)
    m.prism(X, oct8, [(-1.26, 0.14), (-1.2, 0.06), (-1.14, 0.0), (1.08, 0.0), (1.14, 0.06), (1.2, 0.14)], tag(HEAD))
    point(m, (0.15, 0, -0.35), unit([0.08, 0, -1]), 0.2, 0.75, 0.5, HEAD, n=6)
    for sy in (-1, 1):
        point(m, (0.15, sy * 0.15, -0.35), unit([0.1, sy * 0.45, -1]), 0.11, 0.35, 0.3, HEAD, n=6)
    for c, d, s in (((-0.35, 0.3, -1.25), (0.3, 0.2, -1), 1.0), ((0.6, -0.32, -1.5), (-0.2, 0.3, -1), 0.8),
                    ((-0.2, -0.35, -0.85), (0.5, -0.2, -1), 0.7), ((0.55, 0.3, -0.95), (-0.3, 0.1, -1), 0.75),
                    ((0.2, 0.05, -2.05), (0.1, 0.0, -1), 0.6)):
        _bipyramid(m, c, unit(d), 0.07 * s, 0.1 * s, 0.18 * s, HEAD, n=4)
    for x in (-0.9, 0.85):
        m.prism(X, regular(8, R + 0.05, PI / 8), bevelled(x - 0.05, x + 0.05, 0.015, 0.015), tag(FIT))
    zb = R * np.cos(PI / 8)
    eye(m, zb, cap=False, collar="langets", pommel="gem")
    return body(-0.3, 0.3, zb, zb, 0.38)


def holycrystal(m, rng):
    """A creamy white crystal with a gold cross on each cheek and feathered
    wings sweeping up from its back."""
    hz, hy = 0.5, 0.44
    m.prism(X, chamfered_rect(hz, hy, 0.16), [(-1.26, 0.14), (-1.21, 0.06), (-1.15, 0.0), (0.95, 0.0), (1.0, 0.06),
                                               (1.05, 0.14)], tag(HEAD))
    a, b, c = 0.3, 0.06, 0.1  # arm length, half width, flared end
    bar = np.array([[c, a], [-c, a], [-b, a - 0.04], [-b, -a + 0.04], [-c, -a], [c, -a], [b, -a + 0.04],
                    [b, a - 0.04]])
    for sy in (-1, 1):
        m.extrude(side_at(sy * (hy + 0.005), -0.05, 0.0), bar, 0.05, tag(FIT))
        m.extrude(side_at(sy * (hy + 0.005), -0.05, 0.0) @ Rz(90), bar, 0.044, tag(FIT))
    for x0 in (-1.0, 0.72):
        head_section(m, chamfered_rect(hz + 0.035, hy + 0.035, 0.18), x0, x0 + 0.1, FIT, 0.015, 0.015)
    for sy in (-1, 1):  # a wing each side: seven feathers fanned up and back, the longest in the middle
        root = np.array([0.78, sy * 0.34, -0.36])
        for i, ang in enumerate(np.linspace(118, 12, 7)):
            L = 0.7 + 0.45 * np.sin(PI * (i + 0.5) / 7)
            a_ = np.radians(ang)
            d = np.array([np.cos(a_), sy * 0.42, -np.sin(a_)])
            _blade_at(m, root + np.array([0.03 * i, sy * 0.01 * i, 0.03 * i]), unit(d), L, 0.26, 90, ACCENT,
                      bend=-0.08, depth=0.045)
    eye(m, hz, cap=False, collar="band", pommel="gem")
    return body(-0.5, 0.5, hy, hz, 0.4)


def arcanecrystal(m, rng):
    """A long violet crystal in a spray of lesser points, two gold rings
    turning round its back on tilted axes."""
    R = 0.42
    hexa = regular(6, R, 0.0)
    m.prism(X, hexa, [(-1.26, 0.1), (-1.2, 0.04), (-1.14, 0.0), (0.6, 0.0)], tag(HEAD), caps=(True, False))
    m.pyramid(T(0.6, 0, 0) @ X, hexa, 0.0, 0.55, tag(HEAD), cap=False)
    for i, ang in enumerate(np.linspace(-PI * 0.62, PI * 0.62, 7)):
        d = unit([0.55 + rng.uniform(-0.15, 0.15), np.sin(ang), -np.cos(ang) * 1.1])
        x = rng.uniform(-0.6, 0.3)
        r = rng.uniform(0.09, 0.15)
        point(m, np.array([x, 0, 0]) + np.array([0, np.sin(ang), -np.cos(ang)]) * 0.3, d, r,
              rng.uniform(0.2, 0.42), r * 1.7, HEAD, n=6)
    m.torus(T(0.78, 0, 0) @ X @ Rx(22), 0.68, 0.032, tag(FIT), n=36, k=6)
    m.torus(T(0.78, 0, 0) @ X @ Ry(-28), 0.8, 0.028, tag(FIT), n=36, k=6)
    m.prism(X, regular(6, R + 0.05, 0.0), bevelled(-0.24, 0.24, 0.02, 0.02), tag(FIT))
    eye(m, R, cap=False, collar="band", pommel="gem", shaft="twist")
    return body(-0.24, 0.24, R * 0.87, R, 0.32)


def illusionstone(m, rng):
    """A head built of loose tiles, each set a little off, inside a silver
    ring floating round its back, a few tiles drifted away."""
    s_ = 0.56
    for cx in (-0.9, -0.3, 0.3, 0.9):
        for cy in (-0.3, 0.3):
            for cz in (-0.3, 0.3):
                off = rng.normal(0, 0.018, 3) * (cx > -0.8)
                spin = rng.normal(0, 4.0) * (cx > -0.8)
                f = T(cx + off[0], cy + off[1], cz + off[2]) @ X @ Rz(spin)
                m.prism(f, chamfered_rect(s_ / 2, s_ / 2, 0.035), bevelled(-s_ / 2, s_ / 2, 0.03, 0.03), tag(HEAD))
    m.torus(T(0.62, 0, 0) @ X @ Ry(14), 0.98, 0.04, tag(FIT), n=40, k=6)
    for c, k in (((1.45, 0.25, -0.5), 0.2), ((1.3, -0.45, -0.75), 0.14), ((0.4, 0.5, -0.95), 0.12)):
        f = T(*c) @ Rx(rng.uniform(0, 90)) @ Ry(rng.uniform(0, 90))
        m.prism(f, chamfered_rect(k / 2, k / 2, 0.015), bevelled(-k / 2, k / 2, 0.012, 0.012), tag(HEAD))
    eye(m, 0.58, cap=False, collar="band", pommel="gem", shaft="oct")
    return body(-0.58, 0.58, 0.58, 0.58, 0.5)


def luminite(m, rng):
    """A cut pastel crystal capped behind with an eight-pointed star in a
    gold bezel, three little stars floating over it."""
    R = 0.52
    oct8 = regular(8, R, PI / 8)
    m.prism(X, oct8, [(-1.26, 0.14), (-1.2, 0.06), (-1.14, 0.0), (0.84, 0.0), (0.9, 0.05)], tag(HEAD))
    m.prism(X, regular(8, R + 0.05, PI / 8), bevelled(0.78, 0.96, 0.02, 0.02), tag(FIT))
    pts = [(k * PI / 4 + PI / 8, 0.82 if k % 2 == 0 else 0.46) for k in range(8)]
    star3d(m, T(1.06, 0, 0) @ X, pts, 0.2, 0.3, tag(HEAD))
    for x0 in (-0.98, -0.2):
        m.prism(X, regular(8, R + 0.04, PI / 8), bevelled(x0, x0 + 0.08, 0.015, 0.015), tag(FIT))
    for c, k in (((-0.6, 0.15, -0.9), 0.16), ((0.1, -0.2, -1.05), 0.2), ((0.65, 0.1, -0.85), 0.13)):
        f = T(*c) @ side_at(0.0) @ Rz(rng.uniform(0, 45))
        star3d(m, f, [(j * PI / 2, k) for j in range(4)], k * 0.32, k * 0.45, tag(FIT))
    zb = R * np.cos(PI / 8)
    eye(m, zb, cap=False, collar="band", pommel="gem")
    return body(-0.3, 0.3, zb, zb, 0.38)


def celestialcrystal(m, rng):
    """A long night-blue crystal wand, a silver crescent moon standing on
    it, a star running round the moon on a tilted orbit."""
    rings = [(0.34, -1.26, 0), (0.48, -1.16, 0.5), (0.54, -1.0, 0), (0.54, 0.55, 0), (0.48, 0.78, 0.5), (0.0, 1.3, 0)]
    facet_lathe(m, X, rings, 10, tag(HEAD), caps=(True, False))
    moon = crescent(0.42, 0.2, n=16, a0=0.32 * PI, a1=1.68 * PI)
    m.extrude(side_at(0.0, 0.18, -0.98) @ Rz(65), moon, 0.1, tag(FIT), bevel=0.02)
    tube(m, [(0.18, 0.0, -0.45), (0.18, 0.0, -0.62)], [0.05, 0.035], FIT, k=8)
    centre = np.array([0.18, 0.0, -0.98])
    orbit = T(*centre) @ Rx(28) @ Ry(10)
    m.torus(orbit, 0.62, 0.016, tag(FIT), n=36, k=5)
    at = (orbit @ np.array([0.62 * np.cos(2.2), 0.62 * np.sin(2.2), 0.0, 1.0]))[:3]
    star3d(m, T(*at) @ side_at(0.0) @ Rz(12), [(j * PI / 2, 0.15) for j in range(4)], 0.05, 0.07, tag(FIT))
    ring_x(m, [(0.5, -0.24), (0.58, -0.2), (0.58, 0.2), (0.5, 0.24)], FIT, 20)
    eye(m, 0.54, cap=False, collar="band", pommel="gem")
    return body(-0.24, 0.24, 0.54, 0.54, 0.34)


# ---------------------------------------------------------------- mythic


def dreamcrystal(m, rng):
    """A soft pastel crystal swelling in four lobes, pearl rings in its
    waists, bubbles drifting up off it."""
    x = np.linspace(-1.24, 1.2, 33)
    lobes = 0.5 + 0.06 * np.cos(2 * PI * (x + 1.24) / 0.61)
    ends = np.sqrt(np.clip(1 - ((x - x.mean()) / 1.3) ** 8, 0.0, 1.0))
    r = lobes * ends
    r[0] = 0.3
    r[-1] = 0.0
    ring_x(m, list(zip(r, x)), HEAD, 22)
    for xw in (-0.935, -0.325, 0.285, 0.895):
        rw = float(np.interp(xw, x, r))
        m.torus(T(xw, 0, 0) @ X, rw + 0.01, 0.032, tag(FIT), n=26, k=6)
    for c, rb in (((0.3, 0.25, -0.82), 0.13), ((0.8, -0.2, -0.95), 0.1), ((0.05, -0.15, -1.15), 0.08),
                  ((1.15, 0.15, -0.72), 0.12), ((0.6, 0.1, -1.32), 0.06), ((1.4, -0.1, -1.05), 0.07),
                  ((-0.4, 0.2, -0.95), 0.05), ((1.1, 0.0, -1.45), 0.04)):
        _ball(m, c, rb, ACCENT, n=12, rings=7)
    eye(m, 0.5, cap=False, collar="band", pommel="gem", shaft="twist")
    return body(-0.3, 0.3, 0.5, 0.5, 0.3)


def chaoscrystal(m, rng):
    """A burst of magenta shards jutting every way out of a knot of
    crystal, a broad shard to the front to strike with, splinters flying."""
    lump(m, -0.62, 0.55, 0.44, rng, sides=7, rings=5, jag=0.2, rounding=0.4)
    m.prism(X, regular(6, 0.4, 0.0), [(-1.26, 0.08), (-1.2, 0.02), (-1.14, 0.0), (-0.4, 0.0)], tag(HEAD),
            caps=(True, False))
    n = 0
    while n < 13:
        d = unit(rng.normal(0, 1, 3) + [0.35, 0, -0.2])
        if d[2] > 0.25 or d[0] < -0.55:
            continue  # keep clear of the handle and the face
        r = rng.uniform(0.07, 0.15)
        L = rng.uniform(0.35, 0.8)
        point(m, d * 0.25 + [0.0, 0, 0], d, r, L * 0.55, L * 0.45, HEAD, n=int(rng.choice([4, 5, 6])))
        n += 1
    for _ in range(5):
        d = unit(rng.normal(0, 1, 3) + [0.3, 0, -0.6])
        _bipyramid(m, d * rng.uniform(1.25, 1.55), unit(rng.normal(0, 1, 3)), 0.05, 0.07, 0.14, HEAD, n=4)
    eye(m, 0.42, cap=False, collar="langets", pommel="spike")
    return body(-0.4, 0.4, 0.44, 0.42, 0.34)


def timecrystal(m, rng):
    """An amber crystal hourglass between brass end rings and pillars, two
    clock rings with their hours turning round its bulbs."""
    rings = [(0.32, -1.25, 0), (0.5, -1.15, 0.5), (0.6, -0.95, 0), (0.58, -0.66, 0.5), (0.42, -0.36, 0),
             (0.3, -0.12, 0.5), (0.3, 0.12, 0), (0.42, 0.36, 0.5), (0.58, 0.66, 0), (0.6, 0.95, 0.5), (0.5, 1.15, 0),
             (0.32, 1.25, 0.5)]
    facet_lathe(m, X, rings, 12, tag(HEAD))
    ring_x(m, [(0.28, -0.2), (0.36, -0.16), (0.36, 0.16), (0.28, 0.2)], FIT, 20)
    for sx in (-1, 1):
        m.torus(T(sx * 1.08, 0, 0) @ X, 0.6, 0.045, tag(FIT), n=28, k=6)
    for k in range(4):
        a = PI / 4 + k * PI / 2
        d = np.array([0.0, np.sin(a), -np.cos(a)]) * 0.64
        tube(m, [d + [x, 0, 0] for x in (-1.1, -0.5, 0.0, 0.5, 1.1)], [0.035, 0.03, 0.04, 0.03, 0.035], FIT, k=6)
    for x, tilt, R in ((-0.66, 18, 0.78), (0.66, -18, 0.78)):
        f = T(x, 0, 0) @ X @ Ry(tilt)
        m.torus(f, R, 0.026, tag(FIT), n=36, k=5)
        for h in range(12):
            a = 2 * PI * h / 12
            if abs(np.cos(a)) > 0.94 and np.cos(a) < 0:
                continue
            c = (f @ np.array([np.cos(a) * R, np.sin(a) * R, 0.0, 1.0]))[:3]
            _ball(m, c, 0.045 if h % 3 == 0 else 0.03, GEM, n=8, rings=5)
    eye(m, 0.36, cap=False, collar="band", pommel="gem")
    return body(-0.2, 0.2, 0.36, 0.36, 0.32)


# ---------------------------------------------------------------- registry

for _f in (aquamarine, rosequartz, jade, clearcrystal, froststone, oceanstone, windstone, volcanicrock, earthcore,
           earthstone, diamond, blackopal, watercrystal, frostcrystal, flamecrystal, blazestone, emberstone,
           lavastone, stormstone, thunderstone, windcrystal, aqualite, stormore, stormrock, lightningore,
           lavacrystal, spiritglass, manacrystal, holycrystal, arcanecrystal, illusionstone, luminite,
           celestialcrystal, dreamcrystal, chaoscrystal, timecrystal):
    designs.DESIGNS[_f.__name__] = _f

designs.LOOKS.update({
    "aquamarine": {"cut": True},
    "rosequartz": {"cut": True},
    "clearcrystal": {"cut": True},
    "earthcore": {"accent": "verdant", "gem": "stone"},
    "earthstone": {"accent": "verdant"},
    "diamond": {"cut": True},
    "watercrystal": {"cut": True},
    "frostcrystal": {"cut": True},
    "flamecrystal": {"cut": True},
    "blazestone": {"accent": "molten", "accent_glow": 0.8},
    "emberstone": {"gem": "molten", "gem_glow": 0.9},
    "lavastone": {"accent": "molten", "accent_glow": 0.8},
    "stormstone": {"accent": "pearl"},
    "thunderstone": {"accent": "lightning", "accent_glow": 0.9},
    "windcrystal": {"cut": True},
    "aqualite": {"accent_glow": 1.0},
    "stormore": {"gem": "manacrystal", "gem_glow": 1.0},
    "stormrock": {"accent": "sapphire", "accent_glow": 1.0},
    "lavacrystal": {"cut": True},
    "spiritglass": {"accent_glow": 1.0},
    "manacrystal": {"cut": True},
    "holycrystal": {"cut": True, "accent": "feather"},
    "arcanecrystal": {"cut": True},
    "illusionstone": {"cut": True},
    "luminite": {"cut": True},
    "celestialcrystal": {"cut": True},
    "dreamcrystal": {"accent_glow": 0.5},
    "chaoscrystal": {"cut": True},
    "timecrystal": {"cut": True, "gem": "gold", "gem_glow": 0.6},
})

designs.FITTINGS.update({
    "aquamarine": ("silver", "moonwood"),
    "rosequartz": ("gold", "cherrywood"),
    "jade": ("gold", "bamboo"),
    "clearcrystal": ("silver", "birch"),
    "froststone": ("iron", "pine"),
    "oceanstone": ("bronze", "oak"),
    "windstone": ("iron", "birch"),
    "volcanicrock": ("rust", "oak"),
    "earthcore": ("bronze", "rootwood"),
    "earthstone": ("iron", "oak"),
    "diamond": ("platinum", "ebonwood"),
    "blackopal": ("soulsteel", "ebonwood"),
    "watercrystal": ("platinum", "willow"),
    "frostcrystal": ("mithril", "birch"),
    "flamecrystal": ("bronze", "ebonwood"),
    "blazestone": ("iron", "ebonwood"),
    "emberstone": ("guardianiron", "oak"),
    "lavastone": ("meteorite", "guardianiron"),
    "stormstone": ("silver", "willow"),
    "thunderstone": ("soulsteel", "ebonwood"),
    "windcrystal": ("mithril", "moonwood"),
    "aqualite": ("silver", "palmwood"),
    "stormore": ("copper", "oak"),
    "stormrock": ("steel", "ebonwood"),
    "lightningore": ("gold", "soulsteel"),
    "lavacrystal": ("brass", "meteorite"),
    "spiritglass": ("silver", "spiritwood"),
    "manacrystal": ("mithril", "spellwood"),
    "holycrystal": ("gold", "moonwood"),
    "arcanecrystal": ("gold", "witchwood"),
    "illusionstone": ("silver", "spellwood"),
    "luminite": ("gold", "blossomwood"),
    "celestialcrystal": ("silver", "soulsteel"),
    "dreamcrystal": ("pearl", "dreamroot"),
    "chaoscrystal": ("soulsteel", "voidwood"),
    "timecrystal": ("brass", "amberwood"),
})
