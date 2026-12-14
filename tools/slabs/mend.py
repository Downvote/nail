#!/usr/bin/env python3
"""Flaws mended on a drawn top: the swatch as drawn and fitted
(sheet70.top) kept, and only what reads wrong in it put right.

Request: "As a pilot, could you try making a material look more natural?
For example, a lot of them have strange regular cracks/lines/holes,
details that are warped and unreadable. Try fixing one texture", then
"Dont redo the whole texture, just fix flaws in it. For example, there are
these strange lines that span across the whole texture".

Stone, first. What reads wrong in its swatch:

  streaks  fine parallel brush lines across every plate, all one way; the
           height map takes each for a groove, so on the slab they show as
           lines running the whole texture. Taken out: the finest band of
           the picture smoothed across the way the lines run, only where
           its grain runs one way (a line pattern), never on the plates'
           own edges and rims (strong edges, kept as drawn);
  pits     the round black pinholes with a white rim, strewn evenly:
           filled from around them;
  flecks   the orange-gold bits in the cracks and on the plates (they read
           as something glowing): filled from around them, so a crack is a
           crack.

Then "Apply the fix on on all the other materials": each drawn material
has the steps that are flaws on it, decided from its own top (plan()):

  streaks  on stone and crystal only (wood's grain and brushed metal's lines
           are the material), and only when the fine grain mostly runs one
           way; smoothed across that way alone (a vein or rune at another
           angle is untouched); not on the materials in KEEP_LINES, whose
           fine lines are their layers;
  pits     on every kind, unless the material is strewn with them (more
           than PIT_DENSE to the area: its own pores, vesicles, craters)
           or is in KEEP_PORES;
  flecks   on stone and crystal that are not warm themselves (warm
           materials' gold is their colour), and only where the flecks are
           few (a material mostly gold-flecked is drawn so), not on
           KEEP_FLECKS;

and the features a slab has once (sheet70.ONCE: a rune ring, a swirl, a
fossil) are never touched by any step.

    python3 tools/slabs/mend.py [ids]      # tools/slabs/out/mend_<id>.png (before/after, top and height)
"""

from __future__ import annotations

import sys
from pathlib import Path

import json

import cv2
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import sheet70  # noqa: E402

STREAK_BAND = 2.4  # px (sigma): the finest band, where the brush lines are
STREAK_ACROSS = 2.6  # px (sigma): how far that band is smoothed across the lines
STREAK_GRAIN = (0.3, 0.6)  # coherence (0..1) of the band's grain: from a line pattern at the first to all at the second
EDGE_KEEP = (0.88, 0.97)  # quantiles of the edge strength: the plates' edges kept as drawn from the first, wholly at the second
ANGLES = 16  # directions the smoothing is done in
GRAIN_BACK = 0.6  # of the fine detail taken with the lines, put back as grain that runs no way
PIT_DEPTH = 9.0  # L (0..100): how much darker than all round it a pinhole's core is
PIT_SIZES = (1.0, 1.6, 2.4)  # px (sigma): the pinholes' sizes looked for
FLECK_WARM = (6.0, 10.0)  # Lab b above the stone's own from which a bit is a fleck, wholly at the second
FLECK_HUE = (25.0, 115.0)  # degrees (Lab hue): orange to gold
FLECK_THIN = 4.5  # px: a warm bit narrower than a disc this wide is a fleck
FLECK_VIVID = (16.0, 22.0)  # chroma (Lab) from which a warm bit is a fleck however broad

# the rules for every material (plan())
LINES_OF = ("stone", "crystal")  # kinds whose fine one-way lines are flaws
ONE_WAY = (0.55, 0.65)  # share of the grain within 20 degrees of one way: lines from the first, wholly at the second
LINES_WITHIN = (35.0, 50.0)  # degrees from that way: smoothed wholly to the first, not past the second
PIT_DENSE = 6.0  # pinholes in 10,000 px: more and they are the material's own pores
FLECKS_OF = ("stone", "crystal")
WARM_MOST = 0.15  # share of the top that is warm (orange to gold) past which its gold is its colour
FLECK_MOST = 0.08  # share of the top found as flecks past which they are drawn so
ONCE_FEATHER = 6.0  # px (sigma): how softly the ONCE features are kept out of every step
# materials whose fine one-way lines are the material: slate's cleavage,
# sandstone's bedding, ...
KEEP_LINES: dict[str, str] = {}
# materials whose holes are the material
KEEP_PORES: dict[str, str] = {}
# materials whose warm bits are the material
KEEP_FLECKS: dict[str, str] = {}

OUT = HERE / "out"
CACHE = sheet70.CACHE


