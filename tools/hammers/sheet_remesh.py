#!/usr/bin/env python3
"""The 39 reference-sheet hammers with their own Meshy heads, cleaned, on
the kit's handle and painted the kit's way.

Requests: "Uss the basic hammer you make as a reference as to how the meshy
hammer models should be remodelled to be simpler and without artifacts,
while still keeping the details", and then "for the hammers, you changed
the shape of the complex decor too much".

The head is Meshy's own (meshy_img/<id>/model.glb, image to 3D from the
sheet's crop), so every swirl, gear, wing and crest keeps the sheet's
shape. It is cleaned:

  cut        at the head's underside: Meshy's handle and gem cup go (the
             kit's handle and the game's socket take their place) and the
             cut is closed flat;
  mirrored   its front half (the side Meshy modelled from the picture) onto
             the back, so the back is no guess;
  flattened  near-flat patches (faces within FLAT degrees of the patch, at
             least FLAT_AREA stud^2 in all) laid in one plane each, so
             blocks, plates and gear faces come out crisp;
  smoothed   the rest (curves: swirls, wings, petals) by a few Taubin
             steps, which take out Meshy's lumps without shrinking it.

It is painted as the basic hammer is (hammerkit.paint): every texel takes
the region (the head's stone, gold trim, accents, gems, dark) whose paint
is nearest the colour Meshy painted there, smoothed over its neighbours;
the region's ramp, light convex edges and dark creases as the kit paints
them, a dark line where two regions meet, and Meshy's own light and shade
within a region kept as a mild detail (its painted grooves, rivets and
worn edges). Gems glow whole where the material glows.

  python3 tools/hammers/sheet_remesh.py [ids...]   review sheets, out/sheet_remesh_<k>.png
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent / "bosses"), str(HERE.parent / "maps")]
import hammerkit as kit  # noqa: E402
import meshy_import as mi  # noqa: E402
from hammerkit import ACCENT, ACCENT2, DARK, GEM, GEM2, HANDLE, HEAD, SHAFT, SIZE, SOCKET, TRIM, region_of, tag  # noqa: E402
from paint import _fill, finish  # noqa: E402

OUT = HERE / "out"
HEADS = OUT / "sheet_heads"  # cleaned heads, one .npz each
IMG = HERE / "meshy_img"
HEAD_LENGTH = 2.5  # the head end to end, studs, as meshy_import makes Meshy's
FLAT, FLAT_AREA = 14.0, 0.02
TAUBIN = 6
REGIONS = (HEAD, TRIM, ACCENT, ACCENT2, GEM2, DARK)  # a texel's choices (if the design paints them)
SMOOTH_K = 48  # neighbours a texel's region is voted among
ISLAND = 0.008  # stud^2: a region's specks smaller than this go to the region round them
MESHY = 2  # tag bit: a triangle of Meshy's (its region comes from Meshy's colours)
WRAP = 4  # tag bit: the handle's shaft, coloured by Meshy's shaft wrapped round it again and again
HANDLE_REGIONS = (SHAFT, TRIM, DARK)  # a handle texel's choices
SOCKET_REGIONS = (TRIM, GEM, SHAFT, DARK)  # a socket texel's (previews)
FLOATER = 0.02  # stud^2: loose bits of Meshy's head smaller than this go
HANDLE_R = 0.34  # studs: a piece below the head reaching this near the handle's line is Meshy's handle
SOCKET_REACH = 0.62  # studs from the handle's line: further out, what hangs there is the head's
# broken details of Meshy's heads cut away (zones, see inside()), and the kit
# parts built in their place (a function adding them to a kit.Mesh)
CUTAWAY: dict[str, list[dict]] = {}
PRESS: dict[str, list[dict]] = {}
PARTS: dict = {}


def _shadow_parts(m) -> None:
    """Meshy cut the shadow hammer's slash right through its head (a hole
    with shards in it): a block fills it a little below the head's front
    and back, so the slash reads as a groove with its violet shards in it,
    as on the sheet."""
    x0, x1, y, z0, z1 = -0.56, 0.5, 0.6, -0.32, 0.42
    c = np.array([[x, sy * y, z] for x in (x0, x1) for sy in (-1, 1) for z in (z0, z1)])
    mid = c.mean(0)
    for ax in range(3):
        for side in (0, 1):
            q = c[np.isclose(c[:, ax], (c[:, ax].min(), c[:, ax].max())[side])]
            o = q.mean(0)
            ang = np.arctan2(*(np.delete(q - o, ax, 1).T))
            kit._face(m, q[np.argsort(ang)], mid, tag(HEAD))


PARTS["shadowhammer"] = _shadow_parts


def _arcane_parts(m) -> None:
    """The arcane hammer's diamond, which Meshy's paint lost into the head:
    a raised diamond frame with a small diamond in it on the front and back
    faces (unlit: it is not round)."""
    s, w, depth = 0.27, 0.06, 0.03
    P = np.array([[0.0, s], [s, 0.0], [0.0, -s], [-s, 0.0]])
    for sy in (1, -1):
        centre, normal = (0.0, sy * 0.466, 0.02), (0.0, sy, 0.0)
        for i in range(4):
            a, b = P[i], P[(i + 1) % 4]
            d = (b - a) / np.linalg.norm(b - a)
            a, b = a - d * w / 2, b + d * w / 2
            q = np.array([-d[1], d[0]]) * w / 2
            kit.plate(m, centre, normal, [a + q, b + q, b - q, a - q], depth, ACCENT)
        kit.plate(m, centre, normal, P * 0.3, depth, ACCENT)


PARTS["arcanehammer"] = _arcane_parts
# where the head's underside is, where the width along the handle misjudges it
CUT: dict[str, float] = {"shadowvoidhammer": 1.17}  # in the frame's first scaling


# ---------------------------------------------------------------- the head


def _trimesh(v, f):
    import trimesh

    return trimesh.Trimesh(np.asarray(v, float), np.asarray(f, np.int64), process=False)


def clip(m, origin, normal):
    """The side of a plane `normal` points to (open where it was cut)."""
    from trimesh.intersections import slice_faces_plane

    v, f = slice_faces_plane(m.vertices, m.faces, np.asarray(normal, float), np.asarray(origin, float))[:2]
    out = _trimesh(v, f)
    out.merge_vertices(digits_vertex=6)
    return out


def loops(m) -> list[list[int]]:
    """Open boundary loops, vertex indices, wound as the faces run."""
    key, cnt = np.unique(m.edges_sorted, axis=0, return_counts=True)
    once = {tuple(k) for k in key[cnt == 1]}
    nxt = {int(a): int(b) for a, b in m.edges if (min(a, b), max(a, b)) in once}
    out, seen = [], set()
    for s in list(nxt):
        if s in seen:
            continue
        loop, c = [s], nxt[s]
        seen.add(s)
        while c != s and c in nxt and c not in seen:
            loop.append(c)
            seen.add(c)
            c = nxt[c]
        if c == s and len(loop) >= 3:
            out.append(loop)
    return out


def cap(m, axis: int, at: float):
    """Close the loops lying in the plane x[axis] == at with flat faces."""
    from charts import earclip

    faces = [np.asarray(m.faces)]
    other = [k for k in range(3) if k != axis]
    for loop in loops(m):
        P = m.vertices[loop]
        if np.abs(P[:, axis] - at).max() > 1e-4:
            continue
        idx = np.array(loop[::-1])  # a cap runs the other way round from the hole's edge
        q = P[::-1][:, other]
        area = 0.5 * np.sum(q[:, 0] * np.roll(q[:, 1], -1) - np.roll(q[:, 0], -1) * q[:, 1])
        flip = area < 0
        if flip:
            q, idx = q[::-1], idx[::-1]
        tri = np.array(earclip(q), int)
        if not len(tri):
            continue
        t = idx[tri]
        faces.append(t[:, ::-1] if flip else t)
    return _trimesh(m.vertices, np.concatenate(faces))


def mirror(m):
    """The front half (+Y) and its mirror image."""
    import trimesh

    half = clip(m, (0, 0, 0), (0, 1, 0))
    v = half.vertices.copy()
    v[:, 1] *= -1
    out = trimesh.util.concatenate([half, _trimesh(v, half.faces[:, ::-1])])
    out.merge_vertices(digits_vertex=5)
    return out


def unfloat(m, least: float = FLOATER):
    """Without the loose bits too small to be decor (Meshy's crumbs)."""
    keep = [fs for fs in components(m) if m.area_faces[fs].sum() >= least]
    out = m.submesh([np.concatenate(keep)], append=True)
    out.merge_vertices(digits_vertex=6)
    return out


def inside(P: np.ndarray, zone: dict) -> np.ndarray:
    """Points in a zone: a disc ({"disc": centre, "axis", "r", "depth"}: within
    r of the axis through centre and depth of the centre along it), a ball
    ({"ball": centre, "r"[, "floor", "floor_r"]}: or below the floor, within
    floor_r of the handle's line) or a box ({"box": (lo, hi)})."""
    if "box" in zone:
        lo, hi = (np.asarray(a, float) for a in zone["box"])
        return np.all((P >= lo) & (P <= hi), axis=-1)
    if "ball" in zone:  # and, given a floor, all below it
        near = np.linalg.norm(P - np.asarray(zone["ball"], float), axis=-1) <= zone["r"]
        low = (P[..., 2] >= zone.get("floor", np.inf)) & (np.hypot(P[..., 0], P[..., 1]) <= zone.get("floor_r", np.inf))
        return near | low
    c, a = np.asarray(zone["disc"], float), np.asarray(zone["axis"], float)
    a = a / np.linalg.norm(a)
    d = (P - c) @ a
    r = np.linalg.norm((P - c) - d[..., None] * a, axis=-1)
    return (r <= zone["r"]) & (np.abs(d) <= zone["depth"])


def cut_away(m, zone: dict):
    """Without Meshy's faces in a zone (a broken detail a kit part takes the
    place of), on both sides when the zone is on one."""
    P = m.vertices[m.faces].mean(1)
    gone = inside(P, zone)
    if zone.get("both", True):
        Q = P * np.array([1.0, -1.0, 1.0])
        gone |= inside(Q, zone)
    if zone.get("out"):  # everything but the zone
        gone = ~gone
    out = m.submesh([np.nonzero(~gone)[0]], append=True)
    out.merge_vertices(digits_vertex=6)
    return out


def press(m, zone: dict):
    """Meshy's relief pressed flat: the vertices inside zone["box"] (lo, hi
    in x, |y|, z: both sides alike) moved to the nearest point of
    zone["into"] (the same), so a broken detail lies flat on the face it
    stood on (a kit part takes its place, or its colours stay as an inlay).
    Faces left flat, or facing into the head, go."""
    v = np.asarray(m.vertices, float)
    if "ball" in zone:  # onto a ball: what stands off it (above its floor) lies on it
        c = np.asarray(zone["ball"], float)
        d = np.linalg.norm(v - c, axis=1)
        sel = (d > zone["r"]) & (v[:, 2] < zone.get("floor", np.inf))
        b = v.copy()
        b[sel] = c + (v[sel] - c) / d[sel, None] * zone["r"]
        return _pressed(m, v, b, sel)
    sgn = np.where(v[:, 1] < 0, -1.0, 1.0)
    a = v * np.array([1.0, 0.0, 1.0]) + np.abs(v[:, 1:2]) * np.array([0.0, 1.0, 0.0])
    lo, hi = (np.asarray(t, float) for t in zone["box"])
    sel = np.all((a >= lo) & (a <= hi), axis=1)
    ilo, ihi = (np.asarray(t, float) for t in zone["into"])
    b = a.copy()
    b[sel] = np.clip(a[sel], ilo, ihi)
    b[:, 1] *= sgn
    return _pressed(m, v, b, sel)


def _pressed(m, v: np.ndarray, b: np.ndarray, sel: np.ndarray):
    """The mesh with its vertices v moved to b (those in sel), without the
    faces left flat or facing the way they were pressed (into the head)."""
    move = b - v
    f = np.asarray(m.faces)
    out = _trimesh(b, f)
    e1, e2 = b[f[:, 1]] - b[f[:, 0]], b[f[:, 2]] - b[f[:, 0]]
    nrm = np.cross(e1, e2)
    area = 0.5 * np.linalg.norm(nrm, axis=1)
    inward = sel[f].all(1) & (np.einsum("ij,ij->i", nrm, move[f].sum(1)) > 1e-12)
    out = out.submesh([np.nonzero(~inward & (area > 1e-7))[0]], append=True)
    out.merge_vertices(digits_vertex=6)
    return out


def planar(m, angle: float = FLAT, min_area: float = FLAT_AREA):
    """Patches of faces within `angle` of the patch's mean normal: each
    face's patch, and which patches are big enough to flatten."""
    fn, area = m.face_normals, m.area_faces
    nb: list[list[int]] = [[] for _ in range(len(m.faces))]
    for a, b in m.face_adjacency:
        nb[a].append(b)
        nb[b].append(a)
    lab = -np.ones(len(m.faces), int)
    cos = np.cos(np.radians(angle))
    r = 0
    for s in np.argsort(-area):
        if lab[s] >= 0:
            continue
        lab[s] = r
        stack, acc = [s], fn[s] * area[s]
        while stack:
            t = stack.pop()
            mean = acc / np.linalg.norm(acc)
            for u in nb[t]:
                if lab[u] < 0 and fn[u] @ mean > cos:
                    lab[u] = r
                    stack.append(u)
                    acc = acc + fn[u] * area[u]
        r += 1
    return lab, np.bincount(lab, area) >= min_area


def flatten(m, iters: int = 12):
    """Each big patch laid in its plane (a corner in several patches goes to
    the average of its places, which settles on their crease)."""
    lab, big = planar(m)
    v, f = m.vertices.copy(), m.faces
    members = [np.unique(f[lab == r]) for r in np.nonzero(big)[0]]
    for _ in range(iters):
        acc, cnt = np.zeros_like(v), np.zeros(len(v))
        for vid in members:
            P = v[vid]
            c = P.mean(0)
            nrm = np.linalg.eigh((P - c).T @ (P - c))[1][:, 0]
            acc[vid] += P - ((P - c) @ nrm)[:, None] * nrm
            cnt[vid] += 1
        moved = cnt > 0
        v[moved] = acc[moved] / cnt[moved, None]
    keep = np.zeros(len(v), bool)
    for vid in members:
        keep[vid] = True
    return _trimesh(v, f), keep


def taubin(m, keep, iters: int = TAUBIN, lam: float = 0.5, mu: float = -0.53):
    """Smoothed, the flattened corners held."""
    v = m.vertices.copy()
    nbrs = [np.asarray(n, int) for n in m.vertex_neighbors]
    for _ in range(iters):
        for s in (lam, mu):
            avg = np.array([v[n].mean(0) if len(n) else v[i] for i, n in enumerate(nbrs)])
            d = (avg - v) * s
            d[keep] = 0.0
            v = v + d
    return _trimesh(v, m.faces)


def underside(q: np.ndarray, bottom: float) -> float:
    """Where the head's underside crosses the handle's line: going up from
    Meshy's gem cup, the first height whose section (within 0.9 of the
    line) is wider than the cup's by 0.15; `bottom` if none is."""
    v, f = mi.meshy_bake.weld(q, 1e-5)
    pts = mi.meshy_bake._sample(v, f, 200000)
    r = np.hypot(pts[:, 0], pts[:, 1])
    zs = np.arange(bottom + 0.15, bottom - 0.5, -0.01)
    wide = []
    for z in zs:
        sel = (np.abs(pts[:, 2] - z) < 0.01) & (r < 0.9)
        wide.append(r[sel].max() if sel.any() else 0.0)
    wide = np.array(wide)
    cup = float(np.median(wide[:8]))
    over = np.nonzero(wide > cup + 0.15)[0]
    if cup > 0.75 or not len(over):
        return bottom
    return float(zs[over[0]] + 0.005)


def to_space(p: np.ndarray, vn: np.ndarray, hid: str = ""):
    """Meshy's hammer in hammer space, the head HEAD_LENGTH end to end and
    centred on the origin between its top and its underside: (q, n, the
    underside). Image to 3D lays the picture's width along Meshy's X and its
    front along +Z, so the head runs along X (the frame's own guess at it
    can take a deep head's depth for its length)."""
    centre, _, Z, head_axial, _ = mi.frame(p)
    X = np.array([1.0, 0.0, 0.0]) - Z * Z[0]
    X /= np.linalg.norm(X)
    Y = np.cross(Z, X)
    if Y @ mi.FRONT < 0:
        X, Y = -X, -Y
    R = np.stack([X, Y, Z])
    q, n = (p - centre) @ R.T, vn @ R.T

    def scaled(q, cut):
        flat = q.reshape(-1, 3)
        up = flat[:, 2] <= cut
        q = q.copy()
        q[..., 0] -= 0.5 * (flat[up, 0].max() + flat[up, 0].min())
        k = HEAD_LENGTH / np.ptp(flat[up, 0])
        return q * k, cut * k

    q, bottom = scaled(q, 0.5 * head_axial)
    cut = CUT[hid] if hid in CUT else underside(q, bottom)
    q, cut = scaled(q, cut)
    top = q[..., 2].min()
    mid = 0.5 * (top + cut)
    q[..., 2] -= mid
    return q, n, cut - mid


def components(m) -> list[np.ndarray]:
    """Each connected piece's faces."""
    import scipy.sparse as sp
    from scipy.sparse.csgraph import connected_components

    F = len(m.faces)
    adj = np.asarray(m.face_adjacency)
    g = sp.coo_matrix((np.ones(len(adj)), (adj[:, 0], adj[:, 1])), shape=(F, F))
    n, lab = connected_components(g, directed=False)
    return [np.nonzero(lab == i)[0] for i in range(n)]


def behead(m, cut: float):
    """The head: all above `cut`, and of all below it the pieces hanging
    from it off the handle's line (decor beside the handle); the handle, its
    cup and anything loose below go, and where they joined is closed flat."""
    import trimesh

    up = clip(m, (0, 0, cut), (0, 0, -1))
    low = clip(m, (0, 0, cut), (0, 0, 1))
    keep = [up]
    for faces in components(low):
        piece = low.submesh([faces], append=True)
        P = piece.vertices
        if P[:, 2].min() > cut + 0.02 or np.hypot(P[:, 0], P[:, 1]).min() < HANDLE_R:
            continue  # loose below, or on the handle's line: Meshy's handle, its cup, its pommel
        keep.append(piece)
    out = trimesh.util.concatenate(keep)
    out.merge_vertices(digits_vertex=5)
    return cap(out, 2, cut)


def handle_of(m, q: np.ndarray, uv: np.ndarray, n: np.ndarray, cut: float) -> dict:
    """Meshy's handle under the head: its line (hax), its shaft's radius
    (hr), where the shaft runs plain between the socket and the pommel and
    where the pommel ends (hz: z_s, z_p, z_end), Meshy's triangles below the
    head (hq, huv, hvn: where the handle's colours are read), the pommel
    (pv, pf) and the socket (sv, sf), closed where they were cut."""
    v, f = np.asarray(m.vertices), np.asarray(m.faces)
    pts = mi.meshy_bake._sample(v, f, 200000)
    low = pts[pts[:, 2] > cut + 0.02]
    z_end = float(low[:, 2].max())
    mid = low[(low[:, 2] > cut + 0.6) & (low[:, 2] < z_end - 0.5)]
    ax = np.median(mid[:, :2], axis=0)
    r = np.hypot(low[:, 0] - ax[0], low[:, 1] - ax[1])
    zs = np.arange(cut + 0.01, z_end, 0.02)
    prof = np.array([r[(np.abs(low[:, 2] - z) < 0.012) & (r < 0.9)].max(initial=0.0) for z in zs])
    span = (zs > cut + 0.35 * (z_end - cut)) & (zs < cut + 0.75 * (z_end - cut))
    hr = float(np.median(prof[span]))
    run = np.convolve((prof <= hr * 1.12).astype(int), np.ones(5, int), "valid") == 5
    idx = np.nonzero(run)[0]
    z_s, z_p = float(zs[idx[0]]), float(zs[idx[-1] + 4])

    def near_axis(part, reach):
        keep = [fs for fs in components(part)
                if np.hypot(*(part.vertices[np.unique(part.faces[fs])][:, :2] - ax).T).max() < reach]
        out = part.submesh([np.concatenate(keep)], append=True) if keep else part
        out.merge_vertices(digits_vertex=6)
        return out

    pom = near_axis(clip(m, (0, 0, z_p - 0.03), (0, 0, 1)), 0.7)
    pom = cap(pom, 2, z_p - 0.03)
    sock = clip(clip(m, (0, 0, cut), (0, 0, 1)), (0, 0, z_s + 0.04), (0, 0, -1))
    # the pieces round the handle's line (not the head's moss, wings or
    # roots hanging below its underside), without what reaches far out
    rings = [fs for fs in components(sock)
             if np.hypot(*(sock.vertices[np.unique(sock.faces[fs])][:, :2] - ax).T).min() < 0.3]
    if rings:
        sock = sock.submesh([np.concatenate(rings)], append=True)
    far = np.hypot(*(sock.triangles_center[:, :2] - ax).T) > SOCKET_REACH
    if far.any():
        sock = sock.submesh([np.nonzero(~far)[0]], append=True)
    sock.merge_vertices(digits_vertex=6)
    below = q.mean(1)[:, 2] > cut - 0.02
    return {"hax": ax, "hr": hr, "hz": np.array([z_s, z_p, z_end]), "hq": q[below], "huv": uv[below],
            "hvn": n[below], "pv": np.asarray(pom.vertices), "pf": np.asarray(pom.faces),
            "sv": np.asarray(sock.vertices), "sf": np.asarray(sock.faces)}


def clean(hid: str) -> dict:
    """Meshy's head in hammer space (its triangles, UVs and normals: where
    its colours are read) and the cleaned head (v, f)."""
    path = IMG / hid / "model.glb"
    p, uv, vn = mi.load_glb(path)
    q, n, cut = to_space(p, vn, hid)
    v, f = mi.meshy_bake.weld(q, 1e-5)
    m = _trimesh(v, f)
    m.merge_vertices(digits_vertex=6)
    hand = handle_of(m, q, uv, n, cut)
    m = behead(m, cut)
    m = mirror(m)
    m = unfloat(m)
    for zone in CUTAWAY.get(hid, ()):
        m = cut_away(m, zone)
    if hid in CUTAWAY:
        m = unfloat(m)
    for zone in PRESS.get(hid, ()):
        m = press(m, zone)
    m, held = flatten(m)
    m = taubin(m, held)
    v = np.asarray(m.vertices)
    # Meshy's own triangles round what is kept (where its colours are read)
    near = np.zeros(len(q), bool)
    from scipy.spatial import cKDTree

    d, _ = cKDTree(v).query(q.mean(1), workers=-1)
    near = d < 0.25
    return {"v": v, "f": np.asarray(m.faces), "q": q[near], "uv": uv[near], "vn": n[near], "bottom": float(cut),
            "path": str(path), **hand}


def head(hid: str) -> dict:
    """The cleaned head, made once (out/sheet_heads/<id>.npz)."""
    HEADS.mkdir(parents=True, exist_ok=True)
    path = HEADS / f"{hid}.npz"
    src = IMG / hid / "model.glb"
    if path.exists() and path.stat().st_mtime > max(src.stat().st_mtime, Path(__file__).stat().st_mtime):
        z = np.load(path)
        return {k: (z[k].item() if z[k].ndim == 0 else z[k]) for k in z.files}
    h = clean(hid)
    np.savez_compressed(path, **h)
    return h


def info_of(v: np.ndarray, bottom: float) -> dict:
    """What the kit's heads report (hammerkit.Block.build): its ends, its
    half height and depth, where its underside is."""
    x0, x1 = v[:, 0].min(), v[:, 0].max()
    core = v[np.abs(v[:, 0] - 0.5 * (x0 + x1)) < 0.35 * (x1 - x0)]
    h = float(max(-core[:, 2].min(), 0.3))
    return {"kind": "meshy", "half": float(0.5 * (x1 - x0)), "bottom": float(bottom), "top": float(core[:, 2].min()),
            "h": h, "d": float(np.abs(core[:, 1]).max()), "xr": float(0.5 * (x1 - x0))}


# ---------------------------------------------------------------- repairs
# Where Meshy's detail came out broken (gears that are not gears, a ring
# split by the mirror, a chimney squashed flat, a crumpled blade), it is
# pressed flat or cut away and a kit part takes its place, at the place and
# size measured on the cleaned head (front views with a grid, see review).

_BIG = 9.0


# (the gear, astral, steam and sandstone repairs went with those bases)


# ---------------------------------------------------------------- colours


def _lab(rgb: np.ndarray) -> np.ndarray:
    from skimage.color import rgb2lab

    a = np.clip(np.asarray(rgb, float), 0, 1)
    return rgb2lab(a.reshape(-1, 1, 3)).reshape(a.shape)


def _to_segment(x, a, b):
    ab = b - a
    t = np.clip(((x - a) @ ab) / max(float(ab @ ab), 1e-9), 0, 1)
    return np.linalg.norm(x - (a + t[:, None] * ab), axis=1)


def meshy_maps(src: dict, pts: np.ndarray, nrm: np.ndarray, maps: dict) -> dict:
    """Meshy's maps read where Meshy's surface is nearest each point (on the
    side it faces)."""
    import point_cloud_utils as pcu

    v, f = mi.meshy_bake.weld(src["q"])
    fn = mi._unit(np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]))
    _, fi, bc = pcu.closest_points_on_mesh(pts.astype(np.float64), v, f)
    wrong = np.einsum("kc,kc->k", fn[fi], nrm) < 0.0
    for off in (0.03, -0.03, 0.06):
        if not wrong.any():
            break
        k = np.nonzero(wrong)[0]
        _, fi2, bc2 = pcu.closest_points_on_mesh(pts[k] + nrm[k] * off, v, f)
        fi2, bc2 = np.atleast_1d(fi2), np.atleast_2d(bc2)
        ok = np.einsum("kc,kc->k", fn[fi2], nrm[k]) >= 0.0
        fi[k[ok]], bc[k[ok]] = fi2[ok], bc2[ok]
        wrong[k[ok]] = False
    uvh = np.einsum("kj,kjc->kc", bc, src["uv"][fi])
    return {k: mi.meshy_bake._bilinear(img, uvh) for k, img in maps.items()}


