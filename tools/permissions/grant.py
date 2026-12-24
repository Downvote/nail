#!/usr/bin/env python3
"""Let the live game use the group's own pictures.

    python3 tools/permissions/grant.py                         # only counts them
    ROBLOX_API_KEY=... python3 tools/permissions/grant.py --go # grants them

A picture uploaded with a new group as its creator is Restricted from the
start (the group's Asset Privacy setting), and a Restricted picture shows
only in an experience that was given permission, even one the same group
owns: https://create.roblox.com/docs/projects/assets/privacy . It still
shows in Studio to whoever may use it, so the game looks right there and
has blank pictures live.

This gives one experience "Use" on every group-owned picture that src and
assets name, 50 at a time. ROBLOX CAN'T TAKE A GRANT BACK. It lets only
this experience use them; it opens them to nobody else. The key needs the
`asset-permissions:write` scope.

The first picture goes alone. If Roblox says it is already open to
everyone, a missing permission isn't why the pictures are blank, and the
rest are not sent. Any other refusal stops it too. What was granted is
kept in granted.json, so a later run (after new uploads) sends only the
new ones.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys
import time
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
GRANTED = HERE / "granted.json"
GROUP = "129934499"
UNIVERSE = "10790527616"
URL = "https://apis.roblox.com/asset-permissions-api/v1/assets/permissions"
BATCH = 50  # Roblox's most per request
PAUSE = 0.8  # seconds between requests; Roblox allows 100 a minute
OPEN = "PublicAssetCannotBeGrantedTo"
PICTURES = (".png", ".jpg", ".jpeg")


@dataclass
class Result:
    granted: int
    stopped: str | None


def entries(ledger: object) -> Iterable[dict]:
    """Every upload record in a ledger, however deep it is kept."""
    if isinstance(ledger, dict):
        if ledger.get("assetId") and isinstance(ledger.get("creator"), dict):
            yield ledger
        for value in ledger.values():
            yield from entries(value)
    elif isinstance(ledger, list):
        for value in ledger:
            yield from entries(value)


def wanted(ledgers: Iterable[object], used: set[str], group: str) -> list[str]:
    """The pictures `group` owns that the game names, each once."""
    out = set()
    for ledger in ledgers:
        for entry in entries(ledger):
            picture = str(entry.get("file", "")).lower().endswith(PICTURES)
            asset = str(entry["assetId"])
            if picture and asset in used and str(entry["creator"].get("groupId")) == group:
                out.add(asset)
    return sorted(out)


def run(ids: list[str], done: set[str], send: Callable[[list[str]], dict],
        save: Callable[[set[str]], None]) -> Result:
    left = [i for i in ids if i not in done]
    done = set(done)
    granted = 0
    batches = [left[:1]] + [left[i:i + BATCH] for i in range(1, len(left), BATCH)]
    for batch in batches:
        if not batch:
            continue
        reply = send(batch)
        good = {str(i) for i in reply.get("successAssetIds") or []} & set(batch)
        if good:
            done |= good
            granted += len(good)
            save(done)
        errors = reply.get("errors") or []
        if any(e.get("code") == OPEN for e in errors):
            return Result(granted, "a picture is already open to everyone, so a missing "
                                   "permission isn't why it is blank")
        if errors:
            first = errors[0]
            return Result(granted, f"Roblox refused {first.get('assetId')}: {first.get('code')} "
                                   f"({len(errors)} in this batch)")
        if len(good) < len(batch):
            return Result(granted, f"Roblox's answer left out {len(batch) - len(good)} pictures")
    return Result(granted, None)


def used_ids() -> set[str]:
    files = subprocess.run(["git", "ls-files", "src", "assets"], cwd=ROOT, check=True,
                           capture_output=True, text=True).stdout.split("\n")
    out: set[str] = set()
    for name in files:
        if name.endswith((".luau", ".json")):
            out.update(re.findall(r"rbxassetid://(\d+)", (ROOT / name).read_text()))
    return out


def ledgers() -> list[object]:
    return [json.loads(p.read_text()) for p in sorted((ROOT / "tools").glob("*/*uploaded.json"))]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--go", action="store_true", help="grant them (can't be undone)")
    ap.add_argument("--first", type=int, help="only this many pictures")
    ap.add_argument("--group-id", default=GROUP)
    ap.add_argument("--universe-id", default=UNIVERSE)
    args = ap.parse_args()

    ids = wanted(ledgers(), used_ids(), args.group_id)
    kept: dict[str, list[str]] = json.loads(GRANTED.read_text()) if GRANTED.exists() else {}
    done = set(kept.get(args.universe_id, []))
    left = [i for i in ids if i not in done]
    if args.first is not None:
        left = left[:args.first]
    print(f"{len(ids)} group pictures in the game, {len(done & set(ids))} granted, {len(left)} to send")
    if not args.go or not left:
        return

    key = os.environ.get("ROBLOX_API_KEY")
    if not key:
        raise SystemExit("set ROBLOX_API_KEY")
    spec = importlib.util.spec_from_file_location("textures_upload", ROOT / "tools" / "textures" / "upload.py")
    assert spec and spec.loader
    textures = importlib.util.module_from_spec(spec)
    sys.modules["textures_upload"] = textures
    spec.loader.exec_module(textures)

    def send(batch: list[str]) -> dict:
        body = {
            "subjectType": "Universe",
            "subjectId": args.universe_id,
            "action": "Use",
            "requests": [{"assetId": int(i)} for i in batch],
        }
        reply = textures.request("PATCH", URL, key, json.dumps(body).encode(), "application/json")
        time.sleep(PAUSE)
        return reply

    def save(now: set[str]) -> None:
        kept[args.universe_id] = sorted(now)
        GRANTED.write_text(json.dumps(kept, indent=0) + "\n")

    out = run(left, done, send, save)
    print(f"granted {out.granted}")
    if out.stopped:
        raise SystemExit(f"stopped: {out.stopped}")


if __name__ == "__main__":
    main()
