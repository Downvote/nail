#!/usr/bin/env python3
"""Slab tops cut from the user's 70-sheet slab set and refined.

Request: "Use these textures for the slabs and hence the hammer textures,
and refine them to look less ai generated, removing ai tells like regular
holes". The sheets (reference/sheets70/sheet_NN.png, "Material Slab
Textures - Sheet NN/70") draw ten materials each, numbered 001-700 in the
game's order (Config, commonest first): a square-ish swatch of the top
and, under it, a thin strip of the side.

For each material:

  cut      the swatch's face inside its bevel. The ten swatches are found
           on the sheet by their outline (everything lighter than the dark
           backdrop, the thin frames and labels opened away); the face is
           the swatch's box inset clear of the bevel;
  delight  the light painted across the face taken out: the broad glare
           bands across metal and glass (also streaks, which the game
           avoids: "Avoid using these types of streaks everywhere") and
           the vignette. Lightness is divided by its blur, fully for
           metal, glass and crystal, partly for the rest so big
           patches of colour stay;
  holes    the generator's tell, small pits and specks strewn evenly
           over the face, all alike, is broken up: most are filled in
           (inpainted from round them) and the ones kept are kept in
           clusters, by a smooth noise, so some areas are pitted and some
           clean, and big pits are kept more than small ones. Bright
           specks (the evenly sprinkled glints) likewise;
  grain    the generator's crunchy, even fine noise is calmed a little
           (non-local means), so the material's own lines read;
  widen    a slab's top is 2.4 times as long as deep, the swatch about
           1.3. The swatch fills the top's depth: its left half at the
           slab's left end, its right half at the right end (a stitched
           border, corner rivets, a leaf in a corner stay where the sheet
           drew them), and the middle between quilted from the swatch:
           patches of it, each the best fit to what it overlaps, joined
           along their least visible seams and holding no decoration, so
           nothing is stretched, mirrored or repeated whole.

top(mid) returns the material's refined top (H, W, 3, 0..1 floats),
cached in sheet_cache/s70_<mid>.png (gitignored, rebuilt from the
sheets). tools/maps/sheetpaint.py paints the slab from it.

    python3 tools/slabs/sheet70.py                 # every material the sheets draw, and review sheets
    python3 tools/slabs/sheet70.py balsa iron      # some, with before/after
    python3 tools/slabs/sheet70.py --fits          # the cut boxes drawn on each sheet
"""

from __future__ import annotations

import re
import sys
import zlib
from functools import lru_cache
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SHEETS = HERE / "reference" / "sheets70"
CONFIG = ROOT / "src" / "shared" / "Config.luau"
CACHE = HERE / "sheet_cache"
OUT = HERE / "out"

