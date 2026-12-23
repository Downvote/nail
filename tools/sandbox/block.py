"""The sandbox's blocks as meshes (request: "For in world cubes, you can
make them simple 6 face cubes"): plain boxes, two triangles a face, with a
face's texture running to its edges so blocks side by side join up.

A sheet of tiles (tools/sandbox/tiles.py) holds SIDE x SIDE materials, so
each shape is made once for each place on a sheet:

    Cube_NN    a whole block
    Half_NN    its lower half
    Stairs_NN  the lower half and the back half above it (the front, -Z, is
               the low step)
    Bar_NN     a post a quarter as wide, for fences and ladders

Every face is painted by where it is in its cell: across a wall the
texture's right is the right as you face it and its up is up; on tops its
up is -Z. All are exported as one FBX, set apart so the server can tell how
the importer turned them (Server.Util.ImportFit).

    python3 tools/sandbox/block.py    # tools/sandbox/out/blocks.fbx and blocks.json
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE.parent / "courtyard"), str(HERE)]
import fbx  # noqa: E402
from tiles import CELL, GUTTER, SHEET, SIDE  # noqa: E402

S = 4.0  # studs across a cell
H = S / 2
X, Y, Z = np.eye(3)
# outward normal: (image right, image down) as seen from outside
FACES = [
    (X, -Z, -Y),
    (-X, Z, -Y),
    (Y, X, Z),
    (-Y, X, -Z),
    (Z, X, -Y),
    (-Z, -X, -Y),
]


def quads(box, skip=()):
    """A box's faces as (normal, right, down, corners)."""
    lo, hi = np.array(box[0], float), np.array(box[1], float)
    mid, half = (lo + hi) / 2, (hi - lo) / 2
    for i, (n, r, d) in enumerate(FACES):
        if i in skip:
            continue
        c = mid + n * half
        a, b = r * half, d * half
        yield n, r, d, [c - a - b, c - a + b, c + a + b, c + a - b]


def shape(kind: str):
    if kind == "Cube":
        yield from quads(((-H, -H, -H), (H, H, H)))
    elif kind == "Half":
        yield from quads(((-H, -H, -H), (H, 0, H)))
    elif kind == "Stairs":
        # the lower half, its top only in front; the upper half behind it
        yield from quads(((-H, -H, -H), (H, 0, H)), skip=(2,))
        yield Y, X, Z, [np.array(p, float) for p in ((-H, 0, -H), (-H, 0, 0), (H, 0, 0), (H, 0, -H))]
        yield from quads(((-H, 0, 0), (H, H, H)), skip=(3,))
    else:  # Bar: the tile's middle quarter, all the way up
        yield from quads(((-H / 4, -H, -H / 4), (H / 4, H, H / 4)))


def records(kind: str, place: int, at: np.ndarray) -> np.ndarray:
    x0, y0 = (place % SIDE) * CELL + GUTTER, (place // SIDE) * CELL + GUTTER
    size = CELL - 2 * GUTTER
    out = []
    for n, r, d, corners in shape(kind):
        uv = [((p @ r + H) / S, (p @ d + H) / S) for p in corners]
        uv = [((x0 + u * size) / SHEET, 1 - (y0 + v * size) / SHEET) for u, v in uv]
        for tri in ((0, 1, 2), (0, 2, 3)):
            p = np.array([corners[i] for i in tri])
            t = np.array([uv[i] for i in tri])
            if np.cross(p[1] - p[0], p[2] - p[0]) @ n < 0:
                p, t = p[::-1], t[::-1]
            out.append((p + at, n, t))
    rec = np.zeros(len(out), fbx.RECORD)
    rec["c"] = 1.0
    for i, (p, n, t) in enumerate(out):
        rec["p"][i], rec["n"][i], rec["uv"][i] = p, n, t
    return rec


def main() -> None:
    meshes, parts = [], []
    for k, kind in enumerate(("Cube", "Half", "Stairs", "Bar")):
        for place in range(SIDE * SIDE):
            name = f"{kind}_{place + 1:02d}"
            at = np.array([place % SIDE * 7.0, k * 9.0, place // SIDE * 11.0])
            rec = records(kind, place, at)
            lo, hi = rec["p"].reshape(-1, 3).min(0), rec["p"].reshape(-1, 3).max(0)
            meshes.append((name, rec))
            parts.append({"name": name, "min": lo.round(4).tolist(), "max": hi.round(4).tolist(),
                          "offset": ((lo + hi) / 2 - at).round(4).tolist(), "triangles": len(rec)})
    out = HERE / "out"
    out.mkdir(exist_ok=True)
    (out / "blocks.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    (out / "blocks.json").write_text(json.dumps({"parts": parts}, indent=1) + "\n")
    print(f"{len(parts)} meshes, {[p['triangles'] for p in parts[::16]]} triangles each kind")


if __name__ == "__main__":
    main()
