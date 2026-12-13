--!strict
-- Materials' own small effects: what drifts off a slab of a material on the
-- bench, and off a hammer's head, handle and socket made of it (flames off
-- molten stone, a green mist round emerald, green motes over mossy and
-- living things, glints on gems...). Pure data: the client's MaterialAura
-- turns a layer into a ParticleEmitter.
--
-- Sizes, speeds and accelerations are in studs for a slab on the bench (the
-- block is 7.92 studs long); MaterialFx.scale shrinks them, and the rate, for
-- smaller parts. Accelerations are in world space (+Y up).

local MaterialFx = {}

export type Kind =
	"flames"
	| "embers"
	| "smoke"
	| "mist"
	| "breeze"
	| "motes"
	| "spores"
	| "petals"
	| "leaves"
	| "flakes"
	| "bubbles"
	| "sparks"
	| "twinkles"
	| "stars"
	| "wisps"
	| "dust"
	| "drips"

export type Field = "top" | "around" | "skin"

-- (time 0..1, value) keypoints
export type Curve = { { number } }

export type Preset = {
	texture: string, -- a TextureIds name
	lifetime: { number }, -- min, max seconds
	speed: { number }, -- min, max studs a second, out from the surface
	spread: number, -- degrees either way of straight out
	accel: { number }, -- x, y, z studs a second squared
	drag: number,
	size: Curve, -- studs
	transparency: Curve,
	light: number, -- LightEmission: 1 glows, 0 is lit like the scene
	rate: number, -- particles a second off a whole slab
	rotation: { number }, -- min, max degrees at birth
	spin: { number }, -- min, max degrees a second
	-- where it starts: off the top (rising), all round the part, or on its skin
	field: Field,
	locked: boolean?, -- moves with a moving part (a swaying hammer)
}

export type Layer = {
	kind: Kind,
	color: string, -- hex
	color2: string?, -- hex: what it turns to over its life
	rate: number?, -- times the preset's rate
}

local function curve(...: number): Curve
	local points = { ... }
	local out = {}
	for i = 1, #points, 2 do
		table.insert(out, { points[i], points[i + 1] })
	end
	return out
end

