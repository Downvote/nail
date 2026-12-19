#!/usr/bin/env python3
"""Store icons for the game passes and developer products (request: "Send
me icons for the gamepasses and the dev products"), drawn from the game's
own models on the game's own materials (request: "For the icons, make
their background textures from the game"). Nothing here is loaded by the
game: the pictures are uploaded by hand on the Creator Dashboard
(Monetization), one per pass or product in Shared.Config (PASSES,
STARTER_PACKS, RETRY_PRODUCTS).

  pass_vip        VIP: the Robux Shop's gold crown (tools/stall: PassVip),
                  on Timelineknot
  pass_money      2x Money: a heap of the shop's gold coins with "2x" on
                  it, on Jade
  pass_brew       Long Brews: the shop's round flask (PassBrew), on
                  Slumbersapphire
  pass_stock      Big Market: the shop's little market stall (PassStock),
                  on Ghostflame
  product_starter Starter Pack: the open crate with its potions
                  (PackStarter), on Blazestone
  product_forger  Forger's Bundle: the open chest with its potions
                  (PackBundle), on Soulstone
  product_revive  the one 9 R$ revive for a lost nail: the game's nail
                  inside an arrow going round, etched into Methanelake

Each background is the middle of a material's slab top
(tools/slabs/cubepaint.py's slab_top, as the material cubes are cut from
it), chosen near the colour the icon had. On it, six icons show their
model as before: drawn whole, with a dark ink line round it and no
gradients, glows or shadows (request: "no gradients or shadows for the
icons"); the "2x" is flat gold. Everything that matters stays inside the
middle circle, as Roblox shows pass icons round.

The revive is etched into its material instead (requests: "For the
gamepasses and icons, make them etched into the material, with proper edge
weathering", then "Never mind, just do etched for the rewind one"): a
square tile with rounded corners, the nail and the arrow cut into its face
as a sunk relief. A cut's outline is a steep wall; its inside is modelled
from the model's own render (cushioned from the wall in, with the render's
light and dark details as low relief), and its floor holds the dirt of
age, darker than the face. One light from the top left makes the cut and
the bevelled rim read as relief; nothing is laid over the face. Its edges
are worn as the material cubes' are (cubepaint.paint): rubbed lighter in
the material's own colour, reaching in irregularly, with a faint dirty band
just inside and the face's own relief rubbed flatter there; the rim is
bevelled, a few chips are knocked out of it, and the lip of the cut is
rubbed too. Outside the tile the picture is clear.

The shop's models are built and baked by tools/stall/models.py and drawn by
tools/shop/viewport.cjs, in the light of the game's ViewportFrames. The
nail is tools/promo/meshes.py's, drawn alone by tools/promo/render.cjs with
the game's own maps.

    python3 tools/promo/store_icons.py WORK OUT --promo PROMO --three THREE --font FONT [--reuse] [--only NAME...]

WORK is any scratch folder; PROMO the work folder of tools/promo/meshes.py
(its meshes.json); THREE the three package (tools/promo/README.md); FONT a
TrueType font for "2x" (the game's lettering is Fredoka: with its variable
font, the Bold instance is used). --reuse keeps renders already in WORK;
--only draws just the icons named. Writes OUT/<name>.png at 512x512.
Needs Node, Playwright, numpy, OpenCV and Pillow.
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
import zlib
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
VIEWPORT = ROOT / "tools" / "shop" / "viewport.cjs"
RENDER = HERE / "render.cjs"
sys.path.insert(0, str(ROOT / "tools" / "slabs"))
import cubepaint as cp  # noqa: E402  (slab tops, noise and the cubes' wear)

SIZE = 1024  # drawn at this size, saved at OUT_SIZE
OUT_SIZE = 512
INK = (42, 20, 10)
GOLD_FLAT = "#FFC93A"  # the "2x"

# each icon's material (a slab id), the share of the slab top's middle
# square it shows and how often that is turned a quarter round; the etched
# one also has its kind of wear (cubepaint.WEAR) and its tile's shape
ICONS = {
    "pass_vip": dict(material="timelineknot", zoom=0.8, turn=0),
    "pass_money": dict(material="jade", zoom=0.85, turn=1),
    "pass_brew": dict(material="slumbersapphire", zoom=0.7, turn=0),
    "pass_stock": dict(material="ghostflame", zoom=0.8, turn=0),
    "product_starter": dict(material="blazestone", zoom=0.85, turn=0),
    "product_forger": dict(material="soulstone", zoom=0.85, turn=0),
    "product_revive": dict(material="methanelake", zoom=0.75, turn=0, etched=True, kind="stone", round=False),
}

DEPTH = 16.0  # the cut's depth, in pixels of height at SIZE
BEVEL, BEVEL_W = 20.0, 0.042  # the rim's bevel: its fall, and its width as a share of the icon
KEEP_OUT = 12  # px of face left standing between two cuts (the arrow and the nail)
LIGHT = np.array([-0.5, -0.62, 0.6]) / np.linalg.norm([-0.5, -0.62, 0.6])  # from the top left (x right, y down)
DIRT = 0.58  # the cut's floor: the face's colour times this, dirt of age
EDGE_LIGHT = 1.4  # the rubbed edge, lighter than the cubes' (an icon is seen small)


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


def nail_render(work: Path, promo: Path, three: Path) -> Path:
    """The game's nail alone, standing, seen from the front and a little
    above, in plain white light (tools/promo/render.cjs)."""
    maps = {"Nail_Color": str(ROOT / "assets/maps/nail/Nail_Color.png"),
            "Nail_Normal": str(ROOT / "assets/maps/nail/Nail_Normal.png"),
            "Nail_Roughness": str(ROOT / "assets/maps/nail/Nail_Roughness.png")}
    mat = {"map": "Nail_Color", "normal": "Nail_Normal", "rough": "Nail_Roughness", "roughness": 1, "metalness": 0.75}
    lights = {"hemi": {"sky": [0.8, 0.8, 0.8], "ground": [0.35, 0.35, 0.35], "intensity": 0.8},
              "dir": [{"from": [-3, 5, 4], "color": [1, 1, 1], "intensity": 2.4}], "point": []}
    shot = {"name": "nail", "size": [SIZE, SIZE], "scale": 1, "exposure": 0.9, "envIntensity": 1.0,
            "camera": {"pos": [0, 1.6, 9], "target": [0, 0.2, 0], "fov": 30, "roll": 0}, "lights": lights,
            "objects": {"nail": {"place": {"up": [0, 1, 0], "right": [1, 0, 0], "anchor": [0, 0, 0],
                                           "at": [0, 0.85, 0], "scale": 1.12},
                                 "meshes": [{"mesh": "NailHead", "material": mat},
                                            {"mesh": "NailShank", "material": mat}]}},
            "passes": [{"name": "beauty", "show": ["nail"], "mode": "beauty"}]}
    out = work / "nail"
    out.mkdir(parents=True, exist_ok=True)
    job = {"three": str(three), "meshes": str(promo / "meshes.json"), "maps": maps, "out": str(out), "shots": [shot]}
    (work / "nail_job.json").write_text(json.dumps(job))
    subprocess.run(["node", str(RENDER), str(work / "nail_job.json")], check=True)
    return out / "nail-beauty.png"


# ---------------------------------------------------------------- the face


def material(mid: str, zoom: float, turn: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The middle of a material's slab top, filling the icon: its colour and
    its relief's slopes (x right, y down)."""
    top = cp.slab_top(mid)
    c, n = top["Color"], top["Normal"]
    h, w = c.shape[:2]
    s = int(min(h, w) * zoom)
    y0, x0 = (h - s) // 2, (w - s) // 2
    c = cv2.resize(np.ascontiguousarray(c[y0:y0 + s, x0:x0 + s]), (SIZE, SIZE), interpolation=cv2.INTER_CUBIC)
    n = cv2.resize(np.ascontiguousarray(n[y0:y0 + s, x0:x0 + s]), (SIZE, SIZE), interpolation=cv2.INTER_CUBIC)
    n = n * 2 - 1
    sx, sy = n[..., 0] / np.maximum(n[..., 2], 0.2), -n[..., 1] / np.maximum(n[..., 2], 0.2)  # +y up in the map
    for _ in range(turn % 4):
        c, sx, sy = np.rot90(c), np.rot90(-sy), np.rot90(sx)
    return np.clip(np.ascontiguousarray(c), 0, 1), np.ascontiguousarray(sx), np.ascontiguousarray(sy)


