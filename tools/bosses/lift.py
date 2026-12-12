#!/usr/bin/env python3
"""A boss's mesh lifted straight off its sheet's clay render: every facet is
a region of the render bounded by the sheet's white wireframe lines (and by
the steps in depth where one piece hides another), so the mesh's edges are
the traced lines.

    python3 -I tools/bosses/lift.py SHEET <id> --depth D.npy --out DIR [--az 22 --el 12]

1. The white lines are traced (a top-hat of the render's brightness,
   thinned to one pixel; a line that stops short of another is carried on to
   it), and so are the steps in depth.
2. The silhouette is cut along them into regions: the facets.
3. Each facet is lifted into 3D along the camera's rays, onto the plane that
   best fits the depth model's surface under it (depth.py: Depth Anything
   run on the same crop), or onto that surface itself where it isn't flat.
   The depth model's relative depth is scaled so the boss is `height` tall
   and as deep, front to back, as its traced side view.
4. Facet outlines are the traced boundaries simplified to within a pixel;
   where two facets meet at a crease they share their edge, where one hides
   another its edge folds back along the rays (a skirt) to meet the one
   behind, or, on the silhouette, to give it some thickness.

Seen through the sheet's camera the mesh's edges therefore lie on the
traced lines. It is written to DIR/lift_<id>.npz (triangles, facet of each,
corner normals, flat layout, the camera) with review images: the sheet, the
mesh as clay with its edges in white, and both overlaid.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

BACKGROUND = -1


# ------------------------------------------------------------------ tracing


def white_lines(rgb: np.ndarray, mask: np.ndarray, k: float, pct: float) -> np.ndarray:
    """The sheet's white wireframe as one-pixel lines (inside the mask)."""
    from skimage.morphology import remove_small_objects, skeletonize

    lum = rgb.mean(2)
    sat = rgb.max(2) - rgb.min(2)
    size = int(round(4 * k)) | 1
    th = lum - nd.grey_opening(lum, size=(size, size))
    inner = nd.binary_erosion(mask, iterations=max(1, int(k)))
    thr = max(0.035, float(np.percentile(th[inner], pct)))
    cand = (th > thr) & (sat < 0.14) & inner
    cand = remove_small_objects(cand, max_size=int(6 * k))
    sk = skeletonize(cand)
    return remove_small_objects(sk, max_size=int(5 * k), connectivity=2)


def endpoints(sk: np.ndarray) -> np.ndarray:
    n = nd.convolve(sk.astype(int), np.ones((3, 3), int), mode="constant") - sk
    return np.argwhere(sk & (n == 1))


def extend(sk: np.ndarray, barrier: np.ndarray, reach: float, back: int) -> np.ndarray:
    """Carries each line that stops short on, straight, until it meets
    another line or the outline within `reach` pixels."""
    out = sk.copy()
    lab, _ = nd.label(sk, structure=np.ones((3, 3)))
    H, W = sk.shape
    for r, c in endpoints(sk):
        # walk back along the line to find its heading
        path = [(r, c)]
        seen = {(r, c)}
        cur = (r, c)
        for _ in range(back):
            nxt = None
            for dr in (-1, 0, 1):
                for dc in (-1, 0, 1):
                    q = (cur[0] + dr, cur[1] + dc)
                    if q not in seen and 0 <= q[0] < H and 0 <= q[1] < W and sk[q]:
                        nxt = q
                        break
                if nxt:
                    break
            if not nxt:
                break
            seen.add(nxt)
            path.append(nxt)
            cur = nxt
        if len(path) < 4:
            continue
        d = np.array(path[0], float) - np.array(path[-1], float)
        d /= np.linalg.norm(d)
        own = lab[r, c]
        hit = None
        for t in np.arange(1.0, reach, 0.5):
            q = (int(round(r + d[0] * t)), int(round(c + d[1] * t)))
            if not (0 <= q[0] < H and 0 <= q[1] < W):
                break
            if barrier[q] and not (sk[q] and lab[q] == own and t < 3):
                hit = t
                break
        if hit is None:
            continue
        for t in np.arange(0.0, hit + 0.5, 0.5):
            q = (int(round(r + d[0] * t)), int(round(c + d[1] * t)))
            if 0 <= q[0] < H and 0 <= q[1] < W:
                out[q] = True
    return out


def depth_edges(z: np.ndarray, mask: np.ndarray, unit: float) -> np.ndarray:
    """Thin lines where the surface steps in depth (one piece in front of
    another). `unit`: world size of a pixel at the boss."""
    from skimage.feature import canny

    zz = np.where(mask, z, np.nan)
    fill = nd.distance_transform_edt(~mask, return_distances=False, return_indices=True)
    zz = zz[fill[0], fill[1]]
    from skimage.morphology import remove_small_objects

    e = canny(zz, sigma=1.8, low_threshold=3.0 * unit, high_threshold=6.0 * unit) & mask
    return remove_small_objects(e, max_size=int(12 / max(unit, 1e-6) * unit * 2), connectivity=2)


def shading_edges(rgb: np.ndarray, mask: np.ndarray, near: np.ndarray, k: float) -> np.ndarray:
    """Where the render's shading steps from one facet to the next though no
    white line was drawn: edges of its brightness with the lines taken out,
    away from the lines already found (`near`)."""
    from skimage.feature import canny
    from skimage.morphology import remove_small_objects

    lum = rgb.mean(2)
    size = int(round(2.5 * k)) | 1
    clean = nd.median_filter(nd.grey_opening(lum, size=(size, size)), size=3)
    e = canny(clean, sigma=0.8 * k, low_threshold=0.85, high_threshold=0.95, use_quantiles=True)
    e &= nd.binary_erosion(mask, iterations=int(2 * k)) & ~nd.binary_dilation(near, iterations=int(2.5 * k))
    return remove_small_objects(e, max_size=int(10 * k), connectivity=2)


