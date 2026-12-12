"""The rest of the materials (see materials.py for the families' shared
painting and weathering). Importing this registers its recipes."""

from __future__ import annotations

import numpy as np
from scipy.spatial import cKDTree

from materials import (
    _ones, gem, gem_weather, metal_weather, recipe, stone_weather, wood, wood_weather,
)
from noise import Noise, hash01, smoothstep
from paint import Out, facing, fresh, hexc, lum, mix, planar, ramp, saturate, wear

TOP = 0.21  # the block's top, studs above its middle


# =================================================================== helpers


def segdist(q: np.ndarray, a, b) -> np.ndarray:
    """Distance from 2D points q (K, 2) to the segment a-b."""
    a = np.asarray(a, float)
    b = np.asarray(b, float)
    ab = b - a
    t = np.clip(((q - a) @ ab) / max(ab @ ab, 1e-12), 0, 1)
    return np.linalg.norm(q - (a + t[:, None] * ab), axis=1)


def on_top(s) -> np.ndarray:
    return facing(s, 1, 1)


def scales(q: np.ndarray, pitch: float, row: float, radius: float):
    """Overlapping scales on a 2D plane, rows along the first axis, each
    scale lying over the one behind it (toward -x). Returns (local (K, 2)
    relative to the scale's centre in units of radius, scale id)."""
    r = np.floor(q[:, 1] / row)
    best_x = np.full(len(q), -np.inf)
    loc = np.zeros_like(q)
    sid = np.zeros(len(q), np.int64)
    for dr in (-1, 0, 1):
        rr = r + dr
        off = (rr % 2) * 0.5 * pitch
        c0 = np.floor((q[:, 0] - off) / pitch)
        for dc in (-1, 0, 1, 2):
            cc = c0 + dc
            cx = cc * pitch + off
            cz = (rr + 0.5) * row
            d = np.column_stack([q[:, 0] - cx, q[:, 1] - cz]) / radius
            inside = (d[:, 0] ** 2 * 0.8 + d[:, 1] ** 2) < 1
            take = inside & (cx > best_x)
            best_x = np.where(take, cx, best_x)
            loc[take] = d[take]
            sid[take] = (rr[take].astype(np.int64) * 7919 + cc[take].astype(np.int64)) & 0x7FFFFFFF
    return loc, sid


# ---------------------------------------------------------------- runes

# Glyphs as strokes in a box 0..0.6 wide, 0..1 tall (carved letters).
GLYPHS = [
    [((0, 0), (0, 1)), ((0, 1), (0.6, 0.7)), ((0, 0.6), (0.6, 0.3))],
    [((0, 0), (0, 1)), ((0, 1), (0.6, 0.6)), ((0.6, 0.6), (0.6, 0))],
    [((0.3, 0), (0.3, 1)), ((0.3, 0.7), (0, 1)), ((0.3, 0.7), (0.6, 1))],
    [((0, 0), (0, 1)), ((0, 1), (0.5, 0.75)), ((0.5, 0.75), (0, 0.5))],
    [((0.3, 0), (0.3, 1)), ((0, 0.75), (0.6, 0.45))],
    [((0, 0), (0, 1)), ((0.6, 0), (0.6, 1)), ((0, 1), (0.6, 0)), ((0, 0), (0.6, 1))],
    [((0, 0), (0.6, 1)), ((0.6, 0), (0, 1))],
    [((0.3, 0), (0.3, 1)), ((0.3, 1), (0, 0.7)), ((0.3, 0.6), (0.6, 0.3))],
    [((0, 0.5), (0.3, 1)), ((0.3, 1), (0.6, 0.5)), ((0.6, 0.5), (0.3, 0)), ((0.3, 0), (0, 0.5))],
    [((0, 0), (0, 1)), ((0, 0.5), (0.6, 1)), ((0, 0.5), (0.6, 0))],
    [((0, 1), (0.6, 0.5)), ((0.6, 0.5), (0, 0)), ((0.3, 1), (0.3, 0))],
    [((0.6, 1), (0, 0.6)), ((0, 0.6), (0.6, 0.3)), ((0.6, 0.3), (0, 0))],
]


def carve(q: np.ndarray, where: np.ndarray, places, size: float, width: float, rng) -> np.ndarray:
    """Groove depth 0..1 of glyphs carved at `places` (x, z centres) on a
    plane; only points in `where` are looked at."""
    g = np.zeros(len(q))
    idx = np.nonzero(where)[0]
    sub = q[idx]
    for (cx, cz) in places:
        glyph = GLYPHS[rng.integers(len(GLYPHS))]
        near = (np.abs(sub[:, 0] - cx) < size) & (np.abs(sub[:, 1] - cz) < size)
        if not near.any():
            continue
        pts = sub[near]
        d = np.full(len(pts), 9.0)
        for a, b in glyph:
            a = np.array([cx + (a[0] - 0.3) * size, cz + (a[1] - 0.5) * size])
            b = np.array([cx + (b[0] - 0.3) * size, cz + (b[1] - 0.5) * size])
            d = np.minimum(d, segdist(pts, a, b))
        v = np.clip(1 - d / width, 0, 1)
        g[idx[near]] = np.maximum(g[idx[near]], v)
    return g


# =================================================================== woods


@recipe("heartwood")
def heartwood(s, N):
    col, h, rgh, late = wood(s, N, "#9C5A2E", "#5A2A14", spacing=0.06, depth=0.9, arch=0.3, contrast=0.9,
                             pores=0.3, fibre=0.06, rough=(0.42, 0.6))
    # resin canals: thin amber pockets along the grain, a few still warm
    d1, _, ids, _ = N.cells(s.p, 0.05, 1.0, (9.0, 1.0, 1.0))
    keep = hash01(ids, N.seed + 31) < 0.05
    resin = (1 - smoothstep(0.1, 0.25, d1)) * keep
    col = mix(col, hexc("#B8661E"), resin * 0.7)
    h = h - 0.002 * resin
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#C98A5A")
    rgh = rgh - 0.2 * resin
    return Out(col, h, rgh, _ones(s, 0), resin * 0.4, (1.0, 0.6, 0.2), 0.5)


@recipe("moonwood")
def moonwood(s, N):
    col, h, rgh, late = wood(s, N, "#CDD5EA", "#8E9BC2", spacing=0.15, depth=2.0, contrast=0.75, fibre=0.03,
                             tone=0.06, rough=(0.3, 0.5))
    # a pale lustre on the late wood, like the sheen on silver birch
    col = mix(col, hexc("#E8EEFF"), late * 0.15)
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#EEF2FF")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("livingwood")
def livingwood(s, N):
    col, h, rgh, late = wood(s, N, "#94A45E", "#566A2E", spacing=0.12, depth=1.4, contrast=0.8, fibre=0.06,
                             rough=(0.5, 0.7), knots=1)
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#C8D49A")
    # moss: in the grain's hollows, along the lower edges and the ends
    p = s.p
    patch = N.fbm(p * 1.3, 4) + 0.6 * smoothstep(0.0, -0.2, p[:, 1]) + 0.4 * facing(s, 0) + 0.5 * (1 - late)
    tuft = N.fbm(p * 70, 3)
    moss = smoothstep(0.75, 1.05, patch + 0.25 * tuft)
    mcol = ramp(0.5 + 0.5 * tuft, [(0, "#2E4A16"), (0.5, "#4E7A22"), (1, "#86B040")])
    col = mix(col, mcol, moss)
    h = h + moss * (0.004 + 0.003 * tuft)
    rgh = np.maximum(rgh, moss * 0.9)
    return Out(np.clip(col, 0, 1), h, rgh, _ones(s, 0))


