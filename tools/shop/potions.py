#!/usr/bin/env python3
"""A potion of its own for every kind (request: "Make the potions look
better, with unique models for different types and actual texture"): each
kind's bottle, stopper and trim differ, and every face wears the potions'
painted atlas (tools/shop/potion_atlas.py).

    luck       a round flask with a clover label, a cork bound in twine and
               a sprig of clover tucked in the twine
    power      a squat jar in two riveted iron bands, an iron cap with a ring
    reach      a wide conical flask, brass rings up its neck, a cork with a
               brass cog standing on it
    midas      an onion-domed bottle on a gold foot, a gold coin on its front
    haste      a slender vial in a wooden stand with three fins, an arrowhead
               stopper
    twin       two small flasks grown together, tied at the necks
    sledge     a square-shouldered bottle in a leather belt, a sledgehammer
               head for a stopper
    blessing   a round flask on a gold foot with white wings and a halo
    elixir     a tall decanter with gold collars and a gold star stopper

and the Daily Wheel's others (request: "make potions in the daily wheel all
unique potions"), whose marks are modelled, not painted, so the atlas stays
as it is:

    clockwork    a drum with two brass cogs on its front and a winding key
    treasure     a pot-bellied flask, a stack of gold coins for a stopper and
                 more round its foot
    merchant     a square bottle with a pair of gold scales on its cork
    mirror       a round flask in a gold hoop, a hand mirror's face on it
    hourglass    two bulbs of sand between wooden discs on four gold posts
    phoenix      a flame-shaped bottle before a fan of feathers, a flame for a
                 stopper
    quicksilver  a drop of silver on an iron foot, a gold bolt for a stopper
    token        a wide jar with a bronze, a silver and a gold token on it
    tide         a net-bound bottle with a pale scallop shell for a stopper
    comet        a night-blue globe in a tilted gold ring, a star and its
                 tail riding on it

Each kind is three meshes, standing on their foot (the middle of their
base) at the origin, the front (the label) toward +Z:

  <Kind>Body   everything opaque: the liquid (painted in the kind's colour
               through the corners' colours), stopper, trim and label
  <Kind>Glass  the glass, its inner wall first and then its outer, to be
               shown see-through
  <Kind>Shine  a soft oval of light on the glass, to be shown a little
               see-through

`build()` returns {kind: {"Body": records, "Glass": ..., "Shine": ...}} as
fbx.SMOOTH_RECORD (a normal at every corner: round things are smooth).
"""

from __future__ import annotations

import contextlib
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
sys.path.insert(0, str(HERE))
import fbx  # noqa: E402
import kit  # noqa: E402
import potion_atlas as PA  # noqa: E402
from kit import Part, Rx, Ry, Rz, T, lighten, shade  # noqa: E402

GLASS_T = 0.035  # the glass's thickness
LIFT = 0.012  # labels and shine stand this far off the glass
GLASS_TINT = np.array([0.87, 0.95, 1.0])
WHITE = np.ones(3)
NATURAL = np.full(3, 0.96)  # corner colour on cells painted in their own colours


# Config.POTION_KINDS' colours of the kinds with no label in the atlas
UNLABELLED = {
    "clockwork": "#4F86FF", "treasure": "#E0485A", "merchant": "#A6D04A", "mirror": "#B9A5FF",
    "hourglass": "#EBCB8B", "phoenix": "#FF6A2E", "quicksilver": "#C2CCDA", "token": "#E39A5C",
    "tide": "#2CC5C0", "comet": "#7C6CFF",
}


def kind_colour(kind: str) -> np.ndarray:
    return PA.hexrgb(UNLABELLED[kind] if kind in UNLABELLED else PA.KINDS[kind][0])


# ------------------------------------------------------------------ a mesh with UVs


class Mesh:
    """Triangles with a normal, a colour and an atlas UV at every corner."""

    def __init__(self):
        self.p: list[np.ndarray] = []
        self.n: list[np.ndarray] = []
        self.c: list[np.ndarray] = []
        self.uv: list[np.ndarray] = []

    def tri(self, p, n, c, uv) -> None:
        p = np.asarray(p, float)
        if np.linalg.norm(np.cross(p[1] - p[0], p[2] - p[0])) < 1e-10:
            return
        self.p.append(p)
        self.n.append(np.asarray(n, float))
        self.c.append(np.asarray(c, float))
        self.uv.append(np.asarray(uv, float))

    def quad(self, p, n, c, uv) -> None:
        for f in ((0, 1, 2), (0, 2, 3)):
            self.tri([p[i] for i in f], [n[i] for i in f], [c[i] for i in f], [uv[i] for i in f])

    def add(self, other: "Mesh") -> None:
        self.p += other.p
        self.n += other.n
        self.c += other.c
        self.uv += other.uv

    def __len__(self) -> int:
        return len(self.p)

    def records(self) -> np.ndarray:
        out = np.zeros(len(self.p), dtype=fbx.SMOOTH_RECORD)
        if not self.p:
            return out
        p, n, c, uv = (np.array(x) for x in (self.p, self.n, self.c, self.uv))
        # wind anticlockwise round the way the corners face
        fn = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        bad = np.einsum("ij,ij->i", fn, n.sum(1)) < 0
        for a in (p, n, c, uv):
            a[bad] = a[bad][:, ::-1]
        out["p"], out["vn"], out["c"], out["uv"] = p, n, np.clip(c, 0, 1), uv
        out["n"] = kit.normals(out["p"])
        return out


def apply(m: np.ndarray, pts) -> np.ndarray:
    pts = np.asarray(pts, float)
    return pts @ m[:3, :3].T + m[:3, 3]


def turn(m: np.ndarray, nrm) -> np.ndarray:
    v = np.asarray(nrm, float) @ m[:3, :3].T
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


# ------------------------------------------------------------------ cross-sections


def section(shape, a):
    """The unit cross-section's point at angle a (radians): a circle, a
    regular polygon ("ngon", sides, first corner in degrees) with flat
    sides, or a rounded square ("round", power)."""
    a = np.asarray(a, float)
    if shape is None:
        rho = np.ones_like(a)
    elif shape[0] == "ngon":
        k, ph = shape[1], np.radians(shape[2])
        w = 2 * np.pi / k
        t = np.mod(a - ph, w) - w / 2
        rho = np.cos(np.pi / k) / np.cos(t)
    else:
        p = shape[1]
        rho = (np.abs(np.cos(a)) ** p + np.abs(np.sin(a)) ** p) ** (-1 / p)
    return np.stack([rho * np.cos(a), rho * np.sin(a)], axis=-1)


def dsection(shape, a):
    e = 1e-4
    return (section(shape, np.asarray(a) + e) - section(shape, np.asarray(a) - e)) / (2 * e)


def angles(shape, seg: int, phase: float = 0.0) -> tuple[np.ndarray, bool]:
    """The angles round (seg + 1 of them, the last a full turn on) and
    whether the sides between them are flat."""
    if shape is not None and shape[0] == "ngon":
        k, ph = shape[1], np.radians(shape[2])
        return ph + np.arange(k + 1) * 2 * np.pi / k, True
    return np.radians(phase) + np.arange(seg + 1) * 2 * np.pi / seg, False


def surface_normal(shape, a, rt, yt):
    """The outward normal of the surface swept by a profile with tangent
    (rt, yt) at angle a."""
    c, dc = section(shape, a), dsection(shape, a)
    n = np.array([yt * dc[1], rt * (c[1] * dc[0] - c[0] * dc[1]), -yt * dc[0]])
    ln = np.linalg.norm(n)
    return n / ln if ln > 1e-9 else np.array([0.0, -np.sign(rt) or 1.0, 0.0])


def tangents(prof: np.ndarray, closed: bool = False) -> np.ndarray:
    out = []
    k = len(prof)
    for i in range(k):
        if closed:
            a, b = prof[(i - 1) % (k - 1)], prof[(i + 1) % (k - 1)]
        else:
            a, b = prof[max(i - 1, 0)], prof[min(i + 1, k - 1)]
        d = b - a
        out.append(d / max(np.linalg.norm(d), 1e-12))
    return np.array(out)


# ------------------------------------------------------------------ surfaces of revolution


def revolve(mesh: Mesh, prof, cell: str, cols, seg: int = 24, shape=None, m=None, flip: bool = False,
            crease: bool = False, closed: bool = False, phase: float = 0.0, v_span: float | None = None) -> None:
    """A surface swept round m's Y by `prof` ((radius, y) rows, bottom up),
    in atlas cell `cell`: once round is the cell's width, so its wrap hides
    the seam; up the profile is the cell's height at the same scale (or
    squeezed to fit). `cols`: one colour or one per row. `crease` gives each
    band its own normal up the profile (cut facets); `flip` turns it inside
    out; `closed` for a profile that comes back to its start (a ring)."""
    m = np.eye(4) if m is None else m
    prof = np.asarray(prof, float)
    k = len(prof)
    cols = np.asarray(cols, float)
    if cols.ndim == 1:
        cols = np.tile(cols, (k, 1))
    ang, flat = angles(shape, seg, phase)
    tan = tangents(prof, closed)
    arc = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(prof, axis=0), axis=1))])
    rmax = max(prof[:, 0].max(), 1e-3)
    span = v_span if v_span is not None else max(arc[-1], 2 * np.pi * rmax)
    v = np.clip(arc / span, 0, 1)
    nseg = len(ang) - 1
    for b in range(k - 1):
        band_t = prof[b + 1] - prof[b]
        band_t = band_t / max(np.linalg.norm(band_t), 1e-12)
        # a band lying nearly flat wears the cell laid flat across it (as a
        # cap does), not wrapped round, which would fan its grain out
        level = abs(band_t[1]) < 0.35
        for j in range(nseg):
            amid = (ang[j] + ang[j + 1]) / 2
            ps, ns, cs, uvs = [], [], [], []
            for i, jj in ((b, j), (b, j + 1), (b + 1, j + 1), (b + 1, j)):
                r, y = prof[i]
                a = ang[jj]
                sx, sz = section(shape, a)
                ps.append([r * sx, y, r * sz])
                rt, yt = band_t if crease else tan[i]
                nn = surface_normal(shape, amid if flat else a, rt, yt)
                ns.append(-nn if flip else nn)
                cs.append(cols[i])
                if level:
                    uvs.append(PA.uv(cell, 0.5 + 0.48 * r * sx / rmax, 0.5 + 0.48 * r * sz / rmax))
                else:
                    uvs.append(PA.uv(cell, jj / nseg, v[i]))
            mesh.quad(apply(m, ps), turn(m, ns), cs, uvs)


