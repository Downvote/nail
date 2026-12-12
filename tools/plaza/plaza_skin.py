#!/usr/bin/env python3
"""The plaza's textures: one atlas cut from the user's two asset sheets
(reference/sheet1.webp, reference/sheet2.webp), and the rule that dresses
every face with it.

Each tiling swatch of the sheets (cobbles, slabs, stone blocks, mossy
bricks, planks, roof tiles, grass, soil, leaves, metal) becomes one cell,
whole: trimmed of its rounded corners, organic ones (grass, soil, leaves,
blossom) made seamless, and padded round with its own opposite edges so
the cells tile without a seam line and don't bleed into each other. The
swatches the plaza shows most (cobbles, slabs, the stone and brick walls,
roof tiles, grass, planks) get cells twice as big. The sheets' props give
the rest: the red banner with its white crossed hammers, a plain red and a
cream cloth, a sack, a coal pile, white and pink flower clumps, blossom,
bark; gold, end grain and plain iron are painted here; a white cell
carries flat colours.

A face's colour says what it wears (LOOKS: a key colour per look, which
names a material and how dark to show it). Faces built in another colour
(flowers, glass) wear the white cell in that colour. Floors take their
cells on the world's X and Z, walls and roofs upright, timber along its
longest side; in "world" mode (the environment) the cells lie on a grid
anchored to the world, so neighbouring faces continue each other, in
"fit" mode (props) each face shows whole cells. A banner shows its cloth
whole across all its pieces (`decal`). Thin faces (chamfers) show a cell's
top rim. The corners' greys (the face's colour against its look's key)
multiply the texture.

    python3 tools/plaza/plaza_skin.py      # writes tools/plaza/atlas.png (needs OpenCV)
"""

from __future__ import annotations

import contextlib
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
SHEETS = {1: HERE / "reference" / "sheet1.webp", 2: HERE / "reference" / "sheet2.webp"}
ATLAS = HERE / "atlas.png"

CELL, SIZE = 128, 1024  # a small cell; the atlas
BIG = 2 * CELL
PAD = {CELL: 6, BIG: 10}  # each cell's border, filled with its own opposite edges
RIM = 0.06  # the share of a cell's height a chamfer shows, from its top
EDGE = 0.32  # kit.EDGE: how much lighter the kit draws chamfers

# (material, big cell), in atlas order: the big ones first
CELLS: list[tuple[str, bool]] = [
    ("cobble", True), ("slab", True), ("wall", True), ("mossbrick", True), ("roof", True), ("grass", True),
    ("planks", True),
    ("block", False), ("moss", False), ("brick", False), ("redbrick", False), ("timber", False),
    ("boards", False), ("deck", False), ("metal", False), ("iron", False), ("tread", False), ("rust", False),
    ("meadow", False), ("soil", False), ("dirt", False), ("leaves", False), ("blossom", False),
    ("bark", False), ("banner", False), ("red", False), ("cream", False), ("gold", False),
    ("endgrain", False), ("coal", False), ("sack", False), ("flowers", False), ("pinkflowers", False),
    ("white", False),
]

# how big one cell is on a face, (across, up) in studs; inf: the face's
# whole extent that way. Timber (GRAIN) runs along the face's longest side.
TILE: dict[str, tuple[float, float]] = {
    "cobble": (6.0, 6.0), "slab": (7.0, 7.0), "wall": (7.0, 7.0), "mossbrick": (9.0, 9.0), "roof": (4.5, 4.0),
    "grass": (9.0, 9.0), "planks": (6.0, 6.0), "block": (6.0, 6.0), "moss": (8.0, 8.0), "brick": (5.0, 5.0),
    "redbrick": (5.0, 5.0), "timber": (5.0, np.inf), "boards": (5.0, 5.0), "deck": (6.0, 6.0),
    "metal": (3.0, 3.0), "iron": (2.0, 2.0), "tread": (3.0, 3.0), "rust": (3.0, 3.0), "meadow": (8.0, 8.0),
    "soil": (5.0, 5.0), "dirt": (6.0, 6.0), "leaves": (3.0, 3.0), "blossom": (3.0, 3.0),
    "bark": (2.0, 3.0), "red": (3.0, 3.0), "cream": (3.0, 3.0), "gold": (4.0, 4.0), "endgrain": (np.inf, np.inf),
    "coal": (2.0, 2.0), "sack": (np.inf, np.inf), "flowers": (3.0, 3.0), "pinkflowers": (3.0, 3.0),
}
GRAIN = {"timber", "bark"}
DECALS = {"banner"}