def textures(path: str) -> dict[str, np.ndarray]:
    """Meshy's colour (a little blurred, and more for its light and shade),
    metalness and roughness."""
    import trimesh
    from PIL import ImageFilter

    mat = trimesh.load(path, force="mesh", process=False).visual.material
    col = mat.baseColorTexture.convert("RGB")
    mr = np.asarray(mat.metallicRoughnessTexture.convert("RGB").filter(ImageFilter.GaussianBlur(2.0)))
    return {"Color": np.asarray(col.filter(ImageFilter.GaussianBlur(1.5))),
            "Soft": np.asarray(col.filter(ImageFilter.GaussianBlur(4.0))),
            "Metal": mr[..., 2], "Rough": mr[..., 1]}


def regions(lab: np.ndarray, metal: np.ndarray, rough: np.ndarray, palette: dict, among=REGIONS) -> np.ndarray:
    """Each texel's region: the one whose ramp (dark, mid, light) passes
    nearest its colour, lightness counting half; gold where Meshy made it
    metal, gems where Meshy made them glossy and not metal."""
    choices = [r for r in among if r in palette]
    w = np.array([0.5, 1.0, 1.0])
    x = lab * w
    cost = []
    for r in choices:
        pal = palette[r]
        dk, md, lt, _, _ = pal.rgb()
        a, b, c = (_lab(v) * w for v in (dk, md, lt))
        d = np.minimum(_to_segment(x, a, b), _to_segment(x, b, c))
        if pal.metal > 0.5:  # gold: where Meshy's metal is
            d = d + 40 * np.clip(0.45 - metal, 0, 1) - 15 * np.clip(metal - 0.55, 0, 1)
        elif r in (GEM, GEM2):  # gems: glossy, not metal
            d = d + 40 * np.clip(rough - 0.45, 0, 1) + 30 * np.clip(metal - 0.4, 0, 1) - 10 * np.clip(0.35 - rough, 0, 1)
        else:
            d = d + 25 * np.clip(metal - 0.6, 0, 1)
        cost.append(d)
    return np.asarray(choices)[np.stack(cost, 1).argmin(1)]


