#!/usr/bin/env python3
"""A second, plainer pass over the slabs that have a picture on them, and
the busiest pictures replaced by plain tops.

Requests: "Do a second simplification pass on all these ones. Remove
clockwork brass, primordial ruby, sphinxstone, timeworn relic textures and
any of its recolors/modification ones instead, and replace them with a
recolor of a simpler, fitting one", then "Do it for Threshold Stone's
griffin, Ancient Wood's mushrooms, Galaxy Bonsai and First Tick's clock
ones too", "Drakefire ones too" and "The normal brick can keep its brick
texture, just its variations change" and "Replave witchwood ones as
well". Then "Replace zodiac stone, nectarwood, sealstone, sunstone,
starstone,solstice stone, songwood, heartwood, memory wood, and every one in
the images except amber with recolors of simpler ones" (the images: the
first two before/after sheets of the second pass). "These ones" are the materials shown
in the four galleries of slabs with a picture on them (creatures, insects
and fossils; mushrooms and flowers; leaves, berries and lanterns;
carvings, clocks, suns and stars).

REPLACE  a material whose picture goes, with every material made from
         that picture (its drawn original, its recolours and the blends
         that carry it: tools/slabs/variants.json), now wears a plain
         drawn top that suits its name, recoloured onto its own colour the
         way a variant is (variants._recolour; only nudged toward it when
         the colours are close already), flipped and framed by its own
         view. It is made from the plain top's simplified top and height
         (simplify.top, simplify.height), so it is as calm as every other
         slab, and it has no one-off feature for its cube to centre.
SECOND   the materials with a picture on them (and the near copies of
         them), each simplified once more: simplify's steps run again on
         its simplified top with SECOND_SETTINGS over its kind's, the
         picture included this time (the first pass kept a one-off
         picture, sheet70.ONCE, as drawn), so its shapes are flatter
         inside, its small bits fewer and its colours calmer, while its
         outlines stay where they are drawn.

The slab painter (tools/maps/sheetpaint.py) takes a material's top and
height from here when has() says so; its cube (tools/slabs/cubepaint.py)
is cut from the painted slab, and its hammer parts wear the slab's own
look. Nothing here changes simplify.py, variants.json, mend.py or
sheet70.py, so no other material's cached top is made again.

    python3 tools/slabs/simplify2.py [ids]   # tools/slabs/out/simple2_review.png (before/after tops)
"""

from __future__ import annotations

import sys
import zlib
from pathlib import Path

import cv2
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import sheet70  # noqa: E402
import simplify  # noqa: E402
import variants  # noqa: E402

