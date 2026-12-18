#!/usr/bin/env python3
"""Puts the promo art together from render.cjs's layers: a painted
background (the icon's blue swirl, the thumbnail's courtyard), the impact
starburst behind, the 3D layers graded and outlined in dark ink, then the
glow, twinkles and bloom in front.

    python3 tools/promo/compose.py WORK OUTDIR   # OUTDIR/icon.png, icon-512.png (and the thumbnail)

Calls (request: "Recreate this thumbnail and icon with our ingame textures
and your own visual flair as closely as possible"): the swooshes behind the
hammer are kept (the references have them; they are motion lines in the
background, not streaks on a material); the starburst and the twinkles
are the game's own effect textures (assets/textures/FxBurst, FxSparkle,
FxTwinkle, FxGlow) with a painted spiky burst behind them; no text.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import shots

TEX = ROOT / "assets" / "textures"
INK = np.array([0.07, 0.06, 0.2])  # the outline colour: a deep blue-violet, not black


# ------------------------------------------------------------------ io


def load(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGBA"), np.float32) / 255


def save(img: np.ndarray, path: Path, size: tuple[int, int] | None = None) -> None:
    im = Image.fromarray((np.clip(img[..., :3], 0, 1) * 255 + 0.5).astype(np.uint8))
    if size:
        im = im.resize(size, Image.LANCZOS)
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, optimize=True)
    print("wrote", path)


def over(dst: np.ndarray, src: np.ndarray, opacity: float = 1.0) -> np.ndarray:
    """src (straight RGBA) over dst (RGB)."""
    a = src[..., 3:4] * opacity
    return dst * (1 - a) + src[..., :3] * a


def add(dst: np.ndarray, rgb: np.ndarray, amount: float = 1.0) -> np.ndarray:
    return dst + rgb * amount


def screen(dst: np.ndarray, rgb: np.ndarray, amount: float = 1.0) -> np.ndarray:
    s = np.clip(rgb * amount, 0, 1)
    return 1 - (1 - np.clip(dst, 0, None)) * (1 - s)


def blur(a: np.ndarray, sigma: float) -> np.ndarray:
    return cv2.GaussianBlur(a, (0, 0), sigma) if sigma > 0 else a


# ------------------------------------------------------------------ grading


def _hsv(rgb):
    return cv2.cvtColor(np.clip(rgb, 0, 1).astype(np.float32), cv2.COLOR_RGB2HSV)


def _rgb(hsv):
    return cv2.cvtColor(hsv.astype(np.float32), cv2.COLOR_HSV2RGB)


def grade(rgb: np.ndarray, sat: float = 1.0, contrast: float = 1.0, lift: float = 0.0,
          shoulder: float = 1.0, purple: float = 0.0, warm: float = 0.0) -> np.ndarray:
    """Saturation, contrast round mid grey, a soft shoulder on the whites
    (the granite's near-white reads as grey stone), a deeper violet for
    the amethyst, a warmer brown for the leather."""
    out = rgb.copy()
    if shoulder < 1.0:
        lum = out @ np.array([0.299, 0.587, 0.114])
        knee = 0.62
        over_k = np.clip(lum - knee, 0, None)
        squeezed = knee + over_k * shoulder / (1 + over_k * (1 - shoulder) * 3)
        out *= (np.where(lum > knee, squeezed / np.maximum(lum, 1e-4), 1.0))[..., None]
    out = (out - 0.5) * contrast + 0.5 + lift
    hsv = _hsv(out)
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    if purple:
        m = np.clip(1 - np.abs(h - 255) / 45, 0, 1) * np.clip(s * 4, 0, 1)
        s = s * (1 + purple * m)
        v = v * (1 - 0.18 * purple * m)
        h = h + (275 - h) * 0.35 * purple * m  # toward violet, as drawn
    if warm:
        m = np.clip(1 - np.abs(h - 22) / 18, 0, 1) * np.clip(s * 3, 0, 1)
        s = s * (1 + 0.4 * warm * m)
        v = v * (1 + 0.35 * warm * m)
    hsv = np.stack([h % 360, np.clip(s * sat, 0, 1), v], -1)
    return _rgb(hsv)


# ------------------------------------------------------------------ ink


def outline(alpha: np.ndarray, width: float, soft: float = 1.0) -> np.ndarray:
    """An ink silhouette `width` px past the shape's edge."""
    r = max(1, int(round(width)))
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1))
    return np.clip(blur(cv2.dilate((alpha > 0.35).astype(np.float32), k), soft), 0, 1)


