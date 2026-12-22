"""Cuts a Meshy "16 slabs on a tray" model into 16 game-ready slabs.

One Meshy run per batch of 16 materials (tray_prompts.json: a Nano Banana
picture of the tray, then image-to-3d with smart topology) makes a tray
holding a 4 x 4 grid of slabs, each slab its own piece of the mesh. This:

1. finds the pieces (faces joined by shared corners) and keeps the ones of
   about one size that stand above the tray: the slabs. Where Meshy welded
   most slabs to the tray's floor (one piece for all of it), the mesh is
   cut just above the floor and the slabs are what stands on it;
2. turns the model so the slabs lie face up, square to the axes, and puts
   each slab in a cell of a 4 x 4 lattice spanning the slabs' centres, row
   by row from the back. A slab Meshy fused or left out leaves its cell
   empty (reported as missing) instead of shifting the names after it; a
   slab under 0.6 of the middle slab's footprint is flagged broken;
3. decides which way round the grid is (Meshy can lay the picture's grid
   down any quarter turn round) by the slabs' colours against the
   materials' game colours, and reports each slab's colour difference so a
   wrongly painted slab shows. Colours are kept as Meshy painted them: a
   slab far from its game colour is flagged (FAR), never recoloured, so a
   slab given the wrong material can't be hidden. Stone, wood, organic and
   gem slabs lose any metalness;
4. turns each slab on its own so its long side runs along X and scales
   it evenly to the bench slab's width (Shared.BlockLooks.SIZE.X, 7.92
   studs), keeping the height and depth Meshy gave it, base centred on
   the origin (--size W,H,D stretches every slab to one box instead);
5. bakes each slab's own textures (base colour, normal, metallic-roughness;
   TEX x TEX) onto a box-projected layout: the top gets most of the space,
   then the long sides, the ends and the underside.

    python3 tools/slabs/tray_split.py BATCH [--folder DIR] [--size W,H,D]
                                            [--turns 0-3] [--order id,...]

Reads tools/slabs/meshy_trays/DIR/model.glb (DIR defaults to BATCHv2);
writes DIR/slabs/<material>.glb, DIR/manifest.json, DIR/sheet.png (the
16 slabs rendered from the baked textures) and DIR/check.png (the Nano
Banana picture beside the model seen from above, each slab labelled with
the material it was given), both for checking by eye.
Needs numpy, trimesh, opencv-python and Pillow.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

import cv2
import numpy as np
import trimesh
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
TRAYS = HERE / "meshy_trays"
PROMPTS = HERE / "tray_prompts.json"
SIZE = (7.92, 0.42, 3.28)  # Shared.BlockLooks.SIZE
TEX = 1024
PAD = 6  # pixels round each chart
FAR = 35.0  # a slab further than this from its game colour (Lab) is flagged for a look
NOT_METAL = {"stone", "wood", "organic", "gem"}  # families whose slabs get no metalness


def load(path: Path) -> trimesh.Trimesh:
    mesh = trimesh.load(path, force="mesh", process=False)
    if not isinstance(mesh, trimesh.Trimesh):
        raise SystemExit(f"{path}: not one mesh")
    return mesh


def turn(mesh: trimesh.Trimesh, r: np.ndarray) -> None:
    m = np.eye(4)
    m[:3, :3] = r
    mesh.apply_transform(m)


def face_up(mesh: trimesh.Trimesh, sign: float) -> None:
    """Turns the tray's thinnest direction to Y (Meshy may stand the tray
    up like a cabinet), `sign` choosing which face looks up."""
    v = mesh.vertices - mesh.vertices.mean(0)
    _, vecs = np.linalg.eigh(np.cov(v.T))
    n = vecs[:, 0] * sign  # least spread: the tray's normal
    u = np.array([0.0, 1.0, 0.0])
    axis = np.cross(n, u)
    s, c = np.linalg.norm(axis), float(n @ u)
    if s < 1e-9:
        r = np.eye(3) if c > 0 else np.diag([1.0, -1.0, -1.0])
    else:
        k = axis / s
        K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
        r = np.eye(3) + s * K + (1 - c) * (K @ K)
    turn(mesh, r)


def square_up(mesh: trimesh.Trimesh) -> None:
    """Turns the tray about Y so its footprint is square to X and Z."""
    (_, _, ang) = cv2.minAreaRect(mesh.vertices[:, [0, 2]].astype(np.float32))
    best = None
    for a in (ang, -ang):
        t = np.radians(a)
        c, s = np.cos(t), np.sin(t)
        r = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
        q = mesh.vertices @ r.T
        area = np.ptp(q[:, 0]) * np.ptp(q[:, 2])
        if best is None or area < best[0] - 1e-12:
            best = (area, r)
    turn(mesh, best[1])


def quarter_turn(mesh: trimesh.Trimesh) -> None:
    turn(mesh, np.array([[0.0, 0, 1], [0, 1, 0], [-1, 0, 0]]))


def quarter_turns(mesh: trimesh.Trimesh, n: int) -> None:
    for _ in range(n % 4):
        quarter_turn(mesh)


def pieces(mesh: trimesh.Trimesh) -> list[np.ndarray]:
    """Face indices of each piece: faces joined through corners at the same
    place (texture seams do not split a piece)."""
    g = trimesh.Trimesh(mesh.vertices.copy(), mesh.faces.copy(), process=False)
    g.merge_vertices(merge_tex=True, merge_norm=True)
    groups = trimesh.graph.connected_components(g.face_adjacency, nodes=np.arange(len(g.faces)), min_len=1)
    return [np.asarray(sorted(x)) for x in groups]


def welded_pieces(mesh: trimesh.Trimesh) -> list[np.ndarray]:
    """Pieces when Meshy welded the slabs to the tray's floor (one piece for
    tray and slabs): the mesh is cut just above the floor, the lowest wide
    upward-facing level, and what stands above it splits into the rim and
    the slabs (the slabs lose the sliver of their sides below the cut)."""
    v, c, n, a = mesh.vertices, mesh.triangles_center, mesh.face_normals, mesh.area_faces
    y0, h = float(v[:, 1].min()), float(np.ptp(v[:, 1]))
    up = n[:, 1] > 0.9
    hist, edges = np.histogram(c[up, 1], bins=40, range=(y0, y0 + h), weights=a[up])
    k = int(np.flatnonzero(hist > 0.1 * hist.max())[0])
    while k + 1 < len(hist) and hist[k + 1] > 0.05 * hist.max():
        k += 1
    keep = np.flatnonzero(c[:, 1] > edges[k + 1] + 0.01 * h)
    if len(keep) == 0:
        return []
    g = trimesh.Trimesh(v.copy(), mesh.faces.copy(), process=False)
    g.merge_vertices(merge_tex=True, merge_norm=True)
    sub = g.faces[keep]
    comps = trimesh.graph.connected_components(trimesh.graph.face_adjacency(sub), nodes=np.arange(len(sub)), min_len=1)
    return [np.asarray(sorted(keep[np.asarray(x)])) for x in comps]


def welded_extra(mesh: trimesh.Trimesh, loose: list[np.ndarray]) -> list[np.ndarray]:
    """Slabs cut off above the tray's floor (welded_pieces) whose middle is
    not within half a slab of a loose slab's: the few Meshy welded to the
    tray while the rest came loose."""
    if not loose:
        return []

    def middle(idx):
        return mesh.vertices[mesh.faces[idx].ravel()].mean(0)[[0, 2]]

    have = np.array([middle(i) for i in loose])
    width = float(np.median([np.ptp(mesh.vertices[mesh.faces[i].ravel()][:, [0, 2]], axis=0).min() for i in loose]))
    extra = []
    for idx in slab_pieces(mesh, welded_pieces(mesh)):
        if np.linalg.norm(have - middle(idx), axis=1).min() > 0.5 * width:
            extra.append(idx)
    if extra:
        print(f"{len(extra)} slabs welded to the tray: cut above its floor, the rest loose")
    return extra


def slab_pieces(mesh: trimesh.Trimesh, groups: list[np.ndarray]) -> list[np.ndarray]:
    """The pieces that are slabs: of about one footprint, not flat scraps,
    not the tray (the piece with the largest footprint)."""
    info = []
    for idx in groups:
        p = mesh.vertices[mesh.faces[idx].ravel()]
        ext = p.max(0) - p.min(0)
        info.append((idx, ext[0] * ext[2], ext))
    if not info:
        return []
    tray = max(range(len(info)), key=lambda i: info[i][1])
    # not flat against their longest side: the tray's floor and walls can
    # come as long thin strips bigger than the slabs
    rest = [x for i, x in enumerate(info) if i != tray and x[2][1] > 0.1 * max(x[2][0], x[2][2])]
    if not rest:
        return []
    # the slabs: the group of pieces of about one footprint that covers the
    # most of the tray (small scraps come in groups too, but cover little)
    areas = np.array([a for _, a, _ in rest])
    best = None
    for a in areas:
        members = (areas > 0.5 * a) & (areas < 2.0 * a)
        cover = float(areas[members].sum())
        if members.sum() >= 4 and (best is None or cover > best[0]):
            best = (cover, members)
    if best is None:
        return []
    return [rest[i][0] for i in np.flatnonzero(best[1])]


def top_share(mesh: trimesh.Trimesh, slab_faces: np.ndarray, res: int = 192) -> float:
    """How much of the view from straight above shows slab faces (the tray
    right way up shows the slabs; upside down, its floor)."""
    v, f = mesh.vertices, mesh.faces
    lo, hi = v[:, [0, 2]].min(0), v[:, [0, 2]].max(0)
    px = float((hi - lo).max() / res)
    h, w = int(np.ceil((hi - lo)[1] / px)) + 2, int(np.ceil((hi - lo)[0] / px)) + 2
    top = np.full((h, w), -np.inf, np.float32)
    who = np.full((h, w), -1, np.int64)
    tri = v[f]
    for t in np.argsort(tri[:, :, 1].max(1)):
        pts = np.round((tri[t][:, [0, 2]] - lo) / px).astype(np.int32)
        x0, y0 = pts.min(0)
        x1, y1 = pts.max(0) + 1
        layer = np.zeros((y1 - y0, x1 - x0), np.uint8)
        cv2.fillConvexPoly(layer, pts - [x0, y0], 1)
        m = layer.astype(bool)
        y = tri[t][:, 1].max()
        sub_t, sub_w = top[y0:y1, x0:x1], who[y0:y1, x0:x1]
        m &= y >= sub_t
        sub_t[m] = y
        sub_w[m] = t
    seen = who[who >= 0]
    return float(np.isin(seen, slab_faces).mean()) if len(seen) else 0.0


ROWS = COLS = 4  # every tray is 4 x 4 (tray_prompts.json: 16 materials a batch)


def grid(centres: np.ndarray, areas: np.ndarray) -> list[tuple[int, int, int]]:
    """(slab, row, column) on the tray's 4 x 4 lattice, rows from the back
    (-Z), columns left to right, the lattice spanning the slabs' centres. A
    cell with no slab (Meshy fused it into the tray or broke it up) stays
    empty, so the slabs after it keep their own materials instead of
    taking the next one's; where two pieces land in one cell the bigger
    one counts."""
    lo, hi = centres.min(0), centres.max(0)
    span = np.maximum(hi - lo, 1e-9)
    col = np.clip(np.round((centres[:, 0] - lo[0]) / span[0] * (COLS - 1)), 0, COLS - 1).astype(int)
    row = np.clip(np.round((centres[:, 1] - lo[1]) / span[1] * (ROWS - 1)), 0, ROWS - 1).astype(int)
    best: dict[tuple[int, int], int] = {}
    for k in range(len(centres)):
        cell = (int(row[k]), int(col[k]))
        if cell not in best or areas[k] > areas[best[cell]]:
            best[cell] = k
    return [(k, r, c) for (r, c), k in sorted(best.items())]


def srgb_to_lab(rgb: np.ndarray) -> np.ndarray:
    px = np.clip(np.asarray(rgb, np.float32).reshape(1, -1, 3) / 255.0, 0, 1)
    return cv2.cvtColor(px, cv2.COLOR_RGB2Lab).reshape(-1, 3)


def top_colour(mesh: trimesh.Trimesh, idx: np.ndarray, tex: np.ndarray) -> np.ndarray:
    """The slab's mean colour seen from above (sRGB), from its upward faces."""
    f = mesh.faces[idx]
    n = mesh.face_normals[idx]
    area = mesh.area_faces[idx] * np.clip(n[:, 1], 0, None)
    uv = mesh.visual.uv[f].mean(1)
    h, w = tex.shape[:2]
    rows = np.clip(((1 - uv[:, 1]) * h).astype(int), 0, h - 1)
    cols = np.clip((uv[:, 0] * w).astype(int), 0, w - 1)
    c = tex[rows, cols].astype(np.float64)
    return (c * area[:, None]).sum(0) / max(area.sum(), 1e-12)


