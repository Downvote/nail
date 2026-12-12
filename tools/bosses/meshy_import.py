#!/usr/bin/env python3
"""The bosses Meshy made, cut into rigid parts for Roblox.

Meshy (image-to-3d, smart topology) turned a cleaned view from each boss
sheet into one textured mesh (tools/bosses/meshy/<id>/model.glb, not kept in
git). This puts it in boss space (studs, +Y up, facing -Z, feet on y = 0,
centred), cuts it into the parts of a small skeleton (meshy_rigs.py) so
Shared.BossAnim can pose it, and breaks every part into a few chunks that
fly apart when the boss is beaten. Where a part meets its parent, each side
keeps a band of the other's surface, so no hole opens when a joint turns.
The maps are Meshy's, at 1024: Color, Normal, Roughness, Metalness, and an
Emissive mask where the boss glows (eyes, cores, gems).

It writes what bosses.py writes, for upload.py:
  assets/maps/bosses/Boss_<id>_<Map>.png
  tools/bosses/out/boss_<id>.fbx        every chunk a mesh, Boss_<id>_<part>_<k>
  tools/bosses/out/bosses.json          parts, pivots, chunks and bounds

    python3 tools/bosses/meshy_import.py                   # every boss with a model.glb
    python3 tools/bosses/meshy_import.py --only golem
    python3 tools/bosses/meshy_import.py --look golem      # review views with a stud grid only
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import rig  # noqa: E402  (sets up the import paths)
import fbx  # noqa: E402
import meshy_rigs  # noqa: E402
import meshy_bake  # noqa: E402

MESHY = HERE / "meshy"
OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "bosses"
SIZE = 1024


# ---------------------------------------------------------------- loading


def load_glb(path: Path):
    """Triangles (N,3,3), UVs (N,3,2) with v up, vertex normals (N,3,3) and
    the PBR maps as float arrays at SIZE."""
    import trimesh

    m = trimesh.load(path, force="mesh", process=False)
    f = np.asarray(m.faces)
    v = np.asarray(m.vertices, float)
    uv = np.asarray(m.visual.uv, float)  # trimesh turns glTF's v-down into v-up
    vn = np.asarray(m.vertex_normals, float)
    mat = m.visual.material

    def img(im, mode):
        im = im.convert(mode)
        if im.size != (SIZE, SIZE):
            im = im.resize((SIZE, SIZE), Image.LANCZOS)
        return np.asarray(im, np.float32) / 255

    maps = {"Color": img(mat.baseColorTexture, "RGB")}
    if getattr(mat, "normalTexture", None) is not None:
        maps["Normal"] = img(mat.normalTexture, "RGB")
    else:
        maps["Normal"] = np.ones((SIZE, SIZE, 3), np.float32) * np.array([0.5, 0.5, 1.0], np.float32)
    mr = getattr(mat, "metallicRoughnessTexture", None)
    if mr is not None:
        a = img(mr, "RGB")
        maps["Roughness"], maps["Metalness"] = a[..., 1], a[..., 2]
    else:
        maps["Roughness"] = np.full((SIZE, SIZE), 0.8, np.float32)
        maps["Metalness"] = np.zeros((SIZE, SIZE), np.float32)
    return v[f], uv[f], vn[f], maps


def to_boss_space(p, vn, height: float, yaw: float):
    """Meshy's models face +Z; a boss faces -Z. Turn it by 180 + yaw degrees
    about Y, scale it to `height` studs, stand it on y = 0, centred."""
    a = np.radians(180.0 + yaw)
    R = np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]])
    p = p @ R.T
    vn = vn @ R.T
    q = p.reshape(-1, 3)
    lo, hi = q.min(0), q.max(0)
    k = height / (hi[1] - lo[1])
    c = np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2])
    return (p - c) * k, vn


# ---------------------------------------------------------------- cutting


def _neighbours(p):
    """Sparse (T, T): triangles that share a corner."""
    import scipy.sparse as sp

    q = np.round(p.reshape(-1, 3), 4)
    _, inv = np.unique(q, axis=0, return_inverse=True)
    vid = inv.reshape(-1, 3)
    T = len(p)
    A = sp.csr_matrix((np.ones(3 * T), (np.repeat(np.arange(T), 3), vid.ravel())), shape=(T, vid.max() + 1))
    return (A @ A.T).tocsr()


def _seg_dist(c, a, b):
    ab = b - a
    t = np.clip(((c - a) @ ab) / max(float(ab @ ab), 1e-9), 0, 1)
    return np.linalg.norm(c - (a + t[:, None] * ab), axis=1)


def _vote(N, label, k, allowed=None, rounds=4):
    """Each triangle takes the label most of its neighbours have."""
    import scipy.sparse as sp

    T = len(label)
    for _ in range(rounds):
        onehot = sp.csr_matrix((np.ones(T), (np.arange(T), label)), shape=(T, k))
        votes = np.asarray((N @ onehot).todense())
        if allowed is not None:
            votes[~allowed] = -1
        label = votes.argmax(1)
    return label


def mid_depth(c, at, cfg: meshy_rigs.Rig, r: float = 0.6) -> np.ndarray:
    """A bone point drawn on the front view (x, y): for bosses with
    `auto_z`, its depth is halfway between the front-most and back-most
    surface there."""
    at = np.asarray(at, float).copy()
    if not cfg.auto_z:
        return at
    near = np.hypot(c[:, 0] - at[0], c[:, 1] - at[1]) < r
    if near.sum() >= 3:
        at[2] = 0.5 * (c[near, 2].min() + c[near, 2].max())
    return at


def pivots(p, cfg: meshy_rigs.Rig) -> list[np.ndarray]:
    """Every bone's head (its joint), depth resolved."""
    c = p.mean(1)
    return [mid_depth(c, b.head, cfg) for b in cfg.bones]


