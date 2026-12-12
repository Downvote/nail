#!/usr/bin/env python3
"""Trace one view of a boss reference sheet into tools/bosses/ref/<id>.json.

    python3 -I tools/bosses/trace.py SHEET.png golem front 590,40,870,268 \
        --height 10 --mark /tmp/front.png

Takes the view's crop (x0,y0,x1,y1 in sheet pixels), finds the boss's
silhouette against the sheet's dark ground, and stores it as runs per pixel
row in units: the lowest silhouette row is the floor (y = 0), the
silhouette's middle is u = 0, and `--height` units span floor to top (views
cut from one sheet row share their scale, so give them all one height, or
`--scale` px per unit to reuse one). `--mark` writes the crop upscaled
with the silhouette outlined in red, its inner edges (the seams between
stones, or a clay render's white wireframe with `--lines white`) in yellow
and a grid every half unit, for reading block sizes off.

Views are named front, back, left, right (as the sheet labels them, the
boss facing image-left in "left" and image-right in "right"), top, or clay
(a perspective view: its silhouette and white wireframe lines are kept
in crop pixels, for fit.py to fit a camera to and lay over the model).
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd

HERE = Path(__file__).resolve().parent


def silhouette(lum: np.ndarray, thr: float) -> np.ndarray:
    mask = nd.binary_opening(lum > thr, iterations=1)
    lab, n = nd.label(mask)
    if n == 0:
        raise SystemExit("no silhouette in that crop")
    sizes = nd.sum(mask, lab, range(1, n + 1))
    keep = np.concatenate([[False], sizes > sizes.max() * 0.02])
    mask = nd.binary_closing(keep[lab], iterations=2)
    holes, k = nd.label(nd.binary_fill_holes(mask) & ~mask)  # fill only specks, not the ground seen
    if k:  # through a ring (the arch) or between the legs
        area = nd.sum(np.ones_like(mask), holes, range(1, k + 1))
        small = np.concatenate([[False], area < mask.sum() * 0.004])
        mask |= small[holes]
    return mask


def ground(lum: np.ndarray, rise: float) -> np.ndarray:
    """The ground behind a clay render: a smooth quartic in x and y fitted
    to what isn't the model, refitted as the model is found."""
    H, W = lum.shape
    yy, xx = np.mgrid[0:H, 0:W]
    u, v = xx / W - 0.5, yy / H - 0.5
    basis = np.stack([u**i * v**j for i in range(5) for j in range(5 - i)], -1).reshape(-1, 15)
    bg = np.zeros((H, W), bool)
    bg[:, :8] = bg[:, -26:-12] = bg[:6, :] = True
    fit = None
    for _ in range(6):
        coef, *_ = np.linalg.lstsq(basis[bg.ravel()], lum.ravel()[bg.ravel()], rcond=None)
        fit = (basis @ coef).reshape(H, W)
        bg = lum - fit < rise * 0.5
    return fit


def inner_lines(lum: np.ndarray, mask: np.ndarray, kind: str) -> np.ndarray:
    inner = nd.binary_erosion(mask, iterations=2)
    if kind == "white":
        inner = nd.binary_dilation(mask, iterations=1)  # thin bright lines: a white top-hat
        th = lum - nd.grey_opening(lum, size=(5, 5))
        return (th > np.percentile(th[inner], 90)) & inner
    sm = nd.gaussian_filter(lum, 0.8)
    g = np.hypot(nd.sobel(sm, 1), nd.sobel(sm, 0))
    return (g > np.percentile(g[inner], 82)) & inner


