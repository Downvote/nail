"""The stone and metal hammers added with tools/catalogue.py
(tools/maps/fam_stonemetal.py paints their heads). The common ones are
plain tools: a knapped fieldstone maul, a forged sledge, a planishing
hammer, slate slabs strapped into a wedge, a basalt column, a machinist's
brass hammer. The rarer ones grow into one-off pieces: a geode sliced to
show its crystals, a clockwork head, a stone cage round a soul gem, a
meteor caught in a forged claw, a comet trailing its tail.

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
    rivet,
    side_at,
    spike,
    star3d,
    surface,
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
    WOOD,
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


def rrect(hz: float, hy: float, r: float, n: int = 3) -> np.ndarray:
    """A rectangle (half sizes: up, sideways) with round corners, anticlockwise."""
    pts = []
    for cx, cy, a0 in ((hz - r, hy - r, 0.0), (-hz + r, hy - r, PI / 2), (-hz + r, -hy + r, PI),
                       (hz - r, -hy + r, 1.5 * PI)):
        for a in np.linspace(a0, a0 + PI / 2, n + 1):
            pts.append((cx + r * np.cos(a), cy + r * np.sin(a)))
    return np.array(pts)


def ellipse(hz: float, hy: float, k: int = 20) -> np.ndarray:
    a = np.linspace(0, 2 * PI, k, endpoint=False)
    return np.column_stack([np.cos(a) * hz, np.sin(a) * hy])


def cheek(sy: int, x: float = 0.0, off: float = 0.0, z: float = 0.0) -> np.ndarray:
    """A frame on the side of the head facing sy (+1 or -1), `off` out from
    the middle: local x along the head (mirrored on the -Y side), local y
    up, local z out of the cheek."""
    return T(x, sy * off, z) @ Rx(-90 * sy) @ (Rz(180) if sy < 0 else np.eye(4))


def block(m, x0: float, x1: float, hz: float, hy: float, c: float, rng, *, inner: int = 3, jag: float = 0.0,
          bulge: float = 0.0, bevel: float = 0.08, ends: float = 0.88, region: int = HEAD, frame=X) -> list:
    """A block along the head from x0 to x1: chamfered sections (c), every
    corner jittered by jag, swelling by bulge in the middle, its faces
    shrunk to `ends` over `bevel` (the edges knocked off). Returns its
    sections [(x, section)]."""
    base = chamfered_rect(hz, hy, c)
    stations = [x0] + list(np.linspace(x0 + bevel, x1 - bevel, inner + 2)) + [x1]
    out, loops = [], []
    for i, x in enumerate(stations):
        t = (x - x0) / (x1 - x0) * 2 - 1
        k = 1 + bulge * (1 - t * t)
        if i in (0, len(stations) - 1):
            k *= ends
        sec = base * k * (1 + jag * rng.uniform(-1, 1, (len(base), 1)))
        out.append((x, sec))
        loops.append(xs(sec, x))
    m.loft(frame, loops, tag(region), caps=(False, False), flat=True)
    m.polygon(frame, loops[0][::-1], tag(region))
    m.polygon(frame, loops[-1], tag(region))
    return out


def cushion(m, at, n, r: float, h: float, region: int, k: int = 9) -> None:
    """A low dome (a tuft of moss, a blob of wax) standing on a surface
    at `at`, facing n, its foot sunk a little."""
    prof = [(r, -0.03), (r, 0.0), (r * 0.9, h * 0.45), (r * 0.6, h * 0.85), (0.0, h)]
    m.lathe(aim(at, n), prof, k, tag(region), caps=(True, False))


def tuft(m, at, n, r: float, h: float, rng, region: int = ACCENT) -> None:
    """A tuft of moss: a low ragged pad lying on the surface at `at`."""
    lump(m, -0.04, h, r, rng, sides=8, rings=3, jag=0.3, rounding=0.75, region=region, flat=False,
         frame=aim(at, n))


def on_lump(rings, x: float, ang: float, lift: float = 0.0) -> tuple[np.ndarray, np.ndarray]:
    """A point on a lump's surface at x, `ang` round it (0 up, toward +Y),
    and the way out there."""
    r = surface(rings, x, ang) + lift
    d = np.array([0.0, np.sin(ang), -np.cos(ang)])
    return np.array([x, 0.0, 0.0]) + d * r, d


def gear_outline(R: float, n: int, depth: float = 0.06) -> np.ndarray:
    """A cog's outline: n teeth on a wheel of radius R."""
    pts = []
    for k in range(n):
        a = 2 * PI * k / n
        for da, r in ((-0.56, R - depth), (-0.3, R), (0.3, R), (0.56, R - depth)):
            ang = a + da * PI / n
            pts.append((np.cos(ang) * r, np.sin(ang) * r))
    return np.array(pts)


def frame_of(at, x_dir, z_dir) -> np.ndarray:
    """A frame at `at` with local x along x_dir and local z along z_dir
    (made square to x)."""
    x = unit(x_dir)
    z = np.asarray(z_dir, float)
    z = unit(z - x * (x @ z))
    f = np.eye(4)
    f[:3, 0], f[:3, 1], f[:3, 2], f[:3, 3] = x, np.cross(z, x), z, at
    return f


def resample(path, step: float) -> np.ndarray:
    P = np.asarray(path, float)
    d = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
    s = np.arange(0.0, d[-1] + 1e-9, step)
    return np.column_stack([np.interp(s, d, P[:, k]) for k in range(3)])


def chain(m, path, region: int = FIT, R: float = 0.075, r: float = 0.017, step: float = 0.1) -> None:
    """A chain along a path: oval links, each turned a quarter from the last."""
    P = resample(path, step)
    for i in range(len(P) - 1):
        a, b = P[i], P[i + 1]
        d = unit(b - a)
        ref = np.array([0.0, 0.0, 1.0]) if abs(d[2]) < 0.9 else np.array([0.0, 1.0, 0.0])
        n = unit(np.cross(d, ref))
        if i % 2:
            n = unit(np.cross(d, n))
        f = frame_of((a + b) / 2, d, n) @ np.diag([1.45, 1.0, 1.0, 1.0])
        m.torus(f, R, r, tag(region), n=8, k=4)


def curl(start, e1, e2, L: float, turns: float, n: int = 16) -> np.ndarray:
    """A path that sets off from `start` along e1 and curls up toward e2,
    tighter and tighter, like a fern's head or a tentacle's tip."""
    pts = [np.asarray(start, float)]
    ang = 0.0
    ds = L / n
    e1, e2 = unit(e1), unit(e2)
    for i in range(n):
        t = (i + 0.5) / n
        ang = turns * 2 * PI * t ** 2
        step = ds * (1 - 0.55 * t)
        pts.append(pts[-1] + step * (np.cos(ang) * e1 + np.sin(ang) * e2))
    return np.array(pts)


def flame_outline(r: float, H: float) -> np.ndarray:
    """A flame's outline (x across, y up): a round bulb drawn up into a tip
    that bends like a flicker, bulb's middle at the origin."""
    ys = np.linspace(-r, H, 16)
    w = np.where(ys < 0, r * np.sqrt(np.clip(1 - (ys / r) ** 2, 0, 1)), r * np.clip(1 - ys / H, 0, 1) ** 1.25)
    w = w * (1 + 0.12 * np.sin(np.clip(ys, 0, None) / H * 2.2 * PI) * (ys > 0))
    xc = 0.44 * r * np.sin(np.clip(ys / H, 0, 1) * PI * 1.2) * np.clip(ys / H, 0, 1)
    left = np.column_stack([xc - w, ys])
    right = np.column_stack([xc + w, ys])
    return np.vstack([right[:-1], left[::-1][:-1]])


# ---------------------------------------------------------------- common


def stone(m, rng):
    """A fieldstone maul: a squarish block knapped flat, its corners knocked
    off, an iron band round it in front of the eye."""
    secs = block(m, -1.28, 1.2, 0.6, 0.5, 0.17, rng, inner=3, jag=0.06, bulge=0.04, bevel=0.1, ends=0.86)
    x, sec = secs[2]
    hoop(m, sec * 1.04, x + 0.02, 0.2, FIT)
    eye(m, 0.6, collar="none", pommel="none")
    return body(-0.5, 0.5, 0.52, 0.62, 0.45)


def iron(m, rng):
    """A plain forged sledge: square in section, drawn in toward both faces,
    swelling round the eye, four rivets in each cheek."""
    sec = chamfered_rect(0.48, 0.42, 0.07)
    steps = [(0.86, -1.28), (0.94, -1.24), (0.97, -1.15), (0.92, -0.62), (1.0, -0.36), (1.0, 0.36), (0.92, 0.62),
             (0.97, 1.15), (0.94, 1.24), (0.86, 1.28)]
    m.loft(X, [xs(sec, x, s) for s, x in steps], tag(HEAD), flat=True)
    for sy in (-1, 1):
        for x in (-0.95, 0.95):
            for z in (-0.28, 0.28):
                rivet(m, (x, sy * 0.42 * 0.955, z), (0, sy, 0), s=1.15)
    eye(m, 0.48, collar="band", pommel="knob")
    return body(-0.36, 0.36, 0.42, 0.48, 0.4)


