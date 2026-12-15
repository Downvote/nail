#!/usr/bin/env python3
"""Every material whose top shows an AI tell, remade from a plain top that
shows none.

Requests: "Can you tell that these textures are ai generated? Which ones
are the biggest offenders?", then "Can you try to make gem like materials
by modifying and recoloring the simpler materials? Try doing it for ruby"
(tools/slabs/gems.py) and "Nice, now do it for every single material that
has ai tells, by modifying and recoloring simpler textures that dont".

A drawn top has a tell when it shows one of:
SHAPES  fake symbols or script, nonsense ornaments, melted organic shapes,
        pastel fantasy swirls, starry or lightning pictures, painted
        flames and glowing veins (SHAPES below);
LIGHT   light painted into its colour: a metal's baked highlight band, a
        gem's glints, a shell's rainbow sheen (LIGHT below).
Every material whose top is made from such a top (drawn with it, a recolour
or variation of it, or a blend that carries it: tools/slabs/variants.json,
or the plain top simplify2 gave it) is remade here; amber, the user's
exception ("except amber"), and brick keep theirs.

A remade material keeps the colour its top shows now (its colourful
parts' mean hue, as variants._recolour weighs them, at its median
lightness: a drawn top's colour can be far from its catalogue colour, and
the look players know is the drawn one), its own flip and crop
(simplify2._view) and the edge wear of its kind (sheetpaint.weather); only
its top changes, made from a plain top in one of three ways:
GEM     a crystal: the gem transform (tools/slabs/gems.py) of a calm
        top (GEM_POOL), its light and dark mapped onto deep and light
        shades of its colour, with low roughness and no metal.
METAL   a metal: a plain grey metal top (METAL_POOL) with its light
        band taken out (its lightness less a soft copy of itself, so
        only its fine brushing and flakes are left), then recoloured
        onto its colour; an ore takes plain iron's mottling instead.
PLAIN   a stone, wood or creature material: a plain top of its kind
        (STONE_POOL, WOOD_POOL or by name: feathers, fur, scales, bone,
        shell...) recoloured onto its colour the way simplify2 replaces
        one (only nudged when the colours are close already).
Within a pool the top whose colour is nearest the material's is used (so
the least recolouring shows), spread over the nearest few by the
material's id so neighbours do not all look alike. Then ("You can mix
parts or overlays of materials together to form new ones as well") a
second top of the same pool is mixed into two in three of them, by the
material's id: PARTS, in broad soft patches kept to the first top's
hollows (as a blended variant's: variants._mask), or OVERLAY, its grain
laid over the first top's; the rest wear one top alone.

The slab painter (tools/maps/sheetpaint.py) takes a remade material's top,
height (and a gem's roughness) from here when has() says so, before
simplify2's; its cube (tools/slabs/cubepaint.py) is cut from the painted
slab with no one-off feature to centre; its hammer parts wear the slab's
look. Nothing here changes simplify.py, variants.json, mend.py or
sheet70.py, so no other material's cached top is made again.

    python3 tools/slabs/remake.py [ids]   # tools/slabs/out/remake_review*.png (before/after tops)
"""

from __future__ import annotations

import sys
import zlib
from functools import lru_cache
from pathlib import Path

import cv2
import numpy as np
from skimage.color import lab2rgb, rgb2lab

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import gems  # noqa: E402
import reorient  # noqa: E402
import sheet70  # noqa: E402
import simplify  # noqa: E402
import simplify2  # noqa: E402
import variants  # noqa: E402

