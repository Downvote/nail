#!/usr/bin/env python3
"""Make the six forge themes' backdrops from free-licensed photos: the view
over the courtyard wall that a theme upgrade (Config.THEMES) puts behind
your bench in place of assets/textures/Backdrop.png.

Every picture comes from a free source (SOURCES, with its licence and
credit): five 360-degree panoramas from Poly Haven (CC0) and a U.S.
Geological Survey photo (public domain). A panorama is reprojected as the
game's bench camera would see it through the gate, a flat photo is scaled
and placed, and each gets a light colour grade.

Then a cartoon pass (toon()) makes the photo sit with the courtyard's
cartoon look: grain smoothed into big shapes, one colour per shape, soft
cel-shaded light, bolder hues and coloured shadows. Day skies are swapped
for the game's own cartoon sky (gradient and clouds from
assets/textures/Backdrop.png); night skies get a clean gradient, the
photo's moon as a clean disc and its brightest stars as clean dots.

Each sheet is 1024x384 like the stock one: 184x69 studs standing 78 studs
behind the bench, its row 0 at y = 63 and the courtyard's ground (y = 0) at
row 350.6. The bench camera (tools/courtyard/look.py, VIEWS["game"]) has its
eye at (0, 4.69, 12.1) and looks level down -Z, so the sheet's horizon is
row 324.5 and the far wall hides everything below row ~350. Through the gap
between the roofs it sees about columns 285-729 at the top of the screen and
455-568 at the gate.

    python3 tools/workshop/backdrops.py              # out/themes/Backdrop<Theme>.png
    python3 tools/workshop/backdrops.py --only Frost
    python3 tools/workshop/backdrops.py --preview RENDER.png
        # also out/themes/preview.png: each backdrop put in the sky of a
        # game-view render (props.py's preview, whose sky is flat blue)

Downloads go to out/sources/ (gitignored). A panorama's full-size JPG
(50-70 MB) is decoded at a quarter size and kept as a 4096-wide copy; the
original is deleted. Needs numpy, Pillow and OpenCV (cv2).
"""

from __future__ import annotations

import argparse
import math
import os
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageFilter

HERE = Path(__file__).resolve().parent
OUT = HERE / "out" / "themes"
SOURCES_DIR = HERE / "out" / "sources"
AGENT = "NailBackdrops/1.0"

# the sheet, in studs, and the bench camera
W, H = 1024, 384
SHEET_W, SHEET_H, SHEET_TOP = 184.0, 69.0, 63.0
EYE = (0.0, 4.69, 12.1)
PLANE_Z = -78.0
DEPTH = EYE[2] - PLANE_Z  # 90.1 studs from the eye to the sheet
HORIZON = (SHEET_TOP - EYE[1]) / SHEET_H * H  # row 324.5
SKY = (140, 189, 237)  # the flat sky of props.py's preview renders
FOVY = 48.71

PH = "https://dl.polyhaven.org/file/ph-assets/HDRIs/extra/Tonemapped%20JPG/{}.jpg"


@dataclass
class Grade:
    """A light grade, applied in that order: exposure (x, in linear light),
    white balance (per channel x, linear), saturation (1 = as shot),
    contrast round mid grey (0 = none), lift of the blacks. `keep` > 0 keeps
    pixels brighter than it (a moon, a sun) as they were."""

    exposure: float = 1.0
    balance: tuple[float, float, float] = (1.0, 1.0, 1.0)
    saturation: float = 1.0
    contrast: float = 0.0
    lift: float = 0.0
    keep: float = 0.0


@dataclass
class Sky:
    """A clean cartoon sky put where the photo's sky was: a vertical gradient
    (top, two thirds of the way down, at the horizon; 0-255 RGB) and, over
    it, `clouds` (0-1) of the clouds of the game's own sky
    (assets/textures/Backdrop.png), so day themes share the courtyard's sky.

    The photo's sky is found as the bright, calm (or pale, grey-white) area
    joined to the top edge: min_light and max_chroma set what counts, calm
    how much grain is allowed, and pixels brighter than keep (a moon) stay."""

    top: tuple[int, int, int]
    mid: tuple[int, int, int]
    horizon: tuple[int, int, int]
    clouds: float = 0.0
    min_light: float = 0.42
    max_chroma: float = 1.0
    calm: float = 0.035
    keep: float = 2.0


