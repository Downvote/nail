#!/usr/bin/env python3
"""Simpler tops, painted like the courtyard round the bench.

Request: "It feels like the textures on the slab/hammer are too detailed
and stands out too much. Could you simplify them to match with the
textures in the background? Use stone as a pilot for this", then "Even
closer to the style, reduce contrast and make the crack pattern less
regular", then "a bit too simplified, the middle between the before and
after should be ok", and then "Now, do this to all other materials as
well, including the edge/weathering detail".

The courtyard's textures (tools/courtyard/atlas.png) are painted in big
calm shapes: each brick or flagstone one soft colour with a gentle fall of
light across it and a clear edge, not much between its lightest and
darkest, and a few cracks wandering across it. A drawn stone is a net of
plates of much the same size, every seam between them a dark line: a
regular net. A simplified top is the drawn top (its flaws mended first,
mend.top) taken toward the courtyard's, half way:

  specks   anything smaller than SPECK px (white dots, grit, pinholes left)
           taken out with a median;
  wobble   the picture pushed about by a few px (WOBBLE, over WOBBLE_PX), so
           the seams do not run dead straight;
  shapes   the inside of every drawn shape smoothed flat while its edges
           stay where they are drawn (an edge-preserving filter, SMOOTH px
           across, kept apart at edges stronger than EDGE), the edges left
           made crisp again (SHARP); then DETAIL of the drawn grain mixed
           back in: "the middle between the before and after";
  seams    the net broken up: the seams stay in irregular patches (KEEP of
           the top, PATCH px across) and, along each, in lengths (BREAK of
           it); elsewhere they are filled in (FILL of their depth: a closing
           of the lightness, the dark valleys narrower than LINE px), and
           there the plates' own light and dark, finer than BASE px, is
           kept at FLAT of what was drawn, so the net fades into plain stone
           and no two stretches of the top have the same net;
  calm     its lightness drawn toward the material's mean (CALM of the
           spread kept) and its colour a little toward its mean colour
           (TINT), so no plate jumps out the way the drawn highlights and
           black gaps do;
  glint    (metal and crystal) the thin bright streaks of brushing and the
           star flares taken down (GLINT of a top-hat of the lightness, LINE
           px across), so their shine is in broad soft light only.

Every material whose top is drawn in the 70-sheet set, or made from drawn
tops (tools/slabs/variants.py), is simplified, its kind (sheet70.kind) with
its own settings over the defaults (KIND): stone as above; a wood keeps
more of its seams and grain (its grain is its seams); a metal or crystal
keeps more of its brushing or facets and is calmed less, and a crystal
keeps more of its colour. A material's own settings (SIMPLE) go over its
kind's.

The height map is made from the simplified top as from any other
(sheet70.height), softened a little (SOFT px) and kept to RELIEF of its
depth, RELIEF_FADED of that where the seams were let go: the normal map
shows the plates and their cracks where they stay, and no even net. The
features a slab has once (sheet70.ONCE) are kept as drawn. The slab
painter (tools/maps/sheetpaint.py) uses the simplified top for every such
material (has()) and wears its edges by kind (sheetpaint.weather); its
hammer parts and cube follow, being made from its slab's maps.

    python3 tools/slabs/simplify.py [ids]   # tools/slabs/out/simple_<id>.png (before/after, top and relief)
"""

from __future__ import annotations

import sys
import zlib
from pathlib import Path

import cv2
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import mend  # noqa: E402
import sheet70  # noqa: E402
import variants  # noqa: E402

# "Now, do this to all other materials as well, including the edge/weathering
# detail": every material whose top is drawn in the 70-sheet set or made
# from tops drawn there (variants) is simplified, with its kind's settings
# (KIND, over the defaults below), then its own (SIMPLE)
KIND: dict[str, dict[str, float]] = {
    "stone": {},
    # a wood's grain is drawn as its seams: more of them stay, and more of
    # the grain, or it is left a plain orange board
    "wood": {"keep": 0.7, "break": 0.7, "flat": 0.6, "detail": 0.6, "fill": 0.6},
    # a metal's brushing and a crystal's facets and sparkle are what make it
    # one: kept more, and their light less drawn in
    "metal": {"keep": 0.6, "break": 0.65, "flat": 0.6, "detail": 0.65, "calm": 0.75, "fill": 0.65,
              "glint": 0.6},
    "crystal": {"keep": 0.6, "break": 0.65, "flat": 0.6, "detail": 0.6, "calm": 0.8, "tint": 0.8,
                "fill": 0.7, "glint": 0.5},
}
SIMPLE: dict[str, dict[str, float]] = {}
SPECK = 3  # px: the median's size, the largest speck it takes out
WOBBLE, WOBBLE_PX = 2.5, 16  # px: how far the picture is pushed about, and over how far
SMOOTH = 60.0  # px: how far across a shape the edge-preserving filter smooths
EDGE = 0.3  # 0..1: an edge at least this strong keeps the two sides apart
SHARP = 0.8  # how much the edges left are sharpened (unsharp mask)...
SHARP_PX = 1.6  # ...at this sigma (px)
DETAIL = 0.5  # of the drawn grain mixed back in
KEEP, PATCH = 0.45, 110  # the share of the top where the seams stay, in patches this many px across...
BREAK = 0.55  # ...and, along a seam there, the share of its length that stays
LINE = 7  # px: a seam narrower than this is filled in where it goes...
FILL = 0.85  # ...this much of its depth
GLINT = 0.0  # of a thin bright scratch or flare taken down (none on stone)
BASE = 45.0  # px (sigma): where the seams go, the plates' light and dark finer than this...
FLAT = 0.45  # ...kept at this share of what was drawn
CALM = 0.6  # of the lightness spread kept
TINT = 0.65  # of the colour spread kept
SOFT = 1.0  # px (sigma): the height map softened...
RELIEF = 0.7  # ...kept to this share of its depth...
RELIEF_FADED = 0.45  # ...and to this share of that where the seams were let go

