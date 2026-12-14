#!/usr/bin/env python3
"""Simpler tops, painted like the courtyard round the bench.

Request: "It feels like the textures on the slab/hammer are too detailed
and stands out too much. Could you simplify them to match with the
textures in the background? Use stone as a pilot for this".

The courtyard's textures (tools/courtyard/atlas.png) are painted in big
calm shapes: each brick or flagstone one soft colour with a gentle fall of
light across it and a clear edge, no grain, no specks, and not much
between its lightest and darkest. A simplified top is the drawn top (its
flaws mended first, mend.top) taken the same way:

  specks   anything smaller than SPECK px (white dots, grit, pinholes left)
           taken out with a median;
  shapes   the inside of every drawn shape (a stone's plates, ...) smoothed
           flat while its edges stay where they are drawn: an
           edge-preserving filter (SMOOTH px across, kept apart at edges
           stronger than EDGE);
  edges    the edges that are left made crisp again (SHARP), as the
           courtyard's painted edges are;
  calm     its lightness drawn toward the material's mean (CALM of the
           spread kept) and its colour a little toward its mean colour
           (TINT), so no plate jumps out the way the drawn highlights and
           black gaps do.

The height map is made from the simplified top as from any other
(sheet70.height), so the normal map shows the plates' bevels and no grain
either. The features a slab has once (sheet70.ONCE) are kept as drawn.
The slab painter (tools/maps/sheetpaint.py) uses the simplified top for a
material in SIMPLE; its hammer parts and cube follow, being made from its
slab's maps.

    python3 tools/slabs/simplify.py [ids]   # tools/slabs/out/simple_<id>.png (before/after, top and relief)
"""

from __future__ import annotations

import sys
from pathlib import Path

import cv2
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import mend  # noqa: E402
import sheet70  # noqa: E402

# the materials simplified (the pilot: stone), and their settings
SIMPLE: dict[str, dict[str, float]] = {
    "stone": {},
}
SPECK = 3  # px: the median's size, the largest speck it takes out
SMOOTH = 60.0  # px: how far across a shape the edge-preserving filter smooths
EDGE = 0.3  # 0..1: an edge at least this strong keeps the two sides apart
SHARP = 0.8  # how much the edges left are sharpened (unsharp mask)...
SHARP_PX = 1.6  # ...at this sigma (px)
CALM = 0.7  # of the lightness spread kept
TINT = 0.7  # of the colour spread kept

OUT = HERE / "out"
CACHE = sheet70.CACHE
_TOPS: dict[str, np.ndarray] = {}


def has(mid: str) -> bool:
    return mid in SIMPLE


def _setting(mid: str, key: str, default: float) -> float:
    return float(SIMPLE.get(mid, {}).get(key, default))


def _simplify(mid: str, img: np.ndarray) -> np.ndarray:
    u8 = (np.clip(img, 0, 1) * 255).round().astype(np.uint8)
    u8 = cv2.medianBlur(u8, int(_setting(mid, "speck", SPECK)) | 1)
    flat = cv2.edgePreservingFilter(u8, flags=cv2.RECURS_FILTER, sigma_s=_setting(mid, "smooth", SMOOTH),
                                    sigma_r=_setting(mid, "edge", EDGE)).astype(np.float32) / 255
    sharp = _setting(mid, "sharp", SHARP)
    flat = np.clip(flat + sharp * (flat - cv2.GaussianBlur(flat, (0, 0), SHARP_PX)), 0, 1)
    lab = cv2.cvtColor(flat, cv2.COLOR_RGB2LAB)
    mean = lab.reshape(-1, 3).mean(0)
    lab[..., 0] = mean[0] + _setting(mid, "calm", CALM) * (lab[..., 0] - mean[0])
    lab[..., 1:] = mean[1:] + _setting(mid, "tint", TINT) * (lab[..., 1:] - mean[1:])
    return np.clip(cv2.cvtColor(lab, cv2.COLOR_LAB2RGB), 0, 1).astype(np.float32)


def _stamp(mid: str) -> float:
    src = mend.mended(mid)
    s70 = CACHE / f"s70_{mid}.png"
    return max(Path(__file__).stat().st_mtime, Path(mend.__file__).stat().st_mtime,
               Path(sheet70.__file__).stat().st_mtime, sheet70.drawn()[mid][0].stat().st_mtime,
               src.stat().st_mtime if src else 0.0, s70.stat().st_mtime if s70.exists() else 0.0)


def top(mid: str) -> np.ndarray:
    """The simplified top, the same size as sheet70.top (the mended top
    where the material is not simplified). Cached in
    sheet_cache/simple_<id>.png (16-bit)."""
    if mid in _TOPS:
        return _TOPS[mid]
    if not has(mid):
        return mend.top(mid)
    path = CACHE / f"simple_{mid}.png"
    if path.exists() and path.stat().st_mtime > _stamp(mid):
        bgr = cv2.imread(str(path), cv2.IMREAD_UNCHANGED)
        _TOPS[mid] = (bgr[..., ::-1].astype(np.float32) / 65535.0).copy()
        return _TOPS[mid]
    before = mend.top(mid).astype(np.float32)
    img = _simplify(mid, before)
    keep = mend._once(mid, img.shape)[..., None]
    img = (img * (1 - keep) + before * keep).astype(np.float32)
    CACHE.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(path), (np.clip(img, 0, 1) * 65535).round().astype(np.uint16)[..., ::-1])
    _TOPS[mid] = img
    return img


def height(mid: str) -> np.ndarray:
    """The simplified top's height map (0..1), as sheet70.height makes one."""
    return sheet70.height(mid, top(mid))


def review(mid: str, path: Path) -> None:
    from PIL import Image, ImageDraw

    before, after = np.clip(mend.top(mid), 0, 1), top(mid)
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
    for m in sys.argv[1:] or list(SIMPLE):
        review(m, OUT / f"simple_{m}.png")
