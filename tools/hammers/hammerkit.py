"""The hammer kit: the parts and the paint every hand-made hammer is built
from, after the basic hammer (basic.py, the reference sheet's Default).

Request: "Uss the basic hammer you make as a reference as to how the meshy
hammer models should be remodelled to be simpler and without artifacts,
while still keeping the details."

A hammer is clean low-poly geometry (chamfered blocks, lathes, extruded
outlines, faceted crystals) and every small detail is paint or normal map,
painted the sheet's way: flat colour ramps lighter where a face looks up, a
thin light line along each convex edge and a warm one underneath, dark
lines in the creases, gold trim, gems lit whole.

Hammer space as everywhere (shapes.py): origin in the middle of the head,
+X along the head, +Z down the handle to GRIP_END, +Y the side the game
shows.

Tags: the region (what palette it is painted with) in bits 6 up, HANDLE
(16) for the handle mesh, SOCKET (32) for the sheet's gem cup, which only
the previews show (the game seats a socket of its own, sockets.py).
"""

from __future__ import annotations

import sys
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "maps"))
from shapes import GRIP_END, X, bevelled  # noqa: E402
from charts import Mesh, Ry, T, ccw, chamfered_rect, regular  # noqa: E402,F401
from paint import Out, _fill, finish, hexc  # noqa: E402

SIZE = 512
SIDES = 12

# regions
HEAD, TRIM, SHAFT, ACCENT, ACCENT2, GEM, GEM2, DARK, END = range(9)  # END: a block head's ends
HANDLE, SOCKET = 16, 32


def tag(region: int, handle: bool = False, socket: bool = False) -> int:
    return region << 6 | (HANDLE if handle else 0) | (SOCKET if socket else 0)


def region_of(tags) -> np.ndarray:
    return np.asarray(tags) >> 6


# ---------------------------------------------------------------- palettes


@dataclass
class Paint:
    """A region's colours: a ramp from dark to light, the light line along
    its edges and the dark one in its creases; how rough and how metal."""

    dark: str
    mid: str
    light: str
    edge: str | None = None
    line: str | None = None
    rough: float = 0.55
    metal: float = 0.1
    glow: float = 0.0  # lit (0..1), for gems

    def rgb(self):
        d, m, li = hexc(self.dark), hexc(self.mid), hexc(self.light)
        e = hexc(self.edge) if self.edge else np.clip(li * 1.12 + 0.08, 0, 1)
        n = hexc(self.line) if self.line else d * 0.7
        return d, m, li, e, n


GOLD = Paint("#8E4E14", "#E0A23A", "#FFD56E", "#FFF3C4", "#7A4010", 0.32, 0.85)
LAVENDER = Paint("#5F528E", "#9384C4", "#CDC1F0", "#F3EEFF", "#463A6E")
VIOLET_GEM = Paint("#4E14A0", "#8E36F0", "#E2C8FF", "#F4E6FF", None, 0.12, 0.0, 1.0)
WARM = "#F7B47E"


@dataclass
class Design:
    id: str
    palette: dict[int, Paint]
    build: object  # (Mesh, Design) -> None: the head and anything on it
    tint: tuple[float, float, float] = (0.62, 0.3, 1.0)  # the head's glow colour
    strength: float = 0.0  # the head's glow (0: its gems are lit only in the previews' socket)
    panel: bool = False  # an inset panel on the middle of a block head
    grain: bool = False  # wood grain along the head (a log)
    moss: str | None = None  # moss patches on the head's top, this colour
    spots: str | None = None  # round spots on ACCENT2 (mushroom caps)
    lattice: bool = True  # the handle's wrap
    warm: str = WARM  # the light along the head's lower edges
    notes: dict = field(default_factory=dict)  # what the build measured (body, seat...)


# ---------------------------------------------------------------- frames


def frame(origin, zdir, xhint=(1.0, 0.0, 0.0)) -> np.ndarray:
    """A 4x4 whose local +Z is zdir, at origin."""
    z = np.asarray(zdir, float)
    z = z / np.linalg.norm(z)
    x = np.asarray(xhint, float)
    x = x - z * (x @ z)
    if np.linalg.norm(x) < 1e-6:
        x = np.array([0.0, 1.0, 0.0]) - z * z[1]
    x /= np.linalg.norm(x)
    f = np.eye(4)
    f[:3, 0], f[:3, 1], f[:3, 2], f[:3, 3] = x, np.cross(z, x), z, origin
    return f


