--!strict
-- Potions (Config.POTIONS): drinking one, what the ones working add up to,
-- Fortune's luck, and opening a potion pack. Pure: the server decides with
-- these, and the client shows (and predicts the bench with) the same.
--
-- A timed potion works for its minutes from when it is drunk, and only
-- while you play (Systems/Shop moves the clocks on past the time you were
-- away). Each kind works at one tier at a time: drinking the same tier
-- again (or one as strong: an Auto Reach potion's tiers differ only in
-- time) adds its time, a stronger one takes over (keeping the time left),
-- and a weaker one is refused while a stronger one works. Different kinds
-- all work together. A Blessing (from the Daily Wheel) runs on real time,
-- whether you play or not (`realTime`).

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Materials = require(script.Parent.Materials)

type PotionDef = Types.PotionDef
type PackDef = Types.PackDef
type ActivePotion = Types.ActivePotion
type Boosts = Types.Boosts

local Potions = {}

-- The potions of each tier the market and packs give, in catalogue order
-- (not the Daily Wheel's own).
local BY_TIER: { [number]: { PotionDef } } = {}
for _, potion in Config.POTIONS do
	local kind = Config.POTION_KIND_BY_ID[potion.kind]
	if kind and kind.wheelOnly then
		continue
	end
	local list = BY_TIER[potion.tier]
	if not list then
		list = {}
		BY_TIER[potion.tier] = list
	end
	table.insert(list, potion)
end

function Potions.get(id: unknown): PotionDef?
	if type(id) ~= "string" or #id > 32 then
		return nil
	end
	return Config.POTION_BY_ID[id]
end

function Potions.ofTier(tier: number): { PotionDef }
	return BY_TIER[tier] or {}
end

-- How often the market (`where` "market") or a potion pack ("pack") draws
-- a potion against the others of its tier: its kind's `market` or `pack`
-- (Luck's are low), 1 for the rest.
function Potions.weight(potion: PotionDef, where: "market" | "pack"): number
	local kind = Config.POTION_KIND_BY_ID[potion.kind]
	local w = if not kind then nil elseif where == "market" then kind.market else kind.pack
	return w or 1
end

-- A potion of `tier` for a draw u in [0, 1], each by its weight for
-- `where` (Potions.weight). Nil for a tier with none.
function Potions.pick(tier: number, u: number, where: "market" | "pack"): PotionDef?
	local list = Potions.ofTier(tier)
	local total = 0
	for _, potion in list do
		total += Potions.weight(potion, where)
	end
	local at = u * total
	for _, potion in list do
		at -= Potions.weight(potion, where)
		if at < 0 then
			return potion
		end
	end
	return list[#list]
end

-- Only from the Daily Wheel: never in the market or a pack.
function Potions.wheelOnly(potion: PotionDef): boolean
	local kind = Config.POTION_KIND_BY_ID[potion.kind]
	return kind ~= nil and kind.wheelOnly == true
end

-- Whether this kind's time runs on while its player is away (a Blessing).
function Potions.realTime(kind: string): boolean
	local def = Config.POTION_KIND_BY_ID[kind]
	return def ~= nil and def.realTime == true
end

-- The most seconds a potion's time may run to when topped up: the cap, or
-- twice its own time if that's longer (a Blessing lasts 12 hours).
function Potions.cap(potion: PotionDef, passes: { [string]: boolean }?): number
	return math.max(Config.POTION_MAX_MINUTES * 60, 2 * Potions.seconds(potion, passes))
end

-- Fortune and Instant Drive work the moment they're drunk.
function Potions.atOnce(potion: PotionDef): boolean
	return Config.POTION_AT_ONCE[potion.kind] == true
end

-- Seconds a timed potion works for (longer with the Long Brews pass).
function Potions.seconds(potion: PotionDef, passes: { [string]: boolean }?): number
	local mult = if passes and passes.brew then Config.PASS_BREW else 1
	return potion.minutes * 60 * mult
end

-- The potion of this kind working at `now`, if one is.
function Potions.working(
	active: { [string]: ActivePotion },
	kind: string,
	now: number
): ActivePotion?
	local entry = active[kind]
	if entry and entry.ends > now then
		return entry
	end
	return nil
end

-- What a potion's working time is worth, in coins a second.
local function worth(potion: PotionDef): number
	return potion.price / math.max(1, potion.minutes * 60)
end

-- Drinks a timed potion into `active`. The same kind and tier adds its
-- time, and so does one as strong at another tier (an Auto Reach potion's
-- tiers differ only in time, as do Steady Hand's and Sledge's): the rarer
-- tier is kept. A stronger tier takes over: the weaker one's time left is
-- kept at what it's worth in the stronger one's coins (so a pile of cheap
-- potions can't become an hour of a dear one). False and why when it can't be:
-- "atOnce" (not a timed one), "stronger" (a stronger one of its kind is
-- working) or "full" (its time would run past its cap, Potions.cap).
function Potions.drink(
	active: { [string]: ActivePotion },
	potion: PotionDef,
	now: number,
	passes: { [string]: boolean }?
): (boolean, string?)
	if Potions.atOnce(potion) then
		return false, "atOnce"
	end
	local current = Potions.working(active, potion.kind, now)
	local held = if current then Config.POTION_BY_ID[`{potion.kind}{current.tier}`] else nil
	local tier = potion.tier
	local from = now
	if current and (current.tier == potion.tier or (held and held.strength == potion.strength)) then
		from = current.ends
		tier = math.max(current.tier, potion.tier)
	elseif current and current.tier > potion.tier then
		return false, "stronger"
	elseif current then
		local kept = if held then (current.ends - now) * worth(held) / worth(potion) else 0
		from = now + kept
	end
	local ends = from + Potions.seconds(potion, passes)
	if ends - now > Potions.cap(potion, passes) + 1e-6 then
		return false, "full"
	end
	active[potion.kind] = { tier = tier, ends = ends }
	return true, nil
end

-- Forgets the potions that have stopped working; true if any had.
function Potions.prune(active: { [string]: ActivePotion }, now: number): boolean
	local changed = false
	for kind, entry in active do
		if entry.ends <= now then
			active[kind] = nil
			changed = true
		end
	end
	return changed
end

-- The boost each timed kind sets.
local FIELD: { [string]: string } = {
	luck = "luck",
	power = "power",
	midas = "coins",
	haste = "haste",
	twin = "twin",
	steady = "steady",
	overdrive = "overdrive",
	reach = "reach",
	sledge = "sledge",
	blessing = "blessing",
	elixir = "elixir",
}

-- Nothing working and no passes.
function Potions.none(): Boosts
	return {
		luck = 1,
		power = 1,
		coins = 1,
		haste = 1,
		twin = 0,
		steady = 0,
		overdrive = 1,
		reach = 1,
		sledge = 0,
		blessing = 1,
		elixir = 1,
	}
end

-- What the potions working at `now` and the passes owned add up to.
function Potions.boosts(
	active: { [string]: ActivePotion }?,
	now: number,
	passes: { [string]: boolean }?
): Boosts
	local boosts = Potions.none()
	if active then
		for kind, entry in active do
			local field = FIELD[kind]
			if entry.ends > now and field then
				local potion = Config.POTION_BY_ID[`{kind}{entry.tier}`]
				if potion then
					(boosts :: any)[field] = potion.strength
				end
			end
		end
	end
	if passes then
		if passes.money then
			boosts.coins *= Config.PASS_MONEY
		end
		if passes.vip then
			boosts.luck *= Config.PASS_VIP_LUCK
		end
	end
	return boosts
end

-- The luck Fortune rolls its materials with: a roll with luck L finds a
-- material at least as rare as 1 in C with a chance of L / C
-- (Materials.roll), so this finds one rarer than the socket's material a
-- `share` of the time. With nothing rarer in play, the socket's own rarity.
function Potions.fortuneLuck(socketChance: number, share: number): number
	local above = Materials.nextRarer(socketChance)
	return share * (if above then above.chance else math.max(1, socketChance))
end

-- The chance a pack gives a potion of each tier.
function Potions.packOdds(pack: PackDef): { number }
	local total = 0
	for _, w in pack.weights do
		total += w
	end
	local odds = {}
	for i, w in pack.weights do
		odds[i] = if total > 0 then w / total else 0
	end
	return odds
end

-- What a pack gives for two draws in [0, 1): its tier by the pack's
-- weights from the first, its kind among that tier's by their weights
-- (Potions.pick) from the second.
function Potions.fromPack(pack: PackDef, u1: number, u2: number): PotionDef
	local odds = Potions.packOdds(pack)
	local tier = 1
	local acc = 0
	for i, p in odds do
		if p > 0 then
			tier = i
			acc += p
			if u1 < acc then
				break
			end
		end
	end
	return Potions.pick(tier, u2, "pack") :: PotionDef
end

-- "4:05" for seconds left; "23:59:59" from an hour up.
function Potions.clock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	if s >= 3600 then
		return string.format("%d:%02d:%02d", s // 3600, (s // 60) % 60, s % 60)
	end
	return string.format("%d:%02d", s // 60, s % 60)
end

-- A potion's time in words: "5 min", "7.5 min", "3.75 min", "2 h", "12 h".
local function span(minutes: number): string
	if minutes >= 60 then
		local hours = minutes / 60
		return if hours == math.floor(hours) then `{hours} h` else string.format("%.1f h", hours)
	end
	if minutes == math.floor(minutes) then
		return `{minutes} min`
	end
	-- to the quarter minute the halved times come to: "2.5 min", "2.25 min"
	local text = string.gsub(string.format("%.2f", minutes), "0+$", "")
	return `{text} min`
end

-- What a potion does, in a line.
function Potions.describe(potion: PotionDef, passes: { [string]: boolean }?): string
	local s = potion.strength
	local time = span(Potions.seconds(potion, passes) / 60)
	local kind = potion.kind
	local function times(x: number): string
		return `x{x}`
	end
	if kind == "luck" then
		return `{times(s)} luck for {time}.`
	elseif kind == "power" then
		return `{times(s)} power for {time}.`
	elseif kind == "midas" then
		return `{times(s)} coins from every break for {time}.`
	elseif kind == "haste" then
		return `The hammer swings {times(s)} as fast for {time}.`
	elseif kind == "twin" then
		return `A {math.floor(s * 100 + 0.5)}% chance each find comes twice, for {time}.`
	elseif kind == "steady" then
		return `No nail snaps, for {time}.`
	elseif kind == "overdrive" or kind == "reach" then
		return `AUTO hammers materials {times(s)} as rare, for {time}.`
	elseif kind == "sledge" then
		return `Every AUTO strike drives its nail in one, for {time}.`
	elseif kind == "blessing" then
		return `{times(s)} to your final luck for {time}, even while you're away.`
	elseif kind == "elixir" then
		return `{times(s)} luck and {times(s)} power on top of your other potions, for {time}.`
	elseif kind == "fortune" then
		local n = potion.minutes
		local what = if n == 1 then "The next material is" else `The next {n} materials are`
		local often = if s >= 0.9
			then "almost always"
			elseif s >= 0.4 then "about half the time"
			else "now and then"
		return `{what} rarer than your socket's, {often}.`
	elseif kind == "instant" then
		local n = math.max(1, math.floor(s))
		return if n == 1
			then "Drives the nail on the bench home at once."
			else `Drives the nail on the bench and the next {n - 1} home at once.`
	end
	return ""
end

-- What a potion does in a few words, for a list row: "x2 luck · 5 min",
-- "next 3 nails", "drives 1 nail".
function Potions.brief(potion: PotionDef, passes: { [string]: boolean }?): string
	local s = potion.strength
	local kind = potion.kind
	if kind == "fortune" then
		local n = potion.minutes
		return `next {n} nail{if n == 1 then "" else "s"} rarer`
	elseif kind == "instant" then
		local n = math.max(1, math.floor(s))
		return `drives {n} nail{if n == 1 then "" else "s"}`
	end
	local time = span(Potions.seconds(potion, passes) / 60)
	local what: string
	if kind == "luck" or kind == "power" then
		what = `x{s} {kind}`
	elseif kind == "midas" then
		what = `x{s} coins`
	elseif kind == "haste" then
		what = `x{s} speed`
	elseif kind == "twin" then
		what = `{math.floor(s * 100 + 0.5)}% twin finds`
	elseif kind == "steady" then
		what = "no snaps"
	elseif kind == "overdrive" or kind == "reach" then
		what = `x{s} AUTO reach`
	elseif kind == "sledge" then
		what = "AUTO one-shots"
	elseif kind == "blessing" then
		what = `x{s} final luck`
	elseif kind == "elixir" then
		what = `x{s} luck+power`
	else
		what = kind
	end
	return `{what} · {time}`
end

return Potions
