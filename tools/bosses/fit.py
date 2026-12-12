#!/usr/bin/env python3
"""How closely a boss matches its traced reference views.

    python3 tools/bosses/fit.py golem [--out DIR]

Renders the boss unpainted, as clay with its facet edges drawn in white
(like the sheets' "clay render + wireframe edges"), orthographically from
the front, back, left and right at the traced views' scale, and outlines
the reference silhouette (tools/bosses/ref/<id>.json, from trace.py) over
each in red: red fill where the reference has stone and the model none,
blue where the model sticks out. Prints the overlap (intersection over
union) per view, the side views slid along their depth to fit best, and
writes fit_<id>.png; with a `clay` camera in the reference, a perspective
clay render beside it too.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import rig  # noqa: E402,F401  (sets up the import paths)

LIGHT = np.array([-0.35, 0.6, -0.72])
LIGHT /= np.linalg.norm(LIGHT)

# view: (image-right axis, toward-camera axis), up is +Y
VIEWS = {
    "front": (np.array([-1.0, 0, 0]), np.array([0, 0, -1.0])),
    "back": (np.array([1.0, 0, 0]), np.array([0, 0, 1.0])),
    "left": (np.array([0, 0, 1.0]), np.array([-1.0, 0, 0])),
    "right": (np.array([0, 0, -1.0]), np.array([1.0, 0, 0])),
}


def triangles(b) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Every triangle, its chart and its part."""
    ps, ids, parts = [], [], []
    k = 0
    for i, part in enumerate(b.parts):
        for c in part.mesh.charts:
            ps.append(c.p)
            ids.append(np.full(len(c.p), k))
            parts.append(np.full(len(c.p), i))
            k += 1
    return np.concatenate(ps), np.concatenate(ids), np.concatenate(parts)


def posed(b, P, part_of, turns: dict) -> np.ndarray:
    """The triangles with parts turned about their pivots (degrees about
    x, y, z, applied z then y then x), children following."""
    import rig

    world = {}
    for i, pt in enumerate(b.parts):
        rx, ry, rz = turns.get(pt.name, (0.0, 0.0, 0.0))
        R = (rig.Rx(rx) @ rig.Ry(ry) @ rig.Rz(rz))[:3, :3]
        local = np.eye(4)
        local[:3, :3] = R
        local[:3, 3] = pt.pivot - R @ pt.pivot
        world[pt.name] = (world[pt.parent] if pt.parent else np.eye(4)) @ local
    out = P.copy()
    for i, pt in enumerate(b.parts):
        M = world[pt.name]
        sel = part_of == i
        out[sel] = P[sel] @ M[:3, :3].T + M[:3, 3]
    return out


def spread(b, P, part_of, deg: float) -> np.ndarray:
    """Both arms lifted out sideways by `deg` at the shoulder."""
    turns = {}
    for pt in b.parts:
        if pt.parent and pt.name.startswith("arm_"):
            side = -1.0 if pt.pivot[0] < 0 else 1.0
            turns[pt.name] = (0.0, 0.0, side * deg)
    return posed(b, P, part_of, turns)


def raster(sx, sy, depth, W, H):
    """Per pixel: nearest triangle (-1 none). sx, sy, depth: (n, 3);
    nearer is smaller depth."""
    tid = np.full((H, W), -1)
    zbuf = np.full((H, W), np.inf)
    for i in range(len(sx)):
        x0, x1 = int(max(np.floor(sx[i].min()), 0)), int(min(np.ceil(sx[i].max()), W - 1))
        y0, y1 = int(max(np.floor(sy[i].min()), 0)), int(min(np.ceil(sy[i].max()), H - 1))
        if x1 < x0 or y1 < y0:
            continue
        X, Y = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        (ax, bx, cx), (ay, by, cy) = sx[i], sy[i]
        den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(den) < 1e-12:
            continue
        l0 = ((by - cy) * (X - cx) + (cx - bx) * (Y - cy)) / den
        l1 = ((cy - ay) * (X - cx) + (ax - cx) * (Y - cy)) / den
        l2 = 1 - l0 - l1
        inside = (l0 >= -1e-9) & (l1 >= -1e-9) & (l2 >= -1e-9)
        z = l0 * depth[i, 0] + l1 * depth[i, 1] + l2 * depth[i, 2]
        sub = zbuf[y0 : y1 + 1, x0 : x1 + 1]
        take = inside & (z < sub)
        sub[take] = z[take]
        tid[y0 : y1 + 1, x0 : x1 + 1][take] = i
    return tid, zbuf


