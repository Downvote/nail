"""The courtyard's building kit: low-poly pieces with chamfered edges, as the
module and prop sheets draw them.

Every piece is made of triangles with a colour at each corner. A piece's
broad faces take its colour; the narrow chamfers round its edges take a
lighter one, which is how the sheets show their edges (a pale rim on every
block, beam and tile). Pieces are built in their own frame and placed with
a 4x4 transform (`T`, `Rx`, `Ry`, `Rz`, multiplied left to right as in
Roblox: `T(...) @ Ry(...)` turns first, then moves).

Triangles go into a `Part`: one Part is one MeshPart in the game. Faces
wind anticlockwise seen from outside, with outward normals.

Only numpy is used.
"""

from __future__ import annotations

import numpy as np

# ---------------------------------------------------------------- colours


def rgb(hexstr: str) -> np.ndarray:
    """A colour from '#rrggbb', 0..1."""
    h = hexstr.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def lighten(c, t: float) -> np.ndarray:
    """`c` moved toward white by t."""
    c = np.asarray(c, float)
    return c + (1 - c) * t


def shade(c, k: float) -> np.ndarray:
    """`c` scaled by k (darker below 1), clamped."""
    return np.clip(np.asarray(c, float) * k, 0, 1)


def mix(a, b, t: float) -> np.ndarray:
    return np.asarray(a, float) * (1 - t) + np.asarray(b, float) * t


# The pale rim the sheets draw on every edge.
EDGE = 0.32


# ---------------------------------------------------------------- frames


def T(x: float = 0, y: float = 0, z: float = 0) -> np.ndarray:
    m = np.eye(4)
    m[:3, 3] = (x, y, z)
    return m


def Rx(deg: float) -> np.ndarray:
    a = np.radians(deg)
    m = np.eye(4)
    m[1:3, 1:3] = [[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]]
    return m


def Ry(deg: float) -> np.ndarray:
    a = np.radians(deg)
    m = np.eye(4)
    m[0, 0], m[0, 2], m[2, 0], m[2, 2] = np.cos(a), np.sin(a), -np.sin(a), np.cos(a)
    return m


def Rz(deg: float) -> np.ndarray:
    a = np.radians(deg)
    m = np.eye(4)
    m[0:2, 0:2] = [[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]]
    return m


def frame_between(p0, p1, up=(0.0, 1.0, 0.0)) -> np.ndarray:
    """A frame at the middle of p0..p1 whose local X runs from p0 to p1,
    local Y as close to `up` as it can be."""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    x = p1 - p0
    x /= np.linalg.norm(x)
    u = np.asarray(up, float)
    if abs(x @ u) > 0.99:
        u = np.array([0.0, 0.0, 1.0]) if abs(x[2]) < 0.9 else np.array([1.0, 0.0, 0.0])
    z = np.cross(x, u)
    z /= np.linalg.norm(z)
    y = np.cross(z, x)
    m = np.eye(4)
    m[:3, 0], m[:3, 1], m[:3, 2] = x, y, z
    m[:3, 3] = (p0 + p1) / 2
    return m


def apply(m: np.ndarray, pts) -> np.ndarray:
    pts = np.asarray(pts, float)
    return pts @ m[:3, :3].T + m[:3, 3]


# ---------------------------------------------------------------- texturing

# set to skin.dress: (world corners, corner colours, seed) -> the face's
# pieces (corners, atlas UVs, corner colours), how it wears the atlas
SKIN = None
_seed = [0]


def seed_from(m: np.ndarray) -> None:
    """Faces built next take their texture variant from where m stands, so
    one block's faces match and its neighbours' differ."""
    _seed[0] = int(abs(hash(tuple(np.round(np.asarray(m)[:3, 3], 2)))))


# ---------------------------------------------------------------- parts


class Part:
    """The triangles of one mesh. `kind` says how the game shows it:
    'Solid' (lit, casts shadows) or 'Glow' (Neon in one colour, `glow`:
    fire, lantern glass). A glowing part's corner colours only shade it
    within that colour."""

    def __init__(self, name: str, kind: str = "Solid", glow=None):
        self.name = name
        self.kind = kind
        self.glow = None if glow is None else np.asarray(glow, float)
        self._p: list[np.ndarray] = []
        self._c: list[np.ndarray] = []
        self._uv: list[np.ndarray] = []

    def add(self, p: np.ndarray, c: np.ndarray, uv: np.ndarray | None = None) -> None:
        p = np.asarray(p, np.float32).reshape(-1, 3, 3)
        self._p.append(p)
        self._c.append(np.asarray(c, np.float32).reshape(-1, 3, 3))
        self._uv.append(np.zeros((len(p), 3, 2), np.float32) if uv is None
                        else np.asarray(uv, np.float32).reshape(-1, 3, 2))

    def uvs(self) -> np.ndarray:
        """Each corner's place on the texture atlas, (T, 3, 2)."""
        if not self._uv:
            return np.zeros((0, 3, 2), np.float32)
        return np.concatenate(self._uv)

    def arrays(self) -> tuple[np.ndarray, np.ndarray]:
        if not self._p:
            return np.zeros((0, 3, 3), np.float32), np.zeros((0, 3, 3), np.float32)
        return np.concatenate(self._p), np.concatenate(self._c)

    def __len__(self) -> int:
        return sum(len(p) for p in self._p)


