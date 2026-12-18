# tools/courtyard

Builds the courtyard round the bench in 3D, textures it from the stylized
texture sheet, and exports and uploads it to Roblox as a model of
MeshParts plus one texture atlas, with its light baked into the meshes'
corner colours to match the painted reference. The game only loads the
uploaded assets (`src/shared/CourtyardAsset.luau` holds their ids, where
each part goes and the exposure the light was baked at).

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
- `bake.py`, `bake.cjs` and `fit.py`: the light, baked into the corners' colours (see [Baking the light](#baking-the-light)).
- `future.py` and `futurelook.cjs`: the look of the place's own light at the highest graphics, baked into the corners' colours for lower graphics (see [Baking the highest graphics' look](#baking-the-highest-graphics-look)).
- `export.py`: writes the courtyard as an FBX for Roblox's importer, plus a `.json` beside it describing the meshes and the baked light.
- `upload.py`: uploads the atlas and the FBX and writes `src/shared/CourtyardAsset.luau`.

They need Python 3 with numpy. `skin.py`, `look.py` and `bake.py` also need opencv-python, `bake.py` needs scipy, and `look.py` and `bake.py` need Node with Playwright and Chromium.

## Looking at it

From the repository root:

```bash
python3 tools/courtyard/look.py /tmp/courtyard bench game high
```

Views: `bench` (the reference strip, also written side by side with the reference as `compare.png`), `game` (the bench camera on a 16:9 screen), `menu`, `high`, `left`, `right`, `top`, `back`.

## Baking the light

```bash
python3 tools/courtyard/bake.py /tmp/bake --look
```

Every corner of every solid face is a sample. `bake.cjs` draws the scene in headless Chromium on the CPU and works out, for each sample, how much of the sky it sees in each of 256 directions and which lamps reach it, and, from the bench camera, which triangle and where on it every pixel of `reference/painted.png` shows. `fit.py` then fits a small light model to the reference's pixels, averaged over patches of one material and facing: a blue zenith and a lavender horizon (sky seen), warm light bounced off what blocks the sky, a soft sun, the forge and the lanterns (each with its shadows), an even purple fill, and haze with distance. Each light's colour is read off the reference and fixed; the fit only chooses how strong each is, the sun's direction and softness, and the haze, and then a colour correction per material (bricks, planks, flagstones...) where the atlas and the painting disagree. Last, local corrections pull each corner the camera sees toward the painting, mostly in brightness, shrunk where few pixels show it and spread to its neighbours. The corner colour is that light (with the material's correction and the corner's own shade) divided by `fit.EXPOSURE`, 2: the game draws the courtyard one stop brighter to put it back.

It takes about two and a half minutes; the visibility is kept in the work folder and only redone when the geometry changes. It writes `baked.npy` there and `lighting.json` here (the fitted light, the exposure, and a hash of the geometry it was baked for). With `--look` it also draws the baked courtyard (`baked-bench.png`, `baked-game.png`, `baked-high.png`, `baked-left.png`) and `compare.png`: the reference, the courtyard with plain shading, and baked. It prints how far each is from the reference in sRGB levels, over the pixels it fits (masking out the sky, the hammer, the plank and the nail): plain shading 49, baked about 31 (22 over patches). What is left is mostly the painting's own detail: its outlines, its brushwork and where its shapes and the meshes don't line up.

The pictures are drawn by `preview.cjs`, not Roblox: the textures times the corner colours times the exposure, in the fitted haze.

## Baking the highest graphics' look

```bash
python3 tools/courtyard/future.py /tmp/fbake /tmp/fbake/future.fbx --look
```

At the highest graphics Roblox draws the plain courtyard (`plainAssetId`) under Technology Future, with the sun's shadows, the sky's light and the lamps. Lower graphics draw no shadows, so the courtyard under its roofs comes out lit as if it stood in the open. `future.py` works out, for every corner, the light Future would give it (an estimate: Roblox doesn't publish its renderer) from the ambients in `default.project.json`, the sky it sees, the sun's disc it sees (12 directions across 1 degree) and the forge and lanterns with their shadows. It bakes that light into the corner's colour, divided by an exposure of 2, so very few corners clip; the game puts the exposure back.

A colour per corner draws a shadow's edge only as finely as the corners lie, so faces the sun's edge crosses are split in halves, round after round: first the faces that look biggest from the bench camera, then smaller ones, until 300,000 triangles (`REFINE_*`). Faces the camera doesn't see are left alone. The result is its own mesh (24 meshes, about 10 MB).

It writes the FBX and a `.json` beside it, as `export.py` does, with the exposure, the sun it was baked for and the light on the paving round the bench. The game dims the bench's looks by that light over the exposure. With `--look` it also writes `compare.png`, drawn by `futurelook.cjs`: on the left the courtyard as Future at the highest graphics might draw it (the sun per pixel, highlights, reflections), on the right the bake as lower graphics show it, from the bench camera and from above. `--sun x,y,z` bakes for another sun direction; the game warns in Studio if the place's sun is more than 5 degrees from the one baked for.

## Uploading it

Rebuild the atlas if the sheet or `skin.py` changed, then write the FBX:

```bash
python3 tools/courtyard/skin.py
```

```bash
python3 tools/courtyard/export.py /tmp/courtyard.fbx --baked /tmp/bake/baked.npy
```

`export.py` cuts each part into meshes of at most 19,000 triangles along its longest side (`Smithy1`, `Smithy2`, ...). Every corner has a flat normal, its baked light as its vertex colour and a UV on the atlas. It refuses a `baked.npy` baked for different geometry. Without `--baked` it writes plain grey shading for a quick look, which `upload.py` won't upload. Positions are in studs, Y up and the camera looking down -Z, which is Roblox's own frame, so nothing is converted. Glowing parts (`Lamps`, `Fire`, `Hearth`, `FireCore`) are marked `Glow` with their colour: the game makes them Neon in that colour.

Then upload it with an Open Cloud API key that has the Assets API's read and write access:

```bash
ROBLOX_API_KEY=your-key python3 tools/courtyard/upload.py upload --user-id YOUR_USER_ID /tmp/courtyard.fbx
```

It uploads the atlas as an Image and the FBX as a Model, records both in `uploaded.json` with the files' hashes (the same file is never uploaded twice for the same creator), and writes `src/shared/CourtyardAsset.luau`. Only the experience owner's assets load in game, so upload under the account that owns the game, or with `--group-id` for a group's game. A new image is checked by Roblox's moderation before it shows; until then the game keeps the part-built courtyard. `upload.py upload --future` uploads `future.py`'s FBX as a third model (`future` in the module). `upload.py write` rewrites the Luau module from `uploaded.json` alone, and `upload.py fetch ASSET_ID out.rbxm` downloads an asset back through the asset delivery API, if the key may use it.

`tests/specs/CourtyardAsset.spec.luau` checks that `src/shared/CourtyardAsset.luau` matches `uploaded.json` and describes parts the game can place.

## In the game

The server loads the model and dresses it (`Systems/CourtyardAsset`): the atlas on every solid part, Neon for the fire and lantern glass, no lights and no shadows, since both are baked in. While the courtyard shows round your bench, your client (`Controllers/CourtyardMesh`) makes the scene's own light even, so it adds nothing to the baked light: no sun, no sky light, the ambient white indoors and out, and `ExposureCompensation` raised by `log2(exposure)` (one stop). The bench, the plank, the hammer and you stand in that same even light, and a warm key light over the bench takes over from the bench's fill and rim lights to give them their shape. Raising the exposure also brightens what glows by itself, so the painted backdrop's brightness is divided by the exposure; the Neon lamps, the dust motes and the strike effects are brightened with it. Everything is put back when the courtyard goes. None of this has been checked in Roblox yet; `KEY_*` in `CourtyardMesh` tune the key light.

With `Config.COURTYARD_LIGHT = "future"` the place's own light shows the plain courtyard at the highest graphics. Below it (graphics levels 1 to 6 set by hand, or Automatic on a touch-only device), and with `Config.COURTYARD_LOW_BAKE` on, the client shows the copy with that light baked in (Light `futureBaked`), in the same even light at its exposure, with no lamps of its own since their light is baked in. The bench's looks and stones are dimmed by `BenchScale` to match the paving. It switches when the graphics level changes. If that copy can't be loaded, it shows the live one.
