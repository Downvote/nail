"""Each material's maps for its cube (tools/slabs/cube.py), from its painted
slab (request: "Make texture variations for uv maps of these cubes, with
proper edge weathering/detail and centered details").

Every face of a material's cube shows its own square of the slab's top,
painted as the slab is (its colour, normal, roughness, metal and glow
maps, so a cube is the same material as its slab), each square chosen so
the top's details sit in the middle of the face rather than being cut by
its edges: the top's busy parts (contrast at a feature's size, colours
away from the top's own) are scored by how much of them a square holds in
its middle against how much its border cuts, and the top, front and right
faces take the three best squares that don't overlap much. A material
with a feature drawn once (a sigil, a crest, a clock: sheet70.ONCE, or
for a variant its source's) has it in the middle of the front face, and
the other faces keep off it. A seen face still sharing most of its square
with another is turned half round. The three faces nobody sees take the
rest, mirrored.

Then the cube is worn as a handled block would be, by kind: its edges
(the rounded parts, reaching irregularly onto the faces, more at the
corners) lighter in its own colour where rubbed (polished on metal, frosted on
crystal, dusty on stone, bare on wood), a faint darkening just inside the
wear, and the picture's own relief rubbed flatter there. No chips: bits
knocked out of the edges, each with a dark rim, read as black notches under
the edge (removed from the slabs too). The wear is 3D noise over the cube, so they run on unbroken where one face's
square meets the next; on the very line where faces meet, every map goes
to the cube's own worn colour (and a flat normal) so the faces' different
squares join without a step.

    python3 tools/slabs/cubepaint.py --jobs=4 [ids]   # assets/maps/cubes/Cube<Id>_<Map>.png + cubes.json
    python3 tools/slabs/cubepaint.py --review ids     # tools/slabs/out/cube_review.png (rendered cubes)
"""

from __future__ import annotations

import json
import sys
import zlib
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.append(str(HERE.parent))  # tools/removed.py
import block  # noqa: E402
import cube  # noqa: E402
from removed import REMOVED  # noqa: E402

ROOT = HERE.parents[1]
SLABS = ROOT / "assets" / "maps" / "slabs"
OUT = ROOT / "assets" / "maps" / "cubes"
LEDGER = OUT / "cubes.json"
KINDS = ("stone", "wood", "metal", "crystal")

SQUARE = 0.94  # a seen face's square, as a share of the top's depth (room to centre it up and down)
HIDDEN_SQUARE = 0.8
MIDDLE = 0.2  # the middle a face's detail is wanted in, as a share of its square (Gaussian sigma)
BORDER = 0.1  # the border band a square should not cut details with, as a share of it
CUT_WEIGHT = 0.7  # how much cutting details at the border counts against a square
OVERLAP = 1.6  # how much two faces showing the same part of the top counts against them
FOCUS_CLEAR = 0.55  # how far (in sides) other faces' centres stay from a feature drawn once: its middle shows once
TWIN = 0.5  # (in sides) two seen faces' squares nearer than this: the later one is turned half round
FEATURE_AVOID = 2.0  # how much showing the box of the feature drawn once counts against another face
# where a feature drawn once is on its top (fractions: x right, y down),
# for those whose box (drawn wide, to keep it out of the quilt) is not
# centred on it: amber's insect, the sigil, the comet, the eye, the sun,
# the sphinx, the star and the clock
FOCUS_AT = {"amber": (0.55, 0.45), "arcanestone": (0.6, 0.5), "cometore": (0.45, 0.58),
            "oraclestone": (0.57, 0.52), "solsticestone": (0.48, 0.42), "sphinxstone": (0.53, 0.5),
            "starstone": (0.55, 0.42), "timewornrelic": (0.64, 0.6)}
SEAM = 0.025  # studs: the band either side of the line where faces meet that goes to the cube's own colour

# by kind: how far the wear reaches (studs, before noise), how much lighter
# worn parts get (in their own colour), their roughness and metal change, and how dark
# the band inside the wear goes
WEAR = {
    "stone": dict(reach=0.12, light=0.26, rough=0.10, metal=0.0, grime=0.16),
    "wood": dict(reach=0.1, light=0.2, rough=-0.08, metal=0.0, grime=0.18),
    "metal": dict(reach=0.1, light=0.28, rough=-0.25, metal=0.3, grime=0.14),
    "crystal": dict(reach=0.1, light=0.24, rough=0.16, metal=0.0, grime=0.1),
}


def stem(mid: str) -> str:
    return mid[0].upper() + mid[1:]