def copper(m, rng):
    """A planishing hammer: a crowned round face, a slim round body with a
    raised seam either side of the eye, a domed crown at the back."""
    prof = [(0.0, -1.33), (0.18, -1.318), (0.32, -1.275), (0.4, -1.2), (0.42, -1.1), (0.41, -1.0), (0.33, -0.8),
            (0.31, -0.55), (0.36, -0.42), (0.38, -0.36), (0.38, 0.36), (0.36, 0.42), (0.31, 0.55), (0.3, 0.85),
            (0.34, 1.0), (0.36, 1.1), (0.33, 1.2), (0.24, 1.27), (0.0, 1.3)]
    m.lathe(X, prof, 22, tag(HEAD), caps=(False, False))
    for x in (-0.66, 0.7):
        ring_x(m, [(0.29, x - 0.05), (0.345, x - 0.03), (0.345, x + 0.03), (0.29, x + 0.05)], HEAD, 22)
    eye(m, 0.38, collar="band", pommel="knob")
    return body(-0.36, 0.36, 0.38, 0.38, 0.42)


def sandstone(m, rng):
    """A sandstone block worn round by the wind: every edge rounded, the
    faces worn back, two harder beds standing proud of the softer stone
    as ledges round it."""
    sec = rrect(0.56, 0.47, 0.17, 3)
    m.loft(X, [xs(sec, -1.27, 0.84), xs(sec, -1.22, 0.95), xs(sec, -1.1), xs(sec, 1.02), xs(sec, 1.13, 0.95),
               xs(sec, 1.19, 0.84)], tag(HEAD))
    for zc, th in ((-0.24, 0.1), (0.2, 0.08)):
        bed = rrect(th / 2, 0.5, th / 2 * 0.9, 2)
        x0, x1 = -1.14 + rng.uniform(0, 0.06), 1.06 - rng.uniform(0, 0.06)
        m.prism(T(0, 0, zc) @ X, bed, [(x0, 0.03), (x0 + 0.06, 0.0), (x1 - 0.06, 0.0), (x1, 0.03)], tag(HEAD))
    eye(m, 0.56, collar="band", pommel="knob")
    return body(-0.5, 0.5, 0.5, 0.56, 0.45)


def limestone(m, rng):
    """A chalky block dressed with a chisel: broad bevels round the face,
    the back drawn to a blunt chisel edge, the handle wedged through its
    top with a wooden wedge."""
    hz, hy = 0.56, 0.46
    secs = [(-1.28, chamfered_rect(hz - 0.15, hy - 0.15, 0.08)), (-1.13, chamfered_rect(hz, hy, 0.15)),
            (0.5, chamfered_rect(hz, hy, 0.15)), (1.12, chamfered_rect(0.2, hy - 0.04, 0.07)),
            (1.2, chamfered_rect(0.12, hy - 0.1, 0.04))]
    m.loft(X, [xs(s, x) for x, s in secs], tag(HEAD), flat=True)
    eye(m, hz, collar="band", pommel="none")
    wedge = np.array([[-0.2, -0.03], [0.2, -0.03], [0.17, 0.05], [-0.17, 0.05]])
    m.extrude(side_at(0.0, 0.0, -hz), wedge, 0.06, tag(WOOD))
    return body(-0.5, 0.5, hy, hz, 0.4)


def slate(m, rng):
    """Slabs of slate stacked side by side and strapped into a flat wedge
    head with two iron bands."""
    n, th = 5, 0.15
    prof_x = [-1.28, -0.3, 0.7, 1.2, 1.28]
    prof_h = [0.52, 0.5, 0.33, 0.14, 0.0]
    for i in range(n):
        y = (i - (n - 1) / 2) * th
        k = 1 - 0.07 * abs(i - 2)
        j = rng.uniform(-0.035, 0.035, 9)
        x0 = -1.28 + rng.uniform(0, 0.04)
        poly = np.array([[x0, -0.52 * k + j[0]], [-0.3, -0.5 * k + j[1]], [0.7, -0.33 * k + j[2]],
                         [1.2 - rng.uniform(0, 0.05), -0.14 * k + j[3]], [1.28 - rng.uniform(0, 0.06), j[4] * 0.5],
                         [1.2 - rng.uniform(0, 0.05), 0.14 * k + j[5]], [0.7, 0.33 * k + j[6]],
                         [-0.3, 0.5 * k + j[7]], [x0, 0.52 * k + j[8]]])
        m.extrude(side_at(y), np.array(designs.chamfer_poly(poly, 0.025)), th * 0.95, tag(HEAD), bevel=0.012)
    for x in (-0.55, 0.42):
        h = float(np.interp(x, prof_x, prof_h))
        hoop(m, chamfered_rect(h + 0.01, n * th / 2 + 0.01, 0.03), x, 0.15, FIT)
    eye(m, 0.5, collar="band", pommel="knob")
    return body(-0.55, 0.45, n * th / 2, 0.5, 0.42)


def basalt(m, rng):
    """A basalt column on its side, six-sided, in two drums broken across a
    joint and set a little out of line; an iron collar round the eye."""
    R = 0.58
    for x0, x1, turn, dz in ((-1.28, 0.44, 0.0, 0.0), (0.5, 1.2, rng.uniform(0.05, 0.1), rng.uniform(-0.03, 0.03))):
        sec = regular(6, R, turn) * (1 + 0.03 * rng.uniform(-1, 1, (6, 1)))
        m.prism(T(0, 0, dz) @ X, sec, [(x0, 0.07), (x0 + 0.04, 0.02), (x0 + 0.08, 0.0), (x1 - 0.08, 0.0),
                                       (x1 - 0.04, 0.02), (x1, 0.07)], tag(HEAD))
    hoop(m, regular(6, R, 0.0), -0.04, 0.44, FIT)
    eye(m, R, cap=False, collar="band", pommel="knob")
    return body(-0.3, 0.3, R * 0.87, R, 0.5)


def bronze(m, rng):
    """A cast bronze hammer: a round face on a ribbed neck, an octagonal
    middle with a round boss cast on each cheek, and a short ball peen."""
    ring_x(m, [(0.36, -1.3), (0.42, -1.26), (0.44, -1.16), (0.4, -1.05), (0.3, -0.95), (0.3, -0.42)], HEAD, 22)
    for x in np.linspace(-0.86, -0.52, 4):
        ring_x(m, [(0.3, x - 0.045), (0.352, x - 0.02), (0.352, x + 0.02), (0.3, x + 0.045)], HEAD, 22)
    head_section(m, regular(8, 0.46, PI / 8), -0.44, 0.44, HEAD, 0.05, 0.05)
    for sy in (-1, 1):
        m.lathe(T(0, sy * 0.41, 0) @ Rx(-90 * sy), [(0.25, 0.0), (0.25, 0.04), (0.21, 0.09), (0.11, 0.125),
                                                    (0.0, 0.135)], 16, tag(HEAD), caps=(False, False))
    m.lathe(X, [(0.3, 0.42), (0.25, 0.58), (0.24, 0.74), (0.3, 0.86), (0.35, 0.96), (0.36, 1.03), (0.32, 1.12),
                (0.2, 1.19), (0.0, 1.22)], 20, tag(HEAD), caps=(False, False))
    eye(m, 0.425, cap=False, collar="band", pommel="knob")
    return body(-0.44, 0.44, 0.425, 0.425, 0.43)


def brass(m, rng):
    """A machinist's brass hammer: a turned body with machined rings, a
    faced cap screwed onto each end, flats on the caps for a spanner."""
    prof = [(0.33, -1.0), (0.36, -0.97), (0.36, -0.77), (0.335, -0.75), (0.335, -0.7), (0.36, -0.68),
            (0.36, -0.5), (0.385, -0.46), (0.385, 0.46), (0.36, 0.5), (0.36, 0.68), (0.335, 0.7), (0.335, 0.75),
            (0.36, 0.77), (0.36, 0.97), (0.33, 1.0)]
    ring_x(m, prof, HEAD, 24)
    m.lathe(X, [(0.36, -1.3), (0.405, -1.27), (0.405, -1.03), (0.37, -0.98)], 12, tag(FIT), flat=True)
    m.lathe(X, [(0.37, 0.98), (0.4, 1.02), (0.4, 1.18), (0.35, 1.22)], 12, tag(FIT), flat=True)
    for x in (-1.0, 1.0):  # the threads' run-out
        ring_x(m, [(0.33, x - 0.025), (0.375, x), (0.33, x + 0.025)], FIT, 24)
    eye(m, 0.385, cap=False, collar="band", pommel="knob")
    return body(-0.46, 0.46, 0.385, 0.385, 0.4)