def vote(p: np.ndarray, reg: np.ndarray, k: int = SMOOTH_K, rounds: int = 2) -> np.ndarray:
    """Each texel's region, the most common among its k nearest (in space)."""
    from scipy.spatial import cKDTree

    _, nn = cKDTree(p).query(p, k=k, workers=-1)
    vals = np.unique(reg)
    for _ in range(rounds):
        votes = reg[nn]
        count = np.stack([(votes == v).sum(1) for v in vals], 1)
        reg = vals[count.argmax(1)]
    return reg


def islands(p: np.ndarray, reg: np.ndarray, texel: float, least: float = ISLAND) -> np.ndarray:
    """Specks of a region (less than `least` stud^2, joined within two
    texels) given to the region round them."""
    import scipy.sparse as sp
    from scipy.sparse.csgraph import connected_components
    from scipy.spatial import cKDTree

    reg = reg.copy()
    tree = cKDTree(p)
    for r in np.unique(reg):
        idx = np.nonzero(reg == r)[0]
        pairs = cKDTree(p[idx]).query_pairs(2.0 * texel, output_type="ndarray")
        g = sp.coo_matrix((np.ones(len(pairs)), (pairs[:, 0], pairs[:, 1])), shape=(len(idx), len(idx)))
        n, lab = connected_components(g, directed=False)
        size = np.bincount(lab, minlength=n) * texel * texel
        small = idx[size[lab] < least]
        if not len(small) or len(small) == len(idx):
            continue
        _, nn = tree.query(p[small], k=48, workers=-1)
        for i, row in zip(small, nn):
            others = reg[row][reg[row] != r]
            if len(others):
                vals, cnt = np.unique(others, return_counts=True)
                reg[i] = vals[cnt.argmax()]
    return reg


