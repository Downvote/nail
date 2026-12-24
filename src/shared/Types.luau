--!strict
-- Shared type definitions. Anything that crosses the client/server boundary
-- (remote payloads, the saved profile, run state) is described here so both
-- sides agree on its shape.

export type Quality = "Perfect" | "Good" | "Off" | "Miss"

-- A hammer's own stats, as its template gives them.
export type HammerStats = {
	power: number, -- depth per hit (Logic/Stats); a built hammer's comes from its head
	-- the timing windows' multiplier (1 = none); a built hammer's comes from
	-- its handle. Nil: from power, as the materials' own hammers have it
	control: number?,
	luck: number, -- 1 = no bonus; the bench's luck on every nail while this hammer is equipped
	comboGain: number, -- fraction: each hit fills the bar this much more
	-- power's and luck's decades (Config.decades): what they are when the
	-- numbers are math.huge, past what a number holds (the loops). Nil: the
	-- numbers' own
	powerDecades: number?,
	luckDecades: number?,
}

-- What a material is best at as a hammer part (Logic/Parts): the slot it
-- belongs in. "all" (the boss materials) is good everywhere.
export type Specialty = "power" | "control" | "luck" | "all"

-- A built hammer's three parts: head (power), handle (control) and socket
-- (luck).
export type Slot = "head" | "handle" | "socket"

-- What a run plays with: the hammer's stats, its power folded in, and the
-- potions working.
export type RunStats = {
	strike: number, -- depth multiplier from power
	window: number, -- timing window multiplier from power
	luck: number,
	rank: number, -- the hammer's own rarity (1 in rank); commoner nails come easy
	-- its handle's rarity (1 in handleRank): nails rarer than it have
	-- tighter timing windows. Nil: rank
	handleRank: number?,
	comboGain: number,
	-- potions (Logic/Potions)
	doubleFind: number, -- chance (0..1) that a break's material comes twice (Twin; 0: none)
	-- nil: none
	swayMult: number?, -- the hammer sways this many times as fast (Haste)
	-- AUTO hammers materials up to this many times as rare (Auto Reach,
	-- Clockwork, Long Arm)
	autoCapMult: number?,
	autoAll: boolean?, -- AUTO hammers every material (Destiny)
	autoOneShot: boolean?, -- every AUTO strike drives its nail home (Sledge)
	quickHits: boolean?, -- your own hits sweep the slab they break too (Quicksilver)
	tide: number?, -- each slab is rolled at the luck times or over this (Tide)
	comet: number?, -- every Config.COMET_EVERY-th slab at the luck times this (Comet)
	snow: boolean?, -- it is Christmas: Snow Tokens come up (Logic/Season)
	-- pity (Logic/Pity): the socket's rarity (1 in socket), and how many
	-- nails in a row may come without one rarer than it (the last of them
	-- owed one). Nil: no pity
	socket: number?,
	pityLimit: number?,
	-- the decades (Config.decades) of strike, luck, rank, handleRank and
	-- socket: what they are when those numbers are math.huge, past what a
	-- number holds (the loops). Nil: the numbers' own
	strikeDecades: number?,
	luckDecades: number?,
	rankDecades: number?,
	handleDecades: number?,
	socketDecades: number?,
	-- workshop upgrades (Logic/Upgrades; nil: not owned or switched off)
	oneBlow: boolean?, -- the Anvil: a blow may drive more than Config.HALF_BLOW of a nail
	quickSwap: boolean?, -- the Slab Chute: a slab AUTO breaks is swept off and the next drops at once
	autoSocket: boolean?, -- the Socket Lens: AUTO reaches as far as the socket's rarity too
	augment: string?, -- the augment equipped (Config.AUGMENTS); nil: none
}

export type RarityDef = {
	id: string,
	order: number,
	color: string,
	below: number, -- materials rarer than 1 in this are the next rarity up
	base: string?, -- a loop's rarity (Config.LOOP_*): the base rarity it repeats
	loop: number?, -- and which time round
}

export type ImpactKind = "wood" | "stone" | "metal" | "crystal"

export type MaterialFamily = "wood" | "stone" | "metal" | "gem" | "elemental" | "organic" | "cosmic"

