#!/usr/bin/env python3
"""700 materials past The Last Nail, up to 1 in 100 trillion, in 14 new
rarities (request: "make it up to 1 in 100 trillion, make sure not to get
any materials that might get me restricted again").

    python3 tools/add_materials5.py          # writes them into the game
    python3 tools/add_materials5.py --check  # only checks and prints the plan

Chances: material i (1..700) is 1 in 100,000,000,000 * 1000^(i/700), each
about 1% rarer than the one before (the spacing of the 550 before them),
the last at exactly 1 in 100,000,000,000,000. Four significant figures.
The 1,240 materials already in the game keep theirs, and their places in
the catalogue (the leaderboards store a material as its place).

Each is written into src/shared/Config.luau before Titan Obsidian, the
boss-only material, which moves to 1 in 125 trillion so it stays rarer than
everything in play; its effect layers go into src/shared/MaterialFx.luau
(effects are switched off: MaterialFx.ON).

Rarities: the 1,240 keep theirs; Beyond, the top until now, gets a limit,
and the 700 make fourteen new ones, 50 each, commonest first. Each limit
lies halfway (in log) between the last material of one and the first of
the next, as before. *Call*: names and themes. Each rarity's materials
share a theme: set free (Unbound), clocks and ages (Timeless), up in the
sky (Skyborne), the deep sea (Abyssal), giants (Colossal), light and
lanterns (Radiant), reflections and twins (Mirrored), the very old
(Elder), beginnings (Genesis), the smithy of worlds (Worldforged), forged
in stars (Starforged), shadow and corona (Eclipse), summits (Apex) and
endings (Ultimate). The Last Nail keeps its name; the rarest now is The
Very Last Nail.

*Call*: the materials' descriptions aren't shown anywhere in the game any
more (they were taken out of the menus), so each rarity has a few short
lines its materials take in turn.

Colours: each name comes with a colour word from COLOURS, moved a little
(in CIE Lab, by a hash of the id) so no two materials share a colour.
*Call*, for "make sure not to get any materials that might get me
restricted again": no colour may fall in the light skin-tone band
(skin_like), and no name names a body part, an egg, a shell, coral, a
sponge, a pod or a fleshy fruit: the kinds of shape and tone the flagged
image had.

Looks: no Meshy this time ("Meshy should only be used when i tell you to").
Every one is a recolour of an existing fitted Meshy slab of its own family
(tools/slabs/derive_looks.py), chosen by tools/slabs/pick_bases5.py from
the calm, screened bases only; that script writes them into derived.json.
"""

from __future__ import annotations

import hashlib
import json
import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from add_materials3 import CYCLE, FAMILIES, existing, hexc, lab, lighter  # noqa: E402
from add_materials4 import FX_KINDS, cut, fx_text, ident, impact, round4, spec_text  # noqa: E402
from removed import REMOVED  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "src" / "shared" / "Config.luau"
FX = ROOT / "src" / "shared" / "MaterialFx.luau"
PLAN = ROOT / "tools" / "slabs" / "new5.json"

FROM, TO = 100_000_000_000, 100_000_000_000_000
TITAN_OLD, TITAN = 125_000_000_000, 125_000_000_000_000
N = 700
PER = 50
RAREST = "theverylastnail"

RARITIES = [
    ("Unbound", "#77FF00"),
    ("Timeless", "#BF9960"),
    ("Skyborne", "#7FA8D9"),
    ("Abyssal", "#1F3BBF"),
    ("Colossal", "#BF6600"),
    ("Radiant", "#FFF200"),
    ("Mirrored", "#C9D4E3"),
    ("Elder", "#8FA61C"),
    ("Genesis", "#FFA6A6"),
    ("Worldforged", "#FF2A00"),
    ("Starforged", "#A033FF"),
    ("Eclipse", "#BF00B3"),
    ("Apex", "#00FFD0"),
    ("Ultimate", "#FF1A40"),
]

# colour words the names use; none in the light skin-tone band
COLOURS = {
    "ash": "#8A8A8E", "slate": "#4E5866", "charcoal": "#2E2E34", "pewter": "#8E949C", "silver": "#C4C8D0",
    "snow": "#E2E6EE", "frost": "#D0E2EE", "chalk": "#D8DCDA", "pearl": "#D6D8E4", "storm": "#5A6478",
    "thunder": "#3A3E58", "navy": "#1E2A5A", "sky": "#7EB6E8", "ice": "#B4E0F2", "glacier": "#8ACAE6",
    "steel": "#5A7088", "azure": "#3A86D8", "cobalt": "#2A4AB8", "teal": "#1E8C8C", "cyan": "#3ED0E0",
    "aqua": "#4ED8C8", "sea": "#1E5A7A", "abyss": "#0A1E2E", "moss": "#5A6E3A", "forest": "#2E5A3A",
    "jade": "#3AA878", "mint": "#90DCB8", "olive": "#6E6E2E", "emerald": "#1EA860", "lime": "#A8D84A",
    "sage": "#8EA88A", "pine": "#1E3E2E", "kelp": "#3A5A2A", "gold": "#E0B030", "brass": "#B8962E",
    "amber": "#E89A1E", "lemon": "#F0E050", "ochre": "#A8801E", "bronze": "#8A6A2A", "ember": "#E0601E",
    "flame": "#FF7A1A", "rust": "#7A2E16", "crimson": "#B01E3A", "ruby": "#D0204A", "scarlet": "#E8322E",
    "wine": "#5A1A2A", "lava": "#C8300E", "magma": "#8A1E0E", "violet": "#7A4AD8", "lavender": "#B4A0E8",
    "plum": "#5A2A5A", "amethyst": "#9A5AC8", "indigo": "#3A2A8A", "orchid": "#C86AD0", "magenta": "#D02AA8",
    "walnut": "#4A3222", "umber": "#3E2A1E", "mahogany": "#5A2218", "ebony": "#241C18", "oak": "#5E4226",
    "chestnut": "#54301C", "obsidian": "#16141C", "void": "#0E0E1A", "ink": "#1A1E3A", "nebula": "#6A3AA8",
    "starlight": "#E4E8FC", "aurora": "#4AE0A0", "deepspace": "#141A3A", "comet": "#A8C8FF", "sun": "#FFD040",
    "lightning": "#F4EC6A", "nail": "#9A9AA6",
}

