--!strict
-- A black screen over everything, faded in and out: going between the
-- bench and the plaza happens behind it.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Fade = {}

local cover: Frame? = nil
local current: Tween? = nil

local function ensure(): Frame
	if cover then
		return cover
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "Fade"
	gui.DisplayOrder = 100 -- over the menus and the HUD
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	local frame = Instance.new("Frame")
	frame.Name = "Cover"
	frame.BackgroundColor3 = Color3.new(0, 0, 0)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.Visible = false
	frame.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	cover = frame
	return frame
end

-- Fades to `opacity` (1: black) over `seconds`, and returns once there.
function Fade.to(opacity: number, seconds: number)
	local frame = ensure()
	if current then
		current:Cancel()
	end
	frame.Visible = true
	-- block clicks while the screen is dark
	frame.Active = opacity > 0
	local tween = TweenService:Create(
		frame,
		TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ BackgroundTransparency = 1 - opacity }
	)
	current = tween
	tween:Play()
	tween.Completed:Wait()
	if current == tween then
		current = nil
		frame.Visible = opacity > 0
	end
end

return Fade