def catalogue() -> dict[str, tuple[np.ndarray, str]]:
    """Each material's game colour (sRGB) and family, from Shared.Config."""
    s = (ROOT / "src" / "shared" / "Config.luau").read_text()
    pat = re.compile(r'\bm\(\s*"([^"]+)",\s*"[^"]+",\s*[0-9_.e]+,\s*"([^"]+)",\s*"#([0-9A-Fa-f]{6})"', re.S)
    return {k: (np.array([int(h[i : i + 2], 16) for i in (0, 2, 4)], np.float64), fam) for k, fam, h in pat.findall(s)}


def check_view(mesh: trimesh.Trimesh, slabs: list, cells: list, names: list, picture: Path, path: Path) -> None:
    """The Nano Banana picture beside the turned model seen from straight
    above, each slab labelled with the material it was given."""
    tex = np.asarray(mesh.visual.material.baseColorTexture.convert("RGB"))
    uv, v = mesh.visual.uv, mesh.vertices
    lo, hi = v[:, [0, 2]].min(0), v[:, [0, 2]].max(0)
    W = 900
    sc = (W - 40) / (hi - lo).max()
    img = np.full((int((hi - lo)[1] * sc) + 40, W, 3), 60, np.uint8)
    th, tw = tex.shape[:2]
    for fi in np.argsort(v[mesh.faces][:, :, 1].mean(1)):  # low to high, so tops win
        tri = mesh.faces[fi]
        u = uv[tri].mean(0)
        c = tex[int((1 - u[1] % 1) * (th - 1)), int((u[0] % 1) * (tw - 1))]
        cv2.fillConvexPoly(img, ((v[tri][:, [0, 2]] - lo) * sc + 20).astype(np.int32), tuple(int(x) for x in c))
    for k, r, c in cells:
        x, y = ((v[mesh.faces[slabs[k]].ravel()].mean(0)[[0, 2]] - lo) * sc + 20).astype(int)
        name = names[r * COLS + c] if r * COLS + c < len(names) else "?"
        for col, w in (((0, 0, 0), 3), ((255, 255, 255), 1)):
            cv2.putText(img, name, (x - 70, y + 5), cv2.FONT_HERSHEY_SIMPLEX, 0.55, col, w, cv2.LINE_AA)
    if picture.exists():
        ref = np.asarray(Image.open(picture).convert("RGB"))
        h = max(img.shape[0], 600)
        ref = cv2.resize(ref, (int(ref.shape[1] * h / ref.shape[0]), h))
        pad = np.full((h, img.shape[1], 3), 60, np.uint8)
        pad[: img.shape[0]] = img
        img = np.hstack([ref, pad])
    Image.fromarray(img).save(path)