DEFAULT_FX = {"stone": "dust", "wood": "leaves", "metal": "sparks", "gem": "twinkles", "organic": "motes",
              "elemental": "wisps", "cosmic": "stars"}

# per rarity, per family: "Name|colour|Roblox material[|effect]", commonest
# first (8 of family t % 7 in rarity t, 7 of the others)
DATA = """
== Unbound
stone: Chainbreak Granite|ash|Granite; Unlocked Slate|slate|Slate; Jailbreak Basalt|charcoal|Basalt; Loose Boulder|pewter|Rock; Open Gate Marble|snow|Marble; Freed Flagstone|storm|Cobblestone; Unshackled Shale|steel|Slate; Runaway Pebble|sage|Pebble
wood: Keyhole Oak|oak|Wood; Untied Willow|moss|Wood; Free Range Pine|pine|Wood; Unfenced Elm|walnut|Wood; Wanderbranch|olive|Wood; Escape Hatch Planks|chestnut|WoodPlanks; Wildgrown Ash|sage|Wood
metal: Broken Chain Iron|steel|CorrodedMetal; Skeleton Key Brass|brass|Metal; Open Padlock Steel|pewter|Metal; Snapped Shackle|charcoal|Metal; Loose Rivet Bronze|bronze|Metal; Unbolted Tin|silver|Foil; Liberty Gold|gold|Metal
gem: Unlocked Sapphire|cobalt|Glass; Freed Emerald|emerald|Glass; Cagebreak Ruby|ruby|Glass; Unbound Topaz|amber|Glass; Escaped Amethyst|amethyst|Glass; Loosestone Opal|aqua|Glass; Wildcut Garnet|wine|Glass
organic: Free Falcon Feather|ash|Fabric; Unspooled Silk|lavender|Fabric; Kiteflight Linen|sky|Fabric; Wild Mane Wool|charcoal|Fabric; Untethered Kelp|kelp|LeafyGrass; Roaming Moss|moss|LeafyGrass; Loose Thread Velvet|plum|Fabric
elemental: Unchained Lightning|lightning|Neon|sparks; Runaway Wildfire|flame|CrackedLava|flames; Free Wind|frost|Glass|breeze; Breakaway Glacier|glacier|Glacier|flakes; Unleashed Storm|storm|Slate|mist; Escaped Ember|ember|CrackedLava|embers; Loose Avalanche|snow|Snow|flakes
cosmic: Untethered Moon|pearl|Basalt; Rogue Planet|deepspace|Rock; Free Comet|comet|Ice; Unbound Nebula|nebula|Glass; Drifting Star|starlight|Glass; Orbitless Rock|thunder|Rock; Runaway Galaxy|violet|Glass
== Timeless
stone: Sundial Slate|slate|Slate; Hourglass Sandstone|ochre|Sandstone; Ageless Granite|pewter|Granite; Pendulum Marble|snow|Marble; Epoch Basalt|charcoal|Basalt; Millennium Limestone|chalk|Limestone; Moment Pebble|ash|Pebble
wood: Grandfather Clock Oak|walnut|Wood; Pendulum Walnut|umber|Wood; Ageless Yew|forest|Wood; Tick Tock Teak|mahogany|Wood; Hourhand Maple|crimson|Wood; Evertime Elm|olive|Wood; Cuckoo Pine|pine|Wood; Century Ring Cedar|chestnut|Wood
metal: Gearbox Brass|brass|Metal; Gearwheel Steel|steel|Metal; Pocketwatch Gold|gold|Metal; Mainspring Iron|charcoal|Metal; Chime Bronze|bronze|Metal; Escapement Silver|silver|Metal; Second Hand Tin|pewter|Foil
gem: Hourglass Quartz|frost|Glass; Moment Sapphire|azure|Glass; Ageless Diamond|starlight|Glass; Timekeeper Jade|jade|Glass; Eternity Amethyst|violet|Glass; Clockface Opal|mint|Glass; Witching Hour Garnet|wine|Glass
organic: Timeworn Leather|walnut|Leather; Fossil Fern|sage|Slate; Mayfly Wing|ice|Glass; Thousand Year Moss|moss|LeafyGrass; Hourglass Silk|lavender|Fabric; Ammonite Spiral|ash|Marble; Sleeping Seed|forest|Pebble
elemental: Frozen Moment Ice|ice|Ice|flakes; Undying Ember|ember|CrackedLava|embers; Slow Lightning|lightning|Neon|sparks; Stopped Rain|aqua|Glass|drips; Ageless Flame|flame|CrackedLava|flames; Becalmed Wind|frost|Glass|breeze; Paused Tide|sea|Glass|bubbles
cosmic: Pulsar Clock|cyan|Glass; Light Year Dust|starlight|Sand; Eon Moon|pearl|Basalt; Ancient Starlight|lemon|Glass; Orbit Hand Rock|slate|Rock; Calendar Comet|comet|Ice; Deep Time Void|void|Slate
== Skyborne
stone: Cloudtop Granite|silver|Granite; Sky Island Slate|steel|Slate; Floating Isle Rock|ash|Rock; Thunderhead Basalt|thunder|Basalt; Windswept Marble|snow|Marble; Stormcrown Stone|storm|Rock; Highpeak Limestone|chalk|Limestone
wood: Cloudpine|pine|Wood; Kite String Bamboo|lime|Wood; Skymast Oak|oak|WoodPlanks; Windmill Cedar|chestnut|Wood; Airship Planks|walnut|WoodPlanks; Treetop Spruce|forest|Wood; Breezebark Birch|frost|Wood
metal: Weathervane Iron|charcoal|Metal; Skyhook Steel|steel|Metal; Zeppelin Aluminium|silver|Foil; Lightning Rod Bronze|bronze|Metal; Thunderforged Silver|pearl|Metal; Windchime Brass|brass|Metal; Cloudsteel|ice|Metal; Highwind Gold|gold|Metal
gem: Skyglass Sapphire|sky|Glass; Cloud Opal|frost|Glass; Storm Topaz|amber|Glass; Zenith Aquamarine|aqua|Glass; Rainbow Prism Quartz|cyan|Glass; Thunder Tourmaline|indigo|Glass; Dawnwind Peridot|lime|Glass
organic: Stormbird Feather|storm|Fabric; Cloud Wool|snow|Fabric; Kite Silk|azure|Fabric; Albatross Down|chalk|Fabric; Skyjelly|lavender|Glass; Highflyer Leather|umber|Leather; Windseed Fluff|mint|Fabric
elemental: Living Cloud|frost|Glass|mist; Static Squall|lightning|Neon|sparks; Jetstream|sky|Glass|breeze; Skyhail|ice|Ice|flakes; Thunderclap|thunder|Slate|sparks; Rainbow Mist|aurora|Glass|mist; Cyclone Eye|steel|Glass|breeze
cosmic: Stratosphere Glass|azure|Glass; Aurora Curtain|aurora|Glass; Meteor Shower Rock|charcoal|Rock; Upper Sky Ice|glacier|Ice; Highmoon Basalt|pewter|Basalt; Sunward Shard|sun|Glass; Ozone Crystal|cyan|Glass
== Abyssal
stone: Trench Basalt|abyss|Basalt; Seafloor Slate|ink|Slate; Pressure Granite|navy|Granite; Sunken Marble|sea|Marble; Brinestone|steel|Rock; Abyssal Shale|deepspace|Slate; Shipwreck Cobble|moss|Cobblestone
wood: Drowned Oak|ebony|Wood; Shipwreck Timber|walnut|WoodPlanks; Kelpwood|kelp|Wood; Mangrove Root|umber|Wood; Deep Driftwood|ash|Wood; Barnacle Planks|slate|WoodPlanks; Sea Cedar|teal|Wood
metal: Sunken Gold|gold|Metal; Anchor Iron|charcoal|CorrodedMetal; Diving Bell Brass|brass|Metal; Submarine Steel|steel|DiamondPlate; Treasure Chest Bronze|bronze|Metal; Pressure Titanium|pewter|Metal; Brine Silver|silver|Metal
gem: Abyss Sapphire|navy|Glass; Deepwater Aquamarine|teal|Glass; Lanternfish Opal|cyan|Glass; Trench Emerald|forest|Glass; Kraken Topaz|amber|Glass; Deepdark Pearl|obsidian|Marble; Glowtide Quartz|aqua|Glass; Undertow Tanzanite|indigo|Glass
organic: Kraken Ink|ink|Slate; Glowing Jelly|aqua|Glass; Abyss Kelp|kelp|LeafyGrass; Whale Song Leather|slate|Leather; Pressure Pearl|pearl|Marble; Squid Ink Silk|navy|Fabric; Brine Moss|teal|LeafyGrass
elemental: Black Smoker Vent|magma|CrackedLava|smoke; Undertow|sea|Glass|bubbles; Deepfrost|glacier|Ice|flakes; Glowcurrent|cyan|Neon|wisps; Abyssal Brine|abyss|Glass|bubbles; Pressure Steam|ash|Glass|smoke; Riptide|azure|Glass|drips
cosmic: Ocean Moon|sea|Basalt; Drowned Star|cobalt|Glass; Tidal Comet|aqua|Ice; Deep Nebula|indigo|Glass; Sunless Void|void|Slate; Sea of Stars|navy|Glass; Abyss Meteor|charcoal|Rock
== Colossal
stone: Giantstep Granite|pewter|Granite; Colossus Marble|snow|Marble; Mountainheart Basalt|charcoal|Basalt; Titanic Boulder|ash|Rock; Behemoth Slate|slate|Slate; Megalith Stone|storm|Rock; Hugeshard Limestone|chalk|Limestone
wood: Worldtree Oak|oak|Wood; Colossal Sequoia|mahogany|Wood; Titan Redwood|rust|Wood; Mammoth Pine|pine|Wood; Bigbough Elm|olive|Wood; Towering Teak|chestnut|Wood; Greatbeam Planks|walnut|WoodPlanks
metal: Colossus Bronze|bronze|Metal; Titansteel|steel|Metal; Giant Anvil Iron|charcoal|Metal; Juggernaut Plate|pewter|DiamondPlate; Mammoth Gold|gold|Metal; Megaton Lead|slate|Metal; Hulking Brass|brass|Metal
gem: Boulder Diamond|starlight|Glass; Giant Emerald|emerald|Glass; Titan Ruby|ruby|Glass; Colossal Sapphire|cobalt|Glass; Mountain Amethyst|amethyst|Glass; Megajade|jade|Glass; Huge Citrine|lemon|Glass
organic: Mastodon Wool|umber|Fabric; Giant Beetle Carapace|emerald|SmoothPlastic; Titan Moth Wing|ash|Fabric; Leviathan Leather|slate|Leather; Giant Lily Pad|moss|LeafyGrass; Roc Feather|charcoal|Fabric; Giant Spider Silk|silver|Fabric; Colossal Leaf|forest|LeafyGrass
elemental: Mega Tornado|storm|Glass|breeze; Titan Quake Rock|umber|Rock|dust; Colossal Wave|sea|Glass|drips; Megafrost|ice|Ice|flakes; Supervolcano|lava|CrackedLava|flames; Thunder Giant|thunder|Slate|sparks; Great Flood|azure|Glass|bubbles
cosmic: Gas Giant Glass|ochre|Glass; Supermassive Rock|deepspace|Rock; Red Giant Ember|scarlet|Glass; Titan Moon|pewter|Basalt; Colossal Comet|comet|Ice; Megastar|sun|Glass; Galaxy Wall|indigo|Glass
== Radiant
stone: Lighthouse Granite|silver|Granite; Lantern Limestone|chalk|Limestone; Beacon Basalt|charcoal|Basalt; Glowing Marble|snow|Marble; Shining Slate|steel|Slate; Sunlit Cobble|ochre|Cobblestone; Bright Quarry Rock|pewter|Rock
wood: Lampwood|amber|Wood; Beacon Oak|oak|Wood; Glowbark Birch|frost|Wood; Candle Pine|pine|Wood; Sunbeam Maple|ember|Wood; Torchwood|mahogany|Wood; Shimmer Elm|sage|Wood
metal: Lamplighter Brass|brass|Metal; Beacon Gold|gold|Metal; Shining Silver|silver|Metal; Gleam Steel|steel|Metal; Glint Platinum|pewter|Metal; Glow Bronze|bronze|Metal; Sunplate Iron|charcoal|DiamondPlate
gem: Prism Diamond|starlight|Glass; Radiant Topaz|amber|Glass; Glowstone Quartz|lemon|Glass; Beacon Ruby|ruby|Glass; Lantern Citrine|gold|Glass; Shine Sapphire|azure|Glass; Gleaming Peridot|lime|Glass
organic: Firefly Lantern|lime|Glass; Glowthread Silk|mint|Fabric; Sunflower Silk|lemon|Fabric; Glowcap Moss|aqua|LeafyGrass; Lightbug Wing|cyan|Glass; Moonmoth Silk|lavender|Fabric; Sunbathed Leather|walnut|Leather
elemental: Living Light|lemon|Neon|twinkles; Solar Flame|flame|CrackedLava|flames; Prism Ray|cyan|Glass|twinkles; Glow Ember|ember|CrackedLava|embers; Dawnfire|scarlet|CrackedLava|flames; Lightning Lantern|lightning|Neon|sparks; Sunlit Drizzle|aqua|Glass|drips; Radiant Frost|frost|Ice|flakes
cosmic: Lighthouse Star|starlight|Glass; Quasar Beam|cyan|Neon; Bright Nova|sun|Glass; Glowing Nebula|orchid|Glass; Sunrise Moon|pearl|Basalt; Starbeacon|comet|Glass; Lumen Comet|aurora|Ice
== Mirrored
stone: Mirror Marble|snow|Marble; Twin Peak Granite|pewter|Granite; Reflecting Slate|ink|Slate; Lookalike Rock|ash|Rock; Doubled Basalt|charcoal|Basalt; Echo Limestone|chalk|Limestone; Reverse Cobble|storm|Cobblestone
wood: Mirror Lake Willow|teal|Wood; Twinned Oak|oak|Wood; Reflection Birch|frost|Wood; Mirror Frame Walnut|walnut|WoodPlanks; Double Trunk Pine|pine|Wood; Flipside Elm|olive|Wood; Copycat Cedar|chestnut|Wood
metal: Quicksilver|silver|Metal; Mirror Steel|steel|Metal; Twin Gold|gold|Metal; Polished Chrome|pewter|Metal; Doppel Brass|brass|Metal; Inverse Iron|charcoal|Metal; Mirrorplate|ice|DiamondPlate
gem: Looking Glass Diamond|starlight|Glass; Twin Sapphire|cobalt|Glass; Mirror Emerald|emerald|Glass; Reflection Opal|mint|Glass; Double Amethyst|amethyst|Glass; Echo Garnet|wine|Glass; Gemini Topaz|amber|Glass
organic: Mirror Moth Silk|ash|Fabric; Twin Leaf|forest|LeafyGrass; Mirror Pond Moss|moss|LeafyGrass; Silvered Feather|silver|Fabric; Lookalike Leather|umber|Leather; Echo Seed|sage|Pebble; Doubled Silk|lavender|Fabric
elemental: Mirror Ice|glacier|Ice|flakes; Twin Flame|flame|CrackedLava|flames; Reflected Lightning|lightning|Neon|sparks; Still Lake Water|sea|Glass|drips; Echo Wind|frost|Glass|breeze; Mirage Heat|amber|Glass|mist; Double Rainbow|aurora|Glass|twinkles
cosmic: Mirror Moon|pearl|Basalt; Twin Suns|sun|Glass; Binary Pair|starlight|Glass; Reflected Galaxy|violet|Glass; Parallel World Rock|slate|Rock; Echo Nebula|nebula|Glass; Mirror Universe|indigo|Glass; Antimatter Shard|magenta|Glass
== Elder
stone: Eldergranite|pewter|Granite; Ancient Monolith|charcoal|Basalt; Wise Old Boulder|ash|Rock; Fossil Bed Slate|slate|Slate; Old World Marble|snow|Marble; Rune Elder Stone|storm|Rock; Grandmother Cobble|sage|Cobblestone; Lichen Elder Rock|moss|Rock
wood: Elder Oak|oak|Wood; Methuselah Pine|pine|Wood; Ancient Yew|forest|Wood; Greybeard Willow|ash|Wood; Old Growth Cedar|chestnut|Wood; Patriarch Redwood|rust|Wood; Wise Elm|olive|Wood
metal: Elder Iron|charcoal|CorrodedMetal; Ancient Bronze|bronze|Metal; Old Hoard Gold|gold|Metal; Patina Brass|jade|CorrodedMetal; Heirloom Silver|silver|Metal; Relic Steel|steel|Metal; Grandsire Tin|pewter|Foil
gem: Elder Emerald|forest|Glass; Ancient Sapphire|navy|Glass; Heirloom Ruby|crimson|Glass; Oldglow Opal|mint|Glass; Relic Amethyst|plum|Glass; Sage Jade|sage|Glass; Wisdom Topaz|ochre|Glass
organic: Elder Moss|moss|LeafyGrass; Ancient Fern|forest|LeafyGrass; Old Owl Feather|umber|Fabric; Heirloom Tapestry|wine|Fabric; Fossil Leaf|sage|Slate; Venerable Leather|walnut|Leather; Old Shepherd Wool|ash|Fabric
elemental: Elder Flame|ember|CrackedLava|flames; Ancient Glacier|glacier|Glacier|flakes; Old Storm|storm|Slate|mist; Primeval Magma|magma|CrackedLava|embers; Aged Lightning|lemon|Neon|sparks; Elder Wind|sage|Glass|breeze; Old Rain|steel|Glass|drips
cosmic: Elder Star|starlight|Glass; Ancient Moon|pewter|Basalt; Oldest Comet|comet|Ice; Elder Nebula|plum|Glass; Fossil Star Rock|slate|Rock; Ancient Void|void|Slate; Grey Dwarf Star|ash|Glass
== Genesis
stone: Origin Granite|pewter|Granite; Day One Bedrock|charcoal|Basalt; Dawnstone Slate|steel|Slate; Cradle Marble|snow|Marble; Genesis Cobble|storm|Cobblestone; Birthplace Rock|sage|Rock; Foundation Limestone|chalk|Limestone
wood: Seed of Forests|forest|Wood; Firstroot|umber|Wood; Origin Oak|oak|Wood; Dawn Sapling|lime|Wood; Cradlewood|walnut|WoodPlanks; Sprouting Cedar|chestnut|Wood; Genesis Pine|pine|Wood; Beginning Birch|frost|Wood
metal: Origin Iron|charcoal|Metal; Dawn Bronze|bronze|Metal; Creation Gold|gold|Metal; Primal Ore Steel|steel|Metal; Cradle Silver|silver|Metal; Genesis Brass|brass|Metal; Starter Tin|pewter|Foil
gem: Origin Diamond|starlight|Glass; Dawn Ruby|scarlet|Glass; Creation Emerald|emerald|Glass; Genesis Sapphire|azure|Glass; First Light Opal|mint|Glass; Seed Garnet|wine|Glass; Cradle Amethyst|violet|Glass
organic: First Soup Jelly|aqua|Glass; Dawn Feather|lemon|Fabric; First Leaf|lime|LeafyGrass; Genesis Moss|moss|LeafyGrass; Origin Silk|lavender|Fabric; New Growth Fern|emerald|LeafyGrass; Beginner Wool|ash|Fabric
elemental: Spark of Creation|lightning|Neon|sparks; Dawn Wind|frost|Glass|breeze; Origin Ice|ice|Ice|flakes; Primal Rain|azure|Glass|drips; Creation Magma|lava|CrackedLava|embers; Genesis Storm|storm|Slate|mist; Newborn Ember|ember|CrackedLava|embers
cosmic: Big Bang Dust|starlight|Sand; Earliest Galaxy|violet|Glass; Cradle Nebula|nebula|Glass; Origin Star|sun|Glass; Newborn Moon|pearl|Basalt; Dawn Comet|comet|Ice; Genesis Void|void|Slate
== Worldforged
stone: Anvil Stone|charcoal|Basalt; Whetstone|slate|Slate; Grindstone|pewter|Granite; Forge Hearth Brick|rust|Brick; Crucible Rock|storm|Rock; Quench Pool Marble|snow|Marble; Slag Cobble|ash|Cobblestone
wood: Bellows Oak|oak|Wood; Hammer Haft Ash|ash|Wood; Tongs Handle Hickory|walnut|Wood; Charcoal Pine|charcoal|Wood; Smithy Planks|chestnut|WoodPlanks; Forge Door Elm|umber|WoodPlanks; Quench Barrel Cedar|mahogany|Wood
metal: Worldforged Steel|steel|Metal; Anvil Iron|charcoal|Metal; Bellows Brass|brass|Metal; Quench Bronze|bronze|Metal; Tempered Gold|gold|Metal; Hammered Silver|silver|Metal; Crucible Alloy|pewter|Metal; Rivet Plate|slate|DiamondPlate
gem: Forgefire Ruby|ruby|Glass; Quench Sapphire|cobalt|Glass; Anvil Diamond|starlight|Glass; Smithy Emerald|emerald|Glass; Hearth Garnet|crimson|Glass; Tempered Topaz|amber|Glass; Slag Onyx|obsidian|Glass
organic: Apron Leather|umber|Leather; Bellows Leather|walnut|Leather; Smith Glove Canvas|ash|Fabric; Forge Soot Moss|charcoal|LeafyGrass; Quench Oil Silk|ink|Fabric; Hearth Wool|wine|Fabric; Coal Fern|forest|LeafyGrass
elemental: Forge Flame|flame|CrackedLava|flames; Quench Steam|frost|Glass|smoke; White Heat|lemon|Neon|sparks; Bellows Wind|sky|Glass|breeze; Molten Core|lava|CrackedLava|embers; Spark Shower|amber|Neon|sparks; Cinder Ash|ash|Ground|dust
cosmic: Planet Anvil|charcoal|Basalt; Star Crucible|sun|Glass; World Ore|slate|Rock; Moon Ingot|pewter|Metal; Forgeworld Rock|rust|Rock; Comet Slag|comet|Ice; Galaxy Hearth|violet|Glass
== Starforged
stone: Neutron Granite|pewter|Granite; Meteoric Basalt|charcoal|Basalt; Pulsar Slate|steel|Slate; Supernova Marble|snow|Marble; Solarstone|ochre|Rock; Stardust Limestone|chalk|Limestone; Cometrock Cobble|storm|Cobblestone
wood: Starbark Oak|oak|Wood; Sunforged Cedar|chestnut|Wood; Quasar Pine|pine|Wood; Moonlit Walnut|walnut|Wood; Nova Maple|crimson|Wood; Stellar Birch|frost|Wood; Orbitwood Planks|umber|WoodPlanks
metal: Starforged Steel|ice|Metal; Neutron Iron|charcoal|Metal; Supernova Gold|gold|Metal; Pulsar Silver|silver|Metal; Solar Bronze|bronze|Metal; Skyfall Iron|slate|Metal; Plasma Brass|brass|Metal
gem: Starforged Diamond|starlight|Glass; Supernova Ruby|scarlet|Glass; Pulsar Sapphire|azure|Glass; Neutron Emerald|emerald|Glass; Solar Topaz|amber|Glass; Nebula Amethyst|amethyst|Glass; Quasar Opal|aqua|Glass; Starheart Garnet|wine|Glass
organic: Starmoth Silk|lavender|Fabric; Sunbird Feather|ember|Fabric; Cosmic Moss|indigo|LeafyGrass; Starleaf|teal|LeafyGrass; Solar Wool|lemon|Fabric; Nova Fern|lime|LeafyGrass; Comet Tail Silk|comet|Fabric
elemental: Solar Gale|sun|Glass|breeze; Stellar Flame|flame|CrackedLava|flames; Plasma Arc|magenta|Neon|sparks; Starfrost|ice|Ice|flakes; Flare Fire|scarlet|CrackedLava|flames; Cosmic Storm|storm|Slate|mist; Ion Rain|cyan|Glass|drips
cosmic: Neutron Star|silver|Metal; Pulsar Core|cyan|Glass; Supernova Shard|orchid|Glass; Red Dwarf|crimson|Glass; White Dwarf Shard|starlight|Glass; Starforge Nebula|nebula|Glass; Magnetar Core|violet|Glass
== Eclipse
stone: Umbra Basalt|obsidian|Basalt; Penumbra Slate|ink|Slate; Totality Granite|charcoal|Granite; Crescent Moon Marble|pearl|Marble; Shadowfall Rock|thunder|Rock; Darkened Limestone|storm|Limestone; Eclipse Cobble|slate|Cobblestone
wood: Shadowbark Oak|ebony|Wood; Umbra Pine|pine|Wood; Darkened Ebony|void|Wood; Duskwillow|indigo|Wood; Crescent Elm|olive|Wood; Moonshade Walnut|walnut|Wood; Nightfall Planks|ink|WoodPlanks
metal: Corona Gold|gold|Metal; Umbral Steel|thunder|Metal; Eclipse Silver|silver|Metal; Totality Iron|charcoal|Metal; Shadow Bronze|bronze|Metal; Crescent Platinum|pewter|Metal; Darksun Brass|brass|Metal
gem: Corona Topaz|amber|Glass; Umbra Onyx|obsidian|Glass; Eclipse Sapphire|navy|Glass; Totality Diamond|starlight|Glass; Crescent Opal|mint|Glass; Shadow Amethyst|plum|Glass; Darkmoon Garnet|wine|Glass
organic: Shadow Moth Silk|charcoal|Fabric; Raven Feather|ink|Fabric; Nightbloom Moss|plum|LeafyGrass; Bat Wing Leather|umber|Leather; Eclipse Velvet|void|Fabric; Duskfern|forest|LeafyGrass; Crescent Leaf|olive|LeafyGrass; Umbral Wool|thunder|Fabric
elemental: Corona Fire|sun|CrackedLava|flames; Shadow Flame|violet|CrackedLava|flames; Eclipse Wind|storm|Glass|breeze; Umbral Ice|ink|Ice|flakes; Shadow Lightning|indigo|Neon|sparks; Dusk Mist|lavender|Glass|mist; Night Rain|navy|Glass|drips
cosmic: Black Sun|void|Glass; Corona Ring|lemon|Glass; Crescent Moon|pearl|Basalt; Umbra Nebula|plum|Glass; Totality Star|starlight|Glass; Dark Comet|charcoal|Ice; Eclipse Shard|deepspace|Glass
== Apex
stone: Summit Granite|silver|Granite; Pinnacle Marble|snow|Marble; Zenith Slate|steel|Slate; Highest Peak Rock|pewter|Rock; Ridgecrest Basalt|charcoal|Basalt; Capstone|ash|Limestone; Apex Cobble|storm|Cobblestone
wood: Summit Pine|pine|Wood; Treeline Fir|forest|Wood; Topmost Oak|oak|Wood; Peak Cedar|chestnut|Wood; Highland Walnut|walnut|Wood; Pinnacle Birch|frost|Wood; Lookout Planks|umber|WoodPlanks
metal: Apex Gold|gold|Metal; Summit Steel|steel|Metal; Zenith Silver|silver|Metal; Pinnacle Platinum|pewter|Metal; Peak Bronze|bronze|Metal; Topflight Brass|brass|Metal; Champion Iron|charcoal|Metal
gem: Apex Diamond|starlight|Glass; Zenith Sapphire|azure|Glass; Summit Emerald|emerald|Glass; Peak Ruby|ruby|Glass; Pinnacle Topaz|amber|Glass; Highest Opal|aqua|Glass; Champion Amethyst|amethyst|Glass
organic: Eagle Feather|umber|Fabric; Summit Moss|moss|LeafyGrass; Mountain Goat Wool|ash|Fabric; Alpine Lichen|sage|LeafyGrass; Yak Wool|walnut|Fabric; Peak Leather|chestnut|Leather; Condor Down|charcoal|Fabric
elemental: Summit Wind|frost|Glass|breeze; Peak Lightning|lightning|Neon|sparks; Zenith Sunfire|sun|CrackedLava|flames; Highest Glacier|glacier|Glacier|flakes; Alpine Storm|storm|Slate|mist; Topmost Ember|ember|CrackedLava|embers; Apex Avalanche|snow|Snow|flakes; Cloudpeak Rain|sky|Glass|drips
cosmic: Zenith Star|starlight|Glass; Apex Moon|pearl|Basalt; Summit Nebula|nebula|Glass; Highest Comet|comet|Ice; Pinnacle Galaxy|violet|Glass; Peak Quasar|cyan|Glass; Top of the Sky|azure|Glass
== Ultimate
stone: Final Granite|pewter|Granite; Endgame Basalt|charcoal|Basalt; Final Say Slate|ink|Slate; Curtain Call Marble|snow|Marble; Ultimate Boulder|ash|Rock; Finale Limestone|chalk|Limestone; Closing Stone|storm|Cobblestone
wood: Final Oak|oak|Wood; Final Autumn Maple|crimson|Wood; Endwood|ebony|Wood; Curtain Pine|pine|Wood; Ultimate Walnut|walnut|Wood; Finale Birch|frost|Wood; Last Stand Cedar|chestnut|Wood
metal: Final Steel|steel|Metal; Ultimate Gold|gold|Metal; Last Bell Bronze|bronze|Metal; Endgame Silver|silver|Metal; Finale Brass|brass|Metal; Omega Iron|charcoal|Metal; The Very Last Nail|nail|Metal
gem: Ultimate Diamond|starlight|Glass; Final Sapphire|cobalt|Glass; Last Emerald|emerald|Glass; Endgame Ruby|ruby|Glass; Finale Opal|aqua|Glass; Last Light Topaz|amber|Glass; Ultimate Amethyst|amethyst|Glass
organic: Last Feather|ash|Fabric; Final Bloom Moss|moss|LeafyGrass; Curtain Velvet|wine|Fabric; Ultimate Silk|lavender|Fabric; Endgame Leather|umber|Leather; Last Leaf|olive|LeafyGrass; Farewell Wool|silver|Fabric
elemental: Final Flame|flame|CrackedLava|flames; Last Lightning|lightning|Neon|sparks; Ultimate Frost|ice|Ice|flakes; Endstorm|thunder|Slate|mist; Dying Ember|ember|CrackedLava|embers; Closing Wind|frost|Glass|breeze; Closing Tide|sea|Glass|drips
cosmic: Last Star|starlight|Glass; Final Galaxy|violet|Glass; Ultimate Nebula|nebula|Glass; Heat Death Dust|ash|Sand; Final Moon|pearl|Basalt; Ultimate Void|void|Slate; Last Comet|comet|Ice; Omega Quasar|cyan|Glass
"""

