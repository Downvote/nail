#!/usr/bin/env python3
"""Writes the materials of tools/catalogue.py into Shared.Config.

    python3 tools/write_config.py          # rewrite MATERIAL_SPECS in place
    python3 tools/write_config.py --check  # print the ladder, change nothing

The materials already in Config keep their "1 in X". Each new one gets a
round number inside its tier, spread evenly (in log) across the tier in
the catalogue's order, never on a number already taken, and the whole list
is written back commonest first. Materials carry no abilities (request
"Remove abilities from the game"). Running it again changes nothing.
"""

from __future__ import annotations

import math
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
CONFIG = ROOT / "src" / "shared" / "Config.luau"
sys.path.insert(0, str(HERE))

from catalogue import NEW, TIERS  # noqa: E402
from removed import REMOVED  # noqa: E402

START = "local MATERIAL_SPECS: { MaterialSpec } = {\n"
END = "\n}\n\n-------"

TIER_NAMES = {"C": "Common", "U": "Uncommon", "R": "Rare", "E": "Epic", "L": "Legendary", "M": "Mythic"}

def luau_number(x: float) -> str:
    return str(int(x)) if float(x).is_integer() else f"{x:g}"


def nice_candidates(v: float, lo: float, hi: float):
    """Whole numbers near v inside [lo, hi), the roundest first: two
    significant figures, then three, then any."""
    out = set()
    for sig in (2, 3, 9):
        step = max(1, 10 ** (math.floor(math.log10(v)) - sig + 1))
        base = round(v / step)
        for d in range(0, 40):
            for k in (base + d, base - d):
                c = int(k * step)
                if lo <= c < hi and c >= 2:
                    out.add((sig, abs(math.log(c / v)), c))
    return [c for _, _, c in sorted(out)]


def parse_specs(text: str) -> list[tuple[str, float, str]]:
    """(id, chance, the m(...) call's text) for each material in Config."""
    a = text.index(START) + len(START)
    b = text.index(END, a)
    block = text[a:b]
    out, i = [], 0
    while True:
        i = block.find("\tm(", i)
        if i < 0:
            break
        depth, j, quoted = 0, i + 2, False
        while True:  # to the bracket that closes this call
            ch = block[j]
            if quoted:
                if ch == "\\":
                    j += 1
                elif ch == '"':
                    quoted = False
            elif ch == '"':
                quoted = True
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    break
            j += 1
        call = block[i : j + 1]
        args = re.match(r'\tm\(\s*"(\w+)",\s*"[^"]*",\s*([\d_.e]+),', call)
        assert args, call[:80]
        out.append((args.group(1), float(args.group(2).replace("_", "")), call))
        i = j + 1
    return out


def luau_string(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def new_call(item, chance: float, t: float) -> str:
    extra = []
    if item.accent:
        extra.append(f"\t\t\taccent = {luau_string(item.accent)},")
    lines = [
        "\tm(",
        f"\t\t{luau_string(item.id)},",
        f"\t\t{luau_string(item.name)},",
        f"\t\t{luau_number(chance)},",
        f"\t\t{luau_string(item.family)},",
        f"\t\t{luau_string(item.color)},",
        f"\t\t{luau_string(item.impact)},",
        f"\t\t{luau_string(item.roblox)},",
        f"\t\t{luau_string(item.description)}" + ("," if extra else ""),
    ]
    if extra:
        lines += ["\t\t{"] + extra + ["\t\t}"]
    lines.append("\t)")
    return "\n".join(lines)


def main() -> None:
    text = CONFIG.read_text()
    specs = parse_specs(text)
    have = {sid for sid, _, _ in specs}
    new_ids = {x.id for x in NEW}
    # the original fifty, and any new ones written before (they are redone)
    old = [(sid, ch, call) for sid, ch, call in specs if sid not in new_ids]
    # (a removed material's number stays taken: tools/removed.py)
    taken = {ch for _, ch, _ in old} | set(REMOVED.values())
    placed = []
    for tier, (lo, hi) in TIERS.items():
        items = [x for x in NEW if x.tier == tier]
        prev = lo
        for i, item in enumerate(items):
            t = (i + 0.5) / len(items)
            target = lo * (hi / lo) ** t
            pick = next((c for c in nice_candidates(target, lo, hi) if c not in taken and c > prev), None)
            if pick is None:  # nothing round left: the next free integer
                pick = next(c for c in range(int(prev) + 1, int(hi)) if c not in taken)
            taken.add(pick)
            prev = pick
            placed.append((item.id, float(pick), new_call(item, pick, i / max(1, len(items) - 1))))
    every = sorted((e for e in old + placed if e[0] not in REMOVED), key=lambda e: e[1])
    if "--check" in sys.argv:
        for sid, ch, _ in every:
            print(f"{ch:>12,.0f}  {sid}{'' if sid in have and sid not in new_ids else '  (new)'}")
        print(len(every), "materials")
        return
    out, tier_at = [], None
    bounds = [("Common", 10), ("Uncommon", 100), ("Rare", 1000), ("Epic", 10000), ("Legendary", 100000),
              ("Mythic", 1000000), ("Cosmic", 10000000), ("Transcendent", math.inf)]
    for sid, ch, call in every:
        name = next(n for n, below in bounds if ch < below)
        if name != tier_at:
            out.append(f"\t-- {name}")
            tier_at = name
        out.append(call + ",")
    a = text.index(START) + len(START)
    b = text.index(END, a)
    CONFIG.write_text(text[:a] + "\n".join(out) + text[b:])
    print(f"wrote {len(every)} materials to {CONFIG.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
