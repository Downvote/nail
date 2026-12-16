#!/usr/bin/env python3
"""The Daily Wheel's texture atlas (request: "Make the spin wheel look
better with actual texture and a model"). One 1024 px image the wheel's
meshes (tools/wheel/wheel.py) all wear:

  face      the wheel's front, painted whole: twelve lacquered slices in
            the UI reference's colours (tools/ui_art/refs/wheel.webp): the
            rarest prize's slice gold, then round from it plum, purple, red
            and teal as the reference has them, the wood's grain faint under
            the lacquer, shaded darker toward the rim; between the slices,
            brass lines inlaid flush with the paint, from the hub to the rim
            (request: "the seperators should be part of the wheel texture
            instead of being raised")
  wood      long-grain planks (the menus' wood, assets/textures/UiWood.png),
            seamless along the grain so a ring can wear it all the way round
  wooddark  the same in the darker wood (UiWoodDark.png)
  brass     polished brass: soft mottling, no brushed streaks
  brassold  darker, older brass
  red       red lacquer over wood grain (the pointer)
  iron      dark iron
  bulb      an unlit bulb's frosted glass, seen from the front
  hub       the hub's brass cap with a raised star, seen from the front
  endgrain  plain cut wood
  white     flat white

Each cell's UVs come from `uv` (v up, as the FBX wants them). The face's
UVs come from `face_uv`: a point (x, y) in studs on the wheel's front, with
the face's radius `FACE_RADIUS`, the wheel unturned (slice 1 from the top
clockwise to 30 degrees, as Shared.Logic.Wheel counts them).

    python3 tools/wheel/wheel_atlas.py            # writes tools/wheel/wheel_atlas.png

Needs numpy and Pillow.
"""

from __future__ import annotations

import re
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = HERE / "wheel_atlas.png"
TEXTURES = ROOT / "assets" / "textures"
CONFIG = ROOT / "src" / "shared" / "Config.luau"

SIZE = 1024
FACE_RADIUS = 3.0  # studs: the face's radius in tools/wheel/wheel.py
FACE_CENTRE, FACE_PX = 320, 300  # the face's middle and radius in atlas px
FACE_BOX = (0, 0, 640)  # x, y, size
DIVIDER_PX = 6.5  # the brass between the slices, atlas px across (about 0.065 studs)

# cells: name -> (x, y, w, h, pad), y from the top
CELLS = {
    "wood": (640, 0, 384, 160, 8),
    "wooddark": (640, 160, 384, 160, 8),
    "brass": (640, 320, 192, 192, 10),
    "brassold": (832, 320, 192, 192, 10),
    "red": (640, 512, 192, 192, 10),
    "iron": (832, 512, 192, 192, 10),
    "bulb": (640, 704, 192, 192, 6),
    "hub": (832, 704, 192, 192, 6),
    "endgrain": (0, 640, 192, 192, 10),
    "white": (192, 640, 64, 64, 8),
}
WRAP = {"wood", "wooddark"}  # seamless along u


def uv(name: str, u, v) -> np.ndarray:
    """Atlas UVs of (u, v) in 0..1 across cell `name`'s inside (v up), as
    the FBX wants them (v from the bottom of the image)."""
    x, y, w, h, pad = CELLS[name]
    u, v = np.asarray(u, float), np.asarray(v, float)
    px = x + pad + u * (w - 2 * pad)
    py = y + pad + (1 - v) * (h - 2 * pad)
    return np.stack([px / SIZE, 1 - py / SIZE], axis=-1)


def face_uv(x, y) -> np.ndarray:
    """Atlas UVs of the point (x, y) studs on the wheel's front (y up)."""
    x, y = np.asarray(x, float), np.asarray(y, float)
    k = FACE_PX / FACE_RADIUS
    px = FACE_BOX[0] + FACE_CENTRE + x * k
    py = FACE_BOX[1] + FACE_CENTRE - y * k
    return np.stack([px / SIZE, 1 - py / SIZE], axis=-1)


# ------------------------------------------------------------------ the prizes


# the slices' lacquer after the UI reference: the rarest prize's slice
# gold, then clockwise from it the reference's own order of colours
# (Screens.WheelPage paints its flat wheel the same)
GOLD_SLICE = "#d4921c"
SLICE_ORDER = ["#6b2360", "#4b2c78", "#8c2830", "#0c7466", "#8c2830", "#4b2c78", "#0c7466", "#8c2830",
               "#6b2360", "#0c7466", "#8c2830"]


