"""The cube the menus show each material as (request: "For materials in uis
like hammer and material tabs, show them as bevelled cubes instead of
slabs. Make texture variations for uv maps of these cubes, with proper edge
weathering/detail and centered details").

A cube SIDE studs across with every edge and corner rounded to RADIUS in
SEGMENTS steps. It is made face by face: each face of the plain cube is a
grid, and each grid point is pulled in onto the rounded cube (to the
nearest point of the inner box, then RADIUS out along that direction), so
each face keeps its own share of the rounded edges round it, out to the
45-degree line where it meets the next face. Each face, with that share,
is one square chart on the texture, laid out so the three faces the menus
see (top, front, right) get a 512-texel quarter each and the three they
never see (back, left, bottom) a 256-texel cell. tools/slabs/cubepaint.py
paints each material's maps for this layout.

Faces are laid with image up being world up on the four sides, and the far
side on the top (and the near side on the bottom), each as seen from
outside, so the normal maps' green (image up, OpenGL style) and red (image
right) are each face's own tangent frame. Positions are studs, Y up, the
camera on +Z, as Roblox has them; tools/slabs/block.py exports the cube
with the block's meshes, as a fourth MeshPart, so the server's ImportFit
works out its turn with theirs.

    python3 tools/slabs/cube.py   # tools/slabs/out/cube_mesh.png: the mesh and its UV layout
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "courtyard"))
import fbx  # noqa: E402

SIDE = 2.0
RADIUS = 0.17  # studs: how round the edges are
SEGMENTS = 3  # steps round each face's half of an edge
ATLAS = 1024
NAME = "Cube"
H = SIDE / 2
K = RADIUS / H  # the rounding, in face units (a face runs -1..1)
A = 1 - K  # where a face's flat part ends, in face units

X, Y, Z = np.eye(3)
# name: (outward normal, image right, image down, cell (x, y, size) in texels)
FACES: dict[str, tuple[np.ndarray, np.ndarray, np.ndarray, tuple[int, int, int]]] = {
    "top": (Y, X, Z, (0, 0, 512)),
    "front": (Z, X, -Y, (0, 512, 512)),
    "right": (X, -Z, -Y, (512, 0, 512)),
    "back": (-Z, -X, -Y, (512, 512, 256)),
    "left": (-X, Z, -Y, (768, 512, 256)),
    "bottom": (-Y, X, -Z, (512, 768, 256)),
}
SEEN = ("front", "top", "right")  # the order faces take squares: the front, most in view, first (and the feature drawn once)


def gutter(size: int) -> int:
    """Texels round a chart, so mipmaps don't bleed in the next one's."""
    return 8 if size >= 512 else 5


def to_grid(q: np.ndarray) -> np.ndarray:
    """A face's texture coordinate (-1..1, linear in texels) to its grid
    coordinate on the plain cube. The texture runs evenly along the
    rounded edge (by its angle) rather than by the grid, which would
    stretch it toward the 45-degree line."""
    q = np.asarray(q, float)
    m = np.abs(q)
    edge = A + K * np.tan(np.clip((m - A) / K, 0, 1) * np.pi / 4)
    return np.sign(q) * np.where(m > A, edge, m)


def to_texture(s: np.ndarray) -> np.ndarray:
    """The inverse of to_grid."""
    s = np.asarray(s, float)
    m = np.abs(s)
    edge = A + K * np.arctan(np.clip((m - A) / K, 0, None)) / (np.pi / 4)
    return np.sign(s) * np.where(m > A, edge, m)


def surface(face: str, qx: np.ndarray, qy: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Points (studs) and normals on the rounded cube at texture
    coordinates (qx right, qy down, -1..1) of a face."""
    n, r, d, _ = FACES[face]
    sx, sy = to_grid(qx), to_grid(qy)
    p = n + sx[..., None] * r + sy[..., None] * d  # on the plain cube, face units
    c = np.clip(p, -A, A)
    out = p - c
    out /= np.linalg.norm(out, axis=-1, keepdims=True)
    return (c + K * out) * H, out


