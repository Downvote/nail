#!/usr/bin/env python3
"""Upload the plaza to Roblox.

    python3 tools/plaza/plaza_skin.py      # the atlas (only if the sheets' cut changed)
    python3 tools/plaza/kit_props.py       # the props: props.fbx, props.json
    python3 tools/plaza/build.py           # the plaza: plaza.fbx, plaza.json, PlazaData
    ROBLOX_API_KEY=... python3 tools/plaza/upload.py upload --user-id 123
    ROBLOX_API_KEY=... python3 tools/plaza/upload.py upload --group-id 456
    python3 tools/plaza/upload.py write    # only rewrite the generated module

`upload` creates, with the Open Cloud Assets API:

  the props' atlas (tools/plaza/atlas.png) and the environment's
      (tools/plaza/atlas_env.png) as Images;
  the water's three textures (tools/plaza/water_*.png, from water.py) as
      Images;
  the props (tools/plaza/out/props.fbx) as a Model of MeshParts, one per
      prop, named Prop_<id>;
  the plaza's ground, walls, stalls, gate, cliffs and mountains
      (tools/plaza/out/plaza.fbx) as a Model of MeshParts.

The props wear the props' atlas, the environment its own. Then it writes
src/shared/PlazaAsset.luau: both models' ids, the atlases, the water's
textures, and every mesh's name and bounds as exported (a prop's also its
offset from its foot), by which the game sizes and places the parts
(Server.Systems.PlazaAsset).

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
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
LEDGER = HERE / "uploaded.json"
OUT = HERE / "out"
MODULE = ROOT / "src" / "shared" / "PlazaAsset.luau"
ATLAS = HERE / "atlas.png"
ATLAS_NAME = "Nail Plaza Atlas"
ENV_ATLAS = HERE / "atlas_env.png"
ENV_ATLAS_NAME = "Nail Plaza Env Atlas"
# the water's textures: (key in PlazaAsset.water, file, asset name, what)
WATER = [
    ("fall", "water_fall.png", "Nail Plaza Water Fall", "white streaks down a waterfall"),
    ("run", "water_run.png", "Nail Plaza Water Run", "flow lines on running water"),
    ("foam", "water_foam.png", "Nail Plaza Water Foam", "white foam where a waterfall lands"),
]
ENV_NAME = "Nail Plaza"
PROPS_NAME = "Nail Plaza Props"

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


# ------------------------------------------------------------------ writing


def vector(v: list[float]) -> str:
    return "Vector3.new(" + ", ".join(f"{x:.9g}" for x in v) + ")"


def write_module(ledger: dict) -> None:
    env, props = ledger[ENV_NAME], ledger[PROPS_NAME]
    lines = [
        "--!strict",
        "-- Generated by tools/plaza/upload.py. Do not edit by hand.",
        "-- The plaza's look, uploaded as two Models of MeshParts:",
        "--   env:   the ground, walls, stalls, gate, cliffs and mountains",
        "--          (tools/plaza/build.py), a MeshPart per mesh below, named as",
        "--          here, wearing the environment's atlas (envTextureId);",
        "--   props: one MeshPart per prop (tools/plaza/kit_props.py), named",
        "--          Prop_<id>, wearing the props' atlas (textureId); a tree's",
        "--          leaf clumps are MeshParts of their own (`parts`), each",
        "--          swaying in the wind about its `pivot` (in the prop's frame,",
        "--          from its foot), `bend` degrees in a full gust; a prop with",
        "--          a pivot of its own (a bush) sways whole.",
        "-- water: white-on-clear textures the game slides over its water",
        "-- (tools/plaza/water.py): down falls, along runs, on foaming pools.",
        "-- Bounds are in studs as exported: an env mesh's in plaza space; a prop's",
        "-- side by side with the others, its foot (the middle of its base, its",
        "-- front toward +Z) at `offset`. Server.Systems.PlazaAsset sizes and",
        "-- places the parts from them.",
        "",
        "export type Part = { name: string, triangles: number, min: Vector3, max: Vector3 }",
        "export type Sway = { name: string, triangles: number, min: Vector3, max: Vector3, pivot: Vector3, bend: number }",
        "export type Prop = {",
        "\tname: string,",
        "\ttriangles: number,",
        "\tmin: Vector3,",
        "\tmax: Vector3,",
        "\toffset: Vector3,",
        "\tpivot: Vector3?,",
        "\tbend: number?,",
        "\tparts: { Sway }?,",
        "}",
        "",
        "return {",
        f"\tenvAssetId = {int(env['assetId'])},",
        f"\tpropsAssetId = {int(props['assetId'])},",
        f"\ttextureId = \"{asset(ledger, ATLAS_NAME)}\",",
        f"\tenvTextureId = \"{asset(ledger, ENV_ATLAS_NAME)}\",",
        "\twater = {",
        *[f"\t\t{key} = \"{asset(ledger, name)}\"," for key, _, name, _ in WATER],
        "\t},",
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
        ]
        if "pivot" in prop:
            lines += [f"\t\t\tpivot = {vector(prop['pivot'])},", f"\t\t\tbend = {prop['bend']},"]
        if prop.get("parts"):
            lines.append("\t\t\tparts = {")
            for part in prop["parts"]:
                lines.append(
                    f"\t\t\t\t{{ name = \"{part['name']}\", triangles = {part['triangles']}, "
                    f"min = {vector(part['min'])}, max = {vector(part['max'])}, "
                    f"pivot = {vector(part['pivot'])}, bend = {part['bend']} }},"
                )
            lines.append("\t\t\t},")
        lines.append("\t\t},")
    lines += ["\t} :: { [string]: Prop },", "}", ""]
    MODULE.write_text("\n".join(lines))
    print(f"wrote {MODULE.relative_to(ROOT)}")


def write(ledger: dict) -> None:
    write_module(ledger)


# ------------------------------------------------------------------ upload


def upload(creator: dict) -> None:
    env_summary = json.loads((OUT / "plaza.json").read_text())
    props_summary = json.loads((OUT / "props.json").read_text())["props"]
    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    # the old per-prop maps (Meshy's props) are no longer used
    for name in [n for n in ledger if n.startswith("Nail Plaza Prop_")]:
        del ledger[name]
    create(ledger, ATLAS_NAME, "Image", ATLAS, "image/png",
           "Nail: the plaza's texture atlas (stone, roofs, grass, timber, banners)", creator)
    create(ledger, ENV_ATLAS_NAME, "Image", ENV_ATLAS, "image/png",
           "Nail: the plaza environment's texture atlas (cobbles, slabs, wall stone, grass)", creator)
    for _, file, name, what in WATER:
        create(ledger, name, "Image", HERE / file, "image/png", f"Nail: the plaza's water, {what}", creator)
    create(ledger, PROPS_NAME, "Model", OUT / "props.fbx", "model/fbx",
           "Nail: the plaza's props (lamps, trees, benches, forges and more), as textured meshes", creator)
    ledger[PROPS_NAME]["props"] = [
        {k: prop[k] for k in ("name", "triangles", "min", "max", "offset", "pivot", "bend", "parts") if k in prop}
        for prop in props_summary
    ]
    create(ledger, ENV_NAME, "Model", OUT / "plaza.fbx", "model/fbx",
           "Nail: the plaza outside the workshops (ground, stalls, gate and cliffs), as textured meshes", creator)
    ledger[ENV_NAME]["meshes"] = env_summary["meshes"]
    ledger[ENV_NAME].pop("atlas", None)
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
