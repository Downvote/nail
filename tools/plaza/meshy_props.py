#!/usr/bin/env python3
"""The plaza's props that Meshy made, as game meshes.

Meshy (text-to-3d, meshy-t2 smart topology, PBR) made each prop from a
prompt in tools/plaza/meshy_prompts.json (tools/plaza/meshy_job.sh; the
downloads, tools/plaza/meshy/<id>/model.glb, are not kept in git: their
task records hold signed URLs). Each comes as one mesh with one texture
set, scaled so its longest side is 1 and facing +Z. This keeps Meshy's
mesh, UVs and maps and only:

  sizes it    in studs (SPEC: its height, or its length along X), stands
              it on its foot at the origin, centred, front toward +Z (the
              kit's convention, tools/courtyard/kit.py), turned first
              where Meshy laid it down (SPEC `turn`);
  splits      Meshy's maps into Roblox's: Color, Normal, Roughness and
              Metalness (only where something is metal), 1024 square;
  finds       the round part that glows (a lamp's globe: bright texels
              of that colour, SPEC `glow`; the forge's coals, painted on
              its flat arch: SPEC `glow_at`): the game puts a Neon ball and
              a light there, so only round things glow.

It writes:
  assets/maps/plaza/Prop_<id>_<Map>.png
  tools/plaza/out/props.fbx    every prop as one MeshPart, Prop_<id>, side
                               by side along X (OFFSET apart)
  tools/plaza/out/props.json   each prop's exported bounds and offset, its
                               size, triangles, glow and maps

    python3 tools/plaza/meshy_props.py                 # every prop in SPEC
    python3 tools/plaza/meshy_props.py --sheet OUT.png # and a review sheet

Needs numpy, Pillow and trimesh; the sheet needs Node and Playwright.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
import fbx  # noqa: E402

MESHY = HERE / "meshy"
OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "plaza"
MAP_SIZE = 1024
GAP = 6.0  # studs between props laid side by side in the FBX

# Each prop's size in studs: `height` (Y) or `length` (X, its long side
# once turned). `source`: the Meshy prop it comes from, if not its own
# name. `turn`: (axis, degrees) applied first, where Meshy laid the prop
# down. `depth`: squash it front to back to this many studs (Meshy made
# the sign board as deep as it is wide); `squat`: squash its height by
# this (the sign board, wider than tall like the reference's). `glow`: which bright part glows
# ("globe": a lamp's warm white glass, found from its colour), or
# `glow_at`: where the glow sits, in studs, when it is painted on a flat
# face (the forge's arch). The plaza uses only the props listed here; the
# rest Meshy made were not used (lampPost: a thin hook-arm lamp,
# wallBanner: a wide one, both unlike the reference; barrel: lying on its
# side with a lid on top and a bung at the front, made again upright).
SPEC: dict[str, dict] = {
    "statue": {"height": 15.0},
    "lampPostChunky": {"height": 11.0, "glow": "globe"},
    "lantern": {"height": 2.8, "glow": "globe"},
    "bench": {"length": 7.0},
    "bannerPole": {"height": 12.5},
    "wallBannerTall": {"height": 9.0},
    "treeGreen": {"height": 19.0},
    "treeBlossom": {"height": 19.0},
    "treePine": {"height": 17.0},
    "bush": {"length": 5.0},
    "flowerBed": {"length": 8.0},
    "forge": {"height": 8.5, "glow_at": {"kind": "coals", "centre": [0.0, 1.9, 2.5], "radius": 0.8}},
    "anvil": {"length": 3.4},
    "plankPile": {"length": 8.0},
    "bigHammer": {"length": 9.0},
    "crate": {"height": 2.6},
    "barrel": {"height": 3.4, "source": "barrelUpright"},
    "toolRack": {"height": 7.5},
    "signBoard": {"length": 9.5, "depth": 0.9, "squat": 0.62},
    "workbench": {"length": 6.5},
}


def turn_matrix(axis: str, deg: float) -> np.ndarray:
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    if axis == "x":
        return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
    if axis == "y":
        return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def load(pid: str):
    """The prop's triangles (T, 3, 3), corner UVs (v up), corner normals and
    its material's three textures."""
    import trimesh

    src = SPEC.get(pid, {}).get("source", pid)
    m = trimesh.load(MESHY / src / "model.glb", force="mesh", process=False)
    f = np.asarray(m.faces)
    v = np.asarray(m.vertices, float)
    uv = np.asarray(m.visual.uv, float)
    vn = np.asarray(m.vertex_normals, float)
    mat = m.visual.material
    return v[f], uv[f], vn[f], mat.baseColorTexture, mat.metallicRoughnessTexture, mat.normalTexture


