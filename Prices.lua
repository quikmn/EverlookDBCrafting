-- What a material costs you: the cheaper of a vendor that sells it without a stock limit (the price you saw at a
-- merchant, else what WoW Forever's vendors charge in EverlookDB's data) and the auction house (EverlookDB Auctions'
-- scans when installed, else Auctionator's). A tie goes to the vendor. Nothing else: no guesses in totals. A material with no price shows "?" and is counted as unpriced.
-- To choose between recipes when a material has no price, the planner may use an estimate (its effort times what one
-- gathered material sells for at your auction house); that estimate is never shown as a price.
local _, ns = ...
local try, plain = ns.try, ns.plain

local Pr = {}
ns.prices = Pr

local function item(id) return ns.DATA and ns.DATA.items[id] end

-- the vendor price per unit (seen at a merchant beats the data), or nil
function Pr.vendor(id)
  -- what a merchant on this realm asked (Capture.lua), else an older price saved before prices were kept per realm
  local seen = ns.capture and ns.capture.price(id) or (EverlookCraftDB and EverlookCraftDB.seen[id])
  if seen then return seen end
  local it = item(id)
  return it and it[4] or nil
end

function Pr.auctionsLoaded()
  local api = rawget(_G, "EverlookDBAuctionsAPI")
  return api ~= nil and (api.version or 0) >= 1
end

function Pr.auctionatorLoaded()
  local a = rawget(_G, "Auctionator")
  return a and a.API and a.API.v1 and a.API.v1.GetAuctionPriceByItemID ~= nil
end

-- the auction house price per unit and where it came from ("EverlookDB Auctions" or "Auctionator"), or nil
function Pr.ah(id)
  local s = ns.settings()
  if s.useAuctions and Pr.auctionsLoaded() then
    local low, age = try(EverlookDBAuctionsAPI.price, id)
    low = plain(low)
    if low and low > 0 then return low, "EverlookDB Auctions", plain(age) end
  end
  if s.useAuctionator and Pr.auctionatorLoaded() then
    local p = plain(try(Auctionator.API.v1.GetAuctionPriceByItemID, "EverlookDBCrafting", id))
    if p and p > 0 then return p, "Auctionator" end
  end
  return nil
end

-- What one of a crafted item reliably brings back, in copper: its vendor sell price, or, for a good the auction house
-- trades (a potion, a bolt, a bar: DATA.made's flag) that has a real stock up for sale, its auction price less the 5%
-- cut. Weapons and armour count at their vendor price only: nobody buys forty of the same piece at the listed price.
-- Returns the amount and how ("vendor" | "ah"); 0 when it is worth nothing.
Pr.AH_CUT = 0.05
Pr.LIQUID_QTY = 20
function Pr.back(id, vendorOnly)
  local m = ns.DATA and ns.DATA.made and ns.DATA.made[id]
  local v = m and m[1] or 0
  if m and m[2] == 1 and not vendorOnly then
    local s = ns.settings()
    if s.useAuctions and Pr.auctionsLoaded() then
      local low, _, qty = try(EverlookDBAuctionsAPI.price, id)
      low, qty = plain(low), plain(qty)
      if low and low > 0 and (qty or 0) >= Pr.LIQUID_QTY and low * (1 - Pr.AH_CUT) > v then return low * (1 - Pr.AH_CUT), "ah" end
    end
  end
  return v, "vendor"
end

-- What one of a crafted item is worth at best: the auction house's price less the cut (when it does not bind on
-- pickup), else what a vendor pays. Only to choose between two crafts that cost about the same.
function Pr.worth(id)
  local m = ns.DATA and ns.DATA.made and ns.DATA.made[id]
  local v = m and m[1] or 0
  local p = Pr.ah(id)
  if p and p * (1 - Pr.AH_CUT) > v then v = p * (1 - Pr.AH_CUT) end
  return v
end

-- what you pay for one: price, how ("vendor" | "ah"), source, age of an auction price in seconds; or nil
-- One AH trip (settings.vendorStops off, the default): an item the AH has is bought there, at the AH price, even when
-- a vendor sells it for less; only what the AH has none of comes from a vendor.
function Pr.unit(id)
  local v = Pr.vendor(id)
  local p, src, age = Pr.ah(id)
  if v and p and not ns.vendorStops() then return p, "ah", src, age end
  if v and (not p or v <= p) then return v, "vendor", "vendor" end
  if p then return p, "ah", src, age end
  return nil
end

-- where to buy it: "vendor", "ah" or nil (no price)
function Pr.where(id)
  local _, how = Pr.unit(id)
  return how
end

-- How old the auction prices of some items are: newest, oldest in seconds (nil when none has an age), and the source.
-- EverlookDB Auctions gives each price's age; Auctionator its days since the last scan that saw the item.
function Pr.ages(ids)
  local newest, oldest, source
  for _, id in ipairs(ids) do
    local p, src, age = Pr.ah(id)
    if p and not age and src == "Auctionator" then
      local d = plain(try(Auctionator.API.v1.GetAuctionAgeByItemID, "EverlookDBCrafting", id))
      if type(d) == "number" then age = d * 86400 end
    end
    if p then source = source or src end
    if type(age) == "number" then
      if not newest or age < newest then newest = age end
      if not oldest or age > oldest then oldest = age end
    end
  end
  return newest, oldest, source
end

-- "12 min", "5 h", "3 days"
function Pr.ageText(sec)
  if not sec then return "?" end
  if sec < 3600 then return math.max(1, math.floor(sec / 60)) .. " min" end
  if sec < 86400 * 2 then return math.floor(sec / 3600) .. " h" end
  return math.floor(sec / 86400) .. " days"
end

-- Are there auction prices to plan with? Looked at over the materials a profession's recipes from..to use that no
-- vendor sells and no recipe of it makes: { ok, why = "none" | "old" | "few", n, priced, newest, oldest (ages in
-- seconds), src, auctions, auctionator (the addons), feed (the EverlookDB App's price feed has data) }.
-- Old: the newest of those prices is more than Pr.FRESH old (the planner says "old" past the same 2 days); few: less
-- than Pr.COVER of them have a price. Kept 5 s (the planner page asks on every refresh).
Pr.FRESH = 2 * 86400
Pr.COVER = 0.6
local readyMemo = {}
function Pr.readiness(skill, from, to)
  local key = ("%s:%s:%s"):format(tostring(skill), tostring(from), tostring(to))
  local now = GetTime and GetTime() or os.time()
  local m = readyMemo[key]
  if m and now - m.at < 5 then return m.r end
  local ids, seen, makes = {}, {}, {}
  local recipes = ns.recipes(skill) or {}
  for _, r in ipairs(recipes) do if r.creates and r.creates ~= 0 then makes[r.creates] = true end end
  for _, r in ipairs(recipes) do
    if (r.skip == nil or r.skip == "") and (r.learn or 1) < (to or 300) and (r.gray or 0) > (from or 1) then
      for _, mt in ipairs(ns.matsOf(r)) do
        local id = mt[1]
        if not seen[id] then
          seen[id] = true
          if not makes[id] and not Pr.vendor(id) then ids[#ids + 1] = id end
        end
      end
    end
  end
  local priced = 0
  for _, id in ipairs(ids) do if Pr.ah(id) then priced = priced + 1 end end
  local newest, oldest, src = Pr.ages(ids)
  local shared = rawget(_G, "EverlookDBAuctionsShared")
  local r = { n = #ids, priced = priced, newest = newest, oldest = oldest, src = src, auctions = Pr.auctionsLoaded(),
    auctionator = Pr.auctionatorLoaded() and true or false,
    feed = type(shared) == "table" and (tonumber(shared.written) or 0) > 0 }
  if #ids == 0 then r.ok = true
  elseif priced == 0 then r.why = "none"
  elseif newest and newest > Pr.FRESH then r.why = "old"
  elseif priced < #ids * Pr.COVER then r.why = "few"
  else r.ok = true end
  readyMemo[key] = { at = now, r = r }
  return r
end
function Pr.forgetReadiness() readyMemo = {} end

-- The one block the planner shows when it has no prices to plan with: what is missing, and what to do (plain words)
function Pr.readinessText(r)
  if not r or r.ok then return nil end
  local how = r.auctions and "open the auction house and EverlookDB Auctions scans it by itself, about 1 min"
    or r.auctionator and "open the auction house and press Full Scan in Auctionator, about 1 min"
    or "install EverlookDB Auctions, open the auction house and let it scan, about 1 min"
  if r.why == "none" then
    return ("No auction house prices yet: scan the AH first (%s), or use the shared price feed."):format(how)
  elseif r.why == "old" then
    return ("Auction house prices are %s old: scan the AH again (%s), or update the shared price feed."):format(
      Pr.ageText(r.newest), how)
  end
  return ("Auction house prices for only %d of the %d materials this route may buy: scan the AH (%s), or use the shared price feed."):format(
    r.priced, r.n, how)
end

-- what a recipe's pattern costs at a vendor (from the data; nil: no gold vendor or unknown)
function Pr.pattern(r)
  local ri = ns.DATA and ns.DATA.recipeItems[r.item]
  if ri and ri[1] and ri[1] > 0 then return ri[1] end
  return nil
end

-- one item on the auction house: price per unit, how many are listed (nil: not known), how old the scan is in seconds
-- (nil: not known), where it came from; nil when it isn't listed
function Pr.ahListing(id)
  if not id or id == 0 then return nil end
  local s = ns.settings()
  if s.useAuctions and Pr.auctionsLoaded() then
    local low, age, qty = try(EverlookDBAuctionsAPI.price, id)
    low, age, qty = plain(low), plain(age), plain(qty)
    if low and low > 0 then return low, qty, age, "EverlookDB Auctions" end
  end
  local p, src = Pr.ah(id)
  if p then return p, nil, nil, src end
  return nil
end

-- the pattern on the auction house today
function Pr.patternAH(r)
  if not r.item or r.item == 0 then return nil end
  return (Pr.ah(r.item))
end

-- copper per unit of effort: what one gathered material sells for at your auction house (the median), for estimates
function Pr.perEffort()
  local per = {}
  for id, it in pairs(ns.DATA and ns.DATA.items or {}) do
    if it[6] == "gather" and it[5] and it[5] > 0 then
      local p = Pr.ah(id)
      if p then per[#per + 1] = p / it[5] end
    end
  end
  table.sort(per)
  return per[math.floor(#per / 2) + 1] or 0
end

-- an estimate to choose by (never shown): effort x perEffort, or effort x 1 silver when the house has no prices
function Pr.estimator()
  local k = Pr.perEffort()
  if k <= 0 then k = 100 end
  return function(id)
    local it = item(id)
    return (it and it[5] or 3) * k
  end
end

-- A merchant's prices are saved per realm by Capture.lua.
