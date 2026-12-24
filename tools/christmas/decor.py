"""The courtyard's Christmas decorations, modelled from charts painted into
one atlas (tools/stall/stallgeo.py, stallbake.py) and, for the hundreds of
little things (fir sprigs, wires, bulbs), from loose triangles that share a
few small painted swatches on it.

Everything is in the station's frame (tools/courtyard/build.py: the ground
at y 0, the bench camera at z 12.1 looking down -Z), placed so the bench and
the menu cameras see it and nothing stands in front of the slab, the nail
or the hammer.
"""

from __future__ import annotations

import math

import numpy as np

import stalllook as looks
from kit import Rx, Ry, Rz, T
from stallgeo import Builder, Mesh

FIR = {"light": "#4FA45E", "dark": "#1F5C3C"}
RED = {"color": "#C32B2B", "light": "#FF9A8A", "dark": "#6E1218"}
RED_CLOTH = {"color": "#DE3438"}
GREEN_CLOTH = {"color": "#3F9A58"}
FUR = {"color": "#F3F1EE"}
GOLD = {"color": "#E6A72E", "light": "#FFE7A1", "dark": "#93560F"}
SILVER = {"color": "#B8BCC8", "light": "#F4F6FF", "dark": "#5C6070"}
BLUE = {"color": "#2F6FC4", "light": "#B5D9FF", "dark": "#173766"}
PURPLE = {"color": "#8347B8", "light": "#E2BEFF", "dark": "#3E1C62"}
BARK = {"light": "#8A5A38", "dark": "#4A2A18", "raw": "#B98A60", "rings": 4.0}
OAK = {"light": "#D08544", "dark": "#7C3F1C", "raw": "#E9B57A", "rings": 2.6}
IRON = {"color": "#55504E", "rust": "#6B4A38", "bare": "#A8A29A"}
COAL = {"color": "#2E2A30"}

# the bulbs: a mesh of its own per colour, shown as Neon in it
BULBS = {"BulbRed": "#FF5A4A", "BulbGold": "#FFC457", "BulbGreen": "#5FD46A", "BulbBlue": "#5AA8FF"}
STAR = "#FFD166"
GLOW = {**BULBS, "Star": STAR}

# ---------------------------------------------------------------- looks

_paint = looks.paint


def paint(look, P, L, N, uv, prm):
    n = len(P)
    seed = int(prm.get("seed", 0))
    if look == "needles":
        # fir: short strokes down the branch, lighter toward the tips
        light, dark = looks.col(prm.get("light", FIR["light"])), looks.col(prm.get("dark", FIR["dark"]))
        strokes = looks.fbm(np.stack([uv[:, 0] * 7.0, uv[:, 1] * 1.6, np.zeros(n)], 1) + seed, 3, seed)
        broad = looks.fbm(P * 0.9 + seed, 3, seed + 5)
        tip = np.zeros(n)
        if "low" in prm:  # a tier of the tree: its outer rim lighter
            tip = looks.smooth(prm["high"], prm["low"], P[:, 1])
        t = np.clip(0.75 * looks.smooth(0.34, 0.66, strokes) + 0.35 * (broad - 0.5) + 0.35 * tip, 0, 1)
        return np.clip(looks.mix(dark, light, t), 0, 1)
    if look == "snow":
        low, high = looks.hexrgb("#D3E0F3"), looks.hexrgb("#FBFDFF")
        v = looks.fbm(P * 1.4 + seed, 3, seed)
        c = looks.mix(low, high, looks.smooth(0.25, 0.62, v) * 0.7 + 0.3 * looks.smooth(-0.6, 0.6, N[:, 1]))
        return np.clip(c + 0.03 * (looks.noise(P * 40.0, seed + 2) - 0.5)[:, None], 0, 1)
    if look == "candy":
        # stripes winding round the cane: uv is (round it, along it)
        turn = uv[:, 0] / prm["round"] + uv[:, 1] / prm["pitch"]
        s = np.abs(np.mod(turn, 1.0) - 0.5) * 2
        red = looks.smooth(0.44, 0.52, s)
        thin = looks.smooth(0.05, 0.1, s) * (1 - looks.smooth(0.16, 0.21, s))
        c = looks.mix(looks.hexrgb("#FBF6F1"), looks.hexrgb("#D2242B"), np.clip(red + 0.75 * thin, 0, 1))
        catch = looks.smooth(0.75, 0.98, N @ looks.LIGHT)
        return np.clip(looks.mix(c, np.ones(3), 0.35 * catch), 0, 1)
    if look == "wrap":
        base, mark = looks.col(prm["color"]), looks.col(prm["mark_color"])
        c = base * (0.93 + 0.12 * looks.fbm(P * 2.0 + seed, 3, seed))[:, None]
        # laid on by the box's own faces: the two axes the face lies along
        ax = np.argmax(np.abs(N @ np.linalg.inv(prm["turn"]).T), axis=1)
        a = np.where(ax == 0, L[:, 2], L[:, 0])
        b = np.where(ax == 1, L[:, 2], L[:, 1])
        k = float(prm.get("every", 0.42))
        if prm["pattern"] == "dots":
            row = np.floor(b / k)
            u = np.mod(a / k + 0.5 * np.mod(row, 2), 1.0) - 0.5
            v = np.mod(b / k, 1.0) - 0.5
            m = looks.smooth(0.24, 0.18, np.hypot(u, v))
        elif prm["pattern"] == "stripes":
            m = looks.smooth(0.2, 0.26, np.abs(np.mod((a + b) / k, 1.0) - 0.5))
        else:  # checks
            m = 0.5 * (np.mod(a / k, 1.0) < 0.5) + 0.5 * (np.mod(b / k, 1.0) < 0.5)
        return np.clip(looks.mix(c, mark, 0.9 * m), 0, 1)
    if look == "knit":
        a, b = looks.col(prm["color"]), looks.col(prm["other"])
        band = np.mod(uv[:, int(prm.get("along", 1))] / float(prm.get("every", 0.5)), 1.0) < 0.5
        rib = 0.5 + 0.5 * np.sin(uv[:, 1 - int(prm.get("along", 1))] * 34)
        return np.clip(looks.mix(a, b, band.astype(float)) * (0.88 + 0.14 * rib)[:, None], 0, 1)
    return _paint(look, P, L, N, uv, prm)


