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

-- Combine: the hammer's parts become `picks` (a slot without one empty),
-- its old parts going back to the stash. The server checks it
-- (Build.canSet); the hammer changes when its profile arrives.
function Actions.combine(picks: { head: string?, handle: string?, socket: string? })
	Net.event("Combine"):FireServer(picks.head or "", picks.handle or "", picks.socket or "")
end

-- AUTO on or off. The hammer strikes by itself (RunController) on nails
-- up to its cap; the server checks every AUTO strike (Run.canAuto).
function Actions.setAuto(on: boolean)
	State.setAuto(on)
end

return Actions