def _top_rect() -> tuple[int, int, int, int]:
    cs, _ = block.build()
    return next(c.rect for c in cs if c.name == "y+")


TOP = _top_rect()  # x, y, w, h: the slab top's chart in its atlas (+x right, +z down)


def _read(path: Path, colour: bool) -> np.ndarray:
    im = Image.open(path).convert("RGB" if colour else "L")
    return np.asarray(im, np.float32) / 255


def slab_top(mid: str) -> dict[str, np.ndarray]:
    """The painted slab's maps, cut to its top. A slab painted from its
    Meshy slab (meshy_looks.py, slabs.json "top") has its top kept apart,
    as Meshy painted it inside its bevel, before the slab's edge wear, at
    its true proportions (its block is narrowed to them, so its top chart
    is stretched along its length)."""
    info = json.loads((SLABS / "slabs.json").read_text())[mid]
    if info.get("top"):
        return {m: _read(path, m in ("Color", "Normal"))
                for m in ("Color", "Normal", "Roughness", "Metalness", "Emissive")
                if (path := SLABS / "tops" / f"Slab{stem(mid)}_{m}.png").exists()}
    x, y, w, h = TOP
    maps = {}
    for m in info["maps"]:
        a = _read(SLABS / f"Slab{stem(mid)}_{m}.png", m in ("Color", "Normal"))
        maps[m] = a[y:y + h, x:x + w].copy()
    return maps


# --------------------------------------------------------------------- squares


def busy(colour: np.ndarray) -> np.ndarray:
    """How much of a detail each texel of the top is (0..1)."""
    lab = cv2.cvtColor(colour, cv2.COLOR_RGB2LAB)
    L = lab[..., 0] / 100
    dog = np.abs(cv2.GaussianBlur(L, (0, 0), 2.5) - cv2.GaussianBlur(L, (0, 0), 12))
    ab = lab[..., 1:]
    away = np.linalg.norm(ab - np.median(ab.reshape(-1, 2), 0), axis=-1) / 40 + np.abs(L - np.median(L)) * 1.2
    # colours the top holds little of: what is drawn once (a crest, a flower) rather than all over
    bins = (np.clip(L * 10, 0, 9).astype(np.int32) * 400 + np.clip((ab[..., 0] + 100) / 10, 0, 19).astype(np.int32) * 20
            + np.clip((ab[..., 1] + 100) / 10, 0, 19).astype(np.int32))
    freq = np.bincount(bins.ravel(), minlength=4000).astype(np.float32) / bins.size
    rare = -np.log(np.maximum(freq[bins], 1e-6))
    rare = np.clip((rare - np.median(rare)) / max(float(np.quantile(rare, 0.98) - np.median(rare)), 1e-4), 0, 1)
    s = cv2.GaussianBlur(dog / max(float(np.quantile(dog, 0.97)), 1e-4), (0, 0), 6) * 0.35 \
        + cv2.GaussianBlur(away / max(float(np.quantile(away, 0.97)), 1e-4), (0, 0), 8) * 0.25 \
        + cv2.GaussianBlur(rare, (0, 0), 10) * 0.4
    s = np.clip(s, 0, 1.5) ** 2
    return s.astype(np.float32)


def scores(s: np.ndarray, side: int) -> np.ndarray:
    """For a square of `side` centred on each texel: the details it holds in
    its middle, less those its border cuts (centres too near the top's
    edges score -inf)."""
    r = np.arange(side) - (side - 1) / 2
    gx, gy = np.meshgrid(r, r)
    middle = np.exp(-(gx**2 + gy**2) / (2 * (MIDDLE * side) ** 2))
    middle /= middle.sum()
    m = np.maximum(np.abs(gx), np.abs(gy))
    ring = (m > side / 2 * (1 - 2 * BORDER)).astype(np.float32)
    ring /= ring.sum()
    sc = cv2.filter2D(s, -1, middle.astype(np.float32), borderType=cv2.BORDER_CONSTANT) \
        - CUT_WEIGHT * cv2.filter2D(s, -1, ring, borderType=cv2.BORDER_CONSTANT)
    h, w = s.shape
    out = np.full_like(sc, -np.inf)
    a = side // 2
    out[a:h - (side - a) + 1, a:w - (side - a) + 1] = sc[a:h - (side - a) + 1, a:w - (side - a) + 1]
    return out


