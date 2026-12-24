"""Snow for the courtyard at Christmas (request: "you should add christmas
decor and add snow on top of the roof").

Everything here is a closed or ground-hugging shell with smooth normals,
drawn with one small tiling texture (snow_texture) laid out in studs, so a
whole roof costs no more texture than a crate's cap. Its places come from
tools/courtyard/build.py (the station's frame: the ground at y 0, the bench
camera at z 12.1 looking down -Z).

* roof(): a blanket on each slope of a roof, thick enough to be seen from
  the bench, which looks up at the eaves: a rounded, lumpy lip hangs over
  the eave.
* icicles(): under that lip.
* cap(): a pillow of snow on something flat (a beam, a crate, a wall).
* ground(): drifts and patches on the paving, thickest against what stands
  there, leaving the way down the middle clear.
* field(): the grass beyond the gate, snowed over.
"""

from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from PIL import Image

TILE = 6.0  # studs one repeat of the snow's texture covers


class Shell:
    """Triangles with a normal and a layout (studs) per corner."""

    def __init__(self):
        self.p: list[np.ndarray] = []  # (T, 3, 3)
        self.n: list[np.ndarray] = []
        self.uv: list[np.ndarray] = []  # (T, 3, 2) studs

    def add(self, p, n, uv) -> None:
        # squashed triangles (a grid's poles) go
        area = np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1)
        keep = area > 1e-6
        self.p.append(p[keep])
        self.n.append(n[keep])
        self.uv.append(uv[keep])

    def arrays(self):
        return np.concatenate(self.p), np.concatenate(self.n), np.concatenate(self.uv)

    def triangles(self) -> int:
        return sum(len(p) for p in self.p)


def grid(shell: Shell, P: np.ndarray, uv: np.ndarray, closed: bool = False) -> None:
    """A sheet of (nu, nv, 3) points; its front is d/du x d/dv. `closed`:
    the first and last rows along v are the same line."""
    du = np.gradient(P, axis=0)
    dv = np.gradient(P, axis=1)
    if closed:
        wrap = np.concatenate([P[:, -2:-1], P, P[:, 1:2]], axis=1)
        dv = (wrap[:, 2:] - wrap[:, :-2]) / 2
    N = np.cross(du, dv)
    ln = np.linalg.norm(N, axis=2, keepdims=True)
    bad = ln[..., 0] < 1e-9
    N = N / np.maximum(ln, 1e-9)
    N[bad] = [0.0, 1.0, 0.0]
    a, b, c, d = (slice(None, -1), slice(None, -1)), (slice(1, None), slice(None, -1)), \
        (slice(1, None), slice(1, None)), (slice(None, -1), slice(1, None))

    def tris(M):
        k = M.shape[2]
        one = np.stack([M[a], M[b], M[c]], axis=2).reshape(-1, 3, k)
        two = np.stack([M[a], M[c], M[d]], axis=2).reshape(-1, 3, k)
        return np.concatenate([one, two])

    shell.add(tris(P), tris(N), tris(uv))


def _lattice(ix, iy, seed):
    with np.errstate(over="ignore"):
        h = (ix.astype(np.int64).astype(np.uint32) * np.uint32(0x8DA6B343)) ^ \
            (iy.astype(np.int64).astype(np.uint32) * np.uint32(0xD8163841)) ^ \
            np.uint32((seed * 0x9E3779B9) & 0xFFFFFFFF)
        h ^= h >> np.uint32(15)
        h *= np.uint32(0x2C1B3C6D)
        h ^= h >> np.uint32(12)
        h *= np.uint32(0x297A2D39)
        h ^= h >> np.uint32(15)
    return h.astype(np.float64) / 4294967296.0