# material -> the plain drawn top it now wears (recoloured onto its colour)
REPLACE: dict[str, str] = {
    # clockwork brass's gears are clockbrass's top: every material wearing it
    "clockbrass": "bronze",
    "clockworkbrass": "brass",
    "lanternbrass": "gold",
    "trumpetbrass": "gold",
    "clockspringbrass": "brass",
    "memorycoral": "coral",  # coral with gear patches: the coral alone
    # primordial ruby's brick wall is brick's top: its recolours go, brick
    # itself keeps it ("The normal brick can keep its brick texture, just its
    # variations change")
    "sanctumstone": "soapstone",
    "primordialruby": "rosequartz",
    # sphinxstone's carved sphinx, and threshold stone's griffin (made from it)
    "sphinxstone": "sandstone",
    "thresholdstone": "concrete",
    "shrinealabaster": "marble",
    # timeworn relic's ruined clock, and first tick's (made from it)
    "timewornrelic": "stone",
    "ruinstone": "limestone",
    "firsttick": "quartz",
    # ancient wood's mushrooms
    "ancientwood": "oak",
    "yesterwood": "oak",
    "foreverwood": "balsa",
    "eternalember": "basalt",
    "strataofages": "sandstone",
    "chronomothwing": "feather",
    # galaxy bonsai's mushrooms (witchwood's, blended), and witchwood's own
    # with its recolours ("Replave witchwood ones as well")
    "galaxybonsai": "ebonwood",
    "witchwood": "ebonwood",
    "purpleheart": "oak",
    "everspore": "balsa",
    # drakefire's dragon
    "drakefire": "brimstone",
    "seraphflame": "terracotta",
    # every slab on the first two second-pass sheets but amber, and the nine
    # named from the third; light woods go to balsa, middling ones to oak,
    # dark ones to ebonwood, hides to leather or hide, plumes and wings to
    # feather, silks to windstone's flowing folds, glass to seaglass,
    # aquamarine or hailstone, ambers and suns to topaz, rose quartz or
    # quartz, pale stones to marble, limestone or soapstone, dark starry ones
    # to slate or basalt
    "timelessamber": "topaz",
    "fireflyamber": "rosequartz",
    "moonmoth": "feather",
    "fairywood": "oak",
    "funguswood": "ebonwood",
    "primevalmoss": "fur",  # a deep green pile, like moss
    "spiritglass": "seaglass",
    "peacockplume": "feather",
    "fateweaversilk": "windstone",
    "krakenhide": "leather",
    "fossil": "limestone",
    "seraphmarble": "marble",
    "dreamroot": "oak",
    "nightmarehide": "leather",
    "blossomwood": "balsa",
    "wisteriabough": "oak",
    "cherrywood": "oak",
    "sunspotmaple": "balsa",
    "thornwood": "oak",
    "druidstone": "mossstone",
    "slumberwood": "balsa",
    "faeglass": "aquamarine",
    "spellwood": "ebonwood",
    "thunderoak": "oak",
    "multiversemaple": "balsa",
    "autumnwood": "oak",
    "soulmaple": "balsa",
    "rowanwood": "oak",
    "aeonsequoia": "oak",
    "lanternwood": "ebonwood",
    "starfallcedar": "oak",
    "rootwood": "oak",
    "vinewood": "oak",
    "sacredolive": "balsa",
    "willow": "balsa",
    "oasispalm": "balsa",
    "goldenbough": "oak",
    "icemoonfir": "balsa",
    "everbranch": "oak",
    "zodiacstone": "slate",
    "nectarwood": "balsa",
    "sealstone": "soapstone",
    "sunstone": "quartz",
    "starstone": "slate",
    "solsticestone": "sandstone",
    "songwood": "balsa",
    "heartwood": "oak",
    "memorywood": "balsa",
    # and the materials made from those pictures (their recolours,
    # variations and blends: variants.json), or the same pictures would stay
    "constellation": "basalt",  # zodiac stone's
    "sunspotstone": "terracotta",  # solstice stone's
    "strawberrymoon": "eggshell",  # solstice stone's
    "wishingstar": "pearl",  # sunstone's
    "galacticcore": "topaz",  # sunstone's
    "starwell": "basalt",  # starstone's
    "starcrown": "slate",  # starstone's
    "axiomstone": "marble",  # sealstone's
    "redplanetrock": "dunestone",  # fossil stone's
    "zenithstone": "hailstone",  # fae glass's
    "angeltear": "hailstone",  # fae glass's
    "zenithglass": "seaglass",  # fae glass's
    "infinitum": "rosequartz",  # fae glass's
    "phantomberyl": "aquamarine",  # spirit glass's
    "ghosttear": "seaglass",  # spirit glass's
    "lullabywillow": "balsa",  # willow's
    "nebulawillow": "balsa",  # willow's
    "meteormangrove": "oak",  # songwood's
    "glowwormoak": "oak",  # thunder oak's
    "crossroadsoak": "oak",  # thunder oak's
    "lotuswood": "balsa",  # spellwood's
    "paradisesilk": "windstone",  # kraken hide's
    "dreamsheepwool": "fur",  # feather and dreamroot: a wool
    "starlingplume": "feather",  # kraken hide and asteroid iron
    "skysteedhide": "hide",  # peacock plume and cloudstone
    "ghostroot": "balsa",  # wisteria bough and spirit stone
    "olivinemeteor": "iron",  # meteorite and spellwood
}

