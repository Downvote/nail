"""The courtyard's props, after the prop sheet: crates, barrels, lanterns,
banners, the anvil and its block, the tool rack, shelves of jars, the
forge, sacks, ingots, ore, buckets, stools, a cart, planters and bushes.

Each takes the Part to build into, a frame `m` (the middle of its foot,
front facing +Z unless said otherwise) and its sizes. Colours are the
sheets' (see PAL), varied a little per piece with `rng`.
"""

from __future__ import annotations

import numpy as np

from kit import (Part, Rx, Ry, Rz, Scene, T, apply, beam, block, lathe, lighten,
                 polygon, rgb, shade, slab)

PAL = {
    "wood": rgb("#e38a4c"), "wood_lt": rgb("#f2aa66"), "wood_dk": rgb("#b8683d"),
    "wood_dd": rgb("#7f4630"), "endgrain": rgb("#f0b679"),
    "plank": rgb("#d27f46"),
    "stone": rgb("#a690b0"), "stone_lt": rgb("#bca8c2"), "stone_dk": rgb("#8a76a0"),
    "stone_pk": rgb("#b997aa"), "mortar": rgb("#5c4866"),
    "brick_dk": rgb("#6f5f86"),
    "flag": rgb("#c4979f"), "flag_lt": rgb("#d3a8ab"), "flag_dk": rgb("#a9838f"),
    "grout": rgb("#6c5262"),
    "plaster": rgb("#ead2bf"), "plaster_dk": rgb("#d3b4a8"),
    "roof": rgb("#dc5140"), "roof_lt": rgb("#e8664c"), "roof_dk": rgb("#bc3c36"),
    "iron": rgb("#545066"), "iron_dk": rgb("#3a3746"), "iron_lt": rgb("#8a86a0"),
    "steel": rgb("#a2a4b6"),
    "red": rgb("#d3333c"), "red_dk": rgb("#a2252f"), "cream": rgb("#f6ecdc"),
    "blue": rgb("#4766b4"), "gold": rgb("#f0bb3d"), "silver": rgb("#ccd0de"),
    "glass": rgb("#ffd889"), "fire": rgb("#ff8f2a"), "fire_hi": rgb("#ffd659"),
    "ember": rgb("#ff5a1f"), "coal": rgb("#2e2a33"), "hearth": rgb("#3a2a2c"),
    "hearth_glow": rgb("#c2471f"),
    "window": rgb("#3c3557"), "window_hi": rgb("#7d87c0"), "leaf": rgb("#62a844"), "leaf_dk": rgb("#3f8038"),
    "sack": rgb("#d3ae80"), "rope": rgb("#bd9763"), "soil": rgb("#6b4a36"),
    "jar_blue": rgb("#4f78c4"), "jar_green": rgb("#5fa45a"), "jar_red": rgb("#c4505c"),
    "jar_brown": rgb("#a46c42"), "cork": rgb("#d1a570"),
}


def jitter(rng: np.random.Generator, c, k: float = 0.06) -> np.ndarray:
    return shade(c, 1 + rng.uniform(-k, k))


# ---------------------------------------------------------------- crate


