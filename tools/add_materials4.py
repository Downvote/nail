#!/usr/bin/env python3
"""350 materials past Omega Point, up to 1 in 100 billion, in seven new
rarities (request: "Make much more materials up to 1 in 100B. You can use
meshy for more slabs, and modify some for others where possible.").

    python3 tools/add_materials4.py          # writes them into the game
    python3 tools/add_materials4.py --check  # only checks and prints the plan

Chances: material i (1..350) is 1 in 3,000,000,000 * (100/3)^(i/350), each
about 1% rarer than the one before (the same spacing as the 200 before
them), the last at exactly 1 in 100,000,000,000. Four significant figures,
as from a billion up. The 890 materials already in the game keep theirs.

Each is written into src/shared/Config.luau before Titan Obsidian, the
boss-only material, which moves to 1 in 125 billion so it stays rarer than
everything in play; its effect layers go into src/shared/MaterialFx.luau
(effects are switched off: MaterialFx.ON).

Rarities: the 890 keep theirs; Omnipotent, the top until now, gets a limit,
and the 350 make seven new ones, 50 each, commonest first: Sovereign,
Ineffable, Boundless, Paradox, Unwritten, Singular, Beyond (25 rarities in
all). Each limit lies halfway (in log) between the last material of one and
the first of the next, rounded to as few significant figures as still fall
between them, as before. *Call*: the names and themes. Each rarity's
materials share a theme: royal (Sovereign), things nobody can put into
words (Ineffable), endless and wide (Boundless), impossible (Paradox),
stories and fates not yet written (Unwritten), one of a kind (Singular),
from outside everything (Beyond). The rarest is The Last Nail.

Families: 50 of each of the seven, taking turns up the list.

Looks (*call*, for "modify some for others where possible"): a material
is made from an existing Meshy slab (tools/slabs/derive_looks.py, the
recolour the 200 before used) when one of its own family, not yet used as
a base, sits within DERIVE_DE (CIE Lab distance) of its colour; the closest
pairs are matched first. The rest get new Meshy slabs, 16 to a tray
(tools/slabs/tray_batches.py --ids); a tray's spare places go to the
derived materials furthest from their base. Writes:

- tools/slabs/derived.json: merged, the new derived ones added;
- tools/slabs/meshy_new.json: the ids that get Meshy slabs, in order;
- tools/slabs/hammer_base.json: for each Meshy one, the material of its
  family nearest in colour, whose hammer model it wears (the game draws
  the basic hammer, Config.BASIC_HAMMER, so only if that is turned off).
"""

from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from add_materials3 import CYCLE, FAMILIES, existing, lab, lighter  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "src" / "shared" / "Config.luau"
FX = ROOT / "src" / "shared" / "MaterialFx.luau"
SLABS = ROOT / "tools" / "slabs"
DERIVED = SLABS / "derived.json"
MESHY_NEW = SLABS / "meshy_new.json"
HAMMER_BASE = SLABS / "hammer_base.json"
FIT = ROOT / "assets" / "maps" / "meshy_slabs_shape" / "fit.json"

FROM, TO = 3_000_000_000, 100_000_000_000
TITAN_OLD, TITAN = 3_750_000_000, 125_000_000_000
N = 350
DERIVE_DE = 8.0
RAREST = "thelastnail"

RARITIES = [
    ("Sovereign", "#FF5A36"),
    ("Ineffable", "#36E0FF"),
    ("Boundless", "#FFC21A"),
    ("Paradox", "#B8A6FF"),
    ("Unwritten", "#3D6BFF"),
    ("Singular", "#FF3D9A"),
    ("Beyond", "#33FF66"),
]

