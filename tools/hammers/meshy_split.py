#!/usr/bin/env python3
"""Split a Meshy set (several hammers in one model) into hammers.

A set is one Meshy text-to-3d model (smart topology) of several hammers of
different materials side by side: meshy/sets/<set>/model.glb (not kept in
git). Each piece of a hammer comes out as a separate piece of mesh; each
piece goes to the hammer whose middle along the row is nearest (the pieces
of one hammer need not touch, and neighbouring hammers may).

The hammers are taken row by row (--rows, along the set's narrower way),
each row along its length, and given the ids in the order listed, so list
them as they lie: the review render (meshy_import.py --sheet) shows which
is which, and the ids can be listed again in another order. Each hammer gets meshy/<id>/part.json for
meshy_import.py: the set's model and the hammer's triangles.

    python3 tools/hammers/meshy_split.py set2 birch copper ice emerald
    python3 tools/hammers/meshy_split.py set3 --rows 4 birch bamboo ...
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "bosses"))
sys.path.insert(0, str(HERE))
import meshy_bake  # noqa: E402
import meshy_import as mi  # noqa: E402

MESHY = HERE / "meshy"


def pieces(p) -> np.ndarray:
    """Which piece of mesh (connected once welded) each triangle is on."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components

    v, f = meshy_bake.weld(p)
    rows = np.concatenate([f[:, 0], f[:, 1], f[:, 2]])
    cols = np.concatenate([f[:, 1], f[:, 2], f[:, 0]])
    n = len(v)
    _, lab = connected_components(coo_matrix((np.ones(len(rows)), (rows, cols)), shape=(n, n)), directed=False)
    return lab[f[:, 0]]


def hammers(p, lab: np.ndarray, n: int, rows: int) -> list[np.ndarray]:
    """The triangles of each of n hammers lying in `rows` rows: each piece
    goes to the hammer whose middle is nearest its own (k-means, by area, in
    the plane the set is spread over). Pieces of one hammer need not touch,
    and neighbouring hammers may. In order: row by row, along each row."""
    area = np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1) / 2
    ids = np.unique(lab)
    w = np.array([area[lab == i].sum() for i in ids])
    c = np.array([(p[lab == i].mean(1) * area[lab == i, None]).sum(0) / max(area[lab == i].sum(), 1e-12)
                  for i in ids])
    spread = np.ptp(c, axis=0)
    along, across = np.argsort(spread)[::-1][:2]  # rows run along the wider way
    x = c[:, [along, across]]
    # start from a grid of `rows` rows over the set's extent
    lo, hi = x.min(0), x.max(0)
    cols = -(-n // rows)
    gx = lo[0] + (hi[0] - lo[0]) * (np.arange(cols) + 0.5) / cols
    gy = lo[1] + (hi[1] - lo[1]) * (np.arange(rows) + 0.5) / rows
    centres = np.array([(a, b) for b in gy for a in gx])[:n]
    for _ in range(200):
        k = np.argmin(((x[:, None] - centres[None]) ** 2).sum(-1), axis=1)
        moved = np.array([np.average(x[k == j], axis=0, weights=w[k == j]) if (k == j).any() else centres[j]
                          for j in range(n)])
        if np.allclose(moved, centres):
            break
        centres = moved
    # row by row (across), then along each row
    by_row = np.argsort(centres[:, 1], kind="stable")
    order = []
    for r in range(rows):
        chunk = by_row[r * cols : (r + 1) * cols]
        order += list(chunk[np.argsort(centres[chunk, 0], kind="stable")])
    return [np.nonzero(np.isin(lab, ids[k == j]))[0] for j in order]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("set")
    ap.add_argument("ids", nargs="+")
    ap.add_argument("--rows", type=int, default=1)
    args = ap.parse_args()
    p, _uv, _vn = mi.load_glb(MESHY / "sets" / args.set / "model.glb")
    found = hammers(p, pieces(p), len(args.ids), args.rows)
    for hid, faces in zip(args.ids, found):
        if len(faces) < 200:
            raise SystemExit(f"{hid}: only {len(faces)} triangles; is the set really {len(args.ids)} hammers?")
        out = MESHY / hid
        out.mkdir(parents=True, exist_ok=True)
        (out / "part.json").write_text(json.dumps({"source": f"sets/{args.set}/model.glb", "faces": faces.tolist()}))
        c = p[faces].reshape(-1, 3).mean(0)
        print(f"{hid}: {len(faces)} triangles, centre ({c[0]:.2f}, {c[1]:.2f}, {c[2]:.2f})")


if __name__ == "__main__":
    main()
