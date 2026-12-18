--!strict
-- The menus' forge-made surfaces (the mockups' M1): what each button is
-- faced with, and the numbers Client.Skin needs to lay it. Pure data and
-- arithmetic, so the specs can check it.
--
-- A face is a texture (UiWood, UiWoodDark, UiBrass) cut to the button's
-- size at `display` reference px per 512 image px, a vertical wash over it
-- (the mockup's CSS gradient), a bevel (a lit band along the top edge and a
-- dark one along the bottom, `px` reference px tall) and a soft drop shadow
-- `y` px down, blurred over `blur` px, `alpha` dark. Wood for buttons;
-- brass for the chosen one and the main action; a green-glazed metal for
-- Robux; bleached, flatter wood for one not ready yet.
--
-- Request: "The wood buttons on the ui is nice, add textures to other
-- buttons as well, but no need to change seperators for it. No need for
-- nails on the corners of boxes too."

local SkinLook = {}

export type Name =
	"wood"
	| "woodDark"
	| "brass"
	| "glaze"
	| "bleach"
	| "plateGold"
	| "plateWood"
	| "plateGreen"
	| "plateGrey"
-- a colour stop: where (0 top .. 1 bottom), the colour (0..255) and how
-- opaque it is (0..1)
export type Stop = { t: number, r: number, g: number, b: number, a: number }
export type Band = { px: number, r: number, g: number, b: number, a: number }
export type Drop = { y: number, blur: number, alpha: number }
export type Skin = {
	image: string, -- a TextureIds name
	display: number, -- reference px the 512-px image spans
	wash: { Stop },
	top: Band,
	bottom: Band,
	drop: Drop,
	-- a painted pill (the references' buttons) drawn nine-slice instead of
	-- the grain and wash: a TextureIds name, its slice centre in image px,
	-- and the image's height (its corners are half of it)
	plate: string?,
}

-- every face image is this many pixels square
SkinLook.NATIVE = 512

local function stop(t: number, r: number, g: number, b: number, a: number): Stop
	return { t = t, r = r, g = g, b = b, a = a }
end
local function band(px: number, r: number, g: number, b: number, a: number): Band
	return { px = px, r = r, g = g, b = b, a = a }
end

local WOOD_WASH = {
	stop(0, 255, 214, 160, 0.10),
	stop(0.2, 0, 0, 0, 0),
	stop(0.7, 0, 0, 0, 0.16),
	stop(1, 0, 0, 0, 0.34),
}

-- A painted plate: no grain or wash of its own (the image carries both),
-- and a tight drop shadow round its ends (Client.Skin: the shadow's fade
-- spans the whole round end, so it is drawn darker to show as much).
local function plate(image: string): Skin
	return {
		image = image,
		display = 512,
		wash = { stop(0, 0, 0, 0, 0), stop(1, 0, 0, 0, 0) },
		top = band(1, 0, 0, 0, 0),
		bottom = band(1, 0, 0, 0, 0),
		drop = { y = 3, blur = 6, alpha = 0.85 },
		plate = image,
	}
end

SkinLook.SKINS = {
	-- the sidebar's tabs
	wood = {
		image = "UiWood",
		display = 520,
		wash = WOOD_WASH,
		top = band(2, 255, 226, 180, 0.20),
		bottom = band(3, 0, 0, 0, 0.40),
		drop = { y = 5, blur = 10, alpha = 0.30 },
	},
	-- every other button, and the chips' backs under a sliding highlight
	woodDark = {
		image = "UiWoodDark",
		display = 420,
		wash = WOOD_WASH,
		top = band(2, 255, 226, 180, 0.20),
		bottom = band(3, 0, 0, 0, 0.40),
		drop = { y = 5, blur = 10, alpha = 0.30 },
	},
	brass = {
		image = "UiBrass",
		display = 640,
		wash = {
			stop(0, 255, 240, 170, 0.62),
			stop(0.42, 255, 212, 96, 0.30),
			stop(1, 160, 96, 16, 0.30),
		},
		top = band(2, 255, 252, 226, 0.75),
		bottom = band(3, 120, 66, 8, 0.55),
		drop = { y = 5, blur = 12, alpha = 0.30 },
	},
	glaze = {
		image = "UiBrass",
		display = 640,
		wash = {
			stop(0, 168, 232, 110, 0.78),
			stop(0.45, 110, 186, 58, 0.70),
			stop(1, 58, 120, 24, 0.82),
		},
		top = band(2, 226, 255, 200, 0.65),
		bottom = band(3, 30, 70, 10, 0.55),
		drop = { y = 5, blur = 12, alpha = 0.30 },
	},
	bleach = {
		image = "UiWoodDark",
		display = 420,
		wash = { stop(0, 204, 186, 166, 0.80), stop(1, 160, 138, 120, 0.86) },
		top = band(2, 255, 240, 220, 0.25),
		bottom = band(3, 0, 0, 0, 0.22),
		drop = { y = 4, blur = 8, alpha = 0.22 },
	},
	-- the seven UI references' buttons (tools/ui_art/refart.py): glossy
	-- gold, brown wood, green glaze and a disabled grey, each painted whole
	plateGold = plate("RefPillGold"),
	plateWood = plate("RefPillWood"),
	plateGreen = plate("RefPillGreen"),
	plateGrey = plate("RefPillGrey"),
} :: { [Name]: Skin }

-- The plates' nine-slice: the painted pills are PLATE.w x PLATE.h image
-- px with round ends PLATE.h / 2 wide; only the middle columns stretch.
SkinLook.PLATE = { w = 256, h = 104, x0 = 52, y0 = 50, x1 = 204, y1 = 54 }

-- The face each of Forge's pill looks wears (the references' plates:
-- request "Follow these uis as closely as possible").
SkinLook.FOR_STYLE = {
	gold = "plateGold",
	yolk = "plateGold",
	green = "plateGreen",
	beige = "plateGrey",
	side = "plateWood",
	dark = "plateWood",
	tab = "plateWood",
	chip = "plateWood",
	grey = "plateWood",
} :: { [string]: Name }

