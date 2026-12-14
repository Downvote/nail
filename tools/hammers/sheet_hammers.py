#!/usr/bin/env python3
"""The reference-sheet hammers (34 of the first sheets, 20 generic themes, 24 material themes), remodelled by hand with the hammer kit (hammerkit.py)
after the basic hammer (basic.py).

Request: "Uss the basic hammer you make as a reference as to how the meshy
hammer models should be remodelled to be simpler and without artifacts,
while still keeping the details."

Each is the hammer Meshy made from the sheet (meshy_img/<id>: its crop and
model), drawn again as clean low-poly parts: the sheet's block head (or a
log, a drum, rough rock, an orb), its theme's ornament (crystals, flowers,
leaves, mushrooms, gears, pipes, stars, a crescent, a sunburst, wings,
fins, waves, coral, an emblem), the gold cup socket and the wrapped handle.
Small details are paint: edge lines, seams, panels, grain, moss, spots.
No streaks: glow comes only from round gems and cores.

    python3 tools/hammers/sheet_hammers.py             # every one, a review sheet
    python3 tools/hammers/sheet_hammers.py frosthammer  # some
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import hammerkit as kit  # noqa: E402
from hammerkit import (ACCENT, ACCENT2, DARK, END, GEM, GEM2, GOLD, HEAD, LAVENDER, SHAFT, TRIM, VIOLET_GEM, Block,  # noqa: E402
                 Design, Paint, blade, crescent_outline, crystal, disc, gear_outline, kite_gem, leaf,
                 log, mushroom, plate, ring, rock, spike, star_outline, tapered, tube)

OUT = HERE / "out"

# ---------------------------------------------------------------- palettes

STONE = LAVENDER
GREY = Paint("#4E4A5E", "#7A7490", "#B4AECA", "#E8E4F6", "#34304A")
BLUE_STONE = Paint("#3A4790", "#5F6CC4", "#A9B2F2", "#E6EAFF", "#2A3170")
DEEP_BLUE = Paint("#14306E", "#2550A8", "#5A8AE0", "#B4D0FF", "#0E2250")
SLATE = Paint("#2E2A40", "#4C4766", "#7D7798", "#B8B2D8", "#1E1A2C")
DARK_ROCK = Paint("#241C2C", "#3E3248", "#6A5A78", "#A898B8", "#160F1C")
BROWN_ROCK = Paint("#3A2218", "#6A3C28", "#9C6448", "#D8A080", "#24140E")
PURPLE_ROCK = Paint("#3E2F86", "#5E4DBC", "#9A8CEE", "#DCD4FF", "#2A1F60")
PURPLE = Paint("#3A2A7E", "#5C48B0", "#9480E0", "#D2C6FF", "#281C5C")
ICE = Paint("#2F63C8", "#6FB0FF", "#D6F0FF", "#F4FBFF", "#24489A", 0.18, 0.0)
LILAC = Paint("#5A2EB8", "#9A6AF0", "#E4D4FF", "#F8F2FF", "#3E1E86", 0.18, 0.0)
MAGENTA = Paint("#8A1E8E", "#D24AD6", "#FFC2FA", "#FFF0FE", "#5E1062", 0.18, 0.0)
WOOD = Paint("#4E2E1A", "#7E5232", "#B3825A", "#E2B98E", "#3A2012", 0.7, 0.0)
LEAF = Paint("#2F5A16", "#6A9E32", "#B8E070", "#E2F8B0", "#22420E", 0.6, 0.0)
PINK = Paint("#A0456E", "#E884B2", "#FFD2E8", "#FFF0F8", "#7A2F52", 0.5, 0.0)
PETAL = Paint("#B0607A", "#F0A8B8", "#FFE4EA", "#FFF6F8", "#86404E", 0.5, 0.0)
YELLOW = Paint("#B07A10", "#F2C230", "#FFEFA0", None, None, 0.5, 0.0)
ORANGE = Paint("#8A2A0C", "#E0661C", "#FFB45A", "#FFE2B0", "#6A1E08", 0.5, 0.0)
SHARD = Paint("#1E1420", "#3A2632", "#5E3E48", "#FF9A4A", "#120A10", 0.3, 0.0)  # dark shards, ember-lit edges
VOID = Paint("#1A0E2C", "#38205A", "#6E48A8", "#B79AF0", "#120820", 0.35, 0.0)
DUSK = Paint("#2A1650", "#4E2C8E", "#8A5CD6", "#D2B8FF", "#1C0E3A", 0.35, 0.0)
WATER = Paint("#1A4E96", "#3A88D6", "#A6DAFF", "#F0FAFF", "#10366E", 0.25, 0.0)
FOAM = Paint("#7FB6E8", "#CBE8FF", "#FFFFFF", None, None, 0.4, 0.0)
BRASS = Paint("#6E4A1A", "#B8853A", "#E8C27A", "#FFF0C8", "#4E3210", 0.35, 0.8)
UMBER = Paint("#3A2618", "#5E4030", "#8A6650", "#C8A488", "#24160C")
GOLD_HEAD = Paint("#8A4A12", "#D8962E", "#FFD066", "#FFF2C0", "#6E3A0C", 0.35, 0.8)
CREAM = Paint("#B9A68A", "#E6D8BE", "#FFF8EA", None, None, 0.6, 0.0)
MUSH_PINK = Paint("#9A2E76", "#E25AB4", "#FFB0E4", "#FFE6F6", "#6E1E54", 0.5, 0.0)
MUSH_BLUE = Paint("#2E5EA8", "#5AA0E8", "#B6E0FF", "#EAF6FF", "#1E3E7A", 0.5, 0.0)
MUSH_RED = Paint("#8E1E1E", "#D8403A", "#FF9A8A", "#FFE0D8", "#6A1010", 0.5, 0.0)
STEM = Paint("#B8A88E", "#E8DCC6", "#FFF8EC", None, None, 0.6, 0.0)
# the generic themes' (reference/generic_themes.png)
TAN = Paint("#6E4A2C", "#AE8458", "#DEBE92", "#FFF0D8", "#4E321C", 0.65, 0.0)
CLAY = Paint("#5A3220", "#94583A", "#C8885E", "#F0C4A0", "#3C2014", 0.62, 0.0)
LEATHER = Paint("#2A170E", "#54301E", "#86563A", "#C08E6C", "#1C0E08", 0.7, 0.0)
CLOTH = Paint("#5E0E14", "#B0242C", "#EE6A6E", "#FFD0D0", "#420A0E", 0.75, 0.0)
SLIME = Paint("#3A6410", "#78C020", "#C6EE6A", "#F0FFC2", "#284808", 0.3, 0.0)
BONE = Paint("#86704E", "#D0BA94", "#F2E4C8", "#FFF8EA", "#64523A", 0.6, 0.0)
PALE = Paint("#77709A", "#B6AED6", "#E6E2F6", "#FFFFFF", "#565078")
MOON = Paint("#5E7ACA", "#B4C8FF", "#EEF2FF", None, None, 0.3, 0.0)
PALE_LILAC = Paint("#8A6AD8", "#CDB8FF", "#F4EEFF", None, None, 0.3, 0.0)  # the arcane hammer's diamond (unlit)
CHAR = Paint("#1E1416", "#3A2624", "#64443A", "#A07060", "#120A0C", 0.7, 0.0)
# the material themes' (reference/material_themes.png)
STONE_GREY = Paint("#46464C", "#78787F", "#B2B2BA", "#E4E4EA", "#2E2E34", 0.62, 0.0)
STEEL = Paint("#585C68", "#9296A2", "#CED2DA", "#F4F6FA", "#3C404A", 0.35, 0.8)
BRONZE = Paint("#683816", "#B6723E", "#E6A66E", "#FFE0C0", "#4C270E", 0.4, 0.75)
IRON = Paint("#2C2C34", "#53535D", "#888894", "#C6C6D2", "#1C1C24", 0.45, 0.7)
SILVER = Paint("#6E727C", "#AEB2BC", "#E2E4EA", "#FFFFFF", "#4E525C", 0.3, 0.85)
YELLOW_GOLD = Paint("#8A5E0E", "#DEAE28", "#FFDE6E", "#FFF6C8", "#6A4608", 0.32, 0.85)
AMETHYST = Paint("#481C98", "#8848E4", "#CAA6FF", "#F2E8FF", "#321270", 0.2, 0.0)
FIRE_ROCK = Paint("#3C1810", "#783220", "#AE5838", "#DE8E6E", "#260E08", 0.62, 0.0)
OBSIDIAN = Paint("#16141C", "#2C2834", "#4E4858", "#8A8296", "#0E0C12", 0.3, 0.0)
SHADOW = Paint("#1E1628", "#382C48", "#5E4E74", "#9A88B4", "#140E1C", 0.5, 0.0)
IVORY = Paint("#8C8474", "#D2CAB8", "#F2EEE4", "#FFFFFF", "#6C6454", 0.55, 0.0)
FROST_STONE = Paint("#2C589C", "#5C8AD4", "#A6C6F2", "#E4EEFF", "#1E4278", 0.5, 0.0)
SAND = Paint("#8C6E3E", "#D6B676", "#F2DEAE", "#FFF6E0", "#6C522E", 0.7, 0.0)
LAVA_ROCK = Paint("#481410", "#88281C", "#BE4832", "#EC886E", "#2E0C08", 0.6, 0.0)
TEAL_ROCK = Paint("#12282E", "#24464E", "#3E6E78", "#7AA8B2", "#0A1A1E", 0.55, 0.0)
NAVY = Paint("#1C1C58", "#32328C", "#5858BE", "#9E9EEE", "#12123C", 0.45, 0.0)
RUNE = Paint("#2A88A6", "#68D8EE", "#C6F4FF", None, None, 0.3, 0.0)

# handle wraps
H_LAV = LAVENDER
H_BLUE = Paint("#2A3E8C", "#4E6CC8", "#9EB6F4", "#E2EAFF", "#1E2C66")
H_GREEN = Paint("#3E5A22", "#6E8E3E", "#B2CE7A", "#E6F4C8", "#2A3E16")
H_PURPLE = Paint("#3E2678", "#6A48B8", "#AE96EE", "#E8DEFF", "#2A1858")
H_RED = Paint("#6E1A2C", "#B23A54", "#EE8CA2", "#FFE0E8", "#4E1020")
H_TEAL = Paint("#1E4E7E", "#3A7EB8", "#8EC6EE", "#E0F4FF", "#143658")
H_DARK = Paint("#2A2238", "#4A3E62", "#857AA6", "#CFC6EA", "#1C1626")
H_BROWN = Paint("#38220F", "#664430", "#9C7254", "#DCB690", "#24160A")
H_SKY = Paint("#40589E", "#7A98D8", "#C2D4F8", "#EEF4FF", "#2E4078")
H_IRON = Paint("#28282E", "#48484F", "#7C7C88", "#C2C2CC", "#1A1A20")
H_STEEL = Paint("#4C4E56", "#888A94", "#C4C6CE", "#F0F0F4", "#34363C")
H_ICE = Paint("#386CAE", "#78ACE6", "#C2E0FF", "#F0F8FF", "#264E88")
H_CREAM = Paint("#887E6E", "#CAC0AC", "#EEE8DA", "#FFFFFF", "#686050")
H_NAVY = Paint("#18183E", "#2C2C64", "#545498", "#9E9ED6", "#0E0E2A")

GEM_BLUE = Paint("#1E4EA8", "#3E9CF0", "#D8F0FF", "#F4FBFF", None, 0.12, 0.0, 1.0)
GEM_ORANGE = Paint("#A0400C", "#FF8A1E", "#FFE6A0", "#FFF6DA", None, 0.12, 0.0, 1.0)
GEM_RED = Paint("#7A0E1E", "#E02A40", "#FFC0C8", "#FFF0F2", None, 0.12, 0.0, 1.0)
GEM_VOID = Paint("#05020A", "#120822", "#5A2E9A", None, None, 0.1, 0.0, 0.0)
GEM_PINK = Paint("#8A1470", "#E040C0", "#FFC6F0", "#FFF0FC", None, 0.12, 0.0, 1.0)


def pal(head=STONE, shaft=H_LAV, accent=None, accent2=None, gem2=None, dark=None, trim=GOLD, end=STONE) -> dict:
    out = {HEAD: head, TRIM: trim, SHAFT: shaft, GEM: VIOLET_GEM, END: end}
    for k, v in ((ACCENT, accent), (ACCENT2, accent2), (GEM2, gem2), (DARK, dark)):
        if v is not None:
            out[k] = v
    return out


# ---------------------------------------------------------------- helpers

VARY = None  # sheet_derive sets a per-material generator; the sheet's own 39 keep their values


def vary(base, lo, hi):
    """`base` for the sheet's hammer; a value between lo and hi for a
    material derived from it."""
    return base if VARY is None else float(VARY.uniform(lo, hi))


def chance(p, base=True):
    return base if VARY is None else bool(VARY.random() < p)


B = Block()  # the basic hammer's head
B1 = Block(band=TRIM)  # one colour, gold rims
T1 = Block(ends=END, band=TRIM)  # the sheet's usual: a themed middle between stone ends, gold rims
STONE_END = Block(ends=END, band=TRIM, sides=(-1,), body=False)  # a stone end for a rock or log body
BODY_X0 = -(STONE_END.length / 2 - STONE_END.end) + 0.04  # where such a body starts


def front_y(info, x=0.0) -> float:
    if "bd" not in info:
        return info["d"]
    return info["bd"] if abs(x) < info["xr"] else info["d"]


def emblem_disc(m, info, gem=GEM2, R=0.3, x=0.0, z=0.0, y=None):
    for s in (1, -1):
        yy = s * (front_y(info, x) if y is None else y)
        disc(m, (x, yy, z), (0, s, 0), R, 0.06, TRIM)
        disc(m, (x, yy + s * 0.06, z), (0, s, 0), R * 0.68, 0.01, gem, dome=R * 0.45)


def emblem_kite(m, info, gem=GEM2, w=0.36, h=0.46, x=0.0, z=0.0, frame=True):
    for s in (1, -1):
        y = s * front_y(info, x)
        if frame:
            dia = np.array([[0, -h * 0.62], [w * 0.62, 0], [0, h * 0.62], [-w * 0.62, 0]])
            plate(m, (x, y, z), (0, s, 0), dia, 0.05, TRIM, xhint=(s, 0, 0), bevel=0.025)
        kite_gem(m, (x, y + s * 0.05, z), (0, s, 0), w, h, gem)


def cluster(m, base, axes, lengths, radii, region=ACCENT, sides=6):
    """Crystals from one base. A derived material's cluster leans, grows
    and thins its crystals a little and may leave out a small one."""
    for i, (a, L, r) in enumerate(zip(axes, lengths, radii)):
        if i >= 3 and not chance(0.75):
            continue
        a = np.asarray(a, float)
        if VARY is not None:
            a = a + VARY.normal(0.0, 0.12, 3)
        L = L * vary(1.0, 0.82, 1.18)
        crystal(m, base, a, L, r * vary(1.0, 0.9, 1.12), region, sides, twist=0.3 * L)


def rocky(m, seed, **kw) -> dict:
    """A rough rock body on a stone end (the sheet's magma, obsidian, ember)."""
    STONE_END.build(m)
    if VARY is not None:
        seed = int(VARY.integers(1, 1 << 30))  # its own lumps
    return rock(m, seed=seed, x0=BODY_X0 - 0.04, **kw)


def wave_outline(scale=1.0, flip=False):
    """A breaking wave: a band rising and curling over to the right, its
    tip turning back in."""
    c = np.array([(0, 0), (0.12, 0.28), (0.28, 0.5), (0.48, 0.62), (0.66, 0.58), (0.74, 0.44), (0.68, 0.32),
                  (0.56, 0.3)])
    w = np.array([0.36, 0.34, 0.3, 0.26, 0.2, 0.15, 0.1, 0.05])
    if flip:
        c = c * [-1, 1]
    return tapered(c * scale, w * scale)


def fan_outline(R=0.7, lobes=7, a0=0.5, a1=np.pi - 0.5, hinge=0.14):
    """A scallop shell's fan: rounded lobes along its rim, narrowing to a
    short hinge at the origin (local +Y up)."""
    a = np.linspace(a0, a1, lobes * 4 + 1)
    u = (a - a0) / (a1 - a0)
    r = R * (0.86 + 0.14 * np.abs(np.sin(u * lobes * np.pi)))
    rim = np.column_stack([np.cos(a) * r, np.sin(a) * r])
    return np.vstack([[[hinge, 0.0]], rim, [[-hinge, 0.0]]])


def claw_outline(L, w, curl):
    """A claw or fin: up (local +Y), curling toward +X, sharp at its tip."""
    t = np.linspace(0, 1, 8)
    pts = np.column_stack([curl * t ** 2, L * t])
    return tapered(pts, w * (1 - t) + 0.02)


def flower(m, at, normal, r, n=5):
    nv = np.asarray(normal, float) / np.linalg.norm(normal)
    u = np.cross(nv, [1.0, 0.0, 0.0])
    if np.linalg.norm(u) < 1e-3:
        u = np.cross(nv, [0.0, 1.0, 0.0])
    u /= np.linalg.norm(u)
    v = np.cross(nv, u)
    for i in range(n):
        a = 2 * np.pi * i / n
        dirn = u * np.cos(a) + v * np.sin(a)
        leaf(m, np.asarray(at) + dirn * 0.03, dirn + nv * 0.25, nv, r, r * 0.8, ACCENT2, bend=0.15, n=4)
    disc(m, np.asarray(at) + nv * 0.03, nv, r * 0.3, 0.03, GEM2, sides=8, dome=0.04)


def wing(m, side, at, scale=1.0, region=TRIM, normal=(0, 1, 0), depth=0.08, tilt=0.0):
    """A swept wing of three feathers in the plane facing `normal`, pointing
    out along side*X and up; `tilt` (radians) turns it further up."""
    feathers = [[(0, 0), (0.45, 0.25), (0.85, 0.55), (1.0, 0.62)],
                [(0, -0.05), (0.42, 0.08), (0.78, 0.28), (0.9, 0.34)],
                [(0, -0.12), (0.36, -0.08), (0.62, 0.02), (0.72, 0.05)]]
    s = 1 if normal[1] >= 0 else -1
    c, n = np.cos(tilt), np.sin(tilt)
    for k, f in enumerate(feathers):
        pts = np.array(f) * scale
        pts = np.column_stack([pts[:, 0] * c - pts[:, 1] * n, pts[:, 0] * n + pts[:, 1] * c])
        pts[:, 0] *= side * s
        out = tapered(pts, np.array([0.22, 0.2, 0.14, 0.02]) * scale)
        off = np.asarray(normal, float) * 0.02 * k
        blade(m, (at[0] + off[0], at[1] + off[1], at[2] + 0.12 * k * scale), normal, out, depth, region,
              xhint=(s, 0, 0), ridge=0.03)


def pipe(m, pts, r=0.09, region=TRIM, joints=True):
    """A brass pipe along a polyline, a collar at each bend."""
    P = np.asarray(pts, float)
    tube(m, P, r, region, k=10)
    if joints:
        for i in range(1, len(P) - 1):
            d = P[i + 1] - P[i - 1]
            disc(m, P[i] - d / np.linalg.norm(d) * 0.04, d, r * 1.3, 0.08, region, sides=10, bevel=0.02)


def chimney(m, x, top, h=0.38, r=0.13):
    tube(m, [(x, 0, top + 0.05), (x, 0, top - h)], [r, r * 0.9], TRIM, k=10)
    disc(m, (x, 0, top - h), (0, 0, -1), r * 1.35, 0.08, TRIM, sides=10)


# ---------------------------------------------------------------- the hammers


def flame(m, d):
    STONE_END.build(m)
    info = rock(m, seed=3, h=0.72, d=0.68, x0=BODY_X0 - 0.04)
    for x, L, lean in ((0.2, 0.55, 0.05), (0.55, 0.85, 0.2), (0.88, 0.75, 0.35), (1.12, 0.5, 0.45)):
        pts = tapered([(0, 0), (lean * 0.3, L * 0.4), (lean * 0.6 + 0.08, L * 0.75), (lean, L)],
                      [0.42, 0.34, 0.2, 0.02])
        blade(m, (x, 0.0, -0.6), (0, 1, 0), pts, 0.3, ACCENT, ridge=0.08)
    emblem_disc(m, info, R=0.24, x=-0.15, y=0.66)
    return info


def frost(m, d):
    info = B1.build(m)
    cluster(m, (0.3, 0, -0.6), [(0, 0, -1), (0.5, 0.2, -0.9), (-0.45, -0.2, -0.9), (0.2, -0.5, -0.85)],
            [1.0, 0.75, 0.7, 0.55], [0.2, 0.16, 0.15, 0.12], ACCENT)
    cluster(m, (1.18, 0, -0.15), [(1, 0.1, -0.5), (1, -0.35, 0.1), (0.8, 0.45, 0.2)], [0.8, 0.55, 0.5],
            [0.18, 0.14, 0.12], ACCENT)
    return info


def storm(m, d):
    info = rock(m, seed=7, h=0.74, d=0.7, rough=0.11)
    bolt = np.array([[-0.05, -0.42], [0.16, -0.42], [0.04, -0.08], [0.2, -0.08], [-0.12, 0.44], [-0.02, 0.06],
                     [-0.18, 0.06]])
    for s in (1, -1):
        plate(m, (0.1, s * 0.7, 0.0), (0, s, 0), bolt * 1.35, 0.06, TRIM, xhint=(s, 0, 0), dome=0.05)
    cluster(m, (0.7, 0, -0.6), [(0.3, 0.2, -1), (0.8, -0.2, -0.7)], [0.55, 0.42], [0.13, 0.11], ACCENT)
    return info


def vine(m, d):
    STONE_END.build(m)
    info = log(m, r=vary(0.6, 0.55, 0.64), x0=BODY_X0)
    for ph in (0.0, 2.6)[:1 + int(chance(0.7))]:
        t = np.linspace(BODY_X0 + 0.1, 1.05, 14)
        pts = np.column_stack([t, 0.64 * np.cos(t * 3.0 + ph), 0.64 * np.sin(t * 3.0 + ph)])
        tube(m, pts, 0.05, ACCENT, k=6)
        for i in (3, 7, 11):
            c = pts[i]
            nrm = np.array([0, c[1], c[2]]) / np.hypot(c[1], c[2])
            leaf(m, c, nrm + np.array([0.3, 0, 0]), np.array([1.0, 0, 0]), 0.36, 0.17, ACCENT, bend=0.2)
    for a in (-0.7, 0.0, 0.7):
        leaf(m, (0.25, 0.0, -0.55), (np.sin(a), 0.2, -np.cos(a)), (0, 1, 0), 0.55, 0.28, ACCENT, bend=0.15)
    if chance(0.75):
        flower(m, (1.18, 0.25, -0.25), (1, 0.4, -0.3), 0.24)
    return {**info, "bottom": info["bottom"]}


def stonebloom(m, d):
    info = B1.build(m)
    flower(m, (-0.3, 0.3, -0.66), (0, 0.7, -1), 0.36)
    flower(m, (0.72, 0.62, -0.42), (0.2, 1, -0.5), 0.3)
    flower(m, (1.24, 0.1, -0.5), (1, 0.4, -0.5), 0.26)
    for x, y in ((0.2, -0.35), (-0.75, 0.0), (0.45, 0.2), (0.95, 0.1)):
        leaf(m, (x, y, -0.66), (0.4, 0.6, -0.3), (0, 0, -1), 0.34, 0.16, ACCENT, bend=0.1)
    return info


def thorn(m, d):
    info = log(m, r=vary(0.62, 0.56, 0.66))
    n = int(round(vary(7, 5, 8)))
    spread = vary(0.95, 0.75, 1.1)
    for i in range(n):
        a = -spread + i * (2 * spread / (n - 1))
        dirn = np.array([np.sin(a) * 0.9, 0.25 * np.cos(i * 2.1), -np.cos(a)])
        leaf(m, (np.sin(a) * 0.3, 0.0, -0.55), dirn, (0, 1, 0), 0.85 - 0.2 * abs(a), 0.38, ACCENT, bend=0.12)
    if chance(0.6):
        for x in (-0.7, 0.7):
            for s in (1, -1):
                spike(m, (x, s * 0.58, 0.2), (0.2, s, 0.3), 0.22, 0.06, ACCENT)
    return info


def runic(m, d):
    info = B1.build(m)
    emblem_kite(m, info, GEM2, 0.4, 0.52)
    return info


def void(m, d):
    info = T1.build(m)
    for s in (1, -1):
        y = s * info["d"]
        disc(m, (0.88, y, -0.02), (0, s, 0), 0.44, 0.08, ACCENT, sides=18)
        disc(m, (0.88, y + s * 0.08, -0.02), (0, s, 0), 0.32, 0.0, DARK, sides=18, dome=0.06)
    for x, L, c in ((-0.35, 0.45, 0.3), (0.05, 0.6, 0.4), (0.45, 0.5, 0.45)):
        blade(m, (x, 0.0, -0.6), (0, 1, 0), claw_outline(L, 0.34, c), 0.14, ACCENT, ridge=0.05)
    return info


def core(m, d):
    info = B1.build(m)
    emblem_disc(m, info, GEM2, R=0.36)
    return info


def knight(m, d):
    info = B1.build(m)
    shield = np.array([[-0.3, 0.36], [0.3, 0.36], [0.3, 0.0], [0.16, -0.26], [0.0, -0.4], [-0.16, -0.26],
                       [-0.3, 0.0]])
    for s in (1, -1):
        plate(m, (0, s * info["bd"], 0.02), (0, s, 0), shield, 0.06, TRIM, xhint=(s, 0, 0), bevel=0.03)
        kite_gem(m, (0, s * (info["bd"] + 0.06), 0.0), (0, s, 0), 0.22, 0.3, GEM2)
    spike(m, (0, 0, -0.62), (0, 0, -1), 0.42, 0.15, TRIM)
    return info


def palace(m, d):
    info = Block(length=1.9, h=0.62, end=0.42, band=TRIM).build(m)
    for i in range(9):
        a = -1.25 + i * (2.5 / 8)
        dirn = np.array([np.sin(a), 0.15, -np.cos(a)])
        leaf(m, (np.sin(a) * 0.35, 0.05, -0.35 - 0.2 * np.cos(a)), dirn, (0, 1, 0), 0.66, 0.38, ACCENT, bend=0.2)
    emblem_kite(m, info, GEM2, 0.3, 0.4)
    return info


def sovereign(m, d):
    info = Block(length=1.9, h=0.66, end=0.42).build(m)
    y = front_y(info, 0.0) + 0.02
    for f in (1, -1):  # on the front and back, flanking the gem, inside the striking faces
        for s in (-1, 1):
            wing(m, s, at=(s * 0.2, f * y, -0.02), scale=0.72, tilt=0.12, normal=(0, f, 0), depth=0.06)
    for x, L in ((-0.3, 0.28), (0.0, 0.42), (0.3, 0.28)):
        spike(m, (x, 0, -0.64), (x * 0.6, 0, -1), L, 0.12, TRIM)
    emblem_kite(m, info, GEM2, 0.34, 0.44)
    return info


def stellar(m, d):
    info = T1.build(m)
    for s in (1, -1):
        y = s * (info["d"] + 0.02)
        plate(m, (0.72, y, -0.1), (0, s, 0), star_outline(0.68, 0.28), 0.08, TRIM, xhint=(s, 0, 0), dome=0.12)
        for x, z, r in ((-0.15, -0.3, 0.13), (0.2, 0.32, 0.09)):
            plate(m, (x, s * info["bd"], z), (0, s, 0), star_outline(r, r * 0.45), 0.03, TRIM, xhint=(s, 0, 0),
                  dome=0.03)
    return info


def lunar(m, d):
    info = T1.build(m)
    blade(m, (0.5, 0.0, -0.98), (0, 1, 0), crescent_outline(0.62, 0.3), 0.24, TRIM, ridge=0.05)
    for z in (-0.35, 0.0, 0.35):
        spike(m, (1.18, 0, z), (1, 0, z * 0.6), 0.32, 0.1, TRIM)
    for s in (1, -1):
        plate(m, (-0.2, s * info["bd"], -0.05), (0, s, 0), star_outline(0.18, 0.07, 4), 0.03, TRIM,
              xhint=(s, 0, 0), dome=0.04)
    return info


def solar(m, d):
    info = T1.build(m)
    for s in (1, -1):
        y = s * (info["d"] + 0.02)
        disc(m, (0.55, y, -0.05), (0, s, 0), 0.42, 0.06, TRIM, sides=16)
        for i in range(12):
            a = 2 * np.pi * i / 12
            L = 0.52 if i % 2 == 0 else 0.32
            c = np.array([0.55 + np.cos(a) * 0.4, y, -0.05 + np.sin(a) * 0.4])
            spike(m, c, (np.cos(a), 0.0, np.sin(a)), L, 0.08, TRIM, sides=3, twist=0.0)
        disc(m, (0.55, y + s * 0.06, -0.05), (0, s, 0), 0.26, 0.0, GEM2, sides=14, dome=0.08)
    return info


def magma(m, d):
    info = rocky(m, 5, h=0.76, d=0.72, rough=0.12)
    for s in (1, -1):
        for x, z, r in ((-0.2, -0.15, 0.13), (0.45, 0.2, 0.1), (0.85, -0.3, 0.08)):
            disc(m, (x, s * 0.7, z), (0, s, 0), r, 0.03, GEM2, sides=10, dome=0.05)
    return info


def obsidian(m, d):
    info = rocky(m, 9, h=0.72, d=0.7, rough=0.1)
    cluster(m, (0.6, 0, -0.6), [(0.2, 0.1, -1), (0.7, -0.2, -0.8), (-0.3, 0.3, -1), (1, 0.3, -0.3)],
            [0.9, 0.7, 0.55, 0.5], [0.2, 0.17, 0.14, 0.13], ACCENT, sides=4)
    return info


def ember(m, d):
    info = rocky(m, 13, h=0.66, d=0.62)
    rng = np.random.default_rng(4)
    for i in range(10):
        a = rng.uniform(-0.6, 1.5)
        dirn = np.array([np.sin(a), rng.uniform(-0.5, 0.5), -np.cos(a)])
        crystal(m, (0.45 + np.sin(a) * 0.35, 0, -0.35), dirn, rng.uniform(0.6, 0.95), rng.uniform(0.11, 0.16),
                ACCENT, 4, tip=0.5)
    return info


def oceanic(m, d):
    info = T1.build(m)
    blade(m, (0.2, 0.0, -0.58), (0, 1, 0), wave_outline(1.1), 0.46, ACCENT)
    blade(m, (1.05, 0.0, 0.1), (0, 1, 0), wave_outline(0.75), 0.4, ACCENT)
    for s in (1, -1):
        blade(m, (-0.35, s * (info["bd"] + 0.03), -0.1), (0, s, 0), wave_outline(0.5) * [s, 1], 0.06, ACCENT2)
    return info


def tide(m, d):
    info = T1.build(m)
    rng = np.random.default_rng(2)

    def branch(p0, dirn, L, r, depth):
        p1 = np.asarray(p0) + np.asarray(dirn) * L
        tube(m, [p0, (np.asarray(p0) + p1) / 2 + rng.uniform(-0.05, 0.05, 3), p1], [r, r * 0.85, r * 0.6], TRIM, k=6)
        if depth:
            for turn in (-0.6, 0.6):
                nd = np.asarray(dirn) + np.array([turn * 0.8, rng.uniform(-0.3, 0.3), -0.2])
                branch(p1, nd / np.linalg.norm(nd), L * 0.65, r * 0.65, depth - 1)

    branch((0.7, 0.0, -0.5), (0.15, 0.0, -1.0), 0.6, 0.13, 2)
    branch((1.1, 0.1, -0.1), (1.0, 0.2, -0.5), 0.45, 0.1, 1)
    for a in (-1.0, -0.5, 0.0, 0.5, 0.9):
        leaf(m, (0.45, 0.0, -0.55), (np.sin(a), 0.1, -np.cos(a)), (0, 1, 0), 0.8, 0.28, ACCENT, bend=0.1)
    emblem_kite(m, info, GEM2, 0.26, 0.34, x=-0.15)
    return info


def abyssal(m, d):
    info = T1.build(m)
    blade(m, (0.4, -0.08, -0.36), (0, 1, 0), fan_outline(1.0), 0.2, ACCENT, ridge=0.08)
    blade(m, (0.4, 0.14, -0.36), (0, 1, 0), fan_outline(0.68, 5), 0.12, ACCENT2, ridge=0.06)
    blade(m, (1.05, 0.0, 0.05), (0, 1, 0), wave_outline(0.6), 0.36, ACCENT)
    emblem_kite(m, info, GEM2, 0.24, 0.32, x=-0.25)
    return info


def quartz(m, d):
    info = T1.build(m)
    cluster(m, (0.75, 0, -0.55), [(0.35, 0, -1), (0.8, 0.3, -0.7), (0.9, -0.35, -0.45), (-0.1, 0.3, -1), (1, 0, 0)],
            [1.15, 0.8, 0.7, 0.6, 0.55], [0.22, 0.17, 0.15, 0.14, 0.14], ACCENT)
    return info


def prism(m, d):
    info = T1.build(m)
    cluster(m, (0.65, 0, -0.6), [(0.1, 0, -1), (0.7, 0.25, -0.8), (-0.5, -0.2, -0.9), (0.6, -0.5, -0.6),
                                 (-0.2, 0.5, -0.8)], [1.0, 0.75, 0.65, 0.6, 0.55], [0.2, 0.16, 0.15, 0.13, 0.12], ACCENT)
    return info


def geode(m, d):
    info = T1.build(m)
    cluster(m, (0.45, 0, -0.6), [(0, 0, -1), (0.5, 0.2, -0.9), (-0.5, -0.1, -0.9), (0.9, -0.3, -0.5),
                                 (-0.2, 0.5, -0.8), (0.3, -0.6, -0.7)], [1.05, 0.8, 0.75, 0.65, 0.55, 0.55],
            [0.2, 0.16, 0.16, 0.13, 0.12, 0.12], ACCENT)
    return info


def umbral(m, d):
    info = T1.build(m)
    for z, L, c in ((-0.55, 0.85, 0.5), (-0.15, 0.7, 0.45), (0.25, 0.55, 0.4)):
        blade(m, (1.1, 0.0, z), (0, 1, 0), claw_outline(L, 0.42, c)[:, ::-1], 0.16, ACCENT, ridge=0.06)
    return info


def shadowvoid(m, d):
    info = T1.build(m)
    for x, L, c in ((-0.2, 0.5, 0.3), (0.25, 0.7, 0.4), (0.7, 0.85, 0.5), (1.1, 0.6, 0.55)):
        blade(m, (x, 0.0, -0.6), (0, 1, 0), claw_outline(L, 0.38, c), 0.14, ACCENT, ridge=0.06)
    blade(m, (1.15, 0.0, 0.1), (0, 1, 0), claw_outline(0.7, 0.4, 0.5)[:, ::-1], 0.14, ACCENT, ridge=0.06)
    return info


def eclipse(m, d):
    info = T1.build(m)
    for s in (1, -1):
        y = s * (info["d"] + 0.02)
        for i in range(14):
            a = 2 * np.pi * i / 14
            c = np.array([0.6 + np.cos(a) * 0.42, y, -0.05 + np.sin(a) * 0.42])
            L = 0.5 if i % 2 else 0.34
            dirn = np.array([np.cos(a + 0.35), 0.0, np.sin(a + 0.35)])
            spike(m, c, dirn, L, 0.12, ACCENT, sides=3, twist=0.0)
        disc(m, (0.6, y, -0.05), (0, s, 0), 0.44, 0.06, GEM2, sides=18)
        disc(m, (0.6, y + s * 0.06, -0.05), (0, s, 0), 0.34, 0.0, DARK, sides=18, dome=0.08)
    return info


def brass(m, d):
    info = T1.build(m)
    top = -0.64
    pipe(m, [(-0.45, 0, top + 0.05), (-0.45, 0, top - 0.25), (0.45, 0, top - 0.25), (0.45, 0, top + 0.05)], 0.1)
    disc(m, (0.0, 0, top - 0.34), (0, 0, -1), 0.14, 0.05, TRIM, sides=10, dome=0.06)
    pipe(m, [(0.95, 0.4, -0.5), (1.35, 0.4, -0.5), (1.35, 0.4, 0.45), (0.95, 0.4, 0.45)], 0.09)
    for s in (1, -1):
        y = s * info["bd"]
        for x, z in ((-0.3, -0.3), (0.25, 0.25), (0.0, -0.05)):
            disc(m, (x, y, z), (0, s, 0), 0.09, 0.04, TRIM, sides=10, dome=0.03)
    return info


def clockwork(m, d):
    info = T1.build(m)
    for s in (1, -1):
        y = s * info["bd"]
        disc(m, (-0.05, y, 0), (0, s, 0), 0.4, 0.06, TRIM, sides=20)
        disc(m, (-0.05, y + s * 0.06, 0), (0, s, 0), 0.32, 0.01, ACCENT2, sides=20)
        hand = np.array([[-0.02, 0.0], [0.02, 0.0], [0.015, 0.26], [-0.015, 0.26]])
        plate(m, (-0.05, y + s * 0.07, 0), (0, s, 0), hand, 0.02, TRIM, xhint=(s, 0, 0))
        plate(m, (-0.05, y + s * 0.07, 0), (0, s, 0), hand * [1, 0.7], 0.02, TRIM, xhint=(0, 0, 1))
    chimney(m, 0.45, -0.62, 0.4)
    pipe(m, [(0.9, 0.42, -0.5), (1.3, 0.42, -0.5), (1.3, 0.42, 0.4), (0.9, 0.42, 0.4)], 0.08)
    plate(m, (1.2, 0, 0), (1, 0, 0), gear_outline(0.42, 9, 0.09), 0.06, TRIM, xhint=(0, 1, 0))
    return info


def mycelium(m, d):
    info = T1.build(m)
    mushroom(m, (0.3, 0.0, -0.62), 0.5, 0.5, ACCENT2, ACCENT, tilt=(0.15, 0.05))
    mushroom(m, (-0.3, 0.15, -0.62), 0.28, 0.28, ACCENT2, ACCENT, tilt=(-0.3, 0.1))
    mushroom(m, (0.85, -0.2, -0.62), 0.22, 0.2, ACCENT2, ACCENT, tilt=(0.4, -0.1))
    return info


def spore(m, d):
    info = T1.build(m)
    for x, y, h, r, t in ((0.0, 0.1, 0.4, 0.32, (-0.2, 0.1)), (0.5, -0.1, 0.55, 0.38, (0.1, -0.05)),
                          (0.95, 0.2, 0.34, 0.26, (0.35, 0.1)), (-0.4, -0.2, 0.24, 0.2, (-0.4, 0.0))):
        mushroom(m, (x, y, -0.62), h, r, ACCENT2, ACCENT, tilt=t)
    return info


def grove(m, d):
    info = T1.build(m)
    for x, y, h, r, t in ((-0.1, 0.0, 0.5, 0.52, (-0.25, 0.05)), (0.6, 0.1, 0.66, 0.6, (0.2, 0.0)),
                          (1.05, -0.15, 0.32, 0.32, (0.5, -0.1))):
        mushroom(m, (x, y, -0.62), h, r, ACCENT2, ACCENT, tilt=t)
    return info


def relic(m, d):
    info = T1.build(m)
    emblem_kite(m, info, GEM2, 0.44, 0.58)
    for x in (-0.38, 0.38):
        for z in (-0.38, 0.38):
            for s in (1, -1):
                disc(m, (x, s * info["bd"], z), (0, s, 0), 0.06, 0.03, TRIM, sides=8, dome=0.02)
    return info


def oasis(m, d):
    info = B1.build(m)
    for s in (1, -1):
        y = s * (info["bd"] + 0.02)
        for side in (-1, 1):
            wing(m, side, at=(side * 0.22, y, -0.05), scale=0.62, normal=(0, s, 0), depth=0.05)
        ring(m, (0, y, 0.0), (0, 1, 0), 0.26, 0.05, TRIM, n=20)
    emblem_kite(m, info, GEM2, 0.24, 0.32, frame=False)
    return info


def plain(m, d):
    """The generic themes (made from the sheet only by Meshy): a plain block
    here; the game's head is Meshy's (sheet_remesh)."""
    return T1.build(m)


DESIGNS = {
    "flamehammer": Design("flamehammer", pal(BROWN_ROCK, H_RED, ORANGE, gem2=GEM_ORANGE), flame, (1.0, 0.5, 0.15), 1.0),
    "frosthammer": Design("frosthammer", pal(BLUE_STONE, H_BLUE, ICE), frost),
    "stormhammer": Design("stormhammer", pal(PURPLE_ROCK, H_PURPLE, LILAC), storm),
    "vinehammer": Design("vinehammer", pal(WOOD, H_GREEN, LEAF, PINK, YELLOW), vine, grain=True),
    "stonebloom": Design("stonebloom", pal(GREY, H_GREEN, LEAF, PINK, YELLOW), stonebloom, moss="#6E9A3A", panel=True),
    "thornhammer": Design("thornhammer", pal(WOOD, H_GREEN, LEAF), thorn, grain=True),
    "runichammer": Design("runichammer", pal(BLUE_STONE, H_BLUE, gem2=GEM_BLUE), runic, (0.45, 0.75, 1.0), 1.0,
                          panel=True),
    "voidhammer": Design("voidhammer", pal(VOID, H_PURPLE, DUSK, dark=GEM_VOID), void),
    "corehammer": Design("corehammer", pal(STONE, H_LAV, gem2=GEM_ORANGE), core, (1.0, 0.55, 0.15), 1.0, panel=True),
    "knighthammer": Design("knighthammer", pal(STONE, H_LAV, gem2=GEM_RED), knight, (1.0, 0.25, 0.3), 1.0, panel=True),
    "palacehammer": Design("palacehammer", pal(STONE, H_RED, PETAL, gem2=VIOLET_GEM), palace, strength=1.0),
    "sovereignhammer": Design("sovereignhammer", pal(GOLD_HEAD, H_RED, gem2=GEM_RED), sovereign, (1.0, 0.25, 0.3), 1.0),
    "stellarhammer": Design("stellarhammer", pal(PURPLE, H_PURPLE), stellar),
    "lunarhammer": Design("lunarhammer", pal(PURPLE, H_PURPLE), lunar),
    "solarhammer": Design("solarhammer", pal(SLATE, H_LAV, gem2=GEM_ORANGE), solar, (1.0, 0.7, 0.25), 1.0),
    "magmahammer": Design("magmahammer", pal(DARK_ROCK, H_RED, gem2=GEM_ORANGE), magma, (1.0, 0.45, 0.1), 1.0),
    "obsidianhammer": Design("obsidianhammer", pal(DARK_ROCK, H_DARK, VOID), obsidian),
    "emberhammer": Design("emberhammer", pal(DARK_ROCK, H_RED, SHARD), ember),
    "oceanichammer": Design("oceanichammer", pal(DEEP_BLUE, H_BLUE, WATER, FOAM), oceanic),
    "tidehammer": Design("tidehammer", pal(DEEP_BLUE, H_TEAL, WATER, gem2=GEM_BLUE), tide, (0.45, 0.75, 1.0), 1.0),
    "abyssalhammer": Design("abyssalhammer", pal(DEEP_BLUE, H_BLUE, WATER, FOAM, gem2=GEM_BLUE), abyssal,
                            (0.45, 0.75, 1.0), 1.0),
    "quartzhammer": Design("quartzhammer", pal(PURPLE, H_LAV, ICE), quartz),
    "prismhammer": Design("prismhammer", pal(PURPLE, H_PURPLE, LILAC), prism),
    "geodehammer": Design("geodehammer", pal(PURPLE, H_PURPLE, MAGENTA), geode),
    "umbralhammer": Design("umbralhammer", pal(PURPLE, H_PURPLE, DUSK), umbral),
    "shadowvoidhammer": Design("shadowvoidhammer", pal(VOID, H_PURPLE, DUSK), shadowvoid),
    "eclipsehammer": Design("eclipsehammer", pal(VOID, H_PURPLE, DUSK, gem2=VIOLET_GEM, dark=GEM_VOID), eclipse,
                            strength=1.0),
    "brasshammer": Design("brasshammer", pal(SLATE, H_LAV, trim=BRASS), brass),
    "clockworkhammer": Design("clockworkhammer", pal(SLATE, H_DARK, accent2=CREAM, trim=BRASS), clockwork),
    "myceliumhammer": Design("myceliumhammer", pal(WOOD, H_GREEN, STEM, MUSH_PINK), mycelium, moss="#5E8A30",
                             grain=True, spots="#FFE6F6"),
    "sporehammer": Design("sporehammer", pal(WOOD, H_TEAL, STEM, MUSH_BLUE), spore, moss="#5E8A30", grain=True,
                          spots="#E8F6FF"),
    "grovehammer": Design("grovehammer", pal(WOOD, H_RED, STEM, MUSH_RED), grove, moss="#5E8A30", grain=True,
                          spots="#FFF4EE"),
    "relichammer": Design("relichammer", pal(PURPLE, H_LAV, gem2=GEM_BLUE), relic, (0.45, 0.75, 1.0), 1.0),
    "oasishammer": Design("oasishammer", pal(STONE, H_TEAL, gem2=GEM_BLUE), oasis, (0.45, 0.75, 1.0), 1.0,
                          panel=True),
    # the 20 generic themes ("Make another set of hammers with these and meshy")
    "classichammer": Design("classichammer", pal(STONE, H_BROWN), plain, panel=True),
    "ruggedhammer": Design("ruggedhammer", pal(CLAY, H_BROWN, end=CLAY), plain),
    "rivethammer": Design("rivethammer", pal(GREY, H_LAV, end=GREY), plain),
    "tribalhammer": Design("tribalhammer", pal(TAN, H_BROWN, LEATHER, end=TAN), plain, grain=True),
    "nomadhammer": Design("nomadhammer", pal(TAN, H_BROWN, CLOTH, end=TAN), plain),
    "coastalhammer": Design("coastalhammer", pal(STONE, H_BROWN, gem2=GEM_BLUE), plain, (0.45, 0.75, 1.0), 1.0),
    "arctichammer": Design("arctichammer", pal(STONE, H_BROWN, ICE), plain),
    "toxichammer": Design("toxichammer", pal(STONE, H_BROWN, SLIME), plain),
    "magichammer": Design("magichammer", pal(PURPLE, H_PURPLE, gem2=GEM_PINK, end=PURPLE), plain, (1.0, 0.4, 0.85),
                          1.0),
    "mystichammer": Design("mystichammer", pal(STONE, H_PURPLE, MOON), plain),
    "divinehammer": Design("divinehammer", pal(PALE, H_SKY, gem2=GEM_PINK, end=PALE), plain, (1.0, 0.4, 0.85), 1.0),
    "darkhammer": Design("darkhammer", pal(SLATE, H_DARK, end=SLATE), plain),
    "bonehammer": Design("bonehammer", pal(BONE, H_BROWN, end=BONE), plain),
    "glyphhammer": Design("glyphhammer", pal(PURPLE_ROCK, H_BROWN, MOON, end=PURPLE_ROCK), plain),
    "gildedhammer": Design("gildedhammer", pal(GOLD_HEAD, H_BROWN, end=GOLD_HEAD), plain),
    "ancienthammer": Design("ancienthammer", pal(GREY, H_BROWN, SLATE, end=GREY), plain),
    "civichammer": Design("civichammer", pal(STONE, H_BROWN, UMBER), plain),
    "outlawhammer": Design("outlawhammer", pal(CLAY, H_BROWN, LEATHER, dark=SLATE, end=CLAY), plain, grain=True),
    "militaryhammer": Design("militaryhammer", pal(GREY, H_SKY, end=GREY), plain),
    "forgedhammer": Design("forgedhammer", pal(CHAR, H_RED, end=CHAR), plain),
    # the 24 material themes ("Even more sets")
    "woodhammer": Design("woodhammer", pal(WOOD, H_BROWN, end=WOOD), plain, grain=True),
    "stonehammer": Design("stonehammer", pal(STONE_GREY, H_IRON, end=STONE_GREY), plain),
    "metalhammer": Design("metalhammer", pal(STEEL, H_IRON, end=STEEL), plain),
    "bronzehammer": Design("bronzehammer", pal(BRONZE, H_BROWN, end=BRONZE), plain),
    "ironhammer": Design("ironhammer", pal(IRON, H_IRON, end=IRON), plain),
    "silverhammer": Design("silverhammer", pal(SILVER, H_STEEL, end=SILVER), plain),
    "goldhammer": Design("goldhammer", pal(YELLOW_GOLD, H_BROWN, end=YELLOW_GOLD), plain),
    "crystalhammer": Design("crystalhammer", pal(AMETHYST, H_PURPLE, end=AMETHYST), plain),
    "icehammer": Design("icehammer", pal(ICE, H_ICE, end=ICE), plain),
    "firehammer": Design("firehammer", pal(FIRE_ROCK, H_BROWN, end=FIRE_ROCK), plain),
    "naturehammer": Design("naturehammer", pal(WOOD, H_BROWN, LEAF, end=WOOD), plain, grain=True),
    "hornhammer": Design("hornhammer", pal(BONE, H_BROWN, end=BONE), plain),
    "onyxhammer": Design("onyxhammer", pal(OBSIDIAN, H_DARK, end=OBSIDIAN), plain),
    "aetherhammer": Design("aetherhammer", pal(LILAC, H_PURPLE, end=LILAC), plain),
    "shadowhammer": Design("shadowhammer", pal(SHADOW, H_BROWN, LILAC, end=SHADOW), plain),
    "lighthammer": Design("lighthammer", pal(IVORY, H_CREAM, end=IVORY), plain),
    "arcanehammer": Design("arcanehammer", pal(PURPLE, H_DARK, PALE_LILAC, end=PURPLE), plain),
    "rimehammer": Design("rimehammer", pal(FROST_STONE, H_BLUE, ICE, end=FROST_STONE), plain),
    "sandhammer": Design("sandhammer", pal(SAND, H_BROWN, end=SAND), plain),
    "lavahammer": Design("lavahammer", pal(LAVA_ROCK, H_DARK, end=LAVA_ROCK), plain),
    "trenchhammer": Design("trenchhammer", pal(TEAL_ROCK, H_DARK, end=TEAL_ROCK), plain),
    "celestialhammer": Design("celestialhammer", pal(NAVY, H_NAVY, end=NAVY), plain),
    "nullhammer": Design("nullhammer", pal(VOID, H_DARK, gem2=VIOLET_GEM, end=VOID), plain, strength=1.0),
    "runestonehammer": Design("runestonehammer", pal(STONE_GREY, H_IRON, RUNE, end=STONE_GREY), plain),
}


def crop_of(hid: str) -> Image.Image | None:
    p = HERE / "meshy_img" / hid / "crop.png"
    return Image.open(p).convert("RGB") if p.exists() else None


def review(ids: list[str], path: Path) -> None:
    cells = []
    for hid in ids:
        d = DESIGNS[hid]
        b = kit.make(d)
        tint = d.tint
        front = kit.render(b, (3.2, 1.6, 15.5), (0.2, -2.6, 0.0), 300, 500, 30.0, tint)
        close = kit.render(b, (2.4, 1.6, 7.5), (0.2, -0.5, 0.0), 300, 500, 34.0, tint)
        cell = Image.new("RGB", (900, 520), (24, 20, 32))
        ref = crop_of(hid)
        if ref is not None:
            ref.thumbnail((300, 500))
            cell.paste(ref, ((300 - ref.width) // 2, 10 + (500 - ref.height) // 2))
        cell.paste(front, (300, 20))
        cell.paste(close, (600, 20))
        ImageDraw.Draw(cell).text((6, 4), f"{hid}: {len(b['p'])} triangles", fill=(255, 255, 255))
        cells.append(cell)
        print(hid, len(b["p"]), flush=True)
    per, page = 2, 8  # pages of eight, two across
    for k in range(0, len(cells), page):
        part = cells[k:k + page]
        rows = (len(part) + per - 1) // per
        out = Image.new("RGB", (900 * per, 520 * rows), (24, 20, 32))
        for i, c in enumerate(part):
            out.paste(c, ((i % per) * 900, (i // per) * 520))
        name = path.with_name(f"{path.stem}_{k // page}.png")
        out.save(name)
        print(name)


def main() -> None:
    ids = [a for a in sys.argv[1:] if not a.startswith("--")] or list(DESIGNS)
    OUT.mkdir(exist_ok=True)
    review(ids, OUT / "sheet_hammers.png")


if __name__ == "__main__":
    main()
