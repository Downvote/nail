"""Paints every material's slab maps on the block's UV layout (block.py).

    python3 tools/slabs/paint_slabs.py              # all materials
    python3 tools/slabs/paint_slabs.py oak granite  # some
    python3 tools/slabs/paint_slabs.py --sheet      # also a review sheet
    python3 tools/slabs/paint_slabs.py --dry --sheet=/tmp/x.png ice  # only a review
    python3 tools/slabs/paint_slabs.py --recolour   # only the colour maps again,
                                                    # from painted/ (after a change
                                                    # to levels.py or style.py)

Writes assets/maps/slabs/Slab<Name>_<Map>.png (Color, Normal, Roughness,
Metalness and, for glowing stuff, Emissive, without glitter; the colour
levelled by tools/maps/levels.py so dark and pale materials both read,
made lighter and a little calmer by tools/maps/style.py, its off-colour
spots and green growth calmed (style.py `natural`), and its blacks lifted; the colour as painted, before that, to painted/ for the hammers)
and slabs.json: which maps each material has and its glow colour and strength. The maps are made
from code and seeds, so they are not kept in git; run this again to get
them back.
"""

from __future__ import annotations

import json
import sys
import time
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "maps"))

import block  # noqa: E402
from uvbake import bake  # noqa: E402
import more  # noqa: E402,F401  (registers the rest of the recipes)
from materials import RECIPES  # noqa: E402
from noise import Noise  # noqa: E402
from paint import finish, lit, save  # noqa: E402
from levels import level, lift  # noqa: E402
from style import deglitter, lighten, natural  # noqa: E402

OUT = ROOT / "assets" / "maps" / "slabs"
# each colour map as painted, before levels.py: what tools/hammers/
# meshy_derive.py matches and paints hammer heads with, so levelling the
# slabs never changes which hammer a material's is made from
PAINTED = OUT / "painted"
SHEET = HERE / "out" / "sheet.png"


def surface():
    cs, _ = block.build()
    p, uv, tags = block.triangles(cs, "paint")
    return cs, bake(p, uv, block.ATLAS, tags)


def unfold(s):
    """The block's surface as the recipes see it: each texel on a side (or
    a break, or a rounded edge) moved out from the side, level with the
    top, as far as it is below the top, as if the side were folded up flat
    beyond the top's edge. A figure the recipes lay out by (x, z) across the
    top then carries on over the edge and down the side at the same size,
    rather than every texel down a side taking what is on the edge above
    it, stretched straight down (request: "some materials have sides that
    drag down"). The top and the bottom are where they were; the maps are
    still finished (normals, edges, wear) on the block as it is."""
    from dataclasses import replace

    up = s.n[:, 1] > 0.95
    top = float(np.median(s.p[up, 1])) if up.any() else float(s.p[:, 1].max())
    nh = s.n * np.array([1.0, 0.0, 1.0])
    L = np.linalg.norm(nh, axis=1)
    side = np.clip((L - 0.05) / 0.2, 0, 1)
    side = side * side * (3 - 2 * side)  # none on the top and the bottom
    out = nh / np.maximum(L, 1e-9)[:, None]
    depth = np.maximum(top - s.p[:, 1], 0.0)
    return replace(s, p=s.p + (depth * side)[:, None] * out)


def stem(name: str) -> str:
    return "Slab" + name[0].upper() + name[1:]


def review(maps, o, cs) -> Image.Image:
    """The top, a long side, an end and a break, lit, side by side."""
    img = lit(maps, tint=o.tint, strength=o.strength)
    by = {c.name: c for c in cs}

    def cut(name):
        x, y, w, h = by[name].rect
        return Image.fromarray((img[y:y + h, x:x + w] * 255).astype(np.uint8))

    top = cut("y+").resize((506, 205))
    front = cut("z+").resize((506, 20))
    tile = Image.new("RGB", (506 + 4 + 210, 232), (24, 22, 28))
    tile.paste(top, (0, 0))
    tile.paste(front, (0, 208))
    tile.paste(cut("x+").resize((210, 27)), (510, 0))
    tile.paste(cut("breakL").resize((210, 28)), (510, 34))
    return tile


_BAKED = None
_DRY = False


