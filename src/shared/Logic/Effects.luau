--!strict
-- Hammer special effects: what each kind does in a run (flattened into
-- RunStats numbers the run logic reads) and how menus describe it.
--
--   revive       value revives per run: a nail that would snap (or be torn
--                out by a boss) straightens instead; keep = combo kept
--   steady       value (0..1) of the combo's sway speed-up taken away
--   doubleTap    every `every` seconds, the next hit lands twice
--   frenzy       every `every` combo hits, a frenzy for `duration` seconds:
--                strikes value times stronger, luck times `luck`, and
--                wider windows
--   luckyPerfect each Perfect adds value times the hammer's luck to the run's luck
--   wideWindow   timing windows value wider (fraction)
--   coins        value more coins (fraction)
--   ironWill     value (0..1) less bending

local Types = require(script.Parent.Parent.Types)

type EffectDef = Types.EffectDef

local Effects = {}

Effects.NAMES = table.freeze({
	revive = "Second Wind",
	steady = "Steady Rhythm",
	doubleTap = "Double Tap",
	frenzy = "Frenzy",
	luckyPerfect = "Lucky Strikes",
	wideWindow = "True Aim",
	coins = "Gilded",
	ironWill = "Iron Will",
})

export type Flat = {
	revives: number,
	reviveKeep: number,
	steady: number,
	doubleTap: number,
	frenzyEvery: number,
	frenzyTime: number,
	frenzyPower: number,
	frenzyLuck: number,
	luckyPerfect: number,
	wideWindow: number,
	coinBonus: number,
	ironWill: number,
}

-- Every effect's numbers, summed where two of a kind stack.
function Effects.flatten(effects: { EffectDef }): Flat
	local flat: Flat = {
		revives = 0,
		reviveKeep = 0,
		steady = 0,
		doubleTap = 0,
		frenzyEvery = 0,
		frenzyTime = 0,
		frenzyPower = 1,
		frenzyLuck = 1,
		luckyPerfect = 0,
		wideWindow = 0,
		coinBonus = 0,
		ironWill = 0,
	}
	for _, effect in effects do
		local kind, value = effect.kind, effect.value
		if kind == "revive" then
			flat.revives += value
			flat.reviveKeep = math.max(flat.reviveKeep, effect.keep or 0)
		elseif kind == "steady" then
			flat.steady = math.clamp(flat.steady + value, 0, 1)
		elseif kind == "doubleTap" then
			local every = effect.every or 10
			flat.doubleTap = if flat.doubleTap > 0 then math.min(flat.doubleTap, every) else every
		elseif kind == "frenzy" then
			flat.frenzyEvery = effect.every or 30
			flat.frenzyTime = effect.duration or 10
			flat.frenzyPower = math.max(1, value)
			flat.frenzyLuck = math.max(1, effect.luck or 1)
		elseif kind == "luckyPerfect" then
			flat.luckyPerfect += value
		elseif kind == "wideWindow" then
			flat.wideWindow += value
		elseif kind == "coins" then
			flat.coinBonus += value
		elseif kind == "ironWill" then
			flat.ironWill = math.clamp(flat.ironWill + value, 0, 0.9)
		end
	end
	return flat
end

local function percent(x: number): string
	return `{math.floor(x * 100 + 0.5)}%`
end

-- One effect in a sentence.
function Effects.describe(effect: EffectDef): string
	local kind, value = effect.kind, effect.value
	if kind == "revive" then
		local times = if value == 1 then "once" else `{value} times`
		local keep = effect.keep or 0
		local kept = if keep >= 1
			then ", combo intact"
			elseif keep > 0 then `, keeping {percent(keep)} of your combo`
			else ""
		return `Revive {times} per run{kept}.`
	elseif kind == "steady" then
		return `The combo speeds the swing up {percent(value)} less.`
	elseif kind == "doubleTap" then
		return `Every {effect.every or 10}s, your next hit lands twice.`
	elseif kind == "frenzy" then
		return `Every {effect.every or 30} combo, enter Frenzy for {effect.duration or 10}s: strikes x{value}, luck x{effect.luck or 1}, wider timing.`
	elseif kind == "luckyPerfect" then
		return `Each Perfect adds {percent(value)} of this hammer's luck to the run.`
	elseif kind == "wideWindow" then
		return `Timing windows {percent(value)} wider.`
	elseif kind == "coins" then
		return `+{percent(value)} coins.`
	elseif kind == "ironWill" then
		return `Nails bend {percent(value)} less.`
	end
	return ""
end

-- The effects' name for menus: the hammer's own, or the first kind's.
function Effects.title(effects: { EffectDef }, name: string?): string?
	if #effects == 0 then
		return nil
	end
	return name or Effects.NAMES[effects[1].kind]
end

return Effects