def clay(tid, zbuf, normals, chart) -> tuple[np.ndarray, np.ndarray]:
    """Grey clay, lit, with white lines where one facet meets another."""
    H, W = tid.shape
    img = np.zeros((H, W, 3))
    img[:] = np.array([0.16, 0.16, 0.18])
    hit = tid >= 0
    n = normals[tid[hit]]
    lam = 0.38 + 0.62 * np.clip(n @ LIGHT, 0, 1)
    img[hit] = lam[:, None] * np.array([0.78, 0.76, 0.8])
    cid = np.where(hit, chart[np.maximum(tid, 0)], -1)
    e = np.zeros((H, W), bool)
    e[:, :-1] |= cid[:, :-1] != cid[:, 1:]
    e[:-1, :] |= cid[:-1, :] != cid[1:, :]
    zz = np.where(np.isfinite(zbuf), zbuf, 1e9)
    e[:, :-1] |= np.abs(zz[:, :-1] - zz[:, 1:]) > 0.15
    e[:-1, :] |= np.abs(zz[:-1, :] - zz[1:, :]) > 0.15
    e &= hit | np.roll(hit, 1, 0) | np.roll(hit, 1, 1)
    img[e] = img[e] * 0.25 + 0.75 * np.array([0.97, 0.96, 0.92])
    return img, e


def ref_mask(view: dict, W: int, H: int, px: float, u0: float, floor_row: float) -> np.ndarray:
    """The traced silhouette at `px` pixels per unit, every traced row
    filling the band of pixel rows it covers."""
    m = np.zeros((H, W), bool)
    step = 1.0 / view["scale"]  # one traced row, in units
    for y, segs in view["rows"]:
        r0 = int(round(floor_row - y * px))
        r1 = int(round(floor_row - (y - step) * px))
        r0, r1 = max(r0, 0), min(r1, H)
        if r1 <= r0:
            continue
        for a, b in segs:
            c0 = int(round((a - u0) * px))
            c1 = int(round((b - u0) * px))
            m[r0:r1, max(c0, 0) : max(min(c1, W), 0)] = True
    return m


def ortho(P, normals, chart, right, toward, px, W, H, u0, floor_row):
    sx = (P @ right - u0) * px
    sy = floor_row - P[..., 1] * px
    depth = -(P @ toward)
    front = normals @ toward > 0
    tid, zbuf = raster(sx[front], sy[front], depth[front], W, H)
    keep = np.nonzero(front)[0]
    tid = np.where(tid >= 0, keep[np.maximum(tid, 0)], -1)
    return tid, zbuf


def runs_mask(rows, W: int, H: int, k: float) -> np.ndarray:
    """Rows of runs in crop pixels as a mask k times the size."""
    m = np.zeros((int(H * k), int(W * k)), bool)
    for y, segs in rows:
        r0, r1 = int(y * k), int((y + 1) * k)
        for s0, s1 in segs:
            m[r0:r1, int(s0 * k) : int((s1 + 1) * k)] = True
    return m


def project(P, cam: dict, target, W: int, H: int, k: float):
    """Screen x, y and depth of points for a camera {az, el (degrees),
    dist, fov, dx, dy (crop pixels)} looking at `target`, at k times the
    crop's size."""
    az, el = np.radians(cam["az"]), np.radians(cam["el"])
    eye = target + cam["dist"] * np.array([np.sin(az) * np.cos(el), np.sin(el), -np.cos(az) * np.cos(el)])
    f = target - eye
    f /= np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    Q = P - eye
    cz = Q @ f
    s = 0.5 * H * k / np.tan(np.radians(cam["fov"]) / 2)
    sx = W * k / 2 + s * (Q @ r) / cz + cam["dx"] * k
    sy = H * k / 2 - s * (Q @ u) / cz + cam["dy"] * k
    return sx, sy, cz, eye


