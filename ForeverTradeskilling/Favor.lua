-- Forever Tradeskilling :: Favor
-- Merchant's Favor buys most of Forever's new recipes. It's earned by filling Waylaid Crates with a bundle of
-- materials and handing them in. This works out the cheapest bundle for each crate.

local _, ns = ...
local Favor = {}
ns.Favor = Favor

local CURRENCY = 3402
local TURN_IN = {
	[1] = { npc = 256386, fallback = "Dokimi", where = "The Barrens 50.0, 29.2, just west of the Crossroads" },
	[2] = { npc = 256390, fallback = "Marcy Baker", where = "Redridge Mountains 9.6, 71.0, Three Corners" },
}

-- How much Merchant's Favor this character has, or nil when the client doesn't say.
function Favor.Have()
	local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(CURRENCY)
	return info and info.quantity
end

-- Every bundle a crate takes as { itemID, qty, cost }, cheapest first, unpriced ones last.
function Favor.Bundles(crateID)
	local crate = ns.FavorDB[crateID]
	local out = {}
	for i, w in ipairs(crate and crate.w or {}) do
		local unit = ns.Prices.Buy(w[1])
		out[i] = { itemID = w[1], qty = w[2], cost = unit and unit * w[2], order = i }
	end
	table.sort(out, function(a, b)
		if a.cost and b.cost and a.cost ~= b.cost then return a.cost < b.cost end
		if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
		return a.order < b.order
	end)
	return out
end

-- The crates this character can use with the cheapest Favor: { crateID, crate, bundle, per }, at most `max`.
function Favor.Cheapest(max)
	local level = UnitLevel and UnitLevel("player") or 60
	local all = {}
	for crateID, crate in pairs(ns.FavorDB) do
		local best = crate.l <= level and Favor.Bundles(crateID)[1]
		if best and best.cost then
			table.insert(all, { crateID = crateID, crate = crate, bundle = best, per = best.cost / crate.f })
		end
	end
	table.sort(all, function(a, b)
		if a.per ~= b.per then return a.per < b.per end
		return a.crateID < b.crateID
	end)
	for i = #all, max + 1, -1 do all[i] = nil end
	return all
end

function Favor.TurnIn()
	local t = TURN_IN[ns.Sources.PlayerFaction() or 1]
	return ("%s (%s)"):format(ns.Sources.NPCName(t.npc) or t.fallback, t.where)
end

-- Lines for the details sheet of a recipe that costs `amount` Favor.
function Favor.Lines(amount)
	local lines = { "|cffffd100Getting Merchant's Favor|r" }
	local have = Favor.Have()
	if have and have >= amount then
		table.insert(lines, ("  |cff40ff40You have enough (%d).|r"):format(have))
		return lines
	end
	table.insert(lines, "  Fill Waylaid Crates (monsters drop them, the AH sells them) and hand them to")
	table.insert(lines, "  " .. Favor.TurnIn())
	local best = Favor.Cheapest(3)
	if #best > 0 then table.insert(lines, "  Cheapest to fill now, crate not included:") end
	for _, b in ipairs(best) do
		local crateAH = ns.Prices.Auction(b.crateID)
		table.insert(lines, ("    %s: %dx %s, %s for %d%s Favor%s"):format(
			(ns.ItemName(b.crateID):gsub("^Waylaid Crate: ", "")), b.bundle.qty, ns.ItemName(b.bundle.itemID),
			ns.Money(b.bundle.cost), b.crate.f, b.crate.q and "?" or "",
			crateAH and ("  |cff808080crate %s AH|r"):format(ns.Money(crateAH)) or ""))
	end
	return lines
end

-- A crate's own tooltip: what to fill it with, cheapest first.
local function OnItemTooltip(tooltip, data)
	if not data or not data.id or (issecretvalue and issecretvalue(data.id)) then return end
	local crate = ns.FavorDB[data.id]
	if not crate or tooltip ~= GameTooltip then return end
	tooltip:AddLine(" ")
	tooltip:AddLine(("FTS: earns %d%s Merchant's Favor. Cheapest first:"):format(crate.f, crate.q and "?" or ""), 1, 0.82, 0)
	for _, b in ipairs(Favor.Bundles(data.id)) do
		tooltip:AddDoubleLine(("%dx %s"):format(b.qty, ns.ItemName(b.itemID)), ns.Money(b.cost), 0.8, 0.8, 0.8, 1, 1, 1)
	end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
end