def edge_distance(qx: np.ndarray, qy: np.ndarray) -> np.ndarray:
    """Studs from each texel to the nearest 45-degree line where its face
    meets the next (along the surface), soft at the corners so they read
    as more worn than the edges."""
    arc = RADIUS * np.pi / 4  # a face's half of a rounded edge, along it

    def one(q):
        m = np.abs(q)
        return np.where(m > A, arc * (1 - (m - A) / K), arc + (A - m) * H)

    gx, gy = one(qx), one(qy)
    t = 0.03
    return -t * np.log(np.exp(-gx / t) + np.exp(-gy / t))


def knots() -> np.ndarray:
    """The grid's texture coordinates along one axis: the flat part's two
    ends and SEGMENTS steps round each rounded edge."""
    steps = A + K * np.arange(1, SEGMENTS + 1) / SEGMENTS
    return np.concatenate([-steps[::-1], [-A, A], steps])


def uv(face: str, qx: np.ndarray, qy: np.ndarray) -> np.ndarray:
    """Atlas UVs (v up) of texture coordinates on a face."""
    x0, y0, size = FACES[face][3]
    g = gutter(size)
    px = x0 + g + (qx + 1) / 2 * (size - 2 * g)
    py = y0 + g + (qy + 1) / 2 * (size - 2 * g)
    return np.stack([px / ATLAS, 1 - py / ATLAS], -1)


def triangles() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Every triangle's corners (T, 3, 3), UVs (T, 3, 2) and smooth
    normals (T, 3, 3), anticlockwise seen from outside."""
    k = knots()
    qx, qy = np.meshgrid(k, k, indexing="xy")
    ps, uvs, ns = [], [], []
    for face in FACES:
        p, n = surface(face, qx, qy)
        t = uv(face, qx, qy)
        m = len(k)
        for j in range(m - 1):
            for i in range(m - 1):
                a, b, c, d = (j, i), (j, i + 1), (j + 1, i + 1), (j + 1, i)
                # right then down is clockwise seen from outside: a, d, c and a, c, b turn the other way
                for tri in ((a, d, c), (a, c, b)):
                    ps.append([p[v] for v in tri])
                    uvs.append([t[v] for v in tri])
                    ns.append([n[v] for v in tri])
    p, t, n = np.array(ps), np.array(uvs), np.array(ns)
    # keep only triangles with area (none collapse, but be sure), wound outward
    face_n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    flip = np.sum(face_n * n.mean(1), 1) < 0
    p[flip], t[flip], n[flip] = p[flip][:, ::-1], t[flip][:, ::-1], n[flip][:, ::-1]
    return p, t, n


def records() -> np.ndarray:
    p, t, n = triangles()
    rec = np.zeros(len(p), fbx.SMOOTH_RECORD)
    fn = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    rec["p"], rec["n"], rec["c"], rec["uv"], rec["vn"] = p, fn / np.linalg.norm(fn, axis=1, keepdims=True), 1.0, t, n
    return rec


def main() -> None:
    from PIL import Image, ImageDraw

    p, t, _ = triangles()
    img = Image.new("RGB", (ATLAS, ATLAS), (20, 18, 22))
    d = ImageDraw.Draw(img)
    for face, (_, _, _, (x0, y0, size)) in FACES.items():
        d.rectangle([x0, y0, x0 + size - 1, y0 + size - 1], outline=(90, 80, 70))
        d.text((x0 + 12, y0 + 12), face, fill=(240, 220, 120))
    for tri in t:
        q = [(u * ATLAS, (1 - v) * ATLAS) for u, v in tri]
        d.polygon(q, outline=(120, 200, 255))
    out = HERE / "out" / "cube_mesh.png"
    out.parent.mkdir(exist_ok=True)
    img.save(out)
    lo, hi = p.reshape(-1, 3).min(0), p.reshape(-1, 3).max(0)
    print(f"{len(p)} triangles, bounds {lo.round(3)} .. {hi.round(3)}; {out}")


if __name__ == "__main__":
    main()
