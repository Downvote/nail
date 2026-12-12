"""The wood and organic hammers added with tools/catalogue.py (birch to
voidwood): each one's own shape, in hammer space (see designs.py).

The common ones are plain tools a woodworker or a hunter might make (a
slim birch mallet in a rope wrap, a bundle of bamboo canes, a rawhide
drum mallet); the rarer ones grow things (mushrooms, blossoms, thorns,
roots, crystals) or are sculpted beasts (a beetle with mandibles, a
coiled serpent, a sea serpent's tail, a wyvern's wing)."""

from __future__ import annotations

import numpy as np

import designs
from designs import (
    ACCENT,
    FIT,
    GEM,
    HEAD,
    PI,
    SIDE,
    WOOD,
    X,
    Rx,
    Ry,
    Rz,
    T,
    aim,
    blade,
    body,
    chamfered_rect,
    eye,
    facet_lathe,
    gnarled,
    haft,
    heart,
    hoop,
    leaf,
    lump,
    point,
    regular,
    ring_x,
    rivet,
    shield,
    side_at,
    spike,
    star3d,
    surface,
    tag,
    tube,
    unit,
    xs,
)
from shapes import head_section

# the hammers' own recipes (leaves, petals, moss, the leather slab under a
# name of its own): see PARTS in tools/maps/fam_woodorg.py
import fam_woodorg as _fw  # noqa: E402
from materials import RECIPES  # noqa: E402

for _k, _f in _fw.PARTS.items():
    RECIPES.setdefault(_k, _f)


# ---------------------------------------------------------------- pieces


def _ball(m, c, r, region, n=12, rings=7):
    """A ball round c."""
    a = np.linspace(-PI / 2, PI / 2, rings)
    m.lathe(T(*c) @ X, [(max(r * np.cos(t), 0.0), r * np.sin(t)) for t in a], n, tag(region), caps=(False, False))


def _dome(m, at, d, r, h, region, n=10):
    """A low dome standing on `at`, rising along d."""
    m.lathe(aim(at, d), [(r, -0.02), (r, 0.0), (r * 0.9, h * 0.5), (r * 0.55, h * 0.88), (0.0, h)], n, tag(region),
            caps=(False, False))


def _oriented(loops):
    """Loops for a loft, each turned to run anticlockwise seen from the
    next (Newell's normal along the way the loft goes)."""
    out = []
    cs = [np.asarray(lp, float).mean(0) for lp in loops]
    for i, lp in enumerate(loops):
        lp = np.asarray(lp, float)
        d = cs[i + 1] - cs[i] if i + 1 < len(loops) else cs[i] - cs[i - 1]
        nrm = np.zeros(3)
        for a, b in zip(lp, np.roll(lp, -1, 0)):
            nrm += np.cross(a, b)
        out.append(lp if nrm @ d > 0 else lp[::-1])
    return out


def _leaf_at(m, at, d, L, W, region, *, bend=0.1, depth=0.03, up=(0.0, 0.0, -1.0), roll=0.0, poly=None):
    """A leaf from `at` along d, lying flat to `up`."""
    f = aim(np.asarray(at, float), d, up) @ Ry(-90) @ Rz(roll)
    blade(m, f, leaf(L, W, bend=bend) if poly is None else poly, depth, tag(region), edge=0.7)


def _polar(R, lobes, depth, sharp=1.0, n=None, turn=0.0, offset=(0.0, 0.0)):
    """A lobed outline (flowers, maple leaves) round `offset`."""
    n = n or lobes * 8
    a = np.linspace(0, 2 * PI, n, endpoint=False)
    w = (0.5 + 0.5 * np.cos(lobes * (a - turn))) ** sharp
    r = R * (1 - depth + depth * w)
    return np.column_stack([np.cos(a) * r + offset[0], np.sin(a) * r + offset[1]])


def _flower(m, frame, R, petals, petal_region, heart_region, *, depth=0.05, notch=0.45):
    """A flower facing along the frame's local Z: petals, and a dome in the middle."""
    blade(m, frame, _polar(R, petals, notch, 0.5), depth, tag(petal_region), edge=0.82)
    c = (frame @ np.array([0.0, 0.0, depth * 0.3, 1.0]))[:3]
    _dome(m, c, frame[:3, 2], R * 0.28, R * 0.22, heart_region, n=10)


def _maple(L):
    """A maple leaf's outline, its stalk at (0, 0), pointing along +x."""
    a = np.linspace(-PI, PI, 61)[:-1]
    lobes = (0.5 + 0.5 * np.cos(5 * a)) ** 1.6
    teeth = 0.06 * (0.5 + 0.5 * np.cos(15 * a))
    r = L * 0.5 * (0.42 + 0.58 * lobes + teeth) * (1 - 0.45 * np.exp(-((np.abs(a) - PI) / 0.35) ** 2))
    return np.column_stack([np.cos(a) * r + L * 0.5, np.sin(a) * r])


def _frond(L, W, k=11):
    """A palm frond's outline: leaflets either side of its rib."""
    pts_r, pts_l = [], []
    for i in range(k * 2 + 1):
        t = i / (k * 2)
        w = W * np.sin(PI * min(t * 1.15, 1.0)) ** 0.7 * (1 - 0.3 * t)
        w *= 1.0 if i % 2 else 0.35
        pts_r.append([t * L, -w])
        pts_l.append([t * L, w])
    return np.array(pts_r + pts_l[::-1][1:-1])


def _helix(x0, x1, R, turns, phase=0.0, n=40, rad=None):
    """A path winding round the X axis: R may vary along it (callable of x)."""
    out = []
    for t in np.linspace(0, 1, n):
        x = x0 + (x1 - x0) * t
        a = phase + 2 * PI * turns * t
        r = rad(x, a) if rad is not None else R
        out.append((x, np.sin(a) * r, -np.cos(a) * r))
    return np.array(out)


def _mushroom(m, base, d, sr, sl, cr, ch, stalk, cap, n=12):
    """A mushroom standing on `base`, along d: its stalk, the cap's gills
    and the cap."""
    f = aim(np.asarray(base, float), d)
    m.lathe(f, [(sr * 1.2, -0.03), (sr, 0.04), (sr * 0.9, sl)], n, tag(stalk), caps=(False, False))
    m.lathe(f, [(sr * 0.9, sl - 0.01), (cr * 0.97, sl + ch * 0.08), (cr, sl + ch * 0.2), (cr * 0.88, sl + ch * 0.55),
                (cr * 0.55, sl + ch * 0.88), (0.0, sl + ch)], n, tag(cap), caps=(True, False))


def _tapered(path, r0, r1, power=1.0):
    t = np.linspace(0, 1, len(path))
    return r0 + (r1 - r0) * t ** power


# ---------------------------------------------------------------- common


def birch(m, rng):
    """A slim round birch mallet: a ring of dark bark left on, a rope wrap."""
    R, L = 0.46, 1.18
    ring_x(m, [(R * 0.88, -L), (R * 0.97, -L + 0.04), (R, -L + 0.12), (R * 1.02, -0.2), (R * 1.02, 0.2), (R, L - 0.12),
               (R * 0.97, L - 0.04), (R * 0.88, L)], HEAD, 22)
    ring_x(m, [(R * 0.99, -0.66), (R * 1.06, -0.63), (R * 1.07, -0.45), (R * 1.0, -0.42)], ACCENT, 22)
    for i in range(6):
        m.torus(T(0.42 + i * 0.068, 0, 0) @ X, R * 1.02 + 0.026, 0.034, tag(FIT), n=22, k=6)
    eye(m, R * 1.02, collar="none", grip="wrap", pommel="none", r=0.16)
    return body(-0.35, 0.35, R, R, R * 0.88)


def bamboo(m, rng):
    """Seven bamboo canes bound into a head with twine, on a cane handle."""
    r = 0.19
    centres = [(0.0, 0.0)] + [(np.cos(a) * 0.385, np.sin(a) * 0.385) for a in np.arange(6) * PI / 3 + PI / 6]
    for i, (u, v) in enumerate(centres):
        x0 = -1.2 + (0.0 if i == 0 else rng.uniform(0.0, 0.07))
        x1 = 1.12 - rng.uniform(0.0, 0.14)
        rr = r * rng.uniform(0.94, 1.02)
        prof = [(rr * 0.97, x0), (rr, x0 + 0.03)]
        for xn in sorted(rng.uniform(x0 + 0.3, x1 - 0.3, 2)):
            prof += [(rr, xn - 0.05), (rr * 1.08, xn), (rr, xn + 0.05)]
        prof += [(rr, x1 - 0.03), (rr * 0.97, x1)]
        m.lathe(T(0, v, -u) @ X, prof, 14, tag(HEAD))
    for x0 in (-0.72, 0.5):
        for k in range(4):
            m.torus(T(x0 + k * 0.06, 0, 0) @ X, 0.6, 0.03, tag(FIT), n=24, k=6)
    haft(m, 0.43, r=0.17, grip="wrap", collar="none", pommel="none")
    for z in (1.2, 2.45, 3.6):
        m.lathe(np.eye(4), [(0.17, z - 0.06), (0.19, z - 0.01), (0.19, z + 0.01), (0.17, z + 0.06)], 14, tag(WOOD, True),
                caps=(False, False))
    return body(-0.45, 0.45, 0.58, 0.58, 0.55)


def cherrywood(m, rng):
    """A cherrywood mallet curved like a bow, a blossom carved on each cheek."""
    sec = chamfered_rect(0.46, 0.4, 0.15)
    loops = []
    for x in np.linspace(-1.22, 1.22, 11):
        t = x / 1.22
        s = 1.0 - 0.08 * t * t
        lift = 0.17 * t * t
        loops.append(xs(sec * s + np.array([lift, 0.0]), x))
    m.loft(X, loops, tag(HEAD))
    for sy in (-1, 1):
        f = T(0.05, sy * 0.405, -0.02) @ Rx(-90 * sy)
        _flower(m, f, 0.34, 5, ACCENT, FIT, depth=0.06)
    eye(m, 0.46, collar="band", shaft="oct", pommel="knob")
    return body(-0.4, 0.4, 0.4, 0.46, 0.42)


