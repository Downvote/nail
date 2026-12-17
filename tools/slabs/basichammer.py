"""The basic hammer (tools/hammers/basic.py) as meshes on the slab's UV
layout, so that any material's slab look dresses any of its parts
(request: "for the hammers, just use the basic hammer you made yourself
for all hammers, with material changes only changing the texture of parts
of the hammer", then "remove the gem for the socket part. instead, the
material that is equiped in socket changes the gold parts of the orginal
hammer model, which are the rings at the bottom and the part right below
the hammer").

The shapes are basic.py's, less the gem, in five meshes:

  HammerHead    the head                       the head material
  HammerCup     the cup under the head         the socket material
  HammerShaft   the shaft                      the handle material
  HammerCollar  the two bands under the cup    the socket material
  HammerGrip    the two bands at the grip and the foot   the socket material

The head and the cup grow with a hammer's size; the shaft, the collar and
the grip keep theirs (the collar moves down with the cup's foot), as
Client.HammerModel draws every hammer.

Every UV lands inside the slab's top face (block.py's chart y+), clear of
its weathered rim, at the slab's own density, so a part shows its
material at the size the slab does, its pattern unstretched:

  the head    unrolled round its length: the head's length along the top
              face's length (a wood's grain runs along the head), the way
              round its outline across, its front half and its back half
              mirrored on each other so the pattern meets itself along
              the middle of the top and the bottom; each striking face
              and each step between the rims and ends laid flat on its own
  the shaft   unrolled round its length, its length along the top face's
              (the grain runs down the handle), its seam at the back
  the cup, the bands and the foot   unrolled round, the way round along
              the top face's length, down the profile across it, their
              seams at the back

Positions are hammer space (Client.HammerModel; shapes.py): the origin in
the middle of the head, +X along the head, +Z down the handle, +Y the side
the game shows. block.py exports them with the block's meshes, so the
server loads them with those (Server.Systems.SlabMeshes).

    python3 tools/slabs/basichammer.py    # review render, out/basichammer.png
"""

from __future__ import annotations

import sys
from functools import lru_cache
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "courtyard"))
sys.path.insert(0, str(HERE))
import block  # noqa: E402
import fbx  # noqa: E402
from kit import ccw, inset  # noqa: E402

sys.path.insert(0, str(HERE.parent / "hammers"))
import basic  # noqa: E402

NAMES = ("HammerHead", "HammerCup", "HammerShaft", "HammerCollar", "HammerGrip")
SIDES = basic.SIDES
CUP_SIDES = basic.SIDES + 4
MARGIN = 0.16  # studs kept clear of the top face's weathered rim

# ---------------------------------------------------------------- the top face


def _top() -> block.Chart:
    cs, _ = block.build()
    return next(c for c in cs if c.name == "y+")


TOP = _top()
TOP_W, TOP_H = TOP.extent  # studs
CENTRE = np.array([TOP_W / 2, TOP_H / 2])


def to_uv(ab: np.ndarray) -> np.ndarray:
    """Studs on the top face, from its top left corner as the image shows
    it (a across, b down), as UVs (v up)."""
    ab = np.asarray(ab, float)
    x = TOP.rect[0] + ab[..., 0] * TOP.rho
    y = TOP.rect[1] + ab[..., 1] * TOP.rho
    return np.stack([x / block.ATLAS, 1 - y / block.ATLAS], -1)


def inside(ab: np.ndarray) -> bool:
    ab = np.asarray(ab).reshape(-1, 2)
    return bool((ab[:, 0] >= MARGIN - 1e-6).all() and (ab[:, 0] <= TOP_W - MARGIN + 1e-6).all()
                and (ab[:, 1] >= MARGIN - 1e-6).all() and (ab[:, 1] <= TOP_H - MARGIN + 1e-6).all())


# ---------------------------------------------------------------- triangles


