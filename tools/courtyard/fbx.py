#!/usr/bin/env python3
"""A binary FBX writer for Roblox's importer: meshes of flat-shaded,
vertex-coloured triangles, each its own FBX model (Roblox imports every
model as a MeshPart, named after it).

Every corner keeps its colour (an FBX vertex colour, which Roblox imports
as the mesh's vertex colour and multiplies by MeshPart.Color), its flat
normal and its place on the texture atlas (UV, v up as FBX has it). Positions are in studs, Y up, -Z forward, which is
Roblox's own frame, so no axis is converted; triangles keep their
anticlockwise winding.

export.py builds the courtyard and writes it with this. Only numpy and the
standard library are used.
"""

from __future__ import annotations

import struct
import zlib

import numpy as np

# A triangle: its three corners, its flat normal, each corner's colour and
# each corner's UV.
RECORD = np.dtype([("p", "<f4", (3, 3)), ("n", "<f4", 3), ("c", "<f4", (3, 3)), ("uv", "<f4", (3, 2))])
# the same with a normal at each corner ("vn"), for smooth shading
SMOOTH_RECORD = np.dtype(RECORD.descr + [("vn", "<f4", (3, 3))])
# Roblox imports at most 20,000 triangles per mesh
MAX_TRIANGLES = 19000

VERSION = 7400


# --- binary FBX writer -----------------------------------------------------
# Node records as the FBX SDK writes them for version 7400: 32-bit offsets,
# a 13-byte null record closing every child list, zlib-compressed arrays.

def _i(v: int) -> bytes:
    return b"I" + struct.pack("<i", v)


def _l(v: int) -> bytes:
    return b"L" + struct.pack("<q", v)


def _d(v: float) -> bytes:
    return b"D" + struct.pack("<d", v)


def _c(v: bool) -> bytes:
    return b"C" + (b"\x01" if v else b"\x00")


def _s(v: str | bytes) -> bytes:
    b = v.encode() if isinstance(v, str) else v
    return b"S" + struct.pack("<I", len(b)) + b


def _r(v: bytes) -> bytes:
    return b"R" + struct.pack("<I", len(v)) + v


def _array(code: str, a: np.ndarray) -> bytes:
    dtype = {"d": "<f8", "i": "<i4"}[code]
    raw = np.ascontiguousarray(a, dtype=dtype).tobytes()
    packed = zlib.compress(raw, 9)
    return code.encode() + struct.pack("<III", a.size, 1, len(packed)) + packed


class Node:
    def __init__(self, name: str, *props: bytes):
        self.name = name.encode()
        self.props = list(props)
        self.children: list[Node] = []

    def add(self, name: str, *props: bytes) -> "Node":
        child = Node(name, *props)
        self.children.append(child)
        return child

    def encode(self, offset: int, last: bool) -> bytes:
        props = b"".join(self.props)
        start = offset + 13 + len(self.name) + len(props)
        body = bytearray()
        if self.children:
            for k, child in enumerate(self.children):
                body += child.encode(start + len(body), k == len(self.children) - 1)
            body += NULL_RECORD
        elif not self.props and not last:
            body += NULL_RECORD
        end = start + len(body)
        head = struct.pack("<III", end, len(self.props), len(props))
        return head + bytes([len(self.name)]) + self.name + props + bytes(body)


NULL_RECORD = b"\x00" * 13
HEAD = b"Kaydara FBX Binary\x20\x20\x00\x1a\x00"
# The FBX SDK ties the file id and footer to the creation time; these are
# the values for the fixed time written below (as Blender's exporter does).
CREATION_TIME = "1970-01-01 10:00:00:000"
FILE_ID = b"\x28\xb3\x2a\xeb\xb6\x24\xcc\xc2\xbf\xc8\xb0\x2a\xa9\x2b\xfc\xf1"
FOOT_ID = b"\xfa\xbc\xab\x09\xd0\xc8\xd4\x66\xb1\x76\xfb\x83\x1c\xf7\x26\x7e"
FOOT_MAGIC = b"\xf8\x5a\x8c\x6a\xde\xf5\xd9\x7e\xec\xe9\x0c\xe3\x75\x8f\x29\x0b"


