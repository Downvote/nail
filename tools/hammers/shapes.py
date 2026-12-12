"""Shapes hammers are built from, in hammer space (studs, size 1): the
origin is the middle of the head where the handle goes through it, +X runs
from the striking face to the back of the head, +Z down the handle to the
grip, +Y sideways (Client.HammerModel). Every piece is tagged with the
region it is painted as (tools/hammers/hammers.py)."""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "maps"))
sys.path.insert(0, str(HERE.parent / "courtyard"))
from charts import Mesh, Rx, Ry, Rz, T, ccw, chamfered_rect, regular  # noqa: E402,F401

GRIP_END = 6.6
HEAD, FIT, WOOD, GRIP, ACCENT, ENGRAVE, GEM = 0, 1, 2, 3, 4, 5, 6
HANDLE = 16  # tag bit: the piece goes in the handle mesh, the rest in the head's
MAP_NAMES = ("Color", "Normal", "Roughness", "Metalness", "Emissive")


def tag(region: int, handle: bool = False) -> int:
    """Bit 0 is the painter's (fresh breaks), bits 1-3 the region, and
    HANDLE says which mesh: the head grows with a hammer's size and the
    handle keeps its length (Client.HammerModel)."""
    return region << 1 | (HANDLE if handle else 0)


def region_of(tags) -> np.ndarray:
    return (np.asarray(tags) >> 1) & 7


# ---------------------------------------------------------------- parts

X = Ry(90)  # a prism or lathe's local +Z along the head (+X)


def along_x(x: float = 0.0, y: float = 0.0, z: float = 0.0) -> np.ndarray:
    return T(x, y, z) @ X


def bevelled(x0: float, x1: float, b0: float, b1: float) -> list[tuple[float, float]]:
    prof = []
    prof += [(x0, b0), (x0 + b0, 0.0)] if b0 > 0 else [(x0, 0.0)]
    prof += [(x1 - b1, 0.0), (x1, b1)] if b1 > 0 else [(x1, 0.0)]
    return prof


def head_section(m: Mesh, poly, x0: float, x1: float, region: int, b0=0.04, b1=0.04) -> None:
    """A length of head along X with the cross-section `poly` (in (z, y),
    as Ry(90) lays it), its ends bevelled."""
    m.prism(X, poly, bevelled(x0, x1, b0, b1), tag(region))


def ring_x(m: Mesh, profile, region: int, n: int = 18) -> None:
    """Round about the X axis: (radius, x) pairs."""
    m.lathe(X, profile, n, tag(region))


def sphere(m: Mesh, cx: float, r: float, region: int, n: int = 18, start: float = -1.0) -> None:
    a = np.linspace(np.arcsin(start), np.pi / 2, 10)
    prof = [(max(r * np.cos(t), 0.0), cx + r * np.sin(t)) for t in a]
    m.lathe(X, prof, n, tag(region))


def handle(m: Mesh, top: float, *, collar: bool = True, pommel: bool = True, r: float = 0.19) -> float:
    """The handle from inside the head (z = top) down to GRIP_END: a shaft
    swelling a little toward the grip, a leather wrap over the grip, a
    metal collar under the head and a pommel. Returns the shaft's radius."""
    end = GRIP_END - (0.16 if pommel else 0.0)
    prof = [(r, top), (r * 0.95, 2.2), (r * 1.02, 4.2), (r * 1.08, end - 0.25), (r * 1.02, end)]
    if not pommel:
        prof += [(r * 0.7, end + 0.04), (0.0, end + 0.06)]
    m.lathe(np.eye(4), prof, 16, tag(WOOD, True), caps=(True, pommel))
    g0, g1 = 4.15, end - 0.08
    m.lathe(np.eye(4), [(r * 1.04, g0), (r * 1.2, g0 + 0.05), (r * 1.22, g1 - 0.05), (r * 1.1, g1)], 18, tag(GRIP, True))
    if collar:
        c0 = top + 0.02
        m.lathe(np.eye(4), [(r * 1.25, c0), (r * 1.35, c0 + 0.04), (r * 1.35, c0 + 0.22), (r * 1.2, c0 + 0.28)], 16, tag(FIT))
    if pommel:
        m.lathe(np.eye(4), [(r * 1.0, end - 0.04), (r * 1.4, end + 0.02), (r * 1.45, GRIP_END - 0.06),
                            (r * 1.1, GRIP_END + 0.02), (0.0, GRIP_END + 0.05)], 16, tag(FIT, True))
    return r


def handle_cap(m: Mesh, z: float, r: float = 0.19) -> None:
    """The end of the handle showing through the top of the head, wedged."""
    m.lathe(np.eye(4), [(r, z + 0.12), (r, z - 0.02), (r * 0.9, z - 0.035), (0.0, z - 0.04)], 14, tag(WOOD))


def outline(points, widths) -> np.ndarray:
    """A tapering strip along a centre line, as an outline."""
    P = np.asarray(points, float)
    left, right = [], []
    for i, (pt, w) in enumerate(zip(P, widths)):
        d = P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]
        d /= np.linalg.norm(d)
        nrm = np.array([-d[1], d[0]])
        left.append(pt + nrm * w / 2)
        right.append(pt - nrm * w / 2)
    return np.array(right + left[::-1])


def facing(n: np.ndarray, at: np.ndarray) -> np.ndarray:
    """A frame at `at` whose local +Z is the unit vector n (which runs
    across the head, so square to X)."""
    z = n / np.linalg.norm(n)
    x = np.array([1.0, 0.0, 0.0])
    x = x - z * (x @ z)
    x /= np.linalg.norm(x)
    f = np.eye(4)
    f[:3, 0], f[:3, 1], f[:3, 2], f[:3, 3] = x, np.cross(z, x), z, at
    return f


RIVET = [(0.06, 0.0), (0.056, 0.018), (0.038, 0.036), (0.0, 0.045)]


def hoop(m: Mesh, sec, x: float, width: float, region: int) -> None:
    """An iron hoop shrunk on round the head at x: the head's own outline
    let out a little, its edges bevelled back to the stone, and a rivet on
    the top and on either side."""
    sec = ccw(np.asarray(sec, float))
    r = np.linalg.norm(sec, axis=1, keepdims=True)
    band = sec * (r + 0.065) / r
    w = width / 2
    m.prism(X, band, [(x - w, 0.04), (x - w + 0.035, 0.0), (x + w - 0.035, 0.0), (x + w, 0.04)], tag(region))
    k = len(band)
    best: dict[str, tuple[float, np.ndarray, np.ndarray]] = {}
    for i in range(k):
        a, b = band[i], band[(i + 1) % k]
        d = b - a
        n2 = np.array([d[1], -d[0]]) / np.linalg.norm(d)  # outward, the outline anticlockwise
        mid = (a + b) / 2
        nw = X[:3, :3] @ np.array([n2[0], n2[1], 0.0])
        pw = (X @ np.array([mid[0], mid[1], x, 1.0]))[:3]
        for side, want in (("left", np.array([0, -1.0, 0])), ("right", np.array([0, 1.0, 0])),
                           ("top", np.array([0, 0, -1.0]))):
            score = float(nw @ want)
            if score > 0.75 and score > best.get(side, (-1.0, None, None))[0]:
                best[side] = (score, nw, pw)
    for _, nw, pw in best.values():
        m.lathe(facing(nw, pw), RIVET, 8, tag(region), caps=(False, False))


