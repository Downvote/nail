#!/usr/bin/env python3
"""Slab tops cut from the user's slab sheet and refined.

Request: "Use these as new slab textures. Cut them out and refine them,
fixing imperfections or weird details. Use it as refence for future slab
matwerials too". The sheet (reference/slab_sheet.png, "Material Slab
Textures - Sheet 1/4..4/4") draws 200 slabs, four panels of five rows of
ten, each slab a small block seen from above and in front.

For each slab:

  fit     the top face's outline in its grid cell: the slab's silhouette
          gives its left and right edges, the strongest change in
          lightness two thirds down gives the front edge. Every slab is
          drawn at the same angle in the same place in its cell (measured
          over all 200: under 2 px apart), so a fit that strays more than
          STRAY px from that template falls back to it, edge by edge;
  sample  the face inside the outline, inset clear of the bevel, warped
          flat (columns along the slab's length, rows from its back to its
          front) from the sheet upscaled 4x;
  refine  the sheet is small (a top is about 60 x 30 px), so it is redrawn
          as the sheet paints: its colours clustered into flat regions with
          crisp, smooth borders, the broad shading put back, specks
          dropped, the sheet's baked light across the face taken out;
  calm    thin hot lines (a lava crack, a glowing vein) toned down into
          plain veins, as the no-streaks rule asks ("Avoid using these
          types of streaks everywhere, including existing hammer and
          materials and icons"); round glow stays.

top(k) returns slab k's refined top as an (H, W, 3) float image, cached in
sheet_cache/ (gitignored; rebuilt from the sheet). paint_slabs' image
recipe samples it.

    python3 tools/slabs/sheet_cut.py            # every top, and a review sheet
    python3 tools/slabs/sheet_cut.py 13 55 186  # a few, with their fits drawn
"""

from __future__ import annotations

import json
import sys
from functools import lru_cache
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi
from skimage import color as skc

HERE = Path(__file__).resolve().parent
SHEET = HERE / "reference" / "slab_sheet.png"
NAMES = HERE / "reference" / "slab_sheet_names.txt"
MATCH = HERE / "reference" / "slab_sheet_match.json"
CACHE = HERE / "sheet_cache"
OUT = HERE / "out"

# the grid: two columns of panels, two rows; a slab's cell starts 7 px left of
# and 9 px above these
ROWS = ([75, 164, 254, 343, 431], [592, 675, 761, 847, 932])
COLS = ([13, 89, 164, 238, 313, 386, 461, 534, 609, 684], [785, 861, 938, 1012, 1087, 1160, 1234, 1308, 1382, 1458])
CELL = (92, 62)
# the template top face in a cell (median of the clean fits): its back and
# front rows, and its left and right edges at each
TEMPLATE = {"y0": 9.0, "yf": 42.0, "l0": 21.6, "lf": 5.3, "r0": 83.8, "rf": 74.9}
STRAY = 3.0  # px: a fitted edge further than this from the template is replaced by it
MARGIN = 2.6  # px kept clear of the bevel round the top
SIDE = 0.05  # the right end's face, as a share of the slab's width
UP = 4  # the sheet is warped at this scale
W, H = 1024, 424  # a refined top (7.92 x 3.28 studs, as the block's top)


@lru_cache(maxsize=1)
def sheet() -> np.ndarray:
    return np.asarray(Image.open(SHEET).convert("RGB")).astype(np.float32) / 255


@lru_cache(maxsize=1)
def big() -> np.ndarray:
    s = sheet()
    return np.clip(cv2.resize(s, None, fx=UP, fy=UP, interpolation=cv2.INTER_LANCZOS4), 0, 1)


def names() -> list[str]:
    return [n for line in NAMES.read_text().splitlines() for n in line.split("|")]


def match() -> dict[int, str]:
    """Sheet index -> our material id."""
    return {int(k): v for k, v in json.loads(MATCH.read_text()).items()}


