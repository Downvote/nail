#!/usr/bin/env python3
"""The bench in motion, for the gameplay trailer.

The bench as the highest graphics draw it (stage.py: the bench camera and
the place's own light under Technology Future): the courtyard behind
(court.py), the bench's stone and tray, the block, the nail, the basic
hammer in a material's parts. Each is lit by the sun with its shadows
(cast by the bench and by the courtyard round it, onto both), the
ambients, the sky's diffuse light and reflections, and the warm key spot
with its own shadows; the paving round the bench takes the bench's sun
shadows and the key's light. This poses every moving piece from a frame
spec and keeps the meshes and maps loaded between frames, so a shot of a
few hundred frames is one process:

    spec = {
        "slab": "oak",       # the block's material (None: no block)
        "drop": 0.0,         # studs the block and its nail sit above their rest
        "depth": 0.0,        # how far the nail is in, 0..1 (StationRenderer.nailLean)
        "nail": True,        # the nail stands in the block
        "pop": None,         # (t, seed): the nail flying out of a split block
        "bend": 0.0,         # the nail's bend, -1..1 (it leans: StationRenderer.nailLean)
        "snapped": False,    # a snapped nail: a stub, no head
        "fling": None,       # (t, direction, depth, bend, seed): a snapped nail's top flying off
        "split": None,       # (material, t, seed): the halves of a burst block
        "hammer": "granite,oak,amethyst",   # head, handle, socket
        "x": 0.0,            # sway, studs from over the nail
        "phi": REST_PHI,     # the handle's lift (StationRenderer.hammerFrame)
        "grip": None,        # the grip's height (None: over the nail as shown)
        "clear": 0.0,        # 0..1 of the way drawn back out of the slabs' way
    }

    Bench(court_npz).render(spec) -> (linear RGB H x W x 3, depth H x W, studs)

The poses follow Client.Controllers.StationRenderer: hammerFrame and
headTilt for the hammer, nailLean and poseNail for the nail (its lean, and
a snapped nail's STUB with the head hidden), splitBlock's launch for the
halves (SPLIT_* ranges), popNail's for the nail, flingNailTop's for a
snapped nail's head and length of shank (they fall and bounce: Roblox's
physics, as a point that skids on the block, the tray and the bench), the
clear offset's CLEAR_MARGIN / CLEAR_SINK, and the debris heap's rings
(buildDebris).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

import stage as L  # noqa: E402

block = L.block
ROOT = L.ROOT

HANDLE_LENGTH = 6.0
HOVER = L.HOVER
REST_PHI = float(np.arcsin(HOVER / HANDLE_LENGTH))
REST_TILT = float(L.REST_TILT)
FACE_OFFSET = 1.2  # the basic hammer's face, from the head's centre
NAIL_TOP0 = L.NECK + L.HEAD_T  # the head's top over where the shank meets it
SWAY_HALF_WIDTH = 3.2  # Config.SWAY_HALF_WIDTH
# splitBlock
SPLIT_GRAVITY = 0.55 * 196.2
SPLIT_OUT, SPLIT_UP, SPLIT_TOWARD, SPLIT_SPIN = (9, 13), (13, 18), (-1, 2), (7, 12)
SPLIT_LIFE, SPLIT_FADE = 1.7, 0.45
# the clear offset
CLEAR_MARGIN, CLEAR_SINK = 0.8, 0.2
# the debris heap (buildDebris): count, radius, spread, size range, lean
DEBRIS_RINGS = ((10, 0.28, 0.03, (0.17, 0.22), 0.3), (13, 0.38, 0.04, (0.13, 0.17), 0.22),
                (14, 0.48, 0.04, (0.08, 0.12), 0.15))
BLOCK_Y = 2.0 + block.SIZE[1] / 2
# shadow maps: the sun's round the bench (perspective from 60 studs up
# the sun's direction) and the key's
SUN_MAP, SUN_FOV = 2048, 17.0
KEY_MAP = 2048


def head_tilt(phi: float) -> float:
    return phi * REST_TILT / REST_PHI if phi > 0 else phi


def hammer_turn(tilt: float) -> np.ndarray:
    """StationRenderer.hammerTurn: columns X (face to back), Y (across), Z."""
    yaw = L.HANDLE_YAW
    to_head = np.array([-np.sin(yaw), 0, -np.cos(yaw)])
    side = np.array([to_head[2], 0, -to_head[0]])
    c, s = np.cos(tilt), np.sin(tilt)
    X = np.array([-to_head[0] * s, c, -to_head[2] * s])
    Z = np.cross(X, side)
    return np.stack([X, side, Z], 1)


def rot_z(a: float) -> np.ndarray:
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def smoothstep(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def nail_exposed(depth: float) -> float:
    return L.NAIL_EXPOSED * (1 - float(np.clip(depth, 0, 1)))


def nail_top(depth: float) -> float:
    """The nail head's top over the nail point (nailTopY)."""
    return nail_exposed(depth) + NAIL_TOP0


