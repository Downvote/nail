#!/usr/bin/env python3
"""The Meshy tray (tools/slabs/tray_base.py) as the base of the game's block.

The block the nail goes into (Shared.SlabAsset, 7.92 x 0.42 x 3.28 studs)
lies in a wooden tray in place of the bench's top stone (Server.Systems.
Stations): batch 2's tray, its rim at RIM of the slabs' scale, fitted round
the block with ROOM to spare each side, its floor FLOOR thick (the top
stone's thickness when it was made) and its rim WALL above the floor. The
bench now lays it WALL lower than that, so its rim is level with the
block's underside and the block's whole thickness stands above it. Its
colour is the courtyard's timber (tray_base.wood_tone).

With FILL the room inside the rim is filled up to the rim's top (request:
"Could you fill up the top of the tray so it looks like a wood slab?"): the
floor and the rim's inner face are lifted to the rim's top and the inner
walls, now flat, are dropped. The tray reads as a solid wood slab with the
rim's rounded outer edge, the block lying on its flat top. That top is
painted afresh as one clean board (request: "Paint over the markings made
by the slabs that were on it too"): the floor's paint carried the outlines
of the sixteen Meshy slabs it was made with, so the top gets its own UVs
in the floor's island (TOP_ISLAND), and the island is repainted in all
three maps with the grain of plank interiors from the tray's own sides
(TOP_GRAIN), every strip evened to one tone and feathered into the next
so no seam or line shows.

    python3 tools/slabs/tray_game.py build
        tools/slabs/out/tray.fbx (one MeshPart, BenchTray: the floor's
        underside on y = 0, centred in x and z, the long side along x) and
        tray.json, and its maps in assets/maps/tray (colour, normal and
        roughness, 1024 square)
    ROBLOX_API_KEY=... python3 tools/slabs/tray_game.py upload --user-id 123
        the three maps as Images and the FBX as a Model (only what changed,
        tools/slabs/tray_uploaded.json), then writes src/shared/TrayAsset.luau
        and assets/tray/TrayLook.model.json (its SurfaceAppearance)
    python3 tools/slabs/tray_game.py write
        only rewrites those two

Needs numpy, trimesh, opencv-python and Pillow.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(ROOT / "tools" / "courtyard"))
import fbx  # noqa: E402  tools/courtyard/fbx.py
import tray_base  # noqa: E402

OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "tray"
LOOK = ROOT / "assets" / "tray" / "TrayLook.model.json"
MODULE = ROOT / "src" / "shared" / "TrayAsset.luau"
LEDGER = HERE / "tray_uploaded.json"
NAME = "Nail Bench Tray"
PART = "BenchTray"

BATCH = "batch2"
BLOCK = (7.92, 0.42, 3.28)  # Shared.SlabAsset.size
ROOM = 0.15
RIM = 0.35
FLOOR = 0.8  # the bench's top stone when the tray was made
WALL = 0.28
FILL = True  # fill the room inside the rim up to the rim's top
LIP = 0.12  # studs outside the room's edge still lifted: the rim's inner face
UNDER = 0.45  # studs: vertices lower than this are the underside, never lifted
# The filled top's paint, in SIZE pixels of the maps (row 0 at the top):
# the floor's island, which only the floor used (x0, y0, x1, y1), and the
# plank interiors on the tray's sides whose grain it is painted with
# (x0, x1, y0, y1 each), clear of the planks' edges and of other islands.
TOP_ISLAND = (608, 547, 975, 1024)
TOP_GRAIN = ((165, 455, 790, 806), (165, 455, 830, 846), (165, 455, 910, 928), (165, 455, 950, 968))
TOP_INSET = 4  # pixels between the top's UVs and its island's edge
TOP_ROW = 40  # pixels across the grain each strip covers in the island
TOP_FEATHER = 10  # pixels each strip fades into the next
SIZE = 1024  # Roblox draws no texture bigger
CREASE = 40.0  # degrees: faces further apart than this keep their own normals
MAP_KINDS = ("Color", "Normal", "Roughness")

_spec = importlib.util.spec_from_file_location("shop_upload", ROOT / "tools" / "shop" / "upload.py")
assert _spec and _spec.loader
_shop = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_shop)
vector = _shop.vector


def corner_normals(v: np.ndarray, f: np.ndarray) -> np.ndarray:
    """Per corner (F, 3, 3): the area-weighted normals of the faces round
    its vertex that lie within CREASE of its own face, so the rim's rounded
    top shades smooth and its sharp edges stay sharp."""
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])  # length = 2 x area
    unit = fn / np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
    # faces round each vertex, by position (Meshy splits vertices at seams)
    key = np.round(v / 1e-4).astype(np.int64)
    _, vid = np.unique(key, axis=0, return_inverse=True)
    vid = vid.ravel()
    around: dict[int, list[int]] = {}
    for fi, tri in enumerate(f):
        for c in tri:
            around.setdefault(int(vid[c]), []).append(fi)
    cos = np.cos(np.radians(CREASE))
    out = np.zeros((len(f), 3, 3))
    for fi, tri in enumerate(f):
        for k, c in enumerate(tri):
            ring = np.array(around[int(vid[c])])
            near = ring[unit[ring] @ unit[fi] >= cos]
            n = fn[near].sum(0)
            out[fi, k] = n / max(np.linalg.norm(n), 1e-12)
    return out


def maps(mesh) -> dict[str, np.ndarray]:
    """The tray's colour (recoloured), normal and roughness maps at SIZE."""
    import cv2

    mat = mesh.visual.material
    colour = np.asarray(mat.baseColorTexture.convert("RGB"))
    normal = np.asarray(mat.normalTexture.convert("RGB")) if mat.normalTexture is not None else None
    rough = np.asarray(mat.metallicRoughnessTexture.convert("RGB"))[..., 1] \
        if mat.metallicRoughnessTexture is not None else None
    out = {"Color": cv2.resize(colour, (SIZE, SIZE), interpolation=cv2.INTER_AREA)}
    if normal is not None:
        n = cv2.resize(normal, (SIZE, SIZE), interpolation=cv2.INTER_AREA).astype(np.float64) / 127.5 - 1
        n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6)
        out["Normal"] = np.clip((n + 1) * 127.5, 0, 255).astype(np.uint8)
    if rough is not None:
        out["Roughness"] = cv2.resize(rough, (SIZE, SIZE), interpolation=cv2.INTER_AREA)
    return out