def _face(m: Mesh, pts, outward_from, t: int) -> None:
    """One flat face, wound to face away from `outward_from`."""
    pts = np.asarray(pts, float)
    n = np.cross(pts[1] - pts[0], pts[2] - pts[0])
    if n @ (pts.mean(0) - np.asarray(outward_from, float)) < 0:
        pts = pts[::-1]
    m.polygon(np.eye(4), pts, t)


# ---------------------------------------------------------------- heads


@dataclass
class Block:
    """The sheet's T1 head: a chamfered block, its ends a little bigger with
    a big bevel round each striking face, a narrow rim between."""

    length: float = 2.4
    h: float = 0.75  # an end's half height
    depth: float = 0.96  # half depth as a share of half height
    end: float = 0.58
    rim: float = 0.06
    end_c: float = 0.18
    face_bevel: float = 0.16
    body: float = 0.853  # the middle's half height as a share of an end's
    rims: bool = True
    ends: int = HEAD  # the ends' region (the sheet: lavender stone ends round a themed middle)
    band: int = HEAD  # the rims' region (TRIM: gold bands)
    sides: tuple = (-1, 1)  # which ends to build (-1 alone: a stone end for another body)
    body: bool = True

    def build(self, m: Mesh, region: int = HEAD) -> dict:
        x1 = self.length / 2
        x0 = x1 - self.end
        xr = x0 - (self.rim if self.rims else 0.0)
        bh, eh = self.h * self.body, self.h
        rh = (bh + eh) / 2 + 0.01
        bc, rc = self.end_c * 0.55, self.end_c * 0.83
        if self.body:
            m.prism(X, chamfered_rect(bh, bh * self.depth, bc), [(-xr - 0.01, 0.0), (xr + 0.01, 0.0)], tag(region),
                    caps=(False, False))
        for s in self.sides:
            if self.rims:
                a, b = sorted((s * xr, s * x0))
                m.prism(X, chamfered_rect(rh, rh * self.depth, rc), [(a, 0.0), (b, 0.0)],
                        tag(region if self.band == HEAD else self.band))
            a, b = sorted((s * x0, s * x1))
            inner, outer = 0.03, self.face_bevel
            prof = bevelled(a, b, inner if s > 0 else outer, outer if s > 0 else inner)
            m.prism(X, chamfered_rect(eh, eh * self.depth, self.end_c), prof,
                    tag(region if self.ends == HEAD else self.ends))
        return {"kind": "block", "xr": xr, "bh": bh, "bd": bh * self.depth, "bc": bc, "bottom": bh, "top": -eh,
                "half": x1, "h": eh, "d": eh * self.depth}


def log(m: Mesh, length=2.3, r=0.62, sides=10, region=HEAD, bands=True, x0=None) -> dict:
    """A round log head along X, a little fuller in the middle, its ends
    sawn flat with a chamfer; iron bands near each end. `x0`: start there
    instead (a stone end on the other side), ending at length / 2."""
    x1 = length / 2
    a0 = -x1 if x0 is None else x0
    mid = (a0 + x1) / 2
    prof = [(r * 0.9, a0), (r * 0.97, a0 + 0.06), (r, a0 + 0.3), (r * 1.03, mid), (r, x1 - 0.3),
            (r * 0.97, x1 - 0.06), (r * 0.9, x1)]
    if x0 is not None:
        prof = prof[2:]
        prof[0] = (r * 0.98, a0)
    m.lathe(X, [(a, b) for a, b in prof], sides, tag(region), phase=np.pi / sides)
    if bands:
        for s in ((1,) if x0 is not None else (-1, 1)):
            c = s * (x1 - 0.32)
            m.lathe(X, [(r * 1.0, c - 0.07), (r * 1.06, c - 0.05), (r * 1.06, c + 0.05), (r * 1.0, c + 0.07)], sides,
                    tag(TRIM), caps=(False, False), phase=np.pi / sides)
    return {"kind": "log", "bottom": r * 0.97, "top": -r, "half": x1, "h": r, "d": r, "r": r}


def barrel(m: Mesh, length=2.3, r=0.66, sides=12, region=HEAD) -> dict:
    """A drum head along X: a fat cylinder, gold-banded ends and middle."""
    x1 = length / 2
    m.lathe(X, [(r * 0.86, -x1), (r * 0.95, -x1 + 0.08), (r, -x1 + 0.3), (r, x1 - 0.3), (r * 0.95, x1 - 0.08),
                (r * 0.86, x1)], sides, tag(region), phase=np.pi / sides)
    for c in (-x1 + 0.16, 0.0, x1 - 0.16):
        w = 0.1 if c else 0.14
        m.lathe(X, [(r * 0.98, c - w), (r * 1.07, c - w + 0.03), (r * 1.07, c + w - 0.03), (r * 0.98, c + w)], sides,
                tag(TRIM), caps=(False, False), phase=np.pi / sides)
    return {"kind": "barrel", "bottom": r * 0.97, "top": -r, "half": x1, "h": r, "d": r}