def cap(mesh: Mesh, y: float, r: float, cell: str, col, up: bool = True, shape=None, seg: int = 24, m=None,
        phase: float = 0.0) -> None:
    """A flat face across the profile at height y, facing up or down, the
    cell laid across it."""
    m = np.eye(4) if m is None else m
    ang, _ = angles(shape, seg, phase)
    n = np.array([0.0, 1.0 if up else -1.0, 0.0])
    col = np.asarray(col, float)
    centre = np.array([0.0, y, 0.0])
    for j in range(len(ang) - 1):
        pts = [centre]
        uvs = [PA.uv(cell, 0.5, 0.5)]
        for a in (ang[j], ang[j + 1]):
            sx, sz = section(shape, a)
            pts.append(np.array([r * sx, y, r * sz]))
            uvs.append(PA.uv(cell, 0.5 + 0.48 * sx, 0.5 + 0.48 * sz))
        mesh.tri(apply(m, pts), turn(m, [n, n, n]), [col] * 3, uvs)


def ring(mesh: Mesh, y: float, big: float, small: float, cell: str, col, seg: int = 22, around: int = 8,
         m=None) -> None:
    """A round ring (twine, a band) about m's Y at height y."""
    t = np.linspace(-np.pi / 2, 1.5 * np.pi, around + 1)
    prof = np.column_stack([big + small * np.cos(t), y + small * np.sin(t)])
    revolve(mesh, prof, cell, col, seg=seg, m=m, closed=True, v_span=2 * np.pi * (big + small))


class Surface:
    """Points and normals on a swept surface, for things laid on it."""

    def __init__(self, prof, shape=None, m=None):
        prof = np.asarray(prof, float)
        keep = [0]
        for i in range(1, len(prof)):
            if prof[i, 1] > prof[keep[-1], 1] + 1e-6:
                keep.append(i)
        self.prof = prof[keep]
        self.shape = shape
        self.m = np.eye(4) if m is None else m

    def local(self, a, y):
        r = float(np.interp(y, self.prof[:, 1], self.prof[:, 0]))
        sx, sz = section(self.shape, a)
        return np.array([r * sx, y, r * sz])

    def at(self, a: float, y: float, lift: float = 0.0):
        """The point at angle a (radians) and height y, `lift` off the
        surface, and the normal there, in world space."""
        e = 1e-3
        p = self.local(a, y)
        da = self.local(a + e, y) - self.local(a - e, y)
        dy = self.local(a, y + e) - self.local(a, y - e)
        n = np.cross(da, dy)
        if n @ np.array([p[0], 0.0, p[2]]) < 0:
            n = -n
        n /= max(np.linalg.norm(n), 1e-12)
        return apply(self.m, p + n * lift), turn(self.m, n)


def patch(mesh: Mesh, surf: Surface, cell: str, a0: float, a1: float, y0: float, y1: float, col=WHITE,
          lift: float = LIFT, nu: int = 8, nv: int = 6) -> None:
    """A label laid on a surface from angle a0 to a1 (degrees; 90 faces +Z)
    and height y0 to y1, its cell the right way up seen from outside."""
    A0, A1 = np.radians(a0), np.radians(a1)
    grid = [[surf.at(A1 + (A0 - A1) * (iu / nu), y0 + (y1 - y0) * (iv / nv), lift) for iu in range(nu + 1)]
            for iv in range(nv + 1)]
    col = np.asarray(col, float)
    for iv in range(nv):
        for iu in range(nu):
            corners = [(iv, iu), (iv, iu + 1), (iv + 1, iu + 1), (iv + 1, iu)]
            ps = [grid[a][b][0] for a, b in corners]
            ns = [grid[a][b][1] for a, b in corners]
            uvs = [PA.uv(cell, b / nu, a / nv) for a, b in corners]
            mesh.quad(ps, ns, [col] * 4, uvs)


def shine(mesh: Mesh, surf: Surface, a_c: float, y_c: float, half_a: float, half_y: float, tilt: float = -30.0,
          lift: float = LIFT) -> None:
    """The glass's highlight round angle a_c (degrees), height y_c: a slim
    oval (half_a degrees across, half_y studs high) and a small dot below it."""
    oval(mesh, surf, a_c, y_c, half_a * 0.5, half_y * 1.3, tilt, lift)
    oval(mesh, surf, a_c + half_a * 0.25, y_c - half_y * 2.1, half_a * 0.22, half_y * 0.3, tilt, lift)


def oval(mesh: Mesh, surf: Surface, a_c: float, y_c: float, half_a: float, half_y: float, tilt: float,
         lift: float) -> None:
    rings, around = 2, 18
    t = np.radians(tilt)

    def point(s, k):
        th = 2 * np.pi * k / around
        x, y = s * np.cos(th), s * np.sin(th)
        xr, yr = x * np.cos(t) - y * np.sin(t), x * np.sin(t) + y * np.cos(t)
        return surf.at(np.radians(a_c + xr * half_a), y_c + yr * half_y, lift)

    uvw = PA.uv("white", 0.5, 0.5)
    for r in range(rings):
        s0, s1 = r / rings, (r + 1) / rings
        for k in range(around):
            p00, p01 = point(s0, k), point(s0, k + 1)
            p10, p11 = point(s1, k), point(s1, k + 1)
            if r == 0:
                mesh.tri([p00[0], p10[0], p11[0]], [p00[1], p10[1], p11[1]], [WHITE] * 3, [uvw] * 3)
            else:
                mesh.quad([p00[0], p10[0], p11[0], p01[0]], [p00[1], p10[1], p11[1], p01[1]], [WHITE] * 4, [uvw] * 4)


# ------------------------------------------------------------------ flat-faced pieces (the kit)

_CELL = ["gold"]
DENSITY = 1.1  # cells per stud on flat faces


def _skin(w: np.ndarray, cols: np.ndarray, seed: int):
    """kit.SKIN: lays the current cell flat across each face, at a place of
    its own in the cell (so neighbouring faces differ)."""
    n = np.zeros(3)
    for i in range(len(w)):
        n += np.cross(w[i], w[(i + 1) % len(w)])
    n /= max(np.linalg.norm(n), 1e-12)
    ref = np.array([0.0, 1.0, 0.0]) if abs(n[1]) < 0.9 else np.array([0.0, 0.0, 1.0])
    e1 = np.cross(ref, n)
    e1 /= max(np.linalg.norm(e1), 1e-12)
    e2 = np.cross(n, e1)
    q = np.column_stack([(w - w[0]) @ e1, (w - w[0]) @ e2]) * DENSITY
    lo = q.min(0)
    ext = q.max(0) - lo
    s = min(1.0, 0.92 / max(ext.max(), 1e-9))
    q = (q - lo) * s
    room = np.maximum(0.96 - ext * s, 0.0)
    rng = np.random.default_rng(abs(seed + int(1000 * (n[0] * 3 + n[1] * 5 + n[2] * 7))) % (2 ** 32))
    off = 0.02 + rng.uniform(0, 1, 2) * room
    return [(w, PA.uv(_CELL[0], q[:, 0] + off[0], q[:, 1] + off[1]), cols)]


@contextlib.contextmanager
def wearing(cell: str):
    before, prev = kit.SKIN, _CELL[0]
    kit.SKIN, _CELL[0] = _skin, cell
    try:
        yield
    finally:
        kit.SKIN, _CELL[0] = before, prev


def flat(mesh: Mesh, cell: str, build) -> None:
    """Builds kit pieces (`build(part)`) in `cell`, flat shaded, into mesh."""
    part = Part("piece")
    with wearing(cell):
        build(part)
    pts, cols = part.arrays()
    uv = part.uvs()
    nrm = kit.normals(pts)
    for i in range(len(pts)):
        mesh.tri(pts[i], [nrm[i]] * 3, cols[i], uv[i])


# ------------------------------------------------------------------ building blocks


class Potion:
    def __init__(self, kind: str):
        self.kind = kind
        self.colour = kind_colour(kind)
        self.body, self.glass, self.shine = Mesh(), Mesh(), Mesh()
        self.glass_tint = GLASS_TINT
        self.liquid: np.ndarray | None = None  # the liquid's colour, if not the kind's

    def tinted_glass(self, k: float) -> "Potion":
        self.glass_tint = GLASS_TINT * (1 - k) + self.colour * k
        return self

    def meshes(self) -> dict[str, np.ndarray]:
        return {"Body": self.body.records(), "Glass": self.glass.records(), "Shine": self.shine.records()}


def heights(prof) -> np.ndarray:
    return np.asarray(prof, float)[:, 1]


def greys(ys, lo: float, hi: float, bottom: float, top: float) -> np.ndarray:
    t = np.clip((np.asarray(ys, float) - lo) / max(hi - lo, 1e-9), 0, 1)
    return (bottom + (top - bottom) * t)[:, None]


def vessel(pt: Potion, outer, fill: float, shape=None, seg: int = 26, m=None, crease: bool = False,
           liquid_seg: int | None = None) -> Surface:
    """The glass swept by `outer` ((radius, y) from the foot to the neck's
    top) and the liquid inside it up to height `fill`. Returns the glass's
    outer surface, for labels and shine."""
    m = np.eye(4) if m is None else m
    outer = np.asarray(outer, float)
    inner = outer.copy()
    inner[:, 0] -= GLASS_T
    inner[0, 1] += GLASS_T
    ys = heights(outer)
    tint = pt.glass_tint
    # the inner wall first: a see-through part's triangles are drawn in order
    cap(pt.glass, inner[0, 1], inner[0, 0], "glass", tint * 0.84, up=True, shape=shape, seg=seg, m=m)
    revolve(pt.glass, inner, "glass", tint * greys(heights(inner), ys[0], ys[-1], 0.88, 0.96), seg=seg, shape=shape,
            m=m, flip=True, crease=crease)
    cap(pt.glass, outer[0, 1], outer[0, 0], "glass", tint * 0.9, up=False, shape=shape, seg=seg, m=m)
    revolve(pt.glass, outer, "glass", tint * greys(ys, ys[0], ys[-1], 0.92, 1.0), seg=seg, shape=shape, m=m,
            crease=crease)
    # the liquid: the inside a little smaller, cut off at `fill`
    liq = inner.copy()
    liq[:, 0] -= 0.012
    liq[0, 1] += 0.006
    rows = [tuple(r) for r in liq if r[1] < fill]
    if rows and fill < liq[-1, 1]:
        rows.append((float(np.interp(fill, liq[:, 1], liq[:, 0])), fill))
    liq = np.array(rows)
    base = pt.liquid if pt.liquid is not None else pt.colour
    rich = np.clip(base.mean() + (base - base.mean()) * 1.3, 0, 1)
    lc = rich * greys(heights(liq), liq[0, 1], fill, 0.7, 1.0)
    lseg = liquid_seg or seg
    cap(pt.body, liq[0, 1], liq[0, 0], "liquid", rich * 0.68, up=False, shape=shape, seg=lseg, m=m)
    revolve(pt.body, liq, "liquid", lc, seg=lseg, shape=shape, m=m, crease=crease)
    cap(pt.body, fill, liq[-1, 0], "liquid", np.clip(lighten(rich, 0.18), 0, 1), up=True, shape=shape,
        seg=lseg, m=m)
    return Surface(outer, shape, m)