def willow(m, rng):
    """A slender willow mallet, sprigs of leaves tied on and drooping off its back."""
    R, L = 0.38, 1.28
    ring_x(m, [(R * 0.9, -L), (R, -L + 0.06), (R * 1.03, -0.5), (R * 1.05, 0.0), (R * 0.98, 0.7), (R * 0.92, L - 0.05),
               (R * 0.84, L)], HEAD, 20)
    for i in range(4):
        m.torus(T(0.72 + i * 0.055, 0, 0) @ X, R * 0.97 + 0.022, 0.026, tag(FIT), n=20, k=6)
    for sy in (-1, 0, 1):
        y = sy * 0.16
        p = np.array([(0.74, y, -0.36), (1.05, y * 1.4, -0.5), (1.4, y * 1.9, -0.42), (1.62, y * 2.3, -0.15),
                      (1.72, y * 2.5, 0.2 + 0.12 * (sy == 0)), (1.76, y * 2.6, 0.45 + 0.15 * (sy == 0))])
        tube(m, p, [0.03, 0.026, 0.022, 0.018, 0.014, 0.008], ACCENT, k=5)
        for j in range(1, len(p)):
            a, b = p[j - 1], p[j]
            d = unit(b - a)
            side = unit(np.cross(d, [0.0, 0.0, 1.0]) + 1e-6)
            for sgn in (-1, 1):
                for f_ in (0.3, 0.75):
                    dd = unit(d + 0.6 * sgn * side + np.array([0.0, 0.0, 0.45]))
                    L_ = rng.uniform(0.32, 0.45)
                    _leaf_at(m, a + (b - a) * f_, dd, L_, 0.1, ACCENT, depth=0.02, up=side * sgn + np.array([0, 0, -0.5]),
                             poly=leaf(L_, 0.1, n=6, bend=0.12 * sgn))
    eye(m, R * 1.05, collar="none", shaft="round", grip="wrap", pommel="flare", r=0.15)
    return body(-0.35, 0.35, R, R, R * 0.9)


def bone(m, rng):
    """A big knuckle bone lashed onto a bone shaft."""
    ring_x(m, [(0.34, -1.28), (0.46, -1.24), (0.56, -1.1), (0.55, -0.88), (0.42, -0.58), (0.31, -0.25), (0.3, 0.0),
               (0.31, 0.25), (0.42, 0.58), (0.55, 0.88), (0.57, 1.1), (0.46, 1.24), (0.32, 1.3)], HEAD, 18)
    for sx in (-1, 1):
        for sy in (-1, 1):
            _ball(m, (sx * 0.98, sy * 0.3, 0.1), 0.32, HEAD, n=12)
        _ball(m, (sx * 0.88, 0.0, -0.33), 0.28, HEAD, n=12)
    for x in (-0.24, -0.16, 0.16, 0.24):
        m.torus(T(x, 0, 0) @ X, 0.32, 0.033, tag(FIT), n=16, k=6)
    for sy in (-1, 1):
        tube(m, [(-0.2, sy * 0.3, -0.12), (0.0, sy * 0.34, 0.0), (0.2, sy * 0.3, 0.12)], [0.03] * 3, FIT, k=5)
    eye(m, 0.31, cap=False, collar="none", shaft="knot", grip="wrap", pommel="flare")
    return body(-0.3, 0.3, 0.32, 0.32, 0.36)


def shell(m, rng):
    """A scallop shell fanned up over a shell-skinned core, its rim pearly."""
    ring_x(m, [(0.36, -1.15), (0.42, -1.1), (0.44, -0.9), (0.42, -0.2), (0.38, 0.4), (0.3, 0.55), (0.0, 0.6)], HEAD, 20)
    H = np.array([0.12, 0.0, -0.18])
    th = np.linspace(np.radians(18), np.radians(162), 46)

    def loop(rho, t):
        corr = 0.06 * rho * np.sin(13 * (th - th[0]) / (th[-1] - th[0]) * PI)
        base = H + rho * np.column_stack([np.cos(th), np.zeros_like(th), -np.sin(th)])
        front = base + np.column_stack([np.zeros_like(th), corr + t, np.zeros_like(th)])
        back = base + np.column_stack([np.zeros_like(th), corr - t, np.zeros_like(th)])
        return np.vstack([front, back[::-1]])

    rhos = [0.12, 0.3, 0.5, 0.66, 0.8]
    m.loft(np.eye(4), _oriented([loop(r, 0.012 + 0.03 * r) for r in rhos]), tag(HEAD), caps=(True, False))
    m.loft(np.eye(4), _oriented([loop(r, 0.012 + 0.03 * r) for r in (0.8, 0.86, 0.9)]), tag(ACCENT), caps=(False, True))
    for sy in (-1, 1):  # the hinge's ears
        blade(m, T(0.12, sy * 0.05, -0.3) @ SIDE, np.array([[-0.28, -0.05], [0.28, -0.05], [0.2, 0.16], [-0.2, 0.16]]),
              0.05, tag(HEAD), edge=0.8)
    eye(m, 0.42, cap=False, collar="band", pommel="ring")
    return body(-0.35, 0.35, 0.42, 0.42, 0.38)


def leather(m, rng):
    """A leather-bound mallet: stitched panels over a hard core, brass studs."""
    hz, hy, L = 0.54, 0.47, 1.18
    head_section(m, chamfered_rect(hz, hy, 0.16), -L, L, HEAD, 0.1, 0.1)
    for x in (-0.5, 0.5):
        head_section(m, chamfered_rect(hz + 0.02, hy + 0.02, 0.17), x - 0.035, x + 0.035, HEAD, 0.015, 0.015)
    for sy in (-1, 1):
        for x in (-0.92, -0.72, 0.72, 0.92):
            for z in (-0.26, 0.26):
                rivet(m, (x, sy * (hy + 0.0), z), (0, sy, 0), s=1.25)
    for x in (-0.92, -0.72, 0.72, 0.92):
        rivet(m, (x, 0.0, -hz), (0, 0, -1), s=1.25)
    eye(m, hz, collar="langets", shaft="oct", grip="wrap", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.5)


def palmwood(m, rng):
    """A length of palm trunk, ringed with old leaf scars, a crown of
    fronds bursting from its back."""
    prof = [(0.44, -1.22), (0.5, -1.18)]
    x = -1.1
    while x < 0.7:
        step = rng.uniform(0.2, 0.27)
        prof += [(0.49, x), (0.55, x + step * 0.75), (0.5, x + step)]
        x += step
    prof += [(0.47, 0.82), (0.36, 0.95)]
    ring_x(m, prof, HEAD, 18)
    tip = np.array([0.9, 0.0, -0.1])
    for k in range(8):
        ang = (k - 3.5) * 0.4 + rng.normal(0, 0.06)
        out = np.array([0.0, np.sin(ang), -np.cos(ang)])
        d1 = unit(np.array([0.45, 0, 0]) + out * 1.0 + np.array([0, 0, -0.35]))
        L1, L2 = rng.uniform(0.5, 0.6), rng.uniform(0.6, 0.75)
        _leaf_at(m, tip, d1, L1, 0.2, ACCENT, depth=0.025, up=unit(out + np.array([0, 0, -0.6])),
                 poly=_frond(L1, 0.2, k=6)[:, :] * np.array([1.0, 1.0]))
        j = tip + d1 * (L1 - 0.04)
        d2 = unit(np.array([0.4, 0, 0]) + out * 1.0 + np.array([0, 0, 0.55]))
        _leaf_at(m, j, d2, L2, 0.2, ACCENT, depth=0.025, up=unit(out + np.array([0, 0, -1.0])),
                 poly=_frond(L2, 0.2, k=7))
    eye(m, 0.5, collar="none", shaft="round", grip="wrap", pommel="none")
    return body(-0.45, 0.45, 0.5, 0.5, 0.44)


def ebonwood(m, rng):
    """A heavy block of ebony, silver plates on both faces, silver bands."""
    hz, hy, L = 0.56, 0.46, 1.12
    secs = [(1.0, -L), (0.97, -0.5), (0.95, 0.0), (0.97, 0.5), (1.0, L)]
    sec = chamfered_rect(hz, hy, 0.09)
    m.loft(X, [xs(sec, x, s) for s, x in secs], tag(HEAD), flat=True)
    for x in (-0.95, -0.45, 0.45, 0.95):
        s = np.interp(abs(x), [0.0, 0.5, L], [0.95, 0.97, 1.0])
        hoop(m, sec * s, x, 0.1, FIT)
    eye(m, hz * 0.95, collar="band", shaft="oct", grip="ridged", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.52)


def hide(m, rng):
    """A drum mallet: rawhide stretched over both ends of a wooden shell and
    laced from end to end with thong."""
    R, L = 0.64, 0.82
    ring_x(m, [(R - 0.02, -0.62), (R, -0.6), (R, 0.6), (R - 0.02, 0.62)], FIT, 24)
    for sx in (-1, 1):
        prof = [(R * 0.93, sx * L), (R + 0.02, sx * (L - 0.04)), (R + 0.025, sx * (L - 0.2)), (R, sx * (L - 0.24))]
        m.lathe(X, sorted(prof, key=lambda p: p[1]), 24, tag(HEAD), caps=(sx < 0, sx > 0))
    k = 12
    for i in range(k):
        a0 = 2 * PI * i / k
        a1 = a0 + PI / k
        p0 = (-(L - 0.14), np.sin(a0) * (R + 0.03), -np.cos(a0) * (R + 0.03))
        p1 = ((L - 0.14), np.sin(a1) * (R + 0.03), -np.cos(a1) * (R + 0.03))
        a2 = a0 + 2 * PI / k
        p2 = (-(L - 0.14), np.sin(a2) * (R + 0.03), -np.cos(a2) * (R + 0.03))
        tube(m, [p0, p1], [0.03, 0.03], ACCENT, k=5)
        tube(m, [p1, p2], [0.03, 0.03], ACCENT, k=5)
    eye(m, R, cap=False, collar="none", shaft="round", grip="ridged", pommel="knob")
    return body(-0.55, 0.55, R, R, 0.58)


