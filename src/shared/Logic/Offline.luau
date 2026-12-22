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

-- Materials.roll with a binary search (the same answer, quicker for many
-- rolls): the rarest material in play the draw reaches (luck / u, drawn
-- closer past a 1-in-`pivot` socket: Materials.reach).
local PLAYABLE: { MaterialDef }? = nil
function Offline.roll(luck: number, u: number, pivot: number?): MaterialDef
	local list = PLAYABLE
	if not list then
		list = Materials.playable()
		PLAYABLE = list
	end
	local reach = Materials.reach(luck, u, pivot)
	local lo, hi = 1, #list
	if list[1].chance > reach then
		return list[1]
	end
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if list[mid].chance <= reach then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return list[lo]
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
-- Apprentice. Nil when nothing counts. `pivot`: the hammer's socket (1 in
-- this), past which finds are drawn closer as on the bench.
function Offline.gains(
	away: number,
	perks: Perks,
	luck: number,
	reach: number,
	coinMult: number,
	draw: () -> number,
	pivot: number?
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
		local material = Offline.roll(luck, draw(), pivot)
		if material.chance <= reach then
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
