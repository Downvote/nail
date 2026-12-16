"""Meshy slabs fitted to the game's tray (requests: "You can rescale the meshy
models to fit", "When rescaling height, just crop the bottom", "give all of
them smooth edges").

First the edges are smoothed: every triangle is split in four, then ROUNDS
rounds of Taubin smoothing (a shrink step, then an equal swell step, so the
slab keeps its size) round off Meshy's jagged, chipped edges and corners
while the faces stay where they are. Texture coordinates go with the
vertices, so the paint (edge wear included) stays on; normals are taken from
the smoothed shape, shared across texture seams so no seam shows. Open edges
(where a mesh has a hole) stay put.

Each slab keeps its own height scale. Everything lower than DEPTH under its
top face is cut away (triangles crossing the cut are split, texture
coordinates and normals carried along), then the footprint is squeezed to the
game slab's 7.92 x 3.28 studs, centred in x and z with the cut on y = 0.
DEPTH 0.70 = the tray rim's 0.28 over the floor plus the game slab's 0.42, so
a slab lying on the tray floor shows above the rim as much as a game slab.

The top face's height is the area-weighted median height of the upward-facing
faces near the top (TOP_BAND), so a crystal or knob standing on a slab does
not count as its top; such bits still stand above it. The cut is left open:
it lies on the tray floor where no camera sees it.

    python3 -I tray_fit.py in.glb out.glb          one slab
    python3 -I tray_fit.py --list list.json OUTDIR  every slab in tray_sheets.py's list
"""
import json
import sys
from pathlib import Path

import numpy as np
import trimesh

W, DEPTH, D = 7.92, 0.70, 3.28
TOP_BAND = 1.0  # upward faces this far under the highest point count for the top
ROUNDS = 12  # Taubin rounds after one subdivision
LAMBDA, MU = 0.5, -0.53  # shrink, then swell a little more (Taubin's pair)


def smooth(v: np.ndarray, f: np.ndarray, uv: np.ndarray):
    """Subdivide once, then Taubin-smooth the shape. Vertices split at texture
    seams move together. Returns vertices, faces, uv and vertex normals."""
    v2, f2, attr = trimesh.remesh.subdivide(v, f, vertex_attributes={"uv": uv})
    uv2 = attr["uv"]
    key = np.round(v2 / 1e-5).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    inv = inv.reshape(-1)
    p = v2[first].copy()
    fm = inv[f2]
    e = np.sort(np.concatenate([fm[:, [0, 1]], fm[:, [1, 2]], fm[:, [2, 0]]]), 1)
    ue, cnt = np.unique(e, axis=0, return_counts=True)
    fixed = np.zeros(len(p), bool)
    fixed[ue[cnt == 1].ravel()] = True  # open edges stay put
    a, b = ue[:, 0], ue[:, 1]
    deg = np.maximum(np.bincount(np.concatenate([a, b]), minlength=len(p)), 1).astype(float)
    for _ in range(ROUNDS):
        for w in (LAMBDA, MU):
            acc = np.zeros_like(p)
            np.add.at(acc, a, p[b])
            np.add.at(acc, b, p[a])
            lap = acc / deg[:, None] - p
            lap[fixed] = 0
            p = p + w * lap
    nrm = trimesh.Trimesh(p, fm, process=False).vertex_normals
    return p[inv], f2, uv2, np.asarray(nrm)[inv]


def top_level(v: np.ndarray, f: np.ndarray) -> float:
    tri = v[f]
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    area = np.linalg.norm(n, axis=1) / 2
    up = np.where(area > 0, n[:, 1] / np.maximum(2 * area, 1e-12), 0)
    cy = tri[:, :, 1].mean(1)
    keep = (up > 0.8) & (cy > v[:, 1].max() - TOP_BAND)
    if area[keep].sum() <= 0:
        return float(v[:, 1].max())
    y, a = cy[keep], area[keep]
    o = np.argsort(y)
    c = np.cumsum(a[o])
    return float(y[o][np.searchsorted(c, c[-1] / 2)])


