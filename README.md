# Nail It!

A Roblox timing game. A hammer sways left and right over a nail. Click or tap **TAP TO STRIKE**, or press Space, to strike.

- Hit the nail head dead center for a **Perfect**: it drives the nail down and straightens it a little.
- Hit off center and the nail bends toward the side you struck. The further off you are, the more it bends. Hitting the opposite side bends it back.
- Bend it too far and it **snaps**. The run is over.
- The deeper the nail goes, the less forgiving it gets: an off-center hit bends it harder the further in it is, up to 4x as hard on the last strikes. A sloppy hit that barely matters on a fresh nail can snap one that's nearly driven, so the end of every nail is where you need your cleanest timing.
- The **combo** (top right: the count of hits in a row, over a thin bar) stacks up with every hit that touches the nail, even a glancing one (clean hits fill the bar faster). Only missing the nail completely breaks it and empties the bar. It also drains if you stop striking. A fuller bar means stronger strikes.
- Every hit in a row makes the hammer sway faster, up to one and a half times its normal speed (reached at a 5-hit streak). It drops back to normal after a miss or when the bar runs dry.
- A full combo bar stays full for as long as you keep hitting the nail, and every strike lands at full power.
- There's no cooldown: strike as often as you like. Every hit counts, good or bad.
- Drive a nail all the way in and the plank splits in half. The next nail is in a harder material: Balsa, Pine, Oak, Brick, Concrete, Granite, Steel, Titanium, Obsidian, Adamantite, then endless Adamantite +1, +2, ... Harder materials have smaller Perfect and Good windows and bend more from each mistake, and endless levels keep tightening both.
- Each material has depth **milestones** that drop chests. Deeper milestones and harder materials give better chests (Wooden, Iron, Gold, Diamond, Cosmic).
- When the run ends, every chest it found opens by itself and the run summary lists the hammers that came out, best first. If your hammer rack is full, the rest stay in your chest inventory until you make room.
- You earn coins for every millimetre driven, more in harder materials. Coins buy chests (Hammers tab, Chests).
- Chests roll random **hammers** (Common to Mythic). Better chests roll better hammers and are more likely to add **mutations**: Heavy (power), Giant (size), Swift (swing speed), Charged (combo), Steady (stability), Golden (coins), plus rare Titanic, Overclocked and Prismatic.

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

The look follows the cozy-forge mockup: translucent mauve-brown panels, amber buttons with a bright rim, cream text and rarity colours taken from the mockup, over a sunlit, softly blurred smithy street. The selected card or tab gets a gold edge with a soft orange glow. Text is set in Roboto Condensed, like the mockup. The combo count, hit pop-ups and banners use a rounded display face (Fredoka One) with a gradient fill, a dark outline and a drop shadow. A tab bar along the bottom switches between five screens. Icons are vector line art drawn in code with Path2D and plain frames (`Icons.luau`, no uploaded images), next to 3D previews of the hammers and material blocks.

- **Work** is the bench itself, framed like the mockup's strike screen: a low camera looks across a small pile of planks lying on the flagstones, the short nail stands just above the middle of the screen and the hammer comes in from the top right, its handle running off to the right toward you. The hammer stays upright over the nail between strikes; it doesn't lean in. The combo count sits slanted at the top right. **TAP TO STRIKE** starts a run and then strikes, the bottom left shows the equipped hammer, and during a run **End run** sits at the top left. Below it, a tally down the left side counts the chests the run has found so far, one row per kind plus the total; it pops when a chest drops, and the chests open when the run ends. There is no timing indicator: you read the swing off the hammer.
- **Hammers** is the collection: every hammer you own (sorted by power, rarity or newest), then a dark "???" card for each kind you have never found. The count at the top is how many of the 12 kinds you have found. The details card on the right shows the selected hammer turning in a glow of its rarity colour (soft rays and a halo drawn with radial gradients), with its description and attributes, **EQUIP HAMMER** and Scrap (Rare and up, or mutated, asks twice). **🎁 Chests** swaps the grid for the chest shop, where you buy and open chests.
- **Materials** picks which material your runs start on. Any material you have reached in a run can be picked; harder starts pay more coins per millimetre.
- **Train** is where you build power (below). **START TRAINING** sends you to the bench, where your equipped hammer works a practice nail on its own while your power climbs. **Stop** brings you back.
- **Profile** shows your avatar and your records.