def bright_end(colour: np.ndarray) -> float:
    """The colour map's bright end: its 90th percentile of linear
    luminance, as tools/tone.py measures a look (Client.Controllers.BenchTone)."""
    c = colour.astype(np.float64) / 255
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    return float(np.percentile(lin @ np.array([0.2126, 0.7152, 0.0722]), 90))


def fill(mesh, inner: list[float], top: float):
    """The tray with the room inside its rim filled to `top`: every vertex
    above UNDER that lies inside the room, or within LIP outside its edge
    (the rim's inner face), is lifted to `top`; the faces that leaves flat
    on edge (the inner walls), and those left lying on the top face down
    (folds in the old floor, never seen from above), are dropped."""
    import trimesh

    v = np.asarray(mesh.vertices).copy()
    f = np.asarray(mesh.faces)
    uv = np.asarray(mesh.visual.uv)
    out = np.maximum(np.abs(v[:, 0]) - inner[0] / 2, np.abs(v[:, 2]) - inner[1] / 2)
    lift = (v[:, 1] > UNDER) & (out < LIP) & (v[:, 1] < top)
    v[lift, 1] = top
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    area = np.linalg.norm(fn, axis=1) / 2
    down = (fn[:, 1] < 0) & (np.abs(v[f][:, :, 1] - top) < 1e-6).all(1)
    f = f[(area > 1e-7) & ~down]
    used, f = np.unique(f, return_inverse=True)
    f = f.reshape(-1, 3)
    visual = trimesh.visual.TextureVisuals(uv=uv[used], material=mesh.visual.material)
    print(f"filled to {top:.2f}: {int(lift.sum())} vertices lifted, {len(mesh.faces) - len(f)} faces dropped "
          f"({int(down.sum())} face down on the top)")
    return trimesh.Trimesh(v[used], f, visual=visual, process=False)


