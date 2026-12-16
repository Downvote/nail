--!strict
-- When each block of a menu page starts to show as the page opens: in
-- reading order, a row at a time from the top, left to right along a row,
-- so the page fills in like a hand dealing cards. Blocks whose tops lie
-- within a small fraction of the page's height of each other share a row,
-- and blocks drawn over one another share a place along it.
-- The whole cascade is squeezed to end by `maxDelay`, however many
-- blocks there are.
--
-- Pure: boxes in, seconds out (Client.Motion reads the frames).

local Cascade = {}

export type Box = { x0: number, y0: number, x1: number, y1: number }
export type Options = {
	rowStep: number?, -- seconds between one row and the next
	colStep: number?, -- seconds between neighbours along a row
	maxDelay: number?, -- the last block starts no later than this
	rowTolerance: number?, -- tops this close (a fraction of the span) share a row
}

Cascade.ROW_STEP = 0.055
Cascade.COL_STEP = 0.03
Cascade.MAX_DELAY = 0.36
Cascade.ROW_TOLERANCE = 0.04

-- Each box's row and its place along that row, in the boxes' order.
function Cascade.order(boxes: { Box }, rowTolerance: number?): ({ number }, { number })
	local n = #boxes
	local rows: { number } = table.create(n, 0)
	local cols: { number } = table.create(n, 0)
	if n == 0 then
		return rows, cols
	end
	local top, bottom = math.huge, -math.huge
	for _, box in boxes do
		top = math.min(top, box.y0)
		bottom = math.max(bottom, box.y1)
	end
	local tolerance = (rowTolerance or Cascade.ROW_TOLERANCE) * math.max(bottom - top, 0)
	-- by top, then left, then as given (so equal boxes keep their order)
	local sorted: { number } = table.create(n, 0)
	for i = 1, n do
		sorted[i] = i
	end
	table.sort(sorted, function(a: number, b: number): boolean
		local A, B = boxes[a], boxes[b]
		if A.y0 ~= B.y0 then
			return A.y0 < B.y0
		end
		if A.x0 ~= B.x0 then
			return A.x0 < B.x0
		end
		return a < b
	end)
	-- rows: a box joins the row whose first top is within the tolerance
	local row = 0
	local rowTop = -math.huge
	local members: { { number } } = {}
	for _, i in sorted do
		local y = boxes[i].y0
		if row == 0 or y - rowTop > tolerance then
			row += 1
			rowTop = y
			members[row] = {}
		end
		rows[i] = row - 1
		table.insert(members[row], i)
	end
	-- places along a row: boxes whose left edges nearly line up (a pill
	-- and the back drawn under it) share one
	local left, right = math.huge, -math.huge
	for _, box in boxes do
		left = math.min(left, box.x0)
		right = math.max(right, box.x1)
	end
	local across = (rowTolerance or Cascade.ROW_TOLERANCE) * math.max(right - left, 0)
	for _, list in members do
		table.sort(list, function(a: number, b: number): boolean
			local A, B = boxes[a], boxes[b]
			if A.x0 ~= B.x0 then
				return A.x0 < B.x0
			end
			return a < b
		end)
		local place = -1
		local placeLeft = -math.huge
		for _, i in list do
			local x = boxes[i].x0
			if place < 0 or x - placeLeft > across then
				place += 1
				placeLeft = x
			end
			cols[i] = place
		end
	end
	return rows, cols
end

-- Seconds each box waits before it starts to show, in the boxes' order.
function Cascade.delays(boxes: { Box }, options: Options?): { number }
	local o: Options = options or {}
	local rowStep = o.rowStep or Cascade.ROW_STEP
	local colStep = o.colStep or Cascade.COL_STEP
	local maxDelay = o.maxDelay or Cascade.MAX_DELAY
	local rows, cols = Cascade.order(boxes, o.rowTolerance)
	local delays: { number } = table.create(#boxes, 0)
	local last = 0
	for i = 1, #boxes do
		local d = rows[i] * rowStep + cols[i] * colStep
		delays[i] = d
		last = math.max(last, d)
	end
	if last > maxDelay and last > 0 then
		local squeeze = maxDelay / last
		for i, d in delays do
			delays[i] = d * squeeze
		end
	end
	return delays
end

-- Eased progress 0..1 of a block `elapsed` seconds into a `duration`
-- long show that starts after `delay`: a quick start that settles.
function Cascade.progress(elapsed: number, delay: number, duration: number): number
	if duration <= 0 then
		return if elapsed >= delay then 1 else 0
	end
	local t = math.clamp((elapsed - delay) / duration, 0, 1)
	return 1 - (1 - t) ^ 3
end

return Cascade
