"""The slab as meshes with one shared UV layout: the whole block and the two
halves it breaks into, and (tools/slabs/cube.py) the cube the menus show
each material as, on a layout of its own, and (tools/slabs/nail.py) the
nail's head and shank, on theirs, and (tools/slabs/basichammer.py) the
basic hammer's parts, on the top face's.

The block is BlockLooks.SIZE with every edge chamfered by CHAMFER. Each flat
piece of its surface (6 faces, 12 chamfers, 8 corner triangles) is a chart
on the texture, packed at one density so detail is even everywhere (the
underside, which is rarely seen, at half). The halves reuse the block's
charts for the surface they keep, so a half is painted exactly as the part
of the block it was, and each has its own chart for the fresh break: the
block's inside, where the nail split it.

Charts are laid flat along their longest edge. Positions are studs in the
block's frame (Y up, the camera on +Z), as Roblox has them.

    python3 tools/slabs/block.py        # writes tools/slabs/out/block.fbx + block.json
"""

from __future__ import annotations

import json
import sys
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "courtyard"))
import fbx  # noqa: E402

SIZE = np.array([7.92, 0.42, 3.28])
CHAMFER = 0.06
GAP = 0.02  # each half stops this far short of the middle
ATLAS = 1024
GUTTER = 6  # texels between charts
FRESH = 1  # tag: a fresh break


@dataclass
class Chart:
    name: str
    poly: np.ndarray  # (k, 3) convex, anticlockwise seen from outside
    normal: np.ndarray
    u: np.ndarray
    v: np.ndarray
    origin: np.ndarray
    extent: tuple[float, float]  # studs along u, v
    density: float = 1.0  # relative texel density
    tag: int = 0
    rect: tuple[int, int, int, int] = (0, 0, 0, 0)  # x, y, w, h in texels
    rho: float = 0.0  # texels per stud
    extra: dict = field(default_factory=dict)

    def uv(self, q: np.ndarray) -> np.ndarray:
        """UVs (v up) of points q (k, 3) on the chart's plane."""
        d = np.asarray(q, float) - self.origin
        a, b = d @ self.u, d @ self.v
        x = self.rect[0] + a * self.rho
        y = self.rect[1] + (self.extent[1] - b) * self.rho
        return np.column_stack([x / ATLAS, 1 - y / ATLAS])


def _unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def _outward(poly: np.ndarray, inside=np.zeros(3)) -> np.ndarray:
    n = np.zeros(3)
    for i in range(len(poly)):
        a, b = poly[i], poly[(i + 1) % len(poly)]
        n += np.cross(a, b)
    if n @ (poly.mean(0) - inside) < 0:
        poly = poly[::-1]
    return poly


def _chart(name: str, poly, density: float = 1.0, tag: int = 0, normal=None) -> Chart:
    poly = np.asarray(poly, float)
    if normal is None:
        poly = _outward(poly)
        n = np.zeros(3)
        for i in range(len(poly)):
            n += np.cross(poly[i], poly[(i + 1) % len(poly)])
        n = _unit(n)
    else:
        n = _unit(normal)
        nn = np.zeros(3)
        for i in range(len(poly)):
            nn += np.cross(poly[i], poly[(i + 1) % len(poly)])
        if nn @ n < 0:
            poly = poly[::-1]
    # lay the chart along its longest edge
    edges = [poly[(i + 1) % len(poly)] - poly[i] for i in range(len(poly))]
    longest = max(edges, key=lambda e: np.linalg.norm(e))
    u = _unit(longest)
    if u @ np.array([1.0, 0.7, 0.3]) < 0:
        u = -u
    v = np.cross(n, u)
    a, b = poly @ u, poly @ v
    origin = u * a.min() + v * b.min() + n * (poly[0] @ n)
    return Chart(name, poly, n, u, v, origin, (float(a.max() - a.min()), float(b.max() - b.min())),
                 density, tag)


_SIGNS = [np.array([sx, sy, sz], float) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]


