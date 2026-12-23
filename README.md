# Nail It!

A Roblox timing game. A hammer sways left and right over a nail. Click or tap **TAP TO STRIKE**, or press Space, to strike.

- Hit the nail head dead center for a **Perfect**: it drives the nail down and straightens it a little.
- Hit off center and the nail bends toward the side you struck. The further off you are, the more it bends. Hitting the opposite side bends it back.
- Bend it too far and it **snaps**. The run is over.
- An off-center hit bends the nail just as much on the last strikes as on the first: how deep the nail is doesn't change how forgiving it is.
- The **combo** (top right: the count of hits in a row, over a thin bar) stacks up with every hit that touches the nail, even a glancing one (clean hits fill the bar faster). Only missing the nail completely breaks it and empties the bar. It also drains if you stop striking. A fuller bar means stronger strikes.
- Every hit in a row makes the hammer sway faster, up to one and a half times its normal speed (reached at a 5-hit streak). It drops back to normal after a miss or when the bar runs dry.
- A full combo bar stays full for as long as you keep hitting the nail, and every strike lands at full power.
- There's no cooldown: strike as often as you like. Every hit counts, good or bad.
- Every run starts on the first material. Drive a nail all the way in and the plank bursts in two: its halves fly apart and tumble off the bench under real physics (each on an unseen collision box with its pieces welded on, at a little over half the world's gravity so they arc rather than drop), fading out after about a second and a half. The next plank and nail then fall in from six studs up, speeding up all the way down, land with a thump and two small bounces, and dust puffs out from under every edge. Until the finished plank bursts, your client hides the server's plank (which the server repaints in the next material the moment the nail is done) and shows its own copy of the finished one, so the old plank never shows the new material. The next nail is in a harder material: Balsa, Pine, Oak, Brick, Concrete, Granite, Steel, Titanium, Obsidian, Adamantite, then endless Adamantite +1, +2, ... Harder materials have smaller Perfect and Good windows and bend more from each mistake, and endless levels keep tightening both.
- **Breaking through**: if three Perfect hits at the strength of a nail's first strike would drive it, that first strike drives it all the way in, as long as it touches the nail (a miss doesn't count). The same blow then goes on through the next material, and the one after, for as long as three Perfect hits would drive each of them too, and stops at the first material that would take more. Every nail it goes through pays its coins and all its milestone chests. The strike's strength includes the combo bar, so a strong combo carried into a new nail breaks through more.
- Each material has depth **milestones** that drop chests. Deeper milestones and harder materials give better chests (Wooden, Iron, Gold, Diamond, Cosmic).
- When the run ends, every chest it found opens by itself and the run summary lists the hammers that came out, best first. If your hammer rack is full, the rest stay in your chest inventory until you make room.
- You earn coins for every millimetre driven, more in harder materials. Coins buy chests (Hammers tab, Chests).
- Chests roll random **hammers** (Common to Mythic). Better chests roll better hammers and are more likely to add **mutations**: Heavy (power), Giant (size), Swift (swing speed), Charged (combo), Steady (stability), Golden (coins), plus rare Titanic, Overclocked and Prismatic.
- **Selling** turns hammers into coins (each rarity has a price, and each mutation adds half of it). Sell one hammer from its details card, or every hammer of a rarity at once; bulk selling never takes your equipped hammer or a mutated one. **Auto-sell duplicates** (on to start with) sells a new hammer as its chest opens if it has no mutations and you already own one of its kind; the chest opening and the run summary say what it sold for. Mutated hammers are always kept. Selling never shrinks your collection: every kind you have ever found still counts.

Hammer stats:

| Stat | Effect |
| --- | --- |
| Power | How far each strike drives the nail |
| Size | Wider Perfect and Good windows (a bigger hammer face) |
| Swing speed | Keeps the combo going: the bar holds longer before draining, and drains slower |
| Combo | Multiplies the strength bonus from the combo bar |
| Stability | Resists bending on off-center hits |
| Coins | Multiplies coins earned |