# -- baking ------------------------------------------------------------------


def charts(size) -> dict[str, tuple[float, float, float, float, float]]:
    """Each chart's rectangle in the texture, in pixels (x, y, w, h), and its
    pixels per stud: top; the two long sides; the two ends; the underside at
    half scale."""
    W, H, D = size
    rows_h = D + 2 * H + H + D / 2
    s = min((TEX - 2 * PAD) / W, (TEX - 10 * PAD) / rows_h, (TEX - 3 * PAD) / (2 * D))
    out, y = {}, PAD
    out["+y"] = (PAD, y, W * s, D * s, s)
    y += D * s + 2 * PAD
    out["+z"] = (PAD, y, W * s, H * s, s)
    y += H * s + 2 * PAD
    out["-z"] = (PAD, y, W * s, H * s, s)
    y += H * s + 2 * PAD
    out["+x"] = (PAD, y, D * s, H * s, s)
    out["-x"] = (PAD + D * s + 2 * PAD, y, D * s, H * s, s)
    y += H * s + 2 * PAD
    out["-y"] = (PAD, y, W * s / 2, D * s / 2, s / 2)
    return out


def project(p: np.ndarray, chart: str, size, rect) -> np.ndarray:
    """Points on the box to texture pixels (column, row) in their chart."""
    W, H, D = size
    x0, y0, _, _, s = rect
    x, y, z = p[:, 0] + W / 2, p[:, 1], p[:, 2] + D / 2
    a, b = {
        "+y": (x, z),
        "-y": (x, D - z),
        "+z": (x, H - y),
        "-z": (W - x, H - y),
        "+x": (D - z, H - y),
        "-x": (z, H - y),
    }[chart]
    return np.stack([x0 + a * s, y0 + b * s], 1)


