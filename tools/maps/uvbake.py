"""What each texel of a UV layout is: where it sits on the mesh, which way
it faces, and how far it is from a worn edge.

A mesh is triangles with UVs (v up, as FBX has it). Rasterising them into
the texture gives every covered texel its 3D position (studs), normal and
tangent frame (T along +u, B along +v, the frame the engine builds its
normal-map space from). Texels just outside a UV island are filled by
carrying the island's plane on, so a material painted there continues the
island's surface and mipmaps don't bleed in the wrong colours.

Edges: every edge between two faces that meet at more than SHARP degrees
is sharp. Convex sharp edges are where wear, chips and polish go; concave
ones are where grime sits. Triangles tagged FRESH (a new break) take no
part: a fresh break has no worn edges.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree

SHARP = 20.0  # degrees
FRESH = 1  # triangle tag: a fresh break, never worn


@dataclass
class Surface:
    size: int  # the texture is size x size
    mask: np.ndarray  # (S, S) texels inside a triangle
    near: np.ndarray  # (S, S) texels painted: inside, or in an island's gutter
    idx: np.ndarray  # (K,) flat index of each painted texel
    p: np.ndarray  # (K, 3) position, studs
    n: np.ndarray  # (K, 3) unit normal
    t: np.ndarray  # (K, 3) dP/du (studs per whole texture across)
    b: np.ndarray  # (K, 3) dP/dv
    tag: np.ndarray  # (K,) triangle tags
    edge: np.ndarray  # (K,) studs to the nearest convex sharp edge
    crease: np.ndarray  # (K,) studs to the nearest concave sharp edge
    chart: np.ndarray  # (K,) triangle index (which face a texel is on)

    def __len__(self) -> int:
        return len(self.idx)

    @property
    def texel(self) -> np.ndarray:
        """Studs across one texel."""
        return np.linalg.norm(self.t, axis=1) / self.size

    def image(self, values, fill=0.0) -> np.ndarray:
        """Painted values (K,) or (K, C) laid out as an (S, S[, C]) image."""
        v = np.asarray(values)
        shape = (self.size * self.size,) + v.shape[1:]
        out = np.full(shape, fill, dtype=np.float64)
        out[self.idx] = v
        return out.reshape((self.size, self.size) + v.shape[1:])

    def sample(self, img: np.ndarray) -> np.ndarray:
        """An (S, S[, C]) image read back at the painted texels."""
        flat = img.reshape((self.size * self.size,) + img.shape[2:])
        return flat[self.idx]


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def sharp_edges(p: np.ndarray, tags: np.ndarray, corners: np.ndarray | None = None):
    """The mesh's sharp edges as (convex, concave) lists of (a, b) end points.
    With `corners` (T, 3, 3) smooth corner normals, an edge is sharp only
    where the two faces' normals along it disagree, so a round surface made
    of flat facets has none."""
    nrm = _unit(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]))
    cn = np.repeat(nrm[:, None], 3, 1) if corners is None else corners
    cen = p.mean(1)
    key = np.round(p.reshape(-1, 3) / 1e-4).astype(np.int64)
    _, vid = np.unique(key, axis=0, return_inverse=True)
    vid = vid.reshape(-1, 3)
    edges: dict[tuple[int, int], list[tuple[int, int]]] = {}
    for t in range(len(p)):
        for k in range(3):
            a, b = vid[t, k], vid[t, (k + 1) % 3]
            edges.setdefault((min(a, b), max(a, b)), []).append((t, k))
    convex, concave = [], []
    cos_sharp = np.cos(np.radians(SHARP))
    for faces in edges.values():
        if len(faces) != 2:
            continue
        (t1, k1), (t2, k2) = faces
        if (tags[t1] & FRESH) or (tags[t2] & FRESH):
            continue
        n1 = _unit(cn[t1, k1] + cn[t1, (k1 + 1) % 3])
        n2 = _unit(cn[t2, k2] + cn[t2, (k2 + 1) % 3])
        if float(n1 @ n2) > cos_sharp:
            continue
        seg = (p[t1, k1], p[t1, (k1 + 1) % 3])
        if float(nrm[t1] @ (cen[t2] - cen[t1])) < 0:
            convex.append(seg)
        else:
            concave.append(seg)
    return convex, concave


def _distance(points: np.ndarray, segs, step: float = 0.004) -> np.ndarray:
    if not segs:
        return np.full(len(points), 1e3)
    samples = []
    for a, b in segs:
        k = max(2, int(np.ceil(np.linalg.norm(b - a) / step)) + 1)
        t = np.linspace(0, 1, k)[:, None]
        samples.append(a + (b - a) * t)
    tree = cKDTree(np.concatenate(samples))
    d, _ = tree.query(points, workers=-1)
    return d


def bake(p, uv, size: int, tags=None, normals=None, gutter: int = 8) -> Surface:
    """Rasterise triangles p (T, 3, 3) with UVs uv (T, 3, 2) into a size x
    size texture. `normals` (T, 3, 3) gives smooth corner normals (default:
    flat). `tags` (T,) marks fresh breaks."""
    p = np.asarray(p, np.float64)
    uv = np.asarray(uv, np.float64)
    T = len(p)
    tags = np.zeros(T, np.int64) if tags is None else np.asarray(tags, np.int64)
    flat = _unit(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]))
    cn = np.repeat(flat[:, None], 3, 1) if normals is None else _unit(np.asarray(normals, np.float64))

    S = size
    xy = np.empty_like(uv)
    xy[..., 0] = uv[..., 0] * S
    xy[..., 1] = (1 - uv[..., 1]) * S
    tri = np.full((S, S), -1, np.int64)
    bary = np.zeros((S, S, 3))
    for i in range(T):
        a, b, c = xy[i]
        x0 = max(int(np.floor(min(a[0], b[0], c[0]))) - 1, 0)
        x1 = min(int(np.ceil(max(a[0], b[0], c[0]))) + 1, S - 1)
        y0 = max(int(np.floor(min(a[1], b[1], c[1]))) - 1, 0)
        y1 = min(int(np.ceil(max(a[1], b[1], c[1]))) + 1, S - 1)
        if x1 < x0 or y1 < y0:
            continue
        X, Y = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-12:
            continue
        w0 = ((b[1] - c[1]) * (X - c[0]) + (c[0] - b[0]) * (Y - c[1])) / den
        w1 = ((c[1] - a[1]) * (X - c[0]) + (a[0] - c[0]) * (Y - c[1])) / den
        w2 = 1 - w0 - w1
        inside = (w0 >= -1e-6) & (w1 >= -1e-6) & (w2 >= -1e-6)
        if not inside.any():
            continue
        ys, xs = np.nonzero(inside)
        tri[y0 + ys, x0 + xs] = i
        bary[y0 + ys, x0 + xs] = np.column_stack([w0[inside], w1[inside], w2[inside]])

    mask = tri >= 0
    # tangent frame per triangle: dP = T du + B dv
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d1, d2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    det = np.where(np.abs(det) < 1e-12, 1e-12, det)
    Tt = (e1 * d2[:, 1:2] - e2 * d1[:, 1:2]) / det[:, None]
    Bt = (e2 * d1[:, 0:1] - e1 * d2[:, 0:1]) / det[:, None]

    # every texel within `gutter` of an island takes its nearest covered texel
    dist, (iy, ix) = ndimage.distance_transform_edt(~mask, return_indices=True)
    near = dist <= gutter
    ys, xs = np.nonzero(near)
    sy, sx = iy[ys, xs], ix[ys, xs]
    t_id = tri[sy, sx]
    w = bary[sy, sx]
    pos = np.einsum("kj,kjc->kc", w, p[t_id])
    nrm = _unit(np.einsum("kj,kjc->kc", w, cn[t_id]))
    tv, bv = Tt[t_id], Bt[t_id]
    # carry the island's plane on into its gutter
    dx = (xs - sx)[:, None] / S
    dy = (ys - sy)[:, None] / S
    pos = pos + tv * dx - bv * dy

    convex, concave = sharp_edges(p, tags, None if normals is None else cn)
    return Surface(
        size=S,
        mask=mask,
        near=near,
        idx=ys * S + xs,
        p=pos,
        n=nrm,
        t=tv,
        b=bv,
        tag=tags[t_id],
        edge=_distance(pos, convex),
        crease=_distance(pos, concave),
        chart=t_id,
    )