def noise(x, y, seed: int = 0, wrap: int | None = None) -> np.ndarray:
    """Smooth noise 0..1 at (x, y); `wrap`: it repeats every so many units."""
    x, y = np.asarray(x, float), np.asarray(y, float)
    ix, iy = np.floor(x), np.floor(y)
    fx, fy = x - ix, y - iy
    wx, wy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)

    def at(i, j):
        if wrap:
            i, j = np.mod(i, wrap), np.mod(j, wrap)
        return _lattice(i, j, seed)

    return ((at(ix, iy) * (1 - wx) + at(ix + 1, iy) * wx) * (1 - wy)
            + (at(ix, iy + 1) * (1 - wx) + at(ix + 1, iy + 1) * wx) * wy)


def fbm(x, y, seed: int = 0, octaves: int = 3) -> np.ndarray:
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total = total + amp * noise(np.asarray(x) * 2 ** o + 13.7 * o, np.asarray(y) * 2 ** o - 9.1 * o, seed + o)
        norm += amp
        amp *= 0.5
    return total / norm


# ---------------------------------------------------------------- roofs

# (x of the outer wall, x of the aisle posts), as build.py's two halls have
# them: eaves on y 11.8, 44.5 long about z -8.25, 34 degrees, 0.9 overhang
PLATE, LENGTH, MIDDLE, PITCH, OVERHANG = 11.8, 44.5, -8.25, 34.0, 0.9
TILES = 0.34  # how far the tiles stand out of the deck


def roof(shell: Shell, x0: float, x1: float, seed: int) -> list[np.ndarray]:
    """Both slopes of the roof between x0 and x1. Returns, for the slope
    toward the aisle, points along the bottom of its lip (for icicles)."""
    a = math.radians(PITCH)
    ca, sa = math.cos(a), math.sin(a)
    xc, span = (x0 + x1) / 2, abs(x1 - x0)
    ridge = PLATE + span / 2 * math.tan(a)
    slope = (span / 2 + OVERHANG) / ca
    # the aisle's side: +x for the smithy (left), -x for the hall (right)
    aisle = 1 if xc < 0 else -1
    lip: list[np.ndarray] = []
    for s in (1, -1):
        near = s == aisle
        L = LENGTH + 2 * OVERHANG + 0.5
        nz = int(L / (0.42 if near else 1.3))
        z = np.linspace(MIDDLE - L / 2, MIDDLE + L / 2, nz + 1)
        # each station's edge: how far the lip hangs over the eave and how
        # thick it is, in rounded lumps like snow about to slide
        lump = np.abs(np.sin(z * 0.62 + 2.2 * noise(z * 0.23, 0 * z, seed) * 3.0)) ** 0.6
        over = 0.28 + 0.3 * lump + 0.18 * noise(z * 0.9, 0 * z + 5, seed + 3)
        hang = 0.12 + 0.62 * lump * (0.55 + 0.75 * noise(z * 0.31, 0 * z + 9, seed + 7))
        thick = 0.62 + 0.3 * noise(z * 0.35, 0 * z + 2, seed + 5) + 0.16 * lump
        # tapering off at the gables
        end = np.clip(np.minimum(z - z[0], z[-1] - z) / 0.9, 0, 1)
        end = np.sqrt(1 - (1 - end) ** 2)
        ns = 13 if near else 7
        # down the slope: from the ridge, closer together toward the eave
        t = np.linspace(0, 1, ns) ** (0.75 if near else 1.0)
        rows, lay = [], []

        def at(down, out):
            """A point `down` the slope and `out` from the deck."""
            x = xc + s * (down * ca + out * sa)
            y = ridge - down * sa + out * ca
            return x, y

        for k, tk in enumerate(t):
            down = tk * (slope - 0.25)
            bumps = 0.34 * (fbm(z * 0.28, 0 * z + down * 0.28, seed + 11) - 0.5)
            h = TILES + (thick + bumps) * end
            if k == 0:
                h = TILES + 0.1 + (0.75 * thick) * end  # over the ridge, both sides meeting
            x, y = at(down + 0 * z, h)
            rows.append(np.stack([x, y, z], -1))
            lay.append(np.stack([z, down + 0 * z], -1))
        # the lip, a round from the top over the edge and back under the
        # tiles: angles from the slope's normal round to straight back
        n_round = 7 if near else 4
        for k in range(1, n_round + 1):
            u = k / n_round
            ang = u * math.pi
            r_out = (over * end + 0.12) * math.sin(ang)
            # from the top of the snow down to a little under the tiles
            top = TILES + thick * end
            low = 0.02 - hang * end * 0.9
            h = low + (top - low) * (0.5 + 0.5 * math.cos(ang))
            d = slope - 0.25 + 0.3 * min(1, 2 * u) * (1 - max(0, 2 * u - 1)) + r_out
            x, y = at(d, h)
            # hanging: straight down, not square to the slope
            y = y - hang * end * 0.35 * math.sin(ang) ** 2
            rows.append(np.stack([x, y, z], -1))
            lay.append(np.stack([z, slope + 0.5 * k + 0 * z], -1))
            if near and k == n_round - 1:
                lip = [np.array(q) for q in rows[-1]]
        # and back up under the eave to the deck, out of sight
        x, y = at(slope - 0.7 + 0 * z, 0 * z - 0.05)
        rows.append(np.stack([x, y, z], -1))
        lay.append(np.stack([z, slope + 0.5 * (n_round + 1) + 0 * z], -1))
        grid(shell, np.stack(rows, axis=1), np.stack(lay, axis=1))
        face_up(shell)
    return lip


