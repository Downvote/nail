-- The soft dark box behind an open menu: placed on its own screen from the
-- sidebar's and the pages' places, which Roblox gives in one shared space
-- (measured from under the top bar) whatever each screen's insets are.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local MenuBox = T.requireSrc("shared/Logic/MenuBox")

	local REF_HEIGHT = 941
	local function setup(screenY: number)
		return {
			-- the box's own screen covers the whole window, top bar included,
			-- so its origin is above where AbsolutePosition counts from
			screen = { x = 0, y = screenY, w = 1920, h = 1080 },
			nav = { x0 = 20, y0 = 300, x1 = 300, y1 = 800 },
			pages = { x0 = 330, y0 = 90, x1 = 1880, y1 = 980 },
			stageHeight = REF_HEIGHT, -- k = 1
			refHeight = REF_HEIGHT,
			pad = 48,
			feather = 96,
			native = 128,
		}
	end

	describe("MenuBox", function()
		it("runs the whole screen wide, its fade past both edges", function()
			local box = MenuBox.place(setup(0))
			assert(box, "placed")
			-- the 96 px fade lies just off the screen on the left and right
			expect(box.x).toBe(-96)
			expect(box.w).toBe(1920 + 2 * 96)
			expect(box.slice).toBeNear(96 / 128, 1e-9)
		end)

		it("is as wide as the screen even when the menu is narrower", function()
			-- a wide window: the stage is centred, with room either side
			local wide = setup(0)
			wide.screen = { x = 0, y = 0, w = 2560, h = 1080 }
			wide.pages = { x0 = 650, y0 = 90, x1 = 2200, y1 = 980 }
			local box = MenuBox.place(wide)
			assert(box, "placed")
			expect(box.x).toBe(-96)
			expect(box.w).toBe(2560 + 2 * 96)
		end)

		it("covers the sidebar and the pages top to bottom, plus the pad", function()
			local box = MenuBox.place(setup(0))
			assert(box, "placed")
			expect(box.y).toBe(90 - 48)
			expect(box.h).toBe((980 + 48) - (90 - 48))
		end)

		it("is placed in its own screen's space, not the menu's", function()
			-- a screen that ignores the top bar starts 58 px above the
			-- point AbsolutePosition counts from: the box moves down by that
			local flat = MenuBox.place(setup(0))
			local full = MenuBox.place(setup(-58))
			assert(flat and full, "placed")
			expect(full.y).toBe(flat.y + 58)
			expect(full.x).toBe(flat.x)
			expect(full.h).toBe(flat.h)
		end)

		it("scales the pad and the fade with the stage", function()
			local wide = setup(0)
			wide.stageHeight = REF_HEIGHT * 2 -- k = 2
			local box = MenuBox.place(wide)
			assert(box, "placed")
			expect(box.y).toBe(90 - 96)
			-- a 192 px fade from 128 px corners in the image, still past
			-- the screen's sides
			expect(box.slice).toBeNear(192 / 128, 1e-9)
			expect(box.x).toBe(-192)
		end)

		it("never lets the fade be taller than half the box", function()
			local small = setup(0)
			small.nav = { x0 = 100, y0 = 100, x1 = 110, y1 = 110 }
			small.pages = { x0 = 100, y0 = 100, x1 = 110, y1 = 110 }
			small.pad = 0
			local box = MenuBox.place(small)
			assert(box, "placed")
			expect(box.slice * 128 <= box.h / 2 + 1e-9).toBe(true)
			-- and the screen is still covered side to side
			expect(box.x).toBe(-box.slice * 128)
			expect(box.w).toBe(1920 + 2 * box.slice * 128)
		end)

		it("waits while the screen isn't laid out (a 1x1 window at startup)", function()
			local early = setup(0)
			early.screen = { x = 0, y = 0, w = 1, h = 1 }
			early.stageHeight = 0.5
			expect(MenuBox.place(early) == nil).toBe(true)
			local noStage = setup(0)
			noStage.stageHeight = 0
			expect(MenuBox.place(noStage) == nil).toBe(true)
			local noNav = setup(0)
			noNav.nav = { x0 = 20, y0 = 300, x1 = 20, y1 = 300 }
			expect(MenuBox.place(noNav) == nil).toBe(true)
		end)
	end)
end