# (name, colour, Roblox material, effect kind, description), commonest
# first; seven or eight per new rarity, in its theme.
NEW: dict[str, list[tuple[str, str, str, str, str]]] = {
    "stone": [
        ("Throne Granite", "#8A7E86", "Granite", "dust", "Seven kings sat on it. It was not impressed by any of them."),
        ("Crownstone", "#A89470", "Limestone", "twinkles", "Every crown was set on this to see if it fit."),
        ("Regent Marble", "#E6DCE4", "Marble", "dust", "Rules the quarry while the real marble is away."),
        ("Coronation Slate", "#3E4458", "Slate", "dust", "The steps every new ruler climbs, worn smooth by nerves."),
        ("Palace Flagstone", "#C8B898", "Cobblestone", "dust", "Polished by a thousand years of very important footsteps."),
        ("Emperor Basalt", "#34303A", "Basalt", "dust", "Black as an emperor's mood at breakfast."),
        ("Heraldry Stone", "#7A5A4A", "Rock", "dust", "Carved with every coat of arms. Twice for the vain ones."),
        ("Nameless Rock", "#8E8C86", "Rock", "dust", "Nobody could agree on a name, so it stayed quiet."),
        ("Unspoken Slate", "#4A5060", "Slate", "mist", "Something important is written on it, but it won't say."),
        ("Secret Sandstone", "#D0A880", "Sandstone", "dust", "Keeps a secret in every grain. Not telling."),
        ("Sphinx Riddle Rock", "#9A8AA8", "Rock", "motes", "Answer its riddle and it lets you hit it. Fair."),
        ("Dreamquarry Stone", "#B8B0D8", "Limestone", "mist", "Mined from inside a dream about a quarry."),
        ("Whisper Granite", "#A8A0A0", "Granite", "breeze", "Put your ear to it. It's gossiping about the mountains."),
        ("Wordless Obelisk", "#5C5A66", "Basalt", "dust", "Stands there meaningfully. Refuses to explain."),
        ("Horizon Stone", "#C8B8A0", "Sandstone", "dust", "Always a bit further away than it looks."),
        ("Endless Shale", "#6A6E74", "Slate", "dust", "Layer after layer after layer. Bring a snack."),
        ("Farthest Cairn", "#8A8478", "Cobblestone", "breeze", "Built by the last traveller at the very end of the road."),
        ("Everywhere Pebble", "#A0988C", "Pebble", "dust", "Found on every beach at the same time."),
        ("Wide Sky Chalk", "#E8ECF0", "Limestone", "breeze", "Draw the sky with it. It goes on and on."),
        ("Continent Root", "#5A5048", "Rock", "dust", "Every continent is standing on this. Gently."),
        ("Allroads Cobble", "#8C8070", "Cobblestone", "dust", "Every road leads here eventually."),
        ("Floating Granite", "#B4AEB8", "Granite", "motes", "Heavier than a mountain and floats like a feather."),
        ("Featherweight Basalt", "#3A3840", "Basalt", "motes", "Weighs nothing. Breaks everything."),
        ("Liquid Marble", "#D8D0E8", "Marble", "drips", "Pours like syrup, sets like stone, can't decide."),
        ("Inverted Peak", "#9098A8", "Rock", "dust", "Its summit points down. It's fine with it."),
        ("Roaring Hush", "#7A7888", "Slate", "dust", "So quiet it's deafening. Earplugs useless."),
        ("Yesterday Gravel", "#A89C8C", "Pebble", "dust", "Arrived before it was mined."),
        ("Round Square", "#C0B49C", "Limestone", "dust", "Perfectly round. Also perfectly square. Don't ask."),
        ("Unwritten Tablet", "#E0D8C8", "Limestone", "dust", "Waiting for the first word. No pressure."),
        ("Prophecy Stone", "#6A5A80", "Slate", "motes", "Predicted this exact hammer blow. Smugly."),
        ("Fate Flint", "#4E4A48", "Rock", "sparks", "Strike it once and your future catches fire."),
        ("Saga Sandstone", "#C89A6A", "Sandstone", "dust", "Layers of a story too long for any book."),
        ("Chapter Stone", "#988878", "Cobblestone", "dust", "Every chapter starts with someone hitting this."),
        ("Epilogue Granite", "#A0A4AC", "Granite", "dust", "Says what happened to everyone afterwards."),
        ("Mapless Rock", "#8A7860", "Rock", "dust", "Comes from a place no map has drawn yet."),
        ("The Only Pebble", "#B0A8A0", "Pebble", "twinkles", "There is exactly one of these. You're holding it."),
        ("First Stone", "#8C8478", "Rock", "dust", "The first stone ever thrown. Bad aim, great story."),
        ("Keystone of Worlds", "#9C9488", "Granite", "dust", "Pull it out and everything falls down. Please don't."),
        ("Lone Peak Granite", "#A8A8B4", "Granite", "flakes", "The only mountain on a very flat planet."),
        ("Original Marble", "#F0EAE0", "Marble", "dust", "All other marble is a copy of this. Signed, too."),
        ("Sole Obsidian", "#1C1A24", "Basalt", "twinkles", "The one obsidian the volcano was proud of."),
        ("Lonely Geode", "#7A6898", "Rock", "twinkles", "Hollow inside, and wishes it had friends."),
        ("Outerstone", "#7C7A90", "Slate", "stars", "Picked up just outside everything."),
        ("Endsfar Rock", "#5A5870", "Rock", "dust", "Found on the far side of the last page."),
        ("Farside Marble", "#DCD4F0", "Marble", "stars", "Polished on the far side of the universe. Still shiny."),
        ("Mapedge Stone", "#C8B488", "Sandstone", "dust", "Here be dragons. Also, this rock."),
        ("Beyond Basalt", "#262438", "Basalt", "stars", "Cooled from lava that never had a volcano."),
        ("Unreachable Summit", "#B8C0D0", "Granite", "flakes", "Nobody has climbed it. It climbed itself."),
        ("Underworld Floor", "#444050", "Rock", "dust", "What the bottom of the world stands on."),
        ("The Last Quarry", "#8E8678", "Limestone", "dust", "Every stone there is came from here. This was the last."),
    ],
    "wood": [
        ("Throne Oak", "#7A5232", "Wood", "leaves", "Carved into the comfiest throne in all the kingdoms."),
        ("Sceptre Ash", "#C8A87A", "Wood", "motes", "Taps the floor and everyone stops talking."),
        ("Royal Mahogany", "#6A2E22", "WoodPlanks", "motes", "Only polished by footmen in white gloves."),
        ("Crowned Cedar", "#A06A40", "Wood", "leaves", "Grows its own little crown of golden needles."),
        ("Palace Walnut", "#5A3E2C", "WoodPlanks", "motes", "Panels every hallway in the grandest palace."),
        ("Empress Cherry", "#A8443A", "Wood", "petals", "Blossoms only when royalty walks by."),
        ("Standard Pine", "#C09A68", "Wood", "breeze", "Flew the flag of a kingdom that never surrendered."),
        ("Mumblewood", "#8A7A6A", "Wood", "leaves", "Mutters to itself. Nobody can make out a word."),
        ("Secret Grove Elm", "#6A6A48", "Wood", "leaves", "From a grove that only shows up if you aren't looking."),
        ("Unnamed Willow", "#A0A878", "Wood", "leaves", "Too pretty to name. People tried."),
        ("Riddle Bark", "#8A6E52", "Wood", "leaves", "Its rings spell out a riddle. Count carefully."),
        ("Murmur Birch", "#E0D8C8", "Wood", "breeze", "Its leaves whisper things about you. Kind things, mostly."),
        ("Dreamt Oak", "#9A8AB0", "Wood", "motes", "Someone dreamt of a tree and woke up holding this."),
        ("Silent Sequoia", "#8A4A34", "Wood", "leaves", "Taller than sound can climb."),
        ("Horizon Teak", "#B07A48", "Wood", "leaves", "Grown on the line where the sky meets the land."),
        ("Everlong Bamboo", "#A8B860", "Wood", "leaves", "Keeps growing while you watch. And while you don't."),
        ("Wide Canopy Fig", "#6A7A40", "Wood", "leaves", "Its shade covers three countries."),
        ("Wanderroot", "#7A5A3E", "Wood", "leaves", "Its roots go everywhere. Literally everywhere."),
        ("Farshore Plank", "#B8AC98", "WoodPlanks", "drips", "Washed up from a sea with no other side."),
        ("Thousand Mile Pine", "#4A6040", "Wood", "leaves", "A single pine forest that never ends."),
        ("Allseason Maple", "#C06030", "Wood", "leaves", "Spring, summer, autumn and winter, all on one branch."),
        ("Fireproof Kindling", "#C88A4A", "Wood", "embers", "Built for burning. Refuses to."),
        ("Sinkwood", "#4A3A2A", "Wood", "bubbles", "The only wood that sinks. It likes it down there."),
        ("Skyroot", "#8A9AB0", "Wood", "breeze", "Roots in the clouds, leaves in the ground."),
        ("Backwards Birch", "#2E2A26", "Wood", "leaves", "Black bark, white rings. Grows down."),
        ("Ironleaf Willow", "#6A7478", "Wood", "leaves", "Its leaves clang in the wind."),
        ("Rockbark Oak", "#8A8478", "Wood", "dust", "So hard it's basically a rock that grew."),
        ("Evergreen Autumn", "#D08A38", "Wood", "leaves", "Always orange, never drops a leaf."),
        ("Storybook Oak", "#8A6440", "Wood", "leaves", "Every story starts under this tree."),
        ("Blank Page Birch", "#F0ECE4", "Wood", "leaves", "Peel the bark and write your own ending."),
        ("Fatewood", "#6A4A3A", "Wood", "embers", "Burns along whichever path you choose."),
        ("Quillwood", "#C8B490", "Wood", "motes", "Every pen that ever wrote a legend came from here."),
        ("Prophecy Pine", "#3E5048", "Wood", "leaves", "Its pine cones fall exactly where they said they would."),
        ("Bookshelf Walnut", "#6A4630", "WoodPlanks", "dust", "Holds every book nobody has written yet."),
        ("Plot Twist Timber", "#9A5A6A", "WoodPlanks", "leaves", "Looks like oak. It wasn't oak all along."),
        ("Lonely Baobab", "#A08870", "Wood", "leaves", "The only tree on its own planet. It waters itself."),
        ("First Sapling", "#9AC070", "Wood", "leaves", "The very first tree. It's still a bit small."),
        ("Mother Oak", "#7A5A3A", "Wood", "leaves", "Every acorn calls it mum."),
        ("Unrepeated Elm", "#8A7A5A", "Wood", "leaves", "No two trees are alike. This one is like nothing at all."),
        ("Heartwood Prime", "#8A3A2A", "Wood", "embers", "The heart at the centre of all heartwood."),
        ("Solo Redwood", "#9A4A30", "Wood", "leaves", "Taller than its whole forest, which is just it."),
        ("Original Timber", "#B08A60", "WoodPlanks", "dust", "The plank all other planks were measured against."),
        ("Outwood", "#5A5A7A", "Wood", "stars", "Grows outside the universe, where it's quieter."),
        ("Farside Willow", "#8A9AC0", "Wood", "stars", "Weeps stardust on the far side of the sky."),
        ("Starroot Oak", "#3A3A5A", "Wood", "stars", "Its roots reach past the stars to see what's there."),
        ("Afterforest Pine", "#2E4A4A", "Wood", "stars", "The forest that grows after every forest is gone."),
        ("Edgewood", "#6A5A80", "Wood", "stars", "The last tree before the edge of everything."),
        ("Abyss Sequoia", "#2A2438", "Wood", "stars", "Its top is in tomorrow, its roots in the void."),
        ("Elsewhere Elm", "#8A7AA8", "Wood", "stars", "It's always somewhere else. Lucky you caught it."),
        ("The Next Tree", "#A8C890", "Wood", "leaves", "Seed of the forest in the next universe over."),
    ],
    "metal": [
        ("Crown Gold", "#E8B830", "Metal", "twinkles", "Melted down from every crown that ever slipped off."),
        ("Sceptre Silver", "#C8CCD8", "Metal", "twinkles", "Points at things importantly."),
        ("Throne Bronze", "#A8743A", "Metal", "sparks", "Cast for a throne so heavy no one could steal it."),
        ("Kingsplatinum", "#DCDCE6", "Metal", "twinkles", "Too valuable for coins. Kings use it as coasters."),
        ("Emperor Steel", "#6A6E80", "Metal", "sparks", "Armour for an emperor who never once lost a fight."),
        ("Regalia Brass", "#C8A04A", "Metal", "sparks", "Every royal trinket is polished brass. This is the polish."),
        ("Treasury Gilt", "#D8A840", "Foil", "twinkles", "Lines the vault of the richest kingdom there is."),
        ("Hushed Pewter", "#8A8E94", "Metal", "sparks", "Clinks so quietly you only think you heard it."),
        ("Unspeakable Iron", "#3E3A44", "Metal", "sparks", "Too heavy to describe. Words bend around it."),
        ("Secret Alloy", "#7A8A88", "Metal", "sparks", "The recipe is a secret. So is the alloy, really."),
        ("Murmur Tin", "#B8BCC0", "Metal", "sparks", "Hum along. It knows all the words."),
        ("Dreamforged Steel", "#8890B8", "Metal", "sparks", "Hammered out in a dream. Woke up sharp."),
        ("Riddle Bronze", "#9A6A40", "Metal", "sparks", "Has two faces. Both are smiling. Suspicious."),
        ("Unseen Gold", "#C8A860", "Metal", "twinkles", "Nobody has seen it. Those who did went quiet."),
        ("Horizon Copper", "#D88A58", "Metal", "sparks", "Glows orange like a sunrise that never ends."),
        ("Endless Wire", "#A8A098", "Metal", "sparks", "Pull one end. Keep pulling. Keep pulling."),
        ("Farreach Iron", "#5A5E68", "Metal", "sparks", "Forged at one end of the sky, cooled at the other."),
        ("Seabed Nickel", "#707A78", "Metal", "bubbles", "Covers the whole bottom of the endless sea."),
        ("Wideworld Steel", "#8A929C", "Metal", "sparks", "Rails across every continent were cast from it."),
        ("Skyspan Alloy", "#C8D4E0", "Metal", "breeze", "The bridge from one horizon to the other."),
        ("Allmetal", "#9A9AA4", "Metal", "sparks", "A pinch of every metal there is. Even the rude ones."),
        ("Feather Lead", "#6A6A72", "Metal", "motes", "Lead so light it floats off if you sneeze."),
        ("Cold Forge Iron", "#7A8CA0", "Metal", "flakes", "Forged in ice. The anvil caught a cold."),
        ("Pillow Steel", "#B8B8C8", "Metal", "motes", "Hard as steel, soft as a pillow. Comfy armour."),
        ("Rustless Rust", "#B05A30", "CorrodedMetal", "sparks", "Completely rusted. Never gets any worse."),
        ("Still Quicksilver", "#C8CCD4", "Foil", "drips", "Quicksilver that decided to take a break."),
        ("Shy Magnet", "#8A4A4A", "Metal", "sparks", "Pushes away whatever it likes most."),
        ("Clockless Brass", "#C09A50", "Metal", "sparks", "A watch that tells every time except the time."),
        ("Inkwell Iron", "#2E3040", "Metal", "drips", "Holds the ink for every story not yet told."),
        ("Nibgold", "#E0B050", "Metal", "twinkles", "Every great story was scratched with a nib of this."),
        ("Fatebell Metal", "#A8804A", "Metal", "sparks", "Rings once for every choice you make."),
        ("Destiny Steel", "#7088A8", "Metal", "sparks", "Cuts along a line someone drew long ago."),
        ("Futuresilver", "#D0D8E8", "Metal", "twinkles", "Silver from next year. Already tarnish-proof."),
        ("Typeset Lead", "#545460", "Metal", "dust", "Every letter in every book not yet printed."),
        ("Bookclasp Brass", "#B88A40", "Metal", "sparks", "Locks a book nobody is allowed to read yet."),
        ("Lone Ingot", "#C8B070", "Metal", "twinkles", "The only ingot. Every mint wants it."),
        ("Prime Iron", "#4A4A54", "Metal", "sparks", "Iron number one. The others are fan copies."),
        ("Unmixed Metal", "#B0B4BC", "Metal", "sparks", "Nothing mixed in. Nothing at all. Not even dust."),
        ("Firstcoin Copper", "#C07040", "Metal", "twinkles", "The first coin ever minted. Still buys a lot."),
        ("Masterkey Steel", "#8A8E98", "Metal", "sparks", "Opens every lock. Will not be lent out."),
        ("Mainspring Silver", "#D8DCE4", "Metal", "sparks", "The one spring that winds up the world."),
        ("Sole Anvil Iron", "#3A3C44", "Metal", "sparks", "The only anvil hard enough to forge this game."),
        ("Outer Gold", "#E8C860", "Metal", "stars", "Panned from rivers past the edge of the map."),
        ("Farside Steel", "#8A90B0", "Metal", "stars", "Cooled on the far side of nowhere."),
        ("Starless Iron", "#24242C", "Metal", "stars", "From where the stars ran out."),
        ("Beyond Brass", "#D0A860", "Metal", "stars", "Shines with light from somewhere else."),
        ("Afterend Alloy", "#A0A0C8", "Metal", "stars", "Forged after the end, just in case."),
        ("Edgeforged Iron", "#5A5A78", "Metal", "stars", "Hammered on the very edge of everything."),
        ("Elsewhere Silver", "#C8D0F0", "Foil", "stars", "Shows reflections from a different room."),
        ("The Last Nail", "#8A8A94", "Metal", "sparks", "Holds the whole universe together. Please aim carefully."),
    ],
    "gem": [
        ("Coronation Ruby", "#C81E3A", "Glass", "twinkles", "The big red one in the middle of the crown."),
        ("Sceptre Sapphire", "#2850B8", "Glass", "twinkles", "Tops a sceptre. Ends a lot of arguments."),
        ("Throne Emerald", "#1E9A5A", "Glass", "twinkles", "Every throne needs one. Most have a fake."),
        ("Royal Amethyst", "#7A3AB0", "Glass", "twinkles", "Purple was the king's colour. This is why."),
        ("Empress Topaz", "#E8A030", "Glass", "twinkles", "Worn only on the day the empress smiles."),
        ("Imperial Diamond", "#E8F0F8", "Glass", "twinkles", "Cut a thousand times and still not done."),
        ("Signet Garnet", "#8A1E2A", "Glass", "twinkles", "Seals every royal letter with a little red bow."),
        ("Unseen Spinel", "#D84A7A", "Glass", "twinkles", "A colour your eyes are only just learning."),
        ("Whisper Opal", "#D8D0E8", "Glass", "twinkles", "Tells you secrets in shimmers."),
        ("Nameless Beryl", "#9AD8C8", "Glass", "twinkles", "Every gem expert has a different name for it."),
        ("Hidden Jasper", "#A84A3A", "Marble", "twinkles", "Was hiding in a pebble. Very good at it."),
        ("Dream Iolite", "#6A68C8", "Glass", "twinkles", "Changes colour when you think about it."),
        ("Riddle Prism", "#C8E0F0", "Glass", "twinkles", "Splits light into colours and won't say which."),
        ("Secret Citrine", "#E8C040", "Glass", "twinkles", "Kept in a locket nobody ever opened."),
        ("Horizon Aquamarine", "#78C8D8", "Glass", "twinkles", "Where the sea and the sky are the same blue."),
        ("Countless Facet", "#D8E8F0", "Glass", "twinkles", "Count its faces. Then count them again."),
        ("Wide Sea Sapphire", "#1A6098", "Glass", "bubbles", "A whole ocean, polished to a point."),
        ("Farlight Topaz", "#F0C870", "Glass", "twinkles", "Catches light from very, very far away."),
        ("Skyspan Opal", "#B8D8F0", "Glass", "twinkles", "A rainbow that goes all the way around."),
        ("Allcolour Tourmaline", "#A0C870", "Glass", "twinkles", "Every colour, in order, nicely."),
        ("Wanderer Garnet", "#9A2A3A", "Glass", "twinkles", "Has been in every pocket in the world."),
        ("Darklight Diamond", "#3A3A48", "Glass", "twinkles", "Shines black. Very fashionable."),
        ("Soft Sapphire", "#7090D0", "Glass", "twinkles", "Squishy. Still somehow scratches glass."),
        ("Melting Emerald", "#3AB070", "Glass", "drips", "Drips forever, never gets smaller."),
        ("Bottomless Ruby", "#A01020", "Glass", "twinkles", "Look inside. Keep looking. Still going."),
        ("Inside Out Geode", "#8A6AB0", "Glass", "twinkles", "Crystals on the outside, rock in the middle."),
        ("Clear Jet", "#D8DCE0", "Glass", "twinkles", "Jet black, completely see-through."),
        ("Silent Chime Crystal", "#B8D0E8", "Glass", "twinkles", "Rings when nobody touches it."),
        ("Inkdrop Onyx", "#1C1C28", "Glass", "drips", "A drop of ink that set before it found a page."),
        ("Seer's Sphere", "#8AA0D8", "Glass", "twinkles", "Shows your future. It's mostly hammering."),
        ("Fate Opal", "#E0B8D0", "Glass", "twinkles", "Every flash is a choice you haven't made."),
        ("Taleteller Jade", "#4A9A70", "Glass", "twinkles", "Clears its throat before every sparkle."),
        ("Unwritten Emerald", "#2AA070", "Glass", "twinkles", "Saves its shine for a story yet to come."),
        ("Prophecy Amethyst", "#8A4AC8", "Glass", "twinkles", "Saw you coming. Literally."),
        ("Blank Diamond", "#F4F4F8", "Glass", "twinkles", "Perfectly clear. Waiting for something to reflect."),
        ("Lone Star Sapphire", "#3050A0", "Glass", "twinkles", "The only star sapphire with a real star in it."),
        ("Firstgem", "#E85A8A", "Glass", "twinkles", "The first sparkle in the world. Still showing off."),
        ("Heart of Hearts", "#D02A4A", "Glass", "twinkles", "Every heart-shaped gem is a copy of this."),
        ("Only Opal", "#C8E0E0", "Glass", "twinkles", "There's one opal. The rest are rumours."),
        ("Single Facet", "#A8C8E8", "Glass", "twinkles", "One perfect face. No need for more."),
        ("Mother Crystal", "#C0A8E0", "Glass", "twinkles", "Every crystal grew from a chip of this."),
        ("Peerless Diamond", "#E0F0FF", "Glass", "twinkles", "No peers. No equals. No chill."),
        ("Outerlight Diamond", "#F0F0FF", "Glass", "stars", "Lit by a sun outside the sky."),
        ("Farside Emerald", "#2A8A7A", "Glass", "stars", "Green as a planet nobody has visited yet."),
        ("Starless Sapphire", "#142048", "Glass", "stars", "From the dark between the last stars."),
        ("Beyond Ruby", "#E02040", "Glass", "stars", "Red past red. Your eyes will catch up."),
        ("Edge Prism", "#D8C8F8", "Glass", "stars", "Bends light round the edge of the universe."),
        ("Elsewhere Topaz", "#F8D890", "Glass", "stars", "Golden light from a different afternoon."),
        ("Nowhere Garnet", "#6A1A3A", "Glass", "stars", "Mined from nowhere. Nowhere wants it back."),
        ("Final Facet", "#F8F0FF", "Glass", "stars", "The last cut on the last gem. Perfect."),
    ],
    "organic": [
        ("Ermine Mantle", "#F0ECE8", "Fabric", "motes", "The fluffy white trim on every royal cape."),
        ("Royal Jelly", "#F0E0A0", "SmoothPlastic", "drips", "Turns ordinary bees into queens. Use sparingly."),
        ("Throne Velvet", "#8A1A3A", "Fabric", "motes", "So soft the throne apologised for being hard."),
        ("Crown Pearl", "#F0E8E0", "SmoothPlastic", "twinkles", "Pulled from an oyster with very good manners."),
        ("Peacock Regalia", "#2A7A8A", "Fabric", "motes", "A cape of a thousand eyes, all of them proud."),
        ("Lion Mane Silk", "#D8A050", "Fabric", "motes", "Grown by the king of beasts on his best day."),
        ("Swan Queen Down", "#F8F8F4", "Fabric", "motes", "Plucked gently from a very graceful bird."),
        ("Hush Owl Plume", "#8A7A68", "Fabric", "motes", "Flies without a sound. Hammers with one."),
        ("Hiddenwing", "#9A9080", "Fabric", "motes", "Patterned like whatever it lands on."),
        ("Secret Shell", "#E8C8B8", "Pebble", "bubbles", "Put it to your ear. It whispers a password."),
        ("Dream Silk", "#D8C8F0", "Fabric", "motes", "Spun by caterpillars while they sleep."),
        ("Nameless Coral", "#E8907A", "Pebble", "bubbles", "Grew on a reef nobody has charted."),
        ("Sphinx Pelt", "#C8A070", "Leather", "dust", "Answer correctly or it keeps talking."),
        ("Mimic Hide", "#8A8870", "Leather", "dust", "Looks like a treasure chest. Bites like one too."),
        ("Endless Eel Skin", "#3A5A5A", "Leather", "bubbles", "From an eel so long it's still swimming past."),
        ("Migration Feather", "#A87A50", "Fabric", "breeze", "Flew round the whole world and came back to tell you."),
        ("Wide Sea Pearl", "#E0E8E8", "SmoothPlastic", "bubbles", "Big as a melon, round as the horizon."),
        ("Thousand Mile Silk", "#F0E0C8", "Fabric", "motes", "Spun by a spider that never ran out."),
        ("Horizon Shell", "#7A6A40", "Pebble", "bubbles", "Carried a sea on its back for a thousand years."),
        ("Albatross Plume", "#F0F0E8", "Fabric", "breeze", "Hasn't landed in years. Not going to start now."),
        ("Worldmoss", "#6A8A40", "LeafyGrass", "spores", "Covers every rock on every world, very slowly."),
        ("Dry Jellyfish", "#C8E0F0", "SmoothPlastic", "bubbles", "A jellyfish that hates water. Very crunchy."),
        ("Flightless Wing", "#B8A890", "Fabric", "motes", "Big, beautiful, and completely decorative."),
        ("Steel Rose Petal", "#C05A6A", "Leather", "petals", "Soft as a rose, tough as a shield."),
        ("Frozen Firefly", "#F0E890", "SmoothPlastic", "motes", "Glows cold. Flies hot."),
        ("Bone Feather", "#E8E0D0", "Fabric", "motes", "Light as air, hard as a skeleton."),
        ("Pitless Peach Stone", "#E89A70", "Pebble", "dust", "The stone of a peach that never had a stone."),
        ("Flying Fish Fin", "#7AA0B0", "Leather", "bubbles", "Swims through air, flies through water."),
        ("Storyegg", "#E8D8C0", "SmoothPlastic", "motes", "Whatever hatches will be a legend. Wait and see."),
        ("Bookworm Silk", "#D8C8A8", "Fabric", "motes", "Spun by worms who ate only great books."),
        ("Vellum Hide", "#E8DCC0", "Leather", "dust", "Fresh vellum for a story nobody has started."),
        ("Destiny Cocoon", "#C0B0D8", "Fabric", "motes", "What comes out depends on what you do next."),
        ("Prophet Raven Feather", "#1E1E2A", "Fabric", "motes", "The raven knew. The raven always knew."),
        ("Futureseed", "#8AA050", "LeafyGrass", "spores", "Plant it today, it flowered yesterday."),
        ("Fable Fur", "#D87A40", "Fabric", "motes", "From the clever fox in every fable."),
        ("Last Dodo Feather", "#8A8070", "Fabric", "motes", "The very last one. It would like it back."),
        ("Firstbloom Petal", "#F0A0C0", "Fabric", "petals", "From the first flower that ever opened."),
        ("Narwhal Prime Tusk", "#F0ECE0", "SmoothPlastic", "bubbles", "The tusk every narwhal dreams of having."),
        ("Firstpearl", "#F0E8F0", "SmoothPlastic", "twinkles", "The pearl every oyster is trying to copy."),
        ("Lastflame Plume", "#E86030", "Fabric", "embers", "From a bird that only ever burns once."),
        ("One Heart Coral", "#D84060", "Pebble", "bubbles", "The reef has one heart. This is it."),
        ("Firstbeetle Shell", "#2A6A4A", "Pebble", "motes", "Every beetle wears a copy of this."),
        ("Voidwhale Bone", "#D8D4E0", "Pebble", "stars", "From a whale that swam past the last star."),
        ("Outer Moth Wing", "#6A6A9A", "Fabric", "stars", "Drawn to a light beyond the universe."),
        ("Farside Fern", "#4A6A7A", "LeafyGrass", "spores", "Uncurls in a sky with no sun at all."),
        ("Driftspore", "#8A9A70", "LeafyGrass", "spores", "Floated here from the next universe."),
        ("Afterbloom Lily", "#F0F0FF", "Fabric", "petals", "Blooms only after everything else has finished."),
        ("Edgeworm Silk", "#C8C0E0", "Fabric", "stars", "Spun by a worm that tunnels through the edge of space."),
        ("Beyond Bloom", "#B080D0", "Fabric", "petals", "A flower so far out it hasn't been named."),
        ("Next Seed", "#9AC080", "LeafyGrass", "spores", "Plant it to grow the next universe. Water weekly."),
    ],
    "elemental": [
        ("Crownfire", "#F09020", "CrackedLava", "flames", "Burns in a perfect circle, like a little crown."),
        ("Royal Thunder", "#E0D060", "Glass", "sparks", "Only rumbles when the king clears his throat."),
        ("Throne Ice", "#C8E8F8", "Ice", "flakes", "A throne carved from a glacier. Chilly, but grand."),
        ("Emperor Storm", "#4A5A78", "Glass", "breeze", "A storm so grand it brings its own trumpets."),
        ("Sovereign Sea", "#1A5A88", "Glass", "bubbles", "The tide bows when it comes in."),
        ("Regal Ember", "#E05A28", "CrackedLava", "embers", "Smoulders with dignity. Never sparks rudely."),
        ("Fountainglass", "#8AC8E8", "Glass", "drips", "Water from the palace fountain, set in place."),
        ("Whisperwind", "#D0E0E0", "Glass", "breeze", "A breeze that carries secrets between towers."),
        ("Silent Thunder", "#6A6A90", "Glass", "sparks", "Lightning with the sound turned off."),
        ("Unnamed Flame", "#F07840", "CrackedLava", "flames", "A fire colour nobody has a word for."),
        ("Dream Rain", "#A0B0E0", "Glass", "drips", "Falls only in dreams. Leaves real puddles."),
        ("Hidden Spring", "#70C0C0", "Glass", "bubbles", "Bubbles up only for people who need it."),
        ("Riddle Fog", "#B0B0C0", "Glass", "mist", "Ask it a question. It goes all vague."),
        ("Hushfall Snow", "#F0F0F8", "Snow", "flakes", "Falls so quietly the world forgets to listen."),
        ("Horizon Fire", "#F88040", "CrackedLava", "flames", "The sunset, caught before it could leave."),
        ("Endless Rain", "#6A8AB0", "Glass", "drips", "Has been raining since the first cloud. Still going."),
        ("Tradewind Glass", "#A8D0D8", "Glass", "breeze", "Pushes ships across every ocean at once."),
        ("Ocean of Oceans", "#145070", "Glass", "bubbles", "Every sea there is, poured into one."),
        ("Worldwide Snow", "#E8F0F8", "Snow", "flakes", "Snowing everywhere, all at once. Bring mittens."),
        ("Wildfire Glass", "#E04A20", "Glass", "embers", "Spread across a continent, then cooled into one pane."),
        ("Overhead River", "#78A8E0", "Glass", "bubbles", "A river that flows across the whole sky."),
        ("Cold Fire", "#80C8F0", "Glass", "flames", "Burns blue and freezing. Toast comes out frozen."),
        ("Dry Water", "#A8C8E0", "Glass", "drips", "Wet to look at, dry to touch. Very confusing for ducks."),
        ("Burning Ice", "#F0B8A0", "Ice", "flames", "Ice on fire. It's coping."),
        ("Still Wind", "#C8D8D0", "Glass", "breeze", "A gust of wind standing perfectly still."),
        ("Upward Rain", "#90B8E0", "Glass", "drips", "Falls up. Umbrellas go on your shoes."),
        ("Dark Lightning", "#3A2A5A", "Glass", "sparks", "Strikes in black. Sounds like a whisper."),
        ("Heavy Smoke", "#6A6670", "Rock", "smoke", "Smoke so heavy you could build a wall with it."),
        ("Tomorrow Storm", "#5A6A90", "Glass", "breeze", "Forecast for tomorrow. It arrived early."),
        ("Inkrain", "#2A2A40", "Glass", "drips", "Rain that writes on whatever it lands on."),
        ("Fateflame", "#E87030", "CrackedLava", "flames", "Flickers toward whatever happens next."),
        ("Prophecy Wind", "#B0C0D8", "Glass", "breeze", "Blows the pages of books that aren't written yet."),
        ("Unwritten Tide", "#3A7AA0", "Glass", "bubbles", "Leaves a blank beach every time it goes out."),
        ("Omenfrost", "#C0D8F0", "Ice", "flakes", "Patterns on the window that tell your fortune."),
        ("Story Ember", "#D86030", "CrackedLava", "embers", "The campfire every story is told around."),
        ("Firstfire", "#F06A20", "CrackedLava", "flames", "The first fire ever lit. Still on its first log."),
        ("Lone Snowflake", "#F8FCFF", "Ice", "flakes", "No two are alike. This one has no other."),
        ("Single Raindrop", "#90C0F0", "Glass", "drips", "One drop that made the first sea."),
        ("Mother Storm", "#4A4A6A", "Glass", "sparks", "Every thunderstorm is one of her children."),
        ("Heart Spring", "#50B0C0", "Glass", "bubbles", "Every river in the world starts as a trickle from here."),
        ("Firstmagma", "#C83A1A", "CrackedLava", "embers", "The first lava. It invented hot."),
        ("One Wind", "#E0ECF0", "Glass", "breeze", "All the winds were once this one breeze."),
        ("Outer Flame", "#A0A0FF", "Glass", "flames", "Burns outside space, where there's nothing to burn."),
        ("Farside Frost", "#B8C8F8", "Ice", "flakes", "Frost from the cold behind the stars."),
        ("Beyond Storm", "#2E3060", "Glass", "sparks", "A storm so far away its thunder hasn't arrived."),
        ("Edge Tide", "#2A5A8A", "Glass", "bubbles", "The wave that laps at the edge of everything."),
        ("Afterburn Ember", "#D04A60", "CrackedLava", "embers", "Still glowing long after the end."),
        ("Elsewhere Wind", "#D0D8F8", "Glass", "breeze", "Blows in from a place with no map."),
        ("Starless Rain", "#303050", "Glass", "drips", "Falls where no star has ever shone."),
        ("Final Wind", "#F0F4FF", "Glass", "breeze", "The last breeze of the last day. Make a wish."),
    ],
    "cosmic": [
        ("Star Throne", "#2A2050", "Slate", "stars", "Where the king of the stars sits. Mind the spikes."),
        ("Galaxy Crown", "#8A6AD8", "Glass", "stars", "A whole galaxy, bent into a ring."),
        ("Sovereign Sun", "#F8C040", "Glass", "twinkles", "The sun every other sun bows to."),
        ("Emperor Nebula", "#6A2A8A", "Glass", "wisps", "Wears a cloak made of baby stars."),
        ("Royal Comet", "#A8D8F8", "Glass", "stars", "Visits once a millennium, always fashionably late."),
        ("Crown Constellation", "#1E2A5A", "Slate", "stars", "Seven stars that form a perfect crown."),
        ("Moon Throne", "#C8C8D0", "Basalt", "stars", "The moon's own favourite chair."),
        ("Unseen Star", "#3A3A50", "Glass", "twinkles", "Shines a colour no telescope can see."),
        ("Whisper Nebula", "#A890C8", "Glass", "wisps", "A nebula murmuring old star stories."),
        ("Nameless Moon", "#A8A8B0", "Basalt", "stars", "Every planet thinks it's someone else's."),
        ("Dark Matter Slab", "#201C2A", "Basalt", "wisps", "Makes up most of the universe. Very shy about it."),
        ("Dream Galaxy", "#9A6AC8", "Glass", "stars", "A galaxy you see only with your eyes shut."),
        ("Secret Planet", "#6A8A70", "Rock", "stars", "Hides behind the sun. Waves sometimes."),
        ("Hush Comet", "#C0D0E0", "Glass", "stars", "Glides past without a sound. Stealthy rock."),
        ("Horizon Galaxy", "#6A5AA8", "Glass", "stars", "A galaxy seen side on, stretching the whole sky."),
        ("Endless Orbit", "#8A90A8", "Basalt", "stars", "Going round and round since the start."),
        ("Wide Nebula", "#C080B0", "Glass", "wisps", "Big enough to hold a thousand solar systems."),
        ("Lightyear Stone", "#4A4A68", "Basalt", "stars", "Took a whole year of light to get here."),
        ("Supercluster Shard", "#5A4A8A", "Glass", "stars", "A piece of the biggest thing there is."),
        ("Spiralarm Stone", "#7A6AA0", "Slate", "stars", "Cut from the arm of a spinning galaxy."),
        ("Cosmic Horizon", "#2A2A48", "Glass", "stars", "The farthest anything can be seen. Squint."),
        ("White Hole", "#F8F8FF", "Glass", "twinkles", "Everything comes out, nothing goes in. Very generous."),
        ("Frozen Star", "#A8D8F0", "Ice", "stars", "A star that went cold and kept shining anyway."),
        ("Bright Darkness", "#181828", "Glass", "twinkles", "So dark it glows. Physics is sulking."),
        ("Backward Comet", "#E0B890", "Glass", "stars", "Its tail points the way it's going."),
        ("Square Planet", "#8A9A6A", "Rock", "stars", "Perfectly cubed. The other planets stare."),
        ("Heavy Light", "#F8E8B0", "Glass", "twinkles", "Light so heavy it falls to the floor."),
        ("Full Vacuum", "#303040", "Glass", "wisps", "Completely empty, and somehow packed."),
        ("Unnamed Constellation", "#283058", "Slate", "stars", "Stars waiting for someone to draw the lines."),
        ("Star Map Shard", "#1E2850", "Slate", "stars", "Charts stars nobody has seen yet."),
        ("Destiny Star", "#F8D870", "Glass", "twinkles", "Wish on it and it writes your future down."),
        ("Future Galaxy", "#8A7AE0", "Glass", "stars", "Hasn't formed yet. It's practising."),
        ("Prophecy Moon", "#D0C8E0", "Basalt", "stars", "Full every night it means something."),
        ("Uncharted Planet", "#5A7A8A", "Rock", "stars", "No map, no name, no idea it's being looked at."),
        ("Story Star", "#F0E0A0", "Glass", "twinkles", "Every bedtime story was first told under this."),
        ("Lonely Star", "#F8F0C0", "Glass", "twinkles", "The only star in its sky. Talks to itself."),
        ("First Galaxy", "#7A5AC0", "Glass", "stars", "The first galaxy ever. Still a bit wobbly."),
        ("Prime Planet", "#4A8AA8", "Rock", "stars", "The planet every planet copies."),
        ("Only Moon", "#D8D8E0", "Basalt", "stars", "There's one moon. The others are reflections."),
        ("Heart Star", "#F05A7A", "Glass", "twinkles", "Beats once every billion years."),
        ("Seed Star", "#F8E890", "Glass", "twinkles", "Plant it in the dark and a sky grows."),
        ("One Sky Stone", "#3A4A7A", "Slate", "stars", "The whole night sky, folded into one stone."),
        ("Outer Universe", "#4A3A6A", "Glass", "stars", "The universe next door. Knock first."),
        ("Farside Galaxy", "#6A4AA0", "Glass", "stars", "Seen only from the back of the sky."),
        ("Beyond Star", "#F8F8E0", "Glass", "twinkles", "Shines from past the last star there is."),
        ("Edge of Everything", "#1A1828", "Basalt", "stars", "Step carefully. That's the edge."),
        ("Afterverse Shard", "#8A70C0", "Glass", "stars", "From the universe that comes after this one."),
        ("Elsewhere Moon", "#B8B8D8", "Basalt", "stars", "Orbits a planet that is somewhere else."),
        ("Outside Sky", "#6A8AD8", "Glass", "stars", "The sky as seen from outside the sky."),
        ("Last Star Standing", "#FFFFF0", "Glass", "twinkles", "Turns off last. Please leave it on."),
    ],
}