def lip(pt: Potion, r: float, y: float, m=None, seg: int = 22, cell: str = "glass", col=None) -> None:
    """A rolled rim round the neck's top: glass (see-through with the rest
    of the glass) or, given another cell, a metal one (opaque)."""
    col = pt.glass_tint if col is None else col
    prof = [(r - 0.005, y - 0.04), (r + 0.045, y - 0.025), (r + 0.07, y + 0.02), (r + 0.055, y + 0.085),
            (r + 0.01, y + 0.11), (r - 0.03, y + 0.11)]
    revolve(pt.glass if cell == "glass" else pt.body, prof, cell, [shade(col, 0.9), col, lighten(col, 0.4), lighten(col, 0.2), col, shade(col, 0.92)],
            seg=seg, m=m)


def cork(pt: Potion, r: float, y0: float, top: float, m=None, seg: int = 16) -> None:
    """A cork from inside the neck (y0) to `top`, a little wider at the top."""
    prof = [(r, y0), (r + 0.008, y0 + (top - y0) * 0.45), (r + 0.035, top - 0.06), (r + 0.022, top - 0.012),
            (r - 0.015, top)]
    cols = [shade(NATURAL, 0.82), NATURAL, NATURAL, lighten(NATURAL, 0.6), lighten(NATURAL, 0.6)]
    revolve(pt.body, prof, "cork", cols, seg=seg, m=m)
    cap(pt.body, top, r - 0.015, "cork", lighten(NATURAL, 0.5), up=True, seg=seg, m=m)


def twine(pt: Potion, r: float, y: float, m=None, knot_at: float = 40.0, ends: bool = True) -> np.ndarray:
    """Twine wound twice round a neck of radius r at height y, knotted at
    angle `knot_at` (degrees); returns the knot's place (local)."""
    for dy, k in ((0.0, 1.0), (-0.065, 0.9)):
        ring(pt.body, y + dy, r + 0.02, 0.028, "twine", shade(NATURAL, k), seg=18, around=6, m=m)
    a = np.radians(knot_at)
    knot = np.array([(r + 0.05) * np.cos(a), y - 0.035, (r + 0.05) * np.sin(a)])
    mm = np.eye(4) if m is None else m

    def build(part):
        kit.block(part, mm @ T(*knot) @ Ry(90 - knot_at) @ Rz(20), (0.09, 0.08, 0.08), NATURAL, c=0.025)
        if ends:
            for ang, length in ((-18.0, 0.28), (14.0, 0.22)):
                out = np.array([np.cos(a), 0.0, np.sin(a)])
                end = knot + np.array([np.sin(np.radians(ang)) * length * 0.5, -length, 0.0]) + out * 0.05
                kit.beam(part, apply(mm, [knot])[0], apply(mm, [end])[0], 0.038, 0.038, shade(NATURAL, 0.95), c=0.012)

    flat(pt.body, "twine", build)
    return knot


def medal(pt: Potion, centre, normal, radius: float, cell: str, thick: float = 0.05, rim: str = "gold",
          rim_col=NATURAL, seg: int = 22) -> None:
    """A round medal standing out of a surface at `centre` (world), its face
    toward `normal`, painted with label cell `cell` the right way up."""
    nrm = np.asarray(normal, float)
    nrm /= np.linalg.norm(nrm)
    right = np.cross([0.0, 1.0, 0.0], nrm)
    if np.linalg.norm(right) < 1e-6:
        right = np.array([1.0, 0.0, 0.0])
    right /= np.linalg.norm(right)
    up = np.cross(nrm, right)
    back = np.asarray(centre, float) - nrm * 0.02
    face = np.asarray(centre, float) + nrm * thick
    rim_col = np.asarray(rim_col, float)
    for j in range(seg):
        a0, a1 = 2 * np.pi * j / seg, 2 * np.pi * (j + 1) / seg
        d0 = right * np.cos(a0) + up * np.sin(a0)
        d1 = right * np.cos(a1) + up * np.sin(a1)
        # the face
        pts = [face, face + d0 * radius * 0.9, face + d1 * radius * 0.9]
        uvs = [PA.uv(cell, 0.5, 0.5), PA.uv(cell, 0.5 + 0.45 * np.cos(a0), 0.5 + 0.45 * np.sin(a0)),
               PA.uv(cell, 0.5 + 0.45 * np.cos(a1), 0.5 + 0.45 * np.sin(a1))]
        pt.body.tri(pts, [nrm] * 3, [WHITE] * 3, uvs)
        # a bevelled rim and its side
        ring_pts = [
            (back + d0 * radius, back + d1 * radius, face - nrm * thick * 0.35 + d1 * radius,
             face - nrm * thick * 0.35 + d0 * radius, d0, d1, 0.0),
            (face - nrm * thick * 0.35 + d0 * radius, face - nrm * thick * 0.35 + d1 * radius, face + d1 * radius * 0.9,
             face + d0 * radius * 0.9, None, None, 0.6),
        ]
        for p0, p1, p2, p3, s0, s1, k in ring_pts:
            if s0 is None:
                n0 = n1 = nrm * 0.7 + (d0 + d1) * 0.25
            else:
                n0, n1 = s0, s1
            u0, u1 = j / seg, (j + 1) / seg
            pt.body.quad([p0, p1, p2, p3], [n0, n1, n1, n0], [lighten(rim_col, k)] * 4,
                         [PA.uv(rim, u0, 0.1), PA.uv(rim, u1, 0.1), PA.uv(rim, u1, 0.3), PA.uv(rim, u0, 0.3)])


def bulb_profile(R: float, a0: float, a1: float, n: int, cy: float) -> list[tuple[float, float]]:
    a = np.radians(np.linspace(a0, a1, n))
    return [(float(R * np.cos(t)), float(cy + R * np.sin(t))) for t in a]


def round_flask(pt: Potion, R: float, neck_r: float, neck_top: float, fill_above: float, foot_a: float = -62.0,
                m=None, base_y: float = 0.0, seg: int = 26) -> tuple[Surface, float, float]:
    """A round-bottomed flask whose bulb (radius R) is cut flat at foot_a
    to stand at base_y; its neck (radius neck_r) runs up to neck_top.
    Filled to fill_above over the bulb's middle. Returns its surface and
    the bulb's middle height and shoulder height."""
    cy = base_y - R * np.sin(np.radians(foot_a))
    shoulder = float(np.degrees(np.arccos(min(neck_r / R, 0.999))))
    outer = bulb_profile(R, foot_a, shoulder, 16, cy) + [(neck_r, neck_top)]
    surf = vessel(pt, outer, cy + fill_above, m=m, seg=seg)
    return surf, cy, cy + R * np.sin(np.radians(shoulder))


# ------------------------------------------------------------------ the kinds


def luck() -> Potion:
    pt = Potion("luck")
    R, neck_r, top = 0.7, 0.26, 1.62
    surf, cy, _ = round_flask(pt, R, neck_r, top, 0.22)
    patch(pt.body, surf, "luck", 90 - 21, 90 + 21, cy - 0.32, cy + 0.2, nu=10, nv=8)
    shine(pt.shine, surf, 128, cy + 0.3, 14, 0.1)
    lip(pt, neck_r, top)
    cork(pt, neck_r - 0.03, top - 0.12, top + 0.42)
    knot = twine(pt, neck_r, top - 0.1, knot_at=55)
    # a sprig of clover tucked into the knot
    green = np.array([0.42, 0.78, 0.36])

    def sprig(part):
        base = T(*(knot + np.array([0.02, 0.04, 0.05]))) @ Ry(-35) @ Rx(-20)
        kit.beam(part, apply(base, [[0, 0, 0]])[0], apply(base, [[0.02, 0.2, 0.02]])[0], 0.025, 0.025,
                 shade(green, 0.8), c=0.008)
        head = base @ T(0.02, 0.22, 0.02) @ Rx(-60)
        for k in range(4):
            leaf = head @ Ry(45 + 90 * k)
            for side in (-1, 1):
                kit.prism(part, leaf @ T(side * 0.026, 0, 0.05) @ Rx(90),
                          [(0.04 * np.cos(t), 0.04 * np.sin(t)) for t in np.linspace(0, 2 * np.pi, 9)[:-1]],
                          0.018, green, c=0.006)
            kit.prism(part, leaf @ T(0, 0, 0.03) @ Rx(90), [(0.0, -0.03), (0.05, 0.02), (-0.05, 0.02)], 0.016,
                      green, c=0.004)

    flat(pt.body, "pale", sprig)
    return pt


