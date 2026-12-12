"""Fewer triangles and sharper maps for the Meshy bosses.

Meshy's meshes are about 10,500 triangles with one 4096 texture set, and
Roblox shows a texture at 1024 at most, so a boss in one texture set is
blurry. Here each boss is:

  simplified  welded at Meshy's UV seams, then quadric-decimated as far as
              its surface stays within an error budget (most of it within
              a few hundredths of a stud of Meshy's);
  unwrapped   in a few texture sets of its own (xatlas), parts grouped so
              each set holds about the same area: two to four 1024 sets
              instead of one;
  re-baked    every texel looks up the nearest point on Meshy's mesh and
              takes its colour, roughness and metal from the 4096 maps, and
              its normal from Meshy's mesh and normal map together, so
              what the decimation flattened comes back in the normal map.

meshy_import.py calls these; nothing here writes files.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from PIL import Image

SOURCE = 2048  # Meshy's 4096 maps, filtered to about the density they're baked at
PER_SET = 70.0  # stud^2 of surface per 1024 set: about 100 texels a stud
MAX_SETS, MIN_SETS = 4, 2


def _unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


# ---------------------------------------------------------------- Meshy's mesh


@dataclass
class Source:
    v: np.ndarray  # (V, 3) welded positions
    f: np.ndarray  # (T, 3)
    uv: np.ndarray  # (T, 3, 2) v up
    n: np.ndarray  # (T, 3, 3) corner normals
    T: np.ndarray  # (T, 3) unit tangent along +u
    B: np.ndarray  # (T, 3) unit bitangent along +v (handed)
    maps: dict  # Color (S,S,3), Normal (S,S,3), Roughness, Metalness (S,S): uint8 at SOURCE


def weld(p, tol: float = 1e-4):
    """Triangle soup (T, 3, 3) to shared vertices: (V, 3), (T, 3)."""
    q = p.reshape(-1, 3)
    key = np.round(q / tol).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    return q[first].astype(np.float64), inv.reshape(-1, 3).astype(np.int64)


def source(p, uv, vn, path) -> Source:
    """Meshy's mesh in boss space and its maps at SOURCE."""
    import trimesh

    v, f = weld(p)
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d1, d2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    det = np.where(np.abs(det) < 1e-12, 1e-12, det)
    Tt = (e1 * d2[:, 1:2] - e2 * d1[:, 1:2]) / det[:, None]
    Bt = (e2 * d1[:, 0:1] - e1 * d2[:, 0:1]) / det[:, None]
    m = trimesh.load(path, force="mesh", process=False)
    mat = m.visual.material

    def img(im, mode):
        im = im.convert(mode)
        return np.asarray(im.resize((SOURCE, SOURCE), Image.LANCZOS) if im.size != (SOURCE, SOURCE) else im)

    maps = {"Color": img(mat.baseColorTexture, "RGB")}
    nt = getattr(mat, "normalTexture", None)
    maps["Normal"] = img(nt, "RGB") if nt is not None else np.full((SOURCE, SOURCE, 3), (128, 128, 255), np.uint8)
    mr = getattr(mat, "metallicRoughnessTexture", None)
    if mr is not None:
        a = img(mr, "RGB")
        maps["Roughness"], maps["Metalness"] = a[..., 1], a[..., 2]
    else:
        maps["Roughness"] = np.full((SOURCE, SOURCE), 204, np.uint8)
        maps["Metalness"] = np.zeros((SOURCE, SOURCE), np.uint8)
    return Source(v=v, f=f, uv=uv, n=_unit(vn), T=_unit(Tt), B=_unit(Bt), maps=maps)


# ---------------------------------------------------------------- simplifying


def _sample(v, f, n, seed=1):
    a = v[f]
    ar = np.linalg.norm(np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0]), axis=1) / 2
    rng = np.random.default_rng(seed)
    t = rng.choice(len(f), n, p=ar / ar.sum())
    r1, r2 = rng.random(n), rng.random(n)
    s = np.sqrt(r1)
    return a[t, 0] * (1 - s)[:, None] + a[t, 1] * (s * (1 - r2))[:, None] + a[t, 2] * (s * r2)[:, None]


