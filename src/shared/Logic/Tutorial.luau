--!strict
-- The tutorial a new player gets on their first join: a short card for each
-- step, with a gold ring round what it is about. A step moves on when the
-- player does what it asks (strikes, drives a nail home, opens a tab), or
-- with its Next button when it only tells something. Skip ends it at any
-- point. Once it ends the server marks the profile (tutorialDone) and it
-- never shows again; leaving part way starts it over next time.
-- Pure: Client.Controllers.Tutorial shows it.

local Tutorial = {}

-- What the player did: struck, drove a nail home, opened a tab, or pressed
-- the card's Next.
export type Event = "strike" | "nail" | "tab" | "next"

export type Step = {
	id: string,
	title: string,
	text: string,
	-- what the ring goes round (Client.Controllers.Tutorial finds it):
	-- "strike", "auto", "autoAdd" or "tab:<id>"; nil for no ring
	target: string?,
	-- what moves it on; nil: its Next button
	waitFor: Event?,
	tab: string?, -- with waitFor "tab": the tab that has to open
	where: "top" | "bottom", -- where the card sits: top centre, or bottom
	-- centre on a page whose top is busy
}

local STEPS: { Step } = {
	{
		id = "strike",
		title = "Strike",
		text = "The hammer swings over the nail. Press STRIKE when it's right over the nail's head.",
		target = "strike",
		waitFor = "strike",
		where = "top",
	},
	{
		id = "drive",
		title = "Drive it home",
		text = "Every hit drives the nail deeper. Hits right over the head build your combo; three off-centre hits snap the nail.",
		target = "strike",
		waitFor = "nail",
		where = "top",
	},
	{
		id = "find",
		title = "Materials",
		text = "A nail driven home breaks the slab: you keep its material and earn coins. Rarer materials are harder to nail.",
		where = "top",
	},
	{
		id = "auto",
		title = "AUTO",
		text = "AUTO strikes for you on common nails. Rarer ones wait for you.",
		target = "auto",
		where = "top",
	},
	{
		id = "hammer",
		title = "Your hammer",
		text = "Open the Hammer tab.",
		target = "tab:hammer",
		waitFor = "tab",
		tab = "hammer",
		where = "top",
	},
	{
		id = "parts",
		title = "Build it",
		text = "The Head gives power, the Handle control and the Socket luck. Auto Add picks your best materials; Combine makes the hammer.",
		target = "autoAdd",
		where = "bottom",
	},
	{
		id = "more",
		title = "Potions, Market, Wheel",
		text = "Drink potions for a boost, buy more at the Market, and spin the Wheel every day.",
		target = "tab:wheel",
		where = "top",
	},
}
Tutorial.STEPS = STEPS

-- Whether a player with this profile gets the tutorial: only a profile
-- that says it hasn't been done (one saved before the tutorial existed
-- says it has).
function Tutorial.shouldRun(profile: { tutorialDone: boolean? }?): boolean
	return profile ~= nil and profile.tutorialDone == false
end

-- The step after `index` once `event` happens (`tab`: the tab that
-- opened): the next one if it's what the step waits for, else the same.
function Tutorial.advance(index: number, event: Event, tab: string?): number
	local step = STEPS[index]
	if not step then
		return index
	end
	if step.waitFor == nil then
		return if event == "next" then index + 1 else index
	end
	if event ~= step.waitFor then
		return index
	end
	if event == "tab" and step.tab ~= nil and tab ~= step.tab then
		return index
	end
	return index + 1
end

-- Whether the tutorial is over at `index`.
function Tutorial.finished(index: number): boolean
	return index > #STEPS
end

-- "2 / 7": how far along it is.
function Tutorial.counter(index: number): string
	return `{math.clamp(index, 1, #STEPS)} / {#STEPS}`
end

return Tutorial