def feather(m, rng):
    """A silver-capped head ringed with white feathers fanned back like a
    shuttlecock's, on a slim birch shaft."""
    ring_x(m, [(0.32, -1.12), (0.36, -1.07), (0.36, -0.92), (0.26, -0.72), (0.22, -0.3), (0.28, -0.2), (0.28, -0.1),
               (0.24, 0.0), (0.3, 0.1), (0.3, 0.26), (0.22, 0.34), (0.0, 0.36)], FIT, 20)
    k = 11
    for i in range(k):
        phi = -0.75 * PI + 1.5 * PI * i / (k - 1)  # round the top and sides, clear of the handle
        rad = np.array([0.0, np.sin(phi), -np.cos(phi)])
        base = np.array([0.0, 0.0, 0.0]) + rad * 0.24
        d = unit(np.array([0.85, 0, 0]) + rad * 0.62)
        L = rng.uniform(0.95, 1.12)
        _leaf_at(m, base, d, L, 0.46, HEAD, bend=0.08, depth=0.025, up=rad, roll=rng.uniform(-4, 4))
        tube(m, [base + d * 0.02, base + d * L * 0.55, base + d * L * 0.98], [0.02, 0.014, 0.006], HEAD, k=5)
    eye(m, 0.3, cap=False, collar="band", shaft="round", grip="wrap", pommel="knob", r=0.15)
    return body(-0.3, 0.3, 0.3, 0.3, 0.33)


def fur(m, rng):
    """A mallet wrapped in fur, tufts sticking out at both ends of the wrap,
    wooden faces."""
    for sx in (-1, 1):
        prof = [(0.44, sx * 1.22), (0.5, sx * 1.17), (0.5, sx * 0.92), (0.46, sx * 0.88)]
        ring_x(m, sorted(prof, key=lambda p: p[1]), FIT, 20)
    lump(m, -0.94, 0.94, 0.66, rng, sides=16, rings=7, jag=0.06, rounding=0.25, flat=False)
    for sx in (-1, 1):
        for i in range(16):
            a = 2 * PI * i / 16 + rng.uniform(-0.12, 0.12)
            if np.cos(a) < -0.8:
                continue  # under the head, where the handle goes
            rad = np.array([0.0, np.sin(a), -np.cos(a)])
            at = np.array([sx * (0.84 + rng.uniform(-0.04, 0.04)), 0.0, 0.0]) + rad * 0.56
            d = unit(rad * 0.8 + np.array([sx * 1.0, 0.0, 0.0]) + rng.normal(0, 0.2, 3))
            spike(m, at, d, rng.uniform(0.1, 0.14), rng.uniform(0.14, 0.22), HEAD, n=6, phase=rng.uniform(0, 1))
    eye(m, 0.62, cap=False, collar="none", shaft="round", grip="wrap", pommel="knob")
    return body(-0.5, 0.5, 0.62, 0.62, 0.48)


def autumnwood(m, rng):
    """A plain mallet with a spray of maple leaves gone orange on its back."""
    hz, hy = 0.48, 0.4
    head_section(m, chamfered_rect(hz, hy, 0.13), -1.2, 0.95, HEAD, 0.08, 0.1)
    hoop(m, chamfered_rect(hz, hy, 0.13), -0.86, 0.13, FIT)
    stem = np.array([0.9, 0.0, -0.3])
    tube(m, [(0.7, 0.0, -0.42), (0.86, 0.0, -0.4), stem], [0.035, 0.03, 0.025], HEAD, k=6)
    for k, (ang, tilt) in enumerate(((-1.2, 0.3), (-0.8, 0.6), (-0.3, 0.9), (0.15, 1.1), (0.55, 0.8), (0.95, 0.5),
                                     (1.3, 0.2))):
        d = unit([np.cos(tilt) * 0.9, np.sin(ang) * 0.8, -np.sin(tilt) * 0.9])
        L = rng.uniform(0.62, 0.8)
        _leaf_at(m, stem, d, L, 0.0, ACCENT, depth=0.025, up=(0.25 * np.sin(ang), 0.2, -1.0), poly=_maple(L))
    eye(m, hz, collar="band", shaft="round", grip="wrap", pommel="none")
    return body(-0.45, 0.45, hy, hz, 0.42)


def pearl(m, rng):
    """A great pearl in an open clam shell, held in silver claws."""
    C = np.array([-0.7, 0.0, 0.0])
    _ball(m, C, 0.5, HEAD, n=22, rings=11)
    loops_u, loops_d = [], []
    for s in np.linspace(0.0, 1.0, 9):
        x = 0.62 - 1.32 * s
        rho = 0.06 + 0.7 * np.sin(s * PI / 2) ** 0.75 + 0.06 * s ** 3
        th = 0.035 + 0.01 * s
        for phis, lst in ((np.linspace(0.06 * PI, 0.94 * PI, 30), loops_u), (np.linspace(1.06 * PI, 1.94 * PI, 30), loops_d)):
            rr = rho * (1 + 0.05 * s * np.cos(14 * phis))
            out = np.column_stack([np.full(len(phis), x), np.cos(phis) * rr, -np.sin(phis) * rr])
            inn = np.column_stack([np.full(len(phis), x), np.cos(phis) * (rr - th), -np.sin(phis) * (rr - th)])
            lst.append(np.vstack([out, inn[::-1]]))
    m.loft(np.eye(4), _oriented(loops_u), tag(ACCENT), caps=(True, True))
    m.loft(np.eye(4), _oriented(loops_d), tag(ACCENT), caps=(True, True))
    ring_x(m, [(0.0, -0.35), (0.4, -0.3), (0.5, 0.0), (0.42, 0.4), (0.0, 0.62)], ACCENT, 16)
    for a in (0.25 * PI, 0.75 * PI, 1.25 * PI, 1.75 * PI):
        rad = np.array([0.0, np.cos(a), -np.sin(a)])
        tube(m, [np.array([-0.45, 0, 0]) + rad * 0.58, np.array([-0.75, 0, 0]) + rad * 0.56,
                 np.array([-0.98, 0, 0]) + rad * 0.4], [0.035, 0.03, 0.018], FIT, k=6)
    eye(m, 0.5, cap=False, collar="band", shaft="round", pommel="ring")
    return body(-0.35, 0.35, 0.5, 0.5, 0.4)


def vinewood(m, rng):
    """Three planks pegged and strapped into a head, ivy creeping over one cheek."""
    hy, L = 0.44, 1.15
    th = 0.33
    for i, zc in enumerate((-th, 0.0, th)):
        x0 = -L - rng.uniform(0.0, 0.03) * (i != 1)
        x1 = L - rng.uniform(0.0, 0.08)
        m.prism(T(0, 0, zc) @ X, chamfered_rect(th / 2 - 0.006, hy, 0.035), [(x0, 0.03), (x0 + 0.03, 0.0), (x1 - 0.03, 0.0), (x1, 0.03)],
                tag(HEAD))
    band = chamfered_rect(th * 1.5, hy, 0.05)
    for x in (-0.72, 0.72):
        hoop(m, band, x, 0.12, FIT)
    for x in (-0.38, 0.38):
        for z in (-th, 0.0, th):
            m.lathe(T(x, -hy, z) @ Rx(90), [(0.045, -0.02), (0.045, 0.012), (0.0, 0.016)], 8, tag(WOOD), caps=(False, False))
    path = np.array([(-0.95, hy + 0.02, 0.4), (-0.6, hy + 0.025, 0.15), (-0.25, hy + 0.025, 0.28), (0.1, hy + 0.025, 0.02),
                     (0.45, hy + 0.025, -0.2), (0.8, hy + 0.025, -0.05), (1.05, hy + 0.02, -0.32)])
    tube(m, path, [0.03] * 6 + [0.015], ACCENT, k=6)
    for j in range(len(path) - 1):
        a, b = path[j], path[j + 1]
        for sgn in (-1, 1):
            at = a + (b - a) * rng.uniform(0.3, 0.7)
            s = rng.uniform(0.13, 0.17)
            f = T(*(at + np.array([0, 0.015, sgn * 0.02]))) @ Rx(-90) @ Rz(rng.uniform(-40, 40) + (90 if sgn > 0 else -90))
            blade(m, f, heart(s) + np.array([0.0, -s * 0.7]), 0.02, tag(ACCENT), edge=0.75)
    eye(m, th * 1.5, collar="none", shaft="oct", grip="wrap", pommel="none")
    return body(-0.5, 0.5, hy, th * 1.5, 0.45)


def mosswood(m, rng):
    """A short log, moss grown over its top, a red toadstool in the moss."""
    rings = gnarled(m, -1.2, 1.15, 0.54, rng, HEAD, lobes=4, depth=0.05, twist=0.4, k=24, rings=9)
    lump(m, -0.85, 0.75, 0.42, rng, sides=12, rings=6, jag=0.15, rounding=0.6, squash=(0.5, 1.0), flat=False,
         region=ACCENT, frame=T(0, 0, -0.45) @ X)
    top = -surface(rings, 0.42, 0.0) - 0.1
    _mushroom(m, (0.42, 0.12, top + 0.02), (0.1, 0.25, -1.0), 0.055, 0.2, 0.17, 0.13, WOOD, FIT)
    _mushroom(m, (0.6, -0.05, top + 0.04), (0.3, -0.2, -1.0), 0.035, 0.12, 0.09, 0.07, WOOD, FIT)
    eye(m, 0.54, cap=False, collar="none", shaft="knot", grip="wrap", pommel="flare")
    return body(-0.45, 0.45, 0.54, 0.54, 0.48)


