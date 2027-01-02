-- The Merchant's Favor plan in the focus design (GuideFocus.lua): the main area of /ecraft trade and /ecraft writs.
-- One thing to do now, the next 3 steps, the rest behind "Show details" (the old lists).
--   1. Pick the goal. The options, side by side with their gold: the Favor recipes worth buying for this character's
--      professions (TradePlan's "worth it" rule), Revered (the Packmule Treat) and Exalted (the Pack Kodo), each with the
--      recipes its standing unlocks. The default is the cheapest goal that gets the recipes worth buying.
--   2. The path to it, worked out again at every change so the steps tick by themselves: one auction house list with
--      every writ, crate and item the goal needs (one visit), the items from a vendor or to craft, the one-time quests
--      (the Shipping Label, "You're Hired!", "Special Deliveries" where the plan takes them), the crates for the Favor,
--      each writ at its customer, then each recipe at its vendor.
-- The gold is the cheapest plan at the last auction house scan's prices (Writs.lua's and Favor.lua's plans); a plan
-- that misses a price says so. Only this character's bags, bank and mail count: writs and crates are handed in by it.
-- Pure Lua over the plans, so the tests run it offline; the windows draw the model.
local _, ns = ...

local TF = {}
ns.tradeFocus = TF

TF.LIST = "Favor plan"
ns.DEFAULTS.settings.tradeGoal = nil -- "recipes" | "pet" | "kodo"; nil: not picked yet

local DOT = "  \194\183  "

local function W() return ns.writs end
local function Fv() return ns.favor end
local function P() return ns.tradePlan end
local function commas(n)
  local s = tostring(math.floor((n or 0) + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return s
end
local function plural(n, one, many) return n == 1 and one or (many or (one .. "s")) end

-- this character's own stock (writs and crates are handed in by it): bags, bank, mail
local function mine(id)
  local h = ns.stock.have(id)
  return (h.bags or 0) + (h.bank or 0) + (h.mail or 0)
end

-- the recipe's Favor vendor for a side: NPC id or nil (Data.lua's recipeItems[item].sold)
function TF.vendorOf(item, side)
  local ri = ns.DATA and ns.DATA.recipeItems and ns.DATA.recipeItems[item]
  local sold = ri and ri.sold or {}
  for i = 1, #sold, 6 do
    local n = ns.DATA.npcs[sold[i]]
    if n and ns.map.usable(n[2], side) then return sold[i] end
  end
  return nil
end

local function names(list, max)
  local out = {}
  for i, b in ipairs(list) do
    if i > max then return table.concat(out, ", ") .. (" and %d more"):format(#list - max) end
    out[#out + 1] = (P().name(b.t):gsub("^%a+: ", ""))
  end
  return table.concat(out, ", ")
end

---------------------------------------------------------------------------------------------------------------------
-- The goals

-- s, plan: TradePlan's read and compute. o = { wrows, frows, have, qty, crateCost } (the tests'; else the game's),
-- only (a key: price only that goal; the others get no plans).
-- Returns { { key, label, short, standing, recipes = { buy entries }, item (goal), favor, repNeed, favorNeed, wp
-- (Writs plan), fp (Favor plan), gold, unpriced } } in the order shown; .cheapest (the key)
function TF.goals(s, plan, o)
  o = o or {}
  local out = {}
  local function add(key, standing, goal, label, short)
    local recipes, favor = {}, goal and goal.goal.favor or 0
    for _, b in ipairs(plan.buy) do
      if b.t.standing <= standing then recipes[#recipes + 1] = b; favor = favor + b.t.favor end
    end
    out[#out + 1] = { key = key, standing = standing, goal = goal, recipes = recipes, favor = favor, label = label,
      short = short }
  end
  if #plan.buy > 0 then
    local st = plan.standing
    for _, b in ipairs(plan.buy) do st = math.max(st, b.t.standing) end
    local mine = P().customized()
    add("recipes", st, nil, (mine and "Only your chosen recipes: " or "Only the recipes worth buying: ") .. names(plan.buy, 2),
      mine and "your chosen recipes (no pet or mount)" or "the recipes worth buying (no pet or mount)")
  end
  for _, e in ipairs(plan.goals) do
    if not e.owned then
      local g = e.goal
      local more = 0
      for _, b in ipairs(plan.buy) do if b.t.standing <= g.standing then more = more + 1 end end
      local what = ("the %s %s"):format(g.name, g.what)
      add(g.key, g.standing, e, ("%s: %s%s"):format(P().STANDINGS[g.standing], what,
        more > 0 and (" and %d %s"):format(more, plural(more, "recipe")) or ""), what)
    end
  end
  local wrows = o.wrows or W().rank({ side = s.side, have = o.have or mine })
  local frows = o.frows or Fv().rank({})
  local have, qty = o.have or mine, o.qty
  local steps = W().steps(s.side)
  -- the writs "Special Deliveries" already counts (its quest log)
  for _, st in ipairs(steps) do
    local pr = s.progress and s.progress[st.key]
    if st.key == "special" and pr then st.have = pr.have end
  end
  local crateCost = o.crateCost
  if crateCost == nil then crateCost = W().crateCost() end
  local hired
  for _, st in ipairs(steps) do if st.key == "hired" and not st.done then hired = st end end
  -- Crate Return: 50 reputation for an empty crate and 15 Favor, when that beats the next writ
  local receipt = o.receipt
  if receipt == nil then receipt = W().receiptCost(frows, have) end
  for _, g in ipairs(out) do
    g.repNeed = math.max(0, W().STARTS[g.standing] - s.value)
    if not o.only or o.only == g.key then
      g.wp = W().plan(wrows, g.repNeed, { have = have, qty = qty, steps = steps, crateCost = crateCost,
        labelDone = s.quests.label, receipt = receipt or nil })
      g.favorNeed = math.max(0, g.favor + g.wp.receiptFavor - (s.favor or 0) - g.wp.favor)
      -- the crate mix: at what your time is worth (the default), or the fewest hours (settings().favorFast); the
      -- other one too, side by side in the plan
      local fast = ns.settings().favorFast and true or false
      local function favorPlan(quick)
        return Fv().plan(frows, g.favorNeed, { have = have, qty = qty, labelDone = s.quests.label,
          hired = not g.wp.hired and hired or nil, perSecond = quick and Fv().FAST or nil })
      end
      g.fp, g.fast = favorPlan(fast), fast
      if g.favorNeed > 0 then g.fpAlt = favorPlan(not fast) end
      -- "You're Hired!" taken for reputation needs its crates bought too: at least that many in the crate plan
      local need = g.wp.hired and hired and (hired.crates + (s.quests.label and 0 or 1)) or 0
      if g.fp.crates < need then
        g.fp = Fv().plan(frows, need, { unit = "crates", have = have, qty = qty, labelDone = s.quests.label,
          perSecond = g.fast and Fv().FAST or nil })
        g.fpAlt = nil
        g.hiredCrates = true
      end
      g.gold = g.fp.gold + g.wp.gold - (g.wp.hired and TF.hiredGold(g.wp) or 0)
      g.unpriced = (g.repNeed > 0 and g.wp.rep < g.repNeed and (g.wp.short or "not enough writs")) or
        (g.favorNeed > 0 and g.fp.favor < g.favorNeed and (g.fp.short or "not enough crates")) or nil
      if not g.unpriced and (not out.cheapestGold or g.gold < out.cheapestGold) then
        out.cheapest, out.cheapestGold = g.key, g.gold
      end
    end
  end
  -- nothing with a full price: the first (the recipes worth buying, when there are any)
  out.cheapest = out.cheapest or (out[1] and out[1].key)
  return out
end

-- TF.goals for the game now, kept until something it counts changes: your reputation, Favor, quests, recipes, what
-- you have (any bag, bank or mail change), or a minute passes (new auction prices)
TF.gen = 0
local memo
function TF.goalsNow(s, plan, only)
  local known, done = 0, 0
  for _ in pairs(s.known) do known = known + 1 end
  for _ in pairs(s.writDone) do done = done + 1 end
  local key = table.concat({ s.side, s.value, s.favor or -1, known, done, tostring(s.quests.label), tostring(s.quests.hired),
    tostring(s.quests.special), s.level or 0, TF.gen, math.floor((time and time() or 0) / 60), only or "*",
    tostring(ns.settings().favorFast), tostring(ns.settings().timeGold) }, ":")
  if memo and memo.key == key then return memo.goals end
  local goals = TF.goals(s, plan, { only = only })
  memo = { key = key, goals = goals }
  return goals
end
local prevStock = ns.onStock
ns.onStock = function() TF.gen = TF.gen + 1; if prevStock then prevStock() end end

-- How old the prices behind a goal are: its auction house items' newest price ("Prices from your auction house scan
-- 12 min ago."), with the oldest when it is past Prices.FRESH (2 days)
function TF.priceAge(g)
  local ids = {}
  for _, list in ipairs({ g.fp and g.fp.buy or {}, g.wp and g.wp.buy or {} }) do
    for _, it in ipairs(list) do ids[#ids + 1] = it[1] end
  end
  if #ids == 0 then return "" end
  local newest, oldest = ns.prices.ages(ids)
  if not newest then return "No auction house prices yet: scan the auction house, then Recalculate." end
  local s = ("Prices from your auction house scan %s ago."):format(ns.prices.ageText(newest))
  if oldest and oldest > ns.prices.FRESH then s = s .. (" Some are %s old."):format(ns.prices.ageText(oldest)) end
  return s
end

-- the Recalculate button for a card: plans again with the prices you have now
function TF.recalcButton(o, g)
  return { label = "Recalculate", style = "normal",
    fn = o.onRecalc and function(b) o.onRecalc(b, g and not g.unpriced and g.gold or nil) end,
    tip = { "Recalculate", "Plans again with the auction house prices you have now. Scan the auction house first for today's prices. Your time counts at Value my time (Crafting settings, Skill-up planner)." } }
end

-- time in words: "about 6 h 10 min", "about 40 min"
function TF.hours(secs)
  local m = math.floor((secs or 0) / 60 + 0.5)
  if m < 60 then return ("about %d min"):format(math.max(1, m)) end
  local h, r = math.floor(m / 60), m % 60
  r = math.floor(r / 10 + 0.5) * 10
  if r == 60 then h, r = h + 1, 0 end
  return r > 0 and ("about %d h %d min"):format(h, r) or ("about %d h"):format(h)
end
-- a crate mix in one phrase: "369 crates, 1,476 crafts, 166g 79s, about 6 h"
function TF.mixText(fp)
  local crafts = 0
  for _, c in ipairs(fp.crafts or {}) do crafts = crafts + c[2] end
  return ("%s %s%s, %s, %s"):format(commas(fp.crates), plural(fp.crates, "crate"),
    crafts > 0 and (", %s %s"):format(commas(crafts), plural(crafts, "craft")) or "", ns.money(fp.gold, true), TF.hours(fp.seconds))
end

-- the gold the writs plan counted for "You're Hired!"'s crates (the crate plan prices them instead)
function TF.hiredGold(wp)
  for _, x in ipairs(wp.steps or {}) do if x.step.key == "hired" then return x.gold or 0 end end
  return 0
end

---------------------------------------------------------------------------------------------------------------------
-- The path: { { key, text (one line), headline, body, npc, pin (fn), buttons } }, done ones left out

local function merge(...)
  local out, idx = {}, {}
  for _, list in ipairs({ ... }) do
    for _, it in ipairs(list) do
      if it[2] > 0 then
        if idx[it[1]] then idx[it[1]][2] = idx[it[1]][2] + it[2]
        else idx[it[1]] = { it[1], it[2] }; out[#out + 1] = idx[it[1]] end
      end
    end
  end
  return out
end
TF.merge = merge

local function place(npc) return npc and ns.sources.npcAt(npc) or nil end

-- why so many crates: Merchant's Favor only comes from crates (writs give reputation), and what the Favor is for
function TF.favorWhy(g)
  local rec, parts = 0, {}
  for _, b in ipairs(g.recipes) do rec = rec + b.t.favor end
  if rec > 0 then parts[#parts + 1] = ("%s for %d %s"):format(commas(rec), #g.recipes, plural(#g.recipes, "recipe")) end
  if g.goal then parts[#parts + 1] = ("%s for the %s"):format(commas(g.goal.goal.favor), g.goal.goal.name) end
  if (g.wp.receiptFavor or 0) > 0 then parts[#parts + 1] = ("%s for receipts"):format(commas(g.wp.receiptFavor)) end
  local unseen
  local live = rawget(_G, "EverlookCraftDB") and EverlookCraftDB.favorLive or {}
  for _, pk in ipairs(g.fp.picks or {}) do
    local c = pk.c
    if c and c.tier == 4 and c.crafted and not (live[c.id] and live[c.id].favor) then unseen = c.favor end
  end
  return ("Favor only comes from crates; writs give reputation. The Favor: %s. Fewer recipes: Customize selection.%s"):format(
    #parts > 0 and table.concat(parts, ", ") or "none",
    unseen and (" %d Favor per Artisan crafted crate is AllTheThings' figure, not yet seen at a hand-in."):format(unseen) or "")
end

-- the receipts against the writs, per 1,000 reputation
function TF.receiptWhy(g)
  local n = g.wp.receipts or 0
  local R = W().RECEIPT
  local per = n > 0 and ((g.wp.receiptGold / n) + (g.fp.favor > 0 and g.fp.gold / g.fp.favor or 0) * R.favor) or 0
  local writs = g.wp.writs > 0 and (g.wp.gold - g.wp.receiptGold) / math.max(1, g.wp.rep - n * R.rep) or nil
  local line = ("receipts: %s Favor and %d empty crates per 1,000 rep, about %s"):format(commas(1000 / R.rep * R.favor),
    1000 / R.rep, ns.money(per * 1000 / R.rep, true))
  if writs then line = line .. ("; writs: about %s per 1,000 rep"):format(ns.money(writs * 1000, true)) end
  if g.wp.short or (g.wp.writs == 0) then line = line .. "; the auction house has no more writs you can do" end
  return line .. "."
end

function TF.steps(s, plan, g)
  local out = {}
  local side = s.side
  local officer = ns.DATA and ns.DATA.trade and ns.DATA.trade.npc[side]
  local officerAt = place(officer) or "Turn-in NPC unknown"
  local function step(e) out[#out + 1] = e return e end
  -- 1. the one auction house visit
  local buy = merge(g.wp.buy, g.fp.buy)
  if #buy > 0 then
    local writs, gold = 0, 0
    for _, it in ipairs(buy) do
      if W().get(it[1]) then writs = writs + it[2] end
      gold = gold + (ns.prices.ah(it[1]) or 0) * it[2]
    end
    local n = 0
    for _, it in ipairs(buy) do n = n + it[2] end
    step({ key = "ah", buy = buy, gold = gold,
      text = ("Buy the list \"%s\" at the auction house: %d %s, %s."):format(TF.LIST, n, plural(n, "item"), ns.money(gold, true)),
      headline = "Go to the auction house and press Buy this list",
      body = ("The list \"%s\" has %d %s%s, %s in all. It is your only auction house visit."):format(TF.LIST, n,
        plural(n, "item"), writs > 0 and (": %d %s and what they ask for"):format(writs, plural(writs, "writ")) or "",
        ns.money(gold, true)),
      send = true })
  end
  -- 2. a vendor's items, the crafts
  for _, it in ipairs(merge(g.wp.vendor, g.fp.vendor)) do
    local name = ns.itemInfo(it[1])
    local d = ns.DATA.items[it[1]]
    local v = d and d[7] and ns.map.nearest(d[7], side) or nil
    step({ key = "vendor", npc = v, what = name,
      text = ("Buy %d %s from %s."):format(it[2], name, place(v) or "Vendor unknown"),
      headline = ("Buy %d %s"):format(it[2], name), body = ("From %s."):format(place(v) or "Vendor unknown") })
  end
  local crafts = {}
  for _, c in ipairs(g.wp.crafts) do crafts[#crafts + 1] = c end
  for _, c in ipairs(g.fp.crafts) do crafts[#crafts + 1] = c end
  for _, c in ipairs(crafts) do
    step({ key = "craft", text = ("Craft %d %s."):format(c[2], c[1].name),
      headline = ("Craft %d %s"):format(c[2], c[1].name), body = "You have the materials once the list is bought." })
  end
  -- 3. the one-time quests the plan takes, in their order: the Shipping Label (the first crate), "You're Hired!" (3 more
  -- crates), then the other crates at the same officer, and "Special Deliveries" (3 writs) before the writs
  local taken = {}
  for _, x in ipairs(g.wp.steps) do taken[x.step.key] = x end
  local chain = {}
  for _, c in ipairs(plan.chain) do chain[c.key] = c end
  local questCrates = 0
  if taken.hired and taken.hired.label and chain.label and not chain.label.done then
    questCrates = questCrates + 1
    step({ key = "label", npc = officer, what = "Shipping Label",
      text = ("Fill 1 Waylaid Crate and hand it in to %s: Shipping Label, +2,000 rep."):format(officerAt),
      headline = "Shipping Label: hand in your first crate",
      body = ("Fill 1 Waylaid Crate and hand it in to %s. +2,000 reputation and 50 Merchant's Favor, once per character."):format(officerAt) })
  end
  if taken.hired and chain.hired and not chain.hired.done then
    local c = chain.hired
    local left = c.need and math.max(0, c.need - c.have) or c.crates or 3
    questCrates = questCrates + left
    local text = c.need and ("Hand in %d more %s to %s for You're Hired!: +3,000 rep."):format(left, plural(left, "crate"), officerAt)
      or ("Take You're Hired! from %s and hand in %d more crates: +3,000 rep."):format(officerAt, left)
    step({ key = "hired", npc = officer, what = c.name, text = text, headline = ("You're Hired!: hand in %d more %s"):format(left,
      plural(left, "crate")), body = ("%s 25 Merchant's Favor too, once per character."):format(text) })
  end
  local crates = math.max(0, g.fp.crates - questCrates)
  if crates > 0 then
    local more = questCrates > 0 and " more" or ""
    local first = questCrates == 0 and not s.quests.label and " The first one gives the Shipping Label." or ""
    local why = TF.favorWhy(g)
    step({ key = "crates", npc = officer, what = "Waylaid Crates", why = why,
      text = ("Fill %d%s Waylaid %s and hand them in to %s: %s Favor from all %d crates."):format(crates, more,
        plural(crates, "Crate"), officerAt, commas(g.fp.favor), g.fp.crates),
      headline = ("Fill %d%s Waylaid %s and hand them in"):format(crates, more, plural(crates, "Crate")),
      body = ("To %s: %s Merchant's Favor from all %d crates, %s.%s %s"):format(officerAt, commas(g.fp.favor), g.fp.crates,
        ns.money(g.fp.gold, true), first, why) })
  end
  -- Crate Return: the receipts from the scribe, then the containers to the officer
  local n = g.wp.receipts or 0
  if n > 0 then
    local R = W().RECEIPT
    local v = R.vendor[side] or R.vendor.a
    local vAt = ("%s, %s %.1f %.1f"):format(v.name, ns.map.zoneName(v.map) or "zone unknown", v.x, v.y)
    local pin = function() ns.map.pinAt(v.map, v.x, v.y, v.name, { why = "Buy from", what = "Forged Delivery Receipt", source = "Merchant's Favor plan" }) end
    step({ key = "receipts", pin = pin, what = "Forged Delivery Receipt",
      text = ("Buy %d Forged Delivery %s from %s: %s Favor."):format(n, plural(n, "Receipt"), vAt, commas(n * R.favor)),
      headline = ("Buy %d Forged Delivery %s"):format(n, plural(n, "Receipt")),
      body = ("From %s, %d Merchant's Favor each, %s in total. That Favor doesn't go to recipes: %s"):format(vAt, R.favor,
        commas(n * R.favor), TF.receiptWhy(g)) })
    step({ key = "crateReturn", npc = officer, what = "Crate Return",
      text = ("Use each receipt on an empty Waylaid Crate and hand the %d %s to %s: +%s rep."):format(n,
        plural(n, "Notarized Shipping Container"), officerAt, commas(n * R.rep)),
      headline = ("Hand in %d Notarized Shipping %s"):format(n, plural(n, "Container")),
      body = ("Use a Forged Delivery Receipt on an empty Waylaid Crate, then hand it to %s: Crate Return, +%d reputation each, any number of times."):format(officerAt, R.rep) })
  end
  if taken.special and chain.special and not chain.special.done then
    local c = chain.special
    local left = math.max(0, (c.writs or 3) - (c.have or 0))
    local honored = s.value < W().STARTS[6] and s.value + plan.chainLeft >= W().STARTS[6] and ", and you are Honored" or ""
    local text = c.need and ("Fulfil %d more %s for Special Deliveries: +4,000 rep%s."):format(left, plural(left, "writ"), honored)
      or ("Take Special Deliveries from %s and fulfil %d writs: +4,000 rep%s."):format(officerAt, left, honored)
    step({ key = "special", npc = officer, what = c.name, text = text, headline = c.need and ("Special Deliveries: %d more %s"):format(
      left, plural(left, "writ")) or "Take Special Deliveries",
      body = ("%s 30 Merchant's Favor too. Each writ counts once per character: the list has opened writs you haven't done, never sealed ones (a sealed writ could be one you've done)."):format(text) })
  end
  -- 4. each writ at its customer, zone by zone
  local rows = {}
  for _, p in ipairs(g.wp.picks) do rows[#rows + 1] = p.res end
  for _, res in ipairs(W().today(rows, g.wp, nil)) do
    if res.todo ~= "done" then
      local w = res.w
      step({ key = "writ", w = w, pin = function() W().waypoint(w) end,
        text = ("Hand in the %s writ to %s."):format(W().title(w), W().whereText(w)),
        headline = ("Hand in the %s writ"):format(W().title(w)),
        body = ("To %s, %s, once per character."):format(W().whereText(w), W().repText(w)) })
    end
  end
  -- 5. the recipes at their vendor, then the pet or mount
  for _, b in ipairs(g.recipes) do
    if not s.known[b.t.item] then
      local v = TF.vendorOf(b.t.item, side)
      local name = P().name(b.t)
      step({ key = "recipe", npc = v, what = name,
        text = ("Buy %s from %s (%d Favor)."):format(name, place(v) or "Vendor unknown", b.t.favor),
        headline = ("Buy %s"):format(name),
        body = ("From %s, %d Merchant's Favor. Needs %s."):format(place(v) or "Vendor unknown", b.t.favor,
          P().STANDINGS[b.t.standing]) })
    end
  end
  if g.goal and not g.goal.owned then
    local gg = g.goal.goal
    step({ key = "goal", text = ("Buy the %s for %s Favor (the vendor isn't in the data yet)."):format(gg.name, commas(gg.favor)),
      headline = ("Buy the %s"):format(gg.name),
      body = ("%s Merchant's Favor, at %s. The vendor isn't in the data yet."):format(commas(gg.favor),
        P().STANDINGS[gg.standing]) })
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The model for ns.focus.draw. o: TF.goals' o plus { goal (the key to show), picking (the choice is open), onPick,
-- onPlan, onSend, onDetails, detailsNote }

local function standingLine(s)
  local st = W().standingOf(s.value)
  local name = W().STANDINGS[st]
  local fav = s.favor and ("You have %s Merchant's Favor."):format(commas(s.favor))
    or "Merchant's Favor unknown: open the Currency tab once."
  return ("You are %s with %s. %s"):format(name, W().factionName(s.side), fav)
end

function TF.model(s, plan, o)
  o = o or {}
  local goals = o.goals or TF.goals(s, plan, o)
  if #goals == 0 and o.only then goals = TF.goals(s, plan) end
  local m = { title = "Merchant's Favor plan", detailsNote = o.detailsNote, onDetails = o.onDetails }
  if #goals == 0 then
    m.progress = { text = standingLine(s), now = 1, from = 0, to = 1, noMarks = true }
    m.main = { step = "Done", headline = "Nothing left to get",
      body = "You know every Favor recipe you want for your professions and have the pet and the mount.",
      buttons = { { label = "Customize selection", style = "normal", fn = o.onCustomize } } }
    return m, goals
  end
  local byKey = {}
  for _, g in ipairs(goals) do byKey[g.key] = g end
  local pickedKey = byKey[o.goal or ""] and o.goal or goals.cheapest
  local g = byKey[pickedKey]
  if o.picking or not byKey[o.goal or ""] then
    -- step 1: the goal
    local lo = W().STARTS[W().standingOf(s.value)]
    local top = W().STARTS[math.min(8, W().standingOf(s.value) + 1)]
    m.progress = { text = standingLine(s), now = s.value - lo, from = 0, to = math.max(1, top - lo), noMarks = true }
    local rows = {}
    for _, x in ipairs(goals) do
      local bits = {}
      if x.repNeed > 0 then bits[#bits + 1] = ("%s reputation: %d %s"):format(commas(x.repNeed), x.wp.writs, plural(x.wp.writs, "writ"))
      else bits[#bits + 1] = ("%s is enough"):format(W().STANDINGS[W().standingOf(s.value)]) end
      if x.fp.crates > 0 then bits[#bits + 1] = ("%d %s for %s Favor"):format(x.fp.crates, plural(x.fp.crates, "crate"), commas(x.favorNeed)) end
      local note = table.concat(bits, ", ") .. "."
      if x.unpriced then note = note .. " No full price: " .. x.unpriced .. "." end
      rows[#rows + 1] = { label = x.label, amount = not x.unpriced and x.gold or nil, amountText = "no price",
        note = note, picked = x.key == pickedKey, fn = o.onPick and function() o.onPick(x.key) end }
    end
    local c = byKey[goals.cheapest]
    local verdict = c.unpriced and "Scan the auction house: no goal has a full price yet."
      or ("Cheapest: %s, %s. %s"):format(c.short, ns.money(c.gold, true), TF.priceAge(c))
    m.main = { step = "Step 1: pick the goal", headline = "Where do you want to get to?",
      choice = { rows = rows, verdict = verdict },
      buttons = { { label = "Plan this goal", fn = o.onPlan and function() o.onPlan(pickedKey) end },
        { label = "Customize selection", style = "normal", fn = o.onCustomize,
          tip = { "Customize selection", "Every Merchant's Favor recipe for your professions, by profession, with its Favor and standing: tick what to include, or a whole profession. The goals and the plan count only those." } },
        TF.recalcButton(o, g) } }
    return m, goals
  end
  -- step 2 on: the path
  local steps = TF.steps(s, plan, g)
  local have, need = s.favor or 0, g.favor
  if g.repNeed > 0 then
    local target = W().STARTS[g.standing]
    local lo = W().STARTS[W().standingOf(s.value)]
    m.progress = { text = ("Goal: %s. %s reputation to %s; %s of %s Merchant's Favor."):format(g.short, commas(g.repNeed),
        W().STANDINGS[g.standing], commas(have), commas(need)),
      now = s.value, from = lo, to = math.max(lo + 1, target), noMarks = true }
  else
    m.progress = { text = ("Goal: %s. You have %s of %s Merchant's Favor."):format(g.short, commas(have), commas(need)),
      now = math.min(have, need), from = 0, to = math.max(1, need), noMarks = true }
  end
  if #steps == 0 then
    m.main = { step = "Done", headline = "You have reached the goal",
      buttons = { { label = "Pick another goal", style = "normal", fn = o.onPick and function() o.onPick(nil, true) end } } }
    return m, goals, steps
  end
  local first = steps[1]
  m.main = { step = ("Step 1 of %d: %s"):format(#steps, first.key == "ah" and "buy" or "go"), headline = first.headline,
    body = first.body, buttons = {} }
  if first.send then
    m.main.buttons[#m.main.buttons + 1] = { label = "Add to the AH list", fn = o.onSend and function(button) o.onSend(first.buy, button) end,
      tip = { "Add to the AH list", ("Puts everything on EverlookDB Auctions' shopping list \"%s\"."):format(TF.LIST) } }
  end
  if first.npc or first.pin then
    m.main.buttons[#m.main.buttons + 1] = { label = "Map", style = "normal",
      fn = first.pin or function() ns.map.pin(first.npc, { why = "Go to", what = first.what, source = m.title }) end }
  end
  m.main.buttons[#m.main.buttons + 1] = { label = "Change goal", style = "normal", fn = o.onPick and function() o.onPick(nil, true) end }
  m.main.buttons[#m.main.buttons + 1] = TF.recalcButton(o, g)
  local age = TF.priceAge(g)
  if age ~= "" then m.main.body = (m.main.body and (m.main.body .. "\n") or "") .. age end
  -- the two crate mixes side by side (crates, gold, hours), the one in the plan first, and a button to switch
  local alt = g.fpAlt
  if alt and g.fp.crates > 0 and alt.crates > 0 and alt.crates ~= g.fp.crates and not alt.short then
    local cur, other = TF.mixText(g.fp), TF.mixText(alt)
    m.main.mix = g.fast and ("Fewest hours: %s. Cheapest at your time value: %s."):format(cur, other)
      or ("Crates at your time value (%s per 10 min): %s. Fewest hours: %s."):format(ns.money((tonumber(ns.settings().timeGold) or 0) * 10000, true), cur, other)
    m.main.body = (m.main.body and (m.main.body .. "\n") or "") .. m.main.mix
    m.main.buttons[#m.main.buttons + 1] = { label = g.fast and "Use the cheapest crates" or "Use fewer crates", style = "normal",
      fn = o.onMix and function() o.onMix(not g.fast) end,
      tip = { g.fast and "Use the cheapest crates" or "Use fewer crates", g.fast
        and "Plans the crates by gold, counting your time at the value set in Settings (Value my time)."
        or "Plans the crates that take the least time: fewer crates and fewer crafts, more gold." } }
  end
  m.next = {}
  for i = 2, math.min(#steps, 4) do
    local e = steps[i]
    m.next[#m.next + 1] = { text = e.text, npc = e.npc, pin = e.pin, what = e.what }
  end
  if #steps > 4 then m.nextMore = #steps - 4 end
  return m, goals, steps
end

---------------------------------------------------------------------------------------------------------------------
-- Customize selection: every Favor recipe for this character's professions, grouped by profession, each with an
-- Include tick box; each profession has one too. The rule sets the start; the player's picks
-- (EverlookCraftChar.favorPicks) win. The rows are built once and reused (VList); a tick repaints the list and the
-- two lines over it, nothing per frame.

-- s, plan: TradePlan's read and compute. Returns { groups = { { skill, name, rank, icon, rows, total (not learned),
-- included (of those), favor (their Favor), learned, suggested (not learned, the rule's) } } (by name), rows = { { t,
-- name, prof, skill, favor, standing, reason, want, suggested, known, item (what the tooltip shows) } } (by
-- profession, then learned last, standing, Favor and name), want (included, not learned), favor
-- (their Favor), standing (the highest they need), changed (recipes that differ from the rule) }
function TF.selection(s, plan)
  local out = { rows = {}, groups = {}, want = 0, favor = 0, standing = 0, changed = 0 }
  local picks = s.picks or {}
  local bySkill = {}
  for _, t in ipairs(P().recipes()) do
    if s.profs[t.skill] then
      local suggested, _, reason = P().worthIt(t)
      local want = P().wanted(t, picks)
      local made = t.r and t.r.creates
      local r = { t = t, name = (P().name(t):gsub("^%a+: ", "")), prof = ns.profName(t.skill), skill = t.skill,
        favor = t.favor, standing = t.standing, reason = reason, want = want, suggested = suggested,
        known = s.known[t.item] or false, item = (made and made ~= 0) and made or t.item }
      out.rows[#out.rows + 1] = r
      local g = bySkill[t.skill]
      if not g then
        g = { skill = t.skill, name = r.prof, rank = s.profs[t.skill].rank or 0, icon = ns.profIcon(t.skill), rows = {},
          total = 0, included = 0, favor = 0, learned = 0, suggested = 0 }
        bySkill[t.skill] = g
        out.groups[#out.groups + 1] = g
      end
      g.rows[#g.rows + 1] = r
      if r.known then g.learned = g.learned + 1
      else
        g.total = g.total + 1
        if suggested then g.suggested = g.suggested + 1 end
        if want ~= suggested then out.changed = out.changed + 1 end
        if want then
          g.included, g.favor = g.included + 1, g.favor + t.favor
          out.want, out.favor = out.want + 1, out.favor + t.favor
          out.standing = math.max(out.standing, t.standing)
        end
      end
    end
  end
  -- not by included: the list keeps a row in its place when it is ticked (TF.customItems splits included and not)
  local function before(a, b)
    if a.known ~= b.known then return not a.known end
    if a.standing ~= b.standing then return a.standing < b.standing end
    if a.favor ~= b.favor then return a.favor < b.favor end
    return a.name < b.name
  end
  table.sort(out.groups, function(a, b) return a.name < b.name end)
  for _, g in ipairs(out.groups) do table.sort(g.rows, before) end
  table.sort(out.rows, function(a, b)
    if a.prof ~= b.prof then return a.prof < b.prof end
    return before(a, b)
  end)
  return out
end

-- a profession's tick box: true (all it still has to learn included), false (none) or "mixed"
function TF.groupState(g)
  if g.total == 0 or g.included == 0 then return false end
  return g.included == g.total or "mixed"
end

-- the summary line over the list
function TF.selectionLine(sel)
  if sel.want == 0 then return "No recipe included: the goals are the pet and the mount only." end
  return ("You include %d %s: %s Merchant's Favor in total, needs %s."):format(sel.want, plural(sel.want, "recipe"),
    commas(sel.favor), P().STANDINGS[sel.standing] or "Neutral")
end

-- what getting them costs: the recipes goal's plan (TF.goals), in crates, writs and gold
function TF.selectionCost(goals)
  local g
  for _, x in ipairs(goals or {}) do if x.key == "recipes" then g = x end end
  if not (g and g.fp) then return nil end
  if g.unpriced then return ("The plan for them has no full price yet: %s."):format(g.unpriced) end
  local parts = {}
  if g.fp.crates > 0 then parts[#parts + 1] = ("%d %s"):format(g.fp.crates, plural(g.fp.crates, "crate")) end
  if g.wp.writs > 0 then parts[#parts + 1] = ("%d %s"):format(g.wp.writs, plural(g.wp.writs, "writ")) end
  if (g.wp.receipts or 0) > 0 then parts[#parts + 1] = ("%d %s"):format(g.wp.receipts, plural(g.wp.receipts, "receipt")) end
  if #parts == 0 then return "The plan for them: you have the Favor and the standing." end
  return ("The plan for them: %s, %s in total."):format(table.concat(parts, ", "), ns.money(g.gold, true))
end

-- the list's lines: { kind = "prof", g } | { kind = "recipe", r, g } | { kind = "other", g, n (recipes behind it) }.
-- view = { open = { [skill] = true }, other = { [skill] = true (shown) }, top = { [recipe item] = true } (shown above
-- "the other N", fixed while the list is open so a tick never moves a row away) }
function TF.customItems(sel, view)
  local out = {}
  for _, g in ipairs(sel.groups) do
    out[#out + 1] = { kind = "prof", g = g }
    if view.open[g.skill] then
      local top, rest = {}, {}
      for _, r in ipairs(g.rows) do
        if view.top[r.t.item] then top[#top + 1] = r else rest[#rest + 1] = r end
      end
      if #top == 0 then top, rest = rest, {} end
      for _, r in ipairs(top) do out[#out + 1] = { kind = "recipe", r = r, g = g } end
      if #rest > 0 then
        out[#out + 1] = { kind = "other", g = g, n = #rest }
        if view.other[g.skill] then
          for _, r in ipairs(rest) do out[#out + 1] = { kind = "recipe", r = r, g = g } end
        end
      end
    end
  end
  return out
end

-- the view when the list opens: a profession opens when it has recipes included; those show first, the rest behind
-- "Show the other N recipes"
function TF.customView(sel)
  local view = { open = {}, other = {}, top = {} }
  for _, g in ipairs(sel.groups) do
    view.open[g.skill] = g.included > 0
    for _, r in ipairs(g.rows) do if r.want and not r.known then view.top[r.t.item] = true end end
  end
  return view
end

local function rgbaOr(c) return c[1], c[2], c[3], c[4] or 1 end

local function sound()
  if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856, "SFX") end
end

-- Shift: the item's link in chat; Ctrl: try it on (the game's own modified click). True when it was one of these.
local function itemClick(id)
  local ctrl = IsControlKeyDown and IsControlKeyDown()
  local shift = IsShiftKeyDown and IsShiftKeyDown()
  if not (ctrl or shift) then return false end
  local link = ns.plain(ns.itemLink(id))
  if not link then
    local name, _, q = ns.itemInfo(id)
    link = name and ("|cff%s|Hitem:%d::::::::::::|h[%s]|h|r"):format(ns.qualityColor(q), id, name) or nil
  end
  if not link then return true end
  if ctrl then
    if HandleModifiedItemClick then pcall(HandleModifiedItemClick, link)
    elseif DressUpItemLink then pcall(DressUpItemLink, link) end
  elseif ChatEdit_InsertLink then
    pcall(ChatEdit_InsertLink, link)
  end
  return true
end

-- the game's tooltip of what the recipe makes (an enchant: its formula), then what a click does
local function itemTooltip(owner, r, clickLine)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if not pcall(GameTooltip.SetItemByID, GameTooltip, r.item) then GameTooltip:AddLine(r.name, 1, 1, 1) end
  GameTooltip:AddLine(" ")
  if clickLine then GameTooltip:AddLine(clickLine, 0.35, 0.66, 1) end
  GameTooltip:AddLine("Shift-click: link it in chat. Ctrl-click: try it on.", 0.55, 0.58, 0.64, true)
  GameTooltip:Show()
end

local function suggestedLine(r)
  return ("Suggested: %s (%s)."):format(r.suggested and "include" or "leave out", r.reason)
end

-- A tick box with its label, "Include": ticked, unticked or mixed (a bar). Lit on hover; onClick(self).
local function TickBox(parent, T, onClick)
  local UI = LibStub("EverlookUI-1")
  local U = UI.Util
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(92, 28)
  b.hl = U.Round(b, 4, "BACKGROUND")
  b.hl:SetAllPoints(b)
  b.hl:SetVertexColor(rgbaOr(T.surfaceHi))
  b.hl:Hide()
  b.box = CreateFrame("Frame", nil, b)
  b.box:SetSize(18, 18)
  b.box:SetPoint("LEFT", 8, 0)
  b.fill, b.edge = U.RoundBox(b.box, 4, T.bg, T.border, "ARTWORK")
  b.check = b.box:CreateTexture(nil, "OVERLAY")
  b.check:SetSize(14, 14)
  b.check:SetPoint("CENTER")
  UI.SetIcon(b.check, "check")
  b.check:SetVertexColor(rgbaOr(T.onAccent))
  b.dash = U.Solid(b.box, "OVERLAY", rgbaOr(T.onAccent))
  b.dash:SetSize(8, 2)
  b.dash:SetPoint("CENTER")
  b.label = UI.Text(b, T.font + 1, T.text)
  b.label:SetPoint("LEFT", b.box, "RIGHT", 7, 0)
  b.label:SetText("Include")
  function b:SetState(on)
    self.state = on
    local lit = on ~= false
    self.fill:SetVertexColor(rgbaOr(lit and T.accentFill or T.bg))
    self.edge:SetVertexColor(rgbaOr(lit and T.accent or (self.hover and T.accent or T.muted)))
    self.check:SetShown(on == true)
    self.dash:SetShown(on == "mixed")
    self.label:SetTextColor(rgbaOr(lit and T.text or T.muted))
  end
  b:SetScript("OnEnter", function(self)
    self.hover = true
    self.hl:Show()
    self:SetState(self.state)
    if self.tip then self.tip(self) end
  end)
  b:SetScript("OnLeave", function(self)
    self.hover = false
    self.hl:Hide()
    self:SetState(self.state)
    GameTooltip:Hide()
  end)
  b:SetScript("OnClick", function(self) onClick(self) end)
  b:SetState(false)
  return b
end

local ROWH, GAP, INSET = 40, 4, 18
local STAND_R, FAVOR_R, COLW = -206, -112, 84

-- the list's frame over the plan's host (made once)
local function customFrame(f)
  local fo = f.focus
  if fo.custom then return fo.custom end
  local T = f.T or ns.widgets.theme()
  local UI = LibStub("EverlookUI-1")
  local c = CreateFrame("Frame", nil, f)
  c:SetAllPoints(fo.host)
  c.eluiTheme = T
  c.title = UI.Text(c, T.fontTitle + 1, T.text)
  c.title:SetPoint("TOPLEFT", 18, -12)
  c.title:SetText("Customize selection")
  c.line = UI.Text(c, T.font + 1, T.text)
  c.line:SetPoint("TOPLEFT", 18, -42)
  c.line:SetPoint("RIGHT", c, "RIGHT", -18, 0)
  c.line:SetJustifyH("LEFT")
  c.cost = UI.Text(c, T.font + 1, T.muted)
  c.cost:SetPoint("TOPLEFT", 18, -62)
  c.cost:SetPoint("RIGHT", c, "RIGHT", -18, 0)
  c.cost:SetJustifyH("LEFT")
  -- your ticks are saved as you make them (per character); this plans them: the "your chosen recipes" goal
  c.done = UI.Button(c, "Save and plan", function(self)
    local n = c.sel and c.sel.want or 0
    ns.settings().tradeGoal = P().customized() and "recipes" or nil
    TF.state.customizing, TF.state.pending = false, nil
    TF.state.picking = not P().customized()
    c.view = nil
    TF.gen = TF.gen + 1
    TF.paint(f)
    ns.cheer({ button = self, done = "Saved", ok = true, icon = "check", title = "Saved",
      who = P().customized() and ("Planning your %d chosen %s"):format(n, plural(n, "recipe")) or "Planning the suggested recipes",
      place = "Kept for this character. Customize selection changes it." })
  end, 120, "accent")
  c.done:SetPoint("TOPRIGHT", -18, -10)
  c.done:SetHeight(26)
  c.done:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Save and plan", 1, 1, 1)
    GameTooltip:AddLine("Your ticks are kept for this character. This opens the plan for them: the crates, the auction house list and the steps.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  c.done:SetScript("OnLeave", function() GameTooltip:Hide() end)
  c.reset = UI.Button(c, "Back to suggested", function(self)
    local n = c.sel and c.sel.changed or 0
    P().resetPicks()
    TF.gen = TF.gen + 1
    sound()
    self:SetText("Suggested \226\156\147")
    ns.print(("Customize selection: back to the suggested recipes (%d %s undone)."):format(n, plural(n, "recipe")))
    if C_Timer then C_Timer.After(1.5, function() self:SetText("Back to suggested") end) end
    c.view = nil
    TF.paintCustom(f)
  end, 150)
  c.reset:SetPoint("RIGHT", c.done, "LEFT", -8, 0)
  c.reset:SetHeight(26)
  c.reset:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Back to suggested", 1, 1, 1)
    GameTooltip:AddLine("Undoes your ticks, professions included: the recipes worth buying at the level cap again.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  c.reset:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local y = -92
  local head = UI.Text(c, T.fontSmall + 1, T.muted)
  head:SetPoint("TOPLEFT", 18 + INSET + 52, y)
  head:SetText("Recipe")
  local function colHead(text, right)
    local h = UI.Text(c, T.fontSmall + 1, T.muted)
    h:SetWidth(COLW)
    h:SetJustifyH("RIGHT")
    h:SetText(text)
    h.right = right
    return h
  end
  c.headS = colHead("Standing", STAND_R)
  c.headF = colHead("Favor", FAVOR_R)
  -- over the rows' columns: the rows are narrower by the scroll bar while the list scrolls
  function c:PlaceHeads(scrolls)
    local bar = scrolls and ((UI.SCROLLBAR_W or 12) + 4) or 0
    for _, h in ipairs({ self.headS, self.headF }) do
      h:ClearAllPoints()
      h:SetPoint("TOPRIGHT", self, "TOPRIGHT", h.right - 14 - bar, y)
    end
  end

  local function toggleRecipe(r)
    if not r or r.known then return end
    P().setPick(r.t.item, not r.want)
    TF.gen = TF.gen + 1
    sound()
    TF.paintCustom(f, true)
  end
  local function toggleProf(g)
    local st = TF.groupState(g)
    P().setProfession(g.skill, st == false, c.s and c.s.known)
    TF.gen = TF.gen + 1
    sound()
    TF.paintCustom(f, true)
  end
  local function profTip(self)
    local g = self.g
    if not g then return end
    local st = TF.groupState(g)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if st == false then
      GameTooltip:AddLine("Include in the plan", 1, 1, 1)
      GameTooltip:AddLine(g.suggested > 0 and ("%s's %d suggested %s."):format(g.name, g.suggested, plural(g.suggested, "recipe"))
        or ("All %d %s recipes you don't know."):format(g.total, g.name), 0.8, 0.8, 0.8, true)
    else
      GameTooltip:AddLine("Leave out of the plan", 1, 1, 1)
      GameTooltip:AddLine(("All %d %s recipes you don't know."):format(g.total, g.name), 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
  end
  local function recipeTip(self)
    local r = self.r
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(r.want and "Leave out of the plan" or "Include in the plan", 1, 1, 1)
    GameTooltip:AddLine(suggestedLine(r), 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end

  c.list = ns.widgets.VList(c, T, ROWH, function(list)
    local row = ns.widgets.RowCard(list, T)
    -- a profession
    row.chev = row:CreateTexture(nil, "ARTWORK")
    row.chev:SetSize(12, 12)
    row.chev:SetPoint("LEFT", 10, 0)
    row.chev:SetVertexColor(rgbaOr(T.text))
    row.picon = row:CreateTexture(nil, "ARTWORK")
    row.picon:SetSize(24, 24)
    row.picon:SetPoint("LEFT", 30, 0)
    row.pname = UI.Text(row, T.fontTitle, T.gold)
    row.pname:SetPoint("LEFT", 62, 0)
    row.count = UI.Text(row, T.font + 1, T.muted)
    row.count:SetWidth(200)
    row.count:SetJustifyH("RIGHT")
    row.count:SetPoint("RIGHT", row, "RIGHT", STAND_R, 0)
    -- a recipe
    row.icon = CreateFrame("Button", nil, row)
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", INSET + 10, 0)
    row.icon:RegisterForClicks("LeftButtonUp")
    row.icon.tex = row.icon:CreateTexture(nil, "ARTWORK")
    row.icon.tex:SetAllPoints(row.icon)
    row.icon:SetScript("OnEnter", function(self)
      local it = row.item
      if it and it.r then itemTooltip(self, it.r) end
    end)
    row.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon:SetScript("OnClick", function()
      local it = row.item
      if it and it.r then itemClick(it.r.item) end
    end)
    row.name = UI.Text(row, T.font + 1, T.text)
    row.name:SetPoint("TOPLEFT", INSET + 50, -6)
    row.name:SetPoint("RIGHT", row, "RIGHT", STAND_R - COLW - 12, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.why = UI.Text(row, T.fontSmall + 1, T.muted)
    row.why:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.why:SetPoint("RIGHT", row, "RIGHT", STAND_R - COLW - 12, 0)
    row.why:SetJustifyH("LEFT")
    row.why:SetWordWrap(false)
    row.standing = UI.Text(row, T.font, T.muted)
    row.standing:SetWidth(COLW)
    row.standing:SetJustifyH("RIGHT")
    row.standing:SetPoint("RIGHT", row, "RIGHT", STAND_R, 0)
    row.favor = UI.Text(row, T.font + 1, T.text)
    row.favor:SetWidth(COLW)
    row.favor:SetJustifyH("RIGHT")
    row.favor:SetPoint("RIGHT", row, "RIGHT", FAVOR_R, 0)
    row.learned = UI.Text(row, T.font, T.muted)
    row.learned:SetPoint("LEFT", row, "RIGHT", -96, 0)
    row.learned:SetText("Learned")
    row.box = TickBox(row, T, function(self)
      local it = row.item
      if not it then return end
      if it.kind == "prof" then toggleProf(it.g) else toggleRecipe(it.r) end
    end)
    row.box:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    -- "Show the other N recipes"
    row.moreIcon = row:CreateTexture(nil, "ARTWORK")
    row.moreIcon:SetSize(12, 12)
    row.moreIcon:SetPoint("LEFT", INSET + 18, 0)
    row.moreIcon:SetVertexColor(rgbaOr(T.accent))
    row.more = UI.Text(row, T.font + 1, T.accent)
    row.more:SetPoint("LEFT", row.moreIcon, "RIGHT", 8, 0)
    row:SetScript("OnClick", function(self)
      local it = self.item
      if not it then return end
      if it.kind == "prof" then
        c.view.open[it.g.skill] = not c.view.open[it.g.skill]
        TF.paintCustom(f, true)
      elseif it.kind == "other" then
        c.view.other[it.g.skill] = not c.view.other[it.g.skill]
        TF.paintCustom(f, true)
      elseif it.r and not itemClick(it.r.item) then
        toggleRecipe(it.r)
      end
    end)
    row:HookScript("OnEnter", function(self)
      local it = self.item
      if not it then return end
      if it.kind == "recipe" then
        itemTooltip(self, it.r, not it.r.known and ("Click: " .. (it.r.want and "leave it out of the plan" or "include it in the plan")) or nil)
        return
      end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if it.kind == "prof" then
        local open = c.view.open[it.g.skill]
        GameTooltip:AddLine(("%s: %d of %d included"):format(it.g.name, it.g.included, it.g.total), 1, 1, 1)
        GameTooltip:AddLine(open and "Click: hide its recipes." or "Click: show its recipes.", 0.8, 0.8, 0.8, true)
      else
        GameTooltip:AddLine(c.view.other[it.g.skill] and "Hide the other recipes" or "Show the other recipes", 1, 1, 1)
        GameTooltip:AddLine("The recipes the plan left out when this list opened, and the ones you know.", 0.8, 0.8, 0.8, true)
      end
      GameTooltip:Show()
    end)
    row:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return row
  end, function(row, it)
    local isProf, isRecipe = it.kind == "prof", it.kind == "recipe"
    row.bg:ClearAllPoints()
    row.bg:SetPoint("TOPLEFT", isProf and 0 or INSET, 0)
    row.bg:SetPoint("BOTTOMRIGHT", 0, 0)
    row:SetBase(isRecipe and T.surface or (isProf and T.card or { 0, 0, 0, 0 }))
    for _, k in ipairs({ "chev", "picon", "pname", "count" }) do row[k]:SetShown(isProf) end
    for _, k in ipairs({ "icon", "name", "why", "standing" }) do row[k]:SetShown(isRecipe) end
    row.more:SetShown(it.kind == "other")
    row.moreIcon:SetShown(it.kind == "other")
    row.learned:SetShown(isRecipe and it.r.known)
    row.favor:SetShown(isProf or isRecipe)
    if isProf then
      local g = it.g
      local open = c.view.open[g.skill]
      UI.SetIcon(row.chev, open and "chevron" or "chevron-right")
      row.picon:SetTexture(g.icon)
      row.picon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      row.pname:SetText(("%s %d"):format(g.name, g.rank))
      row.count:SetText(g.total > 0 and ("%d of %d included"):format(g.included, g.total) or "all learned")
      row.favor:SetText(("%s Favor"):format(commas(g.favor)))
      row.favor:SetTextColor(rgbaOr(g.included > 0 and T.text or T.muted))
      row.box.g, row.box.tip = g, profTip
      row.box:SetShown(g.total > 0)
      row.box:SetState(TF.groupState(g))
      return
    end
    if it.kind == "other" then
      local shown = c.view.other[it.g.skill]
      UI.SetIcon(row.moreIcon, shown and "chevron" or "chevron-right")
      row.more:SetText(("%s the other %d %s"):format(shown and "Hide" or "Show", it.n, plural(it.n, "recipe")))
      row.box:Hide()
      return
    end
    local r = it.r
    local _, icon = ns.itemInfo(r.item)
    if icon == 134400 then c.pending = true end
    ns.widgets.SetAnyIcon(row.icon.tex, icon, T)
    row.name:SetText(r.name)
    local why = r.reason
    if not r.known and r.want ~= r.suggested then why = why .. DOT .. "your pick" end
    row.why:SetText(why)
    row.standing:SetText(P().STANDINGS[r.standing] or "")
    row.favor:SetText(("%d Favor"):format(r.favor))
    local on = r.want and not r.known
    local a = on and 1 or 0.45
    row.icon.tex:SetAlpha(a)
    row.icon.tex:SetDesaturated(not on)
    row.name:SetTextColor(rgbaOr(on and T.text or T.muted))
    row.name:SetAlpha(on and 1 or 0.75)
    row.why:SetAlpha(a + 0.2)
    row.standing:SetAlpha(a)
    row.favor:SetAlpha(a)
    row.favor:SetTextColor(rgbaOr(T.text))
    row.box.r, row.box.tip = r, recipeTip
    row.box:SetShown(not r.known)
    row.box:SetState(r.want and true or false)
  end, GAP, "No Favor recipes for your professions.")
  c.list:SetPoint("TOPLEFT", 14, y - 18)
  c.list:SetPoint("BOTTOMRIGHT", -14, 26)
  c.more = UI.Text(c, T.fontSmall + 1, T.muted)
  c.more:SetPoint("BOTTOM", c, "BOTTOM", 8, 6)
  c.moreIcon = c:CreateTexture(nil, "ARTWORK")
  c.moreIcon:SetSize(12, 12)
  c.moreIcon:SetPoint("RIGHT", c.more, "LEFT", -4, 0)
  c.moreIcon:SetVertexColor(rgbaOr(T.muted))
  local render = c.list.Render
  c.list.Render = function(self)
    render(self)
    local below = #self.items - self.offset - self:Visible()
    if below > 0 then c.more:SetText(("%d more"):format(below)); UI.SetIcon(c.moreIcon, "chevron")
    elseif self.offset > 0 then c.more:SetText("more above"); UI.SetIcon(c.moreIcon, "chevron-up") end
    c.more:SetShown(below > 0 or self.offset > 0)
    c.moreIcon:SetShown(below > 0 or self.offset > 0)
  end
  fo.custom = c
  return c
end

-- draw the list: keep the scroll place when a tick or a chevron changed it
function TF.paintCustom(f, keep)
  local c = customFrame(f)
  local s = P().read()
  local plan = P().compute(s)
  local sel = TF.selection(s, plan)
  c.s, c.sel = s, sel
  c.view = c.view or TF.customView(sel)
  c.line:SetText(TF.selectionLine(sel) .. (sel.changed > 0 and ("  Your own ticks: %d %s."):format(sel.changed,
    plural(sel.changed, "recipe")) or ""))
  local cost = sel.want > 0 and TF.selectionCost(TF.goalsNow(s, plan, "recipes")) or nil
  c.cost:SetText(cost or "")
  c.reset:SetEnabled(sel.changed > 0 or P().customized())
  c.pending = false
  c.items = TF.customItems(sel, c.view)
  c.list:SetItems(c.items, keep)
  c:PlaceHeads(#c.items > c.list:Visible())
end

-- an icon the game hadn't loaded yet arrives: repaint the open list once things settle (a list asks for many at once)
local iconsSoon = false
ns.on("GET_ITEM_INFO_RECEIVED", function()
  if iconsSoon then return end
  for _, f in ipairs({ rawget(_G, "EverlookCraftTradePlan"), rawget(_G, "EverlookCraftWrits") }) do
    local c = f and f.focus and f.focus.custom
    if c and c.pending and c:IsShown() then
      iconsSoon = true
      C_Timer.After(0.3, function()
        iconsSoon = false
        if c:IsShown() and c.pending then c.pending = false; c.list:Render() end
      end)
      return
    end
  end
end)

---------------------------------------------------------------------------------------------------------------------
-- The windows' side: one state for both (the goal is saved; "picking" is the open choice)

TF.state = { picking = false, pending = nil, customizing = false }

-- the model for the game now, with the clicks wired to redraw(): model, goals, steps
function TF.live(redraw, onDetails, detailsNote)
  local s = P().read()
  local plan = P().compute(s)
  local set = ns.settings()
  local st = TF.state
  local picking = st.picking or set.tradeGoal == nil
  local goals = TF.goalsNow(s, plan, not picking and set.tradeGoal or nil)
  local byKey = false
  for _, g in ipairs(goals) do if g.key == set.tradeGoal then byKey = true end end
  if not picking and not byKey then picking, goals = true, TF.goalsNow(s, plan, nil) end
  return TF.model(s, plan, { goals = goals, goal = st.pending or set.tradeGoal, picking = picking,
    onDetails = onDetails, detailsNote = detailsNote,
    onPick = function(key, open)
      if open then st.picking, st.pending = true, nil else st.pending = key end
      redraw()
    end,
    onCustomize = function() st.customizing = true; redraw() end,
    -- Recalculate: plan again now with the prices you have (after an AH scan), and say what the goal costs now
    onRecalc = function(button, before)
      TF.gen = TF.gen + 1
      redraw()
      local now = TF.goalsNow(P().read(), P().compute(P().read()), not picking and set.tradeGoal or nil)
      local g
      for _, x in ipairs(now) do if x.key == (st.pending or set.tradeGoal or now.cheapest) then g = x end end
      g = g or now[1]
      local after = g and not g.unpriced and g.gold or nil
      ns.cheer({ button = button and button.label and button or nil, ok = after ~= nil, icon = "check",
        title = after and (before and after ~= before and ("%s, was %s"):format(ns.money(after, true), ns.money(before, true))
          or ("Still %s"):format(ns.money(after, true))) or "No full price yet",
        who = "Recalculated with the prices you have now",
        place = after and TF.priceAge(g) or "Scan the auction house, then Recalculate.", done = "Recalculated", chime = false })
    end,
    onMix = function(quick) ns.settings().favorFast = quick or nil; TF.gen = TF.gen + 1; redraw() end,
    onPlan = function(key)
      set.tradeGoal, st.picking, st.pending = key, false, nil
      redraw()
    end,
    onSend = function(items, button)
      local ok, msg = Fv().sendList(TF.LIST, items, nil, { source = "EverlookDB Crafting \194\183 Merchant's Favor plan",
        why = ("Merchant's Favor plan for %s: writs, crates and their items"):format((UnitName and UnitName("player")) or "you") })
      if ok == nil then return end
      -- the coin sound, the button flashes "Added", and a card says where the list is (Map.lua's cheer)
      local api = rawget(_G, "EverlookDBAuctionsAPI")
      local openFn = api and (api.openShoppingList or api.openList)
      ns.cheer({ button = button and button.label and button or nil, ok = ok, icon = ok and "check" or "map",
        title = ok and "Added to your auction house list" or "Nothing added", who = ok and ('"%s"'):format(TF.LIST) or nil,
        place = ok and msg or tostring(msg), err = not ok and tostring(msg) or nil,
        dist = ok and (openFn and nil or "At the auction house: its Shopping tab") or nil,
        open = ok and openFn and { label = "Open list", fn = function() pcall(openFn, TF.LIST) end } or nil,
        done = ok and "Added" or "Not added", chime = ok })
    end })
end

-- Put the plan in a window (ns.widgets.Window): a host over its body and bars. o = { hide = { frames the details
-- view shows }, details (fn: draw the old view), note (what Show details holds) }. Call TF.paint(f) to draw.
function TF.attach(f, o)
  local host = CreateFrame("Frame", nil, f)
  host:SetPoint("TOPLEFT", 0, -(ns.widgets.HEAD - 6))
  host:SetPoint("BOTTOMRIGHT", 0, 12)
  host.eluiTheme = f.T
  local back = ns.widgets.SmallButton(f, "Back to the plan", function() f.focusDetails = false; TF.paint(f) end, 130)
  back:SetPoint("TOPRIGHT", -16, -(ns.widgets.HEAD - 30))
  f.focus = { host = host, back = back, hide = o.hide, details = o.details, note = o.note }
  f.focusDetails = false
  return host
end

local busy
function TF.paint(f)
  local fo = f and f.focus
  if not (fo and f:IsShown()) or busy then return end
  if ns.try(rawget(_G, "InCombatLockdown")) then TF.dirty = TF.dirty or {}; TF.dirty[f] = true return end
  local details = f.focusDetails
  local custom = TF.state.customizing and not details
  for _, fr in ipairs(fo.hide) do fr:SetShown(details) end
  fo.host:SetShown(not details and not custom)
  if fo.custom then fo.custom:SetShown(custom) end
  fo.back:SetShown(details)
  if f.footer then f.footer:SetShown(details) end
  if f.sub then f.sub:SetShown(details) end -- the plan's first line says the standing
  if details then fo.details() return end
  if custom then
    customFrame(f):Show()
    busy = true
    local ok, err = pcall(TF.paintCustom, f)
    busy = false
    if not ok then ns.print("Customize selection failed: " .. tostring(err)) end
    return
  end
  busy = true
  local ok, err = pcall(function()
    local m = TF.live(function() TF.paint(f) end, function() f.focusDetails = true; TF.paint(f) end, fo.note)
    if not m.detailsNote then m.detailsNote = fo.note end
    ns.focus.draw(fo.host, m, fo.host:GetWidth() > 0 and fo.host:GetWidth() or 720, 10)
  end)
  busy = false
  if not ok then ns.print("the Merchant's Favor plan failed: " .. tostring(err)) end
end

ns.on("PLAYER_REGEN_ENABLED", function()
  local d = TF.dirty
  TF.dirty = nil
  for f in pairs(d or {}) do TF.paint(f) end
end)

return TF
