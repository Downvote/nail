"""Seamless block tiles for the sandbox (request: "For in world cubes, you
can make them simple 6 face cubes, and the textures should seamlessly loop
with each other like in minecraft").

Each material's tile is cut from its cube's top face (assets/maps/cubes,
tools/slabs/cubepaint.py), inside the painted edges and their wear, its
shading evened out so a wall of it doesn't show squares, and its opposite
sides joined along the path where they differ least, so blocks side by side
run into each other. SIDE x SIDE tiles go on one sheet, neighbours in
rarity together (a stash is mostly of one stretch of the climb, so few
sheets are loaded at once), each with a border of its own other side so
mipmaps don't bleed. The first sheets hold the crafted blocks' patterns
(planks, bricks, roof tiles, plating, cloth and plain), each as it comes and
in every one of the painter's dyes (Shared.SandboxRules). The meshes that show them, one per place on a sheet,
are tools/sandbox/block.py's.

    python3 tools/sandbox/tiles.py sheets [n..]  # assets/maps/tiles/Tiles_NNN.png and tiles.json
    python3 tools/sandbox/tiles.py look a b c    # out/look.png: those materials, 3 x 3 blocks each
"""

from __future__ import annotations

import json
import re
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CUBES = ROOT / "assets" / "maps" / "cubes"
OUT = ROOT / "assets" / "maps" / "tiles"
SIDE = 4  # tiles along a sheet
SHEET = 1024
CELL = SHEET // SIDE
GUTTER = 8
TILE = CELL - 2 * GUTTER
CROP = (74, 438)  # of the cube's 512-texel top face: inside its edge wear
LAP = 84  # texels of the crop the two sides share
MENDED = ("afterglow",)
EVEN = 0.7  # how much of the broad light and dark goes


def materials() -> list[str]:
    """Every material's id, commonest first, as Config lists them."""
    text = (ROOT / "src" / "shared" / "Config.luau").read_text()
    text = text[text.index("local MATERIAL_SPECS"):text.index("Config.MATERIALS = {}")]
    found = re.findall(r'\n\tm\(\s*"([a-z0-9]+)",\s*"[^"]*",\s*([\d._e+]+)', text)
    if not found:
        raise SystemExit("no materials found in Config.luau")
    return [name for name, _ in sorted(found, key=lambda f: float(f[1].replace("_", "")))]


def cut(cost: np.ndarray) -> np.ndarray:
    """For each row, the column of the cheapest top-to-bottom path."""
    h, w = cost.shape
    total = cost.copy()
    for y in range(1, h):
        up = total[y - 1]
        left = np.concatenate([[np.inf], up[:-1]])
        right = np.concatenate([up[1:], [np.inf]])
        total[y] += np.minimum(up, np.minimum(left, right))
    path = np.zeros(h, int)
    path[-1] = int(total[-1].argmin())
    for y in range(h - 2, -1, -1):
        x = path[y + 1]
        lo, hi = max(x - 1, 0), min(x + 2, w)
        path[y] = lo + int(total[y, lo:hi].argmin())
    return path


def join(img: np.ndarray, lap: int) -> np.ndarray:
    """Wraps an image left to right: its last `lap` columns are laid over
    its first along the cheapest path, softened a little, and cut off."""
    h, w, _ = img.shape
    head, tail = img[:, :lap], img[:, w - lap:]
    cost = ((head - tail) ** 2).sum(-1)
    cost = gaussian_filter(cost, 1.0)
    path = cut(cost + 1e-6)
    x = np.arange(lap)[None, :]
    k = 1 / (1 + np.exp(-(x - path[:, None]) / 2.0))  # 0: the tail, 1: the head
    # fully one or the other at the lap's ends, so nothing breaks there
    ramp = np.clip(np.minimum(np.arange(lap), np.arange(lap)[::-1]) / 6, 0, 1)[None, :]
    hard = (x >= lap / 2).astype(float)
    k = k * ramp + hard * (1 - ramp)
    k = k[..., None]
    out = img[:, : w - lap].copy()
    out[:, :lap] = head * k + tail * (1 - k)
    return out


def even(img: np.ndarray) -> np.ndarray:
    """Takes most of the broad light and dark out, keeping the colour."""
    broad = np.stack([gaussian_filter(img[..., c], 60, mode="reflect") for c in range(3)], -1)
    return img - EVEN * (broad - broad.mean((0, 1)))


