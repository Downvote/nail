"""Meshes for the market stall, packs and passes, built from charts.

A chart is one patch of surface with its own flat layout (`uv`, in studs),
so tools/stall/stallbake.py can give every patch its own place on the texture
atlas (no two share texels, so the paint can follow the model: edge wear on
the real edges, shade in the real hollows). Its look comes from its
`look` (a name in tools/stall/stalllook.py) and `params`, painted from where
each texel sits in 3D (`frame` maps the model's space into the chart's
own, so a plank's grain runs along the plank).

Every primitive takes `m`, a 4 x 4 matrix placing it (kit.T, kit.Rx ...
from tools/courtyard/kit.py), and fronts face out: a triangle's corners
run counter-clockwise seen from outside.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

import numpy as np


def apply(m: np.ndarray, pts) -> np.ndarray:
    pts = np.asarray(pts, float)
    flat = pts.reshape(-1, 3)
    out = flat @ m[:3, :3].T + m[:3, 3]
    return out.reshape(pts.shape)


def turn(m: np.ndarray, vecs) -> np.ndarray:
    """Directions through `m` (normals: its rotation only; the kit's
    matrices don't shear, and scale is put right by normalising)."""
    v = np.asarray(vecs, float).reshape(-1, 3) @ m[:3, :3].T
    v /= np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-12)
    return v.reshape(np.asarray(vecs).shape)


@dataclass
class Chart:
    p: np.ndarray  # (N, 3) corners
    n: np.ndarray  # (N, 3) their normals
    uv: np.ndarray  # (N, 2) the flat layout, studs
    tri: np.ndarray  # (M, 3) corner indices, counter-clockwise from outside
    look: str
    params: dict
    frame: np.ndarray  # model space -> the chart's own (4 x 4)
    group: str  # one solid thing: its edges wear, its hollows shade
    wear: float = 1.0  # how much its edges wear (0 none)


@dataclass
class Mesh:
    """One MeshPart's worth of charts."""

    name: str
    transparency: float = 0.0
    charts: list[Chart] = field(default_factory=list)

    def add(self, chart: Chart) -> None:
        self.charts.append(chart)

    def triangles(self) -> int:
        return sum(len(c.tri) for c in self.charts)


