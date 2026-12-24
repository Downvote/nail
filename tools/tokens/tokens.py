#!/usr/bin/env python3
"""The four augment tokens as game meshes and maps, from their Meshy model.

Request: "Make augument tokens. ... Use meshy for these, they should be
shaped as circles rather than usual slabs."

One Meshy run made all four lying in a tray (tools/tokens/prompts.json,
meshy_image.sh). Its tops are what the game shows: a notched rim round a
sunk dish with an emblem standing in it. Their sides touched the tray, and
Meshy painted the tray's wood on them, so those are made anew. For each
token this:

1. looks straight down on it and reads every texel of its top: colour,
   the full surface normal (its shape and its normal map together),
   roughness, metalness and height;
2. pulls that top out to a true circle (each direction stretched to the
   token's own outline there, a little inside it), and mends the brown and
   the neighbours' gold that ran in over the outer edge;
3. builds the disc: the top as a surface at those heights, its triangles
   put where the shape needs them, a straight side and an underside. The
   side wears the top's own rim folded down over the edge, a texel as far
   in from the edge as it is down the side (as the slabs' sides do,
   tools/slabs/meshy_fit.py), and a break wears plain paint out of the dish,
   so one square map does for all of it. Whole, and as the two halves
   it splits into down the middle (TokenGold, TokenGoldLeft, ...).

The Snow Token (Christmas) is made here too, from the gold one's top
(tools/tokens/snow.py): no Meshy run of its own.

The top's normals all point straight up and the normal map holds the whole
surface, so no facet of the mesh shows.

    python3 tools/tokens/tokens.py            # maps, meshes, preview

Writes assets/maps/tokens/Token<Name>_{Color,Normal,Roughness,Metalness}.png,
tools/tokens/out/tokens.fbx + tokens.json (upload.py sends them) and
tools/tokens/out/preview.png.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import Delaunay

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
sys.path.insert(0, str(ROOT / "tools" / "slabs"))
import fbx  # noqa: E402

GLB = HERE / "meshy" / "model" / "model.glb"
OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "tokens"

# where each lies on the tray (the side of x and of z)
TOKENS = {"Bronze": (-1, -1), "Silver": (1, -1), "Gold": (-1, 1), "Prismatic": (1, 1)}

ACROSS = 3.28  # studs: as wide as the block is deep (Shared.BlockLooks.SIZE.Z)
R = ACROSS / 2
THICK = 0.42  # and as high as the block
GAP = 0.02  # the halves stop this far short of the middle (tools/slabs/block.py)
RELIEF = 0.085  # studs from the dish up to the highest of the rim and the emblem
T = 1024  # texels a side
SPAN = ACROSS * 1.04  # studs the map covers, so the edge has bleed round it
INSET = 0.985  # how far out on Meshy's top the circle's edge is read
SIDES = 72  # straight pieces round the edge
POINTS = 620  # points the top's shape gets, on top of its edge and its cut
SOLID = 0.35  # most metalness: a mirror-metal goes black under the bench's sky


def pick(mesh, sx: int, sz: int) -> np.ndarray:
    """The faces of the token lying in one corner of the tray."""
    import trimesh

    w = trimesh.Trimesh(mesh.vertices, mesh.faces, process=False)
    w.merge_vertices(merge_tex=True, merge_norm=True)
    groups = trimesh.graph.connected_components(w.face_adjacency, nodes=np.arange(len(mesh.faces)))
    keep = []
    for g in groups:
        if len(g) > 6000:  # the tray itself
            continue
        c = mesh.vertices[mesh.faces[g]].mean((0, 1))
        if c[0] * sx > 0 and c[2] * sz > 0:
            keep.append(g)
    return np.concatenate(keep)


def look_down(mesh, faces: np.ndarray, maps: dict[str, np.ndarray]) -> dict[str, np.ndarray]:
    """What is seen of these faces from straight above, T texels a side:
    `at` (which texels hit), height, colour, normal, rough, metal."""
    from tray_split import frames

    p = np.asarray(mesh.vertices)[mesh.faces[faces]].astype(np.float64)
    vn = np.asarray(mesh.vertex_normals)[mesh.faces[faces]].astype(np.float64)
    uv = np.asarray(mesh.visual.uv)[mesh.faces[faces]].astype(np.float64)
    t, b, _ = frames(p, uv)
    lo, hi = p.min((0, 1)), p.max((0, 1))
    mid = (lo + hi) / 2
    half = max(hi[0] - lo[0], hi[2] - lo[2]) / 2 * 1.03
    X = ((p[..., 0] - mid[0]) / half + 1) * T / 2
    Y = ((p[..., 2] - mid[2]) / half + 1) * T / 2
    H = p[..., 1]
    top = np.full((T, T), -1e9)
    who = np.full((T, T), -1, np.int64)
    bary = np.zeros((T, T, 3))
    for i in range(len(p)):
        xs, ys = X[i], Y[i]
        d = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if abs(d) < 1e-9:
            continue
        x0, x1 = max(int(xs.min()), 0), min(int(xs.max()) + 1, T - 1)
        y0, y1 = max(int(ys.min()), 0), min(int(ys.max()) + 1, T - 1)
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / d
        l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / d
        l2 = 1 - l0 - l1
        h = l0 * H[i, 0] + l1 * H[i, 1] + l2 * H[i, 2]
        win = (slice(y0, y1 + 1), slice(x0, x1 + 1))
        ok = (l0 >= -1e-3) & (l1 >= -1e-3) & (l2 >= -1e-3) & (h > top[win])
        top[win][ok] = h[ok]
        who[win][ok] = i
        bary[win][ok] = np.stack([l0, l1, l2], -1)[ok]
    at = who >= 0
    f = np.where(at, who, 0)

    def across(corner: np.ndarray) -> np.ndarray:
        return (bary[..., None] * corner[f]).sum(-2)

    st = across(uv)
    out = {"at": at, "height": np.where(at, top, np.nan)}
    for key, img in maps.items():
        h, w = img.shape[:2]
        out[key] = cv2.remap(img, (st[..., 0] * w - 0.5).astype(np.float32),
                             ((1 - st[..., 1]) * h - 0.5).astype(np.float32), cv2.INTER_LINEAR)
    n = across(vn)
    n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-9)
    tn = out["normal"]
    full = tn[..., :1] * t[f] + tn[..., 1:2] * b[f] + tn[..., 2:3] * n
    out["normal"] = full / np.maximum(np.linalg.norm(full, axis=-1, keepdims=True), 1e-9)
    out["scale"] = 2 * half / T  # model units a texel
    return out


def rounded(seen: dict) -> dict[str, np.ndarray]:
    """That top laid on a true circle of ACROSS studs, on the game's map."""
    at = ndimage.binary_opening(seen["at"], iterations=2)
    cy, cx = ndimage.center_of_mass(at)
    n = 720
    ang = np.arange(n) / n * 2 * np.pi
    rr = np.arange(0, T // 2 + 20, 0.5)
    ring = at[np.clip((cy + np.outer(np.sin(ang), rr)).round().astype(int), 0, T - 1),
              np.clip((cx + np.outer(np.cos(ang), rr)).round().astype(int), 0, T - 1)]
    edge = rr[np.where(ring.any(1), ring.shape[1] - 1 - ring[:, ::-1].argmax(1), 0)]
    # its outline without the nicks in it, which stay in the paint
    edge = ndimage.gaussian_filter1d(ndimage.median_filter(edge, 41, mode="wrap"), 6, mode="wrap") * INSET
    g = (np.arange(T) + 0.5) / T * SPAN - SPAN / 2
    x, z = np.meshgrid(g, g)
    r, a = np.hypot(x, z), np.arctan2(z, x) % (2 * np.pi)
    reach = np.interp(a, np.append(ang, 2 * np.pi), np.append(edge, edge[0]))
    # past the edge the map reads back in, so the paint bleeds outward
    rs = np.minimum(r / R, 2 - r / R) * reach
    mx, my = (cx + np.cos(a) * rs).astype(np.float32), (cy + np.sin(a) * rs).astype(np.float32)
    _, (iy, ix) = ndimage.distance_transform_edt(~seen["at"], return_indices=True)
    out = {"r": r / R, "a": a}
    for key in ("height", "color", "normal", "rough", "metal"):
        out[key] = cv2.remap(seen[key][iy, ix].astype(np.float32), mx, my, cv2.INTER_LINEAR,
                             borderMode=cv2.BORDER_REPLICATE)
    out["normal"] /= np.maximum(np.linalg.norm(out["normal"], axis=-1, keepdims=True), 1e-9)
    out["height"] *= ACROSS / (2 * edge.mean() * seen["scale"])  # studs
    return out


def mended(m: dict) -> dict:
    """The tray's brown and the next token's gold off the outer edge: there,
    a texel whose colour strays from its ring's takes the ring's, keeping
    its own light and dark within reason."""
    lab = cv2.cvtColor(np.clip(m["color"], 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    rim = (m["r"] > 0.8) & (m["r"] < 0.9)
    own = np.median(lab[rim], 0)
    spread = np.maximum(np.percentile(np.abs(lab[rim] - own), 75, axis=0), (4, 2, 2))
    off = np.hypot((lab[..., 1] - own[1]) / spread[1], (lab[..., 2] - own[2]) / spread[2])
    dark = np.clip((own[0] - lab[..., 0] - 14) / 12, 0, 1)
    k = np.clip((off - 3.2) / 2, 0, 1)
    k = np.maximum(k, dark) * np.clip((m["r"] - 0.88) / 0.05, 0, 1)
    k = ndimage.gaussian_filter(k, 2.0)[..., None]
    light = np.clip(lab[..., 0], own[0] - 12, own[0] + 16)
    fixed = np.stack([light, np.full_like(light, own[1]), np.full_like(light, own[2])], -1)
    lab = lab * (1 - k) + fixed.astype(np.float32) * k
    m["color"] = np.clip(cv2.cvtColor(lab.astype(np.float32), cv2.COLOR_LAB2RGB), 0, 1)
    for key in ("rough", "metal"):
        m[key] = m[key] * (1 - k[..., 0]) + np.median(m[key][rim]) * k[..., 0]
    return m


def shape(m: dict) -> np.ndarray:
    """The top's height in studs from the token's middle, its highest at
    THICK / 2 and its edge rounded over."""
    h = ndimage.gaussian_filter(m["height"], 1.6)
    inside = m["r"] < 0.99
    floor, peak = np.percentile(h[inside], 3), np.percentile(h[inside], 99.7)
    h = np.clip((h - floor) / (peak - floor), 0, 1) * RELIEF
    h = h + THICK / 2 - RELIEF
    # Meshy's own bevel is mostly cut off by INSET: a small round one instead
    d = np.clip((m["r"] - 0.965) / 0.035, 0, 1)
    return h - 0.05 * (1 - np.sqrt(np.maximum(1 - d * d, 0)))


def sample(h: np.ndarray, xz: np.ndarray) -> np.ndarray:
    px = (xz + SPAN / 2) / SPAN * T - 0.5
    return ndimage.map_coordinates(h, [px[:, 1], px[:, 0]], order=1, mode="nearest")


def surface(h: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Points (x, z) and triangles over the disc, its own shape followed: a
    point is added wherever the surface so far is furthest off, and rows of
    them run down both lips of the cut so the halves come apart there."""
    a = np.arange(SIDES) / SIDES * 2 * np.pi + np.pi / SIDES
    edge = np.stack([np.cos(a), np.sin(a)], 1) * R
    zc = np.sqrt(R * R - GAP * GAP)
    # the outline's pieces are straight: keep the lips' ends on them
    zc = min(zc, float(R * np.cos(np.pi / SIDES)))
    lip = np.linspace(-zc, zc, 61)
    lips = np.concatenate([np.stack([np.full_like(lip, s * GAP), lip], 1) for s in (-1, 1)])
    pts = np.concatenate([edge, lips])
    g = np.linspace(-R, R, 260)
    gx, gz = np.meshgrid(g, g)
    q = np.stack([gx.ravel(), gz.ravel()], 1)
    q = q[(np.hypot(q[:, 0], q[:, 1]) < R * 0.975) & (np.abs(q[:, 0]) > GAP + 0.045)]
    want = sample(h, q)
    added = 0
    while added < POINTS:
        tri = Delaunay(pts)
        s = tri.find_simplex(q)
        tr = tri.transform[s]
        b = np.einsum("nij,nj->ni", tr[:, :2], q - tr[:, 2])
        b = np.c_[b, 1 - b.sum(1)]
        have = (b * sample(h, pts)[tri.simplices[s]]).sum(1)
        miss = np.abs(have - want)
        miss[s < 0] = 0
        take: list[int] = []
        for i in np.argsort(-miss)[:4000]:
            if miss[i] < 0.002 or len(take) >= 40:
                break
            if all(np.hypot(*(q[i] - q[j])) > 0.09 for j in take):
                take.append(int(i))
        if not take:
            break
        pts = np.concatenate([pts, q[take]])
        added += len(take)
    tri = Delaunay(pts).simplices
    # anticlockwise from above: with y up, x across and z toward the viewer
    v = pts[tri]
    e1, e2 = v[:, 1] - v[:, 0], v[:, 2] - v[:, 0]
    turn = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]
    tri[turn > 0] = tri[turn > 0][:, ::-1]
    area = np.abs(turn)
    return pts, tri[area > 1e-7]


def uv_at(xz: np.ndarray) -> np.ndarray:
    return np.stack([(xz[..., 0] + SPAN / 2) / SPAN, 1 - (xz[..., 1] + SPAN / 2) / SPAN], -1)


def solid(pts: np.ndarray, tri: np.ndarray, h: np.ndarray, side: int,
          plain: tuple[float, float, float] = (0.8, 3.0, 3.0)) -> np.ndarray:
    """The whole token (side 0) or its left (-1) or right (1) half as
    triangles for the FBX, a normal at each corner. `plain`: how far out in
    the dish the cut's paint starts, and how many times over it is drawn
    out down the cut and along it."""
    if side:
        x = pts[tri][..., 0]
        crosses = (x.min(1) < side * GAP - 1e-9) & (x.max(1) > side * GAP + 1e-9)
        if crosses.any():
            raise SystemExit(f"{int(crosses.sum())} triangles cross the cut")
        tri = tri[(x * side).min(1) >= GAP - 1e-9]
    y = sample(h, pts)
    top = np.stack([pts[:, 0], y, pts[:, 1]], 1)
    low = -THICK / 2
    P, UV, N = [top[tri]], [uv_at(pts[tri])], [np.broadcast_to((0.0, 1.0, 0.0), (len(tri), 3, 3))]
    # the underside: the coin's face again, turned so it reads from below
    under = np.stack([pts[:, 0], np.full(len(pts), low), pts[:, 1]], 1)[tri[:, ::-1]]
    P.append(under)
    UV.append(uv_at(under[..., [0, 2]] * (-1, 1)))
    N.append(np.broadcast_to((0.0, -1.0, 0.0), (len(tri), 3, 3)))
    # the walls, round the outline and down the cut: every edge only one triangle has
    e = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]])
    key = np.sort(e, 1)
    _, first, count = np.unique(key, axis=0, return_index=True, return_counts=True)
    for i, j in e[first[count == 1]]:
        a, b = top[i], top[j]
        cut = side != 0 and abs(pts[i, 0] - side * GAP) < 1e-6 and abs(pts[j, 0] - side * GAP) < 1e-6
        quad = np.array([a, [a[0], low, a[2]], [b[0], low, b[2]], b])

        def fold(q: np.ndarray) -> np.ndarray:
            down = THICK / 2 - q[:, 1:2]
            xz = q[:, [0, 2]]
            if cut:  # plain metal (or stone) from the dish beside the emblem
                return uv_at(np.c_[side * (plain[0] + down[:, 0] / plain[1]), xz[:, 1] / plain[2]])
            r = np.linalg.norm(xz, axis=1, keepdims=True)
            return uv_at(xz / r * (R - down))

        uv = fold(quad)
        if cut:
            n = np.broadcast_to((-float(side), 0.0, 0.0), (4, 3))
        else:
            n = quad * (1, 0, 1)
            n = n / np.linalg.norm(n, axis=1, keepdims=True)
        for k in ((0, 1, 2), (0, 2, 3)):
            t3 = quad[list(k)]
            face = np.cross(t3[1] - t3[0], t3[2] - t3[0])
            k = list(k) if face @ n[0] > 0 else list(k)[::-1]
            P.append(quad[k][None])
            UV.append(uv[k][None])
            N.append(n[k][None])
    p, uv, n = np.concatenate(P), np.concatenate(UV), np.concatenate(N)
    rec = np.zeros(len(p), fbx.SMOOTH_RECORD)
    rec["p"], rec["uv"], rec["c"], rec["vn"] = p, uv, 1.0, n
    f = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    rec["n"] = f / np.maximum(np.linalg.norm(f, axis=1, keepdims=True), 1e-12)
    return rec


def write_maps(name: str, m: dict) -> None:
    def save(key: str, img: np.ndarray) -> None:
        Image.fromarray(np.clip(img * 255 + 0.5, 0, 255).astype(np.uint8)).save(MAPS / f"Token{name}_{key}.png")

    n = m["normal"].copy()
    # the edge's own round-over, the one `shape` cuts
    d = np.clip((m["r"] - 0.965) / 0.035, 0, 1)
    tilt = (d * 0.9)[..., None] * np.stack([np.cos(m["a"]), np.zeros_like(d), np.sin(m["a"])], -1)
    n = n * (1 - d[..., None] * 0.5) + tilt
    n[..., 1] = np.maximum(n[..., 1], 0.25)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    # red to the map's right (x), green to its top (-z)
    save("Normal", np.stack([n[..., 0], -n[..., 2], n[..., 1]], -1) / 2 + 0.5)
    save("Color", m["color"])
    save("Roughness", np.clip(m["rough"], 0.28, 0.85))
    save("Metalness", np.clip(m["metal"], 0, 1) * SOLID)


def shaded(rec: np.ndarray, name: str, S: int = 420, pitch: float = 38, yaw: float = 0) -> np.ndarray:
    """A plain lit look at a mesh in its maps, for checking by eye."""
    read = lambda k: np.asarray(Image.open(MAPS / f"Token{name}_{k}.png").convert("RGB"), np.float32) / 255  # noqa: E731
    C, NM = read("Color"), read("Normal") * 2 - 1
    cy, sy, cp, sp = np.cos(np.radians(yaw)), np.sin(np.radians(yaw)), np.cos(np.radians(pitch)), np.sin(np.radians(pitch))
    rot = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    p = rec["p"] @ rot.T
    X, Y = (p[..., 0] / 2.0 + 1) * S / 2, (-p[..., 1] / 2.0 + 1) * S / 2
    img, zb = np.full((S, S, 3), 0.16), np.full((S, S), -1e9)
    sun = np.array([-0.45, 0.8, 0.4]) / np.linalg.norm([-0.45, 0.8, 0.4])
    e1, e2 = rec["p"][:, 1] - rec["p"][:, 0], rec["p"][:, 2] - rec["p"][:, 0]
    d1, d2 = rec["uv"][:, 1] - rec["uv"][:, 0], rec["uv"][:, 2] - rec["uv"][:, 0]
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    det = np.where(np.abs(det) < 1e-12, 1e-12, det)[:, None]
    tt, bb = (e1 * d2[:, 1:] - e2 * d1[:, 1:]) / det, (e2 * d1[:, :1] - e1 * d2[:, :1]) / det
    for i in range(len(rec)):
        xs, ys = X[i], Y[i]
        d = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if d <= 1e-9 and d >= -1e-9:
            continue
        if (rec["n"][i] @ rot.T)[2] <= 0:
            continue
        x0, x1, y0, y1 = max(int(xs.min()), 0), min(int(xs.max()) + 1, S - 1), max(int(ys.min()), 0), min(int(ys.max()) + 1, S - 1)
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / d
        l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / d
        L = np.stack([l0, l1, 1 - l0 - l1], -1)
        z = (L * p[i, :, 2]).sum(-1)
        win = (slice(y0, y1 + 1), slice(x0, x1 + 1))
        ok = (L >= -1e-3).all(-1) & (z > zb[win])
        if not ok.any():
            continue
        st = L[ok] @ rec["uv"][i]
        iy, ix = np.clip(((1 - st[:, 1]) * T).astype(int), 0, T - 1), np.clip((st[:, 0] * T).astype(int), 0, T - 1)
        n = L[ok] @ rec["vn"][i]
        t = tt[i] - n * (n @ tt[i])[:, None]
        b = bb[i] - n * (n @ bb[i])[:, None]
        t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
        b /= np.maximum(np.linalg.norm(b, axis=1, keepdims=True), 1e-9)
        q = NM[iy, ix]
        n = t * q[:, :1] + b * q[:, 1:2] + n * q[:, 2:3]
        lit = 0.42 + 0.75 * np.maximum(n @ sun, 0)
        zb[win][ok] = z[ok]
        img[win][ok] = np.clip((C[iy, ix] ** 2.2) * lit[:, None] * 1.25, 0, 1) ** (1 / 2.2)
    return (img * 255).astype(np.uint8)


def main() -> None:
    import trimesh

    OUT.mkdir(exist_ok=True)
    MAPS.mkdir(parents=True, exist_ok=True)
    mesh = trimesh.load(GLB, force="mesh", process=False)
    mat = mesh.visual.material

    def grab(tex) -> np.ndarray:
        return np.asarray(tex.convert("RGB"), np.float32) / 255

    mr = grab(mat.metallicRoughnessTexture)
    maps = {"color": grab(mat.baseColorTexture), "normal": grab(mat.normalTexture) * 2 - 1,
            "rough": mr[..., 1], "metal": mr[..., 2]}
    meshes, spec, rows = [], {"across": ACROSS, "thick": THICK, "dips": {}, "parts": []}, []
    import snow

    tops = {name: mended(rounded(look_down(mesh, pick(mesh, *corner), maps))) for name, corner in TOKENS.items()}
    tops["Snow"] = snow.top(tops["Gold"])
    for name, m in tops.items():
        write_maps(name, m)
        h = shape(m)
        pts, tri = surface(h)
        row = []
        for tail, side in (("", 0), ("Left", -1), ("Right", 1)):
            rec = solid(pts, tri, h, side, *([snow.PLAIN] if name == "Snow" else []))
            meshes.append((f"Token{name}{tail}", rec))
            lo, hi = rec["p"].reshape(-1, 3).min(0), rec["p"].reshape(-1, 3).max(0)
            spec["parts"].append({"name": f"Token{name}{tail}", "triangles": int(len(rec)),
                                  "min": lo.round(6).tolist(), "max": hi.round(6).tolist()})
            row.append(shaded(rec, name, yaw={0: 0, -1: -50, 1: 50}[side], pitch=38 if side == 0 else 30))
        rows.append(np.vstack(row))
        dip = THICK / 2 - float(sample(h, np.zeros((1, 2)))[0])  # the face at the nail, below the top
        spec["dips"][name] = round(dip, 3)
        print(f"{name}: {spec['parts'][-3]['triangles']} tris, metal {np.median(m['metal']):.2f}, "
              f"rough {np.median(m['rough']):.2f}, face {dip:.3f} below the top at the nail")
    (OUT / "tokens.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    (OUT / "tokens.json").write_text(json.dumps(spec, indent=1) + "\n")
    Image.fromarray(np.hstack(rows)).save(OUT / "preview.png")


if __name__ == "__main__":
    main()