def id_edges(ids: np.ndarray, inside: np.ndarray, width: float) -> np.ndarray:
    """Ink lines where one part meets another (the id pass's colours change)."""
    c = ids[..., :3]
    gx = np.abs(np.diff(c, axis=1, append=c[:, -1:])).sum(-1)
    gy = np.abs(np.diff(c, axis=0, append=c[-1:])).sum(-1)
    e = ((gx + gy) > 0.35).astype(np.float32) * (ids[..., 3] > 0.5)
    r = max(1, int(round(width)))
    e = cv2.dilate(e, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (r, r)))
    return np.clip(blur(e, 0.8), 0, 1) * inside


def _srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def part_colour(pid: int) -> np.ndarray:
    """The id pass's colour for a part id, as render.cjs draws it (HSL in
    linear light, written out as sRGB)."""
    h, s, l = (pid * 0.6180339887) % 1, 0.9, 0.5
    q = l + s - l * s if l >= 0.5 else l * (1 + s)
    p = 2 * l - q

    def hue(t):
        t %= 1
        if t < 1 / 6:
            return p + (q - p) * 6 * t
        if t < 1 / 2:
            return q
        if t < 2 / 3:
            return p + (q - p) * (2 / 3 - t) * 6
        return p

    return _srgb(np.array([hue(h + 1 / 3), hue(h), hue(h - 1 / 3)]))


def part_mask(ids: np.ndarray, pids) -> np.ndarray:
    """Where the id pass shows any of these parts (soft at the edges)."""
    m = np.zeros(ids.shape[:2], np.float32)
    for pid in pids:
        d = np.abs(ids[..., :3] - part_colour(pid)).sum(-1)
        m = np.maximum(m, (d < 0.08).astype(np.float32))
    return blur(m * (ids[..., 3] > 0.5), 1.2)


# ------------------------------------------------------------------ painted effects


def glow(shape, centre, radius, colour, power=2.0) -> np.ndarray:
    H, W = shape
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.hypot(x - centre[0], y - centre[1]) / radius
    return np.clip(1 - d, 0, 1)[..., None] ** power * np.asarray(colour, np.float32)


def sprite(name: str, size: int, tint=(1, 1, 1), angle: float = 0.0) -> np.ndarray:
    im = Image.open(TEX / f"{name}.png").convert("RGBA").resize((size, size), Image.LANCZOS)
    if angle:
        im = im.rotate(angle, Image.BICUBIC)
    a = np.asarray(im, np.float32) / 255
    a[..., :3] *= np.asarray(tint, np.float32)
    return a


def stamp(dst: np.ndarray, spr: np.ndarray, centre, amount=1.0, mode="add") -> np.ndarray:
    H, W = dst.shape[:2]
    h, w = spr.shape[:2]
    x0, y0 = int(round(centre[0] - w / 2)), int(round(centre[1] - h / 2))
    xa, ya, xb, yb = max(0, x0), max(0, y0), min(W, x0 + w), min(H, y0 + h)
    if xa >= xb or ya >= yb:
        return dst
    s = spr[ya - y0:yb - y0, xa - x0:xb - x0]
    out = dst.copy()
    if mode == "add":
        out[ya:yb, xa:xb] += s[..., :3] * s[..., 3:4] * amount
    else:
        a = s[..., 3:4] * amount
        out[ya:yb, xa:xb] = out[ya:yb, xa:xb] * (1 - a) + s[..., :3] * a
    return out


def polygon_mask(shape, pts, ss: int = 1) -> np.ndarray:
    m = np.zeros(shape, np.uint8)
    cv2.fillPoly(m, [np.round(np.asarray(pts) * 16).astype(np.int32)], 255, cv2.LINE_AA, shift=4)
    return m.astype(np.float32) / 255


def starburst(shape, centre, r_in, r_out, spikes, seed, squash=1.0, turn=0.0) -> tuple[np.ndarray, np.ndarray]:
    """A comic impact burst: `spikes` points of uneven length round a
    centre. Returns its mask and its distance from the centre (0..1 of its
    reach) for shading."""
    rng = np.random.default_rng(seed)
    pts = []
    for i in range(spikes):
        a0 = turn + 2 * np.pi * i / spikes
        da = 2 * np.pi / spikes
        tip = a0 + rng.uniform(-0.2, 0.2) * da
        valley = a0 + da / 2 + rng.uniform(-0.1, 0.1) * da
        rt = r_out * rng.uniform(0.55, 1.0) ** 1.3
        rv = r_in * rng.uniform(0.85, 1.15)
        pts.append((centre[0] + rt * np.cos(tip), centre[1] + rt * np.sin(tip) * squash))
        pts.append((centre[0] + rv * np.cos(valley), centre[1] + rv * np.sin(valley) * squash))
    m = polygon_mask(shape, pts)
    H, W = shape
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.hypot(x - centre[0], (y - centre[1]) / squash) / r_out
    return m, d


