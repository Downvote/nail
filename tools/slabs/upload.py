#!/usr/bin/env python3
"""Upload the painted slabs and the block meshes to Roblox, and write what
the game needs to wear them.

    python3 tools/slabs/block.py                 # tools/slabs/out/block.fbx + .json
    python3 tools/slabs/paint_slabs.py --jobs=4  # assets/maps/slabs
    ROBLOX_API_KEY=... python3 tools/slabs/upload.py upload --user-id 123
    python3 tools/slabs/upload.py write          # only rewrite the outputs
    python3 tools/slabs/upload.py upload --user-id 123 --dry-run

`upload` sends every map of every material as an Image (a material's
Metalness only if any of it is metal, its Emissive only if it glows) and
the block FBX as a Model (Roblox makes it a Model of three MeshParts:
Block, BlockLeft and BlockRight, all sharing one UV layout). Each upload is
remembered in tools/slabs/uploaded.json with a hash of the file and its
creator, so running it again only sends what changed.

It sends each material's cube maps too (tools/slabs/cubepaint.py, in
assets/maps/cubes), the same way, and the nail's maps (tools/slabs/nail.py,
in assets/maps/nail: its head and shank are two more MeshParts of the
block's model).
`write` (and `upload`, when done) writes:
  assets/slabs/<material>.model.json  a SurfaceAppearance per material,
      which Rojo builds into ReplicatedStorage.SlabLooks (scripts may not
      set a SurfaceAppearance's maps, so the game clones these)
  src/shared/SlabAsset.luau  the model's id, each mesh's bounds, each
      material's colour map (worn as a plain texture should its
      SurfaceAppearance be missing), and the length of each slab painted
      from its Meshy slab (slabs.json "scale", tools/slabs/meshy_looks.py)
  assets/cubes/<material>.model.json and src/shared/CubeAsset.luau  the
      same for the menus' material cubes (ReplicatedStorage.CubeLooks)
  assets/nail/NailLook.model.json  the nail's SurfaceAppearance
      (ReplicatedStorage.NailLook)
  assets/parts/<material>.model.json  the basic hammer's own look, for a
      material whose hammer has maps of its own (assets/maps/parts,
      paint_slabs.py --hammer), worn on the worn meshes
      (ReplicatedStorage.PartLooks)

The key needs the Assets API (read and write). Only the standard library
is used.
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import struct
import sys
import threading
import time
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
# the materials removed from the game get no maps and no looks
sys.path.append(str(HERE.parent))
from removed import REMOVED  # noqa: E402

MAPS = ROOT / "assets" / "maps" / "slabs"
LOOKS = ROOT / "assets" / "slabs"
LEDGER = HERE / "uploaded.json"
MODULE = ROOT / "src" / "shared" / "SlabAsset.luau"
# the menus' material cubes (tools/slabs/cubepaint.py): their maps, looks and module
CUBE_MAPS = ROOT / "assets" / "maps" / "cubes"
CUBE_LOOKS = ROOT / "assets" / "cubes"
CUBE_MODULE = ROOT / "src" / "shared" / "CubeAsset.luau"
# the basic hammer's own maps (paint_slabs.py --hammer, wornhammer.py), for the
# materials that have them: their maps and looks (ReplicatedStorage.PartLooks)
PART_MAPS = ROOT / "assets" / "maps" / "parts"
PART_LOOKS = ROOT / "assets" / "parts"
NAIL_MAPS = ROOT / "assets" / "maps" / "nail"
NAIL_LOOK = ROOT / "assets" / "nail" / "NailLook.model.json"
FBX = HERE / "out" / "block.fbx"
MODEL = "Nail Slab Block"
JOBS = 4  # uploads at once (each mostly waits on Roblox processing it)
_LOCK = threading.Lock()  # one writer of the ledger at a time
# set on the first failure or rejected asset: the jobs still queued send nothing
# more ("If any upload is refused for moderation, stop immediately").
_STOP = threading.Event()

_spec = importlib.util.spec_from_file_location("texture_upload", HERE.parent / "textures" / "upload.py")
assert _spec and _spec.loader
_textures = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_textures)
request, multipart, API = _textures.request, _textures.multipart, _textures.API

# SurfaceAppearance property for each map
PROPERTY = {
    "Color": "ColorMap",
    "Normal": "NormalMap",
    "Roughness": "RoughnessMap",
    "Metalness": "MetalnessMap",
    "Emissive": "EmissiveMaskContent",
}


def stem(name: str, prefix: str = "Slab") -> str:
    return prefix + name[0].upper() + name[1:]


def png_max(path: Path) -> int:
    """The brightest sample in an 8-bit greyscale PNG (no imaging library:
    unfilter the rows by hand)."""
    data = path.read_bytes()
    pos, idat, width, height, ctype = 8, b"", 0, 0, 0
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos : pos + 8])
        body = data[pos + 8 : pos + 8 + length]
        if kind == b"IHDR":
            width, height, depth, ctype = struct.unpack(">IIBB", body[:10])
            if depth != 8:
                raise SystemExit(f"{path}: expected 8-bit samples")
        elif kind == b"IDAT":
            idat += body
        pos += 12 + length
    bpp = {0: 1, 2: 3, 4: 2, 6: 4}[ctype]
    raw = zlib.decompress(idat)
    stride = width * bpp
    prev = bytearray(stride)
    best = 0
    for y in range(height):
        f = raw[y * (stride + 1)]
        row = bytearray(raw[y * (stride + 1) + 1 : (y + 1) * (stride + 1)])
        for i in range(stride):
            a = row[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if f == 1:
                row[i] = (row[i] + a) & 255
            elif f == 2:
                row[i] = (row[i] + b) & 255
            elif f == 3:
                row[i] = (row[i] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                row[i] = (row[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        best = max(best, max(row[::bpp]))
        prev = row
        if best == 255:
            break
    return best


def wanted() -> dict[str, dict]:
    """Per material: the maps worth uploading, and its glow."""
    info = json.loads((MAPS / "slabs.json").read_text())
    out = {}
    for name in sorted(set(info) - set(REMOVED)):
        entry = info[name]
        maps = ["Color", "Normal", "Roughness"]
        if "Metalness" in entry["maps"] and png_max(MAPS / f"{stem(name)}_Metalness.png") > 2:
            maps.append("Metalness")
        if "Emissive" in entry["maps"] and entry["strength"] > 0:
            maps.append("Emissive")
        out[name] = {"maps": maps, "tint": entry["tint"], "strength": entry["strength"],
                     "scale": float(entry.get("scale", 1.0))}
    return out


def wanted_parts() -> dict[str, dict]:
    """Per material with maps of its own for the hammer: those maps."""
    path = PART_MAPS / "parts.json"
    info = json.loads(path.read_text()) if path.exists() else {}
    out = {}
    for name, entry in sorted(info.items()):
        if name in REMOVED:
            continue
        maps = ["Color", "Normal", "Roughness"]
        if "Metalness" in entry["maps"] and png_max(PART_MAPS / f"{stem(name, 'Part')}_Metalness.png") > 2:
            maps.append("Metalness")
        if "Emissive" in entry["maps"] and entry["strength"] > 0:
            maps.append("Emissive")
        out[name] = {"maps": maps, "tint": entry["tint"], "strength": entry["strength"]}
    return out


def wanted_cubes() -> dict[str, dict]:
    """Per material: its cube's maps (cubepaint keeps only those worth it)."""
    path = CUBE_MAPS / "cubes.json"
    info = json.loads(path.read_text()) if path.exists() else {}
    return {name: {"maps": [m for m in ("Color", "Normal", "Roughness", "Metalness", "Emissive") if m in e["maps"]],
                   "tint": e["tint"], "strength": e["strength"]} for name, e in sorted(info.items())
            if name not in REMOVED}


