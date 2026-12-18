#!/usr/bin/env python3
"""Cut the static icons out of the UI reference images and clean them up.

The menus' flat icons (coin, tab icons, header badges, stat icons, rarity
gems...) are taken from the reference screenshots the screens were built
from: each is cut out of its reference, its background keyed out to
transparency (with the colour fringe taken back out of the soft edge), given
a thin dark outline so it reads on any panel, sharpened and saved square in
assets/icons/<name>.png. tools/icons/icons.cjs packs them into the icon
atlas as fixed-colour cells (or tinted ones, for "tint" icons).

Usage (from the repo root):
    python3 tools/icons/crop_refs.py <reference dir> [--sheet out.png]

<reference dir> holds the six references under these names: train.png,
profile.png, hammers.png, history.png, collection.png, materials.png
(1672 x 941). Needs numpy, scipy and Pillow.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "icons"
WORK = 4  # working resolution, times the reference's

# name: (reference, generous box x0 y0 x1 y1, options)
#   mode   "key" (default): key out the background, sampled round the box
#          "disc": keep a round badge whole (cx, cy, r in the box's coords)
#          "warm": keep the warm, bright pixels (gold art over a busy scene)
#          "desat": keep the dark and pale pixels (art on a saturated button)
#   cell   the saved size in px (square)
#   tint   saved white-ish, to be tinted in game (else fixed colours)
#   outline  dark outline width at reference scale (default 1.1; 0 for none)
#   keep   "all" keeps every keyed blob, else only the ones touching the biggest
# made by their own tools, so never cut over here
OWN = {"coin"}  # tools/icons/coin_cut.py

ICONS: dict[str, tuple[str, tuple[int, int, int, int], dict]] = {
    # the sub-tab bar
    "tabHammer": ("history", (283, 29, 337, 75), {"cell": 96}),
    "tabCubes": ("hammers", (575, 22, 632, 72), {"cell": 96}),
    "tabClock": ("hammers", (855, 22, 905, 72), {"cell": 96, "keep": "all"}),
    "tabChest": ("hammers", (1143, 22, 1202, 70), {"cell": 96}),
    # the coin (not cut here any more: tools/icons/coin_cut.py makes it from
    # the user's own coin picture; kept so icons.json still lists it)
    "coin": ("profile", (870, 645, 948, 720), {"cell": 128}),
    # header badges
    "badgeAnvil": ("hammers", (48, 68, 152, 162), {"mode": "warm", "cell": 128, "keep": "all"}),
    "badgeClock": ("history", (58, 102, 162, 204), {"mode": "disc", "cell": 128}),
    "badgeCube": ("collection", (90, 88, 190, 186), {"mode": "disc", "cell": 128}),
    "badgeCubes": ("materials", (54, 92, 154, 190), {"mode": "disc", "cell": 128}),
    "badgeProfile": ("profile", (474, 96, 546, 166), {"cell": 112}),
    "crossedHammers": ("profile", (810, 154, 860, 202), {"cell": 112, "t0": 0.16, "t1": 0.38}),
    # the Hammers tab's left panel
    "tag": ("hammers", (52, 188, 102, 238), {"cell": 96}),
    "checkGreen": ("hammers", (56, 285, 95, 322), {"cell": 80}),
    "starGold": ("hammers", (55, 320, 95, 360), {"cell": 80}),
    "clockGold": ("hammers", (56, 358, 95, 396), {"cell": 80}),
    "layers": ("hammers", (52, 410, 102, 460), {"cell": 96}),
    "gemCommon": ("hammers", (98, 461, 130, 490), {"cell": 56}),
    "gemUncommon": ("hammers", (98, 491, 130, 520), {"cell": 56}),
    "gemRare": ("hammers", (98, 521, 130, 550), {"cell": 56}),
    "gemEpic": ("hammers", (98, 551, 130, 580), {"cell": 56}),
    "gemLegendary": ("hammers", (98, 582, 130, 611), {"cell": 56}),
    "gemMythic": ("hammers", (98, 612, 130, 642), {"cell": 56}),
    "gemCosmic": ("hammers", (98, 643, 130, 672), {"cell": 56}),
    "gemTranscendent": ("hammers", (98, 674, 130, 703), {"cell": 56}),
    "checkCircle": ("hammers", (52, 748, 108, 804), {"cell": 96}),
    # the grid
    "search": ("hammers", (386, 195, 430, 236), {"cell": 80}),
    "chevronDown": ("hammers", (1022, 200, 1056, 230), {"cell": 56}),
    "starOutline": ("hammers", (502, 258, 542, 296), {"cell": 72}),
    "starCard": ("hammers", (850, 258, 890, 296), {"cell": 72}),
    "arrowLeft": ("collection", (900, 735, 935, 775), {"cell": 64}),
    "arrowRight": ("collection", (1225, 735, 1262, 775), {"cell": 64}),
    # the selected hammer
    "material": ("hammers", (1378, 328, 1416, 360), {"cell": 64}),
    "chance": ("hammers", (1378, 360, 1416, 392), {"cell": 64}),
    "owned": ("hammers", (1378, 392, 1416, 424), {"cell": 64}),
    "statPower": ("hammers", (1112, 480, 1160, 530), {"cell": 80}),
    "statLuck": ("hammers", (1255, 472, 1300, 518), {"cell": 80}),
    "statSpeed": ("hammers", (1390, 472, 1432, 520), {"cell": 80}),
    "statGain": ("hammers", (1518, 470, 1564, 520), {"cell": 80}),
    "effectSparkle": ("hammers", (1145, 610, 1212, 685), {"cell": 112, "keep": "all"}),
    # Training
    "titleHammer": ("train", (544, 40, 622, 114), {"cell": 112, "t0": 0.22, "t1": 0.42}),
    "statBolt": ("train", (448, 550, 515, 625), {"cell": 112}),
    "statBars": ("train", (878, 550, 950, 620), {"cell": 112}),
    "play": ("train", (588, 697, 664, 780), {"cell": 112, "mode": "desat", "outline": 0}),
    # Profile
    "arrowDown": ("profile", (480, 405, 545, 475), {"cell": 112}),
    "starBig": ("profile", (868, 405, 948, 478), {"cell": 112}),
    "sparkleGold": ("profile", (475, 520, 552, 598), {"cell": 112, "keep": "all"}),
    "hammerGold": ("profile", (868, 522, 948, 596), {"cell": 112}),
    "chestGold": ("profile", (472, 645, 552, 720), {"cell": 112}),
    # Run History
    "clockRow": ("history", (116, 333, 170, 383), {"cell": 80}),
    "hammerFind": ("history", (1174, 330, 1230, 385), {"cell": 80, "tint": True}),
    # Collection
    "chestWhite": ("collection", (206, 232, 254, 274), {"cell": 80, "t0": 0.14, "t1": 0.34}),
}


def load(ref_dir: Path, name: str) -> np.ndarray:
    im = Image.open(ref_dir / f"{name}.png").convert("RGB")
    return np.asarray(im).astype(np.float32) / 255


def upscale(a: np.ndarray, k: int) -> np.ndarray:
    im = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
    im = im.resize((im.width * k, im.height * k), Image.BICUBIC)
    return np.asarray(im).astype(np.float32) / 255


def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def border_bg(rgb: np.ndarray) -> np.ndarray:
    ring = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
    return np.median(ring, axis=0)


def key_alpha(rgb: np.ndarray, opts: dict) -> np.ndarray:
    mode = opts.get("mode", "key")
    h, w, _ = rgb.shape
    if mode == "disc":
        cx, cy, r = opts.get("circle", (w / 2, h / 2, min(w, h) / 2 - WORK * 2))
        yy, xx = np.mgrid[0:h, 0:w]
        d = np.hypot(xx - cx, yy - cy)
        return np.clip(r - d + 0.5, 0, 1)
    if mode == "warm":
        r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
        warm = (r + g) / 2 - b
        bright = np.maximum(r, g)
        a = smoothstep(0.28, 0.45, warm) * smoothstep(0.45, 0.7, bright)
        return a
    if mode == "desat":
        # dark and pale art on a bright, saturated button
        mx, mn = rgb.max(-1), rgb.min(-1)
        sat = (mx - mn) / np.maximum(mx, 1e-3)
        return np.maximum(1 - smoothstep(0.3, 0.55, sat), 1 - smoothstep(0.35, 0.6, mx))
    bg = border_bg(rgb)
    d = np.sqrt(((rgb - bg) ** 2).sum(-1))
    return smoothstep(opts.get("t0", 0.09), opts.get("t1", 0.3), d)


def keep_main(alpha: np.ndarray, opts: dict) -> np.ndarray:
    if opts.get("keep") == "all":
        return alpha
    solid = alpha > 0.5
    labels, n = ndimage.label(ndimage.binary_dilation(solid, iterations=WORK))
    if n <= 1:
        return alpha
    sizes = ndimage.sum(solid, labels, range(1, n + 1))
    big = int(np.argmax(sizes)) + 1
    keep = ndimage.binary_dilation(labels == big, iterations=WORK)
    return alpha * keep


def decontaminate(rgb: np.ndarray, alpha: np.ndarray, bg: np.ndarray) -> np.ndarray:
    a = np.clip(alpha, 1e-3, 1)[..., None]
    fg = bg + (rgb - bg) / a
    fg = np.clip(fg, 0, 1)
    # fully keyed pixels keep their colour
    return np.where(alpha[..., None] > 0.98, rgb, fg)


def outline(rgb: np.ndarray, alpha: np.ndarray, width: float) -> tuple[np.ndarray, np.ndarray]:
    if width <= 0:
        return rgb, alpha
    px = max(1, int(round(width * WORK)))
    grown = ndimage.grey_dilation(alpha, footprint=disk(px))
    grown = ndimage.gaussian_filter(grown, WORK * 0.35)
    ink = np.array([0.13, 0.07, 0.04])
    a_out = alpha + grown * (1 - alpha)
    w_fg = alpha / np.maximum(a_out, 1e-3)
    rgb_out = rgb * w_fg[..., None] + ink * (1 - w_fg[..., None])
    return rgb_out, a_out


def disk(r: int) -> np.ndarray:
    yy, xx = np.mgrid[-r:r + 1, -r:r + 1]
    return (xx * xx + yy * yy) <= r * r + 0.5


def to_cell(rgb: np.ndarray, alpha: np.ndarray, cell: int, tint: bool) -> Image.Image:
    ys, xs = np.nonzero(alpha > 0.04)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    rgb, alpha = rgb[y0:y1, x0:x1], alpha[y0:y1, x0:x1]
    if tint:
        # white-ish: keep the shading, lose the hue (the game tints it)
        lum = rgb @ np.array([0.3, 0.59, 0.11])
        lum = lum / max(1e-3, np.percentile(lum[alpha > 0.5], 97))
        rgb = np.repeat(np.clip(lum, 0, 1)[..., None], 3, axis=-1)
    h, w = alpha.shape
    side = max(h, w)
    pad = int(side * 0.04)
    side += 2 * pad
    canvas = np.zeros((side, side, 4), np.float32)
    oy, ox = (side - h) // 2, (side - w) // 2
    canvas[oy:oy + h, ox:ox + w, :3] = rgb * alpha[..., None]  # premultiplied
    canvas[oy:oy + h, ox:ox + w, 3] = alpha
    im = Image.fromarray((np.clip(canvas, 0, 1) * 255).astype(np.uint8), "RGBA")
    im = im.resize((cell, cell), Image.LANCZOS)
    im = im.filter(ImageFilter.UnsharpMask(radius=1.2, percent=60, threshold=1))
    arr = np.asarray(im).astype(np.float32) / 255
    a = arr[..., 3:4]
    col = np.where(a > 1e-3, arr[..., :3] / np.maximum(a, 1e-3), 0)  # un-premultiply
    out = np.concatenate([np.clip(col, 0, 1), a], axis=-1)
    return Image.fromarray((out * 255 + 0.5).astype(np.uint8), "RGBA")


def cut(ref_dir: Path, name: str, spec) -> Image.Image:
    ref, (x0, y0, x1, y1), opts = spec
    rgb = upscale(load(ref_dir, ref)[y0:y1, x0:x1], WORK)
    alpha = key_alpha(rgb, opts)
    alpha = keep_main(alpha, opts)
    if opts.get("mode", "key") == "key":
        rgb = decontaminate(rgb, alpha, border_bg(rgb))
    rgb, alpha = outline(rgb, alpha, opts.get("outline", 1.1 if opts.get("mode") != "disc" else 0))
    return to_cell(rgb, alpha, opts.get("cell", 96), opts.get("tint", False))


def main(argv: list[str]) -> None:
    if not argv:
        raise SystemExit(__doc__)
    ref_dir = Path(argv[0])
    sheet = argv[argv.index("--sheet") + 1] if "--sheet" in argv else None
    only = [a for a in argv[1:] if a in ICONS]
    OUT.mkdir(parents=True, exist_ok=True)
    made = []
    for name, spec in ICONS.items():
        if (only and name not in only) or name in OWN:
            continue
        im = cut(ref_dir, name, spec)
        im.save(OUT / f"{name}.png")
        made.append((name, im))
    index = {name: {"tint": spec[2].get("tint", False)} for name, spec in ICONS.items()}
    (OUT / "icons.json").write_text(json.dumps(index, indent=2, sort_keys=True) + "\n")
    print(f"{len(made)} icons -> {OUT.relative_to(ROOT)}")
    if sheet:
        cols = 8
        size = 136
        rows = (len(made) + cols - 1) // cols
        out = Image.new("RGBA", (cols * size * 2, rows * size), (0, 0, 0, 255))
        for i, (name, im) in enumerate(made):
            for k, bgc in enumerate([(42, 30, 33, 255), (236, 170, 40, 255)]):
                tile = Image.new("RGBA", (size, size), bgc)
                tile.alpha_composite(im, ((size - im.width) // 2, (size - im.height) // 2))
                out.paste(tile, ((i % cols) * size * 2 + k * size, (i // cols) * size))
        out.save(sheet)


if __name__ == "__main__":
    main(sys.argv[1:])
