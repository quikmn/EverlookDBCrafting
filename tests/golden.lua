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

-- { profession, from, to, settings, owned, faction }
local CASES = {
  { 197, 168, 225 }, { 197, 168, 230 }, { 197, 1, 300 }, { 197, 105, 230 }, { 197, 120, 200 },
  { 197, 1, 75, { ahPatterns = false, timeGold = 0 } },
  { 197, 150, 300, { buffer = true }, { [4306] = 200, [2589] = 60, [4339] = 10 } },
  { 197, 100, 250, nil, nil, "Horde" },
  { 164, 1, 300 }, { 165, 50, 250 }, { 171, 1, 300, { timeGold = 0 } }, { 202, 1, 300 }, { 333, 1, 300 },
  { 185, 1, 300 }, { 129, 1, 300 },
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
  return table.concat(out, "\n")
end

local baseSettings
local function setCase(c)
  FACTION = c[6] or "Alliance"
  local s = ns.settings()
  for k, v in pairs(baseSettings) do s[k] = v end
  for k, v in pairs(c[4] or {}) do s[k] = v end
  local owned = c[5] or {}
  ns.stock.owned = function() local o = {} for k, v in pairs(owned) do o[k] = v end return o end
end
local function caseName(c) return ("%d %d-%d %s"):format(c[1], c[2], c[3], c[6] or "") end

step("loads, with an auction house that prices everything", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  EverlookDBAuctionsAPI = { version = 2, price = function(id)
    local it = ns.DATA.items[id]
    return math.max(5, (it and it[4] or 0) * 3 + (id * 7919) % 2000), 1, 40
  end }
  local s = ns.settings()
  baseSettings = { useAuctions = true, ahPatterns = true, timeGold = 1, buffer = false, cheapFetch = false }
  check(s and ns.plans.calculate, "no planner")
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

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
