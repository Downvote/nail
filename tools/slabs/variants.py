#!/usr/bin/env python3
"""Tops for the materials the 70-sheet set does not draw (yet), made from
the ones it does.

Request: "For the rest of the materials that dont have updated textures,
make them variation/recolors/combinations of the 250 i sent".

Each such material is matched to the drawn tops (tools/slabs/sheet70.py)
by what its name says (THEMES: fire, frost, moon, rune, bone, gold...), its
impact kind and family, and its colour, each drawn top used by only a few,
and one with an emblem (its ONCE marks: a sigil, a crest, a clock) by fewer
still, so no picture turns up again and again. Then its top is one of:

  variation  the drawn top flipped and framed afresh, its hues nudged
             toward the material's colour (when that is close already);
  recolour   the same, and recoloured onto the material's colour, its
             light and dark kept and its other colours turned with it
             (tools/maps/derived.py's recolour);
  blend      for a name with two themes the one top does not both have
             (Frozen Flame: frost and fire), two plain tops (no emblem)
             mixed in broad soft-edged patches, the first recoloured, the
             second keeping its own colours.

Its height map is its source's (sheet70.height) framed and mixed the same
way, so the relief stays the drawn material's even where its colour is new.

The plan (which tops, how) is kept in variants.json, so a material keeps
its look when more sheets come: `--plan` only adds the materials it lacks
and drops the ones a sheet now draws.

    python3 tools/slabs/variants.py --plan           # variants.json
    python3 tools/slabs/variants.py                  # review sheets, out/var_review<N>.png
    python3 tools/slabs/variants.py ghostbirch ...   # some
"""

from __future__ import annotations

import json
import re
import sys
import zlib
from functools import lru_cache
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE.parent / "maps"))
import sheet70  # noqa: E402
from recolour import GREY, HUED  # noqa: E402
from skimage.color import lab2rgb, rgb2lab  # noqa: E402

PLAN = HERE / "variants.json"
CACHE = sheet70.CACHE

