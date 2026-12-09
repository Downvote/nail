#!/usr/bin/env python3
"""Build assets/textures/Backdrop.png, the view over the courtyard wall, from
free stock art.

Both sources are CC0 (public domain) on OpenGameArt; see
assets/textures/CREDITS.md:

  - Trees, grass and far hills: the "Fasena Preserve" layers of "HD multi
    layer parallex background samples of Glitch game assets", made from the
    art Tiny Speck released into the public domain with the game Glitch.
  - Clouds: "Cloud set" (clouds512_1.png).

The script downloads them once into a cache folder, checks their hashes,
and lays them out on the 1024x384 sheet the game shows 78 studs behind the
bench (184x69 studs, 5.57 px a stud; the courtyard's ground, y = 0, is row
350.6): the reference's blue sky as a plain gradient, the clouds over it,
the hills and the tree line on the ground line, its trees small enough to
stand whole in the gate. The Glitch greens are much darker and olive than
the reference's, so leafy colours are remapped onto the reference's bright
green ramp and everything else is lifted to match.

Usage:
    python3 tools/textures/stock_backdrop.py [--cache DIR] [--out FILE]

Only numpy and Pillow are used.
"""

from __future__ import annotations

import argparse
import hashlib
import io
import math
import sys
import urllib.request
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "textures" / "Backdrop.png"
CACHE = Path.home() / ".cache" / "nail-stock-art"

FILES = "https://opengameart.org/sites/default/files/"
SOURCES = {
    "glitch": (
        FILES + "Glitch%20parallex%20BG%20sampler.zip",
        "b958f42d63d548c7eb26b57737afe2a0783dc08871537cad1ba9c244c1536346",
    ),
    "clouds": (
        FILES + "clouds512_1.png",
        "701cda9b2166cfbf72df7fabd1ba323a1ba1d79ba0e7ca01c4cc4b7b1fcd1b44",
    ),
}
FASENA = "Glitch parallex BG sampler/GUVDU3H5COS2S4O  Fasena Preserve - Pretty smaller trees/"

W, H = 1024, 384
GROUND = 350.6
# the gate in the back wall frames columns 473 to 571 and rows 307 to 351
# of the sheet; the tree line is shrunk to fit a whole tree in it, and its
# copies join at JOIN (see build)
TREE_SCALE = 0.078
JOIN = 505
F32 = np.float32


def C(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], F32) / 255.0


def sstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def fetch(name: str, cache: Path) -> bytes:
    url, sha = SOURCES[name]
    path = cache / url.rsplit("/", 1)[1].replace("%20", "_")
    if not path.exists():
        cache.mkdir(parents=True, exist_ok=True)
        print(f"downloading {url}")
        with urllib.request.urlopen(url, timeout=300) as resp:
            path.write_bytes(resp.read())
    data = path.read_bytes()
    got = hashlib.sha256(data).hexdigest()
    if got != sha:
        raise SystemExit(f"{path}: sha256 {got}, expected {sha} (delete it to fetch again)")
    return data


# ----------------------------------------------------------------------------
# image helpers: layers are float RGB + alpha, straight (not premultiplied)
# ----------------------------------------------------------------------------

def load_rgba(im: Image.Image, scale: float) -> tuple[np.ndarray, np.ndarray]:
    """An image scaled by `scale` (resampled premultiplied, so transparent
    pixels never bleed into the edges), as float RGB and alpha."""
    im = im.convert("RGBa")
    size = (max(1, round(im.width * scale)), max(1, round(im.height * scale)))
    im = im.resize(size, Image.LANCZOS).convert("RGBA")
    a = np.asarray(im, F32) / 255.0
    return a[..., :3], a[..., 3]


def paste(img, rgb, a, x, y, opacity=1.0):
    """Lay a layer over the sheet with its top-left corner at (x, y)."""
    h, w = a.shape
    x0, y0 = max(x, 0), max(y, 0)
    x1, y1 = min(x + w, W), min(y + h, H)
    if x0 >= x1 or y0 >= y1:
        return
    sa = a[y0 - y:y1 - y, x0 - x:x1 - x, None] * opacity
    src = rgb[y0 - y:y1 - y, x0 - x:x1 - x]
    img[y0:y1, x0:x1] = img[y0:y1, x0:x1] * (1 - sa) + src * sa


def hue_sat(rgb):
    mx, mn = rgb.max(-1), rgb.min(-1)
    d = mx - mn
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    safe = np.where(d > 1e-6, d, 1)
    h = np.where(mx == r, ((g - b) / safe) % 6,
                 np.where(mx == g, (b - r) / safe + 2, (r - g) / safe + 4)) * 60
    s = np.where(mx > 1e-6, d / np.maximum(mx, 1e-6), 0)
    return np.where(d > 1e-6, h, 0), s


# the reference's leaf greens, from deep shade to the sunny tops
LEAF_RAMP = [(0.0, C("1f4338")), (0.2, C("34694a")), (0.45, C("5a9c48")),
             (0.7, C("86c45a")), (0.9, C("b6e07a")), (1.0, C("d9ef9c"))]


def ramp(t):
    out = np.zeros(t.shape + (3,), F32)
    for (t0, c0), (t1, c1) in zip(LEAF_RAMP, LEAF_RAMP[1:]):
        k = np.clip((t - t0) / (t1 - t0), 0, 1)[..., None]
        inside = ((t >= t0) & (t <= t1))[..., None]
        out = np.where(inside, c0 + (c1 - c0) * k, out)
    return out


