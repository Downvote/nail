#!/usr/bin/env python3
"""Cut the pictures out of the user's UI reference screens.

The seven reference screens (tools/ui_art/refs/*.webp, 1672 x 941, the same
frame as Forge.REF) hold pictures the game shows as they are drawn: title
icons, the orange swooshes under titles, the props in the menus' corners,
the Robux Shop's chests and pass icons, the chalkboard, the blueprint behind
the hammer and so on. Each one is cut out of its blurred background with
OpenCV's GrabCut, started from a box (and, where given, strokes marking sure
background or sure foreground), or keyed by colour (the blueprint's teal
lines), then its edge is softened by a pixel. Cuts go to tools/ui_art/cuts/
as RGBA PNGs at the reference's own size; tools/ui_art/refart.py packs them.

Usage:
    python3 tools/ui_art/refcut.py            # every cut
    python3 tools/ui_art/refcut.py crown hourglass
"""

from __future__ import annotations

import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
REFS = HERE / "refs"
OUT = HERE / "cuts"

# name: (reference, box x0 y0 x1 y1, options)
#   bg: rects (x0, y0, x1, y1) that are surely background
#   fg: rects that are surely foreground
#   poly: an outline drawn by hand; GrabCut only settles a band round it
#   mode: "grabcut" (default) or "teal" (keep the blueprint's lines)
SPECS: dict[str, tuple[str, tuple[int, int, int, int], dict]] = {}


def spec(name: str, ref: str, box: tuple[int, int, int, int], **opts) -> None:
    SPECS[name] = (ref, box, opts)


# title icons and swooshes
spec("title_potion", "potions", (316, 3, 438, 137), fg=[(345, 60, 425, 125)])
spec("title_anvil", "materials", (186, 6, 304, 106), mode="glow", lift=110)
spec("swoosh_potions", "potions", (446, 104, 742, 132), mode="glow")
spec("swoosh_materials", "materials", (296, 89, 690, 128), mode="glow", out=[(296, 89, 380, 97)])
spec("swoosh_wheel", "wheel", (318, 132, 664, 176), mode="glow", out=[(548, 149, 652, 180)])
# menu corner props
spec("prop_crate", "potions", (0, 752, 418, 941), poly=[
    (28, 842), (55, 822), (120, 812), (130, 795), (155, 770), (175, 767), (215, 778), (235, 795),
    (275, 786), (305, 800), (320, 820), (355, 826), (405, 830), (408, 850), (402, 941), (25, 941), (22, 880)])
spec("prop_anvil_stump", "potions", (1170, 712, 1620, 941), poly=[
    (1205, 758), (1260, 748), (1330, 742), (1400, 742), (1405, 724), (1440, 719), (1472, 728), (1475, 748),
    (1500, 752), (1560, 765), (1595, 778), (1595, 808), (1580, 812), (1582, 836), (1490, 840), (1478, 862),
    (1500, 868), (1600, 872), (1605, 941), (1178, 941), (1180, 890), (1195, 866), (1262, 856), (1270, 842),
    (1240, 822), (1207, 800)])
spec("prop_hot_anvil", "materials", (0, 748, 500, 941), poly=[
    (0, 768), (20, 756), (75, 757), (150, 792), (250, 806), (252, 820), (235, 845), (205, 866), (190, 872),
    (260, 878), (300, 892), (400, 897), (450, 902), (480, 910), (492, 928), (492, 941), (0, 941)])
spec("prop_anvil_hammer", "robux", (0, 766, 440, 941), poly=[
    (0, 776), (60, 782), (115, 790), (125, 780), (150, 776), (190, 778), (196, 795), (192, 830), (210, 836),
    (300, 832), (380, 833), (432, 836), (430, 848), (405, 868), (375, 888), (352, 915), (342, 941), (0, 941),
    (0, 846), (110, 842), (115, 822), (60, 815), (0, 810)])
spec("prop_stump_anvil_small", "market", (1205, 745, 1672, 941), poly=[
    (1226, 792), (1260, 784), (1320, 780), (1345, 762), (1385, 752), (1425, 764), (1430, 782), (1480, 784),
    (1540, 790), (1546, 802), (1520, 815), (1525, 845), (1530, 862), (1600, 858), (1660, 870), (1672, 882),
    (1672, 941), (1212, 941), (1215, 905), (1228, 878), (1270, 872), (1288, 862), (1292, 845), (1262, 830),
    (1232, 812)])