def shard(shape, base, tip, width) -> tuple[np.ndarray, np.ndarray]:
    """A flying sliver: a long thin kite from base to tip. Mask and the
    share along it (0 base, 1 tip)."""
    base, tip = np.asarray(base, float), np.asarray(tip, float)
    d = tip - base
    n = np.array([-d[1], d[0]]) / np.linalg.norm(d)
    mid = base + d * 0.3
    pts = [base, mid + n * width / 2, tip, mid - n * width / 2]
    m = polygon_mask(shape, pts)
    H, W = shape
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    t = np.clip(((x - base[0]) * d[0] + (y - base[1]) * d[1]) / (d @ d), 0, 1)
    return m, t


def stroke(layer: np.ndarray, pts: np.ndarray, width: float, colour, alpha: float = 1.0) -> None:
    """A tapered brush stroke along pts, painted (max) into layer (H, W, 4)."""
    H, W = layer.shape[:2]
    m = np.zeros((H, W), np.uint8)
    k = len(pts)
    for i in range(k - 1):
        t = i / (k - 1)
        w = max(1, int(round(width * np.sin(np.pi * t) ** 0.8)))
        a = int(255 * alpha * np.sin(np.pi * min(1.0, t * 1.15)) ** 0.6)
        p0 = tuple(int(v) for v in np.round(pts[i] * 4))
        p1 = tuple(int(v) for v in np.round(pts[i + 1] * 4))
        cv2.line(m, p0, p1, a, w, cv2.LINE_AA, shift=2)
    mm = m.astype(np.float32) / 255
    layer[..., :3] = np.where(mm[..., None] > layer[..., 3:4], np.asarray(colour, np.float32), layer[..., :3])
    layer[..., 3] = np.maximum(layer[..., 3], mm)


def swirl_streaks(shape, centre, seed, count, radii, colours, width, arc=(0.5, 1.3), spin=1.0, squash=0.8,
                  avoid=None) -> np.ndarray:
    """Curved light streaks wheeling round a centre (the references' swooshes)."""
    rng = np.random.default_rng(seed)
    H, W = shape
    layer = np.zeros((H, W, 4), np.float32)
    for _ in range(count):
        r = rng.uniform(*radii)
        a0 = rng.uniform(0, 2 * np.pi)
        if avoid is not None and avoid[0] <= (a0 % (2 * np.pi)) <= avoid[1]:
            continue
        span = rng.uniform(*arc) * spin
        t = np.linspace(0, 1, 60)
        a = a0 + span * t
        rr = r * (1 + 0.25 * t * rng.uniform(-1, 1))
        pts = np.stack([centre[0] + rr * np.cos(a), centre[1] + rr * np.sin(a) * squash], -1)
        c = colours[rng.integers(len(colours))]
        stroke(layer, pts, width * rng.uniform(0.4, 1.0), c, rng.uniform(0.5, 1.0))
    return layer


def bloom(img: np.ndarray, threshold: float, sigma: float, amount: float) -> np.ndarray:
    lum = img @ np.array([0.299, 0.587, 0.114])
    hi = img * np.clip((lum - threshold) / (1 - threshold), 0, 1)[..., None]
    return img + blur(hi, sigma) * amount


def vignette(img: np.ndarray, strength: float, colour=(0.02, 0.03, 0.12)) -> np.ndarray:
    H, W = img.shape[:2]
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.hypot((x - W / 2) / (W / 2), (y - H / 2) / (H / 2)) / np.sqrt(2)
    v = np.clip((d - 0.45) / 0.55, 0, 1) ** 1.6 * strength
    return img * (1 - v[..., None]) + np.asarray(colour) * v[..., None]


# ------------------------------------------------------------------ the icon