def silhouette(P, cam, target, W, H, k=1.0) -> np.ndarray:
    sx, sy, _, _ = project(P, cam, target, W, H, k)
    img = Image.new("1", (int(W * k), int(H * k)), 0)
    d = ImageDraw.Draw(img)
    for x, y in zip(sx, sy):
        d.polygon(list(zip(x.tolist(), y.tolist())), fill=1)
    return np.asarray(img, bool)


def frame(P, ref_mask, target, W, H, cam: dict) -> dict:
    """A camera's field of view and offset set so the model's box lands on
    the traced silhouette's."""
    ys, xs = np.nonzero(ref_mask)
    rbox = np.array([xs.min(), ys.min(), xs.max() + 1, ys.max() + 1], float)
    q = np.unique(P.reshape(-1, 3), axis=0)
    c = dict(cam, fov=25.0, dx=0.0, dy=0.0)
    for _ in range(4):
        sx, sy, _, _ = project(q, c, target, W, H, 1.0)
        k = (rbox[3] - rbox[1]) / (sy.max() - sy.min())
        c["fov"] = float(np.degrees(2 * np.arctan(np.tan(np.radians(c["fov"]) / 2) / k)))
        sx, sy, _, _ = project(q, c, target, W, H, 1.0)
        c["dx"] += float((rbox[0] + rbox[2]) / 2 - (sx.min() + sx.max()) / 2)
        c["dy"] += float((rbox[1] + rbox[3]) / 2 - (sy.min() + sy.max()) / 2)
    return c


def fit_camera(b, P0, part_of, ref_mask, target, W, H, cam: dict, bounds) -> dict:
    """The clay camera that best overlaps the traced silhouette. For each
    view angle and distance swept, the field of view and the image offset
    are set so the model's box lands on the silhouette's; the best is then
    refined by a simplex search over all six."""
    from scipy.optimize import minimize

    keys = ["az", "el", "dist", "fov", "dx", "dy", "spread"]
    small = ref_mask[::2, ::2]
    cam = dict(cam)
    cam.setdefault("spread", 0.0)
    cache: dict = {}

    def arms(deg: float) -> np.ndarray:
        key = round(deg, 2)
        if key not in cache:
            cache.clear()
            cache[key] = spread(b, P0, part_of, deg)
        return cache[key]
    ys, xs = np.nonzero(ref_mask)
    rbox = np.array([xs.min(), ys.min(), xs.max() + 1, ys.max() + 1], float)
    def loss(v):
        c = dict(zip(keys, v))
        lo, hi = bounds
        if not (1.0 < c["fov"] < 80.0 and c["dist"] > 4.0 and all(lo[k] <= c[k] <= hi[k] for k in lo)):
            return 1.0
        if not -5.0 <= c["spread"] <= 30.0:
            return 1.0
        m = silhouette(arms(c["spread"]), c, target, W, H, 0.5)[: small.shape[0], : small.shape[1]]
        r = small[: m.shape[0], : m.shape[1]]
        return 1.0 - (m & r).sum() / max((m | r).sum(), 1)

    def framed(az, el, dist, deg):
        q = np.unique(arms(deg).reshape(-1, 3), axis=0)
        c = {"az": az, "el": el, "dist": dist, "fov": 25.0, "dx": 0.0, "dy": 0.0, "spread": deg}
        for _ in range(3):
            sx, sy, _, _ = project(q, c, target, W, H, 1.0)
            k = (rbox[3] - rbox[1]) / (sy.max() - sy.min())
            c["fov"] = float(np.degrees(2 * np.arctan(np.tan(np.radians(c["fov"]) / 2) / k)))
            sx, sy, _, _ = project(q, c, target, W, H, 1.0)
            c["dx"] += float((rbox[0] + rbox[2]) / 2 - (sx.min() + sx.max()) / 2)
            c["dy"] += float((rbox[1] + rbox[3]) / 2 - (sy.min() + sy.max()) / 2)
        return c

    best = (loss([cam[k] for k in keys]), dict(cam))
    lo, hi = bounds
    for deg in (0.0, 8.0, 16.0):
        for dist in (16.0, 24.0, 34.0, 50.0):
            for az in np.arange(lo["az"], hi["az"] + 0.1, 5.0):
                for el in np.arange(lo["el"], hi["el"] + 0.1, 4.0):
                    c = framed(float(az), float(el), float(dist), deg)
                    v = loss([c[k] for k in keys])
                    if v < best[0]:
                        best = (v, c)
    x0 = np.array([best[1][k] for k in keys])
    steps = np.array([5.0, 4.0, 5.0, 2.0, 6.0, 6.0, 4.0])
    simplex = np.vstack([x0] + [x0 + np.eye(7)[i] * steps[i] for i in range(7)])
    res = minimize(loss, x0, method="Nelder-Mead",
                   options={"xatol": 0.02, "fatol": 1e-5, "maxiter": 900, "initial_simplex": simplex})
    c = dict(zip(keys, [round(float(x), 3) for x in res.x]))
    print(f"clay camera: {c} (silhouette IoU {1 - res.fun:.3f}; swept best {1 - best[0]:.3f})")
    return c