# Robux Shop
spec("pack_starter", "robux", (282, 160, 548, 404), fg=[(330, 250, 500, 360)])
spec("pack_bundle", "robux", (926, 155, 1218, 400), fg=[(980, 230, 1180, 370)])
spec("pass_crown", "robux", (372, 452, 524, 564), fg=[(400, 490, 500, 545)])
spec("pass_hourglass", "robux", (716, 452, 822, 568), fg=[(735, 470, 805, 550)])
spec("pass_potion", "robux", (1034, 450, 1142, 568), fg=[(1055, 490, 1120, 555)])
spec("pass_stall", "robux", (1326, 436, 1530, 572), fg=[(1350, 480, 1500, 555)])
spec("icon_retry", "robux", (296, 740, 360, 804))
spec("icon_hammer_retry", "robux", (940, 738, 1004, 806))
spec("icon_coin", "potions", (1432, 18, 1490, 70))
spec("icon_mouse", "work", (558, 766, 642, 870), fg=[(580, 790, 620, 850)])
# the wheel's prize
spec("prize_wings", "wheel", (484, 322, 712, 492), fg=[(560, 370, 640, 480)], bg=[(484, 322, 555, 372), (650, 322, 712, 372)])
spec("wheel_pointer", "wheel", (556, 148, 634, 236))
# market
spec("chalkboard", "market", (832, 46, 1316, 198), fg=[(850, 95, 1300, 185)])
# the hammer page's blueprint behind the hammer
spec("blueprint", "hammer", (1070, 230, 1550, 670), mode="teal")


def load(ref: str) -> np.ndarray:
    return np.array(Image.open(REFS / f"{ref}.webp").convert("RGB"))


def grabcut(img: np.ndarray, box, opts) -> np.ndarray:
    h, w = img.shape[:2]
    x0, y0, x1, y1 = box
    mask = np.zeros((h, w), np.uint8)  # GC_BGD outside the box
    if "poly" in opts:
        # a hand-drawn outline: sure inside it, sure outside it, and GrabCut
        # settles a band either side of the line
        band = opts.get("band", 9)
        inside = np.zeros((h, w), np.uint8)
        cv2.fillPoly(inside, [np.array(opts["poly"], np.int32)], 1)
        k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * band + 1, 2 * band + 1))
        core = cv2.erode(inside, k)
        reach = cv2.dilate(inside, k)
        mask[reach > 0] = cv2.GC_PR_BGD
        mask[inside > 0] = cv2.GC_PR_FGD
        mask[core > 0] = cv2.GC_FGD
        # the frame's own edge is not an outline: what touches it stays sure
        for edge in (np.s_[:, :band], np.s_[:, -band:], np.s_[-band:, :]):
            sub = mask[edge]
            sub[inside[edge] > 0] = cv2.GC_FGD
        outside = np.ones((h, w), np.uint8)
        outside[y0:y1, x0:x1] = 0
        mask[outside > 0] = cv2.GC_BGD
    else:
        mask[y0:y1, x0:x1] = cv2.GC_PR_FGD
    for r in opts.get("bg", []):
        mask[r[1]:r[3], r[0]:r[2]] = cv2.GC_BGD
    for r in opts.get("fg", []):
        mask[r[1]:r[3], r[0]:r[2]] = cv2.GC_FGD
    bgd = np.zeros((1, 65), np.float64)
    fgd = np.zeros((1, 65), np.float64)
    bgr = cv2.cvtColor(img, cv2.COLOR_RGB2BGR)
    # a box flush with the picture's edge leaves no background on that side:
    # the model still learns the background from the rest of the frame
    cv2.grabCut(bgr, mask, None, bgd, fgd, 8, cv2.GC_INIT_WITH_MASK)
    keep = np.where((mask == cv2.GC_FGD) | (mask == cv2.GC_PR_FGD), 1.0, 0.0).astype(np.float32)
    # the largest pieces only: drop specks the cut left in the background
    n, labels, stats, _ = cv2.connectedComponentsWithStats((keep > 0).astype(np.uint8), 8)
    if n > 1:
        areas = stats[1:, cv2.CC_STAT_AREA]
        big = areas.max()
        for i, a in enumerate(areas, start=1):
            if a < big * opts.get("speck", 0.04):
                keep[labels == i] = 0
    # fill holes inside the object (a dark gap the cut took for background)
    filled = keep.copy()
    inv = (1 - (filled > 0)).astype(np.uint8)
    n, labels, stats, _ = cv2.connectedComponentsWithStats(inv, 4)
    for i in range(1, n):
        x, y, ww, hh, a = stats[i]
        touches = x == 0 or y == 0 or x + ww >= w or y + hh >= h
        if not touches and a < opts.get("hole", 400):
            filled[labels == i] = 1
    alpha = cv2.GaussianBlur(filled, (3, 3), 0.8)
    return alpha


