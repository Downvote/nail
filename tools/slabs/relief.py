#!/usr/bin/env python3
"""Relief slabs: the block, whole and split, with its top carved to the
material's own surface, one set of meshes for each material the 70-sheet set
draws (tools/slabs/sheet70.py).

Request: "Yes, and update hammer parts that use materials that have
changed textured", answering "Should I start building those per-material
slab models?" (carved geometry from the height maps).

The carving is a low pass of the material's height map (sheet70.height,
which its normal map is made from), cut down only, so the top's highest
points stay where the flat block's top is: by up to AMPLITUDE studs (by the
material's kind) where the height map is lowest. It runs down the sides to
nothing at their lower edge, so the underside, its chamfers and corners are
the flat block's (tools/slabs/block.py). Every mesh keeps the flat block's
UV layout, so the material's painted maps fit as they are: the top, its
chamfers and the top corners are painted where they were (they move down
with the carving); the sides and the breaks, flat still, are cut down (each
point is painted where it now is on its face).

The top is a triangulated irregular network: points along each edge where
the carving's profile bends (Douglas-Peucker), then inside, where the
surface is furthest from the carving, until it is within EPS studs
everywhere or has BUDGET points. A half's top ends at its break; the whole
block's top is the two halves' tops and the strip between them, so the
block and its halves match.

    python3 tools/slabs/relief.py granite oak     # tools/slabs/out/relief_preview.png
    python3 tools/slabs/relief.py --fbx           # tools/slabs/out/relief/group_NN.fbx + relief.json
"""

from __future__ import annotations

import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import cv2
import numpy as np
import triangle
from scipy.spatial import Delaunay

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "courtyard"))
import block  # noqa: E402
import fbx  # noqa: E402
import sheet70  # noqa: E402

OUT = HERE / "out" / "relief"
H = block.SIZE / 2  # half the block: 3.96, 0.21, 1.64
TOP_X = H[0] - block.CHAMFER  # the top face's edges
TOP_Z = H[2] - block.CHAMFER
SIDE_Y = H[1] - block.CHAMFER  # the sides' top edge (and -SIDE_Y their lower edge)
GAP = block.GAP
NAIL = (0.0, 0.4)  # x, z: where the nail goes into the top (Shared.Stations)

# studs: the deepest cut, by kind (wood's grain is shallow, stone's cracks deep)
AMPLITUDE = {"wood": 0.06, "stone": 0.1, "metal": 0.05, "crystal": 0.07}
SMOOTH = 3.0  # px (sigma, at sheet70.DEPTH_PX): the height map's detail left to the normal map
EPS = 0.004  # studs: how far the mesh may stray from the carving
BUDGET = 1400  # points in a half's top
STEP = 0.0125  # studs: where the carving is looked at (along edges and inside)
GROUP = 6  # materials to an uploaded model


# ----------------------------------------------------------------- the carving


