"""Meshes laid out on a texture as they are built: every primitive makes
its own charts (flat pieces, and curved bands unrolled flat), which are
then packed onto one square texture at one density. The painter fills the
texture with solid materials (3D noise at each texel's position), so where
charts are cut makes no seam: only that they don't overlap.

    m = Mesh()
    m.prism(T(0, 0, -1) @ Ry(90), octagon(0.5, 0.5, 0.15), [(0, 0.04), (0.04, 0), (1.96, 0), (2, 0.04)], tag=0)
    m.lathe(T(0, 0, 0), [(0.2, 0), (0.2, 6)], 16, tag=2)
    p, uv, tags, vn = m.pack(512)

Positions are studs; a 4x4 transform `m` places each primitive (see
tools/courtyard/kit.py: T, Rx, Ry, Rz). Tags are carried per triangle for
the painter (bit 0 marks a fresh break; the rest say which material).
"""

from __future__ import annotations

import sys
from dataclasses import dataclass
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "courtyard"))
from kit import Rx, Ry, Rz, T, ccw, inset  # noqa: E402,F401

GUTTER = 4  # texels between charts


@dataclass
class Chart:
    p: np.ndarray  # (k, 3, 3) triangles
    q: np.ndarray  # (k, 3, 2) the same laid flat, studs
    tag: int
    vn: np.ndarray  # (k, 3, 3) corner normals
    rect: tuple[int, int, int, int] = (0, 0, 0, 0)

    def extent(self) -> np.ndarray:
        q = self.q.reshape(-1, 2)
        return q.max(0) - q.min(0)


def _apply(m: np.ndarray, pts: np.ndarray) -> np.ndarray:
    pts = np.asarray(pts, float)
    return pts @ m[:3, :3].T + m[:3, 3]


def _turn(m: np.ndarray, v: np.ndarray) -> np.ndarray:
    v = np.asarray(v, float) @ m[:3, :3].T
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def _unit(v):
    return v / np.linalg.norm(v)


def flat(poly3: np.ndarray) -> np.ndarray:
    """A planar polygon (k, 3) in coordinates of its own plane, studs."""
    a = poly3[0]
    n = np.zeros(3)
    for i in range(1, len(poly3) - 1):
        n += np.cross(poly3[i] - a, poly3[i + 1] - a)
    n = _unit(n)
    e1 = _unit(poly3[1] - a)
    e2 = np.cross(n, e1)
    d = poly3 - a
    return np.column_stack([d @ e1, d @ e2])


