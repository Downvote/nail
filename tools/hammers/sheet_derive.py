#!/usr/bin/env python3
"""Every material's hammer, made by hand with the hammer kit from the 39
reference-sheet hammers (sheet_hammers.py), and written for the game.

Requests: "Send meshy the hammers on the top of the reference sheets, one
prompt for each hammer. Then, modify them to fit other materials. All
hammer models should use this instead", and then "Uss the basic hammer you
make as a reference as to how the meshy hammer models should be remodelled
to be simpler and without artifacts, while still keeping the details."

and "You can use the meshy models, but just fix the certain strange parts
like gears not looking like gears, and broken details etc, then repaint
them", "You can use the socket and handle made by meshy too".

Each of the 39 is its Meshy model cleaned up and repainted
(sheet_remesh.py: mirrored, pressed flat, broken details cut away and made
again as kit parts, Meshy's colours read into the sheet's regions and
painted as hammerkit.py paints, after basic.py), on Meshy's handle. Every
material's hammer is one of them, its base, changed to fit it:

  base     the sheet hammer whose theme suits the material: words in its
           id or name (THEMES), its kind (Shared.Config), its colour near
           the base's; each base serves about as many materials as the next;
  paint    the head, its stone ends and its handle in the material's own
           colours (a ramp from its colour, Shared.Config, dark to light,
           lighter edges and darker creases as the sheet paints them); the
           base's crystals or shards in the material's colour too, where
           they are the material (CRYSTAL); flowers, leaves, mushrooms,
           water and gold trim as the sheet has them;
  scale    the head a little longer or shorter, deeper, taller (drawn
           from the id), so no two hammers off one base are alike;
  glow     the base's round gems lit in the material's glow colour where
           the material glows (its slab, assets/maps/slabs/slabs.json),
           otherwise gems of its own colour, unlit. Nothing else glows.

No socket: the game seats one where the handle comes out of the head,
Meshy's socket of the socket material's base (sockets.py). The handle runs
a little way up into the head.

It writes the hammers as meshy_import.py does (out/meshy<k>.fbx,
out/meshy.json, assets/maps/hammers/MeshyHammer_<id>_*.png: the names stay
so upload.py, sockets.py and the game read them as before) and review
sheets, out/derive_kit<k>.png.

    python3 tools/hammers/sheet_derive.py                # every hammer
    python3 tools/hammers/sheet_derive.py --sheet oak gold  # review renders of some only
    python3 tools/hammers/sheet_derive.py --plan         # which base each material gets
"""

from __future__ import annotations

import argparse
import copy
import json
import zlib
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

import meshy_import as mi  # noqa: E402  (puts tools/maps on the path)
import sheet_hammers as sh  # noqa: E402
import hammerkit as kit  # noqa: E402
import sheet_remesh as sr  # noqa: E402
from hammerkit import ACCENT, END, GEM, GEM2, HEAD, SHAFT, Paint  # noqa: E402

HERE = Path(__file__).resolve().parent
OUT = HERE / "out"
CONFIG = mi.ROOT / "src" / "shared" / "Config.luau"
ALIAS = {"rusty": "rustyiron"}  # the starter hammer is rusty iron

# base: (the kinds it serves, the words that call for it)
# plain wood and the trees it comes from: the sheet's log-headed Nature
# hammers (thorn and vine) share them, so the woods split between the two
TREES = ("wood", "timber", "log", "oak", "pine", "birch", "maple", "cedar", "elm", "rowan", "cherry", "palm",
         "willow", "balsa")

# a theme word inside a longer word that means something else
TRAPS = {"pine": ("spinel", "spine"), "spine": ("spinel",), "oak": ("cloak",), "log": ("logic", "astrolog"),
         "ice": ("pumice", "solstice"), "earth": ("hearth",)}

# where the words would pick a weaker base than the material wants
PIN = {"darkmatter": "voidhammer", "nightmarehide": "shadowvoidhammer", "foxspiritfur": "shadowvoidhammer",
       "starwhalehide": "stellarhammer", "dreamfleece": "oasishammer", "heraldconch": "abyssalhammer"}