# Each material's key colour: a face built in it, or in it darkened (any
# multiple of it, as kit.shade and props.jitter make), wears that material,
# that much darker; a chamfer in it made lighter (kit.EDGE) wears its rim.
# The keys are the cells' own mean colours, so a face in its key shows the
# texture as the sheet paints it. Any other colour wears the white cell in
# that colour.
LOOKS: dict[str, str] = {
    "cobble": "#b1959c", "slab": "#b094a0", "wall": "#a9919f", "mossbrick": "#9f8a94", "roof": "#d8434a",
    "grass": "#93af20", "planks": "#ec7c37", "block": "#b99aab", "moss": "#ad9698", "brick": "#9d596a",
    "redbrick": "#b94e55", "timber": "#e47a40", "boards": "#e06728", "deck": "#d36330", "metal": "#66546e",
    "iron": "#625167", "tread": "#9c8a9a", "rust": "#784646", "meadow": "#95aa2a", "soil": "#b9724e",
    "dirt": "#ba6346", "leaves": "#73941c", "blossom": "#f6b2dc", "bark": "#ac5330", "banner": "#ca4d42",
    "red": "#f2293a", "cream": "#fcc297", "gold": "#ecbd47", "endgrain": "#e0a065", "coal": "#584a62",
    "sack": "#eba264", "flowers": "#abb572", "pinkflowers": "#b08f6a",
}
SAME = 2e-3  # how near in direction a colour must be to a key to wear it

LUMA = np.array([0.3, 0.59, 0.11])


def rgb(hexstr: str) -> np.ndarray:
    h = hexstr.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


NAMES = list(LOOKS)
KEYS = np.array([rgb(LOOKS[k]) for k in NAMES])
DIRS = KEYS / np.linalg.norm(KEYS, axis=1, keepdims=True)


def L(name: str, k: float = 1.0) -> np.ndarray:
    """The colour to build a face in to wear material `name`, k times as
    dark as the sheet paints it (k at most 1)."""
    assert 0 < k <= 1.0, k
    return KEYS[NAMES.index(name)] * k


def _check_keys() -> None:
    d = np.linalg.norm(DIRS[:, None] - DIRS[None], axis=2) + np.eye(len(DIRS)) * 9
    i, j = np.unravel_index(np.argmin(d), d.shape)
    assert d[i, j] > 3 * SAME, f"{NAMES[i]} and {NAMES[j]} have keys too alike"
    assert set(NAMES) | {"white"} == {n for n, _ in CELLS}


_check_keys()

# ---------------------------------------------------------------- the atlas's layout

ORIGIN: dict[str, tuple[int, int, int]] = {}  # material -> (x, y, size) in pixels