def crate(part: Part, m: np.ndarray, w: float, h: float, d: float, rng: np.random.Generator,
          side: int = 1) -> None:
    """A crate as the sheet draws it: plank panels in a frame of battens, an
    X across the front and the `side` (+1: +X, -1: -X) face."""
    t = min(0.24, 0.12 * min(w, h, d))
    wood = jitter(rng, PAL["wood"])
    panel = jitter(rng, PAL["wood_dk"])
    o = 0.04  # battens stand this proud of the panels
    # the panels: a core box in planks' colour
    block(part, m @ T(0, h / 2, 0), (w - 2 * o, h - 2 * o, d - 2 * o), panel, c=0.02,
          skip=("y-",))
    # upright corner battens, full height
    for sx in (-1, 1):
        for sz in (-1, 1):
            block(part, m @ T(sx * (w / 2 - t / 2), h / 2, sz * (d / 2 - t / 2)), (t, h, t),
                  jitter(rng, wood, 0.03), c=0.05, skip=("y-",))
    # rails between them at top and bottom on all four faces
    for y in (t / 2, h - t / 2):
        for sz in (-1, 1):
            block(part, m @ T(0, y, sz * (d / 2 - t / 2)), (w - 2 * t, t, t), jitter(rng, wood, 0.03),
                  c=0.05)
        for sx in (-1, 1):
            block(part, m @ T(sx * (w / 2 - t / 2), y, 0), (t, t, d - 2 * t), jitter(rng, wood, 0.03),
                  c=0.05)
    # the X on a face: two diagonal planks between the frame's inner corners
    def cross(face: np.ndarray, fw: float):
        iw, ih = fw - 2 * t, h - 2 * t
        if iw < 0.3 or ih < 0.3:
            return
        panels = 2 if iw > 1.7 * ih else 1
        pw = iw / panels
        for k in range(panels):
            cx = -iw / 2 + pw * (k + 0.5)
            if panels == 2 and k == 1:
                block(part, face @ T(-iw / 2 + pw, h / 2, -0.01), (t * 0.8, ih, 0.1), wood, c=0.03)
            for s, lift in ((1, 0.0), (-1, 0.025)):
                a = face @ T(cx - s * pw / 2 + s * t * 0.35, t + 0.1, lift)
                b = face @ T(cx + s * pw / 2 - s * t * 0.35, h - t - 0.1, lift)
                beam(part, a[:3, 3], b[:3, 3], t * 0.75, 0.1, wood, c=0.03,
                     up=apply(face, [0, 0, 1]) - face[:3, 3])
    cross(m @ T(0, 0, d / 2 - 0.05), w)
    cross(m @ T(side * (w / 2 - 0.05), 0, 0) @ Ry(90 * side), d)
    # iron corner caps on the top front corners
    for sx in (-1, 1):
        block(part, m @ T(sx * (w / 2 - t / 2), h - t / 2, d / 2 - t / 2), (t + 0.06, t + 0.06, t + 0.06),
              PAL["iron"], c=0.03)


# ---------------------------------------------------------------- barrel


def barrel(part: Part, m: np.ndarray, h: float, dia: float, rng: np.random.Generator,
           seg: int = 12) -> None:
    """Staves bulging at the middle, a sunken lid, four iron hoops."""
    r = dia / 2
    ys = np.linspace(0, h, 7)
    prof = [(r * (0.84 + 0.16 * np.sin(np.pi * y / h)), y) for y in ys]
    phase = rng.uniform(0, np.pi)
    lathe(part, m, prof, seg, jitter(rng, PAL["wood"]), cap_top=False, phase=phase,
          stave_jitter=0.09, rng=rng)
    # the lid a little below the rim, and the rim's inner face
    rt = prof[-1][0]
    lathe(part, m, [(rt * 0.9, h), (rt * 0.9, h - 0.12)], seg, PAL["wood_dk"], cap_bottom=False,
          cap_top=False, phase=phase)
    polygon(part, m, [(rt * 0.9 * np.cos(a), h - 0.12, rt * 0.9 * np.sin(a))
                      for a in phase + np.arange(seg) * 2 * np.pi / seg], PAL["wood_dk"],
            outward=(0, h - 1, 0))
    for yc in (0.12 * h, 0.3 * h, 0.7 * h, 0.88 * h):
        rr = r * (0.84 + 0.16 * np.sin(np.pi * yc / h)) + 0.035
        lathe(part, m, [(rr, yc - 0.08), (rr + 0.02, yc), (rr, yc + 0.08)], seg,
              [PAL["iron"], lighten(PAL["iron"], 0.15)], phase=phase)


# ---------------------------------------------------------------- lantern


