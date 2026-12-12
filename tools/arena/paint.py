"""Particle textures for the boss arenas (src/shared/BossArena.luau): a
looping flame, a smoke puff, a low mist, a soft glowing dot, a crystal
shard, a fluttering leaf, an ash flake and a pebble. All but the flame are
painted in white and greys, for the game to tint; the flame is painted in
its own colours. Soft edges everywhere; no streaks.

    python3 tools/arena/paint.py [outdir]

Writes PNGs (RGBA) into assets/maps/arena/ (or outdir) and a contact sheet
sheet.png beside them. Flipbooks are laid out as Roblox reads them: frames
left to right, then top to bottom."""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "maps" / "arena"


def smooth(a, lo, hi):
    t = np.clip((a - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def torus_noise(n: int, cells: int, seed: int, octaves: int = 4, tall: int = 1) -> np.ndarray:
    """fbm on an n x n torus (it tiles both ways), in 0..1. With `tall` > 1
    its blobs are that many times taller than wide."""
    rng = np.random.default_rng(seed)
    out = np.zeros((n, n))
    amp, total = 1.0, 0.0
    for o in range(octaves):
        cx = cells * 2 ** o
        cy = max(1, cx // tall)
        grid = rng.random((cy, cx))
        # periodic cubic upsampling
        zoom = ndimage.zoom(np.tile(grid, (3, 3)), (n / cy, n / cx), order=3, mode="grid-wrap", grid_mode=True)
        out += amp * zoom[n:2 * n, n:2 * n]
        total += amp
        amp *= 0.5
    out /= total
    return (out - out.min()) / (out.max() - out.min())


def coords(n: int):
    """x right, y up, both -1..1 over the cell."""
    v = (np.arange(n) + 0.5) / n * 2 - 1
    x, y = np.meshgrid(v, -v)
    return x, y


def rgba(rgb, alpha) -> np.ndarray:
    rgb = np.broadcast_to(np.asarray(rgb, float), alpha.shape + (3,))
    return np.concatenate([np.clip(rgb, 0, 1), np.clip(alpha, 0, 1)[..., None]], -1)


def save(img: np.ndarray, name: str, out: Path):
    a = img[..., 3:4]
    # colour bleeds out under the clear parts, so filtering never darkens the edges
    rgb = img[..., :3].copy()
    solid = a[..., 0] > 0.02
    if solid.any() and not solid.all():
        idx = ndimage.distance_transform_edt(~solid, return_distances=False, return_indices=True)
        rgb = rgb[idx[0], idx[1]]
    data = (np.concatenate([rgb, a], -1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(data, "RGBA").save(out / f"{name}.png", optimize=True)
    return data


def atlas(frames: list[np.ndarray], side: int) -> np.ndarray:
    n = frames[0].shape[0]
    img = np.zeros((n * side, n * side, 4))
    for i, f in enumerate(frames):
        r, c = divmod(i, side)
        img[r * n:(r + 1) * n, c * n:(c + 1) * n] = f
    return img


# --------------------------------------------------------------------------
def flame(n=256, frames=16) -> np.ndarray:
    """Fire, licking upward, as a 4 x 4 loop: a broad base that breaks into
    tongues and loose wisps towards the top. Its noise is periodic, and each
    frame moves it one sixteenth of the way up, so the loop has no seam.
    Everything stays inside its own cell (nothing bleeds into the next)."""
    x, y = coords(n)
    v = (y + 1) / 2  # 0 at the bottom of the cell, 1 at the top
    lick = torus_noise(n, 5, 11, 4, tall=2)
    sway = torus_noise(n, 2, 12, 3)
    out = []
    for f in range(frames):
        shift = int(round(f * n / frames))
        nz = np.roll(lick, -shift, axis=0)  # rows move up as f grows
        sw = np.roll(sway, -shift, axis=0)
        # it wavers more towards its tips
        u = x + (sw - 0.5) * 0.5 * v ** 1.2
        base, tip = 0.07, 0.93
        t = np.clip((v - base) / (tip - base), 0, 1)
        # broad and rounded at the base, drawn in towards the top
        width = 0.68 * (1 - t) ** 0.6 * np.clip(t / 0.1, 0, 1) ** 0.5
        d = np.abs(u) / np.maximum(width, 1e-3)
        heat = (1 - d ** 1.5) * (1 - 0.35 * t) - (nz - 0.4) * 1.5 * t ** 0.7
        heat = np.where((v < base) | (v > tip) | (width < 1e-3), -1, heat)
        # fade out towards the cell's edges, so filtering never reaches a neighbour
        heat -= np.clip((np.maximum(np.abs(x), np.abs(y)) - 0.9) / 0.08, 0, 1)
        a = smooth(heat, 0.0, 0.3) * smooth(v, base, base + 0.14)  # a soft foot, not a cut
        h = np.clip(heat * 1.15, 0, 1)
        stops = np.array([0.0, 0.25, 0.55, 0.85, 1.0])
        cols = np.array([[0.55, 0.08, 0.03], [0.95, 0.28, 0.05], [1.0, 0.55, 0.12],
                         [1.0, 0.82, 0.38], [1.0, 0.95, 0.75]])
        rgb = np.stack([np.interp(h, stops, cols[:, k]) for k in range(3)], -1)
        out.append(rgba(rgb, a))
    return atlas(out, 4)


def puff(n=256, seed=21, squash=1.0) -> np.ndarray:
    """A soft, billowing puff of smoke or mist, lit a little from above.
    `squash` > 1 flattens it into a low bank of mist."""
    x, y = coords(n)
    y = y * squash
    nz = torus_noise(n, 3, seed, 5)
    r = np.sqrt(x * x + y * y)
    body = 1 - r ** 1.6 + (nz - 0.5) * 0.9
    a = smooth(body, 0.05, 0.75) * 0.95
    shade = 0.78 + 0.22 * np.clip((y / squash + 1) / 2, 0, 1) + (nz - 0.5) * 0.12
    return rgba(np.stack([shade] * 3, -1), a)


def dot(n=64) -> np.ndarray:
    """A soft glowing dot: a bright core in a gentle halo."""
    x, y = coords(n)
    r = np.sqrt(x * x + y * y)
    a = np.clip(np.exp(-(r / 0.22) ** 2) * 0.9 + np.exp(-(r / 0.55) ** 2) * 0.35, 0, 1)
    a *= smooth(1 - r, 0.0, 0.15)
    return rgba((1, 1, 1), a)


def shard(n=128) -> np.ndarray:
    """A small crystal shard: a pointed prism, one side lit and one in
    shade, with a faint halo."""
    x, y = coords(n)
    ang = np.radians(18)
    u = x * np.cos(ang) - y * np.sin(ang)
    v = x * np.sin(ang) + y * np.cos(ang)
    hw = 0.26
    top, bot = 0.88, -0.78
    # width along its length: points at both ends, the top one longer
    w = np.where(v > 0.35, hw * (top - v) / (top - 0.35), np.where(v < -0.45, hw * (v - bot) / (-0.45 - bot), hw))
    w = np.clip(w, 0, None)
    inside = np.abs(u) < w
    edge = smooth(w - np.abs(u), 0.0, 0.035)
    side = smooth(u, -0.02, 0.02)  # 0 on the lit side, 1 in shade
    tone = 0.95 - 0.33 * side + 0.08 * np.exp(-(u / 0.02) ** 2)
    tone = tone - 0.12 * np.clip((0.35 - v) / 1.2, 0, 1)
    halo = np.exp(-((np.abs(u) / 0.5) ** 2 + (v / 1.0) ** 2) * 2.5) * 0.22
    a = np.maximum(np.where(inside, edge, 0), halo)
    rgb = np.where(inside[..., None], np.stack([tone] * 3, -1), 1.0)
    return rgba(rgb, a)


def _leaf_shape(u, v):
    """A pointed leaf along +v, from -0.85 (stem end) to 0.85 (tip)."""
    s = (v + 0.85) / 1.7
    w = 0.36 * np.clip(np.sin(np.pi * np.clip(s, 0, 1)), 0, 1) ** 0.75 * (1 - 0.25 * s)
    return s, w


def leaf(n=256, frames=(1.0, 0.55, 0.14, -0.55)) -> np.ndarray:
    """A leaf turning over as it falls, as a 2 x 2 loop: face on, edge on
    and back again (the back a shade darker)."""
    x, y = coords(n)
    ang = np.radians(-35)
    u0 = x * np.cos(ang) - y * np.sin(ang)
    v = x * np.sin(ang) + y * np.cos(ang)
    out = []
    for k in frames:
        squeeze = max(abs(k), 0.05)
        u = u0 / squeeze
        s, w = _leaf_shape(u, v)
        body = smooth(w - np.abs(u), 0.0, 0.03 / squeeze) * (s > 0) * (s < 1)
        stem = smooth(0.025 - np.abs(u0), 0, 0.012) * (v < -0.8) * (v > -0.98)
        a = np.maximum(body, stem)
        tone = 0.86 - 0.18 * np.clip(np.abs(u) / np.maximum(w, 1e-3), 0, 1) ** 2
        vein = np.exp(-(u / 0.02) ** 2) * 0.22  # the midrib
        side = np.abs(np.sin((v - np.abs(u) * 1.2) * 26)) ** 18 * 0.12 * (np.abs(u) < w * 0.9)
        tone = tone - vein - side
        if k < 0:
            tone = tone * 0.8
        out.append(rgba(np.stack([tone] * 3, -1), a))
    return atlas(out, 2)


def flake(n=128, frames=(1.0, 0.6, 0.2, -0.6)) -> np.ndarray:
    """A curled flake of ash turning as it drifts, as a 2 x 2 loop."""
    x, y = coords(n)
    th = np.arctan2(y, x)
    rng = np.random.default_rng(5)
    radius = 0.62 + sum(rng.uniform(0.04, 0.1) * np.sin(k * th + rng.uniform(0, 6.3)) for k in (2, 3, 5, 7))
    nz = torus_noise(n, 3, 31, 4)
    out = []
    for k in frames:
        squeeze = max(abs(k), 0.08)
        xs = x / squeeze
        r = np.sqrt(xs * xs + y * y)
        th2 = np.arctan2(y, xs)
        rad = np.interp(th2, np.linspace(-np.pi, np.pi, 721),
                        np.interp(np.linspace(-np.pi, np.pi, 721), th.ravel()[np.argsort(th.ravel())],
                                  radius.ravel()[np.argsort(th.ravel())]))
        a = smooth(rad - r, 0.0, 0.06) * (0.75 + 0.25 * nz)
        tone = 0.78 + (nz - 0.5) * 0.35 + 0.1 * np.clip(r / rad, 0, 1)
        if k < 0:
            tone = tone * 0.82
        out.append(rgba(np.stack([tone] * 3, -1), a))
    return atlas(out, 2)


def pebble(n=128) -> np.ndarray:
    """A small chipped stone, lit from the upper left."""
    x, y = coords(n)
    th = np.arctan2(y, x)
    rng = np.random.default_rng(8)
    k = 7
    angles = np.sort(rng.uniform(0, 2 * np.pi, k))
    radii = rng.uniform(0.58, 0.82, k)
    # a polygon's radius in every direction (straight chipped sides)
    rad = np.full(th.shape, 1.0)
    for i in range(k):
        a0, a1 = angles[i], angles[(i + 1) % k] + (2 * np.pi if i == k - 1 else 0)
        p0 = radii[i] * np.array([np.cos(a0), np.sin(a0)])
        p1 = radii[(i + 1) % k] * np.array([np.cos(a1), np.sin(a1)])
        nrm = np.array([p1[1] - p0[1], p0[0] - p1[0]])
        nrm /= np.linalg.norm(nrm)
        dist = abs(p0 @ nrm)
        cosang = np.cos(th) * nrm[0] + np.sin(th) * nrm[1]
        rad = np.minimum(rad, np.where(cosang > 1e-3, dist / np.maximum(cosang, 1e-3), 9))
    r = np.sqrt(x * x + y * y)
    a = smooth(rad - r, 0.0, 0.04)
    q = np.clip(r / rad, 0, 1)
    h = np.sqrt(np.clip(1 - q ** 2, 0, 1))
    nz = torus_noise(n, 4, 41, 4)
    gx = np.gradient(h + nz * 0.15, axis=1) * n * 0.08
    gy = np.gradient(h + nz * 0.15, axis=0) * n * 0.08
    nrm = np.stack([-gx, gy, np.ones_like(gx)], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    light = np.array([-0.5, 0.6, 0.62])
    light /= np.linalg.norm(light)
    tone = 0.35 + 0.65 * np.clip(nrm @ light, 0, 1)
    tone = tone * (0.85 + 0.15 * nz)
    return rgba(np.stack([tone] * 3, -1), a)


TEXTURES = {
    "flame": lambda: flame(),
    "puff": lambda: puff(),
    "mist": lambda: puff(seed=22, squash=2.4),
    "dot": lambda: dot(),
    "shard": lambda: shard(),
    "leaf": lambda: leaf(),
    "flake": lambda: flake(),
    "pebble": lambda: pebble(),
}


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    out.mkdir(parents=True, exist_ok=True)
    tiles = []
    for name, make in TEXTURES.items():
        data = save(make(), name, out)
        im = Image.fromarray(data, "RGBA").resize((256, 256), Image.LANCZOS)
        bg = Image.new("RGBA", (256, 256), (40, 34, 48, 255))
        bg.alpha_composite(im)
        tiles.append(bg)
        print(f"{name}: {data.shape[1]} x {data.shape[0]}")
    sheet = Image.new("RGB", (256 * len(tiles), 256))
    for i, t in enumerate(tiles):
        sheet.paste(t.convert("RGB"), (256 * i, 0))
    sheet.save(out / "sheet.png")


if __name__ == "__main__":
    main()