def power() -> Potion:
    pt = Potion("power")
    outer = [(0.52, 0.0), (0.6, 0.035), (0.645, 0.11), (0.655, 0.25), (0.655, 0.95), (0.63, 1.07), (0.54, 1.18),
             (0.4, 1.26), (0.31, 1.31), (0.3, 1.36), (0.3, 1.5)]
    surf = vessel(pt, outer, 1.1)
    # two iron bands with rivets
    for y0, y1 in ((0.15, 0.3), (0.86, 1.0)):
        band = [(0.66, y0), (0.69, y0 + 0.012), (0.695, y0 + 0.03), (0.695, y1 - 0.03), (0.69, y1 - 0.012), (0.66, y1)]
        revolve(pt.body, band, "iron", [NATURAL, lighten(NATURAL, 0.5), NATURAL, NATURAL, lighten(NATURAL, 0.5),
                                        NATURAL], seg=28)
        for k in range(8):
            a = np.radians(22.5 + 45 * k)
            c = np.array([0.7 * np.cos(a), (y0 + y1) / 2, 0.7 * np.sin(a)])
            stud = [(0.0, 0.0), (0.03, 0.0), (0.028, 0.012), (0.016, 0.022), (0.0, 0.026)]
            out = np.array([np.cos(a), 0.0, np.sin(a)])
            revolve(pt.body, stud, "iron", lighten(NATURAL, 0.2), seg=8, m=T(*c) @ _y_to(out))
    patch(pt.body, surf, "power", 90 - 19, 90 + 19, 0.38, 0.8, nu=8, nv=6)
    shine(pt.shine, surf, 125, 0.75, 11, 0.16, tilt=0)
    # an iron cap with a ring on top
    capp = [(0.27, 1.38), (0.36, 1.4), (0.38, 1.44), (0.38, 1.62), (0.36, 1.67), (0.3, 1.7), (0.0, 1.71)]
    revolve(pt.body, capp, "iron", [shade(NATURAL, 0.8), NATURAL, lighten(NATURAL, 0.4), NATURAL, lighten(NATURAL, 0.4),
                                    lighten(NATURAL, 0.2), NATURAL], seg=24)
    ring(pt.body, 0.0, 0.15, 0.04, "iron", lighten(NATURAL, 0.1), seg=18, around=8, m=T(0, 1.86, 0) @ Rx(90))
    return pt


def _y_to(d) -> np.ndarray:
    """A turn taking +Y to d."""
    d = np.asarray(d, float)
    d = d / np.linalg.norm(d)
    y = np.array([0.0, 1.0, 0.0])
    v = np.cross(y, d)
    s, c = np.linalg.norm(v), y @ d
    m = np.eye(4)
    if s < 1e-9:
        if c < 0:
            m[:3, :3] = np.diag([1.0, -1.0, -1.0])
        return m
    vx = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    m[:3, :3] = np.eye(3) + vx + vx @ vx * ((1 - c) / s ** 2)
    return m


def reach() -> Potion:
    """Auto Reach: a wide cone that rises to a neck ringed in brass, and a
    cog (AUTO's clockwork) for a stopper."""
    pt = Potion("reach").tinted_glass(0.1)
    outer = [(0.62, 0.0), (0.7, 0.025), (0.735, 0.08), (0.73, 0.15), (0.63, 0.42), (0.47, 0.78), (0.31, 1.08),
             (0.24, 1.18), (0.2, 1.26), (0.19, 1.34), (0.19, 1.66)]
    surf = vessel(pt, outer, 0.7)
    patch(pt.body, surf, "reach", 90 - 24, 90 + 24, 0.2, 0.62, nu=10, nv=8)
    shine(pt.shine, surf, 130, 0.74, 10, 0.17, tilt=18)
    lip(pt, 0.19, 1.66)
    # brass rings climbing the neck
    for y in (1.34, 1.5):
        ring(pt.body, y, 0.208, 0.032, "gold", NATURAL, seg=18, around=8)
    cork(pt, 0.16, 1.54, 1.86)
    # a brass cog standing on the cork, its face to the front
    r_body, r_tip, teeth = 0.22, 0.3, 10
    centre = T(0, 1.86 + r_body - 0.03, 0)

    def cog(part):
        disc = [(r_body * np.cos(t), r_body * np.sin(t)) for t in np.linspace(0, 2 * np.pi, 21)[:-1]]
        kit.prism(part, centre, disc, 0.08, NATURAL, c=0.016)
        for k in range(teeth):
            a = 360.0 * k / teeth
            tooth = [(r_body - 0.02, -0.05), (r_tip, -0.034), (r_tip, 0.034), (r_body - 0.02, 0.05)]
            kit.prism(part, centre @ Rz(a), tooth, 0.07, shade(NATURAL, 0.94), c=0.012)
        hub = [(0.07 * np.cos(t), 0.07 * np.sin(t)) for t in np.linspace(0, 2 * np.pi, 13)[:-1]]
        kit.prism(part, centre, hub, 0.11, lighten(NATURAL, 0.25), c=0.015)

    flat(pt.body, "gold", cog)
    return pt


def midas() -> Potion:
    pt = Potion("midas")
    # a gold foot
    foot = [(0.0, 0.0), (0.44, 0.0), (0.46, 0.03), (0.44, 0.07), (0.32, 0.11), (0.23, 0.16), (0.2, 0.22)]
    revolve(pt.body, foot, "gold", [NATURAL, NATURAL, lighten(NATURAL, 0.5), NATURAL, NATURAL, lighten(NATURAL, 0.3),
                                    NATURAL], seg=26)
    outer = [(0.2, 0.2), (0.34, 0.25), (0.5, 0.36), (0.6, 0.52), (0.625, 0.68), (0.6, 0.86), (0.5, 1.04),
             (0.36, 1.2), (0.22, 1.33), (0.15, 1.42), (0.13, 1.5), (0.13, 1.6)]
    surf = vessel(pt, outer, 1.02)
    shine(pt.shine, surf, 128, 0.9, 12, 0.12, tilt=-20)
    # a gold coin on its front
    c, n = surf.at(np.radians(90), 0.66, 0.0)
    medal(pt, c, n + np.array([0, 0.05, 0]), 0.27, "midas", thick=0.06)
    # a gold band at the neck, a domed gold cap and a knob
    band = [(0.14, 1.4), (0.19, 1.41), (0.2, 1.45), (0.19, 1.49), (0.14, 1.5)]
    revolve(pt.body, band, "gold", [NATURAL, lighten(NATURAL, 0.4), NATURAL, lighten(NATURAL, 0.2), NATURAL], seg=20)
    dome = [(0.11, 1.52), (0.17, 1.55), (0.185, 1.62), (0.16, 1.7), (0.1, 1.76), (0.04, 1.79)]
    revolve(pt.body, dome, "gold", [shade(NATURAL, 0.85), NATURAL, lighten(NATURAL, 0.3), NATURAL, lighten(NATURAL, 0.2),
                                    NATURAL], seg=20)
    t = np.linspace(-np.pi / 2, np.pi / 2, 8)
    revolve(pt.body, [(0.07 * np.cos(a) if i else 0.0, 1.86 + 0.07 * np.sin(a)) for i, a in enumerate(t)], "gold",
            lighten(NATURAL, 0.2), seg=14)
    return pt


def haste() -> Potion:
    pt = Potion("haste")
    # a wooden stand
    stand = [(0.0, 0.0), (0.46, 0.0), (0.49, 0.03), (0.49, 0.1), (0.46, 0.14), (0.3, 0.16), (0.0, 0.16)]
    revolve(pt.body, stand, "wood", [NATURAL, NATURAL, lighten(NATURAL, 0.4), NATURAL, lighten(NATURAL, 0.4),
                                     NATURAL, NATURAL], seg=26)
    outer = [(0.06, 0.2), (0.15, 0.23), (0.215, 0.3), (0.245, 0.4), (0.25, 0.5), (0.25, 1.72), (0.22, 1.78),
             (0.21, 1.86)]
    surf = vessel(pt, outer, 1.5, seg=22)
    patch(pt.body, surf, "haste", 90 - 38, 90 + 38, 0.95, 1.29, nu=8, nv=4)
    shine(pt.shine, surf, 128, 1.2, 9, 0.3, tilt=0)
    lip(pt, 0.21, 1.86)
    # a brass ring holding it, on three swept fins
    ring(pt.body, 0.62, 0.275, 0.035, "gold", NATURAL, seg=22)
    fin_col = np.clip(pt.colour * 0.9 + 0.08, 0, 1)

    def fins(part):
        for k in range(3):
            m = Ry(-(30 + 120 * k))
            poly = [(0.24, 0.16), (0.56, 0.16), (0.44, 0.34), (0.28, 0.64)]
            kit.prism(part, m @ Rx(0), [(x, y) for x, y in poly], 0.05, fin_col, c=0.015)

    flat(pt.body, "pale", fins)
    # an arrowhead stopper
    tip = [(0.18, 1.78), (0.185, 1.9), (0.29, 1.93), (0.3, 1.96), (0.0, 2.3)]
    revolve(pt.body, tip, "gold", [shade(NATURAL, 0.8), NATURAL, lighten(NATURAL, 0.4), NATURAL, lighten(NATURAL, 0.3)],
            shape=("ngon", 4, 45.0), crease=True)
    return pt


def twin() -> Potion:
    pt = Potion("twin")
    R, neck_r, top = 0.44, 0.12, 1.36
    surfs = []
    for side in (-1, 1):
        m = T(side * 0.37, 0, 0) @ Rz(-side * 7)
        surf, cy, _ = round_flask(pt, R, neck_r, top, 0.12, foot_a=-58, m=m, seg=22)
        surfs.append((surf, cy, m))
        shine(pt.shine, surf, 128, cy + 0.2, 13, 0.08, tilt=-25)
        lip(pt, neck_r, top, m=m, seg=16)
        cork(pt, neck_r - 0.025, top - 0.1, top + 0.3, m=m, seg=12)
        ring(pt.body, top - 0.1, neck_r + 0.02, 0.026, "twine", NATURAL, seg=14, around=6, m=m)
    # a twine bridge tying the necks, and a tag hanging from it
    left = apply(surfs[0][2], [[0.0, top - 0.1, 0.0]])[0]
    right = apply(surfs[1][2], [[0.0, top - 0.1, 0.0]])[0]

    def bridge(part):
        kit.beam(part, left + [0.1, 0, 0.0], right - [0.1, 0, 0.0], 0.05, 0.05, NATURAL, c=0.015)
        mid = (left + right) / 2
        kit.beam(part, mid + [0, -0.02, 0.04], mid + [0, -0.22, 0.18], 0.03, 0.03, shade(NATURAL, 0.92), c=0.01)

    flat(pt.body, "twine", bridge)
    mid = (left + right) / 2 + np.array([0.0, -0.46, 0.25])
    nrm = np.array([0.0, 0.25, 1.0])
    _tag(pt, mid, nrm, 0.34, 0.34, "twin")
    return pt


