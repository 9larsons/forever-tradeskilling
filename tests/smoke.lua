-- Smoke test: loads the add-on against a stubbed WoW client and drives scan, render, sort, filter and select.
-- Run from the repo root: luajit tests/smoke.lua
-- It proves the Lua runs; it can't prove the real client behaves like these stubs.

local ADDON_DIR = "ForeverTradeskilling/"
local failures = 0
local function check(cond, msg)
	if not cond then
		failures = failures + 1
		print("FAIL: " .. msg)
	end
end

-- Generic frame stub -----------------------------------------------------------

local frames = {}
local function NewFrame(kind)
	local f = { _kind = kind, _shown = true, _scripts = {}, _text = "", _events = {} }
	-- Unknown CamelCase keys act as no-op methods; lowercase fields read as nil like on a real frame.
	setmetatable(f, { __index = function(_, k)
		if type(k) == "string" and k:match("^%u") then return function() return nil end end
		return nil
	end })
	function f:Show() self:SetShown(true) end
	function f:Hide() self:SetShown(false) end
	function f:SetShown(s)
		local was = self._shown
		self._shown = s and true or false
		if s and not was and self._scripts.OnShow then self._scripts.OnShow(self) end
		if not s and was and self._scripts.OnHide then self._scripts.OnHide(self) end
	end
	function f:IsShown() return self._shown end
	function f:IsVisible() return self._shown end
	function f:SetScript(name, fn) self._scripts[name] = fn end
	function f:HookScript(name, fn)
		local old = self._scripts[name]
		self._scripts[name] = function(...) if old then old(...) end fn(...) end
	end
	function f:GetScript(name) return self._scripts[name] end
	function f:SetText(t) self._text = t end
	function f:GetText() return self._text end
	function f:GetChecked() return self._checked end
	function f:SetChecked(c) self._checked = c end
	function f:RegisterEvent(e) self._events[e] = true end
	function f:UnregisterEvent(e) self._events[e] = nil end
	function f:CreateTexture() return NewFrame("Texture") end
	function f:CreateFontString() return NewFrame("FontString") end
	function f:GetFontString()
		if not rawget(self, "_fs") then rawset(self, "_fs", NewFrame("FontString")) end
		return rawget(self, "_fs")
	end
	function f:GetFrameStrata() return "MEDIUM" end
	function f:GetFrameLevel() return 1 end
	function f:ForEachFrame(fn) for _, row in ipairs(rawget(self, "_rows") or {}) do fn(row) end end
	function f:SetDataProvider(dp)
		self._rows = {}
		for _, data in ipairs(dp._items) do
			local row = NewFrame("Button")
			self._view._init(row, data)
			table.insert(self._rows, row)
		end
	end
	table.insert(frames, f)
	return f
end

-- Client stubs -----------------------------------------------------------------

_G.CreateFrame = function(kind, name, parent, template)
	local f = NewFrame(kind)
	if template and template:find("BasicFrameTemplate") then f.CloseButton = NewFrame("Button") end
	if name then _G[name] = f end
	return f
end
_G.CopyTable = function(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
_G.C_Timer = { After = function(_, fn) fn() end }
_G.GameTooltip = NewFrame("GameTooltip")
_G.GameTooltip_Hide = function() end
_G.IsModifiedClick = function() return false end
_G.CreateDataProvider = function(items) return { _items = items } end
_G.ScrollBoxConstants = { RetainScrollPosition = true }
_G.CreateScrollBoxListLinearView = function()
	local v = NewFrame("View")
	function v:SetElementInitializer(_, fn) self._init = fn end
	return v
end
_G.ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, _, view) box._view = view end }
_G.Enum = { CraftingReagentType = { Basic = 1, Modifying = 0 }, TooltipDataType = { Item = 0 } }
local tooltipHook
_G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) tooltipHook = fn end }
_G.BATTLE_PET_SOURCE_1 = "Drop"
_G.BATTLE_PET_SOURCE_3 = "Vendor"
_G.SlashCmdList = {}