def mossstone(m, rng):
    """A mossy stone: a rounded lump with tufts of moss on its crown and in
    its hollows, a vine wound round it, leafing as it goes."""
    secs = lump(m, -1.26, 1.18, 0.6, rng, sides=10, rings=6, jag=0.09, rounding=0.4, squash=(1.0, 0.88))
    for _ in range(7):
        x = rng.uniform(-1.0, 1.0)
        a = rng.uniform(-1.3, 1.3)
        at, d = on_lump(secs, x, a, -0.01)
        tuft(m, at, d, rng.uniform(0.16, 0.26), rng.uniform(0.04, 0.07), rng)
    t = np.linspace(0, 1, 34)
    path = []
    for tt in t:
        x = -1.0 + 2.0 * tt
        a = 3 * PI * tt + 0.4
        at, _ = on_lump(secs, x, a, 0.025)
        path.append(at)
    tube(m, path, [0.035] * len(path), FIT, k=6)
    for i in range(3, len(path) - 2, 5):
        d = unit(path[i + 1] - path[i - 1])
        out = unit(path[i] - np.array([path[i][0], 0.0, 0.0]))
        f = frame_of(path[i], unit(np.cross(out, d) + 0.5 * d), out)
        blade(m, f, leaf(0.18, 0.09, 7), 0.02, tag(FIT), edge=0.8)
    eye(m, 0.58, cap=False, collar="none", pommel="none")
    return body(-0.5, 0.5, 0.53, 0.6, 0.45)


def rustyiron(m, rng):
    """A pitted old sledge, its edges flaked away, and a band round it
    knocked askew and bent."""
    hz, hy = 0.5, 0.42
    block(m, -1.26, 1.26, hz, hy, 0.1, rng, inner=5, jag=0.05, bulge=-0.03, bevel=0.07, ends=0.9)
    band = chamfered_rect(hz * 1.1, hy * 1.1, 0.13)
    band[2] *= [0.94, 0.95]  # bent in on one corner
    m.prism(T(0.55, 0, 0) @ Ry(90 + 9), band, [(-0.08, 0.025), (-0.06, 0.0), (0.06, 0.0), (0.08, 0.025)], tag(FIT))
    eye(m, hz, collar="none", pommel="none")
    return body(-0.4, 0.4, hy, hz, 0.42)


def platinum(m, rng):
    """A sleek hammer: a small round face on a fluted neck, an oval body,
    drawn out behind to a slim tapered peen."""
    a = np.linspace(0, 2 * PI, 36, endpoint=False)
    loops = []
    for x, hz, hy, fl in ((-1.3, 0.32, 0.32, 0), (-1.26, 0.38, 0.38, 0), (-1.12, 0.38, 0.38, 0), (-1.0, 0.3, 0.3, 0),
                          (-0.9, 0.27, 0.27, 1), (-0.6, 0.27, 0.27, 1), (-0.48, 0.32, 0.3, 0.4),
                          (-0.38, 0.4, 0.33, 0), (0.38, 0.4, 0.33, 0), (0.7, 0.3, 0.25, 0), (1.05, 0.2, 0.16, 0),
                          (1.3, 0.12, 0.1, 0), (1.36, 0.06, 0.05, 0)):
        k = 1 + 0.08 * fl * np.cos(12 * a)
        loops.append(np.column_stack([np.cos(a) * hz * k, np.sin(a) * hy * k, np.full(len(a), x)]))
    m.loft(X, loops, tag(HEAD))
    eye(m, 0.4, cap=False, collar="band", pommel="knob")
    return body(-0.38, 0.38, 0.33, 0.4, 0.38)


def plating(m, rng):
    """A boxy hammer built of plate: a box head, a plate riveted onto each
    half of each cheek in rows, angle guards over its eight corners."""
    hz, hy = 0.5, 0.42
    head_section(m, chamfered_rect(hz, hy, 0.03), -1.24, 1.24, HEAD, 0.02, 0.02)
    for sy in (-1, 1):
        for x0, x1 in ((-0.98, -0.08), (0.08, 0.98)):
            m.extrude(cheek(sy, (x0 + x1) / 2, hy), chamfered_rect((x1 - x0) / 2, hz - 0.07, 0.03), 0.05, tag(HEAD),
                      bevel=0.01)
            for x in np.linspace(x0 + 0.1, x1 - 0.1, 4):
                for z in (-hz + 0.14, hz - 0.14):
                    rivet(m, (x, sy * (hy + 0.022), z), (0, sy, 0), s=0.8)
    for su in (-1, 1):
        for ss in (-1, 1):
            o = 0.04
            L = np.array([[su * (hz + o), ss * (hy + o)], [su * (hz + o), ss * (hy - 0.2)], [su * hz, ss * (hy - 0.2)],
                          [su * hz, ss * hy], [su * (hz - 0.2), ss * hy], [su * (hz - 0.2), ss * (hy + o)]])
            for x0, x1 in ((-1.27, -1.0), (1.0, 1.27)):
                m.prism(X, L, bevelled(x0, x1, 0.01, 0.01), tag(FIT))
    eye(m, hz, collar="band", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.45)


def dunestone(m, rng):
    """A ventifact: a stone carved by blowing sand, blunt where the wind
    struck it, drawn out behind to a keel, ripples worn across its sides."""
    a = np.linspace(0, 2 * PI, 28, endpoint=False)
    up, sd = np.cos(a), np.sin(a)
    loops = []
    for x in np.linspace(-1.28, 1.25, 31):
        t = (x + 1.28) / 2.53
        blunt = 1 - 0.16 * (1 - min(1.0, (x + 1.28) / 0.16)) ** 2
        hz = 0.56 * (1 - 0.55 * t ** 1.6) * blunt
        hy = 0.48 * (1 - 0.62 * t ** 1.3) * blunt
        e = 0.65
        u = np.sign(up) * np.abs(up) ** e * hz
        v = np.sign(sd) * np.abs(sd) ** e * hy
        v = v * (1 - 0.3 * np.clip(up, 0, 1) ** 2) * (1 + 0.045 * np.sin(x * 14.0) * np.abs(sd))
        loops.append(np.column_stack([u, v, np.full(len(a), x)]))
    m.loft(X, loops, tag(HEAD))
    eye(m, 0.46, cap=False, collar="band", pommel="flare")
    return body(-0.4, 0.4, 0.42, 0.5, 0.45)


# ---------------------------------------------------------------- rare


def geode(m, rng):
    """A geode sliced flat on both cheeks: a crusted rind round its crown,
    ends and belly, the cut faces showing its agate and the crystals
    inside, points growing out of the cut, a gold band at either end."""
    sides, rings, cut = 16, 8, 0.23
    base = np.linspace(0, 2 * PI, sides, endpoint=False)
    loops, secs = [], []
    for t in np.linspace(-1, 1, rings):
        x = -1.25 + (t + 1) / 2 * 2.43
        r = 0.66 * np.sqrt(max(1 - 0.5 * t * t, 0.05))
        a = base + rng.uniform(-0.2, 0.2, sides) * (2 * PI / sides)
        rr = r * (1 + 0.07 * rng.uniform(-1, 1, sides))
        sec = np.column_stack([np.cos(a) * rr, np.clip(np.sin(a) * rr, -cut, cut)])
        secs.append((x, sec))
        loops.append(xs(sec, x))
    m.loft(X, loops, tag(HEAD), caps=(False, False), flat=True)
    m.polygon(X, loops[0][::-1], tag(HEAD))
    m.polygon(X, loops[-1], tag(HEAD))
    for sy in (-1, 1):
        for _ in range(5):
            at = np.array([rng.uniform(-0.35, 0.65), sy * (cut - 0.04), rng.uniform(-0.22, 0.22)])
            d = unit([rng.normal(0, 0.4), sy, rng.normal(0, 0.4)])
            r = rng.uniform(0.045, 0.08)
            point(m, at, d, r, rng.uniform(0.03, 0.1), r * 1.5, ACCENT)
    for i in (1, rings - 2):
        x, sec = secs[i]
        hoop(m, sec * 1.02, x, 0.16, FIT)
    eye(m, 0.6, cap=False, collar="band", pommel="gem")
    return body(-0.5, 0.5, cut, 0.62, 0.42)


