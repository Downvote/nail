#!/usr/bin/env python3
"""Store icons for the game passes and developer products (request: "Send
me icons for the gamepasses and the dev products"), drawn from the game's
own models and textures. Nothing here is loaded by the game: the pictures
are uploaded by hand on the Creator Dashboard (Monetization), one per pass
or product in Shared.Config (PASSES, STARTER_PACKS, RETRY_PRODUCTS).

  pass_vip        VIP: the Robux Shop's gold crown (tools/stall: PassVip)
  pass_money      2x Money: a heap of the shop's gold coins with "2x" on it
                  (*call*: the shop page shows an hourglass for this pass, as
                  its reference drew it; coins say what it sells)
  pass_brew       Long Brews: the shop's round flask (PassBrew)
  pass_stock      Big Market: the shop's little market stall (PassStock)
  product_starter Starter Pack: the open crate with its potions (PackStarter)
  product_forger  Forger's Bundle: the open chest with its potions (PackBundle)
  product_retry1..3  retrying a lost nail, one per rarity band: the game's
                  nail standing in a small block of slab (emerald,
                  supernova, star sapphire: commoner to rarer), a gold
                  arrow round it; the shank is drawn shorter so its tip
                  stays inside the block

The shop's models are built and baked by tools/stall/models.py and drawn by
tools/shop/viewport.cjs, in the light of the game's ViewportFrames. The
nail and slab are tools/promo/meshes.py's, drawn by tools/promo/render.cjs
with the game's own maps. Each icon is then laid out here: a round
gradient in its own colour, a soft round glow behind the model, a dark ink
line round it and a soft shadow under it. Everything that matters stays
inside the middle circle, as Roblox shows pass icons round.

    python3 tools/promo/store_icons.py WORK OUT --promo PROMO --three THREE --font FONT

WORK is any scratch folder; PROMO the work folder of tools/promo/meshes.py
(its meshes.json); THREE the three package (tools/promo/README.md); FONT a
TrueType font for "2x" (the game's lettering is Fredoka: with its variable
font, the Bold instance is used). Writes OUT/<name>.png at 512x512. Needs Node, Playwright, numpy, scipy and Pillow.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import math
import os
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
VIEWPORT = ROOT / "tools" / "shop" / "viewport.cjs"
RENDER = HERE / "render.cjs"
SIZE = 1024  # drawn at this size, saved at OUT_SIZE
OUT_SIZE = 512
INK = (42, 20, 10)

# each icon's background: middle and rim colours of its round gradient
BACK = {
    "pass_vip": ("#8A5AD6", "#22103F"),
    "pass_money": ("#49B054", "#0F3515"),
    "pass_brew": ("#3C7FD4", "#0D2146"),
    "pass_stock": ("#2BA39C", "#0A3331"),
    "product_starter": ("#D2594A", "#45110F"),
    "product_forger": ("#C05AA8", "#3A1032"),
    "product_retry1": ("#38B07C", "#0C3524"),
    "product_retry2": ("#F08A38", "#4A1A06"),
    "product_retry3": ("#4C82EE", "#0E1D52"),
}
# the retry tiers' slabs (assets/maps/slabs), commoner to rarer
RETRY_SLABS = {"product_retry1": "Emerald", "product_retry2": "Supernova", "product_retry3": "Starsapphire"}


def stall():
    """tools/stall/models.py, loaded under its own name (tools/shop has a
    models.py too)."""
    spec = importlib.util.spec_from_file_location("stall_models", ROOT / "tools" / "stall" / "models.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["stall_models"] = mod
    spec.loader.exec_module(mod)
    return mod


def money_heap(sm):
    """2x Money: a heap of the shop's gold coins with stacks round it."""
    mesh = sm.Mesh("IconMoney")
    gold = sm.Builder(mesh, "metal", dict(sm.GOLD, wear_width=0.025, seed=5), group="heap")
    sm.gold_heap(gold, (0.0, 0.0, 0.0), 0.95, 0.72, 0.55, 48, 17)
    rng = np.random.default_rng(9)
    for x, z, n in ((-1.08, 0.3, 7), (1.05, 0.38, 5), (0.5, 0.92, 3), (-0.42, 0.98, 2)):
        sm.coin_stack(gold, x, z, n, rng)
    return mesh


