"""Offline clips of a boss: it drops in, idles, does its signature move,
flinches at three strikes and is blown apart. The poses come from the
game's own BossAnim (src/shared/BossAnim.luau, run through Lune); the
pieces' flight is a simple simulation standing in for Roblox physics.
A guide to the motion, not a capture of the game.

    python3 -I tools/bosses/clips/render.py <bossId> <rig.pkl> <outdir> [--fps 15] [--size 480]

Writes <outdir>/<bossId>_clip.mp4 (with the system's ffmpeg) and a contact sheet <outdir>/<bossId>_sheet.png."""
import argparse
import json
import pickle
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(ROOT / "tools" / "maps"))
sys.path.insert(0, str(ROOT / "tools" / "hammers"))

import bosses  # noqa: E402
import meshy_rigs  # noqa: E402
from paint import hexc  # noqa: E402


def angles(r):
    """Roblox's CFrame.Angles(x, y, z): Rx * Ry * Rz."""
    x, y, z = r
    cx, sx, cy, sy, cz, sz = np.cos(x), np.sin(x), np.cos(y), np.sin(y), np.cos(z), np.sin(z)
    rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return rx @ ry @ rz


def frame(R, t):
    m = np.eye(4)
    m[:3, :3] = R
    m[:3, 3] = t
    return m


def solve(rig, pose):
    """Each part's frame in boss space, as the client solves it:
    origin * root * tilt * (parent's * pivot * turn * unpivot)."""
    names, parents, pivots = rig["names"], rig["parents"], rig["pivots"]
    world = {}
    order = []
    left = list(range(len(names)))
    while left:  # parents first
        for j in list(left):
            if parents[j] is None or parents[j] in world:
                turn = pose["bones"].get(names[j], [0, 0, 0])
                m = frame(np.eye(3), pivots[j]) @ frame(angles(turn), np.zeros(3)) @ frame(np.eye(3), -pivots[j])
                world[names[j]] = (world[parents[j]] if parents[j] else np.eye(4)) @ m
                order.append(j)
                left.remove(j)
    top = frame(np.eye(3), pose["root"]) @ frame(angles(pose["tilt"]), np.zeros(3))
    return [top @ world[n] for n in names]


def mesh(rig):
    """Every chunk's triangles (bands included) with UVs in a 2 x 2 tiling
    of the texture sets, and the maps tiled to match."""
    S = rig["sets"][0]["maps"]["Color"].shape[0]
    where = [{int(t): i for i, t in enumerate(st["tris"])} for st in rig["sets"]]
    chunks = []
    for pc, j in enumerate(rig["owner"]):
        k = rig["chunk_set"][pc]
        tri = np.array(sorted(set(int(t) for t in rig["members"][pc])))
        u = rig["sets"][k]["uv"][[where[k][t] for t in tri]].copy()
        r, c = divmod(k, 2)
        u[..., 0] = (u[..., 0] + c) / 2
        u[..., 1] = (u[..., 1] + (1 - r)) / 2
        chunks.append({"part": int(j), "tri": tri, "uv": u})
    maps = {}
    for m in ("Color", "Normal", "Roughness", "Metalness", "Emissive"):
        have = [st["maps"].get(m) for st in rig["sets"]]
        if all(a is None for a in have):
            continue
        ref = next(a for a in have if a is not None)
        big = np.zeros((2 * S, 2 * S) + ref.shape[2:], np.float32)
        if m == "Normal":
            big[...] = (0.5, 0.5, 1.0)
        for k, a in enumerate(have):
            if a is not None:
                r, c = divmod(k, 2)
                big[r * S:(r + 1) * S, c * S:(c + 1) * S] = a.astype(np.float32) / 255
        maps[m] = big
    return chunks, maps


