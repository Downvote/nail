"""Paints a slab's or hammer's colour map in the workspace's hand-painted
style, so the bench and the menus look like they belong to the courtyard
and the plaza.

The workspace's textures (tools/plaza/atlas.png, atlas_env.png,
tools/courtyard/atlas.png) are painted, not rendered: broad patches of
soft, bright colour with crisp edges, light painted along the edges of
raised shapes and shade in the gaps, and almost no fine grain. The parts
wear only that colour (no normal, roughness or metal maps): the light is
in the paint. Measured, their median lightness is about 62 (CIE L*); the
slabs sat at 53 and the hammers at 37, and the hammers were twice as
grainy.

What a painter would do to a colour map:

  calm     flattened into patches of even colour with crisp edges, as a
           brush lays them (total-variation smoothing), harder for busy
           maps, until the grain left is the workspace's (GRAIN_MAX):
           granite's speckle becomes soft mottling;
  grade    the median lightness moved PULL of the way up to TARGET (or
           PULL_DOWN of the way down: pale stuff stays pale), the spread
           kept to SPREAD, the lightest softly held under white (SHOULDER)
           and black painted as dark grey (DARK_FLOOR), as the workspace's
           darkest joints are; colours CHROMA times as strong, softly held
           under CHROMA_MAX;
  bands    the lightness half gathered into BANDS soft steps, as painted
           shading is;
  light    painted light. On slabs, from the top left in the texture
           (LIGHT_DIR): from the normal map, slopes facing it lighter and
           those turned away darker (LIGHT), and from the picture itself,
           light areas read as raised (EMBOSS). On hammers, whose texture
           islands each lie their own way, from the hammer's shape instead
           (shape_light): a soft light from above its head (HAMMER_LIGHT),
           light rims along its sharp edges (RIM) and shade in its creases
           (CREASE);
  edges    from the normal map's curvature: raised edges lit and gaps
           shaded (CAVITY), the way the workspace's stones have light rims
           and dark joints; curvature weaker than CAVITY_MIN (fine dents)
           is left out.

Glowing texels (an Emissive mask) keep their colour; glitter (glowing
specks a texel or two across, by the thousand on stardust and celestial)
is taken out of the mask first (deglitter), leaving the round dots. The
light is turned down (LIGHT_STEPS) where painting it on would make the map
grainier than the workspace's (scales, bark). Blacks are lifted
afterwards (levels.lift), as for every colour map.

Work is in CIE Lab; maps come and go as sRGB floats (0..1).
"""

from __future__ import annotations

import numpy as np
from scipy.ndimage import binary_dilation, gaussian_filter, label, sobel
from skimage.color import lab2rgb, rgb2lab
from skimage.restoration import denoise_tv_chambolle

TARGET = 62.0
PULL = 0.7  # of the way up, for dark maps
PULL_DOWN = 0.2  # of the way down, for pale ones: marble stays white
SPREAD = 0.9
SHOULDER = 80.0  # L*: lighter than this is softly held under white
DARK_FLOOR = 34.0  # L*: black is painted as dark grey this light (the
DARK_TOE = 50.0  # workspace's darkest few percent), easing in below this
CHROMA = 1.25
CHROMA_MAX = 85.0
BANDS = 6
BAND_MIX = 0.5
BAND_SOFT = 0.35
LIGHT_DIR = np.array([-0.45, 0.55, 0.70]) / np.linalg.norm([-0.45, 0.55, 0.70])
LIGHT = 30.0
EMBOSS = 3.0
EMBOSS_PX = 3.0
CAVITY = 90.0
CAVITY_PX = 1.5
CAVITY_MIN = 0.04
CALM = (6.0, 12.0, 24.0, 48.0, 96.0)  # flattening strengths tried, in turn
GRAIN_MAX = (0.4, 1.0, 0.8, 1.4)  # grain left at most (see grain)
LIT_GRAIN_MAX = (0.5, 1.25, 0.9, 1.6)  # once lit (rims and joints add some)
LIGHT_CALM = 6.0  # the light's own flattening (L*)
LIGHT_STEPS = (1.0, 0.75, 0.55, 0.4, 0.3)  # shares of the light tried, in turn
# a hammer's own light, from its shape (its texture's islands lie every which way)
HAMMER_LIGHT = 12.0  # L*: soft light from above the head and in front, in the hammer's frame
HAMMER_LIGHT_DIR = np.array([-0.45, 0.55, -0.75]) / np.linalg.norm([-0.45, 0.55, -0.75])
RIM = 14.0  # L*: lit along its convex sharp edges
RIM_TEXELS = 2.5  # how wide, in texels
CREASE = 16.0  # L*: shaded along its concave ones
CREASE_TEXELS = 3.0
GLITTER = 9  # glowing specks smaller than this (texels) are glitter, and go
GLITTER_LOW = 4  # or smaller than this, where too few larger dots would be left
DOTS_MIN = 30  # glowing dots a glowing map keeps at least, where it has them


