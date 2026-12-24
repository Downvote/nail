--!strict
-- Money and the market. Pure: the server sells with these, the client
-- shows the same offers (they depend only on the time, so every server
-- has the same ones).
--
-- Every Config.MARKET.rotation seconds the market restocks: each of its
-- slots is a potion whose tier is drawn by the tiers' weights (commoner
-- tiers far more often) and whose kind is drawn among that tier's by their
-- weights (Potions.pick: Luck a fifth as often as it was). A potion already
-- on offer is drawn again in its tier, and after Config.MARKET.tries such
-- draws the slot moves up a tier: with few regular Commons (Power and
-- Auto Reach; Luck seldom) a slot the Commons can't fill goes to the next
-- tiers up, not to the rarest as often as to any.
-- Each offer has a stock by its tier (Config.POTION_TIERS): how many of
-- it one player may buy before the next rotation (twice that with the Big
-- Market pass).

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Rng = require(script.Parent.Rng)
local Potions = require(script.Parent.Potions)
local Upgrades = require(script.Parent.Upgrades)

type MarketOffer = Types.MarketOffer
type Profile = Types.Profile
type Boosts = Types.Boosts
type RetryProductDef = Types.RetryProductDef

local Market = {}

-- Coins a break of a 1-in-`chance` material pays, times `mult`: no more
-- than a 1-in-COIN_TOP one's (Config.COIN_TOP), however rare.
function Market.pay(chance: number, mult: number?): number
	local base = Config.COIN_BASE * math.min(math.max(1, chance), Config.COIN_TOP) ^ Config.COIN_EXP
	return math.floor(base * (mult or 1) + 0.5)
end

-- The rotation running at server time `now`, and when it ends.
function Market.rotation(now: number): number
	return math.floor(now / Config.MARKET.rotation)
end

function Market.endsAt(rotation: number): number
	return (rotation + 1) * Config.MARKET.rotation
end

local TOTAL_WEIGHT = 0
for _, tier in Config.POTION_TIERS do
	TOTAL_WEIGHT += tier.weight
end

-- The tier a draw u in [0, 1) stocks.
function Market.tierFor(u: number): number
	local acc = 0
	for _, tier in Config.POTION_TIERS do
		acc += tier.weight / TOTAL_WEIGHT
		if u < acc then
			return tier.order
		end
	end
	return #Config.POTION_TIERS
end

local cache: { [number]: { MarketOffer } } = {}
local cacheOrder: { number } = {}