def origin(k: int) -> tuple[int, int]:
    panel, r = divmod(k, 50)
    row, col = divmod(r, 10)
    return COLS[panel % 2][col] - 7, ROWS[panel // 2][row] - 9


def _mask(k: int) -> np.ndarray | None:
    x, y = origin(k)
    c = sheet()[y : y + CELL[1], x : x + CELL[0]] * 255
    bg = np.median(c[:3].reshape(-1, 3), 0)
    m = ndi.binary_opening(np.linalg.norm(c - bg, axis=2) > 30, iterations=1)
    lab, n = ndi.label(m)
    if n == 0:
        return None
    sizes = ndi.sum(m, lab, range(1, n + 1))
    cx = np.array([ndi.center_of_mass(lab == i + 1)[1] for i in range(n)])
    score = sizes * (np.abs(cx - CELL[0] / 2) < 25)
    return ndi.binary_fill_holes(lab == 1 + int(np.argmax(score)))


def fit(k: int) -> dict[str, float]:
    """The top face in slab k's cell: y0, yf (back and front rows) and the
    left and right edges at each (l0, lf, r0, rf), in cell pixels."""
    t = dict(TEMPLATE)
    m = _mask(k)
    if m is None or m.sum() < 400:
        return t
    rows = np.flatnonzero(m.any(1))
    y0, y1 = rows[0], rows[-1]
    L = sheet()[slice(*np.add(origin(k)[1], (0, CELL[1])))][:, slice(*np.add(origin(k)[0], (0, CELL[0])))].mean(2)
    xs = np.flatnonzero(m.any(0))
    cols = slice(xs[0] + int(0.25 * (xs[-1] - xs[0])), xs[0] + int(0.7 * (xs[-1] - xs[0])))
    g = np.abs(np.diff(ndi.gaussian_filter1d(L[:, cols], 0.7, axis=0), axis=0)).mean(1)
    rr = np.arange(len(g))
    ok = (rr > y0 + 0.55 * (y1 - y0)) & (rr < y0 + 0.9 * (y1 - y0))
    if not ok.any():
        return t
    yf = rr[ok][np.argmax(g[ok])] + 1
    ys = np.arange(y0, yf)
    if len(ys) < 8:
        return t
    left = np.array([np.flatnonzero(m[y])[0] for y in ys], float)
    right = np.array([np.flatnonzero(m[y])[-1] for y in ys], float)
    mid = (ys > y0 + 0.2 * (yf - y0)) & (ys < yf - 0.15 * (yf - y0))
    la, ra = np.polyfit(ys[mid], left[mid], 1), np.polyfit(ys[mid], right[mid], 1)
    f = {"y0": float(y0), "yf": float(yf), "l0": np.polyval(la, y0), "lf": np.polyval(la, yf),
         "r0": np.polyval(ra, y0), "rf": np.polyval(ra, yf)}
    return {key: float(f[key]) if abs(f[key] - t[key]) <= STRAY else t[key] for key in t}


def _maps(k: int, w: int, h: int) -> tuple[np.ndarray, np.ndarray]:
    """Sheet coordinates (x, y) for each texel of slab k's flat top."""
    f = fit(k)
    ox, oy = origin(k)
    v = np.linspace(0, 1, h)[:, None]
    u = np.linspace(0, 1, w)[None, :]
    yy = f["y0"] + MARGIN + v * (f["yf"] - f["y0"] - 2 * MARGIN)
    s = (yy - f["y0"]) / (f["yf"] - f["y0"])
    xl = f["l0"] + s * (f["lf"] - f["l0"]) + MARGIN
    side = SIDE * (f["r0"] - f["l0"] + f["rf"] - f["lf"]) / 2
    xr = f["r0"] + s * (f["rf"] - f["r0"]) - side - MARGIN
    xx = xl + u * (xr - xl)
    return xx + ox, np.broadcast_to(yy + oy, xx.shape)


def sample(k: int, w: int = 256, h: int = 106) -> np.ndarray:
    mx, my = _maps(k, w, h)
    mx = ((mx + 0.5) * UP - 0.5).astype(np.float32)
    my = ((my + 0.5) * UP - 0.5).astype(np.float32)
    return np.clip(cv2.remap(big(), mx, my, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT), 0, 1)


def delight(img: np.ndarray) -> np.ndarray:
    """The sheet's light across the face (a slope, a vignette) taken out:
    lightness divided by its own broad trend, toward the mean."""
    L = img.mean(2)
    trend = cv2.GaussianBlur(L, (0, 0), 30)
    k = (L.mean() / np.maximum(trend, 1e-3)) ** 0.8
    return np.clip(img * k[..., None], 0, 1)


def regions(img: np.ndarray, K: int = 10, merge: float = 10.0, soft: float = 2.2, keep: float = 0.7) -> np.ndarray:
    """The image redrawn at (W, H) as flat colour regions with crisp smooth
    borders; the broad shading within each region put back (`keep` of it),
    so a gradient stays a gradient rather than steps, then the blotches
    inside each region smoothed out, its borders kept."""
    x = (np.clip(img, 0, 1) * 255).astype(np.uint8)
    x = cv2.bilateralFilter(x, 5, 25, 3)
    lab = skc.rgb2lab(x.astype(np.float32) / 255).astype(np.float32)
    h, w = lab.shape[:2]
    data = lab.reshape(-1, 3)
    crit = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 40, 0.2)
    cv2.setRNGSeed(7)
    _, lbl, cent = cv2.kmeans(data, K, None, crit, 3, cv2.KMEANS_PP_CENTERS)
    lbl = lbl.ravel()
    alive = list(range(K))
    for i in range(K):
        for j in range(i):
            if j in alive and i in alive and np.linalg.norm(cent[i] - cent[j]) < merge:
                lbl[lbl == i] = j
                alive.remove(i)
    ks = [c for c in alive if (lbl == c).any()]
    cent = np.array([data[lbl == c].mean(0) for c in ks])
    probs = []
    for c in ks:
        m = cv2.GaussianBlur((lbl == c).reshape(h, w).astype(np.float32), (0, 0), 0.6)
        m = cv2.resize(m, (W, H), interpolation=cv2.INTER_CUBIC)
        probs.append(cv2.GaussianBlur(m, (0, 0), soft))
    idx = np.stack(probs, -1).argmax(-1).astype(np.uint8)
    idx = cv2.medianBlur(cv2.medianBlur(idx, 9), 9)  # specks dropped
    flat = cv2.GaussianBlur(cent[idx].astype(np.float32), (0, 0), 0.8)
    orig = cv2.resize(lab, (W, H), interpolation=cv2.INTER_CUBIC)
    shade = cv2.GaussianBlur(orig, (0, 0), 10) - cv2.GaussianBlur(flat, (0, 0), 10)
    out = np.clip(skc.lab2rgb((flat + keep * shade).astype(np.float64)), 0, 1)
    u8 = cv2.edgePreservingFilter((out * 255).astype(np.uint8), flags=cv2.RECURS_FILTER, sigma_s=25, sigma_r=0.12)
    return u8.astype(np.float32) / 255


