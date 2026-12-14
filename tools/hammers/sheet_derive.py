#!/usr/bin/env python3
"""Every material's hammer, made by hand with the hammer kit from the 39
reference-sheet hammers (sheet_hammers.py), and written for the game.

Requests: "Send meshy the hammers on the top of the reference sheets, one
prompt for each hammer. Then, modify them to fit other materials. All
hammer models should use this instead", and then "Uss the basic hammer you
make as a reference as to how the meshy hammer models should be remodelled
to be simpler and without artifacts, while still keeping the details."

Each of the 39 is a sheet hammer drawn again as clean low-poly parts
(hammerkit.py, after basic.py). Every material's hammer is one of them, its
base, changed to fit it:

  base     the sheet hammer whose theme suits the material: words in its
           id or name (THEMES), its kind (Shared.Config), its colour near
           the base's; each base serves about as many materials as the next;
  paint    the head, its stone ends and its handle in the material's own
           colours (a ramp from its colour, Shared.Config, dark to light,
           lighter edges and darker creases as the sheet paints them); the
           base's crystals or shards in the material's colour too, where
           they are the material (CRYSTAL); flowers, leaves, mushrooms,
           water and gold trim as the sheet has them;
  shape    the block head a little longer or shorter, taller, deeper,
           with bigger or smaller ends and bevels (drawn from the id), so
           no two hammers off one base are alike;
  glow     the base's round gems lit in the material's glow colour where
           the material glows (its slab, assets/maps/slabs/slabs.json),
           otherwise gems of its own colour, unlit; a glowing material on a
           base without gems gets a round gem on each striking face.
           Nothing else glows.

No socket: the game seats one of its own where the handle comes out of
the head (sockets.py measure finds it). The handle runs on up into the
head.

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
from hammerkit import ACCENT, END, GEM2, HEAD, SHAFT, TRIM, Block, Paint  # noqa: E402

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
    "runichammer": (("stone", "gem", "metal"), ("rune", "glyph", "sigil", "arcane", "enchant", "spell", "mystic",
                                                "magic", "ward", "axiom", "lore")),
    "astralhammer": (("cosmic",), ("astral", "planet", "orbit", "cosmic", "galaxy", "nebula", "universe", "world",
                                   "aether")),
    "voidhammer": (("cosmic",), ("void", "null", "rift", "antimatter", "blackhole", "nothing", "entropy",
                                 "singular", "seam")),
    "gearhammer": (("metal",), ("gear", "cog", "iron", "steel", "mech", "alloy")),
    "steamhammer": (("metal",), ("steam", "boiler", "kettle", "pressure", "smog")),
    "corehammer": (("elemental", "cosmic", "metal"), ("core", "reactor", "energy", "plasma", "heart", "pulse")),
    "knighthammer": (("metal",), ("knight", "guard", "oath", "shield", "silver", "valor", "templar", "paladin",
                                  "honor")),
    "palacehammer": (("stone", "gem"), ("palace", "marble", "alabaster", "pearl", "rose", "shrine", "pillar",
                                        "ivory", "porcelain")),
    "sovereignhammer": (("metal", "gem"), ("gold", "royal", "crown", "king", "queen", "regal", "imperial",
                                           "emperor", "sovereign", "aurum", "gilded")),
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
    "brasshammer": (("metal",), ("brass", "copper", "bronze", "tin", "pewter", "nickel", "zinc")),
    "clockworkhammer": (("metal",), ("clock", "time", "chrono", "pendulum", "hour", "now", "moment", "aeon")),
    "industrialhammer": (("metal", "stone"), ("industrial", "factory", "rust", "scrap", "machine", "concrete",
                                              "anvil", "lead")),
    "myceliumhammer": (("organic", "wood"), ("mycelium", "fungus", "fungal", "shroom", "mushroom", "truffle")),
    "sporehammer": (("organic",), ("spore", "mold", "glowcap", "puff", "slime")),
    "grovehammer": (("wood", "organic"), ("grove", "forest", "tree", "leaf", "elder", "sap", "living", "bonsai",
                                          "druid")),
    "sandstonehammer": (("stone",), ("sand", "desert", "dune", "clay", "terracotta", "brick", "sphinx",
                                     "adobe", "ochre", "loam")),
    "relichammer": (("stone", "metal", "gem"), ("relic", "ancient", "temple", "ruin", "artifact", "fossil",
                                                "bone", "tomb", "idol", "tusk")),
    "oasishammer": (("stone", "organic"), ("oasis", "palm", "mirage", "honey", "amber", "silk", "leather", "hide", "fur")),
}
# bases whose crystals or shards are the material itself
CRYSTAL = {"frosthammer", "quartzhammer", "prismhammer", "geodehammer", "obsidianhammer", "emberhammer",
           "stormhammer"}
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


def shape_of(hid: str) -> dict:
    """The block head's make, drawn from the id."""
    r = np.random.default_rng(zlib.crc32(hid.encode()))
    return {"length": float(r.uniform(2.3, 2.5)), "h": float(r.uniform(0.72, 0.8)),
            "depth": float(r.uniform(0.9, 1.02)), "end": float(r.uniform(0.5, 0.64)),
            "end_c": float(r.uniform(0.14, 0.22)), "face_bevel": float(r.uniform(0.12, 0.2))}


def _shaped(shape: dict):
    """Set the sheet module's block heads to this make (the designs read
    them when they build)."""
    sh.B = Block(**shape)
    sh.B1 = Block(band=TRIM, **shape)
    sh.T1 = Block(ends=END, band=TRIM, **shape)
    sh.STONE_END = Block(ends=END, band=TRIM, sides=(-1,), body=False, **shape)
    sh.BODY_X0 = -(sh.STONE_END.length / 2 - sh.STONE_END.end) + 0.04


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
        pal[GEM2] = ramp(_hex(_lab(tint) * [0, 1, 1] + [72, 0, 0]), "gem", glow=1.0)
    elif GEM2 in pal:
        pal[GEM2] = ramp(info["hex"], "gem", lift=12, sat=1.2)
    d.palette = pal
    d.tint, d.strength = (tuple(float(c) for c in tint), max(float(strength), 1.0)) if lit else ((1.0, 1.0, 1.0), 0.0)
    d.warm = kit.WARM
    build = base.build
    shape = shape_of(hid)
    has_gem = GEM2 in base.palette

    def built(m, dd):
        _shaped(shape)
        out = build(m, dd)
        if lit and not has_gem and out.get("kind") in ("block", "rock", "log", "barrel"):
            # a round glowing gem inlaid flush in the end (the striking face
            # stays flat): both ends of a plain block, else the back end,
            # the one end whose place the head reports
            half = float(out.get("half", 1.2))
            r = 0.3 * min(out["h"], out["d"])
            ends = (-1, 1) if out["kind"] == "block" else (1,)
            for s in ends:
                kit.disc(m, (s * (half - 0.03), 0, 0), (s, 0, 0), r, 0.04, TRIM, sides=14)
                kit.disc(m, (s * (half + 0.005), 0, 0), (s, 0, 0), r * 0.72, 0.0, GEM2, sides=14, dome=r * 0.1)
        return out

    d.build = built
    d.notes = {"base": base_id, "shape": shape}
    return d


def make(hid: str, info: dict, base_id: str) -> dict:
    d = design_for(hid, info, base_id)
    sh.VARY = np.random.default_rng(zlib.crc32(("vary:" + hid).encode()))  # its own leaves, log, flower
    try:
        b = kit.make(d, preview=False)
    finally:
        sh.VARY = None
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
