"""A Meshy tray, with its slabs taken off, as the base a block sits in.

Every Meshy "16 slabs on a tray" model (tray_split.py) comes on a wooden
tray with a raised rim. This keeps the tray and drops the slabs, then fits
the tray to one slab: the rim keeps its own shape, at half the scale the
slabs were given (at their full scale it is a crate's round one slab), and
only the middle stretches or shrinks, so the inside fits the slab with a
little room round it. Its texture is recoloured to the courtyard's timber
(the atlas's wood cells, tools/courtyard/skin.py) so it reads as the same
wood as the beams behind the bench: their mean colour, their spread of
hue, and a little more than their spread of light, so the tray's grain
still shows.

For the game's block, which is far thinner than a Meshy slab, the heights
can be refitted too (--floor, --wall): the floor stretched or squashed to
a set thickness, and the rim to a set height above it.

Usage (from the repository root):
    python3 tools/slabs/tray_base.py look [batch ...]
        every batch's bare tray in one sheet: meshy_trays/base/trays.png
    python3 tools/slabs/tray_base.py fit BATCH W D [--room R] [--out NAME]
            [--rim F] [--floor T --wall H] [--own-colour]
        the tray of BATCH fitted round a W x D slab footprint (studs):
        meshy_trays/base/NAME.glb (default tray_base), and its sizes in
        NAME.json
Needs numpy, trimesh, opencv-python and Pillow.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
import trimesh
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import tray_split  # noqa: E402
from tray_look import render  # noqa: E402

TRAYS = HERE / "meshy_trays"
OUT = TRAYS / "base"
ROOM = 0.3  # studs between the slab and the rim's inner face, each side
# The rim at this share of the scale the slabs were given: at their own
# scale it is a crate's (1.9 studs wide, 1.4 tall) round a single slab.
RIM = 0.5
GRID = 256  # height map cells across the tray, for finding the rim
COURTYARD = HERE.parent / "courtyard"
# the tray's grain against the courtyard timber's: its spread of light this
# many times theirs (painted beams are flatter than a carved tray)
GRAIN = 1.5


def bare_tray(batch: str) -> trimesh.Trimesh:
    """The batch's tray right way up, long side along X, slabs dropped."""
    path = TRAYS / f"{batch}v2" / "model.glb"
    best = None
    for sign in (1.0, -1.0):
        mesh = tray_split.load(path)
        tray_split.face_up(mesh, sign)
        tray_split.square_up(mesh)
        groups = tray_split.pieces(mesh)
        slabs = tray_split.slab_pieces(mesh, groups)
        if not slabs:
            continue
        share = tray_split.top_share(mesh, np.concatenate(slabs))
        if best is None or share > best[0]:
            best = (share, mesh, groups, slabs)
    if best is None:
        raise SystemExit(f"{batch}: found no slabs")
    _, mesh, groups, slabs = best
    ext = np.ptp(mesh.vertices, axis=0)
    if ext[2] > ext[0]:
        tray_split.quarter_turn(mesh)
    # keep the tray: the piece with the largest footprint and the flat
    # strips of floor and wall; slabs and the bits of broken ones go
    gone = set(np.concatenate(slabs).tolist())
    info = []
    for idx in groups:
        p = mesh.vertices[mesh.faces[idx].ravel()]
        e = np.ptp(p, axis=0)
        info.append((idx, e[0] * e[2], e))
    biggest = max(range(len(info)), key=lambda i: info[i][1])
    keep = np.zeros(len(mesh.faces), bool)
    for i, (idx, _, e) in enumerate(info):
        if i == biggest or e[1] <= 0.1 * max(e[0], e[2]):
            keep[idx] = True
    keep[list(gone)] = False
    mesh.update_faces(keep)
    mesh.remove_unreferenced_vertices()
    lo, hi = mesh.vertices.min(0), mesh.vertices.max(0)
    mesh.apply_translation([-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2])
    return mesh


def slab_scale(batch: str) -> float:
    """The scale tray_split gave this batch's slabs (studs per model unit)."""
    man = json.loads((TRAYS / f"{batch}v2" / "manifest.json").read_text())
    ks = [s["size"][0] / s["measured"][0] for s in man.get("slabs", []) if s.get("measured") and not s.get("broken")]
    if not ks:
        raise SystemExit(f"{batch}: no slab scales in the manifest")
    return float(np.median(ks))


def heights(mesh: trimesh.Trimesh) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The tray's top surface seen from above: highest point per cell."""
    v = mesh.vertices
    lo, hi = v[:, [0, 2]].min(0), v[:, [0, 2]].max(0)
    n = GRID
    hm = np.full((n, n), -np.inf)
    tri = v[mesh.faces]
    # sample each face densely enough for the grid (barycentric points)
    cell = (hi - lo) / n
    for t in tri:
        span = np.ptp(t[:, [0, 2]], axis=0) / cell
        k = int(np.clip(span.max() * 1.5, 1, 64))
        a, b = np.meshgrid(np.linspace(0, 1, k + 1), np.linspace(0, 1, k + 1))
        m = a + b <= 1
        a, b = a[m], b[m]
        p = t[0] * (1 - a - b)[:, None] + t[1] * a[:, None] + t[2] * b[:, None]
        ij = ((p[:, [0, 2]] - lo) / cell).astype(int).clip(0, n - 1)
        np.maximum.at(hm, (ij[:, 1], ij[:, 0]), p[:, 1])
    return hm, lo, hi