# theme -> the words (whole words of a name, lower case) that call for it
THEMES = {
    "fire": "fire flame flames ember embers blaze blazing lava magma molten inferno burn burning hearth "
            "prominence plasma flare firefly stillfire godhearth mastfire",
    "sun": "sun solar sunbeam sunspot sunshine dawn daybreak sundial solstice sunshrine sunwheel suncrown "
           "dawnstar dawnwood dawnsilver afterglow",
    "ice": "ice frost frozen snow snowglobe hail glacier absolute boreal icemoon fir mistfrost dreamsnow "
           "nitrogen coma",
    "storm": "storm thunder thunderorb lightning bolt boltforged ion tempest spark fulgurite wrathcloud "
             "magnetar",
    "sky": "sky cloud clouds cloudmarble nimbus heaven fog fogbank mist zephyr gale wind firstwind "
           "skystair skyriver skypine skywhale skysteed rainbow moonbow glory",
    "water": "ocean sea tide moontide rain river lake dew dewlight fountain wave shower sunshower",
    "moon": "moon moons lunar crescent mare moonlet moonsilver moonvine moonmoth moontide",
    "star": "star stars starlight starlit starfall starbirch starsilk starjelly starling starwhale starwell celestial "
            "starcrown starsign stardust comet meteor asteroid nova supernova kilonova pulsar quasar dwarf "
            "giant protostar binary constellation wishing wishlight",
    "void": "void nebula galaxy galactic cosmic astral wormhole black hole dark matter abyssal eclipse rift midnight chaos "
            "singularity universe multiverse spacetime hyperspace dimension firmament aether etherglass "
            "empyrean worldseam infinitum",
    "spirit": "ghost ghostly spirit wisp wispwood wisplantern wraith phantom haunt hauntwood soul soulfire "
              "banshee veil veilwood veilscry gloam gloamsteel gloamstone hush hushstone silence limbo echo "
              "whisper whispersteel",
    "dream": "dream dreams dreamsheep dreamfleece dreamcomet dreamchalk dreamgate slumber lullaby reverie "
             "daydream lucid nightmare pillowstone mirage illusion",
    "holy": "angel angelsilver seraph cherub halo holy blessed heaven temple shrine sacred altar sanctum "
            "votive hymnal psalm choir grail god godforge godseye miracle paradise eden edenwood divine "
            "covenant prophet reliquary throne thronestone crown pearlgate",
    "arcane": "rune arcane sigil hex hexbark magus ward wardsteel alchemy oracle scrying leystone glyph "
              "spell witch enchanted seal oath aegis mystic omen",
    "time": "time timeless clock clockwork clockring clockspring clockheart hour hourglass pendulum chrono "
            "chronomoth aeon eternal eternity ever evermore forever foreverwood everspore everbranch "
            "neverrust yesterwood memory memorywood moment tick paradox infinity omega ages timestream "
            "paused ruin ruins ruinstone ancient",
    "machine": "gear gearplate machine orrery carbon fiber hull foil chain rattlechain spring music box "
               "bell bellbronze trumpet censer mobius alien neutronium",
    "plant": "moss vine root rootwood blossom blossomwood flower flowerstone lotus lotuswood olive leaf "
             "seed bough branch fungus funguswood mushroom mushroomwood spore thorn thornwood bonsai "
             "banyan sequoia nectarwood manna",
    "bone": "bone wishbone wraithbone antler horn relic skull",
    "beast": "hide fur fleece wool down plume feather wing silk gossamer scale shell eggshell egg conch "
             "nautilus beetle scarab moth eel whale spider tardigrade owl dove fox foxspirit jelly "
             "starjelly ghostjelly slime",
    "honey": "honey honeycomb comb amber ambrosia",
    "coral": "coral reef",
    "dragon": "dragon dragonscale wyrm wyrmeye serpent ouroboros drake",
    "blood": "blood crimson",
    "earth": "basalt granite marble slate alabaster chalk breccia regolith geode thunderegg rock rubble "
             "dust sand silt loam clay bedrock strata monolith tablet cornerstone cairn pillar golem "
             "lodestone lodestar impact planet tektite fossil petrified",
    "gold": "gold golden electrum gilded",
}
# drawn tops whose look carries a theme their name does not say
SOURCE_THEMES = {
    "skyglass": "sky", "lunar": "moon", "cloudstone": "sky", "everfrost": "ice", "frostheart": "ice",
    "whirlpoolstone": "water", "maelstrom": "water", "sirentear": "water", "drakefire": "dragon fire",
    "manticorespine": "bone", "krakenhide": "beast water", "wyrmpearl": "dragon", "hoardgold": "gold",
    "aurumalloy": "gold", "sunkenbronze": "water", "timewornrelic": "time", "zodiacstone": "star",
    "solsticestone": "sun moon", "starlite": "star", "molten": "fire", "meteor": "star",
    "abyssalstone": "void", "faeglass": "plant", "fairywood": "plant", "goldenwood": "gold plant",
    "dreamroot": "dream plant", "witchwood": "arcane plant", "spellwood": "arcane plant",
    "sphinxstone": "holy", "crownruby": "holy", "oathsteel": "holy", "sealstone": "arcane",
    "illusionstone": "dream", "unicornhorn": "holy", "luminite": "holy", "prism": "dream",
}
# a word that names the stuff itself (a gem, a metal, a rock, a tree), worth
# more than a theme when a drawn top is that stuff
STUFF = set(
    "ruby sapphire emerald garnet topaz opal quartz beryl spinel diamond amethyst agate jade zircon peridot "
    "onyx celestite crystal prism pearl gold silver copper bronze brass iron steel pewter nickel platinum "
    "electrum obsidian marble granite basalt slate alabaster chalk geode amber coral bone pine oak maple "
    "willow birch cedar ebony ash bamboo palm olive sequoia fir mangrove".split()
)