# ---------------------------------------------------------------- rare


def chitin(m, rng):
    """A beetle: plated segments overlapping toward its back, a horn curling
    up off its brow, mandibles at its back end."""
    sec = np.array([[np.cos(a) * (0.5 if np.cos(a) > 0 else 0.4), np.sin(a) * 0.5] for a in
                    np.linspace(0, 2 * PI, 20, endpoint=False)])
    xs_ = [-1.15, -0.68, -0.25, 0.2, 0.62, 1.02]
    for i in range(len(xs_) - 1):
        a, b = xs_[i], xs_[i + 1] + 0.05
        s0 = 0.9 + 0.04 * i if i else 0.84
        s1 = 1.02 + 0.02 * np.sin(i)
        sc = [s0, s0 + 0.08, s1, s1 * 0.96]
        xx = [a, a + 0.05, b - 0.04, b]
        if i == 4:
            sc[-2:] = [s1 * 0.85, 0.62]
        m.loft(X, [xs(sec, x, s) for s, x in zip(sc, xx)], tag(HEAD), caps=(i == 0, i == 4))
    tube(m, [(-1.0, 0.0, -0.4), (-0.4, 0.0, -0.53), (0.3, 0.0, -0.53), (0.9, 0.0, -0.42)], [0.035] * 4, HEAD, k=6)
    tube(m, [(-0.75, 0, -0.4), (-0.7, 0, -0.66), (-0.52, 0, -0.9), (-0.3, 0, -1.02), (-0.12, 0, -1.0)],
         [0.15, 0.12, 0.08, 0.045, 0.01], HEAD, k=10)
    for sy in (-1, 1):
        p = [(1.0, sy * 0.24, 0.02), (1.3, sy * 0.36, 0.0), (1.56, sy * 0.3, -0.03), (1.72, sy * 0.12, -0.04),
             (1.76, sy * 0.03, -0.04)]
        tube(m, p, [0.11, 0.09, 0.065, 0.035, 0.008], HEAD, k=8)
        spike(m, (1.42, sy * 0.3, 0.0), (0.0, -sy, 0.0), 0.03, 0.12, HEAD, n=4)
    eye(m, 0.5, cap=False, collar="langets", shaft="oct", grip="ridged", pommel="spike")
    return body(-0.45, 0.45, 0.5, 0.5, 0.38)


def amber(m, rng):
    """A rounded lump of amber in a carved wooden collar."""
    ring_x(m, [(0.36, -1.22), (0.47, -1.17), (0.56, -1.0), (0.62, -0.6), (0.64, 0.0), (0.62, 0.6), (0.56, 1.0),
               (0.47, 1.17), (0.36, 1.22)], HEAD, 22)
    ring_x(m, [(0.62, -0.36), (0.69, -0.33), (0.7, -0.2), (0.67, -0.12), (0.7, -0.05), (0.7, 0.05), (0.67, 0.12),
               (0.7, 0.2), (0.69, 0.33), (0.62, 0.36)], FIT, 22)
    eye(m, 0.7, cap=False, collar="band", shaft="round", grip="wrap", pommel="knob")
    return body(-0.36, 0.36, 0.7, 0.7, 0.36)


def slime(m, rng):
    """A blob of slime round a steel core, drips running off it."""
    secs = lump(m, -1.18, 1.1, 0.64, rng, sides=14, rings=7, jag=0.12, rounding=0.55, squash=(1.0, 0.95),
                flat=False)
    for x, y, z0, L, r in ((-0.85, 0.1, 0.4, 0.38, 0.07), (-0.5, -0.2, 0.5, 0.5, 0.08), (0.45, 0.15, 0.5, 0.42, 0.07),
                           (0.8, -0.1, 0.38, 0.3, 0.06), (-0.2, 0.5, 0.35, 0.35, 0.06), (0.3, -0.5, 0.32, 0.3, 0.055)):
        p = [(x, y, z0), (x, y * 1.03, z0 + L * 0.5), (x, y * 1.05, z0 + L)]
        tube(m, p, [r * 1.3, r * 0.75, r * 0.7], HEAD, k=8, caps=(False, False))
        _ball(m, (x, y * 1.05, z0 + L + r * 0.5), r * 1.15, HEAD, n=10, rings=6)
    eye(m, 0.55, cap=False, collar="band", shaft="round", grip="wrap", pommel="none")
    return body(-0.45, 0.45, 0.6, 0.6, 0.42)


def petrifiedwood(m, rng):
    """A section of petrified log, ringed on its cut faces, iron hoops, a
    broken branch stub."""
    secs = lump(m, -1.2, 1.2, 0.58, rng, sides=13, rings=6, jag=0.07, rounding=0.12, flat=True)
    for x, sec in (secs[1], secs[-2]):
        hoop(m, sec, x, 0.14, FIT)
    tube(m, [(0.25, 0.08, -0.4), (0.35, 0.12, -0.62), (0.42, 0.15, -0.74)], [0.14, 0.12, 0.11], HEAD, k=8,
         caps=(False, True))
    eye(m, 0.56, cap=True, collar="band", shaft="oct", grip="ridged", pommel="none")
    return body(-0.5, 0.5, 0.58, 0.58, 0.52)


def blossomwood(m, rng):
    """A pink wooden mallet crowned with blossoms."""
    R, L = 0.5, 1.15
    ring_x(m, [(R * 0.9, -L), (R, -L + 0.06), (R * 1.04, -0.4), (R * 1.04, 0.4), (R, L - 0.06), (R * 0.9, L)], HEAD,
           22)
    spots = [(-0.62, 0.0), (-0.3, 0.55), (-0.25, -0.5), (0.05, 0.0), (0.32, 0.6), (0.38, -0.55), (0.68, 0.05),
             (-0.6, 0.95), (0.7, -0.95), (0.1, 1.1), (0.05, -1.15)]
    for x, a in spots:
        a += rng.normal(0, 0.08)
        rad = np.array([0.0, np.sin(a), -np.cos(a)])
        at = np.array([x, 0.0, 0.0]) + rad * (R * 1.03)
        f = aim(at, rad + np.array([rng.normal(0, 0.15), 0, 0])) @ Rz(rng.uniform(0, 72))
        _flower(m, f, rng.uniform(0.2, 0.27), 5, ACCENT, FIT, depth=0.05)
    eye(m, R * 1.04, collar="band", shaft="round", grip="wrap", pommel="flare")
    return body(-0.45, 0.45, R, R, R * 0.9)


def thornwood(m, rng):
    """A dark mallet bristling with thorns, a thorny bramble wound round it."""
    hz, hy = 0.5, 0.44
    sec = regular(8, 0.52, PI / 8)
    m.loft(X, [xs(sec, x, s) for s, x in ((0.92, -1.2), (1.0, -1.12), (1.0, 1.08), (0.9, 1.2))], tag(HEAD), flat=True)
    for _ in range(18):
        x = rng.uniform(-0.95, 1.0)
        a = rng.uniform(-0.62 * PI, 0.62 * PI)
        rad = np.array([0.0, np.sin(a), -np.cos(a)])
        d = unit(rad + np.array([rng.uniform(0.1, 0.5), 0, 0]))
        spike(m, np.array([x, 0, 0]) + rad * 0.46, d, rng.uniform(0.06, 0.085), rng.uniform(0.24, 0.38), HEAD, n=4)
    path = _helix(-1.0, 1.05, 0.0, 1.6, phase=0.4, n=44, rad=lambda x, a: 0.5 + 0.02 * np.sin(9 * x))
    tube(m, path, [0.045] * len(path), ACCENT, k=7)
    for i in range(3, len(path) - 2, 3):
        p = path[i]
        rad = unit(np.array([0.0, p[1], p[2]]))
        spike(m, p + rad * 0.03, unit(rad + np.array([0.6, 0, 0])), 0.025, 0.1, ACCENT, n=3)
    eye(m, 0.5, cap=False, collar="none", shaft="knot", grip="wrap", pommel="spike")
    return body(-0.45, 0.45, 0.48, 0.48, 0.45)


def funguswood(m, rng):
    """A log sprouting clumps of glowing blue mushrooms."""
    rings = gnarled(m, -1.2, 1.15, 0.55, rng, HEAD, lobes=3, depth=0.08, twist=0.7, k=24, rings=9)
    for x, a in ((-0.55, -0.35), (0.25, 0.25), (0.75, -0.6), (0.6, 0.9)):
        r0 = surface(rings, x, a)
        for j in range(3 if a != 0.9 else 2):
            aa = a + rng.uniform(-0.3, 0.3)
            xx = x + rng.uniform(-0.15, 0.15)
            rad = np.array([0.0, np.sin(aa), -np.cos(aa)])
            at = np.array([xx, 0, 0]) + rad * (r0 - 0.03)
            d = unit(rad + rng.normal(0, 0.3, 3))
            sz = rng.uniform(0.6, 1.0) * (1.0 if j == 0 else 0.7)
            _mushroom(m, at, d, 0.05 * sz, 0.22 * sz, 0.2 * sz, 0.13 * sz, ACCENT, ACCENT)
    for x, sec in (rings[1], rings[-2]):
        hoop(m, sec, x, 0.13, FIT)
    eye(m, 0.54, cap=False, collar="band", shaft="knot", grip="wrap", pommel="none")
    return body(-0.45, 0.45, 0.55, 0.55, 0.48)


