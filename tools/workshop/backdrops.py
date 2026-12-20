#!/usr/bin/env python3
"""Make the six forge themes' backdrops from free cartoon backgrounds: the
view over the courtyard wall that a theme upgrade (Config.THEMES) puts
behind your bench in place of assets/textures/Backdrop.png.

Every picture is a finished cartoon illustration from a free source
(SOURCES, with its licence and credit): game backgrounds from OpenGameArt
(CC0 or OGA-BY 3.0) and a vector from Public Domain Vectors (CC0). Each
one is used as drawn. The script only scales it, places it so its ground
line sits just under the courtyard's far wall and its subject in the gap
between the roofs, and repeats it sideways (or mirrors it, if it doesn't
tile) to fill the sheet. No colours are changed and nothing is painted on.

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

Downloads go to out/sources/ (gitignored). A zip's picture is read straight
from the zip. The vector is an Adobe Illustrator file saved as PDF; it is
drawn with pypdfium2 if that is installed, else with poppler's pdftoppm.
Needs numpy, Pillow and OpenCV (cv2).
"""

from __future__ import annotations

import argparse
import io
import math
import os
import shutil
import subprocess
import tempfile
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


@dataclass(frozen=True)
class Source:
    """One theme's picture and how it sits on the sheet.

    `url` is the download (a zip, or a picture), `member` the file inside
    a zip. The picture's full width spans `width` sheet pixels; the point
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
    vector: bool = False


SOURCES = [
    Source(
        "Ember",
        "Cartoon Field Game Background (autumn)",
        "https://opengameart.org/content/cartoon-field-game-background",
        OGA + "free_background_field_autumn.zip",
        "BACKGROUND FIELD AUTUMN/BACKGROUND_FIELD_AUTUMN.png",
        "CC0",
        "Segel2D, posted by hatmix on OpenGameArt",
        width=600,
        ground=0.83,
        centre=0.6,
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
        "Volcano eruption clip art",
        "https://publicdomainvectors.org/en/free-clipart/Volcano-eruption-clip-art/87306.html",
        "https://publicdomainvectors.org/download/87306",
        "erupting-volcano-publicdomainvectors.org.ai",
        "CC0",
        "Public Domain Vectors",
        width=440,
        ground=0.85,
        trim=(0.0, 0.0, 0.0, 0.12),
        wrap="mirror",
        vector=True,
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
        "Parallax 2D Backgrounds (castle among the stars)",
        "https://opengameart.org/content/parallax-2d-backgrounds",
        OGA + "Parallax-2D-Backgrounds.zip",
        "platformer_background_2/platformer_background_2.png",
        "OGA-BY 3.0",
        "CraftPix.net",
        width=520,
        ground=0.75,
        centre=0.42,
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


def _draw_pdf(data: bytes, px: int) -> Image.Image:
    """The first page of a PDF (an .ai saved PDF-compatible), about px wide."""
    try:
        import pypdfium2 as pdfium  # type: ignore

        page = pdfium.PdfDocument(data)[0]
        return page.render(scale=px / page.get_width()).to_pil().convert("RGB")
    except ImportError:
        pass
    if not shutil.which("pdftoppm"):
        raise SystemExit("drawing the vector needs pypdfium2 or poppler's pdftoppm")
    with tempfile.TemporaryDirectory() as tmp:
        pdf = Path(tmp) / "v.pdf"
        pdf.write_bytes(data)
        cmd = ["pdftoppm", "-png", "-singlefile", "-scale-to-x", str(px), "-scale-to-y", "-1"]
        subprocess.run([*cmd, str(pdf), str(Path(tmp) / "v")], check=True)
        return Image.open(Path(tmp) / "v.png").convert("RGB")


def source_image(src: Source) -> Image.Image:
    """The source picture as RGB, read from its download in out/sources."""
    name = src.url.rstrip("/").rsplit("/", 1)[-1]
    path = SOURCES_DIR / (name if "." in name else f"download_{name}.zip")
    if not path.exists():
        print(f"  downloading {src.url}")
        _get(src.url, path)
    if not zipfile.is_zipfile(path):
        return Image.open(path).convert("RGB")
    with zipfile.ZipFile(path) as zf:
        data = zf.read(src.member)
    if src.vector:
        return _draw_pdf(data, 2400)
    with Image.open(io.BytesIO(data)) as im:
        if im.mode in ("RGBA", "LA", "P"):
            im = im.convert("RGBA")
            flat = Image.new("RGBA", im.size, (0, 0, 0, 255))
            flat.alpha_composite(im)
            im = flat
        return im.convert("RGB")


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