def write_fbx(top: list[Node]) -> bytes:
    out = bytearray(HEAD + struct.pack("<I", VERSION))
    for k, node in enumerate(top):
        out += node.encode(len(out), k == len(top) - 1)
    out += NULL_RECORD
    out += FOOT_ID + b"\x00" * 4
    pad = ((len(out) + 15) & ~15) - len(out)
    out += b"\x00" * (pad or 16)
    out += struct.pack("<I", VERSION) + b"\x00" * 120 + FOOT_MAGIC
    return bytes(out)


def prop(parent: Node, name: str, ptype: str, label: str, flags: str, *values: bytes) -> None:
    parent.add("P", _s(name), _s(ptype), _s(label), _s(flags), *values)


# --- the scene ---------------------------------------------------------------

def geometry(gid: int, name: str, tris: np.ndarray) -> Node:
    t = len(tris)
    corners = tris["p"].astype(np.float64).reshape(-1, 3)
    verts, index = np.unique(corners, axis=0, return_inverse=True)
    index = index.reshape(-1).astype(np.int64)
    polygon = index.copy()
    polygon[2::3] = ~polygon[2::3]  # a negative index closes each polygon

    if "vn" in (tris.dtype.names or ()):
        # smooth: a normal of its own at every corner
        normals = tris["vn"].astype(np.float64).reshape(-1, 3)
    else:
        normals = np.repeat(tris["n"].astype(np.float64), 3, axis=0)

    rgba = np.concatenate([tris["c"].reshape(-1, 3), np.ones((t * 3, 1), np.float32)], axis=1)
    colors, color_index = np.unique(rgba.astype(np.float64), axis=0, return_inverse=True)

    uv = tris["uv"].astype(np.float64).reshape(-1, 2)
    uvs, uv_index = np.unique(np.round(uv, 6), axis=0, return_inverse=True)

    g = Node("Geometry", _l(gid), _s(f"{name}\x00\x01Geometry"), _s("Mesh"))
    g.add("Properties70")
    g.add("GeometryVersion", _i(124))
    g.add("Vertices", _array("d", verts.reshape(-1)))
    g.add("PolygonVertexIndex", _array("i", polygon))

    layer = g.add("LayerElementNormal", _i(0))
    layer.add("Version", _i(101))
    layer.add("Name", _s(""))
    layer.add("MappingInformationType", _s("ByPolygonVertex"))
    layer.add("ReferenceInformationType", _s("Direct"))
    layer.add("Normals", _array("d", normals.reshape(-1)))

    layer = g.add("LayerElementColor", _i(0))
    layer.add("Version", _i(101))
    layer.add("Name", _s("Col"))
    layer.add("MappingInformationType", _s("ByPolygonVertex"))
    layer.add("ReferenceInformationType", _s("IndexToDirect"))
    layer.add("Colors", _array("d", colors.reshape(-1)))
    layer.add("ColorIndex", _array("i", color_index.reshape(-1)))

    layer = g.add("LayerElementUV", _i(0))
    layer.add("Version", _i(101))
    layer.add("Name", _s("UVMap"))
    layer.add("MappingInformationType", _s("ByPolygonVertex"))
    layer.add("ReferenceInformationType", _s("IndexToDirect"))
    layer.add("UV", _array("d", uvs.reshape(-1)))
    layer.add("UVIndex", _array("i", uv_index.reshape(-1)))

    layer = g.add("LayerElementMaterial", _i(0))
    layer.add("Version", _i(101))
    layer.add("Name", _s(""))
    layer.add("MappingInformationType", _s("AllSame"))
    layer.add("ReferenceInformationType", _s("IndexToDirect"))
    layer.add("Materials", _array("i", np.zeros(1)))

    layer = g.add("Layer", _i(0))
    layer.add("Version", _i(100))
    for kind in ("LayerElementNormal", "LayerElementColor", "LayerElementUV", "LayerElementMaterial"):
        element = layer.add("LayerElement")
        element.add("Type", _s(kind))
        element.add("TypedIndex", _i(0))
    return g


def model(mid: int, name: str) -> Node:
    m = Node("Model", _l(mid), _s(f"{name}\x00\x01Model"), _s("Mesh"))
    m.add("Version", _i(232))
    p = m.add("Properties70")
    prop(p, "Lcl Translation", "Lcl Translation", "", "A", _d(0), _d(0), _d(0))
    prop(p, "Lcl Rotation", "Lcl Rotation", "", "A", _d(0), _d(0), _d(0))
    prop(p, "Lcl Scaling", "Lcl Scaling", "", "A", _d(1), _d(1), _d(1))
    prop(p, "DefaultAttributeIndex", "int", "Integer", "", _i(0))
    prop(p, "InheritType", "enum", "", "", _i(1))
    m.add("MultiLayer", _i(0))
    m.add("MultiTake", _i(0))
    m.add("Shading", _c(True))
    m.add("Culling", _s("CullingOff"))
    return m