W_THEME = 3.0  # a theme the material and the top share
W_STUFF = 5.0  # the stuff itself shared (Star Sapphire and sapphire)
W_KIND = 4.0  # the same impact kind (a metal's top looks metal)
W_FAMILY = 1.0
W_COLOUR = 1.0 / 22.0  # per unit of Lab distance between colours
W_USED = 2.0  # per material already made from that top
MOST = 5  # and at most this many from one
EMBLEM = 1.5  # less for a top with an emblem...
EMBLEM_MOST = 2  # ...and at most this many materials from one
CLOSE = 16.0  # Lab distance under which the colour is only nudged (a variation)
NUDGE = 0.45  # how far a variation's colour goes toward the material's
BLEND_SHARE = 0.38  # of the top: the second top's patches in a blend
BLEND_SIZE = 0.16  # of the top's depth (sigma): how broad the patches are
BLEND_EDGE = 0.06  # how soft their edges (of the noise's spread)
BLEND_KEEP = 0.25  # how far the second top's colours go toward the material's anyway
BLEND_FOLLOW = 1.2  # how much the patches keep to the first top's hollows (noise spreads)
STRETCH = (0.5, 1.6)  # how much a recolour may weaken or strengthen the picture's colour
SPREAD = 22.0  # degrees of hue a recoloured top keeps either side of its new colour
ZOOM = (0.82, 1.0)  # how much of a top a variation frames (the rest is cropped)


def _words(name: str) -> list[str]:
    return re.findall(r"[a-z]+", name.lower().replace("'", ""))


_THEME_OF = {w: t for t, ws in THEMES.items() for w in ws.split()}


def themes(name: str, extra: str = "") -> set[str]:
    out = {_THEME_OF[w] for w in _words(name) if w in _THEME_OF}
    # a compound's parts too (Moonsilver: moon, silver)
    for w in _words(name):
        for t, ws in THEMES.items():
            for root in ws.split():
                if len(root) >= 4 and w != root and (w.startswith(root) or w.endswith(root)):
                    out.add(t)
    return out | set(extra.split())


def stuff(name: str) -> set[str]:
    out = set()
    for w in _words(name):
        for s in STUFF:
            if w == s or (len(s) >= 4 and (w.startswith(s) or w.endswith(s))):
                out.add(s)
    return out


@lru_cache(maxsize=1)
def materials() -> dict[str, dict]:
    """Every material in Config: id -> name, family, colour, kind."""
    src = sheet70.CONFIG.read_text()
    rows = re.findall(r'\bm\(\s*"([a-z0-9]+)",\s*"([^"]+)",\s*[\d_.]+,\s*"(\w+)",\s*"(#\w+)",\s*"(\w+)"', src)
    return {mid: {"name": name, "family": fam, "color": col, "kind": kind} for mid, name, fam, col, kind in rows}


def _lab(rgb: np.ndarray) -> np.ndarray:
    return cv2.cvtColor(np.clip(rgb, 0, 1).astype(np.float32).reshape(-1, 1, 3), cv2.COLOR_RGB2LAB).reshape(-1, 3)