def mend(img: np.ndarray) -> np.ndarray:
    """Paints out a stray bar of pure magenta (one cube map has it)."""
    r, g, b = (img[..., c] for c in range(3))
    bad = (r > 190) & (b > 120) & (g < 90) & (r + b - 2 * g > 260)
    if not 20 < bad.sum() < 0.02 * bad.size:
        return img
    import cv2

    # the stain round it too: filled from further out, and its grain put back
    mask = cv2.dilate(bad.astype(np.uint8), np.ones((3, 3), np.uint8), iterations=30)
    far = np.stack([gaussian_filter(img[..., c] * (1 - mask), 34) for c in range(3)], -1)
    far /= gaussian_filter(1.0 - mask, 34)[..., None]
    grain = np.roll(img, 130, 0)
    grain = grain - np.stack([gaussian_filter(grain[..., c], 12) for c in range(3)], -1)
    k = gaussian_filter(mask.astype(np.float32), 7)[..., None]
    return (img * (1 - k) + (far + grain) * k).astype(np.float32)


def tile(name: str) -> Image.Image:
    """A material's tile, TILE across, wrapping both ways."""
    path = CUBES / f"Cube{name.capitalize()}_Color.png"
    lo, hi = CROP
    img = np.asarray(Image.open(path).convert("RGB").crop((lo, lo, hi, hi)), np.float32)
    if name in MENDED:
        img = mend(img)
    img = even(img)
    img = join(img, LAP)
    img = join(img.transpose(1, 0, 2), LAP).transpose(1, 0, 2)
    # shrink a wrapped copy, so the edges are filtered across the join
    n = img.shape[0]
    pad = n // 4
    big = np.pad(img, ((pad, pad), (pad, pad), (0, 0)), mode="wrap")
    m = big.shape[0]
    to = round(TILE * m / n)
    small = Image.fromarray(np.clip(big, 0, 255).astype(np.uint8)).resize((to, to), Image.LANCZOS)
    p = round(pad * TILE / n)
    return small.crop((p, p, p + TILE, p + TILE))


def dyes() -> list[tuple[str, tuple[int, int, int]]]:
    text = (ROOT / "src" / "shared" / "SandboxRules.luau").read_text()
    found = re.findall(r'id = "(#\w+)", name = "[^"]*", color = "#(\w{6})"', text)
    return [(i, tuple(int(c[k:k + 2], 16) for k in (0, 2, 4))) for i, c in found]


def noise(seed: int, cells: int) -> np.ndarray:
    """Soft noise TILE across that wraps, about 0 +- 1."""
    n = np.random.default_rng(seed).normal(size=(TILE, TILE))
    n = gaussian_filter(n, TILE / cells / 2, mode="wrap")
    return n / n.std()


# the crafted blocks' patterns: the courtyard's texture each comes from (or
# none), and its own colour (None: as the texture is)
PATTERNS = {
    "@planks": ("WoodPlanks", None),
    "@bricks": ("StoneBrickLight", (152, 150, 160)),
    "@tiles": ("RoofRed", None),
    "@plating": ("MetalSteel", None),
    "@cloth": (None, (238, 226, 204)),
    "@plain": (None, (225, 238, 245)),
}


RIVETS = (28, 212)  # where the plating's are, along its tile


