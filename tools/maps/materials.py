"""Recipes: how each material looks, painted as solid stuff.

Every recipe paints from the texel's place in the block (studs), so the
pattern is the material's own structure cut by the faces: growth rings
that arch across the top and show as end grain at the ends, veins that
run on round a corner, crystal grains, layered steel. Nothing is drawn as
a brush stroke; the only lines are ones the material has (grain, veins,
seams, joints), and they follow it.

Each recipe takes (s: uvbake.Surface, N: noise.Noise) and returns a
paint.Out. Weathering suits the stuff: wood wears pale and round at the
edges and takes dents, stone chips, metal polishes bright at the edges and
dulls in the hollows, crystal chips white.
"""

from __future__ import annotations

import numpy as np

from noise import Noise, hash01, smoothstep
from paint import Out, chips, dents, facing, fresh, grime, hexc, lum, mix, planar, ramp, rounded, saturate, wear

RECIPES: dict[str, callable] = {}


def recipe(name: str):
    def add(fn):
        RECIPES[name] = fn
        return fn
    return add


def _ones(s, v=1.0):
    return np.full(len(s), float(v))


# =================================================================== wood


def wood(s, N: Noise, early: str, late: str, *, spacing=0.11, depth=1.25, centre=0.45, arch=0.45,
         contrast=1.0, pores=0.0, knots=0, fibre=0.06, rough=(0.5, 0.7), tone=0.08, end="#000000",
         extra=None):
    """Sawn timber: rings round a pith `depth` studs under the board, the
    rings' wander along the length making cathedral arches on the top and
    end grain at the ends. Returns (albedo, height, rough, late) before
    weathering."""
    p = s.p
    x, y, z = p.T
    zc = z - centre
    r = np.sqrt((y + depth) ** 2 + zc ** 2)
    # wander along the length: arches where it peaks
    r += arch * N.fbm(np.column_stack([x * 0.16, _ones(s, 3.3), _ones(s, 1.7)]), 2)
    r += 0.5 * spacing * N.fbm(p * [0.35, 3.0, 3.0], 3)
    r += 0.07 * spacing * N.fbm(p * [5.0, 7.0, 7.0], 2)

    # knots: branches from the pith out through the board
    knot = np.zeros(len(s))
    kring = np.zeros(len(s))
    rng = np.random.default_rng(N.seed + 11)
    for _ in range(knots):
        kx, kz = rng.uniform(-3.3, 3.3), rng.uniform(-1.2, 1.2)
        R = rng.uniform(0.06, 0.13)
        c = np.array([kx, 0.21, kz])
        d = np.array([rng.uniform(-0.15, 0.15), 0.21 + depth, kz - centre])
        d /= np.linalg.norm(d)
        q = p - c
        rho = np.linalg.norm(q - np.outer(q @ d, d), axis=1)
        r += 1.4 * R * np.exp(-(rho / (2.0 * R)) ** 2)
        inside = 1 - smoothstep(R * 0.85, R * 1.05, rho)
        knot = np.maximum(knot, inside)
        kring = np.maximum(kring, inside * (0.5 + 0.5 * np.cos(rho / (R * 0.22) * np.pi)))
        kring = np.maximum(kring, np.exp(-((rho - R) / (0.12 * R)) ** 2))  # the dark rim

    ring = r / spacing
    k = np.floor(ring)
    t = ring - k
    strength = 0.55 + 0.45 * hash01(k.astype(np.int64) + 1000, N.seed)
    latew = smoothstep(0.5, 0.88, t) * (1 - smoothstep(0.95, 1.0, t)) * strength

    col = mix(hexc(early), hexc(late), np.clip(latew * contrast, 0, 1))
    # fibres along the grain and broad tone
    fib = N.fbm(p * [2.5, 80, 80], 2)
    col *= (1 + fibre * fib)[:, None]
    col *= (1 + tone * N.fbm(p * [0.25, 1.2, 1.2], 3))[:, None]
    h = -0.0022 * (1 - latew) + 0.0006 * fib

    if pores:
        d1, _, ids, _ = N.cells(p, 0.016, 1.0, (5.0, 1.0, 1.0))
        pore = (1 - smoothstep(0.18, 0.32, d1)) * (hash01(ids, N.seed + 3) < pores) * (1 - 0.7 * latew)
        col *= (1 - 0.35 * pore)[:, None]
        h -= 0.003 * pore

    if knots:
        kc = mix(hexc(late) * 0.85, hexc(late) * 0.45, kring)
        col = mix(col, kc, knot)
        col = mix(col, col * 0.55, kring * (1 - knot) * 0.8)
        h += 0.0015 * knot

    # end grain: darker, with open pores
    endg = facing(s, 0)
    col = mix(col, col * 0.78 + hexc(end) * 0.1, endg * 0.8)
    d1, _, ids, _ = N.cells(p, 0.012)
    hole = (1 - smoothstep(0.15, 0.3, d1)) * (hash01(ids, N.seed + 4) < 0.35) * endg
    col *= (1 - 0.3 * hole)[:, None]
    h -= 0.002 * hole

    rgh = np.interp(latew, [0, 1], [rough[1], rough[0]]) + 0.12 * endg
    if extra:
        col, h, rgh = extra(col, h, rgh)
    return col, h, rgh, latew