def split_planes(L: np.ndarray, world: np.ndarray, tol: float, min_area: int, rng) -> np.ndarray:
    """Facets that aren't flat cut into flat pieces: the plane most of the
    facet lies on (RANSAC) takes its largest connected patch, and so on
    while a sizeable part is left; leftovers go to the nearest piece."""
    out = L.copy()
    nxt = int(L.max()) + 1
    for i in range(int(L.max()) + 1):
        m = L == i
        area = int(m.sum())
        if area < 4 * min_area:
            continue
        pts = world[m]
        c = pts.mean(0)
        n = np.linalg.svd(pts - c, full_matrices=False)[2][-1]
        if np.sqrt(np.mean(((pts - c) @ n) ** 2)) < 2.5 * tol:
            continue
        left = m.copy()
        pieces = []
        normals = []
        for _ in range(4):
            idx = np.argwhere(left)
            if len(idx) < min_area:
                break
            P = world[left]
            best, best_in = None, None
            for _ in range(120):
                s3 = P[rng.choice(len(P), 3, replace=False)]
                nn = np.cross(s3[1] - s3[0], s3[2] - s3[0])
                if np.linalg.norm(nn) < 1e-9:
                    continue
                nn /= np.linalg.norm(nn)
                inl = np.abs((P - s3[0]) @ nn) < tol
                if best_in is None or inl.sum() > best_in.sum():
                    best, best_in = nn, inl
            if best_in is None:
                break
            sel = np.zeros_like(left)
            sel[tuple(idx[best_in].T)] = True
            lab, nl = nd.label(sel)
            if nl == 0:
                break
            sizes = nd.sum(sel, lab, range(1, nl + 1))
            piece = lab == (1 + int(np.argmax(sizes)))
            # only a real fold: a big piece on a plane well turned from the others
            if piece.sum() < max(min_area, 0.2 * area):
                break
            if any(abs(float(best @ q)) > np.cos(np.radians(18)) for q in normals):
                break
            pieces.append(piece)
            normals.append(best)
            left &= ~piece
        if len(pieces) < 2:
            continue
        lab = np.zeros(L.shape, int)
        for j, piece in enumerate(pieces):
            lab[piece] = j + 1
        idx = nd.distance_transform_edt(lab == 0, return_distances=False, return_indices=True)
        lab = lab[idx[0], idx[1]]
        for j in range(len(pieces)):
            sel = m & (lab == j + 1)
            out[sel] = i if j == 0 else nxt
            if j:
                nxt += 1
    return out


def silhouette(disp: np.ndarray, hint: np.ndarray) -> np.ndarray:
    """The boss from the depth model: nearer than the wall behind it (Otsu
    over the top half) and off the floor (a plane in inverse depth, fitted
    under the boss, where the traced mask `hint` has nothing), largest piece
    only, small holes filled."""
    from skimage.filters import threshold_otsu

    h, w = disp.shape
    t = threshold_otsu(disp[: h // 2])
    rows, cols = np.mgrid[0:h, 0:w]
    m = disp > t
    sel = (rows > 0.9 * h) & ~nd.binary_dilation(hint, iterations=10) & m
    if sel.sum() > 50:
        A = np.column_stack([cols[sel], rows[sel], np.ones(sel.sum())])
        y = disp[sel]
        coef, *_ = np.linalg.lstsq(A, y, rcond=None)
        for _ in range(3):
            r = y - A @ coef
            keep = np.abs(r) < 2.5 * np.median(np.abs(r)) + 1e-6
            coef, *_ = np.linalg.lstsq(A[keep], y[keep], rcond=None)
        res = float(np.median(np.abs(y - A @ coef)))
        plane = coef[0] * cols + coef[1] * rows + coef[2]
        m &= ~((np.abs(disp - plane) < max(5 * res, 0.3)) & (rows > 0.75 * h))
    m = nd.binary_opening(m, iterations=2)
    lab, n = nd.label(m)
    if n:
        sizes = nd.sum(m, lab, range(1, n + 1))
        m = lab == (1 + int(np.argmax(sizes)))
    holes = nd.binary_fill_holes(m) & ~m
    hl, hn = nd.label(holes)
    if hn:
        hs = nd.sum(holes, hl, range(1, hn + 1))
        m |= np.isin(hl, 1 + np.nonzero(hs < 0.002 * m.sum())[0])
    return m


def regions(mask: np.ndarray, barrier: np.ndarray, min_area: int) -> np.ndarray:
    """Labels of the pieces the barriers cut the mask into (4-connected),
    small ones and the barriers themselves given to the nearest piece."""
    lab, n = nd.label(mask & ~barrier)
    sizes = nd.sum(np.ones_like(lab), lab, index=np.arange(1, n + 1))
    keep = np.zeros(n + 1, bool)
    keep[1:] = sizes >= min_area
    lab = np.where(keep[lab], lab, 0)
    idx = nd.distance_transform_edt(lab == 0, return_distances=False, return_indices=True)
    lab = lab[idx[0], idx[1]]
    lab = np.where(mask, lab, 0)
    # renumber 0..n-1, background -1
    ids = np.unique(lab[lab > 0])
    remap = np.full(lab.max() + 1, BACKGROUND)
    remap[ids] = np.arange(len(ids))
    return remap[lab]


# ------------------------------------------------------------- the graph


def boundary_chains(L: np.ndarray):
    """The boundaries between labels as chains of pixel corners (x, y)
    between junctions, each with the label on its left and on its right
    (image coordinates, y down)."""
    H, W = L.shape
    P = np.pad(L, 1, constant_values=BACKGROUND)

    def lab(r, c):
        return int(P[r + 1, c + 1])

    hz = P[0 : H + 1, 1 : W + 1] != P[1 : H + 2, 1 : W + 1]  # (H+1, W): corner (r,c)-(r,c+1)
    vt = P[1 : H + 1, 0 : W + 1] != P[1 : H + 1, 1 : W + 2]  # (H, W+1): corner (r,c)-(r+1,c)
    adj: dict[tuple[int, int], list[tuple[int, int]]] = {}
    for r, c in np.argwhere(hz):
        a, b = (int(r), int(c)), (int(r), int(c) + 1)
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)
    for r, c in np.argwhere(vt):
        a, b = (int(r), int(c)), (int(r) + 1, int(c))
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)

    def sides(a, b):
        (r, c), (r2, c2) = a, b
        if r2 == r and c2 == c + 1:
            return lab(r - 1, c), lab(r, c)
        if r2 == r and c2 == c - 1:
            return lab(r, c - 1), lab(r - 1, c - 1)
        if c2 == c and r2 == r + 1:
            return lab(r, c), lab(r, c - 1)
        return lab(r - 1, c - 1), lab(r - 1, c)

    junction = {p for p, n in adj.items() if len(n) != 2}
    used: set = set()
    chains = []

    def walk(start, nxt):
        pts = [start, nxt]
        used.add(frozenset((start, nxt)))
        prev, cur = start, nxt
        while cur not in junction and cur != start:
            n0, n1 = adj[cur]
            step = n1 if n0 == prev else n0
            if frozenset((cur, step)) in used:
                break
            used.add(frozenset((cur, step)))
            pts.append(step)
            prev, cur = cur, step
        left, right = sides(pts[0], pts[1])
        chains.append((np.array([(p[1], p[0]) for p in pts], float), left, right))

    for j in junction:
        for n in adj[j]:
            if frozenset((j, n)) not in used:
                walk(j, n)
    for p, ns in adj.items():
        for n in ns:
            if frozenset((p, n)) not in used:
                walk(p, n)
    return chains


