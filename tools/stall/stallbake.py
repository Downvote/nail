"""Bakes meshes' looks into one texture atlas.

Each chart (tools/stall/stallgeo.py) gets its own place on the atlas, all at
one density (texels per stud), packed in shelves with a gutter between.
Every texel then knows where it sits in 3D, and is painted from that:

  - its look (tools/stall/stalllook.py), from its 3D place;
  - edge wear: texels near an outside edge of their thing (a sharp
    convex crease, found on the thing's welded triangles in 3D) take the
    look's worn colour, the band broken up by noise so it reads as
    rubbed and chipped, not drawn;
  - grime: texels near an inside crease darken a little;
  - shade: how much open sky each texel sees (ambient occlusion, from
    depth maps of the texels themselves seen from many directions), so
    hollows, undersides and things standing close darken.

The empty texels round each chart take their nearest painted neighbour's
colour, so the game's filtering never pulls in black.
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree

import stalllook as looks
from stallgeo import Chart, Mesh

GUTTER = 4  # texels between charts
SHARP = math.radians(32)  # a crease sharper than this wears (outside) or gathers grime (inside)


@dataclass
class Baked:
    image: np.ndarray  # (H, W, 3) uint8
    density: float  # texels per stud
    uvs: dict  # id(chart) -> (N, 2) atlas UV (0..1, v up)


def _pack(sizes: list[tuple[int, int]], W: int, H: int) -> list[tuple[int, int]] | None:
    order = sorted(range(len(sizes)), key=lambda i: (-sizes[i][1], -sizes[i][0]))
    x = y = shelf = 0
    out: list[tuple[int, int] | None] = [None] * len(sizes)
    for i in order:
        w, h = sizes[i]
        if w > W:
            return None
        if x + w > W:
            x, y = 0, y + shelf
            shelf = 0
        if y + h > H:
            return None
        out[i] = (x, y)
        x += w
        shelf = max(shelf, h)
    return out  # type: ignore[return-value]


def layout(charts: list[Chart], W: int, H: int, fill: float = 0.7, gutter: int = GUTTER):
    """A density and each chart's corner on the atlas."""
    boxes = []
    for c in charts:
        lo, hi = c.uv.min(0), c.uv.max(0)
        boxes.append((lo, hi - lo))
    area = sum(max(s[0], 1e-3) * max(s[1], 1e-3) for _, s in boxes)
    d = math.sqrt(fill * W * H / max(area, 1e-9))
    while d > 1:
        sizes = [(int(math.ceil(s[0] * d)) + 2 * gutter + 1, int(math.ceil(s[1] * d)) + 2 * gutter + 1)
                 for _, s in boxes]
        at = _pack(sizes, W, H)
        if at is not None:
            return d, boxes, at
        d *= 0.96
    raise RuntimeError("charts don't fit the atlas")


