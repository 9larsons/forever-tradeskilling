-- Idle test: what the add-on does while the profession window is closed, and while you fish and loot.
-- Uses a fake clock and a fake item server: asking for an uncached item answers a moment later with
-- GET_ITEM_INFO_RECEIVED (and ITEM_DATA_LOAD_RESULT), with success = false for items the server doesn't know.
-- Run from the repo root: luajit tests/idle.lua

local ADDON_DIR = "ForeverTradeskilling/"
local failures = 0
local function check(cond, msg)
	print((cond and "ok:   " or "FAIL: ") .. msg)
	if not cond then failures = failures + 1 end
end

-- Clock ------------------------------------------------------------------------
local now, timers = 0, {}
_G.C_Timer = { After = function(delay, fn) table.insert(timers, { at = now + delay, fn = fn }) end }
local function Advance(seconds)
	local stop = now + seconds
	while true do
		local best
		for i, t in ipairs(timers) do if t.at <= stop and (not best or t.at < timers[best].at) then best = i end end
		if not best then break end
		local t = table.remove(timers, best)
		now = math.max(now, t.at)
		t.fn()
	end
	now = stop
end

-- Frames: Show/Hide reach children like the real client (IsShown is own state, IsVisible includes parents) --------
local events = {} -- frames by event
local renders = 0
local function NewFrame(kind, parent)
	local f = { _shown = true, _scripts = {}, _text = "", _kids = {}, _parent = parent }
	setmetatable(f, { __index = function(_, k)
		if type(k) == "string" and k:match("^%u") then return function() return nil end end
	end })
	if parent then table.insert(parent._kids, f) end
	function f:IsShown() return self._shown end
	function f:IsVisible() return self._shown and (not self._parent or self._parent:IsVisible()) end
	local function Tell(frame, name)
		if frame._scripts[name] then frame._scripts[name](frame) end
		for _, kid in ipairs(frame._kids) do if kid._shown then Tell(kid, name) end end
	end
	function f:SetShown(s)
		s = s and true or false
		if s == self._shown then return end
		self._shown = s
		if not self._parent or self._parent:IsVisible() then Tell(self, s and "OnShow" or "OnHide") end
	end
	function f:Show() self:SetShown(true) end
	function f:Hide() self:SetShown(false) end
	function f:SetScript(name, fn) self._scripts[name] = fn end
	function f:HookScript(name, fn)
		local old = self._scripts[name]
		self._scripts[name] = function(...) if old then old(...) end fn(...) end
	end
	function f:RegisterEvent(e) events[e] = events[e] or {}; events[e][self] = true end
	function f:UnregisterEvent(e) if events[e] then events[e][self] = nil end end
	function f:SetText(t) self._text = t end
	function f:GetText() return self._text end
	function f:CreateTexture() return NewFrame("Texture") end
	function f:CreateFontString() return NewFrame("FontString") end
	function f:GetFrameLevel() return 1 end
	function f:SetDataProvider(dp)
		renders = renders + 1
		for _, data in ipairs(dp._items) do self._view._init(NewFrame("Button"), data) end
	end
	return f
end
_G.UIParent = NewFrame("Frame")
_G.CreateFrame = function(kind, name, parent)
	local f = NewFrame(kind, parent)
	if name then _G[name] = f end
	return f
end
_G.CreateDataProvider = function(items) return { _items = items } end
_G.ScrollBoxConstants = {}
_G.CreateScrollBoxListLinearView = function()
	local v = NewFrame("View")
	function v:SetElementInitializer(_, fn) self._init = fn end
	return v
end
_G.ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, _, view) box._view = view end }
_G.GameTooltip, _G.SlashCmdList, _G.UISpecialFrames = NewFrame("GameTooltip"), {}, {}
_G.Enum = { CraftingReagentType = { Basic = 1 } }
_G.GetRealZoneText = function() return "Azshara" end

-- Item server ------------------------------------------------------------------
local ns = {}
local function Fire(event, ...)
	for frame in pairs(events[event] or {}) do frame._scripts.OnEvent(frame, event, ...) end
end
local requests, cached = 0, {}
local MISSING = { [900001] = true, [900002] = true } -- the server never has these
local function Request(id)
	requests = requests + 1
	C_Timer.After(0.1, function()
		if not MISSING[id] then cached[id] = true end
		Fire("GET_ITEM_INFO_RECEIVED", id, cached[id] or false)
		Fire("ITEM_DATA_LOAD_RESULT", id, cached[id] or false)
	end)
