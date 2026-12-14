--!strict
-- How much to dim a painted slab, hammer or the nail on the bench while the
-- courtyard's even light draws it `gain` times brighter than its paint
-- (Config.BENCH_TONE, Client.Controllers.BenchTone).

local Config = require(script.Parent.Parent.Config)
local LookTone = require(script.Parent.Parent.LookTone)

local Tone = {}

export type Kind = "slab" | "hammer" | "nail"

-- The bright end of a look's colour map, in linear light. The nail has the
-- one look (tools/slabs/nail.py), whatever the id.
function Tone.brightEnd(kind: Kind, id: string): number
	if kind == "nail" then
		return LookTone.nail or Config.BENCH_TONE.unknown
	end
	local values = if kind == "slab" then LookTone.slabs else LookTone.hammers
	local base = string.match(id, "^([^+]+)") or id -- endless levels wear their base's paint
	return values[base] or Config.BENCH_TONE.unknown
end

-- The factor (linear light) a look of that bright end is dimmed by, under
-- a light `gain` times its paint; 1 with no such light.
function Tone.dim(gain: number, brightEnd: number): number
	if gain <= 1 then
		return 1
	end
	local tone = Config.BENCH_TONE
	local want = tone.target / (gain * math.max(brightEnd, 1e-3))
	return math.clamp(want, tone.least, tone.most)
end

-- The SurfaceAppearance.Color for a dim factor (Color3 is in display
-- gamma; the tint multiplies the colour map in linear light).
function Tone.color(dim: number): Color3
	local c = dim ^ (1 / 2.2)
	return Color3.new(c, c, c)
end

return Tone