def cut_below(v, f, extra, level):
    """Keep the part of the mesh at or above y = level. extra: per-vertex arrays
    (uv, normals) interpolated onto the new vertices."""
    d = v[:, 1] - level
    above = d >= 0
    nv = [v]
    nx = [[e] for e in extra]
    count = len(v)
    cache: dict[tuple[int, int], int] = {}

    def mid(a: int, b: int) -> int:
        nonlocal count
        key = (a, b) if a < b else (b, a)
        if key in cache:
            return cache[key]
        t = d[a] / (d[a] - d[b])
        nv.append((v[a] + (v[b] - v[a]) * t)[None])
        for k, e in enumerate(extra):
            nx[k].append((e[a] + (e[b] - e[a]) * t)[None])
        cache[key] = count
        count += 1
        return cache[key]

    out = []
    for tri in f:
        up = above[tri]
        s = int(up.sum())
        if s == 3:
            out.append(tri)
        elif s == 1:
            r = int(np.argmax(up))
            a, b, c = tri[r], tri[(r + 1) % 3], tri[(r + 2) % 3]
            out.append([a, mid(a, b), mid(a, c)])
        elif s == 2:
            r = int(np.argmin(up))
            c, a, b = tri[r], tri[(r + 1) % 3], tri[(r + 2) % 3]
            ca, bc = mid(c, a), mid(b, c)
            out += [[ca, a, b], [ca, b, bc]]
    v2 = np.concatenate(nv)
    ex2 = [np.concatenate(e) for e in nx]
    f2 = np.asarray(out, int).reshape(-1, 3)
    # drop slivers left where a corner lay on the cut
    t = v2[f2]
    ok = np.linalg.norm(np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]), axis=1) > 1e-9
    return v2, f2[ok], ex2


def fit(src: str, out: str) -> dict:
    mesh = trimesh.load(src, force="mesh")
    v0 = np.asarray(mesh.vertices, float)
    f0 = np.asarray(mesh.faces, int)
    v, f, uv, nrm = smooth(v0, f0, np.asarray(mesh.visual.uv, float))
    top = top_level(v, f)
    level = top - DEPTH
    v2, f2, (uv2, n2) = cut_below(v, f, [uv, nrm], level)
    used = np.unique(f2)
    remap = np.full(len(v2), -1)
    remap[used] = np.arange(len(used))
    v2, uv2, n2, f2 = v2[used], uv2[used], n2[used], remap[f2]
    lo, hi = v2.min(0), v2.max(0)
    sx, sz = W / (hi[0] - lo[0]), D / (hi[2] - lo[2])
    v2[:, 0] = (v2[:, 0] - (lo[0] + hi[0]) / 2) * sx
    v2[:, 1] = v2[:, 1] - level
    v2[:, 2] = (v2[:, 2] - (lo[2] + hi[2]) / 2) * sz
    # a squeeze along x/z turns the normals; scale by the inverse and renormalise
    n2 = n2 / np.array([sx, 1.0, sz])
    n2 /= np.maximum(np.linalg.norm(n2, axis=1, keepdims=True), 1e-12)
    vis = trimesh.visual.TextureVisuals(uv=uv2, material=mesh.visual.material)
    res = trimesh.Trimesh(v2, f2, vertex_normals=n2, visual=vis, process=False)
    res.export(out)
    return {
        "height": round(float(v[:, 1].max() - v[:, 1].min()), 3),
        "top": round(float(top - v[:, 1].min()), 3),
        "above_top": round(float(v2[:, 1].max() - DEPTH), 3),
        "squeeze": [round(float(sx), 3), round(float(sz), 3)],
        "faces": [len(f0), len(f2)],
    }


if __name__ == "__main__":
    if sys.argv[1] == "--list":
        out = Path(sys.argv[3])
        out.mkdir(parents=True, exist_ok=True)
        info = {}
        for e in json.loads(Path(sys.argv[2]).read_text()):
            if e["path"]:
                info[e["material"]] = fit(e["path"], str(out / f"{e['material']}.glb"))
        (out / "fit.json").write_text(json.dumps(info, indent=1))
        print(f"fitted {len(info)} slabs into {out}")
    else:
        print(sys.argv[2], fit(sys.argv[1], sys.argv[2]))