export type MaterialDef = {
	id: string,
	name: string,
	description: string,
	chance: number, -- "1 in chance" with no luck (math.huge past what a number holds)
	decades: number, -- log10(chance), and how rare it is when chance is math.huge
	family: MaterialFamily,
	color: string, -- hex: the slab's main colour
	accent: string?, -- hex: glow, runes or veins, for magical ones
	impact: ImpactKind, -- what a stray blow knocks off it
	robloxMaterial: string, -- Enum.Material name, the fallback when no slab texture shows
	boss: string?, -- BossDef id: this material is fought for
	hammer: string, -- the HammerTemplate drawn for it (its head and handle are the parts' models)
	specialty: Specialty, -- the slot it is best in (Logic/Parts)
	base: string?, -- a loop material (Config.LOOP_*): the base material it repeats
	loop: number?, -- and which time round (1 for Transcendent)
	token: string?, -- an augment token (Config.TOKENS), not a material: its tier
}

-- A thing an augment does while it is equipped (Logic/Augments, Logic/Run).
-- Only one is worn at a time, so nothing here stacks.
export type AugmentEffect = {
	cushion: number?, -- a miss leaves this share of the combo
	tip: number?, -- a slab broken by your own Perfect hits alone pays this many times
	reach: number?, -- AUTO takes slabs this many times rarer (adds to an Auto Reach potion's)
	headStart: number?, -- nails start this far in (0..1)
	offSnap: number?, -- nails snap at this many off-centre hits, and only then
	pouch: number?, -- every this many slabs, a potion (the server's)
	domino: number?, -- the chance (0..1) a Perfect that breaks a slab breaks the next
	haymaker: number?, -- every this many hits in a row, one drives the nail home
	streakLuck: number?, -- luck times up to this as the combo climbs...
	streakAt: number?, -- ...all of it at this many hits
	secondLook: boolean?, -- every slab is rolled twice and the rarer comes
	noSnap: boolean?, -- nails never snap
	autoAll: boolean?, -- AUTO takes every slab
	-- the Christmas ones (Config.SNOW_AUGMENTS)
	snowball: number?, -- coins go up by this share with each slab in a row...
	snowballTop: number?, -- ...to this many times as much
	sack: number?, -- every this many slabs, a present (the server's; Config.SACK)
	giftEvery: number?, -- every this many-th slab...
	giftLuck: number?, -- ...is rolled at this many times the luck
}

-- An augment (Config.AUGMENTS): tokens are exchanged for it once, and it is
-- the player's for good.
export type AugmentDef = {
	id: string,
	name: string,
	blurb: string, -- what it does, in a line
	tier: string, -- its token's tier ("Bronze"), the metal its medallion is struck in
	cost: { [string]: number }, -- token id -> how many
	effect: AugmentEffect,
}

-- The nail being driven: how hard it is comes from its material alone.
export type NailDef = {
	material: MaterialDef,
	hardness: number, -- divides depth per strike
	hardnessDecades: number?, -- log10(hardness), and what it is when hardness is math.huge
	swayPeriod: number, -- seconds for a full left-right-left sway
	windowMult: number, -- the material's narrowing of the perfect / good windows (lower = harder; Run.windowMult adds the hammer's)
	bendFactor: number, -- scales bending from misaligned strikes
}

export type BossPhase = "target" | "rising" | "pattern"

export type BossDef = {
	id: string,
	name: string,
	title: string,
	material: string,
	phases: { BossPhase },
	color: string,
	glow: string,
}

export type HammerTemplate = {
	id: string,
	name: string,
	description: string,
	material: string?, -- the material that gives it (none for the starter)
	chance: number,
	rarity: string,
	stats: HammerStats,
	headColor: string,
	handleColor: string,
	-- a built hammer's (Logic/Build): its parts' stash keys, the rarity
	-- (1 in rank) its head strikes like, and its handle's material's rarity
	-- (1 in handleRank), which its timing goes by
	parts: BuildParts?,
	rank: number?,
	handleRank: number?,
	-- the decades (Config.decades) of chance, rank and handleRank: what they
	-- are when those are math.huge, past what a number holds (the loops)
	decades: number?,
	rankDecades: number?,
	handleDecades: number?,
}

-- A built hammer's parts, each a stash key: a material id (Logic/Parts).
export type BuildParts = {
	head: string,
	handle: string,
	socket: string,
}

-- A hammer to draw or swing: three parts. Stats come from the parts,
-- never stored. The player's own is Build.main of their Loadout.
export type HammerData = {
	id: string,
	head: string,
	handle: string,
	socket: string,
}

-- The player's one hammer, as saved: a stash key in each slot, or nil for
-- an empty slot (which works as the starter build's part, Build.parts).
-- A part in a slot is out of the stash; taken out, it goes back.
export type Loadout = {
	head: string?,
	handle: string?,
	socket: string?,
}

export type Profile = {
	version: number,
	hammer: Loadout,
	rarest: number, -- the rarest material broken, as its chance
	totalNails: number, -- nails driven home, ever
	totalDepth: number, -- mm driven, ever
	found: { [string]: boolean }, -- every stash key (material id) ever held
	broken: { [string]: number }, -- material id -> times broken
	materials: { [string]: number }, -- stash key -> copies in the stash (the hammer's parts are not in it)
	coins: number,
	potions: { [string]: number }, -- potion id -> held
	active: { [string]: ActivePotion }, -- potion kind -> working (Logic/Potions)
	lastSeen: number, -- server time the profile was last live (potions only run while you play)
	-- pity: nails in a row, none of them rarer than the socket
	-- (RunState.pity), for the next session
	pity: number?,
	market: MarketPurchases,
	starters: { [string]: boolean }, -- starter packs bought
	passes: { [string]: boolean }, -- game passes owned (checked again at every join)
	retries: { [string]: number }, -- retry credits bought, by retry product id (Config.RETRY_PRODUCTS)
	receipts: { string }, -- Robux purchase ids granted, newest last (Config.RECEIPTS_KEPT)
	wheel: WheelState, -- the Daily Wheel (Logic/Wheel)
	tutorialDone: boolean, -- the first-join tutorial was finished or skipped (Logic/Tutorial)
	tutorialGift: boolean, -- the tutorial's three materials were given (Logic/Tutorial.GIFT)
	-- the rarest hammer built, as its Build.key, for the Stats page and the
	-- Best Hammer board (Logic/Leaderboard.note); nil until one is noted
	bestHammer: string?,
	-- workshop upgrades bought (Config.UPGRADES) and the choices they give
	-- (Logic/Upgrades)
	upgrades: { [string]: boolean },
	options: UpgradeOptions,
	sandbox: SandboxState, -- the plot and what was crafted for it (Systems/Sandbox)
	-- augment tokens held (Config.TOKENS id -> count), the augments they
	-- were exchanged for, the one equipped (nil: none), and how many slabs
	-- the Potion Pouch and Santa's Sack have counted toward what they hold
	-- next (Logic/Augments)
	tokens: { [string]: number },
	augments: { [string]: boolean },
	augment: string?,
	pouch: number,
	sack: number,
}

-- A player's sandbox plot. `plot` is only as new as the last save: the live
-- one is Systems/Sandbox's, and clients get it by "PlotSync", not here.
export type SandboxState = {
	size: number, -- Shared.SandboxRules.SIZES
	items: { [string]: number }, -- crafted item id -> held
	plot: string, -- Logic/Plot.encode
	bar: { string }, -- the hotbar's ids, "" for an empty place
}

-- The choices workshop upgrades give (Logic/Upgrades). A switch the
-- player never touched is on.
export type UpgradeOptions = {
	quickSwap: boolean?, -- the Slab Chute's quick swap (nil: on)
	autoSocket: boolean?, -- the Socket Lens's AUTO reach (nil: on)
	theme: string?, -- the forge theme shown (Config.THEMES id; nil: the plain courtyard)
}

-- One lot of materials an upgrade costs: `count` copies of materials at
-- least as rare as `rarity` (a Config.RARITIES id), of `family` if given.
export type UpgradeLot = {
	rarity: string,
	family: MaterialFamily?,
	count: number,
}

-- What an upgrade does once bought. Multipliers stack by multiplying,
-- added amounts by adding, caps by taking the highest.
export type UpgradeEffect = {
	luck: number?, -- the final luck times this
	coins: number?, -- coins from breaks times this
	twin: number?, -- added chance a break's material comes twice
	oneBlow: boolean?,
	quickSwap: boolean?,
	autoSocket: boolean?,
	offlineCoins: boolean?, -- coins for the nails worked while away
	offlineMaterials: boolean?, -- the materials of those nails (only within AUTO's reach)
	offlineRate: number?, -- nails worked while away times this
	offlineHours: number?, -- hours away that count, raised to this
	potionMinutes: number?, -- a potion's time stacks up to this many minutes
	discount: number?, -- market prices this much lower (0..1)
	pity: number?, -- pity comes after this share of the nails
	spins: number?, -- more Daily Wheel spins a day
}

export type UpgradeDef = {
	id: string,
	name: string,
	blurb: string, -- what it does, in a line
	stage: number, -- the part of the game it is priced for (1: the first minutes)
	needs: { string }?, -- upgrades to buy first
	coins: number,
	lots: { UpgradeLot },
	effect: UpgradeEffect,
	prop: string?, -- the model it puts in the workshop (Shared/WorkshopAsset)
	theme: string?, -- the forge theme it unlocks (Config.THEMES)
}

-- Everything the upgrades bought add up to (Logic/Upgrades.perks).
export type Perks = {
	luck: number,
	coins: number,
	twin: number,
	oneBlow: boolean,
	quickSwap: boolean,
	autoSocket: boolean,
	offlineCoins: boolean,
	offlineMaterials: boolean,
	offlineRate: number,
	offlineHours: number,
	potionMinutes: number,
	discount: number,
	pity: number,
	spins: number,
}

-- What the bench did while its player was away (Logic/Offline).
export type OfflineReport = {
	seconds: number, -- time away that counted
	nails: number, -- nails worked
	coins: number,
	materials: { [string]: number }, -- material id -> copies
}

-- The Daily Wheel's tally for a player: the wheel day (Logic/Wheel.day) of
-- the last spin, how many spins were used that day, and every spin ever
-- (the first one lands on Config.WHEEL.first).
export type WheelState = {
	day: number,
	used: number,
	spins: number,
}

-- One of the Daily Wheel's segments (Config.WHEEL.segments).
export type WheelSegment = {
	potion: string, -- a potion id
	count: number, -- how many of it
	weight: number, -- its chance, out of the weights' total
}

-- A timed potion working: its tier, and the server time it stops.
export type ActivePotion = {
	tier: number,
	ends: number,
}

-- What a player bought from one market rotation: slot ("1".."6") -> count.
export type MarketPurchases = {
	rotation: number,
	bought: { [string]: number },
}

-- One market offer (Logic/Market).
export type MarketOffer = {
	slot: number,
	potion: string,
	stock: number, -- how many one player may buy this rotation
	price: number,
}

-- What the potions working (and the game passes owned) do, folded
-- together (Logic/Potions.boosts). 1 (or 0 for chances and flags) is none.
export type Boosts = {
	luck: number,
	power: number,
	coins: number,
	haste: number,
	twin: number,
	reach: number, -- AUTO reach times this (an Auto Reach potion)
	sledge: number,
	blessing: number, -- the final luck times this (a Blessing from the Daily Wheel)
	elixir: number, -- luck and power times this, over the rest (a Wheel Elixir)
	-- the wheel's other potions (Config.POTION_KINDS says what each does)
	clockwork: number, -- AUTO reach this many times, added to an Auto Reach potion's
	mirror: number, -- over 0: every material comes twice
	treasure: number, -- 1 slab in this many pays this many times its coins (0: none)
	discount: number, -- the share (0..1) off the market's prices (Merchant)
	phoenix: number, -- the chance (0..1) that a nail snapped comes back
	quicksilver: number, -- over 0: your own hits bring the next slab at once
	tokens: number, -- how many each augment token counts for
	tide: number, -- each slab's luck is this many times higher or lower
	comet: number, -- luck times this on every Config.COMET_EVERY-th slab
}

export type PotionTierDef = {
	id: string,
	order: number,
	weight: number, -- how often the market stocks one
	stock: number, -- how many of an offer one player may buy a rotation
	price: number, -- coins, times the kind's cost
	color: string, -- its name and card's colour
}

export type PotionKindDef = {
	id: string,
	name: string,
	icon: string,
	color: string,
	cost: number, -- price multiplier
	tiers: { [number]: { number } }, -- tier order -> { strength, minutes } (see Config)
	wheelOnly: boolean?, -- only from the Daily Wheel: never in the market
	realTime: boolean?, -- its time runs on while its player is away too
	market: number?, -- how often the market draws it against its tier's others (1 if left out)
}

export type PotionDef = {
	id: string, -- kind .. tier, "luck3"
	kind: string,
	tier: number,
	name: string,
	strength: number,
	minutes: number, -- how long it works
	price: number,
}

export type PassDef = {
	id: string,
	name: string,
	description: string,
	icon: string,
	gamePassId: number,
	robux: number,
}

export type StarterPackDef = {
	id: string,
	name: string,
	productId: number,
	robux: number,
	coins: number,
	potions: { [string]: number },
}

export type RetryProductDef = {
	id: string,
	below: number,
	productId: number,
	robux: number,
}

export type BossNail = {
	depth: number, -- 0..1
	bend: number, -- -1..1; |bend| >= 1 snaps it
}

-- A boss fight on the current nail (see Logic/Boss).
export type BossState = {
	id: string,
	phase: number, -- index into the boss's phases
	progress: number, -- hits (target, rising) or patterns (pattern) done this phase
	nails: { BossNail },
	target: number, -- the glowing nail (target, rising)
	pattern: { number }, -- the nails to hit in order (pattern)
	patternPos: number, -- how many of the pattern are hit
	showFrom: number, -- the pattern flashes from here...
	showUntil: number, -- ...to here; no strikes meanwhile
	riseFrom: number, -- rising: the target's depth at riseAt
	riseAt: number, -- rising: when it was that deep
	riseStart: number, -- rising: when the pull began (it speeds up from here)
	step: number, -- draws taken from the bench's seed
}

-- The bench: one per player, from when they join until they leave. There
-- are no runs: the nail is always there to strike (Logic/Run).
-- Authoritative on the server; the client keeps a predicted copy.
-- All times are workspace:GetServerTimeNow() seconds.
export type RunState = {
	active: boolean, -- always true (kept for the renderers)
	seed: number, -- every roll at the bench comes from here (see Logic/Rng)
	level: number, -- the nail being driven, from 1 (a snapped nail counts too)
	material: string, -- its material id
	depth: number, -- 0..1 of the current nail
	bend: number, -- -1..1; |bend| >= 1 snaps the nail
	comboFill: number, -- bar fill (0..1); it holds until a miss or a lost nail empties it
	comboCount: number, -- consecutive clean hits
	swayStart: number, -- hammer starts swinging here; no strikes before
	swayPeriod: number, -- current period: the nail's, shortened by the combo streak
	lastStrike: number,
	pausedAt: number, -- when the bench was held (0: running; out in the plaza holds it); its clock stands still from then
	nailStrikes: number, -- strikes taken on the current nail
	nailOffs: number, -- off-centre hits on the current nail (Config.OFF_SNAP of them snap it)
	totalDepth: number, -- mm driven at this bench since joining
	nailsDriven: number, -- nails driven home since joining
	lost: number, -- the level of the last nail lost (snapped or torn out), 0 if none yet
	swept: number?, -- the level of the last slab the Slab Chute swept off (Config.QUICK_SWAP); nil: none
	boss: BossState?,
	seq: number, -- accepted strike counter
	upcoming: { string }, -- the next nails' materials, next first, rolled ahead (Config.MATERIAL_QUEUE)
	-- nails bought back (Run.retry): each took a level without a roll of its
	-- own, so the queue's rolls run this many behind the level. Nil: 0
	retries: number?,
	-- how many at the front of `upcoming` have been on the bench already and
	-- wait behind a nail bought back: they are never rolled again. Nil: 0
	waiting: number?,
	-- pity (Logic/Pity): nails in a row, broken or lost, none of them rarer
	-- than the socket (kept with the profile between sessions). Nil: 0
	pity: number?,
	lostMaterial: string?, -- the material of the last nail lost
	swayMult: number?, -- the sway's speed from potions (Run.equip; nil: 1)
	-- augments (Config.AUGMENTS): the one at work on this nail (one equipped
	-- meanwhile starts with the next), and whether a hit on this nail wasn't
	-- your own Perfect (the Tip Jar)
	augment: string?,
	nailFlaw: boolean?,
	snowball: number?, -- slabs broken in a row, none lost, with Snowball on (nil: 0)
}

export type StrikeOutcome = {
	quality: Quality,
	hammerX: number, -- hammer position at the strike (sway units)
	offset: number, -- hammer position minus the struck nail's head (sway units)
	strength: number,
	depthGained: number,
	bendDelta: number,
	nail: number, -- the nail struck (1..3 in a boss fight, else 1)
	wrongNail: boolean, -- a boss fight's nail that wasn't asked for
	found: { string }, -- materials this strike broke (several when it broke through)
	nailCompleted: boolean,
	nailsDriven: number, -- nails this strike finished (0 or 1)
	bossWon: boolean,
	phaseChanged: boolean,
	patternDone: boolean,
	tornOut: boolean, -- a boss pulled the nail out
	snapped: boolean, -- the nail was lost on this strike (snapped, or torn out): the next one comes
	offs: number, -- off-centre hits on the struck nail so far, this one included
	offMax: number, -- how many of them snap it (Config.OFF_SNAP, or the Safety Pin's)
	auto: boolean, -- AUTO struck it (the combo stays as it was)
	quick: boolean?, -- the Slab Chute swept the broken slab off: the next one drops at once
	-- what the augment at work did on this strike (nil: nothing)
	tip: number?, -- the Tip Jar: coins times this
	domino: string?, -- Domino: the material of the next slab, broken along with this one
	haymaker: boolean?, -- Haymaker: this hit drove the nail home
	snowball: number?, -- Snowball: coins times this
}

-- Server -> client payloads
export type RunUpdate = {
	state: RunState,
	outcome: StrikeOutcome?,
	clientSeq: number?, -- echo of the client's strike counter for reconciliation
}

return {}
