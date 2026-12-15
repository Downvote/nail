"""The basic hammer (tools/hammers/basic.py) as meshes on the slab's UV
layout, so that any material's slab look dresses any of its parts
(request: "for the hammers, just use the basic hammer you made yourself
for all hammers, with material changes only changing the texture of parts
of the hammer", then "remove the gem for the socket part. instead, the
material that is equiped in socket changes the gold parts of the orginal
hammer model, which are the rings at the bottom and the part right below
the hammer").

The shapes are basic.py's, less the gem, in five meshes:

  HammerHead    the head                       the head material
  HammerCup     the cup under the head         the socket material
  HammerShaft   the shaft                      the handle material
  HammerCollar  the two bands under the cup    the socket material
  HammerGrip    the two bands at the grip and the foot   the socket material

The head and the cup grow with a hammer's size; the shaft, the collar and
the grip keep theirs (the collar moves down with the cup's foot), as
Client.HammerModel draws every hammer.

Every UV lands inside the slab's top face (block.py's chart y+), clear of
its weathered rim, at the slab's own density, so a part shows its
material at the size the slab does, its pattern unstretched:

  the head    unrolled round its length: the head's length along the top
              face's length (a wood's grain runs along the head), the way
              round its outline across, its front half and its back half
              mirrored on each other so the pattern meets itself along
              the middle of the top and the bottom; each striking face
              and each step between the rims and ends laid flat on its own
  the shaft   unrolled round its length, its length along the top face's
              (the grain runs down the handle), its seam at the back
  the cup, the bands and the foot   unrolled round, the way round along
              the top face's length, down the profile across it, their
              seams at the back

Positions are hammer space (Client.HammerModel; shapes.py): the origin in
the middle of the head, +X along the head, +Z down the handle, +Y the side
the game shows. block.py exports them with the block's meshes, so the
server loads them with those (Server.Systems.SlabMeshes).

    python3 tools/slabs/basichammer.py    # review render, out/basichammer.png
"""

from __future__ import annotations

import sys
from functools import lru_cache
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "courtyard"))
sys.path.insert(0, str(HERE))
import block  # noqa: E402
import fbx  # noqa: E402
from kit import ccw, inset  # noqa: E402

sys.path.insert(0, str(HERE.parent / "hammers"))
import basic  # noqa: E402

NAMES = ("HammerHead", "HammerCup", "HammerShaft", "HammerCollar", "HammerGrip")
SIDES = basic.SIDES
CUP_SIDES = basic.SIDES + 4
MARGIN = 0.16  # studs kept clear of the top face's weathered rim

# ---------------------------------------------------------------- the top face


def _top() -> block.Chart:
    cs, _ = block.build()
    return next(c for c in cs if c.name == "y+")


TOP = _top()
TOP_W, TOP_H = TOP.extent  # studs
CENTRE = np.array([TOP_W / 2, TOP_H / 2])


def to_uv(ab: np.ndarray) -> np.ndarray:
    """Studs on the top face, from its top left corner as the image shows
    it (a across, b down), as UVs (v up)."""
    ab = np.asarray(ab, float)
    x = TOP.rect[0] + ab[..., 0] * TOP.rho
    y = TOP.rect[1] + ab[..., 1] * TOP.rho
    return np.stack([x / block.ATLAS, 1 - y / block.ATLAS], -1)


def inside(ab: np.ndarray) -> bool:
    ab = np.asarray(ab).reshape(-1, 2)
    return bool((ab[:, 0] >= MARGIN - 1e-6).all() and (ab[:, 0] <= TOP_W - MARGIN + 1e-6).all()
                and (ab[:, 1] >= MARGIN - 1e-6).all() and (ab[:, 1] <= TOP_H - MARGIN + 1e-6).all())


# ---------------------------------------------------------------- triangles


class Part:
    """Triangles (corner positions, UVs on the top face in studs, corner normals)."""

    def __init__(self) -> None:
        self.p: list[np.ndarray] = []
        self.ab: list[np.ndarray] = []
        self.vn: list[np.ndarray] = []

    def tri(self, p, ab, vn, outward=None) -> None:
        p, ab, vn = (np.asarray(v, float) for v in (p, ab, vn))
        fn = np.cross(p[1] - p[0], p[2] - p[0])
        if np.linalg.norm(fn) < 1e-9:
            return
        want = vn.sum(0) if outward is None else np.asarray(outward, float)
        if fn @ want < 0:
            p, ab, vn = p[[0, 2, 1]], ab[[0, 2, 1]], vn[[0, 2, 1]]
        self.p.append(p)
        self.ab.append(ab)
        self.vn.append(vn)

    def quad(self, p, ab, vn, outward=None) -> None:
        self.tri(p[[0, 1, 2]], ab[[0, 1, 2]], vn[[0, 1, 2]], outward)
        self.tri(p[[0, 2, 3]], ab[[0, 2, 3]], vn[[0, 2, 3]], outward)

    def arrays(self):
        return np.array(self.p), np.array(self.ab), np.array(self.vn)


