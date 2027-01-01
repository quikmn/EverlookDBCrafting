-- Sources: where a recipe's pattern is sold, in words and with the way there. For every pattern row: the vendor of
-- your side nearest to where the trip goes ("Buy Pattern: Azure Silk Cloak from Brienna Starglow, Thalanaar
-- (Feralas)"), the others in the tooltip, the auction house when it has the pattern, and what to do when no vendor
-- serves your side. The way to a vendor is weighed in minutes (an estimate from the yards between the two NPCs, the
-- client's map data in DATA.world), so the planner can prefer a trainer recipe of about the same cost.
local _, ns = ...
ns = ns or {}

local S = {}
ns.sources = S

-- Travel estimate, minutes: flying or riding between two points on one continent (a flight point each end), a boat or
-- zeppelin to another continent. Rough on purpose: it only has to tell a stop in town from a journey.
S.SAME_SPOT = 250          -- yards: a vendor this close to the trip's place is no extra stop
S.YARDS_PER_MIN = 1500     -- a flight path, about 25 yards a second
S.OVERHEAD = 3             -- minutes to get to a flight master and from the landing to the vendor
S.OTHER_CONTINENT = 25     -- minutes for a boat or zeppelin and the flight after it
S.FAR = 10                 -- minutes: a stop this far is a "far stop" the guide names, with a way to skip it

local SIDE = { a = "Alliance", h = "Horde" }
S.SIDE = SIDE
local CONTINENT = { [0] = "Eastern Kingdoms", [1] = "Kalimdor" }

local function D() return ns.DATA end
local function npc(id) return D() and D().npcs[id] end

-- "Thalanaar (Feralas)", "Stormwind City", "Alterac Mountains"; nil when the NPC has no spot
function S.place(id)
  local n = npc(id)
  if not n or not n[3] or n[3] == 0 then return nil end
  local z = D().zones[n[3]]
  local zone = z and z[1] or nil
  local town = D().towns and D().towns[id]
  if town and zone then return ("%s (%s)"):format(town, zone) end
  return town or zone
end

-- "Brienna Starglow, Thalanaar (Feralas)"
function S.npcPlace(id)
  local n = npc(id)
  if not n then return nil end
  local p = S.place(id)
  return p and ("%s, %s"):format(n[1], p) or n[1]
end
-- where to go, in full: "Soolie Berryfizz, Ironforge (Dun Morogh) 66.6 54.7"
function S.npcAt(id)
  local n = npc(id)
  local p = S.npcPlace(id)
  if not p then return nil end
  if n[4] and n[5] and (n[4] ~= 0 or n[5] ~= 0) then p = p .. (" %.1f %.1f"):format(n[4], n[5]) end
  return p
end

function S.continentName(id)
  local w = D() and D().world and D().world[id]
  return w and CONTINENT[w[1]] or nil
end

-- yards between two NPCs on one continent; nil, true when they are on different continents; nil when not known
function S.yards(a, b)
  local W = D() and D().world
  local wa, wb = W and W[a], W and W[b]
  if not wa or not wb then return nil end
  if wa[1] ~= wb[1] then return nil, true end
  return math.sqrt((wa[2] - wb[2]) ^ 2 + (wa[3] - wb[3]) ^ 2)
end

-- minutes from NPC a to NPC b (0: the same place), nil when not known
function S.minutes(a, b)
  if not a or not b then return nil end
  if a == b then return 0 end
  local y, other = S.yards(a, b)
  if other then return S.OTHER_CONTINENT end
  if not y then
    local na, nb = npc(a), npc(b)
    if na and nb and na[3] ~= 0 and na[3] == nb[3] then return 0 end
    return nil
  end
  if y <= S.SAME_SPOT then return 0 end
  return math.floor(S.OVERHEAD + y / S.YARDS_PER_MIN + 0.5)
end

-- the vendors of a recipe item, sorted by side: mine (your side or both), unknown (side not known), other (the other
-- side only). limited: any of them has it in limited stock.
function S.vendors(item, side)
  local ri = item and item ~= 0 and D() and D().recipeItems[item]
  local out = { mine = {}, unknown = {}, other = {}, limited = false, price = ri and ri[1] and ri[1] > 0 and ri[1] or nil }
  if not ri then return out end
  local list = ri[2] or {}
  for i = 1, #list, 2 do
    local id, lim = list[i], list[i + 1]
    local n = npc(id)
    if n and n[6] ~= 1 then
      if lim == 1 then out.limited = true end
      local s = n[2]
      if s == "n" or (side and s == side) then out.mine[#out.mine + 1] = id
      elseif s == "?" then out.unknown[#out.unknown + 1] = id
      elseif s == "a" or s == "h" then out.other[#out.other + 1] = id end
    end
  end
  return out
end

-- the one of ids nearest to NPC `near` (by travel minutes; unknown after known), else the nearest to you
function S.nearestTo(ids, near, side)
  if #ids == 0 then return nil end
  if near then
    local best, bestM
    for _, id in ipairs(ids) do
      local m = S.minutes(near, id) or 999
      if not best or m < bestM then best, bestM = id, m end
    end
    return best, bestM < 999 and bestM or nil
  end
  local id = ns.map and ns.map.nearest and ns.map.nearest(ids, side) or ids[1]
  return id
end

-- Everything about where to buy a recipe's pattern, for a row on a trip that goes to NPC `near` (its trainer):
-- { vendor, minutes, far, unknownSide (the vendor's side isn't known), others = { ids }, otherSide = { ids },
--   price, limited, ah = { price, qty, age, src }, noFaction (your faction isn't known) }
function S.pattern(r, near, side)
  local faction = ns.faction and ns.faction() or nil
  side = side or faction or (ns.side and ns.side()) or "a"
  local v = S.vendors(r.item, side)
  local info = { price = v.price, limited = v.limited, otherSide = v.other, noFaction = faction == nil, others = {} }
  -- your side's first; a vendor whose side isn't known only when none of yours sells it, said so
  local pool = #v.mine > 0 and v.mine or v.unknown
  if info.noFaction then
    -- your faction isn't known yet: every vendor counts, said so
    pool = {}
    for _, l in ipairs({ v.mine, v.other, v.unknown }) do for _, x in ipairs(l) do pool[#pool + 1] = x end end
    info.otherSide = {}
  end
  local id, m = S.nearestTo(pool, near, side)
  -- a vendor of unknown side that is much nearer than yours: still yours first (it may not serve you)
  info.vendor, info.minutes = id, m
  local n0 = id and npc(id)
  info.unknownSide = n0 ~= nil and n0[2] == "?"
  info.far = m ~= nil and m >= S.FAR
  local seen = { [id or 0] = true }
  for _, l in ipairs({ pool, v.mine, v.unknown }) do
    for _, x in ipairs(l) do if not seen[x] then seen[x] = true; info.others[#info.others + 1] = x end end
  end
  if ns.prices and ns.prices.ahListing then
    local p, qty, age, src = ns.prices.ahListing(r.item)
    if p then info.ah = { price = p, qty = qty, age = age, src = src } end
  end
  return info
end

local function money(c) return ns.money and ns.money(c) or tostring(c) end

-- "or on the AH: 3 listed, 14s 80c each (40 min ago)"
function S.ahText(ah)
  if not ah then return nil end
  local age = ah.age and ah.age > 0 and (ah.age < 3600 and (" (%d min ago)"):format(math.max(1, math.floor(ah.age / 60)))
    or ah.age >= 172800 and (" (scan %d days old)"):format(math.floor(ah.age / 86400))
    or (" (%d h ago)"):format(math.floor(ah.age / 3600))) or ""
  local qty = ah.qty and ah.qty > 0 and ("%d listed, "):format(ah.qty) or ""
  return ("on the AH: %s%s each%s"):format(qty, money(ah.price), age)
end

-- The pattern row's text, longest first, and its tooltip lines. name: the pattern's item name.
-- -> { texts = { ... }, lines = { ... }, npcs = { id } or nil, why = "Buy", what = name, warn = bool }
function S.patternText(r, info, name)
  local out = { lines = {}, what = name, why = "Buy" }
  local side = ns.faction and ns.faction() or nil
  if info.vendor then
    local n = npc(info.vendor)
    local who = n and n[1] or "?"
    local where = S.place(info.vendor)
    local tag = info.unknownSide and "  |cffffb040side not known|r" or ""
    local town = D().towns and D().towns[info.vendor]
    local z = n and n[3] and D().zones[n[3]]
    local short = town or (z and z[1]) or nil
    -- longest first; the vendor and the town stay as long as anything can (where is what the row is for)
    out.texts = {
      ("Buy %s from %s%s%s"):format(name, who, where and (", " .. where) or "", tag),
      ("Buy %s from %s%s%s"):format(name, who, short and (", " .. short) or "", tag),
      ("Buy the pattern from %s%s%s"):format(who, where and (", " .. where) or "", tag),
      ("Buy the pattern from %s%s%s"):format(who, short and (", " .. short) or "", tag),
      ("Pattern from %s%s"):format(who, short and (", " .. short) or ""),
      ("Pattern from %s"):format(who),
    }
    out.npcs = { info.vendor }
    out.lines[#out.lines + 1] = ("Buy %s from %s%s."):format(name, who, where and (", " .. where) or "")
    if info.unknownSide then
      out.lines[#out.lines + 1] = ("%s's faction isn't in our data: they may not serve you. Not verified."):format(who)
    end
    if info.minutes and info.minutes > 0 then
      out.lines[#out.lines + 1] = ("About %d min of travel from the trip's trainer (estimate).%s"):format(info.minutes,
        S.continentName(info.vendor) and (" " .. S.continentName(info.vendor) .. ".") or "")
    end
    if info.limited then out.lines[#out.lines + 1] = "Limited stock: it may be sold out; it comes back after a while." end
    if #info.others > 0 then
      local o = {}
      for _, id in ipairs(info.others) do
        local n = npc(id)
        o[#o + 1] = (S.npcPlace(id) or "?") .. (n and n[2] == "?" and " (side not known)" or "")
      end
      out.lines[#out.lines + 1] = "Also sold by: " .. table.concat(o, "; ") .. "."
    end
  else
    out.warn = true
    if #info.otherSide > 0 then
      local o, sideName = {}, nil
      for _, id in ipairs(info.otherSide) do
        o[#o + 1] = S.npcPlace(id) or "?"
        local n = npc(id)
        sideName = sideName or (n and SIDE[n[2]])
      end
      local mine = side and SIDE[side] or "your side"
      out.texts = { ("%s: not sold to %s; a %s alt can buy it"):format(name, mine, sideName or "other-side"),
        ("%s: not sold to %s"):format(name, mine), name }
      out.lines[#out.lines + 1] = ("Not sold to %s. A %s alt can buy it at %s; it reaches you only if it doesn't bind when picked up (its tooltip says)."):format(
        mine, sideName or "other-side", table.concat(o, "; "))
      out.npcs = nil
    else
      out.texts = { ("%s: no vendor in our data"):format(name), name }
      out.lines[#out.lines + 1] = "No vendor in our data sells it."
    end
  end
  if info.noFaction then out.lines[#out.lines + 1] = "Your faction isn't known yet: vendors of both sides are shown." end
  local ah = S.ahText(info.ah)
  if ah then
    out.lines[#out.lines + 1] = "Or " .. ah .. " (" .. (info.ah.src or "auction house") .. ")."
    out.ahShort = ah
  elseif not info.vendor then
    out.lines[#out.lines + 1] = "Not on the auction house either: right-click the step to pick another recipe."
  end
  return out
end

-- The travel a pattern adds to a route, in copper to choose by (never in a total): minutes to its nearest vendor of
-- your side from `home` (the trainer you'd go to), valued like your time (the "value my time" gold per 10 minutes,
-- at least 1g). 0 when it is in town or not known.
function S.travelCost(r, home, side, goldPer10)
  if not (r.item and r.item ~= 0) or r.trained then return 0 end
  local v = S.vendors(r.item, side)
  local pool = #v.mine > 0 and v.mine or v.unknown
  if #pool == 0 or not home then return 0 end
  local _, m = S.nearestTo(pool, home)
  if not m or m <= 0 then return 0 end
  return m / 10 * math.max(1, goldPer10 or 1) * 10000, m
end

---------------------------------------------------------------------------------------------------------------------
-- A pattern the route needs, costed three ways from the city you start in: the auction house, its vendor with the
-- trip there (minutes valued like "Value my time"), its vendor with a warlock summon. The trip back is a hearthstone.

S.FRESH = 86400        -- seconds: an auction house price older than this is checked again before it decides anything
S.SUMMON_MIN = 5       -- minutes to find a warlock and be summoned
S.AVOID = 10000000     -- copper (1000g): "Avoid patterns that need a long trip" puts such a pattern last, never out

-- the cities a trip starts from, per side: the capitals and Theramore
S.CITIES = {
  a = { { name = "Stormwind", map = 1453 }, { name = "Ironforge", map = 1455 }, { name = "Theramore", town = "Theramore", map = 1445 } },
  h = { { name = "Orgrimmar", map = 1454 }, { name = "Undercity", map = 1458 }, { name = "Thunder Bluff", map = 1456 } },
}

-- a city's spot in world yards: the middle of the NPCs our data places there
local cityMemo = {}
function S.cityPoint(c)
  local key = c.name
  if cityMemo[key] ~= nil then return cityMemo[key] or nil end
  local W, N, T = D() and D().world, D() and D().npcs, D() and D().towns
  local sx, sy, n, cont = 0, 0, 0, nil
  for id, w in pairs(W or {}) do
    local x = N[id]
    local inside = c.town and T and T[id] == c.town or (not c.town and x and x[3] == c.map)
    if inside then sx, sy, n, cont = sx + w[2], sy + w[3], n + 1, w[1] end
  end
  cityMemo[key] = n > 0 and { cont, sx / n, sy / n } or false
  return cityMemo[key] or nil
end

-- the city you start from: the one you are in, else the one your hearthstone is set to, else your side's first
-- -> { name, map, town, point }
function S.home(side)
  side = side or (ns.side and ns.side()) or "a"
  local list = S.CITIES[side] or S.CITIES.a
  local map = ns.map and ns.map.here and ns.map.here()
  local pick
  for _, c in ipairs(list) do if map and c.map == map and not c.town then pick = c end end
  if not pick and map == 1445 and side == "a" then pick = list[3] end
  if not pick and GetBindLocation then
    local ok, b = pcall(GetBindLocation)
    if ok and type(b) == "string" then
      for _, c in ipairs(list) do if b:find(c.name, 1, true) then pick = c end end
    end
  end
  pick = pick or list[1]
  return { name = pick.name, map = pick.map, town = pick.town, point = S.cityPoint(pick) }
end

-- minutes from a city (S.home) to NPC id: 0 in that city, nil when not known
function S.minutesFrom(home, id)
  if not home or not id then return nil end
  local n = npc(id)
  if n and ((home.town and D().towns and D().towns[id] == home.town) or (not home.town and n[3] == home.map)) then return 0 end
  local w, p = D().world and D().world[id], home.point
  if not w or not p then return nil end
  if w[1] ~= p[1] then return S.OTHER_CONTINENT end
  local y = math.sqrt((w[2] - p[2]) ^ 2 + (w[3] - p[3]) ^ 2)
  if y <= S.SAME_SPOT * 2 then return 0 end
  return math.floor(S.OVERHEAD + y / S.YARDS_PER_MIN + 0.5)
end

-- does a recipe item bind when picked up? The game's item data when it has the item, else ours (Binds.lua); nil: not known
function S.bop(item)
  if not item or item == 0 then return nil end
  if GetItemInfo then
    local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bind = pcall(GetItemInfo, item)
    if ok and name and type(bind) == "number" then return bind == 1 end
  end
  local b = ns.BINDS and ns.BINDS[item]
  if b == nil then return nil end
  return b == 1
end

-- One AH trip: the current route's choice (route.vendorStops: the player picked the vendor route), else the setting
-- (off by default: the auction house for everything it has)
function S.oneTrip() return not ns.vendorStops() end

function S.summonCost()
  local s = ns.settings and ns.settings() or {}
  return math.floor((tonumber(s.summonGold) or 3) * 10000 + 0.5)
end

-- The options for one pattern. o = { side, home (S.home), goldPer10 ("Value my time"), summon (copper), ah = { price,
-- qty, age, src } (nil: not seen), bop, searched (seconds since you searched it at the AH; nil: not), anyway (you
-- picked the vendor without an AH price) }.
-- -> { item, vendor, vprice, minutes, far, walkValue, walk (vendor + trip), summonValue, summonTotal, vendorBest,
--   vendorHow ("town" | "walk" | "summon"), ah, ahState ("fresh" | "stale" | "unknown" | "none" (searched, none
--   seen) | "bop"), pick ("ah" | "vendor" | "check" (look at the AH first) | "none"), anyway, bop, limited }
function S.cost(r, o)
  o = o or {}
  local side = o.side or "a"
  local v = S.vendors(r.item, side)
  local pool = #v.mine > 0 and v.mine or v.unknown
  local c = { item = r.item, bop = o.bop, vprice = v.price, limited = v.limited, otherSide = v.other, home = o.home }
  local best, bm
  for _, id in ipairs(pool) do
    local m = S.minutesFrom(o.home, id)
    if not best or (m or 999) < (bm or 999) then best, bm = id, m end
  end
  c.vendor, c.minutes = best, bm
  c.unknownSide = best ~= nil and npc(best) ~= nil and npc(best)[2] == "?"
  local per10 = math.max(1, tonumber(o.goldPer10) or 1) * 10000
  if best then
    local m = bm or S.OTHER_CONTINENT -- not known: counted as a long way, said so
    c.walkValue = math.floor(m / 10 * per10 + 0.5)
    c.walk = (v.price or 0) + c.walkValue
    c.far = m >= S.FAR
    if c.far then
      c.summonFee = o.summon or 30000
      c.summonValue = c.summonFee + math.floor(S.SUMMON_MIN / 10 * per10 + 0.5)
      c.summonTotal = (v.price or 0) + c.summonValue
    end
    c.vendorBest = c.summonTotal and math.min(c.walk, c.summonTotal) or c.walk
    c.vendorHow = bm == 0 and "town" or (c.summonTotal and c.summonTotal < c.walk) and "summon" or "walk"
  end
  local searched = o.searched and o.searched <= S.FRESH and o.searched or nil
  if o.bop then c.ahState = "bop"
  elseif o.ah and o.ah.price then
    c.ah = o.ah
    local fresh = o.ah.age ~= nil and o.ah.age <= S.FRESH
    c.ahState = fresh and "fresh" or (searched and searched < (o.ah.age or math.huge)) and "none" or "stale"
  elseif searched then c.ahState = "none"
  else c.ahState = "unknown" end
  c.searched = searched
  -- a cheap pattern on the AH (under o.ahUnder, copper): bought there by default, no trip (o.useAH: the player's tick,
  -- true the AH, false its vendor)
  c.cheapAH = c.ah ~= nil and best ~= nil and bm ~= 0 and (o.ahUnder or 0) > 0 and c.ah.price <= o.ahUnder or nil
  -- one AH trip (the route's choice, default): a pattern the AH has goes on the one AH list, at any price
  local oneTrip = o.oneTrip
  if oneTrip == nil then oneTrip = S.oneTrip() end
  c.oneTrip = oneTrip or nil
  if c.ah and best and o.useAH ~= nil and c.ahState ~= "bop" then
    c.pick, c.chosen = o.useAH and "ah" or "vendor", true
  elseif oneTrip and c.ah and c.ahState ~= "bop" then
    c.pick = "ah"
  elseif c.cheapAH then
    c.pick = "ah"
  elseif c.ahState == "fresh" then
    c.pick = (not best or c.ah.price <= c.vendorBest) and "ah" or "vendor"
  elseif not best then
    c.pick = (c.ahState == "bop" or c.ahState == "none") and "none" or "check"
  elseif c.ahState == "bop" or c.ahState == "none" then c.pick = "vendor"
  elseif bm == 0 then c.pick = "vendor" -- its vendor is in your city: no trip to save
  elseif o.anyway then c.pick, c.anyway = "vendor", true
  else c.pick = "check" end
  -- a pattern only its vendor has, a long way off: the guide says so at the top
  c.farOnly = best ~= nil and c.far and c.ahState == "bop" or false
  return c
end

-- The extra copper a pattern costs to choose by, over its vendor price (the planner's one-time cost; never in a total):
-- the cheapest of the AH, the trip and a summon, less the vendor's price; S.AVOID more for a pattern only a far vendor
-- has when o.avoid. o = { side, home, goldPer10, summon, avoid }. -> copper, the cost (S.cost)
function S.planExtra(r, o)
  -- a lone trainer (Odd Child in Westfall): the trip there from your city, valued like your time; a far one only when
  -- nothing else works, as for a far pattern
  if r.special and not (r.item and r.item ~= 0) then
    local m = S.minutesFrom(o.home, r.special) or ns.SPECIAL_MINUTES
    if m == 0 then return 0 end
    local per10 = math.max(0, tonumber(o.goldPer10) or 1) * 10000
    local extra = math.floor(m / 10 * per10 + 0.5)
    -- far: a long way, or anywhere that isn't a town (the data's towns: Odd Child stands in Moonbrook at the Deadmines'
    -- entrance, a short line on the map but no town, no flight point, hostile on the way)
    local town = D().towns and D().towns[r.special]
    if o.avoid and (m >= S.FAR or not town) then extra = extra + S.AVOID end
    return extra
  end
  if not (r.item and r.item ~= 0) or r.trained then return 0 end
  local bop = S.bop(r.item)
  local ah
  if not bop and ns.prices and ns.prices.ahListing then
    local p, qty, age = ns.prices.ahListing(r.item)
    if p then ah = { price = p, qty = qty, age = age } end
  end
  local under = o.ahUnder or math.floor((tonumber((ns.settings and ns.settings() or {}).patternAHUnder) or 10) * 10000 + 0.5)
  local c = S.cost(r, { side = o.side, home = o.home, goldPer10 = o.goldPer10, summon = o.summon, ah = ah, bop = bop, ahUnder = under })
  -- no gold vendor (a Merchant's Favor recipe, a drop): with one AH trip, only from the AH, else avoided
  if not c.vendor then return (c.oneTrip and not ah) and S.AVOID or 0, c end
  local best = c.vendorBest
  if ah and (ah.price < best or c.cheapAH) then best = ah.price end
  if c.oneTrip and ah then best = ah.price end
  local extra = best - (c.vprice or 0)
  -- a stop only for it: a far one when avoiding them; with one AH trip, any vendor outside your city
  if not ah and ((o.avoid and c.far) or (c.oneTrip and (c.minutes or 999) > 0)) then extra = extra + S.AVOID end
  return extra, c
end

-- "25 min", "about 25 min" when the way isn't known
local function mins(c) return c.minutes and ("~%d min"):format(c.minutes) or ("~%d min (not known)"):format(S.OTHER_CONTINENT) end
S.mins = mins

-- How old an AH price is: "10 min ago", "5 h ago", "3 days ago"
function S.ago(age)
  if not age then return "age not known" end
  if age < 3600 then return ("%d min ago"):format(math.max(1, math.floor(age / 60))) end
  if age < 172800 then return ("%d h ago"):format(math.floor(age / 3600)) end
  return ("%d days ago"):format(math.floor(age / 86400))
end

-- Both ways in one line: "Get it on the AH (1g 80c) or from Brienna Starglow, Thalanaar (Feralas) (15s, ~25 min away)"
function S.bothText(c)
  local v = c.vendor and ("from %s (%s%s)"):format(S.npcPlace(c.vendor) or "vendor unknown", money(c.vprice),
    (c.minutes or 1) > 0 and (", " .. mins(c) .. " away") or "") or nil
  local a = c.ahState == "bop" and nil or c.ah and ("on the AH (%s)"):format(money(c.ah.price)) or "on the AH (price not known)"
  if a and v then return "Get it " .. a .. " or " .. v end
  if v then return "Get it " .. v .. (c.ahState == "bop" and ": binds on pickup, never on the AH" or "") end
  return a and ("Get it " .. a) or "No vendor sells it to you"
end

-- The option lines (label, detail, right: the comparable total) and the verdict, for the Prep group and tooltips.
-- -> { lines = { { key = "ah" | "walk" | "summon", label, detail, right, pick } }, verdict, warn (the verdict is a
--   "look first" or "can't") }
function S.optionLines(c)
  local out = { lines = {} }
  local ahDetail, ahRight
  if c.ahState == "bop" then ahDetail, ahRight = "not sold on the AH (binds on pickup)", "\226\128\148"
  elseif c.ahState == "fresh" then ahDetail, ahRight = (c.ah.qty and c.ah.qty > 0 and ("%d listed, "):format(c.ah.qty) or "") .. S.ago(c.ah.age), money(c.ah.price)
  elseif c.ahState == "stale" then ahDetail, ahRight = "seen " .. S.ago(c.ah.age) .. ": check it now", money(c.ah.price) .. "?"
  elseif c.ahState == "none" then ahDetail, ahRight = ("none seen (you searched %s)"):format(S.ago(c.searched)), "\226\128\148"
  else ahDetail, ahRight = "not seen: check the AH", "?" end
  out.lines[#out.lines + 1] = { key = "ah", label = "AH", detail = ahDetail, right = ahRight, pick = c.pick == "ah" }
  if c.vendor then
    local who = npc(c.vendor) and npc(c.vendor)[1] or "?"
    local town = D().towns and D().towns[c.vendor]
    local z = npc(c.vendor) and D().zones[npc(c.vendor)[3]]
    local place = town or (z and z[1]) or "?"
    local at = npc(c.vendor) and npc(c.vendor)[4] and (" %.1f %.1f"):format(npc(c.vendor)[4], npc(c.vendor)[5]) or ""
    if c.vendorHow == "town" then
      out.lines[#out.lines + 1] = { key = "walk", label = "Vendor", detail = ("%s, %s%s"):format(who, place, at), short = ("%s, %s%s"):format(who, place, at), right = money(c.vprice), pick = c.pick == "vendor" }
    else
      out.lines[#out.lines + 1] = { key = "walk", label = "Vendor", detail = ("%s, %s: %s + %s"):format(who, place, money(c.vprice), mins(c)),
        short = ("%s: %s + %s"):format(place, money(c.vprice), mins(c)), right = money(c.walk), pick = c.pick == "vendor" and c.vendorHow == "walk" }
      if c.summonTotal then
        out.lines[#out.lines + 1] = { key = "summon", label = "Summon", detail = ("%s + warlock summon ~%s + ~%d min"):format(money(c.vprice), money(c.summonFee), S.SUMMON_MIN),
          short = ("%s + summon ~%s"):format(money(c.vprice), money(c.summonFee)),
          right = money(c.summonTotal), pick = c.pick == "vendor" and c.vendorHow == "summon" }
      end
    end
  end
  local saveMin = c.minutes and c.minutes > 0 and c.minutes or nil
  if c.pick == "ah" then
    if not c.vendor then out.verdict = "Buy it on the AH: no vendor sells it to you"
    elseif c.ah.price <= (c.vprice or 0) then out.verdict = "Buy it on the AH: cheaper than the vendor, and no trip"
    elseif c.ah.price > c.vendorBest then out.verdict = ("Buy it on the AH: %s more than the vendor with the trip, and no trip"):format(money(c.ah.price - c.vendorBest))
    elseif saveMin then out.verdict = ("Buy it on the AH: saves the %s trip for %s more"):format(mins(c), money(c.ah.price - (c.vprice or 0)))
    else out.verdict = "Buy it on the AH" end
  elseif c.pick == "vendor" then
    local where = S.npcAt(c.vendor) or "vendor unknown"
    local how = c.vendorHow == "summon" and ("%s, with a warlock summon"):format(where) or c.vendorHow == "town" and where or ("%s, a %s trip"):format(where, mins(c))
    if c.ahState == "bop" then out.verdict, out.warn = ("Only from the vendor (binds on pickup): %s"):format(how), c.far or nil
    elseif c.ahState == "fresh" and c.ah.price > c.vendorBest then out.verdict = ("Buy it from the vendor: saves %s even with the trip"):format(money(c.ah.price - c.vendorBest))
    elseif c.ah then out.verdict = ("From the vendor, your pick: %s (the AH has it for %s)"):format(how, money(c.ah.price))
    elseif c.ahState == "none" then out.verdict = ("From the vendor: none on the AH, %s"):format(how)
    elseif c.anyway then out.verdict = ("From the vendor, your pick: %s"):format(how)
    else out.verdict = ("Buy it from the vendor %s"):format(how) end
    if c.vendorHow == "town" and c.ahState ~= "bop" and c.ahState ~= "fresh" then out.verdict = "Buy it from " .. where end
  elseif c.pick == "check" then
    out.verdict, out.warn = (saveMin and ("Check the AH first: it may save the %s trip"):format(mins(c)) or "Check the AH first: no vendor sells it to you"), true
    out.short = saveMin and ("Check the AH first: may save %s"):format(mins(c)) or nil
  else
    out.verdict, out.warn = "Not on the AH and no vendor sells it to you: pick another recipe", true
  end
  return out
end

-- The patterns of a route still ahead that only a far vendor sells (binds on pickup), not learned and not yours yet:
-- { cost (S.cost) + r, st }, for the planner's summary and the guide's banner
function S.farOnlyIn(rt)
  local out = {}
  if not (rt and rt.steps and ns.plans) then return out end
  local side = rt.side or (ns.side and ns.side()) or "a"
  local home = S.home(side)
  local skillNow = ns.plans.skillNow and ns.plans.skillNow(rt.skill)
  local seen = {}
  for _, st in ipairs(rt.steps) do
    local r = ns.plans.recipe(rt.skill, st.spell)
    if r and r.item and r.item ~= 0 and not r.trained and not seen[r.item] and not (skillNow and skillNow >= st.to)
      and not ns.plans.knows(rt.skill, r.spell) and S.bop(r.item) then
      seen[r.item] = true
      local h = ns.stock and ns.stock.have(r.item)
      if not (h and (h.bags or 0) + (h.bank or 0) + (h.mail or 0) > 0) then
        local c = S.cost(r, { side = side, home = home, bop = true, summon = S.summonCost(),
          goldPer10 = tonumber((ns.settings and ns.settings() or {}).timeGold) })
        if c.farOnly then c.r, c.st = r, st; out[#out + 1] = c end
      end
    end
  end
  return out
end

return S