## Screens

The look follows the cozy-forge mockup: translucent mauve-brown panels, amber buttons with a bright rim, cream text and rarity colours taken from the mockup, over a sunlit, softly blurred smithy courtyard. The selected card or tab gets a gold edge with a soft orange glow. Text is set in Roboto Condensed, like the mockup. The combo count, hit judgements, pop-ups and banners use a rounded display face (Fredoka One) with a gradient fill, a dark outline and a drop shadow. A tab bar along the bottom switches between four screens. Icons are vector line art drawn in code with Path2D and plain frames (`Icons.luau`, no uploaded images), next to 3D previews of the hammers and material blocks.

- **Work** is the bench itself, framed like the mockup's strike screen: a low camera looks across a stack of planks lying on the flagstones into the smithy courtyard, the short nail stands in the middle of the screen and the hammer comes in from the top right, its handle running off to the right toward you. The hammer stays upright over the nail between strikes; it doesn't lean in. The combo count sits slanted at the top right. **TAP TO STRIKE**, centred along the bottom, starts a run and then strikes; with every strike it swells, shakes and wobbles side to side for half a second. During a run a round pause button sits at the top right (Resume or End run). Each strike's judgement (Perfect!, Good!, Off center or Miss, filled with its colour in the combo's display type) bounces in at the top centre: it springs up from small, past full size and back, dropping in from above and rocking as it settles. It stays there until the next strike. At the top left, a chest icon with a number counts the chests the run has found so far, with no panel behind it; it pops when a chest drops, and the chests open when the run ends. There is no timing indicator: you read the swing off the hammer.
- **Hammers** is the collection: every hammer you own (sorted by power, rarity or newest), then a dark "???" card for each kind you have never found. The count at the top is how many of the 12 kinds you have ever found, including kinds you have since sold. The details card on the right shows the selected hammer turning in a glow of its rarity colour (soft rays and a halo drawn with radial gradients), with its description and attributes, **EQUIP HAMMER** and Sell (Rare and up, or mutated, asks twice). **🎁 Chests** swaps the grid for the chest shop, where you buy and open chests. **Sell** swaps it for Sell Hammers: the auto-sell duplicates switch, then a row per rarity with how many hammers selling it would take and what they bring, and a SELL button (Rare and up asks twice).
- **Train** is where you build power (below). **START TRAINING** sends you to the bench, where your equipped hammer works a practice nail on its own while your power climbs. **Stop** brings you back.
- **Profile** shows your avatar and your records.

Leaving the Work tab, the run summary and chest openings blur the courtyard behind the panels.

### Training

While you train, your equipped hammer strikes a practice nail on your bench by itself, about once a second, and every blow adds **power** (a little number floats up off the nail).
- **What power does.** It makes every strike in a run drive deeper. Strike power is multiplied by 1 + 0.05 × √power: 100 power is 1.5x, 400 is 2x, 1,600 is 3x and 10,000 is 6x. The power you have when a run starts counts for that whole run.
- **Better hammers train faster.** A blow earns the hammer's power stat squared, so the starter earns 1 a blow, a power-2.4 hammer about 5.8 and the strongest about 27 (more with Heavy and other power mutations).
- **The practice nail.** It goes in a sixth of the way per blow. Once it's flush it pops out and a fresh one goes in.
- **Who runs it.** The server keeps the training clock and adds the power. The client only asks to start or stop.
- **Where to see it.** The Train tab shows your power, what it multiplies your strikes by, the next step, and how much your equipped hammer earns a blow and a minute. The Profile tab shows trained power too.
- **Old upgrades.** Workshop upgrades are gone. Profiles that had bought some get back every coin they spent.


## Looks

The hammers are built from parts in the style of the hammer reference sheet (`src/client/HammerModel.luau`), one design per template, chunky and bevelled, with a look for each rarity. On the benches every hammer is drawn 30% darker than in the menus (its glowing parts and colour-cycling bands aside), since in the sunlit yard, under the scene's grade, their pale metals and woods washed out against the light courtyard behind them:

| Rarity | Look | Hammers |
| --- | --- | --- |
| Common | Wooden: a barrel head with end-grain rings, iron hoops, a wooden handle with a dark band | Rusty Hammer (round barrel), Claw Hammer (iron cap and claw) |
| Uncommon | Iron: a faceted grey head with dark rim plates and diamond studs, a leather-wrapped handle, a grey pommel | Rubber Mallet, Ball-Peen Hammer (ball peen at the back) |
| Rare | Golden: a bright gold faceted head with raised diamond studs, gold bands and pommel | Sledgehammer, Framing Hammer (gold rip claw) |
| Epic | Crystal: a glowing translucent blue head, a purple cross-wrapped handle, a blue crystal pommel | Thunder Maul (sparks), Featherstrike (glass plumes, frost) |
| Legendary | Infernal: a charred black head with spikes and glowing lava cracks, orange veins down the handle | Titan's Gavel (embers), Clockwork Hammer (turning gears) |
| Mythic | Not on the sheet, drawn in the same style | Starforged Hammer (pale gold and crystal with stars and two orbiting moons), Void Breaker (black-violet crystal with a glowing eye and shards) |

Each hammer has 51 to 81 parts, and the menu previews leave out the finest detail. Only built-in materials, Neon glow and built-in particles are used, so nothing is uploaded.

