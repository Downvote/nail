--!strict
-- The plaza's plants in the wind (Shared.Logic.Wind). The server tags the
-- parts that sway (each leaf clump of a tree, each pine tier, each bush
-- whole) "PlazaSway", with the world point each turns about (SwayPivot)
-- and how far it bends in a full gust in degrees (SwayBend). While you're
-- out in the plaza, twice a second the plants nearest the camera are
-- picked (up to MOST of them, within RANGE); every frame each picked part
-- is turned about its pivot by the wind at that time and place, all in one
-- BulkMoveTo. A part that drops out of the pick, and every part when you
-- go back to the bench, is set back where the server put it. The time is
-- the server's, so everyone sees the same gust in the same place.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local State = require(Client.State)
local Wind = require(ReplicatedStorage.Shared.Logic.Wind)

local WindController = {}

local TAG = "PlazaSway"
local RANGE = 160 -- studs from the camera a plant still sways
local MOST = 700 -- parts swayed at once, nearest first
local PICK_EVERY = 0.5 -- seconds between picks

type Plant = {
	part: BasePart,
	base: CFrame,
	pivot: Vector3,
	bend: number,
	seed: number,
	swaying: boolean,
}

local plants: { [BasePart]: Plant } = {}
local swaying: { Plant } = {}
-- reused every frame for BulkMoveTo
local parts: { BasePart } = {}
local frames: { CFrame } = {}
local sincePick = math.huge

local function add(inst: Instance)
	if not inst:IsA("BasePart") or plants[inst] then
		return
	end
	local pivot = inst:GetAttribute("SwayPivot")
	local bend = inst:GetAttribute("SwayBend")
	if typeof(pivot) ~= "Vector3" or typeof(bend) ~= "number" or bend <= 0 then
		return
	end
	plants[inst] = {
		part = inst,
		base = inst.CFrame,
		pivot = pivot,
		bend = bend,
		seed = Wind.seed(pivot.X, pivot.Z),
		swaying = false,
	}
end

local function remove(inst: Instance)
	local plant = plants[inst :: BasePart]
	if plant then
		plant.swaying = false
		plants[inst :: BasePart] = nil
	end
end

-- Puts every part in `list` that has stopped swaying back where it rests.
local function settle(list: { Plant })
	table.clear(parts)
	table.clear(frames)
	for _, plant in list do
		if not plant.swaying and plant.part.Parent then
			table.insert(parts, plant.part)
			table.insert(frames, plant.base)
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function stopAll()
	local was = swaying
	swaying = {}
	for _, plant in was do
		plant.swaying = false
	end
	settle(was)
end

-- The plants nearest the camera, up to MOST within RANGE.
local function pick(from: Vector3)
	local near: { Plant } = {}
	local away: { [Plant]: number } = {}
	for _, plant in plants do
		local d = (plant.pivot - from).Magnitude
		if d <= RANGE then
			table.insert(near, plant)
			away[plant] = d
		end
	end
	if #near > MOST then
		table.sort(near, function(a, b)
			return away[a] < away[b]
		end)
		for i = #near, MOST + 1, -1 do
			near[i] = nil
		end
	end
	local was = swaying
	for _, plant in was do
		plant.swaying = false
	end
	for _, plant in near do
		plant.swaying = true
	end
	swaying = near
	settle(was)
end

local function onHeartbeat(dt: number)
	if State.place ~= "plaza" then
		return
	end
	sincePick += dt
	local camera = Workspace.CurrentCamera
	if sincePick >= PICK_EVERY and camera then
		sincePick = 0
		pick(camera.CFrame.Position)
	end
	if #swaying == 0 then
		return
	end
	local t = Workspace:GetServerTimeNow()
	table.clear(parts)
	table.clear(frames)
	for _, plant in swaying do
		if plant.swaying and plant.part.Parent then
			table.insert(parts, plant.part)
			table.insert(frames, Wind.sway(plant.base, plant.pivot, plant.bend, plant.seed, t))
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function WindController.init()
	State.OutsideChanged:Connect(function(outside: boolean)
		if outside then
			sincePick = math.huge
		else
			stopAll()
		end
	end)
end

function WindController.start()
	for _, inst in CollectionService:GetTagged(TAG) do
		add(inst)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	RunService.Heartbeat:Connect(onHeartbeat)
end

return WindController