def ruinstone(m, rng):
    """Temple blocks fitted in two courses, worn and a little out of true,
    moss in their joints and on top."""
    courses = [(-0.6, -0.01, [(-1.26, -0.12), (-0.08, 1.16)]), (0.01, 0.6, [(-1.28, -0.62), (-0.58, 0.58), (0.62, 1.2)])]
    for z0, z1, spans in courses:
        for x0, x1 in spans:
            hz = (z1 - z0) / 2 - 0.005
            hy = 0.5 + rng.uniform(-0.03, 0.03)
            f = T(0, rng.uniform(-0.02, 0.02), (z0 + z1) / 2 + rng.uniform(-0.01, 0.01)) @ Rx(rng.uniform(-1.5, 1.5)) @ X
            m.prism(f, chamfered_rect(hz, hy, 0.05), bevelled(x0, x1, 0.04, 0.04), tag(HEAD))
    for x, sy in ((-0.1, 1), (0.6, -1), (-0.6, 1), (0.6, 1)):  # moss where the blocks meet
        tuft(m, np.array([x + rng.uniform(-0.05, 0.05), sy * 0.5, rng.uniform(-0.05, 0.05)]), (0, sy, -0.15),
             rng.uniform(0.13, 0.19), 0.045, rng)
    for x, y in ((-0.1, 0.12), (-0.8, -0.25), (0.8, 0.2)):
        tuft(m, np.array([x, y, -0.6]), (rng.normal(0, 0.15), rng.normal(0, 0.15), -1), rng.uniform(0.17, 0.24),
             0.05, rng)
    eye(m, 0.6, cap=False, collar="band", pommel="knob")
    return body(-0.58, 0.58, 0.5, 0.6, 0.48)


def flowerstone(m, rng):
    """A rounded stone with flowers growing out of its top: stems and
    leaves, five-petalled flowers with gold hearts."""
    block(m, -1.25, 1.15, 0.52, 0.46, 0.16, rng, inner=3, jag=0.03, bulge=0.05, bevel=0.1, ends=0.86)
    for x, y, h, lean in ((-0.82, 0.12, 0.3, -0.5), (-0.45, -0.16, 0.42, -0.25), (-0.1, 0.1, 0.5, 0.0),
                          (0.3, -0.12, 0.4, 0.2), (0.62, 0.14, 0.34, 0.35), (0.9, -0.08, 0.24, 0.6)):
        b = np.array([x, y, -0.45])
        top = b + np.array([lean * h, rng.normal(0, 0.1), -h - 0.05])
        t = np.linspace(0, 1, 6)
        path = [b + (top - b) * tt + np.array([0.0, 0.05 * np.sin(PI * tt), 0.0]) for tt in t]
        tube(m, path, [0.034, 0.03, 0.027, 0.025, 0.023, 0.02], FIT, k=6)
        axis = unit(path[-1] - path[-2])
        fr = aim(path[-1], axis)
        for k in range(5):
            ang = k * 72 + rng.uniform(-8, 8)
            blade(m, fr @ Rz(ang) @ Ry(-18) @ T(0.03, 0, 0), leaf(0.24, 0.17, 7), 0.02, tag(ACCENT), edge=0.8)
        m.lathe(fr, [(0.06, -0.02), (0.07, 0.01), (0.05, 0.045), (0.0, 0.06)], 8, tag(GEM), caps=(True, False))
        mid = path[2]
        d = unit(path[3] - path[1])
        side = unit(np.cross(d, [0.0, 0.0, 1.0]) + rng.normal(0, 0.2, 3))
        blade(m, frame_of(mid, unit(side - 0.6 * d * -1), unit(np.cross(side, d))), leaf(0.2, 0.08, 7, 0.15),
              0.015, tag(FIT), edge=0.8)
    eye(m, 0.52, cap=False, collar="none", pommel="flare")
    return body(-0.5, 0.5, 0.48, 0.54, 0.4)


def gearplate(m, rng):
    """A clockwork hammer: a dark steel box, brass cogs meshed on each cheek
    on their axles."""
    hz, hy = 0.52, 0.42
    head_section(m, chamfered_rect(hz, hy, 0.08), -1.25, 1.2, HEAD, 0.05, 0.05)
    cogs = [(-0.62, 0.02, 0.36, 12), (-0.09, -0.08, 0.24, 9), (0.31, 0.1, 0.2, 8), (0.82, -0.05, 0.27, 10)]
    for sy in (-1, 1):
        for i, (x, u, R, n) in enumerate(cogs):
            f = cheek(sy, x, hy + 0.02, -u) @ Rz(rng.uniform(0, 360 / n))
            m.extrude(f, gear_outline(R, n, 0.055), 0.05, tag(FIT), bevel=0.008)
            m.torus(f @ T(0, 0, 0.026), R * 0.62, 0.012, tag(FIT), n=20, k=4)
            m.lathe(f @ T(0, 0, 0.02), [(R * 0.24, 0.0), (R * 0.24, 0.025), (R * 0.15, 0.05), (0.0, 0.055)], 10,
                    tag(FIT), caps=(False, False))
    eye(m, hz, collar="band", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.45)


def carbonfiber(m, rng):
    """A modern framing hammer laid up in woven carbon: an octagonal face, a
    waisted neck, a body with broad chamfers sweeping back to a slim tail,
    a fin along its top."""
    secs = [(-1.3, 0.34, 1.0, 1.0), (-1.26, 0.4, 1.0, 1.0), (-1.08, 0.4, 1.0, 1.0), (-0.9, 0.31, 1.0, 1.0),
            (-0.62, 0.3, 1.1, 0.9), (-0.38, 0.42, 1.15, 0.85), (0.38, 0.42, 1.15, 0.85), (0.8, 0.34, 1.0, 0.75),
            (1.25, 0.22, 0.9, 0.6), (1.32, 0.16, 0.8, 0.5)]
    m.loft(X, [xs(regular(8, r, PI / 8) * [su, ss], x) for x, r, su, ss in secs], tag(HEAD), flat=True)
    c = np.cos(PI / 8)

    def top(x):
        return float(np.interp(x, [s[0] for s in secs], [s[1] * s[2] * c for s in secs]))

    fin = [(x, top(x) - 0.03) for x in (-0.25, 0.38, 0.8, 1.24)] + [(1.3, top(1.3) + 0.01), (1.0, top(1.0) + 0.15), (0.55, top(0.55) + 0.12),
                                                (0.1, top(0.1) + 0.04)]
    blade(m, side_at(0.0), np.array(fin), 0.07, tag(HEAD), edge=0.75)
    eye(m, 0.42 * 1.15 * c, cap=False, collar="none", grip="ridged", pommel="none")
    return body(-0.38, 0.38, 0.42 * 0.85 * c, 0.42 * 1.15 * c, 0.4)


def machinealloy(m, rng):
    """An industrial machine of a hammer: a milled block, cooling fins round
    its back, hex bolts in its cheeks, a piston riding on top and a status
    lamp beside it."""
    hz, hy = 0.5, 0.44
    head_section(m, chamfered_rect(hz, hy, 0.06), -0.96, 0.56, HEAD, 0.03, 0.02)
    ring_x(m, [(0.34, -1.3), (0.4, -1.27), (0.4, -1.04), (0.44, -1.0), (0.44, -0.94)], FIT, 20)
    for x in np.linspace(0.62, 1.1, 5):
        head_section(m, chamfered_rect(hz * 0.94, hy * 0.94, 0.06), x - 0.025, x + 0.025, HEAD, 0.008, 0.008)
    head_section(m, chamfered_rect(0.3, 0.26, 0.05), 0.5, 1.2, HEAD, 0.0, 0.03)
    for sy in (-1, 1):
        for x in (-0.75, 0.36):
            for z in (-0.3, 0.3):
                m.prism(cheek(sy, x, hy, z), regular(6, 0.065), [(-0.01, 0.0), (0.045, 0.0), (0.06, 0.012)],
                        tag(FIT))
    up = aim((-0.25, 0.0, -hz), (0, 0, -1))
    m.lathe(up, [(0.15, -0.02), (0.15, 0.17), (0.17, 0.19), (0.17, 0.25), (0.06, 0.26)], 14, tag(FIT),
            caps=(False, True))
    m.lathe(up, [(0.045, 0.25), (0.045, 0.43), (0.09, 0.45), (0.09, 0.52), (0.07, 0.54), (0.0, 0.545)], 12, tag(FIT),
            caps=(False, False))
    m.lathe(aim((0.25, 0.0, -hz), (0, 0, -1)), [(0.09, -0.01), (0.09, 0.03), (0.075, 0.03), (0.075, 0.06),
                                               (0.05, 0.1), (0.0, 0.11)], 10, tag(GEM), caps=(False, False))
    eye(m, hz, cap=False, collar="band", grip="ridged", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.4)


