"""Every hammer's own shape, in hammer space (tools/hammers/shapes.py).

The common hammers each take a plain tool of their own (a barrel mallet,
a claw hammer, a fluted column), and the rarer ones grow into one-off
pieces: a fossil spine, basalt columns, a brilliant-cut ruby, a sun with
rays, a monolith ringed with floating shards. DESIGNS maps a hammer's id
to the function that builds it; LOOKS gives some their set stone or inlay
(ACCENT) and engraving (ENGRAVE), painted by tools/hammers/hammers.py.

A design builds into a Mesh and returns {"body": [x0, x1, hy, hz],
"radius": r}: the block round the eye (where effects wrap the head) and
the striking face's radius. The face's place is read off the mesh."""

from __future__ import annotations

import numpy as np

from shapes import (  # noqa: F401
    ACCENT,
    ENGRAVE,
    FIT,
    GEM,
    GRIP,
    GRIP_END,
    HEAD,
    RIVET,
    WOOD,
    X,
    Mesh,
    Rx,
    Ry,
    Rz,
    T,
    bevelled,
    chamfered_rect,
    head_section,
    hoop,
    outline,
    regular,
    ring_x,
    sphere,
    tag,
)

PI = np.pi
# local x along the head (+X), local y up (-Z), local z sideways (+Y): for
# outlines seen from the side, and lathes round the sideways axis
SIDE = np.array([[1.0, 0, 0, 0], [0, 0, 1, 0], [0, -1, 0, 0], [0, 0, 0, 1]])
# local x sideways (+Y), local y down the handle (+Z), local z along the head (+X)
LANGET = np.array([[0.0, 0, 1, 0], [1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 0, 1]])


# ---------------------------------------------------------------- pieces


