--!strict
-- QA commands. Active in Studio for everyone, and in live servers only for
-- the UserIds below. The gate is checked server-side on every request. Each
-- command goes through the same system APIs real gameplay uses.
--
-- Two ways in, both through `dispatch` (there are no QA buttons on screen):
--   * chat, with TextChatService (TextChatCommands, parented to the service)
--   * chat, with the legacy chat (Player.Chatted), should a place still use it
--
--   /boss dragon             fight a boss now (treant, golem, guardian,
--                            serpent, dragon, titan)
--   /material ruby           make the current nail ruby (a material id)
--   /hammer ruby oak jade    give your hammer those parts outright (head,
--                            handle, socket: material ids; the head's
--                            material for any left out)
--   /materials 20            add 20 of every material to the stash
--   /token gold 5            add augment tokens of a tier (bronze, silver,
--                            gold, prismatic, snow; "all" for some of each);
--                            /material tokengold puts one on the bench
--   /augment domino          own an augment outright and wear it ("all":
--                            own every one; "none": give them all up)
--   /christmas off           Christmas off, on, or by its date again (date)
--                            for the whole server, to see the workshop and
--                            the Market with and without it
--   /coins 50000             add coins
--   /potion luck3 2          add potions (a potion id: kind and tier,
--                            luck1..luck6; "all" for one of every potion)
--   /pass luck               own a game pass (money, luck, brew, stock,
--                            vip); again to give it up
--   /wheel                   today's Daily Wheel spins back
--   /wheel new               ...and the wheel as never spun (the next spin
--                            is the rigged first one again)
--   /retry 2                 add retry credits of every band
--   /items 5                 add 5 of everything the sandbox can craft
--   /plot 8                  your plot at that size (1..8)
--   /resetdata               wipe your profile back to a new player's
--   /tutorial                the first-join tutorial again, from its start

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local SandboxItems = require(ReplicatedStorage.Shared.SandboxItems)
local SandboxRules = require(ReplicatedStorage.Shared.SandboxRules)

