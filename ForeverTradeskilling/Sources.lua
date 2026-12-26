-- Forever Tradeskilling :: Sources
-- Turns SourceDB entries (from AllTheThings' data) into words: NPC, zone and quest names come from the client.

local _, ns = ...
local Sources = {}
ns.Sources = Sources

-- SourceDB source kind -> Recipes.KINDS key
Sources.KIND = { t = "trainer", v = "vendor", q = "quest", i = "dungeon", d = "drop", o = "drop", w = "worlddrop", x = "other" }

function Sources.KindOf(src)
	return src.f and "favor" or Sources.KIND[src.k] or "other"
end

local FACTION_NAME = { [1] = "Horde", [2] = "Alliance" }

function Sources.PlayerFaction()
	local group = UnitFactionGroup and UnitFactionGroup("player")
	if group == "Horde" then return 1 end
	if group == "Alliance" then return 2 end
	return nil
end

-- Reputation needed -> standing (5 Friendly ... 8 Exalted), as the client numbers them.
local STANDING = { [3000] = 5, [9000] = 6, [21000] = 7, [42000] = 8 }
local STANDING_NAME = { [5] = "Friendly", [6] = "Honored", [7] = "Revered", [8] = "Exalted" }

-- The reputation a source needs: { name, standing, met, current, need }. met is nil when the client doesn't know the
-- faction yet (this character hasn't met it).
function Sources.Reputation(src)
	if not src.r then return nil end
	local factionID, need = src.r[1], src.r[2]
	local data = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(factionID)
	local standing = STANDING[need]
	local rep = {
		name = data and data.name or ns.FactionNames[factionID] or ("faction " .. factionID),
		standing = standing and (_G["FACTION_STANDING_LABEL" .. standing] or STANDING_NAME[standing]) or (need .. " reputation"),
		need = need,
	}
	if data and data.currentStanding then
		rep.current = data.currentStanding
		rep.met = data.currentStanding >= need
	end
	return rep
end

-- Can this character learn the recipe right now, going by skill, faction and reputation? Money, Favor and luck with
-- drops are up to the player. A reputation the client can't tell us about counts as not met.
function Sources.CanLearn(entry, skill)
	if not entry or not entry.w then return false end
	if entry.s and (not skill or entry.s > skill) then return false end
	local fa = Sources.PlayerFaction()
	for _, src in ipairs(entry.w) do
		if (src.k == "t" or src.k == "v" or src.k == "q") and (not src.fa or not fa or src.fa == fa) then
			local rep = Sources.Reputation(src)
			if not rep or rep.met then return true end
		end
	end
	return false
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
	return list[1] and Sources.KindOf(list[1]) or nil
end

-- What this character's sources cost in Merchant's Favor, or nil when it can be had without.
function Sources.FavorCost(entry)
	local src = Sources.ForPlayer(entry)[1]
	return src and src.f or nil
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
	if not title then ns.RequestQuest(questID) end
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
		if src.xy then where = ("%s %.1f, %.1f"):format(where, src.xy[1], src.xy[2]) end
		text = text ~= "" and (text .. " (" .. where .. ")") or where
	end
	if src.c then text = text .. "  " .. ns.Money(src.c) end
	if src.f then
		local have = ns.Favor.Have()
		text = text .. ("  %d Favor"):format(src.f)
		if have then text = text .. (" |c%s(you have %d)|r"):format(have >= src.f and "ff40ff40" or "ffff8000", have) end
	end
	for _, cost in ipairs(src.it or {}) do text = text .. ("  %dx %s"):format(cost[2], ns.ItemName(cost[1])) end
	local rep = Sources.Reputation(src)
	if rep then
		local color = rep.met and "ff40ff40" or rep.met == false and "ffff5050" or "ffff8000"
		text = text .. ("  |c%sneeds %s with %s%s|r"):format(color, rep.standing, rep.name,
			rep.met == false and (" (%d/%d)"):format(rep.current, rep.need) or "")
	end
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
		local kind = ns.Recipes.KINDS[Sources.KindOf(src)]
		local desc = Sources.Describe(src)
		table.insert(lines, ("|c%s%s|r%s"):format(kind.color, kind.label, desc ~= "" and (": " .. desc) or ""))
	end
	return lines
end
