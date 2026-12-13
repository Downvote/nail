--!strict
-- Every RemoteEvent in the game, declared in one list. The server creates
-- them at startup; clients wait for them. Payload shapes are in Types.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type EventName =
	-- client -> server
	"Strike" -- (serverTime: number, clientSeq: number, auto: boolean) auto: an AUTO strike (Run.canAuto)
	| "Combine" -- (head: string, handle: string, socket: string) the hammer's parts become these stash keys, "" leaving a slot empty (Build.set)
	| "RequestSync" -- ()
	| "Travel" -- ("plaza" | "bench") walk out into the plaza, or go back to the bench
	-- server -> client
	| "Profile" -- (Profile)
	| "RunUpdate" -- (RunUpdate)
	| "Notice" -- (message: string)

local NAMES: { EventName } = {
	"Strike",
	"Combine",
	"RequestSync",
	"Travel",
	"Profile",
	"RunUpdate",
	"Notice",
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