def boundary(p: np.ndarray, reg: np.ndarray) -> np.ndarray:
    """Studs from each texel to the nearest texel of another region."""
    from scipy.spatial import cKDTree

    out = np.full(len(p), 1e3)
    for r in np.unique(reg):
        sel = reg == r
        if sel.all():
            continue
        d, _ = cKDTree(p[~sel]).query(p[sel], workers=-1)
        out[sel] = d
    return out


# ---------------------------------------------------------------- a hammer


def handle_shift(h: dict) -> np.ndarray:
    """How Meshy's pommel moves to end the handle where the game holds it,
    on the handle's line."""
    return np.array([-h["hax"][0], -h["hax"][1], kit.GRIP_END - h["hz"][2]])


def geometry(base: str, preview: bool, scale=(1.0, 1.0, 1.0)):
    """The head (scaled) on Meshy's handle: its pommel at the end the game
    holds, a plain shaft up from it into the head (coloured with Meshy's
    shaft, again and again) and, in previews, Meshy's socket (the game seats
    a socket of its own, sockets.py): triangles, corner normals, tags, and
    the head's measures."""
    h = head(base)
    S = np.asarray(scale, float)
    v, f = h["v"] * S, h["f"]
    bottom = h["bottom"] * S[2]
    info = info_of(v, bottom)
    seat = bottom - 0.02
    sh = handle_shift(h)
    m = kit.Mesh()
    m.lathe(np.eye(4), [(float(h["hr"]), seat - 0.15), (float(h["hr"]), float(h["hz"][1]) + sh[2] + 0.06)], 12,
            tag(SHAFT, True) | WRAP | MESHY, caps=(True, False))
    hp, _, htags, hvn, _ = m.pack(SIZE)
    pv, pf = h["pv"] + sh, h["pf"]
    ps, vns, tagss = [v[f]], [mi.meshy_bake.corner_normals(v, f, 40.0)], [np.full(len(f), tag(HEAD) | MESHY)]
    ps.append(pv[pf])
    vns.append(mi.meshy_bake.corner_normals(pv, pf, 40.0))
    tagss.append(np.full(len(pf), tag(SHAFT, True) | MESHY))
    if preview:
        sv, sf = h["sv"] + sh * np.array([1.0, 1.0, 0.0]), h["sf"]
        ps.append(sv[sf])
        vns.append(mi.meshy_bake.corner_normals(sv, sf, 40.0))
        tagss.append(np.full(len(sf), tag(TRIM, socket=True) | MESHY))
    if base in PARTS:  # kit parts in place of Meshy's broken details, both sides
        md = kit.Mesh()
        PARTS[base](md)
        dp, _, dtags, dvn, _ = md.pack(SIZE)
        ps.append(dp * S)
        vns.append(mi._unit(dvn / S))
        tagss.append(dtags)
    ps.append(hp)
    vns.append(hvn)
    tagss.append(htags)
    return np.concatenate(ps), np.concatenate(vns), np.concatenate(tagss), info, seat