def unit(v) -> np.ndarray:
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def aim(at, d, up=(0.0, 0.0, -1.0)) -> np.ndarray:
    """A frame at `at` whose local +Z runs along d."""
    z = unit(d)
    u = np.asarray(up, float)
    if abs(u @ z) > 0.95:
        u = np.array([0.0, 1.0, 0.0]) if abs(z[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    x = unit(u - z * (u @ z))
    f = np.eye(4)
    f[:3, 0], f[:3, 1], f[:3, 2], f[:3, 3] = x, np.cross(z, x), z, at
    return f


def xs(sec, x: float, s: float = 1.0) -> np.ndarray:
    """A cross-section (up, sideways) of the head at x, for a loft along X."""
    sec = np.asarray(sec, float) * s
    return np.column_stack([sec, np.full(len(sec), x)])


def side_at(y: float = 0.0, x: float = 0.0, z: float = 0.0) -> np.ndarray:
    return T(x, y, z) @ SIDE


def rivet(m: Mesh, at, n, region: int = FIT, s: float = 1.0, handle: bool = False) -> None:
    prof = [(r * s, z * s) for r, z in RIVET]
    m.lathe(aim(at, n), prof, 8, tag(region, handle), caps=(False, False))


def spike(m: Mesh, at, d, r: float, length: float, region: int, n: int = 4, phase: float = PI / 4) -> None:
    """A pointed spike from `at` along d, its base sunk in what it stands on."""
    m.pyramid(aim(at, d), regular(n, r, phase), 0.0, length, tag(region), cap=False)


def point(m: Mesh, at, d, r: float, length: float, tip: float, region: int, n: int = 6,
          base: bool = False) -> None:
    """A crystal: a prism `length` long from `at` along d, ending in a
    point `tip` long."""
    f = aim(at, d)
    poly = regular(n, r, PI / n)
    m.prism(f, poly, [(0.0, 0.0), (length, 0.0)], tag(region), caps=(base, False))
    m.pyramid(f, poly, length, length + tip, tag(region), cap=False)


def tube(m: Mesh, path, radii, region: int, k: int = 10, flat: bool = False, caps=(True, True),
         tags: int | None = None) -> None:
    """A tube along a path (horns, fangs, prongs, vines): circles of the
    given radii, turned along with the path."""
    P = np.asarray(path, float)
    loops = []
    u_prev = None
    for i in range(len(P)):
        d = unit(P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)])
        if u_prev is None:
            ref = np.array([0.0, 0.0, -1.0]) if abs(d[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
            u = unit(ref - d * (ref @ d))
        else:
            u = unit(u_prev - d * (u_prev @ d))
        v = np.cross(d, u)
        a = np.linspace(0, 2 * PI, k, endpoint=False)
        loops.append(P[i] + max(radii[i], 0.003) * (np.cos(a)[:, None] * u + np.sin(a)[:, None] * v))
        u_prev = u
    m.loft(np.eye(4), loops, tags if tags is not None else tag(region), caps=caps, flat=flat)


def facet_lathe(m: Mesh, frame, rings, n: int, t: int, caps=(True, True), phase: float = 0.0) -> None:
    """A cut stone round local Z: rings of (radius, z, turn in half steps),
    joined by flat facets; a ring turned half a step from the next makes
    the triangles of a brilliant."""
    step = 2 * PI / n
    loops = []
    for r, z, off in rings:
        a = np.arange(n) * step + off * step + phase
        loops.append(np.column_stack([np.cos(a) * max(r, 0.004), np.sin(a) * max(r, 0.004), np.full(n, z)]))
    m.loft(frame, loops, t, caps=caps, flat=True)


def lump(m: Mesh, x0: float, x1: float, R: float, rng, *, sides: int = 9, rings: int = 7, jag: float = 0.12,
         squash=(1.0, 1.0), rounding: float = 0.55, region: int = HEAD, ends: int | None = None,
         flat: bool = True, twist: float = 0.0, frame=X) -> list[tuple[float, np.ndarray]]:
    """A rough lump along the head from x0 to x1: rings of jittered points,
    knapped flat (or smooth), flat at both ends (painted as `ends`).
    Returns each ring's (x, section)."""
    ts = np.linspace(-1, 1, rings)
    base = np.linspace(0, 2 * PI, sides, endpoint=False)
    out = []
    loops = []
    for t in ts:
        x = x0 + (t + 1) / 2 * (x1 - x0)
        r = R * np.sqrt(max(1 - rounding * t * t, 0.05))
        a = base + rng.uniform(-0.28, 0.28, sides) * (2 * PI / sides) + twist * t
        rr = r * (1 + jag * rng.uniform(-1, 1, sides))
        sec = np.column_stack([np.cos(a) * rr * squash[0], np.sin(a) * rr * squash[1]])
        out.append((x, sec))
        loops.append(xs(sec, x))
    m.loft(frame, loops, tag(region), caps=(False, False), flat=flat)
    e = tag(region if ends is None else ends)
    m.polygon(frame, loops[0][::-1], e)
    m.polygon(frame, loops[-1], e)
    return out


def star3d(m: Mesh, frame, points: list[tuple[float, float]], inner: float, depth: float, t: int) -> None:
    """A star in the frame's XY plane: `points` (angle, length) with notches
    `inner` from the middle between them, every face rising to a ridge
    depth/2 high in the middle on either side."""
    pts = sorted(points)
    O = []
    for i, (a, L) in enumerate(pts):
        a2 = pts[(i + 1) % len(pts)][0] + (2 * PI if i == len(pts) - 1 else 0.0)
        O.append([np.cos(a) * L, np.sin(a) * L, 0.0])
        mid = (a + a2) / 2
        O.append([np.cos(mid) * inner, np.sin(mid) * inner, 0.0])
    O = np.array(O)
    top = np.array([0.0, 0.0, depth / 2])
    bot = -top
    for i in range(len(O)):
        j = (i + 1) % len(O)
        m.polygon(frame, np.array([O[i], O[j], top]), t)
        m.polygon(frame, np.array([O[j], O[i], bot]), t)


def blade(m: Mesh, frame, poly, depth: float, t: int, edge: float = 0.75) -> None:
    """A flat outline (local XY) `depth` thick along local Z, its rim
    ground to an edge: both faces shrink toward the middle."""
    poly = np.asarray(poly, float)
    c = poly.mean(0)
    inner = c + (poly - c) * edge
    loops = [np.column_stack([inner, np.full(len(poly), -depth / 2)]),
             np.column_stack([poly, np.zeros(len(poly))]),
             np.column_stack([inner, np.full(len(poly), depth / 2)])]
    m.loft(frame, loops, t, caps=(True, True), flat=True)


def leaf(L: float, W: float, n: int = 9, bend: float = 0.0) -> np.ndarray:
    """A leaf's outline from (0, 0) to (L, 0), anticlockwise."""
    t = np.linspace(0, 1, n)
    w = W * np.sin(PI * t) ** 0.8 * (1 - 0.35 * t)
    y0 = bend * t * t * L
    right = np.column_stack([t * L, y0 - w / 2])
    left = np.column_stack([t * L, y0 + w / 2])[::-1]
    return np.vstack([right, left[1:-1]])


def crescent(R: float, thick: float, n: int = 14, a0: float = 0.25 * PI, a1: float = 1.75 * PI) -> np.ndarray:
    """A crescent's outline: the arc of radius R from angle a0 round to a1,
    and back along a circle set `thick` the other way through its horns
    (the default: a crescent moon, horns toward +x)."""
    a = np.linspace(a0, a1, n)
    outer = np.column_stack([np.cos(a), np.sin(a)]) * R
    mid = (a0 + a1) / 2
    c = -thick * np.array([np.cos(mid), np.sin(mid)])
    r2 = np.linalg.norm(outer[0] - c)
    b0 = np.arctan2(outer[-1][1] - c[1], outer[-1][0] - c[0])
    b1 = np.arctan2(outer[0][1] - c[1], outer[0][0] - c[0])
    if b1 > b0:
        b1 -= 2 * PI
    b = np.linspace(b0, b1, n)[1:-1]
    inner = c + np.column_stack([np.cos(b), np.sin(b)]) * r2
    return np.vstack([outer, inner])


def zigzag(L: float, W: float) -> np.ndarray:
    """A lightning bolt's outline, from (0, 0) to its point at (L, 0)."""
    return np.array([
        [0.0, -W * 0.5], [L * 0.48, -W * 0.35], [L * 0.42, -W * 0.05], [L, 0.0],
        [L * 0.52, W * 0.32], [L * 0.58, W * 0.05], [0.0, W * 0.5],
    ])


def heart(s: float) -> np.ndarray:
    a = np.linspace(0, 2 * PI, 25)[:-1]
    x = 16 * np.sin(a) ** 3
    y = 13 * np.cos(a) - 5 * np.cos(2 * a) - 2 * np.cos(3 * a) - np.cos(4 * a)
    pts = np.column_stack([x, y]) * s / 17
    return pts[::-1] if _area(pts) < 0 else pts


def _area(p) -> float:
    x, y = p[:, 0], p[:, 1]
    return 0.5 * float(np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y))


def shield(w: float, h: float) -> np.ndarray:
    """A kite shield, point down (toward -y), anticlockwise."""
    return np.array([
        [0.0, -h * 0.55], [w * 0.38, -h * 0.2], [w * 0.5, h * 0.2], [w * 0.42, h * 0.42],
        [0.0, h * 0.45], [-w * 0.42, h * 0.42], [-w * 0.5, h * 0.2], [-w * 0.38, -h * 0.2],
    ])


# ---------------------------------------------------------------- handles


def haft(m: Mesh, top: float, *, r: float = 0.19, shaft: str = "round", grip: str = "wrap",
         collar: str = "band", pommel: str = "knob", bands=(), twist: float = 3.0) -> None:
    """The handle from inside the head (z = top) down to GRIP_END: the
    shaft (round, octagonal, knotted or twisted), a grip (a leather wrap,
    ridged, or none), a collar under the head (a band, langets riveted
    down the shaft, or none) and a pommel (a knob, a set stone, a spike, a
    ring, a flared end, or the bare end). Pieces tagged HANDLE go in the
    handle's mesh, the rest in the head's."""
    H = tag(WOOD, True)
    end = {"none": GRIP_END - 0.04, "knob": GRIP_END - 0.16, "gem": GRIP_END - 0.34, "spike": GRIP_END - 0.42,
           "ring": GRIP_END - 0.36, "flare": GRIP_END - 0.04}[pommel]
    bare = pommel in ("none", "flare")
    if pommel == "flare":
        prof = [(r, top), (r * 0.95, 2.2), (r * 1.0, 4.0), (r * 1.12, end - 0.62), (r * 1.5, end - 0.1),
                (r * 1.42, end), (r * 0.9, end + 0.035), (0.0, end + 0.045)]
    else:
        prof = [(r, top), (r * 0.95, 2.2), (r * 1.02, 4.2), (r * 1.08, end - 0.25), (r * 1.02, end)]
        if pommel == "none":
            prof += [(r * 0.7, end + 0.04), (0.0, end + 0.055)]
    if shaft == "oct":
        m.lathe(np.eye(4), prof, 8, H, caps=(True, not bare), flat=True, phase=PI / 8)
    elif shaft == "twist":
        zs = np.linspace(top, end, 22)
        a = np.linspace(0, 2 * PI, 24, endpoint=False)
        rz = np.interp(zs, [p[1] for p in prof[:5]], [p[0] for p in prof[:5]])
        loops = [np.column_stack([np.cos(a) * rr * (1 + 0.13 * np.cos(4 * (a - twist * z / GRIP_END))),
                                  np.sin(a) * rr * (1 + 0.13 * np.cos(4 * (a - twist * z / GRIP_END))),
                                  np.full(len(a), z)]) for z, rr in zip(zs, rz)]
        m.loft(np.eye(4), loops, H, caps=(True, True))
    elif shaft == "knot":  # knotted down to the grip, then as turned
        zs = np.linspace(top, prof[3][1], 14)
        rz = np.interp(zs, [p[1] for p in prof[:4]], [p[0] for p in prof[:4]])
        bumps = 1 + 0.07 * np.sin(zs * 5.3) + 0.05 * np.sin(zs * 11.7 + 1.0)
        knots = [(rr * b, z) for z, rr, b in zip(zs, rz, bumps)] + list(prof[4:])
        m.lathe(np.eye(4), knots, 14, H, caps=(True, not bare))
    else:
        m.lathe(np.eye(4), prof, 16, H, caps=(True, not bare))
    g0, g1 = 4.15, (end - 0.7 if pommel == "flare" else end - 0.08)
    if grip == "wrap":
        m.lathe(np.eye(4), [(r * 1.04, g0), (r * 1.2, g0 + 0.05), (r * 1.22, g1 - 0.05), (r * 1.1, g1)], 18,
                tag(GRIP, True))
    elif grip == "ridged":
        zs = np.arange(g0 + 0.05, g1 - 0.05, 0.085)
        prof_g = [(r * 1.04, g0)] + [(r * (1.21 if i % 2 else 1.13), z) for i, z in enumerate(zs)] + [(r * 1.08, g1)]
        m.lathe(np.eye(4), prof_g, 18, tag(GRIP, True))
    if collar in ("band", "langets"):
        c0 = top + 0.02
        m.lathe(np.eye(4), [(r * 1.25, c0), (r * 1.35, c0 + 0.04), (r * 1.35, c0 + 0.22), (r * 1.2, c0 + 0.28)],
                16, tag(FIT))
    if collar == "langets":  # in the handle's mesh, so they stay on the shaft as the head grows
        z0, z1 = top + 0.2, top + 1.35
        strip = np.array([[-0.065, z0], [0.065, z0], [0.065, z1 - 0.16], [0.0, z1], [-0.065, z1 - 0.16]])
        for sx in (-1, 1):
            m.extrude(T(sx * (r + 0.012), 0, 0) @ LANGET, strip, 0.028, tag(FIT, True))
            for z in (z0 + 0.32, z1 - 0.3):
                rivet(m, (sx * (r + 0.025), 0.0, z), (sx, 0.0, 0.0), s=0.7, handle=True)
    for z in bands:
        m.lathe(np.eye(4), [(r * 1.08, z - 0.055), (r * 1.2, z - 0.035), (r * 1.2, z + 0.035), (r * 1.08, z + 0.055)],
                16, tag(FIT, True))
    F = tag(FIT, True)
    if pommel == "knob":
        m.lathe(np.eye(4), [(r * 1.0, end - 0.04), (r * 1.4, end + 0.02), (r * 1.45, GRIP_END - 0.06),
                            (r * 1.1, GRIP_END + 0.02), (0.0, GRIP_END + 0.05)], 16, F)
    elif pommel in ("gem", "spike"):
        m.lathe(np.eye(4), [(r * 1.0, end - 0.04), (r * 1.35, end + 0.02), (r * 1.5, end + 0.1),
                            (r * 1.3, end + 0.14)], 16, F)
        if pommel == "gem":
            facet_lathe(m, np.eye(4), [(r * 1.28, end + 0.12, 0), (r * 1.5, end + 0.19, 0.5),
                                       (r * 1.05, end + 0.28, 0), (0.0, GRIP_END + 0.02, 0.5)], 8,
                        tag(GEM, True), caps=(True, False))
        else:
            m.pyramid(T(0, 0, end + 0.12), regular(4, r * 1.3, PI / 4), 0.0, GRIP_END + 0.03 - (end + 0.12), F,
                      cap=False)
    elif pommel == "ring":
        m.lathe(np.eye(4), [(r * 1.0, end - 0.04), (r * 1.38, end + 0.02), (r * 1.38, end + 0.14),
                            (r * 0.9, end + 0.19), (0.0, end + 0.2)], 16, F)
        m.torus(T(0, 0, GRIP_END - 0.13) @ SIDE, 0.105, 0.03, F, n=20, k=8)


def eye(m: Mesh, hz: float, *, cap: bool = True, **kw) -> None:
    """The handle through a head hz high above the origin: its wedged end
    showing on top (if `cap`) and the haft down to the grip."""
    if cap:
        m.lathe(np.eye(4), [(0.19, -hz + 0.12), (0.19, -hz - 0.02), (0.171, -hz - 0.035), (0.0, -hz - 0.04)], 14,
                tag(WOOD))
    haft(m, hz - 0.15, **kw)


def body(x0, x1, hy, hz, radius) -> dict:
    return {"body": [float(x0), float(x1), float(hy), float(hz)], "radius": float(radius)}


# ---------------------------------------------------------------- common


def rusty(m, rng):
    """An old sledge, both faces mushroomed over from years of blows."""
    hz, hy = 0.54, 0.48
    sec = chamfered_rect(hz, hy, 0.11)
    head_section(m, sec, -0.9, 0.9, HEAD, 0.0, 0.0)
    for sx in (-1, 1):
        lip = [(0.97, sx * 1.12), (1.09, sx * 1.07), (1.1, sx * 1.0), (1.0, sx * 0.9)]
        lip = sorted(lip, key=lambda p: p[1])
        m.loft(X, [xs(sec, x, s) for s, x in lip], tag(HEAD), caps=(sx < 0, sx > 0), flat=True)
    eye(m, hz, collar="none", grip="wrap", pommel="none")
    return body(-0.9, 0.9, hy, hz, 0.55)


def balsa(m, rng):
    """A round barrel mallet with two steel hoops."""
    R, L = 0.6, 1.15
    ring_x(m, [(R * 0.9, -L), (R * 0.97, -L + 0.04), (R, -L + 0.12), (R * 1.07, 0.0), (R, L - 0.12),
               (R * 0.97, L - 0.04), (R * 0.9, L)], HEAD, n=22)
    for sx in (-1, 1):
        x = sx * (L - 0.24)
        ring_x(m, [(R * 1.02, x - 0.06), (R * 1.055, x - 0.04), (R * 1.055, x + 0.04), (R * 1.02, x + 0.06)], FIT, 22)
    eye(m, R * 1.07, collar="none", pommel="none")
    return body(-0.4, 0.4, R, R, R * 0.9)


def pine(m, rng):
    """An octagonal mallet flaring to its faces, in two rusty hoops."""
    sec = regular(8, 0.56, PI / 8)
    steps = [(0.92, -1.2), (1.0, -1.16), (1.0, -1.02), (0.88, -0.6), (0.88, 0.6), (1.0, 1.02), (1.0, 1.16),
             (0.92, 1.2)]
    m.loft(X, [xs(sec, x, s) for s, x in steps], tag(HEAD), flat=True)
    for x in (-0.78, 0.78):
        hoop(m, sec * 0.9, x, 0.17, FIT)
    eye(m, 0.56 * 0.88, shaft="oct", collar="none", pommel="none")
    return body(-0.6, 0.6, 0.49, 0.49, 0.5)


def oak(m, rng):
    """A joiner's mallet: its faces angled so they land square, an iron
    strap round it either side of the handle."""
    out = np.array([[-1.3, 0.62], [-1.15, -0.62], [1.15, -0.62], [1.3, 0.62]])
    out = np.array(chamfer_poly(out, 0.05))
    m.extrude(SIDE, out, 1.0, tag(HEAD), bevel=0.05)
    for x in (-0.62, 0.62):
        hoop(m, chamfered_rect(0.62, 0.5, 0.05), x, 0.16, FIT)
    eye(m, 0.62, shaft="oct", collar="none", pommel="none")
    return body(-0.62, 0.62, 0.5, 0.62, 0.55)


def chamfer_poly(poly, c: float) -> list:
    """Every corner of an anticlockwise polygon cut by c."""
    poly = np.asarray(poly, float)
    k = len(poly)
    out = []
    for i in range(k):
        a, b, d = poly[i - 1], poly[i], poly[(i + 1) % k]
        out.append(b + unit(a - b) * c)
        out.append(b + unit(d - b) * c)
    return out


def brick(m, rng):
    """A brick on a stick: its corners chipped, a rusty sleeve bolted round
    the middle."""
    hz, hy, L = 0.5, 0.5, 1.15
    cuts = rng.uniform(0.03, 0.13, 4)
    sec = np.array([[hz - cuts[0], -hy], [hz, -hy + cuts[0]], [hz, hy - cuts[1]], [hz - cuts[1], hy],
                    [-hz + cuts[2], hy], [-hz, hy - cuts[2]], [-hz, -hy + cuts[3]], [-hz + cuts[3], -hy]])
    head_section(m, sec, -L, L, HEAD, 0.04, 0.05)
    head_section(m, chamfered_rect(hz + 0.05, hy + 0.05, 0.06), -0.32, 0.32, FIT, 0.02, 0.02)
    for sy in (-1, 1):
        for x in (-0.17, 0.17):
            rivet(m, (x, sy * (hy + 0.05), 0.0), (0, sy, 0), s=1.3)
    eye(m, hz + 0.05, cap=False, collar="none", pommel="none")
    return body(-0.32, 0.32, hy + 0.05, hz + 0.05, 0.5)


def concrete(m, rng):
    """A cast block with steel caps on both faces, rebar ends sticking out
    of its top."""
    hz, hy, L = 0.56, 0.5, 1.02
    head_section(m, chamfered_rect(hz, hy, 0.06), -L, L, HEAD, 0.0, 0.0)
    cap = chamfered_rect(hz + 0.05, hy + 0.05, 0.12)
    head_section(m, cap, -L - 0.2, -L + 0.08, FIT, 0.06, 0.02)
    head_section(m, cap, L - 0.08, L + 0.2, FIT, 0.02, 0.06)
    for sx in (-1, 1):
        for sy in (-1, 1):
            rivet(m, (sx * (L - 0.02), sy * (hy + 0.05), 0.0), (0, sy, 0), s=1.2)
    for x, y in ((-0.45, 0.2), (0.38, -0.18)):
        m.lathe(T(x, y, -hz + 0.05), [(0.045, -0.24), (0.05, -0.2), (0.05, 0.0)], 8, tag(FIT), caps=(True, False))
    eye(m, hz)
    return body(-0.6, 0.6, hy, hz, 0.6)


def granite(m, rng):
    """A hewn stone maul in an iron band studded with domed rivets."""
    L = 1.3
    hy, hz = 0.62, 0.74
    head_section(m, chamfered_rect(hz, hy, 0.16), -L, L, HEAD, 0.08, 0.08)
    head_section(m, chamfered_rect(hz + 0.04, hy + 0.04, 0.18), -0.34, 0.34, FIT, 0.015, 0.015)
    dome = [(0.075, 0.0), (0.07, 0.02), (0.045, 0.045), (0.0, 0.055)]
    for sy in (-1, 1):
        for x in (-0.19, 0.19):
            for z in (-0.42 * hz, 0.42 * hz):
                m.lathe(T(x, sy * (hy + 0.04), z) @ Rx(-90 * sy), dome, 8, tag(FIT), caps=(False, False))
    eye(m, hz)
    return body(-0.34, 0.34, hy + 0.04, hz + 0.04, 0.7)


def forged_face(m, x0: float, R: float, neck: float, x1: float, region: int = HEAD, n: int = 20) -> None:
    """A round striking face at x0 with a chamfered rim, necking in to
    radius `neck` by x1."""
    ring_x(m, [(R * 0.84, x0), (R * 0.97, x0 + 0.04), (R, x0 + 0.1), (R * 0.96, x0 + 0.32),
               (neck, x1 - 0.12), (neck * 0.98, x1)], region, n)


def steel(m, rng):
    """A claw hammer: a round face, and two tines curling down behind."""
    forged_face(m, -1.25, 0.4, 0.27, -0.4)
    hz, hy = 0.44, 0.31
    head_section(m, chamfered_rect(hz, hy, 0.09), -0.5, 0.42, HEAD, 0.03, 0.03)
    line = [(0.3, -0.32), (0.75, -0.27), (1.12, -0.1), (1.38, 0.18), (1.5, 0.5)]
    poly = outline(np.array(line), np.array([0.56, 0.46, 0.36, 0.24, 0.05]))
    for sy in (-1, 1):
        m.extrude(T(0, sy * 0.16, 0) @ Rx(90), poly, 0.24, tag(HEAD))
    eye(m, hz, grip="ridged")
    return body(-0.5, 0.42, hy, hz, 0.4)


def titanium(m, rng):
    """A cross-peen: a square face, and a wedge behind with its edge across."""
    face = chamfered_rect(0.43, 0.43, 0.12)
    m.loft(X, [xs(face, -1.2, 0.9), xs(face, -1.16), xs(face, -0.8), xs(face, -0.5, 0.86)], tag(HEAD), flat=True)
    hz, hy = 0.42, 0.33
    head_section(m, chamfered_rect(hz, hy, 0.08), -0.55, 0.45, HEAD, 0.03, 0.0)
    m.loft(X, [xs(chamfered_rect(hz, hy, 0.08), 0.45), xs(chamfered_rect(0.24, 0.35, 0.05), 1.0),
               xs(chamfered_rect(0.05, 0.36, 0.02), 1.38)], tag(HEAD), caps=(False, True), flat=True)
    eye(m, hz, shaft="oct", grip="ridged")
    return body(-0.55, 0.45, hy, hz, 0.43)


def silver(m, rng):
    """A ball-peen: a round face and a ball behind, on a slim waist."""
    forged_face(m, -1.22, 0.38, 0.25, -0.45)
    hz, hy = 0.42, 0.32
    head_section(m, chamfered_rect(hz, hy, 0.12), -0.52, 0.42, HEAD, 0.04, 0.04)
    ring_x(m, [(0.3, 0.38), (0.22, 0.56), (0.25, 0.7)], HEAD)
    sphere(m, 1.03, 0.38, HEAD, start=-0.72)
    eye(m, hz, pommel="knob")
    return body(-0.52, 0.42, hy, hz, 0.38)


def adamantite(m, rng):
    """A war hammer: a square face, a curved spike behind, a spike on top,
    langets down the handle."""
    face = chamfered_rect(0.4, 0.4, 0.1)
    m.loft(X, [xs(face, -1.18, 0.9), xs(face, -1.13), xs(face, -0.86), xs(face, -0.55, 0.85)], tag(HEAD), flat=True)
    hz, hy = 0.46, 0.34
    head_section(m, chamfered_rect(hz, hy, 0.1), -0.6, 0.5, HEAD, 0.03, 0.0)
    path = [(0.45, 0, -0.05), (0.85, 0, -0.02), (1.25, 0, 0.1), (1.55, 0, 0.32)]
    sq = [0.3, 0.2, 0.1, 0.01]
    m.loft(np.eye(4), _square_loops(path, sq), tag(HEAD), caps=(False, True), flat=True)
    spike(m, (0.0, 0.0, -hz + 0.02), (0, 0, -1), 0.2, 0.55, HEAD)
    eye(m, hz, cap=False, collar="langets", pommel="spike")
    return body(-0.6, 0.5, hy, hz, 0.4)


def _square_loops(path, half) -> list:
    """Square sections (corner up) along a path in the XZ plane."""
    P = np.asarray(path, float)
    loops = []
    for i, (p, h) in enumerate(zip(P, half)):
        d = unit(P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)])
        u = unit(np.cross(d, [0, 1.0, 0]))  # in the XZ plane, square to the path
        v = np.cross(d, u)
        h = max(h, 0.004)
        loops.append(np.array([p + h * u, p + h * v, p - h * u, p - h * v]))
    return loops