def calm(img: np.ndarray, width: int = 61, hot: float = 10.0, keep: float = 0.35) -> np.ndarray:
    """Lines brighter and more colourful than round them (a lava crack, a lit
    vein) toned down to `keep` of their lift. A bright patch that is round
    (a glow, a pool, a star's heart: a disc fills much of it) stays."""
    lab = skc.rgb2lab(img).astype(np.float32)
    L = lab[..., 0]
    disc = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (width, width))
    base = cv2.morphologyEx(L, cv2.MORPH_OPEN, disc)  # bright lines and small patches gone
    lift = np.clip(L - base, 0, None)
    chroma = np.hypot(lab[..., 1], lab[..., 2])
    wt = np.clip((lift - hot) / 15, 0, 1) * np.clip((chroma - 25) / 25, 0, 1)
    lab_, n = ndi.label(wt > 0.25)
    if n:
        dist = ndi.distance_transform_edt(lab_ > 0)
        idx = np.arange(1, n + 1)
        area = ndi.sum(np.ones_like(wt), lab_, idx)
        r = ndi.maximum(dist, lab_, idx)
        round_ = np.pi * r * r / np.maximum(area, 1) > 0.3
        wt[np.isin(lab_, idx[round_])] = 0
    wt = cv2.GaussianBlur(wt, (0, 0), 2.0)
    # a calmed line takes on the colour round it (a lava crack becomes a
    # deep orange vein in red rock, not a dull olive one), a little lighter
    free = cv2.GaussianBlur(1 - wt, (0, 0), 12) + 1e-4
    round_ = cv2.GaussianBlur(lab * (1 - wt)[..., None], (0, 0), 12) / free[..., None]
    target = round_.copy()
    target[..., 0] = np.minimum(L, round_[..., 0] + keep * lift)
    out = lab + (wt * (1 - keep))[..., None] * (target - lab)
    return np.clip(skc.lab2rgb(out.astype(np.float64)), 0, 1)