class Part:
    """Triangles (corner positions, UVs on the top face in studs, corner normals)."""

    def __init__(self) -> None:
        self.p: list[np.ndarray] = []
        self.ab: list[np.ndarray] = []
        self.vn: list[np.ndarray] = []

    def tri(self, p, ab, vn, outward=None) -> None:
        p, ab, vn = (np.asarray(v, float) for v in (p, ab, vn))
        fn = np.cross(p[1] - p[0], p[2] - p[0])
        if np.linalg.norm(fn) < 1e-9:
            return
        want = vn.sum(0) if outward is None else np.asarray(outward, float)
        if fn @ want < 0:
            p, ab, vn = p[[0, 2, 1]], ab[[0, 2, 1]], vn[[0, 2, 1]]
        self.p.append(p)
        self.ab.append(ab)
        self.vn.append(vn)

    def quad(self, p, ab, vn, outward=None) -> None:
        self.tri(p[[0, 1, 2]], ab[[0, 1, 2]], vn[[0, 1, 2]], outward)
        self.tri(p[[0, 2, 3]], ab[[0, 2, 3]], vn[[0, 2, 3]], outward)

    def arrays(self):
        return np.array(self.p), np.array(self.ab), np.array(self.vn)


def _unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


# ---------------------------------------------------------------- the head


def _section(hz: float, hy: float, c: float) -> np.ndarray:
    """basic.py's chamfered section of a length of head, as (z, y) round its
    outline, with a point in the middle of the top and of the bottom so
    no side crosses them (the unrolling folds there)."""
    poly = ccw(basic.chamfered_rect(hz, hy, c))  # local (x, y) = world (-z, y) after Ry(90)
    out = []
    k = len(poly)
    for i in range(k):
        a, b = poly[i], poly[(i + 1) % k]
        out.append(a)
        if abs(a[0] - b[0]) < 1e-9 and a[1] * b[1] < 0:  # an end of the outline crossing y = 0
            out.append(np.array([a[0], 0.0]))
    return np.array(out)


def _fold(ring: np.ndarray) -> np.ndarray:
    """How far round the outline each point of a ring (local (x, y): world
    -z, y) is from the top's middle, the back half folded onto the front:
    0 at the top's middle, a quarter of the way round at the front's
    middle, half way at the bottom's."""
    zw = -ring[:, 0]
    y = ring[:, 1]
    # start at the point at the top's middle (y = 0, z < 0), go round by +y
    start = int(np.argmin(np.where(np.abs(y) < 1e-9, zw, np.inf)))
    k = len(ring)
    order = [(start + i) % k for i in range(k)]
    # walk the +y way round: flip the order if the next point is at -y
    if y[order[1]] < 0:
        order = [order[0]] + order[1:][::-1]
    t = np.zeros(k)
    run = 0.0
    for i in range(1, k):
        run += float(np.linalg.norm(ring[order[i]] - ring[order[i - 1]]))
        t[order[i]] = run
    total = run + float(np.linalg.norm(ring[order[0]] - ring[order[-1]]))
    return np.where(t > total / 2, total - t, t), total


def _world(ring: np.ndarray, x: float) -> np.ndarray:
    """A ring in local (x, y) (world -z, y) at length x, in hammer space."""
    return np.column_stack([np.full(len(ring), x), ring[:, 1], -ring[:, 0]])


def _length(part: Part, sec: np.ndarray, profile, caps) -> None:
    """A length of head along X: the section swept through profile (x,
    inset) pairs, as basic.py's prisms (Mesh.prism) are."""
    _sweep(part, [(x, inset(sec, d) if d > 0 else sec) for x, d in profile], caps)


def _sweep(part: Part, rings, caps, outward_x: bool = False) -> None:
    """A length of head along X through (x, section) rings, every section
    with as many points, each a point at the top's and the bottom's middle
    (_section, _round). `outward_x`: a face standing across the axis (a
    step) faces away from the head's middle."""
    k = len(rings[0][1])
    for (x0, r0), (x1, r1) in zip(rings, rings[1:]):
        t0, P0 = _fold(r0)
        t1, P1 = _fold(r1)
        w0, w1 = _world(r0, x0), _world(r1, x1)
        for i in range(k):
            j = (i + 1) % k
            p = np.array([w0[i], w0[j], w1[j], w1[i]])
            if np.linalg.norm(p[1] - p[0]) < 1e-7 and np.linalg.norm(p[2] - p[3]) < 1e-7:
                continue
            # the front's middle (a quarter round) on the top face's middle
            b = np.array([t0[i] - P0 / 4, t0[j] - P0 / 4, t1[j] - P1 / 4, t1[i] - P1 / 4]) + CENTRE[1]
            a = np.array([x0, x0, x1, x1]) + CENTRE[0]
            if abs(x1 - x0) < 1e-9:
                # a step across the axis: laid flat as the end caps are, a
                # touch smaller (it runs out to the end's full size, which
                # the caps, bevelled in, don't)
                sx = float(np.sign(x0))
                a = CENTRE[0] + sx * 2.5 - sx * p[:, 1] * 0.95
                b = CENTRE[1] + p[:, 2] * 0.95
            fn = _unit(np.cross(p[2] - p[0], p[3] - p[1]))
            mid = p.mean(0)
            out = np.array([0.0, mid[1], mid[2]])
            if outward_x and abs(fn @ _unit(out)) < 0.2:
                out = np.array([np.sign(mid[0]), 0.0, 0.0])
            if fn @ out < 0:
                fn = -fn
            part.quad(p, np.column_stack([a, b]), np.repeat(fn[None], 4, 0), out)
    for side, (x, ring) in ((0, rings[0]), (1, rings[-1])):
        if not caps[side]:
            continue
        s = -1.0 if side == 0 else 1.0
        w = _world(ring, x)
        n = np.array([s, 0.0, 0.0])
        # laid flat, seen from outside: y across (mirrored on the -X side), z down
        centre = CENTRE + np.array([np.sign(x) * 2.5 if abs(x) > 1e-9 else 0.0, 0.0])
        ab = np.column_stack([centre[0] - s * w[:, 1], centre[1] + w[:, 2]])
        c = w.mean(0)
        cab = ab.mean(0)
        for i in range(len(w)):
            j = (i + 1) % len(w)
            part.tri(np.array([c, w[i], w[j]]), np.array([cab, ab[i], ab[j]]), np.repeat(n[None], 3, 0), n)