Leaving the Work tab, the run summary and chest openings blur the street behind the panels.

### Training

While you train, your equipped hammer strikes a practice nail on your bench by itself, about once a second, and every blow adds **power** (a little number floats up off the nail).
- **What power does.** It makes every strike in a run drive deeper. Strike power is multiplied by 1 + 0.05 × √power: 100 power is 1.5x, 400 is 2x, 1,600 is 3x and 10,000 is 6x. The power you have when a run starts counts for that whole run.
- **Better hammers train faster.** A blow earns the hammer's power stat squared, so the starter earns 1 a blow, a power-2.4 hammer about 5.8 and the strongest about 27 (more with Heavy and other power mutations).
- **The practice nail.** It goes in a sixth of the way per blow. Once it's flush it pops out and a fresh one goes in.
- **Who runs it.** The server keeps the training clock and adds the power. The client only asks to start or stop.
- **Where to see it.** The Train tab shows your power, what it multiplies your strikes by, the next step, and how much your equipped hammer earns a blow and a minute. The Profile tab shows trained power too.
- **Old upgrades.** Workshop upgrades are gone. Profiles that had bought some get back every coin they spent.


## Looks

The hammers are drawn with models from the Roblox Creator Store, one per template, picked for detail. The list lives in `src/shared/HammerAssets.luau`:

