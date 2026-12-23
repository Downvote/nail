#!/usr/bin/env python3
"""245 materials past The Very Last Nail, up to 1 in 1 quadrillion, in five
new rarities (request: "Make more materials to 1 in 1 quadrillion with
recolors").

    python3 tools/add_materials6.py          # writes them into the game
    python3 tools/add_materials6.py --check  # only checks and prints the plan

Chances: material i (1..245) is 1 in 100,000,000,000,000 * 10^(i/245), each
about 0.94% rarer than the one before (a little closer than the 1% of the
700 before them, so the five rarities hold 49 each, seven of every family),
the last at exactly 1 in 1,000,000,000,000,000. Four significant figures.
The 1,940 materials already in the game keep their chances and places.

Each is written into src/shared/Config.luau before Titan Obsidian, the
boss-only material, which moves to 1 in 1.25 quadrillion so it stays rarer
than everything in play; its effect layers go into src/shared/MaterialFx.luau
(effects are switched off: MaterialFx.ON).

Rarities: Ultimate, the top until now, gets a limit, and the 245 make five
new ones, 49 each, commonest first. Each limit lies halfway (in log) between
the last material of one and the first of the next, as before. *Call*:
names and themes. Each rarity's materials share a theme: the stage and the
curtain call (Encore), dusk and the light that lingers (Afterglow), books
and last pages (Epilogue), things that last for ever (Evermore) and the
very end (Omega). The rarest is The Final Final Nail.

The same guards as tools/add_materials5.py (request then: "make sure not
to get any materials that might get me restricted again"): no name holds a
BANNED word, no colour falls in the skin-tone band, no two materials share
a colour, and every look is a recolour of a screened calm base
(tools/slabs/pick_bases6.py).
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from add_materials3 import CYCLE, FAMILIES, existing, lighter  # noqa: E402
from add_materials4 import FX_KINDS, cut, fx_text, ident, impact, round4, spec_text  # noqa: E402
from add_materials5 import BANNED, COLOURS, DEFAULT_FX, jitter, skin_like  # noqa: E402
from removed import REMOVED  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "src" / "shared" / "Config.luau"
FX = ROOT / "src" / "shared" / "MaterialFx.luau"
PLAN = ROOT / "tools" / "slabs" / "new6.json"

FROM, TO = 100_000_000_000_000, 1_000_000_000_000_000
TITAN_OLD, TITAN = 125_000_000_000_000, 1_250_000_000_000_000
N = 245
PER = 49
RAREST = "thefinalfinalnail"
OLD_TOP = "Ultimate"

RARITIES = [
    ("Encore", "#D4AF37"),
    ("Afterglow", "#6A4C93"),
    ("Epilogue", "#0077B6"),
    ("Evermore", "#1B998B"),
    ("Omega", "#CDB4DB"),
]

# per rarity, per family: "Name|colour|Roblox material[|effect]", commonest
# first, seven of each family in each rarity
DATA = """
== Encore
stone: Stage Floor Granite|slate|Granite; Amphitheatre Marble|snow|Marble; Applause Slate|steel|Slate; Ovation Basalt|charcoal|Basalt; Proscenium Limestone|chalk|Limestone; Backstage Rock|ash|Rock; Curtain Call Cobble|storm|Cobblestone
wood: Stage Plank Oak|oak|WoodPlanks; Trapdoor Pine|pine|WoodPlanks; Orchestra Pit Walnut|walnut|Wood; Prop Room Elm|olive|Wood; Balcony Cedar|chestnut|Wood; Bandstand Maple|crimson|Wood; Encore Ash|sage|Wood
metal: Footlight Brass|brass|Metal; Spotlight Silver|silver|Metal; Trophy Gold|gold|Metal; Rigging Steel|steel|Metal; Cymbal Bronze|bronze|Metal; Curtain Rail Iron|charcoal|Metal; Ticket Stub Tin|pewter|Foil
gem: Standing Ovation Diamond|starlight|Glass; Velvet Seat Ruby|ruby|Glass; Spotlight Topaz|amber|Glass; Encore Sapphire|cobalt|Glass; Matinee Emerald|emerald|Glass; Opera Glass Amethyst|amethyst|Glass; Applause Opal|mint|Glass
organic: Stage Curtain Velvet|wine|Fabric; Costume Silk|lavender|Fabric; Bouquet Fern|forest|LeafyGrass; Bow Tie Satin|navy|Fabric; Ticket Booth Moss|moss|LeafyGrass; Dressing Room Leather|umber|Leather; Encore Feather|lemon|Fabric
elemental: Limelight|lime|Neon|twinkles; Pyrotechnic Flame|flame|CrackedLava|flames; Fog Machine Mist|frost|Glass|mist; Thunder Sheet Storm|thunder|Slate|sparks; Footlight Ember|ember|CrackedLava|embers; Stage Snow|snow|Snow|flakes; Spotlight Beam|sun|Neon|twinkles
cosmic: Curtain Call Moon|pearl|Basalt; Encore Star|starlight|Glass; Second Act Comet|comet|Ice; Spotlight Nebula|orchid|Glass; Grand Finale Nova|sun|Glass; Starstruck Rock|slate|Rock; Stagelit Galaxy|violet|Glass
== Afterglow
stone: Dusk Granite|pewter|Granite; Sunset Sandstone|ochre|Sandstone; Twilight Slate|indigo|Slate; Evening Basalt|charcoal|Basalt; Afterglow Marble|snow|Marble; Gloaming Rock|storm|Rock; Lingering Limestone|chalk|Limestone
wood: Sundown Oak|oak|Wood; Dusky Walnut|walnut|Wood; Ember Glow Cedar|chestnut|Wood; Twilight Pine|pine|Wood; Lantern Lit Elm|olive|Wood; Campfire Hickory|umber|Wood; Evening Birch|frost|Wood
metal: Sunset Gold|gold|Metal; Dusk Bronze|bronze|Metal; Warm Brass|brass|Metal; Cooling Steel|steel|Metal; Glowing Ingot Iron|charcoal|Metal; Twilight Silver|silver|Metal; Afterglow Copper|rust|Metal
gem: Sunset Topaz|amber|Glass; Twilight Amethyst|violet|Glass; Dusk Sapphire|navy|Glass; Afterglow Garnet|wine|Glass; Evening Emerald|forest|Glass; Gloaming Opal|lavender|Glass; Last Light Citrine|lemon|Glass
organic: Firefly Silk|lime|Fabric; Gloaming Fern|forest|LeafyGrass; Campfire Wool|wine|Fabric; Night Moth Silk|ash|Fabric; Sundown Linen|ochre|Fabric; Twilight Moss|teal|LeafyGrass; Hearthside Leather|walnut|Leather
elemental: Afterglow Ember|ember|CrackedLava|embers; Sunset Flame|flame|CrackedLava|flames; Dusk Breeze|sky|Glass|breeze; Twilight Mist|lavender|Glass|mist; Last Spark|lightning|Neon|sparks; Evening Rain|azure|Glass|drips; Cooling Magma|magma|CrackedLava|embers
cosmic: Evening Star|starlight|Glass; Twilight Moon|pearl|Basalt; Sunset Planet|ochre|Rock; Dusk Comet|comet|Ice; Afterglow Nebula|nebula|Glass; Red Sky Dwarf|scarlet|Glass; Gloaming Galaxy|indigo|Glass
== Epilogue
stone: Library Marble|snow|Marble; Inkstone|ink|Slate; Bookend Granite|pewter|Granite; Archive Basalt|charcoal|Basalt; Scriptorium Limestone|chalk|Limestone; Final Page Slate|slate|Slate; Clay Tablet Rock|ash|Rock
wood: Bookshelf Oak|oak|WoodPlanks; Reading Desk Walnut|walnut|Wood; Lectern Mahogany|mahogany|Wood; Pencil Cedar|chestnut|Wood; Paper Birch|frost|Wood; Library Ladder Pine|pine|Wood; Bookbinder Elm|olive|Wood
metal: Bookmark Brass|brass|Metal; Gilded Edge Gold|gold|Metal; Quill Nib Steel|steel|Metal; Book Clasp Silver|silver|Metal; Movable Type Lead|slate|Metal; Printing Press Iron|charcoal|Metal; Inkwell Bronze|bronze|Metal
gem: Epilogue Sapphire|navy|Glass; Last Chapter Ruby|crimson|Glass; Index Emerald|emerald|Glass; Footnote Topaz|ochre|Glass; Afterword Amethyst|plum|Glass; Margin Opal|mint|Glass; Colophon Diamond|starlight|Glass
organic: Parchment Linen|chalk|Fabric; Bookcloth Velvet|wine|Fabric; Ribbon Marker Silk|crimson|Fabric; Binding Leather|umber|Leather; Pressed Fern|forest|LeafyGrass; Library Moss|moss|LeafyGrass; Quill Feather|ash|Fabric
elemental: Ink Storm|ink|Slate|mist; Candlelight|amber|Neon|twinkles; Lamp Oil Flame|flame|CrackedLava|flames; Reading Room Draught|frost|Glass|breeze; Spilled Ink Rain|navy|Glass|drips; Midnight Oil Ember|ember|CrackedLava|embers; Paper Snow|snow|Snow|flakes
cosmic: Final Chapter Moon|pearl|Basalt; Once Upon A Star|starlight|Glass; Afterword Comet|comet|Ice; Ink Nebula|indigo|Glass; Closing Line Void|void|Slate; Bookmark Planet|ochre|Rock; The End Galaxy|violet|Glass
== Evermore
stone: Everstone Granite|pewter|Granite; Unending Marble|snow|Marble; Perpetual Basalt|charcoal|Basalt; Evermore Slate|steel|Slate; Everlasting Rock|ash|Rock; Neverworn Cobble|storm|Cobblestone; Forever Limestone|chalk|Limestone
wood: Evergreen Pine|pine|Wood; Everlasting Oak|oak|Wood; Undying Yew|forest|Wood; Perennial Cedar|chestnut|Wood; Forever Elm|olive|Wood; Unfading Walnut|walnut|Wood; Evermore Spruce|moss|Wood
metal: Rustless Steel|steel|Metal; Untarnished Silver|silver|Metal; Evergold|gold|Metal; Perpetual Bronze|bronze|Metal; Endless Iron|charcoal|Metal; Forever Brass|brass|Metal; Unbreaking Titanium|pewter|Metal
gem: Everlasting Diamond|starlight|Glass; Undying Emerald|emerald|Glass; Undimmed Sapphire|azure|Glass; Forever Ruby|ruby|Glass; Perennial Jade|jade|Glass; Unending Amethyst|amethyst|Glass; Unfading Opal|aqua|Glass
organic: Evergreen Moss|moss|LeafyGrass; Everlasting Wool|ash|Fabric; Perennial Fern|emerald|LeafyGrass; Undying Ivy|forest|LeafyGrass; Forever Silk|lavender|Fabric; Neverworn Leather|walnut|Leather; Endless Linen|sky|Fabric
elemental: Everburning Flame|flame|CrackedLava|flames; Ceaseless Rain|azure|Glass|drips; Perpetual Storm|storm|Slate|mist; Undying Spark|lightning|Neon|sparks; Never Melting Ice|ice|Ice|flakes; Everwind|frost|Glass|breeze; Ceaseless Tide|sea|Glass|bubbles
cosmic: Everlasting Star|starlight|Glass; Endless Orbit Rock|slate|Rock; Perpetual Moon|pearl|Basalt; Forever Comet|comet|Ice; Unending Nebula|nebula|Glass; Evermore Galaxy|violet|Glass; Bottomless Void|void|Slate
== Omega
stone: Omega Granite|pewter|Granite; Last Letter Slate|slate|Slate; Endpoint Basalt|charcoal|Basalt; Final Marble|snow|Marble; Omega Monolith|storm|Rock; Worlds End Rock|ash|Rock; Last Stand Limestone|chalk|Limestone
wood: Omega Oak|oak|Wood; Last Tree Pine|pine|Wood; Endgrain Walnut|walnut|Wood; Final Ring Cedar|chestnut|Wood; Closing Door Planks|umber|WoodPlanks; Last Leaf Elm|olive|Wood; Omega Yew|forest|Wood
metal: Omega Steel|steel|Metal; Endgame Gold|gold|Metal; Final Forge Iron|charcoal|Metal; Last Coin Silver|silver|Metal; Terminal Bronze|bronze|Metal; Omega Brass|brass|Metal; Quadrillion Platinum|pewter|Metal
gem: Omega Diamond|starlight|Glass; Final Ruby|ruby|Glass; Endgame Emerald|emerald|Glass; Omega Sapphire|cobalt|Glass; Last Light Amethyst|violet|Glass; Terminal Topaz|amber|Glass; Quadrillion Opal|aqua|Glass
organic: Omega Feather|charcoal|Fabric; Omega Silk|lavender|Fabric; Final Fern|forest|LeafyGrass; Endgame Moss|moss|LeafyGrass; Last Thread Linen|ash|Fabric; Omega Leather|umber|Leather; Closing Curtain Wool|wine|Fabric
elemental: Omega Flame|flame|CrackedLava|flames; Omega Lightning|lightning|Neon|sparks; Final Frost|glacier|Glacier|flakes; Final Storm|thunder|Slate|mist; Omega Tide|sea|Glass|bubbles; Final Ember|ember|CrackedLava|embers; Omega Wind|frost|Glass|breeze
cosmic: Omega Star|starlight|Glass; Last Moon|pewter|Basalt; Final Comet|comet|Ice; Omega Nebula|nebula|Glass; End Of Space Void|void|Slate; Heat Death Rock|charcoal|Rock; The Final Final Nail|nail|Metal
"""

# *Call*: the materials' descriptions aren't shown in the game any more, so
# each rarity has a few short lines its materials take in turn.
LINES = {
    "Encore": ["Came back out for one more bow.", "The crowd asked, so here it is again.",
               "Takes a bow after every hit.", "Best seat in the house.", "Lights up when the curtain rises."],
    "Afterglow": ["Still warm long after the sun went down.", "Glows softly once the day is done.",
                  "The last light of the evening.", "Holds on to the sunset.", "Cools slowly, glows long."],
    "Epilogue": ["Written on the very last page.", "Read this after the story ends.",
                 "The part after The End.", "Every book saves one of these.", "Smells faintly of old ink."],
    "Evermore": ["Never wears out, never fades.", "Was here before and will be here after.",
                 "Lasts longer than anything else.", "Does not know the word end.", "Always and always."],
    "Omega": ["The last letter of everything.", "Nothing comes after this.", "The end of the line, for real.",
              "Found where every road stops.", "A quadrillion to one."],
}
LAST_LINE = "Not the last nail. Not the very last nail. The final final one."


def parse() -> list[tuple[str, dict[str, list[tuple[str, str, str, str]]]]]:
    tiers: list[tuple[str, dict[str, list[tuple[str, str, str, str]]]]] = []
    for line in DATA.strip().splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("=="):
            tiers.append((line[2:].strip(), {}))
            continue
        fam, rest = line.split(":", 1)
        items = []
        for item in rest.split(";"):
            bits = [b.strip() for b in item.split("|")]
            name, word, rmat = bits[:3]
            fx = bits[3] if len(bits) > 3 else DEFAULT_FX[fam.strip()]
            items.append((name, word, rmat, fx))
        tiers[-1][1][fam.strip()] = items
    return tiers


def rows(have: dict[str, dict]) -> list[dict]:
    """All 245, commonest first: families take turns, each family's own
    order kept (its rarities in turn); The Final Final Nail last."""
    tiers = parse()
    taken = {v["color"].upper() for v in have.values()}
    spec_count = {f: {"power": 0, "control": 0, "luck": 0} for f in FAMILIES}
    per_family: dict[str, list[tuple[str, tuple[str, str, str, str]]]] = {f: [] for f in FAMILIES}
    for rid, fams in tiers:
        for fam in FAMILIES:
            per_family[fam] += [(rid, it) for it in fams[fam]]
    order: list[tuple[float, dict]] = []
    for fi, fam in enumerate(FAMILIES):
        items = per_family[fam]
        for k, (rid, (name, word, rmat, fxk)) in enumerate(items):
            mid = ident(name)
            col = jitter(word, mid, taken)
            taken.add(col.upper())
            counts = spec_count[fam]
            spec = min(CYCLE[fam], key=lambda s: (counts[s], CYCLE[fam].index(s)))
            counts[spec] += 1
            row = {"id": mid, "name": name, "family": fam, "color": col, "word": word, "impact": impact(rmat),
                   "rmat": rmat, "accent": lighter(col), "specialty": spec, "fx": fxk, "theme": rid}
            order.append(((k + 0.5 + fi / len(FAMILIES)) / len(items), row))
    order.sort(key=lambda t: t[0])
    out = [r for _, r in order]
    last = next(r for r in out if r["id"] == RAREST)
    out.remove(last)
    out.append(last)
    used: dict[str, int] = {}
    for r in out:
        if r["id"] == RAREST:
            r["desc"] = LAST_LINE
            continue
        lines = LINES[r["theme"]]
        n = used.get(r["theme"], 0)
        used[r["theme"]] = n + 1
        r["desc"] = lines[n % len(lines)]
    return out


def chances() -> list[int]:
    out = [round4(FROM * (TO / FROM) ** (i / N)) for i in range(1, N + 1)]
    out[-1] = TO
    return out


def check(have: dict[str, dict], mats: set[str], new: list[dict]) -> None:
    import re

    hexre = re.compile(r"^#[0-9A-F]{6}$")
    seen_id = set(have)
    seen_name = {v["name"].lower() for v in have.values()}
    seen_col = {v["color"].upper() for v in have.values()}
    fams: dict[str, int] = {}
    tiers = parse()
    assert [t for t, _ in tiers] == [r for r, _ in RARITIES], [t for t, _ in tiers]
    for rid, fam_items in tiers:
        for fam in FAMILIES:
            assert len(fam_items.get(fam, [])) == PER // len(FAMILIES), (rid, fam, len(fam_items.get(fam, [])))
    for r in new:
        assert re.fullmatch(r"[a-z]+", r["id"]), r["id"]
        assert r["id"] not in seen_id, f"id taken: {r['id']}"
        assert r["id"] not in REMOVED, f"id of a removed material: {r['id']}"
        assert r["name"].lower() not in seen_name, f"name taken: {r['name']}"
        assert r["color"].upper() not in seen_col, f"colour taken: {r['id']}"
        assert not BANNED.search(r["name"]), f"banned word: {r['name']}"
        assert not skin_like(r["color"]), f"skin-toned: {r['id']} {r['color']}"
        assert r["word"] in COLOURS, f"colour word: {r['id']} {r['word']}"
        seen_id.add(r["id"])
        seen_name.add(r["name"].lower())
        seen_col.add(r["color"].upper())
        assert r["rmat"] in mats or r["rmat"] == "Glacier", f"{r['id']}: {r['rmat']}"
        assert hexre.match(r["color"]) and hexre.match(r["accent"]), r["id"]
        assert r["fx"] in FX_KINDS, r["id"]
        assert '"' not in r["desc"] and "\\" not in r["desc"] and len(r["desc"]) <= 80, r["id"]
        assert '"' not in r["name"], r["id"]
        fams[r["family"]] = fams.get(r["family"], 0) + 1
    assert len(new) == N and all(v == N // len(FAMILIES) for v in fams.values()) and len(fams) == 7, fams
    assert new[-1]["id"] == RAREST
    # every block of 49 is one theme, in order, so each rarity holds its own names
    for k, (rid, _) in enumerate(RARITIES):
        assert all(r["theme"] == rid for r in new[PER * k:PER * (k + 1)]), rid
    c = chances()
    assert c[-1] == TO and c[0] > FROM
    assert all(b > a for a, b in zip(c, c[1:])), "not increasing"
    steps = [b / a for a, b in zip([FROM] + c, c)]
    assert 1.006 < min(steps) and max(steps) < 1.014, (min(steps), max(steps))
    assert TITAN > TO


def limits(c: list[int]) -> list[int]:
    """The old top's new limit, then each new rarity's but the last's."""
    out = [cut(FROM, c[0])]
    for k in range(len(RARITIES) - 1):
        out.append(cut(c[PER * (k + 1) - 1], c[PER * (k + 1)]))
    return out