LINES = {
    "Unbound": ["Broke its chains and kept going.", "No lock has ever held it twice.",
                "Wanders off when nobody is looking.", "Found the key and never looked back.",
                "Will not be tied down. Has tried."],
    "Timeless": ["Older than the clock that measures it.", "Ticks quietly when you are not listening.",
                 "Looks the same every century.", "Time goes around it, not through it.",
                 "Has never once been late."],
    "Skyborne": ["Fell up from the ground one stormy night.", "Smells faintly of rain and thunder.",
                 "Keep it weighed down or it floats off.", "Born above the clouds, raised by the wind.",
                 "Only lands when it wants to."],
    "Abyssal": ["Hauled up from the very bottom of the sea.", "Glows softly where no light reaches.",
                "Built for pressure. Loves it, really.", "Still damp, after all these years.",
                "Came up slowly so it wouldn't get the bends."],
    "Colossal": ["Far too big to fit in your pocket.", "Giants use it as a pebble.",
                 "Took a whole mountain to carry it here.", "Casts a shadow over three villages.",
                 "Measured in hills, not inches."],
    "Radiant": ["Lights up any room it is dropped in.", "Glows even at the bottom of a bag.",
                "Bring sunglasses. Seriously.", "The moon borrows light from it.", "Never casts a shadow."],
    "Mirrored": ["There are two of it. Possibly more.", "Copies whatever hits it, politely.",
                 "Left is right and right is left.", "Its twin is somewhere, waving.",
                 "Exactly the same on both sides."],
    "Elder": ["Was already old when the mountains were young.", "Wise, patient, and a little grumpy.",
              "Has outlived every hammer that hit it.", "Remembers the first rain.", "Older than old. Then some."],
    "Genesis": ["Here before anything else was.", "The first of its kind, and it knows it.",
                "Made on the morning of the first day.", "Still has that new-world smell.",
                "Where all the other materials came from."],
    "Worldforged": ["Hammered into shape on the anvil of worlds.", "Quenched in a whole ocean.",
                    "Still warm from the first forge.", "Shaped by a hammer the size of a moon.",
                    "Rings like a bell when struck."],
    "Starforged": ["Forged in the heart of a dying star.", "Hums the note a star sings.",
                   "Cooled in the space between galaxies.", "Pressed by gravity, polished by light.",
                   "Bright enough to read by at night."],
    "Eclipse": ["Only turns up when the sun goes dark.", "Wears a ring of fire like a crown.",
                "Half light, half shadow, all trouble.", "Swallows light and asks for more.",
                "Blinks once every few hundred years."],
    "Apex": ["Found at the very top of everything.", "Nothing sits higher than this.",
             "The view from up here is excellent.", "Climbed every peak to get here.", "Highest, finest, toughest."],
    "Ultimate": ["There is nothing after this. Almost.", "The last chapter of the last book.",
                 "Takes a final bow after every hit.", "Saved the best for last.", "No sequel planned."],
}
LAST_LINE = "No, really. This one is the last."

