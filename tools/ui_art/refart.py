#!/usr/bin/env python3
"""Paint the menus' chrome after the user's seven UI reference screens and
finish the pictures cut from them, as textures for the game.

Two kinds of output, all in assets/textures/ and listed in textures.json
(kind "ui"), uploaded by tools/textures/upload.py:

* Painted pieces that stretch: the gold, wood, green and grey pills, the
  navy cloth banner and its swallowtail foot, the gold ribbon tag of the open
  sidebar row, the navy material card, the rarity banner with its teal
  diamond caps, the STRIKE and AUTO plates, the wheel's prize ribbon. Each is
  drawn at about twice the reference's size from colours sampled off the
  references (see the comments), with its nine-slice centre noted in the
  manifest. Shapes are drawn four times over and shrunk, so edges are smooth.
* Pictures cut by tools/ui_art/refcut.py (tools/ui_art/cuts/), some of them
  finished here: the chalkboard with its words painted out, the long market
  shelf with the bottles taken off it, the awning, the combo's splat with its
  letters painted out. The rest are copied as they are.

Usage:
    python3 tools/ui_art/refart.py            # everything
    python3 tools/ui_art/refart.py RefPillGold RefBanner
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CUTS = HERE / "cuts"
REFS = HERE / "refs"
OUT = ROOT / "assets" / "textures"
MANIFEST = OUT / "textures.json"

SS = 4  # supersampling for drawn shapes


def hexrgb(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def mask_from(draw_fn, w: int, h: int) -> np.ndarray:
    """A smooth 0..1 mask of whatever draw_fn draws (in 1x coordinates, white
    on black, on a canvas SS times larger)."""
    big = Image.new("L", (w * SS, h * SS), 0)
    d = ImageDraw.Draw(big)
    draw_fn(d, SS)
    return np.asarray(big.resize((w, h), Image.LANCZOS), np.float32) / 255


def rrect(x0, y0, x1, y1, r):
    def fn(d, s):
        d.rounded_rectangle((x0 * s, y0 * s, x1 * s - 1, y1 * s - 1), radius=r * s, fill=255)
    return fn


def poly(points):
    def fn(d, s):
        d.polygon([(x * s, y * s) for x, y in points], fill=255)
    return fn


def inside_distance(mask: np.ndarray) -> np.ndarray:
    """Distance in px from each inside pixel to the shape's edge."""
    m = (mask > 0.5).astype(np.uint8)
    m = np.pad(m, 1)
    d = cv2.distanceTransform(m, cv2.DIST_L2, 5)[1:-1, 1:-1]
    return d + (mask - 0.5).clip(-0.5, 0.5)


def vgrad(h: int, stops: list[tuple[float, str]]) -> np.ndarray:
    """(h, 3) colours down a column through (t, colour) stops."""
    ts = np.array([s[0] for s in stops])
    cs = np.array([hexrgb(s[1]) for s in stops], np.float32)
    y = (np.arange(h) + 0.5) / h
    return np.stack([np.interp(y, ts, cs[:, i]) for i in range(3)], axis=1)


def over(base: np.ndarray, colour, alpha: np.ndarray) -> np.ndarray:
    """Lay colour (rgb tuple or HxWx3) over base (HxWx3) with alpha (HxW)."""
    c = np.asarray(colour, np.float32)
    a = alpha[..., None]
    return base * (1 - a) + c * a


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def save(name: str, rgb: np.ndarray, alpha: np.ndarray) -> Path:
    """Write RGBA, shrunk to fit Roblox's 1024-px limit (colour premultiplied
    while shrinking, so edges don't pick up a dark fringe)."""
    h, w = alpha.shape
    fit = min(1.0, 1024 / max(w, h))
    if fit < 1:
        size = (max(1, round(w * fit)), max(1, round(h * fit)))
        pre = np.clip(rgb, 0, 255) * alpha[..., None]
        pre = cv2.resize(pre.astype(np.float32), size, interpolation=cv2.INTER_AREA)
        alpha = cv2.resize(alpha.astype(np.float32), size, interpolation=cv2.INTER_AREA)
        rgb = pre / np.maximum(alpha, 1e-4)[..., None]
    rgba = np.dstack([np.clip(rgb, 0, 255), np.clip(alpha * 255, 0, 255)]).astype(np.uint8)
    path = OUT / f"{name}.png"
    Image.fromarray(rgba, "RGBA").save(path, optimize=True)
    return path


def noise(h: int, w: int, scale: float, seed: int) -> np.ndarray:
    """Soft value noise in -1..1."""
    rng = np.random.default_rng(seed)
    small = rng.standard_normal((max(2, int(h / scale)) + 2, max(2, int(w / scale)) + 2)).astype(np.float32)
    big = cv2.resize(small, (w, h), interpolation=cv2.INTER_CUBIC)
    return np.clip(big / 2.2, -1, 1)