_LAYOUTS: dict = {}


GEM_LEAST = 0.1  # stud^2: a glowing piece of a head smaller than this is a speck, not a gem
GEM_BIG = 1.0  # stud^2: a glowing piece larger than this (an orb) glows dimmer, so its shading shows
UNLIT_KEEP = {"eclipsehammer"}  # bases whose long gem-coloured pieces are decor: kept, unlit


def roundish(p: np.ndarray, reg: np.ndarray, texel: float, fallback: int, keep: bool = False,
             least: float = GEM_LEAST, gems=(GEM, GEM2)) -> tuple[np.ndarray, np.ndarray]:
    """Glow only from round things: each piece of a gem region (joined
    within two texels) that is not about as round as it is wide (its area
    over six times a disc's as wide as its widest point), unless it is a
    ring, or is smaller than `least`, goes to the region round it (a crack,
    a streak, a web, a speck) or, with `keep`, stays but unlit. Also how
    brightly each texel glows (big pieces dimmer)."""
    import scipy.sparse as sp
    from scipy.sparse.csgraph import connected_components
    from scipy.spatial import cKDTree

    reg = reg.copy()
    glow = np.ones(len(reg))
    gone = np.zeros(len(reg), bool)
    for r in gems:
        idx = np.nonzero(reg == r)[0]
        if not len(idx):
            continue
        others = np.nonzero(reg != r)[0]
        wide = cKDTree(p[others]).query(p[idx], workers=-1)[0] if len(others) else np.full(len(idx), 1e3)
        pairs = cKDTree(p[idx]).query_pairs(2.0 * texel, output_type="ndarray")
        g = sp.coo_matrix((np.ones(len(pairs)), (pairs[:, 0], pairs[:, 1])), shape=(len(idx), len(idx)))
        n, lab = connected_components(g, directed=False)
        for c in range(n):
            sel = lab == c
            mem = idx[sel]
            area = len(mem) * texel * texel
            P = p[mem] - p[mem].mean(0)
            rr = np.linalg.norm(P, axis=1)
            ring = len(mem) > 8 and rr.std() / max(rr.mean(), 1e-9) < 0.15
            compact = area < 6.0 * np.pi * float(wide[sel].max()) ** 2
            if area >= least and (compact or ring):
                if area > GEM_BIG:
                    glow[mem] = 0.35
                continue
            if keep and area >= least:
                glow[mem] = 0.0
                continue
            gone[mem] = True
    if gone.any():
        _, nn = cKDTree(p).query(p[gone], k=64, workers=-1)
        for i, row in zip(np.nonzero(gone)[0], nn):
            others = reg[row][~gone[row]]
            if len(others):
                vals, cnt = np.unique(others, return_counts=True)
                reg[i] = vals[cnt.argmax()]
            else:
                reg[i] = fallback
    return reg, glow