def cut(p, cfg: meshy_rigs.Rig):
    """Part index per triangle: the nearest bone (a bone's path is a
    polyline from its head), smoothed over the mesh."""
    c = p.mean(1)
    B = len(cfg.bones)
    cost = np.full((len(p), B), np.inf)
    for j, b in enumerate(cfg.bones):
        pts = [mid_depth(c, b.head, cfg)] + [mid_depth(c, t, cfg) for t in b.path]
        d = np.min([_seg_dist(c, pts[i], pts[i + 1]) for i in range(len(pts) - 1)], axis=0)
        if b.side:
            d = np.where(np.sign(c[:, 0]) == b.side, d, np.inf)
        cost[:, j] = d / b.reach
    allowed = np.isfinite(cost)
    label = cost.argmin(1)
    return _vote(_neighbours(p), label, B, allowed)


def chunk(p, label, cfg: meshy_rigs.Rig, seed: int):
    """Every part broken into pieces of about cfg.chunk_tris triangles:
    (chunk per triangle, part of each chunk)."""
    from scipy.cluster.vq import kmeans2

    N = _neighbours(p)
    c = p.mean(1)
    out = np.zeros(len(p), int)
    owner = []
    for j in range(len(cfg.bones)):
        sel = np.nonzero(label == j)[0]
        if len(sel) == 0:
            continue
        k = max(1, int(round(len(sel) / cfg.chunk_tris)))
        if k > 1:
            _, lab = kmeans2(c[sel], k, seed=seed + j, minit="++")
            sub = N[sel][:, sel]
            lab = _vote(sub, lab, k, rounds=3)
            used = np.unique(lab)
            lab = np.searchsorted(used, lab)
            k = len(used)
        else:
            lab = np.zeros(len(sel), int)
        out[sel] = len(owner) + lab
        owner += [j] * k
    return out, np.array(owner)


def bands(p, label, piece, owner, cfg: meshy_rigs.Rig):
    """Where a part meets its parent, each keeps a band of the other's
    surface: (triangle, piece) pairs to add."""
    from scipy.spatial import cKDTree

    c = p.mean(1)
    names = [b.name for b in cfg.bones]
    extra = []
    for j, b in enumerate(cfg.bones):
        if b.parent is None:
            continue
        q = names.index(b.parent)
        mine, theirs = np.nonzero(label == j)[0], np.nonzero(label == q)[0]
        if len(mine) == 0 or len(theirs) == 0:
            continue
        for src, dst in ((theirs, mine), (mine, theirs)):
            tree = cKDTree(c[dst])
            d, i = tree.query(c[src])
            near = d < cfg.band
            for t, k in zip(src[near], i[near]):
                extra.append((int(t), int(piece[dst[k]])))
    return extra


# ---------------------------------------------------------------- maps


