--!strict
-- Augments (Config.AUGMENTS): exchanging tokens for one, equipping one, and
-- what the one equipped does. Pure: the server decides with these, and the
-- client shows the same prices and predicts the bench with the same
-- effects (Logic/Stats, Logic/Run).
--
-- Tokens come from the bench (Config.TOKENS). An augment is exchanged for
-- once and kept for good; one is worn at a time and can be changed freely,
-- but it starts working with the next slab (RunState.augment), so nobody
-- has to swap one in for the slab on the bench. The Christmas ones
-- (Config.SNOW_AUGMENTS) can only be exchanged for while it lasts
-- (Logic/Season).

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Season = require(script.Parent.Season)

type Profile = Types.Profile
type AugmentDef = Types.AugmentDef
type AugmentEffect = Types.AugmentEffect

local Augments = {}

local NOTHING: AugmentEffect = {}

function Augments.get(id: unknown): AugmentDef?
	return if type(id) == "string" then Config.AUGMENT_BY_ID[id] else nil
end

-- What an augment does; an empty effect for none.
function Augments.effect(id: string?): AugmentEffect
	local def = Augments.get(id)
	return if def then def.effect else NOTHING
end

function Augments.owned(profile: Profile, id: string): boolean
	return profile.augments[id] == true
end

-- The augment equipped, nil for none (or one that isn't the player's).
function Augments.equipped(profile: Profile): AugmentDef?
	local def = Augments.get(profile.augment)
	return if def and Augments.owned(profile, def.id) then def else nil
end

-- Whether the tokens held pay for an augment.
function Augments.affords(profile: Profile, def: AugmentDef): boolean
	for id, count in def.cost do
		if (profile.tokens[id] or 0) < count then
			return false
		end
	end
	return true
end

-- Whether an augment can be exchanged for at server time `now`: always,
-- but the season's own only while it lasts.
function Augments.open(def: AugmentDef, now: number): boolean
	return def.tier ~= Config.SNOW_TOKEN.token or Season.christmas(now)
end

-- The augments not owned yet that can be exchanged for now, by id.
function Augments.ready(profile: Profile, now: number): { [string]: boolean }
	local ids: { [string]: boolean } = {}
	for _, def in Config.EVERY_AUGMENT do
		if
			not Augments.owned(profile, def.id)
			and Augments.affords(profile, def)
			and Augments.open(def, now)
		then
			ids[def.id] = true
		end
	end
	return ids
end

-- The Christmas augments the Market lists at server time `now`: all of them
-- while it lasts, only the player's own once it is over.
function Augments.limited(profile: Profile, now: number): { AugmentDef }
	local out: { AugmentDef } = {}
	for _, def in Config.SNOW_AUGMENTS do
		if Augments.open(def, now) or Augments.owned(profile, def.id) then
			table.insert(out, def)
		end
	end
	return out
end

-- Exchanges tokens for an augment. The first one goes straight on. False
-- and why when it can't be: "unknown", "owned", "season" (it is over) or
-- "tokens".
function Augments.exchange(profile: Profile, id: string, now: number): (boolean, string?)
	local def = Augments.get(id)
	if not def then
		return false, "unknown"
	end
	if Augments.owned(profile, def.id) then
		return false, "owned"
	end
	if not Augments.open(def, now) then
		return false, "season"
	end
	if not Augments.affords(profile, def) then
		return false, "tokens"
	end
	for tokenId, count in def.cost do
		local left = profile.tokens[tokenId] - count
		profile.tokens[tokenId] = if left > 0 then left else nil
	end
	profile.augments[def.id] = true
	if not Augments.equipped(profile) then
		profile.augment = def.id
	end
	return true, nil
end

-- Wears an augment owned ("" for none) in place of the one worn. False if
-- it isn't the player's, or nothing changed.
function Augments.equip(profile: Profile, id: string): boolean
	local want: string? = nil
	if id ~= "" then
		if not Augments.get(id) or not Augments.owned(profile, id) then
			return false
		end
		want = id
	end
	if profile.augment == want then
		return false
	end
	profile.augment = want
	return true
end

-- A token broken off the bench, counting for `count` (1 if not given; more
-- with a Token Potion). False for anything that isn't one.
function Augments.gather(profile: Profile, tokenId: string, count: number?): boolean
	if not Config.TOKEN_BY_ID[tokenId] then
		return false
	end
	profile.tokens[tokenId] = (profile.tokens[tokenId] or 0) + (count or 1)
	return true
end

-- `slabs` more broken with the Potion Pouch on: how many potions that
-- fills (none without it; the count waits for it to be worn again).
function Augments.fillPouch(profile: Profile, slabs: number): number
	local def = Augments.equipped(profile)
	local every = if def then def.effect.pouch else nil
	if not every then
		return 0
	end
	local count = profile.pouch + slabs
	local potions = count // every
	profile.pouch = count - potions * every
	return potions
end

-- The same for Santa's Sack: how many presents `slabs` more bring.
function Augments.fillSack(profile: Profile, slabs: number): number
	local def = Augments.equipped(profile)
	local every = if def then def.effect.sack else nil
	if not every then
		return 0
	end
	local count = profile.sack + slabs
	local presents = count // every
	profile.sack = count - presents * every
	return presents
end

export type Present = "token" | "potion" | "coins"

-- What is in a present of the Sack's, by a draw `u` in 0..1 (Config.SACK).
function Augments.present(u: number): Present
	local sack = Config.SACK
	if u < sack.token then
		return "token"
	end
	return if u < sack.token + sack.potion then "potion" else "coins"
end

-- The token a present holds at server time `now`.
function Augments.presentToken(now: number): string
	return if Season.christmas(now) then Config.SNOW_TOKEN.id else Config.TOKENS[1].id
end

return Augments