@recipe("enchantedbark")
def enchantedbark(s, N):
    p = s.p
    q = N.warp(p, 0.05, 1.5, 3)
    # long furrows running with the trunk, joining and parting
    f1 = np.abs(N.perlin(q * [0.7, 7.0, 7.0]))
    f2 = np.abs(N.perlin(q * [1.1, 11.0, 11.0] + 7.7))
    furrow = np.maximum(1 - smoothstep(0.0, 0.16, f1), 0.7 * (1 - smoothstep(0.0, 0.12, f2)))
    # cross cracks break the ridges into long plates
    d1, d2, ids, _ = N.cells(q, 0.2, 0.9, (4.0, 1.0, 1.0))
    crack = (1 - smoothstep(0.0, 0.08, d2 - d1)) * 0.5
    furrow = np.clip(np.maximum(furrow, crack), 0, 1)
    plate_t = hash01(ids, N.seed + 41)
    ridge = N.fbm(p * [3, 40, 40], 3)
    bark = ramp(0.35 + 0.3 * plate_t + 0.25 * ridge, [(0, "#2A1C14"), (0.5, "#4A3426"), (1, "#76583F")])
    lichen = smoothstep(0.55, 0.9, N.fbm(p * 1.2, 4)) * (1 - furrow)
    bark = mix(bark, hexc("#6E7A5A"), lichen * 0.35)
    col = mix(bark, hexc("#140C08"), furrow * 0.85)
    h = 0.02 * (1 - furrow) + 0.003 * ridge
    # sap: beads of glowing resin caught deep in a few furrows
    seep = smoothstep(0.3, 0.7, N.fbm(p * [0.5, 2, 2], 3))
    bead, _ = N.specks(p, 0.06, 0.5, 0.6)
    sap = smoothstep(0.7, 0.95, furrow) * seep * np.maximum(bead, 0.35)
    col = mix(col, hexc("#E8A040"), sap * 0.85)
    h = h + 0.004 * sap
    rgh = 0.86 - 0.55 * sap
    # the ends show the wood inside, ringed, with the bark round it
    wcol, wh, wr, _ = wood(s, N, "#A8744A", "#6A4028", spacing=0.07, depth=0.6, centre=0.0, arch=0.1)
    endf = facing(s, 0) * smoothstep(0.03, 0.08, s.edge)
    col = mix(col, wcol, endf)
    h = h * (1 - endf) + wh * endf
    rgh = rgh * (1 - endf) + wr * endf
    sap = sap * (1 - endf)
    col, h, rgh = wood_weather(s, N, col, h, rgh, pale="#8A6A50", dent=0.0)
    return Out(col, h, rgh, _ones(s, 0), sap, (1.0, 0.7, 0.3), 1.0)


# =================================================================== stone


@recipe("brick")
def brick(s, N):
    p = s.p
    x, y, z = p.T
    pz, px, joint = 0.39, 0.86, 0.034
    zz = z + 1.64 + 0.05
    course = np.floor(zz / pz)
    xx = x + (course % 2) * px * 0.5 + 0.13
    k = np.floor(xx / px)
    fx, fz = xx - k * px, zz - course * pz
    border = np.minimum.reduce([fx, px - fx, fz, pz - fz])
    jitter = 0.006 * N.fbm(p * 30, 2)
    mortar = 1 - smoothstep(joint * 0.5 - 0.004, joint * 0.5 + 0.004, border + jitter)
    bid = (course.astype(np.int64) * 131 + k.astype(np.int64)) & 0x7FFFFFFF
    tone = hash01(bid, N.seed)
    bcol = ramp(tone, [(0, "#8E3E2C"), (0.4, "#A9533A"), (0.75, "#BE6A4A"), (1, "#C98060")])
    fire = N.fbm(p * 6, 3)
    bcol = bcol * (1 + 0.1 * fire)[:, None]
    sp, _ = N.specks(p, 0.03, 0.35, 0.35)
    bcol = mix(bcol, bcol * 0.55, sp * 0.7)
    flash = smoothstep(0.4, 0.9, N.fbm(p * 1.1 + tone[:, None] * 3, 2)) * (tone > 0.6)
    bcol = mix(bcol, hexc("#5A2A22"), flash * 0.35)
    sand = N.fbm(p * 80, 2)
    mcol = ramp(0.5 + 0.4 * sand, [(0, "#9C948A"), (1, "#C4BCB0")])
    col = mix(bcol, mcol, mortar)
    arris = smoothstep(joint * 0.5, joint * 0.5 + 0.03, border)
    h = 0.006 * arris + 0.0008 * fire - 0.002 * mortar + 0.0006 * sand * mortar
    rgh = 0.8 + 0.08 * mortar
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#D08A6A", dirt=0.25)
    return Out(col, h, rgh, _ones(s, 0))


@recipe("concrete")
def concrete(s, N):
    p = s.p
    d1, d2, ids, _ = N.cells(p, 0.022, 1.0)
    agg = hash01(ids, N.seed + 1)
    stone_c = ramp(hash01(ids, N.seed + 2), [(0, "#7E7682"), (0.5, "#A49CA6"), (1, "#C2BBC2")])
    paste = ramp(0.5 + 0.4 * N.fbm(p * 1.2, 4), [(0, "#948C96"), (1, "#B0A8B2")])
    show = (agg < 0.25) * (1 - smoothstep(0.35, 0.5, d1))
    col = mix(paste, stone_c, show * 0.6)
    pores, _ = N.specks(p, 0.03, 0.18, 0.3)
    col = mix(col, col * 0.4, pores)
    col *= (1 + 0.05 * N.fbm(p * 40, 2))[:, None]
    h = 0.001 * show - 0.004 * pores + 0.0005 * N.fbm(p * 60, 2)
    rgh = 0.88 - 0.05 * show
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#C8C0C8", dirt=0.25)
    return Out(col, h, rgh, _ones(s, 0))


def ammonite(q, c, R, turn):
    """Shell (0..1) and rib height of an ammonite imprint centred at c."""
    d = q - np.asarray(c)
    ca, sa = np.cos(turn), np.sin(turn)
    d = np.column_stack([d[:, 0] * ca - d[:, 1] * sa, d[:, 0] * sa + d[:, 1] * ca])
    r = np.linalg.norm(d, axis=1) + 1e-6
    th = np.arctan2(d[:, 1], d[:, 0])
    b = 0.18
    whorl = (np.log(np.maximum(r / (R * 0.06), 1e-6)) / (2 * np.pi * b) - th / (2 * np.pi))
    frac = whorl - np.floor(whorl)
    inside = 1 - smoothstep(R * 0.95, R, r)
    ribs = 0.5 + 0.5 * np.cos(th * 34 + r * 6)
    groove = smoothstep(0.0, 0.08, frac) * smoothstep(0.0, 0.08, 1 - frac)
    return inside, inside * (0.6 * groove + 0.4 * ribs * groove)


