#!/usr/bin/env python3
"""Materials whose paint came out the wrong colour, moved onto their own
(request: "some materials are off color, like sandstone. try to recolor
those").

    python3 tools/slabs/offcolour.py            # recolour the ones not done yet
    python3 tools/slabs/offcolour.py --measure  # list every material's distance
    python3 tools/slabs/offcolour.py --again    # after meshy_fit.py --shape

Most Meshy slabs came out near their material's colour (Config.MATERIALS'
colour), a little darker and less colourful than it. Some did not: sandstone
grey, obsidian light grey, gold and dune stone orange, cursed stone bright
orange, firmament shard brown planks... OFF lists those, picked by eye from
contact sheets of the ones furthest from their colour (in Lab: a grey paint
for a coloured material, another hue, a far lighter or darker paint).

Each is moved (recolour.move: lightness about the new colour, its contrast
kept; hue turned, or a grey paint's shifts moved onto it) from its top's
median colour onto its material's colour as the slabs that came out right
sit from theirs: LIGHTER (Lab L) darker, though not below DARKEST, and
CHROMA as colourful. The same
move is made on every colour map painted from that top, so they stay one
paint: the slab's (assets/maps/slabs), its top (slabs/tops), its cube
(assets/maps/cubes), its hammer's own (assets/maps/parts), and the Meshy
slab's fitted maps meshy_looks.py makes those from
(meshy_fit.OUT_SHAPE, where they are on this machine), so meshy_looks.py
keeps the colour. A refit (meshy_fit.py --shape) paints those two afresh
from the Meshy model, unmoved: --again makes each stored move on them once
more, leaving any already moved (its median nearer where the move ends
than where it starts), and meshy_looks.py and cubepaint.py then make the
rest from them. Alpha is kept. Normal, roughness and metalness maps are left
as they are.

What was moved, and how, is kept in offcolour.json; a material in it is
not moved again. Then tone.py re-measures the bench tones and upload.py
sends the changed maps.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent / "maps"))
from paint import hexc  # noqa: E402
from recolour import median_lab, move  # noqa: E402
from style import to_lab  # noqa: E402

CONFIG = ROOT / "src" / "shared" / "Config.luau"
SLABS = ROOT / "assets" / "maps" / "slabs"
LEDGER = HERE / "offcolour.json"
SHAPE = ROOT / "assets" / "maps" / "meshy_slabs_shape"

# The slabs that came out right (within 15 of their colour in a and b) sit
# about this far from it: darker by LIGHTER in L, CHROMA as colourful.
LIGHTER = -7.0
CHROMA = 0.9
# ...but never darker than this, so a near-black material (obsidian,
# abyssal core, cursed stone) keeps its detail and sits with the other
# near-black slabs (black hole, void wood) rather than below them: at 15
# they measured near black on the bench (Tone.spec: 90th percentile under
# 0.05)
DARKEST = 22.0

OFF = [
    # grey or nearly so, for a coloured material
    "sandstone", "fulgurite", "chimeraplate", "fireopal", "solarite", "strawberrymoon",
    "abyssalcore", "heartwood", "comaice", "tardigrade", "celestite", "thresholdstone",
    "cherubquartz", "trumpetbrass", "elysiumdust", "halogold", "wyrmpearl", "ghostjelly",
    "pixieglass", "psalmopal", "infinitum", "firstwind", "moonmothwing", "evermoreash",
    "fossil", "seaglass",
    # another hue altogether
    "cursedstone", "oraclestone", "firmamentshard", "orrerybrass", "signalquartz",
    "afterglow", "fountainberyl", "rosemoon", "ambrosiacomb", "rainbowspan", "blossomwood",
    "seraphsteel", "holycrystal", "memorywood", "rosequartz", "heraldconch",
    "fateweaversilk", "purpleheart",
    # orange for a gold, tan, cream or peach material
    "gold", "firstgold", "dunestone", "hourglasssand", "sanctumstone", "censerbrass",
    "haloash", "genesis", "oasispalm", "timelessnautilus", "candlestone",
    "ghostowlplume", "glorycloud", "fur", "vinewood",
    # far too light or too dark
    "obsidian", "meteormangrove", "fourfoldtimber", "paradoxpine", "entropyash",
]


def colours() -> dict[str, str]:
    """Every material's colour (Config.MATERIALS), by id."""
    pat = re.compile(r'm\(\s*"([^"]+)",\s*"[^"]+",\s*[\d_.e]+,\s*"\w+",\s*"(#[0-9A-Fa-f]{6})"')
    return dict(pat.findall(CONFIG.read_text()))


def stem(name: str) -> str:
    return name[0].upper() + name[1:]