def _paint(name: str):
    cs, s = _BAKED
    t1 = time.time()
    N = Noise(zlib.crc32(name.encode()))
    o = RECIPES[name](unfold(s), N)
    maps = finish(s, o)
    painted = maps["Color"]
    glow = None
    if "Emissive" in maps:
        # no glitter: glowing specks a texel or two across go (style.py)
        maps["Emissive"] = deglitter(maps["Emissive"])
        glow = np.clip(maps["Emissive"] * 4, 0, 1)
    # dark and pale recipes into a range the light can show (levels.py),
    # lighter and a little calmer, off-colour spots and green growth calmed
    # (style.py), and no black left
    maps["Color"] = lift(natural(lighten(level(painted), glow), glow))
    files = {} if _DRY else save(maps, OUT, stem(name))
    if not _DRY:
        save({"Color": painted}, PAINTED, stem(name))
    entry = {
        "maps": sorted(files),
        "tint": [round(float(v), 4) for v in o.tint],
        "strength": float(o.strength),
    }
    print(f"{name}: {time.time() - t1:.1f}s", flush=True)
    return name, entry, review(maps, o, cs)


def _recolour(name: str) -> str:
    """The colour map made again from the colour as painted (painted/) and
    the glow (the Emissive map, already without glitter), as _paint makes
    it: for a change to the steps after the painting. The other maps and
    slabs.json do not depend on them."""
    src = PAINTED / f"{stem(name)}_Color.png"
    if not src.exists():
        raise SystemExit(f"{name}: no {src}; paint it first")
    painted = np.asarray(Image.open(src).convert("RGB"), np.float32) / 255.0
    e = OUT / f"{stem(name)}_Emissive.png"
    glow = None
    if e.exists():
        glow = np.clip(np.asarray(Image.open(e).convert("L"), np.float32) / 255.0 * 4, 0, 1)
    save({"Color": lift(natural(lighten(level(painted), glow), glow))}, OUT, stem(name))
    return name


def main() -> None:
    global _BAKED, _DRY
    if "--recolour" in sys.argv:
        names = [a for a in sys.argv[1:] if not a.startswith("--")] or list(RECIPES)
        jobs = next((int(a.split("=")[1]) for a in sys.argv if a.startswith("--jobs=")), 3)
        import multiprocessing as mp

        with mp.get_context("fork").Pool(jobs) as pool:
            for name in pool.imap_unordered(_recolour, names):
                print(f"{name}: recoloured", flush=True)
        return
    _DRY = "--dry" in sys.argv  # paint for a look only: no maps, no ledger
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    names = args or list(RECIPES)
    t0 = time.time()
    _BAKED = surface()
    print(f"baked {len(_BAKED[1])} texels in {time.time() - t0:.1f}s")
    ledger_path = OUT / "slabs.json"
    ledger = json.loads(ledger_path.read_text()) if ledger_path.exists() else {}
    jobs = next((int(a.split("=")[1]) for a in sys.argv if a.startswith("--jobs=")), 3)
    OUT.mkdir(parents=True, exist_ok=True)
    import multiprocessing as mp
    with mp.get_context("fork").Pool(jobs) as pool:
        done = pool.map(_paint, names)
    tiles = []
    for name, entry, tile in done:
        ledger[name] = entry
        tiles.append((name, tile))
    if not _DRY:
        ledger_path.write_text(json.dumps(dict(sorted(ledger.items())), indent=1) + "\n")
    sheet_arg = next((a for a in sys.argv if a == "--sheet" or a.startswith("--sheet=")), None)
    if sheet_arg:
        sheet_path = Path(sheet_arg.split("=", 1)[1]) if "=" in sheet_arg else SHEET
        cols = 3
        w, h = tiles[0][1].size
        rows = (len(tiles) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * (w + 8), rows * (h + 22)), (14, 12, 16))
        d = ImageDraw.Draw(sheet)
        for i, (name, tile) in enumerate(tiles):
            x, y = (i % cols) * (w + 8), (i // cols) * (h + 22)
            d.text((x + 4, y + 4), name, fill=(240, 240, 240))
            sheet.paste(tile, (x, y + 20))
        sheet_path.parent.mkdir(parents=True, exist_ok=True)
        sheet.save(sheet_path)
        print("sheet:", sheet_path)


if __name__ == "__main__":
    main()
