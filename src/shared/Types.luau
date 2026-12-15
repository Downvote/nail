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
}

-- What a material is best at as a hammer part (Logic/Parts): the slot it
-- belongs in. "all" (the boss materials) is good everywhere.
export type Specialty = "power" | "control" | "luck" | "ability" | "all"

-- A built hammer's three parts: head (power), handle (control) and socket
-- (luck and ability).
export type Slot = "head" | "handle" | "socket"

-- A mutation a material can come with when it breaks (Logic/Parts): it
-- multiplies that part's stats in whichever slot it goes.
export type MutationDef = {
	id: string,
	name: string,
	chance: number, -- 1 in chance per material broken
	color: string, -- hex: its tint and sparkles
	power: number,
	control: number,
	ability: number,
}

export type EffectKind =
	"revive"
	| "doubleTap"
	| "frenzy"
	| "wideWindow"
	| "doubleFind"
	| "ironWill"

-- A hammer's special effect. What `value` means depends on the kind (see
-- Logic/Effects); frenzy also uses every (combo) and duration (seconds),
-- revive uses keep (combo kept) and double tap uses every (seconds).
export type EffectDef = {
	kind: EffectKind,
	value: number,
	every: number?,
	duration: number?,
	keep: number?,
}

-- What a run plays with: the hammer's stats, its power at its level folded
-- in and its effects flattened into numbers (0 = the effect is absent).
export type RunStats = {
	strike: number, -- depth multiplier from power
	window: number, -- timing window multiplier from power
	luck: number,
	rank: number, -- the hammer's own rarity (1 in rank); commoner nails come easy
	-- its handle's rarity (1 in handleRank): nails rarer than it have
	-- tighter timing windows. Nil: rank
	handleRank: number?,
	comboGain: number,
	revives: number,
	reviveKeep: number, -- combo bar kept on a revive (0..1)
	doubleTap: number, -- seconds between double taps
	frenzyEvery: number, -- combo hits that set off a frenzy
	frenzyTime: number,
	frenzyPower: number, -- strike strength multiplier in a frenzy
	wideWindow: number, -- fraction added to the timing windows
	doubleFind: number, -- chance (0..1) that a break's material comes twice
	ironWill: number, -- 0..1 of bending taken away
	-- potions (Logic/Potions); nil: none
	swayMult: number?, -- the hammer sways this many times as fast (Haste)
	autoCapMult: number?, -- AUTO hammers materials up to this many times as rare (Overdrive)
	autoOneShot: boolean?, -- every AUTO strike drives its nail home (Sledge)
	noSnap: boolean?, -- no nail snaps (Steady Hand)
}

export type RarityDef = {
	id: string,
	order: number,
	color: string,
	below: number, -- materials rarer than 1 in this are the next rarity up
}

export type ImpactKind = "wood" | "stone" | "metal" | "crystal"

export type MaterialFamily = "wood" | "stone" | "metal" | "gem" | "elemental" | "organic" | "cosmic"