def read(path: Path) -> tuple[np.ndarray, np.ndarray | None]:
    im = Image.open(path)
    alpha = np.asarray(im.getchannel("A")) if im.mode in ("RGBA", "LA") else None
    return np.asarray(im.convert("RGB"), dtype=np.float64) / 255.0, alpha


def write(path: Path, rgb: np.ndarray, alpha: np.ndarray | None) -> None:
    out = np.clip(np.round(rgb * 255.0), 0, 255).astype(np.uint8)
    if alpha is not None:
        Image.fromarray(np.dstack([out, alpha]), "RGBA").save(path)
    else:
        Image.fromarray(out, "RGB").save(path)


def top_path(name: str) -> Path:
    top = SLABS / "tops" / f"Slab{stem(name)}_Color.png"
    return top if top.exists() else SLABS / f"Slab{stem(name)}_Color.png"


def base_of(name: str) -> np.ndarray:
    """The median Lab colour of the material's top."""
    rgb, _ = read(top_path(name))
    step = max(1, max(rgb.shape[:2]) // 256)
    return median_lab(rgb[::step, ::step])


def target(color: str) -> np.ndarray:
    """Where a slab painted right sits from its material's colour."""
    L, a, b = to_lab(hexc(color).reshape(1, 1, 3)).reshape(3)
    return np.array([float(np.clip(L + LIGHTER, DARKEST, 96.0)), a * CHROMA, b * CHROMA])


def maps(name: str) -> list[Path]:
    """Every colour map painted from the material's top."""
    s = stem(name)
    found = [
        SLABS / f"Slab{s}_Color.png",
        SLABS / "tops" / f"Slab{s}_Color.png",
        ROOT / "assets" / "maps" / "cubes" / f"Cube{s}_Color.png",
        ROOT / "assets" / "maps" / "parts" / f"Part{s}_Color.png",
        SHAPE / f"Slab{s}_Color.png",
        SHAPE / "clean" / f"Slab{s}_Color.png",
    ]
    return [p for p in found if p.exists()]


def measure() -> None:
    cols = colours()
    rows = []
    for name, color in cols.items():
        if not top_path(name).exists():
            continue
        L, a, b = base_of(name)
        Lt, at, bt = to_lab(hexc(color).reshape(1, 1, 3)).reshape(3)
        rows.append((float(np.hypot(a - at, b - bt)), name, round(L - Lt, 1)))
    for dab, name, dL in sorted(rows, reverse=True):
        print(f"{name:24s} ab {dab:5.1f}  L {dL:+6.1f}{'  (done)' if name in ledger() else ''}")


def ledger() -> dict:
    return json.loads(LEDGER.read_text()) if LEDGER.exists() else {}


def again() -> None:
    """Each stored move once more on the Meshy slab's fitted maps, after a
    refit painted them afresh. A move whose end target() now puts elsewhere
    (DARKEST raised) is stored with its new end: refit that material first,
    so its fitted maps are unmoved."""
    moved = 0
    done = ledger()
    for name, entry in sorted(done.items()):
        now_to = [round(float(v), 2) for v in target(entry["color"])]
        if now_to != entry["to"]:
            print(f"{name}: L {entry['to'][0]:.0f} -> {now_to[0]:.0f}")
            entry["to"] = now_to
        base, want = np.array(entry["from"]), np.array(entry["to"])
        s = stem(name)
        for path in (SHAPE / f"Slab{s}_Color.png", SHAPE / "clean" / f"Slab{s}_Color.png"):
            if not path.exists():
                continue
            rgb, alpha = read(path)
            step = max(1, max(rgb.shape[:2]) // 256)
            now = median_lab(rgb[::step, ::step])
            if np.linalg.norm(now - want) < np.linalg.norm(now - base):
                continue
            write(path, move(rgb, base, want), alpha)
            moved += 1
    LEDGER.write_text(json.dumps(done, indent=1, sort_keys=True) + "\n")
    print(f"{moved} fitted maps moved again")


def main() -> None:
    if "--measure" in sys.argv:
        measure()
        return
    if "--again" in sys.argv:
        again()
        return
    cols = colours()
    done = ledger()
    for name in OFF:
        assert name in cols, f"{name}: not a material"
        if name in done:
            continue
        base = base_of(name)
        want = target(cols[name])
        paths = maps(name)
        for path in paths:
            rgb, alpha = read(path)
            write(path, move(rgb, base, want), alpha)
        done[name] = {
            "color": cols[name],
            "from": [round(float(v), 2) for v in base],
            "to": [round(float(v), 2) for v in want],
            "maps": [str(p.relative_to(ROOT)) for p in paths if SHAPE not in p.parents],
        }
        LEDGER.write_text(json.dumps(done, indent=1, sort_keys=True) + "\n")
        print(f"{name}: {len(paths)} maps, L {base[0]:.0f} -> {want[0]:.0f}")


if __name__ == "__main__":
    main()
