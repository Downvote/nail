"""framed.py's compose step: the courtyard graded bright under a clear sky,
the objects' floor shadows, the hero's white glow and rays, the 3D layer,
twinkles round the hero, and the lettering after the reference's: the odds
in big white Fredoka with a dark outline and a drop shadow across the top,
the hero's name in white and its rarity in a rainbow over its top.

    python3 tools/promo/framed.py compose WORK FONTS OUT
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

import framed as F

INK = (24, 20, 34)  # the outlines' near-black, a little purple
SKY_TOP = np.array([0.24, 0.58, 0.98])
SKY_LOW = np.array([0.72, 0.88, 1.0])
RAINBOW = ["#ff4d6d", "#ff9f40", "#ffe14d", "#5ce07a", "#4dd2ff", "#6b7bff", "#d56bff"]


def to_lin(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def load(path: Path, size=(F.W, F.H)) -> np.ndarray:
    im = Image.open(path).convert("RGBA")
    if im.size != size:
        im = im.resize(size, Image.LANCZOS)
    return np.asarray(im, np.float32) / 255


def blur(a: np.ndarray, r: float) -> np.ndarray:
    im = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))
    return np.asarray(im.filter(ImageFilter.GaussianBlur(r)), np.float32) / 255


def font(fonts: Path, size: int, width: float = 100) -> ImageFont.FreeTypeFont:
    """Fredoka bold, as the game letters; `width` its variable width axis
    (75 to 125: the long odds are set a little narrow, to stand taller)."""
    f = ImageFont.truetype(str(fonts / "Fredoka.ttf"), size)
    try:
        f.set_variation_by_axes([700, width])
    except (OSError, ValueError):
        f = ImageFont.truetype(str(fonts / "FredokaOne-Regular.ttf"), size)
    return f


def px(p) -> np.ndarray:
    return np.asarray(p, float) * [F.W, F.H]


# ------------------------------------------------------------------ backdrop


def courtyard(work: Path) -> np.ndarray:
    """The courtyard, as bright day: exposure up, the shade lifted and
    warmed, a little more colour; the flat sky swapped for a clear blue
    one, lighter toward the horizon."""
    bg = load(work / "court" / "framed.png")[..., :3]
    sky_colour = bg[2, F.W // 2].copy()
    sky = (np.abs(bg - sky_colour).sum(-1) < 1.5 / 255).astype(np.float32)
    lin = to_lin(bg)
    lum = lin @ [0.2126, 0.7152, 0.0722]
    lift = 1.0 + 1.1 * np.exp(-lum / 0.05)[..., None] * 0.6  # the shade comes up more than the light
    lin = lin * 2.0 * lift
    lin = lin / (1 + lin * 0.18)  # a soft shoulder
    lin *= [1.05, 1.0, 0.9]  # warmer
    g = lin @ [0.2126, 0.7152, 0.0722]
    lin = g[..., None] + (lin - g[..., None]) * 1.18
    out = to_srgb(lin)
    rows = np.where(sky.any(1))[0]
    lo = rows.max() if len(rows) else F.H // 3
    t = np.clip(np.arange(F.H) / max(lo, 1), 0, 1)[:, None, None] ** 1.3
    grad = SKY_TOP * (1 - t) + SKY_LOW * t
    grad = np.broadcast_to(grad, out.shape)
    m = blur(sky, 0.8)[..., None]
    return out * (1 - m) + grad * m


def soft_ellipse(centre, rx: float, ry: float, soft: float) -> np.ndarray:
    yy, xx = np.mgrid[0:F.H, 0:F.W].astype(np.float32)
    d = np.sqrt(((xx - centre[0]) / rx) ** 2 + ((yy - centre[1]) / ry) ** 2)
    return np.clip((1 - d) / soft, 0, 1) ** 1.5


def shadows(work: Path, shot: dict, bg: np.ndarray) -> np.ndarray:
    """The objects' shadows on the floor (soft, a cool dark), and dark
    contact patches under the feet, the hero and the bench slab."""
    cam, keys = shot["camera"], shot["keys"]
    a = load(work / "out" / "framed-shadow.png")[..., 3]
    a = blur(a, 3.0) * 0.5
    contact = np.zeros_like(a)
    feet = px(F.project_all([keys["feet"]], cam)[0])
    contact = np.maximum(contact, soft_ellipse(feet + [0, -4], 150, 30, 0.9) * 0.55)
    hero = F.project_all(keys["hero_corners"], cam)
    floor = px(F.project_all([keys["hero_floor"]], cam)[0])
    w = (hero[:, 0].max() - hero[:, 0].min()) * F.W
    contact = np.maximum(contact, soft_ellipse(floor, w * 0.42, w * 0.07, 1.0) * 0.5)
    second = px(F.project_all([keys["second_floor"]], cam)[0])
    contact = np.maximum(contact, soft_ellipse(second, 210, 30, 0.9) * 0.4)
    dark = np.maximum(a, contact)[..., None]
    tint = np.array([0.42, 0.4, 0.52])
    return bg * (1 - dark) + bg * tint * dark


def hero_glow(work: Path, shot: dict, bg: np.ndarray) -> np.ndarray:
    """Behind the hero, its rarity's light (Omnipotent: white, with a
    rainbow rim, as its banner): a soft white glow with faint rays, and a
    rainbow glow hugging its outline."""
    cam, keys = shot["camera"], shot["keys"]
    hero = F.project_all(keys["hero_corners"], cam)
    c = px(hero.mean(0))
    r = (hero[:, 0].max() - hero[:, 0].min()) * F.W * 0.62
    yy, xx = np.mgrid[0:F.H, 0:F.W].astype(np.float32)
    dx, dy = xx - c[0], yy - c[1]
    d = np.sqrt(dx * dx + dy * dy) / r
    ang = np.arctan2(dy, dx)
    glow = np.exp(-(d / 0.8) ** 2) * 0.42
    rays = (0.5 + 0.5 * np.cos(ang * 12)) ** 8 * np.clip(1.35 - d, 0, 1) * np.clip((d - 0.5) * 2, 0, 1) * 0.35
    out = bg + (1 - bg) * (glow + rays)[..., None] * np.array([1.0, 0.98, 0.95])
    # the rainbow rim: the hero's outline grown and blurred, coloured round its middle
    mask = load(work / "out" / "framed-hero.png")[..., 3]
    m8 = Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(23))
    rim = np.asarray(m8.filter(ImageFilter.GaussianBlur(9)), np.float32) / 255
    rim = np.clip(rim - mask, 0, 1) * 0.95
    hue = (ang / (2 * np.pi) + 0.5) * len(RAINBOW)
    cols = np.array([[int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)] for h in RAINBOW])
    k = np.floor(hue).astype(int) % len(RAINBOW)
    f = (hue - np.floor(hue))[..., None]
    rainbow = cols[k] * (1 - f) + cols[(k + 1) % len(RAINBOW)] * f
    rainbow = rainbow * 0.75 + 0.25  # light, as a glow is
    return out * (1 - rim[..., None]) + rainbow * rim[..., None]


def twinkle(img: Image.Image, at, size: float, colour=(255, 255, 255)) -> None:
    """A four-point twinkle (the game's sparkle shape), with a soft glow."""
    s = int(size * 2.2)
    layer = Image.new("L", (2 * s, 2 * s), 0)
    d = ImageDraw.Draw(layer)
    for ax in ((1, 0), (0, 1)):
        pts = []
        for t in np.linspace(0, 2 * np.pi, 48, endpoint=False):
            r = size * (0.13 + 0.87 * abs(np.cos(t)) ** 7) if ax == (1, 0) else size * (0.13 + 0.87 * abs(np.sin(t)) ** 7)
            pts.append((s + r * np.cos(t), s + r * np.sin(t)))
        d.polygon(pts, fill=255)
    glow = layer.filter(ImageFilter.GaussianBlur(size * 0.35))
    for a, blur_ in ((glow, 0.7), (layer, 1.0)):
        col = Image.new("RGBA", a.size, colour + (0,))
        col.putalpha(a.point(lambda v, k=blur_: int(v * k)))
        img.alpha_composite(col, (int(at[0] - s), int(at[1] - s)))


# ------------------------------------------------------------------ lettering


def lettering(text: str, f: ImageFont.FreeTypeFont, stroke: int, fill, shadow: int) -> Image.Image:
    """White (or a gradient) letters with a dark outline and a drop shadow
    below, as the reference letters. `fill` is a colour or an image."""
    box = f.getbbox(text, stroke_width=stroke)
    w, h = box[2] - box[0] + 4 * stroke, box[3] - box[1] + 4 * stroke + shadow
    origin = (2 * stroke - box[0], 2 * stroke - box[1])
    shape = Image.new("L", (w, h), 0)
    ImageDraw.Draw(shape).text(origin, text, font=f, fill=255, stroke_width=stroke, stroke_fill=255)
    inner = Image.new("L", (w, h), 0)
    ImageDraw.Draw(inner).text(origin, text, font=f, fill=255)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sh = Image.new("RGBA", (w, h), INK + (0,))
    sh.putalpha(shape.filter(ImageFilter.GaussianBlur(stroke * 0.25)).point(lambda v: int(v * 0.75)))
    out.alpha_composite(sh, (0, shadow))
    ink = Image.new("RGBA", (w, h), INK + (0,))
    ink.putalpha(shape)
    out.alpha_composite(ink)
    if isinstance(fill, Image.Image):
        body = fill.resize((w, h), Image.BICUBIC).convert("RGBA")
    else:
        body = Image.new("RGBA", (w, h), tuple(fill) + (255,))
    body.putalpha(inner)
    out.alpha_composite(body)
    # a soft light on the letters' upper half, as the reference's
    top = Image.new("L", (w, h), 0)
    ImageDraw.Draw(top).rectangle([0, 0, w, int(h * 0.42)], fill=40)
    top = Image.composite(top, Image.new("L", (w, h), 0), inner)
    out.alpha_composite(Image.merge("RGBA", (*[Image.new("L", (w, h), 255)] * 3, top)))
    return out


def fit(fonts: Path, text: str, box, stroke_frac: float, shadow_frac: float, fill, width: float = 100) -> Image.Image:
    """The largest lettering that fits the box (fractions of the frame)."""
    bw, bh = (box[2] - box[0]) * F.W, (box[3] - box[1]) * F.H
    lo, hi = 10, 600
    best = None
    while lo <= hi:
        mid = (lo + hi) // 2
        f = font(fonts, mid, width)
        im = lettering(text, f, max(2, round(mid * stroke_frac)), fill, max(1, round(mid * shadow_frac)))
        if im.width <= bw and im.height <= bh:
            best, lo = im, mid + 1
        else:
            hi = mid - 1
    return best


def rainbow_fill(w: int = 512, h: int = 64) -> Image.Image:
    cols = np.array([[int(c[i:i + 2], 16) for i in (1, 3, 5)] for c in RAINBOW], float)
    x = np.linspace(0, len(cols) - 1, w)
    k = np.floor(x).astype(int).clip(0, len(cols) - 2)
    f = (x - k)[:, None]
    row = cols[k] * (1 - f) + cols[k + 1] * f
    img = np.broadcast_to(row[None], (h, w, 3)).copy()
    img *= np.linspace(1.08, 0.9, h)[:, None, None]  # lighter at the top
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))