def icon(work: Path, out: Path) -> None:
    job = json.loads((work / "job.json").read_text())
    shot = next(s for s in job["shots"] if s["name"] == "icon")
    L = {n: load(work / "out" / f"icon-{n}.png") for n in ("slab", "fg", "id")}
    H, W = L["fg"].shape[:2]
    S = W / 1024  # px per icon px at 1024
    px = lambda p: shots.project(p, shot["camera"], W / H) * np.array([W, H])
    strike = px(shot["keys"]["strike"])
    entry = px(shot["keys"]["entry"])

    # background: a deep blue, bright round the blow
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    d = np.hypot(x - strike[0], (y - strike[1]) * 0.9) / (W * 0.85)
    deep, mid, bright = np.array([0.05, 0.16, 0.55]), np.array([0.1, 0.45, 0.95]), np.array([0.35, 0.85, 1.0])
    t = np.clip(d, 0, 1)[..., None]
    img = np.where(t < 0.35, bright + (mid - bright) * (t / 0.35), mid + (deep - mid) * ((t - 0.35) / 0.65))
    img = img.astype(np.float32)
    # swooshes wheeling round the blow: cyan and white, a few gold
    sw = swirl_streaks((H, W), strike, 7, 80, (160 * S, 760 * S),
                       [(0.55, 0.95, 1.0), (0.85, 1.0, 1.0), (0.4, 0.8, 1.0)], 26 * S, spin=-1.0)
    img = over(img, sw, 0.6)
    img = add(img, blur(sw[..., :3] * sw[..., 3:4], 14 * S), 0.6)
    gold = swirl_streaks((H, W), strike, 11, 9, (300 * S, 620 * S), [(1.0, 0.85, 0.35), (1.0, 0.95, 0.6)],
                         12 * S, arc=(0.25, 0.55), spin=-1.0, avoid=(0.2, 2.6))
    img = over(img, gold, 0.8)
    img = add(img, blur(gold[..., :3] * gold[..., 3:4], 8 * S), 0.5)
    img = vignette(img, 0.45)

    # flying slivers of gold light, inked
    for base, tip, wdt in [((560, 610), (730, 470), 40), ((330, 740), (120, 700), 34), ((640, 760), (790, 830), 26),
                           ((470, 520), (420, 330), 22)]:
        b = strike + (np.array(base) - np.array([460, 680])) * S
        tp = strike + (np.array(tip) - np.array([460, 680])) * S
        sm, st = shard((H, W), b, tp, wdt * S)
        ink = outline(sm, 3 * S)
        img = img * (1 - ink[..., None] * 0.85) + INK * ink[..., None] * 0.85
        col = np.array([1.0, 0.78, 0.2]) + (np.array([1.0, 0.45, 0.05]) - np.array([1.0, 0.78, 0.2])) * st[..., None]
        img = img * (1 - sm[..., None]) + col * sm[..., None]

    # the slab: deeper violet, inked, a hole where the nail goes in
    slab = L["slab"].copy()
    slab[..., :3] = grade(slab[..., :3], sat=1.25, contrast=1.12, purple=0.9)
    ink = outline(slab[..., 3], 5 * S)
    img = img * (1 - ink[..., None]) + INK * ink[..., None]
    img = over(img, slab)
    # its far edge catches the light
    a = slab[..., 3]
    top_edge = np.clip(np.diff(a, axis=0, prepend=a[:1]), 0, 1)
    rim = blur(cv2.dilate(top_edge, np.ones((3, 3), np.uint8)), 2.5 * S)
    rim = np.clip(rim * 3, 0, 1) * a
    img = add(img, rim[..., None] * np.array([0.9, 0.55, 1.0]), 0.6)

    # the burst behind the blow, over the slab's far edge as drawn
    m, dd = starburst((H, W), strike, 150 * S, 470 * S, 16, 3, squash=0.92, turn=0.15)
    core = np.array([1.0, 1.0, 0.85])
    yellow = np.array([1.0, 0.92, 0.12])
    orange = np.array([1.0, 0.6, 0.06])
    tt = np.clip(dd, 0, 1)[..., None]
    burst = np.where(tt < 0.3, core + (yellow - core) * (tt / 0.3),
                     yellow + (orange - yellow) * np.clip((tt - 0.3) / 0.7, 0, 1) ** 1.5)
    img = add(img, blur(m[..., None] * yellow, 30 * S), 0.45)
    img = img * (1 - m[..., None]) + burst * m[..., None]
    img = stamp(img, sprite("FxBurst", int(820 * S)), strike, 1.0)
    # the hole the nail goes into, over the burst's lower spikes
    ring = [px((0.26 * np.cos(q), 0.0, 0.26 * np.sin(q))) for q in np.linspace(0, 2 * np.pi, 48, endpoint=False)]
    hole = blur(polygon_mask((H, W), ring), 4 * S) * a
    img = img * (1 - 0.85 * hole[..., None]) + np.array([0.08, 0.02, 0.15]) * 0.85 * hole[..., None]

    # the hammer and the nail: graded, inked
    fg = L["fg"].copy()
    fg[..., :3] = grade(fg[..., :3], sat=1.3, contrast=1.12, shoulder=0.45, purple=1.0, warm=0.8)
    # the granite a mid grey with a lilac cast, as drawn; the nail polished brighter
    head = part_mask(L["id"], [10])[..., None]
    fg[..., :3] = fg[..., :3] * (1 - head) + (fg[..., :3] * 0.74 * np.array([1.0, 0.97, 1.05])) * head
    nl = part_mask(L["id"], [20])[..., None]
    fg[..., :3] = fg[..., :3] * (1 - nl) + np.clip((fg[..., :3] - 0.5) * 1.25 + 0.6, 0, 1) * nl
    ink = outline(fg[..., 3], 6 * S)
    img = img * (1 - ink[..., None]) + INK * ink[..., None]
    img = over(img, fg)
    lines = id_edges(L["id"], fg[..., 3] > 0.5, 2.2 * S)
    img = img * (1 - 0.6 * lines[..., None]) + INK * 0.6 * lines[..., None]

    # the blow: a hot glow where the hammer meets the nail, twinkles
    img = add(img, glow((H, W), strike, 220 * S, (1.0, 0.85, 0.35), 2.2), 0.9)
    img = add(img, glow((H, W), strike, 70 * S, (1.0, 1.0, 0.9), 1.5), 0.9)
    for (dx, dy), size, name in [((-150, -50), 150, "FxSparkle"), ((160, -10), 120, "FxTwinkle"),
                                 ((40, 120), 90, "FxSparkle"), ((-60, 150), 70, "FxTwinkle")]:
        img = stamp(img, sprite(name, int(size * S)), strike + np.array([dx, dy]) * S, 1.0)
    for (fx, fy), size in [((0.13, 0.23), 130), ((0.95, 0.06), 110), ((0.57, 0.32), 80)]:
        img = stamp(img, sprite("FxTwinkle", int(size * S)), np.array([fx * W, fy * H]), 0.9)

    img = bloom(img, 0.75, 18 * S, 0.35)
    img = np.clip(img, 0, 1)
    save(img, out / "icon.png", (1024, 1024))
    save(img, out / "icon-512.png", (512, 512))
    del entry


