--!strict
-- Where the soft dark box behind an open menu goes: from the screen's left
-- edge to its right edge, its fade pushed past both so the dark runs right
-- across; top to bottom it covers the sidebar and where the pages draw,
-- `pad` reference px more each side, fading out over `feather` from its
-- rim (a nine-slice of a disc whose corners are `native` px in the image).
--
-- Roblox gives every AbsolutePosition in one space, measured from under the
-- top bar whatever a screen's insets are, so a screen that ignores the top
-- bar starts above that space's origin. The box sits on its own screen, so
-- it is placed at its absolute place minus that screen's own
-- AbsolutePosition.
--
-- Pure: numbers in, numbers out (Client.Controllers.Menu reads the frames).

local MenuBox = {}

export type Rect = { x0: number, y0: number, x1: number, y1: number }
export type Screen = { x: number, y: number, w: number, h: number }
export type Input = {
	screen: Screen, -- the box's screen: AbsolutePosition and AbsoluteSize
	nav: Rect, -- the sidebar, in AbsolutePosition space
	pages: Rect, -- where the pages draw, in AbsolutePosition space
	stageHeight: number, -- the stage's AbsoluteSize.Y
	refHeight: number, -- the stage's height in reference px
	pad: number, -- reference px past the menu each side
	feather: number, -- reference px the rim fades over
	native: number, -- the fade's corner in the image's own px
}
-- offsets inside the box's screen, and its SliceScale
export type Box = { x: number, y: number, w: number, h: number, slice: number }

-- Smaller than this (px), a screen is still being laid out: at startup the
-- window can read 1x1 for a moment.
MenuBox.MIN_SCREEN = 64

local function empty(r: Rect): boolean
	return r.x1 <= r.x0 or r.y1 <= r.y0
end

-- The box, or nil while the screen, the stage or the sidebar isn't laid
-- out yet (place it again once they are).
function MenuBox.place(input: Input): Box?
	local screen = input.screen
	if screen.w < MenuBox.MIN_SCREEN or screen.h < MenuBox.MIN_SCREEN then
		return nil
	end
	if input.stageHeight <= 0 or input.refHeight <= 0 or input.native <= 0 then
		return nil
	end
	if empty(input.nav) or empty(input.pages) then
		return nil
	end
	local k = input.stageHeight / input.refHeight
	local m = input.pad * k
	local nav, pages = input.nav, input.pages
	local y0 = math.min(nav.y0, pages.y0) - m
	local y1 = math.max(nav.y1, pages.y1) + m
	local h = y1 - y0
	-- the fade's corners can't be taller than half the box
	local corner = math.min(input.feather * k, h / 2)
	-- side to side: the whole screen, and the fade just past each edge
	return {
		x = -corner,
		y = y0 - screen.y,
		w = screen.w + 2 * corner,
		h = h,
		slice = corner / input.native,
	}
end

return MenuBox