def _hex(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255.0


def emblem(mid: str) -> bool:
    """Whether a drawn top has something on it drawn once (a sigil, a
    crest, a flower spray): not to be cut into patches or seen too often."""
    rule, boxes = sheet70.DECOR.get(mid, (None, ()))
    return mid in sheet70.ONCE or bool(boxes)


@lru_cache(maxsize=1)
def sources() -> dict[str, dict]:
    """Every drawn top: its themes, stuff, kind, family and median colour."""
    mats = materials()
    out = {}
    for mid in sorted(sheet70.drawn()):
        t = sheet70.top(mid)
        small = cv2.resize(t, (t.shape[1] // 4, t.shape[0] // 4), interpolation=cv2.INTER_AREA)
        m = mats.get(mid, {"name": mid, "family": "", "kind": sheet70.kind(mid)})
        out[mid] = {
            "themes": themes(m["name"], SOURCE_THEMES.get(mid, "")),
            "stuff": stuff(m["name"]),
            "kind": m["kind"],
            "family": m["family"],
            "lab": np.median(_lab(small), axis=0),
            "emblem": emblem(mid),
        }
    return out


def _score(m: dict, want: set[str], s: dict, uses: int) -> float:
    lab = _lab(_hex(m["color"]))[0]
    return (W_THEME * len(want & s["themes"]) + W_STUFF * len(stuff(m["name"]) & s["stuff"])
            + W_KIND * (m["kind"] == s["kind"]) + W_FAMILY * (m["family"] == s["family"])
            - W_COLOUR * float(np.linalg.norm(lab - s["lab"])) - W_USED * uses - EMBLEM * s["emblem"])


def choose(mid: str, uses: dict[str, int]) -> dict:
    """The plan for one material: its tops and how they are made into its own."""
    m = materials()[mid]
    src = sources()
    want = themes(m["name"])
    ok = {s: v for s, v in src.items()
          if uses.get(s, 0) < (EMBLEM_MOST if v["emblem"] else MOST)}
    best = max(ok, key=lambda s: _score(m, want, ok[s], uses.get(s, 0)))
    first = ok[best]
    lab = _lab(_hex(m["color"]))[0]
    # a name of two themes, the first top having one: a plain top that has
    # the other
    missing = want - first["themes"]
    second = None
    if len(want) >= 2 and missing and want & first["themes"] and not first["emblem"]:
        plain = {s: v for s, v in ok.items() if not v["emblem"] and s != best and v["themes"] & missing}
        if plain:
            second = max(plain, key=lambda s: W_THEME * len(plain[s]["themes"] & missing)
                         - W_USED * uses.get(s, 0) + W_KIND * (plain[s]["kind"] == m["kind"]))
    h = zlib.crc32(mid.encode())
    view = {"flip_x": bool(h & 1), "flip_z": bool(h & 2),
            "zoom": round(ZOOM[0] + (ZOOM[1] - ZOOM[0]) * ((h >> 3) % 97) / 96, 3),
            "u": round(((h >> 10) % 89) / 88, 3), "v": round(((h >> 17) % 83) / 82, 3)}
    if second:
        mode = "blend"
    elif float(np.linalg.norm(lab - first["lab"])) < CLOSE:
        mode = "variation"
    else:
        mode = "recolour"
    plan = {"mode": mode, "sources": [best] + ([second] if second else []), "color": m["color"], "view": view}
    for s in plan["sources"]:
        uses[s] = uses.get(s, 0) + 1
    return plan


def make_plan() -> dict[str, dict]:
    old = json.loads(PLAN.read_text()) if PLAN.exists() else {}
    drawn = sheet70.drawn()
    plan = {mid: p for mid, p in old.items() if mid not in drawn and all(s in drawn for s in p["sources"])}
    uses: dict[str, int] = {}
    for p in plan.values():
        for s in p["sources"]:
            uses[s] = uses.get(s, 0) + 1
    for mid, _, _ in sheet70.order():
        if mid not in drawn and mid not in plan:
            plan[mid] = choose(mid, uses)
    order = {mid: i for i, (mid, _, _) in enumerate(sheet70.order())}
    plan = dict(sorted(plan.items(), key=lambda kv: order[kv[0]]))
    PLAN.write_text(json.dumps(plan, indent=1) + "\n")
    return plan


@lru_cache(maxsize=1)
def plan() -> dict[str, dict]:
    return json.loads(PLAN.read_text()) if PLAN.exists() else {}


def planned(mid: str) -> bool:
    return mid in plan() and mid not in sheet70.drawn()


# --------------------------------------------------------------------- making


def _frame(img: np.ndarray, view: dict) -> np.ndarray:
    """The top flipped and a part of it (zoom) framed to the whole size."""
    H, W = img.shape[:2]
    if view["flip_x"]:
        img = img[:, ::-1]
    if view["flip_z"]:
        img = img[::-1]
    z = view["zoom"]
    w, h = int(round(W * z)), int(round(H * z))
    x0, y0 = int(round((W - w) * view["u"])), int(round((H - h) * view["v"]))
    crop = np.ascontiguousarray(img[y0:y0 + h, x0:x0 + w])
    return cv2.resize(crop, (W, H), interpolation=cv2.INTER_CUBIC if z < 1 else cv2.INTER_AREA)


def _recolour(img: np.ndarray, colour: str, amount: float = 1.0) -> np.ndarray:
    """The picture onto `colour`, as tools/maps/recolour.py moves a slab's,
    but turned so its colourful parts (lava's glow, not its grey crust)
    land on the new colour, its hues kept near it (SPREAD), and its colour
    strengthened at most STRETCH:
    turning by the crust would take the glow round to some third hue."""
    lab = rgb2lab(np.clip(img, 0, 1).astype(np.float64))
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    Lt, at, bt = rgb2lab(_hex(colour).astype(np.float64).reshape(1, 1, 3)).reshape(3)
    L0 = float(np.median(L))
    k = float(np.clip(np.sqrt(max(Lt, 1.0) / max(L0, 1.0)), 0.6, 1.3))
    L2 = np.clip(Lt + (L - L0) * k, 2.0, 98.0)
    C = np.hypot(a, b)
    w8 = C / max(float(C.sum()), 1e-6)
    a0, b0, cw = float((a * w8).sum()), float((b * w8).sum()), float((C * w8).sum())
    c0, ct = float(np.median(C)), float(np.hypot(at, bt))
    # hues are turned so the colourful parts' mean lands on the new colour, and
    # squeezed to within about SPREAD of it, so a wide spread (lava's red to
    # yellow) does not carry its far end round into green
    d = np.angle(np.exp(1j * (np.arctan2(b, a) - np.arctan2(b0, a0))))
    s = np.radians(SPREAD)
    h2 = np.arctan2(bt, at) + s * np.tanh(d / s)
    # the strength is matched on the colourful parts too (lava's median is its
    # grey crust), and kept below the brighter of the old and new colours
    st = float(np.clip(ct / max(cw, 1e-3), *STRETCH))
    C2 = np.minimum(C * st, max(ct, cw) * 1.15)
    ar, br = C2 * np.cos(h2), C2 * np.sin(h2)
    # a grey picture has no hue to turn: its colour shifts are moved onto the new colour
    am, bm = at + (a - np.median(a)), bt + (b - np.median(b))
    w = float(np.clip((c0 - GREY) / (HUED - GREY), 0, 1))
    out = np.stack([L2, w * ar + (1 - w) * am, w * br + (1 - w) * bm], -1)
    out = np.clip(lab2rgb(out), 0, 1)
    return np.clip(img + (out - img) * amount, 0, 1).astype(np.float32)


def _mask(shape: tuple[int, int], seed: int, low: np.ndarray) -> np.ndarray:
    """Broad soft-edged patches covering about BLEND_SHARE of the top, kept
    to the first top's hollows (low: its height, 0..1), so the second fills
    its cracks and dips rather than lying over it in cut-out shapes."""
    H, W = shape
    rng = np.random.default_rng(seed)
    n = cv2.GaussianBlur(rng.standard_normal((H, W)).astype(np.float32), (0, 0), BLEND_SIZE * H)
    n = (n - n.mean()) / max(float(n.std()), 1e-6)
    g = cv2.GaussianBlur(low.astype(np.float32), (0, 0), 0.01 * H)
    n = n + BLEND_FOLLOW * (0.5 - g) / max(float(g.std()), 1e-6) * 0.5
    t = float(np.quantile(n, 1 - BLEND_SHARE))
    return np.clip((n - t) / BLEND_EDGE / 2 + 0.5, 0, 1).astype(np.float32)


def _build(mid: str) -> tuple[np.ndarray, np.ndarray]:
    p = plan()[mid]
    view = p["view"]
    a = p["sources"][0]
    ta = _frame(sheet70.top(a), view)
    ha = _frame(sheet70.height(a), view)
    if p["mode"] == "variation":
        top = _recolour(ta, p["color"], NUDGE)
    else:
        top = _recolour(ta, p["color"])
    height = ha
    if p["mode"] == "blend":
        b = p["sources"][1]
        flip = {**view, "flip_x": not view["flip_x"], "u": 1 - view["u"]}
        tb = _frame(sheet70.top(b), flip)
        hb = _frame(sheet70.height(b), flip)
        tb = _recolour(tb, p["color"], BLEND_KEEP)
        m = _mask(top.shape[:2], zlib.crc32(mid.encode()), ha)
        top = top * (1 - m[..., None]) + tb * m[..., None]
        height = ha * (1 - m) + hb * m
    return np.clip(top, 0, 1).astype(np.float32), np.clip(height, 0, 1).astype(np.float32)


def _stamp(mid: str) -> float:
    p = plan()[mid]
    files = [Path(__file__), PLAN, Path(sheet70.__file__)] + [CACHE / f"s70_{s}.png" for s in p["sources"]]
    return max(f.stat().st_mtime for f in files if f.exists())


def top(mid: str) -> np.ndarray:
    """The material's top, as sheet70.top gives a drawn one's."""
    return _cached(mid)[0]


def height(mid: str) -> np.ndarray:
    """Its height map (0..1), as sheet70.height gives a drawn one's."""
    return _cached(mid)[1]


@lru_cache(maxsize=8)
def _cached(mid: str) -> tuple[np.ndarray, np.ndarray]:
    CACHE.mkdir(parents=True, exist_ok=True)
    tp, hp = CACHE / f"var_{mid}.png", CACHE / f"var_{mid}_h.png"
    if tp.exists() and hp.exists() and min(tp.stat().st_mtime, hp.stat().st_mtime) > _stamp(mid):
        t = np.asarray(Image.open(tp).convert("RGB"), np.float32) / 255.0
        h = cv2.imread(str(hp), cv2.IMREAD_UNCHANGED).astype(np.float32) / 65535.0
        return t, h
    t, h = _build(mid)
    Image.fromarray((t * 255).round().astype(np.uint8)).save(tp)
    cv2.imwrite(str(hp), (h * 65535).round().astype(np.uint16))
    return t, h


# --------------------------------------------------------------------- review


def review(ids: list[str], path: Path) -> None:
    """For each: its tops as drawn, then its own."""
    mats = materials()
    H = 150
    W = int(H * sheet70.ASPECT)
    rows = []
    for mid in ids:
        p = plan()[mid]
        row = Image.new("RGB", (W * 3 + 16, H + 16), (16, 14, 18))
        d = ImageDraw.Draw(row)
        d.text((4, 2), f"{mats[mid]['name']} ({mid}, {mats[mid]['kind']} {p['color']}): {p['mode']} of "
                       + " + ".join(p["sources"]), fill=(235, 235, 235))
        for k, s in enumerate(p["sources"]):
            row.paste(Image.fromarray((sheet70.top(s) * 255).astype(np.uint8)).resize((W, H)), (k * (W + 8), 16))
        row.paste(Image.fromarray((top(mid) * 255).astype(np.uint8)).resize((W, H)), (2 * (W + 8), 16))
        rows.append(row)
    sheet = Image.new("RGB", (rows[0].width, sum(r.height for r in rows)), (16, 14, 18))
    y = 0
    for r in rows:
        sheet.paste(r, (0, y))
        y += r.height
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)
    print("review:", path, flush=True)


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--plan" in sys.argv:
        p = make_plan()
        modes: dict[str, int] = {}
        for v in p.values():
            modes[v["mode"]] = modes.get(v["mode"], 0) + 1
        print(f"{len(p)} planned: {modes}")
        return
    ids = args or list(plan())
    for k in range(0, len(ids), 16):
        review(ids[k:k + 16], sheet70.OUT / f"var_review{k // 16 + 1}.png")


if __name__ == "__main__":
    main()