FX_KINDS = {"flames", "embers", "smoke", "mist", "breeze", "motes", "spores", "petals", "leaves", "flakes",
            "bubbles", "sparks", "twinkles", "stars", "wisps", "dust", "drips"}
CRYSTAL = {"Glass", "Ice", "Glacier", "ForceField", "Neon"}
METAL = {"Metal", "Foil", "DiamondPlate", "CorrodedMetal"}
SOFT = {"Wood", "WoodPlanks", "Fabric", "Leather", "LeafyGrass", "SmoothPlastic"}


def impact(rmat: str) -> str:
    """The hit's kind from its Roblox material, as the 200 before were set."""
    if rmat in CRYSTAL:
        return "crystal"
    if rmat in METAL:
        return "metal"
    if rmat in SOFT:
        return "wood"
    return "stone"


def ident(name: str) -> str:
    return re.sub(r"[^a-z]", "", name.lower())


def round4(x: float) -> int:
    p = 10 ** (int(math.floor(math.log10(x))) - 3)
    return int(round(x / p) * p)


def chances() -> list[int]:
    out = [round4(FROM * (TO / FROM) ** (i / N)) for i in range(1, N + 1)]
    out[-1] = TO
    return out


def nudge(col: str, taken: set[str]) -> str:
    """The colour, or the nearest free one a step or two off it (every
    material its own colour: BlockLooks.spec)."""
    if col.upper() not in taken:
        return col
    r, g, b = (int(col[i:i + 2], 16) for i in (1, 3, 5))
    for step in range(1, 9):
        for dr, dg, db in ((step, step, step), (-step, -step, -step), (step, 0, 0), (0, step, 0), (0, 0, step),
                           (-step, 0, 0), (0, -step, 0), (0, 0, -step)):
            c = "#%02X%02X%02X" % (min(255, max(0, r + dr)), min(255, max(0, g + dg)), min(255, max(0, b + db)))
            if c not in taken:
                return c
    raise AssertionError(col)


