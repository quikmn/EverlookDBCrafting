-- Merchant's Favor: which Waylaid Crate gives the most Favor for the least gold. Pure Lua over the data and the price
-- and stock modules, so the tests run it offline.
--
-- A Waylaid Crate lists several bundles ("20 Peacebloom", "20 Silverleaf", ...); you fill it with ONE of them, and the
-- Sealed Crate goes to your faction's Inventory Intake clerk (Marcy Baker, Three Corners; Dokimi, west of the
-- Crossroads) for Merchant's Favor and a little money. So a crate costs:
--   the crate: its auction house price (crates aren't bound), free when you have one and "count my bags as free" is on
--   + the cheapest ONE bundle: per item the cheaper of buying it (vendor, then the auction house) or crafting it with a
--     recipe one of your characters knows (the planner's craft-or-buy costing), times the count. With "count my bags
--     as free" on, what you have on your characters (Stock.lua's rules, alts unless "don't count my alts") is free.
-- Prices come from EverlookDB Auctions, else Auctionator; nothing is guessed. A crate whose Favor or a price is
-- unknown sorts last and says why. The data (Data.lua's crates): the client (bundles, level), AllTheThings (Sealed
-- Crate, turn-in quest, Favor), EG Link (money; reputation: none seen on crate turn-ins).
local _, ns = ...

local F = {}
ns.favor = F

F.TIERS = { "Apprentice", "Journeyman", "Expert", "Artisan" }
F.LIST_NAME = "Merchant's Favor"
-- each crate has its own list ("Favor: Apprentice Textiles"), so making one doesn't replace another
function F.listName(res)
  local name = res and res.c and ns.itemInfo(res.c.id)
  name = type(name) == "string" and name:gsub("^Waylaid Crate: ", "") or nil
  return name and name ~= "" and ("Favor: " .. name) or F.LIST_NAME
end
local INF = math.huge

ns.DEFAULTS.settings.favorBagsFree = false  -- materials and crates you have cost nothing
ns.DEFAULTS.settings.favorMyLevel = true    -- only crates your level can open
ns.DEFAULTS.settings.favorTier = 0          -- 0 all, else 1..4
ns.DEFAULTS.settings.favorSide = nil        -- "a" / "h"; nil: yours

ns.DEFAULTS.settings.favorGoal = 0         -- the bulk plan: how much Favor (or how many crates) to buy for; 0 none
ns.DEFAULTS.settings.favorGoalUnit = "favor" -- "favor" | "crates"
-- what the game itself said about a crate (Re-check, and Favor seen at a turn-in): crate -> { at, build, level,
-- bundles = { { id, n } }, missing = { "20 Name" } (bundle names no item matched), favor, favorAt }
ns.DEFAULTS.favorLive = {}

local function liveOf(id)
  local d = rawget(_G, "EverlookCraftDB")
  return d and d.favorLive and d.favorLive[id]
end

local cratesCache
-- every crate in the data: { id, tier, crafted, level, sealed, quest, favor (nil unknown), money (nil unknown),
-- rep (nil unknown), bundles = { { id, n } } }, with what the game said (Re-check, turn-ins) in place of the data where
-- it is safe: the level, the bundles (only when every bundle name matched an item) and the Favor seen at a turn-in.
-- c.data keeps the data's own { level, bundles, favor }; c.changes lists what the game says differently.
function F.crates()
  if cratesCache then return cratesCache end
  local out = {}
  for id, c in pairs(ns.DATA and ns.DATA.crates or {}) do
    local b = {}
    for i = 1, #c[9], 2 do b[#b + 1] = { id = c[9][i], n = c[9][i + 1] } end
    local x = { id = id, tier = c[1], crafted = c[2] == 1, level = c[3], sealed = c[4], quest = c[5],
      favor = c[6] > 0 and c[6] or nil, money = c[7] >= 0 and c[7] or nil, rep = c[8] >= 0 and c[8] or nil, bundles = b }
    x.data = { level = x.level, bundles = b, favor = x.favor }
    local live = liveOf(id)
    if live then
      x.changes, x.learned = F.diffLive(x.data, live)
      if live.level and live.level > 0 then x.level = live.level end
      if live.bundles and #live.bundles > 0 and not (live.missing and #live.missing > 0) then x.bundles = live.bundles end
      if live.favor and live.favor > 0 then x.favor = live.favor end
      x.live = live
    end
    out[#out + 1] = x
  end
  table.sort(out, function(x, y) return x.id < y.id end)
  out.byId = {}
  for _, c in ipairs(out) do out.byId[c.id] = c end
  cratesCache = out
  return out
end

function F.crate(id) return F.crates().byId[id] end

function F.tierName(c) return F.TIERS[c.tier] or "?" end

---------------------------------------------------------------------------------------------------------------------
-- What one unit costs: the cheaper of buying and crafting (a recipe one of your characters knows)

-- the recipes your characters know (any of them), as the planner's pool
local function knownPool()
  local spells = {}
  for _, c in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do
    for _, p in pairs(c.profs or {}) do
      for s, on in pairs(p.known or {}) do if on then spells[s] = true end end
    end
  end
  local pool = {}
  for _, p in ipairs(ns.professionList()) do
    local rs = ns.recipes(p.id) or {}
    for _, r in ipairs(rs) do
      if spells[r.spell] then pool[#pool + 1] = r end
    end
    for twin, spell in pairs((ns.DATA.profs[p.id] or {}).alias or {}) do
      if spells[twin] and rs.bySpell[spell] then pool[#pool + 1] = rs.bySpell[spell] end
    end
  end
  return pool
end

-- unitCost(id) -> copper or nil, how ("vendor" | "ah" | "craft"), the recipe when crafted
function F.unitCoster()
  local cost = ns.planner.costing(knownPool(), function(id)
    local p = ns.prices.unit(id)
    return { e = p or INF, gold = p or INF, est = p == nil }
  end, function(r) return (ns.matsOf(r)) end)
  return function(id)
    local x = cost(id)
    if not x or x.e == INF then return nil end
    if x.via then return x.e, "craft", x.via end
    local _, how = ns.prices.unit(id)
    return x.e, how
  end
end

---------------------------------------------------------------------------------------------------------------------
-- One crate: the cost of each bundle, the cheapest, and the gold per Favor

local function have(id) return ns.stock.usable(id) end

-- o = { bagsFree, unit (a unitCoster) }. Returns
--   { c, crate = { cost, how ("ah" | "owned"), have }, options = { { id, n, unit, how, via, have, buy, cost } } (cheapest
--     first, unpriced last), best (options[1] when priced), total, perFavor, perRep, why (nil when ranked) }
function F.evaluate(c, o)
  o = o or {}
  local unit = o.unit or F.unitCoster()
  local free = o.bagsFree
  local res = { c = c, options = {} }
  for _, b in ipairs(c.bundles) do
    local u, how, via = unit(b.id)
    local h = math.min(have(b.id), b.n)
    local buy = free and (b.n - h) or b.n
    local opt = { id = b.id, n = b.n, unit = u, how = how, via = via, have = h, buy = buy }
    if buy == 0 then opt.cost = 0 elseif u then opt.cost = u * buy end
    res.options[#res.options + 1] = opt
  end
  table.sort(res.options, function(x, y)
    if (x.cost ~= nil) ~= (y.cost ~= nil) then return x.cost ~= nil end
    if x.cost and x.cost ~= y.cost then return x.cost < y.cost end
    return x.id < y.id
  end)
  res.best = res.options[1] and res.options[1].cost and res.options[1] or nil
  -- the crate itself
  local hc = have(c.id)
  local ah = ns.prices.ah(c.id)
  if free and hc > 0 then res.crate = { cost = 0, how = "owned", have = hc }
  elseif ah then res.crate = { cost = ah, how = "ah", have = hc }
  elseif hc > 0 then res.crate = { cost = 0, how = "owned", have = hc }  -- yours, and no price to count it at
  else res.crate = { have = 0 } end
  if not c.favor then
    res.why = ("its Merchant's Favor isn't known yet (%s crates)"):format(F.tierName(c))
  elseif not res.best then
    res.why = "no price for any bundle"
  elseif not res.crate.cost then
    res.why = "the crate isn't on the auction house (it drops from monsters level 10 and up)"
  end
  if res.best and res.crate.cost then
    res.total = res.best.cost + res.crate.cost
    if c.favor then res.perFavor = res.total / c.favor end
    if c.rep and c.rep > 0 then res.perRep = res.total / c.rep end
  end
  return res
end

-- Every crate that passes the filters, ranked by gold per Favor; the ones that can't be ranked last, saying why.
-- o = { bagsFree, level (nil: any), tier (0/nil: all) }
function F.rank(o)
  o = o or {}
  local unit = F.unitCoster()
  local out = {}
  for _, c in ipairs(F.crates()) do
    if (not o.level or c.level <= o.level) and (not o.tier or o.tier == 0 or c.tier == o.tier) then
      out[#out + 1] = F.evaluate(c, { bagsFree = o.bagsFree, unit = unit })
    end
  end
  -- o.sort: "per" (gold per Favor, the default) or "total" (the cheapest crate plus fill, for a little Favor fast)
  local key = o.sort == "total" and "total" or "perFavor"
  table.sort(out, function(x, y)
    if (x.perFavor ~= nil) ~= (y.perFavor ~= nil) then return x.perFavor ~= nil end
    if x[key] and x[key] ~= y[key] then return x[key] < y[key] end
    if x.perFavor and x.perFavor ~= y.perFavor then return x.perFavor < y.perFavor end
    if x.c.tier ~= y.c.tier then return x.c.tier < y.c.tier end
    return x.c.id < y.c.id
  end)
  return out
end

-- the ranking with the saved filters
function F.current()
  local s = ns.settings()
  local level = s.favorMyLevel and (ns.plain(ns.try(UnitLevel, "player")) or nil) or nil
  return F.rank({ bagsFree = s.favorBagsFree, level = level, tier = s.favorTier, sort = s.favorSort })
end

function F.side() return ns.settings().favorSide or ns.side() end

-- the turn-in NPC of a side
function F.npc(side)
  local t = ns.DATA and ns.DATA.trade
  return t and t.npc[side or F.side()]
end

---------------------------------------------------------------------------------------------------------------------
-- Words

-- "20 Peacebloom"
function F.optionName(opt) return ("%d %s"):format(opt.n, (ns.itemInfo(opt.id))) end

-- how an option is paid: "auction house", "vendor", "craft: Bolt of Linen Cloth", "you have them"
function F.howText(opt)
  if opt.buy == 0 then return "you have them" end
  if opt.how == "craft" then return "craft: " .. opt.via.name end
  if opt.how == "vendor" then return "vendor" end
  if opt.how == "ah" then return "auction house" end
  return "no price"
end

-- "~1s 20c per Favor" or the reason it can't be ranked
function F.perFavorText(res, plainText)
  if res.perFavor then return "~" .. ns.money(res.perFavor, plainText) .. " per Favor" end
  return nil
end

---------------------------------------------------------------------------------------------------------------------
-- What to do with the cheapest bundle: what to buy (the crate when it is on the auction house, the bundle's items, or
-- the materials of the recipe that crafts it) and what to craft

-- { { itemID, count } } for the auction house (vendor goods left out), minus what you already have on your characters
-- (whatever "count my bags as free" says: that switch is about the ranking, a shopping list never buys what you have)
function F.shoppingItems(res)
  local items, add = {}, {}
  local function put(id, n)
    if n <= 0 then return end
    if add[id] then add[id][2] = add[id][2] + n return end
    add[id] = { id, n }
    items[#items + 1] = add[id]
  end
  -- no priced fill: nothing to shop for (a crate on its own fills nothing)
  local b = res.best
  if not b then return items end
  if res.crate and res.crate.how == "ah" and (res.crate.have or 0) == 0 then put(res.c.id, 1) end
  local short = b.n - math.min(have(b.id), b.n)
  if short > 0 then
    if b.how == "craft" then
      local crafts = math.ceil(short / (b.via.yield or 1) - 1e-6)
      for _, m in ipairs((ns.matsOf(b.via))) do
        if ns.prices.where(m[1]) ~= "vendor" then
          local need = crafts * m[2]
          put(m[1], need - math.min(have(m[1]), need))
        end
      end
    elseif b.how == "ah" then
      put(b.id, short)
    end
  end
  return items
end

function F.craftNeed(res)
  local b = res.best
  if not b or b.how ~= "craft" or b.buy <= 0 then return nil end
  return b.via, math.ceil(b.buy / (b.via.yield or 1) - 1e-6)
end

function F.addToList(res)
  local r, n = F.craftNeed(res)
  if not r then return false, "the cheapest bundle is bought, not crafted." end
  ns.craftList.add(r.spell, n)
  return true, ns.craftList.addedText(r, n)
end

function F.auctionsCanShop()
  local api = rawget(_G, "EverlookDBAuctionsAPI")
  return api ~= nil and (api.version or 0) >= 2 and type(api.addShoppingList) == "function"
end

-- Put items ({ { itemID, count } }) on EverlookDB Auctions' shopping list listName. true and a message, false and
-- why, or nil, "loading" (it tries again by itself in a moment and says how it went).
function F.sendList(listName, items, retry, info)
  local api = rawget(_G, "EverlookDBAuctionsAPI")
  if not F.auctionsCanShop() then return false, "EverlookDB Auctions (version with shopping lists) isn't installed." end
  local ok, done, why = pcall(api.addShoppingList, listName, items, info)
  if not ok then return false, "EverlookDB Auctions refused the list." end
  if done then return true, ns.shoppingSaid(#items, listName) end
  -- the game hasn't loaded every item's name yet (a crate you've never had): ask for them and try again shortly
  if why == "loading" and (retry or 0) < 5 and C_Timer and C_Timer.After then
    for _, it in ipairs(items) do
      if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, it[1]) end
    end
    C_Timer.After(1, function()
      local ok2, msg = F.sendList(listName, items, (retry or 0) + 1, info)
      if ok2 ~= nil then ns.print(ok2 and msg or ("couldn't make the list: " .. tostring(msg))) end
    end)
    return nil, "loading"
  end
  if why == "loading" then return false, "the game hasn't loaded some item names yet; try again in a moment." end
  return false, tostring(why or "unknown reason")
end

-- Send what to buy for a crate to EverlookDB Auctions' shopping list "Favor: <crate>". true, or false and why.
function F.sendToAuctions(res)
  if not F.auctionsCanShop() then return false, "EverlookDB Auctions (version with shopping lists) isn't installed." end
  if not res then return false, "pick a crate first." end
  local items = F.shoppingItems(res)
  if #items == 0 then return false, "nothing to buy at the auction house for this crate." end
  local crate = F.listName(res):gsub("^Favor: ", "")
  return F.sendList(F.listName(res), items, nil, { source = "EverlookDB Crafting \194\183 Merchant's Favor",
    why = ("Merchant's Favor: %s crate for %s, materials to buy"):format(crate, (UnitName and UnitName("player")) or "you") })
end

---------------------------------------------------------------------------------------------------------------------
-- Bulk: the cheapest mix of crates for a Favor goal (or a number of crates). Greedy: each next crate is the one whose
-- next copy costs the least per Favor, given what is left: your own crates and materials are used first, an auction
-- house item can't be bought more often than the auction house has it up (EverlookDB Auctions' count, when known),
-- and materials two crates share are counted once. Prices are each item's lowest price: deeper auctions can cost more.

-- how many of an item are up on the auction house (EverlookDB Auctions), nil when unknown
function F.ahQty(id)
  local s = ns.settings()
  local api = rawget(_G, "EverlookDBAuctionsAPI")
  if not (s.useAuctions and api and (api.version or 0) >= 1) then return nil end
  local _, _, qty = ns.try(api.price, id)
  qty = ns.plain(qty)
  return type(qty) == "number" and qty or nil
end

F.PLAN_MAX = 400 -- crates at most in one plan

-- rows: a ranking (F.rank / F.current: the filters already applied). goal: a number. o = { unit = "favor" | "crates",
-- bagsFree, have(id), qty(id), hired (the "You're Hired!" step from ns.writs.steps(), when not done), labelDone }.
-- "You're Hired!" (once per character, after the Shipping Label) pays 25 Merchant's Favor for 3 more stocked crates:
-- the plan counts it once it has that many (one more while the Shipping Label isn't done: the first crate brings it).
-- Returns { crates, favor, gold, short (why the goal wasn't reached), hired (the step, once counted), picks = { { c, n,
-- favor, gold, fills = { { id, n, count } } } } (most first), buy = { { id, n } } (the auction house), vendor = { { id,
-- n } }, crafts = { { recipe, n } } }
-- The time a crate takes you: buying it and its bundle, filling it and handing it in (F.CRATE_SECONDS), and the crafts
-- when its bundle is crafted (each craft's cast, Plans.castTime). The plan counts it at what your time is worth
-- (o.perSecond copper a second, else the "value my time" setting, gold per 10 minutes), so a crate that takes 4 long
-- crafts for 10 Favor can lose to one that fills from the auction house for 40. F.FAST: time before gold (the
-- fewest-hours mix).
F.CRATE_SECONDS, F.FAST = 20, 10000
function F.fillSeconds(opt, buy)
  if opt.how ~= "craft" or not opt.via or (buy or 0) <= 0 then return 0 end
  local crafts = math.ceil(buy / (opt.via.yield or 1) - 1e-6)
  return crafts * (ns.plans.castTime(opt.via.spell) or 3)
end
function F.perSecond()
  local s = ns.settings and ns.settings() or {}
  return (tonumber(s.timeGold) or 0) * 10000 / 600
end

function F.plan(rows, goal, o)
  o = o or {}
  local perSec = o.perSecond or F.perSecond()
  local byCrates = o.unit == "crates"
  local haveRaw, qtyRaw = o.have or have, o.qty or F.ahQty
  local haveMemo, qtyMemo = {}, {}
  local function haveOf(id)
    if haveMemo[id] == nil then haveMemo[id] = haveRaw(id) or 0 end
    return haveMemo[id]
  end
  local function qtyOf(id)
    if qtyMemo[id] == nil then qtyMemo[id] = qtyRaw(id) or false end
    return qtyMemo[id] or nil
  end
  local free = o.bagsFree
  local usedOwn, usedAH = {}, {}
  local function ownLeft(id) return math.max(0, haveOf(id) - (usedOwn[id] or 0)) end
  local function ahLeft(id)
    local q = qtyOf(id)
    if not q then return math.huge end
    return math.max(0, q - (usedAH[id] or 0))
  end
  local plan = { crates = 0, favor = 0, gold = 0, seconds = 0, picks = {}, buy = {}, vendor = {}, crafts = {} }
  local pickOf, buyIdx, vendIdx, craftIdx = {}, {}, {}, {}
  local function add(list, idx, id, n)
    if n <= 0 then return end
    if idx[id] then idx[id][2] = idx[id][2] + n return end
    idx[id] = { id, n }
    list[#list + 1] = idx[id]
  end
  -- the cheapest way to fill one more of this crate now: cost, the option, what is taken from your own stock
  local function fillCost(opt)
    -- yours with no price on the auction house now (you bought the last ones): it still fills the crate
    if not opt.unit then
      if ownLeft(opt.id) >= opt.n then return 0, opt.n, 0 end
      return nil
    end
    local own = math.min(opt.n, ownLeft(opt.id))
    local buy = opt.n - own
    if buy > 0 and opt.how == "ah" and ahLeft(opt.id) < buy then return nil end
    return (free and 0 or opt.unit) * own + opt.unit * buy, own, buy
  end
  local function nextOf(res)
    local c = res.c
    local crateCost, crateOwn
    if ownLeft(c.id) > 0 then
      crateCost, crateOwn = free and 0 or (res.crate.cost and res.crate.how == "ah" and res.crate.cost or 0), true
    elseif res.crate.how == "ah" and res.crate.cost and ahLeft(c.id) >= 1 then
      crateCost = res.crate.cost
    elseif res.crate.how == "owned" then
      local ah = ns.prices.ah(c.id)
      if ah and ahLeft(c.id) >= 1 then crateCost = ah end
    end
    if not crateCost then return nil end
    local best
    for _, opt in ipairs(res.options) do
      local cost, own, buy = fillCost(opt)
      if cost then
        local secs = F.fillSeconds(opt, buy)
        local worth = cost + secs * perSec
        if not best or worth < best.worth then best = { opt = opt, cost = cost, own = own, buy = buy, secs = secs, worth = worth } end
      end
    end
    if not best then return nil end
    return { res = res, cost = crateCost + best.cost, secs = F.CRATE_SECONDS + best.secs, crateOwn = crateOwn,
      crateCost = crateCost, fill = best }
  end
  local cands = {}
  for _, res in ipairs(rows or {}) do
    if res.c.favor and res.c.favor > 0 and (res.perFavor or haveOf(res.c.id) > 0) then cands[#cands + 1] = res end
  end
  goal = math.floor(tonumber(goal) or 0)
  if goal <= 0 then return plan end
  while (byCrates and plan.crates or plan.favor) < goal and plan.crates < F.PLAN_MAX do
    local best, bestKey
    for _, res in ipairs(cands) do
      local x = nextOf(res)
      if x then
        local worth = x.cost + x.secs * perSec
        local key = byCrates and worth or worth / res.c.favor
        if not bestKey or key < bestKey - 1e-9 or (math.abs(key - bestKey) <= 1e-9 and res.c.favor > best.res.c.favor) then
          best, bestKey = x, key
        end
      end
    end
    if not best then
      plan.short = "the auction house has no more of the crates or bundles (as far as the last scan saw)"
      break
    end
    local c, f = best.res.c, best.fill
    -- take it
    if best.crateOwn then usedOwn[c.id] = (usedOwn[c.id] or 0) + 1
    else usedAH[c.id] = (usedAH[c.id] or 0) + 1; add(plan.buy, buyIdx, c.id, 1) end
    local opt = f.opt
    usedOwn[opt.id] = (usedOwn[opt.id] or 0) + f.own
    if f.buy > 0 then
      if opt.how == "ah" then
        usedAH[opt.id] = (usedAH[opt.id] or 0) + f.buy
        add(plan.buy, buyIdx, opt.id, f.buy)
      elseif opt.how == "vendor" then
        add(plan.vendor, vendIdx, opt.id, f.buy)
      elseif opt.how == "craft" and opt.via then
        local r = opt.via
        local crafts = math.ceil(f.buy / (r.yield or 1) - 1e-6)
        if craftIdx[r.spell] then craftIdx[r.spell][2] = craftIdx[r.spell][2] + crafts
        else craftIdx[r.spell] = { r, crafts }; plan.crafts[#plan.crafts + 1] = craftIdx[r.spell] end
        for _, m in ipairs((ns.matsOf(r))) do
          local need = crafts * m[2]
          local own = math.min(need, ownLeft(m[1]))
          usedOwn[m[1]] = (usedOwn[m[1]] or 0) + own
          if ns.prices.where(m[1]) == "vendor" then add(plan.vendor, vendIdx, m[1], need - own)
          else usedAH[m[1]] = (usedAH[m[1]] or 0) + (need - own); add(plan.buy, buyIdx, m[1], need - own) end
        end
      end
    end
    local p = pickOf[c.id]
    if not p then
      p = { c = c, n = 0, favor = 0, gold = 0, fills = {}, fillIdx = {} }
      pickOf[c.id] = p
      plan.picks[#plan.picks + 1] = p
    end
    p.n, p.favor, p.gold = p.n + 1, p.favor + c.favor, p.gold + best.cost
    if p.fillIdx[opt.id] then p.fillIdx[opt.id].count = p.fillIdx[opt.id].count + 1
    else p.fillIdx[opt.id] = { id = opt.id, n = opt.n, count = 1 }; p.fills[#p.fills + 1] = p.fillIdx[opt.id] end
    plan.crates, plan.favor, plan.gold = plan.crates + 1, plan.favor + c.favor, plan.gold + best.cost
    plan.seconds = plan.seconds + best.secs
    local h = o.hired
    if h and not h.done and not plan.hired and plan.crates >= (h.crates or 3) + (o.labelDone == false and 1 or 0) then
      plan.hired, plan.favor = h, plan.favor + (h.favor or 0)
    end
  end
  if not plan.short and plan.crates >= F.PLAN_MAX and (byCrates and plan.crates or plan.favor) < goal then
    plan.short = ("stopped at %d crates"):format(F.PLAN_MAX)
  end
  if not plan.short and #cands == 0 then plan.short = "no crate has a price yet" end
  table.sort(plan.picks, function(x, y) if x.n ~= y.n then return x.n > y.n end return x.c.id < y.c.id end)
  for _, p in ipairs(plan.picks) do p.fillIdx = nil end
  return plan
end

-- the plan for the saved goal and filters (nil when no goal is set)
function F.currentPlan(rows)
  local s = ns.settings()
  if (tonumber(s.favorGoal) or 0) <= 0 then return nil end
  local hired
  for _, x in ipairs(ns.writs and ns.writs.steps(F.side()) or {}) do if x.key == "hired" then hired = x end end
  local labelDone = ns.writs and (ns.writs.labelDone(F.side()))
  return F.plan(rows or F.current(), s.favorGoal, { unit = s.favorGoalUnit, bagsFree = s.favorBagsFree, hired = hired,
    labelDone = labelDone })
end

F.PLAN_LIST = "Favor: bulk"

-- send the plan's auction house items to EverlookDB Auctions in one list
function F.sendPlan(plan)
  if not plan or plan.crates == 0 then return false, "set a Favor goal first (and scan the auction house for prices)." end
  if #plan.buy == 0 then return false, "nothing to buy at the auction house: you have it all, or it comes from a vendor." end
  return F.sendList(F.PLAN_LIST, plan.buy, nil, { source = "EverlookDB Crafting \194\183 Merchant's Favor",
    why = ("Merchant's Favor: %d crates for %s, materials to buy"):format(plan.crates, (UnitName and UnitName("player")) or "you") })
end

---------------------------------------------------------------------------------------------------------------------
-- Re-check: what the game itself says about each crate now (its required level, and the bundles its "Use:" text
-- lists), against the data, plus the Merchant's Favor a turn-in really paid. The game's word wins where it is safe.

-- "- 20 Peacebloom" lines of a crate's text -> { { n, name } }
function F.parseBundles(text)
  local out = {}
  if type(text) ~= "string" then return out end
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
  for line in text:gmatch("[^\r\n]+") do
    local n, name = line:match("^%s*%-%s*(%d+)%s+(.-)%s*%.?$")
    if n and name ~= "" then out[#out + 1] = { n = tonumber(n), name = name } end
  end
  return out
end

-- What the game says differently from the data. d = the data's { level, bundles, favor }; live = a favorLive entry;
-- nameOf(id) -> a name. Returns changes (the game differs) and learned (the data didn't know), lists of short texts.
function F.diffLive(d, live, nameOf)
  nameOf = nameOf or function(id) return (ns.itemInfo(id)) end
  local changes, learned = {}, {}
  if live.level and live.level > 0 and d.level and live.level ~= d.level then
    changes[#changes + 1] = ("level %d (was %d)"):format(live.level, d.level)
  end
  if live.bundles and (#live.bundles > 0 or (live.missing and #live.missing > 0)) then
    local was = {}
    for _, b in ipairs(d.bundles or {}) do was[b.id] = b.n end
    local seen = {}
    for _, b in ipairs(live.bundles) do
      seen[b.id] = true
      if not was[b.id] then changes[#changes + 1] = ("new bundle %d %s"):format(b.n, nameOf(b.id))
      elseif was[b.id] ~= b.n then changes[#changes + 1] = ("%s %d (was %d)"):format(nameOf(b.id), b.n, was[b.id]) end
    end
    for _, m in ipairs(live.missing or {}) do changes[#changes + 1] = "new bundle " .. m end
    -- a bundle the game no longer lists (only certain when every name it lists was matched)
    if not (live.missing and #live.missing > 0) then
      for _, b in ipairs(d.bundles or {}) do
        if not seen[b.id] then changes[#changes + 1] = ("no more %d %s"):format(b.n, nameOf(b.id)) end
      end
    end
  end
  if live.favor and live.favor > 0 then
    if d.favor and d.favor ~= live.favor then changes[#changes + 1] = ("Favor %d (was %d)"):format(live.favor, d.favor)
    elseif not d.favor then learned[#learned + 1] = ("Favor %d, seen at a turn-in"):format(live.favor) end
  end
  return changes, learned
end

-- item name -> id, from the data's items and the crates' bundles (as the game names them)
local nameIndex
local function idByName(name)
  if not nameIndex then
    nameIndex = {}
    for id, it in pairs(ns.DATA and ns.DATA.items or {}) do
      if it[1] and (not nameIndex[it[1]] or id < nameIndex[it[1]]) then nameIndex[it[1]] = id end
    end
  end
  local id = nameIndex[name]
  if id then return id end
  for _, c in pairs(ns.DATA and ns.DATA.crates or {}) do
    for i = 1, #c[9], 2 do if ns.itemInfo(c[9][i]) == name then return c[9][i] end end
  end
  -- an item the game has cached
  local ok, iid = pcall(function() return (C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant)(name) end)
  if ok and type(iid) == "number" then return iid end
  return nil
end
F.idByName = idByName

-- Turn what the game said about one crate (its required level, the text listing its bundles) into a favorLive entry,
-- keeping a Favor seen at a turn-in. Returns the entry, or nil when the text lists no bundle (not loaded yet).
function F.applyRead(id, level, text, build)
  local parsed = F.parseBundles(text)
  if #parsed == 0 then return nil end
  local d = ns.db()
  d.favorLive = d.favorLive or {}
  local e = d.favorLive[id] or {}
  e.at, e.build = time and time() or 0, build
  e.level = tonumber(level) and tonumber(level) > 0 and tonumber(level) or nil
  e.bundles, e.missing = {}, nil
  for _, p in ipairs(parsed) do
    local iid = idByName(p.name)
    if iid then e.bundles[#e.bundles + 1] = { id = iid, n = p.n }
    else e.missing = e.missing or {}; e.missing[#e.missing + 1] = p.n .. " " .. p.name end
  end
  d.favorLive[id] = e
  return e
end

-- Merchant's Favor seen at a turn-in of quest: every crate that quest takes pays that much
function F.noteTurnIn(quest, favor)
  if not quest or not favor or favor <= 0 or favor > 1000 then return false end
  local d = ns.db()
  d.favorLive = d.favorLive or {}
  local any = false
  for id, c in pairs(ns.DATA and ns.DATA.crates or {}) do
    if c[5] == quest then
      d.favorLive[id] = d.favorLive[id] or {}
      d.favorLive[id].favor, d.favorLive[id].favorAt = favor, time and time() or 0
      any = true
    end
  end
  if any then F.reset() end
  return any
end

-- the Merchant's Favor you have
function F.favorHave()
  local cur = ns.DATA and ns.DATA.trade and ns.DATA.trade.currency or 3402
  local info = ns.try(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, cur)
  info = ns.plain(info)
  return type(info) == "table" and ns.plain(info.quantity) or nil
end

function F.clientBuild()
  local v, b = ns.try(GetBuildInfo)
  v, b = ns.plain(v), ns.plain(b)
  return v and b and (v .. "." .. b) or nil
end

-- the game's words about one crate now: its required level and the text that lists its bundles (nil while loading)
function F.readLive(id)
  local level = select(5, ns.try(C_Item and C_Item.GetItemInfo or GetItemInfo, id))
  if level == nil then level = select(5, ns.try(GetItemInfo, id)) end
  level = ns.plain(level)
  local _, spell = ns.try(C_Item and C_Item.GetItemSpell or GetItemSpell, id)
  spell = ns.plain(spell)
  local text
  if spell then
    if C_Spell and C_Spell.RequestLoadSpellData then ns.try(C_Spell.RequestLoadSpellData, spell) end
    text = ns.plain(ns.try(C_Spell and C_Spell.GetSpellDescription or GetSpellDescription, spell))
  end
  -- else the item's tooltip lines
  if #F.parseBundles(text) == 0 and C_TooltipInfo and C_TooltipInfo.GetItemByID then
    local data = ns.plain(ns.try(C_TooltipInfo.GetItemByID, id))
    if type(data) == "table" and type(data.lines) == "table" then
      local t = {}
      for _, l in ipairs(data.lines) do if type(l.leftText) == "string" then t[#t + 1] = l.leftText end end
      text = table.concat(t, "\n")
    end
  end
  if level == nil or #F.parseBundles(text) == 0 then return nil end
  return level, text
end

-- Re-check every crate against the game. Items load in the background (the first ask often has nothing), so it asks
-- for all of them, then reads them every half second for up to ten seconds. done(summary) when finished.
-- summary = { checked, total, changed = { { c, changes } }, unread = { id }, favor, build, newest, oldest }
F.RECHECK_TRIES = 20
function F.recheck(done)
  if F.checking then return false end
  F.checking = true
  local ids = {}
  for id in pairs(ns.DATA and ns.DATA.crates or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    if Item and Item.CreateFromItemID then
      local ok, it = pcall(Item.CreateFromItemID, Item, id)
      if ok and it and it.ContinueOnItemLoad then pcall(it.ContinueOnItemLoad, it, function() end) end
    end
    if C_Item and C_Item.RequestLoadItemDataByID then ns.try(C_Item.RequestLoadItemDataByID, id) end
  end
  local build = F.clientBuild()
  local left, tries = {}, 0
  for _, id in ipairs(ids) do left[id] = true end
  local function finish()
    F.checking = false
    F.reset()
    local sum = { checked = 0, total = #ids, changed = {}, unread = {}, favor = F.favorHave(), build = build }
    for _, id in ipairs(ids) do
      if left[id] then sum.unread[#sum.unread + 1] = id else sum.checked = sum.checked + 1 end
    end
    local priceIds = {}
    for _, c in ipairs(F.crates()) do
      if not left[c.id] and c.changes and #c.changes > 0 then sum.changed[#sum.changed + 1] = { c = c, changes = c.changes } end
      priceIds[#priceIds + 1] = c.id
      for _, b in ipairs(c.bundles) do priceIds[#priceIds + 1] = b.id end
    end
    sum.newest, sum.oldest = ns.prices.ages(priceIds)
    local d = ns.db()
    d.favorCheck = { at = time and time() or 0, build = build, checked = sum.checked, changed = #sum.changed, total = #ids }
    if done then done(sum) end
  end
  local function pass()
    tries = tries + 1
    for id in pairs(left) do
      local level, text = F.readLive(id)
      if level then F.applyRead(id, level, text, build); left[id] = nil end
    end
    if next(left) == nil or tries >= F.RECHECK_TRIES or not (C_Timer and C_Timer.After) then finish()
    else C_Timer.After(0.5, pass) end
  end
  pass()
  return true
end

-- one line for chat about a re-check
function F.recheckText(sum)
  local parts = {}
  if #sum.changed == 0 then
    parts[#parts + 1] = ("%d of %d crates match the game%s."):format(sum.checked, sum.total, sum.build and (" (" .. sum.build .. ")") or "")
  else
    local names = {}
    for _, x in ipairs(sum.changed) do
      names[#names + 1] = (ns.itemInfo(x.c.id)):gsub("^Waylaid Crate: ", "") .. ": " .. table.concat(x.changes, ", ")
    end
    parts[#parts + 1] = ("%d crate%s changed in game, using the game's values: %s."):format(#sum.changed,
      #sum.changed == 1 and "" or "s", table.concat(names, "; "))
  end
  if #sum.unread > 0 then parts[#parts + 1] = ("%d couldn't be read yet (try again in a moment)."):format(#sum.unread) end
  if sum.favor then parts[#parts + 1] = ("You have %d Merchant's Favor."):format(sum.favor) end
  if sum.oldest then
    parts[#parts + 1] = ("Prices are %s to %s old; searching the shopping list in EverlookDB Auctions updates them."):format(
      ns.prices.ageText(sum.newest), ns.prices.ageText(sum.oldest))
  end
  return table.concat(parts, " ")
end

-- Favor a turn-in paid: the currency's change right around the turn-in of a crate quest
do
  local last, lastChange, pending
  local function now() return ns.plain(ns.try(GetTime)) or 0 end
  local function isCrateQuest(q)
    for _, c in pairs(ns.DATA and ns.DATA.crates or {}) do if c[5] == q then return true end end
    return false
  end
  ns.on("PLAYER_LOGIN", function() last = F.favorHave() end)
  ns.on("CURRENCY_DISPLAY_UPDATE", function(_, cur)
    local id = ns.DATA and ns.DATA.trade and ns.DATA.trade.currency or 3402
    if cur ~= nil and cur ~= id then return end
    local q = F.favorHave()
    if not q then return end
    if last and q > last then
      lastChange = { delta = q - last, at = now() }
      if pending and now() - pending.at <= 3 then
        if F.noteTurnIn(pending.quest, q - last) then F.onLive() end
        pending, lastChange = nil, nil
      end
    end
    last = q
  end)
  ns.on("QUEST_TURNED_IN", function(_, quest)
    if not isCrateQuest(quest) then return end
    if lastChange and now() - lastChange.at <= 1.5 then
      if F.noteTurnIn(quest, lastChange.delta) then F.onLive() end
      lastChange = nil
    else
      pending = { quest = quest, at = now() }
    end
  end)
end

-- the window repaints itself (FavorWindow.lua)
function F.onLive() end

---------------------------------------------------------------------------------------------------------------------
-- The tooltip line on a crate: "Merchant's Favor  5, ~1s 20c per Favor" (worked out at most once a second)

local tipCache, tipAt = {}, nil
function F.tipInfo(id)
  local c = F.crate(id)
  if not c then return nil end
  local now = ns.plain(ns.try(GetTime)) or 0
  if not tipAt or now - tipAt >= 1 then tipCache, tipAt = {}, now end
  if tipCache[id] == nil then
    tipCache[id] = F.evaluate(c, { bagsFree = ns.settings().favorBagsFree })
  end
  return tipCache[id]
end

function F.tipLines(t, id)
  if ns.settings().tipFavor == false then return end
  local res = F.tipInfo(id)
  if not res then return end
  local c = res.c
  -- money only ever alone in the right-hand column (the shared tooltip layout lines up its coins)
  local Tip = LibStub and LibStub("EverlookTooltip-1", true)
  local function money(c, approx)
    if Tip then return Tip.Money(c, approx and { approx = true } or nil) end
    return (approx and "~" or "") .. ns.money(c)
  end
  t:Line("Merchant's Favor", c.favor and tostring(c.favor) or "unknown", { note = F.tierName(c) .. (c.crafted and ", crafted" or ", gathered") })
  if res.perFavor then t:Detail("Gold per Favor", money(res.perFavor, true), { always = true }) end
  if res.best then t:Detail("Cheapest fill", money(res.best.cost), { note = F.optionName(res.best) }) end
  if res.why then t:Detail("No gold per Favor", res.why) end
end
ns.DEFAULTS.settings.tipFavor = true

function F.reset() cratesCache = nil end