looks.paint = paint

# ---------------------------------------------------------------- pieces


class Loose:
    """Triangles that share the atlas's swatches: corners, normals, which
    swatch and where on it, and a tone the texture is multiplied by."""

    def __init__(self):
        self.p, self.n, self.uv, self.tone, self.swatch = [], [], [], [], []

    def add(self, swatch: str, p, n, uv, tone) -> None:
        p = np.asarray(p, float).reshape(-1, 3, 3)
        self.p.append(p)
        self.n.append(np.asarray(n, float).reshape(-1, 3, 3))
        self.uv.append(np.asarray(uv, float).reshape(-1, 3, 2))
        self.tone.append(np.asarray(tone, float).reshape(-1, 3))
        self.swatch += [swatch] * len(p)

    def triangles(self) -> int:
        return sum(len(p) for p in self.p)


# the small painted squares loose triangles are drawn with (a stud across)
SWATCHES = {
    "fir": ("needles", {"light": "#62BB6C", "dark": "#2A7148", "seed": 3}),
    "wire": ("paint", {"color": "#23402F"}),
    "berry": ("metal", dict(RED)),
    "white": ("flat", {"color": "#FFFFFF"}),
}


def swatches() -> Mesh:
    """A square of each, far below everything: only their paint is used."""
    m = Mesh("Swatches")
    for i, (name, (look, prm)) in enumerate(SWATCHES.items()):
        b = Builder(m, look, dict(prm, ao=0.0, grime_width=0.0), f"swatch_{name}", 0.0)
        at = T(i * 3.0, -200.0, 0.0)
        b.polygon(at, [(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0)])
    return m


def sprig(loose: Loose, at, toward, out, length: float, width: float, rng) -> None:
    """One fir sprig: a three-sided spike from `at`, dark at its foot and
    light at its tip, lit as part of the round it grows on (`out`)."""
    toward = toward / np.linalg.norm(toward)
    side = np.cross(toward, out)
    if np.linalg.norm(side) < 1e-6:
        side = np.cross(toward, [0.0, 0.0, 1.0])
    side /= np.linalg.norm(side)
    up = np.cross(side, toward)
    foot = [at + width * (math.cos(a) * side + math.sin(a) * up) for a in (math.pi / 2, math.pi * 7 / 6, math.pi * 11 / 6)]
    tip = at + toward * length
    u0, v0 = rng.uniform(0.1, 0.8), rng.uniform(0.1, 0.35)
    tint = rng.uniform(0.82, 1.0)
    for i in range(3):
        a, b = foot[i], foot[(i + 1) % 3]
        tri = np.array([a, b, tip])
        fn = np.cross(b - a, tip - a)
        if np.dot(fn, (a + b) / 2 - at) < 0:
            tri = tri[[1, 0, 2]]
            fn = -fn
        fn /= max(np.linalg.norm(fn), 1e-9)
        nn = 0.55 * fn + 0.75 * out / max(np.linalg.norm(out), 1e-9)
        nn /= np.linalg.norm(nn)
        loose.add("fir", tri, [nn, nn, nn], [[u0, v0], [u0 + 0.1, v0], [u0 + 0.05, v0 + 0.5]],
                  [0.62 * tint, 0.62 * tint, tint])