def wood_weather(s, N: Noise, col, h, rgh, *, pale="#E8D2B0", dent=0.05, round_=0.05):
    """Worn timber: edges rounded and pale, a few dents, grime underneath,
    fresh breaks splintered and clean."""
    w = wear(s, N, 0.045)
    col = mix(col, saturate(mix(col, hexc(pale), 0.25), 0.8), w * 0.6)
    h = h + rounded(s, round_, 0.012)
    dm = dents(s, N, 0.3, dent, 0.3)
    h = h - 0.004 * dm
    col = col * (1 - 0.03 * dm)[:, None]
    g = grime(s, N)
    col = col * (1 - 0.18 * g)[:, None]
    rgh = rgh + 0.08 * w
    br = fresh(s)
    if br.any():
        spl = N.fbm(s.p * [6, 40, 40], 4)
        col = mix(col, mix(col, hexc(pale), 0.35) * (1 + 0.15 * spl)[:, None], br)
        h = np.where(br > 0, 0.012 * spl, h)
        rgh = np.where(br > 0, 0.85, rgh)
    return np.clip(col, 0, 1), h, np.clip(rgh, 0, 1)


def _wood_out(s, N, col, h, rgh, **kw):
    col, h, rgh = wood_weather(s, N, col, h, rgh, **kw)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("balsa")
def balsa(s, N):
    col, h, rgh, _ = wood(s, N, "#E9C79A", "#D3A570", spacing=0.2, contrast=0.55, fibre=0.07, tone=0.06,
                          rough=(0.66, 0.78), depth=2.4)
    return _wood_out(s, N, col, h, rgh, pale="#F4E2C4", dent=0.09)


@recipe("pine")
def pine(s, N):
    col, h, rgh, _ = wood(s, N, "#E5B477", "#B86A30", spacing=0.13, contrast=1.0, knots=3, fibre=0.05,
                          rough=(0.48, 0.68))
    return _wood_out(s, N, col, h, rgh, pale="#F2D3A4")


@recipe("oak")
def oak(s, N):
    col, h, rgh, _ = wood(s, N, "#B9794A", "#7A4426", spacing=0.085, contrast=0.85, pores=0.55, fibre=0.07,
                          rough=(0.5, 0.66), depth=1.6)
    return _wood_out(s, N, col, h, rgh, pale="#D9B48C")


# =================================================================== stone


def stone_weather(s, N: Noise, col, h, rgh, *, inner: str, chip=0.06, reach=0.07, wear_w=0.04, dirt=0.2):
    """Stone: chipped edges showing paler stone inside, softened rims,
    grime underneath; fresh breaks rough and clean."""
    cm = chips(s, N, chip, reach, 0.05)
    w = wear(s, N, wear_w)
    inside = hexc(inner)
    col = mix(col, mix(col, inside, 0.4), cm)
    col = mix(col, col * 1.06, w * 0.5)
    rough = N.fbm(s.p * 60, 3)
    h = h + rounded(s, 0.035, 0.006) - cm * (0.012 + 0.004 * rough)
    rgh = rgh + 0.15 * cm
    g = grime(s, N)
    col = col * (1 - dirt * g)[:, None]
    br = fresh(s)
    if br.any():
        bump = N.fbm(s.p * 25, 4)
        col = mix(col, mix(col, inside, 0.3) * (1 + 0.1 * bump)[:, None], br)
        h = np.where(br > 0, 0.01 * bump, h)
        rgh = np.where(br > 0, 0.9, rgh)
    return np.clip(col, 0, 1), h, np.clip(rgh, 0, 1)