def charts() -> list[Chart]:
    h = SIZE / 2
    c = CHAMFER

    def vert(sig, a):
        v = sig * (h - c)
        v[a] = sig[a] * h[a]
        return v

    out: list[Chart] = []
    names = "xyz"
    for a in range(3):
        for s in (-1, 1):
            b, d = (a + 1) % 3, (a + 2) % 3
            q = []
            for sb, sd in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                sig = np.zeros(3)
                sig[a], sig[b], sig[d] = s, sb, sd
                q.append(vert(sig, a))
            name = f"{names[a]}{'+' if s > 0 else '-'}"
            out.append(_chart(name, q, density=0.5 if name == "y-" else 1.0))
    for a in range(3):
        for b in range(a + 1, 3):
            d = 3 - a - b
            for sa in (-1, 1):
                for sb in (-1, 1):
                    q = []
                    for sd, face in ((-1, a), (1, a), (1, b), (-1, b)):
                        sig = np.zeros(3)
                        sig[a], sig[b], sig[d] = sa, sb, sd
                        q.append(vert(sig, face))
                    out.append(_chart(f"c{names[a]}{sa:+d}{names[b]}{sb:+d}", q))
    for sig in _SIGNS:
        out.append(_chart(f"k{sig[0]:+.0f}{sig[1]:+.0f}{sig[2]:+.0f}", [vert(sig, 0), vert(sig, 1), vert(sig, 2)]))
    # the fresh breaks: the block's cross-section at x = 0
    section = np.array([
        [0, -h[1], -h[2] + c], [0, -h[1], h[2] - c], [0, -h[1] + c, h[2]], [0, h[1] - c, h[2]],
        [0, h[1], h[2] - c], [0, h[1], -h[2] + c], [0, h[1] - c, -h[2]], [0, -h[1] + c, -h[2]],
    ])
    out.append(_chart("breakL", section, tag=FRESH, normal=(1, 0, 0)))
    out.append(_chart("breakR", section, tag=FRESH, normal=(-1, 0, 0)))
    return out


def _shelves(sizes: list[tuple[int, int]], width: int) -> tuple[list[tuple[int, int]], int]:
    """Shelf packing, tallest first. Returns each rect's place and the height used."""
    order = sorted(range(len(sizes)), key=lambda i: (-sizes[i][1], -sizes[i][0]))
    places: list[tuple[int, int]] = [(0, 0)] * len(sizes)
    x, y, row = GUTTER, GUTTER, 0
    for i in order:
        w, hgt = sizes[i]
        if x + w + GUTTER > width:
            x, y, row = GUTTER, y + row + GUTTER, 0
        places[i] = (x, y)
        x += w + GUTTER
        row = max(row, hgt)
    return places, y + row + GUTTER


def pack(cs: list[Chart]) -> float:
    """Gives every chart its rect at the highest density that fits."""
    lo, hi = 40.0, 400.0
    best = None
    for _ in range(40):
        rho = (lo + hi) / 2
        sizes = [(int(np.ceil(ch.extent[0] * rho * ch.density)) + 1,
                  int(np.ceil(ch.extent[1] * rho * ch.density)) + 1) for ch in cs]
        if max(w for w, _ in sizes) + 2 * GUTTER > ATLAS:
            hi = rho
            continue
        places, used = _shelves(sizes, ATLAS)
        if used <= ATLAS:
            lo, best = rho, (rho, sizes, places)
        else:
            hi = rho
    assert best is not None
    rho, sizes, places = best
    for ch, (w, hgt), (x, y) in zip(cs, sizes, places):
        ch.rect = (x, y, w, hgt)
        ch.rho = rho * ch.density
    return rho


def _clip(poly: np.ndarray, keep) -> np.ndarray:
    """The part of a convex polygon where keep(x) >= 0 (keep is linear in x)."""
    out = []
    for i in range(len(poly)):
        a, b = poly[i], poly[(i + 1) % len(poly)]
        fa, fb = keep(a), keep(b)
        if fa >= 0:
            out.append(a)
        if (fa >= 0) != (fb >= 0):
            t = fa / (fa - fb)
            out.append(a + (b - a) * t)
    return np.array(out)


def _fan(poly: np.ndarray) -> np.ndarray:
    return np.array([[poly[0], poly[i], poly[i + 1]] for i in range(1, len(poly) - 1)])