def error(v, f, lv, lf, n: int = 60000) -> dict:
    """How far the simplified surface is from Meshy's, both ways, in studs."""
    import point_cloud_utils as pcu

    d1, _, _ = pcu.closest_points_on_mesh(_sample(v, f, n), lv, lf)
    d2, _, _ = pcu.closest_points_on_mesh(_sample(lv, lf, n // 2, 2), v, f)
    d = np.abs(np.concatenate([d1, d2]))
    return {"mean": float(d.mean()), "p95": float(np.percentile(d, 95)), "p99": float(np.percentile(d, 99)),
            "max": float(d.max())}


def simplify(v, f, p95: float = 0.035, p99: float = 0.055):
    """As few triangles as keep the surface within the budget: (lv, lf, error)."""
    import fast_simplification as fs

    def run(keep):
        lv, lf = fs.simplify(v.astype(np.float32), f.astype(np.int32), target_reduction=1 - keep)
        lv, lf = lv.astype(np.float64), lf.astype(np.int64)
        return lv, lf, error(v, f, lv, lf)

    lo, hi = 0.08, 0.6
    best = run(hi)
    for _ in range(6):
        mid = (lo + hi) / 2
        got = run(mid)
        if got[2]["p95"] <= p95 and got[2]["p99"] <= p99:
            best, hi = got, mid
        else:
            lo = mid
    return best


def corner_normals(v, f, crease: float = 40.0):
    """(T, 3, 3) normals: smooth across edges flatter than `crease` degrees,
    hard across sharper ones."""
    a = v[f]
    fn = np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0])
    area = np.linalg.norm(fn, axis=1)
    fu = fn / np.maximum(area, 1e-12)[:, None]
    inc = [[] for _ in range(len(v))]
    for t, tri in enumerate(f):
        for i in tri:
            inc[i].append(t)
    cos = np.cos(np.radians(crease))
    out = np.zeros((len(f), 3, 3))
    for i, faces in enumerate(inc):
        if not faces:
            continue
        faces = np.array(faces)
        nf = fu[faces]
        same = nf @ nf.T > cos
        acc = same.astype(float) @ (fn[faces])  # area-weighted (fn is twice the area long)
        acc = _unit(acc)
        for k, t in enumerate(faces):
            out[t, list(f[t]).index(i)] = acc[k]
    return out


# ---------------------------------------------------------------- texture sets


def sets_for(p, members: list[list[int]]) -> list[int]:
    """Which texture set each chunk goes in, shared out so the sets hold
    about the same area: the same texels a stud everywhere. (By chunk, not
    by part: every chunk is its own MeshPart with its own SurfaceAppearance,
    and one big part, like the serpent's coil, would leave its set blurry
    and the others sharper than they need be.)"""
    area = 0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
    total = float(area.sum())
    n = int(np.clip(np.ceil(total / PER_SET), MIN_SETS, MAX_SETS))
    per = np.array([area[sorted(set(m))].sum() for m in members])
    load = np.zeros(n)
    out = [0] * len(members)
    for c in np.argsort(-per):
        k = int(load.argmin())
        out[c] = k
        load[k] += per[c]
    return out


def unwrap(p, size: int, padding: int = 6):
    """New UVs (T, 3, 2) for triangles p (T, 3, 3), packed into one square
    texture of `size`."""
    import xatlas

    v, f = weld(p)
    atlas = xatlas.Atlas()
    atlas.add_mesh(v.astype(np.float32), f.astype(np.uint32))
    co = xatlas.ChartOptions()
    co.max_iterations = 2
    po = xatlas.PackOptions()
    po.resolution = size
    po.padding = padding
    po.bilinear = True
    po.bruteForce = False
    atlas.generate(co, po)
    vmap, idx, uvs = atlas[0]
    assert len(idx) == len(f), "xatlas changed the triangles"
    assert np.all(vmap[idx] == f), "xatlas reordered the triangles"
    return uvs[idx].astype(np.float64)


# ---------------------------------------------------------------- baking