def marble(m, rng):
    """A fluted column between gilded mouldings and square marble ends."""
    a = np.linspace(0, 2 * PI, 72, endpoint=False)
    r = 0.47 * (1 - 0.13 * np.clip(np.cos(12 * a) * 1.15, 0, 1) ** 0.5)
    flutes = np.column_stack([np.cos(a) * r, np.sin(a) * r])
    m.loft(X, [xs(flutes, -0.82), xs(flutes, 0.0), xs(flutes, 0.82)], tag(HEAD), caps=(False, False))
    for sx in (-1, 1):
        x = sx * 0.82
        prof = [(0.45, x), (0.53, x + sx * 0.05), (0.53, x + sx * 0.1), (0.47, x + sx * 0.13), (0.5, x + sx * 0.16),
                (0.58, x + sx * 0.23)]
        ring_x(m, sorted(prof, key=lambda p: p[1]), FIT, 24)
    end = chamfered_rect(0.6, 0.6, 0.06)
    head_section(m, end, -1.3, -1.05, HEAD, 0.04, 0.0)
    head_section(m, end, 1.05, 1.3, HEAD, 0.0, 0.04)
    eye(m, 0.47, cap=False)
    return body(-0.8, 0.8, 0.47, 0.47, 0.6)


def obsidian(m, rng):
    """Knapped volcanic glass, flaked into facets, in two silver hoops."""
    secs = lump(m, -1.22, 1.22, 0.64, rng, sides=7, rings=6, jag=0.15, rounding=0.5)
    for x, sec in (secs[1], secs[-2]):
        hoop(m, sec, x, 0.16, FIT)
    eye(m, 0.5, cap=False)
    return body(-0.5, 0.5, 0.6, 0.6, 0.5)


