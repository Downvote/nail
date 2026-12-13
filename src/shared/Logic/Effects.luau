--!strict
-- Hammer special effects: what each kind does in a run (flattened into
-- RunStats numbers the run logic reads) and how menus describe it.
--
--   revive       value revives per run: a nail that would snap (or be torn
--                out by a boss) straightens instead; keep = combo kept
--   doubleTap    every `every` seconds, the next hit lands twice
--   frenzy       every `every` combo hits, a frenzy for `duration` seconds:
--                strikes value times stronger and luck times `luck` (the
--                timing windows stay as they are)
--   luckyPerfect each Perfect adds value times the hammer's luck to the run's luck
--   wideWindow   timing windows value wider (fraction)
--   doubleFind   a value (0..1) chance that a break's material comes twice
--   ironWill     value (0..1) less bending

local Types = require(script.Parent.Parent.Types)

type EffectDef = Types.EffectDef

local Effects = {}

Effects.NAMES = table.freeze({
	revive = "Second Wind",
	doubleTap = "Double Tap",
	frenzy = "Frenzy",
	luckyPerfect = "Lucky Strikes",
	wideWindow = "True Aim",
	doubleFind = "Gilded",
	ironWill = "Iron Will",
})

export type Flat = {
	revives: number,
	reviveKeep: number,
	doubleTap: number,
	frenzyEvery: number,
	frenzyTime: number,
	frenzyPower: number,
	frenzyLuck: number,
	luckyPerfect: number,
	wideWindow: number,
	doubleFind: number,
	ironWill: number,
}

-- Every effect's numbers, summed where two of a kind stack.
function Effects.flatten(effects: { EffectDef }): Flat
	local flat: Flat = {
		revives = 0,
		reviveKeep = 0,
		doubleTap = 0,
		frenzyEvery = 0,
		frenzyTime = 0,
		frenzyPower = 1,
		frenzyLuck = 1,
		luckyPerfect = 0,
		wideWindow = 0,
		doubleFind = 0,
		ironWill = 0,
	}
	for _, effect in effects do
		local kind, value = effect.kind, effect.value
		if kind == "revive" then
			flat.revives += value
			flat.reviveKeep = math.max(flat.reviveKeep, effect.keep or 0)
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
		elseif kind == "doubleFind" then
			flat.doubleFind = math.clamp(flat.doubleFind + value, 0, 1)
		elseif kind == "ironWill" then
			flat.ironWill = math.clamp(flat.ironWill + value, 0, 0.9)
		end
	end
	return flat
end

local function percent(x: number): string
	return `{math.floor(x * 100 + 0.5)}%`
end

local function round3(x: number): number
	return math.floor(x * 1000 + 0.5) / 1000
end

-- An effect at `strength` times its own (a hammer part's ability, Logic/
-- Parts): amounts scale, a frenzy's bonuses scale and it comes sooner or
-- later, a double tap comes sooner or later, and a revive keeps more or
-- less of the combo (and at three times or more, comes twice).
function Effects.scale(effect: EffectDef, strength: number): EffectDef
	local f = math.max(0, strength)
	local kind, value = effect.kind, effect.value
	local out: EffectDef = table.clone(effect)
	if kind == "revive" then
		out.value = math.clamp(math.floor(value * (if f >= 3 then 2 else 1)), 1, 3)
		if effect.keep then
			out.keep = math.clamp(round3(effect.keep * f), 0, 1)
		end
	elseif kind == "doubleTap" then
		out.every =
			math.max(2, math.floor((effect.every or 10) / math.max(f, 0.05) * 10 + 0.5) / 10)
	elseif kind == "frenzy" then
		out.value = round3(1 + (value - 1) * f)
		out.luck = round3(1 + ((effect.luck or 1) - 1) * f)
		out.every = math.max(5, math.floor((effect.every or 30) / math.max(f, 0.05) + 0.5))
	elseif kind == "ironWill" then
		out.value = math.min(0.9, round3(value * f))
	elseif kind == "wideWindow" or kind == "doubleFind" then
		out.value = math.min(1, round3(value * f))
	else
		out.value = round3(value * f)
	end
	return out
end

-- Every effect at `strength` (see Effects.scale).
function Effects.scaleAll(effects: { EffectDef }, strength: number): { EffectDef }
	local out: { EffectDef } = {}
	for i, effect in effects do
		out[i] = Effects.scale(effect, strength)
	end
	return out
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
		return `Revive {times} per nail{kept}.`
	elseif kind == "doubleTap" then
		return `Every {effect.every or 10}s, your next hit lands twice.`
	elseif kind == "frenzy" then
		return `Every {effect.every or 30} combo, enter Frenzy for {effect.duration or 10}s: strikes x{value}, luck x{effect.luck or 1}.`
	elseif kind == "luckyPerfect" then
		return `Each Perfect adds {percent(value)} of this hammer's luck to the run.`
	elseif kind == "wideWindow" then
		return `Timing windows {percent(value)} wider.`
	elseif kind == "doubleFind" then
		return `{percent(value)} chance to double the materials earned from a break.`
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