# drawn tops with tells (looked over one by one in a sheet of the 196 drawn
# tops in use)
SHAPES = frozenset("""
palmwood fireflybark enchantedbark amberwood moonwood frostbirch spiritwood crystalbark mandrakeroot
livingwood dryadbark goldenwood livingrock verdant hagstone
obsidian campfirecoal volcanicrock earthcore magma flamecrystal blazestone emberstone lavastone cinderglass
lavacrystal quakestone molten fireopal
stormstone thunderstone lightning stormore stormrock lightningore balllightning
skyfallpebble lapislazuli labradorite cometice cometore starlite stargarnet skyglass voidstone aetherium
abyssalstone whirlpoolstone maelstrom dreamstone illusionstone luminite prism unicornhorn moonstone sirentear
wyrmpearl
runestone wishingcopper cursedstone enchantedstone glyphstone hengestone wardiron runesteel holycrystal
arcanecrystal arcanestone oraclestone astralalloy crownruby oathsteel circuitalloy
watercrystal permafrost frostcrystal windcrystal aqualite cluster tourmaline tanzanite shadowstone lunar
manacrystal imperialjade tempestglass everfrost frostheart enchantedore soulstone opal blackopal
scarabshell glowwormsilk anglerfishhide leviathanscale abyssalscale griffinquill phoenixplume manticorespine
mithril sunkenbronze orichalcum aurumalloy hoardgold obsidianmetal
windstone cloudstone spiritstone lightstone
meteorite meteor pallasite asteroidiron septarian brimstone
moonrock chondrite pumice limestone concrete castiron
bismuth malachite ice jade willow mosswood mossstone birch
pinecone serpentscale coralscale basiliskhide
""".split())
LIGHT = frozenset("""
steel titanium copper bronze brass silver pewter adamantite gold platinum plating nickelsilver coldiron
quartz seaglass hailstone amethyst aquamarine emerald crystalstone topaz diamond peridot
shell shellplate wyvernscale chimeraplate hydrascale
ebonwood pearl
""".split())
# plain tops whose painted sheen (a broad light band) is taken out before
# use (_unband), so a material made from them keeps its own fine grain:
# leather (made from hide in review, it wore hide's jagged torn ridge)
UNBAND = frozenset({"leather"})
UNBAND_SIZE = 0.04  # of the top's width: what is broader than this is its sheen
# tops whose speckle, laid on in broad patches over a smooth top, reads as
# a stain (pumice's granite patch in review): mixed in as grain instead
SPECKLED = frozenset({"granite", "basalt"})
KEEP = frozenset({"amber", "brick"})
# "Fix those as well for all textures", "Do a pilot with one material first":
# the materials whose plain tops are turned their own way, unlit and their
# rims softened (tools/slabs/reorient.py), and that, if they had no tell,
# are made here from their own top (SELF); None for every material
PILOT: tuple[str, ...] | None = None

# the plain tops each way starts from (all drawn, none with a tell; ice,
# jade, limestone, concrete, pumice, castiron and nickelsilver left out for
# their ferns, veins, pits, rivets or light band, willow and mosswood for
# their leaves and moss, zebrawood and bamboo for their stripes and nodes,
# ebonwood for its sheen and brimstone, but for a honeycomb, for its glowing
# patches; birch for its rows of bark dashes, the scales for the same
# highlight on every scale and pearl for its painted sheen; pine's two
# knots are taken out, reorient.SPOTS)
GEM_POOL = ("rosequartz", "seaglass", "soapstone", "marble")
METAL_POOL = ("silver", "platinum", "titanium", "pewter")
ORE = "iron"
STONE_POOL = ("stone", "granite", "sandstone", "slate", "basalt", "marble", "dunestone", "earthstone",
              "soapstone", "martiansand", "terracotta")
WOOD_POOL = ("oak", "pine", "balsa")  # driftwood left out for its knot holes
SCALE_POOL = ("chitin", "hide")  # plates and hide: no drawn scale top is free of the same highlight on each

# words -> the plain tops a material with that word in its name chooses
# among (first match wins; checked before its kind's pool). A creature's
# words are looked for anywhere in an organic material's name (Dreamfleece,
# Wraithbone), the others only as whole words of any material's.
CREATURE: tuple[tuple[tuple[str, ...], str, tuple[str, ...]], ...] = (
    # (words, way, tops)
    (("jelly", "slime", "soup", "honey", "amber"), "gem", GEM_POOL),
    (("plume", "quill", "down", "feather", "gossamer", "hair", "silk"), "plain", ("feather",)),
    (("fleece", "fur"), "plain", ("fur",)),
    (("hide", "leather"), "plain", ("hide",)),
    (("comb",), "plain", ("brimstone",)),
    (("scale", "eel", "eye"), "plain", SCALE_POOL),
    (("plate", "scarab"), "plain", ("chitin",)),
    (("spine", "antler", "bone", "horn", "tusk"), "plain", ("bone", "mammothtusk")),
    (("coral",), "plain", ("coral",)),
    (("pearl",), "plain", ("eggshell", "soapstone")),
    (("shell", "conch", "nautilus", "egg"), "plain", ("eggshell", "bone")),
)
BY_WORD: tuple[tuple[tuple[str, ...], str, tuple[str, ...]], ...] = (
    (("ore", "chain"), "ore", (ORE,)),
    (("sand", "dune", "silt", "dust"), "plain", ("sandstone", "dunestone", "martiansand")),
    (("marble", "pillar", "chalk"), "plain", ("marble", "soapstone")),
    (("slate", "tablet"), "plain", ("slate",)),
)