def chips(round_: bool, rng: np.random.Generator, scale: int) -> list[np.ndarray]:
    """A few pieces broken off the rim: shallow, jagged scallops longer
    along the edge than they are deep (at a square's corners, across the
    corner)."""
    spots = []  # x, y, the edge's direction there (radians), length along it
    if round_:
        for a in np.sort(rng.uniform(0, 2 * math.pi, int(rng.integers(5, 8)))):
            spots.append((0.5 + 0.497 * math.cos(a), 0.5 + 0.497 * math.sin(a), a + math.pi / 2,
                          rng.uniform(0.014, 0.03)))
    else:
        corner = 0.022  # where a rounded corner (radius 0.06) is furthest out
        for cx, cy, d in ((0, 0, -1), (1, 0, 1), (0, 1, 1), (1, 1, -1)):
            if rng.random() < 0.7:
                spots.append((abs(cx - corner), abs(cy - corner), d * math.pi / 4, rng.uniform(0.024, 0.04)))
        for _ in range(int(rng.integers(3, 6))):
            t = rng.uniform(0.15, 0.85)
            x, y, d = [(t, 0.004, 0.0), (0.996, t, math.pi / 2), (t, 0.996, 0.0), (0.004, t, math.pi / 2)][
                int(rng.integers(0, 4))]
            spots.append((x, y, d, rng.uniform(0.014, 0.028)))
    polys = []
    for x, y, d, length in spots:
        k = 9
        ang = np.linspace(0, 2 * math.pi, k, endpoint=False) + rng.uniform(-0.25, 0.25, k)
        along = length / 2 * rng.uniform(0.75, 1.0, k)
        across = length * rng.uniform(0.18, 0.3) * rng.uniform(0.7, 1.0, k)
        u, v = along * np.cos(ang), across * np.sin(ang)
        px = x + u * math.cos(d) - v * math.sin(d)
        py = y + u * math.sin(d) + v * math.cos(d)
        polys.append((np.stack([px, py], -1) * scale).round().astype(np.int32))
    return polys