_SAME: dict[tuple[str, str], str] = {}


def same_image(ledger: dict, digest: str, creator: dict) -> str | None:
    """An asset already uploaded under this creator with exactly these bytes.

    *call*: a recolour keeps its base's normal and roughness maps byte for
    byte, so its entry points at the base's image instead of sending a copy.
    """
    if not _SAME:
        for entry in ledger.values():
            if isinstance(entry, dict) and entry.get("sha256") and entry.get("assetId"):
                _SAME.setdefault((entry["sha256"], json.dumps(entry.get("creator"), sort_keys=True)), entry["assetId"])
    return _SAME.get((digest, json.dumps(creator, sort_keys=True)))


def create(ledger: dict, key: str | None, name: str, kind: str, path: Path, ctype: str,
           description: str, creator: dict, dry: bool) -> bool:
    data = path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    known = ledger.get(name, {})
    if known.get("sha256") == digest and known.get("creator") == creator:
        return False
    if kind == "Image":
        with _LOCK:
            twin = same_image(ledger, digest, creator)
            if twin:
                ledger[name] = {"assetId": twin, "sha256": digest, "file": path.name, "creator": creator}
                if not dry:
                    LEDGER.write_text(json.dumps(ledger, indent=1, sort_keys=True) + "\n")
        if twin:
            print(f"  {name}: {twin} (same image)", flush=True)
            return False
    if dry:
        print(f"  would upload {name} ({len(data) // 1024} KB)")
        return True
    assert key
    meta = {"assetType": kind, "displayName": name, "description": description,
            "creationContext": {"creator": creator}}
    body, form = multipart([
        ("request", "", json.dumps(meta).encode(), None),
        ("fileContent", path.name, data, ctype),
    ])
    op = request("POST", f"{API}/assets", key, body, form)
    if not op.get("path"):
        raise SystemExit(f"unexpected reply: {op}")
    delay = 1.5
    for _ in range(60):
        if op.get("done"):
            break
        time.sleep(delay)
        delay = min(delay * 1.5, 10)
        op = request("GET", f"{API}/{op['path']}", key)
    if not op.get("done"):
        raise SystemExit(f"{name}: the upload did not finish: {op}")
    if "error" in op:
        raise SystemExit(f"{name}: the upload failed: {op['error']}")
    asset = op["response"]
    state = asset.get("moderationResult", {}).get("moderationState", "?")
    with _LOCK:
        ledger[name] = {"assetId": str(asset["assetId"]), "sha256": digest, "file": path.name, "creator": creator}
        if kind == "Image":
            _SAME.setdefault((digest, json.dumps(creator, sort_keys=True)), str(asset["assetId"]))
        LEDGER.write_text(json.dumps(ledger, indent=1, sort_keys=True) + "\n")
    print(f"  {name}: {asset['assetId']} ({state})", flush=True)
    if state.lower() in ("rejected", "moderated", "denied"):
        _STOP.set()
        raise SystemExit(f"{name}: moderation result {state}; stopped")
    return True