def quartz(m, rng):
    """A six-sided crystal, its point behind, set in silver collars."""
    s = rng.uniform(0.97, 1.03)
    hy, hz = 0.52 * s, 0.62 * s
    head_section(m, chamfered_rect(hz, hy, 0.1), -0.45 * s, 0.45 * s, FIT, 0.03, 0.03)
    hexa = regular(6, 0.64 * s, PI / 6)
    m.prism(X, hexa, [(-1.34 * s, 0.12 * s), (-1.24 * s, 0.0), (-0.4 * s, 0.0)], tag(HEAD), caps=(True, False))
    m.prism(X, hexa, [(0.4 * s, 0.0), (1.02 * s, 0.0)], tag(HEAD), caps=(False, False))
    m.pyramid(T(1.02 * s, 0, 0) @ X, hexa, 0, 0.62 * s, tag(HEAD), cap=False)
    prong = regular(6, 0.7 * s, PI / 6)
    for x0, x1 in ((-0.64, -0.42), (0.42, 0.64)):
        m.prism(X, prong, bevelled(x0 * s, x1 * s, 0.015, 0.015), tag(FIT))
    eye(m, hz)
    return body(-0.45 * s, 0.45 * s, hy, hz, 0.6)


def coral(m, rng):
    """A knob of coral with branches budding all over it."""
    ring_x(m, [(0.48, -1.2), (0.56, -1.12), (0.6, -0.8), (0.62, 0.0), (0.56, 0.7), (0.4, 1.0), (0.0, 1.12)], HEAD, 18)
    for _ in range(11):
        x = rng.uniform(-0.7, 0.8)
        ang = rng.uniform(-PI * 0.72, PI * 0.72)  # round the head, never under it
        rad = 0.6 if x < 0.5 else 0.5
        n = np.array([0.15 * (x > 0.3), np.sin(ang), -np.cos(ang)])
        base = np.array([x, np.sin(ang) * rad * 0.8, -np.cos(ang) * rad * 0.8])
        L = rng.uniform(0.35, 0.6)
        d = unit(n + rng.normal(0, 0.25, 3))
        r0 = rng.uniform(0.1, 0.14)
        mid = base + d * L * 0.55
        for j, side in enumerate((1, -1) if rng.uniform() < 0.6 else (1,)):
            fork = unit(d + side * 0.6 * unit(np.cross(d, [1.0, 0.0, 0.0]) + 1e-6) + np.array([0, 0, -0.3]))
            tip = mid + fork * L * 0.5
            path = [base, mid, tip, tip + fork * r0 * 0.5] if j == 0 else [mid - d * 0.05, mid + fork * L * 0.25, mid + fork * L * 0.42]
            radii = [r0, r0 * 0.85, r0 * 0.7, r0 * 0.25] if j == 0 else [r0 * 0.75, r0 * 0.6, r0 * 0.2]
            tube(m, path, radii, HEAD, k=9)
    for x in (-0.95, 0.55):
        ring_x(m, [(0.58, x - 0.06), (0.65, x - 0.04), (0.65, x + 0.04), (0.6, x + 0.06)], FIT, 20)
    eye(m, 0.62, cap=False)
    return body(-0.5, 0.5, 0.62, 0.62, 0.5)


def gold(m, rng):
    """A goldsmith's double face: two flared round faces, an octagonal waist
    ringed with engraved grooves."""
    for sx in (-1, 1):
        prof = [(0.36, sx * 1.25), (0.42, sx * 1.21), (0.44, sx * 1.12), (0.38, sx * 1.02), (0.32, sx * 0.6)]
        ring_x(m, sorted(prof, key=lambda p: p[1]), HEAD, 22)
    m.lathe(X, [(0.32, -0.62), (0.36, -0.5), (0.36, 0.5), (0.32, 0.62)], 8, tag(ENGRAVE), flat=True, phase=PI / 8)
    head_section(m, regular(8, 0.44, PI / 8), -0.3, 0.3, HEAD, 0.04, 0.04)
    eye(m, 0.41, cap=False)
    return body(-0.3, 0.3, 0.41, 0.41, 0.42)


def amethyst(m, rng):
    """A geode: a crusted stone broken open on both faces, purple inside,
    crystal points through its crust, in a gold band."""
    secs = lump(m, -1.2, 1.15, 0.66, rng, sides=10, rings=6, jag=0.1, rounding=0.45, region=ACCENT, ends=HEAD)
    for _ in range(4):  # clusters breaking through the crust
        x = rng.uniform(-0.6, 0.7)
        ang = rng.uniform(-PI * 0.6, PI * 0.6)
        d0 = unit([rng.normal(0, 0.3), np.sin(ang), -np.cos(ang)])
        for _ in range(3):
            d = unit(d0 + rng.normal(0, 0.3, 3))
            r = rng.uniform(0.07, 0.12)
            point(m, np.array([x, 0, 0]) + d0 * 0.5, d, r, rng.uniform(0.1, 0.22), r * 1.4, HEAD)
    hoop(m, secs[2][1], secs[2][0] * 0.5 + secs[3][0] * 0.5, 0.2, FIT)
    eye(m, 0.55, cap=False)
    return body(-0.3, 0.3, 0.66, 0.66, 0.5)


# ---------------------------------------------------------------- rare


def fossil(m, rng):
    """A fossil spine: five vertebrae, each with its spine and wings."""
    for i, x in enumerate((-1.0, -0.5, 0.0, 0.5, 1.0)):
        w = 0.21
        k = 1.0 - 0.06 * abs(i - 2)
        ring_x(m, [(0.36 * k, x - w), (0.42 * k, x - w + 0.04), (0.4 * k, x - 0.1), (0.35 * k, x), (0.4 * k, x + 0.1),
                   (0.42 * k, x + w - 0.04), (0.36 * k, x + w)], HEAD, 18)
        if i < 4:
            ring_x(m, [(0.3, x + w - 0.02), (0.32, x + 0.25), (0.3, x + 0.5 - w + 0.02)], HEAD, 14)
        fin = np.array([[-0.13, 0.0], [0.13, 0.0], [0.22, 0.42 * k], [0.16, 0.5 * k], [0.06, 0.48 * k]])
        blade(m, side_at(0.0, x, -0.3 * k), fin, 0.12, tag(HEAD), edge=0.6)
        for sy in (-1, 1):
            tube(m, [(x, sy * 0.3 * k, 0.02), (x + 0.04, sy * 0.52 * k, 0.08), (x + 0.07, sy * 0.66 * k, 0.16)],
                 [0.07, 0.05, 0.03], HEAD, k=8)
    eye(m, 0.42, cap=False, collar="band")
    return body(-0.25, 0.25, 0.42, 0.42, 0.42)


def ice(m, rng):
    """A block of ice in steel hoops, shards bursting from its top and back."""
    secs = lump(m, -1.18, 0.78, 0.56, rng, sides=7, rings=5, jag=0.08, rounding=0.35)
    for x, sec in (secs[1], secs[3]):
        hoop(m, sec, x, 0.16, FIT)
    for at, d, r, L in (((0.7, 0.0, -0.05), (1, 0, -0.15), 0.24, 0.42), ((0.5, 0.12, -0.3), (0.6, 0.3, -1), 0.16, 0.3),
                        ((0.1, -0.15, -0.38), (0.2, -0.4, -1), 0.13, 0.22), ((-0.45, 0.1, -0.4), (-0.3, 0.2, -1), 0.11, 0.18),
                        ((0.62, -0.2, 0.15), (1, -0.5, 0.4), 0.12, 0.2)):
        point(m, np.array(at), np.array(d, float), r, L, r * 1.6, HEAD)
    eye(m, 0.55, cap=False)
    return body(-0.4, 0.4, 0.56, 0.56, 0.5)


def emerald(m, rng):
    """A long emerald-cut stone held in four gold claws."""
    sec = chamfered_rect(0.42, 0.34, 0.11)
    m.prism(X, sec, [(-1.32, 0.17), (-1.27, 0.09), (-1.19, 0.0), (1.19, 0.0), (1.27, 0.09), (1.32, 0.17)], tag(HEAD))
    head_section(m, chamfered_rect(0.47, 0.39, 0.14), -0.3, 0.3, FIT, 0.03, 0.03)
    for cu in (-1, 1):
        for cy in (-1, 1):
            c = np.array([cu * 0.37, cy * 0.29]) * 1.08
            for sx in (-1, 1):
                p = [(sx * 0.25, c[1], -c[0]), (sx * 0.9, c[1], -c[0]), (sx * 1.16, c[1] * 1.02, -c[0] * 1.02),
                     (sx * 1.26, c[1] * 0.82, -c[0] * 0.82)]
                tube(m, p if sx > 0 else p[::-1], [0.045, 0.045, 0.04, 0.02][:: (1 if sx > 0 else -1)], FIT, k=7)
    eye(m, 0.47, cap=False, pommel="gem")
    return body(-0.3, 0.3, 0.39, 0.47, 0.4)


def runestone(m, rng):
    """A standing stone laid on its side, carved with runes, capped in
    mithril at both ends."""
    hz, hy, L = 0.66, 0.44, 1.02
    sec = chamfered_rect(hz, hy, 0.13)

    def runes(a, i):  # the long sides of the middle band
        return tag(ENGRAVE) if a == 1 and i in (3, 7) else None

    m.prism(X, sec, [(-L, 0.05), (-L + 0.05, 0.0), (L - 0.05, 0.0), (L, 0.05)], tag(HEAD), side_tag=runes)
    capsec = chamfered_rect(hz + 0.04, hy + 0.04, 0.16)
    for sx in (-1, 1):
        x0, x1 = sorted((sx * (L - 0.04), sx * (L + 0.18)))
        prof = [(x0, 0.02), (x0 + 0.02, 0.0), (x1 - 0.06, 0.0), (x1, 0.08)] if sx > 0 else \
            [(x0, 0.08), (x0 + 0.06, 0.0), (x1 - 0.02, 0.0), (x1, 0.02)]
        m.prism(X, capsec, prof, tag(FIT))
        spike(m, (sx * (L + 0.07), 0.0, -hz - 0.03), (sx * 0.35, 0, -1), 0.09, 0.3, FIT)
    eye(m, hz, cap=False, collar="band", pommel="knob")
    return body(-0.6, 0.6, hy, hz, 0.6)


def sapphire(m, rng):
    """An octagonal step cut through a silver bezel."""
    sec = regular(8, 0.58, PI / 8)
    m.prism(X, sec, [(-1.3, 0.21), (-1.27, 0.14), (-1.22, 0.07), (-1.15, 0.0), (1.15, 0.0), (1.22, 0.07),
                     (1.27, 0.14), (1.3, 0.21)], tag(HEAD))
    m.prism(X, regular(8, 0.64, PI / 8), bevelled(-0.34, 0.34, 0.03, 0.03), tag(FIT))
    for sx in (-1, 1):
        m.prism(X, regular(8, 0.62, PI / 8), bevelled(sx * 0.7 - 0.05, sx * 0.7 + 0.05, 0.015, 0.015), tag(FIT))
    eye(m, 0.62, cap=False, pommel="gem")
    return body(-0.34, 0.34, 0.6, 0.6, 0.45)


