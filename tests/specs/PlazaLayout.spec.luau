-- The plaza: nothing overlaps (pieces meet face to face), only balls and the
-- ring's flat light tiles glow, every light sits in a glowing piece, what
-- shows only until the meshes load
-- says which, there is a stall for each of the first benches with its name
-- board and door, and each place a player arrives at is clear.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local PlazaLayout = T.requireSrc("shared/PlazaLayout")
	local layout = PlazaLayout.build()
	local TOLERANCE = 0.01

	-- a piece's box: its own size (a ball's cube, a cylinder's or wedge's box)
	local function axes(cf)
		return { cf.RightVector, cf.UpVector, cf.LookVector }
	end

	local function bounds(cf, size): (Vector3, Vector3)
		local lo = Vector3.new(math.huge, math.huge, math.huge)
		local hi = -lo
		local h = size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local p = cf * Vector3.new(sx * h.X, sy * h.Y, sz * h.Z)
					lo = lo:Min(p)
					hi = hi:Max(p)
				end
			end
		end
		return lo, hi
	end

	-- true if the two boxes share volume deeper than the tolerance
	local function boxOverlap(acf, asize, bcf, bsize): boolean
		local A, B = axes(acf), axes(bcf)
		local ha, hb = asize / 2, bsize / 2
		local d = bcf.Position - acf.Position
		local function apart(axis): boolean
			local len = axis.Magnitude
			if len < 1e-6 then
				return false
			end
			local n = axis / len
			local ra = math.abs(A[1]:Dot(n)) * ha.X
				+ math.abs(A[2]:Dot(n)) * ha.Y
				+ math.abs(A[3]:Dot(n)) * ha.Z
			local rb = math.abs(B[1]:Dot(n)) * hb.X
				+ math.abs(B[2]:Dot(n)) * hb.Y
				+ math.abs(B[3]:Dot(n)) * hb.Z
			return math.abs(d:Dot(n)) >= ra + rb - TOLERANCE
		end
		for i = 1, 3 do
			if apart(A[i]) or apart(B[i]) then
				return false
			end
		end
		for i = 1, 3 do
			for j = 1, 3 do
				if apart(A[i]:Cross(B[j])) then
					return false
				end
			end
		end
		return true
	end

	-- an upright cylinder (its length along its X, turned to world Y) and a
	-- box turned about Y only, or another upright cylinder
	local function cylinderOverlap(ccf, csize, bcf, bsize, bshape): boolean
		local c = ccf.Position
		local h, r = csize.X / 2, csize.Y / 2
		if bshape == "cylinder" then
			local d = bcf.Position - c
			return math.abs(d.Y) < h + bsize.X / 2 - TOLERANCE
				and math.sqrt(d.X * d.X + d.Z * d.Z) < r + bsize.Y / 2 - TOLERANCE
		end
		local lo, hi = bounds(bcf, bsize)
		if c.Y + h <= lo.Y + TOLERANCE or hi.Y <= c.Y - h + TOLERANCE then
			return false
		end
		local here = bcf:PointToObjectSpace(c)
		local dx = math.max(math.abs(here.X) - bsize.X / 2, 0)
		local dz = math.max(math.abs(here.Z) - bsize.Z / 2, 0)
		return math.sqrt(dx * dx + dz * dz) < r - TOLERANCE
	end

	local function overlap(ashape, acf, asize, bshape, bcf, bsize): boolean
		if ashape == "cylinder" then
			return cylinderOverlap(acf, asize, bcf, bsize, bshape)
		elseif bshape == "cylinder" then
			return cylinderOverlap(bcf, bsize, acf, asize, ashape)
		end
		return boxOverlap(acf, asize, bcf, bsize)
	end

	local shown = {}
	for _, piece in layout.pieces do
		if not piece.hidden then
			local lo, hi = bounds(piece.cf, piece.size)
			table.insert(shown, { piece = piece, lo = lo, hi = hi })
		end
	end

	describe("pieces", function()
		it("are well formed", function()
			for _, piece in layout.pieces do
				local look = PlazaLayout.LOOKS[piece.look]
				assert(look, `{piece.name} has no look {piece.look}`)
				assert(
					piece.size.X > 0 and piece.size.Y > 0 and piece.size.Z > 0,
					`{piece.name} has a size {piece.size}`
				)
				assert(
					string.match(look.color, "^#%x%x%x%x%x%x$"),
					`{piece.look} has a colour {look.color}`
				)
			end
			expect(#layout.pieces).toBeGreaterThan(300)
			expect(#layout.pieces).toBeLessThan(3500)
		end)

		it("never overlap: they meet face to face", function()
			local clashes = {}
			for i = 1, #shown do
				local a = shown[i]
				for j = i + 1, #shown do
					local b = shown[j]
					if
						a.lo.X < b.hi.X - TOLERANCE
						and b.lo.X < a.hi.X - TOLERANCE
						and a.lo.Y < b.hi.Y - TOLERANCE
						and b.lo.Y < a.hi.Y - TOLERANCE
						and a.lo.Z < b.hi.Z - TOLERANCE
						and b.lo.Z < a.hi.Z - TOLERANCE
						and overlap(
							a.piece.shape,
							a.piece.cf,
							a.piece.size,
							b.piece.shape,
							b.piece.cf,
							b.piece.size
						)
					then
						if #clashes < 8 then
							table.insert(
								clashes,
								`{a.piece.group}.{a.piece.name} x {b.piece.group}.{b.piece.name} at {a.piece.cf.Position}`
							)
						end
					end
				end
			end
			assert(#clashes == 0, table.concat(clashes, "; "))
		end)

		it(
			"glow only when round or a flat light tile, and every light is in a glowing piece",
			function()
				local tiles = 0
				for _, piece in layout.pieces do
					local look = PlazaLayout.LOOKS[piece.look]
					if piece.look == "lightTile" then
						-- lying flat, thin, wider than it is thick
						tiles += 1
						assert(
							piece.shape == "box",
							`{piece.name} is a light tile but a {piece.shape}`
						)
						assert(
							piece.size.Y <= 0.1,
							`{piece.name} is a light tile {piece.size.Y} thick`
						)
						assert(
							math.abs(piece.cf.UpVector.Y - 1) < 1e-3,
							`{piece.name} doesn't lie flat`
						)
					elseif look.material == "Neon" then
						assert(piece.shape == "ball", `{piece.name} glows but is a {piece.shape}`)
					end
					if piece.light and not piece.hidden then
						assert(
							look.material == "Neon",
							`{piece.name} carries a light but doesn't glow`
						)
					end
				end
				assert(tiles >= 24, `only {tiles} light tiles round the ring`)
			end
		)

		it("say which meshes cover them, and stay solid under them", function()
			local covered = { env = 0, prop = 0 }
			for _, piece in layout.pieces do
				if piece.cover then
					assert(covered[piece.cover], `{piece.name} has a cover {piece.cover}`)
					assert(not piece.hidden, `{piece.name} is hidden and covered`)
					covered[piece.cover] += 1
				end
				if piece.hidden and piece.light then
					-- only the statue's light hangs unseen
					expect(piece.name).toBe("Light")
				end
			end
			expect(covered.env).toBeGreaterThan(100)
			expect(covered.prop).toBeGreaterThan(50)
		end)

		it("dress the water by its kind, and spray where each fall lands", function()
			local kinds = { fall = 0, run = 0, pool = 0, foam = 0, splash = 0 }
			for _, piece in layout.pieces do
				local tag = piece.tag
				if piece.group == "Water" then
					assert(tag and kinds[tag], `{piece.name} is water tagged {tag}`)
					kinds[tag] += 1
					if tag == "fall" or tag == "run" then
						local flow = piece.flow
						assert(
							flow and math.abs(flow.Magnitude - 1) < 1e-3 and flow.Y == 0,
							`{piece.name} flows {flow}`
						)
					end
					if tag == "splash" then
						assert(piece.hidden and not piece.solid, "a splash shows")
					end
				end
			end
			expect(kinds.fall).toBeGreaterThan(3)
			expect(kinds.run).toBeGreaterThan(3)
			expect(kinds.foam).toBeGreaterThan(1)
			expect(kinds.splash).toBe(kinds.fall)
		end)

		it("run the ring's flow lines on unbroken from box to box", function()
			local ring = {}
			local centre = Vector3.new(0, 0, 0)
			for _, piece in layout.pieces do
				if piece.group == "Water" and piece.tile then
					table.insert(ring, piece)
					centre += piece.cf.Position
				end
			end
			expect(#ring).toBeGreaterThan(100)
			centre /= #ring
			local function angle(piece): number
				local d = piece.cf.Position - centre
				return math.atan2(d.Z, d.X) % (2 * math.pi)
			end
			table.sort(ring, function(a, b)
				return angle(a) < angle(b)
			end)
			-- a run's box is turned so its Y runs downstream
			local length = ring[1].size.Y
			local tile = ring[1].tile :: number
			-- the lines go round a whole number of times (to the data's 4 places)
			local turns = #ring * length / tile
			expect(math.abs(turns - math.round(turns)) * tile).toBeLessThan(#ring * 1e-4)
			for k, piece in ring do
				local last = ring[if k == 1 then #ring else k - 1]
				expect(piece.size.Y).toBeNear(length, 1e-4)
				expect(piece.tile).toBeNear(tile, 1e-6)
				local onward = piece.cf.Position - last.cf.Position
				assert(
					(piece.flow :: Vector3):Dot(onward) > 0,
					"the ring's water runs the other way"
				)
				-- a texture slid one box's length on starts where the last one stopped
				local gap = ((piece.phase :: number) + length - (last.phase :: number)) % tile
				assert(math.min(gap, tile - gap) < 1e-3, `ring box {k}'s lines jump by {gap}`)
			end
		end)

		it("carry the forges' sparks and the statue's twinkles", function()
			local embers, sparkles = 0, 0
			for _, piece in layout.pieces do
				if piece.tag == "embers" or piece.tag == "sparkles" then
					assert(
						piece.hidden and not piece.solid,
						`{piece.name} carries particles but shows`
					)
					if piece.tag == "embers" then
						embers += 1
					else
						sparkles += 1
					end
				end
			end
			expect(embers).toBe(PlazaLayout.STALLS)
			expect(sparkles).toBe(1)
		end)
	end)

	describe("stalls", function()
		it("one per bench up to STALLS, each with a name board and a door", function()
			expect(#layout.stalls).toBe(PlazaLayout.STALLS)
			for i = 1, PlazaLayout.STALLS do
				local sign, door = false, false
				for _, piece in layout.pieces do
					sign = sign or piece.tag == `sign:{i}`
					door = door or (piece.tag == `door:{i}` and piece.hidden and not piece.solid)
				end
				assert(sign and door, `stall {i}: sign {sign}, door {door}`)
			end
		end)

		it("map bench names to stalls", function()
			expect(PlazaLayout.stallOf("Station1")).toBe(1)
			expect(PlazaLayout.stallOf("Station6")).toBe(6)
			expect(PlazaLayout.stallOf("Station12")).toBe(12)
			expect(PlazaLayout.stallOf("Station13")).toBe(nil)
			expect(PlazaLayout.stallOf("Stations1")).toBe(nil)
		end)
	end)

	describe("arrival spots", function()
		local spots = { layout.entrance }
		for _, stall in layout.stalls do
			table.insert(spots, stall.arrive)
		end

		it("stand on the square, inside its walls", function()
			for _, spot in spots do
				local p = spot.Position
				assert(math.abs(p.X) < 306 and p.Z > -180 and p.Z < 180, `{p} is off the square`)
				expect(p.Y).toBeLessThan(0.25)
				expect(p.Y).toBeGreaterThan(-0.01)
			end
		end)

		it("leave room for a player", function()
			for _, spot in spots do
				local body = CFrame.new(spot.Position + Vector3.new(0, 3.1, 0))
				local size = Vector3.new(4, 6, 4)
				for _, piece in layout.pieces do
					if piece.solid and not piece.hidden then
						assert(
							not overlap("box", body, size, piece.shape, piece.cf, piece.size),
							`{piece.group}.{piece.name} is in the way at {spot.Position}`
						)
					end
				end
			end
		end)

		it("face into the square", function()
			for _, spot in spots do
				local toward = -spot.Position
				local look = spot.LookVector
				expect(look.X * toward.X + look.Z * toward.Z).toBeGreaterThan(0)
			end
		end)
	end)
end