@dataclass
class Toon:
    """The cartoon pass that makes a photo sit with the courtyard's look
    (see toon()). Sizes are in final sheet pixels.

    smooth:   how far edge-preserving smoothing reaches (flattens leaves,
              grass and rock grain into big shapes)
    bands:    lightness steps (cel shading); soft is how wide the step
              edges are (0-1) and detail how much shading is kept inside one
    gamma:    lightness curve (< 1 opens the shadows, as the courtyard's
              soft painted light does)
    pop:      colour boost (chroma x)
    hue:      (from, to) hue pairs in degrees (LCh) that the hues are
              bent through, e.g. dull olive-brown leaves to orange
    lift:     lift of the blacks
    shade:    a colour (0-255 RGB) the shadows take the hue of, by
              shade_amount (0-1) below lightness `dark`: the courtyard's
              shadows are coloured, not grey
    sky:      a cartoon sky in place of the photo's (None keeps it)
    moon:     redraw the photo's moon as a clean disc with a soft glow
    stars:    redraw this many of the photo's brightest point lights as
              clean round stars (the brightest few as twinkles), star_size x"""

    smooth: float = 14.0
    bands: int = 5
    soft: float = 0.25
    detail: float = 0.15
    gamma: float = 0.8
    pop: float = 1.8
    hue: tuple[tuple[float, float], ...] = ()
    lift: float = 0.0
    shade: tuple[int, int, int] | None = None
    shade_amount: float = 0.0
    dark: float = 60.0
    sky: Sky | None = None
    moon: bool = False
    stars: int = 0
    star_size: float = 1.0


@dataclass
class Source:
    theme: str
    title: str
    kind: str  # "pano" (equirectangular, 2:1) or "photo" (a flat picture)
    url: str
    page: str
    licence: str
    credit: str
    # pano: the panorama's u (0-1, left to right) the gate looks at, how
    # many degrees its horizon is lifted, and a zoom (>1 narrows the view)
    yaw: float = 0.5
    lift: float = 0.0
    zoom: float = 1.0
    # photo: its point (u, v, 0-1) put at sheet (column, row), and how many
    # sheet pixels one photo pixel spans; outside it fades to its rim colour
    anchor: tuple[float, float] = (0.5, 0.5)
    at: tuple[float, float] = (512.0, HORIZON)
    scale: float = 0.25
    grade: Grade = field(default_factory=Grade)
    toon: Toon = field(default_factory=Toon)