def shop_render(sm, work: Path, name: str, made, potions, toward, fov: float) -> Path:
    """One model baked on its own atlas and drawn as the game's viewports
    draw it, filling a square frame. Returns the picture (clear background)."""
    made = made if isinstance(made, list) else [made]
    folder = work / name
    folder.mkdir(parents=True, exist_ok=True)
    baked = sm.bake.bake(made, gutter=2, log=lambda *_: None)
    Image.fromarray(baked.image).save(folder / "atlas.png")
    shutil.copy(sm.POTION_ATLAS, folder / "atlas2.png")
    pieces, pts = [], []
    for m in made:
        tris = sm.records(m, baked.uvs, np.zeros(3))
        pieces.append((m.name, tris, 1 - m.transparency, 1))
        pts.append(tris["p"].reshape(-1, 3))
    for piece in sm.potion_pieces(potions or []):
        pieces.append(piece)
        pts.append(piece[1]["p"].reshape(-1, 3))
    eye, look = sm.fit_camera(np.concatenate(pts), toward, fov, 1.0)
    opaque, clear = [], []
    for _, tris, alpha, atlas in pieces:
        p = tris["p"].reshape(-1, 3)
        k = len(p)
        rows = np.concatenate([p, tris["vn"].reshape(-1, 3), tris["c"].reshape(-1, 3), np.full((k, 1), alpha),
                               np.full((k, 1), float(atlas)), tris["uv"].reshape(-1, 2)], axis=1).astype(np.float32)
        (opaque if alpha >= 0.999 else clear).append(rows)
    clear.sort(key=lambda r: -np.linalg.norm(r[:, :3].mean(0) - eye))
    np.concatenate(opaque + clear).tofile(folder / "view.bin")
    job = {"atlas": "atlas.png", "atlas2": "atlas2.png", "ambient": sm.AMBIENT.tolist(), "light": sm.LIGHT.tolist(),
           "dir": sm.LIGHT_DIR.tolist(),
           "views": [{"file": "model.png", "data": "view.bin", "opaque": int(sum(len(r) for r in opaque)),
                      "w": SIZE, "h": SIZE, "eye": list(map(float, eye)), "look": list(map(float, look)),
                      "fovy": fov}]}
    (folder / "job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(VIEWPORT), str(folder / "job.json")], check=True)
    return folder / "model.png"


def retry_renders(work: Path, promo: Path, three: Path) -> dict[str, Path]:
    """The game's nail standing in each retry tier's slab (tools/promo
    render.cjs), from a little above, on a clear background."""
    base = json.loads((promo / "icon_job.json").read_text()) if (promo / "icon_job.json").exists() else None
    maps = {"Nail_Color": str(ROOT / "assets/maps/nail/Nail_Color.png"),
            "Nail_Normal": str(ROOT / "assets/maps/nail/Nail_Normal.png"),
            "Nail_Roughness": str(ROOT / "assets/maps/nail/Nail_Roughness.png")}
    lights = base["shots"][0]["lights"] if base else {
        "hemi": {"sky": [0.55, 0.7, 1.0], "ground": [0.4, 0.25, 0.55], "intensity": 0.7},
        "dir": [{"from": [-2, 6, 1.5], "color": [1.0, 0.97, 0.92], "intensity": 2.4}], "point": []}
    shots = []
    for key, slab in RETRY_SLABS.items():
        for kind in ("Color", "Normal", "Roughness"):
            maps[f"{slab}_{kind}"] = str(ROOT / f"assets/maps/slabs/Slab{slab}_{kind}.png")
        nail_mat = {"map": "Nail_Color", "normal": "Nail_Normal", "rough": "Nail_Roughness", "roughness": 1,
                    "metalness": 0.75}
        shots.append({
            "name": key, "size": [SIZE, SIZE], "scale": 1, "exposure": 0.9, "envIntensity": 1.0,
            "camera": {"pos": [3.4, 3.9, 6.6], "target": [0.0, 0.3, 0.0], "fov": 30, "roll": 0},
            "lights": lights,
            "objects": {
                "nail": {"place": {"up": [0, 1, 0], "right": [1, 0, 0], "anchor": [0, 0, 0], "at": [0, 0.85, 0],
                                   "scale": 1.12},
                         "meshes": [{"mesh": "NailHead", "material": nail_mat}]},
                # the shank shortened so its tip stays inside the small slab
                "shank": {"place": {"up": [0, 1, 0], "right": [1, 0, 0], "anchor": [0, 0, 0], "at": [0, 0.85, 0],
                                    "scale": [1.12, 0.6, 1.12]},
                          "meshes": [{"mesh": "NailShank", "material": nail_mat}]},
                "slab": {"place": {"up": [0, 1, 0], "right": [1, 0, 0], "anchor": [0, 0.21, 0], "at": [0, 0, 0],
                                   "scale": [0.3, 1.6, 0.56]},
                         "meshes": [{"mesh": "Slab", "material": {"map": f"{slab}_Color", "normal": f"{slab}_Normal",
                                                                  "rough": f"{slab}_Roughness", "roughness": 1,
                                                                  "metalness": 0}}]},
            },
            "passes": [{"name": "beauty", "show": ["nail", "shank", "slab"], "mode": "beauty"}],
        })
    out = work / "retry"
    out.mkdir(parents=True, exist_ok=True)
    job = {"three": str(three), "meshes": str(promo / "meshes.json"), "maps": maps, "out": str(out),
           "shots": shots}
    (work / "retry_job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(RENDER), str(work / "retry_job.json")], check=True)
    return {key: out / f"{key}-beauty.png" for key in RETRY_SLABS}


# ---------------------------------------------------------------- layout


def hex_rgb(h: str) -> np.ndarray:
    return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], float)