def _round(r: float, n: int = 20) -> np.ndarray:
    """A round section (local (x, y): world -z, y), anticlockwise, with a
    point at the top's and the bottom's middle."""
    t = 2 * np.pi * np.arange(n) / n
    return np.column_stack([r * np.cos(t), r * np.sin(t)])


def _end(form: str, s: int):
    """The rings of the head's end on side s (-1 the striking face, +1 the
    back), from its rim to its face, in |x|."""
    b = basic
    x1 = b.LENGTH / 2
    x0 = x1 - b.END
    base = _section(b.END_H, b.END_H * 0.96, b.END_C)

    def bevelled_end(sec, face=b.FACE_BEVEL):
        return [(x0, inset(sec, 0.03)), (x0 + 0.03, sec), (x1 - face, sec), (x1, inset(sec, face))]

    if form == "Round":
        return bevelled_end(_round(b.END_H * 0.96))
    if form == "Taper":
        # an octagon narrowing to a smaller face
        sec = _section(b.END_H, b.END_H * 0.96, 0.36)
        return [(x0, inset(sec, 0.03)), (x0 + 0.03, sec), (x0 + 0.14, inset(sec, 0.03)),
                (x1 - 0.06, inset(sec, 0.2)), (x1, inset(sec, 0.27))]
    if form == "Stepped":
        # the end stepped in half way along, the face on the smaller part
        xm = x0 + 0.22
        small = inset(base, 0.13)
        return [(x0, inset(base, 0.03)), (x0 + 0.03, base), (xm, base), (xm, small), (x1 - 0.1, small),
                (x1, inset(small, 0.1))]
    if form == "Peen" and s > 0:
        # the back a round dome: a ball peen
        r, xs = 0.62, x0 + 0.08
        rings = [(x0, _round(r - 0.02)), (x0 + 0.02, _round(r))]
        for th in np.radians([0, 22, 40, 55, 68, 78]):
            rings.append((xs + (x1 - xs) * np.sin(th), _round(r * np.cos(th))))
        return rings
    if form == "Cross" and s > 0:
        # the back a wedge, narrowing down the handle's way to an edge
        rings = [(x0, inset(base, 0.03)), (x0 + 0.03, base)]
        for t, f in ((0.12, 1.0), (0.32, 0.62), (0.5, 0.34), (b.END - 0.01, 0.17)):
            rings.append((x0 + t, base * np.array([f, 1.0])))
        rings.append((x1, inset(base * np.array([0.17, 1.0]), 0.03)))
        return rings
    return bevelled_end(base)


