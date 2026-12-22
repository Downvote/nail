#!/usr/bin/env python3
"""Looks for the materials past 1 in 400 million (tools/add_materials3.py),
made from Meshy slabs already in the game rather than new Meshy runs
(request: "make more rarities in between the materials, make it 200 new
slabs instead"; "Meshy should only be used when i tell you to").

    python3 tools/slabs/derive_looks.py            # every material in derived.json
    python3 tools/slabs/derive_looks.py id ...     # only these

tools/slabs/derived.json names each new material's BASE: a material of
the same family whose Meshy slab is fitted at its own shape
(meshy_fit.py --shape), picked by add_materials3.py (by hand for 98 of
them, by colour for the rest). For each new material this writes, where
meshy_fit.py keeps the fitted slabs (meshy_fit.OUT_SHAPE):

- Slab<New>_Color.png and clean/Slab<New>_Color.png: the base's, moved
  (recolour.move) from the median colour of the base's clean top (inside
  its bevel bands) onto the new material's colour as the slabs that came
  out right sit from theirs (offcolour.target: Lab L 7 darker, though not
  below 22, chroma times 0.9). The same move on both, so they stay one
  paint. Alpha is kept.
- *call* (moderation, after a slab image was flagged: "make sure not to
  get any materials that might get me restricted again"): a stone, wood,
  organic, elemental or cosmic recolour whose clean top comes out with more
  than SKIN_MAX of it in the light skin-tone band (warm hue, saturation
  0.10-0.70, value 0.50 and up), or in pastel pink and magenta (hue
  285-330, same saturation and value: pink on soft round shapes leans the
  wrong way too), is moved again, a few Lab L darker and more
  colourful each step, until it isn't. Metal and gem tops are left alone:
  their light streaks and facets read as shine.
- the base's Normal, Roughness and Metalness maps (slab and clean top),
  copied as they are: the shape, bumps, edge wear and shine stay the
  base's.
- a fit.json entry: the base's (inner bands, scale, length), material
  set to the new id and "derived_from" to the base.

It also seeds slabs.json and parts.json with the base's glow strength
(the tint moved onto the new colour's accent where the base glows), so
meshy_looks.py keeps it. Then:

    python3 tools/slabs/meshy_looks.py <ids> --jobs=N   # slab, top, hammer maps
    python3 tools/slabs/cubepaint.py <ids> --jobs=N     # cubes
    python3 tools/slabs/upload.py upload --group-id ... <ids>
    python3 tools/lookmaps.py && python3 tools/tone.py
"""

from __future__ import annotations

import json
import re
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "maps"))

import ledger  # noqa: E402
from offcolour import target  # noqa: E402
from paint import hexc  # noqa: E402
from recolour import median_lab, move  # noqa: E402

SHAPE = ROOT / "assets" / "maps" / "meshy_slabs_shape"
DERIVED = HERE / "derived.json"
CONFIG = ROOT / "src" / "shared" / "Config.luau"
SLABS_JSON = ROOT / "assets" / "maps" / "slabs" / "slabs.json"
PARTS_JSON = ROOT / "assets" / "maps" / "parts" / "parts.json"
OTHER = ("Normal", "Roughness", "Metalness")


def stem(name: str) -> str:
    return "Slab" + name[0].upper() + name[1:]


FAMILIES = ("stone", "wood", "metal", "gem", "organic", "elemental", "cosmic")


def specs() -> dict[str, tuple[str, str, str]]:
    """Each material's (colour, accent, family) from Config's MATERIAL_SPECS."""
    out = {}
    text = CONFIG.read_text()
    for m in re.finditer(r'\tm\(\n\t\t"([^"]+)",\n.*?\n\t\),?\n', text, re.S):
        call = m.group(0)
        color = re.search(r'"(#[0-9A-Fa-f]{6})"', call)
        accent = re.search(r'accent = "(#[0-9A-Fa-f]{6})"', call)
        # the family is the call's fourth argument (after id, name, chance)
        lines = call.split("\n")
        family = lines[4].strip().strip('",') if len(lines) > 4 else ""
        assert family in FAMILIES, (m.group(1), family)
        if color:
            out[m.group(1)] = (color.group(1), accent.group(1) if accent else color.group(1), family)
    return out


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