THEMES = {
    "flamehammer": (("elemental",), ("flame", "fire", "blaze", "inferno", "pyre", "scorch", "burn", "phoenix",
                                     "heat", "hearth")),
    "frosthammer": (("elemental", "gem"), ("ice", "frost", "snow", "glacier", "frozen", "cryo", "winter", "hail",
                                           "rime", "chill", "boreal", "aurora", "absolutezero")),
    "stormhammer": (("elemental", "cosmic"), ("storm", "thunder", "lightning", "static", "volt", "spark", "tempest",
                                              "cloud", "wind", "gale", "sky", "zephyr")),
    "vinehammer": (("wood", "organic"), ("vine", "ivy", "jungle", "liana", "creeper", "bamboo", "willow") + TREES),
    "stonebloom": (("stone", "organic"), ("bloom", "flower", "petal", "blossom", "garden", "moss", "lichen",
                                          "lotus", "lily")),
    "thornhammer": (("wood", "organic"), ("thorn", "bramble", "briar", "root", "bark", "hex", "witch", "haunt",
                                          "spine", "ebon", "thicket") + TREES),
    "runichammer": (("stone", "gem", "metal"), ("rune", "sigil", "arcane", "ward", "axiom", "lore")),
    "voidhammer": (("cosmic",), ("void", "null", "rift", "antimatter", "blackhole", "nothing", "entropy",
                                 "singular", "seam")),
    "corehammer": (("elemental", "cosmic", "metal"), ("core", "reactor", "energy", "plasma", "heart", "pulse")),
    "knighthammer": (("metal",), ("knight", "guard", "oath", "shield", "valor", "templar", "paladin",
                                  "honor")),
    "palacehammer": (("stone", "gem"), ("palace", "marble", "alabaster", "pearl", "rose", "shrine", "pillar",
                                        "ivory", "porcelain")),
    "sovereignhammer": (("metal", "gem"), ("royal", "crown", "king", "queen", "regal", "imperial",
                                           "emperor", "sovereign")),
    "stellarhammer": (("cosmic",), ("star", "stellar", "nova", "comet", "meteor", "constellation", "quasar")),
    "lunarhammer": (("cosmic", "stone"), ("moon", "lunar", "night", "crescent", "tidal")),
    "solarhammer": (("cosmic", "elemental"), ("sun", "solar", "dawn", "day", "light", "radiant", "noon",
                                              "helio", "solstice")),
    "magmahammer": (("elemental", "stone"), ("magma", "lava", "volcan", "molten", "basalt", "brimstone",
                                             "sulfur", "pumice", "earth", "quake")),
    "obsidianhammer": (("stone", "gem"), ("obsidian", "onyx", "jet", "black", "glass", "flint", "slate")),
    "emberhammer": (("elemental",), ("ember", "cinder", "coal", "char", "smoulder", "soot", "ashen")),
    "oceanichammer": (("elemental", "organic"), ("ocean", "sea", "wave", "water", "aqua", "surf", "rain",
                                                 "river", "mist", "maelstrom", "whirlpool")),
    "tidehammer": (("organic", "elemental"), ("tide", "coral", "reef", "kelp", "sponge", "lagoon")),
    "abyssalhammer": (("organic", "elemental"), ("abyss", "deep", "trench", "leviathan", "shell", "scale",
                                                 "angler", "kraken")),
    "quartzhammer": (("gem",), ("quartz", "diamond", "clear", "crystal", "zircon", "selenite")),
    "prismhammer": (("gem",), ("prism", "rainbow", "opal", "iridescent", "holo", "spectrum", "bismuth",
                                "aurora")),
    "geodehammer": (("gem", "stone"), ("geode", "amethyst", "gem", "ruby", "sapphire", "emerald", "garnet",
                                       "topaz", "jade", "agate", "beryl", "tourmaline")),
    "umbralhammer": (("cosmic",), ("umbra", "shadow", "dusk", "shade", "gloom", "twilight")),
    "shadowvoidhammer": (("cosmic", "elemental"), ("nightmare", "curse", "wraith", "dread", "phantom", "ghost",
                                                   "soul", "spirit", "wisp", "omen")),
    "eclipsehammer": (("cosmic",), ("eclipse", "oblivion", "doom", "end", "chaos", "last")),
    "brasshammer": (("metal",), ("brass", "tin", "pewter", "nickel", "zinc")),
    "clockworkhammer": (("metal",), ("clock", "time", "chrono", "pendulum", "hour", "now", "moment", "aeon")),
    "myceliumhammer": (("organic", "wood"), ("mycelium", "fungus", "fungal", "shroom", "mushroom", "truffle")),
    "sporehammer": (("organic",), ("spore", "mold", "glowcap", "puff")),
    "grovehammer": (("wood", "organic"), ("grove", "forest", "tree", "leaf", "elder", "sap", "living", "bonsai",
                                          "druid")),
    "relichammer": (("stone", "metal", "gem"), ("relic", "artifact", "tomb", "idol")),
    "oasishammer": (("stone", "organic"), ("oasis", "palm", "mirage", "honey", "amber", "silk", "leather", "hide", "fur")),
    # the generic themes (reference/generic_themes.png); the dropped bases' words went to them
    "classichammer": (("stone", "metal"), ("classic", "plain", "basic", "common", "granite", "cobble", "pebble",
                                           "boulder")),
    "ruggedhammer": (("stone", "wood"), ("rugged", "crag", "canyon", "cliff", "mesa", "clay", "terracotta", "brick",
                                         "ochre", "loam", "bedrock")),
    "rivethammer": (("metal", "stone"), ("rivet", "industrial", "factory", "rust", "scrap", "machine", "concrete",
                                         "gear", "cog", "mech", "bolt", "girder")),
    "tribalhammer": (("wood", "organic"), ("tribal", "totem", "tiki", "savanna", "shaman", "hunter", "spear", "drum")),
    "nomadhammer": (("organic", "stone"), ("nomad", "sand", "desert", "dune", "caravan", "sphinx", "adobe",
                                           "wander", "camel", "carpet")),
    "coastalhammer": (("elemental", "stone", "organic"), ("coast", "shore", "beach", "harbor", "harbour", "pier",
                                                          "sailor", "gull", "driftwood", "salt", "seaglass")),
    "arctichammer": (("elemental", "gem"), ("arctic", "polar", "tundra", "permafrost", "yeti", "icicle", "blizzard",
                                            "floe")),
    "toxichammer": (("organic", "elemental"), ("toxic", "poison", "venom", "acid", "sludge", "ooze", "slime", "bile",
                                               "plague", "waste")),
    "magichammer": (("gem", "cosmic"), ("magic", "spell", "wand", "wizard", "enchant", "mana", "charm")),
    "mystichammer": (("cosmic", "gem"), ("mystic", "astral", "planet", "orbit", "cosmic", "galaxy", "nebula",
                                         "universe", "aether", "dream", "fate")),
    "divinehammer": (("gem", "cosmic", "metal"), ("divine", "holy", "angel", "heaven", "celestial", "seraph",
                                                  "saint", "grace", "bless", "halo", "ethereal")),
    "darkhammer": (("stone", "metal", "cosmic"), ("dark", "grim", "raven", "crow", "bat", "sinister", "murk")),
    "bonehammer": (("organic", "stone"), ("bone", "skull", "fossil", "tusk", "skeleton", "marrow", "horn", "fang",
                                          "claw", "dino")),
    "glyphhammer": (("stone", "gem"), ("glyph", "cipher", "script", "letter", "ink", "codex", "scroll", "tablet")),
    "gildedhammer": (("metal",), ("gilded", "gilt", "treasure", "coin", "fortune", "luxury", "midas", "bullion",
                                  "electrum")),
    "ancienthammer": (("stone",), ("ancient", "ruin", "temple", "maze", "labyrinth", "pyramid", "primeval",
                                   "petrified")),
    "civichammer": (("stone", "metal"), ("civic", "city", "town", "market", "guild", "merchant", "banner", "plaza",
                                         "street")),
    "outlawhammer": (("wood", "metal"), ("outlaw", "bandit", "rogue", "pirate", "thief", "frontier", "barbed",
                                         "spiked")),
    "militaryhammer": (("metal",), ("military", "soldier", "army", "legion", "war", "battle", "tank", "command",
                                    "captain")),
    "forgedhammer": (("metal", "elemental"), ("forge", "smith", "furnace", "kiln", "slag", "steam", "boiler",
                                              "kettle", "pressure", "smog", "anvil")),
    # the material themes (reference/material_themes.png)
    "woodhammer": (("wood",), ("wood", "plank", "lumber", "board", "log")),
    "stonehammer": (("stone",), ("stone", "rock", "gravel")),
    "metalhammer": (("metal",), ("metal", "steel", "alloy", "chrome")),
    "bronzehammer": (("metal",), ("bronze", "copper")),
    "ironhammer": (("metal",), ("iron", "cast", "wrought", "lead")),
    "silverhammer": (("metal",), ("silver", "platinum", "mithril", "mercury")),
    "goldhammer": (("metal",), ("gold", "aurum")),
    "crystalhammer": (("gem",), ("crystal", "shard", "amethyst")),
    "icehammer": (("elemental", "gem"), ("ice", "frozen", "glacier")),
    "firehammer": (("elemental",), ("fire", "blaze", "burn")),
    "naturehammer": (("organic", "wood"), ("nature", "moss", "fern", "herb", "wild")),
    "hornhammer": (("organic",), ("horn", "antler", "ivory")),
    "onyxhammer": (("stone", "gem"), ("onyx", "obsidian", "jet")),
    "aetherhammer": (("cosmic", "gem"), ("aether", "ether", "breeze")),
    "shadowhammer": (("cosmic",), ("shadow", "shade", "gloom")),
    "lighthammer": (("cosmic", "elemental"), ("light", "radiant", "holy", "white")),
    "arcanehammer": (("gem", "cosmic"), ("arcane", "sorcer", "mana")),
    "rimehammer": (("elemental", "gem"), ("rime", "frost", "hoar", "snow")),
    "sandhammer": (("stone",), ("sandstone", "sand")),
    "lavahammer": (("elemental", "stone"), ("lava", "magma", "molten")),
    "trenchhammer": (("elemental", "organic"), ("abyssal", "trench", "deep")),
    "celestialhammer": (("cosmic",), ("celestial", "star", "cosmos", "constellation")),
    "nullhammer": (("cosmic",), ("void", "null", "hole")),
    "runestonehammer": (("stone", "gem"), ("runestone", "rune", "runic")),
}
# bases whose crystals or shards are the material itself
CRYSTAL = {"frosthammer", "quartzhammer", "prismhammer", "geodehammer", "obsidianhammer", "emberhammer",
           "stormhammer", "rimehammer"}