# words a name must not hold (shapes and tones like the flagged image's)
BANNED = re.compile(r"\b(egg|eggs|shell|coral|sponge|pod|peach|apricot|fig|plum|flesh|skin|lip|lips|tongue|"
                    r"belly|navel|hip|thigh|bud|blossom|petals?|fruit|hide|nude|bare|blush)\b", re.I)


def parse() -> list[tuple[str, dict[str, list[tuple[str, str, str, str]]]]]:
    tiers: list[tuple[str, dict[str, list[tuple[str, str, str, str]]]]] = []
    for line in DATA.strip().splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("=="):
            tiers.append((line[2:].strip(), {}))
            continue
        fam, rest = line.split(":", 1)
        items = []
        for item in rest.split(";"):
            bits = [b.strip() for b in item.split("|")]
            name, word, rmat = bits[:3]
            fx = bits[3] if len(bits) > 3 else DEFAULT_FX[fam.strip()]
            items.append((name, word, rmat, fx))
        tiers[-1][1][fam.strip()] = items
    return tiers


def hsv(c: str) -> tuple[float, float, float]:
    import colorsys
    return colorsys.rgb_to_hsv(*hexc(c))


def skin_like(c: str) -> bool:
    """The light skin-tone band: warm hue, middling saturation, light."""
    h, s, v = hsv(c)
    return (h * 360 <= 45 or h * 360 >= 345) and 0.10 <= s <= 0.70 and v >= 0.50


