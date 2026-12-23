--!strict
-- What the bench does while its player is away, with the Strongbox (coins)
-- and the Clockwork Apprentice (materials): one nail every
-- Config.OFFLINE.every seconds (sooner with the Great Bellows) for up to
-- the hours the upgrades allow, each rolled with the luck it is given.
-- Only nails AUTO could break count (request: "one that unlocks offline
-- material grinding (only below the auto threshold)"); the rest are
-- passed over. Pure: the server runs it once when a player comes back,
-- with its own random draws.

local Config = require(script.Parent.Parent.Config)
local Types = require(script.Parent.Parent.Types)
local Materials = require(script.Parent.Materials)
local Market = require(script.Parent.Market)

type Perks = Types.Perks
type OfflineReport = Types.OfflineReport
type MaterialDef = Types.MaterialDef

local Offline = {}

-- One nail's material while away: Materials.roll (a binary search, on the
-- base track and in the loops alike).
-- `luckDecades`: the luck's decades when it is math.huge (the loops).
function Offline.roll(luck: number, u: number, luckDecades: number?): MaterialDef
	return Materials.roll(luck, u, luckDecades)
end

-- Seconds between nails while away with these perks.
function Offline.every(perks: Perks): number
	return Config.OFFLINE.every / math.max(1, perks.offlineRate)
end

-- The time away that counts: none under Config.OFFLINE.least, at most
-- the hours the perks allow.
function Offline.counted(away: number, perks: Perks): number
	if away ~= away or away < Config.OFFLINE.least then
		return 0
	end
	return math.min(away, perks.offlineHours * 3600)
end

-- What `away` seconds away earned: nails rolled at `luck` (draws from
-- `draw`, each in (0, 1]); those no rarer than `reach` (AUTO's) pay
-- Market.pay(chance, coinMult) with the Strongbox and are kept with the
-- Apprentice. Nil when nothing counts. `luckDecades` and `reachDecades`:
-- their decades when luck or reach is math.huge (past what a number holds).
function Offline.gains(
	away: number,
	perks: Perks,
	luck: number,
	reach: number,
	coinMult: number,
	draw: () -> number,
	luckDecades: number?,
	reachDecades: number?
): OfflineReport?
	if not perks.offlineCoins and not perks.offlineMaterials then
		return nil
	end
	local seconds = Offline.counted(away, perks)
	local nails = math.floor(seconds / Offline.every(perks))
	if nails < 1 then
		return nil
	end
	local rolls = math.min(nails, Config.OFFLINE.rolls)
	local coins = 0
	local worked = 0
	local materials: { [string]: number } = {}
	for _ = 1, rolls do
		local material = Offline.roll(luck, draw(), luckDecades)
		local taken = if material.chance < math.huge and reach < math.huge
			then material.chance <= reach
			else material.decades <= Config.decadesOr(reach, reachDecades) + 1e-9
		if taken then
			worked += 1
			if perks.offlineCoins then
				coins += Market.pay(material.chance, coinMult)
			end
			if perks.offlineMaterials then
				materials[material.id] = (materials[material.id] or 0) + 1
			end
		end
	end
	-- past `rolls`, the rest pay in proportion (their materials aren't kept)
	local scale = nails / rolls
	return {
		seconds = seconds,
		nails = math.floor(worked * scale + 0.5),
		coins = math.floor(coins * scale + 0.5),
		materials = materials,
	}
end

return Offline