def bivalve(q, c, R, turn):
    d = q - np.asarray(c)
    ca, sa = np.cos(turn), np.sin(turn)
    d = np.column_stack([d[:, 0] * ca - d[:, 1] * sa, d[:, 0] * sa + d[:, 1] * ca])
    # a fan: hinge at the origin, opening toward +y
    r = np.linalg.norm(d, axis=1)
    th = np.arctan2(d[:, 0], d[:, 1])
    shape = (np.abs(th) < 1.1) * (r < R * (0.75 + 0.25 * np.cos(th * 1.2)))
    inside = shape.astype(float)
    ribs = 0.5 + 0.5 * np.cos(th * 22)
    growth = 0.5 + 0.5 * np.cos(r / R * 40)
    return inside, inside * (0.7 * ribs + 0.3 * growth) * smoothstep(0.0, 0.2 * R, r)


@recipe("fossil")
def fossil(s, N):
    p = s.p
    bed = np.sin((p[:, 1] + 0.05 * N.fbm(p * [0.5, 0.2, 0.5], 3)) * 55 + 2 * N.fbm(p * 0.4, 2))
    grain, _, gid, _ = N.cells(p, 0.008, 1.0)
    gt = hash01(gid, N.seed)
    base = ramp(0.5 + 0.25 * bed + 0.2 * N.fbm(p * 0.9, 4), [(0, "#A8916A"), (0.5, "#C9B48E"), (1, "#DDCBA8")])
    col = base * (0.92 + 0.14 * gt)[:, None]
    h = 0.0008 * gt + 0.001 * bed
    # shells pressed into the top
    q = planar(s)
    top = on_top(s)
    rng = np.random.default_rng(N.seed + 5)
    shell = np.zeros(len(s))
    relief = np.zeros(len(s))
    spots = [(-2.6, 0.8), (2.3, -0.7), (-0.9, -1.0), (3.2, 1.0), (0.9, 1.05), (-3.3, -0.9)]
    for i, (cx, cz) in enumerate(spots):
        R = rng.uniform(0.28, 0.48) if i % 2 == 0 else rng.uniform(0.18, 0.3)
        f = ammonite if i % 2 == 0 else bivalve
        ins, rel = f(q, (cx + rng.uniform(-0.2, 0.2), cz), R, rng.uniform(0, 2 * np.pi))
        shell = np.maximum(shell, ins * top)
        relief = np.maximum(relief, rel * top)
    scol = ramp(relief, [(0, "#8C6A44"), (1, "#B89466")])
    col = mix(col, scol, shell * 0.85)
    h = h + shell * (-0.006 + 0.006 * relief)
    rgh = 0.86 - 0.08 * shell
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#E6D6B6", dirt=0.2)
    return Out(col, h, rgh, _ones(s, 0))


def slate(s, N, stops):
    p = s.p
    lam = np.sin((p[:, 1] * 0.9 + p[:, 2] * 0.08) * 160 + 3 * N.fbm(p * 1.5, 3))
    cl = N.fbm(p * [0.6, 2, 0.6], 4)
    col = ramp(0.5 + 0.3 * cl + 0.06 * lam, stops)
    col *= (1 + 0.04 * N.fbm(p * 50, 2))[:, None]
    h = 0.0008 * lam + 0.0012 * cl
    return col, h


@recipe("runestone")
def runestone(s, N):
    col, h = slate(s, N, [(0, "#3C4452"), (0.5, "#525C6C"), (1, "#6C7686")])
    q = planar(s)
    top = on_top(s) > 0.5
    rng = np.random.default_rng(N.seed + 7)
    places = []
    for row in (-1.1, 1.1):
        x = -3.4
        while x < 3.4:
            if abs(x) > 0.6 and rng.random() > 0.15:
                places.append((x + rng.uniform(-0.04, 0.04), row + rng.uniform(-0.03, 0.03)))
            x += rng.uniform(0.5, 0.75)
    g = carve(q, top, places, 0.34, 0.034, rng)
    # some runes worn faint, some still bright
    life = smoothstep(-0.5, 0.5, N.fbm(np.column_stack([q[:, 0] * 1.5, q[:, 1], q[:, 0] * 0]), 2))
    col = mix(col, hexc("#1C2430"), g * 0.6)
    glow = smoothstep(0.35, 0.9, g) * (0.25 + 0.75 * life)
    col = mix(col, hexc("#7FE6FF"), glow * 0.7)
    h = h - 0.008 * g
    rgh = 0.62 - 0.2 * glow
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#8A94A2", dirt=0.2)
    return Out(col, h, rgh, _ones(s, 0), glow, (0.45, 0.9, 1.0), 1.2)


@recipe("golemstone")
def golemstone(s, N):
    p = s.p
    d1, d2, ids, _ = N.cells(p, 0.03, 1.0)
    pick = hash01(ids, N.seed)
    col = ramp(0.45 + 0.3 * N.fbm(p * 0.8, 4) + 0.1 * (pick - 0.5),
               [(0, "#6A6A74"), (0.5, "#8A8A94"), (1, "#A6A6AE")])
    col = mix(col, hexc("#4A4A52"), (pick > 0.9) * 0.35)
    h = 0.0018 * N.fbm(p * 8, 4) + 0.0005 * (pick < 0.9)
    q = planar(s)
    top = on_top(s) > 0.5
    rng = np.random.default_rng(N.seed + 3)
    g = np.zeros(len(s))
    for cx in (-2.5, 2.5):
        r = np.linalg.norm(q - [cx, 0.0], axis=1)
        ring = np.clip(1 - np.abs(r - 0.62) / 0.035, 0, 1) * top
        ring2 = np.clip(1 - np.abs(r - 0.5) / 0.02, 0, 1) * top
        g = np.maximum(g, np.maximum(ring, ring2 * 0.8))
        g = np.maximum(g, carve(q, top, [(cx, 0.0)], 0.6, 0.045, rng))
        marks = [(cx + 0.82 * np.cos(a), 0.82 * np.sin(a)) for a in np.linspace(0, 2 * np.pi, 9)[:-1]]
        g = np.maximum(g, carve(q, top, marks, 0.16, 0.022, rng))
    # time has worn the carving shallower in places
    g = g * (0.65 + 0.35 * smoothstep(-0.4, 0.4, N.fbm(p * 2, 2)))
    col = mix(col, hexc("#3A3A40"), g * 0.6)
    ember = smoothstep(0.55, 0.95, g)
    col = mix(col, hexc("#E89A3A"), ember * 0.45)
    moss = smoothstep(0.7, 1.0, N.fbm(p * 1.5, 4) + 0.4 * g) * 0.6
    col = mix(col, hexc("#55703A"), moss * 0.5)
    h = h - 0.009 * g
    rgh = 0.85
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#B8B8C0", dirt=0.3)
    return Out(col, h, rgh, _ones(s, 0), ember * 0.5, (1.0, 0.65, 0.25), 0.8)


