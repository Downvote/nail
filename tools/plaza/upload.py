#!/usr/bin/env python3
"""Upload the plaza to Roblox.

    python3 tools/plaza/meshy_props.py     # the props: maps, props.fbx, props.json
    python3 tools/plaza/build.py           # the plaza: plaza.fbx, plaza.json, PlazaData
    ROBLOX_API_KEY=... python3 tools/plaza/upload.py upload --user-id 123
    ROBLOX_API_KEY=... python3 tools/plaza/upload.py upload --group-id 456
    python3 tools/plaza/upload.py write    # only rewrite the generated files

`upload` creates, with the Open Cloud Assets API:

  every prop's maps (assets/maps/plaza/Prop_<id>_<Map>.png) as Images;
  the props (tools/plaza/out/props.fbx) as a Model of MeshParts, one per
      prop, named Prop_<id>;
  the plaza's ground, walls, stalls, gate and cliffs
      (tools/plaza/out/plaza.fbx) as a Model of MeshParts, which wear the
      workshop's texture atlas: tools/courtyard/atlas.png as
      tools/courtyard/upload.py uploaded it (it must not have changed since).

Then it writes:

  assets/plaza/Prop_<id>.model.json  each prop's maps as a SurfaceAppearance,
                                     which Rojo builds into
                                     ReplicatedStorage.PlazaLooks
  src/shared/PlazaAsset.luau         both models' ids, the atlas, and every
                                     mesh's name and bounds as exported (a
                                     prop's also its offset from its foot),
                                     by which the game sizes and places the
                                     parts (Server.Systems.PlazaAsset)

Each upload is remembered in tools/plaza/uploaded.json with a hash of the
file and its creator, so running it again only uploads what changed. The
key needs the Assets API (read and write). Only the standard library is
used.
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
LEDGER = HERE / "uploaded.json"
OUT = HERE / "out"
MAPS = ROOT / "assets" / "maps" / "plaza"
LOOKS = ROOT / "assets" / "plaza"
MODULE = ROOT / "src" / "shared" / "PlazaAsset.luau"
ATLAS = ROOT / "tools" / "courtyard" / "atlas.png"
ATLAS_LEDGER = ROOT / "tools" / "courtyard" / "uploaded.json"
ATLAS_NAME = "Nail Courtyard Atlas"
ENV_NAME = "Nail Plaza"
PROPS_NAME = "Nail Plaza Props"
WORKERS = 4

# SurfaceAppearance property for each map
PROPERTY = {"Color": "ColorMap", "Normal": "NormalMap", "Roughness": "RoughnessMap", "Metalness": "MetalnessMap"}

# The request and multipart helpers are shared with the texture uploader.
_spec = importlib.util.spec_from_file_location("texture_upload", HERE.parent / "textures" / "upload.py")
assert _spec and _spec.loader
_textures = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_textures)
request, multipart, API = _textures.request, _textures.multipart, _textures.API

_LOCK = threading.Lock()


def api_key() -> str:
    key = os.environ.get("ROBLOX_API_KEY")
    if not key:
        raise SystemExit("set ROBLOX_API_KEY")
    return key


def save(ledger: dict) -> None:
    LEDGER.write_text(json.dumps(ledger, indent=1, sort_keys=True) + "\n")


def create(ledger: dict, name: str, kind: str, path: Path, ctype: str, description: str, creator: dict) -> bool:
    """Uploads `path` as a new `kind` asset unless the ledger has this very
    file from this creator. Returns whether it uploaded."""
    data = path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    with _LOCK:
        known = dict(ledger.get(name, {}))
    if known.get("sha256") == digest and known.get("creator") == creator:
        return False
    meta = {"assetType": kind, "displayName": name, "description": description,
            "creationContext": {"creator": creator}}
    body, form = multipart([
        ("request", "", json.dumps(meta).encode(), None),
        ("fileContent", path.name, data, ctype),
    ])
    key = api_key()
    op = request("POST", f"{API}/assets", key, body, form)
    if not op.get("path"):
        raise SystemExit(f"unexpected reply: {op}")
    delay = 1.5
    for _ in range(80):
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
        entry = ledger.get(name, {})
        entry.update(assetId=str(asset["assetId"]), sha256=digest, file=path.name, creator=creator)
        ledger[name] = entry
        save(ledger)
    print(f"  {name}: {asset['assetId']} ({state})", flush=True)
    return True


def asset(ledger: dict, name: str) -> str:
    return f"rbxassetid://{int(ledger[name]['assetId'])}"


def map_name(prop: str, kind: str) -> str:
    return f"Nail Plaza {prop}_{kind}"


def atlas_id(creator: dict | None) -> str:
    """The workshop atlas as tools/courtyard/upload.py uploaded it; it must
    be this very file, from this creator."""
    entry = json.loads(ATLAS_LEDGER.read_text()).get(ATLAS_NAME)
    if not entry:
        raise SystemExit("the workshop atlas isn't uploaded: run tools/courtyard/upload.py first")
    if entry["sha256"] != hashlib.sha256(ATLAS.read_bytes()).hexdigest():
        raise SystemExit("tools/courtyard/atlas.png changed since it was uploaded: upload it again first")
    if creator is not None and entry["creator"] != creator:
        raise SystemExit(f"the atlas was uploaded by {entry['creator']}, not {creator}")
    return f"rbxassetid://{int(entry['assetId'])}"


# ------------------------------------------------------------------ writing


def vector(v: list[float]) -> str:
    return "Vector3.new(" + ", ".join(f"{x:.9g}" for x in v) + ")"


def write_looks(ledger: dict) -> int:
    LOOKS.mkdir(parents=True, exist_ok=True)
    names = set()
    for prop in ledger[PROPS_NAME]["props"]:
        props = {PROPERTY[kind]: asset(ledger, map_name(prop["name"], kind)) for kind in prop["maps"]}
        out = LOOKS / f"{prop['name']}.model.json"
        out.write_text(json.dumps({"className": "SurfaceAppearance", "properties": props}, indent=2) + "\n")
        names.add(out.name)
    for stale in LOOKS.glob("*.model.json"):
        if stale.name not in names:
            stale.unlink()
    return len(names)


def write_module(ledger: dict) -> None:
    env, props = ledger[ENV_NAME], ledger[PROPS_NAME]
    lines = [
        "--!strict",
        "-- Generated by tools/plaza/upload.py. Do not edit by hand.",
        "-- The plaza's look, uploaded as two Models of MeshParts:",
        "--   env:   the ground, walls, stalls, gate and cliffs (tools/plaza/build.py),",
        "--          a MeshPart per mesh below, named as here, which wear the",
        "--          workshop's texture atlas;",
        "--   props: one MeshPart per prop Meshy made (tools/plaza/meshy_props.py),",
        "--          named Prop_<id>, which wears the SurfaceAppearance of that name",
        "--          in ReplicatedStorage.PlazaLooks.",
        "-- Bounds are in studs as exported: an env mesh's in plaza space; a prop's",
        "-- side by side with the others, its foot (the middle of its base, its",
        "-- front toward +Z) at `offset`. Server.Systems.PlazaAsset sizes and",
        "-- places the parts from them.",
        "",
        "export type Part = { name: string, triangles: number, min: Vector3, max: Vector3 }",
        "export type Prop = { name: string, triangles: number, min: Vector3, max: Vector3, offset: Vector3 }",
        "",
        "return {",
        f"\tenvAssetId = {int(env['assetId'])},",
        f"\tpropsAssetId = {int(props['assetId'])},",
        f"\ttextureId = \"{env['atlas']}\",",
        "\tenv = {",
    ]
    for mesh in env["meshes"]:
        lines.append(
            f"\t\t{{ name = \"{mesh['name']}\", triangles = {mesh['triangles']}, "
            f"min = {vector(mesh['min'])}, max = {vector(mesh['max'])} }},"
        )
    lines += ["\t} :: { Part },", "\tprops = {"]
    for prop in props["props"]:
        pid = prop["name"].removeprefix("Prop_")
        lines += [
            f"\t\t{pid} = {{",
            f"\t\t\tname = \"{prop['name']}\",",
            f"\t\t\ttriangles = {prop['triangles']},",
            f"\t\t\tmin = {vector(prop['min'])},",
            f"\t\t\tmax = {vector(prop['max'])},",
            f"\t\t\toffset = {vector(prop['offset'])},",
            "\t\t},",
        ]
    lines += ["\t} :: { [string]: Prop },", "}", ""]
    MODULE.write_text("\n".join(lines))
    print(f"wrote {MODULE.relative_to(ROOT)}")


def write(ledger: dict) -> None:
    n = write_looks(ledger)
    print(f"wrote {n} SurfaceAppearances to {LOOKS.relative_to(ROOT)}")
    write_module(ledger)


# ------------------------------------------------------------------ upload


def upload(creator: dict) -> None:
    env_summary = json.loads((OUT / "plaza.json").read_text())
    props_summary = json.loads((OUT / "props.json").read_text())["props"]
    atlas = atlas_id(creator)
    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    jobs = []
    for prop in props_summary:
        for kind, file in prop["maps"].items():
            jobs.append((map_name(prop["name"], kind), MAPS / file,
                         f"Nail: the plaza's {prop['name'].removeprefix('Prop_')}, its {kind.lower()} map"))
    print(f"{len(jobs)} prop maps")
    with ThreadPoolExecutor(WORKERS) as pool:
        done = list(pool.map(lambda job: create(ledger, job[0], "Image", job[1], "image/png", job[2], creator), jobs))
    print(f"  uploaded {sum(done)}, {len(done) - sum(done)} already there")
    create(ledger, PROPS_NAME, "Model", OUT / "props.fbx", "model/fbx",
           "Nail: the plaza's props (lamps, trees, benches, forges and more), as textured meshes", creator)
    ledger[PROPS_NAME]["props"] = [
        {k: prop[k] for k in ("name", "triangles", "min", "max", "offset", "maps")} for prop in props_summary
    ]
    create(ledger, ENV_NAME, "Model", OUT / "plaza.fbx", "model/fbx",
           "Nail: the plaza outside the workshops (ground, stalls, gate and cliffs), as textured meshes", creator)
    ledger[ENV_NAME].update(meshes=env_summary["meshes"], atlas=atlas)
    save(ledger)
    write(ledger)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    up = sub.add_parser("upload")
    who = up.add_mutually_exclusive_group(required=True)
    who.add_argument("--user-id", type=int)
    who.add_argument("--group-id", type=int)
    sub.add_parser("write")
    args = parser.parse_args()
    if args.command == "upload":
        creator = {"userId": str(args.user_id)} if args.user_id else {"groupId": str(args.group_id)}
        upload(creator)
    else:
        write(json.loads(LEDGER.read_text()))


if __name__ == "__main__":
    sys.exit(main())