def cone(shell: Shell, tip: np.ndarray, top: np.ndarray, r: float, seg: int = 5, spin: float = 0.0) -> None:
    """A thin cone from its round top (open: it sits in something) to its tip."""
    axis = tip - top
    h = np.linalg.norm(axis)
    axis = axis / h
    side = np.cross(axis, [0.0, 0.0, 1.0] if abs(axis[2]) < 0.9 else [1.0, 0.0, 0.0])
    side /= np.linalg.norm(side)
    other = np.cross(axis, side)
    a = spin + np.linspace(0, 2 * math.pi, seg + 1)
    ring = np.cos(a)[:, None] * side + np.sin(a)[:, None] * other
    p, n, uv = [], [], []
    for k in range(seg):
        q0, q1 = top + r * ring[k], top + r * ring[k + 1]
        tri = np.array([q0, tip, q1])
        nn = np.array([ring[k], (ring[k] + ring[k + 1]) / 2, ring[k + 1]]) - 0.15 * axis
        if np.dot(np.cross(tri[1] - tri[0], tri[2] - tri[0]), nn[1]) < 0:
            tri, nn = tri[::-1], nn[::-1]
        p.append(tri)
        n.append(nn / np.linalg.norm(nn, axis=1, keepdims=True))
        uv.append(np.array([[k * r, 0], [k * r, h], [(k + 1) * r, 0]]))
    shell.add(np.array(p), np.array(n), np.array(uv))


def icicles(shell: Shell, lip: list[np.ndarray], seed: int) -> None:
    """In twos and threes along the lip, thinning out toward the bench end,
    the longest where the lip hangs lowest."""
    rng = np.random.default_rng(seed)
    pts = np.array(lip)
    pts = pts[np.argsort(pts[:, 2])]
    z = pts[0, 2] + 1.0
    while z < min(pts[-1, 2] - 1.0, 13.0):
        for _ in range(int(rng.integers(2, 5))):
            q = np.array([np.interp(z, pts[:, 2], pts[:, k]) for k in range(3)])
            length = rng.uniform(0.3, 1.25)
            top = q + [0, 0.12, 0]
            cone(shell, q + [0, -length, 0], top, 0.05 + 0.055 * length, 5, rng.uniform(0, 6))
            z += rng.uniform(0.18, 0.42)
        z += rng.uniform(0.9, 2.8)


# ---------------------------------------------------------------- caps