MaterialFx.KINDS = {
	-- little tongues of flame licking up off it
	flames = {
		texture = "FxFlame",
		field = "top",
		lifetime = { 0.45, 0.8 },
		speed = { 0.3, 0.8 },
		spread = 15,
		accel = { 0, 3.5, 0 },
		drag = 1,
		size = curve(0, 0.4, 0.35, 0.6, 1, 0.08),
		transparency = curve(0, 0.4, 0.5, 0.5, 1, 1),
		light = 0.9,
		rate = 14,
		rotation = { -12, 12 },
		spin = { -20, 20 },
	},
	-- bright specks rising and going out
	embers = {
		texture = "FxDot",
		field = "top",
		lifetime = { 1.2, 2.2 },
		speed = { 0.4, 1.1 },
		spread = 60,
		accel = { 0, 1.2, 0 },
		drag = 1.5,
		size = curve(0, 0.11, 0.7, 0.08, 1, 0),
		transparency = curve(0, 0, 0.8, 0.2, 1, 1),
		light = 1,
		rate = 8,
		rotation = { 0, 0 },
		spin = { 0, 0 },
	},
	-- a thin wisp of smoke now and then
	smoke = {
		texture = "FxSmokeWisp",
		field = "top",
		lifetime = { 2.5, 4 },
		speed = { 0.2, 0.5 },
		spread = 20,
		accel = { 0, 0.5, 0 },
		drag = 0.5,
		size = curve(0, 0.5, 1, 1.6),
		transparency = curve(0, 1, 0.25, 0.84, 1, 1),
		light = 0,
		rate = 1.2,
		rotation = { -30, 30 },
		spin = { -8, 8 },
	},
	-- a faint coloured mist hanging round it
	mist = {
		texture = "FxMist",
		field = "around",
		lifetime = { 3.5, 6 },
		speed = { 0.05, 0.25 },
		spread = 180,
		accel = { 0, 0.08, 0 },
		drag = 0.4,
		size = curve(0, 1.2, 1, 2.4),
		transparency = curve(0, 1, 0.3, 0.8, 0.7, 0.84, 1, 1),
		light = 0.25,
		rate = 3,
		rotation = { 0, 360 },
		spin = { -10, 10 },
	},
	-- wisps of air drifting off sideways
	breeze = {
		texture = "FxMist",
		field = "top",
		lifetime = { 2.5, 4 },
		speed = { 0.2, 0.5 },
		spread = 40,
		accel = { 0.6, 0.05, 0.2 },
		drag = 0.3,
		size = curve(0, 0.6, 1, 1.4),
		transparency = curve(0, 1, 0.3, 0.86, 1, 1),
		light = 0.2,
		rate = 2,
		rotation = { 0, 360 },
		spin = { -40, 40 },
	},
	-- small glowing dots floating up slowly
	motes = {
		texture = "FxDot",
		field = "around",
		lifetime = { 3, 5 },
		speed = { 0.05, 0.25 },
		spread = 180,
		accel = { 0, 0.18, 0 },
		drag = 0.5,
		size = curve(0, 0, 0.2, 0.13, 0.8, 0.13, 1, 0),
		transparency = curve(0, 0.2, 1, 0.3),
		light = 0.7,
		rate = 6,
		rotation = { 0, 0 },
		spin = { 0, 0 },
	},
	-- pale spores hanging in the air
	spores = {
		texture = "FxDot",
		field = "around",
		lifetime = { 4, 6 },
		speed = { 0.03, 0.15 },
		spread = 180,
		accel = { 0, 0.06, 0 },
		drag = 0.6,
		size = curve(0, 0, 0.2, 0.09, 0.8, 0.09, 1, 0),
		transparency = curve(0, 0.3, 1, 0.4),
		light = 0.2,
		rate = 5,
		rotation = { 0, 0 },
		spin = { 0, 0 },
	},
	-- a petal lifting off and turning over
	petals = {
		texture = "FxPetal",
		field = "top",
		lifetime = { 3, 5 },
		speed = { 0.1, 0.3 },
		spread = 60,
		accel = { 0.12, 0.08, 0.05 },
		drag = 0.3,
		size = curve(0, 0.2, 1, 0.17),
		transparency = curve(0, 1, 0.15, 0.1, 0.8, 0.2, 1, 1),
		light = 0,
		rate = 3,
		rotation = { 0, 360 },
		spin = { -90, 90 },
	},
	-- a leaf lifting off and turning over
	leaves = {
		texture = "FxLeaf",
		field = "top",
		lifetime = { 3, 5 },
		speed = { 0.1, 0.3 },
		spread = 60,
		accel = { 0.12, 0.06, 0.05 },
		drag = 0.3,
		size = curve(0, 0.22, 1, 0.2),
		transparency = curve(0, 1, 0.15, 0.1, 0.8, 0.2, 1, 1),
		light = 0,
		rate = 2.5,
		rotation = { 0, 360 },
		spin = { -80, 80 },
	},
	-- tiny snowflakes in the cold air
	flakes = {
		texture = "FxFlake",
		field = "around",
		lifetime = { 2.5, 4 },
		speed = { 0.05, 0.2 },
		spread = 180,
		accel = { 0, 0.1, 0 },
		drag = 0.5,
		size = curve(0, 0, 0.2, 0.15, 0.8, 0.14, 1, 0),
		transparency = curve(0, 0.15, 1, 0.3),
		light = 0.5,
		rate = 5,
		rotation = { 0, 60 },
		spin = { -40, 40 },
	},
	-- bubbles rising and growing
	bubbles = {
		texture = "FxBubble",
		field = "top",
		lifetime = { 2, 3.5 },
		speed = { 0.2, 0.5 },
		spread = 30,
		accel = { 0, 0.5, 0 },
		drag = 0.5,
		size = curve(0, 0.06, 1, 0.18),
		transparency = curve(0, 0.3, 0.8, 0.4, 1, 1),
		light = 0.3,
		rate = 4,
		rotation = { 0, 0 },
		spin = { 0, 0 },
	},
	-- a quick crackle of tiny sparks
	sparks = {
		texture = "FxDot",
		field = "skin",
		lifetime = { 0.08, 0.22 },
		speed = { 1.5, 3.5 },
		spread = 180,
		accel = { 0, 0, 0 },
		drag = 4,
		size = curve(0, 0.08, 1, 0),
		transparency = curve(0, 0, 1, 0.2),
		light = 1,
		rate = 8,
		rotation = { 0, 0 },
		spin = { 0, 0 },
	},
	-- glints that flash on its surface
	twinkles = {
		texture = "FxTwinkle",
		field = "skin",
		locked = true,
		lifetime = { 0.5, 0.9 },
		speed = { 0, 0 },
		spread = 0,
		accel = { 0, 0, 0 },
		drag = 0,
		size = curve(0, 0, 0.5, 0.3, 1, 0),
		transparency = curve(0, 0.05, 1, 0.05),
		light = 1,
		rate = 4,
		rotation = { 0, 90 },
		spin = { 0, 0 },
	},
	-- little stars drifting up, twinkling as they go
	stars = {
		texture = "FxTwinkle",
		field = "around",
		lifetime = { 2, 3.5 },
		speed = { 0.05, 0.2 },
		spread = 180,
		accel = { 0, 0.06, 0 },
		drag = 0.5,
		size = curve(0, 0, 0.3, 0.16, 0.5, 0.08, 0.7, 0.16, 1, 0),
		transparency = curve(0, 0.1, 1, 0.2),
		light = 1,
		rate = 5,
		rotation = { 0, 90 },
		spin = { -20, 20 },
	},
	-- pale spirit wisps rising
	wisps = {
		texture = "FxSmokeWisp",
		field = "top",
		lifetime = { 2, 3.5 },
		speed = { 0.1, 0.3 },
		spread = 25,
		accel = { 0, 0.35, 0 },
		drag = 0.4,
		size = curve(0, 0.4, 1, 0.9),
		transparency = curve(0, 1, 0.3, 0.75, 1, 1),
		light = 0.4,
		rate = 1.5,
		rotation = { -20, 20 },
		spin = { -10, 10 },
	},
	-- fine dust or sand hanging in the air
	dust = {
		texture = "FxDot",
		field = "around",
		lifetime = { 3, 5 },
		speed = { 0.02, 0.1 },
		spread = 180,
		accel = { 0.05, 0.02, 0 },
		drag = 0.6,
		size = curve(0, 0, 0.2, 0.06, 0.8, 0.06, 1, 0),
		transparency = curve(0, 0.35, 1, 0.45),
		light = 0.3,
		rate = 6,
		rotation = { 0, 0 },
		spin = { 0, 0 },
	},
	-- drops gathering and falling off
	drips = {
		texture = "FxDot",
		field = "skin",
		lifetime = { 0.8, 1.2 },
		speed = { 0, 0.05 },
		spread = 10,
		accel = { 0, -4, 0 },
		drag = 0,
		size = curve(0, 0.07, 1, 0.1),
		transparency = curve(0, 0.1, 1, 0.2),
		light = 0.2,
		rate = 1.5,
		rotation = { 0, 0 },
		spin = { 0, 0 },
	},
} :: { [Kind]: Preset }

