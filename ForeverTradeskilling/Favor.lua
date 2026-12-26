-- Forever Tradeskilling :: Favor
-- Merchant's Favor buys most of Forever's new recipes. It's earned by filling Waylaid Crates with a bundle of
-- materials and handing them in. This works out the cheapest bundle for each crate.

local _, ns = ...
local Favor = {}
ns.Favor = Favor

local CURRENCY = 3402
local SILVER_BACK = 50 -- copper the hand-in pays for each Favor (forevergoldcraft.com and outof.games agree)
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

local function Owned(itemID)
	return C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemID) or 0
end

-- What a crate costs all in:
--   fill = its cheapest bundle, nil without a price;  crateCost = 0 when you have one, else its AH price, nil unseen;
--   total = both;  per = total (or fill, when the crate has no price) for each Favor.
function Favor.Cost(crateID)
	local crate = ns.FavorDB[crateID]
	local best = Favor.Bundles(crateID)[1]
	local cost = { crateID = crateID, crate = crate, bundle = best, fill = best.cost, owned = Owned(crateID) }
	cost.crateAH = ns.Prices.Auction(crateID)
	cost.crateCost = cost.owned > 0 and 0 or cost.crateAH
	if cost.fill then
		cost.total = cost.crateCost and cost.fill + cost.crateCost
		cost.per = (cost.total or cost.fill) / crate.f
	end
	return cost
end

-- The crates this character's level can use, cheapest Favor first, at most `max`. Crates with no known price of their
-- own come after the others: their cost is only the fill.
function Favor.Cheapest(max)
	local level = UnitLevel and UnitLevel("player") or 60
	local all = {}
	for crateID, crate in pairs(ns.FavorDB) do
		local cost = crate.l <= level and Favor.Cost(crateID)
		if cost and cost.fill then table.insert(all, cost) end
	end
	table.sort(all, function(a, b)
		if (a.total ~= nil) ~= (b.total ~= nil) then return a.total ~= nil end
		if a.per ~= b.per then return a.per < b.per end
		return a.crateID < b.crateID
	end)
	for i = #all, max + 1, -1 do all[i] = nil end
	return all
end

-- "Apprentice Ingots: 20x Copper Bar 40s + crate 7s = 47s for 10 Favor, 4s 70c each"
function Favor.CostLine(cost)
	local crate
	if cost.owned > 0 then
		crate = "crate in your bags"
	else
		crate = cost.crateAH and "crate " .. ns.Money(cost.crateAH) or "|cffff8000crate price unknown|r"
	end
	return ("%s: %dx %s %s + %s%s for %d%s Favor, %s each"):format(
		(ns.ItemName(cost.crateID):gsub("^Waylaid Crate: ", "")), cost.bundle.qty, ns.ItemName(cost.bundle.itemID),
		ns.Money(cost.fill), crate, cost.total and " = " .. ns.Money(cost.total) or "",
		cost.crate.f, cost.crate.q and "?" or "", ns.Money(cost.per))
end

-- /fts crates: every crate you can use, cheapest Favor first.
function Favor.Print()
	local all = Favor.Cheapest(100)
	if #all == 0 then
		ns.Print("no prices for crate materials yet: scan the AH with Auctionator")
		return
	end
	ns.Print("Waylaid Crates for your level, cheapest Favor first:")
	for _, cost in ipairs(all) do ns.Print(Favor.CostLine(cost)) end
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
	if #best > 0 then table.insert(lines, "  Cheapest now (all of them: /fts crates):") end
	for _, cost in ipairs(best) do table.insert(lines, "    " .. Favor.CostLine(cost)) end
	return lines
end

-- A crate's own tooltip: what to fill it with, cheapest first, and what its Favor costs you.
local function OnItemTooltip(tooltip, data)
	if not data or not data.id or (issecretvalue and issecretvalue(data.id)) then return end
	local crate = ns.FavorDB[data.id]
	if not crate or tooltip ~= GameTooltip then return end
	tooltip:AddLine(" ")
	tooltip:AddLine(("FTS: earns %d%s Merchant's Favor and about %s. Cheapest first:"):format(crate.f, crate.q and "?" or "",
		ns.Money(crate.f * SILVER_BACK)), 1, 0.82, 0)
	for _, b in ipairs(Favor.Bundles(data.id)) do
		tooltip:AddDoubleLine(("%dx %s"):format(b.qty, ns.ItemName(b.itemID)), ns.Money(b.cost), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	local cost = Favor.Cost(data.id)
	tooltip:AddDoubleLine("This crate on the AH", cost.crateAH and ns.Money(cost.crateAH) or "|cff808080none seen|r", 1, 0.82, 0, 1, 1, 1)
	if not cost.fill then return end
	tooltip:AddDoubleLine("Fill it", ("%s, %s per Favor"):format(ns.Money(cost.fill), ns.Money(cost.fill / crate.f)), 1, 0.82, 0, 1, 1, 1)
	if cost.crateAH then
		local total = cost.fill + cost.crateAH
		tooltip:AddDoubleLine("Buy and fill it", ("%s, %s per Favor"):format(ns.Money(total), ns.Money(total / crate.f)), 1, 0.82, 0, 1, 1, 1)
	end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
end