def mushroomwood(m, rng):
    """A big red toadstool cap for a face, on its stalk."""
    m.lathe(X, [(0.42, -1.22), (0.5, -1.2), (0.62, -1.12), (0.74, -0.95), (0.8, -0.72), (0.78, -0.55), (0.7, -0.47)],
            26, tag(HEAD), caps=(True, False))
    m.lathe(X, [(0.7, -0.47), (0.5, -0.43), (0.32, -0.4), (0.26, -0.38)], 26, tag(ACCENT), caps=(False, False))
    ring_x(m, [(0.26, -0.4), (0.27, -0.1), (0.29, 0.2), (0.34, 0.5), (0.38, 0.62), (0.3, 0.68), (0.0, 0.7)], ACCENT, 18)
    ring_x(m, [(0.27, -0.06), (0.4, 0.0), (0.42, 0.05), (0.29, 0.1)], ACCENT, 18)
    eye(m, 0.3, cap=False, collar="band", shaft="round", grip="wrap", pommel="knob")
    return body(-0.3, 0.3, 0.3, 0.3, 0.42)


def rootwood(m, rng):
    """Roots twisted round a core and knotted, rootlets straggling off its back."""
    ring_x(m, [(0.4, -1.2), (0.44, -1.15), (0.42, 0.9), (0.3, 1.0)], HEAD, 16)
    for k in range(7):
        ph = 2 * PI * k / 7 + rng.uniform(-0.2, 0.2)
        r = rng.uniform(0.08, 0.12)
        path = _helix(-1.12, 1.0, 0.0, rng.uniform(0.6, 0.9), phase=ph, n=26,
                      rad=lambda x, a, r=r: 0.42 + r * 0.7 + 0.04 * np.sin(5 * x + a))
        end = path[-1]
        tail = [end + np.array([0.2, 0, 0]) + unit(np.array([0, end[1], end[2]])) * 0.12,
                end + np.array([0.38, 0, 0]) + unit(np.array([0, end[1], end[2]])) * 0.3]
        if tail[-1][2] > 0.3 and abs(tail[-1][1]) < 0.3:
            tail = tail[:1]
        full = np.vstack([path, tail])
        tube(m, full, _tapered(full, r, 0.012, 2.0), ACCENT, k=7)
    hoop(m, regular(14, 0.6), -0.85, 0.13, FIT)
    eye(m, 0.55, cap=False, collar="band", shaft="twist", grip="wrap", pommel="none")
    return body(-0.45, 0.45, 0.58, 0.58, 0.44)


def twistedvine(m, rng):
    """A mallet a thick vine has spiralled round, leaves along it and a
    purple flower on top."""
    R, L = 0.5, 1.15
    ring_x(m, [(R * 0.9, -L), (R, -L + 0.06), (R * 1.02, 0.0), (R, L - 0.06), (R * 0.9, L)], HEAD, 22)
    path = _helix(-0.95, 0.95, R + 0.05, 1.75, phase=-0.3, n=48)
    tube(m, path, [0.07] * len(path), ACCENT, k=8)
    for i in range(4, len(path) - 3, 6):
        p = path[i]
        rad = unit(np.array([0.0, p[1], p[2]]))
        if rad[2] > 0.6:
            continue
        tng = unit(path[i + 1] - path[i - 1])
        d = unit(tng + rad * 0.9)
        _leaf_at(m, p + rad * 0.04, d, rng.uniform(0.3, 0.38), 0.15, ACCENT, bend=0.1, depth=0.025, up=rad)
    f = aim(np.array([-0.15, 0.08, -(R + 0.1)]), (0.1, 0.15, -1.0)) @ Rz(17)
    _flower(m, f, 0.28, 5, FIT, FIT, depth=0.05, notch=0.4)
    eye(m, R * 1.02, cap=True, collar="none", shaft="twist", grip="wrap", pommel="none")
    return body(-0.45, 0.45, R, R, R * 0.9)


def coralscale(m, rng):
    """A scale-plated head with branching coral growing off its top."""
    sec = chamfered_rect(0.5, 0.44, 0.16)
    m.loft(X, [xs(sec, x, s) for s, x in ((0.9, -1.2), (1.0, -1.12), (1.04, 0.0), (1.0, 1.1), (0.9, 1.18))],
           tag(HEAD))
    hoop(m, sec, -0.85, 0.13, FIT)
    for x, y in ((-0.45, 0.12), (0.05, -0.18), (0.45, 0.2), (0.85, -0.05)):
        base = np.array([x, y, -0.48])
        d = unit([rng.normal(0.1, 0.2), y * 1.2, -1.0])
        L = rng.uniform(0.65, 0.85)
        r0 = rng.uniform(0.1, 0.13)
        mid = base + d * L * 0.45
        tube(m, [base, mid, base + d * L * 0.8, base + d * L], [r0, r0 * 0.85, r0 * 0.6, r0 * 0.35], ACCENT, k=8)
        side = unit(np.cross(d, [1.0, 0.0, 0.0]) + np.array([0.0, 0.3 * np.sign(y + 0.01), 0.0]))
        for sgn, f_ in ((-1, 0.35), (1, 0.55), (-1, 0.75)):
            at = base + d * L * f_
            fk = unit(d + sgn * 0.9 * side + rng.normal(0, 0.15, 3))
            l2 = L * rng.uniform(0.3, 0.45)
            kink = at + fk * l2 * 0.5
            tip = kink + unit(fk + d * 0.8) * l2 * 0.5
            tube(m, [at, kink, tip], [r0 * 0.7, r0 * 0.55, r0 * 0.3], ACCENT, k=7)
    eye(m, 0.5, collar="band", shaft="round", grip="wrap", pommel="knob")
    return body(-0.45, 0.45, 0.44, 0.5, 0.42)


def shellplate(m, rng):
    """A shield of shell on its face, its back armoured in overlapping plates."""
    F = np.array([[0.0, 1, 0, -1.1], [0, 0, 1, 0], [1, 0, 0, 0], [0, 0, 0, 1]])
    F = np.array([[0.0, 0, 1, -1.12], [1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 0, 1]])
    sh = shield(0.98, 1.08) * np.array([1.0, -1.0]) + np.array([0.0, 0.08])
    m.extrude(F, sh, 0.16, tag(HEAD), bevel=0.04)
    arch = np.array([[np.cos(a) * (0.5 if np.cos(a) > 0 else 0.32), np.sin(a) * 0.46] for a in
                     np.linspace(0, 2 * PI, 22, endpoint=False)])
    xs_ = [-1.06, -0.62, -0.2, 0.22, 0.64, 1.05]
    for i in range(len(xs_) - 1):
        a, b = xs_[i], xs_[i + 1] + 0.06
        s0, s1 = 0.92, 1.04 - 0.03 * i
        m.loft(X, [xs(arch, a, s0), xs(arch, a + 0.04, s0 + 0.04), xs(arch, b - 0.04, s1), xs(arch, b, s1 * 0.97)],
               tag(HEAD), caps=(False, i == 4))
        for sy in (-1, 1):
            rivet(m, (b - 0.1, sy * 0.3 * s1, -0.37 * s1), (0, sy * 0.6, -1), s=0.9)
    eye(m, 0.42, cap=False, collar="band", shaft="round", grip="wrap", pommel="ring")
    return body(-0.42, 0.42, 0.46, 0.46, 0.5)


def amberwood(m, rng):
    """A turned mallet of sap-soaked wood, beads of amber resin welling out
    of it, gold bands."""
    R, L = 0.52, 1.18
    ring_x(m, [(R * 0.86, -L), (R * 0.97, -L + 0.05), (R, -L + 0.14), (R * 0.96, -0.6), (R * 1.04, 0.0), (R * 0.96, 0.6),
               (R, L - 0.14), (R * 0.97, L - 0.05), (R * 0.86, L)], HEAD, 24)
    for x in (-0.86, 0.86):
        ring_x(m, [(R * 0.99, x - 0.07), (R * 1.04, x - 0.05), (R * 1.04, x + 0.05), (R * 0.99, x + 0.07)], FIT, 24)
    for x, a, r in ((-0.45, 0.6, 0.12), (-0.2, -0.9, 0.09), (0.35, 0.2, 0.14), (0.55, -0.4, 0.08), (0.15, 1.3, 0.1),
                    (-0.55, -1.4, 0.1)):
        rad = np.array([0.0, np.sin(a), -np.cos(a)])
        _dome(m, np.array([x, 0, 0]) + rad * (R * 0.98), rad, r, r * 0.7, ACCENT, n=12)
    eye(m, R * 1.04, collar="band", shaft="round", grip="wrap", pommel="knob")
    return body(-0.45, 0.45, R, R, R * 0.86)


# ---------------------------------------------------------------- epic and up


def ancientwood(m, rng):
    """A gnarled log from a very old tree, a crown of leaves sprouting on top."""
    rings = gnarled(m, -1.25, 1.2, 0.6, rng, HEAD, lobes=4, depth=0.14, twist=1.3, k=30, rings=11)
    for x, sec in (rings[1], rings[-2]):
        hoop(m, sec, x, 0.15, FIT)
    crown = np.array([0.2, 0.0, -surface(rings, 0.2, 0.0) + 0.05])
    for k in range(5):
        d = unit([rng.uniform(-0.4, 0.6), rng.uniform(-0.7, 0.7), -1.0])
        tw = crown + d * rng.uniform(0.22, 0.36)
        tube(m, [crown + np.array([rng.uniform(-0.15, 0.15), 0, 0.05]), tw], [0.05, 0.025], HEAD, k=6)
        for j in range(3):
            dd = unit(d + rng.normal(0, 0.6, 3) + np.array([0, 0, -0.3]))
            _leaf_at(m, tw, dd, rng.uniform(0.4, 0.55), 0.2, ACCENT, bend=rng.uniform(-0.2, 0.2), depth=0.025,
                     up=unit(np.cross(dd, [1.0, 0.0, 0.0]) + np.array([0, 0, -1.0])))
    eye(m, 0.6, cap=False, collar="langets", shaft="knot", grip="ridged", pommel="flare")
    return body(-0.5, 0.5, 0.62, 0.62, 0.5)


