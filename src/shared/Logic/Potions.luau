--!strict
-- Potions (Config.POTIONS): drinking one, what the ones working add up to
-- and what each says. Pure: the server decides with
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

type PotionDef = Types.PotionDef
type ActivePotion = Types.ActivePotion
type Boosts = Types.Boosts

local Potions = {}

-- The potions of each tier the market gives, in catalogue order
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

-- How often the market draws a potion against the others of its tier:
-- its kind's `market` (Luck's is low), 1 for the rest.
function Potions.weight(potion: PotionDef): number
	local kind = Config.POTION_KIND_BY_ID[potion.kind]
	return (kind and kind.market) or 1
end

-- A potion of `tier` for a draw u in [0, 1], each by its weight
-- (Potions.weight). Nil for a tier with none.
function Potions.pick(tier: number, u: number): PotionDef?
	local list = Potions.ofTier(tier)
	local total = 0
	for _, potion in list do
		total += Potions.weight(potion)
	end
	local at = u * total
	for _, potion in list do
		at -= Potions.weight(potion)
		if at < 0 then
			return potion
		end
	end
	return list[#list]
end

-- Only from the Daily Wheel: never in the market.
function Potions.wheelOnly(potion: PotionDef): boolean
	local kind = Config.POTION_KIND_BY_ID[potion.kind]
	return kind ~= nil and kind.wheelOnly == true
end

-- Whether this kind's time runs on while its player is away (a Blessing).
function Potions.realTime(kind: string): boolean
	local def = Config.POTION_KIND_BY_ID[kind]
	return def ~= nil and def.realTime == true
end

-- The most seconds a potion's time may run to when topped up: the cap
-- (`minutes`, more with the Potion Shelf; Config.POTION_MAX_MINUTES if not
-- given), or twice its own time if that's longer (a Blessing lasts 12
-- hours). `longer`: Potions.longer.
function Potions.cap(
	potion: PotionDef,
	passes: { [string]: boolean }?,
	minutes: number?,
	longer: number?
): number
	local cap = math.max(Config.POTION_MAX_MINUTES, minutes or 0)
	return math.max(cap * 60, 2 * Potions.seconds(potion, passes, longer))
end

-- Seconds a timed potion works for (longer with the Long Brews pass, and
-- `longer` times that while an Hourglass works: Potions.longer).
function Potions.seconds(potion: PotionDef, passes: { [string]: boolean }?, longer: number?): number
	local mult = if passes and passes.brew then Config.PASS_BREW else 1
	return potion.minutes * 60 * mult * (longer or 1)
end

-- How many times as long a potion of `kind` drunk now would last: more
-- while an Hourglass Potion works, except for another Hourglass.
function Potions.longer(active: { [string]: ActivePotion }?, now: number, kind: string): number
	local glass = if active and kind ~= "hourglass"
		then Potions.working(active, "hourglass", now)
		else nil
	local potion = if glass then Config.POTION_BY_ID[`hourglass{glass.tier}`] else nil
	return if potion then potion.strength else 1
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
-- tiers differ only in time, as do Sledge's): the rarer
-- tier is kept. A stronger tier takes over: the weaker one's time left is
-- kept at what it's worth in the stronger one's coins (so a pile of cheap
-- potions can't become an hour of a dear one). False and why when it can't be:
-- "stronger" (a stronger one of its kind is working) or "full" (its time
-- would run past its cap, Potions.cap).
function Potions.drink(
	active: { [string]: ActivePotion },
	potion: PotionDef,
	now: number,
	passes: { [string]: boolean }?,
	minutes: number?
): (boolean, string?)
	local longer = Potions.longer(active, now, potion.kind)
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
	local ends = from + Potions.seconds(potion, passes, longer)
	if ends - now > Potions.cap(potion, passes, minutes, longer) + 1e-6 then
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
	reach = "reach",
	sledge = "sledge",
	blessing = "blessing",
	elixir = "elixir",
	clockwork = "clockwork",
	mirror = "mirror",
	treasure = "treasure",
	merchant = "discount",
	phoenix = "phoenix",
	quicksilver = "quicksilver",
	token = "tokens",
	tide = "tide",
	comet = "comet",
	-- hourglass: Potions.longer, when one is drunk
}