@recipe("granite")
def granite(s, N):
    p = s.p
    q = N.warp(p, 0.015, 6.0, 2)
    # a fine matrix of quartz and feldspar, larger feldspar crystals, and
    # dark mica gathered in clots
    d1, d2, ids, _ = N.cells(q, 0.03, 1.0)
    e1, e2, big, _ = N.cells(q, 0.085, 0.9)
    clot = smoothstep(-0.1, 0.6, N.fbm(p * 2.2, 3))
    pick = hash01(ids, N.seed)
    feld = ramp(hash01(ids, N.seed + 1), [(0, "#9C8A94"), (1, "#B8A6AC")])
    quartz = ramp(hash01(ids, N.seed + 2), [(0, "#C4C0C8"), (1, "#DAD6DC")])
    dark = ramp(hash01(ids, N.seed + 3), [(0, "#242028"), (1, "#3E3844")])
    is_dark = pick < 0.08 + 0.3 * clot
    col = np.where(is_dark[:, None], dark, np.where((pick < 0.65)[:, None], quartz, feld))
    phen = (hash01(big, N.seed + 4) < 0.18) & (e1 < 0.55)
    pcol = ramp(hash01(big, N.seed + 5), [(0, "#A88E96"), (1, "#C6AEB2")])
    col = np.where(phen[:, None], pcol, col)
    edge = smoothstep(0.0, 0.1, d2 - d1)
    col = col * (0.9 + 0.1 * edge)[:, None]
    col *= (1 + 0.05 * N.fbm(p * 0.8, 3))[:, None]
    fine = N.fbm(p * 90, 2)
    col *= (1 + 0.04 * fine)[:, None]
    h = 0.0008 * (~is_dark) - 0.0008 * (1 - edge) + 0.0003 * fine
    rgh = np.where(is_dark, 0.42, np.where(pick < 0.65, 0.32, 0.5)) + 0.04 * fine
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#C8BEC8")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("marble")
def marble(s, N):
    p = s.p

    ang = np.radians(28)
    rot = np.array([[np.cos(ang), 0, -np.sin(ang)], [0, 1, 0], [np.sin(ang), 0, np.cos(ang)]])
    pr = p @ rot.T

    def veins(freq, width, warp, wscale):
        q = N.warp(pr, warp, wscale, 5)
        v = np.abs(N.perlin(q * freq * np.array([0.35, 1.0, 1.0])))
        wv = width * (0.25 + 1.5 * smoothstep(-0.5, 0.7, N.fbm(pr * 1.3, 3)))
        line = 1 - smoothstep(0.0, wv, v)
        halo = 1 - smoothstep(0.0, wv * 6, v)
        return line * smoothstep(0.0, 0.5, wv / width), halo

    main, halo = veins(0.55, 0.035, 0.45, 0.6)
    sub, subhalo = veins(1.4, 0.03, 0.25, 1.2)
    hair, _ = veins(3.2, 0.03, 0.12, 2.5)
    fade = smoothstep(-0.5, 0.4, N.fbm(p * 0.45, 2))  # veins thin out and vanish
    sub *= 0.7 * fade
    hair *= 0.35 * smoothstep(0.0, 0.6, N.fbm(p * 0.8, 2))
    cloud = N.fbm(p * 0.9, 4)
    col = ramp(0.5 + 0.5 * cloud, [(0, "#E0DAE4"), (0.5, "#ECE8EF"), (1, "#F8F6F9")])
    col = mix(col, hexc("#C9C2CF"), np.clip(halo * 0.35 + subhalo * 0.15, 0, 1))
    veinc = ramp(N.fbm(p * 2, 2) * 0.5 + 0.5, [(0, "#4F4858"), (1, "#7E7688")])
    col = mix(col, veinc, np.clip(main * 0.9 + sub * 0.6 + hair * 0.5, 0, 1))
    col = mix(col, hexc("#EADFD0"), smoothstep(0.3, 0.9, N.fbm(p * 0.5, 2)) * 0.2)
    vein = np.clip(main + sub + hair, 0, 1)
    h = -0.0006 * vein
    rgh = 0.16 + 0.1 * vein + 0.03 * N.fbm(p * 30, 2)
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#FFFFFF", chip=0.05, reach=0.05, dirt=0.12)
    return Out(col, h, rgh, _ones(s, 0))


# =================================================================== metal