NAIL_LOOK, MAX_TILT, STUB = 0.55, np.radians(35), 0.3  # StationRenderer, Config
HEAD_CENTER = L.NECK + L.HEAD_T / 2
SHANK_TOP = 0.4
NAIL_COLOR = "#71757F"
GRAVITY = 196.2


def nail_lean(depth: float, bend: float, snapped: bool = False):
    """nailLean: (exposed studs, drawn tilt)."""
    exposed = nail_exposed(depth)
    if snapped:
        exposed = min(exposed, STUB)
    lean = np.sin(np.clip(bend, -1, 1) * MAX_TILT) / NAIL_LOOK
    return exposed, float(np.arcsin(np.clip(lean, -0.9, 0.9)))


def nail_frame(depth: float, bend: float, snapped: bool = False, drop: float = 0.0):
    """poseNail's frame: (rotation, origin at the shank's top)."""
    exposed, tilt = nail_lean(depth, bend, snapped)
    up = np.array([np.sin(tilt), np.cos(tilt), 0.0])
    return rot_z(-tilt), L.NAIL + np.array([0, drop, 0]) + up * exposed


def nail_head_point(depth: float, drop: float = 0.0, bend: float = 0.0) -> np.ndarray:
    if not bend:
        return L.NAIL + np.array([0, nail_exposed(depth) + NAIL_TOP0 / 2 + drop, 0])
    R, o = nail_frame(depth, bend, drop=drop)
    return o + R @ np.array([0, NAIL_TOP0 / 2, 0])


def rotation(w: np.ndarray, t: float) -> np.ndarray:
    """Turning at angular velocity w (rad/s) for t seconds."""
    a = float(np.linalg.norm(w)) * t
    if a < 1e-9:
        return np.eye(3)
    k = w / np.linalg.norm(w)
    K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    return np.eye(3) + np.sin(a) * K + (1 - np.cos(a)) * K @ K


def fly(p0, v0, w, age: float, rest: float, step: float = 1 / 240):
    """A loose part's centre and spin after `age` s: it falls, lands on the
    block's top (or the tray beside it), bounces low and skids to a stop."""
    p, v = np.array(p0, float), np.array(v0, float)
    turned, spin = 0.0, 1.0
    R = np.eye(3)
    t = 0.0
    while t < age - 1e-9:
        h = min(step, age - t)
        v[1] -= GRAVITY * h
        p += v * h
        R = rotation(w * spin, h) @ R
        on_block = abs(p[0] - L.NAIL[0]) < block.SIZE[0] / 2 and abs(p[2] - L.BLOCK_Z) < block.SIZE[2] / 2
        floor = (L.NAIL[1] if on_block else 2.0) + rest
        if p[1] < floor and v[1] < 0:
            p[1] = floor
            v[1] = -v[1] * 0.3 if v[1] < -6 else 0.0
            v[0] *= 0.55
            v[2] *= 0.55
            spin *= 0.4
        t += h
    return p, R


def head_centre(x: float, phi: float, grip: float, clear: np.ndarray) -> np.ndarray:
    return L.NAIL + np.array([x, grip + HANDLE_LENGTH * np.sin(phi), 0]) + clear


def impact_phi(depth: float, grip: float) -> float:
    """impactPhi: the handle angle that sets the face on the nail's head."""
    return float(np.arcsin(np.clip((nail_top(depth) + FACE_OFFSET - grip) / HANDLE_LENGTH, -1, 1)))