# --- pills -------------------------------------------------------------------
# A pill 256 x 104: radius 52, so with SliceCenter (52, 50, 204, 54) and
# SliceScale = height / 104 it keeps round ends at any size. Colours down the
# middle of the references' buttons (2-px steps, ref px):
#   gold "Use" (potions, x 1470): rim #462F16, #B25C00, #DC8604 at the bottom;
#     face #FCCC56 at the top through #F6AF24 to #EF9F0B; highlight #FFE261 /
#     #FDF8DC along the top.
#   wood "Robux Shop" (market, x 700): #BB785A top edge, #6F402C .. #653825,
#     #5B2E18 low, #4A230E / #331A14 bottom.
#   green "R$ 399" (robux, x 1450): #C9E972 top, #98CA28 upper half, #568F02
#     lower half, #7BB208 glow at the bottom, #2E5800 rim.
#   grey "Bought" (robux, x 700): #E3C9AE top, #B89A80 .. #AF917B upper,
#     #8E735F lower, #7B6150 / #664E40 bottom.
PILL_W, PILL_H, PILL_R = 256, 104, 52

PILLS = {
    "RefPillGold": dict(
        face=[(0, "#fdd469"), (0.18, "#fcca52"), (0.48, "#f6ae22"), (0.56, "#f1a30c"), (1, "#f2a20a")],
        rim="#4a2a0e", low="#c46a02", top="#fff6c8", glint="#fffbe8", glow="#ffd45a"),
    "RefPillWood": dict(
        face=[(0, "#8a5238"), (0.15, "#6f402c"), (0.5, "#653825"), (0.56, "#5b2f19"), (1, "#552a15")],
        rim="#2a130b", low="#3e1d0c", top="#c98a68", glint="#e0a985", glow="#7a4a30"),
    "RefPillGreen": dict(
        face=[(0, "#b5dc55"), (0.18, "#98ca28"), (0.48, "#8cc21e"), (0.54, "#5a9204"), (1, "#538e00")],
        rim="#21400a", low="#2e5800", top="#dcf59a", glint="#f2ffd0", glow="#7bb208"),
    "RefPillGrey": dict(
        face=[(0, "#cdb196"), (0.18, "#b89a80"), (0.48, "#ae907a"), (0.54, "#917662"), (1, "#8c715d")],
        rim="#3a2a22", low="#664e40", top="#f3dcc0", glint="#fff1dc", glow="#a08470"),
}


def paint_pill(name: str) -> tuple[np.ndarray, np.ndarray]:
    p = PILLS[name]
    w, h, r = PILL_W, PILL_H, PILL_R
    outer = mask_from(rrect(0, 0, w, h, r), w, h)
    face_m = mask_from(rrect(3, 3, w - 3, h - 5, r - 3), w, h)
    col = np.broadcast_to(vgrad(h, [(0, p["low"]), (1, p["low"])])[:, None, :], (h, w, 3)).copy()
    col = over(col, hexrgb(p["rim"]), np.ones((h, w), np.float32) * 0)
    # the dark rim: the whole pill, then the bottom lip, then the face
    base = np.zeros((h, w, 3), np.float32) + hexrgb(p["rim"])
    lip = mask_from(rrect(2, 2, w - 2, h - 2, r - 2), w, h)
    base = over(base, hexrgb(p["low"]), lip)
    face = np.broadcast_to(vgrad(h, p["face"])[:, None, :], (h, w, 3))
    base = over(base, face, face_m)
    # the soft glow low on the face and the shine along the top
    y = (np.arange(h)[:, None] + 0.5) / h
    d = inside_distance(face_m)
    glow = smoothstep(0.62, 0.92, y) * smoothstep(0, 6, d) * 0.35
    base = over(base, hexrgb(p["glow"]), glow * face_m)
    shine_m = mask_from(rrect(14, 7, w - 14, 30, 11), w, h)
    shine = shine_m * smoothstep(0.30, 0.06, y) * 0.55
    base = over(base, hexrgb(p["top"]), shine)
    edge = (smoothstep(2.5, 0.5, d) * face_m) * smoothstep(0.5, 0.0, y)
    base = over(base, hexrgb(p["glint"]), edge * 0.9)
    return base, outer


