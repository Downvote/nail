# tools/courtyard

Builds the courtyard round the bench in 3D, textures it from the stylized
texture sheet, and exports and uploads it to Roblox as a model of
MeshParts plus one texture atlas. The game only loads the uploaded assets
(`src/shared/CourtyardAsset.luau` holds their ids, where each part goes and
the lamps).

## What's in `reference/`

| File | What it is |
| --- | --- |
| `painted.png` | the painted reference the bench camera matches, 1624×484 |
| `clay.png` | the same view as a clay render with white outlines |
| `lines.png` | the white outlines, marked: white where a line is |
| `textures.webp` | the stylized texture sheet every face's texture is cut from |

## The scripts

- `kit.py`: the building kit. Low-poly pieces with chamfered edges (blocks, beams, prisms, slabs, lathed shapes) as triangles with a colour at each corner, grouped into `Part`s (one Part is one MeshPart in the game).
- `arch.py`: the architecture, after the module sheet: flagstones, masonry walls, piers, posts and beams with knee braces, framed walls with windows, tiled roofs, gables, lofts, chimneys, fences.
- `props.py`: the props, after the prop sheet, and the palette (`PAL`) every piece is coloured from.
- `build.py`: composes the courtyard. Its docstring says what stands where.
- `skin.py`: the texture atlas and how faces wear it. `python3 tools/courtyard/skin.py` cuts `atlas.png` (1024×1024, 8×8 cells of 128) from the sheet: single bricks and flagstones cut out along their mortar, single planks along their seams, single roof tiles, the middles of the metal plates and the cloths, and cells grown from the nearest swatch where the sheet has none (plaster, grass, mortar). Each cell is recoloured to its palette colour, and bricks, planks, tiles and flagstones get a few variants. When the courtyard is built, every face takes the cells of the palette colour nearest its own and shows whole cells: one brick, one plank, one tile, with timber grain along its length. A face bigger than its material's tile (`TILE`) is cut into a grid of whole cells. The corners' colours become greys that darken the texture where a corner is shaded.
- `look.py` and `preview.cjs`: pictures for checking it by eye, drawn in headless Chromium (WebGL2) with the atlas, sun shadows and the lamps. This is a guide to how the meshes read, not Roblox's renderer.
- `fbx.py`: a binary FBX writer (numpy and the standard library).
- `export.py`: writes the courtyard as an FBX for Roblox's importer, plus a `.json` beside it describing the meshes and lights.
- `upload.py`: uploads the atlas and the FBX and writes `src/shared/CourtyardAsset.luau`.

They need Python 3 with numpy. `skin.py` and `look.py` also need opencv-python, and `look.py` needs Node with Playwright and Chromium.

## Looking at it

From the repository root:

```bash
python3 tools/courtyard/look.py /tmp/courtyard bench game high
```

Views: `bench` (the reference strip, also written side by side with the reference as `compare.png`), `game` (the bench camera on a 16:9 screen), `menu`, `high`, `left`, `right`, `top`, `back`.

## Uploading it

Rebuild the atlas if the sheet or `skin.py` changed, then write the FBX:

```bash
python3 tools/courtyard/skin.py
```

```bash
python3 tools/courtyard/export.py /tmp/courtyard.fbx
```

`export.py` cuts each part into meshes of at most 19,000 triangles along its longest side (`Smithy1`, `Smithy2`, ...). Every corner has a flat normal, a grey vertex colour and a UV on the atlas. Positions are in studs, Y up and the camera looking down -Z, which is Roblox's own frame, so nothing is converted. Glowing parts (`Lamps`, `Fire`, `Hearth`, `FireCore`) are marked `Glow` with their colour: the game makes them Neon in that colour.

Then upload it with an Open Cloud API key that has the Assets API's read and write access:

```bash
ROBLOX_API_KEY=your-key python3 tools/courtyard/upload.py upload --user-id YOUR_USER_ID /tmp/courtyard.fbx
```

It uploads the atlas as an Image and the FBX as a Model, records both in `uploaded.json` with the files' hashes (the same file is never uploaded twice for the same creator), and writes `src/shared/CourtyardAsset.luau`. Only the experience owner's assets load in game, so upload under the account that owns the game, or with `--group-id` for a group's game. A new image is checked by Roblox's moderation before it shows; until then the game keeps the part-built courtyard. `upload.py write` rewrites the Luau module from `uploaded.json` alone, and `upload.py fetch ASSET_ID out.rbxm` downloads an asset back through the asset delivery API, if the key may use it.

`tests/specs/CourtyardAsset.spec.luau` checks that `src/shared/CourtyardAsset.luau` matches `uploaded.json` and describes parts the game can place.
