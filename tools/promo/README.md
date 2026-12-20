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
| `framed.py`, `framed_compose.py` | The thumbnail framed as the top games frame theirs (`assets/promo/thumbnail_framed.png`; see below) |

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

## Gameplay trailer

`trailer/` renders a ≤30 s gameplay video (1920×1080, 30 fps, H.264, no
sound) for the experience's video thumbnail, offline, from the game's own
meshes, maps, constants and client UI code. It is not a capture from
Roblox: the bench is drawn as the highest graphics draw it (Technology
Future with the place's Lighting), and every moving piece follows the
client's rules and numbers.

| Tool | What it does |
|------|--------------|
| `stage.py` | The bench camera (RunController's; `EYE` and `LOOK` can be set for another camera) and the place's light under Future |
| `court.py` | The courtyard behind the bench, drawn by `tools/courtyard/futurelook.cjs`, with and without the sun |
| `scene.py` | The bench in motion: stone, tray, block, nail (leaning as a bent nail leans, or snapped to a stub with its head and a shank piece flying) and the basic hammer in a build's parts, lit and shadowed |
| `play.py` | The takes, stepped at 600 Hz by StationRenderer's swing, depth, split and landing rules: each strike judged by the game's windows for its hammer and material (Perfect, Good or Off), bending the nail by Run.strikeNail's rule, and three off-centre hits snapping it |
| `fx.py` | The impact effects as StationRenderer plays them for each quality: sparks, dust, spurt, star, twinkles, flash, burst chips, landing dust; a snap's flash only |
| `shoot.py` | The bench frames: a take posed and rendered, with the game's smear copies and Lighting's bloom and colour correction |
| `cut.py` | The cut: which shot plays when, and which take moment each frame shows (slow-motion stretches) |
| `edit.py` | The edit: the HUD over the bench frames (with the judgement word of each hit, Combo Up's chevrons and SNAPPED!), the forge's menu clip, captions, transitions, piped to ffmpeg |

Running it, from the repository root (`FBAKE` is `tools/courtyard/future.py`'s
work folder, `VID` any scratch folder):

```bash
python3 tools/promo/trailer/court.py "$FBAKE" "$VID/court/court.npz"
python3 tools/promo/trailer/cut.py "$VID/frames"
python3 tools/promo/trailer/shoot.py "$VID/court/court.npz" "$VID/frames/plan.json" 0 3
python3 tools/promo/trailer/edit.py "$VID" "$FONTS" trailer.mp4
```

`shoot.py` takes a worker number and a worker count, so three can run side
by side (`0 3`, `1 3`, `2 3`); each frame takes about 17 s alone, and
frames already in the folder are skipped. `FONTS` holds
`FredokaOne-Regular.ttf`, the game's display face (Fredoka One, SIL Open
Font License; the `@fontsource/fredoka-one` npm package has it as WOFF,
which needs turning into a TrueType file first).

The HUD and menu layers `edit.py` reads (`$VID/ui/hud_c<N>_{black,white}.png`,
`hudA_*` and `hudB_*` (the HUD with each take's hammer equipped), the
judgement words `judge_*` (Perfect!), `judge_good_*`, `judge_off1_*` and
`judge_off2_*` ("Off center 1/3" and "2/3"), `snap_*` (SNAPPED! and its
line), `$VID/hud/<material>_*` and the menu frames in `$VID/seq/`) come
from the offline UI harness used for the menu previews (the client code run
under Lune, drawn by a headless-browser renderer, each layer once on black
and once on white for its alpha). That harness is scratch tooling and is
not in the repository; without it, only the bench frames can be remade.

## First-person thumbnail

`pov.py` draws `assets/promo/thumbnail_pov.png` (1920×1080): the moment
of a blow seen through the player's eyes. The smith's teal sleeve, rolled
cuff and yellow fist (`avatar.py`'s sizes and materials) reach in from the
lower right, gripping the diamond hammer (diamond head, sapphire handle,
diamond socket) at the end of its handle. Its face lands on the nail in an
amethyst slab on the bench, with the game's Perfect impact effects. It
reuses the trailer's pieces: the courtyard (`court.py`), the bench and the
hammer under the place's light (`scene.py`), the effects (`fx.py`), and
bloom and colour correction (`shoot.post`). Only the camera is new. It
sits behind and to the left of the fist, at a 52° field of view, and the
picture is turned 9° clockwise.

```bash
python3 -I tools/promo/pov.py assets/promo/thumbnail_pov.png "$WORK/pov" "$FBAKE"
```

The courtyard for the camera is drawn once into `$WORK/pov` and kept.
Add `small` after the folders for a 640×360 test, which takes about a
minute and a half. The full picture takes a few minutes. The pose, the
camera, the moment and the materials are constants at the top of the
file.

Add `nohand` to leave the sleeve and fist out: the same blow from the
same eye with the hammer alone, its end knob in view. That draws
`assets/promo/thumbnail_pov_nohand.png`:

```bash
python3 -I tools/promo/pov.py assets/promo/thumbnail_pov_nohand.png "$WORK/pov" "$FBAKE" nohand
```

### The path-traced version

`pov_pro.py` renders the hammer-only blow again as a finished, path-traced
picture, `assets/promo/thumbnail_pov_pro.png`. It hands the same scene
(courtyard, bench, tray, amethyst slab, nail, debris and the diamond
hammer, with their maps) to Blender's Cycles through `pov_cycles.py`, so
light bounces, shadows are soft, the forge and lanterns light the stone
the way Roblox's lights do (their falloff, not the square law), and the
lens focuses on the nail. For this picture only it adds rounded edges in
the shading, relief from the normal maps and the courtyard atlas, a clear
coat on the amethyst and the hammer, amethyst chips in the air and on
the slab.

A second, quick Cycles pass renders the courtyard's haze on its own, lit
by each group of lights (sun, key, forge, lanterns), with every surface
black so it only hides and shades. `pov_post.py` then finishes the
picture:

- the haze, thickest on the ground and thinning with height: it dims the
  far courtyard and adds the light it scatters (a warm glow round the
  forge and lanterns with the posts' shadows through it), the sky kept
  nearly clear, and the game's own Atmosphere over it;
- embers from the forge as out-of-focus discs, hidden behind nearer
  things;
- the game's far blur, impact effects, bloom and tone curve, and pov.py's
  turn;
- clarity and sharpening where the picture is in focus, light on the
  blow, cool shadows and warm highlights, vibrance, halation round the
  brightest highlights, a touch of lens fringing at the corners, a
  vignette and a fine grain. No streak or star filters.

It needs a Python with Blender's module and OpenEXR (Blender 5.3 was
used):

```bash
python3 -m venv "$WORK/bpy" && "$WORK/bpy/bin/pip" install bpy OpenEXR
```

```bash
python3 -I tools/promo/pov_pro.py assets/promo/thumbnail_pov_pro.png "$WORK/pov" "$FBAKE" "$WORK/bpy/bin/python"
```

Add `small` for a 640×360 test (about three minutes). The full picture
takes about 45 minutes on four cores, the haze pass about 6 of them.
Samples, bevel radii, coats, chip counts and the aperture are constants
at the top of `pov_pro.py`; exposure, the haze's density and each light's
share of it, the embers and every step of the photographic pass are at
the top of `pov_post.py`. To try other settings without rendering again
(about ten seconds), re-finish the kept render:

```bash
python3 -I tools/promo/pov_post.py assets/promo/thumbnail_pov_pro.png "$WORK/pov" "$FBAKE"
```

## Framed thumbnail

`framed.py` draws `assets/promo/thumbnail_framed.png` (1920×1080) in the
framing the most-played games use. Its layout is Steal a Brainrot's
thumbnail's, measured as fractions of the frame and kept, filled with the
game's own things:

| Where (x, y as fractions of the frame) | What |
|---|---|
| 0.14–0.86, 0.02–0.19 | The odds, "1 in 2,712,000,000", in white Fredoka (bold, width 78) with a dark outline and a drop shadow |
| 0.03–0.40, 0.14–0.97 | The hero: a Crown Jewel slab (Omnipotent) hovering upright in a white glow with a rainbow rim, its name in white and OMNIPOTENT in a rainbow over its top |
| 0.46–0.69, up to 0.70 | The bench's slab (Wishfall Sapphire) on the floor with the nail standing in it |
| 0.69–0.94, 0.17–0.97 | The smith, full length, turned three-quarters toward the hero, holding the hammer up over the bench slab |

Each box is solved for, not placed by eye: the camera's pitch and the
avatar's spot so the avatar's body fills its box; the hero's size and spot
so it fills its box; the bench slab's spot so its bottom sits where the
reference's middle figure stands. The courtyard behind is drawn from the
same camera, then graded to bright day under a clear sky, with the
objects' shadows on its floor (render.cjs's shadow-catching floor).

```bash
python3 tools/promo/framed.py avatar "$WORK/framed"
python3 tools/promo/framed.py job "$WORK/framed" "$WORK/three/node_modules/three"
python3 tools/promo/backdrop.py "$FBAKE" "$WORK/framed/court" "framed:<the camera job printed>"
NODE_PATH=$(npm root -g) node tools/promo/render.cjs "$WORK/framed/framed.json"
python3 tools/promo/framed.py compose "$WORK/framed" "$FONTS" assets/promo
```

`$WORK/framed` needs `meshes.json` and the Hammer maps from step 2 above
(copy or link them in). `FONTS` holds `Fredoka.ttf` (the variable font) and
`FredokaOne-Regular.ttf`. The pose, the hero and bench materials, the boxes
and the field of view are constants at the top of `framed.py`; the grade,
the glow and the lettering are in `framed_compose.py`. The avatar takes
about a minute; everything else a few seconds. It also writes a 768×432
copy (`thumbnail_framed_768.png`), the size Roblox shows thumbnails at, to
check the lettering reads.