def obsidian_base(s, N, stops):
    p = s.p
    q = N.warp(p, 0.3, 0.5, 4)
    flow = np.sin(q @ np.array([0.3, 2.0, 0.6]) * 9)
    sheen = N.fbm(p * [0.4, 1.0, 0.8], 4)
    col = ramp(0.45 + 0.25 * sheen + 0.08 * flow, stops)
    h = 0.0004 * flow
    rgh = 0.05 + 0.03 * N.fbm(p * 20, 2)
    return col, h, rgh, sheen


@recipe("obsidian")
def obsidian(s, N):
    col, h, rgh, sheen = obsidian_base(s, N, [(0, "#0E0A14"), (0.5, "#1E1828"), (1, "#3A2E4C")])
    irid = smoothstep(0.3, 0.8, sheen)
    col = mix(col, hexc("#4A3A6A"), irid * 0.35)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#6A6278")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("titanobsidian")
def titanobsidian(s, N):
    col, h, rgh, sheen = obsidian_base(s, N, [(0, "#08040C"), (0.5, "#140A1C"), (1, "#2A1436")])
    p = s.p
    q = N.warp(p, 0.15, 1.0, 3)
    d1, d2, ids, _ = N.cells(q, 0.7, 0.95)
    gap = (d2 - d1) * 0.7
    on = smoothstep(-0.1, 0.4, N.fbm(p * 0.8, 3))
    width = 0.006 + 0.012 * smoothstep(-0.3, 0.6, N.fbm(p * 1.5, 2))
    seam = (1 - smoothstep(0.0, width, gap)) * on
    # the seams are dark violet glass, unlit (no glowing cracks); the light
    # is in round beads caught in the glass where seams meet
    col = mix(col, hexc("#3A0A4A"), seam * 0.8)
    bead_d, _, bead_id, _ = N.cells(p, 0.55, 0.9)
    bead_r = 0.07 + 0.07 * hash01(bead_id, N.seed + 7)
    bead = (hash01(bead_id, N.seed + 6) < 0.55) * (1 - smoothstep(bead_r * 0.6, bead_r, bead_d))
    bead = bead * (0.4 + 0.6 * on)
    col = mix(col, ramp(bead, [(0, "#8A1A6A"), (0.6, "#E040FF"), (1, "#FFB0F0")]), bead)
    h = h - 0.004 * seam - 0.003 * bead
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#5A4A68")
    return Out(col, h, rgh, _ones(s, 0), np.clip(bead, 0, 1), (0.85, 0.3, 1.0), 1.7)


@recipe("coral")
def coral(s, N):
    p = s.p
    q = N.warp(p, 0.03, 3.0, 2)
    d1, d2, ids, cen = N.cells(q, 0.22, 0.85)
    rel = q - cen
    ang = np.arctan2(rel[:, 2], rel[:, 0]) + 0.5 * np.arctan2(rel[:, 1], np.abs(rel[:, 0]) + 1e-6)
    cup = 1 - smoothstep(0.12, 0.42, d1)
    septa = 0.5 + 0.5 * np.cos(ang * (12 + np.floor(hash01(ids, N.seed) * 8)))
    wall = np.exp(-((d2 - d1) / 0.08) ** 2)
    between = N.fbm(p * 50, 3)
    col = ramp(0.5 + 0.3 * between, [(0, "#D25A4C"), (1, "#F28070")])
    col = mix(col, hexc("#FFC0AC"), cup * (0.25 + 0.5 * septa) * (1 - smoothstep(0.0, 0.1, d1) * 0.5))
    col = mix(col, hexc("#FF9C86"), wall * 0.35)
    col = mix(col, hexc("#8A2E28"), (1 - smoothstep(0.0, 0.12, d1)) * 0.5)
    h = -0.018 * cup + 0.005 * cup * septa + 0.006 * wall + 0.001 * between
    rgh = 0.82
    col, h, rgh = stone_weather(s, N, col, h, rgh, inner="#FFD0C4", dirt=0.15)
    return Out(col, h, rgh, _ones(s, 0))


def scaled_skin(s, N, pitch, row, radius, base_stops, edge_col, keel=True):
    q = planar(s)
    # a slight wander, so the rows bend a little as on a living hide
    q = q + 0.25 * pitch * np.stack([N.fbm(s.p * 0.6, 2), N.fbm(s.p * 0.6 + 17.0, 2)], axis=1)
    loc, sid = scales(q, pitch, row, radius)
    tone = 0.6 * hash01(sid, N.seed) + 0.4 * (0.5 + N.fbm(s.p * 0.5, 3))
    rr = np.sqrt(loc[:, 0] ** 2 * 0.8 + loc[:, 1] ** 2)
    dome = np.clip(1 - rr, 0, 1)
    k = np.exp(-(loc[:, 1] / 0.12) ** 2) * smoothstep(-0.9, 0.2, loc[:, 0]) if keel else 0.0
    col = ramp(0.35 + 0.4 * tone + 0.3 * dome, base_stops)
    col = mix(col, hexc(edge_col), smoothstep(0.75, 1.0, rr) * 0.4)
    h = 0.012 * np.sqrt(dome) + 0.004 * k - 0.006 * smoothstep(0.85, 1.0, rr)
    return col, h, dome, k, tone, rr


@recipe("dragonscale")
def dragonscale(s, N):
    col, h, dome, k, tone, rr = scaled_skin(
        s, N, 0.3, 0.21, 0.2, [(0, "#5A0E18"), (0.5, "#A8283A"), (1, "#E0504A")], "#2A060A")
    col = mix(col, hexc("#FF8A5A"), k * 0.25)
    col *= (1 + 0.05 * N.fbm(s.p * 50, 2))[:, None]
    rgh = 0.45 - 0.15 * dome
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#E8A090", chip=0.06, reach=0.04)
    return Out(col, h, rgh, _ones(s, 0.1))


# =================================================================== metals


@recipe("titanium")
def titanium(s, N):
    p = s.p
    grain = N.fbm(p * 140, 2)
    mott = N.fbm(p * [0.35, 1.0, 1.0], 3)
    col = ramp(0.5 + 0.18 * mott + 0.05 * grain, [(0, "#5E6370"), (0.5, "#6E7380"), (1, "#828794")])
    # heat tint toward the ends, as titanium takes it: straw, bronze, violet, blue
    heat = smoothstep(2.7, 3.96, np.abs(p[:, 0]) + 0.3 * N.fbm(p * [0.8, 2, 2], 3))
    tint = ramp(heat, [(0, "#6E7380"), (0.3, "#B4A068"), (0.55, "#9A6E52"), (0.78, "#6E54A0"), (1, "#4A72B8")])
    col = mix(col, tint, heat * 0.6)
    h = 0.0003 * grain
    rgh = 0.44 + 0.04 * grain
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 0.95))
    return Out(col, h, rgh, met)


