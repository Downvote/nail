--!strict
-- Hammers: equipping, starring, selling (one hammer or a whole rarity),
-- crafting and the recipe boost. Every handler validates its arguments and checks the
-- server-side profile; sell values and recipes come from Config, never from
-- the client. Putting broken materials in the stash lives in Drops, which
-- Runs also uses. Players see "Sell"; the one-hammer remote is still
-- called Scrap.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Hammers = require(Shared.Logic.Hammers)
local Selling = require(Shared.Logic.Selling)
local Crafting = require(Shared.Logic.Crafting)
local Format = require(Shared.Logic.Format)

local ServerUtil = script.Parent.Parent.Util
local Guard = require(ServerUtil.Guard)
local RateLimit = require(ServerUtil.RateLimit)

local PlayerData = require(script.Parent.PlayerData)
local Drops = require(script.Parent.Drops)
local Stations = require(script.Parent.Stations)
local Runs = require(script.Parent.Runs)

type Profile = Types.Profile
type HammerData = Types.HammerData

local Inventory = {}

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

local function findHammer(profile: Profile, hammerId: string): (HammerData?, number?)
	for i, hammer in profile.hammers do
		if hammer.id == hammerId then
			return hammer, i
		end
	end
	return nil, nil
end

-- QA and rewards: a hammer straight onto the rack. Returns it.
function Inventory.grantHammer(player: Player, templateId: string): HammerData?
	local hammer = Drops.grant(player, templateId)
	if hammer then
		PlayerData.pushProfile(player)
	end
	return hammer
end

local function onEquip(player: Player, rawHammerId: unknown)
	if not RateLimit.allow(player, "Equip", 4, 6) then
		return
	end
	local hammerId = Guard.id(rawHammerId)
	local profile = PlayerData.get(player)
	if not hammerId or not profile then
		return
	end
	local hammer = findHammer(profile, hammerId)
	if not hammer then
		return
	end
	profile.equipped = hammer.id
	Stations.setHammer(player, hammer)
	Runs.refresh(player) -- the bench swings it from the next strike
	PlayerData.pushProfile(player)
end

local function onScrap(player: Player, rawHammerId: unknown)
	if not RateLimit.allow(player, "Scrap", 6, 8) then
		return
	end
	local hammerId = Guard.id(rawHammerId)
	local profile = PlayerData.get(player)
	if not hammerId or not profile then
		return
	end
	local hammer, index = findHammer(profile, hammerId)
	if not hammer or not index then
		return
	end
	if hammer.id == profile.equipped or #profile.hammers <= 1 then
		notice(player, "You can't sell your equipped hammer.")
		return
	end
	if profile.favorites[hammer.id] then
		notice(player, "Unstar this hammer before selling it.")
		return
	end
	table.remove(profile.hammers, index)
	PlayerData.addCoins(player, Hammers.scrapValue(hammer))
	PlayerData.pushProfile(player)
end

-- Sells every hammer of one rarity except the equipped one and mutated ones
-- (Selling.planRarity decides, from the server's profile).
local function onSellRarity(player: Player, rawRarityId: unknown)
	if not RateLimit.allow(player, "SellRarity", 1, 3) then
		return
	end
	local rarityId = Guard.id(rawRarityId)
	local rarity = if rarityId then Config.RARITY_BY_ID[rarityId] else nil
	local profile = PlayerData.get(player)
	if not rarity or not profile then
		return
	end
	local plan = Selling.planRarity(profile, rarity.id)
	if #plan.ids == 0 then
		notice(player, `No {rarity.id} hammers to sell`)
		return
	end
	local sold = Selling.removeHammers(profile, plan.ids)
	PlayerData.addCoins(player, plan.total)
	PlayerData.pushProfile(player)
	local noun = if sold == 1 then "hammer" else "hammers"
	notice(player, `Sold {sold} {rarity.id} {noun} for {Format.number(plan.total)} coins`)
end

-- Star or unstar a hammer: starred hammers never sell in bulk.
local function onFavorite(player: Player, rawHammerId: unknown, rawOn: unknown)
	if not RateLimit.allow(player, "Favorite", 6, 8) then
		return
	end
	local hammerId = Guard.id(rawHammerId)
	local profile = PlayerData.get(player)
	if not hammerId or not profile or typeof(rawOn) ~= "boolean" then
		return
	end
	local hammer = findHammer(profile, hammerId)
	if not hammer then
		return
	end
	profile.favorites[hammer.id] = if rawOn then true else nil
	PlayerData.pushProfile(player)
end

-- Crafts a hammer from the stash (Logic/Crafting decides, from the server's
-- profile): its materials and any lower hammers are used up, never the
-- equipped one.
local function onCraft(player: Player, rawTemplateId: unknown)
	if not RateLimit.allow(player, "Craft", 3, 5) then
		return
	end
	local templateId = Guard.id(rawTemplateId)
	local template = if templateId then Config.HAMMER_BY_ID[templateId] else nil
	local profile = PlayerData.get(player)
	if not template or not profile then
		return
	end
	local ok, why = Crafting.check(profile, template.id)
	if not ok then
		if why == "full" then
			notice(player, "Your rack is full: sell a hammer to make room.")
		elseif why == "short" then
			notice(player, `You don't have everything the {template.name} takes yet.`)
		end
		return
	end
	if not Crafting.spend(profile, template.id) or not Drops.grant(player, template.id) then
		return
	end
	PlayerData.pushProfile(player)
	notice(player, `Crafted the {template.name}!`)
end

-- Boosts one recipe's materials (twice as likely from the next queued nail
-- on), replacing any other boost; false takes the boost off.
local function onBoost(player: Player, rawTemplateId: unknown)
	if not RateLimit.allow(player, "Boost", 2, 4) then
		return
	end
	local profile = PlayerData.get(player)
	if not profile then
		return
	end
	if rawTemplateId == false then
		if profile.boost then
			profile.boost = nil
			Runs.refreshBoost(player)
			PlayerData.pushProfile(player)
			notice(player, "Boost off.")
		end
		return
	end
	local templateId = Guard.id(rawTemplateId)
	local template = if templateId then Config.HAMMER_BY_ID[templateId] else nil
	if not template or #Crafting.boostMaterials(template.id) == 0 then
		return
	end
	if profile.boost ~= template.id then
		profile.boost = template.id
		Runs.refreshBoost(player)
		PlayerData.pushProfile(player)
		notice(player, `The {template.name}'s materials now come up twice as often.`)
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Inventory.init()
	Net.event("Equip").OnServerEvent:Connect(onEquip)
	Net.event("Scrap").OnServerEvent:Connect(onScrap)
	Net.event("SellRarity").OnServerEvent:Connect(onSellRarity)
	Net.event("Favorite").OnServerEvent:Connect(onFavorite)
	Net.event("Craft").OnServerEvent:Connect(onCraft)
	Net.event("Boost").OnServerEvent:Connect(onBoost)

	-- Show each player's equipped hammer on their bench once they load.
	PlayerData.Loaded:Connect(function(player, profile)
		Stations.setHammer(player, Hammers.equipped(profile))
	end)
end

return Inventory