def segments() -> list[dict]:
    """Config.WHEEL.segments in order, each with its tier and its slice's
    colour (GOLD_SLICE for the first of the highest tier, then SLICE_ORDER
    clockwise from it)."""
    text = CONFIG.read_text()
    tiers = {}
    block = text[text.index("Config.POTION_TIERS = {"):]
    block = block[:block.index("}\n")]
    for order, colour in re.findall(r"order = (\d+),.*?color = \"(#[0-9A-Fa-f]{6})\"", block):
        tiers[int(order)] = colour
    wheel = text[text.index("Config.WHEEL = {"):]
    wheel = wheel[wheel.index("segments = {"):wheel.index("} :: { Types.WheelSegment }")]
    out = []
    for potion in re.findall(r"potion = \"([a-z]+\d)\"", wheel):
        tier = int(potion[-1])
        out.append({"potion": potion, "tier": tier, "tierColour": tiers[tier]})
    assert len(out) >= 2 and len(tiers) >= 6, (len(out), tiers)
    top = max(range(len(out)), key=lambda i: (out[i]["tier"], -i))
    for k in range(len(out)):
        i = (top + k) % len(out)
        out[i]["colour"] = GOLD_SLICE if k == 0 else SLICE_ORDER[(k - 1) % len(SLICE_ORDER)]
    return out


# ------------------------------------------------------------------ helpers


def rgb(hexstr: str) -> np.ndarray:
    h = hexstr.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], float) / 255


def load(name: str) -> np.ndarray:
    return np.asarray(Image.open(TEXTURES / f"{name}.png").convert("RGB"), float) / 255


def luma(img: np.ndarray) -> np.ndarray:
    return img @ np.array([0.3, 0.59, 0.11])


def smooth_noise(h: int, w: int, period: float, seed: int, wrap_x: bool = False) -> np.ndarray:
    """Value noise in 0..1, features about `period` px apart."""
    rng = np.random.default_rng(seed)
    gx, gy = int(np.ceil(w / period)) + 2, int(np.ceil(h / period)) + 2
    if wrap_x:
        gx = max(2, int(round(w / period)))
    grid = rng.random((gy, gx))
    ys, xs = np.arange(h) / period, np.arange(w) / period
    if wrap_x:
        xs = np.arange(w) * gx / w
    y0, x0 = np.floor(ys).astype(int), np.floor(xs).astype(int)
    fy, fx = ys - y0, xs - x0
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    x1 = (x0 + 1) % gx if wrap_x else x0 + 1
    if wrap_x:
        x0 = x0 % gx
    a = grid[y0][:, x0]
    b = grid[y0][:, x1]
    c = grid[y0 + 1][:, x0]
    d = grid[y0 + 1][:, x1]
    top = a + (b - a) * fx[None, :]
    bot = c + (d - c) * fx[None, :]
    return top + (bot - top) * fy[:, None]


def fbm(h: int, w: int, period: float, seed: int, octaves: int = 3, wrap_x: bool = False) -> np.ndarray:
    total, amp, norm = np.zeros((h, w)), 1.0, 0.0
    for o in range(octaves):
        total += amp * smooth_noise(h, w, period / 2 ** o, seed + o, wrap_x)
        norm += amp
        amp *= 0.5
    return total / norm