def frames(p: np.ndarray, uv: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Per face: tangent, bitangent and normal (unit) from corner positions
    (F, 3, 3) and texture coordinates (F, 3, 2), the bitangent along +V."""
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d1, d2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    n = np.cross(e1, e2)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    det = np.where(np.abs(det) < 1e-12, 1e-12, det)
    t = (e1 * d2[:, 1:2] - e2 * d1[:, 1:2]) / det[:, None]
    b = (e2 * d1[:, 0:1] - e1 * d2[:, 0:1]) / det[:, None]
    t -= n * (t * n).sum(1, keepdims=True)
    t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-12)
    hand = np.sign((np.cross(n, t) * b).sum(1))
    hand[hand == 0] = 1
    b = np.cross(n, t) * hand[:, None]
    return t, b, n


def bake(v: np.ndarray, f: np.ndarray, uv0: np.ndarray, maps: dict, size):
    """New per-corner texture coordinates for the slab (box projection) and
    its own maps sampled from the tray's (base colour, normal re-expressed
    in the new layout's tangent frames, metallic-roughness)."""
    rects = charts(size)
    p = v[f]
    n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    axis = np.abs(n).argmax(1)
    sign = np.sign(n[np.arange(len(f)), axis])
    names = np.array([("+" if s >= 0 else "-") + "xyz"[a] for a, s in zip(axis, sign)])
    pix = np.zeros((len(f), 3, 2))
    for c, rect in rects.items():
        k = names == c
        if k.any():
            pix[k] = project(p[k].reshape(-1, 3), c, size, rect).reshape(-1, 3, 2)
    uv1 = np.stack([pix[..., 0] / TEX, 1 - pix[..., 1] / TEX], -1)  # bottom-left origin, as trimesh keeps it
    # which face covers each texel, and where in it
    who = np.full((TEX, TEX), -1, np.int64)
    bary = np.zeros((TEX, TEX, 3), np.float32)
    for i in range(len(f)):
        xs, ys = pix[i, :, 0], pix[i, :, 1]
        x0, x1 = max(int(np.floor(xs.min())) - 1, 0), min(int(np.ceil(xs.max())) + 1, TEX - 1)
        y0, y1 = max(int(np.floor(ys.min())) - 1, 0), min(int(np.ceil(ys.max())) + 1, TEX - 1)
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        d = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if abs(d) < 1e-9:
            continue
        l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / d
        l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / d
        l2 = 1 - l0 - l1
        m = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
        sw, sb = who[y0 : y1 + 1, x0 : x1 + 1], bary[y0 : y1 + 1, x0 : x1 + 1]
        sw[m] = i
        sb[m] = np.stack([l0, l1, l2], -1)[m]
    covered = who >= 0
    fi = np.where(covered, who, 0)
    src = (bary[..., :, None] * uv0[f][fi]).sum(-2)  # the old texture coordinate under each texel
    out = {}
    for key, img in maps.items():
        h, w = img.shape[:2]
        mx = (src[..., 0] * w - 0.5).astype(np.float32)
        my = ((1 - src[..., 1]) * h - 0.5).astype(np.float32)
        out[key] = cv2.remap(img, mx, my, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
    if "normal" in out:
        t0, b0, n0 = frames(p, uv0[f])
        t1, b1, n1 = frames(p, uv1)
        ts = out["normal"].astype(np.float32) / 127.5 - 1
        obj = ts[..., 0:1] * t0[fi] + ts[..., 1:2] * b0[fi] + ts[..., 2:3] * n0[fi]
        new = np.stack([(obj * t1[fi]).sum(-1), (obj * b1[fi]).sum(-1), (obj * n1[fi]).sum(-1)], -1)
        new /= np.maximum(np.linalg.norm(new, axis=-1, keepdims=True), 1e-6)
        out["normal"] = np.clip((new + 1) * 127.5, 0, 255).astype(np.uint8)
    for key, img in out.items():
        out[key] = bleed(img, covered, {"normal": (128, 128, 255)}.get(key))
    return uv1, out


def bleed(img: np.ndarray, covered: np.ndarray, empty=None, steps: int = PAD + 2) -> np.ndarray:
    """Grows each chart's edge colours outward so seams do not show."""
    img = img.copy()
    mask = covered.copy()
    k = np.ones((3, 3), np.uint8)
    for _ in range(steps):
        grown = cv2.dilate(mask.astype(np.uint8), k).astype(bool) & ~mask
        if not grown.any():
            break
        acc = cv2.blur(np.where(mask[..., None], img, 0).astype(np.float32), (3, 3))
        cnt = cv2.blur(mask.astype(np.float32), (3, 3))[..., None]
        img[grown] = (acc[grown] / np.maximum(cnt[grown], 1e-6)).astype(img.dtype)
        mask |= grown
    if empty is not None:
        img[~mask] = empty
    else:
        img[~mask] = img[mask].mean(0).astype(img.dtype) if mask.any() else 0
    return img


def to_box(v: np.ndarray, size) -> tuple[np.ndarray, list[float]]:
    """Moves the slab so its base is centred on the origin and scales it:
    evenly to the bench slab's width when `size` is None, else stretched to
    exactly `size`; returns the scale along each axis."""
    lo, hi = v.min(0), v.max(0)
    centre = np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2])
    if size is None:
        k = np.full(3, SIZE[0] / (hi[0] - lo[0]))
    else:
        k = np.asarray(size) / (hi - lo)
    return (v - centre) * k, [float(x) for x in k]


