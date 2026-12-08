--!strict
-- Strike input, local prediction and the bench camera.
--
-- A strike is predicted immediately with the shared Run logic (so feedback
-- is instant), then sent to the server as "struck at server time t". The
-- server's answer replaces the prediction (see Sync).

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Run = require(Shared.Logic.Run)
local State = require(script.Parent.Parent.State)

-- Frames the raised hammer below the HUD's top stack and the nail at mid-screen.
local RUN_EYE = Vector3.new(0, 5.0, 14.5)
local RUN_LOOK = Vector3.new(0, 3.6, 0)
local MENU_EYE = Vector3.new(-6.5, 5.5, 15.5)
local MENU_LOOK = Vector3.new(-4.2, 2.8, 0)
local RUN_FOV = 50
local FRENZY_FOV = 42 -- push in on the nail during a frenzy
local MENU_FOV = 55

local RunController = {}

local localPlayer = Players.LocalPlayer
local shake = 0
local cameraCFrame: CFrame? = nil

local function nailPoint(): BasePart?
	local stationName = localPlayer:GetAttribute("Station")
	local stations = Workspace:FindFirstChild("Stations")
	if typeof(stationName) ~= "string" or not stations then
		return nil
	end
	local station = stations:FindFirstChild(stationName)
	local point = station and station:FindFirstChild("NailPoint")
	return if point and point:IsA("BasePart") then point else nil
end

function RunController.strike()
	if State.mode ~= "run" then
		return
	end
	local run, stats = State.run, State.runStats
	if not run or not stats or not run.active then
		return
	end
	local t = Workspace:GetServerTimeNow()
	if not Run.canStrike(run, t) then
		return
	end

	State.clientSeq += 1
	local outcome = Run.strike(run, t, stats)
	Net.event("Strike"):FireServer(t, State.clientSeq)
	State.hasStruck = true
	State.Struck:Fire(outcome)
	State.RunChanged:Fire(run)
end

function RunController.addShake(amount: number)
	shake = math.max(shake, amount)
end

local function onStruck(outcome: Types.StrikeOutcome)
	if outcome.snapped then
		RunController.addShake(0.45)
	elseif outcome.nailCompleted then
		RunController.addShake(0.3)
	elseif outcome.frenzy then
		RunController.addShake(0.12) -- frenzy hits come thick and fast
	elseif outcome.quality == "Perfect" then
		RunController.addShake(0.06 + 0.05 * outcome.strength)
	elseif outcome.quality == "Off" then
		RunController.addShake(0.1)
	end
end

local function updateCamera(dt: number)
	local camera = Workspace.CurrentCamera
	local point = nailPoint()
	if not camera or not point then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable

	local inRun = State.mode == "run" or State.mode == "starting"
	local base = point.Position
	local target = CFrame.lookAt(
		base + (if inRun then RUN_EYE else MENU_EYE),
		base + (if inRun then RUN_LOOK else MENU_LOOK)
	)
	local alpha = 1 - math.exp(-dt * 5)
	cameraCFrame = if cameraCFrame then cameraCFrame:Lerp(target, alpha) else target
	local run = State.run
	local frenzy = inRun and run ~= nil and run.active and Run.frenzyPhase(run, Workspace:GetServerTimeNow()) ~= nil
	local fov = if frenzy then FRENZY_FOV elseif inRun then RUN_FOV else MENU_FOV
	camera.FieldOfView += (fov - camera.FieldOfView) * alpha

	local shakeOffset = CFrame.identity
	if shake > 0.001 then
		shakeOffset = CFrame.new(
			(math.random() - 0.5) * shake,
			(math.random() - 0.5) * shake,
			0
		) * CFrame.Angles(0, 0, (math.random() - 0.5) * shake * 0.05)
		shake *= math.exp(-dt * 14)
	else
		shake = 0
	end
	camera.CFrame = (cameraCFrame :: CFrame) * shakeOffset
end

function RunController.init()
	State.Struck:Connect(onStruck)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		local inputType = input.UserInputType
		local key = input.KeyCode
		if
			inputType == Enum.UserInputType.MouseButton1
			or inputType == Enum.UserInputType.Touch
			or key == Enum.KeyCode.Space
			or key == Enum.KeyCode.ButtonA
			or key == Enum.KeyCode.ButtonR2
		then
			RunController.strike()
		end
	end)
end

function RunController.start()
	-- The bench is the whole game: no thumbstick or jump button on mobile.
	pcall(function()
		GuiService.TouchControlsEnabled = false
	end)
	RunService:BindToRenderStep("NailCamera", Enum.RenderPriority.Camera.Value + 1, updateCamera)
end

return RunController