# ------------------------------------------------------------------ the thumbnail


def trail(layer: np.ndarray, pts: np.ndarray, width: float, colour, alpha: float = 1.0, taper: float = 0.8) -> None:
    """A swing trail along pts: thickest at its start (the hammer), thinning
    and fading to its end. Painted (max) into layer (H, W, 4)."""
    H, W = layer.shape[:2]
    m = np.zeros((H, W), np.uint8)
    k = len(pts)
    for i in range(k - 1):
        t = i / (k - 1)
        w = max(1, int(round(width * (1 - t) ** taper * min(1.0, 0.35 + t * 8))))
        a = int(255 * alpha * (1 - t) ** 0.5)
        p0 = tuple(int(v) for v in np.round(pts[i] * 4))
        p1 = tuple(int(v) for v in np.round(pts[i + 1] * 4))
        cv2.line(m, p0, p1, a, w, cv2.LINE_AA, shift=2)
    mm = m.astype(np.float32) / 255
    layer[..., :3] = np.where(mm[..., None] > layer[..., 3:4], np.asarray(colour, np.float32), layer[..., :3])
    layer[..., 3] = np.maximum(layer[..., 3], mm)


def rays(shape, centre, count, r0, r1, width, seed, spread=(0, 2 * np.pi)) -> np.ndarray:
    """Thin spikes of light radiating from a centre (the blow's sparks)."""
    rng = np.random.default_rng(seed)
    m = np.zeros(shape, np.uint8)
    polys = []
    for _ in range(count):
        a = rng.uniform(*spread)
        r_a = r0 * rng.uniform(0.6, 1.2)
        r_b = r1 * rng.uniform(0.35, 1.0)
        w = width * rng.uniform(0.4, 1.0)
        d = np.array([np.cos(a), np.sin(a)])
        n = np.array([-d[1], d[0]])
        base = np.asarray(centre) + d * r_a
        tip = np.asarray(centre) + d * r_b
        mid = base + (tip - base) * 0.25
        polys.append(np.round(np.array([base, mid + n * w / 2, tip, mid - n * w / 2]) * 16).astype(np.int32))
    cv2.fillPoly(m, polys, 255, cv2.LINE_AA, shift=4)
    return m.astype(np.float32) / 255