def _unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


# ---------------------------------------------------------------- the head


def _section(hz: float, hy: float, c: float) -> np.ndarray:
    """basic.py's chamfered section of a length of head, as (z, y) round its
    outline, with a point in the middle of the top and of the bottom so
    no side crosses them (the unrolling folds there)."""
    poly = ccw(basic.chamfered_rect(hz, hy, c))  # local (x, y) = world (-z, y) after Ry(90)
    out = []
    k = len(poly)
    for i in range(k):
        a, b = poly[i], poly[(i + 1) % k]
        out.append(a)
        if abs(a[0] - b[0]) < 1e-9 and a[1] * b[1] < 0:  # an end of the outline crossing y = 0
            out.append(np.array([a[0], 0.0]))
    return np.array(out)


def _fold(ring: np.ndarray) -> np.ndarray:
    """How far round the outline each point of a ring (local (x, y): world
    -z, y) is from the top's middle, the back half folded onto the front:
    0 at the top's middle, a quarter of the way round at the front's
    middle, half way at the bottom's."""
    zw = -ring[:, 0]
    y = ring[:, 1]
    # start at the point at the top's middle (y = 0, z < 0), go round by +y
    start = int(np.argmin(np.where(np.abs(y) < 1e-9, zw, np.inf)))
    k = len(ring)
    order = [(start + i) % k for i in range(k)]
    # walk the +y way round: flip the order if the next point is at -y
    if y[order[1]] < 0:
        order = [order[0]] + order[1:][::-1]
    t = np.zeros(k)
    run = 0.0
    for i in range(1, k):
        run += float(np.linalg.norm(ring[order[i]] - ring[order[i - 1]]))
        t[order[i]] = run
    total = run + float(np.linalg.norm(ring[order[0]] - ring[order[-1]]))
    return np.where(t > total / 2, total - t, t), total


def _world(ring: np.ndarray, x: float) -> np.ndarray:
    """A ring in local (x, y) (world -z, y) at length x, in hammer space."""
    return np.column_stack([np.full(len(ring), x), ring[:, 1], -ring[:, 0]])


def _length(part: Part, sec: np.ndarray, profile, caps) -> None:
    """A length of head along X: the section swept through profile (x,
    inset) pairs, as basic.py's prisms (Mesh.prism) are."""
    rings = [(x, inset(sec, d) if d > 0 else sec) for x, d in profile]
    k = len(sec)
    for (x0, r0), (x1, r1) in zip(rings, rings[1:]):
        t0, P0 = _fold(r0)
        t1, P1 = _fold(r1)
        w0, w1 = _world(r0, x0), _world(r1, x1)
        for i in range(k):
            j = (i + 1) % k
            p = np.array([w0[i], w0[j], w1[j], w1[i]])
            if np.linalg.norm(p[1] - p[0]) < 1e-7 and np.linalg.norm(p[2] - p[3]) < 1e-7:
                continue
            # the front's middle (a quarter round) on the top face's middle
            b = np.array([t0[i] - P0 / 4, t0[j] - P0 / 4, t1[j] - P1 / 4, t1[i] - P1 / 4]) + CENTRE[1]
            a = np.array([x0, x0, x1, x1]) + CENTRE[0]
            fn = _unit(np.cross(p[2] - p[0], p[3] - p[1]))
            mid = p.mean(0)
            out = np.array([0.0, mid[1], mid[2]])
            if fn @ out < 0:
                fn = -fn
            part.quad(p, np.column_stack([a, b]), np.repeat(fn[None], 4, 0), out)
    for side, (x, ring) in ((0, rings[0]), (1, rings[-1])):
        if not caps[side]:
            continue
        s = -1.0 if side == 0 else 1.0
        w = _world(ring, x)
        n = np.array([s, 0.0, 0.0])
        # laid flat, seen from outside: y across (mirrored on the -X side), z down
        centre = CENTRE + np.array([np.sign(x) * 2.5 if abs(x) > 1e-9 else 0.0, 0.0])
        ab = np.column_stack([centre[0] - s * w[:, 1], centre[1] + w[:, 2]])
        c = w.mean(0)
        cab = ab.mean(0)
        for i in range(len(w)):
            j = (i + 1) % len(w)
            part.tri(np.array([c, w[i], w[j]]), np.array([cab, ab[i], ab[j]]), np.repeat(n[None], 3, 0), n)


