-- Forever Tradeskilling :: Sources
-- Turns SourceDB entries (from AllTheThings' data) into words: NPC, zone and quest names come from the client.

local _, ns = ...
local Sources = {}
ns.Sources = Sources

-- SourceDB source kind -> Recipes.KINDS key
Sources.KIND = { t = "trainer", v = "vendor", q = "quest", i = "dungeon", d = "drop", o = "drop", w = "worlddrop", x = "other" }

local FACTION_NAME = { [1] = "Horde", [2] = "Alliance" }

function Sources.PlayerFaction()
	local group = UnitFactionGroup and UnitFactionGroup("player")
	if group == "Horde" then return 1 end
	if group == "Alliance" then return 2 end
	return nil
end

function Sources.Entry(recipeID)
	return ns.SourceDB and ns.SourceDB[recipeID]
end

-- Sources usable by this character's faction first; the other faction's only when nothing else is left.
function Sources.ForPlayer(entry)
	if not entry or not entry.w then return {} end
	local mine, other = {}, {}
	local fa = Sources.PlayerFaction()
	for _, src in ipairs(entry.w) do
		if not src.fa or not fa or src.fa == fa then table.insert(mine, src) else table.insert(other, src) end
	end
	if #mine > 0 then return mine end
	return other
end

-- The main kind for a recipe: its first source for this faction.
function Sources.MainKind(entry)
	local list = Sources.ForPlayer(entry)
	return list[1] and Sources.KIND[list[1].k] or nil
end

-- Names ---------------------------------------------------------------------------

local npcNames = {}

function Sources.NPCName(npcID)
	local saved = ns.db.npcNames and ns.db.npcNames[npcID]
	if saved then return saved end
	if npcNames[npcID] then return npcNames[npcID] end
	local name
	if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
		local ok, data = pcall(C_TooltipInfo.GetHyperlink, ("unit:Creature-0-0-0-0-%d-0000000000"):format(npcID))
		local line = ok and data and data.lines and data.lines[1]
		name = line and line.leftText
	end
	if name and name ~= "" then
		npcNames[npcID] = name
		ns.db.npcNames = ns.db.npcNames or {}
		ns.db.npcNames[npcID] = name
		return name
	end
	return nil -- not cached by the client yet; asking again later usually works
end

function Sources.MapName(mapID)
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	return info and info.name or nil
end

function Sources.QuestName(questID)
	local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
	if not title and C_QuestLog and C_QuestLog.RequestLoadQuestByID then C_QuestLog.RequestLoadQuestByID(questID) end
	return title
end

local function Join(list, max)
	local out = {}
	for i = 1, math.min(#list, max) do table.insert(out, list[i]) end
	local text = table.concat(out, ", ")
	if #list > max then text = text .. (" +%d more"):format(#list - max) end
	return text
end

local function Names(ids, lookup, fallback, max)
	local names = {}
	for _, id in ipairs(ids or {}) do
		table.insert(names, lookup(id) or (fallback .. id))
	end
	return Join(names, max or 3)
end

-- Short "where" for one source, e.g. "Kor'geld (Orgrimmar)".
function Sources.Describe(src)
	local parts = {}
	if src.k == "q" and src.q then
		table.insert(parts, "\"" .. (Sources.QuestName(src.q) or ("quest " .. src.q)) .. "\"")
	end
	if src.n then
		table.insert(parts, Names(src.n, Sources.NPCName, "NPC #", 3))
	end
	if src.o then table.insert(parts, "object #" .. src.o) end
	local where = src.m and Names(src.m, Sources.MapName, "map #", 3) or nil
	local text = table.concat(parts, " ")
	if where and where ~= "" then
		text = text ~= "" and (text .. " (" .. where .. ")") or where
	end
	if src.c then text = text .. "  " .. ns.Money(src.c) end
	if src.l then text = text .. " |cff808080limited supply|r" end
	if src.fa then text = text .. (" |cff808080%s only|r"):format(FACTION_NAME[src.fa]) end
	return text
end

-- Full lines for the details sheet: "Vendor: Kor'geld (Orgrimmar)".
function Sources.Lines(entry, max)
	local lines = {}
	local list = Sources.ForPlayer(entry)
	for i, src in ipairs(list) do
		if i > (max or 6) then
			table.insert(lines, ("|cff808080... %d more|r"):format(#list - (max or 6)))
			break
		end
		local kind = ns.Recipes.KINDS[Sources.KIND[src.k] or "other"]
		local desc = Sources.Describe(src)
		table.insert(lines, ("|c%s%s|r%s"):format(kind.color, kind.label, desc ~= "" and (": " .. desc) or ""))
	end
	return lines
end
