# tools/meshes

Turns the courtyard reference render into the polygon mesh that the game
sets round your bench: packed in `lib/CourtyardMesh.luau`, exported as an
FBX and uploaded to Roblox as a model of three MeshParts. The game only
loads the uploaded model (`src/shared/CourtyardAsset.luau` holds its id);
the packed data and the Luau that reads it (`lib/Courtyard.luau`,
`lib/MeshData.luau`) stay here for the tools and the tests.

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
- `pack.py`: triangulates the cells on a pixel grid, colours each corner from the painting (with the outlines and the hammer, nail and plank painted out), and packs everything into the binary layout described in `lib/Courtyard.luau`.
- `build_scene.py`: runs it all.

From the bench camera every cell and line lands on its own reference pixels whatever its depth. Depth only shows as parallax, which is why the game keeps the camera at that eye.

## Running it

It needs Python 3 with numpy, scipy, opencv-python, shapely (2.0 or later) and scikit-image. From the repository root:

```bash
python3 tools/meshes/build_scene.py
```

That writes `lib/CourtyardMesh.luau`. Pass an output path to write it somewhere else, and a folder after it to also get the cell map (`scene_cells.png`).

To look at the result, build the triangles with `lib/Courtyard.luau`, then draw them from the bench camera (`rtris.py`) or any other camera (`view.py`):

```bash
lune run tools/meshes/meshdump.luau tools/meshes/lib/CourtyardMesh /tmp/tris.bin
```

```bash
python3 tools/meshes/rtris.py /tmp/tris.bin /tmp/render.png
```

```bash
python3 tools/meshes/measure.py /tmp/tris.bin /tmp/render_ids.npy
```

`measure.py` reports how much of the marked lines' length is drawn and how many drawn line pixels sit on a marked line. The renderer is a plain software rasteriser with simple shading, not Roblox. Its colours and lighting are only a guide; the line positions are exact.

`tests/specs/Mesh.spec.luau` checks that the packed data decodes, fits in a few meshes under Roblox's limits, and that every triangle faces the bench camera. It also checks that `src/shared/CourtyardAsset.luau` still describes the meshes the data builds, so it fails until a changed courtyard is uploaded again.

## Uploading it

After `meshdump.luau` (above), write the FBX:

```bash
python3 tools/meshes/export_fbx.py /tmp/tris.bin /tmp/courtyard.fbx
```

`export_fbx.py` (numpy only) cuts each group into meshes of at most 19,000 triangles, the same runs `lib/MeshData.luau` makes: `Surfaces1`, `Surfaces19001` and `Lines1`. It writes them as a binary FBX with a colour, a flat normal and a planar UV at every corner. Positions are in studs, Y up and the camera looking down -Z, which is Roblox's own frame, so nothing is converted. Next to the FBX it writes `courtyard.json` with each mesh's triangle count and bounds.

Then upload it with an Open Cloud API key that has the Assets API's read and write access:

```bash
ROBLOX_API_KEY=your-key python3 tools/meshes/upload_model.py upload --user-id YOUR_USER_ID /tmp/courtyard.fbx
```

Roblox imports the FBX into a model with one MeshPart per mesh, keeping the vertex colours. The script waits for the import, records the asset in `uploaded.json` with the file's hash (the same file is never uploaded twice) and writes `src/shared/CourtyardAsset.luau`: the asset id, and each part's name, triangle count and bounds. The game sizes and places each part from those bounds, so whatever scale the importer picks doesn't matter. Only the experience owner's assets load in game, so upload under the account that owns the game, or with `--group-id` for a group's game.

`upload_model.py fetch ASSET_ID out.rbxm` downloads an asset back through the asset delivery API, if the key may use it.
