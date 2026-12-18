--!strict
-- What has moved across the view or come into it, for Studio's status line
-- (Client.Controllers.StudioWatch feeds it, Client.Controllers.CourtyardMesh
-- shows it). Request: a dark shape that sweeps across the screen every few
-- seconds, at every graphics level, with the bench idle too. A screenshot
-- taken just after one shows its name at the front, a second or less ago.
--
-- A thing that keeps moving is one sweep; once it has stood still (or out
-- of view) for STILL seconds, its next move is a new one. Things with the
-- same name are counted together.

local MotionLog = {}

MotionLog.STILL = 0.5 -- seconds still before a thing's next move is a new sweep
MotionLog.SHOWN = 5 -- names on the status line, latest first
local FORGET = 30 -- seconds unseen before a thing's track is let go

type Track = { last: number }
type Event = { label: string, how: string, n: number, at: number }

local tracks: { [string]: Track } = {}
local events: { [string]: Event } = {}
local trackCount = 0

-- `id` (one thing) named `label` moved or came into view (`how`) at `now`.
-- True when that starts a new sweep.
function MotionLog.note(id: string, label: string, how: string, now: number): boolean
	local track = tracks[id]
	local fresh = track == nil or now - track.last > MotionLog.STILL
	if track then
		track.last = now
	else
		tracks[id] = { last = now }
		trackCount += 1
	end
	if not fresh then
		return false
	end
	local event = events[label]
	if not event then
		event = { label = label, how = how, n = 0, at = now }
		events[label] = event
	end
	event.n += 1
	event.at = now
	event.how = how
	return true
end

local function ago(seconds: number): string
	if seconds < 10 then
		return string.format("%.1fs", seconds)
	end
	return `{math.floor(seconds)}s`
end

-- "Bench.Hammer moved 3x (0.4s ago) · ...": the latest SHOWN names.
function MotionLog.text(now: number): string
	local list: { Event } = {}
	for _, event in events do
		table.insert(list, event)
	end
	if #list == 0 then
		return "nothing has moved or come into view"
	end
	table.sort(list, function(a, b)
		if a.at ~= b.at then
			return a.at > b.at
		end
		return a.label < b.label
	end)
	local parts = {}
	for i = 1, math.min(#list, MotionLog.SHOWN) do
		local event = list[i]
		table.insert(
			parts,
			`{event.label} {event.how} {event.n}x ({ago(math.max(0, now - event.at))} ago)`
		)
	end
	return table.concat(parts, " · ")
end

-- Lets go of the tracks of things not seen for a long while (their counts stay).
function MotionLog.prune(now: number)
	for id, track in tracks do
		if now - track.last > FORGET then
			tracks[id] = nil
			trackCount -= 1
		end
	end
end

-- How many things are being followed (the specs).
function MotionLog.tracked(): number
	return trackCount
end

-- Starts again from nothing (the specs).
function MotionLog.reset()
	table.clear(tracks)
	table.clear(events)
	trackCount = 0
end

return MotionLog
