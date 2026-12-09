-- The texture specs must match the texture manifest the generator writes,
-- every image it lists must exist, and every texture the scene asks for must
-- be a known surface.
local fs = require("@lune/fs")
local serde = require("@lune/serde")

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local TextureSpecs = T.requireSrc("shared/TextureSpecs")
	local manifest = serde.decode("json", fs.readFile("assets/textures/textures.json"))

	local LISTS = {
		decal = TextureSpecs.DECALS,
		sprite = TextureSpecs.SPRITES,
		ui = TextureSpecs.UI,
	}

	describe("against the manifest", function()
		it("lists every manifest entry with the same settings", function()
			for _, entry in manifest do
				if entry.kind == "surface" then
					local spec = TextureSpecs.SURFACES[entry.name]
					expect(spec ~= nil).toBe(true)
					expect(spec.base).toBe(entry.baseMaterial)
					expect(spec.studs).toBe(entry.studsPerTile)
					expect(spec.organic).toBe(entry.pattern == "Organic")
				else
					local list = LISTS[entry.kind]
					expect(list ~= nil).toBe(true)
					expect(table.find(list, entry.name) ~= nil).toBe(true)
				end
			end
		end)

		it("has nothing the manifest lacks", function()
			local known = {}
			for _, entry in manifest do
				known[entry.name] = entry.kind
			end
			for name in TextureSpecs.SURFACES do
				expect(known[name]).toBe("surface")
			end
			for kind, list in LISTS do
				for _, name in list do
					expect(known[name]).toBe(kind)
				end
			end
		end)

		it("has an image for every entry", function()
			for _, entry in manifest do
				expect(fs.isFile(`assets/textures/{entry.file}`)).toBe(true)
			end
		end)
	end)

	describe("uploaded ids", function()
		it("are all for manifest images, as rbxassetid:// ids", function()
			local TextureIds = T.requireSrc("shared/TextureIds")
			local known = {}
			for _, entry in manifest do
				known[entry.name] = true
			end
			for name, id in TextureIds do
				expect(known[name]).toBe(true)
				expect(id:match("^rbxassetid://%d+$") ~= nil).toBe(true)
			end
		end)
	end)

	describe("the scene's requests", function()
		it("only names known surfaces and decals", function()
			local source = fs.readFile("src/server/Systems/Stations.luau")
			local seen = 0
			for name in source:gmatch('texture = "(%w+)"') do
				expect(TextureSpecs.SURFACES[name] ~= nil).toBe(true)
				seen += 1
			end
			for name in source:gmatch('"#%x+", "(%w+)"') do
				expect(TextureSpecs.SURFACES[name] ~= nil).toBe(true)
				seen += 1
			end
			for name in source:gmatch('Textures%.skin%([^,]+, "(%w+)"') do
				expect(TextureSpecs.SURFACES[name] ~= nil).toBe(true)
				seen += 1
			end
			for name in source:gmatch('"(Decal%u%w*)"') do
				expect(table.find(TextureSpecs.DECALS, name) ~= nil).toBe(true)
				seen += 1
			end
			expect(seen > 10).toBe(true)
		end)
	end)
end
