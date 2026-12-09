"""Traced outline lines -> thin ribbons of mesh lying on the scene.

The line mask is thinned to one-pixel centre lines, traced into polylines and
simplified. Each polyline vertex is lifted onto the nearest surface around it
(an outline on an object's edge belongs to the object in front) and pulled a
hair toward the eye along its own ray, so the ribbon projects onto exactly
the traced pixels and sits just in front of the surface. Lines that run into
the strip's edge carry on straight beyond it.
"""
import numpy as np, cv2
from scipy import ndimage
from skimage.morphology import skeletonize
import cam, cells as C

HALF_PX = 1.15          # half an outline's width where none is measured
NB = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]


RING = [(-1, 0), (-1, 1), (0, 1), (1, 1), (1, 0), (1, -1), (0, -1), (-1, -1)]


def trace(sk):
    """Polylines (lists of (row, col)) along a one-pixel skeleton. A pixel is
    a node (line end or junction) when its ring of 8 neighbours does not
    cross the line exactly twice, so diagonal stair-steps stay one line."""
    sk = np.pad(sk.astype(bool), 1)
    H, W = sk.shape
    ring = np.stack([np.roll(np.roll(sk, -dr, 0), -dc, 1) for dr, dc in RING], 0).astype(np.int8)
    cross = np.abs(np.diff(np.concatenate([ring, ring[:1]], 0), axis=0)).sum(0) // 2
    node = sk & (cross != 2)
    visited = np.zeros_like(sk)

    def step_from(cur, prev, start_node):
        # unvisited line pixels first, 4-neighbours before diagonals
        r, c = cur
        best = None
        for dr, dc in ((-1, 0), (0, 1), (1, 0), (0, -1), (-1, 1), (1, 1), (1, -1), (-1, -1)):
            q = (r + dr, c + dc)
            if not sk[q] or q == prev or q == start_node:
                continue
            if node[q]:
                if best is None:
                    best = q
                continue
            if not visited[q]:
                return q
        return best

    def walk(start, first):
        path = [start, first]
        visited[first] = True
        prev, cur = start, first
        while not node[cur]:
            nxt = step_from(cur, prev, start if len(path) <= 2 else None)
            if nxt is None:
                break
            if not node[nxt]:
                visited[nxt] = True
            path.append(nxt)
            prev, cur = cur, nxt
        return path

    paths = []
    for r, c in zip(*np.nonzero(node)):
        for dr, dc in RING:
            q = (r + dr, c + dc)
            if sk[q] and not node[q] and not visited[q]:
                paths.append(walk((r, c), q))
    for r, c in zip(*np.nonzero(sk & ~node & ~visited)):
        if visited[r, c]:
            continue
        visited[r, c] = True
        a = walk((r, c), (r, c)) if False else None
        # a loop: walk both ways from here
        ns = [(r + dr, c + dc) for dr, dc in RING if sk[r + dr, c + dc] and not visited[r + dr, c + dc]]
        if not ns:
            continue
        p1 = walk((r, c), ns[0])
        paths.append(p1)
    return [[(r - 1, c - 1) for r, c in p] for p in paths]


def simplify(path, eps=0.75):
    pts = np.array([(c + 0.5, r + 0.5) for r, c in path], np.float32)
    if len(pts) < 3:
        return pts
    closed = np.allclose(pts[0], pts[-1])
    ap = cv2.approxPolyDP(pts.reshape(-1, 1, 2), eps, closed)[:, 0, :]
    if closed:
        ap = np.vstack([ap, ap[:1]])
    return ap


def length(p):
    return float(np.sum(np.linalg.norm(np.diff(p, axis=0), axis=1))) if len(p) > 1 else 0.0