def metal_weather(s, N: Noise, col, h, rgh, met, *, bright=0.12, polish=0.15, dull="#000000", dull_k=0.0):
    """Metal: edges rubbed bright and smooth, a few dings, hollows and the
    underside dulled; fresh breaks grey and crystalline."""
    w = wear(s, N, 0.03)
    col = mix(col, np.clip(col * (1 + bright), 0, 1), w)
    rgh = rgh - polish * w
    h = h + rounded(s, 0.02, 0.004)
    dm = dents(s, N, 0.35, 0.04, 0.4)
    h = h - 0.004 * dm
    g = grime(s, N, 0.5)
    col = mix(col, col * 0.7 + hexc(dull) * 0.3 if dull_k else col * 0.8, g * (0.35 + dull_k))
    rgh = rgh + 0.12 * g
    met = met * (1 - 0.25 * g * (1 if dull_k else 0.4))
    br = fresh(s)
    if br.any():
        grain = N.cells(s.p, 0.012)
        sp = hash01(grain[2], N.seed + 9)
        col = mix(col, mix(col, np.array([0.72, 0.72, 0.74]), 0.5) * (0.85 + 0.3 * sp)[:, None], br)
        h = np.where(br > 0, 0.004 * (sp - 0.5) + 0.006 * N.fbm(s.p * 20, 3), h)
        rgh = np.where(br > 0, 0.55, rgh)
        met = np.where(br > 0, 0.9, met)
    return np.clip(col, 0, 1), h, np.clip(rgh, 0.03, 1), np.clip(met, 0, 1)


def brushed(s, N: Noise, scale=1.0):
    """Fine brushing along the length (the plate's rolling direction)."""
    return N.fbm(s.p * [1.5 * scale, 260 * scale, 260 * scale], 2)


@recipe("steel")
def steel(s, N):
    p = s.p
    b = brushed(s, N)
    mott = N.fbm(p * [0.4, 1.5, 1.5], 4)
    col = ramp(0.5 + 0.3 * mott + 0.1 * b, [(0, "#8E939E"), (0.5, "#A9AEB8"), (1, "#C3C7CF")])
    h = 0.0004 * b
    rgh = 0.32 + 0.05 * b + 0.05 * mott
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 0.95))
    return Out(col, h, rgh, met)


@recipe("gold")
def gold(s, N):
    p = s.p
    # hammered: shallow overlapping dimples, each a little facet
    d1, d2, ids, cen = N.cells(p, 0.16, 0.9)
    dimple = d1 ** 2
    tone = N.fbm(p * 0.6, 3)
    col = ramp(0.55 + 0.35 * tone - 0.2 * dimple, [(0, "#C88A22"), (0.5, "#E8AE3E"), (1, "#FAD47E")])
    h = 0.016 * dimple + 0.0004 * N.fbm(p * 80, 2)
    rgh = 0.18 + 0.06 * N.fbm(p * 4, 3) + 0.05 * (1 - dimple)
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 1.0), bright=0.08)
    return Out(col, h, rgh, met)


# =================================================================== gems


def gem_weather(s, N: Noise, col, h, rgh, *, frost="#FFFFFF", chip=0.05, reach=0.05):
    """Crystal: polished faces, edges chipped into white frosted flakes,
    a few nicks, grime only underneath; fresh breaks frosted and stepped."""
    cm = chips(s, N, chip, reach, 0.04)
    col = mix(col, mix(col, hexc(frost), 0.35), cm)
    h = h + rounded(s, 0.012, 0.002) - 0.008 * cm
    rgh = rgh + 0.35 * cm
    g = grime(s, N, 0.4)
    col = col * (1 - 0.12 * g)[:, None]
    br = fresh(s)
    if br.any():
        # conchoidal: rippled shells
        d1, d2, ids, cen = N.cells(s.p, 0.08)
        shell = np.sin(np.linalg.norm(s.p - cen, axis=1) * 120) * 0.5 + 0.5
        col = mix(col, mix(col, hexc(frost), 0.3) * (0.92 + 0.12 * shell)[:, None], br)
        h = np.where(br > 0, 0.002 * shell + 0.004 * d1, h)
        rgh = np.where(br > 0, 0.4, rgh)
    return np.clip(col, 0, 1), h, np.clip(rgh, 0.03, 1)