def tile(round_: bool, seed: int) -> tuple[np.ndarray, np.ndarray]:
    """The tile's cover (anti-aliased, 0..1) and each pixel's distance in
    from its edge (a share of the icon)."""
    k = 4  # drawn this much bigger, then shrunk: smooth edges
    big = SIZE * k
    m = np.zeros((big, big), np.uint8)
    margin = 0.004 * big
    if round_:
        cv2.circle(m, (big // 2, big // 2), int(big / 2 - margin), 255, -1)
    else:
        r = int(0.06 * big)
        a, b = int(margin), int(big - margin)
        cv2.rectangle(m, (a + r, a), (b - r, b), 255, -1)
        cv2.rectangle(m, (a, a + r), (b, b - r), 255, -1)
        for cx, cy in ((a + r, a + r), (b - r, a + r), (a + r, b - r), (b - r, b - r)):
            cv2.circle(m, (cx, cy), r, 255, -1)
    rng = np.random.default_rng(seed)
    for poly in chips(round_, rng, big):
        cv2.fillPoly(m, [poly], 0)
    cover = cv2.resize(m.astype(np.float32) / 255, (SIZE, SIZE), interpolation=cv2.INTER_AREA)
    inside = (cover > 0.5).astype(np.uint8)
    g = cv2.distanceTransform(inside, cv2.DIST_L2, 5) / SIZE
    return cover, g


# ----------------------------------------------------------------- the cut


def placed(picture: Image.Image, box: tuple[float, float], centre: tuple[float, float]) -> tuple[np.ndarray, np.ndarray]:
    """A model's picture cropped to what it covers, scaled into the box
    (shares of the icon) and centred on `centre`: its cover and colour."""
    bbox = picture.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    m = picture.crop(bbox)
    k = min(box[0] * SIZE / m.width, box[1] * SIZE / m.height)
    m = m.resize((max(1, round(m.width * k)), max(1, round(m.height * k))), Image.LANCZOS)
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    canvas.alpha_composite(m, (round(centre[0] * SIZE - m.width / 2), round(centre[1] * SIZE - m.height / 2)))
    a = np.asarray(canvas, np.float32) / 255
    return a[..., 3], a[..., :3]


class Cut:
    """One shape cut into the face: its wall (0 on the face, 1 on the
    floor), its height (0 on the face, negative inside) and how far in from
    its wall each pixel is (px)."""

    def __init__(self, cover: np.ndarray, rgb: np.ndarray | None = None, depth: float = DEPTH, detail: float = 1.0):
        mask = (cover > 0.5).astype(np.uint8)
        self.mask = mask
        self.inside = cv2.distanceTransform(mask, cv2.DIST_L2, 5)
        self.wall = cv2.GaussianBlur(cover.astype(np.float32), (0, 0), 1.6)
        cushion = cp.smooth(0, 28, self.inside)
        floor = -depth + depth * 0.45 * cushion
        if rgb is not None and detail > 0:
            # the render's light and dark details as low relief: fine ones and broad ones
            lum = (rgb * [0.3, 0.59, 0.11]).sum(-1)
            lum = np.where(cover > 0.05, lum / np.maximum(cover, 0.05), 0).astype(np.float32)
            fine = lum - cv2.GaussianBlur(lum, (0, 0), 3.0)
            broad = cv2.GaussianBlur(lum, (0, 0), 3.0) - cv2.GaussianBlur(lum, (0, 0), 14.0)
            floor = floor + detail * (18 * fine + 14 * broad) * cushion
        self.height = self.wall * floor

    def keep_clear(self, other: "Cut") -> None:
        """Leave a strip of face standing round a later cut."""
        grown = cv2.dilate(other.mask, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * KEEP_OUT + 1,) * 2))
        clear = 1 - cv2.GaussianBlur(grown.astype(np.float32), (0, 0), 1.6)
        self.wall = self.wall * clear
        self.height = self.height * clear
        self.mask = self.mask * (clear > 0.5)


