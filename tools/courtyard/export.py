#!/usr/bin/env python3
"""Export the courtyard (build.py) as a binary FBX for Roblox's importer.

Each part of the scene (Smithy, HallRoof, Lamps...) is cut into meshes of
at most fbx.MAX_TRIANGLES, along its longest side so each mesh covers one
stretch of it (Roblox culls a MeshPart by its box). Every mesh becomes one
FBX model, which Roblox imports as a MeshPart named after it: the part's
name, numbered when it takes more than one mesh.

Positions are in studs from the bench's origin, which sits build.NAIL
below the nail point. Every corner has its UV on the texture atlas
(skin.py), which the game puts on every solid mesh, and a grey vertex
colour that darkens the texture where the corner is shaded. A glowing
part's corners only keep their brightness (build.finish): the game makes
it Neon and gives it its colour.

It also writes <out>.json, which upload.py turns into
src/shared/CourtyardAsset.luau: the nail point, for each mesh its name,
triangle count, bounds, kind (Solid or Glow) and glow colour, and the
scene's lights.

    python3 tools/courtyard/export.py /tmp/courtyard.fbx

Needs numpy.
"""

from __future__ import annotations

import json
import sys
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


def export(out: Path) -> None:
    scene = build.courtyard()
    meshes: list[tuple[str, np.ndarray]] = []
    summary = []
    for part in scene.parts.values():
        if not len(part):
            continue
        p, c = part.arrays()
        p, c = build.finish(p, c, part.kind)
        for name, tris in chunks(part, p, c):
            corners = tris["p"].reshape(-1, 3).astype(np.float64)
            lo, hi = corners.min(axis=0), corners.max(axis=0)
            entry = {"name": name, "triangles": len(tris), "kind": part.kind,
                     "min": [float(x) for x in lo], "max": [float(x) for x in hi]}
            if part.kind == "Glow":
                entry["glow"] = hex_colour(part.glow)
            meshes.append((name, tris))
            summary.append(entry)
            print(f"{name}: {len(tris)} triangles, {np.round(hi - lo, 2)} studs")
    lights = [{"kind": light["kind"], "position": [float(x) for x in light["pos"]],
               "color": hex_colour(light["color"]), "brightness": float(light["brightness"]),
               "range": float(light["range"])} for light in scene.lights]
    out.write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    info = {"nail": [float(x) for x in build.NAIL], "meshes": summary, "lights": lights}
    out.with_suffix(".json").write_text(json.dumps(info, indent=1) + "\n")
    total = sum(len(t) for _, t in meshes)
    print(f"wrote {out}: {len(meshes)} meshes, {total} triangles, {len(lights)} lights, "
          f"{out.stat().st_size / 1e6:.2f} MB")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: export.py <out.fbx>")
    export(Path(sys.argv[1]))


if __name__ == "__main__":
    main()
