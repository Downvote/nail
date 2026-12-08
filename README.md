# Nail It!

A Roblox timing game. A hammer sways left and right over a nail. Click, tap or press Space to strike.

- Hit the nail head dead center for a **Perfect**: it drives the nail down and straightens it a little.
- Hit off center and the nail bends toward the side you struck. The further off you are, the more it bends. Hitting the opposite side bends it back.
- Bend it too far and it **snaps**. The run is over.
- The **combo bar** at the top fills with clean hits and drains when you stop striking. A fuller bar means stronger strikes. Missing the nail completely empties it.
- Every clean hit in a row makes the hammer sway faster, up to twice its normal speed. It drops back to normal when the streak breaks or the bar runs dry.
- A full combo bar stays full for as long as you keep hitting cleanly, and every strike lands at full power.
- There's no cooldown: strike as often as you like. Every hit counts, good or bad.
- Drive a nail all the way in and the block splits in half. The next nail is in a harder material: Balsa, Pine, Oak, Brick, Concrete, Granite, Steel, Titanium, Obsidian, Adamantite, then endless Adamantite +1, +2, ... Harder materials have smaller Perfect and Good windows and bend more from each mistake, and endless levels keep tightening both.
- Each material has depth **milestones** that drop chests. Deeper milestones and harder materials give better chests (Wooden, Iron, Gold, Diamond, Cosmic).
- When the run ends, every chest it found opens by itself and the run summary lists the hammers that came out, best first. If your hammer rack is full, the rest stay in your chest inventory until you make room.
- You earn coins for every millimetre driven, more in harder materials. Coins buy chests, which you open from the chest menu.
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

## Looks

Every hammer is built from parts in `src/client/HammerModel.luau`, and each of the twelve has its own design:

| Hammer | Rarity | Model |
| --- | --- | --- |
| Rusty Hammer | Common | Corroded head with a rust patch, taped wooden handle |
| Claw Hammer | Common | Split curved claw, steel shaft, ridged rubber grip |
| Rubber Mallet | Uncommon | Black rubber barrel with white caps |
| Ball-Peen Hammer | Uncommon | Round peen on the back, hickory handle |
| Sledgehammer | Rare | Chamfered square head, long handle with an overstrike guard |
| Framing Hammer | Rare | Red head, straight rip claw, magnet nail slot, rubber grip |
| Thunder Maul | Epic | Dark block with blue bands, glowing lightning bolts, sparks and light |
| Featherstrike | Epic | Ice head with a glowing core, glass feather wings, marble handle |
| Titan's Gavel | Legendary | Mahogany barrel with gold bands and caps, turned handle |
| Clockwork Hammer | Legendary | Brass and copper, turning gears, ticking gauge, steam valve |
| Starforged Hammer | Mythic | Iron cage round a star core, orbiting moons, gold spike |
| Void Breaker | Mythic | Glass shards round a glowing core, basalt handle |

Mutations show on the model too. Heavy adds iron collars, Giant makes the hammer bigger, Swift adds stripes and a swing trail, Charged adds copper coils and sparks, and Steady adds a stitched leather grip. Golden turns the metal gold, Titanic adds glowing cracks and embers, Overclocked makes the face glow red hot, and Prismatic adds a rainbow band. The same models appear in the menus as 3D previews, and the larger ones turn slowly.

Lighting and materials:

- The place uses `Future` lighting, set in `default.project.json` with atmosphere, bloom, colour grading and a light depth of field. Studio only shows it at a high enough graphics quality.
- The workshop is an enclosed room. A shadow-casting lamp hangs over each bench and is by far its brightest light, so the hammer, nail and block stand out. Fill and rim lights, a soft light over each bay and daylight from a window light the rest of the room.
- Blocks, hammers and the workshop use Roblox's built-in materials. Those carry their own normal, roughness and metalness maps, so every surface is normal mapped without any uploaded textures.
- The hammer lifts a touch, then drives down hard, overshoots into what it hits and springs back. A miss comes all the way down onto the block beside the nail.
- Strikes on the nail throw sparks and a flash of light, and shake a little dust out of the block in its own colour. A miss that hits the block throws sparks off metal and chips off everything else (bigger ones from wood). Each split block also throws chips or sparks.
- The fuller the combo bar, the harder every hit lands: a quicker, heavier swing, a deeper overshoot, more sparks and dust, a brighter flash, a shock ring across the block, and a stronger camera shake and zoom punch.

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
src/server   -> ServerScriptService.Server
  Systems/PlayerData  session-locked DataStore profiles, autosave, BindToClose
  Systems/Runs        authoritative strikes and rewards
  Systems/Chests      grant and open chests (menu and end-of-run)
  Systems/Inventory   open / buy chests, equip / scrap hammers
  Systems/Stations    the workshop and one bench per player
  Systems/Cheats      the QA commands above
src/client   -> StarterPlayerScripts.Client
  Controllers/StationRenderer  draws every bench's nail and hammer
  Controllers/RunController    input, strike prediction, camera
  Controllers/Hud              combo bar, nail info, hit popups
  Controllers/Menu             main menu, run summary, chests, hammer rack
  HammerModel.luau             builds each hammer's model (bench and 3D menu previews)
tests/       Lune unit tests for the pure logic
```

The server is authoritative. The client sends one thing per strike: "I struck at server time *t*". The server accepts *t* only within the player's latency budget, reruns the same `Logic/Run` code, and hands out coins and chests itself. The client runs that code too, to predict each strike so feedback is instant, then adopts the server's state when the reply arrives.

The benches publish run state as attributes. Every client draws the nails and hammers locally from those attributes, so other players' swings look smooth and late joiners see everything.

Sound effects use sounds bundled with the Roblox client (`src/client/Sounds.luau`). Swap in your own asset ids there.

## Checks

```bash
stylua --check src tests
selene src
lune run tests/run
rojo build -o nail.rbxlx
```

CI runs all four on every push.