def snap_ends(chains, r: float):
    """Chain ends (junctions) closer than `r` become one corner, so a stub
    of a line doesn't leave a sliver; chains shorter than that between two
    corners that merged are dropped."""
    ends = np.array([q for p, _, _ in chains for q in (p[0], p[-1])])
    if not len(ends):
        return chains
    # greedy clustering, biggest crowds first
    from scipy.spatial import cKDTree

    tree = cKDTree(ends)
    nbrs = tree.query_ball_point(ends, r)
    owner = np.full(len(ends), -1)
    for i in np.argsort([-len(n) for n in nbrs]):
        if owner[i] >= 0:
            continue
        free = [j for j in nbrs[i] if owner[j] < 0]
        owner[free] = i
    centre = {i: ends[owner == i].mean(0) for i in np.unique(owner)}
    out = []
    for j, (p, a, b) in enumerate(chains):
        p = p.copy()
        o0, o1 = owner[2 * j], owner[2 * j + 1]
        p[0], p[-1] = centre[o0], centre[o1]
        length = np.linalg.norm(np.diff(p, axis=0), axis=1).sum()
        if o0 == o1 and length < 4 * r:
            continue
        out.append((p, a, b))
    return out


def simplify(pts: np.ndarray, eps: float) -> np.ndarray:
    """Douglas-Peucker, ends kept (a closed chain is split at its far point)."""
    if len(pts) < 3:
        return pts
    if np.allclose(pts[0], pts[-1]):
        far = int(np.argmax(np.linalg.norm(pts - pts[0], axis=1)))
        a = simplify(pts[: far + 1], eps)
        b = simplify(pts[far:], eps)
        return np.vstack([a[:-1], b])
    keep = np.zeros(len(pts), bool)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        i, j = stack.pop()
        if j <= i + 1:
            continue
        a, b = pts[i], pts[j]
        ab = b - a
        L = np.linalg.norm(ab)
        seg = pts[i + 1 : j]
        if L < 1e-9:
            d = np.linalg.norm(seg - a, axis=1)
        else:
            d = np.abs(ab[0] * (seg[:, 1] - a[1]) - ab[1] * (seg[:, 0] - a[0])) / L
        m = int(np.argmax(d))
        if d[m] > eps:
            keep[i + 1 + m] = True
            stack += [(i, i + 1 + m), (i + 1 + m, j)]
    return pts[keep]


def inside(points: np.ndarray, segs: np.ndarray) -> np.ndarray:
    """Even-odd test of points (n, 2) against segments (m, 2, 2)."""
    x, y = points[:, 0:1], points[:, 1:2]
    ax, ay = segs[:, 0, 0][None], segs[:, 0, 1][None]
    bx, by = segs[:, 1, 0][None], segs[:, 1, 1][None]
    cond = (ay > y) != (by > y)
    xi = ax + (y - ay) * (bx - ax) / np.where(by - ay == 0, 1e-12, by - ay)
    return (np.sum(cond & (x < xi), axis=1) % 2) == 1


# ------------------------------------------------------------ the camera