@recipe("silver")
def silver(s, N):
    p = s.p
    tone = N.fbm(p * 0.5, 3)
    col = ramp(0.6 + 0.25 * tone, [(0, "#ACB0BA"), (0.5, "#C9CED8"), (1, "#E6EAF0")])
    film = smoothstep(-0.2, 0.9, N.fbm(p * [0.3, 0.6, 0.4], 3)) * smoothstep(0.03, 0.4, s.edge)
    tcol = ramp(film, [(0, "#C9CED8"), (0.5, "#C8C2AE"), (1, "#B2A68E")])
    col = mix(col, tcol, film * 0.18)
    h = 0.0002 * N.fbm(p * 90, 2)
    rgh = 0.14 + 0.1 * film
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, 1 - 0.1 * film, bright=0.06, polish=0.1)
    return Out(col, h, rgh, met)


@recipe("adamantite")
def adamantite(s, N):
    p = s.p
    # etched crystalline metal: big grains, each catching the light a
    # little differently, their boundaries barely there
    q = N.warp(p, 0.04, 2.0, 2)
    d1, d2, ids, _ = N.cells(q, 0.32, 0.9)
    gt = hash01(ids, N.seed)
    border = 1 - smoothstep(0.0, 0.02, d2 - d1)
    col = ramp(0.4 + 0.3 * gt + 0.15 * N.fbm(p * 1.5, 3), [(0, "#227280"), (0.5, "#3FB8C9"), (1, "#86E2EC")])
    col = mix(col, col * 0.8, border * 0.4)
    h = 0.0008 * gt - 0.0015 * border
    rgh = 0.2 + 0.16 * gt
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 0.9))
    return Out(col, h, rgh, met)


@recipe("damascus")
def damascus(s, N):
    p = s.p
    q = N.warp(p, 0.08, 0.6, 3)
    field = 30 * N.fbm(q * [0.22, 0.4, 0.4], 3) + 8 * N.fbm(q * [0.7, 1.0, 1.2], 2)
    phase = 120 * p[:, 1] + field * 4
    band = np.sin(phase + 0.6 * N.fbm(p * 8, 2))
    layer = smoothstep(-0.7, 0.7, band)
    col = mix(hexc("#646872"), hexc("#9EA2AC"), layer)
    col *= (1 + 0.06 * N.fbm(p * [0.5, 2, 2], 3) + 0.03 * N.fbm(p * 40, 2))[:, None]
    h = 0.0005 * layer
    rgh = 0.36 - 0.08 * layer
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, 0.9 + 0.1 * layer)
    return Out(col, h, rgh, met)


@recipe("meteorite")
def meteorite(s, N):
    from PIL import Image as _Image, ImageDraw as _Draw
    from scipy.ndimage import gaussian_filter, map_coordinates
    p = s.p
    # Widmanstatten figure on the cut top: long, thin kamacite lamellae in
    # three directions that interlock, each set a slightly different sheen
    W, H = 2400, 1000
    sx, sz = W / 8.2, H / 3.4
    img = _Image.new("L", (W, H), 0)
    d = _Draw.Draw(img)
    rng = np.random.default_rng(N.seed + 2)
    base = rng.uniform(0, np.pi)
    for _ in range(1400):
        k = int(rng.integers(3))
        a = base + k * np.pi / 3 + rng.normal(0, 0.015)
        L = rng.uniform(0.6, 2.6)
        w = rng.uniform(0.02, 0.06)
        cx, cz = rng.uniform(-4.6, 4.6), rng.uniform(-2.2, 2.2)
        u = np.array([np.cos(a), np.sin(a)])
        v = np.array([-u[1], u[0]])
        corners = [np.array([cx, cz]) + su * u * L / 2 + sv * v * w / 2
                   for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        d.polygon([((c[0] + 4.1) * sx, (c[1] + 1.7) * sz) for c in corners], fill=int(120 + 50 * k))
    arr = np.asarray(img, np.float64)
    soft = gaussian_filter(arr, 1.2)
    xs = (p[:, 0] + 4.1) * sx - 0.5
    zs = (p[:, 2] + 1.7) * sz - 0.5
    lam = map_coordinates(soft, [zs, xs], order=1, mode="nearest") / 255
    covered = smoothstep(0.2, 0.45, lam)
    sheen = np.clip((lam - 0.45) / 0.25, 0, 1)
    col = ramp(0.45 + 0.25 * sheen + 0.08 * N.fbm(p * 4, 2),
               [(0, "#3E3A44"), (0.5, "#6E6A76"), (1, "#8E8A96")])
    plessite = ramp(0.5 + 0.4 * N.fbm(p * 30, 2), [(0, "#34303A"), (1, "#4C4852")])
    col = mix(plessite, col, covered)
    h = 0.0004 * covered
    rgh = 0.34 + 0.14 * (1 - covered)
    crust = 1 - on_top(s)
    d1, _, _, _ = N.cells(p, 0.16, 0.9)
    thumb = d1 ** 2
    ccol = ramp(0.5 + 0.4 * N.fbm(p * 8, 3) - 0.3 * thumb, [(0, "#1A1618"), (0.5, "#2E2628"), (1, "#4A3A34")])
    col = mix(col, ccol, crust)
    h = h * (1 - crust) + crust * (0.01 * thumb + 0.002 * N.fbm(p * 30, 3))
    rgh = rgh * (1 - crust) + crust * 0.8
    met = 0.95 - 0.7 * crust
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met)
    return Out(col, h, rgh, met)


@recipe("mithril")
def mithril(s, N):
    p = s.p
    pearl = N.fbm(p * 0.8, 4)
    col = ramp(0.55 + 0.35 * pearl, [(0, "#8EB8D8"), (0.5, "#B4DAF2"), (1, "#E2F2FF")])
    col = mix(col, hexc("#D8D0F2"), smoothstep(0.3, 0.9, N.fbm(p * 0.6, 3)) * 0.25)
    satin = N.fbm(p * [3, 180, 180], 2)
    h = 0.0002 * satin
    rgh = 0.2 + 0.05 * satin
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 0.95), bright=0.05)
    return Out(col, h, rgh, met)


@recipe("orichalcum")
def orichalcum(s, N):
    p = s.p
    d1, _, _, _ = N.cells(p, 0.15, 0.9)
    dimple = d1 ** 2
    col = ramp(0.55 + 0.3 * N.fbm(p * 0.7, 3) - 0.2 * dimple,
               [(0, "#9E4E26"), (0.5, "#D67E46"), (1, "#F2AA74")])
    h = 0.014 * dimple + 0.0003 * N.fbm(p * 80, 2)
    # verdigris: a broad, uneven mineral film, kept off the handled edges
    field = N.fbm(N.warp(p, 0.25, 0.7, 2) * 0.6, 4) + 0.1 * N.fbm(p * 9, 2)
    pat = smoothstep(0.1, 0.5, field) * smoothstep(0.05, 0.3, s.edge)
    green = ramp(0.5 + 0.5 * N.fbm(p * 4, 2), [(0, "#3A7A6A"), (1, "#5EA690")])
    col = mix(col, green, pat * 0.8)
    rgh = 0.24 + 0.5 * pat
    h = h + 0.002 * pat
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, 1 - 0.95 * pat, bright=0.08)
    return Out(col, h, rgh, met)