# material -> (way, top) where the rules above would choose badly
OVERRIDES: dict[str, tuple[str, str]] = {
    "ruby": ("gem", "seaglass"),  # the pilot the user liked (gems.py)
    "petrifiedwood": ("plain", "driftwood"),
    "carbonfiber": ("metal", "titanium"),
    "obsidianmetal": ("metal", "pewter"),
    "pinecone": ("plain", "chitin"),  # its scales as plates, not wood grain
}

# a gem's settings by a word in its name (gems.DEFAULTS otherwise)
GEM_BY_WORD: dict[str, dict] = {
    "opal": {"play": 0.5},  # its play of colour as broad soft patches, not a painted rainbow (0.8 swung too far once unlit)
}

SPREAD = 2  # a material chooses among the nearest this many tops of its pool
METAL_BAND = 0.02  # of the top's width: the soft copy a metal's light band is taken out with
METAL_RELIEF = 0.6  # of its relief a metal keeps
METAL_MOTTLE = 4.0  # lightness: the soft broad mottling a metal is given in place of its band
METAL_MOTTLE_SIZE = 0.1  # of the top's width
# "Fix those as well for all textures": a metal was its plain top's flakes,
# every step between two a lit line over a dark one, so it read as plaster.
# Now only its fine grain (finer than METAL_FINE_PX across: brushing, pits)
# is kept as it is; its flakes only as soft, low swells (METAL_SWELL, blurred
# by METAL_SWELL_BLUR), and its relief only broader than METAL_SWELL_BLUR.
METAL_FINE_PX = 5
METAL_SWELL = 0.35
METAL_SWELL_BLUR = 0.006  # of the top's width
# "Overlay metal parts with materials with more texture to give it subtle
# texture", then "Overlay iron on the metals": a metal's top, smooth once
# unlit, gets iron's grain (its own, not unlit) laid over it, in lightness
# only (so no rust specks on gold) and height; a metal made from iron
# already has it. Granite or basalt at 0.18 came first, then iron at 0.3:
# "Dont make it that subtle, materials still need some texture".
METAL_TEXTURE = ("iron",)  # one by the material's id
METAL_TEXTURE_STRENGTH = 0.6
METAL_TEXTURE_FINE = 0.03  # of the top's width: what is finer than this is the grain


def _words(mid: str) -> list[str]:
    return variants.materials()[mid]["name"].lower().replace("'", "").replace("-", " ").split()


def origin(mid: str) -> list[str]:
    """The drawn tops its top is made from."""
    if simplify2.replaced(mid):
        return [simplify2.REPLACE[mid]]
    if mid in sheet70.drawn():
        return [mid]
    if variants.planned(mid):
        return list(variants.plan()[mid]["sources"])
    return [mid]


def told(mid: str) -> str | None:
    """'shapes' or 'light' if its top carries a tell, else None."""
    if mid in KEEP:
        return None
    src = origin(mid)
    if any(s in SHAPES for s in src):
        return "shapes"
    if any(s in LIGHT for s in src):
        return "light"
    return None