def verdant(m, rng):
    """A stone buried in moss: a round lump under thick cushions, three
    fern fronds arching out of its crown, their tips still curled."""
    secs = lump(m, -1.22, 1.15, 0.6, rng, sides=11, rings=6, jag=0.07, rounding=0.5, flat=False)
    for _ in range(8):
        at, d = on_lump(secs, rng.uniform(-0.95, 0.95), rng.uniform(-1.4, 1.4), -0.03)
        cushion(m, at, d, rng.uniform(0.14, 0.24), rng.uniform(0.06, 0.1), HEAD)
    for phi, x0, L in ((0.6, -0.3, 0.95), (2.4, 0.2, 0.85), (-1.0, 0.45, 0.8)):
        u = np.array([np.cos(phi), np.sin(phi), 0.0])
        b = np.array([x0, 0.0, -0.5])
        path = curl(b, unit(u * 0.45 + [0, 0, -1]), unit(u * 1.0 + [0, 0, 0.6]), L, 0.95, n=14)
        tube(m, path, np.linspace(0.03, 0.008, len(path)), HEAD, k=6)
        for i in range(2, len(path) - 4):
            d = unit(path[i + 1] - path[i - 1])
            w = unit(np.cross(d, [0.0, 0.0, -1.0]))
            nrm = unit(np.cross(w, d))
            size = 0.2 * (1 - i / len(path)) ** 0.7 + 0.03
            for s in (-1, 1):
                f = frame_of(path[i], unit(s * w + 0.4 * d), nrm)
                blade(m, f, leaf(size, size * 0.34, 7), 0.014, tag(HEAD), edge=0.8)
    hoop(m, secs[1][1] * 1.03, secs[1][0] + 0.04, 0.15, FIT)
    eye(m, 0.58, cap=False, collar="band", pommel="none")
    return body(-0.5, 0.5, 0.6, 0.6, 0.42)


def crystalstone(m, rng):
    """A grey stone head split by blue crystals: a fan of shards bursting
    out of its crown, smaller clusters breaking out of each cheek, an iron
    band at the face."""
    secs = block(m, -1.26, 1.18, 0.55, 0.47, 0.14, rng, inner=3, jag=0.06, bevel=0.09, ends=0.86)
    for a in np.linspace(-0.95, 0.95, 5):
        d = unit([np.sin(a), rng.normal(0, 0.15), -np.cos(a)])
        r = 0.09 + 0.05 * (1 - abs(a))
        point(m, np.array([0.3 + 0.3 * np.sin(a), 0.0, -0.4]), d, r, 0.12 + 0.28 * (1 - abs(a)), r * 1.6, ACCENT)
    for sy in (-1, 1):
        for cx, cz in ((-0.55, 0.12), (0.7, -0.15)):
            for _ in range(3):
                d = unit([rng.normal(0, 0.4), sy, rng.normal(-0.2, 0.4)])
                r = rng.uniform(0.055, 0.09)
                at = np.array([cx + rng.normal(0, 0.06), sy * 0.38, cz + rng.normal(0, 0.06)])
                point(m, at, d, r, rng.uniform(0.08, 0.2), r * 1.6, ACCENT)
    hoop(m, secs[1][1] * 1.03, secs[1][0] + 0.05, 0.15, FIT)
    eye(m, 0.55, cap=False, collar="band", pommel="knob")
    return body(-0.5, 0.5, 0.47, 0.55, 0.42)


def livingrock(m, rng):
    """A craggy rock with gold breaking out of it where its vein comes
    through, and two pebbles that have come loose and hang beside it, not
    quite touching."""
    secs = lump(m, -1.25, 1.2, 0.64, rng, sides=9, rings=7, jag=0.15, rounding=0.45)
    for x, a in ((-0.55, 0.3), (-0.2, 1.1), (0.25, -0.2), (0.55, -1.15), (0.85, 0.6), (-0.9, -0.9)):
        at, d = on_lump(secs, x, a, -0.04)
        lump(m, -0.07, 0.11, rng.uniform(0.08, 0.13), rng, sides=6, rings=4, jag=0.3, rounding=0.75,
             region=ACCENT, frame=aim(at, d))
    for sy, x, z in ((1, 1.0, -0.35), (-1, 0.75, -0.55)):
        lump(m, -0.14, 0.14, 0.13, rng, sides=7, rings=4, jag=0.2, rounding=0.7,
             frame=aim((x, sy * 0.78, z), (0.3, sy, -0.5)))
    hoop(m, secs[1][1] * 1.03, secs[1][0] + 0.03, 0.16, FIT)
    eye(m, 0.6, cap=False, collar="band", pommel="knob")
    return body(-0.5, 0.5, 0.64, 0.64, 0.42)


def circuitalloy(m, rng):
    """A sleek hammer: a rounded body flowing into a round face and a short
    tapered back, a ring set into each cheek round a glowing lens, its
    core."""
    secs = [(-1.3, 0.32, 0.32, 0.14), (-1.26, 0.38, 0.38, 0.17), (-1.1, 0.38, 0.38, 0.17), (-0.85, 0.32, 0.3, 0.14),
            (-0.5, 0.46, 0.38, 0.16), (0.5, 0.46, 0.38, 0.16), (0.9, 0.36, 0.3, 0.14), (1.22, 0.24, 0.2, 0.09),
            (1.28, 0.18, 0.15, 0.06)]
    m.loft(X, [xs(rrect(a, b, r, 3), x) for x, a, b, r in secs], tag(HEAD))
    for sy in (-1, 1):
        f = cheek(sy, 0.0, 0.38)
        m.torus(f, 0.26, 0.035, tag(FIT), n=24, k=6)
        m.lathe(f, [(0.23, -0.02), (0.22, 0.03), (0.15, 0.065), (0.0, 0.08)], 16, tag(GEM), caps=(True, False))
    eye(m, 0.46, cap=False, collar="band", pommel="none", grip="ridged")
    return body(-0.5, 0.5, 0.38, 0.46, 0.38)


def lightstone(m, rng):
    """A pale rounded stone with a sunburst crown: a fan of crystal rays
    rising from its top, gold bands near both faces."""
    secs = lump(m, -1.25, 1.2, 0.58, rng, sides=12, rings=7, jag=0.04, rounding=0.55, flat=False)
    for k, a in enumerate(np.linspace(-1.2, 1.2, 9)):
        L = 0.25 + 0.32 * np.cos(a) ** 2
        r = 0.055 + 0.025 * np.cos(a)
        d = unit([np.sin(a), 0.0, -np.cos(a)])
        point(m, np.array([0.05, 0.0, -0.22]) + d * 0.25, d, r, L, r * 2.2, ACCENT)
    for i in (1, 5):
        x, sec = secs[i]
        hoop(m, sec * 1.02, x, 0.14, FIT)
    eye(m, 0.56, cap=False, collar="band", pommel="gem")
    return body(-0.5, 0.5, 0.58, 0.58, 0.42)


def shadowstone(m, rng):
    """A dark spiked lump trailing smoke: spikes jutting from its crown and
    back, wisps curling away behind it."""
    secs = lump(m, -1.25, 1.0, 0.6, rng, sides=9, rings=6, jag=0.12, rounding=0.45)
    for x, a, L in ((-0.45, 0.2, 0.35), (0.05, -0.3, 0.42), (0.55, 0.25, 0.36), (-0.15, 1.1, 0.26),
                    (0.3, -1.15, 0.28)):
        at, d = on_lump(secs, x, a, -0.05)
        spike(m, at, unit(d + [0.15, 0, 0]), 0.1, L, HEAD, n=5, phase=0.0)
    for y0, z0, sz in ((0.2, -0.25, -1), (-0.15, 0.05, 1), (0.05, -0.45, -1)):
        start = np.array([0.95, y0, z0])
        path = curl(start, [1.0, 0.2 * np.sign(y0 + 0.01), 0.1 * sz], [0.0, -0.4, sz], 1.0, 0.85, n=14)
        tube(m, path, np.linspace(0.085, 0.006, len(path)), ACCENT, k=7)
    eye(m, 0.58, cap=False, collar="band", pommel="spike", grip="ridged")
    return body(-0.5, 0.5, 0.6, 0.6, 0.42)


def cursedstone(m, rng):
    """A dark stone cracked in three: the middle block with a lidded eye on
    each cheek, a crimson stone staring out of it, the cracked-off ends
    held on by iron staples over the top."""
    hz, hy = 0.56, 0.46
    block(m, -0.48, 0.48, hz, hy, 0.1, rng, inner=1, jag=0.025, bevel=0.04, ends=0.96)
    block(m, -0.4, 0.37, hz * 0.97, hy * 0.97, 0.13, rng, inner=1, jag=0.06, bevel=0.07, ends=0.86,
          frame=T(-0.9, 0, 0) @ Ry(-3) @ X)
    block(m, -0.33, 0.33, hz * 0.95, hy * 0.95, 0.13, rng, inner=1, jag=0.07, bevel=0.07, ends=0.86,
          frame=T(0.86, 0, 0.01) @ Ry(4) @ X)
    W, H = 0.34, 0.18
    xa = np.linspace(-W, W, 9)
    upper = np.vstack([np.column_stack([xa, H * (1 - (xa / W) ** 2)]),
                       np.column_stack([xa[::-1] * 0.82, 0.02 + 0.55 * H * (1 - (xa[::-1] / W) ** 2)])[1:-1]])
    lower = upper * [1, -1]
    for sy in (-1, 1):
        f = cheek(sy, 0.0, hy)
        m.extrude(f, upper, 0.08, tag(HEAD), bevel=0.015)
        m.extrude(f, lower, 0.07, tag(HEAD), bevel=0.015)
        m.lathe(f, [(0.13, -0.02), (0.125, 0.02), (0.09, 0.045), (0.0, 0.055)], 14, tag(GEM), caps=(True, False))
    for x in (-0.5, 0.46):
        path = [(x - 0.13, 0.0, -hz + 0.06), (x - 0.13, 0.0, -hz - 0.03), (x + 0.13, 0.0, -hz - 0.03),
                (x + 0.13, 0.0, -hz + 0.06)]
        tube(m, path, [0.028] * 4, FIT, k=6)
    eye(m, hz, cap=False, collar="langets", pommel="spike")
    return body(-0.48, 0.48, hy, hz, 0.45)