def wyvernscale(m, rng):
    """A scaled head with a wyvern's wing rising off it: bones and membrane."""
    secs = [(0.42, 0.4, -1.22), (0.48, 0.44, -1.15), (0.56, 0.46, -0.5), (0.56, 0.46, 0.3), (0.5, 0.42, 0.9),
            (0.4, 0.34, 1.2)]
    m.loft(X, [xs(chamfered_rect(hz, hy, hz * 0.38), x) for hz, hy, x in secs], tag(HEAD))
    wing = np.array([[-0.45, 0.45], [0.95, 0.45], [1.18, 0.72], [1.28, 0.92], [1.12, 0.92], [1.0, 1.12], [1.05, 1.32],
                     [0.82, 1.22], [0.62, 1.42], [0.6, 1.62], [0.2, 1.45], [-0.1, 1.28], [-0.3, 0.9]])
    blade(m, side_at(0.0, 0.0, 0.0), wing, 0.04, tag(HEAD), edge=0.97)
    wrist = np.array([0.2, 0.0, -1.45])
    tube(m, [(-0.3, 0.0, -0.5), (-0.2, 0.0, -0.95), wrist], [0.06, 0.05, 0.045], ACCENT, k=7)
    for tip in ((1.28, -0.92), (1.05, -1.32), (0.6, -1.62)):
        t = np.array([tip[0], 0.0, tip[1]])
        tube(m, [wrist, wrist + (t - wrist) * 0.5 + np.array([0, 0, -0.05]), t], [0.04, 0.03, 0.012], ACCENT, k=6)
    spike(m, wrist + np.array([-0.02, 0, -0.02]), (-0.6, 0.0, -0.5), 0.035, 0.16, ACCENT, n=4)
    for x in (-0.85, 0.72):
        hz = np.interp(x, [s[2] for s in secs], [s[0] for s in secs])
        hy = np.interp(x, [s[2] for s in secs], [s[1] for s in secs])
        hoop(m, chamfered_rect(hz, hy, hz * 0.38), x, 0.13, FIT)
    eye(m, 0.56, cap=False, collar="band", shaft="oct", grip="ridged", pommel="spike")
    return body(-0.5, 0.5, 0.46, 0.56, 0.42)


def serpentscale(m, rng):
    """A serpent coiled round a scaled head, its tongue flickering out at the face."""
    ring_x(m, [(0.4, -1.2), (0.45, -1.14), (0.45, 0.85), (0.38, 0.95), (0.0, 1.0)], HEAD, 20)
    path = _helix(1.05, -0.62, 0.56, 2.1, phase=-2 * PI * 2.1, n=60)
    rs = 0.025 + 0.11 * np.clip(np.linspace(0, 1, len(path)) * 1.4, 0, 1) ** 0.8
    head_at = path[-1]
    tube(m, path, rs, HEAD, k=9)
    d = unit(np.array([-1.0, 0.0, 0.0]) + 0.15 * unit(np.array([0, head_at[1], head_at[2]])))
    f = aim(head_at, d)
    m.lathe(f, [(0.13, -0.05), (0.16, 0.05), (0.15, 0.17), (0.11, 0.27), (0.05, 0.33), (0.0, 0.34)], 12, tag(HEAD),
            caps=(True, False))
    tip = head_at + d * 0.33
    fork = tip + d * 0.12
    tube(m, [tip - d * 0.02, fork], [0.014, 0.012], ACCENT, k=5)
    side = unit(np.cross(d, [0.0, 0.0, 1.0]))
    for sgn in (-1, 1):
        tube(m, [fork, fork + d * 0.09 + side * sgn * 0.05], [0.012, 0.004], ACCENT, k=5)
    up = unit(np.cross(side, d))
    for sgn in (-1, 1):
        _ball(m, head_at + d * 0.18 + side * sgn * 0.11 + up * 0.06, 0.035, GEM, n=8, rings=5)
    eye(m, 0.45, cap=False, collar="band", shaft="twist", grip="wrap", pommel="knob")
    return body(-0.42, 0.42, 0.45, 0.45, 0.4)


def basiliskhide(m, rng):
    """A hide-covered head studded with bony knobs, a gold boss set with an
    eye on each cheek."""
    hz, hy = 0.54, 0.47
    sec = chamfered_rect(hz, hy, 0.2)
    m.loft(X, [xs(sec, x, s) for s, x in ((0.9, -1.2), (1.0, -1.12), (1.03, 0.0), (1.0, 1.12), (0.9, 1.2))], tag(HEAD))
    for x in np.linspace(-0.95, 0.95, 6):
        for y in (-0.22, 0.22):
            spike(m, (x + 0.08 * np.sign(y), y, -hz - 0.01), (0, 0, -1), 0.07, 0.13, HEAD, n=6)
        for sy in (-1, 1):
            if abs(x) < 0.5:
                continue
            spike(m, (x, sy * (hy + 0.01), -0.25), (0, sy, -0.2), 0.065, 0.11, HEAD, n=6)
            spike(m, (x + 0.15, sy * (hy + 0.01), 0.25), (0, sy, 0.1), 0.06, 0.1, HEAD, n=6)
    for sy in (-1, 1):
        f = aim(np.array([0.0, sy * (hy * 1.03 - 0.02), 0.0]), (0, sy, 0))
        m.lathe(f, [(0.3, 0.0), (0.31, 0.03), (0.27, 0.07), (0.17, 0.08), (0.15, 0.05)], 16, tag(FIT), caps=(False, True))
        facet_lathe(m, f, [(0.15, 0.04, 0), (0.15, 0.08, 0.5), (0.09, 0.13, 0), (0.0, 0.15, 0.5)], 10, tag(GEM),
                    caps=(False, False))
    eye(m, hz * 1.03, collar="band", shaft="oct", grip="wrap", pommel="gem")
    return body(-0.45, 0.45, hy, hz, 0.45)


def chimeraplate(m, rng):
    """A head plated like a beast's armour, a ram's horn curling off its back."""
    sec = chamfered_rect(0.52, 0.45, 0.14)
    xs_ = [-1.2, -0.75, -0.3, 0.15, 0.6, 0.98]
    for i in range(len(xs_) - 1):
        a, b = xs_[i], xs_[i + 1] + 0.05
        s0 = 0.93 if i else 0.88
        m.loft(X, [xs(sec, a, s0), xs(sec, a + 0.05, s0 + 0.06), xs(sec, b - 0.03, 1.02), xs(sec, b, 0.98)], tag(HEAD),
               caps=(i == 0, i == 4), flat=True)
    for x in (-0.75, 0.6):
        hoop(m, sec * 1.0, x, 0.1, FIT)
    for sy in (-1, 1):
        t = np.linspace(0, 1, 18)
        a = 1.7 * PI * t
        rr = 0.42 * (1 - 0.55 * t)
        c = np.array([1.08, 0.0, 0.0])
        path = [c + np.array([rr[i] * np.sin(a[i]) * 0.9, sy * (0.18 + 0.32 * t[i]), -rr[i] * np.cos(a[i])])
                for i in range(len(t))]
        tube(m, path, 0.17 * (1 - t) ** 0.8 + 0.02, ACCENT, k=10)
    eye(m, 0.52, collar="langets", shaft="round", grip="ridged", pommel="knob")
    return body(-0.45, 0.45, 0.45, 0.52, 0.45)


def spiritwood(m, rng):
    """A dark octagonal head, a spiral emblem glowing in a silver ring on each cheek."""
    sec = regular(8, 0.55, PI / 8)
    m.loft(X, [xs(sec, x, s) for s, x in ((0.88, -1.22), (1.0, -1.12), (0.94, -0.6), (0.94, 0.6), (1.0, 1.12),
                                           (0.88, 1.22))], tag(HEAD), flat=True)
    hy = 0.55 * np.cos(PI / 8) * 0.94
    for sy in (-1, 1):
        t = np.linspace(0, 1, 48)
        a = 2 * PI * 2.2 * t
        r = 0.04 + 0.3 * t
        path = np.column_stack([np.cos(a) * r, np.full(len(t), sy * (hy + 0.012)), np.sin(a) * r * sy])
        tube(m, path, np.full(len(t), 0.024), ACCENT, k=6)
        m.torus(T(0, sy * (hy + 0.01), 0) @ Rx(90), 0.39, 0.03, tag(FIT), n=28, k=6)
    eye(m, 0.55 * 0.94, cap=False, collar="band", shaft="oct", grip="wrap", pommel="gem")
    return body(-0.45, 0.45, hy, 0.5, 0.47)


def crystalbark(m, rng):
    """A barked log with clusters of violet crystals grown out of it."""
    rings = gnarled(m, -1.2, 1.15, 0.56, rng, HEAD, lobes=3, depth=0.1, twist=0.8, k=24, rings=9)
    for x, a, n in ((-0.5, 0.15, 4), (0.45, -0.35, 5), (0.7, 1.1, 3), (-0.1, -1.2, 3)):
        r0 = surface(rings, x, a)
        for j in range(n):
            aa = a + rng.normal(0, 0.25)
            rad = np.array([0.0, np.sin(aa), -np.cos(aa)])
            at = np.array([x + rng.normal(0, 0.1), 0, 0]) + rad * (r0 - 0.06)
            d = unit(rad + rng.normal(0, 0.35, 3))
            r = rng.uniform(0.06, 0.11) * (1.3 if j == 0 else 1.0)
            point(m, at, d, r, rng.uniform(0.15, 0.4) * (1.3 if j == 0 else 1.0), r * 1.4, GEM)
    for x, sec in (rings[1], rings[-2]):
        hoop(m, sec, x, 0.13, FIT)
    eye(m, 0.55, cap=False, collar="band", shaft="knot", grip="wrap", pommel="gem")
    return body(-0.45, 0.45, 0.56, 0.56, 0.48)


