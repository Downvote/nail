-- Runs the real find banner (src/client/Controllers/RarityBanner.luau)
-- outside Roblox, with Lune's Roblox instances, and draws what it builds as
-- an HTML page: one banner per rarity, each on the top of a 1920 x 1080
-- screen. A check that the controller runs and lays out as meant; the
-- slab's 3D view is drawn as a plain plank.
--
-- Usage (from the repo root), through tools/uipreview/banner.sh:
--   lune run tools/uipreview/banner strings OUT.json
--       writes the lettering it needs measured
--   lune run tools/uipreview/banner html WIDTHS.json OUT.html
--       builds every rarity's banner with those widths, writes the page
--       (its images point at ATLAS_URL, filled in by shoot.cjs)
-- State, Forge (its slab view, font and falloff) and Sounds are stand-ins;
-- UI, the shared logic, the texture ids and BannerAtlas are the real ones.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local task = require("@lune/task")

local Instance, UDim2, UDim, Vector2, Color3 =
	roblox.Instance, roblox.UDim2, roblox.UDim, roblox.Vector2, roblox.Color3
local SCREEN = Vector2.new(1920, 1080)

local mode = process.args[1]

---------------------------------------------------------------------------
-- Signals and services
---------------------------------------------------------------------------
local function signal()
	local handlers = {}
	return {
		Connect = function(_, fn)
			table.insert(handlers, fn)
			return { Disconnect = function() end }
		end,
		Wait = function()
			task.wait()
		end,
		Fire = function(_, ...)
			for _, fn in handlers do
				fn(...)
			end
		end,
		handlers = handlers,
	}
end

local widths: { [string]: number } = {}
local asked: { [string]: boolean } = {}

local renderStepped = signal()
local playerGui = Instance.new("Folder")
local services = {
	ReplicatedStorage = {},
	RunService = { RenderStepped = renderStepped, Heartbeat = signal() },
	TextService = {
		GetTextBoundsAsync = function(_, params)
			local key = `{params.Size}|{params.Text}`
			asked[key] = true
			local w = widths[key]
			if not w then
				error("not measured")
			end
			return Vector2.new(w, params.Size)
		end,
	},
	-- tweens land at once
	TweenService = {
		Create = function(_, object, _info, goal)
			local done = signal()
			return {
				Completed = done,
				Play = function()
					for key, value in goal do
						object[key] = value
					end
					done:Fire()
				end,
				Cancel = function() end,
			}
		end,
	},
	Workspace = { CurrentCamera = { ViewportSize = SCREEN } },
	Players = {
		LocalPlayer = {
			WaitForChild = function()
				return playerGui
			end,
		},
	},
	UserInputService = { TouchEnabled = false },
}
local game = {
	GetService = function(_, name)
		return services[name] or {}
	end,
}

---------------------------------------------------------------------------
-- Modules: the real ones from src/, a few stand-ins
---------------------------------------------------------------------------
local PATH = {}
local loaded: { [string]: any } = {}
local makeInstance: (path: string) -> any
local stubs: { [string]: any } = {}

