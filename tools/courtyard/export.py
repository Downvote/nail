#!/usr/bin/env python3
"""Export the courtyard (build.py) as a binary FBX for Roblox's importer.

Each part of the scene (Smithy, HallRoof, Lamps...) is cut into meshes of
at most fbx.MAX_TRIANGLES, along its longest side so each mesh covers one
stretch of it (Roblox culls a MeshPart by its box). Every mesh becomes one
FBX model, which Roblox imports as a MeshPart named after it: the part's
name, numbered when it takes more than one mesh.

Positions are in studs from the bench's origin, which sits build.NAIL
below the nail point. Every corner has its UV on the texture atlas
(skin.py), which the game puts on every solid mesh, and a vertex colour
that the texture is multiplied by. With --baked, that is the light bake.py
baked from the painted reference (its baked.npy, with the exposure in
lighting.json, which the game puts back); without, a plain grey that
darkens the texture where the corner is shaded, for a quick look. A
glowing part's corners only keep their brightness (build.finish): the game
makes it Neon and gives it its colour.

It also writes <out>.json, which upload.py turns into
src/shared/CourtyardAsset.luau: the nail point, for each mesh its name,
triangle count, bounds, kind (Solid or Glow) and glow colour, and the
light baked into it (upload.py only uploads a baked courtyard).

    python3 tools/courtyard/export.py /tmp/courtyard.fbx --baked WORKDIR/baked.npy

Needs numpy.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np

import build
import fbx
from kit import Part, normals


def chunks(part: Part, p: np.ndarray, c: np.ndarray) -> list[tuple[str, np.ndarray]]:
    """The part's triangles as fbx.RECORDs, in runs of at most
    fbx.MAX_TRIANGLES ordered along the part's longest side."""
    tris = np.zeros(len(p), dtype=fbx.RECORD)
    tris["p"], tris["c"], tris["n"], tris["uv"] = p, c, normals(p), part.uvs()
    centre = p.mean(axis=1)
    axis = int(np.argmax(centre.max(axis=0) - centre.min(axis=0)))
    tris = tris[np.argsort(centre[:, axis], kind="stable")]
    count = -(-len(tris) // fbx.MAX_TRIANGLES)
    runs = np.array_split(tris, count)
    if count == 1:
        return [(part.name, runs[0])]
    return [(f"{part.name}{k + 1}", run) for k, run in enumerate(runs)]


def hex_colour(c) -> str:
    return "#" + "".join(f"{round(float(x) * 255):02x}" for x in np.clip(c, 0, 1))


HERE = Path(__file__).resolve().parent


def baked_light(scene, path: Path) -> tuple[np.ndarray, dict]:
    """bake.py's corner colours (T, 3, 3), in the order bake.Geometry lays
    the scene's triangles out (its parts in order, empty ones skipped), and
    the light they were baked with; refused if the scene has changed since."""
    import bake

    corners = np.load(path)
    lighting = json.loads((HERE / "lighting.json").read_text())
    geo = bake.Geometry(scene)
    if lighting.get("geometry") != geo.digest() or corners.shape != geo.p.shape:
        raise SystemExit(f"{path} was baked for another courtyard: run bake.py again")
    return corners, {"exposure": lighting["exposure"]}


def export(out: Path, baked: Path | None) -> None:
    scene = build.courtyard()
    corners, light = baked_light(scene, baked) if baked else (None, None)
    meshes: list[tuple[str, np.ndarray]] = []
    summary = []
    at = 0
    for part in scene.parts.values():
        if not len(part):
            continue
        p, c = part.arrays()
        if corners is not None:
            c = corners[at:at + len(p)]
            at += len(p)
        else:
            p, c = build.finish(p, c, part.kind)
        for name, tris in chunks(part, p, c):
            points = tris["p"].reshape(-1, 3).astype(np.float64)
            lo, hi = points.min(axis=0), points.max(axis=0)
            entry = {"name": name, "triangles": len(tris), "kind": part.kind,
                     "min": [float(x) for x in lo], "max": [float(x) for x in hi]}
            if part.kind == "Glow":
                entry["glow"] = hex_colour(part.glow)
            meshes.append((name, tris))
            summary.append(entry)
            print(f"{name}: {len(tris)} triangles, {np.round(hi - lo, 2)} studs")
    out.write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    info = {"nail": [float(x) for x in build.NAIL], "meshes": summary, "light": light,
            "lights": scene.lights}
    out.with_suffix(".json").write_text(json.dumps(info, indent=1) + "\n")
    total = sum(len(t) for _, t in meshes)
    print(f"wrote {out}: {len(meshes)} meshes, {total} triangles, "
          f"{'baked light' if light else 'plain shading'}, {out.stat().st_size / 1e6:.2f} MB")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("out", type=Path)
    parser.add_argument("--baked", type=Path, help="bake.py's baked.npy")
    args = parser.parse_args()
    export(args.out, args.baked)


if __name__ == "__main__":
    main()
