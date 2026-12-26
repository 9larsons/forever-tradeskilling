-- Forever Tradeskilling :: Recipes
-- Reads every recipe of the open profession from the client, learned or not, and works out what each one costs
-- and earns. On Forever the client already knows unlearned recipes (C_TradeSkillUI.GetAllRecipeIDs returns them,
-- GetRecipeSchematic describes them); Blizzard's Forever UI just never shows them.

local _, ns = ...
local Recipes = {}
ns.Recipes = Recipes

local BASIC = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1

-- Source kinds, keyed by the label the game puts at the start of a recipe's source text.
Recipes.KINDS = {
	known     = { label = "Known",      color = "ff40c040", order = 0 },
	trainer   = { label = "Trainer",    color = "ff1eff00", order = 1 },
	vendor    = { label = "Vendor",     color = "ff3fc7eb", order = 2 },
	favor     = { label = "Favor",      color = "ff00d1a0", order = 3 },
	quest     = { label = "Quest",      color = "ffffd100", order = 4 },
	dungeon   = { label = "Dungeon",    color = "ffe6cc80", order = 5 },
	drop      = { label = "Drop",       color = "ffa335ee", order = 6 },
	worlddrop = { label = "World Drop", color = "ffff8000", order = 7 },
	other     = { label = "Other",      color = "ffb0b0b0", order = 8 },
	unknown   = { label = "?",          color = "ff808080", order = 9 },
}

-- Words in the game's source text (any locale the client uses for these globals, English as a fallback).
local LABEL_KIND = {
	["trainer"] = "trainer", ["vendor"] = "vendor", ["quest"] = "quest", ["drop"] = "drop",
	["world drop"] = "worlddrop", ["discovery"] = "other", ["profession"] = "trainer",
	["achievement"] = "other", ["world event"] = "other", ["treasure"] = "drop", ["pickpocketing"] = "drop",
	["fishing"] = "drop", ["reputation"] = "vendor", ["promotion"] = "other", ["store"] = "other",
	["trading post"] = "other",
}
local function AddGlobalLabel(globalName, kind)
	local text = _G[globalName]
	if type(text) == "string" and text ~= "" then LABEL_KIND[text:lower()] = kind end
end
-- The client's own source names, as used by Blizzard's recipe source filter (BATTLE_PET_SOURCE_n).
AddGlobalLabel("BATTLE_PET_SOURCE_1", "drop")
AddGlobalLabel("BATTLE_PET_SOURCE_2", "quest")
AddGlobalLabel("BATTLE_PET_SOURCE_3", "vendor")
AddGlobalLabel("BATTLE_PET_SOURCE_4", "trainer")
AddGlobalLabel("BATTLE_PET_SOURCE_11", "other")

-- recipeInfo.sourceType uses the same numbering.
local SOURCE_TYPE_KIND = { [1] = "drop", [2] = "quest", [3] = "vendor", [4] = "trainer" }

local function StripCodes(text)
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1")
	return text
end

-- Splits the game's source text into { {label, value}, ... } lines.
function Recipes.ParseSource(text)
	if type(text) ~= "string" or text == "" then return {} end
	local plain = StripCodes(text):gsub("|n", "\n")
	local lines = {}
	for line in plain:gmatch("[^\n]+") do
		line = line:match("^%s*(.-)%s*$")
		if line ~= "" then
			local label, value = line:match("^([^:]+):%s*(.*)$")
			if label then
				table.insert(lines, { label = label, value = value })
			else
				table.insert(lines, { label = line, value = "" })
			end
		end
	end
	return lines
end

-- Kind key and a short "where" for a recipe's source text (and sourceType as a fallback).
function Recipes.ClassifySource(text, sourceType)
	local lines = Recipes.ParseSource(text)
	local kind, where
	for _, line in ipairs(lines) do
		local k = LABEL_KIND[line.label:lower()]
		if k and not kind then
			kind = k
			if line.value ~= "" then where = line.value end
		end
		local l = line.label:lower()
		if (l == "zone" or l == (_G.ZONE and _G.ZONE:lower() or "zone")) and line.value ~= "" then
			where = where and (where .. ", " .. line.value) or line.value
		end
	end
	if not kind and sourceType then kind = SOURCE_TYPE_KIND[sourceType] end
	if not kind and #lines > 0 then kind = "other" end
	return kind or "unknown", where
end

