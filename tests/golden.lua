-- Golden routes: the planner's routes for a fixed set of cases (the real recipe data, every material priced by a mock
-- auction house), checked line by line against tests/golden_routes.txt. A change that makes the planner faster must
-- leave these the same. Then the same routes worked out step by step (Plans.calculateAsync, as the game runs it:
-- a little per frame): it yields, gives the same route, and Cancel keeps the old one.
-- Write the file again (only when a route is meant to change): python -P tests/run.py --golden
local ROOT, WRITE = ...
local ADDON = "EverlookDBCrafting"
local ns = {}
local failures, passes = {}, 0

local function step(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passes = passes + 1
    print("  ok   " .. name)
  else
    failures[#failures + 1] = name .. ": " .. tostring(err)
    print("  FAIL " .. name .. "\n         " .. tostring(err))
  end
end
local function check(cond, msg) if not cond then error(msg, 2) end end
local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end

time = time or os.time
date = date or os.date
MOCK.secretsOn = false
MOCK.SetGroup(1)
local FACTION = "Alliance"
UnitFactionGroup = function() return FACTION, FACTION end
UnitLevel = function() return 60 end
MOCK.money = 1000 * 10000
GetMoney = function() return MOCK.money end
Settings = { RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end, RegisterAddOnCategory = function() end }
MOCK.skills = { { "Professions", true }, { "Tailoring", false, 168, 225 } }
GetNumSkillLines = function() return #MOCK.skills end
GetSkillLineInfo = function(i) local s = MOCK.skills[i]; if s then return s[1], s[2], nil, s[3], nil, nil, s[4] end end
GetRealmName = function() return "Mock Realm" end
IsShiftKeyDown = IsShiftKeyDown or function() return false end

local function loadToc()
  local env = setmetatable({}, { __index = _G, __newindex = function(_, k, v) _G[k] = v end })
  local toc = assert(io.open(ROOT .. "/" .. ADDON .. ".toc")):read("*a")
  for line in toc:gmatch("[^\r\n]+") do
    if not line:match("^%s*#") and line:match("%.lua%s*$") then
      local chunk, err = loadfile(ROOT .. "/" .. line:gsub("\\", "/"):gsub("%s+$", ""))
      if not chunk then error("syntax: " .. err) end
      setfenv(chunk, env)
      chunk(ADDON, ns)
    end
  end
end

-- { profession, from, to, settings, owned, faction, class (default Priest) }
local CASES = {
  { 197, 168, 225 }, { 197, 168, 230 }, { 197, 1, 300 }, { 197, 105, 230 }, { 197, 120, 200 },
  { 197, 1, 75, { ahPatterns = false, timeGold = 0 } },
  { 197, 150, 300, { buffer = true }, { [4306] = 200, [2589] = 60, [4339] = 10 } },
  { 197, 100, 250, nil, nil, "Horde" },
  { 164, 1, 300 }, { 165, 50, 250 }, { 171, 1, 300, { timeGold = 0 } }, { 202, 1, 300 }, { 333, 1, 300 },
  { 185, 1, 300 }, { 129, 1, 300 },
  { 171, 75, 275, { timeGold = 0 }, nil, nil, "WARLOCK" }, { 171, 75, 275, { timeGold = 0 }, nil, nil, "WARRIOR" },
}

local function f(x) if type(x) == "number" then return ("%.10g"):format(x) end return tostring(x) end
local function sig(rt)
  local out = {}
  local function add(s) out[#out + 1] = s end
  add(("%d-%d stall=%s total=%s"):format(rt.from, rt.to, f(rt.stall), f(rt.totals.total)))
  for _, k in ipairs({ "mats", "matsUnpriced", "patterns", "patternsUnknown", "fees", "feesUnknown" }) do add("  " .. k .. "=" .. f(rt.totals[k])) end
  for _, st in ipairs(rt.steps) do
    add(("  step %d %d-%d n=%d n90=%s each=%s need=%s green=%s early=%s pp=%s fee=%s"):format(st.spell, st.from, st.to, st.n,
      f(st.n90), f(st.each), f(st.need), f(st.green), f(st.early), f(st.patternPrice), f(st.fee)))
  end
  for _, x in ipairs(rt.raw) do add(("  raw %d %d %s"):format(x.id, x.n, f(x.price))) end
  for _, x in ipairs(rt.crafted) do add(("  made %d %d %d %d"):format(x.id, x.n, x.crafts, x.spell)) end
  for _, t in ipairs(rt.tools) do add(("  tool %s %s %s"):format(t.key, f(t.kind), f(t.item))) end
  for _, t in ipairs(rt.trainings) do add(("  train %d %s"):format(t.step, f(t.fee))) end
  local pf = rt.prefer or {}
  for _, x in ipairs(pf.kept or {}) do add(("  prefer over %d with %s extra=%s"):format(x.over, f(x.with), f(x.extra))) end
  for _, x in ipairs(pf.stayed or {}) do add(("  prefer kept %d cheaper=%s trip=%s nobetter=%s"):format(x.spell, f(x.cheaper), f(x.trip), f(x.noBetter))) end
  return table.concat(out, "\n")
end

local baseSettings
local function setCase(c)
  FACTION = c[6] or "Alliance"
  local s = ns.settings()
  for k, v in pairs(baseSettings) do s[k] = v end
  for k, v in pairs(c[4] or {}) do s[k] = v end
  MOCK.units.player.class = c[7] or "PRIEST"
  local owned = c[5] or {}
  ns.stock.owned = function() local o = {} for k, v in pairs(owned) do o[k] = v end return o end
end
local function caseName(c) return ("%d %d-%d %s"):format(c[1], c[2], c[3], c[6] or "") .. (c[7] and (" " .. c[7]) or "") end

step("loads, with an auction house that prices everything", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  EverlookDBAuctionsAPI = { version = 2, price = function(id)
    local it = ns.DATA.items[id]
    return math.max(5, (it and it[4] or 0) * 3 + (id * 7919) % 2000), 1, 40
  end }
  local s = ns.settings()
  -- vendorStops: the golden routes are the vendor route (the one-trip step checks the default)
  baseSettings = { useAuctions = true, ahPatterns = true, timeGold = 1, buffer = false, cheapFetch = false, vendorStops = true }
  check(s and ns.plans.calculate, "no planner")
end)

-- "Prefer things I can use": a Warlock's Alchemy route leaves out Rage Potion and Great Rage Potion (Classes: Warrior,
-- Druid) when the route without them costs little more, says what it picked instead and what that cost, and keeps them
-- with a note when they are much cheaper
step("prefer things I can use: a Warlock's Alchemy 75-275 avoids Rage Potion within the allowance", function()
  setCase({ 171, 75, 275 })
  local s = ns.settings()
  local was = MOCK.units.player.class
  local api = EverlookDBAuctionsAPI
  local base = api.price
  local function spells(rt) local t = {} for _, st in ipairs(rt.steps) do t[st.spell] = true end return t end
  local function claws(pr) api.price = function(id) if id == 5635 or id == 5637 then return pr, 1, 40 end return base(id) end end
  local ok, err = pcall(function()
    -- who can use what: the facts from the data, and the wants
    eq(ns.use.check(5631, "WARLOCK"), false, "Rage Potion for a Warlock")
    eq(select(2, ns.use.check(5631, "WARLOCK")), "Classes: Warrior, Druid", "why")
    eq(ns.use.check(5631, "WARRIOR"), true, "Rage Potion for a Warrior")
    eq(select(2, ns.use.check(3391, "WARLOCK")), "for Strength", "Elixir of Ogre's Strength for a Warlock")
    eq(ns.use.check(3385, "WARLOCK"), true, "Lesser Mana Potion for a Warlock")
    eq(ns.use.check(3385, "WARRIOR"), false, "Lesser Mana Potion for a Warrior")
    eq(ns.use.check(858, "WARRIOR"), true, "Lesser Healing Potion for anyone")
    eq(select(2, ns.use.check(7048, "WARRIOR")), "cloth armour", "Azure Silk Hood for a Warrior")
    eq(ns.use.check(7048, "MAGE"), true, "Azure Silk Hood for a Mage")
    MOCK.units.player.class = "WARLOCK"
    -- claws dear enough: the route without the rage potions costs little more, so it is the one
    claws(400)
    s.preferUse = { [171] = false }
    local off = assert(ns.plans.calculate(171, 275, 75))
    check(off.prefer == nil, "off: no notes")
    s.preferUse = { [171] = true }
    local on = assert(ns.plans.calculate(171, 275, 75))
    local a, b = spells(off), spells(on)
    check(a[6617] and a[6618], "off: the cheapest route has both rage potions")
    -- Great Rage Potion gives way; Rage Potion too unless nothing you can use gives its points (the Merchant's Favor
    -- recipes for 60-90 bind on pickup: never from the AH), and then a note says so
    check(not b[6618], "on: no Great Rage Potion")
    local rageNote = false
    for _, x in ipairs(on.prefer.stayed or {}) do if x.spell == 6617 then rageNote = true end end
    check(not b[6617] or rageNote, "on: Rage Potion swapped, or kept with a note")
    check(#on.prefer.kept >= 1, "a swap")
    for _, x in ipairs(on.prefer.kept) do check(x.extra >= 0, "extra >= 0") end
    check(on.totals.total - off.totals.total <= 2 * 10000 + 2 * 0.2 * off.totals.total, "within the allowance")
    local lines = ns.plans.preferLines(on)
    local greatLine = false
    for _, l in ipairs(lines) do if l.text:find("over Great Rage Potion: you can drink it", 1, true) then greatLine = true end end
    check(greatLine, "line: " .. tostring(lines[1] and lines[1].text))
    -- claws nearly free: the rage potions are much cheaper, so they stay, with why and "sell it"
    claws(1)
    local cheap = assert(ns.plans.calculate(171, 275, 75))
    check(spells(cheap)[6617], "cheap: Rage Potion stays")
    local l = ns.plans.preferLines(cheap)
    check(l[1] and l[1].text:find("^Kept Rage Potion: cheaper by .*you can't use Rage Potion %(Classes: Warrior, Druid%): sell it%.$"),
      "kept line: " .. tostring(l[1] and l[1].text))
    -- a Warrior drinks them: nothing to swap
    MOCK.units.player.class = "WARRIOR"
    claws(400)
    local war = assert(ns.plans.calculate(171, 275, 75))
    check(spells(war)[6617], "a Warrior keeps Rage Potion")
    for _, x in ipairs(war.prefer and war.prefer.kept or {}) do check(x.over ~= 6617 and x.over ~= 6618, "a Warrior: no rage swap") end
    for _, x in ipairs(war.prefer and war.prefer.stayed or {}) do check(x.spell ~= 6617 and x.spell ~= 6618, "a Warrior: no rage note") end
    -- with "any of my characters", a Warrior alt counts for the Warlock
    MOCK.units.player.class = "WARLOCK"
    ns.me()
    EverlookCraftDB.chars["Player-1-Alt"] = { name = "Alt", class = "WARRIOR", profs = {}, bags = {}, bank = {} }
    s.preferUseAny = true
    local any = assert(ns.plans.calculate(171, 275, 75))
    check(spells(any)[6617], "any of my characters: the Warrior alt drinks it")
    EverlookCraftDB.chars["Player-1-Alt"] = nil
  end)
  api.price = base
  MOCK.units.player.class = was
  s.preferUse, s.preferUseAny = nil, false
  if not ok then error(err, 0) end
end)

local got = {}
step("golden routes: every case the same as tests/golden_routes.txt", function()
  local t0 = os.clock()
  local slow, slowT = nil, 0
  for _, c in ipairs(CASES) do
    setCase(c)
    local c0 = os.clock()
    local rt = assert(ns.plans.calculate(c[1], c[3], c[2]), "no route for " .. caseName(c))
    local dt = os.clock() - c0
    if dt > slowT then slow, slowT = caseName(c), dt end
    got[#got + 1] = "== " .. caseName(c) .. "\n" .. sig(rt)
  end
  local text = table.concat(got, "\n") .. "\n"
  local path = ROOT .. "/tests/golden_routes.txt"
  if WRITE then
    local fh = assert(io.open(path, "wb")); fh:write(text); fh:close()
    print("         wrote " .. path)
  end
  local want = assert(io.open(path, "rb"), "no " .. path):read("*a"):gsub("\r\n", "\n")
  if want ~= text then
    local a, b = {}, {}
    for l in want:gmatch("[^\n]*") do a[#a + 1] = l end
    for l in text:gmatch("[^\n]*") do b[#b + 1] = l end
    for i = 1, math.max(#a, #b) do
      if a[i] ~= b[i] then error(("line %d: expected %q, got %q"):format(i, tostring(a[i]), tostring(b[i]))) end
    end
  end
  print(("         %d cases in %.2fs, slowest %s %.2fs"):format(#CASES, os.clock() - t0, slow, slowT))
end)

local function goldenOf(c)
  local name = "== " .. caseName(c)
  for _, g in ipairs(got) do if g:sub(1, #name + 1) == name .. "\n" then return g:sub(#name + 2) end end
end

debugprofilestop = function() return os.clock() * 1000 end
local Pl = ns.plans

step("worked out a little per frame: it yields inside the loops and gives the same routes", function()
  for _, i in ipairs({ 1, 3, 7, 9 }) do
    local c = CASES[i]
    setCase(c)
    Pl.BUDGET_MS = 0 -- every skill point it walks ends a frame's share
    local job = assert(Pl.calculateAsync(c[1], c[3], c[2]))
    local fracs, last = 0, 0
    while Pl.job == job do
      Pl.step()
      local f = job.progress.frac
      check(f >= last, "progress went back")
      if f > last then fracs = fracs + 1 end
      last = f
    end
    Pl.BUDGET_MS = 6
    check(job.resumes > 50 and job.resumes >= job.pulses, ("%s: %d resumes for %d points"):format(caseName(c), job.resumes, job.pulses))
    check(fracs > 20, "the bar hardly moved")
    eq(sig(Pl.saved(c[1])), goldenOf(c), caseName(c) .. " worked out per frame")
  end
end)

step("with time to spare it still yields every Pl.MAX_PULSES points at most", function()
  local c = CASES[3]
  setCase(c)
  local keep = Pl.MAX_PULSES
  Pl.MAX_PULSES = 50
  local job = assert(Pl.calculateAsync(c[1], c[3], c[2]))
  while Pl.job == job do Pl.step(1e9) end
  Pl.MAX_PULSES = keep
  check(job.maxRun <= 50 and job.maxRun > 0, "ran " .. job.maxRun .. " points without yielding")
  check(job.resumes >= math.floor(job.pulses / 50), "too few yields")
  eq(sig(Pl.saved(c[1])), goldenOf(c), "same route")
end)

step("one at a time; Cancel keeps the old route, its marks and the left-out recipes", function()
  setCase(CASES[1])
  local old = assert(Pl.calculate(197, 225, 168))
  EverlookCraftChar.done[197] = { [1] = true }
  local job = assert(Pl.calculateAsync(197, 300, 1))
  check(Pl.busy(), "not busy")
  local again, why = Pl.calculateAsync(197, 250, 100)
  check(not again and why:find("already"), "a second one started")
  check(not Pl.startOver(197), "Start over started a second one")
  for _ = 1, 20 do Pl.step(0) end
  check(Pl.job == job and job.progress.frac > 0 and job.progress.frac < 1, "not half way")
  check(Pl.saved(197) == old, "the route changed before it was done")
  check(Pl.cancel(), "cancel")
  check(not Pl.busy(), "still busy")
  check(Pl.saved(197) == old, "cancel changed the route")
  check(EverlookCraftChar.done[197][1], "cancel lost the marks")
  -- "not this one", cancelled: the recipe is not left out
  local spell = old.steps[1].spell
  assert(Pl.skip(197, spell, true))
  check(#Pl.skippedList(197) == 0, "left out before the new route was in")
  Pl.cancel()
  check(#Pl.skippedList(197) == 0 and Pl.saved(197) == old, "cancelled skip left something")
  -- and done: left out, with the new route
  assert(Pl.skip(197, spell, true))
  local rt = assert(Pl.wait())
  eq(Pl.skippedList(197)[1], spell, "left out")
  for _, st in ipairs(rt.steps) do check(st.spell ~= spell, "the skipped recipe is a step") end
  -- Start over brings it back
  assert(Pl.startOver(197))
  Pl.wait()
  eq(#Pl.skippedList(197), 0, "Start over kept the left-out recipe")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)


step("what you need: every item in one group, the groups' totals add up to the shopping list's", function()
  setCase(CASES[4])
  ns.stock.owned = function() return { [4306] = 40 } end
  local rt = assert(Pl.calculate(197, 230, 105))
  local shop = Pl.shopping(rt, 105)
  local g = Pl.needs(rt, 105, shop)
  local seen, n = {}, 0
  local function mark(e, where) check(not seen[e], "item in two groups: " .. e.id); seen[e] = where; n = n + 1 end
  local ah, ven = 0, 0
  for _, e in ipairs(g.ah.items) do mark(e, "ah"); check(e.how ~= "vendor" and not e.make and e.short > 0, "not an AH item"); ah = ah + (e.cost or 0) end
  local npcs = {}
  for _, v in ipairs(g.vendors.list) do
    check(not npcs[v.npc or 0], "a vendor twice"); npcs[v.npc or 0] = true
    local t = 0
    for _, e in ipairs(v.items) do mark(e, "vendor"); check(e.how == "vendor", "not a vendor item"); t = t + (e.cost or 0) end
    eq(v.total, t, v.name .. "'s total")
    ven = ven + t
  end
  for _, e in ipairs(g.make.items) do mark(e, "make"); check(e.make, "not made") end
  for _, e in ipairs(g.have.items) do mark(e, "have"); check(e.short == 0, "still short") end
  eq(n, #shop.items, "items in the groups")
  eq(g.totals.ah, ah, "AH total"); eq(g.totals.vendors, ven, "vendors total")
  eq(g.total, shop.total, "the groups add up to the shopping list's total")
  check(#g.vendors.list > 0 and #g.ah.items > 0, "a route with both")
  for i = 2, #g.ah.items do
    local a, b = g.ah.items[i - 1], g.ah.items[i]
    check(not b.cost or (a.cost and a.cost >= b.cost), "AH items not dearest first")
  end
  -- the strip under the route totals says the same amounts
  local sum = 0
  for _, x in ipairs(ns.needsView.summary(g)) do sum = sum + x.amount end
  eq(sum, g.total, "the summary strip")
  -- and the page lines: a header for each group, one line per item
  local lines = ns.needsView.lines(g, rt, false)
  local groups = {}
  for _, l in ipairs(lines) do if l.kind == "group" then groups[#groups + 1] = l.key end end
  check(table.concat(groups, ","):find("^ah,vendors"), "groups: " .. table.concat(groups, ","))
  check(ns.needsView.groupText("ah", g):find("in total$"), "AH header says what the amount is")
end)

step("make or buy: two lines, buy first, amounts say each or the total, and a verdict with the reason", function()
  local bolt
  for _, r in ipairs(ns.recipes(197)) do if r.creates == 4339 and #r.mats > 0 then bolt = r end end
  assert(bolt, "no Bolt of Mageweave recipe")
  local rt = Pl.saved(197)
  local keep = ns.settings().timeGold
  ns.settings().timeGold = 0
  -- bought, and buying is cheaper
  local e = { id = 4339, price = 1000, craftU = 1200, makeR = bolt, short = 10, need = 12, have = 2 }
  local mb = Pl.makeBuy(e, rt)
  eq(mb.buy.label, "Buy 10 from the AH", "buy line"); eq(mb.make.label, "Make 10 yourself", "make line")
  eq(mb.buy.total, 10000, "buy total"); eq(mb.make.total, 12000, "make total")
  eq(mb.verdict, "Buying saves " .. ns.money(2000) .. " in total", "buying cheaper")
  -- bought though making is cheaper: can't make it yet
  e.craftU = 800
  local learn = bolt.learn
  bolt.learn = 299
  eq(Pl.makeBuy(e, rt).verdict, "Making would save " .. ns.money(2000) .. "; buying chosen: you can't make it yet, learned at 299", "not learnable yet")
  bolt.learn = learn
  -- ... too little saved for the crafts
  check(Pl.makeBuy(e, rt).verdict:find("^Making would save .-; buying chosen: making saves only"), "too little: " .. Pl.makeBuy(e, rt).verdict)
  -- ... your time is worth more
  ns.settings().timeGold = 50
  check(Pl.makeBuy(e, rt).verdict:find("buying chosen: saves ~%d+ .- of crafting at your time value"), "time: " .. Pl.makeBuy(e, rt).verdict)
  ns.settings().timeGold = 0
  -- ... your pick
  EverlookCraftDB.craftBuy = { [4339] = "buy" }
  check(Pl.makeBuy(e, rt).verdict:find("buying chosen: your pick"), "pick")
  EverlookCraftDB.craftBuy = {}
  -- made, and making is cheaper / dearer
  local m = { id = 4339, make = bolt, buyU = 1000, buyHow = "ah", craftU = 800, short = 5, need = 5, have = 0 }
  eq(Pl.makeBuy(m, rt).verdict, "Making saves " .. ns.money(1000) .. " in total", "making cheaper")
  eq(Pl.makeBuy(m, rt).chosen, "make", "chosen")
  m.craftU = 1100
  eq(Pl.makeBuy(m, rt).verdict, "Buying would save " .. ns.money(500) .. "; making chosen: the crafts give skill points on the way", "making dearer")
  ns.settings().timeGold = keep
  -- nothing to choose: no maker, or no price to buy at
  check(Pl.makeBuy({ id = 1, price = 5, short = 1, need = 1, have = 0 }, rt) == nil, "not a choice")
end)

step("sent to the auction house list with what the plan counted on, and where it came from", function()
  local got
  EverlookDBAuctionsAPI.addShoppingList = function(name, items, plan) got = { name = name, items = items, plan = plan }; return true, true end
  local rt = Pl.saved(197)
  local ok = Pl.sendNeeds(rt)
  check(ok and got, "not sent")
  eq(got.name, "Tailoring skill-up", "list name")
  local g = Pl.needs(rt, (Pl.skillNow(197)))
  eq(#got.items, #g.ah.items, "items")
  for i, it in ipairs(got.items) do
    eq(it[1], g.ah.items[i].id, "id"); eq(it[2], g.ah.items[i].short, "count")
    check(it.planned and it.planned.count == it[2] and it.planned.each == g.ah.items[i].price and it.planned.at == rt.at, "planned")
  end
  local p = got.plan
  check(p and p.total == g.ah.total and p.at == rt.at and p.openCmd == "/ecraft plan" and p.source:find("Skill%-up planner"), "plan")
  check(p.reason == "Tailoring 105 to 230" and p.char, "char and reason: " .. tostring(p.char) .. " / " .. tostring(p.reason))
  EverlookDBAuctionsAPI.addShoppingList = nil
end)

step("route history: the last 10, newest first; Use again makes one current, Undo swaps back; prices changed", function()
  for i = 1, 12 do Pl.calculate(197, 200 + i, 168) end
  local h = Pl.history()
  eq(#h, 10, "kept")
  eq(h[1].to, 212, "newest first"); eq(h[10].to, 203, "oldest kept")
  check(h[1].total and h[1].groups and h[1].groups.ah, "estimate per group")
  local cur = Pl.saved(197)
  check(Pl.useAgain(h[5]) == h[5].route and Pl.saved(197) == h[5].route, "use again")
  check(Pl.undo(197) and Pl.saved(197) == cur, "undo")
  -- prices: the same as when it was worked out, then 20% up
  local now, est, share = Pl.priceCheck(cur)
  check(now and math.abs(share) < 1e-9, "no change yet")
  local price = EverlookDBAuctionsAPI.price
  EverlookDBAuctionsAPI.price = function(id) local p, a, b = price(id) return p and math.floor(p * 1.5), a, b end
  now, est, share = Pl.priceCheck(cur)
  EverlookDBAuctionsAPI.price = price
  check(now > est and share > 0, ("dearer: %s -> %s"):format(tostring(est), tostring(now)))
end)

-- No auction prices: the planner's Calculate doesn't plan (it says what to do); "Plan anyway with vendor prices only"
-- gives a route marked not price-checked, whose AH-only materials have no price; old or too few prices count as none.
-- Money on the tiles: coins, never decimal gold, and what has no price is said in words
step("no auction prices: Calculate waits with what to do; vendor prices only is marked and unpriced; tiles say it in words", function()
  setCase({ 171, 1, 275 })
  local Pl, Pr = ns.plans, ns.prices
  local api = EverlookDBAuctionsAPI
  local ok, err = pcall(function()
    EverlookDBAuctionsAPI = { version = 6, price = function() return nil end }
    Pr.forgetReadiness()
    local r = Pr.readiness(171, 1, 275)
    check(not r.ok and r.why == "none" and r.n > 5 and r.priced == 0, "no prices: " .. tostring(r.why))
    check(Pr.readinessText(r):find("^No auction house prices yet: scan the AH first"), Pr.readinessText(r))
    local job, msg, why = Pl.calculateAsync(171, 275, 1, { gate = true })
    check(job == nil and why == "noprices" and msg:find("shared price feed"), "gated: " .. tostring(msg))
    job = assert(Pl.calculateAsync(171, 275, 1, { vendorOnly = true }))
    while Pl.job == job do Pl.step(1e9) end
    local rt = Pl.saved(171)
    check(rt.unchecked, "marked not price-checked")
    check(rt.totals.matsUnpriced > 0, "AH-only materials have no price")
    for _, x in ipairs(rt.raw) do
      if x.price then check(Pr.vendor(x.id) == x.price, "only vendor prices: " .. x.id) end
    end
    local a, _, _, d = ns.options.tilesText(rt)
    check(d.atLeast and d.note:find("^%d+ items? ha[sv]e? no price yet$"), "total note: " .. tostring(d.note))
    check(d.value:find("UI%-GoldIcon") or d.value:find("UI%-SilverIcon") or d.value:find("UI%-CopperIcon"), "coins: " .. d.value)
    check(not d.value:find("%d%.%d+g") and not d.value:find("%+ %d+ %?"), "no decimal gold, no bare ?: " .. d.value)
    eq(#d.missing, rt.totals.matsUnpriced + rt.totals.patternsUnknown, "every item without a price is listed")
    check(a.note and a.note:find("no price yet"), "materials note")
    -- a replan of a vendor-only route (Recalculate, Start over) with still no prices: vendor prices only again
    job = assert(Pl.calculateAsync(171, 275, 1, { gate = true }))
    while Pl.job == job do Pl.step(1e9) end
    check(Pl.saved(171).unchecked, "still not price-checked")
    -- old prices: as good as none
    EverlookDBAuctionsAPI = { version = 6, price = function(id) local p = api.price(id) return p, 5 * 86400, 40 end }
    Pr.forgetReadiness()
    r = Pr.readiness(171, 1, 275)
    check(not r.ok and r.why == "old" and Pr.readinessText(r):find("^Auction house prices are 5 days old"), "old: " .. tostring(r.why))
    -- too few: a third of them
    EverlookDBAuctionsAPI = { version = 6, price = function(id) if id % 3 == 0 then return api.price(id) end end }
    Pr.forgetReadiness()
    r = Pr.readiness(171, 1, 275)
    check(not r.ok and r.why == "few", "few: " .. tostring(r.why) .. " " .. r.priced .. "/" .. r.n)
    -- prices again: a plan with them is price-checked
    EverlookDBAuctionsAPI = api
    Pr.forgetReadiness()
    check(Pr.readiness(171, 1, 275).ok, "priced")
    job = assert(Pl.calculateAsync(171, 275, 1, { gate = true }))
    while Pl.job == job do Pl.step(1e9) end
    check(not Pl.saved(171).unchecked, "price-checked again")
    -- money with coins
    eq(ns.moneyIcons(127800), "12" .. ns.COIN.g .. " 78" .. ns.COIN.s, "12g 78s")
    eq(ns.moneyIcons(5), "5" .. ns.COIN.c, "5c")
    eq(ns.moneyIcons(0), "0" .. ns.COIN.c, "0c")
  end)
  EverlookDBAuctionsAPI = api
  Pr.forgetReadiness()
  if not ok then error(err, 0) end
end)

-- The Discolored healing potions are left out by default for both factions (only a special trainer teaches them),
-- on a fresh install (settings never set) too, even when they would be the cheapest; allowed, they come back. A route
-- from an older version that has one says so. Every avoid/prefer setting reads its default when never set.
step("Discolored potions: left out by default, Alliance and Horde 1-275, fresh settings; allowed, they come back", function()
  local Pl = ns.plans
  local s = ns.settings()
  local api = EverlookDBAuctionsAPI
  local base = api.price
  local ok, err = pcall(function()
    -- fresh: the settings were never set
    for _, k in ipairs({ "allowDiscolored", "avoidFarPatterns", "preferUse", "preferUseAny", "vendorPatterns" }) do s[k] = nil end
    check(Pl.preferOn(171) and not Pl.preferOn(197), "prefer: on for Alchemy only")
    eq(ns.DEFAULTS.settings.avoidFarPatterns, true, "avoid far: on by default")
    eq(ns.DEFAULTS.settings.allowDiscolored, false, "Discolored: left out by default")
    local ex = Pl.defaultExcluded(171)
    for _, spell in ipairs({ 4508, 1244645, 1244646, 1244647, 1244648, 1231583 }) do check(ex[spell], "excluded: " .. spell) end
    check(next(Pl.defaultExcluded(197)) == nil, "only Alchemy")
    -- their materials nearly free: they would win wherever they give points
    api.price = function(id) if id == 730 or id == 2447 or id == 2450 or id == 2453 then return 1, 600, 40 end return base(id) end
    local function has(rt) for _, st in ipairs(rt.steps) do if ex[st.spell] then return st.spell end end end
    for _, side in ipairs({ "Alliance", "Horde" }) do
      FACTION = side
      local rt = assert(Pl.calculate(171, 275, 1))
      check(not has(rt), side .. ": no Discolored potion (" .. tostring((has(rt))) .. ")")
    end
    FACTION = "Alliance"
    s.allowDiscolored = true
    local allowed = assert(Pl.calculate(171, 275, 1))
    local spell = has(allowed)
    check(spell, "allowed: they come back")
    eq(#Pl.excludedIn(allowed), 0, "allowed: nothing to say")
    s.allowDiscolored = nil
    local excl = Pl.excludedIn(allowed)
    check(#excl > 0, "an older route with one: it says so")
  end)
  api.price = base
  FACTION = "Alliance"
  s.allowDiscolored = false
  if not ok then error(err, 0) end
end)

-- Allowed and in a route, the Discolored potions come after their quest chain (players' recordings): the quests stand
-- before the first Discolored row, what they ask for is on the shopping list and on that trip; handed in, they go.
-- Horde: Quinn Yorick's line, the worg hearts farmed (creatures with their drop chance).
step("Discolored potions allowed: the quest chain first, its items on the shopping list and the trip", function()
  local Pl, G = ns.plans, ns.guide
  local s = ns.settings()
  local api = EverlookDBAuctionsAPI
  local base = api.price
  local qlog = C_QuestLog
  local DONE = {}
  local ok, err = pcall(function()
    C_QuestLog = { IsQuestFlaggedCompleted = function(q) return DONE[q] == true end }
    s.allowDiscolored = true
    api.price = function(id) if id == 730 or id == 2447 or id == 2450 or id == 2453 then return 1, 600, 40 end return base(id) end
    FACTION = "Alliance"
    local rt = assert(Pl.calculate(171, 275, 1))
    local qc = Pl.questChain(rt, 1)
    check(qc, "a chain for a route with a Discolored step")
    eq(#qc.quests, 2, "Alliance: two quests")
    eq(qc.quests[1].q, 92109, "My First Alchemy Set first")
    eq(qc.quests[1].who, "Odd Child", "its giver")
    eq(qc.items[3371], 5, "5 Empty Vial"); eq(qc.items[2447], 5, "5 Peacebloom"); eq(qc.items[765], 5, "5 Silverleaf"); eq(qc.items[730], 3, "3 Murloc Eye")
    -- on the shopping list on top of what the crafts use
    local with = Pl.remaining(rt, 1)
    DONE[92109], DONE[92110] = true, true
    check(Pl.questChain(rt, 1) == nil, "handed in: no chain")
    local without = Pl.remaining(rt, 1)
    for id, n in pairs(qc.items) do eq((with[id] or 0) - (without[id] or 0), n, "shopping: " .. id) end
    DONE[92109], DONE[92110] = nil, nil
    -- on the trip with the first Discolored step, once
    local trips = G.trips(rt, 1)
    local brought, tripOf = {}, nil
    for k, t in ipairs(trips) do
      for _, c in ipairs(t.steps) do if c.i == qc.at and (c.part or 1) == 1 then tripOf = k end end
    end
    check(tripOf, "the trip with the Discolored step")
    DONE[92109], DONE[92110] = true, true
    local plain = G.trips(rt, 1)
    DONE[92109], DONE[92110] = nil, nil
    local function bring(t, id) for _, b in ipairs(t.bring) do if b.id == id then return b.n end end return 0 end
    for id, n in pairs(qc.items) do
      eq(bring(trips[tripOf], id) - bring(plain[tripOf], id), n, "trip brings " .. id)
      for k = 1, #trips do if k ~= tripOf then eq(bring(trips[k], id), bring(plain[k], id), "other trips unchanged: " .. id) end end
    end
    -- the rows: the heading and both quests before the first Discolored learn or step row, said where it comes from
    local openSteps = G.openSteps
    G.openSteps = true -- the steps shown (packed, or Start anyway)
    local rows = G.rows(rt, 1)
    G.openSteps = openSteps
    local qhead, firstDisc, quests = nil, nil, 0
    for i, r in ipairs(rows) do
      if r.questHead and not qhead then qhead = i end
      if r.quest then quests = quests + 1 end
      local rec = r.kind == "step" and Pl.recipe(171, r.st.spell) or r.kind == "learn" and r.l and r.l.r
      if rec and Pl.isDiscolored(rec) and not firstDisc then firstDisc = i end
    end
    check(qhead and firstDisc and qhead < firstDisc, "quests before the first Discolored row: " .. tostring(qhead) .. " " .. tostring(firstDisc))
    eq(quests, 2, "a row per quest")
    check(rows[qhead].tip.lines[1]:find("players' recordings"), "says where the rule comes from")
    check(rows[qhead + 1].text:find("bring 5 Empty Vial, 5 Peacebloom, 5 Silverleaf"), "what to bring: " .. rows[qhead + 1].text)
    check(rows[qhead + 1].npcs and rows[qhead + 1].npcs[1] == 249713, "Map: Odd Child")
    -- one handed in: ticked, the other still asks
    DONE[92109] = true
    local qc2 = Pl.questChain(rt, 1)
    check(qc2.quests[1].done and not qc2.quests[2].done, "first handed in")
    eq(qc2.items[3371], nil, "its vials no longer asked"); eq(qc2.items[730], 3, "the eyes still")
    DONE[92109] = nil
    -- Horde: Quinn Yorick's line, the hearts farmed
    FACTION = "Horde"
    local h = assert(Pl.calculate(171, 275, 1))
    local hq = Pl.questChain(h, 1)
    check(hq, "Horde: a chain")
    eq(hq.quests[#hq.quests].q, 91920, "Wild Eyes last")
    eq(#hq.farm, 1, "one item farmed"); eq(hq.farm[1].id, 3164, "Discolored Worg Heart")
    check(hq.farm[1].from[1].name == "Bloodsnout Worg" and hq.farm[1].from[1].chance > 0.4, "its creatures with chance")
    eq(hq.items[3164], nil, "the hearts are not bought"); eq(hq.items[3165], nil, "nor the potion the quest before gives")
    -- not allowed: no Discolored step, no chain
    FACTION = "Alliance"
    s.allowDiscolored = false
    check(Pl.questChain(assert(Pl.calculate(171, 275, 1)), 1) == nil, "not allowed: no chain")
  end)
  C_QuestLog = qlog
  api.price = base
  FACTION = "Alliance"
  s.allowDiscolored = false
  if not ok then error(err, 0) end
end)

-- One AH trip, the default: fresh Alliance and Horde Alchemy 1-275 and Tailoring 1-300 buy everything the AH has at
-- the AH (vendor goods too, at the AH price) and stop at no far pattern vendor; the guide's one question says what each
-- way comes to; materials on another character don't count (nobody logs on to mail them: they're on the list).
step("one AH trip by default: every good on the AH list, no far pattern stop, the one question with both totals", function()
  local Pl, G, Pr, S = ns.plans, ns.guide, ns.prices, ns.sources
  local s = ns.settings()
  local keepVS, keepOwned = s.vendorStops, ns.stock.owned
  local ok, err = pcall(function()
    s.vendorStops = false
    eq(ns.DEFAULTS.settings.vendorStops, false, "vendor stops: off by default")
    -- a vendor good the AH has: bought there
    local vial = 3371
    check(Pr.vendor(vial), "Empty Vial has a vendor price")
    local _, how = Pr.unit(vial)
    eq(how, "ah", "Empty Vial: on the AH list")
    s.vendorStops = true
    _, how = Pr.unit(vial)
    s.vendorStops = false
    check(how == "vendor" or how == "ah", "vendor route: the cheaper")
    for _, c in ipairs({ { 171, 1, 275, "Alliance" }, { 171, 1, 275, "Horde" }, { 197, 1, 300, "Alliance" }, { 197, 1, 300, "Horde" } }) do
      FACTION = c[4]
      ns.stock.owned = function() return {} end
      local rt = assert(Pl.calculate(c[1], c[3], c[2]))
      eq(rt.vendorStops, false, "planned as one AH trip")
      local shop = Pl.shopping(rt, c[2])
      for _, e in ipairs(shop.items) do
        if not e.make and e.short > 0 and Pr.ah(e.id) then eq(e.how, "ah", caseName({ c[1], c[2], c[3], nil, nil, c[4] }) .. ": on the AH list: " .. e.id) end
      end
      local openSteps = G.openSteps
      G.openSteps = true
      G.rows(rt, c[2])
      G.openSteps = openSteps
      for _, pc in ipairs(G.pats or {}) do
        if not pc.owned and pc.pick == "vendor" then
          check((pc.minutes or 999) == 0 or not pc.ah, "far pattern stop: " .. tostring(pc.item) .. " " .. tostring(pc.minutes))
          check((pc.minutes or 999) == 0, "a pattern vendor outside your city: " .. tostring(pc.item) .. " (" .. tostring(S.npcAt(pc.vendor)) .. ")")
        end
      end
      local ch = Pl.tripChoice(rt, c[2], G.pats)
      check(ch.ah.total > 0 and ch.vendor.total > 0, "both totals")
      eq(ch.vendor.total, ch.vendor.goods + ch.vendor.travel, "vendor way: goods + travel")
      eq(ch.pick, ch.saves > 0 and "vendor" or "ah", "the verdict follows the numbers")
    end
    FACTION = "Alliance"
    ns.stock.owned = keepOwned
    -- the guide asks once, on top, AH first and picked when it is cheaper after travel
    local rt = assert(Pl.calculate(171, 275, 1))
    local rows = G.rows(rt, 1)
    local head, ahRow, vRow, verdict
    for i, r in ipairs(rows) do
      if r.choiceHead then head = i end
      if r.choice == "ah" then ahRow = r end
      if r.choice == "vendor" then vRow = r end
      if r.choiceVerdict then verdict = r end
    end
    check(head and head <= 3, "the question on top")
    check(ahRow and ahRow.act == "Buy it all at the AH" and vRow and vRow.act == "Plan the vendor route", "both options with their buttons")
    check(verdict and (verdict.text:find("auction house is cheaper") or verdict.text:find("vendor route saves") or verdict.text:find("same")), "one verdict")
    -- answered: one quiet line, no question
    rt.tripChosen = true
    for _, r in ipairs(G.rows(rt, 1)) do check(not r.choiceHead, "asked once") end
    -- materials on another character (8 of a herb on an alt, another account): not taken off the list (nobody logs on
    -- to mail them, so the list would come up short after the AH visit); on the vendor route with alts counted, they are
    local herb
    for _, x in ipairs(rt.raw) do if not herb and x.n > 8 and not Pr.vendor(x.id) then herb = x end end
    check(herb, "a raw material")
    ns.me()
    EverlookCraftDB.chars["Player-1-Why"] = { name = "Why", class = "MAGE", profs = {}, bags = { [herb.id] = 8 }, bank = {}, other = true }
    local function short(id) for _, e in ipairs(Pl.shopping(rt, 1).items) do if e.id == id then return e.short end end return 0 end
    ns.routeVendorStops = false
    local oneTrip = short(herb.id)
    ns.routeVendorStops = true
    local noAltsWas = s.noAlts
    s.noAlts = false
    local vendorWay = short(herb.id)
    s.noAlts = noAltsWas
    ns.routeVendorStops = nil
    EverlookCraftDB.chars["Player-1-Why"] = nil
    eq(oneTrip - vendorWay, 8, "one AH trip: the alt's 8 are bought (" .. oneTrip .. " / " .. vendorWay .. ")")
    -- the button says what it adds, and the click puts exactly that on the list
    local sent
    local keepAdd = EverlookDBAuctionsAPI.addShoppingList
    EverlookDBAuctionsAPI.addShoppingList = function(name, items) sent = items return true, true, name end
    EverlookCraftChar.routes[171] = rt
    G.skill = 171
    local items = G.sendItems(rt)
    check(#items > 0, "items to add")
    check(G.sendLabel(items):find("^Add %d+ .+ to the AH list$"), G.sendLabel(items))
    G.send()
    EverlookDBAuctionsAPI.addShoppingList = keepAdd
    check(sent and #sent == #items, "the click changed the list: " .. tostring(sent and #sent))
  end)
  s.vendorStops = keepVS
  ns.stock.owned = keepOwned
  FACTION = "Alliance"
  if not ok then error(err, 0) end
end)

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