-- A rotation's offers, commonest first. Never the same potion twice.
function Market.offers(rotation: number): { MarketOffer }
	local cached = cache[rotation]
	if cached then
		return cached
	end
	local seed = Config.MARKET.seed
	local picked: { Types.PotionDef } = {}
	local taken: { [string]: boolean } = {}
	local step = rotation * 1024
	for _ = 1, Config.MARKET.slots do
		local tier = Market.tierFor(Rng.unit(seed, Rng.MARKET, step))
		step += 1
		local misses = 0
		for _ = 1, 64 do
			local potion = Potions.pick(tier, Rng.unit(seed, Rng.MARKET, step))
			step += 1
			if potion and not taken[potion.id] then
				taken[potion.id] = true
				table.insert(picked, potion)
				break
			end
			misses += 1
			if misses >= Config.MARKET.tries then
				tier = math.min(tier + 1, #Config.POTION_TIERS)
				misses = 0
			end
		end
	end
	table.sort(picked, function(a, b)
		if a.tier ~= b.tier then
			return a.tier < b.tier
		end
		return a.id < b.id
	end)
	local offers: { MarketOffer } = {}
	for i, potion in picked do
		offers[i] = {
			slot = i,
			potion = potion.id,
			stock = Config.POTION_TIERS[potion.tier].stock,
			price = potion.price,
		}
	end
	cache[rotation] = offers
	table.insert(cacheOrder, rotation)
	if #cacheOrder > 8 then
		cache[table.remove(cacheOrder, 1) :: number] = nil
	end
	return offers
end

-- An offer's stock for one player (twice it with the Big Market pass).
function Market.stock(offer: MarketOffer, passes: { [string]: boolean }?): number
	return offer.stock * (if passes and passes.stock then Config.PASS_STOCK else 1)
end

-- How many times its coins a slab pays, for a draw u in [0, 1]: with a
-- Treasure Potion one in so many pays that many times.
function Market.treasure(boosts: Boosts, u: number): number
	local rich = boosts.treasure
	return if rich > 1 and u < 1 / rich then rich else 1
end

-- The share (0..1) off the market's prices for this player at `now`: a
-- Merchant Potion's, or the Haggler's Scales' if that's more.
function Market.discount(profile: Profile, now: number): number
	local potion = Potions.boosts(profile.active, now, nil).discount
	return math.max(potion, Upgrades.perks(profile).discount)
end

-- What an offer costs with `discount` (0..1) off (Market.discount), in
-- whole coins.
function Market.price(offer: MarketOffer, discount: number?): number
	local off = math.clamp(discount or 0, 0, 0.9)
	return math.max(1, math.floor(offer.price * (1 - off) + 0.5))
end

-- How many of an offer the player has bought this rotation.
function Market.bought(profile: Profile, rotation: number, slot: number): number
	local market = profile.market
	if not market or market.rotation ~= rotation then
		return 0
	end
	return market.bought[tostring(slot)] or 0
end

-- How many more of an offer the player may buy this rotation.
function Market.left(profile: Profile, rotation: number, offer: MarketOffer): number
	return math.max(
		0,
		Market.stock(offer, profile.passes) - Market.bought(profile, rotation, offer.slot)
	)
end

-- Buys one of slot `slot`'s potion at server time `now`: coins go, the
-- potion comes. False and why when it can't: "slot", "stock" or "coins".
-- `expected`: the potion the buyer saw in the slot; if the market has
-- restocked since, nothing is bought ("changed"). `discount`: Market.price.
function Market.buy(
	profile: Profile,
	now: number,
	slot: number,
	expected: string?,
	discount: number?
): (boolean, string?)
	local rotation = Market.rotation(now)
	local offer = Market.offers(rotation)[slot]
	if not offer then
		return false, "slot"
	end
	if expected ~= nil and offer.potion ~= expected then
		return false, "changed"
	end
	if Market.left(profile, rotation, offer) <= 0 then
		return false, "stock"
	end
	local price = Market.price(offer, discount)
	if profile.coins < price then
		return false, "coins"
	end
	if not profile.market or profile.market.rotation ~= rotation then
		profile.market = { rotation = rotation, bought = {} }
	end
	local key = tostring(slot)
	profile.market.bought[key] = (profile.market.bought[key] or 0) + 1
	profile.coins -= price
	profile.potions[offer.potion] = (profile.potions[offer.potion] or 0) + 1
	return true, nil
end

-- The retry to buy for a lost 1-in-`chance` material: the band it's in
-- (Config.RETRY_PRODUCTS).
function Market.retryProduct(chance: number): RetryProductDef
	for _, product in Config.RETRY_PRODUCTS do
		if chance < product.below then
			return product
		end
	end
	return Config.RETRY_PRODUCTS[#Config.RETRY_PRODUCTS]
end

-- The three retry products there were, by the lost material's rarity,
-- before they became one revive (Config.RETRY_PRODUCTS).
Market.RETIRED_RETRIES = { "retry1", "retry2", "retry3" }

-- Retry credits as saved, with any held for the retired products moved to
-- the one revive. A new table; counts that aren't whole positive numbers
-- are left for the profile's own check to drop.
function Market.foldRetries(raw: any): { [string]: any }
	local out: { [string]: any } = {}
	if type(raw) ~= "table" then
		return out
	end
	for id, count in raw do
		out[id] = count
	end
	local into = Config.RETRY_PRODUCTS[1].id
	for _, old in Market.RETIRED_RETRIES do
		local count = out[old]
		if old ~= into and count ~= nil then
			out[old] = nil
			if type(count) == "number" and count == count and count > 0 then
				local held = out[into]
				local base = if type(held) == "number"
						and held == held
						and held > 0
					then held
					else 0
				out[into] = math.min(base + math.floor(math.min(count, 1e6)), 1e6)
			end
		end
	end
	return out
end

-- The retry credit to spend on a lost 1-in-`chance` material: the
-- cheapest one held whose band covers it (a credit for rarer nails covers
-- commoner ones too). Nil when none does.
function Market.retryCredit(retries: { [string]: number }, chance: number): string?
	for _, product in Config.RETRY_PRODUCTS do
		-- a band with no top covers the loops past what a number holds too
		local covers = chance < product.below or product.below == math.huge
		if covers and (retries[product.id] or 0) > 0 then
			return product.id
		end
	end
	return nil
end

return Market
