#!/usr/bin/env python3
"""The bench's stone slab texture (BenchStone), in the colours of the
courtyard's own flagstones so the slab under the block matches the floor
round it.

The painted plain stone face (assets/textures/StoneFace.png: seamless,
crisp) moved to the colours of the inside of the atlas's first "flag" cell
(tools/courtyard/skin.py: the flagstone face without its bevelled rim and
grout): each Lab channel's mean and spread matched to the flagstone's.
Writes assets/textures/BenchStone.png and its entry in
assets/textures/textures.json; upload it with tools/textures/upload.py.

    python3 tools/courtyard/bench_stone.py
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ATLAS = HERE / "atlas.png"
OUT = ROOT / "assets" / "textures"
NAME = "BenchStone"
CELL, GRID = 128, 8
FLAG = 12  # the first "flag" cell (skin.CELLS: stone x3, stone_lt x3, stone_dk x3, stone_pk, brick_dk, mortar)
INSIDE = 22  # px of rim and grout left off each side of the cell
FACE = OUT / "StoneFace.png"


def lab(rgb: np.ndarray) -> np.ndarray:
    return cv2.cvtColor(rgb.astype(np.float32) / 255, cv2.COLOR_RGB2LAB)


def main() -> None:
    atlas = Image.open(ATLAS).convert("RGB")
    r, c = divmod(FLAG, GRID)
    cell = atlas.crop((c * CELL + INSIDE, r * CELL + INSIDE, (c + 1) * CELL - INSIDE, (r + 1) * CELL - INSIDE))
    want = lab(np.asarray(cell)).reshape(-1, 3)
    face = np.asarray(Image.open(FACE).convert("RGB"))
    have = lab(face)
    flat = have.reshape(-1, 3)
    mean, spread = flat.mean(0), flat.std(0)
    # the flagstone's colour; its lightness spread, but no less than the
    # face's own (so the face's cracks and pits still read)
    target = np.maximum(want.std(0), spread * np.array([0.8, 1.0, 1.0]))
    moved = (have - mean) / np.maximum(spread, 1e-6) * target + want.mean(0)
    out = cv2.cvtColor(moved.astype(np.float32), cv2.COLOR_LAB2RGB)
    out = np.clip(out * 255, 0, 255).round().astype(np.uint8)
    Image.fromarray(out).save(OUT / f"{NAME}.png")
    manifest = OUT / "textures.json"
    items = json.loads(manifest.read_text())
    entry = {
        "name": NAME,
        "file": f"{NAME}.png",
        "kind": "surface",
        "baseMaterial": "Slate",
        "studsPerTile": 4,
        "pattern": "Organic",
        "description": "The plain stone face (StoneFace) in the courtyard flagstones' pinkish colours: the stone slab the bench block lies on.",
        "source": "StoneFace.png recoloured to tools/courtyard/atlas.png's flag cell",
    }
    items = [t for t in items if t["name"] != NAME] + [entry]
    manifest.write_text(json.dumps(items, indent=2) + "\n")
    print("wrote", (OUT / f"{NAME}.png").relative_to(ROOT), "mean", out.reshape(-1, 3).mean(0).round(1))


if __name__ == "__main__":
    main()
