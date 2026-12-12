#!/usr/bin/env python3
"""Every boss as rigid parts, painted on one texture each, for Roblox.

Each boss is built by its own module beside this one (boss_<id>.py, a
`build() -> rig.Boss`), modelled after the user's boss sheets. Its parts are
laid out together on one texture (all of a boss's parts wear one
SurfaceAppearance), each region painted by its recipe in the part's own
frame, and written as:

  assets/maps/bosses/Boss_<id>_<Map>.png   Color, Normal, Roughness, and
      Metalness / Emissive where any of it is metal or glows
  tools/bosses/out/boss_<id>.fbx            the parts as meshes, Boss_<id>_<part>
  tools/bosses/out/bosses.json              the skeleton (parents, pivots),
      each part's exported bounds, each texture's glow

    python3 tools/bosses/bosses.py                    # every boss
    python3 tools/bosses/bosses.py --only golem       # only these
    python3 tools/bosses/bosses.py --sheet golem      # only review renders
"""

from __future__ import annotations

import argparse
import importlib
import json
import sys
import time
from multiprocessing import get_context
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import rig  # noqa: E402  (sets up the import paths)
import fbx  # noqa: E402
import more  # noqa: E402,F401  (registers recipes)
import recipes  # noqa: E402,F401  (the hammers' leather and rust)
from materials import RECIPES  # noqa: E402
from noise import Noise, hash01, smoothstep  # noqa: E402
from paint import Out, finish, hexc  # noqa: E402
from uvbake import Surface, bake  # noqa: E402

OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "bosses"
MAP_NAMES = ("Color", "Normal", "Roughness", "Metalness", "Emissive")


def ids() -> list[str]:
    return sorted(p.stem[5:] for p in HERE.glob("boss_*.py"))


def load(bid: str) -> rig.Boss:
    return importlib.import_module(f"boss_{bid}").build()


def pack(b: rig.Boss):
    """All the boss's parts on one texture: each chart tagged with its
    part, packed at one density (times its region's weight)."""
    whole = rig.Mesh()
    for i, part in enumerate(b.parts):
        for c in part.mesh.charts:
            c.tag = (c.tag & ((1 << rig.PART_SHIFT) - 1)) | (i << rig.PART_SHIFT)
            whole.charts.append(c)
    weights = {r: spec.weight for r, spec in b.regions.items()}
    return whole.pack(b.size, lambda t: weights.get(int(rig.region_of(t)), 1.0))


def _basis(grain: np.ndarray) -> np.ndarray:
    """Rows: the grain, then two directions square to it."""
    x = rig._unit(grain)
    up = np.array([0.0, 1.0, 0.0]) if abs(x[1]) < 0.9 else np.array([0.0, 0.0, 1.0])
    y = rig._unit(up - x * (up @ x))
    return np.array([x, y, np.cross(x, y)])


def subset(s: Surface, sel: np.ndarray, origin: np.ndarray, R: np.ndarray, k: float) -> Surface:
    """The texels `sel`, in the part's own frame (origin at its pivot, the
    grain along X), every length times k."""
    return Surface(
        size=s.size, mask=s.mask, near=s.near, idx=s.idx[sel],
        p=((s.p[sel] - origin) @ R.T) * k,
        n=s.n[sel] @ R.T,
        t=(s.t[sel] @ R.T) * k,
        b=(s.b[sel] @ R.T) * k,
        tag=s.tag[sel],
        edge=s.edge[sel] * k,
        crease=s.crease[sel] * k,
        chart=s.chart[sel],
    )


def cut_facets(s: Surface, albedo, rough, seed: int):
    """A cut stone, facet by facet a little lighter or darker, glossier or
    duller."""
    key = np.round(s.n * 6).astype(np.int64) + 8
    fid = key[:, 0] * 289 + key[:, 1] * 17 + key[:, 2]
    tone = 0.82 + 0.3 * hash01(fid, seed)
    return np.clip(albedo * tone[:, None], 0, 1), np.clip(rough * (0.75 + 0.5 * hash01(fid, seed + 2)), 0.03, 1)


def paint(b: rig.Boss, p, uv, tags, vn) -> tuple[dict, float]:
    s = bake(p, uv, b.size, tags, vn)
    K = len(s)
    col, h, rgh, met, emit = np.zeros((K, 3)), np.zeros(K), np.zeros(K), np.zeros(K), np.zeros(K)
    region, part = rig.region_of(s.tag), rig.part_of(s.tag)
    strength = 0.0
    for pi, pt in enumerate(b.parts):
        R = _basis(pt.grain)
        for r, spec in b.regions.items():
            sel = (part == pi) & (region == r)
            if not sel.any():
                continue
            sub = subset(s, sel, pt.pivot, R, spec.scale)
            fn = RECIPES[spec.recipe] if isinstance(spec.recipe, str) else spec.recipe
            o = fn(sub, Noise(b.seed + 17 * r + 101 * pi))
            albedo, rough = o.albedo, o.rough
            if spec.cut:
                albedo, rough = cut_facets(sub, albedo, rough, b.seed + r)
            col[sel] = albedo
            h[sel] = o.height / spec.scale
            rgh[sel] = rough
            met[sel] = np.asarray(o.metal, float) * np.ones(int(sel.sum()))
            if o.emit is not None and o.strength > 0:
                emit[sel] = np.clip(o.emit, 0, 1)
                strength = max(strength, float(o.strength))
    maps = finish(s, Out(col, h, rgh, met, emit if strength > 0 else None))
    return maps, strength


