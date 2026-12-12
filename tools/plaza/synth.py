"""Texture synthesis for the plaza atlas: seamless tiles quilted from a
sheet swatch, and variants of a tile that share its edges, so cells of
any variant laid side by side (or mirrored by whole rows and columns)
never show a seam, while their middles differ.

quilt(): toroidal image quilting (Efros and Freeman): the tile is laid
from k x k overlapping patches cut from the swatch (in any of its eight
turns and mirrorings), each chosen to agree with what is already laid
where they overlap and joined to it along the cheapest seam, the last
row and column wrapping round onto the first, so the tile repeats
without a seam and without the swatch's own stones repeating in place.

variant(): a second quilted tile's middle inside the first tile's rim:
the two are joined along the cheapest seam through a band round the
edge, so every variant keeps the first tile's edges exactly.

Needs numpy and OpenCV.
"""

from __future__ import annotations

import numpy as np


def _turns(img: np.ndarray) -> list[np.ndarray]:
    out = []
    for k in range(4):
        r = np.rot90(img, k)
        out += [r, r[:, ::-1]]
    return [np.ascontiguousarray(x) for x in out]


def _path(cost: np.ndarray) -> np.ndarray:
    """The cheapest top-to-bottom path through cost (rows, cols), moving at
    most one column a row: its column in every row."""
    rows, cols = cost.shape
    dp = cost.copy()
    back = np.zeros((rows, cols), np.int64)
    for r in range(1, rows):
        prev = dp[r - 1]
        left = np.concatenate([[np.inf], prev[:-1]])
        right = np.concatenate([prev[1:], [np.inf]])
        stack = np.stack([left, prev, right])
        k = np.argmin(stack, axis=0)
        dp[r] += stack[k, np.arange(cols)]
        back[r] = np.arange(cols) + k - 1
    out = np.zeros(rows, np.int64)
    out[-1] = int(np.argmin(dp[-1]))
    for r in range(rows - 1, 0, -1):
        out[r - 1] = back[r, out[r]]
    return out


def quilt(swatch: np.ndarray, n: int, k: int = 4, overlap: float = 0.35, seed: int = 0,
          candidates: int = 700, turns: bool = True, tol: float = 0.12) -> np.ndarray:
    """A seamless n x n tile (n divisible by k) quilted from swatch, which
    must be at least n / k * (1 + overlap) on a side."""
    assert n % k == 0, (n, k)
    rng = np.random.default_rng(seed)
    s = n // k
    o = max(2, int(round(s * overlap)))
    p = s + o
    pool = _turns(swatch) if turns else [swatch]
    pool = [x for x in pool if x.shape[0] >= p and x.shape[1] >= p]
    assert pool, f"swatch {swatch.shape} smaller than a patch {p}"
    out = np.zeros((n, n, 3))
    filled = np.zeros((n, n), bool)
    for i in range(k):
        for j in range(k):
            ys = (i * s + np.arange(p)) % n
            xs = (j * s + np.arange(p)) % n
            old = out[np.ix_(ys, xs)]
            have = filled[np.ix_(ys, xs)]
            picks = []
            for _ in range(candidates):
                t = pool[rng.integers(len(pool))]
                y = rng.integers(0, t.shape[0] - p + 1)
                x = rng.integers(0, t.shape[1] - p + 1)
                picks.append(t[y:y + p, x:x + p])
            cand = np.stack(picks)
            if have.any():
                err = (((cand - old[None]) ** 2).sum(-1) * have[None]).sum((1, 2))
                best = err.min()
                ok = np.flatnonzero(err <= best * (1 + tol) + 1e-9)
                patch = cand[rng.choice(ok)]
            else:
                patch = cand[0]
            diff = ((patch - old) ** 2).sum(-1) * have
            take = np.ones((p, p), bool)
            if j > 0:  # the patch to the left
                c = _path(diff[:, :o])
                take &= np.arange(p)[None, :] >= c[:, None]
            if j == k - 1:  # wrapping onto the row's first patch
                c = _path(diff[:, s:]) + s
                take &= np.arange(p)[None, :] <= c[:, None]
            if i > 0:  # the patch above
                r = _path(diff[:o, :].T)
                take &= np.arange(p)[:, None] >= r[None, :]
            if i == k - 1:  # wrapping onto the column's first patch
                r = _path(diff[s:, :].T) + s
                take &= np.arange(p)[:, None] <= r[None, :]
            take |= ~have
            soft = _soften(take.astype(float), have)
            out[np.ix_(ys, xs)] = patch * soft[..., None] + old * (1 - soft[..., None])
            filled[np.ix_(ys, xs)] = True
    return out