The game used to draw the hammers with models from the Roblox Creator Store. That code is still there but switched off: `HammerAssets.ENABLED = false` in `src/shared/HammerAssets.luau`. With the switch off, the server loads no models and every client draws the built-in designs. Set it to `true` to go back to the Creator Store models (`src/server/Systems/HammerLibrary.luau` loads them, works out where the head, face and grip are, and publishes them to `ReplicatedStorage.HammerModels`; loading models you don't own needs *Game Settings → Security → Allow Loading Third Party Assets* in a published place). The model list stays in `HammerAssets.luau`.

Rarer templates keep their auras' glow lights. Their particles (the Thunder Maul's sparks, the Featherstrike's frost, the Titan's Gavel's golden motes, the Starforged Hammer's starlight and the Void Breaker's violet wisps) are switched off, like every material's own particle effects (`Shared.MaterialFx.ON`).

Mutations show on the model too. Heavy adds iron collars, Giant makes the hammer bigger, Swift adds stripes and a swing trail, Charged adds copper coils and sparks, and Steady adds a stitched leather grip. Golden turns the metal gold, Titanic adds glowing cracks and embers, Overclocked makes the face glow red hot, and Prismatic adds a rainbow band. The same models appear in the menus as 3D previews, and the larger ones turn slowly.

Lighting and materials:

- The place uses `Future` lighting, set in `default.project.json`: an early-afternoon sun high on the left and a little behind the bench (ClockTime 14, latitude 18) that lights the tops of the planks and leaves their fronts in softer light, lilac outdoor ambient so shadows lean cool, a light lilac atmosphere haze, a soft bloom that only catches the lanterns, a punchy colour grade (contrast 0.35, saturation 0.4, a faint warm tint) and a depth of field focused on the nail. The depth of field keeps the planks and hammer sharp and softens the courtyard behind them. Roblox turns depth of field off at graphics quality 7 and below, so the blur only shows at 8 or higher (in Studio the editor's own quality setting has to be high too). At any quality, a thin veil of haze between the bench and the back of the courtyard softens the background a little.
- The bench stands in a smithy courtyard rebuilt from the scene reference, with each piece shaped and placed by the mesh edges outlined in white on the reference and checked from the same camera. Each bench is a short plank of the current material on a thick slab laid on a thicker one, straight on mauve flagstones, with an offcut beside the bottom one. On the left is an open-fronted, two-storey timber smithy on stone plinths: girders with knee braces carry joists and a boarded loft, and upper posts carry a plate above it. It has a stone forge with a fire in its round-arched mouth, a hood and a tall chimney stack set to one side, an anvil on a block of staves, a hammer rack, a crate, a shelf of jars under a barred back window, a red banner with a white anvil hanging from a girder, a lantern on an iron bracket on the front post and one hanging on a chain under the loft. On the right is a matching timber hall on stone piers behind a low stone wall, with a big crate, a barrel, stacks of stone blocks and two bracket lanterns. Straight ahead is a timber gate: two inner posts with a lintel and knee braces, two tall capped outer posts on stone piers joined by a top beam, a lantern, and crates and stone blocks in front of a low wall. Past it are a low stone parapet and a field, and beyond those a backdrop: an invisible sheet 78 studs behind the bench carrying a picture (a SurfaceGui) of blue sky, clouds, far hills and a line of small round trees, each short enough to stand whole under the gate's lintel. Every bench has its own sheet, wide enough to fill its camera's view, so neighbouring sheets overlap in the same plane; shown together they flickered against each other. The server builds every picture switched off, and your client turns on only the one behind your own bench. The picture is built from free CC0 stock art (see `assets/textures/CREDITS.md`). Stonework is laid in chunky blocks of a few mauve greys with darker joints. Benches are 64 studs apart and every bay keeps within its own 64, so neighbouring bays never meet. No two parts cut into each other or share a face, except the nail block's inset grooves, which cross as before. Faint dust motes drift through the sunlight and round the lamps, built on your client around your own bench only. The player stands behind the camera, so the hammer seems to be in their own hand.
- Around your own bench, the courtyard you see is built whole in 3D (`tools/courtyard`, shown by `Controllers/CourtyardMesh`), composed to match the reference render from the bench camera. It is a corridor running away from the camera to the gate: on the left an open-fronted timber smithy and on the right a matching hall, each a long two-storey building with posts on stone piers, girders and knee braces, a boarded loft, an open upper frame, a stone back wall, framed and plastered upper walls with windows, and a tiled gable roof. They run past the camera on both sides, so the beams overhead converge on the gate the way the reference's do. The smithy's forge is a domed stone oven with a double ring of voussoirs round a glowing vault, tall flames on a bed of coals, and a stack rising through the roof. The yard, the gate, the crates and stacks, the props, the lanterns, the path and the grass beyond the gate, and a low front wall with an entrance behind the camera are all built too, including what the camera never sees. Every face wears a cell of one texture atlas cut from the stylized texture sheet (`tools/courtyard/reference/textures.webp`): single bricks and flagstones cut along their mortar, single planks along their seams, single roof tiles, and the metal plates and cloths, each recoloured to the scene's palette, with a few variants of each. Each face shows whole cells (one brick, one plank, one tile), with timber grain along its length; bigger faces are cut into a grid of them, so grass comes in turves and a long beam in lengths of plank. Its light is baked into the meshes' corner colours, fitted to the painted reference as the bench camera sees it: blue sky from above, lavender from the horizon, warm light bounced off the timber and paving, the forge's glow and the lanterns, each with its shadows, and a purple fill, with a colour correction per material and local touches where the camera sees the painting (`tools/courtyard/bake.py`). It is about 217,000 triangles in 20 MeshParts, uploaded to Roblox as one model with the atlas as one image (`Shared.CourtyardAsset` holds both ids, where each part goes and the exposure the light was baked at). The server loads that model once (`Systems/CourtyardAsset`), puts each part back exactly as it was exported, whatever turn and scale Roblox's importer gave it (`Util/ImportFit`), puts the atlas on every solid part and makes the fire and lantern glass Neon; it adds no lights and casts no shadows, since both are baked in. When you take a bench, your client waits until the meshes and the atlas have loaded, sets a copy round your bench, then hides that bay's part-built courtyard and puts out its lamps on your screen only. While the courtyard shows, your client makes the scene's light even so it adds nothing to the baked light (no sun, no sky light, a white ambient indoors and out, the exposure one stop up), lights the bench with a warm key light in place of its fill and rim lights, and dims the painted backdrop by as much as the exposure brightens it; it puts the lighting back if the courtyard goes. Other players, and collisions, still use the part-built version. Roblox only lets an experience load the model if its owner owns it (see [Open it in Roblox Studio](#open-it-in-roblox-studio)). If it can't be loaded, or its meshes or atlas don't (an image still in moderation doesn't), your client keeps the part-built courtyard and logs why.
- The Work camera is the reference render's camera: level, 12.1 studs in front of the nail and 2.27 above it. The render's focal length is 1009 of its 1624 pixels across. Its field of view keeps the screen as wide as the render (78°), so a 16:9 screen sees the same width plus more of the halls' upper frames above and the paving below. The view is held between 27° and 49° high, so a narrower screen (4:3, or a phone held upright) zooms out to at most 49° and loses a little of the sides instead of shrinking the bench. Between strikes the hammer rests like the render's, low over the nail with its handle running off to the right.
- The nail follows the reference sheet: a faceted octagonal head with a bevelled rim, and a square shank, turned corner-on to the camera, that tapers to a pyramid point. It's drawn shorter than the length the strike logic uses, and leans further to make up for it, so its head is always exactly where the logic puts it. It is mid-grey steel, a shade darker than the light courtyard behind it, so it stands out.
- On your own bench, a heap of debris from the material the nail is going into rings its base from the first blow: about 37 lumps in three rings, piled highest against the shank (about 0.2 studs) and lower out to about half a stud. Wood breaks into chunky splinters, metal into flattened shavings, crystal into upright shards and stone into rubble. They sit partly sunk into the plank, tipped down away from the nail like the side of a mound, and overlap so the ring reads as one rough heap from the low bench camera. The lumps are the plank's own colour and material, most a touch brighter (to make up for tipping away from the light) and a few a touch darker, and cast no shadows on each other. Each is brightened or darkened rather than mixed with another colour, since under the scene's grade a darker or richer tone of a warm wood or brick reads as orange. As the head comes down flush, the lumps it would hit tuck under it, and the heap clears while a finished plank drops away. Each material always throws the same heap.
- Each material is drawn in one of the sheet's work-order looks (`src/shared/BlockLooks.luau`), with thin inset detail kept clear of where the nail goes: balsa, pine and oak as wood in three shades with seams, butt joints and grain; brick, concrete and granite as stone in courses of blocks or slabs; steel brushed light grey and titanium as dark scratched iron; obsidian as near-black glass with glowing purple cracks; adamantite (and the endless levels past it) as blue mythril crystal with glowing edges and facet lines. The menus, the split halves, chips and dust all use the same look. The ten materials and their stats are unchanged; no material is drawn as the sheet's gold.
- Shine: the flagstones have a little reflectance (a wet, polished sheen), the steel tools a little more, the nail just a glint, and the environment's specular reflections are at full strength, so metal picks up the sky.
- Blocks and hammers use Roblox's built-in materials. Those carry their own normal, roughness and metalness maps, so every surface is normal mapped without any uploaded textures. The courtyard uses them too until its painted textures are uploaded (see [Textures](#textures)).
- The hammer lifts a touch, then drives down hard, overshoots into what it hits and springs back. A miss comes all the way down onto the plank beside the nail.
- Strikes on the nail throw sparks and a flash of light, and shake a little dust out of the plank in its own colour. Every blow that drives the nail also squeezes a spurt out where it enters the plank: grit and dust jet out low to both sides and a few splinters skip across the plank (slivers of wood, metal shavings, crystal shards or stone grit). The spurt grows with how far the blow drives the nail and how hard it lands, and the finishing blow throws the most. A miss that hits the plank throws sparks off metal and chips off everything else (bigger ones from wood). Each split plank also throws chips or sparks.
- Feedback from the effects sheet: a Perfect throws a golden starburst at the nail (a Good a smaller one) and golden four-point twinkles swell and spin round its head, each over in about a fifth of a second; a miss puffs a grey cloud of dust where it lands; and when the combo rises past x1, three stacked chevrons rise and fade beside the combo count. Every effect is built once and reused.
- The fuller the combo bar, the harder every hit lands: a quicker, heavier swing, a deeper overshoot, more sparks and dust, a brighter flash, a shock ring (a radial gradient) spreading across the plank, and a stronger camera shake and zoom punch. The camera also leans in as the combo bar fills, and eases back out as it drains.

## Textures

`assets/textures` holds a painted texture set in the style of the texture reference sheet. It has 24 seamless 512×512 surfaces (StoneBrick, StoneBrickLight, Cobble, StoneFace, FloorFlags, FloorTiles, FloorDiamond, WoodGrain, WoodPlanks, FloorWood, WoodCrate, Bark, RoofRed, RoofBlue, RoofDark, MetalIron, MetalDark, MetalGold, MetalSteel, IronForged, Foliage, Grass, ClothRed, ClothCream) and 7 decals (DecalDirt, DecalMoss, DecalRubble, DecalCracks, DecalSoot, EndGrain, BannerAnvil). It also has 6 effect sprites (FxGlow, FxSparkle, FxBurst, FxSmokePuff, FxSmokeWisp, FxEmber) and 4 interface panels (UiBannerCream, UiBannerRed, UiPanelStone, UiPanelWood). `tools/textures/make_textures.py` paints them all from code (numpy and Pillow, a fixed seed per texture, so every run gives the same images). The one exception is `Backdrop`, the 1024×384 view over the courtyard wall, which `tools/textures/stock_backdrop.py` builds from free CC0 stock art (Glitch tree and hill layers and a set of clouds, recoloured toward the reference; sources in `assets/textures/CREDITS.md`). `make_textures.py` also writes `textures.json` (the backdrop included), which records each image's kind, base material, studs per tile and tiling pattern. `src/shared/TextureSpecs.luau` mirrors that file, and a test keeps the two in step.

Roblox can only show images uploaded to it. The set is uploaded, and `src/shared/TextureIds.luau` lists the image ids. The backdrop was the last one up and shows blank until Roblox's moderation approves it. Surfaces are MaterialVariants in MaterialService. Only plugins may set a variant's image, so a game script can't make them; instead each one is a file in `assets/materials`, and Rojo builds them into the place. Textured parts turn white or grey so the painting shows as drawn. The banner emblem, the soot over the forge and the dirt on the paving are decals the server lays at runtime (a script may set a decal's image). A surface without a variant in the place is simply skipped: its parts keep their built-in material and colour. Each part records what it wants in the `Texture`, `TextureShade` and `Decal<Face>` attributes. If any piece of the courtyard fails to build, the server logs a warning and carries on, so the benches and floor are always there. The effect sprites and interface panels are uploaded too, but nothing uses them yet.

After changing or adding textures, upload again with an Open Cloud API key (Creator Dashboard → Open Cloud → API Keys) that has the Assets API's read and write access:

```bash
ROBLOX_API_KEY=your-key python3 tools/textures/upload.py --user-id YOUR_USER_ID
```

Use `--group-id` instead if a group owns the game, and `--dry-run` to see what would go up. Only new or changed images are uploaded, since `tools/textures/uploaded.json` remembers each image's hash and id. The script then rewrites `TextureIds.luau` and `assets/materials`; rebuild the place (or let `rojo serve` sync) to pick them up. `--status` shows each image's moderation state; a new image shows blank until Roblox approves it.

## Open it in Roblox Studio

Install the toolchain with [Rokit](https://github.com/rojo-rbx/rokit):

```bash
rokit install
```

Then either build a place file and open it in Studio:

```bash
rojo build -o nail.rbxlx
```

or live-sync into an open place with the Rojo Studio plugin:

```bash
rojo serve
```

Press **Play**. Saving needs *Game Settings → Security → Enable Studio Access to API Services*. Without it the game still runs; progress just isn't saved, and the output says so.

The game's models (courtyard, slab, tray, hammers, sockets, stall, shop, wheel, plaza, bosses) are owned by the group that owns the live experience, group 129934499 (ids in `src/shared/*Asset.luau`, `HammerMesh.luau`, `SocketMesh.luau` and `BossMesh.luau`). Roblox only loads a model into experiences its owner owns, so the place must be published to that group's experience. A copy opened in Studio before it is published there may show the stand-ins. If a model can't load, the part-built stand-in stays, and the output shows `[CourtyardAsset] couldn't load asset` and `[CourtyardMesh] kept the stand-in scenery` with the reason. In Studio the reason also shows on screen. To move the game to another owner, upload the files again with that owner as creator (each tool's `upload.py` takes `--user-id` or `--group-id`; the ledgers keep the earlier user copies as `userAssetId`).

## QA commands

In Studio, anyone can use these chat commands. In a live server only the UserIds listed in `src/server/Systems/Cheats.luau` can.

```text
/coins 5000              add coins
/materials 20            add 20 of every material
/material ruby           make the current nail ruby
/hammer ruby oak jade    set your hammer's head, handle and socket
/token bronze 5          add 5 bronze tokens (silver, gold, prismatic or all)
/augment cushion         own and wear an augment (or all, or none)
/items 5                 add 5 of everything the sandbox can craft (off with it)
/plot 8                  your plot at that size (1 to 8)
/resetdata               reset your profile to a new player's, plot included
/tutorial                show the first-join tutorial again, from its start
```

## Tuning

Every number lives in `src/shared/Config.luau`: strike windows, combo gain and drain, bend, materials and their milestones, chest prices and drop rates, hammers and mutations. The tests print how many perfect strikes each material takes with the starter hammer, which helps when you rebalance:

```bash
lune run tests/run
```

## How it's built

```text
src/shared   -> ReplicatedStorage.Shared
  Config.luau         all tunable content and numbers
  Types.luau          shared types (profile, run state, remote payloads)
  Net.luau            the one list of RemoteEvents
  Logic/Run.luau      the run as a pure state machine (sway, strike, bend, combo, milestones)
  Logic/Loot.luau     chest rolls (injected RNG)
  Logic/Hammers.luau  hammer stats from template + mutations
  Logic/Selling.luau  what auto-sell and selling by rarity take, and the kinds found
  Logic/Training.luau power per training blow and what trained power does
  HammerAssets.luau   the Creator Store hammer models (switched off)
  Textures.luau       puts the built-in MaterialVariants and uploaded decals on parts
  TextureSpecs.luau   what each painted texture is (mirrors textures.json)
  TextureIds.luau     uploaded image ids, written by tools/textures/upload.py
  CourtyardAsset.luau the uploaded 3D courtyard: model and atlas ids, each part's bounds and kind, the baked light's exposure (written by tools/courtyard/upload.py)
src/server   -> ServerScriptService.Server
  Systems/PlayerData  session-locked DataStore profiles, autosave, BindToClose
  Systems/Runs        authoritative strikes and rewards
  Systems/Chests      grant and open chests (menu and end-of-run)
  Systems/Inventory   open / buy chests, equip / sell hammers (one, by rarity, auto-sell switch)
  Systems/Training    the training clock: blows, power, start and stop
  Systems/Stations    the smithy courtyard and one bench per player
  Systems/HammerLibrary  loads, reads and publishes the Creator Store hammer models when switched on
  Systems/CourtyardAsset loads the uploaded 3D courtyard into ReplicatedStorage.CourtyardModel, textured (its light is baked in)
  Util/ImportFit      works out how Roblox's importer turned and scaled the uploaded meshes, so they go back as exported
  Systems/Cheats      the QA commands above
  Systems/Augments    exchanging augment tokens for augments, and equipping one
  Systems/Sandbox     (off, Config.SANDBOX_ENABLED) every player's plot: placing, breaking, crafting, using, saving; ships and travel
src/client   -> StarterPlayerScripts.Client
  Controllers/StationRenderer  draws every bench's nail and hammer
  Controllers/RunController    input, strike prediction, camera
  Controllers/Hud              the Work screen: combo, TAP TO STRIKE, pause, judgements, chest tally
  Controllers/Ambience         dust motes, haze and golden twinkles around your bench
  Controllers/Backdrop         shows the backdrop picture behind your own bench only
  Controllers/CourtyardMesh    sets the 3D courtyard round your own bench, once its meshes and atlas have loaded, and the even light its baked colours want
  Controllers/Menu             tab bar, coin pill, menu blur, notices; hosts the screens below
  Screens/Collection           Hammers tab: collection grid, details card, chest shop
  Screens/TrainingCard         Train tab
  Screens/ProfileCard          Profile tab
  Screens/Summary              end-of-run card
  Screens/Reveal               chest opening
  Screens/AugmentsView         Market's Augments view: tokens held, the twelve augments, exchange and equip
  Controllers/Sandbox          (off) the plots: starts Client/Sandbox (World draws, Build places and breaks, Works moves things, Bar is the hotbar)
  Screens/SandboxPage          Sandbox tab: blocks, items, crafting, paint, plot size and visits
  Forge.luau                   the shared look: panels, buttons, badges, icons, 3D previews
  Icons.luau, IconData.luau    vector icons: Path2D strokes and frame fills from a 24x24 grid
  HammerModel.luau             builds each hammer from parts in the reference sheet's style for benches and menus, and wears its metal
  Surface.luau                 close-up surface detail (grain, cracks, rust, scratches) painted on your bench and hammer
tests/       Lune unit tests for the pure logic and the uploaded courtyard's description
assets/textures    the painted texture set and its manifest, textures.json
assets/materials   one MaterialVariant per uploaded surface, built into MaterialService
tools/textures     make_textures.py paints the set; stock_backdrop.py builds the backdrop; upload.py uploads them
tools/courtyard    builds the 3D courtyard, cuts its texture atlas from the sheet, bakes its light to match the painted reference, previews, exports and uploads it (see its README)
```

The server is authoritative. The client sends one thing per strike: "I struck at server time *t*". The server accepts *t* only within the player's latency budget, reruns the same `Logic/Run` code, and hands out coins and chests itself. The client runs that code too, to predict each strike so feedback is instant, then adopts the server's state when the reply arrives.

The benches publish run state as attributes. Every client draws the nails and hammers locally from those attributes, so other players' swings look smooth and late joiners see everything.

Sound effects are free Creator Store sounds, mostly from Pro Sound Effects plus Roblox's own UI click (`src/client/Sounds.luau`). Each cue has a few takes played at random with a little pitch variation, and every take lists its asset id and name, so you can swap any of them.

Strikes draw smear frames: see-through copies of the head and handle trailing along the downswing (`StationRenderer`).

Metal and wood look worn. The plank, the bench top and the box-shaped hammer heads are chamfered along their length (`src/shared/Bevel.luau`), with the edges a lighter, bare colour than the flats. The hammers also get a polished striking face.

Your own bench gets close-up surface detail painted onto its faces (`src/client/Surface.luau`): on wood (the plank and both planks under it) soft painted bands and streaks of warm grain, a board seam, a long shallow check, the odd knot and nail hole, and darker wood where each plank meets the one below; speckle, pits and cracks on stone; scratches, bolts and polish on metal; facets and cracks on crystal. Your hammer's head gets rust patches, pits and scratches, with a scuffed ring on its polished striking face. The detail only goes on your own bench, since the others are off screen, and only on built-in hammer designs.

## Checks

```bash
stylua --check src tests
selene src
lune run tests/run
rojo build -o nail.rbxlx
```

CI runs all four on every push.
