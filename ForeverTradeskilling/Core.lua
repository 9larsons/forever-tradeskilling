-- Forever Tradeskilling :: Core
-- Namespace, saved settings, events, money formatting, slash command.

local addonName, ns = ...
ns.ADDON = addonName

local DEFAULTS = {
	shown = true,          -- FTS list shown in place of Blizzard's recipe list
	show = "all",          -- "all" | "known" | "unknown"
	sortKey = "profit",    -- "profit" | "name" | "cost" | "source" | "margin"
	sortAsc = false,
	minProfit = nil,       -- copper, nil = no minimum
	minMargin = nil,       -- profit / mats cost, 0.1 = 10%, nil = no minimum
	pricedOnly = false,    -- hide recipes missing a price
	onAHOnly = false,      -- only unknown recipes whose recipe item has an AH price
	fishSort = "price",    -- fish window: "price" | "share" | "name"
	fishSortAsc = false,
	fishHideRare = false,
	fishHere = false,      -- fish window: only the current zone
	logCatches = false,    -- count your own fishing catches (/fts catches); the only thing FTS does with loot
	ahCut = 0.05,
}

ns.db = CopyTable and CopyTable(DEFAULTS) or {}

local function ApplyDefaults(db)
	for k, v in pairs(DEFAULTS) do
		if db[k] == nil then db[k] = v end
	end
	return db
end

-- Money ------------------------------------------------------------------

local GOLD, SILVER = 10000, 100

-- Compact money text with coloured g/s/c, e.g. "12g 40s", "-3s 5c". Copper is dropped above 10g.
function ns.Money(copper, plain)
	if copper == nil then return plain and "?" or "|cff808080?|r" end
	local negative = copper < 0
	copper = math.floor(math.abs(copper) + 0.5)
	local g = math.floor(copper / GOLD)
	local s = math.floor((copper % GOLD) / SILVER)
	local c = copper % SILVER
	local parts = {}
	local gc, sc, cc = "|cffffd700", "|cffc7c7cf", "|cffeda55f"
	if plain then gc, sc, cc = "", "", "" end
	local close = plain and "" or "|r"
	if g > 0 then table.insert(parts, gc .. g .. "g" .. close) end
	if s > 0 and g < 1000 then table.insert(parts, sc .. s .. "s" .. close) end
	if (c > 0 and g < 10) or #parts == 0 then table.insert(parts, cc .. c .. "c" .. close) end
	return (negative and "-" or "") .. table.concat(parts, " ")
end

-- Parses "1g 20s", "1.5g", "50s", "75" (gold), "-2g" into copper. nil for empty/invalid.
-- "5s", "10%" or both ("5s 10%") -> copper, fraction; nil for what isn't there.
function ns.ParseMinimum(text)
	local percent = (text or ""):match("(%-?[%d%.]+)%s*%%")
	local rest = (text or ""):gsub("%-?[%d%.]+%s*%%", "")
	percent = tonumber(percent)
	return ns.ParseMoney(rest), percent and percent / 100
end

function ns.MinimumText(copper, fraction)
	local parts = {}
	if copper then table.insert(parts, ns.Money(copper, true)) end
	if fraction then table.insert(parts, ("%g%%"):format(fraction * 100)) end
	return table.concat(parts, " ")
end

function ns.ParseMoney(text)
	if type(text) ~= "string" then return nil end
	text = text:lower():gsub("%s+", "")
	if text == "" then return nil end
	local negative = false
	if text:sub(1, 1) == "-" then negative, text = true, text:sub(2) end
	local total, matched = 0, false
	for num, unit in text:gmatch("([%d%.]+)([gsc]?)") do
		local n = tonumber(num)
		if not n then return nil end
		matched = true
		if unit == "s" then total = total + n * SILVER
		elseif unit == "c" then total = total + n
		else total = total + n * GOLD end
	end
	if not matched then return nil end
	total = math.floor(total + 0.5)
	return negative and -total or total
end

-- Events -----------------------------------------------------------------

local frame = CreateFrame("Frame")
ns.eventFrame = frame
local handlers = {}