def _stats(img: np.ndarray) -> dict[str, float]:
    """What plan() decides by: how warm the top is, how much of its grain
    runs one way and which way that is (across the lines, degrees)."""
    lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    C, hue = np.hypot(a, b), np.degrees(np.arctan2(b, a)) % 360
    warm = float(((C > 8) & (hue > FLECK_HUE[0]) & (hue < FLECK_HUE[1])).mean())
    ang, coh = _grain(L)
    hist, _ = np.histogram(np.degrees(ang) % 180, 36, (0, 180), weights=coh)
    hist = hist / max(float(hist.sum()), 1e-6)
    win = np.convolve(np.concatenate([hist, hist[:8]]), np.ones(9), "valid")[:36]
    k = int(np.argmax(win))
    return {"warm": round(warm, 4), "one_way": round(float(win[k]), 4), "way": float((k * 5 + 22.5) % 180)}


def _grain(L: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Which way the fine lightness changes most (across the lines,
    radians) and how strongly it runs one way, per pixel."""
    g = cv2.GaussianBlur(L, (0, 0), 0.8)
    gx, gy = cv2.Sobel(g, cv2.CV_32F, 1, 0), cv2.Sobel(g, cv2.CV_32F, 0, 1)
    jxx, jxy, jyy = (cv2.GaussianBlur(v, (0, 0), 5.0) for v in (gx * gx, gx * gy, gy * gy))
    return 0.5 * np.arctan2(2 * jxy, jxx - jyy), np.sqrt((jxx - jyy) ** 2 + 4 * jxy ** 2)


_PLAN: dict[str, dict] = {}


def plan(mid: str) -> dict:
    """The steps that are flaws on this material, and what they were
    decided by: {"steps": (...), "why": {...}, "way": degrees}."""
    if mid in _PLAN:
        return _PLAN[mid]
    if mid not in sheet70.drawn():
        _PLAN[mid] = {"steps": (), "why": {"all": "not drawn (a variant takes its sources' mended tops)"}}
        return _PLAN[mid]
    path = CACHE / f"mend_{mid}.json"
    if path.exists() and path.stat().st_mtime > _stamp(mid):
        _PLAN[mid] = json.loads(path.read_text())
        _PLAN[mid]["steps"] = tuple(_PLAN[mid]["steps"])
        return _PLAN[mid]
    img = sheet70.top(mid).astype(np.float32)
    kd, st = sheet70.kind(mid), _stats(img)
    steps, why = [], {}
    lines = float(np.clip((st["one_way"] - ONE_WAY[0]) / (ONE_WAY[1] - ONE_WAY[0]), 0, 1))
    if kd not in LINES_OF:
        why["streaks"] = f"{kd}: its lines are its grain"
    elif mid in KEEP_LINES:
        why["streaks"] = KEEP_LINES[mid]
    elif lines <= 0:
        why["streaks"] = f"its grain runs no one way ({st['one_way']:.2f})"
    else:
        steps.append("streaks")
    _, pm = pits(img)
    n = cv2.connectedComponents(pm.astype(np.uint8))[0] - 1
    dense = n / (pm.size / 1e4)
    if mid in KEEP_PORES:
        why["pits"] = KEEP_PORES[mid]
    elif dense > PIT_DENSE:
        why["pits"] = f"strewn with them ({dense:.1f} in 10,000 px): its own pores"
    elif n:
        steps.append("pits")
    else:
        why["pits"] = "none"
    fm = flecks(img)[1]
    if kd not in FLECKS_OF:
        why["flecks"] = f"{kd}: its warm bits are rust, tarnish or grain"
    elif mid in KEEP_FLECKS:
        why["flecks"] = KEEP_FLECKS[mid]
    elif st["warm"] > WARM_MOST:
        why["flecks"] = f"warm itself ({st['warm']:.2f})"
    elif fm.mean() > FLECK_MOST:
        why["flecks"] = f"mostly flecked ({fm.mean():.2f}): drawn so"
    elif fm.any():
        steps.append("flecks")
    else:
        why["flecks"] = "none"
    _PLAN[mid] = {"steps": tuple(steps), "why": why, "way": st["way"], "lines": lines,
                  "stats": {**st, "pits": n, "pit_density": round(dense, 2), "fleck": float(fm.mean())}}
    CACHE.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(_PLAN[mid], indent=1))
    return _PLAN[mid]


def has(mid: str) -> bool:
    return bool(plan(mid)["steps"])


def _once(mid: str, shape: tuple[int, ...]) -> np.ndarray:
    """1 on the material's ONCE features in its top (as sheet70 fits the
    face: centred, the rest carried on round it), feathered; 0 elsewhere."""
    H, W = shape[:2]
    keep = np.zeros((H, W), np.float32)
    boxes = sheet70.ONCE.get(mid)
    if not boxes:
        return keep
    path, j = sheet70.drawn()[mid]
    hh, ww = sheet70.face(path, j).shape[:2]
    Wf = int(round(sheet70.ASPECT * hh))
    shift = (Wf - ww) // 2 if Wf > ww else -((ww - Wf) // 2)
    for x0, y0, x1, y1 in boxes:
        a, b = (x0 * ww + shift) / Wf * W, (x1 * ww + shift) / Wf * W
        keep[int(max(0, y0 * H)):int(np.ceil(min(1, y1) * H)), int(max(0, a)):int(np.ceil(min(W, b)))] = 1
    return cv2.GaussianBlur(keep, (0, 0), ONCE_FEATHER)


def _line_kernel(theta: float, sigma: float) -> np.ndarray:
    """A Gaussian along the direction `theta` (radians), one px wide."""
    r = int(np.ceil(3 * sigma))
    yy, xx = np.mgrid[-r:r + 1, -r:r + 1].astype(np.float32)
    along = xx * np.cos(theta) + yy * np.sin(theta)
    across = -xx * np.sin(theta) + yy * np.cos(theta)
    k = np.exp(-0.5 * (along / sigma) ** 2 - 0.5 * (across / 0.6) ** 2)
    return (k / k.sum()).astype(np.float32)


def streaks(img: np.ndarray, seed: int = 7, way: float | None = None,
            strength: float = 1.0) -> tuple[np.ndarray, np.ndarray]:
    """The brush lines smoothed away: (image, where it was done 0..1).
    With `way` (degrees, across the lines) only lines running that way
    are, `strength` (0..1) of them."""
    lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    L = lab[..., 0]
    band = L - cv2.GaussianBlur(L, (0, 0), STREAK_BAND)
    # the band's grain: which way it runs and how much it runs one way
    g = cv2.GaussianBlur(L, (0, 0), 0.8)
    gx, gy = cv2.Sobel(g, cv2.CV_32F, 1, 0), cv2.Sobel(g, cv2.CV_32F, 0, 1)
    jxx, jxy, jyy = (cv2.GaussianBlur(v, (0, 0), 5.0) for v in (gx * gx, gx * gy, gy * gy))
    across = 0.5 * np.arctan2(2 * jxy, jxx - jyy)  # the way the lightness changes most: across the lines
    grain = np.sqrt((jxx - jyy) ** 2 + 4 * jxy ** 2) / (jxx + jyy + 1e-6)
    if way is None:
        along = np.ones_like(L)
    else:
        off = np.abs((np.degrees(across) - way + 90.0) % 180.0 - 90.0)
        along = np.clip((LINES_WITHIN[1] - off) / (LINES_WITHIN[1] - LINES_WITHIN[0]), 0, 1) * strength
    # smoothed across the lines, in ANGLES directions, each pixel taking its own
    step = np.pi / ANGLES
    pos = (across % np.pi) / step
    k0 = np.floor(pos).astype(int) % ANGLES
    f = (pos - np.floor(pos)).astype(np.float32)
    smooth = np.zeros_like(band)
    for k in range(ANGLES):
        sk = cv2.filter2D(band, -1, _line_kernel(k * step, STREAK_ACROSS), borderType=cv2.BORDER_REFLECT)
        smooth += np.where(k0 == k, 1 - f, 0) * sk + np.where((k0 + 1) % ANGLES == k, f, 0) * sk
    # never on the plates' edges and rims: the strongest edges, kept as drawn
    edge = np.hypot(*(cv2.Sobel(cv2.GaussianBlur(L, (0, 0), 1.6), cv2.CV_32F, *d) for d in ((1, 0), (0, 1))))
    lo, hi = np.quantile(edge, EDGE_KEEP)
    keep = np.clip((edge - lo) / max(float(hi - lo), 1e-6), 0, 1)
    keep = cv2.GaussianBlur(cv2.dilate(keep, np.ones((3, 3), np.uint8)), (0, 0), 1.2)
    w = np.clip((grain - STREAK_GRAIN[0]) / (STREAK_GRAIN[1] - STREAK_GRAIN[0]), 0, 1) * (1 - keep) * along
    gone = w * (band - smooth)
    # as much fine grain put back as was taken, running no way in particular,
    # so the stone stays as crisp as drawn
    amount = np.sqrt(cv2.GaussianBlur(gone * gone, (0, 0), 4.0))
    rng = np.random.default_rng(seed)
    iso = cv2.GaussianBlur(rng.standard_normal(L.shape).astype(np.float32), (0, 0), 0.75)
    iso -= cv2.GaussianBlur(iso, (0, 0), STREAK_BAND)
    iso /= max(float(iso.std()), 1e-6)
    lab[..., 0] = L - gone + GRAIN_BACK * amount * iso
    return np.clip(cv2.cvtColor(lab, cv2.COLOR_LAB2RGB), 0, 1), w


def _fill(img: np.ndarray, mask: np.ndarray) -> np.ndarray:
    """`mask` filled from around it, with the stone's fine grain from a
    little way off laid over the fill (a fill alone is a smooth smudge)."""
    u8 = (np.clip(img, 0, 1) * 255).round().astype(np.uint8)
    hi = cv2.inpaint(u8, mask.astype(np.uint8), 4, cv2.INPAINT_TELEA).astype(np.float32) / 255.0
    fine = img - cv2.GaussianBlur(img, (0, 0), 1.5)
    hi = hi + np.roll(fine, (11, 17), (0, 1))
    # the fill is 8-bit: keep the rest of the picture at full depth
    m = cv2.GaussianBlur(mask.astype(np.float32), (0, 0), 0.8)[..., None]
    return np.clip(img * (1 - m) + hi * m, 0, 1)


def pits(img: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Round dark pinholes (and the light rim round each) filled in. A
    pinhole is a small dark core with lighter stone all the way round it:
    a crack, an edge or a shadow has dark on one side too, so none is
    taken."""
    L = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)[..., 0]
    H, W = L.shape
    mask = np.zeros(L.shape, np.uint8)
    for s in PIT_SIZES:
        core = cv2.GaussianBlur(L, (0, 0), s * 0.5)
        depth = cv2.GaussianBlur(L, (0, 0), s * 2.5) - core
        peak = (depth == cv2.dilate(depth, np.ones((5, 5), np.uint8))) & (depth > PIT_DEPTH * 0.6)
        r = 2.4 * s + 2.0  # the ring looked at, and the fill (core and rim) a little inside it
        for y, x in zip(*np.nonzero(peak)):
            if not (r < x < W - r - 1 and r < y < H - r - 1):
                continue
            ring = [core[int(round(y + r * np.sin(a))), int(round(x + r * np.cos(a)))]
                    for a in np.linspace(0, 2 * np.pi, 12, endpoint=False)]
            if min(ring) - core[y, x] > PIT_DEPTH:
                cv2.circle(mask, (int(x), int(y)), int(round(1.9 * s + 1.5)), 1, -1)
    return _fill(img, mask), mask