class Carving:
    """How deep the top is cut at each point (studs, >= 0)."""

    def __init__(self, mid: str):
        h = sheet70.height(mid).astype(np.float32)
        s = h.shape[0] / sheet70.DEPTH_PX
        g = cv2.GaussianBlur(h, (0, 0), SMOOTH * s)
        lo, hi = np.quantile(g, (0.005, 0.995))
        g = np.clip((g - lo) / max(float(hi - lo), 1e-6), 0, 1)
        self.amp = AMPLITUDE.get(sheet70.kind(mid), AMPLITUDE["stone"])
        self.d = (self.amp * (1 - g)).astype(np.float64)
        self.rows, self.cols = self.d.shape
        gz, gx = np.gradient(self.d)
        self.gx = gx / (2 * H[0] / self.cols)  # studs of depth per stud
        self.gz = gz / (2 * H[2] / self.rows)

    def _at(self, img: np.ndarray, x, z) -> np.ndarray:
        # the top image spans the whole block (sheetpaint): row 0 at z = -H[2]
        x = np.clip(np.asarray(x, float), -TOP_X, TOP_X)
        z = np.clip(np.asarray(z, float), -TOP_Z, TOP_Z)
        c = np.clip((x / (2 * H[0]) + 0.5) * self.cols - 0.5, 0, self.cols - 1.001)
        r = np.clip((z / (2 * H[2]) + 0.5) * self.rows - 0.5, 0, self.rows - 1.001)
        c0, r0 = np.floor(c).astype(int), np.floor(r).astype(int)
        fc, fr = c - c0, r - r0
        a = img[r0, c0] * (1 - fc) + img[r0, c0 + 1] * fc
        b = img[r0 + 1, c0] * (1 - fc) + img[r0 + 1, c0 + 1] * fc
        return a * (1 - fr) + b * fr

    def depth(self, x, z) -> np.ndarray:
        """The cut at (x, z), the top's edge's for points beyond it."""
        return self._at(self.d, x, z)

    def up(self, x, z) -> np.ndarray:
        """The carved top's unit normal at (x, z)."""
        n = np.stack([self._at(self.gx, x, z), np.ones_like(np.asarray(x, float)), self._at(self.gz, x, z)], -1)
        return n / np.linalg.norm(n, axis=-1, keepdims=True)

    def move(self, p: np.ndarray) -> np.ndarray:
        """Points of the flat block, carved: the top and its chamfers down
        by the cut, the sides less with depth, nothing below them."""
        p = np.array(p, float)
        w = np.clip((p[..., 1] + SIDE_Y) / (2 * SIDE_Y), 0, 1)
        p[..., 1] -= self.depth(p[..., 0], p[..., 2]) * w
        return p


def _bends(t: np.ndarray, y: np.ndarray, eps: float) -> np.ndarray:
    """Douglas-Peucker: the samples of the profile y(t) a polyline needs to
    stay within eps of it (both ends always)."""
    keep = np.zeros(len(t), bool)
    keep[0] = keep[-1] = True
    stack = [(0, len(t) - 1)]
    while stack:
        i, j = stack.pop()
        if j <= i + 1:
            continue
        line = y[i] + (y[j] - y[i]) * (t[i + 1 : j] - t[i]) / (t[j] - t[i])
        err = np.abs(y[i + 1 : j] - line)
        k = int(np.argmax(err))
        if err[k] > eps:
            m = i + 1 + k
            keep[m] = True
            stack += [(i, m), (m, j)]
    return t[keep]


def _span(a: float, b: float) -> np.ndarray:
    n = max(int(np.ceil((b - a) / STEP)), 1)
    return np.linspace(a, b, n + 1)


class Edges:
    """The samples along each edge of the top, shared by every piece that
    meets there (top, chamfer, side, break), so no seam opens."""

    def __init__(self, cut: Carving):
        def along_x(a, b, z):
            t = _span(a, b)
            return _bends(t, cut.depth(t, np.full_like(t, z)), EPS)

        def along_z(x):
            t = _span(-TOP_Z, TOP_Z)
            return _bends(t, cut.depth(np.full_like(t, x), t), EPS)

        # x samples of the back (z-) and front (z+) edges, per half
        self.x = {(side, z): along_x(*((-TOP_X, -GAP) if side < 0 else (GAP, TOP_X)), z)
                  for side in (-1, 1) for z in (-TOP_Z, TOP_Z)}
        # z samples of the ends, and of the break (both halves' sides of it)
        self.z = {-1: along_z(-TOP_X), 1: along_z(TOP_X)}
        self.mid = np.union1d(along_z(-GAP), along_z(GAP))

    def xs(self, which: str, z: float) -> np.ndarray:
        parts = [self.x[(s, z)] for s in _sides(which)]
        return np.concatenate(parts)


def _sides(which: str) -> tuple[int, ...]:
    return {"Block": (-1, 1), "BlockLeft": (-1,), "BlockRight": (1,)}[which]


