-- Forever Tradeskilling :: Fish
-- Every raw fish on Forever: where it's caught, how common it is there, and what it sells for. Sort by price, hide
-- rare fish, or show only what this zone gives. Rarity is a fish's share of all catches recorded in a zone (Wowhead's
-- counts, see FishDB.lua); after enough of your own catches in a zone, your own numbers are used there instead.

local _, ns = ...
local Fish = {}
ns.Fish = Fish

local Prices = ns.Prices

local COMMON, UNCOMMON = 0.15, 0.05      -- share of a zone's catches
local OWN_DATA_MIN = 30                  -- own catches in a zone before they replace Wowhead's numbers
local ROW_HEIGHT = 20
local COL = { icon = 16, name = 140, zone = 110, share = 38, price = 58 }
local RARITY = {
	common = { label = "Common", color = "ff40ff40" },
	uncommon = { label = "Uncommon", color = "ffffd100" },
	rare = { label = "Rare", color = "ffff8040" },
	unknown = { label = "?", color = "ff808080" },
}

local frame, scrollBox
local headerButtons = {}

-- Data ---------------------------------------------------------------------------------

local zoneTotals
local function ZoneTotals()
	if zoneTotals then return zoneTotals end
	zoneTotals = {}
	for _, entry in pairs(ns.FishDB or {}) do
		for _, zc in ipairs(entry.z or {}) do
			zoneTotals[zc[1]] = (zoneTotals[zc[1]] or 0) + zc[2]
		end
	end
	return zoneTotals
end

function Fish.Rarity(share)
	if not share then return "unknown" end
	if share >= COMMON then return "common" end
	if share >= UNCOMMON then return "uncommon" end
	return "rare"
end

local function CurrentZone()
	return GetRealZoneText and GetRealZoneText() or (GetZoneText and GetZoneText()) or nil
end

local function OwnShare(zone, itemID)
	local log = ns.db.catches and ns.db.catches[zone]
	if not log or (log._total or 0) < OWN_DATA_MIN then return nil end
	return (log[itemID] or 0) / log._total, log[itemID] or 0, log._total
end

-- Zones for one fish: { name, count, share }, highest share first.
function Fish.Zones(itemID)
	local entry = ns.FishDB[itemID]
	local totals = ZoneTotals()
	local zones = {}
	if entry.z then
		for _, zc in ipairs(entry.z) do
			local zone, count = zc[1], zc[2]
			local share = OwnShare(zone, itemID)
			if not share and count > 0 and (totals[zone] or 0) > 0 then share = count / totals[zone] end
			table.insert(zones, { name = zone, count = count, share = share })
		end
	else
		for _, mapID in ipairs(entry.m or {}) do
			local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
			if info and info.name then table.insert(zones, { name = info.name, count = nil, share = OwnShare(info.name, itemID) }) end
		end
	end
	table.sort(zones, function(a, b)
		if (a.share or -1) ~= (b.share or -1) then return (a.share or -1) > (b.share or -1) end
		return a.name < b.name
	end)
	return zones
end

function Fish.Records()
	local here = CurrentZone()
	local records = {}
	for itemID, entry in pairs(ns.FishDB or {}) do
		local zones = Fish.Zones(itemID)
		local rec = { id = itemID, zones = zones, pool = entry.pool, note = entry.note }
		rec.best = zones[1]
		for _, z in ipairs(zones) do
			if z.name == here then rec.here = z end
		end
		rec.value = Prices.Sell(itemID)
		rec.ah = Prices.Auction(itemID)
		local name, _, quality, _, _, _, _, stack = ns.ItemInfo(itemID)
		rec.name = name or C_Item.GetItemNameByID(itemID)
		rec.quality = quality
		rec.stack = stack or 20
		rec.icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
		table.insert(records, rec)
	end
	return records, here
end

-- Catch log (off unless you turn it on with /fts catches) ---------------------------------