def head() -> Part:
    part = Part()
    b = basic
    x1 = b.LENGTH / 2
    x0 = x1 - b.END
    xr = x0 - b.RIM
    _length(part, _section(b.BODY_H, b.BODY_H * 0.96, b.BODY_C), [(-xr - 0.01, 0.0), (xr + 0.01, 0.0)],
            (False, False))
    for s in (-1, 1):
        lo, hi = sorted((s * xr, s * x0))
        _length(part, _section(b.RIM_H, b.RIM_H * 0.96, b.RIM_C), [(lo, 0.0), (hi, 0.0)], (True, True))
        lo, hi = sorted((s * x0, s * x1))
        inner, outer = 0.03, b.FACE_BEVEL
        prof = basic.bevelled(lo, hi, inner if s > 0 else outer, outer if s > 0 else inner)
        _length(part, _section(b.END_H, b.END_H * 0.96, b.END_C), prof, (True, True))
    return part


# ---------------------------------------------------------------- round parts


def lathe(part: Part, profile, n: int, at: tuple[float, float], along: bool = False) -> None:
    """Round the Z axis: (radius, z) pairs down the profile, n sides, shaded
    smooth round and sharp between bands. Unrolled with the way round
    (arc at each band's own radius, 0 at the front, the seam at the back)
    along the top face's length and down the profile across it, from `at`
    (the front at the top of the profile); `along` turns that, the profile
    along the length. A band lying flat (across the axis) is laid flat as
    seen from below or above instead."""
    prof = [(max(r, 0.0), z) for r, z in profile]
    phi = -np.pi + 2 * np.pi * np.arange(n + 1) / n  # from the back, round by the front (+Y) to the back
    # the front is +Y: x = -sin, y = cos keeps the outline running anticlockwise seen from -Z
    ring = np.column_stack([-np.sin(phi), np.cos(phi)])
    run = 0.0
    for (r0, z0), (r1, z1) in zip(prof, prof[1:]):
        seg = float(np.hypot(r1 - r0, z1 - z0))
        if seg < 1e-9:
            continue
        nr, nz = (z1 - z0) / seg, -(r1 - r0) / seg  # outward in (r, z): +r for a profile running down
        p0 = np.column_stack([ring * r0, np.full(n + 1, z0)])
        p1 = np.column_stack([ring * r1, np.full(n + 1, z1)])
        v = np.column_stack([ring * nr, np.full(n + 1, nz)])
        flat = abs(z1 - z0) < 0.15 * abs(r1 - r0)
        for i in range(n):
            j = i + 1
            p = np.array([p0[i], p0[j], p1[j], p1[i]])
            vn = np.array([v[i], v[j], v[j], v[i]])
            mid = p.mean(0)
            out = vn.mean(0)
            if flat:
                ab = np.column_stack([at[0] + p[:, 0], at[1] + 0.5 + p[:, 1] * np.sign(nz)])
            else:
                # seen from the front, +X is to the right and phi runs toward -X: the
                # way round runs left to right (or, turned with the profile along, up)
                arc = np.array([phi[i] * r0, phi[j] * r0, phi[j] * r1, phi[i] * r1])
                down = np.array([run, run, run + seg, run + seg])
                ab = np.column_stack([down, arc]) if along else np.column_stack([-arc, down])
                ab = ab + np.array(at)
            if np.linalg.norm(mid[:2]) < 1e-9:
                continue
            part.quad(p, ab, vn, out)
        run += seg


def cup() -> Part:
    part = Part()
    top = basic.BODY_H - 0.02
    r = basic.GRIP_R
    prof = [(0.28, top), (0.52, top + 0.02), (0.54, top + 0.09), (0.5, top + 0.13), (0.42, top + 0.34),
            (0.33, top + 0.46), (0.35, top + 0.48), (0.35, top + 0.56), (r + 0.01, top + 0.58)]
    lathe(part, prof, CUP_SIDES, (CENTRE[0], 0.55))
    return part


