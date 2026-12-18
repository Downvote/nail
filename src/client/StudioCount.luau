--!strict
-- How often a few things that change what's on screen have happened since
-- you joined, for Studio's status line (Client.Controllers.CourtyardMesh,
-- Config.STUDIO_LIGHT_STATUS): the Lighting service's properties and
-- attributes, your bench's hammer being built again, and the courtyard
-- being put up. Request: "there is a flickering shadow that appears every
-- few seconds across all graphics". A count that climbs every few seconds,
-- or a last time that is always a second or two ago, shows what flickers;
-- counts that stay put rule those things out.

local StudioCount = {}

type Count = { n: number, at: number, what: string }
local counts: { [string]: Count } = {}

-- One more `name`, `what` saying which (a property's name, say).
function StudioCount.bump(name: string, what: string?)
	local count = counts[name]
	if not count then
		count = { n = 0, at = 0, what = "" }
		counts[name] = count
	end
	count.n += 1
	count.at = os.clock()
	count.what = what or ""
end

-- How many `name`s there have been.
function StudioCount.get(name: string): number
	local count = counts[name]
	return if count then count.n else 0
end

-- "lighting 3 (Brightness, 41s ago)": each of `names` with its count and
-- when the last one was, "-" for one that hasn't happened.
function StudioCount.text(names: { string }, now: number?): string
	local clock = now or os.clock()
	local parts = table.create(#names)
	for _, name in names do
		local count = counts[name]
		if not count then
			table.insert(parts, `{name} 0`)
		else
			local ago = math.max(0, math.floor(clock - count.at))
			local which = if count.what ~= "" then `{count.what}, ` else ""
			table.insert(parts, `{name} {count.n} ({which}{ago}s ago)`)
		end
	end
	return table.concat(parts, " · ")
end

-- Starts again from nothing (the specs).
function StudioCount.reset()
	table.clear(counts)
end

return StudioCount