def background(middle: str, rim: str) -> Image.Image:
    """A round gradient: `middle` a little above the centre, `rim` at the
    corners, eased so most of the square is the brighter middle."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float) / SIZE
    d = np.clip(np.hypot(x - 0.5, y - 0.44) / 0.72, 0, 1) ** 1.6
    c = hex_rgb(middle)[None, None] * (1 - d[..., None]) + hex_rgb(rim)[None, None] * d[..., None]
    return Image.fromarray(c.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")


def round_glow(color: str, radius: float, strength: float) -> Image.Image:
    """A soft round light behind the model (round only: no rays)."""
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float) / SIZE
    d = np.clip(np.hypot(x - 0.5, y - 0.48) / radius, 0, 1)
    a = (1 - d) ** 2 * strength
    rgb = np.minimum(hex_rgb(color) * 0.35 + 255 * 0.65, 255)
    img = np.zeros((SIZE, SIZE, 4), np.uint8)
    img[..., :3] = rgb.astype(np.uint8)
    img[..., 3] = (a * 255).astype(np.uint8)
    return Image.fromarray(img, "RGBA")


def fitted(model: Image.Image, box_w: float, box_h: float, centre: tuple[float, float]) -> tuple[Image.Image, tuple]:
    """The model cropped to what it covers and scaled into the box (shares
    of the icon), centred on `centre`. Returns it and its top-left."""
    bbox = model.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    m = model.crop(bbox)
    k = min(box_w * SIZE / m.width, box_h * SIZE / m.height)
    m = m.resize((max(1, round(m.width * k)), max(1, round(m.height * k))), Image.LANCZOS)
    return m, (round(centre[0] * SIZE - m.width / 2), round(centre[1] * SIZE - m.height / 2))


def inked(model: Image.Image, at: tuple, width: int) -> Image.Image:
    """A dark line round the model's outline, under it."""
    a = Image.new("L", (SIZE, SIZE), 0)
    a.paste(model.getchannel("A"), at)
    a = a.filter(ImageFilter.MaxFilter(width * 2 + 1)).filter(ImageFilter.GaussianBlur(1.2))
    ink = Image.new("RGBA", (SIZE, SIZE), INK + (0,))
    ink.putalpha(a.point(lambda v: int(v * 0.92)))
    return ink