def from_lab(L: float, a: float, b: float) -> str:
    fy = (L + 16) / 116
    fx, fz = fy + a / 500, fy - b / 200

    def finv(t: float) -> float:
        return t ** 3 if t ** 3 > 0.008856 else (t - 16 / 116) / 7.787

    x, y, z = finv(fx) * 0.95047, finv(fy), finv(fz) * 1.08883
    r = 3.2406 * x - 1.5372 * y - 0.4986 * z
    g = -0.9689 * x + 1.8758 * y + 0.0415 * z
    bb = 0.0557 * x - 0.2040 * y + 1.0570 * z

    def gam(v: float) -> int:
        v = max(0.0, min(1.0, v))
        v = 12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055
        return round(v * 255)

    return "#%02X%02X%02X" % (gam(r), gam(g), gam(bb))


def jitter(word: str, key: str, taken: set[str]) -> str:
    """The word's colour, moved a little by a hash of the id; never into the
    skin band and never a colour already taken."""
    L0, a0, b0 = lab(COLOURS[word])
    for attempt in range(200):
        h = hashlib.sha256(f"{key}:{attempt}".encode()).digest()
        dL, da, db = ((h[i] / 255 - 0.5) * 2 for i in range(3))
        scale = 1 + attempt / 20
        c = from_lab(max(4, min(94, L0 + 7 * dL * scale)), a0 + 6 * da * scale, b0 + 6 * db * scale)
        if c not in taken and not skin_like(c):
            return c
    raise AssertionError((word, key))


