#!/usr/bin/env python3
"""Upload the painted textures to Roblox and record their ids for the game.

Each image in assets/textures/textures.json is uploaded as an Image asset
with the Open Cloud Assets API, and src/shared/TextureIds.luau is rewritten
to map every uploaded texture's name to its rbxassetid:// id (the game lays
decals from it). It also writes assets/materials/<Name>.model.json, one
MaterialVariant per uploaded surface, which Rojo builds into MaterialService:
only plugins may set a variant's image, so the game can't make them itself.

Uploads are remembered in tools/textures/uploaded.json together with a hash
of the image, so a second run only uploads new or changed images.

Usage:
    ROBLOX_API_KEY=... python3 tools/textures/upload.py --user-id 123456
    ROBLOX_API_KEY=... python3 tools/textures/upload.py --group-id 987654
    python3 tools/textures/upload.py --user-id 123456 --dry-run
    python3 tools/textures/upload.py --user-id 123456 StoneBrick RoofRed
    python3 tools/textures/upload.py --write-only   # rewrite TextureIds.luau
    ROBLOX_API_KEY=... python3 tools/textures/upload.py --status  # moderation

The API key needs the Assets API with read and write access (Creator
Dashboard > Open Cloud > API Keys). For a group, the key's owner needs
permission to create the group's assets. Only the standard library is used.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TEXTURES = ROOT / "assets" / "textures"
MANIFEST = TEXTURES / "textures.json"
LEDGER = Path(__file__).resolve().parent / "uploaded.json"
IDS = ROOT / "src" / "shared" / "TextureIds.luau"
MATERIALS = ROOT / "assets" / "materials"

API = "https://apis.roblox.com/assets/v1"


def request(method: str, url: str, key: str, body: bytes | None = None,
            content_type: str | None = None) -> dict:
    headers = {"x-api-key": key}
    if content_type:
        headers["Content-Type"] = content_type
    delay = 2.0
    for attempt in range(6):
        req = urllib.request.Request(url, data=body, method=method, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                return json.loads(resp.read() or b"{}")
        except urllib.error.HTTPError as err:
            detail = err.read().decode("utf-8", "replace")
            # rate limited or a passing server error: wait and try again
            if err.code in (429, 500, 502, 503, 504) and attempt < 5:
                wait = float(err.headers.get("Retry-After") or delay)
                print(f"  {err.code}, retrying in {wait:.0f}s", file=sys.stderr)
                time.sleep(wait)
                delay = min(delay * 2, 30)
                continue
            raise SystemExit(f"{method} {url} failed: HTTP {err.code}\n{detail}")
        except urllib.error.URLError as err:
            if attempt < 5:
                time.sleep(delay)
                delay = min(delay * 2, 30)
                continue
            raise SystemExit(f"{method} {url} failed: {err.reason}")
    raise SystemExit(f"{method} {url} failed after retries")


def multipart(fields: list[tuple[str, str, bytes, str | None]]) -> tuple[bytes, str]:
    """fields: (name, filename or '', data, content type or None)."""
    boundary = uuid.uuid4().hex
    out = bytearray()
    for name, filename, data, ctype in fields:
        out += f"--{boundary}\r\n".encode()
        disposition = f'form-data; name="{name}"'
        if filename:
            disposition += f'; filename="{filename}"'
        out += f"Content-Disposition: {disposition}\r\n".encode()
        if ctype:
            out += f"Content-Type: {ctype}\r\n".encode()
        out += b"\r\n" + data + b"\r\n"
    out += f"--{boundary}--\r\n".encode()
    return bytes(out), f"multipart/form-data; boundary={boundary}"


def upload(key: str, creator: dict, entry: dict, data: bytes) -> str:
    meta = {
        "assetType": "Image",
        "displayName": f"Nail {entry['name']}",
        "description": f"Nail texture: {entry['name']} ({entry['kind']})",
        "creationContext": {"creator": creator},
    }
    body, ctype = multipart([
        ("request", "", json.dumps(meta).encode(), None),
        ("fileContent", entry["file"], data, "image/png"),
    ])
    op = request("POST", f"{API}/assets", key, body, ctype)
    path = op.get("path")
    if not path:
        raise SystemExit(f"unexpected reply for {entry['name']}: {op}")
    # wait for the operation to finish
    delay = 1.0
    for _ in range(40):
        if op.get("done"):
            break
        time.sleep(delay)
        delay = min(delay * 1.5, 8)
        op = request("GET", f"{API}/{path}", key)
    if not op.get("done"):
        raise SystemExit(f"{entry['name']}: upload still processing; run again later")
    if "error" in op:
        raise SystemExit(f"{entry['name']}: upload failed: {op['error']}")
    asset = op.get("response", {})
    state = asset.get("moderationResult", {}).get("moderationState", "?")
    if state not in ("Approved", "MODERATION_STATE_APPROVED", "?"):
        print(f"  {entry['name']}: moderation {state}", file=sys.stderr)
    return str(asset["assetId"])


def write_ids(ledger: dict, names: list[str]) -> None:
    lines = [
        "--!strict",
        "-- Uploaded texture images (written by tools/textures/upload.py; edit",
        "-- through it). A texture missing here keeps its part's built-in look.",
        "local TextureIds: { [string]: string } = {",
    ]
    for name in names:
        if name in ledger:
            lines.append(f'\t{name} = "rbxassetid://{ledger[name]["assetId"]}",')
    lines += ["}", "", "return TextureIds", ""]
    IDS.write_text("\n".join(lines))


def write_materials(ledger: dict, manifest: list[dict]) -> int:
    """One MaterialVariant per uploaded surface, for Rojo to build into
    MaterialService (scripts may not set a variant's image at runtime)."""
    MATERIALS.mkdir(parents=True, exist_ok=True)
    wanted = set()
    for entry in manifest:
        if entry["kind"] != "surface" or entry["name"] not in ledger:
            continue
        wanted.add(f"{entry['name']}.model.json")
        model = {
            "className": "MaterialVariant",
            "properties": {
                "BaseMaterial": entry["baseMaterial"],
                "ColorMap": f"rbxassetid://{ledger[entry['name']]['assetId']}",
                "StudsPerTile": entry["studsPerTile"],
                "MaterialPattern": entry["pattern"],
            },
        }
        (MATERIALS / f"{entry['name']}.model.json").write_text(
            json.dumps(model, indent=2) + "\n")
    for stale in MATERIALS.glob("*.model.json"):
        if stale.name not in wanted:
            stale.unlink()
    return len(wanted)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    who = ap.add_mutually_exclusive_group()
    who.add_argument("--user-id", help="upload as this Roblox user")
    who.add_argument("--group-id", help="upload as this group (for group-owned games)")
    ap.add_argument("--dry-run", action="store_true", help="list what would be uploaded")
    ap.add_argument("--write-only", action="store_true",
                    help="only rewrite TextureIds.luau from uploaded.json")
    ap.add_argument("--force", action="store_true", help="upload even unchanged images")
    ap.add_argument("--status", action="store_true",
                    help="show the moderation state of every uploaded image")
    ap.add_argument("names", nargs="*", help="only these textures")
    args = ap.parse_args()

    manifest = json.loads(MANIFEST.read_text())
    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    order = [e["name"] for e in manifest]
    unknown = set(args.names) - set(order)
    if unknown:
        raise SystemExit(f"not in the manifest: {', '.join(sorted(unknown))}")

    if args.status:
        key = os.environ.get("ROBLOX_API_KEY", "")
        if not key:
            raise SystemExit("set ROBLOX_API_KEY to an Open Cloud key with Assets read")
        states: dict[str, list[str]] = {}
        for name in order:
            if name in ledger and (not args.names or name in args.names):
                asset = request("GET", f"{API}/assets/{ledger[name]['assetId']}"
                                "?readMask=moderationResult", key)
                state = asset.get("moderationResult", {}).get("moderationState", "?")
                states.setdefault(state, []).append(name)
        for state, names in sorted(states.items()):
            print(f"{state} ({len(names)}): {', '.join(names)}")
        return

    if not args.write_only:
        if not (args.user_id or args.group_id):
            raise SystemExit("give --user-id or --group-id (who will own the images)")
        creator = ({"userId": str(args.user_id)} if args.user_id
                   else {"groupId": str(args.group_id)})
        key = os.environ.get("ROBLOX_API_KEY", "")
        if not key and not args.dry_run:
            raise SystemExit("set ROBLOX_API_KEY to an Open Cloud key with Assets read/write")
        todo = []
        for entry in manifest:
            if args.names and entry["name"] not in args.names:
                continue
            data = (TEXTURES / entry["file"]).read_bytes()
            digest = hashlib.sha256(data).hexdigest()
            done = ledger.get(entry["name"])
            if done and done.get("sha256") == digest and not args.force:
                continue
            todo.append((entry, data, digest))
        print(f"{len(todo)} to upload, {len(manifest) - len(todo)} up to date or skipped")
        for entry, data, digest in todo:
            if args.dry_run:
                print(f"  would upload {entry['name']} ({len(data) // 1024} KB)")
                continue
            print(f"  uploading {entry['name']} ...", end="", flush=True)
            asset_id = upload(key, creator, entry, data)
            print(f" {asset_id}")
            ledger[entry["name"]] = {"assetId": asset_id, "sha256": digest}
            # save as we go so an interrupted run loses nothing
            LEDGER.write_text(json.dumps(ledger, indent=2, sort_keys=True) + "\n")
        if args.dry_run:
            return

    write_ids(ledger, order)
    print(f"wrote {IDS.relative_to(ROOT)} ({sum(n in ledger for n in order)} ids)")
    count = write_materials(ledger, manifest)
    print(f"wrote {count} MaterialVariants to {MATERIALS.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
