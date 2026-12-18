#!/usr/bin/env python3
"""The coin icon, from the user's sprite (requests: "use this as the coin
icon", then "use this coin sprite"): tools/icons/coin_source.png, a gold
coin with real transparency, cropped a pixel tight at its bottom and right.
It takes the coin out of its sprite, rounds the clipped sides back off with
the circle its outline fits, and writes:

  assets/icons/coin.png          128 x 128, the icon atlas's coin cell
                                 (node tools/icons/icons.cjs packs it)
  assets/textures/RefIconCoin.png  128 x 128, the coin counter's picture
                                 (tools/textures/upload.py RefIconCoin)
  tools/ui_art/cuts/icon_coin.png  the same cut, so refart.py's RefIconCoin
                                 copies this coin and not the old one

Usage (from the repo root): python3 tools/icons/coin_cut.py
"""

from __future__ import annotations

import math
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
    src = np.asarray(Image.open(SOURCE).convert("RGBA"), np.float32)
    alpha = src[..., 3] / 255
    if alpha.min() > 0.99:
        raise SystemExit("the coin sprite has no transparency")
    # the coin's own blob, its holes filled
    labels, n = ndimage.label(alpha > 0.5)
    if n == 0:
        raise SystemExit("no coin found")
    sizes = ndimage.sum(alpha > 0.5, labels, range(1, n + 1))
    coin = ndimage.binary_fill_holes(labels == 1 + int(np.argmax(sizes)))
    alpha = alpha * ndimage.binary_dilation(coin, iterations=2)
    # the circle its outline fits, from the outline away from the sprite's
    # edges (where the sprite clips it)
    h, w = alpha.shape
    edge = coin & ~ndimage.binary_erosion(coin)
    ys, xs = np.nonzero(edge)
    keep = (ys > 1) & (ys < h - 2) & (xs > 1) & (xs < w - 2)
    ys, xs = ys[keep].astype(float) + 0.5, xs[keep].astype(float) + 0.5
    A = np.c_[2 * xs, 2 * ys, np.ones_like(xs)]
    (cx, cy, c), *_ = np.linalg.lstsq(A, xs**2 + ys**2, rcond=None)
    r = math.sqrt(c + cx**2 + cy**2)
    # the clipped sides: the sprite carried outward, cut by that circle
    pad = max(0, int(math.ceil(max(r - cx, r - cy, cx + r - w, cy + r - h))) + 2)
    big = np.pad(np.dstack([src[..., :3], alpha[..., None] * 255]), ((pad, pad), (pad, pad), (0, 0)), mode="edge")
    yy, xx = np.mgrid[0 : h + 2 * pad, 0 : w + 2 * pad] + 0.5
    inside = np.clip(r - np.hypot(xx - cx - pad, yy - cy - pad) + 0.5, 0, 1)
    outer = np.ones_like(inside, bool)
    outer[pad : pad + h, pad : pad + w] = False
    big[..., 3] = np.where(outer, big[..., 3] * inside, big[..., 3])
    im = Image.fromarray(np.clip(big, 0, 255).astype(np.uint8), "RGBA")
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
