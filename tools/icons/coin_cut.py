#!/usr/bin/env python3
"""The coin icon, from the user's picture (request: "use this as the coin
icon"): tools/icons/coin_source.png, a gold coin on a painted grey
checkerboard (no real transparency). It keys the board out by colour (the
board is grey, the coin gold), takes the coin's soft rim back out of the
grey it was mixed with, keeps only the coin's own blob, and writes:

  assets/icons/coin.png          128 x 128, the icon atlas's coin cell
                                 (node tools/icons/icons.cjs packs it)
  assets/textures/RefIconCoin.png  128 x 128, the coin counter's picture
                                 (tools/textures/upload.py RefIconCoin)
  tools/ui_art/cuts/icon_coin.png  the same cut, so refart.py's RefIconCoin
                                 copies this coin and not the old one

Usage (from the repo root): python3 tools/icons/coin_cut.py
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "tools" / "icons" / "coin_source.png"
CELL = 128
MARGIN = 4  # clear pixels round the coin in the cell
SS = 4  # the outline's supersampling


def cut() -> Image.Image:
    rgb = np.asarray(Image.open(SOURCE).convert("RGB"), np.float32)
    chroma = rgb.max(axis=2) - rgb.min(axis=2)
    # the board: its two greys, measured where nothing else is
    board = chroma < 14
    grey = rgb[board].mean(axis=0)
    # the coin's own blob (the biggest clearly coloured one), its holes filled
    solid = chroma > 40
    labels, n = ndimage.label(solid)
    if n == 0:
        raise SystemExit("no coin found")
    sizes = ndimage.sum(solid, labels, range(1, n + 1))
    coin = ndimage.binary_fill_holes(labels == 1 + int(np.argmax(sizes)))
    # its rim's colour, a few pixels in, gives how much coin a mixed pixel holds
    ring = coin & ~ndimage.binary_erosion(coin, iterations=3)
    rim = float(np.median(chroma[ring]))
    near = ndimage.binary_dilation(coin, iterations=2)
    alpha = np.where(coin, 1.0, np.clip((chroma - 14) / max(rim - 14, 1), 0, 1) * near)
    # the colour without the grey mixed in
    a = np.maximum(alpha, 1e-3)[..., None]
    fg = np.clip((rgb - (1 - a) * grey) / a, 0, 255)
    fg = np.where(alpha[..., None] > 0.999, rgb, fg)
    out = np.dstack([fg, alpha * 255]).astype(np.uint8)
    im = Image.fromarray(out, "RGBA")
    return im.crop(im.getchannel("A").getbbox())


def fit(im: Image.Image, cell: int) -> Image.Image:
    """Scales the coin into the cell with a smooth outline: the source is
    small and its rim steps, so the outline is drawn at SS times the size,
    softened and cut again there, then averaged down."""
    room = cell - 2 * MARGIN
    k = room / max(im.size)
    w, h = max(1, round(im.width * k)), max(1, round(im.height * k))
    src = np.asarray(im, np.float32)
    alpha = src[..., 3] / 255
    # every clear pixel takes the colour of the coin nearest it, so the
    # scaled rim never picks up anything but the coin's own edge
    _, (iy, ix) = ndimage.distance_transform_edt(alpha < 0.5, return_indices=True)
    rgb = src[..., :3][iy, ix]
    big = (w * SS, h * SS)
    colour = np.asarray(Image.fromarray(rgb.astype(np.uint8)).resize(big, Image.BICUBIC), np.float32)
    edge = np.asarray(Image.fromarray((alpha * 255).astype(np.uint8)).resize(big, Image.BICUBIC), np.float32) / 255
    edge = ndimage.gaussian_filter(edge, SS * 0.9)
    edge = np.clip((edge - 0.5) * 6 + 0.5, 0, 1)
    pre = np.dstack([colour * edge[..., None], edge * 255])
    # averaged down premultiplied, then the colour taken back out
    pre = pre.reshape(h, SS, w, SS, 4).mean(axis=(1, 3))
    a = pre[..., 3:4] / 255
    out = np.dstack([pre[..., :3] / np.maximum(a, 1e-4), pre[..., 3:4]])
    small = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA")
    canvas = Image.new("RGBA", (cell, cell), (0, 0, 0, 0))
    canvas.paste(small, ((cell - w) // 2, (cell - h) // 2))
    return canvas


def main() -> None:
    coin = cut()
    icon = fit(coin, CELL)
    for path in (
        ROOT / "assets" / "icons" / "coin.png",
        ROOT / "assets" / "textures" / "RefIconCoin.png",
        ROOT / "tools" / "ui_art" / "cuts" / "icon_coin.png",
    ):
        icon.save(path)
        print(f"{path.relative_to(ROOT)}: {icon.size[0]}x{icon.size[1]} (coin {coin.size[0]}x{coin.size[1]})")


if __name__ == "__main__":
    main()