def earclip(poly2: np.ndarray) -> list[tuple[int, int, int]]:
    """Triangles (indices) of a simple anticlockwise polygon."""
    idx = list(range(len(poly2)))
    out = []

    def inside(p, a, b, c):
        d1 = (p[0] - b[0]) * (a[1] - b[1]) - (a[0] - b[0]) * (p[1] - b[1])
        d2 = (p[0] - c[0]) * (b[1] - c[1]) - (b[0] - c[0]) * (p[1] - c[1])
        d3 = (p[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (p[1] - a[1])
        neg = d1 < 0 or d2 < 0 or d3 < 0
        pos = d1 > 0 or d2 > 0 or d3 > 0
        return not (neg and pos)

    guard = 0
    while len(idx) > 3 and guard < 10000:
        guard += 1
        for k in range(len(idx)):
            i0, i1, i2 = idx[k - 1], idx[k], idx[(k + 1) % len(idx)]
            a, b, c = poly2[i0], poly2[i1], poly2[i2]
            cross = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
            if cross <= 1e-12:
                continue
            if any(inside(poly2[j], a, b, c) for j in idx if j not in (i0, i1, i2)):
                continue
            out.append((i0, i1, i2))
            idx.pop(k)
            break
        else:
            break
    if len(idx) == 3:
        out.append(tuple(idx))
    return out


class Mesh:
    def __init__(self) -> None:
        self.charts: list[Chart] = []

    # ------------------------------------------------------------ pieces

    def polygon(self, m: np.ndarray, poly3, tag: int) -> None:
        """One flat face (k, 3), anticlockwise seen from outside, in its own
        chart, after `m`."""
        P = _apply(m, poly3)
        # laid flat seen from outside, so still anticlockwise
        q = flat(P)
        tri = earclip(q)
        if not tri:
            return
        ps = np.array([[P[i] for i in t] for t in tri])
        qs = np.array([[q[i] for i in t] for t in tri])
        fn = np.cross(ps[:, 1] - ps[:, 0], ps[:, 2] - ps[:, 0])
        fn /= np.linalg.norm(fn, axis=1, keepdims=True)
        self.charts.append(Chart(ps, qs, tag, np.repeat(fn[:, None], 3, 1)))

    def prism(self, m: np.ndarray, poly, profile, tag: int, caps=(True, True), smooth=False,
              side_tag=None) -> None:
        """A polygon (local XY, anticlockwise) swept along local +Z through
        `profile`: (z, inset) pairs from the back to the front; an inset
        ring bevels an end. Each side band of each edge is a flat chart; the
        caps are charts of their own. `smooth` shades round the sides (for
        many-sided polygons). `side_tag(band, edge)` may tag a side face
        apart from the rest (None keeps `tag`)."""
        poly = ccw(np.asarray(poly, float))
        k = len(poly)
        rings = []
        for z, d in profile:
            r = inset(poly, d) if d > 0 else poly
            rings.append(np.column_stack([r, np.full(k, z)]))
        centre = np.array([*poly.mean(0), 0.0])
        for a in range(len(rings) - 1):
            r0, r1 = rings[a], rings[a + 1]
            if smooth:
                self._band(m, r0, r1, tag, centre)
                continue
            for i in range(k):
                j = (i + 1) % k
                quad = np.array([r0[i], r0[j], r1[j], r1[i]])
                if np.linalg.norm(quad[1] - quad[0]) < 1e-6 and np.linalg.norm(quad[2] - quad[3]) < 1e-6:
                    continue
                t = side_tag(a, i) if side_tag is not None else None
                self.polygon(m, quad, tag if t is None else t)
        if caps[0]:
            self.polygon(m, rings[0][::-1], tag)
        if caps[1]:
            self.polygon(m, rings[-1], tag)

    def _band(self, m, r0, r1, tag, centre) -> None:
        """A smooth ring between two loops of the same count, unrolled."""
        k = len(r0)
        P0, P1 = _apply(m, r0), _apply(m, r1)
        loop0 = np.vstack([P0, P0[:1]])
        loop1 = np.vstack([P1, P1[:1]])
        len0 = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(loop0, axis=0), axis=1))])
        len1 = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(loop1, axis=0), axis=1))])
        u = (len0 + len1) / 2
        h = float(np.mean(np.linalg.norm(loop1 - loop0, axis=1)))
        c = _apply(m, centre[None])[0]
        axis = _turn(m, np.array([0.0, 0.0, 1.0]))

        def radial(p):
            d = p - c
            d = d - np.outer(d @ axis, axis)
            return d / np.linalg.norm(d, axis=1, keepdims=True)

        # slope of the band: lean the normals with it
        n0, n1 = radial(loop0), radial(loop1)
        ps, qs, vs = [], [], []
        for i in range(k):
            a, b = i, i + 1
            quad = [loop0[a], loop0[b], loop1[b], loop1[a]]
            qd = [(u[a], 0.0), (u[b], 0.0), (u[b], h), (u[a], h)]
            nd = [n0[a], n0[b], n1[b], n1[a]]
            for t in ((0, 1, 2), (0, 2, 3)):
                ps.append([quad[x] for x in t])
                qs.append([qd[x] for x in t])
                vs.append([nd[x] for x in t])
        ps, qs, vs = np.array(ps), np.array(qs), np.array(vs)
        # lean by the band's slope
        fn = np.cross(ps[:, 1] - ps[:, 0], ps[:, 2] - ps[:, 0])
        fn /= np.linalg.norm(fn, axis=1, keepdims=True)
        tilt = (fn @ axis)[:, None, None] * axis
        vs = vs * np.sqrt(np.clip(1 - (fn @ axis)[:, None, None] ** 2, 0, 1)) + tilt
        vs /= np.linalg.norm(vs, axis=-1, keepdims=True)
        self.charts.append(Chart(ps, qs, tag, vs))

    def lathe(self, m: np.ndarray, profile, n: int, tag: int, caps=(True, True), flat: bool = False,
              phase: float = 0.0) -> None:
        """Round about local Z: `profile` is (radius, z) from the back to the
        front, `n` sides, shaded smooth; each band is one unrolled chart.
        The solid is on the axis side, so the outer surface must run toward
        +Z: a profile running the other way is reversed."""
        if profile[-1][1] < profile[0][1]:
            profile = profile[::-1]
            caps = (caps[1], caps[0])
        ang = np.linspace(0, 2 * np.pi, n, endpoint=False) + phase
        ring = np.column_stack([np.cos(ang), np.sin(ang)])
        loops = [np.column_stack([ring * max(r, 1e-4), np.full(n, z)]) for r, z in profile]
        centre = np.zeros(3)
        for a in range(len(loops) - 1):
            if not flat:
                self._band(m, loops[a], loops[a + 1], tag, centre)
                continue
            # cut facets: every quad a flat face of its own
            for i in range(n):
                j = (i + 1) % n
                quad = np.array([loops[a][i], loops[a][j], loops[a + 1][j], loops[a + 1][i]])
                if np.linalg.norm(quad[1] - quad[0]) < 1e-5:
                    quad = quad[[0, 2, 3]]
                elif np.linalg.norm(quad[2] - quad[3]) < 1e-5:
                    quad = quad[[0, 1, 2]]
                self.polygon(m, quad, tag)
        if caps[0] and profile[0][0] > 1e-3:
            self.polygon(m, loops[0][::-1], tag)
        if caps[-1] and profile[-1][0] > 1e-3:
            self.polygon(m, loops[-1], tag)

    def pyramid(self, m: np.ndarray, poly, z0: float, z1: float, tag: int, cap=True) -> None:
        """A polygon at z0 narrowing to a point at z1 (local Z)."""
        poly = ccw(np.asarray(poly, float))
        k = len(poly)
        base = np.column_stack([poly, np.full(k, z0)])
        apex = np.array([*poly.mean(0), z1])
        for i in range(k):
            j = (i + 1) % k
            tri = np.array([base[i], base[j], apex]) if z1 > z0 else np.array([base[j], base[i], apex])
            self.polygon(m, tri, tag)
        if cap:
            self.polygon(m, base[::-1] if z1 > z0 else base, tag)

    def extrude(self, m: np.ndarray, poly, depth: float, tag: int, bevel: float = 0.0) -> None:
        """A (possibly not convex) outline in local XY, `depth` thick along
        local Z, centred; its two faces' rims bevelled by `bevel` (convex
        outlines only)."""
        hz = depth / 2
        if bevel > 0:
            self.prism(m, poly, [(-hz, bevel), (-hz + bevel, 0), (hz - bevel, 0), (hz, bevel)], tag)
        else:
            self.prism(m, poly, [(-hz, 0), (hz, 0)], tag)

    def loft(self, m: np.ndarray, loops, tag: int, caps=(True, True), closed: bool = False,
             flat: bool = False) -> None:
        """A smooth skin through `loops` (each (k, 3), the same k, each
        anticlockwise seen from where the next one is), shaded with normals
        averaged from the faces round each corner; each band between two
        loops is one unrolled chart. `closed` joins the last loop back to
        the first (a ring), and then there are no caps. `flat` shades every
        triangle flat instead (cut or knapped facets)."""
        L = [_apply(m, np.asarray(lp, float)) for lp in loops]
        k = len(L[0])
        G = np.stack(L)  # (R, k, 3)
        R = len(G)
        rows = R if closed else R - 1
        vn = np.zeros_like(G)
        quads = []
        for a in range(rows):
            b = (a + 1) % R
            for i in range(k):
                j = (i + 1) % k
                n = np.cross(G[a, j] - G[a, i], G[b, i] - G[a, i]) + np.cross(G[b, j] - G[b, i], G[b, j] - G[a, j])
                for r, c in ((a, i), (a, j), (b, i), (b, j)):
                    vn[r, c] += n
        vn /= np.maximum(np.linalg.norm(vn, axis=-1, keepdims=True), 1e-12)
        for a in range(rows):
            b = (a + 1) % R
            loop0 = np.vstack([G[a], G[a][:1]])
            loop1 = np.vstack([G[b], G[b][:1]])
            n0 = np.vstack([vn[a], vn[a][:1]])
            n1 = np.vstack([vn[b], vn[b][:1]])
            len0 = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(loop0, axis=0), axis=1))])
            len1 = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(loop1, axis=0), axis=1))])
            u = (len0 + len1) / 2
            h = float(np.mean(np.linalg.norm(loop1 - loop0, axis=1)))
            ps, qs, vs = [], [], []
            for i in range(k):
                c, d = i, i + 1
                quad = [loop0[c], loop0[d], loop1[d], loop1[c]]
                qd = [(u[c], 0.0), (u[d], 0.0), (u[d], h), (u[c], h)]
                nd = [n0[c], n0[d], n1[d], n1[c]]
                for t in ((0, 1, 2), (0, 2, 3)):
                    ps.append([quad[x] for x in t])
                    qs.append([qd[x] for x in t])
                    vs.append([nd[x] for x in t])
            ps, vs = np.array(ps), np.array(vs)
            if flat:
                fn = np.cross(ps[:, 1] - ps[:, 0], ps[:, 2] - ps[:, 0])
                ok = np.linalg.norm(fn, axis=1) > 1e-12
                fn[ok] /= np.linalg.norm(fn[ok], axis=1, keepdims=True)
                vs = np.where(ok[:, None, None], np.repeat(fn[:, None], 3, 1), vs)
            self.charts.append(Chart(ps, np.array(qs), tag, vs))
        if not closed:
            if caps[0]:
                self.polygon(np.eye(4), G[0][::-1], tag)
            if caps[1]:
                self.polygon(np.eye(4), G[-1], tag)

    def torus(self, m: np.ndarray, R: float, r: float, tag: int, n: int = 28, k: int = 10) -> None:
        """A ring round local Z: tube radius r at R from the axis."""
        th = np.linspace(0, 2 * np.pi, n, endpoint=False)
        ph = np.linspace(0, 2 * np.pi, k, endpoint=False)
        loops = []
        for t in th:
            radial = np.array([np.cos(t), np.sin(t), 0.0])
            # round the tube the way that faces out, seen from the next loop
            loops.append(np.array([radial * (R + r * np.cos(f)) - np.array([0, 0, r * np.sin(f)]) for f in ph]))
        self.loft(m, loops, tag, closed=True)

    # ------------------------------------------------------------ layout

    def area(self) -> float:
        tot = 0.0
        for c in self.charts:
            e = c.extent()
            tot += e[0] * e[1]
        return tot

    def pack(self, size: int, weight=None):
        """Lays the charts flat on a size x size texture at the highest
        density that fits; returns triangles (T, 3, 3), UVs (T, 3, 2) with v
        up, tags (T,), corner normals (T, 3, 3) and the density (texels per
        stud). `weight(tag)` scales a chart's density (default 1)."""
        scale = [1.0 if weight is None else float(weight(c.tag)) for c in self.charts]
        # lie each chart along its longer side, its corner at the origin
        for c in self.charts:
            q = c.q.reshape(-1, 2)
            e = q.max(0) - q.min(0)
            if e[1] > e[0]:
                # a quarter turn (not a mirror: the faces keep their handedness)
                c.q = np.stack([c.q[..., 1], -c.q[..., 0]], -1)
            q = c.q.reshape(-1, 2)
            c.q = c.q - q.min(0)

        def fits(rho: float):
            sizes = [np.ceil(c.extent() * rho * k).astype(int) + 1 for c, k in zip(self.charts, scale)]
            order = sorted(range(len(sizes)), key=lambda i: -sizes[i][1])
            x = y = GUTTER
            row = 0
            places = [None] * len(sizes)
            for i in order:
                w, h = sizes[i]
                if x + w + GUTTER > size:
                    x, y = GUTTER, y + row + GUTTER
                    row = 0
                if x + w + GUTTER > size:
                    return None
                places[i] = (x, y, w, h)
                x += w + GUTTER
                row = max(row, h)
            if y + row + GUTTER > size:
                return None
            return places

        lo, hi = 1.0, 4 * size / max(np.sqrt(self.area()), 1e-6)
        while fits(hi) is not None:
            hi *= 2
        for _ in range(40):
            mid = (lo + hi) / 2
            if fits(mid) is not None:
                lo = mid
            else:
                hi = mid
        rho = lo
        places = fits(rho)
        ps, uvs, tags, vns = [], [], [], []
        for c, k, (x, y, w, h) in zip(self.charts, scale, places):
            c.rect = (x, y, w, h)
            ext = c.extent()
            px = x + 0.5 + c.q[..., 0] * rho * k
            py = y + 0.5 + (ext[1] - c.q[..., 1]) * rho * k
            uvs.append(np.stack([px / size, 1 - py / size], -1))
            ps.append(c.p)
            tags.append(np.full(len(c.p), c.tag))
            vns.append(c.vn)
        return np.concatenate(ps), np.concatenate(uvs), np.concatenate(tags), np.concatenate(vns), rho


# ---------------------------------------------------------------- outlines


def chamfered_rect(hx: float, hy: float, c: float) -> np.ndarray:
    """An anticlockwise rectangle (half sizes) with its corners cut by c:
    an octagon when c is large."""
    return np.array([
        [hx - c, -hy], [hx, -hy + c], [hx, hy - c], [hx - c, hy],
        [-hx + c, hy], [-hx, hy - c], [-hx, -hy + c], [-hx + c, -hy],
    ])


def regular(n: int, r: float, phase: float = 0.0) -> np.ndarray:
    a = np.linspace(0, 2 * np.pi, n, endpoint=False) + phase
    return np.column_stack([np.cos(a), np.sin(a)]) * r