def lantern(scene: Scene, part: Part, glow: Part, m: np.ndarray, size: float = 1.0,
            light: bool = True) -> None:
    """A lantern with its glass centred on m: an iron cap and base, corner
    bars, warm glowing glass and a ring on top. Adds a light."""
    s = size
    iron = PAL["iron_dk"]
    gw, gh = 0.46 * s, 0.56 * s
    block(glow, m, (gw, gh, gw), PAL["glass"], c=0.0)
    block(part, m @ T(0, -gh / 2 - 0.07 * s, 0), (gw + 0.16 * s, 0.14 * s, gw + 0.16 * s), iron, c=0.03)
    block(part, m @ T(0, -gh / 2 - 0.19 * s, 0), (gw * 0.6, 0.1 * s, gw * 0.6), iron, c=0.02)
    for sx in (-1, 1):
        for sz in (-1, 1):
            block(part, m @ T(sx * gw / 2, 0, sz * gw / 2), (0.08 * s, gh, 0.08 * s), iron, c=0.015)
    # a band round the middle of the glass
    block(part, m, (gw + 0.04 * s, 0.05 * s, gw + 0.04 * s), iron, c=0.0)
    # cap: a squat pyramid and a ring
    lathe(part, m @ T(0, gh / 2, 0), [(0.36 * s * 1.41, 0), (0.36 * s * 1.41, 0.08 * s),
                                      (0.1 * s, 0.34 * s), (0.08 * s, 0.4 * s)], 4,
          [iron, lighten(iron, 0.1), iron], phase=np.pi / 4)
    lathe(part, m @ T(0, gh / 2 + 0.5 * s, 0) @ Rx(90), [(0.13 * s, -0.03 * s), (0.13 * s, 0.03 * s)], 8,
          iron, cap_bottom=False, cap_top=False)
    if light:
        scene.light("lantern", apply(m, [0, 0, 0]), (1.0, 0.72, 0.42), 1.6, 14)


def bracket_lantern(scene: Scene, part: Part, glow: Part, root: np.ndarray, reach: float = 0.9,
                    drop: float = 1.0, size: float = 0.9) -> None:
    """A lantern on a wall bracket: an iron arm out along +X of `root` (the
    point on the wall), a curl under it, the lantern hung `drop` below the
    arm's end."""
    iron = PAL["iron_dk"]
    block(part, root @ T(0.04, 0, 0), (0.08, 0.5, 0.3), iron, c=0.02)  # wall plate
    beam(part, apply(root, [0.04, 0.12, 0]), apply(root, [reach, 0.12, 0]), 0.1, 0.1, iron, c=0.02)
    beam(part, apply(root, [0.06, -0.2, 0]), apply(root, [reach * 0.6, 0.08, 0]), 0.07, 0.07, iron, c=0.0)
    top = drop - 0.56 * size / 2 - 0.5 * size
    beam(part, apply(root, [reach - 0.04, 0.08, 0]), apply(root, [reach - 0.04, -top + 0.05, 0]), 0.05, 0.05,
         iron, c=0.0)
    lantern(scene, part, glow, root @ T(reach - 0.04, -drop, 0), size)


# ---------------------------------------------------------------- banner


