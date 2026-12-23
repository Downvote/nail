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
local DRAW_WAIT = 4 -- and for your plot to be drawn

local localPlayer = Players.LocalPlayer

-- Where the server has us.
function Actions.where(): State.Place
	local place = localPlayer:GetAttribute("Where")
	return if place == "plaza" or place == "plot" then place else "bench"
end
local where = Actions.where

-- Whether the plot is drawn, for the fade to wait on (Controllers.Sandbox).
-- `slot`: whose, when it isn't simply yours.
Actions.plotReady = nil :: ((slot: number?) -> boolean)?

-- Fades to black, asks the server to move us, waits until it has (the
-- Plaza controller turns its "Where" into State.place), and fades back
-- in. Yields; true if we got there. `slot`: whose plot, for "plot".
local function travel(to: State.Place, slot: number?): boolean
	State.travelling = true
	Fade.to(1, FADE_OUT)
	Net.event("Travel"):FireServer(to, slot)
	local deadline = os.clock() + TRAVEL_WAIT
	while where() ~= to and os.clock() < deadline do
		task.wait(0.05)
	end
	State.setPlace(where())
	local ready = Actions.plotReady
	if where() == "plot" and ready then
		deadline = os.clock() + DRAW_WAIT
		while not ready(slot) and os.clock() < deadline do
			task.wait(0.05)
		end
	end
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

-- Out onto the sandbox's plots: your own, or the one at `slot`.
function Actions.goPlot(slot: number?)
	if State.travelling or not State.profile then
		return
	end
	if State.place == "plot" and slot == nil then
		State.setTab("sandbox")
		return
	end
	task.spawn(function()
		if travel("plot", slot) then
			State.setTab("sandbox")
		end
	end)
end

-- Back to the bench; `after` runs once we're there.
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

function Actions.setOption(key: "quickSwap" | "autoSocket" | "theme", value: boolean | string)
	Net.event("SetOption"):FireServer(key, value)
end

-- Asks for an augment in exchange for its tokens, and to put one on
-- ("" takes off the one worn); the server decides (Systems/Augments).
function Actions.exchangeAugment(id: string)
	Net.event("ExchangeAugment"):FireServer(id)
end

function Actions.equipAugment(id: string)
	Net.event("EquipAugment"):FireServer(id)
end

return Actions