def head(form: str = "") -> Part:
    """The head; a form changes only its ends (HEAD_FORMS), so the cup
    always sits under the same middle."""
    if form:
        return _head_form(form)
    part = Part()
    b = basic
    x1 = b.LENGTH / 2
    x0 = x1 - b.END
    xr = x0 - b.RIM
    _length(part, _section(b.BODY_H, b.BODY_H * 0.96, b.BODY_C), [(-xr - 0.01, 0.0), (xr + 0.01, 0.0)],
            (False, False))
    for s in (-1, 1):
        lo, hi = sorted((s * xr, s * x0))
        _length(part, _section(b.RIM_H, b.RIM_H * 0.96, b.RIM_C), [(lo, 0.0), (hi, 0.0)], (True, True))
        lo, hi = sorted((s * x0, s * x1))
        inner, outer = 0.03, b.FACE_BEVEL
        prof = basic.bevelled(lo, hi, inner if s > 0 else outer, outer if s > 0 else inner)
        _length(part, _section(b.END_H, b.END_H * 0.96, b.END_C), prof, (True, True))
    return part


def _head_form(form: str) -> Part:
    part = Part()
    b = basic
    x1 = b.LENGTH / 2
    x0 = x1 - b.END
    xr = x0 - b.RIM
    _length(part, _section(b.BODY_H, b.BODY_H * 0.96, b.BODY_C), [(-xr - 0.01, 0.0), (xr + 0.01, 0.0)],
            (False, False))
    for s in (-1, 1):
        lo, hi = sorted((s * xr, s * x0))
        _length(part, _section(b.RIM_H, b.RIM_H * 0.96, b.RIM_C), [(lo, 0.0), (hi, 0.0)], (True, True))
        rings = [(s * x, ring) for x, ring in _end(form, s)]
        _sweep(part, rings if s > 0 else rings[::-1], (True, True), outward_x=True)
    return part


# ---------------------------------------------------------------- round parts


def _run(profile) -> float:
    """How long a lathe's profile runs down its unrolling (lathe: the bands
    that don't lie flat)."""
    run = 0.0
    for (r0, z0), (r1, z1) in zip(profile, profile[1:]):
        seg = float(np.hypot(r1 - r0, z1 - z0))
        if seg > 1e-9 and not abs(z1 - z0) < 0.15 * abs(r1 - r0):
            run += seg
    return run


def lathe(part: Part, profile, n: int, at: tuple[float, float], along: bool = False,
          facets: bool = False, run_to: float | None = None) -> None:
    """Round the Z axis: (radius, z) pairs down the profile, n sides, shaded
    smooth round and sharp between bands. Unrolled with the way round
    (arc at each band's own radius, 0 at the front, the seam at the back)
    along the top face's length and down the profile across it, from `at`
    (the front at the top of the profile); `along` turns that, the profile
    along the length. A band lying flat (across the axis) is laid flat as
    seen from below or above instead. `facets`: shaded flat, each side its
    own face (a few sides: an octagon); `run_to`: the way down squeezed to
    run this far (a shape a little longer down than the basic one, kept in
    the basic one's place on the texture)."""
    prof = [(max(r, 0.0), z) for r, z in profile]
    squeeze = run_to / _run(prof) if run_to else 1.0
    phi = -np.pi + 2 * np.pi * np.arange(n + 1) / n  # from the back, round by the front (+Y) to the back
    # the front is +Y: x = -sin, y = cos keeps the outline running anticlockwise seen from -Z
    ring = np.column_stack([-np.sin(phi), np.cos(phi)])
    run = 0.0
    for (r0, z0), (r1, z1) in zip(prof, prof[1:]):
        seg = float(np.hypot(r1 - r0, z1 - z0))
        if seg < 1e-9:
            continue
        nr, nz = (z1 - z0) / seg, -(r1 - r0) / seg  # outward in (r, z): +r for a profile running down
        p0 = np.column_stack([ring * r0, np.full(n + 1, z0)])
        p1 = np.column_stack([ring * r1, np.full(n + 1, z1)])
        v = np.column_stack([ring * nr, np.full(n + 1, nz)])
        flat = abs(z1 - z0) < 0.15 * abs(r1 - r0)
        for i in range(n):
            j = i + 1
            p = np.array([p0[i], p0[j], p1[j], p1[i]])
            vn = np.array([v[i], v[j], v[j], v[i]])
            mid = p.mean(0)
            out = vn.mean(0)
            if facets:
                fn = np.cross(p[2] - p[0], p[3] - p[1])
                if np.linalg.norm(fn) > 1e-12:
                    fn = _unit(fn)
                    vn = np.repeat((fn if fn @ out >= 0 else -fn)[None], 4, 0)
            if flat:
                ab = np.column_stack([at[0] + p[:, 0], at[1] + 0.5 + p[:, 1] * np.sign(nz)])
            else:
                # seen from the front, +X is to the right and phi runs toward -X: the
                # way round runs left to right (or, turned with the profile along, up)
                arc = np.array([phi[i] * r0, phi[j] * r0, phi[j] * r1, phi[i] * r1])
                down = np.array([run, run, run + seg, run + seg]) * squeeze
                ab = np.column_stack([down, arc]) if along else np.column_stack([-arc, down])
                ab = ab + np.array(at)
            if np.linalg.norm(mid[:2]) < 1e-9:
                continue
            part.quad(p, ab, vn, out)
        run += seg