# "Never mind, leave the textures as is, just modify them to fit on the
# slabs": off, a top is the swatch as drawn, fitted to the slab's length
# (fit()); on, refined against the generator's tells first (refine())
REFINE = False
# sheets whose numbers do not follow the game's order (08-10 name other
# materials than the game has at 071-100): their labels, read off the
# sheet, matched to the game's materials by name (ALIAS for spellings);
# a label the game has no material for, or one an earlier sheet already
# draws at its own number (Pearl, Titanium), is left unused
LABELS = {
    8: ["Moonstone", "Starstone", "Sunstone", "Frostwood", "Shadowglass",
        "Bloodstone", "Stormrock", "Sunmetal", "Moonmetal", "Voidstone"],
    9: ["Pearl", "Opal", "Lapis Lazuli", "Malachite", "Azurite",
        "Rhodonite", "Carnelian", "Onyx", "Sodalite", "Alexandrite"],
    10: ["Mythril", "Orichalcum", "Cobalt", "Titanium", "Tungsten",
         "Chrome", "Netherrite", "Runestone", "Aetherium", "Eldrite"],
}
ALIAS = {"mythril": "mithril"}
BACKDROP = 0.16  # lightness under which the sheet is its dark backdrop
OPEN = 17  # px: frames, labels and lines thinner than this are opened away
BEVEL = 0.055  # the bevel, as a share of the swatch's width, cut off each side
BEVEL_OF = {7: 0.1}  # sheets drawn with a wider bevel
ASPECT = 7.92 / 3.28  # a slab's top, length over depth
DEPTH_PX = 400  # the refined top's depth in px (its length ASPECT times that)
# how much of the painted light comes out (0..1) and how broad it is (sigma,
# of the swatch's width): metal, glass and crystal lose their glare bands,
# the rest only the broad light across the face, so their mottling stays
DELIGHT = {"metal": (0.9, 0.09), "crystal": (0.8, 0.1)}
DELIGHT_ELSE = (0.5, 0.25)
PIT_SCALES = (1.0, 1.6, 2.5)  # px (sigma): the sizes of pit and speck looked for
PIT_ROUND = 0.4  # a spot's narrow over wide curvature: rounder than this is a pit, not a line
PIT_STRENGTH = 0.15  # lightness curvature (scaled): how much a pit must stand out
SPECK_STRENGTH = 0.22  # and a light speck (light bits are more often the material's own)
PIT_KEEP = 0.3  # about this share of them stays, in clusters...
PIT_DENSE = (40.0, 70.0, 0.85)  # ...rising to 0.85 from 40 to 70 spots per 10k px (pumice's holes are pumice)
# things laid on the material, which a slab of it would not have (a
# blossom, a leaf, a rivet; the research: props on a material swatch are
# the picture's, not the material's), marked by hand for the materials
# that have them: by colour (a rule on Lab: L, a, b, hue angle h in
# degrees, chroma C) and/or boxes (fractions of the face: x0, y0, x1, y1).
# The top is quilted from the rest. Kept: what is the material itself
# (moss on mossstone, the fireflies' round glow on fireflybark, veins)
DECOR = {
    "cherrywood": (lambda L, a, b, h, C: ((L > 55) & (h < 32)) | ((h < 25) & (C > 20)), ()),
    "willow": (lambda L, a, b, h, C: a < -7, ()),
    "palmwood": (lambda L, a, b, h, C: a < 9, ()),
    "castiron": (lambda L, a, b, h, C: (L > 60) & (C < 12), ()),
    "autumnwood": (None, ((0.0, 0.0, 0.5, 0.6), (0.48, 0.42, 1.0, 1.0))),
    # its starbursts with their haze by colour, its leaves by box
    "fireflybark": (lambda L, a, b, h, C: ((L > 45) & (b > 38) & (a > 2)) | (L > 80),
                    ((0.0, 0.0, 0.38, 0.42), (0.85, 0.25, 1.0, 0.62), (0.73, 0.77, 1.0, 1.0))),
    # its two sprigs of berries and gold leaves
    "rowanwood": (None, ((0.0, 0.0, 0.42, 0.47), (0.66, 0.45, 1.0, 1.0), (0.42, 0.82, 0.7, 1.0))),
    # its purple leaves
    "moonwood": (lambda L, a, b, h, C: (C > 35) & (L > 40) & (b < -20), ()),
    # sheets 14 to 20: leaves, flowers, butterflies and lanterns on the material
    "frostbirch": (lambda L, a, b, h, C: (b < -22) & (C > 26), ()),  # its blue leaves (not the snow's shade)
    "wisteriabough": (lambda L, a, b, h, C: ((C > 28) & (h > 280) & (h < 345)) | (a < -8), ()),
    "spiritwood": (None, ((0.03, 0.15, 0.25, 0.5), (0.83, 0.0, 1.0, 0.22), (0.6, 0.4, 0.86, 0.7),
                          (0.0, 0.66, 0.13, 0.93))),
    "crystalbark": (lambda L, a, b, h, C: (a < -6) & (L > 45), ()),
    "livingrock": (lambda L, a, b, h, C: (L > 58) & (a < -18) & (b > 35), ()),
    "lanternwood": (lambda L, a, b, h, C: L > 66, ()),  # its lanterns and pale leaves
    "mandrakeroot": (lambda L, a, b, h, C: ((L > 80) & (C < 20)) | ((a < -15) & (L > 35)), ()),
    "thunderoak": (None, ((0.08, 0.0, 0.35, 0.3), (0.68, 0.62, 1.0, 1.0), (0.88, 0.0, 1.0, 0.25))),
    "livingwood": (None, ((0.0, 0.0, 0.15, 0.2), (0.88, 0.05, 1.0, 0.3), (0.75, 0.68, 1.0, 1.0))),
    "spiritglass": (None, ((0.15, 0.0, 0.32, 0.25), (0.65, 0.18, 0.86, 0.5))),
    "druidstone": (lambda L, a, b, h, C: (L > 82) & (C < 22), ()),  # its white flowers
    "enchantedstone": (lambda L, a, b, h, C: (L > 85) & (C < 12), ()),
    # sheets 21 to 25
    "spellwood": (lambda L, a, b, h, C: (L > 72) & (b < -2), ()),  # its pale flowers (the bark is warm)
    "fairywood": (lambda L, a, b, h, C: (L > 86) & (C < 20), ()),  # its butterflies
}
# round glows put back on the finished top, each its own size and
# brightness (the sheet's were copies of one starburst): material -> count
GLOWS = {"fireflybark": 7}
# features of the material itself that a slab would have once, not again
# and again (pine's knots): boxes on the face, as DECOR's; each is taken
# into the top at most once
ONCE = {
    "pine": ((0.14, 0.25, 0.42, 0.58), (0.66, 0.66, 0.97, 1.0)),
    "fossil": ((0.0, 0.08, 0.62, 0.72), (0.55, 0.0, 0.95, 0.32), (0.5, 0.48, 1.0, 1.0)),  # ammonite, ferns
    "amber": ((0.4, 0.12, 0.88, 0.62), (0.03, 0.18, 0.4, 1.0)),  # the insect, the sprig
    "voidstone": ((0.15, 0.1, 0.9, 0.95),),  # the swirl
    "aetherium": ((0.22, 0.18, 0.82, 0.85),),
    "runestone": ((0.08, 0.0, 0.92, 1.0),),  # the rune in its ring
    "starstone": ((0.22, 0.05, 0.82, 0.88),),  # its star in its ring (sheet 24)
    "moonwood": ((0.25, 0.7, 0.48, 1.0),),  # the crescent
    # sheets 14 to 20: the swirl, crescent, sigils, rune rings, ball and stars
    "whirlpoolstone": ((0.3, 0.2, 0.8, 0.8),),
    "lunar": ((0.28, 0.08, 0.6, 0.48),),
    "cursedstone": ((0.38, 0.25, 0.72, 0.78),),
    "enchantedstone": ((0.22, 0.05, 0.85, 0.95),),
    "glyphstone": ((0.3, 0.05, 1.0, 1.0),),
    "balllightning": ((0.28, 0.12, 0.75, 0.88),),
    "stargarnet": ((0.42, 0.22, 0.78, 0.68),),
    "hengestone": ((0.15, 0.0, 0.78, 0.85),),
    "wardiron": ((0.32, 0.32, 0.68, 0.78),),
    "runesteel": ((0.35, 0.38, 0.75, 0.95),),
    "druidstone": ((0.36, 0.18, 0.78, 0.85),),
    "frostbirch": ((0.64, 0.22, 0.9, 0.52),),  # the knot
    "holycrystal": ((0.22, 0.0, 0.85, 0.75),),
    # sheets 21 to 25: sigils, crests, the sphinx, the crown, the clock, suns,
    # the dragon, the comet and the pearl
    "arcanecrystal": ((0.22, 0.08, 0.82, 0.88),),
    "arcanestone": ((0.3, 0.12, 0.85, 0.9),),
    "sealstone": ((0.18, 0.05, 0.88, 0.95),),
    "sphinxstone": ((0.38, 0.12, 1.0, 1.0),),
    "crownruby": ((0.0, 0.35, 1.0, 1.0),),
    "timewornrelic": ((0.0, 0.3, 1.0, 1.0),),
    "maelstrom": ((0.22, 0.08, 0.88, 0.92),),
    "astralalloy": ((0.35, 0.0, 0.95, 0.75), (0.05, 0.5, 0.4, 0.9)),
    "drakefire": ((0.1, 0.08, 1.0, 0.95),),
    "sunstone": ((0.25, 0.08, 0.88, 0.88),),
    "oraclestone": ((0.2, 0.15, 0.8, 0.88),),
    "zodiacstone": ((0.15, 0.0, 1.0, 1.0),),
    "starlite": ((0.28, 0.0, 0.78, 0.72),),
    "wyrmpearl": ((0.3, 0.08, 0.82, 0.88),),
    "cometore": ((0.18, 0.12, 0.72, 0.78),),
    "solsticestone": ((0.12, 0.0, 1.0, 0.9),),
}
# on metal, the broad glare (the brightest GLARE of the face, broadly) is
# left out of the quilt as well: dividing it out leaves a pale stripe
# where it had burnt the colour and grain away, which the quilt repeated
GLARE = 0.18
# metals whose bright is the pattern, not glare: plating's runs across its
# plates (cut out, the plates fall apart), clockbrass's is its gears
GLARE_KEPT = ("plating", "clockbrass", "circuitalloy", "wardiron", "runesteel")  # and their traces and trims
# features drawn at the swatch's corners (cast iron's bolts) that belong at
# the slab's: the plate quilted plain, then each put back at its corner
CORNERS = ("castiron",)
DECOR_GROW = 9  # px: a decoration's mask grown to take its drop shadow too
INSET = {"leather": 0.05}
# patches the full depth for materials in rows or columns that must stay
# whole: bamboo's stalks, brick's courses (seams only run across them)
PATCH_OF = {"bamboo": 1.0, "brick": 1.0, "plating": 1.0, "clockbrass": 1.0, "circuitalloy": 1.0,
            "manticorespine": 1.0}  # more cut off each side: leather's stitched border
