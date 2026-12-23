--!strict
-- Strike input, AUTO, local prediction and the bench camera.
--
-- A strike is predicted immediately with the shared Run logic (so feedback
-- is instant), then sent to the server as "struck at server time t". The
-- server's answer replaces the prediction (see Sync). With AUTO on, the
-- hammer strikes by itself each time it swings over the nail's head, on
-- nails up to its cap (Run.canAuto), wherever you are in the menus.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Run = require(Shared.Logic.Run)
local State = require(script.Parent.Parent.State)
local Actions = require(script.Parent.Parent.Actions)

-- Relative to the nail point (the plank's top centre), fitted to the
-- reference courtyard render: level, 2.27 over the plank and 12.1 in front
-- of the nail. From here the courtyard (tools/courtyard) is composed as
-- the render shows it (the render's focal length is 1009 of its 1624
-- pixels across, with the nail 812 in).
local RUN_EYE = Vector3.new(0, 2.27, 12.1)
local RUN_LOOK = Vector3.new(0, 2.27, 0)
local MENU_EYE = Vector3.new(-4.4, 2.8, 14.5)
local MENU_LOOK = Vector3.new(-2.8, 0.9, 0)
-- The render is very wide (about 3.4:1), 78 degrees across. The camera
-- keeps that whole width on screens 16:9 and wider (showing more of the
-- halls' upper frames above and the paving below than the render does),
-- and on narrower ones (4:3, a phone held upright) shows a little
-- less of the sides rather than bending into a fish-eye.
local RUN_HALF_WIDTH = 812 / 1009
local RUN_FOV_MIN, RUN_FOV_MAX = 27, 49
local MENU_FOV = 46
local COMBO_ZOOM = 4 -- degrees of field of view narrowed by a full combo bar
-- Out in the plaza the usual follow camera takes over, starting this far
-- behind and above the character, looking the way they face.
local OUTSIDE_FOV = 70
local OUTSIDE_BACK = 13
local OUTSIDE_UP = 5
-- AUTO strikes at the moment the hammer was over the head, as long as that
-- was no longer ago than this (a long frame skips a pass rather than
-- striking late).
local AUTO_LATE = 0.1

local RunController = {}

local localPlayer = Players.LocalPlayer
local shake = 0
local punch = 0 -- degrees of field of view knocked in by the last impact
local comboZoom = 0 -- eased zoom from the combo bar, in degrees
local baseFov: number? = nil
local cameraCFrame: CFrame? = nil

-- The vertical field of view that fits the render's width to `aspect`.
local function runFov(aspect: number): number
	return math.clamp(2 * math.deg(math.atan(RUN_HALF_WIDTH / aspect)), RUN_FOV_MIN, RUN_FOV_MAX)
end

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

-- Strike now (a click), or as AUTO at `at`. You strike only at the bench;
-- AUTO strikes wherever you are, on nails it can take.
function RunController.strike(auto: boolean?, at: number?)
	local run, stats = State.run, State.runStats
	if not run or not stats then
		return
	end
	if not auto and not State.working() then
		return
	end
	local t = at or Workspace:GetServerTimeNow()
	if not Run.canStrike(run, t) or (auto and not Run.canAuto(run, stats)) then
		return
	end

	State.clientSeq += 1
	local outcome = Run.strike(run, t, stats, auto)
	Net.event("Strike"):FireServer(t, State.clientSeq, auto == true)
	if not auto then
		State.hasStruck = true
	end
	State.Struck:Fire(outcome)
	State.RunChanged:Fire(run)
end

-- Two Slabs (Growth Rings): the other slab for this nail, shown at once and
-- checked by the server (Systems/Runs).
function RunController.swap()
	local run, stats = State.run, State.runStats
	if not run or not stats or not State.working() then
		return
	end
	if Run.swap(run, stats, Workspace:GetServerTimeNow()) then
		State.clientSeq += 1
		Net.event("SwapSlab"):FireServer(run.level, State.clientSeq)
		State.RunChanged:Fire(run)
	end
end

-- AUTO: strike when the hammer has just passed over the head.
local function autoStep()
	if not State.auto or State.outside or State.travelling or not Actions.autoAllowed() then
		return
	end
	local run, stats = State.run, State.runStats
	if not run or not stats or not Run.canAuto(run, stats) then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local from = math.max(run.lastStrike + Config.MIN_STRIKE_GAP, now - AUTO_LATE)
	local at = Run.nextCentre(run, from)
	if at and at <= now then
		RunController.strike(true, at)
	end
end

function RunController.addShake(amount: number)
	shake = math.max(shake, amount)
end

-- Called when your hammer lands (not when you click), so the camera kicks
-- in time with the hit. `power` (0..1) is how full the combo bar was: the
-- fuller, the harder the shake and the deeper the zoom punch.
function RunController.impact(quality: string, power: number, snapped: boolean, completed: boolean)
	local amount = if snapped
		then 0.45
		elseif completed then 0.32
		elseif quality == "Perfect" then 0.1
		elseif quality == "Good" then 0.07
		elseif quality == "Off" then 0.1
		else 0.08
	RunController.addShake(amount * (1 + 1.6 * power))
	if quality ~= "Miss" or snapped then
		punch = math.max(punch, 1 + 4 * power + (if completed then 2 else 0))
	end
end

-- In the plaza: Roblox's own follow camera, behind the character.
local function followCharacter(camera: Camera)
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if camera.CameraType ~= Enum.CameraType.Custom and root and root:IsA("BasePart") then
		-- start behind them, looking where they face
		local at = root.Position
		local back = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
		camera.CFrame = CFrame.lookAt(
			at - back * OUTSIDE_BACK + Vector3.new(0, OUTSIDE_UP, 0),
			at + Vector3.new(0, 1.5, 0)
		)
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = OUTSIDE_FOV
	end
	if humanoid and camera.CameraSubject ~= humanoid then
		camera.CameraSubject = humanoid
	end
	-- back at the bench the camera jumps straight to its place
	cameraCFrame = nil
	baseFov = nil
	shake = 0
	punch = 0
	comboZoom = 0
end

local function updateCamera(dt: number)
	local camera = Workspace.CurrentCamera
	if camera and State.outside then
		followCharacter(camera)
		return
	end
	local point = nailPoint()
	if not camera or not point then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable

	-- The Work tab is the bench itself; the other tabs pull back behind
	-- their panels.
	local atBench = State.atBench()
	local base = point.Position
	local target = CFrame.lookAt(
		base + (if atBench then RUN_EYE else MENU_EYE),
		base + (if atBench then RUN_LOOK else MENU_LOOK)
	)
	local alpha = 1 - math.exp(-dt * 5)
	cameraCFrame = if cameraCFrame then cameraCFrame:Lerp(target, alpha) else target
	local viewport = camera.ViewportSize
	local fov = if atBench then runFov(viewport.X / math.max(viewport.Y, 1)) else MENU_FOV
	local current = baseFov or fov
	current += (fov - current) * alpha
	baseFov = current

	-- The camera leans in as the combo bar fills and eases back out as it drains.
	local run = State.run
	local fill = if atBench and run then Run.comboFillAt(run, Workspace:GetServerTimeNow()) else 0
	comboZoom += (fill * COMBO_ZOOM - comboZoom) * (1 - math.exp(-dt * 3))
	camera.FieldOfView = current - comboZoom - punch
	punch *= math.exp(-dt * 11)

	-- The shake turns the camera about its own eye rather than moving it:
	-- turning by shake / 12.1 moves the nail on screen as far as sliding by
	-- `shake` would.
	local shakeOffset = CFrame.identity
	if shake > 0.001 then
		local turn = shake / RUN_EYE.Z
		shakeOffset = CFrame.Angles(
			(math.random() - 0.5) * turn,
			(math.random() - 0.5) * turn,
			(math.random() - 0.5) * shake * 0.05
		)
		shake *= math.exp(-dt * 14)
	else
		shake = 0
	end
	camera.CFrame = (cameraCFrame :: CFrame) * shakeOffset
end

function RunController.init()
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or State.outside or State.travelling then
			return -- in the plaza, space jumps and clicks are the camera's
		end
		local inputType = input.UserInputType
		local key = input.KeyCode
		if key == Enum.KeyCode.E or key == Enum.KeyCode.ButtonX then
			RunController.swap()
			return
		end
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
	RunService.Heartbeat:Connect(autoStep)
end

return RunController