# --- navy cloth banner ---------------------------------------------------------
# The sidebar's banner (potions ref, x 15-225): cloth #21273E at the top to
# #1C2335 lower, a lighter hem of #39405A / #353958 three px wide at the
# edges, a faint stitch line six px in (#262C3E). 256 x 512; SliceCenter
# (40, 120, 216, 440). The top holds the brass rod's knobs: they are drawn by
# the game as part of the rod, so the cloth's top is plain.
def paint_banner() -> tuple[np.ndarray, np.ndarray]:
    w, h = 256, 512
    cloth = mask_from(rrect(0, 0, w, h, 6), w, h)
    col = np.broadcast_to(vgrad(h, [(0, "#232a42"), (0.5, "#1f263b"), (1, "#1b2234")])[:, None, :], (h, w, 3)).copy()
    # a fine weave and slow folds
    weave = (noise(h, w, 2.2, 1) * 0.5 + noise(h, w, 1.3, 2) * 0.5) * 3.0
    folds = noise(h, w, 60, 3) * 5.0
    col += (weave + folds)[..., None]
    d = inside_distance(cloth)
    hem = smoothstep(7, 3, d)
    col = over(col, hexrgb("#3a4260"), hem * 0.9)
    col = over(col, hexrgb("#12172a"), smoothstep(2, 0, d) * 0.8)
    # stitches: dashes along a line ten px in
    ring = np.abs(d - 13) < 1.1
    yy, xx = np.mgrid[0:h, 0:w]
    dash = ((xx + yy) // 9) % 2 == 0
    col = over(col, hexrgb("#4a5274"), (ring & dash).astype(np.float32) * 0.55)
    # the hem along the top: a folded-over band with the rod's shadow
    top = smoothstep(46, 40, yy.astype(np.float32)) * cloth
    col = over(col, hexrgb("#2b3350"), top * 0.85)
    col = over(col, hexrgb("#3b4464"), (np.abs(yy - 41) < 1.5).astype(np.float32) * 0.9)
    col = over(col, hexrgb("#0e1220"), smoothstep(12, 0, yy.astype(np.float32)) * 0.6)
    return col, cloth


# The swallowtail foot (potions ref, y 640-735): the navy cloth comes to a V
# notch whose point is up at the middle, with a gold-orange band (#F9B417 /
# #FDAD09) laid under it 15 px lower. 256 x 160, stretched to the banner's
# width.
def paint_banner_foot() -> tuple[np.ndarray, np.ndarray]:
    w, h = 256, 160
    notch = 70
    gold = [(0, 0), (w, 0), (w, h - 2), (w / 2, h - notch - 2), (0, h - 2)]
    cloth = [(0, 0), (w, 0), (w, h - 26), (w / 2, h - notch - 26), (0, h - 26)]
    gm = mask_from(poly(gold), w, h)
    cm = mask_from(poly(cloth), w, h)
    col = np.zeros((h, w, 3), np.float32) + hexrgb("#c86a08")
    band = np.broadcast_to(vgrad(h, [(0, "#fdbe2a"), (0.7, "#f9a714"), (1, "#e08608")])[:, None, :], (h, w, 3))
    gd = inside_distance(np.vstack([np.ones((40, w), np.float32), gm]))[40:]
    col = over(col, band, smoothstep(1.5, 3.5, gd))
    col = over(col, hexrgb("#ffe08a"), (np.abs(gd - 4) < 1.2).astype(np.float32) * 0.5)
    cl = np.broadcast_to(vgrad(h, [(0, "#1d2438"), (1, "#1a2032")])[:, None, :], (h, w, 3)).copy()
    cl += noise(h, w, 2.2, 4)[..., None] * 3
    # the cloth carries on above the foot: no hem along its top
    cd = inside_distance(np.vstack([np.ones((40, w), np.float32), cm]))[40:]
    cl = over(cl, hexrgb("#3a4260"), smoothstep(7, 3, cd) * 0.9)
    cl = over(cl, hexrgb("#12172a"), smoothstep(2, 0, cd) * 0.8)
    col = over(col, cl, cm)
    # the cloth's shadow on the gold band
    shadow = np.clip(cv2.GaussianBlur(cm, (0, 0), 3) - cm, 0, 1)
    col = over(col, hexrgb("#5a2a04"), shadow * 0.6)
    alpha = np.maximum(gm, cm)
    return col, alpha


# --- the open row's gold ribbon tag -------------------------------------------
# Potions ref, x 10-258, y 393-470: gold with a crease a third of the way
# down (#B67412), a darker band at the middle (#D98D06), #FDA705 below,
# #CA6002 at the bottom and a dark edge #3E180C; the left end folds back
# under (darker, bottom-left). The reference's right end comes to a point
# (x 225-258); here it is cut flat, its corners just eased (request: "make
# the yellow highlight's right edge a flat edge instead").
# 512 x 160; SliceCenter (48, 40, 420, 120).
def paint_ribbon() -> tuple[np.ndarray, np.ndarray]:
    w, h = 512, 160
    body = [(18, 6), (w - 10, 6), (w - 6, 10), (w - 6, h - 14), (w - 10, h - 10), (18, h - 10)]
    fold = [(0, h - 40), (30, h - 40), (30, h), (14, h)]
    bm = mask_from(poly(body), w, h)
    fm = mask_from(poly(fold), w, h)
    col = np.zeros((h, w, 3), np.float32) + hexrgb("#3e180c")
    fold_c = np.zeros((h, w, 3), np.float32) + hexrgb("#a8560a")
    col = over(col, fold_c, cv2.erode(fm, np.ones((3, 3), np.uint8)))
    face = np.broadcast_to(vgrad(h, [
        (0.0, "#ffd65a"), (0.08, "#fcc738"), (0.30, "#fdbf22"), (0.34, "#c47e14"), (0.37, "#f6c21c"),
        (0.48, "#e8a40c"), (0.56, "#d98d06"), (0.64, "#fdaa04"), (0.86, "#fca605"), (0.93, "#d76c03"),
        (1.0, "#b55202")])[:, None, :], (h, w, 3))
    d = inside_distance(bm)
    col = over(col, face, smoothstep(2.0, 4.0, d))
    col = over(col, hexrgb("#fff0b0"), (np.abs(d - 5) < 1.3).astype(np.float32) * smoothstep(0.55, 0.2, np.arange(h)[:, None] / h) * 0.6)
    # the fold's shadow where the ribbon passes over it
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    col = over(col, hexrgb("#7a3a06"), smoothstep(60, 18, xx) * smoothstep(h * 0.55, h, yy) * bm * 0.35)
    alpha = np.maximum(bm, fm)
    return col, alpha


# --- the navy material card -----------------------------------------------------
# Materials ref, card x 480-670, y 225-413: body #1C1F29 (a touch lighter at
# the top, #1B202D), rim a light steel blue #6687BC / #7489AE two to three px
# wide, brighter at the top and bottom, dark #111826 just outside it.
# 256 x 256, radius 22; SliceCenter (32, 32, 224, 224).
def paint_card() -> tuple[np.ndarray, np.ndarray]:
    w = h = 256
    r = 22
    outer = mask_from(rrect(0, 0, w, h, r), w, h)
    d = inside_distance(outer)
    col = np.broadcast_to(vgrad(h, [(0, "#1f2432"), (0.5, "#1c1f2a"), (1, "#191c26")])[:, None, :], (h, w, 3)).copy()
    yy = np.mgrid[0:h, 0:w][0].astype(np.float32) / h
    rim = np.broadcast_to(vgrad(h, [(0, "#7a9ccf"), (0.12, "#5c6f94"), (0.5, "#4c5a76"), (0.88, "#5d6c8c"), (1, "#7489ae")])[:, None, :], (h, w, 3))
    col = over(col, rim, smoothstep(5.0, 3.0, d))
    col = over(col, hexrgb("#0e1320"), smoothstep(1.6, 0.4, d))
    col = over(col, hexrgb("#2e3340"), (np.abs(d - 9) < 1.5).astype(np.float32) * smoothstep(0.85, 0.97, yy) * 0.8)
    col = over(col, hexrgb("#ffffff"), smoothstep(30, 5, d) * smoothstep(0.25, 0, yy) * 0.04)
    return col, outer


# --- the rarity banner -------------------------------------------------------
# Work ref, x 562-1110, y 18-102: navy #2B3656 .. #26304F, a thin gold top
# rim #FAC861, a thick orange rim below (#E84809 to #802A15), a dark outer
# line, and a teal diamond (#00B0C6 / #129EB6) in a gold-orange frame at each
# end, half outside the pill. 1024 x 168; SliceCenter (170, 20, 854, 148).
def paint_rarity_banner() -> tuple[np.ndarray, np.ndarray]:
    w, h = 1024, 168
    cap = 70  # half the diamond's diagonal
    px0, px1 = cap, w - cap
    outer = mask_from(rrect(px0, 6, px1, h - 6, (h - 12) / 2), w, h)
    rimm = mask_from(rrect(px0 + 6, 12, px1 - 6, h - 12, (h - 24) / 2), w, h)
    face = mask_from(rrect(px0 + 14, 22, px1 - 14, h - 24, (h - 46) / 2), w, h)
    col = np.zeros((h, w, 3), np.float32) + hexrgb("#2a1608")
    rim = np.broadcast_to(vgrad(h, [(0, "#ffe9a0"), (0.15, "#fac861"), (0.5, "#f6a531"), (0.8, "#e85a10"), (1, "#8a2e12")])[:, None, :], (h, w, 3))
    col = over(col, rim, rimm)
    navy = np.broadcast_to(vgrad(h, [(0, "#344068"), (0.3, "#2b3656"), (1, "#222a46")])[:, None, :], (h, w, 3))
    col = over(col, hexrgb("#5a2a10"), mask_from(rrect(px0 + 12, 20, px1 - 12, h - 20, (h - 40) / 2), w, h))
    col = over(col, navy, face)
    fd = inside_distance(face)
    col = over(col, hexrgb("#4a5888"), (np.abs(fd - 2.5) < 1.2).astype(np.float32) * 0.5)
    alpha = outer.copy()
    for cx in (cap + 8, w - cap - 8):
        cy = h / 2
        for rad, colour in ((66, "#3a1a08"), (60, "#e88a14"), (52, "#ffc642"), (44, "#b05a0a"), (40, None)):
            m = mask_from(poly([(cx, cy - rad), (cx + rad, cy), (cx, cy + rad), (cx - rad, cy)]), w, h)
            if colour is None:
                gem = np.broadcast_to(vgrad(h, [(0, "#9ff6ff"), (0.35, "#22c8dc"), (0.6, "#05aec4"), (1, "#0a6e8a")])[:, None, :], (h, w, 3))
                col = over(col, gem, m)
                hi = mask_from(poly([(cx, cy - rad + 6), (cx + rad - 14, cy - 8), (cx, cy - 4), (cx - rad + 14, cy - 8)]), w, h)
                col = over(col, hexrgb("#d8fdff"), hi * 0.55)
            else:
                col = over(col, hexrgb(colour), m)
            alpha = np.maximum(alpha, m)
    return col, alpha


# --- STRIKE and AUTO plates ------------------------------------------------------
# Work ref STRIKE x 490-968, y 752-902: a chamfered gold plate. Top bevel
# #FEF155, face #FED410 at the top to #FCC60A / #FEC104 lower, a pale line
# (#FEE4A1) then an orange lower bevel #FC6804 .. #FFB906, outline #621D0B.
# AUTO x 985-1232, y 765-895: navy face #2D3656 to #1F2742 and #15182C, a
# lighter top bevel #4F5592 / #7A7198.
# 1024 x 320 and 512 x 264; SliceCenter (96, 96, 928, 224) / (80, 80, 432, 184).
def paint_plate(w: int, h: int, chamfer: int, face_stops, top_bevel: str, low_bevel, outline: str, line: str):
    def octa(inset: float):
        c = chamfer - inset * 0.41
        return [(c + inset, inset), (w - c - inset, inset), (w - inset, c + inset), (w - inset, h - c - inset),
                (w - c - inset, h - inset), (c + inset, h - inset), (inset, h - c - inset), (inset, c + inset)]
    outer = mask_from(poly(octa(2)), w, h)
    bevel = mask_from(poly(octa(7)), w, h)
    face = mask_from(poly(octa(22)), w, h)
    col = np.zeros((h, w, 3), np.float32) + hexrgb(outline)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    lowb = np.broadcast_to(vgrad(h, low_bevel)[:, None, :], (h, w, 3))
    col = over(col, lowb, bevel)
    # the upper bevel: lit from above, a lighter wedge over the top half
    col = over(col, hexrgb(top_bevel), bevel * smoothstep(h * 0.55, h * 0.35, yy))
    fc = np.broadcast_to(vgrad(h, face_stops)[:, None, :], (h, w, 3))
    col = over(col, fc, face)
    fd = inside_distance(face)
    col = over(col, hexrgb(line), (np.abs(fd - 1.5) < 1.2).astype(np.float32) * 0.7)
    col = over(col, hexrgb("#ffffff"), face * smoothstep(h * 0.42, h * 0.1, yy) * smoothstep(0, 40, fd) * 0.10)
    return col, outer


def paint_strike():
    return paint_plate(1024, 320, 72,
                       [(0, "#ffe23a"), (0.25, "#fed410"), (0.6, "#fcc60a"), (1, "#fec104")],
                       "#fff176",
                       [(0, "#ffd84a"), (0.5, "#fcb010"), (0.75, "#fc6804"), (1, "#fb8a04")],
                       "#5e1d0a", "#fee4a1")


def paint_auto():
    return paint_plate(512, 264, 60,
                       [(0, "#323c5e"), (0.35, "#2b3454"), (0.7, "#20284a"), (1, "#1a2040")],
                       "#6a6aa0",
                       [(0, "#55609a"), (0.5, "#3a4272"), (1, "#141830")],
                       "#0b0d1c", "#4a5280")


# --- the wheel's prize ribbon -----------------------------------------------
# Wheel ref, x 415-780, y 540-665: a navy ribbon (#1E2848 .. #2A3560) with a
# gold edge, bowed, whose ends fold back behind it. 768 x 256; SliceCenter
# (150, 40, 618, 216).
def paint_prize_ribbon():
    w, h = 768, 256
    tails = []
    for side in (0, 1):
        x0 = 0 if side == 0 else w - 120
        pts = [(x0, 60), (x0 + 120, 80), (x0 + 120, h - 30), (x0, h - 20), (x0 + 40, h / 2 + 20)] if side == 0 else \
              [(x0 + 120, 60), (x0, 80), (x0, h - 30), (x0 + 120, h - 20), (x0 + 80, h / 2 + 20)]
        tails.append(mask_from(poly(pts), w, h))
    body = mask_from(rrect(70, 20, w - 70, h - 40, 26), w, h)
    col = np.zeros((h, w, 3), np.float32) + hexrgb("#141a30")
    tailc = np.broadcast_to(vgrad(h, [(0, "#1a2240"), (1, "#121830")])[:, None, :], (h, w, 3))
    alpha = body.copy()
    for t in tails:
        col = over(col, tailc, cv2.erode(t, np.ones((5, 5), np.uint8)))
        alpha = np.maximum(alpha, t)
    gold = np.broadcast_to(vgrad(h, [(0, "#ffe08a"), (0.5, "#f6b030"), (1, "#c06a10")])[:, None, :], (h, w, 3))
    col = over(col, gold, body)
    inner = mask_from(rrect(78, 28, w - 78, h - 48, 20), w, h)
    navy = np.broadcast_to(vgrad(h, [(0, "#2c3862"), (0.5, "#232d52"), (1, "#1c2444")])[:, None, :], (h, w, 3))
    col = over(col, navy, inner)
    return col, alpha


# --- finished cuts ---------------------------------------------------------------
def load_cut(name: str) -> tuple[np.ndarray, np.ndarray]:
    im = np.asarray(Image.open(CUTS / f"{name}.png").convert("RGBA"), np.float32)
    return im[..., :3], im[..., 3] / 255


def ref_rgb(ref: str) -> np.ndarray:
    return np.asarray(Image.open(REFS / f"{ref}.webp").convert("RGB"))


def finish_chalkboard():
    """The hanging chalkboard (market, x 832-1316, y 46-198) with its words
    and underline painted out; the anvil doodle and the board stay."""
    rgb, a = load_cut("chalkboard")
    img = rgb.astype(np.uint8)
    h, w = a.shape
    lum = img.astype(np.float32) @ np.array([0.3, 0.55, 0.15], np.float32)
    # chalk: light or yellow-ish or teal strokes on the dark slate, inside the frame
    frame_in = np.zeros((h, w), np.uint8)
    frame_in[62:129, 34:345] = 1  # the words and the underline (x 866-1177, y 108-175): the slate only
    chalk = ((lum > 70) | (img[..., 1].astype(int) - img[..., 0] > 25)).astype(np.uint8) & frame_in
    chalk = cv2.dilate(chalk, np.ones((5, 5), np.uint8), iterations=2)
    bgr = cv2.cvtColor(img, cv2.COLOR_RGB2BGR)
    fixed = cv2.inpaint(bgr, chalk * 255, 7, cv2.INPAINT_TELEA)
    fixed = cv2.cvtColor(fixed, cv2.COLOR_BGR2RGB).astype(np.float32)
    # a soft blur over the patched part only, so no smears show
    soft = cv2.GaussianBlur(fixed, (0, 0), 2.5)
    m = cv2.GaussianBlur(chalk.astype(np.float32), (0, 0), 2)[..., None]
    out = fixed * (1 - m) + soft * m
    return out, a


def finish_awning():
    """The market's teal and cream awning (x 288-1532, y 170-270), cut whole:
    it hangs in front of the chalkboard's bottom edge in the reference, so
    the cut starts below the board."""
    img = ref_rgb("market")
    x0, y0, x1, y1 = 286, 172, 1534, 272
    region = img[y0:y1, x0:x1].astype(np.float32)
    h, w = region.shape[:2]
    # the scallops' bottom edge against the dark shop: keep what's lighter or
    # more saturated than the dim background behind it
    hsv = cv2.cvtColor(region.astype(np.uint8), cv2.COLOR_RGB2HSV).astype(np.float32)
    sat, val = hsv[..., 1], hsv[..., 2]
    keep = ((val > 95) | ((sat > 90) & (val > 70))).astype(np.uint8)
    keep[:40] = 1  # the roll at the top is all awning
    keep = cv2.morphologyEx(keep, cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8))
    n, labels, stats, _ = cv2.connectedComponentsWithStats(keep, 8)
    big = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
    keep = (labels == big).astype(np.uint8)
    # fill holes
    inv = 1 - keep
    n, labels, stats, _ = cv2.connectedComponentsWithStats(inv, 4)
    for i in range(1, n):
        x, y, ww, hh, area = stats[i]
        if not (y + hh >= h) and area < 4000:
            keep[labels == i] = 1
    alpha = cv2.GaussianBlur(keep.astype(np.float32), (3, 3), 0.8)
    return region, alpha