class Scene:
    """Named parts, in the order they were first asked for."""

    def __init__(self):
        self.parts: dict[str, Part] = {}
        self.lights: list[dict] = []

    def part(self, name: str, kind: str = "Solid", glow=None) -> Part:
        if name not in self.parts:
            self.parts[name] = Part(name, kind, glow)
        return self.parts[name]

    def light(self, kind: str, pos, color, brightness: float, range_: float) -> None:
        """A light the game puts in at `pos` (PointLight)."""
        self.lights.append({"kind": kind, "pos": [float(v) for v in pos],
                            "color": [float(v) for v in color],
                            "brightness": float(brightness), "range": float(range_)})

    def triangles(self) -> int:
        return sum(len(p) for p in self.parts.values())


# ---------------------------------------------------------------- faces


def polygon(part: Part, m: np.ndarray, pts, col, outward=None) -> None:
    """A flat convex polygon (local corners `pts`), fanned from its first
    corner. `col` is one colour or one per corner. If `outward` (a local
    point inside the solid) is given, the winding is turned to face away
    from it."""
    pts = np.asarray(pts, float)
    k = len(pts)
    cols = np.asarray(col, float)
    if cols.ndim == 1:
        cols = np.tile(cols, (k, 1))
    if outward is not None:
        n = np.cross(pts[1] - pts[0], pts[2] - pts[0])
        if np.linalg.norm(n) < 1e-12 and k > 3:
            n = np.cross(pts[2] - pts[0], pts[3] - pts[0])
        if n @ (pts.mean(0) - np.asarray(outward, float)) < 0:
            pts, cols = pts[::-1], cols[::-1]
    w = apply(m, pts)
    if SKIN is None:
        f = _fan(k)
        part.add(w[f], cols[f])
        return
    for pw, puv, pc in SKIN(w, cols, _seed[0]):
        f = _fan(len(pw))
        part.add(pw[f], pc[f], puv[f])


def _fan(k: int) -> np.ndarray:
    return np.array([[0, i, i + 1] for i in range(1, k - 1)])


# ---------------------------------------------------------------- block

_SIGNS = np.array([[sx, sy, sz] for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)], float)


def block(part: Part, m: np.ndarray, size, col, c: float = 0.08, edge=None,
          skip: tuple[str, ...] = (), top=None) -> None:
    """A box of `size` centred on m's origin with every edge chamfered by c.
    `edge` colours the chamfers (default: `col` lightened by EDGE), `top`
    the +Y face. `skip` leaves out faces ('x-', 'x+', 'y-', 'y+', 'z-',
    'z+') with the chamfers along them: faces against a wall or the
    ground that no one sees."""
    seed_from(m)
    h = np.asarray(size, float) / 2
    c = float(min(c, 0.45 * h.min() * 2))
    col = np.asarray(col, float)
    edge = lighten(col, EDGE) if edge is None else np.asarray(edge, float)
    top = col if top is None else np.asarray(top, float)
    names = ("x", "y", "z")
    gone = {(names.index(s[0]), 1 if s[1] == "+" else -1) for s in skip}
    if c <= 1e-6:
        for a in range(3):
            for s in (-1, 1):
                if (a, s) in gone:
                    continue
                b, d = (a + 1) % 3, (a + 2) % 3
                q = np.zeros((4, 3))
                q[:, a] = s * h[a]
                q[:, b] = [-h[b], h[b], h[b], -h[b]]
                q[:, d] = [-h[d], -h[d], h[d], h[d]]
                polygon(part, m, q, top if (a, s) == (1, 1) else col, outward=(0, 0, 0))
        return

    def vert(sig, a):
        """The corner `sig` (signs) of face axis a."""
        v = sig * (h - c)
        v[a] = sig[a] * h[a]
        return v

    # broad faces
    for a in range(3):
        for s in (-1, 1):
            if (a, s) in gone:
                continue
            b, d = (a + 1) % 3, (a + 2) % 3
            q = []
            for sb, sd in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                sig = np.zeros(3)
                sig[a], sig[b], sig[d] = s, sb, sd
                q.append(vert(sig, a))
            polygon(part, m, q, top if (a, s) == (1, 1) else col, outward=(0, 0, 0))
    # chamfers along the edges
    for a in range(3):
        for b in range(a + 1, 3):
            d = 3 - a - b
            for sa in (-1, 1):
                for sb in (-1, 1):
                    if (a, sa) in gone or (b, sb) in gone:
                        continue
                    q = []
                    for sd, face in ((-1, a), (1, a), (1, b), (-1, b)):
                        sig = np.zeros(3)
                        sig[a], sig[b], sig[d] = sa, sb, sd
                        q.append(vert(sig, face))
                    polygon(part, m, q, edge, outward=(0, 0, 0))
    # corner triangles
    for sig in _SIGNS:
        if any((a, int(sig[a])) in gone for a in range(3)):
            continue
        polygon(part, m, [vert(sig, 0), vert(sig, 1), vert(sig, 2)], edge, outward=(0, 0, 0))