FINISH = {  # a kind's roughness and metalness
    "metal": (0.36, 0.78), "gem": (0.22, 0.0), "wood": (0.72, 0.0), "organic": (0.66, 0.0),
    "stone": (0.62, 0.0), "cosmic": (0.42, 0.1), "elemental": (0.48, 0.05),
}


# ---------------------------------------------------------------- catalogue

def catalogue() -> dict[str, dict]:
    import re

    rx = re.compile(r'\bm\(\s*"(\w+)",\s*"([^"]*)",\s*([0-9e.+_]+),\s*"(\w+)",\s*"(#[0-9A-Fa-f]{6})"')
    out = {}
    for hid, name, chance, kind, hexc in rx.findall(CONFIG.read_text()):
        out[hid] = {"name": name, "chance": float(chance.replace("_", "")), "kind": kind, "hex": hexc}
    for hid, mid in ALIAS.items():
        out[hid] = dict(out[mid])
    return out


def _lab(rgb):
    from skimage.color import rgb2lab

    return rgb2lab(np.clip(np.asarray(rgb, float), 0, 1).reshape(1, 1, 3)).reshape(3)


def _hex(lab_) -> str:
    from skimage.color import lab2rgb

    c = np.clip(lab2rgb(np.asarray(lab_, float).reshape(1, 1, 3)).reshape(3), 0, 1)
    return "#" + "".join(f"{int(round(v * 255)):02X}" for v in c)


