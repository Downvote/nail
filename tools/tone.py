"""How bright each bench look's colour map is, for src/shared/LookTone.luau.

The courtyard's even light draws the bench far brighter than its paint, so
Client.Controllers.BenchTone dims each slab and hammer by how bright its
colour map is at its bright end: the 90th percentile of its linear
luminance (0..1), measured here.

  python3 tools/tone.py          # writes src/shared/LookTone.luau

Slabs: assets/maps/slabs/Slab<Name>_Color.png, every material in slabs.json,
and the augment tokens' (assets/maps/tokens/Token<Name>_Color.png), which
are worn as slabs are.
The nail: assets/maps/nail/Nail_Color.png (tools/slabs/nail.py).
Hammers: the ones the game wears, tools/hammers/out/meshy.json, each with
its own colour map (assets/maps/hammers/MeshyHammer_<id>_Color.png). The
whole map counts: its unused texels are padded with the colours beside them,
so they barely move the percentile. The maps are measured JOBS at a time. (This used to read the part-built
hammers' atlases, out/hammers.json, after the game had stopped wearing them.)
"""

from __future__ import annotations

import json
import os
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SLABS = ROOT / "assets" / "maps" / "slabs"
TOKENS = ROOT / "assets" / "maps" / "tokens"
HAMMERS = ROOT / "assets" / "maps" / "hammers"
JOBS = min(4, os.cpu_count() or 1)
HAMMER_MANIFEST = ROOT / "tools" / "hammers" / "out" / "meshy.json"
DERIVED = ROOT / "tools" / "slabs" / "derived.json"
OUT = ROOT / "src" / "shared" / "LookTone.luau"
PERCENTILE = 90
NAIL = ROOT / "assets" / "maps" / "nail" / "Nail_Color.png"
# A material painted calm (tools/slabs/simplify.py) has less light and
# shade, so its bright end falls further than its mean: measured as is, the
# game would lift it and show it lighter than before, standing out more,
# not less. Its value is held at the one that shows it as bright on
# average as it was before the calm paint (tools/tone_held.json, by kind:
# slabs, hammers). The nail's is held too ("nail"): its rubbed edges were
# made subtler (tools/slabs/nail.py), which lowers its bright end but not
# its steel, so measured anew the game would dim it less and light its
# steel up.
HELD_FILE = ROOT / "tools" / "tone_held.json"


def held() -> dict:
    return json.loads(HELD_FILE.read_text()) if HELD_FILE.exists() else {}


def linear(rgb: np.ndarray) -> np.ndarray:
    c = rgb.astype(np.float32) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def luminance(rgb: np.ndarray) -> np.ndarray:
    lin = linear(rgb)
    return lin[..., 0] * 0.2126 + lin[..., 1] * 0.7152 + lin[..., 2] * 0.0722


def bright_end(rgb: np.ndarray) -> float:
    return float(np.percentile(luminance(rgb), PERCENTILE))


def measured(path: Path) -> float:
    return bright_end(np.asarray(Image.open(path).convert("RGB")).reshape(-1, 3))


def measure(paths: dict[str, Path]) -> dict[str, float]:
    """Each map's bright end, by the name it was given."""
    with ProcessPoolExecutor(JOBS) as pool:
        return dict(zip(paths, pool.map(measured, paths.values(), chunksize=16)))


def stem(name: str) -> str:
    return "Slab" + name[0].upper() + name[1:]


def slabs() -> dict[str, float]:
    info = json.loads((SLABS / "slabs.json").read_text())
    paths = {name: SLABS / f"{stem(name)}_Color.png" for name in sorted(info)}
    for path in sorted(TOKENS.glob("Token*_Color.png")):
        paths[path.name[: -len("_Color.png")].lower()] = path
    return measure({name: path for name, path in paths.items() if path.exists()})


def hammers() -> dict[str, float]:
    if not HAMMER_MANIFEST.exists():
        return {}
    manifest = json.loads(HAMMER_MANIFEST.read_text())
    paths = {}
    for entry in manifest["hammers"]:
        path = HAMMERS / manifest["atlases"][entry["atlas"]]["maps"]["Color"]
        if path.exists():
            paths[entry["id"]] = path
    out = measure(paths)
    # the materials past 1 in 400 million wear their base's hammer
    # (tools/slabs/derived.json, and hammer_base.json for those past 1 in 3
    # billion with their own Meshy slab; tools/hammers/upload.py with_derived)
    bases: dict[str, str] = {}
    for path in (DERIVED, DERIVED.parent / "hammer_base.json"):
        if path.exists():
            bases.update(json.loads(path.read_text()))
    # a base can itself be a recolour (the 700 past 1 in 100 billion recolour
    # those too), so repeat until no more resolve
    while True:
        more = {new: out[base] for new, base in bases.items() if new not in out and base in out}
        if not more:
            return out
        out.update(more)


def table(name: str, values: dict[str, float]) -> list[str]:
    lines = [f"\t{name} = {{"]
    for key in sorted(values):
        lines.append(f"\t\t{key} = {values[key]:.3f},")
    lines.append("\t},")
    return lines


def main() -> int:
    slab, hammer = slabs(), hammers()
    keep = held()
    slab.update({k: v for k, v in keep.get("slabs", {}).items() if k in slab})
    hammer.update({k: v for k, v in keep.get("hammers", {}).items() if k in hammer})
    nail = bright_end(np.asarray(Image.open(NAIL).convert("RGB")).reshape(-1, 3)) if NAIL.exists() else None
    if nail is not None and "nail" in keep:
        nail = float(keep["nail"])
    lines = [
        "--!strict",
        "-- Generated by tools/tone.py. Do not edit by hand.",
        "-- How bright each bench look's colour map is at its bright end: the",
        f"-- {PERCENTILE}th percentile of its linear luminance (0..1), for slabs by",
        "-- material and hammers by template, and the nail's (Client.Controllers.BenchTone).",
        "",
        "return {",
        *table("slabs", slab),
        *table("hammers", hammer),
        *([f"\tnail = {nail:.3f},"] if nail is not None else []),
        "} :: { slabs: { [string]: number }, hammers: { [string]: number }, nail: number? }",
        "",
    ]
    OUT.write_text("\n".join(lines))
    print(f"wrote {OUT.relative_to(ROOT)}: {len(slab)} slabs, {len(hammer)} hammers")
    values = sorted(list(slab.values()) + list(hammer.values()))
    if values:
        print("bright end: min %.3f  median %.3f  max %.3f" % (values[0], values[len(values) // 2], values[-1]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