def ruby(m, rng):
    """A brilliant-cut ruby: its table the face, its pavilion pointing
    back, held by a gold band and six claws."""
    rings = [(0.34, -1.26, 0), (0.5, -1.12, 0.5), (0.62, -0.92, 0), (0.64, -0.84, 0), (0.64, -0.76, 0),
             (0.48, -0.2, 0.5), (0.22, 0.48, 0), (0.0, 0.98, 0.5)]
    facet_lathe(m, X, rings, 16, tag(HEAD), caps=(True, False))
    ring_x(m, [(0.44, -0.18), (0.5, -0.14), (0.47, 0.12), (0.42, 0.16)], FIT, 24)
    for k in range(6):
        a = (k + 0.5) * PI / 3
        d = np.array([0.0, np.sin(a), -np.cos(a)])
        p = [np.array([-0.1, 0, 0]) + d * 0.47, np.array([-0.55, 0, 0]) + d * 0.61, np.array([-0.82, 0, 0]) + d * 0.68,
             np.array([-0.95, 0, 0]) + d * 0.6]
        tube(m, p, [0.045, 0.042, 0.035, 0.018], FIT, k=7)
    eye(m, 0.46, cap=False, collar="band", pommel="gem")
    return body(-0.18, 0.16, 0.5, 0.5, 0.34)


def damascus(m, rng):
    """A bearded cross-peen: an octagonal face, the body dropping into a
    beard in front of the handle, and a long peen."""
    m.lathe(X, [(0.38, -1.26), (0.42, -1.22), (0.42, -1.1), (0.34, -0.8), (0.33, -0.5)], 8, tag(HEAD), flat=True,
            phase=PI / 8)
    beard = np.array([[-0.55, 0.44], [-0.55, -0.4], [-0.42, -0.95], [-0.2, -0.88], [0.0, -0.4], [0.45, -0.36],
                      [0.45, 0.44]])
    m.extrude(SIDE, chamfer_poly(beard, 0.04), 0.6, tag(HEAD))
    hz, hy = 0.44, 0.3
    m.loft(X, [xs(chamfered_rect(hz, hy, 0.08), 0.45), xs(chamfered_rect(0.26, 0.33, 0.05), 1.05),
               xs(chamfered_rect(0.06, 0.34, 0.02), 1.45)], tag(HEAD), caps=(False, True), flat=True)
    eye(m, hz, cap=False, collar="langets", grip="ridged", pommel="knob")
    return body(-0.55, 0.45, hy, hz, 0.42)


def gnarled(m, x0: float, x1: float, R: float, rng, region: int, lobes: int = 3, depth: float = 0.12,
            twist: float = 0.9, k: int = 28, rings: int = 11) -> list:
    """A knotted log along the head: lobed, twisting, swelling and
    narrowing, its end grain flat at both ends. Returns its rings."""
    a = np.linspace(0, 2 * PI, k, endpoint=False)
    out = []
    ph = rng.uniform(0, 2 * PI, 3)
    for i, x in enumerate(np.linspace(x0, x1, rings)):
        t = (x - x0) / (x1 - x0)
        swell = R * (1 + 0.08 * np.sin(5.1 * x + ph[0]) + 0.05 * np.sin(9.3 * x + ph[1]))
        if i == 0 or i == rings - 1:
            swell *= 0.94
        r = swell * (1 + depth * np.sin(lobes * a + twist * x + ph[2]) + 0.05 * np.sin((lobes + 2) * a - 1.7 * x))
        out.append((x, np.column_stack([np.cos(a) * r, np.sin(a) * r])))
    m.loft(X, [xs(s, x) for x, s in out], tag(region))
    return out


def surface(rings, x: float, ang: float) -> float:
    """How far out a lofted log's surface is at x, at angle ang round it
    (0 up, toward +Y): between its two nearest rings."""
    xs_ = np.array([r[0] for r in rings])
    i = int(np.clip(np.searchsorted(xs_, x) - 1, 0, len(rings) - 2))
    t = (x - xs_[i]) / (xs_[i + 1] - xs_[i])
    out = []
    for sec in (rings[i][1], rings[i + 1][1]):
        a = np.mod(np.arctan2(sec[:, 1], sec[:, 0]), 2 * PI)
        rad = np.linalg.norm(sec, axis=1)
        order = np.argsort(a)
        out.append(np.interp(np.mod(ang, 2 * PI), a[order], rad[order], period=2 * PI))
    return float(out[0] * (1 - t) + out[1] * t)


def enchantedbark(m, rng):
    """A gnarled branch wound round with mithril vines."""
    rings = gnarled(m, -1.25, 1.2, 0.58, rng, HEAD, lobes=3, depth=0.13, twist=1.1)
    for ph in (0.0, PI):
        path = []
        for x in np.linspace(-0.95, 0.95, 40):
            ang = ph + 3.2 * x
            path.append((x, *(np.array([np.sin(ang), -np.cos(ang)]) * (surface(rings, x, ang) + 0.015))))
        tube(m, path, [0.035] * len(path), FIT, k=7)
    eye(m, 0.55, cap=False, collar="band", shaft="knot", pommel="none")
    return body(-0.5, 0.5, 0.6, 0.6, 0.5)


def magma(m, rng):
    """Basalt columns bound in meteoric iron, the magma between them."""
    r = 0.2
    centres = [(0.0, 0.0)] + [(np.cos(a) * r * 1.74, np.sin(a) * r * 1.74) for a in np.arange(6) * PI / 3 + PI / 6]
    for i, (u, v) in enumerate(centres):
        x0 = -1.3 if i == 0 else rng.uniform(-1.22, -1.08)
        x1 = rng.uniform(1.0, 1.26)
        tilt = rng.uniform(0.0, 0.06)
        m.prism(T(0, v, -u) @ X, regular(6, r, 0.0), [(x0, 0.03), (x0 + 0.03, 0.0), (x1 - 0.03, 0.0), (x1, 0.03 + tilt)],
                tag(HEAD))
    band = regular(12, 0.56, 0.0)
    for x in (-0.62, 0.55):
        hoop(m, band, x, 0.2, FIT)
    eye(m, 0.52, cap=False, collar="band", grip="ridged")
    return body(-0.55, 0.55, 0.56, 0.56, 0.3)


def topaz(m, rng):
    """A topaz crystal cradled in curving silver arms."""
    sec = np.array([[0.46, 0.0], [0.3, 0.36], [-0.3, 0.36], [-0.46, 0.0], [-0.3, -0.36], [0.3, -0.36]])
    m.prism(X, sec, [(-1.22, 0.1), (-1.15, 0.0), (0.7, 0.0)], tag(HEAD), caps=(True, False))
    m.pyramid(T(0.7, 0, 0) @ X, sec, 0, 0.6, tag(HEAD), cap=False)
    m.prism(T(0, 0, 0.5) @ X, chamfered_rect(0.12, 0.3, 0.05), bevelled(-0.45, 0.45, 0.03, 0.03), tag(FIT))
    for sy in (-1, 1):
        for sx in (-1, 1):
            a = np.linspace(0, 1, 8)
            path = [(sx * (0.3 + 0.75 * t), sy * (0.39 + 0.02 * np.sin(PI * t)), 0.48 - 0.95 * t ** 1.4) for t in a]
            tube(m, path if sx > 0 else path, [0.05] * 6 + [0.04, 0.02], FIT, k=7)
    eye(m, 0.58, cap=False, collar="band", pommel="gem")
    return body(-0.45, 0.45, 0.4, 0.5, 0.42)


def moonwood(m, rng):
    """A round moonwood mallet with a silver crescent moon on each side."""
    R, L = 0.6, 1.2
    ring_x(m, [(R * 0.9, -L), (R * 0.98, -L + 0.05), (R, -L + 0.14), (R * 1.04, 0.0), (R, L - 0.14),
               (R * 0.98, L - 0.05), (R * 0.9, L)], HEAD, 24)
    for sx in (-1, 1):
        x = sx * (L - 0.07)
        ring_x(m, [(R * 0.98, x - 0.07), (R * 1.03, x - 0.05), (R * 1.03, x + 0.05), (R * 0.98, x + 0.07)], FIT, 24)
    moon = crescent(0.46, 0.2)
    for sy in (-1, 1):
        m.extrude(T(0, sy * 0.5, 0) @ SIDE @ Rz(90), moon, 0.24, tag(FIT))
    eye(m, R * 1.04, collar="none", pommel="ring")
    return body(-0.5, 0.5, R, R, 0.55)


def meteorite(m, rng):
    """A meteor, lumpy and pitted, forged onto an iron face."""
    forged_face(m, -1.28, 0.48, 0.42, -0.7, region=FIT)
    secs = lump(m, -0.8, 1.15, 0.66, rng, sides=11, rings=7, jag=0.13, rounding=0.6, flat=False)
    hoop(m, secs[1][1], secs[1][0] + 0.06, 0.18, FIT)
    eye(m, 0.6, cap=False, collar="band", pommel="knob")
    return body(-0.5, 0.5, 0.62, 0.62, 0.48)


def cluster(m, rng):
    """Crystals grown in every direction off a lump of rock, the biggest
    one ground flat to strike with."""
    secs = lump(m, -0.75, 0.95, 0.52, rng, sides=9, rings=5, jag=0.15, rounding=0.5, region=ACCENT)
    m.prism(X, regular(6, 0.36, PI / 6), [(-1.3, 0.06), (-1.25, 0.0), (-0.45, 0.0)], tag(HEAD), caps=(True, False))
    for _ in range(9):
        x = rng.uniform(-0.4, 0.8)
        ang = rng.uniform(-PI * 0.7, PI * 0.7)
        d = unit([rng.normal(0.25, 0.35), np.sin(ang), -np.cos(ang)])
        r = rng.uniform(0.08, 0.17)
        point(m, np.array([x, 0, 0]) + d * 0.32, d, r, rng.uniform(0.15, 0.45), r * 1.5, HEAD)
    hoop(m, secs[1][1], secs[1][0], 0.16, FIT)
    eye(m, 0.5, cap=False, collar="band", pommel="gem")
    return body(-0.4, 0.4, 0.52, 0.52, 0.36)