class Halves:
    """One burst block's two halves (splitBlock's launch), their flight
    under SPLIT_GRAVITY and a plain landing on the floor."""

    def __init__(self, seed: int):
        rng = np.random.default_rng(seed)
        self.v = []
        self.spin = []
        for side in (-1, 1):
            u = lambda r: r[0] + rng.random() * (r[1] - r[0])  # noqa: E731
            self.v.append(np.array([side * u(SPLIT_OUT), u(SPLIT_UP), u(SPLIT_TOWARD)]))
            self.spin.append(-side * u(SPLIT_SPIN))

    def pose(self, k: int, t: float):
        """(rotation, offset of the half's centre) t seconds after the burst."""
        side = (-1, 1)[k]
        c0 = np.array([side * block.SIZE[0] / 4, BLOCK_Y, L.BLOCK_Z])
        half_len, half_h = block.SIZE[0] / 4, block.SIZE[1] / 2
        v, w = self.v[k], self.spin[k]
        # the time it comes down on the floor: its lowest corner at y = 0
        land = None
        for tt in np.arange(0.0, 2.0, 0.004):
            y = c0[1] + v[1] * tt - SPLIT_GRAVITY * tt * tt / 2
            a = w * tt
            low = abs(np.sin(a)) * half_len + abs(np.cos(a)) * half_h
            if tt > 0.05 and y - low <= 0:
                land = tt
                break
        if land is None or t <= land:
            a = w * t
            off = v * t + np.array([0, -SPLIT_GRAVITY * t * t / 2, 0])
            return rot_z(a), c0 + off
        a_land = w * land
        flat = np.round(a_land / np.pi) * np.pi
        s = float(smoothstep((t - land) / 0.12))
        a = a_land + (flat - a_land) * s
        p_land = c0 + v * land + np.array([0, -SPLIT_GRAVITY * land * land / 2, 0])
        slide = (1 - np.exp(-(t - land) * 6)) / 6
        p = p_land + np.array([v[0] * 0.35 * slide, 0, v[2] * 0.35 * slide])
        low = abs(np.sin(a)) * half_len + abs(np.cos(a)) * half_h
        p[1] = low
        return rot_z(a), p


