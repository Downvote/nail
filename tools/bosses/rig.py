"""Bosses as rigid parts on a skeleton, laid out on one texture and painted.

A boss is built in boss space: studs at the size it is modelled, +Y up,
facing -Z (toward the bench and the camera), its feet on y = 0, centred on
x = 0. It is a tree of parts: each part is one rigid piece (a MeshPart in
the game) that turns about its `pivot` (in boss space, at rest) and
follows its parent, so Client.BossModel can pose it (Shared.BossAnim) and
blow it apart. A part with no mesh is only a joint.

Every part's pieces carry a region, painted by that region's recipe
(tools/maps recipes, or one of the boss's own), as solid stuff in the
part's own frame (`grain` says which way the recipe's X runs, so bark
runs along a limb). All of a boss's parts share one texture.

    b = Boss("golem", regions={STONE: Region("golemstone", scale=0.3)})
    chest = b.part("chest", "hips", pivot=(0, 5.2, 0))
    block(chest.mesh, (0, 6, 0), (3, 2.2, 2), rng, tag=tag(STONE))
"""

from __future__ import annotations

import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "maps"))
sys.path.insert(0, str(HERE.parent / "courtyard"))
sys.path.insert(0, str(HERE.parent / "hammers"))
from charts import Chart, Mesh, Rx, Ry, Rz, T, chamfered_rect, regular  # noqa: E402,F401
from scipy.spatial import ConvexHull  # noqa: E402

PART_SHIFT = 6  # tag bits: 0 fresh break, 1-5 region, 6+ part


def tag(region: int) -> int:
    return region << 1


def region_of(tags) -> np.ndarray:
    return (np.asarray(tags) >> 1) & 31


def part_of(tags) -> np.ndarray:
    return np.asarray(tags) >> PART_SHIFT


@dataclass
class Region:
    """How a region is painted: a recipe (a RECIPES name, or a function
    (s, N) -> paint.Out), at `scale` (features as if the boss were that
    many times its size: below 1 paints them bigger), at `weight` times the
    texel density of the rest, cut facet by facet if `cut`."""

    recipe: str | Callable
    scale: float = 0.3
    weight: float = 1.0
    cut: bool = False


@dataclass
class Part:
    name: str
    parent: str | None
    pivot: np.ndarray
    grain: np.ndarray  # the direction a recipe's X runs along in this part
    mesh: Mesh = field(default_factory=Mesh)


@dataclass
class Boss:
    id: str
    regions: dict[int, Region]
    parts: list[Part] = field(default_factory=list)
    glow: str = "#FFFFFF"  # the emissive tint (Config.BOSSES glow)
    size: int = 1024  # the texture
    seed: int = 1

    def part(self, name: str, parent: str | None, pivot, grain=(1.0, 0.0, 0.0)) -> Part:
        assert parent is None or any(p.name == parent for p in self.parts), f"{name}: no parent {parent}"
        assert not any(p.name == name for p in self.parts), f"two parts named {name}"
        g = np.asarray(grain, float)
        p = Part(name, parent, np.asarray(pivot, float), g / np.linalg.norm(g))
        self.parts.append(p)
        return p

    def mirror(self, part: Part, name: str, parent: str | None) -> Part:
        """A copy of `part` mirrored across x = 0 (its triangles rewound so
        they still face out)."""
        M = np.diag([-1.0, 1.0, 1.0])
        q = self.part(name, parent, part.pivot * [-1, 1, 1], part.grain * [-1, 1, 1])
        for c in part.mesh.charts:
            p = c.p @ M.T
            vn = c.vn @ M.T
            q.mesh.charts.append(Chart(p[:, ::-1].copy(), c.q[:, ::-1].copy(), c.tag, vn[:, ::-1].copy()))
        return q


# ---------------------------------------------------------------- pieces


