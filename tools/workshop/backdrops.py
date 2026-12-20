#!/usr/bin/env python3
"""Make the six forge themes' backdrops from free cartoon backgrounds: the
view over the courtyard wall that a theme upgrade (Config.THEMES) puts
behind your bench in place of assets/textures/Backdrop.png.

Every picture is cartoon art by CraftPix.net from OpenGameArt (OGA-BY
3.0; SOURCES has each pack, page and credit), all in the same painted
style. Most are a finished background used as drawn. Two are put together
from their own pack's layers instead: Starfall is its pack's starry sky,
stars and clouds without the castle and path drawn in front, and Volcano
is one of a lava map pack's skies with the pack's volcano, lava islands,
cones and smoke trails set on it. The script scales the picture, places
it so its ground line sits just under the courtyard's far wall and its
subject in the gap between the roofs, and repeats it sideways (or mirrors
it, if it doesn't tile) to fill the sheet. No colours are changed and
nothing is painted on.

Each sheet is 1024x384 like the stock one: 184x69 studs standing 78 studs
behind the bench, its row 0 at y = 63 and the courtyard's ground (y = 0) at
row 350.6. The bench camera (tools/courtyard/look.py, VIEWS["game"]) has its
eye at (0, 4.69, 12.1) and looks level down -Z, so the top of the screen is
row ~97, the sheet's horizon is row 324.5 and the far wall hides everything
below row ~350. Through the gap between the roofs it sees about columns
285-729 at the top of the screen and 455-568 at the gate.

    python3 tools/workshop/backdrops.py              # out/themes/Backdrop<Theme>.png
    python3 tools/workshop/backdrops.py --only Frost
    python3 tools/workshop/backdrops.py --preview RENDER.png
        # also out/themes/preview.png: each backdrop put in the sky of a
        # game-view render (props.py's preview, whose sky is flat blue)

Downloads go to out/sources/ (gitignored). Pictures and layers are read
straight from the zips. Needs numpy, Pillow and OpenCV (cv2).
"""

from __future__ import annotations

import argparse
import io
import math
import os
import urllib.request
import zipfile
from dataclasses import dataclass
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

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
VIEW_MID = 507.0  # the middle of the gap between the roofs (columns 285-729)
WALL_ROW = 346.0  # just under the top of the far wall

OGA = "https://opengameart.org/sites/default/files/"
LAVA = "_PNG/"  # Level Map 2D Backgrounds: two maps' layers and loose parts
PARTS = LAVA + "Parts/decorations/"
STARFALL = "platformer_background_2/Layers/"


@dataclass(frozen=True)
class Layer:
    """One of a pack's pictures laid on a theme's canvas, in order.

    With no `box` it covers the whole canvas (scaled to fill it, the rest
    cropped; `crop` says where the kept part sits, 0 = top, 1 = bottom).
    With a box (centre x, bottom y, width) in canvas pixels it is scaled to
    that width and stood with its bottom middle at that point. `flip`
    mirrors it left to right."""

    member: str
    box: tuple[float, float, float] | None = None
    crop: float = 0.5
    flip: bool = False


@dataclass(frozen=True)
class Source:
    """One theme's picture and how it sits on the sheet.

    `url` is the download zip and `member` the picture inside it; or,
    with `layers`, the picture is those layers laid on a `canvas`-sized
    picture, first one at the back. The picture's full width spans `width`
    sheet pixels; the point
    `centre` (fraction of its width) goes to the middle of the view and its
    ground line `ground` (fraction of its height) to WALL_ROW, so whatever
    stands on that ground shows over the wall. `trim` cuts fractions off
    the left, top, right and bottom first (a watermark under the ground
    line, say). `wrap` repeats the picture sideways ("tile", for
    backgrounds drawn to tile) or mirrors it ("mirror")."""

    theme: str
    title: str
    page: str
    url: str
    member: str
    licence: str
    credit: str
    width: float
    ground: float
    centre: float = 0.5
    trim: tuple[float, float, float, float] = (0.0, 0.0, 0.0, 0.0)
    wrap: str = "tile"
    layers: tuple[Layer, ...] = ()
    canvas: tuple[int, int] = (1920, 1080)