def rock(m: Mesh, length=2.4, h=0.74, d=0.7, seed=1, rough=0.09, region=HEAD, x0=None) -> dict:
    """A chunky block of rough rock along X: loops round the head, each a
    chamfered rectangle pushed in and out a little, shaded flat (knapped
    facets); its ends flat striking faces. `x0`: start there (a stone end
    on the other side)."""
    rng = np.random.default_rng(seed)
    x1 = length / 2
    a0 = -x1 if x0 is None else x0
    xs = list(a0 + (x1 - a0) * np.array([0.0, 0.05, 0.22, 0.42, 0.6, 0.8, 0.95, 1.0]))
    loops = []
    base = chamfered_rect(h, d, 0.22)  # 8 corners, in (z, y)
    for i, x in enumerate(xs):
        k = 0.86 if i == len(xs) - 1 or (i == 0 and x0 is None) else 1.0
        jit = 1 + rng.uniform(-rough, rough, len(base)) * (0.4 if i in (0, len(xs) - 1) else 1.0)
        pts = base * k * jit[:, None]
        loops.append(np.column_stack([np.full(len(pts), x), pts[:, 1], pts[:, 0]]))
    # wound anticlockwise seen from the next loop (+X)
    loops = [lp[::-1] for lp in loops]
    m.loft(np.eye(4), loops, tag(region), flat=True)
    return {"kind": "rock", "bottom": h, "top": -h, "half": x1, "h": h, "d": d}


def orb(m: Mesh, r=0.78, z=-0.12, region=HEAD, sides=16) -> dict:
    """A round head: a loft of rings (its normals averaged across them, so
    it shades smooth with no bands), small flat caps at the poles."""
    lat = np.linspace(-np.pi / 2 + 0.2, np.pi / 2 - 0.2, 13)
    a = np.linspace(0, 2 * np.pi, sides, endpoint=False)
    loops = [np.column_stack([np.cos(a) * r * np.cos(t), np.sin(a) * r * np.cos(t), np.full(sides, z + r * np.sin(t))])
             for t in lat]
    m.loft(np.eye(4), loops, tag(region))
    return {"kind": "orb", "bottom": z + r * 0.92, "top": z - r, "half": r, "h": r, "d": r}


# ---------------------------------------------------------------- ornaments


def crystal(m: Mesh, base, axis, length, r, region=ACCENT, sides=6, tip=0.32, twist=0.0) -> None:
    """A faceted crystal standing on `base` along `axis`: a prism then a point."""
    f = frame(base, axis)
    poly = regular(sides, r, twist)
    m.prism(f, poly, [(-0.2 * r, 0.0), (length * (1 - tip), 0.0)], tag(region), caps=(True, False))
    m.pyramid(f @ T(0, 0, 0), poly, length * (1 - tip), length, tag(region), cap=False)


def spike(m: Mesh, base, axis, length, r, region=ACCENT, sides=4, twist=np.pi / 4) -> None:
    f = frame(base, axis)
    m.pyramid(f, regular(sides, r, twist), -0.05, length, tag(region), cap=True)


def plate(m: Mesh, centre, normal, outline, depth, region, xhint=(1.0, 0.0, 0.0), bevel=0.0, dome=0.0) -> None:
    """A flat piece of `outline` (local XY) standing `depth` out of a face
    along `normal`; optionally domed to a low point (a star's facets)."""
    f = frame(centre, normal, xhint)
    outline = np.asarray(outline, float)
    if bevel > 0:
        m.prism(f, outline, [(-0.04, 0.0), (depth - bevel, 0.0), (depth, bevel)], tag(region), caps=(True, dome <= 0))
    else:
        m.prism(f, outline, [(-0.04, 0.0), (depth, 0.0)], tag(region), caps=(True, dome <= 0))
    if dome > 0:
        m.pyramid(f, outline, depth, depth + dome, tag(region), cap=False)


def star_outline(R, r, n=5, phase=np.pi / 2):
    a = np.arange(2 * n) * np.pi / n + phase
    rad = np.where(np.arange(2 * n) % 2 == 0, R, r)
    return np.column_stack([np.cos(a) * rad, np.sin(a) * rad])