def _soften(mask: np.ndarray, have: np.ndarray) -> np.ndarray:
    """A seam's mask feathered over a pixel either side (only where both
    sides exist)."""
    import cv2

    soft = cv2.GaussianBlur(mask, (0, 0), 0.8)
    return np.where(have, soft, 1.0)


def variant(base: np.ndarray, other: np.ndarray, band: float = 0.24, sides_only: bool = False) -> np.ndarray:
    """base's rim (a band round its edge, cut along the cheapest seam
    between the two) round other's middle: the result has base's edges
    exactly. Both are n x n."""
    n = base.shape[0]
    w = max(4, int(round(n * band)))
    diff = ((base - other) ** 2).sum(-1)
    keep = np.zeros((n, n), bool)  # True: base
    span = np.arange(w)
    if sides_only:
        # courses: only the left and right edges need to agree
        c = _path(diff[:, 1:w - 1]) + 1
        keep[:, :w] = span[None, :] <= c[:, None]
        c = _path(diff[:, n - w + 1:n - 1]) + 1
        keep[:, n - w:] = span[None, :] >= c[:, None]
        import cv2

        soft = cv2.GaussianBlur(keep.astype(float), (0, 0), 0.8)
        soft[:, :2], soft[:, -2:] = 1, 1
        return base * soft[..., None] + other * (1 - soft[..., None])
    keep[:w, :w] = keep[:w, -w:] = keep[-w:, :w] = keep[-w:, -w:] = True
    mid = slice(w, n - w)
    # top and bottom bands: a path along each, across the columns between the corners
    r = _path(diff[1:w - 1, mid].T) + 1
    keep[:w, mid] = span[:, None] <= r[None, :]
    r = _path(diff[n - w + 1:n - 1, mid].T) + 1
    keep[n - w:, mid] = span[:, None] >= r[None, :]
    c = _path(diff[mid, 1:w - 1]) + 1
    keep[mid, :w] = span[None, :] <= c[:, None]
    c = _path(diff[mid, n - w + 1:n - 1]) + 1
    keep[mid, n - w:] = span[None, :] >= c[:, None]
    import cv2

    soft = cv2.GaussianBlur(keep.astype(float), (0, 0), 0.8)
    # the outermost two pixels are base's exactly
    soft[:2], soft[-2:], soft[:, :2], soft[:, -2:] = 1, 1, 1, 1
    return base * soft[..., None] + other * (1 - soft[..., None])


# ---------------------------------------------------------------- drawn stonework
#
# Cobbles, slabs and walls drawn here as seamless tiles in the sheets'
# colours and painted manner (a light rim on the stones' upper left, a
# darker one lower right, a soft shadow in the mortar, the swatch's own
# grain on every stone), so they repeat without a seam and with no stone
# standing out to repeat. A layout is a list of stones; a variant keeps
# the stones that touch the tile's rim and lays new ones in its middle, so
# every variant shares the first tile's edges.

def _wrap_tile(a: np.ndarray) -> np.ndarray:
    return np.tile(a, (3, 3) + (1,) * (a.ndim - 2))


def _mid(a: np.ndarray, n: int) -> np.ndarray:
    return a[n:2 * n, n:2 * n]


def _labels_voronoi(sites: np.ndarray, weights: np.ndarray, n: int) -> np.ndarray:
    """Each pixel's stone in a toroidal power diagram of the sites (x, y)."""
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32) + 0.5
    best = np.full((n, n), np.inf, np.float32)
    lab = np.zeros((n, n), np.int32)
    for i, ((sx, sy), w) in enumerate(zip(sites, weights)):
        dx = np.abs(xx - sx)
        dx = np.minimum(dx, n - dx)
        dy = np.abs(yy - sy)
        dy = np.minimum(dy, n - dy)
        d = dx * dx + dy * dy - w
        m = d < best
        best[m] = d[m]
        lab[m] = i
    return lab


def cobble_layout(n: int, rng: np.random.Generator, count: int = 30, keep: list | None = None,
                  rim: float = 0.0) -> list[dict]:
    """Stones of varied size: sites jittered off a grid, a few weighted to
    grow big. keep: stones to keep (those within `rim` of the edge kept,
    the rest laid afresh)."""
    stones = []
    if keep is not None:
        for s in keep:
            x, y = s["at"]
            if min(x, n - x, y, n - y) < rim:
                stones.append(s)
    k = int(round(np.sqrt(count)))
    cell = n / k
    for gy in range(k):
        for gx in range(k):
            x = (gx + 0.5 + rng.uniform(-0.3, 0.3)) * cell
            y = (gy + 0.5 + rng.uniform(-0.3, 0.3)) * cell
            if keep is not None:
                if min(x, n - x, y, n - y) < rim + cell * 0.55:
                    continue
            stones.append({"at": (x % n, y % n), "w": float(rng.choice([0.0, 0.0, 0.25, 0.6, 1.1])) * cell * cell * 0.35,
                           "seed": int(rng.integers(1 << 30))})
    return stones