-- How far a plate's slices scale for a face `w` x `h` px whose corners
-- are `corner` px round: its round ends become the corners, never more
-- than half the face's height or width.
function SkinLook.plateScale(w: number, h: number, corner: number): number
	local radius = math.min(corner, h / 2, w / 2)
	return math.max(radius, 1) / (SkinLook.PLATE.h / 2)
end

-- A slider's backs (the chips under the yellow) show a little more grain.
SkinLook.BACK_DISPLAY = 380

-- A stable number from a name (the mockup's per-button hash), so each
-- button shows its own part of the texture and keeps it.
function SkinLook.seed(text: string): number
	local h = 0
	for i = 1, #text do
		h = (h * 31 + string.byte(text, i)) % 4294967296
	end
	return h
end

-- The part of the texture a `w` x `h` reference-px face shows: offset and
-- size in image px. The size keeps the texture at `display` px per image;
-- a face too big for the image takes all of it, scaled up evenly. The
-- offset comes from `seed`, inside the image.
function SkinLook.crop(
	skin: Skin,
	w: number,
	h: number,
	seed: number,
	display: number?
): (number, number, number, number)
	local per = SkinLook.NATIVE / (display or skin.display)
	local cw, ch = math.max(1, w * per), math.max(1, h * per)
	local fit = math.min(1, SkinLook.NATIVE / cw, SkinLook.NATIVE / ch)
	cw, ch = cw * fit, ch * fit
	local spareX = math.floor(SkinLook.NATIVE - cw)
	local spareY = math.floor(SkinLook.NATIVE - ch)
	local ox = if spareX > 0 then seed % (spareX + 1) else 0
	local oy = if spareY > 0 then (seed // 512) % (spareY + 1) else 0
	return ox, oy, cw, ch
end

-- The wash's colour at `t`, premultiplied (r, g, b times a) and its alpha,
-- interpolated between its stops as CSS does.
local function washAt(wash: { Stop }, t: number): (number, number, number, number)
	local first, last = wash[1], wash[#wash]
	if t <= first.t then
		return first.r * first.a, first.g * first.a, first.b * first.a, first.a
	end
	for i = 1, #wash - 1 do
		local s0, s1 = wash[i], wash[i + 1]
		if t <= s1.t then
			local u = if s1.t > s0.t then (t - s0.t) / (s1.t - s0.t) else 1
			local function mix(a: number, b: number): number
				return a + (b - a) * u
			end
			return mix(s0.r * s0.a, s1.r * s1.a),
				mix(s0.g * s0.a, s1.g * s1.a),
				mix(s0.b * s0.a, s1.b * s1.a),
				mix(s0.a, s1.a)
		end
	end
	return last.r * last.a, last.g * last.a, last.b * last.a, last.a
end

-- One layer over the texture that looks like the wash with the bevel's
-- bands over it, for a face `height` reference px tall: stops from top to
-- bottom, at most 20 (a UIGradient's limit), times strictly rising.
function SkinLook.tint(skin: Skin, height: number): { Stop }
	local h = math.max(height, 8)
	local topEnd = math.min(skin.top.px / h, 0.3)
	local bottomStart = math.max(1 - skin.bottom.px / h, 0.7)
	local eps = 0.001
	local times = { 0, topEnd, topEnd + eps }
	for _, s in skin.wash do
		if s.t > topEnd + eps and s.t < bottomStart - eps then
			table.insert(times, s.t)
		end
	end
	table.insert(times, bottomStart - eps)
	table.insert(times, bottomStart)
	table.insert(times, 1)
	local out: { Stop } = {}
	for i, t in times do
		local r, g, b, a = washAt(skin.wash, t)
		-- the bands: the top one down to topEnd, the bottom one from
		-- bottomStart (each sample is on one side of its edge)
		local bandHere: Band? = if t <= topEnd and i <= 2
			then skin.top
			elseif t >= bottomStart and i >= #times - 1 then skin.bottom
			else nil
		if bandHere then
			local ba = bandHere.a
			r = bandHere.r * ba + r * (1 - ba)
			g = bandHere.g * ba + g * (1 - ba)
			b = bandHere.b * ba + b * (1 - ba)
			a = ba + a * (1 - ba)
		end
		if a > 1e-6 then
			out[i] = stop(t, r / a, g / a, b / a, a)
		else
			out[i] = stop(t, 0, 0, 0, 0)
		end
	end
	return out
end

return SkinLook