def bake(meshes: list[Mesh], W: int = 1024, H: int = 1024, fill: float = 0.7, ao_dirs: int = 64,
         log=print, gutter: int = GUTTER) -> Baked:
    charts = [c for m in meshes for c in m.charts]
    d, boxes, at = layout(charts, W, H, fill, gutter)
    log(f"  {len(charts)} charts, {sum(len(c.tri) for c in charts)} triangles, {d:.1f} texels/stud")
    owner = np.full((H, W), -1, np.int32)
    Pm = np.zeros((H, W, 3), np.float32)
    Nm = np.zeros((H, W, 3), np.float32)
    UVm = np.zeros((H, W, 2), np.float32)
    uvs = {}
    for ci, c in enumerate(charts):
        lo, _ = boxes[ci]
        x0, y0 = at[ci]
        px = (c.uv - lo) * d + np.array([x0 + gutter + 0.5, y0 + gutter + 0.5])
        uvs[id(c)] = np.stack([px[:, 0] / W, 1 - px[:, 1] / H], axis=1)
        _raster(c, px, ci, owner, Pm, Nm, UVm)
    filled = owner >= 0
    log(f"  {filled.mean() * 100:.0f}% of the atlas painted")
    idx = np.nonzero(filled)
    ci_of = owner[idx]
    P = Pm[idx].astype(float)
    N = Nm[idx].astype(float)
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    UV = UVm[idx].astype(float)
    # how far each texel is from its thing's outside and inside creases
    convex = np.full(len(P), np.inf)
    concave = np.full(len(P), np.inf)
    groups: dict[str, list[int]] = {}
    for ci, c in enumerate(charts):
        groups.setdefault(c.group, []).append(ci)
    chart_group = np.array([list(groups).index(c.group) for c in charts])
    for gi, (g, members) in enumerate(groups.items()):
        cx, cc = _creases([charts[i] for i in members])
        sel = np.nonzero(chart_group[ci_of] == gi)[0]
        if len(sel) == 0:
            continue
        if len(cx):
            dist, _ = cKDTree(cx).query(P[sel], distance_upper_bound=0.25)
            convex[sel] = dist
        if len(cc):
            dist, _ = cKDTree(cc).query(P[sel], distance_upper_bound=0.25)
            concave[sel] = dist
    # how much sky each texel sees: each mesh is shaded by its own texels
    # only (the meshes of one bake each sit at their own origin, so they
    # would overlap)
    occluder = np.array([c.look != "glass" and not c.params.get("no_shadow") for c in charts])[ci_of]
    mesh_of = np.array([mi for mi, m in enumerate(meshes) for _ in m.charts])[ci_of]
    ao = np.ones(len(P))
    for mi in range(len(meshes)):
        sel = np.nonzero(mesh_of == mi)[0]
        if len(sel) and occluder[sel].any():
            ao[sel] = _occlusion(P[sel], N[sel], occluder[sel], 2.4 / d, ao_dirs)
    out = np.zeros((len(P), 3))
    for ci, c in enumerate(charts):
        sel = np.nonzero(ci_of == ci)[0]
        if len(sel) == 0:
            continue
        p, n, uv = P[sel], N[sel], UV[sel]
        L = p @ c.frame[:3, :3].T + c.frame[:3, 3]
        prm = c.params
        col = looks.paint(c.look, p, L, n, uv, prm)
        if prm.get("mark") and c.look != "paper":
            # a mark painted on its front (+z), placed by the chart's own x, y
            facing = looks.smooth(0.15, 0.45, n @ c.frame[:3, :3].T[:, 2])
            inside = looks.decal(prm["mark"], L[:, :2], prm) * facing
            col = looks.mix(col, looks.col(prm.get("ink", "#FFD23F")), inside)
        if c.wear > 0:
            width = float(prm.get("wear_width", 0.05)) * c.wear
            edge = looks.smooth(width, 0.0, convex[sel])
            if prm.get("bevel_strip"):
                edge = np.maximum(edge, 0.85)
            seed = int(prm.get("seed", 0))
            broken = looks.fbm(p * float(prm.get("wear_scale", 16.0)) + 11.3, 3, seed + 31)
            m = looks.smooth(0.42, 0.62, edge * 0.95 + (broken - 0.5) * 0.75)
            col = looks.mix(col, looks.worn(c.look, col, p, prm), m * float(prm.get("wear_amount", 1.0)))
        gw = float(prm.get("grime_width", 0.06))
        grime = looks.smooth(gw, 0.0, concave[sel]) if gw > 0 else np.zeros(len(sel))
        col = col * (1 - 0.3 * grime)[:, None]
        k = float(prm.get("ao", 0.55))
        col = col * (1 - k + k * ao[sel])[:, None]
        out[sel] = col
    img = np.zeros((H, W, 3))
    img[idx] = np.clip(out, 0, 1)
    # fill round the charts with the nearest painted colour
    _, (iy, ix) = ndimage.distance_transform_edt(~filled, return_indices=True)
    img = img[iy, ix]
    return Baked((img * 255 + 0.5).astype(np.uint8), d, uvs)


def _raster(c: Chart, px: np.ndarray, ci: int, owner, Pm, Nm, UVm) -> None:
    H, W = owner.shape
    for t in c.tri:
        a, b, cc = px[t[0]], px[t[1]], px[t[2]]
        x0 = max(int(math.floor(min(a[0], b[0], cc[0]) - 1)), 0)
        x1 = min(int(math.ceil(max(a[0], b[0], cc[0]) + 1)), W - 1)
        y0 = max(int(math.floor(min(a[1], b[1], cc[1]) - 1)), 0)
        y1 = min(int(math.ceil(max(a[1], b[1], cc[1]) + 1)), H - 1)
        if x1 < x0 or y1 < y0:
            continue
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        den = (b[1] - cc[1]) * (a[0] - cc[0]) + (cc[0] - b[0]) * (a[1] - cc[1])
        if abs(den) < 1e-12:
            continue
        w0 = ((b[1] - cc[1]) * (xs - cc[0]) + (cc[0] - b[0]) * (ys - cc[1])) / den
        w1 = ((cc[1] - a[1]) * (xs - cc[0]) + (a[0] - cc[0]) * (ys - cc[1])) / den
        w2 = 1 - w0 - w1
        # a little past the edges, so neighbouring triangles leave no gaps
        tol = -0.02
        inside = (w0 >= tol) & (w1 >= tol) & (w2 >= tol)
        if not inside.any():
            continue
        yy, xx = np.nonzero(inside)
        yy, xx = yy + y0, xx + x0
        W0, W1, W2 = w0[inside][:, None], w1[inside][:, None], w2[inside][:, None]
        owner[yy, xx] = ci
        Pm[yy, xx] = W0 * c.p[t[0]] + W1 * c.p[t[1]] + W2 * c.p[t[2]]
        Nm[yy, xx] = W0 * c.n[t[0]] + W1 * c.n[t[1]] + W2 * c.n[t[2]]
        UVm[yy, xx] = W0 * c.uv[t[0]] + W1 * c.uv[t[1]] + W2 * c.uv[t[2]]