-- src/ indexed up front (fs calls yield, and metamethods can't): an
-- instance path -> its module file, or "" for a plain folder
local tree: { [string]: string } = {}
local function scan(dir: string)
	tree[dir] = tree[dir] or ""
	for _, entry in fs.readDir(dir) do
		local full = `{dir}/{entry}`
		if fs.isDir(full) then
			scan(full)
		elseif entry:match("%.luau$") then
			local stem = entry:gsub("%.luau$", ""):gsub("%.server$", ""):gsub("%.client$", "")
			if stem == "init" then
				tree[dir] = full
			else
				tree[`{dir}/{stem}`] = full
			end
		end
	end
end
scan("src")

local function exists(path: string): string?
	return tree[path]
end

makeInstance = function(path: string)
	return setmetatable({ [PATH] = path }, {
		__index = function(_, key)
			if key == "Parent" then
				return makeInstance(path:match("^(.*)/[^/]+$") or path)
			elseif key == "Name" then
				return path:match("([^/]+)$")
			end
			local child = `{path}/{key}`
			if stubs[child] or exists(child) then
				return makeInstance(child)
			end
			error(`{key} is not a valid member of {path}`, 2)
		end,
	})
end
services.ReplicatedStorage.Shared = makeInstance("src/shared")

local function fakeRequire(target: any): any
	local path = rawget(target, PATH)
	if stubs[path] then
		return stubs[path]
	end
	local file = exists(path)
	assert(file and file ~= "", `no module at {path}`)
	if loaded[file] ~= nil then
		return loaded[file]
	end
	local chunk = luau.load(fs.readFile(file), {
		debugName = file,
		environment = {
			script = makeInstance(path),
			require = fakeRequire,
			game = game,
			task = task,
			Instance = Instance,
			UDim2 = UDim2,
			UDim = UDim,
			Vector2 = Vector2,
			Vector3 = roblox.Vector3,
			CFrame = roblox.CFrame,
			Color3 = Color3,
			ColorSequence = roblox.ColorSequence,
			ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
			NumberSequence = roblox.NumberSequence,
			NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
			NumberRange = roblox.NumberRange,
			Enum = roblox.Enum,
			Font = roblox.Font,
			Random = roblox.Random,
			TweenInfo = {
				new = function(...)
					return { ... }
				end,
			},
		},
	})
	local result = chunk()
	loaded[file] = result
	return result
end

local State = {
	RunChanged = signal(),
	TabChanged = signal(),
	OutsideChanged = signal(),
	run = nil,
	atBench = function()
		return true
	end,
}
stubs["src/client/State"] = State
stubs["src/client/Sounds"] = { play = function() end }
stubs["src/client/Forge"] = {
	Fonts = { round = roblox.Font.new("rbxasset://fonts/families/FredokaOne.json") },
	showSlab = function(_material, aspect, props)
		local view = Instance.new("ViewportFrame")
		view.BackgroundTransparency = 1
		for key, value in props do
			if key ~= "Parent" then
				view[key] = value
			end
		end
		view:SetAttribute("Aspect", aspect)
		view.Parent = props.Parent
		return view
	end,
	icon = function(_name, props)
		local box = Instance.new("Frame")
		box.Name = "Icon"
		box.Position, box.Size, box.Parent = props.Position, props.Size, props.Parent
		return box
	end,
	softFalloff = function(peak)
		return roblox.NumberSequence.new(peak, 1)
	end,
}

local Config = fakeRequire(makeInstance("src/shared/Config"))
local Materials = fakeRequire(makeInstance("src/shared/Logic/Materials"))
local Format = fakeRequire(makeInstance("src/shared/Logic/Format"))
local Banner = fakeRequire(makeInstance("src/client/Controllers/RarityBanner"))

-- the first (commonest) material of each rarity
local picks = {}
for _, rarity in Config.RARITIES do
	for _, material in Config.MATERIALS do
		if not material.boss and Materials.rarity(material).id == rarity.id then
			table.insert(picks, material)
			break
		end
	end
end

if mode == "strings" then
	local list = {}
	local layout = fakeRequire(makeInstance("src/client/BannerAtlas")).LAYOUT
	for _, material in picks do
		table.insert(list, { material.name, layout.nameSize })
		table.insert(list, { Format.chance(material.chance), layout.chanceSize })
	end
	fs.writeFile(process.args[2], serde.encode("json", list))
	return
end

widths = serde.decode("json", fs.readFile(process.args[2]))
local atlasUrl = "ATLAS_URL"

---------------------------------------------------------------------------
-- Drawing the instance tree as HTML
---------------------------------------------------------------------------
local function rgba(color: any, transparency: number): string
	return string.format(
		"rgba(%d,%d,%d,%.3f)",
		math.round(color.R * 255),
		math.round(color.G * 255),
		math.round(color.B * 255),
		1 - transparency
	)
end

local function gradientCss(gradient: any, base: any, transparency: number): string
	local stops = {}
	for _, key in gradient.Color.Keypoints do
		local c = key.Value
		local mixed = Color3.new(c.R * base.R, c.G * base.G, c.B * base.B)
		table.insert(stops, `{rgba(mixed, transparency)} {key.Time * 100}%`)
	end
	if gradient.Type == roblox.Enum.GradientType.Radial then
		local fade = gradient.Transparency.Keypoints
		local c = gradient.Color.Keypoints[1].Value
		local parts = {}
		for _, key in fade do
			local alpha = 1 - (1 - key.Value) * (1 - transparency)
			table.insert(
				parts,
				`{rgba(Color3.new(c.R * base.R, c.G * base.G, c.B * base.B), 1 - alpha)} {key.Time * 70.7}%`
			)
		end
		return `radial-gradient(circle, {table.concat(parts, ", ")})`
	end
	return `linear-gradient({gradient.Rotation + 90}deg, {table.concat(stops, ", ")})`
end

local function sizeOf(object: any, parentSize: any): any
	return Vector2.new(
		object.Size.X.Scale * parentSize.X + object.Size.X.Offset,
		object.Size.Y.Scale * parentSize.Y + object.Size.Y.Offset
	)
end

local function draw(object: any, parentSize: any): string
	if not object:IsA("GuiObject") or not object.Visible then
		return ""
	end
	local size = sizeOf(object, parentSize)
	local x = object.Position.X.Scale * parentSize.X
		+ object.Position.X.Offset
		- object.AnchorPoint.X * size.X
	local y = object.Position.Y.Scale * parentSize.Y
		+ object.Position.Y.Offset
		- object.AnchorPoint.Y * size.Y
	local style = {
		"position:absolute",
		`left:{x}px`,
		`top:{y}px`,
		`width:{size.X}px`,
		`height:{size.Y}px`,
		`z-index:{object.ZIndex}`,
	}
	local transforms = {}
	local uiScale = object:FindFirstChildOfClass("UIScale")
	if uiScale and uiScale.Scale ~= 1 then
		table.insert(transforms, `scale({uiScale.Scale})`)
	end
	if object.Rotation ~= 0 then
		table.insert(transforms, `rotate({object.Rotation}deg)`)
	end
	if #transforms > 0 then
		table.insert(style, `transform:{table.concat(transforms, " ")}`)
		table.insert(
			style,
			`transform-origin:{object.AnchorPoint.X * 100}% {object.AnchorPoint.Y * 100}%`
		)
	end
	local corner = object:FindFirstChildOfClass("UICorner")
	if corner then
		local r = corner.CornerRadius.Scale * math.min(size.X, size.Y) + corner.CornerRadius.Offset
		table.insert(style, `border-radius:{math.min(r, math.min(size.X, size.Y) / 2)}px`)
	end
	local inner = ""
	local gradient = object:FindFirstChildOfClass("UIGradient")
	if object.BackgroundTransparency < 1 then
		if gradient then
			table.insert(
				style,
				`background:{gradientCss(
					gradient,
					object.BackgroundColor3,
					object.BackgroundTransparency
				)}`
			)
		else
			table.insert(
				style,
				`background:{rgba(object.BackgroundColor3, object.BackgroundTransparency)}`
			)
		end
	end
	local stroke = object:FindFirstChildOfClass("UIStroke")
	if object:IsA("TextLabel") then
		table.insert(style, "display:flex;align-items:center;white-space:nowrap")
		table.insert(
			style,
			`font:400 {object.TextSize}px/1 BannerFont;font-variation-settings:'wght' 600;color:{rgba(
				object.TextColor3,
				object.TextTransparency
			)}`
		)
		if stroke then
			table.insert(
				style,
				`-webkit-text-stroke:{2 * stroke.Thickness}px {rgba(
					stroke.Color,
					stroke.Transparency
				)};paint-order:stroke fill`
			)
		end
		inner = object.Text
	elseif stroke then
		table.insert(
			style,
			`box-shadow:0 0 0 {stroke.Thickness}px {rgba(stroke.Color, stroke.Transparency)}`
		)
	end
	if object:IsA("ImageLabel") then
		local rect, rectSize = object.ImageRectOffset, object.ImageRectSize
		local sx, sy = size.X / rectSize.X, size.Y / rectSize.Y
		local bg =
			`url({atlasUrl}) -{rect.X * sx}px -{rect.Y * sy}px / {1024 * sx}px {1024 * sy}px no-repeat`
		local tint = object.ImageColor3
		if tint.R < 1 or tint.G < 1 or tint.B < 1 then
			inner = `<div style="position:absolute;inset:0;background:{bg}"></div>`
				.. `<div style="position:absolute;inset:0;background:{rgba(tint, 0)};mix-blend-mode:multiply;-webkit-mask:{bg}"></div>`
		else
			table.insert(style, `background:{bg}`)
		end
	end
	if object:IsA("ViewportFrame") then
		inner = `<svg width="100%" height="100%" viewBox="0 0 54 38"><g stroke="#5A2C0E" stroke-width="1.2" stroke-linejoin="round">`
			.. `<path d="M4,20 L30,8 L50,15 L24,28Z" fill="#B9B3AA"/><path d="M4,20 L24,28 L24,32 L4,24Z" fill="#7C7670"/>`
			.. `<path d="M24,28 L50,15 L50,19 L24,32Z" fill="#9A948C"/></g></svg>`
	end
	local children = {}
	for _, child in object:GetChildren() do
		table.insert(children, draw(child, size))
	end
	return `<div data-name="{object.Name}" style="{table.concat(style, ";")}">{inner}{table.concat(
		children
	)}</div>`
end

local function drawScreen(gui: any): string
	local parts = {}
	for _, child in gui:GetChildren() do
		table.insert(parts, draw(child, SCREEN))
	end
	return table.concat(parts)
end

---------------------------------------------------------------------------
-- Run it: one material per rarity
---------------------------------------------------------------------------
Banner.init()
Banner.start()
local gui = playerGui:FindFirstChild("RarityBanner")
assert(gui, "the banner made no ScreenGui")
assert(
	gui.ScreenInsets == roblox.Enum.ScreenInsets.DeviceSafeInsets,
	"the banner should use the device's safe area"
)

local screens = {}
for level, material in picks do
	State.run = { active = true, level = level, material = material.id }
	State.RunChanged:Fire(State.run)
	task.wait() -- the show runs in its own thread
	for _, handler in renderStepped.handlers do
		handler(1 / 60)
	end
	local banners = 0
	for _, child in gui:GetChildren() do
		if child.Name == "Banner" then
			banners += 1
		end
	end
	assert(banners == 1, `{banners} banners showing for {material.name}`)
	table.insert(
		screens,
		`<div class="screen"><div class="label">{Materials.rarity(material).id}: {material.name}</div>{drawScreen(
			gui
		)}</div>`
	)
end
-- the same material on the next nail keeps its banner; a boss's takes it away
local function banners(): { any }
	local out = {}
	for _, child in gui:GetChildren() do
		if child.Name == "Banner" then
			table.insert(out, child)
		end
	end
	return out
end
local before = banners()[1]
State.run = { active = true, level = #picks + 1, material = picks[#picks].id }
State.RunChanged:Fire(State.run)
task.wait()
assert(#banners() == 1 and banners()[1] == before, "the same material should keep its banner")
for _, material in Config.MATERIALS do
	if material.boss then
		State.run = { active = true, level = #picks + 2, material = material.id }
		State.RunChanged:Fire(State.run)
		task.wait()
		assert(#banners() == 0, "a boss's material should take the banner away")
		break
	end
end

local missing = {}
for key in asked do
	if not widths[key] then
		table.insert(missing, key)
	end
end
assert(#missing == 0, `unmeasured: {table.concat(missing, ", ")}`)

fs.writeFile(
	process.args[3],
	`<html><head><style>BANNER_FONT body\{margin:0;background:#222\} .screen\{position:relative;width:1920px;height:260px;overflow:hidden;`
		.. `background:linear-gradient(180deg,#7EC8F4,#F0B080 160%);margin-bottom:6px\} .label\{position:absolute;left:12px;top:8px;font:16px sans-serif;color:#222\}</style></head>`
		.. `<body>{table.concat(screens)}</body></html>`
)
print(`banner preview: {#screens} rarities`)
