"""Levels a slab's colour map so every material reads on the bench and in
the menus, however dark or pale its recipe paints it.

The recipes span a hundred and fifty times in brightness: void and
obsidian are all but black (a bright end of 0.006 in linear light), while
pearl and prism are near white (0.9). Under the same light the darkest
showed no texture at all and the palest washed out. `level` keeps each
material's hue and pattern but:

  1. gives a pattern too faint to see more contrast: where the bright
     end is less than CONTRAST_MIN times the dark end (10th percentile),
     the luminance is stretched about its median (by at most
     CONTRAST_MAX as a power);
  2. moves the bright end (90th percentile of linear luminance) toward
     MID, in log terms: a dark map keeps DARK_KEEP of its distance below
     MID, a pale one BRIGHT_KEEP of its distance above. So dark stays
     darker than pale, but within a range the light can show:
        bright end 0.006 -> 0.093   0.02 -> 0.13   0.05 -> 0.17
                   0.3   -> 0.3     0.6  -> 0.49   0.9  -> 0.65
     (dark maps are moved up far enough that lifting their blacks,
     below, leaves their pattern room to show)
  3. rolls off what would pass KNEE (by the brightest channel, so hues
     hold) instead of clipping.

Work is in linear light; the map comes and goes as sRGB floats (0..1).

`lift` is for every colour map, slabs, hammers and sockets alike: nothing
the game draws should read as black. Below TOE (linear luminance, about
sRGB 108) the luminance is raised along a smooth toe that takes black to
FLOOR (about sRGB 60, a dark charcoal) and meets the map unchanged at TOE.
A dark colour keeps its hue: it is scaled up (by at most STRETCH) and
grey makes up the rest, so a black grip turns charcoal and a near-black
violet a dark, greyish violet. Above TOE nothing changes.
"""

from __future__ import annotations

import numpy as np

MID = 0.3
DARK_KEEP = 0.3
BRIGHT_KEEP = 0.7
CONTRAST_MIN = 1.5
CONTRAST_MAX = 2.0
KNEE = 0.85
PERCENTILE = 90
FLOOR = 0.045
TOE = 0.15
STRETCH = 3.0


def to_linear(c: np.ndarray) -> np.ndarray:
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c: np.ndarray) -> np.ndarray:
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055)


def luminance(lin: np.ndarray) -> np.ndarray:
    return lin[..., 0] * 0.2126 + lin[..., 1] * 0.7152 + lin[..., 2] * 0.0722


def target(bright_end: float) -> float:
    """Where a map's bright end is moved to."""
    keep = DARK_KEEP if bright_end < MID else BRIGHT_KEEP
    return MID * (max(bright_end, 1e-4) / MID) ** keep


def level(color: np.ndarray) -> np.ndarray:
    """The colour map (sRGB floats, H x W x 3), levelled."""
    lin = to_linear(np.clip(color.astype(np.float64), 0, 1))
    y = np.maximum(luminance(lin), 1e-5)
    lo, mid, hi = np.percentile(y, [100 - PERCENTILE, 50, PERCENTILE])
    # 1. a faint pattern: stretch about the median
    spread = hi / max(lo, 1e-5)
    if spread < CONTRAST_MIN:
        power = min(np.log(CONTRAST_MIN) / np.log(max(spread, 1.0001)), CONTRAST_MAX)
        y2 = mid * (y / mid) ** power
        lin = lin * (y2 / y)[..., None]
        y = y2
        hi = float(np.percentile(y, PERCENTILE))
    # 2. the bright end into the readable range
    lin = lin * (target(hi) / hi)
    # 3. roll off past the knee, by the brightest channel
    top = lin.max(axis=-1)
    over = top > KNEE
    if np.any(over):
        room = 1 - KNEE
        rolled = KNEE + room * (1 - np.exp(-(top[over] - KNEE) / room))
        lin[over] *= (rolled / top[over])[..., None]
    return to_srgb(lin)


def lift(color: np.ndarray) -> np.ndarray:
    """The colour map (sRGB floats, H x W x 3) with its blacks lifted."""
    lin = to_linear(np.clip(color.astype(np.float64), 0, 1))
    y = luminance(lin)
    f = FLOOR / TOE
    t = np.clip(y / TOE, 0, 1)
    # f + (1 - 2f) t + f t^2: f at black, 1 with slope 1 at TOE
    y2 = np.where(y < TOE, TOE * (f + (1 - 2 * f) * t + f * t * t), y)
    gain = np.minimum(y2 / np.maximum(y, 1e-6), STRETCH)
    return to_srgb(lin * gain[..., None] + (y2 - y * gain)[..., None])


def bright_end(color: np.ndarray) -> float:
    """The 90th percentile of a colour map's linear luminance."""
    return float(np.percentile(luminance(to_linear(np.clip(color, 0, 1))), PERCENTILE))
