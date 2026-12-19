#!/usr/bin/env python3
"""Upload the menus' own sounds (assets/sounds/*.wav) to Roblox as Audio.

Retired: the menus now play Creator Store sounds (Client.Sounds), and
nothing reads src/shared/SoundIds.luau any more. Kept for the record.

Each .wav that tools/sounds/synth.py writes is uploaded with the Open Cloud
Assets API, and src/shared/SoundIds.luau is rewritten to map each sound's
name (the file's name without .wav) to its rbxassetid:// id; Client.Sounds
plays them. Uploads are remembered in tools/sounds/uploaded.json with a hash
of the file, so a second run only uploads new or changed sounds.

Usage:
    ROBLOX_API_KEY=... python3 tools/sounds/upload.py --user-id 123456
    python3 tools/sounds/upload.py --write-only   # rewrite SoundIds.luau

Audio uploads count against the account's monthly audio upload allowance.
The request and retry code is tools/textures/upload.py's.
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOUNDS = ROOT / "assets" / "sounds"
LEDGER = Path(__file__).resolve().parent / "uploaded.json"
IDS = ROOT / "src" / "shared" / "SoundIds.luau"

_spec = importlib.util.spec_from_file_location(
    "texture_upload", ROOT / "tools" / "textures" / "upload.py"
)
assert _spec and _spec.loader
tex = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tex)


def upload(key: str, creator: dict, name: str, data: bytes) -> str:
    meta = {
        "assetType": "Audio",
        "displayName": f"Nail {name}",
        "description": f"Nail menu sound: {name}",
        "creationContext": {"creator": creator},
    }
    body, ctype = tex.multipart([
        ("request", "", json.dumps(meta).encode(), None),
        ("fileContent", f"{name}.wav", data, "audio/wav"),
    ])
    op = tex.request("POST", f"{tex.API}/assets", key, body, ctype)
    path = op.get("path")
    if not path:
        raise SystemExit(f"unexpected reply for {name}: {op}")
    delay = 1.0
    for _ in range(40):
        if op.get("done"):
            break
        time.sleep(delay)
        delay = min(delay * 1.5, 8)
        op = tex.request("GET", f"{tex.API}/{path}", key)
    if not op.get("done"):
        raise SystemExit(f"{name}: upload still processing; run again later")
    if "error" in op:
        raise SystemExit(f"{name}: upload failed: {op['error']}")
    asset = op.get("response", {})
    state = asset.get("moderationResult", {}).get("moderationState", "?")
    if state not in ("Approved", "MODERATION_STATE_APPROVED", "?"):
        print(f"  {name}: moderation {state}", file=sys.stderr)
    return str(asset["assetId"])


def write_ids(ledger: dict) -> None:
    lines = [
        "--!strict",
        "-- Uploaded menu sounds (written by tools/sounds/upload.py; edit through",
        "-- it). A sound missing here is skipped: Client.Sounds falls back.",
        "local SoundIds: { [string]: string } = {",
    ]
    for name in sorted(ledger):
        lines.append(f'\t{name} = "rbxassetid://{ledger[name]["assetId"]}",')
    lines += ["}", "", "return SoundIds", ""]
    IDS.write_text("\n".join(lines))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    who = parser.add_mutually_exclusive_group()
    who.add_argument("--user-id")
    who.add_argument("--group-id")
    parser.add_argument("--write-only", action="store_true")
    args = parser.parse_args()

    ledger = json.loads(LEDGER.read_text()) if LEDGER.exists() else {}
    if not args.write_only:
        key = os.environ.get("ROBLOX_API_KEY")
        if not key:
            raise SystemExit("set ROBLOX_API_KEY")
        if args.user_id:
            creator = {"userId": args.user_id}
        elif args.group_id:
            creator = {"groupId": args.group_id}
        else:
            raise SystemExit("give --user-id or --group-id")
        for wav in sorted(SOUNDS.glob("*.wav")):
            name = wav.stem
            data = wav.read_bytes()
            digest = hashlib.sha256(data).hexdigest()
            if ledger.get(name, {}).get("sha256") == digest:
                continue
            print(f"  uploading {name} ...", end="", flush=True)
            asset_id = upload(key, creator, name, data)
            print(f" {asset_id}")
            ledger[name] = {"assetId": asset_id, "sha256": digest}
            LEDGER.write_text(json.dumps(ledger, indent=2) + "\n")
    write_ids(ledger)
    print(f"wrote {IDS.relative_to(ROOT)} ({len(ledger)} ids)")


if __name__ == "__main__":
    main()
