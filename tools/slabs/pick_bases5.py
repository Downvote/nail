#!/usr/bin/env python3
"""Picks the base slab each of the 700 materials past 1 in 100 billion
(tools/add_materials5.py) is recoloured from, and writes them into
derived.json for derive_looks.py.

    python3 tools/slabs/pick_bases5.py           # picks and writes derived.json
    python3 tools/slabs/pick_bases5.py --check   # only prints the pool and picks

Request: "make it up to 1 in 100 trillion, make sure not to get any
materials that might get me restricted again". Roblox flagged one slab
image for "Sexual Content": flesh tones with reddish ovals in slits,
repeated over the cube (see docs/expansion.md, "A slab image flagged by
Roblox"). So every base here is *calm*, by measure and by rule:

- only Meshy slabs fitted at their own shape (fit.json mode "shape"), never
  a recolour, a boss's, or one held back (left_out);
- none of the flagged or replaced slabs, nor the ones their replacements
  were tried on and dropped, nor the removed materials (RISKY, REMOVED);
- none that glows (slabs.json strength): no light pools;
- of the rest, only those in ALLOW: *call*, picked by eye from contact
  sheets of every eligible top in each family, sorted by edge energy (how
  much the clean top's brightness changes from pixel to pixel, after a
  light blur, inside its bevel bands). Left out: anything with ovals,
  rings, pits, holes, craters, drops or knots; slits or almond shapes;
  folds or wrinkles; cream, bone, egg, shell, pink or peach tops; spirals
  and fur or petals radiating from a centre; blurry blocky tops (they
  read as smudges); icons and pictures. After the first paint, also
  snowglobe, motherstorm and emperorstorm: tinted warm (embers, magma),
  their folds, blobs and veins read as flesh; whispernebula, whose soft
  shape reads as a face in profile; and krakenhide, dark wrinkled hide
  drawn to a point. And no pink or magenta material on the two soft-blob
  bases left in (COOL_ONLY): pink on big soft folds leans the wrong way. Kept: plain stone, grain, brushed
  metal, cut-gem facets, feathers, fabric, moss, ice, cloud and sky.

Each new material then takes, in its family, the pool base whose clean
top's median colour is nearest its own (CIE Lab, chroma weighted half), so
the recolour moves the paint as little as possible, and no base is used
more than one past an even share, so the 700 aren't all the same few
slabs.
*Call*: the pick is only a first cut; every result is then screened by
eye (tools/slabs/screen5.py) before anything is uploaded.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE.parent / "maps"))

from add_materials3 import existing, lab  # noqa: E402
from removed import REMOVED  # noqa: E402

SHAPE = ROOT / "assets" / "maps" / "meshy_slabs_shape"
DERIVED = HERE / "derived.json"
PLAN = HERE / "new5.json"
SLABS_JSON = ROOT / "assets" / "maps" / "slabs" / "slabs.json"
# per family, by eye (see above)
ALLOW = {
    "stone": """thelastquarry firststone wordlessobelisk axiomstone whispergranite unspokenslate regolith
        marble lodestone hushstone spiritcairn skystairslate mistslate ruinstone obsidian covenantslate
        soleobsidian pillowstone lonepeakgranite coronationslate concrete altargranite fateflint soapstone
        ghostmarble blankslate""",
    "wood": """abysssequoia fatewood secretgroveelm thenexttree cherrywood hexbark aeonoak outwood elsewhereelm
        palmwood heartwoodprime ebonwood willow royalmahogany songwood unrepeatedelm hourglassbamboo
        palacewalnut driftwood standardpine farsidewillow allseasonmaple cloudcedar craterwood sunspotmaple
        mumblewood horizonteak empresscherry""",
    "metal": """edgeforgediron unspeakableiron adamantite soleanviliron mithril angelsilver aegisplate kingsplatinum
        murmurtin primeiron elsewheresilver meteornickel platinum miragecopper gold mainspringsilver soulsteel
        titanium nickelsilver pewter obsidianmetal brass wishingcopper clockspringbrass bellbronze bismuth
        mistsilver meteorite futuresilver ghostiron paradoxiron coldforgeiron castiron farsidesteel
        skyspanalloy unmixedmetal steel crescentsilver mobiussteel""",
    "gem": """blankdiamond finalfacet coronationruby royalamethyst emerald farsideemerald ghostquartz seaglass
        taletellerjade tanzanite quartz elsewheretopaz edenjade clearcrystal darklightdiamond midnightgarnet
        seerssphere phantomberyl aquamarine farlighttopaz insideoutgeode malachite crownruby softsapphire
        allcolourtourmaline peridot bottomlessruby sapphire horizonaquamarine amethyst topaz momentgarnet
        beyondruby wideseasapphire starlesssapphire signetgarnet tourmaline clearjet""",
    "organic": """gossamer beyondbloom hiddenwing skysteedhide dawnscarab prophetravenfeather nextseed dovedown
        outermothwing sunwheelbeetle ghostmothwing peacockregalia thronevelvet primevalmoss firstbeetleshell
        swanqueendown albatrossplume hushowlplume feather endlesseelskin""",
    "elemental": """hushfallsnow royalthunder unwrittentide finalwind starlessrain holysnow elsewherewind inkrain
        coldfire worldwidesnow oceanofoceans onewind fogbank stillwind outerflame farsidefrost zephyrstone
        hailstone mistfrost crownfire overheadriver cloudstone froststone
        ice whirlpoolstone""",
    "cosmic": """darkmatterslab secretplanet laststarstanding unchartedplanet brightdarkness elsewheremoon
        namelessmoon sunspotstone heartstar cosmichorizon edgeofeverything tektite outeruniverse
        backwardcomet seedstar primeplanet moonthrone superclustershard hushcomet galaxycrown lightyearstone
        cometice limbodust moondust skyglass futuregalaxy""",
}
ALLOW = {fam: set(v.split()) for fam, v in ALLOW.items()}
# soft blobs and folds: fine in cool colours, not in pink or magenta
COOL_ONLY = {"unchartedplanet", "lonepeakgranite"}


def pinkish(hexc: str) -> bool:
    import colorsys

    r, g, b = (int(hexc[i : i + 2], 16) / 255 for i in (1, 3, 5))
    h, s, _ = colorsys.rgb_to_hsv(r, g, b)
    return s >= 0.03 and (h * 360 >= 285 or h * 360 <= 15)

# flagged, replaced, and the replacement bases tried and dropped
RISKY = {
    "pitlesspeachstone", "namelesscoral", "fablefur", "secretshell", "horizonfire", "storyegg",
    "foxspiritfur", "wyrmpearl", "bigbangember", "eggshell", "slate", "starriversilt",
}


def stem(name: str) -> str:
    return "Slab" + name[0].upper() + name[1:]


def top(mid: str, inner: list[int]) -> np.ndarray:
    im = Image.open(SHAPE / "clean" / f"{stem(mid)}_Color.png").convert("RGB")
    x0, y0, x1, y1 = inner
    im = im.crop((x0, y0, x1, y1))
    im.thumbnail((256, 256))
    return np.asarray(im, dtype=np.float64) / 255.0


def energy(rgb: np.ndarray) -> float:
    g = Image.fromarray(np.uint8(np.clip(rgb.mean(axis=2) * 255, 0, 255))).filter(ImageFilter.GaussianBlur(1.2))
    a = np.asarray(g, dtype=np.float64) / 255.0
    return float(np.abs(np.diff(a, axis=0)).mean() + np.abs(np.diff(a, axis=1)).mean())


def median_hex(rgb: np.ndarray) -> str:
    m = np.median(rgb.reshape(-1, 3), axis=0)
    return "#%02X%02X%02X" % tuple(int(round(v * 255)) for v in m)


def dist(a: str, b: str) -> float:
    la, aa, ba = lab(a)
    lb, ab, bb = lab(b)
    return float(((la - lb) ** 2 + 0.25 * ((aa - ab) ** 2 + (ba - bb) ** 2)) ** 0.5)


def pool(have: dict[str, dict]) -> dict[str, list[tuple[str, float, str]]]:
    """Per family: (base, edge energy, median colour), calmest first."""
    fits = json.loads((SHAPE / "fit.json").read_text())
    glow = json.loads(SLABS_JSON.read_text())
    derived = json.loads(DERIVED.read_text())
    byfam: dict[str, list[tuple[str, float, str]]] = {}
    for mid, f in fits.items():
        m = have.get(mid)
        if (
            not m or m.get("boss") or f.get("mode") != "shape" or "inner" not in f or f.get("left_out")
            or f.get("derived_from") or mid in derived or mid in RISKY or mid in REMOVED
            or float(glow.get(mid, {}).get("strength", 0)) > 0
        ):
            continue
        rgb = top(mid, f["inner"])
        byfam.setdefault(m["family"], []).append((mid, energy(rgb), median_hex(rgb)))
    out = {}
    for fam, rows in byfam.items():
        rows.sort(key=lambda r: r[1])
        out[fam] = [r for r in rows if r[0] in ALLOW[fam]]
        missing = ALLOW[fam] - {r[0] for r in rows}
        assert not missing, (fam, missing)
    return out


def main() -> None:
    have, _, _ = existing()
    plan = json.loads(PLAN.read_text())
    pools = pool(have)
    used: dict[str, int] = {}
    picks: dict[str, str] = {}
    for r in plan:
        rows = pools[r["family"]]
        # every base used about as often: no more than one past an even share
        uses = -(-sum(1 for p in plan if p["family"] == r["family"]) // len(rows)) + 1
        free = [
            b for b in rows if used.get(b[0], 0) < uses and not (b[0] in COOL_ONLY and pinkish(r["color"]))
        ]
        base = min(free, key=lambda b: (dist(b[2], r["color"]), b[0]))[0]
        used[base] = used.get(base, 0) + 1
        picks[r["id"]] = base
    for fam, rows in sorted(pools.items()):
        print(f"{fam:10s} pool {len(rows):3d}, edge energy {rows[0][1]:.4f}..{rows[-1][1]:.4f}, "
              f"used {sum(1 for b in rows if used.get(b[0]))}")
    if "--check" in sys.argv:
        return
    derived = json.loads(DERIVED.read_text())
    derived.update(picks)
    DERIVED.write_text(json.dumps(derived, indent=1) + "\n")
    print(f"{len(picks)} picks into derived.json ({len(set(picks.values()))} bases)")


if __name__ == "__main__":
    main()