def cap(shell: Shell, x: float, y: float, z: float, w: float, d: float, h: float, seed: int,
        yaw: float = 0.0, over: float = 0.1, droop: float = 0.2, step: float = 0.45, round_: bool = False) -> None:
    """A pillow of snow on a top w x d at height y (its middle at x, z, turned
    by `yaw` degrees): up to h thick, `over` past the edges, its rim hanging
    down up to `droop` in drips. `round_`: an ellipse (a barrel's head)."""
    ca, sa = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    W, D = w / 2 + over, d / 2 + over
    if round_:
        nu, nv = max(12, int(2 * math.pi * W / step)), 5
        ang = np.linspace(0, 2 * math.pi, nu + 1)
        radii = np.linspace(0, 1, nv + 1) ** 0.8
        A, R = np.meshgrid(ang, radii, indexing="ij")
        X, Z = R * W * np.sin(A), R * D * np.cos(A)
        edge = 1 - R
        along = A * W
        flipped = False
    else:
        nu = max(4, int(round(2 * W / step)))
        nv = max(4, int(round(2 * D / step)))
        # rows crowd toward the edges, where the round is
        u = np.sin(np.linspace(-1, 1, nu + 1) * math.pi / 2) if nu < 12 else _crowded(nu, W)
        v = np.sin(np.linspace(-1, 1, nv + 1) * math.pi / 2) if nv < 12 else _crowded(nv, D)
        U, V = np.meshgrid(u, v, indexing="ij")
        X, Z = U * W, V * D
        edge = np.minimum((1 - np.abs(U)) * W, (1 - np.abs(V)) * D) / min(W, D, 0.6)
        along = X + Z
        flipped = True
    lift = np.sqrt(np.clip(1 - (1 - np.clip(edge, 0, 1)) ** 2, 0, 1))
    world = (x + ca * X + sa * Z, z - sa * X + ca * Z)
    H = h * lift * (0.72 + 0.56 * fbm(world[0] * 0.55, world[1] * 0.55, seed))
    rim = np.isclose(edge, 0)
    drip = np.sin(along * 1.5 + seed) ** 2 * (0.3 + 0.9 * noise(world[0] * 0.9, world[1] * 0.9, seed + 4))
    Y = y + H - rim * droop * np.clip(drip, 0.1, 1)
    P = np.stack([world[0], Y, world[1]], -1)
    lay = np.stack([world[0], world[1]], -1)
    if flipped:
        P, lay = P.transpose(1, 0, 2), lay.transpose(1, 0, 2)
    else:
        P, lay = P[:, ::-1], lay[:, ::-1]
    grid(shell, P, lay)
    face_up(shell)


def face_up(shell: Shell) -> None:
    """Turns the sheet just added over if its front came out underneath."""
    p, n, uv = shell.p[-1], shell.n[-1], shell.uv[-1]
    fn = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    if fn[:, 1].sum() < 0:
        shell.p[-1], shell.n[-1], shell.uv[-1] = p[:, ::-1], -n[:, ::-1], uv[:, ::-1]


def _crowded(n: int, half: float) -> np.ndarray:
    """n + 1 places from -1 to 1: even, but with two close to either end."""
    inside = np.linspace(-1 + 0.35 / half, 1 - 0.35 / half, n - 3)
    return np.concatenate([[-1, -1 + 0.1 / half], inside, [1 - 0.1 / half, 1]])


# ---------------------------------------------------------------- ground


def _near_box(X, Z, x, z, w, d):
    """How far (X, Z) is from a box's outline (0 inside)."""
    dx = np.maximum(np.abs(X - x) - w / 2, 0)
    dz = np.maximum(np.abs(Z - z) - d / 2, 0)
    return np.hypot(dx, dz)


# what stands along the aisle and before the gate: x, z, width, depth
STANDING = [
    (-7.6, 13.4, 2.2, 2.2), (-7.6, 3.5, 2.3, 2.3), (-7.6, -18.8, 2.7, 2.7), (-7.6, -27.7, 1.4, 6.0),
    (7.4, 13.4, 2.2, 2.2), (7.4, 3.5, 2.3, 2.3), (7.4, -12.5, 2.6, 2.6), (7.4, -24.0, 2.6, 2.6), (7.4, -29.9, 2.2, 2.2),
    (-3.3, -19.95, 2.4, 2.1), (5.0, -19.2, 2.4, 2.2), (-5.6, -22.8, 3.2, 1.6), (-1.05, -22.6, 0.8, 0.8),
    (5.0, -22.8, 2.8, 1.6), (1.8, -30.4, 1.6, 1.2), (-1.9, -31.0, 1.2, 1.0), (-4.0, -33.0, 1.6, 1.6),
    (5.8, -33.0, 1.6, 1.6), (-7.9, -33.0, 2.6, 2.6), (9.5, -33.0, 2.6, 2.6),
]