# the slabs with a picture on them still kept, each simplified once more:
# amber, the user's one exception, and the third sheet's unnamed ones
SECOND: tuple[str, ...] = (
    # amber, not replaced ("except amber")
    "amber",
    # leaves (mist willow: willow's, recoloured; not on the first two sheets)
    "mistwillow",
    # carvings, clocks, suns and stars
    "runestone", "wardiron", "whispersteel", "voidstone", "whirlpoolstone", "wyrmpearl", "oathsteel",
)

# the second pass, over each kind's settings (simplify.KIND): specks up to
# 5 px taken out, its shapes smoothed flat again across their weaker inner
# edges (edge 0.45: only a picture's outlines keep the two sides apart) with
# a fifth of the grain mixed back, its seams mostly let go, its light and
# colour calmed a little more; less wobble, so a picture's outline is not
# pushed about twice. *call*: picked on before/after sheets between a gentler
# pass (edge 0.25, detail 0.3: Zodiac Stone and Peacock Plume barely
# changed) and a stronger one (speck 7, edge 0.6, detail 0.12: Amber's
# insect all but gone)
SECOND_SETTINGS: dict[str, float] = {
    "speck": 5,
    "wobble": 1.0,
    "smooth": 80.0,
    "edge": 0.45,
    "detail": 0.2,
    "keep": 0.5,
    "break": 0.5,
    "fill": 0.8,
    "flat": 0.6,
    "calm": 0.82,
    "tint": 0.88,
}

CACHE = sheet70.CACHE
OUT = HERE / "out"
_MADE: dict[str, tuple[np.ndarray, np.ndarray]] = {}


def replaced(mid: str) -> bool:
    return mid in REPLACE


def has(mid: str) -> bool:
    return mid in REPLACE or mid in SECOND


def _view(mid: str) -> dict:
    """Its flip and crop: a variant keeps the one it had, any other is
    given one from its id, as variants.choose gives one."""
    if variants.planned(mid):
        return variants.plan()[mid]["view"]
    h = zlib.crc32(mid.encode())
    z0, z1 = variants.ZOOM
    return {"flip_x": bool(h & 1), "flip_z": bool(h & 2),
            "zoom": round(z0 + (z1 - z0) * ((h >> 3) % 97) / 96, 3),
            "u": round(((h >> 10) % 89) / 88, 3), "v": round(((h >> 17) % 83) / 82, 3)}