def rows(have: dict[str, dict]) -> list[dict]:
    """All 700, commonest first: families take turns, each family's own
    order kept (its rarities in turn); The Very Last Nail last."""
    tiers = parse()
    taken = {v["color"].upper() for v in have.values()}
    spec_count = {f: {"power": 0, "control": 0, "luck": 0} for f in FAMILIES}
    per_family: dict[str, list[tuple[str, tuple[str, str, str, str]]]] = {f: [] for f in FAMILIES}
    for rid, fams in tiers:
        for fam in FAMILIES:
            per_family[fam] += [(rid, it) for it in fams[fam]]
    order: list[tuple[float, dict]] = []
    for fi, fam in enumerate(FAMILIES):
        items = per_family[fam]
        for k, (rid, (name, word, rmat, fxk)) in enumerate(items):
            mid = ident(name)
            col = jitter(word, mid, taken)
            taken.add(col.upper())
            counts = spec_count[fam]
            spec = min(CYCLE[fam], key=lambda s: (counts[s], CYCLE[fam].index(s)))
            counts[spec] += 1
            row = {"id": mid, "name": name, "family": fam, "color": col, "word": word, "impact": impact(rmat),
                   "rmat": rmat, "accent": lighter(col), "specialty": spec, "fx": fxk, "theme": rid}
            order.append(((k + 0.5 + fi / len(FAMILIES)) / len(items), row))
    order.sort(key=lambda t: t[0])
    out = [r for _, r in order]
    last = next(r for r in out if r["id"] == RAREST)
    out.remove(last)
    out.append(last)
    used: dict[str, int] = {}
    for r in out:
        if r["id"] == RAREST:
            r["desc"] = LAST_LINE
            continue
        lines = LINES[r["theme"]]
        n = used.get(r["theme"], 0)
        used[r["theme"]] = n + 1
        r["desc"] = lines[n % len(lines)]
    return out