def top_uv(mesh, top: float):
    """The filled mesh with its top (the faces lying flat at `top`) on
    vertices of its own, mapped flat onto TOP_ISLAND: the long side (x)
    across the island, the short side (z) down it."""
    import trimesh

    v = np.asarray(mesh.vertices)
    f = np.asarray(mesh.faces).copy()
    uv = np.asarray(mesh.visual.uv)
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
    up = (fn[:, 1] > 0.999) & (np.abs(v[f][:, :, 1] - top) < 1e-6).all(1)
    x0, y0, x1, y1 = TOP_ISLAND
    centre = uv[f].mean(1) * [SIZE, SIZE]
    centre[:, 1] = SIZE - centre[:, 1]
    inside = (centre[:, 0] > x0) & (centre[:, 0] < x1) & (centre[:, 1] > y0) & (centre[:, 1] < y1)
    seen = v[f][:, :, 1].max(1) > UNDER  # not the underside's few slivers
    assert not (inside & ~up & seen).any(), "only the floor may use the floor's island"
    corners = v[f[up]].reshape(-1, 3)
    lo, hi = corners[:, [0, 2]].min(0), corners[:, [0, 2]].max(0)
    t = (corners[:, [0, 2]] - lo) / (hi - lo)
    col = x0 + TOP_INSET + t[:, 0] * (x1 - x0 - 2 * TOP_INSET)
    row = y0 + TOP_INSET + t[:, 1] * (y1 - y0 - 2 * TOP_INSET)
    f[up] = len(v) + np.arange(len(corners)).reshape(-1, 3)
    visual = trimesh.visual.TextureVisuals(uv=np.vstack([uv, np.c_[col / SIZE, 1 - row / SIZE]]),
                                           material=mesh.visual.material)
    print(f"top: {int(up.sum())} faces mapped onto the floor's island, "
          f"{hi[0] - lo[0]:.2f} x {hi[1] - lo[1]:.2f} studs")
    return trimesh.Trimesh(np.vstack([v, corners]), f, visual=visual, process=False)