def rows_layout(n: int, rng: np.random.Generator, heights, lengths, keep: list | None = None,
                rim: float = 0.0) -> list[dict]:
    """Courses of blocks (slabs, wall stones): rows of the given heights
    (pixels, summing to n), each cut at joints spaced `lengths` (lo, hi)
    apart, wrapping round. keep: another layout of the same rows whose
    blocks within `rim` of the left and right edges are kept; the rest
    are cut afresh (rows meet the top and bottom edges in mortar, so
    those need not agree)."""
    rows, y = [], 0.0
    for h in heights:
        rows.append((y, y + h))
        y += h
    assert abs(y - n) < 1e-6, (y, n)
    lo_len, hi_len = lengths
    joints: list[list[float]] = []
    for r in range(len(rows)):
        old = sorted({s["x0"] % n for s in keep if s["row"] == r}) if keep is not None else None
        if old is not None:
            left = [x for x in old if x < rim]
            right = [x for x in old if x > n - rim]
            a = min([x for x in old if x >= rim], default=None)
            b = max([x for x in old if x <= n - rim], default=None)
            left += [a] if a is not None else []
            right = ([b] if b is not None and b != a else []) + right
            js = left[:]
            x = left[-1]
            end = right[0] if right else left[0] + n
            while end - x > hi_len:
                step = rng.uniform(lo_len, hi_len)
                if end - (x + step) < lo_len:
                    step = (end - x) / 2
                x += step
                js.append(x)
            js += right
            joints.append(sorted({float(v) % n for v in js}))
            continue
        x = rng.uniform(0, hi_len)
        js = [x]
        while True:
            step = rng.uniform(lo_len, hi_len)
            if x + n - (js[-1] + step) < lo_len:
                break
            js.append(js[-1] + step)
        joints.append(sorted(v % n for v in js))
    stones = []
    for r, (y0, y1) in enumerate(rows):
        js = joints[r]
        for i, a in enumerate(js):
            b = js[i + 1] if i + 1 < len(js) else js[0] + n
            seed = (r * 7919 + int(round(a * 64))) * 2654435761 % (1 << 30)
            stones.append({"row": r, "x0": a, "x1": b, "y0": y0, "y1": y1, "seed": seed})
    return stones


def _labels_rows(stones: list[dict], n: int) -> np.ndarray:
    lab = np.full((n, n), -1, np.int32)
    xs = np.arange(n) + 0.5
    for i, s in enumerate(stones):
        y0, y1 = int(round(s["y0"])), int(round(s["y1"]))
        for shift in (-n, 0):
            m = (xs >= s["x0"] + shift) & (xs < s["x1"] + shift)
            lab[y0:y1, m] = i
    assert (lab >= 0).all(), "a gap in the courses"
    return lab