CALM = 4.0  # non-local means strength (0..255 scale)
PATCH = 0.42  # of the top's depth: a quilting patch (smaller when decorations leave no room)
OVERLAP = 0.35  # of a patch: how much it overlaps those laid before it
PICK = 3  # each patch is one of the best this many fits, at random
REUSE = 1.2  # cost (in median fits) of a patch sharing all its picture with one taken before (less for less)
FEATHER = 2.0  # px: seams blended across this much, so no seam is a hard line
SEAM_EDGE = 0.25  # of the overlap: a seam kept off its edges (there it would run straight along the patch)
TONE = 0.33  # of a patch: how far into it its broad tone is eased to what it overlaps
# the most (RGB distance) that easing moves a colour: a broad shift of light,
# not one colour pushed onto another (lava's orange added to a patch of rock
# and crystal made greens and purples that are in neither). From sheet 14 on:
# any change to a patch changes every seam and pick after it, so limiting it
# on sheets 01 to 13 would re-roll the tops already uploaded
TONE_MOST = 0.12
TONE_MOST_FROM = 14
# the finish after widening, from what the research found makes a picture
# read as generated: (chroma kept, of shadows' chroma kept, mottling,
# grain) per impact kind
FINISH = {
    "wood": (0.88, 0.7, 0.05, 0.022),
    "stone": (0.86, 0.7, 0.06, 0.032),
    "metal": (0.85, 0.75, 0.04, 0.014),
    "crystal": (0.95, 0.85, 0.03, 0.010),
}
QUIET = 0.35  # up to this much of the finest detail softened, in patches (detail not spread evenly)
FLAT_LIGHT = 0.45  # of the painted highlight on every ridge taken out of the colour map (the normal map lights it)
FLAT_SHADE = 0.3  # and of the painted shade along every groove


# ------------------------------------------------------------------- materials


@lru_cache(maxsize=1)
def order() -> list[tuple[str, str, str]]:
    """(id, name, kind) of every material in the sheets' order: by chance,
    commonest first, as Config lists them (the sheets number them so)."""
    src = CONFIG.read_text()
    mats = re.findall(r'\bm\(\s*"([a-z0-9]+)",\s*"([^"]+)",\s*([\d_.]+),\s*"\w+",\s*"#\w+",\s*"(\w+)"', src)
    rows = sorted(((float(c.replace("_", "")), i, mid, name, kind) for i, (mid, name, c, kind) in enumerate(mats)))
    return [(mid, name, kind) for _, _, mid, name, kind in rows]


def sheets() -> list[Path]:
    return sorted(SHEETS.glob("sheet_*.png"))


def number(path: Path) -> int:
    return int(re.search(r"(\d+)", path.stem).group(1))


def _key(name: str) -> str:
    k = re.sub(r"[^a-z0-9]", "", name.lower())
    return ALIAS.get(k, k)


@lru_cache(maxsize=1)
def drawn() -> dict[str, tuple[Path, int]]:
    """material id -> (its sheet, its place 0..9 on it), for every sheet
    there is: by the sheet's numbering, or by its LABELS' names."""
    out: dict[str, tuple[Path, int]] = {}
    ids = order()
    labelled = []
    for p in sheets():
        n = number(p)
        if n in LABELS:
            labelled.append(p)
            continue
        for j in range(10):
            k = (n - 1) * 10 + j
            if k < len(ids):
                out[ids[k][0]] = (p, j)
    by_name = {_key(name): mid for mid, name, _ in ids}
    for p in labelled:
        for j, label in enumerate(LABELS[number(p)]):
            mid = by_name.get(_key(label))
            if mid and mid not in out:
                out[mid] = (p, j)
    return out


def kind(mid: str) -> str:
    """The material's impact kind in Config: 'wood', 'stone', 'metal' or
    'crystal'."""
    return {m: kd for m, _, kd in order()}.get(mid, "stone")


# ------------------------------------------------------------------------- cut


