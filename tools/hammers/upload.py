#!/usr/bin/env python3
"""Upload the painted hammers to Roblox, and write what the game needs to
draw them.

    python3 tools/hammers/hammers.py --jobs 4      # out/hammers<k>.fbx + .json, assets/maps/hammers
    ROBLOX_API_KEY=... python3 tools/hammers/upload.py upload --user-id 123
    python3 tools/hammers/upload.py write          # only rewrite the outputs

`upload` sends each atlas's maps as Images (Metalness only if any of it is
metal, Emissive only if something on it glows) and each FBX as a Model
(about fifty hammers each, "Nail Hammers <k>"): every hammer as two
MeshParts, Hammer_<id>_Head and Hammer_<id>_Handle, laid out side by side. Uploads are remembered in tools/hammers/uploaded.json
with a hash of the file and its creator, so running it again only sends
what changed.

Hammers Meshy made, or made from Meshy's (tools/hammers/meshy_import.py,
meshy_derive.py: out/meshy.json and out/meshy<k>.fbx, each hammer with a
texture set of its own), take the place of the painted ones of the same id;
once there is one for every hammer, the painted ones are left out
altogether. `upload --meshy-only` sends just those.

`write` (and `upload`, when done) writes:
  assets/hammers/Hammers<n>.model.json  a SurfaceAppearance per atlas,
      which Rojo builds into ReplicatedStorage.HammerLooks
  src/shared/HammerMesh.luau  the models' ids, each mesh's model and
      exported bounds, and each hammer's meshes, atlas and head measurements
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MAPS = ROOT / "assets" / "maps" / "hammers"
LOOKS = ROOT / "assets" / "hammers"
LEDGER = HERE / "uploaded.json"
MODULE = ROOT / "src" / "shared" / "HammerMesh.luau"
OUT = HERE / "out"
MANIFEST = OUT / "hammers.json"
MESHY = OUT / "meshy.json"

_spec = importlib.util.spec_from_file_location("slab_upload", HERE.parent / "slabs" / "upload.py")
assert _spec and _spec.loader
_slabs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_slabs)
_slabs.LEDGER = LEDGER  # its create() writes the ledger it is given here
create, png_max, vector, PROPERTY = _slabs.create, _slabs.png_max, _slabs.vector, _slabs.PROPERTY


def load_manifest() -> dict:
    """hammers.py's hammers, with Meshy's (meshy_import.py) in place of the
    painted ones of the same id. The painted meshes Meshy's replace are left
    out of `parts`, so the game never loads them."""
    manifest = json.loads(MANIFEST.read_text())
    if not MESHY.exists():
        return manifest
    meshy = json.loads(MESHY.read_text())
    ids = {h["id"] for h in meshy["hammers"]}
    if all(h["id"] in ids for h in manifest["hammers"]):
        return meshy  # every hammer is Meshy's (or made from one): none painted
    drop ={h[k] for h in manifest["hammers"] if h["id"] in ids for k in ("head", "handle")}
    a0, m0 = len(manifest["atlases"]), len(manifest["models"])
    return {
        "atlases": manifest["atlases"] + meshy["atlases"],
        "models": manifest["models"] + meshy["models"],
        "parts": [p for p in manifest["parts"] if p["name"] not in drop]
        + [{**p, "model": p["model"] + m0} for p in meshy["parts"]],
        "hammers": [h for h in manifest["hammers"] if h["id"] not in ids]
        + [{**h, "atlas": h["atlas"] + a0, "model": h["model"] + m0} for h in meshy["hammers"]],
    }


def with_derived(hammers: list[dict]) -> list[dict]:
    """The hammers, and one for each material past 1 in 400 million
    (tools/slabs/derived.json): no Meshy hammer was made for those, so each
    wears its base material's meshes and atlas (the game draws every hammer
    as the basic hammer anyway, Config.BASIC_HAMMER; this keeps them whole
    if that is turned off). The materials past 1 in 3 billion that got
    their own Meshy slab (no base slab) name the material whose hammer
    they wear in tools/slabs/hammer_base.json (tools/add_materials4.py:
    the nearest in colour of their family)."""
    bases: dict[str, str] = {}
    for name in ("derived.json", "hammer_base.json"):
        path = HERE.parent / "slabs" / name
        if path.exists():
            bases.update(json.loads(path.read_text()))
    by_id = {h["id"]: h for h in hammers}

    # a base can itself be a recolour or a hammer_base material (the 700
    # past 1 in 100 billion recolour those too): follow the chain back to a
    # material with a Meshy hammer
    def root(new: str) -> str | None:
        seen = {new}
        base = bases.get(new)
        while base is not None and base not in by_id:
            if base in seen:
                return None
            seen.add(base)
            base = bases.get(base)
        return base

    extra = []
    for new in bases:
        base = None if new in by_id else root(new)
        if base is not None:
            extra.append({**by_id[base], "id": new})
    return sorted(hammers + extra, key=lambda h: h["id"])


def is_meshy(name: str) -> bool:
    return name.startswith("MeshyHammer_") or name.startswith("Nail Meshy Hammers")


def wanted(manifest: dict) -> list[dict]:
    out = []
    for atlas in manifest["atlases"]:
        maps = [m for m in ("Color", "Normal", "Roughness") if m in atlas["maps"]]
        if "Metalness" in atlas["maps"] and png_max(MAPS / atlas["maps"]["Metalness"]) > 2:
            maps.append("Metalness")
        if "Emissive" in atlas["maps"] and atlas["strength"] > 0:
            maps.append("Emissive")
        out.append({**atlas, "upload": maps})
    return out


def asset(ledger: dict, name: str) -> str:
    return f"rbxassetid://{int(ledger[name]['assetId'])}"


def write_looks(ledger: dict, plan: list[dict]) -> int:
    LOOKS.mkdir(parents=True, exist_ok=True)
    keep = set()
    for atlas in plan:
        stem = atlas["name"]
        if not all(f"{stem}_{m}" in ledger for m in atlas["upload"]):
            continue
        props: dict = {PROPERTY[m]: asset(ledger, f"{stem}_{m}") for m in atlas["upload"]}
        if "Emissive" in atlas["upload"]:
            props["EmissiveStrength"] = round(float(atlas["strength"]), 3)
            props["EmissiveTint"] = [round(float(c), 4) for c in atlas["tint"]]
        out = LOOKS / f"{stem}.model.json"
        out.write_text(json.dumps({"className": "SurfaceAppearance", "properties": props}, indent=2) + "\n")
        keep.add(out.name)
    for stale in LOOKS.glob("*.model.json"):
        if stale.name not in keep:
            stale.unlink()
    return len(keep)


def num(x: float) -> str:
    return f"{x:.6g}"


def write_module(ledger: dict, manifest: dict, plan: list[dict]) -> None:
    # 0 for any model not uploaded yet: its hammers stay part-built
    ids = [int(ledger[m["name"]]["assetId"]) if m["name"] in ledger else 0 for m in manifest["models"]]
    colour = {a["name"]: asset(ledger, f"{a['name']}_Color") for a in plan if f"{a['name']}_Color" in ledger}
    lines = [
        "--!strict",
        "-- Generated by tools/hammers/upload.py. Do not edit by hand.",
        "-- Every hammer's meshes (Meshy's, tools/hammers/meshy_import.py, or made",
        "-- from them, meshy_derive.py; painted ones, hammers.py, for any without),",
        "-- uploaded as a few Models (`assetIds`, 0 if not uploaded): each hammer's head and",
        "-- handle are MeshParts named as below in Model `model`, exported side by",
        "-- side, each hammer at its `origin` (the middle of its head) in its",
        "-- model. A hammer's maps are one square of an atlas whose",
        "-- SurfaceAppearance Rojo builds into ReplicatedStorage.HammerLooks, named",
        "-- by `atlas`; `colorMaps` holds each atlas's colour map. Measurements are",
        "-- in hammer space at size 1 (Client.HammerModel): `face` is the striking",
        "-- face's x, `radius` its half width, `body` the block the handle goes",
        "-- through.",
        "",
        "export type Part = { name: string, model: number, triangles: number, min: Vector3, max: Vector3 }",
        "export type Body = { x0: number, x1: number, hy: number, hz: number }",
        "export type Hammer = {",
        "\thead: string,",
        "\thandle: string,",
        "\torigin: Vector3,",
        "\tatlas: string,",
        "\tface: number,",
        "\tradius: number,",
        "\tbody: Body,",
        "}",
        "",
        "return {",
        "\tassetIds = { " + ", ".join(str(i) for i in ids) + " } :: { number },",
        "\tparts = {",
    ]
    for part in manifest["parts"]:
        lines += [
            "\t\t{",
            f'\t\t\tname = "{part["name"]}",',
            f"\t\t\tmodel = {part['model'] + 1},",
            f"\t\t\ttriangles = {part['triangles']},",
            f"\t\t\tmin = {vector(part['min'])},",
            f"\t\t\tmax = {vector(part['max'])},",
            "\t\t},",
        ]
    lines += ["\t} :: { Part },", "\thammers = {"]
    atlas_names = [a["name"] for a in manifest["atlases"]]
    for h in with_derived(manifest["hammers"]):
        x0, x1, hy, hz = h["body"]
        lines += [
            f"\t\t{h['id']} = {{",
            f'\t\t\thead = "{h["head"]}",',
            f'\t\t\thandle = "{h["handle"]}",',
            f"\t\t\torigin = {vector(h['origin'])},",
            f'\t\t\tatlas = "{atlas_names[h["atlas"]]}",',
            f"\t\t\tface = {num(h['face'])},",
            f"\t\t\tradius = {num(h['radius'])},",
            f"\t\t\tbody = {{ x0 = {num(x0)}, x1 = {num(x1)}, hy = {num(hy)}, hz = {num(hz)} }},",
            "\t\t},",
        ]
    lines += ["\t} :: { [string]: Hammer },", "\tcolorMaps = {"]
    for name, url in colour.items():
        lines.append(f'\t\t{name} = "{url}",')
    lines += ["\t} :: { [string]: string },", "}", ""]
    MODULE.write_text("\n".join(lines))


def write(ledger: dict, manifest: dict, plan: list[dict]) -> None:
    n = write_looks(ledger, plan)
    write_module(ledger, manifest, plan)
    print(f"wrote {n} SurfaceAppearances to {LOOKS.relative_to(ROOT)} and {MODULE.relative_to(ROOT)}")
    _slabs.write_lookmaps()


def upload(creator: dict, dry: bool, meshy_only: bool = False) -> None:
    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    manifest = load_manifest()
    plan = wanted(manifest)
    key = None if dry else os.environ.get("ROBLOX_API_KEY")
    if not dry and not key:
        raise SystemExit("set ROBLOX_API_KEY")
    jobs = []
    for atlas in plan:
        for m in atlas["upload"]:
            jobs.append((f"{atlas['name']}_{m}", "Image", MAPS / atlas["maps"][m], "image/png",
                         f"Nail: hammer atlas {atlas['name']}, {m.lower()} map"))
    for k, m in enumerate(manifest["models"]):
        jobs.append((m["name"], "Model", OUT / m["file"], "model/fbx",
                     f"Nail: hammers, head and handle (part {k + 1} of {len(manifest['models'])})"))
    if meshy_only:
        jobs = [j for j in jobs if is_meshy(j[0])]

    def one(job: tuple) -> bool:
        name, kind, path, ctype, description = job
        return create(ledger, key, name, kind, path, ctype, description, creator, dry)

    # a few at once, as the slabs do (create() holds the ledger's lock)
    with ThreadPoolExecutor(1 if dry else _slabs.JOBS) as pool:
        sent = sum(pool.map(one, jobs))
    if dry:
        print(f"{sent} to upload")
        return
    write(ledger, manifest, plan)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    up = sub.add_parser("upload")
    who = up.add_mutually_exclusive_group(required=True)
    who.add_argument("--user-id", type=int)
    who.add_argument("--group-id", type=int)
    up.add_argument("--dry-run", action="store_true")
    up.add_argument("--meshy-only", action="store_true", help="send only the hammers Meshy made")
    sub.add_parser("write")
    args = ap.parse_args()
    if args.cmd == "write":
        ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
        manifest = load_manifest()
        write(ledger, manifest, wanted(manifest))
        return
    creator = {"userId": str(args.user_id)} if args.user_id else {"groupId": str(args.group_id)}
    upload(creator, args.dry_run, args.meshy_only)


if __name__ == "__main__":
    main()
