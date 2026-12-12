#!/usr/bin/env python3
"""Cut every slab named in spec.py out of the reference sheets.

    python3 tools/slabs/cells.py --refs <folder with the sheets>

Each slab is saved whole (bevels and all, on the sheet's dark ground) as
tools/slabs/cells/<sheet><x>_<y>.png, which is all make_slabs.py reads, so
the sheets themselves needn't live in the repo. Writes cells/index.json
(the box each was cut from) and, with --check, a sheet of every cell with
its face's flat outlined.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

from spec import FACE, SHEETS, SPEC

HERE = Path(__file__).resolve().parent
CELLS = HERE / "cells"


def detect(image: np.ndarray) -> list[tuple[int, int, int, int]]:
    """The boxes of the slabs on a sheet: bright or saturated blobs of a
    slab's size on the dark ground."""
    lum = image.mean(axis=2)
    sat = image.max(axis=2) - image.min(axis=2)
    mask = ndimage.binary_opening((lum > 70) | (sat > 60), iterations=2)
    labels, _ = ndimage.label(mask)
    boxes = []
    for sl in ndimage.find_objects(labels):
        y0, y1, x0, x1 = sl[0].start, sl[0].stop, sl[1].start, sl[1].stop
        if 70 < x1 - x0 < 200 and 80 < y1 - y0 < 220:
            boxes.append((x0, y0, x1, y1))
    return boxes


def sources() -> list[tuple[str, int, int]]:
    out = []
    for entry in SPEC.values():
        out.append(entry["src"])
        out += entry.get("extra", [])
        out += [m[0] for m in entry.get("motifs", [])]
    return sorted(set(out))


def key(src: tuple[str, int, int]) -> str:
    return f"{src[0]}{src[1]}_{src[2]}"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--refs", required=True, help="folder holding the sheets")
    ap.add_argument("--check", help="write a contact sheet here")
    args = ap.parse_args()
    CELLS.mkdir(exist_ok=True)
    sheets = {}
    found = {}
    for name, file in SHEETS.items():
        img = Image.open(Path(args.refs) / file).convert("RGB")
        sheets[name] = img
        found[name] = detect(np.asarray(img).astype(np.float32))
    index = {}
    for src in sources():
        sheet, x, y = src
        best = min(found[sheet], key=lambda b: (b[0] - x) ** 2 + (b[1] - y) ** 2)
        if abs(best[0] - x) > 40 or abs(best[1] - y) > 40:
            raise SystemExit(f"no slab near {src} (nearest {best})")
        pad = 4
        box = (best[0] - pad, best[1] - pad, best[2] + pad, best[3] + pad)
        sheets[sheet].crop(box).save(CELLS / f"{key(src)}.png")
        index[key(src)] = {"sheet": sheet, "box": list(box), "pad": pad}
    (CELLS / "index.json").write_text(json.dumps(index, indent=1, sort_keys=True) + "\n")
    print(f"{len(index)} cells")
    if args.check:
        size = 200
        keys = sorted(index)
        cols = 10
        rows = (len(keys) + cols - 1) // cols
        out = Image.new("RGB", (cols * size, rows * (size + 16)), (16, 16, 16))
        draw = ImageDraw.Draw(out)
        for i, k in enumerate(keys):
            cell = Image.open(CELLS / f"{k}.png").convert("RGB")
            w, h = cell.size
            f = FACE[index[k]["sheet"]]
            d = ImageDraw.Draw(cell)
            d.rectangle((f[0] * w, f[1] * h, f[2] * w, f[3] * h), outline=(0, 255, 0))
            cell.thumbnail((size, size))
            x, y = (i % cols) * size, (i // cols) * (size + 16)
            out.paste(cell, (x, y))
            draw.text((x + 2, y + size + 2), k, fill=(255, 255, 0))
        out.save(args.check)


if __name__ == "__main__":
    main()