@lru_cache(maxsize=8)
def image(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"), np.float32) / 255.0


@lru_cache(maxsize=8)
def boxes(path: Path) -> list[tuple[int, int, int, int]]:
    """The ten swatches' outer boxes (x0, y0, x1, y1) on a sheet, in
    reading order (two rows of five)."""
    img = image(path)
    L = img @ np.array([0.299, 0.587, 0.114], np.float32)
    mask = (L > BACKDROP).astype(np.uint8)
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    # fill each swatch's inside (a dark one, obsidian, is held by its
    # bevel): holes up to a swatch's size, not a whole frame cell's
    filled = mask.copy()
    cnts, hier = cv2.findContours(mask, cv2.RETR_CCOMP, cv2.CHAIN_APPROX_SIMPLE)
    for c, h in zip(cnts, hier[0]):
        if h[3] >= 0 and cv2.contourArea(c) < 0.06 * mask.size:
            cv2.drawContours(filled, [c], -1, 1, thickness=cv2.FILLED)
    k = cv2.getStructuringElement(cv2.MORPH_RECT, (OPEN, OPEN))
    opened = cv2.morphologyEx(filled, cv2.MORPH_OPEN, k)
    n, _, stats, _ = cv2.connectedComponentsWithStats(opened)
    H, W = L.shape
    good = []
    for i in range(1, n):
        x, y, w, h, a = stats[i]
        # a swatch found whole: a big, roughly square, solid block (the
        # side strips are long and thin, the frames and the title thinner
        # still). A dark or gappy one (obsidian, pinecone) may be found
        # only in part; the grid makes it whole below
        if w > W * 0.1 and h > H * 0.14 and 0.95 < w / h < 2.0 and a > 0.9 * w * h:  # sheet 12's are wider
            good.append((x, y, x + w, y + h))
    # the swatches stand in two rows of five columns: each row's top and
    # bottom, and each column's sides, from the swatches found whole in it
    def groups(vals: list[float], gap: float) -> list[list[int]]:
        order_ = sorted(range(len(vals)), key=lambda i: vals[i])
        out_: list[list[int]] = []
        for i in order_:
            if out_ and vals[i] - vals[out_[-1][-1]] < gap:
                out_[-1].append(i)
            else:
                out_.append([i])
        return out_

    rows = groups([b[1] for b in good], H * 0.1)
    cols = groups([(b[0] + b[2]) / 2 for b in good], W * 0.08)
    if len(rows) != 2 or not 3 <= len(cols) <= 5:
        raise SystemExit(f"{path.name}: found {len(rows)} rows and {len(cols)} columns of swatches, not 2 and 5")
    ys = [(int(np.median([good[i][1] for i in r])), int(np.median([good[i][3] for i in r]))) for r in rows]
    xs = [(int(np.median([good[i][0] for i in c])), int(np.median([good[i][2] for i in c]))) for c in cols]
    if len(xs) < 5:
        # a column with both swatches too dark to be found whole (lapis
        # lazuli over onyx): the columns are evenly spaced, so the missing
        # one is where the step puts it, the grid centred on the sheet
        mids = [(a + b) / 2 for a, b in xs]
        step = min(b - a for a, b in zip(mids, mids[1:]))
        half = float(np.median([b - a for a, b in xs])) / 2
        starts = [mids[0] - m * step for m in range(6 - len(xs))]
        start = min(starts, key=lambda s: abs(s + 2 * step - W / 2))
        grid = [start + k * step for k in range(5)]
        if any(min(abs(g - m) for g in grid) > 0.1 * step for m in mids):
            raise SystemExit(f"{path.name}: the columns found are not evenly spaced")
        xs = [next(((a, b) for a, b in xs if abs((a + b) / 2 - g) < 0.1 * step), (int(g - half), int(g + half)))
              for g in grid]
    return [(x0, y0, x1, y1) for y0, y1 in ys for x0, x1 in xs]


def face(path: Path, j: int) -> np.ndarray:
    """Swatch j's face, inside its bevel."""
    x0, y0, x1, y1 = boxes(path)[j]
    mid = {v: k for k, v in drawn().items()}.get((path, j), "")
    b = int(round((BEVEL_OF.get(number(path), BEVEL) + INSET.get(mid, 0.0)) * (x1 - x0)))
    return image(path)[y0 + b:y1 - b, x0 + b:x1 - b].copy()


# ---------------------------------------------------------------------- refine

LUMA = np.array([0.299, 0.587, 0.114], np.float32)


def delight(img: np.ndarray, strength: float, sigma: float, chroma: bool = False) -> np.ndarray:
    """The painted light broader than sigma (of the width) divided out
    (strength 0..1), its mean kept. With chroma, the colour's strength is
    evened out the same way (its broad departures from the mean colour
    taken out): a glare band on metal is paler as well as lighter, and
    would stay a pale stripe."""
    L = img @ LUMA
    low = cv2.GaussianBlur(L, (0, 0), sigma * img.shape[1])
    ratio = (float(np.mean(low)) / np.maximum(low, 1e-3)) ** strength
    out = np.clip(img * ratio[..., None], 0, None)
    if chroma:
        lab = cv2.cvtColor(np.clip(out, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
        low_ab = cv2.GaussianBlur(lab[..., 1:], (0, 0), sigma * img.shape[1])
        lab[..., 1:] -= strength * (low_ab - low_ab.reshape(-1, 2).mean(0))
        out = cv2.cvtColor(lab, cv2.COLOR_LAB2RGB)
    # the glare's hottest cores, past what dividing evens out
    hi = np.percentile(out @ LUMA, 99.0)
    return np.clip(np.minimum(out, out / np.maximum((out @ LUMA)[..., None], 1e-3) * min(hi, 1.0)), 0, 1)


def _noise(shape: tuple[int, int], seed: int, scale: float) -> np.ndarray:
    """Smooth noise 0..1, blobs about `scale` px across."""
    rng = np.random.default_rng(seed)
    n = rng.random(shape).astype(np.float32)
    n = cv2.GaussianBlur(n, (0, 0), scale / 2.5)
    n -= n.min()
    return n / max(float(n.max()), 1e-6)


def _box(r: tuple[float, float, float, float], h: int, w: int) -> np.ndarray:
    x0, y0, x1, y1 = r
    m = np.zeros((h, w), np.uint8)
    m[int(y0 * h):int(np.ceil(y1 * h)), int(x0 * w):int(np.ceil(x1 * w))] = 1
    return m


def decor(mid: str, img: np.ndarray) -> np.ndarray:
    """Where the face holds a decoration (DECOR), its drop shadow with it:
    none of it is a pit to fill or a patch to carry onto the slab."""
    h, w = img.shape[:2]
    m = np.zeros((h, w), np.uint8)
    rule, rects = DECOR.get(mid, (None, ()))
    if rule is not None:
        lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
        L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
        m |= rule(L, a, b, np.degrees(np.arctan2(b, a)) % 360, np.hypot(a, b)).astype(np.uint8)
        m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
        n, lab_, stats, _ = cv2.connectedComponentsWithStats(m)
        m[np.isin(lab_, [i for i in range(1, n) if stats[i][4] < 40])] = 0  # stray specks of the material
    for r in rects:
        m |= _box(r, h, w)
    if kind(mid) == "metal" and mid not in GLARE_KEPT:
        broad = cv2.GaussianBlur(img @ LUMA, (0, 0), 0.04 * w)
        m |= (broad > np.quantile(broad, 1 - GLARE)).astype(np.uint8)
    if not m.any():
        return m > 0
    k = 2 * DECOR_GROW + 1
    return cv2.dilate(m, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k))) > 0


def spots(L: np.ndarray) -> list[tuple[int, int, float, int]]:
    """Small round pits (dark, sign +1) and specks (light, -1): (x, y, sigma,
    sign) at each one's centre, found where the lightness curves up (or
    down) both ways, about as much one way as the other (a line curves
    one way only), more than PIT_STRENGTH, across a few sizes."""
    best = np.zeros(L.shape, np.float32)
    scale = np.zeros(L.shape, np.float32)
    sign = np.zeros(L.shape, np.int8)
    for s in PIT_SCALES:
        g = cv2.GaussianBlur(L, (0, 0), s)
        xx = cv2.Sobel(g, cv2.CV_32F, 2, 0, ksize=3)
        yy = cv2.Sobel(g, cv2.CV_32F, 0, 2, ksize=3)
        xy = cv2.Sobel(g, cv2.CV_32F, 1, 1, ksize=3)
        tr, det = xx + yy, xx * yy - xy * xy
        disc = np.sqrt(np.maximum((xx - yy) ** 2 / 4 + xy * xy, 0))
        lo, hi = tr / 2 - disc, tr / 2 + disc  # the two curvatures
        for sg, small, big in ((1, lo, hi), (-1, -hi, -lo)):
            # a dark pit: both curvatures up (lo > 0); a light speck: both down
            ok = (small > 0) & (small > PIT_ROUND * big) & (det > 0)
            r = np.where(ok, small * s * s, 0)
            if sg < 0:  # a speck must stand out more, so weigh it down
                r = r * (PIT_STRENGTH / SPECK_STRENGTH)
            m = r > best
            best[m], scale[m], sign[m] = r[m], s, sg
    peak = (best == cv2.dilate(best, np.ones((7, 7), np.uint8))) & (best > PIT_STRENGTH)
    edge = 4  # the face's own edge reads as curvature; none there
    peak[:edge], peak[-edge:], peak[:, :edge], peak[:, -edge:] = False, False, False, False
    ys, xs = np.nonzero(peak)
    return [(int(x), int(y), float(scale[y, x]), int(sign[y, x])) for x, y in zip(xs, ys)]


def holes(img: np.ndarray, seed: int, deco: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Evenly strewn small pits and specks thinned into clusters: the
    image with most filled in, and the mask of what was filled."""
    L = (img @ LUMA).astype(np.float32)
    found = [sp for sp in spots(L) if not deco[sp[1], sp[0]]]
    lo, hi, most = PIT_DENSE
    density = len(found) / L.size * 1e4
    keep = PIT_KEEP + (most - PIT_KEEP) * float(np.clip((density - lo) / (hi - lo), 0, 1))
    keepfield = _noise(L.shape, seed, img.shape[1] * 0.35)
    thresh = np.quantile(keepfield, 1 - keep)
    fill = np.zeros(L.shape, np.uint8)
    for x, y, s, _ in found:
        # big pits are kept a little more than small ones
        if keepfield[y, x] > thresh - 0.08 * (s - PIT_SCALES[0]):
            continue
        cv2.circle(fill, (x, y), int(round(2.2 * s + 1)), 1, -1)
    u8 = (np.clip(img, 0, 1) * 255).astype(np.uint8)
    out = cv2.inpaint(u8, fill, 3, cv2.INPAINT_TELEA)
    return out.astype(np.float32) / 255.0, fill


def calm(img: np.ndarray) -> np.ndarray:
    u8 = (np.clip(img, 0, 1) * 255).astype(np.uint8)
    return cv2.fastNlMeansDenoisingColored(u8, None, CALM, CALM, 5, 15).astype(np.float32) / 255.0


# ----------------------------------------------------------------------- widen


def _cut(err: np.ndarray) -> np.ndarray:
    """Least-error path down an (h, w) error map: for each row, the column
    the seam crosses at (dynamic programming)."""
    h, w = err.shape
    cost = err.copy()
    for y in range(1, h):
        prev = cost[y - 1]
        left = np.r_[np.inf, prev[:-1]]
        right = np.r_[prev[1:], np.inf]
        cost[y] += np.minimum(np.minimum(left, prev), right)
    path = np.zeros(h, int)
    path[-1] = int(np.argmin(cost[-1]))
    for y in range(h - 2, -1, -1):
        c = path[y + 1]
        lo, hi = max(0, c - 1), min(w, c + 2)
        path[y] = lo + int(np.argmin(cost[y, lo:hi]))
    return path


def _ssd(src: np.ndarray, tgt: np.ndarray, m: np.ndarray) -> np.ndarray:
    """Sum of m * (src patch - tgt)^2 for every place a tgt-sized patch
    fits in src (three channels): the masked match, done by correlation."""
    m3 = np.repeat(m[..., None], 3, -1).astype(np.float32)
    a = cv2.matchTemplate(src * src, m3, cv2.TM_CCORR)
    b = cv2.matchTemplate(src, m3 * tgt, cv2.TM_CCORR)
    return a - 2 * b + float((m3 * tgt * tgt).sum())


def _patch_size(deco: np.ndarray, h: int, share: float) -> int:
    """The quilting patch: `share` of the depth, smaller while fewer than one
    place in thirty for it holds no decoration."""
    P = int(round(share * h))
    while P > 24:
        free = cv2.matchTemplate(deco, np.ones((P, P), np.float32), cv2.TM_CCORR) < 0.5
        if free.mean() > 1 / 30:
            break
        P = int(P * 0.85)
    return P


def _fill(out: np.ndarray, have: np.ndarray, src: np.ndarray, deco: np.ndarray, xs, ys, P: int, O: int,
          rng: np.random.Generator, used: np.ndarray, once: tuple[np.ndarray, ...] = (),
          hold: np.ndarray | None = None, most: float | None = None) -> None:
    """Patches of src laid at xs x ys (their top left corners) into out
    where have is not yet set, by image quilting (see quilt), `used`
    counting what of src was taken. A patch's tone is not eased toward
    what `hold` (on out, 0..1) marks, nor by more than `most` (if given)."""
    held = cv2.matchTemplate(deco, np.ones((P, P), np.float32), cv2.TM_CCORR)
    rows, cols = np.mgrid[0:P, 0:P]
    for y in ys:
        for x in xs:
            tgt = np.ascontiguousarray(out[y:y + P, x:x + P])
            known = have[y:y + P, x:x + P]
            n = int(known.sum())
            if n:
                cost = _ssd(src, tgt, known.astype(np.float32)) / n
                cost = cost / max(float(np.median(cost)), 1e-6)
            else:
                cost = np.zeros(held.shape, np.float32)
            # ties (the first patch has nothing to fit) broken at random,
            # not always the swatch's top left corner
            cost = cost + REUSE * used + 1e3 * held + 1e-3 * rng.random(cost.shape)
            flat = np.argsort(cost, axis=None)[:PICK]
            sy, sx = np.unravel_index(flat[int(rng.integers(0, len(flat)))], cost.shape)
            patch = src[sy:sy + P, sx:sx + P].copy()
            if n:  # its broad tone eased to what it overlaps (not to a held feature), fading into it
                k = known.astype(np.float32)
                if hold is not None:
                    k = k * (1 - hold[y:y + P, x:x + P])
                sg = max(2.0, O / 2)
                diff = cv2.GaussianBlur((tgt - patch) * k[..., None], (0, 0), sg)
                diff /= np.maximum(cv2.GaussianBlur(k, (0, 0), sg), 1e-3)[..., None]
                if most is not None:
                    diff *= np.minimum(1.0, most / np.maximum(np.linalg.norm(diff, axis=-1), 1e-6))[..., None]
                far = cv2.distanceTransform((1 - known).astype(np.uint8), cv2.DIST_L2, 3)
                patch = patch + diff * np.exp(-far / (TONE * P))[..., None]
            err = ((patch - tgt) ** 2).sum(-1)
            edge = SEAM_EDGE * O
            ramp = np.clip(1 - np.minimum(np.arange(O), O - 1 - np.arange(O)) / max(edge, 1), 0, 1)
            pen = 4 * float(np.median(err)) * ramp
            take = np.ones((P, P), np.float32)
            if x > 0 and known[:, :O].all():  # the seam down the left overlap
                path = _cut(err[:, :O] + pen[None, :])
                take[(cols < path[:, None]) & (cols < O)] = 0
            if y > 0 and known[:O].all():  # and along the overlap above
                path = _cut(err[:O].T + pen[None, :])
                take[(rows < path[None, :]) & (rows < O)] = 0
            a = cv2.GaussianBlur(take, (0, 0), FEATHER) if FEATHER > 0 else take
            a = np.where(known, np.minimum(a, take + 0.5), 1.0)[..., None]
            out[y:y + P, x:x + P] = tgt * (1 - a) + patch * a
            have[y:y + P, x:x + P] = True
            took = [f for f in once if f[sy:sy + P, sx:sx + P].sum() > 0.3 * f.sum()]
            if took:  # those features are not to be taken again
                deco = np.maximum(deco, np.maximum.reduce(took).astype(np.float32))
                held = cv2.matchTemplate(deco, np.ones((P, P), np.float32), cv2.TM_CCORR)
                once = tuple(f for f in once if not any(f is g for g in took))
            # a later patch sharing picture with this one costs more, by how much
            fy = np.clip(1 - np.abs(np.arange(used.shape[0]) - sy) / P, 0, 1)
            fx = np.clip(1 - np.abs(np.arange(used.shape[1]) - sx) / P, 0, 1)
            used += (fy[:, None] * fx[None, :]).astype(np.float32)


def _rows(h: int, P: int, O: int) -> np.ndarray:
    return np.linspace(0, h - P, max(1, int(np.ceil((h - P) / (P - O))) + 1)).round().astype(int)


def quilt(src: np.ndarray, deco: np.ndarray, width: int, seed: int, share: float = PATCH,
          once: tuple[np.ndarray, ...] = ()) -> np.ndarray:
    """A new (h, width) picture of the material in src (h, w, 3), by image
    quilting: square patches of src laid in rows, each one of the PICK
    best fits to what it overlaps (searched over every place in src), its
    tone eased to it, and joined along the least visible seam of the
    overlap, softened FEATHER px. Patches holding a decoration (deco > 0:
    a blossom, a leaf, a rivet) are not taken, and a place in src taken
    before costs REUSE more, so no part of the swatch shows twice. A
    `once` feature (a mask on src) taken into a patch is not taken again."""
    h, w = src.shape[:2]
    rng = np.random.default_rng(seed)
    P = min(_patch_size(deco, h, share), h, w - 1)
    O = max(4, int(round(OVERLAP * P)))
    xs = np.linspace(0, width - P, int(np.ceil((width - P) / (P - O))) + 1).round().astype(int)
    out = np.zeros((h, width, 3), np.float32)
    have = np.zeros((h, width), bool)
    used = np.zeros((h - P + 1, w - P + 1), np.float32)
    _fill(out, have, src, deco, xs, _rows(h, P, O), P, O, rng, used, once)
    return out


def fit(src: np.ndarray, deco: np.ndarray, width: int, seed: int, share: float = PATCH,
        most: float | None = None) -> np.ndarray:
    """The swatch src (h, w, 3) fitted to a slab top `width` long: the
    whole swatch, as drawn, in the middle, and both ends carried on from
    it by quilting (as quilt: patches of the swatch that fit what they
    join, along the least visible seams), none holding a feature drawn
    once (deco > 0), so nothing is stretched or mirrored and nothing drawn
    once shows twice. A patch's tone is eased by at most `most`, if given."""
    h, w = src.shape[:2]
    if width <= w:
        x0 = (w - width) // 2
        return src[:, x0:x0 + width].copy()
    rng = np.random.default_rng(seed)
    c0 = (width - w) // 2
    # no wider than one column of patches fills an end with (past it, a
    # patch would run off the slab)
    P = min(_patch_size(deco, h, share), h, w - 1, int(c0 / (1 - OVERLAP)))
    O = max(4, int(round(OVERLAP * P)))
    out = np.zeros((h, width, 3), np.float32)
    have = np.zeros((h, width), bool)
    out[:, c0:c0 + w], have[:, c0:c0 + w] = src, True
    used = np.zeros((h - P + 1, w - P + 1), np.float32)
    ys = _rows(h, P, O)
    # the swatch's own features (a leaf at its edge) do not tint the tone of
    # the ends' first patches, which overlap it (that left a smear of leaf)
    hold = np.zeros((h, width), np.float32)
    hold[:, c0:c0 + w] = cv2.GaussianBlur(deco.astype(np.float32), (0, 0), 2.0)

    def onward(out, have, src, deco, start, used, hold):
        """The columns from `start` on (to the right) filled."""
        first, last = start - O, width - P
        xs = np.linspace(first, last, max(1, int(np.ceil((last - first) / (P - O))) + 1)).round().astype(int)
        _fill(out, have, src, deco, xs, ys, P, O, rng, used, hold=hold, most=most)

    onward(out, have, src, deco, c0 + w, used, hold)
    # the left end: the same, in the picture seen in a mirror, then turned
    # back, so its patches are not mirrored
    fo, fh, fu = out[:, ::-1].copy(), have[:, ::-1].copy(), used[:, ::-1].copy()
    onward(fo, fh, np.ascontiguousarray(src[:, ::-1]), np.ascontiguousarray(deco[:, ::-1]), width - c0, fu,
           np.ascontiguousarray(hold[:, ::-1]))
    return fo[:, ::-1].copy()


def corners(out: np.ndarray, src: np.ndarray, deco: np.ndarray) -> np.ndarray:
    """Each feature of src (deco > 0, a bolt with its shadow) laid onto out
    at the same corner, as far from its edges as in src: a plate's corner
    bolts at the slab's corners, wherever the plate is longer. Its rim
    blended in, its tone shifted to the plate it now sits on."""
    h, w = src.shape[:2]
    W = out.shape[1]
    out = out.copy()
    n, lab, stats, cent = cv2.connectedComponentsWithStats(deco.astype(np.uint8))
    for i in range(1, n):
        x, y, bw, bh, _ = stats[i]
        X = x if cent[i][0] < w / 2 else x + W - w
        m = (lab[y:y + bh, x:x + bw] == i).astype(np.float32)
        a = cv2.GaussianBlur(m, (0, 0), 3.0) * m
        ring = (m > 0) & (cv2.erode(m, np.ones((9, 9), np.uint8)) == 0)
        piece = src[y:y + bh, x:x + bw]
        under = out[y:y + bh, X:X + bw]
        if ring.any():
            piece = piece + (under[ring].mean(0) - piece[ring].mean(0))
        out[y:y + bh, X:X + bw] = under * (1 - a[..., None]) + piece * a[..., None]
    return out


def _fbm(shape: tuple[int, int], seed: int, scales: tuple[float, ...]) -> np.ndarray:
    """Smooth noise about -1..1 summed over a few sizes (px), the bigger
    ones stronger, as natural variation is."""
    out = np.zeros(shape, np.float32)
    for i, s in enumerate(scales):
        n = _noise(shape, seed + 7919 * i, s) * 2 - 1
        out += n * (s / scales[0]) ** 0.5
    return out / max(float(np.abs(out).max()), 1e-6)


def glows(img: np.ndarray, n: int, seed: int) -> np.ndarray:
    """n round glows on img (H, W, 3), each its own size, warmth and
    brightness, none near another: a soft core and a wide faint halo,
    no rays."""
    H, W = img.shape[:2]
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    light = np.zeros((H, W, 3), np.float32)
    placed: list[tuple[float, float]] = []
    tries = 0
    while len(placed) < n and tries < 500:
        tries += 1
        x, y = rng.uniform(0.04, 0.96) * W, rng.uniform(0.08, 0.92) * H
        if any((x - px) ** 2 + (y - py) ** 2 < (0.14 * H) ** 2 for px, py in placed):
            continue
        placed.append((x, y))
        r = H * rng.uniform(0.012, 0.028)
        d2 = (xx - x) ** 2 + (yy - y) ** 2
        warm = rng.uniform(0.0, 1.0)
        col = np.array([1.0, 0.78 + 0.15 * warm, 0.25 + 0.25 * warm], np.float32)
        k = rng.uniform(0.6, 1.0)
        g = k * (1.6 * np.exp(-d2 / (2 * r * r)) + 0.45 * np.exp(-d2 / (2 * (3.5 * r) ** 2)))
        light += g[..., None] * col
    return 1 - (1 - img) * np.exp(-1.6 * light)


def finish(img: np.ndarray, kd: str, seed: int) -> np.ndarray:
    """What the research says gives a generated picture away, put right on
    the widened top (H, W, 3):

      oversaturation  colour pushed past what the material has, deepest in
                      the shade: chroma lowered, more so in the dark;
      evenness        the same tone everywhere: a slow mottling of tone and
                      a little of hue, as stains and minerals vary;
      even detail     the same sharpness everywhere: here and there the
                      finest detail is softened a little;
      smoothness      no fine grain, the picture's finest scales empty
                      (worse once scaled up): grain with a natural falloff
                      (stronger at the coarser of its scales), not even
                      either."""
    chroma, shade, mottle, grain = FINISH.get(kd, FINISH["stone"])
    H, W = img.shape[:2]
    lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    L = lab[..., 0]
    keep = chroma * (1 - (1 - shade) * np.clip((45 - L) / 35, 0, 1))
    lab[..., 1:] *= keep[..., None]
    m = _fbm((H, W), seed + 1, (H * 0.9, H * 0.35, H * 0.12))
    lab[..., 0] = L * (1 + mottle * m)
    lab[..., 1] += 1.2 * mottle / 0.05 * _fbm((H, W), seed + 2, (H * 0.7, H * 0.25))
    lab[..., 2] += 1.2 * mottle / 0.05 * _fbm((H, W), seed + 3, (H * 0.7, H * 0.25))
    out = cv2.cvtColor(lab, cv2.COLOR_LAB2RGB)
    quiet = np.clip(_fbm((H, W), seed + 4, (H * 0.5, H * 0.2)), 0, 1)[..., None] * QUIET
    out = out * (1 - quiet) + cv2.GaussianBlur(out, (0, 0), 1.4) * quiet
    rng = np.random.default_rng(seed + 5)
    g = np.zeros((H, W), np.float32)
    for s, amp in ((0.6, 0.5), (1.2, 0.8), (2.4, 1.0)):
        n = cv2.GaussianBlur(rng.standard_normal((H, W)).astype(np.float32), (0, 0), s)
        g += amp * n / max(float(n.std()), 1e-6)
    g /= float(g.std())
    where = 0.55 + 0.45 * _fbm((H, W), seed + 6, (H * 0.4, H * 0.15))
    out = out * (1 + grain * g * where)[..., None]
    return np.clip(out, 0, 1)


def albedo(img: np.ndarray) -> np.ndarray:
    """The colour map from a refined top: the light painted on every ridge
    and the shade in every groove (the generator draws the relief lit from
    one side, as a picture, not a material) mostly taken out, since the
    slab's normal map lights it in the game; colour and broad tone stay."""
    L = img @ LUMA
    low = cv2.GaussianBlur(L, (0, 0), img.shape[0] * 0.02)
    hp = L - low
    flat = low + np.where(hp > 0, hp * (1 - FLAT_LIGHT), hp * (1 - FLAT_SHADE))
    return np.clip(img * (flat / np.maximum(L, 1e-3))[..., None], 0, 1).astype(np.float32)


# ------------------------------------------------------------------------- top


def _seed(mid: str) -> int:
    return zlib.crc32(mid.encode())


def refine(mid: str) -> dict[str, np.ndarray]:
    """Every stage of a material's top, for review: face, delit, holes
    (with the filled mask), calm, top."""
    path, j = drawn()[mid]
    kd = kind(mid)
    f = face(path, j)
    st = {"face": f}
    st["deco"] = decor(mid, f)
    if not REFINE:  # as drawn, fitted to the slab: the ends carried on from the whole swatch
        hh, ww = f.shape[:2]
        deco = st["deco"].astype(np.float32)
        for r in ONCE.get(mid, ()):  # drawn once, in the swatch kept whole
            deco = np.maximum(deco, _box(r, hh, ww).astype(np.float32))
        st["deco"], st["filled"] = deco > 0, np.zeros((hh, ww), np.uint8)
        W = int(round(ASPECT * hh))
        share = PATCH_OF.get(mid, PATCH)
        if mid in CORNERS:
            wide = corners(quilt(f, deco, W, _seed(mid), share), f, st["deco"])
        else:
            wide = fit(f, deco, W, _seed(mid), share, TONE_MOST if number(path) >= TONE_MOST_FROM else None)
        big = cv2.resize(wide, (int(round(ASPECT * DEPTH_PX)), DEPTH_PX), interpolation=cv2.INTER_LANCZOS4)
        st["top"] = np.clip(big, 0, 1)
        return st
    st["delit"] = delight(f, *DELIGHT.get(kd, DELIGHT_ELSE), chroma=kd in DELIGHT)
    st["holes"], st["filled"] = holes(st["delit"], _seed(mid), st["deco"])
    st["calm"] = calm(st["holes"])
    h = st["calm"].shape[0]
    hh, ww = st["calm"].shape[:2]
    once = tuple(_box(r, hh, ww) for r in ONCE.get(mid, ()))
    wide = quilt(st["calm"], st["deco"].astype(np.float32), int(round(ASPECT * h)), _seed(mid),
                 PATCH_OF.get(mid, PATCH), once)
    big = cv2.resize(wide, (int(round(ASPECT * DEPTH_PX)), DEPTH_PX), interpolation=cv2.INTER_LANCZOS4)
    st["top"] = finish(np.clip(big, 0, 1), kd, _seed(mid))
    if mid in GLOWS:
        st["top"] = glows(st["top"], GLOWS[mid], _seed(mid) + 11)
    return st


def top(mid: str) -> np.ndarray:
    """The material's refined top: (DEPTH_PX, ASPECT * DEPTH_PX, 3) floats."""
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / f"s70_{mid}.png"
    src = drawn()[mid][0]
    stamp = max(src.stat().st_mtime, Path(__file__).stat().st_mtime)
    if path.exists() and path.stat().st_mtime > stamp:
        return np.asarray(Image.open(path).convert("RGB"), np.float32) / 255.0
    t = refine(mid)["top"]
    Image.fromarray((t * 255).round().astype(np.uint8)).save(path)
    return t


# ---------------------------------------------------------------- relief
# "Make normal/displacement maps for them all as well for use": a height
# (displacement) map for each fitted top, and its normal map. A painted
# texture's hollows (grain, pores, cracks, seams) are dark and its ridges
# light, so the height is the picture's light and dark at several sizes,
# the broad light (glare, a lit side) taken out first: a band of colour is
# not a hill, so the broadest sizes count least.
HEIGHT_FLAT = 0.2  # of the depth (sigma): the broad light and dark taken out
# smaller on metal and crystal, whose broad light is glare and sparkle, not shape
HEIGHT_FLAT_OF = {"metal": 0.05, "crystal": 0.1}
HEIGHT_BANDS = (1.0, 2.0, 4.0, 8.0, 16.0, 32.0)  # px at DEPTH_PX (sigma): the sizes the height is made of
HEIGHT_WEIGHTS = (0.6, 1.0, 1.4, 1.6, 1.3, 0.8)  # each size's share: pores, grain, cracks and plates lead
# where the picture is bright but the surface low: glowing cracks and seams
# (lava's, lightning's, the rune's groove), brick's mortar. A Lab rule (as
# DECOR's) and how far below the rest it sinks (of the height's range)
_GLOW_CRACK = (lambda L, a, b, h, C: (C > 40) & (L > 55), 0.35)
LOW = {
    "brick": (lambda L, a, b, h, C: (C < 16) & (L > 52), 0.3),
    "campfirecoal": _GLOW_CRACK,
    "volcanicrock": _GLOW_CRACK,
    "magma": _GLOW_CRACK,
    "earthcore": _GLOW_CRACK,
    "septarian": (lambda L, a, b, h, C: (C > 45) & (L > 60) & (b > 40), 0.3),
    "stormrock": (lambda L, a, b, h, C: (b < -12) & (L > 55), 0.35),
    "runestone": (lambda L, a, b, h, C: (b < -12) & (L > 55), 0.35),
    "blazestone": _GLOW_CRACK,
    "emberstone": _GLOW_CRACK,
    "lavastone": _GLOW_CRACK,
    "asteroidiron": _GLOW_CRACK,
    "stormstone": (lambda L, a, b, h, C: (b < -12) & (L > 55), 0.35),
    "stormore": (lambda L, a, b, h, C: (b < -12) & (L > 55), 0.35),
    "lightningore": (lambda L, a, b, h, C: (b < -12) & (L > 55), 0.35),
    "thunderstone": (lambda L, a, b, h, C: (b > 35) & (L > 60), 0.35),
    "cursedstone": (lambda L, a, b, h, C: (a > 35) & (L > 45), 0.35),
    "quakestone": _GLOW_CRACK,
    "molten": _GLOW_CRACK,
}
# studs: the height's full range on a slab (its normal map's strength); a
# brick's mortar is about this deep at the slab's scale (five bricks along it)
DISPLACE = {"wood": 0.035, "stone": 0.05, "metal": 0.03, "crystal": 0.03}


def displace(mid: str) -> float:
    """The height map's full range on the slab, in studs."""
    return DISPLACE.get(kind(mid), DISPLACE["stone"])


def height(mid: str, img: np.ndarray | None = None) -> np.ndarray:
    """The material's height map (0 low .. 1 high) over its top, the same
    size as top(mid)."""
    img = top(mid) if img is None else img
    H = img.shape[0]
    s = H / DEPTH_PX
    lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    L = lab[..., 0] / 100.0
    L = L - cv2.GaussianBlur(L, (0, 0), HEIGHT_FLAT_OF.get(kind(mid), HEIGHT_FLAT) * H)
    rule, sink = LOW.get(mid, (None, 0.0))
    if rule is not None:
        a, b = lab[..., 1], lab[..., 2]
        m = rule(lab[..., 0], a, b, np.degrees(np.arctan2(b, a)) % 360, np.hypot(a, b)).astype(np.float32)
        m = cv2.GaussianBlur(m, (0, 0), 1.5 * s)
        lo, hi = np.quantile(L, (0.02, 0.98))
        L = L * (1 - m) + m * (lo - sink * (hi - lo))
    blurred = [L] + [cv2.GaussianBlur(L, (0, 0), b * s) for b in HEIGHT_BANDS]
    h = sum(w * (blurred[i] - blurred[i + 1]) for i, w in enumerate(HEIGHT_WEIGHTS))
    lo, hi = np.quantile(h, (0.01, 0.99))
    return np.clip((h - lo) / max(float(hi - lo), 1e-6), 0, 1).astype(np.float32)


def normal(h: np.ndarray, studs: float) -> np.ndarray:
    """The tangent-space normal map (0..1, OpenGL: green up, as the slab
    painter writes it) of a height map h spanning `studs` across a top
    7.92 studs long."""
    per_px = 7.92 / h.shape[1]
    gy, gx = np.gradient(h.astype(np.float64) * studs)
    n = np.stack([-gx / per_px, gy / per_px, np.ones_like(gx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return (n * 0.5 + 0.5).astype(np.float32)


def export(folder: Path) -> None:
    """Every material's top as colour, height (16-bit) and normal maps,
    <id>_color.png, <id>_height.png, <id>_normal.png, for use elsewhere."""
    folder.mkdir(parents=True, exist_ok=True)
    for mid in drawn():
        t = top(mid)
        h = height(mid, t)
        cv2.imwrite(str(folder / f"{mid}_color.png"), (t[..., ::-1] * 255).round().astype(np.uint8))
        cv2.imwrite(str(folder / f"{mid}_height.png"), (h * 65535).round().astype(np.uint16))
        cv2.imwrite(str(folder / f"{mid}_normal.png"),
                    (normal(h, displace(mid))[..., ::-1] * 255).round().astype(np.uint8))
        print(mid, "ok")


# ---------------------------------------------------------------------- review


def _u8(a: np.ndarray) -> Image.Image:
    return Image.fromarray((np.clip(a, 0, 1) * 255).round().astype(np.uint8))


def review(ids: list[str], path: Path) -> None:
    """For each: the face as cut; the face with the filled pits in red and
    the decorations left out in blue; the refined top; its colour map."""
    rows = []
    for mid in ids:
        st = refine(mid)
        f = st["face"].copy()
        f[st["deco"]] = f[st["deco"]] * 0.45 + np.array([0.1, 0.3, 0.9]) * 0.55
        f[st["filled"] > 0] = f[st["filled"] > 0] * 0.3 + np.array([0.9, 0.1, 0.1]) * 0.7
        H = 220
        a = _u8(st["face"]).resize((int(st["face"].shape[1] * H / st["face"].shape[0]), H))
        b = _u8(f).resize(a.size)
        c = _u8(st["top"]).resize((int(H * ASPECT), H), Image.LANCZOS)
        d = _u8(albedo(st["top"])).resize(c.size, Image.LANCZOS) if REFINE else None
        row = Image.new("RGB", (a.width * 2 + c.width * (2 if d else 1) + 24, H + 18), (16, 14, 18))
        ImageDraw.Draw(row).text((4, 2), f"{mid} ({drawn()[mid][0].stem} #{drawn()[mid][1] + 1})", fill=(235, 235, 235))
        row.paste(a, (0, 18))
        row.paste(b, (a.width + 8, 18))
        row.paste(c, (a.width * 2 + 16, 18))
        if d:
            row.paste(d, (a.width * 2 + c.width + 24, 18))
        rows.append(row)
        print(mid, flush=True)
    W = max(r.width for r in rows)
    sheet = Image.new("RGB", (W, sum(r.height for r in rows)), (16, 14, 18))
    y = 0
    for r in rows:
        sheet.paste(r, (0, y))
        y += r.height
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)
    print("review:", path)


def fits(path: Path) -> None:
    for p in sheets():
        im = Image.open(p).convert("RGB")
        d = ImageDraw.Draw(im)
        for j, (x0, y0, x1, y1) in enumerate(boxes(p)):
            b = int(round(BEVEL_OF.get(number(p), BEVEL) * (x1 - x0)))
            d.rectangle((x0, y0, x1, y1), outline=(255, 0, 0), width=2)
            d.rectangle((x0 + b, y0 + b, x1 - b, y1 - b), outline=(0, 255, 0), width=2)
        im.save(path.parent / f"{path.stem}_{p.stem}.png")
        print(p.name, "ok")


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--fits" in sys.argv:
        fits(OUT / "s70_fits.png")
        return
    ids = args or list(drawn())
    for k in range(0, len(ids), 10):
        review(ids[k:k + 10], OUT / f"s70_review{k // 10 + 1}.png")
    if not args:
        for mid in ids:
            top(mid)


if __name__ == "__main__":
    main()