def _creases(charts: list[Chart], step: float = 0.006) -> tuple[np.ndarray, np.ndarray]:
    """Points along a thing's outside creases (and its open edges where
    its charts ask: `open_wear`) and along its inside creases."""
    tris = []
    opens = []
    for c in charts:
        t = c.p[c.tri]
        tris.append(t)
        opens.append(np.full(len(t), bool(c.params.get("open_wear", False))))
    T = np.concatenate(tris)
    open_ok = np.concatenate(opens)
    key = np.round(T.reshape(-1, 3) / 1e-4).astype(np.int64)
    _, vid = np.unique(key, axis=0, return_inverse=True)
    vid = vid.reshape(-1, 3)
    fn = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0])
    area = np.linalg.norm(fn, axis=1)
    fn = fn / np.maximum(area, 1e-15)[:, None]
    fc = T.mean(axis=1)
    edges: dict[tuple[int, int], list[int]] = {}
    for ti in range(len(T)):
        if area[ti] < 1e-12:
            continue
        for k in range(3):
            a, b = int(vid[ti, k]), int(vid[ti, (k + 1) % 3])
            edges.setdefault((min(a, b), max(a, b)), []).append(ti)
    pos = np.zeros((vid.max() + 1, 3))
    pos[vid.reshape(-1)] = T.reshape(-1, 3)
    out_pts, in_pts = [], []
    for (a, b), ts in edges.items():
        if len(ts) == 1:
            if not open_ok[ts[0]]:
                continue
            target = out_pts
        elif len(ts) == 2:
            t1, t2 = ts
            ang = math.acos(max(-1.0, min(1.0, float(np.dot(fn[t1], fn[t2])))))
            if ang < SHARP:
                continue
            convex = np.dot(fn[t1], fc[t2] - fc[t1]) < 0
            target = out_pts if convex else in_pts
        else:
            continue
        p0, p1 = pos[a], pos[b]
        k = max(2, int(math.ceil(np.linalg.norm(p1 - p0) / step)) + 1)
        target.append(p0 + (p1 - p0) * np.linspace(0, 1, k)[:, None])
    cat = lambda xs: np.concatenate(xs) if xs else np.zeros((0, 3))  # noqa: E731
    return cat(out_pts), cat(in_pts)


def _directions(k: int) -> np.ndarray:
    i = np.arange(k) + 0.5
    phi = np.arccos(1 - 2 * i / k)
    th = math.pi * (1 + 5 ** 0.5) * i
    return np.stack([np.cos(th) * np.sin(phi), np.cos(phi), np.sin(th) * np.sin(phi)], axis=1)


def _occlusion(P: np.ndarray, N: np.ndarray, occluder: np.ndarray, cell: float, k: int) -> np.ndarray:
    """0..1, how much of the sky round its normal each texel sees: from k
    directions, a texel sees that way unless some texel lies further that
    way in its cell (a depth map of the texels as seen from there)."""
    lit = np.zeros(len(P))
    weight = np.zeros(len(P))
    Q = P + N * cell * 1.6  # lifted off its own surface
    occ = P[occluder]
    for dvec in _directions(k):
        cos = N @ dvec
        face = cos > 0.02
        if not face.any():
            continue
        a = np.cross(dvec, [0.0, 1.0, 0.0] if abs(dvec[1]) < 0.9 else [1.0, 0.0, 0.0])
        a /= np.linalg.norm(a)
        b = np.cross(dvec, a)
        ua, ub = occ @ a, occ @ b
        lo_a, lo_b = min(ua.min(), (Q @ a).min()), min(ub.min(), (Q @ b).min())
        ia = ((ua - lo_a) / cell).astype(np.int64)
        ib = ((ub - lo_b) / cell).astype(np.int64)
        qa = ((Q[face] @ a - lo_a) / cell).astype(np.int64)
        qb = ((Q[face] @ b - lo_b) / cell).astype(np.int64)
        wa = max(ia.max(), qa.max()) + 2
        wb = max(ib.max(), qb.max()) + 2
        depth = np.full(wa * wb, -np.inf)
        np.maximum.at(depth, ia * wb + ib, occ @ dvec)
        # a little blur of the map, so gaps between texels don't let light in
        grid = depth.reshape(wa, wb)
        grid = ndimage.maximum_filter(grid, size=2)
        mine = Q[face] @ dvec
        seen = mine >= grid[qa, qb] - cell * 0.5
        lit[face] += seen * cos[face]
        weight[face] += cos[face]
    return np.where(weight > 0, lit / np.maximum(weight, 1e-9), 1.0)
