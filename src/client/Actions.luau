--!strict
-- Requests the client can make. These only ask; the server decides.

local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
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
-- up to its cap; the server checks every AUTO strike (Run.canAuto). With
-- a group to join first (Config.GROUP_ID), turning it on asks to join
-- instead (Hud shows that), until the server says the player is in.
function Actions.setAuto(on: boolean)
	State.setAuto(on)
end

-- Whether AUTO may be used: no group set, or the server found the player
-- in it ("InGroup", Systems/Shop).
function Actions.autoAllowed(): boolean
	return Config.GROUP_ID == 0 or localPlayer:GetAttribute("InGroup") == true
end

-- Roblox's own join prompt for the group, then the server looks again.
-- Yields; true once the player is in.
function Actions.joinGroup(): boolean
	if Config.GROUP_ID == 0 then
		return true
	end
	pcall(function()
		GroupService:PromptJoinAsync(Config.GROUP_ID)
	end)
	Net.event("CheckGroup"):FireServer()
	local deadline = os.clock() + 6
	while not Actions.autoAllowed() and os.clock() < deadline do
		task.wait(0.2)
	end
	return Actions.autoAllowed()
end

-- The market and the Robux shop: each only asks (Systems/Shop,
-- Systems/Store decide).
-- `potionId`: the potion shown in the slot (the server buys nothing if the
-- market restocked in between).
function Actions.buyPotion(slot: number, potionId: string)
	Net.event("BuyPotion"):FireServer(slot, potionId)
end

function Actions.drinkPotion(potionId: string)
	Net.event("DrinkPotion"):FireServer(potionId)
end

function Actions.buyRobux(kind: "pass" | "starter" | "retry", id: string)
	Net.event("BuyRobux"):FireServer(kind, id)
end

-- Spin the Daily Wheel: the server decides where it stops (WheelSpun).
function Actions.spinWheel()
	Net.event("SpinWheel"):FireServer()
end

function Actions.useRetry()
	Net.event("UseRetry"):FireServer()
end

-- The workshop (Systems/Upgrades decides): buy an upgrade, set a switch
-- or choice it gives.
function Actions.buyUpgrade(id: string)
	Net.event("BuyUpgrade"):FireServer(id)
end

-- Growth Rings (Systems/Rings decides). `node`: "ring.slot".
function Actions.buyRing(node: string)
	Net.event("RingBuy"):FireServer(node)
end

function Actions.takeRing(node: string)
	Net.event("RingTake"):FireServer(node)
end

-- `material` nil: takes the inlay out.
function Actions.inlayRing(node: string, material: string?)
	Net.event("RingInlay"):FireServer(node, material or "")
end

function Actions.setKnot(knot: string, on: boolean)
	Net.event("RingKnot"):FireServer(knot, on)
end

function Actions.useRingLayout(n: number)
	Net.event("RingLayout"):FireServer(n)
end

function Actions.resetRings()
	Net.event("RingReset"):FireServer()
end

function Actions.setOption(key: "quickSwap" | "autoSocket" | "theme", value: boolean | string)
	Net.event("SetOption"):FireServer(key, value)
end

return Actions