def runs(row: np.ndarray) -> list[tuple[int, int]]:
    r = np.nonzero(row)[0]
    if len(r) == 0:
        return []
    cut = np.nonzero(np.diff(r) > 1)[0]
    starts = np.concatenate([[r[0]], r[cut + 1]])
    ends = np.concatenate([r[cut], [r[-1]]])
    return list(zip(starts.tolist(), ends.tolist()))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("sheet", type=Path)
    ap.add_argument("boss")
    ap.add_argument("view", choices=["front", "back", "left", "right", "top", "clay"])
    ap.add_argument("box")
    ap.add_argument("--height", type=float, default=None)
    ap.add_argument("--scale", type=float, default=None, help="px per unit instead of --height")
    ap.add_argument("--thr", type=float, default=58.0, help="silhouette luminance threshold")
    ap.add_argument("--rise", type=float, default=26.0, help="clay: how much brighter than the ground")
    ap.add_argument("--cut-below", type=int, default=None, help="clay: drop the lit floor below this crop row")
    ap.add_argument("--lines", choices=["seams", "white"], default="seams")
    ap.add_argument("--mark", type=Path, default=None)
    ap.add_argument("--k", type=int, default=4, help="upscale of the marked image")
    a = ap.parse_args()

    box = [int(v) for v in a.box.split(",")]
    im = Image.open(a.sheet).convert("RGB").crop(box)
    lum = np.asarray(im, np.float32) @ np.array([0.299, 0.587, 0.114], np.float32)
    if a.view == "clay":  # a softly lit grey ground: fit it, then find what stands out
        mask = silhouette(lum - ground(lum, a.rise) + 60.0, 60.0 + a.rise)
        if a.cut_below is not None:
            mask[a.cut_below :] = False
    else:
        mask = silhouette(lum, a.thr)
    ys, xs = np.nonzero(mask)
    top, floor, left, right = ys.min(), ys.max(), xs.min(), xs.max()
    scale = a.scale or (floor + 1 - top) / (a.height or 10.0)
    cx = (left + right + 1) / 2.0
    lines = inner_lines(lum, mask, a.lines)

    if a.mark:
        K = a.k
        big = im.resize((im.width * K, im.height * K), Image.LANCZOS).convert("RGBA")
        ov = Image.new("RGBA", big.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(ov)
        if a.view != "clay":
            for i in range(-40, 41):
                x = (cx + i * 0.5 * scale) * K
                if 0 <= x < big.width:
                    d.line([(x, 0), (x, big.height)], fill=(80, 200, 255, 150 if i % 2 == 0 else 55))
                    if i % 2 == 0:
                        d.text((x + 2, 2), f"{i * 0.5:g}", fill=(140, 225, 255, 255))
            for j in range(0, 80):
                y = (floor + 1 - j * 0.5 * scale) * K
                if y < 0:
                    break
                d.line([(0, y), (big.width, y)], fill=(80, 200, 255, 150 if j % 2 == 0 else 55))
                if j % 2 == 0:
                    d.text((2, y - 12), f"{j * 0.5:g}", fill=(140, 225, 255, 255))
        for py, px in zip(*np.nonzero(lines)):
            m = 1 if K > 2 else 0
            d.rectangle([px * K + m, py * K + m, px * K + K - 1 - m, py * K + K - 1 - m], fill=(255, 225, 0, 170))
        for py, px in zip(*np.nonzero(mask & ~nd.binary_erosion(mask))):
            d.rectangle([px * K, py * K, px * K + K - 1, py * K + K - 1], fill=(255, 40, 40, 235))
        Image.alpha_composite(big, ov).convert("RGB").save(a.mark)
        print(f"marked {a.mark}")

    path = HERE / "ref" / f"{a.boss}.json"
    ref = json.loads(path.read_text()) if path.exists() else {}
    view = {"box": box, "scale": round(float(scale), 4), "size": [im.width, im.height]}
    if a.view != "clay":
        view["rows"] = [
            [round(float((floor + 1 - y) / scale), 4), [[round((s - cx) / scale, 4), round((e + 1 - cx) / scale, 4)]
                                                        for s, e in runs(mask[y])]]
            for y in range(top, floor + 1)
        ]
        view["width"] = round(float((right + 1 - left) / scale), 3)
        view["height"] = round(float((floor + 1 - top) / scale), 3)
    else:  # the clay render: its silhouette and white lines in sheet-crop pixels, for fit.py
        view["mask"] = [[y, runs(mask[y])] for y in range(top, floor + 1)]
        view["lines"] = [[y, runs(lines[y])] for y in range(lines.shape[0]) if lines[y].any()]
        old = ref.get("clay", {})
        if "camera" in old:
            view["camera"] = old["camera"]
    ref[a.view] = view
    path.write_text(json.dumps(ref, separators=(",", ":")) + "\n")
    print(f"{a.boss} {a.view}: {scale:.2f} px/unit -> {path}")


if __name__ == "__main__":
    main()