def refine(k: int) -> np.ndarray:
    return calm(regions(delight(sample(k))))


def top(k: int) -> np.ndarray:
    """Slab k's refined top, (H, W, 3) float, cached."""
    p = CACHE / f"{k:03d}.png"
    if p.exists() and p.stat().st_mtime > max(Path(__file__).stat().st_mtime, SHEET.stat().st_mtime):
        return np.asarray(Image.open(p).convert("RGB")).astype(np.float32) / 255
    img = refine(k)
    CACHE.mkdir(exist_ok=True)
    Image.fromarray(np.round(img * 255).astype(np.uint8)).save(p)
    return img


def _fits_picture(ks: list[int], path: Path, Z: int = 6) -> None:
    im = Image.open(SHEET).convert("RGB")
    per = 4
    out = Image.new("RGB", (per * CELL[0] * Z, ((len(ks) + per - 1) // per) * CELL[1] * Z))
    for i, k in enumerate(ks):
        mx, my = _maps(k, 64, 24)
        ox, oy = origin(k)
        c = im.crop((ox, oy, ox + CELL[0], oy + CELL[1])).resize((CELL[0] * Z, CELL[1] * Z), Image.LANCZOS)
        d = ImageDraw.Draw(c)
        ring = list(zip(mx[0], my[0])) + list(zip(mx[:, -1], my[:, -1])) + list(zip(mx[-1, ::-1], my[-1, ::-1])) \
            + list(zip(mx[::-1, 0], my[::-1, 0]))
        d.line([((a - ox) * Z, (b - oy) * Z) for a, b in ring], fill=(0, 255, 0), width=3)
        d.text((4, 4), str(k), fill=(255, 255, 0))
        out.paste(c, ((i % per) * CELL[0] * Z, (i // per) * CELL[1] * Z))
    out.resize((out.width // 2, out.height // 2)).save(path)


def main() -> None:
    OUT.mkdir(exist_ok=True)
    if len(sys.argv) > 1:
        ks = [int(a) for a in sys.argv[1:]]
        _fits_picture(ks, OUT / "sheet_fits.png")
        rows = []
        for k in ks:
            raw = np.clip(cv2.resize(sample(k), (W // 2, H // 2), interpolation=cv2.INTER_CUBIC), 0, 1)
            ref = cv2.resize(refine(k), (W // 2, H // 2), interpolation=cv2.INTER_AREA)
            rows.append(np.concatenate([raw, np.ones((H // 2, 6, 3)), ref], 1))
        pic = np.concatenate([np.concatenate([r, np.full((6, r.shape[1], 3), 0.1)], 0) for r in rows], 0)
        Image.fromarray((pic * 255).astype(np.uint8)).save(OUT / "sheet_refine.png")
        print(OUT / "sheet_fits.png", OUT / "sheet_refine.png")
        return
    tiles = []
    for k in range(200):
        tiles.append(cv2.resize(top(k), (256, 106), interpolation=cv2.INTER_AREA))
        print(k, end=" ", flush=True)
    grid = np.ones((20 * 112, 10 * 262, 3))
    for k, t in enumerate(tiles):
        r, c = divmod(k, 10)
        grid[r * 112 : r * 112 + 106, c * 262 : c * 262 + 256] = t
    Image.fromarray((grid * 255).astype(np.uint8)).save(OUT / "sheet_tops.png")
    print("\n", OUT / "sheet_tops.png")


if __name__ == "__main__":
    main()