function ns.On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		frame:RegisterEvent(event)
	end
	table.insert(handlers[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event] or {}) do
		local ok, err = pcall(fn, event, ...)
		if not ok then ns.Debug("error in", event, err) end
	end
end)

-- Runs fn once, `delay` seconds after the last call (collapses event storms).
function ns.Debounce(delay, fn)
	local pending = false
	local again = false
	local function run()
		if again then
			again = false
			C_Timer.After(delay, run)
			return
		end
		pending = false
		fn()
	end
	return function()
		if pending then again = true return end
		pending = true
		C_Timer.After(delay, run)
	end
end

function ns.Print(...)
	print("|cff33ff99FTS|r:", ...)
end

function ns.Debug(...)
	if ns.db.debug then ns.Print(...) end
end

ns.On("ADDON_LOADED", function(_, name)
	if name ~= addonName then return end
	ForeverTradeskillingDB = ApplyDefaults(ForeverTradeskillingDB or {})
	ns.db = ForeverTradeskillingDB
end)

-- Item and quest data ------------------------------------------------------
-- The client loads these from the server on demand. Each one is asked for once per session and only our own answers
-- trigger a redraw: asking again on every redraw never ends for items the server doesn't have.

local askedItems, askedQuests, dataListeners = {}, {}, {}

local function Answered(asked, id, success)
	if asked[id] ~= "waiting" then return end
	asked[id] = "answered"
	if not success then return end
	for _, fn in ipairs(dataListeners) do fn() end
end

-- Calls fn when data we asked for has arrived.
function ns.OnData(fn)
	table.insert(dataListeners, fn)
end

function ns.RequestItem(itemID)
	if askedItems[itemID] or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
	askedItems[itemID] = "waiting"
	C_Item.RequestLoadItemDataByID(itemID)
end

function ns.RequestQuest(questID)
	if askedQuests[questID] or not (C_QuestLog and C_QuestLog.RequestLoadQuestByID) then return end
	askedQuests[questID] = "waiting"
	C_QuestLog.RequestLoadQuestByID(questID)
end

-- GetItemInfo that never asks the server by itself (the plain one does, every time, for an item not loaded yet).
function ns.ItemInfo(itemID)
	if C_Item.IsItemDataCachedByID(itemID) then return C_Item.GetItemInfo(itemID) end
	ns.RequestItem(itemID)
	return nil
end

function ns.ItemName(itemID)
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	if name then return name end
	ns.RequestItem(itemID)
	return "item " .. itemID
end

ns.On("ITEM_DATA_LOAD_RESULT", function(_, itemID, success) Answered(askedItems, itemID, success) end)
ns.On("QUEST_DATA_LOAD_RESULT", function(_, questID, success) Answered(askedQuests, questID, success) end)

-- Slash ------------------------------------------------------------------

SLASH_FOREVERTRADESKILLING1 = "/fts"
SlashCmdList.FOREVERTRADESKILLING = function(msg)
	msg = (msg or ""):lower():match("^%s*(.-)%s*$")
	if msg == "debug" then
		ns.db.debug = not ns.db.debug
		ns.Print("debug", ns.db.debug and "on" or "off")
	elseif msg == "fish" then
		ns.Fish.Toggle()
	elseif msg == "crates" then
		ns.Favor.Print()
	elseif msg == "catches" then
		ns.Fish.SetLogging(not ns.db.logCatches)
		ns.Print("counting your fishing catches:", ns.db.logCatches and "on" or "off")
	elseif msg == "dump" then
		ns.Recipes.Dump()
	elseif msg == "reset" then
		ForeverTradeskillingDB = ApplyDefaults({})
		ns.db = ForeverTradeskillingDB
		ns.Fish.SetLogging(ns.db.logCatches)
		ns.Print("settings reset")
		if ns.UI then ns.UI.Refresh() end
	elseif msg == "" then
		if ns.UI then ns.UI.Toggle() end
	else
		ns.Print("/fts: toggle the panel (open a profession first). /fts fish: fish list. /fts crates: Waylaid Crates by cost per Favor. /fts catches: count your own catches. /fts dump: what the client returns. /fts reset: default settings. /fts debug.")
	end
end
