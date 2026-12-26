-- Forever Tradeskilling :: UI
-- Lives inside the profession window, no extra width:
--   * the FTS list lies exactly over Blizzard's recipe list (toggle: Blizzard's Filter menu, the "<" button, /fts);
--   * clicking a known recipe selects it in Blizzard's pane as usual;
--   * clicking an unknown recipe covers Blizzard's recipe pane with a details sheet: where to learn it, the recipe
--     item and its AH price, the mats and the profit.

local _, ns = ...
local UI = {}
ns.UI = UI

local Recipes, Prices, Sources = ns.Recipes, ns.Prices, ns.Sources

local ROW_HEIGHT = 18
local LEVEL_BOOST = 600 -- above Blizzard's recipe pane and Auctionator's crafting info (frameLevel 520)
local COL = { icon = 14, name = 102, source = 50, profit = 60, margin = 36 } -- fills the 276 between the list's edges
local UNLEARNED_COLOR = "ffd05050"
local SHORT = { worlddrop = "W. Drop", known = "Known", unknown = "?" }

local list, sheet, scrollBox, summary
local selectedID
local headerButtons = {}

-- Filtering and sorting -------------------------------------------------------------

local function Matches(rec, search)
	local db = ns.db
	if db.show == "known" and not rec.learned then return false end
	if db.show == "unknown" and rec.learned then return false end
	if db.show == "canlearn" and not rec.canLearn then return false end
	if db.pricedOnly and not rec.priced then return false end
	if db.onAHOnly and not rec.recipeAH then return false end
	if db.minProfit and (not rec.profit or rec.profit < db.minProfit) then return false end
	if db.minMargin and (not rec.priced or (rec.margin and rec.margin < db.minMargin)) then return false end
	if search ~= "" and not (rec.name or ""):lower():find(search, 1, true) then
		local kind = Recipes.KINDS[rec.kind]
		if not (kind and kind.label:lower() == search) then return false end
	end
	return true
end

local SORT_VALUE = {
	profit = function(rec) return rec.profit end,
	margin = function(rec) return rec.priced and rec.margin or nil end, -- a missing price makes it look better than it is
	name = function(rec) return rec.name and rec.name:lower() end,
	source = function(rec) return (Recipes.KINDS[rec.kind] or Recipes.KINDS.unknown).order end,
}

local function Sort(items)
	local value = SORT_VALUE[ns.db.sortKey] or SORT_VALUE.profit
	local asc = ns.db.sortAsc
	table.sort(items, function(a, b)
		local va, vb = value(a), value(b)
		if va == nil and vb == nil then return (a.name or "") < (b.name or "") end
		if va == nil then return false end
		if vb == nil then return true end
		if va == vb then return (a.name or "") < (b.name or "") end
		if asc then return va < vb end
		return va > vb
	end)
end

-- Formatting ------------------------------------------------------------------------

local ItemName = ns.ItemName

local function ProfitText(rec)
	if rec.profit == nil then
		if not rec.output then return "|cff808080no item|r" end
		return ns.Money(nil)
	end
	local color = rec.profit >= 0 and "ff40ff40" or "ffff5050"
	return ("|c%s%s%s|r"):format(color, rec.missing > 0 and "~" or "", ns.Money(rec.profit, true))
end

-- Profit as a share of the mats: under 10% is orange, little to gain for the money you put in.
local function MarginText(rec)
	if not rec.priced or not rec.margin then return "|cff808080-|r" end
	local percent = math.floor(rec.margin * 100 + 0.5)
	local color = rec.margin < 0 and "ffff5050" or rec.margin < 0.1 and "ffff8000" or "ff40ff40"
	return ("|c%s%s|r"):format(color, percent > 999 and ">999%" or percent .. "%")
end

local function CostText(rec)
	if #rec.reagents == 0 then return "-" end
	if rec.missing > 0 then
		if rec.cost == 0 then return ns.Money(nil) end
		return "|cff808080~|r" .. ns.Money(rec.cost)
	end
	return ns.Money(rec.cost)
end

local function KindText(rec, short)
	local kind = Recipes.KINDS[rec.kind] or Recipes.KINDS.unknown
	local label = short and SHORT[rec.kind] or kind.label
	return ("|c%s%s|r"):format(kind.color, label)
end