def banner(part: Part, m: np.ndarray, w: float, h: float, rng: np.random.Generator) -> None:
    """A red banner with a cream anvil, hanging from a rod; m is the middle
    of the rod, the cloth facing +Z below it."""
    red = PAL["red"]
    lathe(part, m @ Rz(90), [(0.07, -w / 2 - 0.25), (0.07, w / 2 + 0.25)], 8, PAL["wood_dk"])
    for sx in (-1, 1):
        block(part, m @ T(sx * (w / 2 + 0.3), 0, 0), (0.14, 0.14, 0.14), PAL["gold"], c=0.03)
    tip = 0.42 * w
    cloth = [(-w / 2, -0.05), (w / 2, -0.05), (w / 2, -h + tip), (0, -h), (-w / 2, -h + tip)]
    slab(part, m @ T(0, 0, 0), cloth, 0.08, red, c=0.025, edge=lighten(red, 0.2))
    # the top hem wrapped round the rod
    block(part, m @ T(0, -0.05, 0), (w, 0.22, 0.2), PAL["red_dk"], c=0.04)
    # a gold rim along the bottom edges
    f = m @ T(0, 0, 0.05)
    beam(part, apply(f, [-w / 2 + 0.04, -h + tip, 0]), apply(f, [0, -h + 0.06, 0]), 0.03, 0.08,
         PAL["gold"], c=0.0, up=(0, 0, 1))
    beam(part, apply(f, [0, -h + 0.06, 0]), apply(f, [w / 2 - 0.04, -h + tip, 0]), 0.03, 0.08,
         PAL["gold"], c=0.0, up=(0, 0, 1))
    # the anvil emblem in cream, a little proud of the cloth
    e = m @ T(0, -h * 0.47, 0.05)
    s = w * 0.62
    cream = PAL["cream"]
    slab(part, e, [(-0.5 * s, 0.0), (0.28 * s, 0.0), (0.28 * s, 0.17 * s), (-0.5 * s, 0.17 * s)], 0.04,
         cream, c=0.01)
    slab(part, e, [(0.28 * s, 0.03 * s), (0.62 * s, 0.17 * s), (0.28 * s, 0.17 * s)], 0.04, cream, c=0.01)
    slab(part, e, [(-0.2 * s, -0.22 * s), (0.08 * s, -0.22 * s), (0.14 * s, 0.0), (-0.3 * s, 0.0)], 0.04,
         cream, c=0.01)
    slab(part, e, [(-0.36 * s, -0.32 * s), (0.22 * s, -0.32 * s), (0.18 * s, -0.22 * s),
                   (-0.32 * s, -0.22 * s)], 0.04, cream, c=0.01)


# ---------------------------------------------------------------- anvil


def anvil(part: Part, m: np.ndarray, s: float = 1.0) -> None:
    """An anvil, horn toward +X: feet, a waist, the body and face, the horn
    and the heel. m is the middle of its foot; it is about 2.4 s long."""
    iron, dark, top = PAL["iron"], PAL["iron_dk"], PAL["iron_lt"]
    block(part, m @ T(0, 0.12 * s, 0), (1.5 * s, 0.24 * s, 1.0 * s), dark, c=0.05 * s, skip=("y-",))
    slab(part, m @ T(0, 0, 0), [(-0.62 * s, 0.22 * s), (0.62 * s, 0.22 * s), (0.36 * s, 0.62 * s),
                                (-0.36 * s, 0.62 * s)], 0.72 * s, iron, c=0.04 * s)
    slab(part, m @ T(0, 0, 0), [(-0.36 * s, 0.6 * s), (0.36 * s, 0.6 * s), (0.62 * s, 0.82 * s),
                                (-0.7 * s, 0.82 * s)], 0.62 * s, iron, c=0.04 * s)
    block(part, m @ T(-0.1 * s, 0.98 * s, 0), (1.8 * s, 0.34 * s, 0.82 * s), iron, c=0.06 * s,
          top=top)
    # heel: a short overhang at -X
    block(part, m @ T(-1.14 * s, 1.03 * s, 0), (0.34 * s, 0.24 * s, 0.6 * s), iron, c=0.04 * s, top=top)
    # horn: a cone flattened a little, out from the face's +X end
    lathe(part, m @ T(0.8 * s, 0.98 * s, 0) @ Rz(-90),
          [(0.3 * s, 0.0), (0.24 * s, 0.36 * s), (0.15 * s, 0.72 * s), (0.04 * s, 1.08 * s)], 8,
          [iron, iron, iron], cap_bottom=True, cap_top=False, phase=np.pi / 8)