def lightning(m, rng):
    """A storm-split rock in copper hoops, lightning bolts bursting out of
    its top and back."""
    n = 10
    radii = 0.68 * rng.uniform(0.94, 1.06, n)
    ang = np.linspace(0, 2 * PI, n, endpoint=False) + rng.uniform(-0.08, 0.08, n)
    sec = np.column_stack([np.cos(ang) * radii, np.sin(ang) * radii * 0.9])
    head_section(m, sec, -1.25, 1.2, HEAD, 0.08, 0.1)
    for x in (-0.52, 0.52):
        hoop(m, sec, x, 0.25, FIT)
    bolt = zigzag(0.95, 0.42)
    m.extrude(side_at(0.0, 0.0, -0.55) @ Rz(78), bolt, 0.1, tag(HEAD))
    m.extrude(side_at(0.0, 1.05, -0.1) @ Rz(12), bolt * 0.8, 0.1, tag(HEAD))
    hz = float(np.max(np.abs(sec[:, 0])))
    eye(m, hz * 0.9, cap=False, collar="band", grip="ridged")
    return body(-0.6, 0.6, float(np.max(np.abs(sec[:, 1]))), hz, 0.66)


def lunar(m, rng):
    """Twin moons on a silver bar, a crescent arching over them and a ring
    round each."""
    sphere(m, -0.72, 0.54, HEAD, n=22, start=-0.84)
    ring_x(m, [(0.0, 0.26), (0.3, 0.34), (0.44, 0.5), (0.48, 0.76), (0.44, 1.02), (0.3, 1.18), (0.0, 1.25)], HEAD, 22)
    ring_x(m, [(0.2, -0.3), (0.17, -0.1), (0.17, 0.1), (0.2, 0.32)], FIT, 16)
    head_section(m, chamfered_rect(0.28, 0.25, 0.07), -0.2, 0.2, FIT, 0.03, 0.03)
    arch = crescent(0.85, 0.32, n=16, a0=0.1 * PI, a1=0.9 * PI)
    m.extrude(side_at(0.0, 0.0, -0.12), arch, 0.09, tag(FIT))
    for x, r, tilt in ((-0.72, 0.7, 22), (0.76, 0.62, -18)):
        m.torus(T(x, 0, 0) @ X @ Ry(tilt), r, 0.022, tag(FIT), n=30, k=6)
    eye(m, 0.28, cap=False, collar="band", pommel="gem")
    return body(-0.2, 0.2, 0.25, 0.28, 0.44)


def mithril(m, rng):
    """An elven hammer: a slender round face on a long neck, a leaf blade
    behind and another rising from its top, filigree down its body."""
    ring_x(m, [(0.3, -1.3), (0.36, -1.26), (0.37, -1.17), (0.3, -0.98), (0.22, -0.7), (0.2, -0.45)], HEAD, 20)
    hexa = regular(6, 0.38, 0.0)
    m.prism(X, hexa, [(-0.5, 0.06), (-0.44, 0.0), (0.4, 0.0), (0.46, 0.06)], tag(ENGRAVE))
    blade(m, side_at(0.0, 0.38, -0.04) @ Rz(-8), leaf(1.05, 0.5), 0.1, tag(HEAD), edge=0.55)
    blade(m, side_at(0.0, 0.05, -0.3) @ Rz(70), leaf(0.6, 0.3), 0.08, tag(HEAD), edge=0.55)
    eye(m, 0.38, cap=False, collar="langets", pommel="gem")
    return body(-0.5, 0.45, 0.33, 0.38, 0.36)


def opal(m, rng):
    """A great oval cabochon through a gold bezel with claws."""
    a, b = 1.25, 0.6
    t = np.linspace(-0.92, 1.0, 16)
    prof = [(b * np.sqrt(max(1 - tt * tt, 0.0)), a * tt) for tt in t]
    ring_x(m, prof, HEAD, 26)
    ring_x(m, [(0.6, -0.34), (0.665, -0.3), (0.665, 0.3), (0.6, 0.34)], FIT, 26)
    for k in range(8):
        ang = (k + 0.5) * PI / 4
        if np.cos(ang) < -0.8:
            continue  # leave the underside for the handle
        d = np.array([0.0, np.sin(ang), -np.cos(ang)])
        for sx in (-1, 1):
            x0, x1 = sx * 0.3, sx * 0.55
            r0 = 0.66
            r1 = b * np.sqrt(1 - (x1 / a) ** 2) + 0.02
            tube(m, [np.array([x0, 0, 0]) + d * r0, np.array([(x0 + x1) / 2, 0, 0]) + d * (r0 + 0.01),
                     np.array([x1, 0, 0]) + d * r1], [0.04, 0.035, 0.02], FIT, k=6)
    eye(m, 0.62, cap=False, collar="band", pommel="gem")
    return body(-0.34, 0.34, 0.66, 0.66, 0.42)


def livingwood(m, rng):
    """A living trunk, twisted as it grew, in-living leaves sprouting from it."""
    rings = gnarled(m, -1.25, 1.2, 0.56, rng, HEAD, lobes=5, depth=0.1, twist=2.4, k=36)
    for x, sec in (rings[2], rings[-3]):
        hoop(m, sec, x, 0.16, FIT)
    for i, (x, ang, L) in enumerate(((0.45, -0.3, 0.5), (0.85, 0.5, 0.42), (-0.1, 0.25, 0.38), (1.15, -0.1, 0.45))):
        d = unit([0.35 if x > 0.6 else 0.1, np.sin(ang), -np.cos(ang)])
        base = np.array([x, 0, 0]) + d * 0.5
        twig = base + d * 0.16
        tube(m, [base, twig], [0.04, 0.025], HEAD, k=6)
        f = aim(twig, d) @ Ry(-90) @ Rz(rng.uniform(-30, 30))
        blade(m, f, leaf(L, L * 0.45, bend=0.12), 0.035, tag(ACCENT), edge=0.7)
    eye(m, 0.55, cap=False, collar="none", shaft="knot", pommel="flare")
    return body(-0.5, 0.5, 0.58, 0.58, 0.5)


def orichalcum(m, rng):
    """A stepped ziggurat face, an engraved body, and a trident behind."""
    for x0, x1, h in ((-1.3, -1.13, 0.27), (-1.13, -0.93, 0.36), (-0.93, -0.66, 0.45)):
        head_section(m, chamfered_rect(h, h, 0.05), x0, x1, HEAD, 0.02, 0.0)
    hz, hy = 0.5, 0.4

    def lines(a, i):
        return tag(ENGRAVE) if i in (3, 7) else None

    m.prism(X, chamfered_rect(hz, hy, 0.1), bevelled(-0.66, 0.5, 0.0, 0.03), tag(HEAD), side_tag=lines)
    spike(m, (0.45, 0.0, 0.0), (1, 0, 0), 0.2, 1.1, HEAD)
    for sy in (-1, 1):
        path = [(0.4, sy * 0.2, 0.0), (0.75, sy * 0.42, 0.0), (1.05, sy * 0.52, 0.0), (1.3, sy * 0.5, 0.0)]
        m.loft(np.eye(4), _flat_loops(path, [0.11, 0.1, 0.07, 0.005]), tag(HEAD), caps=(False, True), flat=True)
    eye(m, hz, cap=False, collar="langets", pommel="spike")
    return body(-0.66, 0.5, hy, hz, 0.3)


def _flat_loops(path, half) -> list:
    """Square sections (corner up) along a path in the XY plane."""
    P = np.asarray(path, float)
    loops = []
    for i, (p, h) in enumerate(zip(P, half)):
        d = unit(P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)])
        u = np.array([0.0, 0.0, -1.0])
        v = np.cross(d, u)
        h = max(h, 0.004)
        loops.append(np.array([p + h * u, p + h * v, p - h * u, p - h * v]))
    return loops


def frostheart(m, rng):
    """A heart of ice in mithril hoops, crowned with icicles and dripping
    them below."""
    secs = lump(m, -1.2, 1.05, 0.58, rng, sides=8, rings=6, jag=0.07, rounding=0.4)
    for x, sec in (secs[1], secs[-2]):
        hoop(m, sec, x, 0.15, FIT)
    for i, x in enumerate(np.linspace(-0.75, 0.8, 7)):
        L = 0.62 - 0.08 * abs(i - 3) + rng.uniform(-0.05, 0.05)
        point(m, (x, rng.uniform(-0.06, 0.06), -0.42), (0.12 * (x / 0.8), 0, -1), 0.09, L * 0.35, L * 0.65, HEAD)
    for x in (-1.0, -0.62, 0.6, 0.9):
        for sy in (-1, 1):
            point(m, (x, sy * 0.3, 0.38), (0, 0.15 * sy, 1), 0.06, 0.04, 0.2 + 0.08 * (abs(x) < 0.7), HEAD)
    eye(m, 0.55, cap=False, collar="band", pommel="gem")
    return body(-0.5, 0.5, 0.58, 0.58, 0.45)


def prism(m, rng):
    """A triangular prism, banded in mithril at its waist and both ends."""
    tri = regular(3, 0.68, 0.0)
    m.prism(X, tri, [(-1.3, 0.12), (-1.25, 0.06), (-1.18, 0.0), (1.18, 0.0), (1.25, 0.06), (1.3, 0.12)], tag(HEAD))
    m.prism(X, regular(3, 0.78, 0.0), bevelled(-0.3, 0.3, 0.04, 0.04), tag(FIT))
    for sx in (-1, 1):
        m.prism(X, regular(3, 0.74, 0.0), bevelled(sx * 0.86 - 0.05, sx * 0.86 + 0.05, 0.02, 0.02), tag(FIT))
    eye(m, 0.39, cap=False, collar="band", pommel="gem")
    return body(-0.3, 0.3, 0.6, 0.6, 0.45)


