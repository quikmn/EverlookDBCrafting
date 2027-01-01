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
      g.fp = Fv().plan(frows, g.favorNeed, { have = have, qty = qty, labelDone = s.quests.label,
        hired = not g.wp.hired and hired or nil })
      -- "You're Hired!" taken for reputation needs its crates bought too: at least that many in the crate plan
      local need = g.wp.hired and hired and (hired.crates + (s.quests.label and 0 or 1)) or 0
      if g.fp.crates < need then
        g.fp = Fv().plan(frows, need, { unit = "crates", have = have, qty = qty, labelDone = s.quests.label })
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
    tostring(s.quests.special), s.level or 0, TF.gen, math.floor((time and time() or 0) / 60), only or "*" }, ":")
  if memo and memo.key == key then return memo.goals end
  local goals = TF.goals(s, plan, { only = only })
  memo = { key = key, goals = goals }
  return goals
end
local prevStock = ns.onStock
ns.onStock = function() TF.gen = TF.gen + 1; if prevStock then prevStock() end end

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
  -- 3. the one-time quests the plan takes (taken before their crates and writs), then the crates: the Shipping Label
  -- comes with the first crate
  local function quest(key)
    for _, x in ipairs(g.wp.steps) do
      if x.step.key == key then
        for _, c in ipairs(plan.chain) do
          if c.key == key and not c.done then
            local t = ns.tradePlanWindow.stepText(c, s, plan)
            step({ key = key, npc = officer, what = c.name, text = t, headline = c.name, body = t })
          end
        end
      end
    end
  end
  quest("hired")
  local crates = g.fp.crates
  if crates > 0 then
    local first = not s.quests.label and " The first one gives the Shipping Label." or ""
    local why = TF.favorWhy(g)
    step({ key = "crates", npc = officer, what = "Waylaid Crates", why = why,
      text = ("Fill %d Waylaid %s for %s Favor (crates are its only source), %s, and hand them in to %s."):format(crates,
        plural(crates, "Crate"), commas(g.fp.favor), ns.money(g.fp.gold, true), officerAt),
      headline = ("Fill %d Waylaid %s and hand them in"):format(crates, plural(crates, "Crate")),
      body = ("To %s: %s Merchant's Favor for %s.%s %s"):format(officerAt, commas(g.fp.favor), ns.money(g.fp.gold, true), first, why) })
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
  quest("special")
  -- 4. each writ at its customer, zone by zone
  local rows = {}
  for _, p in ipairs(g.wp.picks) do rows[#rows + 1] = p.res end
  for _, res in ipairs(W().today(rows, g.wp, nil)) do
    if res.todo ~= "done" then
      local w = res.w
      step({ key = "writ", w = w, pin = function() W().waypoint(w) end,
        text = ("Hand in the %s writ to %s."):format(W().title(w), W().whereText(w)),
        headline = ("Hand in the %s writ"):format(W().title(w)),
        body = ("To %s, %s."):format(W().whereText(w), W().repText(w)) })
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
      or ("Cheapest: %s, %s."):format(c.short, ns.money(c.gold, true))
    m.main = { step = "Step 1: pick the goal", headline = "Where do you want to get to?",
      choice = { rows = rows, verdict = verdict },
      buttons = { { label = "Plan this goal", fn = o.onPlan and function() o.onPlan(pickedKey) end },
        { label = "Customize selection", style = "normal", fn = o.onCustomize,
          tip = { "Customize selection", "Every Merchant's Favor recipe for your professions, with its Favor and standing: say which you want. The goals and the plan count only those." } } } }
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
    m.main.buttons[#m.main.buttons + 1] = { label = "Add to the AH list", fn = o.onSend and function() o.onSend(first.buy) end,
      tip = { "Add to the AH list", ("Puts everything on EverlookDB Auctions' shopping list \"%s\"."):format(TF.LIST) } }
  end
  if first.npc or first.pin then
    m.main.buttons[#m.main.buttons + 1] = { label = "Map", style = "normal",
      fn = first.pin or function() ns.map.pin(first.npc, { why = "Go to", what = first.what, source = m.title }) end }
  end
  m.main.buttons[#m.main.buttons + 1] = { label = "Change goal", style = "normal", fn = o.onPick and function() o.onPick(nil, true) end }
  m.next = {}
  for i = 2, math.min(#steps, 4) do
    local e = steps[i]
    m.next[#m.next + 1] = { text = e.text, npc = e.npc, pin = e.pin, what = e.what }
  end
  if #steps > 4 then m.nextMore = #steps - 4 end
  return m, goals, steps
end

---------------------------------------------------------------------------------------------------------------------
-- Customize selection: every Favor recipe for this character's professions, want or don't want. The rule sets the
-- start; the player's picks (EverlookCraftChar.favorPicks) win. Built when the list opens, nothing per frame.

-- s, plan: TradePlan's read and compute. Returns { rows = { { t, name, prof, favor, standing, reason, want, suggested,
-- known } } (by profession, then standing, Favor and name), want (not learned), favor (their Favor), standing (the
-- highest they need), changed (picks that differ from the rule) }
function TF.selection(s, plan)
  local out = { rows = {}, want = 0, favor = 0, standing = 0, changed = 0 }
  local picks = s.picks or {}
  for _, t in ipairs(P().recipes()) do
    if s.profs[t.skill] then
      local suggested, _, reason = P().worthIt(t)
      local want = P().wanted(t, picks)
      local r = { t = t, name = (P().name(t):gsub("^%a+: ", "")), prof = ns.profName(t.skill), favor = t.favor,
        standing = t.standing, reason = reason, want = want, suggested = suggested, known = s.known[t.item] or false }
      out.rows[#out.rows + 1] = r
      if want ~= suggested then out.changed = out.changed + 1 end
      if want and not r.known then
        out.want, out.favor = out.want + 1, out.favor + t.favor
        out.standing = math.max(out.standing, t.standing)
      end
    end
  end
  table.sort(out.rows, function(a, b)
    if a.prof ~= b.prof then return a.prof < b.prof end
    if a.known ~= b.known then return not a.known end
    if a.want ~= b.want then return a.want end
    if a.standing ~= b.standing then return a.standing < b.standing end
    if a.favor ~= b.favor then return a.favor < b.favor end
    return a.name < b.name
  end)
  return out
end

-- the summary line over the list
function TF.selectionLine(sel)
  if sel.want == 0 then return "No recipe chosen: the goals are the pet and the mount only." end
  return ("You want %d %s: %s Merchant's Favor in total, needs %s."):format(sel.want, plural(sel.want, "recipe"),
    commas(sel.favor), P().STANDINGS[sel.standing] or "Neutral")
end

local function rgbaOr(c) return c[1], c[2], c[3], c[4] or 1 end

local function sound()
  if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856, "SFX") end
end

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
  c.line:SetPoint("TOPLEFT", 18, -38)
  c.line:SetPoint("RIGHT", c, "RIGHT", -18, 0)
  c.line:SetJustifyH("LEFT")
  c.done = UI.Button(c, "Back to the goals", function()
    sound()
    TF.state.customizing, TF.state.picking, TF.state.pending = false, true, nil
    TF.paint(f)
  end, 150)
  c.done:SetPoint("TOPRIGHT", -18, -10)
  c.done:SetHeight(26)
  c.reset = UI.Button(c, "Back to suggested", function(self)
    local n = c.sel and c.sel.changed or 0
    P().resetPicks()
    TF.gen = TF.gen + 1
    sound()
    self:SetText("Suggested \226\156\147")
    ns.print(("Customize selection: back to the suggested recipes (%d %s undone)."):format(n, plural(n, "pick")))
    if C_Timer then C_Timer.After(1.5, function() self:SetText("Back to suggested") end) end
    TF.paintCustom(f)
  end, 150)
  c.reset:SetPoint("RIGHT", c.done, "LEFT", -8, 0)
  c.reset:SetHeight(26)
  c.reset:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Back to suggested", 1, 1, 1)
    GameTooltip:AddLine("Undoes your picks: the recipes worth buying at the level cap again.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  c.reset:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local head = UI.Text(c, T.fontSmall + 1, T.muted)
  head:SetPoint("TOPLEFT", 18, -66)
  head:SetText("Recipe  \194\183  why")
  c.headR = UI.Text(c, T.fontSmall + 1, T.muted)
  c.headR:SetPoint("TOPRIGHT", -140, -66)
  c.headR:SetJustifyH("RIGHT")
  c.headR:SetText("Standing      Favor")
  local ROWH = 44
  c.list = ns.widgets.VList(c, T, ROWH, function(list)
    local r = ns.widgets.RowCard(list, T)
    r.name = UI.Text(r, T.font + 1, T.text)
    r.name:SetPoint("TOPLEFT", 12, -7)
    r.name:SetJustifyH("LEFT")
    r.why = UI.Text(r, T.fontSmall + 1, T.muted)
    r.why:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4)
    r.why:SetJustifyH("LEFT")
    r.favor = UI.Text(r, T.font + 1, T.text)
    r.favor:SetPoint("RIGHT", r, "RIGHT", -132, 0)
    r.favor:SetJustifyH("RIGHT")
    r.standing = UI.Text(r, T.font, T.muted)
    r.standing:SetPoint("RIGHT", r, "RIGHT", -200, 0)
    r.standing:SetJustifyH("RIGHT")
    r.toggle = ns.widgets.Chip(r, "Want", nil, 112)
    r.toggle:SetPoint("RIGHT", r, "RIGHT", -10, 0)
    r.toggle:SetHeight(26)
    r.toggle:SetScript("OnClick", function(self)
      local it = r.item
      if not it or it.known then return end
      P().setPick(it.t.item, not it.want)
      TF.gen = TF.gen + 1
      sound()
      TF.paintCustom(f, true)
    end)
    r.toggle:HookScript("OnEnter", function(self)
      local it = r.item
      if not it then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(it.known and "Learned" or (it.want and "Want" or "Don't want"), 1, 1, 1)
      GameTooltip:AddLine(it.known and "You know this recipe." or
        (it.want and "Click: don't want it. The plan leaves it out." or "Click: want it. The plan buys it."), 0.8, 0.8, 0.8, true)
      if not it.known then
        GameTooltip:AddLine(("Suggested: %s (%s)."):format(it.suggested and "want" or "don't want", it.reason), 0.8, 0.8, 0.8, true)
      end
      GameTooltip:Show()
    end)
    r.toggle:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return r
  end, function(r, it)
    r.name:SetText(it.name)
    r.name:SetWidth(math.max(120, r:GetWidth() - 340))
    local why = it.prof .. "  \194\183  " .. it.reason
    if not it.known and it.want ~= it.suggested then why = why .. "  \194\183  your pick" end
    r.why:SetText(why)
    r.why:SetWidth(math.max(120, r:GetWidth() - 340))
    r.standing:SetText(P().STANDINGS[it.standing] or "")
    r.favor:SetText(("%d Favor"):format(it.favor))
    if it.known then
      r.toggle:SetText("Learned")
      r.toggle:SetActive(false)
      r.toggle:Disable()
    else
      r.toggle:Enable()
      r.toggle:SetText(it.want and "Want" or "Don't want")
      r.toggle:SetActive(it.want)
    end
    r.name:SetTextColor(rgbaOr(it.known and T.muted or T.text))
  end, 4, "No Favor recipes for your professions.")
  c.list:SetPoint("TOPLEFT", 14, -84)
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

-- draw the list: keep the scroll place when a toggle changed it
function TF.paintCustom(f, keep)
  local c = customFrame(f)
  local s = P().read()
  local plan = P().compute(s)
  local sel = TF.selection(s, plan)
  c.sel = sel
  c.line:SetText(TF.selectionLine(sel) .. (sel.changed > 0 and ("  %d of your own %s."):format(sel.changed, plural(sel.changed, "pick")) or ""))
  c.reset:SetEnabled(sel.changed > 0)
  c.list:SetItems(sel.rows, keep)
end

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
    onPlan = function(key)
      set.tradeGoal, st.picking, st.pending = key, false, nil
      redraw()
    end,
    onSend = function(items)
      local ok, msg = Fv().sendList(TF.LIST, items, nil, { source = "EverlookDB Crafting \194\183 Merchant's Favor plan",
        why = ("Merchant's Favor plan for %s: writs, crates and their items"):format((UnitName and UnitName("player")) or "you") })
      if ok ~= nil then ns.print(ok and msg or ("couldn't make the list: " .. tostring(msg))) end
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