def stave_block(part: Part, m: np.ndarray, w: float, h: float, d: float, rng: np.random.Generator) -> None:
    """The anvil's squat block: upright staves round a core, end grain on
    top, as the sheet draws it."""
    block(part, m @ T(0, h / 2, 0), (w - 0.2, h, d - 0.2), PAL["wood_dk"], c=0.03, skip=("y-",),
          top=PAL["endgrain"])
    for face, fw, rot in ((T(0, 0, d / 2 - 0.1), w, 0), (T(0, 0, -d / 2 + 0.1), w, 180),
                          (T(w / 2 - 0.1, 0, 0), d, 90), (T(-w / 2 + 0.1, 0, 0), d, -90)):
        f = m @ face @ Ry(rot)
        n = max(2, int(round(fw / 0.62)))
        sw = fw / n
        for k in range(n):
            hh = h + rng.uniform(-0.06, 0.04)
            block(part, f @ T(-fw / 2 + sw * (k + 0.5), hh / 2, 0), (sw - 0.04, hh, 0.22),
                  jitter(rng, PAL["wood"], 0.08), c=0.05, skip=("y-",), top=PAL["endgrain"])


# ---------------------------------------------------------------- tools


def hammer(part: Part, m: np.ndarray, length: float, head: float, rng: np.random.Generator,
           sledge: bool = False) -> None:
    """A hammer hanging head up: m is the middle of the head; the handle
    runs down -Y."""
    hw = head * (1.0 if not sledge else 1.3)
    block(part, m, (hw, head * 0.5, head * 0.5), PAL["iron_lt"] if rng.uniform() < 0.5 else PAL["iron"],
          c=0.03)
    if not sledge:
        block(part, m @ T(hw / 2 + 0.04, 0, 0), (0.1, head * 0.35, head * 0.35), PAL["iron_dk"], c=0.02)
    beam(part, apply(m, [0, -head * 0.2, 0]), apply(m, [0, -length, 0]), 0.16, 0.16,
         jitter(rng, PAL["wood"]), c=0.02, up=(0, 0, 1))


def tool_rack(part: Part, m: np.ndarray, w: float, h: float, rng: np.random.Generator) -> None:
    """A free-standing rack: two uprights on feet, three rails, hammers
    hung from the top rail, tongs and chisels on the lower ones."""
    wood = PAL["wood"]
    for sx in (-1, 1):
        x = sx * (w / 2 - 0.14)
        block(part, m @ T(x, h / 2, 0), (0.28, h, 0.28), jitter(rng, wood), c=0.05)
        block(part, m @ T(x, 0.09, 0), (0.36, 0.18, 1.0), PAL["wood_dk"], c=0.04, skip=("y-",))
        block(part, m @ T(x, h + 0.05, 0), (0.36, 0.1, 0.36), PAL["wood_dk"], c=0.03)
    for y in (0.55, h * 0.5, h - 0.25):
        block(part, m @ T(0, y, 0.08), (w - 0.56, 0.2, 0.16), jitter(rng, wood), c=0.04)
        for sx in (-1, 1):
            block(part, m @ T(sx * (w / 2 - 0.14), y, 0.17), (0.12, 0.12, 0.03), PAL["iron"], c=0.0)
    n = max(3, int((w - 0.8) / 0.62))
    for k in range(n):
        x = -w / 2 + 0.6 + k * (w - 1.2) / max(n - 1, 1)
        L = rng.uniform(1.3, 1.7)
        hammer(part, m @ T(x, h - 0.02, 0.3) @ Ry(rng.uniform(-10, 10)), L, rng.uniform(0.6, 0.78), rng,
               sledge=k % 3 == 1)
    # tongs and a chisel standing on the bottom rail
    for k in range(3):
        x = -w / 2 + 0.7 + k * 0.5
        beam(part, apply(m, [x, 0.66, 0.24]), apply(m, [x + 0.12, h * 0.5 - 0.1, 0.24]), 0.06, 0.06,
             PAL["iron_dk"], c=0.0)


