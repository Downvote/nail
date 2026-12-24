--!strict
-- What the bench plays with. A built hammer's power (its head's) makes every
-- strike drive further, and its control (its handle's) widens the timing
-- windows, which nails rarer than its handle narrow again (Logic/Run); a
-- material's own hammer has no control of its own, and its power widens
-- them instead, with diminishing returns. Pure: the server builds
-- bench stats with these, and the client shows the same numbers and
-- predicts strikes with the same stats.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Hammers = require(script.Parent.Hammers)
local Potions = require(script.Parent.Potions)
local Parts = require(script.Parent.Parts)
local Pity = require(script.Parent.Pity)
local Season = require(script.Parent.Season)
local Upgrades = require(script.Parent.Upgrades)
local Augments = require(script.Parent.Augments)

type HammerData = Types.HammerData
type HammerTemplate = Types.HammerTemplate
type RunStats = Types.RunStats
type Boosts = Types.Boosts
type Profile = Types.Profile
type Perks = Types.Perks

local Stats = {}

local function clean(power: number?): number
	local p = power or 0
	if p ~= p or p < 0 or p == math.huge then
		return 0
	end
	return p
end

-- Strike multiplier from power: x1 at none, growing with its square root
-- (100 is x1.5, 400 x2, 10,000 x6).
function Stats.multiplier(power: number?): number
	return 1 + Config.POWER_MULT_SCALE * math.sqrt(clean(power))
end

-- Timing window multiplier from power: x1 at none, a quarter wider for
-- every tenfold, up to WINDOW_MAX.
function Stats.window(power: number?): number
	return math.min(Config.WINDOW_MAX, 1 + Config.WINDOW_SCALE * math.log10(1 + clean(power) / 10))
end

-- What the bench plays with a hammer of this template: its power folded
-- into strike and window.
function Stats.forTemplate(template: HammerTemplate): RunStats
	return Stats.withPower(template, template.stats.power)
end

-- What the bench plays with an owned hammer, with the potions working
-- and the passes owned (Logic/Potions.boosts) and the workshop upgrades
-- bought (Logic/Upgrades.perks), if any.
function Stats.forHammer(data: HammerData, boosts: Boosts?, perks: Perks?): RunStats
	local template = Hammers.template(data)
	return Stats.withPower(template, template.stats.power, boosts, perks)
end

-- A profile's perks (Logic/Upgrades.perks).
function Stats.perks(profile: Profile): Perks
	return Upgrades.perks(profile)
end

-- `stats` with an augment equipped (Config.AUGMENTS; nil: as they are).
-- What it does strike by strike is Logic/Run's; here AUTO reaches further:
-- Long Arm's x1.5 adds to an Auto Reach potion's x2 (x2.5 with both), and
-- with Destiny it takes everything.
function Stats.withAugment(stats: RunStats, id: string?): RunStats
	local def = Augments.get(id)
	if not def then
		return stats
	end
	local effect = def.effect
	stats.augment = def.id
	if effect.reach then
		stats.autoCapMult = (stats.autoCapMult or 1) + effect.reach - 1
	end
	stats.autoAll = effect.autoAll
	return stats
end

-- What the bench plays with for a profile at server time `now`: its
-- hammer, with its potions, passes, upgrades and augment, and Snow Tokens
-- among the slabs while it is Christmas.
function Stats.forProfile(profile: Profile, now: number): RunStats
	local worn = Augments.equipped(profile)
	local stats = Stats.withAugment(
		Stats.forHammer(
			Hammers.equipped(profile),
			Potions.boosts(profile.active, now, profile.passes),
			Stats.perks(profile)
		),
		if worn then worn.id else nil
	)
	stats.snow = if Season.christmas(now) then true else nil
	return stats
end

-- The same with no potions working (only the passes and upgrades): what
-- the bench works with while its player is away (Logic/Offline).
function Stats.idle(profile: Profile, now: number): RunStats
	return Stats.forHammer(
		Hammers.equipped(profile),
		Potions.boosts({}, now, profile.passes),
		Stats.perks(profile)
	)
end

-- The same with the hammer's power given outright (tests, previews).
-- Boosts multiply power before it becomes strike, and luck after. A Wheel
-- Elixir multiplies luck and power over a Luck or Power potion, and a
-- Blessing multiplies the luck all that comes to (the final luck), as do
-- the workshop's luck shrines.
function Stats.withPower(
	template: HammerTemplate,
	power: number,
	boosts: Boosts?,
	perks: Perks?
): RunStats
	local stats = template.stats
	local b = boosts or Potions.none()
	local p = perks or Upgrades.none()
	local elixir = math.max(1, b.elixir or 1)
	local total = clean(power) * math.max(1, b.power) * elixir
	local base = clean(power)
	-- past what a number holds (the loops), strike from power's decades
	local strike = Stats.multiplier(total)
	local strikeDecades: number? = nil
	if power == math.huge or total == math.huge then
		local powerDecades = if power == math.huge
			then stats.powerDecades or math.huge
			else Config.decades(base)
		local totalDecades = powerDecades + math.log10(math.max(1, b.power)) + math.log10(elixir)
		strikeDecades = Config.log10OnePlus(math.log10(Config.POWER_MULT_SCALE) + totalDecades / 2)
		strike = 10 ^ (strikeDecades :: number)
	end
	local window = if stats.control then math.max(1, stats.control) else Stats.window(base)
	-- a Clockwork Potion adds to an Auto Reach potion's: x3 alone, x2 and
	-- it x4 (Stats.withAugment adds Long Arm's the same way)
	local reach = math.max(1, b.reach or 1) + math.max(1, b.clockwork or 1) - 1
	local tide, comet = b.tide or 1, b.comet or 1
	-- pity goes by the socket and the luck it gives on its own (potions
	-- make a dry spell less likely, not shorter)
	local parts = template.parts
	local socket = if parts then Parts.parse(parts.socket) else nil
	local socketChance = if socket then socket.chance else nil
	local socketDecades = if socket and socket.chance == math.huge then socket.decades else nil
	local pityLimit = if socketChance
		then Pity.limit(socketChance, math.max(1, stats.luck), socketDecades, stats.luckDecades)
		else nil
	-- the Lucky Horseshoe: pity comes after a share of the nails
	if pityLimit and p.pity < 1 then
		pityLimit = math.max(2, math.ceil(pityLimit * math.max(0.05, p.pity) - 1e-9))
	end
	local luck = math.max(1, stats.luck)
		* math.max(1, b.luck)
		* elixir
		* math.max(1, b.blessing or 1)
		* math.max(1, p.luck)
	local rank = math.max(1, template.rank or template.chance)
	local handleRank = math.max(1, template.handleRank or template.rank or template.chance)
	local rankDecades = template.rankDecades or template.decades
	return {
		strike = strike,
		window = window,
		luck = luck,
		rank = rank,
		handleRank = handleRank,
		-- past what a number holds (the loops): how big those are
		strikeDecades = strikeDecades,
		luckDecades = if luck == math.huge
			then Config.decadesOr(math.max(1, stats.luck), stats.luckDecades) + math.log10(
				math.max(1, b.luck)
			) + math.log10(elixir) + math.log10(math.max(1, b.blessing or 1)) + math.log10(
				math.max(1, p.luck)
			)
			else nil,
		rankDecades = if rank == math.huge then rankDecades else nil,
		handleDecades = if handleRank == math.huge
			then template.handleDecades or rankDecades
			else nil,
		socketDecades = socketDecades,
		comboGain = math.max(0, stats.comboGain),
		-- a Mirror Potion: every one of them
		doubleFind = if (b.mirror or 0) > 0 then 1 else math.clamp(b.twin + p.twin, 0, 1),
		swayMult = if b.haste > 1 then b.haste else nil,
		autoCapMult = if reach > 1 then reach else nil,
		autoOneShot = if b.sledge > 0 then true else nil,
		quickHits = if (b.quicksilver or 0) > 0 then true else nil,
		tide = if tide > 1 then tide else nil,
		comet = if comet > 1 then comet else nil,
		socket = socketChance,
		pityLimit = pityLimit,
		oneBlow = if p.oneBlow then true else nil,
		quickSwap = if p.quickSwap then true else nil,
		autoSocket = if p.autoSocket then true else nil,
	}
end

return Stats