def paint_top(found: dict[str, np.ndarray]) -> None:
    """Repaint TOP_ISLAND in each map as one clean board: strips of
    TOP_GRAIN stretched along the island, TOP_ROW apart, each evened to the
    strips' mean and feathered into the next; the normal map flat."""
    import cv2

    x0, y0, x1, y1 = TOP_ISLAND
    w, h = x1 - x0, y1 - y0
    tall = TOP_ROW + 2 * TOP_FEATHER
    ramp = np.ones(tall)
    ramp[:TOP_FEATHER] = ramp[-TOP_FEATHER:][::-1] = (np.arange(TOP_FEATHER) + 0.5) / TOP_FEATHER
    for kind in ("Color", "Roughness"):
        img = found[kind].astype(np.float64)
        flat = img.ndim == 2
        if flat:
            img = img[..., None]
        strips = [img[sy0:sy1, sx0:sx1] for sx0, sx1, sy0, sy1 in TOP_GRAIN]
        mean = np.mean([s.reshape(-1, img.shape[2]).mean(0) for s in strips], 0)
        acc = np.zeros((h + 2 * tall, w, img.shape[2]))
        weight = np.zeros((h + 2 * tall, 1, 1))
        k, top = 0, tall - TOP_FEATHER
        while top < h + tall:
            s = strips[k % len(strips)]
            s = s - s.reshape(-1, img.shape[2]).mean(0) + mean
            s = cv2.resize(s, (w, tall), interpolation=cv2.INTER_CUBIC).reshape(tall, w, -1)
            if (k // len(strips)) % 2:
                s = s[:, ::-1]
            acc[top - TOP_FEATHER:top - TOP_FEATHER + tall] += s * ramp[:, None, None]
            weight[top - TOP_FEATHER:top - TOP_FEATHER + tall] += ramp[:, None, None]
            k += 1
            top += TOP_ROW + TOP_FEATHER
        board = acc[tall:tall + h] / weight[tall:tall + h]
        out = np.clip(np.round(board), 0, 255).astype(np.uint8)
        found[kind][y0:y1, x0:x1] = out[..., 0] if flat else out
    if "Normal" in found:
        found["Normal"][y0:y1, x0:x1] = (128, 128, 255)
    print(f"top painted: {k} strips of grain over {w} x {h} pixels")


def export_glb(mesh, found: dict[str, np.ndarray]) -> None:
    """The tray as the game draws it (its maps, no metalness), for the
    offline bench renders: tray_base.OUT / tray_game.glb."""
    import trimesh
    from PIL import Image

    rough = found.get("Roughness", np.full((SIZE, SIZE), 255, np.uint8))
    material = trimesh.visual.material.PBRMaterial(
        baseColorTexture=Image.fromarray(found["Color"]),
        normalTexture=Image.fromarray(found["Normal"]) if "Normal" in found else None,
        metallicRoughnessTexture=Image.fromarray(np.dstack([np.zeros_like(rough), rough, np.zeros_like(rough)])),
        metallicFactor=1.0, roughnessFactor=1.0)
    out = trimesh.Trimesh(mesh.vertices, mesh.faces, process=False,
                          visual=trimesh.visual.TextureVisuals(uv=mesh.visual.uv, material=material))
    out.export(tray_base.OUT / "tray_game.glb")


def build() -> None:
    from PIL import Image

    fitted = tray_base.fit(BATCH, BLOCK[0], BLOCK[2], ROOM, "tray_game", RIM, FLOOR, WALL)
    mesh = fitted["mesh"]
    floor = FLOOR
    if FILL:
        mesh = top_uv(fill(mesh, fitted["inner"], FLOOR + WALL), FLOOR + WALL)
        floor = FLOOR + WALL
    v, f = np.asarray(mesh.vertices), np.asarray(mesh.faces)
    rec = np.zeros(len(f), fbx.SMOOTH_RECORD)
    rec["p"] = v[f]
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    rec["n"] = fn / np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
    rec["vn"] = corner_normals(v, f)
    rec["c"] = 1.0
    rec["uv"] = np.asarray(mesh.visual.uv)[f]
    assert len(rec) <= fbx.MAX_TRIANGLES
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "tray.fbx").write_bytes(fbx.write_fbx(fbx.scene([(PART, rec)])))
    MAPS.mkdir(parents=True, exist_ok=True)
    found = maps(mesh)
    if FILL:
        paint_top(found)
        export_glb(mesh, found)
    for kind, img in found.items():
        Image.fromarray(img).save(MAPS / f"Tray_{kind}.png", optimize=True)
    lo, hi = v.min(0), v.max(0)
    info = {
        "part": {"name": PART, "triangles": int(len(f)), "min": [round(float(x), 4) for x in lo],
                 "max": [round(float(x), 4) for x in hi]},
        "floor": floor, "rim": FLOOR + WALL, "inner": fitted["inner"],
        "brightEnd": round(bright_end(found["Color"]), 4), "maps": sorted(found),
    }
    (OUT / "tray.json").write_text(json.dumps(info, indent=1) + "\n")
    print(f"wrote {OUT / 'tray.fbx'} ({len(f)} triangles, {np.round(hi - lo, 2)} studs), "
          f"maps {sorted(found)} in {MAPS.relative_to(ROOT)}, bright end {info['brightEnd']}")