def _box_mask(shape: tuple[int, int], box: tuple[float, float, float, float]) -> np.ndarray:
    """1 inside `box` (texels: x0, y0, x1, y1), 0 outside."""
    h, w = shape
    x0, y0 = int(np.clip(np.floor(box[0]), 0, w - 1)), int(np.clip(np.floor(box[1]), 0, h - 1))
    x1, y1 = int(np.clip(np.ceil(box[2]), x0 + 1, w)), int(np.clip(np.ceil(box[3]), y0 + 1, h))
    m = np.zeros(shape, np.float32)
    m[y0:y1, x0:x1] = 1.0
    return m


def squares(colour: np.ndarray, seed: int, focus: tuple[float, ...] | None = None, centred: bool = False
            ) -> dict[str, tuple[float, float, int, bool, bool]]:
    """Per face: its square's centre (x, y texels of the top), side, and
    whether it is mirrored across (x) and up and down (y). `focus`: where
    the top's one drawn feature is and the box it is in (texels: x, y, x0,
    y0, x1, y1). The front face is centred on it, and the other faces show
    as little of its box as they can. `centred`: every seen face shows the
    top's middle, the right one mirrored across (a Meshy top is one
    picture laid out round its middle: "patterns are centered well on the
    cubes")."""
    h, w = colour.shape[:2]
    if centred:
        side = round(SQUARE * min(h, w))
        return {**{f: (w / 2, h / 2, side, f == "right", False) for f in cube.SEEN}, **_hidden(h, w, seed)}
    s = busy(colour)
    side = int(round(SQUARE * h))
    sc = scores(s, side)
    if not np.isfinite(sc).any():
        sc = np.zeros_like(sc)
    out: dict[str, tuple[float, float, int, bool, bool]] = {}
    taken: list[tuple[float, int]] = []
    xs = np.arange(w)[None, :]
    span = float(np.nanmax(np.where(np.isfinite(sc), sc, np.nan)) - np.nanmin(np.where(np.isfinite(sc), sc, np.nan)))
    seen = list(cube.SEEN)
    shown = None  # per centre: how much of the feature drawn once a square there shows (0..1)
    if focus is not None:
        a = side / 2
        fx_, fy_ = float(np.clip(focus[0], a, w - a)), float(np.clip(focus[1], a, h - a))
        out[seen.pop(0)] = (fx_, fy_, side, False, False)
        taken.append((fx_, side))
        f = _box_mask((h, w), focus[2:])
        k = np.ones((side, side), np.float32)
        shown = cv2.filter2D(f, -1, k, borderType=cv2.BORDER_CONSTANT) / max(float(f.sum()), 1e-6)
    for face in seen:
        pen = np.zeros((1, w), np.float32)
        for cx, sd in taken:
            pen = pen + np.clip(1 - np.abs(xs - cx) / sd, 0, 1)
        c = sc - OVERLAP * max(span, 1e-6) * pen
        if shown is not None:
            c = c - FEATURE_AVOID * max(span, 1e-6) * shown
        if focus is not None:
            # the feature drawn once is the front's: no other face shows its middle
            c = np.where(np.abs(xs - focus[0]) < FOCUS_CLEAR * side, -np.inf, c)
            if not np.isfinite(c).any():
                c = sc - OVERLAP * max(span, 1e-6) * pen - FEATURE_AVOID * max(span, 1e-6) * shown
        y, x = np.unravel_index(int(np.argmax(c)), c.shape)
        # where the top leaves no room (a feature taking most of it), a face
        # sharing most of its square with one already placed is turned half
        # round, so neighbouring faces do not match
        twin = any(abs(x - cx) < TWIN * sd for cx, sd in taken)
        out[face] = (float(x), float(y), side, twin, twin)
        taken.append((float(x), side))
    return out | _hidden(h, w, seed)


def _hidden(h: int, w: int, seed: int) -> dict[str, tuple[float, float, int, bool, bool]]:
    """The squares of the faces nobody sees: the rest of the top, mirrored."""
    out = {}
    rng = np.random.default_rng(seed)
    hs = int(round(HIDDEN_SQUARE * min(h, w)))
    for i, face in enumerate(f for f in cube.FACES if f not in cube.SEEN):
        x = hs / 2 + (w - hs) * (0.15 + 0.35 * i + 0.1 * rng.random())
        out[face] = (float(x), h / 2, hs, bool(i % 2 == 0), bool(i == 1))
    return out