@recipe("soulsteel")
def soulsteel(s, N):
    p = s.p
    base = ramp(0.5 + 0.3 * N.fbm(p * [0.4, 1.5, 1.5], 4), [(0, "#28323E"), (0.5, "#3A4A5A"), (1, "#506276")])
    # the hamon: the hardened rim along both long sides, misty, its line wavering
    edge_z = 1.64 - np.abs(p[:, 2])
    line = 0.34 + 0.08 * np.sin(p[:, 0] * 2.6 + 1.5 * N.fbm(p * [0.8, 0, 0.8], 3)) + 0.03 * N.fbm(p * 6, 2)
    hard = 1 - smoothstep(line - 0.1, line + 0.04, edge_z)
    mist = smoothstep(0.2, 0.9, N.fbm(p * [1.5, 4, 4], 3)) * np.exp(-((edge_z - line) / 0.08) ** 2)
    col = mix(base, hexc("#8696AA"), hard * 0.4)
    col = mix(col, hexc("#B4D8DC"), mist * 0.2)
    h = 0.0005 * N.fbm(p * 60, 2)
    rgh = 0.34 - 0.08 * hard + 0.06 * mist
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 0.9))
    return Out(col, h, rgh, met)


@recipe("guardianiron")
def guardianiron(s, N):
    p = s.p
    x, y, z = p.T
    scale = N.fbm(p * 2.2, 4)
    col = ramp(0.5 + 0.35 * scale, [(0, "#3A3640"), (0.5, "#56525E"), (1, "#726E7A")])
    h = 0.0008 * N.fbm(p * 40, 3)
    seams_x = np.array([-1.32, 1.32])
    seam = np.zeros(len(s))
    for sx in seams_x:
        seam = np.maximum(seam, 1 - smoothstep(0.012, 0.022, np.abs(x - sx)))
    rust = np.zeros(len(s))
    for sx in seams_x:
        rust = np.maximum(rust, np.exp(-np.abs(x - sx) / 0.05))
    rust *= smoothstep(-0.1, 0.5, N.fbm(p * 3, 3))
    col = mix(col, hexc("#6A3A22"), rust * 0.5)
    col = mix(col, hexc("#1A181E"), seam * 0.8)
    h = h - 0.006 * seam
    # rivets along the seams and the plate rims
    q = planar(s)
    top = on_top(s) > 0.5
    rv = np.zeros(len(s))
    pts = []
    for sx in seams_x:
        for side in (-0.09, 0.09):
            for zz in np.arange(-1.35, 1.36, 0.3):
                pts.append((sx + side, zz))
    for xx in np.arange(-3.7, 3.71, 0.3):
        if min(abs(xx - sx) for sx in seams_x) < 0.15:
            continue
        for zz in (-1.47, 1.47):
            pts.append((xx, zz))
    pts = np.array(pts)
    tree = cKDTree(pts)
    d, _ = tree.query(q)
    head = np.clip(1 - (d / 0.045) ** 2, 0, 1) * top
    col = mix(col, ramp(head, [(0, "#3A3640"), (1, "#8A8692")]), (head > 0) * 0.9)
    col = mix(col, hexc("#1E1A22"), np.exp(-((d - 0.05) / 0.008) ** 2) * top * 0.6)
    h = h + 0.012 * np.sqrt(head)
    rgh = 0.55 + 0.25 * rust - 0.15 * head
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, 0.85 - 0.6 * rust, dull="#4A2A1A", dull_k=0.15)
    return Out(col, h, rgh, met)


@recipe("molten")
def molten(s, N):
    p = s.p
    q = N.warp(p, 0.2, 0.9, 3)
    skin_on = smoothstep(0.15, 0.5, N.fbm(q * 1.4, 4))
    d1, d2, ids, _ = N.cells(q, 0.18, 0.9)
    raft = skin_on * smoothstep(0.004, 0.014, (d2 - d1) * 0.3)
    cool = smoothstep(0.12, 0.0, s.edge) * 0.35 + 0.45 * smoothstep(0.0, 0.7, N.fbm(p * 0.7, 3))
    heat = np.clip(1 - cool, 0, 1)
    hot = ramp(heat * (0.85 + 0.15 * N.fbm(p * 3, 3)),
               [(0, "#3A0E06"), (0.35, "#8A1E08"), (0.6, "#D0400E"), (0.85, "#F2701C"), (1, "#FF9A3A")])
    scale_c = ramp(N.fbm(p * 12, 2) * 0.5 + 0.5, [(0, "#2A1A16"), (1, "#4E3026")])
    col = mix(hot, scale_c, raft * 0.85)
    h = 0.004 * raft + 0.001 * N.fbm(p * 30, 2)
    rgh = 0.45 + 0.4 * raft
    met = 0.7 * (1 - raft)
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, met, bright=0.0, polish=0.0)
    emit = heat * (1 - raft * 0.85)
    return Out(col, h, rgh, met, np.clip(emit, 0, 1), (1.0, 0.38, 0.08), 1.3)


def glitter(s, N, size, share, radius=0.35):
    m, ids = N.specks(s.p, size, share, radius)
    return m, hash01(ids, N.seed + 99)


@recipe("starlight")
def starlight(s, N):
    p = s.p
    col = ramp(0.55 + 0.35 * N.fbm(p * 0.7, 4), [(0, "#D8C08A"), (0.5, "#F2DEA8"), (1, "#FFF6DA")])
    g, gt = glitter(s, N, 0.016, 0.35)
    col = mix(col, hexc("#FFFFFF"), g * (0.4 + 0.6 * gt))
    h = 0.0004 * N.fbm(p * 80, 2)
    rgh = 0.25 - 0.18 * g
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, _ones(s, 0.95), bright=0.05)
    return Out(col, h, rgh, met, g * gt, (1.0, 0.95, 0.8), 0.8)


@recipe("celestial")
def celestial(s, N):
    p = s.p
    q = N.warp(p, 0.3, 0.8, 4)
    neb = smoothstep(0.1, 0.9, N.fbm(q * 1.1, 5))
    col = ramp(0.4 + 0.4 * N.fbm(p * 1.4, 4), [(0, "#14143A"), (0.5, "#23235E"), (1, "#3A3A8A")])
    col = mix(col, hexc("#6A3AA0"), neb * 0.4)
    g, gt = glitter(s, N, 0.014, 0.3)
    big, bt = glitter(s, N, 0.06, 0.08, 0.3)
    stars = np.clip(g * (0.5 + 0.5 * gt) + big, 0, 1)
    col = mix(col, ramp(gt, [(0, "#FFE6A0"), (1, "#FFFFFF")]), stars)
    h = 0.0004 * N.fbm(p * 60, 2)
    rgh = 0.3 - 0.2 * stars
    col, h, rgh, met = metal_weather(s, N, col, h, rgh, 0.55 + 0.4 * stars)
    return Out(col, h, rgh, met, stars, (1.0, 0.95, 0.85), 0.9)