class Bench:
    def __init__(self, court: Path, ss: int = 2):
        self.ss = ss
        self.WW, self.HH = L.W * ss, L.H * ss
        self.maps: dict[tuple, dict] = {}
        self.slabinfo = json.loads((ROOT / "assets/maps/slabs/slabs.json").read_text())
        self.partinfo = json.loads((ROOT / "assets/maps/parts/parts.json").read_text())
        # the bench: the bottom stone in BenchStone, the tray on it, the offcut
        sx, sy, sz, ox = L.STONE
        t = L.box(np.array([ox, sy / 2, L.BLOCK_Z]), (sx, sy, sz))
        self.stack = [(t, None, None, {"kind": "tex", "texfile": "BenchStone.png",
                                       "color": L.lin(np.full(3, L.STONE_SHADE))}, True)]
        tp, tuv, tmaps = L.meshy_slab(L.TRAY)
        self.stack.append((tp + np.array([0, sy, L.BLOCK_Z]), tuv, None,
                           {"kind": "maps", "maps": tmaps, "dim": 1.0, "tint": [1, 1, 1], "strength": 0}, True))
        c, size, col = L.OFFCUT
        self.stack.append((L.box(np.array(c), size), None, None,
                           {"kind": "tex", "texfile": "WoodGrain.png", "color": L.lin(L.hexc(col)), "norm": True}, True))
        # the block and its halves, centred on the block
        cs, _ = block.build()
        self.block = {}
        for name in ("Block", "BlockLeft", "BlockRight"):
            p, uv, _ = block.triangles(cs, name)
            self.block[name] = (p.astype(np.float64), uv.astype(np.float64))
        # the nail
        import nail as nailmesh
        self.nmaps = L.load_maps(ROOT / "assets/maps/nail", {m: f"Nail_{m}.png" for m in ("Color", "Normal", "Roughness", "Metalness")})
        self.nail = [(nailmesh.records(nm)["p"].astype(np.float64), nailmesh.records(nm)["uv"].astype(np.float64)) for nm in nailmesh.NAMES]
        # the hammer's parts in hammer space
        import basichammer as bh
        self.bh = bh
        self.hammers: dict[str, list] = {}
        self.debris_cache: dict[str, list] = {}
        # the courtyard (court.py): its light without the sun and the sun's
        # share, its albedo and depth, at this size
        got = np.load(court)
        assert got["shade"].shape[:2] == (self.HH, self.WW), "court.npz is for another size"
        self.shade = got["shade"].astype(np.float32)
        self.sunpart = got["sun"].astype(np.float32)
        self.alb = got["alb"].astype(np.float32)
        self.zcourt = got["depth"]
        yy, xx = np.mgrid[0:self.HH, 0:self.WW]
        f, r, u = L.basis(L.EYE, L.LOOK)
        s = 0.5 * self.HH / np.tan(np.radians(L.FOV) / 2)
        dirs = ((xx - self.WW / 2 + 0.5) / s)[..., None] * r + (-(yy - self.HH / 2 + 0.5) / s)[..., None] * u + f
        self.dirs = dirs.astype(np.float32)
        # the sun's shadow map round the bench: the courtyard's part of it
        # once; the bench's casters are added each frame
        self.sun_eye = L.NAIL + L.SUN * 60.0
        yt = got["tris"].astype(np.float64)
        ysx, ysy, _ = L.project(yt.reshape(-1, 3), self.sun_eye, L.NAIL, SUN_MAP, SUN_MAP, SUN_FOV)
        ysx, ysy = ysx.reshape(-1, 3), ysy.reshape(-1, 3)
        keep = (ysx.max(1) >= 0) & (ysx.min(1) < SUN_MAP) & (ysy.max(1) >= 0) & (ysy.min(1) < SUN_MAP)
        _, _, self.yard_sun = L.raster(yt[keep], self.sun_eye, L.NAIL, SUN_MAP, SUN_MAP, SUN_FOV)
        # the paving round the bench where its shadows and the key fall
        pw = L.EYE + dirs * self.zcourt[..., None]  # dirs are 1 along the view
        ground = (np.abs(pw[..., 1]) < 0.05) & (np.linalg.norm(pw[..., [0, 2]] - [1.0, L.BLOCK_Z], axis=-1) < 14)
        self.ground_idx = np.nonzero(ground.ravel())[0]
        self.ground_p = pw.reshape(-1, 3)[self.ground_idx]
        print(f"court: {len(keep)} triangles, {int(keep.sum())} round the bench cast; {len(self.ground_idx)} paving px")

    # -------------------------------------------------------------- pieces
    def slab_maps(self, m: str) -> dict:
        key = ("slab", m)
        if key not in self.maps:
            stem = "Slab" + m[0].upper() + m[1:]
            info = self.slabinfo[m]
            maps = L.load_maps(ROOT / "assets/maps/slabs", {k: f"{stem}_{k}.png" for k in info["maps"]})
            self.maps[key] = {"kind": "maps", "maps": maps, "dim": L.tone_dim("slab", m),
                              "tint": info.get("tint", [1, 1, 1]), "strength": info.get("strength", 0)}
        return self.maps[key]

    def hammer(self, hid: str) -> list:
        """The hammer's parts: (points, uvs, normals, material) in hammer space."""
        if hid in self.hammers:
            return self.hammers[hid]
        bh = self.bh
        head_m, handle_m, socket_m = hid.split(",")
        slots = {"HammerHead": head_m, "HammerCup": socket_m, "HammerShaft": handle_m,
                 "HammerCollar": socket_m, "HammerGrip": socket_m}
        out = []
        for name in bh.NAMES:
            m = slots[name]
            if m in self.partinfo:
                hp, huv, hvn = bh.worn_parts()[bh.WORN[name]]
                key = ("part", m)
                if key not in self.maps:
                    stem = "Part" + m[0].upper() + m[1:]
                    info = self.partinfo[m]
                    maps = L.load_maps(ROOT / "assets/maps/parts", {k: f"{stem}_{k}.png" for k in info["maps"]})
                    self.maps[key] = {"kind": "maps", "maps": maps, "dim": L.tone_dim("slab", m),
                                      "tint": info.get("tint", [1, 1, 1]), "strength": info.get("strength", 0)}
                mat = self.maps[key]
            else:
                hp, huv, hvn = bh.parts()[name]
                mat = self.slab_maps(m)
            out.append((hp.astype(np.float64), huv.astype(np.float64), hvn.astype(np.float64), mat))
        self.hammers[hid] = out
        return out

    def hammer_reach(self, hid: str) -> float:
        """restReach: how far the raised hammer reaches back from its head's
        centre, away from the camera."""
        R = hammer_turn(REST_TILT)
        pts = np.concatenate([p.reshape(-1, 3) for p, _, _, _ in self.hammer(hid)]) @ R.T
        return float(-pts[:, 2].min())

    def debris(self, m: str):
        """The heap round the nail's base (buildDebris), as boxes in the
        slab's colour, for each lump the height under which the nail's head
        would cover it."""
        if m in self.debris_cache:
            return self.debris_cache[m]
        maps = self.slab_maps(m)
        col = L.lin(maps["maps"]["Color"]).reshape(-1, 3).mean(0) * maps["dim"]
        rng = np.random.default_rng(sum(ord(c) * 31 ** i for i, c in enumerate(m)) % (2 ** 31))
        lumps = []
        neck_reach = L.NECK_FLATS / 2 / np.cos(np.pi / 8)
        head_reach = L.HEAD_FLATS / 2 / np.cos(np.pi / 8)
        for count, radius, spread, size, lean in DEBRIS_RINGS:
            step = 2 * np.pi / count
            turn = rng.random() * step
            for k in range(count):
                ang = turn + (k + (rng.random() - 0.5) * 0.4) * step
                s = size[0] + rng.random() * (size[1] - size[0])
                dims = np.array([s * (1 + 0.4 * rng.random()), s * (0.6 + 0.3 * rng.random()), s * (0.8 + 0.4 * rng.random())])
                rr = max(radius + (rng.random() * 2 - 1) * spread, 0.2 + dims[2] / 2)
                out = np.array([np.cos(ang), 0, np.sin(ang)])
                tip = lean * (0.6 + 0.8 * rng.random())
                # lying round the ring, tipped down away from the nail
                X = np.cross([0, 1, 0], out)
                Rm = np.stack([X, [0, 1, 0], out], 1)
                c, sn = np.cos(tip), np.sin(tip)
                Rm = Rm @ np.array([[1, 0, 0], [0, c, -sn], [0, sn, c]])
                sink = 0.1 + rng.random() * 0.35
                rise = dims[1] / 2 * (1 - 2 * sink)
                tris = (L.box(np.zeros(3), dims) @ Rm.T) + out * rr + np.array([0, rise, 0])
                bright = 1.04 + rng.random() * 0.12 if rng.random() < 0.75 else 1 - rng.random() * 0.06
                near = rr - dims[2] / 2
                under = (dims[1] / 2 + rise) if near < neck_reach else ((dims[1] / 2 + rise - L.NECK) if near < head_reach else -1)
                lumps.append((tris, np.tile(col * bright, (12, 1)), under))
        self.debris_cache[m] = lumps
        return lumps

    # -------------------------------------------------------------- frame
    def objects(self, spec: dict):
        """Every triangle soup of the frame: (tris, uv, normals, material,
        casts a shadow)."""
        objs = list(self.stack)
        slab = spec.get("slab")
        drop = float(spec.get("drop", 0.0))
        depth = float(spec.get("depth", 0.0))
        if slab:
            p, uv = self.block["Block"]
            objs.append((p + np.array([0, BLOCK_Y + drop, L.BLOCK_Z]), uv, None, self.slab_maps(slab), drop == 0.0))
            if spec.get("nail", True):
                bend, snapped = float(spec.get("bend", 0.0)), bool(spec.get("snapped", False))
                nail_mat = {"kind": "maps", "maps": self.nmaps, "dim": 1.0, "tint": [1, 1, 1], "strength": 0}
                if not bend and not snapped:
                    top = L.NAIL[1] + nail_exposed(depth) + drop
                    for np_, nuv in self.nail:
                        objs.append((np_ + np.array([L.NAIL[0], top, L.NAIL[2]]), nuv, None, nail_mat, drop == 0.0))
                else:
                    R, origin = nail_frame(depth, bend, snapped, drop)
                    for k, (np_, nuv) in enumerate(self.nail):
                        if snapped and k == 0:
                            continue  # the head flew off: the stub shows only the shank
                        objs.append((np_ @ R.T + origin, nuv, None, nail_mat, drop == 0.0))
                if drop == 0.0 and spec.get("debris", True):
                    exposed = nail_lean(depth, bend, snapped)[0]
                    for tris, cols, under in self.debris(slab):
                        if exposed >= under:
                            objs.append((tris + L.NAIL, None, None, {"kind": "flat", "colors": cols}, False))
        split = spec.get("split")
        if split:
            m, t, seed = split
            halves = Halves(seed)
            fade = float(np.clip((t - (SPLIT_LIFE - SPLIT_FADE)) / SPLIT_FADE, 0, 1))
            if fade < 1:
                for k, name in enumerate(("BlockLeft", "BlockRight")):
                    p, uv = self.block[name]
                    side = (-1, 1)[k]
                    R, c = halves.pose(k, t)
                    local = p - np.array([side * block.SIZE[0] / 4, 0, 0])
                    objs.append((local @ R.T + c, uv, None, self.slab_maps(m), False))
        pop = spec.get("pop")
        if pop:
            t, seed = pop
            rng = np.random.default_rng(seed)
            v = np.array([(rng.random() - 0.5) * 6, 34.0, 7.0])
            w = (rng.random() - 0.5) * 30
            at = np.array([L.NAIL[0], L.NAIL[1], L.NAIL[2]]) + v * t + np.array([0, -196.2 * t * t / 2, 0])
            if at[1] > L.NAIL[1] - 0.2:
                R = rot_z(w * t)
                for np_, nuv in self.nail:
                    objs.append((np_ @ R.T + at, nuv, None,
                                 {"kind": "maps", "maps": self.nmaps, "dim": 1.0, "tint": [1, 1, 1], "strength": 0}, False))
        fling = spec.get("fling")
        if fling:
            objs += self.fling(*fling)
        hid = spec.get("hammer")
        if hid:
            x = float(spec.get("x", 0.0))
            phi = float(spec.get("phi", REST_PHI))
            grip = spec.get("grip")
            grip = nail_top(depth) + FACE_OFFSET if grip is None else float(grip)
            clear = float(spec.get("clear", 0.0))
            off = np.zeros(3)
            if clear > 0:
                front = (L.BLOCK_Z + block.SIZE[2] / 2) - L.NAIL[2]
                pull = max(0.0, front + CLEAR_MARGIN + self.hammer_reach(hid))
                off = np.array([0, -CLEAR_SINK * pull, pull]) * float(smoothstep(clear))
            head = head_centre(x, phi, grip, off)
            R = hammer_turn(head_tilt(phi))
            for hp, huv, hvn, mat in self.hammer(hid):
                objs.append((hp @ R.T + head, huv, hvn @ R.T, mat, True))
        return objs

    def fling(self, t: float, direction: float, depth: float, bend: float, seed: int):
        """flingNailTop: the head and a length of shank off a snapped nail."""
        R0, origin = nail_frame(depth, bend)
        rng = np.random.default_rng(seed)
        w_head = rng.integers(-20, 21, 3).astype(float)  # math.random(-20, 20) a side
        out = []
        # the head, about its middle
        mid = np.array([0, NAIL_TOP0 / 2, 0])
        c, R = fly(origin + R0 @ mid, (direction * 16, 26, 8), w_head, t, NAIL_TOP0 / 2)
        np_, nuv = self.nail[0]
        out.append(((np_ - mid) @ (R @ R0).T + c, nuv, None,
                    {"kind": "maps", "maps": self.nmaps, "dim": 1.0, "tint": [1, 1, 1], "strength": 0}, False))
        # the piece: SHANK_TOP * 0.9 square, 0.8 long, corner-on like the nail
        c45, s45 = np.cos(np.pi / 4), np.sin(np.pi / 4)
        R45 = R0 @ np.array([[c45, 0, s45], [0, 1, 0], [-s45, 0, c45]])
        c, R = fly(origin + R0 @ np.array([0, HEAD_CENTER - 0.6, 0]), (direction * 12, 20, 6),
                   np.array([0, 0, -25 * direction]), t, SHANK_TOP * 0.45)
        tris = L.box(np.zeros(3), (SHANK_TOP * 0.9, 0.8, SHANK_TOP * 0.9)) @ (R @ R45).T + c
        col = L.lin(L.hexc(NAIL_COLOR))
        out.append((tris, None, None, {"kind": "flat", "colors": np.tile(col, (12, 1))}, False))
        return out

    def render(self, spec: dict, size: tuple[int, int] | None = None):
        """The frame in linear light at `size` (the video's by default), and
        the depth along the view (studs) of what each pixel shows (the
        nearest of the samples under it)."""
        objs = self.objects(spec)
        WW, HH = self.WW, self.HH
        P = np.concatenate([o[0] for o in objs])
        owner = np.concatenate([np.full(len(o[0]), k) for k, o in enumerate(objs)])
        first = np.cumsum([0] + [len(o[0]) for o in objs])
        tid, bary, depth = L.raster(P, L.EYE, L.LOOK, WW, HH, L.FOV)
        cast = np.concatenate([np.full(len(o[0]), o[4]) for o in objs])
        # the key's shadow map, from what casts one
        key_t = L.NAIL
        _, _, kdepth = L.raster(P[cast], L.KEY_POS, key_t, KEY_MAP, KEY_MAP, 64.0)
        # the sun's: the bench's casters, and with the courtyard's
        _, _, bench_sun = L.raster(P[cast], self.sun_eye, L.NAIL, SUN_MAP, SUN_MAP, SUN_FOV)
        all_sun = np.minimum(bench_sun, self.yard_sun)

        def sun_seen(pos, n, dmap, taps=(-8, -4, 0, 4, 8)):
            sx, sy, cz = L.project(pos + n * 0.03, self.sun_eye, L.NAIL, SUN_MAP, SUN_MAP, SUN_FOV)
            lit = np.zeros(len(pos))
            for ox in taps:
                for oy in taps:
                    xi = np.clip((sx + ox).astype(int), 0, SUN_MAP - 1)
                    yi = np.clip((sy + oy).astype(int), 0, SUN_MAP - 1)
                    lit += dmap[yi, xi] > cz - 0.05
            inside = (sx >= 0) & (sx < SUN_MAP) & (sy >= 0) & (sy < SUN_MAP)
            return np.where(inside, lit / len(taps) ** 2, 1.0)

        def lit_by_key(pos, n):
            Lv = L.KEY_POS - pos
            d = np.linalg.norm(Lv, axis=1)
            Ld = Lv / d[:, None]
            axis = (key_t - L.KEY_POS) / np.linalg.norm(key_t - L.KEY_POS)
            cosang = -(Ld @ axis)
            lo, hi = np.cos(L.KEY_HALF + np.radians(6)), np.cos(L.KEY_HALF - np.radians(6))
            cone = np.clip((cosang - lo) / (hi - lo), 0, 1)
            att = np.clip(1 - (d / L.KEY_RANGE) ** 2, 0, 1) ** 2
            sx, sy, cz = L.project(pos + n * 0.02, L.KEY_POS, key_t, KEY_MAP, KEY_MAP, 64.0)
            shadow = np.zeros(len(pos))
            for ox in (-1.5, 0, 1.5):
                for oy in (-1.5, 0, 1.5):
                    xi = np.clip((sx + ox).astype(int), 0, KEY_MAP - 1)
                    yi = np.clip((sy + oy).astype(int), 0, KEY_MAP - 1)
                    shadow += (kdepth[yi, xi] > cz - 0.04)
            shadow /= 9
            return Ld, L.KEY_GAIN * att * cone * shadow

        key_col = L.lin(L.hexc(L.KEY_COLOUR))
        # the courtyard: its sun where the bench doesn't shade it, and the
        # key's light on the paving round the bench
        img = (self.shade + self.sunpart).reshape(-1, 3).copy()
        gi = self.ground_idx
        free = tid.ravel()[gi] < 0
        gi, gp = gi[free], self.ground_p[free]
        up = np.tile([0.0, 1.0, 0.0], (len(gp), 1))
        seen = sun_seen(gp, up, bench_sun, taps=(-4, 0, 4))
        Ld, k = lit_by_key(gp, up)
        img[gi] = (self.shade.reshape(-1, 3)[gi] + self.sunpart.reshape(-1, 3)[gi] * seen[:, None]
                   + self.alb.reshape(-1, 3)[gi] * (k * np.clip(Ld[:, 1], 0, 1))[:, None] * key_col)
        img = img.reshape(HH, WW, 3)

        hit = tid >= 0
        t = tid[hit]
        w = bary[hit].astype(np.float64)
        pos = np.einsum("kj,kjc->kc", w, P[t])
        col = np.zeros((len(t), 3))
        V = L.EYE - pos
        V /= np.linalg.norm(V, axis=1, keepdims=True)
        for k_, (tri, uv, vn, mat, _) in enumerate(objs):
            sel = owner[t] == k_
            if not sel.any():
                continue
            tl = t[sel] - first[k_]
            ww = w[sel]
            ps_ = pos[sel]
            Vk = V[sel]
            emis = None
            if uv is not None:
                gn, gT, gB = L.frames(tri, uv)
                tuv = np.einsum("kj,kjc->kc", ww, uv[tl])
                if vn is not None:
                    ns = np.einsum("kj,kjc->kc", ww, vn[tl])
                    ns /= np.maximum(np.linalg.norm(ns, axis=1, keepdims=True), 1e-9)
                else:
                    ns = gn[tl]
                Tk = gT[tl] - ns * np.sum(gT[tl] * ns, 1, keepdims=True)
                Tk /= np.maximum(np.linalg.norm(Tk, axis=1, keepdims=True), 1e-9)
                Bk = gB[tl] - ns * np.sum(gB[tl] * ns, 1, keepdims=True)
                Bk /= np.maximum(np.linalg.norm(Bk, axis=1, keepdims=True), 1e-9)
                mp = mat["maps"]
                nm = L.sample(mp["Normal"], tuv) * 2 - 1
                n = nm[:, 0:1] * Tk + nm[:, 1:2] * Bk + nm[:, 2:3] * ns
                n /= np.linalg.norm(n, axis=1, keepdims=True)
                alb = L.lin(L.sample(mp["Color"], tuv)) * mat["dim"]
                rough = L.sample(mp["Roughness"], tuv) if "Roughness" in mp else np.full(len(tl), 0.8)
                metal = L.sample(mp["Metalness"], tuv) if "Metalness" in mp else np.zeros(len(tl))
                emis = L.sample(mp["Emissive"], tuv) if "Emissive" in mp else None
            else:
                n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])[tl]
                n /= np.linalg.norm(n, axis=1, keepdims=True)
                if mat["kind"] == "tex":
                    if "tex" not in mat:
                        tex = np.asarray(Image.open(ROOT / "assets/textures" / mat["texfile"]).convert("RGB"), np.float32) / 255
                        mat["tex"] = tex
                        mat["scale"] = 1.0 / float(L.lin(tex).mean()) if mat.get("norm") else 1.0
                    an = np.abs(n)
                    top = an[:, 1] > 0.5
                    front = (~top) & (an[:, 2] >= an[:, 0])
                    tuv = np.where(top[:, None], ps_[:, [0, 2]], np.where(front[:, None], ps_[:, [0, 1]], ps_[:, [2, 1]])) / 4.0
                    alb = L.lin(L.sample(mat["tex"], tuv)) * mat["color"] * mat["scale"]
                    rough = np.full(len(tl), 0.8)
                else:
                    alb = mat["colors"][tl]
                    rough = np.full(len(tl), 0.6)
                metal = np.zeros(len(tl))
            ndv = np.clip(np.sum(n * Vk, 1), 1e-4, 1)
            a = np.maximum(rough ** 2, 0.002)
            a2 = a * a
            kg = (rough + 1) ** 2 / 8
            m3 = metal[:, None]
            f0 = 0.04 * (1 - m3) + alb * m3

            def ggx(Ld):
                """GGX distribution, Smith-Schlick shadowing, Schlick
                Fresnel, in the diffuse's units (times N.L)."""
                ndl_ = np.clip(np.sum(n * Ld, 1), 0, 1)
                Hh = Ld + Vk
                Hh /= np.linalg.norm(Hh, axis=1, keepdims=True)
                ndh = np.clip(np.sum(n * Hh, 1), 0, 1)
                dd = ndh * ndh * (a2 - 1) + 1
                D = a2 / (np.pi * dd * dd)
                G = (ndv / (ndv * (1 - kg) + kg)) * (ndl_ / (ndl_ * (1 - kg) + kg))
                Fr = f0 + (1 - f0) * (1 - np.clip(np.sum(Vk * Hh, 1, keepdims=True), 0, 1)) ** 5
                return ndl_, (np.pi * D * G / (4 * ndv))[:, None] * Fr

            Ld, kl = lit_by_key(ps_, n)
            ndl, spec_k = ggx(Ld)
            sun_l = np.broadcast_to(L.SUN, n.shape)
            ndls, spec_s = ggx(sun_l)
            shs = sun_seen(ps_, n, all_sun)
            ambient = L.AMBIENT + L.OPEN * (L.OUTDOOR + L.ENV_DIFF * L.sky_irradiance(n))
            sun_e = (shs * ndls)[:, None] * L.SUN_E
            Rv = 2 * np.sum(n * Vk, 1, keepdims=True) * n - Vk
            fres = f0 + (1 - f0) * (1 - ndv[:, None]) ** 5 * (1 - rough[:, None]) ** 2
            refl = L.ENV_SPEC * L.OPEN * L.sky_radiance(Rv / np.linalg.norm(Rv, axis=1, keepdims=True))
            c = (alb * (1 - 0.9 * m3) * (ambient + (kl * ndl)[:, None] * key_col + sun_e)
                 + spec_k * (kl[:, None] * key_col) + spec_s * (shs[:, None] * L.SUN_E)
                 + fres * refl * (1 - 0.7 * rough[:, None]) * (0.4 + 0.6 * m3))
            if emis is not None and mat.get("strength", 0) > 0:
                c = c + emis[:, None] * np.asarray(mat["tint"]) * mat["strength"]
            col[sel] = c
        img.reshape(-1, 3)[np.nonzero(hit.ravel())[0]] = col
        w, h = size or (L.W, L.H)
        small = cv2.resize(img.astype(np.float32), (w, h), interpolation=cv2.INTER_AREA)
        z = np.where(hit, depth, self.zcourt).astype(np.float32)
        k = int(np.ceil(self.WW / w))
        if k > 1:
            z = cv2.erode(z, np.ones((k, k), np.uint8))
        dz = cv2.resize(z, (w, h), interpolation=cv2.INTER_NEAREST)
        return small, dz


def to_srgb8(img: np.ndarray) -> np.ndarray:
    return (np.clip(L.srgb(img), 0, 1) * 255).round().astype(np.uint8)


if __name__ == "__main__":
    import time
    out = Path(sys.argv[2])
    t0 = time.time()
    b = Bench(Path(sys.argv[1]))
    t1 = time.time()
    img, dz = b.render({"slab": "oak", "depth": 0.3, "hammer": "granite,oak,amethyst", "x": 0.0, "phi": REST_PHI})
    t2 = time.time()
    Image.fromarray(to_srgb8(img)).save(out)
    img, dz = b.render({"slab": "oak", "depth": 0.6, "hammer": "granite,oak,amethyst", "x": 0.0, "phi": impact_phi(0.6, nail_top(0.6) + FACE_OFFSET)})
    t3 = time.time()
    Image.fromarray(to_srgb8(img)).save(out.with_name(out.stem + "_hit.png"))
    print(f"load {t1 - t0:.1f}s first {t2 - t1:.1f}s second {t3 - t2:.1f}s")
