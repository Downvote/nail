--!strict
-- Studio only (Config.STUDIO_LIGHT_STATUS): names what starts drawing over
-- the screen, for the status line's last row (Client.MotionLog, shown by
-- Client.Controllers.CourtyardMesh) and the Output. Request: a dark shape
-- that sweeps across the screen every few seconds, at every graphics level,
-- with the bench idle too ("the flashing looks like this").
--
-- A recording of it showed it darkening the HUD, the coins, the sidebar and
-- STRIKE's lettering as much as the scene behind them, but not Roblox's own
-- buttons at the top left, nor the status line (a screen at DisplayOrder
-- 100) where it passed under it: so it is drawn on one of the game's own
-- screens, over the HUD and under the status line. Every frame this asks
-- what is drawn at a few points of the screen (POINTS) and notes a picture
-- or frame on the game's screens that
--   * starts drawing over one ("came over the screen"),
--   * turns at least SOLIDER more solid there ("got more solid"), or
--   * swaps its picture there ("changed picture"),
-- with its screen and the frames it sits in ("Menu.Stage.Backdrop").
--
-- It used to watch every part in the Workspace too, a third of them each
-- frame: thousands of parts (the place doesn't stream, so the plaza is all
-- here), and so a lag in Studio ("it also seems laggier now"). The
-- recording rules the 3D scene out, so only the screen is watched (*call*):
-- a few hit tests a frame.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local MotionLog = require(script.Parent.Parent.MotionLog)

local StudioWatch = {}

local SEE_THROUGH = 0.95 -- at or past this transparency a thing can't be seen
local SOLIDER = 0.2 -- this much less see-through between frames counts
local PRINT_GAP = 2 -- seconds between Output lines for one name
local PRUNE_EVERY = 10 -- seconds
local OWN_GUI = "CourtyardStatus" -- the status line itself
-- the points looked at every frame, as shares of the screen's width and
-- height: the shape in the recording crossed the top third, then the middle,
-- then spread along the bottom
local POINTS = {
	{ 0.5, 0.15 },
	{ 0.5, 0.4 },
	{ 0.5, 0.65 },
	{ 0.3, 0.8 },
	{ 0.7, 0.8 },
}
local PATH_DEPTH = 4 -- names in a frame's label, counting up from it

-- what drew over one of the POINTS: the frame it last did, how solid it was
-- and its picture (weak: a frame that goes away is forgotten)
type Over = { drawn: number, solid: number, picture: string }
local over: { [GuiObject]: Over } = setmetatable({}, { __mode = "k" }) :: any
local ids: { [GuiObject]: string } = setmetatable({}, { __mode = "k" }) :: any
local nextId = 0
local printed: { [string]: number } = {}
local frameCount = 0

local function note(id: string, label: string, how: string, now: number)
	if MotionLog.note(id, label, how, now) then
		local last = printed[label]
		if not last or now - last >= PRINT_GAP then
			printed[label] = now
			print(string.format("[StudioWatch] %.1f s: %s %s", now, label, how))
		end
	end
end

-- How solid `gui` draws (0: not at all, 1: fully), with everything it sits
-- in shown; a group it is in fades it as well.
local function solidity(gui: GuiObject): number
	local see = gui.BackgroundTransparency
	if gui:IsA("ImageLabel") or gui:IsA("ImageButton") then
		if gui.Image ~= "" then
			see = math.min(see, gui.ImageTransparency)
		end
	elseif gui:IsA("ViewportFrame") then
		-- a 3D picture: whatever is in it can be drawn
		see = math.min(see, gui.ImageTransparency)
	end
	if gui:IsA("CanvasGroup") then
		see = 1 - (1 - see) * (1 - gui.GroupTransparency)
	end
	local node: Instance? = gui
	while node do
		if node:IsA("GuiObject") then
			if not node.Visible then
				return 0
			end
			if node ~= gui and node:IsA("CanvasGroup") then
				see = 1 - (1 - see) * (1 - node.GroupTransparency)
			end
		elseif node:IsA("LayerCollector") then
			if not node.Enabled then
				return 0
			end
			break
		end
		node = node.Parent
	end
	return if see < SEE_THROUGH then 1 - see else 0
end

-- The picture `gui` shows, and which part of it ("" for a plain frame).
local function pictureOf(gui: GuiObject): string
	if gui:IsA("ImageLabel") or gui:IsA("ImageButton") then
		local offset = gui.ImageRectOffset
		return `{gui.Image}@{offset.X},{offset.Y}`
	end
	return ""
end

-- One id for a frame, however it's noticed (so it's one sweep, not two).
local function idOf(gui: GuiObject): string
	local id = ids[gui]
	if not id then
		nextId += 1
		id = tostring(nextId)
		ids[gui] = id
	end
	return id
end

-- "Menu.Sidebar.Backdrop": the frame's screen and the frames it sits in,
-- PATH_DEPTH names at most counting up from it.
local function labelOf(gui: GuiObject): string
	local names = { gui.Name }
	local node = gui.Parent
	while node and not node:IsA("PlayerGui") and #names < PATH_DEPTH do
		table.insert(names, 1, node.Name)
		if node:IsA("LayerCollector") then
			break
		end
		node = node.Parent
	end
	return table.concat(names, ".")
end

-- Whether `gui` is on one of the game's ScreenGuis (not the status line's).
local function onGameScreen(gui: GuiObject): boolean
	local layer = gui:FindFirstAncestorWhichIsA("LayerCollector")
	return layer ~= nil and layer:IsA("ScreenGui") and layer.Name ~= OWN_GUI
end

-- What drew at `gui`'s point this frame, against what it did before. The
-- first look only learns what's there.
local function look(gui: GuiObject, now: number)
	local seen = over[gui]
	if seen and seen.drawn == frameCount then
		return -- already looked at, at another point
	end
	local solid = solidity(gui)
	if solid <= 0 then
		if seen then
			seen.solid = 0
		end
		return
	end
	local picture = pictureOf(gui)
	if frameCount > 1 then
		if not seen or seen.drawn < frameCount - 1 then
			note(idOf(gui), labelOf(gui), "came over the screen", now)
		elseif solid - seen.solid >= SOLIDER then
			note(idOf(gui), labelOf(gui), "got more solid", now)
		elseif picture ~= seen.picture then
			note(idOf(gui), labelOf(gui), "changed picture", now)
		end
	end
	if seen then
		seen.drawn = frameCount
		seen.solid = solid
		seen.picture = picture
	else
		over[gui] = { drawn = frameCount, solid = solid, picture = picture }
	end
end

local function scanPoints(playerGui: PlayerGui, camera: Camera, now: number)
	frameCount += 1
	local viewport = camera.ViewportSize
	local inset = GuiService:GetGuiInset()
	for _, point in POINTS do
		local x, y = viewport.X * point[1], viewport.Y * point[2] - inset.Y
		for _, gui in playerGui:GetGuiObjectsAtPosition(x, y) do
			if onGameScreen(gui) then
				look(gui, now)
			end
		end
	end
end

function StudioWatch.start()
	if not (RunService:IsStudio() and Config.STUDIO_LIGHT_STATUS) then
		return
	end
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local prunedAt = os.clock()
	RunService:BindToRenderStep("StudioWatch", Enum.RenderPriority.Last.Value, function()
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local now = os.clock()
		scanPoints(playerGui, cam, now)
		if now - prunedAt >= PRUNE_EVERY then
			prunedAt = now
			MotionLog.prune(now)
		end
	end)
end

return StudioWatch