def asset(ledger: dict, name: str) -> str:
    return f"rbxassetid://{int(ledger[name]['assetId'])}"


def write_looks(ledger: dict, plan: dict[str, dict], prefix: str = "Slab", folder: Path = LOOKS) -> int:
    folder.mkdir(parents=True, exist_ok=True)
    keep = set()
    for name, entry in plan.items():
        if not all(f"{stem(name, prefix)}_{m}" in ledger for m in entry["maps"]):
            continue
        props: dict = {}
        for m in entry["maps"]:
            props[PROPERTY[m]] = asset(ledger, f"{stem(name, prefix)}_{m}")
        if "Emissive" in entry["maps"]:
            props["EmissiveStrength"] = round(float(entry["strength"]), 3)
            props["EmissiveTint"] = [round(float(c), 4) for c in entry["tint"]]
        model = {"className": "SurfaceAppearance", "properties": props}
        out = folder / f"{name}.model.json"
        out.write_text(json.dumps(model, indent=2) + "\n")
        keep.add(out.name)
    for stale in folder.glob("*.model.json"):
        if stale.name not in keep:
            stale.unlink()
    return len(keep)


def vector(v: list[float]) -> str:
    return "Vector3.new(" + ", ".join(f"{x:.9g}" for x in v) + ")"