def shaft() -> Part:
    part = Part()
    r = basic.GRIP_R
    prof = [(r, 0.45), (r, 6.12), (r + 0.015, 6.135), (r + 0.015, 6.37)]
    length = prof[-1][1] - prof[0][1]
    lathe(part, prof, SIDES, (CENTRE[0] - length / 2, CENTRE[1]), along=True)
    return part


def _band(part: Part, a: float, b: float, out: float, at) -> None:
    r = basic.GRIP_R
    lathe(part, [(r, a), (r + out, a + 0.015), (r + out, b - 0.015), (r, b)], SIDES, at)


def collar() -> Part:
    part = Part()
    _band(part, 1.22, 1.38, 0.06, (CENTRE[0] - 1.6, 1.0))
    _band(part, 1.4, 1.5, 0.045, (CENTRE[0] + 1.6, 1.0))
    return part


def grip() -> Part:
    part = Part()
    r = basic.GRIP_R
    _band(part, 5.83, 5.95, 0.05, (CENTRE[0] - 1.6, 2.2))
    _band(part, 5.97, 6.13, 0.065, (CENTRE[0] + 1.6, 2.2))
    lathe(part, [(r + 0.01, 6.33), (0.29, 6.37), (0.3, 6.46), (0.27, 6.55), (0.15, basic.GRIP_END),
                 (0.0, basic.GRIP_END)], SIDES, (CENTRE[0], 1.7))
    return part


BUILDERS = {"HammerHead": head, "HammerCup": cup, "HammerShaft": shaft, "HammerCollar": collar,
            "HammerGrip": grip}


@lru_cache(maxsize=1)
def parts() -> dict[str, tuple[np.ndarray, np.ndarray, np.ndarray]]:
    """Each mesh's triangles (T, 3, 3), UVs (T, 3, 2) and corner normals."""
    out = {}
    for name, make in BUILDERS.items():
        p, ab, vn = make().arrays()
        assert inside(ab), f"{name}: UVs off the top face's middle ({ab.reshape(-1, 2).min(0)}, {ab.reshape(-1, 2).max(0)})"
        out[name] = (p, to_uv(ab), vn)
    return out


# ---------------------------------------------------------------- the worn layout
#
# The same five meshes again (WornHead, WornCup, ...), for a material whose
# hammer has maps of its own (tools/slabs/wornhammer.py: zoomed out further
# than its slab, worn at the hammer's own edges). On the slab's layout the
# parts share texels (the shaft lies under most of the head), so nothing
# can be painted at one part's edges alone; here each part's UVs are moved
# whole, by whole texels, to a place of their own down the texture, so the
# maps are the slab-layout ones cut and moved, their pattern unchanged.
WORN = {n: "Worn" + n[len("Hammer"):] for n in NAMES}
WORN_PAD = 16  # texels between the parts


def _pixels(uv: np.ndarray) -> tuple[int, int, int, int]:
    """A part's UVs' bounds in texels: (y0, y1, x0, x1), image rows down."""
    u = uv.reshape(-1, 2)
    x0, x1 = int(np.floor(u[:, 0].min() * block.ATLAS)), int(np.ceil(u[:, 0].max() * block.ATLAS))
    y0, y1 = int(np.floor((1 - u[:, 1].max()) * block.ATLAS)), int(np.ceil((1 - u[:, 1].min()) * block.ATLAS))
    return y0, y1, x0, x1


@lru_cache(maxsize=1)
def worn_moves() -> dict[str, tuple[tuple[int, int, int, int], int, int]]:
    """Per part: its texels' bounds on the slab layout, and how far (rows
    down, columns across) they move to the worn layout: stacked down the
    texture WORN_PAD apart."""
    out, y = {}, WORN_PAD
    for name, (_, uv, _) in parts().items():
        y0, y1, x0, x1 = _pixels(uv)
        out[name] = ((y0, y1, x0, x1), y - y0, WORN_PAD - x0)
        y += (y1 - y0) + WORN_PAD
    assert y <= block.ATLAS, f"the worn layout runs {y - block.ATLAS} texels off the texture"
    return out


@lru_cache(maxsize=1)
def worn_parts() -> dict[str, tuple[np.ndarray, np.ndarray, np.ndarray]]:
    """The worn meshes: each part's triangles and normals, its UVs moved."""
    out = {}
    for name, (p, uv, vn) in parts().items():
        _, dy, dx = worn_moves()[name]
        out[WORN[name]] = (p, uv + np.array([dx, -dy]) / block.ATLAS, vn)
    return out