# =================================================================== gems


@recipe("quartz")
def quartz(s, N):
    col, h, rgh = gem(s, N, [(0, "#D6B4CA"), (0.5, "#F3DCEB"), (1, "#FFF4FA")], grain=0.5, cloud=0.5)
    # columns: long milky veils along the growth direction
    veil = smoothstep(0.3, 0.9, N.fbm(s.p * [0.4, 3, 3], 4))
    col = mix(col, hexc("#FFF8FC"), veil * 0.35)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("amethyst")
def amethyst(s, N):
    col, h, rgh = gem(s, N, [(0, "#3A1A66"), (0.4, "#6A3AAE"), (0.75, "#9A5CD6"), (1, "#D6B8F2")],
                      zoning=0.12, cloud=0.25, grain=0.3, inclusions=0.1)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#E8D8FF")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("emerald")
def emerald(s, N):
    col, h, rgh = gem(s, N, [(0, "#06401E"), (0.45, "#138A44"), (0.75, "#2FBF6A"), (1, "#8AF0B0")],
                      inclusions=0.45, cloud=0.15, grain=0.4)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#D0FFE4")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("sapphire")
def sapphire(s, N):
    col, h, rgh = gem(s, N, [(0, "#0A1E66"), (0.45, "#1A3EAE"), (0.75, "#2F62E0"), (1, "#8AAEFF")],
                      zoning=0.1, silk=0.25, cloud=0.15, grain=0.3, inclusions=0.08)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#D8E4FF")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("topaz")
def topaz(s, N):
    col, h, rgh = gem(s, N, [(0, "#8A4A06"), (0.45, "#D8860E"), (0.75, "#F5A623"), (1, "#FFD88A")],
                      cloud=0.2, inclusions=0.12, grain=0.55)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFF0D0")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("cluster")
def cluster(s, N):
    p = s.p
    q = N.warp(p, 0.03, 3.0, 2)
    d1, d2, ids, cen = N.cells(q, 0.26, 0.95)
    t = hash01(ids, N.seed)
    rel = q - cen
    ang = np.arctan2(rel[:, 2], rel[:, 0]) + t * 6.28
    facet = np.floor((ang / (2 * np.pi) % 1.0) * 6)
    ft = hash01(ids * 7 + facet.astype(np.int64), N.seed + 1)
    col = ramp(0.35 + 0.3 * t + 0.25 * ft + 0.15 * (1 - d1), [(0, "#7458B0"), (0.5, "#C4A6FA"), (1, "#F0E6FF")])
    border = 1 - smoothstep(0.0, 0.06, d2 - d1)
    col = mix(col, hexc("#5A4290"), border * 0.45)
    h = 0.02 * (1 - d1) * (0.6 + 0.4 * t) - 0.004 * border
    rgh = 0.07 + 0.05 * ft
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#F4ECFF")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("lunar")
def lunar(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#A8A0D8"), (0.5, "#CFC8FF"), (1, "#F0EEFF")], cloud=0.6, grain=0.6)
    q = N.warp(p, 0.25, 0.8, 4)
    adul = smoothstep(0.2, 0.8, N.fbm(q * [0.8, 1.2, 1.6], 5))
    col = mix(col, hexc("#9AC8FF"), adul * 0.55)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0), adul * 0.5, (0.6, 0.8, 1.0), 0.6)


def hue(t) -> np.ndarray:
    t = np.asarray(t) % 1.0
    return ramp(t, [(0, "#FF4A6A"), (0.17, "#FFA03A"), (0.33, "#F2F04A"), (0.5, "#4AF08A"),
                    (0.67, "#3AC8FF"), (0.83, "#7A5AFF"), (1, "#FF4A6A")])


@recipe("opal")
def opal(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#DCD4E6"), (0.5, "#F0E8F8"), (1, "#FFFFFF")], cloud=0.4, grain=0.7)
    # play of colour: flame-like flashes, their hue drifting across the stone
    q = N.warp(p, 0.35, 0.9, 5)
    fl = smoothstep(0.55, 0.92, N.ridged(q * 1.6, 3)) * smoothstep(-0.2, 0.5, N.fbm(p * 0.7, 3))
    shade = 0.8 * N.fbm(q * 0.5, 2) + 0.15 * N.fbm(q * 2.5, 2)
    col = mix(col, hue(shade), fl * 0.6)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0), fl * 0.2, (1.0, 1.0, 1.0), 0.4)


@recipe("prism")
def prism(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#DCD8EE"), (0.5, "#F4F0FF"), (1, "#FFFFFF")], cloud=0.25, grain=0.5)
    q = N.warp(p, 0.3, 0.6, 3)
    bloom = smoothstep(-0.15, 0.35, N.fbm(q * 0.7, 4))
    spread = N.fbm(q * 0.4, 2) * 1.5 + q[:, 0] * 0.2
    col = mix(col, hue(spread), bloom * 0.5)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0), bloom * 0.2, (1.0, 1.0, 1.0), 0.4)


@recipe("serpentcrystal")
def serpentcrystal(s, N):
    col, h, dome, k, tone, rr = scaled_skin(
        s, N, 0.36, 0.26, 0.24, [(0, "#3A307E"), (0.5, "#7466E2"), (1, "#B4AAFF")], "#2A2266")
    # crystal scales: flat-faceted, a bright keel, the rims barely darker
    col = mix(col, hexc("#DCD6FF"), k * 0.3)
    h = 0.5 * h
    rgh = 0.08 + 0.08 * (1 - dome)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#E4E0FF")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("aether")
def aether(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#7ACDE6"), (0.5, "#B8F0FF"), (1, "#F0FCFF")], cloud=0.2, grain=0.6)
    q = N.warp(p, 0.4, 0.6, 4)
    cloud = smoothstep(0.1, 0.8, N.fbm(q * [0.9, 1.4, 1.2], 6))
    col = mix(col, hexc("#FFFFFF"), cloud * 0.6)
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0), cloud * 0.3, (0.8, 0.95, 1.0), 0.5)


@recipe("void")
def void(s, N):
    p = s.p
    q = N.warp(p, 0.5, 0.5, 5)
    swirl = N.fbm(q * 1.2, 5)
    col = ramp(0.5 + 0.5 * swirl, [(0, "#06030A"), (0.6, "#160830"), (1, "#3C186C")])
    deep = smoothstep(0.3, 0.9, swirl)
    col = mix(col, hexc("#5A2AA0"), deep * 0.25)
    st, _ = N.specks(p, 0.05, 0.05, 0.2)
    col = mix(col, hexc("#C8B0FF"), st * 0.4)
    h = 0.0003 * swirl
    rgh = 0.05 + 0.02 * swirl
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#3A2A4A")
    return Out(col, h, rgh, _ones(s, 0), np.clip(deep * 0.35 + st * 0.5, 0, 1), (0.6, 0.35, 1.0), 0.7)