def chances() -> list[int]:
    out = [round4(FROM * (TO / FROM) ** (i / N)) for i in range(1, N + 1)]
    out[-1] = TO
    return out


def check(have: dict[str, dict], mats: set[str], new: list[dict]) -> None:
    hexre = re.compile(r"^#[0-9A-F]{6}$")
    seen_id = set(have)
    seen_name = {v["name"].lower() for v in have.values()}
    seen_col = {v["color"].upper() for v in have.values()}
    fams: dict[str, int] = {}
    tiers = parse()
    assert [t for t, _ in tiers] == [r for r, _ in RARITIES], [t for t, _ in tiers]
    for t, (rid, fam_items) in enumerate(tiers):
        for fi, fam in enumerate(FAMILIES):
            want = 8 if fi == t % len(FAMILIES) else 7
            assert len(fam_items.get(fam, [])) == want, (rid, fam, len(fam_items.get(fam, [])), want)
    for r in new:
        assert re.fullmatch(r"[a-z]+", r["id"]), r["id"]
        assert r["id"] not in seen_id, f"id taken: {r['id']}"
        assert r["id"] not in REMOVED, f"id of a removed material: {r['id']}"
        assert r["name"].lower() not in seen_name, f"name taken: {r['name']}"
        assert r["color"].upper() not in seen_col, f"colour taken: {r['id']}"
        assert not BANNED.search(r["name"]), f"banned word: {r['name']}"
        assert not skin_like(r["color"]), f"skin-toned: {r['id']} {r['color']}"
        seen_id.add(r["id"])
        seen_name.add(r["name"].lower())
        seen_col.add(r["color"].upper())
        assert r["rmat"] in mats or r["rmat"] == "Glacier", f"{r['id']}: {r['rmat']}"
        assert hexre.match(r["color"]) and hexre.match(r["accent"]), r["id"]
        assert r["fx"] in FX_KINDS, r["id"]
        assert '"' not in r["desc"] and "\\" not in r["desc"] and len(r["desc"]) <= 80, r["id"]
        assert '"' not in r["name"], r["id"]
        fams[r["family"]] = fams.get(r["family"], 0) + 1
    assert len(new) == N and all(v == 100 for v in fams.values()) and len(fams) == 7, fams
    assert new[-1]["id"] == RAREST
    # every block of 50 is one theme, in order, so each rarity holds its own names
    for k, (rid, _) in enumerate(RARITIES):
        assert all(r["theme"] == rid for r in new[PER * k:PER * (k + 1)]), rid
    c = chances()
    assert c[-1] == TO and c[0] > FROM
    assert all(b > a for a, b in zip(c, c[1:])), "not increasing"
    steps = [b / a for a, b in zip([FROM] + c, c)]
    assert 1.006 < min(steps) and max(steps) < 1.014, (min(steps), max(steps))
    assert TITAN > TO