def crescent_outline(R, thick, n=14):
    """A crescent opening to +X: a disc of radius R with a smaller one
    (0.82 R) cut from it off-centre, `thick` across at its middle."""
    r = 0.82 * R
    c = thick + r - R  # the cut's centre, along +X
    x = (R * R - r * r + c * c) / (2 * c)
    y = float(np.sqrt(max(R * R - x * x, 1e-9)))
    t0 = np.arctan2(y, x)
    outer = np.linspace(t0, 2 * np.pi - t0, n)
    f0 = np.arctan2(y, x - c)
    inner = np.linspace(2 * np.pi - f0, f0, n)[1:-1]
    return np.vstack([np.column_stack([np.cos(outer) * R, np.sin(outer) * R]),
                      np.column_stack([c + np.cos(inner) * r, np.sin(inner) * r])])


def gear_outline(R, teeth=8, depth=0.12, hole=0.0):
    pts = []
    for i in range(teeth):
        a0 = 2 * np.pi * i / teeth
        w = np.pi / teeth
        for da, rr in ((-0.5 * w, R - depth), (-0.32 * w, R), (0.32 * w, R), (0.5 * w, R - depth)):
            pts.append((np.cos(a0 + da) * rr, np.sin(a0 + da) * rr))
    return np.array(pts)


def ring(m: Mesh, centre, axis, R, r, region=TRIM, n=24, k=8) -> None:
    m.torus(frame(centre, axis), R, r, tag(region), n, k)


def disc(m: Mesh, centre, normal, R, depth, region=TRIM, sides=16, dome=0.0, bevel=0.03) -> None:
    """A round boss on a face: a short cylinder, its rim bevelled, its top
    flat or domed."""
    f = frame(centre, normal)
    prof = [(R, -0.03)]
    if depth - bevel > -0.02:
        prof.append((R, depth - bevel))
    prof.append((R - bevel, depth))
    if dome > 0:
        a = np.linspace(0, np.pi / 2, 7)[1:]
        prof += [((R - bevel) * np.cos(t), depth + dome * np.sin(t)) for t in a]
    else:
        prof += [(0.0, depth)]
    m.lathe(f, prof, sides, tag(region), caps=(True, False))


def kite_gem(m: Mesh, centre, normal, w, h, region=GEM, up=(0.0, 0.0, -1.0), height=0.12) -> None:
    """A kite-cut gem lying on a face: four facets round a small table."""
    nrm = np.asarray(normal, float) / np.linalg.norm(normal)
    u = np.asarray(up, float)
    u = u - nrm * (u @ nrm)
    u /= np.linalg.norm(u)
    s = np.cross(nrm, u)
    c = np.asarray(centre, float)
    rim = np.array([c + u * h * 0.55, c + s * w / 2 + u * h * 0.08, c - u * h * 0.45, c - s * w / 2 + u * h * 0.08])
    mid = rim.mean(0)
    table = mid + 0.38 * (rim - mid) + nrm * height
    back = mid - nrm * 0.3
    for i in range(4):
        j = (i + 1) % 4
        _face(m, [rim[i], rim[j], table[j], table[i]], back, tag(region))
    _face(m, table, back, tag(region))


def _seg_dist(p, a, b) -> float:
    ab = b - a
    t = np.clip((p - a) @ ab / max(ab @ ab, 1e-12), 0.0, 1.0)
    return float(np.linalg.norm(p - (a + ab * t)))


def soft_inset(poly, d) -> np.ndarray:
    """An anticlockwise outline, convex or not, moved in by up to d: each
    corner moves along its mitre but never more than 0.4 of the outline's
    width there (the distance to the nearest edge that doesn't touch it),
    so thin horns and claw tips taper in place instead of crossing over."""
    P = np.asarray(poly, float)
    k = len(P)
    out = np.empty_like(P)
    for i in range(k):
        p0, p1, p2 = P[i - 1], P[i], P[(i + 1) % k]
        e0 = (p1 - p0) / max(np.linalg.norm(p1 - p0), 1e-9)
        e1 = (p2 - p1) / max(np.linalg.norm(p2 - p1), 1e-9)
        n0 = np.array([-e0[1], e0[0]])
        n1 = np.array([-e1[1], e1[0]])
        bis = n0 + n1
        nb = np.linalg.norm(bis)
        bis = bis / nb if nb > 1e-9 else n1
        width = min(
            (_seg_dist(p1, P[j], P[(j + 1) % k]) for j in range(k) if j not in (i - 1 if i else k - 1, i)),
            default=d * 3,
        )
        reach = d / max(np.sqrt(max((1 + n0 @ n1) / 2, 1e-6)), 0.35)
        out[i] = p1 + bis * min(reach, 0.4 * width, 2.0 * d)
    return out


