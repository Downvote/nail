--!strict
-- Every RemoteEvent in the game, declared in one list. The server creates
-- them at startup; clients wait for them. Payload shapes are in Types.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type EventName =
	-- client -> server
	"StartRun" -- ()
	| "Strike" -- (serverTime: number, clientSeq: number)
	| "EndRun" -- ()
	| "PauseRun" -- (paused: boolean) pause or carry on
	| "Equip" -- (hammerId: string)
	| "Scrap" -- (hammerId: string) sell one hammer
	| "SellRarity" -- (rarityId: string) sell every unstarred, unequipped hammer of a rarity
	| "Favorite" -- (hammerId: string, on: boolean) star or unstar a hammer
	| "Craft" -- (templateId: string) craft a hammer from the stash (Logic/Crafting)
	| "Boost" -- (templateId: string | false) boost one recipe's materials, or none
	| "RequestSync" -- ()
	| "Train" -- (on: boolean) start or stop training
	| "Travel" -- ("plaza" | "bench") walk out into the plaza, or go back to the bench
	| "Cheat" -- (command: string, arg: string) Studio QA panel (Server.Systems.Cheats)
	-- server -> client
	| "Profile" -- (Profile)
	| "Coins" -- (number)
	| "RunUpdate" -- (RunUpdate)
	| "RunEnded" -- (RunSummary)
	| "Notice" -- (message: string)
	| "Training" -- (TrainingUpdate)

local NAMES: { EventName } = {
	"StartRun",
	"Strike",
	"EndRun",
	"PauseRun",
	"Equip",
	"Scrap",
	"SellRarity",
	"Favorite",
	"Craft",
	"Boost",
	"RequestSync",
	"Train",
	"Travel",
	"Cheat",
	"Profile",
	"Coins",
	"RunUpdate",
	"RunEnded",
	"Notice",
	"Training",
}

local FOLDER_NAME = "Remotes"

local Net = {}

local cache: { [string]: RemoteEvent } = {}

-- Server only: create the folder and every remote. Call once from init.
function Net.createAll()
	assert(RunService:IsServer(), "Net.createAll is server-only")
	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	for _, name in NAMES do
		local remote = folder:FindFirstChild(name)
		if not remote then
			remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
		cache[name] = remote :: RemoteEvent
	end
end

function Net.event(name: EventName): RemoteEvent
	local cached = cache[name]
	if cached then
		return cached
	end
	assert(not RunService:IsServer(), `remote {name} used before Net.createAll()`)
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	local remote = folder:WaitForChild(name) :: RemoteEvent
	cache[name] = remote
	return remote
end

return Net
