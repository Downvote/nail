--!strict
-- The tutorial a new player gets on their first join: a short card for each
-- step, with a gold ring round what it is about. A step moves on when the
-- player does what it asks (strikes, breaks a slab, turns AUTO on, opens a
-- tab, combines a hammer), or with its Next button when it only tells
-- something. Skip ends it at any point. Once it ends the server marks the
-- profile (tutorialDone) and it never shows again; leaving part way starts
-- it over next time. While a step that asks for strikes is up, a ring
-- closes on the nail's head and meets it as the hammer passes over it
-- (Tutorial.cue): strike then. The first step counts only your own hit
-- with the hammer over the nail (Tutorial.strikeCounts), and every step
-- stays up Tutorial.READ_TIME before it can move on. The step that asks for Auto Add and Combine
-- comes with three materials to build with (Tutorial.GIFT, given once by
-- Server.Systems.Tutorial). The lines are the user's own (request: "the
-- tutorial steps should be as such, and remove the titles of tutorial
-- steps"). Pure: Client.Controllers.Tutorial shows it.

local Tutorial = {}

-- What the player did: struck, broke a slab (drove its nail home), turned
-- AUTO on, opened a tab, combined a hammer, or pressed the card's Next.
export type Event = "strike" | "nail" | "auto" | "tab" | "combine" | "next"

export type Step = {
	id: string,
	-- the step's words, no title; *words* between stars are picked out in
	-- gold and a newline starts a new line (Tutorial.rich)
	text: string,
	-- what the rings go round (Client.Controllers.Tutorial finds them):
	-- "strike", "auto", "build" (Auto Add, or Combine once it can be
	-- pressed) or "tab:<id>"; nil for none
	targets: { string }?,
	-- what moves it on; nil: its Next button
	waitFor: Event?,
	-- with waitFor: its Next button moves it on as well
	orNext: boolean?,
	-- with waitFor "tab": the tab that has to open. Otherwise the page the
	-- step is about: until it's open the ring goes round its tab instead
	-- and there is no Next.
	tab: string?,
	cue: boolean?, -- the ring that closes on the nail when to strike
	gift: boolean?, -- the server gives Tutorial.GIFT as it shows (once ever)
}

local STEPS: { Step } = {
	{
		id = "strike",
		text = "Tap *strike* when the hammer is directly above the nail!",
		targets = { "strike" },
		waitFor = "strike",
		cue = true,
	},
	{
		id = "break",
		text = "Breaking slabs gives you *materials* to upgrade your hammer and lets you earn *coins*.\nRarer slabs are harder to break.",
		targets = { "strike" },
		waitFor = "nail",
		cue = true,
	},
	{
		id = "auto",
		text = "Press *AUTO*! It breaks materials which are common, based on your *luck* stat.",
		targets = { "auto" },
		waitFor = "auto",
		orNext = true,
	},
	-- no "In the hammer tab:" and no Next: it moves on as the Hammer tab
	-- opens (request: "For the hammer step, no need for "in the hammer
	-- tab:", or the next button")
	{
		id = "hammer",
		text = "Materials you break can be used to upgrade your hammer! The rarer they are, the better their stats. Click the *hammer* tab.",
		targets = { "tab:hammer" },
		waitFor = "tab",
		tab = "hammer",
	},
	{
		id = "build",
		text = "For now, here are *3 materials* you can use. Click *Auto add* to add them to your hammer, then click *Combine*!",
		targets = { "build" },
		waitFor = "combine",
		tab = "hammer",
		gift = true,
	},
	{
		id = "more",
		-- request: "Change the last line to "You can also check the market
		-- or the wheel to get potions. You only get one spin a day, so check
		-- it daily!""
		text = "You can also check the *market* or the *wheel* to get potions. You only get one spin a day, so check it daily!",
		targets = { "tab:market", "tab:wheel" },
	},
}
Tutorial.STEPS = STEPS

-- The three materials the "build" step hands over, one for each slot of the
-- hammer: a head (Steel, power), a handle (Bamboo, control) and a socket
-- (Brass, luck), each the best of the three in its own slot and better
-- than the starter hammer's part there, so Auto Add puts all three in.
Tutorial.GIFT = table.freeze({ "steel", "bamboo", "brass" })

-- Whether a step's Next button shows: a step that only tells, or one that
-- also takes Next, once the page it is about (if any) is open.
function Tutorial.hasNext(step: Step, tabOpen: string?): boolean
	if step.waitFor ~= nil and not step.orNext then
		return false
	end
	return step.tab == nil or step.waitFor == "tab" or tabOpen == step.tab
end

-- How long (seconds) a step stays up before anything can move it on, so
-- its line can be read: a strike that comes sooner doesn't count, and
-- anything else that comes sooner moves it on once the time is up (Next
-- is a button the player pressed, so it always counts).
Tutorial.READ_TIME = 2

-- Whether `event`, `shownFor` seconds after the step came up, counts now
-- ("now"), once READ_TIME is up ("later"), or not at all ("drop").
function Tutorial.timing(event: Event, shownFor: number): "now" | "later" | "drop"
	if event == "next" or shownFor >= Tutorial.READ_TIME then
		return "now"
	end
	return if event == "strike" then "drop" else "later"
end

-- Whether a strike counts for the first step ("Tap strike when the hammer
-- is directly above the nail!"): your own tap, not AUTO's, that lands with
-- the hammer over the nail (Perfect or Good). A miss or an off-centre hit
-- leaves the line up.
function Tutorial.strikeCounts(outcome: { quality: string, auto: boolean? }): boolean
	if outcome.auto == true then
		return false
	end
	return outcome.quality == "Perfect" or outcome.quality == "Good"
end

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
	if event == "next" and (step.waitFor == nil or step.orNext) then
		return index + 1
	end
	if step.waitFor == nil then
		return index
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

-- A step's words as rich text: *words* in `gold` (a hex colour such as
-- "FFD040"), a newline as a line break, anything that would read as markup
-- kept as plain text.
function Tutorial.rich(text: string, gold: string): string
	local safe = string.gsub(string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")
	local lit = string.gsub(safe, "%*([^%*]+)%*", `<font color="#{gold}">%1</font>`)
	return (string.gsub(lit, "\n", "<br />"))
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