def contact_shadow(model: Image.Image, at: tuple) -> Image.Image:
    w = model.width * 0.78
    cx, by = at[0] + model.width / 2, at[1] + model.height
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    ImageDraw.Draw(img).ellipse([cx - w / 2, by - 0.035 * SIZE, cx + w / 2, by + 0.025 * SIZE], fill=(8, 4, 2, 120))
    return img.filter(ImageFilter.GaussianBlur(0.02 * SIZE))


def gold_fill(mask: Image.Image, top: float, bottom: float) -> Image.Image:
    """Gold, light at `top` to deep at `bottom` (shares of the icon), in `mask`."""
    y = np.linspace(0, 1, SIZE)[:, None]
    t = np.clip((y - top) / max(bottom - top, 1e-3), 0, 1)
    stops = [(0.0, "#FFF4C8"), (0.45, "#FFC93A"), (1.0, "#C9780F")]
    rgb = np.zeros((SIZE, 1, 3))
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        s = np.clip((t - t0) / (t1 - t0), 0, 1)
        inside = (t >= t0) & (t <= t1)
        rgb = np.where(inside[..., None], hex_rgb(c0) * (1 - s[..., None]) + hex_rgb(c1) * s[..., None], rgb)
    img = np.zeros((SIZE, SIZE, 4), np.uint8)
    img[..., :3] = np.broadcast_to(rgb, (SIZE, SIZE, 3)).astype(np.uint8)
    img[..., 3] = np.array(mask)
    return Image.fromarray(img, "RGBA")


def retry_arrow() -> Image.Image:
    """A thick gold arrow most of the way round the middle, its head at the
    top right pointing on round, inked like the models."""
    cx, cy, r, w = 0.5 * SIZE, 0.5 * SIZE, 0.355 * SIZE, 0.075 * SIZE
    a0, a1 = math.radians(-52), math.radians(232)  # screen angles, clockwise from +x
    outer, inner = [], []
    for t in np.linspace(a0, a1, 120):
        outer.append((cx + (r + w / 2) * math.cos(t), cy + (r + w / 2) * math.sin(t)))
        inner.append((cx + (r - w / 2) * math.cos(t), cy + (r - w / 2) * math.sin(t)))
    band = outer + inner[::-1]
    # the head at the start, pointing back against the band's sweep
    t = a0
    tip_t = t - math.radians(17)
    tip = (cx + r * math.cos(tip_t), cy + r * math.sin(tip_t))
    hw = w * 1.15
    head = [(cx + (r + hw) * math.cos(t), cy + (r + hw) * math.sin(t)), tip,
            (cx + (r - hw) * math.cos(t), cy + (r - hw) * math.sin(t))]
    mask = Image.new("L", (SIZE, SIZE), 0)
    d = ImageDraw.Draw(mask)
    d.polygon(band, fill=255)
    d.polygon(head, fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(0.8))
    ink = mask.filter(ImageFilter.MaxFilter(2 * round(0.012 * SIZE) + 1))
    out = Image.new("RGBA", (SIZE, SIZE), INK + (0,))
    out.putalpha(ink)
    out.alpha_composite(gold_fill(mask, 0.12, 0.88))
    return out