# The socket's forms: each sets the cup's profile ((radius, depth below
# the head's underside) pairs, its sides, and whether shaded flat), the
# collar's bands and the grip's bands and foot. "" is the basic hammer's.
_TOP = basic.BODY_H - 0.02
_FOOT = basic.GRIP_R + 0.01
CUPS = {
    "": ([(0.28, 0.0), (0.52, 0.02), (0.54, 0.09), (0.5, 0.13), (0.42, 0.34), (0.33, 0.46), (0.35, 0.48),
          (0.35, 0.56), (_FOOT, 0.58)], CUP_SIDES, False),
    # a bell: a lip under the head, a waist, then a flare above the foot
    "Bell": ([(0.28, 0.0), (0.5, 0.02), (0.52, 0.08), (0.36, 0.2), (0.31, 0.32), (0.4, 0.45), (0.42, 0.5),
              (0.34, 0.55), (_FOOT, 0.58)], CUP_SIDES, False),
    # a low ring under the head on a slim stem
    "Ring": ([(0.28, 0.0), (0.46, 0.02), (0.47, 0.1), (0.42, 0.15), (0.3, 0.2), (0.27, 0.26), (0.27, 0.48),
              (0.31, 0.5), (0.31, 0.56), (_FOOT, 0.58)], CUP_SIDES, False),
    # eight flat sides, a tall lip
    "Crown": ([(0.28, 0.0), (0.52, 0.02), (0.54, 0.18), (0.44, 0.24), (0.36, 0.42), (0.36, 0.5), (_FOOT, 0.58)],
              8, True),
    # a funnel narrowing straight down to the handle
    "Spike": ([(0.28, 0.0), (0.48, 0.02), (0.5, 0.07), (0.44, 0.12), (0.3, 0.46), (0.27, 0.54), (_FOOT, 0.58)],
              CUP_SIDES, False),
}
# (from, to, how far out) for the collar's two bands; None for no second
COLLARS = {
    "": ((1.22, 1.38, 0.06), (1.4, 1.5, 0.045)),
    "Bell": ((1.22, 1.38, 0.06), None),
    "Ring": ((1.22, 1.3, 0.035), (1.36, 1.44, 0.035)),
    "Crown": ((1.22, 1.38, 0.06), (1.4, 1.5, 0.045)),
    "Spike": ((1.22, 1.38, 0.06), (1.42, 1.5, 0.03)),
}
# the grip's two bands, then its foot's profile, sides and flat shading
_G = basic.GRIP_END
_GRIP_BANDS = ((5.83, 5.95, 0.05), (5.97, 6.13, 0.065))
GRIPS = {
    "": (_GRIP_BANDS, [(_FOOT, 6.33), (0.29, 6.37), (0.3, 6.46), (0.27, 6.55), (0.15, _G), (0.0, _G)], SIDES,
         False),
    # a rounder knob
    "Bell": (_GRIP_BANDS,
             [(_FOOT, 6.33), (0.29, 6.36), (0.31, 6.43), (0.3, 6.5), (0.25, 6.56), (0.15, _G), (0.0, _G)], SIDES,
             False),
    # thin bands and a flat cap
    "Ring": (((5.86, 5.94, 0.035), (6.0, 6.12, 0.045)),
             [(_FOOT, 6.33), (0.28, 6.35), (0.28, 6.56), (0.26, _G), (0.0, _G)], SIDES, False),
    # an eight-sided pommel
    "Crown": (_GRIP_BANDS, [(_FOOT, 6.33), (0.3, 6.37), (0.32, 6.45), (0.28, 6.54), (0.17, _G), (0.0, _G)], 8,
              True),
    # a point
    "Spike": (_GRIP_BANDS, [(_FOOT, 6.33), (0.29, 6.37), (0.29, 6.42), (0.2, 6.5), (0.07, 6.64), (0.0, 6.66)],
              SIDES, False),
}