def slab_mesh(mesh: trimesh.Trimesh, idx: np.ndarray):
    """The slab's own vertices, faces and texture coordinates, with a flat
    underside added if the slab is open below."""
    f = mesh.faces[idx]
    used, inv = np.unique(f.ravel(), return_inverse=True)
    v = mesh.vertices[used].copy()
    uv = mesh.visual.uv[used].copy()
    f = inv.reshape(-1, 3)
    probe = trimesh.Trimesh(v, f, process=False)
    probe.merge_vertices()
    if not probe.is_watertight:
        y0 = v[:, 1].min()
        x0, x1, z0, z1 = v[:, 0].min(), v[:, 0].max(), v[:, 2].min(), v[:, 2].max()
        quad = np.array([[x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1]])
        top = v[:, 1] > np.percentile(v[:, 1], 80)
        centre = uv[top].mean(0) if top.any() else uv.mean(0)
        f = np.vstack([f, np.array([[0, 1, 2], [0, 2, 3]]) + len(v)])
        v = np.vstack([v, quad])
        uv = np.vstack([uv, np.repeat(centre[None], 4, 0)])
    return v, f, uv


def export(path: Path, v: np.ndarray, f: np.ndarray, uv1: np.ndarray, maps: dict, factors) -> None:
    """One GLB: corners split per face so each keeps its chart's texture
    coordinate, then joined again where position and coordinate agree."""
    vv = v[f].reshape(-1, 3)
    uu = uv1.reshape(-1, 2)
    ff = np.arange(len(vv)).reshape(-1, 3)
    mat = trimesh.visual.material.PBRMaterial(
        baseColorTexture=Image.fromarray(maps["color"]),
        normalTexture=Image.fromarray(maps["normal"]) if "normal" in maps else None,
        metallicRoughnessTexture=Image.fromarray(maps["mr"]) if "mr" in maps else None,
        metallicFactor=factors[0],
        roughnessFactor=factors[1],
    )
    out = trimesh.Trimesh(vv, ff, process=False, visual=trimesh.visual.TextureVisuals(uv=uu, material=mat))
    out.merge_vertices(merge_tex=False, merge_norm=True)
    out.export(path)