def two_x(font: Path) -> Image.Image:
    """"2x" in gold with a dark line, tipped a little, low on the right."""
    f = ImageFont.truetype(str(font), int(0.25 * SIZE))
    try:  # Fredoka's variable font: its bold, as the game letters
        f.set_variation_by_name("Bold")
    except (OSError, ValueError):
        pass
    layer = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(layer).text((0.5 * SIZE, 0.5 * SIZE), "2x", font=f, anchor="mm", fill=255)
    layer = layer.rotate(9, resample=Image.BICUBIC, center=(0.5 * SIZE, 0.5 * SIZE))
    ink = layer.filter(ImageFilter.MaxFilter(2 * round(0.016 * SIZE) + 1))
    out = Image.new("RGBA", (SIZE, SIZE), INK + (0,))
    out.putalpha(ink)
    out.alpha_composite(gold_fill(layer, 0.4, 0.6))
    moved = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    moved.alpha_composite(out, (round(0.2 * SIZE), round(0.24 * SIZE)))
    return moved


def compose(name: str, model: Image.Image, box: tuple[float, float], centre=(0.5, 0.52),
            under: Image.Image | None = None, over: Image.Image | None = None) -> Image.Image:
    middle, rim = BACK[name]
    icon = background(middle, rim)
    icon.alpha_composite(round_glow(middle, 0.46, 0.55))
    if under is not None:
        icon.alpha_composite(under)
    m, at = fitted(model, box[0], box[1], centre)
    icon.alpha_composite(contact_shadow(m, at))
    icon.alpha_composite(inked(m, at, round(0.008 * SIZE)))
    icon.alpha_composite(m, at)
    if over is not None:
        icon.alpha_composite(over)
    return icon.convert("RGB").resize((OUT_SIZE, OUT_SIZE), Image.LANCZOS)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("work", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--promo", type=Path, required=True, help="tools/promo/meshes.py's work folder")
    ap.add_argument("--three", type=Path, required=True, help="the three package")
    ap.add_argument("--font", type=Path, required=True, help="a TrueType font for 2x")
    a = ap.parse_args()
    a.work.mkdir(parents=True, exist_ok=True)
    a.out.mkdir(parents=True, exist_ok=True)
    os.environ.setdefault("NODE_PATH", subprocess.run(["npm", "root", "-g"], capture_output=True,
                                                      text=True).stdout.strip())
    sm = stall()
    crate, crate_potions = sm.crate_pack()
    chest, chest_potions = sm.chest_pack()
    things = {
        # name: (model, potions, toward, fov, box (w, h), centre)
        "pass_vip": (sm.crown(), None, (0, 0.42, 1), 22, (0.62, 0.56), (0.5, 0.52)),
        "pass_money": (money_heap(sm), None, (0.15, 0.62, 1), 22, (0.68, 0.56), (0.47, 0.5)),
        "pass_brew": (sm.flask(), None, (0.12, 0.18, 1), 22, (0.5, 0.68), (0.5, 0.5)),
        "pass_stock": (sm.mini_stall(), None, (0.35, 0.3, 1), 22, (0.62, 0.56), (0.5, 0.5)),
        "product_starter": (crate, crate_potions, (-0.22, 0.5, 1), 22, (0.7, 0.64), (0.5, 0.52)),
        "product_forger": (chest, chest_potions, (0.22, 0.5, 1), 22, (0.72, 0.62), (0.5, 0.52)),
    }
    wrote = []
    for name, (made, potions, toward, fov, box, centre) in things.items():
        print(name)
        pic = Image.open(shop_render(sm, a.work, name, made, potions, toward, fov)).convert("RGBA")
        over = two_x(a.font) if name == "pass_money" else None
        compose(name, pic, box, centre, over=over).save(a.out / f"{name}.png")
        wrote.append(name)
    print("retry")
    for name, path in retry_renders(a.work, a.promo, a.three).items():
        pic = Image.open(path).convert("RGBA")
        compose(name, pic, (0.42, 0.5), (0.5, 0.53), under=retry_arrow()).save(a.out / f"{name}.png")
        wrote.append(name)
    print("wrote", ", ".join(f"{name}.png" for name in wrote), "to", a.out)


if __name__ == "__main__":
    main()