def jar(part: Part, m: np.ndarray, h: float, r: float, col, rng: np.random.Generator,
        bottle: bool = False) -> None:
    if bottle:
        prof = [(r * 0.9, 0), (r, 0.08 * h), (r, 0.55 * h), (r * 0.45, 0.72 * h), (r * 0.32, 0.88 * h),
                (r * 0.32, h)]
        cols = [col, col, col, col, PAL["cork"]]
    else:
        prof = [(r * 0.8, 0), (r, 0.2 * h), (r, 0.75 * h), (r * 0.75, 0.86 * h), (r * 0.8, h)]
        cols = [col, col, col, PAL["cork"]]
    lathe(part, m, prof, 8, cols, phase=rng.uniform(0, 1))


def shelf(part: Part, m: np.ndarray, w: float, rng: np.random.Generator) -> None:
    """A shelf board on two iron brackets, its back on the wall (at m, the
    wall face at Z = 0), with jars and bottles on it."""
    block(part, m @ T(0, 0.06, 0.32), (w, 0.12, 0.64), jitter(rng, PAL["wood"]), c=0.03)
    for sx in (-1, 1):
        x = sx * (w / 2 - 0.35)
        slab(part, m @ T(x, 0, 0) @ Ry(90), [(0, 0), (-0.5, 0), (0, -0.5)], 0.06, PAL["iron_dk"], c=0.0)
    x = -w / 2 + 0.3
    cols = [PAL["jar_blue"], PAL["jar_green"], PAL["jar_red"], PAL["jar_brown"]]
    while x < w / 2 - 0.3:
        r = rng.uniform(0.12, 0.2)
        jar(part, m @ T(x + r, 0.12, 0.3 + rng.uniform(-0.06, 0.06)), rng.uniform(0.35, 0.65), r,
            cols[rng.integers(len(cols))], rng, bottle=rng.uniform() < 0.5)
        x += 2 * r + rng.uniform(0.06, 0.18)


# ---------------------------------------------------------------- forge


def coal_heap(part: Part, m: np.ndarray, w: float, d: float, rng: np.random.Generator, n: int = 14) -> None:
    for _ in range(n):
        s = rng.uniform(0.18, 0.34)
        x, z = rng.uniform(-w / 2, w / 2), rng.uniform(-d / 2, d / 2)
        y = s * 0.4 * (1 - (x / (w / 2)) ** 2) * 1.5
        block(part, m @ T(x, y + s / 2, z) @ Ry(rng.uniform(0, 90)) @ Rx(rng.uniform(-20, 20)),
              (s, s * 0.8, s), jitter(rng, PAL["coal"], 0.15), c=0.04, edge=rgb("#55505e"))


def fire(glow: Part, m: np.ndarray, w: float, rng: np.random.Generator) -> None:
    """Flames on a bed of embers: two rows of tilted four-sided spires,
    orange behind and yellow in front, licking up to the arch."""
    block(glow, m @ T(0, 0.1, 0), (w, 0.2, w * 0.5), PAL["ember"], c=0.05)
    for row, (z, cols, tall) in enumerate(((-0.25, [PAL["ember"], PAL["fire"]], 1.0),
                                          (0.15, [PAL["fire"], PAL["fire_hi"]], 0.75))):
        n = 9 - row * 2
        for k in range(n):
            x = (k / (n - 1) - 0.5) * w * 0.85 + rng.uniform(-0.08, 0.08)
            hh = tall * rng.uniform(0.9, 1.6) * (1.15 - 1.3 * abs(x) / w)
            r = rng.uniform(0.2, 0.32)
            lathe(glow, m @ T(x, 0.15, z + rng.uniform(-0.1, 0.1)) @ Rz(rng.uniform(-14, 14)),
                  [(r, 0), (r * 0.85, hh * 0.3), (r * 0.45, hh * 0.65), (0.0, hh)], 4, cols + [cols[1]],
                  phase=rng.uniform(0, 1))


