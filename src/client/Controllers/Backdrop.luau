--!strict
-- The painted backdrop behind your own bench, and no other.
--
-- Every bay has its own backdrop sheet (see Stations), wide enough to fill
-- a bench camera's view, but the benches stand only 64 studs apart, so each
-- sheet lies in the same plane as its neighbours' and overlaps them. Shown
-- together they fight over every pixel and flicker, worst while the camera
-- shakes. The server builds every painting switched off; this turns on the
-- one behind your bench, and turns it off again if you move to another.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Backdrop = {}

local localPlayer = Players.LocalPlayer
local shown: SurfaceGui? = nil
local token = 0

local function paintingOf(station: Instance): SurfaceGui?
	local sheet = station:WaitForChild("Backdrop", 30)
	local gui = if sheet then sheet:FindFirstChild("Painting") else nil
	return if gui and gui:IsA("SurfaceGui") then gui else nil
end

local function refresh()
	token += 1
	local mine = token
	local old = shown
	if old then
		old.Enabled = false
		shown = nil
	end
	local name = localPlayer:GetAttribute("Station")
	if typeof(name) ~= "string" then
		return
	end
	task.spawn(function()
		local stations = Workspace:WaitForChild("Stations", 30)
		local station = if stations then stations:WaitForChild(name, 30) else nil
		local gui = if station then paintingOf(station) else nil
		if mine ~= token or not gui then
			return
		end
		gui.Enabled = true
		shown = gui
	end)
end

function Backdrop.start()
	localPlayer:GetAttributeChangedSignal("Station"):Connect(refresh)
	refresh()
end

return Backdrop