def cable(loose: Loose, swatch: str, path, r: float, seg: int = 4, tone: float = 1.0) -> None:
    """A thin round along points, drawn with one swatch."""
    path = np.asarray(path, float)
    tang = np.gradient(path, axis=0)
    tang /= np.maximum(np.linalg.norm(tang, axis=1, keepdims=True), 1e-9)
    ref = np.array([0.0, 1.0, 0.0]) if abs(tang[0][1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    side = np.cross(tang[0], ref)
    s = []
    for d in tang:  # carried along, so it never twists
        side = side - d * np.dot(side, d)
        side = side / max(np.linalg.norm(side), 1e-9)
        s.append(side)
    s = np.array(s)
    t = np.cross(s, tang)
    a = np.linspace(0, 2 * math.pi, seg + 1)
    ring = np.cos(a)[None, :, None] * s[:, None] + np.sin(a)[None, :, None] * t[:, None]
    P = path[:, None] + r * ring
    run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    for i in range(len(path) - 1):
        for k in range(seg):
            q = [P[i, k], P[i + 1, k], P[i + 1, k + 1], P[i, k + 1]]
            m = [ring[i, k], ring[i + 1, k], ring[i + 1, k + 1], ring[i, k + 1]]
            if np.dot(np.cross(q[1] - q[0], q[2] - q[0]), m[0] + m[2]) < 0:
                q, m = q[::-1], m[::-1]
            v = (run[i] % 0.6) + 0.1
            uv = [[0.1 + 0.1 * k, v], [0.1 + 0.1 * k, v + 0.2], [0.2 + 0.1 * k, v + 0.2], [0.2 + 0.1 * k, v]]
            for tri in ((0, 1, 2), (0, 2, 3)):
                loose.add(swatch, [q[j] for j in tri], [m[j] for j in tri], [uv[j] for j in tri], [tone] * 3)


def ball(loose: Loose, swatch: str, at, r: float, nu: int = 6, nv: int = 4, stretch: float = 1.0,
         tone: float = 1.0) -> None:
    """A small round (longer along y by `stretch`)."""
    at = np.asarray(at, float)

    def pt(i, j):
        a, b = 2 * math.pi * i / nu, math.pi * j / nv
        return np.array([math.sin(b) * math.sin(a), math.cos(b), math.sin(b) * math.cos(a)])

    for i in range(nu):
        for j in range(nv):
            q = [pt(i, j), pt(i, j + 1), pt(i + 1, j + 1), pt(i + 1, j)]
            for tri in ((0, 1, 2), (0, 2, 3)):
                n = np.array([q[k] for k in tri])
                p = at + n * np.array([1, stretch, 1]) * r
                area = np.cross(p[1] - p[0], p[2] - p[0])
                if np.linalg.norm(area) < 1e-9:
                    continue
                uv = 0.5 + 0.35 * n[:, :2]
                loose.add(swatch, p, n, uv, [tone] * 3)


def swag(a, b, sag: float, n: int) -> np.ndarray:
    """Points along something hung between a and b."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    t = np.linspace(0, 1, n)
    p = a + (b - a) * t[:, None]
    p[:, 1] -= sag * 4 * t * (1 - t)
    return p


class Set:
    """Everything, by the mesh it goes in."""

    def __init__(self):
        self.charts: dict[str, Mesh] = {}
        self.loose: dict[str, Loose] = {}
        self.colour = 0

    def mesh(self, name: str) -> Mesh:
        return self.charts.setdefault(name, Mesh(name))

    def bits(self, name: str) -> Loose:
        return self.loose.setdefault(name, Loose())

    def bulb(self, at, r: float = 0.13, hang: bool = True) -> None:
        """The next bulb of a string, its colours taken in turn."""
        name = list(BULBS)[self.colour % len(BULBS)]
        self.colour += 1
        at = np.asarray(at, float)
        if hang:
            cable(self.bits("Garland"), "wire", [at, at - [0, 0.1, 0]], r * 0.5, 4)
            at = at - [0, 0.1 + r * 1.1, 0]
        ball(self.bits(name), "white", at, r, 7, 4, 1.35)


# ---------------------------------------------------------------- things


def garland(s: Set, path: np.ndarray, r: float, rng, per_stud: float = 24.0, lights: float = 0.0,
            length: float = 0.25) -> None:
    """A rope of fir along `path`: a dark core and sprigs growing out of it all
    round, leaning along it; a bulb every `lights` studs."""
    loose = s.bits("Garland")
    step = np.linalg.norm(np.diff(path, axis=0), axis=1)
    run = np.concatenate([[0], np.cumsum(step)])
    total = run[-1]
    cable(loose, "fir", path, r * 0.8, 6, 0.55)

    def at(d):
        return np.array([np.interp(d, run, path[:, k]) for k in range(3)])

    k = 0
    d = 0.0
    while d < total:
        c = at(d)
        along = at(min(d + 0.05, total)) - at(max(d - 0.05, 0))
        along /= np.linalg.norm(along)
        a = k * 2.39996 + rng.uniform(-0.3, 0.3)
        side = np.cross(along, [0.0, 1.0, 0.0])
        if np.linalg.norm(side) < 0.1:
            side = np.cross(along, [1.0, 0.0, 0.0])
        side /= np.linalg.norm(side)
        up = np.cross(side, along)
        out = math.cos(a) * side + math.sin(a) * up
        lean = 1 if k % 2 else -1
        sprig(loose, c + out * r * 0.55, out + along * lean * rng.uniform(0.7, 1.3), out,
              length * rng.uniform(0.75, 1.15), 0.42 * length, rng)
        k += 1
        d += 1.0 / per_stud
    if lights:
        d = lights / 2
        while d < total:
            c = at(d)
            s.bulb(c + [0, -r * 0.55, 0] + s_toward(c) * r * 1.35, 0.125, hang=False)
            d += lights


def s_toward(p) -> np.ndarray:
    """From p toward the bench camera, level: the side of things it sees."""
    v = np.array([0.0, 0.0, 12.1]) - np.asarray(p, float)
    v[1] = 0
    return v / max(np.linalg.norm(v), 1e-9)


def bow(b: Builder, m: np.ndarray, size: float, cloth: dict, name: str) -> None:
    """A ribbon bow facing +z of m: two loops, two tails and the knot."""
    k = size
    c = b.using("cloth", cloth, name, 0.3)
    for sx in (-1, 1):
        def loop(u, v, sx=sx):
            a = u * 2 * math.pi
            x = 0.08 + 0.42 * (1 - math.cos(a)) / 2 * 1.0
            y = 0.2 * math.sin(a) * (0.35 + 0.65 * (1 - math.cos(a)) / 2)
            z = 0.1 + 0.1 * (1 - math.cos(a)) / 2
            return (sx * x * k, (y + 0.03 * sx) * k, (z + (v - 0.5) * 0.24) * k)

        c.grid(m, loop, 14, 2, closed_u=True, flip=sx > 0)
        c.grid(m, loop, 14, 2, closed_u=True, flip=sx < 0)

        def tail(u, v, sx=sx):
            # hanging out and down, a little wavy, cut on the slant
            y = -0.02 - 0.55 * v - 0.08 * (1 - u) * v
            return (sx * (0.02 + 0.2 * v + (0.13 + 0.05 * v) * u) * k, y * k, (0.07 + 0.05 * math.sin(4.5 * v)) * k)

        for f in (False, True):
            c.grid(m, tail, 1, 4, flip=f)
    b.using("cloth", cloth, name + "k", 0.3).box(m @ T(0, 0, 0.13 * k), (0.17 * k, 0.17 * k, 0.17 * k), bevel=0.05 * k)


def wreath(s: Set, m: np.ndarray, r: float, rng, bow_size: float = 0.9) -> None:
    """A ring of fir facing +z of m, with berries, bulbs and a red bow at its
    foot."""
    n = 40
    a = np.linspace(0, 2 * math.pi, n + 1)
    ring = np.stack([r * np.sin(a), r * np.cos(a), 0.12 + 0 * a, 1 + 0 * a], 1) @ m.T
    garland(s, ring[:, :3], 0.24 * r / 0.8, rng, per_stud=44.0 * 0.8 / r, length=0.27 * r / 0.8)
    loose = s.bits("Garland")
    for k in range(9):
        t = 2 * math.pi * (k + 0.5) / 9 + rng.uniform(-0.12, 0.12)
        rr = r * rng.uniform(0.94, 1.08)
        c = (m @ np.array([rr * math.sin(t), rr * math.cos(t), 0.12 + 0.3 * r / 0.8, 1.0]))[:3]
        if k % 2 == 0:
            for d in ((0, 0), (0.1, 0.04), (0.03, 0.11)):
                ball(loose, "berry", c + m[:3, 0] * d[0] + m[:3, 1] * d[1], 0.075 * r / 0.8, 6, 4)
        else:
            s.bulb(c, 0.09 * r / 0.8, hang=False)
    b = Builder(s.mesh("Bows"), "cloth", dict(RED_CLOTH), "wreath", 0.3)
    bow(b, m @ T(0, -r * 1.02, 0.12 + 0.24 * r / 0.8), bow_size, RED_CLOTH, f"wreathbow{m[0, 3]:.1f}{m[1, 3]:.1f}{m[2, 3]:.1f}")


def sphere(b: Builder, m: np.ndarray, r: float, seg: int = 10, rings: int = 6, squash: float = 1.0) -> None:
    prof = [(r * math.sin(math.pi * k / rings), -r * squash * math.cos(math.pi * k / rings)) for k in range(rings + 1)]
    prof[0] = (0.0, prof[0][1])
    prof[-1] = (0.0, prof[-1][1])
    b.lathe(m, prof, seg=seg, cap_bottom=False, cap_top=False)


def tree(s: Set, x: float, z: float, tall: float, seed: int) -> None:
    """A fir on the paving: tiers of branches, each a skirt ending in points
    and roofed with snow, round baubles, a string of lights winding up it and a
    star on top."""
    rng = np.random.default_rng(seed)
    k = tall / 8.5
    b = Builder(s.mesh("Tree"), "wood", BARK, "trunk", 0.6)
    at = T(x, 0, z)
    b.lathe(at, [(0.42 * k, 0), (0.36 * k, 0.9 * k), (0.3 * k, 1.6 * k)], seg=9, cap_bottom=False)
    tiers = [(1.05, 2.95, 3.0), (2.35, 2.5, 2.7), (3.65, 2.05, 2.4), (4.85, 1.58, 2.05), (5.95, 1.1, 1.75),
             (6.9, 0.66, 1.35)]
    for i, (y0, R, h) in enumerate(tiers):
        y0, R, h = y0 * k, R * k, h * k
        lobes = 11 - i
        spin = rng.uniform(0, 6)

        def edge(a, lobes=lobes, spin=spin):
            # points of branches: sharp out, round between
            w = 0.5 + 0.5 * math.cos(lobes * a + spin)
            return w ** 1.6

        def skirt(u, v, R=R, h=h, y0=y0, grow=0.0, low=0.0):
            """v 0 at the rim, 1 at the top."""
            a = 2 * math.pi * u
            e = edge(a)
            rim = 1 - v
            r = R * (rim ** 0.82) * (0.8 + 0.26 * e * rim ** 1.2) + 0.03 + grow
            y = y0 + h * v ** 0.92 - 0.34 * k * e * rim ** 2.2 + 0.1 * k * (1 - e) * rim ** 3 + low
            return (r * math.sin(a), y, r * math.cos(a))

        prm = dict(FIR, seed=seed + i, low=y0 - 0.2 * k, high=y0 + 0.75 * h, ao=0.7)
        t = b.using("needles", prm, f"tier{i}", 0.0)
        t.grid(at, lambda u, v: skirt(u, v), lobes * 5, 7, closed_u=True)
        # its underside, back to the trunk, dark

        def under(u, v, R=R, y0=y0):
            p = skirt(u, 0.0)
            f = 1 - v
            return (p[0] * f + 0.02 * v, p[1] + 0.55 * k * (1 - f ** 2), p[2] * f + 0.02 * v)

        t.using(params=dict(prm, light="#235A3A", dark="#0F3324")).grid(at, under, lobes * 5, 3, closed_u=True, flip=True)
        # snow over its upper part, reaching out along the branches
        w = b.using("snow", {"seed": seed + 20 + i, "ao": 0.35}, f"treesnow{i}", 0.0)

        def snow(u, v):
            a = 2 * math.pi * u
            e = edge(a)
            reach = 0.4 - 0.36 * e + 0.12 * math.sin(3 * a + i * 1.7)  # how far up from the rim it starts
            reach = min(max(reach, 0.05), 0.7)
            q = skirt(u, reach + (0.97 - reach) * v)
            fat = 0.1 * k * math.sqrt(max(0.0, 1 - (1 - min(v * 3, 1)) ** 2))
            rr = math.hypot(q[0], q[2])
            f = (rr + fat * 0.6) / max(rr, 1e-6)
            return (q[0] * f, q[1] + fat + (0.015 if v == 0 else 0.02), q[2] * f)

        w.grid(at, snow, lobes * 5, 6, closed_u=True)
        # baubles at the branches' points
        if i < 5:
            for j in range(lobes):
                a = (2 * math.pi * j - spin) / lobes
                if rng.uniform() < 0.3:
                    continue
                q = skirt(a / (2 * math.pi), 0.0)
                paint_ = (RED, GOLD, BLUE, SILVER, RED, GOLD)[int(rng.integers(6))]
                rr = rng.uniform(0.17, 0.23) * k
                o = b.using("metal", dict(paint_, seed=j), f"ball{i}_{j}", 0.0)
                sphere(o, at @ T(q[0] * 0.98, q[1] - rr * 0.9, q[2] * 0.98), rr, 9, 6)
    # lights winding up it
    turns, count = 5.2, 46
    for j in range(count):
        f = (j + 0.5) / count
        y = (1.35 + 6.2 * f) * k
        a = 2 * math.pi * turns * f + 0.7
        # the widest skirt at that height
        r = 0.0
        for y0, R, h in tiers:
            v = (y / k - y0) / h
            if 0 <= v <= 1:
                r = max(r, R * (1 - v ** (1 / 0.92)) ** 0.82 * 0.93)
        s.bulb((x + (r * k + 0.09) * math.sin(a), y + 0.05, z + (r * k + 0.09) * math.cos(a)), 0.1 * k, hang=False)
    star(s, T(x, 8.45 * k, z) @ Ry(math.degrees(math.atan2(-x, 12.1 - z))), 0.62 * k)


def star(s: Set, m: np.ndarray, r: float) -> None:
    """A five-pointed star raised to a ridge in the middle, both sides."""
    loose = s.bits("Star")
    pts = []
    for k in range(10):
        a = math.pi * k / 5
        rr = r if k % 2 == 0 else r * 0.45
        pts.append((rr * math.sin(a), rr * math.cos(a), 0.0))
    for side in (1, -1):
        c = (0.0, 0.0, side * r * 0.3)
        for k in range(10):
            tri = [c, pts[(k + 1) % 10], pts[k]] if side > 0 else [c, pts[k], pts[(k + 1) % 10]]
            p = np.array([(m @ np.array([*q, 1.0]))[:3] for q in tri])
            n = np.cross(p[1] - p[0], p[2] - p[0])
            n /= np.linalg.norm(n)
            loose.add("white", p, [n] * 3, [[0.5, 0.5]] * 3, [1.0, 0.92, 0.92])


def present(s: Set, x: float, y: float, z: float, size, yaw: float, wrap: dict, ribbon: dict, seed: int) -> None:
    w, h, d = size
    m = T(x, y, z) @ Ry(yaw)
    b = Builder(s.mesh("Props"), "wrap", dict(wrap, turn=m[:3, :3], seed=seed, ao=0.5), f"gift{seed}", 0.35)
    b.box(m @ T(0, h * 0.42, 0), (w, h * 0.84, d), bevel=0.03)
    b.using(group=f"lid{seed}").box(m @ T(0, h * 0.89, 0), (w + 0.1, h * 0.22, d + 0.1), bevel=0.03)
    rw = 0.16 * min(w, d) + 0.05
    r = b.using("cloth", ribbon, f"ribbon{seed}", 0.0)
    r.box(m @ T(0, h * 0.42, 0), (rw, h * 0.85, d + 0.05), bevel=0.01)
    r.box(m @ T(0, h * 0.42, 0), (w + 0.05, h * 0.85, rw), bevel=0.01)
    r.box(m @ T(0, h * 0.89 + 0.012, 0), (rw, h * 0.22 + 0.024, d + 0.15), bevel=0.01)
    r.box(m @ T(0, h * 0.89 + 0.012, 0), (w + 0.15, h * 0.22 + 0.024, rw), bevel=0.01)
    k = 0.5 * min(w, d) + 0.35
    for a in (0, 90):
        bow(Builder(s.mesh("Bows")), m @ T(0, h + 0.02, 0) @ Ry(a + 35) @ Rx(-62), k * (1 if a == 0 else 0.85), ribbon,
            f"giftbow{seed}{a}")


def candy_cane(s: Set, x: float, z: float, tall: float, yaw: float, seed: int, lean: float = 4.0) -> None:
    r = 0.17
    m = T(x, 0, z) @ Ry(yaw) @ Rz(lean)
    R = 0.55
    path = [(0, y, 0) for y in np.linspace(-0.05, tall - R, 9)]
    path += [(R - R * math.cos(a), tall - R + R * math.sin(a), 0) for a in np.linspace(0, math.pi * 1.08, 11)[1:]]
    b = Builder(s.mesh("Props"), "candy", {"round": 2 * math.pi * r, "pitch": 0.72, "ao": 0.3}, f"cane{seed}", 0.0)
    b.tube(m, path[:-1], r, seg=10, cap=False)
    end = path[-2]
    sphere(b.using("paint", {"color": "#FBF6F1"}), m @ T(*end), r * 1.0, 10, 4)
    bow(b, m @ T(0, tall * 0.42, r * 0.7), 0.95, GREEN_CLOTH, f"canebow{seed}")


def snowman(s: Set, x: float, z: float, k: float, yaw: float) -> None:
    """Three balls of snow, a scarf, a top hat, a carrot nose, and a forge
    hammer in his twig hand."""
    m = T(x, 0, z) @ Ry(yaw)
    b = Builder(s.mesh("Props"), "snow", {"seed": 61, "ao": 0.32}, "snowman", 0.0)
    for y, r, q in ((0.95, 1.2, 0.86), (2.45, 0.88, 0.9), (3.62, 0.64, 0.95)):
        sphere(b.using(group=f"snowball{y}"), m @ T(0, y * k, 0), r * k, 20, 12, q)
    coal = b.using("paint", COAL, "coal", 0.0)
    # face: eyes, a smile, the nose
    for sx in (-1, 1):
        sphere(coal, m @ T(sx * 0.21 * k, 3.78 * k, 0.58 * k), 0.085 * k, 8, 5)
    for j in range(5):
        a = math.radians(-46 + 23 * j)
        sphere(coal, m @ T(0.3 * math.sin(a) * k, (3.63 - 0.27 * math.cos(a)) * k, (0.6 - 0.08 * abs(math.sin(a))) * k),
               0.052 * k, 7, 4)
    nose = b.using("paint", {"color": "#EE7F2B", "seed": 4}, "nose", 0.0)
    nose.lathe(m @ T(0, 3.63 * k, 0.56 * k) @ Rx(96), [(0.12 * k, 0), (0.1 * k, 0.16 * k), (0.06 * k, 0.4 * k), (0.0, 0.66 * k)],
               seg=9, cap_bottom=False, cap_top=False)
    for y in (2.85, 2.5, 2.12):
        sphere(coal, m @ T(0, y * k, (0.88 * math.sqrt(max(0, 1 - ((y - 2.45) / 0.8) ** 2)) - 0.0) * k), 0.09 * k, 8, 5)
    # scarf: a round, and its two ends down the front
    knit = {"color": "#C32B2B", "other": "#F2EBDD", "along": 0, "every": 0.55}
    sc = b.using("knit", knit, "scarf", 0.2)

    def wrap(u, v):
        a = 2 * math.pi * u
        t = 2 * math.pi * v
        rr = (0.57 + 0.15 * math.cos(t)) * k
        return (rr * math.sin(a), 3.08 * k + 0.14 * k * math.sin(t), rr * math.cos(a))

    sc.grid(m, wrap, 22, 7, closed_u=True)
    tail = b.using("knit", dict(knit, along=1, every=0.4), "scarfend", 0.2)
    tail.box(m @ T(0.24 * k, 2.68 * k, 0.86 * k) @ Rz(8) @ Rx(-6), (0.32 * k, 0.95 * k, 0.1 * k), bevel=0.03)
    tail.box(m @ T(0.0 * k, 2.8 * k, 0.86 * k) @ Rz(-12) @ Rx(-8), (0.3 * k, 0.65 * k, 0.1 * k), bevel=0.03)
    # hat
    hat = m @ T(0.02 * k, 4.12 * k, -0.04 * k) @ Rz(-7) @ Rx(-5)
    h = b.using("cloth", {"color": "#3A3540"}, "hat", 0.5)
    h.lathe(hat, [(0.0, 0.0), (0.78 * k, 0.0), (0.8 * k, 0.05 * k), (0.78 * k, 0.1 * k), (0.46 * k, 0.1 * k)], seg=20,
            sharp=(1, 3), cap_bottom=False, cap_top=False)
    h.lathe(hat, [(0.46 * k, 0.1 * k), (0.44 * k, 0.45 * k), (0.5 * k, 0.86 * k), (0.47 * k, 0.9 * k)], seg=20, cap_bottom=False)
    b.using("cloth", RED_CLOTH, "hatband", 0.2).lathe(hat, [(0.485 * k, 0.12 * k), (0.475 * k, 0.32 * k)], seg=20,
                                                      cap_bottom=False, cap_top=False)
    b.using("snow", {"seed": 8, "ao": 0.2}, "hatsnow", 0.0).lathe(
        hat, [(0.44 * k, 0.88 * k), (0.4 * k, 0.97 * k), (0.22 * k, 1.03 * k), (0.0, 1.05 * k)], seg=14, cap_bottom=False, cap_top=False)
    # twig arms; the left one holds a hammer up
    twig = b.using("wood", BARK, "arms", 0.0)
    hand = (1.72 * k, 3.35 * k, 0.45 * k)
    twig.tube(m, [(0.7 * k, 2.6 * k, 0.1 * k), (1.2 * k, 2.85 * k, 0.3 * k), hand], [0.075 * k, 0.065 * k, 0.05 * k], seg=6)
    twig.tube(m, [(-0.7 * k, 2.6 * k, 0.1 * k), (-1.25 * k, 2.75 * k, 0.25 * k), (-1.7 * k, 2.55 * k, 0.4 * k)],
              [0.075 * k, 0.06 * k, 0.04 * k], seg=6)
    for d in ((-1.62, 2.9), (-1.5, 2.45)):
        twig.tube(m, [(-1.35 * k, 2.7 * k, 0.3 * k), (d[0] * k, d[1] * k, 0.42 * k)], [0.04 * k, 0.028 * k], seg=5)
    ham = m @ T(*hand) @ Rz(-14) @ Rx(8)
    b.using("wood", OAK, "hamhandle", 0.8).tube(ham, [(0, -0.5 * k, 0), (0, 1.1 * k, 0)], [0.065 * k, 0.06 * k], seg=8)
    iron = b.using("iron", IRON, "hamhead", 1.0)
    iron.box(ham @ T(0, 1.16 * k, 0), (0.82 * k, 0.36 * k, 0.36 * k), bevel=0.05 * k)


def stocking(s: Set, m: np.ndarray, k: float, cloth: dict, trim: dict, seed: int) -> None:
    """Hung by its loop at m, its toe to +x, facing +z."""
    b = Builder(s.mesh("Props"), "cloth", dict(cloth, seed=seed), f"stocking{seed}", 0.35)
    leg = [(-0.24, 0.0), (-0.24, -0.72), (-0.27, -0.98), (-0.2, -1.16), (-0.02, -1.24), (0.32, -1.25), (0.52, -1.16),
           (0.56, -0.99), (0.46, -0.86), (0.28, -0.8), (0.22, -0.68), (0.24, 0.0)]
    b.prism(m, [(x * k, y * k) for x, y in leg], 0.24 * k, bevel=0.06 * k)
    b.using("cloth", dict(FUR, seed=seed), f"cuff{seed}", 0.0).box(m @ T(0, 0.02 * k, 0.12 * k), (0.62 * k, 0.28 * k, 0.36 * k),
                                                                bevel=0.09 * k)
    t = b.using("cloth", trim, f"toe{seed}", 0.0)
    t.prism(m @ T(0, 0, 0.21 * k), [(x * k, y * k) for x, y in
                                    [(0.3, -1.22), (0.5, -1.14), (0.53, -0.99), (0.44, -0.89), (0.3, -0.85)]], 0.045 * k)
    t.prism(m @ T(0, 0, 0.21 * k), [(x * k, y * k) for x, y in
                                    [(-0.245, -0.92), (-0.18, -1.13), (-0.02, -1.21), (0.0, -1.0), (-0.1, -0.9)]], 0.045 * k)


def sack(s: Set, x: float, z: float, k: float, yaw: float) -> None:
    """Santa's Sack, open and full of presents."""
    m = T(x, 0, z) @ Ry(yaw)
    b = Builder(s.mesh("Props"), "cloth", dict(RED_CLOTH, seed=5), "sack", 0.3)

    def body(u, v):
        a = 2 * math.pi * u
        prof = [(0.7, 0.0), (1.04, 0.22), (1.12, 0.7), (1.0, 1.25), (0.78, 1.72), (0.7, 1.95)]
        t = v * (len(prof) - 1)
        i = min(int(t), len(prof) - 2)
        f = t - i
        r = prof[i][0] * (1 - f) + prof[i + 1][0] * f
        y = prof[i][1] * (1 - f) + prof[i + 1][1] * f
        folds = 1 + 0.045 * math.sin(9 * a + 1.3) * v + 0.05 * math.sin(3 * a)
        return (r * folds * k * math.sin(a), y * k, r * folds * k * math.cos(a))

    b.grid(m, body, 30, 10, closed_u=True)
    b.using("cloth", {"color": "#5A1418"}, "sackin", 0.0).disc(m @ T(0, 1.8 * k, 0), 0.72 * k, 16)
    b.using("cloth", dict(FUR, seed=9), "sackfur", 0.0).grid(
        m, lambda u, v: ((0.74 + 0.13 * math.cos(2 * math.pi * v)) * k * math.sin(2 * math.pi * u),
                         (1.95 + 0.13 * math.sin(2 * math.pi * v)) * k,
                         (0.74 + 0.13 * math.cos(2 * math.pi * v)) * k * math.cos(2 * math.pi * u)), 22, 7, closed_u=True)
    rope = [(1.0 * k * math.sin(a), 1.42 * k, 1.0 * k * math.cos(a)) for a in np.linspace(0, 2 * math.pi, 19)]
    b.using("metal", GOLD, "sackrope", 0.0).tube(m, rope, 0.055 * k, seg=6, cap=False)


WRAPS = {
    "red": ({"color": "#C8302E", "mark_color": "#F6E3C6", "pattern": "dots"}, {"color": "#E9B64A"}),
    "green": ({"color": "#2F8048", "mark_color": "#F3EFE2", "pattern": "stripes"}, {"color": "#C32B2B"}),
    "blue": ({"color": "#3C78C8", "mark_color": "#E9F3FF", "pattern": "dots", "every": 0.5}, {"color": "#F1EEE8"}),
    "white": ({"color": "#F1EBDD", "mark_color": "#C8302E", "pattern": "stripes", "every": 0.5}, {"color": "#2F7A45"}),
    "purple": ({"color": "#7C46B4", "mark_color": "#C9A2EE", "pattern": "checks", "every": 0.6}, {"color": "#E9B64A"}),
}


def gift(s: Set, x, y, z, size, yaw, wrap: str, seed: int) -> None:
    present(s, x, y, z, size, yaw, WRAPS[wrap][0], WRAPS[wrap][1], seed)


# where things stand on the paving, for the drifts round them (snow.ground)
FOOT = [(4.7, -15.3, 3.4, 3.4), (-4.55, -13.6, 2.2, 2.2), (-5.3, -8.6, 0.6, 0.6), (5.6, -7.6, 0.6, 0.6),
        (9.5, -10.2, 2.2, 2.2), (-3.2, -28.0, 0.6, 0.6), (4.6, -28.0, 0.6, 0.6)]


def make() -> Set:
    s = Set()
    rng = np.random.default_rng(7)
    tree(s, 4.7, -15.3, 8.6, 12)
    snowman(s, -4.55, -13.6, 1.0, 16)
    # presents under the tree, on a crate and by the forge
    gift(s, 3.0, 0.05, -13.2, (1.25, 0.95, 1.1), 18, "red", 1)
    gift(s, 4.7, 0.05, -12.75, (1.05, 1.3, 1.0), -12, "green", 2)
    gift(s, 6.1, 0.05, -13.4, (1.3, 0.75, 1.0), 30, "blue", 3)
    gift(s, 1.95, 0.05, -14.5, (0.85, 0.7, 0.85), -28, "white", 4)
    gift(s, 3.75, 0.05, -12.15, (0.7, 0.55, 0.7), 40, "purple", 5)
    gift(s, -3.45, 1.8, -19.9, (1.0, 0.8, 0.9), 14, "white", 6)
    gift(s, 10.0, 2.1, -15.7, (1.2, 0.95, 1.0), -14, "red", 7)
    gift(s, 11.5, 2.1, -15.9, (0.9, 0.7, 0.8), 22, "green", 8)
    candy_cane(s, -5.3, -8.6, 3.5, 12, 1)
    candy_cane(s, 5.6, -7.6, 3.5, 168, 2)
    candy_cane(s, -3.2, -28.0, 3.6, 0, 3)
    candy_cane(s, 4.6, -28.0, 3.6, 180, 4)
    sack(s, 9.5, -10.2, 1.05, -10)
    gift(s, 9.2, 1.95, -10.15, (0.62, 0.62, 0.62), 24, "blue", 9)
    gift(s, 9.95, 1.8, -10.45, (0.6, 0.72, 0.55), -20, "white", 10)
    candy_cane_small = T(9.75, 1.7, -9.85) @ Rz(-16)
    small_cane(s, candy_cane_small, 1.15)
    # stockings along the working ledge beside the forge
    for i, (x, cloth, trim) in enumerate(((-13.75, RED_CLOTH, GREEN_CLOTH), (-12.75, GREEN_CLOTH, RED_CLOTH),
                                          (-11.75, RED_CLOTH, {"color": "#E9B64A"}))):
        stocking(s, T(x, 2.5, -12.16), 1.15, cloth, trim, i + 1)
    # fir along both aisle girders, lights in it, a red bow where it is hung
    b = Builder(s.mesh("Bows"), "cloth", dict(RED_CLOTH), "bows", 0.3)
    for side, x, anchors in ((1, -7.02, (12.2, 8.0, 3.5, -1.5, -6.6, -11.8, -17.0, -22.4, -28.0)),
                             (-1, 6.82, (12.2, 8.0, 3.5, -1.5, -7.0, -12.5, -18.2, -24.0, -29.2))):
        pts = []
        for a, c in zip(anchors, anchors[1:]):
            q = swag((x, 8.12, a), (x, 8.12, c), 0.95, 15)
            pts.append(q if not pts else q[1:])
        garland(s, np.concatenate(pts), 0.25, rng, lights=0.95)
        for z in anchors[1:]:
            bow(b, T(x + side * 0.26, 8.05, z) @ Ry(side * 50), 1.05, RED_CLOTH, f"bow{side}{z}")
    # strings of lights across the open sky
    for z, sag in ((-9.0, 1.15), (-16.5, 1.3), (-24.5, 1.2)):
        q = swag((-6.95, 9.95, z), (6.75, 9.95, z), sag, 27)
        cable(s.bits("Garland"), "wire", q, 0.035, 4)
        for j in range(1, 26, 2):
            s.bulb(q[j], 0.15)
    # the gate: fir along its beam, a wreath in the middle
    q = np.concatenate([swag((-3.5, 6.95, -32.35), (0.9, 7.1, -32.35), 0.75, 13),
                        swag((0.9, 7.1, -32.35), (5.3, 6.95, -32.35), 0.75, 13)[1:]])
    garland(s, q, 0.27, rng, lights=0.8)
    wreath(s, T(0.9, 6.7, -32.3), 1.15, rng, 1.35)
    wreath(s, T(7.4, 5.05, -12.02), 0.8, rng, 0.95)
    wreath(s, T(-7.6, 5.0, -18.24), 0.8, rng, 0.95)
    return s


def small_cane(s: Set, m: np.ndarray, tall: float) -> None:
    r, R = 0.075, 0.2
    path = [(0, y, 0) for y in np.linspace(0, tall - R, 4)]
    path += [(R - R * math.cos(a), tall - R + R * math.sin(a), 0) for a in np.linspace(0, math.pi, 7)[1:]]
    b = Builder(s.mesh("Props"), "candy", {"round": 2 * math.pi * r, "pitch": 0.36, "ao": 0.3}, "smallcane", 0.0)
    b.tube(m, path, r, seg=8)