def gem(img: np.ndarray, centre, size: float, angle: float, ink_w: float, stretch: float = 1.5) -> np.ndarray:
    """A flying amethyst chip: a faceted crystal lit from the upper left,
    inked, with a glint."""
    H, W = img.shape[:2]
    c = np.asarray(centre, float)
    ca, sa = np.cos(angle), np.sin(angle)
    rotm = np.array([[ca, -sa], [sa, ca]])
    outline_pts = np.array([(0, -1.0 * stretch), (0.72, -0.45), (0.8, 0.35), (0, 1.0 * stretch * 0.8),
                            (-0.78, 0.4), (-0.7, -0.5)]) * size
    pts = outline_pts @ rotm.T + c
    core = np.array([-0.12, -0.2]) * size @ rotm.T + c
    x0, y0 = np.floor(pts.min(0) - ink_w * 3).astype(int)
    x1, y1 = np.ceil(pts.max(0) + ink_w * 3).astype(int)
    x0, y0, x1, y1 = max(0, x0), max(0, y0), min(W, x1), min(H, y1)
    if x0 >= x1 or y0 >= y1:
        return img
    shape = (y1 - y0, x1 - x0)
    off = np.array([x0, y0])
    sil = polygon_mask(shape, pts - off)
    ink = outline(sil, ink_w)
    out = img.copy()
    crop = out[y0:y1, x0:x1]
    crop[:] = crop * (1 - ink[..., None]) + INK * ink[..., None]
    light = np.array([-0.55, -0.83])
    dark, mid, bright = np.array([0.28, 0.05, 0.5]), np.array([0.55, 0.2, 0.9]), np.array([0.9, 0.7, 1.0])
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        m = polygon_mask(shape, np.array([core, a, b]) - off)
        nrm = (a + b) / 2 - core
        t = (nrm @ light / (np.linalg.norm(nrm) + 1e-6) + 1) / 2
        col = dark + (mid - dark) * min(1, t * 1.6) + (bright - mid) * max(0, t - 0.62) * 2.6
        crop[:] = crop * (1 - m[..., None]) + col * m[..., None]
    lines = np.zeros(shape, np.uint8)
    for q in pts:
        cv2.line(lines, tuple(np.round((core - off) * 4).astype(int)), tuple(np.round((q - off) * 4).astype(int)), 255,
                 max(1, int(ink_w * 0.35)), cv2.LINE_AA, shift=2)
    ln = lines.astype(np.float32)[..., None] / 255 * sil[..., None]
    crop[:] = crop * (1 - 0.45 * ln) + np.array([0.95, 0.85, 1.0]) * 0.45 * ln
    out[y0:y1, x0:x1] = crop
    return stamp(out, sprite("FxTwinkle", int(size * 1.6)), pts[0] + (core - pts[0]) * 0.25, 0.8)


