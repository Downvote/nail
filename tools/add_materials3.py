#!/usr/bin/env python3
"""200 materials past Origin Point, up to 1 in 3 billion, and more rarities
between the materials (requests: "make more materials, up to 2b. how many
materials would that be?", then "make more rarities in between the
materials, make it 200 new slabs instead" and "make it go for 1 to 3b
instead").

    python3 tools/add_materials3.py          # writes them into the game
    python3 tools/add_materials3.py --check  # only checks the list

Chances: material i (1..200) is 1 in 400,000,000 * 7.5^(i/200), each about
1% rarer than the one before, the last at exactly 1 in 3,000,000,000.
Rounded to three significant figures as the rest are, four from a billion
up (at three, two neighbours a billion apart could round to one chance).
The 690 materials already in the game keep their chances.

Each is written into src/shared/Config.luau after Origin Point, with its
specialty (so the specialty cycle of the first materials is not moved),
and its effect layers into src/shared/MaterialFx.luau (effects are
switched off: MaterialFx.ON). Titan Obsidian, the boss-only material,
moves from 1 in 500 million to 1 in 3.75 billion so it stays rarer than
everything in play.

Rarities (Config.RARITIES): up to Mythic unchanged, one a decade. Past a
million each of the four rarities splits in two by count (Cosmic | Astral,
Ethereal | Celestial, Divine | Exalted, Transcendent | Eternal), and the
200 new materials make four of their own, 50 each (Primordial, Infinite,
Absolute, Omnipotent): 18 rarities, every one past a million holding 40 to
51 materials. Each limit lies halfway (in log) between the last material
of one and the first of the next, rounded to as few significant figures
(two, else three, four or five) as still fall strictly between them.

Looks: each material names BASE, a material whose Meshy slab its look is
made from, recoloured onto its own colour (tools/slabs/derive_looks.py);
written to tools/slabs/derived.json. The first 98 were picked by hand for
their pattern; the rest take the unused material of their family nearest
their colour (commoner than 1 in 77 million, so no new slab wears the
pattern of a neighbour).

Families: 28 or 29 of each of the seven, taking turns up the list so every
stretch has some of each; the grandest last.
"""

from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "src" / "shared" / "Config.luau"
FX = ROOT / "src" / "shared" / "MaterialFx.luau"
DERIVED = ROOT / "tools" / "slabs" / "derived.json"
FIT = ROOT / "assets" / "maps" / "meshy_slabs_shape" / "fit.json"

FROM, TO = 400_000_000, 3_000_000_000
TITAN = 3_750_000_000
BASE_BELOW = 77_000_000  # bases picked automatically are commoner than this