def molten(m, rng):
    """A crucible: molten metal glowing in an iron cage, iron faces at its
    ends."""
    ring_x(m, [(0.34, -1.06), (0.42, -0.95), (0.44, 0.0), (0.42, 0.95), (0.34, 1.06)], HEAD, 20)
    for sx in (-1, 1):
        x0, x1 = sorted((sx * 1.0, sx * 1.3))
        m.prism(X, regular(8, 0.58, PI / 8), [(x0, 0.06 if sx > 0 else 0.03), (x0 + 0.04, 0.0), (x1 - 0.04, 0.0),
                                                 (x1, 0.03 if sx > 0 else 0.06)], tag(FIT))
    for k in range(8):
        a = k * PI / 4 + PI / 8
        if np.cos(a) < -0.9:
            continue  # the handle goes in underneath
        c = np.array([np.cos(a), np.sin(a)]) * 0.5
        m.prism(T(0, c[1], -c[0]) @ X, chamfered_rect(0.045, 0.045, 0.012), [(-1.0, 0.0), (1.0, 0.0)], tag(FIT),
                caps=(False, False))
    head_section(m, regular(8, 0.56, PI / 8), -0.16, 0.16, FIT, 0.02, 0.02)
    eye(m, 0.56, cap=False, collar="band", grip="ridged", pommel="ring")
    return body(-0.16, 0.16, 0.58, 0.58, 0.55)


def soulsteel(m, rng):
    """A winged hammer: a hexagonal face, an inlaid body and two swept
    wing blades behind, a spike on top."""
    m.lathe(X, [(0.36, -1.3), (0.41, -1.25), (0.41, -1.12), (0.32, -0.8), (0.3, -0.5)], 6, tag(HEAD), flat=True)
    hz, hy = 0.46, 0.34

    def inlay(a, i):
        return tag(ENGRAVE) if a == 1 and i in (3, 7) else None

    m.prism(X, chamfered_rect(hz, hy, 0.1), [(-0.55, 0.03), (-0.52, 0.0), (0.42, 0.0), (0.45, 0.03)], tag(HEAD),
            side_tag=inlay)
    wing = np.array([[0.28, -0.2], [0.75, -0.1], [1.25, 0.2], [1.62, 0.78], [1.4, 0.62], [1.42, 0.45],
                     [1.2, 0.38], [1.22, 0.2], [0.98, 0.14], [0.98, 0.0], [0.6, 0.12], [0.28, 0.25]])
    for sy in (-1, 1):
        blade(m, side_at(sy * 0.16), wing, 0.1, tag(HEAD), edge=0.85)
    spike(m, (0.0, 0.0, -hz + 0.02), (0, 0, -1), 0.17, 0.45, HEAD)
    eye(m, hz, cap=False, collar="langets", pommel="spike", grip="ridged")
    return body(-0.55, 0.45, hy, hz, 0.41)


def flared(m, x0: float, x1: float, R: float, neck: float, region: int, sx: int, n: int = 24) -> None:
    """A round face at x0 on a neck narrowing toward x1 (sx = which way the
    face looks)."""
    a, b = (x0, x1) if sx < 0 else (x1, x0)
    prof = [(R * 0.86, x0), (R, x0 - sx * 0.05), (R, x0 - sx * 0.15), (R * 0.7, x0 - sx * 0.3), (neck, x1)]
    ring_x(m, sorted(prof, key=lambda p: p[1]), region, n)


def aether(m, rng):
    """An orb of aether between two silver faces, gyroscope rings round it."""
    sphere(m, 0.0, 0.6, HEAD, n=24, start=-1.0)
    flared(m, -1.3, -0.45, 0.42, 0.2, FIT, -1)
    ring_x(m, [(0.2, 0.45), (0.22, 0.8), (0.3, 0.95)], FIT, 18)
    sphere(m, 1.12, 0.22, FIT, n=16, start=-0.6)
    for tilt in (25, -25):
        m.torus(Ry(tilt) @ Rx(0.8 * tilt), 0.82, 0.035, tag(FIT), n=36, k=8)
    eye(m, 0.6, cap=False, collar="band", pommel="gem")
    return body(-0.45, 0.45, 0.6, 0.6, 0.42)


def celestial(m, rng):
    """A sun: a disc with a ring of gold rays, a round face struck through it."""
    m.lathe(SIDE, [(0.0, -0.2), (0.5, -0.2), (0.6, -0.12), (0.62, 0.0), (0.6, 0.12), (0.5, 0.2), (0.0, 0.2)], 28,
            tag(ENGRAVE))
    for k in range(16):
        a = k * PI / 8 + PI / 16
        if np.cos(a) < -0.9 or np.sin(a) < -0.6:
            continue  # not across the face, not down the handle
        L = 0.42 if k % 2 == 0 else 0.26
        f = side_at(0.0) @ Rz(np.degrees(a)) @ T(0.56, 0, 0)
        m.extrude(f, np.array([[0.0, -0.11], [L, 0.0], [0.0, 0.11]]), 0.12, tag(FIT))
    flared(m, -1.3, -0.5, 0.36, 0.22, FIT, -1)
    ring_x(m, [(0.22, -0.55), (0.24, 0.0), (0.22, 0.55)], FIT, 16)
    eye(m, 0.62, cap=False, collar="band", pommel="gem")
    return body(-0.3, 0.3, 0.2, 0.62, 0.36)


def void(m, rng):
    """A black hole: a dark sphere in its glowing accretion disc, twisting
    vortices for a face and a point."""
    sphere(m, 0.0, 0.48, HEAD, n=22, start=-1.0)
    m.torus(Ry(12) @ Rx(6) @ np.diag([1, 1, 0.45, 1]), 0.8, 0.14, tag(ACCENT), n=40, k=12)
    a = np.linspace(0, 2 * PI, 24, endpoint=False)
    front = []
    for x in np.linspace(-1.28, -0.3, 9):
        t = (x + 1.28) / 0.98
        r = 0.42 - 0.2 * t
        rr = r * (1 + 0.16 * np.cos(3 * a + 4.0 * t))
        front.append(xs(np.column_stack([np.cos(a) * rr, np.sin(a) * rr]), x))
    m.loft(X, front, tag(HEAD), caps=(True, False))
    back = []
    for x in np.linspace(0.3, 1.42, 9):
        t = (x - 0.3) / 1.12
        r = max(0.25 * (1 - t) ** 1.2, 0.004)
        rr = r * (1 + 0.2 * np.cos(3 * a - 5.0 * t))
        back.append(xs(np.column_stack([np.cos(a) * rr, np.sin(a) * rr]), x))
    m.loft(X, back, tag(HEAD), caps=(False, True))
    for x in (-0.42, 0.4):
        ring_x(m, [(0.22, x - 0.05), (0.27, x - 0.03), (0.27, x + 0.03), (0.22, x + 0.05)], FIT, 18)
    eye(m, 0.48, cap=False, collar="band", shaft="twist", pommel="gem")
    return body(-0.4, 0.4, 0.48, 0.48, 0.42)


def starlight(m, rng):
    """A great four-pointed star, smaller points between, three little stars
    on a gold ring round it."""
    pts = [(0.0, 0.85), (PI / 2, 0.95), (PI, 1.3), (1.5 * PI, 0.4)]
    pts += [(a, 0.5) for a in (PI / 4, 3 * PI / 4, 5 * PI / 4, 7 * PI / 4)]
    star3d(m, SIDE @ Rz(0), [(a, L) for a, L in pts], 0.24, 0.55, tag(HEAD))
    orbit = Ry(15) @ Rx(10)
    m.torus(orbit, 0.88, 0.028, tag(FIT), n=40, k=6)
    for k, a in enumerate((0.6, 2.7, 4.6)):
        c = (orbit @ np.array([np.cos(a) * 0.88, np.sin(a) * 0.88, 0.0, 1.0]))[:3]
        small = [(b, 0.17) for b in np.arange(5) * 2 * PI / 5 + 0.3]
        star3d(m, T(*c) @ Rx(90) @ Rz(np.degrees(a) + 90), small, 0.07, 0.09, tag(ACCENT))
    eye(m, 0.4, cap=False, collar="band", pommel="gem")
    return body(-0.3, 0.3, 0.28, 0.4, 0.3)


def nebula(m, rng):
    """A swirl of nebula, twisted along its length, two small worlds on a
    mithril orbit round it."""
    a = np.linspace(0, 2 * PI, 30, endpoint=False)
    loops = []
    for x in np.linspace(-1.28, 1.25, 13):
        t = (x + 1.28) / 2.53
        r = 0.56 * (0.86 + 0.18 * np.sin(PI * t))
        if x in (-1.28, 1.25):
            r *= 0.93
        rr = r * (1 + 0.14 * np.cos(3 * a + 5.2 * t))
        loops.append(xs(np.column_stack([np.cos(a) * rr, np.sin(a) * rr]), x))
    m.loft(X, loops, tag(HEAD))
    orbit = T(0.55, 0, 0) @ X @ Ry(24)  # round the back of the head, clear of the handle
    m.torus(orbit, 0.86, 0.026, tag(FIT), n=44, k=6)
    for ang, r in ((0.6, 0.16), (3.4, 0.11)):
        c = (orbit @ np.array([np.cos(ang) * 0.86, np.sin(ang) * 0.86, 0.0, 1.0]))[:3]
        m.lathe(T(*c), [(0.0, -r), (r * 0.7, -r * 0.7), (r, 0.0), (r * 0.7, r * 0.7), (0.0, r)], 14, tag(ACCENT))
    eye(m, 0.58, cap=False, collar="band", shaft="twist", pommel="gem")
    return body(-0.5, 0.5, 0.6, 0.6, 0.46)


def heartwood(m, rng):
    """A burl of heartwood in gold hoops, a glowing heart set in gold on
    each side."""
    rings = gnarled(m, -1.25, 1.2, 0.62, rng, HEAD, lobes=4, depth=0.09, twist=0.6, k=32)
    for x, sec in (rings[1], rings[-2]):
        hoop(m, sec, x, 0.16, FIT)
    for sy in (-1, 1):
        f = T(0.1, sy * 0.55, -0.05) @ Rx(-90 * sy) @ (Rz(180) if sy < 0 else np.eye(4))
        h = heart(0.34)
        m.loft(f, [xs(h * 1.18, 0.0), xs(h * 1.18, 0.07)], tag(FIT), caps=(False, True))
        m.loft(f, [xs(h, 0.07), xs(h * 0.82, 0.13), xs(h * 0.5, 0.17)], tag(GEM), caps=(False, True), flat=True)
    eye(m, 0.6, cap=False, collar="band", shaft="knot", pommel="gem")
    return body(-0.45, 0.45, 0.62, 0.62, 0.55)


