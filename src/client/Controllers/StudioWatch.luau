--!strict
-- Studio only (Config.STUDIO_LIGHT_STATUS): names whatever moves across the
-- view or comes into it, for the status line's last row (Client.MotionLog,
-- shown by Client.Controllers.CourtyardMesh) and the Output. Request: a dark
-- shape that sweeps across the screen every few seconds, at every graphics
-- level, with the bench idle too ("the flashing looks like this"). Nothing
-- the status line counted (the Lighting service, the hammer being built,
-- the courtyard being put up) had changed when it showed, so this looks at
-- everything else that can be seen:
--   parts   every part in the Workspace, a third of them each frame: one big
--           enough to see (MIN_SHARE of the view's height) that moves while
--           in view, or comes into view, or stops being see-through there
--   screen  every picture and frame on a ScreenGui that covers GUI_MIN_SHARE
--           of the screen: one that shows, moves or changes size
--   effects particles, beams, trails, fire and smoke put in the Workspace
--           in view
--   camera  the camera itself turning, moving or zooming; what it brings
--           into view then isn't counted on its own
-- It costs a millisecond or two a frame, so it never runs outside Studio.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local MotionLog = require(script.Parent.Parent.MotionLog)

local StudioWatch = {}

local SLICES = 3 -- each part is looked at every this many frames
local MIN_SHARE = 0.04 -- of the view's height: anything smaller is left out
local MOVE = 0.05 -- studs between looks that count as moving
local SEE_THROUGH = 0.95 -- at or past this transparency a thing can't be seen
local GUI_MIN_SHARE = 0.08 -- of the screen's area
local GUI_MOVE = 4 -- pixels
local GUI_LIST_EVERY = 1 -- seconds between rounds up of the big pictures and frames
local PRINT_GAP = 2 -- seconds between Output lines for one name
local PRUNE_EVERY = 10 -- seconds
local OWN_GUI = "CourtyardStatus" -- the status line itself
local CAMERA_MOVE = 0.01 -- studs, or the same in turn (radians), or degrees of zoom

type PartSeen = { id: string, label: string, pos: Vector3, shown: boolean }
type GuiSeen = { id: string, label: string, pos: Vector2, size: Vector2, shown: boolean }

local parts: { BasePart } = {}
local partSeen: { [BasePart]: PartSeen } = {}
local cursor = 0
local guis: { [GuiObject]: GuiSeen } = {}
local nextId = 0
local printed: { [string]: number } = {}
local lastView: CFrame? = nil
local lastFov = 0
local quietFor = 0 -- looks left in which a part coming into view is the camera's doing

local function newId(): string
	nextId += 1
	return tostring(nextId)
end

-- "Bench.HammerHead": the part's model (or folder) and its own name.
local function labelOf(instance: Instance): string
	local holder = instance:FindFirstAncestorWhichIsA("Model") or instance.Parent
	return if holder then `{holder.Name}.{instance.Name}` else instance.Name
end

local function note(id: string, label: string, how: string, now: number)
	if MotionLog.note(id, label, how, now) then
		local last = printed[label]
		if not last or now - last >= PRINT_GAP then
			printed[label] = now
			print(string.format("[StudioWatch] %.1f s: %s %s", now, label, how))
		end
	end
end

-- Where `point` lands in the view, if it's in front of the camera and on
-- screen, and how many pixels a thing `across` studs wide there spans.
local function onScreen(camera: Camera, point: Vector3, across: number): (boolean, number)
	local screen = camera:WorldToViewportPoint(point)
	if screen.Z <= 0 then
		return false, 0
	end
	local viewport = camera.ViewportSize
	local inside = screen.X >= 0
		and screen.X <= viewport.X
		and screen.Y >= 0
		and screen.Y <= viewport.Y
	local focal = viewport.Y / (2 * math.tan(math.rad(camera.FieldOfView) / 2))
	return inside, across * focal / screen.Z
end

local function partVisible(part: BasePart): boolean
	return part.Transparency < SEE_THROUGH and part.LocalTransparencyModifier < SEE_THROUGH
end

-- Whether `part` can be seen in the view now, and is big enough to matter.
local function partShown(camera: Camera, part: BasePart): boolean
	if not partVisible(part) then
		return false
	end
	local inside, pixels = onScreen(camera, part.Position, part.Size.Magnitude)
	return inside and pixels >= MIN_SHARE * camera.ViewportSize.Y
end

local function track(part: BasePart, camera: Camera?, known: boolean)
	if partSeen[part] then
		return
	end
	table.insert(parts, part)
	partSeen[part] = {
		id = newId(),
		label = labelOf(part),
		pos = part.Position,
		-- what was there at the start isn't news; what comes later is
		shown = known and camera ~= nil and partShown(camera, part),
	}
end

local function scanParts(camera: Camera, now: number)
	local count = #parts
	if count == 0 then
		return
	end
	for _ = 1, math.ceil(count / SLICES) do
		if #parts == 0 then
			return
		end
		cursor += 1
		if cursor > #parts then
			cursor = 1
		end
		local part = parts[cursor]
		local seen = partSeen[part]
		if not seen or not part:IsDescendantOf(Workspace) then
			-- gone: the last one takes its place
			partSeen[part] = nil
			parts[cursor] = parts[#parts]
			parts[#parts] = nil
			cursor -= 1
		else
			local pos = part.Position
			local shown = partShown(camera, part)
			if shown then
				if not seen.shown and quietFor <= 0 then
					note(seen.id, seen.label, "came into view", now)
				elseif (pos - seen.pos).Magnitude > MOVE then
					note(seen.id, seen.label, "moved", now)
				end
			end
			seen.pos = pos
			seen.shown = shown
		end
	end
end

-- Whether a picture or frame draws anything, with everything it sits in shown.
local function guiShown(gui: GuiObject): boolean
	local draws = gui.BackgroundTransparency < SEE_THROUGH
	if gui:IsA("ImageLabel") or gui:IsA("ImageButton") then
		draws = draws or (gui.Image ~= "" and gui.ImageTransparency < SEE_THROUGH)
	elseif gui:IsA("CanvasGroup") then
		draws = gui.GroupTransparency < SEE_THROUGH
	end
	if not draws then
		return false
	end
	local node: Instance? = gui
	while node do
		if node:IsA("GuiObject") then
			if not node.Visible then
				return false
			end
		elseif node:IsA("LayerCollector") then
			return node.Enabled
		end
		node = node.Parent
	end
	return false
end

-- Rounds up the pictures and frames on ScreenGuis big enough to count.
local function listGuis(playerGui: Instance, camera: Camera)
	local viewport = camera.ViewportSize
	local area = viewport.X * viewport.Y
	local keep: { [GuiObject]: true } = {}
	for _, gui in playerGui:GetDescendants() do
		if gui:IsA("GuiObject") then
			local layer = gui:FindFirstAncestorWhichIsA("LayerCollector")
			local size = gui.AbsoluteSize
			if
				layer
				and layer:IsA("ScreenGui")
				and layer.Name ~= OWN_GUI
				and size.X * size.Y >= GUI_MIN_SHARE * area
			then
				keep[gui] = true
				if not guis[gui] then
					guis[gui] = {
						id = newId(),
						label = `{layer.Name}.{gui.Name}`,
						pos = gui.AbsolutePosition,
						size = size,
						shown = guiShown(gui),
					}
				end
			end
		end
	end
	for gui in guis do
		if not keep[gui] then
			guis[gui] = nil
		end
	end
end

local function scanGuis(now: number)
	for gui, seen in guis do
		if not gui.Parent then
			guis[gui] = nil
		else
			local shown = guiShown(gui)
			local pos, size = gui.AbsolutePosition, gui.AbsoluteSize
			if shown then
				if not seen.shown then
					note(seen.id, seen.label, "came on screen", now)
				elseif
					(pos - seen.pos).Magnitude > GUI_MOVE
					or (size - seen.size).Magnitude > GUI_MOVE
				then
					note(seen.id, seen.label, "moved", now)
				end
			end
			seen.pos = pos
			seen.size = size
			seen.shown = shown
		end
	end
end

local EFFECTS = { "ParticleEmitter", "Beam", "Trail", "Fire", "Smoke", "Sparkles", "Explosion" }

local function isEffect(instance: Instance): boolean
	for _, class in EFFECTS do
		if instance:IsA(class) then
			return true
		end
	end
	return false
end

-- An effect put in the Workspace: noted if where it is shows in the view.
local function effectAdded(instance: Instance)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local holder = instance.Parent
	local at: Vector3? = nil
	if holder and holder:IsA("BasePart") then
		at = holder.Position
	elseif holder and holder:IsA("Attachment") then
		at = holder.WorldPosition
	elseif instance:IsA("Explosion") then
		at = instance.Position
	end
	if at and onScreen(camera, at, 1) then
		note(newId(), labelOf(instance), "started", os.clock())
	end
end

function StudioWatch.start()
	if not (RunService:IsStudio() and Config.STUDIO_LIGHT_STATUS) then
		return
	end
	local camera = Workspace.CurrentCamera
	for _, instance in Workspace:GetDescendants() do
		if instance:IsA("BasePart") then
			track(instance, camera, true)
		end
	end
	Workspace.DescendantAdded:Connect(function(instance: Instance)
		if instance:IsA("BasePart") then
			track(instance, nil, false)
		elseif isEffect(instance) then
			-- its holder may be placed a moment after it's parented
			task.defer(effectAdded, instance)
		end
	end)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local listedAt = -math.huge
	local prunedAt = os.clock()
	-- after the bench camera (Client.Controllers.RunController) has moved
	RunService:BindToRenderStep("StudioWatch", Enum.RenderPriority.Camera.Value + 2, function()
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local now = os.clock()
		if now - listedAt >= GUI_LIST_EVERY then
			listedAt = now
			listGuis(playerGui, cam)
		end
		local view = cam.CFrame
		if lastView then
			local turn = math.acos(math.clamp(view.LookVector:Dot(lastView.LookVector), -1, 1))
			local moved = (view.Position - lastView.Position).Magnitude
			if
				moved > CAMERA_MOVE
				or turn > CAMERA_MOVE
				or math.abs(cam.FieldOfView - lastFov) > CAMERA_MOVE
			then
				note("camera", "Camera", "moved", now)
				quietFor = SLICES + 1
			end
		end
		lastView = view
		lastFov = cam.FieldOfView
		scanParts(cam, now)
		quietFor -= 1
		scanGuis(now)
		if now - prunedAt >= PRUNE_EVERY then
			prunedAt = now
			MotionLog.prune(now)
		end
	end)
end

return StudioWatch
