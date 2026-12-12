--!strict
-- Out in the plaza (Server.Systems.Plaza): turns the server's "Where"
-- attribute into State.outside; while outside, the bench's depth of field
-- is off and the touch thumbstick is back; only your own stall's door
-- prompt shows, and it takes you back in; and everyone walking the plaza
-- carries their equipped hammer slung across their back.

local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local State = require(Client.State)
local Actions = require(Client.Actions)
local HammerModel = require(Client.HammerModel)

local Plaza = {}

-- The carried hammer: drawn small, head up behind the right shoulder and
-- the grip down by the left hip, flat against the back. In the torso's
-- space (right +X, up +Y, back +Z), the hammer's head runs along
-- SLING's X, out of the back along its Y and down the handle along its Z.
local CARRY_SIZE = 0.5
local SLING = CFrame.fromMatrix(Vector3.zero, Vector3.new(0.866, -0.5, 0), Vector3.new(0, 0, 1))
local CHECK_EVERY = 0.25 -- seconds between looking for hammers to add, swap or drop
local FIRST_PERSON = 1.6 -- studs from the camera to the head: hide your own hammer

type Carried = {
	built: HammerModel.Built,
	template: string,
	depth: number, -- how far it reaches toward the back, from its head centre
	hidden: boolean,
}

local localPlayer = Players.LocalPlayer
local carried: { [Player]: Carried } = {}
local folder: Folder
local sinceCheck = 0

local function whereOf(player: Player): string
	return if player:GetAttribute("Where") == "plaza" then "plaza" else "bench"
end

---------------------------------------------------------------------------
-- Inside or out
---------------------------------------------------------------------------
local function onOutsideChanged(outside: boolean)
	local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
	if dof then
		dof.Enabled = not outside
	end
	-- the bench needs no thumbstick or jump button; the plaza does
	pcall(function()
		GuiService.TouchControlsEnabled = outside
	end)
end

---------------------------------------------------------------------------
-- Door prompts
---------------------------------------------------------------------------
local function isMine(prompt: ProximityPrompt): boolean
	local door = prompt.Parent
	return door ~= nil and door:GetAttribute("Station") == localPlayer:GetAttribute("Station")
end

local function showPrompts(plaza: Instance)
	for _, inst in plaza:GetDescendants() do
		if inst:IsA("ProximityPrompt") then
			inst.Enabled = isMine(inst)
		end
	end
end

local function watchPrompts()
	local plaza = Workspace:WaitForChild("Plaza", 60)
	if not plaza then
		return
	end
	showPrompts(plaza)
	localPlayer:GetAttributeChangedSignal("Station"):Connect(function()
		showPrompts(plaza)
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt:IsDescendantOf(plaza) and isMine(prompt) then
			Actions.goHome()
		end
	end)
end

---------------------------------------------------------------------------
-- Carried hammers
---------------------------------------------------------------------------
-- The hammer on a player's bench (the one they have equipped).
local function templateOf(player: Player): string?
	local name = player:GetAttribute("Station")
	local stations = Workspace:FindFirstChild("Stations")
	local station = if stations and typeof(name) == "string"
		then stations:FindFirstChild(name)
		else nil
	local template = if station then station:GetAttribute("HammerTemplate") else nil
	return if typeof(template) == "string" then template else nil
end

-- How far the hammer reaches along its -Y (toward the back it lies on).
local function depthOf(built: HammerModel.Built): number
	local deepest = 0.15
	for i, part in built.parts do
		if part.Transparency < 0.95 then
			local cf = built.offsets[i]
			local h = part.Size / 2
			local reach = math.abs(cf.RightVector.Y) * h.X
				+ math.abs(cf.UpVector.Y) * h.Y
				+ math.abs(cf.LookVector.Y) * h.Z
			deepest = math.max(deepest, reach - cf.Position.Y)
		end
	end
	return deepest
end

local function drop(player: Player)
	local c = carried[player]
	if c then
		c.built.model:Destroy()
		carried[player] = nil
	end
end

local function refresh(player: Player)
	local template = if whereOf(player) == "plaza" then templateOf(player) else nil
	local c = carried[player]
	if c and c.template == template then
		return
	end
	drop(player)
	if not template then
		return
	end
	local built = HammerModel.build(template, CARRY_SIZE, true)
	for _, part in built.parts do
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
	end
	built.model.Name = `Carried{player.UserId}`
	built.model.Parent = folder
	carried[player] = { built = built, template = template, depth = depthOf(built), hidden = false }
end

local function setHidden(c: Carried, hidden: boolean)
	if c.hidden == hidden then
		return
	end
	c.hidden = hidden
	for _, part in c.built.parts do
		part.LocalTransparencyModifier = if hidden then 1 else 0
	end
end

local function poseAll()
	local t = os.clock()
	local camera = Workspace.CurrentCamera
	for player, c in carried do
		local character = player.Character
		local torso = if character
			then character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
			else nil
		if torso and torso:IsA("BasePart") then
			local s = torso.Size
			local at = torso.CFrame
				* CFrame.new(s.X * 0.3, s.Y * 0.5 + 0.35, s.Z * 0.5 + c.depth + 0.05)
				* SLING
			HammerModel.pose(c.built, at, t)
			if player == localPlayer and camera then
				setHidden(c, (camera.CFrame.Position - at.Position).Magnitude < FIRST_PERSON)
			end
		end
	end
end

local function onHeartbeat(dt: number)
	sinceCheck += dt
	if sinceCheck < CHECK_EVERY then
		return
	end
	sinceCheck = 0
	for _, player in Players:GetPlayers() do
		refresh(player)
	end
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
function Plaza.init()
	folder = Instance.new("Folder")
	folder.Name = "CarriedHammers"
	folder.Parent = Workspace
	State.OutsideChanged:Connect(onOutsideChanged)
	localPlayer:GetAttributeChangedSignal("Where"):Connect(function()
		-- a respawn always starts at the bench
		State.setOutside(whereOf(localPlayer) == "plaza")
	end)
	Players.PlayerRemoving:Connect(drop)
end

function Plaza.start()
	State.setOutside(whereOf(localPlayer) == "plaza")
	onOutsideChanged(State.outside)
	task.spawn(watchPrompts)
	RunService.Heartbeat:Connect(onHeartbeat)
	-- after the characters have moved, before the frame is drawn
	RunService:BindToRenderStep("CarryHammers", Enum.RenderPriority.Character.Value + 1, poseAll)
end

return Plaza
