-- Forever Tradeskilling :: Prices
-- Item prices from Auctionator's public API (Auctionator.API.v1) with vendor fallbacks.
-- Only the documented API is used; nothing of Auctionator's internals.

local _, ns = ...
local Prices = {}
ns.Prices = Prices

local CALLER = "ForeverTradeskilling"

local function API()
	return Auctionator and Auctionator.API and Auctionator.API.v1
end

function Prices.HasAuctionator()
	return API() ~= nil
end

local function Call(fnName, ...)
	local api = API()
	local fn = api and api[fnName]
	if not fn then return nil end
	local ok, value = pcall(fn, CALLER, ...)
	if ok then return value end
	return nil
end

-- Last scanned AH price (copper per unit), or nil.
function Prices.Auction(itemID)
	return Call("GetAuctionPriceByItemID", itemID)
end

-- Days since Auctionator last saw the item, or nil.
function Prices.AuctionAge(itemID)
	return Call("GetAuctionAgeByItemID", itemID)
end

-- What a merchant charges for one, or nil when merchants don't sell it. Auctionator records the exact price
-- (reputation discount included) when you visit a merchant; until then VendorDB has the standard price.
function Prices.VendorBuy(itemID)
	return Call("GetVendorPriceByItemID", itemID) or ns.VendorDB[itemID]
end

-- What a merchant pays you for it, from the item data. nil while the item isn't cached yet, 0 when unsellable.
function Prices.VendorSell(itemID)
	local sellPrice = select(11, ns.ItemInfo(itemID))
	return sellPrice
end

-- What one unit of a reagent costs: the vendor price when merchants sell it, the AH price otherwise.
-- Returns copper, "ah" | "vendor" (or nil, nil when nothing knows a price).
function Prices.Buy(itemID)
	local vendor = Prices.VendorBuy(itemID)
	if vendor then return vendor, "vendor" end
	local ah = Prices.Auction(itemID)
	if ah then return ah, "ah" end
	return nil, nil
end

-- What one crafted unit is worth to you: the better of selling on the AH (after the cut) and selling to a vendor.
-- Returns copper, "ah" | "vendor" (or nil, nil).
function Prices.Sell(itemID)
	local ah = Prices.Auction(itemID)
	local net = ah and ah * (1 - (ns.db.ahCut or 0.05)) or nil
	local vendor = Prices.VendorSell(itemID)
	if vendor == 0 then vendor = nil end
	if net and vendor then
		if vendor > net then return vendor, "vendor" end
		return net, "ah"
	end
	if net then return net, "ah" end
	if vendor then return vendor, "vendor" end
	return nil, nil
end

-- Calls fn whenever Auctionator's price database changes, when that Auctionator version supports it.
function Prices.OnUpdate(fn)
	local api = API()
	if api and api.RegisterForDBUpdate then
		pcall(api.RegisterForDBUpdate, CALLER, fn)
		return true
	end
	return false
end
