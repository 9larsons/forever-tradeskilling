-- Forever Tradeskilling :: UI
-- A panel docked to the right of the profession window: every recipe (known and unknown) with its source, mats
-- cost and expected profit; sortable, filterable by profit; a details box for the selected recipe.

local _, ns = ...
local UI = {}
ns.UI = UI

local Recipes, Prices = ns.Recipes, ns.Prices

local WIDTH = 450
local ROW_HEIGHT = 20
local DETAIL_HEIGHT = 200
local COL = { icon = 16, name = 150, source = 84, cost = 70, profit = 74 }
local UNLEARNED_COLOR = "ffd05050"

local panel, scrollBox, detail, summary, toggleButton
local selectedID
local headerButtons = {}

-- Filtering and sorting -------------------------------------------------------

local function Matches(rec, search)
	local db = ns.db
	if db.show == "known" and not rec.learned then return false end
	if db.show == "unknown" and rec.learned then return false end
	if db.pricedOnly and not rec.priced then return false end
	if db.minProfit then
		if not rec.profit or rec.profit < db.minProfit then return false end
	end
	if search and search ~= "" then
		local name = (rec.name or ""):lower()
		if not name:find(search, 1, true) then return false end
	end
	return true
end

local SORT_VALUE = {
	profit = function(rec) return rec.profit end,
	margin = function(rec) return rec.margin end,
	cost = function(rec) return rec.missing == 0 and rec.cost or nil end,
	name = function(rec) return rec.name and rec.name:lower() end,
	source = function(rec) return Recipes.KINDS[rec.kind].order end,
}

local function Sorted(list)
	local key, asc = ns.db.sortKey, ns.db.sortAsc
	local value = SORT_VALUE[key] or SORT_VALUE.profit
	table.sort(list, function(a, b)
		local va, vb = value(a), value(b)
		-- Missing values always sink to the bottom, whatever the direction.
		if va == nil and vb == nil then return (a.name or "") < (b.name or "") end
		if va == nil then return false end
		if vb == nil then return true end
		if va == vb then return (a.name or "") < (b.name or "") end
		if asc then return va < vb end
		return va > vb
	end)
	return list
end

-- Formatting --------------------------------------------------------------

local function ItemName(itemID)
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	if not name then
		if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
		return "item " .. itemID
	end
	return name
end

local function ProfitText(rec)
	if rec.profit == nil then
		if not rec.output then return "|cff808080no item|r" end
		return ns.Money(nil)
	end
	local color = rec.profit >= 0 and "ff40ff40" or "ffff5050"
	local prefix = rec.missing > 0 and "~" or ""
	return ("|c%s%s%s|r"):format(color, prefix, ns.Money(rec.profit, true))
end

local function CostText(rec)
	if #rec.reagents == 0 then return "-" end
	if rec.missing > 0 then
		if rec.cost == 0 then return ns.Money(nil) end
		return "|cff808080~|r" .. ns.Money(rec.cost)
	end
	return ns.Money(rec.cost)
end

local function SourceText(rec)
	local kind = Recipes.KINDS[rec.kind] or Recipes.KINDS.unknown
	return ("|c%s%s|r"):format(kind.color, kind.label)
end

local function SrcTag(src)
	if src == "ah" then return "|cff808080AH|r" end
	if src == "vendor" then return "|cff808080vendor|r" end
	return ""
end

-- Details -------------------------------------------------------------------

local function FindRecord(recipeID)
	for _, rec in ipairs(Recipes.list) do
		if rec.id == recipeID then return rec end
	end
end

