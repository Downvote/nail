"""Writes the Meshy prompts for "16 slabs on a tray" batches into
tray_prompts.json: materials in catalogue order (Shared.Config's
MATERIAL_SPECS), 16 to a batch, each named with a plain colour word taken
from its game colour so the picture model knows what a made-up material
looks like.

Per batch: `image_prompt` (Nano Banana picture of the tray),
`model_texture_prompt` (image-to-3d texturing, at most 600 characters).
Existing batches are left as they are.

    python3 tools/slabs/tray_batches.py FIRST LAST [FILL ...]     e.g. 2 25
The last batch, if the catalogue runs out before it has 16, takes the FILL
material ids (say ones an earlier tray left out) in its empty places.

    python3 tools/slabs/tray_batches.py --ids FILE FIRST     e.g. --ids meshy_new.json 45
Batches FIRST on take the ids listed in FILE (a JSON list, in order), 16 to a
batch, instead of the catalogue: the materials past 1 in 3 billion that get a
Meshy slab (tools/add_materials4.py writes meshy_new.json).
"""

from __future__ import annotations

import colorsys
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PROMPTS = HERE / "tray_prompts.json"
SIZE = 16
ROWS = ("Back row", "Second row", "Third row", "Front row")
FAMILY = {"wood": "wood", "stone": "stone", "metal": "metal", "gem": "gem", "organic": "", "elemental": "", "cosmic": ""}


def materials() -> list[dict]:
    s = (ROOT / "src" / "shared" / "Config.luau").read_text()
    start = s.index("local MATERIAL_SPECS")
    body = s[start : s.index("\n}\n", start)]
    pat = re.compile(r'\bm\(\s*"([^"]+)",\s*"([^"]+)",\s*([0-9_.e]+),\s*"([^"]+)",\s*"(#[0-9A-Fa-f]{6})"', re.S)
    return [{"id": a, "name": b, "family": d, "hex": e} for a, b, c, d, e in pat.findall(body)]


def colour_word(hex_: str) -> str:
    r, g, b = (int(hex_[i : i + 2], 16) / 255 for i in (1, 3, 5))
    h, s, v = colorsys.rgb_to_hsv(r, g, b)
    h *= 360
    if s < 0.12 or v < 0.08:
        if v < 0.2:
            return "black"
        if v < 0.42:
            return "dark grey"
        if v < 0.7:
            return "grey"
        return "light grey" if v < 0.88 else "white"
    hues = [(15, "red"), (40, "orange"), (52, "amber"), (66, "yellow"), (95, "lime green"), (150, "green"),
            (185, "teal"), (205, "sky blue"), (250, "blue"), (275, "indigo"), (300, "purple"), (340, "pink"), (361, "red")]
    name = next(n for top, n in hues if h < top)
    if name in ("red", "orange", "amber") and v < 0.62 and s > 0.25:
        name = "reddish brown" if name == "red" else "brown"
    tone = []
    if v < 0.3:
        tone.append("very dark")
    elif v < 0.5:
        tone.append("dark")
    elif v > 0.8 and s < 0.3:
        if name in ("orange", "amber", "yellow"):
            return "cream"
        tone.append("pale")
    if s < 0.3:
        tone.append("greyish")
    tone = " ".join(tone) + " " if tone else ""
    return tone + name


def label(m: dict) -> str:
    fam = FAMILY.get(m["family"], "")
    return f"{m['name']} ({colour_word(m['hex'])}{' ' + fam if fam else ''})"


def image_prompt(batch: list[dict]) -> str:
    rows = "; ".join(f"{ROWS[r]}: " + ", ".join(label(m) for m in batch[r * 4 : r * 4 + 4]) for r in range(4))
    return (
        "One flat wooden tray seen from above at a three-quarter angle, the whole tray in view on a plain grey "
        "background, holding 16 slabs in an even 4 by 4 grid with clear gaps between them. Every slab is exactly the "
        "same width, depth and height: a solid thick rectangular block about twice as wide as it is deep, flat top, "
        "slightly worn edges. Each slab's material shows only in its colour and surface, never as loose objects. "
        f"{rows}. Stylized hand-painted game art, soft even light, no glowing cracks or streaks."
    )


def texture_prompt(batch: list[dict]) -> str:
    names = ["back row", "next", "next", "front"]
    rows = "; ".join(names[r] + " " + ", ".join(m["name"] for m in batch[r * 4 : r * 4 + 4]) for r in range(4))
    text = (
        "Hand-painted game textures, colours as in the picture. Wooden tray holding 16 equal slabs, each one "
        f"material: {rows}. Worn edges, no glowing cracks."
    )
    return text[:600]


def from_ids(path: str, first: int) -> None:
    by_id = {m["id"]: m for m in materials()}
    file = Path(path) if Path(path).is_absolute() else HERE / path
    ids = json.loads(file.read_text())
    assert len(ids) % SIZE == 0, f"{len(ids)} ids: not whole trays"
    data = json.loads(PROMPTS.read_text()) if PROMPTS.exists() else {}
    for k in range(len(ids) // SIZE):
        key = f"batch{first + k}"
        batch = [by_id[x] for x in ids[k * SIZE : (k + 1) * SIZE]]
        if key in data:
            assert data[key]["materials"] == [m["id"] for m in batch], f"{key} holds other materials"
            continue
        data[key] = {
            "materials": [m["id"] for m in batch],
            "image_prompt": image_prompt(batch),
            "model_texture_prompt": texture_prompt(batch),
        }
    PROMPTS.write_text(json.dumps(data, indent=1) + "\n")


def main() -> None:
    if sys.argv[1] == "--ids":
        from_ids(sys.argv[2], int(sys.argv[3]))
        return
    first, last = int(sys.argv[1]), int(sys.argv[2])
    mats = materials()
    by_id = {m["id"]: m for m in mats}
    fill = [by_id[x] for x in sys.argv[3:]]
    data = json.loads(PROMPTS.read_text()) if PROMPTS.exists() else {}
    for n in range(first, last + 1):
        key = f"batch{n}"
        if key in data:
            continue
        batch = mats[(n - 1) * SIZE : n * SIZE]
        if 0 < len(batch) < SIZE and len(batch) + len(fill) >= SIZE:
            batch = batch + fill[: SIZE - len(batch)]
        if len(batch) < SIZE:
            break
        data[key] = {
            "materials": [m["id"] for m in batch],
            "image_prompt": image_prompt(batch),
            "model_texture_prompt": texture_prompt(batch),
        }
    PROMPTS.write_text(json.dumps(data, indent=1) + "\n")


if __name__ == "__main__":
    main()