class Camera:
    """fit.project's camera: {az, el, dist, fov, dx, dy} looking at
    `target`, over a crop W x H shown k times its size."""

    def __init__(self, cam: dict, target, W: int, H: int, k: float) -> None:
        self.cam, self.W, self.H, self.k = dict(cam), int(W), int(H), k
        self.target = np.asarray(target, float)
        az, el = np.radians(cam["az"]), np.radians(cam["el"])
        self.eye = self.target + cam["dist"] * np.array(
            [np.sin(az) * np.cos(el), np.sin(el), -np.cos(az) * np.cos(el)])
        f = self.target - self.eye
        self.f = f / np.linalg.norm(f)
        r = np.cross(self.f, [0, 1, 0])
        self.r = r / np.linalg.norm(r)
        self.u = np.cross(self.r, self.f)
        self.s = 0.5 * H * k / np.tan(np.radians(cam["fov"]) / 2)

    def ray(self, x, y) -> np.ndarray:
        """World direction per image point (k-scaled pixels), scaled so its
        component along the view axis is 1."""
        x, y = np.asarray(x, float), np.asarray(y, float)
        a = (x - self.W * self.k / 2 - self.cam["dx"] * self.k) / self.s
        b = -(y - self.H * self.k / 2 - self.cam["dy"] * self.k) / self.s
        return self.f + a[..., None] * self.r + b[..., None] * self.u

    def point(self, x, y, z) -> np.ndarray:
        return self.eye + np.asarray(z, float)[..., None] * self.ray(x, y)


# --------------------------------------------------------------- facets


def fit_plane(P: np.ndarray):
    """Plane (n, d) with n.x = d through points, robustly; and its RMS."""
    w = np.ones(len(P))
    for _ in range(4):
        c = (P * w[:, None]).sum(0) / w.sum()
        Q = (P - c) * np.sqrt(w)[:, None]
        n = np.linalg.svd(Q, full_matrices=False)[2][-1]
        r = (P - c) @ n
        s = 1.4826 * np.median(np.abs(r)) + 1e-6
        w = 1.0 / np.maximum(1.0, np.abs(r) / (2.0 * s))
    return n, float(n @ c), float(np.sqrt(np.mean(((P - c) @ n) ** 2))), c


def facet_planes(L, world, eye=None, max_tilt: float = 78.0):
    """Each facet's plane (n, d, rms, centre) from the surface inside it;
    with `eye`, no plane turns more than `max_tilt` degrees from facing it
    (a plane nearly along the rays throws its corners far off)."""
    out = {}
    for i in range(int(L.max()) + 1):
        m = L == i
        core = nd.binary_erosion(m, iterations=2)
        if core.sum() < 12:
            core = m
        n, d, rms, c = fit_plane(world[core])
        if eye is not None:
            v = eye - c
            v /= np.linalg.norm(v)
            if n @ v < 0:
                n = -n
            cos = float(n @ v)
            lim = np.cos(np.radians(max_tilt))
            if cos < lim:
                p = n - cos * v
                p /= max(np.linalg.norm(p), 1e-12)
                n = lim * v + np.sqrt(1 - lim * lim) * p
                d = float(n @ c)
        out[i] = (n, d, rms, c)
    return out


def cap_tilt(planes, eye, max_tilt: float):
    """No plane turned further than `max_tilt` degrees from facing `eye`
    (turned about its centre)."""
    out = {}
    lim = np.cos(np.radians(max_tilt))
    for i, (n, d, rms, c) in planes.items():
        v = (eye - c) / np.linalg.norm(eye - c)
        n = n if n @ v > 0 else -n
        cos = float(n @ v)
        if cos < lim:
            p = n - cos * v
            p /= max(np.linalg.norm(p), 1e-12)
            n = lim * v + np.sqrt(1 - lim * lim) * p
        out[i] = (n, float(n @ c), rms, c)
    return out


def relight(planes, L, rgb, near, cam, max_turn: float):
    """Turns each facet's plane (about its centre) toward the normal that
    gives the brightness the render shows under the one light that best
    explains the render, by at most `max_turn` degrees."""
    lum = nd.median_filter(rgb.mean(2), size=5)
    ok = ~nd.binary_dilation(near, iterations=3)
    ids, y, N, w = [], [], [], []
    for i, (n, d, rms, c) in planes.items():
        m = (L == i) & ok
        if m.sum() < 30:
            continue
        nn = n if n @ (cam.eye - c) > 0 else -n
        ids.append(i)
        y.append(float(np.median(lum[m])))
        N.append(nn)
        w.append(np.sqrt(m.sum()))
    y, N, w = np.array(y), np.array(N), np.array(w)
    X = np.column_stack([np.ones(len(N)), N])
    coef, *_ = np.linalg.lstsq(X * w[:, None], y * w, rcond=None)
    a0, g = coef[0], coef[1:]
    b = np.linalg.norm(g)
    light = g / max(b, 1e-9)
    out = dict(planes)
    cmax = np.cos(np.radians(max_turn))
    for i, lum_i, n in zip(ids, y, N):
        t = float(np.clip((lum_i - a0) / max(b, 1e-9), -0.98, 0.98))
        p = n - (n @ light) * light
        if np.linalg.norm(p) < 1e-6:
            continue
        p /= np.linalg.norm(p)
        target = t * light + np.sqrt(1 - t * t) * p
        if target @ n < cmax:  # turn only part of the way
            axis = np.cross(n, target)
            axis /= max(np.linalg.norm(axis), 1e-12)
            ang = np.radians(max_turn)
            target = n * np.cos(ang) + np.cross(axis, n) * np.sin(ang) + axis * (axis @ n) * (1 - np.cos(ang))
        if target @ (cam.eye - planes[i][3]) <= 0.05:
            continue
        c = planes[i][3]
        out[i] = (target, float(target @ c), planes[i][2], c)
    return out, light