class Builder:
    """Adds primitives to a mesh with a current look, group and wear."""

    def __init__(self, mesh: Mesh, look: str = "wood", params: dict | None = None,
                 group: str = "thing", wear: float = 1.0):
        self.mesh = mesh
        self.look = look
        self.params = params or {}
        self.group = group
        self.wear = wear

    def using(self, look: str | None = None, params: dict | None = None, group: str | None = None,
              wear: float | None = None) -> "Builder":
        b = Builder(self.mesh, self.look if look is None else look,
                    dict(self.params if params is None else params),
                    self.group if group is None else group, self.wear if wear is None else wear)
        return b

    def chart(self, m: np.ndarray, p, n, uv, tri, local: np.ndarray | None = None) -> Chart:
        frame = np.linalg.inv(local if local is not None else m)
        c = Chart(np.asarray(p, float), np.asarray(n, float), np.asarray(uv, float),
                  np.asarray(tri, np.int64), self.look, dict(self.params), frame, self.group, self.wear)
        self.mesh.add(c)
        return c

    # ------------------------------------------------------------ flat

    def polygon(self, m: np.ndarray, pts, local: np.ndarray | None = None) -> Chart:
        """A flat polygon (corners counter-clockwise seen from its front),
        3D points in m's space."""
        pts = apply(m, pts)
        nrm = newell(pts)
        tri = earclip(pts, nrm)
        uv = plane_uv(pts, nrm)
        return self.chart(m, pts, np.repeat(nrm[None], len(pts), 0), uv, tri, local if local is not None else m)

    def box(self, m: np.ndarray, size, bevel: float = 0.04, local: np.ndarray | None = None,
            pieces: int = 1) -> None:
        """A box of `size` centred on m's origin with its edges and corners
        cut at `bevel` (flat bevels: each catches the light). `pieces` cuts
        the faces and bevels that run its length along x into that many
        charts, so a long board packs into the atlas."""
        hx, hy, hz = (s / 2 for s in size)
        b = max(0.0, min(bevel, hx * 0.49, hy * 0.49, hz * 0.49))
        loc = local if local is not None else m

        def corner(sx, sy, sz, ax):
            # the corner point on the face whose normal is axis `ax`
            p = [sx * hx, sy * hy, sz * hz]
            for k in range(3):
                if k != ax:
                    p[k] -= [sx, sy, sz][k] * b
            return p

        if b == 0:
            corner = lambda sx, sy, sz, ax: [sx * hx, sy * hy, sz * hz]  # noqa: E731
        faces = []
        for ax in range(3):
            for s in (-1, 1):
                # the face on side s of axis ax, corners counter-clockwise from outside
                u, v = [k for k in range(3) if k != ax]
                quad = []
                for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    sgn = [0, 0, 0]
                    sgn[ax], sgn[u], sgn[v] = s, su, sv
                    quad.append(corner(*sgn, ax))
                if s * _parity(ax, u, v) < 0:
                    quad = quad[::-1]
                faces.append(quad)
        # the bevels are edge all across (`bevel_strip`): wear measured from
        # their two crease lines alone would leave their middles unworn
        strips = self.using(params={**self.params, "bevel_strip": True})

        def put(q, by=self):
            for piece in _split_quad(q, 0, pieces, hx):
                by.polygon(m, piece, loc)

        for q in faces:
            put(q)
        if b == 0:
            return
        # the edges' bevels: between the faces of axes a and c, along axis e
        for e in range(3):
            a, c = [k for k in range(3) if k != e]
            for sa in (-1, 1):
                for sc in (-1, 1):
                    strip = []
                    for se in (-1, 1):
                        sg = [0, 0, 0]
                        sg[e], sg[a], sg[c] = se, sa, sc
                        strip.append((corner(*sg, a), corner(*sg, c)))
                    q = [strip[0][0], strip[1][0], strip[1][1], strip[0][1]]
                    q = _outward(q, [sa if k == a else sc if k == c else 0 for k in range(3)])
                    put(q, strips)
        # the corners' bevels
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    t = [corner(sx, sy, sz, 0), corner(sx, sy, sz, 1), corner(sx, sy, sz, 2)]
                    t = _outward(t, [sx, sy, sz])
                    strips.polygon(m, t, loc)

    # ------------------------------------------------------------ curved

    def grid(self, m: np.ndarray, f, nu: int, nv: int, closed_u: bool = False,
             local: np.ndarray | None = None, flip: bool = False, smooth: bool = True) -> Chart:
        """A surface f(u, v) -> point (u, v in 0..1) in m's space, nu x nv
        quads. Its front is the side of d/du x d/dv (`flip` turns it).
        `closed_u`: u wraps round (the seam's corners are doubled, so the
        layout opens there)."""
        us = np.linspace(0, 1, nu + 1)
        vs = np.linspace(0, 1, nv + 1)
        P = np.array([[f(u, v) for v in vs] for u in us], float)  # (nu+1, nv+1, 3)
        P = apply(m, P)
        if closed_u:
            P[-1] = P[0]
        # normals from the grid's own slopes
        du = np.gradient(P, axis=0)
        dv = np.gradient(P, axis=1)
        if closed_u:
            wrap = np.concatenate([P[-2:-1], P, P[1:2]], axis=0)
            du = (wrap[2:] - wrap[:-2]) / 2
        N = np.cross(du, dv)
        if flip:
            N = -N
        ln = np.linalg.norm(N, axis=2, keepdims=True)
        bad = ln[..., 0] < 1e-12
        N = N / np.maximum(ln, 1e-12)
        if bad.any():
            # a pole (all of a row in one point): its neighbours' normal
            for i, j in zip(*np.nonzero(bad)):
                jj = min(max(j + (1 if j == 0 else -1), 0), nv)
                N[i, j] = N[i, jj]
        # the layout: lengths along u (averaged over v) and along v (over u)
        lu = np.linalg.norm(np.diff(P, axis=0), axis=2).mean(axis=1)
        lv = np.linalg.norm(np.diff(P, axis=1), axis=2).mean(axis=0)
        U = np.concatenate([[0], np.cumsum(lu)])
        V = np.concatenate([[0], np.cumsum(lv)])
        uv = np.stack(np.meshgrid(U, V, indexing="ij"), axis=2)
        idx = np.arange((nu + 1) * (nv + 1)).reshape(nu + 1, nv + 1)
        a, b2, c, d = idx[:-1, :-1], idx[1:, :-1], idx[1:, 1:], idx[:-1, 1:]
        if flip:
            tri = np.concatenate([np.stack([a, c, b2], -1).reshape(-1, 3), np.stack([a, d, c], -1).reshape(-1, 3)])
        else:
            tri = np.concatenate([np.stack([a, b2, c], -1).reshape(-1, 3), np.stack([a, c, d], -1).reshape(-1, 3)])
        p = P.reshape(-1, 3)
        # drop triangles squashed to nothing (at poles)
        e1 = p[tri[:, 1]] - p[tri[:, 0]]
        e2 = p[tri[:, 2]] - p[tri[:, 0]]
        tri = tri[np.linalg.norm(np.cross(e1, e2), axis=1) > 1e-10]
        n = N.reshape(-1, 3)
        if not smooth:
            # each triangle its own corners, lit flat
            pts = p[tri].reshape(-1, 3)
            fn = np.cross(p[tri[:, 1]] - p[tri[:, 0]], p[tri[:, 2]] - p[tri[:, 0]])
            fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
            return self.chart(m, pts, np.repeat(fn, 3, 0), uv.reshape(-1, 2)[tri].reshape(-1, 2),
                              np.arange(len(pts)).reshape(-1, 3), local if local is not None else m)
        return self.chart(m, p, n, uv.reshape(-1, 2), tri, local if local is not None else m)

    def lathe(self, m: np.ndarray, profile, seg: int = 24, cap_bottom: bool = True, cap_top: bool = True,
              sharp=(), arc: tuple[float, float] = (0.0, 360.0), local: np.ndarray | None = None) -> None:
        """Turned round the y axis: `profile` is (radius, height) points from
        the bottom up. The profile is cut into separate sections at the
        indices in `sharp` (a hard edge there); a radius-0 end closes
        itself, else `cap_*` puts a flat disc on it."""
        prof = [(float(r), float(y)) for r, y in profile]
        cuts = sorted(set([0, len(prof) - 1] + [int(s) for s in sharp]))
        a0, a1 = (math.radians(a) for a in arc)
        full = abs(a1 - a0 - 2 * math.pi) < 1e-6
        for i0, i1 in zip(cuts[:-1], cuts[1:]):
            part = prof[i0:i1 + 1]
            seglen = np.concatenate([[0], np.cumsum([math.dist(part[k], part[k + 1]) for k in range(len(part) - 1)])])
            t = seglen / max(seglen[-1], 1e-9)

            def f(u, v, part=part, t=t):
                r = np.interp(v, t, [q[0] for q in part])
                y = np.interp(v, t, [q[1] for q in part])
                a = a0 + (a1 - a0) * u
                return (r * math.sin(a), y, r * math.cos(a))

            # each profile point a row of corners (a straight run in steps)
            nv = max(1, int(seglen[-1] / 0.25))
            if len(part) > 2:
                # keep the profile's own points as rows: sample at them
                vs = list(t)

                def f2(u, v, part=part, vs=vs):
                    k = int(round(v * (len(vs) - 1)))
                    r, y = part[k]
                    a = a0 + (a1 - a0) * u
                    return (r * math.sin(a), y, r * math.cos(a))

                self.grid(m, f2, seg, len(vs) - 1, closed_u=full, local=local)
            else:
                self.grid(m, f, seg, nv, closed_u=full, local=local)
        r0, y0 = prof[0]
        r1, y1 = prof[-1]
        if cap_bottom and r0 > 1e-6:
            self.disc(m @ _ty(y0) @ _rx(180), r0, seg, local=local)
        if cap_top and r1 > 1e-6:
            self.disc(m @ _ty(y1), r1, seg, local=local)

    def disc(self, m: np.ndarray, r: float, seg: int = 24, local: np.ndarray | None = None) -> Chart:
        """A flat disc of radius r facing +y."""
        pts = [(r * math.sin(a), 0.0, r * math.cos(a)) for a in np.linspace(0, 2 * math.pi, seg, endpoint=False)]
        return self.polygon(m, pts, local)

    def tube(self, m: np.ndarray, path, radius, seg: int = 10, cap: bool = True,
             local: np.ndarray | None = None) -> None:
        """A round tube along `path` (points); `radius` a number or one per
        point."""
        path = np.asarray(path, float)
        k = len(path)
        rad = np.broadcast_to(np.asarray(radius, float), (k,))
        tang = np.gradient(path, axis=0)
        tang /= np.maximum(np.linalg.norm(tang, axis=1, keepdims=True), 1e-12)
        # parallel transport a normal along it
        ref = np.array([0.0, 1.0, 0.0]) if abs(tang[0][1]) < 0.9 else np.array([1.0, 0.0, 0.0])
        nrm = np.cross(tang[0], ref)
        nrm /= np.linalg.norm(nrm)
        normals = [nrm]
        for i in range(1, k):
            n = normals[-1] - tang[i] * np.dot(normals[-1], tang[i])
            n /= max(np.linalg.norm(n), 1e-12)
            normals.append(n)
        normals = np.array(normals)
        binorm = np.cross(tang, normals)

        def f(u, v):
            i = v * (k - 1)
            j = int(min(math.floor(i), k - 2))
            t = i - j
            c = path[j] * (1 - t) + path[j + 1] * t
            n = normals[j] * (1 - t) + normals[j + 1] * t
            b = binorm[j] * (1 - t) + binorm[j + 1] * t
            r = rad[j] * (1 - t) + rad[j + 1] * t
            a = 2 * math.pi * u
            return c + r * (math.cos(a) * n + math.sin(a) * b)

        self.grid(m, f, seg, (k - 1) * 2, closed_u=True, local=local)
        if cap:
            for end, sign in ((0, -1), (k - 1, 1)):
                fr = np.eye(4)
                y = tang[end] * sign
                x = normals[end]
                z = np.cross(x, y)
                fr[:3, 0], fr[:3, 1], fr[:3, 2], fr[:3, 3] = x, y, z, path[end]
                self.disc(m @ fr, float(rad[end]), seg, local=local)

    def prism(self, m: np.ndarray, poly, depth: float, bevel: float = 0.0,
              local: np.ndarray | None = None) -> None:
        """A flat shape `poly` (x, y points, counter-clockwise) pushed out
        `depth` along +z from z = 0, its front edge cut at `bevel`."""
        poly = np.asarray(poly, float)
        if _area2(poly) < 0:
            poly = poly[::-1]
        back = [(x, y, 0.0) for x, y in poly]
        front_depth = depth - bevel
        inner = _inset(poly, bevel) if bevel > 0 else poly
        front = [(x, y, depth) for x, y in inner]
        self.polygon(m, front, local)
        self.polygon(m, back[::-1], local)
        n = len(poly)
        for i in range(n):
            j = (i + 1) % n
            a, b = poly[i], poly[j]
            side = [(a[0], a[1], 0.0), (b[0], b[1], 0.0), (b[0], b[1], front_depth), (a[0], a[1], front_depth)]
            self.polygon(m, side, local)
            if bevel > 0:
                ai, bi = inner[i], inner[j]
                cham = [(a[0], a[1], front_depth), (b[0], b[1], front_depth), (bi[0], bi[1], depth), (ai[0], ai[1], depth)]
                self.polygon(m, cham, local)