def base_median(base: str, inner: list[int]) -> np.ndarray:
    """The median Lab colour of the base's clean top, inside its bands."""
    rgb, _ = read(SHAPE / "clean" / f"{stem(base)}_Color.png")
    x0, y0, x1, y1 = inner
    cut = rgb[y0:y1, x0:x1]
    step = max(1, max(cut.shape[:2]) // 256)
    return median_lab(cut[::step, ::step])


SKIN_MAX = 0.05
HARD = {"metal", "gem"}


def skin_share(rgb: np.ndarray, inner: list[int]) -> float:
    """How much of a top (inside its bands) is in the light skin-tone band
    or pastel pink."""
    x0, y0, x1, y1 = inner
    cut = rgb[y0:y1, x0:x1]
    step = max(1, max(cut.shape[:2]) // 256)
    im = Image.fromarray(np.clip(np.round(cut[::step, ::step] * 255), 0, 255).astype(np.uint8), "RGB")
    hsv = np.asarray(im.convert("HSV"), dtype=np.float64).reshape(-1, 3) / 255.0
    h, s, v = hsv[:, 0] * 360, hsv[:, 1], hsv[:, 2]
    return float((((h <= 45) | (h >= 285)) & (s >= 0.10) & (s <= 0.70) & (v >= 0.50)).mean())


def safe_target(base: str, fit: dict, frm: np.ndarray, want: np.ndarray, family: str) -> np.ndarray:
    """want, moved deeper and stronger until the top leaves the skin band."""
    if family in HARD:
        return want
    rgb, _ = read(SHAPE / "clean" / f"{stem(base)}_Color.png")
    for _ in range(12):
        if skin_share(move(rgb, frm, want), fit["inner"]) <= SKIN_MAX:
            break
        want = np.array([max(18.0, want[0] - 4.0), want[1] * 1.12, want[2] * 1.12])
    return want


def derive(new: str, base: str, color: str, fits: dict, family: str = "") -> dict:
    fit = fits[base]
    if fit.get("mode") != "shape" or "inner" not in fit:
        raise SystemExit(f"{new}: base {base} is not fitted at its own shape")
    frm = base_median(base, fit["inner"])
    want = safe_target(base, fit, frm, target(color), family)
    for folder in (SHAPE, SHAPE / "clean"):
        rgb, alpha = read(folder / f"{stem(base)}_Color.png")
        write(folder / f"{stem(new)}_Color.png", move(rgb, frm, want), alpha)
        for m in OTHER:
            src = folder / f"{stem(base)}_{m}.png"
            dst = folder / f"{stem(new)}_{m}.png"
            if src.exists():
                shutil.copyfile(src, dst)
            elif dst.exists():
                dst.unlink()
    entry = json.loads(json.dumps(fit))
    entry["material"] = new
    entry["derived_from"] = base
    entry["moved"] = {"from": [round(float(v), 2) for v in frm], "to": [round(float(v), 2) for v in want]}
    return entry


def accent_tint(accent: str) -> list[float]:
    return [round(float(v), 4) for v in hexc(accent).reshape(3)]


def main() -> None:
    derived: dict[str, str] = json.loads(DERIVED.read_text())
    names = [a for a in sys.argv[1:] if not a.startswith("--")] or list(derived)
    unknown = [n for n in names if n not in derived]
    if unknown:
        raise SystemExit(f"not in derived.json: {' '.join(unknown)}")
    cols = specs()
    fits = json.loads((SHAPE / "fit.json").read_text())
    slabs = json.loads(SLABS_JSON.read_text())
    parts = json.loads(PARTS_JSON.read_text())
    for new in names:
        base = derived[new]
        color, accent, family = cols[new]
        fits[new] = derive(new, base, color, fits, family)
        for book in (slabs, parts):
            old = book.get(base, {})
            strength = float(old.get("strength", 0.0))
            seed = dict(book.get(new, {}))
            seed["strength"] = strength
            seed["tint"] = accent_tint(accent) if strength > 0 else [1.0, 1.0, 1.0]
            book[new] = seed
        print(f"{new:22s} from {base:18s} -> {color}", flush=True)
    # only these materials' entries, into each ledger as it is now (ledger.merge)
    ledger.merge(SHAPE / "fit.json", {n: fits[n] for n in names})
    for path, book in ((SLABS_JSON, slabs), (PARTS_JSON, parts)):
        ledger.merge(path, {n: book[n] for n in names})
    print(f"{len(names)} looks derived; now meshy_looks.py, cubepaint.py, upload.py, lookmaps.py, tone.py")


if __name__ == "__main__":
    main()
