#!/usr/bin/env python3
"""The plaza's moving water, as three tileable textures with alpha, white
on clear, which the game lays over its plain blue water parts and slides
along (Server.Systems.Plaza, Client.Controllers.Plaza):

    water_fall.png   long white streaks down a waterfall's face, broken
                     here and there, a few thin bright threads among them;
    water_run.png    short flow lines on water running over a top;
    water_foam.png   white puffs and bubbles where a fall lands.

Each repeats seamlessly both ways (smooth noise made by filtering white
noise in the frequency domain is periodic by construction). Painted in the
reference's stylized way: soft-edged shapes in a few flat levels rather
than photographic detail.

    python3 tools/plaza/water.py [--preview PNG]
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent


def noise(h: int, w: int, fy: float, fx: float, rng: np.random.Generator) -> np.ndarray:
    """Periodic smooth noise, h x w, in [0, 1]: white noise low-passed with
    a Gaussian whose reach is fy cycles down the tile and fx across."""
    white = rng.standard_normal((h, w))
    ky = np.fft.fftfreq(h)[:, None] * h
    kx = np.fft.fftfreq(w)[None, :] * w
    gain = np.exp(-0.5 * ((ky / fy) ** 2 + (kx / fx) ** 2))
    n = np.real(np.fft.ifft2(np.fft.fft2(white) * gain))
    n -= n.min()
    return n / n.max()


def band(v: np.ndarray, lo: float, hi: float) -> np.ndarray:
    """0 below lo, 1 above hi, smooth between."""
    t = np.clip((v - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def levels(a: np.ndarray, steps: int = 4) -> np.ndarray:
    """A soft posterise: the stylized look's few flat levels, edges kept soft."""
    q = np.floor(a * steps) / steps
    return 0.6 * q + 0.4 * a


def fall(rng: np.random.Generator) -> np.ndarray:
    h, w = 512, 256
    yy, xx = np.mgrid[0:h, 0:w]
    # the streaks wander a little from side to side on their way down
    wobble = (noise(h, 1, 5, 1, rng)[:, 0][:, None] - 0.5) * 10.0
    across = noise(1, w, 1, 14, rng)[0]
    threads = noise(1, w, 1, 40, rng)[0]
    shifted = (xx + wobble).astype(int) % w
    along = noise(h, w, 4, 9, rng)  # where they thin and break
    streak = band(across[shifted] + 0.8 * (along - 0.5), 0.52, 0.7)
    thin = band(threads[shifted], 0.8, 0.86) * band(noise(h, w, 7, 30, rng), 0.4, 0.6)
    a = np.clip(0.8 * streak + 0.9 * thin, 0, 1)
    return levels(a) * 0.92


def run(rng: np.random.Generator) -> np.ndarray:
    h, w = 256, 256
    lines = band(noise(h, w, 4, 22, rng), 0.62, 0.74)
    dabs = band(noise(h, w, 10, 24, rng), 0.7, 0.8)
    return levels(np.clip(0.65 * lines + 0.5 * dabs, 0, 1)) * 0.85


def foam(rng: np.random.Generator) -> np.ndarray:
    h, w = 256, 256
    yy, xx = np.mgrid[0:h, 0:w]
    a = np.zeros((h, w))
    # puffs, each a soft disc, wrapped round the tile's edges
    for _ in range(70):
        cy, cx = rng.uniform(0, h), rng.uniform(0, w)
        r = rng.uniform(6, 26)
        dy = np.minimum(np.abs(yy - cy), h - np.abs(yy - cy))
        dx = np.minimum(np.abs(xx - cx), w - np.abs(xx - cx))
        d = np.hypot(dy, dx) / r
        a = np.maximum(a, band(1.0 - d, 0.0, 0.25) * rng.uniform(0.6, 1.0))
    # holes in them, and their edges broken up
    a *= 0.6 + 0.4 * band(noise(h, w, 8, 8, rng), 0.3, 0.6)
    bubbles = band(noise(h, w, 40, 40, rng), 0.78, 0.82)
    return levels(np.clip(a + 0.5 * bubbles, 0, 1)) * 0.95


def png(alpha: np.ndarray, path: Path) -> None:
    rgba = np.zeros(alpha.shape + (4,), np.uint8)
    rgba[..., :3] = 255
    rgba[..., 3] = np.round(np.clip(alpha, 0, 1) * 255).astype(np.uint8)
    Image.fromarray(rgba, "RGBA").save(path, optimize=True)
    print(f"wrote {path.name}: {alpha.shape[1]}x{alpha.shape[0]}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preview", type=Path, help="also write each texture tiled 2x2 over water blue")
    args = parser.parse_args()
    rng = np.random.default_rng(5)
    made = {"water_fall": fall(rng), "water_run": run(rng), "water_foam": foam(rng)}
    for name, a in made.items():
        png(a, HERE / f"{name}.png")
    if args.preview:
        tiles = []
        for a in made.values():
            t = np.tile(a, (2, 2))[:512, :512]
            if t.shape[0] < 512:
                t = np.vstack([t] * (512 // t.shape[0]))[:512]
            blue = np.array([0.47, 0.78, 0.94])
            tiles.append(blue * (1 - t[..., None]) + t[..., None])
        Image.fromarray((np.hstack(tiles) * 255).astype(np.uint8)).save(args.preview)
        print(f"wrote {args.preview}")


if __name__ == "__main__":
    main()