def _tag(pt: Potion, centre, normal, w: float, h: float, cell: str, thick: float = 0.025) -> None:
    """A flat tag (a thin card) at `centre`, facing `normal`, its label cell
    on the front."""
    nrm = np.asarray(normal, float)
    nrm /= np.linalg.norm(nrm)
    right = np.cross([0.0, 1.0, 0.0], nrm)
    right /= np.linalg.norm(right)
    up = np.cross(nrm, right)
    c = np.asarray(centre, float)
    f = c + nrm * thick / 2
    corners = [f - right * w / 2 - up * h / 2, f + right * w / 2 - up * h / 2, f + right * w / 2 + up * h / 2,
               f - right * w / 2 + up * h / 2]
    pt.body.quad(corners, [nrm] * 4, [WHITE] * 4,
                 [PA.uv(cell, 0, 0), PA.uv(cell, 1, 0), PA.uv(cell, 1, 1), PA.uv(cell, 0, 1)])
    b = c - nrm * thick / 2
    back = [b - right * w / 2 - up * h / 2, b - right * w / 2 + up * h / 2, b + right * w / 2 + up * h / 2,
            b + right * w / 2 - up * h / 2]
    pt.body.quad(back, [-nrm] * 4, [NATURAL * 0.9] * 4, [PA.uv("parchment", u, v) for u, v in ((0.1, 0.1), (0.1, 0.5),
                                                                                                (0.5, 0.5), (0.5, 0.1))])
    for i in range(4):
        a, bb = corners[i], corners[(i + 1) % 4]
        a2, b2 = a - nrm * thick, bb - nrm * thick
        side = (a + bb) / 2 - c
        side -= nrm * (side @ nrm)
        side /= max(np.linalg.norm(side), 1e-9)
        pt.body.quad([a, bb, b2, a2], [side] * 4, [NATURAL * 0.85] * 4,
                     [PA.uv("parchment", 0.2, 0.2), PA.uv("parchment", 0.3, 0.2), PA.uv("parchment", 0.3, 0.22),
                      PA.uv("parchment", 0.2, 0.22)])


def sledge() -> Potion:
    pt = Potion("sledge")
    sq = ("round", 5.0)
    outer = [(0.46, 0.0), (0.53, 0.035), (0.55, 0.11), (0.55, 0.98), (0.51, 1.1), (0.36, 1.2), (0.25, 1.26),
             (0.24, 1.31), (0.24, 1.44)]
    surf = vessel(pt, outer, 1.02, shape=sq, seg=32)
    patch(pt.body, surf, "sledge", 90 - 26, 90 + 26, 0.46, 0.94, nu=8, nv=6, lift=0.02)
    shine(pt.shine, surf, 118, 0.82, 9, 0.12, tilt=0)
    # a leather belt with a brass buckle
    belt = [(0.555, 0.18), (0.575, 0.19), (0.58, 0.21), (0.58, 0.31), (0.575, 0.33), (0.555, 0.34)]
    revolve(pt.body, belt, "leather", [NATURAL, lighten(NATURAL, 0.3), NATURAL, NATURAL, lighten(NATURAL, 0.3),
                                       NATURAL], seg=32, shape=sq)

    def buckle(part):
        f = T(0.0, 0.26, 0.6)
        for x, y, w, h in ((-0.1, 0, 0.04, 0.2), (0.1, 0, 0.04, 0.2), (0, 0.08, 0.24, 0.04), (0, -0.08, 0.24, 0.04)):
            kit.block(part, f @ T(x, y, 0), (w, h, 0.04), NATURAL, c=0.012)
        kit.block(part, f @ T(0.0, 0, 0.0), (0.025, 0.16, 0.05), shade(NATURAL, 0.9), c=0.008)

    flat(pt.body, "gold", buckle)
    # a wooden plug and a sledgehammer head on it
    plug = [(0.21, 1.34), (0.215, 1.48), (0.2, 1.52), (0.0, 1.53)]
    revolve(pt.body, plug, "wood", [shade(NATURAL, 0.85), NATURAL, lighten(NATURAL, 0.3), NATURAL], seg=16)

    def head(part):
        kit.block(part, T(0, 1.68, 0), (0.92, 0.32, 0.34), NATURAL, c=0.05)
        for x in (-0.47, 0.47):
            kit.block(part, T(x, 1.68, 0), (0.04, 0.36, 0.38), shade(NATURAL, 0.9), c=0.015)

    flat(pt.body, "iron", head)
    return pt


def blessing() -> Potion:
    pt = Potion("blessing").tinted_glass(0.12)
    foot = [(0.0, 0.0), (0.38, 0.0), (0.4, 0.03), (0.38, 0.07), (0.27, 0.1), (0.2, 0.13)]
    revolve(pt.body, foot, "gold", [NATURAL, NATURAL, lighten(NATURAL, 0.5), NATURAL, lighten(NATURAL, 0.3), NATURAL],
            seg=24)
    R, neck_r, top = 0.58, 0.16, 1.46
    surf, cy, _ = round_flask(pt, R, neck_r, top, 0.16, foot_a=-66, base_y=0.08)
    shine(pt.shine, surf, 128, cy + 0.28, 12, 0.09, tilt=-30)
    c, n = surf.at(np.radians(90), cy - 0.04, 0.0)
    medal(pt, c, n, 0.22, "blessing", thick=0.05)
    lip(pt, neck_r, top, cell="gold", col=NATURAL)
    # a porcelain stopper and a halo over it
    stop = [(0.14, top - 0.06), (0.15, top + 0.14), (0.2, top + 0.18), (0.19, top + 0.26), (0.11, top + 0.32),
            (0.0, top + 0.34)]
    revolve(pt.body, stop, "pale", [shade(WHITE, 0.85), WHITE, WHITE, WHITE, WHITE, WHITE], seg=20)
    ring(pt.body, 0.0, 0.25, 0.035, "gold", lighten(NATURAL, 0.15), seg=26, m=T(0, top + 0.5, -0.02) @ Rx(-14))
    # wings
    white = np.array([0.98, 0.97, 0.94])

    def wings(part):
        for side in (-1, 1):
            root = T(side * (R - 0.12), cy + 0.08, -0.16) @ Ry(side * 24)
            arm = np.array([0.5, 0.4])
            # feathers hang from the wing's arm, longer toward its tip, fanning
            # from straight down at the shoulder to down-and-out at the tip
            for i, t in enumerate(np.linspace(0.1, 1.0, 7)):
                at = arm * t
                ang = np.radians(-104 + 64 * t)
                length, w = 0.22 + 0.3 * t, 0.17
                d = np.array([np.cos(ang), np.sin(ang)])
                nrm = np.array([-d[1], d[0]])
                tip = [tuple(at + d * (length - w / 2) + (d * np.cos(a) + nrm * np.sin(a)) * w / 2)
                       for a in np.linspace(-np.pi / 2, np.pi / 2, 5)]
                poly = [tuple(at - nrm * w * 0.45)] + tip + [tuple(at + nrm * w * 0.45)]
                poly = [(x * side, y) for x, y in poly]
                kit.prism(part, root @ T(0, 0, -0.012 * (7 - i)), poly, 0.045, shade(white, 0.9 + 0.014 * i),
                          c=0.014)
            # the arm itself, a rounded band over the feathers' roots
            d = arm / np.linalg.norm(arm)
            nrm = np.array([-d[1], d[0]])
            band = ([tuple(arm + (d * np.cos(a) + nrm * np.sin(a)) * 0.085) for a in np.linspace(-np.pi / 2, np.pi / 2, 5)]
                    + [tuple((d * np.cos(a) + nrm * np.sin(a)) * 0.1) for a in np.linspace(np.pi / 2, 1.5 * np.pi, 5)])
            kit.prism(part, root @ T(0, 0, 0.02), [(x * side, y) for x, y in band], 0.07, white, c=0.022)

    flat(pt.body, "pale", wings)
    return pt


def elixir() -> Potion:
    pt = Potion("elixir").tinted_glass(0.12)
    outer = [(0.5, 0.0), (0.6, 0.035), (0.68, 0.14), (0.7, 0.3), (0.67, 0.46), (0.56, 0.62), (0.38, 0.77),
             (0.22, 0.9), (0.14, 1.0), (0.13, 1.08), (0.13, 1.66)]
    surf = vessel(pt, outer, 0.58)
    shine(pt.shine, surf, 128, 0.5, 13, 0.1, tilt=-30)
    c, n = surf.at(np.radians(90), 0.3, 0.0)
    medal(pt, c, n, 0.2, "elixir", thick=0.05)
    for y in (1.06, 1.48):
        ring(pt.body, y, 0.15, 0.03, "gold", NATURAL, seg=18)
    lip(pt, 0.13, 1.66, cell="gold", col=NATURAL)
    stem = [(0.1, 1.6), (0.105, 1.8), (0.06, 1.84), (0.06, 1.92)]
    revolve(pt.body, stem, "gold", [shade(NATURAL, 0.8), NATURAL, lighten(NATURAL, 0.3), NATURAL], seg=14)

    def star(part):
        m = T(0, 2.16, 0)
        outer_r, inner_r = 0.3, 0.13
        pts = [(outer_r * np.cos(np.radians(90 + 72 * k)), outer_r * np.sin(np.radians(90 + 72 * k))) for k in range(5)]
        ins = [(inner_r * np.cos(np.radians(90 + 36 + 72 * k)), inner_r * np.sin(np.radians(90 + 36 + 72 * k)))
               for k in range(5)]
        kit.prism(part, m, ins, 0.12, NATURAL, c=0.025)
        for k in range(5):
            kite = [(0.0, 0.0), ins[k - 1], pts[k], ins[k]]
            kit.prism(part, m, kite, 0.1, NATURAL, c=0.025)

    flat(pt.body, "gold", star)
    return pt


# ------------------------------------------------------------------ the Daily Wheel's own


def disc_points(r: float, k: int = 20) -> list[tuple[float, float]]:
    return [(r * np.cos(t), r * np.sin(t)) for t in np.linspace(0, 2 * np.pi, k + 1)[:-1]]


def cog(part, m, r_body: float, r_tip: float, teeth: int, thick: float, col=NATURAL, turn_by: float = 0.0) -> None:
    """A cog wheel facing m's Z, its hub standing out."""
    kit.prism(part, m, disc_points(r_body), thick, col, c=0.016)
    w = r_tip * 0.17
    for k in range(teeth):
        tooth = [(r_body - 0.02, -w), (r_tip, -w * 0.68), (r_tip, w * 0.68), (r_body - 0.02, w)]
        kit.prism(part, m @ Rz(turn_by + 360.0 * k / teeth), tooth, thick * 0.88, shade(col, 0.94), c=0.012)
    kit.prism(part, m, disc_points(r_body * 0.36, 12), thick * 1.5, lighten(col, 0.25), c=0.015)


