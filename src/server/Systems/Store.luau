--!strict
-- Robux: game passes (Config.PASSES), potion pack packages
-- (Config.PACK_PRODUCTS), starter packs (Config.STARTER_PACKS) and retries
-- of a lost nail (Config.RETRY_PRODUCTS).
--
-- Developer products are granted in ProcessReceipt: once per purchase id
-- (the profile remembers the last Config.RECEIPTS_KEPT), and only said to
-- be granted once the profile holding the grant is saved, so Roblox asks
-- again after a failed save instead of the purchase being lost. Passes
-- are looked up at every join and on a purchase in game.
--
-- A product or pass whose id is still 0 has not been made on Roblox yet:
-- its button says so in a live game, and in Studio it is granted at once
-- (no Robux) so everything can be tried there.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Market = require(Shared.Logic.Market)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Runs = require(script.Parent.Runs)

type Profile = Types.Profile

export type Kind = "pass" | "pack" | "starter" | "retry"

local Store = {}

-- developer product id -> what it is
local PRODUCTS: { [number]: { kind: Kind, id: string } } = {}
for _, def in Config.PACK_PRODUCTS do
	if def.productId ~= 0 then
		PRODUCTS[def.productId] = { kind = "pack", id = def.id }
	end
end
for _, def in Config.STARTER_PACKS do
	if def.productId ~= 0 then
		PRODUCTS[def.productId] = { kind = "starter", id = def.id }
	end
end
for _, def in Config.RETRY_PRODUCTS do
	if def.productId ~= 0 then
		PRODUCTS[def.productId] = { kind = "retry", id = def.id }
	end
end

-- game pass id -> pass id
local PASSES: { [number]: string } = {}
for _, def in Config.PASSES do
	if def.gamePassId ~= 0 then
		PASSES[def.gamePassId] = def.id
	end
end

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

local function add(held: { [string]: number }, id: string, n: number)
	held[id] = (held[id] or 0) + n
end

-- Whether paid random items (potion packs, and the starter packs that
-- hold some) may not be sold to this player where they live. A failed
-- look counts as restricted, as Roblox advises (but not in Studio, where
-- nothing is sold).
local function randomItemsBlocked(player: Player): boolean
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	if not ok then
		return not RunService:IsStudio()
	end
	return (info :: any).ArePaidRandomItemsRestricted == true
end

-- Spends a retry credit on the nail the player lost last, if there is one
-- to retry and a credit that covers it. True when the nail came back.
function Store.useRetry(player: Player): boolean
	local profile = PlayerData.get(player)
	local lostId = Runs.lastLost(player)
	local lost = lostId and Config.MATERIAL_BY_ID[lostId]
	if not profile or not lost then
		return false
	end
	local credit = Market.retryCredit(profile.retries, lost.chance)
	if not credit or not Runs.retry(player) then
		return false
	end
	local n = (profile.retries[credit] or 0) - 1
	profile.retries[credit] = if n > 0 then n else nil
	PlayerData.pushProfile(player)
	Net.event("RetryOffer"):FireClient(player, lost.id, 0) -- the offer is over
	notice(player, `{lost.name} is back on the bench`)
	return true
end

-- What a purchase gives, into the profile only: nothing here can fail, so
-- a receipt is never half granted.
local function apply(profile: Profile, kind: Kind, id: string)
	if kind == "pass" then
		profile.passes[id] = true
	elseif kind == "pack" then
		local def = Config.PACK_PRODUCT_BY_ID[id]
		add(profile.packs, def.pack, def.count)
	elseif kind == "starter" then
		local def = Config.STARTER_PACK_BY_ID[id]
		profile.starters[id] = true
		profile.coins += def.coins
		for potion, n in def.potions do
			add(profile.potions, potion, n)
		end
		for pack, n in def.packs do
			add(profile.packs, pack, n)
		end
	elseif kind == "retry" then
		add(profile.retries, id, 1)
	end
end

-- player -> the material a retry's prompt was opened for
local retryFor: { [Player]: string } = {}
-- player -> "kind:id" -> os.clock() of an open prompt for a starter pack or
-- a retry (each one at a time)
local prompting: { [Player]: { [string]: number } } = {}
local PROMPT_TIMEOUT = 120

-- What follows a purchase: the notice, the bench, and a retry bought for
-- the nail just lost bringing it back (if that nail is still the one lost;
-- otherwise the credit waits for the next).
local function after(player: Player, kind: Kind, id: string)
	if kind == "pass" then
		Runs.refresh(player) -- Lucky Forge changes the bench's luck
		notice(player, `{Config.PASS_BY_ID[id].name} is yours`)
	elseif kind == "pack" then
		local def = Config.PACK_PRODUCT_BY_ID[id]
		notice(player, `{def.count} {Config.PACK_BY_ID[def.pack].name}s added`)
	elseif kind == "starter" then
		notice(
			player,
			`{Config.STARTER_PACK_BY_ID[id].name} opened: coins, potions and packs added`
		)
	end
	PlayerData.pushProfile(player)
	if kind == "retry" then
		local wanted = retryFor[player]
		retryFor[player] = nil
		if wanted and Runs.lastLost(player) == wanted and Store.useRetry(player) then
			return
		end
		if wanted then
			Runs.holdLost(player, wanted, false)
		end
		notice(player, "Retry credit kept: it brings back the next nail you lose")
	end
end

local function grant(player: Player, profile: Profile, kind: Kind, id: string)
	apply(profile, kind, id)
	local ok, err = pcall(after, player, kind, id)
	if not ok then
		warn(`[Store] after granting {kind} {id} to {player.UserId}: {err}`)
	end
end

