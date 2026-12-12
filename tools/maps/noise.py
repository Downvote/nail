"""Solid (3D) noise for painting materials: gradient noise, fBm, ridges and
Worley cells, evaluated at points in studs. A material painted from these
is the same wherever two faces meet, so grain, veins and bands run on
round an edge instead of stopping at a seam.

numpy and scipy only. Everything is seeded: the same seed paints the same
texture.
"""

from __future__ import annotations

import numpy as np
from scipy.spatial import cKDTree

_GRADS = np.array([
    [1, 1, 0], [-1, 1, 0], [1, -1, 0], [-1, -1, 0],
    [1, 0, 1], [-1, 0, 1], [1, 0, -1], [-1, 0, -1],
    [0, 1, 1], [0, -1, 1], [0, 1, -1], [0, -1, -1],
    [1, 1, 0], [-1, 1, 0], [0, -1, 1], [0, -1, -1],
], np.float64)


def smoothstep(a, b, x):
    t = np.clip((np.asarray(x, np.float64) - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def hash01(ids, seed: int = 0) -> np.ndarray:
    """A steady random number in [0, 1) for each integer id."""
    x = (np.asarray(ids, np.uint64) + np.uint64(seed) * np.uint64(0x9E3779B97F4A7C15)) & np.uint64(0xFFFFFFFFFFFFFFFF)
    x ^= x >> np.uint64(33)
    x *= np.uint64(0xFF51AFD7ED558CCD)
    x ^= x >> np.uint64(33)
    x *= np.uint64(0xC4CEB9FE1A85EC53)
    x ^= x >> np.uint64(33)
    return (x >> np.uint64(11)).astype(np.float64) / float(1 << 53)


class Noise:
    """Noise fields for one material, all drawn from `seed`."""

    def __init__(self, seed: int):
        self.seed = int(seed)
        rng = np.random.default_rng(self.seed)
        self.perm = np.concatenate([rng.permutation(256)] * 2).astype(np.int64)
        self._offsets = rng.uniform(-500, 500, size=(64, 3))
        self._k = 0

    def offset(self) -> np.ndarray:
        """A fresh offset, so two fields from one seed differ."""
        o = self._offsets[self._k % len(self._offsets)]
        self._k += 1
        return o

    # ------------------------------------------------------------ gradient

    def perlin(self, p) -> np.ndarray:
        """Gradient noise at points p (N, 3), about -1..1."""
        p = np.asarray(p, np.float64)
        pi = np.floor(p)
        f = p - pi
        i = pi.astype(np.int64) & 255
        u = f * f * f * (f * (f * 6 - 15) + 10)
        P = self.perm
        X, Y, Z = i[:, 0], i[:, 1], i[:, 2]
        A = P[X] + Y
        AA = P[A] + Z
        AB = P[A + 1] + Z
        B = P[X + 1] + Y
        BA = P[B] + Z
        BB = P[B + 1] + Z
        fx, fy, fz = f[:, 0], f[:, 1], f[:, 2]

        def g(h, x, y, z):
            gr = _GRADS[P[h] & 15]
            return gr[:, 0] * x + gr[:, 1] * y + gr[:, 2] * z

        ux, uy, uz = u[:, 0], u[:, 1], u[:, 2]
        x1 = g(AA, fx, fy, fz) + ux * (g(BA, fx - 1, fy, fz) - g(AA, fx, fy, fz))
        x2 = g(AB, fx, fy - 1, fz) + ux * (g(BB, fx - 1, fy - 1, fz) - g(AB, fx, fy - 1, fz))
        y1 = x1 + uy * (x2 - x1)
        x3 = g(AA + 1, fx, fy, fz - 1) + ux * (g(BA + 1, fx - 1, fy, fz - 1) - g(AA + 1, fx, fy, fz - 1))
        x4 = g(AB + 1, fx, fy - 1, fz - 1) + ux * (g(BB + 1, fx - 1, fy - 1, fz - 1) - g(AB + 1, fx, fy - 1, fz - 1))
        y2 = x3 + uy * (x4 - x3)
        return (y1 + uz * (y2 - y1)) * 1.1

    def fbm(self, p, octaves: int = 4, lacunarity: float = 2.0, gain: float = 0.5) -> np.ndarray:
        """Fractal noise, about -1..1."""
        p = np.asarray(p, np.float64)
        total = np.zeros(len(p))
        amp, norm, freq = 1.0, 0.0, 1.0
        for _ in range(octaves):
            total += amp * self.perlin(p * freq + self.offset())
            norm += amp
            amp *= gain
            freq *= lacunarity
        return total / norm * 1.4

    def ridged(self, p, octaves: int = 4, lacunarity: float = 2.0, gain: float = 0.5) -> np.ndarray:
        """Sharp crests where noise crosses zero, 0..1 (1 on a crest)."""
        p = np.asarray(p, np.float64)
        total = np.zeros(len(p))
        amp, norm, freq = 1.0, 0.0, 1.0
        for _ in range(octaves):
            total += amp * (1 - np.abs(self.perlin(p * freq + self.offset())))
            norm += amp
            amp *= gain
            freq *= lacunarity
        return np.clip(total / norm, 0, 1)

    def warp(self, p, amount: float, scale: float = 1.0, octaves: int = 3) -> np.ndarray:
        """p pushed about by noise (domain warping)."""
        p = np.asarray(p, np.float64)
        q = p * scale
        d = np.column_stack([self.fbm(q, octaves), self.fbm(q, octaves), self.fbm(q, octaves)])
        return p + amount * d

    # ------------------------------------------------------------ cells

    def cells(self, p, size: float, jitter: float = 0.9, stretch=(1.0, 1.0, 1.0)):
        """Worley cells about `size` studs across (scaled by `stretch` per
        axis). Returns (d1, d2, id, centre): distances to the nearest and
        second-nearest seed (in cell units), the nearest seed's id and its
        place (studs)."""
        p = np.asarray(p, np.float64)
        st = np.asarray(stretch, np.float64)
        q = p / (size * st)
        lo = np.floor(q.min(0)) - 2
        hi = np.floor(q.max(0)) + 3
        axes = [np.arange(lo[k], hi[k]) for k in range(3)]
        g = np.stack(np.meshgrid(*axes, indexing="ij"), -1).reshape(-1, 3)
        gi = g.astype(np.int64)
        ids = ((gi[:, 0] * 73856093) ^ (gi[:, 1] * 19349663) ^ (gi[:, 2] * 83492791)) & 0x7FFFFFFF
        jit = np.column_stack([hash01(ids, self.seed + k) for k in range(3)])
        seeds = g + 0.5 + (jit - 0.5) * jitter
        tree = cKDTree(seeds)
        d, idx = tree.query(q, k=2)
        return d[:, 0], d[:, 1], ids[idx[:, 0]], seeds[idx[:, 0]] * size * st

    def specks(self, p, size: float, density: float, radius: float, stretch=(1.0, 1.0, 1.0)):
        """Round specks: 1 at a speck's middle, falling to 0 at `radius`
        (in cells), on a `density` share of cells. Returns (mask, id)."""
        d1, _, ids, _ = self.cells(p, size, 1.0, stretch)
        keep = hash01(ids, self.seed + 77) < density
        r = radius * (0.6 + 0.8 * hash01(ids, self.seed + 78))
        m = np.where(keep, 1 - smoothstep(r * 0.55, r, d1), 0.0)
        return m, ids