-- Reading ---------------------------------------------------------------------

local cache = {}        -- recipeID -> static recipe record (schematic data does not change in a session)
Recipes.list = {}       -- current profession's records, unsorted
Recipes.professionName = nil

local function ProfessionIDs()
	local ids = {}
	local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
	local child = C_TradeSkillUI.GetChildProfessionInfo and C_TradeSkillUI.GetChildProfessionInfo()
	for _, info in ipairs({ base or {}, child or {} }) do
		if info.professionID and info.professionID > 0 then ids[info.professionID] = true end
		if info.parentProfessionID and info.parentProfessionID > 0 then ids[info.parentProfessionID] = true end
	end
	local name = (child and child.parentProfessionName) or (base and base.professionName) or (child and child.professionName)
	return ids, name
end

local function BelongsTo(recipeID, ids)
	local fn = C_TradeSkillUI.GetTradeSkillLineForRecipe
	if not fn or not next(ids) then return true end
	local ok, lineID, _, parentID = pcall(fn, recipeID)
	if not ok or not lineID then return true end
	return ids[lineID] or (parentID and ids[parentID]) or false
end

local function ReadSchematic(recipeID)
	local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
	if not ok or type(schematic) ~= "table" then return nil end
	local reagents = {}
	for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
		if slot.reagentType == BASIC and (slot.quantityRequired or 0) > 0 then
			local options = {}
			for _, reagent in ipairs(slot.reagents or {}) do
				if reagent.itemID then table.insert(options, reagent.itemID) end
			end
			if #options > 0 then
				table.insert(reagents, { options = options, qty = slot.quantityRequired })
			end
		end
	end
	local output = schematic.outputItemID
	if not output or output <= 0 then
		local link = C_TradeSkillUI.GetRecipeItemLink and C_TradeSkillUI.GetRecipeItemLink(recipeID)
		output = link and tonumber(link:match("item:(%d+)")) or nil
	end
	return {
		name = schematic.name,
		icon = schematic.icon,
		output = output,
		qmin = schematic.quantityMin or 1,
		qmax = schematic.quantityMax or schematic.quantityMin or 1,
		reagents = reagents,
	}
end

local function Read(recipeID, info)
	local rec = cache[recipeID]
	if not rec then
		local schematic = ReadSchematic(recipeID)
		if not schematic then return nil end
		rec = schematic
		rec.id = recipeID
		cache[recipeID] = rec
	end
	-- These change (learning a recipe, data arriving), so refresh them every read.
	rec.name = info.name or rec.name
	rec.icon = info.icon or rec.icon
	rec.learned = info.learned and true or false
	rec.categoryID = info.categoryID
	rec.difficulty = info.relativeDifficulty
	rec.isEnchant = info.isEnchantingRecipe
	if not rec.learned and not rec.sourceText then
		local text = C_TradeSkillUI.GetRecipeSourceText and C_TradeSkillUI.GetRecipeSourceText(recipeID)
		if type(text) == "string" and text ~= "" then rec.sourceText = text end
	end
	rec.entry = ns.Sources.Entry(recipeID)
	rec.skill = rec.entry and rec.entry.s
	rec.canLearn = not rec.learned and ns.Sources.CanLearn(rec.entry, Recipes.skillLevel)
	if rec.learned then
		rec.kind, rec.where = "known", nil
	else
		local kind = ns.Sources.MainKind(rec.entry)
		if kind then
			rec.kind, rec.where = kind, nil
		else
			rec.kind, rec.where = Recipes.ClassifySource(rec.sourceText, info.sourceType)
		end
	end
	return rec
end

local function Viewable()
	if not C_TradeSkillUI.IsTradeSkillReady or not C_TradeSkillUI.IsTradeSkillReady() then return false end
	return true
end

-- Skill in the open profession. The base profession's number, or its child's when the base one is empty.
local function SkillLevel()
	local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
	local child = C_TradeSkillUI.GetChildProfessionInfo and C_TradeSkillUI.GetChildProfessionInfo()
	return math.max(base and base.skillLevel or 0, child and child.skillLevel or 0)
end