# (id, name, family, colour, impact kind, Roblox material, accent,
#  specialty, base look, effect layers [(kind, colour, rate)], description)
ORIG = [
    ("afterstone", "Afterstone", "stone", "#8C867A", "stone", "Basalt", "#D8C8A8", "power", "ruinstone",
     [("dust", "#D8C8A8", 0.5)], "What's left once everything has happened. Sturdy, though."),
    ("nextworldoak", "Next World Oak", "wood", "#8A6A48", "wood", "Wood", "#B8E8A0", "power", "oak",
     [("leaves", "#B8E8A0", 0.5)], "An acorn from the next universe, already grown up."),
    ("everbronze", "Everbronze", "metal", "#B07A40", "metal", "Metal", "#E8D0A0", "control", "bronze",
     [("sparks", "#E8D0A0", 0.4)], "Bronze that never got the memo about getting old."),
    ("wanderopal", "Wander Opal", "gem", "#C8D8E8", "crystal", "Glass", "#FFB8E8", "luck", "opal",
     [("twinkles", "#FFB8E8", 0.7)], "Stare into it and you'll forget where you were going."),
    ("moonrabbitfur", "Moon Rabbit Fur", "organic", "#E8E8F0", "wood", "Fabric", "#FFD8E8", "control", "fur",
     [("motes", "#FFD8E8", 0.5)], "The softest thing on the moon. The moon checked."),
    ("veilofmist", "Veil of Mist", "elemental", "#C0C8D8", "crystal", "Glass", "#F0F4FF", "control", "fogbank",
     [("mist", "#F0F4FF", 0.6)], "You can see right through it. Well, mostly."),
    ("hollowmoonstone", "Hollow Moon Stone", "cosmic", "#8A8A90", "stone", "Basalt", "#E8E8D0", "power",
     "moonrock", [("stars", "#E8E8D0", 0.5)], "The moon was hollow after all. This is the lid."),
    ("sleepinggiant", "Sleeping Giant", "stone", "#9A9078", "stone", "Limestone", "#C8D8A0", "control",
     "limestone", [("dust", "#C8D8A0", 0.4)], "Don't wake it. It's had a very long eon."),
    ("songbirdash", "Songbird Ash", "wood", "#BAAA92", "wood", "Wood", "#A8E0FF", "control", "songwood",
     [("motes", "#A8E0FF", 0.5)], "Every bird in the world learned its tune in these branches."),
    ("truecopper", "True Copper", "metal", "#C87048", "metal", "Metal", "#FFC8A0", "luck", "copper",
     [("sparks", "#FFC8A0", 0.4)], "The copper all the other copper is copied from."),
    ("tomorrowtopaz", "Tomorrow Topaz", "gem", "#F0A848", "crystal", "Glass", "#FFF0C8", "luck", "topaz",
     [("twinkles", "#FFF0C8", 0.7)], "Shows you what you'll look like tomorrow. Get some sleep."),
    ("eldercoral", "Elder Coral", "organic", "#E87868", "stone", "Pebble", "#FFE0D0", "control", "ghostcoral",
     [("bubbles", "#FFE0D0", 0.5)], "The reef the very first fish grew up on."),
    ("fourwindsstone", "Four Winds Stone", "elemental", "#A8C0C0", "stone", "Rock", "#F0FFF8", "control",
     "windstone", [("breeze", "#F0FFF8", 0.6)], "All four winds blow out of it at once. Hold on to your hat."),
    ("starchartslate", "Star Chart Slate", "cosmic", "#1E2A48", "stone", "Slate", "#FFE8A8", "control",
     "constellation", [("stars", "#FFE8A8", 0.6)], "Every star there is, labelled in very small handwriting."),
    ("hourlesssandstone", "Hourless Sandstone", "stone", "#D8B078", "stone", "Sandstone", "#FFF0C0", "luck",
     "dunestone", [("dust", "#FFF0C0", 0.5)], "Sand that fell out of an hourglass and decided to stay out."),
    ("agelessdriftwood", "Ageless Driftwood", "wood", "#C8C0B0", "wood", "Wood", "#A8D0D8", "control",
     "driftwood", [("motes", "#A8D0D8", 0.4)], "It has washed up on every shore at once."),
    ("nevernickel", "Nevernickel", "metal", "#9AA098", "metal", "Metal", "#E0E8E0", "control", "nickelsilver",
     [("sparks", "#E0E8E0", 0.4)], "Never tarnishes, never bends, never answers the door."),
    ("seaheartaquamarine", "Seaheart Aquamarine", "gem", "#58C0D8", "crystal", "Glass", "#E8FFFF", "control",
     "aquamarine", [("bubbles", "#E8FFFF", 0.5)], "The whole sea, folded up very small."),
    ("dinoamber", "Dino Amber", "organic", "#D88A20", "crystal", "Glass", "#FFE0A0", "luck", "amber",
     [("motes", "#FFE0A0", 0.5)], "There's a tiny dinosaur inside, and it's waving."),
    ("firstrainglass", "First Rain Glass", "elemental", "#8AB8D8", "crystal", "Glass", "#E8F8FF", "control",
     "glassrain", [("drips", "#E8F8FF", 0.6)], "Made from the first raindrop ever to fall. It took its time."),
    ("cometheart", "Comet Heart", "cosmic", "#70C8F0", "crystal", "Glass", "#FFFFFF", "power", "cometcrystal",
     [("stars", "#FFFFFF", 0.6)], "It has a long way to go and it's in a hurry."),
    ("cradlerock", "Cradle Rock", "stone", "#B8A8C8", "stone", "Rock", "#FFE0F0", "control", "pillowstone",
     [("dust", "#FFE0F0", 0.4)], "The next universe gets rocked to sleep on this."),
    ("legendbirch", "Legend Birch", "wood", "#E8E0D0", "wood", "Wood", "#C8A060", "control", "starbirch",
     [("leaves", "#C8A060", 0.4)], "Every legend was carved into this bark first."),
    ("tailfireiron", "Tailfire Iron", "metal", "#4A4858", "metal", "Metal", "#A8D8FF", "control", "meteornickel",
     [("sparks", "#A8D8FF", 0.5)], "Scraped off the tail of a comet, very quickly."),
    ("dreamtourmaline", "Dream Tourmaline", "gem", "#D85A9A", "crystal", "Glass", "#8AE8A0", "control",
     "tourmaline", [("twinkles", "#8AE8A0", 0.7)], "Dreams sort themselves by colour inside it."),
    ("royalhoneycomb", "Royal Honeycomb", "organic", "#EAAA32", "wood", "SmoothPlastic", "#FFF0B0", "luck",
     "honeycomb", [("drips", "#FFF0B0", 0.5)], "The bees here only take orders from the queen of queens."),
    ("neverthawsnow", "Neverthaw Snow", "elemental", "#F0F4FA", "crystal", "Ice", "#A8D0FF", "luck", "holysnow",
     [("flakes", "#FFFFFF", 0.6)], "Take it to the desert. It'll be fine."),
    ("doublesunset", "Double Sunset", "cosmic", "#F07850", "crystal", "Glass", "#FFD070", "luck", "binarystar",
     [("twinkles", "#FFD070", 0.6)], "Casts two shadows. Both of them are yours."),
    ("echolessbasalt", "Echoless Basalt", "stone", "#2E2C34", "stone", "Basalt", "#7A7890", "power", "marebasalt",
     [("dust", "#7A7890", 0.4)], "Shout at it. Nothing. Not even a rude reply."),
    ("sunsetspruce", "Sunset Spruce", "wood", "#A0603A", "wood", "Wood", "#FFB070", "control", "skypine",
     [("leaves", "#FFB070", 0.5)], "It's always golden hour around this tree."),
    ("promisesilver", "Promise Silver", "metal", "#D0D4E0", "metal", "Foil", "#FFFFFF", "luck", "dawnsilver",
     [("twinkles", "#FFFFFF", 0.5)], "Keeps every promise you make. Every single one."),
    ("lastlightquartz", "Last Light Quartz", "gem", "#F0B8A0", "crystal", "Glass", "#FFE8D0", "control", "quartz",
     [("twinkles", "#FFE8D0", 0.7)], "Holds the very last sunset, for safe keeping."),
    ("truthwriterquill", "Truthwriter Quill", "organic", "#F0E8D8", "wood", "Fabric", "#3A3050", "control",
     "griffinquill", [("motes", "#E8E0FF", 0.4)], "Writes only true things. Very awkward at parties."),
    ("tidecore", "Tidecore", "elemental", "#2C6C9C", "crystal", "Glass", "#A8F0FF", "control", "oceanstone",
     [("bubbles", "#A8F0FF", 0.6)], "Pulls the oceans in and out, like breathing."),
    ("dreamnebula", "Dream Nebula", "cosmic", "#A060C8", "crystal", "Glass", "#80E0F0", "control", "nebula",
     [("wisps", "#80E0F0", 0.6)], "A cloud of everything anyone has ever imagined."),
    ("fountainfloor", "Fountain Floor", "stone", "#7A9088", "stone", "Cobblestone", "#FFD870", "luck", "wishstone",
     [("twinkles", "#FFD870", 0.5)], "Every coin ever thrown in a fountain sank to rest on this."),
    ("nightlightwood", "Nightlight Wood", "wood", "#3A4A6A", "wood", "Wood", "#FFE890", "luck", "moonlantern",
     [("motes", "#FFE890", 0.6)], "Grows its own light so it can read in bed."),
    ("selfsamechrome", "Selfsame Chrome", "metal", "#E0E4EC", "metal", "Foil", "#FFFFFF", "control", "plating",
     [("twinkles", "#FFFFFF", 0.5)], "Look into it and you look back, only smugger."),
    ("auroraheart", "Aurora Heart", "gem", "#48C8A8", "crystal", "Glass", "#C8A8FF", "control", "borealite",
     [("wisps", "#C8A8FF", 0.6)], "The northern lights go home to this at the end of the night."),
    ("boneofthedeep", "Bone of the Deep", "organic", "#D8D0B8", "stone", "Limestone", "#6AA8B8", "power", "bone",
     [("bubbles", "#A8D8E0", 0.4)], "From something so big it got mistaken for an island."),
    ("worldquakerock", "Worldquake Rock", "elemental", "#6A5040", "stone", "Ground", "#E8A060", "power",
     "quakestone", [("dust", "#E8A060", 0.6)], "Tap it once and the ground starts thinking about moving."),
    ("starcradle", "Star Cradle", "cosmic", "#F2D2E2", "crystal", "Marble", "#FFF8D8", "luck", "protostar",
     [("stars", "#FFF8D8", 0.6)], "Newborn stars nap here between shines."),
    ("firstwall", "First Wall", "stone", "#A0604A", "stone", "Brick", "#E8C8A0", "power", "brick",
     [("dust", "#E8C8A0", 0.5)], "Built before there was anything to keep out."),
    ("lastleafmaple", "Last Leaf Maple", "wood", "#B05A30", "wood", "Wood", "#FFB040", "luck", "sunspotmaple",
     [("leaves", "#FFB040", 0.5)], "It's been holding on to that last leaf for ages."),
    ("orbitplatinum", "Orbit Platinum", "metal", "#D8D8E0", "metal", "Metal", "#B8D8FF", "luck", "platinum",
     [("twinkles", "#B8D8FF", 0.5)], "Goes round and round and never gets dizzy."),
    ("endlessamethyst", "Endless Amethyst", "gem", "#8A4AC8", "crystal", "Glass", "#E8C8FF", "power", "amethyst",
     [("twinkles", "#E8C8FF", 0.7)], "Facets all the way down."),
    ("nightingalesilk", "Nightingale Silk", "organic", "#2A2A48", "wood", "Fabric", "#C8C8FF", "control",
     "starsilk", [("motes", "#C8C8FF", 0.5)], "Spun by spiders who only work while you sleep."),
    ("longestwinter", "Longest Winter", "elemental", "#B8D8F0", "crystal", "Ice", "#FFFFFF", "control",
     "permafrost", [("flakes", "#FFFFFF", 0.7)], "It's been snowing in here since before snow."),
    ("planetforgeslag", "Planetforge Slag", "cosmic", "#5A3A30", "stone", "Basalt", "#FFA040", "power",
     "planetarycore", [("embers", "#FFA040", 0.5)], "The bits left over from making planets. Still impressive."),
    ("horizonmarble", "Horizon Marble", "stone", "#EADACA", "stone", "Marble", "#FFB8A0", "control",
     "cloudmarble", [("motes", "#FFB8A0", 0.4)], "Wherever you stand, it's always just over there."),
    ("dreamingwillow", "Dreaming Willow", "wood", "#8AA890", "wood", "Wood", "#E0D8FF", "control", "mistwillow",
     [("leaves", "#E0D8FF", 0.5)], "Its branches sway even when there's no wind. It's dreaming."),
    ("gravitylead", "Gravity Lead", "metal", "#3A3E48", "metal", "Metal", "#8A70D8", "power", "neutronium",
     [("dust", "#8A70D8", 0.4)], "So heavy that other things fall towards it, politely."),
    ("evergreenemerald", "Evergreen Emerald", "gem", "#20A058", "crystal", "Glass", "#B8FFD0", "power", "emerald",
     [("mist", "#B8FFD0", 0.5)], "Greener than the greenest thing, forever."),
    ("kirinantler", "Kirin Antler", "organic", "#E8D8B8", "stone", "Limestone", "#A8E8D0", "control",
     "whitehartantler", [("motes", "#A8E8D0", 0.5)], "From a beast that walks on grass without bending a blade."),
    ("lightningroot", "Lightning Root", "elemental", "#5A4A80", "crystal", "Glass", "#FFF8A0", "power",
     "lightningore", [("sparks", "#FFF8A0", 0.7)], "Where lightning strikes the ground, it puts down roots."),
    ("galaxyseed", "Galaxy Seed", "cosmic", "#4C3C8C", "crystal", "Glass", "#FFD8A0", "luck", "galaxycrystal",
     [("stars", "#FFD8A0", 0.6)], "Plant it somewhere dark and wait a billion years."),
    ("endlessstair", "Endless Stair", "stone", "#5A6A80", "stone", "Slate", "#D8E8FF", "control", "skystairslate",
     [("dust", "#D8E8FF", 0.4)], "Climbs forever. There's a landing every million steps."),
    ("wishbonewood", "Wishbone Wood", "wood", "#D8C0A0", "wood", "Wood", "#FFD8E8", "luck", "goldenbough",
     [("twinkles", "#FFD8E8", 0.5)], "Snap it in two and both halves win."),
    ("legendalloy", "Legend Alloy", "metal", "#7A6A9A", "metal", "Metal", "#E0C8FF", "luck", "runesteel",
     [("sparks", "#E0C8FF", 0.5)], "Three parts myth, one part metal, a dash of bragging."),
    ("crownfiregarnet", "Crownfire Garnet", "gem", "#9A1A38", "crystal", "Glass", "#FFB060", "power",
     "midnightgarnet", [("embers", "#FFB060", 0.5)], "It sat in every crown in every kingdom at once."),
    ("krakenshell", "Kraken Shell", "organic", "#604E80", "stone", "Slate", "#E070A0", "power", "shell",
     [("bubbles", "#E070A0", 0.5)], "The kraken moved out and took the furniture."),
    ("prismfall", "Prismfall", "elemental", "#E8E0F8", "crystal", "Glass", "#FFB8D8", "luck", "moonbow",
     [("twinkles", "#FFB8D8", 0.8)], "Where a rainbow touches the ground, this is what it leaves."),
    ("finalstar", "Final Star", "cosmic", "#F8F0E0", "crystal", "Glass", "#FFD8A0", "control", "whitedwarf",
     [("stars", "#FFD8A0", 0.7)], "The very last star to go out. It's in no hurry."),
    ("summitstone", "Summitstone", "stone", "#A8B0B8", "stone", "Granite", "#FFFFFF", "power", "granite",
     [("flakes", "#FFFFFF", 0.4)], "The top of the tallest mountain there will ever be."),
    ("starrootcedar", "Starroot Cedar", "wood", "#6A4A5A", "wood", "Wood", "#FFE8A8", "luck", "starfallcedar",
     [("stars", "#FFE8A8", 0.5)], "Roots in the ground, roots in the sky."),
    ("starforgesteel", "Starforge Steel", "metal", "#6A7090", "metal", "Metal", "#FFE8B8", "power", "damascus",
     [("sparks", "#FFE8B8", 0.6)], "Smelted in the heart of a star and cooled in a comet."),
    ("thousandfacet", "Thousandfacet", "gem", "#E0E8F8", "crystal", "Glass", "#FFD0F0", "power", "prism",
     [("twinkles", "#FFD0F0", 0.9)], "Exactly one thousand faces. It counted."),
    ("bloomofages", "Bloom of Ages", "organic", "#E8A0C0", "wood", "LeafyGrass", "#FFF0A0", "luck", "flowerstone",
     [("petals", "#FFC8E0", 0.6)], "Flowers once a millennium and makes a big fuss about it."),
    ("thunderheadcore", "Thunderhead Core", "elemental", "#4A5068", "stone", "Slate", "#FFF090", "power",
     "stormrock", [("sparks", "#FFF090", 0.7)], "Every storm starts with a rumble from in here."),
    ("edgeofforever", "Edge of Forever", "cosmic", "#2C1C4C", "stone", "Slate", "#FFB8F0", "control",
     "twilightrift", [("wisps", "#FFB8F0", 0.6)], "Don't lean too far over."),
    ("lastwordslate", "Last Word Slate", "stone", "#3E4654", "stone", "Slate", "#A8C8FF", "control", "glyphstone",
     [("motes", "#A8C8FF", 0.4)], "Whoever carved the final sentence pressed very hard."),
    ("millenniumyew", "Millennium Yew", "wood", "#7A3A30", "wood", "Wood", "#E0A080", "power", "rowanwood",
     [("leaves", "#E0A080", 0.4)], "It was already old when old things were young."),
    ("crownsteel", "Crown Steel", "metal", "#A8B0C0", "metal", "Metal", "#FFD870", "power", "oathsteel",
     [("sparks", "#FFD870", 0.5)], "Every crown there ever was, melted into one bar."),
    ("phoenixeye", "Phoenix Eye", "gem", "#E8602A", "crystal", "Glass", "#FFD040", "luck", "tigerseye",
     [("embers", "#FFD040", 0.6)], "It blinks, very slowly, once a century."),
    ("thunderbirdtalon", "Thunderbird Talon", "organic", "#3A4058", "stone", "Slate", "#FFE870", "power",
     "manticorespine", [("sparks", "#FFE870", 0.6)], "Still crackles if you rub it the wrong way."),
    ("northernfire", "Northern Fire", "elemental", "#48D8A0", "crystal", "Glass", "#C870FF", "luck",
     "seraphflame", [("wisps", "#C870FF", 0.7)], "Burns in every colour of the northern lights."),
    ("spareuniverse", "Spare Universe", "cosmic", "#3C2C6C", "crystal", "Glass", "#F0B8FF", "luck",
     "pocketuniverse", [("stars", "#F0B8FF", 0.7)], "In case the first one breaks. Keep somewhere dry."),
    ("foreverfloor", "Forever Floor", "stone", "#6E6A78", "stone", "Cobblestone", "#C8C0FF", "luck",
     "sanctumstone", [("dust", "#C8C0FF", 0.4)], "You can't fall any further than this. People have tried."),
    ("infinityelm", "Infinity Elm", "wood", "#9A7A58", "wood", "Wood", "#F0D8A8", "luck", "ancientwood",
     [("motes", "#F0D8A8", 0.5)], "Start counting its rings. You'll be there a while."),
    ("firsthammeriron", "Firsthammer Iron", "metal", "#5A5450", "metal", "Metal", "#FFB060", "power",
     "boltforgediron", [("sparks", "#FFB060", 0.7)], "The very first hammer was made from this. So was the second."),
    ("wishfallsapphire", "Wishfall Sapphire", "gem", "#2C4CCA", "crystal", "Glass", "#A8C8FF", "luck", "sapphire",
     [("twinkles", "#A8C8FF", 0.8)], "Every wish ever made sank to the bottom of it."),
    ("leviathanpearl", "Leviathan Pearl", "organic", "#E8E0F0", "crystal", "Marble", "#A8D8E8", "luck", "pearl",
     [("bubbles", "#A8D8E8", 0.5)], "From a clam the size of an island."),
    ("volcanocrown", "Volcano Crown", "elemental", "#3C2222", "stone", "CrackedLava", "#FF6020", "power",
     "volcanicrock", [("embers", "#FF6020", 0.8)], "The tip of the tallest volcano that will ever erupt."),
    ("milezero", "Mile Zero", "stone", "#CAC2B2", "stone", "Limestone", "#E0B050", "luck", "votivestone",
     [("motes", "#E0B050", 0.4)], "Every road in every world is measured from here."),
    ("grovecrownwood", "Grovecrown Wood", "wood", "#5A6A3A", "wood", "Wood", "#D8F0A0", "power", "dryadbark",
     [("leaves", "#D8F0A0", 0.6)], "The crown of the oldest grove, passed down from tree to tree."),
    ("ransomgold", "Ransom Gold", "metal", "#E8B848", "metal", "Metal", "#FFF0B0", "luck", "hoardgold",
     [("twinkles", "#FFF0B0", 0.7)], "Enough to buy back a kingdom, with change."),
    ("firstlightdiamond", "Firstlight Diamond", "gem", "#F0F4FF", "crystal", "Glass", "#FFE8B0", "power",
     "diamond", [("twinkles", "#FFE8B0", 0.9)], "It caught the very first sunrise and won't give it back."),
    ("lifeblossom", "Lifeblossom", "organic", "#6AA048", "wood", "Wood", "#FFE0F0", "luck", "livingwood",
     [("petals", "#FFE0F0", 0.6)], "Plant it anywhere and something grows. Even on rock."),
    ("sunforgeember", "Sunforge Ember", "elemental", "#F08020", "stone", "CrackedLava", "#FFF0A0", "power",
     "blazestone", [("embers", "#FFF0A0", 0.8)], "A coal from the sun's own forge. Bring oven gloves."),
    ("keystoneofall", "Keystone of All", "stone", "#C6B696", "stone", "Granite", "#FFE8A8", "power", "hengestone",
     [("motes", "#FFE8A8", 0.5)], "Pull this one out and the whole sky comes down."),
    ("rootofeverything", "Root of Everything", "wood", "#5A4030", "wood", "Wood", "#E8C878", "power", "rootwood",
     [("motes", "#E8C878", 0.6)], "Follow any root far enough and you end up here."),
    ("rebirthplume", "Rebirth Plume", "organic", "#E8582A", "wood", "Fabric", "#FFE070", "power", "phoenixplume",
     [("embers", "#FFE070", 0.7), ("motes", "#FFB070", 0.4)], "Burns up, grows back, burns up again. Very dramatic."),
    ("lastember", "Last Ember", "elemental", "#8A2A18", "stone", "CrackedLava", "#FF9A40", "luck", "emberstone",
     [("embers", "#FF9A40", 0.6)], "When everything else has burnt out, this one keeps going."),
    ("crownjewel", "Crown Jewel", "gem", "#C02050", "crystal", "Glass", "#FFE070", "luck", "throneruby",
     [("twinkles", "#FFE070", 1.0), ("motes", "#FFB8C8", 0.4)], "The one every other jewel wanted to be."),
    ("worldanvil", "World Anvil", "metal", "#3A3A44", "metal", "DiamondPlate", "#FF8A3A", "power", "castiron",
     [("sparks", "#FF8A3A", 0.9), ("embers", "#FFC070", 0.5)], "Where the planets were hammered round. Mind your fingers."),
    ("nextbang", "Next Big Bang", "cosmic", "#F8C860", "crystal", "Glass", "#FFFFFF", "power", "supernova",
     [("stars", "#FFFFFF", 0.9), ("sparks", "#FFE8A0", 0.6)], "Booked for later. Please keep the date free."),
    ("everafter", "Ever After", "cosmic", "#F8E0E8", "crystal", "Marble", "#FFF8C8", "luck", "starmarble",
     [("twinkles", "#FFF8C8", 0.9), ("stars", "#FFD8E8", 0.6)], "And they all lived happily. This is the ever."),
    ("omegapoint", "Omega Point", "cosmic", "#EAE2FF", "crystal", "Marble", "#FFFFFF", "power", "genesis",
     [("stars", "#FFFFFF", 1.0), ("twinkles", "#E0D8FF", 0.8)], "Everything was always heading here. You made it."),
]

