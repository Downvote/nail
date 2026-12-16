"""Every Meshy slab (all 44 trays, 700 materials) on contact sheets.

Each slab is the split one (tray_split.py), its cleaned copy
(tray_bleed.py, slabs_clean) where there is one, or its copy with the name
painted off its top (tray_names.py, slabs_plain) where there is one, rendered with
tools/slabs/tray_look.py from the front and above. Materials go in the
order of tools/slabs/tray_prompts.json; batch 44's four repeats are
skipped. Only slabs the batch's manifest lists count (batch 14's folder
still holds three files from an earlier split). A material with no slab
gets an empty tile.

    python3 tray_sheets.py OUTDIR
        OUTDIR/tiles/NNN_name.png, OUTDIR/sheet_K.jpg (100 a sheet),
        OUTDIR/overview.jpg (all 700 small), OUTDIR/list.json
    FIT_DIR=DIR python3 tray_sheets.py OUTDIR
        the same with DIR/<material>.glb (tray_fit.py's copies) instead
"""

from __future__ import annotations

import json
import os
import sys
from multiprocessing import Pool
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

SLABS = Path("/home/user/nail/tools/slabs")
sys.path.insert(0, str(SLABS))
from tray_look import H, W, render  # noqa: E402

TRAYS = SLABS / "meshy_trays"
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
BG = (46, 46, 52)
LABEL = 34  # strip under each tile for the number and name


def entries() -> list[dict]:
    prompts = json.loads((SLABS / "tray_prompts.json").read_text())
    seen: dict[str, dict] = {}
    order: list[str] = []
    for n in range(1, len(prompts) + 1):
        batch = f"batch{n}"
        folder = TRAYS / f"{batch}v2"
        man_path = folder / "manifest.json"
        man = json.loads(man_path.read_text()) if man_path.exists() else {"slabs": []}
        info = {s["material"]: s for s in man["slabs"]}
        for m in prompts[batch]["materials"]:
            if m not in seen:
                order.append(m)
                seen[m] = {"material": m, "batch": n, "path": None, "far": False, "dE": None}
            e = seen[m]
            if e["path"] or m not in info:  # the manifest's own slabs only
                continue
            for sub in ("slabs_plain", "slabs_clean", "slabs"):
                p = folder / sub / f"{m}.glb"
                if p.exists():
                    s = info.get(m, {})
                    e.update(batch=n, path=str(p), far=bool(s.get("far")), dE=s.get("colour_difference"))
                    break
    return [dict(seen[m], index=i + 1) for i, m in enumerate(order)]


def tile(e: dict) -> str:
    import trimesh

    out = Path(OUT) / "tiles" / f"{e['index']:03d}_{e['material']}.png"
    if out.exists():
        return str(out)
    img = np.zeros((H, W, 3), np.uint8)
    img[:] = BG
    if e["path"]:
        fit_dir = os.environ.get("FIT_DIR")
        mesh = trimesh.load(Path(fit_dir) / f"{e['material']}.glb" if fit_dir else e["path"], force="mesh")
        v = np.asarray(mesh.vertices, float)
        v = v - (v.min(0) + v.max(0)) / 2 * np.array([1, 0, 1]) - np.array([0, v[:, 1].min(), 0])
        f = np.asarray(mesh.faces)
        uv = np.asarray(mesh.visual.uv, float)
        tex = np.asarray(mesh.visual.material.baseColorTexture.convert("RGB"))
        ext = np.ptp(v, axis=0)
        # the camera stands back by half again the slab's longest side (or
        # three times its height, for the tall ones), so it stays in the tile
        far = max(float(ext.max()) * 1.5, float(ext[1]) * 3.2)
        img = render(v, f, uv, tex, (far, float(ext[1]), far), bg=BG)
    im = Image.new("RGB", (W, H + LABEL), (30, 30, 34))
    im.paste(Image.fromarray(img), (0, 0))
    d = ImageDraw.Draw(im)
    font = ImageFont.truetype(FONT, 17)
    d.text((8, H + 7), f"{e['index']}  {e['material']}", font=font, fill=(235, 235, 235))
    if not e["path"]:
        d.text((W // 2, H // 2), "no slab", font=ImageFont.truetype(BOLD, 24), fill=(200, 90, 80), anchor="mm")
    elif e["far"]:
        d.text((W - 8, H + 7), "off colour", font=ImageFont.truetype(FONT, 14), fill=(230, 160, 70), anchor="ra")
    im.save(out)
    return str(out)


OUT = sys.argv[1] if len(sys.argv) > 1 else "."


def main() -> None:
    out = Path(OUT)
    (out / "tiles").mkdir(parents=True, exist_ok=True)
    es = entries()
    (out / "list.json").write_text(json.dumps(es, indent=1))
    print(f"{len(es)} materials, {sum(1 for e in es if e['path'])} with a slab, "
          f"{sum(1 for e in es if e['far'])} off colour", flush=True)
    with Pool(3) as pool:
        paths = []
        for k, p in enumerate(pool.imap(tile, es, chunksize=4)):
            paths.append(p)
            if (k + 1) % 50 == 0:
                print(f"{k + 1} tiles", flush=True)
    tw, th = W, H + LABEL
    cols = 10
    for s in range(0, len(paths), 100):
        group = paths[s : s + 100]
        rows = (len(group) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * tw, rows * th), (24, 24, 28))
        for i, p in enumerate(group):
            sheet.paste(Image.open(p), ((i % cols) * tw, (i // cols) * th))
        sheet.save(out / f"sheet_{s // 100 + 1}.jpg", quality=88)
    small_w, ocols = 132, 25
    small_h = round(small_w * th / tw)
    rows = (len(paths) + ocols - 1) // ocols
    over = Image.new("RGB", (ocols * small_w, rows * small_h), (24, 24, 28))
    for i, p in enumerate(paths):
        over.paste(Image.open(p).resize((small_w, small_h), Image.LANCZOS), ((i % ocols) * small_w, (i // ocols) * small_h))
    over.save(out / "overview.jpg", quality=90)
    print("EXIT=0", flush=True)


if __name__ == "__main__":
    main()