def _splat_depth(pts, d, lo, span, R):
    """A depth buffer of points seen along direction d (looking along -d),
    orthographic: (R, R) depth, and the projection."""
    d = d / np.linalg.norm(d)
    up = np.array([0.0, 1.0, 0.0]) if abs(d[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    r = np.cross(up, d)
    r /= np.linalg.norm(r)
    u = np.cross(d, r)
    P = np.stack([r, u, d])

    def project(x):
        y = (x - lo) @ P.T
        ij = np.clip(((y[:, :2] / span + 0.5) * R).astype(int), 0, R - 1)
        return ij, y[:, 2]

    ij, z = project(pts)
    buf = np.full(R * R, -np.inf)
    np.maximum.at(buf, ij[:, 1] * R + ij[:, 0], z)  # nearest to the eye: largest along d
    buf = buf.reshape(R, R)
    from scipy import ndimage

    grown = ndimage.maximum_filter(buf, 3)
    buf = np.where(np.isfinite(buf), buf, grown)
    return buf, project


def ambient(s, p, dirs: int = 64, R: int = 320, seed: int = 3):
    """Per texel: how much of the sky it sees (1 open, 0 shut in), from
    depth buffers along `dirs` directions over the upper hemisphere and a
    little below."""
    rng = np.random.default_rng(seed)
    # points over the surface, dense enough to fill a buffer at R
    q = p.reshape(-1, 3)
    lo, hi = q.min(0), q.max(0)
    span = float(np.linalg.norm(hi - lo)) * 1.05
    centre = (lo + hi) / 2
    area = 0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
    px = span / R
    per = np.maximum(1, (area / (px * px) * 3).astype(int))
    tri = np.repeat(np.arange(len(p)), per)
    a, b = rng.random(len(tri)), rng.random(len(tri))
    flip = a + b > 1
    a[flip], b[flip] = 1 - a[flip], 1 - b[flip]
    pts = p[tri, 0] + a[:, None] * (p[tri, 1] - p[tri, 0]) + b[:, None] * (p[tri, 2] - p[tri, 0])
    seen = np.zeros(len(s))
    total = np.zeros(len(s))
    x = s.p + s.n * px * 1.5  # off the surface a little, so it doesn't shade itself
    golden = np.pi * (3 - np.sqrt(5))
    for k in range(dirs):
        y = 1 - 1.3 * (k + 0.5) / dirs  # from straight up to a little below the horizon
        rr = np.sqrt(max(0.0, 1 - y * y))
        d = np.array([np.cos(golden * k) * rr, y, np.sin(golden * k) * rr])
        w = np.clip(s.n @ d, 0, None)
        if not w.any():
            continue
        buf, project = _splat_depth(pts, d, centre - span / 2 * 0, span, R)
        ij, z = project(x)
        vis = z >= buf[ij[:, 1], ij[:, 0]] - px * 0.5
        seen += w * vis
        total += w
    return np.where(total > 0, seen / np.maximum(total, 1e-9), 1.0)


def _hsv(rgb):
    """(..., 3) RGB in 0..1 to hue, saturation, value in 0..1."""
    rgb = np.clip(rgb, 0, 1)
    mx, mn = rgb.max(-1), rgb.min(-1)
    d = mx - mn
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    dd = np.where(d > 0, d, 1)
    h = np.where(mx == r, ((g - b) / dd) % 6, np.where(mx == g, (b - r) / dd + 2, (r - g) / dd + 4)) / 6
    h = np.where(d > 0, h, 0)
    s = np.where(mx > 0, d / np.where(mx > 0, mx, 1), 0)
    return np.stack([h, s, mx], -1)


def refine(p, uv, vn, maps, cfg: meshy_rigs.Rig, seed: int, s=None, occluders=None, axes=None):
    """Meshy's maps, refined: ambient occlusion and painted edges in the
    colour, detail from the colour added to the normal map, roughness that
    follows wear and hollows, and the glow mask. Returns the maps, the glow
    strength and the texel surface."""
    from scipy import ndimage

    import paint
    from uvbake import bake

    S = SIZE
    if s is None:
        s = bake(p, uv, S, None, vn)
    near = s.near
    col = maps["Color"].copy()

    # glow: decided on Meshy's colour before anything darkens it
    emit = np.zeros((S, S), np.float32)
    if cfg.glow is not None:
        g = cfg.glow
        h, sat, val = np.moveaxis(_hsv(col), -1, 0)

        def test(hue, tol, sa, va):
            dh = np.abs(((h - hue) + 0.5) % 1.0 - 0.5)
            return (dh < tol) & (sat > sa) & (val > va)

        if g.spots:
            pos = np.full((S * S, 3), 1e9)
            pos[s.idx] = s.p
            m = np.zeros((S, S), bool)
            for sp in g.spots:
                inside = (np.linalg.norm(pos - np.asarray(sp.at), axis=1) < sp.r).reshape(S, S)
                mk = inside & test(g.hue if sp.hue is None else sp.hue, g.hue_tol if sp.hue_tol is None else sp.hue_tol,
                                   g.sat if sp.sat is None else sp.sat, g.val if sp.val is None else sp.val)
                if sp.blobs and mk.any():
                    # the biggest patches only (and any nearly as big: one eye split over two islands)
                    lab, n = ndimage.label(mk)
                    sizes = ndimage.sum(mk, lab, range(1, n + 1))
                    order = np.argsort(-sizes)
                    keep = set(order[: sp.blobs].tolist()) | set(np.nonzero(sizes >= 0.5 * sizes.max())[0].tolist())
                    mk = np.isin(lab, [k + 1 for k in keep])
                m |= mk
        else:
            m = test(g.hue, g.hue_tol, g.sat, g.val)
        m = ndimage.binary_opening(m, iterations=g.thick)
        m = ndimage.binary_closing(m, iterations=2)  # Meshy's dashed paint leaves gaps along a glow's rim
        lab, n = ndimage.label(m)
        if n:
            sizes = ndimage.sum(m, lab, range(1, n + 1))
            m = np.isin(lab, 1 + np.nonzero(sizes >= g.min_texels)[0])
        emit = ndimage.gaussian_filter(m.astype(np.float32), 1.2)
        emit = np.clip(emit * 1.4, 0, 1) * near
        if g.spots:  # the blur must not reach texels of other faces next to a spot in the texture
            inside = np.zeros(S * S, bool)
            for sp in g.spots:
                inside |= np.linalg.norm(pos - np.asarray(sp.at), axis=1) < sp.r + 0.15
            emit = emit * inside.reshape(S, S)

    # quieted colours: seams that would read as glowing cracks go to the stone's own
    if cfg.calm is not None:
        hue, tol, sa = cfg.calm
        h, sat, val = np.moveaxis(_hsv(col), -1, 0)
        dh = np.abs(((h - hue) + 0.5) % 1.0 - 0.5)
        w = np.clip((sat - sa) / 0.15, 0, 1) * np.clip((tol - dh) / (tol * 0.5), 0, 1) * (1 - emit)
        w = ndimage.gaussian_filter(w, 0.8)[..., None]
        grey = (col @ np.array([0.3, 0.59, 0.11]))[..., None] * np.array([0.92, 0.9, 1.0])
        col = col * (1 - w) + grey * 0.8 * w

    # Meshy's dotted, dashed paint: blurred out, the larger shapes crisped back
    # (within each island: a blur across the atlas would bleed neighbours' colours in as seams)
    glow = emit[..., None]
    if cfg.descreen > 0:
        lab, groups = meshy_bake.island_groups(near, int(3 * 10.0) + 2)
        soft = meshy_bake.island_blur(col, lab, groups, cfg.descreen)
        soft = soft + cfg.recrisp * (soft - meshy_bake.island_blur(soft, lab, groups, 10.0))
        col = paint._fill(np.clip(soft, 0, 1), near)
    # and clean grain of the material in its place, seamless over the islands (it's 3D)
    gh = np.zeros((S, S))
    if cfg.grain > 0:
        ax = None if axes is None else axes[s.chart]
        ga, gh_k = meshy_bake.grain(cfg.grain_kind, s.p, ax, cfg.grain_scale, seed)
        g_img = paint._fill(s.image(ga, 0.0), near)
        gh = paint._fill(s.image(gh_k, 0.0), near)
        col = np.clip(col * (1 + cfg.grain * g_img[..., None] * (1 - glow)), 0, 1)

    # ambient occlusion and painted edges, per texel
    ao = ambient(s, p if occluders is None else occluders)
    edge = np.exp(-s.edge / cfg.edge_width)
    crease = np.exp(-s.crease / cfg.crease_width)
    shade = (0.35 + 0.65 * ao) ** cfg.ao
    shade = shade * (1 + cfg.edge * edge) * (1 - cfg.crease * crease)
    shade_img = paint._fill(s.image(shade, 1.0), near)
    glow = emit[..., None]
    col = col * (shade_img[..., None] * (1 - glow) + glow)
    # a little crisper: Meshy's colour is soft after the downscale
    blur = ndimage.gaussian_filter(col, (1.2, 1.2, 0))
    col = np.clip(col + (col - blur) * cfg.sharpen, 0, 1)

    # detail: the colour's own light and dark as a height, into the normal map
    lum = col @ np.array([0.3, 0.59, 0.11])
    height = (lum - ndimage.gaussian_filter(lum, 6.0)) * cfg.detail + gh * cfg.grain * cfg.relief
    height = paint._fill(height, near)  # zero off the islands would make a false edge round every island
    gy, gx = np.gradient(height)
    tl = paint._fill(s.image(np.linalg.norm(s.t, axis=1) / S, 1.0), near)
    bl = paint._fill(s.image(np.linalg.norm(s.b, axis=1) / S, 1.0), near)
    dn = np.stack([-gx / np.maximum(tl, 1e-6) * 0.02, gy / np.maximum(bl, 1e-6) * 0.02, np.ones_like(lum)], -1)
    dn /= np.linalg.norm(dn, axis=-1, keepdims=True)
    base = maps["Normal"] * 2 - 1
    nrm = np.stack([base[..., 0] + dn[..., 0], base[..., 1] + dn[..., 1], base[..., 2]], -1)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=-1, keepdims=True), 1e-6)

    # roughness: Meshy's, pulled toward the material's, rougher in hollows, worn smooth on edges
    rough = maps["Roughness"] * (1 - cfg.rough_mix) + cfg.rough * cfg.rough_mix
    rough = rough + 0.12 * paint._fill(s.image(crease, 0.0), near) - 0.1 * paint._fill(s.image(edge, 0.0), near)
    rough = rough + (ndimage.gaussian_filter(lum, 2.0) - lum) * 0.8
    rough = np.where(emit > 0.3, 0.3, rough)
    metal = maps["Metalness"]
    if cfg.metal is not None:
        h, sat, val = np.moveaxis(_hsv(maps["Color"]), -1, 0)
        grey = np.clip((0.3 - sat) / 0.2, 0, 1) * (val > 0.12)
        metal = np.maximum(metal, cfg.metal * grey * (1 - emit))
    out = {
        "Color": np.clip(col, 0, 1).astype(np.float32),
        "Normal": (nrm * 0.5 + 0.5).astype(np.float32),
        "Roughness": np.clip(rough, 0.04, 1).astype(np.float32),
        "Metalness": np.clip(metal, 0, 1).astype(np.float32),
    }
    strength = 0.0
    if cfg.glow is not None and emit.max() > 0.2:
        out["Emissive"] = emit.astype(np.float32)
        strength = cfg.glow.strength
    return out, strength, s