def draw_stones(lab: np.ndarray, stones: list[dict], look: dict, n: int) -> np.ndarray:
    """A tile from a label map (each pixel's stone, toroidal): stones with
    rounded corners in mortar, each its own shade of the look's stone
    colour with the swatch's grain, a light rim upper left, a dark one
    lower right, a shadow cast into the mortar lower right, moss in the
    mortar."""
    import cv2

    big = _wrap_tile(lab)
    edge = np.zeros_like(big, np.uint8)
    edge[:, 1:] |= (big[:, 1:] != big[:, :-1])
    edge[1:, :] |= (big[1:, :] != big[:-1, :])
    inside = cv2.distanceTransform((1 - edge).astype(np.uint8), cv2.DIST_L2, 5)
    stone = (inside > look["mortar"]).astype(np.uint8)
    r = look["round"]
    if r > 0:
        ker = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1))
        stone = cv2.morphologyEx(stone, cv2.MORPH_OPEN, ker)
    soft = cv2.GaussianBlur(stone.astype(np.float32), (0, 0), 0.7)
    depth = cv2.distanceTransform(stone, cv2.DIST_L2, 5)
    sm = cv2.GaussianBlur(depth, (0, 0), 1.2)
    gy, gx = np.gradient(sm)
    norm = np.hypot(gx, gy) + 1e-6
    # facing up-left (into the light) where the depth falls toward the upper left
    facing = (gx + gy) / norm / np.sqrt(2)
    bevel = np.exp(-depth / look["bevel"])
    light = np.clip(facing, 0, 1) * bevel
    dark = np.clip(-facing, 0, 1) * bevel
    # each stone's own shade and grain
    # stones cut by the tile's edge show in every variant (their halves
    # must meet their other halves in the next tile, whichever variant it
    # is): those stay one shade and plain, so nothing stands out where the
    # tiles repeat; the rest take the variant's `salt` into their seed
    salt = int(look.get("salt", 0))
    cut = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]])).tolist())
    plain = look.get("edge_vary", 0.35)
    rng_cols = np.zeros((len(stones), 3))
    offs = np.zeros((len(stones), 2), int)
    for i, s in enumerate(stones):
        crossing = i in cut
        g = np.random.default_rng(s["seed"] if crossing or not salt else (s["seed"] * 31 + salt * 7919) % (1 << 30))
        f = plain if crossing else 1.0
        k = 1 + g.normal(0, look["vary"] * f)
        hue = g.normal(0, look["hue"] * f, 3)
        rng_cols[i] = np.clip(look["stone"] * k * (1 + hue), 0, 1)
        offs[i] = g.integers(0, look["grain"].shape[0], 2)
    base = rng_cols[big]
    grain = look["grain"]
    gh, gw = grain.shape
    yy, xx = np.mgrid[0:big.shape[0], 0:big.shape[1]]
    gv = grain[(yy + offs[big, 0]) % gh, (xx + offs[big, 1]) % gw][..., None]
    # a stone's own light: a soft swell toward its middle, and the light rim
    swell = np.clip(depth / (look["bevel"] * 3), 0, 1)[..., None]
    col = base * (1 + gv * look["grain_k"]) * (0.96 + 0.06 * swell)
    col = col * (1 + look["rim_light"] * light[..., None] - look["rim_dark"] * dark[..., None])
    # mortar, with moss here and there and the stones' shadow cast into it
    shadow = cv2.GaussianBlur(np.roll(stone, (look["cast"], look["cast"]), (0, 1)).astype(np.float32), (0, 0), 1.5)
    mortar = look["mortar_col"][None, None, :] * (1 - 0.35 * shadow[..., None])
    moss = look.get("moss")
    if moss is not None:
        mn = mottle(n, look["seed"], broad=look["moss_scale"], fine=look["moss_scale"] / 3)
        if salt:
            # the base tile's moss along the edges, the variant's own inside
            own = mottle(n, look["seed"] + salt, broad=look["moss_scale"], fine=look["moss_scale"] / 3)
            a = np.minimum(np.arange(n), n - 1 - np.arange(n))
            d = np.minimum(a[:, None], a[None, :])
            w = np.clip((d - n * 0.08) / (n * 0.12), 0, 1)
            mn = mn * (1 - w) + own * w
        mn = _wrap_tile(mn)
        amt = np.clip((mn - look["moss_cut"]) * 1.5, 0, 1)[..., None]
        mortar = mortar * (1 - amt) + moss[None, None, :] * amt
        # moss creeping onto the stones' edges
        creep = amt[..., 0] * np.exp(-depth / 2.5) * 0.8
        col = col * (1 - creep[..., None]) + moss[None, None, :] * creep[..., None]
    out = col * soft[..., None] + mortar * (1 - soft[..., None])
    return np.clip(_mid(out, n), 0, 1)


def mottle(n: int, seed: int, broad: float = 6.0, fine: float = 1.4) -> np.ndarray:
    """A seamless painterly mottle, unit spread: broad soft blotches and a
    fine grain (wrapping round, so a stone sampling it anywhere is fine)."""
    import cv2

    rng = np.random.default_rng(seed)
    out = np.zeros((n, n), np.float32)
    for sigma, k in ((broad, 0.65), (fine, 0.35)):
        g = _mid(cv2.GaussianBlur(_wrap_tile(rng.normal(0, 1, (n, n)).astype(np.float32)), (0, 0), sigma), n)
        out += k * g / (g.std() + 1e-6)
    return out / out.std()


# ---------------------------------------------------------------- grass with flowers

