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