def ground(shell: Shell, extra: list[tuple[float, float, float, float]]) -> None:
    """Drifts on the paving in the open: the aisle between the eaves and the
    strip before the back wall. Its outline follows a smooth amount of snow
    (more near what stands there, less down the middle and round the
    bench), cut exactly where that runs out."""
    # under the eaves it thins out: the roofs keep it off
    sheet(shell, (-10.2, 10.2), (-34.0, 15.0), 0.5, extra)


def amount(X, Z, extra) -> np.ndarray:
    middle = 0.55 + 0.9 * (noise(Z * 0.13, 0 * Z, 31) - 0.5)  # the way winds a little
    off = np.abs(X - middle)
    a = -0.78 + 0.29 * np.clip(off, 0, 6.2)
    # past the eaves (6.6 either side) the roof keeps it off
    a -= 0.62 * np.clip(np.abs(X) - 6.4, 0, 9)
    near = np.full(X.shape, 9.0)
    for x, z, w, d in STANDING + extra:
        near = np.minimum(near, _near_box(X, Z, x, z, w, d))
    a += 0.95 * np.exp(-((near / 0.95) ** 2))
    a += 1.5 * (fbm(X * 0.22, Z * 0.22, 21) - 0.5) + 0.35 * (noise(X * 0.9, Z * 0.9, 23) - 0.5)
    # clear round the bench and where you stand at it
    bench = np.hypot(X / 7.2, (Z - 1.0) / 6.0)
    a -= 1.3 * np.clip(1.25 - bench, 0, 1)
    return a


def sheet(shell: Shell, xs, zs, step, extra) -> None:
    nx, nz = int((xs[1] - xs[0]) / step), int((zs[1] - zs[0]) / step)
    x, z = np.linspace(*xs, nx + 1), np.linspace(*zs, nz + 1)
    X, Z = np.meshgrid(x, z, indexing="ij")
    # a little shaken, so its outline doesn't show the grid
    X = X + step * 0.5 * (noise(X * 1.7, Z * 1.7, 41) - 0.5)
    Z = Z + step * 0.5 * (noise(X * 1.7, Z * 1.7, 43) - 0.5)
    A = amount(X, Z, extra)
    _clip(shell, X, Z, A, height)


def height(A, X, Z) -> np.ndarray:
    """How deep snow of amount A lies: a round shoulder, then a gentle rise."""
    a = np.clip(A, 0, None)
    return 0.16 * np.sqrt(1 - (1 - np.clip(a / 0.16, 0, 1)) ** 2) + 0.24 * np.clip(a, 0, 1.4) \
        + 0.05 * (noise(X * 0.8, Z * 0.8, 47) - 0.5) * np.clip(a * 3, 0, 1)