OUT = HERE / "out"
CACHE = sheet70.CACHE
_TOPS: dict[str, tuple[np.ndarray, np.ndarray]] = {}


def has(mid: str) -> bool:
    return mid in sheet70.drawn() or variants.planned(mid)


def _setting(mid: str, key: str, default: float) -> float:
    own = SIMPLE.get(mid, {})
    if key in own:
        return float(own[key])
    return float(KIND.get(sheet70.kind(mid), {}).get(key, default))


def _source(mid: str) -> np.ndarray:
    """The top it is simplified from: a drawn one's mended top, a variant's
    own top (made from drawn ones)."""
    return (mend.top(mid) if mid in sheet70.drawn() else variants.top(mid)).astype(np.float32)


def _once(mid: str, shape: tuple[int, ...]) -> np.ndarray:
    """Its one-off features, kept as drawn (a variant has none of its own)."""
    if mid in sheet70.drawn():
        return mend._once(mid, shape)
    return np.zeros(shape[:2], np.float32)


def _field(shape: tuple[int, int], cell: float, rng: np.random.Generator) -> np.ndarray:
    """Smooth noise, 0..1, varying over about `cell` px."""
    H, W = shape
    c = max(int(round(cell)), 1)
    grid = rng.random((H // c + 3, W // c + 3)).astype(np.float32)
    big = cv2.resize(grid, (grid.shape[1] * c, grid.shape[0] * c), interpolation=cv2.INTER_CUBIC)
    return big[c:c + H, c:c + W]


def _smoothstep(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def _simplify(mid: str, img: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The simplified top and where its seams stay (0..1), each the same
    size as img."""
    H, W = img.shape[:2]
    px = H / sheet70.DEPTH_PX
    rng = np.random.default_rng(zlib.crc32(mid.encode()))
    u8 = (np.clip(img, 0, 1) * 255).round().astype(np.uint8)
    u8 = cv2.medianBlur(u8, int(_setting(mid, "speck", SPECK)) | 1)
    # wobble: the seams do not run dead straight
    push = _setting(mid, "wobble", WOBBLE) * px
    dx = (_field((H, W), WOBBLE_PX * px, rng) - 0.5) * 2 * push
    dy = (_field((H, W), WOBBLE_PX * px, rng) - 0.5) * 2 * push
    X, Y = np.meshgrid(np.arange(W, dtype=np.float32), np.arange(H, dtype=np.float32))
    u8 = cv2.remap(u8, X + dx, Y + dy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
    grain = u8.astype(np.float32) / 255
    # shapes: smoothed flat inside, crisp at their edges, half the grain back
    flat = cv2.edgePreservingFilter(u8, flags=cv2.RECURS_FILTER, sigma_s=_setting(mid, "smooth", SMOOTH),
                                    sigma_r=_setting(mid, "edge", EDGE)).astype(np.float32) / 255
    sharp = _setting(mid, "sharp", SHARP)
    flat = np.clip(flat + sharp * (flat - cv2.GaussianBlur(flat, (0, 0), SHARP_PX * px)), 0, 1)
    detail = _setting(mid, "detail", DETAIL)
    lab = cv2.cvtColor(detail * grain + (1 - detail) * flat, cv2.COLOR_RGB2LAB)
    # seams: where they stay, irregular patches and broken lengths
    keep = _setting(mid, "keep", KEEP)
    n = 0.65 * _field((H, W), PATCH * px, rng) + 0.35 * _field((H, W), PATCH * px / 4, rng)
    kept = _smoothstep(1 - keep - 0.08, 1 - keep + 0.08, n)
    brk = _setting(mid, "break", BREAK)
    stay = kept * _smoothstep(brk - 0.1, brk + 0.1, _field((H, W), 12 * px, rng))
    line = int(round(LINE * px)) | 1
    seam = cv2.morphologyEx(lab[..., 0], cv2.MORPH_BLACKHAT,
                            cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (line, line)))
    lab[..., 0] += _setting(mid, "fill", FILL) * seam * (1 - stay)
    # glints: thin bright scratches and flares, the opposite of a seam, taken
    # down the same way (round lights wider than a seam stay)
    glint = _setting(mid, "glint", GLINT)
    if glint:
        lab[..., 0] -= glint * cv2.morphologyEx(lab[..., 0], cv2.MORPH_TOPHAT,
                                                cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (line, line)))
    share = _setting(mid, "flat", FLAT) + (1 - _setting(mid, "flat", FLAT)) * kept
    for c in range(3):
        base = cv2.GaussianBlur(lab[..., c], (0, 0), BASE * px)
        lab[..., c] = base + (lab[..., c] - base) * share
    # calm
    mean = lab.reshape(-1, 3).mean(0)
    lab[..., 0] = mean[0] + _setting(mid, "calm", CALM) * (lab[..., 0] - mean[0])
    lab[..., 1:] = mean[1:] + _setting(mid, "tint", TINT) * (lab[..., 1:] - mean[1:])
    out = np.clip(cv2.cvtColor(lab, cv2.COLOR_LAB2RGB), 0, 1).astype(np.float32)
    return out, kept.astype(np.float32)


def _stamp(mid: str) -> float:
    own = Path(__file__).stat().st_mtime
    if mid not in sheet70.drawn():
        var = CACHE / f"var_{mid}.png"
        return max(own, Path(variants.__file__).stat().st_mtime, variants.PLAN.stat().st_mtime,
                   var.stat().st_mtime if var.exists() else 0.0)
    src = mend.mended(mid)
    s70 = CACHE / f"s70_{mid}.png"
    return max(own, Path(mend.__file__).stat().st_mtime,
               Path(sheet70.__file__).stat().st_mtime, sheet70.drawn()[mid][0].stat().st_mtime,
               src.stat().st_mtime if src else 0.0, s70.stat().st_mtime if s70.exists() else 0.0)


def _made(mid: str) -> tuple[np.ndarray, np.ndarray]:
    """(top, kept), cached in sheet_cache/simple_<id>.png (16-bit colour)
    and simple_<id>_kept.png (16-bit)."""
    if mid in _TOPS:
        return _TOPS[mid]
    path, kpath = CACHE / f"simple_{mid}.png", CACHE / f"simple_{mid}_kept.png"
    if path.exists() and kpath.exists() and min(path.stat().st_mtime, kpath.stat().st_mtime) > _stamp(mid):
        bgr = cv2.imread(str(path), cv2.IMREAD_UNCHANGED)
        kept = cv2.imread(str(kpath), cv2.IMREAD_UNCHANGED).astype(np.float32) / 65535.0
        _TOPS[mid] = ((bgr[..., ::-1].astype(np.float32) / 65535.0).copy(), kept)
        return _TOPS[mid]
    before = _source(mid)
    img, kept = _simplify(mid, before)
    once = _once(mid, img.shape)
    img = (img * (1 - once[..., None]) + before * once[..., None]).astype(np.float32)
    kept = np.maximum(kept, once).astype(np.float32)  # a one-off feature keeps its relief
    CACHE.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(path), (np.clip(img, 0, 1) * 65535).round().astype(np.uint16)[..., ::-1])
    cv2.imwrite(str(kpath), (np.clip(kept, 0, 1) * 65535).round().astype(np.uint16))
    _TOPS[mid] = (img, kept)
    return _TOPS[mid]


def top(mid: str) -> np.ndarray:
    """The simplified top, the same size as sheet70.top."""
    return _made(mid)[0]


def height(mid: str) -> np.ndarray:
    """The simplified top's height map (0..1): sheet70.height of the top,
    softened a little and kept low, lower still where the seams were let
    go."""
    img, kept = _made(mid)
    h = cv2.GaussianBlur(sheet70.height(mid, img), (0, 0), SOFT * img.shape[0] / sheet70.DEPTH_PX)
    low = RELIEF_FADED + (1 - RELIEF_FADED) * kept
    h = 0.5 + _setting(mid, "relief", RELIEF) * low * (h - float(np.median(h)))
    return np.clip(h, 0, 1).astype(np.float32)


def review(mid: str, path: Path) -> None:
    from PIL import Image, ImageDraw

    before, after = np.clip(_source(mid), 0, 1), top(mid)
    H, W = before.shape[:2]

    def raking(h: np.ndarray) -> np.ndarray:
        n = sheet70.normal(h, sheet70.displace(mid)) * 2 - 1
        lit = np.clip(n @ np.array([0.75, 0.25, 0.6]) / np.linalg.norm([0.75, 0.25, 0.6]), 0, 1)
        return np.repeat(lit[..., None], 3, -1)

    rows = [(before, "before: as drawn (mended)"), (after, "after: simplified"),
            (raking(sheet70.height(mid, before)), "relief before, lit low from the right"),
            (raking(height(mid)), "relief after")]
    sheet = Image.new("RGB", (W, (H + 18) * 4), (16, 14, 18))
    d = ImageDraw.Draw(sheet)
    for k, (img, label) in enumerate(rows):
        y = k * (H + 18)
        d.text((4, y + 3), label, fill=(230, 230, 230))
        sheet.paste(Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)), (0, y + 16))
    sheet.save(path)
    print("review:", path)


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    for m in sys.argv[1:] or ["stone"]:
        review(m, OUT / f"simple_{m}.png")