def thumbnail(work: Path, out: Path) -> None:
    job = json.loads((work / "job.json").read_text())
    shot = next(s for s in job["shots"] if s["name"] == "thumb")
    L = {n: load(work / "out" / f"thumb-{n}.png") for n in ("slab", "fg", "id")}
    H, W = L["fg"].shape[:2]
    S = W / 1920  # px per thumbnail px at 1920
    px = lambda p: shots.project(p, shot["camera"], W / H) * np.array([W, H])
    k = shot["keys"]
    strike, hand = px(k["strike"]), px(k["hand"])

    # the courtyard behind, from the Future-look renderer, its sky the game's painted one
    court = load(work / "court" / "thumb.png")[..., :3]
    court = cv2.resize(court, (W, H), interpolation=cv2.INTER_AREA)
    albedo = cv2.resize(load(work / "court" / "thumb-albedo.png")[..., :3], (W, H), interpolation=cv2.INTER_NEAREST)
    sky_m = blur((albedo.max(-1) < 2.5 / 255).astype(np.float32), 1.5 * S)
    bd = load(TEX / "Backdrop.png")[..., :3]
    s_ = 2.05 * H / 1080
    bw, bh = int(bd.shape[1] * s_), int(bd.shape[0] * s_)
    bd = cv2.resize(bd, (bw, bh), interpolation=cv2.INTER_CUBIC)
    sky = np.zeros((H, W, 3), np.float32)
    top = int(650 * H / 1080 - 345 * s_)
    x0 = (W - bw) // 2
    ya, yb = max(0, top), min(H, top + bh)
    sky[ya:yb] = bd[ya - top:yb - top, -x0:-x0 + W]
    sky[:ya] = bd[0, -x0:-x0 + W][None]
    court = court * (1 - sky_m[..., None]) + sky * sky_m[..., None]
    court = np.clip(court, 0, 1) ** 0.82  # the courtyard's shade opened up, as the reference is sunlit
    court = grade(court, sat=1.35, contrast=1.08, lift=0.03, warm=0.6)
    court = court * np.array([1.2, 1.1, 0.98]) + 0.03  # golden afternoon, brighter than the game's dusk
    img = blur(court, 4.5 * S).astype(np.float32)
    # a warm haze round the blow and the forge on the left
    img = add(img, glow((H, W), strike, 900 * S, (0.55, 0.32, 0.08), 1.6), 0.55)
    img = add(img, glow((H, W), (0.12 * W, 0.5 * H), 700 * S, (0.6, 0.3, 0.08), 1.8), 0.6)

    # the swing's trail: gold and orange arcs from the head's back, over the avatar, as drawn
    centre = np.array([0.66 * W, 0.97 * H])
    start = np.array([0.455 * W, 0.15 * H])
    R = np.linalg.norm(start - centre)
    a_head = np.arctan2(start[1] - centre[1], start[0] - centre[0])
    sw = np.zeros((H, W, 4), np.float32)
    rng = np.random.default_rng(5)
    for j, (rr, span, wdt, col) in enumerate([(1.0, 1.0, 64, (1.0, 0.6, 0.12)), (0.94, 0.95, 54, (1.0, 0.8, 0.2)),
                                              (0.88, 0.88, 42, (1.0, 0.94, 0.5)), (0.83, 0.75, 28, (1.0, 0.98, 0.85)),
                                              (1.07, 0.7, 14, (1.0, 0.45, 0.1)), (0.77, 0.5, 10, (1.0, 0.7, 0.2))]):
        t = np.linspace(0, 1, 90)
        a = a_head + span * t
        r = R * rr * (1 - 0.06 * t)
        pts = np.stack([centre[0] + r * np.cos(a), centre[1] + r * np.sin(a)], -1)
        trail(sw, pts, wdt * S, col, 0.95)
    for _ in range(14):  # thin speed streaks
        rr = rng.uniform(0.65, 1.2)
        a0 = a_head + rng.uniform(0.1, 0.6)
        span = rng.uniform(0.2, 0.45)
        t = np.linspace(0, 1, 40)
        a = a0 + span * t
        pts = np.stack([centre[0] + R * rr * np.cos(a), centre[1] + R * rr * np.sin(a)], -1)
        trail(sw, pts, rng.uniform(4, 9) * S, (1.0, rng.uniform(0.45, 0.8), 0.15), 0.8, 0.5)
    img = add(img, blur(sw[..., :3] * sw[..., 3:4], 22 * S), 0.7)
    img = over(img, sw, 0.92)

    # the slab: deep violet, inked, its far edge catching the light
    slab = L["slab"].copy()
    slab[..., :3] = grade(slab[..., :3], sat=1.45, contrast=1.25, purple=1.0)
    slab[..., :3] = slab[..., :3] * 0.8
    ink = outline(slab[..., 3], 4 * S)
    img = img * (1 - ink[..., None]) + INK * ink[..., None]
    img = over(img, slab)
    a = slab[..., 3]
    top_edge = np.clip(np.diff(a, axis=0, prepend=a[:1]), 0, 1)
    rim = np.clip(blur(cv2.dilate(top_edge, np.ones((3, 3), np.uint8)), 2.5 * S) * 3, 0, 1) * a
    img = add(img, rim[..., None] * np.array([0.9, 0.55, 1.0]), 0.5)
    entry = px(k["entry"])
    img = add(img, glow((H, W), entry, 260 * S, (0.75, 0.35, 1.0), 2.0) * a[..., None], 0.5)

    # the blow: a white-hot core and spikes of gold light over the slab, behind the hammer
    sp = rays((H, W), strike, 46, 20 * S, 520 * S, 22 * S, 9)
    d = np.hypot(*(np.mgrid[0:H, 0:W][::-1].astype(np.float32) - strike[:, None, None])) / (520 * S)
    col = np.where(d[..., None] < 0.25, np.array([1.0, 1.0, 0.85]), np.array([1.0, 0.85, 0.25]))
    col = col + (np.array([1.0, 0.5, 0.08]) - col) * np.clip((d[..., None] - 0.25) / 0.75, 0, 1)
    img = add(img, blur(sp[..., None] * np.array([1.0, 0.75, 0.2]), 10 * S), 0.6)
    img = img * (1 - sp[..., None]) + col * sp[..., None]
    img = add(img, glow((H, W), strike, 320 * S, (1.0, 0.8, 0.3), 2.0), 0.9)
    img = stamp(img, sprite("FxBurst", int(560 * S)), strike, 1.0)

    # the hammer, the nail and the avatar: graded, inked
    fg = L["fg"].copy()
    fg[..., :3] = grade(fg[..., :3], sat=1.25, contrast=1.1, shoulder=0.5, purple=1.0, warm=0.5)
    head = part_mask(L["id"], [10])[..., None]
    fg[..., :3] = fg[..., :3] * (1 - head) + (fg[..., :3] * 0.7 * np.array([1.0, 0.97, 1.04])) * head
    nl = part_mask(L["id"], [20])[..., None]
    fg[..., :3] = fg[..., :3] * (1 - nl) + np.clip((fg[..., :3] - 0.5) * 1.2 + 0.58, 0, 1) * nl
    skin = part_mask(L["id"], [71, 79, 80])[..., None]
    fg[..., :3] = fg[..., :3] * (1 - skin) + grade(fg[..., :3], sat=1.6, contrast=1.05) * 0.95 * skin
    # the leather a warm brown, the hair chestnut (the warm grade pushed both to orange)
    leather = part_mask(L["id"], [81, 82, 83, 85, 89, 91, 73])[..., None]
    fg[..., :3] = fg[..., :3] * (1 - leather) + grade(L["fg"][..., :3], sat=1.05, contrast=1.12) * 0.92 * leather
    hair = part_mask(L["id"], [72])[..., None]
    fg[..., :3] = fg[..., :3] * (1 - hair) + grade(L["fg"][..., :3], sat=1.1, contrast=1.15) * 0.85 * hair
    ink = outline(fg[..., 3], 5 * S)
    img = img * (1 - ink[..., None]) + INK * ink[..., None]
    img = over(img, fg)
    lines = id_edges(L["id"], fg[..., 3] > 0.5, 2.6 * S)
    img = img * (1 - 0.65 * lines[..., None]) + INK * 0.65 * lines[..., None]

    # in front: the hot spot, sparks, twinkles and chips of amethyst flying off
    img = add(img, glow((H, W), strike, 120 * S, (1.0, 0.95, 0.75), 1.8), 0.45)
    front = rays((H, W), strike, 16, 160 * S, 430 * S, 9 * S, 21, spread=(0.3, 2.9))
    img = add(img, blur(front[..., None] * np.array([1.0, 0.7, 0.2]), 5 * S), 0.8)
    img = img * (1 - front[..., None]) + np.array([1.0, 0.92, 0.5]) * front[..., None]
    for (dx, dy), size, name in [((-170, -90), 130, "FxSparkle"), ((150, -30), 100, "FxTwinkle"),
                                 ((60, 140), 80, "FxSparkle"), ((-90, 160), 60, "FxTwinkle"),
                                 ((-300, 60), 70, "FxTwinkle")]:
        img = stamp(img, sprite(name, int(size * S)), strike + np.array([dx, dy]) * S, 1.0)
    for (dx, dy), size, ang in [((-250, -170), 34, 0.5), ((-280, 10), 46, -0.35), ((110, 200), 24, 0.9),
                                ((230, 170), 30, -0.6), ((-130, -330), 18, 0.2), ((-60, 250), 20, 1.3)]:
        img = gem(img, strike + np.array([dx, dy]) * S, size * S, ang, 3.5 * S)
    for (fx, fy), size in [((0.04, 0.08), 90), ((0.56, 0.12), 70), ((0.97, 0.62), 80)]:
        img = stamp(img, sprite("FxTwinkle", int(size * S)), np.array([fx * W, fy * H]), 0.8)

    img = bloom(img, 0.78, 16 * S, 0.3)
    img = vignette(img, 0.35, (0.12, 0.06, 0.02))
    img = np.clip(img, 0, 1)
    save(img, out / "thumbnail.png", (1920, 1080))
    del hand


def main() -> None:
    work, out = Path(sys.argv[1]), Path(sys.argv[2])
    which = sys.argv[3:] or ["icon", "thumb"]
    if "icon" in which:
        icon(work, out)
    if "thumb" in which:
        thumbnail(work, out)


if __name__ == "__main__":
    main()