SOURCES: list[Source] = [
    Source(
        theme="Ember",
        title="Eilenriede Park (autumn tree line at sunset)",
        kind="pano",
        url=PH.format("eilenriede_park"),
        page="https://polyhaven.com/a/eilenriede_park",
        licence="CC0",
        credit="Greg Zaal / Poly Haven",
        yaw=0.66,
        lift=-0.5,
        zoom=0.6,
        grade=Grade(exposure=1.05, balance=(1.14, 1.0, 0.8), saturation=1.15, contrast=0.05),
        toon=Toon(
            gamma=0.7,
            pop=2.2,
            # dull leaves to orange and amber, olive grass to green
            hue=((0, 15), (50, 40), (75, 58), (92, 95), (130, 125)),
            shade=(120, 40, 40),
            shade_amount=0.4,
            sky=Sky(top=(60, 136, 236), mid=(102, 179, 251), horizon=(250, 214, 170), clouds=0.9, max_chroma=0.16),
        ),
    ),
    Source(
        theme="Moonlit",
        title="Moonlit Golf (full moon over a tree line)",
        kind="pano",
        url=PH.format("moonlit_golf"),
        page="https://polyhaven.com/a/moonlit_golf",
        licence="CC0",
        credit="Greg Zaal / Poly Haven",
        yaw=0.565,
        lift=0.0,
        zoom=0.55,
        grade=Grade(exposure=0.8, balance=(0.85, 0.92, 1.12), saturation=0.9, contrast=0.05, keep=0.9),
        toon=Toon(
            gamma=0.9,
            pop=1.3,
            lift=0.02,
            shade=(20, 45, 80),
            shade_amount=0.7,
            sky=Sky(top=(14, 22, 62), mid=(36, 56, 122), horizon=(92, 112, 170), min_light=0.05, calm=0.05),
            moon=True,
            stars=70,
            star_size=0.8,
        ),
    ),
    Source(
        theme="Volcano",
        title="Kilauea summit, episode 58 lava fountain (Dec 2026)",
        kind="photo",
        url=(
            "https://d9-wret.s3.us-west-2.amazonaws.com/assets/palladium/production/"
            "s3fs-public/media/images/4_multimediaFile-4809.jpg"
        ),
        page="https://www.usgs.gov/media/images/episode-58-lava-fountaining-kilauea-summit-2",
        licence="Public domain (U.S. Geological Survey)",
        credit="USGS photo by M. Patrick",
        anchor=(0.622, 0.775),
        at=(512.0, 338.0),
        scale=0.105,
        grade=Grade(exposure=1.05, saturation=1.0, lift=0.01),
        toon=Toon(bands=6, gamma=0.9, pop=1.3, lift=0.04, shade=(70, 18, 40), shade_amount=0.8, dark=35.0),
    ),
    Source(
        theme="Frost",
        title="Lago d'Isola (snowy Alps over a frozen lake)",
        kind="pano",
        url=PH.format("lago_disola"),
        page="https://polyhaven.com/a/lago_disola",
        licence="CC0",
        credit="Andreas Mischok / Poly Haven",
        yaw=0.745,
        lift=1.0,
        grade=Grade(exposure=1.0, balance=(0.95, 1.0, 1.06), saturation=0.95),
        toon=Toon(
            pop=1.6,
            lift=0.06,
            shade=(30, 110, 100),
            shade_amount=0.8,
            # max_chroma below zero: the white peaks are snow, not sky
            sky=Sky(top=(60, 136, 236), mid=(102, 179, 251), horizon=(200, 228, 250), clouds=0.9, max_chroma=-1.0),
        ),
    ),
    Source(
        theme="Canyon",
        title="Herkulessaulen (sandstone towers)",
        kind="pano",
        url=PH.format("herkulessaulen"),
        page="https://polyhaven.com/a/herkulessaulen",
        licence="CC0",
        credit="Andreas Mischok / Poly Haven",
        yaw=0.5,
        lift=2.0,
        zoom=0.55,
        grade=Grade(exposure=1.02, balance=(1.12, 0.98, 0.84), saturation=1.15, contrast=0.06),
        toon=Toon(
            pop=1.8,
            hue=((0, 20), (50, 42), (75, 62), (100, 110)),
            # lavender shadows, like the courtyard's stone
            shade=(110, 50, 80),
            shade_amount=0.55,
            sky=Sky(top=(60, 136, 236), mid=(102, 179, 251), horizon=(245, 220, 190), clouds=0.9, max_chroma=0.12),
        ),
    ),
    Source(
        theme="Starfall",
        title="Rogland Clear Night (the Milky Way over a rocky desert)",
        kind="pano",
        url=PH.format("rogland_clear_night"),
        page="https://polyhaven.com/a/rogland_clear_night",
        licence="CC0",
        credit="Greg Zaal / Poly Haven",
        yaw=0.47,
        lift=1.0,
        grade=Grade(exposure=1.9, balance=(0.95, 0.92, 1.12), saturation=1.2, contrast=0.12),
        # the Milky Way stays, in soft violet steps; stars redrawn clean
        toon=Toon(
            bands=6,
            soft=0.5,
            gamma=1.25,
            pop=1.6,
            shade=(34, 22, 96),
            shade_amount=0.85,
            dark=75.0,
            stars=260,
            star_size=0.75,
        ),
    ),
]