SOURCES = [
    Source(
        "Ember",
        "Cartoon Forest 2D Backgrounds (autumn forest)",
        "https://opengameart.org/content/cartoon-forest-2d-backgrounds",
        OGA + "cartoon-forest-game-backgrounds.zip",
        "PNG/Cartoon_Forest_BG_04/Cartoon_Forest_BG_04.png",
        "OGA-BY 3.0",
        "CraftPix.net",
        width=500,
        ground=0.9,
        centre=0.42,
    ),
    Source(
        "Moonlit",
        "Horizontal 2D Backgrounds (night forest)",
        "https://opengameart.org/content/horizontal-2d-backgrounds",
        OGA + "Horizontal-2D-BG-PNG.zip",
        "game_background_3/game_background_3.1.png",
        "OGA-BY 3.0",
        "CraftPix.net",
        width=560,
        ground=0.92,
    ),
    Source(
        "Volcano",
        "Level Map 2D Backgrounds (lava fields)",
        "https://opengameart.org/content/level-map-2d-backgrounds",
        OGA + "Level-Map-2D-Backgrounds.zip",
        "",
        "OGA-BY 3.0",
        "CraftPix.net",
        width=460,
        ground=0.95,
        wrap="mirror",
        layers=(
            Layer(LAVA + "01/layers/l1_sky.png", crop=0.0),
            Layer(PARTS + "part07.png", (520, 560, 330)),  # lava islands
            Layer(PARTS + "part08.png", (1420, 500, 360)),
            Layer(PARTS + "part31.png", (300, 1050, 520)),  # cones
            Layer(PARTS + "part31.png", (1640, 1060, 480), flip=True),
            Layer(PARTS + "part09.png", (960, 1040, 800)),  # the volcano
            Layer(PARTS + "part34.png", (560, 900, 900)),  # smoke trails
            Layer(PARTS + "part36.png", (1400, 840, 900)),
        ),
    ),
    Source(
        "Frost",
        "Winter Holiday 2D Backgrounds (snowy peaks)",
        "https://opengameart.org/content/winter-holiday-2d-backgrounds",
        OGA + "free-winter-holiday-game-backgrounds.zip",
        "PNG/BG_03/BG_03.png",
        "OGA-BY 3.0",
        "CraftPix.net",
        width=600,
        ground=0.78,
    ),
    Source(
        "Canyon",
        "Scrolling Desert Backgrounds (red rock canyon)",
        "https://opengameart.org/content/scrolling-desert-backgrounds",
        OGA + "Scrolling-Desert-Backgrounds.zip",
        "1/background.png",
        "OGA-BY 3.0",
        "CraftPix.net",
        width=560,
        ground=0.9,
    ),
    Source(
        "Starfall",
        "Parallax 2D Backgrounds (sky, stars and clouds)",
        "https://opengameart.org/content/parallax-2d-backgrounds",
        OGA + "Parallax-2D-Backgrounds.zip",
        "",
        "OGA-BY 3.0",
        "CraftPix.net",
        width=480,
        ground=0.92,
        layers=tuple(
            Layer(STARFALL + name + ".png")
            for name in (
                "layer09_Sky",
                "layer08_Stars_1",
                "layer07_Stars_2",
                "layer06_Stars_3",
                "layer03_Clouds_3",
                "layer02_Clouds_2",
                "layer01_Clouds_1",
            )
        ),
    ),
]


# --- fetching -----------------------------------------------------------------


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


def _zip(url: str) -> zipfile.ZipFile:
    """A download in out/sources, fetched the first time."""
    path = SOURCES_DIR / url.rstrip("/").rsplit("/", 1)[-1]
    if not path.exists():
        print(f"  downloading {url}")
        _get(url, path)
    return zipfile.ZipFile(path)


def _read(zf: zipfile.ZipFile, member: str) -> Image.Image:
    with Image.open(io.BytesIO(zf.read(member))) as im:
        return im.convert("RGBA")


