--!strict
-- Shared type definitions. Anything that crosses the client/server boundary
-- (remote payloads, the saved profile, run state) is described here so both
-- sides agree on its shape.

export type Quality = "Perfect" | "Good" | "Off" | "Miss"

-- A hammer's own stats, as its template gives them.
export type HammerStats = {
	power: number, -- at level 1; each level adds more (see Logic/Levels)
	luck: number, -- 1 = no bonus; each material broken adds this much luck times LUCK_PER_BREAK
	comboGain: number, -- fraction: each hit fills the bar this much more
}

export type EffectKind =
	"revive"
	| "doubleTap"
	| "frenzy"
	| "luckyPerfect"
	| "wideWindow"
	| "coins"
	| "ironWill"

-- A hammer's special effect. What `value` means depends on the kind (see
-- Logic/Effects); frenzy also uses every (combo), duration (seconds) and
-- luck (luck multiplier), revive uses keep (combo kept) and double tap
-- uses every (seconds).
export type EffectDef = {
	kind: EffectKind,
	value: number,
	every: number?,
	duration: number?,
	luck: number?,
	keep: number?,
}

-- What a run plays with: the hammer's stats, its power at its level folded
-- in and its effects flattened into numbers (0 = the effect is absent).
export type RunStats = {
	strike: number, -- depth multiplier from power
	window: number, -- timing window multiplier from power
	luck: number,
	rank: number, -- the hammer's own rarity (1 in rank); commoner nails come easy
	comboGain: number,
	revives: number,
	reviveKeep: number, -- combo bar kept on a revive (0..1)
	doubleTap: number, -- seconds between double taps
	frenzyEvery: number, -- combo hits that set off a frenzy
	frenzyTime: number,
	frenzyPower: number, -- strike strength multiplier in a frenzy
	frenzyLuck: number, -- luck multiplier in a frenzy
	luckyPerfect: number, -- luck each Perfect adds, times the hammer's luck
	wideWindow: number, -- fraction added to the timing windows
	coinBonus: number, -- fraction added to coins
	ironWill: number, -- 0..1 of bending taken away
}

export type RarityDef = {
	id: string,
	order: number,
	color: string,
	below: number, -- materials rarer than 1 in this are the next rarity up
	scrapValue: number,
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
	hammer: string, -- the HammerTemplate it gives
}

-- The nail being driven: how hard it is comes from its material alone.
export type NailDef = {
	material: MaterialDef,
	hardness: number, -- divides depth per strike
	swayPeriod: number, -- seconds for a full left-right-left sway
	windowMult: number, -- the material's narrowing of the perfect / good windows (lower = harder; Run.windowMult adds the hammer's)
	bendFactor: number, -- scales bending from misaligned strikes
	coinsPerMm: number,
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
}