def cup(form: str = "") -> Part:
    part = Part()
    prof, n, facets = CUPS[form]
    lathe(part, [(r, _TOP + z) for r, z in prof], n, (CENTRE[0], 0.55), facets=facets)
    return part


def _shaft_profile(form: str):
    """The handle's profile, (radius, z) down it, its sides and whether
    shaded flat. Under the collar and the grip's bands it stays about the
    basic radius, so they sit on it."""
    r = basic.GRIP_R
    end = [(r + 0.015, 6.135), (r + 0.015, 6.37)]
    if form == "Hex":
        # six flat sides
        return [(r + 0.01, 0.45), (r + 0.01, 6.12)] + end, 6, True
    if form == "Taper":
        # slim under the collar, swelling toward the grip, like a bat
        z = np.linspace(1.6, 5.7, 10)
        mid = [(float(0.19 + (r + 0.012 - 0.19) * ((v - 1.6) / 4.1) ** 1.5), float(v)) for v in z]
        return [(r, 0.45), (r, 1.5)] + mid + [(r + 0.012, 6.12)] + end, SIDES, False
    if form == "Grooved":
        # rings cut in all down it
        prof = [(r, 0.45), (r, 1.7)]
        for z in np.arange(1.7, 5.6, 0.36):
            z = float(z)
            prof += [(r, z), (r - 0.03, z + 0.02), (r - 0.03, z + 0.06), (r, z + 0.08)]
        return prof + [(r, 6.12)] + end, SIDES, False
    if form == "Waist":
        # much slimmer down the middle, between where the hands hold
        z = np.linspace(1.55, 5.75, 13)
        mid = [(float(r - 0.07 * np.sin(np.pi * (v - 1.55) / 4.2) ** 2), float(v)) for v in z]
        return [(r, 0.45)] + mid + [(r, 6.12)] + end, SIDES, False
    return [(r, 0.45), (r, 6.12)] + end, SIDES, False


def shaft(form: str = "") -> Part:
    part = Part()
    prof, n, facets = _shaft_profile(form)
    length = prof[-1][1] - prof[0][1]
    lathe(part, prof, n, (CENTRE[0] - length / 2, CENTRE[1]), along=True, facets=facets,
          run_to=_run(_shaft_profile("")[0]) if form else None)
    return part


def _band(part: Part, a: float, b: float, out: float, at) -> None:
    r = basic.GRIP_R
    lathe(part, [(r, a), (r + out, a + 0.015), (r + out, b - 0.015), (r, b)], SIDES, at)


def collar(form: str = "") -> Part:
    part = Part()
    for band, x in zip(COLLARS[form], (-1.6, 1.6)):
        if band:
            _band(part, *band, (CENTRE[0] + x, 1.0))
    return part


def grip(form: str = "") -> Part:
    part = Part()
    bands, foot, n, facets = GRIPS[form]
    for band, x in zip(bands, (-1.6, 1.6)):
        _band(part, *band, (CENTRE[0] + x, 2.2))
    lathe(part, foot, n, (CENTRE[0], 1.7), facets=facets)
    return part


BUILDERS = {"HammerHead": head, "HammerCup": cup, "HammerShaft": shaft, "HammerCollar": collar,
            "HammerGrip": grip}

# ---------------------------------------------------------------- forms
#
# Each part comes in a few shapes, all made from the basic hammer's
# (request: "make different materials have different hammer part models,
# modify to make more from the base hammer"): the head's ends, the
# handle's run, and the socket's cup, collar and grip. Which a hammer
# shows is its materials' (Shared.Logic.HammerForms: the head's material
# picks the head's, the handle's the handle's, the socket's the cup's,
# collar's and grip's). Every form keeps the striking face, the head's
# middle, the cup's foot and the handle where the basic hammer has them, so
# the game poses and aims every hammer alike, and its UVs inside the basic
# part's own on the texture, so a material's hammer maps (the worn layout,
# worn_moves) hold any form of it. The meshes are named the basic part's
# name and the form's: HammerHeadPeen, WornHeadPeen.
HEAD_FORMS = ("", "Round", "Peen", "Cross", "Taper", "Stepped")
HANDLE_FORMS = ("", "Hex", "Taper", "Grooved", "Waist")
SOCKET_FORMS = tuple(CUPS)
FORMS = {"HammerHead": HEAD_FORMS, "HammerShaft": HANDLE_FORMS, "HammerCup": SOCKET_FORMS,
         "HammerCollar": SOCKET_FORMS, "HammerGrip": SOCKET_FORMS}
