--!strict
-- The tutorial a new player gets on their first join: a short card for each
-- step, with a gold ring round what it is about. A step moves on when the
-- player does what it asks (strikes, drives a nail home, opens a tab), or
-- with its Next button when it only tells something. Skip ends it at any
-- point. Once it ends the server marks the profile (tutorialDone) and it
-- never shows again; leaving part way starts it over next time. While a
-- step that asks for strikes is up, a ring closes on the nail's head and
-- meets it as the hammer passes over it (Tutorial.cue): strike then.
-- Pure: Client.Controllers.Tutorial shows it.

local Tutorial = {}

-- What the player did: struck, drove a nail home, opened a tab, or pressed
-- the card's Next.
export type Event = "strike" | "nail" | "tab" | "next"

export type Step = {
	id: string,
	title: string,
	-- one short line; *words* between stars are picked out in gold
	-- (Tutorial.rich)
	text: string,
	-- what the ring goes round (Client.Controllers.Tutorial finds it):
	-- "strike", "auto", "autoAdd" or "tab:<id>"; nil for no ring
	target: string?,
	-- what moves it on; nil: its Next button
	waitFor: Event?,
	tab: string?, -- with waitFor "tab": the tab that has to open
	where: "top" | "bottom", -- where the card sits: top centre, or bottom
	-- centre on a page whose top is busy
	cue: boolean?, -- the ring that closes on the nail when to strike
}

local STEPS: { Step } = {
	{
		id = "strike",
		title = "Strike!",
		text = "Tap *STRIKE* as the rings meet.",
		target = "strike",
		waitFor = "strike",
		where = "top",
		cue = true,
	},
	{
		id = "drive",
		title = "Drive it home",
		text = "Centred hits build a *combo*. Three glancing hits snap the nail.",
		target = "strike",
		waitFor = "nail",
		where = "top",
		cue = true,
	},
	{
		id = "find",
		title = "Break the slab",
		text = "Keep its *material* and earn *coins*. Rarer slabs are harder.",
		where = "top",
	},
	{
		id = "auto",
		title = "AUTO",
		text = "*AUTO* strikes common nails for you.",
		target = "auto",
		where = "top",
	},
	{
		id = "hammer",
		title = "Your hammer",
		text = "Open the *Hammer* tab.",
		target = "tab:hammer",
		waitFor = "tab",
		tab = "hammer",
		where = "top",
	},
	{
		id = "parts",
		title = "Build it",
		text = "Tap *Auto Add*, then *Combine*.",
		target = "autoAdd",
		where = "bottom",
	},
	{
		id = "more",
		title = "Extras",
		text = "*Potions* boost you, the *Market* sells them, the *Wheel* spins daily.",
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

-- A step's line as rich text: *words* in `gold` (a hex colour such as
-- "FFD040"), anything that would read as markup kept as plain text.
function Tutorial.rich(text: string, gold: string): string
	local safe = string.gsub(string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")
	return (string.gsub(safe, "%*([^%*]+)%*", `<font color="#{gold}">%1</font>`))
end

-- A step's line with the stars taken out (what it reads as).
function Tutorial.plain(text: string): string
	return (string.gsub(text, "%*", ""))
end

---------------------------------------------------------------------------
-- The hit ring
---------------------------------------------------------------------------
-- A ring closes on the nail's head, at an even speed so it can be read
-- ahead, and meets it as the hammer is right over the head
-- (Run.nextCentre): the moment to strike. It shows from CUE_LEAD seconds
-- before, starts CUE_SPREAD times the head ring's size larger, and the
-- head ring lights as they meet and fades CUE_FLASH seconds after. The
-- closing ring is the fainter the further it is from the head ring: it
-- shows from nothing and is solid as they meet (request: "Make the outer
-- ring more transparent when it is further from the inner one").
Tutorial.CUE_LEAD = 0.6
Tutorial.CUE_SPREAD = 2.2
Tutorial.CUE_FLASH = 0.22
local CUE_LIGHT = 0.15 -- seconds before the meeting the head ring starts to light

export type Cue = {
	scale: number, -- the closing ring's size, in head rings (1: they meet)
	ring: number, -- how solid the closing ring is (0 hidden .. 1)
	lit: number, -- how lit the head ring is (0 .. 1: strike now)
}

-- The ring `remaining` seconds before the hammer is over the head
-- (negative: that long after).
function Tutorial.cue(remaining: number): Cue
	local lead, flash = Tutorial.CUE_LEAD, Tutorial.CUE_FLASH
	if remaining > lead or remaining < -flash then
		return { scale = 1 + Tutorial.CUE_SPREAD, ring = 0, lit = 0 }
	end
	if remaining >= 0 then
		local u = remaining / lead -- 1 as it shows .. 0 as they meet
		return {
			scale = 1 + Tutorial.CUE_SPREAD * u,
			-- as solid as it is near: the gap between the rings closes with u
			ring = 1 - u,
			lit = math.clamp(1 - remaining / CUE_LIGHT, 0, 1),
		}
	end
	local after = 1 + remaining / flash -- 1 as they meet .. 0 once faded
	return { scale = 1, ring = after, lit = after }
end

return Tutorial
