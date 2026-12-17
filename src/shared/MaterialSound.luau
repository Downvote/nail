--!strict
-- What a hammer blow into each material sounds like (request: "Find much
-- more sounds for hammering into materials based on the material.
-- Prioritize asmr sounding ones"). Each material gets a voice, the body of
-- the hit, and at most one layer on top of it: a sizzle for fire, a
-- crackle for lightning, a drip for water, a faint chime for stars and
-- wishes. Client.Sounds plays them; this module only decides, from a
-- material's name, family, impact and Roblox material, so a spec can check
-- every material in the game gets one.
--
-- Every take is a free, public Creator Store sound effect by Pro Sound
-- Effects, the same licensed library as the game's other hits. Close-up,
-- quiet, crisp recordings were picked first: temple blocks, a gavel, a
-- spoon on china, a knock on glass, a celery slice, an eggshell, dominoes.
-- The names next to the ids are the Creator Store titles, for whoever wants
-- to audition or swap them.

export type Voice =
	"softWood"
	| "denseWood"
	| "hollowWood"
	| "stone"
	| "slate"
	| "earth"
	| "sand"
	| "ceramic"
	| "metal"
	| "heavyMetal"
	| "brightMetal"
	| "bell"
	| "thinMetal"
	| "glass"
	| "crystal"
	| "ice"
	| "snow"
	| "shell"
	| "bone"
	| "leather"
	| "fluff"
	| "plant"
	| "goo"
	| "resin"

export type Layer = "fire" | "spark" | "water" | "twinkle"

export type Take = { id: number, name: string }
-- `length` plays only the start of a take and fades it out (Client.Sounds)
export type Cue = { volume: number, length: number?, takes: { Take } }

-- what MaterialSound.of reads off a material (Types.MaterialDef has it all)
export type Matter = {
	name: string,
	family: string,
	impact: string,
	robloxMaterial: string,
}

local MaterialSound = {}

MaterialSound.VOICES = {
	-- a soft knock on a temple block
	softWood = {
		volume = 0.8,
		takes = {
			{ id = 9120917438, name = "Wood Impacts Soft Impacts On Temple Blocks 1" },
			{ id = 9120917609, name = "Wood Impacts Soft Impacts On Temple Blocks 2" },
			{ id = 9120917604, name = "Wood Impacts Soft Impacts On Temple Blocks 3" },
			{ id = 9120917605, name = "Wood Impacts Soft Impacts On Temple Blocks 4" },
			{ id = 9120917813, name = "Wood Impacts Soft Impacts On Temple Blocks 6" },
			{ id = 9120917861, name = "Wood Impacts Soft Impacts On Temple Blocks 7" },
		},
	},
	-- a gavel's crisp knock on hard wood
	denseWood = {
		volume = 0.7,
		takes = {
			{ id = 9114559553, name = "Gavel Hit Wood Mallet Hit Wood Impacts 1" },
			{ id = 9114559675, name = "Gavel Hit Wood Mallet Hit Wood Impacts 3" },
			{ id = 9114559697, name = "Gavel Hit Wood Mallet Hit Wood Impacts 5" },
			{ id = 9114559794, name = "Gavel Hit Wood Mallet Hit Wood Impacts 6" },
			{ id = 9114559804, name = "Gavel Hit Wood Mallet Hit Wood Impacts 7" },
			{ id = 9120894932, name = "Wood Hits Wood Oak Banister Pieces 1" },
		},
	},
	-- a small temple block's pinging note
	hollowWood = {
		volume = 0.6,
		length = 0.9,
		takes = {
			{ id = 9119982875, name = "Temple Block Small Wooden Pinging Impacts 1" },
			{ id = 9119982991, name = "Temple Block Small Wooden Pinging Impacts 2" },
			{ id = 9119982988, name = "Temple Block Small Wooden Pinging Impacts 3" },
			{ id = 9119982996, name = "Temple Block Small Wooden Pinging Impacts 4" },
			{ id = 9119983236, name = "Temple Block Small Wooden Pinging Impacts 5" },
			{ id = 9119983247, name = "Temple Block Small Wooden Pinging Impacts 6" },
		},
	},
	-- rock knocked on rock
	stone = {
		volume = 0.75,
		length = 0.8,
		takes = {
			{ id = 9118622414, name = "Rock Impacts 7" },
			{ id = 9118629789, name = "Rock Impacts 23" },
			{ id = 9118607553, name = "Rock Hits Rock On Rock Various Versions 2" },
			{ id = 9118607821, name = "Rock Hits Rock On Rock Various Versions 5" },
			{ id = 9118608006, name = "Rock Hits Rock On Rock Various Versions 7" },
			{ id = 9118607740, name = "Rock Hits Rock On Rock Various Versions 4" },
		},
	},
	-- light, crisp rock taps
	slate = {
		volume = 0.7,
		takes = {
			{ id = 9118624159, name = "Rock Impacts 1" },
			{ id = 9118621947, name = "Rock Impacts 2" },
			{ id = 9118624415, name = "Rock Impacts 2" },
			{ id = 9118622142, name = "Rock Impacts 3" },
			{ id = 9118624423, name = "Rock Impacts 3" },
			{ id = 9118625837, name = "Rock Impacts 3" },
		},
	},
	-- a deep thunk with crackling grit
	earth = {
		volume = 0.75,
		takes = {
			{ id = 9118597103, name = "Rock Hit Dirt Impact 3" },
			{ id = 9118597117, name = "Rock Hit Dirt Impact 4" },
			{ id = 9118598018, name = "Rock Hit Dirt Impact 11" },
			{ id = 9118598240, name = "Rock Hit Dirt Impact 12" },
			{ id = 9118598288, name = "Rock Hit Dirt Impact 13" },
			{ id = 9118598465, name = "Rock Hit Dirt Impact 17" },
		},
	},
	-- loose sand taking a sharp hit
	sand = {
		volume = 0.7,
		length = 0.7,
		takes = {
			{ id = 9118768256, name = "Sand Impacts 4" },
			{ id = 9118768193, name = "Sand Impacts 5" },
			{ id = 9118768199, name = "Sand Impacts 6" },
			{ id = 9118767941, name = "Sand Impacts 3" },
			{ id = 9118768535, name = "Sand Impacts 8" },
		},
	},
	-- a spoon's bright clink on china
	ceramic = {
		volume = 0.5,
		length = 0.8,
		takes = {
			{ id = 9119518114, name = "Spoon Saucer 16" },
			{ id = 9119518379, name = "Spoon Saucer 18" },
			{ id = 9119516891, name = "Spoon Saucer 19" },
			{ id = 9119518571, name = "Spoon Saucer 20" },
			{ id = 9119926480, name = "Tea Cup Impacts 4" },
			{ id = 9119937678, name = "Tea Cup Impacts 3" },
		},
	},
	-- a claw hammer ringing off a sledge
	metal = {
		volume = 0.45,
		length = 0.9,
		takes = {
			{ id = 9116712265, name = "Metal Impact Small Claw Hammer 2" },
			{ id = 9116712255, name = "Metal Impact Small Claw Hammer 4" },
			{ id = 9116713284, name = "Metal Impact Small Claw Hammer 7" },
			{ id = 9116713490, name = "Metal Impact Small Claw Hammer 10" },
			{ id = 9116713983, name = "Metal Impact Small Claw Hammer 18" },
		},
	},
	-- a dull, heavy metal thunk
	heavyMetal = {
		volume = 0.55,
		length = 0.7,
		takes = {
			{ id = 9116895367, name = "Metal Thunk 1" },
			{ id = 9116895615, name = "Metal Thunk 3" },
			{ id = 9116896409, name = "Metal Thunk 15" },
			{ id = 9116897532, name = "Metal Thunk 27" },
			{ id = 9116751108, name = "Metal Plate Impact Manhole Hit 2" },
			{ id = 9116750726, name = "Metal Plate Impact Manhole Hit 1" },
		},
	},
	-- a brass lid's ringing shing
	brightMetal = {
		volume = 0.45,
		takes = {
			{ id = 9116741476, name = "Metal Lid Small Incense Burner 4" },
			{ id = 9116741711, name = "Metal Lid Small Incense Burner 5" },
			{ id = 9116741698, name = "Metal Lid Small Incense Burner 6" },
			{ id = 9116741873, name = "Metal Lid Small Incense Burner 9" },
		},
	},
	-- a tuning fork or triangle ringing out
	bell = {
		volume = 0.4,
		length = 1.4,
		takes = {
			{ id = 9120288724, name = "Tuning Fork 5" },
			{ id = 9120288448, name = "Tuning Fork 2" },
			{ id = 9120288183, name = "Tuning Fork 1" },
			{ id = 9116223893, name = "Large Metal Triangle Single Ringing Hits 6" },
			{ id = 9116224467, name = "Large Metal Triangle Single Ringing Hits 12" },
			{ id = 9116224180, name = "Large Metal Triangle Single Ringing Hits 7" },
		},
	},
	-- a tap on thin sheet metal
	thinMetal = {
		volume = 0.5,
		length = 0.6,
		takes = {
			{ id = 9116660620, name = "Metal Hit Steel Pot Lid Hit Slapped 3" },
			{ id = 9116661303, name = "Metal Hit Steel Pot Lid Hit Slapped 17" },
			{ id = 9116661481, name = "Metal Hit Steel Pot Lid Hit Slapped 18" },
			{ id = 9116661487, name = "Metal Hit Steel Pot Lid Hit Slapped 20" },
			{ id = 9114313981, name = "Enamel Hit 15" },
			{ id = 9114313987, name = "Enamel Hit 16" },
		},
	},
	-- a close knock on glass
	glass = {
		volume = 0.6,
		length = 1.0,
		takes = {
			{ id = 9116200093, name = "Knock On Glass 5" },
			{ id = 9116199858, name = "Knock On Glass 1" },
			{ id = 9116199329, name = "Knock On Glass 4" },
			{ id = 9116200048, name = "Knock On Glass 4" },
			{ id = 9116200159, name = "Knock On Glass 6" },
			{ id = 9116199974, name = "Knock On Glass 3" },
		},
	},
	-- a tonal glass tink
	crystal = {
		volume = 0.45,
		length = 1.2,
		takes = {
			{ id = 9114618736, name = "Glass Tinks 1" },
			{ id = 9114618734, name = "Glass Tinks 2" },
			{ id = 9114619050, name = "Glass Tinks 2" },
			{ id = 9114619221, name = "Glass Tinks 3" },
			{ id = 9114618921, name = "Glass Tinks 4" },
			{ id = 9114618924, name = "Glass Tinks 5" },
		},
	},
	-- ice cubes and chunks taking a hit
	ice = {
		volume = 0.6,
		length = 0.9,
		takes = {
			{ id = 9114861568, name = "Ice Cube Drops 1" },
			{ id = 9114861581, name = "Ice Cube Drops 2" },
			{ id = 9114861651, name = "Ice Cube Drops 3" },
			{ id = 9114865174, name = "Ice Hammer Hitting Large Chunks 4" },
			{ id = 9114865183, name = "Ice Hammer Hitting Large Chunks 6" },
			{ id = 9114864974, name = "Ice Hammer Hitting Large Chunks 3" },
		},
	},
	-- a soft crunch into packed snow
	snow = {
		volume = 0.7,
		length = 0.8,
		takes = {
			{ id = 9119310338, name = "Snowball Hits Lands Semi- Deep Snow 1" },
			{ id = 9119310356, name = "Snowball Hits Lands Semi- Deep Snow 2" },
			{ id = 9119310905, name = "Snowball Hits Lands Semi- Deep Snow 8" },
			{ id = 9119310368, name = "Snowball Hits Lands Semi- Deep Snow 3" },
			{ id = 9125965523, name = "Snow Impact Five Short Hard Smacks On Object" },
			{ id = 9125965740, name = "Snow Impact Five Short Hard Smacks On Object" },
		},
	},
	-- an eggshell's crunchy crack
	shell = {
		volume = 0.6,
		length = 0.7,
		takes = {
			{ id = 9113959332, name = "Crack Egg Crunchy 9" },
			{ id = 9113959343, name = "Crack Egg Crunchy 11" },
			{ id = 9113959737, name = "Crack Egg Crunchy 15" },
			{ id = 9113959734, name = "Crack Egg Crunchy 17" },
			{ id = 9113959955, name = "Crack Egg Crunchy 18" },
			{ id = 9120490790, name = "Walnuts Crunch Shell Crack Break 7" },
		},
	},
	-- a domino's clack
	bone = {
		volume = 0.55,
		length = 0.6,
		takes = {
			{ id = 9114125864, name = "Dominoes Smack 6" },
			{ id = 9114126036, name = "Dominoes Smack 9" },
			{ id = 9114126250, name = "Dominoes Smack 13" },
			{ id = 9114125746, name = "Dominoes Smack 2" },
			{ id = 9114126247, name = "Dominoes Smack 14" },
		},
	},
	-- a sticky slap on a leather cover
	leather = {
		volume = 0.75,
		takes = {
			{ id = 9116251148, name = "Leather Bible 6" },
			{ id = 9116251375, name = "Leather Bible 8" },
			{ id = 9116251623, name = "Leather Bible 11" },
			{ id = 9116252074, name = "Leather Bible 18" },
			{ id = 9116252097, name = "Leather Bible 19" },
			{ id = 9116252627, name = "Leather Bible 26" },
		},
	},
	-- a muffled thump into a cushion
	fluff = {
		volume = 0.8,
		takes = {
			{ id = 9114458466, name = "Fist Hit Sofa 4" },
			{ id = 9114457910, name = "Fist Hit Sofa 8" },
			{ id = 9114458290, name = "Fist Hit Sofa 7" },
			{ id = 9114809769, name = "Hitting Sofa 12" },
			{ id = 9114809768, name = "Hitting Sofa 13" },
			{ id = 9114809872, name = "Hitting Sofa 14" },
		},
	},
	-- a very crunchy celery slice
	plant = {
		volume = 0.7,
		takes = {
			{ id = 9113738325, name = "Celery Slice 1" },
			{ id = 9113737105, name = "Celery Slice 2" },
			{ id = 9113738454, name = "Celery Slice 3" },
			{ id = 9113738456, name = "Celery Slice 4" },
			{ id = 9113738624, name = "Celery Slice 6" },
			{ id = 9113737441, name = "Celery Slice 6" },
		},
	},
	-- a wet, squishy smack
	goo = {
		volume = 0.65,
		length = 0.8,
		takes = {
			{ id = 9120647258, name = "Wet Newspaper Slap Hit With Shovel 3" },
			{ id = 9120647423, name = "Wet Newspaper Slap Hit With Shovel 8" },
			{ id = 9120647607, name = "Wet Newspaper Slap Hit With Shovel 10" },
			{ id = 9120647818, name = "Wet Newspaper Slap Hit With Shovel 12" },
			{ id = 9120982996, name = "Yellow Squash 1" },
			{ id = 9119990151, name = "Tentacle Slime 3" },
		},
	},
	-- a hard plastic clack
	resin = {
		volume = 0.55,
		takes = {
			{ id = 9117558895, name = "Plastic Impacts Dish Shaped Planter 1" },
			{ id = 9117559517, name = "Plastic Impacts Dish Shaped Planter 3" },
			{ id = 9117581107, name = "Plastic Impacts Dish Shaped Planter 3" },
			{ id = 9117559493, name = "Plastic Impacts Dish Shaped Planter 4" },
			{ id = 9117577370, name = "Plastic Impacts Dish Shaped Planter 5" },
			{ id = 9117580211, name = "Plastic Impacts Dish Shaped Planter 17" },
		},
	},
} :: { [Voice]: Cue }

MaterialSound.LAYERS = {
	-- a short sizzle
	fire = {
		volume = 0.3,
		length = 0.7,
		takes = {
			{ id = 9119165650, name = "Sizzle Short And Explosive Sear 4" },
			{ id = 9119166435, name = "Sizzle Short And Explosive Sear 12" },
			{ id = 9119166425, name = "Sizzle Short And Explosive Sear 13" },
			{ id = 9119166424, name = "Sizzle Short And Explosive Sear 11" },
		},
	},
	-- a quick electric crackle
	spark = {
		volume = 0.3,
		length = 0.5,
		takes = {
			{ id = 9116278051, name = "Lightning Flashes Quick Electrical Bursts 33" },
			{ id = 9116275293, name = "Lightning Flashes Quick Electrical Bursts 3" },
			{ id = 9116276288, name = "Lightning Flashes Quick Electrical Bursts 14" },
			{ id = 9116279339, name = "Lightning Flashes Quick Electrical Bursts 52" },
			{ id = 9114247527, name = "Electricity Static 23" },
		},
	},
	-- a drip into a bowl
	water = {
		volume = 0.35,
		takes = {
			{ id = 9120516326, name = "Water Drip Into Ceramic Bowl Pings 2" },
			{ id = 9120519034, name = "Water Drip Into Ceramic Bowl Pings 37" },
			{ id = 9126182194, name = "Water Drip Distant Single Splattering Drops" },
			{ id = 9126182788, name = "Water Drip Distant Single Splattering Drops" },
			{ id = 9114175929, name = "Drip Plop Series Of Dribbles 5" },
			{ id = 9114176054, name = "Drip Plop Series Of Dribbles 7" },
		},
	},
	-- a faint echoing chime
	twinkle = {
		volume = 0.18,
		length = 0.8,
		takes = {
			{ id = 9119834248, name = "Synth Sparkle Tone High Pitch Tone Burst 4" },
			{ id = 9119833603, name = "Synth Sparkle Tone High Pitch Tone Burst 2" },
			{ id = 9119833791, name = "Synth Sparkle Tone High Pitch Tone Burst 5" },
			{ id = 9119834090, name = "Synth Sparkle Tone High Pitch Tone Burst 9" },
		},
	},
} :: { [Layer]: Cue }

-- A material matches a word list when any of its patterns is found in its
-- lower-case name. %f[%a] and %f[%A] hold a pattern to a whole word, so
-- "ice" doesn't catch Icemoon Fir, "horn" doesn't catch Thornwood and
-- "fire" ending a word doesn't catch Firefly.
local function any(name: string, patterns: { string }): boolean
	for _, pattern in patterns do
		if string.find(name, pattern) then
			return true
		end
	end
	return false
end

local METAL_LOOKS: { [string]: true } = {
	Metal = true,
	Foil = true,
	DiamondPlate = true,
	CorrodedMetal = true,
}
local BELL = { "bell", "chime", "music", "trumpet" }
local BRIGHT = {
	"gold",
	"silver",
	"brass",
	"bronze",
	"copper",
	"electrum",
	"orichalcum",
	"platinum",
	"mithril",
	"aurum",
	"censer",
}
local HEAVY =
	{ "iron", "chain", "neutronium", "plat", "adamant", "gear", "machine", "%f[%a]lead%f[%A]" }
local THIN = { "foil", "%f[%a]tin%f[%A]", "hull" }

local ICE = { "%f[%a]ice%f[%A]", "frost", "hail", "glacier", "frozen" }
local GLASS = { "glass", "obsidian", "tektite", "fulgurite" }
local PLANT = {
	"moss",
	"vine",
	"spore",
	"fung",
	"mushroom",
	"wispcap",
	"pinecone",
	"^seed",
	"mandrake",
	"cactus",
}
local GOO = { "slime", "jelly", "honey", "comb", "soup", "clay", "%f[%a]mud", "ooze" }
local SHELL = {
	"shell",
	"%f[%a]egg%f[%A]",
	"conch",
	"nautilus",
	"scarab",
	"beetle",
	"chitin",
	"starfish",
	"walnut",
}
local BONE = {
	"bone",
	"tusk",
	"%f[%a]horn",
	"antler",
	"ivory",
	"%f[%a]spine%f[%A]", -- not spinel
	"fang",
	"scale",
	"coral",
	"reef",
	"plate",
}
local FLUFF = {
	"feather",
	"plume",
	"%f[%a]down%f[%A]",
	"fleece",
	"wool",
	"%f[%a]fur%f[%A]",
	"silk",
	"hair",
	"gossamer",
	"wing",
	"quill",
	"moth",
	"fabric",
	"%f[%a]cloud%f[%A]",
}
local LEATHER = { "leather", "hide", "%f[%a]eel%f[%A]" }
local RESIN = { "amber", "resin", "carbon" }
local CERAMIC = { "pearl", "terracotta", "porcelain", "alabaster" }
local EARTH = { "coal", "pumice", "chalk" }
-- woods that sound hollow or ring a note, and the dense, hard ones
local HOLLOW = {
	"bamboo",
	"balsa",
	"drift",
	"hollow",
	"lantern",
	"song",
	"lyre",
	"lullaby",
	"clockring",
	"palm",
}
local DENSE = {
	"ebon",
	"oak",
	"heart",
	"ancient",
	"aeon",
	"sequoia",
	"zebra",
	"olive",
	"worldtree",
	"banyan",
}

-- the rest go by their Roblox material, then by what a stray blow knocks off
local BY_LOOK: { [string]: Voice } = {
	Marble = "ceramic",
	Slate = "slate",
	Sandstone = "earth",
	Limestone = "earth",
	Plaster = "earth",
	Ground = "earth",
	Brick = "earth",
	Sand = "sand",
	Rock = "stone",
	Granite = "stone",
	Basalt = "stone",
	Pebble = "stone",
	Cobblestone = "stone",
	Concrete = "stone",
	CrackedLava = "stone",
	Glass = "crystal",
	Neon = "crystal",
	ForceField = "crystal",
	SmoothPlastic = "resin",
	Fabric = "fluff",
	Leather = "leather",
	LeafyGrass = "plant",
}
local BY_IMPACT: { [string]: Voice } = {
	wood = "softWood",
	stone = "stone",
	metal = "metal",
	crystal = "crystal",
}

local FIRE = {
	"lava",
	"magma",
	"ember",
	"flame",
	"fire%f[%A]",
	"blaze",
	"cinder",
	"molten",
	"brimstone",
	"sulfur",
	"hearth",
	"plasma",
	"prominence",
	"volcan",
	"phoenix",
	"sunspot",
}
local SPARK = {
	"lightning",
	"thunder",
	"storm",
	"spark",
	"%f[%a]bolt",
	"tempest",
	"fulgurite",
	"magnetar",
	"circuit",
	"%f[%a]ion%f[%A]",
}
local NOT_SPARK = { "thunderegg" } -- a geode, not a storm
local WATER = {
	"tide",
	"ocean",
	"water",
	"%f[%a]rain%f[%A]",
	"river",
	"stream",
	"whirlpool",
	"%f[%a]tear%f[%A]",
	"fountain",
	"dew",
	"shower",
	"%f[%a]lake%f[%A]",
	"%f[%a]sea%f[%A]",
}
local TWINKLE = {
	"star",
	"wish",
	"%f[%a]fae%f[%A]",
	"fairy",
	"pixie",
	"glitter",
	"twinkle",
	"sparkle",
	"aurora",
	"halo",
	"miracle",
	"%f[%a]angel",
}

local function metalVoice(name: string, look: string): Voice
	if any(name, RESIN) then
		return "resin" -- carbon fibre
	elseif any(name, BELL) then
		return "bell"
	elseif any(name, BRIGHT) then
		return "brightMetal"
	elseif any(name, HEAVY) or look == "DiamondPlate" or look == "CorrodedMetal" then
		return "heavyMetal"
	elseif any(name, THIN) or look == "Foil" then
		return "thinMetal"
	end
	return "metal"
end

local function voiceOf(m: Matter): Voice
	local name = string.lower(m.name)
	local look = m.robloxMaterial
	if m.family == "metal" or METAL_LOOKS[look] or string.find(name, "metal") then
		return metalVoice(name, look)
	elseif string.find(name, "snowglobe") then
		return "glass"
	elseif string.find(name, "snow") or look == "Snow" then
		return "snow"
	elseif any(name, ICE) or look == "Ice" or look == "Glacier" then
		return "ice"
	elseif any(name, GLASS) and not string.find(name, "hourglass") then
		return "glass"
	elseif string.find(name, "petrified") then
		return "stone"
	elseif any(name, PLANT) then
		return "plant"
	elseif any(name, GOO) then
		return "goo"
	elseif m.family == "wood" or look == "Wood" or look == "WoodPlanks" then
		if any(name, HOLLOW) or any(name, BELL) then
			return "hollowWood"
		elseif any(name, DENSE) then
			return "denseWood"
		end
		return "softWood"
	elseif any(name, SHELL) then
		return "shell"
	elseif any(name, BONE) then
		return "bone"
	elseif any(name, FLUFF) then
		return "fluff"
	elseif any(name, LEATHER) then
		return "leather"
	elseif any(name, RESIN) then
		return "resin"
	elseif any(name, CERAMIC) then
		return "ceramic"
	elseif any(name, EARTH) then
		return "earth"
	end
	return BY_LOOK[look] or BY_IMPACT[m.impact] or "stone"
end

local function layerOf(m: Matter): Layer?
	local name = string.lower(m.name)
	if any(name, FIRE) or m.robloxMaterial == "CrackedLava" then
		return "fire"
	elseif any(name, SPARK) and not any(name, NOT_SPARK) then
		return "spark"
	elseif any(name, WATER) then
		return "water"
	elseif any(name, TWINKLE) then
		return "twinkle"
	end
	return nil
end

-- The voice a blow into this material sounds with, and the layer on top.
function MaterialSound.of(m: Matter): (Voice, Layer?)
	return voiceOf(m), layerOf(m)
end

-- Each material's own small pitch offset (x0.94 to x1.06, from its name),
-- so materials that share a voice still don't sound quite alike.
function MaterialSound.pitch(m: Matter): number
	local hash = 0
	for i = 1, #m.name do
		hash = (hash * 31 + string.byte(m.name, i)) % 1000003
	end
	return 1 + (hash % 13 - 6) * 0.01
end

return MaterialSound