def _layout() -> None:
    big = [n for n, b in CELLS if b]
    small = [n for n, b in CELLS if not b]
    slots = [(x * BIG, y * BIG) for y in range(SIZE // BIG) for x in range(SIZE // BIG)]
    for n in big:
        x, y = slots.pop(0)
        ORIGIN[n] = (x, y, BIG)
    subs = [(x + dx * CELL, y + dy * CELL) for x, y in slots for dy in (0, 1) for dx in (0, 1)]
    assert len(small) <= len(subs), "too many cells for the atlas"
    for n in small:
        x, y = subs.pop(0)
        ORIGIN[n] = (x, y, CELL)


_layout()


def white_uv() -> list[float]:
    x, y, s = ORIGIN["white"]
    return [(x + s / 2) / SIZE, 1 - (y + s / 2) / SIZE]


# ---------------------------------------------------------------- dressing faces

MODE = ["world"]  # "world": cells on a grid anchored to the world; "fit": whole cells per face
SCALE = [1.0]  # cells this many times their TILE (cliffs in big blocks)
_DECAL: list[tuple[np.ndarray, float, float] | None] = [None]


@contextlib.contextmanager
def mode(m: str):
    old = MODE[0]
    MODE[0] = m
    try:
        yield
    finally:
        MODE[0] = old


@contextlib.contextmanager
def tiles(k: float):
    """Faces built inside wear cells k times as big."""
    old = SCALE[0]
    SCALE[0] = k
    try:
        yield
    finally:
        SCALE[0] = old


@contextlib.contextmanager
def decal(m: np.ndarray, w: float, h: float):
    """Banner faces built inside show the banner cell once over the w x h
    rectangle centred on frame m (its X across, its Y up)."""
    old = _DECAL[0]
    _DECAL[0] = (np.asarray(m, float), w, h)
    try:
        yield
    finally:
        _DECAL[0] = old


def look_of(col) -> tuple[str | None, bool]:
    """The material a colour wears, and whether it is a chamfer's (the key,
    or a multiple of it, made lighter by kit.EDGE), or (None, False)."""
    col = np.asarray(col, float)
    for lifted, c in ((False, col), (True, (col - EDGE) / (1 - EDGE))):
        n = np.linalg.norm(c)
        if n < 1e-6 or c.min() < -1e-9:
            continue
        d = np.linalg.norm(DIRS - c / n, axis=1)
        i = int(np.argmin(d))
        if d[i] < SAME:
            return NAMES[i], lifted
    return None, False


def _unit(v: np.ndarray) -> np.ndarray:
    n = np.linalg.norm(v)
    return v / n if n > 1e-12 else v


def _clip(poly: np.ndarray, i: int, lo: float, hi: float) -> np.ndarray:
    """The part of a convex polygon (rows of attributes, interpolated along
    its edges) where column i lies within [lo, hi]."""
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
    if len(poly):
        keep = np.linalg.norm(poly - np.roll(poly, 1, axis=0), axis=1) > 1e-7
        poly = poly[keep]
    return poly


def _cuts(lo: float, hi: float, t: float, world: bool) -> list[tuple[float, float, float, float]]:
    """[lo, hi] cut into cells t long: (from, to, cell start, cell length).
    World: on the grid of multiples of t; fit: whole cells, as many as fit
    best; t infinite: one cell over all of it."""
    ext = hi - lo
    if not np.isfinite(t) or ext < 1e-9:
        return [(lo, hi, lo, max(ext, 1e-9))]
    if not world:
        n = max(1, round(ext / t))
        d = ext / n
        return [(lo + k * d, lo + (k + 1) * d, lo + k * d, d) for k in range(n)]
    k0, k1 = int(np.floor(lo / t + 1e-6)), int(np.ceil(hi / t - 1e-6))
    return [(max(lo, k * t), min(hi, (k + 1) * t), k * t, t) for k in range(k0, max(k1, k0 + 1))]


def dress(w: np.ndarray, cols: np.ndarray, seed: int) -> list[tuple[np.ndarray, np.ndarray, np.ndarray]]:
    """How a flat convex polygon with world corners `w` (k, 3) and corner
    colours `cols` wears the atlas: its pieces, each (corners, UVs with v
    up, corner colours)."""
    mat, lifted = look_of(cols[0])
    if mat is None:
        uv = np.tile(white_uv(), (len(w), 1))
        return [(w, uv, cols)]
    # each corner's grey: how much darker than the key it was built (a
    # chamfer's lightening undone first)
    base = (cols - EDGE) / (1 - EDGE) if lifted else cols
    kc = KEYS[NAMES.index(mat)]
    grey = np.clip((np.clip(base, 0, 1) @ LUMA) / float(kc @ LUMA), 0.12, 1.0)
    cx, cy, cs = ORIGIN[mat]
    pad = PAD[cs]
    inner = cs - 2 * pad
    n = np.zeros(3)
    for i in range(len(w)):
        n += np.cross(w[i], w[(i + 1) % len(w)])
    n = _unit(n)
    level = abs(n[1]) > 0.9
    if mat in DECALS and _DECAL[0] is not None:
        m, dw, dh = _DECAL[0]
        rel = w - m[:3, 3]
        an = np.clip(rel @ m[:3, 0] / dw + 0.5, 0, 1)
        bn = np.clip(rel @ m[:3, 1] / dh + 0.5, 0, 1)
        px, py = cx + pad + an * inner, cy + pad + (1 - bn) * inner
        g = np.repeat(grey[:, None], 3, axis=1)
        return [(w, np.column_stack([px / SIZE, 1 - py / SIZE]), g)]
    edges = np.roll(w, -1, axis=0) - w
    longest = _unit(edges[int(np.argmax(np.linalg.norm(edges, axis=1)))])
    if mat in GRAIN:
        e1 = longest
        e2 = _unit(np.cross(n, e1))
    elif level:
        e1, e2 = np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, -1.0 if n[1] > 0 else 1.0])
    else:
        e2 = _unit(np.array([0.0, 1.0, 0.0]) - n * n[1])
        e1 = _unit(np.cross(e2, n))
    a, b = w @ e1, w @ e2
    rows = np.column_stack([a, b, w, grey])
    ea, eb = np.ptp(a), np.ptp(b)
    chamfer = min(ea, eb) < 0.16
    world = MODE[0] == "world"
    t1, t2 = TILE.get(mat, (np.inf, np.inf))
    k = SCALE[0]
    t1, t2 = t1 * k, t2 * k
    if chamfer:
        # a chamfer shows the cell's top rim, along its length
        if ea >= eb:
            t2 = np.inf
        else:
            t1 = np.inf
    out = []
    for a0, a1, ca, la in _cuts(a.min(), a.max(), t1, world):
        strip = _clip(rows, 0, a0 if a0 > a.min() + 1e-9 else -np.inf, a1 if a1 < a.max() - 1e-9 else np.inf)
        for b0, b1, cb, lb in _cuts(b.min(), b.max(), t2, world):
            piece = _clip(strip, 1, b0 if b0 > b.min() + 1e-9 else -np.inf, b1 if b1 < b.max() - 1e-9 else np.inf)
            if len(piece) < 3:
                continue
            an = np.clip((piece[:, 0] - ca) / la, 0, 1)
            bn = np.clip((piece[:, 1] - cb) / lb, 0, 1)
            if chamfer:
                # the rim along the chamfer's length, whichever way that runs
                along, across = (an, bn) if ea >= eb else (bn, an)
                px = cx + pad + along * inner
                py = cy + pad + (1 - across) * RIM * inner
            else:
                px = cx + pad + an * inner
                py = cy + pad + (1 - bn) * inner
            g = piece[:, 5]
            out.append((piece[:, 2:5], np.column_stack([px / SIZE, 1 - py / SIZE]),
                        np.repeat(g[:, None], 3, axis=1)))
    return out