def main() -> None:
    have, mats, text = existing()
    if RAREST in have:
        raise SystemExit("already added")
    new = rows(have)
    check(have, mats, new)
    c = chances()
    lim = limits(c)
    if "--check" in sys.argv:
        print(f"{len(new)} materials, 1 in {c[0]:,} to 1 in {c[-1]:,}: OK")
        print(f"  {OLD_TOP} below {lim[0]:,}")
        for (rid, _), below in zip(RARITIES, lim[1:] + [None]):
            print(f"  {rid:12s} below {below if below else 'inf':>24}")
        if "-v" in sys.argv:
            for r, ch in zip(new, c):
                print(f"  {ch:>24,}  {r['id']:24s} {r['family']:9s} {r['color']} {r['theme']}")
        return
    anchor = f'\tm(\n\t\t"titanobsidian",\n\t\t"Titan Obsidian",\n\t\t{TITAN_OLD},\n'
    assert text.count(anchor) == 1
    block = "".join(spec_text(r, ch) for r, ch in zip(new, c))
    text = text.replace(anchor, block + anchor.replace(str(TITAN_OLD), str(TITAN)))
    old = f'\t{{ id = "{OLD_TOP}", order = 39, color = "#FF1A40", below = math.huge }},\n'
    assert text.count(old) == 1
    lines = [old.replace("math.huge", str(lim[0]))]
    for k, ((rid, col), below) in enumerate(zip(RARITIES, lim[1:] + [None])):
        b = "math.huge" if below is None else str(below)
        lines.append(f'\t{{ id = "{rid}", order = {40 + k}, color = "{col}", below = {b} }},\n')
    text = text.replace(old, "".join(lines))
    CONFIG.write_text(text)
    fx = FX.read_text()
    tail = "\t-- end added\n"
    assert fx.count(tail) == 1
    FX.write_text(fx.replace(tail, "".join(fx_text(r) for r in new) + tail))
    PLAN.write_text(json.dumps([{k: r[k] for k in ("id", "family", "color", "word", "theme")} for r in new],
                               indent=1) + "\n")
    print(f"{len(new)} materials, 1 in {c[0]:,} to 1 in {c[-1]:,}; Titan Obsidian 1 in {TITAN:,}")


if __name__ == "__main__":
    main()