def spiritstone(m, rng):
    """A smooth blue-grey stone, its cheeks flat for the flame in them, a
    gold spirit flame rising from its crown."""
    sec = rrect(0.54, 0.44, 0.2, 3)
    m.loft(X, [xs(sec, -1.27, 0.86), xs(sec, -1.21, 0.97), xs(sec, -1.1), xs(sec, 1.05), xs(sec, 1.15, 0.97),
               xs(sec, 1.21, 0.86)], tag(HEAD))
    fl = flame_outline(0.24, 0.6) + [0.0, 0.12]
    blade(m, side_at(0.0, 0.05, -0.5), fl, 0.15, tag(FIT), edge=0.8)
    for sx in (-1.0, 1.0):  # two smaller tongues leaning out from it
        f2 = flame_outline(0.13, 0.32)
        if sx < 0:
            f2 = (f2 * [-1.0, 1.0])[::-1]
        a = -0.4 * sx
        f2 = f2 @ np.array([[np.cos(a), np.sin(a)], [-np.sin(a), np.cos(a)]]) + [0.3 * sx, 0.05]
        blade(m, side_at(0.0, 0.05, -0.5), f2, 0.11, tag(FIT), edge=0.8)
    eye(m, 0.54, cap=False, collar="band", pommel="knob")
    return body(-0.5, 0.5, 0.44, 0.54, 0.4)


def enchantedstone(m, rng):
    """A violet head, broad flat cheeks for its magic circles, stepped faces
    at both ends, and a silver ring with three glowing stones turning round
    its back."""
    sec = chamfered_rect(0.56, 0.48, 0.16)
    m.prism(X, sec, [(-1.28, 0.12), (-1.23, 0.11), (-1.21, 0.045), (-1.13, 0.04), (-1.11, 0.0), (1.06, 0.0),
                     (1.08, 0.04), (1.15, 0.045), (1.17, 0.11), (1.22, 0.12)], tag(HEAD))
    orbit = T(0.7, 0, 0) @ X @ Ry(25)
    m.torus(orbit, 0.86, 0.022, tag(FIT), n=40, k=5)
    for k in range(3):
        ang = k * 2 * PI / 3 + 0.5
        c = (orbit @ np.array([np.cos(ang) * 0.86, np.sin(ang) * 0.86, 0.0, 1.0]))[:3]
        facet_lathe(m, aim(c, (c - [0.7, 0, 0])), [(0.0, -0.09, 0), (0.07, -0.02, 0.5), (0.07, 0.02, 0),
                                                   (0.0, 0.09, 0.5)], 6, tag(ACCENT), caps=(False, False))
    eye(m, 0.56, cap=False, collar="band", pommel="gem")
    return body(-0.5, 0.5, 0.48, 0.56, 0.42)


def glyphstone(m, rng):
    """A stone tablet set on edge for a head, arched along its top, its flat
    sides written over with glyphs, runes cut along its crown, iron faces
    at both ends."""
    xa = np.linspace(-1.1, 1.1, 13)
    top = 0.58 + 0.14 * (1 - (xa / 1.1) ** 2)
    poly = np.vstack([[[-1.1, -0.5], [1.1, -0.5]], np.column_stack([xa, top])[::-1]])

    def crown(band, edge):  # the arch along the top, between the bevels
        return tag(ENGRAVE) if band == 1 and 2 <= edge <= 13 else None

    m.prism(SIDE, poly, [(-0.28, 0.04), (-0.24, 0.0), (0.24, 0.0), (0.28, 0.04)], tag(HEAD), side_tag=crown)
    ring_x(m, [(0.3, -1.3), (0.35, -1.26), (0.35, -1.13), (0.28, -1.06)], FIT, 18)
    ring_x(m, [(0.26, 1.06), (0.3, 1.12), (0.3, 1.2), (0.25, 1.24)], FIT, 18)
    eye(m, 0.5, cap=False, collar="band", pommel="knob")
    return body(-0.5, 0.5, 0.28, 0.62, 0.35)


def asteroidiron(m, rng):
    """A lump of asteroid iron caught in a forged cage: a round face and a
    short peen forged on necks either side of it, prongs from each neck
    clasping the rock."""
    R = 0.6
    lump(m, -0.64, 0.64, R, rng, sides=13, rings=9, jag=0.1, rounding=0.92, flat=False)
    forged_face(m, -1.28, 0.4, 0.22, -0.52, region=FIT)
    m.lathe(X, [(0.22, 0.52), (0.24, 0.8), (0.3, 0.98), (0.31, 1.06), (0.22, 1.15), (0.0, 1.18)], 18, tag(FIT),
            caps=(False, False))
    for sx in (-1, 1):
        for phi in np.arange(4) * PI / 2 + PI / 4:
            th = np.linspace(0.32, 1.25, 8)
            path = [np.array([-sx * np.cos(t) * R * 1.0, np.sin(t) * np.cos(phi) * R * 1.0,
                              -np.sin(t) * np.sin(phi) * R * 1.0]) * (1.04 + 0.02 * np.sin(t * 3)) for t in th]
            tube(m, path, np.linspace(0.055, 0.03, len(path)), FIT, k=6)
    eye(m, 0.56, cap=False, collar="band", pommel="knob")
    return body(-0.5, 0.5, 0.6, 0.6, 0.4)


# ---------------------------------------------------------------- legendary


def arcanestone(m, rng):
    """A runed indigo block, runes cut along its bevels, a ring of rune
    tablets floating round its back."""
    sec = chamfered_rect(0.56, 0.48, 0.15)

    def bevels(band, edge):  # the four chamfers, between the end bevels
        return tag(ENGRAVE) if band == 1 and edge in (0, 2, 4, 6) else None

    m.prism(X, sec, [(-1.27, 0.08), (-1.2, 0.0), (1.12, 0.0), (1.18, 0.08)], tag(HEAD), side_tag=bevels)
    orbit = T(0.72, 0, 0) @ X @ Ry(22)
    m.torus(orbit, 0.95, 0.02, tag(FIT), n=44, k=5)
    for k in range(9):
        ang = k * 2 * PI / 9 + 0.2
        c = (orbit @ np.array([np.cos(ang) * 0.95, np.sin(ang) * 0.95, 0.0, 1.0]))[:3]
        tan = orbit[:3, :3] @ np.array([-np.sin(ang), np.cos(ang), 0.0])
        out = unit(c - (orbit @ np.array([0, 0, 0, 1.0]))[:3])
        m.extrude(frame_of(c, tan, out), chamfered_rect(0.08, 0.12, 0.02), 0.045, tag(ENGRAVE), bevel=0.01)
    eye(m, 0.56, cap=False, collar="langets", pommel="gem")
    return body(-0.5, 0.5, 0.48, 0.56, 0.42)


def enchantedore(m, rng):
    """A lump of ore studded with crystals: short magenta points in clusters
    all over it, a silver band holding it at the face."""
    secs = lump(m, -1.25, 1.15, 0.6, rng, sides=7, rings=6, jag=0.13, rounding=0.4)
    for _ in range(7):
        x = rng.uniform(-0.9, 0.95)
        a = rng.uniform(-1.9, 1.9)
        for _ in range(3):
            at, d = on_lump(secs, x + rng.normal(0, 0.06), a + rng.normal(0, 0.15), -0.04)
            d = unit(d + rng.normal(0, 0.3, 3))
            r = rng.uniform(0.055, 0.095)
            point(m, at, d, r, rng.uniform(0.06, 0.14), r * 1.4, ACCENT)
    hoop(m, secs[1][1] * 1.03, secs[1][0] + 0.03, 0.15, FIT)
    eye(m, 0.58, cap=False, collar="band", pommel="gem")
    return body(-0.5, 0.5, 0.6, 0.6, 0.42)


