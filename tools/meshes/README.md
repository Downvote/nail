# tools/meshes

Turns the courtyard reference render into `src/shared/CourtyardMesh.luau`,
the polygon mesh that `Client.Controllers.CourtyardMesh` builds round your
bench.

## What's in `reference/`

| File | What it is |
| --- | --- |
| `painted.png` | the painted reference, 1624×484 |
| `clay.png` | the same view as a clay render with white outlines |
| `lines.png` | the white outlines, marked: white where a line is |
| `sky.png` | where the reference shows open sky (left open in the mesh) |
| `segments.json` | straight segments found along the marked lines, for the floor joints that run off the bottom edge |

## How it works

- `cam.py`: the reference's camera. It's level, with a 1009 px focal length, the nail 812 px in, and the eye 12.1 studs in front of the nail and 2.27 above it.
- `scene.py`: every surface of the reference as a *facet*: a rough outline in reference pixels, plus the plane it lies on. Floor and tops are level, sides run back in depth, and fronts are cards facing the camera at the depth of their floor contact. It also holds the invented parts beyond the strip: upper storeys, the chimney, and the hall behind the hammer.
- `cells.py`: the marked lines cut the picture into cells. Each cell snaps to the facet that covers most of it.
- `lines3d.py`: thins and traces the marked lines into polylines. Each becomes a strip of mesh as wide as the line, lying just in front of the surface under it. Strips are split at sharp turns, and stretches that would fold over are left out, so every triangle faces the camera.
- `pack.py`: triangulates the cells on a pixel grid, colours each corner from the painting (with the outlines and the hammer, nail and plank painted out), and packs everything into the binary layout described in `src/shared/Mesh/Courtyard.luau`.
- `build_scene.py`: runs it all.

From the bench camera every cell and line lands on its own reference pixels whatever its depth. Depth only shows as parallax, which is why the game keeps the camera at that eye.

## Running it

It needs Python 3 with numpy, scipy, opencv-python, shapely (2.0 or later) and scikit-image. From the repository root:

```bash
python3 tools/meshes/build_scene.py
```

That writes `src/shared/CourtyardMesh.luau`. Pass an output path to write it somewhere else, and a folder after it to also get the cell map (`scene_cells.png`).

To look at the result, build the triangles with the game's own Luau code, then draw them from the bench camera (`rtris.py`) or any other camera (`view.py`):

```bash
lune run tools/meshes/meshdump.luau src/shared/CourtyardMesh /tmp/tris.bin
```

```bash
python3 tools/meshes/rtris.py /tmp/tris.bin /tmp/render.png
```

```bash
python3 tools/meshes/measure.py /tmp/tris.bin /tmp/render_ids.npy
```

`measure.py` reports how much of the marked lines' length is drawn and how many drawn line pixels sit on a marked line. The renderer is a plain software rasteriser with simple shading, not Roblox. Its colours and lighting are only a guide; the line positions are exact.

`tests/specs/Mesh.spec.luau` checks that the packed data decodes, fits a client's EditableMesh limits, and that every triangle faces the bench camera.