def finish_shelf():
    """The long market shelf (x 303-1602, y 488-648) with its two brackets.
    The bottles stand on its top; their feet are painted out by copying the
    plank's own grain from beside each bottle."""
    img = ref_rgb("market").astype(np.float32)
    x0, y0, x1, y1 = 303, 486, 1603, 650
    region = img[y0:y1, x0:x1].copy()
    h, w = region.shape[:2]
    # the plank's top and front, y 490-562; bottles' feet cover x ranges on its top
    feet = [(420, 585), (718, 880), (1012, 1186), (1318, 1496)]
    top0, top1 = 488 - y0, 532 - y0
    for fx0, fx1 in feet:
        a0, a1 = fx0 - x0, fx1 - x0
        width = a1 - a0
        # take the grain from the left of the bottle (or the right at the shelf's start)
        s0 = a0 - width if a0 - width > 6 else a1
        region[top0:top1, a0:a1] = region[top0:top1, s0:s0 + width].copy()
        # soften the seams
        for edge in (a0, a1):
            lo, hi = max(edge - 4, 0), min(edge + 4, w)
            region[top0:top1, lo:hi] = cv2.GaussianBlur(region[top0:top1, lo:hi], (0, 0), 1.5)
    # what is shelf: the plank (rows 490..562 across), the brackets at each end
    alpha = np.zeros((h, w), np.float32)
    plank = mask_from(poly([(2, 492 - y0), (w - 2, 492 - y0), (w - 2, 562 - y0), (2, 562 - y0)]), w, h)
    alpha = np.maximum(alpha, plank)
    for bx in (330 - x0, 1533 - x0):
        br = mask_from(poly([(bx, 560 - y0), (bx + 46, 560 - y0), (bx + 46, 648 - y0), (bx + 24, 648 - y0), (bx, 590 - y0)]), w, h)
        alpha = np.maximum(alpha, br)
    # the brackets' outlines from the picture: keep pixels lighter than the wall
    lum = region @ np.array([0.3, 0.55, 0.15], np.float32)
    bracket_zone = np.zeros_like(alpha)
    bracket_zone[562 - y0:, :] = 1
    alpha = np.where(bracket_zone > 0, alpha * smoothstep(45, 75, lum), alpha)
    return region, alpha


