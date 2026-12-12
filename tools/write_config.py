#!/usr/bin/env python3
"""Writes the materials of tools/catalogue.py into Shared.Config.

    python3 tools/write_config.py          # rewrite MATERIAL_SPECS in place
    python3 tools/write_config.py --check  # print the ladder, change nothing

The materials already in Config keep their "1 in X". Each new one gets a
round number inside its tier, spread evenly (in log) across the tier in
the catalogue's order, never on a number already taken, and the whole list
is written back commonest first. Epic hammers and rarer get a special
effect suited to their family, stronger the rarer they are; mythic ones
get two, under a name of their own. Running it again changes nothing.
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

START = "local MATERIAL_SPECS: { MaterialSpec } = {\n"
END = "\n}\n\n-------"

TIER_NAMES = {"C": "Common", "U": "Uncommon", "R": "Rare", "E": "Epic", "L": "Legendary", "M": "Mythic"}

# Mythic hammers carry two effects under one name.
MYTHIC_NAMES = {
    "dreamcrystal": "Lucid Dream", "chaoscrystal": "Wild Magic", "timecrystal": "Borrowed Time",
    "astralsigil": "Star Map", "voidwood": "Hollow Bark", "voidstone": "Event Horizon",
    "cosmicalloy": "Starforged", "stardust": "Glitterfall", "cometcrystal": "Tailwind",
    "nebulacrystal": "Stellar Nursery", "nebulaore": "Gas Giant", "galaxycrystal": "Spiral Arm",
    "aurorastone": "Northern Lights", "eclipsestone": "Totality", "constellation": "Join the Dots",
    "planetarycore": "Core Pressure", "blackhole": "Singularity", "antimatter": "Annihilation",
    "supernova": "Last Light", "aetherium": "Weightless", "realityshard": "Fractured Fate",
    "origincrystal": "First Light", "genesis": "Creation", "solarite": "Solar Flare",
    "astralstone": "Orbit", "abyssalcore": "Abyssal Pull",
}


def luau_number(x: float) -> str:
    return str(int(x)) if float(x).is_integer() else f"{x:g}"


def fx(kind: str, value: float, **extra) -> str:
    body = f'fx("{kind}", {luau_number(round(value, 3))}'
    if extra:
        body += ", { " + ", ".join(f"{k} = {luau_number(round(v, 3))}" for k, v in extra.items()) + " }"
    return body + ")"


def effects(item, t: float) -> list[str]:
    """Epic and up: one effect by family, two for mythic. t: 0..1 through the tier."""
    f, tier = item.family, item.tier
    lerp = lambda a, b: a + (b - a) * t  # noqa: E731
    if tier == "E":
        return [{
            "wood": fx("wideWindow", lerp(0.087, 0.13)),
            "stone": fx("ironWill", lerp(0.25, 0.4)),
            "metal": fx("coins", lerp(0.4, 0.6)),
            "gem": fx("luckyPerfect", lerp(0.08, 0.12)),
            "elemental": fx("doubleTap", 1, every=round(lerp(10, 7))),
            "organic": fx("wideWindow", lerp(0.08, 0.13)),
            "cosmic": fx("luckyPerfect", lerp(0.08, 0.12)),
        }[f]]
    if tier == "L":
        return [{
            "wood": fx("revive", 1, keep=lerp(0, 0.3)),
            "stone": fx("ironWill", lerp(0.4, 0.55)),
            "metal": fx("coins", lerp(0.8, 1.2)),
            "gem": fx("luckyPerfect", lerp(0.14, 0.2)),
            "elemental": fx("frenzy", lerp(1.4, 1.6), every=30, duration=8, luck=2),
            "organic": fx("wideWindow", lerp(0.16, 0.22)),
            "cosmic": fx("frenzy", lerp(1.4, 1.7), every=30, duration=8, luck=lerp(2, 2.5)),
        }[f]]
    if tier == "M":
        return {
            "wood": [fx("revive", 1, keep=lerp(0.4, 0.6)), fx("wideWindow", lerp(0.13, 0.174))],
            "stone": [fx("ironWill", lerp(0.5, 0.65)), fx("wideWindow", lerp(0.1, 0.145))],
            "metal": [fx("coins", lerp(1.4, 1.8)), fx("doubleTap", 1, every=round(lerp(7, 5)))],
            "gem": [fx("luckyPerfect", lerp(0.25, 0.35)), fx("wideWindow", lerp(0.2, 0.28))],
            "elemental": [fx("frenzy", lerp(1.8, 2.1), every=25, duration=10, luck=3),
                          fx("doubleTap", 1, every=round(lerp(7, 5)))],
            "organic": [fx("wideWindow", lerp(0.25, 0.32)), fx("revive", 1, keep=0.5)],
            "cosmic": [fx("frenzy", lerp(1.8, 2.2), every=25, duration=10, luck=lerp(2.5, 3.5)),
                       fx("luckyPerfect", lerp(0.2, 0.3))],
        }[f]
    return []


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
    eff = effects(item, t)
    if eff:
        if len(eff) == 1:
            extra.append(f"\t\t\teffects = {{ {eff[0]} }},")
        else:
            extra.append("\t\t\teffects = {")
            extra += [f"\t\t\t\t{e}," for e in eff]
            extra.append("\t\t\t},")
    if item.id in MYTHIC_NAMES:
        extra.append(f"\t\t\teffectName = {luau_string(MYTHIC_NAMES[item.id])},")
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
    taken = {ch for _, ch, _ in old}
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
    every = sorted(old + placed, key=lambda e: e[1])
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