def sheet(path: Path, slabs: list, size) -> None:
    """The baked slabs in a 4 x 4 sheet, seen from the front and above,
    all from one distance (`size`: the biggest box) so sizes compare."""
    sys.path.insert(0, str(HERE))
    from tray_look import render  # noqa: E402

    cells = []
    for mid, v, f, uv1, maps, row, col, de in slabs:
        vv = v[f].reshape(-1, 3)
        img = render(vv, np.arange(len(vv)).reshape(-1, 3), uv1.reshape(-1, 2), maps["color"], size)
        im = Image.fromarray(img)
        d = ImageDraw.Draw(im)
        d.text((8, 6), f"{mid}  dE {de:.0f}" + ("  FAR" if de > FAR else ""), fill=(255, 255, 255))
        cells.append((row, col, im))
    w, h = cells[0][2].size
    rows = 1 + max(r for r, _, _ in cells)
    cols = 1 + max(c for _, c, _ in cells)
    out = Image.new("RGB", (cols * w, rows * h), (40, 40, 44))
    for row, col, im in cells:
        out.paste(im, (col * w, row * h))
    out.save(path)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("batch")
    ap.add_argument("--folder", help="the model's folder under meshy_trays (default: BATCHv2)")
    ap.add_argument("--size", help="W,H,D in studs to stretch every slab to (default: each keeps its own shape)")
    ap.add_argument("--turns", type=int, help="0-3 quarter turns; default: chosen by colour")
    ap.add_argument("--order", help="materials row by row after turning, comma-separated ('-' skips)")
    args = ap.parse_args()
    batch = json.loads(PROMPTS.read_text())[args.batch]
    size = tuple(float(x) for x in args.size.split(",")) if args.size else None
    folder = TRAYS / (args.folder or args.batch + "v2")

    best = None
    for sign in (1.0, -1.0):
        mesh = load(folder / "model.glb")
        face_up(mesh, sign)
        square_up(mesh)
        groups = pieces(mesh)
        slabs = slab_pieces(mesh, groups)
        if len(slabs) < ROWS * COLS // 2:
            # most slabs welded to the tray: cut them off above its floor
            cut = slab_pieces(mesh, welded_pieces(mesh))
            if len(cut) > len(slabs):
                print(f"slabs welded to the tray: cut above its floor ({len(slabs)} loose, {len(cut)} cut)")
                slabs = cut
        elif len(slabs) < ROWS * COLS:
            # a few slabs welded to the tray (batch 52: two of sixteen): the
            # cut above its floor, kept only where no loose slab stands
            slabs = slabs + welded_extra(mesh, slabs)
        if not slabs:
            continue
        share = top_share(mesh, np.concatenate(slabs))
        if best is None or share > best[0]:
            best = (share, mesh, slabs)
    if best is None:
        raise SystemExit("found no slabs")
    _, mesh, slabs = best

    # each slab's footprint; one much smaller than the rest is a broken
    # slab (Meshy left it in bits)
    areas = np.array([np.prod(np.ptp(mesh.vertices[mesh.faces[i].ravel()][:, [0, 2]], axis=0)) for i in slabs])
    broken = areas < 0.6 * np.median(areas)

    mat = mesh.visual.material
    color = np.asarray(mat.baseColorTexture.convert("RGB"))
    targets = {k: c for k, (c, _) in catalogue().items()}
    families = {k: fam for k, (_, fam) in catalogue().items()}

    def layout():
        centres = np.array([mesh.vertices[mesh.faces[i].ravel()].mean(0)[[0, 2]] for i in slabs])
        return grid(centres, areas)

    def score(cells, names):
        total, each = 0.0, []
        for k, r, c in cells:
            mid = names[r * COLS + c] if r * COLS + c < len(names) else "-"
            if mid == "-" or mid not in targets:
                each.append(0.0)
                continue
            a = srgb_to_lab(top_colour(mesh, slabs[k], color))[0]
            b = srgb_to_lab(targets[mid])[0]
            each.append(float(np.linalg.norm(a - b)))
            total += each[-1]
        return total, each

    names = args.order.split(",") if args.order else batch["materials"]
    # Meshy can lay the picture's grid down a quarter turn round, and the
    # slabs with it, so the slabs' long side says nothing: every quarter
    # turn is tried and the colours decide
    tries = []
    for t in range(4) if args.turns is None else [args.turns]:
        quarter_turns(mesh, t)
        cells = layout()
        tries.append((score(cells, names), t, cells))
        quarter_turns(mesh, 4 - t)
    (total, each), t, cells = min(tries, key=lambda x: x[0][0])
    quarter_turns(mesh, t)
    rows = 1 + max(r for _, r, _ in cells)
    n = max(len(cells), 1)
    others = ", ".join(f"{x[1]}: {x[0][0] / n:.1f}" for x in tries if x[1] != t)
    print(
        f"{len(cells)} slabs in {rows} rows, quarter turns {t}, colour difference {total / n:.1f} a slab"
        + (f" (other turns {others})" if others else "")
    )
    found = {r * COLS + c for _, r, c in cells}
    missing = [m for i, m in enumerate(names) if i not in found and m != "-"]
    if missing:
        print(f"warning: no slab for {', '.join(missing)} (an empty cell on the tray)")

    maps0 = {"color": color}
    if mat.normalTexture is not None:
        maps0["normal"] = np.asarray(mat.normalTexture.convert("RGB"))
    if mat.metallicRoughnessTexture is not None:
        maps0["mr"] = np.asarray(mat.metallicRoughnessTexture.convert("RGB"))
    factors = (
        1.0 if mat.metallicFactor is None else float(mat.metallicFactor),
        1.0 if mat.roughnessFactor is None else float(mat.roughnessFactor),
    )

    out = folder / "slabs"
    out.mkdir(exist_ok=True)
    manifest = {
        "batch": args.batch,
        "size": list(size) if size else "own",
        "quarter_turns": t,
        "missing": missing,
        "slabs": [],
    }
    done = []
    for n, (k, row, col) in enumerate(cells):
        mid = names[row * COLS + col] if row * COLS + col < len(names) else f"slab{n + 1}"
        if mid == "-":
            continue
        v, f, uv0 = slab_mesh(mesh, slabs[k])
        if np.ptp(v[:, 2]) > np.ptp(v[:, 0]):
            # its long side along X, like the bench slab
            v = np.stack([v[:, 2], v[:, 1], -v[:, 0]], axis=1)
        raw = (v.max(0) - v.min(0)).tolist()
        v, stretch = to_box(v, size)
        own = tuple(float(x) for x in np.ptp(v, axis=0))
        uv1, maps = bake(v, f, uv0, maps0, own)
        de = each[n] if n < len(each) else 0.0
        if "mr" in maps and families.get(mid) in NOT_METAL:
            maps["mr"] = maps["mr"].copy()
            maps["mr"][..., 2] = 0  # glTF keeps metalness in blue
        export(out / f"{mid}.glb", v, f, uv1, maps, factors)
        rel = [x / stretch[0] for x in stretch]
        manifest["slabs"].append(
            {
                "material": mid,
                "cell": [row, col],
                "faces": int(len(f)),
                "measured": [round(x, 4) for x in raw],
                "stretch": [round(x, 3) for x in rel],
                "size": [round(x, 3) for x in own],
                "colour_difference": round(de, 1),
                "far": de > FAR,
                "broken": bool(broken[k]),
            }
        )
        done.append((mid, v, f, uv1, maps, row, col, de))
        note = ("  FAR from its game colour" if de > FAR else "") + ("  BROKEN (in bits)" if broken[k] else "")
        shape = f"stretch {rel[1]:.2f} high, {rel[2]:.2f} deep" if size else f"{own[0]:.2f} x {own[1]:.2f} x {own[2]:.2f}"
        print(f"{mid:18s} cell {row},{col}  {len(f):5d} faces  {shape}  dE {de:.0f}{note}")
    if size:
        print(f"every slab {size[0]} x {size[1]} x {size[2]} studs")
    # every slab seen from one distance, set by the biggest, with room round it
    big = np.max([np.ptp(d[1], axis=0) for d in done], axis=0)
    view = size or (float(big[0]) * 1.55, float(big[1]), float(big[2]))
    (folder / "manifest.json").write_text(json.dumps(manifest, indent=1) + "\n")
    sheet(folder / "sheet.png", done, view)
    check_view(mesh, slabs, cells, names, TRAYS / (args.batch + "img") / "image_0.png", folder / "check.png")


if __name__ == "__main__":
    main()
