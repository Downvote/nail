#!/usr/bin/env python3
"""Picks the base slab each of the 245 materials past 1 in 100 trillion
(tools/add_materials6.py, new6.json) is recoloured from, and writes them
into derived.json for derive_looks.py.

    python3 tools/slabs/pick_bases6.py           # picks and writes derived.json
    python3 tools/slabs/pick_bases6.py --check   # only prints the pool and picks
    python3 tools/slabs/pick_bases6.py --override  # only applies OVERRIDE to derived.json

Request: "Make more materials to 1 in 1 quadrillion with recolors". The
same calm, screened pool as the 700 before them (pick_bases5.py: ALLOW,
COOL_ONLY, RISKY), the same nearest-colour pick with an even share per
base. *Call*: the pick is only a first cut; every result is screened by
eye (screen5.py) before anything is uploaded.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import pick_bases5 as p5  # noqa: E402
from add_materials3 import existing  # noqa: E402

PLAN = HERE / "new6.json"

# *Call*, after screening every first pick by eye (screen5.py --plan=new6.json):
# these read as soft folds or blobs in wine, pink, umber or amber, so each
# moves to a plain or hard-edged base in its family (colour unchanged).
OVERRIDE = {
    "bindingleather": "thronevelvet",  # converging folds in umber
    "neverwornleather": "peacockregalia",  # converging folds in walnut
    "omegafeather": "hushowlplume",  # converging folds in charcoal
    "closingcurtainwool": "thronevelvet",  # wine on a soft round blob
    "ribbonmarkersilk": "gossamer",  # crimson on a soft round blob
    "bookclothvelvet": "peacockregalia",  # wine on a soft swirl
    "campfirehickory": "songwood",  # salmon-pink streaks
    "sunsetsandstone": "hushstone",  # ochre blobs
    "spotlightnebula": "superclustershard",  # orchid on a big soft blob
    "finalchaptermoon": "laststarstanding",  # pinkish pearl on a swirl
    "candlelight": "onewind",  # amber drapes
    "afterwordamethyst": "amethyst",  # plum on soft folds
    "redskydwarf": "superclustershard",  # scarlet blob
}


def main() -> None:
    if "--override" in sys.argv:
        derived = json.loads(p5.DERIVED.read_text())
        assert all(k in derived for k in OVERRIDE), [k for k in OVERRIDE if k not in derived]
        derived.update(OVERRIDE)
        p5.DERIVED.write_text(json.dumps(derived, indent=1) + "\n")
        print(f"{len(OVERRIDE)} overrides into derived.json")
        return
    have, _, _ = existing()
    plan = json.loads(PLAN.read_text())
    pools = p5.pool(have)
    used: dict[str, int] = {}
    picks: dict[str, str] = {}
    for r in plan:
        rows = pools[r["family"]]
        uses = -(-sum(1 for p in plan if p["family"] == r["family"]) // len(rows)) + 1
        free = [
            b for b in rows
            if used.get(b[0], 0) < uses and not (b[0] in p5.COOL_ONLY and p5.pinkish(r["color"]))
        ]
        base = min(free, key=lambda b: (p5.dist(b[2], r["color"]), b[0]))[0]
        used[base] = used.get(base, 0) + 1
        picks[r["id"]] = OVERRIDE.get(r["id"], base)
    for fam, rows in sorted(pools.items()):
        print(f"{fam:10s} pool {len(rows):3d}, used {sum(1 for b in rows if used.get(b[0]))}")
    if "--check" in sys.argv:
        return
    derived = json.loads(p5.DERIVED.read_text())
    clash = [k for k in picks if k in derived]
    assert not clash, clash
    derived.update(picks)
    p5.DERIVED.write_text(json.dumps(derived, indent=1) + "\n")
    print(f"{len(picks)} picks into derived.json ({len(set(picks.values()))} bases)")


if __name__ == "__main__":
    main()
