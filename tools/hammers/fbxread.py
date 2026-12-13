#!/usr/bin/env python3
"""Reads back the binary FBX files tools/courtyard/fbx.py writes: every mesh
as triangle records (fbx.SMOOTH_RECORD: corners, flat normal, corner
colours, UVs and corner normals), by name.

Only what that writer puts in is understood: one Geometry per mesh named
"<name>\\x00\\x01Geometry", triangles only, normals ByPolygonVertex/Direct,
colours and UVs ByPolygonVertex/IndexToDirect. Used to measure and cut the
hammers' meshes (sockets.py) without rebuilding them.
"""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "courtyard"))
import fbx  # noqa: E402

_ARRAY = {b"d": "<f8", b"f": "<f4", b"i": "<i4", b"l": "<i8", b"b": "<u1", b"c": "<u1"}


def _prop(buf: bytes, at: int):
    code = buf[at:at + 1]
    at += 1
    if code in _ARRAY:
        n, enc, size = struct.unpack_from("<III", buf, at)
        at += 12
        raw = buf[at:at + size]
        at += size
        if enc == 1:
            raw = zlib.decompress(raw)
        return np.frombuffer(raw, _ARRAY[code], n), at
    if code in (b"S", b"R"):
        (size,) = struct.unpack_from("<I", buf, at)
        at += 4
        return buf[at:at + size], at + size
    fmt = {b"Y": "<h", b"C": "<?", b"I": "<i", b"F": "<f", b"D": "<d", b"L": "<q"}[code]
    (v,) = struct.unpack_from(fmt, buf, at)
    return v, at + struct.calcsize(fmt)


def _node(buf: bytes, at: int):
    end, nprops, _plen = struct.unpack_from("<III", buf, at)
    if end == 0:
        return None, at + 13
    nlen = buf[at + 12]
    name = buf[at + 13:at + 13 + nlen].decode()
    at += 13 + nlen
    props = []
    for _ in range(nprops):
        v, at = _prop(buf, at)
        props.append(v)
    children = []
    while at < end:
        child, at = _node(buf, at)
        if child is None:
            break
        children.append(child)
    return (name, props, children), end


def _child(node, name):
    for c in node[2]:
        if c[0] == name:
            return c
    return None


def read(path: Path) -> dict[str, np.ndarray]:
    """Every mesh in the file as SMOOTH_RECORD triangles, by name."""
    buf = path.read_bytes()
    at = 27
    top = []
    while at < len(buf) - 13:
        node, at = _node(buf, at)
        if node is None:
            break
        top.append(node)
    objects = next(n for n in top if n[0] == "Objects")
    out: dict[str, np.ndarray] = {}
    for g in objects[2]:
        if g[0] != "Geometry":
            continue
        name = g[1][1].split(b"\x00")[0].decode()
        verts = _child(g, "Vertices")[1][0].reshape(-1, 3)
        poly = _child(g, "PolygonVertexIndex")[1][0].astype(np.int64)
        idx = np.where(poly < 0, ~poly, poly)
        t = len(idx) // 3
        normals = _child(_child(g, "LayerElementNormal"), "Normals")[1][0].reshape(-1, 3)
        col = _child(g, "LayerElementColor")
        colors = _child(col, "Colors")[1][0].reshape(-1, 4)[_child(col, "ColorIndex")[1][0]]
        uvl = _child(g, "LayerElementUV")
        uvs = _child(uvl, "UV")[1][0].reshape(-1, 2)[_child(uvl, "UVIndex")[1][0]]
        rec = np.zeros(t, fbx.SMOOTH_RECORD)
        p = verts[idx].reshape(t, 3, 3)
        rec["p"] = p
        n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
        rec["n"] = n
        rec["c"] = colors[:, :3].reshape(t, 3, 3)
        rec["uv"] = uvs.reshape(t, 3, 2)
        rec["vn"] = normals.reshape(t, 3, 3)
        out[name] = rec
    return out


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        meshes = read(Path(arg))
        for name, rec in list(meshes.items())[:6]:
            p = rec["p"].reshape(-1, 3)
            print(name, len(rec), p.min(0).round(3), p.max(0).round(3))