def sample(img: Image.Image, uv: np.ndarray) -> np.ndarray:
    """The texture's colour (0..1) at UVs (v up)."""
    a = np.asarray(img.convert("RGB"), float) / 255
    h, w = a.shape[:2]
    x = np.clip((uv[..., 0] % 1.0) * (w - 1), 0, w - 1).astype(int)
    y = np.clip((1 - uv[..., 1] % 1.0) * (h - 1), 0, h - 1).astype(int)
    return a[y, x]


def find_glow(p: np.ndarray, col: np.ndarray, kind: str) -> dict | None:
    """The centre and radius of the bright round part of this colour."""
    pts, c = p.reshape(-1, 3), col.reshape(-1, 3)
    luma = c @ np.array([0.3, 0.59, 0.11])
    hit = (luma > 0.7) & (c[:, 0] > 0.75) & (c[:, 2] < c[:, 0] * 0.95)
    if hit.sum() < 6:
        return None
    q = pts[hit]
    mid = np.median(q, axis=0)
    d = np.linalg.norm(q - mid, axis=1)
    keep = d < max(np.median(d) * 2.5, 1e-3)
    centre = q[keep].mean(axis=0)
    radius = float(np.percentile(np.linalg.norm(q[keep] - centre, axis=1), 80))
    return {"kind": kind, "centre": [round(float(x), 4) for x in centre], "radius": round(max(radius, 0.15), 4)}


def save_maps(pid: str, base, mr, normal) -> dict[str, str]:
    """Roblox's maps from Meshy's, 1024 square; Metalness only if any metal."""
    MAPS.mkdir(parents=True, exist_ok=True)
    size = (MAP_SIZE, MAP_SIZE)
    out = {}

    def put(name: str, img: Image.Image) -> None:
        path = MAPS / f"Prop_{pid}_{name}.png"
        img.resize(size, Image.LANCZOS).save(path, optimize=True)
        out[name] = path.name

    put("Color", base.convert("RGB"))
    if normal is not None:
        put("Normal", normal.convert("RGB"))
    if mr is not None:
        a = np.asarray(mr.convert("RGB"))
        put("Roughness", Image.fromarray(a[..., 1]))
        if (a[..., 2] > 40).mean() > 0.002:
            put("Metalness", Image.fromarray(a[..., 2]))
    return out


def prepare(pid: str) -> tuple[np.ndarray, dict]:
    spec = SPEC[pid]
    p, uv, vn, base, mr, normal = load(pid)
    if "turn" in spec:
        r = turn_matrix(*spec["turn"])
        p, vn = p @ r.T, vn @ r.T
    lo, hi = p.reshape(-1, 3).min(0), p.reshape(-1, 3).max(0)
    if "height" in spec:
        k = spec["height"] / (hi[1] - lo[1])
    else:
        k = spec["length"] / (hi[0] - lo[0])
    foot = np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2])
    p = (p - foot) * k
    if "depth" in spec:
        sz = spec["depth"] / (k * (hi[2] - lo[2]))
        p = p * np.array([1.0, 1.0, sz])
        vn = vn * np.array([1.0, 1.0, 1.0 / sz])
    if "squat" in spec:
        p = p * np.array([1.0, spec["squat"], 1.0])
        vn = vn * np.array([1.0, 1.0 / spec["squat"], 1.0])
    col = sample(base, uv)
    tris = np.zeros(len(p), dtype=fbx.SMOOTH_RECORD)
    tris["p"] = p
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    n = np.cross(e1, e2)
    tris["n"] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    tris["vn"] = vn / np.maximum(np.linalg.norm(vn, axis=2, keepdims=True), 1e-12)
    tris["c"] = 1.0
    tris["uv"] = uv
    lo, hi = p.reshape(-1, 3).min(0), p.reshape(-1, 3).max(0)
    info = {
        "name": f"Prop_{pid}",
        "triangles": int(len(p)),
        "size": [round(float(x), 4) for x in hi - lo],
        "foot": {"min": [round(float(x), 4) for x in lo], "max": [round(float(x), 4) for x in hi]},
        "maps": save_maps(pid, base, mr, normal),
    }
    if spec.get("glow_at"):
        info["glow"] = dict(spec["glow_at"])
    elif spec.get("glow"):
        g = find_glow(p, col, spec["glow"])
        if g is None:
            print(f"  {pid}: found no {spec['glow']} to glow")
        else:
            info["glow"] = g
    # its outermost corners, for placing it turned (tools/plaza/build.py
    # stands a turned prop on its lowest point)
    pts = p.reshape(-1, 3)
    dirs = np.array([[x, y, z] for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)],
                    float)
    dirs = np.concatenate([dirs, np.random.default_rng(0).normal(size=(150, 3))])
    idx = np.unique(np.argmax(pts @ dirs.T, axis=0))
    info["hull"] = [[round(float(v), 3) for v in pts[i]] for i in idx]
    info["_colours"] = col  # for the sheet only
    return tris, info