@lru_cache(maxsize=None)
def _colour(src: str) -> np.ndarray:
    top = simplify.top(src)
    small = cv2.resize(top, (top.shape[1] // 4, top.shape[0] // 4), interpolation=cv2.INTER_AREA)
    return np.median(variants._lab(small), axis=0)


def _nearest(mid: str, pool: tuple[str, ...]) -> str:
    want = variants._lab(variants._hex(look(mid)))[0]
    ranked = sorted(pool, key=lambda s: float(np.linalg.norm(_colour(s) - want)))
    return ranked[zlib.crc32(mid.encode()) % min(SPREAD, len(ranked))]


MIXES = (None, "parts", "overlay")  # one each, by the material's id
# materials mixed in a set way, whatever their id gives (asked for)
MIX_AS: dict[str, str] = {"obsidian": "overlay"}


@lru_cache(maxsize=1)
def table() -> dict[str, tuple[str, str]]:
    """material -> (way, plain top) for every material with a tell."""
    out: dict[str, tuple[str, str]] = {}
    pools: dict[str, tuple[str, ...]] = {}
    for mid, m in variants.materials().items():
        if told(mid) is None:
            if mid not in KEEP and _new(mid):
                src = origin(mid)
                out[mid] = ("self", src[0])
                pools[mid] = tuple(src[1:2])
            continue
        if mid in OVERRIDES:
            out[mid] = OVERRIDES[mid]
            pools[mid] = ()
            continue
        words, kind = _words(mid), m["kind"]
        joined = "".join(words)
        hit = None
        if m["family"] == "organic":
            hit = next(((w, pool) for ws, w, pool in CREATURE if any(x in joined for x in ws)), None)
        if hit is None:
            hit = next(((w, pool) for ws, w, pool in BY_WORD
                        if any(x in ws for x in words) and (kind != "metal" or w == "ore")), None)
        if hit is not None:
            way, pool = hit
            out[mid] = ("metal" if way == "ore" else way, _nearest(mid, pool) if way != "gem" else
                        GEM_POOL[zlib.crc32(mid.encode()) % len(GEM_POOL)])
        elif kind == "crystal":
            pool = GEM_POOL
            out[mid] = ("gem", GEM_POOL[zlib.crc32(mid.encode()) % len(GEM_POOL)])
        elif kind == "metal":
            pool = METAL_POOL
            out[mid] = ("metal", METAL_POOL[zlib.crc32(mid.encode()) % len(METAL_POOL)])
        elif kind == "wood":
            pool = WOOD_POOL
            out[mid] = ("plain", _nearest(mid, WOOD_POOL))
        else:
            pool = STONE_POOL
            out[mid] = ("plain", _nearest(mid, STONE_POOL))
        pools[mid] = pool
    _POOLS.clear()
    _POOLS.update(pools)
    return out


_POOLS: dict[str, tuple[str, ...]] = {}


def mixing(mid: str) -> tuple[str | None, str | None]:
    """(the second top mixed into its first, how), or (None, None): a second
    from the same pool (the nearest in colour after its first, for a pool
    chosen by colour), in two in three of the materials, by id."""
    way, first = table()[mid]
    others = [s for s in _POOLS.get(mid, ()) if s != first]
    if way == "self":  # a blend keeps its blend's second top, in patches as it had it
        return (others[0], "parts") if others else (None, None)
    h = zlib.crc32(mid.encode()) >> 8
    how = MIX_AS.get(mid, MIXES[h % len(MIXES)])
    if way == "metal":  # "Do the overlay with other metals too": every metal, as an overlay
        how = "overlay"
    if not others or how is None:
        return None, None
    if way == "gem" or (way == "metal" and first != ORE):
        second = others[(h >> 4) % len(others)]
    else:
        second = _nearest_of(mid, others)
    # a speckled second, or any gem's (recoloured to one hue, its patches
    # read as hard-edged puddles), goes over the first as an overlay
    soft = how == "parts" and (way == "gem" or second in SPECKLED)
    return second, ("overlay" if soft else how)


def _nearest_of(mid: str, pool: list[str]) -> str:
    want = variants._lab(variants._hex(look(mid)))[0]
    return min(pool, key=lambda s: float(np.linalg.norm(_colour(s) - want)))


def has(mid: str) -> bool:
    return mid in table()


def way(mid: str) -> str:
    return table()[mid][0]


def _new(mid: str) -> bool:
    """Whether mid's plain tops are turned and unlit (PILOT)."""
    return PILOT is None or mid in PILOT


def _source(mid: str, src: str) -> tuple[np.ndarray, np.ndarray]:
    """Plain top src and its height as material mid starts from them: turned
    its own way, its baked light and thin rims taken out
    (tools/slabs/reorient.py), for a material in PILOT; as simplified
    otherwise."""
    if not _new(mid):
        return simplify.top(src), simplify.height(src)
    top, height = reorient.turned(mid, src, variants.materials()[mid]["kind"])
    top = reorient.soften(reorient.unlit(top))
    return (_unband(top) if src in UNBAND else top), reorient.soften_height(height)


def _unband(top: np.ndarray) -> np.ndarray:
    """A top without its broad light: its lightness less a soft copy of
    itself (UNBAND_SIZE), round its median; its colour kept."""
    lab = rgb2lab(np.clip(top, 0, 1).astype(np.float64))
    L = lab[..., 0]
    lab[..., 0] = np.clip(float(np.median(L)) + L - cv2.GaussianBlur(L, (0, 0), UNBAND_SIZE * L.shape[1]), 2.0, 98.0)
    return np.clip(lab2rgb(lab), 0, 1).astype(np.float32)


def _unlit(top: np.ndarray, seed: int) -> np.ndarray:
    """A metal top grey, with its light band taken out: its lightness less
    a soft copy of itself (METAL_BAND), round its median, with a soft broad
    mottling (METAL_MOTTLE) so it is not flat."""
    lab = rgb2lab(np.clip(top, 0, 1).astype(np.float64))
    L = lab[..., 0]
    H, W = L.shape
    low = cv2.GaussianBlur(L, (0, 0), METAL_BAND * W)
    med = cv2.medianBlur(np.clip(L * 2.55, 0, 255).astype(np.uint8), METAL_FINE_PX).astype(np.float64) / 2.55
    fine = L - med  # its grain, without the steps between its flakes
    swell = cv2.GaussianBlur(med, (0, 0), METAL_SWELL_BLUR * W) - low  # its flakes, soft and low
    rng = np.random.default_rng(seed)
    n = cv2.GaussianBlur(rng.normal(0, 1, (H, W)), (0, 0), METAL_MOTTLE_SIZE * W)
    lab[..., 0] = np.clip(float(np.median(L)) + fine + METAL_SWELL * swell
                          + METAL_MOTTLE * n / max(float(n.std()), 1e-6), 2.0, 98.0)
    lab[..., 1:] = 0.0
    return np.clip(lab2rgb(lab), 0, 1).astype(np.float32)


@lru_cache(maxsize=None)
def look(mid: str) -> str:
    """The colour its top shows now, as hex: its median lightness, and its
    colourful parts' mean hue at their mean strength (halfway to how far
    their hues agree, so a rainbow is calmer than any one of its colours)."""
    top = before(mid)
    small = cv2.resize(top, (top.shape[1] // 4, top.shape[0] // 4), interpolation=cv2.INTER_AREA)
    lab = rgb2lab(np.clip(small, 0, 1).astype(np.float64)).reshape(-1, 3)
    C = np.hypot(lab[:, 1], lab[:, 2])
    w = C / max(float(C.sum()), 1e-6)
    a0, b0 = float((lab[:, 1] * w).sum()), float((lab[:, 2] * w).sum())
    strength = 0.5 * (float((C * w).sum()) + float(np.hypot(a0, b0)))
    h = np.arctan2(b0, a0)
    rgb = lab2rgb(np.array([[[float(np.median(lab[:, 0])), strength * np.cos(h), strength * np.sin(h)]]]))
    return "#" + "".join(f"{int(round(float(c) * 255)):02x}" for c in np.clip(rgb.reshape(3), 0, 1))


def _one(mid: str, src: str, metal: bool, view: dict) -> tuple[np.ndarray, np.ndarray]:
    """One plain top made into mid's: framed, unlit if a metal, recoloured."""
    colour = look(mid)
    top, height = _source(mid, src)
    if metal and src != ORE:
        top = _unlit(top, zlib.crc32(mid.encode()) & 0x7FFFFFFF)
    top = variants._frame(top, view)
    height = variants._frame(height, view)
    if metal:
        soft = cv2.GaussianBlur(height.astype(np.float32), (0, 0), METAL_SWELL_BLUR * height.shape[1])
        height = 0.5 + METAL_RELIEF * METAL_SWELL * (soft - float(np.median(soft)))
        top = variants._recolour(top, colour)
    else:
        near = float(np.linalg.norm(_colour(src) - variants._lab(variants._hex(colour))[0]))
        top = variants._recolour(top, colour, variants.NUDGE if near < variants.CLOSE else 1.0)
    return top.astype(np.float32), height.astype(np.float32)


AS_DRAWN = {"flip_x": False, "flip_z": False, "zoom": 1.0, "u": 0.0, "v": 0.0}


def _plain(mid: str, src: str, metal: bool) -> tuple[np.ndarray, np.ndarray]:
    # a drawn material made from its own top keeps its size (no crop)
    view = AS_DRAWN if table()[mid] == ("self", mid) else simplify2._view(mid)
    top, height = _one(mid, src, metal, view)
    second, how = mixing(mid)
    if second is not None:
        tb, hb = _one(mid, second, metal, gems.second_view(view))
        top, height = gems.mix(top, height, tb, hb, how, zlib.crc32(mid.encode()) & 0x7FFFFFFF)
    if metal and src != ORE:
        seed = zlib.crc32(mid.encode()) & 0x7FFFFFFF
        tb, hb = _one(mid, METAL_TEXTURE[seed % len(METAL_TEXTURE)], False, gems.second_view(view))
        tb = np.repeat(tb.mean(axis=2, keepdims=True), 3, axis=2)  # its light, not its rust
        top, height = gems.mix(top, height, tb, hb, "overlay", seed, METAL_TEXTURE_STRENGTH, METAL_TEXTURE_FINE)
    return np.clip(top, 0, 1).astype(np.float32), np.clip(height, 0, 1).astype(np.float32)


_MADE: dict[str, tuple[np.ndarray, np.ndarray, np.ndarray | None]] = {}


def made(mid: str) -> tuple[np.ndarray, np.ndarray, np.ndarray | None]:
    """(top, height 0..1, roughness or None), the same size as simplify.top;
    roughness only for a gem (the slab keeps its own otherwise)."""
    if mid not in _MADE:
        w, src = table()[mid]
        if w == "gem":
            extra = {k: v for word, o in GEM_BY_WORD.items() if word in "".join(_words(mid)) for k, v in o.items()}
            second, how = mixing(mid)
            _MADE[mid] = gems.transform(mid, src, look(mid), second, how, load=lambda s: _source(mid, s), **extra)
        else:
            top, height = _plain(mid, src, w == "metal")
            _MADE[mid] = (top, height, None)
    return _MADE[mid]


def top(mid: str) -> np.ndarray:
    return made(mid)[0]


def height(mid: str) -> np.ndarray:
    return made(mid)[1]


def roughness(mid: str) -> np.ndarray | None:
    return made(mid)[2]


def before(mid: str) -> np.ndarray:
    """The top it had before (what the slab painter used)."""
    if simplify2.has(mid):
        return simplify2.top(mid)
    return simplify.top(mid)


def review(ids: list[str], path: Path, width: int = 300, cols: int = 4) -> None:
    """Before and after, side by side, `cols` pairs a row."""
    from PIL import Image, ImageDraw, ImageFont

    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 17)
    cells = []
    for mid in ids:
        a, b = before(mid), top(mid)
        hh = int(round(width * a.shape[0] / a.shape[1]))
        pair = [Image.fromarray((np.clip(x, 0, 1) * 255).astype(np.uint8)).resize((width, hh), Image.LANCZOS)
                for x in (a, b)]
        cell = Image.new("RGB", (2 * width + 6, hh + 26), (16, 14, 18))
        w, src = table()[mid]
        second, how = mixing(mid)
        if second is not None:
            src = f"{src} {'+' if how == 'parts' else '/'} {second}"
        ImageDraw.Draw(cell).text((3, 3), f"{variants.materials()[mid]['name']}  ->  {w} < {src}",
                                  fill=(232, 228, 220), font=font)
        cell.paste(pair[0], (0, 26))
        cell.paste(pair[1], (width + 6, 26))
        cells.append(cell)
    cw, ch = cells[0].width + 14, max(c.height for c in cells) + 8
    rows = (len(cells) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cw, rows * ch), (16, 14, 18))
    for i, c in enumerate(cells):
        sheet.paste(c, ((i % cols) * cw, (i // cols) * ch))
    sheet.save(path)
    print("review:", path)


if __name__ == "__main__":
    OUT = HERE / "out"
    OUT.mkdir(exist_ok=True)
    ids = sys.argv[1:] or list(table())
    for k in range(0, len(ids), 48):
        review(ids[k:k + 48], OUT / f"remake_review{k // 48 + 1:02d}.png")