ALL = tuple(base + form for base in NAMES for form in FORMS[base])


def split(name: str) -> tuple[str, str]:
    """A mesh's basic part and form: HammerHeadPeen is (HammerHead, Peen),
    WornHeadPeen too."""
    plain = "Hammer" + name[len("Worn"):] if name.startswith("Worn") else name
    base = next(b for b in NAMES if plain.startswith(b) and plain[len(b):] in FORMS[b])
    return base, plain[len(base):]


@lru_cache(maxsize=1)
def parts() -> dict[str, tuple[np.ndarray, np.ndarray, np.ndarray]]:
    """Each mesh's triangles (T, 3, 3), UVs (T, 3, 2) and corner normals:
    the basic parts (NAMES) first, then every form of them (ALL)."""
    out = {}
    for name in (*NAMES, *(n for n in ALL if n not in NAMES)):
        base, form = split(name)
        p, ab, vn = (BUILDERS[base](form) if form else BUILDERS[base]()).arrays()
        assert inside(ab), f"{name}: UVs off the top face's middle ({ab.reshape(-1, 2).min(0)}, {ab.reshape(-1, 2).max(0)})"
        out[name] = (p, to_uv(ab), vn)
    return out


# ---------------------------------------------------------------- the worn layout
#
# The same five meshes again (WornHead, WornCup, ...), for a material whose
# hammer has maps of its own (tools/slabs/wornhammer.py: zoomed out further
# than its slab, worn at the hammer's own edges). On the slab's layout the
# parts share texels (the shaft lies under most of the head), so nothing
# can be painted at one part's edges alone; here each part's UVs are moved
# whole, by whole texels, to a place of their own down the texture, so the
# maps are the slab-layout ones cut and moved, their pattern unchanged.
WORN = {n: "Worn" + n[len("Hammer"):] for n in ALL}
WORN_PAD = 16  # texels between the parts


def _pixels(uv: np.ndarray) -> tuple[int, int, int, int]:
    """A part's UVs' bounds in texels: (y0, y1, x0, x1), image rows down."""
    u = uv.reshape(-1, 2)
    x0, x1 = int(np.floor(u[:, 0].min() * block.ATLAS)), int(np.ceil(u[:, 0].max() * block.ATLAS))
    y0, y1 = int(np.floor((1 - u[:, 1].max()) * block.ATLAS)), int(np.ceil((1 - u[:, 1].min()) * block.ATLAS))
    return y0, y1, x0, x1


@lru_cache(maxsize=1)
def worn_moves() -> dict[str, tuple[tuple[int, int, int, int], int, int]]:
    """Per part: its texels' bounds on the slab layout, and how far (rows
    down, columns across) they move to the worn layout: stacked down the
    texture WORN_PAD apart."""
    out, y = {}, WORN_PAD
    for name in NAMES:
        y0, y1, x0, x1 = _pixels(parts()[name][1])
        out[name] = ((y0, y1, x0, x1), y - y0, WORN_PAD - x0)
        y += (y1 - y0) + WORN_PAD
    assert y <= block.ATLAS, f"the worn layout runs {y - block.ATLAS} texels off the texture"
    # every form inside its basic part's texels, so it moves with them
    for name in ALL:
        (y0, y1, x0, x1), _, _ = out[split(name)[0]]
        v0, v1, u0, u1 = _pixels(parts()[name][1])
        assert y0 <= v0 and v1 <= y1 and x0 <= u0 and u1 <= x1, \
            f"{name}: texels ({v0}-{v1}, {u0}-{u1}) outside its basic part's ({y0}-{y1}, {x0}-{x1})"
    return out


@lru_cache(maxsize=1)
def worn_parts() -> dict[str, tuple[np.ndarray, np.ndarray, np.ndarray]]:
    """The worn meshes: each part's triangles and normals, its UVs moved."""
    out = {}
    for name, (p, uv, vn) in parts().items():
        _, dy, dx = worn_moves()[split(name)[0]]
        out[WORN[name]] = (p, uv + np.array([dx, -dy]) / block.ATLAS, vn)
    return out


def chosen(forms: tuple[str, str, str]) -> list[str]:
    """The five meshes of a hammer whose head, handle and socket are of
    these forms."""
    head, handle, socket = forms
    return ["HammerHead" + head, "HammerCup" + socket, "HammerShaft" + handle, "HammerCollar" + socket,
            "HammerGrip" + socket]


