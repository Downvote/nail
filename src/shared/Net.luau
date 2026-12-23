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
	| "BuyPotion" -- (slot: number) buy one of a market offer (Logic/Market)
	| "DrinkPotion" -- (potionId: string) drink a potion held (Logic/Potions)
	| "UseRetry" -- () spend a retry credit on the nail lost last
	| "BuyRobux" -- (kind: "pass" | "starter" | "retry", id: string) prompt a Robux purchase (Systems/Store)
	| "CheckGroup" -- () look again whether the player joined the group (AUTO)
	| "SpinWheel" -- () spin the Daily Wheel (Systems/Wheel)
	| "TutorialDone" -- () the first-join tutorial was finished or skipped (Systems/Tutorial)
	| "TutorialGift" -- () the tutorial reached its build step: its three materials, once (Systems/Tutorial)
	| "BuyUpgrade" -- (upgradeId: string) buy a workshop upgrade (Logic/Upgrades)
	| "SetOption" -- (key: string, value: boolean | string) an upgrade's switch or choice (Systems/Upgrades)
	| "RingBuy" -- (node: string) buy a Growth Rings node, "ring.slot" (Logic/Rings)
	| "RingTake" -- (node: string) give a node back for its point
	| "RingInlay" -- (node: string, material: string) set a stash material in an inlay ("": take it out)
	| "RingKnot" -- (knot: string, on: boolean) switch a knot owned on or off
	| "RingLayout" -- (n: number) change to a saved layout
	| "RingReset" -- () clear the layout in use
	| "SwapSlab" -- (level: number, clientSeq: number) Two Slabs: swap this nail's slab for the other one (Run.swap)
	-- server -> client
	| "Profile" -- (Profile)
	| "RunUpdate" -- (RunUpdate)
	| "Notice" -- (message: string)
	| "RetryOffer" -- (materialId: string, until: number) a nail was lost; it can be retried until server time `until`
	| "WheelSpun" -- (segment: number, potionId: string, count: number) where the Daily Wheel stopped; segment 0: no spin (none left)
	| "Leaderboards" -- (boards: Leaderboard.Boards) every board's rows, best first (Systems/Leaderboards)
	| "UpgradeBought" -- (upgradeId: string) a workshop upgrade was just bought (its prop and theme appear)
	| "WelcomeBack" -- (report: OfflineReport) what the workshop made while the player was away

local NAMES: { EventName } = {
	"Strike",
	"Combine",
	"RequestSync",
	"Travel",
	"BuyPotion",
	"DrinkPotion",
	"UseRetry",
	"BuyRobux",
	"CheckGroup",
	"SpinWheel",
	"TutorialDone",
	"TutorialGift",
	"BuyUpgrade",
	"SetOption",
	"RingBuy",
	"RingTake",
	"RingInlay",
	"RingKnot",
	"RingLayout",
	"RingReset",
	"SwapSlab",
	"Profile",
	"RunUpdate",
	"Notice",
	"RetryOffer",
	"WheelSpun",
	"Leaderboards",
	"UpgradeBought",
	"WelcomeBack",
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