def golemstone(m, rng):
    """Three boulders fused in iron bands, iron spikes driven through them."""
    a = lump(m, -1.3, -0.3, 0.6, rng, sides=9, rings=5, jag=0.1, rounding=0.6)
    lump(m, -0.5, 0.5, 0.7, rng, sides=10, rings=5, jag=0.1, rounding=0.6)
    c = lump(m, 0.3, 1.2, 0.56, rng, sides=9, rings=5, jag=0.12, rounding=0.65)
    for x, sec in (a[-2], c[1]):
        hoop(m, sec, x, 0.16, FIT)
    for at, d, L in (((-0.1, 0.12, -0.6), (-0.2, 0.25, -1), 0.5), ((0.35, -0.15, -0.55), (0.3, -0.3, -1), 0.42),
                     ((1.05, 0.0, -0.25), (1, 0, -0.6), 0.4), ((-0.85, -0.1, -0.5), (-0.4, -0.2, -1), 0.3)):
        spike(m, at, d, 0.11, L, FIT, n=5, phase=0.0)
    eye(m, 0.62, cap=False, collar="band", grip="ridged", pommel="spike")
    return body(-0.5, 0.5, 0.7, 0.7, 0.42)


def guardianiron(m, rng):
    """A guardian's hammer: a broad face, a kite shield on each side with a
    stone at its boss, studs on the back and a spike on top."""
    face = chamfered_rect(0.5, 0.5, 0.14)
    m.loft(X, [xs(face, -1.3, 0.92), xs(face, -1.25), xs(face, -1.0), xs(face, -0.62, 0.88)], tag(HEAD), flat=True)
    hz, hy = 0.5, 0.4
    head_section(m, chamfered_rect(hz, hy, 0.1), -0.66, 0.66, HEAD, 0.0, 0.03)
    back = chamfered_rect(0.46, 0.46, 0.13)
    m.loft(X, [xs(back, 0.62, 0.88), xs(back, 0.9), xs(back, 1.05), xs(back, 1.09, 0.93)], tag(HEAD), flat=True)
    for u in (-0.22, 0.22):
        for v in (-0.22, 0.22):
            spike(m, (1.07, v, -u), (1, 0, 0), 0.1, 0.18, HEAD)
    for sy in (-1, 1):
        f = T(0.0, sy * (hy + 0.05), -0.12) @ Rx(-90 * sy) @ (Rz(180) if sy < 0 else np.eye(4))
        m.extrude(f, shield(0.9, 1.3), 0.1, tag(FIT), bevel=0.03)
        facet_lathe(m, f @ T(0, 0.05, 0.04), [(0.12, 0.0, 0), (0.1, 0.04, 0.5), (0.0, 0.08, 0)], 8, tag(GEM),
                    caps=(False, False))
    spike(m, (0.0, 0.0, -hz + 0.02), (0, 0, -1), 0.18, 0.5, HEAD)
    eye(m, hz, cap=False, collar="langets", pommel="spike", grip="ridged")
    return body(-0.66, 0.66, hy, hz, 0.5)


def serpentcrystal(m, rng):
    """A serpent of crystal: a twisting six-sided body tapering to its
    tail, fangs curving down from its head, soulsteel round its neck."""
    loops = []
    for x in np.linspace(-1.3, 1.5, 14):
        t = (x + 1.3) / 2.8
        r = 0.5 * (1 - t) ** 0.7 + 0.01
        sec = regular(6, r, PI / 6 + 1.6 * t)
        loops.append(xs(sec, x))
    m.loft(X, loops, tag(HEAD), caps=(True, False), flat=True)
    m.prism(X, regular(6, 0.5, PI / 6 + 0.75), bevelled(-0.24, 0.24, 0.04, 0.04), tag(FIT))
    for sy in (-1, 1):
        p = [(-1.12, sy * 0.2, 0.3), (-1.1, sy * 0.22, 0.48), (-1.0, sy * 0.21, 0.65), (-0.86, sy * 0.19, 0.74)]
        tube(m, p, [0.075, 0.06, 0.035, 0.004], ACCENT, k=8)
    eye(m, 0.42, cap=False, collar="band", shaft="twist", pommel="gem")
    return body(-0.24, 0.24, 0.45, 0.45, 0.43)


def dragonscale(m, rng):
    """A dragon's head of a maul: horns sweeping back off its crown, a
    ridge of spines down its back, gold hoops."""
    secs = [(0.5, 0.44, -1.3), (0.56, 0.48, -1.22), (0.66, 0.52, -0.6), (0.68, 0.52, 0.0), (0.62, 0.48, 0.8),
            (0.54, 0.42, 1.18), (0.48, 0.38, 1.25)]
    m.loft(X, [xs(chamfered_rect(hz, hy, hz * 0.3), x) for hz, hy, x in secs], tag(HEAD), flat=True)
    for x in (-0.85, 0.75):
        hz = np.interp(x, [s[2] for s in secs], [s[0] for s in secs])
        hy = np.interp(x, [s[2] for s in secs], [s[1] for s in secs])
        hoop(m, chamfered_rect(hz, hy, hz * 0.3), x, 0.15, FIT)
    for sy in (-1, 1):
        t = np.linspace(0, 1, 9)
        path = [(0.35 + 1.05 * tt, sy * (0.32 + 0.3 * tt), -0.55 - 0.55 * np.sin(PI * 0.55 * tt) + 0.25 * tt ** 2)
                for tt in t]
        tube(m, path, 0.15 * (1 - t) ** 0.9 + 0.004, ACCENT, k=10)
    for i, x in enumerate(np.linspace(-0.95, 0.95, 7)):
        h = 0.3 - 0.025 * abs(i - 2)
        fin = np.array([[-0.13, 0.0], [0.12, 0.0], [0.2, h], [0.07, h * 0.75]])
        blade(m, side_at(0.0, x, -0.62), fin, 0.07, tag(HEAD), edge=0.55)
    eye(m, 0.68, cap=False, collar="band", pommel="spike", grip="ridged")
    return body(-0.6, 0.6, 0.52, 0.68, 0.48)


def titanobsidian(m, rng):
    """A monolith of titan obsidian: spikes erupting from its top and back,
    shards orbiting it on a soulsteel ring."""
    secs = lump(m, -1.3, 1.3, 0.64, rng, sides=7, rings=7, jag=0.1, rounding=0.35)
    for x, sec in (secs[1], secs[-2]):
        hoop(m, sec, x, 0.16, FIT)
    for at, d, r, L in (((0.0, 0.0, -0.5), (0, 0, -1), 0.2, 0.7), ((-0.5, 0.1, -0.48), (-0.3, 0.2, -1), 0.14, 0.45),
                        ((0.5, -0.1, -0.48), (0.35, -0.2, -1), 0.15, 0.52), ((1.25, 0.18, -0.2), (1, 0.4, -0.5), 0.12, 0.35),
                        ((1.25, -0.18, -0.2), (1, -0.4, -0.5), 0.12, 0.35)):
        spike(m, at, d, r, L, HEAD, n=5, phase=0.0)
    orbit = T(0.62, 0, 0) @ X @ Ry(22)  # round the back of the head, clear of the handle
    m.torus(orbit, 0.98, 0.03, tag(FIT), n=44, k=6)
    for k in range(6):
        ang = k * PI / 3 + 0.4
        c = (orbit @ np.array([np.cos(ang) * 0.98, np.sin(ang) * 0.98, 0.0, 1.0]))[:3]
        f = T(*c) @ Rz(np.degrees(ang)) @ Rx(30)
        facet_lathe(m, f, [(0.0, -0.13, 0), (0.08, 0.0, 0.5), (0.0, 0.13, 0)], 4, tag(HEAD), caps=(False, False))
    eye(m, 0.6, cap=False, collar="langets", pommel="spike", grip="ridged")
    return body(-0.5, 0.5, 0.64, 0.64, 0.5)


DESIGNS = {f.__name__: f for f in (
    rusty, balsa, pine, oak, brick, concrete, granite, steel, titanium, obsidian, adamantite, marble, silver,
    quartz, coral, gold, amethyst, fossil, ice, emerald, runestone, sapphire, ruby, damascus, enchantedbark, magma,
    topaz, moonwood, meteorite, cluster, lightning, lunar, mithril, opal, livingwood, orichalcum, frostheart, prism,
    molten, soulsteel, aether, celestial, void, starlight, nebula, heartwood, golemstone, guardianiron,
    serpentcrystal, dragonscale, titanobsidian,
)}

# What some hammers carry besides their head, fittings and handle: a second
# material (accent: a rock rind, leaves, horns, fangs, little worlds), a set
# stone (gem: pommels and bosses, the head's own material unless named), a
# glow on either, and an engraving cut into the head's material (etch:
# runes, filigree, grooves, hex), its lines inlaid with another (fill) or
# left as cut. `cut` heads are cut stones, painted facet by facet.
LOOKS: dict[str, dict] = {
    "gold": {"etch": "grooves"},
    "amethyst": {"accent": "granite", "cut": True},
    "quartz": {"cut": True},
    "obsidian": {"cut": True},
    "emerald": {"cut": True},
    "runestone": {"etch": "runes"},
    "sapphire": {"cut": True},
    "ruby": {"cut": True},
    "topaz": {"cut": True},
    "cluster": {"accent": "granite", "cut": True},
    "mithril": {"gem": "sapphire", "etch": "filigree"},
    "livingwood": {"accent": "emerald"},
    "orichalcum": {"etch": "hex"},
    "frostheart": {"cut": True},
    "prism": {"cut": True},
    "soulsteel": {"etch": "filigree", "fill": "gold"},
    "celestial": {"etch": "filigree", "fill": "gold"},
    "void": {"accent": "aether", "accent_glow": 1.0},
    "starlight": {"accent": "gold"},
    "nebula": {"accent": "opal"},
    "heartwood": {"gem": "ruby", "gem_glow": 0.9},
    "guardianiron": {"gem": "sapphire", "gem_glow": 0.6},
    "serpentcrystal": {"accent": "quartz", "cut": True},
    "dragonscale": {"accent": "fossil"},
    "titanobsidian": {"cut": True},
}

# Fittings for the later hammers, merged into hammers.FITTINGS.
FITTINGS: dict[str, tuple] = {}


# The hammers added later (tools/catalogue.py) are designed in
# designs_*.py beside this file, one module per family. Each adds its
# functions to DESIGNS (by hammer id), and may add to LOOKS and FITTINGS;
# a module that fails to load is reported and skipped.
def _load_families():
    import importlib
    import sys as _sys
    import traceback
    from pathlib import Path as _Path

    for path in sorted(_Path(__file__).parent.glob("designs_*.py")):
        try:
            importlib.import_module(path.stem)
        except Exception:  # noqa: BLE001
            print(f"[designs] skipped {path.name}:", file=_sys.stderr)
            traceback.print_exc()


_load_families()