def write_sheet(path: Path, props: list[tuple[str, np.ndarray, dict]]) -> None:
    """A review picture of every prop, each framed on its own: its corners in
    their texture's colour, from the front (+Z) and from the front-left,
    through tools/courtyard/preview.cjs, in a grid (a pair per cell)."""
    import skin

    cx, cy = skin.cell_origin(skin.START["white"])
    white = [(cx + skin.CELL / 2) / skin.SIZE, 1 - (cy + skin.CELL / 2) / skin.SIZE]
    rows, x = [], 0.0
    views = []
    tile = 360
    for pid, tris, info in props:
        size = np.array(info["size"])
        w = size[0]
        shift = np.array([x + w / 2, 0, 0])
        p = tris["p"] + shift
        c = info["_colours"]
        g = np.zeros((len(p), 3, 1))
        uv = np.tile(white, (len(p), 3, 1))
        rows.append(np.concatenate([p, tris["vn"], c, g, uv], axis=2).astype(np.float32))
        centre = shift + np.array([0.0, size[1] / 2, 0.0])
        reach = float(np.linalg.norm(size)) / 2
        for side, eye_dir in (("front", (0.0, 0.2, 1.0)), ("left", (-0.75, 0.45, 0.75))):
            d = np.array(eye_dir) / np.linalg.norm(eye_dir)
            eye = centre + d * reach / np.tan(np.radians(15)) * 1.05
            views.append({"file": f"{pid}_{side}.png", "eye": eye.tolist(), "look": centre.tolist(),
                          "fovy": 30.0, "w": tile, "h": tile, "far": 2000,
                          "fog": {"start": 5000, "density": 0.0},
                          "shadow": {"centre": centre.tolist(), "half": reach + 4}})
        x += w + 40.0
    work = path.parent / (path.stem + "_work")
    work.mkdir(parents=True, exist_ok=True)
    np.concatenate(rows).tofile(work / "scene.bin")
    job = {"data": "scene.bin", "atlas": str(skin.ATLAS), "lights": [], "views": views}
    (work / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(ROOT / "tools" / "courtyard" / "preview.cjs"), str(work / "job.json")],
                   check=True, stdout=subprocess.DEVNULL)
    from PIL import ImageDraw

    per_row = 4
    n = len(props)
    sheet = Image.new("RGB", (per_row * 2 * tile, -(-n // per_row) * tile), (40, 40, 40))
    draw = ImageDraw.Draw(sheet)
    for i, (pid, _, _) in enumerate(props):
        ox, oy = (i % per_row) * 2 * tile, (i // per_row) * tile
        for j, side in enumerate(("front", "left")):
            sheet.paste(Image.open(work / f"{pid}_{side}.png").convert("RGB"), (ox + j * tile, oy))
        draw.text((ox + 6, oy + 6), pid, fill=(255, 255, 0))
    sheet.save(path)
    print(f"wrote {path}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--only", nargs="*", help="these props only (review)")
    parser.add_argument("--sheet", type=Path, help="also write a review picture here")
    args = parser.parse_args()
    ids = args.only or list(SPEC)
    OUT.mkdir(parents=True, exist_ok=True)
    meshes, summary, done = [], [], []
    x = 0.0
    for pid in ids:
        tris, info = prepare(pid)
        w = info["size"][0]
        offset = np.array([x + w / 2, 0.0, 0.0])
        placed = tris.copy()
        placed["p"] = tris["p"] + offset
        pts = placed["p"].reshape(-1, 3)
        info["offset"] = [round(float(v), 4) for v in offset]
        info["min"] = [round(float(v), 4) for v in pts.min(0)]
        info["max"] = [round(float(v), 4) for v in pts.max(0)]
        meshes.append((info["name"], placed))
        done.append((pid, tris, info))
        entry = {k: v for k, v in info.items() if not k.startswith("_")}
        summary.append(entry)
        glow = f", glow {info['glow']['kind']} r {info['glow']['radius']}" if "glow" in info else ""
        print(f"{pid}: {info['triangles']} triangles, {np.round(info['size'], 2)} studs{glow}")
        x += w + GAP
    if not args.only:
        (OUT / "props.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
        (OUT / "props.json").write_text(json.dumps({"props": summary}, indent=1) + "\n")
        print(f"wrote {OUT / 'props.fbx'}: {len(meshes)} props, {sum(len(t) for _, t in meshes)} triangles")
    if args.sheet:
        write_sheet(args.sheet, done)


if __name__ == "__main__":
    main()