def leviathanscale(m, rng):
    """A sea serpent's body for a head: fins along it, its tail curling up
    over its back to a fluke."""
    loops = []
    for x, s in ((-1.22, 0.9), (-1.15, 1.0), (-0.6, 1.08), (0.0, 1.0), (0.55, 0.8), (0.95, 0.58), (1.2, 0.42)):
        sec = np.array([[np.cos(a) * 0.5, np.sin(a) * 0.44] for a in np.linspace(0, 2 * PI, 22, endpoint=False)])
        loops.append(xs(sec, x, s))
    m.loft(X, loops, tag(HEAD), caps=(True, False))
    t = np.linspace(0, 1, 22)
    a = 1.75 * PI * t
    rr = 0.4 * (1 - 0.62 * t)
    c = np.array([1.12, 0.0, -0.4])
    path = np.column_stack([c[0] + rr * np.sin(a), 0.08 * t, c[2] + rr * np.cos(a)])
    path = np.vstack([[1.0, 0, 0.0], path])
    tube(m, path, np.concatenate([[0.2], 0.19 * (1 - t) ** 0.9 + 0.025]), HEAD, k=10)
    end = path[-1]
    dd = unit(path[-1] - path[-3])
    f = aim(end, dd, up=(0.0, 1.0, 0.0)) @ Ry(-90)
    blade(m, f, np.array([[-0.05, 0.0], [0.28, 0.3], [0.2, 0.05], [0.24, 0.0], [0.2, -0.05], [0.28, -0.3]]), 0.04,
          tag(ACCENT), edge=0.8)
    fin = np.array([[-0.5, 0.0], [0.45, 0.0], [0.3, 0.22], [0.18, 0.12], [0.06, 0.3], [-0.08, 0.16], [-0.22, 0.36],
                    [-0.32, 0.2], [-0.5, 0.4]])
    blade(m, side_at(0.0, -0.25, -0.5), fin, 0.04, tag(ACCENT), edge=0.85)
    for sy in (-1, 1):
        f = aim(np.array([-0.55, sy * 0.48, 0.1]), (0.5, sy * 1.0, 0.5), up=(0.0, 0.0, -1.0)) @ Ry(-90)
        blade(m, f, np.array([[0.0, -0.08], [0.42, -0.14], [0.36, 0.0], [0.42, 0.12], [0.0, 0.08]]), 0.03, tag(ACCENT),
              edge=0.8)
    hoop(m, np.array([[np.cos(a_) * 0.5, np.sin(a_) * 0.44] for a_ in np.linspace(0, 2 * PI, 22, endpoint=False)]) * 1.04,
         -0.9, 0.13, FIT)
    eye(m, 0.5, cap=False, collar="band", shaft="round", grip="ridged", pommel="gem")
    return body(-0.45, 0.45, 0.47, 0.54, 0.45)


def phoenixplume(m, rng):
    """A gold head with a phoenix's burning tail feathers fanning back off
    it, a crest of short ones on its brow."""
    ring_x(m, [(0.38, -1.2), (0.44, -1.15), (0.45, -0.95), (0.36, -0.7), (0.34, -0.2), (0.4, 0.15), (0.36, 0.42),
               (0.2, 0.55), (0.0, 0.58)], FIT, 22)
    for i in range(7):
        ang = (i - 3) * 0.3
        rad = np.array([0.0, np.sin(ang), -np.cos(ang)])
        d = unit(np.array([0.9, 0, 0]) + rad * (0.75 + 0.1 * abs(i - 3)))
        L = 1.45 - 0.1 * abs(i - 3) + rng.uniform(-0.05, 0.05)
        _leaf_at(m, np.array([0.25, 0, 0]) + rad * 0.3, d, L, 0.38, HEAD, bend=0.12 * np.sign(i - 3 + 0.01), depth=0.03,
                 up=rad)
    for i in range(3):
        ang = (i - 1) * 0.35
        rad = np.array([0.0, np.sin(ang), -np.cos(ang)])
        d = unit(np.array([0.35, 0, 0]) + rad)
        _leaf_at(m, np.array([-0.55, 0, 0]) + rad * 0.3, d, 0.55 - 0.08 * abs(i - 1), 0.16, HEAD, bend=0.25, depth=0.025,
                 up=unit(np.cross(d, [0.0, 1.0, 0.0]) + 1e-6) if False else (1.0, 0.0, 0.0))
    eye(m, 0.4, cap=False, collar="langets", shaft="twist", grip="ridged", pommel="gem")
    return body(-0.4, 0.4, 0.4, 0.4, 0.42)


def abyssalscale(m, rng):
    """A spined, scaled head: rows of spines along its back and sides, a
    spiked tail end."""
    secs = [(0.5, 0.44, -1.2), (0.56, 0.48, -1.12), (0.6, 0.5, -0.4), (0.56, 0.46, 0.5), (0.44, 0.36, 1.05),
            (0.3, 0.26, 1.2)]
    m.loft(X, [xs(chamfered_rect(hz, hy, hz * 0.42), x) for hz, hy, x in secs], tag(HEAD), flat=True)
    for i, x in enumerate(np.linspace(-0.85, 0.95, 7)):
        hz = np.interp(x, [s[2] for s in secs], [s[0] for s in secs])
        hy = np.interp(x, [s[2] for s in secs], [s[1] for s in secs])
        spike(m, (x, 0.0, -hz + 0.03), (0.45, 0, -1), 0.09, 0.4 - 0.03 * abs(i - 3), HEAD, n=4, phase=0.0)
        for sy in (-1, 1):
            spike(m, (x + 0.1, sy * (hy - 0.02), -hz * 0.55), (0.5, sy * 0.8, -0.6), 0.065, 0.25, HEAD, n=4, phase=0.0)
    for sy, sz in ((0, -1), (1, 0.2), (-1, 0.2)):
        spike(m, (1.18, sy * 0.1, sz * 0.12), (1.0, sy * 0.5, sz * 0.5), 0.08, 0.32, HEAD, n=5, phase=0.0)
    hoop(m, chamfered_rect(0.6, 0.5, 0.25), -0.75, 0.12, FIT)
    eye(m, 0.6, cap=False, collar="langets", shaft="oct", grip="ridged", pommel="spike")
    return body(-0.45, 0.45, 0.5, 0.6, 0.45)


def spellwood(m, rng):
    """A gnarled length of a wizard's staff, a golden star on its end, gold
    wire wound round it."""
    rings = gnarled(m, -1.2, 1.05, 0.5, rng, HEAD, lobes=3, depth=0.12, twist=1.6, k=24, rings=10)
    for x0 in (-0.75, 0.6):
        for k in range(3):
            x = x0 + k * 0.06
            m.torus(T(x, 0, 0) @ X, surface(rings, x, 0.0) + 0.02, 0.022, tag(FIT), n=24, k=5)
    tube(m, [(1.0, 0, -0.05), (1.22, 0, -0.18), (1.32, 0, -0.32)], [0.14, 0.09, 0.06], HEAD, k=8)
    pts = [(PI / 2 + 2 * PI * k / 5, 0.42) for k in range(5)]
    star3d(m, T(1.4, 0, -0.62) @ Rx(90), pts, 0.17, 0.12, tag(ACCENT))
    eye(m, 0.5, cap=False, collar="band", shaft="knot", grip="wrap", pommel="flare")
    return body(-0.42, 0.42, 0.5, 0.5, 0.42)


def witchwood(m, rng):
    """A crooked branch for a head, twigs off it, a violet crystal charm
    hanging from one on a ring."""
    path = np.array([(-1.22, 0.0, 0.0), (-0.95, 0.0, 0.0), (-0.55, 0.06, -0.1), (-0.1, -0.05, 0.03),
                     (0.35, 0.08, -0.12), (0.8, -0.06, 0.02), (1.18, 0.1, -0.16)])
    tube(m, path, [0.47, 0.48, 0.45, 0.46, 0.42, 0.38, 0.3], HEAD, k=12)
    twigs = [((-0.45, 0.0, -0.45), (-0.2, 0.2, -1.0), 0.55), ((0.45, 0.05, -0.45), (0.4, -0.3, -1.0), 0.6),
             ((1.05, 0.05, -0.2), (1.0, 0.1, -0.6), 0.45), ((0.1, 0.42, -0.1), (0.1, 1.0, -0.4), 0.42)]
    tips = []
    for at, d, L in twigs:
        at = np.array(at)
        d = unit(d)
        k1 = at + d * L * 0.5
        d2 = unit(d + rng.normal(0, 0.5, 3))
        tip = k1 + d2 * L * 0.5
        tube(m, [at, k1, tip], [0.09, 0.05, 0.015], HEAD, k=7)
        tips.append((k1, tip))
    k1, tip = tips[3]
    hang = k1 + np.array([0.0, 0.05, 0.0])
    m.torus(T(*(hang + np.array([0, 0, 0.07]))) @ Ry(90), 0.06, 0.014, tag(FIT), n=14, k=5)
    m.torus(T(*(hang + np.array([0, 0, 0.18]))), 0.05, 0.013, tag(FIT), n=14, k=5)
    point(m, hang + np.array([0, 0, 0.36]), (0, 0, -1), 0.07, 0.1, 0.1, GEM, n=6)
    m.pyramid(T(*(hang + np.array([0, 0, 0.36]))), regular(6, 0.07, PI / 6), 0.0, 0.12, tag(GEM), cap=False)
    eye(m, 0.46, cap=False, collar="none", shaft="knot", grip="wrap", pommel="none")
    return body(-0.42, 0.42, 0.46, 0.46, 0.44)


