"""Make traced cells safe for the game's mesh code.

Each cell outline (strip pixels) is made simple, simplified, lifted onto its
facet's plane, and checked with Python copies of the game's own inset and
ear clipping (src/shared/Mesh/Polygon.luau), so the runtime never meets a
shape it cannot tile. The bevel is shrunk until its inset stays inside the
cell, or dropped.
"""
import numpy as np
from shapely.geometry import Polygon, MultiPolygon, GeometryCollection
from shapely.validation import make_valid
import cam

LINE_HALF_PX = 1.15


def basis(n):
    n = np.asarray(n, float)
    ref = np.array([0, 1, 0.]) if abs(n[1]) < 0.9 else np.array([1, 0, 0.])
    u = np.cross(ref, n); u /= np.linalg.norm(u)
    v = np.cross(n, u)
    return u, v


def area2(q):
    x, y = q[:, 0], q[:, 1]
    return float(np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y))


def _cross(o, a, b):
    return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])


def earclip(pts):
    """Same as Polygon.triangulate; returns (triangles, stuck)."""
    n = len(pts)
    idx = list(range(n))
    tris = []
    guard = 0
    stuck = False
    while len(idx) > 3 and guard < n * n:
        guard += 1
        m = len(idx)
        clipped = False
        for k in range(m):
            ia, ib, ic = idx[(k - 1) % m], idx[k], idx[(k + 1) % m]
            a, b, c = pts[ia], pts[ib], pts[ic]
            if _cross(a, b, c) > 1e-9:
                ear = True
                for j in idx:
                    if j in (ia, ib, ic):
                        continue
                    p = pts[j]
                    if _cross(a, b, p) >= -1e-9 and _cross(b, c, p) >= -1e-9 and _cross(c, a, p) >= -1e-9:
                        ear = False
                        break
                if ear:
                    tris.append((ia, ib, ic))
                    idx.pop(k)
                    clipped = True
                    break
        if not clipped:
            stuck = True
            break
    for k in range(1, len(idx) - 1):
        tris.append((idx[0], idx[k], idx[k + 1]))
    return tris, stuck


def inset(q, d, cap):
    """Same as Polygon.inset (q anticlockwise)."""
    n = len(q)
    out = np.empty_like(q)
    for i in range(n):
        prev, cur, nxt = q[i - 1], q[i], q[(i + 1) % n]
        e1, e2 = cur - prev, nxt - cur
        l1, l2 = np.linalg.norm(e1), np.linalg.norm(e2)
        if l1 < 1e-9 or l2 < 1e-9:
            out[i] = cur
            continue
        e1, e2 = e1 / l1, e2 / l2
        n1 = np.array([-e1[1], e1[0]]); n2 = np.array([-e2[1], e2[0]])
        m = n1 + n2
        if np.linalg.norm(m) < 1e-6:
            m = n1
        m = m / np.linalg.norm(m)
        along = d / max(m @ n1, 0.25)
        out[i] = cur + m * min(along, cap)
    return out


def tidy(q, min_edge, min_turn=0.02):
    """Drop repeated corners and corners that barely turn."""
    pts = list(q)
    changed = True
    while changed and len(pts) > 3:
        changed = False
        for i in range(len(pts)):
            a, b, c = pts[i - 1], pts[i], pts[(i + 1) % len(pts)]
            ab, bc = b - a, c - b
            lab, lbc = np.linalg.norm(ab), np.linalg.norm(bc)
            if lab < min_edge or lbc < 1e-9 or abs(_cross(a, b, c)) / (lab * lbc + 1e-12) < min_turn:
                pts.pop(i)
                changed = True
                break
    return np.array(pts)


def simple_parts(uv, min_area):
    p = Polygon(uv)
    if not p.is_valid:
        p = make_valid(p)
    parts = []
    def walk(g):
        if isinstance(g, Polygon):
            if g.area >= min_area:
                parts.append(Polygon(g.exterior))
        elif isinstance(g, (MultiPolygon, GeometryCollection)):
            for h in g.geoms:
                walk(h)
    walk(p)
    out = []
    for g in parts:
        g = g.simplify(0.45, preserve_topology=True)
        if g.is_valid and g.area >= min_area:
            out.append(np.array(g.exterior.coords)[:-1])
    return out


def cell_tiles(uv, n, c, min_area=10, bevel=True):
    """Clean tiles for one traced cell: list of (bevel, xyz corners)."""
    n = np.asarray(n, float)
    u, v = basis(n)
    tiles = []
    for ring in simple_parts(uv, min_area):
        P = cam.on_plane(ring[:, 0], ring[:, 1], n, c)
        if not np.all(np.isfinite(P)) or np.any(cam.EYE[2] - P[:, 2] < 0.5):
            continue
        q = np.stack([P @ u, P @ v], 1)
        if area2(q) < 0:
            P, q = P[::-1], q[::-1]
        depth = float(cam.EYE[2] - P[:, 2].mean())
        px = depth / cam.F  # studs per strip pixel at this depth
        keep = tidy(q, 0.3 * px)
        if len(keep) < 3:
            continue
        # tidy() kept a subset of the corners in order: find them again
        sel = [int(np.argmin(np.linalg.norm(q - k, axis=1))) for k in keep]
        P, q = P[sel], q[sel]
        if area2(q) <= 0:
            continue
        _, stuck = earclip(q)
        if stuck:
            continue
        outer = Polygon(q)
        if not outer.is_valid:
            continue
        b = LINE_HALF_PX * px if bevel else 0.0
        for _ in range(4 if bevel else 0):
            inner = inset(q, b, 3 * b)
            ip = Polygon(inner)
            if ip.is_valid and area2(inner) > 0 and outer.buffer(1e-7).contains(ip) and not earclip(inner)[1]:
                break
            b *= 0.5
        else:
            b = 0.0 if bevel else b
        tiles.append((b, P))
    return tiles