def _unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def facets(m: Mesh, points, tag_: int, merge_deg: float = 6.0) -> None:
    """The convex hull of `points` as flat facets: neighbouring triangles
    whose normals differ less than `merge_deg` share a chart (laid flat on
    their mean plane), so a chiselled block's faces aren't cut up."""
    P = np.asarray(points, float)
    hull = ConvexHull(P)
    tris = hull.simplices.copy()
    centre = P[hull.vertices].mean(0)
    n = np.cross(P[tris[:, 1]] - P[tris[:, 0]], P[tris[:, 2]] - P[tris[:, 0]])
    flip = np.sum(n * (P[tris].mean(1) - centre), 1) < 0
    tris[flip] = tris[flip][:, ::-1]
    n[flip] = -n[flip]
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    # group by union-find over shared edges
    parent = list(range(len(tris)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    edges: dict[tuple[int, int], int] = {}
    cos = np.cos(np.radians(merge_deg))
    for i, t in enumerate(tris):
        for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
            key = (min(a, b), max(a, b))
            j = edges.get(key)
            if j is None:
                edges[key] = i
            elif n[i] @ n[j] > cos:
                parent[find(i)] = find(j)
    groups: dict[int, list[int]] = {}
    for i in range(len(tris)):
        groups.setdefault(find(i), []).append(i)
    for members in groups.values():
        nn = _unit(n[members].sum(0))
        u = _unit(np.cross(nn, [0.0, 1.0, 0.0]) if abs(nn[1]) < 0.9 else np.cross(nn, [1.0, 0.0, 0.0]))
        v = np.cross(nn, u)
        ps = P[tris[members]]
        qs = np.stack([ps @ u, ps @ v], -1)
        vn = np.repeat(n[members][:, None], 3, 1)
        m.charts.append(Chart(ps, qs, tag_, vn))


def frame(at=(0.0, 0.0, 0.0), rot=None) -> np.ndarray:
    f = np.eye(4) if rot is None else np.array(rot, float).copy()
    f[:3, 3] = at
    return f


def block(m: Mesh, at, size, rng, tag_: int, *, cut: float = 0.22, jitter: float = 0.06, taper=(1.0, 1.0),
          rot=None) -> None:
    """A chiselled block: a box (full size) with its corners cut back by
    `cut` of its smallest side, every corner nudged by `jitter` of it, and
    its top narrowed by `taper` (x, z) of the bottom; turned by `rot` (a
    4x4) about its middle at `at`."""
    sx, sy, sz = (np.asarray(size, float) / 2)
    c = cut * min(sx, sy, sz) * 2
    pts = []
    for X in (-1, 1):
        for Y in (-1, 1):
            for Z in (-1, 1):
                kx, kz = (taper[0], taper[1]) if Y > 0 else (1.0, 1.0)
                corner = np.array([X * sx * kx, Y * sy, Z * sz * kz])
                for axis in range(3):
                    q = corner.copy()
                    q[axis] -= np.sign(q[axis]) * c
                    pts.append(q)
    pts = np.array(pts)
    pts += rng.normal(0.0, jitter * min(sx, sy, sz), pts.shape)
    R = np.eye(4) if rot is None else np.asarray(rot, float)
    pts = pts @ R[:3, :3].T + np.asarray(at, float)
    facets(m, pts, tag_)


def boulder(m: Mesh, at, radii, rng, tag_: int, *, n: int = 28, rough: float = 0.12, rot=None) -> None:
    """A rounded, faceted boulder: the hull of points on an ellipsoid."""
    v = rng.normal(size=(n, 3))
    v /= np.linalg.norm(v, axis=1, keepdims=True)
    v *= 1 + rng.uniform(-rough, rough, (n, 1))
    pts = v * np.asarray(radii, float)
    R = np.eye(4) if rot is None else np.asarray(rot, float)
    pts = pts @ R[:3, :3].T + np.asarray(at, float)
    facets(m, pts, tag_, merge_deg=4.0)


def gem(m: Mesh, at, radius: float, depth: float, tag_: int, *, sides: int = 4, rot=None, crown: float = 0.35) -> None:
    """A cut stone facing -Z: a girdle of `sides` points, a table crown in
    front and a shallow point behind."""
    R = np.eye(4) if rot is None else np.asarray(rot, float)
    a = np.linspace(0, 2 * np.pi, sides, endpoint=False) + np.pi / 2
    girdle = np.column_stack([np.cos(a) * radius, np.sin(a) * radius, np.zeros(sides)])
    table = np.column_stack([np.cos(a) * radius * 0.45, np.sin(a) * radius * 0.45, np.full(sides, -depth)])
    back = np.array([[0.0, 0.0, depth * crown]])
    pts = np.vstack([girdle, table, back]) @ R[:3, :3].T + np.asarray(at, float)
    facets(m, pts, tag_, merge_deg=1.0)


def arc_stones(m: Mesh, centre, R: float, width: float, depth: float, a0: float, a1: float, count: int, rng,
               tag_: int, gap: float = 0.04) -> None:
    """Voussoirs: `count` wedge stones round an arch in the XY plane from
    angle a0 to a1 (radians, 0 along +X), `width` across the ring and
    `depth` front to back."""
    span = (a1 - a0) / count
    c = np.asarray(centre, float)
    for i in range(count):
        b0, b1 = a0 + i * span + gap / R, a0 + (i + 1) * span - gap / R
        pts = []
        for r in (R - width / 2, R + width / 2):
            for b in (b0, b1):
                for z in (-depth / 2, depth / 2):
                    for cut in (0.0, 1.0):  # each corner cut back a little
                        rr = r - np.sign(r - R) * 0.08 * width * cut
                        bb = b - np.sign(b - (b0 + b1) / 2) * 0.06 * span * (1 - cut)
                        zz = z * (1 - 0.18 * cut)
                        pts.append([np.cos(bb) * rr, np.sin(bb) * rr, zz])
        pts = np.array(pts) + rng.normal(0, 0.02 * width, (len(pts), 3)) + c
        facets(m, pts, tag_)