# --- downloads ----------------------------------------------------------------


def _get(url: str, dest: Path) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": AGENT})
    with urllib.request.urlopen(req, timeout=600) as resp, open(tmp, "wb") as fh:
        while True:
            chunk = resp.read(1 << 20)
            if not chunk:
                break
            fh.write(chunk)
    os.replace(tmp, dest)


def source_image(src: Source) -> Image.Image:
    """The source as an RGB picture: a panorama at 4096x2048 at most (kept
    in out/sources, the full-size download deleted), a photo as it is."""
    name = src.url.rsplit("/", 1)[-1].replace("%20", "_")
    if src.kind == "pano":
        small = SOURCES_DIR / f"{Path(name).stem}_4k.jpg"
        if not small.exists():
            big = SOURCES_DIR / name
            if not big.exists():
                print(f"  downloading {src.url}")
                _get(src.url, big)
            with Image.open(big) as im:
                im.draft("RGB", (4096, 2048))
                im = im.convert("RGB")
                if im.width > 4096:
                    im = im.resize((4096, 2048), Image.LANCZOS)
                im.save(small, quality=95)
            big.unlink()
        return Image.open(small).convert("RGB")
    path = SOURCES_DIR / name
    if not path.exists():
        print(f"  downloading {src.url}")
        _get(src.url, path)
    return Image.open(path).convert("RGB")


# --- sampling -----------------------------------------------------------------


def _bilinear(img: np.ndarray, x: np.ndarray, y: np.ndarray, wrap: bool) -> np.ndarray:
    """Sample img (h, w, 3) at pixel coordinates (centres at +0.5)."""
    h, w = img.shape[:2]
    x = x - 0.5
    y = np.clip(y - 0.5, 0, h - 1)
    x0 = np.floor(x).astype(np.int64)
    y0 = np.floor(y).astype(np.int64)
    fx = (x - x0)[..., None]
    fy = (y - y0)[..., None]
    if wrap:
        x0 %= w
        x1 = (x0 + 1) % w
    else:
        x0 = np.clip(x0, 0, w - 1)
        x1 = np.clip(x0 + 1, 0, w - 1)
    y1 = np.clip(y0 + 1, 0, h - 1)
    top = img[y0, x0] * (1 - fx) + img[y0, x1] * fx
    bot = img[y1, x0] * (1 - fx) + img[y1, x1] * fx
    return top * (1 - fy) + bot * fy


SS = 3  # supersamples per axis


def _sheet_grid(k: int):
    """Sub-pixel sample positions over a sheet k times the final size, in
    studs (x, y)."""
    sw, sh = W * k, H * k
    off = (np.arange(SS) + 0.5) / SS
    cols = (np.arange(sw)[None, :, None, None] + off[None, None, None, :]) / sw * SHEET_W - SHEET_W / 2
    rows = SHEET_TOP - (np.arange(sh)[:, None, None, None] + off[None, None, :, None]) / sh * SHEET_H
    xs = np.broadcast_to(cols, (sh, sw, SS, SS))
    ys = np.broadcast_to(rows, (sh, sw, SS, SS))
    return xs, ys


def reproject(pano: np.ndarray, src: Source, k: int = 1) -> np.ndarray:
    """The panorama as the bench camera sees it on the sheet."""
    h, w = pano.shape[:2]
    xs, ys = _sheet_grid(k)
    dx = xs - EYE[0]
    dy = ys - EYE[1]
    yaw = np.arctan2(dx, DEPTH) / src.zoom
    pitch = np.arctan2(dy, np.hypot(dx, DEPTH)) / src.zoom - math.radians(src.lift)
    u = src.yaw + yaw / (2 * math.pi)
    v = 0.5 - pitch / math.pi
    out = _bilinear(pano, u * w, v * h, wrap=True)
    return out.mean(axis=(2, 3))


