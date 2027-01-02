-- Craftsman's Writs: reputation with your side's trade-logistics faction (Azeroth Commerce Authority for the
-- Alliance, Durotar Supply and Logistics for the Horde) for the least gold. Pure Lua over the data and the price and
-- stock modules, so the tests run it offline.
--
-- A Sealed Journeyman's, Expert's or Artisan's Writ drops from monsters all over the world and opens into a random
-- Craftsman's Writ of that rank. Each writ starts a one-time quest (since the hotfix of 2026-12-08; they were dailies):
-- bring the writ and one crafted item (you don't need the profession) to a customer somewhere in the world. Each
-- character does each writ once. Expert writs need level 20, Artisan writs level 35. Writs aren't bound, so they are on
-- the auction house. One writ costs:
--   the writ: its auction house price, nothing when you have it
--   + the item it asks for: the cheaper of buying it (vendor, then the auction house) or crafting it with a recipe one
--     of your characters knows (Merchant's Favor's craft-or-buy costing); nothing for the ones you have.
-- The game says which writs this character has done. The plan is the cheapest mix of writs per reputation for your
-- goal, no more of a writ than the auction house has up, each writ once, none above your level. It also takes the two
-- one-time quests from Dokimi and Marcy Baker (W.STEPS): "You're Hired!" (after the Shipping Label: 3 more stocked
-- Waylaid Crates, +3000 reputation and 25 Merchant's Favor) and "Special Deliveries" (after "You're Hired!": 3 writs,
-- +4000 reputation and 30 Merchant's Favor).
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
W.LABEL_REP, W.LABEL_FAVOR = 2000, 50
-- the level a writ of each rank needs (the data's own, per writ, wins)
W.MIN_LEVEL = { [2] = 10, [3] = 20, [4] = 35 }
-- the one-time quests (hotfix of 2026-12-08), in the order they come; quest IDs per side in Data.lua's writ table
W.STEPS = {
  { key = "hired", name = "You're Hired!", rep = 3000, favor = 25, crates = 3 },
  { key = "special", name = "Special Deliveries", rep = 4000, favor = 30, writs = 3 },
}

-- Crate Return (quest 93862, repeatable until Exalted): a Forged Delivery Receipt (15 Merchant's Favor from the
-- Uncertified Scribe) used on an unfilled Waylaid Crate makes a Notarized Shipping Container; Marcy Baker or Dokimi
-- take it for +50 reputation and 1 silver, no Favor. Seen in game on 2026-12-30 (21 hand-ins, 50 each); the vendors'
-- spots are AllTheThings' (not in Data.lua's NPCs).
W.RECEIPT = { item = 262902, container = 262917, quest = 93862, favor = 15, rep = 50, vendor = {
  a = { npc = 256742, name = "Dianne Softstep", map = 1433, x = 9.0, y = 76.6 },
  h = { npc = 256672, name = "Kurvelk Shadowhoof", map = 1413, x = 49.8, y = 30.0 },
} }

ns.DEFAULTS.settings.writTarget = 8 -- the standing to reach (5 Friendly .. 8 Exalted)
ns.DEFAULTS.settings.writGain = 0   -- or this much more reputation (0: the standing)
ns.DEFAULTS.settings.writTier = 0   -- 0 all, else 2..4
ns.DEFAULTS.settings.writMode = "today" -- the list: "today" (hand in), "plan", "all"
ns.DEFAULTS.settings.writSide = nil -- "a" / "h"; nil: yours

local try, plain = ns.try, ns.plain

local cache
-- every writ in the data: { id (the writ item), quest, tier, skill, rep (nil unknown), seen (a player's turn-in showed
-- the reputation), item, n, npc (nil: an object or unknown), who (nil unknown), map, x, y (nil: no spot), side ("n",
-- "a", "h"), object, disputed, pouch, level (the level it needs) }
function W.all()
  if cache then return cache end
  local out = {}
  for id, d in pairs(ns.DATA and ns.DATA.writs or {}) do
    out[#out + 1] = { id = id, quest = d[1], tier = d[2], skill = d[3], rep = d[4] >= 0 and d[4] or nil, seen = d[5] == 1,
      item = d[6], n = d[7], npc = d[8] ~= 0 and d[8] or nil, who = d[9] ~= "" and d[9] or nil,
      map = d[10] ~= 0 and d[10] or nil, x = d[10] ~= 0 and d[11] or nil, y = d[10] ~= 0 and d[12] or nil,
      side = d[13], object = d[14]:find("o", 1, true) ~= nil, disputed = d[14]:find("d", 1, true) ~= nil,
      pouch = d[14]:find("p", 1, true) ~= nil, level = (d[15] or 0) > 0 and d[15] or W.MIN_LEVEL[d[2]] or 0 }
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
-- The game: what you've done, your level and standing, what you have

-- has this character done the writ's quest (one-time quests: done for good)
function W.isDone(quest)
  local f = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or rawget(_G, "IsQuestFlaggedCompleted")
  return plain(try(f, quest)) == true
end

-- this character's level (nil when the game doesn't say)
function W.level()
  local l = plain(try(rawget(_G, "UnitLevel"), "player"))
  return type(l) == "number" and l > 0 and l or nil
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

-- the one-time quests for a side: { { key, name, rep, favor, crates, writs, quest (nil unknown), done } }
function W.steps(side, isDone)
  side = side or W.side()
  isDone = isDone or W.isDone
  local ids = ns.DATA and ns.DATA.writ or {}
  local out = {}
  for _, st in ipairs(W.STEPS) do
    local q = ids[st.key] and ids[st.key][side]
    out[#out + 1] = { key = st.key, name = st.name, rep = st.rep, favor = st.favor, crates = st.crates, writs = st.writs,
      quest = q, done = q and isDone(q) and true or false }
  end
  return out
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
  if o.level and w.level and o.level < w.level then res.why, res.low = ("it needs level %d"):format(w.level), true
  elseif not w.rep then res.why = "its reputation isn't known yet"
  elseif not res.writ.cost then res.why = "the writ isn't on the auction house"
  elseif not it.cost then res.why = ("no price for %s"):format((ns.itemInfo(w.item)))
  end
  if res.total and w.rep and w.rep > 0 and not res.low then res.perRep = res.total / w.rep end
  return res
end

-- Every writ for a side (and tier), ranked by gold per reputation; the ones that can't be ranked last. Each row also
-- says done (this character did it), low (above this character's level), bags (this character has the writ) and spot
-- (a customer and where).
-- o = { side, tier (0/nil all), isDone(quest), bags(id), unit, have, level (nil: this character's) }
function W.rank(o)
  o = o or {}
  local side = o.side or W.side()
  local unit = o.unit or ns.favor.unitCoster()
  local doneOf, bagsOf = o.isDone or W.isDone, o.bags or bags
  local level = o.level or W.level()
  local out = {}
  for _, w in ipairs(W.all()) do
    if W.forSide(w, side) and (not o.tier or o.tier == 0 or w.tier == o.tier) then
      local res = W.evaluate(w, { unit = unit, have = o.have, level = level })
      res.done = doneOf(w.quest) and true or false
      res.low = level ~= nil and w.level ~= nil and level < w.level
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
-- an auction house item than is up (EverlookDB Auctions' count, when known), each writ once (one-time quests: the
-- ones this character did and the ones above its level are out). A writ whose customer isn't known stays out. Prices
-- are each item's lowest price: deeper auctions can cost more.
-- The one-time quests (W.STEPS) come first: the Shipping Label and "You're Hired!" (4 stocked Waylaid Crates at the
-- cheapest crate's price, o.crateCost, for +5,000; the crates give Merchant's Favor too), then "Special Deliveries"
-- (+4,000 with the plan's third writ, less the writs its quest log already counts: step.have). Neutral to Honored is
-- exactly those 9,000. While "Special Deliveries" is still to come, no receipt is taken (they don't count for it), and
-- when its +4,000 covers what is left, its writs are the cheapest ones in gold, not per reputation.

-- Crate Return joins in too when o.receipt is given: each +50 reputation for one empty Waylaid Crate (o.receipt.crate,
-- bought at the auction house or yours) and 15 Favor, ranked at the crate's gold plus the Favor's gold (o.receipt.gold);
-- any number of times.
-- rows: a ranking (W.rank / W.current). need: reputation. o = { have(id), qty(id), steps (W.steps()), crateCost
-- (gold for one stocked crate, nil unknown), labelDone, receipt = { crate (item), crateGold, favorGold (one receipt's
-- 15 Favor in gold) } }. Also returns receipts, receiptFavor. Returns { writs, rep, gold, favor (Merchant's Favor the
-- quests give), unconfirmed (reputation not yet seen at a player's turn-in), short, picks = { { res, n, rep, gold } }
-- (cheapest per reputation first), steps = { { step, rep, gold, crates } } (the one-time quests taken), buy = { { id,
-- n } } (the auction house), vendor, crafts = { { recipe, n } }, skipped (writs left out: customer unknown) }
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
  local usedOwn, usedAH = {}, {}
  local function ownLeft(id) return math.max(0, haveOf(id) - (usedOwn[id] or 0)) end
  local function ahLeft(id)
    local q = qtyOf(id)
    if not q then return math.huge end
    return math.max(0, q - (usedAH[id] or 0))
  end
  local plan = { writs = 0, rep = 0, gold = 0, favor = 0, unconfirmed = 0, picks = {}, steps = {}, buy = {}, vendor = {},
    crafts = {}, skipped = 0, receipts = 0, receiptFavor = 0, receiptGold = 0 }
  local rc = o.receipt
  local function receiptNext()
    if not (rc and rc.crate and rc.favorGold) then return nil end
    if ownLeft(rc.crate) > 0 then return { own = true, cost = rc.favorGold } end
    if rc.crateGold and ahLeft(rc.crate) >= 1 then return { own = false, cost = rc.crateGold + rc.favorGold } end
    return nil
  end
  local pickOf, buyIdx, vendIdx, craftIdx = {}, {}, {}, {}
  local function add(list, idx, id, n)
    if n <= 0 then return end
    if idx[id] then idx[id][2] = idx[id][2] + n return end
    idx[id] = { id, n }
    list[#list + 1] = idx[id]
  end
  local cands = {}
  for _, res in ipairs(rows or {}) do
    if res.w.rep and res.w.rep > 0 and not res.done and not res.low then
      if not res.w.map then plan.skipped = plan.skipped + 1
      elseif res.item.unit or res.item.buy == 0 or haveOf(res.w.item) > 0 then cands[#cands + 1] = res end
    end
  end
  -- the one-time quests
  local hiredDone, hired, special = false, nil, nil
  for _, st in ipairs(o.steps or {}) do
    if st.key == "hired" then
      if st.done then hiredDone = true
      elseif o.crateCost then
        local extra = o.labelDone == false and 1 or 0
        hired = { step = st, crates = st.crates + extra, gold = (st.crates + extra) * o.crateCost,
          rep = st.rep + extra * W.LABEL_REP, favor = (st.favor or 0) + extra * W.LABEL_FAVOR, label = extra == 1 }
      end
    elseif st.key == "special" and not st.done then
      special = st
    end
  end
  local function take(x)
    plan.steps[#plan.steps + 1] = x
    plan.rep, plan.gold, plan.favor = plan.rep + x.rep, plan.gold + x.gold, plan.favor + (x.favor or x.step.favor or 0)
  end
  local function specialLeft()
    return math.max(0, (special.writs or 3) - (special.have or 0) - plan.writs)
  end
  -- "Special Deliveries" still to come after "You're Hired!": its writs count double
  local function specialOpen() return special and not plan.special and (hiredDone or plan.hired) end
  local function bonus()
    if specialOpen() and specialLeft() == 0 then
      plan.special = true
      take({ step = special, rep = special.rep, gold = 0 })
    end
  end
  local function nextOf(res)
    if (pickOf[res.w.id] and pickOf[res.w.id].n or 0) >= 1 then return nil end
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
  -- the Shipping Label and "You're Hired!" first; "Special Deliveries" at once when its quest log has the writs
  if hired then plan.hired = true; take(hired) end
  bonus()
  while plan.rep < need and plan.writs < W.PLAN_MAX do
    local best, bestKey
    -- the last writs for "Special Deliveries": the cheapest in gold when its +4,000 covers the rest
    local cheapest = specialOpen() and need - plan.rep <= special.rep
    for _, res in ipairs(cands) do
      local x = nextOf(res)
      if x then
        local key = cheapest and x.cost or x.cost / res.w.rep
        if not bestKey or key < bestKey - 1e-9 or (math.abs(key - bestKey) <= 1e-9 and
            (res.w.rep > best.res.w.rep or (res.w.rep == best.res.w.rep and res.w.id < best.res.w.id))) then
          best, bestKey = x, key
        end
      end
    end
    local rx = not (specialOpen() and best) and receiptNext() or nil
    local rKey = rx and rx.cost / W.RECEIPT.rep
    if rx and (not bestKey or rKey < bestKey - 1e-9) then
      if rx.own then usedOwn[rc.crate] = (usedOwn[rc.crate] or 0) + 1
      else usedAH[rc.crate] = (usedAH[rc.crate] or 0) + 1; add(plan.buy, buyIdx, rc.crate, 1) end
      local gold = rx.own and 0 or rc.crateGold
      plan.receipts, plan.receiptFavor = plan.receipts + 1, plan.receiptFavor + W.RECEIPT.favor
      plan.receiptGold = plan.receiptGold + gold
      plan.rep, plan.gold = plan.rep + W.RECEIPT.rep, plan.gold + gold
    elseif not best then
      plan.short = "the auction house has no more writs or items (as far as the last scan saw)"
      break
    else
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
      local p = { res = res, n = 1, rep = w.rep, gold = best.cost }
      pickOf[w.id] = p
      plan.picks[#plan.picks + 1] = p
      plan.writs, plan.rep, plan.gold = plan.writs + 1, plan.rep + w.rep, plan.gold + best.cost
      if not w.seen then plan.unconfirmed = plan.unconfirmed + w.rep end
      bonus()
    end
  end
  if not plan.short and plan.writs >= W.PLAN_MAX and plan.rep < need then
    plan.short = ("stopped at %d writs"):format(W.PLAN_MAX)
  end
  if not plan.short and #cands == 0 and #plan.steps == 0 and plan.receipts == 0 then plan.short = "no writ has a price yet" end
  table.sort(plan.picks, function(x, y)
    local a, b = x.gold / x.rep, y.gold / y.rep
    if a ~= b then return a < b end
    return x.res.w.id < y.res.w.id
  end)
  return plan
end

-- the gold for one stocked Waylaid Crate: the cheapest crate (with its fill) the Merchant's Favor window ranks, nil
-- when none has a price
function W.crateCost()
  local best
  for _, res in ipairs(ns.favor.current()) do
    if res.total and (not best or res.total < best) then best = res.total end
  end
  return best
end

-- Crate Return's costs now: { crate (the cheapest unfilled crate to buy, or one you have), crateGold, favorGold (15
-- Favor at the cheapest crate's gold per Favor) }, or nil when no crate has a price. rows: Favor's ranking.
function W.receiptCost(rows, haveOf)
  local crate, crateGold, owned, perFavor
  for _, res in ipairs(rows or ns.favor.current()) do
    if res.perFavor and (not perFavor or res.perFavor < perFavor) then perFavor = res.perFavor end
    local cost = res.crate and res.crate.how == "ah" and res.crate.cost
    if cost and (not crateGold or cost < crateGold) then crate, crateGold = res.c.id, cost end
    if not owned and haveOf and (haveOf(res.c.id) or 0) > 0 then owned = res.c.id end
  end
  crate = crate or owned
  if not (crate and perFavor) then return nil end
  return { crate = crate, crateGold = crateGold, favorGold = perFavor * W.RECEIPT.favor }
end

-- the plan for the saved goal and filters
function W.currentPlan(rows, st)
  st = st or W.status()
  return W.plan(rows or W.current(), st.need, { steps = W.steps(), crateCost = W.crateCost(), labelDone = (W.labelDone()) })
end

-- send the plan's auction house items (writs and items, or the materials to craft them) to EverlookDB Auctions as one
-- shopping list
function W.sendPlan(plan)
  if not plan or plan.writs == 0 then return false, "no plan yet: set a goal (and scan the auction house for prices)." end
  if #plan.buy == 0 then return false, "nothing to buy at the auction house: you have it all, or it comes from a vendor." end
  return ns.favor.sendList(W.PLAN_LIST, plan.buy, nil, { source = "EverlookDB Crafting \194\183 Writs",
    why = ("Writs: %d writs for %s, what to buy"):format(plan.writs, (UnitName and UnitName("player")) or "you") })
end

---------------------------------------------------------------------------------------------------------------------
-- Hand in: what to hand in, in an order that goes zone by zone (where you are first, then your continent)

-- the hand-in list: writs not done yet that you have in your bags or that the plan buys, then the ones in your bags
-- this character has already done (one-time: sell those).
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

-- "+175 rep" / "+300 rep (not confirmed yet)" / "rep unknown"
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
  return ns.map.pinAt(w.map, w.x, w.y, w.who or ("Writ: " .. W.title(w)),
    { why = "Deliver", what = W.title(w), source = "Craftsman's Writs" })
end

-- a writ quest turned in or your reputation changed: the window repaints (WritsWindow.lua)
function W.onChange() end
ns.on("QUEST_TURNED_IN", function(_, quest) if W.byQuest(quest) then W.onChange() end end)
ns.on("UPDATE_FACTION", function() W.onChange() end)

---------------------------------------------------------------------------------------------------------------------
-- The tooltip lines on a writ: "Craftsman's Writ  +175 rep", the customer, gold per reputation (worked out at most once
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
  local level = W.level()
  if level and w.level and level < w.level then t:Detail("Needs", "level " .. w.level) end
  if W.isDone(w.quest) then t:Detail("Done", "you've done this one (once per character)") end
end