local function processReceipt(info: { [string]: any }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local profile = player and PlayerData.get(player)
	local product = PRODUCTS[info.ProductId]
	if not player or not profile or not product then
		-- not here, not loaded yet, or not ours: Roblox asks again later
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(info.PurchaseId)
	if not table.find(profile.receipts, purchaseId) then
		-- the grant and its receipt go in together, before anything that
		-- could fail, so a repeat of this receipt never grants twice
		apply(profile, product.kind, product.id)
		table.insert(profile.receipts, purchaseId)
		while #profile.receipts > Config.RECEIPTS_KEPT do
			table.remove(profile.receipts, 1)
		end
		local ok, err = pcall(after, player, product.kind, product.id)
		if not ok then
			warn(`[Store] after receipt {purchaseId}: {err}`)
		end
	end
	if PlayerData.saveNow(player) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- Looks up every pass the player owns (passes not yet made are left as
-- the profile has them).
local function checkPasses(player: Player)
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local changed = false
	for gamePassId, id in PASSES do
		local ok, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, gamePassId)
		end)
		if ok and type(owns) == "boolean" and (profile.passes[id] == true) ~= owns then
			profile.passes[id] = if owns then true else nil
			changed = true
		end
	end
	if changed and PlayerData.get(player) then
		Runs.refresh(player)
		PlayerData.pushProfile(player)
	end
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------

-- (kind, id): prompts the purchase. A retry is always for the nail lost
-- last, in its rarity's band, whatever id is sent.
local function onBuyRobux(player: Player, rawKind: unknown, rawId: unknown)
	if not RateLimit.allow(player, "BuyRobux", 1, 3) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	local kind = rawKind
	local id = Guard.id(rawId) or ""
	local robuxId = 0
	if kind == "pass" then
		local def = Config.PASS_BY_ID[id]
		if not def then
			return
		end
		if profile.passes[id] then
			notice(player, `You already have {def.name}`)
			return
		end
		robuxId = def.gamePassId
	elseif kind == "pack" then
		local def = Config.PACK_PRODUCT_BY_ID[id]
		if not def then
			return
		end
		robuxId = def.productId
	elseif kind == "starter" then
		local def = Config.STARTER_PACK_BY_ID[id]
		if not def then
			return
		end
		if profile.starters[id] then
			notice(player, `You already bought the {def.name}`)
			return
		end
		robuxId = def.productId
	elseif kind == "retry" then
		local lostId = Runs.lastLost(player)
		local lost = lostId and Config.MATERIAL_BY_ID[lostId]
		if not lost then
			notice(player, "That nail can't be retried any more")
			return
		end
		local def = Market.retryProduct(lost.chance)
		id = def.id
		robuxId = def.productId
	else
		return
	end

	-- a starter pack or a retry is prompted one at a time
	local key = `{kind}:{id}`
	local open = prompting[player]
	if (kind == "starter" or kind == "retry") and robuxId ~= 0 then
		if open and open[key] and os.clock() - open[key] < PROMPT_TIMEOUT then
			return
		end
	end

	if (kind == "pack" or kind == "starter") and randomItemsBlocked(player) then
		notice(player, "Potion packs can't be sold where you are")
		return
	end
	if kind == "retry" then
		-- the retry is for this nail: hold it while the prompt is open
		local lostId = Runs.lastLost(player) :: string
		retryFor[player] = lostId
		if robuxId ~= 0 then
			Runs.holdLost(player, lostId, true)
		end
	end
	if robuxId == 0 then
		if RunService:IsStudio() then
			-- not made on Roblox yet: Studio grants it outright for testing
			grant(player, profile, kind :: Kind, id)
		else
			notice(player, "That isn't on sale yet")
		end
		return
	end
	if kind == "starter" or kind == "retry" then
		open = open or {}
		prompting[player] = open
		open[key] = os.clock()
	end
	if kind == "pass" then
		MarketplaceService:PromptGamePassPurchase(player, robuxId)
	else
		MarketplaceService:PromptProductPurchase(player, robuxId)
	end
end

local function onUseRetry(player: Player)
	if not RateLimit.allow(player, "UseRetry", 1, 2) then
		return
	end
	if not Store.useRetry(player) then
		notice(player, "No retry for that nail")
	end
end

function Store.init()
	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(
		function(player: Player, gamePassId: number, purchased: boolean)
			local id = PASSES[gamePassId]
			local profile = PlayerData.get(player)
			if purchased and id and profile and not profile.passes[id] then
				grant(player, profile, "pass", id)
			end
		end
	)
	-- a product prompt closed: a starter pack or retry may be prompted
	-- again, and a retry not bought lets its nail go
	MarketplaceService.PromptProductPurchaseFinished:Connect(
		function(userId: number, productId: number, purchased: boolean)
			local player = Players:GetPlayerByUserId(userId)
			local product = PRODUCTS[productId]
			if not player or not product then
				return
			end
			local open = prompting[player]
			if open then
				open[`{product.kind}:{product.id}`] = nil
			end
			if product.kind == "retry" and not purchased then
				local wanted = retryFor[player]
				retryFor[player] = nil
				if wanted then
					Runs.holdLost(player, wanted, false)
				end
			end
		end
	)
	Players.PlayerRemoving:Connect(function(player: Player)
		retryFor[player] = nil
		prompting[player] = nil
	end)
	Net.event("BuyRobux").OnServerEvent:Connect(onBuyRobux)
	Net.event("UseRetry").OnServerEvent:Connect(onUseRetry)
	PlayerData.Loaded:Connect(function(player: Player, _profile: Profile)
		task.spawn(checkPasses, player)
	end)
end

return Store
