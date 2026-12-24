-- Material hit sounds: every material in the game gets a voice that has
-- takes and at most one layer, every voice and layer is used, takes are
-- never shared between cues, and the spot checks below sound like what
-- they are made of.
return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local MaterialSound = T.requireSrc("shared/MaterialSound")
	local Config = T.requireSrc("shared/Config")

	local function byName(name: string)
		for _, m in Config.MATERIALS do
			if m.name == name then
				return m
			end
		end
		error(`no material named {name}`)
	end

	describe("the cues", function()
		it("give every voice and layer a few takes, each used once", function()
			local seen = {}
			local function check(cue)
				expect(#cue.takes >= 4).toBe(true)
				expect(cue.volume > 0 and cue.volume <= 1).toBe(true)
				expect(cue.length == nil or (cue.length >= 0.3 and cue.length <= 2)).toBe(true)
				for _, take in cue.takes do
					expect(type(take.id) == "number" and take.id > 0).toBe(true)
					expect(#take.name > 0).toBe(true)
					expect(seen[take.id] == nil).toBe(true)
					seen[take.id] = true
				end
			end
			for _, cue in MaterialSound.VOICES do
				check(cue)
			end
			for _, cue in MaterialSound.LAYERS do
				check(cue)
			end
		end)

		it("keep layers quieter than the voices under them", function()
			for _, cue in MaterialSound.LAYERS do
				expect(cue.volume <= 0.4).toBe(true)
			end
		end)
	end)

	describe("each material", function()
		it("gets a voice with takes and at most one known layer", function()
			for _, m in Config.MATERIALS do
				local voice, layer = MaterialSound.of(m)
				expect(MaterialSound.VOICES[voice] ~= nil).toBe(true)
				expect(layer == nil or MaterialSound.LAYERS[layer] ~= nil).toBe(true)
			end
		end)

		it("rings like metal for the augment tokens", function()
			local oak = MaterialSound.of(Config.MATERIAL_BY_ID.oak)
			for _, token in Config.EVERY_TOKEN do
				local voice, layer = MaterialSound.of(token)
				expect(#MaterialSound.VOICES[voice].takes > 0).toBe(true)
				expect(voice ~= oak).toBe(true)
				expect(layer).toBe(nil)
			end
		end)

		it("leaves no voice or layer unused", function()
			local used = {}
			for _, m in Config.MATERIALS do
				local voice, layer = MaterialSound.of(m)
				used[voice] = true
				if layer then
					used[layer] = true
				end
			end
			for voice in MaterialSound.VOICES do
				expect(used[voice] == true).toBe(true)
			end
			for layer in MaterialSound.LAYERS do
				expect(used[layer] == true).toBe(true)
			end
		end)

		it("has its own small pitch offset", function()
			local low, high = math.huge, -math.huge
			for _, m in Config.MATERIALS do
				local p = MaterialSound.pitch(m)
				low = math.min(low, p)
				high = math.max(high, p)
			end
			expect(low >= 0.94 - 1e-9).toBe(true)
			expect(high <= 1.06 + 1e-9).toBe(true)
			expect(high - low > 0.1).toBe(true)
		end)
	end)

	describe("spot checks", function()
		local CASES: { { string } } = {
			{ "Oak", "denseWood" },
			{ "Pine", "softWood" },
			{ "Bamboo", "hollowWood" },
			{ "Songwood", "hollowWood" },
			{ "Icemoon Fir", "softWood" },
			{ "Thornwood", "softWood" },
			{ "Firefly Bark", "softWood" },
			{ "Mosswood", "plant" },
			{ "Granite", "stone" },
			{ "Slate", "slate" },
			{ "Sandstone", "earth" },
			{ "Marble", "ceramic" },
			{ "Obsidian", "glass" },
			{ "Petrified Wood", "stone" },
			{ "Steel", "heavyMetal" },
			{ "Iron", "heavyMetal" },
			{ "Titanium", "metal" },
			{ "Gold", "brightMetal" },
			{ "Bellbronze", "bell" },
			{ "Orbital Foil", "thinMetal" },
			{ "Carbon Fiber", "resin" },
			{ "Diamond", "crystal" },
			{ "Sea Glass", "glass", "water" },
			{ "Jade", "crystal" },
			{ "Ice", "ice" },
			{ "Hailstone", "ice" },
			{ "Holy Snow", "snow" },
			{ "Snowglobe", "glass" },
			{ "Magma Rock", "stone", "fire" },
			{ "Fire Opal", "crystal", "fire" },
			{ "Thunderstone", "slate", "spark" },
			{ "Thunderegg", "stone" },
			{ "Bone", "bone" },
			{ "Unicorn Horn", "bone" },
			{ "Dragonscale", "bone" },
			{ "Manticore Spine", "bone" },
			{ "Dawn Spinel", "crystal" },
			{ "Eggshell", "shell" },
			{ "Leather", "leather" },
			{ "Basilisk Hide", "leather" },
			{ "Feather", "fluff" },
			{ "Fur", "fluff" },
			{ "Slime", "goo" },
			{ "Honeycomb", "goo" },
			{ "Amber", "resin" },
			{ "Pearl", "ceramic" },
			{ "Primeval Moss", "plant" },
			{ "Hourglass Sand", "sand" },
			{ "Moonrock", "stone" },
			{ "Starstone", "slate", "twinkle" },
		}
		it("sound like what they are made of", function()
			for _, case in CASES do
				local voice, layer = MaterialSound.of(byName(case[1]))
				local want: string? = case[3]
				if voice ~= case[2] or layer ~= want then
					error(`{case[1]}: got {voice} {layer}, want {case[2]} {want}`)
				end
			end
		end)
	end)
end
