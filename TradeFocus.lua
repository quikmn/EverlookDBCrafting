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
    add("recipes", st, nil, "The recipes worth buying: " .. names(plan.buy, 2), "the recipes worth buying")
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
  for _, g in ipairs(out) do
    g.repNeed = math.max(0, W().STARTS[g.standing] - s.value)
    if not o.only or o.only == g.key then
      g.wp = W().plan(wrows, g.repNeed, { have = have, qty = qty, steps = steps, crateCost = crateCost,
        labelDone = s.quests.label })
      g.favorNeed = math.max(0, g.favor - (s.favor or 0) - g.wp.favor)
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
    step({ key = "crates", npc = officer, what = "Waylaid Crates",
      text = ("Fill %d Waylaid %s and hand them in to %s."):format(crates, plural(crates, "Crate"), officerAt),
      headline = ("Fill %d Waylaid %s and hand them in"):format(crates, plural(crates, "Crate")),
      body = ("To %s.%s"):format(officerAt, first) })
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
      body = "You know every Favor recipe worth buying for your professions and have the pet and the mount." }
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
      buttons = { { label = "Plan this goal", fn = o.onPlan and function() o.onPlan(pickedKey) end } } }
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
-- The windows' side: one state for both (the goal is saved; "picking" is the open choice)

TF.state = { picking = false, pending = nil }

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
  for _, fr in ipairs(fo.hide) do fr:SetShown(details) end
  fo.host:SetShown(not details)
  fo.back:SetShown(details)
  if f.footer then f.footer:SetShown(details) end
  if f.sub then f.sub:SetShown(details) end -- the plan's first line says the standing
  if details then fo.details() return end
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