def records(name: str) -> np.ndarray:
    p, uv, vn = (worn_parts() if name in WORN.values() else parts())[name]
    rec = np.zeros(len(p), fbx.SMOOTH_RECORD)
    rec["p"] = p
    n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    rec["n"] = n / np.linalg.norm(n, axis=1, keepdims=True)
    rec["c"] = 1.0
    rec["uv"] = uv
    rec["vn"] = vn
    return rec


def measure() -> dict:
    """The head's measurements Client.HammerModel poses and aims by, at size 1."""
    b = basic
    xr = b.LENGTH / 2 - b.END - b.RIM
    return {
        "face": -b.LENGTH / 2,
        "radius": round(min(b.END_H, b.END_H * 0.96) - b.FACE_BEVEL, 4),
        "body": {"x0": -round(xr, 4), "x1": round(xr, 4), "hy": round(b.BODY_H * 0.96, 4), "hz": b.BODY_H},
        "cupFoot": round(b.BODY_H - 0.02 + 0.58, 4),
        "gripEnd": b.GRIP_END,
    }


# ---------------------------------------------------------------- review


# a few builds: (head, handle, socket); the first is Config.STARTER_BUILD
REVIEW = [("pine", "balsa", "birch"), ("granite", "oak", "gold"), ("obsidian", "birch", "asteroidiron")]


def render(build, W: int = 300, H: int = 560, worn: Path | None = None, forms=("", "", "")):
    """Offline views (not Roblox's renderer) of one build: the whole hammer
    from the front, and the head close from in front of its face. With
    `worn` (a folder of wornhammer.py's maps), a part whose material has
    maps there wears them on its worn mesh, as the game draws it. `forms`:
    the head's, the handle's and the socket's (FORMS)."""
    sys.path.insert(0, str(HERE.parent / "hammers"))
    import json

    import hammerlook as look
    import preview
    from PIL import Image

    own = set(json.loads((worn / "parts.json").read_text())) if worn else set()
    material = {"HammerHead": build[0], "HammerShaft": build[1]}
    shots = [(np.array([0.6, 1.2, 17.0]), np.array([0.1, -2.6, 0.0]), 30.0),
             (np.array([-5.4, 2.4, 5.6]), np.array([0.0, -0.5, 0.0]), 30.0)]
    out = Image.new("RGB", (W * len(shots), H))
    for k, (eye, target, fov) in enumerate(shots):
        frame = np.zeros((H, W, 3))
        depth = np.full((H, W), np.inf)
        for name in chosen(forms):
            m = material.get(split(name)[0], build[2])
            if m in own:
                p, uv, vn = worn_parts()[WORN[name]]
                maps, info = preview.load(m, worn, "Part", "parts.json")
            else:
                p, uv, vn = parts()[name]
                maps, info = preview.load(m)
            P, N = p @ look.UP.T, vn @ look.UP.T
            tid, bary = look.raster(P, eye, target, W, H, fov)
            im = look.shade(maps, (1, 1, 1), 0.0, P, uv, N, tid, bary, eye)
            hit = tid >= 0
            pos = np.einsum("hwj,hwjc->hwc", bary, P[np.maximum(tid, 0)])
            d = np.linalg.norm(pos - eye, axis=-1)
            take = hit & (d < depth)
            frame[take] = im[take]
            depth[take] = d[take]
        bg = np.linspace(0.2, 0.1, H)[:, None, None] * np.array([1.0, 0.96, 0.9])
        frame = np.where(np.isinf(depth)[..., None], bg, frame)
        out.paste(Image.fromarray((np.clip(frame, 0, 1) * 255).astype(np.uint8)), (k * W, 0))
    return out


def main() -> None:
    from PIL import Image, ImageDraw

    tris = {n: len(v[0]) for n, v in parts().items()}
    cells = [render(b) for b in REVIEW]
    sheet = Image.new("RGB", (sum(c.width for c in cells), cells[0].height + 24), (24, 20, 32))
    d = ImageDraw.Draw(sheet)
    x = 0
    for b, c in zip(REVIEW, cells):
        sheet.paste(c, (x, 24))
        d.text((x + 6, 6), f"head {b[0]}, handle {b[1]}, socket {b[2]}", fill=(255, 255, 255))
        x += c.width
    out = HERE / "out"
    out.mkdir(exist_ok=True)
    sheet.save(out / "basichammer.png")
    print(", ".join(f"{n} {t}" for n, t in tris.items()), "triangles;", out / "basichammer.png")


if __name__ == "__main__":
    main()