def to_lab(color: np.ndarray) -> np.ndarray:
    return rgb2lab(np.clip(color, 0, 1).astype(np.float64))


def to_rgb(lab: np.ndarray) -> np.ndarray:
    return np.clip(lab2rgb(lab), 0, 1)


def _half(L: np.ndarray) -> np.ndarray:
    H, W = L.shape[0] // 2 * 2, L.shape[1] // 2 * 2
    return L[:H, :W].reshape(H // 2, 2, W // 2, 2).mean((1, 3))


def grain(L: np.ndarray) -> tuple[float, float, float, float]:
    """How grainy a lightness map is, everywhere rather than at its edges
    (medians, so a stone's joints do not count, but speckle over the whole
    of it does): its detail finer than a texel or two, and its speckle two
    to six texels across; then the same at half the size, as a slab looks
    from the bench. The workspace's textures measure at most about
    (0.4, 0.95, 0.75, 1.35)."""
    out = []
    for M in (L, _half(L)):
        g1 = gaussian_filter(M, 1)
        out += [float(np.median(np.abs(M - g1))), float(np.median(np.abs(g1 - gaussian_filter(M, 3))))]
    return out[0], out[1], out[2], out[3]


def _calm_enough(g: tuple[float, float, float, float]) -> bool:
    return all(v <= m for v, m in zip(g, GRAIN_MAX))


def calm(lab: np.ndarray) -> tuple[np.ndarray, float]:
    """Flattened into patches (total-variation smoothing, which keeps edges
    sharp), each time harder, until its grain is the workspace's: busy
    maps (granite's speckle, stardust's glitter) flattened most."""
    for w in CALM:
        out = denoise_tv_chambolle(lab, weight=w, channel_axis=-1)
        if _calm_enough(grain(out[..., 0])):
            break
    return out, w


def deglitter(emit: np.ndarray) -> np.ndarray:
    """An emissive mask without its glitter: glowing specks a texel or two
    across (stardust's, celestial's thousands) go, round dots and pools stay.
    If too few dots would be left, only the very smallest specks go."""
    lab_, n = label(emit > 0.1)
    if n == 0:
        return emit
    areas = np.bincount(lab_.ravel())[1:]
    size = GLITTER if (areas >= GLITTER).sum() >= DOTS_MIN else GLITTER_LOW
    drop = np.concatenate([[False], areas < size])[lab_]
    if not drop.any() or (areas >= size).sum() == 0:
        return emit
    keep = np.concatenate([[False], areas >= size])[lab_]
    # each dropped speck's faint edge goes with it, not a kept dot's
    gone = binary_dilation(drop, iterations=2) & ~binary_dilation(keep, iterations=2)
    return np.where(gone, 0.0, emit)


def grade(lab: np.ndarray, weight: np.ndarray | None = None) -> np.ndarray:
    """Lightness toward the workspace's, colours stronger."""
    L = lab[..., 0]
    w = np.ones(L.shape) if weight is None else weight
    flat, ww = L.ravel(), w.ravel()
    order = np.argsort(flat)
    cum = np.cumsum(ww[order])
    med = float(flat[order][np.searchsorted(cum, cum[-1] / 2)]) if cum[-1] > 0 else 50.0
    mid = med + (PULL if med < TARGET else PULL_DOWN) * (TARGET - med)
    out = lab.copy()
    L2 = med + SPREAD * (L - med)
    # moved up: the light parts less, so they keep their detail under white
    fade = np.clip((100 - L2) / max(100 - med, 1e-6), 0, 1) if mid > med else 1.0
    L2 = L2 + (mid - med) * fade
    top = 100 - SHOULDER
    L2 = np.where(L2 > SHOULDER, SHOULDER + top * np.tanh((L2 - SHOULDER) / top), L2)
    f = DARK_FLOOR / DARK_TOE
    t = np.clip(L2 / DARK_TOE, 0, 1)
    L2 = np.where(L2 < DARK_TOE, DARK_TOE * (f + (1 - 2 * f) * t + f * t * t), L2)
    out[..., 0] = np.clip(L2, 0, 100)
    C = np.hypot(lab[..., 1], lab[..., 2])
    gain = CHROMA_MAX * np.tanh(C * CHROMA / CHROMA_MAX) / np.maximum(C, 1e-6)
    out[..., 1] = lab[..., 1] * gain
    out[..., 2] = lab[..., 2] * gain
    return out


def bands(L: np.ndarray) -> np.ndarray:
    """Lightness half gathered into BANDS soft steps (each step's level the
    middle of the lightness it gathers, so nothing darkens on the whole)."""
    u = np.clip(L, 0, 100) / 100 * BANDS - 0.5
    f = np.floor(u)
    e = np.clip((u - f - (1 - BAND_SOFT) / 2) / BAND_SOFT, 0, 1)
    stepped = (f + 0.5 + e * e * (3 - 2 * e)) / BANDS * 100
    return BAND_MIX * stepped + (1 - BAND_MIX) * L


def _unit_normal(normal: np.ndarray) -> np.ndarray:
    n = normal.astype(np.float64) * 2 - 1
    return n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6)