def write_module(ledger: dict, plan: dict[str, dict]) -> None:
    model = ledger.get(MODEL)
    lines = [
        "--!strict",
        "-- Generated by tools/slabs/upload.py. Do not edit by hand.",
        "-- The block the nail goes into as meshes (tools/slabs/block.py): the whole",
        "-- block and the two halves it splits into, uploaded as a Model of",
        "-- MeshParts named as below, with one UV layout. Each material's painted",
        "-- maps (tools/slabs/paint_slabs.py) are a SurfaceAppearance in",
        "-- ReplicatedStorage.SlabLooks, named by the material; `colorMaps` holds",
        "-- each one's colour map, worn as a plain texture if that is missing;",
        "-- `glows` the glow tint of each material that glows but whose look has",
        "-- no glow mask; `lengths` each slab's length as a share of the block's",
        "-- where it is shorter (a slab painted from its Meshy slab keeps that",
        "-- slab's proportions, tools/slabs/meshy_looks.py; Shared.SlabSkin.sized).",
        "-- Bounds are studs from the whole block's centre (Shared.SlabSkin).",
        "",
        "export type Part = {",
        "\tname: string,",
        "\ttriangles: number,",
        "\tmin: Vector3,",
        "\tmax: Vector3,",
        "}",
        "",
        "return {",
        f"\tassetId = {int(model['assetId']) if model else 0},",
        f"\tsize = {vector(model['size']) if model else 'Vector3.zero'},",
        "\tparts = {",
    ]
    for mesh in (model or {}).get("meshes", []):
        lines += [
            "\t\t{",
            f"\t\t\tname = \"{mesh['name']}\",",
            f"\t\t\ttriangles = {mesh['triangles']},",
            f"\t\t\tmin = {vector(mesh['min'])},",
            f"\t\t\tmax = {vector(mesh['max'])},",
            "\t\t},",
        ]
    lines += ["\t} :: { Part },", "\tcolorMaps = {"]
    for name in plan:
        if f"{stem(name)}_Color" in ledger:
            lines.append(f"\t\t{name} = \"{asset(ledger, stem(name) + '_Color')}\",")
    lines += ["\t} :: { [string]: string },", "\tglows = {"]
    # a material that glows but whose look has no glow mask (a 70-sheet top,
    # which glows only as drawn): its tint, for the round glowing pieces
    # that wear it elsewhere (a socket's Glow, Client.HammerModel)
    for name, entry in plan.items():
        if entry["strength"] > 0 and "Emissive" not in entry["maps"]:
            r, g, b = (max(0, min(255, round(float(c) * 255))) for c in entry["tint"])
            lines.append(f"\t\t{name} = \"#{r:02X}{g:02X}{b:02X}\",")
    lines.append("\t} :: { [string]: string },")
    short = [f"\t\t{name} = {entry['scale']:.4g}," for name, entry in plan.items() if entry["scale"] < 1]
    # (stylua writes an empty table on one line)
    lines += ["\tlengths = {", *short, "\t} :: { [string]: number },"] if short else ["\tlengths = {} :: { [string]: number },"]
    lines += ["}", ""]
    MODULE.write_text("\n".join(lines))


def write_cube_module(ledger: dict, plan: dict[str, dict]) -> None:
    lines = [
        "--!strict",
        "-- Generated by tools/slabs/upload.py. Do not edit by hand.",
        "-- The cube the menus show each material as (tools/slabs/cube.py: the",
        "-- MeshPart named Cube in the block's model, Shared.SlabAsset). Each",
        "-- material's cube maps (tools/slabs/cubepaint.py) are a SurfaceAppearance",
        "-- in ReplicatedStorage.CubeLooks, named by the material; `colorMaps`",
        "-- holds each one's colour map, worn as a plain texture if that is missing.",
        "",
        "return {",
        "\tcolorMaps = {",
    ]
    for name in plan:
        if f"{stem(name, 'Cube')}_Color" in ledger:
            lines.append(f"\t\t{name} = \"{asset(ledger, stem(name, 'Cube') + '_Color')}\",")
    lines += ["\t} :: { [string]: string },", "}", ""]
    CUBE_MODULE.write_text("\n".join(lines))


def write_lookmaps() -> None:
    # every look's maps by id, for the client to load ahead (tools/lookmaps.py)
    spec = importlib.util.spec_from_file_location("lookmaps", HERE.parent / "lookmaps.py")
    assert spec and spec.loader
    lookmaps = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(lookmaps)
    lookmaps.write()


def wanted_nail() -> list[str]:
    """The nail's maps (tools/slabs/nail.py), those painted."""
    return [m for m in ("Color", "Normal", "Roughness", "Metalness") if (NAIL_MAPS / f"Nail_{m}.png").exists()]


def write_nail(ledger: dict) -> bool:
    maps = wanted_nail()
    if not maps or not all(f"Nail_{m}" in ledger for m in maps):
        return False
    props = {PROPERTY[m]: asset(ledger, f"Nail_{m}") for m in maps}
    NAIL_LOOK.parent.mkdir(parents=True, exist_ok=True)
    NAIL_LOOK.write_text(json.dumps({"className": "SurfaceAppearance", "properties": props}, indent=2) + "\n")
    return True


