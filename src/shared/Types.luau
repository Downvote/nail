--!strict
-- Shared type definitions. Anything that crosses the client/server boundary
-- (remote payloads, the saved profile, run state) is described here so both
-- sides agree on its shape.

export type Quality = "Perfect" | "Good" | "Off" | "Miss"

-- Multipliers a hammer applies to a strike. 1 = baseline.
export type HammerStats = {
	power: number, -- how far each strike drives the nail
	size: number, -- widens the perfect / good windows (bigger hammer face)
	speed: number, -- shortens the recovery between strikes
	combo: number, -- multiplies the strength bonus from the combo bar
	stability: number, -- resists bending on misaligned strikes
	coins: number, -- multiplies coins earned
}

export type StatMods = {
	power: number?,
	size: number?,
	speed: number?,
	combo: number?,
	stability: number?,
	coins: number?,
}

export type RarityDef = {
	id: string,
	order: number,
	color: string,
	scrapValue: number,
}

export type HammerTemplate = {
	id: string,
	name: string,
	description: string,
	rarity: string,
	stats: HammerStats,
	headColor: string,
	handleColor: string,
	headMaterial: string,
}

export type MutationDef = {
	id: string,
	name: string,
	description: string,
	color: string,
	weight: number,
	mods: StatMods,
}

export type ChestDef = {
	id: string,
	name: string,
	order: number,
	color: string,
	price: number,
	-- rarity id -> relative weight
	rarityWeights: { [string]: number },
	-- chance of 1st, 2nd, 3rd... mutation; each needs the previous one to hit
	mutationChances: { number },
}

export type Milestone = {
	depth: number, -- 0..1 of the nail
	chest: string, -- ChestDef id
}

export type ImpactKind = "wood" | "stone" | "metal" | "crystal"

export type MaterialDef = {
	id: string,
	name: string,
	description: string,
	hardness: number, -- divides depth per strike
	swayPeriod: number, -- seconds for a full left-right-left sway
	windowMult: number, -- scales the perfect / good windows (lower = harder)
	bendFactor: number, -- scales bending from misaligned strikes
	coinsPerMm: number,
	robloxMaterial: string, -- Enum.Material name for the block
	color: string, -- hex
	impact: ImpactKind, -- what a stray blow knocks off it
	milestones: { Milestone },
}

-- One owned hammer. Stats are derived from template + mutations, never stored.
export type HammerData = {
	id: string,
	template: string,
	mutations: { string },
}

export type Profile = {
	version: number,
	coins: number,
	hammers: { HammerData },
	equipped: string,
	chests: { [string]: number },
	nextHammerId: number,
	bestDepth: number, -- mm, best single run
	bestMaterial: number, -- furthest material index reached
	totalNails: number,
	runs: number,
	power: number, -- trained power: makes every strike in a run stronger (see Logic/Training)
	autoSell: boolean, -- sell plain copies of kinds you own as chests open (see Logic/Selling)
	found: { [string]: boolean }, -- every template id ever obtained; selling never shrinks it
}

-- Authoritative on the server; the client keeps a predicted copy.
-- All times are workspace:GetServerTimeNow() seconds.
export type RunState = {
	active: boolean,
	materialIndex: number, -- 1-based; past the last material the run goes endless
	depth: number, -- 0..1 of the current nail
	bend: number, -- -1..1; |bend| >= 1 snaps the nail
	comboFill: number, -- bar fill (0..1) recorded at comboTime
	comboTime: number, -- drain starts COMBO_GRACE seconds after this
	comboCount: number, -- consecutive clean hits
	comboGrace: number, -- seconds the bar holds after a strike (from the hammer)
	comboDrain: number, -- fill drained per second after that (from the hammer)
	swayStart: number, -- hammer starts swinging here; no strikes before
	swayPeriod: number, -- current period: the material's, shortened by the combo streak
	swaySlowAt: number, -- when the combo runs dry and the sway returns to base speed (0: already base)
	lastStrike: number,
	pausedAt: number, -- when the run was paused (0: running); its clock stands still from then
	nailStrikes: number, -- strikes taken on the current nail
	milestonesHit: number, -- milestones claimed on the current nail
	totalDepth: number, -- mm driven this run
	nailsDriven: number,
	coinsEarned: number, -- fractional; profile gets the whole part
	chestsEarned: { string },
	seq: number, -- accepted strike counter
}

export type StrikeOutcome = {
	quality: Quality,
	hammerX: number, -- hammer position at the strike (sway units)
	offset: number, -- hammer position minus nail head position (sway units)
	strength: number,
	depthGained: number,
	bendDelta: number,
	coins: number,
	chests: { string },
	nailCompleted: boolean,
	nailsDriven: number, -- nails this strike finished (more than 1 when it broke through)
	brokeThrough: boolean, -- a first strike that went straight through (see Run.breaksThrough)
	snapped: boolean,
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
	materialIndex: number,
	coinsEarned: number,
	chestsEarned: { string },
	newBest: boolean,
	snapped: boolean, -- false when the player ended the run themselves
	hammersFound: { ChestReveal }, -- the run's chests, opened when it ended
	chestsKept: number, -- chests that didn't fit on a full hammer rack
}

export type ChestReveal = {
	chest: string,
	-- The hammer as rolled. A sold one never joined the rack: its id is a
	-- placeholder that matches nothing in the profile.
	hammer: HammerData,
	sold: number?, -- set when it was sold on sight as a duplicate: the coins it brought
}

-- Training news for the player who's training. Sent when training starts or
-- stops, and after every blow (with the power that blow earned).
export type TrainingUpdate = {
	training: boolean,
	power: number, -- the player's trained power now
	gain: number?, -- set after a blow: power it just earned
}

return {}