# The other 102: (id, name, family, colour, impact kind, Roblox material,
# effect kind, description). Accent, specialty and base are worked out
# (accent: the colour lightened; specialty: whichever its family has least
# of; base: see above).
EXTRA = [
    # stone
    ("whisperwall", "Whisperwall", "stone", "#B8B0A0", "stone", "Plaster", "dust",
     "Lean in close. It has secrets, mostly about other walls."),
    ("lighthousestone", "Lighthouse Stone", "stone", "#DAD2C2", "stone", "Granite", "motes",
     "Built into every lighthouse that ever saved a ship."),
    ("moonquarrymarble", "Moonquarry Marble", "stone", "#D0D0D8", "stone", "Marble", "dust",
     "Cut from the far side of the moon, where nobody watches."),
    ("kingsroadcobble", "Kingsroad Cobble", "stone", "#8A8070", "stone", "Cobblestone", "dust",
     "Paved the road every hero has walked down."),
    ("gargoylegranite", "Gargoyle Granite", "stone", "#6A6A70", "stone", "Granite", "dust",
     "It moves when you're not looking. Don't look away."),
    ("riddlestone", "Riddlestone", "stone", "#CAAA7A", "stone", "Sandstone", "dust",
     "Answer its riddle and it lets you hit it."),
    ("lostcitybrick", "Lost City Brick", "stone", "#B07858", "stone", "Brick", "dust",
     "From a city that misplaced itself."),
    ("pactstone", "Pact Stone", "stone", "#4A5048", "stone", "Slate", "motes",
     "Swear on it and you'd better mean it."),
    ("pebbleofplenty", "Pebble of Plenty", "stone", "#9AA0A0", "stone", "Pebble", "twinkles",
     "Skip it across a lake and it comes back with friends."),
    ("atlasshoulderstone", "Atlas Shoulderstone", "stone", "#8A8E98", "stone", "Granite", "dust",
     "Holds up the sky on its days off."),
    ("dragonsleeprock", "Dragonsleep Rock", "stone", "#7A5A50", "stone", "Rock", "embers",
     "A dragon slept on it for a thousand years. Still warm."),
    ("craterrimstone", "Crater Rim Stone", "stone", "#5A5A60", "stone", "Basalt", "dust",
     "From the edge of the biggest crater on the moon."),
    ("runeofending", "Rune of Ending", "stone", "#3C364A", "stone", "Slate", "motes",
     "The last rune in the alphabet. Nobody says it out loud."),
    ("templestep", "Temple Step", "stone", "#D8CCB0", "stone", "Limestone", "dust",
     "Worn smooth by a billion polite feet."),
    # wood
    ("treehousetimber", "Treehouse Timber", "wood", "#A07850", "wood", "WoodPlanks", "leaves",
     "Every great plan was made in a treehouse built of this."),
    ("crowsnestpine", "Crow's Nest Pine", "wood", "#8A7050", "wood", "Wood", "leaves",
     "Cut from the tallest mast on the tallest ship."),
    ("wandwood", "Wandwood", "wood", "#6A4A38", "wood", "Wood", "twinkles",
     "Every wand that ever worked was cut from this."),
    ("silkbarksycamore", "Silkbark Sycamore", "wood", "#CABA9A", "wood", "Wood", "leaves",
     "Smooth as silk, and it knows it."),
    ("riverbendwillow", "Riverbend Willow", "wood", "#7A9A70", "wood", "Wood", "leaves",
     "Leans over the river to listen."),
    ("owlperchoak", "Owlperch Oak", "wood", "#6A5038", "wood", "Wood", "leaves",
     "Wise owls only sit on this one."),
    ("campfirestorywood", "Campfire Story Wood", "wood", "#8C4C2C", "wood", "Wood", "embers",
     "Burns slowly so the stories last longer."),
    ("cuckooclockwalnut", "Cuckoo Clock Walnut", "wood", "#5C3C2A", "wood", "Wood", "motes",
     "Says hello on the hour, every hour."),
    ("starlitacacia", "Starlit Acacia", "wood", "#A08048", "wood", "Wood", "stars",
     "Its flat top makes a perfect table for stars."),
    ("redwoodgiant", "Redwood Giant", "wood", "#8A3A28", "wood", "Wood", "leaves",
     "Its top is in a different weather forecast."),
    ("rainforestmahogany", "Rainforest Mahogany", "wood", "#6A2A20", "wood", "Wood", "drips",
     "Grew up in the rain and never once complained."),
    ("whistlingbamboo", "Whistling Bamboo", "wood", "#A8B868", "wood", "Wood", "breeze",
     "Hums in the breeze. Mostly sea shanties."),
    ("honeylocust", "Honeylocust", "wood", "#C89A50", "wood", "Wood", "leaves",
     "Sweet pods, sharp thorns, mixed messages."),
    ("shipwreckoak", "Shipwreck Oak", "wood", "#5A5040", "wood", "WoodPlanks", "bubbles",
     "It has been to the bottom of the sea and back. Twice."),
    # metal
    ("paladinplate", "Paladin Plate", "metal", "#B8C0C8", "metal", "DiamondPlate", "twinkles",
     "Polished every morning, dented every afternoon."),
    ("treasuremapbrass", "Treasure Map Brass", "metal", "#B89048", "metal", "Metal", "twinkles",
     "X marks the spot, and the spot is this."),
    ("clocktoweriron", "Clocktower Iron", "metal", "#4A4A50", "metal", "Metal", "sparks",
     "Has kept time for a city for a thousand years."),
    ("silverlight", "Silverlight", "metal", "#D8E0F0", "metal", "Foil", "twinkles",
     "Moonlight, hammered thin and left to cool."),
    ("thunderbronze", "Thunder Bronze", "metal", "#A06A38", "metal", "Metal", "sparks",
     "Rings like thunder when you strike it. Earplugs advised."),
    ("noonsteel", "Noonsteel", "metal", "#E8C878", "metal", "Metal", "sparks",
     "Forged at noon on the longest day of the year."),
    ("winterforgesteel", "Winterforge Steel", "metal", "#AABACA", "metal", "Metal", "flakes",
     "Quenched in snow from the top of the world."),
    ("coppersmithspride", "Coppersmith's Pride", "metal", "#D07848", "metal", "Metal", "sparks",
     "The best thing any coppersmith ever made. They still talk about it."),
    ("wishingbellbrass", "Wishing Bell Brass", "metal", "#C8A050", "metal", "Metal", "twinkles",
     "Ring it once and something nice happens."),
    ("rockettitanium", "Rocket Titanium", "metal", "#9AA0A8", "metal", "Metal", "sparks",
     "Built for going up. Very reluctant to come down."),
    ("gyroscopegold", "Gyroscope Gold", "metal", "#D8B050", "metal", "Metal", "twinkles",
     "Always knows which way is up."),
    ("mirrorshieldsteel", "Mirrorshield Steel", "metal", "#C8D0D8", "metal", "Foil", "twinkles",
     "Bounces back everything, compliments included."),
    ("deepseairon", "Deepsea Iron", "metal", "#3A4850", "metal", "Metal", "bubbles",
     "Raised from a wreck at the bottom of the deepest trench."),
    ("emperorplatinum", "Emperor Platinum", "metal", "#E0E0E8", "metal", "Metal", "twinkles",
     "Only emperors may hold it. You'll do."),
    ("quicksilveringot", "Quicksilver Ingot", "metal", "#C0C8D0", "metal", "Foil", "drips",
     "Never sits still. It's trying to leave right now."),
    # gem
    ("owleyetopaz", "Owl Eye Topaz", "gem", "#E8B040", "crystal", "Glass", "twinkles",
     "Sees perfectly in the dark. Judges you a bit."),
    ("rosediamond", "Rose Diamond", "gem", "#F0B8C8", "crystal", "Glass", "twinkles",
     "Smells faintly of roses. Nobody knows why."),
    ("oceanopal", "Ocean Opal", "gem", "#4AA8C8", "crystal", "Glass", "bubbles",
     "Has a small, polite wave going on inside."),
    ("midsummercitrine", "Midsummer Citrine", "gem", "#F0C838", "crystal", "Glass", "twinkles",
     "Bottled sunshine from the longest day."),
    ("dragonjade", "Dragon Jade", "gem", "#3A9A68", "crystal", "Glass", "mist",
     "A dragon carved itself out of it and left."),
    ("blackdiamond", "Black Diamond", "gem", "#2A2A34", "crystal", "Glass", "twinkles",
     "Darker than midnight, sharper than a pun."),
    ("snowopal", "Snow Opal", "gem", "#E8F0F8", "crystal", "Glass", "flakes",
     "Every snowflake that ever fell, in one stone."),
    ("spectrolite", "Spectrolite", "gem", "#4A5A6A", "crystal", "Glass", "twinkles",
     "Tilt it and it shows a different sunset."),
    ("embergarnet", "Ember Garnet", "gem", "#B02A20", "crystal", "Glass", "embers",
     "Glows like a coal that isn't finished with you yet."),
    ("fairyquartz", "Fairy Quartz", "gem", "#E8D0F0", "crystal", "Glass", "twinkles",
     "Tiny wings, tiny lights, tiny attitude."),
    ("kingfisherturquoise", "Kingfisher Turquoise", "gem", "#30B8C0", "crystal", "Glass", "twinkles",
     "Blue as the flash of a kingfisher's dive."),
    ("stormsapphire", "Storm Sapphire", "gem", "#3C4C8C", "crystal", "Glass", "sparks",
     "A thunderstorm, cut into facets."),
    ("velvetruby", "Velvet Ruby", "gem", "#8A1A30", "crystal", "Glass", "twinkles",
     "Soft to look at, very hard to hit."),
    ("twilightalexandrite", "Twilight Alexandrite", "gem", "#6A7A58", "crystal", "Glass", "twinkles",
     "Green by day, red by night, undecided at dusk."),
    ("heartofgoldberyl", "Heart of Gold Beryl", "gem", "#E8C050", "crystal", "Glass", "twinkles",
     "Golden beryl with a heart to match."),
    # organic
    ("mermaidscale", "Mermaid Scale", "organic", "#48B8A8", "crystal", "Glass", "bubbles",
     "Shimmers green and blue, and hums when it's wet."),
    ("seadragonscale", "Sea Dragon Scale", "organic", "#3A8A78", "stone", "Slate", "bubbles",
     "From a dragon who much preferred swimming."),
    ("owlfeather", "Owl Feather", "organic", "#B8A080", "wood", "Fabric", "motes",
     "Silent as falling snow. Very good at hide and seek."),
    ("butterflywing", "Butterfly Wing", "organic", "#F0A0C8", "wood", "Fabric", "petals",
     "One flap of it started a very gentle breeze."),
    ("hermitcrabshell", "Hermit Crab Shell", "organic", "#D89870", "crystal", "Marble", "bubbles",
     "Its owner moved somewhere bigger. This is the old house."),
    ("mammothwool", "Mammoth Wool", "organic", "#8A6A50", "wood", "Fabric", "motes",
     "Kept a mammoth warm through three ice ages."),
    ("goldengooseegg", "Golden Goose Egg", "organic", "#F0C850", "crystal", "Marble", "twinkles",
     "Laid by a goose with very expensive taste."),
    ("spiderqueensilk", "Spider Queen Silk", "organic", "#EAEAF2", "wood", "Fabric", "motes",
     "Stronger than steel, and she wants it back."),
    ("moonmoss", "Moon Moss", "organic", "#8AA878", "wood", "LeafyGrass", "spores",
     "Grows only in moonlight, on very quiet stones."),
    ("whalesongivory", "Whalesong Ivory", "organic", "#EAE2D2", "stone", "Limestone", "bubbles",
     "Hold it to your ear and you can hear the deep."),
    ("acornofages", "Acorn of Ages", "organic", "#A07040", "wood", "Wood", "leaves",
     "One day this will be the biggest tree there is."),
    ("blackpearl", "Black Pearl", "organic", "#2A2A3A", "crystal", "Marble", "twinkles",
     "Pirates fought over it for centuries. It doesn't care."),
    ("sunpetal", "Sunpetal", "organic", "#F0C030", "wood", "Fabric", "petals",
     "A petal off a flower the size of a house."),
    ("dragontooth", "Dragon Tooth", "organic", "#E8E0C8", "stone", "Limestone", "dust",
     "Lost in a fight with a very tough apple."),
    # elemental
    ("waterfallglass", "Waterfall Glass", "elemental", "#6AB8E0", "crystal", "Glass", "drips",
     "A slice of waterfall, still falling very slowly."),
    ("geyserstone", "Geyser Stone", "elemental", "#B8A890", "stone", "Rock", "mist",
     "Goes off every hour, right on time."),
    ("sandstormglass", "Sandstorm Glass", "elemental", "#D8B080", "crystal", "Glass", "dust",
     "A whole sandstorm, melted into one pane."),
    ("hearthfire", "Hearthfire", "elemental", "#E86A20", "stone", "CrackedLava", "embers",
     "The fire every home was gathered round."),
    ("icebergheart", "Iceberg Heart", "elemental", "#AADAF2", "crystal", "Ice", "flakes",
     "Only the tip of it is showing."),
    ("moonlightdew", "Moonlight Dew", "elemental", "#D0E0F0", "crystal", "Glass", "drips",
     "Gathered off the grass at midnight, one drop at a time."),
    ("whirlwindshard", "Whirlwind Shard", "elemental", "#C0D8D0", "crystal", "Glass", "breeze",
     "Spins on its own. Hold it with both hands."),
    ("thunderclaprock", "Thunderclap Rock", "elemental", "#5A5868", "stone", "Slate", "sparks",
     "Hit it and the sky claps back."),
    ("lavapearl", "Lava Pearl", "elemental", "#C04818", "crystal", "Glass", "embers",
     "A drop of lava that cooled into a perfect ball."),
    ("blizzardcore", "Blizzard Core", "elemental", "#D8E8F8", "crystal", "Ice", "flakes",
     "Every blizzard is wound up from in here."),
    ("drizzlestone", "Drizzle Stone", "elemental", "#8A98A8", "stone", "Slate", "drips",
     "Always slightly damp, never quite raining."),
    ("solarflareglass", "Solar Flare Glass", "elemental", "#F8A030", "crystal", "Glass", "embers",
     "A flare off the sun, caught in the act."),
    ("tidalwaveglass", "Tidal Wave Glass", "elemental", "#2C7CBA", "crystal", "Glass", "bubbles",
     "One big wave, stopped just before the splash."),
    ("wildfireash", "Wildfire Ash", "elemental", "#5C5252", "stone", "Ground", "embers",
     "What's left of the fire that cleared the old forest."),
    ("dawnbreeze", "Dawn Breeze", "elemental", "#F0D8C8", "crystal", "Glass", "breeze",
     "The first breath of morning, bottled."),
    # cosmic
    ("saturnringice", "Saturn Ring Ice", "cosmic", "#D8C8A8", "crystal", "Ice", "flakes",
     "One rock from the rings. The rest won't miss it."),
    ("meteorshowerglass", "Meteor Shower Glass", "cosmic", "#8AA8E8", "crystal", "Glass", "stars",
     "A hundred shooting stars, melted together."),
    ("kuiperice", "Kuiper Ice", "cosmic", "#A8C0D8", "crystal", "Ice", "flakes",
     "From the cold edge where the planets stop."),
    ("gammaburst", "Gamma Burst", "cosmic", "#F0F0A0", "crystal", "Glass", "stars",
     "The brightest flash there is. Don't look straight at it."),
    ("eventhorizon", "Event Horizon", "cosmic", "#1C1C2C", "stone", "Slate", "wisps",
     "Step past it and you're not coming back. Neither is the nail."),
    ("starquakecrust", "Starquake Crust", "cosmic", "#6A6A80", "stone", "Basalt", "dust",
     "A neutron star shrugged and this fell off."),
    ("orbitpearl", "Orbit Pearl", "cosmic", "#E0D8F0", "crystal", "Marble", "twinkles",
     "Goes round a little moon of its own."),
    ("nebulaember", "Nebula Ember", "cosmic", "#C05A8A", "crystal", "Glass", "embers",
     "A glowing coal from where stars are born."),
    ("starnurserydust", "Star Nursery Dust", "cosmic", "#E8C8E0", "stone", "Sandstone", "stars",
     "Where baby stars learn to shine."),
    ("darkstarshard", "Dark Star Shard", "cosmic", "#2A2040", "crystal", "Glass", "wisps",
     "A star that shines backwards. Rude."),
    ("galaxyspiral", "Galaxy Spiral", "cosmic", "#5A4AA8", "crystal", "Glass", "stars",
     "One arm of a galaxy, coiled up neatly."),
    ("quasarlens", "Quasar Lens", "cosmic", "#A8E0FF", "crystal", "Glass", "twinkles",
     "Brings the edge of the universe into focus."),
    ("reddwarfember", "Red Dwarf Ember", "cosmic", "#D84A2A", "stone", "CrackedLava", "embers",
     "A small star with a big temper."),
    ("moonshadowslate", "Moonshadow Slate", "cosmic", "#3A3A4A", "stone", "Slate", "wisps",
     "The shadow the moon casts, cut into slabs."),
    ("celestialcompass", "Celestial Compass", "cosmic", "#C8A868", "crystal", "Marble", "stars",
     "Always points to the most interesting star."),
]

