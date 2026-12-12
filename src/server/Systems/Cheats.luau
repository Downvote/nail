--!strict
-- QA chat commands. Active in Studio for everyone, and in live servers only
-- for the UserIds below. The gate is checked server-side in every handler.
-- Each command goes through the same system APIs real gameplay uses.
--
--   /coins 5000              add coins
--   /boss dragon             fight a boss now (treant, golem, guardian,
--                            serpent, dragon, titan), starting a run if needed
--   /material ruby           make the current nail ruby (a material id)
--   /hammer dragonscale      add a hammer (a material id, or rusty)
--   /hammers                 add one hammer of every kind
--   /level 25                set your equipped hammer's level
--   /resetdata               wipe your profile back to a new player's

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Hammers = require(ReplicatedStorage.Shared.Logic.Hammers)
local Levels = require(ReplicatedStorage.Shared.Logic.Levels)

local PlayerData = require(script.Parent.PlayerData)
local Inventory = require(script.Parent.Inventory)
local Runs = require(script.Parent.Runs)

-- Add your own UserId here to use the commands in a live server.
local DEV_USER_IDS: { [number]: true } = {}

local Cheats = {}

local function notice(player: Player, message: string)
	Net.event("Notice"):FireClient(player, message)
end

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

	boss = function(player, args)
		local id = string.lower(args[1] or "dragon")
		local boss = Config.BOSS_BY_ID[id]
		if not boss then
			local names = {}
			for _, b in Config.BOSSES do
				table.insert(names, b.id)
			end
			notice(player, `Bosses: {table.concat(names, ", ")}`)
			return
		end
		Runs.debugForceMaterial(player, boss.material)
	end,

	hammer = function(player, args)
		local templateId = string.lower(args[1] or Config.STARTER_HAMMER)
		if not Inventory.grantHammer(player, templateId) then
			notice(player, `No hammer called "{templateId}"`)
		end
	end,

	hammers = function(player)
		for _, template in Config.HAMMERS do
			Inventory.grantHammer(player, template.id)
		end
	end,

	material = function(player, args)
		local id = string.lower(args[1] or Config.MATERIALS[1].id)
		if not Runs.debugForceMaterial(player, id) then
			notice(player, `No material called "{id}"`)
		end
	end,

	level = function(player, args)
		local profile = PlayerData.get(player)
		local value = tonumber(args[1])
		if not profile or not value or value ~= value then
			return
		end
		local hammer = Hammers.equipped(profile)
		hammer.level = Levels.clean(value)
		hammer.exp = 0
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
