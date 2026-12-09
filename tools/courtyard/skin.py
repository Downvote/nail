#!/usr/bin/env python3
"""The courtyard's textures: one atlas cut from the stylized texture sheet
(reference/textures.webp), and the rule that dresses every face with a
cell of it.

Every palette colour (props.PAL) wears its own cells. Each is cut from the
sheet's swatch for that material and recoloured to that colour: single
bricks and flagstones cut out along their mortar, single planks cut along
their seams (grain turned to run across the cell), single roof tiles, the
middles of the metal plates and the cloths. Where the sheet has no swatch
(plaster, grass, mortar, glass), a cell is grown from the nearest one and
made seamless. Bricks, planks, tiles and flagstones get a few variants.

A face takes the cells of the palette colour nearest its own, picks one by
where its block stands, and shows the whole cell (one brick, one plank,
one tile): along a timber's length the grain, on walls upright, on floors
along the face's longest side. A face bigger than its material's tile
(TILE) is cut into a grid of whole cells, so grass comes in turves and a
long beam in lengths of plank. Thin faces (the chamfers) show the cell's
top rim. The face's corner colours become greys: how much darker the
corner is than that palette colour (shade near the ground, a darker
stone), which the texture is multiplied by.

    python3 tools/courtyard/skin.py    # writes tools/courtyard/atlas.png (needs OpenCV)
"""

from __future__ import annotations

from pathlib import Path

import numpy as np

from props import PAL
from kit import rgb

HERE = Path(__file__).resolve().parent
SHEET = HERE / "reference" / "textures.webp"
ATLAS = HERE / "atlas.png"

CELL, GRID = 128, 8
SIZE = CELL * GRID
PAD = 6  # pixels kept clear round each cell's edge, against bleeding
RIM = 5  # the band at a cell's top that thin faces show

# (palette colour, variants), in atlas order: like next to like, so what
# bleeds between cells at a distance is alike
CELLS: list[tuple[str, int]] = [
    ("stone", 3), ("stone_lt", 3), ("stone_dk", 3), ("stone_pk", 1), ("brick_dk", 1), ("mortar", 1),
    ("flag", 3), ("flag_lt", 2), ("flag_dk", 1), ("grout", 1), ("grass", 2), ("soil", 1), ("leaf", 1),
    ("leaf_dk", 1),
    ("wood", 3), ("wood_lt", 2), ("wood_dk", 2), ("wood_dd", 1), ("endgrain", 1), ("plank", 2), ("rope", 1),
    ("sack", 1),
    ("roof", 3), ("roof_lt", 1), ("roof_dk", 1), ("plaster", 2), ("plaster_dk", 1),
    ("iron", 1), ("iron_dk", 1), ("iron_lt", 1), ("steel", 1), ("silver", 1), ("gold", 1),
    ("red", 1), ("red_dk", 1), ("cream", 1), ("blue", 1), ("window", 1), ("window_hi", 1),
    ("coal", 1), ("hearth", 1), ("jar_blue", 1), ("jar_green", 1), ("jar_red", 1), ("jar_brown", 1),
    ("white", 1),
]
assert sum(n for _, n in CELLS) <= GRID * GRID

# palette colours that wear another's cells; glowing ones wear plain white
ALIAS = {"glass": "white", "fire": "white", "fire_hi": "white", "ember": "white", "hearth_glow": "white",
         "cork": "endgrain"}
# timber: the grain runs along the face's longest side
GRAIN = {"wood", "wood_lt", "wood_dk", "wood_dd", "endgrain", "plank", "rope"}
# how big one cell is on a face, (across, up) in studs: a bigger face is cut
# into a grid of whole cells (grass in turves, a long beam in lengths of
# plank); unlisted materials (metal, cloth, glass) stretch one cell
TILE: dict[str, tuple[float, float]] = {
    **dict.fromkeys(("stone", "stone_lt", "stone_dk", "stone_pk", "brick_dk"), (3.0, 2.0)),
    **dict.fromkeys(("flag", "flag_lt", "flag_dk"), (3.5, 3.5)),
    **dict.fromkeys(("mortar", "grout", "endgrain"), (2.0, 2.0)),
    **dict.fromkeys(("grass", "soil", "leaf", "leaf_dk", "plaster", "plaster_dk"), (4.0, 4.0)),
    **dict.fromkeys(("wood", "wood_lt", "wood_dk", "wood_dd", "plank"), (5.0, 1.6)),
    **dict.fromkeys(("roof", "roof_lt", "roof_dk"), (3.0, 3.0)),
}

COLOURS = dict(PAL)
COLOURS["grass"] = rgb("#7e9a62")
NAMES = list(COLOURS)
VALUES = np.array([COLOURS[k] for k in NAMES])
LUMA = np.array([0.3, 0.59, 0.11])

