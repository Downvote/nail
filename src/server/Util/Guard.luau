--!strict
-- Validation helpers for remote arguments. Everything a client sends is
-- hostile until one of these says otherwise.

local Guard = {}

-- A real, finite number (rejects NaN and +/-inf).
function Guard.finiteNumber(value: unknown): number?
	if typeof(value) ~= "number" then
		return nil
	end
	local n = value :: number
	if n ~= n or n == math.huge or n == -math.huge then
		return nil
	end
	return n
end

-- A non-negative integer below `max`.
function Guard.integer(value: unknown, max: number): number?
	local n = Guard.finiteNumber(value)
	if n == nil or n < 0 or n >= max or n ~= math.floor(n) then
		return nil
	end
	return n
end

-- A short string id.
function Guard.id(value: unknown, maxLength: number?): string?
	if typeof(value) ~= "string" then
		return nil
	end
	local s = value :: string
	if #s == 0 or #s > (maxLength or 32) then
		return nil
	end
	return s
end

return Guard