# regions a base's Meshy colours on its head may not take (its handle and
# socket keep them): a flame's yellow cracks are not its accent, its glowing
# orange nor gold, nor a storm's lightning, nor an obsidian's cracks gold
EXCLUDE: dict[str, tuple[int, ...]] = {"flamehammer": (ACCENT, GEM2, TRIM), "stormhammer": (ACCENT,),
                                       "obsidianhammer": (TRIM,)}
# the newer sheets' lava, glowing veins and slashes: the head's own stone
# ("Avoid using these types of streaks everywhere")
EXCLUDE.update({h: (ACCENT, GEM2, TRIM) for h in ("forgedhammer", "firehammer", "lavahammer", "onyxhammer",
                                                  "trenchhammer")})
EXCLUDE["shadowhammer"] = (GEM2, TRIM)  # its slash's shards are its (unlit) violet accent
EXCLUDE["arcanehammer"] = (ACCENT,)  # its accent is the kit's diamond, not Meshy's highlights
# regions a base's Meshy colours on its handle may not take: the lava
# hammer's glowing cracks down its shaft are not gold bands
HANDLE_EXCLUDE: dict[str, tuple[int, ...]] = {"lavahammer": (TRIM,)}


def lookups(h: dict, s) -> tuple[np.ndarray, np.ndarray]:
    """Where on Meshy's hammer each texel reads its colour: the head where
    it is; the pommel and the preview socket where they came from; the
    shaft on Meshy's shaft, wrapped round at its radius and run up and down
    its plain length (mirrored each time, so no seam shows), an odd number
    of lengths so it meets the pommel as Meshy's does."""
    sh = handle_shift(h)
    P, N = s.p.copy(), s.n.copy()
    handle = (s.tag & HANDLE) > 0
    wrap = (s.tag & WRAP) > 0
    P[handle & ~wrap] -= sh
    P[(s.tag & SOCKET) > 0] -= sh * np.array([1.0, 1.0, 0.0])
    z_s, z_p, _ = (float(z) for z in h["hz"])
    L = z_p - z_s
    T = z_p + sh[2] - z_s
    k = 2 * int(round((T / L - 1) / 2)) + 1
    u = (s.p[wrap, 2] - z_s) * (max(k, 1) * L / T)
    per = np.floor(u / L)
    fr = u - per * L
    zm = z_s + np.where(per % 2 == 0, fr, L - fr)
    th = np.arctan2(s.p[wrap, 1], s.p[wrap, 0])
    R = float(h["hr"])
    P[wrap] = np.column_stack([h["hax"][0] + R * np.cos(th), h["hax"][1] + R * np.sin(th), zm])
    N[wrap] = np.column_stack([np.cos(th), np.sin(th), np.zeros(len(th))])
    return P, N