def finish_combo():
    """The orange flame that sweeps under the combo count (work, x 1330-1660,
    y 100-310), without the dark splat and the words: the game writes the
    count with a thick dark outline over it."""
    img = ref_rgb("work")
    x0, y0, x1, y1 = 1330, 96, 1662, 312
    region = img[y0:y1, x0:x1].copy()
    h, w = region.shape[:2]
    f = region.astype(np.float32)
    lum = f @ np.array([0.3, 0.55, 0.15], np.float32)
    dark = (lum < 48).astype(np.uint8)
    splat = cv2.morphologyEx(dark, cv2.MORPH_CLOSE, np.ones((25, 25), np.uint8))
    n, labels, stats, _ = cv2.connectedComponentsWithStats(splat, 8)
    big = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
    splat = (labels == big).astype(np.uint8)
    hull = cv2.convexHull(cv2.findNonZero(splat))
    hullm = np.zeros((h, w), np.uint8)
    cv2.fillConvexPoly(hullm, hull, 1)
    hullm = cv2.dilate(hullm, np.ones((5, 5), np.uint8))
    # flame: hot orange-yellow, well above the wooden background behind it
    hot = np.clip((f[..., 0] - 170) / 60, 0, 1) * np.clip((f[..., 0] - f[..., 2] - 90) / 60, 0, 1)
    hot = np.maximum(hot, np.clip((lum - 170) / 50, 0, 1))
    hot = hot * (1 - hullm)
    # only the sweep and its sparks, not lit wood: keep pieces of some size
    m = (hot > 0.35).astype(np.uint8)
    n, labels, stats, _ = cv2.connectedComponentsWithStats(m, 8)
    keep = np.zeros_like(m)
    for i in range(1, n):
        if stats[i, cv2.CC_STAT_AREA] >= 6:
            keep[labels == i] = 1
    alpha = hot * cv2.dilate(keep, np.ones((3, 3), np.uint8))
    alpha[:45, :70] = 0  # a lit plank end at the top left, not flame
    alpha = cv2.GaussianBlur(alpha.astype(np.float32), (0, 0), 0.7)
    colour = np.clip(f * 1.05 + np.array([10, 0, -10], np.float32), 0, 255)
    return colour, np.clip(alpha, 0, 1)