local PlayerData = require(script.Parent.PlayerData)
local Inventory = require(script.Parent.Inventory)
local Runs = require(script.Parent.Runs)
local Season = require(script.Parent.Season)
local Upgrades = require(script.Parent.Upgrades)
local Sandbox = require(script.Parent.Sandbox)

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
	boss = function(player, args)
		if not Config.BOSSES_ENABLED then
			notice(player, "Bosses are switched off for now (Config.BOSSES_ENABLED)")
			return
		end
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
		if not Runs.debugForceMaterial(player, boss.material) then
			notice(player, `Couldn't start a fight with the {boss.name}`)
			return
		end
		-- Server.Systems.BossMeshes fills this in as each boss loads
		local meshes = ReplicatedStorage:FindFirstChild("BossMeshes")
		local why = ReplicatedStorage:GetAttribute("BossMeshesError")
		if meshes and meshes:FindFirstChild(id) then
			notice(player, `The {boss.name} is coming`)
		elseif type(why) == "string" and string.find(why, id, 1, true) then
			-- the fight goes on, but there's no boss to see
			notice(player, `The {boss.name} is here, but its model didn't load: {why}`)
		else
			notice(player, `The {boss.name} is coming (its model is still loading)`)
		end
	end,

	-- /hammer ruby [oak [jade]]: a hammer of those parts (stash keys; the
	-- head's material for any left out)
	hammer = function(player, args)
		local head = string.lower(args[1] or Config.STARTER_BUILD.head)
		local parts = {
			head = head,
			handle = string.lower(args[2] or head),
			socket = string.lower(args[3] or args[2] or head),
		}
		if not Inventory.grantHammer(player, parts) then
			notice(player, `No such parts: {parts.head}, {parts.handle}, {parts.socket}`)
		end
	end,

	-- /materials [n] [loop]: n of every material, of the base track or of a
	-- loop (Config.LOOP_*: /materials 5 1 gives five of every Transcendent one)
	materials = function(player, args)
		local profile = PlayerData.get(player)
		local count = tonumber(args[1]) or 20
		local loop = tonumber(args[2]) or 0
		if not profile or count ~= count or loop ~= loop then
			return
		end
		count = math.clamp(math.floor(count), 1, 100000)
		loop = math.clamp(math.floor(loop), 0, Config.LOOP_MAX)
		local list = if loop > 0 then Config.LOOP_TRACK else Config.MATERIALS
		for _, base in list do
			local id = if loop > 0 then `{base.id}+{loop}` else base.id
			if Config.MATERIAL_BY_ID[id] then
				profile.materials[id] = (profile.materials[id] or 0) + count
				profile.found[id] = true
			end
		end
		PlayerData.pushProfile(player)
		notice(
			player,
			if loop > 0
				then `Added {count} of every {Config.loopWord(loop)} material`
				else `Added {count} of every material`
		)
	end,

	material = function(player, args)
		local id = string.lower(args[1] or Config.MATERIALS[1].id)
		if not Runs.debugForceMaterial(player, id) then
			notice(player, `No material called "{id}"`)
		end
	end,

	-- /token gold [n]: n augment tokens of that tier, or of every tier
	token = function(player, args)
		local profile = PlayerData.get(player)
		local tier = string.lower(args[1] or "all")
		local count = tonumber(args[2]) or 1
		if not profile or count ~= count then
			return
		end
		count = math.clamp(math.floor(count), 1, 100000)
		local added = false
		for _, token in Config.EVERY_TOKEN do
			if tier == "all" or token.id == `token{tier}` then
				profile.tokens[token.id] = (profile.tokens[token.id] or 0) + count
				added = true
			end
		end
		if not added then
			notice(player, "Tokens: bronze, silver, gold, prismatic, snow, all")
			return
		end
		PlayerData.pushProfile(player)
		notice(player, `Added {count} {tier} token{if count == 1 then "" else "s"}`)
	end,

	-- /christmas off: the season on or off whatever the date, for every
	-- player of the server ("date": by the date again)
	christmas = function(player, args)
		local want = string.lower(args[1] or "")
		if want ~= "on" and want ~= "off" and want ~= "date" then
			notice(player, "/christmas on, off or date")
			return
		end
		Season.force(if want == "date" then nil else want == "on")
		notice(player, `Christmas: {want}`)
	end,

	-- /augment domino: own it and wear it
	augment = function(player, args)
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		local id = string.lower(args[1] or "")
		if id == "none" then
			profile.augments = {}
			profile.augment = nil
		elseif id == "all" then
			for _, def in Config.EVERY_AUGMENT do
				profile.augments[def.id] = true
			end
		elseif Config.AUGMENT_BY_ID[id] then
			profile.augments[id] = true
			profile.augment = id
		else
			local names = {}
			for _, def in Config.EVERY_AUGMENT do
				table.insert(names, def.id)
			end
			notice(player, `Augments: {table.concat(names, ", ")}, all, none`)
			return
		end
		Runs.refresh(player)
		PlayerData.pushProfile(player)
	end,

	coins = function(player, args)
		local profile = PlayerData.get(player)
		local count = tonumber(args[1]) or 10000
		if not profile or count ~= count then
			return
		end
		profile.coins += math.clamp(math.floor(count), 1, 1e12)
		PlayerData.pushProfile(player)
	end,

	-- /potion luck3 [n], or /potion all [n]
	potion = function(player, args)
		local profile = PlayerData.get(player)
		local id = args[1] or ""
		local count = tonumber(args[2]) or 1
		if not profile or count ~= count then
			return
		end
		count = math.clamp(math.floor(count), 1, 1000)
		if id == "all" then
			for _, potion in Config.POTIONS do
				profile.potions[potion.id] = (profile.potions[potion.id] or 0) + count
			end
		elseif Config.POTION_BY_ID[id] then
			profile.potions[id] = (profile.potions[id] or 0) + count
		else
			notice(player, `No potion "{id}" (try luck1..luck6, sledge5, haste6, all)`)
			return
		end
		PlayerData.pushProfile(player)
	end,

	pass = function(player, args)
		local profile = PlayerData.get(player)
		local id = args[1] or ""
		if not profile or not Config.PASS_BY_ID[id] then
			notice(player, "Passes: money, brew, stock, vip")
			return
		end
		profile.passes[id] = if profile.passes[id] then nil else true
		Runs.refresh(player)
		PlayerData.pushProfile(player)
		notice(player, `{Config.PASS_BY_ID[id].name}: {if profile.passes[id] then "on" else "off"}`)
	end,

	wheel = function(player, args)
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		profile.wheel.used = 0
		if args[1] == "new" then
			profile.wheel.spins = 0
		end
		PlayerData.pushProfile(player)
		notice(
			player,
			if args[1] == "new"
				then "Daily Wheel: spins back, next spin is the first-ever one"
				else "Daily Wheel: spins back"
		)
	end,

	retry = function(player, args)
		local profile = PlayerData.get(player)
		local count = tonumber(args[1]) or 1
		if not profile or count ~= count then
			return
		end
		count = math.clamp(math.floor(count), 1, 100)
		for _, product in Config.RETRY_PRODUCTS do
			profile.retries[product.id] = (profile.retries[product.id] or 0) + count
		end
		PlayerData.pushProfile(player)
	end,

	-- /upgrade anvil | all | none: workshop upgrades given outright (or all
	-- taken away), nothing spent
	upgrade = function(player, args)
		local profile = PlayerData.get(player)
		local id = string.lower(args[1] or "")
		if not profile then
			return
		end
		if not Config.UPGRADES_ENABLED then
			notice(player, "Upgrades are switched off (Config.UPGRADES_ENABLED)")
			return
		end
		if id == "all" then
			for _, def in Config.UPGRADES do
				profile.upgrades[def.id] = true
			end
		elseif id == "none" then
			table.clear(profile.upgrades)
			table.clear(profile.options)
		elseif Config.UPGRADE_BY_ID[id] then
			profile.upgrades[id] = if profile.upgrades[id] then nil else true
		else
			local names = {}
			for _, def in Config.UPGRADES do
				table.insert(names, def.id)
			end
			notice(player, `Upgrades: all, none, {table.concat(names, ", ")}`)
			return
		end
		Runs.refresh(player)
		PlayerData.pushProfile(player)
	end,

	-- /away 8: the welcome back for 8 hours away (Strongbox, Apprentice)
	away = function(player, args)
		local hours = tonumber(args[1]) or 4
		if hours ~= hours then
			return
		end
		if not Config.UPGRADES_ENABLED then
			notice(player, "Upgrades are switched off (Config.UPGRADES_ENABLED)")
			return
		end
		Upgrades.debugAway(player, math.clamp(hours, 0, 1000) * 3600)
	end,

	-- /items [n]: n of every crafted thing
	items = function(player, args)
		local profile = PlayerData.get(player)
		local count = tonumber(args[1]) or 5
		if not profile or count ~= count then
			return
		end
		if not Config.SANDBOX_ENABLED then
			notice(player, "The sandbox is switched off (Config.SANDBOX_ENABLED)")
			return
		end
		count = math.clamp(math.floor(count), 1, 1000)
		for _, item in SandboxItems.LIST do
			profile.sandbox.items[item.id] = (profile.sandbox.items[item.id] or 0) + count
		end
		PlayerData.pushProfile(player)
		notice(player, `Added {count} of every sandbox item`)
	end,

	-- /plot 8: that plot size, without paying
	plot = function(player, args)
		if not Config.SANDBOX_ENABLED then
			notice(player, "The sandbox is switched off (Config.SANDBOX_ENABLED)")
			return
		end
		local level = tonumber(args[1]) or #SandboxRules.SIZES
		if not Sandbox.debugSize(player, level) then
			notice(player, `Plot sizes go from 1 to {#SandboxRules.SIZES}`)
		end
	end,

	resetdata = function(player)
		PlayerData.reset(player)
		Runs.debugReset(player)
		Sandbox.debugReset(player)
	end,

	-- the profile forgets it was done, and the client starts it again
	-- (Client.Controllers.Tutorial watches TutorialReplay)
	tutorial = function(player)
		local profile = PlayerData.get(player)
		if not profile then
			return
		end
		profile.tutorialDone = false
		profile.tutorialGift = false -- and its materials again
		PlayerData.pushProfile(player)
		player:SetAttribute("TutorialReplay", os.clock())
	end,
}

