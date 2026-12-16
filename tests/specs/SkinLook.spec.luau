-- The menus' textured buttons (the mockups' M1): which face each pill look
-- wears, how much of the texture a button shows, and the one-layer wash
-- with the bevel's bands that goes over it.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local SkinLook = T.requireSrc("shared/Logic/SkinLook")
	local TextureSpecs = T.requireSrc("shared/TextureSpecs")

	describe("SkinLook faces", function()
		it("gives every pill look a face, brass for the chosen and main ones", function()
			for _, style in
				{ "gold", "dark", "grey", "green", "tab", "yolk", "beige", "chip", "side" }
			do
				expect(SkinLook.SKINS[SkinLook.FOR_STYLE[style]] ~= nil).toBe(true)
			end
			-- the seven UI references' painted plates
			expect(SkinLook.FOR_STYLE.yolk).toBe("plateGold")
			expect(SkinLook.FOR_STYLE.gold).toBe("plateGold")
			expect(SkinLook.FOR_STYLE.green).toBe("plateGreen")
			expect(SkinLook.FOR_STYLE.beige).toBe("plateGrey")
			expect(SkinLook.FOR_STYLE.side).toBe("plateWood")
			expect(SkinLook.FOR_STYLE.chip).toBe("plateWood")
		end)

		it("draws a plate's round ends as the face's corners", function()
			-- a pill: its ends are half its height
			expect(SkinLook.plateScale(200, 52, 999)).toBeNear(26 / 52)
			-- a rounded box: the corner radius
			expect(SkinLook.plateScale(300, 120, 20)).toBeNear(20 / 52)
			-- never more than half the narrow side
			expect(SkinLook.plateScale(40, 120, 60)).toBeNear(20 / 52)
			for _, name in { "plateGold", "plateWood", "plateGreen", "plateGrey" } do
				expect(SkinLook.SKINS[name].plate).toBe(SkinLook.SKINS[name].image)
			end
		end)

		it("only uses images listed as interface art", function()
			local ui = {}
			for _, name in TextureSpecs.UI do
				ui[name] = true
			end
			for _, skin in SkinLook.SKINS do
				expect(ui[skin.image]).toBe(true)
			end
		end)
	end)

	describe("SkinLook.crop", function()
		local wood = SkinLook.SKINS.woodDark

		it("keeps the texture at its display size", function()
			local _, _, w, h = SkinLook.crop(wood, 210, 60, 0)
			expect(w).toBeNear(210 * 512 / 420)
			expect(h).toBeNear(60 * 512 / 420)
		end)

		it("stays inside the image wherever the seed puts it", function()
			for seed = 0, 4000, 37 do
				local x, y, w, h = SkinLook.crop(wood, 300, 70, seed * 7919)
				expect(x >= 0).toBe(true)
				expect(y >= 0).toBe(true)
				expect(x + w <= 512 + 1e-6).toBe(true)
				expect(y + h <= 512 + 1e-6).toBe(true)
			end
		end)

		it("takes the whole image, evenly scaled, for a face too wide for it", function()
			local x, _, w, h = SkinLook.crop(wood, 840, 84, 12345)
			expect(x).toBe(0)
			expect(w).toBeNear(512)
			expect(w / h).toBeNear(840 / 84)
		end)

		it("gives different buttons different parts, the same button the same", function()
			local a = SkinLook.seed("Market/Buy1")
			local b = SkinLook.seed("Market/Buy2")
			expect(a ~= b).toBe(true)
			expect(SkinLook.seed("Market/Buy1")).toBe(a)
			local ax = SkinLook.crop(wood, 200, 50, a)
			local bx = SkinLook.crop(wood, 200, 50, b)
			expect(ax ~= bx).toBe(true)
		end)
	end)

	describe("SkinLook.tint", function()
		local brass = SkinLook.SKINS.brass

		it("fits a UIGradient: at most 20 stops, rising, from 0 to 1", function()
			for _, skin in SkinLook.SKINS do
				for _, height in { 8, 40, 64, 120 } do
					local stops = SkinLook.tint(skin, height)
					expect(#stops <= 20).toBe(true)
					expect(stops[1].t).toBe(0)
					expect(stops[#stops].t).toBe(1)
					for i = 2, #stops do
						expect(stops[i].t > stops[i - 1].t).toBe(true)
					end
				end
			end
		end)

		it("lights the top edge and darkens the bottom one", function()
			local stops = SkinLook.tint(brass, 60)
			local top, last = stops[1], stops[#stops]
			-- the lit band over the wash's pale top: brighter and more opaque
			expect(top.a).toBeGreaterThan(brass.wash[1].a)
			expect(top.r).toBeGreaterThan(250)
			-- the dark band at the foot
			expect(last.a).toBeGreaterThan(brass.wash[#brass.wash].a)
			expect(last.g).toBeLessThan(96)
		end)

		it("is the wash itself between the bands", function()
			local stops = SkinLook.tint(brass, 60)
			for _, s in stops do
				if math.abs(s.t - 0.42) < 1e-9 then
					expect(s.r).toBeNear(255, 1e-6)
					expect(s.g).toBeNear(212, 1e-6)
					expect(s.a).toBeNear(0.30, 1e-6)
				end
			end
		end)

		it("makes the bands thinner, as a share, on a taller face", function()
			local short = SkinLook.tint(brass, 40)
			local tall = SkinLook.tint(brass, 120)
			expect(tall[2].t).toBeLessThan(short[2].t)
			expect(short[2].t).toBeNear(2 / 40)
		end)
	end)
end