| Hammer | Rarity | Creator Store model |
| --- | --- | --- |
| Rusty Hammer | Common | [Marreta de 1960](https://create.roblox.com/store/asset/103052886515964) by nokia3310tijolo3310 |
| Claw Hammer | Common | [Hammer](https://create.roblox.com/store/asset/10427562702) by Megxetrs |
| Rubber Mallet | Uncommon | [Maul](https://create.roblox.com/store/asset/10263835174) by BuriedInASoupCan |
| Ball-Peen Hammer | Uncommon | [Hammer Mesh](https://create.roblox.com/store/asset/4497270666) by serrated_heart |
| Sledgehammer | Rare | [Sledge Hammer](https://create.roblox.com/store/asset/12403946556) by 1lozer12344 |
| Framing Hammer | Rare | [Construction hammer](https://create.roblox.com/store/asset/136799520531112) by jesperx |
| Thunder Maul | Epic | [Thunder Hammer](https://create.roblox.com/store/asset/12869429367) by Eterno_s |
| Featherstrike | Epic | [Ice Hammer](https://create.roblox.com/store/asset/92011445685938) by ItsBigEmis |
| Titan's Gavel | Legendary | [Gavel of justice](https://create.roblox.com/store/asset/102590133003688) by Antiro63 |
| Clockwork Hammer | Legendary | [ClockWork hammer](https://create.roblox.com/store/asset/71605613882307) by MARKER0R |
| Starforged Hammer | Mythic | [Cylinder.025](https://create.roblox.com/store/asset/12116205339) by Orwinlandis7 |
| Void Breaker | Mythic | [Cyber-Hammer V1](https://create.roblox.com/store/asset/4583094893) by Fauxia |

How they get into the game (`src/server/Systems/HammerLibrary.luau`):

- When the server starts it loads each model with `AssetService:LoadAssetAsync`, falling back to `InsertService:LoadAsset` for models the place owner owns. **Loading models you don't own needs *Game Settings → Security → Allow Loading Third Party Assets* turned on, in a published place.**
- Everything but geometry, textures and particles is removed: scripts, sounds, lights, GUIs and joints. Loaded models are sandboxed anyway, so their scripts could not run.
- The server works out where the head, the striking face and the grip are from the model's shape. It fits the tightest box and casts rays across the model to find the wide head and the narrow handle. The taller end of the head is taken as the face. It then turns and scales the model so the face strikes the nail and the handle ends where the hand is, and publishes it to `ReplicatedStorage.HammerModels`. The output prints one line per hammer saying how each was read.
- If a model sits the wrong way round, set `flip` (swap head and grip) or `flipFace` (swap face and back) on its entry in `HammerAssets.luau`.
- Until a model arrives, or if it can't be loaded at all, the hammer is drawn with its own built-in design from `src/client/HammerModel.luau`. Swapping happens on the fly, so menus and benches redraw when the models land.
- Rarer templates keep their auras on top of the model: sparks and light for the Thunder Maul, frost for the Featherstrike, golden motes for the Titan's Gavel, starlight for the Starforged Hammer and violet wisps for the Void Breaker.

Mutations show on the model too. Heavy adds iron collars, Giant makes the hammer bigger, Swift adds stripes and a swing trail, Charged adds copper coils and sparks, and Steady adds a stitched leather grip. Golden turns the metal gold, Titanic adds glowing cracks and embers, Overclocked makes the face glow red hot, and Prismatic adds a rainbow band. The same models appear in the menus as 3D previews, and the larger ones turn slowly.

Lighting and materials:

- The place uses `Future` lighting, set in `default.project.json`: an early-afternoon sun high on the left and a little behind the bench (ClockTime 14, latitude 18) that lights the tops of the planks and leaves their fronts in softer light, lilac outdoor ambient so shadows lean cool, a lilac atmosphere haze, a soft bloom that only catches the lanterns, warm colour grading and a depth of field focused on the nail. The depth of field keeps the planks and hammer sharp and softens the street behind them. Roblox turns depth of field off at graphics quality 7 and below, so the blur only shows at 8 or higher (in Studio the editor's own quality setting has to be high too). At any quality, a veil of haze between the bench and the back of the street softens the background, and every lamp and lantern back there gets a big soft out-of-focus glow.
- The bench stands in a smithy street built from the workshop reference sheet's kit, framed for the same camera angle as the gameplay mockup. Each bench is a short plank of the current material lying on two wider worn planks laid straight on glossy, mauve flagstones, with an offcut pushed in at the right. A beam on posts crosses the top of the shot, with a lantern on the right post and another hanging on a chain left of the nail. On the left stands an open-fronted timber smithy on stone footings: a red clay roof, a red banner with a white anvil on its front truss, a stone forge with a fire glowing in its arched mouth, a window, a tool rack and shelves of jars, and a bench with a vise. On the right, an open pavilion with a slate roof shelters a workbench with a lamp, a vise and a tool chest, with a grindstone in front. Crates (with cross braces), barrels, sacks, an anvil on its stump, a hand cart and sawhorses fill the street. Past a rail fence with stone gate pillars and two lantern posts are another pavilion, a tall stone furnace tower with a fire in its base, layered pines on grass, and stylized clouds (heaps of smooth white puffs). Stonework is laid in chunky blocks of a few greys with darker joints, like the sheet; roofs are rows of built-in shingle tiles over boards, so the texture comes from built-in materials and modelled detail, with no uploaded images. Every bay keeps within its own 34 studs, so neighbouring bays' buildings never meet, and no two parts cut into each other or share a face, except the crossing fins inside each pine and the puffs inside each cloud. Faint dust motes drift through the sunlight and round the lamps, built on your client around your own bench only. The player stands behind the camera, so the hammer seems to be in their own hand.
- The nail is drawn short and chunky: a square shank turned corner-on to the camera, a flared neck and a wide flat head. It's drawn shorter than the length the strike logic uses, and leans further to make up for it, so its head is always exactly where the logic puts it.
- Shine: the flagstones have a little reflectance (a wet, polished sheen), the nail and the steel tools a little more, and the environment's specular reflections are at full strength, so metal picks up the sky.
- Blocks, hammers and the street use Roblox's built-in materials. Those carry their own normal, roughness and metalness maps, so every surface is normal mapped without any uploaded textures.
- The hammer lifts a touch, then drives down hard, overshoots into what it hits and springs back. A miss comes all the way down onto the plank beside the nail.
- Strikes on the nail throw sparks and a flash of light, and shake a little dust out of the plank in its own colour. Every blow that drives the nail also squeezes a spurt out where it enters the plank: grit and dust jet out low to both sides and a few splinters skip across the plank (slivers of wood, metal shavings, crystal shards or stone grit). The spurt grows with how far the blow drives the nail and how hard it lands, and the finishing blow throws the most. A miss that hits the plank throws sparks off metal and chips off everything else (bigger ones from wood). Each split plank also throws chips or sparks.
- The fuller the combo bar, the harder every hit lands: a quicker, heavier swing, a deeper overshoot, more sparks and dust, a brighter flash, a shock ring (a radial gradient) spreading across the plank, and a stronger camera shake and zoom punch. The camera also leans in as the combo bar fills, and eases back out as it drains.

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

## QA commands

In Studio, anyone can use these chat commands. In a live server only the UserIds listed in `src/server/Systems/Cheats.luau` can.

```text
/coins 5000              add coins
/chest Gold 3            add chests (Wooden, Iron, Gold, Diamond, Cosmic)
/hammer void heavy,giant add a hammer with mutations
/material 6              jump the current run to material #6
/power 400               set your trained power
/unlock 8                count materials up to #8 as reached (for the Materials tab)
/resetdata               reset your profile to a new player's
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
  Logic/Training.luau power per training blow and what trained power does
  HammerAssets.luau   which Creator Store model draws each hammer
src/server   -> ServerScriptService.Server
  Systems/PlayerData  session-locked DataStore profiles, autosave, BindToClose
  Systems/Runs        authoritative strikes and rewards
  Systems/Chests      grant and open chests (menu and end-of-run)
  Systems/Inventory   open / buy chests, equip / scrap hammers
  Systems/Workshop    pick the starting material
  Systems/Training    the training clock: blows, power, start and stop
  Systems/Stations    the smithy street and one bench per player
  Systems/HammerLibrary  loads, reads and publishes the Creator Store hammer models
  Systems/Cheats      the QA commands above
src/client   -> StarterPlayerScripts.Client
  Controllers/StationRenderer  draws every bench's nail and hammer
  Controllers/RunController    input, strike prediction, camera
  Controllers/Hud              the Work screen: combo, TAP TO STRIKE, equipped hammer, hit popups
  Controllers/Ambience         dust motes, haze and out-of-focus lamp glows around your bench
  Controllers/Menu             tab bar, coin pill, menu blur, notices; hosts the screens below
  Screens/Collection           Hammers tab: collection grid, details card, chest shop
  Screens/MaterialPicker       Materials tab
  Screens/TrainingCard         Train tab
  Screens/ProfileCard          Profile tab
  Screens/Summary              end-of-run card
  Screens/Reveal               chest opening
  Forge.luau                   the shared look: panels, buttons, badges, icons, 3D previews
  Icons.luau, IconData.luau    vector icons: Path2D strokes and frame fills from a 24x24 grid
  HammerModel.luau             builds each hammer (library model or built-in design) for benches and menus, and wears its metal
  Surface.luau                 close-up surface detail (grain, cracks, rust, scratches) painted on your bench and hammer
tests/       Lune unit tests for the pure logic
```

The server is authoritative. The client sends one thing per strike: "I struck at server time *t*". The server accepts *t* only within the player's latency budget, reruns the same `Logic/Run` code, and hands out coins and chests itself. The client runs that code too, to predict each strike so feedback is instant, then adopts the server's state when the reply arrives.

The benches publish run state as attributes. Every client draws the nails and hammers locally from those attributes, so other players' swings look smooth and late joiners see everything.

Sound effects are free Creator Store sounds, mostly from Pro Sound Effects plus Roblox's own UI click (`src/client/Sounds.luau`). Each cue has a few takes played at random with a little pitch variation, and every take lists its asset id and name, so you can swap any of them.

Strikes draw smear frames: see-through copies of the head and handle trailing along the downswing (`StationRenderer`).

Metal and wood look worn. The plank, the bench top and the box-shaped hammer heads are chamfered along their length (`src/shared/Bevel.luau`), with the edges a lighter, bare colour than the flats. Built-in hammer designs also get a polished striking face. Creator Store hammer models keep their own textures.

Your own bench gets close-up surface detail painted onto its faces (`src/client/Surface.luau`): on wood (the plank and both planks under it) soft painted bands and streaks of warm grain, a board seam, a long shallow check, the odd knot and nail hole, and darker wood where each plank meets the one below; speckle, pits and cracks on stone; scratches, bolts and polish on metal; facets and cracks on crystal. Your hammer's head gets rust patches, pits and scratches, with a scuffed ring on its polished striking face. The detail only goes on your own bench, since the others are off screen, and only on built-in hammer designs.

## Checks

```bash
stylua --check src tests
selene src
lune run tests/run
rojo build -o nail.rbxlx
```

CI runs all four on every push.