def soulstone(m, rng):
    """A stone cage round a soul gem: two end blocks joined by a beam above
    and one below, the great cut gem held in the window between them on
    gold prongs."""
    hz, hy = 0.56, 0.44
    head_section(m, chamfered_rect(hz, hy, 0.12), -1.27, -0.42, HEAD, 0.08, 0.02)
    head_section(m, chamfered_rect(hz, hy, 0.12), 0.42, 1.18, HEAD, 0.02, 0.08)
    for zc, h in ((-0.43, 0.13), (0.42, 0.14)):
        m.prism(T(0, 0, zc) @ X, chamfered_rect(h, hy * 0.8, 0.05), bevelled(-0.46, 0.46, 0.0, 0.0), tag(HEAD))
    g = T(0, 0, -0.01) @ Rx(-90)
    facet_lathe(m, g, [(0.0, -0.17, 0), (0.17, -0.1, 0.5), (0.26, -0.02, 0), (0.26, 0.02, 0), (0.17, 0.1, 0.5),
                       (0.0, 0.17, 0)], 10, tag(GEM), caps=(False, False))
    for x, z in ((-0.3, -0.3), (0.3, -0.3), (-0.3, 0.28), (0.3, 0.28)):
        tube(m, [(x * 1.4, 0.0, z * 1.05), (x * 0.75, 0.0, z * 0.6)], [0.03, 0.022], FIT, k=6)
    eye(m, hz, cap=False, collar="band", pommel="gem")
    return body(-0.46, 0.46, hy, hz, 0.45)


def sealstone(m, rng):
    """A pale block bound shut: two iron chains over its crown and down its
    cheeks, a red wax seal pressed on its crown between them."""
    hz, hy = 0.54, 0.46
    sec = rrect(hz, hy, 0.12, 3)
    m.loft(X, [xs(sec, -1.27, 0.9), xs(sec, -1.21), xs(sec, 1.11), xs(sec, 1.17, 0.9)], tag(HEAD), flat=True)
    o = 0.03
    for x in (-0.62, 0.55):
        path = [(x, -hy - o, 0.25), (x, -hy - o, -hz + 0.12), (x, -hy + 0.04, -hz - o + 0.01),
                (x, hy - 0.04, -hz - o + 0.01), (x, hy + o, -hz + 0.12), (x, hy + o, 0.25)]
        chain(m, path, FIT)
    a = np.linspace(0, 2 * PI, 14, endpoint=False)
    rr = 0.2 * (1 + 0.08 * np.sin(a * 3 + 1) + 0.05 * rng.uniform(-1, 1, len(a)))
    blob = np.column_stack([np.cos(a) * rr, np.sin(a) * rr])
    m.prism(aim((-0.03, 0.0, -hz), (0, 0, -1)), blob, [(-0.02, 0.0), (0.03, 0.0), (0.05, 0.02), (0.062, 0.06)],
            tag(GEM), caps=(False, True))
    eye(m, hz, cap=False, collar="band", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.44)


def dreamstone(m, rng):
    """A soft rounded head with clouds piled on its crown and a crescent
    moon standing behind it for a peen."""
    secs = lump(m, -1.25, 0.8, 0.56, rng, sides=12, rings=7, jag=0.04, rounding=0.5, flat=False)
    for x, y, r in ((-0.8, 0.08, 0.18), (-0.5, -0.14, 0.24), (-0.18, 0.1, 0.3), (0.16, -0.08, 0.24),
                    (0.45, 0.12, 0.19), (-0.35, 0.28, 0.17), (0.0, -0.3, 0.18), (0.62, -0.18, 0.14)):
        at, d = on_lump(secs, x, np.arctan2(y, 0.5), -r * 0.55)
        prof = [(r * np.cos(t), r * np.sin(t) * 0.7) for t in np.linspace(-0.5, PI / 2, 6)]
        prof[-1] = (0.0, prof[-1][1])
        m.lathe(aim(at, d), prof, 12, tag(HEAD), caps=(True, False))
    moon = crescent(0.5, 0.22, n=14)
    m.extrude(side_at(0.0, 1.02, -0.06), moon, 0.18, tag(GEM), bevel=0.03)
    eye(m, 0.55, cap=False, collar="band", pommel="ring")
    return body(-0.5, 0.5, 0.56, 0.56, 0.4)


def timewornrelic(m, rng):
    """A relic worn round by age: a brass bezel round the clock dial cut in
    each cheek, its brass hands, brass caps on its faces."""
    hz, hy = 0.58, 0.47
    block(m, -1.1, 1.06, hz, hy, 0.08, rng, inner=3, jag=0.035, bevel=0.08, ends=0.9)
    cap = chamfered_rect(hz * 0.92, hy * 0.92, 0.14)
    head_section(m, cap, -1.28, -1.06, FIT, 0.05, 0.0)
    head_section(m, cap, 1.02, 1.2, FIT, 0.0, 0.05)
    for sy in (-1, 1):
        f = cheek(sy, 0.0, hy + 0.01)
        m.torus(f, 0.47, 0.032, tag(FIT), n=32, k=6)
        for ang, L, w in ((135, 0.24, 0.05), (290, 0.36, 0.04)):
            hand = np.array([[0.0, -w / 2], [L * 0.7, -w * 0.4], [L, 0.0], [L * 0.7, w * 0.4], [0.0, w / 2]])
            m.extrude(f @ Rz(ang) @ T(0, 0, 0.012), hand, 0.02, tag(FIT))
        m.lathe(f, [(0.05, -0.01), (0.05, 0.03), (0.03, 0.045), (0.0, 0.05)], 10, tag(FIT), caps=(True, False))
    eye(m, hz, cap=False, collar="band", pommel="knob")
    return body(-0.5, 0.5, hy, hz, 0.45)


def aurumalloy(m, rng):
    """An ornate gold hammer: flared round faces at both ends, a broad
    middle with a sun medallion raised on each cheek and a crest of points
    along its crown."""
    flared(m, -1.3, -0.45, 0.44, 0.28, HEAD, -1)
    flared(m, 1.22, 0.45, 0.38, 0.26, HEAD, 1)
    hz, hy = 0.52, 0.4
    head_section(m, chamfered_rect(hz, hy, 0.1), -0.5, 0.5, HEAD, 0.05, 0.05)
    for sy in (-1, 1):
        m.lathe(cheek(sy, 0.0, hy), [(0.43, -0.01), (0.43, 0.035), (0.4, 0.065), (0.36, 0.065), (0.34, 0.045),
                                     (0.0, 0.045)], 28, tag(HEAD), caps=(False, False))
    for x, L in ((-0.32, 0.16), (-0.16, 0.22), (0.0, 0.3), (0.16, 0.22), (0.32, 0.16)):
        spike(m, (x, 0.0, -hz + 0.02), (0, 0, -1), 0.06 + 0.1 * L, L, HEAD, n=4, phase=0.0)
    eye(m, hz, cap=False, collar="langets", pommel="gem")
    return body(-0.5, 0.5, hy, hz, 0.44)


def astralalloy(m, rng):
    """A sleek blue-violet hammer: a lens-shaped head sweeping back to an
    upturned tail, four-pointed star studs on its cheeks and a star at the
    tail's tip."""
    secs = [(-1.3, 0.34, 0.3, 0.0), (-1.25, 0.4, 0.36, 0.0), (-1.1, 0.4, 0.36, 0.0), (-0.8, 0.33, 0.29, 0.0),
            (-0.4, 0.46, 0.36, 0.0), (0.4, 0.44, 0.34, 0.0), (0.8, 0.3, 0.24, -0.06), (1.1, 0.18, 0.15, -0.16),
            (1.28, 0.1, 0.08, -0.3), (1.32, 0.05, 0.04, -0.36)]
    loops = []
    for x, hz, hy, zc in secs:
        e = ellipse(hz, hy, 22)
        loops.append(np.column_stack([e[:, 0] - zc, e[:, 1], np.full(len(e), x)]))
    m.loft(X, loops, tag(HEAD))
    for sy in (-1, 1):
        for x, u, s in ((-0.25, 0.12, 0.14), (0.15, -0.12, 0.1), (0.48, 0.08, 0.08)):
            hy = float(np.interp(x, [s_[0] for s_ in secs], [s_[2] for s_ in secs]))
            star3d(m, cheek(sy, x, hy * 0.97, -u), [(k * PI / 2, s) for k in range(4)], s * 0.3, 0.06, tag(ACCENT))
    star3d(m, side_at(0.0, 1.36, -0.37) @ Rz(-35), [(k * 2 * PI / 5 + PI / 2, 0.18) for k in range(5)], 0.08, 0.09,
           tag(ACCENT))
    eye(m, 0.46, cap=False, collar="band", pommel="gem")
    return body(-0.4, 0.4, 0.36, 0.46, 0.38)