def lift(L, Z, cam: Camera, eps: float, weld: float, thick: float, snap: float, planes=None):
    """Every facet as one flat polygon (triangulated from its own corners
    only, nothing added inside) lifted into 3D, and the skirts along its
    edges."""
    import triangle as tr

    nlab = int(L.max()) + 1
    H, W = L.shape
    rows, cols = np.mgrid[0:H, 0:W]
    world = cam.point(cols + 0.5, rows + 0.5, Z)  # (H, W, 3) the depth model's surface
    if planes is None:
        planes = facet_planes(L, world, cam.eye)
    zr = {}
    pad = 0.03 * cam.cam["dist"] / 3
    for i in range(nlab):
        lo, hi = np.percentile(Z[L == i], [3, 97])
        zr[i] = (float(lo) - pad, float(hi) + pad)

    def depth_at(i: int, pts: np.ndarray) -> np.ndarray:
        n, d = planes[i][0], planes[i][1]
        ray = cam.ray(pts[:, 0], pts[:, 1])
        den = ray @ n
        z = (d - cam.eye @ n) / np.where(np.abs(den) < 1e-6, 1e-6, den)
        # never far off the facet's own range of depth
        return np.clip(z, *zr[i])

    chains = boundary_chains(L)
    chains = snap_ends(chains, snap)
    chains = [(simplify(p, eps), a, b) for p, a, b in chains]
    # Every facet stays one flat plane, and facets meeting at a crease share
    # their edge exactly. A plane seen through the camera has an inverse
    # depth that is affine in the ray's image coordinates, w = t . (1, a, b),
    # so all planes are solved together by least squares: each keeps close
    # to its own fit over its pixels, and the two facets of every crease
    # agree at its corners. A boundary is a crease unless the depth steps
    # there (one piece in front of another).
    def phi(pts):
        x, y = np.asarray(pts[:, 0], float), np.asarray(pts[:, 1], float)
        return np.column_stack([np.ones_like(x), (x - W / 2 - cam.cam["dx"] * cam.k) / cam.s,
                                -(y - H / 2 - cam.cam["dy"] * cam.k) / cam.s])

    def theta(i):
        n, d = planes[i][0], planes[i][1]
        return np.array([n @ cam.f, n @ cam.r, n @ cam.u]) / (d - n @ cam.eye)

    T0 = np.array([theta(i) for i in range(nlab)])
    lab_flat = L.ravel()
    Phi = phi(np.column_stack([cols.ravel() + 0.5, rows.ravel() + 0.5]))
    sys_n = 3 * nlab
    A = np.zeros((sys_n, sys_n))
    rhs = np.zeros(sys_n)
    for i in range(nlab):
        sel = lab_flat == i
        M = Phi[sel].T @ Phi[sel] / max(sel.sum(), 1) * np.sqrt(sel.sum())
        A[3 * i : 3 * i + 3, 3 * i : 3 * i + 3] += M
        rhs[3 * i : 3 * i + 3] += M @ T0[i]
    scale = float(np.median([np.sqrt((lab_flat == i).sum()) for i in range(nlab)]))
    crease = []
    for p, a_, b_ in chains:
        if a_ == BACKGROUND or b_ == BACKGROUND:
            continue
        za, zb = depth_at(a_, p), depth_at(b_, p)
        step = float(np.mean(np.abs(za - zb)))
        if step < weld:
            crease.append((p, a_, b_))
            F = phi(p)
            mu = 50.0 * scale / len(p)
            for f in F:
                ia, ib = 3 * a_, 3 * b_
                o = np.outer(f, f) * mu
                A[ia : ia + 3, ia : ia + 3] += o
                A[ib : ib + 3, ib : ib + 3] += o
                A[ia : ia + 3, ib : ib + 3] -= o
                A[ib : ib + 3, ia : ia + 3] -= o
    sol = np.linalg.solve(A + 1e-12 * np.eye(sys_n), rhs).reshape(nlab, 3)

    def depth_of(i, pts):
        z = 1.0 / np.maximum(phi(pts) @ sol[i], 1e-9)
        return np.clip(z, *zr[i])

    # corners: their depth on each facet, made one along creases
    touch: dict[tuple, dict[int, float]] = {}
    for p, a_, b_ in chains:
        for i in (a_, b_):
            if i == BACKGROUND:
                continue
            for q, zz in zip(map(tuple, np.round(p, 3)), depth_of(i, p)):
                touch.setdefault(q, {})[i] = float(zz)
    parent: dict = {}

    def find(x):
        while parent.setdefault(x, x) != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for p, a_, b_ in crease:
        for q in map(tuple, np.round(p, 3)):
            parent[find((q, a_))] = find((q, b_))
    welded: dict[tuple, dict[int, float]] = {}
    for q, by in touch.items():
        groups: dict = {}
        for i, z in by.items():
            groups.setdefault(find((q, i)), []).append((i, z))
        out = {}
        for g in groups.values():
            z = float(np.mean([t[1] for t in g]))
            for i, _ in g:
                out[i] = z
        welded[q] = out
    gaps = [abs(touch[q][i] - welded[q][i]) for q in touch for i in touch[q]]
    print(f"  {len(crease)} creases, {len(chains) - len(crease)} other edges; "
          f"corners moved to meet by {np.mean(gaps):.3f} on average, {np.max(gaps):.3f} at most")
    depth_at = depth_of

    facets = []  # (label, triangles (n,3,3))
    segs_of: dict[int, list] = {i: [] for i in range(nlab)}
    for p, a, b in chains:
        for i in (a, b):
            if i != BACKGROUND:
                segs_of[i].append(p)
    for i in range(nlab):
        verts: dict[tuple, int] = {}
        segs = []
        for p in segs_of[i]:
            ids = []
            for q in map(tuple, np.round(p, 3)):
                if q not in verts:
                    verts[q] = len(verts)
                ids.append(verts[q])
            segs += [(ids[j], ids[j + 1]) for j in range(len(ids) - 1) if ids[j] != ids[j + 1]]
        if len(verts) < 3 or not segs:
            continue
        V = np.array(list(verts.keys()), float)
        try:
            t = tr.triangulate({"vertices": V, "segments": np.array(segs)}, "p")
        except Exception:
            continue
        if "triangles" not in t:
            continue
        V2, T2 = t["vertices"], t["triangles"]
        S = np.array([[V[a], V[b]] for a, b in segs])
        keep = inside(V2[T2].mean(1), S)
        T2 = T2[keep]
        if not len(T2):
            continue
        z = np.empty(len(V2))
        own = depth_at(i, V2)
        for j, q in enumerate(map(tuple, np.round(V2, 3))):
            z[j] = welded.get(q, {}).get(i, own[j])
        P3 = cam.point(V2[:, 0], V2[:, 1], z)
        tris = P3[T2]
        nrm = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        # face the camera
        flip = np.sum(nrm * (cam.eye - tris.mean(1)), 1) < 0
        tris[flip] = tris[flip][:, ::-1]
        facets.append((i, tris))

    # skirts: where a facet's edge isn't welded to the one beside it, it
    # folds back along the rays to the one behind (or by `thick` on the
    # silhouette); one quad per straight run of the edge
    skirts = []
    for p, a, b in chains:
        strips = {a: [], b: []}
        if a == BACKGROUND or b == BACKGROUND:
            continue  # the silhouette: closed later, part by part (liftparts)
        for j in range(len(p) - 1):
            q0, q1 = tuple(np.round(p[j], 3)), tuple(np.round(p[j + 1], 3))
            w0, w1 = welded.get(q0, {}), welded.get(q1, {})
            za = (w0.get(a), w1.get(a)) if a != BACKGROUND else (None, None)
            zb = (w0.get(b), w1.get(b)) if b != BACKGROUND else (None, None)
            same = None not in za and None not in zb and abs(za[0] - zb[0]) < 1e-9 and abs(za[1] - zb[1]) < 1e-9
            if same:
                continue
            if None in za and None in zb:
                continue
            if None in zb or (None not in za and za[0] + za[1] <= zb[0] + zb[1]):
                near, far, side = za, zb, a
            else:
                near, far, side = zb, za, b
            if None in far:
                back = (near[0] + thick, near[1] + thick)
            else:
                back = (near[0] + min(max(far[0] - near[0], 0.0), thick),
                        near[1] + min(max(far[1] - near[1], 0.0), thick))
            if back[0] - near[0] < 1e-4 and back[1] - near[1] < 1e-4:
                continue
            A = cam.point(p[j, 0], p[j, 1], near[0])
            B = cam.point(p[j + 1, 0], p[j + 1, 1], near[1])
            C = cam.point(p[j + 1, 0], p[j + 1, 1], back[1])
            D = cam.point(p[j, 0], p[j, 1], back[0])
            # outward: away from the near facet, i.e. to the image-right of
            # the chain for its left label, image-left for its right one
            dx, dy = p[j + 1] - p[j]
            out = (-dy) * cam.r + dx * (-cam.u)
            if side == b:
                out = -out
            quad = np.array([[A, B, C], [A, C, D]])
            nrm = np.cross(quad[0, 1] - quad[0, 0], quad[0, 2] - quad[0, 0])
            if nrm @ out < 0:
                quad = quad[:, ::-1]
            strips[side].append(quad)
        for side, qs in strips.items():
            if qs:
                skirts.append((side, b if side == a else a, np.concatenate(qs)))
    return facets, skirts, planes