def _once_box(mid: str) -> tuple[float, ...] | None:
    """Where a drawn material's feature drawn once is on its top, and the
    box it is in (sheet70.ONCE: its biggest), as fractions of the top (x, y,
    x0, y0, x1, y1; x right, y the top's depth, +z down)."""
    import sheet70

    boxes = sheet70.ONCE.get(mid)
    if not boxes or mid not in sheet70.drawn():
        return None
    x0, y0, x1, y1 = max(boxes, key=lambda b: (b[2] - b[0]) * (b[3] - b[1]))
    path, j = sheet70.drawn()[mid]
    hh, ww = sheet70.face(path, j).shape[:2]
    W = int(round(sheet70.ASPECT * hh))
    shift = (W - ww) // 2 if W > ww else -((ww - W) // 2)  # the swatch in the middle of the top (sheet70.fit)
    box = ((x0 * ww + shift) / W, y0, (x1 * ww + shift) / W, y1)
    cx, cy = FOCUS_AT.get(mid, ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2))
    return (cx, cy) + box


def focus(mid: str) -> tuple[float, ...] | None:
    """Where on the slab's top chart (texels) its feature drawn once is, and
    the box it is in (x, y, x0, y0, x1, y1): a drawn material's own, or the
    one a variant shows of the top it is made from (through its flip and
    crop). A material whose picture was replaced by a plain top
    (simplify2.REPLACE), or whose top was remade (remake.py), has none."""
    import remake
    import simplify2
    import variants

    if simplify2.replaced(mid) or remake.has(mid):
        return None
    if json.loads((SLABS / "slabs.json").read_text()).get(mid, {}).get("top"):
        return None  # a Meshy top: not the drawn picture ONCE was marked on
    f = _once_box(mid)
    if f is None and variants.planned(mid):
        p = variants.plan()[mid]
        g = _once_box(p["sources"][0])
        if g is not None:
            v, z = p["view"], p["view"]["zoom"]

            def at(x: float, y: float) -> tuple[float, float]:
                x, y = (1 - x if v["flip_x"] else x), (1 - y if v["flip_z"] else y)
                return (x - (1 - z) * v["u"]) / z, (y - (1 - z) * v["v"]) / z

            (cx, cy), (ax, ay), (bx, by) = at(g[0], g[1]), at(g[2], g[3]), at(g[4], g[5])
            if 0.05 < cx < 0.95 and 0.05 < cy < 0.95:
                f = (cx, cy, max(min(ax, bx), 0.0), max(min(ay, by), 0.0), min(max(ax, bx), 1.0), min(max(ay, by), 1.0))
    if f is None:
        return None
    _, _, w, h = TOP
    # the chart is the flat top, inside the chamfers (sheetpaint lays the top over the whole block)
    L, D, c = 7.92, 3.28, 0.06
    return tuple((f[i] * L - c) / (L - 2 * c) * w if i % 2 == 0 else (f[i] * D - c) / (D - 2 * c) * h
                 for i in range(6))


# ----------------------------------------------------------------------- noise


def _hash(ix, iy, iz, seed):
    h = (ix.astype(np.int64) * 73856093) ^ (iy.astype(np.int64) * 19349663) ^ (iz.astype(np.int64) * 83492791) \
        ^ (seed * 2654435761)
    h = (h ^ (h >> 13)) * 1274126177
    h = h ^ (h >> 16)
    return (h & 0xFFFF).astype(np.float32) / 65535.0


def noise(p: np.ndarray, freq: float, seed: int) -> np.ndarray:
    """Value noise (0..1) over 3D points p (studs), `freq` cells per stud."""
    q = p * freq
    i = np.floor(q).astype(np.int64)
    f = q - i
    f = f * f * (3 - 2 * f)
    out = np.zeros(p.shape[:-1], np.float32)
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (f[..., 0] if dx else 1 - f[..., 0]) * (f[..., 1] if dy else 1 - f[..., 1]) \
                    * (f[..., 2] if dz else 1 - f[..., 2])
                out += w * _hash(i[..., 0] + dx, i[..., 1] + dy, i[..., 2] + dz, seed)
    return out


def fbm(p: np.ndarray, freq: float, seed: int, octaves: int = 3) -> np.ndarray:
    total, amp, norm = np.zeros(p.shape[:-1], np.float32), 1.0, 0.0
    for o in range(octaves):
        total += amp * noise(p, freq * 2**o, seed + 17 * o)
        norm += amp
        amp *= 0.5
    return total / norm


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------------ wear


