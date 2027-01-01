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

return S