def glow_of(hid: str):
    return mi.glow_of(ALIAS.get(hid, hid))


# ---------------------------------------------------------------- plan


def assign(cat: dict) -> dict[str, str]:
    """Each material's base: the words in its id and name first, then its
    kind, its colour, and how many materials the base already serves."""
    ref = {b: _lab(kit.hexc(sh.DESIGNS[b].palette[HEAD].mid)) for b in sh.DESIGNS}
    uses = {b: 0 for b in sh.DESIGNS}
    share = len(cat) / len(sh.DESIGNS)
    out = {}
    for t in sorted(cat, key=lambda t: (cat[t]["chance"], t)):
        text = (t + "|" + cat[t]["name"]).lower().replace(" ", "")
        want = _lab(kit.hexc(cat[t]["hex"]))

        def cost(b):
            kinds, words = THEMES[b]
            hit = max((len(w) for w in words if w in text and not any(x in text for x in TRAPS.get(w, ()))),
                      default=0)
            return ((-60 - 4 * hit) if hit else 0) + (0 if cat[t]["kind"] in kinds else 45) \
                + 0.35 * float(np.linalg.norm(want - ref[b])) + 30 * max(0.0, uses[b] / share - 0.8)

        b = PIN.get(t) or min(sorted(sh.DESIGNS), key=cost)
        uses[b] += 1
        out[t] = b
    return out