def _lay(canvas: Image.Image, im: Image.Image, layer: Layer) -> Image.Image:
    cw, ch = canvas.size
    if layer.flip:
        im = im.transpose(Image.FLIP_LEFT_RIGHT)
    if layer.box is None:
        scale = max(cw / im.width, ch / im.height)
        im = im.resize((round(im.width * scale), round(im.height * scale)), Image.LANCZOS)
        x = (im.width - cw) // 2
        y = round((im.height - ch) * layer.crop)
        im = im.crop((x, y, x + cw, y + ch))
        return Image.alpha_composite(canvas, im)
    cx, bottom, width = layer.box
    im = im.resize((round(width), max(1, round(width * im.height / im.width))), Image.LANCZOS)
    sheet = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    sheet.paste(im, (round(cx - im.width / 2), round(bottom - im.height)))
    return Image.alpha_composite(canvas, sheet)


def source_image(src: Source) -> Image.Image:
    """The theme's picture as RGB: the zip's picture, or its layers laid in
    order on a black canvas (see through to black where none covers it)."""
    with _zip(src.url) as zf:
        if src.layers:
            canvas = Image.new("RGBA", src.canvas, (0, 0, 0, 255))
            for layer in src.layers:
                canvas = _lay(canvas, _read(zf, layer.member), layer)
            return canvas.convert("RGB")
        im = _read(zf, src.member)
    flat = Image.new("RGBA", im.size, (0, 0, 0, 255))
    flat.alpha_composite(im)
    return flat.convert("RGB")


# --- placing ------------------------------------------------------------------


def place(img: np.ndarray, src: Source) -> np.ndarray:
    """The picture scaled and placed on a W x H sheet (float RGB, 0-1)."""
    h0, w0 = img.shape[:2]
    l, t, r, b = (round(f * s) for f, s in zip(src.trim, (w0, h0, w0, h0)))
    img = img[t : h0 - b, l : w0 - r]
    # the ground line and centre are given on the untrimmed picture
    ground = (src.ground * h0 - t) / img.shape[0]
    centre = (src.centre * w0 - l) / img.shape[1]
    scale = src.width / w0
    sw = max(1, round(img.shape[1] * scale))
    sh = max(1, round(img.shape[0] * scale))
    small = cv2.resize(img, (sw, sh), interpolation=cv2.INTER_AREA).astype(np.float32) / 255.0
    x0 = round(VIEW_MID - centre * sw)
    y0 = round(WALL_ROW - ground * sh)
    cols = np.arange(W) - x0
    if src.wrap == "tile":
        cols %= sw
    else:  # mirror: ... 1 0 | 0 1 ... sw-1 | sw-1 sw-2 ...
        cols %= 2 * sw
        cols = np.where(cols < sw, cols, 2 * sw - 1 - cols)
    rows = np.clip(np.arange(H) - y0, 0, sh - 1)
    sheet = small[rows][:, cols]
    # above the picture's top: its top row, smoothed sideways so a cloud cut
    # by the edge doesn't run up the sheet in streaks (not seen from the bench)
    if y0 > 0:
        edge = sheet[y0 : y0 + 1]
        pad = np.concatenate([edge[:, -30:], edge, edge[:, :30]], axis=1)
        smooth = cv2.blur(pad, (61, 1))[:, 30:-30]
        fade = np.clip(np.arange(y0)[::-1] / 24.0, 0, 1)[:, None, None]
        sheet[:y0] = edge * (1 - fade) + smooth * fade
    return sheet


def make(src: Source) -> np.ndarray:
    return place(np.asarray(source_image(src)), src)


# --- preview ------------------------------------------------------------------


def _bilinear(img: np.ndarray, x: np.ndarray, y: np.ndarray) -> np.ndarray:
    """Sample img (h, w, 3) at pixel coordinates (centres at +0.5)."""
    h, w = img.shape[:2]
    x = np.clip(x - 0.5, 0, w - 1)
    y = np.clip(y - 0.5, 0, h - 1)
    x0 = np.floor(x).astype(np.int64)
    y0 = np.floor(y).astype(np.int64)
    x1 = np.clip(x0 + 1, 0, w - 1)
    y1 = np.clip(y0 + 1, 0, h - 1)
    fx = (x - x0)[..., None]
    fy = (y - y0)[..., None]
    top = img[y0, x0] * (1 - fx) + img[y0, x1] * fx
    bot = img[y1, x0] * (1 - fx) + img[y1, x1] * fx
    return top * (1 - fy) + bot * fy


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
    back = _bilinear(np.asarray(sheet, dtype=np.float32), cc, rr)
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