-- Nothing working and no passes.
function Potions.none(): Boosts
	return {
		luck = 1,
		power = 1,
		coins = 1,
		haste = 1,
		twin = 0,
		reach = 1,
		sledge = 0,
		blessing = 1,
		elixir = 1,
		clockwork = 1,
		mirror = 0,
		treasure = 0,
		discount = 0,
		phoenix = 0,
		quicksilver = 0,
		tokens = 1,
		tide = 1,
		comet = 1,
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

-- Whether a nail just snapped comes back, for a draw u in [0, 1] (the
-- Phoenix Potion).
function Potions.saves(boosts: Boosts, u: number): boolean
	return u < boosts.phoenix
end

-- "4:05" for seconds left; "23:59:59" from an hour up.
function Potions.clock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	if s >= 3600 then
		return string.format("%d:%02d:%02d", s // 3600, (s // 60) % 60, s % 60)
	end
	return string.format("%d:%02d", s // 60, s % 60)
end

-- The same under a potion's chip, where "2:30:00" would run into the next
-- chip's: "4:05", and "2h30" from an hour up.
function Potions.chipClock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	if s >= 3600 then
		return string.format("%dh%02d", s // 3600, (s // 60) % 60)
	end
	return Potions.clock(s)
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

-- A chance as a percentage: "50%", "12.5%".
local function percent(share: number): string
	local text = string.gsub(string.format("%.1f", share * 100), "%.0$", "")
	return `{text}%`
end

-- What a timed potion does, without its time: "x1.5 luck", "Hammer moves
-- x1.25 faster" (an active potion's chip says the time left instead).
function Potions.effect(potion: PotionDef): string
	local s = potion.strength
	local kind = potion.kind
	if kind == "luck" then
		return `x{s} luck`
	elseif kind == "power" then
		return `x{s} power`
	elseif kind == "midas" then
		return `x{s} coins`
	elseif kind == "haste" then
		return `Hammer moves x{s} faster`
	elseif kind == "twin" then
		return `{percent(s)} chance to duplicate materials`
	elseif kind == "reach" then
		local how = if s == 2 then "doubled" else `x{s}`
		return `AUTO rarity threshold {how}`
	elseif kind == "sledge" then
		return "AUTO breaks materials in one hit"
	elseif kind == "blessing" then
		return `Final luck x{s}`
	elseif kind == "elixir" then
		return `x{s} luck and power`
	elseif kind == "clockwork" then
		return `AUTO rarity threshold {if s == 3 then "tripled" else `x{s}`}`
	elseif kind == "treasure" then
		return `1 in {s} slabs pays x{s} coins`
	elseif kind == "merchant" then
		return `Market potions cost {if s == 0.5 then "half" else `{percent(s)} less`}`
	elseif kind == "mirror" then
		return "Every material comes twice"
	elseif kind == "hourglass" then
		return `Potions you drink last {if s == 2 then "twice" else `x{s}`} as long`
	elseif kind == "phoenix" then
		return `{if s == 0.5 then "Half" else percent(s)} of the nails you snap come back`
	elseif kind == "quicksilver" then
		return "Your hits bring the next slab at once"
	elseif kind == "token" then
		return `Augment Tokens count {if s == 2 then "twice" else `x{s}`}`
	elseif kind == "tide" then
		return if s == 2
			then "Each slab is rolled at half your luck or double"
			else `Each slab is rolled at 1/{s} of your luck or x{s}`
	elseif kind == "comet" then
		return `Every {Config.COMET_EVERY}th slab is rolled at x{s} luck`
	end
	return ""
end

-- What a potion does, in a line, in the words of the request ("For auto
-- reach: AUTO rarity threshold doubled for x min / For midas: x coins for
-- y min. / Haste: Hammer moves x faster for y min. / Twin finds: x chance
-- to duplicate materials for y min / ... / Sledge: AUTO breaks materials
-- in one hit for x min / Legendary Elixir: x1.5 luck and power for y min /
-- ... / For blessing: Final luck x for y."). Each ends with a
-- full stop: the pages add "Working · 1:02" and the like after it.
-- `longer`: Potions.longer.
function Potions.describe(
	potion: PotionDef,
	passes: { [string]: boolean }?,
	longer: number?
): string
	local effect = Potions.effect(potion)
	if effect == "" then
		return ""
	end
	return `{effect} for {span(Potions.seconds(potion, passes, longer) / 60)}.`
end

-- What a potion does in a few words, for a list row: "x2 luck · 5 min".
function Potions.brief(potion: PotionDef, passes: { [string]: boolean }?): string
	local s = potion.strength
	local kind = potion.kind
	local time = span(Potions.seconds(potion, passes) / 60)
	local what: string
	if kind == "luck" or kind == "power" then
		what = `x{s} {kind}`
	elseif kind == "midas" then
		what = `x{s} coins`
	elseif kind == "haste" then
		what = `x{s} faster`
	elseif kind == "twin" then
		what = `{percent(s)} duplicates`
	elseif kind == "reach" or kind == "clockwork" then
		what = `x{s} AUTO threshold`
	elseif kind == "sledge" then
		what = "AUTO one-shots"
	elseif kind == "blessing" then
		what = `x{s} final luck`
	elseif kind == "elixir" then
		what = `x{s} luck+power`
	elseif kind == "treasure" then
		what = `1 in {s} pays x{s}`
	elseif kind == "merchant" then
		what = `Market {percent(s)} off`
	elseif kind == "mirror" then
		what = "Materials x2"
	elseif kind == "hourglass" then
		what = `Potions last x{s}`
	elseif kind == "phoenix" then
		what = `Saves {percent(s)} of nails`
	elseif kind == "quicksilver" then
		what = "No wait for slabs"
	elseif kind == "token" then
		what = `Augment Tokens x{s}`
	elseif kind == "tide" then
		what = `Luck x{1 / s} or x{s}`
	elseif kind == "comet" then
		what = `1 in {Config.COMET_EVERY} at x{s} luck`
	else
		what = kind
	end
	return `{what} · {time}`
end

return Potions