def records(name: str) -> np.ndarray:
    p, uv, vn = (worn_parts() if name in WORN.values() else parts())[name]
    rec = np.zeros(len(p), fbx.SMOOTH_RECORD)
    rec["p"] = p
    n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    rec["n"] = n / np.linalg.norm(n, axis=1, keepdims=True)
    rec["c"] = 1.0
    rec["uv"] = uv
    rec["vn"] = vn
    return rec


def measure() -> dict:
    """The head's measurements Client.HammerModel poses and aims by, at size 1."""
    b = basic
    xr = b.LENGTH / 2 - b.END - b.RIM
    return {
        "face": -b.LENGTH / 2,
        "radius": round(min(b.END_H, b.END_H * 0.96) - b.FACE_BEVEL, 4),
        "body": {"x0": -round(xr, 4), "x1": round(xr, 4), "hy": round(b.BODY_H * 0.96, 4), "hz": b.BODY_H},
        "cupFoot": round(b.BODY_H - 0.02 + 0.58, 4),
        "gripEnd": b.GRIP_END,
    }


# ---------------------------------------------------------------- review


# a few builds: (head, handle, socket); the first is Config.STARTER_BUILD
REVIEW = [("pine", "balsa", "birch"), ("granite", "oak", "gold"), ("obsidian", "birch", "asteroidiron")]


def render(build, W: int = 300, H: int = 560, worn: Path | None = None):
    """Offline views (not Roblox's renderer) of one build: the whole hammer
    from the front, and the head close from in front of its face. With
    `worn` (a folder of wornhammer.py's maps), a part whose material has
    maps there wears them on its worn mesh, as the game draws it."""
    sys.path.insert(0, str(HERE.parent / "hammers"))
    import json

    import hammerlook as look
    import preview
    from PIL import Image

    own = set(json.loads((worn / "parts.json").read_text())) if worn else set()
    material = {"HammerHead": build[0], "HammerShaft": build[1]}
    shots = [(np.array([0.6, 1.2, 17.0]), np.array([0.1, -2.6, 0.0]), 30.0),
             (np.array([-5.4, 2.4, 5.6]), np.array([0.0, -0.5, 0.0]), 30.0)]
    out = Image.new("RGB", (W * len(shots), H))
    for k, (eye, target, fov) in enumerate(shots):
        frame = np.zeros((H, W, 3))
        depth = np.full((H, W), np.inf)
        for name in NAMES:
            m = material.get(name, build[2])
            if m in own:
                p, uv, vn = worn_parts()[WORN[name]]
                maps, info = preview.load(m, worn, "Part", "parts.json")
            else:
                p, uv, vn = parts()[name]
                maps, info = preview.load(m)
            P, N = p @ look.UP.T, vn @ look.UP.T
            tid, bary = look.raster(P, eye, target, W, H, fov)
            im = look.shade(maps, (1, 1, 1), 0.0, P, uv, N, tid, bary, eye)
            hit = tid >= 0
            pos = np.einsum("hwj,hwjc->hwc", bary, P[np.maximum(tid, 0)])
            d = np.linalg.norm(pos - eye, axis=-1)
            take = hit & (d < depth)
            frame[take] = im[take]
            depth[take] = d[take]
        bg = np.linspace(0.2, 0.1, H)[:, None, None] * np.array([1.0, 0.96, 0.9])
        frame = np.where(np.isinf(depth)[..., None], bg, frame)
        out.paste(Image.fromarray((np.clip(frame, 0, 1) * 255).astype(np.uint8)), (k * W, 0))
    return out


def main() -> None:
    from PIL import Image, ImageDraw

    tris = {n: len(v[0]) for n, v in parts().items()}
    cells = [render(b) for b in REVIEW]
    sheet = Image.new("RGB", (sum(c.width for c in cells), cells[0].height + 24), (24, 20, 32))
    d = ImageDraw.Draw(sheet)
    x = 0
    for b, c in zip(REVIEW, cells):
        sheet.paste(c, (x, 24))
        d.text((x + 6, 6), f"head {b[0]}, handle {b[1]}, socket {b[2]}", fill=(255, 255, 255))
        x += c.width
    out = HERE / "out"
    out.mkdir(exist_ok=True)
    sheet.save(out / "basichammer.png")
    print(", ".join(f"{n} {t}" for n, t in tris.items()), "triangles;", out / "basichammer.png")


if __name__ == "__main__":
    main()