def layout(base: str, preview: bool) -> dict:
    """The base's UVs and each Meshy texel's region (head, handle, preview
    socket), Meshy's light and shade there and how far the next region is:
    the same for every hammer made from the base
    (out/sheet_heads/<id>_<game|preview>.npz)."""
    from uvbake import bake

    import sheet_hammers as sh

    key = (base, preview)
    if key in _LAYOUTS:
        return _LAYOUTS[key]
    path = HEADS / f"{base}_{'preview' if preview else 'game'}.npz"
    made = HEADS / f"{base}.npz"
    if path.exists() and made.exists() and path.stat().st_mtime > made.stat().st_mtime \
            and path.stat().st_mtime > Path(__file__).stat().st_mtime:
        z = np.load(path)
        _LAYOUTS[key] = {k: z[k] for k in z.files}
        return _LAYOUTS[key]
    h = head(base)
    pal = sh.DESIGNS[base].palette
    p, vn, tags, info, _ = geometry(base, preview)
    uv = mi.meshy_bake.unwrap(p, SIZE, padding=4)
    s = bake(p, uv, SIZE, tags, vn)
    me = (s.tag & MESHY) > 0
    cls = np.where((s.tag & SOCKET) > 0, 2, np.where((s.tag & HANDLE) > 0, 1, 0))[me]
    P, N = lookups(h, s)
    P, N, pm = P[me], N[me], s.p[me]
    maps = textures(str(h["path"]))
    got = {}
    for c, src in ((0, {"q": h["q"], "uv": h["uv"]}), (1, {"q": h["hq"], "uv": h["huv"]}),
                   (2, {"q": h["hq"], "uv": h["huv"]})):
        sel = cls == c
        if not sel.any():
            continue
        g = meshy_maps(src, P[sel], N[sel], maps)
        for k, a in g.items():
            got.setdefault(k, np.zeros((len(cls),) + a.shape[1:]))[sel] = a
    lab = _lab(got["Color"])
    L = _lab(got["Soft"])[:, 0]
    texel = float(np.median(s.texel[me]))
    reg = np.zeros(len(cls), np.int64)
    shade = np.zeros(len(cls))
    glow = np.ones(len(cls))
    # head, handle, socket: the regions each may take, how widely a texel's
    # region is voted (the handle's wrap is thin), the specks given away
    for c, among, fallback, k_vote, speck, least in ((0, REGIONS, HEAD, SMOOTH_K, ISLAND, GEM_LEAST),
                                                     (1, HANDLE_REGIONS, SHAFT, 10, 0.0015, GEM_LEAST),
                                                     (2, SOCKET_REGIONS, TRIM, 16, 0.003, 0.01)):
        sel = cls == c
        if not sel.any():
            continue
        excl = EXCLUDE.get(base, ()) if c == 0 else HANDLE_EXCLUDE.get(base, ()) if c == 1 else ()
        allowed = tuple(r for r in among if r not in excl)
        rc = regions(lab[sel], got["Metal"][sel], got["Rough"][sel], pal, allowed)
        rc = vote(pm[sel], rc, k=k_vote, rounds=2 if c == 0 else 1)
        rc = islands(pm[sel], rc, texel, speck)
        rc, glow[sel] = roundish(pm[sel], rc, texel, fallback, base in UNLIT_KEEP, least)
        # Meshy's light and shade within each region, mild, gentler on metal;
        # none where Meshy drew what the region may not take (cracks)
        sc = np.zeros(int(sel.sum()))
        for r in np.unique(rc):
            q_ = rc == r
            # (on metal, little lighter: Meshy painted highlights on its gold)
            metal = pal[r].metal > 0.5
            k = 120.0 if metal else 80.0
            sc[q_] = np.clip((L[sel][q_] - np.median(L[sel][q_])) / k, -0.3, 0.1 if metal else 0.3)
        if excl:
            sc[np.isin(regions(lab[sel], got["Metal"][sel], got["Rough"][sel], pal, among), excl)] = 0.0
        reg[sel], shade[sel] = rc, sc
    out = {"uv": uv, "count": np.array(len(s.p)), "meshy": me, "region": reg, "shade": shade, "glow": glow,
           "outline": boundary(pm, reg)}
    HEADS.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(path, **out)
    _LAYOUTS[key] = out
    return out


FIT, CORE, GLOW = 0, 1, 2  # the game's socket parts (sockets.py)
PART_OF = {TRIM: FIT, DARK: FIT, SHAFT: CORE, GEM: GLOW}
SOCKET_GEM = 0.004  # stud^2: a gem piece of a socket smaller than this is a speck of the fitting
RIM = 0.18  # of a socket's height: its top and bottom bands keep their metal
SETTING = 0.07  # studs round a socket's gem that keep their metal (its setting)


def _face_vote(f: np.ndarray, area: np.ndarray, part: np.ndarray, rounds: int = 2) -> np.ndarray:
    """Each face's part, the one covering most area among it and the faces
    sharing a corner with it."""
    T = len(f)
    pairs = np.concatenate([np.stack([np.repeat(np.arange(T), 3), f.reshape(-1)], 1)])
    by_v: dict[int, list[int]] = {}
    for t, v in pairs:
        by_v.setdefault(int(v), []).append(int(t))
    nb = [set() for _ in range(T)]
    for ts in by_v.values():
        for t in ts:
            nb[t].update(ts)
    for _ in range(rounds):
        out = part.copy()
        for t in range(T):
            ids = np.fromiter(nb[t], int)
            w = np.bincount(part[ids], weights=area[ids], minlength=3)
            out[t] = int(w.argmax())
        part = out
    return part