def cuts_of(layers: list[Cut]) -> list[Cut]:
    for i, low in enumerate(layers):
        for high in layers[i + 1:]:
            low.keep_clear(high)
    return layers


def etched(name: str, layers: list[Cut]) -> Image.Image:
    spec = ICONS[name]
    seed = zlib.crc32(name.encode()) & 0x7FFFFFFF
    wear_kind = cp.WEAR[spec["kind"]]
    colour, msx, msy = material(spec["material"], spec["zoom"], spec["turn"])
    cover, g = tile(spec["round"], seed)
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32)
    P = np.stack([(xx + 0.5) / SIZE * 2.2, (yy + 0.5) / SIZE * 2.2, np.zeros_like(xx)], -1)

    layers = cuts_of(layers)
    height = np.zeros((SIZE, SIZE), np.float32)
    wall = np.zeros((SIZE, SIZE), np.float32)
    nook = np.zeros((SIZE, SIZE), np.float32)  # the floor's corners, by its walls
    for cut in layers:
        height += cut.height
        wall = np.maximum(wall, cut.wall)
        nook = np.maximum(nook, cut.wall * cp.smooth(10, 0, cut.inside))
    any_cut = (wall > 0.5).astype(np.uint8)
    outside_cut = cv2.distanceTransform(1 - any_cut, cv2.DIST_L2, 5)

    # the rim's bevel (a quarter round)
    t = np.clip(1 - g / BEVEL_W, 0, 1)
    height = height - BEVEL * (1 - np.sqrt(np.clip(1 - t * t, 0, 1)))
    height = height.astype(np.float32)
    gx = cv2.Sobel(height, cv2.CV_32F, 1, 0, ksize=3) / 8
    gy = cv2.Sobel(height, cv2.CV_32F, 0, 1, ksize=3) / 8

    # the cubes' wear (cubepaint.paint), in from the tile's edge
    reach = wear_kind["reach"] * 0.45 * (0.35 + 1.3 * cp.fbm(P, 3.0, seed))
    wear = cp.smooth(reach, reach * 0.35, g) * (0.65 + 0.35 * cp.fbm(P, 11.0, seed + 5))
    band = cp.smooth(reach * 0.9, reach * 1.6, g) * cp.smooth(reach * 3.2, reach * 1.8, g)
    grime = wear_kind["grime"] * band * (0.5 + cp.fbm(P, 5.0, seed + 23, 2))
    # the lip of the cut rubbed too, here and there
    lip = np.clip(np.exp(-outside_cut / 5.0) * (1 - wall) * (0.4 + cp.fbm(P, 14.0, seed + 61)), 0, 1)

    flat = (1 - 0.6 * wear) * (1 - 0.7 * wall)  # the face's own relief: rubbed flatter, cut away in the cut
    n = np.stack([-gx + msx * flat, -gy + msy * flat, np.ones_like(gx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    shade = (n @ LIGHT) / LIGHT[2]

    c = colour * (1 - grime[..., None])
    rubbed = cp.worn(c, dict(wear_kind, light=min(0.9, wear_kind["light"] * EDGE_LIGHT)))
    c = c + (rubbed - c) * np.clip(wear + 0.6 * lip, 0, 1)[..., None]
    dirt = c * DIRT * (0.9 + 0.2 * cp.fbm(P, 9.0, seed + 71, 2))[..., None]
    c = c + (dirt - c) * (0.85 * wall)[..., None]
    c = c * (1 - 0.12 * nook)[..., None]
    c = c * (0.55 + 0.45 * shade[..., None])
    rgba = np.concatenate([np.clip(c, 0, 1), cover[..., None]], -1)
    img = Image.fromarray((rgba * 255).round().astype(np.uint8), "RGBA")
    return img.resize((OUT_SIZE, OUT_SIZE), Image.LANCZOS)


# ------------------------------------------------------------- the shapes


def arrow_cover() -> np.ndarray:
    """A thick arrow most of the way round the middle, its head at the top
    right pointing on round."""
    k = 4
    big = SIZE * k
    cx, cy, r, w = 0.5 * big, 0.5 * big, 0.385 * big, 0.08 * big
    a0, a1 = math.radians(-52), math.radians(232)  # screen angles, clockwise from +x
    outer, inner = [], []
    for t in np.linspace(a0, a1, 160):
        outer.append((cx + (r + w / 2) * math.cos(t), cy + (r + w / 2) * math.sin(t)))
        inner.append((cx + (r - w / 2) * math.cos(t), cy + (r - w / 2) * math.sin(t)))
    band = outer + inner[::-1]
    t = a0
    tip_t = t - math.radians(17)
    tip = (cx + r * math.cos(tip_t), cy + r * math.sin(tip_t))
    hw = w * 1.15
    head = [(cx + (r + hw) * math.cos(t), cy + (r + hw) * math.sin(t)), tip,
            (cx + (r - hw) * math.cos(t), cy + (r - hw) * math.sin(t))]
    m = Image.new("L", (big, big), 0)
    d = ImageDraw.Draw(m)
    d.polygon(band, fill=255)
    d.polygon(head, fill=255)
    return np.asarray(m.resize((SIZE, SIZE), Image.LANCZOS), np.float32) / 255


def hex_rgb(h: str) -> np.ndarray:
    return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], float)


def fitted(model: Image.Image, box_w: float, box_h: float, centre: tuple[float, float]) -> tuple[Image.Image, tuple]:
    """The model cropped to what it covers and scaled into the box (shares
    of the icon), centred on `centre`. Returns it and its top-left."""
    bbox = model.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    m = model.crop(bbox)
    k = min(box_w * SIZE / m.width, box_h * SIZE / m.height)
    m = m.resize((max(1, round(m.width * k)), max(1, round(m.height * k))), Image.LANCZOS)
    return m, (round(centre[0] * SIZE - m.width / 2), round(centre[1] * SIZE - m.height / 2))


def inked(model: Image.Image, at: tuple, width: int) -> Image.Image:
    """A dark line round the model's outline, under it, and only outside
    it: see-through glass shows the background, not the line, so a bottle
    gets no dark ring inside its edge."""
    a = Image.new("L", (SIZE, SIZE), 0)
    a.paste(model.getchannel("A"), at)
    covered = a.point(lambda v: 255 if v > 8 else 0)
    line = a.filter(ImageFilter.MaxFilter(width * 2 + 1)).filter(ImageFilter.GaussianBlur(1.2))
    line = ImageChops.subtract(line, covered.filter(ImageFilter.GaussianBlur(0.8)))
    ink = Image.new("RGBA", (SIZE, SIZE), INK + (0,))
    ink.putalpha(line.point(lambda v: int(v * 0.92)))
    return ink


def two_x(font: Path) -> Image.Image:
    """"2x" in flat gold with a dark line, tipped a little, low on the right."""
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
    gold = Image.new("RGBA", (SIZE, SIZE), tuple(int(v) for v in hex_rgb(GOLD_FLAT)) + (0,))
    gold.putalpha(layer)
    out.alpha_composite(gold)
    moved = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    moved.alpha_composite(out, (round(0.2 * SIZE), round(0.24 * SIZE)))
    return moved


def on_material(name: str, model: Image.Image, box: tuple[float, float], centre=(0.5, 0.52),
                over: Image.Image | None = None) -> Image.Image:
    """The model, inked, on its material's face (the whole square)."""
    spec = ICONS[name]
    colour, _, _ = material(spec["material"], spec["zoom"], spec["turn"])
    icon = Image.fromarray((colour * 255).round().astype(np.uint8), "RGB").convert("RGBA")
    m, at = fitted(model, box[0], box[1], centre)
    icon.alpha_composite(inked(m, at, round(0.008 * SIZE)))
    icon.alpha_composite(m, at)
    if over is not None:
        icon.alpha_composite(over)
    return icon.convert("RGB").resize((OUT_SIZE, OUT_SIZE), Image.LANCZOS)


def turned(picture: Image.Image, degrees: float) -> Image.Image:
    return picture.rotate(degrees, resample=Image.BICUBIC, expand=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("work", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--promo", type=Path, required=True, help="tools/promo/meshes.py's work folder")
    ap.add_argument("--three", type=Path, required=True, help="the three package")
    ap.add_argument("--font", type=Path, required=True, help="a TrueType font for 2x")
    ap.add_argument("--reuse", action="store_true", help="keep renders already in WORK")
    ap.add_argument("--only", nargs="*", help="draw only these icons")
    a = ap.parse_args()
    a.work.mkdir(parents=True, exist_ok=True)
    a.out.mkdir(parents=True, exist_ok=True)
    os.environ.setdefault("NODE_PATH", subprocess.run(["npm", "root", "-g"], capture_output=True,
                                                      text=True).stdout.strip())
    want = set(a.only or ICONS)
    sm = stall()
    crate, crate_potions = sm.crate_pack()
    chest, chest_potions = sm.chest_pack()
    models = {
        # name: (model, potions, toward, fov)
        "pass_vip": (sm.crown(), None, (0, 0.42, 1), 22),
        "pass_money": (money_heap(sm), None, (0.15, 0.62, 1), 22),
        "pass_brew": (sm.flask(), None, (0.12, 0.18, 1), 22),
        "pass_stock": (sm.mini_stall(), None, (0.35, 0.3, 1), 22),
        "product_starter": (crate, crate_potions, (-0.22, 0.5, 1), 22),
        "product_forger": (chest, chest_potions, (0.22, 0.5, 1), 22),
    }
    pictures = {}
    for name, (made, potions, toward, fov) in models.items():
        if name not in want:
            continue
        path = a.work / name / "model.png"
        if not (a.reuse and path.exists()):
            print("render", name)
            path = shop_render(sm, a.work, name, made, potions, toward, fov)
        pictures[name] = Image.open(path).convert("RGBA")
    if "product_revive" in want:
        path = a.work / "nail" / "nail-beauty.png"
        if not (a.reuse and path.exists()):
            print("render nail")
            path = nail_render(a.work, a.promo, a.three)
        pictures["product_revive"] = Image.open(path).convert("RGBA")

    # name: (box (w, h), centre), as shares of the icon. The packs fill
    # their square nearly to its edge; the passes as much of it as the
    # store's round crop of them leaves
    flat = {
        "pass_vip": ((0.78, 0.7), (0.5, 0.52)),
        "pass_money": ((0.8, 0.66), (0.47, 0.49)),
        "pass_brew": ((0.62, 0.84), (0.5, 0.5)),
        "pass_stock": ((0.7, 0.63), (0.5, 0.52)),
        "product_starter": ((0.92, 0.88), (0.5, 0.51)),
        "product_forger": ((0.93, 0.88), (0.5, 0.51)),
    }
    wrote = []
    for name in ICONS:
        if name not in want:
            continue
        print("draw", name)
        if name == "product_revive":
            # the arrow, then the nail tipped over inside it (last on top)
            cuts = [Cut(arrow_cover(), depth=DEPTH * 1.1),
                    Cut(*placed(turned(pictures[name], -32), (0.41, 0.5), (0.5, 0.51)))]
            img = etched(name, cuts)
        else:
            box, centre = flat[name]
            over = two_x(a.font) if name == "pass_money" else None
            img = on_material(name, pictures[name], box, centre, over=over)
        img.save(a.out / f"{name}.png")
        wrote.append(name)
    print("wrote", ", ".join(f"{name}.png" for name in wrote), "to", a.out)


if __name__ == "__main__":
    main()
