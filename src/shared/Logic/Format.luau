--!strict
-- Display formatting shared by HUD and menus.

local Format = {}

-- Short names for each thousandfold. Past the base track (the loops,
-- Config.LOOP_*) chances, luck and coins run far beyond quadrillions; past
-- the last suffix (Vg, 10^63) a number is written as a power of ten
-- ("4.2e75"). *Call*: the usual idle-game suffixes to Vg, then e-notation.
local SUFFIXES = {
	"",
	"K",
	"M",
	"B",
	"T",
	"Qa",
	"Qi",
	"Sx",
	"Sp",
	"Oc",
	"No",
	"Dc",
	"Ud",
	"Dd",
	"Td",
	"Qad",
	"Qid",
	"Sxd",
	"Spd",
	"Ocd",
	"Nod",
	"Vg",
}
-- Numbers from this up are written with a power of ten.
local SCIENTIFIC = 1000 ^ #SUFFIXES

-- 1234567 -> "1,234,567" (an integer's digits, grouped)
local function groupDigits(s: string): string
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return formatted
end

-- 10 ^ `decades` as "4.2e75": three significant figures, trailing zeros
-- dropped, the power grouped past a thousand ("4.2e1,234"). Past what a
-- number holds (the endless loops, request: "Make loops endless") this is
-- how a chance, luck or power is written.
function Format.decades(decades: number): string
	if decades ~= decades then
		return "0"
	end
	if decades == math.huge then
		return "inf"
	end
	local exponent = math.floor(decades)
	local mantissa = 10 ^ (decades - exponent)
	if mantissa >= 9.995 then
		mantissa /= 10
		exponent += 1
	end
	local text = string.format("%.2f", mantissa):gsub("0+$", ""):gsub("%.$", "")
	return `{text}e{groupDigits(string.format("%.0f", exponent))}`
end

-- 4.2e75: three significant figures, trailing zeros dropped.
local function scientific(n: number): string
	if n ~= n then
		return "0"
	end
	if n == math.huge then
		return "inf"
	end
	local exponent = math.floor(math.log10(n))
	local mantissa = n / 10 ^ exponent
	if mantissa >= 9.995 then
		mantissa /= 10
		exponent += 1
	end
	local text = string.format("%.2f", mantissa):gsub("0+$", ""):gsub("%.$", "")
	return `{text}e{exponent}`
end

-- 1234 -> "1,234"; 1234567 -> "1.23M". `decades`: how big when n is
-- math.huge (past what a number holds).
function Format.number(n: number, decades: number?): string
	if n == math.huge and decades then
		return Format.decades(decades)
	end
	n = math.floor(n)
	local negative = n < 0
	n = math.abs(n)
	local text: string
	if n < 100000 then
		local s = string.format("%.0f", n)
		local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
		if formatted:sub(1, 1) == "," then
			formatted = formatted:sub(2)
		end
		text = formatted
	elseif n >= SCIENTIFIC then
		text = scientific(n)
	else
		local tier = 1
		local value = n
		while value >= 1000 and tier < #SUFFIXES do
			value /= 1000
			tier += 1
		end
		text = string.format("%.2f", value):gsub("%.?0+$", "") .. SUFFIXES[tier]
	end
	return if negative then "-" .. text else text
end

-- 100000000 -> "100,000,000" (every digit, grouped)
function Format.grouped(n: number): string
	local s = string.format("%.0f", math.floor(math.abs(n)))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return if n < 0 then "-" .. formatted else formatted
end

-- Chances this rare are shown short: every one past the base track (the
-- loops, Config.LOOP_*), whose digits would run past forty.
local CHANCE_SHORT = 1e16

-- A material's chance: 2500 -> "1 in 2,500"; past the base track
-- "1 in 2Qa", "1 in 3.5No", "1 in 1e75"; past what a number holds (then
-- `decades` says how rare) "1 in 4.2e1,234".
function Format.chance(chance: number, decades: number?): string
	if chance >= CHANCE_SHORT then
		return "1 in " .. Format.short(chance, decades)
	end
	return "1 in " .. Format.grouped(chance)
end

-- AUTO's caption, how rare a nail it takes ("up to 1 in 2,500"), in at
-- most `room` characters where it can: without "up to", then with the
-- number short ("1 in 12M"). A phone's AUTO button has room for about 13
-- characters of 11 pt lettering; a computer's for about 40. With no end to
-- it (Destiny: `reach` and `decades` both math.huge), "every material".
function Format.reachCaption(reach: number, room: number, decades: number?): string
	if reach == math.huge and decades == math.huge then
		return if room >= 14 then "every material" else "everything"
	end
	local plain = Format.chance(reach, decades)
	local full = "up to " .. plain
	if #full <= room then
		return full
	end
	if #plain <= room then
		return plain
	end
	return "1 in " .. Format.short(reach, decades)
end

-- Three significant figures and a suffix: 520000 -> "520K",
-- 4900000 -> "4.9M", 12345678 -> "12.3M". `decades`: how big when n is
-- math.huge (past what a number holds): "4.2e1,234".
function Format.short(n: number, decades: number?): string
	if n == math.huge and decades then
		return Format.decades(decades)
	end
	if math.abs(n) >= SCIENTIFIC * 0.9995 then
		return (if n < 0 then "-" else "") .. scientific(math.abs(n))
	end
	local tier = 1
	local value = math.abs(n)
	while value >= 999.5 and tier < #SUFFIXES do
		value /= 1000
		tier += 1
	end
	local digits = if value >= 99.95 then 0 elseif value >= 9.995 then 1 else 2
	local text = string.format("%." .. digits .. "f", value)
	if digits > 0 then
		text = (text:gsub("0+$", ""):gsub("%.$", ""))
	end
	return (if n < 0 then "-" else "") .. text .. SUFFIXES[tier]
end

-- A luck multiplier: one decimal under ten, then whole and grouped, then
-- short from 100,000 (luck sockets reach millions; the pill stays short):
-- 1.3 -> "x1.3", 24 -> "x24", 1250 -> "x1,250", 4900000 -> "x4.9M";
-- past what a number holds (`decades` says how big) "x4.2e1,234".
function Format.times(x: number, decades: number?): string
	if x == math.huge and decades then
		return "x" .. Format.decades(decades)
	end
	if x < 10 then
		return string.format("x%.1f", x)
	end
	if x < 99999.5 then
		return "x" .. Format.grouped(math.floor(x + 0.5))
	end
	return "x" .. Format.short(x)
end

-- 1.3 -> "1.30x"
function Format.mult(x: number): string
	return string.format("%.2fx", x)
end

-- 0.473 -> "47%"
function Format.percent(fraction: number): string
	return string.format("%d%%", math.floor(fraction * 100 + 0.5))
end

-- mm -> "345 mm" / "1.24 m"
function Format.depth(mm: number): string
	if mm >= 1000 then
		return string.format("%.2f m", mm / 1000)
	end
	return string.format("%d mm", math.floor(mm))
end

return Format