-- Rebuilds Recipes.list for the open profession window. Returns true when the list changed.
function Recipes.Scan()
	if not Viewable() then return false end
	local ids = C_TradeSkillUI.GetAllRecipeIDs()
	if type(ids) ~= "table" or #ids == 0 then return false end
	local professionIDs, name = ProfessionIDs()
	local list, all = {}, {}
	Recipes.skillLevel = SkillLevel()
	for _, recipeID in ipairs(ids) do
		local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
		if info and not info.isDummyRecipe and not info.isGatheringRecipe and not info.isSalvageRecipe and not info.isRecraft then
			local rec = Read(recipeID, info)
			if rec then
				table.insert(all, rec)
				if BelongsTo(recipeID, professionIDs) then table.insert(list, rec) end
			end
		end
	end
	-- If filtering by skill line removed everything, the IDs didn't line up: show them all rather than nothing.
	if #list == 0 then list = all end
	Recipes.list = list
	Recipes.professionName = name
	return true
end

-- Pricing ---------------------------------------------------------------------

-- Fills in cost/sell/profit for a record from current prices. Cheapest priced option per reagent slot.
function Recipes.Evaluate(rec)
	local cost, missing = 0, 0
	rec.reagentPrices = rec.reagentPrices or {}
	for i, reagent in ipairs(rec.reagents) do
		local bestID, bestPrice, bestSrc = reagent.options[1], nil, nil
		for _, itemID in ipairs(reagent.options) do
			local price, src = ns.Prices.Buy(itemID)
			if price and (not bestPrice or price < bestPrice) then
				bestID, bestPrice, bestSrc = itemID, price, src
			end
		end
		rec.reagentPrices[i] = { itemID = bestID, unit = bestPrice, src = bestSrc, qty = reagent.qty }
		if bestPrice then cost = cost + bestPrice * reagent.qty else missing = missing + 1 end
	end
	rec.cost = cost
	rec.missing = missing

	rec.sell, rec.sellSrc, rec.profit, rec.margin = nil, nil, nil, nil
	if rec.output then
		local unit, src = ns.Prices.Sell(rec.output)
		if unit then
			local qty = (rec.qmin + rec.qmax) / 2
			rec.sell = unit * qty
			rec.sellSrc = src
			rec.profit = rec.sell - cost
			if cost > 0 then rec.margin = rec.profit / cost end
		end
	end
	-- The recipe item that teaches it, and its AH price (cheapest when several items teach it).
	rec.recipeItem, rec.recipeAH = nil, nil
	if not rec.learned and rec.entry and rec.entry.i then
		for _, itemID in ipairs(rec.entry.i) do
			local price = ns.Prices.Auction(itemID)
			if not rec.recipeItem or (price and (not rec.recipeAH or price < rec.recipeAH)) then
				rec.recipeItem, rec.recipeAH = itemID, price
			end
		end
	end

	-- A profit built on missing reagent prices is a guess: flag it.
	rec.priced = rec.profit ~= nil and missing == 0
	return rec
end

function Recipes.EvaluateAll()
	for _, rec in ipairs(Recipes.list) do Recipes.Evaluate(rec) end
end

-- Debug ------------------------------------------------------------------------

function Recipes.Dump()
	if not Viewable() then
		ns.Print("open a profession window first")
		return
	end
	local ids = C_TradeSkillUI.GetAllRecipeIDs() or {}
	local learned, unlearned, withSchematic, withSource = 0, 0, 0, 0
	local samples = {}
	for _, recipeID in ipairs(ids) do
		local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
		if info then
			if info.learned then learned = learned + 1 else unlearned = unlearned + 1 end
			if ReadSchematic(recipeID) then withSchematic = withSchematic + 1 end
			if not info.learned then
				local text = C_TradeSkillUI.GetRecipeSourceText and C_TradeSkillUI.GetRecipeSourceText(recipeID)
				if text and text ~= "" then
					withSource = withSource + 1
					if #samples < 3 then table.insert(samples, info.name .. " => " .. text:gsub("|", "||")) end
				end
			end
		end
	end
	local professionIDs, name = ProfessionIDs()
	local idList = {}
	for id in pairs(professionIDs) do table.insert(idList, id) end
	ns.Print(("profession %s (%s): %d recipe IDs, %d learned, %d unlearned, %d with schematic, %d unlearned with source text, %d shown")
		:format(tostring(name), table.concat(idList, ","), #ids, learned, unlearned, withSchematic, withSource, #Recipes.list))
	for _, s in ipairs(samples) do ns.Print(s) end
	ns.Print("Auctionator API:", ns.Prices.HasAuctionator() and "found" or "MISSING")
end