# ---------------------------------------------------------------- helpers


def _parity(ax: int, u: int, v: int) -> int:
    """+1 when (u, v, ax) is a right-handed order of the axes."""
    return 1 if (u, v, ax) in ((0, 1, 2), (1, 2, 0), (2, 0, 1)) else -1


def _outward(pts, toward) -> list:
    pts = [list(p) for p in pts]
    n = newell(np.asarray(pts, float))
    if np.dot(n, toward) < 0:
        pts = pts[::-1]
    return pts


def _ty(y: float) -> np.ndarray:
    m = np.eye(4)
    m[1, 3] = y
    return m


def _rx(deg: float) -> np.ndarray:
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    m = np.eye(4)
    m[1, 1], m[1, 2], m[2, 1], m[2, 2] = c, -s, s, c
    return m


def _area2(poly: np.ndarray) -> float:
    x, y = poly[:, 0], poly[:, 1]
    return float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))


def _inset(poly: np.ndarray, d: float) -> np.ndarray:
    """Each corner moved in by d along its corner's bisector (a convex-ish
    outline, counter-clockwise)."""
    n = len(poly)
    out = []
    for i in range(n):
        p, a, b = poly[i], poly[i - 1], poly[(i + 1) % n]
        e1 = (p - a) / max(np.linalg.norm(p - a), 1e-12)
        e2 = (b - p) / max(np.linalg.norm(b - p), 1e-12)
        n1 = np.array([-e1[1], e1[0]])
        n2 = np.array([-e2[1], e2[0]])
        bis = n1 + n2
        lb = np.linalg.norm(bis)
        if lb < 1e-9:
            out.append(p + n1 * d)
            continue
        bis /= lb
        k = d / max(np.dot(bis, n1), 0.2)
        out.append(p + bis * k)
    return np.array(out)


