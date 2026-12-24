-- Which copy of the Christmas set your courtyard wears (Logic/Decorations,
-- Client.Controllers.Christmas).
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local Decorations = T.requireSrc("shared/Logic/Decorations")

	local function at(over: { [string]: boolean }): string?
		local state = { christmas = true, outside = false, courtyard = true, even = false }
		for key, value in over do
			(state :: any)[key] = value
		end
		return Decorations.copy(state)
	end

	describe("Decorations.copy", function()
		it("follows the courtyard's light", function()
			expect(at({})).toBe("live")
			expect(at({ even = true })).toBe("baked")
		end)

		it("shows nothing once Christmas is over", function()
			expect(at({ christmas = false })).toBe(nil)
			expect(at({ christmas = false, even = true })).toBe(nil)
		end)

		it("shows nothing in the plaza, or round the stand-in scenery", function()
			expect(at({ outside = true })).toBe(nil)
			expect(at({ courtyard = false })).toBe(nil)
		end)
	end)

	describe("Decorations.glow", function()
		it("keeps a light's colour under the live light", function()
			expect(Decorations.glow(1)).toBeNear(1, 1e-9)
		end)

		it("dims it by what the even light's exposure adds", function()
			-- exposure 2 doubles the light: the colour gives that back
			expect(Decorations.glow(2) ^ 2.2 * 2).toBeNear(1, 1e-9)
		end)
	end)

	describe("Decorations.shows", function()
		it("shows everything when the pictures loaded", function()
			expect(Decorations.shows("Decor", {})).toBe(true)
			expect(Decorations.shows("Snow", {})).toBe(true)
		end)

		-- an image still in moderation loads as nothing: bare grey
		-- decorations would show; plain white snow is still snow
		it("leaves out the decorations without their paint, not the snow", function()
			expect(Decorations.shows("Decor", { Decor = true })).toBe(false)
			expect(Decorations.shows("Snow", { Snow = true, Decor = true })).toBe(true)
		end)
	end)
end