local function SrcTag(src)
	if src == "ah" then return "|cff808080AH|r" end
	if src == "vendor" then return "|cff808080vendor|r" end
	return ""
end

local function FindRecord(recipeID)
	for _, rec in ipairs(Recipes.list) do
		if rec.id == recipeID then return rec end
	end
end

local function AuctionHouseOpen()
	return AuctionHouseFrame and AuctionHouseFrame:IsShown()
end

local function SearchAH(names)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not api or not AuctionHouseOpen() or #names == 0 then return end
	local fn = api.MultiSearchExact or api.MultiSearch
	pcall(fn, "ForeverTradeskilling", names)
end

-- Details sheet (unknown recipes) ------------------------------------------------------

local function RenderSheet()
	if not sheet then return end
	local rec = selectedID and FindRecord(selectedID)
	if not rec or rec.learned or not list:IsShown() then
		sheet:Hide()
		return
	end
	sheet:Show()
	sheet.Icon:SetTexture(rec.icon)
	sheet.Icon:SetDesaturated(true)
	sheet.Title:SetText(("|c%s%s|r"):format(UNLEARNED_COLOR, rec.name or "?"))
	local sub = "Not learned"
	if rec.skill then
		sub = sub .. (" - needs %s %d"):format(Recipes.professionName or "skill", rec.skill)
		if (Recipes.skillLevel or 0) > 0 then sub = sub .. (" (you have %d)"):format(Recipes.skillLevel) end
	end
	sheet.Sub:SetText(sub)

	-- Recipe item row
	if rec.recipeItem then
		sheet.RecipeItem.itemID = rec.recipeItem
		local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(rec.recipeItem)
		sheet.RecipeItem.Icon:SetTexture(icon or 134939)
		local age = Prices.AuctionAge(rec.recipeItem)
		local ageText = age and age > 0 and (" |cff808080(%dd old)|r"):format(age) or ""
		sheet.RecipeItem.Text:SetText(("%s   AH: %s%s"):format(ItemName(rec.recipeItem),
			rec.recipeAH and ns.Money(rec.recipeAH) or "|cff808080none seen|r", ageText))
		sheet.RecipeItem:Show()
	else
		sheet.RecipeItem:Hide()
	end

	local lines = {}
	table.insert(lines, "|cffffd100Learn it from|r")
	local sourceLines = rec.entry and Sources.Lines(rec.entry, 6) or {}
	if #sourceLines > 0 then
		for _, l in ipairs(sourceLines) do table.insert(lines, "  " .. l) end
	elseif rec.sourceText then
		table.insert(lines, "  " .. (rec.sourceText:gsub("|n", "\n  ")))
	else
		table.insert(lines, "  |cff808080Unknown. Not in the source database.|r")
	end
	local favor = Sources.FavorCost(rec.entry)
	if favor then
		table.insert(lines, "")
		for _, l in ipairs(ns.Favor.Lines(favor)) do table.insert(lines, l) end
	end
	table.insert(lines, "")
	if #rec.reagents == 0 then
		table.insert(lines, "|cff808080No reagents.|r")
	else
		table.insert(lines, "|cffffd100Mats|r")
		for _, rp in ipairs(rec.reagentPrices or {}) do
			table.insert(lines, ("  %dx %s   %s %s = %s"):format(rp.qty, ItemName(rp.itemID), ns.Money(rp.unit),
				SrcTag(rp.src), ns.Money(rp.unit and rp.unit * rp.qty or nil)))
		end
	end
	table.insert(lines, "")
	local costLine = "To craft: " .. CostText(rec)
	if rec.missing > 0 then costLine = costLine .. ("  |cffff8000(%d without a price)|r"):format(rec.missing) end
	table.insert(lines, costLine)
	if rec.output then
		local qty = rec.qmin == rec.qmax and tostring(rec.qmin) or (rec.qmin .. "-" .. rec.qmax)
		local how = rec.sellSrc == "ah" and ("AH after %d%% cut"):format((ns.db.ahCut or 0.05) * 100)
			or rec.sellSrc == "vendor" and "vendor" or "no price"
		table.insert(lines, ("Makes %sx %s, worth %s (%s)"):format(qty, ItemName(rec.output), ns.Money(rec.sell), how))
		local margin = rec.margin and ("  (%+d%%)"):format(math.floor(rec.margin * 100 + 0.5)) or ""
		table.insert(lines, "Profit per craft: " .. ProfitText(rec) .. margin)
		if rec.profit and rec.profit > 0 and rec.recipeAH then
			table.insert(lines, ("|cff808080Recipe pays for itself after %d crafts.|r"):format(math.ceil(rec.recipeAH / rec.profit)))
		end
	else
		table.insert(lines, "|cff808080Makes no item (enchant or similar): no sale price.|r")
	end
	sheet.Body:SetText(table.concat(lines, "\n"))

	local ahOpen = AuctionHouseOpen() and Prices.HasAuctionator()
	sheet.SearchRecipe:SetEnabled(ahOpen and rec.recipeItem ~= nil)
	sheet.SearchMats:SetEnabled(ahOpen and #rec.reagents > 0)
end

local function BuildSheet(page)
	local form = page.SchematicForm
	sheet = CreateFrame("Frame", nil, page, "InsetFrameTemplate")
	sheet:SetAllPoints(form)
	sheet:EnableMouse(true)
	-- Blizzard's recipe pane (and Auctionator's lines on it) drew over the sheet whatever its frame level, so the pane
	-- is hidden while the sheet shows. Hidden, it still anchors the sheet. It comes back when the sheet hides.
	sheet:SetScript("OnShow", function(self)
		self:SetFrameLevel(math.min(math.max(form:GetFrameLevel(), 520) + LEVEL_BOOST, 9000))
		form:Hide()
	end)
	sheet:SetScript("OnHide", function() form:Show() end)
	local bg = sheet:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(0.06, 0.05, 0.04, 1)

	sheet.Icon = sheet:CreateTexture(nil, "ARTWORK")
	sheet.Icon:SetSize(40, 40)
	sheet.Icon:SetPoint("TOPLEFT", 16, -16)
	sheet.Title = sheet:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	sheet.Title:SetPoint("TOPLEFT", sheet.Icon, "TOPRIGHT", 10, -2)
	sheet.Title:SetPoint("RIGHT", -34, 0)
	sheet.Title:SetJustifyH("LEFT")
	sheet.Sub = sheet:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	sheet.Sub:SetPoint("TOPLEFT", sheet.Title, "BOTTOMLEFT", 0, -4)

	local close = CreateFrame("Button", nil, sheet, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)
	close:SetScript("OnClick", function()
		selectedID = nil
		sheet:Hide()
		if scrollBox then scrollBox:ForEachFrame(function(row) row.Selected:Hide() end) end
	end)

	-- The recipe item: hover for its tooltip, shift-click to link, click to search the AH.
	local item = CreateFrame("Button", nil, sheet)
	item:SetHeight(22)
	item:SetPoint("TOPLEFT", sheet.Icon, "BOTTOMLEFT", 0, -10)
	item:SetPoint("RIGHT", -16, 0)
	item.Icon = item:CreateTexture(nil, "ARTWORK")
	item.Icon:SetSize(20, 20)
	item.Icon:SetPoint("LEFT")
	item.Text = item:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	item.Text:SetPoint("LEFT", item.Icon, "RIGHT", 6, 0)
	item.Text:SetPoint("RIGHT")
	item.Text:SetJustifyH("LEFT")
	local hl = item:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.08)
	item:SetScript("OnEnter", function(self)
		if not self.itemID then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:AddLine("Shift-click: link.  Click (AH open): search it.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	item:SetScript("OnLeave", GameTooltip_Hide)
	item:SetScript("OnClick", function(self)
		if not self.itemID then return end
		if IsModifiedClick("CHATLINK") then
			local link = select(2, ns.ItemInfo(self.itemID))
			if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
			return
		end
		SearchAH({ ItemName(self.itemID) })
	end)
	sheet.RecipeItem = item

	sheet.Body = sheet:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sheet.Body:SetPoint("TOPLEFT", item, "BOTTOMLEFT", 0, -10)
	sheet.Body:SetPoint("BOTTOMRIGHT", -16, 40)
	sheet.Body:SetJustifyH("LEFT")
	sheet.Body:SetJustifyV("TOP")
	sheet.Body:SetSpacing(2)

	local function Button(text, tip, onClick)
		local b = CreateFrame("Button", nil, sheet, "UIPanelButtonTemplate")
		b:SetSize(130, 22)
		b:SetText(text)
		b:SetScript("OnClick", onClick)
		b:SetMotionScriptsWhileDisabled(true)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(tip, 1, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", GameTooltip_Hide)
		return b
	end
	sheet.SearchRecipe = Button("Search AH: recipe", "Search the auction house for the recipe item (AH must be open).",
		function()
			local rec = selectedID and FindRecord(selectedID)
			if rec and rec.recipeItem then SearchAH({ ItemName(rec.recipeItem) }) end
		end)
	sheet.SearchRecipe:SetPoint("BOTTOMLEFT", 14, 12)
	sheet.SearchMats = Button("Search AH: mats", "Search the auction house for this recipe's reagents (AH must be open).",
		function()
			local rec = selectedID and FindRecord(selectedID)
			if not rec then return end
			local names = {}
			for _, rp in ipairs(rec.reagentPrices or {}) do table.insert(names, ItemName(rp.itemID)) end
			SearchAH(names)
		end)
	sheet.SearchMats:SetPoint("LEFT", sheet.SearchRecipe, "RIGHT", 8, 0)
	sheet:Hide()
end

-- Selecting -----------------------------------------------------------------------------

local function UpdateSelectionHighlight()
	if scrollBox then
		scrollBox:ForEachFrame(function(row) row.Selected:SetShown(row.recipeID == selectedID) end)
	end
end

local function Select(rec)
	selectedID = rec.id
	if rec.learned then
		if sheet then sheet:Hide() end
		local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
		local info = C_TradeSkillUI.GetRecipeInfo(rec.id)
		if page and info and page.SelectRecipe then
			pcall(page.SelectRecipe, page, info)
		end
	else
		RenderSheet()
	end
	UpdateSelectionHighlight()
end

-- Rows ----------------------------------------------------------------------------------

local function RowOnEnter(row)
	local rec = row.rec
	if not rec then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	if rec.output then GameTooltip:SetItemByID(rec.output) else GameTooltip:SetText(rec.name or "?") end
	GameTooltip:AddLine(" ")
	if not rec.learned then
		GameTooltip:AddLine("Not learned" .. (rec.skill and (" (needs " .. rec.skill .. ")") or ""), 1, 0.4, 0.4)
		for _, l in ipairs(rec.entry and Sources.Lines(rec.entry, 3) or {}) do GameTooltip:AddLine(l, 1, 1, 1, true) end
		if rec.recipeItem then
			GameTooltip:AddDoubleLine("Recipe on AH", rec.recipeAH and ns.Money(rec.recipeAH) or "|cff808080none seen|r",
				1, 0.82, 0, 1, 1, 1)
		end
	end
	GameTooltip:AddDoubleLine("Mats", CostText(rec), 1, 0.82, 0, 1, 1, 1)
	for _, rp in ipairs(rec.reagentPrices or {}) do
		GameTooltip:AddDoubleLine(("  %dx %s"):format(rp.qty, ItemName(rp.itemID)),
			("%s %s"):format(ns.Money(rp.unit and rp.unit * rp.qty or nil), SrcTag(rp.src)), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	GameTooltip:AddDoubleLine("Worth", ns.Money(rec.sell), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Profit", ProfitText(rec) .. (rec.priced and rec.margin and " (" .. MarginText(rec) .. ")" or ""), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:Show()
end

local function RowOnClick(row)
	local rec = row.rec
	if not rec then return end
	if IsModifiedClick("CHATLINK") then
		local link = C_TradeSkillUI.GetRecipeLink and C_TradeSkillUI.GetRecipeLink(rec.id)
		if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
		return
	end
	Select(rec)
end

local function BuildRow(row)
	row:SetHeight(ROW_HEIGHT)
	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.Highlight:SetAllPoints()
	row.Highlight:SetColorTexture(1, 1, 1, 0.08)
	row.Selected = row:CreateTexture(nil, "BACKGROUND")
	row.Selected:SetAllPoints()
	row.Selected:SetColorTexture(1, 0.82, 0, 0.18)
	row.Selected:Hide()
	row.Icon = row:CreateTexture(nil, "ARTWORK")
	row.Icon:SetSize(COL.icon, COL.icon)
	row.Icon:SetPoint("LEFT", 2, 0)
	local function Text(width, justify, anchor)
		local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		fs:SetWidth(width)
		fs:SetJustifyH(justify)
		fs:SetWordWrap(false)
		fs:SetPoint("LEFT", anchor, "RIGHT", 3, 0)
		return fs
	end
	row.Name = Text(COL.name, "LEFT", row.Icon)
	row.Source = Text(COL.source, "LEFT", row.Name)
	row.Profit = Text(COL.profit, "RIGHT", row.Source)
	row.Margin = Text(COL.margin, "RIGHT", row.Profit)
	row:SetScript("OnEnter", RowOnEnter)
	row:SetScript("OnLeave", GameTooltip_Hide)
	row:SetScript("OnClick", RowOnClick)
	row:RegisterForClicks("LeftButtonUp")
	row.built = true
end

local function InitRow(row, rec)
	if not row.built then BuildRow(row) end
	row.rec = rec
	row.recipeID = rec.id
	row.Icon:SetTexture(rec.icon)
	row.Icon:SetDesaturated(not rec.learned)
	row.Name:SetText(rec.learned and rec.name or ("|c%s%s|r"):format(UNLEARNED_COLOR, rec.name or "?"))
	local source = KindText(rec, true)
	if rec.recipeAH then source = source .. " |cffffd700$|r" end
	row.Source:SetText(source)
	row.Profit:SetText(ProfitText(rec))
	row.Margin:SetText(MarginText(rec))
	row.Selected:SetShown(rec.id == selectedID)
end

-- Rendering -------------------------------------------------------------------------------

local SHOW_LABEL = { all = "Show: All", known = "Known", unknown = "Unknown", canlearn = "Can learn" }

local function UpdateHeaders()
	for key, button in pairs(headerButtons) do
		local label = button.label
		if ns.db.sortKey == key then label = label .. (ns.db.sortAsc and " ^" or " v") end
		button:SetText(label)
	end
end

-- On screen, not just "shown": a frame inside a closed window still answers true to IsShown().
local function OnScreen()
	return list and list:IsVisible()
end

function UI.Render()
	if not OnScreen() then return end
	Recipes.EvaluateAll()
	local search = list.Search:GetText():lower()
	local shown, unknown = {}, 0
	for _, rec in ipairs(Recipes.list) do
		if not rec.learned then unknown = unknown + 1 end
		if Matches(rec, search) then table.insert(shown, rec) end
	end
	Sort(shown)
	scrollBox:SetDataProvider(CreateDataProvider(shown), ScrollBoxConstants.RetainScrollPosition)
	local ah = Prices.HasAuctionator() and "" or "  |cffff5050no Auctionator|r"
	summary:SetText(("%d recipes, %d unknown, %d shown%s"):format(#Recipes.list, unknown, #shown, ah))
	list.ShowButton:SetText(SHOW_LABEL[ns.db.show] or SHOW_LABEL.all)
	UpdateHeaders()
	RenderSheet()
end

local FISHING = 356
local openProfession -- the profession on screen, nil while the window is closed

-- Fishing has no recipes to list: open the fish list instead, once per visit, so closing it sticks.
local function ProfessionOpened()
	local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
	local id = base and base.professionID or 0
	if id == 0 or id == openProfession then return end
	openProfession = id
	if id == FISHING then ns.Fish.Show(true) else ns.Fish.HideAuto() end
end

function UI.Refresh()
	if not OnScreen() then return end
	ProfessionOpened()
	Recipes.Scan()
	UI.Render()
end

local refreshSoon = ns.Debounce(0.3, function() UI.Refresh() end)
local renderSoon = ns.Debounce(0.5, function() UI.Render() end)

-- Building the list ---------------------------------------------------------------------------

local function Tooltip(frame, text)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(text, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function HeaderButton(key, label, width, anchor, justify, tip)
	local b = CreateFrame("Button", nil, list)
	b:SetSize(width, 16)
	b:SetPoint("LEFT", anchor, "RIGHT", 3, 0)
	b:SetNormalFontObject("GameFontNormalSmall")
	b:SetHighlightFontObject("GameFontHighlightSmall")
	b.label = label
	b:SetText(label)
	local fs = b:GetFontString()
	if fs then fs:SetJustifyH(justify or "LEFT"); fs:SetAllPoints() end
	b:SetScript("OnClick", function()
		if ns.db.sortKey == key then
			ns.db.sortAsc = not ns.db.sortAsc
		else
			ns.db.sortKey = key
			ns.db.sortAsc = (key == "name" or key == "source")
		end
		UI.Render()
	end)
	if tip then Tooltip(b, tip) end
	headerButtons[key] = b
	return b
end

local function Check(label, tip, key, anchor)
	local c = CreateFrame("CheckButton", nil, list, "UICheckButtonTemplate")
	c:SetSize(20, 20)
	c:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
	c:SetChecked(ns.db[key])
	c:SetScript("OnClick", function(self)
		ns.db[key] = self:GetChecked() and true or false
		UI.Render()
	end)
	Tooltip(c, tip)
	local text = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	text:SetPoint("LEFT", c, "RIGHT", 0, 0)
	text:SetText(label)
	return text
end

local function BuildList(page)
	local blizzardList = page.RecipeList
	list = CreateFrame("Frame", "ForeverTradeskillingList", page, "InsetFrameTemplate")
	list:SetAllPoints(blizzardList)
	list:EnableMouse(true)
	local bg = list:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(0.06, 0.05, 0.04, 1)

	-- Row 1: search, show, back to Blizzard's list
	local search = CreateFrame("EditBox", nil, list, "SearchBoxTemplate")
	search:SetSize(128, 20)
	search:SetPoint("TOPLEFT", 12, -8)
	search:SetAutoFocus(false)
	search:HookScript("OnTextChanged", function() renderSoon() end)
	search:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("A recipe's name, or a source: favor, trainer, vendor, quest, drop, dungeon.", 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	search:HookScript("OnLeave", GameTooltip_Hide)
	list.Search = search

	local showButton = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
	showButton:SetSize(90, 22)
	showButton:SetPoint("LEFT", search, "RIGHT", 4, 0)
	showButton:SetScript("OnClick", function()
		local nextShow = { all = "unknown", unknown = "canlearn", canlearn = "known", known = "all" }
		ns.db.show = nextShow[ns.db.show] or "all"
		UI.Render()
	end)
	Tooltip(showButton, "Click through: all, unknown, can learn, known. Can learn: a trainer, vendor or quest has it for "
		.. "you now, going by your skill, faction and reputation.")
	list.ShowButton = showButton

	local back = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
	back:SetSize(24, 22)
	back:SetPoint("LEFT", showButton, "RIGHT", 2, 0)
	back:SetText("<")
	back:SetScript("OnClick", function() UI.SetShown(false) end)
	Tooltip(back, "Back to Blizzard's list. Bring FTS back from Blizzard's Filter menu or /fts.")

	-- Row 2: min profit, priced only, recipe on AH
	local minLabel = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	minLabel:SetPoint("TOPLEFT", 14, -36)
	minLabel:SetText("Min")
	local minBox = CreateFrame("EditBox", nil, list, "InputBoxTemplate")
	minBox:SetSize(62, 18)
	minBox:SetPoint("LEFT", minLabel, "RIGHT", 8, 0)
	minBox:SetAutoFocus(false)
	minBox:SetText(ns.MinimumText(ns.db.minProfit, ns.db.minMargin))
	minBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	minBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	minBox:SetScript("OnEditFocusLost", function(self)
		ns.db.minProfit, ns.db.minMargin = ns.ParseMinimum(self:GetText())
		UI.Render()
	end)
	Tooltip(minBox, "Minimum profit per craft, as money (50s, 1g20s, 2 = 2 gold), as a share of the mats (10%), or both (50s 10%). "
		.. "Empty for none. With a %, recipes missing a price are hidden.")
	local pricedText = Check("Priced", "Hide recipes where the result or a reagent has no price yet.", "pricedOnly", minBox)
	Check("Recipe on AH", "Only unknown recipes whose recipe item Auctionator has seen on the AH (marked $).",
		"onAHOnly", pricedText)

	-- Row 3: headers
	local headerAnchor = CreateFrame("Frame", nil, list)
	headerAnchor:SetSize(COL.icon, 16)
	headerAnchor:SetPoint("TOPLEFT", 10, -58)
	local hName = HeaderButton("name", "Recipe", COL.name, headerAnchor)
	local hSource = HeaderButton("source", "Source", COL.source, hName, "LEFT",
		"Where to learn it. $ = the recipe item is on the AH.")
	local hProfit = HeaderButton("profit", "Profit", COL.profit, hSource, "RIGHT",
		"Per craft: the result's worth (AH after the cut, or vendor) minus mats. ~ = some mats have no price.")

	HeaderButton("margin", "%", COL.margin, hProfit, "RIGHT",
		"Profit as a share of what the mats cost: 10s on 10g of mats is 1%. Orange is under 10%. - = a price is missing.")

	local fishButton = CreateFrame("Button", nil, list, "UIPanelButtonTemplate")
	fishButton:SetSize(40, 18)
	fishButton:SetPoint("BOTTOMRIGHT", -8, 4)
	fishButton:SetText("Fish")
	fishButton:SetScript("OnClick", function() ns.Fish.Toggle() end)
	Tooltip(fishButton, "Every raw fish: where, how common, what it sells for. Also /fts fish.")

	summary = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	summary:SetPoint("BOTTOMLEFT", 12, 8)
	summary:SetPoint("RIGHT", fishButton, "LEFT", -4, 0)
	summary:SetJustifyH("LEFT")

	scrollBox = CreateFrame("Frame", nil, list, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 8, -76)
	scrollBox:SetPoint("BOTTOMRIGHT", -20, 24)
	local scrollBar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

	list:SetScript("OnShow", function() UI.Refresh() end)
	list:SetScript("OnHide", function()
		if sheet then sheet:Hide() end
		openProfession = nil
		ns.Fish.HideAuto()
	end)
	list:Hide()

	-- Blizzard's list is hidden while FTS shows (it drew over ours otherwise). Hidden frames still anchor the recipe
	-- pane, which hangs off its right edge. If Blizzard shows it again, hide it again.
	blizzardList:HookScript("OnShow", function(self)
		if ns.db.shown and list then self:Hide() end
	end)
end

function UI.SetShown(shown)
	ns.db.shown = shown and true or false
	if not list then return end
	local blizzardList = ProfessionsFrame.CraftingPage.RecipeList
	list:SetShown(ns.db.shown)
	blizzardList:SetShown(not ns.db.shown)
	if not ns.db.shown and sheet then sheet:Hide() end
end

function UI.Toggle()
	if not list then
		ns.Print("open a profession window first")
		return
	end
	UI.SetShown(not list:IsShown())
end

local function Setup()
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	if list or not page or not page.RecipeList or not page.SchematicForm then return end
	BuildList(page)
	BuildSheet(page)
	UI.SetShown(ns.db.shown)

	-- A checkbox in Blizzard's own Filter menu to switch lists.
	if Menu and Menu.ModifyMenu then
		Menu.ModifyMenu("MENU_PROFESSIONS_FILTER", function(_, rootDescription)
			rootDescription:CreateDivider()
			rootDescription:CreateCheckbox("Forever Tradeskilling list", function() return ns.db.shown end,
				function() UI.SetShown(not ns.db.shown) end)
		end)
	end
	-- Blizzard selected a recipe (its own list, a link, our click on a known one): the sheet goes away.
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("Professions.RecipeSelected", function()
			local rec = selectedID and FindRecord(selectedID)
			if (not rec or rec.learned) and sheet then sheet:Hide() end
		end, UI)
	end
	ProfessionsFrame:HookScript("OnShow", function()
		if ns.db.shown then UI.Refresh() end
	end)
	Prices.OnUpdate(function() if OnScreen() then renderSoon() end end)
end

-- Events ----------------------------------------------------------------------------------

local function OnProfessionsLoaded()
	local ok, err = pcall(Setup)
	if not ok then ns.Print("could not attach to the profession window:", err) end
end

if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_Professions") then
	OnProfessionsLoaded()
elseif EventUtil and EventUtil.ContinueOnAddOnLoaded then
	EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", OnProfessionsLoaded)
else
	ns.On("ADDON_LOADED", function(_, name)
		if name == "Blizzard_Professions" then OnProfessionsLoaded() end
	end)
end

for _, event in ipairs({ "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_SHOW", "NEW_RECIPE_LEARNED",
	"TRADE_SKILL_DATA_SOURCE_CHANGED", "SKILL_LINES_CHANGED" }) do
	ns.On(event, function() if OnScreen() then refreshSoon() end end)
end
local function RenderIfOnScreen()
	if OnScreen() then renderSoon() end
end
ns.OnData(RenderIfOnScreen)
for _, event in ipairs({ "MERCHANT_SHOW", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
	ns.On(event, RenderIfOnScreen)
end