# ---------------------------------------------------------------- review


def render(p, uv, vn, maps, tint, strength, shots, W=420, H=420) -> Image.Image:
    import hammerlook as look

    look.LIGHT = rig._unit([-0.45, 0.65, -0.62])  # from in front, above and to the left
    img = Image.new("RGB", (W * len(shots), H))
    for k, (eye, target, fov) in enumerate(shots):
        tid, bary = look.raster(p, np.asarray(eye, float), np.asarray(target, float), W, H, fov)
        im = look.shade(maps, tint, strength, p, uv, vn, tid, bary, np.asarray(eye, float))
        img.paste(Image.fromarray((im * 255).astype(np.uint8)), (k * W, 0))
    return img


def review_shots(p) -> list:
    q = p.reshape(-1, 3)
    lo, hi = q.min(0), q.max(0)
    c = (lo + hi) / 2
    r = float(np.linalg.norm(hi - lo)) * 1.25
    t = c
    return [
        (t + np.array([0.0, 0.12, -1.0]) * r, t, 40.0),  # front
        (t + np.array([-0.7, 0.3, -0.7]) * r, t, 40.0),  # three quarters, front left
        (t + np.array([1.0, 0.1, 0.0]) * r, t, 40.0),  # right side
        (t + np.array([0.55, 0.35, 0.8]) * r, t, 40.0),  # three quarters, behind
    ]


def build_one(bid: str):
    t0 = time.time()
    b = load(bid)
    p, uv, tags, vn, rho = pack(b)
    maps, strength = paint(b, p, uv, tags, vn)
    print(f"  {bid}: {len(p)} triangles, {len(b.parts)} parts, {rho:.1f} texels/stud, {time.time() - t0:.1f}s",
          flush=True)
    return bid, b, (p, uv, tags, vn, rho), {k: v.astype(np.float32) for k, v in maps.items()}, strength


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--sheet", nargs="*", help="only render review sheets of these")
    ap.add_argument("--out", type=Path, default=None, help="where review sheets go (default out/)")
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--only", nargs="*", help="build and write only these bosses")
    args = ap.parse_args()
    todo = args.sheet or args.only or ids()
    with get_context("fork").Pool(min(args.jobs, len(todo))) as pool:
        done = pool.map(build_one, todo)
    OUT.mkdir(exist_ok=True)
    if args.sheet is not None:
        where = args.out or OUT
        where.mkdir(parents=True, exist_ok=True)
        for bid, b, (p, uv, tags, vn, rho), maps, strength in done:
            img = render(p, uv, vn, maps, hexc(b.glow), strength, review_shots(p))
            ImageDraw.Draw(img).text((6, 4), f"{bid}: {len(p)} tris, {len(b.parts)} parts", fill=(255, 255, 255))
            path = where / f"boss_{bid}.png"
            img.save(path)
            Image.fromarray((maps["Color"] * 255).astype(np.uint8)).save(where / f"boss_{bid}_color.png")
            print(path)
        return

    MAPS.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((OUT / "bosses.json").read_text()) if (OUT / "bosses.json").exists() else {}
    for bid, b, (p, uv, tags, vn, rho), maps, strength in done:
        stem = f"Boss_{bid}"
        files = {}
        for name in MAP_NAMES:
            if name not in maps or (name == "Metalness" and maps[name].max() < 0.01):
                continue
            if name == "Emissive" and strength <= 0:
                continue
            a = maps[name]
            img = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB" if a.ndim == 3 else "L")
            img.save(MAPS / f"{stem}_{name}.png", optimize=True)
            files[name] = f"{stem}_{name}.png"
        part_ix = rig.part_of(tags)
        records, parts = [], []
        for i, pt in enumerate(b.parts):
            sel = part_ix == i
            entry = {"name": pt.name, "parent": pt.parent, "pivot": [round(float(v), 4) for v in pt.pivot]}
            if sel.any():
                rec = np.zeros(int(sel.sum()), fbx.SMOOTH_RECORD)
                rec["p"] = p[sel]
                n = np.cross(p[sel][:, 1] - p[sel][:, 0], p[sel][:, 2] - p[sel][:, 0])
                rec["n"] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
                rec["c"] = 1.0
                rec["uv"] = uv[sel]
                rec["vn"] = vn[sel]
                assert len(rec) <= fbx.MAX_TRIANGLES, f"{bid}.{pt.name}: {len(rec)} triangles"
                mesh = f"Boss_{bid}_{pt.name}"
                records.append((mesh, rec))
                q = rec["p"].reshape(-1, 3)
                entry.update({"mesh": mesh, "triangles": len(rec), "min": q.min(0).tolist(),
                              "max": q.max(0).tolist()})
            parts.append(entry)
        path = OUT / f"boss_{bid}.fbx"
        path.write_bytes(fbx.write_fbx(fbx.scene(records)))
        q = p.reshape(-1, 3)
        manifest[bid] = {
            "model": f"Nail Boss {bid}", "file": path.name, "maps": files, "strength": round(strength, 3),
            "tint": [round(float(c), 3) for c in hexc(b.glow)], "parts": parts,
            "min": q.min(0).tolist(), "max": q.max(0).tolist(), "triangles": len(p),
        }
        print(f"wrote {path} ({len(p)} triangles) and {len(files)} maps")
    (OUT / "bosses.json").write_text(json.dumps(manifest, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