def tube(mesh: Mesh, pts, radii, cols, cell: str, around: int = 7) -> None:
    """A smooth round cord through `pts`, `radii` thick and `cols` coloured
    at each of them."""
    pts, radii = np.asarray(pts, float), np.broadcast_to(np.asarray(radii, float), (len(pts),))
    cols = np.broadcast_to(np.asarray(cols, float), (len(pts), 3))
    along = np.array([pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)] for i in range(len(pts))])
    along /= np.maximum(np.linalg.norm(along, axis=1, keepdims=True), 1e-12)
    side = np.cross(along, [0.0, 1.0, 0.0])
    side = np.where(np.linalg.norm(side, axis=1, keepdims=True) < 1e-6, [1.0, 0.0, 0.0], side)
    side /= np.linalg.norm(side, axis=1, keepdims=True)
    up = np.cross(side, along)
    a = np.linspace(0, 2 * np.pi, around + 1)
    n = side[:, None] * np.cos(a)[None, :, None] + up[:, None] * np.sin(a)[None, :, None]
    p = pts[:, None] + n * radii[:, None, None]
    run = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
    v = 0.05 + 0.9 * np.minimum(run / max(run[-1], 1.0), 1.0)
    for i in range(len(pts) - 1):
        for j in range(around):
            k = ((i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j))
            mesh.quad([p[b] for b in k], [n[b] for b in k], [cols[b[0]] for b in k],
                      [PA.uv(cell, 0.3 + 0.3 * b[1] / around, v[b[0]]) for b in k])
    for end in (0, -1):
        for j in range(around):
            out = along[end] * (1 if end else -1)
            mesh.tri([pts[end], p[end, j], p[end, j + 1]], [out] * 3, [cols[end]] * 3, [PA.uv(cell, 0.4, 0.4)] * 3)


def coin(pt: Potion, m, r: float = 0.2, thick: float = 0.06, col=NATURAL) -> None:
    """A gold coin lying on m's ground, its rim raised."""
    prof = [(0.0, 0.0), (r - 0.012, 0.0), (r, 0.012), (r, thick - 0.012), (r - 0.012, thick), (r * 0.8, thick),
            (r * 0.76, thick - 0.014), (0.0, thick - 0.014)]
    revolve(pt.body, prof, "gold", [shade(col, 0.85), shade(col, 0.9), col, col, lighten(col, 0.5), lighten(col, 0.3),
                                    shade(col, 0.88), col], seg=20, m=m)


def clockwork() -> Potion:
    """AUTO's reach: a drum with clockwork on its front, wound by a key."""
    pt = Potion("clockwork").tinted_glass(0.1)
    outer = [(0.56, 0.0), (0.63, 0.03), (0.66, 0.1), (0.66, 0.94), (0.62, 1.05), (0.5, 1.13), (0.3, 1.18),
             (0.22, 1.22), (0.21, 1.4)]
    surf = vessel(pt, outer, 0.98)
    shine(pt.shine, surf, 138, 0.74, 9, 0.16, tilt=0)
    for y0, y1 in ((0.03, 0.13), (0.95, 1.05)):
        r = 0.67
        band = [(r - 0.02, y0), (r + 0.02, y0 + 0.015), (r + 0.02, y1 - 0.015), (r - 0.05, y1)]
        revolve(pt.body, band, "gold", [NATURAL, lighten(NATURAL, 0.4), lighten(NATURAL, 0.4), NATURAL], seg=28)

    def works(part):
        # the big cog and the small one it turns, meshed
        cog(part, T(-0.12, 0.62, 0.7), 0.24, 0.32, 12, 0.08)
        cog(part, T(0.3, 0.36, 0.7), 0.13, 0.2, 8, 0.08, shade(NATURAL, 0.9), turn_by=10)
        # the winding key: a stem and two rings for the fingers
        kit.prism(part, T(0, 1.62, 0), [(-0.045, -0.24), (0.045, -0.24), (0.045, 0.2), (-0.045, 0.2)], 0.09, NATURAL,
                  c=0.016)

    flat(pt.body, "gold", works)
    lip(pt, 0.21, 1.36, cell="gold", col=NATURAL)
    for side in (-1, 1):
        ring(pt.body, 0.0, 0.17, 0.05, "gold", lighten(NATURAL, 0.15), seg=20, around=8,
             m=T(side * 0.2, 1.9, 0) @ Rx(90))
    return pt


def treasure() -> Potion:
    pt = Potion("treasure")
    pt.liquid = np.array([0.78, 0.15, 0.22])
    R, neck_r, top = 0.62, 0.26, 1.34
    surf, cy, _ = round_flask(pt, R, neck_r, top, 0.2, foot_a=-60)
    shine(pt.shine, surf, 128, cy + 0.26, 13, 0.1)
    # a gold collar, and a stack of coins for a stopper
    collar = [(neck_r, top - 0.18), (neck_r + 0.05, top - 0.17), (neck_r + 0.06, top - 0.1), (neck_r + 0.05, top - 0.03),
              (neck_r, top - 0.02)]
    revolve(pt.body, collar, "gold", [NATURAL, lighten(NATURAL, 0.4), NATURAL, lighten(NATURAL, 0.3), NATURAL], seg=22)
    for i, (x, z) in enumerate(((0.0, 0.0), (0.035, 0.02), (-0.03, -0.01), (0.02, 0.03), (-0.01, 0.0))):
        coin(pt, T(x, top - 0.02 + 0.085 * i, z) @ Ry(37 * i), 0.29, 0.085, shade(NATURAL, 0.94 + 0.02 * (i % 3)))
    # one leaning on its front, more at its foot
    c, n = surf.at(np.radians(90), cy - 0.12, 0.03)
    coin(pt, T(*c) @ _y_to(n + np.array([0, 0.12, 0])), 0.25, 0.07)
    for x, z, y, tilt in ((-0.52, 0.42, 0.0, 0), (-0.44, 0.46, 0.075, 6), (0.52, 0.44, 0.0, 0), (0.16, 0.66, 0.0, 0)):
        coin(pt, T(x, y, z) @ Rz(tilt), 0.2, 0.07)
    return pt


def merchant() -> Potion:
    pt = Potion("merchant")
    sq = ("round", 5.0)
    outer = [(0.44, 0.0), (0.5, 0.03), (0.52, 0.1), (0.52, 0.8), (0.48, 0.91), (0.34, 1.0), (0.22, 1.05), (0.2, 1.1),
             (0.2, 1.24)]
    surf = vessel(pt, outer, 0.82, shape=sq, seg=32)
    shine(pt.shine, surf, 118, 0.62, 9, 0.12, tilt=0)
    lip(pt, 0.2, 1.22)
    cork(pt, 0.17, 1.12, 1.42)
    # a price tag on the front, tied to the neck

    def tag(part):
        m = T(0.0, 0.46, 0.57) @ Rz(-7)
        kit.prism(part, m, [(-0.23, -0.27), (0.23, -0.27), (0.23, 0.17), (0.11, 0.3), (-0.11, 0.3), (-0.23, 0.17)],
                  0.05, NATURAL, c=0.014)

    flat(pt.body, "parchment", tag)
    c = np.array([0.0, 0.4, 0.6])
    coin(pt, T(*c) @ Rx(90) @ T(0, -0.015, 0), 0.15, 0.045)

    def string(part):
        kit.beam(part, np.array([0.03, 0.72, 0.6]), np.array([0.06, 1.1, 0.24]), 0.035, 0.035, NATURAL, c=0.01)

    flat(pt.body, "twine", string)
    ring(pt.body, 1.12, 0.22, 0.03, "twine", NATURAL, seg=18, around=6)
    # the scales: a post on the cork, a beam a little off level, two pans
    tilt = 7.0

    def scales(part):
        kit.prism(part, T(0, 1.72, 0), [(-0.045, -0.32), (0.045, -0.32), (0.032, 0.3), (-0.032, 0.3)], 0.08, NATURAL,
                  c=0.015)
        kit.prism(part, T(0, 1.98, 0) @ Rz(tilt), [(-0.56, -0.025), (0.0, -0.045), (0.56, -0.025), (0.56, 0.025),
                                                    (0.0, 0.055), (-0.56, 0.025)], 0.08, lighten(NATURAL, 0.15), c=0.014)
        for side in (-1, 1):
            end = apply(T(0, 1.98, 0) @ Rz(tilt), [[side * 0.53, 0.0, 0.0]])[0]
            pan = end - np.array([0.0, 0.34, 0.0])
            for dx, dz in ((-0.17, 0.0), (0.17, 0.0), (0.0, 0.17)):
                kit.beam(part, end, pan + np.array([dx, 0.0, dz]), 0.026, 0.026, shade(NATURAL, 0.92), c=0.007)

    flat(pt.body, "gold", scales)
    for side in (-1, 1):
        end = apply(T(0, 1.98, 0) @ Rz(tilt), [[side * 0.53, 0.0, 0.0]])[0]
        pan = [(0.0, -0.07), (0.1, -0.055), (0.17, -0.015), (0.2, 0.03), (0.18, 0.03), (0.1, -0.02), (0.0, -0.035)]
        revolve(pt.body, pan, "gold", [shade(NATURAL, 0.85), shade(NATURAL, 0.9), NATURAL, lighten(NATURAL, 0.4),
                                       lighten(NATURAL, 0.4), NATURAL, NATURAL], seg=18,
                m=T(end[0], end[1] - 0.35, end[2]))
    ball = np.linspace(-np.pi / 2, np.pi / 2, 7)
    revolve(pt.body, [(0.07 * np.cos(a) if 0 < i < 6 else 0.0, 2.07 + 0.07 * np.sin(a)) for i, a in enumerate(ball)],
            "gold", lighten(NATURAL, 0.2), seg=12)
    return pt