local function LogCatch()
	if not IsFishingLoot or not IsFishingLoot() then return end
	local zone = CurrentZone()
	if not zone or zone == "" then return end
	ns.db.catches = ns.db.catches or {}
	local log = ns.db.catches[zone] or {}
	ns.db.catches[zone] = log
	log._total = (log._total or 0) + 1
	for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
		local link = GetLootSlotLink and GetLootSlotLink(slot)
		local itemID = link and tonumber(link:match("item:(%d+)"))
		if itemID then log[itemID] = (log[itemID] or 0) + 1 end
	end
end

-- Window --------------------------------------------------------------------------------

local function Tooltip(widget, text)
	widget:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(text, 1, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	widget:SetScript("OnLeave", GameTooltip_Hide)
end

local function Pct(share)
	if not share then return "|cff808080?|r" end
	local rarity = RARITY[Fish.Rarity(share)]
	local pct = share * 100
	return ("|c%s%s%%|r"):format(rarity.color, pct >= 10 and ("%d"):format(pct + 0.5) or ("%.1f"):format(pct))
end

local function RowOnEnter(row)
	local rec = row.rec
	if not rec then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(rec.id)
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Worth (each)", ns.Money(rec.value), 1, 0.82, 0, 1, 1, 1)
	if rec.value then
		GameTooltip:AddDoubleLine(("Worth (stack of %d)"):format(rec.stack), ns.Money(rec.value * rec.stack), 1, 0.82, 0, 1, 1, 1)
	end
	if rec.pool then GameTooltip:AddLine("Also from fishing pools.", 0.6, 0.8, 1) end
	if rec.note == "night" then GameTooltip:AddLine("Night only (inland waters).", 0.6, 0.8, 1) end
	if rec.note == "day" then GameTooltip:AddLine("Day only (inland waters).", 0.6, 0.8, 1) end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Share of catches by zone", 1, 0.82, 0)
	for i, z in ipairs(rec.zones) do
		if i > 12 then
			GameTooltip:AddLine(("... %d more"):format(#rec.zones - 12), 0.5, 0.5, 0.5)
			break
		end
		GameTooltip:AddDoubleLine(z.name, Pct(z.share), 1, 1, 1, 1, 1, 1)
	end
	local _, own, total = OwnShare(CurrentZone() or "", rec.id)
	if total then
		GameTooltip:AddLine(("Your catches here: %d of %d"):format(own, total), 0.6, 0.6, 0.6)
	end
	GameTooltip:Show()
end

local function RowOnClick(row)
	local rec = row.rec
	if not rec then return end
	if IsModifiedClick("CHATLINK") then
		local link = select(2, ns.ItemInfo(rec.id))
		if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
		return
	end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and AuctionHouseFrame and AuctionHouseFrame:IsShown() and rec.name then
		pcall(api.MultiSearchExact or api.MultiSearch, "ForeverTradeskilling", { rec.name })
	end
end

local function InitRow(row, rec)
	if not row.built then
		row:SetHeight(ROW_HEIGHT)
		local hl = row:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.08)
		row.Icon = row:CreateTexture(nil, "ARTWORK")
		row.Icon:SetSize(COL.icon, COL.icon)
		row.Icon:SetPoint("LEFT", 2, 0)
		local function Text(width, justify, anchor)
			local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			fs:SetWidth(width)
			fs:SetJustifyH(justify)
			fs:SetWordWrap(false)
			fs:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
			return fs
		end
		row.Name = Text(COL.name, "LEFT", row.Icon)
		row.Zone = Text(COL.zone, "LEFT", row.Name)
		row.Share = Text(COL.share, "RIGHT", row.Zone)
		row.Price = Text(COL.price, "RIGHT", row.Share)
		row:SetScript("OnEnter", RowOnEnter)
		row:SetScript("OnLeave", GameTooltip_Hide)
		row:SetScript("OnClick", RowOnClick)
		row.built = true
	end
	row.rec = rec
	row.Icon:SetTexture(rec.icon)
	local color = rec.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[rec.quality]
	local name = rec.name or ("item " .. rec.id)
	if color and color.hex then name = color.hex .. name .. "|r" end
	if rec.pool then name = name .. " |cff6fa8dc(pool)|r" end
	row.Name:SetText(name)
	local z = ns.db.fishHere and rec.here or rec.best
	row.Zone:SetText(z and z.name or "|cff808080?|r")
	row.Share:SetText(z and Pct(z.share) or "")
	row.Price:SetText(ns.Money(rec.value))
end

local SORT = {
	price = function(rec) return rec.value end,
	name = function(rec) return rec.name and rec.name:lower() end,
	share = function(rec)
		local z = ns.db.fishHere and rec.here or rec.best
		return z and z.share
	end,
}

function Fish.Render()
	if not frame or not frame:IsVisible() then return end
	local records, here = Fish.Records()
	local search = frame.Search:GetText():lower()
	local shown = {}
	for _, rec in ipairs(records) do
		local z = ns.db.fishHere and rec.here or rec.best
		local ok = true
		if ns.db.fishHere and not rec.here then ok = false end
		if ok and ns.db.fishHideRare and Fish.Rarity(z and z.share) == "rare" then ok = false end
		if ok and search ~= "" and not (rec.name or ""):lower():find(search, 1, true) then ok = false end
		if ok then table.insert(shown, rec) end
	end
	local key = ns.db.fishSort or "price"
	local value, asc = SORT[key] or SORT.price, ns.db.fishSortAsc
	table.sort(shown, function(a, b)
		local va, vb = value(a), value(b)
		if va == nil and vb == nil then return (a.name or "") < (b.name or "") end
		if va == nil then return false end
		if vb == nil then return true end
		if va == vb then return (a.name or "") < (b.name or "") end
		if asc then return va < vb end
		return va > vb
	end)
	scrollBox:SetDataProvider(CreateDataProvider(shown), ScrollBoxConstants.RetainScrollPosition)
	for k, b in pairs(headerButtons) do
		local label = b.label
		if k == "share" then label = ns.db.fishHere and "Here" or "Best %" end
		if key == k then label = label .. (asc and " ^" or " v") end
		b:SetText(label)
	end
	frame.ZoneHeader:SetText(ns.db.fishHere and ("Zone: " .. (here or "?")) or "Best zone")
	frame.Summary:SetText(("%d fish shown. Rarity: share of catches in that zone (%s 15%%+, %s 5-15%%, %s under 5%%).")
		:format(#shown, "|cff40ff40common|r", "|cffffd100uncommon|r", "|cffff8040rare|r"))
end

local renderSoon = ns.Debounce(0.5, function() Fish.Render() end)

local function Header(key, label, width, anchor, justify)
	local b = CreateFrame("Button", nil, frame)
	b:SetSize(width, 16)
	b:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
	b:SetNormalFontObject("GameFontNormalSmall")
	b:SetHighlightFontObject("GameFontHighlightSmall")
	b.label = label
	b:SetText(label)
	local fs = b:GetFontString()
	if fs then fs:SetJustifyH(justify or "LEFT"); fs:SetAllPoints() end
	b:SetScript("OnClick", function()
		if ns.db.fishSort == key then
			ns.db.fishSortAsc = not ns.db.fishSortAsc
		else
			ns.db.fishSort, ns.db.fishSortAsc = key, key == "name"
		end
		Fish.Render()
	end)
	headerButtons[key] = b
	return b
end

local function Build()
	frame = CreateFrame("Frame", "ForeverTradeskillingFish", UIParent, "BasicFrameTemplateWithInset")
	frame:SetSize(400, 480)
	frame:SetPoint("CENTER", 300, 0)
	frame:SetToplevel(true)
	frame:SetFrameStrata("MEDIUM") -- under the loot window, which is HIGH
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	if UISpecialFrames then table.insert(UISpecialFrames, "ForeverTradeskillingFish") end
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	title:SetPoint("TOP", 0, -5)
	title:SetText("Forever Tradeskilling: Fish")

	local search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
	search:SetSize(130, 20)
	search:SetPoint("TOPLEFT", 16, -30)
	search:SetAutoFocus(false)
	search:HookScript("OnTextChanged", function() renderSoon() end)
	frame.Search = search

	local function Check(label, tip, key, anchor)
		local c = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
		c:SetSize(22, 22)
		c:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
		c:SetChecked(ns.db[key])
		c:SetScript("OnClick", function(self)
			ns.db[key] = self:GetChecked() and true or false
			Fish.Render()
		end)
		Tooltip(c, tip)
		local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		text:SetPoint("LEFT", c, "RIGHT", 0, 0)
		text:SetText(label)
		return text
	end
	local hideRare = Check("Hide rare", "Hide fish under 5% of catches (in their best zone, or here with 'This zone').",
		"fishHideRare", search)
	Check("This zone", "Only fish caught in the zone you're in, with their share here.", "fishHere", hideRare)

	local anchor = CreateFrame("Frame", nil, frame)
	anchor:SetSize(COL.icon, 16)
	anchor:SetPoint("TOPLEFT", 12, -56)
	local hName = Header("name", "Fish", COL.name, anchor)
	frame.ZoneHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	frame.ZoneHeader:SetWidth(COL.zone)
	frame.ZoneHeader:SetJustifyH("LEFT")
	frame.ZoneHeader:SetPoint("LEFT", hName, "RIGHT", 4, 0)
	local zoneSpacer = CreateFrame("Frame", nil, frame)
	zoneSpacer:SetSize(COL.zone, 16)
	zoneSpacer:SetPoint("LEFT", hName, "RIGHT", 4, 0)
	local hShare = Header("share", "Best %", COL.share, zoneSpacer, "RIGHT")
	Header("price", "Each", COL.price, hShare, "RIGHT")

	frame.Summary = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.Summary:SetPoint("BOTTOMLEFT", 14, 10)
	frame.Summary:SetPoint("BOTTOMRIGHT", -14, 10)
	frame.Summary:SetJustifyH("LEFT")

	scrollBox = CreateFrame("Frame", nil, frame, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 10, -74)
	scrollBox:SetPoint("BOTTOMRIGHT", -24, 36)
	local scrollBar = CreateFrame("EventFrame", nil, frame, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

	frame:SetScript("OnShow", function() Fish.Render() end)
	frame:Hide()
end

-- auto: opened along with the Fishing profession rather than by the player, so it closes with it too.
function Fish.Show(auto)
	if not frame then Build() end
	if not frame:IsShown() then frame.auto = auto end
	frame:Show()
	frame:Raise()
end

function Fish.HideAuto()
	if frame and frame.auto then frame:Hide() end
end

function Fish.Toggle()
	if frame and frame:IsShown() then frame:Hide() else Fish.Show() end
end

-- FTS listens to loot only while the catch log is on.
local lootFrame = CreateFrame("Frame")
lootFrame:SetScript("OnEvent", function()
	local ok, err = pcall(LogCatch)
	if not ok then ns.Debug("error in LOOT_OPENED", err) end
end)

function Fish.SetLogging(on)
	ns.db.logCatches = on and true or false
	if on then lootFrame:RegisterEvent("LOOT_OPENED") else lootFrame:UnregisterEvent("LOOT_OPENED") end
end

ns.On("ADDON_LOADED", function(_, name)
	if name == ns.ADDON then Fish.SetLogging(ns.db.logCatches) end
end)
local function RenderIfOpen()
	if frame and frame:IsVisible() then renderSoon() end
end
ns.OnData(RenderIfOpen)
for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "AUCTION_HOUSE_CLOSED" }) do
	ns.On(event, RenderIfOpen)
end