@recipe("nebula")
def nebula(s, N):
    p = s.p
    q = N.warp(p, 0.45, 0.6, 5)
    gas1 = smoothstep(0.0, 0.9, N.fbm(q * 0.9, 6))
    gas2 = smoothstep(0.1, 0.9, N.fbm(q * 1.7 + 4, 5))
    col = ramp(0.4 + 0.3 * N.fbm(p * 0.5, 3), [(0, "#0A0618"), (1, "#24103E")])
    col = mix(col, hexc("#C83AA8"), gas1 * 0.6)
    col = mix(col, hexc("#3A6AE0"), gas2 * 0.45)
    col = mix(col, hexc("#FFB0E8"), (gas1 * gas2) * 0.5)
    st, sid = N.specks(p, 0.03, 0.12, 0.22)
    big, _ = N.specks(p, 0.2, 0.06, 0.1)
    stars = np.clip(st * (0.4 + 0.6 * hash01(sid, 5)) + big, 0, 1)
    col = mix(col, hexc("#FFFFFF"), stars)
    h = 0.0003 * gas1
    rgh = 0.05
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#5A3A7A")
    return Out(col, h, rgh, _ones(s, 0), np.clip(stars + gas1 * gas2 * 0.4, 0, 1), (1.0, 0.85, 1.0), 0.9)


# =================================================================== ice and storm


def ice_body(s, N, stops, bubbles=0.2):
    p = s.p
    col, h, rgh = gem(s, N, stops, cloud=0.3, grain=0.9)
    # air bubbles: small pale rings, more of them in milky streaks
    d1, _, ids, _ = N.cells(p, 0.035, 1.0)
    streak = smoothstep(-0.2, 0.6, N.fbm(p * [0.6, 1.5, 1.5], 3))
    keep = hash01(ids, N.seed + 8) < bubbles * (0.3 + 1.2 * streak)
    r = 0.1 + 0.18 * hash01(ids, N.seed + 9)
    ring = np.exp(-((d1 - r) / 0.05) ** 2) * keep
    col = mix(col, hexc("#FFFFFF"), ring * 0.55)
    col = mix(col, hexc("#F0FAFF"), streak * 0.15)
    return col, h + 0.0005 * ring, rgh


def frost(s, N, reach, strength):
    """Frost feathers creeping in from some stretches of the edges."""
    fern = N.ridged(N.warp(s.p, 0.01, 20.0, 2) * 60, 3)
    patch = smoothstep(-0.1, 0.5, N.fbm(s.p * 1.3, 3))
    m = smoothstep(reach * patch, 0.0, s.edge - 0.04 * fern) * smoothstep(0.72, 0.92, fern)
    rim = smoothstep(0.02, 0.0, s.edge) * 0.4
    return np.clip(m * strength * patch + rim, 0, 1)


@recipe("ice")
def ice(s, N):
    col, h, rgh = ice_body(s, N, [(0, "#6AAED0"), (0.5, "#A8DDF5"), (1, "#E8F8FF")])
    f = frost(s, N, 0.09, 0.6)
    col = mix(col, hexc("#F8FDFF"), f * 0.75)
    h = h + 0.002 * f
    rgh = rgh + 0.6 * f
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0))


@recipe("frostheart")
def frostheart(s, N):
    col, h, rgh = ice_body(s, N, [(0, "#1A5A9A"), (0.5, "#3A96E0"), (1, "#8AD8FF")], bubbles=0.12)
    core = smoothstep(1.2, 0.0, np.abs(s.p[:, 2]) + 0.4 * N.fbm(s.p * 0.6, 3))
    col = mix(col, hexc("#9AE6FF"), core * 0.3)
    f = frost(s, N, 0.25, 0.9)
    col = mix(col, hexc("#F4FBFF"), f * 0.65)
    h = h + 0.003 * f
    rgh = rgh + 0.6 * f
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#FFFFFF")
    return Out(col, h, rgh, _ones(s, 0), core * 0.3 * (1 - f), (0.5, 0.85, 1.0), 0.6)


def lichtenberg(rng, start):
    """A discharge figure: channels running out from the strike, each
    wandering and forking, thinning as it goes. Segments with widths."""
    segs = []
    todo = [(np.asarray(start, float), a + rng.uniform(-0.25, 0.25), 0.03, 26)
            for a in np.linspace(0, 2 * np.pi, 7)[:-1]]
    while todo:
        p, ang, width, steps = todo.pop()
        for _ in range(steps):
            ang += rng.normal(0, 0.32)
            q = p + rng.uniform(0.04, 0.08) * np.array([np.cos(ang), np.sin(ang)])
            segs.append((p, q, width))
            p = q
            width *= 0.96
            if width > 0.007 and rng.random() < 0.2:
                todo.append((p, ang + rng.choice([-1, 1]) * rng.uniform(0.4, 0.9), width * 0.6, int(steps * 0.6)))
            if width < 0.005:
                break
    return segs


@recipe("lightning")
def lightning(s, N):
    p = s.p
    col, h, rgh = gem(s, N, [(0, "#14185A"), (0.5, "#2A3AA8"), (1, "#5A6CFF")], cloud=0.15, grain=0.5)
    rng = np.random.default_rng(N.seed + 4)
    q = planar(s)
    top = on_top(s)
    pts, widths = [], []
    for a, b, w in lichtenberg(rng, (rng.uniform(-0.2, 0.2), rng.uniform(-0.1, 0.1))):
        k = max(2, int(np.linalg.norm(b - a) / 0.004))
        t = np.linspace(0, 1, k)[:, None]
        pts.append(a + (b - a) * t)
        widths.append(np.full(k, w))
    pts = np.concatenate(pts)
    widths = np.concatenate(widths)
    tree = cKDTree(pts)
    d, i = tree.query(q, k=6, workers=-1)
    wv = widths[i]
    core = np.max(np.exp(-(d / (wv * 0.35)) ** 2), axis=1) * top
    glow = np.max(np.exp(-(d / (wv * 1.6)) ** 2), axis=1) * top
    col = mix(col, hexc("#6A8AFF"), glow * 0.5)
    col = mix(col, hexc("#E8F0FF"), core)
    h = h - 0.003 * core
    rgh = rgh + 0.2 * core
    col, h, rgh = gem_weather(s, N, col, h, rgh, frost="#C8D4FF")
    return Out(col, h, rgh, _ones(s, 0), np.clip(core + glow * 0.4, 0, 1), (0.6, 0.75, 1.0), 2.0)


# The materials added later (tools/catalogue.py) have their recipes in
# fam_*.py beside this file, one module per family; a module that fails to
# load is reported and skipped, so the others still paint.
def _load_families():
    import importlib
    import sys as _sys
    import traceback
    from pathlib import Path as _Path

    for path in sorted(_Path(__file__).parent.glob("fam_*.py")):
        try:
            importlib.import_module(path.stem)
        except Exception:  # noqa: BLE001
            print(f"[recipes] skipped {path.name}:", file=_sys.stderr)
            traceback.print_exc()


_load_families()