def grade(rgb, a, lift=1.9, top=0.86):
    """Glitch's dark olive greens onto the reference's bright ramp (by
    brightness within the layer, the brightest reaching `top` of it), and
    the bark, flowers and soil lifted to sit with them."""
    L = rgb @ np.array([0.3, 0.59, 0.11], F32)
    solid = a > 0.5
    lo, hi = np.percentile(L[solid], [3, 97])
    t = np.clip((L - lo) / (hi - lo), 0, 1) ** 0.8 * top
    h, s = hue_sat(rgb)
    leafy = sstep(40, 60, h) * (1 - sstep(170, 190, h)) * sstep(0.12, 0.3, s)
    other = np.clip(rgb * lift, 0, 1)
    return other + (ramp(t) - other) * leafy[..., None]


def haze(rgb, k, colour=C("cfe6f8")):
    return rgb + (colour - rgb) * k


# ----------------------------------------------------------------------------
# the sheet
# ----------------------------------------------------------------------------

def clouds_from(sheet: Image.Image):
    """The cloud set's clouds, unmixed from its flat blue sky so they can go
    over ours: (rgb, alpha) for each of the boxes below."""
    o = np.asarray(sheet.convert("RGB"), F32) / 255.0
    sky = o[5, 5]
    a = np.clip((o[..., 0] - sky[0]) / (0.98 - sky[0]), 0, 1)
    rgb = np.clip((o - (1 - a[..., None]) * sky) / np.maximum(a, 1e-3)[..., None], 0, 1)
    rgba = Image.fromarray((np.dstack([rgb, a]) * 255 + 0.5).astype(np.uint8), "RGBA")
    boxes = {"A": (16, 16, 238, 110), "B": (270, 16, 499, 110),
             "C": (24, 159, 360, 221), "D": (378, 159, 496, 221),
             "E": (15, 302, 502, 466)}
    return {k: rgba.crop(b) for k, b in boxes.items()}


def build(cache: Path) -> Image.Image:
    glitch = zipfile.ZipFile(io.BytesIO(fetch("glitch", cache)))
    cloud_sheet = Image.open(io.BytesIO(fetch("clouds", cache)))

    y = (np.arange(H, dtype=F32) + 0.5)[:, None, None]
    t = y / H
    img = C("3c88ec") + (C("5eaffb") - C("3c88ec")) * sstep(0.0, 0.6, t)
    img = img + (C("9fd1fc") - img) * sstep(0.58, 0.79, t)
    img = img + (C("d2e9fb") - img) * sstep(0.76, 0.9, t)
    img = np.broadcast_to(img, (H, W, 3)).copy()

    # clouds: (which, scale, middle, bottom row, mirrored), far ones first
    clouds = clouds_from(cloud_sheet)
    for key, sc, cx, bottom, flip in [
        ("A", 0.5, 90, 132, False), ("B", 0.45, 610, 120, True), ("D", 0.6, 380, 150, False),
        ("C", 0.5, 870, 160, False), ("A", 0.6, 250, 200, True), ("B", 0.62, 700, 214, False),
        ("D", 0.7, 990, 228, True), ("A", 0.72, 140, 262, False), ("C", 0.62, 360, 250, True),
        ("B", 0.75, 860, 292, False), ("E", 0.58, 505, 318, False), ("D", 0.6, 640, 300, False),
    ]:
        im = clouds[key].transpose(Image.FLIP_LEFT_RIGHT) if flip else clouds[key]
        rgb, a = load_rgba(im, sc)
        paste(img, rgb, a, round(cx - a.shape[1] / 2), round(bottom - a.shape[0]))

    # the far hills with their little trees, faded into the haze
    hills = Image.open(glitch.open(FASENA + "bg_2 (z -2).png"))
    sc = (W + 40) / hills.width
    rgb, a = load_rgba(hills, sc)
    rgb = haze(grade(rgb, a, lift=1.7), 0.36)
    # (its dark underside, from row 430 of the layer, below the ground line)
    paste(img, rgb, a, -20, round(GROUND + 2 - 430 * sc))

    # the tree line, its trunks (row ~545 of the layer) just above the ground
    # line. Small enough that a whole tree, crown to roots, fits in the
    # gate under its lintel, as the reference has it; that makes the layer
    # narrower than the sheet, so it is laid plain and mirrored by turns,
    # each join meeting its own mirror image. One join is in the gate: a
    # round tree stands whole right of it, its twin half behind the left
    # post.
    trees = Image.open(glitch.open(FASENA + "bg_1 (z -1).png"))
    sc = TREE_SCALE
    rgb, a = load_rgba(trees, sc)
    rgb = haze(grade(rgb, a), 0.06)
    top = round(GROUND - 2.5 - 545 * sc)
    w = a.shape[1]
    for k in range(-math.ceil(JOIN / w), math.ceil((W - JOIN) / w)):
        layer = (rgb, a) if k % 2 else (rgb[:, ::-1], a[:, ::-1])
        paste(img, *layer, JOIN + k * w, top)
    # and the meadow on under the grass strip, out of sight below the field
    below = top + round(560 * sc)
    img[below:] = haze(C("5f9a45"), 0.06)
    return Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB")


def main(argv: list[str]) -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--cache", type=Path, default=CACHE, help="where the downloads are kept")
    ap.add_argument("--out", type=Path, default=OUT)
    args = ap.parse_args(argv)
    im = build(args.cache)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    im.save(args.out, optimize=True)
    print(f"wrote {args.out} ({args.out.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main(sys.argv[1:])