def box_between(part: Part, lo, hi, col, c: float = 0.08, **kw) -> None:
    """An axis-aligned chamfered box from corner lo to corner hi (world)."""
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    block(part, T(*((lo + hi) / 2)), hi - lo, col, c, **kw)


def beam(part: Part, p0, p1, width: float, depth: float, col, c: float = 0.1,
         up=(0.0, 1.0, 0.0), **kw) -> None:
    """A timber from p0 to p1 (centre line), `width` across (local Z) and
    `depth` deep (local Y, toward `up`)."""
    m = frame_between(p0, p1, up)
    length = float(np.linalg.norm(np.asarray(p1, float) - np.asarray(p0, float)))
    block(part, m, (length, depth, width), col, c, **kw)


# ---------------------------------------------------------------- prism


def inset(poly: np.ndarray, d: float) -> np.ndarray:
    """A convex anticlockwise polygon moved in by d (mitred corners)."""
    poly = np.asarray(poly, float)
    k = len(poly)
    out = np.empty_like(poly)
    for i in range(k):
        p0, p1, p2 = poly[i - 1], poly[i], poly[(i + 1) % k]
        e0 = (p1 - p0) / np.linalg.norm(p1 - p0)
        e1 = (p2 - p1) / np.linalg.norm(p2 - p1)
        n0 = np.array([-e0[1], e0[0]])
        n1 = np.array([-e1[1], e1[0]])
        bis = n0 + n1
        denom = 1 + n0 @ n1
        out[i] = p1 + bis * (d / max(denom, 0.2))
    return out


def ccw(poly) -> np.ndarray:
    poly = np.asarray(poly, float)
    area = 0.5 * np.sum(poly[:, 0] * np.roll(poly[:, 1], -1) - np.roll(poly[:, 0], -1) * poly[:, 1])
    return poly if area > 0 else poly[::-1]


def prism(part: Part, m: np.ndarray, poly, depth: float, col, c: float = 0.06,
          edge=None, caps: tuple[bool, bool] = (True, True), side_cols=None) -> None:
    """A convex polygon (local XY, any winding) extruded `depth` along local
    Z, centred on Z = 0, the rims of both caps chamfered by c. `side_cols`
    optionally colours each side wall (one per polygon edge). `caps`:
    whether to build the (-Z, +Z) caps."""
    seed_from(m)
    poly = ccw(poly)
    k = len(poly)
    col = np.asarray(col, float)
    edge = lighten(col, EDGE) if edge is None else np.asarray(edge, float)
    hz = depth / 2
    c = float(min(c, hz * 0.9))
    inner = inset(poly, c) if c > 0 else poly
    centre = np.array([*poly.mean(0), 0.0])
    zo = hz - c

    def ring(p2, z):
        return np.column_stack([p2, np.full(len(p2), z)])

    o_back, o_front = ring(poly, -zo), ring(poly, zo)
    i_back, i_front = ring(inner, -hz), ring(inner, hz)
    for i in range(k):
        j = (i + 1) % k
        sc = col if side_cols is None else np.asarray(side_cols[i], float)
        polygon(part, m, [o_back[i], o_back[j], o_front[j], o_front[i]], sc, outward=centre)
        if c > 0:
            if caps[1]:
                polygon(part, m, [o_front[i], o_front[j], i_front[j], i_front[i]], edge, outward=centre)
            if caps[0]:
                polygon(part, m, [o_back[j], o_back[i], i_back[i], i_back[j]], edge, outward=centre)
    if caps[1]:
        polygon(part, m, i_front, col, outward=centre)
    if caps[0]:
        polygon(part, m, i_back[::-1], col, outward=centre)