def socket_parts(base: str) -> dict:
    """Meshy's socket as the game's socket for materials made from the base
    (sockets.py): its triangles (p, T x 3 x 3; the handle's line at x = y
    = 0, the head's underside at z = 0), corner normals (vn), and the part
    each goes in (part): FIT where Meshy painted gold or dark (worn in the
    metal of the socket material's rarity), CORE where it painted the
    handle's colours (worn in the socket material's look), GLOW its round
    gems (lit in it). Without the shaft through it (the game's handle is
    there); hr is the handle's radius it was made round."""
    import sheet_hammers as sh

    h = head(base)
    ax = np.asarray(h["hax"], float)
    P = h["sv"][h["sf"]] - np.array([ax[0], ax[1], float(h["bottom"])])
    c = P.mean(1)
    fn = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    area = 0.5 * np.linalg.norm(fn, axis=1)
    fn = fn / np.maximum(2 * area, 1e-12)[:, None]
    r = np.hypot(c[:, 0], c[:, 1])
    out_ = c[:, :2] / np.maximum(r, 1e-9)[:, None]
    hr = float(h["hr"])
    shaft = (np.abs(r - hr) < 0.035) & (np.abs(np.einsum("kc,kc->k", fn[:, :2], out_)) > 0.9)
    keep = ~shaft & (area > 1e-9)
    P, c, fn, area = P[keep], c[keep], fn[keep], area[keep]
    # Meshy's colours at the middle and toward each corner of each face
    pts = np.concatenate([c] + [c * (2 / 3) + P[:, i] / 3 for i in range(3)])
    nrm = np.concatenate([fn] * 4)
    lift = np.array([ax[0], ax[1], float(h["bottom"])])
    g = meshy_maps({"q": h["hq"], "uv": h["huv"]}, pts + lift, nrm, textures(str(h["path"])))
    pal = sh.DESIGNS[base].palette
    reg = regions(_lab(g["Color"]), g["Metal"], g["Rough"], pal, tuple(r_ for r_ in SOCKET_REGIONS if r_ in pal))
    T = len(P)
    votes = np.zeros((T, 3))
    for i in range(4):
        part_i = np.array([PART_OF.get(int(x), FIT) for x in reg[i * T:(i + 1) * T]])
        votes[np.arange(T), part_i] += 1.0
    part = votes.argmax(1)
    v, f = mi.meshy_bake.weld(P, 1e-5)
    part = _face_vote(f, area, part)
    # glow only from round things: specks of gem, and long thin pieces that
    # are not rings round the handle, go to the fitting
    m = _trimesh(v, f)
    gem = np.nonzero(part == GLOW)[0]
    if len(gem):
        sub = m.submesh([gem], append=True)
        for fs in components(sub):
            a = float(sub.area_faces[fs].sum())
            q = sub.triangles_center[fs]
            reach = float(np.linalg.norm(q - q.mean(0), axis=1).max())
            rr = np.hypot(q[:, 0], q[:, 1])
            ring = rr.std() / max(rr.mean(), 1e-9) < 0.15 and np.ptp(np.arctan2(q[:, 1], q[:, 0])) > 5.0
            if a < SOCKET_GEM or (a < 0.25 * np.pi * reach**2 and not ring):
                part[gem[fs]] = FIT
    # "most of it using the material's texture, along with details like in
    # the hammer reference sheet": the cup is the core (the socket
    # material's look); metal stays only on its rims (top and bottom), its
    # ledges and lips, and the settings round its gems
    T3 = v[f]
    c = T3.mean(1)
    nf = np.cross(T3[:, 1] - T3[:, 0], T3[:, 2] - T3[:, 0])
    nf /= np.maximum(np.linalg.norm(nf, axis=1, keepdims=True), 1e-12)
    z0, z1 = float(c[:, 2].min()), float(c[:, 2].max())
    rim = (c[:, 2] < z0 + RIM * (z1 - z0)) | (c[:, 2] > z1 - RIM * (z1 - z0))
    ledge = np.abs(nf[:, 2]) > 0.7
    setting = np.zeros(len(f), bool)
    if (part == GLOW).any():
        from scipy.spatial import cKDTree

        setting = cKDTree(c[part == GLOW]).query(c, workers=-1)[0] < SETTING
    part[(part == FIT) & ~(rim | ledge | setting)] = CORE
    return {"p": v[f], "vn": mi.meshy_bake.corner_normals(v, f, 40.0), "part": part, "hr": hr}


def make(d: kit.Design, base: str, preview: bool = True, scale=(1.0, 1.0, 1.0)) -> dict:
    """Base `base`'s head (scaled) on its handle, painted with design d's
    palette (and, for a material's hammer, d.notes["slab"], the material's
    own look): what hammerkit.make returns."""
    from uvbake import bake

    lay = layout(base, preview)
    p, vn, tags, info, seat = geometry(base, preview, scale)
    d.notes["head"], d.notes["seat"] = info, seat
    d.lattice = False  # Meshy's shaft has its own wrap
    s = bake(p, lay["uv"], SIZE, tags, vn)
    assert len(s.p) == int(lay["count"]), "the texels moved"
    me = lay["meshy"]
    t = s.tag.copy()
    t[me] = (t[me] & 63) | (lay["region"].astype(np.int64) << 6)
    s.tag = t
    s.shade = np.zeros(len(s.p))
    s.shade[me] = lay["shade"]
    s.outline = np.full(len(s.p), 1e3)
    s.outline[me] = lay["outline"]
    o = kit.paint(s, d)
    o.emit[me] *= lay["glow"]
    if d.notes.get("slab"):
        from material_look import material_look

        material_look(s, o, d, d.notes["slab"])
    maps = finish(s, o)
    rr = region_of(s.tag)
    gem = _fill(s.image(np.isin(rr, [GEM, GEM2]).astype(float)), s.near) > 0.5
    maps["Emissive"] = np.where(gem, _fill(s.image(o.emit), s.near), maps["Emissive"])
    maps["Color"] = np.where(gem[..., None], _fill(s.image(o.albedo), s.near), maps["Color"])
    return {"id": d.id, "p": p, "uv": lay["uv"], "vn": vn, "tags": tags, "maps": maps, "density": 0.0, "design": d}


# ---------------------------------------------------------------- review


def review(ids: list[str], path: Path) -> None:
    import copy

    from PIL import Image, ImageDraw

    import sheet_hammers as sh

    cells = []
    for hid in ids:
        d = copy.deepcopy(sh.DESIGNS[hid])
        b = make(d, hid)
        front = kit.render(b, (3.2, 1.6, 15.5), (0.2, -2.6, 0.0), 300, 500, 30.0, d.tint)
        close = kit.render(b, (2.4, 1.6, 7.5), (0.2, -0.5, 0.0), 300, 500, 34.0, d.tint)
        cell = Image.new("RGB", (900, 520), (24, 20, 32))
        ref = sh.crop_of(hid)
        if ref is not None:
            ref.thumbnail((300, 500))
            cell.paste(ref, ((300 - ref.width) // 2, 10 + (500 - ref.height) // 2))
        cell.paste(front, (300, 20))
        cell.paste(close, (600, 20))
        ImageDraw.Draw(cell).text((6, 4), f"{hid}: {len(b['p'])} triangles", fill=(255, 255, 255))
        cells.append(cell)
        print(hid, len(b["p"]), flush=True)
    per, page = 2, 8
    for k in range(0, len(cells), page):
        part = cells[k:k + page]
        rows = (len(part) + per - 1) // per
        out = Image.new("RGB", (900 * per, 520 * rows), (24, 20, 32))
        for i, c in enumerate(part):
            out.paste(c, ((i % per) * 900, (i // per) * 520))
        name = path.with_name(f"{path.stem}_{k // page}.png")
        out.save(name)
        print(name)


def main() -> None:
    import argparse

    import sheet_hammers as sh

    ap = argparse.ArgumentParser(description="review sheets of the sheet hammers with their Meshy heads")
    ap.add_argument("ids", nargs="*")
    ap.add_argument("--name", default="sheet_remesh", help="review pages out/<name>_<k>.png")
    args = ap.parse_args()
    OUT.mkdir(exist_ok=True)
    review(args.ids or list(sh.DESIGNS), OUT / f"{args.name}.png")


if __name__ == "__main__":
    main()