def glow_lights(s, emit, label, cfg: meshy_rigs.Rig, k: int = 3):
    """Where the boss glows most, for point lights: up to k spots, each on
    the part it belongs to."""
    from scipy.cluster.vq import kmeans2

    if emit is None:
        return []
    w = emit.reshape(-1)[s.idx]
    sel = w > 0.5
    if sel.sum() < 8:
        return []
    pts, ww = s.p[sel], w[sel]
    k = min(k, int(sel.sum()) // 8)
    cent, lab = kmeans2(pts, k, seed=5, minit="++")
    names = [b.name for b in cfg.bones]
    out = []
    for i in range(k):
        m = lab == i
        if m.sum() < 40:
            continue
        pos = (pts[m] * ww[m, None]).sum(0) / ww[m].sum()
        tri = s.chart[sel][m]
        part = names[int(np.bincount(label[tri]).argmax())]
        out.append({"part": part, "pos": [round(float(v), 3) for v in pos], "weight": int(m.sum())})
    out.sort(key=lambda e: -e["weight"])
    kept = []
    for e in out:  # one light per glowing place, not three on one core
        if all(np.linalg.norm(np.subtract(e["pos"], o["pos"])) > 1.2 for o in kept):
            kept.append(e)
    return kept


# ---------------------------------------------------------------- build


def build(bid: str, seed: int = 7) -> dict:
    """Simplify, cut, chunk, unwrap into texture sets, bake and refine."""
    from uvbake import bake

    cfg = meshy_rigs.RIGS[bid]
    path = MESHY / bid / "model.glb"
    hp, huv, hvn, _ = load_glb(path)
    hp, hvn = to_boss_space(hp, hvn, cfg.height, cfg.yaw)
    src = meshy_bake.source(hp, huv, hvn, path)
    lv, lf, err = meshy_bake.simplify(src.v, src.f)
    p = lv[lf]
    vn = meshy_bake.corner_normals(lv, lf)
    print(f"{bid}: {len(hp)} -> {len(p)} triangles, surface within {err['p95']:.3f} studs (95%), "
          f"{err['p99']:.3f} (99%), {err['max']:.3f} at most")
    label = cut(p, cfg)
    piece, owner = chunk(p, label, cfg, seed)
    members = [list(np.nonzero(piece == k)[0]) for k in range(len(owner))]
    for t, k in bands(p, label, piece, owner, cfg):
        members[k].append(t)
    names = [b.name for b in cfg.bones]
    chunk_set = meshy_bake.sets_for(p, members)
    # each part's long axis, for grain that runs along a limb
    axes = np.array([np.subtract(b.path[-1], b.head) if b.path else (0.0, 1.0, 0.0) for b in cfg.bones], float)
    axes /= np.maximum(np.linalg.norm(axes, axis=1, keepdims=True), 1e-9)
    sets = []
    for k in range(max(chunk_set) + 1):
        tris = sorted({t for pc in range(len(owner)) if chunk_set[pc] == k for t in members[pc]})
        tris = np.array(tris, int)
        uv = meshy_bake.unwrap(p[tris], SIZE)
        surf = bake(p[tris], uv, SIZE, None, vn[tris])
        maps = meshy_bake.bake(src, surf)
        refined, strength, _ = refine(p[tris], uv, vn[tris], maps, cfg, seed, s=surf, occluders=p,
                                      axes=axes[label[tris]])
        lights = glow_lights(surf, refined.get("Emissive"), label[tris], cfg)
        sets.append({"tris": tris, "uv": uv, "maps": refined, "strength": strength, "lights": lights,
                     "raw": maps})
    return {"cfg": cfg, "p": p, "vn": vn, "label": label, "owner": owner, "members": members,
            "chunk_set": chunk_set, "sets": sets, "error": err, "source_triangles": len(hp)}


def write(bid: str, b: dict) -> dict:
    cfg, p, vn = b["cfg"], b["p"], b["vn"]
    MAPS.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(exist_ok=True)
    for stale in MAPS.glob(f"Boss_{bid}_*.png"):
        stale.unlink()
    looks = []
    for k, st in enumerate(b["sets"]):
        name = f"Boss_{bid}_{chr(65 + k)}"
        files = {}
        for m, a in st["maps"].items():
            if m == "Metalness" and (a > 0.15).mean() < 0.01:
                continue  # a few specks of metal on stone or bark are noise
            img = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB" if a.ndim == 3 else "L")
            img.save(MAPS / f"{name}_{m}.png", optimize=True)
            files[m] = f"{name}_{m}.png"
        looks.append({"name": name, "maps": files, "strength": round(float(st["strength"]), 3)})
    # each set's UVs, by triangle
    where = [{int(t): i for i, t in enumerate(st["tris"])} for st in b["sets"]]
    records, parts = [], []
    count: dict[str, int] = {}
    heads = pivots(p, cfg)
    for j, bone in enumerate(cfg.bones):
        entry = {"name": bone.name, "parent": bone.parent, "pivot": [round(float(v), 4) for v in heads[j]],
                 "chunks": []}
        for pc in np.nonzero(b["owner"] == j)[0]:
            k = b["chunk_set"][pc]
            st = b["sets"][k]
            tri = np.array(sorted(set(b["members"][pc])))
            count[bone.name] = count.get(bone.name, 0) + 1
            mesh = f"Boss_{bid}_{bone.name}_{count[bone.name]}"
            rec = np.zeros(len(tri), fbx.SMOOTH_RECORD)
            rec["p"] = p[tri]
            n = np.cross(p[tri][:, 1] - p[tri][:, 0], p[tri][:, 2] - p[tri][:, 0])
            rec["n"] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
            rec["c"] = 1.0
            rec["uv"] = st["uv"][[where[k][int(t)] for t in tri]]
            rec["vn"] = vn[tri]
            assert len(rec) <= fbx.MAX_TRIANGLES
            records.append((mesh, rec))
            q = rec["p"].reshape(-1, 3)
            entry["chunks"].append({"mesh": mesh, "look": looks[k]["name"], "triangles": len(rec), "min": q.min(0).tolist(),
                                    "max": q.max(0).tolist()})
        parts.append(entry)
    path = OUT / f"boss_{bid}.fbx"
    path.write_bytes(fbx.write_fbx(fbx.scene(records)))
    lights = []  # the strongest few over all the sets, one per glowing place
    for e in sorted((e for st in b["sets"] for e in st["lights"]), key=lambda e: -e["weight"]):
        if len(lights) < 3 and all(np.linalg.norm(np.subtract(e["pos"], o["pos"])) > 2.0 for o in lights):
            lights.append(e)
    q = p.reshape(-1, 3)
    from paint import hexc

    info = {
        "model": f"Nail Boss {bid}", "file": path.name, "looks": looks,
        "tint": [round(float(c), 3) for c in hexc(cfg.glow.tint)] if cfg.glow else [1, 1, 1],
        "parts": parts, "lights": lights, "source": "meshy",
        "min": q.min(0).tolist(), "max": q.max(0).tolist(), "triangles": int(sum(len(r) for _, r in records)),
        "surface_error": {k: round(v, 4) for k, v in b["error"].items()},
    }
    print(f"wrote {path}: {len(records)} meshes, {info['triangles']} triangles ({len(p)} before bands, "
          f"Meshy's {b['source_triangles']}), {len(looks)} texture sets, {len(lights)} lights")
    return info


def preview(b: dict):
    """The texture sets tiled two by two into one image, with UVs to match,
    for the review renders."""
    n = len(b["sets"])
    S = SIZE
    maps = {}
    for m in ("Color", "Normal", "Roughness", "Metalness", "Emissive"):
        have = [st["maps"].get(m) for st in b["sets"]]
        if all(a is None for a in have):
            continue
        ref = next(a for a in have if a is not None)
        big = np.zeros((2 * S, 2 * S) + ref.shape[2:], np.float32)
        if m == "Normal":
            big[...] = (0.5, 0.5, 1.0)
        for k, a in enumerate(have):
            if a is None:
                continue
            r, c = divmod(k, 2)
            big[r * S:(r + 1) * S, c * S:(c + 1) * S] = a
        maps[m] = big
    p, vn = b["p"], b["vn"]
    tri, uv = [], []
    for k, st in enumerate(b["sets"][:n]):
        r, c = divmod(k, 2)
        u = st["uv"].copy()
        u[..., 0] = (u[..., 0] + c) / 2
        u[..., 1] = (u[..., 1] + (1 - r)) / 2  # v up: row 0 is the top half
        tri.append(st["tris"])
        uv.append(u)
    tri = np.concatenate(tri)
    return p[tri], np.concatenate(uv), vn[tri], maps


# ---------------------------------------------------------------- review


def rig(bid: str, b: dict, out: Path) -> None:
    """What the offline animation clips need: the parts' chunks, pivots and
    parents, and every set's UVs and maps (8 bit)."""
    import pickle

    cfg = b["cfg"]
    sets = [{"tris": st["tris"], "uv": st["uv"], "strength": st["strength"],
             "maps": {k: (np.clip(v, 0, 1) * 255 + 0.5).astype(np.uint8) for k, v in st["maps"].items()}}
            for st in b["sets"]]
    data = {"p": b["p"], "vn": b["vn"], "label": b["label"], "owner": b["owner"], "members": b["members"],
            "chunk_set": b["chunk_set"], "pivots": [np.asarray(v) for v in pivots(b["p"], cfg)],
            "names": [bn.name for bn in cfg.bones], "parents": [bn.parent for bn in cfg.bones], "sets": sets}
    with open(out, "wb") as f:
        pickle.dump(data, f)


def look(bid: str, p, uv, vn, maps, out: Path, label=None, names=None, glow=None) -> None:
    """Orthographic front and side with a grid every stud (bold every 5),
    and a three-quarter view: for placing the joints. With `label`, the
    parts are shown in flat colours instead of the textures."""
    import bosses

    q = p.reshape(-1, 3)
    lo, hi = q.min(0), q.max(0)
    c = (lo + hi) / 2
    span = float(max(hi - lo)) * 1.12
    dist = span / (2 * np.tan(np.radians(1.0)))
    if label is not None:
        K = int(label.max()) + 1
        base = np.array([[230, 60, 60], [60, 180, 75], [255, 225, 25], [0, 130, 200], [245, 130, 48],
                         [145, 30, 180], [70, 240, 240], [240, 50, 230], [210, 245, 60], [250, 190, 212],
                         [0, 128, 128], [170, 110, 40], [255, 250, 200], [128, 0, 0], [170, 255, 195],
                         [128, 128, 0], [255, 215, 180], [0, 0, 128], [128, 128, 128], [255, 255, 255]]) / 255
        pal = base[np.arange(K) % len(base)]
        tex = np.ones((64, 64, 3), np.float32) * 0.5
        uv = np.zeros_like(uv)
        for k in range(K):
            r, cc = divmod(k, 8)
            tex[r * 8:(r + 1) * 8, cc * 8:(cc + 1) * 8] = pal[k]
            sel = label == k
            centre = np.array([(cc * 8 + 4) / 64, 1 - (r * 8 + 4) / 64])
            uv[sel] = centre + np.array([[-1.0, -1.0], [1.0, -1.0], [0.0, 1.0]]) / 256  # not degenerate
        maps = {"Color": tex, "Normal": np.ones((64, 64, 3), np.float32) * np.array([0.5, 0.5, 1.0], np.float32),
                "Roughness": np.full((64, 64), 0.8, np.float32), "Metalness": np.zeros((64, 64), np.float32)}
    W = 520
    shots = [
        (c + np.array([0.0, 0.0, -1.0]) * dist, c, 2.0),  # front
        (c + np.array([1.0, 0.0, 0.0]) * dist, c, 2.0),  # from +X (the boss's right)
        (c + np.array([-0.7, 0.35, -0.7]) * float(np.linalg.norm(hi - lo)) * 1.3, c, 40.0),
    ]
    tint, strength = (1.0, 0.7, 0.3), 0.0
    if glow is not None and glow[0].glow is not None:
        from paint import hexc

        tint, strength = hexc(glow[0].glow.tint), glow[1]
    img = bosses.render(p, uv, vn, maps, tint, strength, shots, W=W, H=W)
    d = ImageDraw.Draw(img)
    s = W / span
    for k, cx in enumerate((c[0], c[2])):
        x0 = k * W
        for g in range(int(np.floor(c.min() - span)), int(np.ceil(c.max() + span)) + 1):
            col = (255, 255, 0) if g % 5 == 0 else (80, 80, 30)
            u = W / 2 - (g - cx) * s  # +X (front view) and +Z (side view) run to the left
            if 0 <= u < W:
                d.line([(x0 + u, 0), (x0 + u, W)], fill=col, width=1)
                if g % 5 == 0:
                    d.text((x0 + u + 2, W - 12), f"{'x' if k == 0 else 'z'}{g}", fill=col)
            yv = W / 2 - (g - c[1]) * s
            if 0 <= yv < W:
                d.line([(x0, yv), (x0 + W, yv)], fill=col, width=1)
                if g % 5 == 0:
                    d.text((x0 + 2, yv + 2), f"y{g}", fill=col)
    if names is not None:
        for i, n in enumerate(names):
            colour = tuple(int(v * 255) for v in pal[i]) if label is not None and i < len(pal) else (255, 255, 255)
            d.text((2 * W + 6, 20 + 12 * i), n, fill=colour)
    d.text((6, 6), f"{bid}: {len(p)} tris, size {np.round(hi - lo, 1)} studs", fill=(255, 255, 255))
    img.save(out)
    print(out)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--look", nargs="*", help="only write review views with a stud grid")
    ap.add_argument("--parts", nargs="*", help="only write views of the parts and chunks")
    ap.add_argument("--out", type=Path, default=OUT)
    args = ap.parse_args()
    if args.parts is not None:
        args.out.mkdir(parents=True, exist_ok=True)
        for bid in args.parts:
            cfg = meshy_rigs.RIGS[bid]
            p, uv, vn, maps = load_glb(MESHY / bid / "model.glb")
            p, vn = to_boss_space(p, vn, cfg.height, cfg.yaw)
            label = cut(p, cfg)
            piece, owner = chunk(p, label, cfg, 7)
            names = [b.name for b in cfg.bones]
            look(bid, p, uv, vn, maps, args.out / f"parts_{bid}.png", label, names)
            look(bid, p, uv, vn, maps, args.out / f"chunks_{bid}.png", piece, [f"{len(owner)} chunks"])
        return
    if args.look is not None:
        args.out.mkdir(parents=True, exist_ok=True)
        for bid in args.look:
            cfg = meshy_rigs.RIGS[bid]
            p, uv, vn, maps = load_glb(MESHY / bid / "model.glb")
            p, vn = to_boss_space(p, vn, cfg.height, cfg.yaw)
            look(bid, p, uv, vn, maps, args.out / f"look_{bid}.png")
        return

    todo = args.only or list(meshy_rigs.RIGS)
    manifest = json.loads((OUT / "bosses.json").read_text()) if (OUT / "bosses.json").exists() else {}
    for bid in todo:
        built = build(bid)
        manifest[bid] = write(bid, built)
        if args.out != OUT:
            args.out.mkdir(parents=True, exist_ok=True)
            p, uv, vn, maps = preview(built)
            np.savez_compressed(args.out / f"preview_{bid}.npz", p=p, uv=uv, vn=vn,
                                **{f"map_{k}": (np.clip(v, 0, 1) * 255).astype(np.uint8) for k, v in maps.items()})
            strength = max(st["strength"] for st in built["sets"])
            look(bid, p, uv, vn, maps, args.out / f"refined_{bid}.png", glow=(built["cfg"], strength))
            rig(bid, built, args.out / f"rig_{bid}.pkl")
    (OUT / "bosses.json").write_text(json.dumps(manifest, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