def chamfered_poly(poly, c: float) -> np.ndarray:
    """A convex polygon with each corner cut off by c (for upright edges)."""
    poly = ccw(poly)
    k = len(poly)
    out = []
    for i in range(k):
        p0, p1, p2 = poly[i - 1], poly[i], poly[(i + 1) % k]
        a = p1 + (p0 - p1) / np.linalg.norm(p0 - p1) * min(c, np.linalg.norm(p0 - p1) * 0.45)
        b = p1 + (p2 - p1) / np.linalg.norm(p2 - p1) * min(c, np.linalg.norm(p2 - p1) * 0.45)
        out += [a, b]
    return np.array(out)


def slab(part: Part, m: np.ndarray, poly, depth: float, col, c: float = 0.06, **kw) -> None:
    """`prism` with every edge chamfered: the profile's corners are cut
    too, and the cut faces take the edge colour."""
    poly = ccw(poly)
    cut = chamfered_poly(poly, c)
    col = np.asarray(col, float)
    edge = lighten(col, EDGE) if kw.get("edge") is None else np.asarray(kw["edge"], float)
    sides = [col if i % 2 == 1 else edge for i in range(len(cut))]
    # cut's edges alternate: corner cut (from a to b of one corner), then
    # the shortened original edge (b of one corner to a of the next)
    kw.pop("edge", None)
    prism(part, m, cut, depth, col, c, edge=edge, side_cols=sides, **kw)


# ---------------------------------------------------------------- lathe


def lathe(part: Part, m: np.ndarray, profile, seg: int, cols, cap_bottom: bool = True,
          cap_top: bool = True, phase: float = 0.0, stave_jitter: float = 0.0,
          rng: np.random.Generator | None = None) -> None:
    """A solid of revolution about local Y: `profile` is (radius, y) from
    the bottom up, `seg` faces round. `cols` is one colour or one per
    band (between profile rows). `stave_jitter` varies each face's colour
    a little (barrel staves)."""
    seed_from(m)
    prof = np.asarray(profile, float)
    n = len(prof)
    cols = np.asarray(cols, float)
    if cols.ndim == 1:
        cols = np.tile(cols, (n - 1, 1))
    ang = phase + np.arange(seg) * 2 * np.pi / seg
    ca, sa = np.cos(ang), np.sin(ang)
    jit = np.ones(seg)
    if stave_jitter and rng is not None:
        jit = 1 + rng.uniform(-stave_jitter, stave_jitter, seg)
    for b in range(n - 1):
        (r0, y0), (r1, y1) = prof[b], prof[b + 1]
        for s in range(seg):
            t = (s + 1) % seg
            q = [(r0 * ca[s], y0, r0 * sa[s]), (r0 * ca[t], y0, r0 * sa[t]),
                 (r1 * ca[t], y1, r1 * sa[t]), (r1 * ca[s], y1, r1 * sa[s])]
            if r0 < 1e-6:
                q = q[1:]
            elif r1 < 1e-6:
                q = q[:3]
            mid = np.array([0.0, (y0 + y1) / 2, 0.0])
            polygon(part, m, q, shade(cols[b], jit[s]), outward=mid)
    if cap_bottom and prof[0, 0] > 1e-6:
        r, y = prof[0]
        polygon(part, m, [(r * ca[s], y, r * sa[s]) for s in range(seg)], cols[0],
                outward=(0, y + 1, 0))
    if cap_top and prof[-1, 0] > 1e-6:
        r, y = prof[-1]
        polygon(part, m, [(r * ca[s], y, r * sa[s]) for s in range(seg)], cols[-1],
                outward=(0, y - 1, 0))


# ---------------------------------------------------------------- finishing


def contact_shade(p: np.ndarray, c: np.ndarray, height: float = 0.9, k: float = 0.78) -> np.ndarray:
    """Darkens corners near the ground (y < height) toward k at y = 0: a
    cheap stand-in for the occlusion where things meet the floor."""
    y = p[..., 1]
    t = np.clip(y / height, 0, 1) ** 0.6
    f = k + (1 - k) * t
    return c * f[..., None]


def normals(p: np.ndarray) -> np.ndarray:
    n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    ln = np.linalg.norm(n, axis=1, keepdims=True)
    return n / np.maximum(ln, 1e-12)
