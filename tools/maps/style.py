"""Makes a slab's, hammer's or socket fitting's colour map lighter and a
little calmer, keeping the texture it has.

The looks keep every map they were painted with (colour, normal,
roughness, metal, glow); only the colour map changes:

  soften   a light total-variation smoothing (which keeps edges sharp):
           the weakest of SOFTEN that takes the fine grain (see grain)
           down to KEEP of what it was, full size and half size, or to the
           workspace's (WORKSPACE), whichever is more. Granite's speckle
           and fur's strands soften; a calm map is barely touched;
  grade    the median lightness moved PULL of the way up to TARGET (or
           PULL_DOWN of the way down: pale stuff stays pale), the spread
           kept to SPREAD, the lightest softly held under white (SHOULDER)
           and black taken to dark grey (DARK_FLOOR); colours CHROMA times
           as strong, softly held under CHROMA_MAX, so the lighter colours
           do not wash out.

Glowing texels (an Emissive mask) keep their colour; glitter (glowing
specks a texel or two across, by the thousand on stardust and celestial)
is taken out of the mask first (deglitter), leaving the round dots. Blacks
are lifted afterwards (levels.lift), as for every colour map.

(This was first a full repaint in the workspace's style, light painted
in and the looks worn matte; it was dropped for this: "the old textures
were better, but still make them lighter like now and slightly less
noisy". docs/expansion.md has both.)

Work is in CIE Lab; maps come and go as sRGB floats (0..1).
"""

from __future__ import annotations

import numpy as np
from scipy.ndimage import binary_dilation, gaussian_filter, label
from skimage.color import lab2rgb, rgb2lab
from skimage.restoration import denoise_tv_chambolle

TARGET = 62.0
PULL = 0.7  # of the way up, for dark maps
PULL_DOWN = 0.2  # of the way down, for pale ones: marble stays white
SPREAD = 0.9
SHOULDER = 80.0  # L*: lighter than this is softly held under white
DARK_FLOOR = 34.0  # L*: black becomes dark grey this light (the
DARK_TOE = 50.0  # workspace's darkest few percent), easing in below this
CHROMA = 1.1
CHROMA_MAX = 85.0
SOFTEN = (0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 6.0, 8.0, 12.0, 16.0)  # smoothing strengths tried, in turn
KEEP = 0.5  # of its fine grain a map keeps
WORKSPACE = (0.37, 0.75)  # the workspace's fine grain, full and half size: no need to go below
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
    """Lightness toward the workspace's, colours a little stronger."""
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



def soften(lab: np.ndarray) -> tuple[np.ndarray, float]:
    """Lightly smoothed: the weakest of SOFTEN that leaves at most KEEP of
    its fine grain (full and half size), or the workspace's."""
    g0 = grain(lab[..., 0])
    goal = (max(KEEP * g0[0], WORKSPACE[0]), max(KEEP * g0[2], WORKSPACE[1]))
    for w in SOFTEN:
        out = denoise_tv_chambolle(lab, weight=w, channel_axis=-1)
        g = grain(out[..., 0])
        if g[0] <= goal[0] and g[2] <= goal[1]:
            break
    return out, w


def lighten(color: np.ndarray, glow: np.ndarray | None = None) -> np.ndarray:
    """A colour map (sRGB floats, H x W x 3) softened and graded; texels
    that glow (glow, 0..1 per texel) keep their colour."""
    lab = to_lab(color)
    out = grade(soften(lab)[0], None if glow is None else 1 - glow)
    if glow is not None:
        g = glow[..., None]
        out = out * (1 - g) + lab * g
    return to_rgb(out)
