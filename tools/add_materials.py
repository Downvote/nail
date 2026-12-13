#!/usr/bin/env python3
"""Writes the materials of tools/catalogue2.py into Shared.Config, and their
particles into Shared.MaterialFx.

    python3 tools/add_materials.py          # rewrite both in place
    python3 tools/add_materials.py --check  # print the new ladder, change nothing

The first 200 materials keep their calls exactly as they are (and their
"1 in X"). Each new one gets a round "1 in X" in its band, spread evenly
(in log) through the band in the catalogue's order and never on a number
already taken, and the list is written back commonest first under a
comment per rarity. A new material gets:

  - its specialty written out, its family's cycle (Config.SPECIALTY_CYCLE)
    taken in turn among the new ones, so the first 200 keep theirs;
  - Epic and Legendary: the abilities of the nearest of the first 200 in
    its family and band (the same numbers);
  - Mythic and up: two abilities by family under the catalogue's name,
    stronger the rarer, from Mythic's to the strongest at 1 in 100M (no
    luck: request "Remove luck abilities/passives as well");
  - below Epic: none written (Config's familyAbility).

Running it again gives the same result.
"""

from __future__ import annotations

import math
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
CONFIG = ROOT / "src" / "shared" / "Config.luau"
MATERIAL_FX = ROOT / "src" / "shared" / "MaterialFx.luau"
sys.path.insert(0, str(HERE))

from catalogue2 import ITEMS  # noqa: E402
from write_config import END, START, fx, luau_string, parse_specs  # noqa: E402

# a band's "1 in X": [low, high)
BANDS = {
    "Common": (2, 10),
    "Uncommon": (10, 100),
    "Rare": (100, 1_000),
    "Epic": (1_000, 10_000),
    "Legendary": (10_000, 100_000),
    "Mythic": (100_000, 1_000_000),
    "Cosmic": (1_000_000, 3_000_000),
    "Ethereal": (3_000_000, 10_000_000),
    "Divine": (10_000_000, 30_000_000),
    "Transcendent": (30_000_000, 100_000_000),
}
CYCLE = {  # Config.SPECIALTY_CYCLE
    "wood": ["control", "power", "control", "ability", "luck"],
    "stone": ["power", "control", "power", "ability", "luck"],
    "metal": ["power", "luck", "power", "control", "ability"],
    "gem": ["luck", "control", "luck", "ability", "power"],
    "organic": ["control", "ability", "luck", "control", "power"],
    "elemental": ["ability", "power", "ability", "luck", "control"],
    "cosmic": ["luck", "ability", "power", "luck", "control"],
}
FX_START = "\t-- added: tools/add_materials.py (tools/catalogue2.py)\n"
FX_END = "\t-- end added\n"


def band_of(chance: float) -> str:
    for name, (lo, hi) in BANDS.items():
        if lo <= chance < hi:
            return name
    return "Transcendent"


def high_effects(family: str, chance: float) -> list[str]:
    """Mythic and up: two abilities, t from 0 at 1 in 100,000 to 1 at 1 in
    100,000,000."""
    t = min(1.0, max(0.0, (math.log10(chance) - 5) / 3))
    lerp = lambda a, b: a + (b - a) * t  # noqa: E731
    revives = 2 if t >= 0.6 else 1
    return {
        "wood": [fx("revive", revives, keep=lerp(0.45, 1.0)), fx("wideWindow", lerp(0.14, 0.3))],
        "stone": [fx("ironWill", lerp(0.52, 0.85)), fx("wideWindow", lerp(0.1, 0.25))],
        "metal": [fx("doubleFind", lerp(0.25, 0.6)), fx("doubleTap", 1, every=round(lerp(7, 3)))],
        "gem": [fx("doubleFind", lerp(0.26, 0.55)), fx("wideWindow", lerp(0.2, 0.4))],
        "elemental": [fx("frenzy", lerp(1.9, 3.0), every=round(lerp(25, 18)), duration=round(lerp(10, 15))),
                      fx("doubleTap", 1, every=round(lerp(7, 3)))],
        "organic": [fx("wideWindow", lerp(0.25, 0.45)), fx("revive", revives, keep=lerp(0.5, 1.0))],
        "cosmic": [fx("frenzy", lerp(1.9, 3.0), every=round(lerp(25, 18)), duration=round(lerp(10, 15))),
                   fx("doubleFind", lerp(0.22, 0.5))],
    }[family]


_CALL = re.compile(r'\tm\(\s*"(\w+)",\s*"[^"]*",\s*[\d_.e]+,\s*"(\w+)"')
_EFFECTS = re.compile(r"\n\t\t\teffects = \{\n(.*?)\n\t\t\t\},", re.S)


def neighbour_effects(item, chance: float, old: list[tuple[str, float, str]]) -> list[str] | None:
    """The abilities (fx calls) of the nearest old material of the same
    family and band, or None if it has none of its own."""
    band = band_of(chance)
    best = None
    for _mid, c, call in old:
        if _CALL.match(call).group(2) != item.family or band_of(c) != band:
            continue
        found = _EFFECTS.search(call)
        if not found:
            continue
        d = abs(math.log(c / chance))
        if best is None or d < best[0]:
            best = (d, found.group(1))
    if best is None:
        return None
    return [line.strip().rstrip(",") for line in best[1].splitlines()]