def limits(c: list[int]) -> list[int]:
    """Beyond's new limit, then each new rarity's but the last's."""
    out = [cut(FROM, c[0])]
    for k in range(len(RARITIES) - 1):
        out.append(cut(c[PER * (k + 1) - 1], c[PER * (k + 1)]))
    return out


def main() -> None:
    have, mats, text = existing()
    if RAREST in have:
        raise SystemExit("already added")
    new = rows(have)
    check(have, mats, new)
    c = chances()
    lim = limits(c)
    if "--check" in sys.argv:
        print(f"{len(new)} materials, 1 in {c[0]:,} to 1 in {c[-1]:,}: OK")
        print(f"  Beyond below {lim[0]:,}")
        for (rid, _), below in zip(RARITIES, lim[1:] + [None]):
            print(f"  {rid:12s} below {below if below else 'inf':>20}")
        if "-v" in sys.argv:
            for r, ch in zip(new, c):
                print(f"  {ch:>20,}  {r['id']:24s} {r['family']:9s} {r['color']} {r['theme']}")
        return
    anchor = f'\tm(\n\t\t"titanobsidian",\n\t\t"Titan Obsidian",\n\t\t{TITAN_OLD},\n'
    assert text.count(anchor) == 1
    block = "".join(spec_text(r, ch) for r, ch in zip(new, c))
    text = text.replace(anchor, block + anchor.replace(str(TITAN_OLD), str(TITAN)))
    old = '\t{ id = "Beyond", order = 25, color = "#33FF66", below = math.huge },\n'
    assert text.count(old) == 1
    lines = [old.replace("math.huge", str(lim[0]))]
    for k, ((rid, col), below) in enumerate(zip(RARITIES, lim[1:] + [None])):
        b = "math.huge" if below is None else str(below)
        lines.append(f'\t{{ id = "{rid}", order = {26 + k}, color = "{col}", below = {b} }},\n')
    text = text.replace(old, "".join(lines))
    CONFIG.write_text(text)
    fx = FX.read_text()
    tail = "\t-- end added\n"
    assert fx.count(tail) == 1
    FX.write_text(fx.replace(tail, "".join(fx_text(r) for r in new) + tail))
    PLAN.write_text(json.dumps([{k: r[k] for k in ("id", "family", "color", "word", "theme")} for r in new],
                               indent=1) + "\n")
    print(f"{len(new)} materials, 1 in {c[0]:,} to 1 in {c[-1]:,}; Titan Obsidian 1 in {TITAN:,}")


if __name__ == "__main__":
    main()