def dreamroot(m, rng):
    """Roots knotted round a core, glowing bulbs caught in the knot."""
    ring_x(m, [(0.36, -1.2), (0.42, -1.14), (0.44, -0.9), (0.4, 0.8), (0.3, 0.95), (0.0, 1.0)], HEAD, 18)
    t = np.linspace(0, 2 * PI, 90)
    p, q = 2, 3
    rr = 0.48 + 0.13 * np.cos(q * t)
    path = np.column_stack([0.82 * np.sin(q * t) * 0.95 - 0.02, rr * np.cos(p * t), rr * np.sin(p * t)])
    tube(m, path, np.full(len(t), 0.1), HEAD, k=8)
    for x, a, r in ((-0.55, 0.4, 0.13), (0.1, -0.5, 0.15), (0.55, 0.3, 0.12), (-0.2, 1.5, 0.11), (0.35, -1.6, 0.1)):
        rad = np.array([0.0, np.sin(a), -np.cos(a)])
        _ball(m, np.array([x, 0, 0]) + rad * 0.5, r, ACCENT, n=12, rings=7)
    hoop(m, regular(14, 0.44), -0.98, 0.12, FIT)
    eye(m, 0.55, cap=False, collar="band", shaft="twist", grip="wrap", pommel="gem")
    return body(-0.45, 0.45, 0.6, 0.6, 0.38)


def goldenwood(m, rng):
    """A finely turned golden-wood mallet with gold bands, gold leaves
    sprouting off its top."""
    R, L = 0.5, 1.2
    ring_x(m, [(R * 0.86, -L), (R * 0.98, -L + 0.05), (R, -L + 0.14), (R * 0.9, -L + 0.24), (R * 0.92, -0.55),
               (R * 1.04, -0.3), (R * 1.06, 0.0), (R * 1.04, 0.3), (R * 0.92, 0.55), (R * 0.9, L - 0.24), (R, L - 0.14),
               (R * 0.98, L - 0.05), (R * 0.86, L)], HEAD, 24)
    for x in (-L + 0.24, L - 0.24):
        ring_x(m, [(R * 0.89, x - 0.06), (R * 0.97, x - 0.035), (R * 0.97, x + 0.035), (R * 0.89, x + 0.06)], FIT, 24)
    for at, d in (((0.42, -0.08, -0.47), (0.5, -0.4, -1.0)), ((0.55, 0.1, -0.45), (0.6, 0.5, -0.8))):
        at = np.array(at)
        d = unit(d)
        tip = at + d * 0.3
        tube(m, [at, at + d * 0.15, tip], [0.035, 0.028, 0.02], ACCENT, k=6)
        for j, (off, L_) in enumerate(((0.12, 0.32), (0.22, 0.36), (0.3, 0.3))):
            sgn = 1 if j % 2 else -1
            base = at + d * off
            dd = unit(d + sgn * 0.8 * unit(np.cross(d, [1.0, 0.0, 0.0])) + np.array([0.3, 0, 0]))
            _leaf_at(m, base, dd, L_ * 1.3, 0.2, ACCENT, bend=0.12 * sgn, depth=0.025)
    eye(m, R * 1.06, collar="band", shaft="round", grip="ridged", pommel="knob")
    return body(-0.45, 0.45, R, R, R * 0.86)


def voidwood(m, rng):
    """A black wood head broken in two, a violet orb of the void hanging in
    the gap, soulsteel straps holding the halves, shards drifting round."""
    lump(m, -1.22, 0.28, 0.56, rng, sides=8, rings=5, jag=0.08, rounding=0.15, flat=True)
    lump(m, 0.78, 1.28, 0.48, rng, sides=8, rings=4, jag=0.12, rounding=0.3, flat=True)
    _ball(m, (0.53, 0.0, 0.0), 0.24, ACCENT, n=16, rings=9)
    for z in (-0.5, 0.5):
        m.prism(T(0, 0, z) @ X, chamfered_rect(0.04, 0.16, 0.015), [(0.22, 0.0), (1.05, 0.0)], tag(FIT))
    for k in range(5):
        a = 2 * PI * k / 5 + 0.3
        c = np.array([0.53, np.cos(a) * 0.36, np.sin(a) * 0.36])
        f = T(*c) @ Rz(rng.uniform(0, 360)) @ Rx(rng.uniform(0, 360))
        facet_lathe(m, f, [(0.0, -0.08, 0), (0.045, 0.0, 0.5), (0.0, 0.08, 0)], 4, tag(HEAD), caps=(False, False))
    eye(m, 0.54, cap=True, collar="band", shaft="oct", grip="ridged", pommel="spike")
    return body(-0.45, 0.25, 0.54, 0.54, 0.45)


# ---------------------------------------------------------------- tables


for _fn in (birch, bamboo, cherrywood, willow, bone, shell, leather, palmwood, ebonwood, hide, feather, fur, autumnwood,
            pearl, vinewood, mosswood, chitin, amber, slime, petrifiedwood, blossomwood, thornwood, funguswood,
            mushroomwood, rootwood, twistedvine, coralscale, shellplate, amberwood, ancientwood, wyvernscale,
            serpentscale, basiliskhide, chimeraplate, spiritwood, crystalbark, leviathanscale, phoenixplume,
            abyssalscale, spellwood, witchwood, dreamroot, goldenwood, voidwood):
    designs.DESIGNS[_fn.__name__] = _fn

designs.LOOKS.update({
    "birch": {"accent": "ebonwood"},
    "cherrywood": {"accent": "petal"},
    "willow": {"accent": "greenleaf"},
    "shell": {"accent": "pearl"},
    "leather": {"head": "leather_slab"},
    "palmwood": {"accent": "greenleaf"},
    "hide": {"accent": "leather_slab"},
    "autumnwood": {"accent": "autumnleaf"},
    "pearl": {"accent": "shell"},
    "vinewood": {"accent": "greenleaf"},
    "mosswood": {"accent": "moss"},
    "blossomwood": {"accent": "petal"},
    "thornwood": {"accent": "cherrywood"},
    "funguswood": {"accent": "glowcap"},
    "mushroomwood": {"accent": "birch"},
    "twistedvine": {"accent": "greenleaf"},
    "coralscale": {"accent": "coral"},
    "rootwood": {"accent": "ancientwood"},
    "amberwood": {"accent": "amber"},
    "ancientwood": {"accent": "greenleaf"},
    "wyvernscale": {"accent": "bone"},
    "serpentscale": {"accent": "ruby", "gem": "topaz", "gem_glow": 0.4},
    "basiliskhide": {"gem": "topaz", "gem_glow": 0.6},
    "chimeraplate": {"accent": "bone"},
    "spiritwood": {"accent": "sapphire", "accent_glow": 1.0, "gem": "sapphire", "gem_glow": 0.6},
    "crystalbark": {"gem": "amethyst", "gem_glow": 0.6},
    "leviathanscale": {"accent": "sapphire", "accent_glow": 0.3, "gem": "sapphire", "gem_glow": 0.5},
    "phoenixplume": {"gem": "ruby", "gem_glow": 0.6},
    "spellwood": {"accent": "gold", "accent_glow": 0.7},
    "witchwood": {"gem": "amethyst", "gem_glow": 0.9},
    "dreamroot": {"accent": "dreambulb", "gem": "opal", "gem_glow": 0.6},
    "goldenwood": {"accent": "gold"},
    "voidwood": {"accent": "void", "accent_glow": 1.0},
})

designs.FITTINGS.update({
    "birch": ("hide", None),
    "bamboo": ("hide", None),
    "cherrywood": ("gold", None),
    "willow": ("leather_slab", None),
    "bone": ("hide", "bone"),
    "shell": ("silver", "balsa"),
    "leather": ("orichalcum", "oak"),
    "palmwood": ("rust", None),
    "ebonwood": ("silver", None),
    "hide": ("ebonwood", "pine"),
    "feather": ("silver", "birch"),
    "fur": ("oak", "pine"),
    "autumnwood": ("steel", None),
    "pearl": ("silver", "ebonwood"),
    "vinewood": ("rust", None),
    "mosswood": ("mushroomwood", "birch"),
    "chitin": ("soulsteel", "ebonwood"),
    "amber": ("cherrywood", "oak"),
    "slime": ("steel", "pine"),
    "petrifiedwood": ("meteorite", None),
    "blossomwood": ("gold", "cherrywood"),
    "thornwood": ("rust", None),
    "funguswood": ("mithril", "oak"),
    "mushroomwood": ("gold", "birch"),
    "rootwood": ("orichalcum", "willow"),
    "twistedvine": ("violetpetal", None),
    "coralscale": ("gold", "balsa"),
    "shellplate": ("silver", "palmwood"),
    "amberwood": ("gold", None),
    "ancientwood": ("guardianiron", None),
    "wyvernscale": ("mithril", "ebonwood"),
    "serpentscale": ("gold", "ebonwood"),
    "basiliskhide": ("gold", "ebonwood"),
    "chimeraplate": ("orichalcum", "oak"),
    "spiritwood": ("silver", None),
    "crystalbark": ("mithril", None),
    "leviathanscale": ("mithril", "willow"),
    "phoenixplume": ("gold", "cherrywood"),
    "abyssalscale": ("soulsteel", "soulsteel"),
    "spellwood": ("gold", None),
    "witchwood": ("soulsteel", None),
    "dreamroot": ("silver", "moonwood"),
    "goldenwood": ("gold", None),
    "voidwood": ("soulsteel", "soulsteel"),
})