# ---------------------------------------------------------------- building the atlas (OpenCV)


def build_atlas() -> np.ndarray:
    import cv2

    sheets = {}
    for k, path in SHEETS.items():
        img = cv2.imread(str(path), cv2.IMREAD_COLOR)
        if img is None:
            raise SystemExit(f"can't read {path}")
        sheets[k] = img[:, :, ::-1].astype(np.float64) / 255

    def crop(s: int, box: tuple[int, int, int, int], inset: int = 0) -> np.ndarray:
        x0, y0, x1, y1 = box
        return sheets[s][y0 + inset:y1 - inset, x0 + inset:x1 - inset].copy()

    def mend(img: np.ndarray, dark: float = 0.24) -> np.ndarray:
        """The sheet's dark background showing at a swatch's rounded
        corners, painted over from round about."""
        u8 = (img * 255).astype(np.uint8)
        gaps = ((img @ LUMA) < dark).astype(np.uint8)
        h, w = gaps.shape
        corner = np.zeros_like(gaps)
        r = max(6, min(h, w) // 9)
        for ys in (slice(0, r), slice(h - r, h)):
            for xs in (slice(0, r), slice(w - r, w)):
                corner[ys, xs] = 1
        gaps = cv2.dilate(gaps * corner * 255, np.ones((3, 3), np.uint8))
        return cv2.inpaint(u8, gaps, 4, cv2.INPAINT_TELEA) / 255

    def seamless(img: np.ndarray, share: float = 0.22) -> np.ndarray:
        """Tiling without a seam: a band at its far edges crossfaded over its
        near edges, each way, so it repeats every (1 - share) of itself."""
        for axis in (1, 0):
            n = img.shape[axis]
            o = max(2, int(n * share))
            keep = n - o
            t = np.linspace(0, 1, o)
            t = t[None, :, None] if axis == 1 else t[:, None, None]
            body = np.take(img, np.arange(keep), axis=axis).copy()
            far = np.take(img, np.arange(keep, n), axis=axis)
            near = np.take(body, np.arange(o), axis=axis)
            blend = far * (1 - t) + near * t
            if axis == 1:
                body[:, :o] = blend
            else:
                body[:o] = blend
            img = body
        return img

    def trim(img: np.ndarray, most: int = 14) -> np.ndarray:
        """A swatch's darker outer rows and columns (its bevelled rim) cut off."""
        lum = img @ LUMA
        med = np.median(lum)
        y0, y1, x0, x1 = 0, lum.shape[0], 0, lum.shape[1]
        def off(v: float) -> bool:
            return abs(v / med - 1) > 0.08

        while y0 < most and off(lum[y0, x0:x1].mean()):
            y0 += 1
        while lum.shape[0] - y1 < most and off(lum[y1 - 1, x0:x1].mean()):
            y1 -= 1
        while x0 < most and off(lum[y0:y1, x0].mean()):
            x0 += 1
        while lum.shape[1] - x1 < most and off(lum[y0:y1, x1 - 1].mean()):
            x1 -= 1
        return img[y0:y1, x0:x1]

    def bbox(s: int, box: tuple[int, int, int, int], test) -> tuple[int, int, int, int]:
        """The bounds of the pixels within box that pass `test`."""
        c = crop(s, box)
        ys, xs = np.nonzero(test(c))
        x0, y0 = box[0], box[1]
        return x0 + xs.min(), y0 + ys.min(), x0 + xs.max() + 1, y0 + ys.max() + 1

    def red_cloth(c: np.ndarray) -> np.ndarray:
        return (c[..., 0] > 0.55) & (c[..., 0] > c[..., 2] * 1.6)

    def noise(shape, sigma: float, seed: int) -> np.ndarray:
        g = cv2.GaussianBlur(np.random.default_rng(seed).normal(0, 1, shape), (0, 0), sigma)
        return g / g.std()

    # the tiling swatches: (sheet, box), trimmed, mended; organic ones made seamless
    swatch = {
        "cobble": (2, (19, 16, 154, 140)), "slab": (2, (306, 16, 432, 140)), "moss": (2, (444, 15, 567, 141)),
        "grass": (2, (579, 15, 696, 141)), "dirt": (2, (701, 15, 806, 141)), "deck": (2, (817, 15, 939, 141)),
        "tread": (2, (948, 15, 1067, 136)),
        "block": (1, (651, 10, 821, 164)), "mossbrick": (1, (832, 8, 990, 165)), "planks": (1, (1000, 8, 1147, 164)),
        "boards": (1, (1158, 9, 1309, 166)), "redbrick": (1, (1319, 10, 1437, 165)),
        "metal": (1, (1443, 11, 1559, 160)), "rust": (1, (1552, 12, 1663, 167)), "wall": (1, (1004, 177, 1129, 296)),
        "meadow": (1, (1140, 175, 1277, 297)), "soil": (1, (1287, 176, 1400, 295)), "leaves": (1, (1408, 174, 1518, 298)),
        "roof": (1, (1525, 174, 1664, 297)),
    }
    organic = {"grass", "dirt", "meadow", "soil", "leaves"}
    src: dict[str, np.ndarray] = {}
    for name, (s, box) in swatch.items():
        img = mend(crop(s, box, inset=4 if name not in organic else 7))
        src[name] = seamless(img) if name in organic else trim(img)
    # the brick wall module of sheet 2, its bricks only
    src["brick"] = trim(mend(crop(2, (238, 180, 366, 308), inset=4)))
    # one plank of the horizontal planks, its grain along the cell
    planks = crop(1, (1000, 8, 1147, 164), inset=3)
    prof = (planks @ LUMA).mean(1)
    h = len(prof)
    seams = [i for i in range(3, h - 3) if prof[i] == prof[i - 3:i + 4].min() and prof[i] < np.median(prof) - 0.05]
    cuts = [0] + seams + [h]
    a, b = max(zip(cuts, cuts[1:]), key=lambda ab: ab[1] - ab[0])
    src["timber"] = planks[a + 1:b - 1]
    # plain iron: the middle of the metal plate, between its rivets
    src["iron"] = seamless(crop(1, (1468, 40, 1534, 132)))
    # the red banner with its crossed hammers, whole; a plain red cloth; the cream one
    x0, _, x1, y1 = bbox(1, (1292, 600, 1386, 760), red_cloth)
    src["banner"] = crop(1, (x0, 588, x1, y1))
    src["red"] = seamless(crop(1, (1424, 628, 1462, 692)))
    src["cream"] = seamless(crop(2, (652, 668, 684, 728)))
    # sacking, coal, flower clumps, blossom, bark
    src["sack"] = seamless(crop(2, (1270, 588, 1318, 624)))
    src["coal"] = seamless(cv2.resize(crop(1, (1425, 485, 1485, 535)), (110, 110)))
    src["flowers"] = seamless(crop(1, (215, 845, 300, 905)))
    src["pinkflowers"] = seamless(crop(1, (350, 845, 420, 905)))
    src["blossom"] = seamless(crop(2, (1385, 800, 1470, 860)))
    src["bark"] = seamless(cv2.resize(crop(2, (1242, 915, 1260, 958)), (48, 96)))
    # gold: warm, with soft painted light; end grain: rings; white
    n = noise((96, 96), 6.0, 1)
    y = np.linspace(0, 1, 96)[:, None, None]
    gold = np.array([1.0, 0.80, 0.30]) * (0.86 + 0.14 * (1 - y)) * (1 + 0.04 * n[..., None])
    src["gold"] = seamless(np.clip(gold, 0, 1))
    yy, xx = np.mgrid[0:96, 0:96] / 96 - 0.5
    rr = np.hypot(xx, yy * 1.08) + 0.012 * noise((96, 96), 4.0, 2)
    ring = 0.5 + 0.5 * np.cos(rr * 2 * np.pi * 7)
    end = np.array([0.95, 0.70, 0.45]) * (0.9 + 0.1 * ring[..., None])
    end = np.where((np.maximum(abs(xx), abs(yy)) > 0.44)[..., None], np.array([0.78, 0.48, 0.28]), end)
    src["endgrain"] = np.clip(end, 0, 1)
    src["white"] = np.ones((8, 8, 3))
    # the stone a little paler and greyer than the sheets paint it lit,
    # as the plaza picture shows it in daylight
    for name in ("cobble", "slab", "wall", "mossbrick", "block", "moss", "tread"):
        img = src[name]
        lum = (img @ LUMA)[..., None]
        src[name] = np.clip((lum + (img - lum) * 0.7) * 0.88 + 0.12, 0, 1)

    atlas = np.ones((SIZE, SIZE, 3))
    for name, _ in CELLS:
        x0, y0, cs = ORIGIN[name]
        pad = PAD[cs]
        inner = cs - 2 * pad
        img = src[name]
        if img.shape[0] > inner * 1.15:
            img = cv2.resize(img, (inner, inner), interpolation=cv2.INTER_AREA)
        else:
            img = cv2.resize(img, (inner, inner), interpolation=cv2.INTER_CUBIC)
            if name != "white":  # a little crisper after the enlargement
                img = img * 1.3 - cv2.GaussianBlur(img, (0, 0), 1.1) * 0.3
        img = np.clip(img, 0, 1)
        atlas[y0:y0 + cs, x0:x0 + cs] = np.pad(img, ((pad, pad), (pad, pad), (0, 0)), mode="wrap")
    return atlas


def main() -> None:
    import cv2

    atlas = build_atlas()
    cv2.imwrite(str(ATLAS), (atlas[:, :, ::-1] * 255 + 0.5).astype(np.uint8))
    print(f"wrote {ATLAS.relative_to(HERE.parents[1])} ({SIZE}x{SIZE}, {len(CELLS)} cells)")
    for name, _ in CELLS:
        x0, y0, cs = ORIGIN[name]
        pad = PAD[cs]
        mean = atlas[y0 + pad:y0 + cs - pad, x0 + pad:x0 + cs - pad].reshape(-1, 3).mean(0)
        print(f"  {name:12s} mean #{''.join(f'{int(v * 255 + 0.5):02x}' for v in mean)}")


if __name__ == "__main__":
    main()
