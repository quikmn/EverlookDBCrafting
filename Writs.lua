-- Craftsman's Writs: reputation with your side's trade-logistics faction (Azeroth Commerce Authority for the
-- Alliance, Durotar Supply and Logistics for the Horde) for the least gold. Pure Lua over the data and the price and
-- stock modules, so the tests run it offline.
--
-- A Sealed Journeyman's, Expert's or Artisan's Writ drops from monsters all over the world and opens into a random
-- Craftsman's Writ of that rank. Each writ starts a daily quest: bring the writ and one crafted item (you don't need
-- the profession) to a customer somewhere in the world. Writs aren't bound, so they are on the auction house. One
-- writ costs:
--   the writ: its auction house price, nothing when you have it
--   + the item it asks for: the cheaper of buying it (vendor, then the auction house) or crafting it with a recipe one
--     of your characters knows (Merchant's Favor's craft-or-buy costing); nothing for the ones you have.
-- Each writ's quest can be done once a day (the game says which you've done today). The plan is the cheapest mix of
-- writs per reputation for your goal, no more of a writ than the auction house has up, each writ once per day.
-- Prices come from EverlookDB Auctions, else Auctionator; nothing is guessed. A writ whose customer isn't known stays
-- out of the plan and says so. The data (Data.lua's writs): AllTheThings (quest, rank, item, customer and spot),
-- the Blizzard API (reputation), EG Link (customers AllTheThings lacks, reputation seen at a turn-in).
local _, ns = ...

local W = {}
ns.writs = W

W.TIERS = { [2] = "Journeyman", [3] = "Expert", [4] = "Artisan" }
W.SEALED_NAMES = { [2] = "Sealed Journeyman's Writ", [3] = "Sealed Expert's Writ", [4] = "Sealed Artisan's Writ" }
-- where each standing starts (1 Hated .. 8 Exalted), in reputation counted from Neutral 0
W.STARTS = { -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000 }
W.STANDINGS = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
W.MAX = 42999
W.PLAN_MAX = 400 -- writs at most in one plan
W.PLAN_LIST = "Writs: plan"
W.LABEL_REP = 2000

ns.DEFAULTS.settings.writTarget = 8 -- the standing to reach (5 Friendly .. 8 Exalted)
ns.DEFAULTS.settings.writGain = 0   -- or this much more reputation (0: the standing)
ns.DEFAULTS.settings.writDays = 0   -- plan within this many days (0: any)
ns.DEFAULTS.settings.writTier = 0   -- 0 all, else 2..4
ns.DEFAULTS.settings.writMode = "today" -- the list: "today" (hand in), "plan", "all"
ns.DEFAULTS.settings.writSide = nil -- "a" / "h"; nil: yours

local try, plain = ns.try, ns.plain

local cache
-- every writ in the data: { id (the writ item), quest, tier, skill, rep (nil unknown), seen (a player's turn-in showed
-- the reputation), item, n, npc (nil: an object or unknown), who (nil unknown), map, x, y (nil: no spot), side ("n",
-- "a", "h"), object, disputed, pouch }
function W.all()
  if cache then return cache end
  local out = {}
  for id, d in pairs(ns.DATA and ns.DATA.writs or {}) do
    out[#out + 1] = { id = id, quest = d[1], tier = d[2], skill = d[3], rep = d[4] >= 0 and d[4] or nil, seen = d[5] == 1,
      item = d[6], n = d[7], npc = d[8] ~= 0 and d[8] or nil, who = d[9] ~= "" and d[9] or nil,
      map = d[10] ~= 0 and d[10] or nil, x = d[10] ~= 0 and d[11] or nil, y = d[10] ~= 0 and d[12] or nil,
      side = d[13], object = d[14]:find("o", 1, true) ~= nil, disputed = d[14]:find("d", 1, true) ~= nil,
      pouch = d[14]:find("p", 1, true) ~= nil }
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  out.byId, out.byQuest = {}, {}
  for _, w in ipairs(out) do out.byId[w.id], out.byQuest[w.quest] = w, w end
  cache = out
  return out
end

function W.get(id) return W.all().byId[id] end
function W.byQuest(q) return W.all().byQuest[q] end
function W.reset() cache = nil end

function W.side() return ns.settings().writSide or ns.side() end
function W.forSide(w, side) return w.side == "n" or w.side == (side or W.side()) end
function W.faction(side)
  local t = ns.DATA and ns.DATA.trade
  return t and t.faction[side or W.side()]
end
function W.factionName(side)
  local id = W.faction(side)
  return id and ns.DATA.factions and ns.DATA.factions[id] or (side or W.side()) == "h" and "Durotar Supply and Logistics"
    or "Azeroth Commerce Authority"
end
function W.tierName(w) return W.TIERS[w.tier] or "?" end

---------------------------------------------------------------------------------------------------------------------
-- The game: what you've done today, your standing, what you have

-- has this character done the writ's quest today (dailies clear at the daily reset)
function W.isDone(quest)
  local f = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or rawget(_G, "IsQuestFlaggedCompleted")
  return plain(try(f, quest)) == true
end

-- seconds to the daily reset, or nil
function W.resetIn()
  local s = plain(try(C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset or rawget(_G, "GetQuestResetTime")))
  return type(s) == "number" and s > 0 and s or nil
end

-- the standing index (1 Hated .. 8 Exalted) of a value counted from Neutral 0
function W.standingOf(value)
  local st = 1
  for i, start in ipairs(W.STARTS) do if value >= start then st = i end end
  return st
end

-- Your reputation with a faction: value (counted from Neutral 0), or nil when the game doesn't say (never met: 0)
function W.readRep(faction)
  local value
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local d = plain(try(C_Reputation.GetFactionDataByID, faction))
    if type(d) == "table" then value = plain(d.currentStanding) end
  end
  if value == nil and rawget(_G, "GetFactionInfoByID") then
    value = plain(select(6, try(GetFactionInfoByID, faction)))
  end
  return type(value) == "number" and value or nil
end

-- { faction, name, value, known (the game said), standing, next (the next standing's index or nil), toNext, target,
--   targetName, need }
function W.status(side)
  side = side or W.side()
  local s = ns.settings()
  local fid = W.faction(side)
  local v = fid and W.readRep(fid)
  local st = { faction = fid, name = W.factionName(side), known = v ~= nil, value = v or 0 }
  st.standing = W.standingOf(st.value)
  if st.standing < 8 then st.next, st.toNext = st.standing + 1, W.STARTS[st.standing + 1] - st.value end
  local gain = math.floor(tonumber(s.writGain) or 0)
  if gain > 0 then
    st.target, st.targetName = math.min(W.MAX, st.value + gain), ("+%d"):format(gain)
  else
    local t = math.max(5, math.min(8, tonumber(s.writTarget) or 8))
    st.target, st.targetName = W.STARTS[t], W.STANDINGS[t]
  end
  st.need = math.max(0, st.target - st.value)
  return st
end

local function have(id) return ns.stock.usable(id) end
local function bags(id) return ns.stock.have(id).bags or 0 end

-- the Sealed Writs in this character's bags: { [tier] = n }, and Forger's Quills
function W.sealed()
  local out, any = {}, false
  for id, tier in pairs(ns.DATA and ns.DATA.writ and ns.DATA.writ.sealed or {}) do
    local n = bags(id)
    if n > 0 then out[tier], any = (out[tier] or 0) + n, true end
  end
  local q = ns.DATA and ns.DATA.writ and ns.DATA.writ.quill
  return out, any, q and bags(q) or 0
end

-- has this character turned in the Shipping Label (+2000 once)?
function W.labelDone(side)
  local q = ns.DATA and ns.DATA.writ and ns.DATA.writ.label and ns.DATA.writ.label[side or W.side()]
  return q and W.isDone(q) or false, q
end

---------------------------------------------------------------------------------------------------------------------
-- One writ: what it costs, and the gold per reputation

-- o = { unit (a unitCoster), have(id) }. Returns { w, writ = { cost, how ("owned" | "ah"), have, ah }, item = { id, n,
-- unit, how, via, have, buy, cost }, total, perRep, why (nil when ranked) }
function W.evaluate(w, o)
  o = o or {}
  local unit = o.unit or ns.favor.unitCoster()
  local haveOf = o.have or have
  local res = { w = w }
  local hw = haveOf(w.id) or 0
  local ah = ns.prices.ah(w.id)
  res.writ = { have = hw, ah = ah }
  if hw > 0 then res.writ.cost, res.writ.how = 0, "owned"
  elseif ah then res.writ.cost, res.writ.how = ah, "ah" end
  local u, how, via = unit(w.item)
  local hi = math.min(haveOf(w.item) or 0, w.n)
  local it = { id = w.item, n = w.n, unit = u, how = how, via = via, have = hi, buy = w.n - hi }
  if it.buy == 0 then it.cost = 0 elseif u then it.cost = u * it.buy end
  res.item = it
  if res.writ.cost and it.cost then res.total = res.writ.cost + it.cost end
  if not w.rep then res.why = "its reputation isn't known yet"
  elseif not res.writ.cost then res.why = "the writ isn't on the auction house"
  elseif not it.cost then res.why = ("no price for %s"):format((ns.itemInfo(w.item)))
  end
  if res.total and w.rep and w.rep > 0 then res.perRep = res.total / w.rep end
  return res
end

-- Every writ for a side (and tier), ranked by gold per reputation; the ones that can't be ranked last. Each row also
-- says done (today), bags (this character has the writ) and spot (a customer and where).
-- o = { side, tier (0/nil all), isDone(quest), bags(id), unit, have }
function W.rank(o)
  o = o or {}
  local side = o.side or W.side()
  local unit = o.unit or ns.favor.unitCoster()
  local doneOf, bagsOf = o.isDone or W.isDone, o.bags or bags
  local out = {}
  for _, w in ipairs(W.all()) do
    if W.forSide(w, side) and (not o.tier or o.tier == 0 or w.tier == o.tier) then
      local res = W.evaluate(w, { unit = unit, have = o.have })
      res.done = doneOf(w.quest) and true or false
      res.bags = bagsOf(w.id) or 0
      res.spot = w.map ~= nil
      out[#out + 1] = res
    end
  end
  table.sort(out, function(x, y)
    if (x.perRep ~= nil) ~= (y.perRep ~= nil) then return x.perRep ~= nil end
    if x.perRep and x.perRep ~= y.perRep then return x.perRep < y.perRep end
    if x.w.tier ~= y.w.tier then return x.w.tier < y.w.tier end
    return x.w.id < y.w.id
  end)
  return out
end

-- the ranking with the saved filters
function W.current()
  local s = ns.settings()
  return W.rank({ tier = s.writTier })
end

---------------------------------------------------------------------------------------------------------------------
-- The plan: the cheapest mix of writs for the reputation you need. Greedy: each next writ is the one whose next copy
-- costs the least per reputation, given what is left: your own writs and items first (they cost nothing), no more of
-- an auction house item than is up (EverlookDB Auctions' count, when known), each writ once a day (so a writ you've
-- done today starts tomorrow, and within `days` days a writ is done at most that many times). A writ whose customer
-- isn't known stays out. Prices are each item's lowest price: deeper auctions can cost more.

-- rows: a ranking (W.rank / W.current). need: reputation. o = { days (0/nil any), have(id), qty(id) }. Returns
-- { writs, rep, gold, days, unconfirmed (reputation not yet seen at a player's turn-in), short, picks = { { res, n,
-- rep, gold } } (cheapest per reputation first), buy = { { id, n } } (the auction house), vendor, crafts = { { recipe,
-- n } }, skipped (writs left out: customer unknown) }
function W.plan(rows, need, o)
  o = o or {}
  local haveRaw, qtyRaw = o.have or have, o.qty or ns.favor.ahQty
  local haveMemo, qtyMemo = {}, {}
  local function haveOf(id)
    if haveMemo[id] == nil then haveMemo[id] = haveRaw(id) or 0 end
    return haveMemo[id]
  end
  local function qtyOf(id)
    if qtyMemo[id] == nil then qtyMemo[id] = qtyRaw(id) or false end
    return qtyMemo[id] or nil
  end
  local days = math.floor(tonumber(o.days) or 0)
  local usedOwn, usedAH = {}, {}
  local function ownLeft(id) return math.max(0, haveOf(id) - (usedOwn[id] or 0)) end
  local function ahLeft(id)
    local q = qtyOf(id)
    if not q then return math.huge end
    return math.max(0, q - (usedAH[id] or 0))
  end
  local plan = { writs = 0, rep = 0, gold = 0, days = 0, unconfirmed = 0, picks = {}, buy = {}, vendor = {},
    crafts = {}, skipped = 0 }
  local pickOf, buyIdx, vendIdx, craftIdx = {}, {}, {}, {}
  local function add(list, idx, id, n)
    if n <= 0 then return end
    if idx[id] then idx[id][2] = idx[id][2] + n return end
    idx[id] = { id, n }
    list[#list + 1] = idx[id]
  end
  local cands = {}
  for _, res in ipairs(rows or {}) do
    if res.w.rep and res.w.rep > 0 then
      if not res.w.map then plan.skipped = plan.skipped + 1
      elseif res.item.unit or res.item.buy == 0 or haveOf(res.w.item) > 0 then cands[#cands + 1] = res end
    end
  end
  local function limit(res)
    if days <= 0 then return math.huge end
    return days - (res.done and 1 or 0)
  end
  local function nextOf(res)
    local p = pickOf[res.w.id]
    if (p and p.n or 0) >= limit(res) then return nil end
    local w, it = res.w, res.item
    local writCost, writOwn
    if ownLeft(w.id) > 0 then writCost, writOwn = 0, true
    elseif res.writ.ah and ahLeft(w.id) >= 1 then writCost = res.writ.ah
    else return nil end
    local own = math.min(w.n, ownLeft(w.item))
    local buy = w.n - own
    local itemCost = 0
    if buy > 0 then
      if not it.unit then return nil end
      if it.how == "ah" and ahLeft(w.item) < buy then return nil end
      itemCost = it.unit * buy
    end
    return { res = res, cost = writCost + itemCost, writOwn = writOwn, writCost = writCost, own = own, buy = buy }
  end
  need = math.floor(tonumber(need) or 0)
  if need <= 0 then return plan end
  while plan.rep < need and plan.writs < W.PLAN_MAX do
    local best, bestKey
    for _, res in ipairs(cands) do
      local x = nextOf(res)
      if x then
        local key = x.cost / res.w.rep
        if not bestKey or key < bestKey - 1e-9 or (math.abs(key - bestKey) <= 1e-9 and
            (res.w.rep > best.res.w.rep or (res.w.rep == best.res.w.rep and res.w.id < best.res.w.id))) then
          best, bestKey = x, key
        end
      end
    end
    if not best then
      plan.short = days > 0 and ("not enough writs within %d day%s (as far as the last scan saw)"):format(days, days == 1 and "" or "s")
        or "the auction house has no more writs or items (as far as the last scan saw)"
      break
    end
    local res, w, it = best.res, best.res.w, best.res.item
    if best.writOwn then usedOwn[w.id] = (usedOwn[w.id] or 0) + 1
    else usedAH[w.id] = (usedAH[w.id] or 0) + 1; add(plan.buy, buyIdx, w.id, 1) end
    usedOwn[w.item] = (usedOwn[w.item] or 0) + best.own
    if best.buy > 0 then
      if it.how == "ah" then
        usedAH[w.item] = (usedAH[w.item] or 0) + best.buy
        add(plan.buy, buyIdx, w.item, best.buy)
      elseif it.how == "vendor" then
        add(plan.vendor, vendIdx, w.item, best.buy)
      elseif it.how == "craft" and it.via then
        local r = it.via
        local crafts = math.ceil(best.buy / (r.yield or 1) - 1e-6)
        if craftIdx[r.spell] then craftIdx[r.spell][2] = craftIdx[r.spell][2] + crafts
        else craftIdx[r.spell] = { r, crafts }; plan.crafts[#plan.crafts + 1] = craftIdx[r.spell] end
        for _, m in ipairs((ns.matsOf(r))) do
          local needM = crafts * m[2]
          local own = math.min(needM, ownLeft(m[1]))
          usedOwn[m[1]] = (usedOwn[m[1]] or 0) + own
          if ns.prices.where(m[1]) == "vendor" then add(plan.vendor, vendIdx, m[1], needM - own)
          else usedAH[m[1]] = (usedAH[m[1]] or 0) + (needM - own); add(plan.buy, buyIdx, m[1], needM - own) end
        end
      end
    end
    local p = pickOf[w.id]
    if not p then
      p = { res = res, n = 0, rep = 0, gold = 0 }
      pickOf[w.id] = p
      plan.picks[#plan.picks + 1] = p
    end
    p.n, p.rep, p.gold = p.n + 1, p.rep + w.rep, p.gold + best.cost
    plan.writs, plan.rep, plan.gold = plan.writs + 1, plan.rep + w.rep, plan.gold + best.cost
    if not w.seen then plan.unconfirmed = plan.unconfirmed + w.rep end
    plan.days = math.max(plan.days, p.n + (res.done and 1 or 0))
  end
  if not plan.short and plan.writs >= W.PLAN_MAX and plan.rep < need then
    plan.short = ("stopped at %d writs"):format(W.PLAN_MAX)
  end
  if not plan.short and #cands == 0 then plan.short = "no writ has a price yet" end
  table.sort(plan.picks, function(x, y)
    local a, b = x.gold / x.rep, y.gold / y.rep
    if a ~= b then return a < b end
    return x.res.w.id < y.res.w.id
  end)
  return plan
end

-- the plan for the saved goal and filters
function W.currentPlan(rows, st)
  local s = ns.settings()
  st = st or W.status()
  return W.plan(rows or W.current(), st.need, { days = s.writDays })
end

-- send the plan's auction house items (writs and items, or the materials to craft them) to EverlookDB Auctions as one
-- shopping list
function W.sendPlan(plan)
  if not plan or plan.writs == 0 then return false, "no plan yet: set a goal (and scan the auction house for prices)." end
  if #plan.buy == 0 then return false, "nothing to buy at the auction house: you have it all, or it comes from a vendor." end
  return ns.favor.sendList(W.PLAN_LIST, plan.buy)
end

---------------------------------------------------------------------------------------------------------------------
-- Today: what to hand in, in an order that goes zone by zone (where you are first, then your continent)

-- the list for today: writs not done today that you have in your bags or that the plan buys, then the ones done today.
-- Each entry is a ranking row with .todo ("bags" | "plan" | "done"). Sorted: to do first, then by zone (yours first,
-- then your continent, then the rest by name), then customer; no spot last.
function W.today(rows, plan, here)
  local inPlan = {}
  for _, p in ipairs(plan and plan.picks or {}) do inPlan[p.res.w.id] = true end
  local out = {}
  for _, res in ipairs(rows or {}) do
    if res.done then
      if res.bags > 0 or inPlan[res.w.id] then res.todo = "done"; out[#out + 1] = res end
    elseif res.bags > 0 then res.todo = "bags"; out[#out + 1] = res
    elseif inPlan[res.w.id] then res.todo = "plan"; out[#out + 1] = res end
  end
  local map = here
  if map == nil and ns.map and ns.map.here then map = ns.map.here() end
  local zones = ns.DATA and ns.DATA.zones or {}
  local myCont = map and zones[map] and zones[map][2]
  local function zoneRank(m)
    if not m then return 9 end
    if m == map then return 0 end
    if myCont and zones[m] and zones[m][2] == myCont then return 1 end
    return 2
  end
  local function zoneName(m) return m and zones[m] and zones[m][1] or "~" end
  table.sort(out, function(x, y)
    local dx, dy = x.todo == "done", y.todo == "done"
    if dx ~= dy then return dy end
    local rx, ry = zoneRank(x.w.map), zoneRank(y.w.map)
    if rx ~= ry then return rx < ry end
    local cx, cy = x.w.map and zones[x.w.map] and zones[x.w.map][2] or 9, y.w.map and zones[y.w.map] and zones[y.w.map][2] or 9
    if cx ~= cy then return cx < cy end
    local zx, zy = zoneName(x.w.map), zoneName(y.w.map)
    if zx ~= zy then return zx < zy end
    local wx, wy = x.w.who or "~", y.w.who or "~"
    if wx ~= wy then return wx < wy end
    return x.w.id < y.w.id
  end)
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- Words

-- "Elixir of Wisdom" (the item the writ asks for; "x200" when more than one)
function W.title(w)
  local name = ns.itemInfo(w.item)
  return w.n > 1 and ("%s x%d"):format(name, w.n) or name
end

-- "Muggol Breezebeard, Arathi Highlands 48.8 55.8" / "customer unknown"
function W.whereText(w)
  if not w.map then return w.who and (w.who .. ", spot unknown") or "customer unknown" end
  local zone = ns.map.zoneName(w.map)
  return ("%s, %s %.1f %.1f"):format(w.who or "customer", zone, w.x, w.y)
end

-- "+75 rep" / "+200 rep (not confirmed yet)" / "rep unknown"
function W.repText(w)
  if not w.rep then return "reputation unknown" end
  if w.seen then return ("+%d rep"):format(w.rep) end
  return ("+%d rep (not confirmed yet)"):format(w.rep)
end

-- how the item is paid: "you have it", "craft: <recipe>", "vendor", "auction house", "no price"
function W.itemHow(it)
  if it.buy == 0 then return "you have it" end
  if it.how == "craft" then return "craft: " .. it.via.name end
  if it.how == "vendor" then return "vendor" end
  if it.how == "ah" then return "auction house" end
  return "no price"
end

-- Put a waypoint on a writ's customer: TomTom when installed, else the game's own map pin.
function W.waypoint(w)
  if not w or not w.map then
    ns.print("no known spot for this writ's customer yet.")
    return false
  end
  return ns.map.pinAt(w.map, w.x, w.y, w.who or ("Writ: " .. W.title(w)))
end

-- a writ quest turned in or your reputation changed: the window repaints (WritsWindow.lua)
function W.onChange() end
ns.on("QUEST_TURNED_IN", function(_, quest) if W.byQuest(quest) then W.onChange() end end)
ns.on("UPDATE_FACTION", function() W.onChange() end)

---------------------------------------------------------------------------------------------------------------------
-- The tooltip lines on a writ: "Craftsman's Writ  +75 rep", the customer, gold per reputation (worked out at most once
-- a second)

ns.DEFAULTS.settings.tipWrits = true
local tipCache, tipAt = {}, nil
function W.tipLines(t, id)
  if ns.settings().tipWrits == false then return end
  local w = W.get(id)
  if not w then return end
  local now = plain(try(GetTime)) or 0
  if not tipAt or now - tipAt >= 1 then tipCache, tipAt = {}, now end
  if tipCache[id] == nil then tipCache[id] = W.evaluate(w) end
  local res = tipCache[id]
  local Tip = LibStub and LibStub("EverlookTooltip-1", true)
  local function money(c) if Tip then return Tip.Money(c, { approx = true }) end return "~" .. ns.money(c) end
  t:Line("Craftsman's Writ", w.rep and ("+" .. w.rep .. " rep") or "rep unknown",
    { note = W.tierName(w) .. (w.rep and not w.seen and ", not confirmed yet" or "") })
  t:Detail("Customer", W.whereText(w))
  if not W.forSide(w, ns.side()) then t:Detail("Side", (w.side == "h" and "Horde" or "Alliance") .. " only") end
  if res.perRep then t:Detail("Gold per rep", money(res.perRep), { always = true }) end
  if W.isDone(w.quest) then t:Detail("Today", "done") end
end