def _replace(mid: str) -> tuple[np.ndarray, np.ndarray]:
    src = REPLACE[mid]
    colour = variants.materials()[mid]["color"]
    view = _view(mid)
    top = variants._frame(simplify.top(src), view)
    height = variants._frame(simplify.height(src), view)
    small = cv2.resize(top, (top.shape[1] // 4, top.shape[0] // 4), interpolation=cv2.INTER_AREA)
    near = float(np.linalg.norm(np.median(variants._lab(small), axis=0) - variants._lab(variants._hex(colour))[0]))
    top = variants._recolour(top, colour, variants.NUDGE if near < variants.CLOSE else 1.0)
    return np.clip(top, 0, 1).astype(np.float32), np.clip(height, 0, 1).astype(np.float32)


def _second(mid: str) -> tuple[np.ndarray, np.ndarray]:
    before = simplify.top(mid)
    _, kept1 = simplify._made(mid)
    own = simplify.SIMPLE.get(mid)
    simplify.SIMPLE[mid] = {**(own or {}), **SECOND_SETTINGS}
    try:
        img, kept2 = simplify._simplify(mid, before)
    finally:
        if own is None:
            del simplify.SIMPLE[mid]
        else:
            simplify.SIMPLE[mid] = own
    kept = np.minimum(kept1, kept2)
    # its height as simplify.height makes one, from the new top
    h = cv2.GaussianBlur(sheet70.height(mid, img), (0, 0), simplify.SOFT * img.shape[0] / sheet70.DEPTH_PX)
    low = simplify.RELIEF_FADED + (1 - simplify.RELIEF_FADED) * kept
    h = 0.5 + simplify._setting(mid, "relief", simplify.RELIEF) * low * (h - float(np.median(h)))
    return img.astype(np.float32), np.clip(h, 0, 1).astype(np.float32)


def _stamp(mid: str) -> float:
    base = REPLACE.get(mid, mid)
    files = [Path(__file__), CACHE / f"simple_{base}.png", CACHE / f"simple_{base}_kept.png"]
    return max(f.stat().st_mtime for f in files if f.exists())


def _made(mid: str) -> tuple[np.ndarray, np.ndarray]:
    """(top, height), cached in sheet_cache/simple2_<id>.png (16-bit colour)
    and simple2_<id>_h.png (16-bit)."""
    if mid in _MADE:
        return _MADE[mid]
    tp, hp = CACHE / f"simple2_{mid}.png", CACHE / f"simple2_{mid}_h.png"
    if tp.exists() and hp.exists() and min(tp.stat().st_mtime, hp.stat().st_mtime) > _stamp(mid):
        bgr = cv2.imread(str(tp), cv2.IMREAD_UNCHANGED)
        h = cv2.imread(str(hp), cv2.IMREAD_UNCHANGED).astype(np.float32) / 65535.0
        _MADE[mid] = ((bgr[..., ::-1].astype(np.float32) / 65535.0).copy(), h)
        return _MADE[mid]
    top, h = _replace(mid) if mid in REPLACE else _second(mid)
    CACHE.mkdir(parents=True, exist_ok=True)
    cv2.imwrite(str(tp), (np.clip(top, 0, 1) * 65535).round().astype(np.uint16)[..., ::-1])
    cv2.imwrite(str(hp), (np.clip(h, 0, 1) * 65535).round().astype(np.uint16))
    _MADE[mid] = (top, h)
    return _MADE[mid]


def top(mid: str) -> np.ndarray:
    """Its top, the same size as simplify.top."""
    return _made(mid)[0]


def height(mid: str) -> np.ndarray:
    """Its height map (0..1), as simplify.height gives one."""
    return _made(mid)[1]


def review(ids: list[str], path: Path, width: int = 560) -> None:
    """Before (the first pass's top) and after, side by side, a row each."""
    from PIL import Image, ImageDraw, ImageFont

    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 15)
    rows = []
    for mid in ids:
        a, b = simplify.top(mid), top(mid)
        h = int(round(width * a.shape[0] / a.shape[1]))
        pair = [Image.fromarray((np.clip(x, 0, 1) * 255).astype(np.uint8)).resize((width, h), Image.LANCZOS)
                for x in (a, b)]
        row = Image.new("RGB", (2 * width + 12, h + 22), (16, 14, 18))
        d = ImageDraw.Draw(row)
        what = f"replaced: {REPLACE[mid]}, recoloured" if mid in REPLACE else "second pass"
        d.text((4, 2), f"{mid}: before", fill=(230, 226, 218), font=font)
        d.text((width + 16, 2), f"after ({what})", fill=(230, 226, 218), font=font)
        row.paste(pair[0], (0, 22))
        row.paste(pair[1], (width + 12, 22))
        rows.append(row)
    sheet = Image.new("RGB", (rows[0].width, sum(r.height for r in rows)), (16, 14, 18))
    y = 0
    for r in rows:
        sheet.paste(r, (0, y))
        y += r.height
    sheet.save(path)
    print("review:", path)


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    review(sys.argv[1:] or list(REPLACE), OUT / "simple2_review.png")