local function L(kind: Kind, color: string, color2: string?, rate: number?): Layer
	return { kind = kind, color = color, color2 = color2, rate = rate }
end

-- The layers each material gives off. Materials not here (plain woods,
-- stones and metals) give off nothing.
MaterialFx.BY_ID = {
	-- fire and heat
	molten = { L("flames", "#FFB04A", "#FF3D1A"), L("embers", "#FFB050", nil, 0.6) },
	magma = { L("flames", "#FFA040", "#E8401C", 0.7), L("embers", "#FF9A40") },
	lavastone = { L("flames", "#FFA848", "#E84A1C", 0.6), L("embers", "#FF9A40") },
	lavacrystal = { L("flames", "#FFB060", "#FF5A2A", 0.6), L("twinkles", "#FFC890") },
	blazestone = { L("flames", "#FFC050", "#FF6A1A"), L("embers", "#FFB050", nil, 0.6) },
	flamecrystal = { L("flames", "#FFB860", "#FF5020", 0.7), L("twinkles", "#FFD0A0") },
	emberstone = { L("embers", "#FFA040", nil, 1.4), L("smoke", "#8A7A74") },
	volcanicrock = { L("smoke", "#7A6E6A"), L("embers", "#FF8A3A", nil, 0.7) },
	phoenixplume = { L("flames", "#FFD060", "#FF5A1A", 0.6), L("embers", "#FFC060") },
	dragonscale = { L("embers", "#FF9A48") },
	wyvernscale = { L("embers", "#FFB060", nil, 0.5) },
	solarite = { L("flames", "#FFE070", "#FFA030", 0.5), L("motes", "#FFE9A0") },
	planetarycore = { L("embers", "#FFB060") },
	meteor = { L("embers", "#FF9A50"), L("smoke", "#7A6E6A", nil, 0.7) },
	supernova = { L("embers", "#FFC890"), L("stars", "#FFE0F0") },

	-- cold and ice
	frostcrystal = { L("flakes", "#E0F4FF"), L("twinkles", "#CFEFFF") },
	frostheart = { L("flakes", "#E6F6FF"), L("mist", "#BFE6FF") },
	froststone = { L("flakes", "#E0F2FF") },
	ice = { L("mist", "#D8F2FF", nil, 0.7), L("twinkles", "#E8F8FF", nil, 0.6) },

	-- storm
	lightning = { L("sparks", "#C8DCFF") },
	lightningore = { L("sparks", "#FFE27A") },
	stormore = { L("sparks", "#A8C8FF") },
	stormrock = { L("sparks", "#B0CCFF", nil, 0.7), L("mist", "#7A88A8", nil, 0.6) },
	stormstone = { L("sparks", "#B8D0FF") },
	thunderstone = { L("sparks", "#FFF0A8") },
	circuitalloy = { L("sparks", "#7AE8FF", nil, 0.6) },

	-- water and air
	oceanstone = { L("bubbles", "#A8E4FF") },
	watercrystal = { L("bubbles", "#A8E8FF"), L("twinkles", "#D8F6FF", nil, 0.6) },
	aqualite = { L("bubbles", "#88E0FF"), L("twinkles", "#C8F2FF", nil, 0.6) },
	abyssalscale = { L("bubbles", "#88B8FF") },
	leviathanscale = { L("bubbles", "#90D4FF") },
	coral = { L("bubbles", "#B0E4FF", nil, 0.6) },
	coralscale = { L("bubbles", "#B0E4FF", nil, 0.6) },
	windcrystal = { L("breeze", "#EAFFF8") },
	windstone = { L("breeze", "#EEF8F2") },

	-- growing things: green motes, spores, petals, leaves
	mosswood = { L("motes", "#A0E070") },
	mossstone = { L("motes", "#A0E070") },
	verdant = { L("motes", "#90F080") },
	vinewood = { L("motes", "#A0E070") },
	twistedvine = { L("motes", "#A0E070") },
	livingwood = { L("motes", "#98F078") },
	livingrock = { L("motes", "#B0E878") },
	ancientwood = { L("motes", "#B0D880", nil, 0.7) },
	rootwood = { L("motes", "#B0D880", nil, 0.6) },
	ruinstone = { L("motes", "#B0D880", nil, 0.5), L("dust", "#E0D4B0", nil, 0.5) },
	earthstone = { L("motes", "#B0D878") },
	earthcore = { L("motes", "#A8E070"), L("dust", "#D8C090", nil, 0.5) },
	enchantedbark = { L("motes", "#C0FF98") },
	bamboo = { L("leaves", "#A8D878", nil, 0.6) },
	willow = { L("leaves", "#C0D890", nil, 0.6) },
	autumnwood = { L("leaves", "#E89040", "#D0542A") },
	blossomwood = { L("petals", "#FFC0D6") },
	cherrywood = { L("petals", "#FFC8D8", nil, 0.6) },
	flowerstone = { L("petals", "#FFB8D0") },
	funguswood = { L("spores", "#E8F0C8") },
	mushroomwood = { L("spores", "#F4E4D4") },
	slime = { L("drips", "#90E080"), L("bubbles", "#B0F0A0", nil, 0.5) },
	amberwood = { L("motes", "#FFC870", nil, 0.7) },
	amber = { L("motes", "#FFC060", nil, 0.7) },
	heartwood = { L("motes", "#FF98B0") },
	goldenwood = { L("twinkles", "#FFE08A"), L("motes", "#FFE8A0", nil, 0.5) },

	-- gems: mists and glints
	emerald = { L("mist", "#40E08C"), L("twinkles", "#B8FFD8", nil, 0.6) },
	jade = { L("mist", "#78DCA8", nil, 0.8) },
	serpentcrystal = { L("mist", "#5AE0A0"), L("twinkles", "#C0FFE0", nil, 0.6) },
	amethyst = { L("twinkles", "#E4C8FF") },
	aquamarine = { L("twinkles", "#C8F6FF") },
	clearcrystal = { L("twinkles", "#FFFFFF") },
	cluster = { L("twinkles", "#DCC8FF") },
	diamond = { L("twinkles", "#FFFFFF", nil, 1.5) },
	opal = { L("twinkles", "#FFD8F0", "#A8F0FF") },
	blackopal = { L("twinkles", "#A0E8FF", "#FFA0E8") },
	prism = { L("twinkles", "#FFB0B0", "#A8D0FF", 1.3) },
	quartz = { L("twinkles", "#FFF4F8", nil, 0.6) },
	rosequartz = { L("twinkles", "#FFC8D8") },
	ruby = { L("twinkles", "#FF98A8") },
	sapphire = { L("twinkles", "#A8C4FF") },
	topaz = { L("twinkles", "#FFD488") },
	crystalstone = { L("twinkles", "#A8D4FF", nil, 0.7) },
	geode = { L("twinkles", "#D8B0FF", nil, 0.7) },
	crystalbark = { L("twinkles", "#D8B8FF", nil, 0.7) },
	pearl = { L("twinkles", "#FFF6F2", nil, 0.5) },
	realityshard = { L("twinkles", "#FFA0E8", "#A0F0FF"), L("motes", "#E0C0FF", nil, 0.5) },
	timecrystal = { L("dust", "#FFE4A8"), L("twinkles", "#FFE8B8", nil, 0.6) },
	timewornrelic = { L("dust", "#ECD8A8") },

	-- magic: glowing motes, mists, spirits
	arcanecrystal = { L("motes", "#C890FF"), L("twinkles", "#E0C8FF", nil, 0.5) },
	arcanestone = { L("motes", "#B090FF") },
	manacrystal = { L("motes", "#88B0FF") },
	enchantedstone = { L("motes", "#C090FF") },
	enchantedore = { L("motes", "#D098FF") },
	glyphstone = { L("motes", "#A8A8FF", nil, 0.7) },
	runestone = { L("motes", "#98C0FF", nil, 0.7) },
	sealstone = { L("motes", "#FFD88A") },
	spellwood = { L("motes", "#B098FF") },
	astralsigil = { L("motes", "#C0A8FF") },
	illusionstone = { L("motes", "#D0A8FF", "#A8D8FF") },
	chaoscrystal = { L("motes", "#FF78D0"), L("twinkles", "#FFC0E8", nil, 0.6) },
	dreamcrystal = { L("motes", "#FFB8EC", "#A8DCFF") },
	dreamstone = { L("motes", "#D0C8FF") },
	dreamroot = { L("motes", "#C8B0FF") },
	holycrystal = { L("motes", "#FFECA8"), L("twinkles", "#FFF4D0", nil, 0.6) },
	lightstone = { L("motes", "#FFF2B8") },
	guardianiron = { L("motes", "#FFDC98", nil, 0.7) },
	luminite = { L("motes", "#FFF8C8"), L("twinkles", "#FFFFE8", nil, 0.5) },
	sunstone = { L("motes", "#FFD488"), L("twinkles", "#FFE8B0", nil, 0.5) },
	genesis = { L("motes", "#FFF2C8"), L("twinkles", "#FFF8E0", nil, 0.5) },
	origincrystal = { L("motes", "#FFF6D8"), L("twinkles", "#FFFFF0", nil, 0.5) },
	eclipsestone = { L("motes", "#FFD88A", nil, 0.7) },
	spiritwood = { L("wisps", "#C8F0FF") },
	spiritstone = { L("wisps", "#C0F0FF") },
	spiritglass = { L("wisps", "#C0F4FF"), L("twinkles", "#E0FAFF", nil, 0.5) },
	soulstone = { L("wisps", "#A8E8FF") },
	soulsteel = { L("wisps", "#A8E4EC") },
	cursedstone = { L("mist", "#8A3A6A") },
	shadowstone = { L("mist", "#3E3654") },
	witchwood = { L("mist", "#6A4A8A"), L("motes", "#B0FF90", nil, 0.5) },
	abyssalstone = { L("mist", "#4A3A7A") },
	moonwood = { L("motes", "#DCE4FF") },
	lunar = { L("motes", "#D4DCFF") },
	moonstone = { L("motes", "#E0E8FF") },
	moonrock = { L("dust", "#DCDCE4", nil, 0.6) },
	dunestone = { L("dust", "#E8D4A0") },
	golemstone = { L("dust", "#CCBC9C") },
	fossil = { L("dust", "#E8D8B0", nil, 0.5) },
	gold = { L("twinkles", "#FFE6A0", nil, 0.5) },
	aurumalloy = { L("twinkles", "#FFE08A", nil, 0.7) },
	orichalcum = { L("twinkles", "#FFCC90", nil, 0.7) },
	platinum = { L("twinkles", "#F2F6FF", nil, 0.4) },
	silver = { L("twinkles", "#F6FAFF", nil, 0.4) },
	mithril = { L("twinkles", "#E0F6FF", nil, 0.7) },

	-- the cosmos
	celestial = { L("stars", "#E4ECFF") },
	celestialcrystal = { L("stars", "#D4E4FF"), L("twinkles", "#E8F0FF", nil, 0.5) },
	constellation = { L("stars", "#FFFFFF") },
	starlight = { L("stars", "#FFF8E4") },
	starlite = { L("stars", "#ECF2FF") },
	starstone = { L("stars", "#FFFFFF", nil, 0.8) },
	stardust = { L("stars", "#FFF2D8"), L("dust", "#FFF0D0", nil, 0.6) },
	astralstone = { L("stars", "#CCCCFF") },
	astralalloy = { L("stars", "#CCD4FF", nil, 0.7) },
	cosmicalloy = { L("stars", "#D4BCFF", nil, 0.7) },
	galaxycrystal = { L("stars", "#DCC4FF") },
	cometcrystal = { L("twinkles", "#C4E4FF"), L("motes", "#B8DCFF", nil, 0.6) },
	cometore = { L("motes", "#A8D4FF") },
	nebula = { L("mist", "#B07AE0", "#6AA0FF") },
	nebulacrystal = { L("mist", "#C08AE8", nil, 0.8), L("twinkles", "#E8D0FF", nil, 0.5) },
	nebulaore = { L("mist", "#9A7AD8", nil, 0.8) },
	aurorastone = { L("mist", "#6AF0C0", "#A87AFF") },
	aether = { L("motes", "#E4F2FF") },
	aetherium = { L("motes", "#DCECFF"), L("twinkles", "#F0F8FF", nil, 0.5) },
	antimatter = { L("motes", "#FF8AF0") },
	abyssalcore = { L("mist", "#3A2A6A"), L("stars", "#B8A8FF", nil, 0.5) },
	blackhole = { L("mist", "#2A1E3A"), L("motes", "#B08AFF", nil, 0.6) },
	void = { L("mist", "#3A2A5A") },
	voidstone = { L("mist", "#4A3A6A") },
	voidwood = { L("mist", "#4A3270"), L("motes", "#9A6AE0", nil, 0.5) },
} :: { [string]: { Layer } }

local NONE: { Layer } = {}

-- A material's layers (none for most plain ones).
function MaterialFx.layers(materialId: string): { Layer }
	return MaterialFx.BY_ID[materialId] or NONE
end

-- The size of a slab on the bench, the effects' measure.
MaterialFx.SLAB = { 7.92, 0.42, 3.28 }

-- How a part of this size (studs) scales a layer: (sizes, speeds and
-- accelerations; rate). A slab is (1, 1); a hammer head, a few studs long,
-- has smaller, fewer particles, never so few they all but vanish.
function MaterialFx.scale(x: number, y: number, z: number): (number, number)
	local long = math.max(x, y, z)
	local size = math.clamp(long / 4, 0.3, 1)
	local faces = x * z + x * y + y * z
	local slab = MaterialFx.SLAB
	local whole = slab[1] * slab[3] + slab[1] * slab[2] + slab[2] * slab[3]
	local rate = math.clamp(math.sqrt(faces / whole), 0.25, 1)
	return size, rate
end

return MaterialFx