def odds(n: int) -> str:
    return f"1 in {n:,}"


# ------------------------------------------------------------------ all


def compose(work: Path, fonts: Path, out: Path) -> None:
    job = json.loads((work / "framed.json").read_text())
    shot = job["shots"][0]
    cam, keys = shot["camera"], shot["keys"]
    bg = courtyard(work)
    bg = shadows(work, shot, bg)
    bg = hero_glow(work, shot, bg)
    img = Image.fromarray((np.clip(bg, 0, 1) * 255 + 0.5).astype(np.uint8)).convert("RGBA")
    fg = Image.open(work / "out" / "framed-all.png").convert("RGBA").resize((F.W, F.H), Image.LANCZOS)
    img.alpha_composite(fg)

    # twinkles round the hero
    hero = F.project_all(keys["hero_corners"], cam)
    x0, y0, x1, y1 = hero[:, 0].min(), hero[:, 1].min(), hero[:, 0].max(), hero[:, 1].max()
    for fx, fy, s in ((x1 - 0.01, y0 + 0.08, 44), (x0 + 0.03, y1 - 0.12, 30), (x1 + 0.015, y1 - 0.2, 24),
                      (x0 + 0.06, y0 + 0.13, 22)):
        twinkle(img, (fx * F.W, fy * F.H), s)

    # the odds across the top
    title = fit(fonts, odds(F.HERO[2]), F.BOX_TEXT, 0.085, 0.07, (255, 255, 255), width=78)
    tx = int((F.BOX_TEXT[0] + F.BOX_TEXT[2]) / 2 * F.W - title.width / 2)
    ty = int((F.BOX_TEXT[1] + F.BOX_TEXT[3]) / 2 * F.H - title.height / 2)
    img.alpha_composite(title, (tx, ty))

    # the hero's name and rarity, centred over its top
    cx = (x0 + x1) / 2 * F.W
    name = fit(fonts, F.HERO[1], (0, 0, 0.3, F.BOX_NAME[3] - F.BOX_NAME[1] + 0.028), 0.1, 0.06, (255, 255, 255))
    tag = fit(fonts, "OMNIPOTENT", (0, 0, 0.3, F.BOX_TAG[3] - F.BOX_TAG[1] + 0.028), 0.1, 0.06, rainbow_fill())
    tag_y = y0 * F.H - tag.height * 0.45  # over the slab's top edge, as the reference's tag over its hero
    name_y = tag_y - name.height + 4
    img.alpha_composite(name, (int(cx - name.width / 2), int(name_y)))
    img.alpha_composite(tag, (int(cx - tag.width / 2), int(tag_y)))

    out.mkdir(parents=True, exist_ok=True)
    final = img.convert("RGB")
    final.save(out / "thumbnail_framed.png", optimize=True)
    final.resize((768, 432), Image.LANCZOS).save(out / "thumbnail_framed_768.png", optimize=True)
    print("wrote", out / "thumbnail_framed.png")
