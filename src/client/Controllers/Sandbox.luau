--!strict
-- Out on your plot (request: "Make a sandbox. Players can put down
-- materials they break as blocks like in minecraft, and craft functional
-- items"). Starts the sandbox's parts and runs them while you are there:
--   World     every plot's blocks, drawn from what the server sends
--   Build     pointing, placing, breaking, painting, using
--   Works     what pads, lifts, fans, bells and wings do
--   Ships     flying one
--   Critters  what the spawners bring
--   Sky       time of day and weather
--   Bar       the hotbar
-- The backpack page is Screens.SandboxPage; the server's side is
-- Systems/Sandbox, which decides everything.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Items = require(Shared.SandboxItems)
local Client = script.Parent.Parent
local State = require(Client.State)
local Actions = require(Client.Actions)
local SandboxPage = require(Client.Screens.SandboxPage)
local World = require(Client.Sandbox.World)
local Build = require(Client.Sandbox.Build)
local Works = require(Client.Sandbox.Works)
local Ships = require(Client.Sandbox.Ships)
local Critters = require(Client.Sandbox.Critters)
local Sky = require(Client.Sandbox.Sky)
local Bar = require(Client.Sandbox.Bar)

local Sandbox = {}

-- Behind the black on the way out, more of each frame goes to drawing.
local RUSH = 0.02

-- Counts the server changed: {id: how many now}.
local function onStock(materials: unknown, items: unknown)
	local profile = State.profile
	if not profile then
		return
	end
	local function take(into: { [string]: number }, from: unknown)
		if type(from) == "table" then
			for id, count in from :: { [any]: any } do
				if type(id) == "string" and type(count) == "number" then
					into[id] = if count > 0 then count else nil :: any
				end
			end
		end
	end
	take(profile.materials, materials)
	take(profile.sandbox.items, items)
	State.StockChanged:Fire()
end

-- What a used thing does that the server has no part in.
local function onUsed(site: World.Site, home: number)
	local cell = site.plot.cells[home]
	local item = if cell then Items.get(cell.id) else nil
	if not item then
		return
	end
	if item.use == "bench" then
		SandboxPage.open("craft")
	elseif item.use == "way" then
		SandboxPage.travel(site, home)
	elseif item.id == "@cannon" then
		Works.fire(site, home)
	end
end

local function stop()
	Build.stop()
	Works.stop()
	Critters.stop()
	Sky.stop()
	World.leave()
end

function Sandbox.init()
	if not Config.SANDBOX_ENABLED then
		return
	end
	World.init()
	Build.init()
	Works.init()
	Critters.init()
	Sky.init()
	Bar.init()
	Actions.plotReady = World.settled
	Build.openBag = function()
		SandboxPage.open("blocks")
	end
	Bar.openPage = SandboxPage.open
	Build.Used:Connect(onUsed)
	Net.event("PlotStock").OnClientEvent:Connect(onStock)
	State.PlaceChanged:Connect(function(place: State.Place)
		if place == "plot" then
			Build.fill()
			Bar.welcome()
		else
			stop()
		end
	end)
end

function Sandbox.start()
	if not Config.SANDBOX_ENABLED then
		return
	end
	World.start()
	RunService.RenderStepped:Connect(function(dt: number)
		if State.place == "plot" then
			local camera = Workspace.CurrentCamera
			if camera then
				World.frame(dt, camera.CFrame.Position, if State.travelling then RUSH else nil)
			end
			Build.frame()
			Critters.step(dt)
			Sky.step(dt)
		end
		Bar.frame()
	end)
	RunService.PreSimulation:Connect(function(dt: number)
		if State.place == "plot" then
			Works.step(dt)
			Ships.step(dt)
		end
	end)
end

return Sandbox