# ---------------------------------------------------------------- one hammer


def ramp(hexc: str, kind: str, lift: float = 0.0, sat: float = 1.0, glow: float = 0.0) -> Paint:
    """A region's paint from one colour: dark to light, a lighter edge and a
    darker crease line, never black (the darkest stays a readable shade)."""
    L, a, b = _lab(kit.hexc(hexc))
    a, b = a * sat, b * sat
    L = float(np.clip(L + lift, 30, 84))
    rough, metal = FINISH.get(kind, (0.55, 0.1))
    return Paint(_hex((max(L * 0.56, 18), a * 0.95, b * 0.95 - 5)), _hex((L, a, b)),
                 _hex((min(L + 19, 94), a * 0.8, b * 0.8 + 3)), _hex((min(L + 31, 97), a * 0.45, b * 0.45 + 2)),
                 _hex((max(L * 0.4, 12), a * 0.9, b * 0.9 - 6)), rough, metal, glow)


def scale_of(hid: str) -> tuple[float, float, float]:
    """The head's make, drawn from the id: a little longer or shorter,
    deeper or shallower, taller or lower than its base's (x, y, z)."""
    r = np.random.default_rng(zlib.crc32(("scale:" + hid).encode()))
    return (float(r.uniform(0.95, 1.05)), float(r.uniform(0.92, 1.06)), float(r.uniform(0.94, 1.06)))