def pattern(name: str, dye: tuple[int, int, int] | None) -> np.ndarray:
    """A crafted block's tile, in its own colour or a dye."""
    source, own = PATTERNS[name]
    if source:
        img = Image.open(ROOT / "assets" / "textures" / f"{source}.png").convert("RGB")
        img = np.asarray(img.resize((TILE, TILE), Image.LANCZOS), np.float32)
        if name == "@plating":
            # its sheen calmed to a plain plate; the seams and rivets stay
            y, x = np.mgrid[0:TILE, 0:TILE]
            edge = np.minimum.reduce([x, y, TILE - 1 - x, TILE - 1 - y])
            flat = np.median(img, (0, 1))
            keep = edge < 15  # the seam round the plate
            for rx, ry in ((0, 0), (0, 1), (1, 0), (1, 1)):
                cx, cy = RIVETS[rx], RIVETS[ry]
                keep |= (x - cx) ** 2 + (y - cy) ** 2 < 13**2
            k = gaussian_filter(keep.astype(np.float32), 1.5)[..., None]
            calm = flat * (1 + 0.012 * noise(8, 5)[..., None])
            img = img * k + calm * (1 - k)
    elif name == "@cloth":
        y, x = np.mgrid[0:TILE, 0:TILE]
        over = ((x // 5 + y // 5) % 2).astype(np.float32)
        thread = np.where(over > 0, np.sin((y % 5 + 0.5) / 5 * np.pi), np.sin((x % 5 + 0.5) / 5 * np.pi))
        img = 1 + 0.07 * (thread - 0.6) + 0.015 * noise(3, 5)
        img = np.repeat(img[..., None], 3, -1) * 128
    else:
        img = np.repeat((1 + 0.012 * noise(5, 4) + 0.008 * noise(6, 24))[..., None], 3, -1) * 128
    colour = dye or own
    if colour:
        light = img @ np.array([0.3, 0.59, 0.11], np.float32)
        light = light / np.median(light)
        if name == "@tiles":
            light = 1 + (light - 1) * 0.8
        img = np.asarray(colour, np.float32) * light[..., None]
        # past full, towards white, so pale dyes keep their pattern
        img = np.where(img > 255, 255, img)
    return np.clip(img, 0, 255).astype(np.uint8)


def sheet(job: tuple[int, list[str]]) -> int:
    n, names = job
    img = np.zeros((SHEET, SHEET, 3), np.uint8)
    for i, name in enumerate(names):
        if not name:
            continue
        if name[0] == "@":
            kind, _, dye = name.partition("#")
            body = pattern(kind, dict(dyes()).get("#" + dye) if dye else None)
        else:
            body = np.asarray(tile(name))
        t = np.pad(body, ((GUTTER, GUTTER), (GUTTER, GUTTER), (0, 0)), mode="wrap")
        x, y = (i % SIDE) * CELL, (i // SIDE) * CELL
        img[y:y + CELL, x:x + CELL] = t
    Image.fromarray(img).save(OUT / f"Tiles_{n:03d}.png", optimize=True)
    return n


def sheets(only: list[str]) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    names = materials()
    missing = [n for n in names if not (CUBES / f"Cube{n.capitalize()}_Color.png").exists()]
    if missing:
        raise SystemExit(f"{len(missing)} materials have no cube: {missing[:8]}")
    crafted = [p + d for p in PATTERNS for d in [""] + [i for i, _ in dyes()]]
    per = SIDE * SIDE
    names = crafted + [""] * (-len(crafted) % per) + names
    jobs = [(i // per + 1, names[i:i + per]) for i in range(0, len(names), per)]
    with ProcessPoolExecutor(4) as pool:
        for n in pool.map(sheet, [j for j in jobs if not only or str(j[0]) in only]):
            if n % 20 == 0:
                print(f"sheet {n} of {len(jobs)}", flush=True)
    (OUT / "tiles.json").write_text(json.dumps({"side": SIDE, "sheets": [j[1] for j in jobs]}, indent=0) + "\n")
    print(f"{len([n for n in names if n])} tiles on {len(jobs)} sheets")


def look(names: list[str], out: Path) -> None:
    """Three by three blocks of each, as a wall of them shows."""
    size = 150
    cols = 6
    rows = -(-len(names) // cols)
    img = Image.new("RGB", (cols * (size * 3 + 10), rows * (size * 3 + 26)), (24, 22, 28))
    d = ImageDraw.Draw(img)
    for i, name in enumerate(names):
        t = tile(name).resize((size, size), Image.LANCZOS)
        x, y = (i % cols) * (size * 3 + 10), (i // cols) * (size * 3 + 26)
        for a in range(3):
            for b in range(3):
                img.paste(t, (x + a * size, y + b * size))
        d.text((x + 4, y + size * 3 + 6), name, fill=(240, 230, 210))
    out.parent.mkdir(exist_ok=True)
    img.save(out)
    print(out)


if __name__ == "__main__":
    if sys.argv[1:2] == ["sheets"]:
        sheets(sys.argv[2:])
    elif sys.argv[1:2] == ["look"]:
        look(sys.argv[2:], HERE / "out" / "look.png")
    else:
        raise SystemExit(__doc__)