local ITEMS = {
	[2589] = { name = "Linen Cloth", sell = 13 },
	[2320] = { name = "Coarse Thread", sell = 2 },
	[2570] = { name = "Linen Shirt", sell = 15 },
	[2996] = { name = "Bolt of Linen Cloth", sell = 40 },
	[4343] = { name = "Brown Linen Pants", sell = 70 },
}
_G.C_Item = {
	GetItemNameByID = function(id) return ITEMS[id] and ITEMS[id].name end,
	RequestLoadItemDataByID = function() end,
	IsItemDataCachedByID = function(id) return ITEMS[id] ~= nil end,
	GetItemInfo = function(id)
		local it = ITEMS[id]
		if not it then return nil end
		return it.name, nil, 1, 1, 1, "Trade", "Cloth", 20, "", 0, it.sell
	end,
	GetItemIconByID = function() return 1 end,
}

local RECIPES = {
	[2963] = { name = "Bolt of Linen Cloth", learned = true, output = 2996, reagents = { { 2589, 2 } } },
	[2385] = { name = "Brown Linen Vest", learned = false, output = nil, reagents = { { 2996, 1 }, { 2320, 1 } },
		source = "|cFFFFD200Trainer|r" },
	[7633] = { name = "Blue Linen Robe", learned = false, output = 4343, reagents = { { 2996, 2 }, { 2320, 1 } },
		source = "|cFFFFD200Vendor: |rDrake Lindgren|n|cFFFFD200Zone: |rElwynn Forest|n|cFFFFD200Cost: |r1s" },
	[9999] = { name = "Mystery Shirt", learned = false, output = 2570, reagents = { { 9998, 3 } } },
}
_G.C_TradeSkillUI = {
	IsTradeSkillReady = function() return true end,
	GetAllRecipeIDs = function() return { 2963, 2385, 7633, 9999 } end,
	GetRecipeInfo = function(id)
		local r = RECIPES[id]
		return r and { recipeID = id, name = r.name, learned = r.learned, icon = 1, categoryID = 1 }
	end,
	GetRecipeSchematic = function(id)
		local r = RECIPES[id]
		local slots = {}
		for i, rg in ipairs(r.reagents) do
			slots[i] = { reagentType = 1, quantityRequired = rg[2], reagents = { { itemID = rg[1] } } }
		end
		return { name = r.name, icon = 1, outputItemID = r.output, quantityMin = 1, quantityMax = 1,
			reagentSlotSchematics = slots }
	end,
	GetRecipeSourceText = function(id) return RECIPES[id].source end,
	GetBaseProfessionInfo = function() return { professionID = 197, professionName = "Tailoring" } end,
	GetChildProfessionInfo = function() return { professionID = 197, professionName = "Tailoring" } end,
	GetTradeSkillLineForRecipe = function() return 197, "Tailoring", nil end,
	GetRecipeLink = function(id) return "|Henchant:" .. id .. "|h[x]|h" end,
}
local selectedInBlizzard = {}
_G.ProfessionsFrame = NewFrame("Frame")
local page = NewFrame("Frame")
page.RecipeList = NewFrame("Frame")
page.SchematicForm = NewFrame("Frame")
function page:SelectRecipe(info, skip) table.insert(selectedInBlizzard, { info.recipeID, skip }) end
ProfessionsFrame.CraftingPage = page
_G.UnitFactionGroup = function() return "Horde" end
_G.C_Map = { GetMapInfo = function(id) return { name = "Map" .. id } end }
_G.C_TooltipInfo = { GetHyperlink = function(link)
	local id = link:match("Creature%-0%-0%-0%-0%-(%d+)")
	return { lines = { { leftText = "NPC" .. id } } }
end }
_G.C_QuestLog = { GetTitleForQuestID = function(id) return "Quest" .. id end }
_G.EventRegistry = { RegisterCallback = function() end }
local menuHooks = {}
_G.Menu = { ModifyMenu = function(tag, fn) menuHooks[tag] = fn end }

local AH = { [2589] = 10, [2320] = 50, [2996] = 30, [4343] = 400, [6272] = 500 }
_G.Auctionator = { API = { v1 = {
	GetAuctionPriceByItemID = function(_, id) return AH[id] end,
	GetVendorPriceByItemID = function(_, id) if id == 2320 then return 25 end end,
	GetAuctionAgeByItemID = function() return 0 end,
} } }

-- Load the add-on ----------------------------------------------------------------

local ns = {}
for line in io.lines(ADDON_DIR .. "ForeverTradeskilling.toc") do
	if line:match("%.lua$") then
		local chunk = assert(loadfile(ADDON_DIR .. line))
		chunk("ForeverTradeskilling", ns)
	end