def design_for(hid: str, info: dict, base_id: str) -> kit.Design:
    base = sh.DESIGNS[base_id]
    d = copy.deepcopy(base)
    d.id = hid
    kind = info["kind"]
    tint, strength = glow_of(hid)
    lit = strength > 0
    pal = dict(d.palette)
    pal[HEAD] = ramp(info["hex"], kind)
    pal[END] = ramp(info["hex"], kind, lift=10, sat=0.55)
    shaft = ramp(info["hex"], kind, lift=-6, sat=0.8)
    shaft.metal, shaft.rough = 0.0, 0.6
    pal[SHAFT] = shaft
    if base_id in CRYSTAL and ACCENT in pal:
        pal[ACCENT] = ramp(info["hex"], "gem", lift=14, sat=1.1)
    if lit:
        # its round gems lit in its glow (the base's own gems, where it has
        # no second kind)
        pal[GEM2 if GEM2 in pal else GEM] = ramp(_hex(_lab(tint) * [0, 1, 1] + [72, 0, 0]), "gem", glow=1.0)
    elif GEM2 in pal:
        pal[GEM2] = ramp(info["hex"], "gem", lift=12, sat=1.2)
    d.palette = pal
    d.tint, d.strength = (tuple(float(c) for c in tint), max(float(strength), 1.0)) if lit else ((1.0, 1.0, 1.0), 0.0)
    d.warm = kit.WARM
    d.notes = {"base": base_id, "scale": scale_of(hid), "slab": ALIAS.get(hid, hid)}
    return d


def make(hid: str, info: dict, base_id: str) -> dict:
    d = design_for(hid, info, base_id)
    b = sr.make(d, base_id, preview=False, scale=d.notes["scale"])
    head = (np.asarray(b["tags"]) & kit.HANDLE) == 0
    p = b["p"]
    out = {"id": hid, "p": p, "uv": b["uv"], "vn": b["vn"], "head": head, "maps": b["maps"],
           "strength": d.strength, "tint": d.tint, "base": base_id, **mi.measure(p, head)}
    if d.strength <= 0:
        out["maps"].pop("Emissive", None)
    # the PNGs' 8-bit levels, held as float16 (exact for k/255): a quarter
    # of the memory, the same files (701 hammers' float64 maps need ~12 GB)
    out["maps"] = {k: (np.round(np.clip(v, 0, 1) * 255) / 255).astype(np.float16) for k, v in out["maps"].items()}
    return out


def _job(args):
    hid, info, base_id = args
    return make(hid, info, base_id)


# ---------------------------------------------------------------- review


def contact(built: list[dict], path: Path, per_row: int = 8) -> None:
    cells = []
    for b in built:
        im = kit.render(b, (3.2, 1.6, 15.5), (0.2, -2.6, 0.0), 200, 330, 30.0, b["tint"])
        ImageDraw.Draw(im).text((4, 4), f"{b['id']}\n<- {b['base'].replace('hammer', '')}", fill=(255, 255, 255))
        cells.append(im)
    rows = (len(cells) + per_row - 1) // per_row
    out = Image.new("RGB", (200 * per_row, 330 * rows), (24, 20, 32))
    for i, c in enumerate(cells):
        out.paste(c, ((i % per_row) * 200, (i // per_row) * 330))
    out.save(path)
    print(path)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--sheet", nargs="*", help="review renders of these only (nothing written)")
    ap.add_argument("--plan", action="store_true", help="print which base each material gets")
    ap.add_argument("--jobs", type=int, default=2)
    args = ap.parse_args()
    cat = catalogue()
    plan = assign(cat)
    if args.plan:
        by: dict[str, list[str]] = {}
        for t, b in sorted(plan.items()):
            by.setdefault(b, []).append(t)
        for b, ts in sorted(by.items()):
            print(f"{b} ({len(ts)}): {', '.join(ts)}")
        return
    ids = args.sheet if args.sheet else sorted(cat)
    jobs = [(h, cat[h], plan[h]) for h in ids]
    for b in sorted({j[2] for j in jobs}):  # each base's head and layout made once, before the workers share them
        sr.layout(b, False)
    with ProcessPoolExecutor(max(1, args.jobs)) as pool:
        built = list(pool.map(_job, jobs, chunksize=4))
    OUT.mkdir(exist_ok=True)
    for k in range(0, len(built), 64):
        contact(built[k:k + 64], OUT / f"derive_kit{k // 64 + 1}.png")
    if args.sheet:
        return
    mi.write(built)
    (OUT / "derive_kit.json").write_text(json.dumps({b["id"]: b["base"] for b in built}, indent=1) + "\n")


if __name__ == "__main__":
    main()