def mirror() -> Potion:
    pt = Potion("mirror").tinted_glass(0.15)
    foot = [(0.0, 0.0), (0.4, 0.0), (0.42, 0.03), (0.4, 0.07), (0.25, 0.13), (0.17, 0.26)]
    revolve(pt.body, foot, "gold", [NATURAL, NATURAL, lighten(NATURAL, 0.5), NATURAL, lighten(NATURAL, 0.3), NATURAL],
            seg=24)
    R, neck_r, top = 0.58, 0.17, 1.53
    surf, cy, _ = round_flask(pt, R, neck_r, top, 0.2, foot_a=-68, base_y=0.19)
    shine(pt.shine, surf, 142, cy + 0.34, 9, 0.08, tilt=-35)
    # the hand mirror's face: silvered, in a gold frame on the flask's front
    c, _n = surf.at(np.radians(90), cy, 0.0)
    frame = T(c[0], cy, c[2] - 0.06) @ Rx(90)
    face = [(0.0, 0.07), (0.33, 0.07)]
    revolve(pt.body, face, "pale", [np.array([0.93, 0.97, 1.0]), np.array([0.72, 0.8, 0.95])], seg=26, m=frame)
    rim = [(0.32, 0.0), (0.42, 0.0), (0.43, 0.05), (0.4, 0.1), (0.35, 0.11), (0.32, 0.07)]
    revolve(pt.body, rim, "gold", [shade(NATURAL, 0.85), NATURAL, NATURAL, lighten(NATURAL, 0.5), lighten(NATURAL, 0.3),
                                   shade(NATURAL, 0.8)], seg=26, m=frame)
    # the light on it: two soft slanting bars
    white = np.array([1.0, 1.0, 1.0])

    def glints(part):
        for x, w, h in ((-0.1, 0.07, 0.19), (0.02, 0.035, 0.22)):
            kit.prism(part, T(x, cy + 0.02, c[2] + 0.012) @ Rz(-32), [(-w / 2, -h), (w / 2, -h), (w / 2, h), (-w / 2, h)],
                      0.012, white, c=0.004)

    flat(pt.body, "pale", glints)
    # a gold hoop round the flask, edge on, and a pearl stopper
    ring(pt.body, 0.0, R + 0.09, 0.042, "gold", NATURAL, seg=34, around=8, m=T(0, cy, -0.02) @ Rx(90))
    lip(pt, neck_r, top, cell="gold", col=NATURAL)
    t = np.linspace(-np.pi / 2, np.pi / 2, 9)
    pearl = [(0.19 * np.cos(a) if 0 < i < 8 else 0.0, top + 0.24 + 0.19 * np.sin(a)) for i, a in enumerate(t)]
    revolve(pt.body, pearl, "pale", [shade(pt.colour, 0.8 + 0.05 * i) * 0.4 + 0.6 for i in range(9)], seg=18)
    return pt


def hourglass() -> Potion:
    pt = Potion("hourglass")
    sand = pt.colour
    pt.liquid = np.clip(sand * np.array([1.0, 0.88, 0.62]), 0, 1)
    outer = [(0.2, 0.17), (0.36, 0.2), (0.46, 0.3), (0.49, 0.45), (0.45, 0.62), (0.33, 0.8), (0.16, 0.95), (0.075, 1.04),
             (0.16, 1.13), (0.33, 1.28), (0.45, 1.46), (0.49, 1.63), (0.46, 1.78), (0.36, 1.88), (0.2, 1.91)]
    surf = vessel(pt, outer, 0.5, seg=24)
    shine(pt.shine, surf, 128, 1.62, 13, 0.1, tilt=-10)
    rich = np.clip(pt.liquid.mean() + (pt.liquid - pt.liquid.mean()) * 1.3, 0, 1)
    # the heap in the lower bulb, the thread falling, and what's left above
    revolve(pt.body, [(0.4, 0.49), (0.2, 0.62), (0.06, 0.72), (0.0, 0.73)], "liquid",
            [rich, lighten(rich, 0.2), lighten(rich, 0.3), lighten(rich, 0.3)], seg=20)
    revolve(pt.body, [(0.022, 0.7), (0.022, 1.08)], "liquid", lighten(rich, 0.2), seg=8)
    upper = [(0.03, 1.05), (0.1, 1.12), (0.27, 1.27), (0.38, 1.44), (0.41, 1.52), (0.2, 1.47), (0.0, 1.43)]
    revolve(pt.body, upper, "liquid", [shade(rich, 0.8), shade(rich, 0.86), shade(rich, 0.92), rich, lighten(rich, 0.2),
                                       lighten(rich, 0.1), rich], seg=20)
    # wooden ends and the four posts between them
    for y in (0.0, 1.92):
        end = [(0.0, y), (0.6, y), (0.64, y + 0.03), (0.64, y + 0.12), (0.6, y + 0.15), (0.0, y + 0.15)]
        revolve(pt.body, end, "wood", [NATURAL, NATURAL, lighten(NATURAL, 0.4), NATURAL, lighten(NATURAL, 0.4), NATURAL],
                seg=26)
    for k in range(4):
        a = np.radians(45 + 90 * k)
        at = T(0.535 * np.cos(a), 0, 0.535 * np.sin(a))
        post = [(0.05, 0.14), (0.05, 0.2), (0.032, 0.26), (0.032, 0.94), (0.055, 1.0), (0.055, 1.07), (0.032, 1.13),
                (0.032, 1.81), (0.05, 1.87), (0.05, 1.93)]
        revolve(pt.body, post, "gold", NATURAL, seg=10, m=at)
    knob = [(0.0, 2.07), (0.12, 2.07), (0.13, 2.1), (0.07, 2.14), (0.09, 2.2), (0.06, 2.26), (0.0, 2.28)]
    revolve(pt.body, knob, "gold", lighten(NATURAL, 0.15), seg=14)
    return pt


def phoenix() -> Potion:
    pt = Potion("phoenix")
    pt.liquid = np.array([0.96, 0.36, 0.1])
    foot = [(0.0, 0.0), (0.34, 0.0), (0.36, 0.03), (0.34, 0.07), (0.22, 0.11), (0.18, 0.16)]
    revolve(pt.body, foot, "gold", [NATURAL, NATURAL, lighten(NATURAL, 0.5), NATURAL, lighten(NATURAL, 0.3), NATURAL],
            seg=22)
    outer = [(0.2, 0.13), (0.38, 0.2), (0.5, 0.33), (0.54, 0.5), (0.5, 0.7), (0.39, 0.92), (0.26, 1.12), (0.17, 1.27),
             (0.14, 1.36), (0.14, 1.46)]
    surf = vessel(pt, outer, 0.9)
    shine(pt.shine, surf, 128, 0.72, 12, 0.13, tilt=-15)
    lip(pt, 0.14, 1.44, cell="gold", col=NATURAL)
    red, orange, yellow = (np.array(v) for v in ((0.86, 0.24, 0.16), (1.0, 0.52, 0.18), (1.0, 0.83, 0.34)))

    def leaf(length: float, w: float) -> list[tuple[float, float]]:
        side = [(np.sin(np.pi * u ** 0.8) * w / 2, u * length) for u in np.linspace(0.06, 0.94, 7)]
        return [(0.0, 0.0)] + side + [(0.0, length)] + [(-x, y) for x, y in reversed(side)]

    def feathers(part):
        # a fan behind the bottle, the middle ones tallest, each with a
        # lighter eye near its tip
        for i, a in enumerate((-66, -44, -22, 0, 22, 44, 66)):
            length = 1.62 - 0.0062 * abs(a) ** 1.1
            back = -0.36 - 0.03 * (3 - abs(i - 3))
            m = T(0, 0.34, back) @ Rz(-a) @ Rx(-5)
            col = red * (1 - 0.35 * (i % 2)) + orange * 0.35 * (i % 2)
            kit.prism(part, m, leaf(length, 0.38), 0.045, col, c=0.014)
            kit.prism(part, m @ T(0, length * 0.62, 0.03), leaf(length * 0.33, 0.2), 0.03, orange, c=0.009)
            kit.prism(part, m @ T(0, length * 0.7, 0.05), leaf(length * 0.2, 0.1), 0.025, yellow, c=0.007)

    flat(pt.body, "pale", feathers)

    def flame(part):
        # three tongues, the middle one tallest, lighter toward the front
        def tongue(h, w, lean):
            return [(-w * 0.34, 0.0), (w * 0.34, 0.0), (w * 0.5, h * 0.28), (w * 0.34 + lean * 0.4, h * 0.6), (lean, h),
                    (-w * 0.2 + lean * 0.4, h * 0.58), (-w * 0.5, h * 0.28)]
        m = T(0, 1.5, 0)
        kit.prism(part, m @ T(-0.1, 0, -0.03) @ Rz(16), tongue(0.42, 0.24, -0.04), 0.13, red, c=0.03)
        kit.prism(part, m @ T(0.1, 0, -0.03) @ Rz(-16), tongue(0.42, 0.24, 0.04), 0.13, red, c=0.03)
        kit.prism(part, m, tongue(0.66, 0.34, 0.04), 0.17, orange, c=0.035)
        kit.prism(part, m @ T(0, 0.02, 0.07), tongue(0.38, 0.2, 0.02), 0.09, yellow, c=0.025)

    flat(pt.body, "pale", flame)
    return pt


def quicksilver() -> Potion:
    pt = Potion("quicksilver").tinted_glass(0.1)
    pt.liquid = np.array([0.74, 0.79, 0.87])
    # an iron foot, its cup holding a drop of silver
    foot = [(0.0, 0.0), (0.44, 0.0), (0.47, 0.03), (0.45, 0.08), (0.3, 0.13), (0.2, 0.2), (0.18, 0.28)]
    revolve(pt.body, foot, "iron", [NATURAL, NATURAL, lighten(NATURAL, 0.5), NATURAL, NATURAL, lighten(NATURAL, 0.3),
                                    NATURAL], seg=24)
    outer = [(0.14, 0.24), (0.34, 0.29), (0.5, 0.42), (0.575, 0.6), (0.57, 0.78), (0.49, 0.97), (0.36, 1.15), (0.24, 1.31),
             (0.16, 1.45), (0.13, 1.55), (0.13, 1.66)]
    surf = vessel(pt, outer, 1.06)
    shine(pt.shine, surf, 128, 0.88, 13, 0.14, tilt=-18)

    cup = [(0.2, 0.2), (0.37, 0.25), (0.53, 0.38), (0.585, 0.48), (0.6, 0.5), (0.61, 0.53), (0.6, 0.56), (0.575, 0.57)]
    revolve(pt.body, cup, "iron", [shade(NATURAL, 0.85), NATURAL, NATURAL, NATURAL, lighten(NATURAL, 0.3),
                                   lighten(NATURAL, 0.5), lighten(NATURAL, 0.3), NATURAL], seg=26)
    for y in (1.46, 1.58):
        ring(pt.body, y, 0.155, 0.032, "gold", NATURAL, seg=18)
    stem = [(0.1, 1.6), (0.11, 1.74), (0.06, 1.77), (0.0, 1.78)]
    revolve(pt.body, stem, "gold", [shade(NATURAL, 0.8), NATURAL, lighten(NATURAL, 0.3), NATURAL], seg=14)

    def bolt(part):
        # its upper stroke and its lower one, each a convex piece
        m = T(0.02, 2.14, 0)
        kit.prism(part, m, [(-0.05, 0.4), (0.19, 0.4), (0.08, 0.04), (0.02, -0.06), (-0.22, -0.06)], 0.14, NATURAL, c=0.025)
        kit.prism(part, m, [(-0.06, 0.07), (0.23, 0.07), (-0.1, -0.44)], 0.125, NATURAL, c=0.022)

    flat(pt.body, "gold", bolt)
    return pt