def voussoir_arch(part: Part, m: np.ndarray, span: float, ring: float, depth: float, rise_base: float,
                  rng: np.random.Generator, n: int = 11, tones=None) -> None:
    """A round arch of wedge stones in the XY plane of m (its foot's middle
    at m), springing at height rise_base, `ring` deep radially, `depth`
    thick along Z."""
    tones = tones or [PAL["stone"], PAL["stone_lt"], PAL["stone_pk"]]
    r0 = span / 2
    r1 = r0 + ring
    gap = 0.03
    for k in range(n):
        a0 = np.pi * k / n + gap / r1
        a1 = np.pi * (k + 1) / n - gap / r1
        pts = [(r0 * np.cos(a0), rise_base + r0 * np.sin(a0)), (r1 * np.cos(a0), rise_base + r1 * np.sin(a0)),
               (r1 * np.cos(a1), rise_base + r1 * np.sin(a1)), (r0 * np.cos(a1), rise_base + r0 * np.sin(a1))]
        slab(part, m, pts, depth, jitter(rng, tones[k % len(tones)], 0.05), c=0.06)


# ---------------------------------------------------------------- small things


def sack(part: Part, m: np.ndarray, h: float, rng: np.random.Generator) -> None:
    r = h * 0.38
    lathe(part, m @ Ry(rng.uniform(0, 90)),
          [(r * 0.8, 0), (r, h * 0.2), (r * 1.02, h * 0.55), (r * 0.6, h * 0.85), (r * 0.25, h * 0.92),
           (r * 0.35, h)], 7, [PAL["sack"], PAL["sack"], PAL["sack"], PAL["rope"], PAL["sack"]],
          stave_jitter=0.05, rng=rng)


def ingots(part: Part, m: np.ndarray, rng: np.random.Generator, col=None) -> None:
    col = PAL["gold"] if col is None else col
    for row, (n, y) in enumerate(((3, 0.0), (2, 0.2))):
        for k in range(n):
            x = (k - (n - 1) / 2) * 0.42
            slab(part, m @ T(x, y, 0) @ Ry(90), [(-0.4, 0), (0.4, 0), (0.32, 0.2), (-0.32, 0.2)], 0.34,
                 jitter(rng, col, 0.05), c=0.03)


def ore_pile(part: Part, m: np.ndarray, rng: np.random.Generator, col=None, n: int = 9) -> None:
    col = rgb("#6a6488") if col is None else col
    for _ in range(n):
        s = rng.uniform(0.25, 0.45)
        x, z = rng.uniform(-0.6, 0.6), rng.uniform(-0.4, 0.4)
        y = max(0.0, 0.35 - (x * x + z * z)) * 0.8
        block(part, m @ T(x, y + s / 2.5, z) @ Ry(rng.uniform(0, 90)) @ Rz(rng.uniform(-25, 25)),
              (s, s * 0.8, s * 0.9), jitter(rng, col, 0.1), c=0.06)


def bucket(part: Part, m: np.ndarray, rng: np.random.Generator) -> None:
    lathe(part, m, [(0.28, 0), (0.34, 0.6)], 10, jitter(rng, PAL["wood"]), cap_top=False, stave_jitter=0.08,
          rng=rng)
    lathe(part, m, [(0.32, 0.58), (0.32, 0.12)], 10, PAL["wood_dk"], cap_bottom=False, cap_top=True)
    for y in (0.12, 0.48):
        r = 0.28 + 0.06 * y / 0.6 + 0.02
        lathe(part, m, [(r, y - 0.04), (r, y + 0.04)], 10, PAL["iron"], cap_bottom=False, cap_top=False)