def _bilinear(img, uv):
    """Sample an (S, S[, C]) uint8 image at uv (K, 2), v up, as floats 0..1."""
    S = img.shape[0]
    x = np.clip(uv[:, 0] * S - 0.5, 0, S - 1.001)
    y = np.clip((1 - uv[:, 1]) * S - 0.5, 0, S - 1.001)
    x0, y0 = x.astype(int), y.astype(int)
    fx, fy = x - x0, y - y0
    if img.ndim == 3:
        fx, fy = fx[:, None], fy[:, None]
    a = img[y0, x0].astype(np.float32)
    b = img[y0, x0 + 1].astype(np.float32)
    c = img[y0 + 1, x0].astype(np.float32)
    d = img[y0 + 1, x0 + 1].astype(np.float32)
    return ((a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy) / 255


def bake(src: Source, s) -> dict:
    """Meshy's maps carried onto the texels of surface s (uvbake.Surface of
    the simplified mesh): Color, Normal (in s's tangent space), Roughness,
    Metalness, as (S, S[, 3]) floats, gutters filled."""
    import point_cloud_utils as pcu

    import paint

    q, n = s.p, s.n
    _, fi, bc = pcu.closest_points_on_mesh(q, src.v, src.f)
    fn = _unit(np.cross(src.v[src.f[:, 1]] - src.v[src.f[:, 0]], src.v[src.f[:, 2]] - src.v[src.f[:, 0]]))
    # a texel on a thin part can find the far side: look again from a little off the surface
    wrong = np.einsum("kc,kc->k", fn[fi], n) < 0.0
    if wrong.any():
        for off in (0.03, -0.03, 0.06):
            k = np.nonzero(wrong)[0]
            _, fi2, bc2 = pcu.closest_points_on_mesh(q[k] + n[k] * off, src.v, src.f)
            ok = np.einsum("kc,kc->k", fn[fi2], n[k]) >= 0.0
            fi[k[ok]], bc[k[ok]] = fi2[ok], bc2[ok]
            wrong[k[ok]] = False
            if not wrong.any():
                break
    uvh = np.einsum("kj,kjc->kc", bc, src.uv[fi])
    col = _bilinear(src.maps["Color"], uvh)
    rough = _bilinear(src.maps["Roughness"], uvh)
    metal = _bilinear(src.maps["Metalness"], uvh)
    # Meshy's normal, out of its tangent space into boss space
    nm = _bilinear(src.maps["Normal"], uvh) * 2 - 1
    Nh = _unit(np.einsum("kj,kjc->kc", bc, src.n[fi]))
    Th = _unit(src.T[fi] - Nh * np.einsum("kc,kc->k", src.T[fi], Nh)[:, None])
    sign = np.sign(np.einsum("kc,kc->k", np.cross(Nh, Th), src.B[fi]))
    sign = np.where(sign == 0, 1.0, sign)
    Bh = np.cross(Nh, Th) * sign[:, None]
    world = _unit(nm[:, 0:1] * Th + nm[:, 1:2] * Bh + nm[:, 2:3] * Nh)
    # and into the simplified mesh's tangent space, as Roblox will read it
    Tl = _unit(s.t - n * np.einsum("kc,kc->k", s.t, n)[:, None])
    sl = np.sign(np.einsum("kc,kc->k", np.cross(n, Tl), s.b))
    sl = np.where(sl == 0, 1.0, sl)
    Bl = np.cross(n, Tl) * sl[:, None]
    loc = np.stack([np.einsum("kc,kc->k", world, Tl), np.einsum("kc,kc->k", world, Bl),
                    np.einsum("kc,kc->k", world, n)], -1)
    loc[:, 2] = np.maximum(loc[:, 2], 0.05)
    loc = _unit(loc)

    def image(vals, fill):
        return paint._fill(s.image(vals, fill), s.near).astype(np.float32)

    return {
        "Color": image(col, 0.0),
        "Normal": image(loc * 0.5 + 0.5, 0.5),
        "Roughness": image(rough, 0.8),
        "Metalness": image(metal, 0.0),
    }


# ---------------------------------------------------------------- grain


def _lattice(ix, iy, iz, seed: int):
    h = (ix.astype(np.uint64) * np.uint64(73856093)) ^ (iy.astype(np.uint64) * np.uint64(19349663)) \
        ^ (iz.astype(np.uint64) * np.uint64(83492791)) ^ np.uint64(seed * 2654435761 % (1 << 32))
    h = (h ^ (h >> np.uint64(13))) * np.uint64(1274126177)
    h = h ^ (h >> np.uint64(16))
    return (h & np.uint64(0xFFFF)).astype(np.float64) / 65535.0


def value_noise(p, seed: int = 0):
    """Smooth 3D value noise in 0..1 at points p (K, 3), one cell a unit."""
    q = p + 1000.0  # positive lattice indices
    i = np.floor(q).astype(np.int64)
    f = q - i
    u = f * f * (3 - 2 * f)
    out = np.zeros(len(p))
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (u[:, 0] if dx else 1 - u[:, 0]) * (u[:, 1] if dy else 1 - u[:, 1]) * (u[:, 2] if dz else 1 - u[:, 2])
                out += w * _lattice(i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz, seed)
    return out


def fbm(p, freq: float, octaves: int = 4, seed: int = 0):
    """Fractal value noise in about 0..1."""
    total, amp, norm = np.zeros(len(p)), 1.0, 0.0
    for o in range(octaves):
        total += amp * value_noise(p * freq * (2 ** o), seed + 17 * o)
        norm += amp
        amp *= 0.5
    return total / norm


def worley(p, freq: float, seed: int = 0):
    """Distance to the nearest of one jittered point a cell, in cells."""
    q = p * freq + 1000.0
    i = np.floor(q).astype(np.int64)
    best = np.full(len(p), 9.0)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                c = i + np.array([dx, dy, dz])
                jit = np.stack([_lattice(c[:, 0], c[:, 1], c[:, 2], seed + k) for k in range(3)], -1)
                d = np.linalg.norm(c + jit - q, axis=1)
                best = np.minimum(best, d)
    return best


def _along(p, axis, squash: float):
    """Positions squashed along each texel's axis, so noise runs along it."""
    if axis is None:
        return p
    return p - axis * (np.einsum("kc,kc->k", p, axis) * squash)[:, None]


def grain(kind: str, p, axis, scale: float, seed: int = 0):
    """Clean surface grain for a material at texels p (K, 3), in studs:
    (colour change, height), each about -1..1."""
    if kind == "bark":
        q = _along(p, axis, 0.85)
        n = fbm(q, scale, 4, seed)
        ridge = 1 - np.abs(2 * fbm(q, scale * 2.2, 3, seed + 5) - 1)  # fibres
        h = 0.55 * (2 * n - 1) + 0.6 * (ridge - 0.5)
        return h, h
    if kind == "metal":
        q = _along(p, axis, 0.95)
        brushed = 2 * fbm(q, scale * 3, 3, seed) - 1
        blot = 2 * fbm(p, scale * 0.25, 3, seed + 9) - 1
        return 0.4 * brushed + 0.6 * blot, 0.5 * brushed
    if kind == "crystal":
        n = 2 * fbm(p, scale, 3, seed) - 1
        return n, 0.3 * n
    if kind == "scales":
        f1 = worley(p, scale, seed)
        dome = 1 - np.clip(f1 / 0.75, 0, 1)
        n = 2 * fbm(p, scale * 2, 3, seed + 3) - 1
        return 0.6 * (dome - 0.5) + 0.3 * n, 1.2 * (dome - 0.5) + 0.2 * n
    # stone: lumpy, with a fine speckle
    lump = 2 * fbm(p, scale, 4, seed) - 1
    speck = 2 * value_noise(p * scale * 6, seed + 11) - 1
    return 0.7 * lump + 0.3 * speck, 0.8 * lump + 0.25 * speck


# ---------------------------------------------------------------- blur within islands


def island_groups(near, reach: int):
    """The texture's islands, and groups of them far enough apart (more than
    reach texels between their boxes) to be blurred together without mixing."""
    from scipy import ndimage

    lab, n = ndimage.label(near > 0.5)
    boxes = ndimage.find_objects(lab)
    groups: list[list[int]] = []
    spans: list[list[tuple[int, int, int, int]]] = []
    for i, b in enumerate(boxes):
        if b is None:
            continue
        box = (b[0].start - reach, b[0].stop + reach, b[1].start - reach, b[1].stop + reach)
        for g, sp in zip(groups, spans):
            if all(box[1] <= o[0] or o[1] <= box[0] or box[3] <= o[2] or o[3] <= box[2] for o in sp):
                g.append(i + 1)
                sp.append(box)
                break
        else:
            groups.append([i + 1])
            spans.append([box])
    return lab, groups


def island_blur(img, lab, groups, sigma: float):
    """Gaussian blur that never mixes one island with another; texels off the
    islands keep their values."""
    from scipy import ndimage

    out = img.copy()
    chan = img.ndim == 3
    sig = (sigma, sigma, 0) if chan else (sigma, sigma)
    for g in groups:
        m = np.isin(lab, g)
        w = ndimage.gaussian_filter(m.astype(np.float32), sigma)
        mm = m[..., None] if chan else m
        num = ndimage.gaussian_filter(img * mm, sig)
        den = w[..., None] if chan else w
        val = num / np.maximum(den, 1e-6)
        out = np.where(mm, val, out)
    return out