local function RenderDetail()
	if not detail then return end
	local rec = selectedID and FindRecord(selectedID)
	if not rec then
		detail.Title:SetText("Select a recipe")
		detail.Icon:SetTexture(nil)
		detail.Body:SetText("Click any recipe above. Unknown recipes show where they come from.\n\n"
			.. "Shift-click: link in chat.   Hover: item tooltip.")
		return
	end
	detail.Icon:SetTexture(rec.icon)
	detail.Icon:SetDesaturated(not rec.learned)
	if rec.learned then
		detail.Title:SetText(rec.name)
	else
		detail.Title:SetText(("|c%s%s|r  |cff808080(not learned)|r"):format(UNLEARNED_COLOR, rec.name or "?"))
	end

	local lines = {}
	if not rec.learned then
		local kind = Recipes.KINDS[rec.kind] or Recipes.KINDS.unknown
		table.insert(lines, ("|c%sSource: %s|r"):format(kind.color, kind.label))
		if rec.sourceText then
			table.insert(lines, (rec.sourceText:gsub("|n", "\n")))
		else
			table.insert(lines, "|cff808080The game gives no source text for this recipe.|r")
		end
		table.insert(lines, "")
	end

	if #rec.reagents == 0 then
		table.insert(lines, "|cff808080No reagents.|r")
	else
		table.insert(lines, "|cffffd100Mats|r")
		for _, rp in ipairs(rec.reagentPrices or {}) do
			local total = rp.unit and rp.unit * rp.qty or nil
			table.insert(lines, ("  %dx %s   %s %s = %s"):format(rp.qty, ItemName(rp.itemID),
				ns.Money(rp.unit), SrcTag(rp.src), ns.Money(total)))
		end
	end
	table.insert(lines, "")
	local costLine = "Cost: " .. ns.Money(#rec.reagents > 0 and rec.cost or 0)
	if rec.missing > 0 then costLine = costLine .. ("  |cffff8000(%d without a price)|r"):format(rec.missing) end
	table.insert(lines, costLine)
	if rec.output then
		local qty = rec.qmin == rec.qmax and tostring(rec.qmin) or (rec.qmin .. "-" .. rec.qmax)
		local how = rec.sellSrc == "ah" and ("AH after %d%% cut"):format((ns.db.ahCut or 0.05) * 100)
			or rec.sellSrc == "vendor" and "vendor" or "no price"
		table.insert(lines, ("Makes %sx %s, worth %s (%s)"):format(qty, ItemName(rec.output), ns.Money(rec.sell), how))
		local margin = rec.margin and ("  (%+d%%)"):format(math.floor(rec.margin * 100 + 0.5)) or ""
		table.insert(lines, "Profit: " .. ProfitText(rec) .. margin)
		local age = Prices.AuctionAge(rec.output)
		if age and age > 0 then
			table.insert(lines, ("|cff808080AH price is %d day%s old|r"):format(age, age == 1 and "" or "s"))
		end
	else
		table.insert(lines, "|cff808080Makes no item (enchant or similar): no sale price.|r")
	end
	detail.Body:SetText(table.concat(lines, "\n"))
end

-- Selecting a recipe in Blizzard's own pane. Known recipes are selected in its list; unknown ones are shown in its
-- detail pane only (they're not in its list), greyed out with Blizzard's own "unlearned recipe" source button.
local function ShowInBlizzard(rec)
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	if not page or not page.SelectRecipe then return end
	local info = C_TradeSkillUI.GetRecipeInfo(rec.id)
	if not info then return end
	if rec.learned then
		pcall(page.SelectRecipe, page, info)
		if page.RecipeList and page.RecipeList.SelectRecipe then
			pcall(page.RecipeList.SelectRecipe, page.RecipeList, info, true)
		end
	elseif ns.db.previewInBlizzard then
		pcall(page.SelectRecipe, page, info, true)
	end
end

local function Select(rec)
	selectedID = rec.id
	ShowInBlizzard(rec)
	RenderDetail()
	if scrollBox then
		scrollBox:ForEachFrame(function(row) row.Selected:SetShown(row.recipeID == selectedID) end)
	end
end

-- Rows ----------------------------------------------------------------------

local function RowOnEnter(row)
	local rec = row.rec
	if not rec then return end
	GameTooltip:SetOwner(row, "ANCHOR_LEFT")
	if rec.output then
		GameTooltip:SetItemByID(rec.output)
	else
		GameTooltip:SetText(rec.name or "?")
	end
	GameTooltip:AddLine(" ")
	if not rec.learned then
		GameTooltip:AddLine(("Not learned. Source: %s%s"):format(Recipes.KINDS[rec.kind].label,
			rec.where and (" - " .. rec.where) or ""), 1, 0.4, 0.4, true)
	end
	GameTooltip:AddDoubleLine("Mats cost", CostText(rec), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Worth", ns.Money(rec.sell), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Profit", ProfitText(rec), 1, 0.82, 0, 1, 1, 1)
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
	row.Selected:SetColorTexture(1, 0.82, 0, 0.15)
	row.Selected:Hide()

	row.Icon = row:CreateTexture(nil, "ARTWORK")
	row.Icon:SetSize(COL.icon, COL.icon)
	row.Icon:SetPoint("LEFT", 2, 0)

	local function Text(width, justify, anchor, offset)
		local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		fs:SetWidth(width)
		fs:SetJustifyH(justify)
		fs:SetWordWrap(false)
		fs:SetPoint("LEFT", anchor, "RIGHT", offset or 4, 0)
		return fs
	end
	row.Name = Text(COL.name, "LEFT", row.Icon)
	row.Source = Text(COL.source, "LEFT", row.Name)
	row.Cost = Text(COL.cost, "RIGHT", row.Source)
	row.Profit = Text(COL.profit, "RIGHT", row.Cost)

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
	if rec.learned then
		row.Name:SetText(rec.name)
	else
		row.Name:SetText(("|c%s%s|r"):format(UNLEARNED_COLOR, rec.name or "?"))
	end
	row.Source:SetText(SourceText(rec))
	row.Cost:SetText(CostText(rec))
	row.Profit:SetText(ProfitText(rec))
	row.Selected:SetShown(rec.id == selectedID)
end

-- Rendering -------------------------------------------------------------------

local function UpdateHeaders()
	for key, button in pairs(headerButtons) do
		local label = button.label
		if ns.db.sortKey == key then label = label .. (ns.db.sortAsc and " ^" or " v") end
		button:SetText(label)
	end
end

local SHOW_LABEL = { all = "Show: All", known = "Show: Known", unknown = "Show: Unknown" }

function UI.Render()
	if not panel or not panel:IsShown() then return end
	Recipes.EvaluateAll()
	local search = panel.Search and panel.Search:GetText():lower() or ""
	local shown, unknown = {}, 0
	for _, rec in ipairs(Recipes.list) do
		if not rec.learned then unknown = unknown + 1 end
		if Matches(rec, search) then table.insert(shown, rec) end
	end
	Sorted(shown)
	scrollBox:SetDataProvider(CreateDataProvider(shown), ScrollBoxConstants.RetainScrollPosition)

	local ahText = Prices.HasAuctionator() and "|cff40ff40Auctionator|r" or "|cffff5050no Auctionator: vendor prices only|r"
	summary:SetText(("%s: %d recipes, %d unknown, %d shown.  %s"):format(Recipes.professionName or "Profession",
		#Recipes.list, unknown, #shown, ahText))
	panel.ShowButton:SetText(SHOW_LABEL[ns.db.show] or SHOW_LABEL.all)
	UpdateHeaders()
	RenderDetail()
end

function UI.Refresh()
	if not panel or not panel:IsShown() then return end
	Recipes.Scan()
	UI.Render()
end

local refreshSoon = ns.Debounce(0.3, function() UI.Refresh() end)
local renderSoon = ns.Debounce(0.5, function() UI.Render() end)

-- Building the panel ------------------------------------------------------------

local function HeaderButton(parent, key, label, width, anchor, justify)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 18)
	b:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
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
			ns.db.sortAsc = (key == "name" or key == "source" or key == "cost")
		end
		UI.Render()
	end)
	headerButtons[key] = b
	return b
end

local function Build()
	panel = CreateFrame("Frame", "ForeverTradeskillingPanel", ProfessionsFrame, "BasicFrameTemplateWithInset")
	panel:SetWidth(WIDTH)
	panel:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", 2, 0)
	panel:SetPoint("BOTTOMLEFT", ProfessionsFrame, "BOTTOMRIGHT", 2, 0)
	panel:SetFrameStrata(ProfessionsFrame:GetFrameStrata())
	panel:EnableMouse(true)

	panel.Title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.Title:SetPoint("TOP", 0, -5)
	panel.Title:SetText("Forever Tradeskilling")
	if panel.CloseButton then
		panel.CloseButton:SetScript("OnClick", function() UI.SetShown(false) end)
	end

	-- Filter row
	local search = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
	search:SetSize(130, 20)
	search:SetPoint("TOPLEFT", 14, -30)
	search:SetAutoFocus(false)
	search:HookScript("OnTextChanged", function() renderSoon() end)
	panel.Search = search

	local showButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	showButton:SetSize(110, 22)
	showButton:SetPoint("LEFT", search, "RIGHT", 6, 0)
	showButton:SetScript("OnClick", function()
		local nextShow = { all = "unknown", unknown = "known", known = "all" }
		ns.db.show = nextShow[ns.db.show] or "all"
		UI.Render()
	end)
	panel.ShowButton = showButton

	local minLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	minLabel:SetPoint("LEFT", showButton, "RIGHT", 8, 0)
	minLabel:SetText("Min profit")
	local minBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
	minBox:SetSize(52, 20)
	minBox:SetPoint("LEFT", minLabel, "RIGHT", 8, 0)
	minBox:SetAutoFocus(false)
	minBox:SetText(ns.db.minProfit and ns.Money(ns.db.minProfit, true) or "")
	local function ApplyMin(self)
		ns.db.minProfit = ns.ParseMoney(self:GetText())
		self:ClearFocus()
		UI.Render()
	end
	minBox:SetScript("OnEnterPressed", ApplyMin)
	minBox:SetScript("OnEditFocusLost", function(self)
		ns.db.minProfit = ns.ParseMoney(self:GetText())
		UI.Render()
	end)
	minBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	minBox:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Minimum profit per craft")
		GameTooltip:AddLine("e.g. 50s, 1g, 1g20s, 2 (gold), -1g. Empty for none.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	minBox:SetScript("OnLeave", GameTooltip_Hide)
	panel.MinBox = minBox

	local priced = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	priced:SetSize(22, 22)
	priced:SetPoint("LEFT", minBox, "RIGHT", 6, 0)
	priced:SetChecked(ns.db.pricedOnly)
	priced:SetScript("OnClick", function(self)
		ns.db.pricedOnly = self:GetChecked() and true or false
		UI.Render()
	end)
	local pricedLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	pricedLabel:SetPoint("LEFT", priced, "RIGHT", 0, 0)
	pricedLabel:SetText("Priced")
	priced:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Only fully priced recipes")
		GameTooltip:AddLine("Hide recipes where the result or a reagent has no price yet. Scan the AH with Auctionator to fill prices in.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	priced:SetScript("OnLeave", GameTooltip_Hide)

	summary = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	summary:SetPoint("TOPLEFT", 14, -56)
	summary:SetPoint("RIGHT", -14, 0)
	summary:SetJustifyH("LEFT")

	-- Column headers
	local headerAnchor = CreateFrame("Frame", nil, panel)
	headerAnchor:SetSize(COL.icon, 18)
	headerAnchor:SetPoint("TOPLEFT", 14, -70)
	local hName = HeaderButton(panel, "name", "Recipe", COL.name, headerAnchor)
	local hSource = HeaderButton(panel, "source", "Source", COL.source, hName)
	local hCost = HeaderButton(panel, "cost", "Mats", COL.cost, hSource, "RIGHT")
	HeaderButton(panel, "profit", "Profit", COL.profit, hCost, "RIGHT")

	-- Details box at the bottom
	detail = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
	detail:SetPoint("BOTTOMLEFT", 10, 10)
	detail:SetPoint("BOTTOMRIGHT", -10, 10)
	detail:SetHeight(DETAIL_HEIGHT)
	detail.Icon = detail:CreateTexture(nil, "ARTWORK")
	detail.Icon:SetSize(24, 24)
	detail.Icon:SetPoint("TOPLEFT", 8, -8)
	detail.Title = detail:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	detail.Title:SetPoint("LEFT", detail.Icon, "RIGHT", 6, 0)
	detail.Title:SetPoint("RIGHT", -8, 0)
	detail.Title:SetJustifyH("LEFT")
	detail.Body = detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	detail.Body:SetPoint("TOPLEFT", detail.Icon, "BOTTOMLEFT", 0, -6)
	detail.Body:SetPoint("BOTTOMRIGHT", -8, 8)
	detail.Body:SetJustifyH("LEFT")
	detail.Body:SetJustifyV("TOP")
	detail.Body:SetWordWrap(true)

	-- Recipe list
	scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 12, -90)
	scrollBox:SetPoint("BOTTOMRIGHT", detail, "TOPRIGHT", -16, 6)
	local scrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

	panel:SetScript("OnShow", function() UI.Refresh() end)
	panel:Hide()

	-- Small tab on the profession window's edge to bring the panel back after closing it.
	toggleButton = CreateFrame("Button", nil, ProfessionsFrame, "UIPanelButtonTemplate")
	toggleButton:SetSize(44, 22)
	toggleButton:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", 2, -30)
	toggleButton:SetText("FTS")
	toggleButton:SetScript("OnClick", function() UI.SetShown(true) end)
	toggleButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Forever Tradeskilling")
		GameTooltip:AddLine("All recipes, sources and profit.", 1, 1, 1)
		GameTooltip:Show()
	end)
	toggleButton:SetScript("OnLeave", GameTooltip_Hide)
end

function UI.SetShown(shown)
	ns.db.shown = shown and true or false
	if not panel then return end
	panel:SetShown(ns.db.shown)
	if toggleButton then toggleButton:SetShown(not ns.db.shown) end
end

function UI.Toggle()
	if not panel then
		ns.Print("open a profession window first")
		return
	end
	UI.SetShown(not panel:IsShown())
end

local function Setup()
	if panel or not ProfessionsFrame then return end
	Build()
	UI.SetShown(ns.db.shown)
	ProfessionsFrame:HookScript("OnShow", function()
		if ns.db.shown then UI.Refresh() end
	end)
	Prices.OnUpdate(function() renderSoon() end)
end

-- Events ------------------------------------------------------------------------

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
	ns.On(event, function() refreshSoon() end)
end
ns.On("GET_ITEM_INFO_RECEIVED", function() renderSoon() end)
ns.On("MERCHANT_SHOW", function() renderSoon() end)