FAMILIES = ("stone", "wood", "metal", "gem", "organic", "elemental", "cosmic")
CYCLE = {  # Config's SPECIALTY_CYCLE: breaks ties when a family is even
    "wood": ("control", "power", "luck"),
    "stone": ("power", "control", "luck"),
    "metal": ("power", "luck", "control"),
    "gem": ("luck", "control", "power"),
    "organic": ("control", "power", "luck"),
    "elemental": ("control", "power", "luck"),
    "cosmic": ("luck", "control", "power"),
}
# the four rarities above Mythic and where each now splits in two, by count
# (the old name keeps the commoner half), then the new band's four
SPLITS = [("Cosmic", "Astral"), ("Ethereal", "Celestial"), ("Divine", "Exalted"), ("Transcendent", "Eternal")]
NEW_RARITIES = ["Primordial", "Infinite", "Absolute", "Omnipotent"]
COLORS = {
    "Common": "#B6A6AA", "Uncommon": "#86CC5E", "Rare": "#5AA8FF", "Epic": "#C77DFF",
    "Legendary": "#FFB347", "Mythic": "#FF4D6D", "Cosmic": "#A66BFF", "Astral": "#7C8CFF",
    "Ethereal": "#7FE8D8", "Celestial": "#8FD8FF", "Divine": "#FFE27A", "Exalted": "#FF9466",
    "Transcendent": "#FFB8F4", "Eternal": "#F3E9C6", "Primordial": "#5EE08A", "Infinite": "#FF6FD8",
    "Absolute": "#C6FF4F", "Omnipotent": "#FFFFFF",
}


