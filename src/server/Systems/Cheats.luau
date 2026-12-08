--!strict
-- QA chat commands. Active in Studio for everyone, and in live servers only
-- for the UserIds below. The gate is checked server-side in every handler.
-- Each command goes through the same system APIs real gameplay uses.
--
--   /coins 5000              add coins
--   /chest Gold 3            add chests (Wooden, Iron, Gold, Diamond, Cosmic)
--   /hammer void heavy,giant add a hammer with mutations
--   /material 6              jump the current run to material #6
--   /upgrade precision 5     set an upgrade's level
--   /unlock 8                count materials up to #8 as reached
--   /resetdata               wipe your profile back to a new player's

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)

local PlayerData = require(script.Parent.PlayerData)
local Inventory = require(script.Parent.Inventory)
local Runs = require(script.Parent.Runs)

-- Add your own UserId here to use the commands in a live server.
local DEV_USER_IDS: { [number]: true } = {}

local Cheats = {}

local function authorized(player: Player): boolean
	return RunService:IsStudio() or DEV_USER_IDS[player.UserId] == true
end

local function hasAnyDevs(): boolean
	return next(DEV_USER_IDS) ~= nil
end

type Handler = (player: Player, args: { string }) -> ()

local COMMANDS: { [string]: Handler } = {
	coins = function(player, args)
		local amount = tonumber(args[1]) or 10000
		PlayerData.addCoins(player, math.clamp(math.floor(amount), -1e12, 1e12))
	end,

	chest = function(player, args)
		local chestId = args[1] or "Wooden"
		local count = math.clamp(math.floor(tonumber(args[2]) or 1), 1, 100)
		Inventory.grantChest(player, chestId, count)
	end,

	hammer = function(player, args)
		local templateId = args[1] or Config.STARTER_HAMMER
		local mutations: { string } = {}
		if args[2] then
			for _, id in string.split(args[2], ",") do
				if Config.MUTATION_BY_ID[id] and not table.find(mutations, id) then
					table.insert(mutations, id)
				end
			end
		end
		Inventory.grantHammer(player, templateId, mutations)
	end,

	material = function(player, args)
		Runs.debugSetMaterial(player, math.clamp(tonumber(args[1]) or 1, 1, 100))
	end,

	upgrade = function(player, args)
		local def = Config.UPGRADE_BY_ID[args[1] or ""]
		local profile = PlayerData.get(player)
		if not def or not profile then
			return
		end
		profile.upgrades[def.id] =
			math.clamp(math.floor(tonumber(args[2]) or def.maxLevel), 0, def.maxLevel)
		PlayerData.pushProfile(player)
	end,

	unlock = function(player, args)
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		local index =
			math.clamp(math.floor(tonumber(args[1]) or #Config.MATERIALS), 1, #Config.MATERIALS)
		profile.bestMaterial = math.max(profile.bestMaterial, index)
		PlayerData.refreshLeaderstats(player)
		PlayerData.pushProfile(player)
	end,

	resetdata = function(player)
		PlayerData.reset(player)
	end,
}

function Cheats.init()
	if not RunService:IsStudio() and not hasAnyDevs() then
		return -- nothing registered in production unless someone is allowlisted
	end

	local container = Instance.new("Folder")
	container.Name = "NailQACommands"
	container.Parent = TextChatService

	for name, handler in COMMANDS do
		local command = Instance.new("TextChatCommand")
		command.Name = name
		command.PrimaryAlias = `/{name}`
		command.Parent = container
		command.Triggered:Connect(function(source: TextSource, text: string)
			local player = Players:GetPlayerByUserId(source.UserId)
			if not player or not authorized(player) then
				return
			end
			local args = string.split(text, " ")
			table.remove(args, 1)
			local ok, err = pcall(handler, player, args)
			if not ok then
				warn(`[Cheats] /{name} failed: {err}`)
			end
		end)
	end
end

return Cheats