def blade(m: Mesh, centre, normal, pts, depth, region=ACCENT, xhint=(1.0, 0.0, 0.0), ridge=0.0) -> None:
    """A flat curved shape (wing, fin, claw, wave, leaf, crescent) from an
    outline in local XY, `depth` thick, centred on its plane. A ridge
    bevels both faces' rims out to `ridge` proud of the slab, following the
    outline (so a hollow, like a crescent's, stays open). Facing the game's
    side (normal +Y, xhint +X), local +X runs along the head and local +Y
    is up (hammer -Z)."""
    f = frame(centre, normal, xhint)
    pts = ccw(np.asarray(pts, float))
    t = tag(region)
    hz = depth / 2
    if ridge <= 0:
        m.prism(f, pts, [(-hz, 0.0), (hz, 0.0)], t)
        return
    inner = soft_inset(pts, max(ridge * 1.4, 0.04))
    rings = [(inner, -hz - ridge * 0.6), (pts, -hz), (pts, hz), (inner, hz + ridge)]
    k = len(pts)
    loops = [np.column_stack([r, np.full(k, z)]) for r, z in rings]
    for a in range(len(loops) - 1):
        r0, r1 = loops[a], loops[a + 1]
        for i in range(k):
            j = (i + 1) % k
            m.polygon(f, np.array([r0[i], r0[j], r1[j], r1[i]]), t)
    m.polygon(f, loops[0][::-1], t)
    m.polygon(f, loops[-1], t)


def tapered(points, widths) -> np.ndarray:
    """An outline round a centre line (local XY), `widths` across."""
    P = np.asarray(points, float)
    left, right = [], []
    for i, (pt, w) in enumerate(zip(P, widths)):
        d = P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]
        d = d / np.linalg.norm(d)
        nrm = np.array([-d[1], d[0]])
        left.append(pt + nrm * w / 2)
        right.append(pt - nrm * w / 2)
    return np.array(right + left[::-1])


def arc(c, r, a0, a1, n=8):
    a = np.linspace(a0, a1, n)
    return np.column_stack([c[0] + np.cos(a) * r, c[1] + np.sin(a) * r])


def leaf(m: Mesh, base, direction, normal, length, width, region=ACCENT, bend=0.15, n=6) -> None:
    """A leaf or petal: a thin lens-shaped blade from `base` along
    `direction`, cupped a little toward `normal`, its tip curling back."""
    d = np.asarray(direction, float)
    d /= np.linalg.norm(d)
    nv = np.asarray(normal, float)
    nv = nv - d * (nv @ d)
    nv /= np.linalg.norm(nv)
    s = np.cross(d, nv)
    loops = []
    for i in range(n + 1):
        t = i / n
        c = np.asarray(base, float) + d * length * t + nv * bend * length * t * t
        w = width * np.sin(np.pi * min(0.97, max(t, 0.03))) ** 0.8 / 2
        th = max(w * 0.18, 0.012)
        lp = np.array([c + s * w, c + nv * th, c - s * w, c - nv * th * 0.6])
        loops.append(lp[::-1])
    m.loft(np.eye(4), loops, tag(region))