export type MaterialDef = {
	id: string,
	name: string,
	description: string,
	chance: number, -- "1 in chance" with no luck
	family: MaterialFamily,
	color: string, -- hex: the slab's main colour
	accent: string?, -- hex: glow, runes or veins, for magical ones
	impact: ImpactKind, -- what a stray blow knocks off it
	robloxMaterial: string, -- Enum.Material name, the fallback when no slab texture shows
	boss: string?, -- BossDef id: this material is fought for
	hammer: string, -- the HammerTemplate drawn for it (its head and handle are the parts' models)
	specialty: Specialty, -- the slot it is best in (Logic/Parts)
	effects: { EffectDef }, -- its ability, worked by a socket of it
	effectName: string?, -- the ability's name in menus (otherwise named after the kind)
}

-- The nail being driven: how hard it is comes from its material alone.
export type NailDef = {
	material: MaterialDef,
	hardness: number, -- divides depth per strike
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
	effects: { EffectDef },
	effectName: string?, -- the effects' name in menus (otherwise named after the kind)
	headColor: string,
	handleColor: string,
	-- a built hammer's (Logic/Build): its parts' stash keys, the rarity
	-- (1 in rank) its head strikes like, and its handle's material's rarity
	-- (1 in handleRank), which its timing goes by
	parts: BuildParts?,
	rank: number?,
	handleRank: number?,
}

-- A built hammer's parts, each a stash key: a material id, or
-- "<material>:<mutation>" for a mutated one (Logic/Parts).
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
	found: { [string]: boolean }, -- every stash key ever held (material, or material:mutation)
	broken: { [string]: number }, -- material id -> times broken
	materials: { [string]: number }, -- stash key -> copies in the stash (the hammer's parts are not in it)
	coins: number,
	potions: { [string]: number }, -- potion id -> held
	packs: { [string]: number }, -- potion pack id -> unopened
	active: { [string]: ActivePotion }, -- potion kind -> working (Logic/Potions)
	lastSeen: number, -- server time the profile was last live (potions only run while you play)
	-- the Fortune nails still to come and their luck, kept for the next
	-- session if this one ends first (Systems/Runs)
	fortune: { luck: number, nails: number, drawn: { string }? }?,
	market: MarketPurchases,
	starters: { [string]: boolean }, -- starter packs bought
	passes: { [string]: boolean }, -- game passes owned (checked again at every join)
	retries: { [string]: number }, -- retry credits bought, by retry product id (Config.RETRY_PRODUCTS)
	receipts: { string }, -- Robux purchase ids granted, newest last (Config.RECEIPTS_KEPT)
	wheel: WheelState, -- the Daily Wheel (Logic/Wheel)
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
	control: number,
	coins: number,
	haste: number,
	mutagen: number,
	twin: number,
	steady: number,
	overdrive: number,
	sledge: number,
	blessing: number, -- the final luck times this (a Blessing from the Daily Wheel)
	elixir: number, -- luck and power times this, over the rest (a Wheel Elixir)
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
	wheelOnly: boolean?, -- only from the Daily Wheel: never in the market or a pack
	realTime: boolean?, -- its time runs on while its player is away too
}

export type PotionDef = {
	id: string, -- kind .. tier, "luck3"
	kind: string,
	tier: number,
	name: string,
	strength: number,
	minutes: number, -- timed kinds; Fortune: materials; Instant Drive: 0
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

export type PackDef = {
	id: string,
	name: string,
	color: string,
	weights: { number }, -- per tier, commonest first
}

export type PackProductDef = {
	id: string,
	pack: string,
	count: number,
	productId: number,
	robux: number,
}

export type StarterPackDef = {
	id: string,
	name: string,
	productId: number,
	robux: number,
	coins: number,
	potions: { [string]: number },
	packs: { [string]: number },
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
	revives: number, -- revives left for the current nail
	lost: number, -- the level of the last nail lost (snapped or torn out), 0 if none yet
	doubleTapAt: number, -- the next double tap is ready from here (0: none)
	frenzyUntil: number, -- a frenzy lasts until here
	boss: BossState?,
	seq: number, -- accepted strike counter
	upcoming: { string }, -- the next nails' materials, next first, rolled ahead (Config.MATERIAL_QUEUE)
	lostMaterial: string?, -- the material of the last nail lost
	swayMult: number?, -- the sway's speed from potions (Run.equip; nil: 1)
	-- Fortune: its nails are rolled with at least fortuneLuck. fortuneOwed:
	-- how many are still to be rolled; fortuneQueue[i]: whether upcoming[i]
	-- is one; fortuneHere: whether the nail on the bench is one; lostFortune:
	-- whether the last nail lost was one (Run.retry)
	fortuneLuck: number?,
	fortuneOwed: number?,
	fortuneQueue: { boolean }?,
	fortuneHere: boolean?,
	lostFortune: boolean?,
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
	doubleTap: boolean, -- this strike landed twice
	frenzy: boolean, -- this strike set off a frenzy
	revived: boolean, -- a revive saved the nail
	found: { string }, -- materials this strike broke (several when it broke through)
	nailCompleted: boolean,
	nailsDriven: number, -- nails this strike finished (0 or 1)
	bossWon: boolean,
	phaseChanged: boolean,
	patternDone: boolean,
	tornOut: boolean, -- a boss pulled the nail out
	snapped: boolean, -- the nail was lost on this strike (snapped, or torn out): the next one comes
	offs: number, -- off-centre hits on the struck nail so far, this one included
	auto: boolean, -- AUTO struck it (the combo stays as it was)
}

-- Server -> client payloads
export type RunUpdate = {
	state: RunState,
	outcome: StrikeOutcome?,
	clientSeq: number?, -- echo of the client's strike counter for reconciliation
}

return {}
