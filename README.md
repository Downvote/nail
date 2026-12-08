# Nail It!

A Roblox timing game. A hammer sways left and right over a nail. Click, tap or press Space to strike.

- Hit the nail head dead center for a **Perfect**: it drives the nail down and straightens it a little.
- Hit off center and the nail bends toward the side you struck. The further off you are, the more it bends. Hitting the opposite side bends it back.
- Bend it too far and it **snaps**. The run is over.
- The **combo bar** at the top fills with clean hits and drains when you stop striking. A fuller bar means stronger strikes. Missing the nail completely empties it.
- Every clean hit in a row makes the hammer sway faster, up to twice its normal speed. It drops back to normal when the streak breaks or the bar runs dry.
- Fill the combo bar and you go into a **frenzy**. The hammer spins into place and locks onto the nail head. For 3.5 seconds every hit is a full-power Perfect, so click as fast as you can. The frenzy uses up the bar. If you finish a nail during a frenzy, the time left carries over to the next one. Afterwards the hammer picks up its sway again from the centre, at normal speed.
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
  Controllers/Hud              combo / frenzy bar, nail info, hit popups
  Controllers/Menu             main menu, run summary, chests, hammer rack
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
