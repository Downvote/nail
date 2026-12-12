"""Offline preview of the boss arenas (src/shared/BossArena.luau): each
arena's particles simulated and drawn over a render of the courtyard from
the game camera, with the boss standing where it stands and the bench as a
plain block. A guide to the look, not a capture of the game: Roblox's
particles, point lights, colour grade and haze are approximated here
(lights as a soft glow on what's behind them, no particle lighting).

    python3 -I tools/arena/preview.py <backdrop.png> <outdir> [--rigs DIR]
        [--bosses dragon,serpent] [--fps 15] [--width 960] [--seconds 5]

<backdrop.png>: the courtyard from the game camera (eye 0, 4.69, 12.1 above
the ground under the nail, looking along -z, 48.71 degrees high), as
tools/courtyard/preview.cjs draws it. --rigs: a folder of rig_<boss>.pkl
(meshy_import.py --out writes them); without it the bosses are left out.
Writes <outdir>/arena_sheet.png (every arena late in a fight) and
<outdir>/arena_<boss>.mp4 (the fight building up, with a signature flare)."""
from __future__ import annotations

import argparse
import importlib.util
import json
import math
import pickle
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MAPS = ROOT / "assets" / "maps" / "arena"
EYE = np.array([0.0, 4.69, 12.1])
FOVY = 48.710235
BOSS_Z = -11.0  # when the dump names no distance for a boss