START: dict[str, int] = {}
COUNT: dict[str, int] = {}
_k = 0
for _name, _n in CELLS:
    START[_name], COUNT[_name] = _k, _n
    _k += _n


def cell_origin(index: int) -> tuple[int, int]:
    return (index % GRID) * CELL, (index // GRID) * CELL


def family(col) -> tuple[str, np.ndarray]:
    """The palette colour nearest `col`: the cells it wears and its value."""
    i = int(np.argmin(((VALUES - np.asarray(col, float)) ** 2).sum(1)))
    return ALIAS.get(NAMES[i], NAMES[i]), VALUES[i]


def _unit(v: np.ndarray) -> np.ndarray:
    n = np.linalg.norm(v)
    return v / n if n > 1e-12 else v


def _clip(poly: np.ndarray, i: int, lo: float, hi: float) -> np.ndarray:
    """The part of a convex polygon (rows of attributes, interpolated
    along its edges) where column i lies within [lo, hi]."""
    for sign, edge in ((1.0, lo), (-1.0, hi)):
        if not np.isfinite(edge) or len(poly) < 3:
            continue
        out = []
        for j in range(len(poly)):
            p, q = poly[j], poly[(j + 1) % len(poly)]
            dp, dq = sign * (p[i] - edge), sign * (q[i] - edge)
            if dp >= 0:
                out.append(p)
            if (dp >= 0) != (dq >= 0):
                out.append(p + dp / (dp - dq) * (q - p))
        poly = np.array(out).reshape(-1, poly.shape[1])
    if len(poly):  # drop repeated corners (a corner on a cut)
        keep = np.linalg.norm(poly - np.roll(poly, 1, axis=0), axis=1) > 1e-7
        poly = poly[keep]
    return poly


def dress(w: np.ndarray, cols: np.ndarray, seed: int) -> list[tuple[np.ndarray, np.ndarray, np.ndarray]]:
    """How a flat convex polygon with world corners `w` (k, 3) and corner
    colours `cols` wears the atlas: its pieces, each (corners, UVs in
    OpenGL's convention with v up, grey corner colours). A face bigger
    than its material's tile is cut into a grid of whole cells."""
    name, base = family(cols.mean(0))
    x0, y0 = cell_origin(START[name] + seed % COUNT[name])
    if name == "white":
        uv = np.tile([(x0 + CELL / 2) / SIZE, 1 - (y0 + CELL / 2) / SIZE], (len(w), 1))
        return [(w, uv, cols)]
    # the face's own axes: e1 across the cell, e2 up it
    n = np.zeros(3)
    for i in range(len(w)):
        n += np.cross(w[i], w[(i + 1) % len(w)])
    n = _unit(n)
    edges = np.roll(w, -1, axis=0) - w
    longest = _unit(edges[int(np.argmax(np.linalg.norm(edges, axis=1)))])
    if name in GRAIN or abs(n[1]) > 0.9:
        e1 = longest
        e2 = _unit(np.cross(n, e1))
    else:
        e2 = _unit(np.array([0.0, 1.0, 0.0]) - n * n[1])
        e1 = _unit(np.cross(e2, n))
    a, b = w @ e1, w @ e2
    grey = np.clip((cols @ LUMA) / max(float(base @ LUMA), 1e-6), 0.2, 1.0)
    rows = np.column_stack([a, b, w, grey])
    a0, b0, ea, eb = a.min(), b.min(), np.ptp(a), np.ptp(b)
    inner = CELL - 2 * PAD
    chamfer = min(ea, eb) < 0.16
    t1, t2 = TILE.get(name, (np.inf, np.inf))
    n1 = 1 if chamfer else max(1, round(ea / t1))
    n2 = 1 if chamfer else max(1, round(eb / t2))
    da, db = max(ea, 1e-9) / n1, max(eb, 1e-9) / n2
    out = []
    for i in range(n1):
        strip = _clip(rows, 0, a0 + i * da if i else -np.inf, a0 + (i + 1) * da if i < n1 - 1 else np.inf)
        for j in range(n2):
            piece = _clip(strip, 1, b0 + j * db if j else -np.inf, b0 + (j + 1) * db if j < n2 - 1 else np.inf)
            if len(piece) < 3:
                continue
            cx, cy = cell_origin(START[name] + (seed + 7 * i + 13 * j) % COUNT[name])
            an = np.clip((piece[:, 0] - a0) / da - i, 0, 1) if ea > 1e-9 else np.full(len(piece), 0.5)
            bn = np.clip((piece[:, 1] - b0) / db - j, 0, 1) if eb > 1e-9 else np.full(len(piece), 0.5)
            px = cx + PAD + an * inner
            py = cy + PAD + (1 - bn) * (RIM if chamfer else inner)  # a chamfer shows the cell's rim
            g = piece[:, 5]
            out.append((piece[:, 2:5], np.column_stack([px / SIZE, 1 - py / SIZE]),
                        np.repeat(g[:, None], 3, axis=1)))
    return out


# ======================================================================
# Building the atlas (OpenCV)


def build_atlas() -> np.ndarray:
    import cv2

    sheet = cv2.imread(str(SHEET), cv2.IMREAD_COLOR)
    if sheet is None:
        raise SystemExit(f"can't read {SHEET}")
    sheet = sheet[:, :, ::-1].astype(np.float64) / 255

    def crop(x0: int, y0: int, x1: int, y1: int) -> np.ndarray:
        return sheet[y0:y1, x0:x1].copy()

    def bricks(x0: int, y0: int, x1: int, y1: int, keep: int = 4) -> list[np.ndarray]:
        """Single stones of a swatch, cut out along their darker mortar:
        whole ones first (not cut by the swatch's edge), biggest first."""
        c = crop(x0, y0, x1, y1)
        lum = cv2.GaussianBlur((c @ LUMA * 255).astype(np.uint8), (3, 3), 0)
        _, mask = cv2.threshold(lum, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
        mask = cv2.erode(mask, np.ones((3, 3), np.uint8), iterations=2)
        n, _, stats, _ = cv2.connectedComponentsWithStats(mask)
        found = []
        for i in range(1, n):
            x, y, w, h, area = stats[i]
            if w < 22 or h < 18 or area < 0.45 * w * h:
                continue
            whole = x > 2 and y > 2 and x + w < c.shape[1] - 2 and y + h < c.shape[0] - 2
            found.append((not whole, -area, c[max(y - 3, 0):y + h + 3, max(x - 3, 0):x + w + 3]))
        found.sort(key=lambda f: (f[0], f[1]))
        return [f[2] for f in found[:keep]]

    def planks(x0: int, y0: int, x1: int, y1: int, across: str, keep: int = 3) -> list[np.ndarray]:
        """Single planks between the swatch's darker seams, the grain
        turned to run across the cell."""
        c = crop(x0, y0, x1, y1)
        if across == "x":  # vertical planks: turn them
            c = np.ascontiguousarray(np.rot90(c))
        prof = cv2.GaussianBlur((c @ LUMA).mean(1).reshape(-1, 1), (1, 5), 0).ravel()
        seams = [i for i in range(2, len(prof) - 2)
                 if prof[i] == prof[i - 2:i + 3].min() and prof[i] < np.median(prof) - 0.04]
        cuts = [0] + seams + [len(prof)]
        out = []
        for a, b in zip(cuts, cuts[1:]):
            if b - a >= 16:
                out.append((-(b - a), c[a:b]))
        out.sort(key=lambda o: o[0])
        return [o[1] for o in out[:keep]]

    def seamless(img: np.ndarray) -> np.ndarray:
        h, w = img.shape[:2]
        shifted = np.roll(img, (h // 2, w // 2), axis=(0, 1))
        y, x = np.mgrid[0:h, 0:w]
        m = np.minimum(np.minimum(x, w - 1 - x), np.minimum(y, h - 1 - y)) / (min(h, w) / 2)
        m = np.clip(m * 2.2, 0, 1)[..., None]
        return img * m + shifted * (1 - m)

    def grown(img: np.ndarray, blur: float = 0.0, noise: float = 0.0, seed: int = 0) -> np.ndarray:
        img = cv2.resize(img, (CELL, CELL), interpolation=cv2.INTER_CUBIC)
        if blur:
            img = cv2.GaussianBlur(img, (0, 0), blur)
        if noise:
            rng = np.random.default_rng(seed)
            grain = cv2.GaussianBlur(rng.normal(0, 1, (CELL, CELL)), (0, 0), 1.6)
            img = img * (1 + noise * grain / grain.std())[..., None]
        return seamless(img)

    def filled(img: np.ndarray, dark: float = 0.3) -> np.ndarray:
        """A decal's own colour carried over the dark sheet showing
        through its gaps, then mirrored four ways into a seamless patch."""
        u8 = (img * 255).astype(np.uint8)
        gaps = ((img @ LUMA) < dark).astype(np.uint8) * 255
        img = cv2.inpaint(u8, cv2.dilate(gaps, np.ones((3, 3), np.uint8)), 5, cv2.INPAINT_TELEA) / 255
        return np.vstack([np.hstack([img, img[:, ::-1]]), np.hstack([img[::-1], img[::-1, ::-1]])])

    def smooth(img: np.ndarray) -> np.ndarray:
        """A plate's middle softened, for glass and painted jars."""
        return grown(img, blur=3.0)

    stone = bricks(560, 52, 700, 220)
    stone_lt = bricks(840, 52, 1020, 220)
    small = bricks(633, 290, 770, 460, keep=6)
    wall_lt = bricks(776, 290, 918, 460)
    flag_moss = bricks(18, 290, 160, 460)
    flag_lt = bricks(166, 290, 303, 460)
    mortar = grown(crop(565, 106, 698, 116), blur=1.0, noise=0.08, seed=1)
    tiles = [crop(*b) for b in ((1142, 336, 1197, 384), (1198, 336, 1253, 384), (1170, 381, 1226, 427),
                                (1186, 290, 1234, 337))]
    wood = planks(18, 52, 160, 220, "y")
    wood_dk = planks(167, 52, 298, 220, "x")
    wood_lt = planks(441, 52, 534, 220, "x")
    floor = planks(308, 290, 450, 460, "y")
    moss = filled(crop(765, 830, 825, 895))
    cloth = crop(1150, 825, 1208, 905)
    red = crop(1248, 825, 1306, 900)
    plate_dk = crop(1072, 82, 1142, 192)
    plate_dd = crop(1196, 82, 1266, 192)
    steel = crop(1426, 82, 1502, 192)
    gold = crop(1312, 82, 1382, 192)
    rubble = crop(850, 820, 955, 950)
    dirt = filled(crop(640, 830, 712, 905))
    blue = crop(1290, 344, 1340, 378)

    sources: dict[str, list[np.ndarray]] = {
        "stone": stone, "stone_lt": stone_lt, "stone_dk": small[:3], "stone_pk": wall_lt[:1],
        "brick_dk": small[3:4] or small[:1], "mortar": [mortar],
        "flag": flag_moss, "flag_lt": flag_lt, "flag_dk": flag_moss[2:3] or flag_moss[:1],
        "grout": [grown(crop(20, 376, 158, 382), blur=1.2, noise=0.1, seed=2)],
        "grass": [grown(moss, blur=1.0, noise=0.12, seed=3), grown(moss[::-1, ::-1], blur=1.0, noise=0.12, seed=4)],
        "soil": [grown(dirt, blur=0.8)], "leaf": [grown(moss)], "leaf_dk": [grown(moss[:, ::-1])],
        "wood": wood, "wood_lt": wood_lt, "wood_dk": wood_dk, "wood_dd": floor[:1], "endgrain": wood_lt[1:2],
        "plank": floor[1:3] or floor, "rope": [grown(cloth, blur=0.6, noise=0.2, seed=5)],
        "sack": [grown(cloth, blur=0.6, noise=0.15, seed=6)],
        "roof": tiles[:3], "roof_lt": tiles[3:4], "roof_dk": tiles[1:2],
        "plaster": [grown(wall_lt[1], blur=5.0, noise=0.05, seed=7), grown(wall_lt[2], blur=5.0, noise=0.05, seed=8)],
        "plaster_dk": [grown(wall_lt[3], blur=5.0, noise=0.05, seed=9)],
        "iron": [plate_dk], "iron_dk": [plate_dd], "iron_lt": [steel], "steel": [steel], "silver": [steel],
        "gold": [gold], "red": [red], "red_dk": [red], "cream": [cloth], "blue": [blue],
        "window": [smooth(plate_dd)], "window_hi": [smooth(steel)],
        "coal": [grown(rubble)], "hearth": small[:1],
        "jar_blue": [smooth(steel)], "jar_green": [smooth(steel)], "jar_red": [smooth(steel)],
        "jar_brown": [smooth(steel)],
    }
    atlas = np.ones((SIZE, SIZE, 3))
    for name, count in CELLS:
        for v in range(count):
            x0, y0 = cell_origin(START[name] + v)
            if name == "white":
                continue
            pool = sources[name]
            img = cv2.resize(pool[v % len(pool)], (CELL, CELL), interpolation=cv2.INTER_CUBIC)
            # a little crisper after the enlargement
            img = np.clip(img * 1.35 - cv2.GaussianBlur(img, (0, 0), 1.2) * 0.35, 0, 1)
            # recoloured to the palette colour, keeping its painted light and dark
            target = COLOURS[name]
            img = np.clip(img * (target / img.reshape(-1, 3).mean(0)), 0, 1)
            atlas[y0:y0 + CELL, x0:x0 + CELL] = img
    return atlas


def main() -> None:
    import cv2

    atlas = build_atlas()
    cv2.imwrite(str(ATLAS), (atlas[:, :, ::-1] * 255 + 0.5).astype(np.uint8))
    print(f"wrote {ATLAS.relative_to(HERE.parents[1])} ({SIZE}x{SIZE}, {sum(n for _, n in CELLS)} cells)")


if __name__ == "__main__":
    main()