def measure(mesh: trimesh.Trimesh) -> dict:
    """Rim and floor of the bare tray (model units): the floor's top, the
    rim's top, and the inner faces of the rim along X and Z."""
    hm, lo, hi = heights(mesh)
    n = GRID
    mid = hm[n // 4 : 3 * n // 4, n // 4 : 3 * n // 4]
    floor = float(np.median(mid[np.isfinite(mid)]))
    top = float(np.percentile(hm[np.isfinite(hm)], 98))
    wall = floor + 0.5 * (top - floor)

    def inner(profile: np.ndarray, a: float, b: float) -> tuple[float, float]:
        xs = np.linspace(a, b, len(profile))
        up = np.isfinite(profile) & (profile > wall)
        half = len(profile) // 2
        left = np.flatnonzero(up[:half])
        right = np.flatnonzero(up[half:]) + half
        return (
            float(xs[left.max()]) if len(left) else a,
            float(xs[right.min()]) if len(right) else b,
        )

    band = slice(3 * n // 8, 5 * n // 8)
    along_x = np.nanmedian(np.where(np.isfinite(hm[band, :]), hm[band, :], np.nan), axis=0)
    along_z = np.nanmedian(np.where(np.isfinite(hm[:, band]), hm[:, band], np.nan), axis=1)
    x0, x1 = inner(along_x, lo[0], hi[0])
    z0, z1 = inner(along_z, lo[1], hi[1])
    return {"floor": floor, "top": top, "x": [x0, x1], "z": [z0, z1], "outer": [lo.tolist(), hi.tolist()]}


def stretch(x: np.ndarray, a: float, b: float, na: float, nb: float) -> np.ndarray:
    """Moves the rim zones (outside [a, b]) rigidly to sit outside [na, nb]
    and maps the middle linearly between."""
    out = np.empty_like(x)
    left, right = x < a, x > b
    mid = ~(left | right)
    out[left] = x[left] - a + na
    out[right] = x[right] - b + nb
    out[mid] = na + (x[mid] - a) / (b - a) * (nb - na)
    return out


def wood_stats() -> tuple[np.ndarray, np.ndarray]:
    """Mean and spread (OpenCV 8-bit Lab) of the courtyard atlas's timber
    cells, the beams' and posts' paint."""
    import cv2

    sys.path.insert(0, str(COURTYARD))
    import skin

    atlas = cv2.cvtColor(cv2.imread(str(skin.ATLAS)), cv2.COLOR_BGR2LAB).astype(np.float64)
    m = 8  # clear of the cells' padding
    px = []
    for v in range(dict(skin.CELLS)["wood"]):
        x0, y0 = skin.cell_origin(skin.START["wood"] + v)
        px.append(atlas[y0 + m:y0 + skin.CELL - m, x0 + m:x0 + skin.CELL - m].reshape(-1, 3))
    px = np.concatenate(px)
    return px.mean(0), px.std(0)


def wood_tone(mesh: trimesh.Trimesh) -> np.ndarray:
    """The tray's colour map recoloured to the courtyard's timber: its own
    pixels (those its faces use) moved in Lab to the beams' mean and
    spread (GRAIN times theirs in lightness). Returns the new map (RGB uint8)."""
    import cv2

    img = np.asarray(mesh.visual.material.baseColorTexture.convert("RGB"))
    h, w = img.shape[:2]
    mask = np.zeros((h, w), np.uint8)
    uv = mesh.visual.uv
    pts = np.round(np.stack([uv[:, 0] * w, (1 - uv[:, 1]) * h], 1) * 16).astype(np.int32)
    for f in mesh.faces:
        cv2.fillConvexPoly(mask, pts[f], 255, shift=4)
    lab = cv2.cvtColor(img, cv2.COLOR_RGB2LAB).astype(np.float64)
    own = lab[mask > 0]
    mu, sd = own.mean(0), np.maximum(own.std(0), 1e-3)
    wmu, wsd = wood_stats()
    wsd = wsd * np.array([GRAIN, 1.0, 1.0])
    # the whole map moves alike, so what filtering pulls in at an island's
    # edge is recoloured too
    out = (lab - mu) / sd * wsd + wmu
    rgb = cv2.cvtColor(np.clip(out, 0, 255).astype(np.uint8), cv2.COLOR_LAB2RGB)
    print(f"tray colour: Lab {mu.round(1)} -> {wmu.round(1)} (spread {sd.round(1)} -> {wsd.round(1)})")
    return rgb


def heights_to(y: np.ndarray, floor: float, top: float, new_floor: float, wall: float) -> np.ndarray:
    """Heights refitted: the floor (0 up to its top) to `new_floor` thick,
    the rim above it to stand `wall` over the floor."""
    out = np.empty_like(y)
    below = y <= floor
    out[below] = y[below] / floor * new_floor
    out[~below] = new_floor + (y[~below] - floor) / (top - floor) * wall
    return out


def fit(batch: str, width: float, depth: float, room: float, out: str = "tray_base", rim: float = RIM,
        floor: float | None = None, wall: float | None = None, own_colour: bool = False) -> dict:
    from PIL import Image as PILImage

    mesh = bare_tray(batch)
    k = slab_scale(batch) * rim
    mesh.apply_scale(k)
    m = measure(mesh)
    hw, hd = width / 2 + room, depth / 2 + room
    v = mesh.vertices.copy()
    v[:, 0] = stretch(v[:, 0], m["x"][0], m["x"][1], -hw, hw)
    v[:, 2] = stretch(v[:, 2], m["z"][0], m["z"][1], -hd, hd)
    if floor is not None and wall is not None:
        v[:, 1] = heights_to(v[:, 1], m["floor"], m["top"], floor, wall)
        m["floor"], m["top"] = floor, floor + wall
    mesh.vertices = v
    if not own_colour:
        mesh.visual.material.baseColorTexture = PILImage.fromarray(wood_tone(mesh))
    OUT.mkdir(parents=True, exist_ok=True)
    mesh.export(OUT / f"{out}.glb")
    ext = np.ptp(mesh.vertices, axis=0)
    info = {
        "batch": batch,
        "scale": k,
        "size": [float(e) for e in ext],
        "floor": m["floor"],
        "rim": m["top"],
        "inner": [2 * hw, 2 * hd],
        "faces": int(len(mesh.faces)),
    }
    info["colour"] = "own" if own_colour else "courtyard wood"
    (OUT / f"{out}.json").write_text(json.dumps(info, indent=1) + "\n")
    print(
        f"{batch}: {ext[0]:.2f} x {ext[1]:.2f} x {ext[2]:.2f} studs, floor top {m['floor']:.2f}, "
        f"rim top {m['top']:.2f}, inside {2 * hw:.2f} x {2 * hd:.2f}, {len(mesh.faces)} faces"
    )
    return {"mesh": mesh, **info}


def look(batches: list[str]) -> None:
    cells = []
    for b in batches:
        try:
            mesh = bare_tray(b)
        except SystemExit as e:
            print(e)
            continue
        tex = np.asarray(mesh.visual.material.baseColorTexture.convert("RGB"))
        v = mesh.vertices[mesh.faces].reshape(-1, 3)
        uv = mesh.visual.uv[mesh.faces].reshape(-1, 2)
        size = tuple(float(x) for x in np.ptp(mesh.vertices, axis=0))
        img = Image.fromarray(render(v, np.arange(len(v)).reshape(-1, 3), uv, tex, size))
        ImageDraw.Draw(img).text((8, 6), b, fill=(255, 255, 255))
        cells.append(img)
        print(b, "ok", len(mesh.faces), "faces")
    w, h = cells[0].size
    cols = 5
    rows = (len(cells) + cols - 1) // cols
    out = Image.new("RGB", (cols * w, rows * h), (40, 40, 44))
    for i, im in enumerate(cells):
        out.paste(im, ((i % cols) * w, (i // cols) * h))
    OUT.mkdir(parents=True, exist_ok=True)
    out.save(OUT / "trays.png")
    print("wrote", OUT / "trays.png")


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("look")
    a.add_argument("batches", nargs="*")
    b = sub.add_parser("fit")
    b.add_argument("batch")
    b.add_argument("width", type=float)
    b.add_argument("depth", type=float)
    b.add_argument("--room", type=float, default=ROOM)
    b.add_argument("--out", default="tray_base")
    b.add_argument("--rim", type=float, default=RIM, help="the rim's scale as a share of the slabs'")
    b.add_argument("--floor", type=float, help="the floor's thickness (studs); with --wall")
    b.add_argument("--wall", type=float, help="the rim's height over the floor (studs); with --floor")
    b.add_argument("--own-colour", action="store_true", help="keep Meshy's colour")
    args = ap.parse_args()
    if args.cmd == "look":
        names = args.batches or sorted(
            (p.name[: -len("v2")] for p in TRAYS.glob("batch*v2")), key=lambda s: int(s[len("batch") :])
        )
        look(names)
    else:
        if (args.floor is None) != (args.wall is None):
            raise SystemExit("--floor and --wall go together")
        fit(args.batch, args.width, args.depth, args.room, args.out, args.rim, args.floor, args.wall,
            args.own_colour)


if __name__ == "__main__":
    main()