end

local eventFrame = ns.eventFrame
local function Fire(event, ...) eventFrame._scripts.OnEvent(eventFrame, event, ...) end
Fire("ADDON_LOADED", "ForeverTradeskilling")
Fire("ADDON_LOADED", "Blizzard_Professions")
check(_G.ForeverTradeskillingList ~= nil, "panel built after Blizzard_Professions loads")

-- Pure helpers ---------------------------------------------------------------

check(ns.ParseMoney("1g20s") == 12000, "ParseMoney 1g20s")
check(ns.ParseMoney("2") == 20000, "ParseMoney bare number is gold")
check(ns.ParseMoney("50s") == 5000, "ParseMoney 50s")
check(ns.ParseMoney("-1g") == -10000, "ParseMoney negative")
check(ns.ParseMoney("") == nil, "ParseMoney empty")
check(ns.Money(12345, true) == "1g 23s 45c", "Money plain: " .. ns.Money(12345, true))
check(ns.Money(-5, true) == "-5c", "Money negative")
local kind, where = ns.Recipes.ClassifySource(RECIPES[7633].source)
check(kind == "vendor", "vendor source classified: " .. tostring(kind))
check(where == "Drake Lindgren, Elwynn Forest", "vendor where: " .. tostring(where))
check(ns.Recipes.ClassifySource(RECIPES[2385].source) == "trainer", "trainer classified")
check(ns.Recipes.ClassifySource(nil) == "unknown", "no source is unknown")

-- Scan + render --------------------------------------------------------------