def obsidianmetal(m, rng):
    """A bar of black glass-metal cut to a lozenge: a diamond section with
    its facets ground flat, violet strips along its edges, a flat diamond
    face and a four-sided point behind."""
    sec = np.array([[0.6, 0.0], [0.0, 0.42], [-0.6, 0.0], [0.0, -0.42]])
    m.loft(X, [xs(sec, -1.3, 0.82), xs(sec, -1.22), xs(sec, 0.72)], tag(HEAD), caps=(True, False), flat=True)
    m.pyramid(T(0.72, 0, 0) @ X, sec, 0.0, 0.62, tag(HEAD), cap=False)
    strip = regular(4, 0.045, 0.0)
    for u, v, spans in ((0.6, 0.0, ((-1.18, 0.7),)), (0.0, 0.42, ((-1.18, 0.7),)), (0.0, -0.42, ((-1.18, 0.7),)),
                        (-0.6, 0.0, ((-1.18, -0.3), (0.3, 0.7)))):
        for x0, x1 in spans:
            m.prism(T(0, v, -u) @ X, strip, bevelled(x0, x1, 0.02, 0.02), tag(ACCENT))
    eye(m, 0.6, cap=False, collar="band", pommel="spike", grip="ridged")
    return body(-0.4, 0.4, 0.42, 0.6, 0.4)


def abyssalstone(m, rng):
    """A dark rounded head watching you: a glowing eye set in each cheek,
    tentacles curling down from under its back and up over its crown."""
    secs = lump(m, -1.25, 1.05, 0.6, rng, sides=12, rings=7, jag=0.05, rounding=0.5, squash=(1.0, 0.84), flat=False)
    for sy in (-1, 1):
        at, d = on_lump(secs, -0.05, sy * PI / 2, -0.02)
        f = aim(at, d)
        m.torus(f @ T(0, 0, 0.02), 0.17, 0.035, tag(HEAD), n=20, k=6)
        m.lathe(f, [(0.15, -0.02), (0.14, 0.03), (0.1, 0.06), (0.0, 0.075)], 14, tag(GEM), caps=(True, False))
    for y0, z0, e1, e2, L in ((0.2, 0.3, (0.5, 0.3, 1.0), (1.0, 0.2, -0.2), 0.95),
                              (-0.22, 0.32, (0.5, -0.3, 1.0), (1.0, -0.2, -0.2), 0.9),
                              (0.18, -0.35, (0.6, 0.2, -1.0), (1.0, 0.1, 0.3), 0.8),
                              (-0.16, -0.3, (0.7, -0.3, -0.8), (0.6, -0.2, 0.8), 0.7)):
        path = curl((0.75, y0, z0), e1, e2, L, 0.9, n=14)
        tube(m, path, np.linspace(0.1, 0.008, len(path)), HEAD, k=8)
    eye(m, 0.58, cap=False, collar="band", pommel="spike")
    return body(-0.5, 0.5, 0.5, 0.6, 0.42)


def cosmicalloy(m, rng):
    """A comet: a round face at the head of a streamlined body drawn out
    into a long swept tail, nebula plates inlaid in its cheeks, a gold ring
    orbiting it and a star at the tail's tip."""
    secs = [(-1.3, 0.36, 0.36, 0.0), (-1.26, 0.42, 0.42, 0.0), (-1.12, 0.44, 0.44, 0.0), (-0.7, 0.48, 0.42, 0.0),
            (-0.2, 0.46, 0.4, 0.0), (0.3, 0.38, 0.32, -0.02), (0.8, 0.26, 0.2, -0.1), (1.15, 0.16, 0.12, -0.22),
            (1.38, 0.08, 0.06, -0.36), (1.45, 0.02, 0.02, -0.42)]
    loops = []
    for x, hz, hy, zc in secs:
        e = ellipse(hz, hy, 24)
        loops.append(np.column_stack([e[:, 0] - zc, e[:, 1], np.full(len(e), x)]))
    m.loft(X, loops, tag(HEAD))
    for sy in (-1, 1):
        f = cheek(sy, -0.45, 0.4)
        m.extrude(f, ellipse(0.34, 0.2, 18), 0.05, tag(ACCENT), bevel=0.012)
    orbit = T(0.55, 0, -0.08) @ X @ Ry(-30) @ Rx(12)
    m.torus(orbit, 0.56, 0.024, tag(FIT), n=40, k=6)
    star3d(m, side_at(0.0, 1.47, -0.43), [(k * 2 * PI / 5 + PI / 2, 0.16 if k % 2 else 0.2) for k in range(5)], 0.07,
           0.09, tag(GEM))
    eye(m, 0.46, cap=False, collar="langets", pommel="gem")
    return body(-0.5, 0.5, 0.42, 0.48, 0.42)


# ---------------------------------------------------------------- registry

for _f in (stone, iron, copper, sandstone, limestone, slate, basalt, bronze, brass, mossstone, rustyiron, platinum,
           plating, dunestone, geode, ruinstone, flowerstone, gearplate, carbonfiber, machinealloy, verdant,
           crystalstone, livingrock, circuitalloy, lightstone, shadowstone, cursedstone, spiritstone, enchantedstone,
           glyphstone, asteroidiron, arcanestone, enchantedore, soulstone, sealstone, dreamstone, timewornrelic,
           aurumalloy, astralalloy, obsidianmetal, abyssalstone, cosmicalloy):
    designs.DESIGNS[_f.__name__] = _f

designs.LOOKS.update({
    "mossstone": {"accent": "verdant"},
    "geode": {"accent": "amethyst", "accent_glow": 0.7},
    "ruinstone": {"accent": "verdant"},
    "flowerstone": {"accent": "rosequartz", "gem": "topaz"},
    "machinealloy": {"gem": "topaz", "gem_glow": 1.0},
    "crystalstone": {"accent": "sapphire", "accent_glow": 0.7},
    "livingrock": {"accent": "gold", "accent_glow": 0.45},
    "circuitalloy": {"gem": "aether", "gem_glow": 1.0},
    "lightstone": {"accent": "topaz", "accent_glow": 0.35},
    "shadowstone": {"accent": "void", "accent_glow": 0.5},
    "cursedstone": {"gem": "ruby", "gem_glow": 1.0},
    "enchantedstone": {"accent": "amethyst", "accent_glow": 0.9},
    "glyphstone": {"etch": "runes"},
    "arcanestone": {"etch": "runes"},
    "enchantedore": {"accent": "amethyst", "accent_glow": 0.4},
    "soulstone": {"gem": "chaoscrystal", "gem_glow": 0.35},
    "sealstone": {"gem": "ruby", "gem_glow": 0.4},
    "dreamstone": {"gem": "moonstone", "gem_glow": 0.6},
    "astralalloy": {"accent": "starlight", "accent_glow": 0.9},
    "obsidianmetal": {"accent": "amethyst", "accent_glow": 0.5},
    "abyssalstone": {"gem": "amethyst", "gem_glow": 1.0},
    "cosmicalloy": {"accent": "nebulacrystal", "gem": "starlight", "gem_glow": 1.0},
})

designs.FITTINGS.update({
    "stone": ("iron", "oak"),
    "copper": ("bronze", "pine"),
    "sandstone": ("copper", "palmwood"),
    "limestone": ("bronze", "oak"),
    "slate": ("iron", "pine"),
    "basalt": ("iron", None),
    "brass": ("copper", "ebonwood"),
    "mossstone": ("vinewood", None),
    "rustyiron": ("rust", "pine"),
    "platinum": (None, "ebonwood"),
    "plating": ("steel", None),
    "dunestone": ("bronze", "oak"),
    "geode": ("gold", None),
    "ruinstone": ("bronze", None),
    "flowerstone": ("verdant", None),
    "gearplate": ("brass", None),
    "carbonfiber": ("titanium", "carbonfiber"),
    "machinealloy": ("steel", "titanium"),
    "verdant": ("bronze", None),
    "crystalstone": ("steel", None),
    "livingrock": ("iron", None),
    "circuitalloy": ("titanium", "carbonfiber"),
    "lightstone": ("gold", "moonwood"),
    "shadowstone": ("soulsteel", "ebonwood"),
    "cursedstone": ("soulsteel", "ebonwood"),
    "spiritstone": ("gold", "moonwood"),
    "enchantedstone": ("silver", "moonwood"),
    "glyphstone": ("iron", None),
    "asteroidiron": ("iron", "ebonwood"),
    "arcanestone": ("silver", "moonwood"),
    "enchantedore": ("silver", None),
    "soulstone": ("gold", "ebonwood"),
    "sealstone": ("iron", None),
    "dreamstone": ("silver", "moonwood"),
    "timewornrelic": ("brass", "oak"),
    "aurumalloy": (None, "ebonwood"),
    "astralalloy": ("silver", "moonwood"),
    "obsidianmetal": ("soulsteel", "ebonwood"),
    "abyssalstone": ("soulsteel", "ebonwood"),
    "cosmicalloy": ("gold", "soulsteel"),
})
