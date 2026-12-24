# The expansion: luck, materials, hammers and bosses

The design the expansion is built to. It records what the user asked for
and the calls made where they left something open (marked *call*).

## What changes for the player

*Later requests replaced runs, training, hammer levels and the luck climb:
see "The always-on bench" below. The first two points here are kept as
history.*

- **Power is the one stat.** Training raises Power. Power makes every strike
  drive further and also widens the Perfect and Good windows (with
  diminishing returns), so training smooths out timing as well as strength.
  A hammer's Power is added to the trained Power.
- **Materials are rolled.** Every nail goes into a material rolled by luck.
  Each material has a chance written "1 in X". The run's luck starts at 1
  and every material broken adds the hammer's Luck stat times
  `LUCK_PER_BREAK`, so a run climbs as it goes; luckier hammers climb faster.
  With the starter hammer a run follows the old ladder (Balsa, Pine, Oak,
  Brick, Concrete, Granite, Steel, Titanium, Obsidian, Adamantite) about one
  step a nail, then keeps going: 200 materials in all, up to 1 in 100,000,000.
- **The next material is announced before it drops**: its name and "1 in X",
  with more drama the rarer it is (a bigger banner, a glow, then flashes,
  light beams, shake, the screen going dark).
- **Every material broken gives its hammer**: Oak gives the Oak Hammer,
  Dragonscale the Dragonscale Hammer. *Call:* chests and mutations are gone;
  a hammer's worth comes from its material. Duplicates still auto-sell.
  - *Later request:* "Make a crafting system as well that requires certain
    materials to craft hammers instead of getting hammers directly from
    materials. Scale it in a way that early hammers are easy to craft, and
    later ones require much more materials and even other hammers to be
    combined together". Breaking a material now puts one of it in your
    stash (`Profile.materials`); hammers are crafted from the stash in the
    Hammers tab (see **Crafting** below). Auto-sell is gone with the drops
    it sold.
  - *Later request:* "also, remove the crafting system, use the old system
    where you can get hammers directly from materials". Every material
    broken gives its hammer again and duplicates auto-sell again (the
    switch is back, on by default); see the end of **Crafting** below.
- **Hammer stats** (from the mockup): Power, Luck, Combo Gain (each hit
  fills the bar more). All rise with the material's rarity. *Call (later
  request):* Combo Speed is gone, and so is the Steady Rhythm effect: every
  hammer swings left and right at the same speed, holds its combo bar as
  long and drains it as fast. The streak still speeds the swing up (to 1.5x
  at five clean hits) the same way for every hammer. The six hammers that
  had Steady Rhythm got wider timing windows (True Aim) instead.
- **Special effects** on Epic hammers and up, stronger and combined higher
  up: extra revive per run, a
  periodic double tap, a frenzy at high combo (stronger strikes and more
  luck for a while), luckier perfects, wider windows, more coins.
- **Bosses** guard the rarest materials (1 in 1,000,000 and rarer). The
  screen goes dark, the boss jumps down behind the bench and the slab has
  three nails. The hammer sweeps across all three: where it is when you
  strike picks the nail. The fight is won when any nail is driven home (the
  boss explodes into pieces and its hammer is yours) and lost when a nail
  snaps or is torn out (the run ends). Fights are made of phases:
  - **Target**: one nail glows; after every hit another (random) nail glows.
    Hitting a nail that isn't glowing bends it, as an off-centre blow.
  - **Rising**: the boss pulls the glowing nail up, faster and faster. The
    hammer stays over it and every tap drives it; no timing, just speed. If
    it comes all the way out, the fight is lost.
  - **Pattern**: the nails flash in an order; hit them in that order and a
    longer pattern flashes. A wrong nail bends.
  Rarer bosses cycle two or three phases.
- **Six bosses**, each with its own material and hammer:

  | Boss | Material | Chance | Phases |
  | --- | --- | --- | --- |
  | Ancient Treant | Heartwood | 1 in 1,000,000 | Pattern |
  | Stone Golem | Golem Stone | 1 in 2,500,000 | Rising |
  | Iron Guardian | Guardian Iron | 1 in 5,000,000 | Target, Rising |
  | Crystal Serpent | Serpent Crystal | 1 in 10,000,000 | Pattern, Target |
  | Scale Dragon | Dragonscale | 1 in 25,000,000 | Target, Pattern |
  | Obsidian Titan | Titan Obsidian | 1 in 100,000,000 | Target, Rising, Pattern |

- **Studio**: press Play, then summon a boss from the **QA** tab on the
  left edge, or type `/boss dragon` in the chat (`/hammer dragonscale`,
  `/hammers`, `/material ruby`, `/level 25`, `/coins 5000`, `/resetdata`,
  `/tutorial`).
  - *Fix:* the place never said which chat it uses, and Rojo's default is
    the legacy chat, where `/` commands never reach the server. The project
    now sets `TextChatService.ChatVersion` to TextChatService, the server
    also listens to `Player.Chatted`, and the QA tab needs no chat at all.
    Each command answers with a notice (a boss whose model didn't load says
    why).
- **A hammer against its own rarity** (`Run.ease`,
  `Config.EASE_MIN_STRIKES`): now that hardness follows rarity, a hammer
  from a 1-in-X material drives a commoner nail more easily by its strength
  alone, but never in fewer than eight perfect hits with no combo (three at
  a full combo). Nails as rare as X or rarer are driven by its strength
  alone. (Before the ladder went, this was an extra ease on commoner nails,
  as below.)
  - *Later request:* "remove the ability to break through materials if
    they can be nailed in 3 perfect hits. also, lessen the buff to breaking
    materials below the hammer rarity, they should still take time to be
    nailed in". The break-through is gone: a strike finishes at most the
    nail it hit, so `Config.BREAK_THROUGH_*`, `Run.breaksThrough` and
    `StrikeOutcome.brokeThrough` were removed. The ease was cut from four
    perfect hits a decade commoner (twice as deep each decade beyond, with
    no floor) to fifteen, 1.4 times as deep each decade beyond, floored at
    eight. *Call:* eight is what the starter needs on its first nail, so
    no nail ever goes down faster than the opening one.
  - *Call, since dropped:* easy nails didn't count toward how hard the
    next nails were (`Run.hardLevel`). With no run level that is moot.
  - *Later request:* "right now, it is too easy to nail in rare materials
    even with a low rarity hammer. make it such that rarer materials have a
    tighter window to hit, and even tighter if the hammer the player has is
    below that rarity, scaling by how far the rarity is away". The perfect
    and good windows now shrink by 0.88 for each decade of the material's
    rarity (`Config.WINDOW_PER_DECADE`, in `Materials.nail`), and by a
    further 0.7 for each decade the material is rarer than the hammer
    (`Config.WINDOW_PER_GAP`, in `Run.windowMult`), never under 0.12 of the
    full width (`Config.WINDOW_MIN`). Nails as common as the hammer or
    commoner get only their material's narrowing. For the starter: steel
    0.62, gold 0.42, sapphire 0.31, a 1-in-1000 material 0.23, and the
    floor from about 1 in 25,000 on. A 1-in-1000 hammer keeps 0.68 on its
    own material and 0.42 one decade past it. *Call:* a boss's nail keeps
    the full window, since boss fights have their own timing (bosses are
    off for now). *Call:* the contact zone, where a hit counts at all, is
    the hammer face and nail head and does not shrink, so a tight window
    turns perfects into goods and goods into glancing hits, not into
    misses.
  - *Later request:* "does combo increase the perfect/hit window? if so,
    remove it". The combo bar and streak never did. A Frenzy did: the few
    hammers with it go into one every 30 combo hits, and it made the
    windows 1.3 times wider while it lasted. That is gone
    (`Config.FRENZY_WINDOW` removed); a frenzy still gives its stronger
    strikes and extra luck. Only power, True Aim and the material set the
    windows now.
  - *Later request:* "it is still too easy to get high rarity materials
    with a low rarity hammer, make the difficulty scaling much higher if
    you are using a lower rarity hammer than the material you are nailing
    on". For each decade a material is rarer than the hammer
    (`Run.gap`, continuous, so half a decade counts half): the windows now
    shrink by 0.5 instead of 0.7 (`Config.WINDOW_PER_GAP`), with the floor
    lowered to 0.1 (`Config.WINDOW_MIN`); each hit drives only 0.4 as deep
    (`Config.DEPTH_PER_GAP`, so a decade past takes 2.5 times the hits, two
    6.25 times); and a glancing hit bends the nail 1.6 times as far
    (`Config.BEND_PER_GAP`). Perfect strikes the starter needs with no
    combo went from balsa 8, steel 9, gold 10, sapphire 12, topaz 15 to
    balsa 10, steel 17, gold 39, sapphire 83, topaz 190. *Call:* the gap
    is still measured from the hammer's own rarity, so the starter (1 in
    1) pays a little on the commonest materials too; nails as common as
    the hammer or commoner, and bosses, pay nothing. *Call:* all three
    levers at once, since the windows alone were not enough: more hits
    means more chances at the three glancing hits that snap a nail.
  - *Later request:* "make it such that the hammer moves faster if the
    rarity of the material is higher as well, up to a cap", then "they
    should depend on your hammer, if the hammer is equal or higher rarity
    than the material, this penalty doesnt apply, otherwise it gets
    faster, scaling with how far the material rarity is from the hammer".
    A nail as common as the hammer, or commoner, sways at the base speed.
    Past the hammer's rarity the sway is 0.15 faster for each decade past
    it (`Config.SWAY_PER_GAP`, `Run.gapSway`, `Run.swayBase`): one decade
    x1.15, two x1.3, three x1.45, capped at x1.5 from about 3.3 decades
    (`Config.SWAY_MAX`). For the starter (1 in 1): steel (1 in 10) x1.15,
    gold (1 in 60) about x1.27, a 1-in-1,000 material x1.45. The combo's speed-up (up to
    x1.5) multiplies on top, so the fastest swing is 2.25 times the base.
    The run keeps its hammer's rarity (`RunState.rank`, and a `Rank`
    attribute on the bench for other players' views) so the sway can
    slow back to the right speed when the combo runs dry. *Call:* a boss
    fight keeps its own timing (bosses are off for now). *Call:* half a
    decade counts half, as for the other gap penalties.
  - *Later request:* "make the speed cap higher, around x3 speed and
    scaling higher, such that at double the rarity, the hammer swings at
    x3 speed". The sway now gains 2 for each doubling of the hammer's
    rarity (`Config.SWAY_PER_DOUBLING`, log2 of how many times rarer the
    nail is), capped at x3 (`Config.SWAY_MAX`). Under a 1-in-1,000 hammer:
    1 in 1,100 about x1.3, 1 in 1,400 about x2, 1 in 2,000 and rarer x3.
    This replaces the 0.15-per-decade rule above. *Call:* "double the
    rarity" read as twice the N in "1 in N", not twice the tier or the
    decades. The combo's speed-up still multiplies on top, so the fastest
    swing is 4.5 times the base.
  - *Later request:* "this speed penalty dosent apply to rarities below
    10". A nail commoner than 1 in 10 never speeds the sway up
    (`Config.SWAY_FROM`). *Call:* for a hammer commoner than 1 in 10 the
    gap is counted from 1 in 10, not from the hammer, so the speed rises
    smoothly past it instead of jumping: under the 1-in-1 starter, 1 in 9
    x1, 1 in 14 about x2, 1 in 20 and rarer x3.
  - *Later request:* "scale the speed sway increase such that it is x3 at
    4 times the rarity instead of just 2 times". The sway now gains 1 for
    each doubling (`Config.SWAY_PER_DOUBLING`), still capped at x3: under a
    1-in-1,000 hammer, 1 in 2,000 x2, 1 in 4,000 and rarer x3; under the
    starter (counted from 1 in 10), 1 in 20 x2, 1 in 40 x3.
  - *Later request:* "for sway speed, make it such that they do it per
    rarity instead. for example, a common hammer encountering an uncommon
    will speed up to x2, rare x2.5, and epic x3, and vice versa for the
    rest". The sway now goes by rarity tier (`Config.RARITIES`): a nail one
    tier above the hammer's sways faster by `Config.SWAY_BY_TIERS`
    (`Run.tierSway`); the hammer's tier is its material's
    (`Materials.rarityOf(rank)`). This replaces the doubling rule and the
    1-in-10 floor above: a Common nail is never above any hammer's tier,
    so it never speeds up. Then, as corrected: "for a common, uncommon
    x1.5, rare x2, epic x2.5, legendary x3, and it caps at x3": one tier
    above x1.5, two x2, three x2.5, four or more x3. Then lowered: "one
    above x1.25, two x1.5, three x1.75, four or more x2"
    (`Config.SWAY_BY_TIERS = { 1.25, 1.5, 1.75, 2 }`).
  - *Later request:* "remove the speed penalty that applies to higher
    rarity materials". The hammer now sways at the same base speed over
    every material, whatever its rarity against the hammer's
    (`Run.swayBase` is just the nail's period); `Config.SWAY_BY_TIERS`
    and `Run.tierSway` are gone, and so is the run's record of its
    hammer's rarity (`RunState.rank`, the bench's `Rank` attribute),
    which only served the sway. The combo still speeds the sway up (up to
    `Config.COMBO_SWAY_MAX`). *Call:* the other penalties past the
    hammer's rarity stay as they were: narrower timing windows, shallower
    hits and bigger bends.
  - *Call:* luck reaches toward the hammer's own rarity quickly at first:
    after n breaks it is at least (X / 2)^(n / 20) (`Config.LUCK_REACH`).
  - *Later request:* "luck scaling should also be nerfed. at 1 in x, it
    should take going through quite a few to reach a material above x, and
    it should get more difficult as x increases. the early progression
    should still be as fast". *Call:* that fast climb now stops at a knee
    short of the hammer's rarity, X / (8 * log10(X)^1.3), and past it luck
    climbs only as the knee times (luck / knee)^0.35 (`Config.LUCK_KNEE`,
    `Run.luckKnee`). The climb up to the knee is exactly as fast as before,
    and no hammer ever climbs slower than a plain one, so the starter's run
    is unchanged. Average materials before the first one rarer than the
    hammer (`tools/luck.py`), before and after: 1 in 100, 7.6 to 12;
    1 in 1,000, 15 to 26; 1 in 10,000, 19 to 50; 1 in 100,000, 20 to 79;
    1 in 1,000,000, 24 to 213. (A plain hammer needs 13, 41, 131, 415 and
    1,981.)
  - *Later request:* "make it such that the luck curve almost guarantees a
    material above its rarity at around 30 slabs in, there should be a pity
    system that does this as well if it dosent happen, no need to let the
    player know about the pity system". *Call:* this replaces the knee and
    the reach above. Luck now ramps toward the commonest material rarer
    than the hammer (`Materials.rarerThan`): after n slabs it is at least
    that material's chance times (n / 30)^6 (`Config.LUCK_GUARANTEE_AT`,
    `Config.LUCK_RAMP_EXP`), so it is slow at first and reaches the rarer
    material at slab 30; past that it keeps climbing by the hammer's luck
    per slab. A plain hammer's climb (1 per slab) is still the floor, so
    commoner hammers find rarer materials sooner. The hidden pity: after 29
    slabs in a row with nothing rarer than the hammer, the 30th is rolled
    with at least that rarer material's luck (`Config.LUCK_PITY_AT`,
    `RunState.sinceRarer`), so it can still land on something rarer again.
    Nothing in the UI mentions it. Chance of one rarer than the hammer by
    slab 10 / 20 / 29 (`tools/luck.py`): 1 in 1,000, 23% / 67% / 99%;
    1 in 10,000, 4% / 25% / 98%; 1 in 100,000, 1% / 20% / 98%;
    1 in 1,000,000, 0% / 19% / 98%; with the pity, 100% by slab 30. For
    1 in 100 and commoner hammers the plain climb gets there first (80% by
    slab 10).
  - *Later request:* "With the crafting system, you should also bring back
    the old luck scaling and remove the pity system for rarer materials.
    Current luck should also be shown during a run". The knee above is back
    exactly as it was (`Config.LUCK_REACH`, `LUCK_KNEE`, `LUCK_PAST_KNEE`,
    `Run.luckKnee`); the 30-slab ramp, `Materials.rarerThan`,
    `RunState.sinceRarer` and `Config.LUCK_PITY_AT` are removed. The HUD
    shows the run's luck under the materials tally, top left: a clover and
    the multiplier (x1.4 under ten, then whole numbers), updated every
    frame from `Run.luck`, so a frenzy's boost shows as it happens. (With
    crafting removed later, the tally above it counts hammers again; the
    knee, the missing pity and the luck display all stayed.)
- **Crafting** (`Logic/Crafting.luau`, the Hammers tab's Crafting page;
  removed later, see the last bullet here).
  Every hammer but the starter has a recipe built from the catalogue, so a
  new material gets one without anything written by hand:
  - its own material: 2 for Common to Rare, 1 from Epic up
    (`Config.CRAFT_OWN`);
  - a partner: the nearest commoner material of about a third to an eighth
    of its rarity (another family counts as further), 1 for an Uncommon up
    to 8 for a Transcendent (`Config.CRAFT_PARTNER`);
  - any materials of the rarity below: 4, 8, 12, 20, 30, 40 for Uncommon
    to Cosmic (`Config.CRAFT_TIER`; the Transcendents take 6 of the three
    Cosmics). Materials the recipe names don't count toward it;
  - lower hammers, used up: one from Rare and Epic, two from Legendary and
    Mythic, three from Cosmic up (`Config.CRAFT_HAMMERS`), the nearest
    kinds about 6, 30 and 150 times commoner.
  For example: Balsa Hammer, 2 Balsa. Steel Hammer, 2 Steel, 1 Balsa and 4
  any Common. Topaz Hammer, 1 Topaz, 2 Jade, 12 any Rare and an Emerald
  Hammer. Soulsteel Hammer, 1 Soulsteel, 5 Mithril, 30 any Legendary, an
  Enchanted Ore Hammer and a Circuit Alloy Hammer.
  - *Call:* a recipe that takes hammers never uses your equipped one, and
    uses plain ones before starred ones (lowest level first); a starred
    hammer is only used when no plain copy is left. "Any of a rarity" is
    paid from the commonest of that rarity first.
  - *Call:* the server checks everything again (`Craft` remote, rate
    limited); the rack must have room once the used hammers are gone.
  - The Crafting page: the cards mark how many of each you own and show
    Craft when the stash covers the recipe; picking one turns the left
    panel into its recipe (have / need per row, green or red) with the
    Craft button. The Materials page shows how many of each you hold.
    Run Complete features the rarest hammer the run made craftable under a
    CRAFTABLE! ribbon (else the one you swung) and counts the materials
    gathered; the "!" on the Hammers tab also marks newly craftable kinds.
  - The Cosmic and Transcendent recipes take boss materials, so while
    bosses are off they can't be crafted.
  - Studio: `/materials N` (and the QA panel's +20 materials) adds N of
    every material.
  - *Later request:* "Make a system where you can choose to double the
    chances of all materials in a certain crafting recipe from appearing.
    Only one recipe can be selected with this boost at once". The recipe
    panel has a Boost x2 button; pressing it on another recipe moves the
    boost there, pressing it on the boosted one takes it off
    (`Profile.boost`, the `Boost` remote). The boosted recipe's card is
    marked x2 and its rows read "Topaz  x2"; during a run a line under the
    luck reads "x2 Topaz, Jade".
    - *Call:* the boost covers the materials the recipe names (its own and
      its partner, `Crafting.boostMaterials`), not "any of a rarity",
      which would be a whole tier.
    - *Call:* "double the chances" doubles the odds (`Materials.roll`
      with a boost): a rare material comes up twice as often; one that
      already comes up most of the time can't double, so 2 in 3 becomes
      4 in 5. Every other material gives up the same share of its chance
      to make room, so the odds still add up to one, and a material
      commoner than the run's luck still never comes up.
    - *Call:* a run keeps the boost it started with (`RunState.boost`), so
      the client's rolled-ahead queue agrees with the server's; a change
      applies from the next run.
  - *Later request:* "also, remove the crafting system, use the old system
    where you can get hammers directly from materials". Crafting is gone
    and the drops are back as they were before it: each material broken
    gives its hammer, a duplicate of a kind you own sells on sight unless
    the auto-sell switch is off (`Profile.autoSell`, the `SetAutoSell`
    remote, on by default), a full rack sells the drop, Run Complete lists
    the run's hammers again and the HUD's tally top left counts hammers.
    Removed: `Logic/Crafting.luau` and its spec, the `Craft` remote, the
    Crafting page, the CRAFTABLE! ribbon, `Config.CRAFT_*`, `/materials N`
    and the QA panel's +20 materials.
    - *Call:* the recipe boost goes with it (`Profile.boost`, the `Boost`
      remote, `RunState.boost`, the boosted `Materials.roll` and the HUD's
      "x2 ..." line), since it doubled the materials of a recipe.
    - *Call:* the luck changes asked for with crafting stay: the knee, no
      pity, and the luck shown under the tally during a run. The sway
      change asked for after it (every material sways alike) stays too.
    - *Call:* materials gathered while crafting was in are dropped from
      saved profiles (`Profile.materials` is no longer read) and give
      nothing back; turning a stash into hammers could fill a rack many
      times over. Profiles saved without the auto-sell switch get it on.
- **The plaza** (later request: "make a place players can walk around in
  outside of their courtyard. When leaving their workspace, fade to black
  and fade back in to allow the player to walk around freely. They can
  access the menu while walking around too, and carry their equipped
  hammer", with a picture of a stone market square). A walled square with a
  gold hammer statue on a stepped plinth in a ring, six workshop stalls
  (red tile roofs, an owner's name board, forge, anvil, planks and a nail),
  lamps, benches and planters, a gated north wall, steps down to the south,
  and cliffs, waterfalls and green and blossom trees round it. The layout is
  pure data (`Shared/PlazaLayout.luau`, a spec checks no two solid pieces
  overlap and that every glow is round); `Server.Systems.Plaza` builds it
  and moves players (`Travel` remote). The menu's **Plaza** button (bottom
  right) fades to black, puts the character on its feet in the square and
  fades back in; **Workshop** (where STRIKE sits) or the door of your own
  stall takes you back the same way.
  - *Call:* the square is built once, far behind the benches (plaza origin
    0, 0, 900), and is shared by everyone in the server, so players meet
    there. Stall *i* belongs to bench *i* for the first six benches: your
    name is on its board, you come out in front of it, and only you see its
    door prompt. Players on benches 7 to 12 come out at the top of the
    steps and go home with the Workshop button.
  - *Call:* the player's `Where` attribute ("bench" or "plaza") is the one
    source of truth. A run or training only starts from the bench (the
    server refuses otherwise). Outside, STRIKE gives way to Workshop;
    pressing Train on the Training page walks you home first and then
    starts it. Dying or respawning always puts you back on your bench.
  - *Call:* the equipped hammer is carried slung across the back at half
    size (every client draws everyone's from their bench's hammer), and is
    hidden from your own view in first person.
  - *Call:* outside, the camera is Roblox's own follow camera (touch
    controls on, the bench's depth of field and its even "courtyard" light
    off); the bench camera and light come back on the way home.
- **The plaza, rebuilt in meshes** (later requests: "Could you use meshy to
  make the map instead?", then "I added credits, make models for every
  required prop. For the rest, follow as closely as possible to the
  reference, and make textures just like the player workspace"). The props
  are Meshy models; the rest (ground, ring, stalls, gate, walls, cliffs,
  water) is built in `tools/plaza/build.py` with the workshop's kit and
  wears the workshop's texture atlas, the same one the courtyard uses.
  - *Call:* Meshy made 20 props, one text prompt each
    (`tools/plaza/meshy_prompts.json`, text-to-3d, PBR): the hammer statue,
    lamp post, hanging lantern, bench, banner pole, wall banner, green,
    blossom and pine trees, bush, flower bed, forge, anvil, plank pile, big
    hammer, crate, barrel, tool rack, sign board and workbench. Three were
    made twice: the lamp post (chunkier), the wall banner (taller) and the
    barrel (the first lay on its side). That is 23 models at 15 credits,
    345 credits in all. A whole map from Meshy would be one lumpy mesh that
    players can't walk through cleanly, so Meshy makes the props only.
  - *Call:* `tools/plaza/meshy_props.py` keeps Meshy's mesh, UVs and maps.
    It sizes each prop in studs (the statue 15 tall at 1.45 scale on its
    plinth, lamps 11, trees 17 to 19, benches 7 long), stands it on its
    foot facing +Z, and splits the maps into Roblox's Color, Normal,
    Roughness and Metalness (1024 square). The sign board is flattened to a
    board 0.9 deep. Each prop is a MeshPart wearing its own
    SurfaceAppearance (`assets/plaza`, built into
    `ReplicatedStorage.PlazaLooks`).
  - *Call:* the layout follows the reference: six L-roofed stalls, three a
    side, open to the south and toward the middle; the ring with the
    statue, flower beds and banner poles; lawns with trees, benches and
    lamps either side of the north road; a gatehouse with two towers;
    jagged stone cliffs in three grassed tiers with trees and two
    waterfalls each side; and a ramp down to a blossom meadow in the south.
  - *Call:* what players walk on and bump into is still plain parts,
    built first, so the plaza works before (or without) the meshes:
    `Shared.PlazaData` lists them, and each says which meshes cover it.
    `Server.Systems.PlazaAsset` loads the two models (environment
    132994968396884, props 130896440495249), undoes the importer's turn
    (`Server.Util.ImportFit`), places the meshes, clones each prop to its
    193 spots, and then hides the parts those meshes cover. The meshes are
    never collided with. If a model can't load, its plain parts stay, and
    `Workspace.Plaza` says why (`EnvMeshError` / `PropMeshError`).
  - *Call:* glow stays round. Lamp and lantern globes get a Neon ball with
    a light. The forge's coals get a small ember ball, a light and slow
    sparks. The statue has a light over its head and gold twinkles, which
    face the camera. The chunky lamp's glass panes are painted warm in its
    own texture and don't glow.
  - *Call:* you come out 2 studs outside your stall's side door, facing the
    middle; benches without a stall come out on the road at the top of the
    ramp.
- **The plaza, from the asset sheets** (later request: "use these textures
  and props. match it completely to the reference, including the walls,
  lights, small details, everything", with two sheets of textures and
  props, kept in `tools/plaza/reference/`). This replaces the Meshy props
  above.
  - *Call:* the textures are cut from the two sheets into one plaza atlas
    (`tools/plaza/plaza_skin.py`, `atlas.png`): cobbles, slabs, wall and
    mossy brick, stone blocks, moss, stair treads, red roof tiles, planks,
    timber, boards, red brick, metal, rust, bark, leaves, grass, soil,
    cloth for the banners and a plain white cell for tinted pieces. Every
    mesh in the square, props included, wears it. A face picks its cell by
    the direction of its colour (a darker shade of a cell's key colour
    wears the same cell, darker); any other colour wears the white cell,
    tinted.
  - *Call:* the stone cells are graded paler and greyer than the sheet
    (30% of their colour taken out, lifted toward white), because the
    reference square reads as pale mauve stone and the raw cells drew it
    pink and dark. Two key colours were nudged so no two cells can be
    confused: metal (`#66546e`) and stone blocks (`#b99aab`).
  - *Call:* the props are modelled here with the workshop's kit after the
    sheets, not by Meshy (the standing rule: Meshy only when asked):
    `tools/plaza/kit_props.py`, 45 props, about 35,000 triangles in all.
    Among them: the hammer statue, lamp post, hanging lamp, small, hanging
    and pillar lanterns, banner pole and wall banner, bench, green, blossom
    and pine trees made of leaf cubes, bushes, hedge, grass tufts, flowers,
    rocks, a planter, the forge, anvil, bellows, coal (crate, bucket,
    pile, embers), plank pile, big hammer, crates, barrel, chest, sack,
    bucket, tool rack, workbench, shelf, log rack, gold, gem and stone
    ore, the name board, a signpost and a pillar.
  - *Call:* the square itself (`tools/plaza/build.py`) follows the
    reference closer: a cobbled field with slab roads and studded curbs; a
    slab band round the ring with two rows of studs; three stepped tiers
    under the statue, which leans its hammer as in the picture; four
    curved plank planters with bushes; each stall with a stone back wall,
    low walls with timber caps, posts, beams and knee braces, tile roofs
    with ridge caps, a forge with its bellows and coal, an anvil, crates,
    barrels, a chest, tool rack, workbench, shelf, logs, ore, sacks, a big
    hammer, lanterns on the beams and a hanging lamp at the door, and
    fences with stone end posts; lawns with hedges, flowers and tufts; a
    gatehouse with a stone arch, a gabled roof, crenellated walls, towers
    with slit windows and banners; mossy cliff tiers with waterfalls; a
    ramp down past pillar lanterns and fences to the meadow and a
    signpost. Six meshes plus the stalls, about 70,000 triangles; 440
    colliders, 234 lights, 454 props.
  - *Call:* glow is still round: lamp and lantern globes are Neon balls
    with lights, the forge has an ember ball, a light and sparks; one
    violet lantern sits on the west cliff, as in the picture.
  - *Call:* the old Meshy pipeline for the plaza is gone
    (`meshy_props.py`, its prompts, `assets/plaza` and
    `ReplicatedStorage.PlazaLooks`); git keeps it. `upload.py` now sends
    the atlas image and the two models, and `Server.Systems.PlazaAsset`
    sets each mesh's `TextureID` to the atlas. Uploaded: atlas
    79720827187155, environment 78485792587907, props 96412885485997.
- **The plaza, bigger, walled in and lit like the workshops** (later
  requests: "make the map much bigger, and the mountains bigger to the
  point where you cant see out or go out, and make it have fog and have
  the same shaders/effects as the player workspaces"; "also, alot of the
  tiles/floor/details have textures that you can see it loop, which causes
  the grid to become obvious. make variation to make it alot more
  natural"; "the lights should be light tiles across the ring instead of
  dots"; then "detail everything in the map much much more, referencing
  the reference" and "this includes the waterfall, the fences, everything
  that you missed").
  - *Call:* the environment gets an atlas of its own
    (`tools/plaza/atlas_env.png`); the props keep `atlas.png`, unchanged.
    Its stone (cobbles, slabs, wall stone, mossy brick) is drawn stone by
    stone in each sheet swatch's colours (`tools/plaza/synth.py`), each
    tile showing more stones than a swatch did (cobbles every 10.5 studs,
    slabs 14, wall stone 10.5, mossy brick 12), and in two to four
    versions that share their edges: a version keeps the stones its edges
    cut (plain, so they don't stand out where tiles repeat) and lays its
    middle afresh, every stone its own shade, the moss elsewhere. Grass
    (meadow too) is quilted from the swatch with its flowers lifted off
    and strewn afresh in three versions, every 18 studs. Every version is
    brought to its swatch's mean colour, so the look keys still hold.
  - *Call:* each grid cell of a floor or wall picks its version from its
    place (the same for every face in one plane, so coplanar faces still
    continue each other), and broad soft patches, about 23 studs across,
    shade the ground and walls up to 7% lighter or darker and a little
    warmer or cooler, so the cells don't line up into a visible grid.
  - *Call:* the ring's two rows of glowing studs are gone; a glowing tile
    (1.7 studs wide, 3.4 long, 0.05 thick) lies across the slab band in
    every other one of its 72 segments, 36 in all, every third with a
    soft light. (The studs along the road curbs went later; see below.) The light tiles are
    the one exception to "only round things glow" (the tiles are flat
    and lie on the band; the spec checks that they do).
  - *Call:* the map runs about 670 studs north to south: a paved square
    312 studs wide with twelve stalls in four columns of three round the
    ring, a gate north into a valley between tiered cliffs that opens onto
    a lake under waterfalls, a ramp south down to a blossom meadow with a
    pond, and mountains all round, stepped in terraces, high and close
    enough that you can't see past them or climb out. The camera outside
    can't pull back more than 40 studs, so it never rises over them.
  - *Call:* the road studs are gone too. Every walk and lane is edged with
    light stone curbs, and every few studs a flat light tile lies in the
    curb, as the reference's lit path edges do. They count with the ring's
    tiles as the flat exception to "only round things glow".
  - *Call (detail pass):* lawn beds line both sides of every walk, the
    lanes, the foot of the cliffs and the south fence: clipped hedges,
    trees, flower clumps and tufts, each bed with a stone kerb. Benches and
    curved lamps stand at the walk ends; bunting hangs across the walks and
    lanes (a wide version, 20 studs, crosses the valley); planters,
    crates, barrels and sacks sit round the stalls. The fence is new:
    pointed posts, bolted rails, end posts and a stone kerb, along the
    valley, the lake shore and the pond. Grass hangs over every cliff and
    terrace edge in a lip with drips; bushes, rocks and flowers grow on the
    tiers and terraces. Every prop with a collider is placed so nothing
    overlaps (`build.py` checks; it found none).
  - *Call (water):* each fall gets a soft white rod of foam over its lip
    and foam puffs where it lands. In the game the water wears textures
    drawn for it (`tools/plaza/water.py`): white streaks with breaks down
    the falls (two layers sliding at different speeds), flow lines along
    the runs, and foam on the pools under the falls, all slid by the
    client every frame (`Client.Controllers.Plaza`, textures tagged
    `PlazaWater`). Where each fall lands, white spray is thrown up and
    falls back and a slow mist rises (round soft particles). Which way a
    texture slides on a top face is set by how Roblox orients textures
    there; that has not been checked in Studio, so a run could flow the
    wrong way (flip the sign of its `Slide` in `Server.Systems.Plaza`).
  - *Call (the air outside):* the plaza has the bench's look: the same
    Lighting, bloom and grade (default.project.json), with the haze made
    thicker while you're outside (Atmosphere density 0.36, haze 1.6), so
    the mountains fade before their tops, and the bench's far blur pushed
    out past where you walk (in focus to about 68 studs). Motes catch the
    light and lilac haze drifts round you. The light levels that
    `CourtyardMesh` sets (brightness, ambient) are left to it. Everything
    is put back when you go in.
  - *Call:* not done: a baked ambient-occlusion pass for the plaza like
    the workshop's (its meshes are many times larger); Roblox's own
    shadows light it.
- **The plaza, doubled, gardened and turned to its middle** (later
  requests: "the waterfall animations are backward. also, make the plaza
  much more detailed, with more props, decor and walls to make it more
  lively. some parts also dont make sense, like the paths which dont
  connect to anything. there are also still things missing from the
  reference, like the grassy areas. also, some tiles still have obvious
  loops, like the grass tiles with the flowers, and a dirt texture for the
  center of the plaza, could you make the ring around the hammer statue
  animated water too?"; "also, remove the giant hammer  next to the
  nailing block in the plaza"; "make the whole plaza even bigger too,
  about double the current size. compensate with more decor and details";
  "make it such that all the workspaces in the plaza face the center
  instead of all towards one side").
  - *Call (falls):* the falls' two streak layers slide the other way
    (`Slide` -9 and -5 in `Server.Systems.Plaza`), so the water falls
    down. The runs were already right and are unchanged.
  - *Call (the ring):* the ring round the statue is a channel of running
    water, 4.6 studs wide, between two stone kerbs, flowing round
    anticlockwise seen from above in the same textured run water as the
    streams (each segment a box turned to the ring, its texture sliding
    along it; `PlazaLayout` now asks which side of the turned box the
    water runs along). Two slab bridges with parapets and lanterns cross
    it, north and south, where the road does. The light tiles lie across
    both kerbs. Outside it: a cobbled field with benches facing the
    statue, lamps and urns, then the ring road and its curb.
  - *Call (size):* the square is about twice as wide and twice as deep
    as before (612 by 360 studs of paving) and everything round it grew
    to fit: the gate, the valley, the lake, the meadow and the mountain
    ring. Still twelve stalls, now spread over it in two columns a side.
  - *Call (stalls):* every stall is turned to face the centre: the
    eastern ones are the western ones turned half round. The door is the
    gap in the middle of the front fence, the arrival spot just outside
    it, a hanging lamp beside it. The giant hammer by the nailing block
    is gone (the golden statue stays).
  - *Call (paths):* every path leads somewhere: the road from the gate to
    the south entrance, a lane between each side's two stall columns, two
    walks east and west between the stall rows, a path from each door to
    the nearest way, and a round path by the walls that joins them all.
  - *Call (lawns and decor):* the spaces between the paths are lawns,
    about 66, each given a style: parterres (box hedges, a fountain,
    benches), groves (a well or a gazebo under trees), pergolas with
    lavender, orchards, flower beds, fenced dirt yards behind the stalls
    with a gate, verges, wild corners and narrow strips. Low stone walls
    run round the parterres and the round path, with gaps where the paths
    pass; stone arches with lanterns span the walks; bunting crosses the
    walks and lanes; lamps line the road. Fifteen new props
    (`kit_props.py`: a fountain, a well, a gazebo, a pergola, market
    stalls, a cart, a wheelbarrow, hay bales, urns, barrel planters,
    flower pots, a notice board, a double lamp, a trough and wood
    piles). About 8,600 props in all, against 3,700 before.
  - *Call (textures):* the grass tile is plain grass: short blades of the
    swatch's own greens strewn evenly, no flowers baked in, so no flower
    can be seen repeating. The flowers are daisies built as shapes and
    strewn over the lawns, the valley and the meadow (part `Flowers`),
    where no grid shows. Soil and dirt are plain earth in their swatch's
    colour with a soft mottle and fine specks, nothing big enough to be
    seen repeating; the yards use it.
  - *Call:* the props stay separate parts rather than being baked into
    the environment meshes: Roblox draws repeated meshes together, and a
    baked copy of 8,600 props would be far over the mesh size limit.
  - *Call:* nothing overlaps: `build.py` checks every collider, glow,
    light tile and water box (2,248 colliders, 235 glows, 248 light
    tiles, 92 water boxes; it found none), and the spec's piece limit
    went from 2,500 to 3,500 for the bigger map.
- **Leafy plants in the wind** ("redo all decor with leaves in them such
  as the trees, bushes, etc. so they arent just cubes. make the tree
  leaves sway with the wind as well, and vary them in size and different
  variation so they look natural").
  - *Call (leaves):* every leafy prop is rebuilt from leaves instead of
    boxes (`tools/plaza/foliage.py`). A leaf is a small folded, drooping
    blade of four triangles, in one of a few greens, lighter at the
    crown and darker below. Hundreds of them stand out from a dark round
    core, so no gap shows through. Trees have a bark trunk that bends and
    tapers, roots, and branches out to each clump. Pines are tiers of
    needle sprays round a dark cone with a tuft at the top. Blossom trees
    have broader pink leaves. Flowering bushes carry five-petalled white
    or pink flowers with yellow hearts. Hedges, planters, urns, barrel
    planters, flower pots and the pergola's vines are leaves over a
    rounded core. The lavender is stalks of small buds.
  - *Call (variety):* each kind comes in several shapes: four green
    trees (broad, tall and narrow, wide and low, small), four blossom
    trees, three pines, three of each bush and three hedges. Each spot
    picks one from where it stands, so the same spot always gets the
    same plant. Each tree and bush is also grown or shrunk a little:
    trees 0.86 to 1.14 times, pines 0.82 to 1.18, bushes 0.8 to 1.2.
    Hedges keep their size so they still fill their row.
  - *Call (sway):* Roblox can't bend a mesh in a shader, so each leaf
    clump of a tree is its own part that turns about the branch tip it
    hangs from. A pine has two parts, its lower and upper tiers. A bush
    sways whole, about its root. Hedges, pots and planters stay still.
    The server tags these parts `PlazaSway`, with the point each turns
    about and how far it bends in a full gust (about 3 degrees for a
    tree clump, 2 for a bush). `Client.Controllers.Wind` turns the ones
    nearest the camera every frame in one `BulkMoveTo`: up to 700 parts
    within 160 studs, picked twice a second. The wind
    (`Shared.Logic.Wind`, pure and tested) blows one way across the
    plaza. Gusts roll downwind at 16 studs a second, 110 studs apart, so
    neighbours lean together and a gust can be seen crossing a lawn.
    Each plant also swings and flutters at its own pace. The time is the
    server's, so everyone sees the same gust.
  - *Call:* about 3,100 parts sway, and the plaza now has about 10,700
    prop parts in all, against 8,600 before, because trees are split
    into clumps. The leafy props run from 950 triangles (a pine) to
    3,900 (the broad green tree).
- **Unbroken ring water**, and terrain grass tried and removed ("the
  water animation around the circle isnt connected. also, could you make
  grass like this on the grass?", with a picture of Roblox's terrain
  grass).
  - *Why the ring broke up:* its water was 60 straight boxes round a
    circle. Each was as long as its inner edge, so wedge-shaped gaps up to
    half a stud opened at the outer edge and showed the dark bed. Each
    box's flow lines also started afresh, so the lines jumped at every
    joint.
  - *Call (ring water):* the ring's water is now 180 boxes, so the gaps
    at the outer edge are a third as wide (at most 0.16 studs). Each box
    still stops at its inner edge, so none overlaps the next (`build.py`
    still checks). Each box's texture is slid on by the distance round
    the ring to where it starts (a `Phase` attribute, added to the slide
    in `Client.Controllers.Plaza`), so its lines carry on from the last
    box's. The texture's length is set so the lines go round a whole
    number of times (5.95 studs instead of 6), so they also meet where
    the last box joins the first. The bed under the channel is painted
    the water's own blue, so the slivers left at the outer edge read as
    water. A spec checks that each box's lines start where the last
    one's stopped, all the way round.
  - *Call (terrain grass, removed)* ("just use default roblox grass for
    it, it allows for the grass i mentioned"; then "the grass is too
    tall, make it smaller, and match the color of the leaves/grass more";
    "make it shorter, the color of the light colored grass"; then "never
    mind, remove the grass terrain"). For three rounds, Roblox's terrain
    grass was laid just under the lawns, the valley, the lake's shore and
    the meadow so its blades grew up through them. In Studio the blades
    drew far darker than the lawn beside them, and shortening, recolouring
    and taking the lawn's shadow off the ground under them followed. On
    the last request it was all taken out: the terrain fill
    (`Server.Systems.PlazaGrass`, `Shared.Logic.GrassFill`), the grass
    map in `PlazaData`, the Terrain settings in `default.project.json`
    and the lawns' separate shadowless mesh. The plaza is back on the
    environment model from before that split (asset 101898308003488,
    which the build reproduces byte for byte), so nothing was
    re-uploaded.
- **Bench brightness**: the courtyard's even light (white ambient, a stop
  brighter) drew the slab and hammer two to three times brighter than their
  paint, so bright materials washed out to white. While that light is on,
  `Client.Controllers.BenchTone` dims each painted slab and hammer
  (`SurfaceAppearance.Color`) by how bright its colour map is at its bright
  end (`tools/tone.py` measures it into `src/shared/LookTone.luau`): bright
  looks most, every look a little (`Config.BENCH_TONE`).
  - *Call:* the gain (2.6) is an estimate made outside Studio. If the bench
    still looks washed out raise `Config.BENCH_TONE.gain`; if it looks too
    dark lower it. Menus (their own light) and bosses are left as they were.
- **Paint ahead**: a SurfaceAppearance's maps only download when something
  first wears it, so a fresh slab showed its plain colour for a moment.
  `Client.Controllers.TexturePreload` fetched the looks of the materials at
  least 1% likely to be next (at the luck the next nail is rolled with),
  the hammers they drop and the equipped hammer.
  - *Later request:* "the slab textures hasnt been fixed yet, it still
    shows a white material for awhile. make it such that materials are
    queued before they are shown, preparing 5 materials in advance". The
    run now keeps the next five materials rolled ahead of the one on the
    bench (`RunState.upcoming`, `Config.MATERIAL_QUEUE`): a driven nail
    takes the queue's first and one more is rolled onto its end. The
    client fetches each queued slab's maps, and the maps of the hammer it
    drops, as soon as it joins the queue, so each has about five nails'
    time to load. It fetches them by content id
    (`src/shared/LookMaps.luau`, written by `tools/lookmaps.py`, which the
    slab, hammer and boss uploaders now run): handing ContentProvider the
    SurfaceAppearance itself may not have loaded its maps at all, which
    would explain why the earlier preload didn't help (not checked in
    Studio). The slabs a fresh run is likely to open on, and the equipped
    hammer, are fetched when you join. On your own bench the next slab
    also waits, unseen, for its maps (`ContentProvider:GetAssetFetchStatus`)
    before it drops in, but only as long as it can still land before the
    hammer swings.
  - *Call:* each queued material is rolled with the luck the run will have
    when it comes up (one more break for every place in the queue), so the
    climb is exactly as before. Lucky perfects and a frenzy, which add
    luck at a moment, now count toward the material rolled at that moment,
    which comes up five nails later.
  - *Later report:* "the preloading dosent seem to have worked". The
    likeliest reason: downloading a look's images is not the same as the
    look being ready to draw. The engine seems to set up a SurfaceAppearance
    only once a part wearing it is drawn, so the part shows bare until then,
    whatever is in the download cache (not checked in Studio). So every
    look about to be needed is now worn by a warm part: a speck of the slab
    mesh (0.002 studs, 98% clear) one stud in front of the camera, low in
    the left corner, drawn every frame. Warm looks: the slab on the bench,
    the five queued behind it, the hammers they drop, the equipped hammer,
    and the eight likeliest opening slabs. A look no longer wanted keeps its
    speck 30 seconds. The next slab now waits until its images are in
    *and* its speck has been drawn for 0.35 s, still only as long as it can
    land before the hammer swings. *Call:* in case a look still isn't in
    when its slab or hammer appears, the bare mesh now shows the material's
    own colour (`SlabSkin.make`) or the hammer's head and handle colours
    (`HammerModel`), not white; the paint covers it once in.
- **Three off-centre hits snap a nail** (later request: "make it such
  that scoring 3 off centers in a single material causes it to snap"):
  each nail counts its off-centre hits (`RunState.nailOffs`), and the third
  snaps it and ends the run (`Config.OFF_SNAP`), however straight it
  stands. The hit's word reads "Off center 1/3", "2/3" so the snap never
  comes as a surprise. Good and perfect hits don't count; each nail starts
  from none. *Call:* a revive saves the nail from it as from a bend snap,
  and clears its count. Boss fights (off for now) keep their own rules.
- **Boss arenas**: while you fight a boss the courtyard round your bench
  turns its way (`src/shared/BossArena.luau`, built by
  `Client.Controllers.BossArena`): the dragon's fire rises along the walls
  with embers and smoke, the serpent's pink mist rolls in with drifting
  crystal shards, the golem kicks up dust and pebbles, the treant brings
  falling leaves, spores and fireflies, the guardian throws sparks and soot,
  the titan rains ash and dark haze. Each grows as the boss's nail goes
  deeper, flares on its signature move, pulses on its slams, bursts when it
  dies and fades when it goes. Glow comes only from embers, motes and
  sparks (no streaks); every particle faces the camera; nothing crosses the
  line from the camera to the nail. Textures are painted by
  `tools/arena/paint.py` and uploaded by `tools/arena/upload.py`.
- **Bosses switched off for now** (later request: "make it so bosses can't
  appear for now, but keep them in the code"): `Config.BOSSES_ENABLED =
  false`. A boss's material never comes up: a draw that would have landed
  on it lands on the material just below it, so every other material keeps
  its "1 in X" (`Logic/Materials`). The QA `/boss` command says bosses are
  off, `/material` refuses a boss's material, the QA panel hides its boss
  buttons, the server doesn't load the boss models, and the Materials
  collection leaves the six boss materials out (194 cards). All the boss
  code, models, arenas and specs stay; set the flag to true to bring them
  back.
- **Bosses right behind the bench** (later request: "much closer, right in
  front of them"): each boss stands as close as its own fight allows
  (`Shared.Logic.BossSpot`). `tools/bosses/reach.py` poses every boss
  through its landing, idle, signature and flinches and measures how far
  forward it reaches (`src/shared/BossReach.luau`); the boss stands so that
  anything low enough to hit the bench stays 2.2 studs behind the plank and
  anything above it 1.2 studs behind the nails (`Config.BOSS_CLEAR`). The
  guardian now stands 6.2 studs behind the nail, the treant 6.8, the golem
  7.2, the titan 7.9 and the serpent 8.4 (all were at 11). *Call:* the
  dragon stays at 11: its chest and front claws already sit 8.8 studs ahead
  of its centre at rest, so it is as close as it can be without its head
  passing through the plank.
- **The nail to hit, lit whole** (later request: "make the indicators much
  more apparent, highlighting the entire nail"): the marked nail gets a
  Roblox `Highlight` over every piece of it, a bright fill in the boss's
  colour with a pale gold rim, plus a brighter light at its head and the
  old disc under it. A held target is fully lit and breathes (2.2 pulses a
  second) so it stays eye-catching; during a pattern each nail flashes in
  turn, fully lit. The highlight hides behind the hammer like the nail
  itself.

## The always-on bench

Four later requests, in order:

1. "remove runs and luck scaling per run. Players can strike the nail
   anytime. Shift the menu to the left as a sidebar. Bring back crafting
   and its x2 ingredient targetinf, but have this rule: [...] The crafting
   window should also show the hammers the players have the most
   ingredients of first, and ones the player dosent have any ingredients
   of greyed out and in a seperate tab"
2. "Remove training as a system, and remove hammer levels. Instead, make an
   "AUTO" button next to strike. It auto hammers, but only up to a certain
   rarity. This rarity is affected by the quality of your hammer, such that
   with its luck stat, 50% of materials it encounters can be auto hammered"
3. "while auto hammering, combo dosent move. Also, remove the combo needing
   a timer"
4. "Make auto work for 90% of encountered materials that are common
   instead. Also, hammers have an innate luck boost stat now based on its
   quality instead of the previous luck increasing system, such that
   progression between hammers is feasable. Also, the previous crafting
   recipes from before is ok, scrap the request abour making new ones"

And, while this was being built: "Also, failing a nail in will force you
to move to the next material now".

- **No runs.** Each player has one bench (`RunState`), made when their
  profile loads (or on their first strike or sync) and kept for the
  session. There is no Start, no pause button, no End run and no Run
  Complete screen; STRIKE (or a click, Space, A, R2) strikes at any time.
  Walking out to the plaza holds the bench where it is and coming back
  picks it up again (`Run.pause`/`Run.resume`, driven by the `Where`
  attribute). Coins, materials and depth are paid per strike as before.
- **A lost nail moves you on.** A nail that snaps (three off-centre hits,
  or bent too far) is lost: no material from it, the combo, a lucky
  perfect's extra luck and any frenzy end, and the next queued material
  comes up (`loseNail` in `Logic/Run`). Revives refill on every new nail.
  The next nail waits `Config.SNAP_BREATHER` (1.2 s) longer than usual, so
  the snapped stub can be seen: the bench shows the stub, then splits the
  block like a finished one (without the nail popping out) and drops the
  next one in (`LOST_HOLD` in `StationRenderer`).
- **Innate hammer luck.** The luck climb (luck rising with every break) is
  gone. A hammer's Luck stat is the bench's luck on every nail while it's
  equipped, set by how rare the hammer is: a 1-in-*c* hammer has luck
  `c / (8 * max(log10 c, 1)^1.3)` (at least 1), so with it equipped a
  material as rare as the hammer comes up roughly every 8·d^1.3 nails,
  where d is its decades of rarity (`Config.HAMMER_LUCK_NAILS`,
  `HAMMER_LUCK_EXP`). Rusty and Oak have luck 1, Steel 1.3, Gold 3.5,
  Sapphire 10, Aether 2,200, Void 5,300, Nebula 9,900. *Call:* materials
  commoner than the hammer's luck stop coming up (the roll lands on the
  rarest material at or under luck/u), so to farm a common material you
  equip a lesser hammer; equipping rerolls the queue at once. A lucky
  perfect still adds luck on top; *call:* the extra is capped at the
  hammer's own luck, so at most double (`LUCKY_PERFECT_MAX`), and it is
  lost on a miss or a lost nail.
- **AUTO**, beside STRIKE. While it's on, the hammer strikes by itself each
  time it swings right over the head, so every AUTO strike is a Perfect,
  but only on nails as common as its cap: the material nine in ten of the
  hammer's finds are at or under (`Run.autoCap`, `Config.AUTO_SHARE =
  0.9`). Rusty takes nails up to Steel (1 in 10), Gold up to 1 in 33,
  Sapphire up to 1 in 100, Aether up to 1 in 22,000. A rarer nail waits
  for you, and the button says "Your strike!"; otherwise it shows "up to
  1 in N". AUTO strikes don't move the combo, the lucky-perfect luck or a
  frenzy (a double tap still lands). *Call:* AUTO keeps working while you
  browse the menus, but not while you're out in the plaza (the bench is
  held) and never in a boss fight. The client times the strikes
  (`Run.nextCentre`, the closed-form moment the sway crosses the head) and
  the server refuses an AUTO strike on a nail past the cap (`Run.canAuto`).
- **The combo has no timer.** It no longer drains: only a miss or a lost
  nail ends it. The bar under it shows how strong it makes your strikes.
- **Training and hammer levels are gone** (`Logic/Training`, `Levels`, the
  server's Training system and the Training tab are removed). A hammer's
  Power is its template's. Profile v7 drops levels and EXP with no refund
  (*call*: there was nothing to refund them into), drops run history, run
  count and best run, and starts `totalDepth` from the old best depth. The
  leaderstat is now Nails (nails driven, ever), and the Profile tab shows
  Total Depth and Nails Driven in place of Best Depth and Furthest Nail.
  The Hammers grid's Level sort is now a Luck sort.
- **Sidebar.** The bottom tab bar is now a sidebar at the middle of the
  left edge (Work, Hammers, Profile), in the same dark gold-rimmed style
  with the open tab a gold pill. *Call:* it's a short column rather than
  full height, so it keeps clear of Roblox's top-left buttons and a phone's
  thumbstick. The pages sit right of it, their content centred on screen.
  The coin pill stays top right; the combo moved under it.
- **Crafting.** The recipes are the old ones (request 4 withdrew the new
  rule), with the x2 Boost. The Crafting tab lists the hammers you hold
  some of the recipe for, the most held first: every need counts up to
  what it takes, by the copy (`Crafting.progress`, `Crafting.ordered`),
  and each card shows its share ("62%") until it's ready to craft. A new
  No Ingredients tab, where Run History was, lists the hammers you hold
  nothing toward, greyed out, commonest first. The starter, which has no
  recipe, sits last in Crafting.

## Two hundred materials

The user asked for 200 materials "from the references i gave you". The
first 50 stay as they were; 150 more come from the reference sheets (the
blacksmithing and asset sheets, the material and slab references), listed
with their sheet in `tools/catalogue.py`.

- *Call:* the old 50 keep their chances, so nothing a player owns changes
  rarity. The new ones are spread evenly (in log) through their tier on
  round whole numbers no other material uses.
- *Call:* the bosses' six stay the only materials at 1 in 1,000,000 and
  rarer. The new rarest are Mythic (1 in 100,000 to 1,000,000).
- *Call:* still seven families (wood, stone, metal, gem, elemental,
  organic, cosmic); "magical" materials from the sheets go to the family
  their look belongs to (an arcane stone is stone, a mana crystal is gem,
  a void wood is cosmic).
- *Call:* the old ladder (Balsa to Adamantite) stays in order among the
  twenty commonest, so a starter run still climbs it.
- Effects come from family and tier (`tools/write_config.py`): one at Epic,
  a stronger one at Legendary, two at Mythic with a name of their own.
- Each new material gets its own slab recipe (`tools/maps/fam_*.py`) and
  its own hammer design (`tools/hammers/designs_*.py`); the rarer, the more
  one-off the hammer's shape.

## How it is built

- Difficulty comes from the nail's **material** alone, never from how far
  into the run it is (`Materials.nail`, `Config.NAIL`). Every nail sways,
  times and bends the same; a rarer material is harder, growing just as a
  fresh hammer's strike does with rarity, so a fresh hammer takes the same
  number of perfect hits on its own material whatever its rarity (about 12
  with no combo, 5 to 7 at the combo a perfect player builds). Rarer
  materials take more, commoner ones fewer. Coins per mm come from the
  material too.
  - *Later request:* "have you made it such that it is harder to nail in
    materials regardless of rarity based on how many materials you have
    nailed in in a run? if so, remove this". It was: the nail's level in
    the run (the old ten-step ladder and its endless scaling) set hardness,
    sway speed, timing window and bending, so a perfect starter run went
    from 8 hits on the first nail to 318 on the tenth. The ladder
    (`Config.LEVELS`, `ENDLESS_*`, `Materials.level`) is gone. *Call:*
    hardness now follows rarity (`strike(chance) / strike(1)`, strike as
    a fresh hammer from that material has it), otherwise a 1-in-a-million
    nail would be barely harder than balsa. *Call:* coins per mm follow
    the material only, as a run can now go on until it snaps and the
    level's coin scaling grew without end. With the starter, perfect play:
    balsa 8 hits, steel 9, gold 10, sapphire 12, topaz 15.
- The roll is one Pareto draw: the result is the rarest material with
  X ≤ luck / u, u uniform in (0, 1], so P(that material or rarer) = luck / X
  exactly, however many materials there are.
- The server rolls with its own `Random`; the next material is in the run
  state the client gets (it can't change it). The client predicts strikes
  but takes the next material from the server. Boss randomness (which nail
  glows next, the patterns) comes from a seeded generator in the run state,
  so the client predicts it exactly.
- Pure logic in `src/shared/Logic` (Materials, Luck, Run, Boss, Effects,
  Hammers, Training), covered by Lune specs.
- Art, like the courtyard: Python tools build meshes and texture atlases from
  the user's sheets, export FBX and upload them through Open Cloud.
  - `tools/slabs`: one non-repeating top and side image per material, cut
    from the slab sheets and re-synthesised so no tile grid shows.
  - `tools/hammers`: a hammer for every material, modelled after the hammer
    sheets, textured from the slabs.
  - `tools/bosses`: the six bosses. *At the user's request ("Use meshy
    for this") they come from Meshy*: one cleaned view per boss sheet
    (the background cut away, upscaled, and any glowing cracks recoloured
    to the plain surface around them) goes to Meshy image-to-3d with smart
    topology (about 10k triangles, 4k PBR textures, 15 credits each).
    `meshy_import.py` puts each model in boss space, cuts it into the parts
    of a small skeleton (`meshy_rigs.py`), each part keeping a band of its
    neighbour's surface so no hole opens when a joint turns, breaks every
    part into chunks for the death explosion, and refines Meshy's maps
    (sharper colour, added surface detail in the normal map, ambient
    occlusion, roughness variation, an emissive mask for eyes and cores).
    *Call:* rigid parts rather than a skinned mesh, because the game poses
    parts in code and the death blows them apart; a skinned FBX could not
    be checked from here. The earlier hand-built lift golem
    (`boss_golem.py`, `lift.py`) stays in the tree but is not used, and
    so does `bosses.py`: its manifest is the old shape, which `upload.py`
    no longer reads.
  - Lighter bosses (`meshy_bake.py`), after "reduce the poly count as much
    as possible without changing much of how it looks":
    - Meshy's mesh is welded and decimated (quadric) as far as the surface
      stays within 0.035 studs of Meshy's for 95% of it and 0.055 for 99%:
      about 2.8k to 4.5k triangles a boss instead of 10.5k.
    - The low mesh gets new UVs (xatlas) in two to four texture sets of
      1024 (Roblox's largest), about 100 texels a stud, and every texel is
      baked from Meshy's 4k maps at the nearest point of Meshy's surface;
      the normal map is carried over into the low mesh's tangent space.
    - Meshy's colour has a dotted, dashed paint pattern finer than a few
      texels that reads as low resolution. It is blurred out within each UV
      island (never across, so no seams), the larger shapes' contrast is
      put back, and a clean 3D grain of the material (stone, bark, metal,
      crystal, scales) is painted in its place, into colour and normal map.
    - Each glow spot keeps only its largest patch, so moss or rust next to
      an eye no longer lights up.
    - Texture sets are shared out by chunk (every chunk is its own
      MeshPart with its own SurfaceAppearance), so every set holds about
      the same area and the whole boss the same texels a stud. By part, one
      big part (the serpent's coil) had 49 texels a stud and the head 184.
    - In a fight the camera sees a boss from about 23 studs at a ~49 degree
      field of view: about 52 screen pixels a stud at 1080p and 69 at 1440p.
      Four 1024 sets give the big bosses about 80 texels a stud: a little
      sharper than a 1440p screen needs. Roughly 10 to 15 MB of GPU memory a
      boss on screen (an estimate; Roblox picks its own compression).
    - *Call:* triangles are not the cost that matters on Roblox at this
      size; draw calls (one per chunk) and texture memory are. If bosses
      need to be lighter, two sets a boss (about 55 texels a stud, matching
      1080p) halve the memory; kept at four because sharper textures were
      asked for.
  - **Rule from the user:** Meshy is used only when the user asks for it;
    every other model is built here by hand (in code).
  - `tools/hammers/meshy_import.py`: hammers from Meshy, after "redo every
    hammer with meshy, low poly enough for roblox, along with refined
    textures". All 201 at Meshy's price (15 credits each for text-to-3d
    smart topology, `meshy-t2`, with its PBR textures) is about 3000
    credits against the account's 1010, so the user chose a pilot of three
    first (oak, gold, magma: 45 credits, spent as quoted) and to build them
    from text prompts (`tools/hammers/meshy_prompts.json`, one shared style
    line and a line per hammer) rather than from the painted hammers'
    renders.
    - Meshy asked for 3000 triangles; after "use less triangles and a
      smaller pixel mesh" each is decimated here to 1500 (the surface
      stays within 0.02 studs of Meshy's) with maps at 512, unwrapped
      afresh and re-baked from Meshy's 2048 maps (`meshy_bake.py`, as the
      bosses are). Meshy's smallest texture is 2048, so smaller maps are
      made here; future Meshy hammers can be asked for fewer triangles
      directly at the same price.
    - Meshy's hammers come out at any size and sometimes upside down (the
      oak did). The head is found as the thick end of the long axis
      (measured on points spread over the surface: a box head has corners
      only at its ends), turned so its longest way across runs along X,
      scaled to the length of the painted head of the same id, and below
      the head the hammer is stretched or squeezed along the handle so the
      grip ends at the usual 6.6 studs. Its pieces go to the head or the
      handle by where most of each lies, since the game grows the head
      with rarity and keeps the handle.
    - Glow comes from Meshy's own colour: bright spots of the slab's glow
      colour, kept only where round (`round_glow`), at the slab's
      strength. Only magma glows of the three.
    - Each Meshy hammer has a texture set of its own
      (`MeshyHammer_<id>`); `upload.py` puts them in place of the painted
      hammers of the same id (`--meshy-only` sends just these). *Call:*
      the painted hammers' local manifest has moved on since their one
      uploaded model, and they are re-uploaded once the repaint finishes;
      until then `HammerMesh.luau` keeps their uploaded entries and only
      gains the three Meshy hammers, so nothing else changes in the game.
    - *Not checked in Studio;* the images were still in Roblox's review
      when uploaded.
  - *Later requests:* "is it possible to ask meshy to generate a set of
    hammers in one generation?", then "try doing that, and give the
    references i gave for hammers", then "never mind, could you ask meshy
    to generate a set of hammers of different materials with no visual
    guide instead?", then "try to ask it for a set of 20 hammers which is
    unique and distinct, and list all the materials". Three sets, 15
    credits each (balance 920 after them); none is in the game.
    `tools/hammers/meshy_split.py` splits a set into hammers (each piece of
    mesh to the nearest hammer, by k-means over the rows) for
    `meshy_import.py`; sets live in `tools/hammers/meshy/sets/` (not in git).
    - *Set 1, from the reference sheet:* the Stone, Granite, Sandstone and
      Marble cells, labels removed, laid 2 by 2 (image-to-3d). Meshy
      modelled the slabs and hammers well (the sheet's three-block head,
      bolt and collar) but painted all four the same purple stone.
      Dropped when the user moved on.
    - *Set 2, text, four hammers:* birch, copper, ice and emerald, side by
      side. Each material shows mostly on the handle or as an accent
      (three heads are grey iron), and the hidden sides are painted
      inconsistently (the back of the birch handle is banded like the
      emerald's).
    - *Set 3, text, twenty:* asked for 4 rows of 5 of birch, bamboo, cherry
      wood, ebony wood, brick, marble, sandstone, obsidian, moss-covered
      stone, iron, copper, mithril, ice, emerald, sapphire, amethyst,
      topaz, coral, dragon scale and bone. Meshy made 3 rows of 9 (some
      only a handle or a bone, with loose knobs between), mostly wooden
      mallets; about twelve of the twenty materials can be told apart
      (brick, moss stone, birch, bone, ice, iron and gem accents among
      them); each hammer gets about 600 triangles and a small share of one
      2048 texture. *Call:* not imported; one prompt per hammer (the pilot)
      gives far better hammers for the same 15 credits each.
  - *Later request:* "ask meshy to generate 50 hammers of different
    materials, then optimize them, then modify them and their textures such
    that they fit the other 150 hammer materials". Fifty prompts
    (`tools/hammers/meshy_prompts.json`, one material each, spread over the
    kinds, round glow only), one text-to-3d job each (meshy-t2, about 3,000
    triangles, 2k PBR): 750 credits, 170 left.
    - *Call:* seventeen of the fifty are not usable as hammers (no head
      lying across the handle with two striking faces: sceptres, crystal
      spikes, a sword, a paddle, a ball with prongs, heads standing along
      the handle); `meshy_derive.py` lists them in `REJECT` with what is
      wrong, and their materials are derived like the rest rather than
      paid for again. The prompts' shared style line was shortened from
      the pilot's, which may have let more of them stray.
    - *Later request:* "generate 11 more with stricter wording". Eleven of
      the seventeen were made again (165 credits, about 5 left) with a
      stricter style line (`_style_strict`: one horizontal head at the very
      top, a flat striking face at each end, "Not a sceptre, mace, staff,
      spike or sword") and each head described as "a horizontal …"; the
      first attempts are kept in `meshy/_rejected/`. Seven are hammers now
      and are used: amber, amethyst, circuit alloy, emerald, mithril,
      nebula, ruby. *Call:* four still are not and stay derived: black
      hole (a ball on a short stick, which the importer took for the head),
      coral (a spiked ball, a mace), starstone (the head halfway down the
      handle), sunstone (a lantern of stacked boxes). That leaves 43 Meshy
      hammers and 158 derived from them.
    - Optimised by `meshy_import.py` as the pilot was (1,500 triangles,
      512 maps), now keeping more triangles where fewer would lose a part
      (iron's thin shaft vanished at 1,500).
    - *Call:* the other hammers (158 after the regenerations) are made
      from the usable Meshy ones (`tools/hammers/meshy_derive.py`): a base
      of the same kind, glowing alike, with the nearest slab colour,
      spread as evenly as can be; the head reshaped (its length from the painted design, taller or
      flatter, deeper or thinner, bellied or flared) and the handle made
      thicker or thinner, by amounts drawn from the id; the head's main
      material (the colour clusters nearest the base's own slab) repainted
      with the material's slab top, seen from three sides, keeping Meshy's
      shading and edges; slab roughness and metalness; trim and handle
      kept. A glowing material glows in the base's own round spots, or in
      a round gem set in each striking face; nothing else glows.
    - Every hammer is now Meshy's or made from one, so `upload.py` leaves
      the painted hammers out; the hammers are spread over several models
      (`meshy<k>.fbx`, 26 to a file).
    - *Later requests:* "some hammers still have heads that are too big,
      like brick and moonrock and oak, and birch's head looks too thin and
      small. modify them"; "lightning's handle is also too thick, and you
      should also cut off the spires off hammers that have them above
      their heads"; "Make sure every hammer has a distinct head and
      suitable handle". In `meshy_derive.py`:
      - `HEAD_FIX` rescales a base's head from where it meets the handle
        (brick, moonrock and oak smaller and flatter; birch deeper and
        taller), and no head, base or derived, is bigger than `HEAD_SIZE`
        (1.75 studs, the cube root of length x depth x height); a bigger
        one is shrunk toward that.
      - Every grip's half thickness is kept in `GRIP` (0.18 to 0.25 studs);
        `HANDLE_FIX` thins lightning's handle and `NECK_FIX` narrows the
        thick wedge under its head to 0.4 at its top, tapering back to the
        grip.
      - `cut_spire`: a section above the head narrower than `SPIRE_WIDTH`
        of the head that rises more than `SPIRE_RISE` above it is cut off.
      - *Call:* hammers made from the same base each get a different head
        make (`VARIANTS`: long, stout, flared, tapered, barrel, waisted,
        peen, round, square, lopsided), handed out in turn, strong enough
        to tell apart on the contact sheets, on top of their own size.
      - Cutting spires and resizing heads toward the handle left many heads
        off the origin (ten sat wholly below it), and the game poses a
        hammer by its head centre. `recentre` moves every head whose middle
        is more than `CENTRE_TOL` (0.1 studs) off back round the origin and
        stretches the handle so the grip still ends at `GRIP_END`; all 201
        were re-derived and re-uploaded.
  - **Rule from the user:** nothing glows in streaks or cracks. On a boss,
    light comes only from eyes, cores, gems and inset recesses.
    - *Enforced in the painters, not by hand:* a review of the 201 new
      hammer renders still found glowing cracks, veins, traces, runes,
      rings, rays, trails and swirls on about 60 of them, and the slab
      maps had the same in their textures. Two checks now run on
      everything painted. `finish()` (tools/maps/paint.py) measures each
      patch of an emissive map in true surface distance (`round_glow`):
      a round spot, a pool or a broad wash keeps its glow; a long or thin
      patch keeps only the round cores a disc fits in (a planet but not its
      ring, nothing of a crack), and what stops glowing is darkened a
      little so it reads as a vein. The hammer painter also stops every
      thin piece of a hammer from glowing (`thin_pieces`: a ring, ray,
      rod, trail or swirl, measured flat on), apart from the head's own
      body. *Call:* the glowing slab maps are repainted and re-uploaded
      the same way, so a material looks the same on its slab and on its
      hammer.
    - *Second pass:* a review of the repaint still found glowing cracks
      on titanobsidian and magma, lines between constellation stars and
      rays on starstone. The check now judges glow a hair apart as one
      patch (a crack broken into dashes is still a crack), keeps only
      cores at least half a patch's own width across unless the patch is
      a broad pool (16 px across or more, filling its span), then does
      it again for the faint glow. And where a recipe's glow *was* the
      streak it is changed at the source (tools/maps): starstone's star
      is a round bead of light with no rays; constellation's stars are
      round points with unlit veins between them; magma's cracks have
      cooled dark and its heat shows in round vents; titanobsidian's
      seams are unlit and its light is in round beads.
    - *Third pass:* the cosmic slabs still glowed in rings and swirls.
      Eclipsestone's corona ring is now dull unlit gold with only small
      round beads lit; supernova lights its core and the round bloom
      round it, not the shell; galaxy crystal lights its round core,
      bulge and stars, not the arms; voidstone keeps a faint haze and its
      bands are darker and unlit (`tools/maps/fam_cosmic.py`). The four
      are repainted and every changed slab map re-uploaded.
  - Animations (spawn: drop in, land, roar; idle; signature move; flinch on
    each strike; death: explode into bits) are played by the client in code
    on the boss's parts (`BossAnim.luau`, pure and tested; `BossController`
    poses the parts every frame). `tools/bosses/clips` renders offline clips
    of them: the poses come from the same `BossAnim.luau` run through Lune,
    the pieces' flight is a simple simulation in place of Roblox physics.
- UI after the mockups: Hammer Inventory (no Upgrade or Skin buttons, no
  level bar), Run Complete, Training, and the bottom tab bar.

## Building hammers

Five requests, in order:

1. "remove the crafting system. instead, make it a system as such: Players
   can make a hammer with 3 materials: Head Power (depth per hit) / Handle
   Control (sweet spot size) / Socket Luck and Ability. Using the models
   you already have, make a way for hammers to be procedurally created
   based off mix and matching materials. also, add an auto add option to
   auto add the best materials into the hammer. Also, add mutations to
   materials. Usually, each material should specialize in one stat.
   Abilities should also be much more common across materials"
2. "you are allowed to modify/create models for different types of
   handles, heads and sockets, and more textures. remember to texture them
   well"
3. "make the ui like this. make icons that match it. for strike, no need
   to add the 3 strokes" (a luck pill, the sidebar tiles, the coin pill,
   STRIKE and AUTO)
4. "redo the hammer ui to look like this" (the Hammers screen: a list on
   the left, the hammer in the middle, Build/Materials on the right)
5. "this ui is good, but remove the outermost border for the leftmost tab
   and the rightmost tab"

### The rules

- Breaking a material puts it in your stash (`profile.materials`, keyed
  `oak`, or `oak:gilded` when mutated). Crafting, its recipes and the
  recipe boost are gone. *call*: the boost had nothing left to boost, so
  it went with crafting; saved boosts are dropped by the v8 migration.
- A hammer is three stash entries, one per slot: head (Power: depth per
  hit), handle (Control: the sweet spot's size) and socket (Luck, plus the
  socket material's ability). Building uses them up. Any material fits
  any slot.
- Each material specialises in one of power, control, luck or ability.
  It is at full strength in its own slot and gives half
  (`Config.PART_OFF`) elsewhere. *call*: specialties go round a cycle per
  family (`SPECIALTY_CYCLE`), so every family has some of each, unless
  the name says otherwise (`SPECIALTY_OF`: iron is power, gold is luck).
  Boss materials are good everywhere.
- Every material now carries an ability, its family's (`familyAbility`),
  for "much more common". A socket that doesn't specialise in abilities
  works its ability at 60% (`Config.ABILITY_OFF`).
- Mutations: a broken material can come out Polished, Tempered,
  Balanced, Charmed, Runed, Gilded (and rarer), rolled rarest first.
  Each multiplies stats: Tempered power, Balanced control, Charmed luck,
  Runed ability, Polished and Gilded all four.
- Auto Add (`Build.autoAdd`) tries the six slot orders and keeps the
  best-scoring trio the stash can cover.

### The models

- A built hammer is composed on the client from the meshes it already
  had: the head material's hammer head, the handle material's hammer
  handle, moved to sit under that head (or a trimmed handle,
  `HammerTrim_<id>`, when the original's top would poke through), and a
  new socket where they meet.
- Sockets are new models (`tools/hammers/sockets.py`, uploaded as "Nail
  Hammer Sockets"): one shape per material family, each in three pieces.
  The metal fitting is textured in eight metals by the socket material's
  rarity (iron, bronze, silver, gold, rose gold, mithril, starmetal,
  pearl gold). The core wears the socket material's own slab textures.
  Only round pieces glow.
- Mutated parts are tinted with the mutation's colour, and the socket
  gets a few round, camera-facing sparkles.

### The screens

- Hammers screen, after the reference: a back button and a "Hammers"
  banner, the coin pill top right.
  - Left: Owned/All tabs and a scrolling list of hammers with 3D
    thumbnails and stars.
  - Centre: the picked hammer large in a frame, with Power, Control,
    Luck and its Ability.
  - Right: Build/Materials tabs, the Head + Handle + Socket slots, and
    Combine.
  - Tapping a slot opens Materials sorted for that slot; tapping a
    material fills the slot.
  - Once all three slots are filled, the centre shows the hammer you
    would get.
- *call*: Equip and Sell sit on the picked row of the Owned list, as the
  reference has no other place for them.
- *call*: Owned ends with a locked "???" row, as in the reference.
- *call*: All lists every material's own hammer (head, handle and socket
  of one material), shown once you have broken that material, and
  locked before then.
- *call*: Auto Add is a pill under Combine.
- *call*: the bulk sell-by-rarity bar and the favourite stars are gone
  from this screen. Auto-selling duplicate hammers still works as before.
- The left and right panels have no outer rim; only the centre keeps
  its peach rim (request 5).
- HUD: the luck readout is a dark brown, gold-rimmed pill with a clover
  and "LUCK ×N". STRIKE is the same pill with a mouse outline (a finger
  on touch screens), a thin rule and the word, without the three strokes.
  AUTO is a yellow button with dark text. *call*: AUTO goes darker
  yellow with a pale rim while on.
- Sidebar: icon-over-label tiles. The open tile is yellow with a dark
  icon and label; the others are dark with cream ones.
- New icons in the atlas: the head, handle and socket silhouettes, a
  crosshair, a four-point star, a back arrow and the mouse outline.

### STRIKE, AUTO and the icons, again

Requests:

1. "the old strike button was better. also, make much better icons, the
   current icons look weird, like the hammers icon. make the work icon a
   nail"
2. "when auto isnt highlighted, make it have the same background and
   font/color as the strike button"
3. "use the same vector style with one color, and no outlines inside the
   shape"
4. "this is a reference on how they should look like for all icons" (two
   gold stars: rounded, yellow at the top fading to orange, a pale rim
   round the outside, a soft light across the top, no dark outline)
5. "avoid inside outlines" (with a picture of the stacked cubes icon)
6. "make the black parts lighter. also, replace the hammers icon with the
   normal hammer icon" (with a picture of the profile and lock icons)

What changed:

- STRIKE is back to the earlier dark plum glass button with the mouse
  icon and the word (request 1). *call*: the plaza travel button goes
  back to the same glass.
- AUTO while off is the same glass with cream lettering as STRIKE; while
  on it is the gold gradient with dark lettering (request 2). The luck
  readout keeps its brown, gold-rimmed pill.
- The Work tile's icon is a nail (request 1).
- Every drawn icon follows the star reference (requests 3 and 4): one
  colour, a little deeper toward the bottom, a pale rim round the outside
  only, a soft light across the top and a soft shadow under it. Nothing
  is drawn inside a shape (request 5):
  - Parts an icon is built from (a hammer's head and handle, the stacked
    cubes, the clover's leaves) make one silhouette. The rim is worked out
    from that silhouette, so no seam between parts shows.
  - Where parts need telling apart, they differ by tone, not by a line or
    a gap: the cubes' faces are light, mid and deep; the clover's side
    leaves and the crossed hammers' back hammer are a shade deeper; the
    target's rings alternate.
  - Holes (the keyhole, the door, the mouse wheel, the socket's hole) are
    a deeper tone of the icon's own colour, never the background
    (request 6), with no rim round them.
  - The gap under the profile's head was the same deeper tone (request
    6), until the next round took it out (see below).
- How it works: each atlas glyph has two cells. The base cell (fill and
  shadow) is tinted the icon's colour. The rim-and-light cell is tinted a
  lighter shade of it (`Icons.rimOf`), because a tint can only darken.
  So callers pass just the colour.
- The Hammers tile shows the single hammer, not the crossed pair
  (request 6). *call*: the gold rule under the screen headings has the
  same single hammer in its middle, in the icon gold, instead of the
  crossed-hammers picture. The crossed-hammers glyph and picture are
  left out of the atlas.
- *call*: icons on gold and green buttons take the light lettering colour
  with the derived pale rim (the soft shadow keeps them clear of the
  gold). The old dark accents would have darkened the top light.
- *call*: the stars, the luck clover, the Ability spark and the AUTO
  icon use one icon gold, `Forge.ICON_GOLD` (#FFB52E).
- *call*: glyphs nothing uses (train, power, bolt, shield and others)
  and the unused cut-outs are left out of the atlas. They stay in
  `assets/icons`, and the vector icons are still in `IconData`.

### Three tabs, an easier step past your hammer, and the profile icon

Requests:

1. "make a hammers, build and materials tab instead of all in one tab"
2. "reduce the difficulty spike when encountering rarer materials than
   your hammer"
3. "remove the shadow under the head in profile"

The three tabs (request 1). The sidebar now has five tiles: Work,
Hammers, Build, Materials, Profile. Each of the three new pages has the
back button and its own banner (hammer, anvil, cubes).

- **Hammers**: the Owned/All list fills the left two thirds, two rows
  across, with "N / 100 hammers" at the top right. The picked hammer's
  card (preview, Power, Control, Luck, Ability) is on the right. Equip
  and Sell stay on the picked row; the locked "???" row opens Build.
- **Build**: the Head + Handle + Socket slots, Combine and Auto Add on
  the left. In the middle, the hammer you would make. On the right, your
  stash to pick from, best first for the slot being filled.
- **Materials**: your stash, rarest first, five across. On the right, the
  picked material: its slab, rarity and odds, how many you have, what it
  gives as a head, a handle and a socket, its ability, and Use in Build.
- *call*: the Build tab's icon is a new anvil glyph; Materials uses the
  cubes.
- *call*: five tiles a little smaller than the three were (96 high
  instead of 112, icons 50 instead of 56), so the column still clears the
  luck pill above it.
- *call*: the red "!" for newly found parts moves to the Materials tile
  and clears when Materials opens.
- *call*: on Build, the picker moves on to the next empty slot after each
  pick, so three taps fill a hammer. Tapping a slot picks it, and tapping
  the picked slot again takes its part out. With no slot picked (after
  Auto Add), a material goes to the slot it specialises in.
- *call*: until all three slots are filled, the middle card shows what
  each chosen part gives (Power from the head, Control from the handle,
  Luck and Ability from the socket, "–" for the empty ones) under "Your
  new hammer", with a hint to fill the slots instead of a preview.
- *call*: Use in Build on Materials puts the material in its specialty's
  slot (any empty one for an all-rounder) and opens Build. It is greyed
  out when all your copies are already in the slots.
- *call*: your picks stay put when you switch tabs.
- Later request: "add a button to equip hammer in the build tab too right
  after they build a hammer". After Combine, Build's middle card shows the
  hammer just built, tagged "Just built!", with an Equip button over the
  foot of its preview. Once equipped, it reads "Equipped" and greys out.
  - *call*: the card spots the new hammer itself: the server only pushes
    the profile, so the client keeps the rack as it was before Combine
    and the parts it sent, and picks the one new hammer made of them.
  - *call*: the hammer and its Equip stay until the next part goes in a
    slot, or until you leave Build.

The step past your hammer (request 2). A nail rarer than the hammer was
harder at once: one decade past it already halved the timing windows,
took 2.5 times the hits and bent 1.6 times as far, on top of the
material's own hardness. Now the decades past the hammer are eased in
(`Run.past`: past² / (past + 0.5), `Config.GAP_EASE`), and each counts
for less: windows x0.6 (was x0.5), depth x0.5 (was x0.4), bend x1.4 (was
x1.6) per decade so counted.

| Past the hammer | Windows (was) | Hits (was) | Bend (was) |
|---|---|---|---|
| half a decade | x0.88 (x0.71) | x1.19 (x1.58) | x1.09 (x1.26) |
| one decade | x0.71 (x0.5) | x1.59 (x2.5) | x1.25 (x1.6) |
| two decades | x0.44 (x0.25) | x3.0 (x6.25) | x1.71 (x2.56) |
| three decades | x0.27 (x0.125) | x5.9 (x15.6) | x2.38 (x4.1) |

Perfect strikes the starter needs with no combo: balsa 10 → 9, steel
17 → 12, gold 39 → 21, sapphire 83 → 38, topaz 190 → 74.

- *call*: all three penalties are softened and none is dropped. The
  earlier request ("make the difficulty scaling much higher if you are
  using a lower rarity hammer") still holds: far past the hammer, nails
  are still much harder.
- *call*: the ease is smooth, so there is no edge where the difficulty
  jumps. The window floor (`Config.WINDOW_MIN`, 0.1) stays.

The profile icon (request 3). The head now stands clear of the
shoulders with a see-through gap, instead of a deep-toned crescent.
*call*: only the shoulders cast the icon's soft shadow, so no shadow
falls into the gap under the head (a new `shadowFrom` option in
`tools/icons/icons.cjs`).

### Materials too bright or too dark

Request: "some materials are either too bright or too dark, some textures
cant be seen properly".

What was wrong:

- The slab recipes span about 150 times in brightness. Measured as the
  bright end of each colour map (the 90th percentile of linear
  luminance), void is 0.006 and prism 0.9. Under one light, the darkest
  showed no texture and the palest washed out.
- The bench dims each look by its measured brightness
  (`Config.BENCH_TONE`), but only 50 of the 200 slabs and 51 of the 201
  hammers had been measured. The rest got one guessed value, so pale new
  materials were dimmed too little and dark ones too much. Dark looks
  were also always dimmed a little more.
- Menus show the paint as painted, with nothing to correct it.

What changed:

- Each slab's colour map is levelled when painted (`tools/maps/levels.py`,
  called from `tools/slabs/paint_slabs.py`), keeping its hue and pattern:
  - The bright end moves toward 0.3 in log terms. A dark map keeps 0.4 of
    its distance below, a pale one 0.7 of its distance above. So void goes
    from 0.006 to about 0.06, obsidian 0.023 to 0.1, marble 0.84 to 0.63,
    and prism 0.9 to 0.65. Dark still reads darker than pale, but every
    slab now sits between 0.06 and 0.67 (11 times apart, not 150).
  - A pattern too faint to see (bright end under 1.5 times the dark end:
    silver, platinum, quartz, ice, pearl and others) is stretched about
    its middle.
  - Anything that would pass 0.85 rolls off instead of clipping, by the
    brightest channel, so hues hold.
- All 200 slabs are repainted. Only their colour maps changed (the
  normal, roughness, metalness and emissive maps came out byte for byte
  the same), so only the 200 colour maps are re-uploaded.
  Measured afterwards, the slabs run from 0.061 (blackhole) to 0.668
  (origincrystal).
- `Shared.LookMaps` (`tools/lookmaps.py`) is regenerated with the new
  colour map ids, so the preloader fetches the new paint, not the old.
- `tools/tone.py` now measures all 200 slabs and 201 hammers
  (`Shared.LookTone`). No look falls back to the guess.
- *call*: the bench never dims a dark look (`BENCH_TONE.most` 1, was
  0.75). Only looks bright enough to wash out are dimmed.
- *call*: the hammers' paint is not levelled. Its range is much narrower
  (0.05 to 0.88), and the bench now dims each hammer by its own
  measurement. In menus, the palest hammers show as painted.
- Pictures: before and after under the painter's quick-look light
  (`paint.lit`), an offline approximation, not Roblox's lighting.

### No black parts

Request (with a screenshot of a hammer with a black head and a black
grip): "black parts across every single texture should be changed to be
lighter".

What was black: 87 of the 201 hammers' colour maps were more than 5% near
black (linear luminance under 0.012, about sRGB 30): obsidian, void and
titanobsidian heads, and the black grips and iron straps of oak, pine,
heartwood and others. Among the slabs, the dark parts of the dark
materials (blackhole's hole, eclipsestone's disc, titanobsidian's ground)
were still near black after the levelling. The sockets' iron fitting
was dark too.

What changed:

- `tools/maps/levels.py` gains `lift`. Below TOE (linear 0.15, about
  sRGB 108) it raises the luminance along a smooth toe that takes black
  to FLOOR (0.045, about sRGB 60, a dark charcoal) and meets the map,
  unchanged, at TOE. A dark colour keeps its hue: it is scaled up by at
  most 3 and grey makes up the rest. So a black grip turns charcoal,
  near-black violet a dark greyish violet; nothing above TOE changes.
- It runs on every colour map the game draws:
  - slabs, after the levelling (`tools/slabs/paint_slabs.py`);
  - every hammer, Meshy's own and the derived, as
    `tools/hammers/meshy_derive.py` writes them (not in
    `meshy_import.py`: changing that file would throw away the cached
    imports, and redoing them could change the meshes);
  - the socket fittings' colour maps (`tools/hammers/sockets.py`).
- *call*: dark slabs are levelled higher (`DARK_KEEP` 0.3, was 0.4), so
  lifting their blacks doesn't flatten their pattern: in a trial on the
  unlevelled maps, the 0.4 setting with the lift left 30 slabs with less
  than 1.5 times between their dark and bright ends; at 0.3 no dark
  slab lost contrast to the lift. The darkest slab's bright end moves
  from 0.06 to about 0.1.
- The derived hammers' heads are painted from their slab's top face as
  first painted, before levelling, lifting or restyling: the painter keeps
  that colour in `assets/maps/slabs/painted/`, and `meshy_derive.py` reads
  it from there. Which Meshy hammer each derived one is built on, and
  which part of its head is repainted, are chosen by those colours, so
  reading the levelled slabs instead changed 77 hammers' meshes in a
  trial; from `painted/`, every mesh and `out/meshy.json` comes out byte
  for byte as before, and only the colour maps change. The lift (and the
  lighter, calmer step below) is then applied to each finished hammer's
  colour map.
- *call*: the plaza, courtyard and arena textures are left as they are
  (at most 0.1% of each is near black), as are the bosses (switched off)
  and the UI icons (not textures on anything in the world).
- Slabs, hammers and sockets were repainted with the restyle below in
  the same pass and uploaded once; that restyle was then replaced by the
  section after it.

### Painted like the workspace, and calmer

*Replaced by the next section: the old textures were preferred. Kept
here as what was tried.*

Requests: "could you make all the textures match the overall style of the
game more? do them like you you did the texture style of the workspace
background", then "for the slabs and hammers"; while that was under way,
"some are too noisy as well" and "redo them in the same style".

What the workspace's textures are like (the plaza and courtyard atlases):
painted, not rendered. Broad patches of soft, bright colour with crisp
edges; light painted along the edges of raised shapes and shade in the
joints; almost no fine grain. The parts wear only that colour, with no
normal, roughness or metal maps, so the light is in the paint. Measured
(CIE L*): their median lightness is about 62, the slabs' was 53 and the
hammers' 37. Grain, measured as the median detail finer than a texel or
two (medians, so a stone's joints don't count but speckle all over does),
is 0.2 to 0.4 for the workspace. Granite was 3.9, fur 3.1, stardust 1.4,
and the hammers were about twice as grainy as the slabs.

What changed (`tools/maps/style.py`, run on every slab, hammer and socket
fitting colour map, before the blacks are lifted):

- calm: the colour is flattened into patches of even colour with crisp
  edges (total-variation smoothing), harder for busy maps, until its
  grain, full size and half size, is the workspace's. Granite's speckle
  becomes soft grey mottling, oak's fine grain lines soften, fur's
  strands calm down.
- glitter: glowing specks a texel or two across (smaller than 9 texels)
  come out of the glow masks. Stardust had about 35,000 of them,
  celestial 28,000, starlight 24,000, sunstone 22,000. Round dots and
  pools keep glowing. Where fewer than 30 dots would be left, only specks
  under 4 texels go (starlight and windcrystal keep a few hundred and a
  few dozen).
- grade: the median lightness moves 70% of the way up to 62, or 20% of
  the way down for pale maps, so marble stays white. Moving up fades
  toward white, so light parts keep their detail, and the lightest are
  softly held under white. Black is painted as dark grey (about L* 32,
  like the workspace's darkest few percent). Colours are a quarter
  stronger, softly capped.
- bands: half the lightness gathers into six soft steps, as painted
  shading does (each step at the middle of what it gathers, so nothing
  darkens overall).
- painted light on slabs: from the normal map, slopes facing the top left
  lighter and those turned away darker; from the picture itself, light
  areas read as raised; and from the normal map's curvature, raised edges
  lit and gaps shaded (brick mortar, basalt's cells, gold's hammered
  dimples). The light is itself flattened, and turned down where it
  would make a slab grainier than the workspace (scales, bark).
- painted light on hammers, whose texture islands lie every which way:
  from the hammer's own shape, baked per texel (`shape_light`). A soft
  light from above the head, light rims along its sharp edges, shade in
  its creases, plus the normal map's curvature. The meshes are untouched:
  every `out/meshy*.fbx` and `out/meshy.json` comes out byte for byte as
  before.
- sockets: the fittings' colour maps (which already carry baked occlusion
  and worn edges) are calmed, graded and banded (`style_plain`).
- The looks wear the paint alone: each slab, hammer and socket fitting
  SurfaceAppearance is its colour map (and its glow mask where it glows)
  with one shared plain matte roughness image (`Look_Matte`, roughness
  0.8). The normal, roughness and metal maps are no longer worn or
  uploaded (`tools/slabs/upload.py`, `tools/hammers/upload.py`,
  `tools/hammers/sockets.py`). `tests/specs/PaintedLooks.spec.luau` checks
  this.
- *call*: no normal or metal maps. With them the light would be counted
  twice (painted, then lit again from the bumps), and polished metal
  would shine where the workspace has none. Metals now read as painted
  metal: lighter, flat-coloured, with lit edges.
- *call*: a Kuwahara filter (a classic "oil paint" filter) was tried
  first and dropped: on top of the flattening it left small blocky
  corners on granite and brick.
- *call*: the patterns keep their size. Dragonscale's and coralscale's
  small scales and fur's strands are still small. Making them bigger
  would mean redrawing those recipes, not restyling them.
- *call*: the plaza, courtyard, arena and bosses are left as they are.
  They are the workspace style already, or switched off.
- Everything is repainted and uploaded once, together with the black lift
  above: the 200 slab colour maps, the glow masks that lost glitter, the
  hammer atlases' colour maps, the socket colours and the matte image.
  `Shared.LookTone` is measured again, and `tools/tone.py` now measures
  the hammers the game wears. Since the switch to the Meshy hammers it
  had been reading the old part-built atlases, so its hammer values did
  not match the hammers on the bench (magma and witchwood read 0.05,
  near black; their repainted colour maps read 0.27 and 0.40).
- *call*: the darkest materials (voidstone, titanobsidian, blackhole,
  obsidian) now read as dark, painted colour rather than black, as the
  workspace's darkest paint does. Dark still reads darker than pale, by
  less: the slabs' bright ends now run 0.25 to 0.63 (they ran 0.06
  to 0.67 before). `tests/specs/Tone.spec.luau` now asks for
  no slab under 0.2 and no hammer under 0.15, and for the palest slab to
  be at least twice the darkest (it asked five times before).
- Pictures: before and after under the painters' quick-look lights
  (`paint.lit`, `hammerlook`), offline approximations, not Roblox's
  lighting. The "after" pictures are drawn matte and without normal
  maps, as the game now wears them.
- Measured after (all 200 slab tops, colour maps as uploaded): the median
  fine grain fell from 0.28 to 0.07 (the grainiest, abyssalscale, 0.45,
  inside the workspace's range), granite from 3.9 to 0.1 and fur from
  3.1 to 0.4; the median lightness rose from L* 53 to 59, and the darkest
  2% of every slab sits at about L* 32 or above. A few scaled and barked
  slabs (abyssalscale, crystalbark, rootwood) carry a little more
  middle-sized detail in their colour map than before: the light the
  normal map used to add in the game is now painted in, and the normal
  map is gone.
- Uploaded: 200 slab colour maps, 83 glow masks, the matte image, 201
  hammer colour maps and 8 socket colour maps (493 images). The meshes
  (the block, hammer and socket FBX files) are unchanged and were not
  sent again. Every look file, `SlabAsset`, `HammerMesh` and `LookMaps`
  were rewritten; each look now preloads two or three images instead of
  four or five.

### The old textures back, lighter and a little calmer

Request: "the old textures were better, but still make them lighter like
now and slightly less noisy".

- The slabs, hammers and sockets wear their full looks again: colour,
  normal, roughness, metal and glow maps, as before the painted restyle.
  The normal, roughness, metal and glow maps are the old ones, unchanged
  and not sent again. `tests/specs/Looks.spec.luau` (was
  `PaintedLooks.spec.luau`) asks for a colour, a normal and a roughness
  map on every look again, and for each slab to have its own roughness.
- Only the colour maps change, in three steps (`tools/maps/style.py`):
  1. a mild smoothing (total-variation denoise), the weakest of a ladder
     of strengths that leaves at most half the map's fine grain, at full
     and half size. *call*: half, for "slightly"; and never smoother than
     the workspace's own grain, which is where the painted restyle went.
  2. a grade: the median lightness pulled 70% of the way up to L* 62 (20%
     of the way down for pale maps, so marble stays white), the spread
     around it kept at 0.9, the brightest values eased under a shoulder,
     and colour 1.1 times as strong (eased under a cap);
  3. the black lift from "No black parts" above.

  Texels that glow keep their colour.
- Measured on the 200 slab tops (colour maps as uploaded, against the
  old ones):
  - fine grain at full size, median 0.29 to 0.13;
  - at half size (about how big a slab shows on screen), 0.44 to 0.28;
  - granite, the grainiest, 4.2 to 0.8;
  - median lightness L* 52 to 59, with the darkest 2% of every slab at
    L* 34 or above.
- Uploaded: 200 slab, 201 hammer and 8 socket colour maps. Every look
  file, `SlabAsset`, `HammerMesh`, `SocketMesh` and `LookMaps` were
  rewritten; the meshes are unchanged.

### AUTO's rim and shadow, the luck pill, no QA buttons

Request: "make the auto border light yellow, and add a shadow like the
strike for the auto button. move the luck tab up, such that it dosent
intersect with the side bar, and is right below the roblox buttons.
remove the qa buttons".

- AUTO's rim is light yellow (#FFE88C, 2 px). It has a drop shadow made
  the same way as STRIKE's (one `dropShadow` helper in `Hud` now draws
  both), which follows the button's size, place, turn and visibility.
- The luck pill sits 8 px under the top bar, at the left, right below
  Roblox's buttons. The sidebar starts lower down, so they no longer
  meet.
- The QA panel is gone (`Client.Controllers.QaPanel` deleted), and so is
  the "Cheat" remote it used. The chat commands are kept for testing in
  Studio (`Systems.Cheats`).

### No slab through the hammer

Request: "also, it seems like a slab is in the hammer in certain cores",
with a screenshot of a grey block where the hammer's head should be.

- Cause, as read from the screenshot (*call*: assumed, not reproduced in
  Studio): when a nail is finished, the plank bursts into two halves and
  the next plank drops from 6 studs straight above the nail. The hammer
  rests 1.25 studs above the nail head, in that path. The new plank and
  nail fall through the head and handle, and the halves' broken ends tip
  up into the head.
- Ruled out first:
  - the socket cores' texture: every core's mapping stays inside the
    slab texture's top face;
  - handle meshes carrying bits of a head: the wide handles draw fine,
    and three (golemstone, stardust, basalt) have only tiny slivers;
  - the texture preloader's specks: tiny, and in a corner;
  - the plaza's carried hammer.
- *call*: keep the burst and the drop as they are, and move the hammer
  instead. From just before the burst (0.15 s) until it lands, the
  hammer is drawn back toward the camera until its back is 0.8 studs in
  front of the plank's front edge. That is 2.6 to 4.0 studs, depending
  on the hammer, 3.2 for the typical one. It also sinks 0.2 studs for
  each stud it comes back, so the head stays in view. It eases out
  (rate 12/s) and back (7/s); a strike while it is away brings it back
  four times as fast.
- *call*: the halves fly toward the camera at no more than 2 (it was 3),
  so they stay behind the drawn-back hammer.
- Picture: before and after, from the bench camera, an offline render.

### One hammer

Request: "make it such that the player only has one main hammer. remove
the hammers tab, and rename the build tab to Hammer with the hammer
icon. Players can add and remove materials into their hammer, which go
back to their inventory when removed. also, show the description of what
abilities do in materials and in the hammer tab".

- The player has one hammer (`profile.hammer`, a head, a handle and a
  socket). The hammer list, the equipped id, favourites and the Hammers
  tab are gone. The sidebar is now Work, Hammer (the hammer icon; it was
  Build), Materials and Profile.
- Putting a material into a slot takes one out of the stash. Taking it
  out ("Remove Head", "Remove Handle", "Remove Socket") puts it back.
  Putting a different material into a filled slot swaps them: the old
  one goes back to the stash. The server checks every change (`Fit`
  remote, rate-limited), as before.
- *call*: an empty slot works as the starter part for that slot (pine
  head, balsa handle, birch socket), so a hammer with nothing in it is
  the starter hammer and a player can never be left without one. The
  empty slot says what it gives: "Empty: …".
- *call*: Auto Add is kept. It pools the stash with what is in the
  hammer and fits the best part for each slot (`Build.autoFit`). It
  leaves a slot empty when nothing beats the starter part there, and says
  so when nothing would change.
- *call*: picking a material in the Hammer tab's list fits it into the
  selected slot, then moves on to the next empty slot. The list marks
  each stat that beats the part in the slot in green.
- Ability descriptions: the hammer card shows the socket's ability name
  and what it does in a line under it ("None" and a hint when the socket
  has none). The Materials card shows "Socket ability: …" and the same
  description for any material that has one.
- *call*: the Materials card's button is "Put in Head" (or Handle or
  Socket, by the material's specialty). It fits the material and opens
  the Hammer tab. When it is already in the hammer it reads "In your
  Head", and the count line shows "(+N in your hammer)".
- *call*: old saves (profile v8 to v9): the equipped hammer (else the
  first one) becomes the hammer. Every other hammer is taken apart and
  its parts go back into the stash, so nothing is lost.
- *call*: hammer selling is gone with the hammer list (`Logic.Selling`,
  scrap values, sell-by-rarity and the confirm order). Coins come only
  from nails.
- *call*: the profile tile shows "Hammer Rarity", the rarity of your
  hammer.
- *call*: the `/hammers` chat command is gone; `/hammer` now sets your
  hammer's parts outright.

### No coins, no plaza button, luck bottom left, no combo bar

Requests: "also, remove the plaza button"; "remove coins as well, and the
coin tabs"; "move the luck tab to the bottom left too"; "the combo's bar
should also be removed".

- The Plaza button at the bench is gone. It was the only way out, so the
  plaza can't be reached now. *call*: its code is kept, switched off by
  having no button, the way the bosses were; the Workshop button still
  shows if a player is somehow out there.
- Coins are gone:
  - nails no longer pay (`Run`, `Materials.nail`, `Config.NAIL`);
  - the profile no longer has `coins`; old saves drop it when they load,
    so no new migration is needed;
  - the "Coins" remote, the leaderboard's Coins column (Nails stays),
    `PlayerData.addCoins` and the `/coins` command are removed;
  - the coin pill shown on every tab is removed.
- *call*: Gilded, the ability that gave more coins, now does what the
  Materials reference says Gilded does: "10% chance to double the
  materials earned from a break". Each old bonus is scaled by 0.2, so the
  commonest Gilded material gives the reference's 10%. Materials whose
  family gives them Gilded get 2% plus 2% per tenfold rarity. The second
  material gets its own mutation roll and doesn't count as another break
  (`Drops.doubles`, `Drops.again`). Two Gilded abilities add up, to at
  most a certain double.
- *call*: the profile card's Coins tile is now "Materials Held": every
  material in your stash plus the parts in your hammer.
- The luck pill sits in the bottom-left corner, level with the bottom row
  and well below the sidebar.
- The bar under the combo count is gone; the count still fades out as
  before.

### The Materials and Hammer tabs, restyled after the references

Requests: "make the material tab look like this. follow extremely
closely, especially the way the background and each box looks" (with a
Materials picture and a "Build a Hammer" picture); "no need for the
hammers/build tab on top of build a hammer"; and a "Select Head
Material" picture, sent twice without words.

- Both tabs are rebuilt on one shared look (`Screens/Kit`): a dark
  brown sheet with a peach rim and a thin dark inner line, raised cards
  with a lighter top, a gold edge and a drop shadow, and sunk wells for
  stat boxes. Pages are laid out in the reference's own pixels and
  scaled to the screen.
- Materials: the header ("Materials", the subtitle and a "N kinds"
  pill), the All / Head / Handle / Socket filters, a search box, a grid
  of four cards a row, and a detail panel on the right. Each card has
  the material, its name, its chance in the rarity colour and its main
  stat. The detail panel has the material on a diamond in its rarity
  colour, the rarity and chance, its slot and specialty tags, its stat,
  its ability with what it does, and what it would give in the other two
  slots.
- Hammer: the "Build a Hammer" panel with no Hammers / Build tabs on
  top. Three slot cards (Head + Handle + Socket) with what each gives,
  a Combine button and Auto Add, and on the right the hammer's name,
  stars, the turning hammer, Power / Control / Luck and the ability with
  what it does.
- Tapping a slot opens the "Select Head Material" popup (or Handle or
  Socket): a grid of what you have for that slot, and a side panel with
  the focused material, its stat in that slot, a line on what it does,
  and Select. Tapping outside or the close button shuts it.
- *call*: the slots are now a draft. Picking materials changes the cards
  and the preview only; Combine makes them your hammer, as one checked
  server request (`Combine`, which replaces `Fit` and `AutoFit`). Auto
  Add fills the draft with the best parts and doesn't build until you
  press Combine. When your hammer changes, or your stash no longer has
  what the draft needs, the draft goes back to your hammer.
- *call*: Select reads "Remove" when the material is already in that
  slot of the draft (the slot goes back to empty, the starter part), and
  "None Left" when the other slots use all you have.
- *call*: cards show how many you have ("×N"); the reference has no
  count, and without it two of the same material look alike.
- *call*: the reference's "More Examples" box became "In Other Slots":
  what the material would give as each of the other two parts.
- *call*: subtitles are our own words where the reference's didn't
  fit ("Collected materials used to build your hammer.", "Combine 3
  materials to make your hammer."), and the popup's subtitle says what
  the slot's stat does.
- New icons drawn for the atlas: stacked slabs (the kinds pill), a sprig
  (the header) and a magnifier (search). The atlas was uploaded again.

### The material banner at the top, no reveal popups

Request: "make the rarity/material show at the top, with different designs
for different rarities. follow as closely as possible to the design.
remove the rarity popups that appears whenever a material appears" (with
the "Rarity Banner Designs" picture).

- The material on the block now shows in a banner at the top centre of
  the bench (`Controllers/RarityBanner`): the slab, the material's name, a
  divider, and its odds ("✦ 1 in 2,500") on a darker inner pill, after the
  reference. Each rarity has its own dress, as in the reference:
  - Common: a plain tan rim;
  - Uncommon: green, with leaves at both top corners;
  - Rare: ice blue, with crystals at both ends;
  - Epic: purple, with a gem at both ends;
  - Legendary: gold, with laurels round both ends, a star on top and a
    small diamond under it;
  - Mythic: pink to lilac, with wings, a pink gem at the left end and a
    lilac one at the right, a big star on top and a diamond under it.
- *call*: Cosmic and Transcendent aren't in the reference. Cosmic is
  violet to cyan with star clusters at the ends and a ringed planet on
  top; Transcendent has a rainbow rim, white and gold wings, pearls at the
  ends and a halo on top.
- The ornaments are drawn by `tools/banner/banner.cjs` into one image
  (`BannerAtlas`, uploaded); the pill, rim, lettering and the odds are
  built in the game, so any name fits. The same tool writes the layout
  numbers and colours both use (`src/client/BannerAtlas.luau`) and a check
  sheet of all eight.
- The reveal popups are gone (`MaterialReveal`: the centre card, its "???"
  suspense, rays, flashes, screen tints and stars).
- *call*: the extra pause the bench gave rarer materials for that reveal
  is gone too: every nail now follows after the same breather (a boss
  still takes its entrance).
- *call*: a new material drops the banner in from above; the same
  material on the next nail just gives the banner a small pop. Epic and
  rarer land with a soft round glow behind (round only, no rays), and each
  rarity keeps the sound its reveal had. The sparkle by the odds breathes
  gently, and the top ornament bobs.
- *call*: the slab in the banner is the real slab in 3D (as in the menus),
  not the reference's flat plank picture.
- *call*: the hit's word ("Perfect!") moved down to sit under the banner,
  as in the reference, and bench notices moved below that.
- A boss's material shows no banner (the boss makes its own entrance);
  bosses are off anyway.
- Checked with a new offline preview (`tools/uipreview/banner.sh`): it runs
  the real banner code with Lune's Roblox instances (stand-ins for the
  menus' state, sounds and the slab's 3D view) and draws what it builds,
  one banner per rarity, and checks that a repeat keeps its banner and a
  boss takes it away.

### The material banner without its ornaments

Request: "you can remove the extra deoration on the rarity bars, just the
bars is enough".

- The banner is now just the bar for every rarity: its rim, fill, the
  faint inner line, the slab, the name, the divider and the odds on their
  darker pill, each in the rarity's colours as before. The leaves,
  crystals, gems, laurels, wings, stars, planet and halo are gone, and so
  is the top ornament's bob.
- The ornament image (`BannerAtlas`), its drawing tool
  (`tools/banner/banner.cjs`) and its entries in the texture lists are
  removed. The colours and layout numbers now live in a plain module,
  `src/client/BannerStyles.luau`, with the same values.
- *call*: the little sparkle before the odds stays, now the menus' own
  four-point star (`spark4` from the icon atlas) in the rarity's colour,
  since the ornament image it came from is gone. It still breathes gently
  on Uncommon and rarer.
- *call*: the drop-in, the pop on a repeat, the sounds and the soft round
  glow behind Epic and rarer as they land are kept: they're motion, not
  decoration on the bar. Say if the glow should go too.
- Checked with the offline preview (`tools/uipreview/banner.sh`), which
  now draws the star as a plain shape.

### Hammers that read as upside down

Request: "some hammers are reversed." (with a picture of a built hammer
whose handle ends in a big blue-grey bell).

- None was actually flipped: the head is on the right end in every one.
  What reads wrong is the end of the handle. Several Meshy handles end
  in something as big as a head: copper's bell, ice's stand, the little
  hammer heads at the foot of circuitalloy, earthcore and thornwood, the
  wide feet of windstone, quartz, magma, bone, amethyst and topaz (2.3 to
  4.3 times the grip's width). With that end down on the bench, the eye
  takes it for the head.
- `tools/hammers/meshy_derive.py` now draws in the foot of every handle
  (the part below 55% of the way from the head to the grip's end) toward
  the handle's middle wherever it is wider than 1.2 times the grip,
  softly, so nothing there is more than 1.6 times the grip's width. A
  bell becomes a banded grip end, a stand a small foot, a mini head a cap.
  Handles that were already slim are unchanged.
- Every hammer was rebuilt, uploaded again and its trimmed handle copy
  and socket measurements (`tools/hammers/sockets.py`) redone, since the
  built hammers take their handle from the handle material's hammer.
- *call*: the end is shrunk, not cut off, so each handle keeps its own
  pommel shape and colours; the numbers (55%, 1.2, 1.6) are at the top
  of the file as `FOOT_*`.

### Larger ability text

Request: "also, some text is very small" (with a picture of the hammer's
"Ability: True Aim" and a tiny "Timing windows 5% wider." under it).

- The sentences that wrap (an ability's description on the Hammer tab,
  the Materials tab's detail card and the material picker, and the "no
  materials" messages) were fitted to their boxes by Roblox's own text
  scaling, which shrank some short ones far below the box.
- They now have a set size that follows the screen like the rest of the
  UI (`Forge.textSize`): 25 on the two tabs' ability text, 22 in the
  picker, 28 for the empty messages. Only when a text doesn't fit its box
  (a hammer with three abilities has five lines) is it made smaller, a
  pixel at a time, never below six tenths of its size.
- *call*: the sizes are close to the caps the labels had before (27, 25
  and 23), so a short line now shows at the size its box was meant for.

### Calmer, more natural textures

Request: "modify textures that have big contrasting colors to look more
natural. this includes textures with green nature on it as well" (with a
picture of the pale plating slab with its red-orange rust specks and
seams).

- A new step, `natural` in `tools/maps/style.py`, runs on every slab's
  colour map after the existing lightening, and on every hammer:
  - Off-colour spots: each texel's colour is compared with the slab's own
    typical colour (its median), and how far it strays is softly limited
    (gently past a small distance, never past about twice that). A spot's
    lightness is evened out only where its colour also strays, so grain,
    veins and worn edges in the slab's own colour keep their contrast.
    Rust on pale plating, patina on copper, bright specks on gearplate,
    geode and starstone are now muted toward the base.
  - Green growth: on a slab whose base isn't green, the moss and vines
    (bright, saturated greens and teals) lose most of their saturation,
    turn toward olive and move toward the base's lightness. Earthstone,
    mosswood, mossstone, earthcore, twistedvine, vinewood, ancientwood and
    ruinstone now read as old growth on the material, not bright green
    paint. The eight green materials (bamboo, emerald, jade, livingwood,
    serpentscale, slime, verdant, windstone) keep their greens, as green
    is what they are.
  - Glowing parts take only some of the change, so lava and magma pools
    still glow in their colour.
- Hammers: a derived hammer's head is painted with its slab's colour
  calmed the same way. Every hammer's finished colour map also gets the
  moss step (only that: a hammer's parts, wood, bands and gems, are meant
  to differ in colour), judged by the hammer's material's slab, so a jade
  head on a wooden handle stays jade.
- All 200 slabs were repainted and uploaded, and all hammers rebuilt and
  uploaded, together with the hammer change above. For colour-only
  changes like this one, `paint_slabs.py --recolour` repaints just the
  colour maps from the saved painted colours (about a minute for all 200).
- *call*: the screenshot's slab is taken to be plating, from its seams and
  rust specks. *call*: it calms rather than removes: the specks and moss
  are still there, just closer to the material.

### Slab sides that drag down

Request: "also, some materials have sides that drag down" (with a picture
of a brown speckled slab whose yellow veins run in long streaks down its
side).

- The slab painters lay most of their patterns out across the slab's top
  (left to right and front to back). A texel on a side has the same
  position across as the top's edge above it, so the side repeated the
  edge's pattern all the way down: a vein or speck that touched the edge
  became a streak down the side. Livingrock (the picture), brick, basalt,
  dreamroot, leather, hide and abyssalscale showed it most.
- `tools/slabs/paint_slabs.py` now gives the painters each side's texels
  as if the side were folded up flat beyond the top's edge (`unfold`): a
  texel's depth below the top becomes its distance out past the edge. The
  side then carries its own stretch of the pattern, joined to the top at
  the edge, like a cut through the material. The rounded edge blends
  between the two smoothly. Patterns that already went in 3D are the same.
- The tops come out as before (a few 1/255 steps from the colour levels),
  so the hammers painted from the slabs needed nothing more.
- All 200 slabs were repainted with it and uploaded.
- *call*: one fix for every slab, in the painter's input, rather than
  slab by slab in the recipes: the recipes keep their own reasons (wood
  rings going down the end grain on purpose, say) where they work in 3D.

### Material effects

Request: "add subtle effects to alot of materials. for example, flames
from molten materials, a green mist around emerald, green floating dots
around nature materials, etc. apply these to both slabs and hammer parts"

- `src/shared/MaterialFx.luau` lists, for 154 of the 200 materials, one or
  two effects with their colours. The plain ones (oak, pine, stone,
  granite, iron, steel, brick, leather and the like) have none. The kinds:
  - flames (small tongues licking up) and embers: molten, magma,
    lavastone, blazestone, flamecrystal, lavacrystal, phoenixplume,
    solarite; embers alone on emberstone, dragonscale, wyvernscale,
    meteor, planetarycore; a thin smoke wisp on volcanicrock, emberstone
    and meteor.
  - mist: green round emerald, jade and serpentcrystal; dark round void,
    voidstone, voidwood, blackhole, abyssalcore, abyssalstone,
    shadowstone and cursedstone; coloured clouds round nebula and
    aurorastone; a cold haze round ice and frostheart.
  - green motes floating up: mosswood, mossstone, verdant, vinewood,
    twistedvine, livingwood, livingrock, ancientwood, rootwood, ruinstone,
    earthstone, earthcore, enchantedbark.
  - spores (funguswood, mushroomwood), petals (blossomwood, cherrywood,
    flowerstone), leaves (autumnwood, bamboo, willow), frost flakes,
    bubbles (water, ocean, coral and the sea scales), dripping slime, a
    breeze off windstone and windcrystal, tiny crackling sparks on storm,
    lightning and thunder materials and circuitalloy.
  - glints on the surface of the gems and the precious metals (gold,
    silver, platinum, mithril...), little stars drifting up off the
    cosmic materials, glowing motes in each magic material's colour,
    pale wisps off spirit and soul materials, and dust round dunestone,
    fossil, moonrock, golemstone and the time materials.
- Eight new white sprites tinted per material (`FxDot`, `FxTwinkle`,
  `FxFlame`, `FxMist`, `FxPetal`, `FxLeaf`, `FxFlake`, `FxBubble`, in
  `tools/textures/make_textures.py`), uploaded. Glow comes only from the
  round dot, the star glint, the flake and the flame tongue; nothing
  glows in a streak.
- On the bench (`src/client/MaterialAura.luau`, from
  `StationRenderer`): invisible boxes over the slab's top, round it and
  on its skin carry the emitters. They show only while the slab rests on
  the bench; when its nail is finished they stop and their last
  particles drift away, and the next material's start once the next
  slab has landed. Every bench's slab has them, not only your own.
- On a built hammer (`HammerModel`): the head, the handle and the
  socket's core each give off their own material's effects, made smaller
  and sparser for the size of the part. A swaying hammer leaves its
  rising effects behind it; glints stay on it. Menu previews have none,
  as particles don't show in ViewportFrames; the hammer carried on the
  plaza is built as a preview too, so it has none either.
- *call*: which material gets what, and every colour, are mine, chosen
  from each material's name and look. *call*: at most two effects each,
  at most about 19 particles a second over a whole slab, small and soft;
  they were made bigger after the first offline look, where motes and
  petals were a few pixels across at the bench's distance.

### Slower the higher you climb, and no luck abilities

Request: "Also, slow down progression the higher you go. Make it such that
it takes longer and longer to find a rarer material as you go higher up by
nerfing luck stats of rarer materials. Remove luck abilities/passives as
well"

- A hammer's luck is now its material's "1 in X" divided by how many nails
  that material should take to find again with its own hammer
  (`Config.hammerLuck`): nails = 8 x d^1.3 x 1.5^(d - 1), where d is the
  decades in X (at least 1). With a 1 in X hammer, anything rarer than X
  comes up once in X / luck = nails nails, and ten times rarer once in
  ten times that:

  | Hammer's material | Luck | Nails to find one as rare | Nails to find one ten times rarer |
  |---|---|---|---|
  | 1 in 10 | 1.3 | 8 | 80 |
  | 1 in 100 | 3.4 | 30 | 300 |
  | 1 in 1,000 | 13 | 75 | 750 |
  | 1 in 10,000 | 61 | 164 | 1,640 |
  | 1 in 100,000 | 300 | 328 | 3,280 |
  | 1 in 1,000,000 | 1,600 | 624 | 6,240 |
  | 1 in 10,000,000 | 8,700 | 1,144 | 11,440 |
  | 1 in 100,000,000 | 49,000 | 2,041 | 20,410 |

  The same luck goes to a luck-specialist part (`Parts.baseLuck`).
- Nothing adds luck any more (`Run.luck` is the hammer's own):
  - Lucky Strikes (luck for each Perfect) is gone; every hammer that had
    it has Gilded instead (a chance a break's material comes twice), at
    the same number.
  - Frenzy makes strikes stronger and nothing else.
  - Mutations never touch luck. Charmed, which was the luck mutation, now
    gives x1.35 power and x1.35 control.
- The specs check that each decade's nails grow and grow faster, that a
  hammer's and a luck part's luck follow `Config.hammerLuck`, and that no
  effect gives luck.

*call*: "luck abilities/passives" taken as everything that added luck
on top of a hammer (Lucky Strikes, Frenzy's luck, the mutations' luck);
the luck stat itself, and parts whose specialty is luck, stay, since luck
is how rarer materials come up at all.

### Two more rarities above Cosmic

Request: "make more materials and rarities, up to 100 million. make 500
more materials spread out across, until you reach 100 million"

- The rarities past Mythic are now Cosmic (1 in 1M to 3M), Ethereal (3M
  to 10M), Divine (10M to 30M) and Transcendent (30M and up), ten in all
  (`Config.RARITIES`).
- *call*: the 3M to 10M band is called Ethereal, not Celestial, because
  Celestial is already a mutation and a material's name.
- *call*: the new bands end at round 3M and 30M, so 1M to 100M splits
  into four bands of about half a decade each.
- The bosses keep their odds, so guardianiron (1 in 5M) is now Ethereal,
  and serpentcrystal (10M) and dragonscale (25M) are Divine.
  Titanobsidian (1 in 100M) stays Transcendent and stays the rarest.
- Ethereal and Divine have their own colours (`Client.Forge`) and their
  own find banners (`Client.BannerStyles`): Ethereal sea-glass teal,
  Divine white and gold. The hammer page shows up to ten stars. A
  hammer's size still grows from 1 to 1.35 times from Common to the
  rarest rarity.
- Materials added from now on state their own specialty. The counter
  that hands specialties out in turn per family skips them, so the first
  200 keep theirs.
- The 500 new materials are in Config and their slabs are uploaded.
  Their hammers are not in the game yet (see Not done).

### Hammers from the reference sheets

Request: "Nevermind the old hammer models. Use this guide instead. Send
meshy the hammers on the top of the reference sheets, one prompt for each
hammer. Then, modify them to fit other materials. All hammer models
should use this instead" (two sheets: "Modular Fantasy Hammers - Theme
Lineup" and "Modular Hammer Asset Reference - Expanded Themes")

- 39 hammers went to Meshy, one prompt each, one for every hammer on the
  sheets' top rows: Elemental, Nature, Arcane, Mechanical, Royal,
  Celestial, Volcanic, Aquatic, Crystalline, Shadow, Steampunk, Fungal
  and Desert, three per theme. Their prompts are the `_sheet` entries in
  `tools/hammers/meshy_prompts.json`.
- Every prompt starts with one style line (`_style_sheet`) taken from the
  sheets' modular build: one chunky block head with a flat striking face
  at each end, a small gold cup socket with a round gem under it, and one
  straight round handle three times the head's length, with gold caps,
  a crisscross wrap and a small knob. Then comes the hammer's own head
  from the sheet.
- *call*: two hammers on the sheets share a name with another one:
  Celestial's "Astral" (Arcane has an Astral) and Shadow's "Void" (Arcane
  has a Voidhammer). They are `solarhammer` (a sunburst ring) and
  `shadowvoidhammer` (wing fins), drawn as on the sheet.
- Meshy settings: meshy-t2, smart topology at about 3,000 polygons, PBR
  textures at 2K, 15 credits each (585 in all).
- Before this, 50 hammers (a pilot of 10 and 40 from stricter sized
  prompts) were made for the old plan. They are superseded and will not
  be used. Their prompts stay in the same file. The game keeps its
  current hammers until the sheet hammers are fitted and uploaded.

### Slab textures from the slab sheet

Request: "Use these as new slab textures. Cut them out and refine them,
fixing imperfections or weird details. Use it as refence for future slab
matwerials too" (the sheet "Material Slab Textures - Sheet 1/4..4/4",
kept as `tools/slabs/reference/slab_sheet.png`)

- `tools/slabs/sheet_cut.py` cuts the top of each of the sheet's 200
  slabs and redraws it at the block top's size (1024 x 424):
  - **Fit.** The top face's outline is found in each slab's grid cell.
    Every slab is drawn at the same angle in the same place (the clean
    fits differ by under 2 px), so an edge that strays more than 3 px
    from that template is replaced by the template's. That fixed the
    three that went wrong: obsidian (too dark to find), the oval geode,
    and a slab whose glow ran into its neighbour.
  - **Flatten.** The face inside the outline is warped flat, clear of the
    bevel, from the sheet scaled up four times.
  - **Refine.** A top on the sheet is only about 60 x 30 px, so it is
    redrawn the way the sheet paints: flat colour regions with crisp,
    smooth borders, the broad shading kept, blotches and specks smoothed
    out, and the sheet's own light across the face taken out.
  - **Calm the streaks.** Thin lines brighter and more colourful than
    their surroundings (lava cracks, lit veins) take on the colour around
    them, so they read as veins and not as glowing cracks. Round bright
    patches stay. This follows the earlier request: "Avoid using these
    types of streaks everywhere, including existing hammer and materials
    and icons".
- *call*: the sheet's names are matched to ours in
  `tools/slabs/reference/slab_sheet_match.json`. The sheet's "Ebonywood"
  is our ebonwood and its "Runstone" is our ruinstone, so all 200 have a
  slab.
- The painter (`tools/slabs/paint_slabs.py`) now paints every slab from
  the sheet (`tools/maps/sheetpaint.py`):
  - **The 200 on the sheet** each take their own top.
  - **The 500 added since** (`tools/catalogue2.py`) take their base's top.
    Each is mirrored, shifted and zoomed by its name so no two look
    alike, then recoloured to its own colour the way `derived.py`
    recolours: light and dark kept, hues turned onto the new colour.
  - **Placement.** The picture lies across the top along the slab, back
    to front, as the sheet draws it. It carries on down the sides at the
    same size, mirrored past the edge.
  - **Height** comes from the picture's fine light and dark: dark lines
    are sunk a little and light bits raised.
  - **Roughness and metal** are the old recipe's average, a little rougher
    and less metal down the dark lines.
  - **Glow.** Only materials whose old recipe glowed get it. The
    picture's brightest round bits light up in the old glow colour and
    strength.
- *call*: a top painted from the sheet keeps the sheet's colours. Only
  its blacks are lifted. The levelling, lightening and green-growth
  calming made for the procedural recipes are not applied, because the
  sheet's colours are the look asked for.
- `paint_slabs.py --procedural` still paints the old procedural recipes.

### The basic hammer, without Meshy

Request: "Could you try to make the basic hammer without meshy, following
the reference?"

- `tools/hammers/basic.py` models the sheet's basic hammer by hand, after
  its Modular Structure:
  - **Head (T1 Block):** a chamfered block. Each end is a little bigger,
    with a big bevel round its flat striking face. A narrow rim sits
    between each end and the middle.
  - **Socket (S1 Ring):** a gold cup flaring up under the head, with a
    tall kite gem set in its front and a ring round its foot.
  - **Handle (H1 Wrap):** a shaft bound in a diamond lattice. It has two
    gold bands under the socket and two at the grip, a short plain end
    and a flared gold foot.
- It is 976 triangles with 512 px maps, painted the sheet's way:
  - flat lavender, lighter where it faces up;
  - a thin light line along every edge, and a warm one along the edges
    underneath;
  - dark seams and an inset panel on the middle of the head;
  - the lattice grooved, with a light lip;
  - gold lighter on top;
  - the gem violet and lit.
- *call*: the gem's facets are thin pieces of the texture, and the
  "glow only round" check would have put them out one by one. The gem
  is round as a whole, so it glows whole.
- *call*: the head is 2.4 x 1.44 x 1.5 studs and the grip 0.48 across.
  Both are near the largest the game's limits allow (a head of size
  1.75, a grip up to 0.5 across), so it keeps the sheet's chunky
  proportions.
- It is not in the game yet. It was made to compare with the sheet
  (`tools/hammers/out/basic.png`).

### The sheet hammers, rebuilt by hand like the basic hammer

Requests: "Remember to refine the textures and models to fit roblox. Note
the way the textures are done at edges and other details so that you can
keep those detail and weathering when you need to modify them for
different materials", "Modify them to be low poly, and simplify the
textures, referring to thw hammer reference sheets", and then "Uss the
basic hammer you make as a reference as to how the meshy hammer models
should be remodelled to be simpler and without artifacts, while still
keeping the details."

- (Superseded: the next section uses the Meshy models after all, at the
  user's request. The kit below now only builds the parts that replace
  Meshy's broken details.)
- *call*: the Meshy models (39, from the sheets' crops by image-to-3D)
  are not used. Their scanned meshes were lumpy and their textures
  smeared at the seams, and cleaning them up kept the artifacts. Each of
  the 39 is instead built again by hand from the same parts as the basic
  hammer, with the crop beside it as the guide. The Meshy files stay in
  `tools/hammers/meshy_img/` (gitignored), for reference only.
- `tools/hammers/hammerkit.py` is the basic hammer turned into a kit:
  - **Heads.** The bevelled block (its proportions, end caps and rims
    as on the basic hammer), plus a log, a barrel and a rough rock, each
    on the same stone end where the sheet puts one.
  - **Ornaments.** Faceted crystals, spikes, bevelled plates, round
    discs and domed gems, kite gems, flat blades for wings, fins, claws,
    waves and crescents (bevelled along their outline, so a crescent's
    hollow stays open), gears, rings, leaves, tubes and mushrooms.
  - **Socket and handle.** The basic hammer's gold cup with its kite gem
    (preview only, since the game seats its own socket) and its wrapped
    handle with gold bands.
  - **Paint.** The basic hammer's way, per region (head, trim, shaft,
    accents, gems, dark, ends): flat colour lighter where it faces up, a
    thin light line along every edge and a warm one underneath, dark
    seams, the panel on block heads, grain on wood, moss, spots and the
    handle's lattice. Gems glow whole, as round things. There are no
    streaks or cracks.
- `tools/hammers/sheet_hammers.py` builds the 39 from the kit, laid out
  as the sheet draws them: a stone end on the left, the themed body, gold
  rims, the ornament on the right or on top. Each is 1,000 to 2,600
  triangles with 512 px maps. `python3 tools/hammers/sheet_hammers.py`
  draws each one beside its crop (`tools/hammers/out/sheet_hammers_*.png`).
- *call*: the sheet's glowing cracks (magma, ember, the lava rocks) are
  round glowing spots or plain rock instead, after "Avoid using these
  types of streaks everywhere".
- `tools/hammers/sheet_derive.py` gives each of the 700 materials one of
  the 39:
  - **Which one.** Words in the material's id and name come first (gold →
    sovereign, coral → tide, oak → thorn). Then its kind, how close its
    colour is to the base's, and how many materials the base already
    has, so no base takes too many. Plain woods split between the two
    log hammers, thorn and vine. A word inside a longer word that means
    something else doesn't count ("ice" in pumice and solstice, "pine"
    in spinel, "earth" in hearth). A short pin list keeps a few materials
    on the base their words would lose them (dark matter on void,
    nightmare hide and fox-spirit fur on the ghost hammer). `--plan`
    lists the choice.
  - **Colour.** The head, ends, shaft and accents are repainted from the
    material's colour in Lab, keeping the base's light and dark. Metal
    kinds are shinier, organic ones rougher.
  - **Shape.** Each material draws its own head proportions (length,
    height, depth, end size and bevels) from its id. It also draws its
    own leaf count and spread, log thickness, crystal leans and sizes,
    and rock lumps, and whether it has spikes or a flower. No two
    hammers from one base are the same.
  - **Glow.** A material whose slab glows gets its gems lit in the slab's
    glow colour (`assets/maps/slabs/slabs.json`). A glowing material on a
    base with no gem gets a round gem set flush in a gold ring: in both
    ends of a plain block, and in the back end of a log, rock or barrel
    (the front is stone). Others stay unlit.
  - **Export.** It writes the game's hammer meshes and maps
    (`out/meshy*.fbx`, `out/meshy.json`, `assets/maps/hammers/`), the
    same files the Meshy import wrote, so `upload.py` and the game take
    them as before. The handle runs up into the head so the game's
    socket seats over it.
- The striking face is the head's own end on every hammer. The game
  measures the face as the head's furthest point on that side and lowers
  the head until it touches the nail, so nothing may stick out past it:
  - sovereign's wings sit on the head's front and back faces, not off its
    ends (the sheet draws them spreading out to the sides);
  - the face gems are flat inlays, not domes standing proud;
  - checked on all 701: only astral's planet ring reaches a little
    past its head (0.3 studs), and it is round, so it touches the nail
    first. *call*: kept, since the ring is the hammer.
- Fix: the head's size round the eye (`body` in `out/meshy.json`, which
  the game uses for the strike smear and `sockets.py` for where a socket
  seats) was measured from the head's corners there. A block's big faces
  cross the eye with no corner near it, so 197 hammers came out far too
  small, and 43 handles looked as if they stopped short of their heads.
  `meshy_import.measure` now cuts the head through the eye and measures
  the cut too. Every handle reaches 0.13 to 1.08 studs into its head.

### The sheet hammers from Meshy, two more sets, and each material's own look

Requests, in order: "You can use the meshy models, but just fix the
certain strange parts like gears not looking like gears, and broken
detailsn etc, then repaint them", "if the results dosent fit with out
game's hammer specifications, you can edit it to be as such too, as long
as it still looks like a hammer", "You can use the socket and handle made
by meshy too", "for the hammers, you changed the shape of the complex
decor too much", "Drop gearhammer, astral hammer, sandstone hammer,
steamhammer, industrial hammer. Make another set of hammers with these and
meshy" (with the sheet "Modular Hammer Collection - Generic Themes"),
"Even more sets" (with a sheet of 24 material hammers), and "As a rule,
for each part of the hammer (handle, socket, head), it should have most
of it using the material's texture, along with details like in the hammer
reference sheet. Do these in the phase where you are modifying the
hammers to fit every texture"

- **The Meshy models are used now**, head, handle and socket, which
  supersedes the hand-built kit hammers of the section above.
  `tools/hammers/sheet_remesh.py` cleans each one:
  - it turns the model into hammer space, finds the handle and cuts the
    head off it;
  - it mirrors the head front to back, drops loose bits, and cuts away
    or presses flat the details Meshy broke;
  - it flattens flat faces and smooths the rest lightly.
  It keeps the decor's own shapes. Each head's colours are read from
  Meshy's texture and sorted into the design's regions (head, gold trim,
  accents, gems, dark, ends), then repainted the kit's way with Meshy's
  light and shade kept mild. Where a detail could not be kept, a kit part
  stands in its place.
- **Dropped**: gear, astral, sandstone, steam and industrial, with their
  kit parts.
- **The generic set** (20, from the Generic Themes sheet): classic,
  rugged, industrial, tribal, nomad, coastal, arctic, toxic, magic,
  mystic, divine, dark, bone, runic, gilded, ancient, civic, outlaw,
  military and forged.
- **The material set** (24, from the second sheet): wood, stone, metal,
  bronze, iron, silver, gold, crystal, ice, fire, nature, bone, obsidian,
  aether, shadow, light, arcane, frost, sandstone, lava, abyssal,
  celestial, void and runic.
- Both sets went to Meshy as image-to-3D from each hammer's crop of its
  sheet (smart topology at about 3,000 polygons, PBR at 2K, 15 credits
  each, 660 in all). The two sheets are kept as
  `tools/hammers/reference/generic_themes.png` and `material_themes.png`.
  There are 78 bases now.
- *call*: names that clash with a base already there are given new ones:
  Industrial is `rivethammer`, the generic Runic `glyphhammer`, and from
  the material set Bone is `hornhammer`, Obsidian `onyxhammer`, Frost
  `rimehammer`, Sandstone `sandhammer`, Abyssal `trenchhammer`, Void
  `nullhammer` and Runic `runestonehammer`.
- *call*: the glowing lava, veins and cracks Meshy painted on the forged,
  fire, lava, obsidian and abyssal heads are painted as the head's own
  stone, with its crack lines darker. This follows "Avoid using these
  types of streaks everywhere". The lava hammer's glowing streaks down
  its handle are shaft, not gold bands.
- *call*: glow only comes from round things. Coastal's swirl became a
  round glowing disc. The diamonds and runes on the two runic hammers
  and the divine hammer are kept but unlit.
- Fixes to Meshy's broken details:
  - **Shadow.** Meshy cut its slash right through the head. A block now
    fills it a little below the faces, so it reads as a groove with its
    violet shards in it, as on the sheet.
  - **Arcane.** Its diamond was lost into the head's colour. It is now a
    raised diamond frame with a small diamond inside, on both faces.
  - **Runic and civic.** Their glowing end bands and gold blotches were
    repainted in the stone's own colours.
- **Each material's own look**, in the derive step that makes the 700
  hammers (`tools/hammers/material_look.py`):
  - **Head and handle.** The slab's top face is laid over the head's body
    and ends (seen from three sides, blended by which way the surface
    faces) and wrapped round the handle's shaft along its length. It is
    at the size a socket's core shows it (a stud of hammer shows 1.4
    studs of slab), under the light and shade the paint gave, with the
    slab's roughness, metal and a little of its relief. The ends take 60%
    of it, so they still read as end caps.
  - **Details.** Gold trims and bands, accents, emblems and gems keep the
    sheet's colours.
  - **Socket.** Most of each cup is now its core, which wears the socket
    material's slab in the game. Metal stays only on the rims (the top
    and bottom 18% of its height), its ledges and lips, and within 0.07
    studs of a gem (its setting).
- **Results.**
  - All 701 hammers were derived from the 78 bases. All pass the shape
    check: striking face, bounds, handle radius and grip at 6.6 studs.
    Review sheets: `tools/hammers/out/derive_kit1.png` to
    `derive_kit11.png`.
  - Sockets were measured on all 701 (collar 0.175 to 0.278 studs) and
    rebuilt: 228 parts (fit, core and glow of each base). The socket mesh
    is approved. Its 11 maps were still in Roblox review when uploaded.
  - The hammers' maps and models were uploaded (see Not done for review).

### Slab textures with each material's detail

Request: "Could you refine and add more detail to the slab textures so
they are readable as that material?"

- The slab tops cut from the sheet are about 60 x 30 px on it, so even
  redrawn they were flat blobs of colour. Each slab now also takes its
  material's old procedural recipe (`tools/maps/materials.py` and the
  family files), and from it the detail finer than about 22 px (0.17
  studs):
  - wood grain and pores;
  - stone speckle and grains;
  - rust pits and rivets;
  - hull panels, seams and vents;
  - fine cracks in bone and meteorite, fossils;
  - fur strands, coral cells and bubbles;
  - the recipes' wear along the edges.
- That detail goes on as light and dark and a little of its colour. It
  also adds relief to the normal map, and its roughness and metal
  variation. The sheet picture keeps its colours and its big shapes. Its
  crisp contour bands are softened by 2 px (`sheetpaint.detail`).
- Because the hammers wear their slab's top (above), they show the same
  detail.
- Paused. Request: "Never mind stop the slab texture work for now".
  The full repaint was stopped at 89 of 700. *call*: the 91 materials it
  had changed were painted again the old way, so the maps on disk match
  the uploaded slabs. The hammers read these maps, so they also see
  only the uploaded look. The detail pass stays in
  `tools/maps/sheetpaint.py`, switched off by `DETAIL_ON = False`. Set it
  to True and run `tools/slabs/paint_slabs.py` to finish it later.

### Slab textures from the 70-material sheets

Requests, in order:

1. "Use these textures for the slabs and hence the hammer textures, and
   refine them to look less ai generated, removing ai tells like regular
   holes" (sheets 01 to 05, materials 001 to 050).
2. "Research what makes images look ai generated, and fix them based on
   what you find. Make them look natural and realistic".
3. "Never mind, leave the textures as is, just modify them to fit on the
   slabs. Here are more" (sheets 06 to 10, materials 051 to 100).
4. "Make normal/displacement maps for them all as well for use", sent
   with sheets 11 to 13 (materials 101 to 130).

What the slabs get now (request 3):

- The thirteen sheets are in `tools/slabs/reference/sheets70/`. Each
  holds ten labelled swatches.
- `tools/slabs/sheet70.py` finds the swatches:
  - it masks out the dark backdrop and opens away the frames and labels;
  - it groups what is left into 2 rows of 5 (sheet 12's swatches are
    wider, up to 2 to 1);
  - if a column comes out too dark to find (sheet 09's lapis and onyx),
    it fills that column in from the others' spacing.
- Each swatch is cut inside its bevel (5.5% each side, 10% on sheet 07)
  and fitted to a slab's top, which is 7.92 by 3.28 studs (2.41 to 1).
- *call*: the whole swatch sits, as drawn, in the middle of the top. Both
  ends carry on from it by image quilting (Efros and Freeman, 2001).
  - Each end is built from square patches of the same swatch.
  - Each patch is one of the 3 best fits to what it overlaps. It joins
    along the least visible seam, and its broad tone eases into its
    neighbour's.
  - Nothing is stretched, mirrored or recoloured, and the swatch itself is
    left as it is.
- *call*: things drawn once don't repeat in the ends. Three kinds are
  kept out of the patches:
  - Decorations that aren't the material, marked by a colour rule or a
    box: cherry blossoms, willow and palm leaves, autumn leaves, and
    fireflybark's starbursts and leaves, rowan wood's berry sprigs, and
    moonwood's blue leaves.
  - Features a slab would have once: pine's knots, fossil's ammonite and
    ferns, amber's insect and sprig, voidstone's and aetherium's swirls,
    runestone's rune ring, starstone's two big sparkles, and moonwood's
    crescent.
  - The broad glare band on metal, which would otherwise repeat as
    stripes. Plating and clockwork brass are the exceptions: the glare
    runs across plating's plates and brass's gears, and cutting it out
    broke them apart.
- *call*: cast iron's four bolts are drawn at the swatch's corners. The
  plate is quilted plain to the slab's length, and the bolts are put back
  at the slab's corners (`corners`).
- Bamboo, brick, plating and clockwork brass are quilted in full-depth
  patches, so their stalks, courses, plates and gears stay whole.
- *call*: where a decoration sits at the swatch's edge (a leaf, a berry),
  the ends' tone doesn't ease toward it, so its colour doesn't smear into
  the patch beside it (`hold`). The seam still cuts the patch where it
  fits best.
- The fitted tops are cached in `tools/slabs/sheet_cache/s70_<id>.png`.
  `python3 tools/slabs/sheet70.py` writes review sheets to
  `tools/slabs/out/`: the face, the marked face, and the top.

Which materials:

- Sheets 01 to 07 and 11 to 13 follow the game's order: their 100
  swatches are the game's 70 commonest materials and its 101st to 130th
  (Enchanted Bark to Clockwork Brass).
- Sheets 08 to 10 don't follow it. Their labels are other names than the
  game's 71st to 100th, which run Slime, Rose Gold, Geode and so on.
  *call*: their swatches are matched by name instead (`LABELS`).
  - 12 of their 30 labels are game materials: Moonstone, Starstone,
    Sunstone, Stormrock, Voidstone, Opal, Lapis Lazuli, Malachite,
    Mythril (the game's Mithril), Orichalcum, Runestone and Aetherium.
  - Pearl, Titanium and Lapis Lazuli are skipped: sheets 06, 02 and 11
    already draw them at their own numbers.
  - 16 labels have no game material and aren't used: Frostwood,
    Shadowglass, Bloodstone, Sunmetal, Moonmetal, Azurite, Rhodonite,
    Carnelian, Onyx, Sodalite, Alexandrite, Cobalt, Tungsten, Chrome,
    Netherrite and Eldrite.
- That makes 111 slabs. `tools/maps/sheetpaint.py` paints them from the
  fitted top instead of the old sheet's cut. The rest of the paint is
  unchanged:
  - the sides come from the top;
  - the blacks are lifted.
- The slabs were uploaded again. The hammers wear their slab's top
  (`tools/hammers/material_look.py`), so they were derived and uploaded
  again too.
- *call*: the sheets' own glowing cracks and streaks stay as drawn:
  campfire coal's embers, stormrock's lightning and runestone's rune. The
  request was to leave the textures as they are, which overrides the
  earlier no-streaks rule for these swatches.
- *call*: the sheet slabs have no emissive (glow) map. The painter used to
  make one from the picture's brightest parts for any material whose old
  recipe glowed (26 of them), and its round-glow rule then kept round
  blobs of diamond's, opal's and moonstone's glare and darkened the
  colour where it cut thin glow (magma's cracks). The swatches paint their
  own light, so their colour is now left exactly as fitted.

Height (displacement) and normal maps (request 4):

- `sheet70.height` makes a height map for each fitted top (0 low, 1
  high):
  - *call*: a painted texture's hollows (grain, pores, cracks, seams) are
    dark and its ridges light, so the height is the top's lightness (Lab
    L) at six sizes, from single pixels to about a fifth of the depth.
    Mid sizes (grain, cracks, plates) count most.
  - The broad light and dark (glare, a lit side) is taken out first,
    since a band of colour isn't a hill. On metal and crystal only the
    very broadest is taken out, so plating's glare band doesn't stand up
    as a ridge.
  - *call*: where the picture is bright but the surface low, the height
    is sunk (`LOW`): brick's mortar, the glowing cracks of campfire coal,
    volcanic rock, magma and earthcore, septarian's veins, and stormrock's
    and runestone's grooves.
- `sheet70.normal` turns the height into a tangent-space normal map,
  green up (OpenGL), the same convention the slab painter writes.
- *call*: the height's full range on a slab (`DISPLACE`): 0.05 studs on
  stone, 0.035 on wood, 0.03 on metal and crystal. That is about a brick's
  mortar depth at the slab's scale.
- In the game: Roblox's `SurfaceAppearance` has a colour, normal,
  roughness and metalness slot and no displacement slot. *call*: so the
  height drives the slab's normal map (`sheetpaint`, `relief`), and the
  painter's cavity darkening is off for these slabs (the colour already
  has its own shading).
- For use elsewhere: `python3 -c "from pathlib import Path;
  import sys; sys.path.insert(0, 'tools/slabs'); import sheet70;
  sheet70.export(Path('out'))"` writes, per material:
  - `<id>_color.png` (8-bit);
  - `<id>_height.png` (16-bit grey, 0 low to 65535 high);
  - `<id>_normal.png` (8-bit, green up).
  The set was sent to the user as a zip.
- True geometric displacement on the slab would need a mesh per
  material, which is the separate per-material slab models item.
- The 111 slabs were repainted and uploaded, and the hammers derived and
  uploaded again from them. The hammer upload also retried the model set
  that failed last time ("Nail Meshy Hammers 10"), and its write step
  now gives all 701 hammers a SurfaceAppearance in `assets/hammers` (500
  of them new to the repository).

The research (request 2), shelved by request 3:

- What gives a generated picture away, and what it means for a texture:
  - Surfaces too smooth or plastic, with fine grain missing. The finest
    scales of the spectrum are weak, and upsampling leaves regular
    traces.
  - Repeats and copied pieces: the "regular holes".
  - Detail and sharpness spread too evenly.
  - Colour pushed past what the material has, and a glossy sheen.
  - Light and shade painted into the colour, where a game material's
    normal map should light it.
  - Props laid on a material that isn't theirs.
- Sources:
  - https://www.foxnews.com/tech/10-telltale-signs-ai-created-images.amp
  - https://insight.kellogg.northwestern.edu/article/ai-photos-identification
  - https://www.strayspark.studio/blog/ai-pbr-material-generation-pipeline-blender-unreal
  - https://medium.com/@keithkisser/why-does-all-ai-art-look-like-that-f74e2a9e1c87
  - https://www.lovart.ai/de/blog/how-to-detect-ai-generated-content-design
  - arXiv 2003.08685, 1911.06465, 2304.06408, 2411.19417, 2510.19840 and
    2601.12313
- It is all built into `sheet70.py`, behind `REFINE`:
  - delighting;
  - thinning the regular pits;
  - lower chroma in the shade;
  - slow mottling;
  - uneven sharpness;
  - natural grain;
  - painted light taken out of the colour map.
- `REFINE = False` since request 3. Set it to True and run
  `tools/slabs/paint_slabs.py` on the sheet slabs to use it.

### Sheets 14 to 25, and the hammer parts that follow

Requests, in order:

1. "Yes, and update hammer parts that use materials that have changed
   textured".
2. "More textures", sent with sheets 14 to 20 (materials 131 to 200).
3. Sheets 21 to 25 (materials 201 to 250), sent on their own.

What changed:

- Sheets 14 to 25 follow the game's order, so they draw its 131st to
  250th materials. With them, 224 materials are drawn: 220 by their
  number and 4 by their label (Malachite, Voidstone, Runestone and
  Aetherium).
- *call*: a material drawn at its own number wins over a swatch from
  sheets 08 to 10 that only carries its name. So Moonstone, Starstone and
  Sunstone now come from sheet 24, Stormrock and Opal from sheet 19,
  Mythril from sheet 18 and Orichalcum from sheet 22. Their labelled
  swatches are no longer used.
- The same marks as before, for the new sheets (`tools/slabs/sheet70.py`):
  - Decorations kept out of the quilted ends (`DECOR`), 14 of them: frost
    birch's blue leaves, wisteria's flowers and leaves, lantern wood's
    lanterns and pale leaves, druid stone's and enchanted stone's white
    flowers, spell wood's pale flowers, fairy wood's butterflies, the green
    growth on crystal bark, living rock and mandrake root (by colour), and
    the pieces boxed by hand on spirit wood, thunder oak, living wood and
    spirit glass.
  - Features drawn once (`ONCE`), 29 of them: whirlpool stone's swirl,
    lunar's crescent, the sigils and rune rings (cursed stone,
    enchanted stone, glyph stone, henge stone, ward iron, rune steel,
    druid stone, arcane crystal, arcane stone, seal stone, oracle stone,
    zodiac stone), ball lightning's ball, star garnet's star, frost
    birch's knot, holy crystal's emblem, the sphinx, the crown on crown
    ruby, time-worn relic's clock, the maelstrom, astral alloy's star and
    moon, the dragon on drake fire, the suns (sunstone, solstice stone,
    starlite), the pearl on wyrm pearl and the comet on comet ore.
    Starstone's mark moved with its swatch: its star in a ring, on
    sheet 24.
  - Glowing cracks sunk in the height map (`LOW`): blaze stone, ember
    stone, lava stone, asteroid iron, quake stone and molten, the
    lightning of storm stone, storm ore, lightning ore and thunder stone,
    and cursed stone's red veins.
  - Circuit alloy's, ward iron's and rune steel's bright traces and trims
    are their pattern, not glare, so they stay in the quilt
    (`GLARE_KEPT`). Circuit alloy and manticore spine are quilted in
    full-depth patches, so their traces and spines stay whole.
- *call*: from sheet 14 on, the quilt eases a patch's tone toward what it
  overlaps by at most 0.12 (RGB distance; `TONE_MOST`). Unlimited, lava's
  orange carried into a patch of rock and crystal and made greens and
  purples that are in neither. Sheets 01 to 13 keep the old easing: any
  change to a patch changes every seam and pick after it, so limiting it
  there would re-roll tops already uploaded.
- The new tops were painted, given height and normal maps, and uploaded
  as before (sheets 14 to 20 first, then 21 to 25).
- *call*: a material that glows but now wears a sheet top has no glow
  mask (a sheet top glows only as drawn). The slab upload now writes each
  such material's glow tint to `SlabAsset.glows`, and a socket's round
  Glow pieces glow in that tint (`Client.HammerModel`). Without it, those
  pieces wore the plain top and didn't glow at all.
- Request 1: the hammers wear their material's top
  (`tools/hammers/material_look.py`), so every hammer whose head, handle
  or socket material changed look is derived and uploaded again from the
  new tops.
- `derived.py`'s recolour moved to `tools/maps/recolour.py`, so the
  variants below can use it without the rest of the derived painter.

### Tops for the other materials: variations, recolours and blends

Request: "For the rest of the materials that dont have updated textures,
make them variation/recolors/combinations of the 250 i sent".

- The 476 materials no sheet draws get a top made from the drawn ones
  (`tools/slabs/variants.py`). The plan is kept in
  `tools/slabs/variants.json`: 296 recolours, 111 variations and 69
  blends.
- How a material picks its drawn top (`choose`, `_score`):
  - what its name says. Its words map to themes (`THEMES`: fire, sun,
    ice, storm, sky, water, moon, star, void, spirit, rune, bone, gold
    and others), and a shared theme counts 3. The stuff itself (Star
    Sapphire and sapphire) counts 5;
  - the same impact kind counts 4 (a metal's top looks metal), the same
    family 1;
  - the colour: minus 1 per 22 units of Lab distance;
  - *call*: each use of a top so far costs 2, and no top is used more
    than 5 times. A top with an emblem (a `ONCE` mark: a sigil, a crest, a
    clock) costs 1.5 more and is used at most twice, so no picture turns
    up again and again.
- What it becomes:
  - variation, when the colour is already close (under 16 Lab units):
    the top flipped and framed afresh (82% to 100% of it, at a new
    place), and its colour moved 45% of the way to the material's;
  - recolour: the same framing, then recoloured onto the material's
    colour. Its light and dark are kept, and its other colours turn with
    it;
  - blend, for a name with two themes that no one top has (Frozen Flame:
    frost and fire): two plain tops (no emblems) mixed in broad,
    soft-edged patches. The first is recoloured; the second keeps its
    own colours, moved a quarter of the way to the material's. The
    patches follow the first top's hollows.
- *call*: a recolour turns the picture's hues about their
  chroma-weighted mean, not their median, and keeps them within 22
  degrees of the new colour (`SPREAD`, squeezed softly by tanh). Its
  strength is measured the same way, at most 1.6 times, and its chroma is
  capped. Before this, Sulfur Lava and Methane Lake came out lime green:
  the median of a dark rock with bright lava is the rock's, so the lava
  was stretched to the cap, and its yellow turned past the new colour.
- Each variant's height map is its source's, framed and mixed the same
  way, so the relief stays the drawn material's even where the colour is
  new.
- `variants.py --plan` only adds the materials it lacks and drops the
  ones a sheet now draws. If more sheets come, the materials they draw
  change; the rest keep their look.
- The 476 were painted like the sheet slabs (`tools/maps/sheetpaint.py`
  treats a variant as a sheet top: no emissive, no cavity darkening,
  half the displacement) and uploaded. Review sheets are
  `tools/slabs/out/var_review<N>.png`.

### Material cubes in the hammer and material tabs

Request: "For materials in uis like hammer and material tabs, show them
as bevelled cubes instead of slabs. Make texture variations for uv maps of
these cubes, with proper edge weathering/detail and centered details".

- The cube (`tools/slabs/cube.py`): 2 studs a side, its edges rounded with
  a 0.17 stud radius in 3 segments, 588 triangles with smooth normals.
  - *call*: each face has its own square of the atlas (1024 texels). The
    three faces the UI shows (front, top, right) get 512 texels each, and
    the three hidden ones 256.
  - The bevel belongs to the faces it joins: each face's square runs out
    to the 45 degree line along its rounded edges, so a face's picture
    wraps over its edges and meets the next face's there. The texture is
    spread evenly along the curve.
  - *call*: the cube rides in the block model's FBX (`tools/slabs/block.py`)
    as a fourth MeshPart, "Cube", beside Block, BlockLeft and BlockRight.
    The server's import fit takes the model's turn from the parts' layout,
    and a lone cube can't fix it.
- The cube's textures (`tools/slabs/cubepaint.py`), from each material's
  painted slab top (its colour, normal, roughness and metalness):
  - Each face takes its own square from the top, so the faces differ.
  - *call*: the details are centred. A material with a drawn-once
    feature has it in the middle of the front face. That is a `ONCE`
    mark, or for a variant its source's, through the variant's flip and
    crop: 93 materials in all.
    - The feature's place is its box's middle. Eight boxes were drawn
      wide (to keep the feature out of the quilt) and miss it, so their
      places are set by hand (`FOCUS_AT`): amber's insect, arcane stone's
      sigil, comet ore's comet, oracle stone's eye, solstice stone's sun,
      the sphinx, starstone's star and the relic's clock.
    - The other faces never show the feature's middle, and show as little
      of its box as they can.
    - The swatch fills the top's depth, so a square can move only a
      little up or down. A feature near the swatch's top or bottom edge
      (the crown on crown ruby) stays near the face's edge.
  - Without such a feature, each seen face's square goes where the top
    is busiest: fine detail, colour away from the top's usual colour,
    and rare colours. It keeps apart from the squares already placed.
  - *call*: a face whose square still shares most of another seen
    face's is turned half round, so neighbouring faces don't match. The
    hidden faces take mirrored squares.
  - Edge wear, along the edges and stronger at the corners, set per
    impact kind: lighter and paler (stone most, wood least), rougher on
    stone and crystal, smoother and more metallic on metal, and chipped.
    The chips come from 3D noise over the cube's surface, so they run
    over the edges unbroken, with darker rims and a shallow dip in the
    normal map. Grime gathers just inside the worn band.
  - *call*: at the seams between faces, every map is blended over a
    narrow band to the cube's own worn colour, so the faces join without
    a visible line.
  - Output: `assets/maps/cubes/Cube<Id>_<Map>.png` and `cubes.json`.
    Metalness is written only for metals; emissive only where the slab
    glows.
- Uploads: `tools/slabs/upload.py` uploads the cube maps with the slabs.
  It writes their SurfaceAppearance looks to `assets/cubes` (synced as
  `ReplicatedStorage.CubeLooks`) and the colour map ids to
  `Shared.CubeAsset`.
- In the game:
  - `Shared.CubeSkin` makes a material's cube from the uploaded "Cube"
    part and its look.
  - `Forge.showCube` puts it in a view, turned 38 degrees and tipped 30
    to show its front, top and right faces. It replaced the slab in the
    Materials tab, the Hammer tab's slots and the picker (`Screens.Kit`).
  - Until the meshes load, the view shows a plain cube in the material's
    colour.
  - *call*: the rarity banner shows the cube too (`RarityBanner`), in a
    holder resized to fit a cube (`BannerStyles`).
  - `TexturePreload` fetches the cube maps of the equipped head, handle
    and socket.

### Stone with its flaws mended (pilot)

Requests: "As a pilot, could you try making a material look more
natural? For example, a lot of them have strange regular
cracks/lines/holes, details that are warped and unreadable. Try fixing
one texture", then "Dont redo the whole texture, just fix flaws in it.
For example, there are these strange lines that span across the whole
texture".

- A first try rebuilt stone's top from scratch, as procedural rock. It
  was dropped after the second request and is not in the game.
- `tools/slabs/mend.py` now takes the drawn top (`sheet70.top`), keeps
  it, and puts right only the flaws. Stone was picked as the pilot
  because it is one of the commonest materials.
- What was wrong with stone, and how each flaw is fixed:
  - **The lines across the whole texture.** The swatch is drawn with
    fine parallel brush lines over every plate, all running the same
    way. The height map reads each line as a groove, so the normal map
    made them show on the slab. The finest detail is smoothed across the
    way the lines run, but only where that detail runs one way. The
    plates' edges and rims (the strongest edges) are left as drawn.
    *call*: as much fine grain as was taken out is put back with no
    direction (60%), so the stone stays about as crisp as drawn.
  - **Pinholes.** These are small round black holes with a white rim.
    Each is filled in from the stone around it, with the stone's grain
    laid over the fill. Only a dark core with lighter stone all the way
    round it counts as a pinhole, so cracks, edges and shadows are left
    alone.
  - **Orange-gold flecks.** These are the specks and thin gold lines in
    the cracks, which read as glowing. They are made the stone's own
    grey, at the lightness of their neighbourhood, so a crack reads as a
    plain crack.
    *call*: broad warm patches (the drawing's light under the plates)
    are kept. Only small or thin warm bits, or strongly gold ones, are
    changed.
- The slab painter (`sheetpaint._picture70`) uses the mended top for a
  mended material. It takes the height map from the mended top too, so
  the flaws are gone from the normal map as well.
- The stone hammer parts and the stone cube follow, since both are made
  from the slab's maps.
- `python3 tools/slabs/mend.py` writes `tools/slabs/out/mend_stone.png`,
  with four rows: before, after, and the relief before and after lit
  from low on the right.

### Mending every material's flaws (in progress)

Requests: "Apply the fix on on all the other materials", then "Show the
stone slab in game", then "Just need to show a render of how it looks
like in gameplay, along with the new hammers".

- `tools/slabs/mend.py` now decides, for each drawn material, which of
  the three mends it gets (`plan`). The choice is kept in
  `sheet_cache/mend_<id>.json`, and the mended top in
  `sheet_cache/mend_<id>.png`. Both are made again when mend.py,
  sheet70.py or the material's swatch changes.
  - **Lines** are smoothed only on stone- and crystal-kind materials, and
    only when the fine detail mostly runs one way (more than 55% of it
    within one 45 degree band). Only detail running within 35 to 50
    degrees of that way is smoothed, so cross lines and grain the other
    way stay as drawn.
    *call*: 35/50 rather than a tighter 15/25. At 15/25 too many of
    stone's lines were left. At 35/50 stone matches the approved pilot
    (mean change 0.14% from it).
  - **Pinholes** are filled on every drawn material, except where holes
    are thick on the ground (more than 6 in 10,000 pixels). That reads
    as a pattern, such as pumice's pores, not a flaw.
  - **Warm flecks** are greyed only on stone- and crystal-kind materials
    that are not warm overall (at most 15% warm) and have few flecks (at
    most 8%).
  - The drawn one-off features (the sheets' ONCE boxes) are never
    touched by any mend.
  - `KEEP_LINES`, `KEEP_PORES` and `KEEP_FLECKS` (empty for now) name
    materials whose lines, holes or flecks are their look, to be left as
    drawn.
- Of the 224 drawn materials, 111 get the line mend, 204 the pinhole
  mend and 53 the fleck mend.
- Stone's slab and cube were painted again with the new mend and
  uploaded. The slab's maps are SlabStone_Color 81824247568349, Normal
  122685748398287 and Roughness 107950607817899. In Studio, `/material
  stone` puts it on the bench. The cube maps (CubeStone_*) are in the
  upload ledger only, because the game does not show material cubes
  yet.
  - Uploading regenerates every look module from the ledger. Only
    stone's three new ids were kept in `assets/slabs/stone.model.json`,
    `LookMaps.luau` and `SlabAsset.luau`. The other regenerated looks
    point at variant maps that are not uploaded, so they were put back
    as they were.
- The gameplay picture is drawn offline, from the game's own numbers:
  the camera, the bench boxes and wood, the block, the nail, the hammer's
  rest pose and size, the courtyard light preset and the bench key light
  with its shadow, over the baked courtyard backdrop. It leaves out the
  HUD, sockets, particles and Roblox's own shading, so it is a likeness,
  not a capture.

### Simpler stone, painted like the courtyard (pilot)

Requests: "It feels like the textures on the slab/hammer are too detailed
and stands out too much. Could you simplify them to match with the
textures in the background? Use stone as a pilot for this", then, while
that was under way, "Add weathering/ edge details to the slabs like that
in the bg too".

- `tools/slabs/simplify.py` takes the mended top (`mend.top`) and paints
  it calmer, the way the courtyard's textures (`tools/courtyard/atlas.png`)
  are drawn:
  - specks under 3 px (white dots, grit) are taken out with a median;
  - the inside of every drawn plate is smoothed flat while its edges stay
    where they are drawn (an edge-preserving filter, 60 px across);
  - the edges left are sharpened again, so the plates read as crisp
    painted shapes and not as a blur;
  - the lightness is drawn toward the material's mean (70% of its spread
    kept) and the colour a little toward its mean colour (70% kept), so
    no plate jumps out the way the drawn highlights and black gaps did.
  - The height map is made from the simplified top, so the normal map
    shows the plates' bevels and no grain either.
  - The one-off features (sheet70's ONCE boxes) are kept as drawn.
    Stone has none.
- *call*: the drawn plates are kept, not redrawn as courtyard flagstones,
  so stone still reads as the same stone. Two other ways were tried and
  dropped: cutting the top into plates and filling each with one flat
  colour read as a flat map with no stone left in it, and plain smoothing
  without sharpening the edges again looked foggy.
- The slab painter (`tools/maps/sheetpaint.py`) uses the simplified top
  for a material in `simplify.SIMPLE`, which holds only stone for now.
- **Edge weathering** (`sheetpaint.weather`), for simplified slabs only,
  placed by each texel's distance to the block's real edges:
  - a pale worn bevel along the top's edges (0.13 studs wide), rounded
    over in the relief and a little smoother;
  - chips broken off the top's edges: paler stone inside, a dark lip
    where it broke, sunk a little;
  - a few short cracks running in from the top's edges, on the top only;
  - the sides darker toward the bottom, as the courtyard's stones are;
  - a little dull olive moss in some of the chips and cracks, as in the
    courtyard's flagstones.
  - *call*: the wear is kept to the top and the band just under it. The
    sides are only 0.42 studs high, so wear from both of a side's edges
    covered it, and cracks there made a net of fine lines (the regular
    cracks asked away before). The first moss read lime green under the
    bench light, so it is a dull olive.
- The stone hammer's maps were made again from the new slab
  (`sheet_derive.make` for stone alone, its UVs checked against the
  uploaded mesh). The hammer has no edge weathering of its own: it keeps
  the light edges and dark creases its paint already had.
- `LookTone` for stone was measured again from the new colour maps: slab
  0.312, hammer 0.415. A calmer map has a lower bright end, so the game
  dims it less and the stone shows a little lighter than before.
- Uploaded:
  - the slab's SlabStone_Color 111814264634764, Normal 86009056306845 and
    Roughness 108525702922157, which replace the mended maps' ids above;
  - the hammer's MeshyHammer_stone_Color 139652438424450, Normal
    127574153814056 and Roughness 129942404449544 (its metalness map was
    unchanged).
  - The upload regenerated every look module, so as before only stone's
    ids were kept, and the hammer's modules were checked to change only
    for stone.
- `python3 tools/slabs/simplify.py` writes `tools/slabs/out/simple_stone.png`:
  the mended top, the simplified top, and both reliefs lit from low on
  the right.

### Stone: lower contrast, a crack net that is not regular, half way back

Requests, after the simpler stone above: "Even closer to the style, reduce
contrast and make the crack pattern less regular", then, while that was
under way, "a bit too simplified, the middle between the before and after
should be ok".

- The drawn stone is a net of plates of much the same size, with a dark
  seam round each: that even net was the regular crack pattern. In
  `tools/slabs/simplify.py` the seams now stay only in irregular patches
  (45% of the top, about a quarter of the top's depth across) and, along
  each, in broken lengths. Elsewhere they are filled in and the plates'
  light and dark is kept at 45%, so that stretch reads as plain stone.
  The picture is also pushed about by a couple of pixels first, so the
  seams that stay do not run dead straight.
- Contrast: 60% of the lightness spread is kept (it was 70%) and 65% of
  the colour spread.
- *call*: "the middle" is taken as half of the drawn grain mixed back
  into the smoothed top. A version that went all the way (plates flat,
  cracks drawn in as thin lines) was the one found too simplified. The
  lower contrast and the broken net from the first request are kept.
- The height map follows the same patches: the relief is kept at 70% of
  its depth where the seams stay and 45% of that where they were let go.
- The slab's edge cracks (`sheetpaint.weather`) wander: the cells they
  follow are pushed about by up to 0.12 studs, and their width comes and
  goes along them.
- The hammer: a simplified material's hammer keeps 75% of its paint's own
  light and shade (`material_look.SHADE_SIMPLE`). The base model's handle
  wrap and the creases between the head's plates stood out as an even net
  of lines over the calm stone.
- *call*: tone. A calmer map has a lower bright end, so the game's dimming
  (LookTone) lifts it. Measured as it is, the hammer would show about a
  third lighter than the original stone hammer, standing out more, not
  less. `tools/tone.py` now holds the stone hammer's value (`HELD`) at
  0.477, the value that shows it as bright on average as before. The
  slab's measured 0.286 shows it at 104% of its old brightness, so the
  slab keeps its measured value.
- Uploaded:
  - slab: SlabStone_Color 136741537500306, Normal 113271955943948,
    Roughness 82696654506996;
  - hammer: MeshyHammer_stone_Color 121839093931493, Normal
    90999160069853, Roughness 109484676692347.
  - These replace the ids in the section above. As before, only stone's
    ids were kept from the regenerated modules.

### Every material simplified and weathered, by kind

Request, after the stone above: "Now, do this to all other materials as
well, including the edge/weathering detail".

- `tools/slabs/simplify.py` now simplifies every material whose top is
  drawn in the 70-sheet set or made from drawn tops (the variants): all
  700. Each kind (`sheet70.kind`) has its own settings over stone's
  (`simplify.KIND`):
  - wood keeps more of its seams (70% of the top, 70% of each seam's
    length) and of its grain (60%), since a wood's grain is drawn as its
    seams; with stone's settings it was left a plain orange board;
  - metal keeps more of its brushing and is calmed less (75% of the
    lightness spread);
  - crystal keeps more of its facets, is calmed less (80%) and keeps more
    of its colour (80%).
- New step, **glint**, for metal (0.6) and crystal (0.5): the thin bright
  streaks of brushing and the star flares are taken down (a top-hat of
  the lightness, 7 px across), so their shine is in broad soft light, not
  in lines. Stone and wood have none.
- *call*: the settings were picked on before/after sheets of sample woods,
  metals and crystals. The first try with stone's settings flattened
  every wood and metal to one colour.
- Edge weathering (`sheetpaint.weather`) by kind (`sheetpaint.WEAR`):
  - stone as before;
  - wood and metal: no cracks and no moss, the worn rim and the darker
    lower sides only;
  - crystal: 70% of stone's cracks, no moss, half the darkening low on the
    sides.
  - *call*: only stone grows moss, as in the courtyard; a cracked board or
    bar read as broken, not worn.
- Hammers: every material's hammer parts were made again from its new
  slab (`sheet_derive`, maps only; a hammer whose UVs no longer match its
  uploaded mesh is skipped). They keep 75% of their paint's own light and
  shade (`material_look.SHADE_SIMPLE`), as stone's did.
- *call*: tone. A calmer map has a lower bright end, so the game's dimming
  (LookTone) would lift it and the calm looks would stand out more, not
  less. Each look's tone value is held at the one that shows it as bright
  on average as it was before (`tools/tone_held.json`, read by
  `tools/tone.py`), unless the measured value is within 0.005 of that.
  Held this way: 654 of the 699 slab looks and 594 of the 699 hammer
  looks (stone keeps the values it was given before). LookTone now holds
  700 slabs and 701 hammers; their bright end runs from 0.083 to 0.928,
  median 0.631.
- *call*: no black hammers. The darkest calm slabs (obsidian,
  titanobsidian, voidwood and nine more) made hammers whose bright end
  fell to about 0.11, under the floor the Tone spec keeps for hammers
  (0.15) and darker than the user's earlier ask for lighter blacks
  everywhere. The look a hammer wears is lifted in linear light, its hue
  kept, until its bright end is at least 0.09 (`material_look.DARK_FLOOR`;
  the relief is taken before the lift). The slabs keep their own colour.
  Twelve hammers' colour maps changed and were uploaded again; the
  darkest hammer now reads 0.167.
- The variant materials' new tops ship with this upload: their looks
  still wore the old procedural paint's maps. As every 70-sheet top, a
  variant glows only as drawn: its old glow mask is dropped, and its glow
  colour goes to `SlabAsset.glows` for the round glowing pieces.
- Uploaded: 2,244 slab maps for 701 looks (the 700 slabs and the nail),
  the slab block model again (it now carries the nail's two meshes), and
  2,253 hammer maps for 700 looks. The material cubes were not uploaded
  (`--no-cubes`); a last pass with no names found nothing left, and the
  hammer uploader's dry run has 0 to upload. The ids are in `tools/slabs/uploaded.json` and
  `tools/hammers/uploaded.json`, and in the looks and modules made from
  them.

### No chips under the edges

Request, with a picture of the oak slab's front edge: "Is the black spots
below the edge caused by the edge weathering? If so, remove them for all
textures".

- Yes. The weathering broke small chips out of the top's edge, each with
  a dark lip where it broke, and on the slab's front these showed as a
  row of black notches just under the rim.
- The chips are gone from every painter: the slab weathering
  (`sheetpaint.weather`), the nail (below) and the material cubes
  (`tools/slabs/cubepaint.py`, which had chips with a dark rim on every
  edge). The moss that grew in chips now grows only in cracks.
- The hammers had no chips of their own.
- The worn rim (the pale rubbed bevel) and the rest stay.
- The material cubes were not painted again or uploaded: their maps have
  not been uploaded yet, and the next cube paint has no chips.

### A textured nail

Request: "Add suitable texture and edge weathering to the nail too based
on the similar style".

- `tools/slabs/nail.py` models the nail as the bench draws it
  (StationRenderer's sizes): an octagonal head, square to the bench,
  on a neck, and a square shank, corner on, tapering to a pyramid point,
  with a cap for a snapped nail. That is 60 triangles for the head and 14
  for the shank, every flat facet a chart on one 1024 atlas at 320
  texels a stud.
- Its paint, from where each texel is on the nail, so it runs on across
  the seams:
  - calm mid-grey steel with broad soft light and dark and a faint grain,
    nothing that reads as a line;
  - its convex edges rubbed to bright bare steel: the head's top and rim
    (where the hammer lands) most, the underside least. The band widens,
    thins and breaks along each edge, so it is never an even outline;
  - the top polished at its middle and dented round by blows;
  - a little warm grime where the head meets the shank, and a few soft
    round rust spots on the underside and the shank;
  - a snapped nail's cap is a bright fresh break.
- *call*: a low metalness (0.25, more where rubbed). A high one mirrored
  the bright sky and washed the nail out to white.
- The two meshes go out with the block's FBX as two more MeshParts
  (NailHead, NailShank), so the server's import fit
  (`Server.Systems.SlabMeshes`) places them with the block's, as it does
  the cube. Their look is `ReplicatedStorage.NailLook`
  (`assets/nail/NailLook.model.json`, written by
  `tools/slabs/upload.py`).
- `Client.Controllers.StationRenderer` swaps the part-built nail for
  clones of the two meshes, each wearing the look, as soon as they are
  loaded. Until then, or if they never load, the part-built nail stays.
  `Client.Controllers.TexturePreload` fetches the nail's maps first.
- The bench's tone (`Client.Controllers.BenchTone`) dims the nail by its
  own value (`LookTone.nail`, measured by `tools/tone.py`).
- Uploaded: Nail_Color 72703382096722, Nail_Normal 108881854842924,
  Nail_Roughness 120600431124632, Nail_Metalness 81416115283120, and the
  block model again with the nail's two meshes (89155775166022).

### No anvil before the forge

Request: "could you remove the box and anvil here?" (with a picture of the
anvil on its wooden block in front of the forge).

- `tools/courtyard/build.py` no longer places the stave block, the anvil
  on it or the small hammer lying on it. The stone working ledge behind
  them now shows.
- *call*: the crate to their left and the bucket stay. "The box" read as
  the wooden block the anvil stood on, the box in the picture.
- The light was baked again (`tools/courtyard/bake.py --look`: 446179
  samples, 9 lamps, the bench view as even as before) and the courtyard
  exported and uploaded again: "Nail Courtyard" 80754241078558. The atlas
  did not change (137310328726630). `src/shared/CourtyardAsset.luau` and
  `tools/courtyard/lighting.json` follow.
- The part-built courtyard (`Server.Systems.Stations`, used until the mesh
  loads or if it never does) lost its anvil block too.
- `props.anvil`, `props.stave_block` and `props.hammer` are kept in
  `tools/courtyard/props.py`, unused.

### One block mesh for every material

Request: "Never mind, no need for the mesh modification of slabs, just a
single slab mesh with different textures is enough" (after "Remember to
model details on slab meshes too based on its textures, like mushrooms
and vines and indents, etc.").

- Every material stays on the one block mesh (`tools/slabs/block.py`:
  Block, BlockLeft, BlockRight) and differs only by its maps. Its painted
  relief is in its normal map.
- *call*: `tools/slabs/relief.py` (carved tops from the height maps,
  never uploaded) is kept, unused.

### No Profile tab, no subtitles

Asked for: "Remove the profile tab. Remove the subtitles, like "combine 3
materials to.." and "collected materials used to...""

- The sidebar holds three tabs: Work, Hammer, Materials. It is sized from its
  tab list, so it stands three tiles tall, still centred on the left edge.
  The Profile card (src/client/Screens/ProfileCard.luau) is deleted, with its
  page and its hooks in Menu; State.Tab no longer has "profile". The
  "profile" icon stays in IconData: the icon atlas uses it as a fallback.
- The lines under the titles are gone: "Combine 3 materials to make your
  hammer." on the Hammer tab and "Collected materials used to build your
  hammer." on the Materials tab.
- *call*: the select-material popup's line under its title ("Determines
  Power (depth per hit)." and the like for Handle and Socket) is a subtitle
  of the same kind, so it is gone too.
- *call*: the Materials title moves down a little to sit level with the
  cubes icon beside it, and the popup's title moves down a little to sit
  between its icon and the close button. The Hammer tab's title stays where
  it was, level with the hammer's name across the card.
- Seen in the offline UI renders only.

### Combine and Auto Add centred

Asked for: "Center the combine and auto add button"

- The two buttons as a pair already sat centred under the three slots
  (reference x 220 to 962, centre 591, the slot row's centre is 591.5), and
  each sits level between the divider line and the card's bottom edge. What
  was off was inside each button: the anvil and "Combine" sat about 19
  reference pixels right of the button's centre, the spark and "Auto Add"
  about 3 right.
- Each button's icon and word now move together so the pair is centred in
  its button (HammerPage: Combine's icon at x 307 to 383 and word at 401 to
  621, Auto Add's at 764.5 to 806.5 and 820.5 to 942.5). Measured on the
  offline render, both are within half a pixel of centre across and about
  2 pixels down.
- *call*: the sizes stay as drawn. Centring them through the label's own
  text-icon layout (Forge.textIcon) was tried and dropped: it made both
  words about a fifth bigger and the spark smaller.
- *call*: the boxes are placed by hand, on the measure that each word fills
  its box (both are sized by their width). If Roblox draws a word a few
  pixels narrower, that pair sits that much left of centre.
- Seen in the offline UI renders only.

### Every hammer is the basic hammer

Asked for: "for the hammers, just use the basic hammer you made yourself for
all hammers, with material changes only changing the texture of parts of the
hammer", then "remove the gem for the socket part. instead, the material that
is equiped in socket changes the gold parts of the orginal hammer model, which
are the rings at the bottom and the part right below the hammer"

- Every hammer is now drawn with the basic hammer's shape (tools/hammers/
  basic.py), without its gem, as five meshes (tools/slabs/basichammer.py):
  the head, the cup under it, the shaft, the two bands under the cup (the
  collar) and the two bands at the grip with the foot (the grip).
- The head wears the head material's slab look, the shaft the handle
  material's, and the cup, collar and grip (the gold parts) the socket
  material's. A hammer that is not a build wears its own material on all
  three.
- *call*: the parts wear the slabs' own looks, the same SurfaceAppearances
  the blocks wear, rather than new textures painted for each hammer. Their
  UVs land inside the slab's top face, clear of its weathered rim, at the
  slab's own density, so a part shows its material at the size the slab
  does. No new images were uploaded.
- *call*: how the pattern is laid on. The head is unrolled round its length:
  its length runs along the slab's (a wood's grain runs along the head), and
  the front half and the back half mirror each other, so the pattern meets
  itself along the middle of the top and the bottom with no seam. Each
  striking face is laid flat on its own. The shaft is unrolled with its grain
  down the handle and its seam at the back. The cup and the bands are
  unrolled round, with their seams at the back.
- The five meshes were uploaded with the block's model (it is now asset
  121678760322421), so the server loads them with the block (Server.Systems.
  SlabMeshes) and they need nothing new to load.
- The head and the cup grow with a hammer's size; the shaft and the grip keep
  theirs, and the collar moves down with the cup's foot (Client.HammerModel).
- *call*: Config.BASIC_HAMMER (on) switches this on. While it is on, the
  per-material hammer meshes and the socket meshes are not loaded at all, so
  their 700 meshes no longer download, and texture preloading fetches the
  equipped hammer's three slab looks instead. Until the block's meshes
  arrive, a hammer shows the older part-built design.
- On the bench, the parts are dimmed by their slab's measured brightness,
  as the blocks are (Client.Controllers.BenchTone, ToneSlab). A mutated
  part's tint now stays on top of that dimming (ToneTint); before, the
  dimming replaced it.
- Review render: tools/slabs/out/basichammer.png (offline, not Roblox's
  renderer), with three builds (pine, balsa, birch; granite, oak, gold;
  obsidian, birch, asteroid iron).

### The picker fills the Build page; Materials header and glow

Request: "this pop up shouldnt be a popup, it should replace and fill the
build a hammer UI tab behind it while it is open instead. also, for the
build a hammer tab, put the hammer icon to the left of the  Build a Hammer
title. also, remove the seperator line between the ingredients and the
hammer".

Request: "for materials, remove the leaves icon behind it and flush the
title to where the leaves icon is. also, remove the diamond behind each
material, make it a glow instead like when it is being selected in the
smaller icons".

- The material picker (Client.Screens.Picker) is no longer a popup. There
  is no dim behind it. While it is open it takes the Build sheet's place
  and the Build sheet hides. Closing it (the cross, or Select / Remove)
  brings the Build sheet back, and so does opening the Hammer tab again.
- *call*: the picker's sheet has the Build sheet's look, size and corners,
  so it reads as the same page changing. Its slot icon and "Select Head
  Material" sit where the page has its hammer icon and title.
- *call*: it is built at the size it is shown, so cards, lettering and
  rims keep their sizes. The extra width gives the grid six columns
  instead of four (the cards are the same size), and gives the chosen
  material's side panel more room. The cards and the stat box use the
  Build page's lighter card look.
- The Build page has the hammer icon to the left of "Build a Hammer". The
  line between the slots and the hammer is gone. The line above Combine
  and Auto Add stays.
- *call*: the hammer preview stops turning while the picker covers it.
- Materials: the sprig is gone. The cubes icon and the title moved left, so
  the icon starts where the sprig was.
- Materials: the rounded diamond behind the chosen material is gone. In its
  place is a soft round glow in the material's rarity colour, at the same
  strength as a picked card's glow. *call*: it wraps the slab in the same
  proportion as a card's glow wraps the card's slab.
- Review renders (offline, not Roblox's renderer): the Build page, the
  picker open on the Head slot, and the Materials tab.

### Subtler wear on the nail

Request: "the weathering on the nail is too bright, it should be subtle".

- The nail's rubbed edges (tools/slabs/nail.py) were near-white bare steel:
  a worn edge went 90% of the way to #B4B8C0, and was much shinier and
  more metallic than the rest, so it caught the sky. Now a worn edge goes
  70% of the way to #878B94, a shade over the steel (#5F636B). The worn
  band is narrower (0.035 studs at its widest, was 0.05), and the polished
  middle of the head's top is fainter. The edges are now only a little
  smoother and more metallic than the steel.
- The steel itself, the dents on the top, the grime under the head and
  the rust spots are unchanged. A snapped shank's fresh break keeps its
  bright colour (BREAK), because it is a break, not wear.
- The new colour, roughness and metalness maps are uploaded and in
  ReplicatedStorage.NailLook (assets/nail/NailLook.model.json) and
  Shared.LookMaps. The normal map did not change, so its asset is the same.
  The nail's meshes did not change either.
- *call*: the nail's bench dimming (Shared.LookTone nail, 0.156) is held
  where it was. Measured anew, the subtler edges would lower its bright end
  to 0.133. The bench would then dim the nail less, and its steel would show
  lighter than before. tools/tone_held.json now holds the value ("nail"),
  and tools/tone.py keeps it.
- Review render: the nail before and after, offline (not Roblox's
  renderer), from the front and from above.

### Fix: the bench kept the old hammer

Report: "the hammer isnt loading in game even though it does show in the
hammer tab" (screenshot: the bench showing the old part-built design, a
block head over round discs on a long plain handle).

- Cause: the bench builds its hammer when the station appears, and again
  when Client.HammerModel's LibraryChanged fires. For the slab meshes
  (which bring the basic hammer's five parts), that fired once, when the
  folder itself reached the client. The server parents the folder only
  once it is full, but on a client a folder's parts can replicate a moment
  after the folder. The hammer's five parts are the last in it. If they
  weren't there yet, the bench built the fallback design and nothing told
  it to try again. The Hammer tab builds its preview each time it opens,
  by when the parts had arrived, so it showed the basic hammer.
- *call*: this is worked out from the code and the screenshot. The
  replication timing can't be reproduced offline. Two things back it:
  the tab and the bench build with the same code and the same hammer id,
  and the nail's meshes, earlier in the same folder, did load.
- Fix: the slab-mesh and socket-mesh folders now redraw the hammers when
  they arrive, and again for every part that arrives after them (once per
  frame, however many come). A folder that is already there when
  HammerModel loads is watched as well. A bench whose hammer is already
  right doesn't rebuild, because its key hasn't changed.
- The nail on the bench had the same weakness: it waited for the folder,
  not for its two meshes. It now waits for NailHead and NailShank too.

### A calmer colour grade

Request: "could the saturation/contrast be toned down abit?"

- *call*: read as the whole game picture, which the screenshot before the
  request showed (bright orange planks, pink brick). That picture comes
  from one grade, the ColorCorrection effect in Lighting
  (default.project.json). The menus are not graded, so they don't change.
- Saturation 0.4 → 0.25 and Contrast 0.35 → 0.2: about half the boost
  each, so the colours stay warm and lively, only less loud. Brightness
  and the warm tint are unchanged.
- The boss arena grade (Client.Controllers.BossArena) still adds on top
  of this one in a boss fight. Boss fights are switched off.
- Review: the last screenshot regraded offline, before and after. It undoes
  the old grade and applies the new one with simple formulas, so it is an
  approximation of what Roblox does.

### Saturation back; fix: the first slab and the hammer glowing white

Request: "bring back the saturation to how it was. however, there seems to
be a bug where the first material the player encounters when opening the
game is glowing white, same with the hammer for awhile"

- Saturation is back to 0.4. *call*: Contrast stays at the calmer 0.2,
  since the request asked only for the saturation.
- Cause of the glow: a painted part drawn before its images have arrived
  shows bare white. On the bench, the yard's light draws things about 2.6
  times brighter than their paint (Config.BENCH_TONE). Painted looks are
  dimmed to make up for that (Client.Controllers.BenchTone), but a bare
  white part isn't, and it goes past the bloom threshold (1.7), so it
  glows. Every later slab was already held back, unseen, until its paint
  was in (TexturePreload.ready). The slab already on your bench when you
  join and the bench hammer never were. They glowed until their images
  finished downloading.
- The slab on your bench when you join is now held back the same way. If
  its paint isn't in, it stays unseen (with its nail) and drops in with
  its dust once the paint is in. *call*: it waits at most 10 s
  (PAINT_WAIT) and then shows anyway. The later slabs' limit can't apply:
  the hammer is already swinging when you join, so that limit would have
  let the slab show at once.
- A new hammer on your bench is built unseen. It goes on once the looks
  its parts wear are in. *call*: while the basic hammer's meshes are
  still on their way, the stand-in design waits as well, so the old part
  design no longer shows first. On a change of hammer, the previous one
  stays until the new one is ready. Here too the wait is at most 10 s.
- Other players' benches are unchanged, as with the later slabs before.
- The two timing rules are in Shared.Logic.PaintWait, with a spec.

### Control nerfed; a handle commoner than the nail makes it hard to time

Request: "nerf control of material all around. make it balanced such that
being able to properly hammer in a material of a higher rarity becomes a
challenge if the material of the handle is less rare than it"

- Control is smaller everywhere. A handle used to widen the windows by a
  quarter for every tenfold of the power its material strikes with, up to
  x2.2. It now widens them by a tenth, up to x1.6 (Config.CONTROL_SCALE,
  Config.CONTROL_MAX). A specialist handle of 1 in 100 gives x1.15, of 1
  in 10,000 x1.29, of 1 in a million x1.43, and the rarest x1.58. The
  starter's balsa handle gives x1.04 (was x1.11). Mutations still multiply
  the bonus, up to the new cap. The materials' own hammers (no parts)
  keep the old power curve (Stats.window).
- *call*: the smaller curve was chosen so that a handle as rare as the
  nail no longer makes up for that nail's own tightening (x0.88 per decade
  of its rarity). Before, a 1-in-a-million handle on a 1-in-a-million nail
  played about as wide as the starter on balsa (x0.97). Now it plays at
  x0.67, and at 1 in 10,000 at x0.77 (was x1.04).
- The windows now narrow by how far the nail is past the **handle's**
  rarity, not the head's (Run.handleGap, Run.handlePast; the same eased
  decades, Config.WINDOW_PER_GAP, the floor Config.WINDOW_MIN). The head
  still sets how many hits a nail takes and how far a glancing hit bends
  it, as before (Run.gap, Run.past). So a rare head on the starter handle
  drives rare nails in few hits, but those hits are hard to land.
  Examples, window size against the plain base (before -> now):
  - a 1-in-10,000 head on balsa, a 1-in-100 nail: x0.86 -> x0.41
  - a 1-in-a-million head on balsa, a 1-in-a-million nail: x0.51 -> x0.10
  - a head and a handle both of 1 in 10,000, a 1-in-a-million nail:
    x0.37 -> x0.27
  - the starter on a 1-in-100 nail: x0.48 -> x0.41
- *call*: the handle's rarity is its material's, without the mutation
  (Build: `handleRank`). A mutation already widens the windows. Counting
  its odds too would let a mutated common handle time nails thousands of
  times rarer than its material.
- *call*: the handle's rarity counts whatever its specialty. The request
  names the material's rarity. A non-control handle already gives only
  half the control bonus (PART_OFF).
- The Materials card's line for the handle now reads "The handle sets
  control; nails rarer than it are harder to time."
- Specs: the new control curve and cap (Parts), the handle's rarity in a
  build and in a material hammer (Build), and in Run: the windows narrow
  past the handle whatever the head, a handle as rare as the nail leaves
  the windows alone whatever the head while the head still sets depth,
  a rare nail is a challenge for a common handle with the rarest power
  head, and no control handle as rare as its own nail gets above x0.9.

### Money, a potion market, potions, and Robux

Request: "re-add money. add a market with a rotating shop of potions.
potions come in different tiers. the smaller tiers are simple effects like
bonus luck or power or control for a few minutes, and come in higher stock
and higher chance. the higher tiers increase these effects but come in
lower stock and is rarer. more unique effects also appear at higher ranks,
like a potion that doubles auto hammer's rarity cap for a few minutes, one
that causes all auto strikes to hammer in materials in one shot, one that
makes the next material encountered have extreme luck to the point of
almost always encountering a material above the current socket's rarity
is, one that increases hammer swing speed, one that instantly hammers in
the current material, and much more. These potions can all be bought with
money. also, add gamepasses, starter packs, buying packages of random
potion packs (potion packs give a random potion based when opened, based
on potion rarities. better potion packs have a higher chance of giving
better potions),  a join group to use auto, and a tab that appears if you
fail to hammer in a material, asking if you want to retry it for robux."

Money
- Every material broken pays coins, rarer ones more: 10 x chance^0.4,
  rounded (Market.pay; Config.COIN_BASE, COIN_EXP). 1 in 2 pays 13, 1 in
  100 pays 63, 1 in 10,000 pays 398, 1 in a million 2,512, 1 in 100
  million 15,849. A Gilded/Twin double pays again. *call*: the curve is
  gentler than rarity itself, so commons still add up.
- Coins show in a brown pill right of the luck pill at the bench, and on
  the Market page. Profile v10 adds coins at 0. *call*: coins from before
  v8 were already gone and are not brought back.

Potions (Config.POTION_KINDS, POTION_TIERS; Logic/Potions)
- Six tiers: Common, Uncommon, Rare, Epic, Legendary, Mythic. A higher
  tier is stronger, rarer in the market and has less stock.
- Common and up: Luck, Power, Control. At Common, luck x1.1, power
  x1.25 and control x1.1, for 3 minutes. At Mythic, luck x2, power x6
  and control x1.5, for 10 minutes. (Luck was x1.25 up to x8 until the
  nerf below.)
- Uncommon and up: Midas (coins x1.5 to x5).
- Rare and up: Haste (the hammer sways x1.15 to x1.5 as fast; AUTO
  strikes follow the sway, so they speed up too) and Mutagen (mutations
  x2 to x8 as likely).
- Epic and up:
  - Overdrive: AUTO's rarity cap x2. *call*: x4 at Mythic.
  - Twin Finds: a 25%, 50% or 100% chance that a find comes twice.
  - Steady Hand: no nail snaps. Bend is held under the snapping point
    and off-centre hits stop counting at 2.
- Legendary and up:
  - Sledge: every AUTO strike that isn't a miss drives its nail home.
  - Fortune: the next 1 nail (Legendary) or 3 nails (Mythic) are rolled
    with luck enough to land rarer than your socket's material 95% / 97%
    of the time.
  - Instant Drive: the nail on the bench (Legendary) or the next 3
    (Mythic) are driven home at once, with their finds and coins.
- Fortune nails not yet driven are kept in the profile and come next
  time if you leave first. The ones already rolled are kept as the
  materials they came out as, so leaving and rejoining can't roll them
  again. Changing hammer doesn't reroll them either. A Fortune nail
  that's lost and bought back with a retry still counts as one.
- *call*: "the current socket's rarity" is read as the hammer's socket
  part. Fortune's luck is that share times the chance of the next rarer
  material in play (Potions.fortuneLuck). The nail already on the bench
  isn't changed; the ones after it are.
- Stacking: different kinds all work together.
  - Drinking the same kind at the same tier adds its time.
  - A stronger tier takes over. The weaker one's time left is kept at
    what it's worth in coins of the stronger one (price per minute), so
    an hour of Common Luck becomes about 12 seconds of Mythic Luck, not
    an hour of it. *call*: found in review; plain "keeps the time left"
    let a pile of cheap potions become a long strong one.
  - A weaker one is refused while a stronger one works.
  - *call*: a potion's time stops at 60 minutes (POTION_MAX_MINUTES).
  - Fortune can't be drunk while an earlier Fortune still has nails to
    come, or in a boss fight.
- *call*: timed potions only run while you play. The server keeps
  `lastSeen` and moves the clocks on by the time you were away when your
  profile loads.
- Working potions show as round chips above the luck pill with their time
  left, and a star chip counts the Fortune nails to come. Luck potions
  show in the luck pill. AUTO's caption shows Overdrive's reach.
- The server applies every boost (Stats.forProfile). The client predicts
  with the same stats.

The market (Logic/Market; Systems/Shop)
- Six offers, new every 10 minutes (Config.MARKET). Each offer's tier is
  drawn by the tiers' weights (40, 27, 17, 10, 4.5, 1.5), its kind evenly
  among that tier's, never the same potion twice.
- *call*: the offers depend only on the time, so every server shows the
  same ones.
- *call*: stock is per player: each offer can be bought up to its tier's
  stock (10, 6, 4, 2, 1, 1) each rotation, twice that with the Big Market
  pass. Nobody can buy a shared stock out from under others.
- Buying names the potion you saw, so a click at the moment the market
  restocks buys nothing rather than whatever is new in that slot.
- Prices: a tier's price (150 up to 150,000 coins) times its kind's cost.
  The rarer kinds cost x1.25 to x2. *call*: the prices are first guesses.
- The Market tab (a fourth tile in the sidebar) has two views.
  - Potions: the six offer cards (tier, flask, what it does, how many are
    left to you, a coin price button), a "New stock in m:ss" clock, and
    your potions and packs on the right with Use / Open buttons.
  - Robux Shop: the starter packs, the potion pack packages, the game
    passes, your retry credits, and every pack's odds.

Robux (Systems/Store)
- Game passes (Config.PASSES):
  - 2x Money: coins x2.
  - Lucky Forge: luck x1.5.
  - Long Brews: potions last x1.5.
  - Big Market: market stock x2.
  - Passes are looked up at every join, and granted on a purchase in game.
- Starter packs, one each per player (Config.STARTER_PACKS). *call*: their
  contents and prices.
  - Starter Pack: 25,000 coins, 2 each of Rare Luck, Power and Control,
    and 3 Basic packs.
  - Forger's Bundle: 200,000 coins, 2 Epic Luck, an Epic Overdrive, an
    Epic Twin Finds, and 3 Greater packs.
  - The button says Bought once you have one.
- Potion packs: Basic, Greater, Mythic. Each opens to one potion: its tier
  is drawn by the pack's weights, its kind evenly among that tier's.
  Better packs weigh the higher tiers more; Mythic odds are 0.1%, 1% and
  8%. They come in packages of 3 or 10 (Config.PACK_PRODUCTS). Opening
  one shows what came out.
- *call*: every pack's odds are on the page beside the buttons. Where
  PolicyService says paid random items aren't allowed, packs and starter
  packs (which hold packs) say Unavailable and the server refuses them.
- A starter pack or a retry is prompted one at a time.
- Developer products are granted in ProcessReceipt:
  - once per purchase id (the profile keeps the last 200). The grant and
    its receipt id go into the profile together, before anything that
    could fail (notices, the bench), so a repeat never grants twice;
  - only reported as granted after the profile with the grant is saved
    (PlayerData.saveNow). If the save fails, Roblox asks again and the
    grant isn't repeated.
- Every product and pass id is 0 until it's made on Roblox (see Not
  done). *call*: in Studio a 0 id grants at once for free so everything
  can be tried. In a live game the button says "That isn't on sale yet".

Retrying a lost nail
- When a nail snaps, a card on the right of the bench asks "Retry the
  nail?" for 20 s (Config.RETRY_WINDOW). It shows
  the material and its chance.
- The button uses a retry credit if you have one that covers the nail
  ("Use Retry (n)"). Otherwise it buys one for Robux, priced by the
  material's rarity (Config.RETRY_PRODUCTS): R$9 for anything commoner
  than 1 in 1,000, R$29 up to 1 in a million, and R$79 for rarer.
- A credit bought for this nail brings it back at once (Run.retry): the
  same material goes back on the bench, fresh, after its breather, and
  the nail that came instead waits at the front of the queue.
- *call*: a credit covers its band and every commoner one. The server
  always sells the band of the nail you actually lost.
- While the Robux prompt is open, that nail's 20 s stop (for up to two
  minutes). Closing the prompt without buying starts a fresh 20 s. A
  retry bought goes to the nail it was bought for. If another nail was
  lost in the meantime, or the window ran out, the credit is kept for
  the next lost nail.
- *call*: no card for materials commoner than 1 in 10 (RETRY_MIN_CHANCE),
  so commons don't nag, and none for a boss's material.

The group gate for AUTO
- With Config.GROUP_ID set, only group members can use AUTO. Pressing
  AUTO otherwise shows a card with Join Group, which opens Roblox's own
  join prompt. The server then looks again (GroupService, not the cached
  IsInGroup) and AUTO turns on once you're in.
- The server refuses AUTO strikes from non-members (the "InGroup"
  attribute, set at join and on request). This only stops ordinary
  clients: a modified one could time plain strikes itself. Membership is
  looked up again only at join or when Join Group is pressed.
- *call*: with GROUP_ID 0, as now, there's no gate.

QA commands (Studio, or allowlisted ids)
- /coins N, /potion id N (or /potion all), /pack id N, /pass id (toggles
  a pass), /retry N.

Specs
- Potions: drinking, stacking, time caps, every boost with the passes,
  Fortune's luck, pack odds and draws.
- Market: pay, rotations, offers, stock, buying, the Big Market pass,
  retry bands and credits.
- BenchPotions: the run with Haste, Overdrive, Sledge, Steady Hand,
  Fortune, Instant Drive and a retry.

### Material cubes show their painted textures

> "alot of the material textures dont show up in the cubes"

- Cause: a menu cube shows its material's painted maps only when that
  material has a cube look (a SurfaceAppearance in
  ReplicatedStorage.CubeLooks, or a colour map in Shared.CubeAsset).
  Only one material had one, so the rest fell back to a plain cube in
  the material's colour and Roblox material (Forge.cubeModel).
- Fix: every material's cube maps (tools/slabs/cubepaint.py: colour,
  normal and roughness, plus metalness for the 143 metals, cut from its
  slab with worn edges) are uploaded: 700 cube looks, 2,243 maps in all. `assets/cubes` now holds 700
  SurfaceAppearances, `CubeAsset.colorMaps` a colour map for each (worn
  as a plain texture if a look is missing), and `LookMaps` lists them
  for preloading.
- *call*: the plain cube stays as the fallback, for a material added
  later before its cube is painted.

### Second simplification pass; the busiest pictures replaced

> "Do a second simplification pass on all these ones. Remove clockwork
> brass, primordial ruby, sphinxstone, timeworn relic textures and any of
> its recolors/modification ones instead, and replace them with a recolor
> of a simpler, fitting one"

> "Do it for Threshold Stone's griffin, Ancient Wood's mushrooms, Galaxy
> Bonsai and First Tick's clock ones too"

> "Drakefire ones too"

> "The normal brick can keep its brick texture, just its variations change"

> "Replave witchwood ones as well"

- "These ones" are the materials in the four galleries of slabs with a
  picture on them: creatures, insects and fossils; mushrooms and flowers;
  leaves, berries and lanterns; carvings, clocks, suns and stars.
- New module `tools/slabs/simplify2.py`. The slab painter
  (`sheetpaint._picture70`) takes a listed material's top and height from
  it. The cube painter (`cubepaint.focus`) no longer centres a one-off
  feature on a replaced material, since it has none. `simplify.py`,
  `variants.json`, `mend.py` and `sheet70.py` are unchanged, so no other
  material's cached top is made again. Before/after tops:
  `python3 tools/slabs/simplify2.py [ids]`.
- Replaced (26, `simplify2.REPLACE`). Each named picture goes, along with
  every material made from it: its drawn original, its recolours and the
  blends that carry it (`variants.json`). Each one now wears a plain drawn
  top, simplified like every other slab (`simplify.top`/`height`),
  recoloured onto its own colour the way a variant is
  (`variants._recolour`; only nudged when the colours are already close)
  and framed by its own view:
  - Gears: Clockbrass → bronze, Clockwork Brass → brass, Lanternbrass →
    gold, Trumpet Brass → gold, Clockspring Brass → brass, Memory Coral →
    coral.
  - Brick's variations: Sanctum Stone → soapstone, Primordial Ruby → rose
    quartz.
  - Sphinx and griffin: Sphinxstone → sandstone, Threshold Stone →
    concrete, Shrine Alabaster → marble.
  - Relic clock: Timeworn Relic → stone, Ruinstone → limestone, First Tick
    → quartz.
  - Ancient Wood's mushrooms: Ancient Wood → oak, Yesterwood → oak,
    Foreverwood → balsa, Eternal Ember → basalt, Strata of Ages →
    sandstone, Chronomoth Wing → feather.
  - Witchwood's mushrooms: Witchwood → ebonwood, Galaxy Bonsai → ebonwood,
    Purpleheart → oak, Everspore → balsa.
  - Drakefire's dragon: Drakefire → brimstone, Seraph Flame → terracotta.
- *call*: each replacement top is a plain drawn material of the same kind
  and feel: metals for the brasses, pale stones for the sphinx and relic
  families, woods for the woods. Recolours of a gem stay gem-like
  (Primordial Ruby → rose quartz), fire becomes a warm rock (brimstone,
  terracotta), and a wing becomes feather.
- *call*: Clockbrass, the gears' drawn original, is replaced too, because
  Clockwork Brass and the other brasses are recolours of it. It can be put
  back as Brick was.
- Brick keeps its own brick texture; only its variations changed. It is
  not in the list and was not painted again.
- *call*: Memory Coral was a blend of coral and the gears, so it now
  shows coral alone. That is still a branching pattern, but it has no
  gears.
- Second pass (57, `simplify2.SECOND`): every other material in the four
  galleries. Simplify's steps run again on its simplified top, this time
  including the picture, which the first pass kept as drawn
  (`sheet70.ONCE`). Shapes come out flatter inside, with fewer small bits
  and calmer colours, and outlines stay where they were drawn.
- *call*: the strength (`SECOND_SETTINGS`) was chosen between a gentler
  and a stronger trial. The gentler one barely changed Zodiac Stone and
  Peacock Plume; the stronger one lost Amber's insect.
- *call*: the six near copies of gallery materials (Firefly Amber, Sunspot
  Maple, Starfall Cedar, Aeon Sequoia, Vinewood, Autumnwood) get the
  second pass too.
- Painted again: the 83 slabs (`paint_slabs.py`) and their cubes
  (`cubepaint.py`). Hammers follow: with `Config.BASIC_HAMMER` the hammer
  parts wear the slab looks themselves.
- *call*: tone. The new maps have a different average brightness, and
  the game dims each look by its tone value (LookTone; dim =
  0.55 / (2.6 × value), between 0.25 and 1). The 82 held values among
  these looks (`tools/tone_held.json`) were set again so that each slab,
  and each hammer part wearing it (ToneSlab), shows as bright on average
  as it did before this pass. Ten cannot quite match because they reach
  the dimming limits. Clockbrass, Clockwork Brass, Trumpet Brass,
  Clockspring Brass, Sphinxstone, Shrine Alabaster, First Tick and
  Chronomoth Wing show 1–27% brighter on average than before. Witchwood
  shows 20% darker and Eternal Ember 3% darker, because the dark ebonwood
  and basalt tops cannot be lifted further. Voidstone is measured, not
  held, and shows undimmed as before.
- Uploaded: the 528 changed maps (slab and cube colour, normal and
  roughness, plus metalness for the metals). `assets/slabs`,
  `assets/cubes`, `SlabAsset`, `CubeAsset` and `LookMaps` point at the
  new ids.

### Most picture slabs replaced by plain recolours

> "Replace zodiac stone, nectarwood, sealstone, sunstone, starstone,solstice
> stone, songwood, heartwood, memory wood, and every one in the images
> except amber with recolors of simpler ones"

- "The images" are the first two before/after sheets of the second pass.
  Their 39 slabs other than Amber, plus the nine named from the third
  sheet, now wear plain drawn tops recoloured onto their own colours, as
  the first 26 replacements did (`simplify2.REPLACE`, now 101 in all).
- Picks: light woods → balsa, middling ones → oak, dark ones → ebonwood;
  hides → leather or hide; plumes and wings → feather; silks →
  windstone's flowing folds; glass → seaglass, aquamarine or hailstone;
  ambers and suns → topaz, rose quartz or quartz; pale stones → marble,
  limestone or soapstone; dark starry stones → slate or basalt; Fossil
  Stone → limestone; Druidstone → moss stone; Primeval Moss → fur (a deep
  green pile, like moss). The full list is in `simplify2.REPLACE`.
- *call*: Amber is the only exception, read literally. Timeless Amber and
  Firefly Amber are separate slabs on the sheet, so they are replaced
  (topaz and rose quartz), the way Brick kept its texture and its
  variations changed. Amber keeps its second-pass look.
- *call*: the 27 other materials made from these pictures (recolours,
  variations and blends in `variants.json`) are replaced too, or the same
  pictures would still be in the game. For example, Constellation is
  Zodiac Stone recoloured, Starcrown and Starwell are Starstone's, and
  Wishing Star and Galactic Core are Sunstone's. A blend now wears the
  plain top that suits its name (Dreamsheep Wool → fur, Starling Plume →
  feather, Skysteed Hide → hide).
- *call*: five drawn slabs that some replaced ones were made from were
  not named and were not on the sheets, so they keep their pictures:
  Mandrake Root (Thornwood's), Palmwood (Soul Maple's and Oasis Palm's),
  Golden Wood (Golden Bough's), Frost Birch (Icemoon Fir's) and Dryad
  Bark (Heartwood's).
- Still on the second pass (`simplify2.SECOND`): Amber, and the third
  sheet's unnamed slabs (Mist Willow, Runestone, Ward Iron, Whispersteel,
  Voidstone, Whirlpool Stone, Wyrm Pearl, Oathsteel).
- Painted again: the 75 slabs and their cubes. Hammer parts follow through
  the slab looks (`Config.BASIC_HAMMER`).
- *call*: tone, as for the first replacements. 73 held tone values were
  set again so each look shows as bright on average as it did before;
  Wishing Star and Ghost Tear are measured, not held. Sixteen reach the
  dimming limits. Sealstone, Fae Glass and Spirit Glass show 48–64%
  brighter on average, since their pale new tops are lighter than the game
  can dim. Sunstone, Galactic Core and Dreamsheep Wool show 18–24%
  brighter. Moon Moth, Fossil Stone, Blossomwood, Solstice Stone, Angel
  Tear, Zenith Glass, Infinitum, Phantom Beryl and Lotuswood show 2–9%
  brighter, and Constellation 16% darker.
- Uploaded: 470 new maps for the 75 slabs and cubes (the first run was
  cut off by a dropped connection after about 440 assets and was run
  again; the upload skips what is already in the ledger). All but one
  were still in review when it finished.

### Slabs with AI tells remade from plain tops

> "Can you tell that these textures are ai generated? Which ones are the
> biggest offenders?"

> "Can you try to make gem like materials by modifying and recoloring the
> simpler materials? Try doing it for ruby"

> "Nice, now do it for every single material that has ai tells, by
> modifying and recoloring simpler textures that dont"

> "You can mix parts or overlays of materials together to form new ones as
> well"

- The tells found: fake symbols and pseudo-script, nonsense ornaments,
  starry or lightning pictures, painted flames and glowing veins, melted
  organic shapes, pastel fantasy swirls, and light painted into the colour
  (metals' baked highlight bands, gems' glints, shells' rainbow sheen).
- *call*: the 196 drawn tops in use were looked over one by one and
  sorted into shapes (`remake.SHAPES`, 106 tops), light (`remake.LIGHT`,
  28) and clean. Every material whose top is made from a top with a tell
  is remade: drawn with it, a recolour or variation of it, a blend that
  carries it, or a plain top the second pass gave it. That is 450 of the
  700 (329 for shapes, 121 for light). Amber, the user's exception
  ("except amber"), and Brick keep theirs.
- `tools/slabs/remake.py` makes each one's top from a clean top, in one of
  three ways:
  - **gem** (202): the Ruby pilot's gem transform (`tools/slabs/gems.py`),
    from rose quartz, sea glass, soapstone or marble. Its light and dark
    are mapped onto deep and light shades of its colour, its clouding is
    softened, it gets a few round pools of light, low roughness and no
    metal.
  - **metal** (95): a grey silver, platinum, titanium or pewter top with
    its light band taken out, mottled softly, then recoloured. Ores use
    plain iron.
  - **plain** (153): a clean top of its kind recoloured. Stones come from
    stone, granite, sandstone, slate, basalt, marble, dunestone,
    earthstone, soapstone, martian sand or terracotta; woods from oak,
    pine, balsa, birch or driftwood. Creatures go by name: plumes, quills
    and silks to feather; fleece and fur to fur; hides to hide; scales to
    serpent, coral or basilisk scale; plates and shells to chitin, eggshell
    or pearl; spines, horns and antlers to bone or mammoth tusk.
- *call*: Ruby uses sea glass, the option recommended from the pilot.
- *call*: a remade material keeps the colour its top shows now: its
  median lightness and its colourful parts' mean hue. It does not take its
  catalogue colour. Some drawn tops are far from their catalogue colour
  (Aetherium's is grey, Skyglass's green), and players know the drawn
  look.
- *call*: within a pool, a material takes the top nearest its colour, so
  recolouring shows least. Ties are spread over the two nearest by id.
  Left out of the pools: ice, jade, limestone, concrete, pumice, cast
  iron, nickel silver, ebonwood and brimstone (ferns, veins, pits, rivets,
  a light band, sheen, glowing patches); willow and moss wood (leaves,
  moss); zebrawood and bamboo (stripes, nodes).
- *call*: mixing, after the last request. Two in three remade materials,
  chosen by id, mix in a second top from the same pool. Either it comes in
  broad soft patches kept to the first top's hollows (**parts**, 137, the
  way a blended variant's second top does), or its fine grain is laid over
  the first (**overlay**, 130). The other 183 wear one top. The second top
  is framed from another part of its picture but not mirrored, so wood
  grain and metal flakes run the same way and never cross.
- *call*: opals get their play of colour back as broad soft patches,
  turned up to 56° round the hue wheel, not as a painted rainbow. A pale
  gem's dark end stays within 38 lightness of its colour, so it gets no
  near-black streak.
- Edge wear by kind is kept (`sheetpaint.weather`), as asked for slab
  retextures before. A cube has no one-off feature to centre. Hammer
  parts follow the slab looks (`Config.BASIC_HAMMER`).
- Wired into `tools/maps/sheetpaint.py`: the top, the height and a gem's
  roughness come from `remake` first, before `simplify2`.
- Painting stopped part way (282 of the 450 slabs) when the next request
  came in: every texture is to be fixed further (below), so they are
  painted once, after that.

### Remaining AI tells fixed in every texture: the pilot

> "Looking at the fixed and simpler materials, what other ai tells are there?"

> "Fix those as well for all textures"

> "Do a pilot with one material first"

The answer listed what the plain tops still share:
- **One slant on every top.** Measured on the 224 drawn tops
  (`reorient.grain`, the structure tensor of their mid-sized light and
  dark): 128 have a clear grain, and 120 of those run within 20° of one
  angle, rising at about 40° to the slab's length. Slab flips only mirror
  it.
- **An embossed look.** Every ledge has a thin lit rim over a dark one.
  Light baked into the colour turned out small when measured: under 3% of
  the lightness spread in all but a few metals, at most 5% (steel).
- **Other tells.** Metals look like plaster flakes. Gems are airbrushed
  clouds. Oak's grain is an even ripple, pine has perfect knots and birch
  has rows of lenticels. Every scale has the same highlight.
- **95 untouched materials still on tops with tells.** Pastel swirls,
  glowing meteorite cracks, neon bismuth and malachite bands, painted
  sheen, pits and rivets, drawn leaves, and frost ferns.

The pilot is **Sandstone** (*call*: its slant is the clearest of the
stones, and it is a plain top many others are made from). New in
`tools/slabs/reorient.py`:
- **Turned its own way.** The whole top is turned to the material's
  angle, chosen by id: 7.5° to 25° either way from where it was drawn, so
  the materials no longer share one slant. A wood is turned toward the
  slab's length (within 4°), as sawn boards show their grain. A top
  without a clear grain is not turned.
- **Turned whole, not stitched.** The turned top is zoomed 1.2× so the turn
  covers most of the slab. The two corner ends it leaves open are filled
  with the same top shifted along its own grain, by whichever distance
  matches best, and blended over 24 px. The height map is carried along.
  - First tries failed: growing a larger piece first and cutting from it
    repeated fragments. Quilting the top from patches of the turned picture
    broke bands at the patch seams.

> "It works, but lines and parts get suddenly broken off at certain areas now"

That report was on the quilted pilot. The whole-top turn has no seams, so
bands run unbroken; only the two blended corner ends are new picture.

- **Unlit and softened.** The baked light is fitted against the top's own
  slopes and subtracted. Rims thinner than 9 px are kept at 45%, in colour
  and height alike.
- **Edge wear unchanged** (`sheetpaint.weather`).

Remake changes:
- `tools/slabs/remake.py` gains a **self** way: a material with no tell is
  made from its own top through the same steps.
- `remake.PILOT` limits all of this to Sandstone until the pilot is
  approved.
- Sandstone's slab and cube are painted. They are not uploaded and not
  re-toned yet.

### Remaining AI tells: rolled out to every material

> "Yes, roll it out for all materials"

- `remake.PILOT` is off. Every material but Amber and Brick goes through
  the pilot's steps (`tools/slabs/reorient.py`). Its plain top is turned
  whole to its own angle, the baked light is taken out, and thin rims are
  softened. A material with no tell is made from its own top that way
  (**self**, 145 materials). It keeps its colour, its crop and, for a
  blend, its second top in patches.
- New tell sources, from the answer to "what other ai tells are there?"
  (`remake.SHAPES` and `remake.LIGHT`). 103 more materials are made from
  these, so 553 in all are remade from a clean top:
  - pastel swirls: Windstone, Cloudstone, Spiritstone, Lightstone;
  - glowing cracks and patches: Meteorite, Meteor, Pallasite, Asteroid
    Iron, Septarian, Brimstone;
  - craters, pits, rivets and sparkles: Moonrock, Chondrite, Pumice,
    Limestone, Concrete, Cast Iron;
  - neon bands: Bismuth, Malachite;
  - frost ferns and veins: Ice, Jade;
  - drawn leaves and moss: Willow, Mosswood, Mossstone;
  - the same highlight on every scale: Serpent Scale, Coral Scale,
    Basilisk Hide, Pinecone;
  - painted sheen: Ebonwood, Pearl;
  - rows of bark dashes: Birch.
- *call*: Leather keeps its own top, with its painted sheen taken out
  (`remake.UNBAND`: its lightness less a soft copy of itself). Made from
  hide in review, it wore hide's jagged torn ridge across the slab.
- The pools they are made from changed with them:
  - woods come from oak, pine or balsa. Birch is left out for its dashes,
    and driftwood for its knot holes;
  - pine's two knots (the same perfect eye twice) are taken out
    (`reorient.SPOTS`). Each is covered with pine's own grain, moved along
    the grain to where it lines up best, and blended in;
  - scales come from chitin or hide (*call*: no drawn scale top is free of
    the repeated highlight);
  - pearls come from eggshell or soapstone, and shells from eggshell or
    bone;
  - Pinecone goes to chitin's plates (*call*: not wood grain).
- *call*: granite or basalt is mixed into another top as grain, never in
  broad patches (`remake.SPECKLED`, 12 materials). As patches on Pumice's
  smooth soapstone it read as a stain.
- *call*: a wood is turned toward the slab's length or across it,
  whichever its grain is nearer. The first rule only turned toward the
  length, and in review it tilted Bamboo's stalks 25°; now they stay
  square.
- Metals (104) no longer look like plaster:
  - Each flake used to have a lit line over a dark one at its step.
  - Now only the fine grain is kept as it is (finer than 5 px). The flakes
    are kept only as soft, low swells (35%, blurred), on top of the broad
    mottling.
  - The height keeps only what is broader than that blur, so the normal
    map no longer lights flake edges either.
- Gems (216) are calmer:
  - the round pools of light are gone (the same three were in every gem);
  - the clouding is calmed less (0.35, was 0.55), so less airbrushed;
  - contrast is 1.15, was 1.5 (*call*: 1.5 was harsh once the tops were
    unlit);
  - colour strength is at most 58 (Lab chroma). 44 gems were stronger,
    up to 93;
  - opal's play of colour is 0.5, was 0.8 (*call*: 0.8 swung from pink to
    blue in review).
- Review: before and after sheets of about 80 materials across every way
  (scratch pictures, not in the repository). Metal slabs were also
  rendered with their metalness and edge wear.

> "Try rendering a few slabs/cubes with fixed materials"

- Rendered offline: Pine, Birch, Pumice, Leather, Copper, Obsidian,
  Amethyst and Bamboo, as slabs (before and after) and as cubes. The
  leather and granite calls above came from this render.
- Edge wear by kind is kept (`sheetpaint.weather`).

> "Do the objects have different metalness/glossiness ingame?"

- Answered, nothing changed. Every slab, cube and hammer part has its own
  roughness map, and metals a metalness map. In the painted maps: wood and
  leather about 0.6–0.7, granite 0.43, marble 0.22, gems and obsidian
  about 0.08. Steel's roughness is 0.33 with metalness 0.93; gold 0.24 with
  0.98. Non-metals have no metalness map. How strong the difference looks
  under the game's lighting is not checked in Studio.

> "How do the hammers look with the new textures?"

- A hammer is the basic hammer whose head, handle and fittings wear their
  materials' slab looks (`Config.BASIC_HAMMER`), so each one changes with
  its slab. Rendered offline, before and after: Pine/Balsa/Birch,
  Granite/Oak/Gold, Ruby, Copper, Obsidian/Birch/Steel,
  Amethyst/Ebonwood/Silver, Emerald and Sandstone/Leather/Bronze.
- *call*: a gem never mixes its second top in patches, only as an overlay
  (`remake.mixing`). The emerald head in that render showed why. A gem is
  recoloured to one hue, so pasted patches read as hard-edged puddles and
  holes. 72 gems changed; 10 already painted were repainted.

> "Can you make obsidian look that way too?"

- Obsidian had no second top. It now takes one as an overlay (rose quartz,
  `remake.MIX_AS`). *call*: it keeps the gems' contrast of 1.15; 1.5 and
  1.8 only gave flat pale patches. Being so dark, its clouding stays
  subtle.

> "Do the overlay with other metals too"

- Every metal mixes its second top as an overlay. 30 metals had pasted
  parts (steel's showed as puddles) and 44 had none. 13 metals have no
  second top in their pool and stay unmixed.

> "Overlay metal parts with materials with more texture to give it subtle
> texture"

- Every metal (104) also gets a stone's grain laid faintly over it
  (`remake.METAL_TEXTURE`): granite or basalt, by id, at 0.18. Only grain
  finer than 3% of the top is used, in colour and height, so the normal
  map carries it too. The stone is used as drawn, without the metal steps,
  which strip most of its grain. `gems.mix` now takes an overlay's
  strength and fineness.
- *call*: 0.18. At 0.35 and up the metal read as stone. Another metal or
  slate laid over it showed almost nothing.
- The 53 metals painted before this (or held back from the third hundred)
  were queued again in the fourth hundred. Hammers' metal parts wear these
  slab looks, so they get it too.

> "Overlay iron on the metals"

- The grain laid over every metal is now iron's own top
  (`METAL_TEXTURE = ("iron",)`), at 0.3, in place of granite or basalt.
  It gives a faint flaky, forged look, with a few faint rust specks on the
  pale metals. A metal made from iron itself is left as it is.
- (First at 0.3, then raised: see below.)

> "Dont make it that subtle, materials still need some texture"

- Iron is laid on at 0.6: across the whole slab it reads as forged,
  slightly pitted metal.
- *call*: in lightness only, so each metal keeps its own colour. At this
  strength iron's rust showed as orange specks on steel, silver and gold.
- *call*: 0.6, not 0.8. At 0.8 it read as pitted.

> "Are you sure you using the overlayed textures on the hammer renders?"

- Checked: yes. A hammer render reads the painted slab maps
  (`assets/maps/slabs`), and their grain was matched against the top made
  with and without the overlay (correlation of the fine detail):
  - emerald 0.88 with, 0.71 without;
  - quartz 0.92 with, 0.79 without;
  - obsidian 0.79 with, 0.34 without;
  - lapis 0.63 with, 0.49 without.
- The overlay is hard to see on a gem because it only adds grain finer
  than 3% of the top, and the gem's calm step took a third of that grain
  away again (see below).

> "Why are there still blotches on the emerald and other hammers?"

- Cause: the plain top a gem is made from, not its overlay. Emerald is
  made from marble (big light and dark slabs), quartz and opal from rose
  quartz (dark pockets), flame crystal from sea glass (a dark band). The
  gem step stretches that top's light to the full range, and its calm
  step blurred only the fine detail away, keeping the broad patches. The
  gradient map (deep and dark to pale) then made each patch a blotch.
- Fix (`gems.DEFAULTS`, EVEN in `gems.transform`): only 0.25 of a gem's
  light and dark broader than 3% of the top is kept; its grain is kept
  whole. Calm is 0.15 (was 0.35), so the overlay's grain still shows.
- *call*: 0.25. At 0.45 the patches still showed. Opal keeps its colour
  play (broad pink to blue), which is hue, not light and dark.
- *call*: every gem (216), the ruby pilot too. The 117 gems painted
  before this were queued again in the fifth hundred.

> "The material on the hammer looks low resolution"

- Two causes:
  - The hammer renders sent were small (260 px per view). Renders are
    now made at 480 px.
  - The textures are soft up close. Every top is drawn from a swatch cut
    from the reference sheets, about 190×255 px (median 194 deep). It is
    enlarged about 2× to the top's 400×966, then framed about 1.1–1.2×
    closer by a material's view. One drawn pixel is about 2.3 texture
    pixels, so the finest detail is that wide. Measured: emerald's map
    shrunk to a quarter and grown back keeps 84% of its detail; oak 83%,
    granite 82%. A hammer wears its slab at the slab's density
    (130 texture px a stud), so its 2.4-stud head has about 135 drawn
    pixels across.
- Fix (`tools/slabs/crisp.py`, called from `sheetpaint._picture70` for
  every material's top before it is painted):
  - Detail finer than anything drawn is made from the top itself: its own
    finest grain, as it was before it was enlarged (the top shrunk by
    2.3, finer than 1 px there).
  - It is laid at full size in random patches, flipped but never turned
    (a wood's grain keeps its way), faded so it is equally strong
    everywhere and no patch's square shows.
  - It goes on the top's light (0.5 of the top's own detail at that
    scale) and its relief (0.6), with the same patches, so the normal map
    has the same grain as the colour.
  - A gem gets 0.4 of that (polished).
  - Its strongest marks (the edges of the top's bigger shapes) are held
    down first, so they are not laid elsewhere as stray short lines.
- *call*: light 0.5, relief 0.6. At 0.8 the light drew faint webs of
  fine lines on granite and emerald, and the relief left faint dashes on
  sandstone.
- Every slab is painted again with it. The fourth hundred was stopped part
  way (all of it was queued again), and every slab painted before is
  queued in the fifth to seventh hundreds.
- Cubes (`cubepaint.py`) do not take their tops from here, so they do not
  get this grain.

> "Isnt these zoomed in?"

- Yes, in the texture itself: each top is a sheet swatch drawn about 2.3×
  larger than it was cut (above), so its shapes are big and soft on a
  slab and on a hammer head. (The 1:1 crops sent earlier were not
  enlarged; the enlargement is in the map.)

> "Could you try to zoom out?"
>
> "zoom out for all that was zoomed in"
>
> "Just do it for emerald for now. Show how it looks on slab and on hammer"

- `tools/slabs/zoomout.py`, called from `sheetpaint._picture70` before
  `crisp.detail`:
  - The top (colour and relief together) is shrunk by the material's zoom,
    so its shapes come out that many times smaller.
  - The full top is then filled again from the shrunk one by image
    quilting: square patches (0.45 of the shrunk top's depth, overlapping
    by a quarter), each one picked at random from the best fits of every
    place in the shrunk top and its mirror image. A patch is never turned,
    so a wood's grain keeps its way.
  - Each patch's tone is eased halfway to what it overlaps, and it is joined
    along the least visible path through the overlap. A place used before
    costs more, so nothing shows twice where that can be avoided.
  - The relief counts as much as the colour in the fit, so the normal map
    follows the same patches.
  - `crisp`'s scale is divided by the zoom: a zoomed-out top is already
    nearer its drawn size.
- *call*: emerald alone for now, at 1.5× (`zoomout.ZOOMS`). At 2× its peaks
  were small enough to be seen repeating.
- First try: 24 random candidates per patch with no tone easing. It left
  blocky seams on sandstone, leather and oak. Replaced by the exhaustive
  search above. In the offline previews, 2× still showed patch edges on
  sandstone and some on oak, so other materials need their own factor (or
  none) before it is used on them.
- Emerald was painted locally with it and rendered (slab, whole hammer,
  head close), before and after. It is not uploaded. The roll-out stays
  paused until the zoom is settled for the other materials.

### The hammer's own maps: zoomed out, with worn edges

> "Zoom out to x2, but only for the hammer"

- The slab and the hammer wore the same maps: the basic hammer's five
  parts have their UVs inside the slab's top face, overlapping each other.
  So the hammer could not be zoomed out on its own.
- The hammer now gets maps of its own for each material
  (`paint_slabs.py --hammer`, written to `assets/maps/parts` as
  `Part<Name>_*.png` with `parts.json`):
  - The top is painted as for the slab, but only the top face (435k
    texels, about half the time), and zoomed out by the hammer's own
    factor.
  - There is no slab weather. The slab's cracks reach half a stud in from
    its edge, which runs into the hammer's UVs.
  - New worn meshes (WornHead, WornCup, WornShaft, WornCollar, WornGrip;
    `basichammer.WORN`) have the basic hammer's shapes. Each part's UVs are
    moved by whole texels to a place of its own (stacked down the texture,
    16 texels apart), so no two parts share a texel.
  - `wornhammer.moved` carries each part's texels from the slab layout to
    its new place, so the pattern is the one the slab layout gave.
  - `block.py` exports the five worn meshes in the block model with the
    others.

> "Add edge weathering on the hammer as well based on the textures"

- `wornhammer.dress` wears every convex edge of the worn meshes (faces
  meeting at more than 20°):
  - The texture gets lighter toward the edge. The band is 0.07 studs (the
    slab's is 0.13), and at the edge itself it goes 0.3 of the way to full
    lightness.
  - The edge is rounded over in the normal map (0.05 studs across, 0.01
    down).
  - It is rougher there (+0.45).
- *call*: rougher, not smoother as on the slab. Smoother, the rounded
  chamfers on glossy emerald (roughness about 0.1) caught the light in thin
  bright lines, and +0.2 still did.
- No cracks or moss on the hammer.

> "1.5x zoom is better. Make it such for all materials, but only for the
> hammer texture. Dont zoom out for slab textures. Also, apply the
> weathering for hammer for all textures too. Continue on with the other
> work as well"

- Zoom:
  - `zoomout.HAMMER_ZOOM` is 1.5 for every material's hammer maps.
  - `zoomout.ZOOMS` is empty, so no slab is zoomed out. Emerald's slab is
    back to its unzoomed top.
- Every material's hammer maps (700, amber and brick too) get the edge
  wear.
- In the game, `HammerModel.piece` picks a part's mesh and look:
  - A basic hammer part of a material with a part look
    (`ReplicatedStorage.PartLooks`, from `assets/parts`) is built from the
    worn mesh wearing that look.
  - Otherwise it is built from the old mesh wearing the slab's look, as
    before.
  - `TexturePreload.wearPart` loads the part looks of the equipped
    hammer's materials.
- `upload.py` uploads the part maps with the others and writes
  `assets/parts/<name>.model.json`. `LookMaps` lists them under `parts`.
- Tested end to end with emerald first. The block model with the worn
  meshes (104882502618235) was approved, and emerald's six maps uploaded.

> "The weathering is always white, could it match the color of the
> material more? Do this for weathering on hammers, slabs and cubes"

- The worn edges were mixed toward a pale grey-white, and the cubes' worn
  edges also lost colour. Every edge came out the same near-white.
- `paint.rubbed` now does the wear: it raises the colour's CIELAB
  lightness by the wear's share of the way to full lightness and keeps
  its hue and chroma. An emerald edge goes a lighter green, oak a light
  tan, leather a lighter red.
- It is used for:
  - the slab's edge wear (`sheetpaint.weather`, in place of mixing toward
    pale);
  - the hammer's (`wornhammer.dress`);
  - the cubes' (`cubepaint.worn`, which no longer takes colour out: the
    "pale" setting is gone from every kind).
- Rendered for emerald, oak, granite and leather, before and after: the
  hammer close up, the slab and the cube.

> "Reduce hammer weathering strength, make it subtler"

- The hammer's edge wear (`wornhammer.py`) is now:
  - a narrower band: 0.055 studs (was 0.07);
  - about half the lightening at the edge: 0.14 of the way to full
    lightness (was 0.3);
  - a gentler rounded edge: 0.04 studs across, 0.006 down (was 0.05,
    0.01);
  - less roughening: +0.3 (was +0.45).
- Rendered for emerald, oak, granite and leather, before and after. The
  slab's and cubes' wear are unchanged.

### Live materials: drifting colour, faint glow, drifting overlays, see-through

> "Have materials have shifting colors, faint glows, effects, animated
> textures, is translucent, etc. Make as many as possible, where suitable"

- `Shared.MaterialLive` (pure) decides, for each material, which of four
  looks it has. It works from the material's id (words such as opal,
  aurora, magma, storm, ghost, glass), its family and its rarity; the
  examples and limits are in `tests/specs/MaterialLive.spec.luau`:
  - **Drifting colour** (`shift`): the colour is multiplied by a tint that
    drifts through a few colours every 10–16 s. Rainbow stones (opal,
    prism, bismuth…), aurora, nebula, dream, sea and pearl groups have
    their own colours. Rare materials (1 in 100,000 and up) with a light
    accent breathe toward a paler accent. The tint is normalised to full
    brightness and goes only `depth` (0.14–0.35) of the way from white, so
    the texture keeps its own tones.
  - **Faint glow** (`glow`): fire and lava flicker like a flame, storm and
    lightning materials hum with rare flashes, and bioluminescent, holy,
    toxic, arcane, spirit, void and star materials breathe. Light elemental
    and cosmic accents glow a little. First match wins, so a firefly
    breathes green and does not flicker like fire; meteorite and similar
    lookalikes are excluded.
  - **Drifting overlay** (`flow`): one of three new white images, tinted
    and sliding slowly across the faces: soft mist (`LiveCloud`: water,
    fog, ghosts, nebulae), round blobs (`LiveBlobs`: lava, magma, slime,
    jelly, plasma) or specks (`LiveSpecks`: stars, galaxies, void).
  - **See-through** (`clear`): ghosts, mist and veils 30%; water, jelly
    and slime 25%; ice, glass and crystal 22% (not in the wood, metal and
    stone families); other gems 15%, except the opaque ones (jade, lapis,
    onyx, opal, pearl…).
  - Rarer materials get more: strength, depth, opacity and clearness grow
    with `log10(chance)`.
- Counts: 495 of the 700 materials have at least one; 363 drift colour,
  345 glow, 156 have an overlay and 154 are see-through.
- *call*: the glow is an even Neon film, not a `Highlight` or the emissive
  map. Highlights are capped at 31 on screen, and a SurfaceAppearance's
  emissive strength can't be changed from a script. `Client.LiveLook`
  puts a slightly larger copy of the part over it (`LiveShell`), Neon in
  the glow colour, at most 16% opaque. In the world a dim `PointLight`
  of the same colour lights the bench round a glowing slab (and round
  hammer parts at least 0.6 studs across). Both are even over the whole
  part, so nothing glows in streaks or cracks.
- *call*: the overlays are `Texture`s on the part's faces (five on a
  slab: not its underside), moved 20 times a second. Their tile is smaller
  on a smaller part but never smaller than its longest side (specks: half
  of it), so no face shows an image repeating. They swell and fade a
  little over time.
- *call*: see-through is a floor on the part's `Transparency`, put back
  every tick, because the bench's own code resets it. Fading out and
  hiding still work: the looks fade with the part. Hammer parts get half,
  so their insides don't show.
- Where they show:
  - the bench's slab, its halves and stand-ins (`Client.Controllers.
    LiveLooks` finds every part with a material in the Workspace);
  - the equipped hammer on the bench and in the plaza (its shells are
    built with it, so they move with its pose);
  - the menus' big previews: the Materials detail card, the picker, the
    hammer slots, the hammer preview and the rarity banner
    (`LiveLook.scan`). There, with no light, the colour drift is applied
    directly; in the world `BenchTone` drifts it on top of its dimming.
- `make_textures.py` paints the three overlays (512², white with alpha,
  wrapping); they are uploaded and listed in `TextureIds`.
- A review of the client code (read only; the game can't be run here)
  found no leaks, and these were changed after it:
  - The halves of a see-through slab faded from fully solid. They now fade
    from the material's own clearness (`LiveLook.floor`).
  - *call*: to keep the 20-a-second loop cheap, a look rests (drawn
    unseen once, then left alone) while its part is hidden, more than 90
    studs from the camera, or in a menu that is off screen. Hammer faces
    narrower than a quarter stud get no overlay, and the drifting colours
    are read once.
  - The overlay's place comes from the clock, so the block that takes
    over after a break carries on where the last one was.
  - Hiding the block or the carried hammer hides its overlays and light
    at once (`LiveLook.hide`), not a tick later.
  - The glow film is checked once for whether the engine lets its colour
    drift, and the shell copy drops the part's tags.
- Preview: `liveclip.py` (scratch) composites the looks on the menu cubes
  frame by frame from the tints and levels `MaterialLive` itself gives
  (dumped through Lune). It leaves out the lights and anything Roblox's
  renderer adds.

### Menus without a panel: the scene blurred and darkened behind them

> "Makw the menus like this. No outside box or border, just blur and
> darken the background and put the elements on the screen to interact
> with"

> "Strike and auto buttons should also be hidden in other menus"

> "Make the yellow highlight on buttons slide between buttons with ease
> in ease out animation instead of just switching between"

The five references were Select Head Material, Build a Hammer,
Materials, Market and Potions.

- No menu has a panel any more. `Kit.sheet` is a see-through frame, and
  the inner panels (the Materials detail card, the hammer's ability box,
  the picker's side well, the Market's held list) are gone. Their
  contents stand straight on the scene.
- Behind the menus the scene is blurred (the old `MenuBlur`, size 18;
  later 15, then 24)
  and darkened by a new `MenuDim` ScreenGui. It is a full-screen
  #140A07 frame whose gradient is 35% clear at the left edge, 58% at a
  quarter and 62% at the right, so the sidebar side is darkest. It fades
  in and out with the blur. *call*: DisplayOrder 2 puts it under the HUD
  (5), the wallet (6) and the menus (9, 10).
- *call*: sections are parted by gold rules as in the references
  (`Kit.rule`: a line that fades out at both ends, with a small diamond;
  `Kit.fade`: the line alone), not by boxes. Item cards (materials, the
  hammer's slots) stay as see-through cards with a warm gold rim, since
  they are what you click.
- Sidebar: each tab is a round pill with its icon left of its word
  (`Forge` pill look `side`); the sidebar is 214 reference px wide (was
  150). The tabs are Work, Hammer, Materials, Potions and Market; Market
  has a new market-stall icon (`stall`).
- Potions is a tab of its own (`Screens.PotionsPage`):
  - Active Effects: up to four chips with the potion's flask and
    "Name · time left", Fortune included. "Nothing working" when none is.
    (Later removed; the HUD's potion chips show the same.)
  - Owned Potions: one row per potion or pack held, with its tier tag
    (later dropped for a name in the tier's colour), name, what it does (and "Working" or "a stronger one is working"),
    the count and a Use (or Open) button. Opening a pack shows the
    reveal here.
  - *call*: the Market no longer lists what you hold; it sells.
- Market (`Screens.MarketPage`, after reference 4): the stall icon and
  title, Potions / Robux Shop view pills, and "New stock in m:ss". The
  six offers sit in a 3×2 grid with no boxes: the flask with a soft glow
  on the left, then tier tag, name, what it does, a gold rule, "N left"
  and the price pill. *call*: the Robux Shop view keeps its cards; no
  reference shows it.
- Coins: on Work the pill stays at the bottom left; on every other tab it
  moves to the top right, as in the references. The retry and group cards
  and the potion timers show only on Work (`Wallet`'s `bench` frame).
- STRIKE and AUTO were already hidden off Work: the HUD's ScreenGui is
  enabled only while the Work tab is open. Earlier previews that showed
  them over the menus were wrong: the offline renderer drew disabled
  ScreenGuis. The renderer now skips them; the game did not change.
- The sliding highlight (`Forge.slider(buttons, back, front, radius?)`):
  - Each button gets a frame behind it with the unselected look; the
    button itself turns see-through and keeps only its icon and word.
  - One `Highlight` frame with the yellow look sits between the backs and
    the buttons. Selecting a button slides it there, position and size
    together, with TweenService, Quad InOut, 0.3 s (`UI.SLIDE_TIME`,
    `UI.Tweens.slide`).
  - *call*: the words and icons turn dark when the highlight is about
    halfway there (55% of the time), not at the click. A newer click
    cancels the older one's ink change.
  - *call*: the first time a row is shown, the highlight is placed
    without sliding.
  - The highlight follows the selected button's press bounce (its
    UIScale).
  - Used on the sidebar tabs, the Materials filter (All, Head, Handle,
    Socket) and the Market's two views.
- *call*: the small diamond before each potion's description is a
  sparkle icon, not a frame turned 45°. Turned frames are not clipped by
  a scrolling list, so they showed below it.
- `Kit.well` (the sunk stat box) is no longer used and was removed.
- Previews come from the offline renderer. It had two bugs that made
  earlier pictures wrong: it drew disabled ScreenGuis, and it drew the
  ScreenGuis in creation order instead of by DisplayOrder (so the dim
  covered the menus). Both are fixed.

### One soft dark box behind the whole menu

> "Like the screenshot, make a dark blurred area behind text and important
> areas"

> "Some of the dark patches overshoot or is misaligned"

> "Make the black feathered background cover the whole ui as a big box
> instead of just certain parts"

- First pass: soft dark patches behind the lettering on each page. The
  first were fixed rectangles placed by eye, and several ran past their
  heading or left a name in the fade. The second pass fitted each one to
  the text it backed. Both are gone now; this one box replaces them.
- *call*: Roblox can blur only the whole screen (the menus' `MenuBlur`
  already does), not one area. So the box is a dark layer over the
  already blurred scene, not a second blur.
- The box is an `ImageLabel` named `Backdrop` in the `MenuDim` screen,
  above the dim wash and below every other screen (the coins and the
  rarity banner stay above it):
  - Its image is `UiShade` (made by `make_textures.py`, uploaded, in
    `TextureIds`): a white 256² disc whose alpha falls off softly from
    the middle to nothing at the rim. It is tinted #0B0503.
  - It is drawn as a nine-slice (`SliceCenter` 127..129), so the middle
    stays evenly dark and only the edges fade, with no seam.
  - `Forge.slice` keeps the fade in step with the screen size. The fade
    is never wider than half the box.
- Where it goes (`Menu.placeBackdrop`):
  - It covers the sidebar and everywhere the pages draw, plus 48
    reference px each side. (Later it runs the screen's whole width; see
    "Menus: a darker, blurrier backdrop across the whole screen".)
  - "Where the pages draw" is the union of every page's sheet, including
    the picker's. It is worked out once from their scale layout, so it is
    the same on every tab and doesn't jump when you switch.
  - It refits when the sidebar or the stage moves or resizes.
- *call*: it fades over 96 reference px from its rim. The menu's
  outermost edge is about half as dark as the middle, and everything
  further in is nearly fully dark.
- *call*: its middle is 55% dark, on top of the existing dim. It fades in
  and out with the dim when you open or leave a menu tab.
- On a 16:9 screen the menu spans almost the whole screen, so the box
  does too. Its soft rim shows along the top and bottom and at the
  sides; on wider screens the stage is centred and the box's sides show.
- The offline renderer draws nine-slice images (CSS `border-image`). The
  preview harness estimates `TextBounds` from the fonts' real glyph
  widths.

### The roll-out, finished: every material painted again and uploaded

> "Yes, roll it out for all materials"

- Every material's slab, cube and hammer maps (700 each) were painted
  again with everything above:
  - the tell fixes and clean tops;
  - the metal and gem steps, and iron laid over the metals;
  - `crisp`'s fine grain;
  - edge wear in the material's own colour;
  - the hammer's own maps, zoomed out 1.5× with their subtler worn edges.
- Uploaded with `tools/slabs/upload.py`: the slab and cube maps first,
  then the hammer maps (`Part<Name>_*`, 2,238: colour, normal and
  roughness for every material, metalness only where it has metal in
  it). A dry run afterwards finds nothing left to upload. The script rewrote
  `assets/slabs`, `assets/cubes`, `assets/parts` (700 hammer looks, up
  from 6), `SlabAsset`, `CubeAsset` and `LookMaps` with the new ids.
- Tone: the game dims each look by its tone value (LookTone). The new
  maps have a different average brightness, so each slab's held value
  (`tools/tone_held.json`) was set again. Each slab, and each hammer part
  wearing its look (ToneSlab), now shows as bright on average as it did
  before the roll-out. Then `tools/tone.py` rewrote LookTone.
  - 642 of 698 match within 2%.
  - 56 can't quite match because they hit the dimming limits. 32 show
    darker, down to 75% (Galaxy Crystal, Carbon Fiber, Impact Glass,
    Jade): their new tops are darker than the game can lift. 24 show
    lighter, up to 121% (Manna Bark, Dream Chalk): their tops are paler
    than it can dim.
- Review: offline cube sheets of every hundred as it was painted.

### A daily wheel

> "Add a daily wheel to the game. VIPs get two rolls per day. Players can
> get potions from it, most of it being strong ones, some being unique to
> the roll. The first day, the player is rigged to hit a 1% roll on it,
> which gives a potion that multiplies final luck by x1.5 for a day"

> "Make the x1.5 final luck x1.2 final luck instead"

- A new **Wheel** tab (last in the sidebar) opens the Daily Wheel page:
  - the wheel on the left: twelve slices, each with its potion's flask,
    its real chance and how many it gives;
  - on the right: spins left today, a countdown to new spins, **Spin**,
    the VIP pass, and the list of prizes, rarest first.
- A spin: **Spin** asks the server (`SpinWheel`). The wheel winds up
  while it waits. The server checks a spin is left, decides where it
  stops, puts the potions in the inventory and answers (`WheelSpun`).
  The wheel then turns four more times and slows to a stop on that slice
  over 6 s, ticking past each slice edge. The slice flashes, and a card
  shows the prize: what it does, and "1% prize!" for the rare ones.
- Spins: 1 a day, 2 with the new **VIP** game pass (R$ 299; also in the
  Market's Game Passes list).
  - *call*: the day turns at 00:00 UTC for everyone. Spins left over
    don't carry on to the next day.
  - *call*: buying VIP part-way through a day gives that day's second
    spin at once.
  - A red "!" on the Wheel tab shows while a spin is left today.
- Prizes (`Config.WHEEL`, the weights add up to 100, so each is its %):

  | Prize | Chance |
  |---|---|
  | Mythic **Blessing** ×1: x1.2 final luck for 24 h | 1% |
  | Mythic Luck ×1 | 4% |
  | Legendary **Blessing** ×1: x1.1 final luck for 2 h | 6% |
  | Legendary Mutagen ×1 | 7% |
  | Legendary Luck ×1 | 8% |
  | Epic Overdrive ×1 | 8% |
  | Epic Twin Finds ×1 | 9% |
  | Legendary **Elixir** ×1: x2 luck and power for 15 min | 10% |
  | Epic Power ×1 | 10% |
  | Rare Power ×2 | 11% |
  | Rare Luck ×2 | 13% |
  | Epic Luck ×1 | 13% |

  - 76% of the wheel is Epic or stronger, and nothing on it is below Rare.
  - The Blessing and the Elixir are only on the wheel (17%, marked with a
    sparkle in the list). The market and potion packs never offer them.
  - Slices are drawn the same size. Their real chances are written on
    them.
- The rigged first spin: a player's first spin ever lands on the 1%
  Mythic Blessing, whatever the draw. The server decides this, not the
  client.
  - *call*: this counts spins ever, so existing players get it too, on
    their first day with the wheel.
  - *call*: a VIP's second spin that day is a fair draw.
- The **Blessing** multiplies the final luck: everything else (hammer,
  Luck potion, the Luck pass, the Elixir) is worked out first, then the
  result is multiplied by 1.2. The luck pill shows it.
  - *call*: the Mythic one is "for a day", so its time runs on while the
    player is away. Every other potion pauses when the player leaves.
  - *call*: the Legendary Blessing was x1.25 for 2 h. Once the Mythic
    one became x1.2, that would have made the commoner prize the stronger
    one. A Legendary one also couldn't be drunk while the Mythic one ran.
    It is now x1.1 for 2 h.
  - A potion's timer may hold its cap (60 min) or twice its own time,
    whichever is longer, so a day-long Blessing can be drunk, and a
    second one queued.
- The **Elixir** multiplies luck and power on top of the Luck and Power
  potions (they stack).
- Timers of an hour or more show hours (`23:59:59`).
- Saved data: profile version 11 adds `wheel` (the day last spun, spins
  used that day, spins ever). Old profiles start never having spun.
- Studio commands: `/wheel` gives today's spins back. `/wheel new` also
  makes the next spin the first-ever one, to see the rigged spin again.
  `/pass vip` turns VIP on and off.
- The Market's Game Passes rows are a little shorter (82 high instead of
  102), so five fit above the retries line.
- How the wheel is drawn: no image was uploaded, so nothing waits on
  moderation. Each slice is a round frame with a sharp `UIGradient`
  that hides half of it. That makes a half-disc which can face any way
  without rotating the frame. Each half of the wheel is clipped and
  painted slice by slice. Turning the wheel only turns the gradients;
  the flasks, chances and pegs are placed round it every frame.
- Tests: `tests/specs/Wheel.spec.luau`. It checks the weights, that most
  prizes are strong, that wheel-only potions stay out of the market and
  packs, and the 1% first spin. It also covers 1 vs 2 spins and the
  day's turn, the draw's distribution, and that the wheel stops on the
  right slice. Last, it checks the Blessing and Elixir on the bench.

### The Daily Wheel's own twelve potions

> "make potions in the daily wheel all unique potions, some even having
> special effects. make their durations long, around 3h minimum"

> "make the 3h one triple the auto reach, or an additional x2 when stacked
> with other auto reach effects"

- Every slice is a potion found nowhere else, a different one on each
  (this replaces the prizes and the Blessing and Elixir values in "A daily
  wheel" above). The names, effects, times and odds are *calls*; the tiers
  and chances stay slice by slice as they were, so the face's colours do.

  | Potion | Chance | What it does | Time |
  |---|---|---|---|
  | Mythic Blessing (the first spin's) | 1% | Final luck x1.2 | 12 h |
  | Mythic Comet | 4% | Every 50th slab is rolled at x10 luck | 6 h |
  | Legendary Quicksilver | 6% | Your own hits bring the next slab at once, as AUTO's do | 3 h |
  | Legendary Token | 7% | Augment Tokens count twice | 3 h |
  | Epic Clockwork | 8% | AUTO rarity threshold tripled | 3 h |
  | Legendary Tide | 8% | Each slab is rolled at half your luck or double | 4 h |
  | Epic Mirror | 9% | Every material comes twice | 3 h |
  | Legendary Elixir | 10% | x1.25 luck and power (was x1.5 for 7.5 min) | 3 h |
  | Epic Phoenix | 10% | Half of the nails you snap come back | 4 h |
  | Rare Merchant | 11% | Market potions cost half | 6 h |
  | Epic Treasure | 13% | 1 in 50 slabs pays x50 coins | 4 h |
  | Rare Hourglass | 13% | Potions you drink last twice as long | 6 h |

- **Clockwork** is what "the 3h one" was read as (*call*). It adds to the
  other reach effects: x3 alone, x4 with an Auto Reach potion, x3.5 with
  Long Arm, x4.5 with both.
- *calls* on how they work:
  - Their time runs only while the player is in the game, like every other
    potion's, except the Blessing's.
  - **Hourglass** counts for potions drunk while it works, not for another
    Hourglass; it stacks with Long Brews. The pages show the longer time.
  - **Phoenix** puts a snapped nail back on the bench by itself, with a
    notice; the other half are offered for Robux as before. Never a boss's.
  - **Token** leaves how often tokens come as it is (not affected by luck).
  - **Comet** counts slabs of the session; its chip says how many are left
    ("Next in 12."). **Tide** is a draw of its own for each slab. Neither
    changes the luck shown, AUTO's reach or the hammer.
  - **Merchant** halves the Market's coin prices only, not Robux ones.
- What was won before still works: a kept Elixir is now the x1.25, 3 h one,
  and a Legendary Blessing (off the wheel) still gives x1.125 for 1 h.
- How much the luck ones speed the climb: finds rarer than the socket come
  about x1.25 as often with the Elixir or Tide, x1.2 with the Blessing or
  Comet, and about x2.2 with all four at once (x3.3 with a Mythic Luck
  potion too); 60,000 slabs each at hammers from 1 in 1,000 to 1 in a
  trillion.
- Ten new bottles (`tools/shop/potions.py`), their marks modelled rather
  than painted. The retired Fortune bottle left the model.
- The prize list shows the kind alone ("Comet"), as phones did.
- The time under a potion's chip reads "2h30" from an hour up: hours,
  minutes and seconds ran into the next chip's.
- Code: `Config.POTION_KINDS`, `Config.WHEEL`, `Potions.longer`,
  `Potions.saves`, `Run.slabLuck`, `Run.cometIn`, `Market.discount`,
  `Market.treasure`, `Systems/Runs` (reward). Specs:
  `tests/specs/WheelPotions.spec.luau`.
- Untested in Studio: checked with the specs, the server's own modules on
  a mock of Roblox (every strike the same as the client's guess) and
  offline renders of the pages.

### Abilities removed

> "Remove abilities from the game"

- Gone everywhere: from materials, built hammers, the socket slot and the
  bench logic. These were the six abilities:
  - Second Wind (a revive when the nail would snap)
  - Double Tap (every Nth hit counts twice)
  - Frenzy (a timed burst of power)
  - True Aim (wider timing windows)
  - Gilded (a chance to get a break's material twice)
  - Iron Will (less bend on off-centre hits)
- `Logic/Effects` is deleted. Materials, hammer templates and the Types
  no longer have `effects` / `effectName`. The run state no longer has
  revives, a double-tap clock or a frenzy timer. A strike is now just
  power × combo, and the third off-centre hit always snaps the nail.
- *call*: the **Twin** potion still doubles a break's material. That
  potion was built on Gilded's mechanism, so `doubleFind` stays in
  RunStats, fed only by the potion.
- **The socket now sets luck, and only luck.** Its score is the luck it
  gives, and Auto Add picks the luckiest socket.
- *call*: the "ability" specialty is gone too. Its 154 materials are
  spread over power, control and luck:
  - each family's cycle (`Config.SPECIALTY_CYCLE`) puts power, control
    or luck where "ability" was;
  - the 500 later materials' written-out specialties follow the same
    cycle (`tools/add_materials.py` reproduces Config exactly);
  - new totals: power 220, control 242, luck 232, plus 6 boss "all".

  Luck specialists (a socket's full luck) are a third of materials, as
  power and control are. Birch, the starter socket, became a luck
  specialist, so a fresh hammer's socket gives its full luck.
- *call*: the **Runed** mutation used to give ×1.75 ability. It now gives
  ×1.35 power and ×1.35 control, the same as Charmed.
- UI:
  - **Hammer** page: the ability box under the stats is gone. The three
    stat rows are centred beside the hammer preview.
  - **Materials** page: the detail card's ability box now shows the
    material's own description.
  - **Picker**: shows the description where the ability was.
  - **Bench**: no more trail behind hammers that had an ability. It was a
    streak as well.
- Tools: `tools/write_config.py` and `tools/add_materials.py` no longer
  write abilities. A rerun leaves Config as it is.
- Earlier sections of this file that describe abilities, the ability
  specialty, effect names, Gilded on hammers, or Frenzy, Double Tap,
  revive, True Aim and Iron Will are superseded by this one.
- Existing saves: stash keys are unchanged. Parts that were ability
  specialists change specialty, and their stats change with it. Nothing
  needs migrating.

### Mutations removed; the 1% Blessing back to x1.5

> "Remove mutations as well. You can put back the x1.5 luck blessing"

- **Mutations are gone.** A broken material always goes into the stash as
  itself. Removed:
  - the mutation list (Polished, Tempered, Balanced, Charmed, Runed,
    Gilded, Prismatic, Celestial…) and its roll;
  - `material:mutation` stash keys;
  - the "A mutated material" notice;
  - the tint and sparkles on mutated hammer parts, and the tint plumbing
    in BenchTone and LiveLook;
  - the coloured names on cards and titles (names are cream on cards,
    and their rarity's colour as titles);
  - the `/mutated` QA command.
  A part's stats and rarity are now its material's alone.
- **The Mutagen potion is gone too.** It only made mutations likelier. It
  was removed from the potion kinds, the market and packs (both draw from
  the kinds), and the boosts.
- *call*: its Daily Wheel slice (7%) is now a **Legendary Control** potion
  (x1.4 control, 8 min), a strong potion that wasn't on the wheel yet.
- **Saves (profile v12):**
  - A mutated part becomes its plain material, and its count is added to
    that material's: 2 Oak and 3 Gilded Oak make 5 Oak.
  - The hammer's slots and the found list follow the same rule.
  - *call*: held Mutagen potions become Luck potions of the same tier, one
    for one. A Mutagen that was working becomes one held Luck potion of
    its tier.
  - Checked by running the migration step on a sample old save.
- **The 1% Blessing is x1.5 final luck for a day again.** The 6% one is
  back to x1.25 for 2 h, so the 1% prize is still the stronger one. This
  supersedes the x1.2 / x1.1 values in "A daily wheel" above. The first
  spin's rigged prize is this x1.5 Blessing.
- Earlier sections that describe mutations, Mutagen, mutated parts'
  looks, or Runed and Charmed are superseded by this one.

### Fixes: the menu's dark box, and the hammer's look at join

> "The menu black background dosent show, and the hammer material dosent
> show at the start"

**The dark box behind the menus.** It is the `Backdrop` image on the
`MenuDim` screen. It was placed from the sidebar's and the stage's
`AbsolutePosition`, which are on the `Menus` screen. Two things could
leave it wrong or empty in a real client:
- Roblox counts every `AbsolutePosition` from under the top bar. `MenuDim`
  ignores the top bar, so its own origin is above that point (about 58 px
  on desktop). The box was placed without subtracting that, so it sat
  higher than the menu. On a phone it was also shifted sideways, because
  `MenuDim` ignores the notch insets and `Menus` doesn't.
- It was sized once at startup, with the UI scale (`Forge.k`) the screen
  had at that moment. After that it moved only when the sidebar or the
  stage reported a move. A client that starts on a 1x1 window, or where
  those signals don't fire, keeps a box a few pixels wide, which is as
  good as invisible.

The fix:
- `Shared.Logic.MenuBox` works out the box. It is pure and has a spec. It
  places the box in its own screen's space (absolute place minus
  `MenuDim`'s `AbsolutePosition`). It takes the scale from the stage's
  height at that moment, not the stored `Forge.k`. It sets the fade's
  `SliceScale` itself, so `Forge.setScale` no longer rescales it.
- While the screen is still being laid out (smaller than 64 px, or the
  stage or sidebar has no size), it waits instead of placing a tiny box.
- The box is placed again every time a menu tab opens, and whenever the
  sidebar, the stage or `MenuDim` moves or resizes.
- Its image (`UiShade`) is fetched at startup, so it is in by the first
  time a menu opens.
- *call*: it stays on `MenuDim`, under the coins and the rarity banner,
  rather than moving onto the `Menus` screen, where it would darken the
  coin pill.

**The hammer at join.** Every material now has a hammer look as well as
a slab look: about 1,400 SurfaceAppearances in `PartLooks` and
`SlabLooks`. They replicate a moment after you join. A bench hammer built
before its looks were in wore a fallback: the slab's colour map as a
plain texture, or just the material's colour. Nothing drew it again,
for two reasons:
- Nothing redrew when looks arrived. Only the mesh folders did that.
- The hammer's key (`template|size|basic`) was the same with or without
  the looks, so a redraw would have kept the old hammer anyway.

The fix:
- `Shared.Logic.HammerDress` picks what each part wears (own look, slab
  look, colour map, plain colour). It is pure and has a spec.
  `HammerModel` dresses the parts with it.
- `HammerModel.key` for a basic hammer now ends with what each of its
  five parts wears. When a look a part was waiting for arrives, the key
  changes.
- `SlabLooks` and `PartLooks` now redraw like the mesh folders do: once
  per burst of arrivals.
- The bench (`StationRenderer`) and the menu previews (`Forge`, which
  keys previews on `HammerModel.key`) rebuild only the hammers whose key
  changed. Your own bench keeps showing the old hammer until the new
  one's paint is in.

### Fix: the bench block at join

Request: "the block dosent load when the player first enters" (with a
screenshot: a plain pale block under the nail on the bench).

Cause:

- The server gives you a bench the moment you join, still showing the
  first material. Your own material only comes once your save has loaded.
- The client checked once, on the first frame the bench was yours, whether
  the block's paint was in. That check ran against the first material, not
  yours, and was never run again.
- That check also counted the paint as in whenever the material's look
  (one of about 1,400 still arriving at join) or the slab meshes (loaded by
  the server after start) weren't there yet. So the real block could show
  bare or built from plain parts. Under the bright bench light a pale block
  then shows white.

Fix:

- `Shared.Logic.PaintWait.paintIn` (new, with specs) decides when a
  material's paint is in. If the look hasn't arrived, it waits until the
  game has finished loading. If the meshes haven't arrived, it waits until
  they come or the server says they failed (`SlabSkin.MESHES_ERROR`, now
  shared by the server's `SlabMeshes`). Otherwise it waits until the look
  has been worn and drawn, as before.
- `PaintWait.benchShows` (new, with specs): your block shows once the paint
  is in and, when the block will wear its mesh, once the server's block
  wears this material's mesh.
- `StationRenderer` checks again every time your bench's material changes,
  not just once. If the block isn't painted, it hides with its nail and
  drops in once it is, as the next block does after a split. A placeholder
  block already falling when your own material arrives is rebuilt in it.
- *call*: the wait starts over (up to 10 s, `PAINT_WAIT`) when your own
  material arrives, so a slow first material doesn't use up the wait.
  After 10 s the block drops in whatever it wears.
- *call*: the next block after a split waits for the server's block to wear
  its mesh as well. It is still bounded, as before, by the hammer's swing.

### Fix: the hammer white for a while when its materials change

Request: "the hammer is white for awhile when switching materials, can this
be fixed?"

Cause:

- A part of the basic hammer wears the hammer's own look of its material
  (`SlabSkin.partLook`, from `PartLooks`). That look has its own images,
  separate from the slab's.
- The bench held a new hammer back only until the material's *slab* images
  were in. It never checked the hammer look's own images, which the client
  only starts to fetch every couple of seconds for the equipped hammer. So
  the new hammer went on with its look still loading, and showed white.
- The Hammer tab's preview showed each picked material at once, with no
  wait at all.

Fix:

- `Client.HammerModel` marks a part that wears the hammer's own look
  (attribute `OwnLook`).
- `TexturePreload.looksOf` lists the looks a hammer's parts wear.
  `TexturePreload.looksIn` says whether all of them are in. For a hammer
  look it fetches that look's own images and wears it on a warm speck,
  waiting as `ready` does for the slab (`PaintWait.paintIn`).
- The bench's next hammer waits on `looksIn`. The hammer before it stays
  until then, up to `PAINT_WAIT` (10 s), as before.
- The Hammer tab preview (`Forge.reshow`) does the same: a newly picked
  hammer waits unseen while the one before it stays, and shows once its
  looks are in.
- *call*: the preview waits at most 5 s (`PREVIEW_WAIT`), then shows all
  the same. While it waits, the preview can lag a moment behind the slots
  you picked.

### Fix: see-through slabs flickering at the bottom

Request: "slabs of transparent materials sometimes flicker the bottom".

Likely cause (not reproduced; no Studio here):

- A see-through slab (ghost, mist, water, ice, glass, crystal, most gems:
  `MaterialLive` `clear`) still cast a full shadow onto the plank right
  under it.
- Under an opaque slab that patch is hidden. Through a see-through slab it
  shows. The bench's key light is a SpotLight with shadows on, in Future
  lighting, and its shadow at a contact like that shimmers as the camera
  moves (sway, combo zoom, shake).
- Roblox also sorts see-through objects by whole part, not by pixel, so
  nothing else see-through should sit near the slab's foot. See
  [the DevForum thread on transparency sorting](https://devforum.roblox.com/t/textures-against-transparency-causes-overlapping-issues/2319701)
  and [the one on transparent-part z-fighting](https://devforum.roblox.com/t/z-fighting-issues-when-parts-are-transparent/1573502).

Fix: `Client.LiveLook` sets `CastShadow` off on a see-through slab in the
world: the bench's, the copy that drops in, and the split halves. Menus
draw no shadows and are left alone.

*call*: only slabs. Hammer parts are half as see-through and weren't
reported.

### Storm flashes ease in and out

Request: "make storm/lightning flashes ease into the flash and then ease
out instead of just flashing".

- Before: a storm glow (lightning, thunder and storm materials) jumped from
  its dim hum to full for 1/6 s, then dropped straight back.
- Now `MaterialLive.flash` shapes each flash. It eases up to full over
  0.15 s, holds 0.05 s, then eases back down over 0.45 s. Both ramps are
  ease-in-out (cosine). Flashes come as often as before, about one every
  three seconds.
- `Client.LiveLook` used to move every look 20 times a second, too coarse
  for a 0.15 s ease. It now redraws storm glows (the glow film and its
  light) every frame, and everything else stays at 20 a second.
- Specs: a flash rises then falls with no jump, and a storm's glow never
  changes by more than 0.15 between 60 fps frames. The old flash jumped
  by about 0.4.
- *call*: the timings (0.15 s in, 0.05 s held, 0.45 s out).

### The luck nerf only past 1 in 100,000

Request: "could you make the nerf slow down less steep? make it noticeable
only after 1 in 100,000"

- `Config.hammerLuck` is still a material's "1 in X" divided by the nails
  it should take to find one as rare with it (`Config.hammerLuckNails`).
  Those nails are now 8 all the way to 1 in 100,000
  (`HAMMER_LUCK_NAILS`, `HAMMER_LUCK_KNEE`), then three times as many for
  each decade past it (`HAMMER_LUCK_SLOW`). Before, they grew from the
  start: 30 at 1 in 100, 164 at 1 in 10,000, 2,041 at 1 in 100 million.

  | Luck socket's material | Luck before | Luck now | Nails to find one as rare (before → now) |
  |---|---|---|---|
  | 1 in 100 | 3.4 | 12.5 | 30 → 8 |
  | 1 in 1,000 | 13 | 125 | 75 → 8 |
  | 1 in 3,000 | 27 | 375 | 110 → 8 |
  | 1 in 10,000 | 61 | 1,250 | 164 → 8 |
  | 1 in 100,000 | 305 | 12,500 | 328 → 8 |
  | 1 in 1,000,000 | 1,600 | 41,667 | 624 → 24 |
  | 1 in 10,000,000 | 8,700 | 138,889 | 1,144 → 72 |
  | 1 in 100,000,000 | 49,000 | 462,963 | 2,041 → 216 |

  A socket that isn't a luck specialist still gives half the bonus
  (`Config.PART_OFF`). Potions, the Blessing and the luck pass multiply
  on top, as before.
- A simulated climb from a fresh hammer (luck only, always socketing the
  luckiest find, ignoring how hard rarer nails are to break) reached its
  first 1 in 100,000 after a median of about 110 nails (before: about
  1,190) and 1 in 100 million after about 570 (before: about 10,150).
  How hard rare nails are to break, which depends on the head and handle,
  is unchanged, so in play that is what holds the climb back now.
- Specs: 8 nails at every rarity up to 1 in 100,000, then 24, 72 and 216
  at 1 in a million, 10 million and 100 million, with no jump at the knee.
- *call*: three times as many nails per decade past 1 in 100,000. The
  curve is flat right up to the knee, with no gentle lead-in.

### Fix: the plank's detail flickering under see-through slabs

Request: "the flickering below transparent materials is still present, and
it seems to affect the left side only of the base", then, with a
screenshot of an ice slab: "this part flickers, below the material".

- The screenshot shows what flickers: the plank's own top detail seen
  through the slab. The rusty dots are its old nail holes, the slanted
  light line a board joint, and the level line the seam's lit lip.
  `Client.Surface.board` draws them on a SurfaceGui on the plank's top
  face (on your own bench only). Roblox orders a SurfaceGui against a
  see-through part as a whole, not pixel by pixel, so that detail flips
  between showing through the slab and showing over it as the camera
  moves. Most of it lies on the plank's left half, the side the bench's
  key light shines on, hence "the left side only".
- Fix: `StationRenderer` switches the plank's top SurfaceGui off while a
  see-through slab, or the halves of one, is on the bench, and on again
  otherwise. The slab covers nearly all of the plank's top, so little of
  the detail is lost. The plank's front detail stays.
- The earlier guess (see-through slabs casting no shadow) did not touch
  this, so it is undone: see-through slabs cast shadows again.

### Sidebar tabs joined to the left edge; coins and buffs on the soft dark box

Requests: "make the button tabs be connected to the left side of the
screen, and only show the icons if it is not being selected or is the
current tab. when hovered on, expand the tab to the right and push it to
the right slightly, revealing the title of the tab. Make it become white
while hovered on too, with transition animations. also, move the coins
tab to the top right", and "the buffs tab, the coins and potion buff tabs
should use the same blur featherbox effect behind it instead of the usual
black box behind it".

- The sidebar (`Menu`) has no margin now: each tab's back runs on past
  the screen's left edge, so only its rounded right end shows. A tab
  shows just its icon. The open tab, and a tab under the mouse, grow to
  the right and show their word too.
- Under the mouse a tab turns white (dark icon and word), grows and
  slides 14 reference px out from the edge; it eases back when the mouse
  leaves. Its fill, rim, width, word and icon colour are all eased (0.18 s
  in, quad out). Its hit area always runs from the screen's edge to its
  end, so sliding out cannot pull it out from under the mouse.
- *call* The open tab stays yellow, and the yellow still slides from tab
  to tab, easing in and out, as asked before; it now also changes width
  as it goes. The open tab under the mouse turns white like the others.
- *call* A touch screen has no hover, so there the tabs only grow when
  opened.
- *call* The red "!" (new parts, a Daily Wheel spin) sits on the icon's
  top right corner, so it shows on an icon-only tab.
- *call* A tab with its word is as wide as the old sidebar reached
  (226 reference px), so the pages stay where they were.
- The tabs' screen no longer clips to the device's safe area, so on a
  phone with a notch the backs still reach the screen's edge; the icons
  stay inside the safe area.
- The coins are at the top right on every tab now, the bench included.
  The combo count moved down a touch (10% to 12.5% of the screen) to stay
  clear of them.
- The coins, the potion timers and the luck now sit on the menus' soft
  dark box (`Forge.shade`, the same nine-sliced UiShade image as the menu
  backdrop) instead of the dark brown pill with a gold rim. The potion
  timers share one box, as wide as the timers showing, none without any.
- *call* The luck pill gets the same box: it was the coins' twin, and
  "the buffs tab" can mean it.
- Roblox can't blur just a patch of the screen (its blur covers
  everything), so these boxes are the menu's feathered dark box without
  the blur the open menus have.

### No rims on the sidebar tabs; the luck nerf back as it was

Request: "remove the yellow border on the tabs. also, revert the change
to the nerf, the previous luck was more balanced".

- The sidebar's tabs (`Menu`) have no rim now, in any state: closed
  tabs are just their dark, slightly see-through fill, the open tab its
  yellow and a tab under the mouse its white.
- `Config.hammerLuck` is back to the curve from before "The luck nerf
  only past 1 in 100,000" above: a 1-in-X socket finds a material as rare
  as itself about every 8 · d^1.3 · 1.5^(d − 1) nails, d = log10(X)
  (8 at 1 in 10, 75 at 1,000, 329 at 100,000, 1,957 at 100 million).
  `HAMMER_LUCK_EXP` and `HAMMER_LUCK_GROWTH` are back; `HAMMER_LUCK_KNEE`,
  `HAMMER_LUCK_SLOW` and `Config.hammerLuckNails` are gone, and the
  Parts spec is back to "takes longer to climb the rarer the hammer".

### The storm effect removed

Request: "also, remove the storm effect from all materials that have it".

- The storm glow (a dim blue hum with, now and then, a flash eased in and
  out) is gone from all 21 materials that had it: fulgurite, thunderegg,
  stormstone, thunderstone, lightning, balllightning, stormore,
  stormrock, lightningore, thunderoak, tempestglass, thunderorb,
  pulsarpine, ionstorm, pulsar, magnetar, spiritspark, boltforgediron,
  primalspark, eyeofthestorm and bottledlightning.
- `MaterialLive`'s storm group now claims those materials for no glow at
  all, so none of them picks up another group's glow or a family glow
  instead. The "storm" pulse, its flash maths (`MaterialLive.flash`,
  `FLASH_RATE`, `FLASH_PEAK`) and `LiveLook`'s every-frame storm drawing
  are gone.
- *call* Only the glow goes; the rest of their life stays, as do their
  painted slabs. Soft drifting clouds stay on stormstone, stormrock,
  tempestglass and spiritspark; drifting specks on pulsar and pulsarpine;
  colour drift on thunderorb, pulsarpine, ionstorm, pulsar, magnetar,
  spiritspark, boltforgediron, primalspark, eyeofthestorm and
  bottledlightning; see-through on tempestglass and spiritspark. The
  other eight (fulgurite, thunderegg, thunderstone, lightning,
  balllightning, stormore, lightningore, thunderoak) are now plain.

### Luck Potions at most x2

> "nerf luck potions such that the strongest luck potion is x2"

- The Luck Potion's six tiers are now x1.1 (Common), x1.2 (Uncommon),
  x1.35 (Rare), x1.5 (Epic), x1.75 (Legendary) and x2 (Mythic), down
  from x1.25, x1.5, x2, x3, x5 and x8. Their minutes, prices, market
  odds and stock are unchanged, and so are the Daily Wheel's and the
  packs' Luck Potions, which now give these strengths.
- *call* The other potions that add luck stay as they are: the Wheel's
  Elixir (x2 luck and power, so no stronger than the Mythic Luck Potion)
  and the Blessing (x1.5 final luck, as asked for earlier). All luck
  together now reaches x6 (x2 x2 x1.5), or x9 with the Lucky Forge
  pass, down from x24 (x36).
- Why (the simulation before the request, scratch only): with the game's
  own bench rules and a player who leaves AUTO on and hits the rest by
  hand, every strongest potion at once took a fresh player to the
  rarest material within half an hour, against about 1 in 12,000 after
  four hours with none. The luck potions alone (x24 then) and the other
  potions alone each passed four hours of plain play within the first
  hour.
- After the nerf (same simulation, medians of 60 to 100 players):
  - one Mythic Luck Potion for its 10 minutes is now worth about 10 to
    12 minutes of plain play, about what you would have earned anyway
    (at x8 it was worth 35 to 45 minutes, 14 at the four-hour mark);
  - every luck potion at once (x6), always on: the rarest find is about
    1 in 3,500 at half an hour, 17,000 at an hour and 830,000 at four
    hours (at x24: 43,000, 350,000 and 25.7 million);
  - every strongest potion at once, always on: still the rarest material
    within an hour. A single 10-minute burst of all of them now leaves a
    hammer that plain play takes about 5½ to 8 hours to reach (quartiles
    about 3 to 16 hours), down from more than a day.
- *call* The rest of that burst's strength comes from the potions that
  make rare nails breakable rather than rolled: Steady Hand (no snaps),
  and Sledge, Overdrive and Haste (about 2.5x the nails an hour). On
  their own, or with only luck, a 10-minute burst of them leaves no
  lasting gain; it is luck and these together that add up. They are
  left as they are, since only luck was asked about.
- A spec checks that no Luck Potion is stronger than x2.

### Material descriptions removed

Request: "remove the description of all materials" (with a screenshot of
the Materials page's "Coals that never go out." above its gold rule).

- The Materials page's card (`MaterialsPage`) shows no description now:
  the line and the gold rule under it are gone, and "In Other Slots"
  moved up to sit straight under the main stat.
- The Select Material page (`Picker`) had the same line under the stat;
  it is gone too, and its Select / Remove button moved up under the stat
  into the space it left.
- *call* The descriptions stay in the catalogue (`material.description`)
  but nothing shows them, so they can come back if wanted. The Market's
  potion descriptions are not material descriptions and stay.

### Luck at the bottom left, potion timers on the bottom edge, coins in the top right corner

Request: "move the luck tab to the bottom left, and the buffs can be
flushed down. also, make the coins tab flushed to the top right".

- The luck pill (`Hud`) sits right in the bottom-left corner now, with no
  margin (it was 12 px in from the left and a little above the bottom).
- The potion timers (`Wallet`) sit on the bottom edge to the right of the
  luck, soonest to run out first. When more are running than fit before
  the STRIKE button, they wrap onto rows above, so they never reach it;
  their soft dark box grows with the rows.
- The coins sit right in the top-right corner. Their screen now keeps
  only to the device's safe area, not Roblox's top-bar inset, so they go
  up level with Roblox's own buttons instead of under them.
- *call* "Flush" is to the safe area: on a phone with a notch or a home
  bar, the pills stop at its edge rather than under it.
- *call* A timer's minutes sit a hair above the bottom edge (4% of the
  timer's height), so the digits don't touch the screen's edge.

### The rarity banner's only border is its rim

Request: "remove the borders within the outer border, including the
border of the one of the rarity, and remove the seperator linebetween
the rarity and the name" (with a screenshot of the banner "Wisteria
Bough | ✦ 1 in 2,670").

- The banner at the top (`RarityBanner`, `BannerStyles`) keeps only its
  outer rim. Gone, in every rarity's style: the inner outline just inside
  the rim, the outline round the odds ("✦ 1 in 2,670") and the short
  line between the name and the odds.
- *call* The odds keep their slightly darker backing, without the
  outline, so they still read as their own part. The name sits 18 px from
  them (30 px with the divider between them before), so the banner is a
  little narrower.
- The letters keep their dark outline: it is the text's edge, not a
  border.

### Lucky Forge removed; VIP gives x1.2 luck

Request: "remove lucky forge, make vip give x1.2 luck".

- The Lucky Forge game pass (x1.5 luck, R$ 299) is gone from
  `Config.PASSES`, the Robux Shop and the `pass` Studio command;
  `Config.PASS_LUCK` is gone too. Four passes are left: 2x Money, Long
  Brews, Big Market and VIP.
- VIP now multiplies final luck by 1.2 (`Config.PASS_VIP_LUCK`, in
  `Potions.boosts`) as well as giving two Daily Wheel spins a day. Its
  description reads "x1.2 luck on every nail and two Daily Wheel spins a
  day", and the Daily Wheel's VIP card "x1.2 luck, 2 spins a day".
- A save that held the Lucky Forge flag loses it when it loads (unknown
  passes are dropped). No one could have bought it outside Studio: every
  pass's id is still 0.
- All luck together now reaches x7.2 with VIP (x2 Luck Potion, x2
  Elixir, x1.5 Blessing, x1.2 VIP).
- A spec checks that there is no Lucky Forge, that the old flag gives
  nothing and that VIP gives x1.2.

### The Robux Shop after its reference

Request: "make the roblox shop look like this" (a reference picture of
the Robux Shop: two big bundle cards, a row of game passes under "Game
Passes & Premium", and a bar with the retry credits).

- The two bundles (the starter packs) sit side by side across the top,
  each a raised card with a picture on the left, its name in gold, what
  it holds in cream and a green Robux button under that.
- The pictures are drawn from the game's own icons, as the reference
  paints them: the Starter Pack three flasks (pink, green, blue) over a
  heap of coins, the Forger's Bundle the gold chest between two purple
  flasks with coins in front; each in a soft round glow with two small
  sparkles.
- "Game Passes" stands between two gold lines; under it the passes in a
  row of columns, each its gold icon in a faint glow, its name in gold,
  what it does in cream and its button ("Owned" in beige once bought),
  with faded gold dividers between the columns.
- *call* Four columns, not the reference's five: Lucky Forge is gone
  (above). They run in the reference's order: VIP, 2x Money, Long Brews,
  Big Market.
- *call* The heading says "Game Passes" without "& Premium": nothing in
  the shop is Roblox Premium.
- A raised bar along the bottom: a round gold arrow (a new `retry` icon),
  "Retry Credits" and how many you hold ("1 (a lost nail can come
  back)").
- *call* The reference's right half of that bar ("Extra Utility") says
  nothing a player can use, and the reference has no place for the
  potion packs, so that half is the way to them: the gold chest,
  "Potion Packs", "One random potion each · every pack's odds inside" and
  a See Packs button. It opens the packs on the same page: a Back button,
  the five packages in a row (bigger than before) and every pack's odds
  under them, so the odds still show before anything random is bought.
  Changing between Potions and Robux Shop goes back to the main view.
- Robux prices show a small Robux mark (a new `robux` icon: a hexagon
  ring round a rounded square) before "R$", on the bundles, passes and
  packs; "Owned", "Bought" and "Unavailable" show without it.

### Fix: a closed sidebar tab caught the mouse where it would grow to

Request: "hovering over or pressing area where the tab will be after
extended is counted as being over the button" (with a screenshot of the
pointer just right of the closed Hammer tab).

- Each tab's button held its icon and word. The word stretches out to
  the open tab's width, hidden only by clipping, so the button could
  count the mouse as over it out there, where the closed tab isn't.
- Each tab now takes the mouse with its own empty button (`<id>Hit`),
  with nothing inside it, set at once to the tab's size: a closed tab
  only over its icon, a tab under the mouse (or the open tab) over all of
  it. The icon and word sit in a plain frame that takes no input.
- Moving onto a closed tab still grows it at once, so moving along it
  keeps it open until the mouse leaves its grown size.

### 3D models for the potion, the Starter Pack and the Forger's Bundle

Request: "Make models for the potion, starter pack and forgers bundle in
the style of the game, and use them as their icons".

- Three models, built in code with the plaza's kit (tools/shop/models.py:
  low-poly pieces with chamfered edges, painted from the plaza props'
  atlas, so they match the stalls, crates and barrels):
  - the potion: a round glass flask on a small foot, a cork with a white
    glass lip, twine tied round the neck with its ends hanging, the
    liquid inside and a soft shine on the glass;
  - the Starter Pack: an open wooden crate bedded with straw, three
    potions standing in it (luck, power and control, what the pack
    holds), stacks of gold coins round it and one spilt in front;
  - the Forger's Bundle: an open treasure chest, its lid thrown back,
    full of gold with coins heaped on it, a luck and an overdrive potion
    standing in the gold, a hammer leaning on its front and coin stacks
    beside it.
- They are uploaded as one Model (tools/shop/upload.py writes
  Shared.ShopAsset); Server.Systems.ShopMeshes loads it, undoes whatever
  turn the importer gave it and puts the six parts in
  ReplicatedStorage.ShopMeshes. The cork and the packs wear the plaza
  atlas; the liquid is plain for the client to tint; the glass is a pale
  blue at 0.7 transparency, the shine white at 0.2.
- Client.ShopModels shows them live in ViewportFrames, like the material
  cubes and hammer previews, lit from the upper left in front. Every
  potion icon becomes the 3D flask with its liquid in the potion's
  colour: the market's offers, the potions you hold and the active
  effects on the Potions page, the wheel's slices, prize list and
  reveal, the Potions page's reveal and the buff chips over the bench.
  The two bundle cards in the Robux Shop show the crate and the chest.
- Until the meshes are in (or if they never load) the flat drawings
  stay, so nothing is ever blank; ReplicatedStorage gets a
  ShopMeshesError attribute saying why if the load fails.
- tools/shop/preview.py draws the same views offline (tools/shop/
  viewport.cjs, WebGL in headless Chromium) with the same light, colours
  and framing; the specs check Shared.ShopAsset against the upload
  ledger, the framing bounds, and that each pack shows only potions it
  holds.
- *call* One potion model for every potion, its liquid tinted by kind;
  the tier shows in its tag as before, not on the flask.
- *call* The Starter Pack shows no coin pouch: drawn small, the pouch
  read as a vase, and the coin stacks already say "coins".
- *call* The flat drawings stay where a potion is a glyph in a line of
  text or a tab: the sidebar's Potions tab, the Market's Potions button,
  "Owned Potions" and the like.
- *call* The Fortune chip over the bench keeps its star: Fortune is a
  run's charge, not a potion you drink.
- *call* A potion's view reaches 1.3 times past its box, so the framed
  flask is as big as the drawn one was.

### A bottle of its own for every potion kind, with painted textures

Request: "Make the potions look better, with unique models for different
types and actual texture".

- Every potion kind has its own bottle, modelled in code
  (tools/shop/potions.py), each with its stopper, trim and label:
  - Luck: a round flask with a clover label, a cork bound in twine and a
    sprig of clover tucked in the twine;
  - Power: a squat jar in two riveted iron bands, an iron cap with a ring;
  - Control: a conical flask, a brass collar and a brass knob stopper;
  - Midas: an onion-domed bottle on a gold foot, a gold coin on its front;
  - Haste: a slender vial in a wooden stand with three fins, an arrowhead
    stopper;
  - Twin Finds: two small flasks grown together, tied at the necks;
  - Steady: a six-sided jar, an iron lid with a nail driven through it;
  - Overdrive: a round flask in an iron cage, a spiked iron stopper;
  - Sledge: a square-shouldered bottle in a leather belt, a sledgehammer
    head for a stopper;
  - Fortune: a bottle cut like a gem, a gold crown with an emerald;
  - Instant Drive: a vial pointed like a nail, stood in a wooden block, a
    nail head for a cap;
  - Blessing: a round flask on a gold foot with white wings and a halo;
  - Elixir: a tall decanter with gold collars and a gold star stopper.
- Every face wears a painted atlas (tools/shop/potion_atlas.py, uploaded
  as an Image): cork, wax, twine, hammered gold and iron, leather, wood,
  liquid with small bubbles, glass, gem, parchment and a pale cell for the
  feathers, each soft and low in contrast and painted to wrap round a
  bottle without a seam; and a label for each kind, its emblem (clover,
  hammer, crosshair, coin, spark, twin cubes, nail, star) on a parchment
  tag, a gold medal, a riveted iron plate or an enamel disc.
- Each kind is three meshes: the opaque body (liquid, stopper, trim,
  label), the glass and the shine. Shared.ShopAsset lists each kind's
  parts and bounds; Server.Systems.ShopMeshes gives every potion part the
  potion atlas, the glass 0.62 transparency and the shine 0.3.
- Client.ShopModels shows each potion icon as its kind's bottle, framed
  to that bottle, and swaps the bottle when the icon shows another kind
  (Kit.potionKind; an icon with only a colour finds its kind by the
  colour). The packs stand their own kinds' bottles: Luck, Power and
  Control in the Starter Pack's crate, Luck and Overdrive in the Forger's
  Bundle's chest.
- The specs check that every kind in Config has its bottle (three named
  parts, standing on its foot, framed round all of it) and that
  Shared.ShopAsset names the uploaded model and atlas.
- *call* The liquid's colour is the kind's colour, a little more
  saturated so it doesn't read pastel under the glass; Steady's grey
  became a violet grey (#A88A9E), which read as concrete in plain grey,
  and Instant Drive's white a cool pale grey.
- *call* The label's style follows the potion: parchment tags for the
  everyday kinds, gold medals for Midas and Fortune, iron plates for
  Overdrive, Sledge and Instant Drive, enamel discs for the wheel's
  Blessing and Elixir.
- *call* The glass went from 0.7 to 0.62 transparency, and the shine from
  a round disc to a slim oval and a dot at 0.3: the clearer glass looked
  nearly black with nothing in it, and the disc read as a sticker.
- *call* The glass lip at the neck is part of the glass now (it read as
  white plastic in the atlas).
- *call* An icon that has no kind yet (a Potions-page row before it is
  filled) keeps its flat drawing until it gets one.

### Menus that move: dealt-in pages, hover and press on everything

Request: "Polish everything much much more, especially the menu and ui,
adding more animations and hover effects/transitions to the menu uis".

- Client.Motion is the menus' one animation driver: a single Heartbeat
  loop that moves every running fade, rise and scale, and lets go of a
  property the moment a page's own code sets it (so an animation never
  fights a page that is updating itself).
- Pages deal in when they open: each card, row, pill and title rises a
  little and fades in, top row first and left to right within a row
  (Shared.Logic.Cascade works out the order from where the boxes sit on
  screen; its spec checks rows, columns and the delay cap). The old page
  fades out quickly as the new one deals in, with a soft whoosh.
  - The Materials grid deals in again when its filter or search changes,
    the Market when you switch between offers and the Robux shop, the
    picker each time it opens.
  - Parts that turn up during the deal (a price's coin once its number
    is set, a card's stat icons drawn after the card) fade in with their
    card instead of showing at full strength.
- Hover and press, on every button, pill, card and row:
  - buttons and pills brighten on hover, press in and spring back on
    release, with a quiet tick;
  - cards lift a little, their shadow deepens and their icon grows;
  - list rows (Potions, the wheel's prizes, Market offers) show a pale
    band behind them; a Market offer's bottle or pack also turns round
    once;
  - nothing hovers on a touch-only device, where a hover would stick.
- The sidebar: a tab's icon wiggles when the mouse comes over it and
  bounces when you open its page; the red badges breathe slowly.
- Live touches:
  - the coin count runs up to a new total instead of jumping
    (Shared.Logic.Tally, with its spec), and the coin bounces when coins
    come in;
  - the Hammer page's Combine and Auto Add buttons bounce when they do
    something; the wheel's spin button glows and its icon turns slowly
    while a spin is ready; buy buttons bounce on a purchase.
- *call* No light sweeping across buttons: a sheen band is the kind of
  streak the earlier request ruled out ("Avoid using these types of
  streaks everywhere, including existing hammer and materials and
  icons"). Hover is a plain brightening instead.
- *call* The deal: 0.42 s per piece with an ease-out curve, 0.055 s
  between rows and 0.03 s between columns, no piece later than 0.36 s,
  so a full Materials grid is in place by about 0.8 s. Pieces rise from
  2.4% of the page's height below their place (6 to 26 px), and a title
  rule's diamond turns 135° as it shows.
- *call* The hover tick is pitched up and quiet (0.16 volume) and plays at
  most every 0.07 s, so sweeping the mouse over a grid doesn't rattle.
- *call* The count-up covers an eighth of the gap each frame at 60 fps,
  at least 24 coins a second, and never passes the real total; the
  number shown rounds toward where it came from, so it never shows coins
  you don't have yet.
- *call* Cards lift by 3% of their height and their icon grows 7%; the
  sidebar wiggle is 12° and the open bounce 1.22x.

### Nail_Refined merged in (our colours kept), luck bottom right, matching sidebar icons

Requests: "Use its changes as well, except the color pallete change"
(about Nail_Refined.rbxlx, an edited copy of the place), "Shift luck tab
to the bottom right", "The potions, market and wheel icons dont match the
others. Change them to fit" and "Use the same strike button as before
without the line below it too".

- Nail_Refined's script edits were merged line by line on top of the menu
  animations. Every line that only changed a colour was left as it was
  here, so the palette is unchanged. Taken from it:
  - thinner, fainter rims, rules and outlines (panels, pills, cards,
    sliders, banners), and softer card shadows;
  - HUD: a white flash on a manual Perfect, a smaller
    and quicker wobble, a smaller judgement that fades out (lower down in
    boss fights, "Wrong nail" there), a smaller, less tilted combo count,
    "AUTO ON" while it is on, a thinner AUTO rim, and "Next nail coming
    up" on a snap;
  - Menu: taller tabs with bigger icons; on wide screens a tab shows its
    word while a menu is open; clicking the open tab goes back to Work;
    Backspace or the gamepad's B closes the picker or the menu;
  - Materials: a clear (×) button in the search, a Sort pill (Rarest
    first, Most owned, Name A–Z), "View in <slot> slot", which opens the
    Hammer page's picker on that material, and "N types" / "N of M";
  - Hammer page: borderless slot tabs, a rarity aura, "Preview" or
    "Equipped", and a summary of how the stats would change;
  - Picker: a search box and a compare line; Market: "Need N more", the
    stock count turns gold at 1 left and the buy button always shows the
    price; Potions: a "Visit Market" button when the shelf is empty;
  - the rarity banner sits lower and is never wider than 56% of the
    screen; the wallet updates its chips 10 times a second; the boss HUD
    has reworded texts.
- Held back: every colour change, including the menu backdrop's tint and
  darkness. Nail_Refined's yellow STRIKE, with the nail's depth as a line
  along its foot, was merged at first and then taken back out on request:
  STRIKE is the dark plum glass button it was before, with no line.
  Its line of advice above STRIKE ("Strike when the hammer lines up with
  the nail", "Above Auto limit  •  Strike manually") and its warning there
  when a nail is about to snap ("Nail bent  •  Aim for the center") were
  also taken back out on request: "Remove the advice line above strike
  too, and the warning when nail is close to snapping".
- *call* With that line gone, AUTO's caption says "Your strike!" again on
  a nail above its reach, as before, instead of Nail_Refined's "Paused",
  which leaned on the line to explain itself. The hit judgement still
  counts off-centre hits ("Off 1/3"), as it did before the merge.
- *call* Where the two versions touched the same code:
  - pages keep the dealt-in animation; Nail_Refined's 2% page slide is
    dropped;
  - its "Focus" hover wash (Kit.hit) gives way on cards and rows that
    already light up on hover (Motion), so they don't light twice; it
    still shows for gamepad selection;
  - the coins count up every frame and only the rest of the wallet
    updates 10 times a second, so the count-up stays smooth;
  - the picker scrolls to the focused card, then deals in.
- *call* The stat-change summary uses this palette's up and down colours
  (#9BE06A, #F07A62), and the picker's search box the Materials page's
  brown (#2B1714).
- Luck sits flush in the bottom-right corner, right of AUTO. The potion
  chips now start in the bottom-left corner.
- Potions, Market and Wheel tab icons are drawn into the icon atlas like
  the others (one colour, rim and top light in a lighter tint of it):
  a round flask with a wavy liquid line and cork, a striped awning with
  scallops over a counter, and a wheel of four slices on a stand under a
  pointer. Their old vector icons had red accents, which the others don't.
  The atlas was re-uploaded (TextureIds.IconAtlas).

### Potion names in their rarity colour, no rarity pill

Request: "No need for the rarity next to each potion in the potion or
store, just tint their titles in their rarity colors".

- Potions page: each Owned Potions row loses its rarity pill. The name
  starts where the pill was and is drawn in its tier's colour
  (Config.POTION_TIERS: Common #D9CFC4, Uncommon #7FDB6A, Rare #5FB0FF,
  Epic #C084FF, Legendary #FFC23D, Mythic #FF5E7E), as the Wheel's prize
  list already does.
- Market: each offer loses its rarity pill. The name moves up into its
  place, in its tier's colour, with what the potion does under it.
  "Need N more" moved from the pill's row to just above the price.
- *call*: pack rows on the Potions page lost their "Pack" pill too, so
  every row lines up. A pack's name takes the pack's own colour (Basic
  #B9906A, Greater #5FB0FF, Mythic #FF5E7E).
- *call*: the reveal after opening a pack or winning on the Wheel still
  names the tier above the potion; it shows one potion, not a list.
- Kit.tierTag and Kit.paintTag were only used by these pills and are
  gone.

### Active Effects off the Potions page

Request: "Remove active effects from the potions tab".

- The Active Effects caption, its four chips and "No active effects" are
  gone from the Potions page. Owned Potions moves up into their place
  (86 reference px), so the list shows about one more row. The empty-shelf
  message and Visit Market stay centred in the larger space.
- What's working still shows in two places: the potion chips along the
  bottom of the screen (Controllers/Wallet, Fortune's finds to come
  included), and "Working · m:ss" or "A stronger one is working" on that
  potion's own row.

### Menus: a darker, blurrier backdrop across the whole screen

> "Make the background blur and darken more as well"

> "The featherbox darkening should go from one end of the screen to the
> other end completely"

- Blur (`MenuBlur`) is size 24, up from 15.
- The dim wash (`MenuDim`'s #140A07 frame) is 25% see-through at the left
  edge, 45% at a quarter across and 48% at the right. It was 35%, 58% and
  62%.
- The soft dark box (`Backdrop`) is 65% dark in the middle, up from 55%.
- The box now runs the screen's whole width. `Shared.Logic.MenuBox` puts
  its left and right fades just past the screen's edges, so the dark
  reaches both sides at full strength. On wider screens, where the pages
  are centred with room either side, it still reaches both edges.
- *call*: top to bottom it still covers the sidebar and the pages plus 48
  reference px, with the soft fade at the top and bottom. Asked for "from
  one end to the other", I read that as side to side.
- The spec checks the full width: on a 16:9 window, on a wider one, at
  twice the scale, and when the fade is limited by the box's height.

### No titles on the menu pages

> "Remove all titles from each menu, like "Build a Hammer", etc"

- Gone, each with its icon and the gold rule under it:
  - "Build a Hammer" (Hammer);
  - "Materials";
  - "Potions";
  - "Market", on both the Potions and Robux Shop views;
  - "Daily Wheel";
  - "Select Head/Handle/Socket Material", on the material picker.
- *call*: section headings inside a page stay. These are Owned Potions,
  Prizes, Game Passes and In Other Slots. Names of things stay too, such
  as the hammer's name and the picked material's name. They aren't the
  menu's title.
- *call*: Potions, Market and Wheel were left with an empty band at the
  top, so each page moves up to sit in the middle of the screen
  (`PLACE`):

  | Page | Moved up by (reference px) |
  |---|---|
  | Potions | 65 |
  | Market | 38 |
  | Wheel | 33 |

- *call*: Materials doesn't move, since its Sort pill still sat on the
  top row then (it has since gone). Hammer doesn't move either, since its
  right column, with the hammer's name, starts at the top.
- *call*: the picker keeps its search box and close button where they
  were. Nothing on it names the slot any more. It opens from the slot you
  tapped, and the picked material's detail shows what it gives in that
  slot.

### The daily wheel as a textured 3D model; no Sort pill on Materials

> "Make the spin wheel look better with actual texture and a model. Remove
> the sort by button in materials"

**Sort pill.** It's gone from Materials, along with its three orders
(Rarest first, Most owned, Name A–Z). The grid is always rarest first.

**The wheel model.** It is built in `tools/wheel/` like the potion
bottles: a Python mesh with atlas UVs, exported as FBX, uploaded through
Open Cloud, loaded by a server System and shown in a ViewportFrame.

| File | What it does |
|---|---|
| `wheel_atlas.py` → `wheel_atlas.png` | Paints the 1024² atlas: the face, wood bands for the rim, brass, old brass, red lacquer, iron, frosted bulb glass, the star hub cap and end grain |
| `wheel.py` | Builds the four parts and writes `out/wheel.fbx` and `out/wheel.json`; `--preview DIR` renders it in the game's framing |
| `preview.py` | Renders `wheel_front.png` and `wheel_turned.png` headless |
| `upload.py` | Uploads the atlas and the model, then writes `src/shared/WheelAsset.luau` |

The four parts (a stand was dropped later, see the next section):

| Part | Triangles | What it is |
|---|---|---|
| WheelFace | 3504 | The painted face, wooden rim, 12 brass pegs and the hub dome. Only this part turns |
| WheelRing | 3456 | Brass lip, wooden front, dark edge and 24 brass bulb sockets |
| WheelBulbs | 3072 | The bulbs' frosted glass |
| WheelPointer | 156 | Brass mount, red teardrop pointer and rivet |

- The face's slices take each prize's rarity colour from `Config`. Each
  slice has its own cut of wood grain, darkens under the rim and gets
  lighter toward the middle. There is a fine gold ring near the edge.
- *call*: the tints are baked into the atlas. If `WHEEL.segments` or the
  rarity colours change, run `wheel_atlas.py`, `wheel.py` and `upload.py`
  again.
- Uploaded: model 116791685731796 (Approved), atlas 93023943313506
  (these replaced the first upload, which had the stand and dividers).
- `Server/Systems/WheelMeshes` loads the model and undoes the importer's
  turn and scale with `ImportFit`. It puts the parts in
  `ReplicatedStorage.WheelMeshes`. If the load fails, it sets the
  attribute `WheelMeshesError` and the page keeps its flat wheel.
- `WheelPage` shows the model as soon as the folder arrives. Until then,
  and if it never arrives, the old flat wheel shows.
- The camera looks straight at the face, so the face stays a true circle
  at the page's scale. The prize icons, chances and counts stay UI and sit
  on the turning slices as before.
- The face turns about the hub.
- Each passing peg pushes the pointer over by up to 16°, and the pointer
  snaps back once the peg slips past.
- *call*: the bulbs are lit from the UI over the model's glass, with a
  soft disc and a round glow on each:
  - while the wheel spins, every third bulb is lit and the light chases
    round;
  - when it stops, they blink for 1.2 s;
  - they stay bright while the prize's flash lasts;
  - otherwise they sit at a low glow.
  These are round lights only, with no streaks.
- *call*: a soft pulsing glow under the pointer, in the prize's rarity
  colour, replaces the slice's colour flash while the model shows.
- *call*: the wheel's radius drops from 296 to 270 reference px, so the
  model's ring of bulbs clears the prize list on its right.

**Not tried in Studio:**
- how the model looks in a real ViewportFrame;
- the importer fit;
- the atlas passing moderation (it was still Reviewing when uploaded).

The page render with the model is a composite: the offline renderer can't
load meshes.

### The wheel without its stand or the gold lines between slices

> "Just the wheel is ok, no need for the base.remove the gold seperators
> between areas in the wheel"

- The model has no stand any more (`WheelStand` is gone). The page's
  camera now frames just the ring and the pointer: `view` y 0.15, half
  4.25, halfWidth 4.05.
- The brass dividers are off the face, and the painted shading along the
  slice edges went with them. Slices now meet directly.
- The fine gold ring just inside the rim is now one unbroken circle. It
  had gaps where the dividers were. *call*: I kept it, since it runs round
  the wheel rather than between the slices.
- *call*: the brass pegs on the rim stay. They sit on the wooden rim
  rather than between the slices, and the pointer still clicks over them.
- The flat fallback wheel loses its gold divider lines too.
- Atlas, model and `WheelAsset` were uploaded and regenerated (ids in the
  section above).

### The wheel's stand back, running off the screen; dividers painted in

> "Never mind, bring the seperators back on the wheel and the stand, but
> make the stand extend to below the bottom of the screen and it cut off
> before the base can be seen, and the seperators should be part of the
> wheel texture instead of being raised"

- **Dividers:** brass lines between the slices are back, but painted into
  the face texture (`wheel_atlas.py`, `DIVIDER_PX` 6.5 atlas px, about
  0.065 studs). Nothing is raised; the face mesh is unchanged. Each line
  is a touch brighter down its middle and mottled along its length, with
  a faint darker seam where it meets the wood. They run from under the
  hub cap out under the rim and cross the fine gold ring.
- **Stand:** `WheelStand` is back: two A-frame legs behind the wheel, a
  dark brace across them just below the ring, and the axle with its brass
  collar. There is no plinth. The legs run on to 17 studs below the hub,
  further than any screen shows, so their ends are never seen. Each leg is
  built from pieces about 2.8 studs long that each wear the wood once,
  joining without a seam, so the grain isn't stretched.
- **Reaching the screen's bottom:** a ViewportFrame's camera always looks
  through the frame's middle, so the frame is centred on the wheel as
  before and made tall in both directions (`view`: y 0.15, half 14.15,
  halfWidth 5.3, fov 60.838). The camera's distance (24.1 studs) is the one
  the wheel-only frame had, so the wheel looks exactly the same size and
  shape. The frame reaches 14 studs below the hub. The hub sits about 5.7
  studs above the bottom of a 16:9 screen and about 12 above a square
  one's, so the legs leave every screen at its bottom edge. The empty half
  above the wheel draws nothing. The page code didn't change for this:
  `showModel` already builds the frame and camera from `view`.
- *call*: the legs splay 0.3 studs out per stud down (a little steeper
  than the old stand's), so on tall screens they stay inside the frame's
  width instead of being cut off at its sides.
- The flat fallback wheel gets its thin gold divider lines back.
- `preview.py` writes the full tall front view, a cut of it down to about
  where a 16:9 screen ends (`wheel_front_cut.png`), and a turned view.
- Uploaded: atlas 89236922480829 (still in review when written) and model
  88884408636184 (approved). `WheelAsset` was regenerated with five parts
  (WheelFace 3504, WheelRing 3456, WheelBulbs 3072, WheelStand 316,
  WheelPointer 156 triangles).
- Not tested in Studio: the tall ViewportFrame on real screens, and
  whether its size costs anything noticeable to draw.

### Potions nerfed: no Control, half as strong and as long, dearer, rarer Luck

> "Remove control potions. Make the wheel blessing only x1.2. Halve potion
> effects. Triple the shop refresh cooldown. Make luck potions appear 1/5
> as often"

> "Make them cost 3 times as much as well"

> "Halve their durations as well, unless it is 1 min"

- **Control potions are gone:** the kind is out of `Config.POTION_KINDS`,
  and its boost is out of `Boosts`, `Potions.none`, the descriptions and
  `Stats.withPower` (potions no longer widen the timing windows). A
  hammer's handle still gives control; only the potion went.
- **Saved profiles (v13):** held Control potions become Power potions of
  the same tier, one for one, and a working one becomes one held. *call*:
  Power because it is at every tier Control was. The market's purchase
  record is cleared, since the restocks are numbered differently now.
- **Where Control was:** the Starter Pack gives 2 Rare Haste instead of 2
  Rare Control, and the wheel's Control slice (Legendary, 7%) is Legendary
  Haste. *call*: Haste, since a Legendary prize in that slice keeps the
  wheel face's colours. The face texture was regenerated and is byte-identical, so it
  needed no upload. The Starter Pack's 3D crate holds a Haste bottle where
  the Control one stood (`tools/shop/models.py`). Its model file came out
  byte-identical, so nothing was uploaded: `ShopAsset` was rewritten with
  the new bottle and the icon's slightly taller frame. The Control bottle
  stays in the uploaded model, unused (the spec lists it as retired).
- **Effects halved:** every boost over x1 is half what it was (x2 → x1.5,
  x1.5 → x1.25, x6 → x3.5), and every chance is half: Twin Finds 12.5% /
  25% / 50%, Fortune 47.5% / 48.5% of the time. Steady Hand, Sledge and
  Instant Drive either work or don't, so they're as they were. Luck now
  goes x1.05 to x1.5 and Power x1.125 to x3.5.
- **Blessing x1.2:** the 1% Mythic Blessing (everyone's rigged first spin)
  is x1.2 final luck. The 6% Legendary one is halved like the rest, to
  x1.125. Elixir is x1.5.
- **Times halved:** every timed potion lasts half as long (Luck and Power
  1.5 to 5 min, the Mythic Blessing 12 h, the Legendary 1 h, Elixir
  7.5 min). None lasted exactly 1 minute. Fortune's materials and Instant
  Drive's nails are counts, not minutes, so they stay. Times are written
  to the quarter minute ("2.5 min", "3.75 min" with the Brewmaster pass).
- **Three times the price:** the tier prices are 450 / 1,800 / 7,500 /
  30,000 / 120,000 / 450,000 coins (were 150 to 150,000). Each kind's price
  multiplier is unchanged.
- **Restock every 30 minutes** (`Config.MARKET.rotation` 1800, was 600).
- **Luck a fifth as often:** each kind can carry draw weights, `market`
  and `pack` (1 if left out), used by `Potions.pick` for both the market
  and potion packs. Luck's are 1/28 in the market and 1/10 in packs.
  Measured over 10,000 restocks, Luck was 23.7% of the market's offers and
  is now 4.8%. *call*: packs get their own weight because they give
  whatever they draw, repeats included, while the market skips repeats;
  1/28 in packs would have cut Luck to between 1/9 and 1/15 of what it
  was. At 1/10, Luck in packs is about a quarter (Basic), a fifth
  (Greater) and a seventh (Mythic) of what it was.
- **The market's tier mix (*call*):** with Control gone and Luck rare,
  Power is the only regular Common, and the market never shows a potion
  twice. Drawing the whole tier again on a repeat would have given about
  40% more Epic, Legendary and Mythic offers than before. So a repeat is
  now drawn again in its own tier up to `Config.MARKET.tries` (3) times,
  and only then moves up one tier. Per restock it now offers 1.1 Common,
  1.9 Uncommon, 1.9 Rare, 0.72 Epic, 0.26 Legendary and 0.09 Mythic (it
  was 2.0 / 1.7 / 1.2 / 0.72 / 0.34 / 0.11). The slot the second Common
  used to fill goes to an Uncommon or Rare. The market keeps 6 slots, as
  its three-by-two page is laid out for 6.
- Potion lines got slightly shorter to fit a list row: "x1.075 speed"
  (was "swing speed") and "x1.5 luck+power" for the Elixir. The Fortune
  description says "about half the time" instead of "almost always".
- **Simulated** (`Prog.spec` in the scratchpad: buys whatever the market
  has that it can afford at every restock, spins the wheel, plays well;
  median rarest find of 40 players):

  | | 12 h nonstop | 2 h a day, day 7 |
  |---|---|---|
  | no potions | 1 in 121K | 1 in 154K |
  | potions before this | 1 in 6.4M | 1 in 3.5M |
  | potions now | 1 in 195K | 1 in 185K |

  Potions now give about 1.6× (nonstop) and 1.2× (daily) the rarest find
  of no potions, where they gave 53× and 23×. The average luck from
  potions is about x1.2, almost all of it from the first spin's Blessing.
  Without much Luck and at three times the price, the player bought about
  150 potions in the 12 hours where they bought about 2,000.

  Played nonstop for a week (smaller runs of 10 to 12 players, so noisier):

  | | 1 h | 4 h | 12 h | day 1 | day 2 | day 4 | day 7 |
  |---|---|---|---|---|---|---|---|
  | no potions | 406 | 8.6K | 80K | 505K | 2.5M | 16.4M | 58.6M |
  | potions before | 856 | 159K | 11.2M | 99M | 99M | 99M | 99M |
  | potions now | 773 | 15K | 229K | 678K | 4.0M | 42.4M | 99M |

  (1 in N; 99M is the rarest material there is.) Potions used to reach the
  top on day 1; now they do on day 7, where a player without them is at 1
  in 58.6M. The gap is widest mid-week (about 2.6x on day 4), most likely
  from Power, Midas and the rest rather than Luck: the luck from potions
  averages x1.03 by then.
- *call*: the daily wheel keeps its Luck prizes (38% of the wheel). Luck
  is a fifth as common in the market and packs, which is where it was
  bought by the hundred; the wheel gives one prize a day (two for VIPs),
  and changing its slices would change the face.
- Specs: no Control anywhere (kinds, starter packs, wheel), the Mythic
  Blessing x1.2 for 12 h, halved strengths and times, tripled prices, the
  30-minute restock, the weighted picks, the market's tier mix and Luck's
  share, and briefs that fit a row.
- Not tested in Studio: the v13 migration on a real saved profile, the
  Market and Wheel pages with the new numbers, and the Starter Pack icon
  with its Haste bottle.

### Auto Reach: x2 AUTO reach at every tier, the tier sets the time

> "Add a potion that doubles auto threshold by 2, with variants across
> tiers including common, tiers affecting duration instead"

- **What it does:** AUTO hammers nails up to a cap, the rarest material
  among the commonest 90% of what the hammer finds (`Run.autoCap`). An
  Auto Reach potion doubles how rare that can be. Overdrive already did the
  same from Epic up (x1.5 to x2.5); the two multiply, so x2 with a Mythic
  Overdrive is x5 (`Stats.withPower`, `Boosts.reach`).
- **Every tier, Common to Mythic, is x2; only the time differs:** 2, 3,
  5, 8, 12 and 20 minutes. *call*: each tier lasts about half again as
  long as the one before, starting near the nerfed potions' times (Luck
  1.5 to 5 min), so a rarer one is worth more without being an hour of
  free AUTO. Prices are the tiers' (450 to 450,000 coins).
- **Drinking (*call*):** as the tiers differ only in time, one drunk while
  another works adds its time, whatever its tier, and the timer keeps the
  rarer tier (`Potions.drink`). This goes for every potion whose tiers are
  equally strong, so Steady Hand and Sledge now add their time too instead
  of refusing a lesser tier while a greater one works. The 60-minute cap
  still holds.
- **The market and packs:** it is drawn as often as the other kinds of its
  tier. With one more kind in every tier Luck fell to 2.1% of the market's
  offers, so Luck's weights are 1/11.5 in the market (4.7% of offers; it
  was 23.7% before the nerf, so a fifth still) and 1/6.5 in packs (1/4.8,
  1/5.1 and 1/5.6 of its old share in Basic, Greater and Mythic packs).
  Power and Auto Reach are now the regular Commons, so fewer slots move up
  a tier. A restock offers 1.8 Common, 2.0 Uncommon, 1.2 Rare, 0.63 Epic,
  0.27 Legendary and 0.09 Mythic (before: 1.1 / 1.9 / 1.9 / 0.72 / 0.26 /
  0.09). *call*: it isn't on the Daily Wheel or in the starter packs.
- **Its bottle:** a wide conical flask of blue liquid (#5AA8FF), two brass
  rings up its neck, a cork with a brass cog standing on it, and a
  parchment tag with two chevrons pointing up (`tools/shop/potions.py`,
  `potion_atlas.py`). *call*: it takes the retired Control bottle's place
  in the atlas and the model. The model had to be uploaded again for the
  new bottle anyway, so the unused Control bottle is gone from it (the
  spec no longer allows retired bottles). New ids: model 122156976830258,
  atlas 108412464623589 (approved).
- Its lines are Overdrive's: "x2 AUTO reach · 2 min" and "AUTO hammers
  materials x2 as rare, for 20 min."
- **Simulated** (the same runs as the nerf's: 40 players, median rarest
  find; the player buys whatever it can afford at every restock):

  | | 12 h nonstop | 2 h a day, day 7 | nails hit by hand |
  |---|---|---|---|
  | before Auto Reach | 1 in 195K | 1 in 185K | 9.1% |
  | with Auto Reach | 1 in 167K | 1 in 180K | 7.2% |

  AUTO takes about a fifth of the nails the player hit by hand, and
  progression is about the same. It is a little slower nonstop, most
  likely because coins go on Auto Reach where they went on Power (Power
  is now drawn half as often among the Commons), and the spread between
  players is wide. It saves effort; it doesn't speed anyone up.
- Specs: Auto Reach at every tier, x2, longer the rarer; its lines and
  colour; time adding across tiers and the cap; x2 AUTO reach on the
  bench and x5 with Overdrive; a nail just past the cap auto-hammered;
  Luck's new weights and market share; a bottle for every kind and none
  for Control.
- Not tested in Studio: the new bottle on the Market and Potions pages
  and in the buff chip, and drinking a second Auto Reach in the game.

### Overdrive removed: Auto Reach is the one AUTO-reach potion

> "Remove overdrive"

- **What went:** the Overdrive kind (Epic x1.5 for 2 min, Legendary x1.5
  for 3 min, Mythic x2.5 for 3 min, at 1.5 times a tier's price). It did
  what Auto Reach does, and only from Epic up. `Boosts.overdrive` is gone;
  `Stats.withPower` takes AUTO's reach from Auto Reach alone, so the most
  it reaches is x2 (it was x5 with both).
- **Saves (profile v14, `PlayerData` MIGRATIONS[13]):** every Overdrive
  potion held becomes an Auto Reach potion of the same tier, one for one,
  and a working one becomes one held. *call*: the same tier, as both
  reach further with AUTO; an Epic to Mythic Auto Reach lasts longer (8 to
  20 min) but reaches less far than a Mythic Overdrive did, so it's about
  a fair swap. Checked on sample saves outside the game: held
  `overdrive4 = 2` with `reach4 = 1` gives `reach4 = 3`, a working
  Mythic one gives one `reach6`, and other potions are untouched.
- **Where Overdrive was given (*call*):** the Forger's Bundle now holds
  an Epic Auto Reach (`luck4 = 2, reach4 = 1, twin4 = 1`), and the Daily
  Wheel's Overdrive slice is an Epic Auto Reach of the same weight. Both
  are Epic, so the wheel's face, coloured by tier, is unchanged (the
  regenerated `wheel_atlas.png` matches byte for byte).
- **Luck stays a fifth as common:** with one kind fewer in Epic to
  Mythic, Luck is 4.8% of the market's offers (4.7% before) and 1/4.8,
  1/5.0 and 1/5.2 of its old share in Basic, Greater and Mythic packs
  (was 1/4.8, 1/5.1, 1/5.6). *call*: close enough, so Luck's weights
  (1/11.5 market, 1/6.5 packs) are unchanged.
- **Its bottle:** gone from the potion atlas and the shop model; the
  Forger's Bundle shows the blue Auto Reach bottle in its place. New ids:
  model 91844784869212, atlas 90213675286350 (both approved).
- **Simulated** (40 players, median rarest find, as before):

  | | 12 h nonstop | 2 h a day, day 7 | nails by hand |
  |---|---|---|---|
  | with Overdrive | 1 in 167K | 1 in 180K | 7.2% |
  | without | 1 in 203K | 1 in 142K | 7.1 to 7.3% |

  One goes up and the other down, so this is the spread between players,
  not Overdrive: the simulated player bought 7 to 12 Epic potions in all
  and no Legendary or Mythic ones, so Overdrive rarely came into it.
- Specs: no Overdrive kind, potion or boost field (alongside Control);
  the unusual-kinds and boost specs use Auto Reach; no Overdrive bottle in
  `ShopAsset`. The Overdrive bench specs are gone. 4596 pass.
- Not tested in Studio: loading an old save that holds Overdrive potions,
  the Forger's Bundle icon and the wheel's Auto Reach slice.

### The market: four potions a restock, in a row with words under them

> "Try running it with only 4 potions per refresh"

> "Make a ui with 4 slots for the shop as well, with 4 potions in a row
> and descriptions/buy below them"

- **Four offers a restock** (`Config.MARKET.slots`, 6 before). The
  restock still comes every 30 minutes and each offer keeps its tier's
  stock. Purchase counts saved against slots 5 and 6 are simply not read
  any more (`PlayerData` reads slots 1 to `slots`), and the server
  refuses a buy for a slot past 4 (`Shop`, `Guard.integer`).
- **Luck kept at a fifth (*call*):** with fewer offers the market draws
  fewer repeats, so fewer kinds are redrawn and Luck fell to 4.0% of
  offers. Its market weight is now 1/9.75 (was 1/11.5), back to 4.7%
  (23.7% before the nerf). Packs are unchanged (1/6.5). A restock now
  offers 1.40 Common, 1.25 Uncommon, 0.70 Rare, 0.41 Epic, 0.18
  Legendary and 0.06 Mythic (six offers: 1.79 / 2.02 / 1.20 / 0.63 /
  0.27 / 0.09).
- **Simulated** (200 players each, median rarest find; the player buys
  what it can afford at every restock):

  | | 12 h nonstop | 2 h a day, day 7 | nails by hand |
  |---|---|---|---|
  | 6 potions a restock | 1 in 172K | 1 in 175K | 7.0% |
  | 4 potions a restock | 1 in 168K | 1 in 185K | 6.3% |

  Progression is the same: few of the extra offers were bought, and the
  potions were already a light boost. What changes is spending: 875K
  coins on potions in 12 hours instead of 1.0M, so coins pile up a
  little more (they buy nothing else). With fewer Uncommon and Rare
  offers, the player buys more Commons (Power and Auto Reach).
- **The Market page** (`Screens/MarketPage`): the four offers stand in
  one row across the page, each a column: its bottle big at the top in
  a soft glow of its colour, its name centred in its tier's colour over
  a gold rule, what it does (text 26, up from 23), then "Need N more"
  when you're short, and "N left" beside the price button. *call*: the
  columns are sized from `Config.MARKET.slots`, so another count still
  fits in one row. The hover band, the bottle's turn and the bounce on
  Buy are as before.
- Specs: the market offers four potions; Luck's weight 1/9.75 (1/20.5
  of the market's Commons); Luck stays 4% to 5.5% of offers. 4597 pass.
- Not tested in Studio: the new layout at phone sizes and the hover on
  the taller columns. Offline renders at 1920 x 1080 only.

### The market: a wooden shelf under each bottle

Request: "Add the shelves below them like before" (the four bottles of the
new market row; "before" is the market mockup, where each bottle stands
on a small wooden wall shelf with iron brackets).

- Each offer's bottle now stands on a wall shelf, drawn with the shelf
  sprite already uploaded for the mockup look (`TextureIds.UiShelf`:
  three cells, the same plank in three grains). *call*: the slots take
  the cells in turn (1, 2, 3, 1), so neighbouring shelves are not copies
  of each other.
- The shelf is placed from the bottle: the shelf top's middle row sits
  where the bottle's foot is (94% down its picture), so the bottle stands
  on the plank, not in front of it. The shelf is at most 310 reference
  pixels wide (the column is about 370), and its brackets end
  above the potion's name.
- The bottle is anchored at its foot, so the hover grow and the bounce on
  Buy grow it upwards from the shelf instead of from its middle (which
  would push its foot through the plank).
- The column is re-spaced under the shelf: name, gold rule, what it does,
  "Need N more", then "N left" beside the price. *call*: no hanging
  parchment "N left" tag under the shelf as in the mockup; the stock stays
  next to the price where it is read with it.
- Not tested in Studio: the foot anchor with the hover and bounce, and
  the shelves at phone sizes. Checked in offline renders at 1920 x 1080.

### Polish: the mockups' moments, sounds and a living backdrop

Request: "Polish everything even further, with more flavour to it". *call*:
read as finishing the mockup touches still missing in the game (the sound
tour, the backdrop, the hover, the hammer on the Hammer page, the four
moments) and adding a few more in the same spirit. *call*: no new words
anywhere: the earlier requests took titles, subtitles and descriptions
out, so the flavour is in motion, light and sound only.

- **Timing in one pure module** (`Shared.Logic.Flourish`, specs in
  `Flourish.spec`): the embers' paths, the edge glow, the hammer's float,
  spark bursts (fanning up, falling under gravity), a drop with a
  bounce, a card turning over and the wheel's idle wave. The
  client draws them (`Client.Flourish`) on a layer of its own over every
  menu (DisplayOrder 14); each moment cleans itself away and all run on
  one Heartbeat only while one is under way.
- **Sounds** (`Client.Sounds`, the seven cues of the sound tour, uploaded
  earlier in `Shared.SoundIds`): a wooden knock for every sidebar tab,
  then the page's own note just after it (a stone tap for Materials, a
  bottle clink for Potions, a coin jingle for the Market, an anvil ping
  for Hammer, a tick for the Wheel); the Work tab knocks lower. Picking a
  material taps stone, drinking clinks, Combine rings the anvil, the wheel
  ticks past each slice (pitch a little different each time) and chimes
  on its prize (with the old reward sound on top for rare prizes). Each
  cue falls back to the old sound if its id is missing.
- **A living backdrop** behind every menu (`Controllers/Menu`): a warm
  glow from the left, bottom and right edges, as if the forge were just
  off screen (left strongest, right faint), and 34 embers rising slowly
  from the bottom, swaying, fading in and out. They fade in and out with
  the menu's blur and dim.
- **Hover**: a material card's cube now turns once as the card lifts
  (Materials, the hammer picker and the Hammer page's slots).
- **The hammer floats** on the Hammer page: it rises and sinks on a slow
  three-second breath over a soft shadow on the floor that shrinks as it
  rises, with a warm pool of light under it that swells a little. *call*:
  no tilt: the preview's own slow turn already moves it, and turning the
  3D view's frame is not reliable.
- **Combine**: a warm flash and a burst of sparks off the hammer, a
  short shake and the anvil ring; when the server answers with the new
  hammer it drops into the preview from above, bounces once and settles,
  puffing dust either side and a stone tap where it lands.
- **Buy** (Market): when a bottle's count drops (a confirmed buy, not
  the press), the jingle plays, the bottle jumps with a small burst of
  sparks in its colour and its "N left" springs. *call*: driven by the
  stock the server sends back, so a buy that fails shows nothing. The
  coins that first flew from the wallet to the bottle are gone (request:
  "No need for the coins going to the tab animation").
- **Restock**: when new stock comes in while the Market shows, the four
  bottles drop onto their shelves one after another, each with a clink
  and a puff of dust.
- **New finds** (Materials): parts found since the page last opened lie
  face down (dark wood, a gold star) as the page opens, shake, then turn
  over one after another in reading order (the back narrows to its edge,
  then the face pops up), each popping with a ring of
  its rarity's colour and a stone tap, and wear a gold NEW! tag until the
  page opens again. *call*: at most 8 turn on one opening (the rest just
  wear NEW); *call*: a small pill, not the reference's slanted ribbon,
  so it stays inside the card; the back shakes sideways rather than
  rotating, because turned frames show past the list's edge.
- **Drinking** (Potions): the bottle springs and bubbles rise from it in
  its colour over a soft glow.
- **The wheel**: while it waits, a slow wave of light runs round its
  bulbs (instead of all sitting at one level); when it lands, sparks in
  the prize's tier colour fly off the pointer. The chase while spinning
  and the blink on landing are as before.
- Specs: 11 new (`Flourish.spec`: embers stay on screen and fade at both
  ends, the edges' glow, the float's range, sparks rise then fall, the
  drop settles, the card's back narrows away
  before the pop, the idle wave stays between its levels). 4608 pass.
- Not tested in Studio: every moment above, the sound levels and the
  tab note's timing, the embers' cost on phones (34 images moved every
  frame while a menu shows), the cube turn on hover, the hammer drop
  waiting for the new hammer's paint. Checked in offline renders at 1920 x 1080, stopped part
  way through each moment.

### Menu separators without the diamond

> "Remove the diamond dot in menu seperators"

- `Kit.rule` now draws only the faded gold line; the small gold diamond
  at its middle is gone from every page (Hammer, Materials, Potions,
  Wheel), and so is the turn it made as a page opened (`Motion.cascade`).
  The line still draws out from its left as the page opens.
- Not tested in Studio; checked in offline renders of the Potions and
  Materials pages.

### Potion lines reworded; Steady Hand and Instant Drive removed

> "For auto reach: AUTO rarity threshold doubled for x min
> For midas: x coins for y min.
> Haste: Hammer moves x faster for y min.
> Twin finds: x chance to duplicate materials for y min
> Remove steady hand potions
> Sledge: AUTO breaks materials in one hit for x min
> Legendary Elixir: x1.5 luck and power for y min
> Fortune: Massively increased luck for your next material / next 3 materials
> Remove instant drive
> For blessing: Final luck x for y."

- **The lines** (`Potions.describe`), as the Potions and Market pages and
  the wheel's prize card show them:

  | Potion | Line |
  |---|---|
  | Luck | x1.175 luck for 2.5 min. (unchanged) |
  | Power | x2 power for 3 min. (unchanged) |
  | Auto Reach | AUTO rarity threshold doubled for 20 min. |
  | Midas | x1.25 coins for 2 min. |
  | Haste | Hammer moves x1.075 faster for 1.5 min. |
  | Twin Finds | 12.5% chance to duplicate materials for 2 min. |
  | Sledge | AUTO breaks materials in one hit for 1 min. |
  | Elixir | x1.5 luck and power for 7.5 min. |
  | Fortune (Legendary) | Massively increased luck for your next material. |
  | Fortune (Mythic) | Massively increased luck for your next 3 materials. |
  | Blessing | Final luck x1.2 for 12 h. |

  *call*: every line ends with a full stop, as the request's Midas and
  Blessing lines do, because the pages add " Working · 1:02", " A stronger
  one is working." or " In your potions." after it. *call*: Twin's chance
  keeps its half percent (12.5%, not 13%). *call*: Blessing loses "even
  while you're away"; its time still runs while the player is offline.
- **The short labels** on the wheel's prize list (`Potions.brief`) follow
  the same words: "x2 AUTO threshold · 8 min", "x1.075 faster · 1.5 min",
  "12.5% duplicates · 2 min", "next 3 materials luckier". *call*: the spec
  that keeps them short now counts characters, not bytes (the "·" is one
  narrow glyph but two bytes). Without that change, "x2 AUTO threshold ·
  20 min" would fail by one byte. The wheel's longest label is the same
  width as before.
- **Steady Hand and Instant Drive are gone** from Config, the market,
  `Potions`, the bench (`Run` no longer holds a nail's bend under the snap
  point for Steady Hand), the server (`Runs.driveNow` and Shop's Instant
  branch) and `Types`. Neither was in a starter pack, the Forger's Bundle
  or on the Daily Wheel. With fewer Epic to Mythic kinds, each of the
  rest comes up a little more often there; Luck stays at 4 to 5.5% of
  offers (the market spec's bounds).
- **Profile v15** pays held ones back in coins at the market's price:
  Steady Hand 45,000 / 180,000 / 675,000 (Epic / Legendary / Mythic),
  Instant Drive 240,000 / 900,000 (Legendary / Mythic), and a working
  Steady Hand as one held. *call*: coins rather than another potion,
  because neither has a close match left (Control and Overdrive became
  Power and Auto Reach).
- *call*: `Run.driveNow` stays as a pure helper (no potion uses it); the
  Fortune specs use it to move the bench along.
- **Bottles:** the Steady Hand jar and Instant Drive vial are gone from
  `tools/shop/potions.py`, the potion atlas and the shop model, which were
  uploaded again. New ids: model 107780992602095 and atlas
  77331820950380 (both approved).
- Specs: the two kinds gone everywhere, including from ShopAsset; every new
  line word for word; Fortune the only potion drunk at once. 4608 pass.
- Not tested in Studio: the new lines on the real pages (checked in
  offline renders of Potions, Market and the wheel), the v15 refund on a
  real saved profile, and the re-uploaded bottles.

### Potion packs removed

> "Remove potion packs and the ability to buy them"

- **Nothing sells potion packs now.** The pack catalogue
  (`Config.PACKS`, `Config.PACK_PRODUCTS` and their lookups), the server's
  pack opening (`Shop.openPack`, the `OpenPack` and `PackOpened`
  remotes), the Robux kind `"pack"` in `Store`, the `/pack` Studio
  command, `Potions.fromPack` / `Potions.packOdds`, and each kind's pack
  weight are gone. `Potions.weight` and `Potions.pick` lost their
  "market or pack" argument: the market is the only place potions are
  drawn.
- **Robux Shop:** the "See Packs" view (the five pack offers and the odds
  table) is gone. *call*: the right half of the bottom bar, where "Potion
  Packs · See Packs" was, now says what a retry is for: "Lost a rare
  nail?" and "Buy it back within 20 s of losing it, from R$ 9" (the window
  and the cheapest price are read from Config), with the nail icon, at
  the same size as the credits line on the left.
- *call*: the bundles' contents now take the plural for more than one
  ("2 Rare Haste Potions", not "2 Rare Haste Potion").
- **Potions page:** unopened packs no longer show in the list (no chest
  rows, no Open button, no reveal card); the list holds potions only.
- **Starter bundles:** *call*: each pack in them became a Power potion one
  tier above the tier that pack gave most often. Starter Pack: three
  Uncommon Power where its three Basic packs were. Forger's Bundle: three
  Rare Power where its three Greater packs were. Coins and the other
  potions are unchanged. The bundle models (crate and chest) stay; they
  never showed the packs.
- **Profile v16** turns packs a player still holds into the same Power
  potions (Basic → Uncommon, Greater → Rare, Mythic → Legendary) and
  drops the field. Every product id is still 0, so no one has bought a
  pack in a live game; this only matters for Studio test profiles and
  `/pack` grants.
- *call*: the PolicyService check for paid random items is gone from both
  the server and the Robux Shop. Nothing sold for Robux is random now, so
  the Starter Pack and Forger's Bundle sell everywhere instead of showing
  "Unavailable" where paid random items are restricted.
- Specs: no pack in Config or `Potions`, the bundles' new Power potions,
  and the market's Luck share now tested without the pack case.
- Not tested in Studio: the Robux Shop without the packs view (checked in
  an offline render), the v16 migration on a real saved profile, and
  buying a bundle.

### Polish: bundles, tooltips, sold out, drinking, chalkboard, wheel

> "Do 1-8" · "No need for 5-6"

Items 1–4, 7 and 8 of the polish list. The first-find banner (5) and
collection progress (6) were dropped.

- **1. Bundle contents as bottles.** The Starter Pack and Forger's Bundle
  list their coins ("25,000 coins" with the coin icon) and then each
  potion as its own bottle with "×n", strongest first. Hovering a bottle
  turns it and shows a tooltip, e.g. "2 Rare Haste Potions" in the tier
  colour, with the potion's line under it. *call*: each bottle cell is
  100 px wide.
- **2. Tooltips on the potion chips.** Hovering a chip at the bench shows
  the potion's name in its tier colour and what it does with the time
  left, e.g. "x1.175 luck, 4:05 left." Fortune says how many materials
  are left. The time updates while the tooltip shows. *call*: on a touch
  screen a tap shows it for 3 s. The tooltip is a new module
  (`Client.Tooltip`) on its own layer above every menu. It sits above
  what it describes, below it when there's no room, and stays on the
  screen. *call*: the chip leaves out the potion's full duration, so the
  line doesn't give two times. `Potions.effect` gives the effect without
  the time; `Potions.describe` is built from it and reads word for word
  as before.
- **3. Sold out.** An offer bought up to its stock gets a "SOLD OUT"
  stamp across its bottle. *call*: rust red, tilted 11°, over a dimmed,
  greyed bottle. Buying the last one bounces the stamp in with a new
  stamp sound.
- **4. Drinking.** Pressing Use clinks, tips the 3D bottle about 48° as
  if drunk, then sends up bubbles and a small burst in the potion's
  colour. When the server confirms, a ring swells round that row and its
  line bounces. Nothing flies to a tab.
- **7. Market chalkboard and bell.** The clock to new stock is now chalked
  on a small slate in a wooden frame, tilted 1.5°, with a stub of chalk
  on the ledge: "New stock in" in chalk white and the time in chalk
  yellow. *call*: the lettering is Patrick Hand, a Roblox font. When new
  stock comes in, a shop bell rings (a new sound) and the board rocks as
  the bottles drop onto their shelves.
- **8. Wheel.** The pegs already ticked and the 3D pointer already
  kicked. Added:
  - The ticks follow the wheel's speed: light and high while it races,
    louder and lower as it slows onto the prize.
  - The flat stand-in wheel's pointer now kicks too.
  - *call*: the wheel eases 3° past the prize and settles back onto it
    in the last 0.7 s, as if the pointer caught the last peg
    (`Wheel.turn`). It never leaves the prize's slice; a spec checks
    every slice at the widest landing offsets.
  - *call*: a top prize (Legendary or better, or a slice of 2% or
    less) plays a fanfare (a new sound) instead of the old reward
    jingle. It also gets a bigger burst off the pointer, a ring round
    the prize card, a second, bigger burst off the card, a small shake
    of the wheel, and the bulbs blink 2.2 s longer.
- **Sounds:** `shop_bell`, `sold_stamp` and `prize_fanfare` were made in
  `tools/sounds/synth.py`, added after the existing sounds so their files
  stay unchanged. They were uploaded (all three passed moderation) and
  wired in as the cues `bell`, `stamp` and `fanfare`.
- Specs: `Wheel.turn` (starts and ends where it should, goes forward
  then back, never past the prize's slice) and `Potions.effect` (every
  timed potion's line starts with it).
- Checked in offline renders: the bundles and a bundle tooltip, a chip
  tooltip, a sold-out offer, the chalkboard, the restock, and a top-prize
  win. The offline renderer was given the Patrick Hand font for the
  chalkboard.
- **Not tested in Studio:**
  - The tooltips on a real mouse and on touch.
  - The dimmed bottle and the bottle's tip, both in the 3D viewports.
    The drinking moment can't be seen offline.
  - All the new sounds in play, and the ticks' pitch and volume.
  - The wheel's settle-back, and the shake and ring on a top prize.
  - That Patrick Hand loads in Roblox as expected.

### Menus and the bench HUD after the seven reference screens

> "Follow these uis as closely as possible. You can use 3d models and
> textures or make new ones to do so. Make as little deviations as
> possible. The courtyard should also be updated to match the colors and
> textures as much as possible, with lighting baked in"

The request came with seven reference screens: Potions, Materials, the
bench ("work", with the combo), Market, Hammer, Robux Shop and Daily Wheel.
Lossless copies are kept in `tools/ui_art/refs/`. Every screen is laid out
in the reference's own pixels (1672 × 941), scaled by the screen's height.
The height counted is the whole screen, Roblox's top bar inset
(`CoreUISafeInsets`) included, because each reference is a whole screen.

- **Art cut from the references.** `tools/ui_art/refart.py` cuts sprites
  out of the reference pictures: the pack and pass pictures, page titles,
  swooshes, corner props, the wheel's pointer, the winged prize and its
  ribbon, the chalkboard and the blueprint. It also paints the plates and
  pills that have to stretch: the gold and green pills, the navy card, the
  gold and navy button plates and the find banner's plate. They are
  uploaded as the `Ref*` textures (`Shared.TextureIds`).
- **Menus** (in the commit "Menus after the seven reference screens"):
  - The sidebar is the navy cloth banner, with a gold ribbon on the open
    tab.
  - Cards are navy slate with a slate-blue rim.
  - Potions, Materials, Market, Robux Shop, Hammer and Daily Wheel sit
    where the references put them.
  - The wheel model has a brass rim and ring with twelve gold studs, and
    the references' slice colours with the gold top prize first. The page
    has the reference's side panel, prize list and prize reveal.
- **The bench HUD**, after the work reference. After the first pass the
  user wrote:

  > "Use the old strike auto material pill and make the background pill of
  > luck a blur featherbox"

  so STRIKE, AUTO and the find banner went back to how they were before
  the references, and only the rest follows the work reference:
  - **Find banner** (the material pill), at the top: the old rarity
    banner, as it was (`Client.Controllers.RarityBanner`,
    `Client.BannerStyles`, its old `RefRarityBanner` texture). The
    reference's navy plate was dropped and its upload is no longer used.
  - **STRIKE** and **AUTO**, at the bottom: the old dark plum glass
    buttons with their drop shadows, AUTO's rim and its lit state, as
    before.
  - **Combo**, top right: slanted display lettering, a cream "Combo" over
    a gold count, each with a dark outline and a hard shadow. The
    reference's flame sweeps under the count. There is still no bar.
  - **Luck**, bottom right: a green clover and "LUCK x2.4" in cream, on the
    feathered dark box the coins and menus already use (`Forge.shade`,
    `Forge.HUD_SHADE`) instead of a pill. *call*: Roblox can't blur part
    of the screen behind a gui, so "blur featherbox" is this soft-edged
    dark box, the one the menus' backdrop is drawn with, without a real
    blur.
  - **Potions** run along the bottom from the bottom-left corner. Each
    working potion is a bottle standing bare on the scene with its time
    left under it, as the reference draws them. The chips stop short of
    STRIKE. The coins are top right on the reference's dark coin pill.
- **Courtyard: not changed.** I started on the courtyard. I fitted the
  baked light to the work reference's colours as seen from the bench
  camera, and began adding ivy over the left, a crate with a teal banner on
  the right, and bushes at the gate posts. Then the user wrote:

  > "Never mind, cancel the rebaking of the courtyard, the old one is ok"

  None of that work was kept. The courtyard, its baked light
  (`tools/courtyard/lighting.json`) and its uploaded model are as they
  were.
- Checks: stylua, selene (0 errors, 0 warnings) and the Luau specs (4612
  passed, 0 failed). The HUD was checked in offline renders against the
  work reference.
- **Not tested in Studio:**
  - The HUD and menus on screens of other shapes: phones, tablets and
    ultrawide monitors.
  - The combo's zoomed display lettering, and the plates' stretched
    middles at small sizes.
  - The tapping-hand icon on a touch screen.

### Meshy slab trays: 700 materials, 16 to a tray

> "Using meshy, could you do this: iterate through the list of materials,
> 16 at a time, asking it to generate slabs of each material on a tray?
> Start with the first 16 batch as a pilot"

> "Make sure they are of the same height and width as well, ready for game
> use"

> "Generate only once for meshy. The whole generation is 16 slabs on a
> tray"

> "Ask meshy to make the image with nanobanana first, slabs of each
> material, all of same height and width on a tray"

> "Try again for the first 16 with thi approach"

> "Continue this, until at 400 materials"

> "Continue the meshy generation for the other 300"

- **Prompts.** `tools/slabs/tray_batches.py` writes
  `tools/slabs/tray_prompts.json`. It takes the materials in catalogue
  order, 16 to a batch, 44 batches in all. Each material is named with a
  plain colour word taken from its game colour, so the picture model knows
  what a made-up material looks like. The catalogue's 700 materials fill
  43¾ trays. *call*: batch 44's last four places went to four materials an
  earlier tray had left out (astralstone, starmarble, wishingstar,
  regolith).
- **One run per batch.** Each batch had one Nano Banana picture of the
  tray, then one image-to-3D run with that picture. Nothing was generated
  twice. Batches 1–25 cost 615 credits and batches 26–44 cost 456 (1,071 in
  all).
- **Splitting.** `tools/slabs/tray_split.py` cuts each tray into its 16
  slabs. It names them by matching the slabs' colours to the materials'
  game colours, and bakes each slab's textures onto its own layout. In
  batch 31, Meshy welded 14 of the 16 slabs to the tray's floor. The split
  now cuts such a tray just above its floor, and all 16 came out.
  `tools/slabs/tray_bleed.py` then takes the tray's orange off the foot of
  each slab.
- **Sizes.** Every slab is scaled evenly to the bench slab's width (7.92
  studs) and keeps the height and depth Meshy gave it. The user wrote:

  > "No need to flatten then, but you can scale them, could you show one
  > in game? You can move the bench down for their bigger height"

- **Colours are Meshy's.** The user asked:

  > "Are you recoloring them? It seems like you are confusing certain
  > materials they generated for others and recoloring them"

  Slabs are no longer recoloured. A slab far from its material's game
  colour (more than 35 in Lab) is flagged in the split's report, and its
  colours are left as they are.
- **Result.** 692 of the 700 materials have a slab. Eight have none, because
  Meshy fused or dropped their slab: orichalcum, sphinxstone, dreamstone,
  nectarwood, prophetstone, angelhair, skyriver and memorycoral. 84 slabs
  are flagged far from their game colour (43 of them in batches 26–44).
- **Where they are.** The slabs are in `tools/slabs/meshy_trays/`. That
  folder is not in git, because the models are large. They have not been
  uploaded, and the game's bench block is still the game's own block with
  its painted maps. A paid redo of the eight missing slabs, and wiring the
  Meshy slabs into the game, are left to the user to ask for.
- **Renders.** The user asked:

  > "Can you show more renders of different materials made by meshy?"

  Ten materials were drawn offline on the bench, each in its own fitted
  tray under the place's Future light: slate, oak, marble, cast iron,
  quartz, emberstone, shell, zenithstone, crystalbark and diamond. The
  renders were sent in chat and are not in the repository.

### The bench: stone under the block, then a Meshy tray in courtyard timber

> "Also, make the bottom wood plank below the slab a stone slab like the
> floor instead"

> "Actually, could you use a tray from the meshy renders to be used as a
> base for the blocks?"

> "Make the tray color match the wood color in the background"

> "It should also be rendered like this in game"

- **Stone.** The two planks the block lay on are now slabs of the
  courtyard's flagstone. Their texture is `BenchStone`
  (`tools/courtyard/bench_stone.py`, uploaded with the other textures). The
  offcut beside the bottom one stays wood.
- **The tray.** `tools/slabs/tray_base.py` takes a Meshy tray, removes its
  slabs, and fits it round a slab. The rim keeps its shape and only the
  middle stretches. *call*: the tray is batch 2's.
  - **Colour.** The texture is recoloured to the courtyard's timber: the
    mean colour and spread of the atlas's wood cells, with a little more
    spread of light (`GRAIN` 1.5) so the grain still shows.
  - **Game sizes.** `tools/slabs/tray_game.py` builds the game's tray round
    the game block (7.92 × 0.42 × 3.28 studs). *call*: 0.15 studs of room
    each side, the rim at 0.35 of the slab scale, and the floor 0.8 studs
    thick (the old top stone's height) with the rim 0.28 above it. The
    result is 9.57 × 1.08 × 4.90 studs. It is exported as an FBX with 1024
    colour, normal and roughness maps, and uploaded (model
    107869077844574, `Shared.TrayAsset`, `ReplicatedStorage.TrayLook`).
- **In game.** `Server.Systems.BenchTray` loads the tray and lays it on
  every bench in place of the top stone (tagged `BenchTop` by
  `Server.Systems.Stations`). The block lies in the tray (how high: see
  the next section but one).
  - *call*: the tray is only drawn. The stone under it stays as the
    collider and is hidden, so the block's halves land where they did
    before and can pass through the low rim as they fly off.
  - The stone gets an `UnderTray` attribute, so clients draw no plank
    detail on it (`Client.Controllers.StationRenderer`).
  - *call*: the bottom stone was widened to 10.2 × 5.4 studs to carry the
    tray.
  - Under the baked light, `Client.Controllers.BenchTone` dims the tray
    like the slabs, from its measured brightness (`TrayAsset.brightEnd`).
  - If the tray can't load, `ReplicatedStorage` gets a `BenchTrayError`
    attribute and the benches keep their top stone.
- **Not tested in Studio:** where the tray sits and which way round it
  faces after `ImportFit`; its look under the live light; the halves
  flying through its rim. The tray's three maps and the `BenchStone`
  texture have passed moderation.

### Future light in game: the sun, the forge and the lanterns

> "Could you try rendering it in roblox future shading as well?"

> "For the lighting, make the lamps around light sources too, along with
> the furnace"

> "render the future lighting and light source furnace and lamps in game
> too"

- **Two ways to light the courtyard**, chosen by `Config.COURTYARD_LIGHT`:
  - `"future"` (the default now): the courtyard is uploaded a second time
    without its baked light ("Nail Courtyard (live light)",
    `CourtyardAsset.plainAssetId` 119360816829402,
    `tools/courtyard/upload.py --plain`). The place's own light lights it:
    Technology Future, the sun and its shadows, the sky and the
    Atmosphere, as `default.project.json` sets them. Its parts cast
    shadows; fire and lantern glass don't.
  - `"baked"`: the old way. The light is in the corner colours, under an
    even light a stop brighter, and the bench is dimmed to match.

  `"future"` falls back to `"baked"` if the plain model's id is 0. The
  model carries a `Light` attribute that tells clients which way it is
  lit.
- **Lamps and forge.** `Client.Controllers.CourtyardMesh` hangs a real
  PointLight at the forge and at each of the eight lanterns, at the places
  and colours the export lists (`CourtyardAsset.lights`).
  - Under the live light they are the only lamplight: full strength, and
    every one casts shadows.
  - Over the bake they run at 0.75 strength, and only the forge casts
    shadows (the lanterns' shadows are baked in).
  - The forge's light wavers by about 20%: a slow swell with a quicker
    flutter on top.
- **The bench under the live light.** The even light and the bench
  dimming are off. The key light over the bench stays. *call*: the stone
  slabs are drawn at 0.9 grey instead of 0.32, the flagstones' brightness
  under the sun.
- **Renders.** The bench was drawn offline under Future:
  - the courtyard lit by the sun, the sky and the lamps, with the bench's
    shadows;
  - the bench by the sun's shadow map, the ambients and the key light;
  - then the place's bloom, depth of field and colour correction.

  None of the lanterns is within 14 studs of the bench, so they light the
  courtyard round it but not the bench. These are estimates of the look,
  not Roblox's renderer.
- **Not tested in Studio:**
  - The plain courtyard loading.
  - How Future looks on it, and the sun's angle against the walls.
  - The cost of nine shadowed lights and a shadow-casting courtyard on
    phones. If it is too much, set `COURTYARD_LIGHT` to `"baked"`.
  - The forge's flicker.

### The slab stands clear of the tray

> "Move the stone slab down a bit, such that it peeks out as much as the
> height of the old slabs"

- **What changed.** The slab stood only 0.14 studs above the tray's rim.
  The stone under the tray and the tray on it are now 0.28 studs lower, so
  the rim is level with the slab's underside. The slab's whole thickness
  (0.42 studs) shows above the rim, as the slabs showed before the tray.
  The slab, nail, hammer and camera have not moved.
  - The request first read as "the stone under the tray". A follow-up
    made it clear: "I mean, put a meshy slab into it, and make it peek out
    as much as a normal slab". The lower tray stayed because that is what a
    Meshy slab needed: lying on the tray's floor, a slab 0.70 studs tall
    ends where the game slab ends (2.42) and shows 0.42 above the rim. See
    "Meshy slabs fitted to the game's tray" below. When the Meshy slab was
    dropped, the lower tray stayed anyway, filled up to its rim. See "The
    tray filled: a wood slab under the game's slab".
- **How.** In `Server.Systems.Stations` (`STACK`), the bottom stone is
  0.92 studs tall instead of 1.2. The hidden top stone is 1.08 instead of
  0.8, as tall as the tray. `Server.Systems.BenchTray` still lays the tray
  at that stone's underside, so its code is unchanged, and the tray model
  is not re-uploaded.
- **The gap.** The tray's floor is now 0.28 studs under the slab, which
  rests on the hidden stone as before. The room round the slab is 0.15
  studs, so from the bench camera the gap shows only as a thin dark line
  at the slab's foot. Since the tray was filled, the gap is gone: the slab
  lies on the tray's flat top.
- If the tray can't load, the top stone shows at its new height, so the
  stack has no gap.
- **Render.** The bench frame with the Future light was rendered again
  with the lower stone and tray (offline, not Roblox's renderer).
- **Not tested in Studio.**

### Meshy slabs fitted to the game's tray

> "I mean, put a meshy slab into it, and make it peek out as much as a
> normal slab"

> "You can rescale the meshy models to fit"

> "Rescale their height so they all peak out that way too"

> "When rescaling height, just crop the bottom"

- **What.** `tools/slabs/tray_fit.py` makes every Meshy slab fit the game's
  tray. It cuts the slab 0.70 studs under its top face and throws the rest
  away. It then squeezes the footprint to the game slab's 7.92 x 3.28 studs
  and centres it. (It first rounds the slab's edges; see "Names painted off
  the slabs, and smooth edges" below.) Lying on the tray's floor (1.72
  studs up), the slab's top face is where the game slab's top is (2.42).
  It shows 0.42 above the rim, as the game slab does. 0.70 is the rim's
  0.28 over the floor plus the game slab's 0.42.
- **Height is cropped, not squashed.** Each slab keeps its own height
  scale, so its sides and edge weathering are not flattened. Triangles
  crossing the cut are split, and their texture coordinates and normals
  are carried onto the new corners. The cut is left open: it lies on the
  tray's floor, where no camera sees it.
- **Footprint.** Meshy's slabs are about as wide as the game slab but
  about twice as deep. Depth is scaled by a median 0.47 (0.42–0.66 for
  nine slabs in ten), and width by 0.92–1.78 (median 1.00). That leaves
  0.15 studs of room on each side inside the tray (8.22 x 3.58 inside).
- **The top face.** It is the area-weighted median height of the
  upward-facing faces within a stud of the highest point.
  - *call*: a crystal, feather or spike standing on a slab does not count
    as its top. The slab's body peeks out 0.42 like the game slab, and the
    decoration stands above it.
  - Across the 692 slabs, the highest point stands a median 0.07 studs
    over the top face. 90% stand less than 0.29 over it. The tallest is
    griffinquill's feathers, at 0.92; about 25 slabs carry decorations
    over 0.45.
  - Most tops bulge or tilt a little: slate's top runs from 0.07 under its
    median to 0.15 over it. Meshy rounded most slabs' front edges, so the
    front face looks a little taller than the game slab's square edge. The
    silhouette ends on the same line.
- **Six thin slabs.** Meshy made worldturtleshell, timelineknot,
  worldsedge and infinitebanyan (batch 43) only 0.35 studs deep, and
  celestialcrystal and solsticestone (batch 16) 0.63. They are stretched
  5–9x in depth to fit and look smeared. They would need a new Meshy run,
  which has not been done (Meshy runs only when asked).
- **Renders.** The bench frame with the Future light, with ten fitted
  slabs in the game's tray: slate, oak, emberstone, griffinquill,
  wyvernscale, marble, castiron, crystalbark, diamond and obsidian. They
  are offline renders, not Roblox's renderer. More followed; see "More
  Meshy slabs on the bench" below.
  - The renderer first set each slab's highest point at the game slab's
    top. That sank slabs with raised decoration (emberstone by 0.40) and
    was fixed: the cut lies on the tray's floor.
- **Not in the game.** The fitted slabs are local files, in the
  gitignored `tools/slabs/meshy_trays` work (`tray_fit.py --list` writes
  all 692). They are not uploaded, and the game still uses its own slab.
- **Not tested in Studio.**

### All 700 Meshy slabs on sheets

> "Show all 700 slabs"

- `tools/slabs/tray_sheets.py` draws every slab from the front and above
  (`tray_look.py`), in the order of `tray_prompts.json`. The output is
  seven sheets of 100 and one overview of all 700. Each tile carries the
  slab's number and material.
  - 692 materials have a slab. Eight have none, and their tiles say "no
    slab": orichalcum, sphinxstone and dreamstone (batch 14), nectarwood,
    prophetstone, angelhair and skyriver (batch 35), and memorycoral
    (batch 41).
  - 84 slabs whose colour is far from their material's game colour carry
    an "off colour" tag.
  - Each slab is drawn from `slabs_plain` (names painted out) where there
    is one, else `slabs_clean`, else `slabs`.
  - With `FIT_DIR`, it draws the fitted copies instead.
- **The tray's orange.** Before the sheets, `tray_bleed.py` ran again on
  batches 1–25, which had been cleaned only in part. Every batch is now
  cleaned.
- **Lettering.** Seven trays came back with each material's name painted
  on its slabs' tops, some of it garbled, mirrored or turned sideways:
  batches 16, 19, 28, 34, 38, 40 and 42 (110 slabs). No other tray has
  lettering. The names have since been painted out, and the sheets show
  the plain slabs; see "Names painted off the slabs, and smooth edges".
- **Seen on the sheets** (not fixed; each would need a new Meshy run):
  - The six thin slabs above show as strips.
  - A few slabs are not slab-shaped: manticorespine is a tangle of
    spines, and imperialjade is a leaf.

### Names painted off the slabs, and smooth edges

> "Paint over and remove the names on top of them. Also, give all of them
> smooth edges"

- **Names.** `tools/slabs/tray_names.py` repaints the slabs of the seven
  lettered trays (batches 16, 19, 28, 34, 38, 40 and 42). For each slab:
  - Its top is drawn into texture space from its upward-facing triangles.
  - The name is found as rows of letter shapes: stable light or dark
    regions (MSER) of letter size, three or more side by side on one line.
    A second word stacked under the first, and names turned a quarter turn
    in the texture (batches 38 and 40), are found the same way.
  - *call*: letter rows, not thin strokes. The first try looked for thin
    light and dark strokes. On wood it took the grain as well (goldenwood:
    171,000 pixels) and smeared it. Grain, scales and spots are not
    letters in a row, so the row search leaves them alone.
  - One box covers all the name's lines, with a line's height of margin at
    each end for a first or last letter the search missed. The box is kept
    2% of the texture's height off the rim, so the edge weathering stays
    ("Remember to keep the edge weathering for the slab retexturing").
  - The box is painted in the colour, normal and metal-roughness maps
    alike. The quietest clean patch of the same top is shifted over it and
    blended in (Poisson). That patch has the fewest strokes, is close by,
    lies at least 7% inside the rim and stays off the name.
  - *call*: where no clean patch is big enough, the box is inpainted
    instead. That fill is smooth, with no grain.
  - A second look at the painted top catches letters left near the box (a
    short stacked word like "Ore", or a stray end letter) and paints them
    the same way.
- **Result.** 110 slabs had a name, and on the before/after review sheets
  every name is gone.
  - 33 slabs needed one patch, 62 needed two, and 15 needed three to five.
  - A patch covers a median 7% of the 1024 x 1024 texture.
  - celestialcrystal and solsticestone (two of the thin slabs) had no name.
- **Fills that show.** These were accepted:
  - wyrmpearl, foreverwood, undyingflame and cometore show a smooth patch,
    a wedge, a dark smear or a bar where the name was.
  - missingtexture loses part of its checks.
  - memorywood's grain breaks under the patch.
- **A fix on the way.** OpenCV's `seamlessClone` writes into the mask it is
  given. The first runs handed it the box itself, so the normal and
  metal-roughness maps were painted through a shrunken box, and the counts
  came out tiny. It now gets a copy.
- **Output.** `slabs_plain/<material>.glb` for all 16 slabs of each
  lettered tray, beside `slabs_clean`. `tray_sheets.py` and the list it
  writes for `tray_fit.py` take `slabs_plain` first, so the sheets and the
  fitted slabs are the plain ones.
- **Smooth edges.** `tray_fit.py` now rounds every slab's edges before it
  fits the slab.
  - Every triangle is split in four. Then 12 rounds of Taubin smoothing
    (shrink by 0.5, swell by 0.53) round off Meshy's jagged, chipped
    edges and corners, while the slab keeps its size and its faces stay
    flat.
  - Texture coordinates move with the vertices, so the paint and the edge
    wear stay on.
  - Normals come from the smoothed shape and are shared across texture
    seams, so no seam shows. Open edges, where a mesh has a hole, stay
    put.
  - *call*: one split and 12 rounds. From the bench camera the edges read
    round, and the faces keep their shape.
  - Triangles: a median 540 per slab from Meshy, and 1,380 after the split
    and the cut. The most is dragonscale's 15,176, under the 20,000 Roblox
    takes per mesh.
- All 692 slabs were fitted again, smoothed, from the plain slabs.
- **Not in the game**, as before: the slabs are local files and are not
  uploaded.
- **Not tested in Studio.**

### More Meshy slabs on the bench

> "Show more meshy slabs ingame"

- **Renders.** The bench frame with the Future light, each with a smoothed,
  fitted slab in the game's tray. They are offline renders, not Roblox's
  renderer.
  - First 18: slate, oak, marble, castiron, emberstone, wyvernscale,
    diamond, obsidian, gold, jade, ruby, amethyst, mithril, runesteel,
    supernova, impactglass, grailgold and seraphmarble.
  - Then eight whose names were painted off: starlite, goldenwood,
    cometore, magussapphire, candlestone, cloudmarble, neverruststeel and
    monolithofages.
- **Seen.**
  - grailgold's sides are white under its gold top, as Meshy painted them.
  - mithril has a dark seam across its front.
  - wyvernscale's scales stand above the top line, like decoration.
  - goldenwood and candlestone are close to the tray's orange and read
    less clearly against it than the blue, white and dark slabs.
- **Not in the game.** The game still uses its own slab. Using these means
  uploading 692 meshes, each with three 1024 x 1024 maps, which has not
  been asked for. The Meshy slabs were then dropped (next section).
- **Not tested in Studio.**

### The tray filled: a wood slab under the game's slab

> "Never mind, no need for the meshy slab, but keep the tray. Show a
> normal slab on it"

> "Could you fill up the top of the tray so it looks like a wood slab?"

> "Paint over the markings made by the slabs that were on it too"

- **Meshy slabs dropped.** No Meshy slab was ever wired into the game, so
  nothing changes there. The bench keeps the game's own slab
  (`Shared.SlabAsset`, painted per material).
  - *call*: `tray_fit.py`, `tray_names.py`, `tray_sheets.py` and the fitted
    slabs stay in `tools/slabs` as they are, unused.
- **Tray kept** at its lower height. Its rim is level with the slab's
  underside, so the slab's whole 0.42 studs show above it.
- **Filled.** `tools/slabs/tray_game.py` (`FILL`) lifts the floor and the
  rim's inner face to the rim's top, 1.08 studs above the tray's underside
  (551 vertices). 82 faces are dropped: the inner walls, now flat, and
  faces left lying face down on the top (folds in Meshy's floor, never
  seen from above). Every point of the top is still covered by faces that
  face up.
  - The tray is now a solid wood block with the rim's rounded outer edge.
    The slab lies on its flat top, and the trench and the dark line at
    the slab's foot are gone.
  - *call*: vertices up to 0.12 studs outside the room's edge (`LIP`) are
    lifted too. That takes in the rim's inner face, so no groove is left
    round the slab.
- **Markings painted over.** The floor's paint carried the outlines of the
  16 Meshy slabs the tray was made with: coloured rims and a darker grid.
  They show whenever a block bursts and the next one drops in.
  - The top now has its own UVs, laid flat on the floor's old island in
    the texture atlas (`TOP_ISLAND`). That island is repainted in all
    three maps.
  - Colour and roughness use the grain of four plank interiors from the
    tray's own sides (`TOP_GRAIN`), stretched along the long side. Each of
    the 10 strips is evened to one tone and feathered into the next, so
    no seam or line shows. The normal map there is flat.
  - The rim and the tray's sides keep their paint and edge wear.
  - *call*: one clean board, not separate planks. "A wood slab" reads as
    one piece, and plank seams would have been new lines on it.
- **Uploaded again.** The model (2,642 triangles, one MeshPart
  `BenchTray`) and its three maps.
  - Model 96039902040342, approved.
  - Colour 137222409394831, normal 97591203314765 and roughness
    101829208333639 were still in moderation review when uploaded. Until
    they pass, the tray may show without its paint.
  - `Shared.TrayAsset` and `assets/tray/TrayLook.model.json` were
    regenerated. `floor` is now 1.08; nothing reads it.
  - No Luau code changed: `Server.Systems.BenchTray` places the tray by
    its bounds, as before.
- **Renders.** The bench frame with the Future light, the game's slate
  slab on the filled tray, and a top-down view of the bare tray. Both are
  offline renders, not Roblox's renderer.
- **Not tested in Studio.**

### Meshy slab paint fitted onto the game's slab

> "Try fitting every meshy model's texture onto our slab, using the
> texture's bevelled edges as guidelines. You can modify them if required
> too"

- **What it makes.** `tools/slabs/meshy_fit.py` carries each Meshy slab's
  paint onto the game's block (`block.py`, the mesh the game's slabs
  use). It does this for 686 of the 692 materials that have a Meshy slab
  (six are left out, below), using
  the copy with its name painted off where there is one.
  - The maps are colour, normal and roughness, plus metalness for the
    9 slabs with real metal in them.
  - They are written to `assets/maps/meshy_slabs/Slab<Name>_*.png`,
    which git does not keep, as with the Meshy slabs they come from. Run
    the tool again to make them.
  - Nothing in the game changed. The maps are not uploaded, and the
    game's slabs still wear their own paint.
- **The bevelled edges as guidelines.** Each Meshy top was laid out seen
  from above, so its picture ends where the slab's bevel turns past 45°.
  That edge is laid on the middle of the block's chamfer.
  - Along each edge the painted bevel is found in the paint: a band from
    the edge in to where the colour settles to the top's own. It might be
    a rim highlight, a facet frame or a darker line. On 2416 of the
    2744 edges the band was found that way. On the rest nothing was
    painted along the edge, so the band ends where the surface stops
    sloping.
  - Each band keeps its width in studs and lies along the block's edge.
    Only the paint inside the bands is squeezed to fit.
  - Each row and column of the Meshy top is stretched to its own ends. A
    ragged or notched edge is straightened onto the block's straight one,
    with its rim.
  - `guides/<name>.jpg` shows each Meshy top with the edges it was fitted
    to (green) and the inner line of each band. The line is yellow where
    the band was found in the paint and blue where it was found by the
    slope. `fit.json` lists each slab's band widths and how they were
    found.
- **Modified where needed.**
  - **Squeezed front to back.** The Meshy tops are 3.9 to 7.9 studs
    deep and the block is 3.28, so inside the bands the paint is squeezed
    1.2 to 3.4 times (median 2.6). Their length already matches the
    block's.
    - *call*: squeezed rather than cropped. A crop would leave a seam
      along the middle of the slab, where the nail goes. Round shapes
      such as scales, knots and gem facets come out that much flatter
      front to back.
  - **Tops in pieces.** Some Meshy tops are made of separate pieces, such
    as bamboo's culms. bamboo, blossomwood, fur, mandrakeroot, pallasite,
    septarian, verdant and whirlpoolstone each had less than 90% of their
    top in one piece. The gaps between pieces are closed (up to 0.15
    studs) before the top's outline is read, so the whole top is fitted
    and not just its largest piece.
  - **Six thin slabs left out.** worldturtleshell, timelineknot, worldsedge
    and infinitebanyan are 0.35 studs deep, and celestialcrystal and
    solsticestone 0.63 (see "Six thin slabs" above). Fitted to 3.28 they
    smeared into streaks down the top, so no maps are made for them.
    `fit.json` lists them with `left_out`.
    - *call*: these six keep the game's own slab paint. They would need a
      new Meshy run, which has not been done.
  - **Sides folded over from the top.** The Meshy slabs' own sides were
    painted from above, so their paint runs in streaks down them. That is
    the look "some materials have sides that drag down" asked to be rid
    of.
    - Each side and end of the block shows the top's paint folded over
      the edge instead, mirrored: a point is as far down the side as it
      is in from the edge on the top. The bevel's paint wraps evenly
      round the edge, and the side carries on from the top without a
      seam.
    - A break shows the paint just beside the cut, the way a cut through
      the material would.
    - *call*: mirrored rather than unfolded outward like the game's own
      painter (`unfold` in `paint_slabs.py`). There is no paint beyond a
      Meshy top's edge to unfold.
  - **Underside.** It shows the top's paint seen from below. The Meshy
    undersides lay on the tray and were never painted.
  - **Normals.** Only the normal map's own bumps are carried over.
    - The Meshy meshes are made of faces at many small tilts. When those
      tilts came across with the bumps, the facets showed as triangles on
      the block's flat top.
    - The squeeze does not steepen the bumps.
    - *call*: the block's edges get their rounding from the edge wear,
      not from the Meshy bevel's slope.
  - **Edge weathering kept.** Every block gets the edge wear every slab
    has (`sheetpaint.weather`, by the material's kind): a worn rim,
    rounded edges, cracks on stone, grime low on the sides and moss. This
    follows "Remember to keep the edge weathering for the slab
    retexturing".
  - **Colours** stay as Meshy painted them.
    - *call*: no levelling or recolouring.
    - 80 of the slabs were flagged earlier as far from their
      material's own colour. They are fitted like the rest and marked
      "(far)" on the sheets.
- **Review.**
  - Eight contact sheets show each Meshy top with its guidelines beside
    the fitted block, lit: its top, a chamfer and its front.
  - Bench frames of 12 materials show the fitted block on the filled
    tray under the Future light. These are offline renders, not Roblox's
    renderer.
- **Not uploaded and not tested in Studio.** Using these in the game would
  mean uploading three or four maps for each of the 686 slabs. Then the
  map ids in the slab looks Rojo builds from `assets/slabs`
  (`SlabSkin.LOOKS`) would have to point at them in place of the slabs'
  own maps.

### Meshy slabs at their own shape

> "Try leaving it the slabs at its original width, unstretched as much as
> possible, and render them in game"

> "Its fine if the original scale is squarish, no need to extend its width
> so much"

> "It works, but it seems like patterns are slightly distorted, like the
> heart"

> "Once you are done, make versions for cube and hammer, and put the new
> textures in the game"

> "Make sure patterns dont get broken on the hammer, and patterns are
> centered well on the cubes"

- **What it makes.** `meshy_fit.py --shape` fits each Meshy slab's paint
  onto a block shaped like that slab's own top, so the paint is not
  squeezed. The maps go to `assets/maps/meshy_slabs_shape/`, which git
  does not keep (like `meshy_slabs/`). Run the tool again to make them.
  `meshy_looks.py` then turns them into the game's slab, hammer and cube
  maps (below), and `upload.py` sends them.
- **The block takes the top's shape.**
  - The block keeps the game's depth, 3.28 studs, and is narrowed along
    its length so its top, measured between the middles of its chamfers,
    has the Meshy top's own length-to-depth ratio. The Meshy top is
    measured between its bevel guidelines (the median length of its rows
    and of its columns).
  - The whole top, bevel bands and all, is laid on it at one scale, the
    same along and across (`top_even`). Motifs keep their shapes: a
    clover stays a clover, a heart stays a heart, scales stay round.
  - **No stretching row by row.** The first version stretched each row and
    column of the Meshy top to its own ends, as the squeezed fit does.
    Meshy outlines are wavy and their corners rounded, so that bent
    whatever lay inside: the heart came out lumpy and the phoenix's eye
    oval. Now the paint is bent only within 0.35 studs past each edge's
    bevel band (`EDGE_ZONE`), fading to nothing inward, so the bevel still
    lies along the block's straight edge and the middle is untouched.
    - Where an edge lies far inset (a rounded corner), it is followed only
      part of the way (`EDGE_GIVE`), and each edge's course is smoothed
      along it (`EDGE_SMOOTH`). Without that the paint folded over itself
      in the corners; with it, none of the 676 folds over anywhere
      (`fit.json` `least_turn`, the least local stretch against an even
      map, is 0.03 at worst).
    - *call*: corners squeeze their paint a little instead. They carry the
      edge wear, so it hardly shows.
  - Lengths run 3.06 to 6.88 studs (median 3.63, half of them between
    3.34 and 4.41), against the game block's 7.92, so most slabs come out
    squarish.
  - *call*: narrowed rather than kept at 7.92 with the top uncropped.
    Keeping the length would need the paint stretched along (the thing
    asked to be avoided) or a top made longer by repeating its middle,
    which cut through motifs and left seams. A crop of that kind was tried
    first and dropped after the second message.
  - *call*: never made longer than the game's 7.92. No Meshy top is
    longer than it is deep by more than the block's own 7.92 : 3.28, so
    this never comes up in practice; it is a cap only.
- **Only maps and a length per material.** The block is the game's Block
  mesh (`block.py`) sized along its length, on the same texture layout.
  In Roblox that is the slab MeshPart's `Size.X`; the mesh is not
  changed. The paint is baked onto the narrowed block, so the end
  chamfers (which narrow with it) and the edge wear are measured in true
  studs. `fit.json` gives each slab's `scale` and `length`.
- **Everything else as before.** Bevel guidelines, sides folded over from
  the top, the underside, normals, colours and the edge weathering
  ("Remember to keep the edge weathering for the slab retexturing") work
  as in the squeezed fit above. The same six thin slabs are left out.
- **Review.**
  - `review/<name>.jpg` shows each block at its true proportions: its
    top, a chamfer and its front.
  - Bench frames of 17 materials show the narrowed block on the filled
    tray under the Future light, the nail in its middle. These are offline
    renders, not Roblox's renderer.
- **Clean tops.** `--shape` also keeps each top as Meshy painted it,
  before the slab's edge wear, at its own proportions (`clean/`), and
  records the box inside its bevel bands (`fit.json` `"inner"`). The
  hammer and the cube are made from that, so neither carries the slab's
  bevels or wear twice.
- **Hammers: whole copies, never cut up** (`meshy_looks.hammer`).
  - Every Meshy top is one composed picture: planks with their knots, a
    wall of bricks, a heart. The image quilting the other hammers are
    filled out with (`zoomout.py`) cuts such a picture into pieces. A first
    try with it scattered bits of hearts over the head.
  - Each flat face of the head gets its own whole copies, centred on it, at
    one scale both ways: the shown face and its back, the top and bottom,
    and the two striking ends. On each face the count is the one that
    covers the face best, preferring fewer (`copies`). For the heart that
    is two side by side on the shown face, one on each end and three small
    ones along the top and bottom.
  - The shaft has the picture upright along it: two copies round it, one
    facing the front, and as many up it as fill the part between the
    collar and the grip.
  - Past a copy's edge the picture runs on mirrored, so seams match and a
    face's leftover margin shows only the picture's own border. A mirrored
    copy's bumps lean the other way.
  - The cup, collar and grip take the shown face's copies mirrored on over
    them. They are small and mostly round.
  - *call*: whole copies, smaller than the 1.5x hammer zoom. The whole top
    fits a face only zoomed out about 2.4 to 4 times; a bigger copy would
    be cut at the face's edge, which is what was asked against.
  - *call*: book-matched mirror copies, rather than plain repeats, on
    faces that take two or more. Repeats would put a hard seam between
    copies.
  - Then the usual subtle edge wear for hammers (`wornhammer.dress`, which
    now takes the head's and shaft's maps separately from the rest's).
- **Cubes: the top centred on every face** (`cubepaint.py`).
  - A material painted from its Meshy slab has `"top": true` in
    `slabs.json`. Its cube is painted from the clean top
    (`assets/maps/slabs/tops/`), not from the slab's chart.
  - Each seen face (front, top, right) shows the same centred square of
    the top, the right face mirrored across, so the heart, the brick
    courses or the feather sit in the middle of each face. The hidden
    faces take squares as before.
  - *call*: centred, not the busiest square (which the other cubes use).
    The busiest square cut the heart off-centre.
- **In the game.**
  - Each of the 676 slabs used, its hammer parts and its cube now use these
    maps (`assets/maps/slabs`, `assets/maps/parts`, cube maps from
    `cubepaint.py`), uploaded by `upload.py`: 6,116 new images (2,039 slab, 2,039 hammer
    part and 2,038 cube maps), none failed. When the ids were written, 6,113
    were still in Roblox's moderation ("Reviewing") and 3 were approved.
  - **Each slab its own length.** `upload.py` writes each slab's share of
    the block's 7.92 studs to `Shared.SlabAsset.lengths` (676 entries,
    3.06 to 6.88 studs). `SlabSkin.length` and `SlabSkin.sized` read it.
    - The skinned block (`BlockLooks.apply`) is made at that length round
      the same middle, so the nail stays in its middle. The block's own
      part keeps the bench size under it.
    - The client's whole block, its split halves (their bodies and where
      they burst from) and the landing dust (`StationRenderer`) use the
      same length.
    - The skin carries its share as `LengthShare`, so `LiveLook` sizes
      overlays and lights as for a whole slab.
    - Specs: shares stay between 0.2 and 1; only the length narrows;
      endless levels share their base's; the halves meet in the middle.
  - The six thin slabs left out keep their own paint and the full length.
  - The ten materials removed from the game (next section) are still
    fitted (`fit.json`), but `meshy_looks.py` and `upload.py` skip them.
  - Glow: no Meshy slab has a glow map, so a glowing material glows only
    as Meshy painted it. Its socket's round glowing pieces keep its tint.
- **Not tested in Studio.** Checked with the specs, stylua, a Rojo build
  and offline renders (`basichammer.render`, `cubepaint.review`, the bench
  frames). Selene did not run: it could not download Roblox's API list in
  this environment.
  - Not seen in Roblox: the narrowed block on the bench, a split, and how
    the shorter slab sits in the tray.
  - The tray stays sized for the 7.92 block, so a squarish slab leaves its
    ends open.

### Ten materials removed

> "Remove coral mosstone ball lightning cold iron black opal wyvernscale
> cluster serpant scale labrodite frostbirch"

> "Drop those from the game"

- **Removed:** Moss Stone (1 in 36), Coral (50), Black Opal (1,200),
  Frostbirch (2,060), Cold Iron (2,450), Crystal Cluster (2,500), Wyvern
  Scale (2,600), Serpent Scale (2,700), Labradorite (3,100) and Ball
  Lightning (8,100). 690 materials are left.
  - *call*: "cluster" is Crystal Cluster (id `cluster`), the only
    material by that word; "serpant scale" and "labrodite" are Serpent
    Scale and Labradorite.
- **Where they went.**
  - `Config.MATERIALS` no longer has them, so they are never rolled and
    the Materials page, the slot picker and the cubes don't list them.
  - Their particles are gone from `MaterialFx`. Labradorite is gone from
    `MaterialLive`'s two gem lists.
  - The specs that named Frostbirch and Ball Lightning no longer do.
- **Saved games need no migration.** `PlayerData.sanitize` already keeps
  only ids it knows when a profile loads:
  - a hammer slot holding one of the ten comes back empty;
  - the stash, the found list and the broken counts drop them;
  - a Fortune whose drawn nails include one stops its list there.
- **The other materials keep their odds.** `tools/removed.py` lists the ten
  with their 1-in numbers. `write_config.py` and `add_materials.py` skip
  them and keep those numbers taken, so their own spacing doesn't move.
  - Run again, `add_materials.py` writes the same `Config` and
    `MaterialFx` byte for byte, after stylua.
  - *call*: `catalogue.py` and `catalogue2.py` still describe the ten,
    because the writers space the odds from the full lists.
- **Their paint.** `upload.py` makes no slab, hammer-part or cube look for
  them. Their SurfaceAppearances are gone from `assets/slabs`,
  `assets/parts` and `assets/cubes`, and they are gone from `SlabAsset`,
  `CubeAsset` and `LookMaps`. The images already uploaded to Roblox stay
  there, unused.
  - *call*: the old Meshy hammer tables (`HammerMesh`, `SocketMesh`,
    `HammerAssets`, `LookTone`, `assets/hammers`) still list them. Those
    tables are written together with meshes already uploaded as one model,
    and nothing looks the ten up any more.
- **Checked** with the specs (a new one: a saved part of a removed
  material is not a part), stylua and a Rojo build. Not tested in
  Studio: no saved game holding one of the ten was loaded in a real
  server.

### Material effects on every material card

> "Add material effects like before, like transparency, animated materials, etc"

- **What was already there.** Nothing had switched the effects off. The
  Meshy roll-out changed only texture ids, so every material keeps the
  look from "Live materials: drifting colour, faint glow, drifting
  overlays, see-through" above. Of the 690 materials, 483 have at least
  one effect: 361 drift colour, 324 glow, 156 have a drifting overlay
  (mist, blobs or specks) and 150 are see-through. 631 also give off
  particles (Shared.MaterialFx). These show on the bench slab, the
  hammer, the rarity banner, the hammer page's slot pictures and the big
  previews on the Materials page and the picker. The ten removed
  materials and the earlier removal of the storm look explain why the
  count is lower than the 495 of 700 noted before.
- **What was missing.** The grid cards on the Materials page and in the
  material picker drew their cube without effects. Kit.slab's comment
  said why: "for the big previews, not a grid's many cards". That is
  where most materials are seen in menus, so the effects looked gone.
- **Change.** Both grids now ask for the effects too
  (`Kit.slab(card.slab, key, 1.7, true)` in Screens.MaterialsPage and
  Screens.Picker). *call*: this is safe with the grid's card pool. When
  a card scrolls to a new material, its old cube is cleared, and
  Client.LiveLook drops any effect whose part has been removed. Effects
  on cards that are scrolled out of view or on a hidden page pause.
  Each grid keeps a fixed set of cards: 20 on the Materials page (4
  columns, 5 rows) and 24 in the picker (6 columns, 4 rows). Their
  effects update 20 times a second.
- **Particles** still show only in the world (bench slab and hammer).
  Roblox does not draw ParticleEmitters inside a ViewportFrame, so menu
  cubes get colour, glow film, overlays and see-through, but no
  particles.
- **Preview.** A new 10-second clip of 15 materials on the current cube
  textures, made with the same offline compositor as before (frames and
  levels dumped from Shared.MaterialLive through Lune). It is an
  approximation: there is no Roblox lighting or bloom, and no particles.
- **Not tested in Studio:** how the grids perform with effects on every
  card, especially on phones.

### Hammer sounds by material, and calm background music

> "Find much more sounds for hammering into materials based on the material. Prioritize asmr sounding oned"

> "Find calming background music as well"

- **Before.** A blow into a block played the anvil clink on the nail head,
  then one of four sounds chosen by the block's impact kind (wood, stone,
  metal, crystal). Each had two to four takes.
- **Now.** Shared.MaterialSound gives every material a **voice** for the
  body of the hit. 24 voices with 4 to 6 takes each, 139 takes in all:

  | Voice | What it is | Materials |
  |---|---|---|
  | softWood | soft knocks on a temple block | 63 |
  | denseWood | a gavel's crisp knock on hard wood | 15 |
  | hollowWood | a small temple block's pinging note | 13 |
  | stone | rock knocked on rock | 57 |
  | slate | light, crisp rock taps | 71 |
  | earth | a deep thunk with crackling grit | 29 |
  | sand | loose sand taking a sharp hit | 5 |
  | ceramic | a spoon's bright clink on china | 27 |
  | metal | a claw hammer ringing off a sledge | 32 |
  | heavyMetal | a dull, heavy metal thunk | 23 |
  | brightMetal | a small brass lid's ringing shing | 43 |
  | bell | a tuning fork or triangle ringing out | 3 |
  | thinMetal | a tap on thin sheet metal | 6 |
  | glass | a close-up knock on glass | 17 |
  | crystal | a tonal glass tink | 167 |
  | ice | ice cubes and chunks taking a hit | 18 |
  | snow | a soft crunch into packed snow | 2 |
  | shell | an eggshell's crunchy crack | 16 |
  | bone | a domino's clack | 19 |
  | leather | a sticky slap on a leather cover | 12 |
  | fluff | a muffled thump into a cushion | 27 |
  | plant | a very crunchy celery slice | 12 |
  | goo | a wet, squishy smack | 8 |
  | resin | a hard plastic clack | 5 |

  117 materials also get a quieter **layer** on top: a short sizzle for
  fire and lava (34), an electric crackle for lightning and storms (18),
  a drip into a bowl for water, rain and tears (19), and a faint echoing
  chime for stars, wishes, halos and fairies (46). The anvil clink on the
  nail head stays as it was.
- **Choosing a voice.** The rules go by name first, using whole words
  where it matters: Icemoon Fir is not ice, Thornwood is not horn,
  Firefly is not fire, spinel is not spine, and hourglass is not glass.
  Then they go by family, then by Roblox material, and last by impact
  kind. Each material also gets its own small pitch offset, from 0.94 to
  1.06, worked out from its name. So two woods that share a voice still
  sound a little different.
- **ASMR first.** The takes were chosen for close, quiet, crisp
  recordings: temple blocks, a gavel, a spoon on a saucer, a knock on a
  studio window, tonal glass tinks, a celery slice, eggshell, dominoes, a
  leather book, a cushion, wet paper, drips into a ceramic bowl. *call*:
  long takes are cut short with a fade, the way the old cues were, so a
  blow never rings on.
- **Source.** *call*: every hit take is a free, public sound effect from
  Pro Sound Effects on the Creator Store, the same licensed library as
  the game's other hits. The generator checked each one's creator, its
  type (sound effect) and its length (4.5 s or less). The search went
  through about 18,000 Creator Store listings. The Creator Store titles
  sit next to the ids in MaterialSound for auditioning or swapping.
- **Code.** Client.Sounds registers the voices and layers as cues. A new
  `Sounds.hit(material, pitch, volume)` plays a material's voice and
  layer, and remembers the choice for each material. The bench's four
  block-hit calls in StationRenderer use it: a strike, a miss, a nail
  bending and a nail snapping. The old hitWood, hitMetal and hitCrystal
  cues are gone. hitStone stays because the boss's landings use it.
  Preloading fetches the game's own cues first, then the material takes.
- **Background music (new).** Shared.Playlist lists 14 calm tracks,
  about 36 minutes in all:
  - QTB RaDiO, *Tavern Tales (Cozy Fantasy Ambient)*: Elven Retreat,
    Rain on the Thatch, Wizard's Tome, Oracle's Brew.
  - JoJo Melodies, quiet medieval village albums: Twilight in the Quiet
    Vale, The Baker's Candle, Peaceful Kingdom, Leaves on the Old Bridge.
  - Cat arch music, *Warm Cave Hotel* (guitar, cello): Tranquil Fire
    Glow, Cave Ember Lullaby.
  - APM: Peaceful Meadow (ambient piano), Tender Reflection (acoustic
    guitar), Gentle Mist (pastoral), Magic Forest (new age).

  The new Client.Controllers.Music plays them shuffled, one after
  another, and never plays the same track twice in a row. Each track
  fades in and out over 3 s, with 4 s of quiet between tracks. The next
  track loads while one plays, and a track that won't load within 15 s
  is skipped. Everything plays through a "Music" SoundGroup at volume
  0.22.
  - *call*: the music comes only from APMOfficial and DistrokidOfficial
    uploads, the library Roblox licenses for every experience.
  - *call*: the M key turns the music off and on. There is no on-screen
    button yet, and no setting that is remembered between sessions.
- **Specs.** MaterialSound.spec checks that:
  - every material gets a voice with takes, and at most one known layer;
  - every voice and layer is used, and no take is shared between them;
  - layers are quieter than voices, and pitch offsets stay within ±6%;
  - 50 materials map to the voice and layer expected for them.

  Playlist.spec checks that:
  - each track is listed once and is at least a minute long;
  - the volume is low and the fades are shorter than every track;
  - a shuffle plays every track exactly once;
  - a new shuffle never starts with the track that just ended.
- **Not heard.** Creator Store audio can't be downloaded from here (asset
  delivery returns 403), so no take or track was auditioned. Every
  choice comes from titles, descriptions and tags. Volumes and fade
  lengths are educated guesses. Some takes may be too loud, too quiet or
  have a stray second hit. The titles next to the ids make any of them
  easy to find and swap.
- **Not tested in Studio:**
  - how the 158 extra preloads affect join time;
  - the music's loudness against the hits;
  - that every track is allowed to play in this experience.

### Fix: too bright at lower graphics settings

Request: "also, at lower graphic settings, everything looks too bright"
(with a screenshot: the courtyard's timber, walls and the bench all in
full sun, no shadows, the background sharp).

Why: at low graphics Roblox draws no shadows and leaves out post effects
(the screenshot has neither the roofs' shadows nor the depth of field).
The courtyard is lit by the place's own light (Config.COURTYARD_LIGHT
"future"): a strong sun (Lighting.Brightness 3) and an outdoor ambient,
with the roofs' shadows keeping most of it in shade. Without shadows every
surface gets the whole sun and the outdoor ambient, as if it stood in the
open.

What changed:

- Client.Controllers.LowGraphics reads the player's graphics slider
  (UserGameSettings.SavedQualityLevel, which a LocalScript may read) and,
  while it is set by hand to a low level, scales the sun and the outdoor
  ambient down; it puts them back when the slider goes up, as it watches
  the setting.
- How much is Shared.Logic.LowGraphics, by Config.LOW_GRAPHICS: fully at
  levels 1 to 3 (sun x0.55, outdoor ambient x0.7), less at 4 and 5, not at
  all from 6 up. *call*: Roblox doesn't document which levels lose
  shadows or post effects, so these levels and scales are estimates;
  Config.LOW_GRAPHICS says which way to tune them.
- *call*: Automatic is left alone. A LocalScript can't read the level
  Roblox picks then (RenderSettings.QualityLevel and
  UserGameSettings.GraphicsQualityLevel are closed to game scripts), so a
  weak device on Automatic still looks as before.
- *call*: only the light is scaled, not ExposureCompensation or a colour
  correction: post effects are what low graphics drops, and the sun and
  ambient light everything at every level.
- The courtyard's even light (baked mode, Client.Controllers.CourtyardMesh)
  sets its own sun and ambient while it is on; LowGraphics stays out of
  its way meanwhile (Lighting's BenchGain attribute) and applies again
  once it goes.
- tests/specs/LowGraphics.spec.luau: Automatic untouched, full dimming up
  to the low level, less on the way up, none from the high level, never
  brighter.

Not tested in Studio or in a live game: how dark levels 1 to 5 now look is
unseen.

Since retuned (levels 1 to 6, stronger scales, the lamps dimmed too): see
"Sidebar fixes, quieter menus, low graphics again, hammer parts preloaded".

### Fix: the strike played a default sound before the material's

Request: "for the hammering in sound, it seems like the hammer makes the
default sound first and then the sound when hammering into the material,
with a lag. make it such that hammering in only plays the sound of
hammering into the material".

Why: a strike played the same sounds for every material on top of the
material's own hit (Shared.MaterialSound): a whoosh the moment you struck,
then, as the hammer landed about 0.07 s later, an anvil's clink on the
nail head, and a wooden thud under hard blows. Those few takes were the
first fetched and are short, sharp recordings, so they were always heard
first; the material's hit came after them, and could come later still
when its take was still loading.

What changed:

- Client.Controllers.StationRenderer: a blow landing plays only
  Sounds.hit, the material's voice and its layer (fire, sparks, water,
  stars). The whoosh, the clink and the thud are gone from strikes. A
  strike that snaps the nail plays the material's hit in place of the
  clink, and the snap after it.
- *call*: the chime on a Perfect strike and the snap of a breaking nail
  are kept: they mark what the strike did, not the blow. The block
  cracking in two and the next block landing keep their thud too.
- Client.Sounds: a take that hasn't loaded yet would start late, after the
  blow it's for, so a play picks another of the cue's takes that has
  loaded, if one has. Sounds.warm fetches a material's hit takes ahead of
  the rest; Controllers.TexturePreload asks for the slab on the bench and
  the queue behind it, as it does for their paint.
- Not checked: whether a take has silence at its start, which would also
  make it late (the asset downloads are refused here). If one material
  still sounds late, its take can be swapped in Shared.MaterialSound.

### Hammer parts in different shapes by material

Request: "make different materials have different hammer part models,
modify to make more from the base hammer".

Every hammer is the basic hammer (Config.BASIC_HAMMER), its head in the
head material, its shaft in the handle material, and its cup, collar and
grip in the socket material. Each of those parts now comes in a few
shapes, all made from the basic part (tools/slabs/basichammer.py), and the
material in the slot picks which one shows.

- Heads (the striking face and the middle block kept; the ends reshaped):
  basic, Round (round ends), Peen (a domed back), Cross (a wedge back),
  Taper (ends narrowing to the faces, an octagon section), Stepped (a
  smaller face standing out of each end).
- Handles: basic, Hex (six flat sides), Taper (thicker toward the grip,
  like a bat), Grooved (rings cut every 0.36 studs), Waist (slimmer in the
  middle).
- Sockets (the cup, the collar and the grip's end change together): basic,
  Bell (a flared cup and knob), Ring (a ringed cup and a flat cap), Crown
  (an eight-sided cup and pommel, faceted), Spike (a pointed cup and a
  point on the grip).
- Shared.Logic.HammerForms picks a material's shapes: from its family's
  list (*call*: wood leans to round and stepped heads and tapered handles,
  stone to stepped heads and hex handles, metal to peens, cross-peens and
  spikes, gems to tapered heads and crowns, elemental to cross and tapered
  heads, organic to round heads and bells, cosmic to tapered heads and
  crowns), by a stable hash of its id, so one family has a shared feel and
  neighbours in it still differ. Over the 690 materials every shape is
  used (the basic head by 132, Round by 94; Taper handles by 61, Waist by
  215), in 92 combinations.
- Every shape keeps the striking face, the head's middle, the cup's foot
  and the handle where the basic hammer has them, so the hammer is posed,
  aimed and swung as before. Every shape's UVs lie inside its basic part's
  on the slab's top and on the hammer's own layout, so any material's
  look fits any shape without new textures.
- A material's own hammer maps (meshy_looks.py, tools/slabs/wornhammer.py)
  are now worn at the edges of its own shapes (wornhammer.surface(forms),
  from the game's own choice: tools/slabs/forms_dump.luau).
- The 42 new meshes (21 shapes, plus each on the worn layout) go up with
  the block (tools/slabs/block.py), named after the part and the shape
  (HammerHeadPeen, WornHeadPeen). Client.HammerModel draws each slot's
  shape, and the basic part where that mesh isn't loaded. The basic meshes
  are exported unchanged.
- tests/specs/HammerForms.spec.luau: every family's lists hold real
  shapes, every material gets one from its list, the choice is stable,
  every shape is used, and no family piles onto one shape.
- *call*: the eight materials whose hammer maps came from the older
  painter (paint_slabs.py --hammer: angelhair, dreamstone, memorycoral,
  nectarwood, orichalcum, prophetstone, skyriver, sphinxstone) keep those
  maps, worn at the basic shapes' edges; the wear is a faint 0.055-stud
  band, so it was left. paint_slabs.py now wears by the material's shapes
  too, if it is run again.

Not tested in Studio: the shapes have only been seen in offline renders.

### Off-colour materials recoloured

Request: "also, some materials are off color, like sandstone. try to
recolor those".

Most Meshy slabs came out near their material's colour (Config.MATERIALS),
a little darker and less colourful. Some did not: sandstone grey, obsidian
light grey, gold and dune stone orange, cursed stone bright orange,
firmament shard brown. tools/slabs/offcolour.py --measure lists every
material's distance from its colour in Lab; the off ones were picked by eye
from contact sheets of the furthest.

- 64 materials moved (tools/slabs/offcolour.json lists each, with the
  colour it moved from and to).
- Each is moved from its top's median colour onto its material's colour,
  sitting as the slabs that came out right sit from theirs: a little
  darker (Lab L -7, not below 22) and 0.9 as colourful (*call*: so a
  recoloured slab doesn't stand out among the rest). The floor was first
  15; abyssal core and cursed stone then measured near black on the
  bench (Tone.spec's 0.05 floor), so it went up to 22 (*call*), which
  puts the dark ones that reach it (abyssal core, cursed stone, obsidian)
  just above black hole and void wood (0.07 to 0.09 against 0.056 and
  0.060); firmament shard reaches it too. Those four
  were refitted and moved again (offcolour.py --again re-targets a
  stored move when its end changes). The texture's own
  light and dark are kept (tools/maps/recolour.move: lightness about the
  new colour with its contrast kept, the hue turned, a grey paint's shifts
  moved onto the colour).
- The same move goes on every colour map from that top (slab, top, cube,
  hammer), so they stay one paint. Normal, roughness and metalness maps
  are unchanged.
- The slab refit for the edge fix (below) paints the Meshy maps afresh;
  offcolour.py --again makes each stored move on them again before the
  slab, cube and hammer maps are made from them.

### Slab edge wear realigned to the edges

Request: "some of the edge weathering on slabs seem to be off, can you
realign them to the edges?".

Why: each Meshy slab has its edge wear painted in a band along its top's
edges (its rim and slope), 0.03 to 0.66 studs wide. The fit laid that band
at its own width from the block's edge, so a wide band drew a worn frame
inset up to 0.4 studs from the block's edge, with plain paint outside it.

What changed (tools/slabs/meshy_fit.py --shape):

- Each side's band is squeezed onto the outer 0.1 studs of the block's top
  (TIGHT), so the wear sits on the edge and runs over the chamfer; the
  paint just inside is stretched back to its own scale over the next half
  stud (TIGHT_ZONE), so nothing jumps.
- Only the slab's maps: the clean top (for the cube and the hammer) is
  still cut from inside the bands, as before.
- 692 Meshy slabs refitted (the six thin ones are still left out, see
  "Six thin slabs" above), then recoloured again. The 676 game materials
  whose slab and hammer maps come from them were painted again, all 690
  cubes were painted again, and everything was toned and uploaded.

### Sidebar fixes, quieter menus, low graphics again, hammer parts preloaded

Requests:

- "remove the text while in work, and make the yellow highlight's right
  edge a flat edge instead" (with a screenshot of the narrow sidebar with
  the tabs' words beside it)
- "also, the sidebar when first opening compresses the icons"
- "starting at this graphic quality, it seems like everything becomes too
  bright" (graphics slider at 6) and "level 3 looks like this, too bright
  too" (a screenshot of the bench washed in warm light)
- "also, remove the sounds when interacting with buttons/switching between
  menus"
- "could you preload hammer parts of materials so that the hammer dosent
  need to be textureless for awhile after switching parts?"

**Words in Work.** On the bench the sidebar is narrow and shows icons only;
a word shows on a small tag only under the mouse. The tag's word faded, but
its outline (a UIStroke) didn't: Roblox draws a text stroke even when the
text itself is fully transparent, so every tab's word showed as dark
outlined letters. The outline now fades with the tag, and starts hidden.

**Flat ribbon.** The gold ribbon on the open tab (RefRibbon,
tools/ui_art/refart.py) is painted with a flat right end, its corners just
eased, and uploaded again (rbxassetid://105033201241397; Roblox was still
reviewing it when this was written, so it may show blank for a while).
*call*: it now runs 12 reference pixels past the banner's right edge (the
point ran 28), a little more than it starts left of it (8), so it still
reads as a tag sticking out.

**Icons on opening.** As a menu opened, its tab's icon jumped to 122% and
sprang back with an overshoot, so it visibly shrank as the sidebar
widened. *call*: that spring is gone; the icon keeps its size and only
the ribbon slides. Nothing else in the sidebar's code changes an icon's
size on opening (its size is set from the screen, not from the banner's
width), so this is my best reading of "compresses"; if the icons still
squash, a short clip would show which part does it.

**Icons on opening, the real cause.** Request, with a screenshot of the
narrow sidebar just after joining: "it still looks squashed, and only
disappears after clickin on a menu item". The spring was not it. On join
the sidebar is sized to the screen (`placeNav`), then the bench's tab
slides its banner, rows and ribbon into place over a moment. The screen's
size often settles inside that moment (the window and top bar finish
laying out), and `placeNav` sizes everything again, but the slide's
tweens were still running: a running tween writes its goal every frame,
so it pulled the banner, rows and ribbon back to the size it set out for.
The icons are not tweened, so they kept the new size and stood crowded
in a banner and ribbon too small for them, until a click slid everything
again at the right size. Now each sidebar part remembers the ease moving
it, and any newer setting, eased or at once, stops that ease first
(`set` in `Client/Controllers/Menu.luau`). Every part is always set with
the same properties, so nothing is left half-moved. The removed spring
and whoosh stay removed. Not tested in Studio; the Lune suite has no
TweenService to check it against.

**Low graphics, again.** At the levels the player tried (6 and 3) the
scene was still too bright. Developers report that below a graphics level
Roblox stops drawing Future lighting and lights lamps the coarse way,
which reaches further and much brighter; the screenshot at 3 is washed
warm, like the courtyard's eight lanterns, forge and the bench's key light
lighting everything. So:

- Config.LOW_GRAPHICS: full dimming at levels 1 to 6, none from 7 (the
  player saw 6 too bright and 7 fine). The sun x0.45 (was 0.55), the
  outdoor ambient x0.6 (was 0.7), and new, the courtyard's lamps x0.4.
  *call*: the scales are estimates made outside Studio.
- Client.Controllers.LowGraphics sets Lighting's LampScale attribute;
  Client.Controllers.CourtyardMesh keeps each lantern's, the forge's and
  the key light's own brightness and multiplies by it, following the
  slider as it moves (the forge's flicker included). The lamps dim in the
  baked courtyard too.
- tests/specs/LowGraphics.spec.luau checks the lamps' scale and that the
  game dims at 1 to 6 and not at 7 to 10.
- Not dimmed: the bench's fill and rim lights and the stand-in courtyard's
  lamps, which only show when the courtyard model fails to load.

**Quiet buttons and menus.** No sound now from: any button press
(UI.button, Forge's buttons), the soft tick as the mouse comes over a
button or card (Client.Motion), a sidebar tab (its knock and page note,
Sounds.tab, removed), opening the menu from the bench (the whoosh),
switching the Market's views, choosing in the parts chooser, the Hammer
tab's slots and Auto Add, a refused press, AUTO, the home button, the
wallet button, picking a material card, the new-card flip and the
hammer's landing as the Hammer tab opens. *call*: the sounds of what a
press does, not of the press, stay: the anvil as a hammer is combined,
coins as a potion is bought, the clink as one is drunk, the Market's
restock bell and sold-out stamp, and the Daily Wheel (its spin, pegs and
prizes). The strike, finds and the music are untouched.

**Hammer parts preloaded.** A part's look only comes in once something
wearing it is drawn, so a part just put on showed bare until then.
Client.Controllers.TexturePreload now also keeps worn, on its invisible
specks by the camera: the looks your 16 rarest parts wear on the hammer
(its look of the hammer's own, or its slab look where it has none), and
fetches the images of the next 64. A part the Hammer tab asks for (looked
at in the chooser, put in a slot, or by Auto Add) is worn at once, both
looks, and kept worn for two minutes. *call*: 16 and 64 cap the memory
the specks hold; rarest first since those are what you'd put on.

Not tested in Studio or in a live game: none of the above has been seen
running. The ribbon's new picture shows only once Roblox's review passes.

### Pity: a material rarer than the socket after a dry spell

Request: "add a pity system, such that after a few materials, the player
is guaranteed to get a material that is rarer than the one in their socket
if they havent already. Make the pity easy to hit with a low rarity
material, and harder as the player gets rarer and rarer materials. Balance
it in a way that dosent cause progression to change that much"

**How it works** (Logic/Pity, Config.PITY). Pity counts nails in a row
with nothing rarer than the hammer's socket. When the count reaches the
socket's limit, that nail is owed: it is rarer than the socket. The limit
is `stretch` times the number of nails the hammer's own luck needs on
average to find something rarer than the socket (the next material up's
chance divided by the hammer's luck), rounded up. The stretch is 1.5 for
sockets of 1 in 10 or commoner. It rises evenly, decade by decade, to 4 at
1 in 100M. So a low-rarity socket is owed one after a few nails, and a
rare one only after a long dry spell:

| socket (full luck) | hammer luck | average wait | stretch | limit |
|---|---|---|---|---|
| Birch, 1 in 9 (the starter) | 1.1 | 9 | 1.5 | 14 |
| 1 in 100 | 3.4 | 31 | 1.86 | 59 |
| 1 in 1,000 | 13 | 78 | 2.21 | 173 |
| 1 in 10,000 | 61 | 170 | 2.57 | 438 |
| 1 in 100,000 | 305 | 338 | 2.93 | 990 |
| 1 in 1M | 1,603 | 630 | 3.29 | 2,071 |
| 1 in 10M | 8,745 | 1,155 | 3.64 | 4,208 |

A dry spell that long happens about e^-stretch of the time: 22% of the
time at the start, 2% at the top. Pity catches bad luck. It isn't a second
source of finds.

**The owed nail.** It's rolled from its usual draw, so it comes out like a
natural find rarer than the socket, but only between the next material up
and 3 times as rare as that (`reach`). The exception is when the draw at
the bench's own luck lands further out; then that draw is kept. *call*:
without the cap, 1 owed nail in 10 would land 10 times past the next
material, and 1 in 100 a hundred times past it. Those would be the
jackpots that speed up the whole climb, and the steep difficulty past the
hammer's rarity makes them close to unbreakable.

**The count.**
- A nail rarer than the socket starts the count again, whether it's
  broken or snapped. Any other nail adds one.
- *call*: pity guarantees that a rarer nail comes up, not the skill to
  break it. With snapped rarer nails counted as dry, the simulation's
  players got about one more try for every rare nail they snapped. They
  snap almost as many rarer-than-socket nails (34 each) as they break (39
  each), so the climb sped up about twofold.
- The materials are rolled 5 ahead, so each queued nail is rolled with the
  count it will come after. Changing the socket rolls the queue again from
  the same draws (Run.equip).
- Potions don't change the limit, which comes from the hammer's own luck;
  they only make a dry spell less likely. *call*.
- A Fortune's nails come out as they were rolled.
- *call*: a lost nail bought back with Robux (Run.retry) isn't counted
  ahead, so after one the owed nail can come a nail late.
- The count is kept in the profile between sessions (profile.pity, capped
  at 1M, 0 for old profiles; no version bump, like `fortune`). Run.new
  takes it.

**On the HUD.** Nothing. A "PITY 7/14" countdown over the luck pill came
first and was then taken off on request (see the next section), so pity
works unseen. The owed nail is a normal find with its usual rarity
banner.

**Balance.** I compared runs with pity off and on in the progression
simulator: the same players, potions bought, the daily wheel, best build
kept. The figures are medians of the rarest find so far.

| daily, 2 h a day, 40 players | 1 h | day 1 | day 3 | day 5 | day 7 |
|---|---|---|---|---|---|
| pity off | 1 in 604 | 1 in 2.0K | 1 in 24K | 1 in 90K | 1 in 190K |
| pity on | 1 in 809 | 1 in 2.8K | 1 in 26K | 1 in 103K | 1 in 235K |
| pity on, first draft | 1 in 1.2K | 1 in 4.8K | 1 in 43K | 1 in 134K | 1 in 300K |

| nonstop, 20 players | 1 h | 12 h | day 1 | day 3 | day 7 |
|---|---|---|---|---|---|
| pity off | 1 in 462 | 1 in 169K | 1 in 525K | 1 in 13.4M | 1 in 99M |
| pity on | 1 in 869 | 1 in 180K | 1 in 820K | 1 in 12.9M | 1 in 99M |

- Pity owes 6 nails per daily player over the 14 hours, and supplies 14%
  of their finds rarer than the socket. For a nonstop player over the
  week, it's 9 nails and 10%.
- From day 2 on, the difference is about as big as the difference between
  two random seeds with pity off. One seed's day 7 was 1 in 197K, the
  other's 1 in 190K, and hammer luck was 390 against 335.
- The first hour is a little quicker because pity is generous there, as
  asked.
- The first draft gave snapped rarer nails a second chance and let the
  owed nail land anywhere past the socket. It made the rarest find 1.5 to
  2.4 times as rare at every point, and pity supplied 45% of the rarer
  finds.

Specs: tests/specs/Pity.spec.luau covers the limit and its growth, potions
leaving it alone, the owed nail landing past the socket but not far past
it, no dry spell running past the limit over 3,600 nails, pity changing
only the nails it owes, and the count over finds, sessions and lost
nails.

**Not tested in Studio:** saving the count over a rejoin.

### Corner props and page titles gone; no pity countdown

Requests:
- "could you remove these?" With it came eight crops:
  - the glowing anvil at the bottom left of the Materials and Hammer pages
    (two crops)
  - the crate of glowing stones and the anvil on a stump at the Potions
    page's bottom corners
  - the hammer on a glowing anvil beside the Robux Shop
  - the "Materials" title with its anvil and swoosh
  - the "Potions" title with its flask and swoosh
  - two orange swooshes on their own
- "also, remove the pity countdown"
- then, asked whether the title words should go too: "Remove the words"

**Corner props.** Every corner prop is gone from every page: the crate,
the anvils, the anvil on a stump and the hammer on an anvil. The Market's
potion shop and the Daily Wheel had a stump anvil too, which goes with
them. The prop layer in Controllers/Menu and the code that sized and faded
it went as well.

**Titles.**
- The Materials, Potions and Daily Wheel titles are gone entirely: the
  anvil, the flask, the orange swooshes and then the words. Kit.title and
  its lettering style went with them, since no page uses them now.
- *call*: the pages stay where they were. Where the titles stood, the top
  of each page is now empty.
- The images stay uploaded and listed in TextureIds and the texture
  manifest, unused, in case they're wanted back.

**Pity countdown.** The "PITY 7/14" line over the luck pill is gone, and
so is Run.pityProgress, which only it used. Pity itself works as before.

**Not checked in Studio:** how the three pages look with the space where
their titles were.

### Old wheel back, stock clock, hammer dot, queue preload, button fixes

Requests, verbatim:

- "use the old modelled wheel for the wheel"
- "the chalkboard can be removed, just put a timer next to Robux Shop with a featherbox behind it"
- "remove this" (the Retry Credits / "Lost a rare nail? Buy it back" row at the foot of the Robux Shop)
- "also, add a notification dot next to hammer if auto add can add a new material"
- "the title that appears next to hover should also be a featherbox instead of a box with borders"
- "can hammer models/textures also be preloaded when the player preloads the 5 materials ahead?"
- "the spin icon is slanted"
- "the robux buttons seem to have a border that dosent match"
- "same with the other buttons, it seems like the featherboxing behind them is squarish and too big"
- "remove the 2 diamonds"

What changed:

- **Daily Wheel.** The modelled wheel from 87dfd48 is back: tools/wheel
  (wheel.py, wheel_atlas.py, the atlas and uploaded.json) and
  Shared.WheelAsset are restored as they were, so the game loads asset
  88884408636184 again, with its stand, red flapper and bulbs. The later
  model's face (front-to-back symmetric) is the likely reason the flat
  fallback showed in the screenshot. The flat diamond pointer hides while
  the model shows, and the model's own flapper kicks at each peg. *Call:* the
  old model's ring is wider than its face, so the page sizes the wheel so
  that the **ring** fills the reference's ring (317 px), not the face.
- **Market.** The chalkboard is gone. A "New stock in 12:34" clock sits next
  to the Robux Shop button on a featherbox (Forge.shade), and bounces when
  the bell rings at a restock. *Call:* it shows only in the Potions view, the
  one it times.
- **Robux Shop.** The Retry Credits row and its "Lost a rare nail?" line are
  removed (the retry purchase itself is untouched on the server).
- **Hammer tab dot.** A red "!" (the same badge as Materials and the Wheel)
  shows on the Hammer tab when Auto Add would put a part into the hammer
  that isn't in it now: a slot it would fill, or fill with a better part
  (Build.canImprove, with a spec). A slot it would only empty doesn't count;
  the dot clears while the Hammer tab is open.
- **Sidebar hover label.** The tab name that slides out on hover sits on a
  featherbox (the HUD's shade) instead of a bordered box.
- **Queue preload.** Each material on the bench and in the 5-ahead queue now
  also wears the look its hammer parts take, on the very meshes its parts
  take (its HammerForms shape of the head, cup, shaft, collar and grip, the
  worn layout where it has a look of the hammer's own), and its part images
  and cube are fetched. A part it drops goes on painted and in shape.
- **Spin icon.** The wheel on the Spin button turns while a spin is ready;
  it used to stop at whatever angle it had reached. It now stands upright
  whenever no spin is ready.
- **Robux buttons.** The green buttons lost the green glow ring round them:
  the painted plate has its own dark rim, and the ring sat outside it.
- **Button shadows.** Every painted button's drop shadow now follows the
  button's round ends (its fade's corners are the button's corners grown by
  the spread) and reaches 6 px instead of 9, 3 px down instead of 4.
  *Call:* drawn darker (0.85) to make up for the longer fade.
- **"View in … slot".** The two teal diamonds at its ends are removed.

Not tested in Studio: the wheel's size and flapper kick, the clock's place
next to the Robux Shop button, the dot, the hover label, the new shadow
shape and the queue preload were checked by reading the code, the Lune
specs and the Rojo build only.

### Coin icon, round part shades, no blueprint

Requests: "use this as the coin icon" (with a picture of a gold coin),
"add round featherboxing behind each of the parts" and "remove the
blueprint marking".

- **Coin.** The coin is now the user's picture, everywhere a coin shows:
  the coin counter (RefIconCoin) and the icon atlas's coin cell (the
  "coin" icon on prices, earnings and the market). The picture came on a
  painted grey checkerboard, so tools/icons/coin_cut.py keys the board out
  by colour, takes the grey back out of the coin's soft rim and keeps only
  the coin's blob. It writes the atlas cell, the counter picture and
  refart's cut (tools/icons/coin_source.png is the picture as sent);
  crop_refs.py no longer cuts a coin over it. *Call:* the outline is
  smoothed while scaling (the picture is 93 px across, the cell 120), and
  the counter's picture is now 128 x 128 instead of 58 x 52. Both images
  are uploaded (IconAtlas 89499132016472, RefIconCoin 105583792330104) and
  were in Roblox's moderation review when this was written.
- **Part shades.** Each of the Hammer page's three slots (Head, Handle,
  Socket) has a round soft dark patch behind its part: the menus'
  featherbox (Forge.shade) drawn on a square, so its fade's corners meet
  in a circle. *Call:* 190 reference px plus 22% each side (about 274 px
  across, just under the slots' 270 px spacing), centred on the part's
  picture, 0.55 dark at its middle; it shows behind an empty slot's "+"
  too, and lifts with the slot on hover.
- **Blueprint.** The teal blueprint lines behind the big hammer are gone
  (its picture stays uploaded, unused).

Not tested in Studio: the shades' darkness and the coin at its small sizes
were checked on mock-ups over the user's screenshot and on check sheets,
plus the Lune specs and the Rojo build.

### New coin sprite

Request: "use this coin sprite" (with a plain gold coin: flat face, thick
rim, on a transparent background).

- The coin counter (RefIconCoin) and the icon atlas's coin cell now use
  this sprite instead of the earlier picture. tools/icons/coin_source.png
  is the sprite as sent; tools/icons/coin_cut.py now takes the coin from
  the sprite's own transparency (no keying) and scales it into the 128 px
  cell with the same smoothed outline. *Call:* the sprite is cropped a
  pixel tight at its bottom and right, so the cut rounds those sides back
  off with the circle its outline fits. Uploaded: IconAtlas
  115554774121891, RefIconCoin 101469253309390 (in Roblox's moderation
  review when this was written).

Not tested in Studio: checked on a check sheet at 2x, 1x and on white,
plus the Lune specs and the Rojo build.

### The market stall, the packs and the passes modelled

Requests, verbatim:

- "model the bunting and the shelf yourself, with appropriate textures. the chalkboard can be removed, just put a timer next to Robux Shop with a featherbox behind it" (the timer is in the section above)
- "do the same with the packs and gamepasses, modelling them with appropriate textures and edge weathering"

All eight are modelled and painted here, without Meshy (tools/stall):
stallgeo.py builds each from charts (boxes, lathes, grids, tubes, prisms),
stallbake.py bakes each chart's texture per texel (wood grain from where the
texel sits in its board, the board's own edges worn pale, hollows shaded,
grime in creases; no streaks), stalllook.py holds the looks (wood, painted
wood, cloth, gold, brass, iron, glass, brew, sand, gem, straw, cork) and
models.py builds the things, writes stall.fbx and three atlases, and fits
each thing's camera to its picture's box on the page.

- **Awning** (the bunting): twelve teal and cream stripes, each puffed and
  sloping toward you, ending in a scalloped flap with a gold piping along
  it.
- **Shelf**: a long two-board plank on two brass brackets. *Call:* its view
  puts the plank's top where the picture's is (3% down its box), so the
  bottles' feet still stand on it.
- **Starter Pack**: an open plank crate with dark corner posts, iron
  corner plates and rivets, straw and a heap of gold coins inside, a pine
  plaque with crossed hammers, coin stacks and a leaning coin in front.
- **Forger's Bundle**: a chest with gold corners, iron straps, a gold lock
  with a keyhole and its curved lid open back (108 degrees), heaped with
  coins, a teal cloth with a gold anvil hanging over its front.
- **VIP**: a gold crown, eight points of different heights with pyramid
  tips, teal gems on the bigger points, a rolled rim.
- **2x Money**: an hourglass with dark wooden ends, three turned posts with
  brass rings, glass and teal sand (a pile, a cone and a falling thread).
- **Long Brews**: a round flask of orange brew with a yellow lightning bolt
  on it and a cork. *Call:* its glass is tinted like the brew below the
  brew's level and more see-through (0.72) than the hourglass's (0.55), so
  the brew keeps its colour through it.
- **Big Market**: a small stall: a plank counter with a crossed-hammers
  plaque, a red and cream awning on posts, a brass lantern on an iron arm,
  three little bottles and a box of greens.

*Calls:* the potions standing in the packs are the game's own bottles
(Shared.ShopAsset kinds, the same as the market's), and only kinds the
pack holds (crate: Luck, Power, Haste; chest: Luck, Twin, Reach). In the
offline render they look paler than the reference's bottles; they were
kept as they are so they match the market's. Atlases: the stall's 98
texels a stud, the packs' 69, the passes' 87; ten meshes, 55,394
triangles, the largest (the awning) 17,424.

In the game: tools/stall/upload.py uploaded the three atlases (stall
90241678257658, packs 124120408505932, passes 82021570525640, in Roblox's
moderation review when uploaded) and the model (139870129072938; the
first try came back "Unknown Error" from Roblox, the second went through)
and wrote Shared.StallAsset. Server.Systems.StallMeshes loads the model
into ReplicatedStorage.StallMeshes (the same way ShopMeshes does), each
part wearing its own atlas, the glass see-through. Client.StallModels
shows each thing in a ViewportFrame over its picture, from its stored
camera, in the shop's light, and hides the picture once it is in; the
pictures stay if the model never comes. *Call:* a pack waits for the
shop's bottles too, and keeps its picture if they never come (an empty
crate would say less than the drawing). The older crate and chest
(ShopModels.pack, plaza atlas) are no longer shown; their meshes stay in
the shop's model. Shared.StallAsset has a spec (names, bounds, atlases,
every view framed to its picture's box, the packs' potions).

Not tested in Studio: the models were checked in offline renders next to
the pictures they replace (same cameras, same light, no Roblox shading),
plus the Lune specs and the Rojo build; how they sit on the live pages has
not been seen.

### Hammer heads without repeats

Request, verbatim: "textures look looped on the hammer, on the head. can you
specifically edit hammer head textures such that repeating grid patterns
dont look looped?"

The head used to show the material's top as several whole copies across
each face (up to four along a side, as many as covered the face best), so
a grid pattern (bricks, gears, circuits, honeycomb) visibly started over
on one face. tools/slabs/meshy_looks.py now lays **one** copy over each
flat face of the head, never a second.

- *Call:* every face takes the copy at one scale, the least that covers
  the biggest face (plus 2% so rounding never leaves a face a texel short),
  so the pattern is the same size all round the head.
- *Call:* each face is its own window on that copy, so neighbouring faces
  don't show the same part of it: the shown face (and the back, which
  shares it) its middle, the top face its upper part, the bottom its lower
  part, the two ends its left and right.
- Past a face's edge the copy runs on mirrored (as before), so the rounded
  edges show no seam. The shaft, cup, collar and grip are unchanged (the
  request was the head), and so is the edge weathering.

All 676 materials' hammer part maps were repainted and uploaded (2,039
images; tools/slabs/uploaded.json, assets/parts and Shared.LookMaps
updated); the slabs and cubes were unchanged and not uploaded again. The
new images were in Roblox's moderation review when uploaded.

Not tested in Studio: checked on the painted maps only, plus the Lune
specs and the Rojo build; the heads have not been seen on the bench.

### Market stall centred, bottles on the shelf, the 3D wheel, combo flame, search text

Requests, verbatim:

- "it isnt centered, and the potions float instead of resting on the shelf, and they dont have any shadows"
- "use the 3d model for the wheel. also, the blessing potion roll should show its model, not the cut sprite"
- "remove the flame streak below combo"
- "the font here is too small" (the "Search materials..." box)

What changed:

- **Market stall centred.** The awning's box was cut from the reference
  at 286–1534 (its middle at 910) and the shelf's at 303–1603 (953), while
  the four offers stood about 960. All of them now centre on the middle of
  the stage right of the sidebar, (226 + 1672) / 2 = 949 in the
  reference's pixels: the awning 174 px past the outer bottles on each
  side, the shelf 200. The awning, shelf and shop backdrop keep their
  widths (so the models' views still fit their boxes). *Call:* the offers
  moved 11 px left with them, so the whole stall is centred, not only the
  awning over the bottles.
- **Bottles stand on the shelf.** Seen through its camera, the shelf
  model's top runs from 489.5 (its back edge) to 520.6 (its front edge) in
  the reference's pixels; the bottles' feet stood at 492, on the back
  edge, so they looked to hover behind the plank. *Call:* a foot now
  stands 60% of the way forward, at 508 (the bottles, their glow and the
  sold-out stamp moved 16 px down).
- **Bottle shadows.** The bottles and the shelf are separate 3D views, so
  neither casts a shadow on the other. Each bottle now has a soft dark
  shadow on the plank under its foot, made the way the Hammer page's floor
  shadow is (Kit.glow in near-black): *call:* a broad soft one 164 px wide
  and a darker 104 px one right under the foot.
- **The 3D wheel.** The wheel's model was loading, but the page never
  showed it. The server fills ReplicatedStorage.WheelMeshes and then
  parents it, but the folder reaches the client a moment before its parts
  do (the shop's and the hammers' watchers already wait for this). The
  wheel page looked for the parts once, the moment the folder appeared,
  found none, gave up and kept the flat wheel. It now waits until every
  part is in. Last time the flat wheel was put down to the later model's
  shape; that guess was wrong, and this is why the old model never showed
  either.
- **Blessing prize.** A Blessing won on the wheel now shows its own 3D
  bottle in the prize reveal, like every other prize, instead of the
  winged bottle cut from the reference (RefPrizeWings, no longer used).
- **Combo.** The flame streak under the combo count is gone (the
  RefComboFlame texture is no longer used); the count keeps its dark
  smudge.
- **Search box.** "Search materials..." and what you type are drawn at
  26 reference px (Forge.textSize), not TextScaled, which drew the
  placeholder small.

Seen in Studio by the user afterwards: "Wheel shows now". Not yet seen in
Studio: how the bottles and their shadows sit on the shelf, the combo
without its flame and the search box's text.

### No plus between the slots; a loading screen at join

Request: "remove the + inbetween the parts. also make a loading screen when the player joins to load in the required elements and the menu elements"

- **Hammer page.** The two gold + marks between Head, Handle and Socket are gone. The big + inside an empty slot stays: it is the slot's own button, not the mark between slots (*call*).
- **Loading screen** (`src/first/LoadingScreen.client.luau`, mapped into ReplicatedFirst). It runs before anything else arrives and replaces Roblox's default screen. It uses only built-in fonts (Fredoka One, Nunito) and plain frames, so it has nothing of its own to load (*call*). It shows a dark warm backdrop with a soft gold glow, a line saying what is loading, a gold bar and a percentage. When loading ends it fades out over 0.6 s.
- **What it waits for** (`Client.Controllers.Loader`, `Shared.Logic.Loading` with a spec). Three parts load side by side, and the bar is their weighted sum (*call*: courtyard 35%, bench 25%, menus 40%):
  - **Loading the courtyard.** The server's model folders: the courtyard, the slab meshes, the shop bottles and packs, the market stall, the wheel, and (with the basic hammer off) the hammer and socket meshes. A folder reaches the client before its pieces do (the wheel bug), so each server loader now writes its piece count into an `Expected` attribute before sending it. The client waits for that many, or for the load's error attribute, then fetches the folder's meshes and textures.
  - **Loading your bench.** Your save and bench, then the block's paint and the held hammer's three looks (`TexturePreload.benchReady`).
  - **Loading the menus.** Every screen's images (all pages are built at start), the UI sprites, and the cubes of your 24 rarest parts (*call*). They are fetched six at a time, so the bar moves in steps.
- **Never stuck** (*calls*): the bar only moves forward and runs at most 1.6 bar-widths a second. The screen goes after 45 s whatever is still out. A Skip button shows after 15 s. If the main client fails, the screen goes after 60 s anyway.

Not tested in Studio: the loading screen's look, how long it takes on a real join, and that the Expected counts match what reaches the client. Not checked either: the Hammer page without the plus marks.

### Lag after join, a first-join tutorial, a wooden loading screen

Requests: "There is a lag spike when the player first joins even after loading. Also, make a tutorial that teaches the player when they first join", then (with a picture of a wooden loading screen) "Make the loading like this, with your own wood textures", then "Use textures from the game for the wood".

- **The lag spike** (`Client.Controllers.Loader`, `Shared.Logic.Loading`, `Client.Controllers.CourtyardMesh`). No Studio, so the cause is reasoned from the code, not measured. The loading screen went as soon as its own downloads were in. But the courtyard controller builds the courtyard on its own: it fetches it again, clones the big model into the world and hangs 29 lamps on it (with shadows in Future lighting). That could happen after the screen had gone, and then the first frames drew every new texture, shader and shadow map. Now:
  - A fourth part of the bar, **Getting ready** (*call*: courtyard 30%, bench 20%, menus 35%, settle 15%), starts once everything else is in and the courtyard is built (`CourtyardMesh.settled()`). It waits for 30 frames in a row with no hitch (a frame more than 2.5 times the recent middle frame, and over 0.05 s), so the first-draw hitches happen behind the screen. It gives up after 8 s (*calls*).
  - For 60 s after the screen goes, a frame that hitches is logged to the output (`[Loader] a 0.21 s frame 3.4 s after the loading screen went`), at most 8 times. If a spike is still there, this says when it happens. The courtyard's placing is also labelled `CourtyardMesh.place` in the MicroProfiler.
  - This assumes the world renders behind the loading screen while it shows (it covers the screen but doesn't stop the 3D view). Specs: the middle frame, what counts as a hitch on quick and slow machines, the settle share.
- **The tutorial** (`Shared.Logic.Tutorial` with a spec, `Client.Controllers.Tutorial`, `Server.Systems.Tutorial`). A new player gets it once the loading screen has gone. A card sits at the top middle of the screen on the HUD's soft dark featherbox (not a bordered box): a gold title, a line or two, a step count, Next where the step only tells, and Skip. A pulsing gold ring goes round what the step is about and follows it; it hides while that isn't on screen. Seven steps (*calls*, wording included):
  1. **Strike**: "The hammer swings over the nail. Press STRIKE when it's right over the nail's head." (ring on STRIKE; moves on at the first strike)
  2. **Drive it home**: hits over the head build the combo; three off-centre hits snap the nail (moves on when a nail is driven home)
  3. **Materials**: a nail driven home breaks the slab, you keep its material and earn coins, rarer ones are harder (Next)
  4. **AUTO**: it strikes for you on common nails, rarer ones wait for you (ring on AUTO; Next)
  5. **Your hammer**: "Open the Hammer tab." (ring on the sidebar's Hammer tab; moves on when it opens)
  6. **Build it**: Head gives power, Handle control, Socket luck; Auto Add picks your best, Combine makes the hammer (ring on Auto Add; the card moves to the bottom middle here, the page's top being busy; Next)
  7. **Potions, Market, Wheel**: drink potions, buy more at the Market, spin the Wheel every day (ring on the Wheel tab; Done)
  - When it ends, or on Skip, the client tells the server (`TutorialDone`, rate-limited), which marks the save (`tutorialDone`, save version 17). It never shows again. Leaving part way starts it over next time (*call*).
  - Saves from before this have `tutorialDone` set by their migration, so only new players see it (*call*). In Studio without saved data every test is a new player, so it shows every time.
- **The loading screen** (`src/first/LoadingScreen.client.luau`), after the picture. It shows wooden boards across the screen, darker toward every edge. Big cream "Loading..." is outlined, with a dark shadow under it, and below it is the gold bar in a dark rounded track.
  - The boards are the game's own plank texture (`WoodPlanks`, the courtyard's boards), tinted to the picture's red-brown. It has four boards to a tile. Each board on screen is cut from it on its own, a different board slid along by a different amount, so knots and nails don't line up down the screen (*call*). There are about 4.6 boards up the screen, laid like the picture's: grooves at about 0.42 and 0.65 of its height, with the word and the bar on the board between them.
  - The screen runs before the game's texture list arrives, so it keeps its own copy of the id; a spec checks it matches `TextureIds.WoodPlanks`. Until the texture is in, the boards' plain colour shows, and the texture fades in once it is.
  - The line saying what is loading and the percentage are gone, as the picture has only the word and the bar (*call*). The screen no longer fades through a CanvasGroup, which would draw the full-screen texture blurred on big screens (*call*); each piece fades on its own.
  - First I painted a wood texture of my own and uploaded it (asset 95278660718472). After "Use textures from the game for the wood" it is not used, and its painter, image and id were taken out again. The asset is still on the account.

Not tested in Studio: whether the spike is gone (the hitch log will say), the tutorial's card and ring on real screens (above all phones) and each step's trigger, and the loading screen's look with the real Fredoka One. Its preview was drawn offline in a browser with a stand-in font.

### The highest graphics' look baked in for lower graphics

Request: "Could you try baking in the look of future shading at max graphics, so that lower graphic settings look similar to max graphics?"

At the highest graphics the courtyard is the plain model under the place's Future light: the sun with its shadows, the sky's light, the forge and the lanterns. Lower graphics drop the shadows, so the courtyard under its roofs came out lit as if it stood in the open. Now lower graphics show a second copy of the courtyard with that light baked into its corner colours.

- **The bake** (`tools/courtyard/future.py`, new). For every corner of every solid face it works out the light Future would give it: the ambients and the sky it sees (the visibility `bake.py` already works out), the sun's disc it sees through shadow maps, and the forge and lanterns with their shadows. This is an estimate from the place's Lighting settings, as Roblox doesn't publish its renderer. The light is baked into the corner's colour divided by an exposure of **2** (*call*: only 0.1% of corners are brighter than that and clip).
  - A colour per corner draws a shadow's edge only as finely as the corners lie, so faces the sun's edge crosses are split in halves, round after round. It starts with the faces that look biggest from the bench camera, halves the size it goes down to each round, and stops at **300,000 triangles** (*call*; the plain model has 216,000). Faces the camera doesn't see are left as they are. It took 7 rounds, down to faces about 2.4 degrees long from the bench camera. That makes 24 meshes, 10 MB, uploaded as asset 122522490432050 (moderation: Approved).
  - The sun is sampled over a disc **1 degree** across (*call*). A first run at 2 degrees drew a soft band where the highest graphics draw a crisp edge. 1 degree sharpened it only a little: what is left comes mostly from the triangles near the camera, about half a stud across.
  - The sun direction is my estimate of the place's (*call*). In Studio, the game warns if `Lighting:GetSunDirection()` is more than 5 degrees from the one baked for. The warning gives the `--sun x,y,z` to bake it again with.
  - `tools/courtyard/futurelook.cjs` (new) draws the comparison: the courtyard as Future at the highest graphics might draw it (the sun per pixel, highlights, sky reflections, haze), next to the bake as lower graphics show it. From the bench camera and from above they come out close; the bake has no highlights or reflections, and its shadow edges near the camera are softer.
- **Which look a player gets** (`Shared.Logic.LowGraphics.bakedLook`, with specs). The bake shows when the graphics slider is set by hand below `Config.LOW_GRAPHICS.none` (levels 1 to 6), the same levels the game dimmed before. On Automatic it shows only on touch-only devices (*call*). Roblox doesn't tell a game which level Automatic picks, and phones are the devices most likely to be low. `Config.COURTYARD_LOW_BAKE` turns it off.
- **In the game.** The server loads both copies (`Server.Systems.CourtyardAsset`, `CourtyardBakedModel` next to `CourtyardModel`). The loading screen fetches only the one the client will show (`Client.Controllers.Loader`). `Client.Controllers.CourtyardMesh` shows the baked copy in the same even light the old painted bake used, at its exposure. When the slider moves across the line, it rebuilds with the other copy, also if that happens while a copy is still loading. If the baked copy can't be loaded, on the server or on the client, it shows the live one. Server and client ask the same function whether the baked copy is offered (`Shared.Logic.LowGraphics.bakeOffered`), so a client never waits for a copy the server won't load. A read-only review found the two switching bugs this fixes: a slider change during a load was dropped, and a client-side load failure kept the stand-in.
  - No lamps or forge light are hung on the baked copy, as their light is baked in (*call*).
  - The bench's looks and stones are dimmed by `BenchScale`, the paving's baked light over the exposure (0.55), so they sit in the courtyard as brightly as at the highest graphics. The warm key light over the bench is divided by the exposure too (*call*), so the bench's shading matches the paving. It is weaker on the bench itself than at the highest graphics.
  - The old dimming at levels 1 to 6 (the sun, ambients and lamps) now applies only out in the plaza while the baked courtyard shows.

Not tested in Studio:
- the sun direction (the Studio warning will say);
- how strong Roblox's sun and sky light really are, and how soft its shadows are;
- its tone mapping at an exposure of 2, and how the Neon lamps glow under it;
- things in the scene that aren't dimmed with the bench, such as your character;
- the Automatic choice on real devices;
- what 300,000 triangles cost on a low-end phone.

The comparison pictures were drawn offline in a browser, not by Roblox.

### Game icon and thumbnail

Request (with two pictures, an icon and a thumbnail): "Recreate this thumbnail and icon with our ingame textures and your own visual flair as closely as possible"

The pictures are in `assets/promo/`: `icon.png` (1024²), `icon-512.png` and `thumbnail.png` (1920×1080). The tools that draw them are in `tools/promo/` (its README says how to run them). Nothing there is loaded by the game.

- **The icon.** Like the reference: a big hammer comes down diagonally and drives a steel nail into an amethyst slab, with a yellow starburst, orange sparks and amethyst chips, on a blue ground with cyan motion swooshes and ink outlines.
  - The hammer is modelled after the reference (`tools/promo/meshes.py`, *call*): an octagonal granite head, gold bands, an amethyst collar and pommel, and a twelve-sided leather grip. Every face is painted from the game's own slab tops (granite, gold, leather, amethyst), with the material cubes' edge wear on its turns, as the game's hammer parts are.
  - The nail and the slab are the game's own meshes and maps. The slab is tipped toward the camera so its top shows (*call*).
  - The gold is polished more than in the game (*call*), as the reference's bands shine. The granite is toned to a mid grey so the head reads against the blue (*call*).
  - The handle leans away from the camera so the pommel stays inside the icon (*call*).
- **The thumbnail.** Like the reference: the courtyard blurred behind, the huge hammer striking the nail into the amethyst slab at the lower left with a burst, sparks and chips, a gold swing trail arcing over, and a blocky, grinning smith on the right gripping the handle.
  - The smith is my own model (`tools/promo/avatar.py`, *call*), after the reference's look: brown spiky hair, goggles, a teal shirt, a leather apron with a pocket and rivets, a belt with a gold buckle and a holster with a small hammer and a chisel. It is painted from the game's slab tops too (*call*): starsilk recoloured for the shirt and trousers, hide for the apron, leather for the straps and belt, foxspiritfur for the hair, seaglass for the lenses, gold, iron and oak for the buckle and tools. The skin is a plain colour (*call*), as no slab top reads as skin. The face is painted on.
  - The courtyard behind is the game's courtyard as the highest graphics would draw it (the Future-look renderer from the last section), with the game's painted sky (`Backdrop.png`). It is brightened and warmed to an afternoon look before the blur (*call*).
  - The hammer is lifted a hair off the nail (*call*), so the nail's head shows under it.
- **Both.**
  - The burst and the twinkles are the game's own effect textures (*call*).
  - The swooshes and the swing trail stay (*call*), as both references have them. They are motion lines behind and round the action. No material has glowing streaks or cracks.
  - There is no text on either picture (*call*), as the game has no title art and the references show none.
  - The renders are three.js in a headless browser (`tools/promo/render.cjs`), with a part-id pass. `tools/promo/compose.py` uses it to outline, grade and light each part.

Not tested in Studio: nothing here is game code. The pictures were drawn offline in a browser, not by Roblox, and haven't been uploaded to the game's page.

### The sun notice, the courtyard falling back, the flashing shadow

Request (with a screenshot of the Studio notice "the sun is 33 degrees from where the low-graphics courtyard has it"): "what is this? also, it seems like the courtyard disappears to become the fallback one in lower graphics, and there is a constant shadow that flashes across the screen"

- **The notice.** The low-graphics courtyard was baked for my estimate of the sun's direction, as the last section says. Studio measured the real one at the place's ClockTime 14 and latitude 18: (-0.4977, 0.8620, -0.0958), 59.5 degrees up, to the bench camera's left and a little ahead of it. My estimate was 33 degrees off, so the baked shadows fell where the live sun doesn't cast them. The notice is Studio-only and says how to bake again.
  - Baked again for the measured sun, which is now `future.py`'s default (*call*): 23 meshes, 299,998 triangles, 9.9 MB, uploaded as asset 88879119997561 (moderation: Approved). `Shared.CourtyardAsset` has the new asset, sun and parts, so the notice should no longer show.
  - The paving round the bench comes out at 0.92 of white (it was 1.09), so the bench is dimmed a little more to match.
  - `tools/courtyard/upload.py` now writes the lamps one field a line, as stylua lays them out, so the format check passes after an upload.
- **The courtyard falling back.** I couldn't see it happen, so this fixes the two ways I found it could:
  - Moving the slider across the low-graphics line rebuilt the courtyard by clearing it first and then loading the other copy. While the other copy's 10 MB loaded, the part-built stand-in showed. Now the copy on screen stays until the other has loaded, and they swap in the same frame. Stepping the slider across several levels on the same side no longer starts another load.
  - If the baked copy couldn't load (on the server, or its meshes on the client), the live copy showed with nothing said. Now, in Studio only, a notice on screen and a warning in Output say why, and Output says which copy shows at which graphics level (*call*: Studio only, as players can't act on it).
- **The flashing shadow.** My guess at the cause, not confirmed: below the line where Roblox draws Future's shadows, it lights lamps the coarse way, in blocks a few studs across. The warm key light over the bench casts shadows, so the swaying hammer's shadow jumps from block to block. The lanterns and the forge cast shadows over the live copy too, and the forge's light wavers every frame, which re-lights its blocks every frame.
  - Now lamps and the key light cast shadows only at the levels that show the live copy, and the forge holds steady at the others (*call*: the same line as the baked look, `Shared.Logic.LowGraphics.lightShadows`, with specs). They change over as the slider moves.
- Checked offline with a mock of Roblox that runs the real `CourtyardMesh` and `LowGraphics` controllers (a one-off, not kept): the slider going down and back up, a change in the middle of a load, starting at low graphics, and the baked copy failing on the client or on the server. In each the stand-in never showed, only one copy showed, and the shadows, the even light and the forge followed the slider.

Not tested in Studio:
- whether the flashing shadow is gone, and whether my guess at its cause is right;
- whether the baked copy loads in Studio and in a live server (if not, the Studio notice says why);
- the new bake's look next to the highest graphics.

If either still happens, the Output lines that start with [CourtyardMesh] or [CourtyardAsset] will say which copy showed and why.

### The shadow at every level, the bench too bright at low graphics

Requests: "the flashing shadow is seen in all graphics", and with a screenshot at low graphics: "also, the slab nail and hammer are too bright in lower graphics still"

- **The flashing shadow.** It shows at every level, so it wasn't the coarse lamp shadows of the last section. The one thing at the bench that moves all the time is the hammer: it sways without a pause and swings at every strike (AUTO strikes again and again). The sun and the key light cast its shadow over the slab, the tray and the yard behind. Now the bench hammer casts no shadow (`Client.Controllers.StationRenderer`, *call*); everything else keeps its shadows.
- **Too bright at low graphics.** In the screenshot the walls and the floor under the roofs are bright, where the baked copy has them dark, and the paving is washed warm. That is the live copy under the low graphics' light, not the baked one. The bench isn't dimmed under the live light, so it came out brightest of all. Three cases give that (this reading was wrong: the status line showed the baked copy, and the real cause is in the next section):
  - the graphics setting is on Automatic. The game can't read the level Roblox picks then, so on a desktop it showed the live copy, undimmed. (If the quality was changed in Studio's own settings rather than the in-game menu, the game most likely still read Automatic: the status line below will say.) Now Automatic shows the baked copy on every device, not only on phones and tablets (`Config.LOW_GRAPHICS.bakeOnAutomatic`, *call*). The baked copy was made to look like the highest graphics, so it is right at any level. With the slider set to 7 or up by hand, the live light shows as before;
  - the baked copy failed to load (Studio says why on screen, as before);
  - the slider had just moved and the baked copy was still loading (it is about 10 MB).
- **A status line in Studio** (`Config.STUDIO_LIGHT_STATUS`, *call*). At the bottom left it says which copy shows (or is loading, or why the baked one failed), the graphics level the game reads, how far the looks on the bench are dimmed and on how many, and the lamps' scale. A screenshot then says which case it is.
- Checked with the specs (the Automatic rule both ways) and the offline run of the real controllers against a mock of Roblox, now also starting on Automatic: the baked copy shows, the key light casts no shadow, and setting the slider to 8 by hand brings the live copy, with the status line following.

Not tested in Studio:
- that the flashing shadow was the hammer's;
- how the bench looks under the baked copy at low graphics, with its key light drawn the coarse way;
- the status line's look and place on a real screen.

### The bench still too bright: the looks were never dimmed

Request: a Studio screenshot at graphics level 3 whose status line reads "Studio · courtyard: baked look · graphics: 3 (set by hand) · bench looks dimmed x0.46 (0 looks) · lamps x0.40", after "the slab nail and hammer are too bright in lower graphics still"

- **What the status line showed.** The baked copy was on screen and the dimming was set (x0.46), but it was dimming 0 looks. So the last section's reading of the first screenshot was wrong: it was not the live copy, and Automatic was not the cause there.
- **Why 0 looks.** `Client.Controllers.BenchTone` kept the looks it dims (the SurfaceAppearances of the slab, nail, hammer and tray) in a table with weak keys, so that looks taken off the bench would drop out by themselves. But in Roblox the Lua handle for an Instance can be collected while the Instance is still in the world, and a weak key then drops out with it. The looks were added when they came into the world, before the baked copy set the dimming. By the time it was set, the table was empty, so nothing was dimmed. (A look added after that was dimmed once, then dropped out too.)
- **The fix.** The table holds its looks strongly now. Every 5 seconds, and whenever the dimming changes, it lets go of the looks that have left the world. The bench's plain parts (top, base, offcut) were already held strongly.
- **The Automatic change stays** (*call*): Automatic shows the baked copy on every device. It was made for a cause the screenshot didn't have, but it holds on its own, since the game can't read the level Roblox picks on Automatic. `Config.LOW_GRAPHICS.bakeOnAutomatic = false` takes it back.
- **Same pattern, not changed.** The menus keep a few UI caches with weak keys too (`Client.Forge`: the strokes, corners, rings and text sizes that follow the screen size, and the turning rim gradients; `Client.Skin`'s faced frames). An entry that drops there means the element stops following a window resize, or a rim stops turning; nothing has been reported, so they are left as they are.
- Checked with a mock of Roblox that hands out a fresh handle for an Instance each time and forces garbage collection between steps. The old module ends with 0 looks tracked and nothing dimmed, as in Studio. The new one tracks all of them, dims them when the dimming is set, follows a later change, and lets go of a slab that left the world. Specs pass.

Not tested in Studio:
- how the bench looks dimmed under the baked copy (the status line should now show a look count above 0);
- whether the flashing shadow is gone.

### The bench in the baked courtyard's light: lit as its faces turn away from the sun

Request: a new Studio screenshot at graphics level 3 whose status line reads "Studio · courtyard: baked look · graphics: 3 (set by hand) · bench looks dimmed x0.46 (108 looks) · lamps x0.40" (the bench still bright, the tray glaring orange), after "the slab nail and hammer are too bright in lower graphics still"

- **The dimming works now** (108 looks). Measured on the screenshot, the tray's front is (254, 146, 22). Its colour map's middle is (247, 152, 87), so that is the dimmed value (green 146 as predicted; undimmed it would be about 208). The bench was dimmed as designed, but the design was wrong.
- **Why it was still too bright.** The baked courtyard's even light gives every face of the bench the same light: the paving's round it, 0.92 of white. At the highest graphics a face gets light by the way it turns. The sun stands ahead of the bench camera and to its left, so the faces turned to the camera are out of the sun: the tray's front, the slab's sides, the nail and most of the hammer. By the bake's own light model (`tools/courtyard/future.py`) such a face gets only the ambients and the sky, about **0.32** of white in the open. So those faces showed about 3 times as bright as at the highest graphics. In the screenshot the tray's front was even brighter than its top rim, and the slab's top and side barely differ: the lower graphics drew the bench with no shading at all.
- **The fix** (`Config.BAKED_BENCH`, `Shared.Logic.LowGraphics.benchLight`, with specs). The bench is lit at the mean of the faces toward the camera (0.32) and the tops (the paving's 0.92), weighted by how much of each the camera sees: **0.7** toward the camera (*call*, from the screenshot: the tray's front and the nail against the slab's and the tray's tops). That is 0.50 of white, so the bench's looks and stones dim by x0.25 instead of x0.46 (the status line says so). The tops come out a little darker than at the highest graphics, the faces toward the camera a little brighter.
- **Not done.** Lower graphics can't light the bench's faces apart. The courtyard's light is baked, so the sun is off, and the key light over the bench adds no visible shading at level 3. One level has to do for every face.
- **To judge it in Studio.** While playing, Lighting's `BenchScale` attribute can be changed in the Properties window (client view): the bench follows at once. A value that looks right can go into `Config.BAKED_BENCH` (`facingShare` up for darker, down for brighter).
- Checked: the specs (the mix, its bounds, and the game's settings landing between 0.35 and 0.65 of white), and the offline run of the real controllers, whose status line now reads "bench looks dimmed x0.25".

Not tested in Studio:
- how the bench looks at x0.25 next to the highest graphics;
- whether the flashing shadow is gone.

### The flickering shadow every few seconds: break pieces cast none, and Studio counts what changes

Request: a Studio screenshot at graphics level 3 (status line "... bench looks dimmed x0.25 (108 looks) · lamps x0.40", a Sandstone slab, AUTO on) and "also, there is a flickering shadow that appears every few seconds across all graphics"

- **The hammer wasn't it.** Two sections up, the bench hammer stopped casting a shadow on the guess that its shadow was the one flashing. The flicker is still there, so that guess was wrong (the change stays: it does no harm).
- **What level 3 rules out.** Under the baked courtyard nothing casts a shadow: the sun's brightness is 0, and the lamps and the key light over the bench draw no shadows below the highest graphics. So a shadow that flickers at level 3 is not a shadow cast by these lights. It is something drawn (a dark part or a picture crossing the view) or the light itself changing. Reading the code didn't find it. Ruled out: the strike ring, the smear copies of the hammer (pale, about 0.05 s each), the plaza's motes, haze and wind (outside only), the ambience layers, the texture preloader's specks, the banners and screen fades, the looks the bench dims (pruned every 5 s, which changes nothing on screen), the server's model loads (all at the start), and anything changing the time of day (nothing does).
- **What does happen every few seconds with AUTO on** is a break: the slab's halves fly out and up, the finished nail pops up, a snapped nail flings its top and a piece, and the next slab drops 6 studs onto the bench. At the highest graphics each of these cast a shadow under the sun that swept over the bench and the yard for about a second. Now they cast none (`Client.Controllers.StationRenderer`: the halves, the popped nail, the nail top and piece, and the dropping slab; *call*). The real slab shown when the dropping one lands casts the resting shadow as before. This is a property of the parts, so it holds at every graphics level.
- **The status line counts what changes** (`Client.StudioCount`, with specs; *call*). In Studio a second line now reads, for example, "since joining: lighting 3 (Brightness, 41s ago) · hammer 1 (3s ago) · courtyard 1 (CourtyardBakedModel, 2m ago)":
  - lighting: every change to the Lighting service's properties or attributes, with the last one's name;
  - hammer: every time the bench hammer is rebuilt;
  - courtyard: every time a courtyard copy is built, with its name.
  If one of these climbs every few seconds, in step with the flicker, that is the cause. If none moves, the light, the hammer and the courtyard are ruled out.
- Checked with the specs and the offline run of the real controllers against a mock of Roblox (all six cases; the status line's second line shows the courtyard built once).

Not tested in Studio:
- whether the flicker is gone at the highest graphics with the break pieces' shadows off;
- what the flicker at level 3 is (the counters are there to tell).

### The dark shape that sweeps across: Studio names what moves into view

Request: a Studio screenshot at graphics level 9 with the new status line ("... since joining: lighting 42 (OutdoorAmbient, 50s ago) · hammer 2 (121s ago) · courtyard 4 (CourtyardModel, 50s ago)", AUTO off) and "the flashing looks like this"; asked what it looks like and when, the answers were "Dark shape sweeps" and "Also when idle".

- **What the screenshot rules out.** Nothing the status line counts had changed for 50 s or more when it was taken, so the flash isn't the light being changed, the hammer being rebuilt or the courtyard being put up again. The sky is the same colour as in the earlier shots, so it isn't a grade or a veil over the whole screen. The scene is brighter than at level 3, which is the live look at level 9, as it should be.
- **What "also when idle" rules out.** With AUTO off and no strikes, nothing breaks, so the break pieces whose shadows were switched off one section up can't be it (that change stays: it does no harm). The bench camera only moves with strikes and combo zoom, so an idle sweep isn't the camera's shake.
- **Reading the code again found nothing that would sweep a dark shape across the view every few seconds.** Also ruled out this time: the texture preloader's specks (0.002 studs, nearly see-through, no shadow), the ambience haze (4–7% opaque, drifting slowly), the twinkles, the backdrop, the loading screen (once), the tutorial (finished), the smear copies (strikes only), the boss highlights (bosses are off), the live material overlays (slow drift), the forge flicker (light only, highest graphics) and the server's loops (they don't touch the world).
- **So Studio now names whatever moves into view** (`Client.Controllers.StudioWatch` and `Client.MotionLog`, with specs; *call*). It runs only in Studio with `Config.STUDIO_LIGHT_STATUS`, and watches:
  - every part in the Workspace big enough to see (4% of the view's height): one that moves while in view, comes into view, or stops being see-through there;
  - every picture or frame on a ScreenGui covering 8% of the screen or more: one that shows, moves or changes size;
  - particles, beams, trails, fire and smoke put in the Workspace in view;
  - the camera itself turning, moving or zooming (what it brings into view then isn't counted on its own, so a strike's shake or the join doesn't flood the list).
  A thing that keeps moving counts as one sweep until it has been still for half a second. The status line has a third row, for example "in view: Cloud.Shadow came into view 3x (0.4s ago) · Bench.Hammer moved 12x (2.1s ago)", latest first, five at most. Each new sweep is also printed to the Output as "[StudioWatch] 312.4 s: Cloud.Shadow came into view" (once every 2 s at most for one name). Whatever shows "0.xs ago" right after the shape sweeps past, with a count that climbs with each sweep, is the cause.
- Checked with the specs (six new ones for the sweep counting), the offline run of the real CourtyardMesh against a mock of Roblox (all six cases; the third row reads "nothing has moved or come into view") and a new offline run of the real StudioWatch: a hammer moving, a large part added, a see-through part turning solid, a full-screen frame showing, an emitter, a camera turn and zoom, and parts removed mid-scan are each named once; a speck, a part behind the camera, a small chip and the status line itself are not.

Not tested in Studio:
- what the dark shape is (the third row and the Output are there to tell);
- how much the watch costs per frame with every part of the courtyard (a third of them are looked at each frame; Studio only).

### The recording of the sweep: a dark shape drawn over the game's own screens

Request: a 0.64 s screen recording of the sweep (no words), at graphics level 9, AUTO off, made with the build before the status line's "in view" row.

- **What the recording shows, frame by frame** (measured against its first frame):
  - frames 3–4: everything in the top third of the screen, from just under the top edge to a hard line 35% of the way down, at about a third of its brightness, all the way across;
  - frame 5: instead, a soft-edged dark column down the middle, from a third of the way down to the bottom, about 40% as bright at its centre;
  - frames 7–18: it sinks and spreads along the bottom of the screen and fades, still about 10% dark after half a second.
- **It is drawn over the game's screens, not in the 3D scene.** As it passes, the coin pill, the material's pill, the sidebar's icons and STRIKE's lettering all darken by the same amount as the sky and the slab behind them (STRIKE's lettering goes grey in the recording for that reason). A shadow or a light going down in the scene can't darken the screens drawn over it. Roblox's own buttons at the top left don't darken, so it is drawn under them. That rules out every shadow and light looked at in the last four sections.
- **Reading the code didn't find it.** The sidebar is on the highest of the game's usual screens (Menu, layer 10), so whatever this is draws above that: the screens there are the moments' layer (Flourish, 14: only when something is bought, combined, drunk or spun), the tooltip (16: a small chip), the first-join tutorial (20: once, and finished), the black fade for the plaza (100: uniform, and only when you go out) and the loading screen (1000: once, at join). None of these shapes or times match. A Studio plugin can also draw a screen there.
- **So the watcher now looks for it directly** (`Client.Controllers.StudioWatch`; *call*):
  - every frame it asks what is drawn at five points: three down the middle (15%, 40% and 65% of the way down) and two along the bottom (30% and 70% across, 80% down). Anything on the game's screens that starts drawing over one of them is noted as "came over the screen", with its screen and the frames it sits in ("Menu.Stage.Backdrop"), however small or brief;
  - a frame added to the screens is checked as soon as it's laid out, so one made and gone within a second is caught too (before, the big frames were only rounded up once a second);
  - 3D pictures (ViewportFrames) count as drawing.
  If the row names nothing as the shape passes, it isn't on the game's screens: then it is Studio's, or a plugin's.
- Checked with the specs and the offline run of the real StudioWatch: a shade over the top third that is made and gone within six frames and a 3D picture that shows are each named once, and the earlier cases still pass.

Not tested in Studio:
- what the shape is (this build's "in view" row, or the "[StudioWatch]" lines in the Output, will name it).

### Rechecked: the shape is under the status line, and the watcher's lag

Request: "are you sure? it also seems laggier now"

- **Measured again from the recording.** The main finding holds. As the shape passes, STRIKE's lettering, the coin, the material's pill and the sidebar's icons darken by the same amount as the scene behind them, while Roblox's own buttons stay at full brightness in every frame. So it is drawn on a screen, not in the 3D scene.
- **One thing the last section got wrong.** The status line at the bottom left is a screen at layer 100. It does not darken where the shape passes under it: its letters stay at 92–97% of their brightness, while the STRIKE button just above it, in the same column, drops to 40%. A Studio plugin's screen sits with Roblox's own, over all of the game's screens, so it would have darkened the status line too. A plugin is therefore unlikely. The shape is on one of the game's own screens, between the HUD (layer 5) and the status line (layer 100).
- **Possible sources in that range:**
  - the moments' layer (Flourish, 14);
  - the tooltip (16);
  - the tutorial (20);
  - the menus (9 and 10);
  - the rarity banner and the coins (6);
  - the plaza's black fade (100, but uniform).
  Read through, none of these is set to show every few seconds while the bench is idle, so the source is still not found.
- **The lag was most likely the watcher.** The last two builds looked at every part in the Workspace, a third of them each frame. The place doesn't stream (StreamingEnabled is off), so the plaza's ~10,700 parts and the courtyard are always loaded. That meant about 4,000 parts projected onto the screen every frame, in Studio. *Call*:
  - the 3D watching is removed, since the recording rules out the 3D scene;
  - so is the once-a-second round-up of every frame on the screens;
  - what remains is five hit tests a frame (`Client.Controllers.StudioWatch`). It still runs only in Studio.
- **What the watcher notes now** at its five points, for anything on the game's screens:
  - a frame that starts drawing ("came over the screen");
  - one that turns at least 20% more solid ("got more solid"), such as a faint tint darkening;
  - a picture that swaps frames ("changed picture"), such as a flipbook.
  The status line's last row is now "over the screen:", reading "nothing new yet" until something comes.
- **Checks run:**
  - specs (4,655 passed, 0 failed) and the formatter;
  - the offline run of the real StudioWatch: a brief shade, a tint darkening, a page showing, a flipbook, a group fading in and a 3D picture showing are each named once; nothing in the Workspace is projected or walked; five hit tests run per frame;
  - the six courtyard runs.

Not tested in Studio:
- that the lag is gone (not measured there; the 3D watching was the only new per-frame work);
- what the shape is (the "over the screen" row, or the "[StudioWatch]" lines in the Output, should name it).

### The dark sweep was the tutorial's featherbox, and why the tutorial didn't show

Requests: "narrow it down. what could it be?" and "also, the tutorial isnt showing"

- **What the recording narrows it to.** Measured frame by frame:
  - Everything of the game's darkens by about the same amount as the shape passes: the scene, the sidebar, the HUD, STRIKE's lettering. Roblox's own buttons stay at full brightness. So it is one of the game's screens, not the 3D scene, a plugin or the recorder.
  - The status line (layer 100) is not darkened, while STRIKE (layer 5) and the sidebar (layer 10) in the same column are. So it is drawn between layer 10 and layer 100.
  - Where it is darkest, things drop to about 28–34% of their brightness. Its faint edge stays below the top of the screen, at about a sixth of the way down.
  - Some frames are torn (two frames in one picture), which is why it looks like it sweeps rather than blinks.
- **What matches all of that: the tutorial's card.** It is on layer 20, between the two. Its featherbox darkens to 28% (strength 0.72), it is centred, and the card's top is at 17% of the screen. The recording is of a new profile (no coins), so the tutorial was running, and the shadow was first reported right after the tutorial was added.
- **Why it swept, and why the tutorial didn't show.** The featherbox was put inside the card next to the words. The card grew to fit its words (automatic height, laid out in a list), so the featherbox was laid out with them, as their first row:
  - it took up the card's whole height and more, which pushed the title, the text and the buttons below the bottom of the screen ("the tutorial isnt showing");
  - its size comes from the card's height, which it was itself making taller, so every change of the card's size changed it again, and the dark box kept growing and moving over the screen.
- **Fix** (`Client.Controllers.Tutorial`). *Call*: the words now sit in a frame of their own inside the card, which grows to fit them; the card is set to that frame's height; the featherbox stays in the card, outside the list, and only fits itself to the card. Nothing sizes itself from something it sizes.
- **Seeing the tutorial again in Studio.** *Call*: a new chat command, `/tutorial` (Studio only, like the other commands in `Systems/Cheats`), marks it not done on the profile and starts it from its first step, without rejoining. In Studio without data access, every session starts from a new profile, so the tutorial runs on every play. Saves from before the tutorial existed are marked as done and never see it.
- *Call*: the Studio watcher (`StudioWatch` and the status line's "over the screen" row) stays, so if anything else still darkens the screen it is named.
- **Checks run:** specs (4,655 passed, 0 failed) and the formatter.

Not tested in Studio:
- that the sweep is gone and the card's words show; Roblox's layout can't run here, and how the card and featherbox chased each other's size is inferred from the code and the recording, not watched;
- `/tutorial` itself.

### Studio status line removed

Request: "you can remove this now" (with a screenshot of the Studio line at the bottom left)

- **Removed:** the line at the bottom left in Studio that said how the courtyard was lit, the graphics level, the bench dimming, what changed since joining and what came over the screen (`CourtyardStatus`, in `Client.Controllers.CourtyardMesh`), and its switch `Config.STUDIO_LIGHT_STATUS`.
- *Call*: what only fed that line goes too: `Client.StudioCount` (the "since joining" counts), `Client.MotionLog` (the "over the screen" list), `Client.Controllers.StudioWatch` (the per-frame screen check), `BenchTone.count`, and their two specs. So nothing of it runs in Studio any more, either.
- *Call*: the red notices at the top of the screen in Studio stay. They show only when the courtyard's meshes fail to load or the sun isn't where the low-graphics copy was baked for.
- **Checks run:** specs (4,646 passed, 0 failed; the 9 fewer were the removed helpers' own) and the formatter.

Not tested in Studio: that the line is gone (no other code refers to it, so nothing should be left that draws it).

### Tutorial: shorter lines, a neater card, and a hit ring on the nail

Request: "Can you make the tutorial lines more concise and look better? For the nail hitting, make a temporary indicator for hit"

- **Shorter lines:** every step is now a short title and one short line (the spec holds each line to 72 characters and each title to 16). The key words in a line are marked with stars in `Shared.Logic.Tutorial` and drawn in gold (`Tutorial.rich`, which also escapes `&`, `<` and `>`).
  - Strike!: "Tap STRIKE as the rings meet."
  - Drive it home: "Centred hits build a combo. Three glancing hits snap the nail."
  - Break the slab: "Keep its material and earn coins. Rarer slabs are harder."
  - AUTO: "AUTO strikes common nails for you."
  - Your hammer: "Open the Hammer tab."
  - Build it: "Tap Auto Add, then Combine."
  - Extras: "Potions boost you, the Market sells them, the Wheel spins daily."
- **The card:**
  - A row of dots over the title shows how far along you are: the steps you've done in dim gold, this one a longer gold bar, and the rest faint. The bar slides when the step changes.
  - *Call*: the "3 / 7" counter is gone, replaced by the dots.
  - *Call*: Skip is a small quiet word in the card's top corner, not a button in the foot. It is never smaller than 20 pixels, so it stays readable on phones.
  - *Call*: the Next pill is centred under the line. A step that waits for you to do something has no foot at all, so the card is shorter.
- **The hit ring** (`Client.Controllers.Tutorial`, `Shared.Logic.Tutorial.cue`):
  - A thin gold ring sits round your nail's head, and a second ring closes on it at an even speed. They meet just as the hammer is right over the head; then the head's ring lights up, a soft gold light fills it and "HIT!" pops above it. All of that fades in the next 0.22 s.
  - The timing is `Run.nextCentre`, the same moment AUTO strikes at.
  - Each gold line had a darker line under it, so the rings read over the bright sky behind the nail. The next section removes those lines.
- *Call*: "temporary" means the ring shows only on the two steps that ask for strikes (Strike! and Drive it home), and only while you're at the bench with your nail showing. It goes away for good when the tutorial ends or is skipped.
- *Call*: the ring starts closing 0.6 s before the moment. A cue you react to would make you late, because the Perfect window is only about a tenth of a second.
- `StationRenderer.myNailHead()` gives where your nail's head is (nil while the nail isn't shown or in a boss fight). The ring is drawn on a screen of its own (`TutorialCue`, under the card) that takes no clicks.
- **Checks run:** specs (4,649 passed, 0 failed; new ones cover the line lengths, the gold words and the ring's timing) and the formatter. Preview: an HTML mock of the card and ring over a game frame. It is not a Studio capture.

Not tested in Studio:
- how the dots, the Skip word and the ring look on real screens;
- that the ring sits exactly on the head from the bench camera;
- that it meets the hammer's pass by eye.

### Tutorial: plain rings, the outer one fading in as it closes

Request: "Dont add borders to the rings. Make the outer ring more transparent when it is further from the inner one"

- The dark lines under the two gold rings are gone. Both rings are plain gold lines now (`Client.Controllers.Tutorial`). This replaces the line in the section above that said each gold line had a darker line under it.
- The closing ring's strength follows the gap between the rings (`Shared.Logic.Tutorial.cue`): it starts from nothing at its widest and is solid as it meets the head ring. Halfway in, it is half there. Its old quick fade-in is gone, since the gap now does that job.
- *Call*: at full strength the closing ring is 90% solid, so the head ring still reads as the one to watch.
- *Call*: the head ring keeps its own look (about half see-through until the moment, then lit and thicker), as before.
- Without the dark lines the rings stand out less over the bright sky. That was accepted with the request.
- **Checks run:** specs (4,649 passed, 0 failed; the ring-timing spec now also checks that the closing ring is half there halfway in and fainter when it is further out) and the formatter. Preview: a four-moment strip from the HTML mock. It is not a Studio capture.

Not tested in Studio: how the plain rings read over the sky and the slab from the bench camera.

### Wheel: the prize in the middle of a darkened screen

Request: "For the wheel rewards, make the reward show at the center over the screen which gets darkened behind it, and no need for bordered boxes in its descriptions"

- **Where it shows:** when the wheel stops, the prize now shows in the middle of the whole screen, not over the wheel (`Client.Screens.WheelPage`). The screen behind it fades dark over 0.25 s and fades back the same way when the prize goes.
  - *Call*: the prize has a screen of its own (`WheelReveal`), above the menus and below the reward flourish and the tooltip. The dark therefore covers the side tabs and the coin counter too, not just the wheel page.
  - *Call*: the dark is 70% (the screen behind is 30% see-through). That keeps the page faintly there, so you can tell you're still on the wheel.
  - *Call*: the prize is drawn 1.3 times its old size, since it now has the screen to itself.
- **No bordered boxes:** the navy ribbon with its gold border under the prize is gone, and so is the close button. The tier, the potion's name, what it does and "Added to Potions" now sit on a soft dark shade with no edge (the same featherbox the tooltips use).
- **How it goes away:**
  - Tap anywhere to close it.
  - It closes by itself after 3.2 s, or after 6 s for a rare prize, as before.
  - *Call*: leaving the Wheel tab closes it at once.
- The glow, the burst, the bottle and the pop are the same as before, only larger and centred.
- The ribbon picture (`RefPrizeRibbon`) is no longer used by the page. It stays in the texture lists, in case it's wanted back.
- **Checks run:** specs (4,649 passed, 0 failed) and the formatter. Preview: an HTML mock of the prize over an older render of the wheel page. It is not a Studio capture.

Not tested in Studio:
- the layout and size of the prize on real screens, phones included;
- that the dark covers the whole screen, the top bar included;
- that a tap closes it, and that changing tabs closes it.

### Tutorial: your six lines, no titles, three starter materials, a bigger card

Requests:
- "Remove the sound when combining hammer"
- "the tutorial steps should be as such, and remove the titles of tutorial steps: Tap strike when the hammer is directly above the nail! / Breaking slabs gives you materials to upgrade your hammer and lets you earn coins. Rarer slabs are harder to break. / Press AUTO! It breaks materials which are common, based on your luck stat. / In the hammer tab: Materials you break can be used to upgrade your hammer! The rarer they are, the better their stats. / For now, here are 3 materials you can use. Click  Auto add to add them to your hammer, then click Combine! / That's the main gameplay! You can also check the market and the wheel to buy or roll potions. You get one roll every day, so be sure to check it out daily!" (line breaks shown here as " / ")
- "also, make the featherboxing and font of the tutorial bigger"

**Combining is silent.** The anvil ping no longer plays when you press Combine (`Client.Screens.HammerPage`). Its cue is gone from `Client.Sounds`; the sound's id stays in `SoundIds`, unused. The Combine burst you see is unchanged.

**The steps** (`Shared.Logic.Tutorial.STEPS`) are now your six lines, in your order, with no titles. Each step's line breaks are where you put them. The gold words are marked with stars and drawn in gold.

| # | Line | Ring on | Moves on when |
|---|------|---------|---------------|
| 1 | Tap *strike* when the hammer is directly above the nail! | STRIKE, plus the hit ring on the nail | you strike |
| 2 | Breaking slabs gives you *materials* … Rarer slabs are harder to break. | STRIKE, plus the hit ring | the slab breaks |
| 3 | Press *AUTO*! It breaks materials which are common, based on your *luck* stat. | AUTO | AUTO turns on, or you press Next |
| 4 | In the *hammer* tab: Materials you break can be used … | the Hammer tab | you press Next (it shows once the Hammer tab is open) |
| 5 | For now, here are *3 materials* you can use. Click *Auto add* …, then click *Combine*! | Auto Add, then Combine once it can be pressed | your hammer's parts change |
| 6 | That's the main gameplay! … be sure to check it out daily! | the Market and Wheel tabs | you press Done |

- *Call*: step 2 waits for the slab to break. It describes what breaking gives you, so it stays up while you finish the slab.
- *Call*: step 3 also takes Next, so a player who can't use AUTO yet (it needs the group) isn't stuck.
- *Call*: "In the hammer tab:" is kept as the first line of step 4. While the Hammer tab is closed, the ring is on the tab and there is no Next. Once it's open, the card moves up over the page and Next shows. If you leave the Hammer tab during steps 4 or 5, the ring goes back to the tab.
- *Call*: your double space in "Click  Auto add" became one space, and trailing spaces were dropped. Your casing is kept ("strike", "Auto add", "hammer", "market", "wheel"), with the gold marking added.

**The three materials.**
- *Call*: Steel (1 in 10, Power 52), Bamboo (1 in 11, Control x1.08) and Brass (1 in 24, Luck x1.7). Each is common, and each beats the starter part in its own slot (Pine, Balsa, Birch), so Auto Add puts all three in. A spec checks this with `Build.autoPicks`.
- The server gives them (`Server.Systems.Tutorial`, the new `TutorialGift` event) when step 5 shows, once per player, and only while the tutorial isn't done. The profile remembers it (`tutorialGift`). It goes into your stash and into what you've found, like a break would.
- *Call*: no profile version bump; an old save reads as "not given yet".
- The Studio `/tutorial` command now also clears `tutorialGift`, so the gift can be tested again.

**Bigger card and featherbox** (`Client.Controllers.Tutorial`):
- The lettering is 30 reference pixels (it was smaller), never under 15 on screen. The card is 40% of the screen wide on the bench, between 340 and 780 pixels.
- The featherbox reaches 0.4 of the card's height past it on every side, fades over 0.62 of the height, and is 76% dark at its middle.
- *Call*: over a menu page the card sits at the top of the screen (1% down) and is 46% of the screen wide, over the Hammer page's three slots. At 40% wide, the last step's line and Done ran over the slots' names.
- With the titles gone, the card is just the dots, the words, and Next or Done where a step has one.

**Checks run:** specs (4,650 passed, 0 failed; they cover your lines in order with no titles, each step's trigger, Next only on the Hammer tab for step 4, the three materials beating the starter parts, and line breaks) and the formatter. Preview: an HTML mock of the card at the game's sizes over a bench frame and an older Hammer page render. It is not a Studio capture.

Not tested in Studio:
- the card's size, look and featherbox on real screens, phones included;
- where it sits over the Hammer, Market and Wheel pages;
- the three materials arriving, and Auto Add then Combine moving step 5 on;
- the rings on the Hammer, Market and Wheel tabs;
- the line breaks inside a step;
- that Combine is now silent.

### Tutorial: the first step can't be skipped; the hammer step opens the tab

Requests:
- "The first tip, the one about breaking when the hammer is right above is skipped"
- "For the hammer step, no need for "in the hammer tab:", or the next button. Write after "..better they are. Click the hammer tab.""

**Why the first step went by.** Step 1 waits for a strike, and until now any strike counted (`Client.Controllers.Tutorial`). That included:
- AUTO's strikes: if AUTO was on (for example when replaying with `/tutorial`), its next strike moved step 1 on at once;
- a tap that came right as the card showed, from a player already hammering away, before the line could be read;
- a miss.

I couldn't see which of these you hit, because this wasn't run in Studio, so the fix covers all three (`Shared.Logic.Tutorial`):
- **Only your own hit over the nail counts for step 1** (`Tutorial.strikeCounts`): your tap, not AUTO's, landing Perfect or Good. A miss or an off-centre hit leaves the line up, so the step teaches the timing it describes.
- **Every step stays up at least 2 seconds** (`Tutorial.READ_TIME`, `Tutorial.timing`):
  - a strike in that time doesn't count;
  - anything else in that time (a slab breaking, AUTO turning on, a tab opening, Combine) moves the step on once the 2 seconds are up, so it isn't lost;
  - Next and Done count at once, since you pressed them.
- *Call*: 2 seconds, about the time it takes to read the longer lines.

**The hammer step** now reads: "Materials you break can be used to upgrade your hammer! The rarer they are, the better their stats. Click the *hammer* tab."
- "In the hammer tab:" and the Next button are gone. The ring goes round the Hammer tab, and opening the tab moves on to the three-materials step.
- *Call*: your note said "..better they are"; the line still ends "the better their stats.", as before, with "Click the hammer tab." after it.

**Checks run:** specs (4,652 passed, 0 failed; new ones cover the hit that counts for step 1, the 2-second hold, and the hammer step moving on when the Hammer tab opens with no Next) and the formatter.

Not tested in Studio:
- that step 1 now stays up until a centred tap;
- the 2-second hold on every step;
- the ring round the Hammer tab and the move to the next step when it opens.

### Tutorial: the last step's new line

Request: "Change the last line to "You can also check the market or the wheel to get potions. You only get one spin a day, so check it daily!""

- The last step now reads exactly that (`Shared.Logic.Tutorial`). "That's the main gameplay!" and the line break are gone.
- *Call*: "market" and "wheel" stay in gold, as before. The rings stay on the Market and Wheel tabs, and Done still ends the tutorial.
- **Checks run:** specs (4,652 passed, 0 failed; the line-by-line spec has the new wording) and the formatter.

Not tested in Studio: how the shorter last card looks.

### Sidebar: smaller gold knobs

Request: "Make the yellow dots on the side bar slightly smaller"

- The two gold knobs at the top of the sidebar banner (`Knob1`, `Knob2` in
  `src/client/Controllers/Menu.luau`) are now 20 reference pixels across
  instead of 25 (*call*: 20% smaller, which reads as "slightly" without
  making them hard to see). They still scale with the screen height like
  the rest of the banner.
- The knobs stay where they were: their centres don't move, so the ropes
  still tie to the middle of each knob. The change applies to both banner
  sizes (the narrow bench banner and the wide menu banner) because both use
  the same constant.
- Checks: stylua clean. Not looked at in Studio: how the smaller knobs sit
  against the banner's top edge and the ropes.


### Rarity banner: a featherbox instead of the bordered pill

Request: "Could the top rarity box be featherboxed instead of a bordered box?"

- The banner at the top that names each find (`src/client/Controllers/RarityBanner.luau`) no longer has its pill: the dark shadow, the gold edge, the rarity-coloured rim and the fill are gone, along with the small backing pill behind "1 in N".
- In their place is one soft featherbox (`Forge.shade`, the same dark fade as the luck box and the tutorial card) behind the rarity name and the odds. It is a little wider than the lettering and fades out on every side.
- *Call*: the rim colours were what told rarities apart at a glance, so they now tint the "1 in N" lettering instead (the same gradient and angle the rim used). The rarity name keeps its own colours and sparkle.
- *Call*: the featherbox sits outside the banner's scale, in its own frame that follows the banner's position, pop and slide. `Forge.shade` sizes its fade from the frame's on-screen size, so inside the scale its fade would have been scaled twice.
- The burst glow on a rare find now spreads from the middle of the featherbox.
- `src/client/BannerStyles.luau` keeps only what is still drawn: the rim colours and angle (now for the odds), the name colours and the sparkle.

**Checks run:** specs (4,652 passed, 0 failed) and the formatter.

Not tested in Studio: the featherbox behind the banner on real screens, how readable the tinted odds are over a bright scene, and the burst glow.

### Featherboxes with rounded corners

Request: "Make the featherboxes have rounded corners"

- Every featherbox drawn by `Forge.shade` now uses a new image, `UiShadeRound` (`tools/textures/make_textures.py`, uploaded as rbxassetid://82881159355987, moderation approved). It is solid in the middle and fades out evenly from 40% of the way to the edge, so each corner fades along a curve instead of a square.
- This covers the luck box, the tutorial card, the sidebar's hover label, the Hammer page's part boxes, the wheel prize, the market timer and the new rarity banner featherbox.
- *Call*: two things keep the old fade (`UiShade`): the full-width menu backdrop, whose corners are off screen anyway, and the drop shadows under the shop models, which are shadows rather than featherboxes.
- If the new image ever fails to load, `Forge.shade` falls back to the old square fade.
- Checked in offline renders: the banner, the luck box and the market timer now show clearly rounded corners. The Hammer page's part boxes are faint in the render, so the change there can't be seen.

**Checks run:** specs (4,652 passed, 0 failed) and the formatter.

Not tested in Studio: all of the above on real screens.

### Icons for the game passes and developer products

Request: "Send me icons for the gamepasses and the dev products"

Nine 512x512 icons in `assets/promo/store/`, drawn by the new `tools/promo/store_icons.py` from the game's own models and textures (the steps are in `tools/promo/README.md`):

| File | Pass or product | Picture |
|---|---|---|
| `pass_vip.png` | VIP (299 R$) | the Robux Shop's gold crown, on purple |
| `pass_money.png` | 2x Money (199 R$) | a heap of the shop's gold coins with a gold "2x", on green |
| `pass_brew.png` | Long Brews (149 R$) | the shop's round flask, on blue |
| `pass_stock.png` | Big Market (249 R$) | the shop's little market stall, on teal |
| `product_starter.png` | Starter Pack (99 R$) | the open crate with its potions and coins, on red |
| `product_forger.png` | Forger's Bundle (399 R$) | the open chest with its potions and coins, on magenta |
| `product_retry1.png` | Retry, below 1 in 1,000 (9 R$) | the game's nail in an emerald block, a gold arrow round it, on green |
| `product_retry2.png` | Retry, below 1 in 1M (29 R$) | the same in supernova, on orange |
| `product_retry3.png` | Retry, rarer (79 R$) | the same in star sapphire, on blue |

- Each icon has a round gradient in its own colour, a soft round glow behind the model (no rays), a dark ink line round the model and a soft shadow under it.
- Everything that matters stays inside the middle circle, because Roblox shows pass icons round. This was checked with a round crop of all nine.
- *Call*: 2x Money shows coins and "2x" instead of the hourglass the shop page uses for it, because coins say what the pass sells.
- *Call*: the three retry products differ by slab and colour, going from a commoner material to a rarer one, with no numbers on them.
- *Call*: in the retry pictures the nail's shank is drawn shorter so its tip doesn't poke out under the small block.
- Nothing in the game loads these files. Upload each one by hand on the Creator Dashboard (Monetization → Passes or Developer Products).


### Wider featherbox fade; flat store icons

Request: "Make the featherbox blur radius bigger. Also, no gradients or shadows for the icons"

**Featherboxes.** Every featherbox's soft edge is now about twice as wide.
- The small featherboxes all come from `Forge.shade`: the luck box, the tutorial card, the sidebar's hover label, the Hammer page's part boxes, the wheel prize, the market timer and the rarity banner. Their fade is now `SHADE_BLUR` (2) times what each one's `feather` gave before.
- The extra width goes outward: each box reaches further past what it covers by as much as its fade grew. The fully dark middle still starts where it did, so the words stay as readable as before and only the soft edge spreads.
- Where a fade already reached half the box (the short top and bottom of a wide box such as the rarity banner), it grows with the box instead, about 1.6 times.
- *Call*: the menus' big backdrop featherbox counts as a featherbox too. Its fade goes from 96 to 154 reference pixels (1.6 times), and its pad from 48 to 88 so its dark middle still covers the sidebar and the page.
- Checked in offline renders at 1920x1080: the banner's edge is clearly softer and wider. The luck box's wider fade mostly runs off the corner of the screen.

**Store icons** (`assets/promo/store/`, `tools/promo/store_icons.py`). Redrawn without any gradient or shadow:
- each background is one flat colour (purple, green, blue, teal, red, magenta, and green, orange or blue for the three retry tiers);
- the soft glow behind each model and the shadow under it are gone;
- the "2x" and the retry arrow are flat gold;
- the dark ink line round each model stays: it is an outline, not a shadow.
- The ink line is now drawn only outside each model. Before, it showed through the flask's clear glass as a dark ring.
- The 3D models keep their own lighting, which is part of how they look, not a gradient added to the icon.

**Checks run:** specs (4,652 passed, 0 failed) and the formatter.

Not tested in Studio: how the wider fades look on real screens, and whether a wider box now overlaps anything next to it (the sidebar's hover label beside the banner, the timer beside the Robux Shop pill).


### Featherboxes at their old size, fading from further in

Request: "Still, make the featherboxes as big as they were, just start the blurring closer to the center"

- `Forge.shade` (the luck box, the tutorial card, the sidebar's hover label, the Hammer page's part boxes, the wheel prize, the market timer and the rarity banner): each box is again exactly as big as its `pad` makes it, as before the wider fade. Its fade keeps the doubled width (`SHADE_BLUR`, 2 times its `feather`), but the extra width now goes inward, so the soft edge starts closer to the middle and ends at the same outer edge as before.
- A fade can't be wider than half the box. On a short box (the rarity banner's top and bottom) it now fades from the middle line out.
- The menus' big backdrop featherbox: its pad is back to 48 reference pixels (it was 88), so it covers the same height as before. Its fade stays at 154 pixels and so starts further in from the top and bottom edges.
- Checked in offline renders at 1920x1080 against the earlier ones: the rarity banner's box starts and ends on the same rows and columns as before the wider fade, with a softer, longer fade inside it. The middle behind the words stays as dark as it was.

**Checks run:** the formatter. No spec covers `Forge.shade` (it only draws).

Not tested in Studio: whether the words on the shortest boxes (the hover label, the banner) still read well with the fade reaching their middle.


### Phones and tablets: open sidebar at the bench, readable text, tap targets, iPad height

Request: "Fix all 3, and make the sidebar expanded even when in work screen on mobile/tablet"

The three were the problems found in the mobile and tablet check: menu text too small on phones (7 to 8 pt), buttons too small to tap on phones, and iPad menus using only about two-thirds of the screen's height with the sidebar about 1.5 times the page's scale. Previews were rendered offline at 750x390 (a phone in landscape), 1180x820 (an iPad in landscape) and 1920x1080, with touch input turned on for the first two.

**Sidebar open at the bench on touch screens** (`Menu`)
- On a screen with touch and no mouse, the sidebar shows its open banner, icons and words, on the Work tab too. Before, the bench kept the narrow icon-only ribbon there.
- Touch screens skip the hover-to-open, since there is no hover.
- A tablet that gains or loses a mouse lays the menu out again.
- The open banner reaches down over the bottom-left corner on a phone, so the bench's potion chips now start right of it (`State.setNav` tells `Wallet` where the banner ends).

**No menu text under 11 pt** (`Forge`, `Menu`, `Wallet`, `Hud`)
- `Forge.TEXT_FLOOR` = 11. Every label in the menus, the wallet and the bench screen is held at 11 pt or more. That covers fitted text, set sizes and scaled text (which gets a minimum size), including labels made later, such as list cards. *Call*: 11 pt, Apple's smallest recommended size.
- Bigger text needs room on a phone, so when a page is drawn at under half the references' height (`Kit.COMPACT` = 0.5, a phone) a few pages change:
  - Materials: 3 bigger cards a row instead of 4 (*call*), so names and stats fit.
  - Materials detail and the slot picker: the rarity line shows the rarity alone ("Transcendent"), without "· 1 in N" (*call*).
  - Materials detail: the other two slots' rows show their titles only, centred, without their description lines (*call*).
  - Wheel prizes: each name is the potion kind alone ("Luck", "Blessing") with its count, not the full potion name. The wheel-only sparkle moves up beside the name so it no longer covers the time (*call*).
  - Wheel VIP line: "2 spins a day" instead of "x1.2 luck, 2 spins a day" (*call*; the Robux Shop still says both).
  - Robux Shop passes: the price button drops 26 reference px (`PASS_DROP`) to make room for two lines. VIP's line is shortened to "x1.2 luck and two wheel spins a day." (*call*).
- Checked: at 750x390 no text on any of the 8 previewed screens is under 11 pt. The one exception the preview flags is the Materials search box, drawn at 9 pt because the preview squeezes text into its 13 pt tall box; the game draws it at 11.

**Tap targets of at least 44 pt** (`Forge.TAP_MIN`, `Forge.reach`)
- *Call*: 44 pt, Apple's minimum (Android asks for 48 dp, about the same on these screens).
- `Forge.reach` puts an invisible button behind a small control that reaches at least 44 pt each way round its middle. It is used for:
  - the slot picker's close X;
  - the Materials filter pills (All, Head, Handle, Socket);
  - both search boxes (Materials and the slot picker): a tap anywhere near the box puts the cursor in it.
- The bench's potion chips are at least 44 pt wide on a phone, with their bottle and time grown to match.
- The chips now run up to STRIKE's real left edge, worked out from how `Hud` sizes STRIKE. Before, they stopped at an older reference's edge. On the phone, 3 chips now fit in a row beside the open sidebar, where 2 did before. On a computer this only matters with 6 or more chips (one row instead of two).

**iPad: pages fill the height, sidebar in proportion** (`Menu`, `Kit`)
- The sidebar is never drawn at more than 1.16 times the pages' scale (`NAV_PAGE`, *call*); it was about 1.5 times on an iPad.
- On a screen taller than the references' shape, the pages start a quarter of the spare height down from the top (`TALL_TOP` = 0.25, *call*), and every list runs on down to use the rest (more rows, same card size).
- The Hammer, Market and Wheel pages, which aren't lists, stay centred (`CENTRED_PAGES`).
- Computers and phones have no spare height, so nothing changes there.

**Checks run:** specs (4,652 passed, 0 failed) and the formatter. Offline previews:
- phone 750x390: all 8 screens;
- iPad 1180x820: the bench, Materials, the picker, Potions, Hammer, the Wheel and the Robux Shop;
- 1920x1080: the bench, Market, Materials, the Wheel and the Robux Shop, to check nothing moved on a computer.

Not tested in Studio or on real devices:
- how the 11 pt floor reads on a real phone;
- whether the invisible tap areas catch taps meant for something next to them;
- the sidebar switching when a tablet's mouse is connected or removed;
- notched phones, whose safe areas the previews don't model.


### Phone bench: smaller rarity banner, potions under the sidebar

Request: "Make the rarity bar smaller, and the potions under the sidebar, you can make them smaller too"

This was asked about the phone preview of the bench (750x390 pt, touch). *Call*: "under the sidebar" is read as below the open sidebar's swallowtail, in the bottom-left corner that was left empty, not just smaller chips where they were.

**The preview drew the banner too big on a phone.** The offline preview never told the camera the phone's size, so the banner was scaled for a 1080-tall screen and only held back by its 56%-of-the-width cap (about 420 pt wide). In the game, the banner follows the camera's height, so a real phone drew it at its old floor of 0.55 (about 225 pt wide). The preview now sets the camera to the screen it draws, and the before and after pictures below both use it.

**Rarity banner** (`RarityBanner`)
- The banner's smallest scale is now `Forge.TEXT_FLOOR / L.nameSize` (11 / 27, about 0.41) instead of 0.55, so on a phone it follows the screen's height down: 0.44 on a 390-tall phone, about 182 by 28 pt (it was 225 by 35). *Call*: it stops where the material's name would fall under the 11 pt text floor, so the name stays readable; a 360-tall phone is just above that floor.
- iPads (0.93) and computers (1.23 at 1080) are above both floors, so nothing changes there.

**Potion chips under the open sidebar** (`Wallet`)
- When the open sidebar reaches down past the chips' tops (a phone at the bench), the chips go under it, in the room between its swallowtail tips (4 pt gap, `UNDER_GAP`) and the row's usual foot, starting from the left edge as on a computer. Before, they started right of the sidebar.
- They shrink to fit that room: on the phone about 29 by 42 pt (they were 44 by 64), bottle and time shrinking with them. The time stays at 11 pt or more.
- *Call*: they still start a finger's width (44 pt, `Forge.TAP_MIN`) apart, so each time ("1:59:59" for the long potions) has room and a tap lands on the right chip, though the chips themselves are now narrower than 44 pt (the request allowed them smaller). With more chips the row runs on rightward along the bottom toward STRIKE, all 6 kinds fitting in one row on the phone.
- *Call*: if there is too little room under the sidebar for a chip at 0.3 of its full size (`UNDER_MIN`), they go beside the sidebar as before.
- Tablets and computers have room under where the sidebar ends, so their chips are where they were.

**Checks run:** specs (4,652 passed, 0 failed) and the formatter. Offline previews of the bench, with the camera now set to each screen:
- phone 750x390 (touch), before and after: banner 225x35 to 182x28 pt; chips from x 107 beside the sidebar to x 10 under it, their tops 4 pt below the swallowtail;
- iPad 1180x820 (touch): the chips are in the same place and size as before;
- 1920x1080: the banner and the chips are in the same place and size as before.

Not tested in Studio or on real devices: how the smaller banner and chips read on a real phone; whether a tap between two chips picks the one meant; phones with notches, whose safe areas the previews don't model.


### One 9 R$ revive; store icons on the game's materials, the revive etched

Requests, in order:
- "For the icons, make their background textures from the game"
- "For the gamepasses and icons, make them etched into the material, with proper edge weathering. Also, only one rewind product is necessary, just make all of them one 9 robux revive"
- "Never mind, just do etched for the rewind one"

*Call*: the last message is read as taking back the etching for every icon but the revive. The first request still stands, so the other six keep their models and ink lines from before, now on a game material instead of a flat colour.

**One revive instead of three retries** (`Config.RETRY_PRODUCTS`, `Logic.Market`, `PlayerData`)
- Retrying a lost nail is now one developer product, `revive`, 9 R$, for a nail of any rarity. There were three, by the lost material's rarity: 9, 29 and 79 R$.
- *Call*: the list keeps its rarity bands (`below`, here `math.huge`), so more tiers can come back without new code.
- Profile v18: credits bought for any of the three old retries (`retry1`, `retry2`, `retry3`) become revive credits, one for one (`Market.foldRetries`, migration 17). Holding a credit for the dearest tier loses nothing, as the revive works on any nail. Before this, unknown ids were simply dropped.
- *Call*: the game still says "Retry" ("Retry the nail?", "Retry · R$ 9", "Use Retry (n)"); "revive" is only the product's id and this icon's name.
- Its `productId` is 0 like the others, so Studio grants it. To sell it, make one Developer Product at 9 R$ and put its id in `Config.RETRY_PRODUCTS`. If the three old products were made on the dashboard, take them off sale.

**Store icons** (`tools/promo/store_icons.py`, `assets/promo/store/`)
- Each background is the middle of a material's slab top, the same source the material cubes are cut from. *Call*: materials chosen near each icon's old flat colour, and calm enough not to fight the model:
  - VIP on Timelineknot;
  - 2x Money on Jade (turned a quarter round);
  - Long Brews on Slumbersapphire;
  - Big Market on Ghostflame;
  - Starter Pack on Blazestone;
  - Forger's Bundle on Soulstone.
- These six are drawn as before: the model whole, a dark ink line round it, the "2x" in flat gold, with no gradients or shadows added. They stay opaque 512x512 squares, with everything inside the middle circle for the passes' round crop.
- **The revive** (`product_revive.png`, new) is etched. The game's nail, tipped over, sits inside an arrow going round, and both are cut into a square tile of Methanelake.
  - The cut: each outline is a steep wall. The inside is modelled from the nail's own render, cushioned from the wall in, with its light and dark details as low relief. The floor holds the dirt of age, darker than the face. A strip of face is left standing between the arrow and the nail.
  - The edges: rubbed lighter in Methanelake's own orange, reaching in irregularly, with a faint dirty band just inside and the face's grain rubbed flatter there. This is the material cubes' wear, from `cubepaint.paint`. The rim is bevelled, a few shallow chips are knocked out of it (more at the corners), and the lip of the cut is rubbed in places.
  - *Call*: one light from the top left makes the cut and the bevel read as relief. That is shading on the carved shape, not a shadow or gradient laid over the icon: flat parts of the face keep the material's colour, and there is no drop shadow or vignette. The earlier "no gradients or shadows" still holds for the other six.
  - *Call*: the tile has rounded corners and clear corners and chips (the only icon with transparency), so the chips show as broken edge rather than as paint.
  - *Call*: the arrow runs anticlockwise, read as a rewind.
  - *Call*: Methanelake rather than Suncrown (the first orange tried): Suncrown's top has a seam across its middle.
- The three old retry icons (`product_retry1.png` to `product_retry3.png`) are removed. The earlier "Store icons" sections above describe them and the flat colours; this section replaces both.
- The tool has two new options: `--reuse` keeps renders already in the work folder, and `--only` draws just the icons named.

**Checks run:** specs (4,653 passed, 0 failed, including new ones for one revive at every rarity, spending a revive credit, and folding the three old credits with junk values) and the formatter. The icon tool was run end to end with fresh renders (about 50 s). A contact sheet was checked at 288 px, at 120 and 60 px, and with the passes cropped round. The place file builds.

Not tested in Studio: buying the revive and spending its credit on a lost nail, the v18 migration on a real saved profile (only the specs ran it), and how the icons look once uploaded (the Creator Dashboard's crop, and the purchase prompt's rounding of the revive's tile).

### The wheel's VIP crown is the Robux Shop's; store icons fill their squares

> "Make the vip crown  match the one in the gamepass menu in the spins menu"

The VIP card on the Daily Wheel page drew the flat sidebar-style crown
icon. It now shows the same crown as the VIP pass in the Robux Shop:
the shop's picture of it (`RefPassCrown`) at first, then the shop's 3D
`PassVip` model in its place once that model is in
(`Client.StallModels.show`, as `MarketPage` does).

- *call*: the crown's box is 1220..1284 × 230..282 on the reference
  screen (a little larger than the old icon's 1226..1272 × 234..278), so
  the model reads at the card's height; the "VIP" word still starts at
  x 1288.
- The card's hover still grows the crown (`Motion.card`'s `icon`).

> "Make the icons fit the size of their background more, especially the square ones"

`tools/promo/store_icons.py` places each model in a bigger box:

| Icon | Was (w × h) | Now (w × h) |
|---|---|---|
| product_starter | 0.70 × 0.64 | 0.92 × 0.88 |
| product_forger | 0.72 × 0.62 | 0.93 × 0.88 |
| product_revive | ring r 0.34, w 0.07; nail 0.36 × 0.44 | ring r 0.385, w 0.08; nail 0.41 × 0.50 |
| pass_vip | 0.62 × 0.56 | 0.78 × 0.70 |
| pass_money | 0.68 × 0.56 | 0.80 × 0.66 |
| pass_brew | 0.50 × 0.68 | 0.62 × 0.84 |
| pass_stock | 0.62 × 0.56 | 0.70 × 0.63 |

- *call*: the square dev products go nearly edge to edge, leaving room
  for the ink line. The passes grow only as far as the store's round
  crop allows. The stall pass stays smallest because its awning corner
  and lantern reach the circle first.
- *call*: the revive's arrow ring stays inside the bevelled rim. Its
  head sits toward the top-right corner, where the tile has the most
  room.
- The seven PNGs in `assets/promo/store/` were redrawn with `--reuse`
  (same renders, new placement).

**Checks run:** `stylua --check src tests` OK; `rojo build` OK; icon tool
re-run for all seven; contact sheet and large round crops of the four
passes checked by eye (nothing clipped by the circle).
Not tested in Studio: the 3D crown on the wheel's VIP card (model load,
hover scale, phone size); the icons as Roblox shows them after upload.

### Stats tab with a Leaderboard view

> "Make a new tab, stats, with a subtab for leaderboard for Slabs Broken, Best Material, Best Hammer."

A seventh sidebar tab, **Stats**, sits under Wheel. It has a new
"podium" icon in the atlas and in the vector fallback. Two pills at the
top switch between its views:

- **Stats**: three cards. **Slabs Broken** shows your count in big gold
  numbers, plus how many of the materials you have found. **Best
  Material** shows the rarest material you have broken: its cube, its
  name in its rarity's colour and "1 in X". **Best Hammer** shows the
  rarest hammer you have forged: a 3D preview, its name and "1 in X".
  Each card ends with "Rank #n" on that board, or "Not on the board yet".
- **Leaderboard**: three board pills (Slabs Broken / Best Material /
  Best Hammer) above a list of up to 50 rows. Each row shows the place
  (gold, silver and bronze for the top three), the player's name (gold
  for you), the material's cube or the hammer, its name in its rarity's
  colour, and the value (a grouped count or "1 in X"). "Your rank: #n"
  sits at the right end of the pills' row.

How the boards work (`Server.Systems.Leaderboards`, pure logic in
`Shared.Logic.Leaderboard` with `tests/specs/Leaderboard.spec.luau`):

- *call*: each board is an OrderedDataStore, `NailBoard_v1_slabs`,
  `_material` and `_hammer`, keyed by user id. A score only goes up:
  `UpdateAsync` keeps the larger of the stored and new values.
- *call*: Slabs = the sum of `profile.broken`. Best Material and Best
  Hammer pack their rarity and identity into one whole number, so one
  ordered store can rank them:
  - material = `(level + 1) × 1024 + catalogue index`
  - hammer = `(level + 1) × 1024³ + head × 1024² + handle × 1024 + socket`
  - `level = round(log10(chance) × 10000)`
  - On reading, a score whose level no longer matches its material or
    hammer (after a catalogue change) shows only its rarity.
- *call*: `profile.bestHammer` (a hammer key) is new. It is noted when
  the inventory changes, so hammers forged before this update count only
  once you hold one again.
- *call*: writes happen at most every 120 s per player, plus when the
  player leaves and at `BindToClose`. Reads of each board's top 50
  happen every 60 s. The server merges in its live players' scores and
  sends the boards to every client after each read, and to a player
  when their profile loads. Studio never writes.
- *call*: rows show Roblox usernames (`GetNameFromUserIdAsync`, cached
  per server).
- The client also merges its own live score, so your rank moves before
  the next read. Without DataStore access, the boards list only the
  players in this server.

Layout:

- *call*: the view pills follow the Market page's pattern, with the
  sliding yellow highlight. The board pills sit flush with the list's
  left edge.
- *call*: the list stands on a dark band that fades at its ends and runs
  to the bottom of the screen like the Potions list. The page is not
  centred (it is not in `CENTRED_PAGES`).
- The sidebar grows from six to seven tabs. On a 390-tall phone the nav
  now ends at about y 344, and the potion chips stay clear of it.

The icon atlas was regenerated with the podium glyph and re-uploaded
(`IconAtlas` is now `rbxassetid://77438727667541`; moderation said
"Reviewing" at upload).

**Checks run:** `lune run tests/run`: 4672 passed, 0 failed (includes the
new Leaderboard spec); `stylua --check src tests` OK; `rojo build` OK;
offline renders of the Stats view and all three boards at 1920×1080,
750×390 and 1180×820, and of the bench as a touch phone and tablet
(7-tab sidebar, chips clear). These renders found two problems, both
fixed: the rank line overlapped the list, and long names ran into the
"1 in X" value.
Not tested in Studio: real OrderedDataStores across several servers and
their request budgets; usernames from `GetNameFromUserIdAsync`; the 3D
cubes and hammer previews inside the rows and the Best Hammer card;
the new icon atlas once moderation passes; the tab on a real phone.

### Models and sounds owned by the group

> "in the live game, the textures and models arent showing"

The cause: the live experience belongs to a Roblox group (129934499),
while every model and sound was uploaded under the user's own account.
The server loads its models with `AssetService:LoadAssetAsync` /
`InsertService:LoadAsset`, and those only hand over models owned by the
experience's own creator. In a group game they fail, and each system
keeps its stand-in scenery (the `[CourtyardAsset] couldn't load asset …`
style warnings). The textures disappeared with the models, because they
are painted onto the models' MeshParts. Roblox audio is private to its
uploader's own experiences in the same way, so the ten menu sounds would
have been silent too. In Studio the place runs as the user, which is why
everything looked right there.

The fix: the same files were uploaded again with
`creationContext.creator.groupId = "129934499"` through the Open Cloud
Assets API, and the game now points at those copies.

- 44 models, every one the game loads:
  - slab block, bench tray, hammer sockets and Meshy hammer sets 1 to 27;
  - courtyard (baked), courtyard (live light) and courtyard (Future look);
  - stall, shop, daily wheel, plaza and plaza props;
  - the six bosses.
- 10 sounds: every entry of `SoundIds`.
- Each upload went from the exact file of the first upload. The files'
  SHA-256 hashes match the ledgers, so the group copies are the same
  bytes Roblox imported before. Every copy reports creator
  `groupId 129934499` and moderation `Approved`.
- The ids changed in BossMesh, CourtyardAsset (3), HammerMesh (27),
  PlazaAsset (2), ShopAsset, SlabAsset, SocketMesh, StallAsset,
  TrayAsset, WheelAsset and SoundIds. Each old id appeared once and was
  replaced once. The built place file holds none of the old ids.
- The tool ledgers now record the group copy as `assetId`, with
  `creator {groupId}`, and keep the user's copy as `userAssetId`. A later
  run of a tool's upload with `--group-id 129934499` skips these files.
  A run with `--user-id` would upload user copies again.

Calls:

- *call*: the six bosses were re-uploaded too, although bosses are
  switched off (`Config.BOSSES_ENABLED = false`), so switching them back
  on works in the group game.
- *call*: `hammers.fbx` (133226933303540) was left alone: nothing in
  `src` uses it. HammerLibrary's Creator Store hammers are switched off
  (`HammerAssets.ENABLED = false`) and were not touched.
- *call*: images were not re-uploaded. According to the
  [asset privacy docs](https://create.roblox.com/docs/projects/assets/privacy)
  and the
  [full release post](https://devforum.roblox.com/t/full-release-privacy-for-newly-created-image-mesh-and-decal-assets/4620416),
  images, decals and meshes from accounts created before May 2026 are
  "Open Use" by default, usable in any experience. Only accounts with
  Asset Privacy turned on create them as Restricted. The setting is in
  Creator Dashboard → Settings → Advanced → Asset Privacy. If it is on,
  the images need the same treatment as the models.
- Three of the files were no longer in `tools/*/out`:
  - the wheel's `out/wheel.fbx` held a later, discarded draft. Running
    `tools/wheel/wheel.py` again gave back the uploaded file
    byte for byte;
  - the three courtyard FBX files came from earlier bakes kept outside
    the repo, matched by hash.
- One upload (Meshy hammer set 1) first came back with Roblox's
  "Unknown Error" and went through on a second try.
- A test image, "Nail group upload check" (72506100488637), was made in
  the group to confirm the key can upload for it. Nothing uses it.

**Checks run:** `lune run tests/run`: 4672 passed, 0 failed;
`stylua --check src tests` OK; `rojo build` OK; a scan of `nail.rbxlx`
found all 54 new ids and none of the 54 old ones; the Assets API
reported group ownership and moderation `Approved` for each of the 54
new assets.
Not tested in Studio: loading the group copies in the group experience
itself (Roblox's asset delivery refuses this key, so the imported models
could not be fetched and compared part by part); the sounds playing; the
images in the live group game.


### Menu sounds from the Creator Store; why the live textures were still missing

> "replace the menu sounds with suitable subtle ones from the roblox library"

> "replace the sound of winning a prize in the wheel too"

> "also, the courtyard, hammers and slab textures still dont show"

**Sounds.** The seven menu cues no longer play the synthesised uploads
(`SoundIds`). Each one now plays free, public Creator Store sound
effects, defined in Client.Sounds next to the others, with their titles:

| cue | where | takes | volume |
| --- | --- | --- | --- |
| clink | drinking a potion; bottles on restock | Glass Clinks 11, 9, 30 (cut at 0.6 s) | 0.30 |
| jingle | buying a potion | Coins Or Keys Jingle 6, 5 (cut at 0.9 s) | 0.30 |
| bell | Market restock | Shop Door Bell Small Ceramic Teapot 1 (cut at 1.6 s) | 0.25 |
| stamp | sold out | Ink Stamp Action 14, 12 | 0.35 |
| tick | wheel pegs | Mechanism Wooden Jerks Single Clicks Smacks ×2 (cut at 0.2 s) | 0.22 |
| chime | wheel prize | Magic Glows Soft Clusters Of Chiming Hits 1, 2 | 0.30 |
| fanfare | wheel top prize (over the chime) | Glistening Harp - Sting | 0.32 |

- *call*: every take is by Pro Sound Effects, except the harp, which is
  by APM. Both are verified libraries that Roblox licenses for every
  experience, the same sources as the game's hits and music. So they
  play in a group-owned game with no permissions. Nothing was uploaded.
- *call*: volumes are lower than the old cues (0.42–0.5 before), and
  long takes are cut short with the existing fade.
- *call*: the wheel prize keeps its shape: a chime on every prize, and
  the harp on top for a top prize. Both are new sounds.
- `src/shared/SoundIds.luau` is deleted, because nothing read it any
  more. `tools/sounds/` stays for the record, marked retired. The ten
  group audio uploads from the last section are now unused.
- The search used the Creator Store's toolbox API (about 20,500
  listings cached) and kept only free sound effects from Pro Sound
  Effects, APM or Roblox, at most 3.5 s long (6 s for the prize).

**Textures still missing.** Roblox's own records show that the fix was
never live:

- The group's only experience is "Hammertime! 🔨" (universe 10790527616,
  place 121389737426507).
- Open Cloud gives the place's last update as 09:37:41 UTC on 19 Dec.
  The universe was created at 09:28.
- The group copies were uploaded and the ids switched at 09:56 UTC, so
  the live place still runs the old ids. Those are the models only the
  personal account can load.
- The place file has to be published over that place. Open Cloud says
  the server size is 50.
- A test script inside the live place, to load the old and new model
  ids side by side, was refused: the key lacks the Luau execution scope.
- Confirmed: once the place was published, the user reported the live
  game shows the new textures.

**Checks run:** `lune run tests/run`: 4672 passed, 0 failed;
`stylua --check src tests` OK; `rojo build` OK. The seven cues are
defined, and no code reads `SoundIds`.
Not tested in Studio: none of the new takes was heard, because Creator
Store audio can't be downloaded from here. The picks come from titles,
categories and lengths, so a cut point or volume may need nudging.
The live textures were confirmed by the user, not by a check from here.


### Game pass lines in the user's words; tooltips without the gold rim

> "change these descriptions to:  VIP: x1.2 Final Luck, +1 Daily Spin 2x Money: Gain twice as much gold. Long brews: Potions last 1.5x Longer. Big Market: Market Stock is Doubled. Also, for boxes like these, remove the borders"

**Pass lines** (`Config.PASSES`, shown under each pass in the Robux Shop):

| Pass | Was | Now |
|---|---|---|
| VIP | x1.2 luck on every nail and two Daily Wheel spins a day. | x1.2 Final Luck, +1 Daily Spin |
| 2x Money | Every break pays twice the coins. | Gain twice as much gold. |
| Long Brews | Every potion lasts half as long again. | Potions last 1.5x Longer. |
| Big Market | Twice the market's stock of every offer. | Market Stock is Doubled. |

- *call*: the lines are copied as written, capitals and full stops
  included (VIP's has none). "gold" is kept, though the game calls its
  money coins elsewhere.
- VIP's shorter phone line (`PASS_BRIEF` in `MarketPage`, "x1.2 luck and
  two wheel spins a day.") is gone: every line is short now, so phones
  show the same words. The price still drops `PASS_DROP` on phones, in
  case a line wraps.

**Tooltips** (`Client.Tooltip`): the two boxes in the screenshots are the
same tooltip, over a potion chip at the bench and over a bottle in a
Robux Shop bundle. Its gold `UIStroke` is removed; it is now the plain dark
rounded box.

- *call*: only the rim goes. The box is not made a featherbox, because
  it sits over busy art and the words need a solid backing.
- No other hover box has a rim. The sidebar's hover label is already a
  featherbox.

**Checks run:** `lune run tests/run`: 4672 passed, 0 failed;
`stylua --check src tests` OK; `rojo build` OK (the place file holds the
four new lines); offline renders of the Robux Shop and both tooltips.
Not tested in Studio: the shop and tooltips on a real screen and phone.

### Game pass and dev product ids; prices from the dashboard; the white Roblox top bar

> "here are the passes and products and their ids, add them in"

The ids from the user's Creator Dashboard screenshots are in `Config`:

| In game | Dashboard name | Kind | Id | Price (was) |
|---|---|---|---|---|
| VIP | VIP | game pass | 2128831619 | 249 R$ (299) |
| Big Market | Big Stock | game pass | 2130045652 | 99 R$ (249) |
| 2x Money | Double Money | game pass | 2130435585 | 99 R$ (199) |
| Long Brews | Longer Potions | game pass | 2129497592 | 49 R$ (149) |
| Starter Pack | Starter Pack | dev product | 3748056853 | 99 R$ (99) |
| Forger's Bundle | Forger's Bundle | dev product | 3748057011 | 199 R$ (399) |
| Revive | Rewind | dev product | 3748057119 | 19 R$ (9) |

- *call*: the prices the buttons show are now the dashboard's. Roblox
  charges what the dashboard says whatever the button reads, so a
  mismatch would show players the wrong price. The revive was asked for
  at 9 R$; the dashboard's Rewind is 19 R$, so the button says 19. The
  `Market` spec now expects 19.
- *call*: the game keeps its own names (Big Market, 2x Money, Long
  Brews, Revive). Only the dashboard names show in Roblox's purchase
  prompt.
- The four pass ids were checked against Roblox
  (`game-passes/v1/game-passes/{id}/product-info`). Each is for sale, owned by
  group 129934499, at the price above. The three dev product ids could
  not be checked: the key lacks the developer-product scope
  ("Scope not authorized"). They are copied from the screenshot.
- With real ids, buy buttons now open Roblox's purchase prompt. In
  Studio that is a test purchase, so it no longer grants at once.
  Ownership of the passes is read on join (`UserOwnsGamePassAsync`), so
  passes bought on the website count too.

> "also, the roblox menu becomes white, can it be black?"

The game cannot recolour Roblox's own top bar: no code here touches
`CoreGui` or the top bar, and Roblox gives developers no setting for its
colour. A white bar with dark icons is Roblox's light theme. Roblox has
been testing its light theme inside experiences for players whose app is
set to Light (or System on a light device). The player can switch it back
in Roblox's settings (Theme: Dark). Hiding the bar
(`SetCoreGuiEnabled(Unibar, false)`) would also hide the menu and chat
buttons, so it is not done.

**Checks run:** `lune run tests/run`: 4672 passed, 0 failed;
`stylua --check src tests` OK; `rojo build` OK (the place file holds all
seven ids); the pass ids checked against Roblox as above.
Not tested in Studio: a test purchase of each pass and product, the
receipts granting their contents, and pass ownership on join.

### No particle effects on any material

> "also, remove all particle effects from all materials"

- **Materials' own effects** (`Shared.MaterialFx`): these are the flames off
  molten stone, emerald's mist, motes over mossy materials, gem glints
  and the rest, on the slab at the bench and on a hammer's head, handle
  and socket. They are switched off by a new `MaterialFx.ON = false`.
  While it is off, `Client.MaterialAura` makes no emitters and no
  emission boxes.
- **Hammer template auras** (`HammerModel`): these are the old template
  hammers' sparks, frost, motes, starlight and wisps. They are switched
  off too (`AURA_PARTICLES = false`); their glow lights stay.
- *call*: the data is kept (the effects table and its spec), so the
  effects can come back with one switch. A new spec checks the switch
  is off.
- *call*: particles that are not a material's own stay. These are the
  strike's sparks and dust puff, the miss puff, the dust a block throws
  as it lands, the debris grit, and the courtyard's floating dust motes
  and twinkles. They are effects of hitting and of the scene, not of a
  material.
- The material looks that are not particles stay as they were: shifting
  colour, faint glow, animated overlay and see-through slabs.

**Checks run:** `lune run tests/run`: 4673 passed, 0 failed (one new);
`stylua --check src tests` OK; `rojo build` OK.
Not tested in Studio: a slab and a hammer of an effect material (molten,
emerald) on the bench, to see that nothing drifts off them.

### AUTO needs the group; borderless join and revive cards

> "Require group join"

(the answer to: should AUTO require joining group 129934499?)

- `Config.GROUP_ID` is now 129934499, the group that owns the
  experience. The gate built earlier (see "The group gate for AUTO") is
  now on:
  - Pressing AUTO before joining shows the "Join to use AUTO" card.
  - Its Join Group button opens Roblox's own join prompt. The server
    then checks again (`GroupService:GetGroupsAsync`), and AUTO turns on
    once you're in.
  - The server refuses AUTO strikes from anyone not in the group.
- The tutorial's "Press *AUTO*!" step still has its Next button
  (`orNext`). A player who doesn't join can move on; a player who joins
  moves on as AUTO turns on.
- *call*: the join card and the revive offer card ("Retry the nail?")
  are now plain dark rounded boxes with no gold rim or glow, like the
  tooltips (request: "for boxes like these, remove the borders"). Until
  now the join card never showed, because the gate was off.
- The group has to let people join. If it is set to approve requests by
  hand, the prompt only sends a request, and AUTO stays locked until the
  request is accepted.
- Membership is checked when the player joins the server and when Join
  Group is pressed. Someone who joins the group on the website while
  playing gets AUTO after pressing AUTO, then Join Group (which checks
  again), or after rejoining.

**Checks run:** `lune run tests/run`: 4673 passed, 0 failed;
`stylua --check src tests` OK; `rojo build` OK; offline renders of the
join card and the revive card.
Not tested in Studio: the real join prompt, the `GetGroupsAsync` check,
and a player joining the group mid-game. In a Studio test server, the
players (Player1, Player2) have no real account, so for them AUTO stays
locked.


### Tutorial rings the sidebar tabs again

Request: "this step should highlight the hammer icon" (with a screenshot
of the step "Materials you break can be used to upgrade your hammer! …
Click the hammer tab.", where no ring showed round the sidebar's Hammer
tab).

- Cause: the tutorial looked for a tab's button (`hammerHit`,
  `marketHit`, `wheelHit`) on the `Menu` screen. The sidebar moved to
  the `Menus` screen some time ago, and `Menu` now holds only the notice
  line, so the lookup always came back empty and no tab ring was drawn.
  This hit the Hammer step and the last step's Market and Wheel rings.
  The Combine and Auto Add rings were not affected, because they were
  already looked up on `Menus`.
- Fix: `Client.Controllers.Tutorial` now finds a tab's button at
  `Menus/Sidebar/<id>Hit`. The gold ring wraps that tab's row, so on the
  narrow sidebar it frames the hammer icon.
- *call*: rings are now placed from the tutorial screen's own corner
  (target position minus the screen's `AbsolutePosition`). The sidebar's
  screen reaches the device edge while the tutorial's screen keeps clear
  of the top bar, and this keeps a ring on its target whatever insets
  the two screens use.

**Checks run:** `lune run tests/run`: 4673 passed, 0 failed;
`stylua --check src tests` OK; `rojo build` OK; a harness dump of the
menu confirms the path `Menus/Sidebar/hammerHit` and that `Menu` holds
no sidebar.
Not tested in Studio: the ring itself on the Hammer, Market and Wheel
tabs, and where it sits on a phone or a notched screen.

### AUTO threshold: the commonest 80% of finds

Requests: "halve the auto threshold" (done, then "never mind, revert the
auto threshold change", reverted), then "make it 80% of finds instead".

- `Config.AUTO_SHARE` goes from 0.9 to 0.8. AUTO now hammers nails up to
  the material that the commonest 80% of a hammer's finds lie under
  (`Run.autoCap`), instead of 90%.
- What it does to reach (measured with `Run.autoCap`'s roll):

  | Hammer | Luck | Before (90%) | Now (80%) |
  |---|---|---|---|
  | Rusty (starter) | 1 | Steel, 1 in 10 | Brick, 1 in 5 |
  | Aether | 410 | Cloudstone, 1 in 4,100 | Meteorite Iron, 1 in 2,000 |
  | Celestial | 590 | Lanternwood, 1 in 5,800 | Basilisk Hide, 1 in 2,900 |
  | Nebula | 1,400 | Lavacrystal, 1 in 14,000 | Peacock Plume, 1 in 6,800 |

  Reach is about half what it was for every hammer.
- Auto Reach potions still double the reach on top of this.
- The tutorial's AUTO step moves on when AUTO is switched on, so it does
  not depend on the reach. The gameplay trailer shows the AUTO button's
  "up to 1 in N", so its HUD layers were rendered again at 80% (see the
  trailer section).

**Checks run:** `lune run tests/run`: 4673 passed, 0 failed (the AUTO
spec reads the share from Config); `stylua --check src tests` OK;
`rojo build` OK, and the place file holds `AUTO_SHARE = 0.8`.
Not tested in Studio: how AUTO feels at the new reach in play.

### Gameplay trailer (video thumbnail)

Requests: "make a video showing the main gameplay of the game. make it
snappy and concise, showing the hammering mechanic first, with flashy
transitions. reference other roblox game thumbnail videos for reference"
and "remember to make the video accurate to roblox, using the icons
already in game and the future shading at max graphics roblox uses".

- The video: `trailer.mp4`, 19.5 s, 1920 x 1080, 30 fps, H.264 (yuv420p),
  no sound, 20 MB. *call*: sent to you, not committed; it is seven
  times the size of the largest file in the repository, and the tools
  below rebuild it. Roblox takes video thumbnails of up to 30 s of real gameplay,
  with light editing and few words on screen; no calls to action, no
  speech, no music with lyrics
  ([thumbnail rules](https://create.roblox.com/docs/production/publishing/thumbnails)).
- The shots, hammering first:
  1. open (3.5 s): three Perfects drive an oak nail, the block bursts, a
     Gold block drops in.
  2. gold, amethyst, emerald (1.3 s each): each last blow, the burst and
     the next, rarer block landing, with the rarity banner for each find.
  3. forge (2.4 s): the Hammer page. The pointer presses Auto Add (the
     slots fill with Diamond, Sapphire and Diamond), then Combine.
  4. new (2.45 s): the new hammer on Diamond; a Mythic drops in.
  5. wheel (1.8 s): the Daily Wheel spins and lands on a prize.
  6. divine (2.95 s): the Mythic's last blow in slow motion, the burst, a
     Divine block lands.
  7. end (2.5 s): the game's icon and name.
- How it is made: offline, from the game's own code, meshes and maps,
  not captured in Roblox. The bench frames are drawn as Technology Future
  at the highest graphics draws them (the place's own Lighting, the sun
  where Studio measured it, the key spot, shadows, depth of field), with
  the swing, smear, impact effects, camera punch and shake timed by the
  client's constants (`tools/promo/trailer`: stage, court, scene, play,
  fx, shoot, cut, edit). The HUD and the menu shots are the client's own
  GUI code laid out by a scratch UI harness and drawn by its renderer, so
  every icon is the game's. That harness is not in the repo; the README's
  "Gameplay trailer" section says so.
- The HUD's LUCK pill and AUTO's "up to 1 in N" are the client's own
  numbers for the hammer in each take: the Granite/Oak/Amethyst hammer
  before the forge (LUCK x2.4, up to 1 in 11) and the forged
  Diamond/Sapphire/Diamond one after it (LUCK x8.9, up to 1 in 43), at
  the 80% AUTO threshold. The first cut used the old hammer's HUD all the
  way through, and numbers from the 90% threshold.
- *call*: no audio at all. The rules forbid speech and music with
  lyrics, and a silent clip needs no music cleared.
- *call*: four short captions in the game's display lettering ("Time
  every strike", "Break rarer slabs", "Forge stronger hammers", "Daily
  wheel"), sprung in like the judgement. The forge's sits under the
  Combine button; at the top it ran into the hammer's name. Fredoka
  One's file here is broken, so the words are Fredoka at weight 600, as the UI renderer
  draws it.
- *call*: cuts between bench shots are a short white flash with a zoom
  that settles; the menus come and go with a whip pan; the end card fades
  in. The wheel shot jumps from the start of the spin to its win, hidden
  under a flash.
- *call*: a desktop pointer is drawn on the menu shots so the presses
  read; it is not part of the game's GUI.
- *call*: the forge shot presses Auto Add, then Combine, and the part
  pictures change to the materials added (Diamond, Sapphire, Diamond).
- *call*: the Divine find at the end is Halo Nebula (1 in 24,800,000),
  after Supernova (Mythic, 1 in 510,000).
- *call*: Roblox has no motion blur, so the swing shows only the game's own
  smear copies.
- *call*: the slow motion on the Divine blow plays real in-between moments
  of the take (posed and drawn), not blended frames.
- *call*: the combo's "Combo Up" chevrons beside the count are left out;
  the count, its pop and the judgement word are the game's.

**Checks run:** every planned bench frame rendered (386, three workers);
the menu clips redrawn with the right hammer card; test frames looked at
for every cut (the whips into and out of the forge, Auto Add and Combine
under the pointer, the wheel's spin, flash and win, the cut into the
Divine blow, the Halo Nebula banner, the end card). Two `edit.py` bugs
fixed on the way: a whip asked for a bench frame between the rendered
ones (now the nearest rendered one), and the end card's lettering was
not given its time. The encode: `ffprobe` reads H.264, yuv420p,
1920 x 1080, 30/1 fps, 585 frames, 19.5 s, no audio stream; seven frames
across it pulled back out and looked at. `python3 -m py_compile` on the
eight scripts OK.
Not tested in Studio: the trailer is not a capture of the game running in
Roblox, so it can differ from it in small ways (exact Future lighting,
shadow softness, particle counts). For an upload that must be strictly
"authentic gameplay", record the same moments in Studio at graphics level
10.

### Auto Reach potions last twice as long

Request: "double the time of all auto reach potions".

- Every Auto Reach tier lasts twice as long; the strength stays x2 AUTO
  reach (`Config.POTION_KINDS`, kind `reach`):

  | Tier | Before | Now |
  |---|---|---|
  | Common | 2 min | 4 min |
  | Uncommon | 3 min | 6 min |
  | Rare | 5 min | 10 min |
  | Epic | 8 min | 16 min |
  | Legendary | 12 min | 24 min |
  | Mythic | 20 min | 40 min |

- The wheel's Auto Reach slice and the Forger's Bundle's one are Epic, so
  they now give 16 minutes; every label (market, wheel, potions page,
  hover chips) reads the time from the table. The Long Brews pass still
  stretches it by 1.5x on top. Prices and how often the market stocks it
  are unchanged.
- The gameplay trailer's wheel shot was drawn before this, so its prize
  list still said "8 min" for Auto Reach (small text, under a second on
  screen). The wheel shot has since been cut (see "Trailer: no daily
  wheel, no end card").

**Checks run:** `lune run tests/run`: 4673 passed, 0 failed (the Auto
Reach specs now expect 4 and 40 minutes and the new labels);
`stylua --check src tests` OK; `rojo build` OK.
Not tested in Studio: the new times on the market and wheel pages.

### Trailer: no daily wheel, no end card

Requests: "remove the daily wheel part, and for the ending part with the
icon and name", then "for the video".

- *call*: read as removing both from the gameplay trailer: the Daily Wheel
  shot (1.8 s) and the end card with the game's icon and name (2.5 s).
- The video is now 15.2 s (456 frames; was 19.5 s), still 1920 x 1080,
  30 fps, H.264, no sound. The shots: open, gold, amethyst, emerald,
  forge, new, divine.
- The cut from the new hammer on Diamond into the Divine blow is now a
  white flash, like the other cuts between bench shots (it was a whip pan
  into the wheel). The "Daily wheel" caption is gone with its shot.
- *call*: no fade-out. The video stops on the Divine block (Halo Nebula,
  1 in 24,800,000) with its banner up and the hammer raised.
- `edit.py` no longer takes the icon (`edit.py <vid> <fonts> <out.mp4>`);
  `cut.py` no longer plans the still behind the wheel and end card. The
  README's commands match.
- The Auto Reach "8 min" on the wheel's prize list (see "Auto Reach
  potions last twice as long") is gone with the wheel shot.
- *call*: the new MP4 is sent to you, not committed, like the first.

**Checks run:** the new timeline printed and every bench frame it needs
found among the ones already rendered (385, none missing); ten test
frames looked at (the whip out of the forge, the new flash cut into the
Divine blow, the last frame); `ffprobe` on the encode reads H.264,
yuv420p, 1920 x 1080, 30/1 fps, 456 frames, 15.2 s, 17 MB, no audio
stream; six frames across it pulled back out and looked at;
`python3 -m py_compile` on `cut.py` and `edit.py` OK.
Not tested in Studio: like the first cut, the video is rendered offline,
not captured in Roblox.

### Power: commoner slabs break in fewer hits, down to one

Request: "buff power's effectiveness, but only scaling based on how common
the slab is compared to the player's power, such that common slabs get
broken in one hit".

- Before: a slab commoner than the hammer's power (the rarity its head's
  power stands at) never took fewer than 8 perfect hits with no combo, or
  3 with a full combo, however common it was (`Config.EASE_MIN_STRIKES`).
- Now (`Run.ease`, `Config.ONE_HIT_DECADES = 1.5`): the commoner the slab
  is than the power, the deeper each hit goes. With no combo, the perfect
  hits fall evenly in log terms from what a slab of the power's own rarity
  takes (about 12) to one at 1.5 decades commoner (about 32 times
  commoner). Anything commoner still also breaks in one hit. A strong hammer (power at 1 in 100,000):

  | Slab | Commoner than the power | Hits before | Hits now |
  |---|---|---|---|
  | Soulsteel (1 in 100,000) | as rare | 13 | 13 |
  | Oracle Stone (1 in 55,000) | 0.26 decades | 11 | 8 |
  | Everfrost (1 in 31,000) | 0.51 | 9 | 6 |
  | Mana Crystal (1 in 17,000) | 0.77 | 8 | 4 |
  | Opal (1 in 10,000) | 1 | 8 | 3 |
  | Cursed Stone (1 in 5,300) | 1.28 | 8 | 2 |
  | Tourmaline (1 in 3,000) and commoner | 1.5+ | 8 | 1 |

- Only commoner slabs change. A slab as rare as the power or rarer takes
  exactly what it did. A hit is never weaker than before: where the hammer's strength alone would go deeper, it does.
- Good and Off hits still drive 0.6 and 0.25 of a perfect one, so a
  one-hit slab hit Good takes two. A combo still multiplies each hit.
- *call*: one hit at 1.5 decades commoner. At 2 decades, a hammer whose power is
  around 1 in 100 would still need two hits on every slab, so "common slabs in one hit" would not
  show until much later. At 1 decade, almost nothing short of the
  power's own band would take more than one hit.
- *call*: the curve starts from what a slab of the power's own rarity
  takes, so there is no jump at the power's rarity: just commoner costs
  just fewer hits.
- *call*: a Power potion raises the hammer's strength, so it lowers the
  hits on commoner slabs too. The point where slabs become one-hit stays
  at the head's own power rarity (as the rarer-slab penalty already did).
- What a player sees, averaged over what their luck finds (perfect hits,
  no combo; full combo in brackets), with all three parts from one
  material:

  | Hammer | Average hits before | Now | One-hit finds |
  |---|---|---|---|
  | Starter | 14.9 (5.6) | 13.0 (4.9) | 0% |
  | Steel (1 in 10) | 12.2 (4.3) | 6.6 (2.8) | 0% |
  | Mosswood (1 in 96) | 9.7 (3.4) | 2.6 (1.3) | 45% |
  | Topaz (1 in 1,000) | 8.2 (3.1) | 1.6 (1.1) | 77% |
  | Opal (1 in 10,000) | 8.1 (3.0) | 1.3 (1.1) | 90% |
  | Soulsteel (1 in 100,000) | 8.0 (3.0) | 1.1 (1.0) | 95% |

  From the mid game on, finds come several times as fast, at the bench and under AUTO,
  so progression speeds up by about as much. Earlier
  balance notes in this file assumed the old 8-hit floor.
- *call*: the Sledge potion (every AUTO strike drives its nail home) is
  left as it is. It now matters less, because most of what AUTO strikes is already one hit
  for a mid-game hammer; it still helps on slabs within 1.5 decades of
  the power.

**Checks run:** `lune run tests/run`: 4673 passed, 0 failed. The specs for
the old 8-hit floor are replaced by ones for the new curve:
- untouched at the power's own rarity and rarer;
- just commoner costs what the power's own rarity does;
- the hits fall the commoner the slab, halfway in log terms at half of
  ONE_HIT_DECADES;
- one hit from ONE_HIT_DECADES on, never weaker than the strength alone;
- the starter still takes several hits on the commonest slab.

The rarer-slab spec now compares against the same strike with its power as
rare as the nail. The tables above come from a scratch probe that runs the
game's own `Run.strikesLeft`. `stylua --check src tests` OK; `rojo build`
OK.
Not tested in Studio: how the faster breaks feel at the bench, and the
next slab's drop-in keeping up with one-hit breaks.

### Luck: a luck socket finds something rarer than itself about 5% of the time

Request: "buff luck more, so that you get rarer materials than what your
socket is about 5% of the time".

- Before: a hammer's luck (`Config.hammerLuck`) was its socket's rarity
  divided by the nails it took on average to turn up something that rare.
  Those nails grew with rarity: 8 at 1 in 10, 86 at 1 in 1,300, 163 at
  1 in 9,500 and over 2,000 at 1 in 98M (measured, table below). So the
  rarer the socket, the less often it found anything rarer than itself:
  3.4% at 1 in 91, 0.6% at 1 in 9,500, 0.05% at the top.
- Now (`Config.LUCK_RARER_SHARE = 0.05`): those nails never go above
  1 / 0.05 = 20. From about 1 in 45 up, a luck socket finds something
  rarer than itself one nail in 20. Measured with the game's own
  `Materials.odds` over every luck-specialist material from 1 in 50 up
  (221 sockets): 4.6% to 5.2%, 4.9% on average.

  | Socket | Luck before | Luck now | Rarer than the socket, before | Now | Nails per rarer find, before | Now |
  |---|---|---|---|---|---|---|
  | Birch (1 in 9) | ×1.1 | ×1.1 | 11% | 11% | 9 | 9 |
  | Silver (1 in 30) | ×1.86 | ×1.9 | 5.9% | 6.1% | 17 | 16 |
  | Skyfall Pebble (1 in 91) | ×3.2 | ×4.5 | 3.4% | 4.7% | 30 | 21 |
  | Water Crystal (1 in 1,300) | ×16 | ×65 | 1.2% | 4.8% | 86 | 21 |
  | Pallasite (1 in 9,500) | ×59 | ×480 | 0.61% | 5.0% | 163 | 20 |
  | Yesterwood (1 in 103,000) | ×311 | ×5,200 | 0.29% | 4.8% | 347 | 21 |
  | Craterwood (1 in 1.03M) | ×1,640 | ×52,000 | 0.16% | 5.0% | 641 | 20 |
  | Bellbronze (1 in 10.3M) | ×8,940 | ×520,000 | 0.09% | 5.0% | 1,163 | 20 |
  | Omniverse Heart (1 in 98M) | ×48,300 | ×4.9M | 0.05% | 4.9% | 2,051 | 20 |

- *call*: luck only goes up. The cap is `min(old nails, 20)`, so sockets
  commoner than about 1 in 45, which already found rarer more often than
  5% (Birch 11%), keep what they had rather than being cut to 5%.
- *call*: a socket of a material that isn't a luck specialist still gives
  half the bonus (`Config.PART_OFF`), so it finds rarer about 2.5% of the
  time. The 5% is for a luck socket, the slot's own specialty.
- *call*: potions, VIP (×1.2) and Blessing still multiply on top, so with
  them the share goes above 5%.
- Pity and AUTO follow luck, so they changed too:
  - Pity (`Config.PITY`) owes a rarer nail after `stretch` times a
    socket's own wait. That wait is now 20 nails or less, so a 1 in
    10,000 socket is owed one after about 52 nails (was about 440), a
    1 in 100,000 one after about 61 (was about a thousand), the top
    socket after about 81. Birch stays at 14.
  - AUTO still breaks the commonest 80% of finds by itself. With luck at
    a twentieth of the socket's rarity, that now reaches materials about
    a quarter as rare as a luck socket (Pallasite: up to about 1 in 2,400,
    was 1 in 295).
- *call*: luck from 100,000 up now shows short (`Format.short`): ×520K,
  ×4.9M, instead of ×520,000. The pill at the bottom right scales its
  text to fit, so the long form would have shrunk the whole pill's text.
  Below 100,000 it reads as before (×1.9, ×65, ×5,200).
- This is a large speed-up at the rare end, on top of the power buff above
  (commoner slabs break in fewer hits): a late socket used to wait hundreds
  to thousands of nails for anything rarer than itself and now waits about
  20. Earlier progression notes in this file assumed the old luck.

**Checks run:** `lune run tests/run`: 4675 passed, 0 failed. The spec
"takes longer to climb the rarer the hammer" (which this request
overrides) is replaced by three:
- about 8 nails at 1 in 10, never more than 20, and 20 from 1 in 100 to
  1 in 100M;
- never less luck than the old formula, and more than 30 times it at
  1 in a million;
- every luck specialist from 1 in 50 up finds rarer than itself between
  4% and 5.5% of the time (over 100 sockets).

`Format.times` specs cover the short form (×100K, ×520K, ×1M, ×4.9M,
×12.3M, ×1.5B) and the edges at 99,999. The table comes from a scratch
probe that runs the game's own `Materials.odds` and `Pity.limit`.
`stylua --check src tests` OK; `rojo build` OK.
Not tested in Studio: how fast progression feels with the higher luck,
and how the short luck reads in the pill.

### Fix: fire materials (Flame Crystal and others) flickering

Request: "same materials, like the flame crystals, seem to flicker".

Not seen here (there's no Studio here). Reading the code, two things change
from frame to frame on a Flame Crystal slab, and both are now gone:

- **The fire glow fluttered on purpose.** `MaterialLive.level` drove the
  "flame" pulse of 40 fire-type materials (fire, flame, lava, magma, ember,
  sun, plasma, supernova…) with three quick waves, up to about 2 a second.
  These moved the glow film and the light it casts on the bench by about a
  third. It changed direction about 185 times a minute and jumped up to
  0.07 between two of `LiveLook`'s redraws, which looks like a flicker.
  Now a fire glow swells slowly and a little unevenly: two slow waves,
  one at the material's own period (3–6 s) and one at about 1.6 times
  that. It keeps about the same middle (0.85, was 0.82) and changes by at
  most 0.013 per redraw.

  | Material | Light on the bench, before → now | Direction changes a minute | Biggest jump per redraw |
  |---|---|---|---|
  | Flame Crystal | 0.39–0.60 → 0.42–0.60 | 182 → 38 | 0.072 → 0.013 |
  | Magma | 0.38–0.59 → 0.41–0.59 | 191 → 26 | 0.071 → 0.008 |
  | Supernova | 0.46–0.72 → 0.50–0.72 | 186 → 39 | 0.071 → 0.013 |

- **A glow film over a see-through slab.** The glow is a Neon copy of the
  part, a little larger and in the same place (`LiveShell`). Over a
  see-through part (Flame Crystal is a crystal, 24% clear), that is two
  see-through parts with one centre. Roblox sorts see-through parts as
  whole parts, so it may draw them in either order from frame to frame,
  and the glow can blink on and off (the same family of problem as the
  earlier see-through fixes). `MaterialLive.film` now says which parts
  get a film: glowing ones, but not see-through ones. `LiveLook.shell`
  follows it, for slabs, hammer parts and menu previews.
- *call*: fire glows keep moving, just slowly, instead of standing still,
  so they still read as fire.
- *call*: the 89 materials that glow and are see-through lose their glow
  film. They keep the light they cast on what's round them, which shows
  through the slab. In the menus, where there is no light, they show
  without a glow.

**Checks run:** `lune run tests/run`: 4677 passed, 0 failed. Two new
specs, written first and failing before the fix:
- no glow changes by more than 0.02 between two 20-a-second redraws (the
  old fire flutter jumped 0.03 to 0.07);
- no see-through material gets a glow film, every other glowing one does,
  and Flame Crystal glows but has no film.

The table comes from a scratch probe over `MaterialLive.level`, before and
after. `stylua --check src tests` OK; `rojo build` OK.
Not tested in Studio: whether the flicker is gone on Flame Crystal and the
other fire materials, and how the see-through glowing slabs look without
their film.

### Luck: 5% rarer finds only up to 1 in 500,000, then less

Request: "the 5% luck buff should stop at around 500k. it drops to around
3% at 1m, and then falls more after 1m".

- `Config.luckShare(chance)` is now the share of nails on which a luck
  socket finds something at least as rare as itself. It is 5%
  (`LUCK_RARER_SHARE`) up to 1 in 500,000 (`LUCK_SHARE_KNEE`), 3% at 1 in
  a million (`LUCK_SHARE_MILLION`), and falls on at that same rate: about
  5.5 times less per decade, so 0.55% at 1 in 10 million and 0.1% at
  1 in 100 million. `Config.hammerLuck` caps a socket's wait at
  1 / luckShare nails instead of a flat 20.
- Measured with the game's own `Materials.odds` (luck sockets, nothing
  else on):

  | Socket | Luck, last version → now | Finds rarer than itself, last version → now | Nails per rarer find | Pity after |
  |---|---|---|---|---|
  | Yesterwood (1 in 103,000) | ×5,200 → same | 4.8% → same | 21 | 61 |
  | Magus Sapphire (1 in 460,000) | ×23,000 → same | 4.9% → same | 20 | 65 |
  | Sunspot Stone (1 in 710,000) | ×35,500 → ×27,000 | about 5% → 3.7% | 27 | 88 |
  | Craterwood (1 in 1.03M) | ×52,000 → ×30,000 | 5.0% → 2.9% | 35 | 116 |
  | White Dwarf (1 in 2.03M) | ×101,000 → ×36,000 | about 5% → 1.8% | 57 | 195 |
  | Ghostflame (1 in 4.6M) | ×230,000 → ×45,000 | about 5% → 0.97% | 103 | 363 |
  | Bellbronze (1 in 10.3M) | ×520,000 → ×55,000 | 5.0% → 0.53% | 189 | 690 |
  | Omniverse Heart (1 in 98M) | ×4.9M → ×100,000 | 4.9% → 0.10% | 990 | about 4,000 |

  Every luck socket up to 1 in 500,000 still finds rarer 4.5% to 5.2% of
  the time; those between 1 in 800,000 and 1 in 1.25 million find rarer
  2.5% to 3.4% of the time.
- *call*: past 1 in a million it keeps falling at the rate of the 5% → 3%
  drop (5/3 every 0.3 decades, about 5.5 times a decade). It is still
  never below what luck was before the 5% buff (0.05% at the top then,
  0.10% now).
- *call*: the drop starts smoothly at 1 in 500,000 (no step): 4.8% at
  1 in 510,000, 3.7% at 1 in 710,000.
- Pity follows luck, so past 1 in 500,000 it comes later: about 116 nails
  at 1 in a million, about 4,000 at the top (it was 81).
- The rarest material in play is Origin Point, 1 in 99 million (Titan
  Obsidian, 1 in 100 million, is a boss material and bosses are off).

**Checks run:** `lune run tests/run`: 4678 passed, 0 failed. The specs
were changed first and failed before the change:
- 20 nails from 1 in 100 to 1 in 500,000;
- `luckShare` 5% at 1 in 500,000, 3% at 1 in a million, falling at the
  same rate per decade past it, never rising;
- every luck socket up to 1 in 500,000 finds rarer 4% to 5.5% of the
  time, those around 1 in a million 2.2% to 3.6%, every one from 1 in
  2 million under 3%, every one from 1 in 10 million under 1%;
- never less luck than before the 5% buff.

The table comes from a scratch probe over `Materials.odds` and
`Pity.limit`. `stylua --check src tests` OK; `rojo build` OK.
Not tested in Studio: how the late game feels with the lower luck past
1 in 500,000.

### Rarity: materials past 1 in a million spread evenly up to 1 in 400 million

Request: "could you spread out the materials more in terms of rarity? so
that you get up to 1 in 400m"

- The 366 materials in play from 1 in a million up used to fit between
  1 in a million and 1 in 99 million (Origin Point), with uneven steps:
  from 0.4% to 2.4% rarer than the one before. They now reach Origin
  Point at exactly 1 in 400 million, each one about 1.65% rarer than the
  one before it, which puts about 70 materials in every half decade.

  | Chance band | Materials before | Now |
  |---|---|---|
  | 1 in 1M – 2M | 50 | 42 |
  | 2M – 5M | 68 | 56 |
  | 5M – 10M | 52 | 42 |
  | 10M – 20M | 59 | 42 |
  | 20M – 50M | 78 | 56 |
  | 50M – 100M | 59 | 43 |
  | 100M – 200M | 0 | 42 |
  | 200M – 400M | 0 | 43 |
- Examples, old → new:

  | Material | Was | Now |
  |---|---|---|
  | Moondust | 1 in 1.01M | 1 in 1.02M |
  | Craterwood | 1 in 1.03M | 1 in 1.05M |
  | White Dwarf | 1 in 2.03M | 1 in 2.34M |
  | Ghostflame | 1 in 4.6M | 1 in 6.26M |
  | Bellbronze | 1 in 10.3M | 1 in 17M |
  | Last Tree Left | 1 in 94M | 1 in 369M |
  | Omniverse Heart | 1 in 98M | 1 in 394M |
  | Origin Point | 1 in 99M | 1 in 400M |

- *call*: everything commoner than 1 in a million is unchanged. The bunching
  was only above a million, and the early game was tuned last round.
- *call*: the new chances are rounded to 3 significant figures (1,050,000;
  369,000,000) so they read cleanly in the menus. The order is unchanged.
- *call*: the five boss materials moved with their neighbours: Golem Stone
  1 in 3M, Guardian Iron 1 in 6.98M, Serpent Crystal 1 in 16.3M, Dragon
  Scale 1 in 59.6M. Titan Obsidian goes from 1 in 100M to 1 in 500M, so it
  stays rarer than anything in play. Bosses are still off.
- *call*: the four rarities above Mythic moved with the materials so that
  no material changes rarity: Cosmic now ends at 3.75 million (was 3),
  Ethereal at 16.3 million (was 10), Divine at 77 million (was 30), and
  Transcendent is everything past that. They hold 80, 90, 95 and 101
  materials (Mythic 75).
- *call*: `CONTROL_MAX` goes from 1.6 to 1.65. The rarest control handle
  now reaches about x1.62, so the old cap would have clipped it.
- Unchanged: the luck curve per decade (`luckShare`: 5% to 1 in 500,000,
  3% at a million, about 5.5 times less each decade past it; 0.036% at
  1 in 400 million), pity's rule, coins per break (`Market.pay`: 27,595 at
  1 in 400 million), and `MaterialLive` (every material from 1 in 100
  million up shows its rarest look).
- Leaderboard: a Best Material score saved before this change no longer
  matches its material's new chance. The board already falls back to
  showing the score's rarity in that case, so old scores still show, just
  without the material name, until that player finds something new.
- What it does to the late game (luck sockets only, from the game's own
  `Materials.odds` and `Pity.limit`):

  | Socket | Luck | Finds rarer than itself | Nails per rarer find | Pity after |
  |---|---|---|---|---|
  | Craterwood (1 in 1.05M) | ×30,000 | 2.8% | 36 | 118 |
  | White Dwarf (1 in 2.34M) | ×38,000 | 1.6% | 63 | 215 |
  | Ghostflame (1 in 6.26M) | ×49,000 | 0.77% | 130 | 464 |
  | Bellbronze (1 in 17M) | ×63,000 | 0.36% | 275 | 1,023 |
  | Omniverse Heart (1 in 394M) | ×140,000 | 0.035% | 2,857 | 11,429 |

  Origin Point is the rarest, so it has no pity.
- How long the climb now takes, from the progression sim (20 players,
  timing spread 50 ms, AUTO and Auto Add on, buying every restock and
  spinning the wheel, no Robux). Medians, playing 2 hours a day with
  potions:

  | First find at least | Before | Now |
  |---|---|---|
  | 1 in a million | 1.9 h | 1.9 h |
  | 1 in 10 million | 4.4 h | 3.9 h |
  | 1 in 90–100 million | 12.8 h | 18.8 h |
  | 1 in 200 million | – | 25.9 h |
  | the top (1 in 390 million or rarer) | 12.8 h (5.7–21) | 35.2 h (22.8–63) |

  90% of the materials found: about 39 h before, 69.5 h now. Nonstop
  without potions the top now takes 42 h (25–76), against 14.6 h before.
  Everything up to about 1 in 10 million takes about as long as before.

**Checks run:** `lune run tests/run`: 4679 passed, 0 failed. Changed and
new specs:
- 690 materials, commonest first, the last in play is Origin Point at
  1 in 400,000,000, Titan Obsidian last at 1 in 500,000,000;
- every material in play from 1 in a million up is 0.8% to 2.5% rarer
  than the one before, there are 365 such steps, and each half decade from
  1 in a million holds 68 to 73 materials;
- the rarity counts above (75, 80, 90, 95, 101).

A scratch script checked that no material changed rarity (0 of 690).
`stylua --check src tests` OK; `rojo build` OK.
Not tested in Studio: how the menus look with 9-digit chances, and how
long the top feels in real play.

### First-person thumbnail: the hammer in the player's hand

Request: "Could you make a thumbnail using the ingame courtyard slab nail
and hammer like  in work, but posed dramatically, and the hammer is in
the player's hand in their pov?"

- New picture `assets/promo/thumbnail_pov.png` (1920 x 1080), drawn by
  the new `tools/promo/pov.py`. The first thumbnail (`thumbnail.png`,
  the smith swinging) stays as it was.
- The moment is a blow, seen through the player's eyes. The smith's teal
  sleeve, rolled cuff and yellow fist reach in from the lower right,
  using `avatar.py`'s sizes and materials. The fist grips the hammer at
  the end of its handle. The hammer's face lands on the nail in an
  amethyst slab on the bench, with the forge, lamps and sky behind.
- Everything in the frame is the game's, as the trailer draws it:
  - the courtyard as the highest graphics show it, with the depth of
    field's far blur;
  - the bench stone, tray, slab, nail and debris heap;
  - the basic hammer in a build's parts, under the place's sun, key spot,
    ambients and sky light, with shadows;
  - the Perfect impact effects: star, twinkles, sparks, spurt, dust,
    splinters, shock ring and flash light;
  - Lighting's bloom and colour correction.
- *call*: the hammer is the trailer's diamond build (diamond head,
  sapphire handle, diamond socket). The starting oak handle was tried
  first and blended into the tray's orange; the blue handle stands
  clear. The slab is amethyst, as on the icon.
- *call*: the moment is 0.04 s after a full-power Perfect that finishes
  the nail, with the nail a bit over half in (depth 0.55).
- *call*: the handle rises only 6° from the head to the fist, so the face
  sits flat on the nail. The fist covers the handle's end knob, so
  nothing pokes out behind it.
- *call*: the sleeve is longer than an avatar's arm and runs off the
  bottom-right corner, as first-person arms do in games. At a Roblox
  arm's real 2 studs, the fist would sit outside the frame.
- *call*: the field of view is 52° (the bench camera's is 48.7°), not
  Roblox's default 70°. At 70° the hammer was small in the frame. The
  picture is turned 9° clockwise, so the arm and handle rise toward the
  head.
- *call*: the star is drawn at 0.9 of the game's size and placed just
  past the nail as seen from this camera. The game places it past the
  nail as seen from the bench camera.
- *call*: no smear copies. In a still, the game's see-through copies of
  the swing looked like glass blocks over the head.
- *call*: no text, no HUD and no ink outlines, unlike the first
  thumbnail, so the picture reads as the game itself.
- Trailer tools: `stage.py` has a `LOOK` point beside `EYE`, and
  `court.py`, `scene.py` and `fx.py` aim the camera by it, so another
  still can use another camera. The trailer's own camera still looks
  straight down the bench, so its frames don't change.
- `court.py` no longer fails when a camera sees no sky.
- `tools/promo/README.md` has a section on `pov.py` with its command.
- Not uploaded: the picture still has to be added to the experience's
  thumbnails on the Creator Dashboard.

**Checks run:**
- `python3 -m py_compile` passes on `pov.py`.
- A numeric check of the trailer's default camera: its projection and
  pixel rays match the old fixed-direction code exactly (largest
  difference 0.0).
- Thirteen 640 x 360 test renders were looked at, across grip, arm angle,
  camera position, field of view and hammer.
- The final 1920 x 1080 picture was looked at whole and in two 1:1 crops
  (the strike and the fist). The sleeve has no holes where it is cut at
  the camera, and the turned corners show no mirrored edges.

Not tested in Studio: the picture is rendered offline (an estimate of
Future lighting), not captured in Roblox.


### First-person thumbnail without the hand

Request: "make a version without the sleeve and hand in view, just the
hammer"

- New picture `assets/promo/thumbnail_pov_nohand.png` (1920 x 1080). It
  is the first-person thumbnail's blow, from the same eye, with the
  sleeve, cuff and fist left out. `thumbnail_pov.png` stays as it was.
- `tools/promo/pov.py` takes a new `nohand` word after its folders.
  Without it, the script draws the arm as before.
- *call*: the camera, pose, moment, hammer, slab, effects and the 9°
  turn are all kept, so the two pictures match apart from the arm. With
  the fist gone, the whole hammer shows, from its face on the nail to
  the end knob near the eye. The bench hammer has no hand in the game
  either.
- `tools/promo/README.md` gives the command for this version.

**Checks run:**
- A 640 x 360 test render, then the 1920 x 1080 picture, looked at whole
  and in a 1:1 crop of the knob, where the fist used to be. The knob is
  whole, with nothing cut off.
- `python3 -m py_compile` passes on `pov.py`.

Not tested in Studio: the picture is rendered offline (an estimate of
Future lighting), not captured in Roblox. Not uploaded to the
experience.

### Path-traced hammer-only thumbnail

Request: "polish it further , detail it more,  just for this scene,
render it like a professional render"

- New picture `assets/promo/thumbnail_pov_pro.png` (1920 x 1080): the
  hammer-only blow from the same eye, path-traced. `thumbnail_pov.png`
  and `thumbnail_pov_nohand.png` stay as they were.
- New `tools/promo/pov_pro.py` exports the scene (the same courtyard,
  bench, tray, amethyst slab, nail, debris heap and diamond hammer, with
  their colour, normal, roughness, metalness and glow maps) and finishes
  the render. New `tools/promo/pov_cycles.py` runs inside Blender's Python
  module and renders it with Cycles.
- *call*: Blender's Cycles path tracer. The trailer's rasteriser lights
  each surface once; Cycles lets light bounce off the wood and stone,
  gives soft sun and spot shadows, contact shadows under the hammer and
  chips, and real reflections. It runs offline from `pip install bpy`.
- *call*: lights fall off as Roblox's do. A light node cancels the
  square law and puts in `(1 - (d / range)^2)^2`, so the forge and
  lanterns are as bright on the nearby stone as in the game. The fire
  and lamp glass glow, but they do not light the yard themselves: the
  game's lights do that. The sun's disc is 1.5° across, for soft edges.
- *call*, detail for this picture only (nothing in the game changes):
  - rounded edges in the shading (Cycles' bevel) on the hammer, nail,
    slab, tray, bench stone and the courtyard, so edges catch the light;
  - relief from the slab's and hammer's normal maps, and a bump from the
    courtyard's painted atlas;
  - a clear coat on the polished amethyst and a lighter one on the
    hammer;
  - 26 amethyst chips knocked off by the blow, in the air round the
    nail, and 20 lying on the slab;
  - a lens focused on the nail head, the knob near the eye a touch soft.
- *call*: no dust in the air. A first full render had 70 motes between
  the eye and the forge; at this size they read as white specks on the
  lens, so they came out.
- *call*: the game's look stays. The courtyard keeps its haze and the
  game's depth-of-field blur past the bench, the painted sky stays clear,
  the game's impact effects (star, Perfect twinkles, ring, sparks, grit)
  go on over the render against its depth, then the trailer's bloom and
  grade, a light vignette and grain, and pov.py's 9° turn. Exposure is
  0.9, because the bounced light lifts the picture over the game's frame.
- *call*: Blender 5.3 no longer writes the Position pass to the EXR, so
  a second one-sample render with an override material that outputs each
  surface's position gives the depth for the haze, the blur and the
  effects.
- `pov.py` gained `setup()`, which sets the camera and builds the
  courtyard render; its own pictures are unchanged.
- `tools/promo/README.md` gives the setup and the command.

**Checks run:**
- Two 640 x 360 test renders, measured region by region against
  `thumbnail_pov_nohand.png`. The first was too hot round the forge and
  lanterns (the square law, and the fire lighting the yard twice), which
  led to the Roblox falloff and the glow parts that light nothing.
- The full 1920 x 1080 render (256 samples, denoised, 38 minutes), looked
  at whole and in 1:1 crops of the head and nail, the knob, the forge,
  the tray front and the sky. The first full render had the motes; the
  final one has none (open sky: 32 speck pixels before, 0 after).
- `pov.py small nohand` after the `setup()` refactor gives a picture
  identical, pixel for pixel, to the one from before it.
- `python3 -m py_compile` passes on `pov.py`, `pov_pro.py` and (with
  Blender's Python) `pov_cycles.py`. `stylua --check src tests` passes;
  no game code changed, so the specs were not run.

Not tested in Studio: the picture is rendered offline, not captured in
Roblox, and it shows more than the game draws (bounced light, chips,
the lens). Not uploaded to the experience.

### Thumbnail post-processing: haze, embers, grade and lens

Request: "add after effects, more post processing, filters, fog, and
everything possible to make it as polished as possible for the thumbnail"

- `assets/promo/thumbnail_pov_pro.png` is replaced by the finished
  version (1920 x 1080). The clean render before this pass is in the
  previous commit (ad3f0c2).
- New `tools/promo/pov_post.py` holds every finishing step. `pov_pro.py`
  calls it after rendering, and it can also re-finish the kept render on
  its own in about ten seconds, so settings can change without a
  45-minute render.
- *call*: the fog is real volumetric haze, path-traced. `pov_cycles.py`
  gained a "fog" mode. It renders the haze alone at half size: 0.02 per
  stud on the ground, thinning by e every 10 studs up, inside a box round
  the courtyard. Every surface is black, so it only hides and shades.
  There is one picture per light group (sun, key, forge, lanterns), so
  each group's share can be set afterwards. The haze is lit with the
  scene's own shadows: the forge's glow has the posts' shadows through
  it, and the air under the roofs is darker than the sunlit yard.
  - Blender 5 writes no light-group passes into a still, so each group is
    its own render with the other lights off.
  - A world volume stretches to the sun and swallows its light, so the
    haze is a box instead.
  - The pass takes about 6 minutes.
- *call*: how the haze goes on (`pov_post.py`):
  - it dims each pixel by the haze between the eye and the surface,
    worked out exactly for the falling density;
  - it adds the scattered light, scaled up to full size with each
    surface's depth, so the haze behind the hammer does not halo its
    edges;
  - the haze is 0.4 as thick as the rendered one;
  - the forge and lanterns count for more than the sun (2.2 and 1.8 to
    0.7), for warm pools of light over a flat milky veil;
  - the painted sky takes only 6% of the haze, so it stays blue;
  - the game's own Atmosphere is kept as well.
- *call*: 26 embers rise from the forge's mouth, at most 5 studs up, so
  they stay under its roof. Each is drawn as the lens would see it out of
  focus: a soft disc as wide as the game's far blur at its depth, with a
  slightly brighter rim, and the larger ones dimmer. Each one is cut where
  something nearer stands in front. They are not the specks the last
  render dropped: at 1:1 they read as bokeh.
- *call*: the game's far blur, impact effects, bloom and tone curve run
  as before, but kept in floats, not rounded to 8 bits, before the
  photographic pass. After pov.py's 9° turn:
  - clarity (local contrast in the mid tones) and a fine sharpening,
    weighted to what is in focus round the nail;
  - a soft light on the blow and the hammer head;
  - cool shadows and slightly warm highlights;
  - vibrance for the duller colours;
  - halation round the brightest highlights;
  - a touch of chromatic aberration toward the corners (about a pixel);
  - a vignette and a fine, slightly soft grain, heavier in the darks.
- *call*: no anamorphic streaks, star filters, lens dirt or light leaks.
  The streak rule rules out the first two, and the other two read as
  dirt on a small thumbnail. The game's own impact star is the only star.
- Exposure (0.9) moved from `pov_pro.py` to `pov_post.py`, with the rest
  of the finishing settings. Light records in the scene bundle now carry
  their group.
- `tools/promo/README.md` describes the new pass and the re-finish
  command.

**Checks run:**
- The haze pass at quarter size first, each group looked at alone. The
  first try used a world volume, and the sun's share came out black,
  which led to the box. The next looked at uniform fog, which led to the
  thinning with height.
- The full haze pass (192 samples, denoised, 344 s) over the kept
  38-minute render. Four rounds of settings were each looked at whole and
  in 1:1 crops (the forge, the hammer head, the top-right sky and roof)
  against the previous picture:
  - the first haze was milky in the background and cream on the clouds,
    so the haze was thinned and the lamps given more weight;
  - the first embers rose above the roof line, so they were kept lower;
  - halation and the warm highlights were eased.
- Region means in sRGB (old to new):
  - forge (246, 156, 88) to (254, 183, 101);
  - hammer head (214, 174, 191) to (234, 185, 201);
  - sky (44, 159, 235) to (39, 148, 221), with the vignette;
  - cloud (221, 235, 234) to (229, 236, 224);
  - whole picture (160, 104, 105) to (167, 114, 112).
- `pov_pro.py small` end to end with the new code: export, beauty
  render, haze pass through the new command line, and finish, in 170 s.
  Its haze means match the full-size pass to 3 decimals. The committed
  picture is byte-identical to the last test output from the same
  settings.
- `python3 -m py_compile` passes on `pov_pro.py` and `pov_post.py`, and
  (with Blender's Python) on `pov_cycles.py`. `stylua --check src tests`
  passes. No game code changed, so the specs were not run.

Not tested in Studio: the picture is rendered and finished offline, and
it shows more than the game draws (volumetric haze, embers, lens
effects). Not uploaded to the experience.

### Phones: the luck value and AUTO's reach cut off

Request: "Luck dosent show on mobile, and the auto threshold dosent
either, it just says "1 in""

Cause: the 11 pt text floor from the phone pass (1e667c1, "no menu line
under 11 pt") gave every fitted (TextScaled) label a size constraint with
a minimum of 11. On a phone the bench's lines are smaller than one line
of 11 pt needs:

- AUTO's caption box is about 63 x 10 px;
- the luck line is about 63-67 x 15 px.

Held at 11 pt, Roblox wraps the text. It then leaves out every line after
the first that runs past the bottom of the box. So "up to 1 in 2,500"
showed as "up to 1 in", and "LUCK x1,250" showed as "LUCK" without its
value. Short values ("LUCK x2.8", "up to 1 in 14") still fit, which is
why this only shows once luck and AUTO's reach grow.

Measured in the real fonts at 11 px (Chromium, Fredoka One and Roboto
Condensed Bold):

| Text | Width |
|---|---|
| "LUCK x2.8" | 52.7 px |
| "LUCK x1,250" | 63.7 px |
| "LUCK x99,999" | 69.2 px |
| "up to 1 in 2,500" | 71.8 px |
| "up to 1 in 12,000,000" | 96.6 px |
| "1 in 2,500" | 44.9 px |
| "1 in 250,000" | 55.9 px |

Fixes:

- *call*: the floor no longer cuts lines anywhere in the game, not just
  on the bench (`Forge.floorOne`). Each fitted label's text is measured
  at the floor (TextService:GetTextBoundsAsync, in the label's own font,
  wrapped to its width). While it would need more lines than the box
  holds, the minimum is lifted: Roblox draws it smaller, but whole.
  Where the text fits at 11 pt, the floor stays.
  - It is checked again when the text, the font or the box size changes.
  - The box check waits 0.1 s, so a card's hover lift isn't measured
    every frame.
  - A single word wider than its box (one line, nothing to cut) keeps
    the floor and runs a little past the box, as before.
  - Removing the minimum outright was tried first. It took 35 menu
    lines on a phone (33 counts and power lines in the picker, and the
    Materials page's "Handle" and "Socket") down to 7-10 px. Their text
    was never cut, so they keep 11 pt.
- *call*: the bench's luck box keeps at least 0.46 of its computer size
  (`LUCK_MIN_SCALE`). The phone's 0.39 made its line about 63 px wide;
  at 0.46 it is 74 px, so "LUCK x99,999" fits on one line at 11 pt. It
  still grows from the same corner. A computer's is unchanged.
- *call*: on a small AUTO button (a caption line under 13 px; a phone's
  is about 39 px tall), the caption gets a taller line:
  - the word "AUTO": from 44% to 40% of the button's height;
  - the caption: from 24% to 36% of the height, and from 86% to 94% of
    the width.
  Computers keep the old proportions (`fitAuto`).
- *call*: the caption says what fits on its line at 11 pt
  (`Format.reachCaption`), in this order:
  1. "up to 1 in 2,500";
  2. without "up to": "1 in 2,500";
  3. with a short number: "1 in 12M".

  A phone has room for about 13 characters, a computer for about 40, so
  computers still read "up to 1 in ...".
- New spec `tests/specs/Format.spec.luau`: the three forms, and that
  every reach up to 1 in a billion gives a caption of at most 13
  characters that still has its number.

**Checks run:**
- Specs: 4683 passed, 0 failed. `stylua --check src tests` passes.
- The UI emulator (Lune) with a renderer that copies Roblox's rule for
  dropping wrapped lines. Phone, touch, 750 x 390:
  - committed code with "up to 1 in 2,500": the renderer dropped the
    number and showed "up to 1 in", the reported fault;
  - fixed code: the luck at 16 px in a 74 x 16 box, the caption at 13 px
    in a 69 x 15 box;
  - fixed code with "LUCK x99,999" and "1 in 250,000": luck 12 px and
    caption 13 px, each on one line;
  - "LUCK x1,250" with "1 in 2,500", and "LUCK x1.2M" with "1 in 12M":
    no dropped lines.
- 667 x 375: luck 16 px, caption 13 px. 568 x 320: the caption shortens
  to "1 in 14" at 12 px, and the luck is 16 px.
- Committed AUTO and luck layout with the line guard alone, at
  "LUCK x99,999" / "up to 1 in 12,000,000": the guard lifted both
  minimums, and both lines showed whole (no dropped line).
- All 12 screens on a phone (work, hammer, materials, picker, potions,
  market, robux, wheel, stats, board, retry, group): no dropped lines,
  and no text under 11 px, the same as before the change.
- Computer, 1600 x 900: the luck, AUTO and caption render exactly as
  before (33, 47 and 25 px).

Not tested in Studio or on a real phone: the emulator's text widths are
estimates, and the guard's measuring call was stubbed there. Real fonts
were measured in Chromium.

### 200 more materials, up to 1 in 3 billion, and 18 rarities

Requests, in order:
- "make more materials, up to 2b. how many materials would that be?"
- "how many slabs per rarity?"
- "make more rarities in between the materials, make it 200 new slabs instead"
- "make it go for 1 to 3b instead"

Read as: 200 new materials, from just past 1 in 400 million (the rarest
until now, Origin Point) up to 1 in 3 billion, and more rarities so the
top ones aren't 80–100 materials deep.

**The materials** (`tools/add_materials3.py`, run once; `--check` prints
the plan without writing):
- 200 new, 1 in 404,000,000 to 1 in 3,000,000,000. Material *i* is
  1 in 400 million × 7.5^(*i*/200): each about 1% rarer than the one
  before. Rounded to three significant figures as the rest are, four from
  a billion up (at three, two neighbours could round to the same chance).
- *call*: the 690 already in the game keep their chances. Only the band
  past 400 million is new, so nobody's finds move.
- 28 or 29 in each of the seven families (stone, wood, metal, gem,
  organic, elemental, cosmic), alternating through the band so no stretch
  is all one family. Omega Point (cosmic) is last.
- 98 were named and coloured by hand for the band's theme (Afterstone,
  Everbronze, Moon Rabbit Fur, Worldquake Rock, Spare Universe, Omega
  Point...); 102 more by family (Whisperwall, Treehouse Timber, Paladin
  Plate, Owl Eye Topaz, Mermaid Scale, Waterfall Glass, Saturn Ring Ice...).
  Each has an accent (its colour lightened), a specialty (the family's
  least used one) and one or two MaterialFx entries (still off:
  `MaterialFx.ON = false`). Descriptions aren't shown in the game.
- *call*: 28 of the hand-picked colours matched one already in the game;
  each was moved 2 or 3 steps (of 255) off it, so every material keeps a
  shade of its own (BlockLooks.spec). The tool now refuses a taken colour.
- *call*: Titan Obsidian, the boss-only material that sat past the rarest
  (1 in 500 million), moved to 1 in 3,750,000,000 so it stays past it.
  Bosses are still off.

**Rarities**: 18 now (Config.RARITIES).
- Common to Mythic are as they were (a decade each).
- *call*: Cosmic, Ethereal, Divine and Transcendent (80–101 materials
  each) were each split in two, the rarer half a new rarity: Astral,
  Celestial, Exalted, Eternal. Each split falls at the middle material.
- *call*: four new rarities over the 200, 50 each: Primordial, Infinite,
  Absolute, Omnipotent.
- A limit lies halfway (in log) between the last material of one rarity
  and the first of the next, rounded to the fewest significant figures
  that stay between them.
- So some materials changed rarity name (Moon Dust is still Cosmic,
  Pulsar Pine is now Astral), but none changed its chance.

| Rarity | First | Last | Materials | Below |
|---|---|---|---|---|
| Cosmic | Moon Dust (1 in 1,020,000) | Protostar (1 in 1,920,000) | 40 | 1 in 1,940,000 |
| Astral (new) | Pulsar Pine (1 in 1,960,000) | Galactic Core (1 in 3,700,000) | 40 | 1 in 3,750,000 |
| Ethereal | Ghost Birch (1 in 3,770,000) | Mastfire (1 in 7,740,000) | 45 | 1 in 7,800,000 |
| Celestial (new) | Soul Garnet (1 in 7,870,000) | Worldtree Bark (1 in 16,200,000) | 45 | 1 in 16,300,000 |
| Divine | Temple Cedar (1 in 16,400,000) | Nectarwood (1 in 34,900,000) | 47 | 1 in 35,000,000 |
| Exalted (new) | Prophet Stone (1 in 35,500,000) | Choir Nebula (1 in 76,600,000) | 48 | 1 in 77,000,000 |
| Transcendent | Bedrock Zero (1 in 77,800,000) | Fortune Emerald (1 in 174,000,000) | 50 | 1 in 175,000,000 |
| Eternal (new) | Truthstone (1 in 176,000,000) | Origin Point (1 in 400,000,000) | 51 | 1 in 402,000,000 |
| Primordial (new) | Whisperwall (1 in 404,000,000) | Cradle Rock (1 in 662,000,000) | 50 | 1 in 665,000,000 |
| Infinite (new) | Tailfire Iron (1 in 669,000,000) | Spectrolite (1 in 1,095,000,000) | 50 | 1 in 1,100,000,000 |
| Absolute (new) | Pact Stone (1 in 1,107,000,000) | Northern Fire (1 in 1,813,000,000) | 50 | 1 in 1,820,000,000 |
| Omnipotent (new) | Last Word Slate (1 in 1,831,000,000) | Omega Point (1 in 3,000,000,000) | 50 | – |

(Below Cosmic: Common 8, Uncommon 47, Rare 59, Epic 57, Legendary 69,
Mythic 75; 884 in play, 890 with the six boss-only ones.)

What the new rarities look like (*calls*, colours picked to sit between
their neighbours):
- colours: Astral #7C8CFF (periwinkle), Celestial #8FD8FF (sky),
  Exalted #FF9466 (coral), Eternal #F3E9C6 (ivory), Primordial #5EE08A
  (green), Infinite #FF6FD8 (magenta), Absolute #C6FF4F (lime),
  Omnipotent #FFFFFF (white, with a rainbow rim).
- the find banner (Client.BannerStyles): a rim gradient, name and
  sparkle colour for each.
- material cards (Shared.Logic.RarityAura): every rarity past Mythic has
  the thick rim of several colours. The glow behind the slab and the
  wash stop growing at Celestial's (level 9); past it they'd pass 0.5
  and wash the card out. The rarer ones show it in their rims instead:
  how far the hue sways is 12° by default, 0 for Ethereal, Celestial and
  Eternal (calm), 18 for Absolute, 26 for Transcendent and Infinite, 30
  for Omnipotent.
- text and tags (Client.Forge): a text colour for each; the pale ones
  (Celestial, Eternal, Primordial, Absolute, Omnipotent) get a deeper tag
  pill so the white word still reads.
- hammer size (Hammers.size): it grew evenly from 1 (Common) to 1.35
  (the top rarity). Spread over 18 rarities, every hammer under the top
  would have been drawn smaller than before. *call*: it now reaches 1.35
  at Celestial (the 10th) and stays there, so the old rarities' hammers
  are about the size they were.
- the Hammer page's stars (one a rarity): up to 18 now. Past the 8th
  they shrink from 40 to 34 px and then to 432 / count, so 18 stars span
  about 432 reference px.
- a material rarer than every limit falls in the last rarity (it said
  "Transcendent" by name).

**Looks** (`tools/slabs/derive_looks.py`): no Meshy runs.
- Each new material's look comes from the Meshy slab of a BASE material
  of its own family (`tools/slabs/derived.json`). 98 bases were picked by
  hand (Afterstone from Ruin Stone, Everbronze from Bronze, Moon Rabbit
  Fur from Fur...); the other 102 are the fitted slab nearest in colour
  among those not used yet (no base is used twice).
- *call*: the base's colour map (slab and clean top) is moved onto the new
  colour as the off-colour fix did (recolour.move, onto the colour 7
  darker in L, not below 22, chroma × 0.9). Its normal, roughness and
  metalness maps (shape, bumps, edge wear, shine) are the base's. So a
  new material has its base's pattern in its own colour.
- Then the usual pipeline: meshy_looks.py (slab, top and hammer part
  maps), cubepaint.py (cubes), upload.py (under the group), lookmaps.py,
  tone.py.
- Hammer meshes: every hammer is drawn as the basic hammer
  (Config.BASIC_HAMMER), wearing its materials' looks. HammerMesh still
  lists a Meshy hammer for each (used only if that's turned off).
  *call*: the 200 list their base's (tools/hammers/upload.py
  `with_derived`); no new hammer meshes.

**Balance past 1 in 400 million** (the formulas are unchanged):
- a fresh hammer's power at 1 in 3 billion: about 66.6 million (Origin
  Point's was 15.6 million).
- coins for a break: 61,780 at 1 in 3 billion (27,595 at 400 million).
- *call*: control's cap went from 1.65 to 1.70. The rarest control
  specialist now reaches about 1.68; the cap sits just past it, as before.
- MaterialLive: past 1 in 100 million every material already looks its
  rarest, so nothing changes there.
- the climb, simulated (the scratch progression sim, 12 players each,
  nonstop play up to 3,000 h, with and without market potions; the same
  sim as before with milestones out to 1 in 2.9 billion):

  | first find at least | no potions (median) | potions every restock |
  |---|---|---|
  | 1 in 100 million | 15.5 h | 15.8 h |
  | 1 in 390 million | 58 h | 42 h |
  | 1 in 1 billion | 114 h | 81 h |
  | 1 in 2 billion | 179 h | 145 h |
  | 1 in 2.9 billion | 198 h | 173 h |

  Hammer luck now climbs to about 620K (140K before: there were no
  sockets past 1 in 400 million to build with). 90% of the 884 playable
  materials takes about 300 to 350 h; nobody had all of them after 3,000 h
  (99% took 1,350 to 1,900 h). The 390-million row was 42 h without
  potions in the last run (20 players); 12 players and a new random
  sequence move the medians a lot this far out, so read it as a range.
  *Not simulated*: the 2-hours-a-day schedule to 3 billion. At 2 h a day,
  173 h of play is about three months.

**Fixes found by the checks:**
- the 28 repeated colours (above).
- Kraken Shell came out too dark to read (its slab's bright end 0.042;
  the tone spec wants every slab above 0.05). *call*: its colour went from
  #4A3A6A to #604E80, still a deep violet; re-derived, repainted and its
  colour maps re-uploaded (0.072 now).
- tools/tone.py gives the 200 new hammers their base hammer's tone, like
  HammerMesh (`with_derived`).
- the roll spec drew 1e-9 for the rarest material; at 1 in 3 billion that
  is no longer rare enough, so it draws 1e-10.

**Uploads:** 1,805 maps (slab, cube and hammer part colour, normal,
roughness and the one metalness map) under group 129934499; 423 approved
at once, the rest still in Roblox's review when the modules were written.
Until a map clears review it shows blank (the game's usual wait for new
uploads).

**Checks run:**
- full specs: 5,883 passed, 0 failed (Materials and RarityAura specs
  updated for 18 rarities and 890 materials).
- `stylua --check src tests`: clean.
- `rojo build default.project.json -o nail.rbxlx`: builds.
- `tools/add_materials3.py --check`: the plan still matches.
- a contact sheet of 16 random new materials (slab, cube, hammer part,
  base) looked right.

**Not tested in Studio:** the new rarity banners, the aura rims on the
material cards of the 12 tiers past Mythic, the Forge tags and text
colours, the 18-star row on the Hammer page, the 200 derived looks on the
bench and in the menus, whether every upload clears review, and the
hammer size cap at Celestial.

### Thumbnail framed like the top games' thumbnails

Request: "make a new thumbnail. reference other popular roblox games and
copy their exact framing"

`assets/promo/thumbnail_framed.png` (1920×1080, with a 768×432 copy for
checking), drawn by `tools/promo/framed.py` and `framed_compose.py`.

How the framing was chosen:
- The most-played experiences at the time came from the year-end player
  reports and the live search: Steal An Egg (about 812K playing),
  Brookhaven, Blox Fruits, Murder Mystery 2, 99 Nights in the Forest,
  Adopt Me!, Fisch, Bee Swarm Simulator, Steal a Brainrot, Fish It!,
  Pet Simulator 99, Dress to Impress, Sol's RNG and Grow a Garden. Their
  current thumbnails (two each, 28 in all; Blox Fruits and Adopt Me! show
  the same picture twice) were downloaded at 768×432 and compared.
- *call:* Steal a Brainrot's first thumbnail was copied, because its layout
  sells a find, as this game does: a big number across the top, the
  prized find on the left with its name and a rainbow rarity tag, a second
  find in the middle, and the player on the right turned toward the find.
  Its boxes were measured as fractions of the frame and kept exactly. Only
  the framing was copied: none of its characters, art, text or logo.

What is in each box (x, y as fractions of the frame):

| Box | Reference | Here |
|---|---|---|
| 0.14–0.86, 0.02–0.19 | the money per second in white with a black outline | "1 in 2,712,000,000" in white Fredoka with a dark outline and a drop shadow |
| 0.03–0.40, 0.14–0.97 | the prized find, its name, and SECRET in a rainbow | a Crown Jewel slab hovering upright, its name in white and OMNIPOTENT in a rainbow over its top |
| 0.46–0.69, 0.22–0.70 | a second find standing further back | the bench's slab (Wishfall Sapphire) on the floor with the nail standing in it |
| 0.69–0.94, 0.17–0.97 | the player, full length, turned three-quarters toward the find | the smith, full length, turned three-quarters toward the slab, holding the hammer up |

Calls:
- *call:* the hero is Crown Jewel (1 in 2,712,000,000, Omnipotent). Its
  crimson faceted top reads as a precious stone even at the small size,
  where the rarest material, Omega Point, is a pale lavender that washes
  out. The number on top is its exact chance, as the reference shows an
  exact number.
- *call:* the middle find is the bench's own slab with the nail in it, so
  the hammering is in the picture. It is placed a little left of the box's
  middle so the hammer's pommel doesn't cover the nail.
- *call:* the smith's right arm is held out with the hammer up, leaning
  over the bench slab, and the left arm hangs. The reference's arms both
  hang, so the box is fitted to the smith's body and the arm with the
  hammer reaches past it toward the middle.
- *call:* Omnipotent's light is white with a rainbow rim (as its banner):
  a soft white glow and faint rays behind the hero, a rainbow glow hugging
  its outline, and a few white four-point twinkles. The reference has
  sparkles round its hero too.
- *call:* the courtyard is graded to bright day under a clear blue sky,
  because the reference is bright and the courtyard as max graphics draws
  it is dusky.
- *call:* the odds are set in Fredoka's narrower width (78), so the
  18-character line stands taller in the same box.

How each box is hit: nothing is placed by eye. The camera (5 studs up,
42° field of view) has its pitch, and the smith its spot on the floor,
solved so the smith's body fills its box. The hero's size and spot are
solved so it fills its box, and the bench slab's spot so its bottom sits
where the reference's middle figure stands. The courtyard behind is
`backdrop.py`'s render from the same camera.

Changes to shared promo tools:
- `render.cjs`: a shot can have a `ground` floor that only catches
  shadows, drawn alone in a new `shadow` pass. With `occlude` it also
  hides what goes below the floor in the other passes, such as the nail's
  tip under the bench slab. Old jobs don't set it and render as before.

Checks run: the boxes the solver reports (body 0.687–0.943 × 0.173–0.97;
hero 0.03–0.40 × 0.309–0.90; bench slab 0.45–0.65 × 0.51–0.70) and a
side-by-side with the reference at 768×432, with its boxes drawn over
both. Python byte-compiles and `node --check render.cjs` passes.

Not done: it is not uploaded to the experience. Nothing in the game
changed.

### Trailer: the game's combo and icons, Good and off-centre hits, a snapped nail

Request: "Improve the video further. I realized some elements dont look the
same , like the combo meter and the icons. Show good and off center hits in
the first part. For the last portion, make the player snap the final nail".

**What looked different from the game, and the fixes.** The HUD and menu
layers come from the offline UI harness (the client code run under Lune,
drawn by a headless browser). Compared with the game's code:

- Icons: the harness drew the game's backup vector icons, which the game
  only shows when its icon atlas image fails to load. It now draws the
  atlas sprites, so the sidebar, coin, luck and menu icons are the ones you
  see in game.
- Font: the harness and the captions used a stand-in face because the
  game's Fredoka One file was missing here. Both now use Fredoka One (SIL
  Open Font License, from the `@fontsource/fredoka-one` package, turned
  from WOFF into TrueType).
- Tilt: Roblox turns a frame's children with it. The harness turned only
  the frame, so the combo's word and count sat level inside a frame tilted
  −6°. They now tilt with it, as in game. The judgement word (rest tilt −5°)
  was also turned twice in the edit; it now sits at −5° and only the
  spring's swing is added.
- Combo meter, now following `Hud.luau`:
  - the Combo Up chevrons: three stacked chevrons that pop in from the
    bottom one by one, rise and fade beside the count each time the combo
    goes up past 1 (0.75 s; colours, gradient, shadow and stagger from the
    game's code);
  - the count only pops when it goes up;
  - after a snap the meter drops to x1, then hides once its fill has eased
    out, as the game's fill does.
- The STRIKE button's flash now plays only on a Perfect hit, as in game
  (it played on every hit).
- The rarity banner's glow takes its colour from the game's current 18
  rarities; the trailer's table still had the old 10, and Halo Nebula
  (now Exalted, 1 in 58,900,000) glowed in the old Divine yellow.
- The judgement word is the game's per hit: "Perfect!", "Good!", or
  "Off center 1/3" and "2/3". On a snap the word is hidden and the game's
  SNAPPED! popup plays: it pops from 1.45x to full size, holds, then fades
  with its line "Next nail coming up" under it.

**Opening shot (good and off-centre hits).** It is now a new take (C):
the oak slab and the starting hammer (granite head, oak handle, amethyst
socket), as before. The four hits
are Perfect, Good, Off center (the nail leans over), then Perfect, which
drives the leaning nail home. The block splits and gold lands, so it
still cuts into the gold shot.

- *call*: the take starts at combo 2, so it ends at combo 6, where the
  gold shot's take picks up.
- *call*: the open shot is 4.5 s (was 4.45 s), so later shots start on
  whole frames and reuse the frames already rendered.
- *call*: the caption for the opening moved left (centre 500, 610) because
  it covered the hammer head.

**Last shot (the snapped nail).** "Snap" read as the game's snapped nail:
three off-centre hits on one nail snap it. The last shot is a new take (D)
with the diamond hammer (diamond head, sapphire handle, diamond socket):

1. The last Perfect blow on the Supernova slab (Mythic), in slow motion,
   as before.
2. The block splits and the Halo Nebula slab (Exalted, 1 in 58,900,000)
   lands with its banner.
3. Two off-centre hits: "Off center 1/3", "2/3". The nail leans over
   further with each.
4. The third off-centre hit snaps it, in slow motion (0.35x for 0.22 s).
   The head flies off up and right, a stub stays in the slab, and the bent
   shank drops beside it. SNAPPED! and "Next nail coming up" pop up, the
   combo drops to x1 and hides, and the banner turns to the next slab
   (Diamond).
5. The Halo Nebula block splits without its prize. The video ends there.

- *call*: the player loses the Halo Nebula nail on purpose. It is the
  rarest slab in the video, so losing it shows what a bad swing costs.
- The block splits 1.25 s after the snap lands, the game's own timing
  (the flush time plus three quarters of the snap breather).
- *call*: the video ends 0.34 s after the split, while the halves fly
  and the next slab (Diamond) drops in.
- *call*: the hammer's sway keeps going after a nail ends (in game it
  restarts with the next nail); this is not visible at the trailer's
  pace.

The video is now 19.76 s (593 frames; was 15.2 s), still 1920 x 1080,
30 fps, H.264, no sound. The shots: open (4.5 s), gold, amethyst, emerald
(1.3 s each), forge (2.4 s), new (2.45 s), divine (6.51 s). The three
middle bench shots and the start of the new hammer's take reuse their
frames (270); 252 frames are new.

The take tools (`tools/promo/trailer/`):

- `play.py` uses the game's timing windows and judges each hit Perfect,
  Good or Off. It drives the nail by the game's amounts, bends it on
  Off hits and snaps it on the third.
- `scene.py` builds the leaning nail, the stub, and the flying head and
  shank.
- `fx.py` scales the impact effects per quality; a snap gets only a flash.
- `cut.py` handles slow-motion stretches inside a shot.
- `edit.py` draws everything above.
- *call*: the new MP4 is sent to you, not committed, like the others.

**Checks run:**

- Every planned bench frame rendered (522 of 522, none missing).
- Test frames looked at:
  - opening: "Off center 1/3" with the wobble, the nail leaning
    afterwards, x5 with chevrons, no STRIKE flash on the Off hit;
  - forge: the menu shows the real hammers (Auto Add Preview, Diamond
    Hammer), Combine, then Equipped; whips in and out;
  - last shot: Off 1/3 at x19 and 2/3 at x20, then the slow third blow,
    SNAPPED!, x1 and then hidden, the head flying off and the stub
    staying, the banner swapping to Diamond (1 in 1,100), the block
    splitting and the Diamond slab dropping in.
- The MP4 checked with ffprobe (H.264, 1920x1080, 30 fps, 593 frames,
  19.77 s, no sound) and twelve frames pulled back out of it and looked
  at.
- `py_compile` on every trailer script.
Not tested in Studio: the video is rendered offline, not captured in
Roblox.

### Workshop upgrades: an Upgrades tab, props in the workshop, forge themes, a Cauldron

Request: "in market, make an upgrades tab. this tab allows you to buy
permanant upgrades in your workshop, like an anvil, cauldron, statue, etc.
that appear in your workshop when you buy them. some major ones that
increase luck permanantly also alter the whole color scheme of your forge
or change the background to different locations, like a volcano, etc.
These upgrades usually offer QoL or different options/unlockables, like one
allowing you to auto break slabs instantly and switch to the next without
needing to wait for the slab animation to fall, another allowing you to
break most common slabs in a single hit, (reduce the previous buff such
that it takes 2 hits to break common slabs before this upgrade) another
giving the option to raise auto threshold to the rarity of your socket
material, another allowing you to double the chances of a selected
potion's ingredient materials, one that unlocks potion crafting, one that
unlocks offline money gain and one that unlocks offline material grinding
(only below the auto threshold) and many more. these cost money and
materials. balance them in a way that allows for all of these upgrades are
something to work to in every single stage of gameplay, and not all in one
shot".

**What the player sees.**

- The Market has four views: Potions, **Upgrades**, **Cauldron** and Robux
  Shop.
- The Upgrades view lists every upgrade. The ones still to buy come first,
  by stage, then the ones you own. Each row shows:
  - its name and stage;
  - what it does;
  - its price: coins and lots of materials, with how many of each you
    hold (red when short);
  - a Buy button. Once the upgrade is bought, the button becomes the
    switch or choice it gives: the Chute and the Lens on or off, a
    shrine's forge Show or Hide.
- A bought upgrade's prop **grows into the workshop** around your bench.
- A luck shrine also turns the forge to its theme: a colour grade and a
  new painted backdrop behind the courtyard.
- Coming back after time away with the Strongbox or the Clockwork
  Apprentice shows a "Welcome back!" card. It lists the coins and
  materials the bench made while you were gone.

**The 28 upgrades.** There are nine stages. Each stage has a target play
time: the hours of nonstop play, with potions, at which its upgrades
should come within reach.

| Stage | Hours |
|---|---|
| First swings | 0.25 (was 0.15) |
| Apprentice | 0.85 (was 0.6) |
| Journeyman | 1.5 (was 2) |
| Smith | 6 |
| Master | 15 |
| Grandmaster | 40 |
| Legend | 100 |
| Mythsmith | 200 |
| Forge-god | 500 |

The first eight prices and the first three stages' hours were changed
later, so that the early upgrades come about 14 minutes apart (see
"Luck and the early upgrades rebalanced" below). Later still, the
Cauldron and the four upgrades that needed it were removed, and the
Socket Lens took the Cauldron's slot at stage 3 (see "The Socket Lens in
the Cauldron's place" below). The table is as it was then.

| Upgrade | Stage | Coins | Materials (at least this rare) | Does |
|---|---|---|---|---|
| Anvil | 1 | 600 | 12 Common stone | Common slabs break in one hit |
| Slab Chute (needs Anvil) | 1 | 8,000 (was 2,500) | 25 Common wood, 10 Uncommon | AUTO sweeps a broken slab off; the next swings 0.35 s later |
| Strongbox | 2 | 25,000 (was 8,000) | 15 Uncommon metal, 8 Rare | Coins while away |
| Ember Brazier | 2 | 45,000 (was 25,000) | 10 Rare elemental, 10 Rare wood | x1.04 luck; Autumn forge |
| Grindstone | 2 | 90,000 (was 45,000) | 12 Epic stone | +10% coins |
| Cauldron | 3 | 150,000 (was 200,000) | 15 Epic metal, 10 Legendary elemental | Potion brewing |
| Clockwork Apprentice (needs Strongbox) | 3 | 250,000 (was 600,000) | 30 Legendary metal, 10 Mythic | Materials while away, only for nails AUTO could break |
| Moonstone Altar | 3 | 320,000 (was 1.2M) | 25 Legendary gem, 10 Mythic gem | x1.05 luck; Moonlit forge |
| Potion Shelf | 4 | 2M | 40 Legendary wood, 20 Mythic organic | Potions stack to 90 min (was 60) |
| Dowsing Rod (needs Cauldron) | 4 | 3M | 40 Mythic wood, 6 Cosmic | Pick a recipe: its ingredients turn up twice as often |
| Copper Still (needs Cauldron) | 4 | 4.5M | 60 Mythic metal, 12 Cosmic | Brews take half as long |
| Smith's Statue | 4 | 7M | 100 Mythic stone, 12 Astral | x1.05 luck |
| Haggler's Scales | 5 | 9M | 150 Mythic metal, 25 Cosmic gem | Market potions 15% cheaper |
| Night Lantern (needs Strongbox) | 5 | 12M | 30 Cosmic elemental, 12 Ethereal | Time away counts up to 12 h |
| Volcanic Forge Heart | 5 | 18M | 25 Astral elemental, 15 Celestial | x1.07 luck; Volcano forge |
| Lucky Horseshoe | 5 | 25M | 250 Mythic metal, 25 Ethereal | Pity a quarter sooner |
| Second Cauldron (needs Cauldron) | 6 | 35M | 80 Cosmic metal, 15 Divine | Two brews at once |
| Great Bellows (needs Strongbox) | 6 | 45M | 60 Astral organic, 25 Divine | Twice as many nails while away |
| Fortune Wheel | 6 | 55M | 40 Ethereal wood, 10 Exalted | +1 daily wheel spin |
| Frost Obelisk | 6 | 70M | 40 Celestial gem, 20 Exalted | x1.07 luck; Frost Peaks forge |
| Twin Crucible | 7 | 120M | 40 Divine metal, 25 Transcendent | +5% chance a break's material comes twice |
| Socket Lens | 7 | 180M | 40 Exalted gem, 15 Eternal | AUTO reaches your socket's rarity (switchable) |
| Canyon Sundial | 7 | 260M | 30 Transcendent stone, 8 Primordial | x1.08 luck; Canyon forge |
| Hourglass of Ages (needs Lantern) | 8 | 450M | 40 Transcendent cosmic, 20 Primordial | Time away counts up to 24 h |
| Gilded Grindstone (needs Grindstone) | 8 | 700M | 25 Eternal metal, 12 Infinite | +15% more coins |
| Star Orrery | 8 | 1.1B | 30 Primordial cosmic, 12 Absolute | x1.10 luck; Starfall forge |
| Grand Cauldron (needs Second) | 9 | 2.5B | 30 Infinite elemental, 20 Omnipotent | Three brews at once |
| Eternal Flame | 9 | 5B | 40 Absolute elemental, 40 Omnipotent | x1.05 luck and +10% coins |

- Paying for a lot: it takes materials at least as rare as its rarity (of
  its family, if it names one). The commonest that will do go first, and
  spare copies go before the last copy of a material. So a late player
  pays an early lot with what they find now. The taken materials leave the
  stash but stay in the collection.
- The eight luck shrines (the major upgrades) multiply to **x1.64** luck
  all told.

**The bench changes the request named.**

- **Two hits before the Anvil.** Without the Anvil, no single blow drives
  more than half a nail (`Config.HALF_BLOW`). So even the commonest slab
  takes two hits, as asked. The Anvil restores one-hit breaks. A Sledge
  potion's AUTO strike still drives its nail home.
- **Slab Chute.** When AUTO breaks a slab, the next slab swings 0.35 s
  later (`QUICK_SWAP`) instead of after the usual transition. On the bench
  (`Controllers/StationRenderer`, the sweep):
  - the two halves and the nail glide out over 0.32 s (`SWEEP_TIME`). The
    halves slide 1.3 studs apart with a small hop and tilt, shrink a
    little and fade out. The nail lifts and fades with them. Nothing is
    left on the bench, and no piece can get stuck;
  - a dust puff where the slab was, a soft snap and a light shake;
  - the next slab pops in at once: it grows from 72% with a small
    overshoot (0.26 s, `APPEAR_TIME`), lands with the landing dust and a
    second puff, and flashes white (a Highlight that fades over 0.22 s)
    with the forge's warm flash light;
  - a slab struck by hand still splits, bursts and falls as before, with
    its usual breather.

  The Chute can be switched off.
  - *call*: the swept halves are anchored and animated rather than thrown
    with physics, so they always leave the same way and can't catch on
    the tray or the bench.
  - *call*: the sweep's sounds and shake are softer than a hand break's,
    because it repeats every few seconds while AUTO runs.
- **Socket Lens.** AUTO reaches as far as your socket's rarity when that
  is past the usual threshold. It can be switched off.
- **Dowsing Rod.** Choose a recipe on the Cauldron view. Its two
  ingredients turn up twice as often.
- **Cauldron (potion crafting).**
  - Every market potion has a recipe: two materials from its kind's
    families, in rarities set by its tier (3 of the commoner one and 1 of
    the rarer one), plus 20% of its market price in coins.
  - Brewing takes 2 to 80 minutes by tier, in real time, and keeps going
    while you are away.
  - The Copper Still halves the time. The Second Cauldron and the Grand
    Cauldron add brew slots.
- **Strongbox and Clockwork Apprentice (offline coins and materials).**
  - The bench works on while you are away: one nail every 20 s (10 s with
    the Bellows) for up to 4 hours (12 with the Lantern, 24 with the
    Hourglass).
  - Nothing counts under 2 minutes away.
  - Only nails AUTO could break count, as asked. Each is rolled with the
    hammer's luck, the passes and the shrines; potions don't work while
    away.
  - The Apprentice needs the Strongbox.

**Balance.** A scratch simulation played four players nonstop for a week
each (168 h), with market potions at every restock and the daily wheel.
Each player bought upgrades as soon as they could afford them. Median
time to buy each upgrade:

| Upgrade | Median time |
|---|---|
| Anvil | 8 min |
| Still | 3.8 h |
| Statue | 5.1 h |
| Scales | 6.7 h |
| Lantern | 8.7 h |
| Forge Heart | 11 h |
| Horseshoe | 15 h |
| Second Cauldron | 20 h |
| Bellows | 26 h |
| Wheel | 34 h |
| Obelisk | 41 h |
| Crucible | 52 h |
| Lens | 68 h |
| Sundial | 89 h |
| Hourglass | 118 h |
| Gilded Grindstone | 162 h (3 of 4 players) |

The Orrery, the Grand Cauldron and the Eternal Flame were not reached in
the week. They are for the Mythsmith and Forge-god stages.

- An upgrade's coin price is about a third of what a player has earned by
  its stage's hours.
- Its materials come from the rarities a player finds at that point.
- *call*: the stage hours were retuned to this spread, and the last five
  prices were raised (Hourglass 450M, Gilded Grindstone 700M, Orrery 1.1B,
  Grand Cauldron 2.5B, Eternal Flame 5B), so there is always one upgrade
  to work toward and never a burst of them at once.

**The props.** `tools/workshop/props.py` models all 28 props by hand with
the courtyard's kit (no Meshy) and bakes them onto one atlas:

| Prop | Upgrade |
|---|---|
| anvil on a stump | Anvil |
| chute on legs | Slab Chute |
| strongbox | Strongbox |
| brazier | Ember Brazier |
| grindstone | Grindstone |
| cauldrons | Cauldron, Second Cauldron, Grand Cauldron |
| clockwork apprentice | Clockwork Apprentice |
| altar | Moonstone Altar |
| shelf | Potion Shelf |
| dowsing rod | Dowsing Rod |
| still | Copper Still |
| statue | Smith's Statue |
| scales | Haggler's Scales |
| lantern | Night Lantern |
| forge heart | Volcanic Forge Heart |
| horseshoe over the gate | Lucky Horseshoe |
| bellows | Great Bellows |
| wheel stand | Fortune Wheel |
| obelisk | Frost Obelisk |
| twin crucible | Twin Crucible |
| lens | Socket Lens |
| sundial | Canyon Sundial |
| hourglass | Hourglass of Ages |
| gilded grindstone | Gilded Grindstone |
| orrery | Star Orrery |
| eternal flame | Eternal Flame |

- Fire, embers and lit glass are Neon parts. Each prop with a fire or a
  lamp has its own PointLights.

**Detail pass on the props.** You asked to "detail and make the models of
the upgrades look better, especially the robot". Seven props were
remodelled by hand in `props.py` (no Meshy):

- **Clockwork Apprentice.** It is now a brass-and-iron automaton:
  - it stands on an iron gear plinth with a brass step;
  - jointed legs with knee caps, gold-banded greaves, pistons and brass
    boots;
  - a riveted boiler body with:
    - a glowing porthole in a bolted gold bezel;
    - a pressure gauge;
    - a belly vent;
  - a domed head with:
    - a visor;
    - two glowing eyes in gold bezels;
    - a grille mouth;
    - ear gears;
    - a little chimney;
  - pauldrons with gold rims;
  - a left hand with claws;
  - a raised right arm holding a hammer;
  - three gears and a wind-up key on its back;
  - copper pipes down its sides.
- **Strongbox.**
  - It stands on a dark-oak plinth.
  - Iron bands, rivets, corner brackets and a ring handle on each end.
  - A gold shield lock plate with a keyhole.
  - A hasp that follows the curved lid.
  - A stack of coins on the lid and two coins on the floor.
- **Smith's Statue.**
  - A stepped plinth with a gold plaque and a hammer emblem.
  - The smith now has boots, an apron with a bib and straps, a belt and
    buckle, and rolled sleeves.
  - The face has a beard, moustache, nose and two angled brows.
  - One fist rests on the hip; the other raises the hammer.
- **Great Bellows.**
  - Thick boards.
  - Pleated leather that bulges in three folds.
  - A brass sunburst and studs on top.
  - An iron hinge, a collared nozzle and turned handles.
  - It rests on a sturdier trestle.
- **Anvil.**
  - The stump has two iron hoops.
  - The anvil has feet, a waist, a step and a longer horn.
  - A darker steel face with hardy and pritchel holes.
  - A small hammer rests on the face and tongs lean on the stump.
- **Lucky Horseshoe.**
  - The oak shield now has an iron cap, a hanging ring and bolts.
  - The shoe is a flat gold ∪ with heel calks and six nail heads.
- **Dowsing Rod.**
  - A turned post on a stepped base.
  - Brass cradle prongs hold a forked hazel rod with leather grip wraps.
  - A teal crystal hangs on a thread from the fork.
  - Three found crystals and a brass compass sit on the step.

Calls:

- *call*: the other 21 props were left as they were; next to these seven
  they already read well at the bench camera.
- *call*: the Apprentice's porthole glows (a new Neon part,
  `ApprenticeCore`, #FFB347) with a small warm light (brightness 0.8,
  range 6), so it reads as running while you are away. Its eyes stay
  cyan.
- *call*: gears are built as three charts each (front, back, toothed
  side) rather than one per tooth face. This keeps the atlas sharp.
- Two old modelling bugs were fixed on the way:
  - the Strongbox lid's ends were wound inside out, so they were see-through;
  - the Bellows' top board tilted the wrong way and dipped through the
    bottom one, and its leather faced inward.
- Size: 28 props, 51 meshes, 60,824 triangles (was 40,638), 5,521 atlas
  charts at 59.0 texels per stud (was 54.3). Every mesh is under the
  importer's 19,000-triangle limit; the Apprentice is the largest at
  about 13,000.
- Every prop's place and footprint is unchanged.

- Each prop is placed in the courtyard around the bench. A spec checks
  that each one stands inside the courtyard and off the bench stone.
- `tools/workshop/backdrops.py` makes the six forge backdrops from free
  cartoon backgrounds, used as drawn. Volcano, Autumn and Starfall were
  swapped twice at your request ("volcano, autmn, starfall dont match",
  then "those still dont match, find less fantasy like ones"). They are
  now plain natural scenes with no glowing mushrooms, lanterns or floating
  islands:

  | Theme | Source | Licence | Credit |
  |---|---|---|---|
  | Autumn (Ember) | [Autumn Landscape with Lake and Golden Trees](https://freesvg.org/autumn-landscape-with-lake-and-golden-trees) (golden trees by a lake) | CC0 1.0 (public domain) | OpenClipart, via FreeSVG.org |
  | Moonlit | [Horizontal 2D Backgrounds](https://opengameart.org/content/horizontal-2d-backgrounds), game_background_3 (night pine forest) | OGA-BY 3.0 | CraftPix.net |
  | Volcano | [Erupting volcano in the distance](https://freesvg.org/erupting-volcano-in-the-distance) (a volcano over a green meadow) | CC0 1.0 (public domain) | publicdomainvectors.org, via FreeSVG.org |
  | Frost Peaks | [Winter Holiday 2D Backgrounds](https://opengameart.org/content/winter-holiday-2d-backgrounds), BG_03 (snowy peaks over a village) | OGA-BY 3.0 | CraftPix.net |
  | Canyon | [Scrolling Desert Backgrounds](https://opengameart.org/content/scrolling-desert-backgrounds), set 1 (red-rock mesas) | OGA-BY 3.0 | CraftPix.net |
  | Starfall | [Pine forest in the night](https://freesvg.org/pine-forest-in-the-night) (moon and stars over snowy peaks and pines) | CC0 1.0 (public domain) | publicdomainvectors.org, via FreeSVG.org |

  - The script downloads each CraftPix pack and reads its picture straight
    from the zip.
  - The three FreeSVG pictures are SVGs. The script fetches each one the
    way the site's own download button does (with the item page as the
    referrer). `tools/workshop/svg_raster.js` then draws it to a
    2400-pixel PNG in headless Chromium. The SVG is shown as a plain image
    with JavaScript off, so nothing in it runs. It needs Node and
    Playwright.
  - Each picture is only scaled and placed: its ground line just under the
    far wall's top, its subject in the gap between the roofs. It repeats
    sideways to fill the sheet; the autumn and volcano pictures, which
    don't tile, are mirrored. Its colours are not changed and nothing is
    painted on. The FreeSVG pictures lose a 0.5% border, where the drawing
    stops a few pixels short of its frame.
  - *call*: Autumn is framed on the big golden tree at the picture's right.
    The lake is behind the wall, so you see the golden trees and brush
    under a clear sky.
  - *call*: Volcano is the daytime volcano over a green meadow: its lava
    and smoke, but no lava fields or floating rocks.
  - *call*: Starfall is a real night sky over mountains and pines. It is
    tiled rather than mirrored, because mirrored, the moon shows twice. Its
    blurb is now "Sets the forge under a starry mountain sky." (it was
    "Lifts the forge onto islands among the stars."). Volcano's blurb is
    now "Moves the forge to the foot of a volcano." (it was "...to the
    slopes of a volcano.").
  - *call*: the three new pictures are flat vector cartoons rather than
    CraftPix's soft painted style. None of OpenGameArt's painted packs has
    a natural autumn, volcano or starry landscape without fantasy pieces.
    The two publicdomainvectors pictures share one style, and the autumn
    one is close to it.
  - OGA-BY 3.0 asks for credit: CraftPix.net is credited here and in
    `backdrops.py`. The CC0 pictures need none, but their sources are
    listed anyway. If you'd like an in-game credits line too, it can go on
    a settings or about page.
- `tools/workshop/upload.py` uploads the atlas, the six backdrops and the
  props model under the group, and writes `src/shared/WorkshopAsset.luau`:
  - every part's prop, kind and size;
  - each prop's spot and turn;
  - its lights.

  The ids are kept in `tools/workshop/uploaded.json`.
- The server (`Systems/WorkshopMeshes`) fits the imported model into one
  template Model per prop in `ReplicatedStorage.WorkshopMeshes`.
- The client (`Controllers/Workshop`):
  - clones the props you own around your bench, as the courtyard is built;
  - grows a newly bought prop in;
  - dims its lights at low graphics, as the courtyard's lamps are dimmed.
- A forge theme:
  - tweens a `ThemeGrade` colour correction (tint, saturation,
    brightness, contrast) over 1.2 s;
  - swaps the backdrop painting behind your bench for the theme's.

  Buying a shrine shows its forge at once. On the Upgrades view, Show
  picks any shrine's forge you own and Hide goes back to the plain
  courtyard.

Calls:

- *call*: props and themes are drawn on the client, around your own bench
  only, like the courtyard. Other players see their own. The server's
  Upgrades system needs no prop code.
- *call*: prop lights cast no shadows, to keep the cost down on phones.
- *call*: a theme changes no Atmosphere, so it cannot fight the plaza's or
  the boss arena's.
- *call*: the theme's grade lifts while you are out in the plaza.
- *call*: all six backdrops are cartoon art from free sources (see the
  table above): three by CraftPix.net and three public-domain pictures
  from FreeSVG.org. Code only places and crops them; none is filtered,
  recoloured or painted on, and none is generated or hand-painted.
- *call*: a backdrop image still in moderation (or failing to load) leaves
  the plain backdrop, with a warning in the output.
- *call*: a bought prop grows in (0.6 s, Back out); the props you already
  own are simply there when you join.
- The Anvil is not back in front of the forge (that spot was cleared at
  your request). The Anvil stands to the left of the bench, as an earned
  prop.

**Profile.** Profile version 19 adds `upgrades`, `options` (quickSwap,
autoSocket, theme, dowse) and `brews`. Older profiles start with none.
Studio cheats: `/upgrade <id|all|none>`, `/away <hours>` (the welcome back
for that much time away), `/brews` (every brew done now).

**Uploads** (group 129934499):

| Asset | Id |
|---|---|
| Nail Workshop Props (Model) | 109480200579843 |
| Nail Workshop Atlas | 100172643381738 |
| Backdrop Autumn | 79437026753411 |
| Backdrop Moonlit | 107176462099961 |
| Backdrop Volcano | 89137735014509 |
| Backdrop Frost Peaks | 126659503223084 |
| Backdrop Canyon | 133457243376990 |
| Backdrop Starfall | 112069077946818 |

The model was approved. The atlas and the six backdrops were still in
review at upload time. Autumn, Volcano and Starfall were re-uploaded for
the natural FreeSVG pictures. The props model and atlas were re-uploaded
for the detail pass. The new model was approved; the new atlas was still
in review.

**Checks run:**

- `lune run tests/run`: **5916 passed, 0 failed**. New specs:
  - `Upgrades.spec` covers paying lots, perks, the half blow and the
    Anvil, the Chute's quick swap (and the `swept` level the bench reads),
    the Lens, the Dowsing Rod, brewing, and offline gains;
  - `WorkshopAsset.spec` checks that every prop has a model and that every
    theme has a backdrop. It also checks that every part is listed with a
    valid kind, and that no prop stands outside the courtyard or on the
    bench.
- `stylua --check`: clean.
- Every `.luau` file under `src` compiles (0 parse errors).
- `rojo build`: built.
- Offline renders of the props in place (top view and the game camera).
  The six backdrops were checked on a contact sheet.
- Detail pass: close-up renders of the seven remodelled props, before and
  after, from four sides. Every check above was rerun after the
  re-upload: 5916 specs passed, `stylua` is clean and the place builds.

Not tested in Studio:

- the props in game: the importer's fit, how bright the Neon fires look
  at low graphics, the grow-in;
- the detailed props in game: the new model and atlas, the Apprentice's
  glowing porthole and its light, and how the extra triangles run on a
  phone;
- the theme grade and backdrop swap;
- the Upgrades and Cauldron views and the welcome-back card in play;
- the Chute's quick swap on the bench at a real frame rate, including the sweep (halves gliding out and fading, the new slab popping in with the flash and dust).


### Luck and the early upgrades rebalanced: as long to 1 in a million, an upgrade every 14 minutes

Requests: "can you rebalance the luck from 1 to 1m such that the upgrades
fit in, but players still take as long as before to go from 1 to 1m in
terms of material rarity?" and "this should also spread the upgrades apart
more from 1 to 1m".

**What was wrong.** With the workshop upgrades, a player found their first
1-in-a-million material after about 85 minutes of nonstop play, against
104 minutes before the upgrades existed. Almost all of the gain came from the
Slab Chute: the next slab swings 0.35 s after an AUTO break instead of
after the 1.6 s transition. With the Chute's effect switched off in the
simulation, it took 1.8 hours. The early upgrades were also uneven:
the first five within 45 minutes, then gaps of 22 to 27 minutes before
the Cauldron, the Apprentice and the Altar.

**Luck.** `Config.LUCK_RARER_SHARE` is now **3.2%** (was 5%): up to
1 in 500,000, a luck socket finds something at least as rare as itself
on about one nail in 31 instead of one in 20. From 1 in 500,000 it eases
to 3% at 1 in a million (`LUCK_SHARE_MILLION`, unchanged), and past a
million nothing changed (`LUCK_SHARE_FALL` keeps the old slope).
`Config.luckShare` was rewritten so that the share past a million no
longer depends on `LUCK_RARER_SHARE` (same values as before, checked by
the specs).

| Luck socket | Luck, 5% → 3.2% | Finds rarer than itself | Nails per rarer find | Pity after |
|---|---|---|---|---|
| Water Crystal (1 in 1,300) | ×65 → ×42 | 4.8% → 3.1% | 21 → 32 | 47 → 73 |
| Pallasite (1 in 9,500) | ×480 → ×300 | 5.0% → 3.1% | 20 → 32 | 52 → 83 |
| Yesterwood (1 in 103,000) | ×5,200 → ×3,300 | 4.8% → 3.1% | 21 → 33 | 61 → 96 |
| Magus Sapphire (1 in 460,000) | ×23,000 → ×15,000 | 4.9% → 3.2% | 20 → 31 | 65 → 100 |
| Craterwood (1 in 1.05M) | ×30,000 → same | 2.8% → same | 36 | 118 |

- *call*: this supersedes the earlier "about 5% of the time" for the
  range below 1 in 500,000, which the user's new request asks to slow
  back down. Every luck socket from 1 in 120 to 1 in 500,000 now finds
  rarer 3.0% to 3.3% of the time.
- *call*: the share was cut evenly over the whole range up to
  1 in 500,000 rather than only at some rarities. The simulated times to
  1 in 1,000, 10,000 and 100,000 stay close to the old ones too.

**Prices of the first eight upgrades** (`Config.UPGRADES`), set so that a
player saving for them buys one about every 14 minutes. Materials are
unchanged, and they are ready before the coins for every one of them.

| Upgrade | Coins, was → now | Bought at, was → now (median) | Rarest find by then, now |
|---|---|---|---|
| Anvil | 600 → same | 8 → 8 min | 1 in 50 |
| Slab Chute | 2,500 → 8,000 | 13 → 22 min | 1 in 420 |
| Strongbox | 8,000 → 25,000 | 22 → 37 min | 1 in 3,600 |
| Ember Brazier | 25,000 → 45,000 | 34 → 50 min | 1 in 15,000 |
| Grindstone | 45,000 → 90,000 | 45 → 64 min | 1 in 70,000 |
| Cauldron | 200,000 → 150,000 | 67 → 77 min | 1 in 250,000 |
| Clockwork Apprentice | 600,000 → 250,000 | 93 → 91 min | 1 in 580,000 |
| Moonstone Altar | 1,200,000 → 320,000 | 120 → 106 min | 1 in 1.5M |
| Potion Shelf (unchanged) | 2M | 153 → 149 min | 1 in 7M |

Gaps between the eight, was: 5, 9, 12, 11, 22, 26, 27 minutes; now: 14,
15, 13, 14, 13, 14, 15 minutes.

- The Altar now comes about when the first 1-in-a-million find does.
- The stage order still holds: stage 2's cheapest (25,000) is above
  stage 1's dearest (8,000), stage 3's cheapest (150,000) above stage 2's
  dearest (90,000), and the stage-4 Potion Shelf (2M) above the Altar.
- *call*: the first three stages' hours (`UPGRADE_STAGES`, used for the
  stage names on the Upgrades tab and the simulation's "aimed" column)
  were moved to the new times: First swings 0.25 h (was 0.15),
  Apprentice 0.85 h (was 0.6), Journeyman 1.5 h (was 2).
- *call*: the Cauldron, Apprentice and Altar got cheaper, so that the
  last three of the eight don't arrive late and bunched after 1 in a
  million.

**Time to the first find at least this rare** (nonstop play with potions
from the market and the wheel, 60 players a run, two runs with different
seeds; the mean of the two medians):

| First find | Before upgrades | Upgrades, old luck and prices | Now |
|---|---|---|---|
| 1 in 100 | 11 min | 11 min | 11 min |
| 1 in 1,000 | 26 min | 23 min | 29 min |
| 1 in 10,000 | 46 min | 36 min | 45 min |
| 1 in 100,000 | 71 min | 55 min | 67 min |
| 1 in a million | 104 min | 85 min | 103 min |
| 1 in 10 million | 151 min (12 of 60 players within 3 h) | 144 min (47 of 60) | 155 min (33 of 60) |

Past a million luck is unchanged, so the upgrades still speed up the
climb from there. That is outside this request, which covered 1 to 1M.

- *call*: the simulated player saves every coin for the next upgrade it
  can't yet afford, and buys market potions only from what is left over.
  In these runs that meant no market potions: their potions came from the
  daily wheel. A player who spends on potions buys the upgrades later.
- "Before upgrades" is the old 5% luck with the Anvil owned from the
  start (no two-hit rule) and nothing else bought, as the game was before
  the upgrades.

**Every upgrade, over a week** (24 players, nonstop with potions, 168 h;
the earlier table in "Workshop upgrades" came from 4 players):

| Upgrade | Median time bought | Earlier table |
|---|---|---|
| Anvil | 8 min | 8 min |
| Slab Chute | 22 min | |
| Strongbox | 37 min | |
| Ember Brazier | 50 min | |
| Grindstone | 63 min | |
| Cauldron | 75 min | |
| Clockwork Apprentice | 90 min | |
| Moonstone Altar | 105 min | |
| Potion Shelf | 2.5 h | |
| Dowsing Rod | 3.3 h | |
| Copper Still | 4.2 h | 3.8 h |
| Smith's Statue | 5.6 h | 5.1 h |
| Haggler's Scales | 7.1 h | 6.7 h |
| Night Lantern | 9.1 h | 8.7 h |
| Volcanic Forge Heart | 12 h | 11 h |
| Lucky Horseshoe | 15 h | 15 h |
| Second Cauldron | 21 h | 20 h |
| Great Bellows | 27 h | 26 h |
| Fortune Wheel | 34 h | 34 h |
| Frost Obelisk | 43 h | 41 h |
| Twin Crucible | 58 h | 52 h |
| Socket Lens | 76 h | 68 h |
| Canyon Sundial | 96 h | 89 h |
| Hourglass of Ages | 125 h | 118 h |
| Gilded Grindstone | 162 h (15 of 24 players) | 162 h (3 of 4) |

The Orrery, the Grand Cauldron and the Eternal Flame are still past the
week. The later upgrades come up to about 10% later than in the earlier
table. Part of that is the smaller sample there. Part is that early finds
are now commoner, so they bring fewer coins. In the same week run, the
first 1 in 10 million came at 2.9 h and the first 1 in 100 million at
9.1 h.

**Checks run.**
- `lune run tests/run`: 5916 passed, 0 failed. Specs changed in
  `tests/specs/Parts.spec.luau`:
  - 31.25 nails (3.2%) from about 1 in 115 to 1 in 500,000;
  - `luckShare` 3.2% at 1 in 500,000;
  - every luck socket from 1 in 120 to 1 in 500,000 finds rarer 2.6% to
    3.7% of the time (measured 3.0% to 3.3%);
  - a 1 in 100,000 socket still has over 10 times the luck it had before
    the 5% buff.

  The past-a-million checks are unchanged and pass. `Upgrades.spec` (each
  stage dearer than the last) passes with the new prices.
- `stylua --check src tests` OK; `rojo build` OK.
- The simulations ran the game's own `Config` (no overrides) for "Now". A
  scratch copy of the upgrade list was used to try prices, and a replica
  of `hammerLuck` to try shares; with the final values, the replica's
  results matched the game's exactly.

**Not tested in Studio:** how the slower early finds and the new prices
feel in play, and the Upgrades tab showing the new prices and stage names.

### The Socket Lens in the Cauldron's place

Request: "Remove cauldron. Instead, put the upgrade that lets you auto up
to the socket rarity in its place".

**What changed for the player.**

- The Cauldron is gone, and so is potion brewing. The Market has three
  views again: Potions, Upgrades and Robux Shop.
- The **Socket Lens** (AUTO reaches as far as your socket's rarity, and
  can be switched off) is now the sixth upgrade, in the Cauldron's slot:
  stage 3, **150,000 coins** and the Cauldron's lots (15 Epic metal,
  10 Legendary elemental). It was stage 7 at 180M coins, with 40 Exalted
  gem and 15 Eternal.
- The four upgrades that only worked with the Cauldron are gone too: the
  Dowsing Rod, the Copper Still, the Second Cauldron and the Grand
  Cauldron. That leaves 23 upgrades. The eight luck shrines are all still
  there (x1.64 luck all told).
- The Star Orrery moved from stage 8 to stage 9, so that stage 9 still
  has two upgrades (the Orrery at 1.1B and the Eternal Flame at 5B).
- The Clockwork Apprentice is now 190,000 coins (was 250,000). The
  Moonstone Altar is now 215,000 coins (was 320,000), with 18 Legendary
  gem and 6 Mythic gem (was 25 and 10).

| Stage | Upgrades now |
|---|---|
| 1 | Anvil 600; Slab Chute 8,000 |
| 2 | Strongbox 25,000; Ember Brazier 45,000; Grindstone 90,000 |
| 3 | **Socket Lens 150,000**; Clockwork Apprentice 190,000; Moonstone Altar 215,000 |
| 4 | Potion Shelf 2M; Smith's Statue 7M |
| 5 | Haggler's Scales 9M; Night Lantern 12M; Volcanic Forge Heart 18M; Lucky Horseshoe 25M |
| 6 | Great Bellows 45M; Fortune Wheel 55M; Frost Obelisk 70M |
| 7 | Twin Crucible 120M; Canyon Sundial 260M |
| 8 | Hourglass of Ages 450M; Gilded Grindstone 700M |
| 9 | Star Orrery 1.1B; Eternal Flame 5B |

Calls:

- *call*: "Remove cauldron" was taken to mean brewing as a whole. The
  Dowsing Rod, Still, Second and Grand Cauldrons did nothing without it,
  so they went with it.
- *call*: the Lens took the Cauldron's price and lots as well as its
  slot, so that the eight early upgrades still come about 14 minutes apart.
- *call*: the Lens works as before. AUTO strikes still don't build the
  combo (see below).
- *call*: the Cauldron, Second Cauldron, Grand Cauldron, Dowsing Rod and
  Still props stay in `WorkshopAsset` (the uploaded props model), unused.
  Nothing places them now. Re-uploading the model without them would only
  save a little memory. (Superseded: they were taken out of the model
  when the Anvil was remodelled; see below.)
- *call*: in the Market, Robux Shop moved left into the Cauldron pill's
  place (x 785 to 1027) and the new-stock clock moved left beside it
  (x 1043 to 1317), the same 16-pixel gap as before.

**Why the luck share went back up a little.** With the Lens bought at
about 75 minutes, the first 1-in-a-million find came 5 minutes later than
with the Lens owned but switched off. The reason is the combo:

- An AUTO strike never builds the combo (`Run.updateCombo` returns early
  for them).
- With the Lens on, every nail up to your socket's rarity is broken by
  AUTO. The only nails left to strike by hand are rarer than the socket.
  Those are the hardest, so they snap more often, and a snap resets the
  combo. So the combo stays low and hand strikes are weaker.

Simulated time to the first 1-in-a-million find (nonstop with potions,
200 players a run, two seeds):

| Simulation | 1 in a million | Players at 1 in 10 million by 3 h |
|---|---|---|
| Lens in the Cauldron's slot, owned but switched off, share 3.2% | 102 and 101 min | 116 and 121 of 200 |
| Lens on, share 3.2%, old Apprentice and Altar prices | 107 and 107 min | 68 and 72 of 200 |
| Lens on, and AUTO strikes on nails the Lens reaches build the combo | 94 min | about 185 of 200 |

- *call*: the third option (letting those AUTO strikes build the combo)
  was tried and rejected. It made the climb to a million 10 minutes
  faster than before, which is what the last request undid.
- *call*: instead, `Config.LUCK_RARER_SHARE` went from **3.2% to 3.4%**:
  up to 1 in 500,000, a luck socket finds something at least as rare as
  itself on about one nail in 29 (was 31). On two seeds, 3.4% gave 101
  and 104 minutes and 3.6% gave 98 and 106, so 3.4% was kept. The share
  from 1 in 500,000 to a million and past it is unchanged.
- *call*: the Apprentice and the Altar came down in price, because with
  the Lens on they were bought at 95 and 115 minutes instead of 90 and
  105.

**Result** (the game's own `Config`, nonstop with potions, 200 players
a run, four seeds; the mean of the four medians; "before" is the last
section's, from 60 players a run and two seeds):

| First find at least | Before (last section) | Now |
|---|---|---|
| 1 in 1,000 | 29 min | 26.5 min |
| 1 in 10,000 | 45 min | 44 min |
| 1 in 100,000 | 67 min | 66 min |
| 1 in a million | 103 min | **104 min** (101 to 107 by seed) |
| 1 in 10 million | 33 of 60 players by 3 h (55%) | 81, 73, 85 and 88 of 200 by 3 h (41%) |

| Upgrade | Bought at (median), before | Now |
|---|---|---|
| Anvil | 8 min | 8 min |
| Slab Chute | 22 min | 22 min |
| Strongbox | 37 min | 35 min |
| Ember Brazier | 50 min | 48 min |
| Grindstone | 64 min | 62.5 min |
| Cauldron → **Socket Lens** | 77 min | 75.5 min |
| Clockwork Apprentice | 91 min | 90.5 min |
| Moonstone Altar | 106 min | 106 min |
| Potion Shelf | 149 min | 160 min |

- The first 1-in-a-million find is back at about 104 minutes, as asked
  last time, and the early upgrades still come about 14 minutes apart.
- Fewer players reach 1 in 10 million within 3 hours than before (41%
  against 55%). Past a million, the Lens's weaker hand strikes still
  slow the climb, and the luck share there was left as it was. That is
  past the 1-to-1M range the last request covered. The Potion Shelf comes
  about 10 minutes later for the same reason.

**Every upgrade over a week** (24 players, nonstop with potions, 168 h;
"before" is the last section's week run):

| Upgrade | Median time bought, before | Now |
|---|---|---|
| Potion Shelf | 2.5 h | 2.8 h |
| Smith's Statue | 5.6 h | 4.4 h |
| Haggler's Scales | 7.1 h | 6.2 h |
| Night Lantern | 9.1 h | 8.1 h |
| Volcanic Forge Heart | 12 h | 11 h |
| Lucky Horseshoe | 15 h | 14 h |
| Great Bellows | 27 h | 20 h |
| Fortune Wheel | 34 h | 27 h |
| Frost Obelisk | 43 h | 35 h |
| Twin Crucible | 58 h | 49 h |
| Canyon Sundial | 96 h | 69 h |
| Hourglass of Ages | 125 h | 96 h |
| Gilded Grindstone | 162 h (15 of 24 players) | 138 h (24 of 24) |

- The Orrery and the Eternal Flame are still past the week.
- From the Bellows on, upgrades come 15% to 30% sooner than before. The
  coins that went to the Dowsing Rod, Still and Second Cauldron (42.5M
  together) and to the Lens's old price (180M) now go to the rest.
- *call*: the later prices were left as they are. Every stage still has
  an upgrade to work toward, one after another, and the gaps still grow
  steadily (6 to 14 hours apart in the first day, a day or more apart
  later). They can be raised to bring back the old times if you'd like.
- Over the week, the simulated player struck only 0.1% of nails by hand:
  with the Lens on, AUTO breaks everything up to the socket's rarity, and
  past a million few finds are rarer than the socket.


**Profiles.** `Config.PROFILE_VERSION` is now 20. The new migration
(`MIGRATIONS[19]` in `Systems/PlayerData`):

- refunds each removed upgrade a player owns, in coins, at the price it
  first sold for: Cauldron 200,000, Dowsing Rod 3M, Copper Still 4.5M,
  Second Cauldron 35M, Grand Cauldron 2.5B;
- bottles every brew (ready or not) into the potions the player holds;
- drops the brews list and the Dowsing Rod's chosen recipe.

- *call*: the Cauldron is refunded at 200,000, its first price, though it
  was 150,000 in the last version. Anyone who bought it at either price
  gets at least what they paid.
- *call*: the materials the removed upgrades took are not given back.
  They were taken from the stash but stayed in the collection, so no
  found material is lost.
- A player who already owns the Socket Lens keeps it.

The server's StartBrew and CollectBrews remotes, the `/brews` cheat, the
`Logic/Brewing` module, the `CauldronView` screen and `Config.BREWING`
are deleted. `Rng.BOOST` (the Dowsing Rod's stream) is gone, and its
number is not reused. The Long Brews game pass is a different thing (it
makes potions last longer) and is unchanged.

**Checks run.**

- `lune run tests/run`: **5913 passed, 0 failed**.
  - Removed: the Cauldron's recipe and brewing specs, the Dowsing Rod's
    spec, and the brew-slot perk checks.
  - New in `Upgrades.spec`: no Cauldron or brewing upgrade is left; the
    Lens gives `autoSocket` at stage 3 for 150,000 coins and is the
    cheapest of its stage; the Orrery is at stage 9; `Config.BREWING` is
    gone; the profile version is 20.
  - `Parts.spec`: the share checks now expect 3.4% (about 29 nails).
- A scratch run of the v20 migration on test profiles: coins 10 with the
  Cauldron and the Dowsing Rod became 3,200,010; a brew of `luck2` was
  added to the one `luck2` held (2), and a brew of `power3` became one
  `power3`; a brew of an unknown recipe was dropped; `brews` and
  `options.dowse` were cleared and the theme was kept. Odd inputs (an
  `upgrades` that isn't a table, no potions table) didn't break it.
- `stylua --check src tests`: clean. `rojo build`: built.
- Offline renders (the client code run against a mock of Roblox, at
  1920 x 1080): the Market's Potions view shows three pills with the
  clock beside Robux Shop; the Upgrades view lists the Socket Lens sixth,
  at Journeyman, for 150,000 coins.

**Not tested in Studio:**

- the Market's three pills and the moved clock in Studio, and on a phone;
- the v20 migration on a real saved profile;
- how the Lens feels at 75 minutes in play.

### Upgrades switched off; the quick swap for everyone; a real anvil

Requests:

- "have you made the models look better? the anvil dosent look like an
  anvil"
- "remove the upgrades for now. make it such that the auto animation
  upgrade is the default"

The "auto animation upgrade" is the Slab Chute: with AUTO, a broken slab
is swept away and the next one drops at once (`effect = { quickSwap =
true }`).

**What changes for the player**

- There are no upgrades. The Market shows two pills, Potions and Robux
  Shop. The Upgrades view, the workshop props, the forge themes and the
  welcome-back popup are all gone while the switch is off.
- Everyone gets the Chute's quick swap. With AUTO, a broken slab is swept
  away and the next drops at once, as it did with the Chute bought.
- A blow drives a nail as deep as it can, as it did before there were
  upgrades. The "half a nail per blow without the Anvil" rule
  (`Config.HALF_BLOW`) only applies while upgrades are on.
- Upgrades someone already bought stay on their profile but do nothing.
  Nothing is refunded. If the switch goes back on, they come back as they
  were.

**How it is switched off**

- `Config.UPGRADES_ENABLED = false`. `Logic/Upgrades` copies it into
  `Upgrades.enabled`, which the specs can flip, since Config is frozen.
- `Upgrades.none()` is what every player gets: `quickSwap = true`
  always, and `oneBlow = not Upgrades.enabled`.
- `Upgrades.perks` returns `none()` while off. `Upgrades.owned` is false
  for everything, so `Upgrades.theme` is nil and `Upgrades.themes` is
  empty, and the forge shows its own backdrop. `Upgrades.blocker` returns
  `"off"` first.
- Server: buying is refused with "Upgrades aren't in the game right now",
  and the Chute and Lens switches are ignored. The welcome-back already
  did nothing without the Strongbox or the Apprentice.
- `WorkshopMeshes.start` returns before loading the props model. It sets
  the `WorkshopMeshesError` attribute to "upgrades are off" so it's clear
  why nothing loaded. The client places no props when the player owns
  none, so it never waits for the folder.
- `MarketPage`: the pills are Potions (x 317–527) and Robux Shop (540–
  782), with the new-stock clock beside them (798–1072). The Upgrades
  view is not built; its empty frame still exists so the view code needs
  no other change.
- The `/upgrade` and `/away` Studio commands say "Upgrades are switched
  off" instead of doing anything.

**The anvil and the other props**

The props are only seen with upgrades on, so none of this shows in the
game until the switch goes back on. They are uploaded so the repository
and the uploaded model agree.

- **Anvil**, modelled again by hand (no Meshy), after a London-pattern
  anvil. The old one was a box with a dark panel on top, a four-sided
  pyramid under it and a cone stuck on the front.
  - Body: an extruded side outline with bevelled edges. It has a flat
    steel face, a step down at the front and a heel at the back. Its
    underside curves up into the waist.
  - Waist and base: rounded-rectangle sections that pinch in and flare
    out to four feet. The base has arches cut into its long and short
    sides.
  - Horn: 14 sections that go from a squared-off root to a round point,
    curving down a little.
  - Face details: a steel face plate, a square hardy hole and a round
    pritchel hole.
  - It stands on an oak stump with two iron hoops. A hammer rests on the
    face and tongs lean against the side.
  - 3,340 triangles (was 1,614).
- **Socket Lens** remade as a jeweller's bench magnifier. An oak foot and
  brass collar carry a post up to a knee and elbow. The ring is tilted
  25° and has a bezel with 8 rivets. A small stand in front holds a gold
  socket with a red gem.
- **Moonstone Altar**: its silver crescent showed as a full disc (a
  "washing-machine door"). The bevel's insets crossed over at the
  crescent's sharp tips and filled the whole disc. A new `crescent`
  helper builds the faces strip by strip, so it now reads as a crescent.
- The Cauldron, Dowsing Rod, Copper Still, Second Cauldron and Grand
  Cauldron props are gone from `props.py` and from the uploaded model.
  This replaces the earlier *call* that kept them unused in
  `WorkshopAsset`.
- New model: 23 props, 39 meshes, 53,054 triangles (was 51 meshes,
  60,824). The atlas has 4,734 charts at 65.9 texels per stud.
  - Props model 131197877750731 (approved).
  - Atlas 94589006629931. It was still in review when the upload
    finished.
- New helpers in `props.py`: `superellipse`, `bezier`, `extrude` (a side
  outline, smooth within a run and creased between runs) and `crescent`.

**How fast it is now (simulated)**

60 players, playing nonstop, buying potions, no upgrades bought. Median
play time to the first find at least this rare:

| first find at least | before upgrades (5% share, Anvil only) | upgrades on, bought along the way (3.4%) | **upgrades off, quick swap (3.4%)** | upgrades off, 5% | upgrades off, 2.8% | upgrades off, 2.5% |
|---|---|---|---|---|---|---|
| 1 in 1K | 25 min | 23 min | **20 min** | 19 min | 22 min | 22 min |
| 1 in 10K | 43 min | 36 min | **37 min** | 35 min | 42 min | 39 min |
| 1 in 100K | 1.2 h | 53 min | **61 min** | 56 min | 63 min | 63 min |
| 1 in 1M | 1.7 h | 1.4 h | **88 min** | 79 min | 93 min | 93 min |
| 1 in 10M | 3.2 h (37 of 60 got there) | 2.6 h | **154 min** | 155 min | 168 min | 159 min |

- With upgrades off, the first 1-in-a-million find comes at about
  88 minutes. Before there were upgrades it was about 1.7 hours (some
  100 to 105 minutes), so it is now about a quarter of an hour sooner.
- The difference is the quick swap. More nails per minute means more
  rolls per minute.
- Lowering the luck share hardly helps: 2.8% and 2.5% both give
  93 minutes. The pity system and the potions carry most of the climb
  that far.

**Calls**

- *call*: "remove the upgrades for now" was taken to mean switch them off
  and keep the code (as the bosses are, with `Config.BOSSES_ENABLED`),
  not delete them.
- *call*: owned upgrades are kept and nothing is refunded. Coins and
  materials spent on them stay spent.
- *call*: while upgrades are off, a blow drives as deep as it can. The
  two-hit rule only existed to give the Anvil something to do.
- *call*: the quick swap is everyone's even with upgrades on. If they
  come back, the Slab Chute will need a new effect, because what it does
  now everyone already has.
- *call*: the luck share stays at 3.4%. Bringing 1 in a million back to
  about 100 minutes would mean cutting the share below 2.5%. That would
  take away most of the "rarer than your socket" finds the user asked
  for, and would still only win back about 5 minutes.
- *call*: the props model was uploaded again even though nothing shows
  it while upgrades are off, so the repository matches what is on Roblox.

**Checks**

- `lune run tests/run`: 5,918 passed, 0 failed.
  - `Upgrades.spec` switches the upgrades on for its own checks and puts
    the switch back afterwards.
  - A new "switched off" part checks four things: the game ships with
    them off; every profile, owning all or nothing, gets the quick swap
    and the one blow and nothing else; owned upgrades are not in force
    and give no theme; and every purchase is refused with "off".
  - `Run.spec`'s check that a nail takes two half blows now asks for
    `oneBlow = false` itself.
- `stylua --check src tests`: clean. `rojo build`: built.
- Offline render of the Market (the client code against a mock of
  Roblox, 1920 x 1080): two pills, Potions and Robux Shop, with the clock
  beside Robux Shop.
- Prop renders (offline, all four sides) of the old and new Anvil, the
  Lens and the Altar.

**Not tested in Studio:**

- the Market's two pills and the clock in Studio, and on a phone;
- the quick swap for a player who never had the Chute (it is the same
  code path the Chute used);
- the new Anvil, Lens and Altar as Roblox imported them (scale, fit,
  textures). Nothing places them while upgrades are off.

### Luck stops falling at 1%

(Superseded by the next section: the floor is now 0.5%, reached at 1 in
100 million.)

Requests:

- "if i remove the luck scaling off, how long will the gameplay be?"
- "when does it drop to 1%"
- "what happens if you cap the luck descaling to around 1% at 1 in 4.4m
  instead?"
- "send me the place file with this change too"

**What changes**

- A luck socket's chance of finding something at least as rare as
  itself still starts at 3.4% and is 3% at 1 in a million. After that it
  still falls, but now it stops at 1% (once every 100 nails) at about 1 in
  4.4 million and stays there all the way to 1 in 3 billion.
- Before, it kept falling: 0.55% at 1 in 10 million, 0.1% at 1 in 100
  million and 0.022% (once every 4,600 nails) at 1 in 3 billion.
- New `Config.LUCK_SHARE_FLOOR = 0.01`. `Config.luckShare` never returns
  less. Nothing up to 1 in 4.4 million changes.
- Pity follows on its own, because it waits a multiple of the socket's
  own average. A 1-in-100M socket is now owed a rarer find after about 400
  nails in a row without one, instead of about 4,000.

**Simulation** (the scratch progression sim, as before: perfect nonstop
players buying Market potions, upgrades off, 12 players, medians)

| First find at least | Before | With the 1% floor | No fall-off at all (3.4%) |
|---|---|---|---|
| 1 in 1M | 86 min | 86 min | 85 min |
| 1 in 10M | 2.5 h | 2.75 h | 2.2 h |
| 1 in 100M | 7.6 h | 4.6 h | 3.1 h |
| 1 in 1B | 59 h | 6.8 h | 4.7 h |
| 1 in 3B (the top) | 95 h | 7.6 h | 5.2 h |

- Fastest and slowest players to the top: before 62 to 161 h; with the
  floor 5.4 to 10.7 h.
- 1 in 10M reads a little later with the floor (2.75 h against 2.5 h).
  That's noise between runs: nothing changes until 1 in 4.4 million, and
  past it luck only goes up.
- Also simulated for the first question: no luck from hammers at all
  (luck 1, only potions, VIP and the wheel). That reached 1 in 10K in
  9 h and 1 in 100K in 212 h, and no one reached 1 in a million in 1,000
  hours. Not changed in the game.

**Calls**

- *call*: the floor is a flat 1%. The other limit on a socket's luck (the
  nails formula, which grows with rarity) never binds above 1 in 4.4
  million at that share, so the share is exactly 1% from there to the top.
- *call*: the user asked to cap the drop-off, so it is a floor, and the
  climb to a million is untouched.

**Checks**

- `lune run tests/run`: 5,918 passed, 0 failed.
  - `Parts.spec`: the drop-off check now asks for the same rate down to
    1%, 1% from about 1 in 4.4 million (at 1 in 10 million, 100 million,
    400 million, 1 billion, 3 billion and 10 billion), and 100 nails a
    find there. The check of real luck sockets now wants about 1%
    (0.6% to 1.4%) from 1 in 10 million on, instead of under 1%.
- `stylua --check src tests`: clean. `rojo build`: built.

**Not tested in Studio:** nothing shows the share in the UI, so there's
nothing new to look at. The late climb was only checked in the
simulator, not by playing.

### Luck falls to 0.5% at 1 in 100 million, then stays

Request: "how about it scaling to 0.5% at 1 in 100m, and then staying
there?"

**What changes**

- Up to 1 in a million nothing changes: 3.4% to 1 in 500,000, 3% at 1 in a
  million.
- From 1 in a million the share now falls evenly (in decades) to 0.5% at 1
  in 100 million, 2.45 times less each decade: 1.7% at 1 in 4.4 million,
  1.2% at 1 in 10 million, 1% at about 1 in 17 million, 0.8% at 1 in 30
  million.
- From 1 in 100 million to the top it stays at 0.5% (once every 200
  nails).
- `Config.LUCK_SHARE_FLOOR` is now 0.005 and the new
  `Config.LUCK_SHARE_FLOOR_AT = 1e8` says where it is reached.
  `Config.LUCK_SHARE_FALL` (the old steep rate) is gone.
- Pity follows on its own: a 1-in-100M socket is owed a rarer find after
  about 800 nails in a row without one (about 400 with the 1% floor,
  about 4,000 before that).

**Simulation** (same sim and settings as the section above)

| First find at least | Old (kept falling) | 1% floor | 0.5% at 100M (now) |
|---|---|---|---|
| 1 in 1M | 86 min | 86 min | 86 min |
| 1 in 10M | 2.5 h | 2.75 h | 2.3 h |
| 1 in 100M | 7.6 h | 4.6 h | 4.2 h |
| 1 in 1B | 59 h | 6.8 h | 8.6 h |
| 1 in 3B (the top) | 95 h | 7.6 h | 10.2 h |

- Fastest and slowest players to the top: 8.6 to 17.2 h.
- Between 1 in a million and about 1 in 17 million the share is now
  higher than with the 1% floor (and than the old curve), because the
  fall is gentler. That's why 1 in 100 million comes a little sooner.
  Past that it is lower, so the last stretch, 1 in 100 million to the
  top, takes about 6 hours instead of 3.

**Calls**

- *call*: "scaling to 0.5% at 1 in 100m" read as a steady fall from 3% at
  1 in a million to 0.5% at 1 in 100 million (the same factor every
  decade). The old steep rate would have reached 0.5% already at about 1
  in 11 million.
- *call*: the nails formula (the other limit on a socket's luck) never
  binds past 1 in a million at these shares, so the share is exactly as
  above.

**Checks**

- `lune run tests/run`: 5,918 passed, 0 failed.
  - `Parts.spec`: the drop-off check now asks for the same factor each
    decade from 3% to 0.5% at 1 in 100 million, still above 0.5% at 1 in
    90 million, exactly 0.5% and 200 nails a find from 1 in 100 million
    to 1 in 10 billion, and never rising. The check of real luck sockets
    wants 0.3% to 0.7% from 1 in 100 million on.
- `stylua --check src tests`: clean. `rojo build`: built.

**Not tested in Studio:** as above, nothing in the UI shows the share;
only the simulator has played the late game.

### 350 more materials, up to 1 in 100 billion, and 25 rarities

Request: "Make much more materials up to 1 in 100B. You can use meshy for
more slabs, and modify some for others where possible. How long is the
gameplay if the luck scaling is changed such that it scaled down to 1% at
100m and stays there instead?"

Read as: new materials from just past Omega Point (1 in 3 billion, the
rarest until now) up to 1 in 100 billion, at the same spacing as the 200
before them; new Meshy slabs for as many as needed; recolours of existing
Meshy slabs where one is close; and, for the luck question, a simulated
answer only (the game keeps 0.5% at 1 in 100 million).

**The materials** (`tools/add_materials4.py`, run once; `--check` prints
the plan without writing):
- 350 new, 1 in 3,030,000,000 to 1 in 100,000,000,000. Material *i* is
  1 in 3 billion × (100/3)^(*i*/350): each about 1% rarer than the one
  before, as the last 200. Four significant figures.
- The 890 already in the game keep their chances and rarities. 1,240
  materials now, 1,234 in play.
- 50 in each of the seven families, taking turns up the list.
- *call*: each new rarity has a theme its materials are named for:
  royal (Sovereign: Throne Granite, Coronation Ruby, Ermine Mantle...),
  things nobody can put into words (Ineffable: Mumblewood, Nameless
  Beryl...), endless and wide (Boundless: Horizon Copper, Wide Nebula...),
  impossible (Paradox: Darklight Diamond, Round Square, Feather Lead...),
  stories and fates not yet written (Unwritten: Storyegg, Fable Fur,
  Prophecy Stone...), one of a kind (Singular: Firstfire, Single Facet,
  Solo Redwood...), from outside everything (Beyond: Outer Universe,
  Farside Steel... and last, The Last Nail at exactly 1 in 100 billion).
- Each has an accent, a specialty and MaterialFx entries (still off), as
  before; no colour repeats one already in the game.
- *call*: Titan Obsidian (boss-only, bosses still off) moved from 1 in
  3.75 billion to 1 in 125 billion, so it stays past everything in play.

**Rarities**: 25 now. The 18 keep their limits; Omnipotent, the top
until now, ends at 1 in 3,010,000,000. Seven new ones, 50 materials each:

| Rarity | First | Last | Below | Colour |
|---|---|---|---|---|
| Sovereign | Throne Granite (1 in 3,030,000,000) | Nameless Rock (1 in 4,951,000,000) | 1 in 5,000,000,000 | #FF5A36 (vermilion) |
| Ineffable | Mumblewood (1 in 5,001,000,000) | Horizon Teak (1 in 8,170,000,000) | 1 in 8,200,000,000 | #36E0FF (cyan) |
| Boundless | Horizon Copper (1 in 8,252,000,000) | Feather Lead (1 in 13,480,000,000) | 1 in 13,500,000,000 | #FFC21A (gold) |
| Paradox | Darklight Diamond (1 in 13,620,000,000) | Inkdrop Onyx (1 in 22,250,000,000) | 1 in 22,400,000,000 | #B8A6FF (lavender) |
| Unwritten | Storyegg (1 in 22,470,000,000) | Last Dodo Feather (1 in 36,720,000,000) | 1 in 37,000,000,000 | #3D6BFF (ink blue) |
| Singular | Firstfire (1 in 37,090,000,000) | Outer Flame (1 in 60,600,000,000) | 1 in 61,000,000,000 | #FF3D9A (pink) |
| Beyond | Outer Universe (1 in 61,210,000,000) | The Last Nail (1 in 100,000,000,000) | – | #33FF66 (green, rainbow rim) |

What they look like (*calls*, colours picked to differ from the 18):
- the find banner (Client.BannerStyles): rim gradient, name and sparkle
  colour for each; Beyond's rim runs through five colours.
- material cards (Shared.Logic.RarityAura): rim colours for each and how
  far their hue sways: Unwritten 10°, Sovereign 14, Boundless 18,
  Ineffable 22, Singular 26, Paradox 34, Beyond 36.
- text and tags (Client.Forge): a text colour for each; the pale-word ones
  (Ineffable, Boundless, Paradox, Beyond) get a deeper tag pill.
- the Hammer page's stars: up to 25 (`STARS_MAX`); they still shrink to
  fit the same width.

**Looks**: 224 new Meshy slabs, 126 recolours.
- *call* ("modify some for others where possible"): a new material is a
  recolour of an existing Meshy slab of its own family (derive_looks.py,
  as for the 200 before) when one not used as a base yet is within ΔE 8
  (CIE Lab) of its colour, closest pairs first. 126 found one
  (`tools/slabs/derived.json`, now 326 entries).
- The other 224 got new Meshy slabs: 14 trays of 16 (batches 45–58,
  `tools/slabs/tray_batches.py --ids tools/slabs/meshy_new.json 45`
  wrote their prompts into `tray_prompts.json`). Each tray was generated
  once (one image, one 3D model), then split, cleaned and fitted onto the
  game slab with the same tools as batches 1–44 (tray_split, tray_bleed,
  meshy_fit `--shape`).
- All 14 trays came back with 16 slabs each, each slab matching its label
  when the tray photo is put next to the labelled split (checked by eye,
  tray by tray).
- Four trays had the names painted on the slabs (47, 48, 54 and 56). Those
  batches are now in `LETTERED` in `tray_names.py`, which paints the
  letters out before fitting:
  - 47, 48 and 54: found and painted out with the old letter search, except
    lastdodofeather (54), whose letters were faint ghosts a shade off a
    smooth wash. *call*: its flat top is blurred inside a feathered inset
    instead (`FAINT`, `wash()`); primeiron had no letters at all.
  - 56: every name runs in one line along the bottom of the top, so the
    usual box reached the rim and smeared the whole top. *call*: for that
    tray (`BAND`, `band()`) the strip over the name is replaced by the
    strip just above it, shifted down and feathered in at both ends. A
    mirrored copy was tried first and turned diagonal brush strokes into
    chevrons.
- Tray 52 had two slabs (pitlesspeachstone, fullvacuum) welded into the
  tray mesh, so the split found 14. `tray_split.py` now cuts welded slabs
  above the tray floor when only a few are missing (`welded_extra`), and
  keeps a cut piece only where no loose slab stands. Those two are about
  two thirds as tall as the rest before fitting; the fit scales every slab
  to the game block anyway.
- Tray 51 flags burningice and backwardcomet as far from their cell's
  centre in its manifest; both still match their labels.
- All 224 Meshy slabs fitted onto the game slab (none left out, so no
  material fell back to a recolour), and all 350 have slab, top, hammer
  part and cube maps painted. A contact sheet of the 350 colour maps
  showed no names left on any top.
- Three new slabs came out almost white (tone.py's bright end 0.96 to
  0.99: blankdiamond, lonesnowflake, whisperopal), and a near-white slab
  blooms on the bench under the yard's light (the Tone spec caps it at
  0.96). `meshy_looks.py` now darkens a slab's colour and its top evenly,
  in linear light, until the bright end is 0.94 (`BRIGHT_CAP`), so its
  hammer and cube match; those three came down 2.4 to 4.8%.
- A race lost fit entries earlier in the run: two fits running at once
  each read `fit.json`, then wrote back their own copy. The four tools
  that write the shared look files (meshy_fit, derive_looks, meshy_looks,
  cubepaint) now go through `tools/slabs/ledger.py`, which re-reads the
  file at write time, merges, and swaps it in atomically. The recolours'
  fits were redone after the fix.
- Then meshy_looks.py (slab, top and hammer part maps), cubepaint.py,
  upload.py (group 129934499), lookmaps.py and tone.py, as before.
- **Uploads stopped: Roblox answered "User is moderated".** About 620
  images into the Meshy slabs' maps, Open Cloud refused every upload with
  that message: the account the API key belongs to has a moderation
  action on it. Nothing was retried. Where the looks stand:
  - the 126 recolours: every slab, hammer part and cube map uploaded and
    in the game;
  - batches 45–52 (128 Meshy slabs): slab maps uploaded and in the game,
    and 80 of their cubes; none of their hammer part maps;
  - batches 53–58 (96 Meshy slabs): nothing uploaded;
  - whisperopal's slab maps went up before the dimming above, so the game
    has its brighter version until they're sent again.

  A material with no uploaded look shows the game's plain fallback; the
  bench doesn't wait for a look that will never come
  (Shared.Logic.PaintWait.paintIn). The modules were written from what is
  uploaded (`tools/slabs/upload.py write`, `tools/hammers/upload.py
  write`).
- Once the account can upload again: `tools/slabs/upload.py upload
  --group-id 129934499` with the 224 Meshy ids (`tools/slabs/
  meshy_new.json`). It sends only what is missing or changed (by hash),
  then writes the modules. Then `tools/hammers/upload.py write`,
  `tools/lookmaps.py`, `tools/tone.py` and `stylua src tests`.
- The painted maps and the Meshy trays are git-ignored, like the rest of
  `assets/maps` and `tools/slabs/meshy_trays`. Every tray's Meshy task id
  is now in `tools/slabs/meshy_tasks.json`, so a fresh checkout can
  download the trays again rather than generate them again, then rerun
  the steps above.
- Hammer meshes: the game draws the basic hammer (Config.BASIC_HAMMER).
  The 126 recolours list their base's Meshy hammer; the 224 list the
  hammer of the material of their family nearest in colour
  (`tools/slabs/hammer_base.json`). `tools/hammers/upload.py` and
  `tools/tone.py` now read that file too.
- Hit sounds pick themselves from family and Roblox material
  (Shared.MaterialSound), so the new ones need nothing.

**Leaderboards**: Best Material and Best Hammer store a material as its
place in the list (1 to 1,023, ten bits a part). 1,240 don't fit.
- *call*: places past 1,023 share a number with a far commoner material:
  place 1,024 + *k* reuses *k* + 1. Every such pair is more than 100,000
  times apart (the commoner at most 1 in 42,000, the rarer at least 1 in
  3 billion), and the score's level part (its rarity in 0.0001 decades)
  tells which one it is: the decoder tries each material on that number
  and keeps the one whose level matches.
- Old scores decode as before (places under 1,024 didn't change; the
  stores only ever grow).
- Leaderboard.spec: every place fits, every shared pair is 1e5 apart, and
  hammers of the 60 rarest materials go to a score and back unchanged.

**Balance past 1 in 3 billion** (formulas unchanged):
- a fresh hammer's power at 1 in 100 billion: about 832 million (66.6
  million at 1 in 3 billion).
- coins for a break: 251,189 at 1 in 100 billion (61,780 at 3 billion).
- *call*: control's cap went from 1.70 to 1.80. The rarest control
  specialist reaches about 1.79.
- Parts.spec: the luck socket check skips The Last Nail, which has
  nothing rarer to find.

**How long the game is now, and with luck held at 1% from 1 in 100
million** (simulated, not changed in the game):

The scratch progression sim, nonstop play, market potions every restock,
upgrades off, 48 players a run, played to The Last Nail:

| First find at least | Now (0.5% from 1 in 100M) | 1% from 1 in 100M |
|---|---|---|
| 1 in 1 million | 89 min | 89 min |
| 1 in 10 million | 2.4 h | 2.4 h |
| 1 in 100 million | 4.3 h | 3.9 h |
| 1 in 1 billion | 8.8 h | 6.7 h |
| 1 in 3 billion | 11.9 h | 8.4 h |
| 1 in 10 billion | 16.5 h | 11.1 h |
| 1 in 30 billion | 21.9 h | 14.1 h |
| 1 in 100 billion (The Last Nail) | 26 h | 16.6 h |

(Medians of two runs of 48 players each, with different random
sequences; the two runs agreed within about an hour at every row.)

- With the current curve (falls to 0.5% at 1 in 100 million, then stays)
  the climb to 1 in 100 billion takes about 26 hours of play (15 to 39 h from the luckiest player to the unluckiest).
- With the share falling only to 1% at 1 in 100 million and staying
  there, it takes about 16.6 hours (11.6 to 24.7 h): about 9.5 hours (36%) less.
- Up to 1 in a million the two are the same (the curves only part from
  there). The gap is mostly past 1 in 100 million, where the 1% floor
  finds a rarer material twice as often.
- 1 in 3 billion now comes at about 12 h; it was about 10 h when Omega
  Point was the top. Likely because a lucky roll past 3 billion used to
  land on Omega Point and now lands on a rarer slab, which is harder to
  nail without snapping (not checked further).
- *call*: "scaled down to 1% at 100m" read as the same even fall (in
  decades) from 3% at 1 in a million, just ending at 1% instead of 0.5%:
  1.73 times less each decade instead of 2.45.
- At 2 hours a day, about 13 days to the top now, about 8 with the 1%
  floor.
- Not changed in the game: `Config.LUCK_SHARE_FLOOR` is still 0.005. Say
  if the 1% floor should go in.

**Checks run:**
- `lune run tests/run`: 8,016 passed, 3 failed. The three are the look
  specs that want every material's maps uploaded (SlabSkin "has a colour
  map for every material", CubeSkin "has a cube colour map for every
  material", LookMaps "lists every material's slab maps"). They fail
  only for the uploads Roblox refused, and pass once those are sent.
- `stylua --check src tests`: clean. `rojo build`: builds.
- Not run: selene (it needs the network here).

**Not tested in Studio:** the seven new banners, card rims and Forge
tags; the 25-star row; the new slabs, cubes and hammer parts on the bench
and in the menus; the plain fallback on the materials whose looks aren't
uploaded; whether every upload clears review; and the shared leaderboard
places with real OrderedDataStores.

### A slab image flagged by Roblox, and five more taken down to be safe

Roblox's moderation gave the account a **Warning** for "Sexual Content"
on asset 113932581721499, `CubePitlesspeachstone_Color`: the cube (menu
icon) map of Pitless Peachstone, a Meshy slab from tray 52. Its top was
peach-orange with reddish oval "pits" sitting in slits, repeated on every
cube face. That warning is also why Open Cloud started answering "User is
moderated" (see "350 more materials, up to 1 in 100 billion").

**Pitless Peachstone now has a new look.** It is a recolour of
Terracotta (plain peach clay with a few small flecks), made the usual way
(`derived.json`, `derive_looks.py`, `meshy_looks.py`, `cubepaint.py`).
*call*: Slate was tried first and dropped: its hammer-part band mirrors
into bright almond shapes along the shaft, the same kind of motif.
The six old maps are out of `tools/slabs/uploaded.json`, so the game no
longer points at any of them:

| Map | Old asset id |
|---|---|
| CubePitlesspeachstone_Color (the flagged one) | 113932581721499 |
| CubePitlesspeachstone_Normal | 93972332774415 |
| CubePitlesspeachstone_Roughness | 108764556965397 |
| SlabPitlesspeachstone_Color | 118112284249898 |
| SlabPitlesspeachstone_Normal | 128436649089540 |
| SlabPitlesspeachstone_Roughness | 131696381864661 |

**Every other new top was screened.** I went through all 349 new
materials (223 Meshy slabs, 126 recolours), sorted by how much of each
top is skin-toned (a YCbCr skin test). I looked at every top, cube and
hammer-part band, starting with the most skin-toned. I was looking for
the flagged image's mix: flesh tones together with slits, ovals, folds
or hair radiating from a centre. Five more were close enough to be worth
not risking. *call*: replaced all five:

| Material | Why | Was | Now a recolour of |
|---|---|---|---|
| Nameless Coral | pink-red pleats closing on a dark vertical oval, six times on the cube | Meshy slab (tray 52) | Spiritstone |
| Fable Fur | orange fur radiating to a centre; part band of thin vertical spindles | recolour of Fox Spirit Fur | Soapstone |
| Secret Shell | pale flesh tone with a tube shape; red almond slits on its part band | recolour of Wyrm Pearl | Eden Loam |
| Horizon Fire | orange with pale ovals; slit-like part band | recolour of Big Bang Ember | Lavastone |
| Story Egg | cream folds (never uploaded) | Meshy slab, hammer from Eggshell | Asteroid Iron |

- The new bases are older, plain slabs that no other recolour uses. They
  were picked by how calm their tops and part bands are (lowest edge
  energy), then checked by eye. *call*: for Fable Fur, Starriver Silt,
  Frostbirch and Cold Iron were tried first. Starriver Silt's band still
  had spindles, Frostbirch's top has oval knots and a dark slit, and Cold
  Iron's top is an iridescent swirl. Soapstone is plain.
- `docs/replaced_looks.png` shows the six new looks: slab top, cube and
  hammer-part band.
- Every uploaded map of Nameless Coral, Fable Fur, Secret Shell and
  Horizon Fire (33 images) is also out of `uploaded.json`. Their old
  colour maps were: Slab/Cube Namelesscoral 120578765195449 /
  139456343506270; Slab/Part/Cube Fablefur 131192259435204 /
  90484153172223 / 108915890684013; Slab/Part/Cube Secretshell
  131959326359616 / 82472330627734 / 83336039707860; Slab/Part/Cube
  Horizonfire 113378909641604 / 92285631645311 / 125770436274954. The
  normal and roughness ids are in the git history of `uploaded.json`.
- Nameless Coral and Story Egg left `hammer_base.json` (they're in
  `derived.json` now, so their hammers come from the new base like any
  recolour).
- `tools/slabs/meshy_fit.py` now skips any material listed in
  `derived.json`, so a later re-fit can't bring a replaced Meshy slab
  back.
- `meshy_new.json` still lists Pitless Peachstone and Nameless Coral: it
  is the record of which tray each slab came from, and the later trays'
  slots would shift without them.
- Until the new maps are uploaded, these six show the game's plain
  fallback, like the other materials whose looks aren't up yet. No
  upload was tried: the account is under a moderation action. Upload
  only after the warning has been acknowledged on roblox.com, and say
  first.
- Suggested for the user: delete or archive asset 113932581721499 (and
  the other withdrawn ids) in the Creator Dashboard. The game no longer
  uses any of them.

**Checks run:**
- `lune run tests/run`: 8,016 passed, 3 failed: the same three look specs
  as before, which want every material's maps uploaded.
- A grep of `src/` and `assets/{slabs,cubes,parts,hammers}` finds none of
  the 39 withdrawn asset ids.
- Bright ends: 0.055 to 0.951, inside the tone spec's band.
- `stylua --check src tests`: clean. `rojo build`: builds.

**Not tested in Studio:** the plain fallback on these six on the bench
and in the menus.

### The six replaced materials kept; their old images

> "remove the replaced materials as well"
> "dont remove the 6 materials, i mean remove the textures uploaded from
> my account"

- The first line was first read as taking the six materials out of the
  game (bee8fbf). The second corrected that: **the six stay**, with
  their new looks. The removal is undone (`Config`, `MaterialFx`,
  `tools/removed.py`, `derived.json`, `meshy_fit.py` and the catalogue
  spec are back as they were in 05101fc). There are 1,240 materials
  again, each at its old place in the catalogue, so leaderboard scores
  are unaffected. The undone build was never published, so no saved
  game lost one of the six.
- **Which images to remove.** Asked which textures were meant, the user
  chose "The 39 replaced images": the old images of the six, including
  the flagged one (listed under "A slab image flagged by Roblox"). They
  belong to group 129934499, not the personal account, and the game no
  longer uses any of them (none is in `src`, `assets` or the upload
  record).
- **They can't be removed from here.** Open Cloud's archive call
  answered: "not an archivable asset type. Only Audio, Decal, MeshPart,
  and Video assets can be archived." The slab maps are uploaded as the
  Image type, so the 39 have to be taken down by hand in the Creator
  Dashboard, as the group. `tools/slabs/archive.py` was written for this
  and then deleted.
- The six's new looks were never uploaded (the removal kept them out of
  the upload run). They go up after the running upload, and they were
  screened for moderation risk with the other replacements
  (`docs/replaced_looks.png`).

**Checks run:** `lune run tests/run`: 8,016 passed, 3 failed (the three
look specs waiting on uploads). `stylua --check src tests`: clean.

### Uploads finished

Uploads were allowed again once the user acknowledged the warning. A test
upload of Whisperopal's 7 maps went through, then the other 220 materials'
maps (1,362 images), then the six restored materials' new looks (54
images). All were accepted ("Reviewing"); none was refused. Every one of
the 1,240 materials now has slab, cube and hammer-part maps in the game.
Every upload named its materials (see "Not done / limits").

**Checks run:** `lune run tests/run`: 8,019 passed, 0 failed.
`stylua --check src tests`: clean. `rojo build`: OK. None of the 39 old
image ids is in the place file.

**Not tested in Studio:** the newly uploaded looks in game. Images in
"Reviewing" can show blank until Roblox approves them.

### How many more materials for about 200 hours (simulated)

> "how many more slabs do i need to make like this for time played
> requirement of getting all materials to be around 200h?"

The scratch progression sim (nonstop, Market potions every restock,
upgrades off, 3 runs of 8 players, different seeds) on a copy of the game
with made-up materials past 1 in 100 billion at the same 1% a step, up to
1 in 10^20, each copying an existing material's family and specialty.
*call*: `CONTROL_MAX` raised in the copy so no handle hits it, as was done
each time the top moved before. Nothing in the game changed.

| First find at least | Median play time (the three runs) |
|---|---|
| 1 in 100 billion (today's top) | 26 to 28.5 h |
| 1 in 1 trillion | 46 to 52 h |
| 1 in 10 trillion | 85 to 90 h |
| 1 in 100 trillion | 129 to 162 h |
| 1 in 1 quadrillion | 208 to 254 h |

- 200 hours lands at about 1 in 500 trillion: about 850 more materials
  past The Last Nail (231 for each tenfold at 1% a step), about 2,090 in
  all.
- Each tenfold takes longer than the one before (about 21, 39, 56 and 80
  hours), and more nails: the nails get harder faster than the hammers
  get better.
- "Getting all materials": a roll never gives a material much commoner
  than the player's luck, so the ones luck jumps past stop dropping. In
  the sim a player held about two thirds of the materials at 300 hours.
  The 200 hours is the time to the last material, not to a full
  collection.

### 700 more materials, up to 1 in 100 trillion, and 14 rarities

> "make it up to 1 in 100 trillion, make sure not to get any materials
> that might get me restricted again"

Read as: carry the catalogue on from The Last Nail (1 in 100 billion) to
1 in 100 trillion, at the same spacing as before, with names, colours and
looks picked so that nothing is like the image Roblox flagged (see "A
slab image flagged by Roblox"). No Meshy ("Meshy should only be used when
i tell you to"), so every look is a recolour of an existing calm slab.

**The materials** (`tools/add_materials5.py`, plan in
`tools/slabs/new5.json`):
- 700 materials, each about 1% rarer than the one before (the spacing of
  the 550 before them): material *i* is 1 in 100 billion × 1000^(*i*/700),
  four significant figures. The rarest is The Very Last Nail, at exactly
  1 in 100 trillion. There are now 1,940 materials.
- The 1,240 already in the game keep their chances and their places in
  the catalogue (the leaderboards store a material as its place).
- Titan Obsidian, the boss-only material, moves to 1 in 125 trillion, so
  it stays rarer than anything that drops, and from place 1,240 in the
  catalogue to the last. Bosses are off, so no player can hold it.
- Every new material belongs to one of the seven families (stone, metal,
  wood, gem, cosmic, elemental, organic). Hit sounds pick themselves from
  family and Roblox material (Shared.MaterialSound), as before.
- *call*: the descriptions aren't shown in the game any more, so each
  rarity has a few short lines its materials take in turn.

**Rarities**: Beyond, the top until now, gets a limit, and the 700 make
fourteen new rarities of 50 each. Each limit lies halfway (in log)
between the last material of one rarity and the first of the next, as
before.

| Rarity | First | Last | Below | Colour |
|---|---|---|---|---|
| Unbound | Chainbreak Granite (1 in 101 billion) | Runaway Pebble (1 in 163.8 billion) | 1 in 165 billion | #77FF00 |
| Timeless | Grandfather Clock Oak (1 in 165.4 billion) | Century Ring Cedar (1 in 268.3 billion) | 1 in 270 billion | #BF9960 |
| Skyborne | Weathervane Iron (1 in 270.9 billion) | Highwind Gold (1 in 439.4 billion) | 1 in 440 billion | #7FA8D9 |
| Abyssal | Abyss Sapphire (1 in 443.8 billion) | Undertow Tanzanite (1 in 719.7 billion) | 1 in 720 billion | #1F3BBF |
| Colossal | Mastodon Wool (1 in 726.8 billion) | Colossal Leaf (1 in 1.179 trillion) | 1 in 1.18 trillion | #BF6600 |
| Radiant | Living Light (1 in 1.19 trillion) | Radiant Frost (1 in 1.931 trillion) | 1 in 1.94 trillion | #FFF200 |
| Mirrored | Mirror Moon (1 in 1.95 trillion) | Antimatter Shard (1 in 3.162 trillion) | 1 in 3.18 trillion | #C9D4E3 |
| Elder | Eldergranite (1 in 3.194 trillion) | Lichen Elder Rock (1 in 5.179 trillion) | 1 in 5.2 trillion | #8FA61C |
| Genesis | Seed of Forests (1 in 5.231 trillion) | Beginning Birch (1 in 8.483 trillion) | 1 in 8.5 trillion | #FFA6A6 |
| Worldforged | Worldforged Steel (1 in 8.568 trillion) | Rivet Plate (1 in 13.89 trillion) | 1 in 14 trillion | #FF2A00 |
| Starforged | Starforged Diamond (1 in 14.03 trillion) | Starheart Garnet (1 in 22.76 trillion) | 1 in 22.9 trillion | #A033FF |
| Eclipse | Shadow Moth Silk (1 in 22.98 trillion) | Umbral Wool (1 in 37.28 trillion) | 1 in 37.5 trillion | #BF00B3 |
| Apex | Summit Wind (1 in 37.65 trillion) | Cloudpeak Rain (1 in 61.05 trillion) | 1 in 61.4 trillion | #00FFD0 |
| Ultimate | Last Star (1 in 61.66 trillion) | The Very Last Nail (1 in 100 trillion) | – | #FF1A40 |

- *call*: each rarity's names share a theme: set free (Unbound), clocks
  and ages (Timeless), up in the sky (Skyborne), the deep sea (Abyssal),
  giants (Colossal), light and lanterns (Radiant), reflections and twins
  (Mirrored), the very old (Elder), beginnings (Genesis), the smithy of
  worlds (Worldforged), forged in stars (Starforged), shadow and corona
  (Eclipse), summits (Apex) and endings (Ultimate).
- UI tables for the fourteen: banner styles (`Client.BannerStyles`), card
  auras and pulse (`Shared.Logic.RarityAura`), Forge tags and rarity text
  colours (`Client.Forge`). The Hammer page's star row now holds 39
  (`STARS_MAX`), drawn smaller so it is no wider than before.

**Keeping clear of another moderation action.** The flagged image was a
peach-orange top with reddish ovals in slits. *calls*, all aimed at never
making anything like it:
- Names: no name may contain a body part, egg, shell, coral, sponge, pod,
  peach, apricot, fig, plum, flesh, skin, lip, tongue, belly, navel, hip,
  thigh, bud, blossom, petal, fruit, hide, nude, bare or blush (the plan
  script's `BANNED` check fails if one does).
- Material colours: none may fall in the light skin-tone band (warm hue,
  middling saturation, light; `skin_like`).
- Looks: every one is a recolour of a slab already in the game, from a
  pool of bases picked by eye per family (`tools/slabs/pick_bases5.py`,
  `ALLOW`): plain or softly grained tops with no ovals, slits, folds, or
  hair-like strands radiating from a centre. Each material takes the base
  in its pool nearest its colour, at most a few materials a base (176
  bases are used).
- Bases taken out after looking at the first paint: Snowglobe,
  Motherstorm and Emperorstorm (warm folds once recoloured), Whispernebula
  (a soft shape that reads as a face in profile) and Krakenhide (dark,
  wrinkled hide drawn to a point).
- Two soft, blobby bases (Uncharted Planet, Lone Peak Granite) only take
  cool colours, never pink or magenta (`COOL_ONLY`).
- `derive_looks.py` measures how much of a recoloured top falls in a skin
  band, which now also takes in pastel pink and magenta (hue 285° to 45°,
  saturation 0.10 to 0.70, light). Above 5%, the target colour is moved
  deeper and stronger until it isn't. Metal and gem are left alone.
  Widening the band to pink and magenta changed six looks (Free Falcon
  Feather, Glowing Nebula, Antimatter Shard, Plasma Arc, Supernova Shard,
  Umbra Nebula), which are now deep violet and magenta.
- **Screened by eye before upload**: every one of the 700 tops, cubes and
  hammer-part bands was looked at on contact sheets, sorted by a crude
  skin-tone score (`tools/slabs/screen5.py`, which also flags plain brown
  wood and bronze). After the changes above, nothing on the sheets
  showed flesh tones with slits, ovals, folds or radiating hair, or pink
  on soft round shapes. 29 materials changed base and 6 changed colour
  during the screening; all were repainted and looked at again.
- This lowers the chance, it can't rule it out: Roblox's review is its
  own. Every upload is watched, and a refusal stops the run.

**Looks and uploads:**
- `derive_looks.py`, `meshy_looks.py` (slab, top and hammer part maps) and
  `cubepaint.py`, as for the earlier recolours, then `upload.py` to group
  129934499, naming the 700.
- `upload.py` now reuses an uploaded image with the same bytes and
  creator instead of sending it again ("same image" in its log):
  recolours share their base's normal and roughness maps.
- **Uploaded, none refused**: 4,826 new images, every one accepted (77
  already "Approved", the rest "Reviewing"), and 1,495 reuses. The run
  was watched for any line that wasn't an accepted upload; there were
  none. Every one of the 1,940 materials now has slab, cube and
  hammer-part maps in the game.
- Fix: 379 of the 700 recolour a slab that is itself a recolour (or one
  of the round-4 Meshy slabs listed in `hammer_base.json`).
  `tools/hammers/upload.py` (`with_derived`) and `tools/tone.py` only
  looked one step back for the hammer a material wears, so those 379 had
  no hammer mesh or tone. Both now follow the chain back to a material
  with its own hammer. No older material's mesh or tone changed.
- The Looks spec wanted every slab's roughness to be a different image
  (it guards against the time every slab wore one shared matte image).
  With the reuse above, a base and its recolours share one, at most 7
  slabs an image. *call*: the spec now allows sharing only among slabs
  that are recolours of the same original slab (`derived.json`), so the
  old regression would still fail it.

**Leaderboards**: Best Material and Best Hammer store a material as its
place, in ten bits (1 to 1,023), and places past 1,023 shared a number
with a far commoner material. That ran out of partners past place 1,239.
- *call*: the first 1,239 keep the places they always had. Each material
  after them takes the commonest place still holding one material, if
  that material is at least 10,000 times commoner (`Leaderboard.SHARE`).
  A place holds two materials at most, and the score's rarity part still
  tells them apart.
- Old scores decode as before. Leaderboard.spec checks every place fits,
  every shared pair is at least `SHARE` apart, and hammers of the rarest
  materials go to a score and back unchanged.

**Balance**: formulas unchanged. *call*: control's cap goes from 1.80 to
2.05 (`Config.CONTROL_MAX`), just past the rarest handle's (about 2.01),
as each time the top moved. Run.spec's "rarer than every material"
hammers moved from 1e12 to 1e15.

**How long it takes now** (the scratch progression sim, nonstop play,
Market potions every restock, upgrades off, 8 players, 220 hours each):

| First find at least | Median play time | Luckiest | Unluckiest |
|---|---|---|---|
| 1 in 1 million | 86 min | 68 min | 145 min |
| 1 in 100 million | 4.2 h | 3.2 h | 5.3 h |
| 1 in 1 billion | 8.5 h | 6.6 h | 14.5 h |
| 1 in 10 billion | 17.9 h | 11.2 h | 24.9 h |
| 1 in 100 billion (the old top) | 27.8 h | 17.3 h | 41.2 h |
| 1 in 1 trillion | 49.9 h | 37.2 h | 57.8 h |
| 1 in 10 trillion | 83.5 h | 63.7 h | 108 h |
| 1 in 100 trillion (The Very Last Nail) | 130 h | 96.4 h | 149 h |

- At 2 hours a day, about two months to the top.
- Materials found (the sim counts 1,934): half at 21 h, 90% at 100 h,
  99% at 168 h (6 of 8 players); at 220 h a median of 1,923, and no
  player had all of them.
- `Config.LUCK_SHARE_FLOOR` is unchanged (0.005).

**Checks run:**
- `lune run tests/run`: 12,219 passed, 0 failed.
- `stylua --check src tests`: clean. `rojo build`: builds.
- None of the 39 withdrawn image ids is in the place file; every new
  material is in `LookMaps`.
- Not run: selene (it needs the network here).

**Not tested in Studio:** the fourteen new banners, card auras and Forge
tags; the 39-star row on the Hammer page; the 700 new slabs, cubes and
hammer parts on the bench and in the menus (images still in "Reviewing"
can show blank until Roblox approves them); and the new shared
leaderboard places with real OrderedDataStores. Whether Roblox's review
passes every image is up to Roblox.

### Luck falls to 0.1% at 1 in a trillion; Fortune potions removed

Request: "Make it be lowered to 0.1% at 1 trillion, and do a simulation
again", then "Remove fortune potions".

**Luck.** The share of finds rarer than the socket's material
(`Config.luckShare`) was 0.5% from 1 in 100 million to the top.
*Call*: it now falls evenly per decade from 0.5% at 1 in 100 million
(`LUCK_SHARE_FLOOR_AT`) to 0.1% at 1 in a trillion
(`LUCK_SHARE_TRILLION`, `LUCK_SHARE_TRILLION_AT`), then stays at 0.1%.
That is about 0.33% at 1 in a billion and 0.15% at 1 in 100 billion.
Below 1 in 100 million nothing changed. The Parts spec checks the
shares and that they never rise.

**Fortune.** Gone from the potion kinds, the run logic (its queue of
lucky nails), the server, the potion chips, the Potions page and the
QA commands. Profile v21 pays it back in coins, as v15 did for Steady
Hand: a held Legendary one 240,000 and a Mythic one 900,000 (what the
market asked). The Fortune nails a drunk one still owed are paid at
240,000 each, no more than 900,000. *Call*: the shop model keeps the
Fortune bottle's three meshes, unused, rather than upload the model
again only to drop them; the ShopAsset spec lists them as retired.

**Simulation** (the real modules, potions bought every restock, the
daily wheel, no Fortune). A player who never loses a slab, 16 players:

| First find at least | Median | Fastest | Slowest | Median slabs |
|---|---|---|---|---|
| 1 in 1 million | 13 min | 6 min | 21 min | 0.4K |
| 1 in 100 million | 23 min | 16 min | 33 min | 0.8K |
| 1 in 1 billion | 34 min | 17 min | 1.1 h | 1.5K |
| 1 in 10 billion | 52 min | 29 min | 1.6 h | 2.7K |
| 1 in 100 billion | 1.3 h | 52 min | 1.9 h | 4.3K |
| 1 in 1 trillion | 2.1 h | 59 min | 4.4 h | 7.4K |
| 1 in 10 trillion | 3.0 h | 1.6 h | 6.5 h | 10.4K |
| 1 in 100 trillion | 4.1 h | 2.0 h | 7.2 h | 15.2K |

With 0.5% to the top the same player took about 2 hours and 6,600
slabs to 1 in 100 trillion. With Fortune still in (16 players) it was
4.4 hours and 16,400 slabs, the same within noise: in those runs none
of the 204 jumps to a new rarest find came from a Fortune nail.

Two corrections to earlier answers. A first run of 4 never-miss players
seemed to show the climb hadn't slowed (112 minutes); that was noise,
and the 16-player run above is the one to go by. And "about 394,000
slabs" for a 50 ms player to reach 1 in 100 trillion was not a guess:
the earlier simulation's median was 394K slabs (130 hours) at 0.5%.

A player whose taps land within about 50 ms (8 players, up to 30 days of
nonstop play each, the same potions and wheel):

| First find at least | Median | Fastest | Slowest | Median slabs | Before (0.5% to the top) |
|---|---|---|---|---|---|
| 1 in 1 million | 1.5 h | 1.1 h | 2.4 h | 2.3K | 86 min |
| 1 in 100 million | 4.3 h | 3.2 h | 5.3 h | 9.7K | 4.2 h |
| 1 in 1 billion | 9.2 h | 6.0 h | 12.0 h | 25.6K | 8.5 h |
| 1 in 10 billion | 23.3 h | 15.9 h | 32.8 h | 73.1K | 17.9 h |
| 1 in 100 billion | 50.6 h | 39.6 h | 64.2 h | 172K | 27.8 h |
| 1 in 1 trillion | 125 h | 87.2 h | 175 h | 439K | 49.9 h |
| 1 in 10 trillion | 254 h | 212 h | 364 h | 907K | 83.5 h |
| 1 in 100 trillion | 464 h | 324 h | 533 h | 1.65M | 130 h |

So the change hits a 50 ms player much harder than a perfect one: about
3.6 times as long to 1 in 100 trillion (464 hours, about 8 months at 2
hours a day), against about twice as long for a player who never loses a
slab. (Why the gap differs that much wasn't measured.) Up to 1 in
100 million nothing changed (the small gaps there are noise). The old
column is the earlier 8-player run (before Fortune was removed).

### 245 more materials, up to 1 in a quadrillion, and 5 rarities

> "Make more materials to 1 in 1 quadrillion with recolors"

Read as: carry the catalogue on from The Very Last Nail (1 in 100
trillion) to 1 in a quadrillion, every look a recolour of a slab already
in the game (no Meshy), with the same guards against another moderation
action as the 700 before them.

**The materials** (`tools/add_materials6.py`, plan in
`tools/slabs/new6.json`):
- 245 materials: material *i* is 1 in 100 trillion × 10^(*i*/245), four
  significant figures, each about 0.94% rarer than the one before.
  *Call*: a little closer than the 1% of the 700 before them, so the five
  rarities hold 49 each, seven of every family. The rarest is The Final
  Final Nail, at exactly 1 in a quadrillion. There are now 2,185
  materials.
- The 1,940 already in the game keep their chances and places. Titan
  Obsidian, the boss-only material, moves to 1 in 1.25 quadrillion and
  stays last. Bosses are off, so no player can hold it.
- Families, hit sounds and the short rarity lines work as for the 700.

**Rarities**: Ultimate gets a limit, and the 245 make five new rarities
of 49 each, limits halfway (in log) between neighbours as before.

| Rarity | First | Last | Below | Colour |
|---|---|---|---|---|
| Encore | Stage Floor Granite (1 in 100.9 trillion) | Stagelit Galaxy (1 in 158.5 trillion) | 1 in 160 trillion | #D4AF37 |
| Afterglow | Dusk Granite (1 in 160 trillion) | Gloaming Galaxy (1 in 251.2 trillion) | 1 in 252 trillion | #6A4C93 |
| Epilogue | Library Marble (1 in 253.6 trillion) | The End Galaxy (1 in 398.1 trillion) | 1 in 400 trillion | #0077B6 |
| Evermore | Everstone Granite (1 in 401.9 trillion) | Bottomless Void (1 in 631 trillion) | 1 in 634 trillion | #1B998B |
| Omega | Omega Granite (1 in 636.9 trillion) | The Final Final Nail (1 in 1 quadrillion) | – | #CDB4DB |

- *Call*: each rarity's names share a theme: the stage and the curtain
  call (Encore), dusk and the light that lingers (Afterglow), books and
  last pages (Epilogue), things that last for ever (Evermore) and the
  very end (Omega).
- UI tables for the five: banner styles (`Client.BannerStyles`), card
  auras, rims and drift (`Shared.Logic.RarityAura`), Forge tags and
  rarity text colours (`Client.Forge`). The Hammer page's star row holds
  44 (`STARS_MAX`).

**Keeping clear of another moderation action.** The same guards as for
the 700: no name with a `BANNED` word, no colour in the skin-tone band,
no two materials with one colour, and every look a recolour of a base
from the screened pool (`pick_bases5.ALLOW`, `COOL_ONLY`), nearest
colour first, at most a few materials a base
(`tools/slabs/pick_bases6.py`).
- **Screened by eye before upload**: all 245 tops, cubes and hammer-part
  bands on contact sheets (`screen5.py --plan=new6.json`, which now takes
  the plan file), riskiest first.
- *Call*: 13 first picks read as soft folds or blobs in wine, crimson,
  pink, umber or amber, and moved to a plain or hard-edged base in their
  family, colour unchanged (`pick_bases6.OVERRIDE`, applied with
  `--override`): Binding Leather and Closing Curtain Wool to Throne
  Velvet's plain suede; Neverworn Leather and Bookcloth Velvet to
  Peacock Regalia's fine pebble; Omega Feather to Hush Owl Plume; Ribbon
  Marker Silk to Gossamer; Campfire Hickory to Songwood; Sunset
  Sandstone to Hushstone; Spotlight Nebula and Red Sky Dwarf to
  Supercluster Shard's crystal edges; Final Chapter Moon to Last Star
  Standing; Candlelight to Onewind; Afterword Amethyst to Amethyst's cut
  facets. All 13 were repainted and looked at again: none shows folds,
  blobs, ovals or slits now.
- Kept after looking: the faceted rubies and garnets (pink and wine, but
  hard cut-gem edges) and the plain wine velvets.
- This lowers the chance, it can't rule it out: Roblox's review is its
  own.

**Looks and uploads:**
- `derive_looks.py`, `meshy_looks.py` (it fits slabs already made; no
  call to Meshy) and `cubepaint.py`, then `upload.py` to group 129934499.
- `upload.py` now stops at the first failure or rejected asset: a stop
  flag makes every upload still queued send nothing. Before, the other
  three workers would have carried on through the queue.
- 2,205 maps for the 245 (slab, cube and hammer part, colour and
  their other maps): 1,633 uploaded to group 129934499 and 572 reused
  (the same image was already up, from the base). None refused, none
  failed. A container restart stopped the run once; it went on from
  where it stopped, and a dry run afterwards had 0 left to upload.
- *Call*: Omega Feather's colour went from charcoal #36292A to
  #574849. Its slab came out darker than any slab in the game (bright
  end 0.048; the Tone spec wants no slab under 0.05). A recolour sits 7
  Lab L darker than its material's colour but never under L 22, and
  #36292A was already under that floor, so lighter charcoals painted
  the same. #574849 (L 32) paints at L 25: bright end 0.060. It was
  screened again and its three colour maps uploaded again, none
  refused. Its first three images (135714432012094, 102783709303969,
  122511033623322) are unused now, like the 39 (see the limits).

**Leaderboards**: places past 1,023 shared with far commoner materials
(see the 700) ran out again. *Call*: a material with no single place
left takes a third seat in a place already holding two, the place whose
rarer member is commonest first, if it is at least 10,000 times
commoner than the new one (`Leaderboard.SHARE`). 139 places now hold
three; the 1,940 before keep their places (only Titan Obsidian moved,
as it moved in the catalogue). The level part of a score now runs to
1 in 10 quadrillion. Leaderboard.spec checks at most three a place,
every pair in a place at least `SHARE` apart, and that some places hold
three.

**Balance**: formulas unchanged. *Call*: control's cap goes from 2.05
to 2.12 (`Config.CONTROL_MAX`), just past the rarest handle's, as each
time the top moved. Run.spec's "rarer than every material" hammers
moved from 1e15 to 1e16. The luck share stayed at 0.1% past 1 in a
trillion here; the next part lowers it at the top.

**How long to the top.** A never-miss player (8 players, the real
modules, potions every restock, the daily wheel) and one whose taps land
within about 50 ms (8 players, up to 60 days nonstop each), with 0.1%
from 1 in a trillion to the top:

| First find at least | Never misses | Median slabs | 50 ms player | Median slabs |
|---|---|---|---|---|
| 1 in 1 trillion | 2.2 h | 7.8K | 118 h | 412K |
| 1 in 10 trillion | 3.1 h | 11K | 222 h | 784K |
| 1 in 100 trillion | 3.9 h | 14K | 468 h | 1.67M |
| 1 in 1 quadrillion | 4.9 h (1.9 to 7.6) | 18K | 714 h (654 to 941) | 2.54M |

The 50 ms player found half of all materials at about 43 hours and 90%
at about 565 hours; 99% wasn't reached in 60 days. On the way they lost
about 2,700 nails rarer than their socket and kept about 220. The
never-miss player lost none and kept 49.

Why perfect play is that quick: a find rarer than the socket lands
further up by a factor that halves in chance for each doubling, so half
the jumps are at least twice as rare, and one in ten is ten times as
rare. Never losing a slab keeps every one of them.

### Luck falls to 0.01% at 1 in a quadrillion (reverted)

Reverted with the loops (next section): "no need for the 0.01% luck
falling off anymore with this change as well, just keep it at 0.1%".
The share is 0.1% again from 1 in a trillion on, through every loop;
`LUCK_SHARE_QUADRILLION` and `LUCK_SHARE_QUADRILLION_AT` are gone. What
follows is kept as the record of what was tried.

Request: "Let it fall to 0.01% at 1 in quadrillion, how long will it
take?", then "No need to simulate the 50ms ones".

**Luck.** The share of finds rarer than the socket's material
(`Config.luckShare`) stayed at 0.1% from 1 in a trillion to the top.
*Call*: it now falls evenly per decade from 0.1% at 1 in a trillion to
0.01% at 1 in a quadrillion (`LUCK_SHARE_QUADRILLION`,
`LUCK_SHARE_QUADRILLION_AT`), 2.15 times less a decade: about 0.046% at
1 in 10 trillion and 0.022% at 1 in 100 trillion, then 0.01% to the
top. Pity follows the share: one guaranteed rarer find in 1,000 at 1
in a trillion, one in 10,000 from 1 in a quadrillion on. Below 1 in a
trillion nothing changed. The Parts spec checks the shares, the
per-decade ratio and that the share never rises or drops under 0.01%.

**Simulation**, never-miss only (24 players, otherwise as above):

| First find at least | Median | Fastest | Slowest | Median slabs | Before (0.1%) |
|---|---|---|---|---|---|
| 1 in 1 trillion | 2.0 h | 33 min | 4.6 h | 6.3K | 2.2 h |
| 1 in 10 trillion | 2.6 h | 1.4 h | 7.1 h | 9.2K | 3.1 h |
| 1 in 100 trillion | 5.5 h | 1.9 h | 12.3 h | 21K | 3.9 h |
| 1 in 1 quadrillion | 8.9 h | 3.6 h | 33.1 h | 34K | 4.9 h |

Half the players took 6.8 to 14.5 hours to 1 in a quadrillion. Up to 1
in a trillion nothing changed; the small gaps there are noise (8
players before, 24 now). The climb slows less than the share alone
would say (ten times fewer rarer finds at the top, under twice as
long); why wasn't measured. The 50 ms player was not simulated with
this change, at the user's request ("No need to simulate the 50ms
ones"); with 0.1% at the top they took 714 hours.

**Checks run:**
- Specs (Lune, `tests/run.luau`): 13,682 passed, 0 failed. A first
  run failed one: Tone's "keeps every slab between black and white",
  from Omega Feather (fixed above).
- `stylua --check src tests`: clean.
- `rojo build`: builds.
- Selene needs the network here; not run.

**Not tested in Studio:** the five new banners, card auras and Forge
tags; the 44-star row on the Hammer page; the 245 new slabs, cubes and
hammer parts on the bench and in the menus (images still in "Reviewing"
can show blank until Roblox approves them); and the three-to-a-place
leaderboard seats with real OrderedDataStores. Whether Roblox's review
passes every image is up to Roblox. The 0.01% share at the top has only
been played in the simulation.

### The loops: Transcendent, Omnipotent and ten more past 1 in a quadrillion

Request: "after 1 in 1 quadrillion, make the track of materials start
over, but with Transcendent x, where x is the material so that it
infinitely loops, the rarity and stats still going up, starting from 1
in 1 quadrillion. After transcendent, it is Omnipotent, then 10 more
words, then goes back to Transcendent (2) x, then repeats", and "no
need for the 0.01% luck falling off anymore with this change as well,
just keep it at 0.1%".

**The track again.** Past The Final Final Nail (1 in a quadrillion,
the rarest non-boss material) the 2,179 non-boss materials come round
again (`Config.LOOP_TRACK`), Balsa first: Transcendent Balsa ...
Transcendent The Final Final Nail, then Omnipotent Balsa, and so on.
*Call*: the ten words after Omnipotent are Ascendant, Empyrean,
Supreme, Hallowed, Sublime, Paramount, Immortal, Almighty,
Unfathomable and Zenith (`Config.LOOP_WORDS`). After Zenith the words
start over with their round: "Transcendent (2) Balsa"
(`Config.loopWord`).

**Chances.** *Call*: each loop is the base track a quadrillion times
rarer (`Config.LOOP_SPAN` = 10^15), so a material's chance in loop n is
its base chance × 10^15n (`Config.loopChance`). Transcendent Balsa is 1
in 2 quadrillion, just past The Final Final Nail, and every loop starts
just past where the one before ends. The two bosses past 1 in a
quadrillion (bosses are off) don't loop.

**Where it stops.** (Superseded: the loops are now endless, see
"Endless loops" below.) A Roblox number holds up to about 1.8 × 10^308.
The 19th loop, Sublime (2), ends at 1 in 10^300 (`Config.LOOP_TOP`);
the 20th would end past 10^308 and its chances would turn into
infinity. *Call*: the loops stop after the 19th (`Config.LOOP_MAX`),
at Sublime (2) The Final Final Nail, rather than end partway through a
loop. Going on for ever would need every chance, luck and stat kept as
a big number (a mantissa and an exponent) through the roll, the stats,
the leaderboard and the formats: a rewrite of most of the logic. 41,401
loop materials are on the way, over 285 more decades of rarity.

**What a loop material is.** It isn't in `Config.MATERIALS`: it is made
the first time it's asked for (`Config.MATERIAL_BY_ID` and
`Config.RARITY_BY_ID` look it up), as its base material with the
loop's name, chance, `base` and `loop`, and kept. Its id is
`"<base>+<loop>"` (`balsa+1`, `thefinalfinalnail+19`): one spelling
only, so a stash can't hold the same material twice. Profiles, the
stash, the hammer's parts and the server's checks (`Parts.valid`,
`Materials.exists`) take loop ids like any other, so the profile
version didn't change.

**Looks.** *Call*: a loop material wears its base's slab, cube, hammer
part, hit sound and live look; no new images were uploaded. Its rarity
is the base rarity under the loop's word ("Transcendent Common",
"Sublime (2) Omega"), in the base rarity's colour, banner style, gem,
card aura and tag (`Materials.rarityLook`, `Forge.rarityLook`). It is
ordered after every rarity of the loops before it. Things sized or
picked by a rarity's place, such as the hammer's size, the Hammer
page's stars and the banner's sound and burst, count a loop rarity as
the base track's rarest.

**Rolling.** The roll (`Materials.roll`) now runs from Balsa through
every loop, so luck past 1 in a quadrillion finds loop materials; the
odds still sum to one. AUTO's reach, pity, the next-rarer hint and the
Materials page work the same way through the loops (`Materials.after`,
`Materials.nextRarer`).

**Stats.** Power, luck and control keep rising with the chance:
- A loop part's luck is about 10^297 at the top.
- Control climbs to about 3.2 at the end of the first loop and 22.6 at
  the top. `Config.CONTROL_MAX` is now set from the top (22.64). (Removed
  with the endless loops: control has no cap now.)
- Timing windows on loop nails can get narrower than the base track's
  floor, by as much as a handle of the nail's own material out-controls
  the base track's rarest (`Run.windowFloor`). A handle as rare as the
  nail keeps the windows as wide as the base track's rarest handle
  gets; an older handle falls further behind the rarer the loop nail.

**Luck share.** 0.1% from 1 in a trillion, through every loop (the
0.01% fall is reverted).

**Leaderboards.** The Best Material and Best Hammer boards keep their
scores in whole numbers under 2^53:
- A loop material takes its base's place. The score's rarity says
  which loop it is, since materials sharing a place are far enough
  apart in rarity.
- The highest score is about 3.3 × 10^15.
- A hammer's score keeps its rarity exactly, but not which part is in
  which loop. *Call*: it reads back with the loops split evenly among
  the three parts (any extra to the socket, then the head). A hammer
  of three Transcendent parts reads back as itself; a mixed one may
  read back with its loops moved between parts.

**Numbers.** Chances from 1 in 10^16 are written short ("1 in 2Qa",
"1 in 3.5No"). The names run up to Vg (10^63); past it they are written
as a power of ten ("1 in 4.2e75").

**Elsewhere.** A hammer of three identical loop parts is named
"Transcendent Balsa Hammer". The Stats page counts loop kinds apart
("1,234 of 2,185 materials · 12 in loops"). `/materials n loop` (Studio
cheat) gives n of every material of a loop.

**Checks run:**
- Specs (Lune, `tests/run.luau`): 13,695 passed, 0 failed. The new Loops
  spec covers names and rounds, chances, the one spelling, looks and
  rarities, rolling across the loop boundaries, `after` and
  `nextRarer`, the odds summing to one, the stats, hammer names, the
  leaderboard round trips and the number formats. Specs that assumed
  nothing past 1 in a quadrillion (Materials, Parts, Pity) were updated.
- `stylua --check src tests`: clean.
- `rojo build`: builds.
- Selene needs the network here; not run.

**Not done:** how long the loops take to climb hasn't been simulated.
At 0.1% the base track took a never-miss player about 4.9 hours to 1 in
a quadrillion; each loop spans the same 15 decades.

**Not tested in Studio:** loop materials on the bench, in the menus and
in banners; the leaderboards with loop scores; the cheat command. None
of the loops have been played.

### Endless loops

Request, verbatim: "Make loops endless" (after "how can the game math
handle bigger numbers?").

**How the numbers go past 10^308.** Every "1 in X" that can outgrow a
Roblox number also carries its size as *decades*: how many zeros it has,
its log10 (`Config.decades`). A material has `decades` beside `chance`;
a hammer's parts, its template and the bench's stats carry
`powerDecades`, `luckDecades`, `strikeDecades`, `rankDecades`,
`handleDecades` and `socketDecades` beside the numbers. *Call*: a number
that still fits keeps its exact old maths, so the base track and the
first 20 loops play exactly as before; the decades take over only where a
number has become infinite (`math.huge`), from the 20th loop's rarer
materials on. Decades stay exact to about seven significant figures even
at 10^150,000,000, far finer than one material's step.

**How far.** *Call*: ten million loops (`Config.LOOP_MAX` = 10,000,000),
ending at "Empyrean (833334) The Final Final Nail", 1 in 10^150,000,015
(`Config.LOOP_TOP_DECADES`). That is endless in practice: each loop is 15
decades, and the climb through one takes hours. A hard end keeps every
score, id and save finite. Loop ids stay "<base>+<loop>"; the lookups read
the loop from the id instead of walking every loop, so nothing in the game
counts through ten million of anything.

**What uses decades** (all in `src/shared/Logic`):
- The roll (`Materials.roll(luck, u, luckDecades)`) finds the loop by its
  decades, then the material in it by a binary search; the odds still sum
  to one (`Materials.odds`). `Materials.after`, `nextRarer`, `rarityOf`
  and `loopAtDecades` work the same way.
- Parts: `Parts.powerDecades`, `luckDecades`, `scoreDecades`, `ratio`;
  sorting and Auto Add compare by decades once numbers run out.
- Hammers: `Build.decades` (the parts' decades averaged); the template's
  rarity, rank and handle rank by decades.
- The bench (`Stats.withPower`, `Run`): strike against hardness, the
  one-hit ease, the gaps to the head and handle, the timing windows' floor,
  AUTO's reach (`Run.autoReachDecades`, `Run.autoTakes`) and pity
  (`Pity.limit`, `owed`, `rarer` with decades).
- Offline finds (`Offline.gains` with the luck's and reach's decades).
- Number formats: past a number, "1 in 4.2e1,234" (`Format.decades`;
  `Format.chance`, `short`, `number`, `times` and `reachCaption` take the
  decades). The luck pill, AUTO caption, banners, cards, the Hammer page's
  power and luck, the leaderboard and the welcome-back list pass them.

**Control has no cap** now (`Config.CONTROL_MAX` removed): it keeps
growing, x22.6 at the 19th loop, x1,082 at the 1,000th, about x10.8
million at the last (`Config.controlAtDecades`). The windows' floor
(`Run.windowFloor`) narrows by the same amount, so a hammer as rare as the
nail keeps the same windows in every loop (checked at loops 1, 19, 21,
100, 1,000, 100,000 and 10,000,000: perfect 0.0325, good 0.0618, about
20 full-combo strikes on its own material).

**Saved numbers stay finite.**
- Coins: *call*, a break pays no more than a 1-in-10^300 material's
  (`Config.COIN_TOP`), about 1e121 coins, so wallets can always be saved.
- `profile.rarest` is kept at most 10^308 (`Drops`).
- The revive product covers loop materials too (`Market.retryCredit`).

**Leaderboards.** Scores stay whole numbers under 2^53.
- Best Material: exact for every loop, to the last (about 1.5 × 10^15).
- Best Hammer: exact steps to 1 in 10^800, so every score saved before
  keeps its meaning. *Call*: past that its steps widen evenly in log terms
  (`Leaderboard.hammerLevel`), up to the last loop's rarest hammer. It
  names the hammer to about 1 in 10^160,000; past that it shows the rarity
  alone, and the last two loops' hammers share a score.

**Checks run:**
- Specs (Lune, `tests/run.luau`): full suite 13,704 passed, 1 failed
  (a new Parts test that picked a loop-20 material already past a number);
  fixed, and the Parts and Loops specs then passed (41). The Loops spec was
  rewritten to sample loops (1, 2, 12, 13, 19 to 22, 100, 1,000, 12,345,
  999,999 and the last two) instead of walking all of them. It checks
  names and rounds to the last loop, chances and decades, the one spelling,
  rarities by decades, rolling past 10^308, `after` and `nextRarer`, the
  odds summing to one at luck 10^5,000 and 10^100,000,000, power, luck and
  control, the curves by decades against the curves by number, hammers,
  strikes and windows at the bench, AUTO, pity, coins, offline rolls, the
  leaderboard round trips and the number formats.
- `stylua --check src tests`: clean. `rojo build`: builds. Selene needs
  the network here; not run.

**Not tested in Studio:** none of the loops have been played. Banners,
the luck pill and AUTO caption with "e" numbers, the Hammer page with
loop parts, and leaderboard seats with loop scores are untested. How long
the loops take to climb hasn't been simulated.

### Growth Rings: an endless skill tree (removed)

Removed on request ("Remove the skill tree. Make a sandbox"); see "The sandbox"
below. Profile v23 puts the materials that were set in the tree's layout in
use back in the stash. What follows is how it was.

Request, verbatim: "What upgrade system/skill tree that is infinite and
customizable that can i add alongside the hammer system?", then "Build
it" to the first version pitched: the tree, inlays, three knots, saved
layouts and free resets, with no luck in it.

**What it is.** A new sidebar tab, Rings, after Hammer: the end of a cut
log. You start at its centre and grow outward, ring by ring, buying nodes
that touch one you own. It also gives the spare materials in the stash a
use. The rules are in `Logic/Rings`, the numbers in `Config.RINGS`.

**Endless.** Rings are made by rule from their number, not listed: 7
nodes in the first, 14 in the second, 21 in every one after. A profile
has one point for every tenfold rarer its rarest break is: 15 on the base
track and 15 more each loop. *Call*: points stop at 1,500 (100 loops) so
saves stay small. Points are counted from what has been broken, so
players who are already far along have theirs from the first join.

**Seven branches**, one a material family:

| Branch | Family | What it does | Shape |
|---|---|---|---|
| Rhythm | wood | Combo builds faster | grows with the log |
| Backbone | stone | Off-center hits bend nails less | nears 50% |
| Reach | metal | AUTO takes rarer nails | grows with the log |
| Facets | gem | Chance to find two | nears 25% |
| Embers | elemental | Combo kept after a miss | nears 60% |
| Patience | organic | A sure rare find comes sooner | nears 35% |
| Windfall | cosmic | More gold | grows with the log |

No branch raises luck. Patience shortens the wait for the sure rarer
find, up to 35%.

**Inlays** are sockets in the tree for a spare material. Its family picks
the branch it adds to, wherever the socket stands, and its rarity the
strength: log2(2 + decades), so 2 at 1 in 100 and 4 at 1 in 100 trillion
(`Rings.worth`). *Call*: all seven families work, not the four pitched;
the other three cost nothing more to build. Taking a material out, or
changing it, gives it back.

**Knots** change how you play. They stand on every third ring, a stronger
version each time, and are switched on and off freely:

| Knot | Does | Costs |
|---|---|---|
| Follow-Through | A blow's leftover force hits the next nail (x1.5 at first), which drops in at once | AUTO is off |
| Glass Nail | Perfect hits drive twice as deep at first | One off-center hit snaps the nail |
| Two Slabs | Before the first hit, swap your slab for a second one | The sure rare find takes twice as long |

*Call*: the second slab is rolled with twice the luck (up to x5 in later
rings) but is never rarer than the socket's material. A second roll that
could land past the socket would be a luck upgrade. *Call*: three knots
can be on at once, which with three in the game is all of them; the limit
starts to matter when more are added.

**Layouts and resets.** Three saved layouts, each spending the same
points; changing layout moves its inlays out of and into the stash.
Resets, giving a node back and changing layout are free.

**The page** (`Screens/RingsPage`): four rings at a time with Inner and
Outer, the seven totals, a tapped node's details, a chooser for inlays
sorted rarest first with what each would add, the knots, the layouts and
Reset (asks "Sure?"). On phones the log is drawn twice as big and dragged.
*Call*: it is drawn from the game's own shapes and icons, with nothing
uploaded. The sidebar's rows are a little shorter so eight fit in the
same banner.

**At the bench.** With Two Slabs on, a button left of STRIKE shows the
other slab, its name and odds; a tap swaps them until the first hit (E on
a keyboard, X on a gamepad; *call*). While it is there, the potion
bottles stop short of it. The swap shows at once and the
server checks it. AUTO's caption says "Not with Follow-Through" while
that knot is on.

**Server.** `Systems/Rings` checks every change; seven new remotes, all
rate limited. Profiles are version 22; a saved tree is cleaned on load
(`Rings.clean`): nodes that don't join up or cost more than the points
are dropped and their inlays go back to the stash. Studio cheat:
`/rings n` gives points as for a 1 in 10^n break, `/rings 0` clears them.

**Simulation**, never-miss only, 48 players each to the top of the base
track, the real modules, potions every restock and the daily wheel, all
15 points spent as they come:

| Tree | First 1 in 1 trillion | First 1 in 1 quadrillion | Slabs an hour |
|---|---|---|---|
| None | 122 min | 4.2 h | 3,670 |
| All seven branches | 112 min | 4.1 h | 3,760 |
| Patience and Rhythm | 117 min | 4.2 h | 3,650 |
| Glass Nail | 109 min | 3.9 h | 3,990 |
| Follow-Through | 100 min | 3.5 h | 4,350 |
| Follow-Through and Glass Nail | 98 min | 3.5 h | 4,400 |
| All three knots | 101 min | 3.7 h | 4,250 |
| Two Slabs | 139 min | 5.4 h | 2,930 |

Rows with a knot also grow the branches on the way to it and spend what is
left there (Rhythm and Reach for Glass Nail, Rhythm and Patience for
Follow-Through, Rhythm and Embers for Two Slabs).

These are medians and the spread between players is wide (1.8 to 7.6
hours with no tree), so a gap of 0.1 or 0.2 h is noise. The players in
Two Slabs always took the rarer slab, which takes more hits; that is why
it is slower. Slabs needed stay at about 16,000 in every row: the tree
changes how fast slabs go by, not how lucky they are.

Through the first loop as well (12 players each, to 1 in 10^30, up to 30
points): 17.7 h with no tree, 15.1 h with Follow-Through, 14.6 h with all
three knots.

A never-miss player gets little from the branches alone, since most
slabs take them one blow. Embers, Backbone and part of Rhythm only matter
to players who miss, and those were not simulated ("No need to simulate
the 50ms ones").

**Checks run:**
- Specs (Lune, `tests/run`): 13,747 passed, 0 failed. The new Rings spec (42)
  covers the ring rules, points, buying, giving back, inlays, knots,
  layouts, resets, the effects' limits, the words, cleaning saves, and
  the three knots at the bench.
- `stylua --check src tests`: clean. `rojo build`: builds. Selene needs
  the network here; not run.
- Offline renders of the page (three states at 1920x1080, two at a phone's
  844x390) and of the bench with the knots on, at both sizes. They led to
  the layouts moving to the bottom row (a phone's coins covered them) and
  to the potion bottles stopping short of the swap button.

**Not tested in Studio:** none of it has been played. The remotes, the
page's animation and dragging, the swap's pop-in, how Follow-Through
feels, and saves moving to version 22 are all untested in a live server.

### The sandbox

Switched off for now on request; see "Augment tokens and augments" below.
What follows is how it was, and still is with `Config.SANDBOX_ENABLED` on.

Request, verbatim: "Remove the skill tree. Make a sandbox. Players can put
down materials they break as blocks like in minecraft, and craft functional
items. The first is a crafting table, and more functional items with recipes
containing materials up to 1 in a quadrillion. Examples of these items could
be torches, doors, elevators, npc spawners, fountains, ships, block painters,
etc. Look at minecraft and its popular mods for reference. Players can also
upgrade plot size with money." Then: "Make the world a flat place with just
player plots, no need for more decor", and "For in world cubes, you can make
them simple 6 face cubes, and the textures should seamlessly loop with each
other like in minecraft".

*Calls* below are decisions the request left open.

**Getting there.** The sidebar's Sandbox tab (where Rings was) fades you out
to your plot; Work brings you back to the bench. *Calls*: AUTO goes on
striking, silently, while you are out, the coin pill shows there, and the
first-join tutorial waits until you are back.

**The world** is one flat field of grass with a square plot for each player
and nothing else. *Call*: the plaza is switched off (`Config.PLAZA_ENABLED
= false`), code and models kept.

**Blocks.** Every material you hold can be placed, one slab a block, and
breaking it gives the slab back, always. A block is a plain cube, 4 studs a
side, all six faces wearing the material's tile. The tiles come from the
slab textures with their edges matched, so a wall of one material has no
seams. Sixteen tiles share a sheet, and each shape was made once for each
place on a sheet, so many blocks draw together. Looped materials wear their
base's tile. Blocks shut in on all sides aren't drawn. A block needs the
floor or another block beside it, as in Minecraft, and stays if that goes.

**Building.** A hotbar of nine: the hammer, which breaks, and eight places.

| | Mouse and keys | Touch | Gamepad |
|---|---|---|---|
| Place, use | click | tap | R2 |
| Break | hammer in hand, or hold on a usable thing | press and hold | R2 with the hammer |
| Choose | 1–9; middle click picks a block | tap the hotbar | L1, R1 |
| Turn | R | button | X |
| Backpack | B | button | Y |
| Wand width | V | button | button |
| Ride a lift | Space up, C down | buttons | A, d-pad down |

*Calls*: the first visit fills the hotbar with what you have most of. Your
own edits show at once and are put right if the server says no.

**Crafting.** 57 things from three benches, each made at the one before. A
need names a family and how rare, never one exact material, and always takes
your commonest slabs that will do; the page shows which. (*Call*: with 2,185
materials, a recipe naming one would mean waiting on luck.)

| Made at | Rarest slab needed | Things |
|---|---|---|
| Hand | any | Crafting Table |
| Crafting Table | any | Planks, Stone Bricks, Metal Plating, Cloth, Glass, Half Block, Stairs, Fence, Ladder, Torch, Door, Fence Gate, Chair, Dining Table, Bed |
| | 1 in 10 | Roof Tiles, Bookshelf, Flower Box, Campfire, Lever |
| | 1 in 100 | Pressure Plate, Spark Wire, Lamp, Bell, Note Block, Bounce Pad, Block Painter |
| | 1 in 1K | Display Stand, Critter Nest, Speed Pad, Fountain |
| | 1 in 10K | Elevator |
| | 1 in 100K | Machine Bench |
| Machine Bench | 1 in 100K | Conveyor Belt, Jukebox |
| | 1 in 1M | Builder's Wand (3 in a row), Updraft Fan, Hover Skiff, Launch Cannon |
| | 1 in 10M | Villager Spawner, Glider, Firework Launcher, Sky Dial |
| | 1 in 100M | Waystone, Party Floor, Golem Spawner |
| | 1 in 1B | Star Table |
| Star Table | 1 in 10B | Sky Ship |
| | 1 in 100B | Grand Wand (5 by 5), Beacon |
| | 1 in 1T | Weather Machine |
| | 1 in 10T | Jetpack, Gravity Core |
| | 1 in 100T | Dragon Spawner, Titan Airship |
| | 1 in 1 quadrillion | Pocket Star |

What they do is in `Shared/SandboxItems`, one line each. Levers, plates and
wire switch doors, gates, campfires, lamps, bells, note blocks, fountains,
fans, fireworks, party floors, beacons, gravity cores and pocket stars. The
painter paints any block in 16 dyes or as any material you
have found, for nothing.

*Calls*, for the game's balance: nothing in the sandbox breaks slabs, earns
coins or changes luck, so there are no automatic miners. And there are no
signs with free text, which would need moderating.

**References.** Minecraft for blocks, the bench, doors, note blocks, beacons
and wire; its mods for the kinds of machine (elevators, wands, conveyor
belts, waystones, airships, jetpacks). Only the ideas: names, models and
textures are this game's own.

**Plot sizes**, bought with coins on the Plot page:

| Side (blocks) | Block limit | Price |
|---|---|---|
| 12 | 600 | free |
| 16 | 1,000 | 10K |
| 20 | 1,400 | 100K |
| 24 | 1,900 | 750K |
| 28 | 2,400 | 5M |
| 32 | 3,000 | 40M |
| 36 | 3,600 | 300M |
| 40 | 4,500 | 2.5B |

All are 40 blocks high. Together they cost 2.85B. *Calls*: every number. In
the climb simulation a player who never misses has earned (median) 19M coins
after 1 hour, about 200M after 2 and 1.4B after 4, so spending only on the
plot buys the 28 within the first hour and the 40 at about four and a half,
near the first 1 in 1 quadrillion. Growing keeps what is built where it is.

**Other players.** You can walk, ride and use things on anyone's plot, and
only build on your own. Weather, sky and gravity are those of the plot you
stand on.

**What a device draws.** The plot you are at first, then yours, then the
nearest, as many as fit 22,000 parts, or 7,000 on a phone; the rest show only
their beacons' beams. A few milliseconds of drawing a frame, and nothing at
the bench. Of what is drawn, the nearest 300 things move (120 on a phone), 40
lights are lit (14), and 8 rockets fly at once (4). One plot's switches can
work 160 things a second, with 600 saved up, since everyone near redraws
each: a lever on hundreds of lamps can be flipped twice at once and then has
to rest a moment. All *calls*.

**How it is built.**

| Part | Where |
|---|---|
| Rules, sizes, dyes | `Shared/SandboxRules` |
| Items and recipes | `Shared/SandboxItems` |
| The grid, its text for saving, what may go where | `Shared/Logic/Plot` |
| Recipes, switches, where a click puts things, animals' walks | `Shared/Logic/{Crafting,Wiring,Aim,Critters}` |
| Tiles and shapes, item models | `Shared/SandboxSkin`, `SandboxAsset`, `SandboxModels` |
| Every request checked, plots kept and saved, ships | `Server/Systems/Sandbox` |
| Drawing plots, building, working things, sky | `Client/Sandbox/*`, `Client/Controllers/Sandbox` |
| Backpack, crafting, paint and plot page | `Client/Screens/SandboxPage` |
| Tile sheets and block shapes | `tools/sandbox` |

The server owns every plot. A client asks to place, break, paint, use or
craft; the server checks the rate, the reach, the owner, the stock and the
grid, then tells whoever is out on the field. A plot is saved in the profile
as a list of kinds and seven letters or so a block (a full one is well under
the save limit). The text is written in the same moment as the rest of the
profile goes to the store, so a save that has to be tried again can't mix an
old plot with a new stash. Profile v23 adds `sandbox = { size, items, plot,
bar }`.

Raise `PROFILE_VERSION` whenever a material is added: an old server still
running beside the new one would drop it from a plot. (Items it doesn't know
go into the stash and are kept there, unseen.)

Test commands: `/items 5`, `/plot 8`, and `/resetdata` clears the plot too.

**Checks run.** The specs (`Sandbox.spec` covers the grid, its text,
recipes, wiring, aiming and prices). Offline, the real server and client code
against stand-ins for Roblox: every item placed, used and broken; doors,
lifts, pads, wands, paint, ships, wings; 0.15 s of lag; requests a cheat
might send; visiting; a v22 save brought up to v23, left and rejoined. An
independent review then found twelve faults, all fixed; ten were reproduced
that way on the old code first and are gone in the new. The hotbar and every page were rendered at
desktop, phone or tablet size.

**Not tested in Studio.** Nothing here has run in Roblox itself. Worth
looking at first: how the tiles meet on real blocks, walking up stairs and
ladders, how ships and wings feel, the frame rate of a big plot on a phone,
and two players on one plot.

### Augment tokens and augments

Request, verbatim: "Fix  it, and also remove the sandbox for now. Make
augument tokens. These appear 1 in 100, 1 in 1000, 1 in 10000 and 1 in
100000, and arent affected by luck or power. Use meshy for these, they
should be shaped as circles rather than usual slabs. Tokens  can be used to
be exchanged for equippable auguments, which is seen in a market sub tab.
Only 1 augument can be equipped at once which provides special effects while
equipped."

**Afterglow ("Fix it").** The clean-up that takes the wooden tray's colour
off the Meshy slabs had taken Afterglow's own orange for tray wood, and
left a pure blue bar across the middle that a later pass turned magenta.
The clean-up now leaves Afterglow alone. Its slab, hammer-part and cube
maps were painted again and uploaded.

**The sandbox is off for now** (`Config.SANDBOX_ENABLED = false`): no tab,
no field, no requests taken. The code stays, and so do players' plots,
placed blocks and items in their saves. Set it to true to bring it back.

**Tokens.** Four, as round discs on the bench:

| Token | Chance | About how many in 1,000 slabs |
|---|---|---|
| Bronze | 1 in 100 | 10 |
| Silver | 1 in 1,000 | 1 |
| Gold | 1 in 10,000 | 0.1 |
| Prismatic | 1 in 100,000 | 0.01 |

- Each slab draws for a token by itself, before its material, from its own
  stream of random numbers. Luck, potions, the hammer and pity never touch
  that draw, and a token in place of a slab leaves pity as it was.
- A token takes three Perfect hits from any hammer (*call*), so power
  doesn't matter either. Its timing is as tight as its rarity makes it; a
  good handle still widens it.
- Breaking one gives one token: no coins and no material. It counts as a
  slab broken.
- One that snaps is lost, and the Retry works on it like on any slab.
- AUTO takes a token when its reach covers that token's chance (*call*).

**Augments.** Market has a new view, Augments, between Potions and the
Robux Shop. An augment is exchanged for once and kept for good; swapping
between owned ones is free (*calls*). One can be worn at a time. The names,
effects and prices are all *calls*; they are in `Config.AUGMENTS`.

| Tier | Augment | Price | While worn |
|---|---|---|---|
| Bronze | Cushion | 3 bronze | A miss halves your combo instead of ending it |
| Bronze | Tip Jar | 5 bronze | Slabs you break with Perfect hits alone pay 3x coins |
| Bronze | Long Arm | 8 bronze | AUTO takes slabs 1.5x rarer (still 2.5x with an Auto Reach potion, but its text no longer says so: the user's "no need for the x2.5 ... line") |
| Silver | Head Start | 1 silver, 10 bronze | Every nail starts a third of the way in |
| Silver | Safety Pin | 2 silver, 15 bronze | Nails only snap after 5 off-center strikes, not 3 |
| Silver | Potion Pouch | 3 silver, 20 bronze | Every 100th slab you break has a potion inside |
| Gold | Domino | 1 gold, 5 silver | A Perfect break has a 1 in 3 chance to break the next slab too, if it's no rarer than your socket |
| Gold | Haymaker | 1 gold, 10 silver | Every 5th hit in a row drives the nail all the way in |
| Gold | Lucky Streak | 2 gold, 10 silver | Luck climbs with your combo, up to 1.5x at 50 hits |
| Prismatic | Iron Will | 1 prismatic, 5 gold | Your nails never snap |
| Prismatic | Second Look | 1 prismatic, 8 gold | Every slab is rolled twice, and you get the rarer one |
| Prismatic | Destiny | 3 prismatic | AUTO works on every material |

- The first augment exchanged for goes straight on.
- One put on starts with the next slab. One taken off stops at once: a
  slab a thousand times rarer than the hammer takes hundreds of hits, and
  under Iron Will there would be no way off it.
- Long Arm adds to an Auto Reach potion's x2 rather than multiplying it.
  AUTO takes about 80% of the slabs met with neither, 87% with Long Arm,
  90% with the potion and 92% with both, at any luck. Requests: "make long
  arm do x1.5 instead, and become x2.5 with potions"; before that "switch
  long arm and tip jar positions and their costs" (Tip Jar was 8 bronze,
  Long Arm 5).
- AUTO's hits don't count for Tip Jar or Haymaker; its Perfect breaks can
  set off Domino. Domino never takes a token or a boss.
- Safety Pin (request: "Nails only snap after 5 off-center strikes
  instead"): only the count snaps a nail. Bent right over it stays in, as
  under Iron Will. The hit word counts to five ("Off center 2/5").
- Destiny (request: "Change destiny to the last augument, requiring 3 of
  the rarest tokens, and make it "Auto can now work on every material."")
  covers augment tokens as well, and never a boss (*calls*). AUTO's caption
  then reads "every material", or "everything" where a phone has no room.
  AUTO lands Perfect hits, so it loses no slabs; one far rarer than the
  hammer keeps it busy for minutes. Simulated for three hours each at
  hammers of 1 in 1 to 1 in a trillion, no nail snapped and the longest
  slab took 8.4 minutes.
- Three prismatic tokens are 300,000 slabs on average.
- Lucky Streak and Second Look speed up the climb to rarer materials. How
  much hasn't been simulated.
- Bronze tokens will pile up in the long run: there is no way to trade
  lower tokens up.

**Where it shows.** The banner over the bench names the token in its tier's
metal. The augment worn is the first chip beside the working potions, with
the Potion Pouch's count under it. "Domino!" and "Haymaker!" take the hit
word's place when one goes off. The Market tab and the Augments pill carry
the "!" badge when an augment you can now afford is new since you last
looked. In the Augments view a "?" after the tokens, and each token, has a
tooltip (hover, or a tap on a touch screen): "Augment Tokens appear
sometimes with chances not affected by luck or power."

**The models.** One picture and one 3D run in Meshy made all four tokens in
a tray (`tools/tokens/prompts.json`). Their tops are Meshy's; the sides had
the tray's wood painted on them, so `tools/tokens/tokens.py` makes those
again from the rim, trues the outline to a circle and cuts the two halves a
token breaks into. If the meshes can't load, a token shows as a plain block
in its colour.

| Part | Where |
|---|---|
| Tokens, augments, prices | `Config.TOKENS`, `Config.AUGMENTS` |
| Prices, exchanging, wearing | `Shared/Logic/Augments` |
| What each does at the bench | `Shared/Logic/Run`, `Shared/Logic/Stats` |
| Requests checked | `Server/Systems/Augments` |
| Tokens and potions given | `Server/Systems/Runs` |
| The Market view | `Client/Screens/AugmentsView` |
| Meshes, maps, menu pictures | `Shared/TokenAsset`, `tools/tokens` |

Profile v24 adds the tokens held, the augments owned, the one worn and the
Potion Pouch's count.

Test commands: `/token bronze 5` (or `all`), `/augment cushion` (or `all`,
`none`), and `/material tokengold` to put a token on the bench.

**Checks run.** The specs (`Augments.spec` covers the odds against any
luck, hits, prices and each augment's effect; `SlabSkin`, `ImportFit` and
`MaterialSound` cover the discs). Offline, the real server code against
stand-ins for Roblox, 45 times over: tokens broken, exchanged, refused and
flooded; every augment played while the client's prediction was compared
with the server; a token lost and retried; a v23 save brought up to v24,
left and rejoined. An independent review then found two faults, both fixed
with specs of their own: a slab waiting behind a retried nail was lost when
the hammer, an augment or a potion changed (older than this change, and a
token could be the one lost), and a Domino set off by AUTO broke the slabs
the slow way while the hammer already swung over the next one. The Augments
view was rendered at desktop, phone and
tablet size, the bench at desktop and phone size, and a token's banner on
desktop.

**Not tested in Studio.** Nothing here has run in Roblox itself. Worth
looking at first: a token on the real bench, whole and breaking (`/material
tokengold`), and Domino's second slab. The 17 token images and Afterglow's
nine were still in Roblox's review when they were uploaded.

### Christmas: the workshop dressed up, Snow Tokens and three limited augments

Requests, verbatim: "make the workshop christmas themed. also, make snow
tokens. these tokens come in 1 in 200, and can be exchanged for a new row of
limited auguments. balance the row in a way that the first requires a few,
second a lot, and the last a challenge to get"; then "you should add
christmas decor and add snow on top of the roof".

**When.** It is on now and ends by itself on 6 January 2027 at 00:00 UTC, so
the last of the twelve days is still in it (*call*). The end is one number,
`Config.CHRISTMAS_ENDS` (Unix seconds). Server and clients go by the same
clock (`Logic/Season`); nobody has to rejoin. When it ends (*calls*):

- the snow and decorations come down, and no more Snow Tokens come up;
- the three augments can't be exchanged for any more;
- an augment you have stays yours, stays in the Market and keeps working;
- leftover Snow Tokens stay in the save but aren't shown.

**Snow Tokens.** 1 slab in 200, by the same draw as the other tokens, so
luck, power, potions and pity don't touch it, and the other tokens are
exactly as common as before. Everything else is as with them: a round disc,
three Perfect hits, one token, no coins. Profile v25 keeps the counts.

**The row** (`Config.SNOW_AUGMENTS`; names, effects and prices are *calls*):

| Augment | Price | While worn | About how long to get |
|---|---|---|---|
| Snowball | 5 | Each slab you break pays 2% more coins than the last, up to x2, until you lose one | under an hour |
| Santa's Sack | 40 | Every 50th slab you break has a present inside: a potion, coins or a token | six hours |
| Twelve Days | 150 | Every 12th slab comes with x12 luck | over twenty hours; about 18 for all three with the Sack |

- The times are for a hammer past 1 in 1,000, which breaks 1,400 to 1,700
  slabs an hour hitting on every swing or with AUTO, and 700 to 1,200 in
  easy play: 5 to 8 Snow Tokens an hour. A starter hammer breaks 260 to 650.
- The Sack pays its price back in part: in the season one present in five
  is a token, and that token is a Snow Token. With it on, all three take
  about 25,700 slabs, which is an hour and a half a day for twelve days.
- Its coins are worth ten slabs of the socket's rarity.
- Twelve Days gives 1.92 times the finds, a little under Second Look's 2.

**The workshop.** All of it is modelled and painted by `tools/christmas`; no
Meshy.

- Snow on both roofs with a thick lip and icicles over the eaves, on the
  gate, the walls, the stacks of blocks outside, along the sides of the
  paving and over the field behind the wall. Nothing lies under the roofs.
- Presents, Santa's sack, three stockings on the forge's ledge, garlands
  along both girders and the gate, wreaths, and three strings of lights
  across the yard. The tree, the snowman and the candy canes were taken out
  again (request: "remove the candycanes, snowman, christmas tree"); the
  presents that lay under the tree stand together by the right-hand pier
  (*call*).
- The lights are Neon and steady (*call*: no twinkling, after the flicker
  reports) and add no lamps. Nothing stands on the bench or in front of it.
- The view over the wall is the snowy village from the forge themes
  (`BackdropFrost`). A little snow falls between the roofs, behind the
  bench only: about 160 small, faint, slow flakes in the air (request:
  "make the snow [particles] more subtle"; there were 360, larger and
  nearly solid). `FALLS` and `FAINT` in `Client.Controllers.Christmas` set
  it. The picture is graded slightly cooler.
- The set comes in two copies, as the courtyard does: one for the live light
  at the highest graphics, one with that light baked into its corner colours
  for every lower setting (`Logic/Decorations` picks). Together 121,000
  triangles in 16 meshes; one copy shows at a time, about half of that.
- `Server.Systems.ChristmasMeshes` loads it and
  `Client.Controllers.Christmas` puts it round your own bench. The loading
  screen waits for it. If a picture doesn't load, its decorations stay out
  and the snow is plain white.

**The Market.** The Augments view has a fourth row under the columns: the
Snow Token, how many you hold and how long is left, then the three. The
other rows moved closer together to make room, and go back when the season
is over. The Snow Token's tooltip says how often they come, and until
when, and nothing about luck and power (request: "the snow token dosent
need the line").

**Tooltip lettering** (request: "increase the font size of this", of the
"?" tooltip). In `Client.Tooltip`, the smallest a long line's lettering gets
went from 1.68% of the screen's height (at least 11 pixels) to 2.5% (at
least 16), about half as big again, and the box gets up to 1.35 times as
wide where that saves the line a row. Every tooltip shares it, the potion
chips' and the bundles' too (*call*).

**Snowball's picture** (request: "remove the line below snowball's
snowballs"): the slope under the three balls is gone (`tools/tokens/
snow.py`), and they moved a little to the left to sit level in the dish.

**Testing it** (Studio, or the allow-listed accounts): `/christmas on`,
`/christmas off`, `/christmas date` (by the date again), `/token snow` and
`/augment snowball`, `sack` or `twelvedays`.

**Building it again.** `python3 tools/christmas/christmas.py WORKDIR` makes
the pictures and the model in `tools/christmas/out`, and
`tools/christmas/upload.py upload --group-id ...` uploads what changed and
writes `src/shared/ChristmasAsset.luau`.

### Pictures missing in the live game, fine in Studio (came right by itself)

> "never mind, it works now"

**How it ended.** The pictures came back before anything here was run:
`tools/permissions/grant.py` has never granted anything, and nothing in the
game changed for it. So the cause below was a guess that was never
confirmed, and the 11,615 pictures were not each checked live. The tool
stays in case group pictures go blank again; ask before running it.

> "some textures and models are missing"

> "in the main game, it seems ok in studio"

**What the live screenshots show.** Potion bottles with white corks, trim
and labels; no garlands, string lights, wreaths or presents
(`Controllers/Christmas` takes those away when their picture is refused, and
leaves the snow plain white); no village over the wall. The slab, nail,
courtyard and banner are right. The sidebar's pale icons are right too
(`Menu.luau` tints them cream).

**What they have in common.** Every missing picture was uploaded with
group 129934499 as its creator; every one that shows belongs to the user's
own account. All of the shared modules' 292 ids are Approved and Active, so
neither moderation nor a deleted asset explains it, and the village was
uploaded four days before the screenshot, so nor does a slow review.

**The likely cause: Asset Privacy.** Groups made since May 2026 have it on,
so what they upload starts out Restricted, and a Restricted picture shows
only in an experience that has been given permission
([asset privacy](https://create.roblox.com/docs/projects/assets/privacy)).
The note further up that images "from accounts created before May 2026 are
Open Use" is about accounts; it doesn't cover the group, whose pictures
came after it (from 20 December). Studio shows them because the person
signed in may use them. *Not proven*: the API key may not read an asset's
privacy, and the meshes inside the group's models do load live.

**How much.** 11,615 pictures: every material past 1 in 400M (and
Afterglow), the potion atlas, the tokens, the Christmas pictures and the
forge backdrops.

**The fix, ready but not run.** `tools/permissions/grant.py` gives the live
experience (10790527616) "Use" on those pictures, 50 at a time. It sends one
picture first, and stops if Roblox says that one is already open to
everyone, since then this isn't the cause. The key needs the
`asset-permissions:write` scope, which it doesn't have, and Roblox can't
take a grant back, so it waits for the user's word. Run it again after any
later group upload: it sends only the new ones.

- *call*: a grant to this one experience, not Open Use, which would let
  anyone use the pictures and can't be undone either.
- *call*: not a second upload of 11,615 pictures under the user's account.
  That takes hours and puts every one through moderation again.

**Checks run:** `python3 tools/permissions/test_grant.py`: 7 passed; a count
without `--go` lists the same 11,615 pictures as a separate count from the
upload records. Nothing in `src` or `assets` changed.

## Not done / limits

- The 39 old images of the six replaced materials (the flagged one among
  them) are still on Roblox, owned by group 129934499. Open Cloud can't
  archive Image assets, so they have to be taken down by hand in the
  Creator Dashboard, or by Roblox Support (see "The six replaced
  materials kept; their old images"). Nothing in the game uses them.
  Three more are unused the same way: Omega Feather's first slab, cube
  and hammer-part colour maps (135714432012094, 102783709303969,
  122511033623322), replaced when its colour changed (see "245 more
  materials, up to 1 in a quadrillion").
- The loops end after ten million (1 in 10^150,000,015; see "Endless
  loops"). Best Hammer scores name the hammer only to about 1 in
  10^160,000, and a hammer of mixed loop parts reads back with its loops
  split evenly. Coins stop growing at a 1-in-10^300 material's pay.
- `upload.py upload` must be given material names. About 7,170 older
  record entries name the personal account as creator; an unnamed run
  would re-upload about 6,250 of them under the group.
- Nothing can be run in Roblox Studio from here. Pictures and "gameplay"
  clips are drawn offline from the same meshes and animation curves; they
  are a guide, not captures.
- The plaza has only been checked by its specs and offline renders
  (`tools/plaza/render.py`: its meshes and props drawn by
  `tools/courtyard/preview.cjs` with the plaza atlas, without Roblox's
  lighting). Loading the uploaded models, the atlas, walking, the fade,
  the follow camera, the carried hammer and the name boards have not been
  tried in Studio. The atlas image was still in Roblox's moderation review
  when uploaded; until it passes, the plaza shows untextured. The same
  holds for the environment atlas and the three water textures uploaded
  with the bigger plaza, and for the environment atlas re-uploaded with
  the doubled plaza (still in review when uploaded). How the doubled
  plaza's 8,600 props and 36 environment meshes perform on a phone has
  not been measured.
- The swaying plants have not been seen moving: the offline renders are
  still pictures. Whether the leaf clumps turn about the right points in
  Roblox (the pivots come from the export, as the parts' places do), how
  strong the wind looks, and what the per-frame `BulkMoveTo` of up to 700
  parts costs on a phone have not been tried in Studio. If the wind looks
  too strong or too weak, change the bends in `tools/plaza/kit_props.py`
  (`TREE_BEND`, `BUSH_BEND`). If it costs too much, lower `MOST` or
  `RANGE` in `Client.Controllers.Wind`. The re-uploaded props atlas may
  still be in moderation review.
- The joined-up ring water has not been seen in Studio: the offline
  renders draw water flat blue. Untried: whether the ring's lines slide
  the right way to join up. If they jump at every joint, flip the sign of
  the phase in `ring_water` in `tools/plaza/build.py`. The re-uploaded
  environment model (bed colour) may still be in moderation review.
- The always-on bench, AUTO, the sidebar and the two crafting tabs have
  only been checked by the specs and the lint; none of it has been played
  in Studio. Untried: how AUTO's timing looks against the drawn swing (it
  strikes on the server clock at the moment the logic puts the hammer over
  the head), how the snapped stub, split and next drop look after a lost
  nail, the sidebar and stage sizes on a phone, and the AUTO button beside
  STRIKE on narrow screens. There is no Luau type checker here, so type
  errors that only Studio's analyzer would catch may remain.
- Building hammers has only been checked by the specs and the lint.
  Untried in Studio:
  - how the composed hammers sit (the socket import fit, the moved
    handles, the trimmed handles);
  - whether `SurfaceAppearance.Color` tints mutated parts on the current
    engine (it is set under `pcall`; the part colour is tinted as well);
  - the new Hammers screen, sidebar and HUD layout on real screens,
    phones included;
  - the v8 profile migration on real saves.

  The icon atlas and the socket textures were still in Roblox's
  moderation review when uploaded. Until they pass, the new icons and
  the socket metals show blank.
- The star-style icons have only been seen in offline renders of the
  atlas, tinted the way the game tints them. They have not been seen in
  Studio; the restored STRIKE/AUTO buttons haven't either.
- The Hammers, Build and Materials pages have only been checked by the
  lint and a build. They have not been opened in Studio. Untried: the
  layouts on real screens and phones, the five-tile sidebar against the
  luck pill and a touch thumbstick, and the scrolling lists. The softer
  step past the hammer is checked by the specs and has not been played.
  The new atlas (anvil, profile; 135056229540215) was in moderation
  review when uploaded; until it passes, the icons show blank.
- The levelled slabs have only been seen under the painter's offline
  light. Untried in Studio: how they look under the bench light with the
  new dimming, and in the Materials and Build menus. The 200 new colour
  maps may still be in moderation review; until they pass, those slabs
  may show without their colour.
- The lighter, calmer slabs, hammers and sockets have only been seen in
  offline renders. Untried in Studio: how they look under the bench light
  and in the menus, and whether the bench dimming suits the lighter
  colour. The new colour maps may still be in moderation review when
  uploaded; until they pass, those looks may show without their colour.
- The AUTO rim and shadow, the luck pill's new place and the hammer
  drawn back for the drop have not been tried in Studio. Untried: whether
  the drawn-back hammer clears the plank on every screen shape, and how
  the move reads while playing fast; the cause of the slab in the hammer
  is read from the screenshot and has not been reproduced.
- The one-hammer Hammer and Materials tabs have only been checked by the
  specs, the lint and a build. Untried in Studio: the new card layouts
  and the wrapped ability text on real screens and phones, the remove and
  swap flow, and the v9 migration on real saves.
- No coins, the luck pill's new corner and the barless combo have only
  been checked by the specs, the lint and a build. Untried in Studio: the
  luck pill against the bottom row on narrow screens, and Gilded's doubles
  at the bench.
- The restyled Materials and Hammer tabs and the material popup have
  only been checked by the specs, the lint and a build; no part of them
  has run in Studio yet, so layout slips, overlaps on small screens and
  runtime errors in the new screens are possible. The new icon atlas
  was still waiting on Roblox moderation when uploaded.
- The material banner has run only in the offline preview (the real
  code, with Lune's Roblox instances and stand-ins), not in Studio. Untried:
  the 3D slab inside it, the font's real widths (Roblox's TextService
  measures them; the preview used a close web font), the drop-in and glow
  on a live screen, and its fit beside the top bar's buttons on phones.
  The ornament image was still waiting on Roblox moderation when uploaded.
- The bars-only banner has run only in the offline preview, not in
  Studio; the same untried points as the banner above apply, apart from
  the ornament image, which the game no longer loads (the uploaded copy
  stays on Roblox, unused).
- The slimmer grip ends, the calmer colours and the unfolded slab sides
  were judged in offline renders (the derive sheets and the slab
  preview), not in Studio.
- The fitted ability text hasn't run in Studio: Roblox's `TextFits`
  decides when a line shrinks, and the sizes were picked from the
  reference sizes, not seen on a phone.
- The material effects haven't run in Studio. The offline look simulates
  the particles with the real sprites and numbers, but untried are: how
  Roblox emits from the thin box over the slab's top (meant: straight up
  off the top), how they read under the bench's light and blur, the
  sizes on a real hammer's head, handle and socket, and their cost with
  many benches in view. The eight sprites were still waiting on Roblox
  moderation when uploaded.
- The 500 new materials (to 1 in 100M) are in Config and their slabs
  are uploaded, but their hammers are not: HammerMesh holds 201 of
  701, so the test "has a head and a handle for every hammer" fails
  until the sheet hammers are derived and uploaded.
- The sheet hammers (78 bases from Meshy) and the 700 hammers made from
  them, and the sockets have been judged only in
  offline renders, not in Studio. Those renders show a white highlight
  on top of metal heads (bronze, iron, silver) that Roblox's lighting may
  not. A slab look on a hammer's head and handle, and the cores taking
  most of a socket, are untried under the bench's light.
- The slab detail pass is paused (switched off, not painted or uploaded).
  In its dry runs it added little to the gems (amethyst, emerald, ice),
  whose recipes are smooth, and a brick slab showed two brick patterns,
  the sheet's large one and its recipe's small one.
- The 111 sheet slabs, and the hammers that wear them, have been judged
  only in offline renders and review sheets, not in Studio. Neither have
  their new normal maps: how strong the relief looks under the bench
  light is untried. If it is too strong or too faint, change `DISPLACE`
  in `tools/slabs/sheet70.py` and repaint and re-upload. Without a glow
  map, magma, campfire coal and the other glowing swatches don't light up
  when the bench dims; their glow is only painted.
  - The fitted ends were checked by eye. A few seams still cut across
    plating's plates.
  - Autumnwood's ends carry the swatch's own soft blur patches.
  - Runestone's ends are its cobbles, quilted from the thin strips
    outside its rune ring.
  - Moonwood's and rowan wood's ends are cut beside the swatch's leaves
    and berries, so a leaf can end at the seam.
  - The heights are read from the pictures' light and dark, not
    measured: a dark spot that is a stain, not a hollow, comes out low,
    and a light one high.
- Only 111 of the 700 materials have a sheet texture. The game's 71st to
  100th mostly have none, because sheets 08 to 10 draw other materials,
  and 16 of their swatches have no game material. All the others keep the
  earlier slab sheet's look, and its normal maps.
- The twenty-five sheet PNGs (about 60 MB) are in the repository, since
  the slabs are cut from them.
- The 120 slabs from sheets 14 to 25, and the 476 variants, have been
  judged only in offline renders and review sheets, not in Studio.
  - A variant is made from a drawn top, so the same picture, flipped,
    framed and recoloured, can be recognised on up to 5 materials (2 for
    one with an emblem).
  - If sheets 26 to 70 come, the materials they draw replace their
    variants, and the variant maps already uploaded for those go unused.
- The material cubes have been judged only in offline renders
  (`python3 tools/slabs/cubepaint.py` review pictures), not in Studio.
  Untried: the cube as the import fit places it (the fourth part of the
  block model), its turn and framing in the views on real screens and
  phones, and the edge wear under the bench's light.
  - Only the equipped head's, handle's and socket's cube maps are fetched
    ahead. Any other material's cube may show its plain colour for a
    moment, the first time it is seen, until its look loads.
- The mends are judged only in offline pictures, not in Studio.
  - Every drawn material is now painted from its mended top (the top its
    simpler one is made from), with its mend plan as made. The plans were
    not reviewed one by one, so their keep lists are still empty.
  - Variants (such as candlestone, made from stone's top) are made from
    the unmended tops.
- The simpler, weathered materials are judged only in offline pictures
  (the gameplay frame is drawn from the game's numbers, not by Roblox),
  not in Studio.
  - Only sample woods, metals and crystals, and oak's front edge, were
    looked at closely. The rest of the 700 were painted with their kind's
    settings without being looked at one by one.
  - The material cubes were not painted again or uploaded.
  - No hammer was skipped for UVs that no longer match its mesh: the
    derive logged no skips or errors over oak and the 18 chunks.
  - Roblox's review of the new slab and hammer maps was not waited on:
    some may still be under review.
- The textured nail has been seen only in offline renders, not in
  Studio. Untried: the import fit placing its two meshes (the server
  checks the fit of the whole model, so a nail that lands wrong would
  show only on the bench), the swap from the part-built nail mid-game,
  and how bright it shows under the bench's light and tone.
  - The boss rig's nails are still part-built (bosses are off).
- The courtyard without its anvil has been seen only in the offline bake,
  not in Studio.
- The sidebar without Profile and the pages without subtitles have been
  seen only in offline UI renders, not in Studio.
- The centred Combine and Auto Add buttons have been seen only in offline UI
  renders, not in Studio.
- The basic hammer in slab looks has been seen only in offline renders, not in
  Studio. Whether the importer kept the five new meshes' UVs and turns as
  exported, and how the slab looks read on them under the bench's light, are
  untested.
- The picker in the Build sheet's place and the new Materials glow have
  been seen only in offline renders, not in Studio. In those renders the
  longer texts (a material's description, an ability's effect) draw
  smaller than Roblox draws them, so the space under them in the picker's
  side panel is not checked.
- The subtler nail wear has been seen only in an offline render, not on the
  bench in Studio. The new maps were still under Roblox's review when they
  were uploaded.
- The fix for the bench keeping the old hammer is untested in Studio: the
  timing it guards against can't be reproduced offline. If the bench still
  shows the old design after the meshes load, the cause is something else.
- The calmer colour grade has not been seen in Studio. The before/after
  picture only approximates Roblox's ColorCorrection.
- Saturation 0.4 with Contrast 0.2 has not been seen in Studio.
- The fix for the first slab and the hammer glowing white is untested in
  Studio: whether a bare painted part blooms, and how long the paint takes
  to arrive, can't be checked offline. Because of it, the slab on your
  bench now drops in a moment after you join, even when its paint is
  already cached. With a slow connection, the hammer can be missing for up
  to 10 s at join. If anything still glows after its paint is in, the cause
  is something else.
- The control nerf hasn't been played in Studio. The numbers are from the
  specs and a table worked out offline. Players who built rare heads on
  common handles will find rare nails much harder at once. No old save
  changes: the hammer's parts are kept, only what they do changed.
- Nothing on screen yet says how far a nail is past your handle, beyond
  the narrower windows themselves and the Materials card's line.
- Money, the market, potions and every Robux purchase are untested in
  Studio. The pure logic is covered by specs. The server and client code
  was only read through, and the Market page and the bench's new cards
  were never seen on a screen.
- The game pass and developer product ids are the dashboard's
  (Config.PASSES, STARTER_PACKS, RETRY_PRODUCTS), and Config.GROUP_ID is
  129934499. None of these purchases, or the join prompt, has been tried
  in a live server.
- Prices, potion strengths, coin pay and pack odds are first guesses, not
  balanced by play.
- Potions have one vector flask icon tinted per kind, and opening a pack
  shows a card, not an animation.
- After a server crash, potions get back the time since the last
  autosave, because lastSeen is only stored when the profile saves.
- Publish this version with "Migrate to latest update" (or shut down all
  servers). Servers still running older code don't know the v10 fields
  and would drop coins, potions, packs, credits and receipts if a player
  went from a new server to an old one. From v10 on, a server refuses a
  profile saved by a newer version and asks the player to rejoin.
- In Studio with API access on, test grants (ids of 0) and the QA
  commands save to the game's real data store, as the older QA commands
  already did.
- Retry prompts are let go when Roblox reports the prompt closed
  (PromptProductPurchaseFinished on the server); untested. If that never
  fires, the nail is held for two minutes at most.
- Cube textures: Roblox still had the new cube maps in review when the
  upload finished. A cube can show blank or plain until its maps pass.
  Not yet checked in Studio.
- Second simplification pass: Roblox still had all 528 new maps in
  review when the upload finished, so a slab, hammer part or cube can
  show its old look, or none, until they pass. The before/after pictures
  are offline renders; none of the 83 looks has been checked in Studio.
- Witchwood shows about 20% darker on average than before its
  replacement, because its ebonwood top is darker and the game will not
  lift a look past undimmed. A lighter recolour would fix it if that
  matters.
- Third simplification pass: 469 of its 470 new maps were still in
  review when the upload finished, so those slabs, hammer parts and cubes
  can show their old look, or none, until they pass. The before/after
  pictures are offline renders; none of the 75 looks has been checked in
  Studio.
- Sealstone, Fae Glass and Spirit Glass show about half again as bright
  as before on average, because their pale new tops are lighter than the
  game can dim. A darker recolour would fix it if that matters.
- The remaining-tells roll-out is painted and uploaded (every
  material's slab, cube and hammer maps). Roblox still had the new maps
  in review when the upload finished. Until each passes, its slab, cube
  or hammer part can show its earlier look, or none. Only emerald's
  hammer maps had been checked end to end. None of the new maps has
  been seen in Studio: the judging was done on offline cube sheets and
  renders.
- The live looks have not been seen in Studio. Untried there: how the
  Neon film reads over a SurfaceAppearance, whether the overlay
  `Texture`s sit right on the slab and cube MeshParts, whether the
  hammer's shells follow its pose, and how 495 materials' lights and
  overlays cost on a phone. The three overlay images were still in
  moderation review when uploaded; until they pass, the overlays don't
  show. The small cards in the Materials grid stay still: only the big
  previews come alive.
- The borderless menus and the sliding highlight have not been seen in
  Studio. Untried there: how dark the dim reads over the real scene, the
  slide's feel at 0.3 s, and the layout on a phone (the sidebar is wider
  now). The renders come from the offline renderer, which jumps tweens to
  their end.
- The menu's dark box has not been seen in Studio. `UiShade` passed
  Roblox's moderation shortly after upload. How dark the box reads over
  the real blurred scene is untried; the renders come from the offline
  renderer. The box is placed from the sidebar's and stage's positions in
  the `Menus` screen but drawn in `MenuDim`, which ignores safe-area
  insets. On a phone with a notch it may sit a few pixels off; its soft
  edge should hide that.
- The Daily Wheel has not been seen in Studio. Untried there: the
  half-disc slices (a gradient's hard edge may show a pixel of stepping
  where the gold lines don't cover it), the spin's feel, the tick sound's
  rate, and the page on a phone. The renders come from the offline
  renderer.
- The VIP pass's `gamePassId` is 0 until a real game pass is made on
  Roblox. Until then its R$ 299 button says "That isn't on sale yet" in
  a live server. In Studio the button grants VIP outright, as the other
  unset passes do.
- Removing abilities has only been checked by the specs and offline
  renders. Not tried in Studio:
  - the Hammer page's re-centred stat rows;
  - the Materials card's description text;
  - an existing save whose parts were ability specialists.
- Removing mutations has been checked by the specs, offline renders and a
  run of the save migration on a sample. Not tried in Studio:
  - loading a real save with mutated parts or Mutagen potions;
  - a market rotation that was offering Mutagen when the update lands
    (that rotation's offers shift, and its bought counts may land on
    another slot's potion until the next rotation).
- The menu box and hammer-look fixes have been checked by the specs and
  an offline render only (the preview has no top bar and no replication
  delay, so it can't show either bug). Not tried in Studio:
  - the box on a desktop window and on a phone with a notch;
  - the bench hammer on a fresh join, whether it shows its material once
    the looks are in;
  - how long the looks take to arrive (until then the hammer wears its
    colour map).
- The bench block at join (fix above) is untested in Studio: whether a
  fresh join shows the block painted, and how long the block stays hidden
  on a slow connection (at most 10 s after your material arrives).
- The hammer look fix (above) is untested in Studio. Not yet checked: how
  long a freshly picked material's hammer look takes to arrive, and whether
  warming it in the world is enough for the Hammer tab's ViewportFrame to
  draw it at once.
- The first see-through slab flicker fix (no shadow) missed the cause and
  is undone. The second (the plank's top detail off under see-through
  slabs) is untested in Studio. It is based on the user's screenshot,
  which shows that detail through the slab.
- The docked sidebar, its hover and the coins and buffs on the soft dark
  box are untested in Studio: checked by the offline UI renderer only,
  which jumps every tween to its end and draws no blur.
- The Luck Potion nerf is checked by the specs and a scratch simulation
  of the bench (a player with 50 ms timing error who leaves AUTO on), not
  by real players. Steady Hand, Sledge, Overdrive and Haste are unchanged
  (not asked); with luck they still make a 10-minute burst of every
  strongest potion worth about 5½ to 8 hours of plain play.
- No material descriptions, the luck and potion timers on the bottom
  edge, the coins in the top-right corner and the banner without inner
  borders are untested in Studio: checked by the offline UI renderer
  only. Not yet seen: whether any of Roblox's own buttons share the top
  right corner with the coins on some device, and the pills against a
  phone's notch or home bar.
- VIP's x1.2 luck is checked by the specs only; buying VIP in Studio and
  seeing the luck pill change is untested.
- The Robux Shop's new look is checked by the offline UI renderer only.
  Not yet seen in Studio: the bundle pictures (the gold chest is an
  atlas picture, drawn as a vector until the atlas loads), the Robux
  mark beside a price, and See Packs and Back.
- The sidebar hit fix is untested in Studio: it is reasoned from the
  screenshot and the code (the offline renderer has no mouse).
- The 3D shop icons are untested in Studio: checked by the specs and the
  offline renderer (pictures of the models drawn by
  tools/shop/preview.py standing in for the ViewportFrames). Not yet
  seen: Roblox's importer keeping the six parts' names and turns (the
  loader warns and keeps the flat icons if not), the see-through glass
  sorting in a ViewportFrame, and how many potion viewports a phone
  draws smoothly on the Potions page.
- The per-kind bottles are untested in Studio: checked by the specs and
  the offline renderer (each bottle drawn by tools/shop/preview.py with
  the same light, atlas and transparency). Not yet seen: the importer
  keeping all 41 parts' names and turns (the loader warns and keeps the
  flat icons if not), the potion atlas on the meshes in Roblox (the
  corner colours tint it, as the offline renderer assumes), the glass's
  see-through sorting with wings and cages behind it, and the cost of
  up to 41 part clones across the Potions page and the wheel on a
  phone.
- The menu animations and hovers are untested in Studio. They were
  checked with the specs (stagger order, count-up) and an offline
  harness that runs the real client code against a mock of Roblox: one
  run stops the clock part way through a page's deal and draws it,
  another lets every animation finish and compares each page with how
  it looked before (the same apart from clocks and timers). Not yet seen:
  how smooth the deal is at a real frame rate, the hover tick's sound,
  touch devices (no hover there by design), and gamepad selection.
- The Nail_Refined merge, the luck move and the old STRIKE are untested
  in Studio. They were checked with the specs, selene, and the offline
  harness's renders of the HUD and every menu. Not yet seen: the Perfect
  flash in play, the Sort and "View in slot" buttons
  driven by hand, Backspace/B closing, and the wide-screen tab labels.
- The new Potions, Market and Wheel icons were checked as drawn into the
  atlas (tinted the way the sidebar tints them), not in Studio. The
  re-uploaded atlas has passed Roblox's moderation.
- The workshop upgrades are checked by the specs, a scratch balance
  simulation and offline renders, not in Studio. Not yet seen: the props
  as Roblox imports them (the loader warns and shows none if the fit
  fails), Neon fire brightness at low graphics, the grow-in, the theme
  grades and backdrops (the backdrops were in moderation when uploaded),
  and the Upgrades view (the Cauldron view is gone) and the welcome-back
  card on a phone.