def extend_at_edges(polys, reach_px=220, near=4.0, bottom=475, floor_row=300):
    """Floor joints that run into the strip's bottom edge (or its sides,
    below floor_row) carry on straight past it, along the direction of their
    last ~10 pixels, by up to reach_px. Above the strip the invented storeys
    have outlines of their own."""
    def at_edge(q):
        return (q[1] > bottom - near or ((q[0] < near or q[0] > 1624 - near) and q[1] > floor_row))
    out = []
    for p in polys:
        if len(p) < 2 or length(p) < 10:
            out.append(p)
            continue
        for flip in (False, True):
            if flip:
                p = p[::-1]
            q = p[-1]
            if at_edge(q):
                k = len(p) - 2
                while k > 0 and np.linalg.norm(p[k] - q) < 10:
                    k -= 1
                d = q - p[k]
                nd = d / max(np.linalg.norm(d), 1e-9)
                outward = ((q[0] < near and nd[0] < -0.35) or (q[0] > 1624 - near and nd[0] > 0.35)
                           or (q[1] > bottom - near and nd[1] > 0.35))
                if np.linalg.norm(d) >= 4 and outward:
                    p = np.vstack([p, (q + d / np.linalg.norm(d) * reach_px)[None]])
        out.append(p[::-1].copy())
    return out


def depth_map(facets, fid):
    """Per canvas pixel: distance (along -z) to the facet painted there."""
    Hc, Wc = fid.shape
    vv, uu = np.mgrid[0:Hc, 0:Wc].astype(np.float64)
    uu = uu + 0.5 - C.OX
    vv = vv + 0.5 - C.OY
    d = np.full((Hc, Wc), np.inf)
    for i, f in enumerate(facets):
        m = fid == i
        if not m.any():
            continue
        P = cam.on_plane(uu[m], vv[m], f.n, f.c)
        dd = cam.EYE[2] - P[:, 2]
        bad = ~np.isfinite(dd) | (dd < 0.5) | (dd > 160)
        a = f.kw.get('anchor')
        if bad.any():
            dd[bad] = (cam.EYE[2] - a) if a is not None else 50.0
        d[m] = dd
    return d


def _cross2(a, b):
    return a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]


def _strip(q, depth, color_img, caps=(False, False), half=None):
    """One ribbon (or a few, if some stretches would fold over) along q.
    caps: push the first / last point out by half the width, so two strips
    meeting at a sharp corner close it instead of leaving a notch.
    half: each point's half width in pixels (default HALF_PX)."""
    m = len(q)
    if m < 2:
        return []
    q = q.astype(float).copy()
    half = np.full(m, HALF_PX) if half is None else np.asarray(half, float)
    for end, on in ((0, caps[0]), (m - 1, caps[1])):
        if on:
            nb = q[1] if end == 0 else q[m - 2]
            t = q[end] - nb
            if np.linalg.norm(t) > 1e-6:
                q[end] = q[end] + t / np.linalg.norm(t) * half[end]
    dd = depth * 0.996 - 0.01
    Lp, Rp = [], []
    for i in range(m):
        a = q[max(i - 1, 0)]; b = q[min(i + 1, m - 1)]
        t = b - a
        t = t / np.linalg.norm(t) if np.linalg.norm(t) > 1e-6 else np.array([1.0, 0.0])
        nrm = np.array([-t[1], t[0]])
        w = half[i]
        if 0 < i < m - 1:
            t1 = q[i] - q[i - 1]
            if np.linalg.norm(t1) > 1e-6:
                t1 = t1 / np.linalg.norm(t1)
                w = half[i] / max(float(nrm @ np.array([-t1[1], t1[0]])), 0.5)
        Lp.append(q[i] + nrm * w)
        Rp.append(q[i] - nrm * w)
    Lp, Rp = np.array(Lp), np.array(Rp)
    # a stretch is the triangles (L, R, R') and (L, R', L'); seen from the
    # eye both must wind anticlockwise, which on screen (y down) is a
    # negative cross product. Orient by the majority, then leave out any
    # stretch that folds over (inside a tight bend)
    def signs(Lp, Rp):
        return (_cross2(Rp[:-1] - Lp[:-1], Rp[1:] - Lp[:-1]),
                _cross2(Rp[1:] - Lp[:-1], Lp[1:] - Lp[:-1]))
    s1, s2 = signs(Lp, Rp)
    if (np.sign(s1) + np.sign(s2)).sum() > 0:
        Lp, Rp = Rp, Lp
        s1, s2 = signs(Lp, Rp)
    good = (s1 < -0.02) & (s2 < -0.02)
    cols = None
    if color_img is not None:
        pts = np.floor(q).astype(int)
        pts[:, 0] = pts[:, 0].clip(2, 1621); pts[:, 1] = pts[:, 1].clip(2, 481)
        cols = []
        for x, y in pts:
            win = color_img[y - 2:y + 3, x - 2:x + 3].reshape(-1, 3)
            cols.append(win[np.argmax(win.sum(1))])
        cols = np.array(cols)
        if len(cols) >= 3:
            sm = cols.copy()
            sm[1:-1] = np.median(np.stack([cols[:-2], cols[1:-1], cols[2:]]), 0)
            cols = sm
    out = []
    k = 0
    while k < m - 1:
        if not good[k]:
            k += 1
            continue
        e = k
        while e < m - 1 and good[e]:
            e += 1
        idx = slice(k, e + 1)  # points k..e, stretches k..e-1
        L = np.array([cam.at_depth(*xy, z) for xy, z in zip(Lp[idx], dd[idx])])
        R = np.array([cam.at_depth(*xy, z) for xy, z in zip(Rp[idx], dd[idx])])
        out.append((None if cols is None else cols[idx], L, R, q[idx]))
        k = e
    return out