# ------------------------------------------------------------------ the top


def _ring(e: Edges, side: int) -> np.ndarray:
    """A half's top outline (x, z), anticlockwise seen from above (+y)."""
    lo, hi = (-TOP_X, -GAP) if side < 0 else (GAP, TOP_X)
    zl = e.z[-1] if side < 0 else e.mid  # the low-x end's samples
    zh = e.mid if side < 0 else e.z[1]
    back = e.x[(side, -TOP_Z)]
    front = e.x[(side, TOP_Z)]
    # seen from +y with x right and z down the screen, anticlockwise runs
    # along the front (z+) to +x, back along z-, ...: build it and let
    # _upward fix the winding of the triangles instead
    pts = [np.column_stack([back, np.full_like(back, -TOP_Z)]),
           np.column_stack([np.full_like(zh, hi), zh])[1:],
           np.column_stack([front[::-1], np.full_like(front, TOP_Z)])[1:],
           np.column_stack([np.full_like(zl, lo), zl[::-1]])[1:-1]]
    return np.concatenate(pts)


def tin(cut: Carving, e: Edges, side: int) -> tuple[np.ndarray, np.ndarray]:
    """A half's top: points (n, 2) of x, z and triangles (t, 3)."""
    ring = _ring(e, side)
    lo, hi = (-TOP_X, -GAP) if side < 0 else (GAP, TOP_X)
    gx = np.arange(lo + STEP, hi - STEP / 2, STEP)
    gz = np.arange(-TOP_Z + STEP, TOP_Z - STEP / 2, STEP)
    G = np.stack(np.meshgrid(gx, gz), -1).reshape(-1, 2)
    Gd = cut.depth(G[:, 0], G[:, 1])
    P = ring.copy()
    Pd = cut.depth(P[:, 0], P[:, 1])
    free = np.ones(len(G), bool)
    while len(P) < BUDGET:
        tri = Delaunay(P)
        s = tri.find_simplex(G)
        T = tri.transform[s]
        b = np.einsum("nij,nj->ni", T[:, :2], G - T[:, 2])
        bary = np.column_stack([b, 1 - b.sum(1)])
        err = np.abs((bary * Pd[tri.simplices[s]]).sum(1) - Gd)
        err[~free | (s < 0)] = 0
        if err.max() <= EPS:
            break
        # the worst point in each triangle that is off, worst first
        order = np.lexsort((-err, s))
        first = order[np.r_[True, s[order][1:] != s[order][:-1]]]
        first = first[err[first] > EPS]
        first = first[np.argsort(-err[first])][: BUDGET - len(P)]
        P = np.vstack([P, G[first]])
        Pd = np.concatenate([Pd, Gd[first]])
        free[first] = False
    # the final mesh: constrained to the outline, so it is exactly the half
    n = len(ring)
    seg = np.column_stack([np.arange(n), (np.arange(n) + 1) % n])
    out = triangle.triangulate({"vertices": P, "segments": seg}, "pQ")
    assert len(out["vertices"]) == len(P), "the top's outline crossed itself"
    return out["vertices"], out["triangles"]


# ------------------------------------------------------------------ pieces


class Piece:
    """Triangles of one chart: flat positions (t, 3, 3) and how they are
    carved, painted and shaded."""

    def __init__(self, chart: str, flat: np.ndarray, paint: str = "moved", smooth: bool = False):
        self.chart, self.flat, self.paint, self.smooth = chart, flat, paint, smooth