def _clip(shell: Shell, X, Z, A, high) -> None:
    """The part of a sheet where A > 0, cut along A = 0, lying on the ground
    there."""
    nx, nz = X.shape
    idx = np.arange(nx * nz).reshape(nx, nz)
    a, b, c, d = idx[:-1, :-1].ravel(), idx[1:, :-1].ravel(), idx[1:, 1:].ravel(), idx[:-1, 1:].ravel()
    tri = np.concatenate([np.stack([a, c, b], 1), np.stack([a, d, c], 1)])
    x, z, v = X.ravel(), Z.ravel(), A.ravel()
    pts, vals = [], []
    for t in tri:
        inside = v[t] > 0
        k = int(inside.sum())
        if k == 0:
            continue
        ring = []
        for i in range(3):
            p, q = t[i], t[(i + 1) % 3]
            if v[p] > 0:
                ring.append((x[p], z[p], v[p]))
            if (v[p] > 0) != (v[q] > 0):
                f = v[p] / (v[p] - v[q])
                ring.append((x[p] + (x[q] - x[p]) * f, z[p] + (z[q] - z[p]) * f, 0.0))
        for j in range(1, len(ring) - 1):
            pts.append([ring[0], ring[j], ring[j + 1]])
    pts = np.array(pts)
    Xp, Zp, Ap = pts[..., 0], pts[..., 1], pts[..., 2]

    def y(xx, zz, aa):
        return np.where(aa <= 0, -0.02, 0.02 + high(aa, xx, zz))

    P = np.stack([Xp, y(Xp, Zp, Ap), Zp], -1)
    # its normal from how deep it lies round about
    key = np.round(P[..., [0, 2]].reshape(-1, 2) * 1000).astype(np.int64)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
    inv = inv.reshape(-1)
    fn = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    flip = fn[:, 1] < 0
    P[flip] = P[flip][:, ::-1]
    inv3 = inv.reshape(-1, 3)
    inv3[flip] = inv3[flip][:, ::-1]
    fn = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    acc = np.zeros((len(first), 3))
    for k in range(3):
        np.add.at(acc, inv3[:, k], fn)
    acc /= np.maximum(np.linalg.norm(acc, axis=1, keepdims=True), 1e-12)
    shell.add(P, acc[inv3], P[..., [0, 2]].copy())


def field(shell: Shell) -> None:
    """The grass beyond the gate, snowed over: a gently rolling sheet from the
    back wall to the far edge."""
    x = np.linspace(-32, 32, 29)
    z = np.linspace(-80, -35.0, 24)
    X, Z = np.meshgrid(x, z, indexing="ij")
    Y = 0.28 + 0.7 * fbm(X * 0.11, Z * 0.11, 51) * np.clip((-36.0 - Z) / 6, 0.1, 1)
    P = np.stack([X, Y, Z], -1)
    lay = np.stack([X, Z], -1)
    grid(shell, P.transpose(1, 0, 2), lay.transpose(1, 0, 2))


# ---------------------------------------------------------------- texture


def snow_texture(path: Path, size: int = 512) -> None:
    """Soft cool-white snow, painted: broad pale-blue hollows, a fine grain
    and a few brighter flecks. Tiles both ways; no lines and no hard spots."""
    t = (np.arange(size) + 0.5) / size
    X, Y = np.meshgrid(t, t, indexing="xy")

    def layer(n, seed):
        return noise(X * n, Y * n, seed, wrap=n)

    broad = 0.55 * layer(4, 1) + 0.3 * layer(8, 2) + 0.15 * layer(16, 3)
    grain = 0.6 * layer(64, 4) + 0.4 * layer(128, 5)
    low, high = np.array([229, 237, 249.0]), np.array([250, 252, 255.0])
    w = np.clip((broad - 0.22) / 0.42, 0, 1)
    w = (w * w * (3 - 2 * w))[..., None]
    img = low + (high - low) * w
    img += ((grain - 0.5) * 9)[..., None]
    fleck = np.clip((layer(96, 6) - 0.86) / 0.14, 0, 1)[..., None]
    img += fleck * 14
    Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).save(path)


def flake(path, size: int = 128) -> None:
    """The falling snow's picture: a soft white puff, a little lumpy, clear
    round it."""
    from PIL import Image

    y, x = np.mgrid[0:size, 0:size] / (size - 1) * 2 - 1
    a = np.arctan2(y, x)
    r = np.hypot(x, y) / (0.86 + 0.02 * np.sin(3 * a + 0.6))
    alpha = np.clip((1 - r) / 0.55, 0, 1) ** 1.4
    out = np.full((size, size, 4), 255, np.uint8)
    out[..., 3] = np.round(255 * alpha)
    Image.fromarray(out, "RGBA").save(path)