def _module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def hexc(s: str) -> np.ndarray:
    s = s.lstrip("#")
    return np.array([int(s[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def interp(keys: list, t: float):
    keys = [np.asarray(k, float) for k in keys]
    if len(keys) == 1:
        return keys[0]
    x = t * (len(keys) - 1)
    i = min(int(x), len(keys) - 2)
    f = x - i
    return keys[i] * (1 - f) + keys[i + 1] * f


def transparency(layer: dict, t: float) -> float:
    clear = 1 - layer["opacity"]
    if layer.get("blink"):
        ts = [0, 0.08, 0.2, 0.3, 0.45, 0.55, 0.72, 0.82, 0.94, 1]
        vs = [1] + [clear if i % 2 == 0 else 1 for i in range(8)] + [1]
        return float(np.interp(t, ts, vs))
    fi, fo = max(layer["fadeIn"], 0.01), max(layer["fadeOut"], 0.01)
    return float(np.interp(t, [0, fi, 1 - fo, 1], [1, clear, clear, 1]))


class Camera:
    def __init__(self, W: int, H: int):
        self.W, self.H = W, H
        self.s = 0.5 * H / math.tan(math.radians(FOVY) / 2)

    def project(self, p):
        d = EYE[2] - p[2]
        return self.W / 2 + self.s * (p[0] - EYE[0]) / d, self.H / 2 - self.s * (p[1] - EYE[1]) / d, d


class Layer:
    def __init__(self, spec: dict, layout: str, rng: np.random.Generator):
        self.spec = spec
        self.rng = rng
        self.eddies = []
        n = 2 if spec["swirl"] > 0 else 1
        for i in range(n):
            self.eddies.append({"turn": (-1 if i % 2 else 1) * rng.uniform(0.2, 0.5),
                                "bob": rng.uniform(0.25, 0.5), "phase": rng.uniform(0, 2 * math.pi)})
        self.p: list[dict] = []
        img = np.asarray(Image.open(MAPS / f"{spec['texture']}.png").convert("RGBA"), np.float32) / 255
        side = {"1x1": 1, "2x2": 2, "4x4": 4}[layout]
        c = img.shape[0] // side
        self.frames = [Image.fromarray((img[r * c:(r + 1) * c, k * c:(k + 1) * c] * 255).astype(np.uint8), "RGBA")
                       for r in range(side) for k in range(side)]

    def spawn(self, n: int, eddy: int):
        s, rng = self.spec, self.rng
        off, size = np.array(s["offset"]), np.array(s["size"])
        for _ in range(n):
            pos = off + (rng.random(3) - 0.5) * size
            if s["direction"] == "any":
                d = rng.normal(size=3)
                d /= np.linalg.norm(d)
            else:
                ax, az = np.radians(rng.uniform(-s["spread"], s["spread"], 2))
                d = np.array([math.sin(az), math.cos(ax) * math.cos(az), math.sin(ax)])
                if s["direction"] == "down":
                    d[1] = -d[1]
            self.p.append({"pos": pos, "vel": d * rng.uniform(*s["speed"]), "age": 0.0,
                           "life": rng.uniform(*s["lifetime"]), "rot": rng.uniform(0, 360),
                           "spin": rng.uniform(-s["spin"], s["spin"]), "jit": rng.uniform(-1, 1) * s["sizeJitter"],
                           "frame": int(rng.integers(len(self.frames))),
                           "fps": rng.uniform(*s["fps"]) if s.get("fps") else 0.0, "eddy": eddy})

    def step(self, dt: float, now: float, share: float):
        s = self.spec
        for k in range(len(self.eddies)):
            n = self.rng.poisson(s["rate"] / len(self.eddies) * share * dt)
            if n:
                self.spawn(int(n), k)
        acc0 = np.array(s["acceleration"])
        keep = []
        for q in self.p:
            e = self.eddies[q["eddy"]]
            a = e["phase"] + now * e["turn"]
            sw = s["swirl"]
            acc = acc0 + np.array([math.cos(a) * sw, math.sin(e["phase"] + now * e["bob"]) * sw * 0.5, math.sin(a) * sw])
            q["vel"] = (q["vel"] + acc * dt) * math.exp(-s["drag"] * dt)
            q["pos"] = q["pos"] + q["vel"] * dt
            q["age"] += dt
            q["rot"] += q["spin"] * dt
            if q["age"] < q["life"]:
                keep.append(q)
        self.p = keep

    def burst(self, n: int):
        for k in range(len(self.eddies)):
            self.spawn(n, k)


def splat(out: np.ndarray, zbuf: np.ndarray, cam: Camera, layer: Layer, q: dict):
    s = layer.spec
    x, y, d = cam.project(q["pos"])
    if d < 0.6:
        return
    t = q["age"] / q["life"]
    size = max(float(interp(s["sizes"], t)) + q["jit"], 0.01)
    px = cam.s * size / d
    if px < 1.2 or x < -px or y < -px or x > cam.W + px or y > cam.H + px:
        return
    alpha = 1 - transparency(s, t)
    if alpha <= 0.01:
        return
    frame = layer.frames[(q["frame"] + int(q["age"] * q["fps"])) % len(layer.frames)] if q["fps"] else layer.frames[0]
    n = max(int(round(px)), 2)
    im = frame.resize((n, n), Image.BILINEAR).rotate(q["rot"], resample=Image.BILINEAR, expand=True)
    a = np.asarray(im, np.float32) / 255
    h, w = a.shape[:2]
    x0, y0 = int(round(x - w / 2)), int(round(y - h / 2))
    sx0, sy0 = max(0, -x0), max(0, -y0)
    sx1, sy1 = min(w, cam.W - x0), min(h, cam.H - y0)
    if sx1 <= sx0 or sy1 <= sy0:
        return
    a = a[sy0:sy1, sx0:sx1]
    region = out[y0 + sy0:y0 + sy1, x0 + sx0:x0 + sx1]
    seen = (zbuf[y0 + sy0:y0 + sy1, x0 + sx0:x0 + sx1] > d)[..., None]
    col = np.asarray(interp([hexc(c) for c in s["colors"]], t)) * s["brightness"]
    A = a[..., 3:4] * alpha * seen
    rgb = a[..., :3] * col
    g = s["glow"]
    region[...] = region * (1 - A * (1 - g)) + rgb * A


def box_tris(lo, hi):
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    c = np.array([[lo[0] if i & 1 == 0 else hi[0], lo[1] if i & 2 == 0 else hi[1], lo[2] if i & 4 == 0 else hi[2]]
                  for i in range(8)])
    faces = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    tris = []
    for f in faces:
        tris += [(c[f[0]], c[f[1]], c[f[2]]), (c[f[0]], c[f[2]], c[f[3]])]
    return np.array(tris)


def scene(W: int, H: int, backdrop: Path, rig_path: Path | None, bid: str, boss_z: float = BOSS_Z):
    """The courtyard, the bench as plain blocks and the boss at rest: a
    picture and its depth (inf where only the backdrop is)."""
    img = np.asarray(Image.open(backdrop).convert("RGB").resize((W, H), Image.LANCZOS), np.float32) / 255
    zbuf = np.full((H, W), np.inf)
    slab = _module("slab_preview", ROOT / "tools" / "slabs" / "preview.py")
    target = EYE + np.array([0, 0, -1.0])
    # the bench: a dark stack with the plank on it, and the nail
    sun = np.array([-0.4, 0.75, 0.55])
    sun /= np.linalg.norm(sun)
    for lo, hi, colour in [((-4.3, 0, -2.2), (4.3, 2.0, 1.4), (0.36, 0.25, 0.2)),
                           ((-3.96, 2.0, -2.04), (3.96, 2.42, 1.24), (0.72, 0.55, 0.38)),
                           ((-0.07, 2.42, -0.07), (0.07, 3.3, 0.07), (0.62, 0.62, 0.66))]:
        p = box_tris(lo, hi)
        tid, bary = slab.raster(p, EYE, target, W, H, FOVY)
        hit = tid >= 0
        n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        n /= np.linalg.norm(n, axis=1, keepdims=True)
        light = 0.45 + 0.55 * np.abs(n @ sun)
        pos = np.einsum("kj,kjc->kc", bary[hit], p[tid[hit]])
        dep = EYE[2] - pos[:, 2]
        near = dep < zbuf[hit]
        idx = np.nonzero(hit)
        sel = (idx[0][near], idx[1][near])
        img[sel] = np.asarray(colour) * light[tid[hit][near], None]
        zbuf[sel] = dep[near]
    if rig_path and rig_path.exists():
        clips = _module("clips_render", ROOT / "tools" / "bosses" / "clips" / "render.py")
        rig = pickle.load(open(rig_path, "rb"))
        chunks, maps = clips.mesh(rig)
        p = np.concatenate([rig["p"][c["tri"]] for c in chunks])
        vn = np.concatenate([rig["vn"][c["tri"]] for c in chunks])
        uv = np.concatenate([c["uv"] for c in chunks])
        flip = np.array([-1.0, 1.0, -1.0])  # turned to face the camera
        p = p * flip + np.array([0, 0, boss_z])
        vn = vn * flip
        cfg = clips.meshy_rigs.RIGS[bid]
        tint = clips.hexc(cfg.glow.tint) if cfg.glow else (1, 1, 1)
        strength = max(st["strength"] for st in rig["sets"])
        look = clips.bosses.render.__globals__.get("look") or __import__("hammerlook")
        look.LIGHT = sun
        tid, bary = look.raster(p, EYE, target, W, H, FOVY)
        shaded = look.shade(maps, tint, strength, p, uv, vn, tid, bary, EYE)
        hit = tid >= 0
        pos = np.einsum("kj,kjc->kc", bary[hit], p[tid[hit]])
        dep = EYE[2] - pos[:, 2]
        near = dep < zbuf[hit]
        idx = np.nonzero(hit)
        sel = (idx[0][near], idx[1][near])
        img[sel] = shaded[hit][near]
        zbuf[sel] = dep[near]
    return img, zbuf


def lights(img: np.ndarray, base: np.ndarray, cam: Camera, arena: dict, strong: float, now: float, phases):
    """Point lights, as a soft glow on what's round them."""
    H, W = img.shape[:2]
    Y, X = np.mgrid[0:H, 0:W]
    for light, ph in zip(arena["lights"], phases):
        x, y, d = cam.project(np.array(light["offset"]))
        wave = 0.5 + 0.3 * math.sin(now * 11 + ph) + 0.2 * math.sin(now * 6.3 + 2 * ph)
        b = light["brightness"] * strong * (1 - light["flicker"] * wave)
        R = cam.s * light["range"] * 0.45 / d
        fall = np.exp(-((X - x) ** 2 + (Y - y) ** 2) / (R * R))
        img += base * hexc(light["color"]) * (b * 0.45 * fall)[..., None]


def graded(img: np.ndarray, g: dict, k: float) -> np.ndarray:
    tint = np.ones(3) * (1 - k) + hexc(g["tint"]) * k
    out = img * tint
    lum = (out @ np.array([0.299, 0.587, 0.114]))[..., None]
    out = lum + (out - lum) * (1 + g["saturation"] * k)
    out = (out - 0.5) * (1 + g["contrast"] * k) + 0.5 + g["brightness"] * k
    return np.clip(out, 0, 1)


class Fight:
    def __init__(self, data: dict, bid: str, seed: int = 7):
        self.data, self.arena = data, data["arenas"][bid]
        rng = np.random.default_rng(seed)
        self.layers = [Layer(s, data["textures"][s["texture"]], rng) for s in self.arena["layers"]]
        self.phases = rng.uniform(0, 2 * math.pi, len(self.arena["lights"]))
        self.now = 0.0
        self.flare_at = -1e9

    def flare_curve(self) -> float:
        t = self.now - self.flare_at
        T = self.data["flare_time"]
        if t < 0 or t >= T:
            return 0.0
        if t < 0.25:
            u = t / 0.25
            return u * u * (3 - 2 * u)
        tail = (t - 0.25) / (T - 0.25)
        return (1 - tail) * math.exp(-tail * 2.5)

    def strong(self, strength: float) -> float:
        return min(1.0, strength + self.data["flare_boost"] * self.flare_curve())

    def share(self, layer: Layer, strength: float) -> float:
        f = layer.spec["from"]
        return min(max((self.strong(strength) - f) / max(1 - f, 1e-3), 0), 1)

    def flare(self, strength: float):
        self.flare_at = self.now
        for layer in self.layers:
            n = layer.spec["flare"] * max(self.share(layer, strength), 0.4) / len(layer.eddies)
            layer.burst(int(round(n)))

    def step(self, dt: float, strength: float):
        for layer in self.layers:
            layer.step(dt, self.now, self.share(layer, strength))
        self.now += dt

    def draw(self, img, zbuf, cam, strength: float, label: str) -> Image.Image:
        out = img.copy()
        lights(out, img, cam, self.arena, self.strong(strength), self.now, self.phases)
        everyone = [(cam.project(q["pos"])[2], i, q) for i, layer in enumerate(self.layers) for q in layer.p]
        everyone.sort(key=lambda e: -e[0])
        for _, i, q in everyone:
            splat(out, zbuf, cam, self.layers[i], q)
        k = min(1.0, strength + 0.2 * self.flare_curve())
        pic = Image.fromarray((graded(out, self.arena["grade"], k) * 255).astype(np.uint8))
        dr = ImageDraw.Draw(pic)
        dr.text((10, 10), label, fill=(255, 255, 255))
        dr.text((10, cam.H - 20), "offline approximation, not a Roblox capture", fill=(255, 255, 255))
        return pic


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("backdrop", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--rigs", type=Path)
    ap.add_argument("--bosses", default="dragon,serpent,golem,treant,guardian,titan")
    ap.add_argument("--fps", type=int, default=15)
    ap.add_argument("--width", type=int, default=960)
    ap.add_argument("--seconds", type=float, default=5.0)
    ap.add_argument("--no-video", action="store_true")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    data = json.loads(subprocess.run(["lune", "run", "tools/arena/dump"], cwd=ROOT, capture_output=True,
                                     text=True, check=True).stdout)
    W = a.width
    H = W * 9 // 16
    cam = Camera(W, H)
    dt = 1 / a.fps
    tiles = []
    for bid in a.bosses.split(","):
        rig = a.rigs / f"rig_{bid}.pkl" if a.rigs else None
        img, zbuf = scene(W, H, a.backdrop, rig, bid, -data.get("distances", {}).get(bid, -BOSS_Z))
        # late in the fight: the arena at full strength, settled
        fight = Fight(data, bid)
        for _ in range(int(8 / dt)):
            fight.step(dt, 1.0)
        tiles.append(fight.draw(img, zbuf, cam, 1.0, f"{bid}: late in the fight"))
        print(f"{bid}: {sum(len(layer.p) for layer in fight.layers)} particles", flush=True)
        if a.no_video:
            continue
        # the fight building up: from its start to a nail nearly home, with a signature flare
        fight = Fight(data, bid, seed=11)
        base = data["base"]
        for _ in range(int(5 / dt)):
            fight.step(dt, base)
        frames = int(a.seconds / dt)
        with tempfile.TemporaryDirectory() as tmp:
            for i in range(frames):
                strength = base + (1 - base) * i / max(frames - 1, 1)
                if i == int(1.5 / dt):
                    fight.flare(strength)
                fight.step(dt, strength)
                label = f"{bid}: strength {strength:.2f}" + ("  (signature flare)" if 0 <= fight.now - fight.flare_at < 1.6 else "")
                fight.draw(img, zbuf, cam, strength, label).save(Path(tmp) / f"f{i:04d}.png")
            subprocess.run(["/usr/bin/ffmpeg", "-y", "-loglevel", "error", "-framerate", str(a.fps), "-i",
                            str(Path(tmp) / "f%04d.png"), "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20",
                            str(a.out / f"arena_{bid}.mp4")], check=True)
    cols = 3
    rows = (len(tiles) + cols - 1) // cols
    sheet = Image.new("RGB", (W * cols, H * rows))
    for i, t in enumerate(tiles):
        sheet.paste(t, ((i % cols) * W, (i // cols) * H))
    sheet.save(a.out / "arena_sheet.png")


if __name__ == "__main__":
    main()
