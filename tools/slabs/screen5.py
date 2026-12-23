#!/usr/bin/env python3
"""Moderation screen for the 700 materials past 1 in 100 billion
(tools/add_materials5.py): every look's top, slab, cube and hammer-part
colour map is measured for skin-like colour, and contact sheets of all of
them, riskiest first, are written to look through by eye before anything is
uploaded.

    python3 tools/slabs/screen5.py <out dir> [--plan=new6.json]

(--plan: another plan file in tools/slabs, e.g. new6.json for the 245
past 1 in 100 trillion; new5.json by default.)

Request: "make it up to 1 in 100 trillion, make sure not to get any
materials that might get me restricted again". Roblox flagged one slab image
for "Sexual Content" (docs/expansion.md, "A slab image flagged by Roblox").

The score (share of pixels in a YCbCr skin band, the highest of the four
maps) only orders the sheets; it flags plenty of plain brown wood and
bronze. Every tile is meant to be looked at. In <out dir>:
  order.json        [score, material, base] for each, riskiest first
  sheet_NN.png      24 a sheet: the top large, the cube and hammer part small
It also prints any material missing one of its four maps.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SHAPE = ROOT / "assets" / "maps" / "meshy_slabs_shape"
MAPS = ROOT / "assets" / "maps"
PLAN = ROOT / "tools" / "slabs" / "new5.json"
DERIVED = ROOT / "tools" / "slabs" / "derived.json"


def cap(m: str) -> str:
    return m[0].upper() + m[1:]


def load(path: Path, inner: list[int] | None = None) -> Image.Image | None:
    try:
        im = Image.open(path).convert("RGB")
    except (FileNotFoundError, OSError):  # missing, or still being written
        return None
    if inner:
        im = im.crop(tuple(inner))
    return im


def skin(im: Image.Image) -> float:
    a = np.asarray(im.convert("YCbCr")).reshape(-1, 3).astype(int)
    y, cb, cr = a[:, 0], a[:, 1], a[:, 2]
    return float(((cr > 135) & (cr < 180) & (cb > 85) & (cb < 135) & (y > 80)).mean())


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        sys.exit(__doc__)
    planfile = next((ROOT / "tools" / "slabs" / a.split("=", 1)[1] for a in sys.argv if a.startswith("--plan=")), PLAN)
    out = Path(args[0])
    out.mkdir(parents=True, exist_ok=True)
    fits = json.loads((SHAPE / "fit.json").read_text())
    plan = json.loads(planfile.read_text())
    derived = json.loads(DERIVED.read_text())

    rows = []
    missing = []
    for r in plan:
        m = r["id"]
        ims = {
            "top": load(SHAPE / "clean" / f"Slab{cap(m)}_Color.png", fits.get(m, {}).get("inner")),
            "slab": load(MAPS / "slabs" / f"Slab{cap(m)}_Color.png"),
            "cube": load(MAPS / "cubes" / f"Cube{cap(m)}_Color.png"),
            "part": load(MAPS / "parts" / f"Part{cap(m)}_Color.png"),
        }
        gone = [k for k, v in ims.items() if v is None]
        if gone:
            missing.append((m, gone))
        score = max((skin(v) for v in ims.values() if v is not None), default=0.0)
        rows.append((score, m, str(derived.get(m, "?")), ims))
    rows.sort(key=lambda r: -r[0])
    (out / "order.json").write_text(json.dumps([[round(r[0], 4), r[1], r[2]] for r in rows], indent=0))
    print("missing:", len(missing), missing[:5])
    print("skin > 0.10:", sum(r[0] > 0.10 for r in rows), " > 0.25:", sum(r[0] > 0.25 for r in rows))

    # one tile per material: the top big, then the cube and hammer part small
    T, S, C, R = 260, 128, 4, 6
    W, H = T + S + 8, T + 18
    for s in range(0, len(rows), C * R):
        sheet = Image.new("RGB", (W * C, H * R), (20, 20, 20))
        d = ImageDraw.Draw(sheet)
        for k, (sc, m, base, ims) in enumerate(rows[s : s + C * R]):
            x, y = (k % C) * W, (k // C) * H
            if ims["top"] is not None:
                t = ims["top"].copy()
                t.thumbnail((T - 4, T - 4))
                sheet.paste(t, (x + 2, y + 2))
            for j, key in enumerate(("cube", "part")):
                if ims[key] is not None:
                    t = ims[key].copy()
                    t.thumbnail((S - 4, S - 4))
                    sheet.paste(t, (x + T + 2, y + 2 + j * S))
            d.text((x + 3, y + T + 2), f"{s + k} {m} <{base} {sc:.2f}", fill=(235, 235, 235))
        sheet.save(out / f"sheet_{s // (C * R):02d}.png")
    print(len(rows), "materials;", (len(rows) + C * R - 1) // (C * R), "sheets")


if __name__ == "__main__":
    main()