def ribbons(polys, near_depth, color_img=None, min_len=3.0, width_img=None):
    """Ribbon corner pairs (left, right) in 3D for each polyline, split where
    a vertex has no surface near it (open sky). width_img (strip pixels)
    gives the half width at each point; without it every ribbon is
    2 * HALF_PX wide."""
    Hc, Wc = near_depth.shape
    out = []
    for p in polys:
        n = len(p)
        if n < 2:
            continue
        # densify long segments so a ribbon follows the surfaces under it
        dense = [p[0]]
        for k in range(1, n):
            seg = p[k] - p[k - 1]
            m = int(np.ceil(np.linalg.norm(seg) / 24.0))
            for j in range(1, m + 1):
                dense.append(p[k - 1] + seg * (j / m))
        p = np.array(dense)
        n = len(p)
        cu = np.clip(np.floor(p[:, 0] + C.OX).astype(int), 0, Wc - 1)
        cv_ = np.clip(np.floor(p[:, 1] + C.OY).astype(int), 0, Hc - 1)
        d = near_depth[cv_, cu]
        good = np.isfinite(d)
        runs, cur = [], []
        for k in range(n):
            if good[k]:
                cur.append(k)
            elif cur:
                runs.append(cur); cur = []
        if cur:
            runs.append(cur)
        for run in runs:
            # drop repeated points, which have no direction
            keep = [run[0]]
            for k in run[1:]:
                if np.linalg.norm(p[k] - p[keep[-1]]) > 0.3:
                    keep.append(k)
            if len(keep) < 2 or length(p[keep]) < min_len:
                continue
            # split at sharp turns: a mitred corner there folds the strip
            # over itself, and the folded part faces away from the eye
            half = None
            if width_img is not None:
                xs = np.clip(np.floor(p[keep, 0]).astype(int), 0, width_img.shape[1] - 1)
                ys = np.clip(np.floor(p[keep, 1]).astype(int), 0, width_img.shape[0] - 1)
                half = width_img[ys, xs]
            start = 0
            for k in range(1, len(keep) - 1):
                t0 = p[keep[k]] - p[keep[k - 1]]
                t1 = p[keep[k + 1]] - p[keep[k]]
                if (t0 @ t1) / (np.linalg.norm(t0) * np.linalg.norm(t1)) < 0.3:
                    out.extend(_strip(p[keep[start:k + 1]], d[keep[start:k + 1]], color_img, (start > 0, True),
                                      None if half is None else half[start:k + 1]))
                    start = k
            out.extend(_strip(p[keep[start:]], d[keep[start:]], color_img, (start > 0, False),
                              None if half is None else half[start:]))
    return out