def teal(img: np.ndarray, box) -> np.ndarray:
    # the blueprint's lines: cyan-teal and brighter than what's behind them
    f = img.astype(np.float32) / 255
    r, g, b = f[..., 0], f[..., 1], f[..., 2]
    line = np.clip((np.minimum(g, b) - r - 0.08) * 4, 0, 1) * np.clip((g + b) * 0.9 - 0.25, 0, 1)
    out = np.zeros(img.shape[:2], np.float32)
    x0, y0, x1, y1 = box
    out[y0:y1, x0:x1] = line[y0:y1, x0:x1]
    return np.clip(out * 1.6, 0, 1)


def glow(img: np.ndarray, box, opts) -> tuple[np.ndarray, np.ndarray]:
    """A bright thing (a swoosh, sparks, a glowing flame) on a darker
    background: the background under it is guessed by painting over
    everything bright (cv2.inpaint) and blurring, and the thing is what lifts
    the picture above that, as an over-composite (colour, alpha) that gives
    the picture back over that background."""
    x0, y0, x1, y1 = box
    pad = 24
    X0, Y0 = max(0, x0 - pad), max(0, y0 - pad)
    X1, Y1 = min(img.shape[1], x1 + pad), min(img.shape[0], y1 + pad)
    region = img[Y0:Y1, X0:X1]
    f = region.astype(np.float32)
    lum = f @ np.array([0.3, 0.55, 0.15], np.float32)
    bright = (lum > opts.get("lift", 90)).astype(np.uint8)
    bright = cv2.dilate(bright, np.ones((5, 5), np.uint8), iterations=2)
    bgr = cv2.cvtColor(region, cv2.COLOR_RGB2BGR)
    under = cv2.inpaint(bgr, bright * 255, 9, cv2.INPAINT_TELEA)
    under = cv2.GaussianBlur(under, (0, 0), 6)
    bg = cv2.cvtColor(under, cv2.COLOR_BGR2RGB).astype(np.float32)
    # how far each channel climbs from the background toward white
    climb = (f - bg) / np.maximum(255 - bg, 1)
    alpha = np.clip(climb.max(axis=2), 0, 1)
    floor = opts.get("floor", 0.06)
    alpha = np.clip((alpha - floor) / (1 - floor), 0, 1)
    a = np.maximum(alpha, 1e-3)[..., None]
    colour = np.clip(bg + (f - bg) / a, 0, 255)
    full_a = np.zeros(img.shape[:2], np.float32)
    full_c = np.zeros_like(img)
    full_a[Y0:Y1, X0:X1] = alpha
    full_c[Y0:Y1, X0:X1] = colour.astype(np.uint8)
    keep = np.zeros_like(full_a)
    keep[y0:y1, x0:x1] = 1
    return full_c, full_a * keep


def cut(name: str) -> Path:
    ref, box, opts = SPECS[name]
    img = load(ref)
    if opts.get("mode") == "teal":
        alpha = teal(img, box)
        rgb = np.zeros_like(img)
        rgb[...] = (120, 240, 235)
    elif opts.get("mode") == "glow":
        rgb, alpha = glow(img, box, opts)
    else:
        alpha = grabcut(img, box, opts)
        rgb = img
    for r in opts.get("out", []):
        alpha[r[1]:r[3], r[0]:r[2]] = 0
    x0, y0, x1, y1 = box
    rgba = np.dstack([rgb[y0:y1, x0:x1], (alpha[y0:y1, x0:x1] * 255).astype(np.uint8)])
    OUT.mkdir(exist_ok=True)
    path = OUT / f"{name}.png"
    Image.fromarray(rgba, "RGBA").save(path)
    return path


def main() -> None:
    names = sys.argv[1:] or list(SPECS)
    for name in names:
        path = cut(name)
        print(name, "->", path.relative_to(HERE))


if __name__ == "__main__":
    main()