def triangles(cs: list[Chart], which: str):
    """Triangles (T, 3, 3), UVs (T, 3, 2) and tags (T,) of `which`:
    'Block', 'BlockLeft', 'BlockRight', or 'paint' (the block plus both
    breaks at x = 0, what the painter bakes)."""
    ps, uvs, tags = [], [], []
    for ch in cs:
        if ch.tag == FRESH:
            if which == "paint":
                poly = ch.poly
            elif (which, ch.name) == ("BlockLeft", "breakL"):
                poly = ch.poly + np.array([-GAP, 0, 0])
            elif (which, ch.name) == ("BlockRight", "breakR"):
                poly = ch.poly + np.array([GAP, 0, 0])
            else:
                continue
        else:
            poly = ch.poly
            if which == "BlockLeft":
                poly = _clip(poly, lambda q: -GAP - q[0])
            elif which == "BlockRight":
                poly = _clip(poly, lambda q: q[0] - GAP)
            if len(poly) < 3:
                continue
        tri = _fan(poly)
        ps.append(tri)
        # a break is painted where the block was cut (x = 0)
        flat = tri.copy()
        if ch.tag == FRESH:
            flat[..., 0] = 0
        uvs.append(ch.uv(flat.reshape(-1, 3)).reshape(-1, 3, 2))
        tags.append(np.full(len(tri), ch.tag))
    return np.concatenate(ps), np.concatenate(uvs), np.concatenate(tags)


def records(p: np.ndarray, uv: np.ndarray) -> np.ndarray:
    rec = np.zeros(len(p), fbx.RECORD)
    rec["p"] = p
    n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    rec["n"] = n / np.linalg.norm(n, axis=1, keepdims=True)
    rec["c"] = 1.0
    rec["uv"] = uv
    return rec


MESHES = ("Block", "BlockLeft", "BlockRight")


def build() -> tuple[list[Chart], float]:
    cs = charts()
    rho = pack(cs)
    return cs, rho


def main() -> None:
    cs, rho = build()
    out = HERE / "out"
    out.mkdir(exist_ok=True)
    meshes, spec = [], {"size": SIZE.tolist(), "chamfer": CHAMFER, "gap": GAP, "density": rho, "parts": []}
    for name in MESHES:
        p, uv, _ = triangles(cs, name)
        meshes.append((name, records(p, uv)))
        lo, hi = p.reshape(-1, 3).min(0), p.reshape(-1, 3).max(0)
        spec["parts"].append({"name": name, "triangles": int(len(p)), "min": lo.round(6).tolist(),
                              "max": hi.round(6).tolist()})
    # the menus' material cube (tools/slabs/cube.py) goes up with the block, as a
    # fourth MeshPart, so the server works out the import's turn of it with theirs
    import cube

    rec = cube.records()
    meshes.append((cube.NAME, rec))
    lo, hi = rec["p"].reshape(-1, 3).min(0), rec["p"].reshape(-1, 3).max(0)
    spec["parts"].append({"name": cube.NAME, "triangles": int(len(rec)), "min": lo.round(6).tolist(),
                          "max": hi.round(6).tolist()})
    # and the nail's head and shank (tools/slabs/nail.py), for the same reason
    import nail

    for name in nail.NAMES:
        rec = nail.records(name)
        meshes.append((name, rec))
        lo, hi = rec["p"].reshape(-1, 3).min(0), rec["p"].reshape(-1, 3).max(0)
        spec["parts"].append({"name": name, "triangles": int(len(rec)), "min": lo.round(6).tolist(),
                              "max": hi.round(6).tolist()})
    # and the basic hammer's parts (tools/slabs/basichammer.py), on the top
    # face's layout, so every hammer wears its materials' slab looks; last,
    # as it puts tools/hammers on the import path
    import basichammer

    # every form of them too (basichammer.FORMS: HammerHeadPeen, ...), then
    # all of those on the worn layout, for a material whose hammer has maps
    # of its own (basichammer.WORN, tools/slabs/wornhammer.py)
    for name in (*basichammer.ALL, *basichammer.WORN.values()):
        rec = basichammer.records(name)
        meshes.append((name, rec))
        lo, hi = rec["p"].reshape(-1, 3).min(0), rec["p"].reshape(-1, 3).max(0)
        spec["parts"].append({"name": name, "triangles": int(len(rec)), "min": lo.round(6).tolist(),
                              "max": hi.round(6).tolist()})
    (out / "block.fbx").write_bytes(fbx.write_fbx(fbx.scene(meshes)))
    (out / "block.json").write_text(json.dumps(spec, indent=2) + "\n")
    print(f"density {rho:.1f} texels/stud; " + ", ".join(f"{m['name']} {m['triangles']} tris" for m in spec["parts"]))


if __name__ == "__main__":
    main()