def rows(have: dict[str, dict]) -> list[dict]:
    """All 350, commonest first: families take turns, each family's own
    order kept; The Last Nail last."""
    taken = {v["color"].upper() for v in have.values()}
    spec_count = {f: {"power": 0, "control": 0, "luck": 0} for f in FAMILIES}
    order: list[tuple[float, dict]] = []
    for fi, fam in enumerate(FAMILIES):
        items = NEW[fam]
        for k, (name, col, rmat, fxk, desc) in enumerate(items):
            col = nudge(col, taken)
            taken.add(col.upper())
            counts = spec_count[fam]
            spec = min(CYCLE[fam], key=lambda s: (counts[s], CYCLE[fam].index(s)))
            counts[spec] += 1
            row = {"id": ident(name), "name": name, "family": fam, "color": col, "impact": impact(rmat),
                   "rmat": rmat, "accent": lighter(col), "specialty": spec, "fx": fxk, "desc": desc}
            order.append(((k + 0.5 + fi / len(FAMILIES)) / len(items), row))
    order.sort(key=lambda t: t[0])
    out = [r for _, r in order]
    last = next(r for r in out if r["id"] == RAREST)
    out.remove(last)
    out.append(last)
    return out


def looks(have: dict[str, dict], new: list[dict]) -> tuple[dict[str, str], list[str], dict[str, str]]:
    """(derived: id -> base, meshy ids in catalogue order, hammer bases)."""
    fit = json.loads(FIT.read_text())
    old_derived = json.loads(DERIVED.read_text())
    used = set(old_derived.values())
    pool = {k for k, v in fit.items()
            if v.get("mode") == "shape" and "inner" in v and not v.get("left_out") and not v.get("derived_from")
            and k in have and not have[k]["boss"] and k not in used}

    def de(a: str, b: str) -> float:
        return sum((x - y) ** 2 for x, y in zip(lab(a), lab(b))) ** 0.5

    pairs = sorted((de(r["color"], have[b]["color"]), r["id"], b)
                   for r in new for b in pool if have[b]["family"] == r["family"])
    derived: dict[str, tuple[str, float]] = {}
    taken: set[str] = set()
    for d, mid, b in pairs:
        if d > DERIVE_DE:
            break
        if mid in derived or b in taken:
            continue
        derived[mid] = (b, d)
        taken.add(b)
    meshy = [r["id"] for r in new if r["id"] not in derived]
    # fill the last tray with the derived ones furthest from their base
    spare = (-len(meshy)) % 16
    for mid, _ in sorted(derived.items(), key=lambda kv: -kv[1][1])[:spare]:
        del derived[mid]
    meshy = [r["id"] for r in new if r["id"] not in derived]
    assert len(meshy) % 16 == 0, len(meshy)
    by_id = {r["id"]: r for r in new}
    hammer = {}
    for mid in meshy:
        r = by_id[mid]
        hammer[mid] = min((k for k, v in have.items() if v["family"] == r["family"] and not v["boss"]
                           and k not in old_derived), key=lambda k: (de(r["color"], have[k]["color"]), k))
    return {k: v[0] for k, v in derived.items()}, meshy, hammer