def _lab(rgb: np.ndarray) -> np.ndarray:
    return cv2.cvtColor(np.clip(rgb, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)


def _rgb(lab: np.ndarray) -> np.ndarray:
    return np.clip(cv2.cvtColor(lab.astype(np.float32), cv2.COLOR_LAB2RGB), 0, 1)


def worn(rgb: np.ndarray, w: dict) -> np.ndarray:
    """A colour as rubbed: lighter, in its own colour (its hue and chroma
    kept: "The weathering is always white, could it match the color of the
    material more?"; it was paler too, by w's old "pale", which greyed it)."""
    lab = _lab(rgb)
    lab[..., 0] = lab[..., 0] + w["light"] * (100 - lab[..., 0])
    return _rgb(lab)


def _cell_grid(size: int) -> tuple[np.ndarray, np.ndarray]:
    """Each texel of a face's cell: its texture coordinates (-1..1, the
    gutter held at the face's edge)."""
    g = cube.gutter(size)
    t = (np.arange(size) + 0.5 - g) / (size - 2 * g) * 2 - 1
    t = np.clip(t, -1, 1)
    return np.meshgrid(t, t, indexing="xy")


def _sample(img: np.ndarray, sx: np.ndarray, sy: np.ndarray) -> np.ndarray:
    return cv2.remap(img, sx.astype(np.float32), sy.astype(np.float32), cv2.INTER_LINEAR,
                     borderMode=cv2.BORDER_REFLECT)


def paint(mid: str, kind: str) -> tuple[dict[str, np.ndarray], dict]:
    """A material's cube maps (ATLAS square) and what they hold."""
    info = json.loads((SLABS / "slabs.json").read_text())[mid]
    top = slab_top(mid)
    seed = zlib.crc32(mid.encode()) & 0x7FFFFFFF
    w = WEAR.get(kind, WEAR["stone"])
    sq = squares(top["Color"], seed, focus(mid), centred=bool(info.get("top")))
    N = cube.ATLAS
    has_metal = "Metalness" in top
    has_glow = "Emissive" in top and info["strength"] > 0
    colour = np.zeros((N, N, 3), np.float32)
    normal = np.zeros((N, N, 3), np.float32)
    normal[..., 2] = 1
    rough = np.ones((N, N), np.float32)
    metal = np.zeros((N, N), np.float32)
    glow = np.zeros((N, N), np.float32)
    # the cube's own worn colour, roughness and metal, that every face goes to where faces meet
    base = np.median(top["Color"].reshape(-1, 3), 0)[None, None]
    seam_colour = worn(base, w)[0, 0]
    seam_rough = float(np.clip(np.median(top["Roughness"]) + w["rough"], 0.05, 1))
    seam_metal = float(np.clip(np.median(top["Metalness"]) + w["metal"], 0, 1)) if has_metal else 0.0
    for face, (_, _, _, (x0, y0, size)) in cube.FACES.items():
        qx, qy = _cell_grid(size)
        cx, cy, side, fx, fy = sq[face]
        ux = -qx if fx else qx
        uy = -qy if fy else qy
        sx, sy = cx + ux * side / 2, cy + uy * side / 2
        c = _sample(top["Color"], sx, sy)
        nm = _sample(top["Normal"], sx, sy) * 2 - 1
        if fx:
            nm[..., 0] = -nm[..., 0]
        if fy:
            nm[..., 1] = -nm[..., 1]
        r = _sample(top["Roughness"], sx, sy)
        m = _sample(top["Metalness"], sx, sy) if has_metal else np.zeros_like(r)
        e = _sample(top["Emissive"], sx, sy) if has_glow else np.zeros_like(r)
        P, _ = cube.surface(face, qx, qy)
        g = cube.edge_distance(qx, qy)
        # wear: reaching irregularly in from the edges, more at the corners (g is soft there)
        reach = w["reach"] * (0.35 + 1.3 * fbm(P, 3.0, seed))
        wear = smooth(reach, reach * 0.35, g) * (0.65 + 0.35 * fbm(P, 11.0, seed + 5))
        # a faint darkening just inside the wear
        band = smooth(reach * 0.9, reach * 1.6, g) * smooth(reach * 3.2, reach * 1.8, g)
        grime = w["grime"] * band * (0.5 + fbm(P, 5.0, seed + 23, 2))
        c = c * (1 - grime[..., None])
        c = c + (worn(c, w) - c) * wear[..., None]
        r = np.clip(r + w["rough"] * wear, 0.04, 1)
        if has_metal:
            m = np.clip(m + w["metal"] * wear * (m > 0.2), 0, 1)
        # the picture's relief rubbed flatter where worn
        slope_x = nm[..., 0] / np.maximum(nm[..., 2], 0.2) * (1 - 0.6 * wear)
        slope_y = nm[..., 1] / np.maximum(nm[..., 2], 0.2) * (1 - 0.6 * wear)
        # where faces meet: the cube's own colour, flat
        s = smooth(SEAM, 0.0, g)
        c = c + (seam_colour - c) * s[..., None]
        r = r + (seam_rough - r) * s
        m = m + (seam_metal - m) * s
        e = e * (1 - s)
        slope_x, slope_y = slope_x * (1 - s), slope_y * (1 - s)
        n = np.stack([slope_x, slope_y, np.ones_like(slope_x)], -1)
        n /= np.linalg.norm(n, axis=-1, keepdims=True)
        sl = np.s_[y0:y0 + size, x0:x0 + size]
        colour[sl], normal[sl], rough[sl], metal[sl], glow[sl] = c, n, r, m, e
    maps = {"Color": colour, "Normal": normal * 0.5 + 0.5, "Roughness": rough}
    if has_metal and metal.max() > 0.01:
        maps["Metalness"] = metal
    if has_glow:
        maps["Emissive"] = glow
    entry = {"maps": sorted(maps), "tint": info["tint"], "strength": info["strength"] if has_glow else 0.0,
             "squares": {f: [round(v[0], 1), round(v[1], 1), v[2], v[3], v[4]] for f, v in sq.items()}}
    return maps, entry


def save(mid: str, maps: dict[str, np.ndarray]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for m, a in maps.items():
        img = Image.fromarray((np.clip(a, 0, 1) * 255).round().astype(np.uint8))
        img.save(OUT / f"Cube{stem(mid)}_{m}.png", optimize=False, compress_level=6)


# ---------------------------------------------------------------------- review

VIEW_YAW, VIEW_PITCH = 38.0, 30.0  # the menus' view (Client.Forge): from above the front right


def render(maps: dict[str, np.ndarray], entry: dict, size: int = 320) -> np.ndarray:
    import preview

    p, t, vn = cube.triangles()
    yaw, pitch = np.radians(VIEW_YAW), np.radians(VIEW_PITCH)
    eye = np.array([np.sin(yaw) * np.cos(pitch), np.sin(pitch), np.cos(yaw) * np.cos(pitch)]) * 9.5
    tid, bary = preview.raster(p, eye, np.zeros(3), size, size, fov=19)
    tri_n, tri_T, tri_B = preview.frames(p, t)
    m = {k: v.astype(np.float64) for k, v in maps.items()}
    m.setdefault("Metalness", np.zeros(maps["Roughness"].shape))
    return preview.shade(m, entry, p, t, tri_n, tri_T, tri_B, tid, bary, eye, vn=vn)


def review(ids: list[str], path: Path) -> None:
    import variants

    mats = variants.materials()
    cols, S = 4, 300
    rows = (len(ids) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * S, rows * (S + 16)), (16, 14, 18))
    d = ImageDraw.Draw(sheet)
    for i, mid in enumerate(ids):
        maps, entry = paint(mid, mats[mid]["kind"])
        img = render(maps, entry, S)
        x, y = (i % cols) * S, (i // cols) * (S + 16)
        sheet.paste(Image.fromarray((img * 255).astype(np.uint8)), (x, y + 16))
        d.text((x + 4, y + 2), f"{mats[mid]['name']} ({mats[mid]['kind']})", fill=(235, 235, 235))
        print(mid, flush=True)
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)
    print("review:", path)


def _one(mid: str) -> tuple[str, dict]:
    import variants

    maps, entry = paint(mid, variants.materials()[mid]["kind"])
    save(mid, maps)
    return mid, entry


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--review" in sys.argv:
        review(args, HERE / "out" / "cube_review.png")
        return
    # the materials removed from the game (tools/removed.py) get no cube:
    # slabs.json still lists them
    ids = args or sorted(set(json.loads((SLABS / "slabs.json").read_text())) - set(REMOVED))
    jobs = next((int(a.split("=")[1]) for a in sys.argv if a.startswith("--jobs=")), 3)
    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    import multiprocessing as mp

    with mp.get_context("fork").Pool(jobs) as pool:
        for mid, entry in pool.imap_unordered(_one, ids):
            ledger[mid] = entry
            print(mid, "ok", flush=True)
    OUT.mkdir(parents=True, exist_ok=True)
    LEDGER.write_text(json.dumps(dict(sorted(ledger.items())), indent=1) + "\n")


if __name__ == "__main__":
    main()
