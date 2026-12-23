-- Putting imported meshes back as exported: fake imports of the courtyard
-- (Shared.CourtyardAsset's real bounds) turned, scaled and moved the ways
-- Roblox's importer might, and every part must come back with its mesh's
-- corners where they were exported.
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

local function near(a, b, tol)
	return (a - b).Magnitude < tol
end

return function(T)
	local describe, it, expect = T.describe, T.it, T.expect
	local ImportFit = T.requireSrc("server/Util/ImportFit")
	local CourtyardAsset = T.requireSrc("shared/CourtyardAsset")
	local parts = CourtyardAsset.parts

	-- the frame part i's mesh is kept in: A's frames in turn
	local function frame(A, i)
		return A[(i - 1) % #A + 1]
	end

	-- what an importer that turned the model by Q, scaled it by s and moved
	-- it by t, keeping part i's mesh in frame(A, i), would hand back
	local function import(Q, A, s, t)
		local out = {}
		for i, p in parts do
			local raw = ImportFit.absolute(frame(A, i):VectorToObjectSpace(p.max - p.min))
			local centre = (p.min + p.max) / 2
			out[p.name] = {
				cframe = CFrame.new(Q:VectorToWorldSpace(centre * s) + t) * Q * frame(A, i),
				size = raw * s,
			}
		end
		return out
	end

	local I = CFrame.identity
	local Y90 = CFrame.Angles(0, math.pi / 2, 0)
	local Y180 = CFrame.Angles(0, math.pi, 0)
	local X90 = CFrame.Angles(-math.pi / 2, 0, 0)
	local Z90 = CFrame.Angles(0, 0, math.pi / 2)
	local cases = {
		{ "nothing turned", I, { I }, 1, Vector3.zero },
		{ "the model turned round and scaled", Y180, { I }, 0.0357, Vector3.new(5, 1, 2) },
		{ "meshes kept Z-up, parts turned upright", I, { X90 }, 1, Vector3.zero },
		{ "a quarter turn with Z-up meshes", Y90, { X90 }, 0.28, Vector3.new(-4, 0, 9) },
		{ "a different frame per mesh", Y180, { X90, Y90, Z90 }, 2.54, Vector3.new(10, -3, 7) },
	}

	describe("ImportFit", function()
		it("knows the 24 turns that keep axes on axes", function()
			expect(#ImportFit.TURNS).toBe(24)
			for i, a in ImportFit.TURNS do
				for j, b in ImportFit.TURNS do
					if i < j then
						expect(
							near(a.LookVector, b.LookVector, 1e-6)
								and near(a.UpVector, b.UpVector, 1e-6)
						).toBe(false)
					end
				end
			end
		end)

		for _, case in cases do
			local label, Q, A, s, t = case[1], case[2], case[3], case[4], case[5]
			it(`puts every corner back: {label}`, function()
				local fit = ImportFit.fit(parts, import(Q, A, s, t))
				expect(fit.square).toBe(true)
				expect(fit.miss).toBeLessThan(1e-4)
				expect(fit.scale).toBeNear(s, s * 1e-4)
				expect(near(fit.whole.LookVector, Q.LookVector, 1e-4)).toBe(true)
				expect(near(fit.whole.UpVector, Q.UpVector, 1e-4)).toBe(true)
				for i, p in parts do
					local cframe, size = ImportFit.place(p, fit.turns[p.name])
					-- the mesh fills the part's box in its own frame: each
					-- corner of that box must land on a corner of the export
					local a = frame(A, i)
					local raw = ImportFit.absolute(a:VectorToObjectSpace(p.max - p.min))
					local centre = (p.min + p.max) / 2
					for _, u in
						{
							Vector3.new(0.5, 0.5, 0.5),
							Vector3.new(-0.5, 0.5, -0.5),
							Vector3.new(0.5, -0.5, -0.5),
						}
					do
						local placed = cframe:PointToWorldSpace(size * u)
						local exported = centre + a:VectorToWorldSpace(raw * u)
						expect((placed - exported).Magnitude).toBeLessThan(1e-3)
					end
				end
			end)
		end

		it("keeps round tokens the right way up, however they come in", function()
			-- a disc's box is the same turned over, and its halves mirror
			-- each other, so without some slack rounding picks its face
			local TokenAsset = T.requireSrc("shared/TokenAsset")
			for _, Q in { I, Y90, Y180 } do
				for _, A in { { I }, { X90 } } do
					for _, off in { 1e-6, -1e-6, 3e-5 } do
						local got = {}
						for n, p in TokenAsset.parts do
							local raw = ImportFit.absolute(A[1]:VectorToObjectSpace(p.max - p.min))
							local centre = (p.min + p.max) / 2
							local jog = off * (n % 3 - 1)
							got[p.name] = {
								cframe = CFrame.new(
									Q:VectorToWorldSpace(centre) + Vector3.new(jog, -jog, jog)
								)
									* Q
									* A[1],
								size = raw + Vector3.new(jog, jog, -jog),
							}
						end
						local fit = ImportFit.fit(TokenAsset.parts, got, 1e-3)
						expect(near(fit.whole.UpVector, Vector3.yAxis, 1e-4)).toBe(true)
						expect(fit.miss).toBeLessThan(1e-3)
					end
				end
			end
		end)

		it("tells boxes apart by proportion whichever way they're turned", function()
			local a = ImportFit.shape(Vector3.new(56.3, 18.1, 44.0))
			expect(near(a, ImportFit.shape(Vector3.new(18.1 * 2, 44.0 * 2, 56.3 * 2)), 1e-6)).toBe(
				true
			)
			expect((a - ImportFit.shape(Vector3.new(56.3, 18.1, 30.0))).Magnitude).toBeGreaterThan(
				0.01
			)
		end)
	end)
end