def material(matid: int, name: str) -> Node:
    m = Node("Material", _l(matid), _s(f"{name}\x00\x01Material"), _s(""))
    m.add("Version", _i(102))
    m.add("ShadingModel", _s("lambert"))
    m.add("MultiLayer", _i(0))
    p = m.add("Properties70")
    prop(p, "DiffuseColor", "Color", "", "A", _d(1), _d(1), _d(1))
    prop(p, "DiffuseFactor", "Number", "", "A", _d(1))
    return m


def scene(meshes: list[tuple[str, np.ndarray]]) -> list[Node]:
    creator = "nail tools/courtyard/fbx.py"
    header = Node("FBXHeaderExtension")
    header.add("FBXHeaderVersion", _i(1003))
    header.add("FBXVersion", _i(VERSION))
    header.add("EncryptionType", _i(0))
    stamp = header.add("CreationTimeStamp")
    for key, value in (("Version", 1000), ("Year", 1970), ("Month", 1), ("Day", 1),
                       ("Hour", 10), ("Minute", 0), ("Second", 0), ("Millisecond", 0)):
        stamp.add(key, _i(value))
    header.add("Creator", _s(creator))

    settings = Node("GlobalSettings")
    settings.add("Version", _i(1000))
    p = settings.add("Properties70")
    for key, value in (("UpAxis", 1), ("UpAxisSign", 1), ("FrontAxis", 2), ("FrontAxisSign", 1),
                       ("CoordAxis", 0), ("CoordAxisSign", 1), ("OriginalUpAxis", 1),
                       ("OriginalUpAxisSign", 1)):
        prop(p, key, "int", "Integer", "", _i(value))
    # one unit is one stud
    prop(p, "UnitScaleFactor", "double", "Number", "", _d(1.0))
    prop(p, "OriginalUnitScaleFactor", "double", "Number", "", _d(1.0))
    prop(p, "AmbientColor", "ColorRGB", "Color", "", _d(0), _d(0), _d(0))
    prop(p, "DefaultCamera", "KString", "", "", _s("Producer Perspective"))
    prop(p, "TimeMode", "enum", "", "", _i(11))
    prop(p, "TimeSpanStart", "KTime", "Time", "", _l(0))
    prop(p, "TimeSpanStop", "KTime", "Time", "", _l(46186158000))
    prop(p, "CustomFrameRate", "double", "Number", "", _d(24.0))

    documents = Node("Documents")
    documents.add("Count", _i(1))
    doc = documents.add("Document", _l(1000), _s(""), _s("Scene"))
    p = doc.add("Properties70")
    prop(p, "SourceObject", "object", "", "")
    prop(p, "ActiveAnimStackName", "KString", "", "", _s(""))
    doc.add("RootNode", _l(0))

    n = len(meshes)
    definitions = Node("Definitions")
    definitions.add("Version", _i(100))
    definitions.add("Count", _i(1 + 3 * n))
    for kind, count in (("GlobalSettings", 1), ("Model", n), ("Geometry", n), ("Material", n)):
        definitions.add("ObjectType", _s(kind)).add("Count", _i(count))

    objects = Node("Objects")
    connections = Node("Connections")
    for k, (name, tris) in enumerate(meshes):
        mid, gid, matid = 2000 + k, 3000 + k, 4000 + k
        objects.children.append(geometry(gid, name, tris))
        objects.children.append(model(mid, name))
        objects.children.append(material(matid, name))
        connections.add("C", _s("OO"), _l(mid), _l(0))
        connections.add("C", _s("OO"), _l(gid), _l(mid))
        connections.add("C", _s("OO"), _l(matid), _l(mid))

    takes = Node("Takes")
    takes.add("Current", _s(""))

    return [header, Node("FileId", _r(FILE_ID)), Node("CreationTime", _s(CREATION_TIME)),
            Node("Creator", _s(creator)), settings, documents, Node("References"),
            definitions, objects, connections, takes]