def tube(m: Mesh, points, radii, region=TRIM, k=8, caps=(True, True)) -> None:
    """A round tube along a polyline (pipes, vines, coral)."""
    P = np.asarray(points, float)
    rr = np.broadcast_to(np.asarray(radii, float), (len(P),))
    loops = []
    prev = None
    for i, p in enumerate(P):
        d = P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]
        d /= np.linalg.norm(d)
        if prev is None:
            ref = np.array([0.0, 1.0, 0.0]) if abs(d[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
            u = ref - d * (ref @ d)
        else:
            u = prev - d * (prev @ d)
        u /= np.linalg.norm(u)
        prev = u
        v = np.cross(d, u)
        a = np.linspace(0, 2 * np.pi, k, endpoint=False)
        loops.append(np.array([p + (u * np.cos(t) + v * np.sin(t)) * rr[i] for t in a]))
    m.loft(np.eye(4), loops, tag(region), caps=caps)


def mushroom(m: Mesh, base, height, cap_r, region_cap=ACCENT2, region_stem=ACCENT, tilt=(0.0, 0.0)) -> None:
    """A toadstool standing up (-Z) from `base`: a stem and a domed cap."""
    f = frame(base, (tilt[0], tilt[1], -1.0))
    sr = cap_r * 0.28
    m.lathe(f, [(sr * 1.15, -0.05), (sr, height * 0.5), (sr * 0.9, height)], 8, tag(region_stem), caps=(False, False))
    a = np.linspace(0, np.pi / 2, 7)
    prof = [(sr * 0.8, height - 0.02), (cap_r, height + 0.02)]
    prof += [(max(cap_r * np.cos(t), 1e-3), height + 0.05 + cap_r * 0.62 * np.sin(t)) for t in a[1:]]
    m.lathe(f, prof, 12, tag(region_cap), caps=(True, False))


# ---------------------------------------------------------------- socket and handle


def socket(m: Mesh, top: float, grip_r: float, region=TRIM, gem=GEM) -> None:
    """The sheet's S1 socket (previews only): a gold bowl under the head, a
    tall kite gem in its front, a ring round its foot."""
    prof = [(0.28, top), (0.52, top + 0.02), (0.54, top + 0.09), (0.5, top + 0.13), (0.42, top + 0.34),
            (0.33, top + 0.46), (0.35, top + 0.48), (0.35, top + 0.56), (grip_r + 0.01, top + 0.58)]
    m.lathe(np.eye(4), prof, SIDES + 4, tag(region, socket=True))
    rz, zz = np.array([r for r, _ in prof]), np.array([z for _, z in prof])

    def on_cup(x: float, z: float, out: float) -> list[float]:
        r = np.interp(z, zz[1:6], rz[1:6])
        return [x, float(np.sqrt(max(r * r - x * x, 0.0))) + out, z]

    zc = top + 0.29
    rim = np.array([on_cup(0.0, zc - 0.22, 0.03), on_cup(0.19, zc - 0.03, 0.02), on_cup(0.0, zc + 0.21, 0.02),
                    on_cup(-0.19, zc - 0.03, 0.02)])
    mid = rim.mean(0)
    table = mid + 0.38 * (rim - mid) * np.array([1.0, 0.0, 1.0]) + np.array([0.0, 0.12, 0.0])
    back = mid - np.array([0.0, 0.3, 0.0])
    for i in range(4):
        j = (i + 1) % 4
        _face(m, [rim[i], rim[j], table[j], table[i]], back, tag(gem, socket=True))
    _face(m, table, back, tag(gem, socket=True))


def wrap_handle(m: Mesh, top: float, r: float = 0.24) -> None:
    """The sheet's H1 handle: a shaft bound in a diamond lattice, two gold
    bands under the socket and two at the grip, a plain end, a gold foot."""
    m.lathe(np.eye(4), [(r, top), (r, 6.12), (r + 0.015, 6.135), (r + 0.015, 6.37)], SIDES, tag(SHAFT, True),
            caps=(True, False))

    def band(a: float, b: float, out: float) -> None:
        m.lathe(np.eye(4), [(r, a), (r + out, a + 0.015), (r + out, b - 0.015), (r, b)], SIDES, tag(TRIM, True),
                caps=(False, False))

    band(1.22, 1.38, 0.06)
    band(1.4, 1.5, 0.045)
    band(5.83, 5.95, 0.05)
    band(5.97, 6.13, 0.065)
    m.lathe(np.eye(4), [(r + 0.01, 6.33), (0.29, 6.37), (0.3, 6.46), (0.27, 6.55), (0.15, GRIP_END), (0.0, GRIP_END)],
            SIDES, tag(TRIM, True), caps=(False, False))


LATTICE = (1.52, 5.83)
SLOPE = 0.7


# ---------------------------------------------------------------- paint

LIGHT = np.array([-0.35, 0.55, -0.75])
LIGHT = LIGHT / np.linalg.norm(LIGHT)


def _mix(a, b, t):
    t = np.clip(np.asarray(t, float), 0, 1)[:, None]
    return a * (1 - t) + b * t


def _ramp(d, m_, li, t):
    return np.where((t < 0.5)[:, None], _mix(d, m_, t / 0.5), _mix(m_, li, (t - 0.5) / 0.5))


def _hash3(q: np.ndarray) -> np.ndarray:
    h = np.sin(q @ np.array([127.1, 311.7, 74.7])) * 43758.5453
    return h - np.floor(h)


def paint(s, d: Design, grip_r: float = 0.24) -> Out:
    reg = region_of(s.tag)
    p, n = s.p, s.n
    K = len(p)
    up = np.clip(-n[:, 2], 0, 1)
    down = np.clip(n[:, 2], 0, 1)
    lit = np.clip(n @ LIGHT, 0, 1)
    edge = np.clip(1 - s.edge / 0.03, 0, 1) ** 1.5
    warm_e = np.clip(1 - s.edge / 0.05, 0, 1) ** 1.2
    crease = np.clip(1 - s.crease / 0.022, 0, 1)
    alb = np.zeros((K, 3))
    height = np.zeros(K)
    rough = np.full(K, 0.55)
    metal = np.zeros(K)
    emit = np.zeros(K)
    info = d.notes.get("head", {})
    hh = float(info.get("h", 0.75))
    handle = (s.tag & HANDLE) > 0
    warm = hexc(d.warm)
    # a head made from a Meshy model (sheet_remesh.py): Meshy's own light and
    # shade within a region, and studs to the nearest other region
    shade = getattr(s, "shade", None)
    shade = np.zeros(K) if shade is None else shade
    outline = getattr(s, "outline", None)
    seam = np.zeros(K) if outline is None else np.clip(1 - outline / 0.012, 0, 1) ** 1.2
    for r, pal in d.palette.items():
        sel = reg == r
        if not sel.any():
            continue
        dk, md, lt, ed, ln = pal.rgb()
        if pal.glow > 0:  # a gem: facets lit by the light, a bright heart
            f = np.clip(0.7 + 0.6 * lit + 1.5 * shade, 0, 1)
            col = _mix(dk, md, f)
            col = _mix(col, lt, np.clip(n[:, 1] - 0.85, 0, 1) / 0.15 * 0.8 + edge * 0.5)
            emit[sel] = pal.glow
        else:
            if pal.metal > 0.5:
                t = 0.45 + 0.35 * up + 0.3 * lit - 0.35 * down
            elif r == SHAFT:
                t = 0.35 + 0.45 * lit
            else:
                t = 0.42 + 0.3 * np.clip(-p[:, 2] / max(hh, 0.3), -1, 1) * (~handle) + 0.35 * up - 0.3 * down
            col = _ramp(dk, md, lt, t + shade)
            under = np.clip((p[:, 2] - 0.15) / 0.3, 0, 1) * (~handle) * (pal.metal < 0.5)
            col = _mix(col, ed, edge * 0.85 * (1 - under))
            col = _mix(col, warm, warm_e * 0.7 * under)
            col = _mix(col, ln, crease * 0.75)
        col = _mix(col, ln, seam * 0.8)
        alb[sel] = col[sel]
        rough[sel] = pal.rough
        metal[sel] = pal.metal
    height -= 0.003 * crease + 0.003 * seam

    hd = (reg == HEAD) & ~handle
    if d.panel and info.get("kind") == "block":
        dk, md, lt, ed, ln = d.palette[HEAD].rgb()
        xr = info["xr"]
        body = hd & (np.abs(p[:, 0]) < xr)
        flat = body & (np.max(np.abs(n), 1) > 0.97)
        ins = 0.1
        side = np.abs(n[:, 1]) > 0.97
        a = np.where(side, np.abs(p[:, 2]), np.abs(p[:, 1]))
        lim = np.where(side, info["bh"], info["bd"]) - info["bc"] - ins + 0.08
        box = np.maximum(np.abs(p[:, 0]) - (xr - ins), a - lim)
        pan = flat * np.clip(1 - np.abs(box) / 0.011, 0, 1)
        lip = flat * np.clip(1 - np.abs(box + 0.022) / 0.009, 0, 1)
        alb = _mix(alb, ln, pan * 0.7)
        alb = _mix(alb, lt, lip * 0.5)
        height -= 0.004 * pan
    if info.get("kind") == "block":  # a seam across each striking face
        ends = np.isin(reg, [HEAD, END]) & ~handle
        face = ends & (np.abs(n[:, 0]) > 0.9) & (np.abs(p[:, 0]) > info["half"] - 0.02)
        seam = face * np.clip(1 - np.abs(p[:, 2]) / 0.012, 0, 1)
        alb = _mix(alb, d.palette[END if END in d.palette else HEAD].rgb()[4], seam * 0.8)
        height -= 0.004 * seam
    if d.grain:  # a log: grain along it, rings on its sawn ends
        dk, md, lt, ed, ln = d.palette[HEAD].rgb()
        endf = hd & (np.abs(n[:, 0]) > 0.8)
        rr = np.hypot(p[:, 1], p[:, 2])
        rings = endf * (np.abs(np.sin(rr * 26)) < 0.18)
        ang = np.arctan2(p[:, 1], p[:, 2])
        wav = np.sin(ang * 9 + np.sin(p[:, 0] * 3.1) * 1.3)
        grain = hd & ~endf & (wav > 0.86)
        alb = _mix(alb, ln, rings * 0.55 + grain * 0.5)
        height -= 0.003 * (rings + grain)
    if d.moss:
        mc = hexc(d.moss)
        q = np.floor(p * 3.2)
        blob = (_hash3(q) > 0.45) * 1.0
        patch = hd & (up > 0.45)
        wob = np.sin(p[:, 0] * 7.3 + p[:, 1] * 5.1) * 0.5 + 0.5
        mossy = patch * np.clip(blob * 0.7 + wob * 0.5 - 0.4, 0, 1)
        moss = _ramp(mc * 0.55, mc, np.clip(mc * 1.3 + 0.05, 0, 1), 0.3 + 0.5 * up)
        alb = _mix(alb, moss, mossy)
    if d.spots:
        sc = hexc(d.spots)
        cap = reg == ACCENT2
        cell = np.floor(p * 9.0)
        fr = p * 9.0 - cell - 0.5
        rnd = _hash3(cell)
        spot = cap & (rnd > 0.45) & (np.linalg.norm(fr, axis=1) < 0.36) & (up > 0.1)
        alb = _mix(alb, sc, spot * 0.95)
    if d.lattice:
        dk, md, lt, ed, ln = d.palette[SHAFT].rgb()
        sh = (reg == SHAFT) & (p[:, 2] > LATTICE[0]) & (p[:, 2] < LATTICE[1])
        u = np.arctan2(p[:, 1], p[:, 0]) * grip_r
        pitch = np.pi * grip_r

        def dist(v):
            f = np.mod(v / pitch, 1.0)
            return np.minimum(f, 1 - f) * pitch

        w = SLOPE * p[:, 2]
        dd = np.minimum(dist(u + w), dist(u - w))
        dl = np.minimum(dist(u + w - 0.03), dist(u - w - 0.03))
        groove = sh * np.clip(1 - dd / 0.02, 0, 1)
        lip = sh * np.clip(1 - dl / 0.016, 0, 1) * (1 - groove)
        alb = _mix(alb, ln, groove * 0.85)
        alb = _mix(alb, ed, lip * 0.6)
        height -= 0.006 * groove
    return Out(np.clip(alb, 0, 1), height, rough, metal, emit, d.tint, max(d.strength, 1.0))


# ---------------------------------------------------------------- make


def build_mesh(d: Design, preview: bool = True) -> Mesh:
    m = Mesh()
    info = d.build(m, d)
    d.notes["head"] = info
    seat = float(info.get("bottom", 0.64)) - 0.02
    d.notes["seat"] = seat
    if preview:
        socket(m, seat, 0.24)
        wrap_handle(m, seat + 0.4)
    else:  # the game seats a socket of its own (sockets.py): the shaft runs on up into the head
        wrap_handle(m, seat - 0.15)
    return m


def make(d: Design, preview: bool = True) -> dict:
    from uvbake import bake

    m = build_mesh(d, preview)
    p, uv, tags, vn, rho = m.pack(SIZE)
    s = bake(p, uv, SIZE, tags, vn)
    o = paint(s, d)
    maps = finish(s, o)
    # gems glow whole: round_glow judges each chart on its own, and a gem's
    # facets are thin charts, though together they make one round gem
    reg = region_of(s.tag)
    gem = _fill(s.image(np.isin(reg, [GEM, GEM2]).astype(float)), s.near) > 0.5
    maps["Emissive"] = np.where(gem, _fill(s.image(o.emit), s.near), maps["Emissive"])
    maps["Color"] = np.where(gem[..., None], _fill(s.image(o.albedo), s.near), maps["Color"])
    return {"id": d.id, "p": p, "uv": uv, "vn": vn, "tags": tags, "maps": maps, "density": rho, "design": d}


def render(b: dict, eye, target, W: int = 360, H: int = 600, fov: float = 32.0, tint=(0.62, 0.3, 1.0)):
    import hammerlook as look
    from PIL import Image

    P = b["p"] @ look.UP.T
    N = b["vn"] @ look.UP.T
    tid, bary = look.raster(P, np.asarray(eye, float), np.asarray(target, float), W, H, fov)
    im = look.shade(b["maps"], tint, 1.0, P, b["uv"], N, tid, bary, np.asarray(eye, float))
    return Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8))