def newell(pts: np.ndarray) -> np.ndarray:
    """A polygon's unit normal (Newell's method)."""
    n = np.zeros(3)
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        n += np.array([(a[1] - b[1]) * (a[2] + b[2]), (a[2] - b[2]) * (a[0] + b[0]), (a[0] - b[0]) * (a[1] + b[1])])
    ln = np.linalg.norm(n)
    return n / ln if ln > 1e-15 else np.array([0.0, 0.0, 1.0])


def plane_uv(pts: np.ndarray, nrm: np.ndarray) -> np.ndarray:
    """Points on a plane laid flat (studs), along the first edge."""
    e = pts[1] - pts[0]
    e -= nrm * np.dot(e, nrm)
    if np.linalg.norm(e) < 1e-12:
        e = np.cross(nrm, [0.0, 1.0, 0.0])
        if np.linalg.norm(e) < 1e-9:
            e = np.cross(nrm, [1.0, 0.0, 0.0])
    x = e / np.linalg.norm(e)
    y = np.cross(nrm, x)
    d = pts - pts[0]
    return np.stack([d @ x, d @ y], axis=1)


def earclip(pts: np.ndarray, nrm: np.ndarray) -> np.ndarray:
    """Triangles of a simple polygon (counter-clockwise about nrm)."""
    uv = plane_uv(pts, nrm)
    idx = list(range(len(pts)))
    tris = []

    def cross2(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    guard = 0
    while len(idx) > 3 and guard < 10000:
        guard += 1
        made = False
        for k in range(len(idx)):
            i0, i1, i2 = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
            a, b, c = uv[i0], uv[i1], uv[i2]
            if cross2(a, b, c) <= 1e-12:
                continue
            inside = False
            for j in idx:
                if j in (i0, i1, i2):
                    continue
                p = uv[j]
                if cross2(a, b, p) >= 0 and cross2(b, c, p) >= 0 and cross2(c, a, p) >= 0:
                    inside = True
                    break
            if inside:
                continue
            tris.append((i0, i1, i2))
            idx.pop(k)
            made = True
            break
        if not made:
            # degenerate leftovers: fan them
            break
    for k in range(1, len(idx) - 1):
        tris.append((idx[0], idx[k], idx[k + 1]))
    return np.array(tris, np.int64)


def _split_quad(q, axis: int, k: int, half: float) -> list:
    """A quad cut into k across `axis` when it runs more than `half` along
    it (each piece keeps the quad's winding), else the quad itself."""
    q = [np.asarray(v, float) for v in q]
    if k <= 1 or np.ptp([v[axis] for v in q]) <= half:
        return [q]
    ts = np.linspace(0, 1, k + 1)
    if abs(q[1][axis] - q[0][axis]) >= abs(q[3][axis] - q[0][axis]):
        # edges 0-1 and 3-2 run along the axis
        return [[q[0] + (q[1] - q[0]) * t0, q[0] + (q[1] - q[0]) * t1,
                 q[3] + (q[2] - q[3]) * t1, q[3] + (q[2] - q[3]) * t0] for t0, t1 in zip(ts, ts[1:])]
    return [[q[0] + (q[3] - q[0]) * t0, q[1] + (q[2] - q[1]) * t0,
             q[1] + (q[2] - q[1]) * t1, q[0] + (q[3] - q[0]) * t1] for t0, t1 in zip(ts, ts[1:])]