-- The same command, said twice at once (chat can reach us both ways): once.
local recent: { [Player]: { text: string, at: number } } = {}
local REPEAT_WINDOW = 0.5

local function dispatch(player: Player, name: string, args: { string })
	if not authorized(player) then
		return
	end
	local handler = COMMANDS[name]
	if not handler then
		return
	end
	local text = `{name} {table.concat(args, " ")}`
	local last = recent[player]
	local now = os.clock()
	if last and last.text == text and now - last.at < REPEAT_WINDOW then
		return
	end
	recent[player] = { text = text, at = now }
	local ok, err = pcall(handler, player, args)
	if not ok then
		warn(`[Cheats] /{name} failed: {err}`)
		notice(player, `/{name} failed: {err}`)
	end
end

-- "/boss dragon" -> ("boss", { "dragon" }), or nil if it isn't a command.
local function parse(text: string): (string?, { string })
	local words = string.split(string.lower(text), " ")
	local first = table.remove(words, 1) or ""
	local name = string.match(first, "^/(%w+)$")
	local args = {}
	for _, word in words do
		if word ~= "" then
			table.insert(args, word)
		end
	end
	return name, args
end

local function onChatted(player: Player, text: string)
	local name, args = parse(text)
	if name then
		dispatch(player, name, args)
	end
end

local function listen(player: Player)
	player.Chatted:Connect(function(text: string)
		onChatted(player, text)
	end)
end

function Cheats.init()
	if not RunService:IsStudio() and not hasAnyDevs() then
		return -- nothing registered in production unless someone is allowlisted
	end

	-- TextChatService looks for commands among its own children
	for name in COMMANDS do
		local command = Instance.new("TextChatCommand")
		command.Name = `NailQA_{name}`
		command.PrimaryAlias = `/{name}`
		command.Parent = TextChatService
		command.Triggered:Connect(function(source: TextSource, text: string)
			local player = Players:GetPlayerByUserId(source.UserId)
			if player then
				onChatted(player, text)
			end
		end)
	end

	Players.PlayerAdded:Connect(listen)
	for _, player in Players:GetPlayers() do
		listen(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		recent[player] = nil
	end)
end

return Cheats