def clay_view(b, P0, part_of, chart, ref, a) -> list:
    """The model through the fitted clay camera, its facet edges in white,
    the sheet's white wireframe over it in yellow; and how well the two
    sets of lines agree (within 3 crop pixels)."""
    from scipy import ndimage as nd

    v = ref["clay"]
    W, H = v["size"]
    ref_mask = runs_mask(v["mask"], W, H, 1.0)
    q = P0.reshape(-1, 3)
    target = (q.min(0) + q.max(0)) / 2
    cam = v.get("camera") or {"az": 30.0, "el": 10.0, "dist": 30.0, "fov": 25.0, "dx": 0.0, "dy": 0.0}
    if "fov" not in cam:  # angles only: frame the model's box onto the silhouette's
        cam = frame(spread(b, P0, part_of, cam.get("spread", 0.0)), ref_mask, target, W, H, cam)
    elif a.fit_camera:
        bd = v.get("bounds", {"lo": {"az": -60, "el": -10}, "hi": {"az": 60, "el": 40}})
        cam = fit_camera(b, P0, part_of, ref_mask, target, W, H, cam, (bd["lo"], bd["hi"]))
        ref["clay"]["camera"] = cam
        path = HERE / "ref" / f"{a.boss}.json"
        path.write_text(json.dumps(ref, separators=(",", ":")) + "\n")
    k = a.k
    P = spread(b, P0, part_of, cam.get("spread", 0.0))
    n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    normals = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    sx, sy, cz, eye = project(P, cam, target, W, H, k)
    front = np.sum(normals * (eye - P.mean(1)), 1) > 0
    tid, zbuf = raster(sx[front], sy[front], cz[front], int(W * k), int(H * k))
    keep = np.nonzero(front)[0]
    tid = np.where(tid >= 0, keep[np.maximum(tid, 0)], -1)
    img, edges = clay(tid, zbuf, normals, chart)
    lines = runs_mask(v["lines"], W, H, k)
    lines_t = nd.binary_dilation(lines, iterations=1)
    near_model = nd.distance_transform_edt(~edges) <= 3 * k
    near_ref = nd.distance_transform_edt(~lines) <= 3 * k
    recall = (lines & near_model).sum() / max(lines.sum(), 1)
    precision = (edges & near_ref).sum() / max(edges.sum(), 1)
    over = img.copy()
    over[lines_t] = over[lines_t] * 0.2 + np.array([1.0, 0.85, 0.0]) * 0.8
    rm = runs_mask(v["mask"], W, H, k)
    out = rm & ~nd.binary_erosion(rm)
    over[out] = np.array([1.0, 0.2, 0.15])
    t1 = Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8))
    t2 = Image.fromarray((np.clip(over, 0, 1) * 255).astype(np.uint8))
    ImageDraw.Draw(t2).text((6, 4), f"sheet lines found {recall:.0%}, model edges on a line {precision:.0%}",
                            fill=(255, 255, 255))
    print(f"{a.boss} clay: {recall:.1%} of the sheet's wireframe within 3 px of a model edge, "
          f"{precision:.1%} of model edges on the sheet's")
    if a.sheet:
        x0, y0, x1, y1 = v["box"]
        t0 = Image.open(a.sheet).convert("RGB").crop((x0, y0, x1, y1)).resize(t1.size, Image.LANCZOS)
        return [t0, t1, t2]
    return [t1, t2]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("boss")
    ap.add_argument("--out", type=Path, default=HERE / "out")
    ap.add_argument("--k", type=float, default=2.0, help="pixels per reference pixel")
    ap.add_argument("--fit-camera", action="store_true", help="refit the clay camera")
    ap.add_argument("--sheet", type=Path, default=None, help="the reference sheet, to set the clay crop beside")
    a = ap.parse_args()
    import bosses

    b = bosses.load(a.boss)
    ref = json.loads((HERE / "ref" / f"{a.boss}.json").read_text())
    P, chart, part_of = triangles(b)
    n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    normals = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    tiles, scores = [], {}
    for name, (right, toward) in VIEWS.items():
        if name not in ref:
            continue
        v = ref[name]
        px = v["scale"] * a.k
        half = max(abs(s) for _, segs in v["rows"] for seg in segs for s in seg) + 1.0
        W = int(2 * half * px)
        H = int((v["height"] + 1.2) * px)
        floor_row = H - 0.5 * px
        best = (-1.0, 0.0)
        slide = np.arange(-1.2, 1.21, 0.05) if name in ("left", "right") else np.arange(-0.3, 0.31, 0.05)
        tid, zbuf = ortho(P, normals, chart, right, toward, px, W, H, -half, floor_row)
        model = tid >= 0
        for s in slide:
            refm = ref_mask(v, W, H, px, -half + s, floor_row)
            iou = (model & refm).sum() / max((model | refm).sum(), 1)
            if iou > best[0]:
                best = (iou, s)
        iou, s = best
        refm = ref_mask(v, W, H, px, -half + s, floor_row)
        img, _ = clay(tid, zbuf, normals, chart)
        miss = refm & ~model
        extra = model & ~refm
        img[miss] = img[miss] * 0.4 + np.array([0.75, 0.15, 0.12]) * 0.6
        img[extra] = img[extra] * 0.55 + np.array([0.15, 0.35, 0.85]) * 0.45
        edge = refm & ~(np.roll(refm, 1, 0) & np.roll(refm, -1, 0) & np.roll(refm, 1, 1) & np.roll(refm, -1, 1))
        img[edge] = np.array([1.0, 0.2, 0.15])
        tile = Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8))
        ImageDraw.Draw(tile).text((6, 4), f"{name}  IoU {iou:.3f}  slide {s:+.2f}", fill=(255, 255, 255))
        tiles.append(tile)
        scores[name] = round(float(iou), 4)
        print(f"{a.boss} {name}: IoU {iou:.3f} (slid {s:+.2f})")
    if "clay" in ref and "mask" in ref["clay"]:
        tiles += clay_view(b, P, part_of, chart, ref, a)
    Wt = sum(t.width for t in tiles) + 8 * (len(tiles) - 1)
    Ht = max(t.height for t in tiles)
    sheet = Image.new("RGB", (Wt, Ht), (20, 20, 22))
    x = 0
    for t in tiles:
        sheet.paste(t, (x, Ht - t.height))
        x += t.width + 8
    a.out.mkdir(parents=True, exist_ok=True)
    path = a.out / f"fit_{a.boss}.png"
    sheet.save(path)
    print(path, json.dumps(scores))


if __name__ == "__main__":
    main()