def flecks(img: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The orange-gold bits made the stone's own colour: grey as the stone
    round them, and as light as the middle of their neighbourhood (so a
    bright fleck sinks into its plate and a gold line in a crack goes as
    dark as the crack)."""
    lab = cv2.cvtColor(np.clip(img, 0, 1).astype(np.float32), cv2.COLOR_RGB2LAB)
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    hue = np.degrees(np.arctan2(b, a)) % 360
    # warmer than the stone itself (its yellow-blue median), orange to gold
    warm = b - float(np.median(b))
    m = np.clip((warm - FLECK_WARM[0]) / (FLECK_WARM[1] - FLECK_WARM[0]), 0, 1)
    m = m * ((hue > FLECK_HUE[0]) & (hue < FLECK_HUE[1]))
    # only small or thin bits (specks, gold lines in the cracks): a broad warm
    # patch is the drawing's light, kept (what a disc FLECK_THIN across fits
    # inside is broad; the rest of the warm, even where it touches a patch, is thin)
    warm_bits = (m > 0.3).astype(np.uint8)
    disc = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(FLECK_THIN) + 1,) * 2)
    broad = cv2.dilate(cv2.morphologyEx(warm_bits, cv2.MORPH_OPEN, disc), np.ones((9, 9), np.uint8))  # and its fringe
    # but a bit as strongly gold as a glow is a fleck however broad
    vivid = np.clip((np.hypot(a, b) - FLECK_VIVID[0]) / (FLECK_VIVID[1] - FLECK_VIVID[0]), 0, 1)
    m = np.maximum(m * (1 - broad), m * vivid)
    m = cv2.GaussianBlur(cv2.dilate(m.astype(np.float32), np.ones((3, 3), np.uint8)), (0, 0), 0.8)
    m = np.clip(m * 1.5, 0, 1)
    rest = 1 - m
    wsum = cv2.GaussianBlur(rest, (0, 0), 6.0) + 1e-6
    a_loc = cv2.GaussianBlur(a * rest, (0, 0), 6.0) / wsum
    b_loc = cv2.GaussianBlur(b * rest, (0, 0), 6.0) / wsum
    L_med = cv2.medianBlur((np.clip(L, 0, 100) * 2.55).astype(np.uint8), 7).astype(np.float32) / 2.55
    lab[..., 0] = L * (1 - m) + np.minimum(L, L_med) * m
    lab[..., 1] = a * (1 - m) + a_loc * m
    lab[..., 2] = b * (1 - m) + b_loc * m
    return np.clip(cv2.cvtColor(lab, cv2.COLOR_LAB2RGB), 0, 1), (m > 0.5).astype(np.uint8)


_TOPS: dict[str, np.ndarray] = {}


def _mend(mid: str) -> np.ndarray:
    p = plan(mid)
    before = sheet70.top(mid).astype(np.float32)
    img = before
    # holes and flecks first: smoothing would spread them
    for step in ("flecks", "pits", "streaks"):
        if step in p["steps"]:
            if step == "streaks":
                img = streaks(img, way=p["way"], strength=p["lines"])[0]
            else:
                img = {"pits": pits, "flecks": flecks}[step](img)[0]
    keep = _once(mid, img.shape)[..., None]
    return (img * (1 - keep) + before * keep).astype(np.float32)


def _stamp(mid: str) -> float:
    s70 = CACHE / f"s70_{mid}.png"
    src = sheet70.drawn()[mid][0]
    return max(Path(__file__).stat().st_mtime, Path(sheet70.__file__).stat().st_mtime, src.stat().st_mtime,
               s70.stat().st_mtime if s70.exists() else 0.0)


def top(mid: str) -> np.ndarray:
    """The drawn top with its flaws mended, the same size as sheet70.top
    (sheet70.top itself where nothing is). Cached in
    sheet_cache/mend_<id>.png (16-bit); its plan in mend_<id>.json."""
    if mid in _TOPS:
        return _TOPS[mid]
    path = CACHE / f"mend_{mid}.png"
    if path.exists() and path.stat().st_mtime > _stamp(mid):
        bgr = cv2.imread(str(path), cv2.IMREAD_UNCHANGED)
        _TOPS[mid] = (bgr[..., ::-1].astype(np.float32) / 65535.0).copy()
        return _TOPS[mid]
    if not has(mid):
        return sheet70.top(mid).astype(np.float32)
    img = _mend(mid)
    CACHE.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(path), (np.clip(img, 0, 1) * 65535).round().astype(np.uint16)[..., ::-1])
    _TOPS[mid] = img
    return img


def mended(mid: str) -> Path | None:
    """The mended top's cache file, once made (for the variants' stamps)."""
    path = CACHE / f"mend_{mid}.png"
    return path if path.exists() else None


def review(mid: str, path: Path) -> None:
    from PIL import Image, ImageDraw

    before, after = np.clip(sheet70.top(mid), 0, 1), top(mid)
    hb, ha = sheet70.height(mid, before), sheet70.height(mid, after)
    H, W = before.shape[:2]
    # a close look at the middle, three times over
    y0, x0, ch, cw = H // 4, W // 3, H // 2, W // 4

    def crop(img: np.ndarray) -> np.ndarray:
        c = img[y0:y0 + ch, x0:x0 + cw]
        return cv2.resize(c, (cw * 2, ch * 2), interpolation=cv2.INTER_NEAREST)

    def raking(h: np.ndarray) -> np.ndarray:
        n = sheet70.normal(h, sheet70.displace(mid)) * 2 - 1
        lit = np.clip(n @ np.array([0.75, 0.25, 0.6]) / np.linalg.norm([0.75, 0.25, 0.6]), 0, 1)
        return np.repeat(lit[..., None], 3, -1)

    rows = [(before, "before: as drawn"), (after, "after: mended"),
            (raking(hb), "relief before, lit low from the right (as the normal map shows it)"),
            (raking(ha), "relief after")]
    sheet = Image.new("RGB", (W + 16 + cw * 2, (H + 18) * 4), (16, 14, 18))
    d = ImageDraw.Draw(sheet)
    for k, (img, label) in enumerate(rows):
        y = k * (H + 18)
        d.text((4, y + 3), label, fill=(230, 230, 230))
        sheet.paste(Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)), (0, y + 16))
        sheet.paste(Image.fromarray((np.clip(crop(img), 0, 1) * 255).astype(np.uint8)), (W + 16, y + 16))
    sheet.save(path)
    print("review:", path)


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    for m in sys.argv[1:] or ["stone"]:
        print(m, plan(m)["steps"], plan(m)["why"])
        review(m, OUT / f"mend_{m}.png")
