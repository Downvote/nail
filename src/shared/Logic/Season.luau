--!strict
-- Christmas in the workshop: whether it is on (until Config.
-- CHRISTMAS_ENDS) and how long is left. While it is, Snow Tokens come up at
-- the bench (Logic/Run), their augments can be exchanged for (Logic/
-- Augments) and the workshop wears its decorations (Client.Controllers.
-- Christmas). Pure: server and client ask with the same server time, so
-- both see it end at the same moment.

local Config = require(script.Parent.Parent.Config)

local Season = {}

-- Set for a test (Systems/Season's /christmas command): on or off whatever
-- the date. Nil: by the date.
local forced: boolean? = nil

function Season.force(on: boolean?)
	forced = on
end

-- Whether it is Christmas at server time `now`.
function Season.christmas(now: number): boolean
	if forced ~= nil then
		return forced
	end
	return now < Config.CHRISTMAS_ENDS
end

-- Seconds until it ends (0 once it has).
function Season.left(now: number): number
	return math.max(0, Config.CHRISTMAS_ENDS - now)
end

-- That in words, in the biggest unit there are two of: "12 days",
-- "47 hours", "119 minutes", and "1 minute" at the last.
function Season.clock(seconds: number): string
	if seconds >= 2 * 86400 then
		return `{seconds // 86400} days`
	elseif seconds >= 2 * 3600 then
		return `{seconds // 3600} hours`
	end
	local minutes = math.max(1, seconds // 60)
	return if minutes == 1 then "1 minute" else `{minutes} minutes`
end

return Season
