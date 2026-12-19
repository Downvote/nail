# Promo art: the game icon and thumbnail

Offline tools that draw the game's icon (1024² and 512²) and thumbnail
(1920×1080) from the game's own meshes and textures. The finished pictures
are in `assets/promo/`. Nothing here is loaded by the game.

| Tool | What it makes |
|------|---------------|
| `meshes.py` | The hammer (modelled after the reference art) on a 2048 atlas, painted from the game's slab tops with the material cubes' edge wear; the game nail and slab meshes |
| `avatar.py` | The blocky smith: face, hair, goggles, shirt, apron, belt and tools, painted from the game's slab tops on a 4096 atlas |
| `backdrop.py` | The courtyard behind the thumbnail, as the highest graphics would draw it (`tools/courtyard/futurelook.cjs`) |
| `shots.py` | Cameras, poses and lights, written as a render job |
| `render.cjs` | Renders each shot's layers with three.js in headless Chromium: beauty passes and a part-id pass |
| `compose.py` | Puts the layers together: background, swing trail, burst and sparks, ink outlines, grading, glow |

## Running it

From the repository root. `WORK` is any scratch folder; `FBAKE` is the
work folder of `tools/courtyard/future.py`, which must have been run first,
because the backdrop reuses its cached sun and sky visibility.

1. three.js 0.170.0 for the renderer (Playwright and Chromium must already be installed):

   ```bash
   mkdir -p "$WORK/three" && (cd "$WORK/three" && npm install three@0.170.0)
   ```

2. The meshes, the avatar and the backdrop:

   ```bash
   python3 tools/promo/meshes.py "$WORK"
   python3 tools/promo/avatar.py "$WORK"
   python3 tools/promo/backdrop.py "$FBAKE" "$WORK/court" "thumb:0,2.6,6:-3.5,4.5,-14:60:1920:1080"
   ```

3. The shots, the layers and the pictures:

   ```bash
   python3 tools/promo/shots.py "$WORK" "$WORK/three/node_modules/three"
   NODE_PATH=$(npm root -g) node tools/promo/render.cjs "$WORK/job.json"
   python3 tools/promo/compose.py "$WORK" assets/promo
   ```

`shots.py` and `compose.py` take shot names after their arguments
(`icon`, `thumb`) to do only those. The meshes take about 15 s, the avatar
about a minute, the renders a few seconds each, and composing about 20 s.

## Store icons for the passes and products

`store_icons.py` draws a 512x512 icon for each game pass and developer
product in `Shared.Config` (PASSES, STARTER_PACKS, RETRY_PRODUCTS) into
`assets/promo/store/`. The passes and packs are the Robux Shop's own models
(`tools/stall/models.py`, drawn by `tools/shop/viewport.cjs`), inked, on
the middle of a game material's slab top (`tools/slabs/cubepaint.py`'s
`slab_top`). The one revive is etched instead: the game's nail (drawn alone
by `render.cjs` with the meshes from step 2 above) and an arrow round it are
cut into a square tile of Methanelake, with the material cubes' edge wear,
a bevelled rim and a few chips; outside the tile it is clear. Nothing in
the game loads these: upload each one by hand on the Creator Dashboard
(Monetization → Passes or Developer Products). Everything that matters
sits inside the middle circle, as Roblox shows pass icons round.

```bash
python3 tools/promo/store_icons.py "$WORK/icons" assets/promo/store --promo "$WORK" --three "$WORK/three/node_modules/three" --font Fredoka.ttf
```

`--font` is any TrueType font for the "2x" on 2x Money; the game's
lettering is Fredoka, and with its variable font the Bold instance is
used. `--reuse` keeps the renders already in the work folder and `--only`
draws just the icons named. It needs Node on the PATH and takes about a
minute.