end
_G.C_Item = {
	IsItemDataCachedByID = function(id) return cached[id] or false end,
	GetItemNameByID = function(id) return cached[id] and "Item" .. id end,
	RequestLoadItemDataByID = Request,
	GetItemInfo = function(id)
		if not cached[id] then Request(id) return nil end
		return "Item" .. id, nil, 1, 1, 1, "Trade", "Trade", 20, "", 0, 100
	end,
}

-- Profession window --------------------------------------------------------------
local profession = 171
local RECIPES = { { id = 1, output = 100 }, { id = 2, output = 900001 }, { id = 3, output = 900002 } }
_G.C_TradeSkillUI = {
	IsTradeSkillReady = function() return true end,
	GetAllRecipeIDs = function() return { 1, 2, 3 } end,
	GetRecipeInfo = function(id) return { recipeID = id, name = "Recipe" .. id, learned = true } end,
	GetRecipeSchematic = function(id)
		return { name = "Recipe" .. id, outputItemID = RECIPES[id].output, reagentSlotSchematics = {} }
	end,
	GetBaseProfessionInfo = function() return { professionID = profession } end,
}
_G.ProfessionsFrame = NewFrame("Frame", UIParent)
ProfessionsFrame._shown = false
local page = NewFrame("Frame", ProfessionsFrame)
page.RecipeList, page.SchematicForm = NewFrame("Frame", page), NewFrame("Frame", page)
ProfessionsFrame.CraftingPage = page

for line in io.lines(ADDON_DIR .. "ForeverTradeskilling.toc") do
	if line:match("%.lua$") then assert(loadfile(ADDON_DIR .. line))("ForeverTradeskilling", ns) end
end
Fire("ADDON_LOADED", "ForeverTradeskilling")
Fire("ADDON_LOADED", "Blizzard_Professions")

-- 1. Open Alchemy, let it settle, close it, stand around for a minute --------------------
ProfessionsFrame:Show()
Fire("TRADE_SKILL_SHOW")
Advance(10)
check(renders > 0, "list renders while the window is open")
check(cached[100], "item data for a recipe gets loaded")
check(not next(events.LOOT_OPENED or {}) and not next(events.GET_ITEM_INFO_RECEIVED or {}),
	"not listening to loot or to everyone's item data")
local r0, q0 = renders, requests
Advance(60)
check(requests - q0 == 0, ("window open, nothing happening: %d item requests in 60s"):format(requests - q0))
ProfessionsFrame:Hide()
Advance(5)
r0, q0 = renders, requests
Advance(60)
check(renders - r0 == 0, ("window closed: %d list rebuilds in 60s"):format(renders - r0))
check(requests - q0 == 0, ("window closed: %d item requests in 60s"):format(requests - q0))

-- 2. Loot 20 corpses with items new to the client ------------------------------------------
r0, q0 = renders, requests
for i = 1, 20 do
	Fire("LOOT_OPENED", false, false)
	cached[5000 + i] = true
	Fire("GET_ITEM_INFO_RECEIVED", 5000 + i, true)
	Advance(3)
end
check(renders - r0 == 0, ("looting 20 corpses: %d list rebuilds"):format(renders - r0))
check(requests - q0 == 0, ("looting 20 corpses: %d item requests"):format(requests - q0))

-- 3. Fishing: the fish window opens with the profession, and stays closed once you close it ---------
profession = 356
ProfessionsFrame:Show()
Fire("TRADE_SKILL_SHOW")
Advance(5)
local fish = _G.ForeverTradeskillingFish
check(fish and fish:IsVisible(), "fish window opens with Fishing")
if fish then
	fish:Hide()
	Fire("SKILL_LINES_CHANGED") -- a skill-up from a catch
	Advance(5)
	check(not fish:IsVisible(), "closed fish window stays closed after a skill-up")
	fish:Hide()
	ProfessionsFrame:Hide()
	Fire("SKILL_LINES_CHANGED")
	Advance(5)
	check(not fish:IsVisible(), "skill-up with the profession window closed doesn't open the fish window")
	fish:Hide()
	ProfessionsFrame:Show()
	Fire("TRADE_SKILL_SHOW")
	Advance(5)
	check(fish:IsVisible(), "fish window opens again next time you open Fishing")
	ProfessionsFrame:Hide()
	Advance(5)
	check(not fish:IsVisible(), "a fish window that opened by itself closes with the profession window")
	ns.Fish.Toggle()
	Advance(5)
	r0, q0 = renders, requests
	Advance(60)
	check(fish:IsVisible(), "/fts fish works without a profession window")
	check(requests - q0 == 0, ("fish window idle: %d item requests in 60s"):format(requests - q0))
end

if failures > 0 then
	print(failures .. " failure(s)")
	os.exit(1)
end
print("idle test passed")