def write(ledger: dict) -> None:
    info = ledger[NAME]["summary"]
    part = info["part"]
    ids = {kind: int(ledger[f"{NAME} {kind}"]["assetId"]) for kind in MAP_KINDS if f"{NAME} {kind}" in ledger}
    lines = [
        "--!strict",
        "-- Generated by tools/slabs/tray_game.py. Do not edit by hand.",
        "-- The wooden tray the block lies in (tools/slabs/tray_game.py: a Meshy",
        "-- tray fitted round the block, coloured as the courtyard's timber,",
        "-- the room inside its rim filled up to the rim's top so it reads as a",
        "-- solid wood slab), uploaded as a Model with one MeshPart named",
        "-- `part.name`; its maps are ReplicatedStorage.TrayLook (a",
        "-- SurfaceAppearance). In studs as exported: the floor's underside on",
        "-- y = 0, centred in x and z, the long side along x. `floor`: the",
        "-- floor's top (the rim's top, filled); `rim`: the rim's top (where the",
        "-- block's underside lies); `inner`: the room inside the rim;",
        "-- `brightEnd`: its colour map's bright end, for Client.Controllers.",
        "-- BenchTone.",
        "-- Server.Systems.BenchTray lays one on every bench.",
        "",
        "export type Part = {",
        "\tname: string,",
        "\ttriangles: number,",
        "\tmin: Vector3,",
        "\tmax: Vector3,",
        "}",
        "",
        "return {",
        f"\tassetId = {int(ledger[NAME]['assetId'])},",
        "\tpart = {",
        f"\t\tname = \"{part['name']}\",",
        f"\t\ttriangles = {part['triangles']},",
        f"\t\tmin = {vector(part['min'])},",
        f"\t\tmax = {vector(part['max'])},",
        "\t} :: Part,",
        f"\tfloor = {info['floor']:.9g},",
        f"\trim = {info['rim']:.9g},",
        f"\tinner = Vector2.new({info['inner'][0]:.9g}, {info['inner'][1]:.9g}),",
        f"\tbrightEnd = {info['brightEnd']:.9g},",
        "}",
        "",
    ]
    MODULE.write_text("\n".join(lines))
    props = {f"{kind}Map": f"rbxassetid://{ids[kind]}" for kind in MAP_KINDS if kind in ids}
    LOOK.parent.mkdir(parents=True, exist_ok=True)
    LOOK.write_text(json.dumps({"className": "SurfaceAppearance", "properties": props}, indent=2) + "\n")
    print(f"wrote {MODULE.relative_to(ROOT)} and {LOOK.relative_to(ROOT)}")


def upload(creator: dict) -> None:
    info = json.loads((OUT / "tray.json").read_text())
    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    _shop.LEDGER = LEDGER  # the shop's uploader saves to its own ledger file otherwise
    for kind in info["maps"]:
        _shop.create(ledger, f"{NAME} {kind}", "Image", MAPS / f"Tray_{kind}.png", "image/png",
                     f"Nail: the bench tray's {kind.lower()} map", creator)
    _shop.create(ledger, NAME, "Model", OUT / "tray.fbx", "model/fbx",
                 "Nail: the wooden tray the block lies in", creator)
    ledger = json.loads(LEDGER.read_text())
    ledger[NAME]["summary"] = info
    LEDGER.write_text(json.dumps(ledger, indent=1, sort_keys=True) + "\n")
    write(ledger)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("build")
    up = sub.add_parser("upload")
    who = up.add_mutually_exclusive_group(required=True)
    who.add_argument("--user-id", type=int)
    who.add_argument("--group-id", type=int)
    sub.add_parser("write")
    args = parser.parse_args()
    if args.command == "build":
        build()
    elif args.command == "upload":
        upload({"userId": str(args.user_id)} if args.user_id else {"groupId": str(args.group_id)})
    else:
        write(json.loads(LEDGER.read_text()))


if __name__ == "__main__":
    sys.exit(main())