ns.UI.SetShown(true)
local panel = _G.ForeverTradeskillingList
check(panel:IsShown(), "panel shown")
check(not page.RecipeList:IsShown(), "Blizzard list hidden under FTS")
check(#ns.Recipes.list == 4, "4 recipes scanned, got " .. #ns.Recipes.list)

local byID = {}
for _, rec in ipairs(ns.Recipes.list) do byID[rec.id] = rec end
-- Bolt: 2x linen @10 = 20 cost; sells 30 * 0.95 = 28.5 on AH vs vendor 40 -> vendor 40; profit 20
check(byID[2963].cost == 20, "bolt cost 20, got " .. tostring(byID[2963].cost))
check(byID[2963].sell == 40 and byID[2963].sellSrc == "vendor", "bolt sells to vendor for 40")
check(byID[2963].profit == 20, "bolt profit 20")
-- Pants: 2x bolt @30 + thread (vendor 25 < AH 50) = 85; sells 400*0.95 = 380; profit 295
check(byID[7633].cost == 85, "pants cost 85, got " .. tostring(byID[7633].cost))
check(byID[7633].profit == 295, "pants profit 295, got " .. tostring(byID[7633].profit))
check(byID[7633].kind == "vendor" and not byID[7633].learned, "robe unknown, from vendor (SourceDB)")
check(byID[7633].recipeItem == 6272 and byID[7633].recipeAH == 500, "robe recipe item 6272 on AH for 500")
check(byID[2385].kind == "trainer", "vest from trainer (SourceDB), got " .. tostring(byID[2385].kind))
check(byID[9999].kind == "unknown", "mystery not in SourceDB: unknown")
local lines = ns.Sources.Lines(ns.SourceDB[7633], 6)
check(#lines >= 1 and lines[1]:find("NPC") and lines[1]:find("Map"), "source lines name NPC and map: " .. tostring(lines[1]))
for _, l in ipairs(lines) do check(not l:find("Alliance only"), "Horde player sees no Alliance-only vendors") end
-- Vest: no output item -> no profit
check(byID[2385].profit == nil, "vest (no item) has no profit")
-- Mystery: reagent without price -> flagged
check(byID[9999].missing == 1 and not byID[9999].priced, "mystery flagged missing price")

local rows = panel and _G.ForeverTradeskillingList and (function()
	for _, f in ipairs(frames) do if rawget(f, "_rows") then return f._rows end end
end)()
check(rows and #rows == 4, "4 rows rendered")
check(rows[1].rec.id == 7633, "sorted by profit desc: pants first, got " .. tostring(rows[1].rec.id))

-- Filters
ns.db.show = "unknown"; ns.UI.Render()
check(#rows == 4, "(rows table replaced on render)")
local function CurrentRows() for _, f in ipairs(frames) do if rawget(f, "_rows") then return f._rows end end end
check(#CurrentRows() == 3, "unknown filter: 3 rows, got " .. #CurrentRows())
ns.db.show = "all"; ns.db.minProfit = 100; ns.UI.Render()
check(#CurrentRows() == 1, "min profit 1s: 1 row, got " .. #CurrentRows())
ns.db.minProfit = nil; ns.db.pricedOnly = true; ns.UI.Render()
check(#CurrentRows() == 2, "priced only: 2 rows, got " .. #CurrentRows())
ns.db.pricedOnly = false; ns.db.sortKey = "name"; ns.db.sortAsc = true; ns.UI.Render()
check(CurrentRows()[1].rec.id == 7633, "name sort asc: Blue Linen Robe first")

-- Select unknown + known
local row
for _, r in ipairs(CurrentRows()) do if r.rec.id == 7633 then row = r end end
row._scripts.OnClick(row)
check(#selectedInBlizzard == 0, "unknown recipe opens the FTS sheet, not Blizzard's pane")
check(not page.SchematicForm:IsShown(), "Blizzard's recipe pane hidden under the sheet")
row._scripts.OnEnter(row)
for _, r in ipairs(CurrentRows()) do if r.rec.id == 2963 then row = r end end
row._scripts.OnClick(row)
check(selectedInBlizzard[#selectedInBlizzard][1] == 2963, "known recipe selected in Blizzard")
check(page.SchematicForm:IsShown(), "Blizzard's recipe pane back for a known recipe")

ns.UI.SetShown(false)
check(page.RecipeList:IsShown(), "Blizzard list back when FTS off")
ns.UI.SetShown(true)
-- Blizzard filter menu toggle
local root = NewFrame("Menu")
menuHooks.MENU_PROFESSIONS_FILTER(nil, root)

-- Slash
SlashCmdList.FOREVERTRADESKILLING("dump")
SlashCmdList.FOREVERTRADESKILLING("")

-- Without Auctionator
_G.Auctionator = nil
ns.UI.SetShown(true)
ns.UI.Render()
check(byID[7633].sell == 70 and byID[7633].sellSrc == "vendor", "no Auctionator: falls back to vendor sell")

-- Fish ---------------------------------------------------------------------------------
_G.GetRealZoneText = function() return "Azshara" end
_G.ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" } }
_G.UISpecialFrames = {}
local function FishRows()
	for _, f in ipairs(frames) do
		local rows = rawget(f, "_rows")
		if rows and rows[1] and rows[1].rec and rows[1].rec.zones then return rows end
	end
	return {}
end
local zones = ns.Fish.Zones(13422)
check(zones[1].name == "Tanaris", "Stonescale Eel best share in Tanaris (83 of 276), got " .. tostring(zones[1].name))
local azs
for _, z in ipairs(zones) do if z.name == "Azshara" then azs = z end end
check(azs and azs.share > 0.25 and azs.share < 0.29, "Stonescale Eel ~27% of Azshara catches, got " .. tostring(azs and azs.share))
local eel
for _, z in ipairs(ns.Fish.Zones(13757)) do if z.name == "Azshara" then eel = z end end
check(eel and ns.Fish.Rarity(eel.share) == "rare", "Lightning Eel rare in Azshara")
check(#ns.Fish.Zones(6303) == 2, "fish without Wowhead counts fall back to ATT maps")
SlashCmdList.FOREVERTRADESKILLING("fish")
check(_G.ForeverTradeskillingFish:IsShown(), "fish window opens")
check(#FishRows() == 23, "23 fish listed, got " .. #FishRows())
ns.db.fishHere = true; ns.Fish.Render()
local hereCount = #FishRows()
check(hereCount > 5 and hereCount < 23, "this-zone filter narrows the list, got " .. hereCount)
ns.db.fishHideRare = true; ns.Fish.Render()
check(#FishRows() < hereCount, "hide rare removes Azshara's rare fish")
for _, r in ipairs(FishRows()) do r._scripts.OnEnter(r) end
-- catch log: 30 catches of Stonescale Eel here make own data win
_G.IsFishingLoot = function() return true end
_G.GetNumLootItems = function() return 1 end
_G.GetLootSlotLink = function() return "|Hitem:13422::|h[Stonescale Eel]|h" end
local function LootOpened()
	for _, f in ipairs(frames) do if f._events.LOOT_OPENED then f._scripts.OnEvent(f, "LOOT_OPENED") end end
end
LootOpened()
check(ns.db.catches == nil, "loot is left alone unless the catch log is on")
SlashCmdList.FOREVERTRADESKILLING("catches")
for _ = 1, 30 do LootOpened() end
check(ns.db.catches.Azshara._total == 30 and ns.db.catches.Azshara[13422] == 30, "catch log counts catches")
check(ns.Fish.Zones(13422)[1].share == 1, "own catches replace Wowhead numbers after 30")

-- Vendor prices ------------------------------------------------------------------------
-- Iron Oven: 10 Simple Flour (2s), 5 Refreshing Spring Water (25c for 5), 4 Soothing Spices (1s 60c), all from vendors.
local auctions = { [10284] = 171, [159] = 900, [3713] = 1 } -- AH prices must not be used, cheaper or not
local visited = {}
_G.Auctionator = { API = { v1 = {
	GetAuctionPriceByItemID = function(_, id) return auctions[id] end,
	GetVendorPriceByItemID = function(_, id) return visited[id] end,
} } }
local oven = { reagents = { { options = { 10284 }, qty = 10 }, { options = { 159 }, qty = 5 },
	{ options = { 3713 }, qty = 4 } }, learned = true, qmin = 1, qmax = 1 }
ns.Recipes.Evaluate(oven)
check(oven.cost == 2665, "Iron Oven mats at vendor prices: 26s 65c, got " .. ns.Money(oven.cost, true))
for _, rp in ipairs(oven.reagentPrices) do check(rp.src == "vendor", "Iron Oven reagent " .. rp.itemID .. " from vendor") end
visited = { [10284] = 180 } -- seen at a merchant, with a reputation discount
ns.Recipes.Evaluate(oven)
check(oven.cost == 2465, "price seen at a merchant beats the standard one, got " .. ns.Money(oven.cost, true))
auctions[2589] = 10
local price, src = ns.Prices.Buy(2589)
check(price == 10 and src == "ah", "Linen Cloth isn't sold by vendors: AH price")

-- Minimum profit and margin ---------------------------------------------------------------
local function minimum(text) local m, p = ns.ParseMinimum(text) return tostring(m) .. " " .. tostring(p) end
check(minimum("10%") == "nil 0.1", "10%, got " .. minimum("10%"))
check(minimum("5s 10%") == "500 0.1", "5s 10%, got " .. minimum("5s 10%"))
check(minimum("7.5% 1g20s") == "12000 0.075", "7.5% 1g20s, got " .. minimum("7.5% 1g20s"))
check(minimum("50s") == "5000 nil", "50s, got " .. minimum("50s"))
check(minimum("") == "nil nil", "empty minimum")
check(ns.MinimumText(500, 0.1) == "5s 10%", "minimum shown again as typed, got " .. ns.MinimumText(500, 0.1))

local oldList, oldScan = ns.Recipes.list, ns.Recipes.EvaluateAll
local function craft(id, name, cost, profit, missing)
	return { id = id, name = name, reagents = { {} }, reagentPrices = {}, output = 1, learned = true, kind = "known",
		cost = cost, sell = cost + profit, profit = profit, margin = cost > 0 and profit / cost or nil,
		missing = missing or 0, priced = not missing }
end
ns.Recipes.EvaluateAll = function() end
ns.Recipes.list = { craft(1, "Thin", 100000, 1000), craft(2, "Good", 1000, 900), craft(3, "Loss", 1000, -100),
	craft(4, "Guess", 10, 5000, 1) }
local function shown(margin, key)
	ns.db.show, ns.db.minProfit, ns.db.minMargin, ns.db.sortKey, ns.db.sortAsc = "all", nil, margin, key, false
	ns.UI.Render()
	local names = {}
	for _, f in ipairs(frames) do
		for _, row in ipairs(rawget(f, "_rows") or {}) do
			if rawget(row, "Margin") then
				table.insert(names, row.rec.name .. " " .. (row.Margin:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
			end
		end
	end
	return table.concat(names, ", ")
end
check(shown(nil, "margin") == "Good 90%, Thin 1%, Loss -10%, Guess -", "sorted by %, got " .. shown(nil, "margin"))
check(shown(0.1, "profit") == "Good 90%", "minimum 10% hides thin margins and guesses, got " .. shown(0.1, "profit"))
ns.db.minMargin = nil
ns.Recipes.list, ns.Recipes.EvaluateAll = oldList, oldScan

-- Merchant's Favor, reputation, can learn ------------------------------------------------
local standing, favor, faction, level = 1200, 12, "Horde", 25
_G.UnitFactionGroup = function() return faction end
_G.UnitLevel = function() return level end
_G.C_CurrencyInfo = { GetCurrencyInfo = function(id) return id == 3402 and { quantity = favor } or nil end }
_G.C_Reputation = { GetFactionDataByID = function(id)
	if id == 2587 then return { name = "Durotar Supply and Logistics", currentStanding = standing } end
end }
_G.C_Map = { GetMapInfo = function(id) return { name = id == 1413 and "The Barrens" or "map " .. id } end }
local relic = ns.Sources.Entry(1213622) -- an enchanting recipe: 240 Favor, Honored
check(ns.Sources.MainKind(relic) == "favor", "Favor recipes have their own source kind")
check(ns.Sources.FavorCost(relic) == 240, "Favor cost")
local text = ns.Sources.Lines(relic, 6)[1]
for _, want in ipairs({ "The Barrens 49.6, 29.8", "240 Favor", "you have 12", "Honored with Durotar", "1200/9000" }) do
	check(text:find(want, 1, true), "source line says " .. want .. ", got " .. text)
end
check(#ns.Sources.Lines(relic, 6) == 1, "Horde sees only the Horde vendor")
check(not ns.Sources.CanLearn(relic, 300), "reputation too low: can't learn")
standing = 9000
check(ns.Sources.CanLearn(relic, 300), "Honored and 300 skill: can learn")
check(not ns.Sources.CanLearn(relic, 299), "skill too low: can't learn")
faction = "Alliance"
check(not ns.Sources.CanLearn(relic, 300), "a faction the client doesn't know counts as not met")
faction = "Horde"

auctions = { [2770] = 10, [2771] = 5, [2840] = 1, [15994] = 1, [248703] = 700 }
visited = {}
local bundles = ns.Favor.Bundles(248683) -- Apprentice Ore: 20 Copper Ore or 20 Tin Ore
check(bundles[1].itemID == 2771 and bundles[1].cost == 100, "cheapest bundle first")
local best = ns.Favor.Cheapest(3)
-- 20 Copper Bars (20c) + the crate (7s) for 10 Favor. The ore crate has no price of its own, so it comes second.
check(#best == 2 and best[1].crateID == 248703 and best[1].total == 720 and best[1].per == 72, "crate price counts")
check(best[2].crateID == 248683 and best[2].total == nil and best[2].per == 20, "unpriced crate: fill only, listed last")
local bags = {}
_G.C_Item.GetItemCount = function(id) return bags[id] or 0 end
bags[248683] = 1
best = ns.Favor.Cheapest(3)
check(best[1].crateID == 248683 and best[1].total == 100, "a crate in your bags costs only the fill")
bags = {}
level = 60
check(#ns.Favor.Cheapest(9) == 3, "Artisan crates count from level 35")
ns.Favor.Print()
local tip = {}
_G.GameTooltip.AddDoubleLine = function(_, l, r) table.insert(tip, l .. " " .. r) end
tooltipHook(_G.GameTooltip, { id = 248703 })
tip = table.concat(tip, "\n")
for _, want in ipairs({ "20x", "This crate on the AH", "Fill it", "Buy and fill it" }) do
	check(tip:find(want, 1, true), "crate tooltip has " .. want .. ", got " .. tip)
end
tooltipHook(_G.GameTooltip, { id = 2589 })
tooltipHook(_G.GameTooltip, {})
local lines = table.concat(ns.Favor.Lines(240), "\n")
check(lines:find("The Barrens 50.0, 29.2", 1, true), "Horde turn-in is in the Barrens, got " .. lines)
favor = 500
check(#ns.Favor.Lines(240) == 2, "enough Favor: no crate advice")
local crates = 0
for id, crate in pairs(ns.FavorDB) do
	crates = crates + 1
	check(#crate.w >= 2 and crate.f > 0 and id > 0, "crate " .. id .. " has bundles")
end
check(crates == 30, "30 crates, got " .. crates)

if failures > 0 then
	print(failures .. " failure(s)")
	os.exit(1)
end
print("smoke test passed")