def token() -> Potion:
    pt = Potion("token")
    outer = [(0.6, 0.0), (0.7, 0.035), (0.74, 0.12), (0.74, 0.62), (0.7, 0.78), (0.6, 0.9), (0.46, 0.97), (0.43, 1.02),
             (0.43, 1.12)]
    surf = vessel(pt, outer, 0.76, seg=28)
    shine(pt.shine, surf, 146, 0.62, 8, 0.1, tilt=0)
    # a wooden lid with a knob
    lid = [(0.4, 1.04), (0.41, 1.12), (0.5, 1.13), (0.52, 1.17), (0.5, 1.23), (0.3, 1.27), (0.0, 1.28)]
    revolve(pt.body, lid, "wood", [shade(NATURAL, 0.8), NATURAL, NATURAL, lighten(NATURAL, 0.4), NATURAL,
                                   lighten(NATURAL, 0.2), NATURAL], seg=26)
    knob = [(0.0, 1.26), (0.09, 1.27), (0.08, 1.31), (0.13, 1.37), (0.12, 1.44), (0.06, 1.48), (0.0, 1.485)]
    revolve(pt.body, knob, "gold", lighten(NATURAL, 0.1), seg=16)
    ring(pt.body, 0.99, 0.47, 0.035, "twine", NATURAL, seg=26, around=6)
    # three tokens round its front, bronze, gold and silver, each a rim, a
    # face and a raised eight-sided boss
    metals = ((128, "gold", np.array([0.76, 0.58, 0.6]), 0.2), (90, "gold", NATURAL * 1.02, 0.25),
              (52, "pale", np.array([0.8, 0.85, 0.92]), 0.2))
    for a, cell, col, r in metals:
        c, n = surf.at(np.radians(a), 0.42 if r < 0.22 else 0.45, 0.0)
        m = T(*(c - n * 0.02)) @ _y_to(n)
        prof = [(r, 0.0), (r + 0.01, 0.05), (r - 0.02, 0.085), (r * 0.82, 0.085), (r * 0.78, 0.06), (0.0, 0.06)]
        revolve(pt.body, prof, cell, [shade(col, 0.8), col, lighten(col, 0.45), lighten(col, 0.3), shade(col, 0.82),
                                      shade(col, 0.95)], seg=22, m=m)
        boss = [(r * 0.5, 0.055), (r * 0.42, 0.1), (0.0, 0.11)]
        revolve(pt.body, boss, cell, [col, lighten(col, 0.35), lighten(col, 0.2)], shape=("ngon", 8, 22.5), m=m,
                crease=True)
    return pt


def tide() -> Potion:
    pt = Potion("tide")
    outer = [(0.4, 0.0), (0.52, 0.04), (0.61, 0.15), (0.64, 0.32), (0.61, 0.52), (0.5, 0.74), (0.36, 0.92), (0.24, 1.05),
             (0.19, 1.14), (0.18, 1.36)]
    surf = vessel(pt, outer, 0.66)
    shine(pt.shine, surf, 126, 0.6, 12, 0.12, tilt=-22)
    lip(pt, 0.18, 1.34)
    cork(pt, 0.15, 1.24, 1.5)

    # a net of cord round its lower half: two ways of slanting cords
    for way in (-1, 1):
        for k in range(8):
            steps = [(2 * np.pi * k / 8 + way * np.radians(45) * t, 0.05 + 0.5 * t) for t in np.linspace(0, 1, 6)]
            tube(pt.body, [surf.at(a, y, 0.012)[0] for a, y in steps], 0.02, NATURAL, "twine", around=5)
    ring(pt.body, 0.57, 0.615, 0.034, "twine", NATURAL, seg=26, around=6)
    ring(pt.body, 1.13, 0.215, 0.034, "twine", NATURAL, seg=18, around=6)
    # a scallop shell standing on the cork: ribs fanning from its hinge
    light, dark = np.array([1.0, 0.93, 0.86]), np.array([0.98, 0.72, 0.62])

    def shell(part):
        m = T(0, 1.5, 0.0)
        ribs = 7
        for i in range(ribs):
            a = -57 + 114 * i / (ribs - 1)
            length = 0.68 - 0.11 * (abs(a) / 57) ** 2
            col = light * (1 - 0.32 * (i % 2)) + dark * 0.32 * (i % 2)
            w = 0.112
            rib = [(-0.035, 0.0), (0.035, 0.0), (w, length * 0.84), (w * 0.64, length * 0.96), (0.0, length),
                   (-w * 0.64, length * 0.96), (-w, length * 0.84)]
            kit.prism(part, m @ Rz(-a) @ T(0, 0.02, 0.03 * (i % 2) + 0.03 * np.cos(np.radians(a))), rib, 0.12, col,
                      c=0.022)
        for side in (-1, 1):
            kit.prism(part, m, [(side * 0.02, 0.0), (side * 0.2, 0.0), (side * 0.17, 0.13), (side * 0.04, 0.16)],
                      0.09, light, c=0.02)

    flat(pt.body, "pale", shell)
    # and a pearl at its hinge
    t = np.linspace(-np.pi / 2, np.pi / 2, 8)
    revolve(pt.body, [(0.085 * np.cos(a) if 0 < i < 7 else 0.0, 0.085 * np.sin(a)) for i, a in enumerate(t)], "pale",
            WHITE, seg=14, m=T(0, 1.58, 0.13))
    return pt


def comet() -> Potion:
    pt = Potion("comet").tinted_glass(0.15)
    pt.liquid = np.array([0.36, 0.3, 0.86])
    foot = [(0.0, 0.0), (0.38, 0.0), (0.4, 0.03), (0.38, 0.07), (0.24, 0.11), (0.17, 0.17)]
    revolve(pt.body, foot, "gold", [NATURAL, NATURAL, lighten(NATURAL, 0.5), NATURAL, lighten(NATURAL, 0.3), NATURAL],
            seg=22)
    R, neck_r, top = 0.56, 0.15, 1.42
    surf, cy, _ = round_flask(pt, R, neck_r, top, 0.24, foot_a=-70, base_y=0.12)
    shine(pt.shine, surf, 132, cy + 0.3, 11, 0.09, tilt=-30)
    lip(pt, neck_r, top, cell="gold", col=NATURAL)
    # a tilted ring round the globe, the comet riding on it
    tilt = T(0, cy, 0) @ Rz(22) @ Rx(16)
    orbit = R + 0.24
    ring(pt.body, 0.0, orbit, 0.026, "gold", NATURAL, seg=44, around=6, m=tilt)
    pale, gold = np.array([1.0, 0.95, 0.78]), np.array([1.0, 0.8, 0.36])

    def star_shape(part, m, r0, r1, thick, col, points=5):
        ins = [(r1 * np.cos(np.radians(90 + 180 / points + 360 / points * k)),
                r1 * np.sin(np.radians(90 + 180 / points + 360 / points * k))) for k in range(points)]
        kit.prism(part, m, ins, thick, col, c=thick * 0.2)
        for k in range(points):
            tip = (r0 * np.cos(np.radians(90 + 360 / points * k)), r0 * np.sin(np.radians(90 + 360 / points * k)))
            kit.prism(part, m, [(0.0, 0.0), ins[k - 1], tip, ins[k]], thick * 0.85, col, c=thick * 0.2)

    head = np.radians(66)  # where on the ring the star rides (90 is the front)

    def rider(part):
        at = apply(tilt, [[orbit * np.cos(head), 0.0, orbit * np.sin(head)]])[0]
        star_shape(part, T(*at) @ T(0, 0, 0.03) @ Rz(-12), 0.27, 0.12, 0.13, gold)

    flat(pt.body, "pale", rider)
    # its tail: three strands thinning out along the ring behind it
    for lift, reach_, w in ((0.0, 104.0, 0.085), (0.095, 74.0, 0.055), (-0.095, 66.0, 0.055)):
        u = np.linspace(0, 1, 12)
        a = head + np.radians(3 + reach_ * u)
        pts = apply(tilt, np.column_stack([orbit * np.cos(a), lift * (1 - 0.75 * u), orbit * np.sin(a)]))
        fade = (u ** 0.8)[:, None]
        tube(pt.body, pts, np.maximum(w * (1 - u) ** 0.7, 0.012), pale * (1 - fade) + (pt.colour * 0.6 + 0.4) * fade, "pale")

    def finial(part):
        star_shape(part, T(0, top + 0.36, 0), 0.24, 0.085, 0.12, gold, points=4)

    stem = [(0.12, top - 0.02), (0.125, top + 0.12), (0.06, top + 0.16), (0.05, top + 0.24)]
    revolve(pt.body, stem, "gold", [shade(NATURAL, 0.8), NATURAL, lighten(NATURAL, 0.3), NATURAL], seg=14)
    flat(pt.body, "pale", finial)
    return pt


# Config.POTION_KINDS' order
DESIGNS = {
    "luck": luck, "power": power, "reach": reach, "midas": midas, "haste": haste, "twin": twin,
    "sledge": sledge,
    "blessing": blessing, "elixir": elixir,
    "clockwork": clockwork, "treasure": treasure, "merchant": merchant, "mirror": mirror, "hourglass": hourglass,
    "phoenix": phoenix, "quicksilver": quicksilver, "token": token, "tide": tide, "comet": comet,
}


def part_name(kind: str, piece: str) -> str:
    return kind[0].upper() + kind[1:] + piece


def build() -> dict[str, dict[str, np.ndarray]]:
    return {kind: DESIGNS[kind]().meshes() for kind in DESIGNS}


if __name__ == "__main__":
    for kind, meshes in build().items():
        print(kind, {k: len(v) for k, v in meshes.items()})