def hexc(c: str) -> tuple[float, float, float]:
    return tuple(int(c[i:i + 2], 16) / 255 for i in (1, 3, 5))  # type: ignore[return-value]


def lab(c: str) -> tuple[float, float, float]:
    def lin(v: float) -> float:
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4

    r, g, b = (lin(v) for v in hexc(c))
    x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
    y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883

    def f(t: float) -> float:
        return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116

    return 116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))


def lighter(c: str, k: float = 0.55) -> str:
    return "#" + "".join(f"{round(255 * (v + (1 - v) * k)):02X}" for v in hexc(c))


def round_chance(x: float) -> int:
    """Three significant figures, four from a billion up."""
    digits = 4 if x >= 1e9 else 3
    p = 10 ** (int(math.floor(math.log10(x))) - (digits - 1))
    return int(round(x / p) * p)


def existing() -> tuple[dict[str, dict], set[str], str]:
    text = CONFIG.read_text()
    have: dict[str, dict] = {}
    for call in re.findall(r"\tm\(\n(.*?)\n\t\)", text, re.S):
        s = re.findall(r'"([^"]*)"', call)
        ch = int(re.search(r"\n\t\t(\d+),\n", call).group(1))
        have[s[0]] = {"name": s[1], "family": s[2], "color": s[3], "chance": ch, "boss": "boss =" in call}
    mats = set(re.findall(r'\n\t\t"(?:stone|wood|metal|crystal)",\n\t\t"(\w+)",', text))
    return have, mats, text