def finish_prize_wings():
    """The winged prize bottle without the hard edge its cut left round the
    glow behind it: the bottle, its stopper, the halo and the wings stay
    as cut; the glow between them fades out from the bottle's middle."""
    rgb, alpha = load_cut("prize_wings")
    f = rgb.astype(np.float64) / 255.0 if rgb.dtype != np.float64 else rgb
    a = alpha.astype(np.float64)
    a = a / 255.0 if a.max() > 1.0 else a
    mx, mn = f.max(-1), f.min(-1)
    sat = (mx - mn) / np.maximum(mx, 1e-6)
    h, w = a.shape
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float64)
    # where the objects are in the 228x170 cut
    body = ((xx - 114) / 60) ** 2 + ((yy - 128) / 50) ** 2 <= 1
    stopper = ((xx - 114) / 21) ** 2 + ((yy - 60) / 22) ** 2 <= 1
    collar = (xx >= 89) & (xx <= 139) & (yy >= 70) & (yy <= 88)
    neck = (xx >= 97) & (xx <= 131) & (yy >= 86) & (yy <= 104)
    ring = ((xx - 114) / 42) ** 2 + ((yy - 22) / 15) ** 2 <= 1
    hole = ((xx - 114) / 31) ** 2 + ((yy - 22) / 8) ** 2 <= 1
    wing = (sat < 0.42) & (mx > 0.55)
    wing = np.asarray(Image.fromarray((wing * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) > 0
    keep = body | stopper | collar | neck | (ring & ~hole) | wing
    soft = np.asarray(
        Image.fromarray((keep * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))
    ).astype(np.float64) / 255.0
    r = np.hypot((xx - 114) / 1.25, yy - 92)
    fall = np.clip(1 - (r - 34) / 46, 0, 1)
    fall = fall * fall * (3 - 2 * fall)
    a = a * (soft + (1 - soft) * fall * 0.95)
    return rgb, (a * 255.0 if alpha.max() > 1.0 else a).astype(alpha.dtype)


def copy_cut(cut: str):
    return load_cut(cut)


# name: (painter, manifest description)
PIECES: dict[str, tuple] = {
    "RefPillGold": (lambda: paint_pill("RefPillGold"),
                    "Glossy gold pill button after the reference screens' Use / price / Spin buttons, 256x104. "
                    "SliceCenter 52,50,204,54 with SliceScale = height/104 keeps round ends."),
    "RefPillWood": (lambda: paint_pill("RefPillWood"),
                    "Glossy brown wooden pill button (unselected filters and views, Auto Add), 256x104. "
                    "SliceCenter 52,50,204,54."),
    "RefPillGreen": (lambda: paint_pill("RefPillGreen"),
                     "Glossy green pill button (Robux prices), 256x104. SliceCenter 52,50,204,54."),
    "RefPillGrey": (lambda: paint_pill("RefPillGrey"),
                    "Warm grey pill button (Bought, Owned, disabled), 256x104. SliceCenter 52,50,204,54."),
    "RefBanner": (paint_banner,
                  "Navy cloth banner for the sidebar: hem along the top, stitched edges, 256x512. "
                  "SliceCenter 40,120,216,440."),
    "RefBannerFoot": (paint_banner_foot,
                      "The sidebar banner's swallowtail foot: navy cloth with a V notch over a gold band, 256x160, stretched."),
    "RefRibbon": (paint_ribbon,
                  "Gold ribbon tag with a flat right end and a fold at the left (the open sidebar row), 512x160. "
                  "SliceCenter 48,40,420,120."),
    "RefCard": (paint_card,
                "Dark navy card with a light steel-blue rim (material cards), 256x256. SliceCenter 32,32,224,224."),
    "RefRarityBanner": (paint_rarity_banner,
                        "Navy pill with a gold and orange rim and teal diamond end caps (the find banner), 1024x168. "
                        "SliceCenter 170,20,854,148."),
    "RefStrike": (paint_strike,
                  "Chamfered gold STRIKE plate with bevels, 1024x320. SliceCenter 96,96,928,224."),
    "RefAuto": (paint_auto,
                "Chamfered navy AUTO plate with bevels, 512x264. SliceCenter 80,80,432,184."),
    "RefPrizeRibbon": (paint_prize_ribbon,
                       "Navy ribbon with a gold edge and folded tails (the wheel's prize card), 768x256. "
                       "SliceCenter 150,40,618,216."),
    "RefChalkboard": (finish_chalkboard,
                      "Hanging chalkboard with ropes and an anvil doodle, words painted out, cut from the market reference."),
    "RefAwning": (finish_awning, "Teal and cream scalloped awning, cut from the market reference."),
    "RefShelf": (finish_shelf, "Long wooden market shelf with brass brackets, cut from the market reference."),
    "RefComboFlame": (finish_combo, "Orange flame sweeping under the combo count, cut from the work reference."),
}

CUT_PIECES = {
    "RefTitlePotion": ("title_potion", "Round potion bottle beside the Potions title"),
    "RefTitleAnvil": ("title_anvil", "Golden anvil with sparks beside the Materials title"),
    "RefSwooshPotions": ("swoosh_potions", "Orange swoosh under the Potions title"),
    "RefSwooshMaterials": ("swoosh_materials", "Orange swoosh under the Materials title"),
    "RefSwooshWheel": ("swoosh_wheel", "Orange swoosh with an arrowhead under the Daily Wheel title"),
    "RefPropCrate": ("prop_crate", "Crate of glowing amber crystals (menu corner prop)"),
    "RefPropAnvilStump": ("prop_anvil_stump", "Anvil with a hammer on a tree stump (menu corner prop)"),
    "RefPropHotAnvil": ("prop_hot_anvil", "Anvil with glowing metal and tongs (menu corner prop)"),
    "RefPropAnvilHammer": ("prop_anvil_hammer", "Hammer on a glowing anvil (menu corner prop)"),
    "RefPropStumpAnvil": ("prop_stump_anvil_small", "Anvil with a gem hammer on stumps (menu corner prop)"),
    "RefPackStarter": ("pack_starter", "Wooden crate of potions and coins (Starter Pack)"),
    "RefPackBundle": ("pack_bundle", "Open chest of potions and coins (Forger's Bundle)"),
    "RefPassCrown": ("pass_crown", "Gold crown with teal gems (VIP pass)"),
    "RefPassHourglass": ("pass_hourglass", "Hourglass (2x Money pass)"),
    "RefPassPotion": ("pass_potion", "Round potion with a lightning mark (Long Brews pass)"),
    "RefPassStall": ("pass_stall", "Market stall with a striped awning (Big Market pass)"),
    "RefIconRetry": ("icon_retry", "Gold circular arrow (Retry Credits)"),
    "RefIconHammerRetry": ("icon_hammer_retry", "Gold hammer (Lost a rare nail)"),
    "RefIconCoin": ("icon_coin", "Shiny gold coin (the coin counter)"),
    "RefIconMouse": ("icon_mouse", "Mouse with a red left button (the STRIKE plate)"),
    "RefWheelPointer": ("wheel_pointer", "Gold diamond pointer at the top of the wheel"),
    "RefBlueprint": ("blueprint", "Teal blueprint circle and sketches behind the hammer"),
}
for _name, (_cut, _desc) in CUT_PIECES.items():
    PIECES[_name] = ((lambda c=_cut: copy_cut(c)), _desc + ", cut from the user's reference screen.")
PIECES["RefPrizeWings"] = (
    finish_prize_wings,
    "Winged golden potion with a halo (the wheel's prize), cut from the user's reference screen, "
    "the glow behind it faded out from the middle.",
)


def update_manifest(names: list[str]) -> None:
    items = json.loads(MANIFEST.read_text())
    by = {t["name"]: t for t in items}
    for name in names:
        entry = {
            "name": name,
            "file": f"{name}.png",
            "kind": "ui",
            "baseMaterial": None,
            "studsPerTile": None,
            "pattern": "Organic",
            "description": PIECES[name][1],
            "source": "UI/Reference screens (tools/ui_art)",
        }
        if name in by:
            by[name].update(entry)
        else:
            items.append(entry)
    MANIFEST.write_text(json.dumps(items, indent=2) + "\n")


def main() -> None:
    names = sys.argv[1:] or list(PIECES)
    for name in names:
        rgb, alpha = PIECES[name][0]()
        path = save(name, rgb, alpha)
        w, h = Image.open(path).size
        print(f"{name}: {w}x{h} -> {path.relative_to(ROOT)}")
    update_manifest(names)


if __name__ == "__main__":
    main()