def flower_sprites(swatch: np.ndarray) -> list[tuple[np.ndarray, np.ndarray]]:
    """The swatch's white flowers, each cut out with a soft alpha (colour,
    alpha), and the grass under them filled in. Returns (sprites, grass)."""
    import cv2

    hsv = cv2.cvtColor((swatch * 255).astype(np.uint8), cv2.COLOR_RGB2HSV)
    white = ((hsv[..., 1] < 70) & (hsv[..., 2] > 170)) | ((hsv[..., 0] < 30) & (hsv[..., 1] > 120) & (hsv[..., 2] > 200))
    white = cv2.morphologyEx(white.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    count, lab, stats, _ = cv2.connectedComponentsWithStats(white)
    sprites = []
    h, w = white.shape
    for i in range(1, count):
        x, y, bw, bh, area = stats[i]
        if area < 30 or x <= 1 or y <= 1 or x + bw >= w - 1 or y + bh >= h - 1:
            continue
        pad = 3
        x0, y0, x1, y1 = max(0, x - pad), max(0, y - pad), min(w, x + bw + pad), min(h, y + bh + pad)
        m = (lab[y0:y1, x0:x1] == i).astype(np.float32)
        m = cv2.GaussianBlur(cv2.dilate(m, np.ones((3, 3), np.uint8)), (0, 0), 0.8)
        sprites.append((swatch[y0:y1, x0:x1].copy(), np.clip(m * 1.4, 0, 1)))
    # the grass under them: copied from grass nearby (the swatch wraps
    # round), not smeared in, so it keeps its blades
    loose = ((hsv[..., 1] < 110) & (hsv[..., 2] > 140)).astype(np.uint8)  # petals' shaded edges too
    gaps = cv2.dilate(white | loose, np.ones((9, 9), np.uint8)).astype(bool)
    grass = swatch.copy()
    todo = gaps.copy()
    for d in range(6, max(h, w), 3):
        if not todo.any():
            break
        for dy, dx in ((0, d), (d, 0), (0, -d), (-d, 0), (d, d), (-d, d), (d, -d), (-d, -d)):
            src_gap = np.roll(gaps, (dy, dx), (0, 1))
            ok = todo & ~src_gap
            grass[ok] = np.roll(swatch, (dy, dx), (0, 1))[ok]
            todo &= ~ok
    return sprites, grass


def scatter_flowers(tile: np.ndarray, sprites, spots: list[dict]) -> np.ndarray:
    """Flowers pasted (wrapping round) at spots: {at, sprite, scale, turn}."""
    import cv2

    n = tile.shape[0]
    out = _wrap_tile(tile).copy()
    for s in spots:
        img, a = sprites[s["sprite"] % len(sprites)]
        k = s["scale"]
        img = cv2.resize(img, None, fx=k, fy=k, interpolation=cv2.INTER_CUBIC)
        a = cv2.resize(a, None, fx=k, fy=k, interpolation=cv2.INTER_CUBIC)
        img, a = np.rot90(img, s["turn"]), np.rot90(a, s["turn"])
        h, w = a.shape
        # a soft shadow under it
        sh = cv2.GaussianBlur(a, (0, 0), 1.6) * 0.35
        for oy in (0, n, -n):
            for ox in (0, n, -n):
                y = int(s["at"][1] - h / 2) + n + oy
                x = int(s["at"][0] - w / 2) + n + ox
                if y < 0 or x < 0 or y + h > 3 * n or x + w > 3 * n:
                    continue
                reg = out[y + 2:y + 2 + h, x + 2:x + 2 + w]
                if reg.shape[:2] == sh.shape:
                    reg *= (1 - sh[..., None])
                reg = out[y:y + h, x:x + w]
                reg[:] = reg * (1 - a[..., None]) + img * a[..., None]
    return np.clip(_mid(out, n), 0, 1)


def flower_spots(n: int, rng: np.random.Generator, count: int, sprites: int, keep: list | None = None,
                 rim: float = 0.0, size: float = 1.0) -> list[dict]:
    spots = []
    if keep is not None:
        spots = [s for s in keep if min(s["at"][0], n - s["at"][0], s["at"][1], n - s["at"][1]) < rim]
    tries = 0
    while len(spots) < count and tries < 4000:
        tries += 1
        x, y = rng.uniform(0, n, 2)
        if keep is not None and min(x, n - x, y, n - y) < rim + n * 0.06:
            continue
        ok = True
        for s in spots:
            dx = min(abs(s["at"][0] - x), n - abs(s["at"][0] - x))
            dy = min(abs(s["at"][1] - y), n - abs(s["at"][1] - y))
            if np.hypot(dx, dy) < n * 0.11:
                ok = False
                break
        if ok:
            spots.append({"at": (float(x), float(y)), "sprite": int(rng.integers(sprites)),
                          "scale": float(rng.uniform(0.75, 1.05) * size), "turn": int(rng.integers(4))})
    return spots