def place(photo: np.ndarray, src: Source, k: int = 1) -> np.ndarray:
    """A flat photo scaled onto the sheet. Past its edges the sheet carries
    on as a heavy blur of its edge pixels, settling into the dark of its top
    and left rims further out; its outer FEATHER pixels fade into that."""
    h, w = photo.shape[:2]
    sw, sh = W * k, H * k
    ax, ay = src.at[0] * k, src.at[1] * k
    scale = src.scale * k
    feather = FEATHER * k
    off = (np.arange(SS) + 0.5) / SS
    c = np.arange(sw)[None, :, None, None] + off[None, None, None, :]
    r = np.arange(sh)[:, None, None, None] + off[None, None, :, None]
    px = (c - ax) / scale + src.anchor[0] * w
    py = (r - ay) / scale + src.anchor[1] * h
    px, py = np.broadcast_arrays(px, py)
    out = _bilinear(photo, px, py, wrap=False).mean(axis=(2, 3))
    band = max(4, int(0.02 * min(w, h)))
    rim = np.concatenate([photo[:band].reshape(-1, 3), photo[:, :band].reshape(-1, 3)])
    rim_colour = np.percentile(rim, 30, axis=0)
    # how far inside the photo each sheet pixel is, in sheet pixels (< 0 outside)
    pxc = (np.arange(sw) + 0.5 - ax) / scale + src.anchor[0] * w
    pyc = (np.arange(sh) + 0.5 - ay) / scale + src.anchor[1] * h
    ix = np.minimum(pxc, w - pxc) * scale
    iy = np.minimum(pyc, h - pyc) * scale
    inside = np.minimum(iy[:, None], ix[None, :])
    # out past the edges repeats the edge pixels: blur that into a glow
    smear = Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8))
    fill = np.asarray(smear.filter(ImageFilter.GaussianBlur(feather * 1.5)), np.float32) / 255.0
    far = np.clip(-inside / (feather * 4), 0, 1)[..., None]
    fill = fill * (1 - far) + rim_colour * far
    t = np.clip(inside / feather, 0, 1)[..., None]
    t = t * t * (3 - 2 * t)
    return out * t + fill * (1 - t)


FEATHER = 28.0


# --- grade --------------------------------------------------------------------


def grade(img: np.ndarray, g: Grade) -> np.ndarray:
    """img and result in 0-1 sRGB-ish values."""
    lin = np.clip(img, 0, 1) ** 2.2
    lin = lin * g.exposure * np.array(g.balance)
    out = np.clip(lin, 0, None) ** (1 / 2.2)
    luma = out @ np.array([0.2126, 0.7152, 0.0722])
    out = luma[..., None] + (out - luma[..., None]) * g.saturation
    if g.contrast:
        out = 0.5 + (out - 0.5) * (1 + g.contrast)
    if g.lift:
        out = g.lift + out * (1 - g.lift)
    out = np.clip(out, 0, 1)
    if g.keep > 0:
        src_luma = np.clip(img, 0, 1) @ np.array([0.2126, 0.7152, 0.0722])
        k = np.clip((src_luma - g.keep) / max(1e-3, 1 - g.keep), 0, 1)[..., None]
        out = out * (1 - k) + np.clip(img, 0, 1) * k
    return out


# --- cartoon pass ---------------------------------------------------------------

K = 2  # sheets are made at twice the final size, then shrunk
STOCK_SKY = HERE.parents[1] / "assets" / "textures" / "Backdrop.png"
LUMA = np.array([0.2126, 0.7152, 0.0722], np.float32)


def _box(x: np.ndarray, r: int) -> np.ndarray:
    return cv2.boxFilter(x, -1, (2 * r + 1, 2 * r + 1), borderType=cv2.BORDER_REFLECT)


def _guided(guide: np.ndarray, p: np.ndarray, r: int, eps: float) -> np.ndarray:
    """He et al.'s guided filter: smooths p but keeps the guide's edges."""
    mi, mp = _box(guide, r), _box(p, r)
    a = (_box(guide * p, r) - mi * mp) / (_box(guide * guide, r) - mi * mi + eps)
    b = mp - a * mi
    return _box(a, r) * guide + _box(b, r)