def light_from_normal(normal: np.ndarray) -> np.ndarray:
    """L* for painted light from the top left, from a tangent-space normal
    map (0..1): 0 where flat."""
    return LIGHT * (_unit_normal(normal) @ LIGHT_DIR - LIGHT_DIR[2])


def emboss(L: np.ndarray) -> np.ndarray:
    """L* for painted light from the picture: light areas read as raised."""
    H = gaussian_filter(L, EMBOSS_PX)
    gx, gy = sobel(H, 1) / 8, sobel(H, 0) / 8
    # light from the top left: x toward it is -, rows toward it are -
    return EMBOSS * (gx * LIGHT_DIR[0] - gy * LIGHT_DIR[1]) / np.hypot(LIGHT_DIR[0], LIGHT_DIR[1])


def cavity(normal: np.ndarray) -> np.ndarray:
    """L* for painted edges from a tangent-space normal map's curvature:
    raised edges lighter, gaps darker. The same whichever way the map's
    island lies."""
    n = _unit_normal(normal)
    nx = gaussian_filter(n[..., 0], CAVITY_PX)
    ny = gaussian_filter(n[..., 1], CAVITY_PX)
    c = sobel(nx, 1) / 8 - sobel(ny, 0) / 8  # +Y in the map is up the image
    c = c * (c * c / (c * c + CAVITY_MIN * CAVITY_MIN))
    return CAVITY * np.clip(c, -0.5, 0.5)


def shape_light(n: np.ndarray, edge: np.ndarray, crease: np.ndarray, texel: np.ndarray) -> np.ndarray:
    """L* per texel of a hammer's painted light, from its shape (per texel:
    unit normal n in the hammer's frame, studs to the nearest convex and
    concave sharp edge, studs across a texel): a soft light from above the
    head, light rims along its edges and shade in its creases, which read
    the same from any side."""
    rim = np.exp(-((edge / (RIM_TEXELS * texel)) ** 2))
    shade = np.exp(-((crease / (CREASE_TEXELS * texel)) ** 2))
    return HAMMER_LIGHT * (n @ HAMMER_LIGHT_DIR) + RIM * rim - CREASE * shade


def finish(painted: np.ndarray, light: np.ndarray | None, glow: np.ndarray | None,
           original: np.ndarray) -> np.ndarray:
    """A painted map graded and banded, `light` (L* to add) added, as much
    of it as keeps the grain the workspace's (LIGHT_STEPS), and glowing
    texels (`glow`, 0..1) given back their `original` colour."""
    out = grade(painted, None if glow is None else 1 - glow)
    out[..., 0] = bands(out[..., 0])
    if light is not None:
        # the light painted in flat shapes too: bumps a few texels across go
        light = denoise_tv_chambolle(light, weight=LIGHT_CALM)
        base = out[..., 0].copy()
        for k in LIGHT_STEPS:
            out[..., 0] = np.clip(base + k * light, 0, 100)
            if all(v <= m for v, m in zip(grain(out[..., 0]), LIT_GRAIN_MAX)):
                break
    if glow is not None:
        g = glow[..., None]
        out = out * (1 - g) + original * g
    return out


def style_slab(color: np.ndarray, normal: np.ndarray, glow: np.ndarray | None = None) -> np.ndarray:
    """A slab's colour map (sRGB floats, H x W x 3), painted, with light from
    its normal map and from its own picture. `glow`: its emissive mask,
    deglittered."""
    lab = to_lab(color)
    p, _ = calm(lab)
    light = light_from_normal(normal) + cavity(normal) + emboss(p[..., 0])
    return to_rgb(finish(p, light, glow, lab))


def style_hammer(color: np.ndarray, normal: np.ndarray | None, shape_light: np.ndarray,
                 glow: np.ndarray | None = None) -> np.ndarray:
    """A hammer's colour map (sRGB floats), painted, with `shape_light` (L*
    from its shape, per texel) and edges from its normal map."""
    lab = to_lab(color)
    light = shape_light + (0 if normal is None else cavity(normal))
    return to_rgb(finish(calm(lab)[0], light, glow, lab))


def style_plain(color: np.ndarray) -> np.ndarray:
    """A colour map with its light already painted in (a socket fitting's:
    occlusion and worn edges baked from its shape), only calmed, graded and
    banded."""
    lab = to_lab(color)
    return to_rgb(finish(calm(lab)[0], None, None, lab))
