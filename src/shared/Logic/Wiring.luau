--!strict
-- What a sandbox switch works (Shared.SandboxItems): everything `wired`
-- that touches it, or touches a run of Spark Wire that touches it.

local Shared = script.Parent.Parent
local Items = require(Shared.SandboxItems)
local Plot = require(script.Parent.Plot)

local Wiring = {}

Wiring.WIRE = "@wire"
Wiring.WIRE_MAX = 512 -- wires one switch follows

-- The home cells of the things the switch at `home` works, nearest first,
-- and how many wires each is from it (a row of note blocks plays in turn).
function Wiring.targets(plot: Plot.Plot, home: number): ({ number }, { number })
	local out: { number } = {}
	local wiresTo: { number } = {}
	local far: { [number]: number } = { [home] = 0 }
	local seen: { [number]: boolean } = { [home] = true }
	local queue = { home }
	local head, wires = 1, 0
	while head <= #queue do
		local at = queue[head]
		head += 1
		for _, side in Plot.SIDES do
			local near = Plot.step(at, side[1], side[2], side[3])
			local cell, there = nil, nil
			if near then
				cell, there = Plot.get(plot, near)
			end
			if cell and there and not seen[there] then
				if cell.id == Wiring.WIRE then
					seen[there] = true
					if wires < Wiring.WIRE_MAX then
						wires += 1
						far[there] = far[at] + 1
						table.insert(queue, there)
					end
				else
					local item = Items.get(cell.id)
					if item and item.wired then
						seen[there] = true
						table.insert(out, there)
						table.insert(wiresTo, far[at])
					end
				end
			end
		end
	end
	return out, wiresTo
end

return Wiring