def rows(have: dict[str, dict]) -> list[tuple]:
    """All 200, commonest first, every field filled in."""
    fit = json.loads(FIT.read_text())
    fitted = {k for k, v in fit.items() if v.get("mode") == "shape" and "inner" in v and not v.get("left_out")}
    used = {r[8] for r in ORIG}
    spec_count = {f: {"power": 0, "control": 0, "luck": 0} for f in FAMILIES}
    for r in ORIG:
        spec_count[r[2]][r[7]] += 1
    full: dict[str, tuple] = {r[0]: r for r in ORIG}
    for mid, name, fam, col, kind, rmat, fxk, desc in EXTRA:
        counts = spec_count[fam]
        spec = min(CYCLE[fam], key=lambda s: (counts[s], CYCLE[fam].index(s)))
        counts[spec] += 1
        target = lab(col)
        pool = [k for k, v in have.items()
                if v["family"] == fam and k in fitted and k not in used and not v["boss"] and v["chance"] < BASE_BELOW]
        base = min(pool, key=lambda k: (sum((a - b) ** 2 for a, b in zip(lab(have[k]["color"]), target)), k))
        used.add(base)
        acc = lighter(col)
        full[mid] = (mid, name, fam, col, kind, rmat, acc, spec, base, [(fxk, acc, 0.5)], desc)
    # each family in turn: the extras and the first 98 alternating, the first
    # 98's own order kept (their grandest last)
    order: list[tuple[float, str]] = []
    for fi, fam in enumerate(FAMILIES):
        a = [r[0] for r in EXTRA if r[2] == fam]
        b = [r[0] for r in ORIG if r[2] == fam]
        merged: list[str] = []
        while a or b:
            if a and (len(a) >= len(b)):
                merged.append(a.pop(0))
            if b:
                merged.append(b.pop(0))
        n = len(merged)
        for k, mid in enumerate(merged):
            order.append(((k + 0.5 + fi / len(FAMILIES)) / n, mid))
    order.sort()
    ids = [mid for _, mid in order]
    # the rarest is Omega Point
    ids.remove("omegapoint")
    ids.append("omegapoint")
    return [full[i] for i in ids]