def _strip(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Quads between two polylines of equal length, as triangles."""
    t = []
    for i in range(len(a) - 1):
        t.append([a[i], a[i + 1], b[i + 1]])
        t.append([a[i], b[i + 1], b[i]])
    return np.array(t)


def _flat_poly(cut: Carving, pts3: np.ndarray, axes: tuple[int, int]) -> np.ndarray:
    """A carved planar polygon (given flat, in order) as triangles: it is
    triangulated where it ends up, so no triangle folds over."""
    moved = cut.move(pts3)
    q = moved[:, list(axes)]
    n = len(q)
    seg = np.column_stack([np.arange(n), (np.arange(n) + 1) % n])
    out = triangle.triangulate({"vertices": q, "segments": seg}, "pQ")
    assert len(out["vertices"]) == n, "a side's outline crossed itself"
    return pts3[out["triangles"]]


def pieces(cut: Carving, e: Edges, tops: dict[int, tuple[np.ndarray, np.ndarray]], which: str) -> list[Piece]:
    sides = _sides(which)
    out: list[Piece] = []
    # the top
    for s in sides:
        P, T = tops[s]
        p3 = np.column_stack([P[:, 0], np.full(len(P), H[1]), P[:, 1]])
        out.append(Piece("y+", p3[T], "moved", smooth=True))
    if which == "Block":
        z = e.mid
        a = np.column_stack([np.full_like(z, -GAP), np.full_like(z, H[1]), z])
        b = np.column_stack([np.full_like(z, GAP), np.full_like(z, H[1]), z])
        out.append(Piece("y+", _strip(a, b), "moved", smooth=True))
    lo = -TOP_X if -1 in sides else GAP
    hi = TOP_X if 1 in sides else -GAP
    # the top's chamfers and the sides under them, front and back
    for sz in (-1, 1):
        xs = e.xs(which, sz * TOP_Z)
        inner = np.column_stack([xs, np.full_like(xs, H[1]), np.full_like(xs, sz * TOP_Z)])
        outer = np.column_stack([xs, np.full_like(xs, SIDE_Y), np.full_like(xs, sz * H[2])])
        out.append(Piece(f"cy+1z{sz:+d}", _strip(inner, outer)))
        face = np.vstack([[[lo, -SIDE_Y, sz * H[2]], [hi, -SIDE_Y, sz * H[2]]], outer[::-1]])
        out.append(Piece(f"z{'+' if sz > 0 else '-'}", _flat_poly(cut, face, (0, 1)), "cut"))
    # the ends: chamfer, side, the corners and upright chamfers
    for sx in sides:
        zs = e.z[sx]
        inner = np.column_stack([np.full_like(zs, sx * TOP_X), np.full_like(zs, H[1]), zs])
        outer = np.column_stack([np.full_like(zs, sx * H[0]), np.full_like(zs, SIDE_Y), zs])
        out.append(Piece(f"cx{sx:+d}y+1", _strip(inner, outer)))
        face = np.vstack([[[sx * H[0], -SIDE_Y, -TOP_Z], [sx * H[0], -SIDE_Y, TOP_Z]], outer[::-1]])
        out.append(Piece(f"x{'+' if sx > 0 else '-'}", _flat_poly(cut, face, (2, 1)), "cut"))
        for sz in (-1, 1):
            out.append(Piece(f"k{sx:+d}+1{sz:+d}", None))
            out.append(Piece(f"cx{sx:+d}z{sz:+d}", None, "cut"))
    # the breaks
    for s, name in ((-1, "breakL"), (1, "breakR")):
        if which != {-1: "BlockLeft", 1: "BlockRight"}[s]:
            continue
        x = s * GAP
        top = e.mid[::-1]  # z+ to z-
        ring = [[-H[1], -TOP_Z], [-H[1], TOP_Z], [-SIDE_Y, H[2]], [SIDE_Y, H[2]]]
        ring += [[H[1], z] for z in top]
        ring += [[SIDE_Y, -H[2]], [-SIDE_Y, -H[2]]]
        ring = np.array(ring)
        p3 = np.column_stack([np.full(len(ring), x), ring[:, 0], ring[:, 1]])
        out.append(Piece(name, _flat_poly(cut, p3, (2, 1)), "cut"))
    return out


# the underside, its chamfers and corners: the flat block's
BOTTOM = ("y-", "cx-1y-1", "cx+1y-1", "cy-1z-1", "cy-1z+1", "k-1-1-1", "k-1-1+1", "k+1-1-1", "k+1-1+1")


def mesh(cut: Carving, e: Edges, tops, cs: dict[str, block.Chart], which: str) -> np.ndarray:
    """One mesh's triangles as fbx.SMOOTH_RECORD."""
    recs = []
    for pc in pieces(cut, e, tops, which):
        ch = cs[pc.chart]
        flat = pc.flat
        if flat is None:  # a whole chart of the flat block
            flat = block._fan(ch.poly)
        moved = cut.move(flat)
        # painted where it was (moved with the carving), or where it is now
        src = flat if pc.paint == "moved" else moved
        if ch.tag == block.FRESH:
            src = src.copy()
            src[..., 0] = 0
        uv = ch.uv(src.reshape(-1, 3)).reshape(-1, 3, 2)
        n = np.cross(moved[:, 1] - moved[:, 0], moved[:, 2] - moved[:, 0])
        keep = np.linalg.norm(n, axis=1) > 1e-10
        moved, uv, n = moved[keep], uv[keep], n[keep]
        n /= np.linalg.norm(n, axis=1, keepdims=True)
        want = np.array([0.0, 1.0, 0.0]) if pc.smooth else ch.normal
        flip = n @ want < 0
        moved[flip] = moved[flip][:, [0, 2, 1]]
        uv[flip] = uv[flip][:, [0, 2, 1]]
        n[flip] = -n[flip]
        r = np.zeros(len(moved), fbx.SMOOTH_RECORD)
        r["p"], r["n"], r["c"], r["uv"] = moved, n, 1.0, uv
        if pc.smooth:
            r["vn"] = cut.up(moved[..., 0], moved[..., 2])
        else:
            r["vn"] = n[:, None, :]
        recs.append(r)
    # the underside: the flat block's, clipped to the half
    for name in BOTTOM:
        ch = cs[name]
        poly = ch.poly
        if which == "BlockLeft":
            poly = block._clip(poly, lambda q: -GAP - q[0])
        elif which == "BlockRight":
            poly = block._clip(poly, lambda q: q[0] - GAP)
        if len(poly) < 3:
            continue
        tri = block._fan(poly)
        r = np.zeros(len(tri), fbx.SMOOTH_RECORD)
        r["p"], r["n"], r["c"] = tri, ch.normal, 1.0
        r["uv"] = ch.uv(tri.reshape(-1, 3)).reshape(-1, 3, 2)
        r["vn"] = ch.normal
        recs.append(r)
    return np.concatenate(recs)


def build(mid: str, cs: dict[str, block.Chart]) -> dict:
    cut = Carving(mid)
    e = Edges(cut)
    tops = {s: tin(cut, e, s) for s in (-1, 1)}
    meshes = {which: mesh(cut, e, tops, cs, which) for which in block.MESHES}
    return {"mid": mid, "meshes": meshes, "drop": float(cut.depth(*NAIL)), "amplitude": cut.amp}


def charts() -> dict[str, block.Chart]:
    cs, _ = block.build()
    return {ch.name: ch for ch in cs}


# ------------------------------------------------------------------ outputs


def render(mids: list[str], path: Path, W: int = 460, Hh: int = 260) -> None:
    """For each: the flat block, the carved block, and its halves pulled
    apart, lit with the material's painted maps (tools/slabs/preview.py)."""
    import preview
    from PIL import Image, ImageDraw

    cs = charts()
    flat_cs, _ = block.build()
    eye_a, at_a = np.array([2.6, 2.2, 6.4]), np.array([0.0, -0.1, 0.0])
    eye_b, at_b = np.array([-0.4, 1.6, 4.2]), np.array([0.0, -0.1, 0.0])
    sheet = Image.new("RGB", (3 * W, Hh * len(mids)), (0, 0, 0))
    d = ImageDraw.Draw(sheet)
    for row, mid in enumerate(mids):
        maps, info = preview.load(mid)
        made = build(mid, cs)
        views = []
        p, uv, _ = block.triangles(flat_cs, "Block")
        views.append((p, uv, None, eye_a, at_a))
        r = made["meshes"]["Block"]
        views.append((r["p"], r["uv"], r["vn"], eye_a, at_a))
        a, b = made["meshes"]["BlockLeft"], made["meshes"]["BlockRight"]
        shift = np.array([0.35, 0, 0])
        views.append((np.concatenate([a["p"] - shift, b["p"] + shift]), np.concatenate([a["uv"], b["uv"]]),
                      np.concatenate([a["vn"], b["vn"]]), eye_b, at_b))
        for col, (p, uv, vn, eye, at) in enumerate(views):
            p, uv = p.astype(np.float64), uv.astype(np.float64)
            n, T, B = preview.frames(p, uv)
            tid, bary = preview.raster(p, eye, at, W, Hh)
            img = preview.shade(maps, info, p, uv, n, T, B, tid, bary, eye,
                                None if vn is None else vn.astype(np.float64))
            sheet.paste(Image.fromarray((img * 255).astype(np.uint8)), (col * W, row * Hh))
        tris = ", ".join(f"{k} {len(v)}" for k, v in made["meshes"].items())
        d.text((6, row * Hh + 4), f"{mid}: flat / carved (up to {made['amplitude']:.2f}) / halves; {tris} tris",
               fill=(255, 255, 255))
        print(mid, tris, flush=True)
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)
    print(path)