def shade_fit(L, planes, rgb, near, cam):
    """How well one light explains the render's facet brightness with these
    facet planes: lum ~ a + b * (n . light), least squares; (R2, light)."""
    lum = nd.median_filter(rgb.mean(2), size=5)
    ok = ~nd.binary_dilation(near, iterations=3)
    rows, cols, ns, ws = [], [], [], []
    ys, xs = [], []
    for i, (n, d, *_) in planes.items():
        m = (L == i) & ok
        if m.sum() < 30:
            continue
        nn = n if n @ (cam.eye - cam.target) > 0 else -n
        rows.append(float(np.median(lum[m])))
        ns.append(nn)
        ws.append(np.sqrt(m.sum()))
    y = np.array(rows)
    X = np.column_stack([np.ones(len(ns)), np.array(ns)])
    w = np.array(ws)
    coef, *_ = np.linalg.lstsq(X * w[:, None], y * w, rcond=None)
    pred = X @ coef
    r2 = 1 - np.sum(w * (y - pred) ** 2) / np.sum(w * (y - np.average(y, weights=w)) ** 2)
    light = coef[1:] / max(np.linalg.norm(coef[1:]), 1e-9)
    return float(r2), light


# ----------------------------------------------------------------- review


def render(tris, chart, cam: Camera, W, H, k, light=None):
    import fit
    from fit import clay, raster

    if light is not None:
        fit.LIGHT = np.asarray(light, float) / np.linalg.norm(light)

    P = tris
    n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    normals = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    Q = P - cam.eye
    cz = Q @ cam.f
    sx = W * k / 2 + cam.s * (Q @ cam.r) / cz + cam.cam["dx"] * k
    sy = H * k / 2 - cam.s * (Q @ cam.u) / cz + cam.cam["dy"] * k
    front = np.sum(normals * (cam.eye - P.mean(1)), 1) > 0
    tid, zbuf = raster(sx[front], sy[front], cz[front], int(W * k), int(H * k))
    keep = np.nonzero(front)[0]
    tid = np.where(tid >= 0, keep[np.maximum(tid, 0)], -1)
    return clay(tid, zbuf, normals, chart)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("sheet")
    ap.add_argument("boss")
    ap.add_argument("--depth", required=True, help="depth.py's output for the clay crop")
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--k", type=float, default=2.0)
    ap.add_argument("--az", type=float, default=22.0)
    ap.add_argument("--el", type=float, default=12.0)
    ap.add_argument("--fov", type=float, default=20.0)
    ap.add_argument("--height", type=float, default=10.0)
    ap.add_argument("--relief", type=float, default=None, help="visible depth range, units (default from the side view)")
    ap.add_argument("--pct", type=float, default=86.0, help="top-hat percentile for the white lines")
    ap.add_argument("--eps", type=float, default=1.0, help="outline simplification, crop pixels")
    ap.add_argument("--snap", type=float, default=2.5, help="corners closer than this merge, crop pixels")
    ap.add_argument("--shade-edges", action="store_true", help="also cut along steps in the shading")
    ap.add_argument("--weld", type=float, default=0.18, help="facets closer than this in depth share an edge")
    ap.add_argument("--thick", type=float, default=0.8, help="depth of a silhouette edge's skirt")
    ap.add_argument("--no-depth-edges", action="store_true")
    ap.add_argument("--relight", type=float, default=20.0, help="turn facets toward the shading, at most degrees")
    ap.add_argument("--tilt", type=float, default=65.0, help="no facet turns further from facing the camera, degrees")
    a = ap.parse_args()
    from fit import runs_mask

    ref = json.loads((HERE / "ref" / f"{a.boss}.json").read_text())
    v = ref["clay"]
    W, H = v["size"]
    k = a.k
    x0, y0, x1, y1 = v["box"]
    rgb = np.asarray(Image.open(a.sheet).convert("RGB").crop((x0, y0, x1, y1))
                     .resize((int(W * k), int(H * k)), Image.BICUBIC), float) / 255
    hint = runs_mask(v["mask"], W, H, k)
    disp = np.load(a.depth)
    if disp.shape != hint.shape:
        disp = np.asarray(Image.fromarray(disp.astype(np.float32)).resize(hint.shape[::-1], Image.BICUBIC))
    mask = silhouette(disp, hint)

    # scale the relative depth: the boss `height` tall at distance `dist`,
    # its visible surface `relief` deep
    ys, xs = np.nonzero(mask)
    h_px = ys.max() - ys.min() + 1
    s = 0.5 * H * k / np.tan(np.radians(a.fov) / 2)
    dist = a.height * s / h_px
    relief = a.relief
    if relief is None:
        wide = ref.get("front", {}).get("width", a.height)
        deep = ref.get("left", ref.get("right", {})).get("width", a.height * 0.6)
        az = np.radians(a.az)
        relief = max(deep * np.cos(az), wide * np.sin(az))
    d_lo, d_hi = np.percentile(disp[mask], [2, 98])

    def depth(relief: float) -> np.ndarray:
        z_far, z_near = dist + relief / 2, dist - relief / 2
        A = (1 / z_near - 1 / z_far) / (d_hi - d_lo)
        B = 1 / z_far - A * d_lo
        return 1.0 / np.maximum(A * disp + B, 1e-6)

    Z = depth(relief)
    unit = dist / s
    cam = Camera({"az": a.az, "el": a.el, "dist": dist, "fov": a.fov, "dx": 0.0, "dy": 0.0},
                 (0.0, 0.0, 0.0), W, H, k)
    print(f"{a.boss}: camera distance {dist:.2f}, relief {relief:.2f}, {unit:.4f} units a pixel")

    lines = white_lines(rgb, mask, k, a.pct)
    # corrective cuts drawn by hand where the sheet's lines are too faint
    # or broken (ref/<id>.json clay.cuts: polylines in crop pixels)
    if v.get("cuts"):
        cut_img = Image.new("L", (lines.shape[1], lines.shape[0]), 0)
        dr = ImageDraw.Draw(cut_img)
        for line in v["cuts"]:
            dr.line([(x * k, y * k) for x, y in line], fill=255, width=1)
        lines = lines | (np.asarray(cut_img) > 0)
        print(f"  {len(v['cuts'])} corrective cuts")
    edges = np.zeros_like(mask) if a.no_depth_edges else depth_edges(Z, mask, unit)
    outline = mask & ~nd.binary_erosion(mask)
    lines = extend(lines, lines | edges | outline | ~mask, reach=10 * k, back=int(5 * k))
    if not a.no_depth_edges:
        edges = extend(edges, lines | edges | outline | ~mask, reach=8 * k, back=int(5 * k))
    shade = np.zeros_like(mask)
    if a.shade_edges:
        shade = shading_edges(rgb, mask, lines | edges, k)
        shade = extend(shade, lines | edges | shade | outline | ~mask, reach=6 * k, back=int(4 * k))
    L = regions(mask, lines | edges | shade, min_area=int(14 * k * k))
    rows, cols = np.mgrid[0 : L.shape[0], 0 : L.shape[1]]
    L = split_planes(L, cam.point(cols + 0.5, rows + 0.5, nd.gaussian_filter(Z, 1.0)), 0.035 * a.height / 10,
                     int(30 * k * k), np.random.default_rng(1))
    nlab = int(L.max()) + 1
    # how deep: the relief whose facets the render's shading agrees with best
    if a.relief is None:
        best = None
        for f in (0.6, 0.8, 1.0, 1.25, 1.55, 1.9, 2.3):
            Zf = depth(relief * f)
            pl = facet_planes(L, cam.point(cols + 0.5, rows + 0.5, Zf), cam.eye, a.tilt)
            r2, _ = shade_fit(L, pl, rgb, lines | edges, cam)
            if best is None or r2 > best[0]:
                best = (r2, relief * f)
        relief = best[1]
        Z = depth(relief)
        print(f"  relief from the shading: {relief:.2f} (R2 {best[0]:.3f})")
    planes = facet_planes(L, cam.point(cols + 0.5, rows + 0.5, Z), cam.eye, a.tilt)
    light = None
    if a.relight > 0:
        planes, light = relight(planes, L, rgb, lines | edges, cam, a.relight)
        planes = cap_tilt(planes, cam.eye, a.tilt)
    facets, skirts, planes = lift(L, Z, cam, a.eps * k, a.weld * a.height / 10, a.thick * a.height / 10,
                                  snap=a.snap * k, planes=planes)
    r2, light = shade_fit(L, planes, rgb, lines | edges, cam)
    print(f"  shading explained by one light: R2 {r2:.3f}, light {np.round(light, 2).tolist()}")
    tris = np.concatenate([t for _, t in facets] + [t for _, _, t in skirts])
    chart = np.concatenate([np.full(len(t), i) for i, t in facets] +
                           [np.full(len(t), nlab + j) for j, (_, _, t) in enumerate(skirts)])
    print(f"  {nlab} facets, {sum(len(t) for _, t in facets)} facet "
          f"triangles, {sum(len(t) for _, _, t in skirts)} skirt triangles")

    # boss space: feet on y = 0, centred on x and z; the camera moves along
    q = tris.reshape(-1, 3)
    shift = -np.array([(q[:, 0].min() + q[:, 0].max()) / 2, q[:, 1].min(), (q[:, 2].min() + q[:, 2].max()) / 2])
    tris = tris + shift
    cam = Camera(cam.cam, cam.target + shift, W, H, k)

    a.out.mkdir(parents=True, exist_ok=True)
    img, e = render(tris, chart, cam, W, H, k, light)
    over = img.copy()
    lt = nd.binary_dilation(lines, iterations=1)
    over[lt] = over[lt] * 0.2 + np.array([1.0, 0.85, 0.0]) * 0.8
    sheet = (rgb * 255).astype(np.uint8)
    lab_img = np.zeros((*L.shape, 3))
    rng = np.random.default_rng(3)
    pal = rng.uniform(0.25, 1.0, (nlab + 1, 3))
    lab_img[L >= 0] = pal[L[L >= 0]]
    lab_img[lines] = 1.0
    lab_img[edges] = [1.0, 0.2, 0.2]
    lab_img[shade] = [0.2, 1.0, 0.4]
    near = nd.distance_transform_edt(~e) <= 2 * k
    near_ref = nd.distance_transform_edt(~lines) <= 2 * k
    recall = (lines & near).sum() / max(lines.sum(), 1)
    precision = (e & near_ref).sum() / max(e.sum(), 1)
    tiles = [Image.fromarray(sheet), Image.fromarray((lab_img * 255).astype(np.uint8)),
             Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)),
             Image.fromarray((np.clip(over, 0, 1) * 255).astype(np.uint8))]
    w, h = tiles[0].size
    board = Image.new("RGB", (w * 2, h * 2), (20, 20, 24))
    for i, t in enumerate(tiles):
        board.paste(t, ((i % 2) * w, (i // 2) * h))
    ImageDraw.Draw(board).text((w + 6, h + 4), f"sheet lines on a model edge {recall:.0%}, "
                               f"model edges on a sheet line {precision:.0%}", fill=(255, 255, 255))
    board.save(a.out / f"lift_{a.boss}.png")
    print(f"  sheet lines within 2 px of a model edge: {recall:.1%}; model edges on a sheet line: {precision:.1%}")

    # turned views, to see the depth
    views = []
    for daz, del_ in ((-22.0, 0.0), (0.0, 0.0), (25.0, 8.0), (-60.0, 10.0)):
        c2 = Camera(dict(cam.cam, az=cam.cam["az"] + daz, el=cam.cam["el"] + del_), cam.target, W, H, k)
        im2, _ = render(tris, chart, c2, W, H, k, light)
        views.append(Image.fromarray((np.clip(im2, 0, 1) * 255).astype(np.uint8)))
    board2 = Image.new("RGB", (w * 2, h * 2))
    for i, t in enumerate(views):
        board2.paste(t, ((i % 2) * w, (i // 2) * h))
    board2.save(a.out / f"lift_{a.boss}_turned.png")
    np.savez_compressed(a.out / f"lift_{a.boss}.npz", tris=tris.astype(np.float32), chart=chart, labels=L,
                        skirt_side=np.array([sd for sd, _, _ in skirts], int),
                        skirt_other=np.array([o for _, o, _ in skirts], int),
                        camera=json.dumps(dict(cam.cam, target=cam.target.tolist(), W=W, H=H, k=k)))


if __name__ == "__main__":
    main()