def chances(n: int) -> list[int]:
    out = [round_chance(FROM * (TO / FROM) ** (i / n)) for i in range(1, n + 1)]
    out[-1] = TO
    return out


def check(have: dict[str, dict], mats: set[str], new: list[tuple]) -> None:
    hexre = re.compile(r"^#[0-9A-F]{6}$")
    mine = {r[0] for r in new}
    seen_id = set(have) - mine
    seen_name = {v["name"].lower() for k, v in have.items() if k not in mine}
    fams: dict[str, int] = {}
    fx_kinds = {"flames", "embers", "smoke", "mist", "breeze", "motes", "spores", "petals", "leaves", "flakes",
                "bubbles", "sparks", "twinkles", "stars", "wisps", "dust", "drips"}
    bases: set[str] = set()
    # every material its own colour (BlockLooks.spec): 28 picked by hand
    # matched one already in the game and were moved 2 or 3 steps off it
    seen_col = {v["color"].upper() for k, v in have.items() if k not in mine}
    for row in new:
        mid, name, fam, col, kind, rmat, acc, spec, base, fx, desc = row
        assert col.upper() not in seen_col, f"colour taken: {mid} {col}"
        seen_col.add(col.upper())
        assert re.fullmatch(r"[a-z]+", mid), mid
        assert mid not in seen_id, f"id taken: {mid}"
        assert name.lower() not in seen_name, f"name taken: {name}"
        seen_id.add(mid)
        seen_name.add(name.lower())
        assert fam in FAMILIES, mid
        assert kind in {"stone", "wood", "metal", "crystal"}, mid
        assert rmat in mats, f"{mid}: {rmat}"
        assert hexre.match(col) and hexre.match(acc), mid
        assert spec in {"power", "control", "luck"}, mid
        assert base in have and base not in mine, f"{mid}: base {base}"
        assert base not in bases, f"base used twice: {base}"
        bases.add(base)
        assert 1 <= len(fx) <= 2 and all(k in fx_kinds and hexre.match(c) and 0 < r <= 1.5 for k, c, r in fx), mid
        assert '"' not in desc and len(desc) <= 80, mid
        fams[fam] = fams.get(fam, 0) + 1
    assert len(new) == 200 and len(fams) == 7 and all(28 <= v <= 29 for v in fams.values()), fams
    c = chances(len(new))
    assert c[-1] == TO and c[0] > FROM
    assert all(b > a for a, b in zip(c, c[1:])), "not increasing"
    steps = [b / a for a, b in zip([FROM] + c, c)]
    assert 1.006 < min(steps) and max(steps) < 1.014, (min(steps), max(steps))