def write(ledger: dict, plan: dict[str, dict], cubes: bool = True) -> None:
    """Every look and module from the ledger (the cubes' too, unless not
    `cubes`: --no-cubes leaves them as they are)."""
    if write_nail(ledger):
        print(f"wrote the nail's SurfaceAppearance to {NAIL_LOOK.relative_to(ROOT)}")
    n = write_looks(ledger, plan)
    write_module(ledger, plan)
    print(f"wrote {n} SurfaceAppearances to {LOOKS.relative_to(ROOT)} and {MODULE.relative_to(ROOT)}")
    n = write_looks(ledger, wanted_parts(), "Part", PART_LOOKS)
    print(f"wrote {n} hammer SurfaceAppearances to {PART_LOOKS.relative_to(ROOT)}")
    if cubes:
        plan_cubes = wanted_cubes()
        n = write_looks(ledger, plan_cubes, "Cube", CUBE_LOOKS)
        write_cube_module(ledger, plan_cubes)
        print(f"wrote {n} cube SurfaceAppearances to {CUBE_LOOKS.relative_to(ROOT)} and {CUBE_MODULE.relative_to(ROOT)}")
    write_lookmaps()


def upload(creator: dict, dry: bool, only: list[str], cubes: bool = True) -> None:
    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    plan = wanted()
    key = None if dry else os.environ.get("ROBLOX_API_KEY")
    if not dry and not key:
        raise SystemExit("set ROBLOX_API_KEY")
    jobs = [(name, m, "Slab") for name, entry in plan.items() if not only or name in only for m in entry["maps"]]
    if cubes:
        jobs += [(name, m, "Cube") for name, entry in wanted_cubes().items() if not only or name in only
                 for m in entry["maps"]]
    jobs += [(name, m, "Part") for name, entry in wanted_parts().items() if not only or name in only
             for m in entry["maps"]]
    if not only or "nail" in only:
        jobs += [("nail", m, "Nail") for m in wanted_nail()]

    def one(job: tuple[str, str, str]) -> bool:
        if _STOP.is_set():
            return False
        try:
            return one_job(job)
        except BaseException:
            _STOP.set()
            raise

    def one_job(job: tuple[str, str, str]) -> bool:
        name, m, prefix = job
        if prefix == "Nail":
            return create(ledger, key, f"Nail_{m}", "Image", NAIL_MAPS / f"Nail_{m}.png", "image/png",
                          f"Nail: the nail's {m.lower()} map", creator, dry)
        folder, what = {"Slab": (MAPS, "slab"), "Cube": (CUBE_MAPS, "cube"), "Part": (PART_MAPS, "hammer")}[prefix]
        return create(ledger, key, f"{stem(name, prefix)}_{m}", "Image", folder / f"{stem(name, prefix)}_{m}.png",
                      "image/png", f"Nail: the {name} {what}'s {m.lower()} map", creator, dry)

    with ThreadPoolExecutor(1 if dry else JOBS) as pool:
        sent = sum(pool.map(one, jobs))
    summary = json.loads(FBX.with_suffix(".json").read_text())
    sent += create(ledger, key, MODEL, "Model", FBX, "model/fbx",
                   "Nail: the block the nail goes into, whole and split in two", creator, dry)
    if dry:
        print(f"{sent} to upload")
        return
    ledger[MODEL].update(size=summary["size"], meshes=summary["parts"])
    LEDGER.write_text(json.dumps(ledger, indent=1, sort_keys=True) + "\n")
    write(ledger, plan, cubes)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    up = sub.add_parser("upload")
    who = up.add_mutually_exclusive_group(required=True)
    who.add_argument("--user-id", type=int)
    who.add_argument("--group-id", type=int)
    up.add_argument("--dry-run", action="store_true")
    up.add_argument("--no-cubes", action="store_true", help="leave the cubes' maps, looks and module as they are")
    up.add_argument("names", nargs="*", help="only these materials' maps (and 'nail' for the nail's)")
    sub.add_parser("write")
    args = parser.parse_args()
    if args.command == "upload":
        creator = {"userId": str(args.user_id)} if args.user_id else {"groupId": str(args.group_id)}
        upload(creator, args.dry_run, args.names, cubes=not args.no_cubes)
    else:
        ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
        write(ledger, wanted())


if __name__ == "__main__":
    sys.exit(main())