def gem(s, N: Noise, stops, *, grain=0.35, inclusions=0.0, zoning=0.0, silk=0.0, cloud=0.25):
    """A polished slab of one crystal: colour depth in soft clouds,
    optional growth zoning (bands following the crystal's growth, curved
    and faint), inclusions and silk. `grain` sets how broad the colour
    clouds are."""
    p = s.p
    k = 0.35 / grain
    depth = N.fbm(p * np.array([0.5, 0.9, 0.7]) * k, 5)
    t = 0.5 + 0.45 * depth
    if zoning:
        field = N.fbm(p * [0.25, 0.5, 0.35], 2)
        band = np.sin(field * 22 + p[:, 1] * 6) * 0.5 + 0.5
        t += zoning * (band - 0.5) * smoothstep(-0.4, 0.4, N.fbm(p * 0.6, 2))
    col = ramp(t, stops)
    if cloud:
        milk = smoothstep(0.25, 0.9, N.fbm(p * 1.4, 4))
        col = mix(col, saturate(col * 1.2, 0.6), milk * cloud)
    h = 0.0002 * depth
    if inclusions:
        q = N.warp(p, 0.08, 3.0)
        inc = smoothstep(0.6, 0.88, N.fbm(q * 7, 4)) * inclusions
        col = mix(col, col * 0.5, inc)
    if silk:
        ang = np.array([[1, 0, 0.0], [0.5, 0, 0.866], [-0.5, 0, 0.866]])
        sk = np.zeros(len(s))
        for a in ang:
            sk += smoothstep(0.97, 1.0, np.abs(np.sin(p @ a * 220 + 6 * N.fbm(p * 3, 2)))) * \
                smoothstep(0.3, 0.8, N.fbm(p * 1.2, 2))
        col = mix(col, np.clip(col * 1.35 + 0.06, 0, 1), np.clip(sk, 0, 1) * silk)
    rgh = 0.06 + 0.04 * N.fbm(p * 20, 2)
    return col, h, rgh


@recipe("ruby")
def ruby(s, N):
    col, h, rgh = gem(s, N, [(0, "#5E0712"), (0.45, "#A8142A"), (0.75, "#D8283C"), (1, "#F2627A")],
                      silk=0.35, inclusions=0.25, grain=0.5)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFD6DE")
    return Out(col, h, rgh, _ones(s, 0))


# =================================================================== elemental


@recipe("magma")
def magma(s, N):
    p = s.p
    q = N.warp(p, 0.14, 1.1, 3)
    d1, d2, ids, _ = N.cells(q, 0.55, 0.95)
    e1, e2, _, _ = N.cells(q, 0.24, 0.95)
    split = hash01(ids, N.seed + 2) < 0.55  # some plates have cracked again
    gap = np.minimum((d2 - d1) * 0.55, np.where(split, (e2 - e1) * 0.24 + 0.01, 9.0))
    width = 0.008 + 0.022 * smoothstep(-0.3, 0.7, N.fbm(p * 1.1, 3))
    width *= 0.7 + 0.6 * smoothstep(-0.5, 0.5, N.fbm(q * 6, 2))
    crack = 1 - smoothstep(0.0, width, gap)
    hot = 0.35 + 0.65 * smoothstep(-0.4, 0.5, N.fbm(p * 0.7, 3))
    rope = N.fbm(q * [6, 6, 6], 4)
    crust = ramp(0.5 + 0.5 * rope, [(0, "#141010"), (0.55, "#261C1A"), (1, "#3D302C")])
    # the cracks have cooled to dull red rock, unlit (no glowing cracks);
    # the heat shows only in round vents sunk in some plates, molten in the
    # middle and crusting over toward the rim
    col = mix(crust, hexc("#4A1A12"), crack * 0.8)
    v1, _, vid, _ = N.cells(p, 0.85, 0.9)
    vent_r = 0.16 + 0.14 * hash01(vid, N.seed + 5)
    vents = (hash01(vid, N.seed + 4) < 0.55) * (1 - smoothstep(vent_r * 0.55, vent_r, v1))
    glowc = ramp(vents * hot, [(0, "#6A1406"), (0.45, "#D8461A"), (0.8, "#FF9A2A"), (1, "#FFE07A")])
    col = mix(col, glowc, vents)
    vesicle, _ = N.specks(p, 0.04, 0.3, 0.35)
    col = col * (1 - 0.45 * vesicle * (1 - vents))[:, None]
    h = 0.014 * smoothstep(0.0, 0.18, gap) + 0.003 * rope - 0.003 * vesicle - 0.008 * vents
    rgh = 0.88 - 0.35 * vents
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#3A2A26", dirt=0.05)
    emit = np.clip(vents * hot, 0, 1)
    return Out(col, h, rgh, _ones(s, 0), emit, (1.0, 0.42, 0.1), 1.8)