def rarities(have: dict[str, dict], new: list[tuple], c: list[int]) -> list[tuple[str, int | None]]:
    """(id, below) for every rarity, commonest first: Common to Mythic as
    they are, then the splits and the new band's four."""
    decade = [("Common", 10), ("Uncommon", 100), ("Rare", 1000), ("Epic", 10000), ("Legendary", 100000),
              ("Mythic", 1000000)]
    old = [("Cosmic", 1_000_000, 3_750_000), ("Ethereal", 3_750_000, 16_300_000),
           ("Divine", 16_300_000, 77_000_000), ("Transcendent", 77_000_000, FROM + 1)]
    play = sorted(v["chance"] for v in have.values() if not v["boss"])

    def cut(lo: float, hi: float) -> int:
        """A limit halfway (in log) between lo and hi, rounded to the fewest
        significant figures (2 to 5) that stay strictly between them."""
        mid = math.sqrt(lo * hi)
        for digits in (2, 3, 4, 5):
            p = 10 ** (int(math.floor(math.log10(mid))) - (digits - 1))
            v = int(round(mid / p) * p)
            if lo < v <= hi:
                return v
        raise AssertionError((lo, hi))

    out: list[tuple[str, int | None]] = list(decade)
    for (name, lo, hi), (_, extra) in zip(old, SPLITS):
        inside = [ch for ch in play if lo <= ch < hi]
        half = len(inside) // 2
        out.append((name, cut(inside[half - 1], inside[half])))
        out.append((extra, hi if name != "Transcendent" else cut(FROM, c[0])))
    for k, name in enumerate(NEW_RARITIES):
        out.append((name, cut(c[50 * (k + 1) - 1], c[50 * (k + 1)]) if k < 3 else None))
    return out


def spec_text(row: tuple, chance: int) -> str:
    mid, name, fam, col, kind, rmat, acc, spec, base, fx, desc = row
    return (f'\tm(\n\t\t"{mid}",\n\t\t"{name}",\n\t\t{chance},\n\t\t"{fam}",\n\t\t"{col}",\n'
            f'\t\t"{kind}",\n\t\t"{rmat}",\n\t\t"{desc}",\n\t\t{{\n\t\t\taccent = "{acc}",\n'
            f'\t\t\tspecialty = "{spec}",\n\t\t}}\n\t),\n')


def fx_text(row: tuple) -> str:
    layers = ", ".join(f'L("{k}", "{c}", nil, {r:g})' for k, c, r in row[9])
    return f"\t{row[0]} = {{ {layers} }},\n"


def rarity_text(table: list[tuple[str, int | None]]) -> str:
    lines = []
    for order, (rid, below) in enumerate(table, 1):
        b = "math.huge" if below is None else str(below)
        lines.append(f'\t{{ id = "{rid}", order = {order}, color = "{COLORS[rid]}", below = {b} }},\n')
    return "Config.RARITIES = {\n" + "".join(lines) + "} :: { RarityDef }"


def main() -> None:
    have, mats, text = existing()
    new = rows(have)
    check(have, mats, new)
    c = chances(len(new))
    table = rarities(have, new, c)
    if "--check" in sys.argv:
        print(f"{len(new)} materials, 1 in {c[0]:,} to 1 in {c[-1]:,}: OK")
        for (rid, below) in table:
            print(f"  {rid:13s} below {below if below else 'inf':>14}")
        for r, ch in zip(new, c):
            print(f"  {ch:>14,}  {r[0]:20s} {r[2]:9s} {r[7]:7s} base {r[8]}")
        return
    if "afterstone" in have:
        raise SystemExit("already added")
    anchor = '\tm(\n\t\t"titanobsidian",\n\t\t"Titan Obsidian",\n\t\t500000000,\n'
    assert text.count(anchor) == 1
    block = "".join(spec_text(r, ch) for r, ch in zip(new, c))
    text = text.replace(anchor, block + anchor.replace("500000000", str(TITAN)))
    rar = re.compile(r"Config\.RARITIES = \{\n.*?\} :: \{ RarityDef \}", re.S)
    assert len(rar.findall(text)) == 1
    text = rar.sub(lambda _: rarity_text(table), text)
    CONFIG.write_text(text)
    fx = FX.read_text()
    tail = "\t-- end added\n"
    assert fx.count(tail) == 1
    fx = fx.replace(tail, "".join(fx_text(r) for r in new) + tail)
    FX.write_text(fx)
    DERIVED.write_text(json.dumps({r[0]: r[8] for r in new}, indent=1) + "\n")
    print(f"{len(new)} materials, 1 in {c[0]:,} to 1 in {c[-1]:,}; Titan Obsidian 1 in {TITAN:,}; "
          f"{len(table)} rarities")


if __name__ == "__main__":
    main()