def _one(job: tuple[str, dict[str, block.Chart]]) -> dict:
    mid, cs = job
    made = build(mid, cs)
    parts = []
    for which, r in made["meshes"].items():
        q = r["p"].reshape(-1, 3)
        parts.append({"name": which, "triangles": int(len(r)), "min": q.min(0).round(6).tolist(),
                      "max": q.max(0).round(6).tolist()})
    return {**made, "parts": parts}


def export(jobs: int = 4) -> None:
    """Every sheet material's meshes, GROUP materials to a model:
    out/relief/group_NN.fbx (meshes named <Block|BlockLeft|BlockRight>_<id>)
    and out/relief/relief.json (each material's group, nail drop and mesh
    bounds)."""
    OUT.mkdir(parents=True, exist_ok=True)
    cs = charts()
    mids = sorted(sheet70.drawn())
    groups = [mids[k:k + GROUP] for k in range(0, len(mids), GROUP)]
    spec: dict = {"size": block.SIZE.tolist(), "groups": [], "materials": {}}
    with ProcessPoolExecutor(jobs) as pool:
        for g, members in enumerate(groups, 1):
            made = list(pool.map(_one, [(m, cs) for m in members]))
            meshes = []
            for m in made:
                for which, r in m["meshes"].items():
                    meshes.append((f"{which}_{m['mid']}", r))
                spec["materials"][m["mid"]] = {"group": g, "drop": round(m["drop"], 5), "parts": m["parts"]}
            path = OUT / f"group_{g:02d}.fbx"
            path.write_bytes(fbx.write_fbx(fbx.scene(meshes)))
            spec["groups"].append({"file": path.name, "materials": members})
            tris = sum(len(r) for _, r in meshes)
            print(f"{path.name}: {', '.join(members)}; {tris} tris, {path.stat().st_size // 1024} KB", flush=True)
    (OUT / "relief.json").write_text(json.dumps(spec, indent=1) + "\n")


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--fbx" in sys.argv:
        export()
        return
    render(args or ["granite", "oak", "gold"], HERE / "out" / "relief_preview.png")


if __name__ == "__main__":
    main()
