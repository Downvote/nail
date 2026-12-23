--!strict
-- Pity: after enough nails in a row with nothing rarer than the hammer's
-- socket, the next one is guaranteed to be (Config.PITY).
--
-- How many is "enough" (the limit) follows how long the hammer's own luck
-- takes to turn one up: a socket of 1 in S finds something rarer than
-- itself (the next material up, 1 in A) with chance luck / A a nail, so
-- after A / luck nails on average. The limit is `stretch` times that,
-- rounded up, and the stretch grows with the socket's rarity: a common
-- socket is owed one after a handful of nails, a rare one only after a
-- long dry spell. Potions don't move the limit (they only make the dry
-- spell less likely). The owed nail lands past the socket, but not far
-- past it: from the same draw, it comes out as a find rarer than the socket
-- would, kept within `reach` times the next material up (Pity.owed), unless
-- the draw itself was luckier. A guarantee that could land anywhere would
-- hand out the far finds that set the pace of the whole climb.
--
-- The count itself lives on the bench (Logic/Run: RunState.pity) and with
-- the profile between sessions.
--
-- Past what a number holds (the loops from the 21st, request: "Make loops
-- endless") a socket's chance and a luck are math.huge: their decades
-- (`chanceDecades`, `luckDecades`; Config.decades) say how big.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Materials = require(script.Parent.Materials)

type MaterialDef = Types.MaterialDef

local Pity = {}

-- The settings in use (Config.PITY; the specs and simulations swap them,
-- since Config is frozen).
Pity.settings = Config.PITY :: {
	enabled: boolean,
	early: number,
	late: number,
	fromDecade: number,
	toDecade: number,
	reach: number,
}

-- How many times the average wait a socket of 1 in `chance` waits at most.
function Pity.stretch(chance: number, chanceDecades: number?): number
	local s = Pity.settings
	local decades = if chance < math.huge
		then math.log10(math.max(chance, 1))
		else Config.decadesOr(chance, chanceDecades)
	local span = math.max(s.toDecade - s.fromDecade, 1e-9)
	local f = math.clamp((decades - s.fromDecade) / span, 0, 1)
	return s.early + (s.late - s.early) * f
end

-- The nails a hammer with this socket (1 in `chance`) and its own `luck`
-- takes on average to turn up something rarer than the socket; nil when
-- nothing rarer can come up.
function Pity.wait(
	chance: number,
	luck: number,
	chanceDecades: number?,
	luckDecades: number?
): number?
	local above = Materials.nextRarer(chance, chanceDecades)
	if not above then
		return nil
	end
	local own = math.max(1, luck)
	if above.chance < math.huge and own < math.huge then
		return math.max(1, above.chance / own)
	end
	return math.max(1, 10 ^ (above.decades - Config.decadesOr(own, luckDecades)))
end

-- The limit: at most this many nails in a row without one rarer than the
-- socket, the last of them guaranteed to be. Nil when pity is off or
-- nothing rarer than the socket can come up.
function Pity.limit(
	chance: number,
	luck: number,
	chanceDecades: number?,
	luckDecades: number?
): number?
	if not Pity.settings.enabled then
		return nil
	end
	local wait = Pity.wait(chance, luck, chanceDecades, luckDecades)
	if not wait then
		return nil
	end
	return math.max(2, math.ceil(Pity.stretch(chance, chanceDecades) * wait - 1e-9))
end

-- The owed nail for draw `u` (0, 1] at `luck`, with a socket of 1 in
-- `chance`: a find rarer than the socket, as a natural one would come out
-- (1 in X or rarer with chance A / X, A the next material up's), only kept
-- within `reach` times A; or what the draw gives at `luck` itself, if that
-- is rarer.
function Pity.owed(
	u: number,
	luck: number,
	chance: number,
	luckDecades: number?,
	chanceDecades: number?
): MaterialDef
	local natural = Materials.roll(luck, u, luckDecades)
	local above = Materials.nextRarer(chance, chanceDecades)
	if not above or not Config.rarerThan(above.chance, above.decades, luck, luckDecades) then
		return natural
	end
	-- the draw spread over (1 / reach, 1], so A / v reaches A to reach * A
	local floor = 1 / math.max(Pity.settings.reach, 1)
	local v = floor + math.clamp(u, 0, 1) * (1 - floor)
	local owed = Materials.roll(above.chance, v, above.decades)
	return if Config.rarerThan(natural.chance, natural.decades, owed.chance, owed.decades)
		then natural
		else owed
end

-- Whether the nail after `dry` nails in a row with nothing rarer than the
-- socket is owed one.
function Pity.due(dry: number, limit: number?): boolean
	return limit ~= nil and dry >= limit - 1
end

-- Whether a material of 1 in `materialChance` is rarer than a socket of 1
-- in `socketChance`.
-- (`materialDecades` and `socketDecades` when those are math.huge).
function Pity.rarer(
	materialChance: number,
	socketChance: number?,
	materialDecades: number?,
	socketDecades: number?
): boolean
	return socketChance ~= nil
		and Config.rarerThan(materialChance, materialDecades, socketChance, socketDecades)
end

return Pity