def new_call(item, chance: float, specialty: str, effects: list[str] | None) -> str:
    extra = []
    if item.accent:
        extra.append(f'\t\t\taccent = "{item.accent}",')
    extra.append(f'\t\t\tspecialty = "{specialty}",')
    if effects:
        extra.append("\t\t\teffects = {\n" + "".join(f"\t\t\t\t{e},\n" for e in effects) + "\t\t\t},")
    if item.effect_name:
        extra.append(f"\t\t\teffectName = {luau_string(item.effect_name)},")
    return (
        "\tm(\n"
        f'\t\t"{item.id}",\n'
        f"\t\t{luau_string(item.name)},\n"
        f"\t\t{int(chance)},\n"
        f'\t\t"{item.family}",\n'
        f'\t\t"{item.color}",\n'
        f'\t\t"{item.impact}",\n'
        f'\t\t"{item.roblox}",\n'
        f"\t\t{luau_string(item.description)},\n"
        "\t\t{\n" + "\n".join(extra) + "\n\t\t}\n"
        "\t)"
    )


def ladder(old: list[tuple[str, float, str]]) -> dict[str, float]:
    """Each new material's "1 in X": spread evenly through its band in log
    space, each the roundest free number within half a step of its place
    (two significant figures if one is free there, else three, and so on),
    always above the one before."""
    taken = {c for _, c, _ in old}
    out: dict[str, float] = {}
    for band, (lo, hi) in BANDS.items():
        items = [i for i in ITEMS if i.band == band]
        if not items:
            continue
        gap = math.log(hi / lo) / len(items)
        prev = lo - 1
        for k, item in enumerate(items):
            want = lo * math.exp(gap * (k + 0.5))
            pick = None
            for sig in range(2, 10):
                step = max(1, 10 ** (math.floor(math.log10(want)) - sig + 1))
                base = round(want / step)
                near = [
                    int(j * step)
                    for j in range(base - 60, base + 61)
                    if max(lo, prev + 1) <= j * step < hi
                    and j * step not in taken
                    and abs(math.log(j * step / want)) <= 0.5 * gap
                ]
                if near:
                    pick = min(near, key=lambda c: abs(math.log(c / want)))
                    break
            if pick is None:  # nothing free near its place: the next free number up
                pick = int(prev) + 1
                while pick in taken:
                    pick += 1
            assert lo <= pick < hi, (item.id, pick)
            taken.add(pick)
            out[item.id] = float(pick)
            prev = pick
    return out


def write_config(text: str) -> tuple[str, dict[str, float]]:
    ids = {i.id for i in ITEMS}
    specs = parse_specs(text)
    old = [s for s in specs if s[0] not in ids]  # the first 200 (a rerun drops what it added)
    assert len(old) == 200, len(old)
    chances = ladder(old)
    turn: dict[str, int] = {}
    calls = [(c, call) for _, c, call in old]
    for item in sorted(ITEMS, key=lambda i: chances[i.id]):
        chance = chances[item.id]
        n = turn.get(item.family, 0)
        turn[item.family] = n + 1
        specialty = CYCLE[item.family][n % 5]
        band = band_of(chance)
        if band in ("Epic", "Legendary"):
            effects = neighbour_effects(item, chance, old)
        elif band in ("Uncommon", "Rare", "Common"):
            effects = None
        else:
            effects = high_effects(item.family, chance)
        calls.append((chance, new_call(item, chance, specialty, effects)))
    calls.sort(key=lambda x: x[0])
    body, last = [], None
    for chance, call in calls:
        band = band_of(chance)
        if band != last:
            body.append(f"\t-- {band}\n")
            last = band
        body.append(call + ",\n")
    a = text.index(START) + len(START)
    b = text.index(END, a)
    block = "".join(body).rstrip(",\n").rstrip(",")
    return text[:a] + block + text[b:], chances


def write_fx(text: str) -> str:
    lines = []
    for item in ITEMS:
        if not item.fx:
            continue
        layers = []
        for kind, c1, c2, rate in item.fx:
            args = [f'"{kind}"', f'"{c1}"']
            if c2 is not None or rate is not None:
                args.append(f'"{c2}"' if c2 is not None else "nil")
            if rate is not None:
                args.append(f"{rate:g}")
            layers.append(f"L({', '.join(args)})")
        lines.append(f"\t{item.id} = {{ {', '.join(layers)} }},\n")
    block = FX_START + "".join(lines) + FX_END
    if FX_START in text:
        a = text.index(FX_START)
        b = text.index(FX_END, a) + len(FX_END)
        return text[:a] + block + text[b:]
    end = "} :: { [string]: { Layer } }"
    a = text.index(end)
    return text[:a] + block + text[a:]


def main() -> None:
    text = CONFIG.read_text()
    out, chances = write_config(text)
    if "--check" in sys.argv:
        for item in sorted(ITEMS, key=lambda i: chances[i.id]):
            print(f"{chances[item.id]:>12,.0f}  {band_of(chances[item.id]):12} {item.family:9} {item.id}")
        return
    CONFIG.write_text(out)
    MATERIAL_FX.write_text(write_fx(MATERIAL_FX.read_text()))
    print(f"{len(ITEMS)} materials written; run stylua src")


if __name__ == "__main__":
    main()
