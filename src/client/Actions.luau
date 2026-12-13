--!strict
-- Requests the client can make. These only ask; the server decides.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local State = require(script.Parent.State)
local Fade = require(script.Parent.Fade)

local Actions = {}

local FADE_OUT = 0.35
local FADE_IN = 0.5
local TRAVEL_WAIT = 4 -- seconds to wait for the server to move us

local localPlayer = Players.LocalPlayer

local function where(): string
	return if localPlayer:GetAttribute("Where") == "plaza" then "plaza" else "bench"
end

-- Fades to black, asks the server to move us, waits until it has (the
-- Plaza controller turns its "Where" into State.outside), and fades back
-- in. Yields; true if we got there.
local function travel(to: "plaza" | "bench"): boolean
	State.travelling = true
	Fade.to(1, FADE_OUT)
	Net.event("Travel"):FireServer(to)
	local deadline = os.clock() + TRAVEL_WAIT
	while where() ~= to and os.clock() < deadline do
		task.wait(0.05)
	end
	State.setOutside(where() == "plaza")
	task.wait(0.15) -- the camera settles behind the black
	State.travelling = false
	Fade.to(0, FADE_IN)
	return where() == to
end

-- Out of the workshop into the plaza. The bench holds while you're out.
function Actions.goOutside()
	if State.outside or State.travelling or not State.profile then
		return
	end
	task.spawn(travel, "plaza")
end

-- Back to the bench from the plaza; `after` runs once we're there.
function Actions.goHome(after: (() -> ())?)
	if not State.outside or State.travelling then
		return
	end
	task.spawn(function()
		if travel("bench") and after then
			after()
		end
	end)
end

-- Star or unstar a hammer (starred ones never sell in bulk).
function Actions.favorite(hammerId: string, on: boolean)
	local profile = State.profile
	if profile then
		profile.favorites[hammerId] = if on then true else nil
		State.ProfileChanged:Fire(profile)
	end
	Net.event("Favorite"):FireServer(hammerId, on)
end

function Actions.equip(hammerId: string)
	Net.event("Equip"):FireServer(hammerId)
end

-- Sell one hammer (the remote is still called Scrap).
function Actions.scrap(hammerId: string)
	Net.event("Scrap"):FireServer(hammerId)
end

-- Sell every plain, unequipped hammer of a rarity.
function Actions.sellRarity(rarityId: string)
	Net.event("SellRarity"):FireServer(rarityId)
end

-- Craft a hammer from the stash. The server checks the recipe; the new
-- hammer shows when its copy of the profile arrives.
function Actions.craft(templateId: string)
	Net.event("Craft"):FireServer(templateId)
end

-- Boosts one recipe's materials at the bench (nil: no boost).
function Actions.boost(templateId: string?)
	Net.event("Boost"):FireServer(templateId or false)
end

-- AUTO on or off. The hammer strikes by itself (RunController) on nails
-- up to its cap; the server checks every AUTO strike (Run.canAuto).
function Actions.setAuto(on: boolean)
	State.setAuto(on)
end

return Actions