def sky_mask(img: np.ndarray, sky: Sky) -> np.ndarray:
    """0-1 alpha of the photo's sky (see Sky)."""
    h, w = img.shape[:2]
    q = cv2.resize(img, (w // 4, h // 4), interpolation=cv2.INTER_AREA)
    lum = q @ LUMA
    mean = cv2.GaussianBlur(lum, (0, 0), 1.5)
    grain = np.sqrt(np.maximum(cv2.GaussianBlur((lum - mean) ** 2, (0, 0), 2.0), 0))
    blue = q[..., 2] - q[..., 0]
    chroma = q.max(axis=2) - q.min(axis=2)
    calm = (grain < sky.calm) & (lum > sky.min_light) & (blue > -0.06)
    pale = (lum > 0.62) & (chroma < sky.max_chroma) & (blue > -0.04)
    cand = ((calm | pale) & (lum < sky.keep)).astype(np.uint8)
    _, labels = cv2.connectedComponents(cand, connectivity=4)
    top = [v for v in np.unique(labels[:3]) if v != 0]
    rough = np.isin(labels, top).astype(np.float32)
    rough = cv2.morphologyEx(rough, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    rough = cv2.resize(rough, (w, h), interpolation=cv2.INTER_LINEAR)
    lum = img @ LUMA
    alpha = np.clip(_guided(lum, rough, 6, 2e-3), 0, 1)
    if sky.keep < 2.0:
        alpha *= np.clip((sky.keep - lum) / 0.08, 0, 1)
    return alpha


def sky_layer(h: int, w: int, sky: Sky) -> np.ndarray:
    top, mid, hor = (np.array(c, np.float32) / 255.0 for c in (sky.top, sky.mid, sky.horizon))
    t = np.clip((np.arange(h) + 0.5) / K / HORIZON, 0, 1)[:, None]
    col = np.where(t < 0.75, top + (mid - top) * (t / 0.75), mid + (hor - mid) * ((t - 0.75) / 0.25))
    out = np.repeat(col[:, None, :], w, axis=1).astype(np.float32)
    if sky.clouds:
        stock = np.asarray(Image.open(STOCK_SKY).convert("RGB").resize((W, H)), np.float32) / 255.0
        stock[318:] = 0  # its tree line and ground stay out
        chroma = stock.max(axis=2) - stock.min(axis=2)
        white = np.clip(1 - (chroma - 0.04) / 0.22, 0, 1)
        white[318:] = 0
        white = cv2.resize(white, (w, h), interpolation=cv2.INTER_CUBIC)
        stock = cv2.resize(stock, (w, h), interpolation=cv2.INTER_CUBIC)
        a = np.clip(white, 0, 1)[..., None] * sky.clouds
        out = out * (1 - a) + stock * a
    return out


def _hue_bend(h: np.ndarray, pairs: tuple[tuple[float, float], ...]) -> np.ndarray:
    xs = np.array([p[0] for p in pairs] + [pairs[0][0] + 360], np.float32)
    ys = np.array([p[1] for p in pairs] + [pairs[0][1] + 360], np.float32)
    return np.interp(np.where(h < xs[0], h + 360, h), xs, ys) % 360


def _stars(img: np.ndarray, count: int) -> list[tuple[int, int, float, np.ndarray]]:
    """The brightest point lights: (x, y, strength 0-1, colour)."""
    luma = img @ LUMA
    base = cv2.GaussianBlur(luma, (0, 0), 3 * K)
    peak = luma - base
    local = cv2.dilate(peak, np.ones((5, 5), np.uint8))
    ys, xs = np.nonzero((peak >= local) & (peak > 0.06))
    if len(xs) == 0:
        return []
    order = np.argsort(-peak[ys, xs])[:count]
    top = peak[ys[order[0]], xs[order[0]]]
    return [(int(xs[i]), int(ys[i]), float(peak[ys[i], xs[i]] / top), img[ys[i], xs[i]]) for i in order]


def _draw_stars(img: np.ndarray, stars, size: float) -> np.ndarray:
    """Clean cartoon stars: round dots with a soft glow, the brightest
    eight with a four-point twinkle."""
    h, w = img.shape[:2]
    dots = np.zeros((h, w, 3), np.float32)
    glow = np.zeros((h, w, 3), np.float32)
    for n, (x, y, s, c) in enumerate(stars):
        tint = 0.45 * np.clip(c / max(1e-3, float(c.max())), 0, 1) + 0.55
        col = tuple(float(v) for v in tint)
        r = (0.6 + 1.6 * s**1.2) * K * size
        cv2.circle(dots, (x * 8, y * 8), max(1, int(r * 8)), col, -1, cv2.LINE_AA, shift=3)
        cv2.circle(glow, (x * 8, y * 8), int(r * 24), tuple(v * s for v in col), -1, cv2.LINE_AA, shift=3)
        if n < 8:
            arm = (4 + 8 * s) * K * size
            for dx, dy in ((1, 0), (0, 1)):
                p0 = (int((x - dx * arm) * 8), int((y - dy * arm) * 8))
                p1 = (int((x + dx * arm) * 8), int((y + dy * arm) * 8))
                cv2.line(dots, p0, p1, col, max(1, int(K * 0.7)), cv2.LINE_AA, shift=3)
    glow = cv2.GaussianBlur(glow, (0, 0), 2.0 * K) * 0.3
    dots = cv2.GaussianBlur(dots, (0, 0), 0.35 * K)
    a = np.clip(dots.max(axis=2, keepdims=True), 0, 1)
    return (img + glow) * (1 - a) + dots * a


def _moon(photo: np.ndarray, img: np.ndarray) -> np.ndarray:
    """The photo's moon (its brightest round patch) as a clean disc."""
    lum = cv2.GaussianBlur(photo @ LUMA, (0, 0), 0.6 * K)
    disc = cv2.GaussianBlur(np.clip((lum - 0.7) / 0.12, 0, 1), (0, 0), 0.5 * K)[..., None]
    glow = cv2.GaussianBlur(disc[..., 0], (0, 0), 10 * K)[..., None]
    glow /= max(1e-3, float(glow.max()))
    img = img + np.array([0.35, 0.45, 0.7], np.float32) * glow * 0.55
    return img * (1 - disc) + np.array([1.0, 0.98, 0.88], np.float32) * disc


def toon(img: np.ndarray, t: Toon) -> np.ndarray:
    """Turn a graded photo (0-1, at K times the size) into a cartoon sheet:
    smooth the grain into big shapes, spread one colour over each shape,
    cel-shade the lightness in soft steps, bend and boost the hues, colour
    the shadows, then put in a cartoon sky, a clean moon and clean stars."""
    stars = _stars(img, t.stars) if t.stars else []
    u8 = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
    sm = cv2.pyrMeanShiftFiltering(u8, 10, 24, maxLevel=1)
    for _ in range(2):
        sm = cv2.edgePreservingFilter(sm, flags=cv2.RECURS_FILTER, sigma_s=t.smooth * K, sigma_r=0.3)
    lab = cv2.cvtColor(sm.astype(np.float32) / 255.0, cv2.COLOR_RGB2LAB)
    light = lab[..., 0] / 100.0
    # one colour per shape: smooth a and b widely, keeping light/dark edges
    ca = _guided(light, lab[..., 1], 10, 4e-3)
    cb = _guided(light, lab[..., 2], 10, 4e-3)
    light = light**t.gamma
    if t.bands:
        x = light * t.bands
        step = np.floor(x)
        e = np.clip((x - step - (0.5 - t.soft / 2)) / max(t.soft, 1e-3), 0, 1)
        banded = (step + e * e * (3 - 2 * e)) / t.bands
        light = banded * (1 - t.detail) + light * t.detail
    light = t.lift + light * (1 - t.lift)
    chroma = np.hypot(ca, cb) * t.pop
    hue = np.degrees(np.arctan2(cb, ca)) % 360
    if t.hue:
        hue = _hue_bend(hue, t.hue)
    rad = np.radians(hue)
    out = np.stack([light * 100, chroma * np.cos(rad), chroma * np.sin(rad)], -1).astype(np.float32)
    if t.shade is not None and t.shade_amount:
        tgt = cv2.cvtColor(np.array([[t.shade]], np.float32) / 255.0, cv2.COLOR_RGB2LAB)[0, 0]
        wgt = (np.clip((t.dark - out[..., 0]) / 40.0, 0, 1) * t.shade_amount)[..., None]
        out[..., 1:] = out[..., 1:] * (1 - wgt) + tgt[1:] * wgt
    out = np.clip(cv2.cvtColor(out, cv2.COLOR_LAB2RGB), 0, 1)
    if t.sky is not None:
        a = sky_mask(img, t.sky)[..., None]
        out = out * (1 - a) + sky_layer(img.shape[0], img.shape[1], t.sky) * a
    if t.moon:
        out = _moon(img, out)
    if stars:
        out = _draw_stars(out.astype(np.float32), stars, t.star_size)
    return np.clip(out, 0, 1)


def make(src: Source) -> np.ndarray:
    pic = np.asarray(source_image(src), dtype=np.float32) / 255.0
    sheet = reproject(pic, src, K) if src.kind == "pano" else place(pic, src, K)
    sheet = toon(grade(sheet, src.grade).astype(np.float32), src.toon)
    big = Image.fromarray((sheet * 255 + 0.5).astype(np.uint8))
    return np.asarray(big.resize((W, H), Image.LANCZOS), np.float32) / 255.0


# --- preview ------------------------------------------------------------------


def composite(render: Image.Image, sheet: Image.Image) -> Image.Image:
    """Put a sheet where the flat sky is in a 1600x900 game-view render."""
    rgb = np.asarray(render.convert("RGB"), dtype=np.float32)
    hgt, wid = rgb.shape[:2]
    aspect = wid / hgt
    t = math.tan(math.radians(FOVY) / 2)
    xs = ((np.arange(wid) + 0.5) / wid * 2 - 1) * t * aspect
    ys = (1 - (np.arange(hgt) + 0.5) / hgt * 2) * t
    X = EYE[0] + xs * DEPTH
    Y = EYE[1] + ys * DEPTH
    col = (X + SHEET_W / 2) / SHEET_W * W
    row = (SHEET_TOP - Y) / SHEET_H * H
    cc, rr = np.meshgrid(col, row)
    back = _bilinear(np.asarray(sheet, dtype=np.float32), cc, rr, wrap=False)
    dist = np.abs(rgb - np.array(SKY, np.float32)).max(axis=2)
    mask = np.clip(1 - (dist - 6) / 14, 0, 1)[..., None]
    out = rgb * (1 - mask) + back * mask
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=OUT)
    ap.add_argument("--only", nargs="*", help="themes to make (Ember, Moonlit, ...)")
    ap.add_argument("--preview", type=Path, help="a game-view render with a flat sky")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    made: list[tuple[str, Image.Image]] = []
    for src in SOURCES:
        path = args.out / f"Backdrop{src.theme}.png"
        if args.only and src.theme not in args.only:
            if path.exists():
                made.append((src.theme, Image.open(path).convert("RGB")))
            continue
        print(f"{src.theme}: {src.title} ({src.licence}; {src.credit})")
        sheet = Image.fromarray((make(src) * 255 + 0.5).astype(np.uint8))
        sheet.save(path)
        made.append((src.theme, sheet))
    if args.preview and made:
        render = Image.open(args.preview)
        tiles = [composite(render, s).resize((800, 450), Image.LANCZOS) for _, s in made]
        cols = 2
        rows = (len(tiles) + cols - 1) // cols
        board = Image.new("RGB", (800 * cols, 450 * rows))
        for i, tile in enumerate(tiles):
            board.paste(tile, ((i % cols) * 800, (i // cols) * 450))
        board.save(args.out / "preview.png")
        sheets = Image.new("RGB", (W, H * len(made)))
        for i, (_, s) in enumerate(made):
            sheets.paste(s, (0, i * H))
        sheets.save(args.out / "sheets.png")
        print(f"previews in {args.out}")


if __name__ == "__main__":
    main()