def check(have: dict[str, dict], mats: set[str], new: list[dict]) -> None:
    hexre = re.compile(r"^#[0-9A-F]{6}$")
    seen_id = set(have)
    seen_name = {v["name"].lower() for v in have.values()}
    seen_col = {v["color"].upper() for v in have.values()}
    fams: dict[str, int] = {}
    for r in new:
        assert re.fullmatch(r"[a-z]+", r["id"]), r["id"]
        assert r["id"] not in seen_id, f"id taken: {r['id']}"
        assert r["name"].lower() not in seen_name, f"name taken: {r['name']}"
        assert r["color"].upper() not in seen_col, f"colour taken: {r['id']}"
        seen_id.add(r["id"])
        seen_name.add(r["name"].lower())
        seen_col.add(r["color"].upper())
        assert r["rmat"] in mats, f"{r['id']}: {r['rmat']}"
        assert hexre.match(r["color"]) and hexre.match(r["accent"]), r["id"]
        assert r["fx"] in FX_KINDS, r["id"]
        assert '"' not in r["desc"] and "\\" not in r["desc"] and len(r["desc"]) <= 80, r["id"]
        assert '"' not in r["name"], r["id"]
        fams[r["family"]] = fams.get(r["family"], 0) + 1
    assert len(new) == N and all(v == 50 for v in fams.values()) and len(fams) == 7, fams
    assert new[-1]["id"] == RAREST
    c = chances()
    assert c[-1] == TO and c[0] > FROM
    assert all(b > a for a, b in zip(c, c[1:])), "not increasing"
    steps = [b / a for a, b in zip([FROM] + c, c)]
    assert 1.006 < min(steps) and max(steps) < 1.014, (min(steps), max(steps))
    assert TITAN > TO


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