def poses(bid):
    """The clips' poses from the game's BossAnim, and the burst of each chunk."""
    out = subprocess.run(["lune", "run", "tools/bosses/clips/dump", bid, str(FPS)] + ([CHUNKS] if CHUNKS else []),
                         cwd=ROOT, capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def add(a, b):
    bones = dict(a["bones"])
    for k, v in b["bones"].items():
        bones[k] = list(np.add(bones.get(k, [0, 0, 0]), v))
    return {"root": list(np.add(a["root"], b["root"])), "tilt": list(np.add(a["tilt"], b["tilt"])), "bones": bones}


def main():
    global FPS, CHUNKS
    ap = argparse.ArgumentParser()
    ap.add_argument("bid")
    ap.add_argument("rig", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--fps", type=int, default=15)
    ap.add_argument("--size", type=int, default=480)
    a = ap.parse_args()
    FPS, W = a.fps, a.size
    rig = pickle.load(open(a.rig, "rb"))
    cfg = meshy_rigs.RIGS[a.bid]
    chunks, maps = mesh(rig)
    p0, vn0 = rig["p"], rig["vn"]
    rest = solve(rig, {"root": [0, 0, 0], "tilt": [0, 0, 0], "bones": {}})
    centre = p0.reshape(-1, 3).mean(0)
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
        json.dump({"centre": centre.tolist(),
                   "chunks": [p0[c["tri"]].reshape(-1, 3).mean(0).tolist() for c in chunks]}, f)
        CHUNKS = f.name
    d = poses(a.bid)
    tint = hexc(cfg.glow.tint) if cfg.glow else (1, 1, 1)
    strength = max(st["strength"] for st in rig["sets"])
    lo, hi = p0.reshape(-1, 3).min(0), p0.reshape(-1, 3).max(0)
    size = float(np.linalg.norm(hi - lo))
    look_at = np.array([0.0, (lo[1] + hi[1]) * 0.45, (lo[2] + hi[2]) / 2])
    eye = look_at + np.array([-0.35, 0.18, -1.0]) / np.linalg.norm([-0.35, 0.18, -1.0]) * size * 1.55

    # the fight, as frames of (pose, label)
    seq = []
    for f in d["clips"]["drop"]:
        seq.append((f, "spawn: drop in and land"))
    idle = d["clips"]["idle"]
    for i in range(int(FPS * 1.4)):
        seq.append((idle[i % len(idle)], "idle"))
    for f in d["clips"]["signature"]:
        seq.append((f, "signature move"))
    hit = d["clips"]["hit"]
    for n in range(3):
        for i in range(len(hit)):
            seq.append((add(idle[(n * 7 + i) % len(idle)], hit[i]), "hit by strikes"))
    last = seq[-1][0]

    frames = []
    def shot(parts_p, parts_vn, label, shake=0.0):
        e = eye + (np.random.default_rng(len(frames)).normal(0, shake, 3) if shake else 0)
        im = bosses.render(parts_p, parts_uv, parts_vn, maps, tint, strength, [(e, look_at, 38.0)], W=W, H=W)
        ImageDraw.Draw(im).text((10, 10), f"{a.bid} - {label}", fill=(255, 255, 255))
        frames.append(im)

    parts_uv = np.concatenate([c["uv"] for c in chunks])
    events = {k: [e["at"] for e in v] for k, v in d["events"].items()}
    for i, (pose, label) in enumerate(seq):
        F = solve(rig, pose)
        P, N = [], []
        for c in chunks:
            M = F[c["part"]] @ np.linalg.inv(rest[c["part"]])
            q = p0[c["tri"]] @ M[:3, :3].T + M[:3, 3]
            P.append(q)
            N.append(vn0[c["tri"]] @ M[:3, :3].T)
        shake = 0.0
        if label.startswith("spawn") and any(abs(i / FPS - t) < 0.15 for t in events["drop"]):
            shake = 0.12
        shot(np.concatenate(P), np.concatenate(N), label, shake)

    # beaten: every chunk flies from where it stood
    F = solve(rig, last)
    state = []
    for c, (vel, spin) in zip(chunks, d["burst"]):
        M = F[c["part"]]
        q = p0[c["tri"]] @ M[:3, :3].T + M[:3, 3]
        n = vn0[c["tri"]] @ M[:3, :3].T
        cen = q.reshape(-1, 3).mean(0)
        state.append({"q": q - cen, "n": n, "c": cen, "v": np.array(vel, float), "w": np.array(spin, float),
                      "R": np.eye(3)})
    dt = 1 / FPS
    steps = int(d["burst_time"] * FPS)
    for s in range(steps):
        P, N = [], []
        fade = min(1.0, (steps - s) / (0.6 * FPS))  # the pieces shrink away at the end (they fade in game)
        for st in state:
            sub = 4
            for _ in range(sub):
                h = dt / sub
                st["v"][1] -= d["gravity"] * h
                st["c"] = st["c"] + st["v"] * h
                st["R"] = angles(st["w"] * h) @ st["R"]
                if st["c"][1] < 0.25:  # the ground
                    st["c"][1] = 0.25
                    st["v"] = st["v"] * np.array([0.6, -0.3, 0.6])
                    st["w"] = st["w"] * 0.6
            P.append(st["q"] @ st["R"].T * fade + st["c"])
            N.append(st["n"] @ st["R"].T)
        shot(np.concatenate(P), np.concatenate(N), "beaten: blown apart", 0.15 if s < 3 else 0.0)

    a.out.mkdir(parents=True, exist_ok=True)
    path = a.out / f"{a.bid}_clip.mp4"
    with tempfile.TemporaryDirectory() as tmp:
        for i, f in enumerate(frames):
            f.save(f"{tmp}/{i:04d}.png")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(FPS), "-i", f"{tmp}/%04d.png",
                        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20", str(path)], check=True)
    picks = np.linspace(0, len(frames) - 1, 8).astype(int)
    sheet = Image.new("RGB", (4 * W, 2 * W))
    for k, i in enumerate(picks):
        sheet.paste(frames[i], ((k % 4) * W, (k // 4) * W))
    sheet.save(a.out / f"{a.bid}_sheet.png")
    print("wrote", path, len(frames), "frames")


if __name__ == "__main__":
    main()