def seamless_u(img: np.ndarray) -> np.ndarray:
    """The image made to wrap across u: blended with itself turned half way
    round, the blend weighted to the original in the middle."""
    w = img.shape[1]
    t = np.sin(np.pi * (np.arange(w) + 0.5) / w) ** 2
    return img * t[None, :, None] + np.roll(img, w // 2, axis=1) * (1 - t[None, :, None])


def put(atlas: np.ndarray, name: str, inner: np.ndarray) -> None:
    """Puts a cell's inside, padded round with its own edges (wrapped
    across u for the seamless cells)."""
    x, y, w, h, pad = CELLS[name]
    iw, ih = w - 2 * pad, h - 2 * pad
    img = np.asarray(Image.fromarray((np.clip(inner, 0, 1) * 255).astype(np.uint8)).resize((iw, ih), Image.LANCZOS),
                     float) / 255
    if name in WRAP:
        img = np.concatenate([img[:, -pad:], img, img[:, :pad]], axis=1)
    else:
        img = np.pad(img, ((0, 0), (pad, pad), (0, 0)), mode="edge")
    img = np.pad(img, ((pad, pad), (0, 0), (0, 0)), mode="edge")
    atlas[y:y + h, x:x + w] = img


# ------------------------------------------------------------------ cells


def wood_cell(src: str, seed: int) -> np.ndarray:
    img = load(src)[64:64 + 200, :, :]  # a band of planks, grain along x
    img = seamless_u(img)
    lift = fbm(img.shape[0], img.shape[1], 120, seed, wrap_x=True)
    return img * (0.94 + 0.12 * lift)[..., None]


def brass_cell(base: str, seed: int, dark: float = 1.0) -> np.ndarray:
    n = 192
    mott = fbm(n, n, 70, seed)
    yy, xx = np.mgrid[0:n, 0:n] / n
    light = 1.06 - 0.16 * (0.6 * yy + 0.4 * xx)  # brighter toward the top left
    col = rgb(base) * dark
    return col[None, None, :] * (light * (0.9 + 0.18 * mott))[..., None]


def lacquer_cell(base: str, seed: int) -> np.ndarray:
    grain = luma(load("UiWood")[100:292, 100:292])
    g = grain / grain.mean()
    mott = fbm(192, 192, 80, seed)
    k = (0.82 + 0.2 * np.clip(g, 0.5, 1.5)) * (0.93 + 0.12 * mott)
    return rgb(base)[None, None, :] * k[..., None]


def iron_cell(seed: int) -> np.ndarray:
    mott = fbm(192, 192, 60, seed)
    return rgb("#4a4440")[None, None, :] * (0.85 + 0.3 * mott)[..., None]


def bulb_cell() -> np.ndarray:
    n = 192
    yy, xx = (np.mgrid[0:n, 0:n] + 0.5) / n * 2 - 1
    r = np.hypot(xx, yy)
    inner, outer = rgb("#ffe7a0"), rgb("#a8661a")  # a polished gold stud
    t = np.clip(r, 0, 1) ** 1.4
    col = inner * (1 - t[..., None]) + outer * t[..., None]
    # a soft highlight up and to the left
    h = np.exp(-((xx + 0.35) ** 2 + (yy + 0.4) ** 2) / 0.04)
    col = col + (rgb("#fff6e0") - col) * (0.85 * h)[..., None]
    return col


def star_mask(n: int, points: int = 5, outer: float = 0.5, inner: float = 0.22) -> np.ndarray:
    """A soft-edged star, 1 inside, in an n px square (radius 1 = half the
    square)."""
    yy, xx = (np.mgrid[0:n, 0:n] + 0.5) / n * 2 - 1
    ang = np.arctan2(xx, -yy)  # from the top, clockwise
    r = np.hypot(xx, yy)
    seg = 2 * np.pi / points
    a = np.abs(((ang + seg / 2) % seg) - seg / 2) / (seg / 2)  # 0 at a point, 1 between
    # the star's edge radius along each direction: straight sides between
    # point and notch
    edge = 1 / ((1 - a) / outer + a / inner)
    return np.clip((edge - r) * n * 0.25 + 0.5, 0, 1)


def hub_cell() -> np.ndarray:
    n = 192
    yy, xx = (np.mgrid[0:n, 0:n] + 0.5) / n * 2 - 1
    r = np.hypot(xx, yy)
    base = rgb("#d9a44a")
    shade = 1.12 - 0.35 * np.clip(r, 0, 1) ** 2 - 0.12 * (xx + yy) * 0.5
    col = base[None, None, :] * shade[..., None]
    star = star_mask(n, outer=0.52, inner=0.23)
    # raised: lit on its upper left edges, shaded on the lower right
    sx = np.roll(star, -3, axis=1) - np.roll(star, 3, axis=1)
    sy = np.roll(star, -3, axis=0) - np.roll(star, 3, axis=0)
    emboss = -(sx + sy) * 0.5
    col = col * (1 + 0.1 * star)[..., None]
    col = col + 0.28 * np.clip(emboss, 0, 1)[..., None] - 0.22 * np.clip(-emboss, 0, 1)[..., None]
    # a darker groove round the rim of the cap
    groove = np.exp(-((r - 0.86) / 0.035) ** 2)
    col = col * (1 - 0.3 * groove)[..., None]
    return col


def endgrain_cell(seed: int) -> np.ndarray:
    wood = load("UiWood")
    mean = wood.reshape(-1, 3).mean(0)
    mott = fbm(192, 192, 50, seed)
    return mean[None, None, :] * (0.9 + 0.2 * mott)[..., None]


# ------------------------------------------------------------------ the face

WOOD_DARK = rgb("#3a1e16")


def paint_face(segs: list[dict]) -> np.ndarray:
    n = FACE_BOX[2]
    count = len(segs)
    width = 360 / count
    yy, xx = np.mgrid[0:n, 0:n] + 0.5
    x = (xx - FACE_CENTRE) / FACE_PX  # face radii, y up
    y = (FACE_CENTRE - yy) / FACE_PX
    r = np.hypot(x, y)
    theta = np.degrees(np.arctan2(x, y)) % 360  # from the top, clockwise
    index = np.minimum((theta // width).astype(int), count - 1)
    local = theta - index * width  # degrees into the slice
    # the grain: the menu wood, its planks running out from the middle,
    # each slice cut from its own place in the board
    wood = luma(load("UiWood"))
    wood = wood / wood.mean()
    rng = np.random.default_rng(7)
    offs = rng.integers(40, 150, size=(count, 2))
    along = r * FACE_PX * 1.15
    across = np.radians(local - width / 2) * r * FACE_PX * 1.15
    sx = np.clip(along + offs[index, 0], 0, wood.shape[1] - 1).astype(int)
    sy = np.clip(across + 256 + (offs[index, 1] - 95), 0, wood.shape[0] - 1).astype(int)
    grain = np.clip(wood[sy, sx], 0.55, 1.45)

    tint = np.array([rgb(s["colour"]) for s in segs])
    base = tint * 0.92 + WOOD_DARK * 0.08
    col = base[index]
    # the grain only faint under the lacquer
    col = col * (0.88 + 0.13 * grain)[..., None]
    # a soft broad mottle so no slice is one flat colour
    mott = fbm(n, n, 140, 11)
    col = col * (0.94 + 0.1 * mott)[..., None]
    # lighter toward the middle, darker toward the rim
    col = col * (1.1 - 0.22 * np.clip(r, 0, 1.1) ** 2)[..., None]
    # under the rim
    rim = 1 - 0.38 * np.exp(-np.clip(1 - r, 0, None) * FACE_PX / 9)
    col = col * rim[..., None]
    # brass inlaid between the slices, flush with the paint: a strip
    # DIVIDER_PX wide (antialiased), a touch brighter down its middle, its
    # brass mottled along its length, and a faint dark seam either side
    # where it meets the wood; from under the hub cap out under the rim
    edge = np.radians(np.minimum(local, width - local))
    d = np.sin(edge) * r * FACE_PX  # px to the nearest slice edge
    half = DIVIDER_PX / 2
    cover = np.clip(half + 0.5 - d, 0, 1) * (r > 0.18)
    across = np.clip(d / half, 0, 1)
    brass = rgb("#d7a24e") * (1.06 - 0.16 * across**2)[..., None]
    brass = brass * (0.95 + 0.08 * fbm(n, n, 60, 12))[..., None]
    seam = np.exp(-(((d - half - 0.9) / 1.0) ** 2)) * (r > 0.18)
    col = col * (1 - 0.22 * seam)[..., None]
    col = col + (brass - col) * (0.92 * cover)[..., None]
    return col


def build() -> np.ndarray:
    atlas = np.zeros((SIZE, SIZE, 3))
    atlas[:] = rgb("#3a1e16")
    fx, fy, fs = FACE_BOX
    atlas[fy:fy + fs, fx:fx + fs] = paint_face(segments())
    put(atlas, "wood", wood_cell("UiWood", 3))
    put(atlas, "wooddark", wood_cell("UiWoodDark", 4))
    put(atlas, "brass", brass_cell("#e3ad52", 5))
    put(atlas, "brassold", brass_cell("#b88232", 6, 0.92))
    put(atlas, "red", lacquer_cell("#b8322c", 8))
    put(atlas, "iron", iron_cell(9))
    put(atlas, "bulb", bulb_cell())
    put(atlas, "hub", hub_cell())
    put(atlas, "endgrain", endgrain_cell(10))
    put(atlas, "white", np.ones((48, 48, 3)))
    return atlas


def main() -> None:
    atlas = build()
    Image.fromarray((np.clip(atlas, 0, 1) * 255).round().astype(np.uint8)).save(OUT)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