def limits(c: list[int]) -> list[int]:
    """Omnipotent's new limit, then each new rarity's but the last's."""
    out = [cut(FROM, c[0])]
    for k in range(len(RARITIES) - 1):
        out.append(cut(c[50 * (k + 1) - 1], c[50 * (k + 1)]))
    return out


def spec_text(r: dict, chance: int) -> str:
    return (f'\tm(\n\t\t"{r["id"]}",\n\t\t"{r["name"]}",\n\t\t{chance},\n\t\t"{r["family"]}",\n'
            f'\t\t"{r["color"]}",\n\t\t"{r["impact"]}",\n\t\t"{r["rmat"]}",\n\t\t"{r["desc"]}",\n'
            f'\t\t{{\n\t\t\taccent = "{r["accent"]}",\n\t\t\tspecialty = "{r["specialty"]}",\n\t\t}}\n\t),\n')


def fx_text(r: dict) -> str:
    return f'\t{r["id"]} = {{ L("{r["fx"]}", "{r["accent"]}", nil, 0.5) }},\n'


def main() -> None:
    have, mats, text = existing()
    if "thelastnail" in have:
        raise SystemExit("already added")
    new = rows(have)
    check(have, mats, new)
    c = chances()
    lim = limits(c)
    derived, meshy, hammer = looks(have, new)
    if "--check" in sys.argv:
        print(f"{len(new)} materials, 1 in {c[0]:,} to 1 in {c[-1]:,}: OK")
        print(f"looks: {len(derived)} derived (within {DERIVE_DE} Lab), {len(meshy)} Meshy "
              f"({len(meshy) // 16} trays)")
        print(f"  Omnipotent below {lim[0]:,}")
        for (rid, _), below in zip(RARITIES, lim[1:] + [None]):
            print(f"  {rid:10s} below {below if below else 'inf':>16}")
        for r, ch in zip(new, c):
            look = f"base {derived[r['id']]}" if r["id"] in derived else "MESHY"
            print(f"  {ch:>16,}  {r['id']:22s} {r['family']:9s} {r['color']} {look}")
        return
    # Config: the materials before Titan Obsidian, which moves past them
    anchor = f'\tm(\n\t\t"titanobsidian",\n\t\t"Titan Obsidian",\n\t\t{TITAN_OLD},\n'
    assert text.count(anchor) == 1
    block = "".join(spec_text(r, ch) for r, ch in zip(new, c))
    text = text.replace(anchor, block + anchor.replace(str(TITAN_OLD), str(TITAN)))
    old = '\t{ id = "Omnipotent", order = 18, color = "#FFFFFF", below = math.huge },\n'
    assert text.count(old) == 1
    lines = [old.replace("math.huge", str(lim[0]))]
    for k, ((rid, col), below) in enumerate(zip(RARITIES, lim[1:] + [None])):
        b = "math.huge" if below is None else str(below)
        lines.append(f'\t{{ id = "{rid}", order = {19 + k}, color = "{col}", below = {b} }},\n')
    text = text.replace(old, "".join(lines))
    CONFIG.write_text(text)
    fx = FX.read_text()
    tail = "\t-- end added\n"
    assert fx.count(tail) == 1
    FX.write_text(fx.replace(tail, "".join(fx_text(r) for r in new) + tail))
    merged = json.loads(DERIVED.read_text())
    merged.update(derived)
    DERIVED.write_text(json.dumps(merged, indent=1) + "\n")
    MESHY_NEW.write_text(json.dumps(meshy, indent=1) + "\n")
    HAMMER_BASE.write_text(json.dumps(hammer, indent=1, sort_keys=True) + "\n")
    print(f"{len(new)} materials, 1 in {c[0]:,} to 1 in {c[-1]:,}; Titan Obsidian 1 in {TITAN:,}; "
          f"{len(derived)} derived, {len(meshy)} Meshy")


if __name__ == "__main__":
    main()