-- One owned hammer. Stats come from its template, never stored.
export type HammerData = {
	id: string,
	template: string,
	-- 1..LEVEL_MAX, raised by training (see Logic/Levels); every saved
	-- hammer has one, a hammer only shown (the collection's kinds) may not
	level: number?,
	exp: number?, -- EXP into the current level
}

-- One thing a recipe takes (Logic/Crafting): copies of a material, of any
-- material of a rarity, or lower hammers (used up).
export type CraftNeed = {
	kind: "material" | "tier" | "hammer",
	id: string, -- a material id, a rarity id or a hammer template id
	count: number,
}

export type Recipe = {
	hammer: string, -- the template it makes
	needs: { CraftNeed },
}

export type Profile = {
	version: number,
	coins: number,
	hammers: { HammerData },
	equipped: string,
	favorites: { [string]: boolean }, -- hammer ids starred in the inventory
	nextHammerId: number,
	bestDepth: number, -- mm, best single run
	bestLevel: number, -- furthest nail reached in a run
	rarest: number, -- the rarest material broken, as its chance
	totalNails: number,
	runs: number,
	found: { [string]: boolean }, -- every template id ever obtained; selling never shrinks it
	broken: { [string]: number }, -- material id -> times broken
	materials: { [string]: number }, -- material id -> copies in the stash, spent on crafting
	-- the one recipe (template id) whose materials runs make twice as likely
	-- (Crafting.boostMaterials); nil for none
	boost: string?,
	history: { RunRecord }, -- the last few runs, newest first
}

export type RunRecord = {
	level: number,
	depth: number,
	nails: number,
	coins: number,
	rarest: string?, -- material id
	time: number, -- os.time() when it ended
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
	step: number, -- draws taken from the run's seed
}

-- Authoritative on the server; the client keeps a predicted copy.
-- All times are workspace:GetServerTimeNow() seconds.
export type RunState = {
	active: boolean,
	seed: number, -- every roll in the run comes from here (see Logic/Rng)
	level: number, -- the nail being driven, from 1
	material: string, -- its material id
	luckBonus: number, -- luck added by lucky perfects
	depth: number, -- 0..1 of the current nail
	bend: number, -- -1..1; |bend| >= 1 snaps the nail
	comboFill: number, -- bar fill (0..1) recorded at comboTime
	comboTime: number, -- drain starts comboGrace seconds after this
	comboCount: number, -- consecutive clean hits
	comboGrace: number, -- seconds the bar holds after a strike (from the hammer)
	comboDrain: number, -- fill drained per second after that (from the hammer)
	swayStart: number, -- hammer starts swinging here; no strikes before
	swayPeriod: number, -- current period: the nail's, shortened by the combo streak
	swaySlowAt: number, -- when the combo runs dry and the sway returns to base speed (0: already base)
	lastStrike: number,
	pausedAt: number, -- when the run was paused (0: running); its clock stands still from then
	nailStrikes: number, -- strikes taken on the current nail
	nailOffs: number, -- off-centre hits on the current nail (Config.OFF_SNAP of them snap it)
	totalDepth: number, -- mm driven this run
	nailsDriven: number,
	coinsEarned: number, -- fractional; profile gets the whole part
	found: { string }, -- material ids broken this run, in order
	revives: number, -- revives left
	doubleTapAt: number, -- the next double tap is ready from here (0: none)
	frenzyUntil: number, -- a frenzy lasts until here
	boss: BossState?,
	seq: number, -- accepted strike counter
	upcoming: { string }, -- the next nails' materials, next first, rolled ahead (Config.MATERIAL_QUEUE)
	boost: { string }, -- materials this run's rolls make twice as likely (the boosted recipe's, as it started)
	rank: number?, -- the run's hammer's own rarity (1 in rank): nails past it sway faster
}

export type StrikeOutcome = {
	quality: Quality,
	hammerX: number, -- hammer position at the strike (sway units)
	offset: number, -- hammer position minus the struck nail's head (sway units)
	strength: number,
	depthGained: number,
	bendDelta: number,
	coins: number,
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
	snapped: boolean, -- the run ended on this strike (a snap or a nail torn out)
	offs: number, -- off-centre hits on the struck nail so far, this one included
}

-- Server -> client payloads
export type RunUpdate = {
	state: RunState,
	outcome: StrikeOutcome?,
	clientSeq: number?, -- echo of the client's strike counter for reconciliation
}

export type RunSummary = {
	totalDepth: number,
	nailsDriven: number,
	level: number,
	coinsEarned: number,
	newBest: boolean,
	snapped: boolean, -- false when the player ended the run themselves
	tornOut: boolean, -- a boss pulled the nail out
	gathered: { [string]: number }, -- material id -> copies the run put in the stash
	craftable: { string }, -- hammers the run made craftable (template ids, rarest first)
}

-- Training news for the player who's training. Sent when training starts or
-- stops, and after every blow (with the EXP that blow gave).
export type TrainingUpdate = {
	training: boolean,
	hammer: string?, -- the id of the hammer training (the equipped one)
	level: number, -- its level now
	exp: number, -- its EXP into that level
	gain: number?, -- set after a blow: EXP it just gave
	levelsUp: number?, -- set after a blow: levels it just rose (0 most blows)
}

return {}