def stool(part: Part, m: np.ndarray, rng: np.random.Generator) -> None:
    block(part, m @ T(0, 0.95, 0), (0.8, 0.14, 0.8), jitter(rng, PAL["wood"]), c=0.04, top=PAL["wood_lt"])
    for sx in (-1, 1):
        for sz in (-1, 1):
            beam(part, apply(m, [sx * 0.26, 0.0, sz * 0.26]), apply(m, [sx * 0.22, 0.9, sz * 0.22]), 0.12, 0.12,
                 PAL["wood_dk"], c=0.02)
    block(part, m @ T(0, 0.4, 0.22), (0.5, 0.08, 0.08), PAL["wood_dk"], c=0.0)


def bush(part: Part, m: np.ndarray, size: float, rng: np.random.Generator) -> None:
    """A round low-poly shrub of a few faceted lumps."""
    for k in range(5):
        r = size * rng.uniform(0.35, 0.55)
        x, z = rng.uniform(-size * 0.4, size * 0.4), rng.uniform(-size * 0.3, size * 0.3)
        y = r * 0.8 + (size * 0.25 if k == 0 else 0)
        prof = [(0.0, -r), (r * 0.75, -r * 0.6), (r, 0.0), (r * 0.75, r * 0.6), (0.0, r)]
        lathe(part, m @ T(x, y, z), prof, 7,
              [PAL["leaf_dk"], PAL["leaf"], lighten(PAL["leaf"], 0.1), lighten(PAL["leaf"], 0.2)],
              phase=rng.uniform(0, 1), stave_jitter=0.08, rng=rng)


def planter(part: Part, m: np.ndarray, w: float, rng: np.random.Generator) -> None:
    block(part, m @ T(0, 0.35, 0), (w, 0.7, 0.8), jitter(rng, PAL["wood"]), c=0.05, skip=("y-",),
          top=PAL["soil"])
    for k in range(int(w / 0.7)):
        x = -w / 2 + 0.4 + k * 0.7
        for a in range(5):
            beam(part, apply(m, [x, 0.7, 0]), apply(m, [x + 0.35 * np.cos(a * 1.25), 1.2 + 0.15 * (a % 2),
                                                        0.25 * np.sin(a * 1.25)]),
                 0.12, 0.04, PAL["leaf"] if a % 2 else PAL["leaf_dk"], c=0.0)


def cart(part: Part, m: np.ndarray, rng: np.random.Generator) -> None:
    """A hand cart: a plank box on two spoked wheels, shafts out front."""
    wood, dark = PAL["wood"], PAL["wood_dk"]
    block(part, m @ T(0, 1.1, 0), (3.0, 0.16, 1.8), wood, c=0.04)
    for sz in (-1, 1):
        block(part, m @ T(0, 1.5, sz * 0.86), (3.0, 0.7, 0.1), jitter(rng, wood), c=0.03)
    for sx in (-1, 1):
        block(part, m @ T(sx * 1.46, 1.5, 0), (0.1, 0.7, 1.62), jitter(rng, wood), c=0.03)
    for sz in (-1, 1):
        w = m @ T(0, 0.75, sz * 1.08)
        lathe(part, w @ Rx(90), [(0.75, -0.08), (0.75, 0.08)], 12, dark)
        lathe(part, w @ Rx(90), [(0.8, -0.06), (0.8, 0.06)], 12, PAL["iron"], cap_bottom=False, cap_top=False)
        for k in range(6):
            a = k * np.pi / 6
            beam(part, apply(w, [-0.7 * np.cos(a), -0.7 * np.sin(a), sz * 0.1]),
                 apply(w, [0.7 * np.cos(a), 0.7 * np.sin(a), sz * 0.1]), 0.06, 0.06, wood, c=0.0)
        lathe(part, w @ Rx(90), [(0.16, -0.14), (0.16, 0.14)], 8, PAL["iron_dk"])
    for sz in (-1, 1):
        beam(part, apply(m, [1.4, 1.05, sz * 0.7]), apply(m, [3.4, 0.6, sz * 0.6]), 0.12, 0.12, dark, c=0.02)
