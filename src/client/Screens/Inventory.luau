--!strict
-- The sidebar's Hammer and Materials pages (Screens/HammerPage,
-- Screens/MaterialsPage), as the Menu sees them: built once, refreshed
-- from the profile while one shows. While no page shows, a changed profile
-- waits until one opens (at the bench, every finished nail pushes it).

local Client = script.Parent.Parent
local State = require(Client.State)
local HammerPage = require(script.Parent.HammerPage)
local MaterialsPage = require(script.Parent.MaterialsPage)

export type Page = "hammer" | "materials"

local Inventory = {}

local current: Page? = nil
local roots: { [Page]: Frame } = {}

local function rebuild()
	local profile = State.profile
	local page = current
	if not profile or not page then
		return
	end
	if page == "hammer" then
		HammerPage.refresh(profile)
	else
		MaterialsPage.refresh(profile)
	end
end

function Inventory.build(pages: { [Page]: Frame })
	roots = pages
	HammerPage.build(pages.hammer, rebuild)
	MaterialsPage.build(pages.materials, rebuild)
end

-- Redraws the page showing, if one is.
function Inventory.refresh()
	local page = current
	local root = if page then roots[page] else nil
	if root and root.Visible then
		rebuild()
	end
end

-- One of the pages opens (it isn't visible yet, so this rebuilds directly).
function Inventory.opened(page: Page, found: { [string]: boolean }?)
	current = page
	if page == "hammer" then
		HammerPage.opened()
	else
		MaterialsPage.opened(found)
	end
	rebuild()
end

function Inventory.frame(t: number)
	HammerPage.frame(t)
end

return Inventory
