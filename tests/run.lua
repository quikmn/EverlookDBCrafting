-- Offline tests for EverlookDB Crafting against wowmock.lua: the planner (chance formula, a fixed route, rank
-- trainings, the 90% buffer, learn-tier filtering, one-time costs, owned materials), the kept route, the profession
-- scanner (a linked profession is refused, reagent fixes), stock across characters, the API, the slash command and
-- the window, and route parity with everlookdb.com's own route code (PARITY, from tests/parity.mjs).
local ROOT, PARITY = ...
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
UnitFactionGroup = function() return "Alliance", "Alliance" end
UnitLevel = function() return 30 end
-- gold: plenty, unless a test says otherwise
MOCK.money = 1000 * 10000
GetMoney = function() return MOCK.money end
Settings = { RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end, RegisterAddOnCategory = function() end }

-- the skill list (Classic style)
MOCK.skills = { { "Professions", true }, { "Tailoring", false, 112, 150 } }
GetNumSkillLines = function() return #MOCK.skills end
GetSkillLineInfo = function(i) local s = MOCK.skills[i]; if s then return s[1], s[2], nil, s[3], nil, nil, s[4] end end

local globalWrites = {}
local addonEnv = setmetatable({}, { __index = _G, __newindex = function(_, k, v) globalWrites[k] = true; _G[k] = v end })

local function loadToc()
  local toc = assert(io.open(ROOT .. "/" .. ADDON .. ".toc")):read("*a")
  for line in toc:gmatch("[^\r\n]+") do
    if not line:match("^%s*#") and line:match("%.lua%s*$") then
      local chunk, err = loadfile(ROOT .. "/" .. line:gsub("\\", "/"):gsub("%s+$", ""))
      if not chunk then error("syntax: " .. err) end
      setfenv(chunk, addonEnv)
      chunk(ADDON, ns)
    end
  end
end

step("loads in TOC order and sets up its saved variables", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  check(EverlookCraftDB and EverlookCraftDB.settings.vendorPatterns == true, "defaults")
  check(EverlookCraftDB.settings.cheapFetch == true and EverlookCraftDB.settings.fetchGold == 2 and EverlookCraftDB.settings.fetchShare == 10, "fetch only when worth it: 2g and 10%")
  -- one AH trip by default (v0.30.0): alts' materials not counted, vendor goods bought on the AH
  check(EverlookCraftDB.settings.vendorStops == false and EverlookCraftDB.settings.oneTripV == 1, "one AH trip by default")
  -- the tests below count alts and vendor prices on purpose (the one-trip step checks the defaults)
  EverlookCraftDB.settings.vendorStops = true
  -- the tests below fetch a few coppers' worth from alts on purpose; the cheap-fetch step turns it back on
  EverlookCraftDB.settings.cheapFetch = false
  -- and read the trips' steps without packing first; the packing step turns the gate back on
  ns.guide.openSteps = true
  check(EverlookCraftChar and EverlookCraftChar.routes, "per character")
  check(SlashCmdList.EVERLOOKCRAFT, "no slash command")
  check(ns.DATA and ns.DATA.profs[197], "no data")
  for k in pairs(globalWrites) do
    check(k == "EverlookCraftDB" or k == "EverlookCraftChar" or k == "EverlookCraftAPI" or k:match("^SLASH_EVERLOOKCRAFT") or k == "EverlookCraftGuide",
      "unexpected global " .. k)
  end
end)

step("skill levels come from the skill list at login", function()
  local p = ns.scan.mine(197)
  check(p and p.rank == 112 and p.max == 150, "Tailoring 112/150 not read")
end)

local P
step("the classic skill-up chance: orange, yellow, green, gray and the edges", function()
  P = ns.planner
  local r = { learn = 10, yellow = 50, green = 60, gray = 70 }
  eq(P.chance(r, 9), 0, "below learn")
  eq(P.chance(r, 10), 1, "orange at learn")
  eq(P.chance(r, 49), 1, "orange")
  eq(P.chance(r, 50), 1, "yellow start: (70-50)/(70-50)")
  eq(P.chance(r, 60), 0.5, "green halfway")
  check(math.abs(P.chance(r, 69) - 0.05) < 1e-9, "one below gray")
  eq(P.chance(r, 70), 0, "gray")
end)

-- a small made-up profession: two trainer recipes, a vendor pattern, a dungeon recipe that would be cheapest,
-- an intermediate (a bolt) and a recipe needing a cooldown craft
local function R(o)
  o.tier = o.tier or { a = 0, h = 0 }
  o.why = o.why or { a = "", h = "" }
  o.yield = o.yield or 1
  o.item = o.item or 0
  o.skip = o.skip or ""
  o.trained = o.trained ~= false
  return o
end
local fixture = {
  R({ spell = 1, name = "Bolt", creates = 100, learn = 1, yellow = 25, green = 37, gray = 50, mats = { { 10, 2 } } }),
  R({ spell = 2, name = "Shirt", creates = 101, learn = 1, yellow = 35, green = 47, gray = 60, mats = { { 100, 1 }, { 11, 1 } } }),
  R({ spell = 3, name = "Cloak", creates = 102, learn = 40, yellow = 70, green = 85, gray = 100, mats = { { 100, 3 }, { 11, 2 } } }),
  R({ spell = 4, name = "Dungeon Hat", creates = 103, learn = 40, yellow = 70, green = 85, gray = 100, mats = { { 10, 1 } }, item = 901,
    tier = { a = 3, h = 3 }, why = { a = "dungeon", h = "dungeon" }, trained = false }),
  R({ spell = 5, name = "Vendor Gloves", creates = 104, learn = 60, yellow = 90, green = 105, gray = 120, mats = { { 100, 2 } },
    item = 900, tier = { a = 1, h = 9 }, why = { a = "", h = "otherSide" }, trained = false }),
  R({ spell = 6, name = "Moon Robe", creates = 105, learn = 60, yellow = 90, green = 105, gray = 120, mats = { { 10, 1 } }, needsCd = true }),
}
local prices = { [10] = 100, [11] = 10, [100] = 300 }
local function fixPlan(o)
  local base = { from = 1, to = 120, side = "a", known = {}, price = function(id) return prices[id] end,
    patternPrice = function() return 5000 end }
  for k, v in pairs(o or {}) do base[k] = v end
  return P.plan(fixture, base)
end

step("a fixed route: the cheapest reliable recipe per point, never the dungeon or cooldown one", function()
  local res = fixPlan({ oneTime = false })
  local names = {}
  for _, st in ipairs(res.steps) do names[#names + 1] = st.r.name .. " " .. st.from .. "-" .. st.to end
  local route = table.concat(names, ", ")
  eq(res.steps[1].r.name, "Bolt", "first step: " .. route)
  for _, st in ipairs(res.steps) do
    check(st.r.name ~= "Dungeon Hat", "dungeon recipe routed: " .. route)
    check(st.r.name ~= "Moon Robe", "cooldown recipe routed: " .. route)
  end
  check(res.stall == nil, "route stalls at " .. tostring(res.stall) .. ": " .. route)
  eq(res.steps[#res.steps].r.name, "Vendor Gloves", "last step: " .. route)
  -- the bolt is made, not bought: 2 cloth (200c) beat a 300c bolt
  local made = {}
  for _, c in ipairs(res.shop.crafted) do made[c.id] = c end
  check(made[100], "bolts not on the make-first list")
end)

step("Horde: the Alliance-only vendor pattern is never used", function()
  local res = fixPlan({ side = "h", oneTime = false })
  for _, st in ipairs(res.steps) do check(st.r.name ~= "Vendor Gloves", "other side's pattern routed") end
  check(res.stall ~= nil, "Horde should stall without the gloves")
end)

step("learn tiers: a drop pattern only with 'from the auction house' on and a price", function()
  local res = fixPlan({ oneTime = false, ahPatterns = true, ahPatternPrice = function(r) return r.spell == 4 and 100 or nil end })
  local used = false
  for _, st in ipairs(res.steps) do if st.r.name == "Dungeon Hat" then used = true end end
  check(used, "an auction-house pattern that is cheap should be used with the switch on")
  local off = fixPlan({ oneTime = false, ahPatterns = false, ahPatternPrice = function() return 100 end })
  for _, st in ipairs(off.steps) do check(st.r.name ~= "Dungeon Hat", "routed with the switch off") end
end)

step("patterns from the auction house never make the route dearer", function()
  -- a trainer recipe that is yellow the whole way, and a drop recipe (orange, cheap materials) whose pattern is up for
  -- sale: a dear pattern must lose to the trainer recipe even though it gives more sure points
  local fx = {
    R({ spell = 11, name = "Trainer Tonic", creates = 110, learn = 40, yellow = 70, green = 95, gray = 110, mats = { { 11, 15 } } }),
    R({ spell = 12, name = "Rare Elixir", creates = 111, learn = 70, yellow = 95, green = 100, gray = 110, mats = { { 10, 1 } },
      item = 902, tier = { a = 3, h = 3 }, why = { a = "drop", h = "drop" }, trained = false }),
  }
  local function plan(on, pr)
    return P.plan(fx, { from = 70, to = 90, side = "a", known = {}, price = function(id) return prices[id] end,
      ahPatterns = on, ahPatternPrice = function(r) return r.spell == 12 and pr or nil end })
  end
  local off = plan(false)
  for _, pr in ipairs({ 100, 1000, 3000, 10000 }) do
    local on = plan(true, pr)
    check(on.totals.total <= off.totals.total, ("AH pattern at %d: %d with the switch on, %d off"):format(pr, on.totals.total, off.totals.total))
  end
  -- what the crafts sell for back is not in the shown total: a route that only wins thanks to resale must not show a
  -- bigger total with the switch on
  local function planBack(on, pr)
    return P.plan(fx, { from = 70, to = 90, side = "a", known = {}, price = function(id) return prices[id] end,
      back = function(r) return r.spell == 12 and 900 or 0 end,
      ahPatterns = on, ahPatternPrice = function(r) return r.spell == 12 and pr or nil end })
  end
  local offB = planBack(false)
  for _, pr in ipairs({ 1000, 3000, 6000 }) do
    local onB = planBack(true, pr)
    local function d(x) local t = x.totals return ("total %d mats %d pat %d fees %d unp %d/%d/%d stall %s"):format(t.total, t.mats, t.patterns, t.fees, t.matsUnpriced, t.patternsUnknown, t.feesUnknown, tostring(x.stall)) end
    check(onB.totals.total <= offB.totals.total, ("with resale, AH pattern at %d: on {%s} off {%s}"):format(pr, d(onB), d(offB)))
  end
  local cheap = plan(true, 100)
  local used = false
  for _, st in ipairs(cheap.steps) do if st.r.name == "Rare Elixir" then used = true end end
  check(used, "a cheap auction-house pattern still wins")
end)

step("known recipes are always usable, and cost nothing to learn", function()
  local res = fixPlan({ known = { [4] = true } })
  local used = false
  for _, st in ipairs(res.steps) do if st.r.name == "Dungeon Hat" then used = true end end
  check(used, "a dungeon recipe you know is fine")
  eq(res.totals.patterns, 5000, "only the gloves pattern is bought")
end)

step("one-time costs: an expensive pattern is dropped when the route can do without it", function()
  local cheap = fixPlan({ to = 100 })
  local dear = fixPlan({ to = 100, patternPrice = function() return 10000000 end })
  local function uses(res, name) for _, st in ipairs(res.steps) do if st.r.name == name then return true end end end
  check(uses(cheap, "Vendor Gloves"), "a 50s pattern for the last 20 points is worth it")
  check(not uses(dear, "Vendor Gloves"), "a 1000g pattern for a few points is not worth it")
  check(dear.stall == nil, "the route must still reach 100")
end)

step("the 90% buffer: mean plus 1.28 standard deviations of the geometric draws", function()
  local r = { learn = 1, yellow = 1, green = 1, gray = 3 } -- chance 1 at 1, 0.5 at 2
  local n, n90 = P.craftsBetween(r, 2, 3)
  eq(n, 2, "expected crafts at 50%")
  -- mean 2, variance (1-0.5)/0.25 = 2: 2 + 1.2816 * 1.414 = 3.81 -> 4
  eq(n90, 4, "90% crafts")
  local res = fixPlan({ oneTime = false })
  for _, st in ipairs(res.steps) do check(st.n90 >= st.n, "n90 below n") end
end)

step("the route's 90% buffer is shared out by variance: orange steps get none, the whole route ~90%", function()
  local res = fixPlan({ oneTime = false, buffer = true })
  local total, extra, own = 0, 0, 0
  for _, st in ipairs(res.steps) do
    total = total + st.var
    extra = extra + (st.n90 - st.crafts)
    if st.var == 0 then eq(st.n90, st.n, "an orange step got a buffer") end
    check(st.n90 >= st.n, "n90 below n")
    -- each step at its own 90% would need this much more
    own = own + (math.ceil(st.crafts + P.Z90 * math.sqrt(st.var) - 1e-6) - st.crafts)
  end
  local want = P.Z90 * math.sqrt(total)
  check(extra >= want - 1e-6, ("route buffer %.2f below the 90%% point %.2f"):format(extra, want))
  check(extra <= want + #res.steps, "more than rounding over the 90% point")
  check(extra < own, ("the shared buffer (%.1f) should be smaller than every step's own (%.1f)"):format(extra, own))
end)

step("buy or craft: your pick for an intermediate wins over the cheaper way", function()
  local made = function(res) for _, c in ipairs(res.shop.crafted) do if c.id == 100 then return true end end return false end
  check(made(fixPlan({ oneTime = false })), "bolts are made (cheaper)")
  local buy = fixPlan({ oneTime = false, choice = function(id) return id == 100 and "buy" or nil end })
  check(not made(buy), "bolts still made with 'buy' picked")
  local bought = false
  for _, x in ipairs(buy.shop.raw) do if x.id == 100 then bought = x.n > 0 end end
  check(bought, "bolts not on the shopping list")
  -- 'craft' makes them even when buying is cheaper
  prices[100] = 50
  check(not made(fixPlan({ oneTime = false })), "cheap bolts should be bought")
  check(made(fixPlan({ oneTime = false, choice = function(id) return id == 100 and "craft" or nil end })), "'craft' picked but bought")
  prices[100] = 300
end)

step("bulk materials: 3 scraps for 1 leather only when it saves a lot, not a few coppers", function()
  local fx = {
    R({ spell = 41, name = "Light Leather", creates = 140, learn = 1, yellow = 20, green = 25, gray = 30, mats = { { 141, 3 } } }),
    R({ spell = 42, name = "Leather Thing", creates = 142, learn = 1, yellow = 60, green = 70, gray = 80, mats = { { 140, 2 } } }),
  }
  local pr = { [140] = 84, [141] = 21 }
  local function made(hassle)
    local res = P.plan(fx, { from = 1, to = 50, side = "a", known = { [41] = true, [42] = true }, price = function(id) return pr[id] end, hassle = hassle })
    for _, c in ipairs(res.shop.crafted) do if c.id == 140 then return true end end
    return false
  end
  check(made(nil), "without the hassle rule the cheaper scraps win")
  check(not made(true), "63c of scraps vs 84c leather: buy the leather")
  eq(ns.guide.saving({ buying = true, craftU = 63, price = 84, short = 100 }), 2100, "the offer: make it, save 21s")
  check(ns.guide.saving({ buying = true, craftU = 90, price = 84, short = 100 }) == nil, "no offer when making costs more")
  pr[141] = 15  -- 45c vs 84c: worth it
  check(made(true), "a big saving still makes it")
  -- a dear material: 5 cloth at 35s make a bolt for 1g 75s instead of 1g 97s: 22s each is worth the crafts
  pr[140], pr[141] = 19700, 3500
  local keep = fx[1].mats
  fx[1].mats = { { 141, 5 } }
  check(made(true), "1g 75s vs 1g 97s: make the bolts")
  pr[141] = 3900 -- 1g 95s vs 1g 97s: 2s each isn't
  check(not made(true), "2s a bolt: buy them")
  fx[1].mats = keep
  -- the guide says what making costs, or that buying is cheaper
  local mk = ns.guide.makeInstead({ buying = true, makeR = { yield = 1, mats = { { 4338, 5 } } }, craftU = 17500, price = 19700, short = 9 })
  check(mk and mk.mats == ("45 %s"):format((ns.itemInfo(4338))), "the cloth: " .. tostring(mk and mk.mats))
  eq(mk.cost, 157500, "9 bolts for 15g 75s")
  eq(mk.save, 19800, "saves 1g 98s")
  check(mk.line:find("^Make 9 yourself: ") and mk.line:find("for 9 (45 ", 1, true) and mk.line:find("making saves .- in total"), "line: " .. mk.line)
  local dear = ns.guide.makeInstead({ buying = true, makeR = { yield = 1, mats = { { 4338, 5 } } }, craftU = 21000, price = 19700, short = 9 })
  check(dear and dear.save == nil and dear.line:find("^Buying is cheaper"), "making costlier: " .. tostring(dear and dear.line))
end)

step("reputation: a vendor pattern behind a standing only once you have it", function()
  local fx = {
    R({ spell = 31, name = "Plain", creates = 130, learn = 1, yellow = 30, green = 40, gray = 50, mats = { { 10, 3 } } }),
    R({ spell = 32, name = "Rep Robe", creates = 131, learn = 1, yellow = 60, green = 70, gray = 80, mats = { { 10, 1 } }, item = 950,
      tier = { a = 3, h = 3 }, why = { a = "rep", h = "rep" }, trained = false }),
  }
  local function uses(res) for _, st in ipairs(res.steps) do if st.r.spell == 32 then return st end end end
  local base = { from = 1, to = 60, side = "a", known = {}, price = function() return 100 end, patternPrice = function() return 500 end }
  check(not uses(P.plan(fx, base)), "a reputation pattern without the standing")
  base.repOk = function(r) return r.spell == 32 end
  local res = P.plan(fx, base)
  local st = uses(res)
  check(st and st.rep, "a reputation pattern you can buy is not used")
  eq(res.totals.patterns, 500, "its price counts")
  -- the game's standing: Friendly (5) meets "friendly" (4 in the data, 0 Hated .. 7 Exalted), Neutral doesn't
  local r = ns.recipes(197)[1]
  local item
  for id, ri in pairs(ns.DATA.recipeItems) do if ri.rep then item = id; break end end
  check(item, "no reputation pattern in the data")
  local need = ns.DATA.recipeItems[item].rep
  local fake = { item = item }
  C_Reputation = { GetNumFactions = function() return 1 end,
    GetFactionDataByIndex = function() return { name = need[1], reaction = need[2] + 1 } end }
  check(ns.repOk(fake), "standing met")
  C_Reputation.GetFactionDataByIndex = function() return { name = need[1], reaction = need[2] } end
  check(not ns.repOk(fake), "one standing short")
  C_Reputation = nil
  check(not ns.repOk(fake), "an unknown standing counted as met")
  check(r, "recipes")
end)

step("prices: the cheaper of vendor and auction house, a tie to the vendor", function()
  local THREAD = 2320
  local v = ns.prices.vendor(THREAD)
  check(v, "thread has a vendor price")
  local ah
  EverlookDBAuctionsAPI = { version = 6, price = function(id) if id == THREAD then return ah, 600 end end }
  ah = v * 2
  local p, how = ns.prices.unit(THREAD)
  eq(how, "vendor", "dearer auction")
  ah = v
  p, how = ns.prices.unit(THREAD)
  eq(how, "vendor", "a tie")
  ah = math.max(1, v - 1)
  if ah < v then
    p, how = ns.prices.unit(THREAD)
    eq(how, "ah", "cheaper auction"); eq(p, ah, "its price")
    eq(ns.prices.where(THREAD), "ah", "where")
  end
  local newest, oldest, src = ns.prices.ages({ THREAD, 2589 })
  eq(newest, 600, "age"); eq(src, "EverlookDB Auctions", "source")
  eq(ns.prices.ageText(600), "10 min", "age text")
  EverlookDBAuctionsAPI = nil
end)

step("rank trainings at the caps you still have to raise", function()
  local ranks = { { 75, 1, 5, 10 }, { 150, 50, 10, 450 }, { 225, 125, 20, 4500 }, { 300, 200, 35, 50000 } }
  local tr = P.trainings(ranks, 1, 300, 75)
  eq(#tr, 3, "three trainings from Apprentice")
  eq(tr[1].step, 2, "Journeyman first")
  eq(tr[1].at, 50, "at 50")
  eq(tr[1].fee, 450, "fee")
  eq(#P.trainings(ranks, 112, 300, 150), 2, "Journeyman already trained")
  eq(#P.trainings(ranks, 112, 150, 150), 0, "target at the cap")
  local res = fixPlan({ to = 120, ranks = ranks, maxSkill = 75, oneTime = false })
  eq(#res.trainings, 1, "1-120 passes 75 only")
  eq(res.totals.fees, 450, "training fee in the totals")
end)

step("owned materials count as free and leave the shopping list", function()
  local res = fixPlan({ oneTime = false, owned = { [10] = 100000, [11] = 100000 } })
  eq(res.totals.mats, 0, "nothing to buy")
  local res2 = fixPlan({ oneTime = false })
  check(res2.totals.mats > 0, "something to buy without stock")
end)

step("orange first, then yellow; green only as a last resort, and the step says so", function()
  local function plan(fx, pr, o)
    local base = { from = 1, to = 60, side = "a", known = {}, oneTime = false, price = function(id) return pr[id] end }
    for k, v in pairs(o or {}) do base[k] = v end
    return P.plan(fx, base)
  end
  local function at(res, s) for _, st in ipairs(res.steps) do if st.from <= s and s <= st.to then return st end end end
  -- orange (dearer, within twice the yellow one's cost per point) beats yellow
  local fx = {
    R({ spell = 41, name = "Yellow", creates = 140, learn = 1, yellow = 20, green = 40, gray = 60, mats = { { 10, 1 } } }),
    R({ spell = 42, name = "Orange", creates = 141, learn = 25, yellow = 70, green = 80, gray = 90, mats = { { 11, 1 } } }),
  }
  local res = plan(fx, { [10] = 100, [11] = 200 })
  eq(at(res, 30).r.name, "Orange", "orange before a cheaper yellow")
  -- but not at any price: far more than twice the yellow cost per point, the yellow one stays
  res = plan(fx, { [10] = 100, [11] = 5000 }, { to = 38 })
  eq(at(res, 30).r.name, "Yellow", "an orange recipe at 50 times the price")
  -- yellow beats green however cheap the green one is; no green point while something yellow exists
  local fx2 = {
    R({ spell = 43, name = "Green", creates = 142, learn = 1, yellow = 5, green = 10, gray = 60, mats = { { 10, 1 } } }),
    R({ spell = 44, name = "Yellow", creates = 143, learn = 1, yellow = 12, green = 40, gray = 60, mats = { { 11, 1 } } }),
  }
  res = plan(fx2, { [10] = 1, [11] = 1000 }, { to = 40 })
  eq(at(res, 30).r.name, "Yellow", "yellow before a cheap green")
  for _, st in ipairs(res.steps) do check(not st.green, "a green step while yellow exists") end
  -- green only when nothing else exists, flagged
  res = plan({ fx2[1] }, { [10] = 1 }, { to = 40 })
  check(at(res, 30) and at(res, 30).green, "the green step is not flagged")
end)

step("about the same cost: the more valuable product wins; what a craft gets back comes off its cost", function()
  local fx = {
    R({ spell = 51, name = "Plain", creates = 150, learn = 1, yellow = 50, green = 60, gray = 70, mats = { { 10, 1 } } }),
    R({ spell = 52, name = "Worth", creates = 151, learn = 1, yellow = 50, green = 60, gray = 70, mats = { { 11, 1 } } }),
  }
  local function first(pr, o)
    local base = { from = 1, to = 40, side = "a", known = {}, oneTime = false, price = function(id) return pr[id] end }
    for k, v in pairs(o or {}) do base[k] = v end
    return P.plan(fx, base).steps[1].r.name
  end
  local worth = function(r) return r.spell == 52 and 40 or 0 end
  eq(first({ [10] = 100, [11] = 110 }), "Plain", "the cheaper one without a product worth more")
  eq(first({ [10] = 100, [11] = 110 }, { worth = worth }), "Worth", "10% dearer, product worth 40 more")
  eq(first({ [10] = 100, [11] = 130 }, { worth = function(r) return r.spell == 52 and 100000 or 0 end }), "Plain", "30% dearer is not about the same")
  -- a reliable return (a vendor price) is taken off the cost itself
  eq(first({ [10] = 100, [11] = 150 }, { back = function(r) return r.spell == 52 and 80 or 0 end }), "Worth", "150 - 80 beats 100")
  -- the data and the auction house: a good with a real stock sells, gear counts at its vendor price
  local made = ns.DATA.made
  check(made and made[2996] and made[2996][2] == 1, "Bolt of Linen Cloth is a good")
  eq((ns.prices.back(2996)), made[2996][1], "no auction data: the vendor price")
  EverlookDBAuctionsAPI = { version = 6, price = function(id) if id == 2996 then return 1000, 60, 500, 20 end end }
  local v, how = ns.prices.back(2996)
  eq(v, 950, "auction price less the 5% cut"); eq(how, "ah", "sold at the auction house")
  eq((ns.prices.back(2996, true)), made[2996][1], "routes not counting resale: the vendor price only")
  EverlookDBAuctionsAPI = { version = 6, price = function(id) if id == 2996 then return 1000, 60, 3, 1 end end }
  eq((ns.prices.back(2996)), made[2996][1], "three up for sale is no market: the vendor price")
  local gear
  for id, m in pairs(made) do if m[2] == 0 and m[1] > 0 then gear = id; break end end
  EverlookDBAuctionsAPI = { version = 6, price = function() return 99999999, 60, 500, 20 end }
  eq((ns.prices.back(gear)), made[gear][1], "a weapon or armour piece counts at its vendor price")
  EverlookDBAuctionsAPI = nil
end)

step("unpriced materials: never in totals, counted, and the route says it estimated", function()
  local res = P.plan(fixture, { from = 1, to = 60, side = "a", known = {}, oneTime = false,
    price = function(id) if id == 10 then return nil end return prices[id] end, estimate = function() return 100 end })
  check(res.totals.matsUnpriced >= 1, "unpriced not counted")
  check(res.estimated, "route not marked as estimated")
  for _, x in ipairs(res.shop.raw) do if x.id == 10 then eq(x.price, nil, "a guessed price in the list") end end
end)

step("tools: make or buy the tool before the first step that needs it, unless you have one", function()
  local tools = { [162] = { "Blacksmith Hammer", { 500 } }, [373] = { "Runed Copper Rod", { 501 } } }
  local fx = {
    R({ spell = 21, name = "Hammered Bar", creates = 120, learn = 1, yellow = 40, green = 50, gray = 60, mats = { { 10, 1 } }, tools = { 162 } }),
    R({ spell = 22, name = "Rodded Bar", creates = 121, learn = 30, yellow = 70, green = 85, gray = 100, mats = { { 10, 1 } }, tools = { 373 } }),
    -- the rod: never a cheap skill-up (one point, dear), so the route does not make it on its own
    R({ spell = 23, name = "Runed Copper Rod", creates = 501, learn = 1, yellow = 1, green = 1, gray = 2, mats = { { 12, 1 } } }),
  }
  local pr = { [10] = 100, [12] = 5000, [500] = 1800 }
  local function plan(o)
    local base = { from = 1, to = 90, side = "a", known = {}, oneTime = false, tools = tools, price = function(id) return pr[id] end }
    for k, v in pairs(o or {}) do base[k] = v end
    return P.plan(fx, base)
  end
  local res = plan()
  eq(#res.tools, 2, "two tools")
  eq(res.tools[1].kind, "buy", "the hammer: no recipe makes it")
  eq(res.tools[1].item, 500, "hammer item")
  eq(res.tools[1].at, 1, "before the first step")
  eq(res.tools[2].kind, "make", "the rod: a recipe makes it")
  eq(res.tools[2].r.spell, 23, "the rod's recipe")
  local shop = {}
  for _, x in ipairs(res.shop.raw) do shop[x.id] = x.n end
  eq(shop[500], 1, "the hammer on the shopping list")
  eq(shop[12], 1, "the rod's material on the shopping list")
  check(res.totals.mats >= 1800 + 5000, "tools in the material total")
  local have = plan({ hasItem = function(id) return id == 500 or id == 501 end })
  eq(#have.tools, 0, "you have both")
  local none = P.plan(fx, { from = 1, to = 90, side = "a", known = {}, oneTime = false, price = function(id) return pr[id] end })
  eq(#none.tools, 0, "no tool data, no tool steps")
  eq(#none.steps, #res.steps, "tools never change the route")
end)

-- real data
step("real data: tools, rank fees and learn sources", function()
  local D = ns.DATA
  local hammer = D.tools[162]
  check(hammer and hammer[1] == "Blacksmith Hammer", "the Blacksmith Hammer tool")
  eq(hammer[2][1], 5956, "the plain hammer first")
  check(D.items[5956] and D.items[5956][4], "the hammer has a vendor price")
  check(#D.items[5956][7] > 0, "the hammer has vendors")
  local bs, needing = ns.recipes(164), 0
  for _, r in ipairs(bs) do if r.tools then needing = needing + 1 end end
  check(needing > 100, "Blacksmithing recipes that need the hammer: " .. needing)
  for _, sk in ipairs({ 129, 182, 186, 393 }) do
    check(D.ranks[sk][1][4] and D.ranks[sk][2][4], sk .. ": Apprentice and Journeyman fees")
  end
  -- a Merchant's Favor pattern with its vendor, and a pattern only AllTheThings names a dropper for
  local fav, attDrop = false, false
  for _, ri in pairs(D.recipeItems) do
    local s = ri.sold
    if s then for i = 1, #s, 6 do if D.currencies[s[i + 1]] == "Merchant's Favor" and s[i + 2] > 0 and D.npcs[s[i]] then fav = true end end end
    local d = ri.drop
    if d then for i = 1, #d, 3 do if d[i + 1] == -1 and D.sources[d[i + 2]] == "AllTheThings" then attDrop = true end end end
  end
  check(fav, "no Merchant's Favor pattern with a placed vendor")
  check(attDrop, "no AllTheThings dropper")
  local blacksmith = P.plan(bs, { from = 1, to = 75, side = "a", known = {}, oneTime = false, tools = D.tools,
    price = function(id) local it = D.items[id]; return it and (it[4] or it[5] * 100) or nil end })
  check(blacksmith.tools[1] and blacksmith.tools[1].key == 162, "Blacksmithing 1-75 starts with the hammer")
  eq(blacksmith.tools[1].kind, "buy", "the hammer is bought")
end)

local tailoring
step("Tailoring 1-300 with set prices gives a fixed route through the real data", function()
  tailoring = ns.recipes(197)
  check(#tailoring > 100, "Tailoring recipes")
  local function price(id)
    local it = ns.DATA.items[id]
    return it and (it[4] or it[5] * 100) or nil
  end
  local res = P.plan(tailoring, { from = 1, to = 300, side = "a", known = {}, price = price, oneTime = false,
    patternPrice = ns.prices.pattern })
  check(#res.steps > 5, "too few steps")
  eq(res.steps[1].r.name, "Bolt of Linen Cloth", "first step")
  for _, st in ipairs(res.steps) do
    check((st.r.tier.a or 9) <= 2, st.r.name .. " is not reliably learnable (tier " .. tostring(st.r.tier.a) .. ")")
    check(st.r.why.a ~= "dungeon", st.r.name .. " is a dungeon recipe")
  end
  local again = P.plan(tailoring, { from = 1, to = 300, side = "a", known = {}, price = price, oneTime = false,
    patternPrice = ns.prices.pattern })
  eq(#again.steps, #res.steps, "the same input gives the same route")
  for i, st in ipairs(res.steps) do eq(again.steps[i].r, st.r, "step " .. i) end
end)

step("parity with everlookdb.com's route: the same recipes, step by step (Tailoring, First Aid, Cooking; Alliance)", function()
  check(PARITY, "no parity data (node or the Quarry repo missing)")
  for _, skill in ipairs({ 197, 129, 185 }) do
    local site = PARITY[skill]
    check(site, "no site route for " .. skill)
    local recipes = ns.recipes(skill)
    local res = P.plan(recipes, { from = 1, to = 300, side = "a", known = {}, oneTime = false,
      price = function(id) local it = ns.DATA.items[id]; return it and it[5] or nil end,
      estimate = function() return 3 end })
    local mine = {}
    for _, st in ipairs(res.steps) do mine[#mine + 1] = st.from .. "-" .. st.to .. ":" .. st.r.spell .. "x" .. st.n end
    local theirs = {}
    for _, st in ipairs(site) do theirs[#theirs + 1] = st[1] .. "-" .. st[2] .. ":" .. st[3] .. "x" .. st[4] end
    eq(table.concat(mine, " "), table.concat(theirs, " "), ns.profName(skill) .. " route")
    eq(res.stall, PARITY[skill .. ":stall"], ns.profName(skill) .. " stall")
  end
  -- a part of a route: Tailoring 105-230, where the bolts the later steps need are steps of their own
  local site = PARITY["197@105-230"]
  check(site, "no site route for Tailoring 105-230")
  local res = P.plan(ns.recipes(197), { from = 105, to = 230, side = "a", known = {}, oneTime = false,
    price = function(id) local it = ns.DATA.items[id]; return it and it[5] or nil end,
    estimate = function() return 3 end })
  local mine, theirs = {}, {}
  for _, st in ipairs(res.steps) do mine[#mine + 1] = st.from .. "-" .. st.to .. ":" .. st.r.spell .. "x" .. st.n end
  for _, st in ipairs(site) do theirs[#theirs + 1] = st[1] .. "-" .. st[2] .. ":" .. st[3] .. "x" .. st[4] end
  eq(table.concat(mine, " "), table.concat(theirs, " "), "Tailoring 105-230 route")
end)

step("crafts the route makes anyway (bolts for later steps) are skill-up steps, made while they still give points", function()
  local rs = ns.recipes(197)
  local by = {}
  for _, r in ipairs(rs) do by[r.name] = r end
  -- auction prices: cloth, and ready-made bolts dear enough that the route makes its own
  local AH = { [2589] = 30, [2592] = 60, [4306] = 150, [4338] = 150, [14047] = 300,
    [2996] = 60, [2997] = 150, [4305] = 1200, [4339] = 1500, [14048] = 3000 }
  local function price(id) if AH[id] then return AH[id] end local it = ns.DATA.items[id]; return it and (it[4] or it[5] * 100) or nil end
  -- what a vendor pays for the crafts: it makes cheap filler look free, the case the player met
  local function back(r) local m = r.creates and ns.DATA.made[r.creates]; return (m and m[1] or 0) * r.yield end
  local o = { from = 105, to = 230, side = "a", known = {}, price = price, back = back, hassle = true, patternPrice = ns.prices.pattern }
  local keep = P.NEED_ROUNDS
  P.NEED_ROUNDS = 0
  local old = P.plan(rs, o)
  P.NEED_ROUNDS = keep
  local new = P.plan(rs, o)
  local bolts = { [by["Bolt of Silk Cloth"]] = true, [by["Bolt of Mageweave"]] = true, [by["Bolt of Runecloth"]] = true }
  local function filler(res)
    local n = 0
    for _, st in ipairs(res.steps) do if not bolts[st.r] then n = n + st.n end end
    return n
  end
  local function stepOf(res, name)
    for _, st in ipairs(res.steps) do if st.r.name == name then return st end end
  end
  -- before: no Bolt of Mageweave step though 100+ are made for the vests; the silk bolts' points were not counted as owed
  check(not stepOf(old, "Bolt of Mageweave"), "the old route already had a Bolt of Mageweave step")
  for _, name in ipairs({ "Bolt of Silk Cloth", "Bolt of Mageweave", "Bolt of Runecloth" }) do
    local st = stepOf(new, name)
    check(st and st.need and st.sunk > 0, name .. " is a step the route owes")
    eq(st.from, math.max(105, by[name].learn), name .. " starts as soon as it is learnable")
    check(st.to < by[name].gray, name .. " stops before gray")
  end
  eq(stepOf(new, "Bolt of Mageweave").to + 1, 147, "Bolt of Mageweave until it turns green (147)")
  check(filler(new) < filler(old), ("fewer filler crafts: %d, was %d"):format(filler(new), filler(old)))
  check(new.totals.total <= old.totals.total, ("no dearer: %d, was %d"):format(new.totals.total, old.totals.total))
  -- the Make rows keep only what is made while gray
  local made = {}
  for _, c in ipairs(new.shop.crafted) do made[c.id] = c.n end
  local before = {}
  for _, c in ipairs(old.shop.crafted) do before[c.id] = c.n end
  check(made[4339] < before[4339], "the Mageweave bolts made in the step are off the Make row")
  print(("         105-230: filler %d -> %d crafts, total %d -> %d copper"):format(filler(old), filler(new), old.totals.total, new.totals.total))
end)

step("trips: Tailoring 105-230 with 40 free slots, one trainer each who serves you, never cut for the bags, nothing needed that wasn't brought", function()
  local G, St, Tr = ns.guide, ns.stock, ns.trips
  local me = ns.me()
  local keepBags, keepBank, keepFree = me.bags, me.bank, St.freeSlots
  me.bags, me.bank = {}, {}
  St.freeSlots = function() return 40 end
  local rt = ns.plans.calculate(197, 230, 105)
  check(rt, "no route")
  local trips = G.trips(rt, 105)
  check(#trips >= 2, "one trip for 125 points")
  eq(trips.free, 40, "the free slots")
  local ranks = ns.DATA.ranks[197]
  local held = {} -- what you carry or banked, trip to trip
  local learnedBefore = {} -- recipes learned on earlier trips
  local lines = {}
  for k, t in ipairs(trips) do
    -- the bags never cut a trip: one that carries more says by how much
    eq(t.room, 40 - Tr.SPARE, "the room")
    eq(t.over, t.slots > t.room and t.slots - t.room or nil, ("trip %d: %d slots"):format(k, t.slots))
    check(t.why ~= "bags", "cut for the bags")
    eq(t.slots, t.matSlots + t.outRoom, "materials + output room")
    if k > 1 then eq(t.from, trips[k - 1].to, "trip " .. k .. " starts where the last ended") end
    -- one trainer per trip: every recipe and rank from it, each learned once the skill allows, before the step needs it
    local first = {}
    for _, c in ipairs(t.steps) do first[c.r.spell] = first[c.r.spell] or c.from end
    for _, x in ipairs(t.learn) do
      local r = x.r
      check(x.at >= r.learn and x.at >= t.from and x.at <= first[r.spell], ("trip %d learns %s at %d (taught from %d, crafted from %d)"):format(k, r.name, x.at, r.learn, first[r.spell]))
      local list = ranks[Tr.rankFor(ranks, r.learn)][5]
      local ok = false
      for _, id in ipairs(list) do if id == t.trainer then ok = true end end
      check(ok, ("trip %d: %s isn't taught by its trainer"):format(k, r.name))
      check(Tr.trainerMin(ranks, t.trainer) <= x.at, ("trip %d: %s learned at %d, its trainer serves from %d"):format(k, r.name, x.at, Tr.trainerMin(ranks, t.trainer)))
    end
    for _, x in ipairs(t.ranks) do
      check(x.at >= x.tr.at and x.at <= x.tr.cap, ("trip %d trains a rank at %d (from %d, needed at %d)"):format(k, x.at, x.tr.at, x.tr.cap))
      local ok = false
      for _, id in ipairs(ranks[x.tr.step][5]) do if id == t.trainer then ok = true end end
      check(ok, ("trip %d: its trainer doesn't teach the rank"):format(k))
    end
    -- nothing is needed that wasn't brought (or made first, or made on the way, or banked by an earlier trip)
    local inv = {}
    for id, n in pairs(held) do inv[id] = n end
    for _, b in ipairs(t.bring) do inv[b.id] = (inv[b.id] or 0) + b.n end
    for _, m in ipairs(t.make) do
      -- made before the trip: a recipe known by then, at a skill reached by then
      check(m.r.learn <= t.from, ("trip %d makes %s before it, at %d (needs %d)"):format(k, m.r.name, t.from, m.r.learn))
      check(m.r.auto or ns.plans.knows(197, m.r.spell) or learnedBefore[m.r.spell], ("trip %d makes %s before learning it"):format(k, m.r.name))
      for _, mm in ipairs(ns.matsOf(m.r)) do inv[mm[1]] = (inv[mm[1]] or 0) - m.crafts * mm[2] end
      inv[m.id] = (inv[m.id] or 0) + m.n
    end
    for _, c in ipairs(t.steps) do
      for _, m in ipairs(ns.matsOf(c.r)) do
        inv[m[1]] = (inv[m[1]] or 0) - c.n * m[2]
        check(inv[m[1]] >= 0, ("trip %d, %s: %d %s short"):format(k, c.r.name, -inv[m[1]], (ns.itemInfo(m[1]))))
      end
      if c.r.creates and c.r.creates ~= 0 then inv[c.r.creates] = (inv[c.r.creates] or 0) + c.n * c.r.yield end
    end
    held = {}
    for _, x in ipairs(t.learn) do learnedBefore[x.r.spell] = true end
    for _, x in ipairs(t.patterns) do learnedBefore[x.r.spell] = true end
    -- made on the trip: never before the skill for it
    for _, m in ipairs(t.makeLater or {}) do
      check(m.r.learn <= m.at, ("trip %d makes %s at %d (needs %d)"):format(k, m.r.name, m.at, m.r.learn))
      for _, c in ipairs(t.steps) do
        if c.i == m.before then check(c.from >= m.r.learn, ("trip %d: %s used at %d, made from %d"):format(k, m.r.name, c.from, m.r.learn)) end
      end
    end
    for _, x in ipairs(t.keep) do held[x.id] = x.n end
    lines[#lines + 1] = Tr.summary(t, function(id) return (ns.itemInfo(id)) end, G.npcName, function(tr) return ns.DATA.rankNames[tr.step] end)
      .. (" [%d slots, %s]"):format(t.slots, tostring(t.why))
    if os.getenv("TRIPS_DEBUG") then
      for _, b in ipairs(t.bring) do lines[#lines + 1] = ("    bring %s %d: bags %d bank %d mail %d alts %d buy %d"):format((ns.itemInfo(b.id)), b.n, b.bags, b.bank, b.mail, #b.alts, b.buy) end
      for _, m in ipairs(t.make) do lines[#lines + 1] = ("    make %s %d"):format((ns.itemInfo(m.id)), m.n) end
      for _, c in ipairs(t.steps) do lines[#lines + 1] = ("    craft %s x%d %d-%d"):format(c.r.name, c.n, c.from, c.to) end
      for _, x in ipairs(t.keep) do lines[#lines + 1] = ("    keep %s %d"):format((ns.itemInfo(x.id)), x.n) end
      for _, x in ipairs(t.sell) do lines[#lines + 1] = ("    sell %s %d"):format((ns.itemInfo(x.id)), x.n) end
    end
  end
  print("         " .. table.concat(lines, "\n         "))
  -- the guide writes out every trip, the prep not done yet: a heading each, and a Bring row per item it brings
  local rows = G.rows(rt, 105)
  local heads, brings = 0, 0
  for _, r in ipairs(rows) do
    if r.kind == "head" and r.tripHead then heads = heads + 1 end
    if r.kind == "item" and r.mode == "bring" then brings = brings + 1 end
  end
  local want = 0
  for _, t in ipairs(trips) do want = want + #t.bring end
  eq(heads, #trips, "a heading per trip")
  -- in skill order: a recipe or rank to learn at X comes after the crafts that reach X, never before
  local learnedAt = 0
  for _, r in ipairs(rows) do
    if r.kind == "head" and r.tripHead then learnedAt = 0 end
    if (r.kind == "learn" or r.kind == "train") and r.at then
      check(r.at >= learnedAt, ("learn rows out of order: %d after %d"):format(r.at, learnedAt))
      learnedAt = r.at
    end
    if r.kind == "step" then check(r.st.to > learnedAt, ("step %d-%d listed after learning at %d"):format(r.st.from, r.st.to, learnedAt)) end
  end
  eq(brings, want, "a row per item each trip brings")
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
end)

step("prep: alts' materials mailed over and the AH part bought for the whole route, gray bolts made now; then the trips need neither", function()
  local G, St, Tr = ns.guide, ns.stock, ns.trips
  local me = ns.me()
  local keepBags, keepBank, keepFree, keepApi, keepUse = me.bags, me.bank, St.freeSlots, EverlookDBAuctionsAPI, ns.settings().useAuctions
  me.bags, me.bank = {}, {}
  St.freeSlots = function() return 40 end
  -- auction prices: cloth cheap, ready-made bolts dear (so the route makes its own)
  local AH = { [4306] = 150, [4338] = 150, [14047] = 300, [4305] = 1200, [4339] = 1500, [14048] = 3000 }
  EverlookDBAuctionsAPI = { version = 1, price = function(id) if AH[id] then return AH[id], 600, 100 end end }
  ns.settings().useAuctions = true
  EverlookCraftDB.chars["Player-1-Mirelle"] = { name = "Mirelle", realm = "Mock Realm", side = "a", profs = {}, bags = { [4306] = 30 }, bank = {} }
  -- Bolt of Silk Cloth known: only a recipe you know is made before the trips
  local prof = me.profs[197]
  local keepKnown = prof and prof.known and prof.known[3839]
  if prof then prof.known = prof.known or {}; prof.known[3839] = true end
  local how = function(id) local _, h = ns.prices.unit(id) return h end
  local rt = ns.plans.calculate(197, 230, 126)
  check(rt, "no route")
  local trips = G.trips(rt, 126)
  local prep = Tr.prep(trips, 126, how)
  -- Mirelle's silk is mailed over
  local mailed = 0
  for _, a in ipairs(prep.mail) do
    if a.c.name == "Mirelle" then for _, x in ipairs(a.items) do if x.id == 4306 then mailed = x.n end end end
  end
  eq(mailed, 30, "Silk Cloth from Mirelle")
  -- the AH part, never a vendor good
  local cloth = false
  for _, x in ipairs(prep.buy) do
    check(how(x.id) ~= "vendor", (ns.itemInfo(x.id)) .. " (a vendor good) bought in the prep")
    if x.id == 4306 then cloth = true end
  end
  check(cloth, "Silk Cloth not on the prep's AH list")
  -- Bolts of Silk Cloth are gray at 126: made in the prep; Bolts of Mageweave still give points (140-147): on their trip
  local silk, mage = false, false
  for _, m in ipairs(prep.make) do
    if m.id == 4305 then silk = true end
    if m.id == 4339 then mage = true end
  end
  check(silk, "gray Bolts of Silk Cloth not made in the prep")
  check(not mage, "Bolts of Mageweave made in the prep, though they still give points")
  local owedStep = false
  for _, st in ipairs(rt.steps) do if st.spell == 3865 and st.need then owedStep = true end end
  check(owedStep, "the Bolt of Mageweave step the route owes")
  -- the prep done: all of it in the bank (the silk made into bolts), Mirelle's mailed over
  for _, a in ipairs(prep.mail) do for _, x in ipairs(a.items) do me.bank[x.id] = (me.bank[x.id] or 0) + x.n end end
  EverlookCraftDB.chars["Player-1-Mirelle"].bags = {}
  for _, x in ipairs(prep.buy) do me.bank[x.id] = (me.bank[x.id] or 0) + x.n end
  for _, m in ipairs(prep.make) do
    for _, mm in ipairs(ns.matsOf(m.r)) do me.bank[mm[1]] = (me.bank[mm[1]] or 0) - m.crafts * mm[2] end
    me.bank[m.id] = (me.bank[m.id] or 0) + m.n
  end
  local after = G.trips(rt, 126)
  eq(Tr.prep(after, 126, how).left, 0, "the prep is done")
  for k, t in ipairs(after) do
    for _, b in ipairs(t.bring) do
      eq(#b.alts, 0, ("trip %d: %s from an alt"):format(k, (ns.itemInfo(b.id))))
      check(b.buy == 0 or how(b.id) == "vendor", ("trip %d: %d %s at the AH"):format(k, b.buy, (ns.itemInfo(b.id))))
    end
  end
  -- the guide: prep done, the first trip in full
  local heads = {}
  for _, r in ipairs(G.rows(rt, 126)) do if r.kind == "head" and not r.choiceHead then heads[#heads + 1] = r.text end end
  local hj = table.concat(heads, "|"):gsub("|%+ Prep for later trips", "")
  check(hj:find("^Prep for trip 1 %(now%) on [^|]+|Trip 1 of"), "heads: " .. table.concat(heads, "|"))
  EverlookCraftDB.chars["Player-1-Mirelle"] = nil
  if prof then prof.known[3839] = keepKnown end
  me.bags, me.bank, St.freeSlots, EverlookDBAuctionsAPI = keepBags, keepBank, keepFree, keepApi
  ns.settings().useAuctions = keepUse
  EverlookCraftChar.routes[197] = nil
end)

step("trips: an Alliance recipe Darnassus doesn't teach sends you to Stormwind, for it and the rank in one visit", function()
  local rs = ns.recipes(197)
  local red
  for _, r in ipairs(rs) do if r.name == "Red Swashbuckler's Shirt" then red = r end end
  check(red and red.trained and red.learn == 140, "Red Swashbuckler's Shirt: a trainer recipe from 140")
  local ranks = ns.DATA.ranks[197]
  local rt = { skill = 197, side = "a", from = 140, to = 160, tools = {},
    steps = { { spell = red.spell, from = 140, to = 150, n = 10, n90 = 10 }, { spell = red.spell, from = 150, to = 160, n = 12, n90 = 14 } },
    trainings = ns.planner.trainings(ranks, 140, 160, 150) }
  local trips = ns.trips.build(rt, {
    skillNow = 140, free = 80, stack = function() return 20 end, recipe = function() return red end,
    knows = function() return false end, matsOf = ns.matsOf, makerOf = function() return nil end,
    have = function() return { bags = 0, bank = 0, mail = 0, byChar = {} } end,
    crafts = function(st) return st.n end, chance = ns.planner.chance, ranks = ranks, side = "a",
    usable = function(id) local n = ns.DATA.npcs[id] return n and ns.map.usable(n[2], "a") end,
    nearest = function(ids) return ids[1] end,
  })
  eq(#trips, 1, "one trip: the rank and the recipe are both there at 140")
  local t = trips[1]
  eq(#t.learn, 1, "the recipe to learn")
  eq(#t.ranks, 1, "the rank to train")
  eq(ns.DATA.rankNames[t.ranks[1].tr.step], "Expert", "Expert before 150")
  eq(t.learn[1].at, 140, "the recipe now")
  eq(t.ranks[1].at, 140, "the rank now, in the same visit")
  local n = ns.DATA.npcs[t.trainer]
  eq(n[1], "Georgio Bolero", "the trainer")
  eq(ns.DATA.zones[n[3]][1], "Stormwind City", "in Stormwind")
  for _, id in ipairs(t.trainers) do
    local x = ns.DATA.npcs[id]
    check(x[2] ~= "h", "a Horde trainer offered: " .. x[1])
    check(ns.DATA.zones[x[3]][1] ~= "Darnassus", "a Darnassus trainer offered: " .. x[1])
  end
  -- on the step row: "learn at Georgio Bolero, Stormwind City", with the Map button

  rt.key, rt.at = ns.plans.keyOf(ns.settings()), time()
  EverlookCraftChar.routes[197], EverlookCraftChar.done[197] = rt, {}
  local G = ns.guide
  G.tripsOpen = true
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 80; G.render()
  G.tripsOpen = nil
  local said, map, train
  for i, v in ipairs(G.view) do
    local r = EverlookCraftGuide.rows[i]
    if v.kind == "step" and not said then
      said = r.name:GetText() or ""
      map = r.map:IsShown() and r.map.npcs and r.map.npcs[1]
    end
    if v.kind == "head" and v.text == "Craft" then train = v.right end
  end
  check(said and said:find("learn at Georgio Bolero, Stormwind City", 1, true), "step row: " .. tostring(said))
  eq(map and ns.DATA.npcs[map][1], "Georgio Bolero", "the Map button")
  eq(train, "at Georgio Bolero, Stormwind City", "the Craft heading names the trainer")
  ns.settings().guideRows = nil
  EverlookCraftChar.routes[197] = nil
  EverlookCraftGuide:Hide()
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("crafts owed: what you own of the material is used first, and a cooldown recipe is never one", function()
  local rs = ns.recipes(197)
  local AH = { [4306] = 150, [4338] = 150, [14047] = 300, [4305] = 1200, [4339] = 1500, [14048] = 3000 }
  local function price(id) if AH[id] then return AH[id] end local it = ns.DATA.items[id]; return it and (it[4] or it[5] * 100) or nil end
  local base = { from = 140, to = 200, side = "a", known = {}, price = price, hassle = true, patternPrice = ns.prices.pattern, oneTime = false }
  local function boltStep(res)
    for _, st in ipairs(res.steps) do if st.r.name == "Bolt of Mageweave" and st.need then return st end end
  end
  check(boltStep(P.plan(rs, base)), "owed Bolt of Mageweave step")
  -- with every bolt the route needs in the bank, none is owed: no bolt step for it
  local owned = setmetatable({ owned = { [4339] = 1000 } }, { __index = base })
  check(not boltStep(P.plan(rs, owned)), "bolts you own still made")
  -- demand never lists a cooldown recipe
  local cd = { skip = "cooldown", yield = 1, mats = { { 1, 1 } } }
  local need = P.demand({ { r = { mats = { { 99, 2 } } }, n = 3 } }, function(id) return id == 99 and { via = cd } or {} end,
    function(r) return r.mats end)
  eq(next(need), nil, "a cooldown recipe owed")
end)

-- the profession window
local function tradeSkill(o)
  C_TradeSkillUI = {
    GetAllRecipeIDs = function() return o.ids end,
    GetRecipeInfo = function(id) return { name = "r" .. id, learned = true } end,
    GetBaseProfessionInfo = function() return { professionName = o.name, professionID = o.pid, skillLevel = o.rank, maxSkillLevel = o.max } end,
    IsTradeSkillLinked = function() return o.linked end,
    IsTradeSkillGuild = function() return false end,
    IsNPCCrafting = function() return false end,
    GetRecipeSchematic = function(id)
      local m = o.reagents and o.reagents[id]
      if not m then return nil end
      local slots = {}
      for i = 1, #m, 2 do slots[#slots + 1] = { reagents = { { itemID = m[i] } }, quantityRequired = m[i + 1] } end
      return { reagentSlotSchematics = slots, outputItemID = 1 }
    end,
  }
end

step("the scanner refuses a linked profession", function()
  tradeSkill({ ids = { 2963, 2387 }, name = "Tailoring", pid = 197, rank = 120, max = 150, linked = true })
  eq(ns.scan.scan(), false, "a linked window was read")
  local p = ns.scan.mine(197)
  check(not (p.known and p.known[2963]), "linked recipes saved as yours")
end)

step("the scanner refuses a profession the skill list says you don't have", function()
  tradeSkill({ ids = { 2259 }, name = "Alchemy", pid = 171, rank = 50, max = 75 })
  eq(ns.scan.scan(), false, "someone else's Alchemy saved")
end)

step("the scanner saves your recipes and skill, and a reagent the server changed", function()
  -- the server's Linen Cloak takes 2 bolts instead of 1
  tradeSkill({ ids = { 2963, 2387 }, name = "Tailoring", pid = 197, rank = 120, max = 150,
    reagents = { [2963] = { 2589, 2 }, [2387] = { 2996, 2, 2320, 1 } } })
  eq(ns.scan.scan(), true, "not saved")
  local p = ns.scan.mine(197)
  check(p.known[2963] and p.known[2387], "known recipes")
  eq(p.rank, 120, "skill from the window")
  local fix = EverlookCraftDB.fixes[2387]
  check(fix and fix[1] == 2996 and fix[2] == 2, "reagent fix not saved")
  eq(EverlookCraftDB.fixes[2963], nil, "an unchanged recipe got a fix")
  local mats, fixed = ns.matsOf(ns.recipes(197).bySpell[2387])
  check(fixed and mats[1][2] == 2, "the planner doesn't use the fix")
end)

step("stock: bags, bank and other characters; 'don't count my alts' leaves theirs out", function()
  local me = ns.me()
  me.bags = { [2589] = 20 }
  me.bank = { [2589] = 5 }
  EverlookCraftDB.chars["Player-1-Alt"] = { name = "Alt", profs = {}, bags = { [2589] = 7 }, bank = {} }
  local h = ns.stock.have(2589)
  eq(h.bags, 20, "bags"); eq(h.bank, 5, "bank"); eq(h.alts, 7, "alts")
  eq(ns.stock.usable(2589), 32, "all counted")
  EverlookCraftDB.settings.noAlts = true
  eq(ns.stock.usable(2589), 25, "alts left out")
  EverlookCraftDB.settings.noAlts = false
end)

step("stock: a character you haven't played for a month still counts in full (its bags don't change offline)", function()
  local me = ns.me()
  me.bags, me.bank = { [2589] = 20 }, { [2589] = 5 }
  EverlookCraftDB.chars["Player-1-Alt"] = nil
  EverlookCraftDB.chars["Player-1-Isa"] = { name = "Isa", profs = {}, bags = { [2589] = 50 }, bank = { [2589] = 4 },
    bagsAt = time() - 30 * 86400, bankAt = time() - 31 * 86400 }
  local h = ns.stock.have(2589)
  eq(h.alts, 54, "counted"); eq(h.byChar[1].name, "Isa", "and one to mail from")
  eq(ns.stock.owned()[2589], 79, "the planner's stock")
  EverlookCraftDB.chars["Player-1-Isa"] = nil
end)

step("stock: characters on another realm don't count (mail can't cross realms); connected realms do", function()
  local me = ns.me()
  me.bags = { [2589] = 20 }
  me.bank = { [2589] = 5 }
  EverlookCraftDB.chars["Player-1-Alt"] = { name = "Alt", realm = "Mock Realm", profs = {}, bags = { [2589] = 7 }, bank = {} }
  EverlookCraftDB.chars["Player-2-Far"] = { name = "Faraway", realm = "Other Realm", profs = {}, bags = { [2589] = 100 },
    bank = { [2589] = 50 } }
  local h = ns.stock.have(2589)
  eq(h.alts, 7, "another realm's character counted")
  eq(#h.byChar, 1, "another realm's character listed")
  eq(ns.stock.usable(2589), 32, "usable")
  eq(ns.stock.owned()[2589], 32, "the planner's stock")
  eq(EverlookCraftAPI.stock(2589).alts, 7, "API stock")
  -- connected realms: the game's GetAutoCompleteRealms names the group ("OtherRealm", no spaces)
  local realName, realAuto = GetRealmName, GetAutoCompleteRealms
  GetRealmName = function() return "Mock Realm Two" end
  GetAutoCompleteRealms = function() return { "MockRealmTwo", "OtherRealm" } end
  me.realm = "Mock Realm Two"
  eq(ns.stock.have(2589).alts, 150, "a connected realm's character left out")
  eq(ns.stock.usable(2589), 175, "connected realm usable")
  -- a game without the function (or one that errors): your own realm only
  GetRealmName = function() return "Third Realm" end
  GetAutoCompleteRealms = function() error("no") end
  me.realm = "Third Realm"
  eq(ns.stock.have(2589).alts, 0, "other realms counted without the connected list")
  GetRealmName, GetAutoCompleteRealms = realName, realAuto
  me.realm = "Mock Realm"
  -- a character saved before realms were (no realm) still counts
  EverlookCraftDB.chars["Player-2-Far"].realm = nil
  eq(ns.stock.have(2589).alts, 157, "a character without a realm")
  EverlookCraftDB.chars["Player-2-Far"] = nil
end)

step("stock: your characters on the other faction don't count (mail can't cross factions)", function()
  local me = ns.me()
  eq(me.side, "a", "your faction saved")
  me.bags, me.bank = { [2589] = 20 }, { [2589] = 5 }
  EverlookCraftDB.chars["Player-1-Alt"] = { name = "Alt", realm = "Mock Realm", side = "a", profs = {},
    bags = { [2589] = 7 }, bank = {} }
  EverlookCraftDB.chars["Player-1-Horde"] = { name = "Hordie", realm = "Mock Realm", side = "h", profs = {},
    bags = { [2589] = 40 }, bank = {} }
  local h = ns.stock.have(2589)
  eq(h.alts, 7, "the other faction's character counted")
  eq(#h.byChar, 1, "the other faction's character listed")
  eq(ns.stock.owned()[2589], 32, "the planner's stock")
  -- a character saved before factions were (no side) still counts
  EverlookCraftDB.chars["Player-1-Horde"].side = nil
  eq(ns.stock.have(2589).alts, 47, "a character without a faction")
  EverlookCraftDB.chars["Player-1-Horde"].side = "h"
  -- the game doesn't know your faction yet (early in loading): nobody is left out, and your saved side isn't guessed
  local real = UnitFactionGroup
  UnitFactionGroup = function() return nil end
  eq(ns.stock.have(2589).alts, 47, "left out while your faction is unknown")
  eq(ns.me().side, "a", "your saved faction overwritten by a guess")
  UnitFactionGroup = real
  EverlookCraftDB.chars["Player-1-Horde"] = nil
end)

step("realm on client build 71037: GetRealmName \"\" and GetRealmID 0, the realm ID from the GUID", function()
  local realName, realID = GetRealmName, GetRealmID
  GetRealmName = function() return "" end
  GetRealmID = function() return 0 end
  local db = EverlookCraftDB
  local savedChars, savedRealms, savedNames = db.chars, db.realms, db.realmNames
  db.chars, db.realms, db.realmNames = {}, {}, {}
  -- nothing saved names realm 1: the ID-only key, and no name is guessed
  local key, name, id = ns.realm()
  eq(key, "realm:1", "ID-only key"); eq(name, nil, "no name"); eq(id, 1, "ID from the GUID")
  local me = ns.me()
  eq(me.realm, nil, "no empty realm saved"); eq(me.realmID, 1, "realm ID saved")
  -- same realm by ID: an alt on realm 1 counts, one on realm 2 doesn't
  me.bags, me.bank = { [2589] = 20 }, {}
  db.chars["Player-1-Alt"] = { name = "Alt", realm = "Mock Realm", realmID = 1, side = "a", profs = {}, bags = { [2589] = 7 }, bank = {} }
  db.chars["Player-2-Far"] = { name = "Far", realmID = 2, side = "a", profs = {}, bags = { [2589] = 100 }, bank = {} }
  eq(ns.stock.have(2589).alts, 7, "other realm ID left out, same ID counted")
  -- the name saved for this ID is used, and a trainer price is saved under it
  db.realmNames[1] = "Mock Realm"
  eq((ns.realm()), "Mock Realm", "saved name for the ID")
  eq(ns.realmName(), "Mock Realm", "realmName")
  GetRealmName, GetRealmID = realName, realID
  db.chars, db.realms, db.realmNames = savedChars, savedRealms, savedNames
end)

step("realm repair: characters and prices saved with realm \"\" get this realm when certain, never another's", function()
  local realName, realID = GetRealmName, GetRealmID
  GetRealmName = function() return "" end
  GetRealmID = function() return 0 end
  local db = EverlookCraftDB
  local savedChars, savedRealms, savedNames = db.chars, db.realms, db.realmNames
  -- the user's own file after build 71037: every character realm "", prices under "" and under the old name
  db.chars = {
    ["Player-1-Tester"] = { name = "Tester", realm = "", side = "a", profs = {}, bags = {}, bank = {} },
    ["Player-1-Miy"] = { name = "Miy", realm = "", side = "a", profs = {}, bags = { [2589] = 4 }, bank = {} },
  }
  db.realms = {
    [""] = { fees = { [2665] = { 100, 40, "a", 200 }, [3319] = { 50, 20, "a", 200 } }, ranks = { [185] = { [3] = { 4500, 125, 20, 200 } } }, prices = { [2678] = { 4, 200 } } },
    ["Mock Realm"] = { fees = { [13485] = { 1500, 130, "a", 100 }, [2665] = { 90, 35, "a", 100 } }, ranks = {}, prices = {} },
  }
  db.realmNames = nil
  ns.repairRealms()
  eq(db.chars["Player-1-Miy"].realmID, 1, "realm ID from the GUID key")
  eq(db.chars["Player-1-Miy"].realm, "Mock Realm", "the one realm this account knows")
  eq(db.realmNames[1], "Mock Realm", "name remembered for the ID")
  check(db.realms[""] == nil, "the nameless prices left behind")
  local r = db.realms["Mock Realm"]
  eq(r.fees[2665][1], 100, "the newer fee kept"); eq(r.fees[13485][1], 1500, "the older realm's own fee kept")
  eq(r.ranks[185][3][1], 4500, "rank fee moved"); eq(r.prices[2678][1], 4, "price moved")
  eq(ns.realmUnfixed, 0, "nothing left unplaced")
  eq((ns.realm()), "Mock Realm", "this realm named again")
  eq(ns.capture.price(2678), 4, "the moved price is used")
  -- two realm IDs on the account: nothing is moved or named, and it is counted for the settings page
  db.chars = {
    ["Player-1-Tester"] = { name = "Tester", realm = "", side = "a", profs = {}, bags = {}, bank = {} },
    ["Player-2-Far"] = { name = "Far", realm = "", side = "a", profs = {}, bags = {}, bank = {} },
  }
  db.realms = { [""] = { fees = { [2665] = { 100, 40, "a", 200 } }, ranks = {}, prices = {} }, ["Mock Realm"] = { fees = {}, ranks = {}, prices = {} } }
  db.realmNames = {}
  ns.repairRealms()
  eq(db.chars["Player-1-Tester"].realm, nil, "no name guessed with two realms")
  eq(db.chars["Player-2-Far"].realmID, 2, "the other character's own realm ID")
  check(db.realms[""] ~= nil, "prices of an unknown realm left as they are")
  eq(ns.realmUnfixed, 1, "counted as unplaced")
  eq(db.realmNames[1], nil, "no name for realm 1")
  -- an ID-only key goes to the name once the game says it again; a character that saved both teaches the name
  db.chars = { ["Player-1-Tester"] = { name = "Tester", realm = "Mock Realm", realmID = 1, side = "a", profs = {}, bags = {}, bank = {} },
    ["Player-2-Far"] = { name = "Far", side = "a", profs = {}, bags = {}, bank = {} } }
  db.realms = { ["realm:1"] = { fees = { [2665] = { 100, 40, "a", 200 } }, ranks = {}, prices = {} } }
  db.realmNames = {}
  ns.repairRealms()
  eq(db.realmNames[1], "Mock Realm", "name from a character that saved both")
  check(db.realms["realm:1"] == nil and db.realms["Mock Realm"].fees[2665], "ID-only prices moved to the name")
  eq(db.chars["Player-2-Far"].realm, nil, "the other realm's character not named")
  GetRealmName, GetRealmID = realName, realID
  db.chars, db.realms, db.realmNames = savedChars, savedRealms, savedNames
  ns.repairRealms()
end)

step("a kept route: reused until the target or a switch changes", function()
  local route = ns.plans.calculate(197, 200)
  check(route and #route.steps > 0, "no route")
  eq(route.from, 120, "starts at your skill")
  check(ns.plans.current(197, 200) == route, "not kept")
  eq(ns.plans.current(197, 225), nil, "another target reuses the route")
  EverlookCraftDB.settings.buffer = false
  eq(ns.plans.current(197, 200), nil, "a switch change reuses the route")
  EverlookCraftDB.settings.buffer = true
  check(ns.plans.current(197, 200) == route, "back to the same switches")
  for _, st in ipairs(route.steps) do
    local r = ns.plans.recipe(197, st.spell)
    check(st.known or (r.tier.a or 9) <= 2, r.name .. " routed but not learnable")
  end
end)

step("API: recipe, chance, stock, knownBy; read-only", function()
  local r = EverlookCraftAPI.recipe(2963)
  check(r and r.yellow == 25 and r.gray == 50, "recipe")
  eq(EverlookCraftAPI.chance(2963, 10), 1, "orange")
  eq(EverlookCraftAPI.stock(2589).alts, 7, "stock")
  eq(EverlookCraftAPI.knownBy(2963), 1, "known by one character")
  check(not pcall(function() EverlookCraftAPI.x = 1 end), "writable")
end)

step("API v9: professions to plan, yours first; openPlanner opens the planner on one", function()
  local list = EverlookCraftAPI.professions()
  check(#list >= 5, "professions listed: " .. #list)
  local lw
  for _, p in ipairs(list) do if p.name == "Leatherworking" then lw = p end end
  check(lw ~= nil and lw.id == 165, "Leatherworking is there, mine or not")
  EverlookCraftAPI.openPlanner(165)
  check(ns.app and ns.app:IsShown() and ns.app.current == "planner", "the window shows the planner")
  ns.app:Close()
end)

step("API v6: characters, recipesOf, bagsOf (this realm and faction only, copies)", function()
  local api = EverlookCraftAPI
  eq(api.version, 10, "version")
  local db = EverlookCraftDB
  local saved = db.chars
  local me = ns.guid()
  db.chars = {
    [me] = saved[me],
    ["Player-1-Alt"] = { name = "Alt", realm = "Mock Realm", realmID = 1, side = "a", class = "MAGE", level = 40,
      profs = { [197] = { rank = 210, max = 225, known = { [2963] = true } }, [333] = { rank = 150, max = 225, known = {} } },
      bags = { [2589] = 9 }, bank = {} },
    ["Player-1-Hordie"] = { name = "Hordie", realm = "Mock Realm", realmID = 1, side = "h", profs = { [197] = { rank = 5, known = { [2963] = true } } },
      bags = {}, bank = {} },
    ["Player-2-Far"] = { name = "Far", realm = "Other Realm", realmID = 2, side = "a", profs = { [197] = { rank = 5, known = { [2963] = true } } },
      bags = {}, bank = {} },
    ["Player-1-NoProf"] = { name = "Nobody", realm = "Mock Realm", side = "a", profs = {}, bags = {}, bank = {} },
  }
  local ok, err = pcall(function()
    local list = api.characters()
    eq(#list, 2, "you and Alt (not the other faction, another realm or no recipes)")
    check(list[1].me and list[1].key == me, "you first")
    eq(list[2].name, "Alt", "alt")
    eq(list[2].class, "MAGE", "class")
    eq(#list[2].profs, 1, "a profession without known recipes is left out")
    eq(list[2].profs[1].name, "Tailoring", "profession name")
    eq(list[2].profs[1].rank, 210, "rank")
    eq(list[2].profs[1].known, 1, "known count")
    local rs = api.recipesOf("Player-1-Alt")
    eq(#rs, 1, "one recipe")
    eq(rs[1].spell, 2963, "spell")
    check(rs[1].creates and rs[1].skill == 197 and #rs[1].mats > 0, "creates, skill, mats")
    rs[1].mats[1][2] = 999
    check(api.recipesOf("Player-1-Alt")[1].mats[1][2] ~= 999, "a copy")
    eq(api.recipesOf("Player-1-Hordie"), nil, "other faction refused")
    eq(api.recipesOf("Player-2-Far"), nil, "another realm refused")
    eq(api.recipesOf("nobody"), nil, "unknown key")
    eq(api.bagsOf("Player-1-Alt")[2589], 9, "bags")
    api.bagsOf("Player-1-Alt")[2589] = 1
    eq(db.chars["Player-1-Alt"].bags[2589], 9, "bags are a copy")
    eq(api.bagsOf("Player-2-Far"), nil, "bags of another realm refused")
  end)
  db.chars = saved
  if not ok then error(err, 0) end
end)

step("slash: bare opens the guide (the planner without a route), help lists plan and guide, status, a typo suggests", function()
  local function guideShown() return EverlookCraftGuide and EverlookCraftGuide:IsShown() end
  local skill = ns.guide.skill or EverlookCraftChar.lastSkill
  local routes, saved = EverlookCraftChar.routes, skill and EverlookCraftChar.routes[skill]
  -- no route: the planner
  EverlookCraftChar.routes = {}
  SlashCmdList.EVERLOOKCRAFT("")
  check(ns.app:IsShown() and ns.app.current == "planner", "planner not open")
  check(not guideShown(), "guide opened without a route")
  SlashCmdList.EVERLOOKCRAFT("")
  check(not ns.app:IsShown(), "window not closed")
  EverlookCraftChar.routes = routes
  -- a saved route: the guide
  if saved then
    SlashCmdList.EVERLOOKCRAFT("")
    check(guideShown() and not ns.app:IsShown(), "guide not open")
    SlashCmdList.EVERLOOKCRAFT("")
    check(not guideShown(), "guide not closed")
  end
  SlashCmdList.EVERLOOKCRAFT("options")
  check(ns.app:IsShown(), "options: the settings window")
  ns.app:Close()
  MOCK.log = {}
  SlashCmdList.EVERLOOKCRAFT("help")
  local all = table.concat(MOCK.log, "\n")
  check(all:find("/ecraft plan", 1, true) and all:find("/ecraft guide", 1, true), "help: " .. all)
  MOCK.log = {}
  SlashCmdList.EVERLOOKCRAFT("status")
  check(table.concat(MOCK.log, "\n"):find("Route: Tailoring", 1, true), "status")
  MOCK.log = {}
  SlashCmdList.EVERLOOKCRAFT("gide")
  check(table.concat(MOCK.log, "\n"):find("guide", 1, true), "no suggestion")
  SlashCmdList.EVERLOOKCRAFT("buffer off")
  eq(EverlookCraftDB.settings.buffer, false, "setting from chat")
  SlashCmdList.EVERLOOKCRAFT("buffer on")
end)

step("the planner page and the guide window build and show a route", function()
  SlashCmdList.EVERLOOKCRAFT("plan tail")
  check(ns.app:IsShown(), "planner not open")
  eq(ns.options.selected(), 197, "profession from the command")
  ns.guide.open(197)
  check(EverlookCraftGuide and EverlookCraftGuide:IsShown(), "guide not shown")
  ns.guide.tripsOpen = true -- the first trip in full, though the prep isn't done
  local rows = ns.guide.rows(ns.plans.saved(197), 120)
  local heads = {}
  for _, r in ipairs(rows) do if r.kind == "head" and not r.choiceHead then heads[#heads + 1] = r.text end end
  local joined = table.concat(heads, "|"):gsub("|%+ Prep for later trips", "")
  check(joined:find("^Prep for trip 1 %(now%) on [^|]+|Trip 1 of %d+, %d+%-%d+  ~%d+ [a-z]+|Bring|") and joined:find("|Craft|Then|", 1, true)
    and joined:find("|%+ Shopping list, whole route$"), "sections: " .. joined)
  -- right-click marks the first step done
  EverlookCraftChar.done[197] = { [1] = true }
  local i = ns.plans.currentStep(ns.plans.saved(197), 120)
  eq(i, 2, "the next step is current after marking the first done")
  EverlookCraftChar.done[197] = {}
  -- the made counter: casting the current step's recipe counts on that step, other spells don't
  local rt = ns.plans.saved(197)
  local _, cur = ns.plans.currentStep(rt, ns.plans.skillNow(197))
  EverlookCraftChar.made = nil
  check(not ns.guide.countCraft(cur.spell + 999999), "another spell isn't counted")
  check(ns.guide.countCraft(cur.spell) and ns.guide.countCraft(cur.spell), "the current step's recipe is counted")
  eq(ns.guide.made(rt, cur), 2, "made 2 on the current step")
  ns.guide.render()
  check(EverlookCraftGuide.card.left:GetText():find("Made 2", 1, true), "the card says so: " .. tostring(EverlookCraftGuide.card.left:GetText()))
  EverlookCraftChar.made = nil
  -- scrolled into a section, its heading stays on top; the scrollbar shows when there is more than fits
  local G = ns.guide
  ns.settings().guideRows = 6
  local all = G.rows(ns.plans.saved(197), ns.plans.skillNow(197))
  local bagsAt
  for j, r in ipairs(all) do if r.text == "Craft" then bagsAt = j end end
  G.offset = bagsAt -- the row after the heading is the first one scrolled to
  G.render()
  if #all > 6 then
    eq(G.view[1].kind, "head", "the section heading stays on top when scrolled")
    check(EverlookCraftGuide.track:IsShown() and EverlookCraftGuide.track.thumb, "no scrollbar with more rows than fit")
  end
  G.offset = 9999; G.render()
  local function key(r) return r.kind .. ":" .. tostring(r.i or r.id or r.text or r.skipped) end
  eq(key(G.view[#G.view]), key(all[#all]), "scrolled to the end, the last row shows")
  G.offset = 0; ns.settings().guideRows = nil; G.render()
  -- a step says the skill it takes you from and to, and how many to craft
  for i, row in ipairs(G.view) do
    if row.kind == "step" and not row.done then
      local r = EverlookCraftGuide.rows[i]
      check(r.name:GetText():find(row.st.from .. "\226\128\147" .. row.st.to, 1, true), "step range: " .. tostring(r.name:GetText()))
      check(r.right:GetText():find("^craft ~%d+x"), "crafts: " .. tostring(r.right:GetText()))
      break
    end
  end
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("the guide: what the rest costs at today's prices, and Recalculate plans again with them and says what it saves", function()
  local G, Pl = ns.guide, ns.plans
  ns.guide.open(197); G.render()
  local f = EverlookCraftGuide
  local rt = Pl.saved(197)
  local left = Pl.shopping(rt, Pl.skillNow(197)).total
  check(f.recalc:IsShown(), "Recalculate shown")
  check(f.cost:GetText():find(G.leftMoney(left), 1, true) and f.cost:GetText():find(" left$"), "the cost beside Recalculate: " .. tostring(f.cost:GetText()))
  check(not f.cost:GetText():find("%", 1, true), "no price move yet: " .. f.cost:GetText())
  -- prices went up by half since the route was planned: the line says so
  local keepUnit = ns.prices.unit
  ns.prices.unit = function(id) local p, w = keepUnit(id); if p then return p * 1.5, w end end
  G.render()
  check(f.cost:GetText():find("%(%+%d+%%%)"), "price move: " .. f.cost:GetText())
  -- Recalculate: a new route at these prices, and one line comparing the two
  local card
  local keepCheer, keepReady = ns.cheer, ns.prices.readiness
  ns.cheer = function(c) card = c end
  ns.prices.readiness = function() return { ok = true } end
  local said
  local keepPrint = ns.print
  ns.print = function(m) said = m end
  G.recalculate(f.recalc)
  ns.print = keepPrint
  check(Pl.busy(), "working it out: " .. tostring(said))
  eq(f.recalc.label:GetText(), "Working...", "the button while it works")
  local new = Pl.wait()
  check(new and new ~= rt, "a new route")
  check(card and card.title:find("left", 1, true) and card.done == "Recalculated", "the result line: " .. tostring(card and card.title))
  G.render()
  eq(f.recalc.label:GetText(), "Recalculate", "the button after")
  check(not f.cost:GetText():find("%", 1, true), "planned at these prices: " .. f.cost:GetText())
  ns.cheer, ns.prices.unit, ns.prices.readiness = keepCheer, keepUnit, keepReady
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("the shopping list: have / need, cost of what is short, where; ticks off as it lands; patterns and fees", function()
  local rt = ns.plans.calculate(197, 200, 120)
  check(rt, "no route")
  local shop = ns.plans.shopping(rt, 120)
  check(#shop.items > 0, "no items")
  local sum = 0
  for _, e in ipairs(shop.items) do
    check(e.need > 0 and e.have <= e.need and e.short == e.need - e.have, "have / need / short of " .. e.id)
    if e.make then check(e.price == nil, "a made item priced as bought")
    elseif e.cost then eq(e.cost, e.price * e.short, "cost of the short part"); sum = sum + e.cost end
  end
  for _, l in ipairs(shop.learn) do sum = sum + (l.price or 0) end
  for _, t in ipairs(shop.train) do sum = sum + (t.fee or 0) end
  eq(shop.total, sum, "the total is the items, patterns and fees")
  -- buy what is short of the first bought item: it ticks off
  local e
  for _, x in ipairs(shop.items) do if not x.make and x.short > 0 then e = x break end end
  check(e, "nothing short")
  local me = ns.me()
  me.bags[e.id] = (me.bags[e.id] or 0) + e.short
  local after
  for _, x in ipairs(ns.plans.shopping(rt, 120).items) do if x.id == e.id then after = x end end
  eq(after.short, 0, "still short after buying")
  me.bags[e.id] = me.bags[e.id] - e.short
  -- vendor goods stay off the auction house list
  for _, it in ipairs(ns.plans.auctionItems(shop)) do
    check(ns.prices.where(it[1]) ~= "vendor", "a vendor good on the auction house list")
  end
  -- crafts left from mid-step: the buffer share shrinks, never below the expected crafts
  for _, st in ipairs(rt.steps) do
    if st.to - st.from > 3 then
      local n, n90 = ns.plans.craftsLeft(rt, st, st.from + 1)
      check(n90 >= n and n90 <= st.n90, "mid-step buffer")
      break
    end
  end
end)

step("buy everything for the route: nothing owned is planned in, only bags count as bought", function()
  local me = ns.me()
  me.bags[2589] = 500
  EverlookCraftDB.settings.noOwn = true
  check(next(ns.stock.owned()) == nil, "owned with the switch on")
  me.bank[2589] = 40
  eq(ns.stock.forRoute(2589), 500, "bags only")
  EverlookCraftDB.settings.noOwn = false
  check(ns.stock.forRoute(2589) >= 540, "bags and bank")
  me.bank[2589] = nil
  me.bags[2589] = 20
end)

step("not this one: a skipped recipe leaves the route, another takes its place, and it can come back", function()
  local rt = ns.plans.calculate(197, 200, 120)
  check(rt and #rt.steps > 0, "no route")
  local spell = rt.steps[1].spell
  check(ns.plans.skip(197, spell, true), "not started")
  local again = ns.plans.wait()
  check(again, "no route after skipping")
  for _, st in ipairs(again.steps) do check(st.spell ~= spell, "the skipped recipe is still a step") end
  check(#again.steps > 0, "nothing took its place")
  eq(ns.plans.skippedList(197)[1], spell, "listed as left out")
  check(ns.plans.skip(197, spell, false), "not started")
  local back = ns.plans.wait()
  eq(#ns.plans.skippedList(197), 0, "still listed after bringing it back")
  check(back, "no route after bringing it back")
end)

step("camp features: a step crafted next to a Fermenter gets a row before it and the Fermenter on the shopping list", function()
  local tool = ns.DATA.tools[-279970]
  check(tool and tool[1] == "Fermenter" and tool[3] == 1, "the Fermenter is a camp tool in the data")
  local dye = ns.plans.recipe(171, 1249632)
  check(dye and dye.tools and dye.tools[1] == -279970, "Viridian Dye needs the Fermenter")
  -- a route saved before the data had camp features: no camp tool in it
  local rt = { skill = 171, from = 200, to = 230, steps = { { spell = 1249632, from = 215, to = 230, n = 12, n90 = 14 } }, trainings = {}, tools = {} }
  ns.guide.tripsOpen = true
  local rows = ns.guide.rows(rt, 215)
  local camp, at, stepAt
  for j, r in ipairs(rows) do
    if r.kind == "tool" and r.tl.camp then camp, at = r, j end
    if r.kind == "step" and not stepAt then stepAt = j end
  end
  check(camp and camp.tl.item == 279970, "no Fermenter row")
  check(at and stepAt and at < stepAt, "the Fermenter row comes before the step")
  local title = ns.options.rowTitle(camp, 171)
  check(title:find("Fermenter", 1, true) and title:find("campfire", 1, true), "title: " .. title)
  check(ns.options.rowDetail(camp, 171):find("one camp item an hour", 1, true), "detail says one an hour")
  check((ns.plans.remaining(rt, 215)[279970] or 0) == 1, "one Fermenter on the shopping list")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("buy or craft in the guide: a click switches an intermediate, the list follows", function()
  local keep = ns.planner.BULK_MARGIN
  ns.planner.BULK_MARGIN = 1  -- bolts made whenever cheaper, so there's an intermediate to switch
  local rt = ns.plans.calculate(197, 200, 120)
  ns.planner.BULK_MARGIN = keep
  local made
  for _, e in ipairs(ns.plans.shopping(rt, 120).items) do if e.make then made = e break end end
  check(made, "the route makes nothing first (bolts)")
  ns.guide.toggleMake(made)
  eq(EverlookCraftDB.craftBuy[made.id], "buy", "the pick")
  local now
  for _, e in ipairs(ns.plans.shopping(rt, 120).items) do if e.id == made.id then now = e end end
  check(now and not now.make and now.buying, "still made after picking buy")
  ns.craftList.setMode(made.id, nil)
end)

step("the guide says where the rest is: bank, mail, alts by name (+N more), in the order to fetch", function()
  local G = ns.guide
  local h = { bags = 12, bank = 18, mail = 3, alts = 21, byChar = { { name = "Isa", n = 10 }, { name = "Bob", n = 5 },
    { name = "Cid", n = 4 }, { name = "Dee", n = 2 } } }
  eq(G.whereText(G.fetchFrom(h, 50 - 12)), "18 in bank, 3 in the mail, 10 on Isa, 5 on Bob +1 more", "all places")
  eq(G.whereText(G.fetchFrom(h, 10)), "10 in bank", "the bank covers it: only the bank")
  eq(G.whereText(G.fetchFrom(h, 25)), "18 in bank, 3 in the mail, 4 on Isa", "only what is needed from each")
  eq(G.whereText(G.fetchFrom(h, 500)), "18 in bank, 3 in the mail, 10 on Isa, 5 on Bob +2 more", "short everywhere: no buy text")
  eq(G.whereText(G.fetchFrom(h, 0)), nil, "bags cover it")
  eq(G.whereText(G.fetchFrom(h, 50), 1), "18 in bank, 3 in the mail, 10 on Isa +3 more", "fewer names to fit")
  eq(G.whereText(G.fetchFrom({ bags = 0, bank = 0, mail = 0, byChar = h.byChar }, 9), 0), "on 1 other character", "no names left")
  EverlookCraftDB.settings.noAlts = true
  eq(G.whereText(G.fetchFrom(h, 50)), "18 in bank, 3 in the mail", "'don't count my alts': no alts")
  EverlookCraftDB.settings.noAlts = false
  EverlookCraftDB.settings.noOwn = true
  eq(G.whereText(G.fetchFrom(h, 50)), nil, "'buy everything': only bags count")
  EverlookCraftDB.settings.noOwn = false
  -- the errands: the bank, then the characters with the most to mail you
  local A, B, C, D = 2589, 2592, 4306, 4338
  local bags = {
    { id = A, fetch = { { where = "bank", n = 4 }, { where = "alt", n = 45, c = { name = "Isa" } } } },
    { id = B, fetch = { { where = "bank", n = 2 }, { where = "alt", n = 10, c = { name = "Isa" } }, { where = "alt", n = 3, c = { name = "Bob" } } } },
    { id = C, fetch = { { where = "bank", n = 1 }, { where = "alt", n = 1, c = { name = "Cid" } }, { where = "alt", n = 1, c = { name = "Dee" } } } },
    { id = D },
  }
  local rows = G.errands(bags)
  local texts = {}
  for _, r in ipairs(rows) do texts[#texts + 1] = (r.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local meName = ns.me().name
  eq(texts[1], "Take from your bank: 3 items", "bank")
  eq(texts[2], ("Log on to Isa and mail to %s: %s 45, %s 10"):format(meName, (ns.itemInfo(A)), (ns.itemInfo(B))), "Isa first")
  eq(texts[3], ("Log on to Bob and mail to %s: %s 3"):format(meName, (ns.itemInfo(B))), "then Bob")
  eq(texts[4], "Also log on to and mail over: Cid, Dee", "the rest in one row")
  eq(#G.errands({ { id = A }, { id = B, fetch = {} } }), 0, "nothing to fetch: no errands")
  -- in the real guide: a material in the bank and on an alt says so on its row and in the errands
  local rt = ns.plans.calculate(197, 200, 120)
  local e
  for _, x in ipairs(G.trips(rt, 120)[1].bring) do if not ns.plans.makerOf(rt, x.id) and x.n >= 6 then e = { id = x.id } break end end
  check(e, "no material to fetch")
  local me = ns.me()
  local keep = { me.bags[e.id], me.bank[e.id] }
  me.bags[e.id], me.bank[e.id] = 1, 2
  EverlookCraftDB.chars["Player-1-Isa"] = { name = "Isa", realm = "Mock Realm", side = "a", profs = {}, bags = { [e.id] = 3 }, bank = {} }
  local row, errands = nil, {}
  G.tripsOpen = true
  for _, r in ipairs(G.rows(rt, 120)) do
    if r.kind == "item" and r.mode == "bring" and r.id == e.id then row = row or r end -- the first trip's
    if r.errand then errands[#errands + 1] = r.text end
  end
  -- the alt's part is mailed over in the prep; the trip loads the bank's
  check(row and row.where and row.where:find("^2 in bank"), "row: " .. tostring(row and row.where))
  local joined = table.concat(errands, "|")
  check(joined:find("Take from your bank", 1, true) and joined:find("Log on to Isa and mail", 1, true), "errands: " .. joined)
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 80; G.render()
  local shown = false
  for i, v in ipairs(G.view) do
    if v == row or (v.kind == "item" and v.mode == "bring" and v.id == e.id) then
      shown = shown or EverlookCraftGuide.rows[i].name:GetText():find("in bank", 1, true) ~= nil
    end
  end
  check(shown, "the row doesn't say where")
  ns.settings().guideRows = nil
  EverlookCraftDB.chars["Player-1-Isa"] = nil
  me.bags[e.id], me.bank[e.id] = keep[1], keep[2]
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("trips written out: a Bring row per item, ticked when in your bags, 1 / 2 when partly; Ready to go; mail grouped per character", function()
  local G, St = ns.guide, ns.stock
  local me = ns.me()
  local keepBags, keepBank, keepFree = me.bags, me.bank, St.freeSlots
  me.bags, me.bank = {}, {}
  St.freeSlots = function() return 40 end
  local rt = ns.plans.calculate(197, 200, 120)
  check(rt, "no route")
  local function tripRows()
    local out, cur = {}, nil
    for _, r in ipairs(G.rows(rt, 120)) do
      if r.kind == "head" and r.tripHead then cur = { head = r, bring = {} }; out[#out + 1] = cur
      elseif cur and r.kind == "item" and r.mode == "bring" then cur.bring[#cur.bring + 1] = r end
    end
    return out
  end
  local function plainText(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local t1 = G.trips(rt, 120)[1]
  check(#t1.bring >= 2, "trip 1 brings two things at least")
  -- nothing in the bags: every row short, the heading counts them
  local trips = tripRows()
  check(#trips >= 1 and trips[1].head.current, "the current trip first")
  -- (vendor goods the gold you carry pays for are bought on the way: not missing)
  local missing = 0
  for _, x in ipairs(t1.bring) do local _, how = ns.prices.unit(x.id); if how ~= "vendor" then missing = missing + 1 end end
  eq(plainText(trips[1].head.right), ("Not packed: %d missing"):format(missing), "nothing in the bags")
  -- one item partly in the bags: "1 / n"
  local b = t1.bring[1]
  -- (not vendor goods: those are bought on the way, counted in gold)
  for _, x in ipairs(t1.bring) do local _, how = ns.prices.unit(x.id); if x.n >= 2 and how ~= "vendor" then b = x break end end
  check(b.n >= 2, "an item brought twice at least")
  me.bags[b.id] = 1
  local partial
  for _, r in ipairs(tripRows()[1].bring) do if r.id == b.id then partial = r end end
  check(partial and partial.have == 1 and partial.need == b.n, "partial: " .. tostring(partial and partial.have))
  -- all of trip 1 in the bags: Ready to go, every row ticked
  -- (the bags fill as you load: fewer free slots, as in the game)
  local used = 0
  for _, x in ipairs(t1.bring) do me.bags[x.id] = x.n; used = used + math.ceil(x.n / St.stackSize(x.id)) end
  St.freeSlots = function() return 40 - used end
  trips = tripRows()
  eq(plainText(trips[1].head.right), "Ready to go", "all in the bags")
  check(trips[1].head.done, "the heading ticks")
  for _, r in ipairs(trips[1].bring) do check(r.have >= r.need, (ns.itemInfo(r.id)) .. " not ticked") end
  -- on screen: "n x Item", the count says in bags
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 200; G.render()
  local said, right
  for i, v in ipairs(G.view) do
    if v.kind == "item" and v.mode == "bring" and v.id == b.id and not said then
      said, right = EverlookCraftGuide.rows[i].name:GetText() or "", EverlookCraftGuide.rows[i].right:GetText() or ""
    end
  end
  check(said and plainText(said):find(("^%d x "):format(b.n)), "bring row: " .. tostring(said))
  eq(plainText(right), ("%d / %d"):format(b.n, b.n), "the count")
  check(plainText(said):find("ready in your bags", 1, true) or plainText(said):find("in bags", 1, true), "the status: " .. plainText(said))
  -- partly in the bags on screen: "1 / n"
  me.bags[b.id] = 1
  G.render()
  for i, v in ipairs(G.view) do
    if v.kind == "item" and v.mode == "bring" and v.id == b.id then right, said = EverlookCraftGuide.rows[i].right:GetText() or "", v.need break end
  end
  eq(plainText(right), ("1 / %d"):format(said), "partly")
  -- mail from an alt: one heading for Isa, a row per item; an item that arrived stays, ticked
  me.bags = {}
  local A, B = t1.bring[1].id, t1.bring[2].id
  EverlookCraftDB.chars["Player-1-Isa"] = { name = "Isa", realm = "Mock Realm", side = "a", profs = {}, bags = { [A] = 500, [B] = 500 }, bank = {} }
  EverlookCraftChar.prepMail = nil
  local function mailRows()
    local heads, items = {}, {}
    for _, r in ipairs(G.rows(rt, 120)) do
      if r.mailHead then heads[#heads + 1] = r end
      if r.kind == "item" and r.mode == "mail" then items[#items + 1] = r end
    end
    return heads, items
  end
  local heads, items = mailRows()
  eq(#heads, 1, "one heading for Isa")
  eq(heads[1].label, ("Log on to Isa and mail these to %s"):format(me.name), "the heading")
  check(#items >= 2, "a row per item: " .. #items)
  local need = 0
  for _, t in ipairs(G.trips(rt, 120)) do for _, x in ipairs(t.bring) do if x.id == A then need = need + x.n end end end
  -- A mailed over: in this character's bank now, gone from Isa
  me.bank[A] = need
  EverlookCraftDB.chars["Player-1-Isa"].bags[A] = nil
  heads, items = mailRows()
  eq(#heads, 1, "still one heading")
  local gotA, gotB
  for _, r in ipairs(items) do
    if r.id == A then gotA = r end
    if r.id == B then gotB = r end
  end
  check(not gotA, "A arrived: its row goes")
  check(gotB, "B still to mail")
  eq(heads[1].right, "1 to mail", "one item left on Isa")
  -- B arrives too: Isa's group goes, one line says so, until Refresh
  local needB = 0
  for _, t in ipairs(G.trips(rt, 120)) do for _, x in ipairs(t.bring) do if x.id == B then needB = needB + x.n end end end
  me.bank[B] = needB
  EverlookCraftDB.chars["Player-1-Isa"].bags[B] = nil
  local function arrivedLine()
    for _, r in ipairs(G.rows(rt, 120)) do if r.arrived then return r.text end end
  end
  heads = mailRows()
  eq(#heads, 0, "Isa's group is gone")
  eq(arrivedLine(), "Everything from Isa has arrived", "the line")
  G.forgetArrived = true
  eq(arrivedLine(), nil, "gone after Refresh")
  -- a character on your other account: said so, no wait promised (the mail comes in minutes)
  local keepHave = St.have
  St.have = function(id)
    local h = keepHave(id)
    if id == B then h.byChar[#h.byChar + 1] = { name = "Dee", n = 500, other = true, account = "B" }; h.alts = h.alts + 500 end
    return h
  end
  me.bank[B] = nil
  local dee
  for _, r in ipairs(G.rows(rt, 120)) do if r.mailHead and r.label:find("Dee", 1, true) then dee = r end end
  St.have = keepHave
  eq(dee and dee.label, ("Log on to Dee and mail these to %s (other account)"):format(me.name), "other account")
  check(dee and not dee.text:find("hour", 1, true), "no hour: " .. tostring(dee and dee.text))
  EverlookCraftDB.chars["Player-1-Isa"] = nil
  EverlookCraftChar.prepMail = nil
  ns.settings().guideRows = nil
  EverlookCraftGuide:Hide()
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("trips: what is made before you go is brought as the product (bolts), not its cloth; the Make row says from what", function()
  local G, St = ns.guide, ns.stock
  local me = ns.me()
  local keepBags, keepBank, keepFree = me.bags, me.bank, St.freeSlots
  me.bags, me.bank = {}, {}
  St.freeSlots = function() return 40 end
  local keepMargin = ns.planner.BULK_MARGIN
  ns.planner.BULK_MARGIN = 1 -- bolts made whenever cheaper
  local rt = ns.plans.calculate(197, 230, 112)
  ns.planner.BULK_MARGIN = keepMargin
  check(rt, "no route")
  local trips = G.trips(rt, 112)
  local k, m
  for j, t in ipairs(trips) do
    for _, x in ipairs(t.make) do k, m = j, x break end
    if m then break end
  end
  check(m, "no trip makes something first")
  local rows = G.rows(rt, 112)
  local n, inTrip, product, raw, make = 0, false, nil, {}, nil
  for _, r in ipairs(rows) do
    if r.tripHead then n = n + 1; inTrip = n == k
    elseif inTrip and r.kind == "item" and r.mode == "bring" then
      if r.id == m.id then product = r end
      raw[r.id] = r.need
    elseif inTrip and r.kind == "item" and r.mode == "make" and r.id == m.id then make = r end
  end
  check(product and product.need >= m.n, ("%s brought: %s"):format((ns.itemInfo(m.id)), tostring(product and product.need)))
  local used = {}
  for _, mm in ipairs(ns.matsOf(m.r)) do used[mm[1]] = m.crafts * mm[2] end
  for _, b in ipairs(trips[k].bring) do
    if used[b.id] then
      local left = b.n - used[b.id]
      eq(raw[b.id], left > 0 and left or nil, (ns.itemInfo(b.id)) .. ": only what the steps use themselves")
    end
  end
  check(make and make.from and make.from[1] and used[make.from[1].id], "the Make row: from what")
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("fetch from alts only when it's worth it: the big items, what rides along, cheap vendor goods bought, unpriced fetched", function()
  local G, St = ns.guide, ns.stock
  local me = ns.me()
  local keepBags, keepBank, keepFree = me.bags, me.bank, St.freeSlots
  me.bags, me.bank = {}, {}
  St.freeSlots = function() return 40 end
  local keepApi, keepUse = EverlookDBAuctionsAPI, ns.settings().useAuctions
  EverlookDBAuctionsAPI = { version = 1, price = function() return 100, 600, 100 end } -- every item 1s at the AH
  ns.settings().useAuctions = true
  local rt = ns.plans.calculate(197, 200, 120)
  check(rt, "no route")
  local t1 = G.trips(rt, 120)[1]
  local A, B, C
  for _, b in ipairs(t1.bring) do
    if b.n >= 2 then if not A then A = b elseif not B then B = b elseif not C then C = b end end
  end
  check(A and B and C, "three items")
  -- A: a cheap vendor good (5c each); B: dear on the AH (10g each); C: cheap on the AH (1s each)
  local keepUnit = ns.prices.unit
  ns.prices.unit = function(id)
    if id == A.id then return 5, "vendor" elseif id == B.id then return 100000, "ah" elseif id == C.id then return 100, "ah" end
    return keepUnit(id)
  end
  EverlookCraftDB.chars["Player-1-Isa"] = { name = "Isa", realm = "Mock Realm", side = "a", profs = {}, bags = { [A.id] = A.n }, bank = {} }
  -- Bob holds all the B the route needs (most of its materials' cost)
  local allB = 0
  for _, t in ipairs(G.trips(rt, 120)) do for _, b in ipairs(t.bring) do if b.id == B.id then allB = allB + b.n end end end
  EverlookCraftDB.chars["Player-1-Bob"] = { name = "Bob", realm = "Mock Realm", side = "a", profs = {}, bags = { [A.id] = 1, [B.id] = allB, [C.id] = C.n }, bank = {} }
  EverlookCraftDB.chars["Player-1-Cid"] = { name = "Cid", realm = "Mock Realm", side = "a", profs = {}, bags = { [C.id] = 1 }, bank = {} }
  local S = EverlookCraftDB.settings
  S.cheapFetch, S.fetchGold, S.fetchShare, S.fetchCheap = true, 2, 10, false
  local function from()
    local out = {}
    for _, t in ipairs(G.trips(rt, 120)) do for _, b in ipairs(t.bring) do for _, a in ipairs(b.alts) do
      out[a.c.name] = out[a.c.name] or {}
      out[a.c.name][b.id] = (out[a.c.name][b.id] or 0) + a.n
    end end end
    return out
  end
  local got = from()
  eq(got.Isa, nil, "Isa only has cheap vendor goods: bought")
  eq(got.Cid, nil, "Cid's 1s isn't worth logging on for")
  check(got.Bob and (got.Bob[B.id] or 0) > 0, "Bob's 10g items are fetched")
  check((got.Bob[C.id] or 0) > 0, "Bob's cheap AH item rides along")
  eq(got.Bob[A.id], nil, "Bob's cheap vendor good is still bought")
  -- one source of truth: the planner's AH list counts exactly what Prep buys (Cid's 1 C isn't worth fetching: it is
  -- bought, so the list doesn't take it off), even when the guide hasn't been drawn since (St.skip cleared)
  -- one action puts everything still to buy on the AH list (never a button per item)
  local adds = {}
  for _, r in ipairs(G.rows(rt, 120)) do if r.addList then adds[#adds + 1] = r end end
  eq(#adds, 1, "one Add all action")
  check(adds[1].addList:find("^Add all %d+ to the AH list$"), adds[1].addList)
  local prepC = 0
  for _, x in ipairs(G.prep.buy) do if x.id == C.id then prepC = x.n end end
  St.skip = nil
  local listC = 0
  for _, e in ipairs(ns.plans.needs(rt, 120).ah.items) do if e.id == C.id then listC = e.short end end
  check(prepC > 0, "Prep buys some C")
  eq(listC, prepC, "the AH list buys what Prep buys")
  local sent
  local keepSend = ns.craftList.sendList
  ns.craftList.sendList = function(_, items) sent = items return true, "ok", "x" end
  ns.plans.sendNeeds(rt)
  ns.craftList.sendList = keepSend
  local sentC = 0
  for _, it in ipairs(sent or {}) do if it[1] == C.id then sentC = it[2] end end
  eq(sentC, prepC, "and so does what is sent")
  local trips = G.trips(rt, 120)
  local bob
  for _, x in ipairs(trips.fetchPlan) do if x.c.name == "Bob" then bob = x end end
  check(bob.worth and bob.fetch[1].id == B.id, "Bob: worth it, B first")
  eq(bob.detour, 30 + 3000, "a mail's postage and 3 min at 1g per 10 min")
  eq(St.have(A.id).alts, 0, "have / need: the vendor goods on alts don't count")
  -- the guide: the From line says what it saves; one folded Not worth fetching line
  local fromLine, nw, cidMail
  for _, r in ipairs(G.rows(rt, 120)) do
    if r.fetchWhy then fromLine = r.text end
    if r.notWorth then nw = r end
    if r.mailHead and r.label:find("Cid", 1, true) then cidMail = true end
  end
  check(fromLine and fromLine:find("^From Bob: %d+ ") and fromLine:find("of the route's materials", 1, true) and fromLine:find("along with it", 1, true), tostring(fromLine))
  check(nw and nw.text:find("Not worth fetching:", 1, true) and nw.text:find("vendor, ", 1, true) and nw.text:find("bought instead", 1, true), nw and nw.text or "no line")
  check(not cidMail, "no mail group for Cid")
  -- also take cheap vendor goods: Bob's come along (he's logged on anyway)
  S.fetchCheap = true
  got = from()
  eq(got.Bob[A.id], 1, "Bob's vendor good rides along")
  -- the player's Alchemy guide: 4 Empty Vial on Bulbasaur, 1 on Pizza (other account): a cheap vendor item, bought
  local VIAL = 3371
  local vp, vhow = keepUnit(VIAL)
  check(vp and vhow == "vendor", "Empty Vial is sold by vendors: " .. tostring(vhow))
  local vials = ns.trips.fetchPlan({ { bring = { { id = VIAL, n = 5, alts = { { c = { name = "Bulbasaur" }, n = 4 }, { c = { name = "Pizza", other = true, account = "B" }, n = 1 } } } } } }, {
    price = keepUnit, how = function(id) local _, h = keepUnit(id) return h end, keyOf = St.charKey, gold = 20000, share = 0.1, postage = 30, logonMin = 3, per10 = 10000 })
  for _, x in ipairs(vials) do
    check(not x.worth and #x.fetch == 0 and x.skip[1].id == VIAL and x.skip[1].why == "vendor", x.c.name .. ": Empty Vial bought, not fetched")
  end
  eq(#vials, 2, "both listed as not worth fetching")
  S.fetchCheap = false
  -- an item nobody sells is fetched from Cid all the same
  ns.prices.unit = function(id) if id == C.id then return nil end if id == A.id then return 5, "vendor" elseif id == B.id then return 100000, "ah" end return keepUnit(id) end
  got = from()
  eq(got.Cid and got.Cid[C.id], 1, "an unpriced item is fetched")
  -- off: everyone is fetched from
  S.cheapFetch = false
  got = from()
  eq(got.Isa and got.Isa[A.id], A.n, "off: Isa's too")
  eq(#G.trips(rt, 120).skipped, 0, "off: nobody left out")
  check(St.skip == nil, "off: no skip")
  ns.prices.unit = keepUnit
  EverlookCraftDB.chars["Player-1-Isa"], EverlookCraftDB.chars["Player-1-Bob"], EverlookCraftDB.chars["Player-1-Cid"] = nil, nil, nil
  EverlookDBAuctionsAPI, ns.settings().useAuctions = keepApi, keepUse
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftChar.routes[197] = nil
end)

step("shift+click an item in the guide: searched at the open auction house, else linked in chat", function()
  local G = ns.guide
  local id = 4306
  local name = ns.itemInfo(id)
  -- EverlookDB Auctions' search, when it offers one
  local asked
  EverlookDBAuctionsAPI = { version = 1, search = function(q, exact) asked = { q, exact } return true end }
  eq(G.shiftItem(id), "eah", "EverlookDB Auctions")
  eq(asked and asked[1], name, "its search gets the name"); eq(asked and asked[2], true, "exact")
  EverlookDBAuctionsAPI = nil
  -- the game's auction house
  local text, searched
  AuctionHouseFrame = { IsShown = function() return true end,
    SearchBar = { SetSearchText = function(_, t) text = t end, StartSearch = function() searched = true end } }
  eq(G.shiftItem(id), "ah", "the auction house")
  eq(text, name, "the search text"); check(searched, "searched")
  AuctionHouseFrame = nil
  -- typing in chat: the link goes in; not typing: chat opens with it
  local inserted, opened
  local keep = { ChatEdit_GetActiveWindow, ChatEdit_InsertLink, ChatFrame_OpenChat }
  ChatEdit_GetActiveWindow = function() return {} end
  ChatEdit_InsertLink = function(l) inserted = l return true end
  ChatFrame_OpenChat = function(l) opened = l end
  eq(G.shiftItem(id), "chat", "in chat")
  check(inserted and inserted:find("item:" .. id, 1, true), "the link: " .. tostring(inserted))
  ChatEdit_GetActiveWindow = function() return nil end
  eq(G.shiftItem(id), "open", "chat opened")
  check(opened and opened:find("item:" .. id, 1, true), "opened with the link")
  ChatEdit_GetActiveWindow, ChatEdit_InsertLink, ChatFrame_OpenChat = keep[1], keep[2], keep[3]
end)

step("trips: Bolts of Runecloth at 152 (learned at 205, after Artisan) are made on the trip, never before it", function()
  local G, St = ns.guide, ns.stock
  local me = ns.me()
  local keepBags, keepBank, keepFree, keepMargin = me.bags, me.bank, St.freeSlots, ns.planner.BULK_MARGIN
  me.bags, me.bank = { [14048] = 35, [14047] = 115 }, {}
  St.freeSlots = function() return 60 end
  ns.planner.BULK_MARGIN = 1 -- bolts made whenever cheaper
  local rt = ns.plans.calculate(197, 230, 152)
  ns.planner.BULK_MARGIN = keepMargin
  check(rt, "no route")
  local bolt = ns.plans.makerOf(rt, 14048)
  check(bolt and bolt.learn == 205, "Bolt of Runecloth from 205: " .. tostring(bolt and bolt.learn))
  local trips = G.trips(rt, 152)
  local later, brought = nil, nil
  for _, t in ipairs(trips) do
    for _, m in ipairs(t.make) do check(m.id ~= 14048 or t.from >= 205, ("trip %d-%d makes Bolts of Runecloth before 205"):format(t.from, t.to)) end
    for _, m in ipairs(t.makeLater or {}) do if m.id == 14048 then later = m end end
    for _, b in ipairs(t.bring) do if b.id == 14047 and t.from <= 205 then brought = (brought or 0) + b.n end end
  end
  check(later, "Bolts of Runecloth not made on the trip")
  check(later.at >= 205, "made at " .. later.at)
  check(brought and brought > 0, "the trip brings Runecloth for them")
  -- the guide: no "Make Bolt of Runecloth first" in Bring; a Make row in Craft, at 205
  local inBring, inCraft, sect = false, false, nil
  for _, r in ipairs(G.rows(rt, 152)) do
    if r.kind == "head" then sect = r.text end
    if r.kind == "item" and r.mode == "make" and r.id == 14048 then
      if r.first or r.prepMake then inBring = true end
      if r.later then inCraft = true; eq(r.at, later.at, "its skill") end
    end
  end
  check(not inBring, "made before the trip")
  check(inCraft, "no Make row on the trip")
  -- Bring: one row for the bolts, taking bolts or Runecloth (35 bolts + 115 cloth = 58 bolts' worth), ticked by both
  local mixRow
  for _, r in ipairs(G.rows(rt, 152)) do if r.kind == "item" and r.mode == "bring" and r.id == 14048 and r.mix then mixRow = r end end
  check(mixRow, "no bolts-or-cloth row")
  eq(mixRow.mix[1].id, 14047, "its material: Runecloth")
  -- (Runecloth other steps of the trip use is counted for them first)
  check(mixRow.have > 35 and mixRow.have <= mixRow.need, ("bolts and cloth in the bags count together: %d of %d"):format(mixRow.have, mixRow.need))
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("packing is the gate: an unpacked trip shows what to pack and where it would stall; packed, its steps open", function()
  local G, St = ns.guide, ns.stock
  local me = ns.me()
  local keepBags, keepBank, keepFree = me.bags, me.bank, St.freeSlots
  me.bags, me.bank = {}, {}
  St.freeSlots = function() return 40 end
  G.openSteps, G.started = nil, {}
  local rt = ns.plans.calculate(197, 200, 120)
  check(rt, "no route")
  local function trip1()
    local out = { bring = {}, steps = 0 }
    local n = 0
    for _, r in ipairs(G.rows(rt, 120)) do
      if r.tripHead then n = n + 1; if n == 1 then out.head = r end end
      if n == 1 then
        if r.kind == "item" and r.mode == "bring" then out.bring[#out.bring + 1] = r end
        if r.kind == "step" then out.steps = out.steps + 1 end
        if r.toggle == "start" then out.start = r end
        if r.stall then out.stall = r end
        if r.kind == "note" and r.text == "All packed" then out.packed = r end
      end
    end
    return out
  end
  -- nothing packed: the steps wait, the stall line says where you'd stop
  local t = trip1()
  check(not t.head.packed, "packed with empty bags")
  eq(t.steps, 0, "steps shown before packing")
  check(t.start, "no Start anyway")
  check(t.stall and t.stall.stall.at < t.head.trip.to, "stall: " .. tostring(t.stall and t.stall.text))
  check(t.stall.text:find("^With what you carry you'd stop at %d+: short %d+ "), "stall line: " .. t.stall.text)
  eq(G.curPacked, false, "the card offers the shopping list")
  -- Start anyway: the steps open, the stall line stays
  G.started[t.start.key] = true
  local t2 = trip1()
  check(t2.steps > 0 and t2.stall, "Start anyway: steps and the stall line")
  G.started = {}
  -- packed: Ready to go, Bring folds to one line, the steps open
  local used = 0
  for _, r in ipairs(t.bring) do me.bags[r.id] = r.need; used = used + math.ceil(r.need / St.stackSize(r.id)) end
  St.freeSlots = function() return 40 - used end
  local t3 = trip1()
  check(t3.head.packed, "not packed with everything in the bags")
  check(t3.packed and #t3.bring == 0, "the Bring list folds")
  check(t3.steps > 0 and not t3.start and not t3.stall, "packed: the steps open")
  eq(G.curPacked, true, "the card shows the recipe")
  G.openSteps, G.started = true, {}
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("packed counts the mailbox and the vendor: all in the mailbox is ready with a note; vendor goods the gold pays for aren't missing; short of gold they are", function()
  local G, St = ns.guide, ns.stock
  local me = ns.me()
  local keepBags, keepBank, keepFree, keepHave, keepMoney = me.bags, me.bank, St.freeSlots, St.have, MOCK.money
  me.bags, me.bank = {}, {}
  local mail = {}
  St.have = function(id) local h = keepHave(id); h.mail = (h.mail or 0) + (mail[id] or 0) return h end
  St.freeSlots = function() return 60 end
  G.openSteps, G.started = nil, {}
  local rt = ns.plans.calculate(197, 200, 120)
  check(rt, "no route")
  local function trip1()
    local out = { bring = {}, steps = 0 }
    local n = 0
    for _, r in ipairs(G.rows(rt, 120)) do
      if r.tripHead then n = n + 1; if n == 1 then out.head = r end end
      if n == 1 then
        if r.kind == "item" and r.mode == "bring" then out.bring[#out.bring + 1] = r end
        if r.kind == "step" then out.steps = out.steps + 1 end
        if r.stall then out.stall = r end
        if r.kind == "note" and r.text == "All packed" then out.packed = r end
      end
    end
    return out
  end
  local t = trip1()
  local vendorIds, others = {}, {}
  for _, r in ipairs(t.bring) do
    check(not r.mix and not r.pickup, "a plain route: " .. tostring(r.id))
    if r.how == "vendor" then vendorIds[r.id] = r.need else others[r.id] = r.need end
  end
  check(next(vendorIds) and next(others), "the trip needs vendor goods and other materials")
  -- 1. everything in this character's mailbox: ready, with the mailbox note; the Bring list stays open
  for id, n in pairs(vendorIds) do mail[id] = n end
  for id, n in pairs(others) do mail[id] = n end
  local t1 = trip1()
  check(t1.head.packed, "all in the mailbox: not packed (" .. tostring(t1.head.right) .. ")")
  local things = 0
  for _ in pairs(vendorIds) do things = things + 1 end
  for _ in pairs(others) do things = things + 1 end
  check(t1.head.right:find(("Ready to go|r |cff5aa9ff\194\183 pick up %d things from your mailbox first"):format(things), 1, true), "heading: " .. t1.head.right)
  check(not t1.packed and #t1.bring > 0, "the Bring list stays open")
  for _, r in ipairs(t1.bring) do
    eq(r.inMail, r.need, "in the mailbox: " .. r.id)
    check(G.bringStatus(r).full == "ready for pickup in your mailbox", "status: " .. G.bringStatus(r).full)
  end
  check(t1.steps > 0 and not t1.stall, "ready: the steps open, no stall line")
  -- on screen: the count agrees with the tick: bags + mailbox, in blue ("24 / 24", never "0 / 24")
  local function shown()
    ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 200; G.render()
    local out = {}
    for i, v in ipairs(G.view) do
      if v.kind == "item" and v.mode == "bring" and not out[v.id] then out[v.id] = EverlookCraftGuide.rows[i].right:GetText() or "" end
    end
    return out
  end
  local rights = shown()
  for id, n in pairs(others) do eq(rights[id], ("|cff5aa9ff%d / %d|r"):format(n, n), "mailbox count " .. id) end
  -- mixed: part in the bags, the rest in the mailbox
  local anyId = next(others)
  me.bags[anyId] = 1
  local mixed
  for _, r in ipairs(trip1().bring) do if r.id == anyId then mixed = r end end
  if mixed.need > 1 then
    eq(G.bringStatus(mixed).full, ("1 ready in your bags, %d ready for pickup in your mailbox"):format(mixed.need - 1), "mixed status")
  end
  me.bags[anyId] = nil
  -- 2. the other materials in the bags, the vendor goods not: bought on the way with the gold you carry
  mail = {}
  for id, n in pairs(others) do me.bags[id] = n end
  local t2 = trip1()
  check(t2.head.packed, "vendor goods with gold: not packed (" .. tostring(t2.head.right) .. ")")
  eq(t2.head.right, "|cff62cf88Ready to go|r", "no mailbox note")
  for _, r in ipairs(t2.bring) do
    if vendorIds[r.id] then
      eq(r.onVendor, r.need, "bought on the way: " .. r.id)
      local st = G.bringStatus(r)
      check(st and st.full:find(("^buy %d at .+ on the way"):format(r.need)) and st.full:find(" for " .. r.need, 1, true), "vendor status: " .. tostring(st and st.full))
    end
  end
  check(not t2.stall, "no stall with the gold for the vendor")
  rights = shown()
  for id, n in pairs(vendorIds) do eq(rights[id], ("|cfff5c657\226\128\148 / %d|r"):format(n), "vendor count " .. id) end
  eq(ns.trips.stall(t2.head.trip, function(id) return me.bags[id] or 0 end, ns.matsOf, ns.planner.chance,
    { gold = MOCK.money, spend = t2.head.trip.spend.list }), nil, "T.stall buys the vendor goods at the start")
  -- 3. no gold: the vendor rows are missing, and the trip stops at the first step that needs one
  MOCK.money = 0
  local t3 = trip1()
  check(not t3.head.packed, "packed without the gold")
  local missing = 0
  for _, r in ipairs(t3.bring) do
    if vendorIds[r.id] then check(not r.covered and (r.onVendor or 0) == 0, "unpaid vendor row covered: " .. r.id); missing = missing + 1 end
  end
  check(t3.head.right:find(("Not packed: %d missing"):format(missing + 1), 1, true), "missing: the vendor rows and the gold row: " .. t3.head.right)
  check(t3.stall, "no stall line without the gold")
  MOCK.money = keepMoney
  -- T.stall: the vendor goods bought at the start as far as the gold goes, the mailbox taken; it stops at the
  -- first item it couldn't pay for
  local V1, V2 = 91001, 91002
  local A = { spell = 1, creates = 0, mats = { { V1, 1 } } }
  local B = { spell = 2, creates = 0, mats = { { V2, 1 } } }
  local trip = { steps = { { i = 1, r = A, n = 10, from = 10, to = 20 }, { i = 2, r = B, n = 10, from = 20, to = 30 } }, make = {}, makeLater = {} }
  local spend = { { kind = "vendor", id = V1, n = 10, cost = 100, first = true }, { kind = "vendor", id = V2, n = 10, cost = 100, first = true } }
  local none = function() return 0 end
  local chance = function() return 1 end
  eq(ns.trips.stall(trip, none, ns.matsOf, chance, { gold = 200, spend = spend }), nil, "gold for both: all the way")
  local stop = ns.trips.stall(trip, none, ns.matsOf, chance, { gold = 100, spend = spend })
  check(stop and stop.id == V2 and stop.short == 10 and stop.at == 20, "gold for the first: stops at the second: " .. tostring(stop and stop.id))
  stop = ns.trips.stall(trip, none, ns.matsOf, chance, { gold = 150, spend = spend })
  check(stop and stop.id == V2 and stop.short == 5, "half the second: 5 short: " .. tostring(stop and stop.short))
  stop = ns.trips.stall(trip, none, ns.matsOf, chance, { gold = 0, spend = spend })
  check(stop and stop.id == V1 and stop.at == 10, "no gold: stops at the first")
  eq(ns.trips.stall(trip, none, ns.matsOf, chance, { gold = 100, spend = { spend[2] }, mail = function(id) return id == V1 and 10 or 0 end }), nil,
    "the first in the mailbox, the second bought: all the way")
  -- where the trip goes: in the heading, and the vendor line names the vendor
  local t4 = trip1()
  check(t4.head.trip.destFull, "a destination")
  local vline, dest, after
  for _, r in ipairs(G.rows(rt, 120)) do
    if r.buyAll and not vline then vline = r.text end
    if after == nil and r.tripHead then after = true elseif after == true then dest = r; after = false end
  end
  check(dest and dest.dest and dest.npcs and dest.text:find("^|cffe8eaefGo to|r .+, .+ %((%a+)%)$"), "the line under the heading: " .. tostring(dest and dest.text))
  check(vline and vline:find("^|cffe8eaefAt [^:]+, [^:]+:|r buy what this trip needs"), "vendor line: " .. tostring(vline))
  -- two cities: vendor first, then trainer
  local npcs, zones = ns.DATA.npcs, ns.DATA.zones
  local zA, zB
  for id, n in pairs(npcs) do if n[3] and n[3] ~= 0 and zones[n[3]] then if not zA then zA = id elseif npcs[zA][3] ~= n[3] then zB = id break end end end
  local keepVF = G.vendorFor
  G.vendorFor = function() return zA end
  local _, texts, full = G.tripPlaces({ trainer = zB }, { 2320 })
  G.vendorFor = keepVF
  eq(texts[1], ("to %s (vendor), then %s (trainer)"):format(zones[npcs[zA][3]][1], zones[npcs[zB][3]][1]), "two places")
  eq(full, ("%s, %s (vendor), then %s, %s (trainer)"):format(npcs[zA][1], zones[npcs[zA][3]][1], npcs[zB][1], zones[npcs[zB][3]][1]), "in full")
  St.have = keepHave
  G.openSteps, G.started = true, {}
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("asks: the route's character asks an alt; on the alt a toast and a list, Fill mail, sent ticks off, the route counts it", function()
  local A, St = ns.asks, ns.stock
  local me = ns.me()
  local keepBags, keepBank = me.bags, me.bank
  me.bags, me.bank = {}, {}
  EverlookCraftDB.asks = nil
  local SILK, DYE = 4306, 2604
  -- Tester's guide asks Isa for 17 Silk Cloth and 8 dye
  A.publish(197, { { name = "Isa", items = { { id = SILK, n = 17 }, { id = DYE, n = 8 } } } })
  local e = EverlookCraftDB.asks["Player-1-Tester"]
  check(e and e.chars.Isa and e.chars.Isa.items[SILK] == 17 and e.at, "the ask is saved")
  local at = e.at
  A.publish(197, { { name = "Isa", items = { { id = SILK, n = 17 }, { id = DYE, n = 8 } } } })
  eq(e.at, at, "the same list keeps its time")
  eq(#A.forMe(), 0, "not shown to the route's own character")
  -- on Isa: the toast and the list
  MOCK.units.player.name = "Isa"
  local asks = A.forMe()
  eq(#asks, 1, "one ask for Isa")
  eq(asks[1].left, 2, "two items to send")
  eq(A.summary(asks[1]), ("17 %s, 8 %s"):format((ns.itemInfo(SILK)), (ns.itemInfo(DYE))), "the toast's items")
  check(A.toast(), "no toast")
  -- Don't show again: no toast, no list at the mailbox, until the list changes
  A.hide(A.forMe()[1])
  check(not A.toast(), "a hidden list brings no toast")
  check(A.hidden(A.forMe()[1]), "hidden")
  EverlookCraftDB.asks["Player-1-Tester"].at = at + 1
  check(not A.hidden(A.forMe()[1]), "a changed list shows again")
  check(A.toast(), "no toast")
  check(EverlookCraftAskToast.title:GetText():find("Crafting plan on Tester needs things from Isa", 1, true), "toast: " .. tostring(EverlookCraftAskToast.title:GetText()))
  -- at the mailbox: Fill mail to Tester, from the bags, the silk split
  local keepC = C_Container
  local calls = {}
  local bag = { [1] = { SILK, 20 }, [2] = { DYE, 8 } }
  C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
    GetContainerItemInfo = function(b, s) local x = b == 0 and bag[s]; return x and { itemID = x[1], stackCount = x[2] } or nil end,
    SplitContainerItem = function(b, s, n) calls[#calls + 1] = ("split %d %d %d"):format(b, s, n) end,
    PickupContainerItem = function(b, s) calls[#calls + 1] = ("pick %d %d"):format(b, s) end,
  }
  local to
  SendMailNameEditBox = { SetText = function(_, t) to = t end }
  ClickSendMailItemButton = function(i) calls[#calls + 1] = "attach " .. i end
  MailFrame = { IsShown = function() return true end }
  local attached, missing = A.fill(A.forMe()[1])
  eq(to, "Tester", "the recipient")
  eq(attached[SILK], 17, "17 silk"); eq(attached[DYE], 8, "8 dye"); check(next(missing) == nil, "nothing missing")
  eq(table.concat(calls, ","), "pick 0 2,attach 1,split 0 1 17,attach 2", "split only what is asked")
  -- Send pressed and gone through: noted, ticked, all sent
  GetSendMailItem = function(i) if i == 1 then return "Silk", SILK, 0, 17 elseif i == 2 then return "Dye", DYE, 0, 8 end end
  A.onSendMail("Tester")
  MOCK.Fire("MAIL_SEND_SUCCESS")
  eq(A.forMe()[1].left, 0, "all sent")
  check(not A.toast(), "no toast once all is sent")
  A.open()
  check(EverlookCraftAsks.sub:GetText():find("All sent to Tester", 1, true), "list: " .. tostring(EverlookCraftAsks.sub:GetText()))
  EverlookCraftAsks:Hide()
  C_Container, SendMailNameEditBox, ClickSendMailItemButton, MailFrame, GetSendMailItem = keepC, nil, nil, nil, nil
  EverlookCraftDB.chars["Player-1-Isa"] = nil
  -- back on Tester: the silk counts as in the mailbox until it lands
  MOCK.units.player.name = "Tester"
  eq(St.have(SILK).mail, 17, "on its way")
  me.bags[SILK] = 17
  eq(St.have(SILK).mail, 0, "landed: counted once")
  A.publish(197, {})
  check(EverlookCraftDB.asks["Player-1-Tester"], "the dye is still on its way: kept")
  eq(St.have(DYE).mail, 8, "the dye on its way")
  me.bags[DYE] = 8
  eq(St.have(DYE).mail, 0, "the dye landed")
  A.publish(197, {})
  eq(EverlookCraftDB.asks["Player-1-Tester"], nil, "nothing asked, nothing on its way: gone")
  me.bags, me.bank = keepBags, keepBank
  EverlookCraftDB.asks = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("trips: what is made on the way is carried as its material, the bags checked at their fullest, never split: the slots short", function()
  local P, C = 90001, 90002
  local maker = { spell = 801, name = "Bolt", creates = P, yield = 1, learn = 15, trained = true, mats = { { C, 5 } }, yellow = 30, green = 40, gray = 50, tier = {} }
  local user = { spell = 802, name = "Vest", creates = 90003, yield = 1, learn = 10, trained = true, mats = { { P, 1 } }, yellow = 30, green = 40, gray = 50, tier = {} }
  local function build(knownBolt)
    local rt = { skill = 197, steps = { { spell = 802, from = 15, to = 25, n = 100, n90 = 100 } }, trainings = {} }
    return ns.trips.build(rt, {
      skillNow = 15, free = 18, stack = function() return 20 end,
      recipe = function(spell) return spell == 802 and user or nil end,
      knows = function(spell) return spell == 802 or (knownBolt and spell == 801) end,
      matsOf = function(r) return r.mats end, makerOf = function(id) return id == P and maker or nil end,
      have = function() return { bags = 0, bank = 0, mail = 0, byChar = {} } end,
      crafts = function(st) return st.n end, chance = function() return 0.1 end, -- 10 crafts a point
    })
  end
  -- the bolt recipe not known at the start: 500 cloth (25 slots) and room for 100 vests (5) don't fit 16 free: still
  -- one trip (one trainer, one place), 14 slots short
  local trips = build(false)
  eq(#trips, 1, "never split for the bags")
  local t = trips[1]
  check(#t.make == 0 and #t.makeLater == 1, "made on the way, not before the trip without the recipe")
  eq(t.matSlots, 25, "the cloth's room at its fullest, not the bolts'")
  eq(t.outRoom, 5, "room kept for the vests")
  eq(t.slots, 30, "materials + output room")
  eq(t.room, 16, "free less the spare")
  eq(t.over, 14, "slots short")
  -- known: made before you go, 100 bolts in 5 slots, one trip that fits
  trips = build(true)
  eq(#trips, 1, "bolts made first fit one trip")
  eq(#trips[1].make, 1, "made before the trip")
  eq(trips[1].matSlots, 5, "5 slots of bolts")
  eq(trips[1].slots, 10, "5 of bolts + 5 for the vests")
  eq(trips[1].over, nil, "it fits")end)

step("Refresh in the guide counts the bags again at once, keeps the route; a bag change updates it by itself", function()
  local G = ns.guide
  local rt = ns.plans.calculate(197, 200, 120)
  local e
  for _, x in ipairs(ns.plans.shopping(rt, 120).items) do if not x.make and x.need >= 6 then e = x break end end
  check(e, "no material to buy")
  local me = ns.me()
  local keepBags, keepC = me.bags, C_Container
  me.bags = {}
  local slots = {}
  C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
    GetContainerItemInfo = function(bag, slot) local s = bag == 0 and slots[slot]; return s and { itemID = s[1], stackCount = s[2] } or nil end,
  }
  G.shopOpen = true -- the whole route's shopping list, unfolded
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 200; G.render()
  local function shopText()
    for i, v in ipairs(G.view) do
      if v.kind == "item" and v.mode ~= "bring" and not v.first and not v.prep and not v.prepMake and v.id == e.id then return EverlookCraftGuide.rows[i].right:GetText() or "" end
    end
    return ""
  end
  check(shopText():find("0 / " .. e.need, 1, true), "before: " .. shopText())
  check(EverlookCraftGuide.refresh and EverlookCraftGuide.refresh:GetParent() == EverlookCraftGuide.titleBar, "Refresh not in the title bar")
  slots[1] = { e.id, e.need }                     -- picked up what the route needs
  local at, renders = rt.at, G.renders
  EverlookCraftGuide.refresh:GetScript("OnClick")(EverlookCraftGuide.refresh, "LeftButton")
  check(shopText():find(e.need .. " / " .. e.need, 1, true), "after Refresh: " .. shopText())
  eq(G.renders, renders + 1, "Refresh redraws once")
  check(ns.plans.saved(197) == rt and rt.at == at, "Refresh kept the route")
  -- by itself: a bag change, counted 2 seconds later (one count for a burst of changes), the guide follows
  slots[1] = { e.id, 2 }
  local read, counts = ns.stock.readBags, 0
  ns.stock.readBags = function(...) counts = counts + 1; return read(...) end
  MOCK.Fire("BAG_UPDATE_DELAYED"); MOCK.Fire("BAG_UPDATE_DELAYED")
  eq(counts, 0, "not counted at once")
  MOCK.RunTimers()
  ns.stock.readBags = read
  MOCK.RunTimers() -- the guide's one redraw for the burst (G.soon)
  eq(counts, 1, "one count for a burst of bag changes")
  check(shopText():find("2 / " .. e.need, 1, true), "after a bag change: " .. shopText())
  ns.settings().guideRows, G.shopOpen = nil, nil
  C_Container, me.bags = keepC, keepBags
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("Prep by trip: trip 1 now, later trips folded with their own count; a short trip says what is missing and how", function()
  local G, St = ns.guide, ns.stock
  local me = ns.me()
  local keepBags, keepBank, keepFree = me.bags, me.bank, St.freeSlots
  me.bags, me.bank = {}, {}
  St.freeSlots = function() return 24 end
  local keepApi, keepUse = EverlookDBAuctionsAPI, ns.settings().useAuctions
  EverlookDBAuctionsAPI = { version = 1, price = function() return 100, 600, 100 end }
  ns.settings().useAuctions = true
  local rt = ns.plans.calculate(197, 225, 120)
  EverlookCraftChar.done[197] = {}
  local trips = G.trips(rt, 120)
  check(#trips >= 2, "two trips or more: " .. #trips)
  local rows = G.rows(rt, 120)
  local heads = {}
  for _, r in ipairs(rows) do if r.kind == "head" and not r.choiceHead then heads[#heads + 1] = r.text end end
  local hj = table.concat(heads, "|")
  check(hj:find("^Prep for trip 1 %(now%)"), hj)
  check(hj:find("|+ Prep for later trips", 1, true), "later trips folded: " .. hj)
  -- the step card's count is trip 1's only
  local t1 = ns.trips.prep({ trips[1] }, 120, function(id) local _, h = ns.prices.unit(id) return h end)
  eq(G.prep.left, #G.prep.mail + #t1.buy + #t1.make + (function() local n = 0 for _, c in ipairs(G.pats) do if not c.owned and c.pick ~= "vendor" and not c.later then n = n + 1 end end return n end)(), "trip 1 only")
  check(G.prep.laterLeft > 0, "later trips have their own count")
  -- folded open: the later rows are there
  G.laterOpen = true
  local n1 = #G.rows(rt, 120)
  G.laterOpen = nil
  check(n1 > #rows, "opened: more rows")
  -- the trip is short: "Missing for this trip: ..." with how to get it, and the step card says the same
  G.tripsOpen = true
  local miss
  for _, r in ipairs(G.rows(rt, 120)) do if r.missing then miss = r end end
  check(miss and miss.text:find("^Missing for this trip: %d+ "), miss and miss.text or "no Missing line")
  check(G.missing and G.missing.short, "the card's text")
  -- filled AH list: the card lists what isn't on it (vendor goods)
  local vend
  for _, x in ipairs(G.prep.notOnList) do if x.how == "vendor" then vend = x end end
  if vend then
    local card
    local keepCheer = ns.cheer
    ns.cheer = function(c) card = c end
    local keepSend = ns.craftList.sendList
    ns.craftList.sendList = function(name, items, report) return true, "EverlookDB Auctions", "Tailoring 120\226\128\147225 \194\183 Tester" end
    G.send()
    ns.cheer, ns.craftList.sendList = keepCheer, keepSend
    check(card and card.extra and card.extra:find("Also needed, not on the AH list:", 1, true) and card.extra:find((ns.itemInfo(vend.id)), 1, true), card and card.extra or "no card")
    eq(card.who, '"Tailoring 120\226\128\147225 \194\183 Tester"', "the list's saved name")
  end
  G.tripsOpen = nil
  EverlookDBAuctionsAPI, ns.settings().useAuctions = keepApi, keepUse
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftChar.routes[197] = nil
end)

step("items mailed in: the alt's lines go, wherever they came from; an old count of an alt's bags says so", function()
  local G, St = ns.guide, ns.stock
  local me = ns.me()
  local keepBags, keepBank, keepFree = me.bags, me.bank, St.freeSlots
  me.bags, me.bank = {}, {}
  St.freeSlots = function() return 40 end
  local rt = ns.plans.calculate(197, 200, 120)
  local t1 = G.trips(rt, 120)[1]
  local big
  for _, b in ipairs(t1.bring) do if b.n >= 4 and (not big or b.n > big.n) then big = b end end
  local keepUnit = ns.prices.unit
  ns.prices.unit = function(id) if id == big.id then return 100000, "ah" end return keepUnit(id) end
  EverlookCraftDB.chars["Player-1-Why"] = { name = "Why", realm = "Mock Realm", side = "a", profs = {}, bags = { [big.id] = 500 }, bank = {}, bagsAt = time() - 7200 }
  local function mailHead()
    local head, age, probably
    for _, r in ipairs(G.rows(rt, 120)) do
      if r.mailHead and r.label:find("Why", 1, true) then head = r end
      if r.mailAge then age = r end
      if r.kind == "item" and r.mode == "mail" and r.probably then probably = r end
    end
    return head, age, probably
  end
  local head, age, probably = mailHead()
  check(head, "asks Why")
  check(age and age.warn and age.text:find("may be out of date, log on to Why to check", 1, true), age and age.text or "no age line")
  check(probably and probably.from == "Why", "probably on Why")
  -- fresh: the plain age
  EverlookCraftDB.chars["Player-1-Why"].bagsAt = time() - 120
  local _, age2 = mailHead()
  check(age2 and not age2.warn and age2.text:find("Why's bags as of", 1, true), age2 and age2.text or "none")
  -- the items arrive by mail (any source): the lines go
  local need = 0
  for _, t in ipairs(G.trips(rt, 120)) do for _, b in ipairs(t.bring) do if b.id == big.id then need = need + b.n end end end
  me.bank[big.id] = need
  local head3 = mailHead()
  check(not head3, "nothing to ask Why for")
  ns.prices.unit = keepUnit
  EverlookCraftDB.chars["Player-1-Why"] = nil
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftChar.routes[197] = nil
end)

step("the rank cap: a red banner with the trainer, Craft dimmed with why, a warning on a craft at the cap (no route too); 5 before it a yellow note", function()
  local G = ns.guide
  local prof = ns.scan.mine(197)
  local keepRank, keepMax = prof.rank, prof.max
  prof.rank, prof.max = 150, 150
  local rt = ns.plans.calculate(197, 225, 150)
  check(rt, "route")
  G.open(197); G.offset = 0; G.render()
  local f = EverlookCraftGuide
  check(f.capBanner:IsShown(), "the cap banner")
  local t = f.capBanner.text:GetText()
  check(t:find("Your Tailoring is capped at 150/150", 1, true) and t:find("crafting gives no skill now", 1, true) and t:find("Train Expert at ", 1, true), t)
  check(f.capBanner.map:IsShown() and f.capBanner.map.npc, "Map")
  G.paintCraft()
  check(f.card.go.blocked and G.craftState.key == "capped", "Craft dimmed")
  check(G.goBody():find("No skill-up at 150/150", 1, true), G.goBody())
  eq(G.craft(1), false, "no craft at the cap")
  -- a craft at the cap from the profession window, with no route: the card, the sound, red in chat; again on the 6th
  EverlookCraftChar.routes[197] = nil
  G.frame:Hide()
  local played = {}
  local keepPlay = PlaySound
  PlaySound = function(k) played[#played + 1] = k end
  ns.cap.count = {}
  local spell = rt.steps[1].spell
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spell)
  check(ns.cap.lastWarned and ns.cap.lastWarned.n == 1 and ns.cap.lastWarned.msg:find("No skill%-up: you're capped at 150/150"), "warned on the first")
  eq(#played, 1, "the sound")
  check(EverlookCraftPinToast:IsShown() and EverlookCraftPinToast.title:GetText():find("No skill-up", 1, true), "the card")
  for _ = 2, 5 do MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spell) end
  eq(#played, 1, "quiet on 2-5")
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spell)
  eq(#played, 2, "again on the 6th")
  PlaySound = keepPlay
  -- 5 points before the cap: the yellow note
  prof.rank, prof.max = 146, 150
  rt = ns.plans.calculate(197, 225, 146)
  local near
  for _, r in ipairs(G.rows(rt, 146)) do if r.capNear then near = r end end
  check(near and near.text:find("4 points to your cap (150):", 1, true) and near.text:find("train Expert", 1, true) and near.npcs, near and near.text or "no note")
  prof.rank, prof.max = keepRank, keepMax
  EverlookCraftChar.routes[197] = nil
end)

step("button feedback: the chime, the label says Added with a tick for 1.5 s, then back; the card", function()
  local played = {}
  local keepPlay = PlaySound
  PlaySound = function(k) played[#played + 1] = k end
  local b = LibStub("EverlookUI-1").Button(UIParent, "Add to shopping list", function() end, 140)
  MOCK.timers = {}
  ns.cheer({ button = b, ok = true, icon = "check", title = "Added to your auction house list", who = '"Tailoring 150\226\128\147230 \194\183 Who-Am"', place = "2 items, 15g 98s planned" })
  eq(#played, 1, "the chime")
  eq(b:GetText(), "Added", "Added")
  check(b.cheerTick:IsShown() and b.cheerGlow:IsShown(), "tick and glow")
  local card = EverlookCraftPinToast
  eq(card.title:GetText(), "Added to your auction house list", "the card")
  check(not card.remove:IsShown(), "no Remove pin on it")
  MOCK.RunTimers()
  eq(b:GetText(), "Add to shopping list", "back")
  check(not b.cheerTick:IsShown(), "tick gone")
  PlaySound = keepPlay
end)

step("a recipe learned at a trainer ticks its Learn row at once (the chat line; the profession window isn't open)", function()
  local G = ns.guide
  local rt = ns.plans.calculate(197, 200, 120)
  local x
  for _, st in ipairs(rt.steps) do if not ns.plans.knows(197, st.spell) then x = ns.plans.recipe(197, st.spell) break end end
  check(x, "a recipe to learn")
  ERR_LEARN_RECIPE_S = "You have learned how to create a new item: %s."
  local hit = G.learnedLine(ERR_LEARN_RECIPE_S:format(x.name))
  check(hit and hit.spell == x.spell, "found")
  check(ns.plans.knows(197, x.spell), "known now")
  eq(G.learnedLine("You feel rested."), nil, "another line: nothing")
  ns.scan.mine(197).known[x.spell] = nil
  EverlookCraftChar.routes[197] = nil
end)

step("more rows below: \"N more below\" at the bottom of the list, a click scrolls a page", function()
  local G = ns.guide
  ns.plans.calculate(197, 225, 120)
  G.tripsOpen = true
  G.open(197); G.offset = 0; ns.settings().guideRows = 8; G.render()
  local f = EverlookCraftGuide
  check(f.more:IsShown() and f.more.text:GetText():find("^%d+ more below$"), "the hint: " .. tostring(f.more.text:GetText()))
  -- its own strip under the list, over no row; the window is taller by it
  local p, rel, relP = f.more:GetPoint(1)
  check(p == "TOPLEFT" and rel == f.list and relP == "BOTTOMLEFT", "under the list: " .. tostring(p) .. " " .. tostring(relP))
  local hWith = f:GetHeight()
  f.more:GetScript("OnClick")(f.more)
  check(G.offset > 0, "scrolled")
  G.offset = G.maxOff; G.render()
  check(not f.more:IsShown(), "gone at the end")
  eq(hWith - f:GetHeight(), 18, "the strip's room goes with it")
  ns.settings().guideRows, G.tripsOpen = nil, nil
  EverlookCraftChar.routes[197] = nil
  f:Hide()
end)

step("owned intermediates: their materials aren't bought, and two steps share the ones you have", function()
  -- the planner: owned bolts take the cloth for them off the list (all or part of them)
  local function rawOf(res, id) for _, x in ipairs(res.shop.raw) do if x.id == id then return x.n, x.need end end return 0, 0 end
  local function craftsOf(res, id) for _, c in ipairs(res.shop.crafted) do if c.id == id then return c.crafts end end return 0 end
  local base = fixPlan({ oneTime = false })
  local made = craftsOf(base, 100)
  check(made > 5, "the fixture makes bolts")
  local part = fixPlan({ oneTime = false, owned = { [100] = 5 } })
  eq(craftsOf(part, 100), made - 5, "5 owned bolts: 5 fewer made")
  eq(rawOf(part, 10), rawOf(base, 10) - 10, "and their cloth (2 each) not bought")
  check(part.totals.mats < base.totals.mats, "owned bolts still priced")
  local all = fixPlan({ oneTime = false, owned = { [100] = 100000 } })
  eq(craftsOf(all, 100), 0, "all bolts owned: none made")
  -- the guide's shopping: two steps that take Bolts of Silk Cloth share the 5 you have
  local BOLT, SILK = 4305, 4306
  local users = {}
  for _, r in ipairs(ns.recipes(197)) do
    for _, m in ipairs(ns.matsOf(r)) do if m[1] == BOLT and #users < 2 and r.creates ~= BOLT then users[#users + 1] = r end end
  end
  check(#users == 2, "no two recipes taking bolts")
  local rt = { skill = 197, from = 1, to = 300, crafted = { { id = BOLT, spell = 3839 } }, tools = {}, trainings = {},
    steps = { { spell = users[1].spell, from = 1, to = 2, n = 3, n90 = 3 }, { spell = users[2].spell, from = 2, to = 3, n = 3, n90 = 3 } } }
  EverlookCraftChar.done[197] = {}
  local me = ns.me()
  local keep = { me.bags[BOLT], me.bank[BOLT] }
  me.bags[BOLT], me.bank[BOLT] = 5, nil
  eq(ns.stock.forRoute(BOLT), 5, "5 bolts")
  local bolts, silk = 0, 0
  for _, r in ipairs(users) do
    for _, m in ipairs(ns.matsOf(r)) do
      if m[1] == BOLT then bolts = bolts + 3 * m[2] elseif m[1] == SILK then silk = silk + 3 * m[2] end
    end
  end
  local per = 0
  for _, m in ipairs(ns.matsOf(ns.plans.recipe(197, 3839))) do if m[1] == SILK then per = m[2] end end
  local need = ns.plans.remaining(rt, nil)
  eq(need[BOLT], bolts, "bolts needed")
  eq(need[SILK], silk + per * math.max(0, bolts - 5), "silk for the bolts you don't have, once")
  local shop = ns.plans.shopping(rt, nil)
  for _, x in ipairs(shop.items) do
    if x.id == BOLT then eq(x.short, bolts - 5, "bolts to make"); check(not x.cost, "a made bolt priced") end
    if x.id == SILK and x.cost then eq(x.cost, x.price * x.short, "only the silk short is priced") end
  end
  me.bags[BOLT], me.bank[BOLT] = keep[1], keep[2]
end)

step("send to the auction house: EverlookDB Auctions, else Auctionator, waiting for item names", function()
  local rt = ns.plans.calculate(197, 200, 120)
  ns.me().bags, ns.me().bank = {}, {}
  local sent
  EverlookDBAuctionsAPI = { version = 2, addShoppingList = function(name, items) sent = { name = name, items = items }; return true, true end }
  MOCK.log = {}
  ns.guide.send()
  check(sent and sent.name == "Tailoring skill-up" and #sent.items > 0, "not sent to Auctions")
  EverlookDBAuctionsAPI = nil
  -- Auctionator: by exact name with the amount; a name not loaded yet waits
  local terms, list
  local loaded = false
  C_Item = C_Item or {}
  local oldName = C_Item.GetItemNameByID
  C_Item.GetItemNameByID = function(id) return loaded and ("Item " .. id) or nil end
  Auctionator = { API = { v1 = {
    ConvertToSearchString = function(_, t) return t.searchString .. ";" .. t.quantity end,
    CreateShoppingList = function(_, name, t) list, terms = name, t end,
  } } }
  MOCK.timers, MOCK.log = {}, {}
  ns.guide.send()
  eq(list, nil, "sent before the names loaded")
  loaded = true
  MOCK.RunTimers()
  eq(list, "Tailoring skill-up", "Auctionator list")
  check(#terms == #sent.items and terms[1]:find(";%d+$"), "terms with amounts")
  Auctionator, C_Item.GetItemNameByID = nil, oldName
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("rank rows: a book to buy and read, or a quest, where no trainer teaches the rank", function()
  local skill, step
  for sk, ranks in pairs(ns.DATA.ranks) do
    for st, rk in pairs(ranks) do if #rk[5] == 0 and rk[6] ~= 0 then skill, step = sk, st end end
  end
  check(skill, "no book rank in the data")
  local title = ns.options.rowTitle({ kind = "train", tr = { step = step } }, skill)
  check(title:find("buy and read", 1, true), "title: " .. title)
end)

step("a planner row's tooltip says what the craft does: an enchant's text, or the use text of what it makes", function()
  local oldS, oldI = GetSpellDescription, GetItemSpell
  GetSpellDescription = function(id) return ({ [777] = "Permanently enchant gloves to increase Agility by 5.", [888] = "Restores 3 mana every 5 sec." })[id] or "" end
  GetItemSpell = function(id) if id == 5000 then return "Oil", 888 end end
  local O = ns.options
  eq(O.effectText({ creates = 0 }, 777), "Permanently enchant gloves to increase Agility by 5.", "an enchant: its own text")
  eq(O.effectText({ creates = 5000 }, 1), "Restores 3 mana every 5 sec.", "an item: its use text")
  eq(O.effectText({ creates = 6000 }, 1), nil, "a material: nothing")
  eq(O.effectText({ creates = 0 }, 999), nil, "not loaded yet: nothing")
  GetSpellDescription, GetItemSpell = oldS, oldI
end)

step("Ctrl-click a recipe: what it makes in the dressing room; Shift-click: its link; a plain click does neither", function()
  local dressed, linked
  local oldD, oldL, oldI = DressUpItemLink, ChatEdit_InsertLink, ns.itemLink
  DressUpItemLink = function(l) dressed = l end
  ChatEdit_InsertLink = function(l) linked = l end
  ns.itemLink = function(id) return "|cff1eff00|Hitem:" .. id .. "|h[Thing]|h|r" end
  MOCK.mods.ctrl = true
  check(ns.browser.modifiedClick({ creates = 4321, spell = 1 }), "ctrl: handled")
  check(dressed and dressed:find("item:4321", 1, true), "dressed up: " .. tostring(dressed))
  MOCK.mods.ctrl = false
  check(not ns.browser.modifiedClick({ creates = 4321, spell = 1 }), "a plain click is left alone")
  MOCK.mods.ctrl = nil
  DressUpItemLink, ChatEdit_InsertLink, ns.itemLink = oldD, oldL, oldI
end)

step("stock from EverlookDB Auctions' inventory (API v7): mail counts, alts follow 'don't count my alts', no own counting", function()
  local me = ns.me()
  me.bags, me.bank = { [2589] = 1 }, {}
  local owned
  EverlookDBAuctionsAPI = { version = 7, inventory = {
    count = function(id)
      if id ~= 2589 then return { chars = { { me = true, bags = 0, bank = 0, mail = 0 } } } end
      return { chars = { { me = true, name = "Me", bags = 20, bank = 5, mail = 3, listed = 40, worn = 0 },
        { name = "Mara", bags = 0, bank = 10, mail = 2, listed = 0, worn = 0 } } }
    end,
    owned = function(withAlts) owned = withAlts; return { [2589] = withAlts and 40 or 28 } end,
    bagsOf = function(name) if name == "Mara" then return { [2589] = 9 } end end,
    onChange = function() end,
  } }
  local h = ns.stock.have(2589)
  eq(h.bags, 20, "bags from the shared store"); eq(h.bank, 5, "bank"); eq(h.mail, 3, "mail"); eq(h.alts, 12, "Mara's bank and mail")
  eq(h.byChar[1].name, "Mara", "by character")
  eq(ns.stock.usable(2589), 40, "bags, bank, mail and alts; auctions left out")
  eq(ns.stock.owned()[2589], 40, "the planner's stock")
  eq(owned, true, "alts asked for")
  EverlookCraftDB.settings.noAlts = true
  eq(ns.stock.usable(2589), 28, "alts left out")
  eq(ns.stock.owned()[2589], 28, "planner without alts")
  eq(owned, false, "alts not asked for")
  EverlookCraftDB.settings.noAlts = false
  eq(ns.stock.bagsOf({ name = "Mara", realmID = 1 })[2589], 9, "an alt's bags for Crafting profit")
  eq(EverlookCraftAPI.stock(2589).mail, 3, "API stock has mail")
  ns.stock.readBags()
  eq(me.bags[2589], 1, "no own counting while the shared store is there")
  EverlookDBAuctionsAPI = nil
  eq(ns.stock.have(2589).bags, 1, "without it: the own counts again")
end)

step("stock from EverlookDB Inventory: your other WoW account counts, marked; the other faction never", function()
  local me = ns.me()
  me.bags, me.bank = { [2589] = 1 }, {}
  local owned
  EverlookDBAuctionsAPI = { version = 7, inventory = { count = function() error("Auctions' store must not be asked") end } }
  EverlookInventoryAPI = { version = 1,
    count = function(id)
      if id ~= 2589 then return { chars = { { me = true, here = true, bags = 0, bank = 0, reagents = 0, mail = 0, incoming = 0, ah = 0 } } } end
      return { chars = {
        { me = true, here = true, name = "Me", bags = 20, bank = 4, reagents = 1, mail = 2, incoming = 1, ah = 40, equipped = 0 },
        { name = "Isa", here = true, other = true, account = "DEKIS", bags = 0, bank = 40, reagents = 0, mail = 0, incoming = 0, ah = 0 },
        { name = "Grim", here = false, bags = 77, bank = 0, reagents = 0, mail = 0, incoming = 0, ah = 0 } } }
    end,
    owned = function(withAlts) owned = withAlts; return { [2589] = withAlts and 68 or 28 } end,
    bagsOf = function(name) if name == "Isa" then return { [2589] = 6 } end end,
    chars = function() return { { name = "Isa", at = time() - 60, other = true } } end,
    onChange = function() end,
  }
  local h = ns.stock.have(2589)
  eq(h.bags, 20, "bags"); eq(h.bank, 5, "bank with the reagent bank"); eq(h.mail, 3, "mail with mail on its way")
  eq(h.alts, 40, "Isa on the other account; Grim (Horde) left out"); eq(h.other, 40, "how many on the other account")
  check(h.byChar[1].other and h.byChar[1].name == "Isa", "marked")
  eq(ns.stock.who(h.byChar[1]), "Isa (other account)", "named so")
  check(ns.craftList.whereText(2589):find("40 on Isa (other account)", 1, true), "where text: " .. ns.craftList.whereText(2589))
  eq(ns.stock.usable(2589), 68, "usable: yours and the other account's")
  eq(ns.stock.owned()[2589], 68, "the planner's stock"); eq(owned, true, "alts asked for")
  eq(ns.stock.bagsOf({ name = "Isa" })[2589], 6, "bagsOf")
  eq(ns.craftList.stockOf(2589), 20 + 5 + 3 + 40 + 40, "keep in stock: auctions too")
  EverlookInventoryAPI = nil
  EverlookDBAuctionsAPI = nil
  eq(ns.stock.have(2589).bags, 1, "without either: the own counts again")
end)

step("characters list: with the shared inventory, its bags and never this addon's old counts", function()
  local me = ns.me()
  me.bags, me.bank, me.bankAt = { [2589] = 4 }, { [2589] = 50 }, 1 -- old, frozen counts
  local alt = { name = "Mara", realmID = 1, bags = { [2589] = 99 }, bank = { [2589] = 99 }, bankAt = 1 }
  local k = ns.stock.charCounts(alt)
  eq(k.bags, 99, "own counts without the shared store"); eq(k.bank, 99, "bank"); check(not k.shared, "not shared")
  EverlookDBAuctionsAPI = { version = 7, inventory = {
    count = function() return { chars = {} } end,
    owned = function() return {} end,
    bagsOf = function(name, realmID)
      if name == "Mara" and realmID == 1 then return { [2589] = 9, [2592] = 3 } end
      if name == me.name then return { [2589] = 30 } end
    end,
    characters = function() return { { name = "Mara", at = time() - 120 } } end,
    onChange = function() end,
  } }
  k = ns.stock.charCounts(alt)
  check(k.shared, "shared"); eq(k.bags, 12, "live bags from the inventory")
  eq(k.bank, nil, "no stale bank count"); check(k.seenAt and k.seenAt > 0, "last seen from the inventory")
  k = ns.stock.charCounts({ name = "Nobody", realmID = 1, bags = { [2589] = 5 } })
  eq(k.bags, nil, "a character the inventory hasn't seen: no old number")
  -- "can make now" counts the live bags too
  local r = { id = 1 }
  local realMats = ns.matsOf
  ns.matsOf = function() return { { 2589, 3 } } end
  eq(ns.browser.canMake(r), 10, "can make from the inventory's bags (30 / 3), not the frozen 4")
  ns.matsOf = realMats
  EverlookDBAuctionsAPI = nil
  eq(ns.stock.charCounts(alt).bags, 99, "without it: the own counts again")
end)

step("profit box: materials at the auction house (vendor where cheaper), sold after the 5% cut", function()
  local B, Pr = ns.profitBox, ns.prices
  local real = { unit = Pr.unit, ah = Pr.ah, reagents = ns.profColors.reagents, bySpell = ns.recipeBySpell }
  ns.profColors.reagents = function() return { { 501, 2 }, { 502, 1 } } end
  ns.recipeBySpell = function() return { creates = 600, yield = 1 } end
  Pr.unit = function(id) if id == 501 then return 1000, "ah", "EverlookDB Auctions", 600 elseif id == 502 then return 20, "vendor" end end
  Pr.ah = function(id) if id == 600 then return 4000, "EverlookDB Auctions", 300 end end
  local x = B.figures(1)
  eq(x.buy, 2020, "two at 10s and a 20c vial")
  eq(x.sell, 3800, "40s less the 5% cut")
  eq(x.buyMissing, 0, "every material priced")
  Pr.unit = function(id) if id == 501 then return 1000, "ah" end end
  x = B.figures(1)
  eq(x.buyMissing, 1, "a material without a price is counted as missing, not as free")
  Pr.unit, Pr.ah, ns.profColors.reagents, ns.recipeBySpell = real.unit, real.ah, real.reagents, real.bySpell
end)

step("trainers: an Artisan trainer serves from 200, an Expert one from 125; a route from 152 learns below 200 elsewhere", function()
  local Tr, G = ns.trips, ns.guide
  local ranks = ns.DATA.ranks[197]
  local TIMOTHY, GEORGIO = 11052, 1346
  eq(Tr.trainerMin(ranks, TIMOTHY), 200, "Timothy Worthington")
  eq(Tr.trainerMin(ranks, GEORGIO), 125, "Georgio Bolero")
  local rt = ns.plans.calculate(197, 225, 152)
  check(rt, "no route")
  local trips = G.trips(rt, 152)
  local sawGeorgio = false
  for _, t in ipairs(trips) do
    for _, x in ipairs(t.learn) do
      check(Tr.trainerMin(ranks, t.trainer) <= x.at, ("%s learned at %d from %s, who serves from %d"):format(x.r.name, x.at, G.npcName(t.trainer), Tr.trainerMin(ranks, t.trainer)))
    end
    for _, x in ipairs(t.ranks) do check(Tr.trainerMin(ranks, t.trainer) <= x.at, "a rank from a trainer who won't serve yet") end
    if t.trainer == TIMOTHY then check(t.from >= 200, ("Timothy for a trip from %d"):format(t.from)) end
    if t.trainer == GEORGIO and #t.learn > 0 then sawGeorgio = true end
  end
  check(sawGeorgio, "the recipes below 200 aren't learned from Georgio Bolero")
  -- the Map button of a recipe to learn at 160: never Timothy
  local r160
  for _, r in ipairs(ns.recipes(197)) do if r.learn == 160 and r.trained then r160 = r break end end
  check(r160, "no trainer recipe at 160")
  for _, id in ipairs(ns.options.learnNpcs({ r = r160, how = "trainer" }, 197) or {}) do check(id ~= TIMOTHY, "Timothy on the Map button at 160") end
  EverlookCraftChar.routes[197] = nil
end)

step("gold: the trips' costs against what you carry; short, Prep asks an alt with the gold and Asks gets it; a step stops where you can't pay", function()
  local G, Tr = ns.guide, ns.trips
  local me = ns.me()
  local keepBags, keepBank, keepMoney = me.bags, me.bank, MOCK.money
  me.bags, me.bank = {}, {}
  EverlookCraftDB.asks = nil
  EverlookCraftDB.chars["Player-1-Isa"] = { name = "Isa", realm = "Mock Realm", side = "a", profs = {}, bags = {}, bank = {}, money = 500 * 10000 }
  MOCK.money = 1
  local rt = ns.plans.calculate(197, 200, 120)
  local rows = G.rows(rt, 120)
  check(G.gold.need > 0, "the trips cost nothing")
  eq(G.gold.short, G.gold.need - 1, "short all but 1c")
  local goldRow, askRow, head
  for _, r in ipairs(rows) do
    if r.gold and not goldRow then goldRow = r end
    if r.goldAsk then askRow = r end
    if r.tripHead and not head then head = r end
  end
  check(goldRow and not goldRow.done and goldRow.right:find("short", 1, true), "the Prep gold row: " .. tostring(goldRow and goldRow.text))
  check(goldRow.text:find("Gold for the trips", 1, true) and goldRow.text:find("you carry", 1, true), "its text: " .. goldRow.text)
  check(askRow and askRow.label:find("^Log on to Isa and mail %d+g") and askRow.label:find("to Tester", 1, true), "ask: " .. tostring(askRow and askRow.label))
  eq(G.gold.ask.n % 1000, 0, "asked in whole 10s")
  check(G.gold.ask.n >= G.gold.short, "asked at least what is short")
  local e = EverlookCraftDB.asks["Player-1-Tester"]
  check(e and e.chars.Isa and e.chars.Isa.money == G.gold.ask.n, "in Isa's asks: " .. tostring(e and e.chars.Isa and e.chars.Isa.money))
  check(head.right:find("Not packed", 1, true), "trip 1 packed without its gold")
  -- on Isa: the list asks for the gold first
  MOCK.units.player.name = "Isa"
  local ask = ns.asks.forMe()[1]
  check(ask and ask.moneyLeft == G.gold.ask.n, "Isa's list has the gold")
  check(ns.asks.summary(ask):find("g", 1, true), "the toast says the gold: " .. ns.asks.summary(ask))
  MOCK.units.player.name = "Tester"
  EverlookCraftDB.chars["Player-1-Isa"] = nil
  -- enough gold: ticked, nothing asked
  MOCK.money = keepMoney
  rows = G.rows(rt, 120)
  for _, r in ipairs(rows) do if r.gold then check(r.done, "gold ticked with enough") break end end
  eq(G.gold.ask, nil, "nothing asked with enough")
  local e2 = EverlookCraftDB.asks["Player-1-Tester"]
  check(not (e2 and e2.chars.Isa and e2.chars.Isa.money), "the gold ask goes")
  -- T.stall: the first step you can't pay for
  local A = { spell = 1, creates = 0, mats = { { 900, 1 } } }
  local B = { spell = 2, name = "Fancy Pants", creates = 0, mats = { { 900, 1 } } }
  local t = { steps = { { i = 1, r = A, n = 2, from = 10, to = 20 }, { i = 2, r = B, n = 2, from = 20, to = 30 } }, make = {}, makeLater = {} }
  local bags = function() return 10 end
  local mats = function(r) return r.mats end
  eq(Tr.stall(t, bags, mats, function() return 1 end, { gold = 500, spend = { { kind = "learn", i = 2, cost = 100, r = B } } }), nil, "paid")
  local stop = Tr.stall(t, bags, mats, function() return 1 end, { gold = 50, spend = { { kind = "vendor", cost = 9999 }, { kind = "learn", i = 2, cost = 100, r = B } } })
  check(stop and stop.money and stop.at == 20 and stop.short == 50 and stop.what.r == B, "stall: " .. tostring(stop and stop.at))
  -- the guide's stall line says it
  me.bags, me.bank = keepBags, keepBank
  EverlookCraftDB.asks = nil
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("room to craft: free slots kept for the largest batch a step makes, cleared out every so many crafts at a vendor", function()
  local Tr = ns.trips
  local PANTS, CLOTH = 90101, 90102
  local pants = { spell = 901, name = "Pants", creates = PANTS, yield = 1, learn = 10, trained = true, mats = { { CLOTH, 1 } }, tier = {} }
  local function build(n, free)
    return Tr.build({ skill = 197, steps = { { spell = 901, from = 10, to = 20, n = n, n90 = n } }, trainings = {} }, {
      skillNow = 10, free = free, stack = function(id) return id == PANTS and 1 or 20 end,
      recipe = function() return pants end, knows = function() return true end,
      matsOf = function(r) return r.mats end, makerOf = function() return nil end,
      have = function() return { bags = 0, bank = 0, mail = 0, byChar = {} } end,
      crafts = function(st) return st.n end, chance = function() return 1 end,
    })
  end
  -- 30 pants, one a slot: 12 slots kept, cleared every 12
  local t = build(30, 40)[1]
  eq(t.matSlots, 2, "30 cloth")
  eq(t.outRoom, Tr.OUT_CAP, "room for 12 pants")
  eq(t.slots, 2 + Tr.OUT_CAP, "materials + output room")
  eq(t.outs[1].slots, 30, "the batch")
  eq(t.outs[1].every, 12, "cleared every 12 crafts")
  -- 8 pants fit: kept for all of them, cleared after the step
  t = build(8, 40)[1]
  eq(t.outRoom, 8, "room for 8")
  eq(t.outs[1].every, nil, "after the step")
  -- in the guide: each step says where its products go, with the vendor nearest the trainer
  local G = ns.guide
  local keepFree = ns.stock.freeSlots
  ns.stock.freeSlots = function() return 60 end
  local rt = ns.plans.calculate(197, 200, 120)
  local out, tripTrainer
  for _, r in ipairs(G.rows(rt, 120)) do
    if r.tripHead and not tripTrainer then tripTrainer = r.trip.trainer end
    if r.out and not out then out = r end
  end
  check(out, "no row for a step's products")
  check(out.text:find("Sell", 1, true), "sold: " .. out.text)
  check(out.tip.lines[1]:find("^vendor .*, AH .*, disenchant "), "hover: " .. tostring(out.tip.lines[1]))
  if out.npcs then
    local v, tr = ns.DATA.npcs[out.npcs[1]], ns.DATA.npcs[tripTrainer]
    eq(v[3], tr[3], "the vendor in the trainer's zone")
  end
  local bringHead
  for _, r in ipairs(G.rows(rt, 120)) do if r.kind == "head" and r.text == "Bring" then bringHead = r break end end
  check(bringHead and bringHead.right:find("^%d+ %+ %d+ / 60 slots"), "Bring counts materials + output room: " .. tostring(bringHead and bringHead.right))
  ns.stock.freeSlots = keepFree
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("disenchant instead of selling: only with an enchanter who has the skill and a clear margin", function()
  local Tr, G, D = ns.trips, ns.guide, ns.disenchant
  local v = { vendor = 1200, ah = 1500, de = 2400, skill = 150 }
  eq(Tr.outlet(v, {}).how, "sell", "no enchanter")
  eq(Tr.outlet(v, { { name = "Mirelle", skill = 100 } }).how, "sell", "skill too low")
  local o = Tr.outlet(v, { { name = "Mirelle", skill = 225 } })
  eq(o.how, "de", "able enchanter, clear margin")
  eq(o.who.name, "Mirelle", "who")
  eq(o.value, 2400 - Tr.POSTAGE, "postage off")
  eq(Tr.outlet({ vendor = 1200, ah = 1500, de = 1600, skill = 150 }, { { name = "Mirelle", skill = 225 } }).how, "sell", "no clear margin")
  eq(Tr.outlet(v, { { name = "Mirelle", skill = 300 }, { name = "Tester", skill = 150, me = true } }).who.name, "Tester", "yourself first")
  eq(Tr.outlet({ vendor = 1200, de = 2400 }, { { name = "Mirelle", skill = 300 } }).how, "sell", "skill unknown: not suggested")
  -- the odds: skill by item level, the estimate from material prices
  eq(D.skillFor(18), 1, "level 18"); eq(D.skillFor(33), 75, "level 33"); eq(D.skillFor(48), 150, "level 48")
  local keepGII, keepAH = GetItemInfo, ns.prices.ah
  GetItemInfo = function(id) if id == 90201 then return "Green Pants", nil, 2, 18, 0, "Armor", "Cloth", 1, "", 0, 300, 4 end end
  ns.prices.ah = function(id) if id == 10939 then return 900 elseif id == 10940 then return 100 elseif id == 10978 then return 400 end end
  -- armor 16-20: 10% 1 and 10% 2 greater magic (900), 37.5% 2 and 37.5% 3 dust (100), 5% a shard (400)
  eq(D.estimate(90201), math.floor(0.1 * 900 + 0.2 * 900 + 0.75 * 100 + 1.125 * 100 + 0.05 * 400 + 0.5), "the estimate")
  GetItemInfo, ns.prices.ah = keepGII, keepAH
  -- in the guide: a step's products to Mirelle when she can and it pays
  EverlookCraftDB.chars["Player-1-Mirelle"] = { name = "Mirelle", realm = "Mock Realm", side = "a", bags = {}, bank = {}, profs = { [333] = { rank = 225, max = 300 } } }
  local keepValues = D.values
  D.values = function() return { vendor = 100, ah = 150, de = 5000, deFrom = "estimate", skill = 50 } end
  local rt = ns.plans.calculate(197, 200, 120)
  local out
  for _, r in ipairs(G.rows(rt, 120)) do if r.out and not out then out = r end end
  check(out and out.text:find("Disenchant", 1, true) and out.text:find("mail to Mirelle (enchanter, 225)", 1, true), "de row: " .. tostring(out and out.text))
  check(out.tip.lines[1]:find("disenchant ~", 1, true), "hover: " .. tostring(out.tip.lines[1]))
  -- no enchanter: sold
  EverlookCraftDB.chars["Player-1-Mirelle"] = nil
  out = nil
  for _, r in ipairs(G.rows(rt, 120)) do if r.out and not out then out = r end end
  check(out and out.text:find("Sell", 1, true), "without an enchanter: " .. tostring(out and out.text))
  D.values = keepValues
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("bags too small: one trip all the same, a warning with the slots short, what to bank, and what to leave with an alt", function()
  local G, St, Tr = ns.guide, ns.stock, ns.trips
  local me = ns.me()
  local keepBags, keepBank, keepFree = me.bags, me.bank, St.freeSlots
  local HEARTH = 6948
  me.bags, me.bank = { [HEARTH] = 1 }, {}
  St.freeSlots = function() return 12 end
  EverlookCraftDB.chars["Player-1-Isa"] = { name = "Isa", realm = "Mock Realm", side = "a", profs = {}, bags = {}, bank = {} }
  local rt = ns.plans.calculate(197, 200, 120)
  local trips = G.trips(rt, 120)
  local t = trips[1]
  check(t.over and t.over > 0, "trip 1 fits 10 slots")
  eq(t.over, t.slots - t.room, "the slots short")
  local warn, bank, carry, head
  for _, r in ipairs(G.rows(rt, 120)) do
    if r.tripHead and not head then head = r end
    if r.bagsShort and not warn then warn = r end
    if r.bankThese and not bank then bank = r end
    if r.carryLater and not carry then carry = r end
  end
  check(warn and warn.text == ("Short on bag room: this trip needs %d slots, you have %d free"):format(t.slots + Tr.SPARE, t.room + Tr.SPARE), "warning: " .. tostring(warn and warn.text))
  check(bank and bank.text:find((ns.itemInfo(HEARTH)), 1, true), "bank what the trip doesn't use: " .. tostring(bank and bank.text))
  local plan = Tr.carryLater(t, ns.matsOf, St.stackSize, t.over)
  if #plan > 0 then
    check(carry and carry.text:find("Or carry part later:", 1, true) and carry.text:find("to Isa now", 1, true), "carry later: " .. tostring(carry and carry.text))
    for _, p in ipairs(plan) do check(p.at > t.from, "left with the alt but needed at the start") end
  end
  check(head.right:find("Not packed", 1, true), "the short room counts as missing")
  EverlookCraftDB.chars["Player-1-Isa"] = nil
  me.bags, me.bank, St.freeSlots = keepBags, keepBank, keepFree
  EverlookCraftDB.asks = nil
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("crafting time: casts from the data, your own measured casts first; shown per step, trip and card; breaks close choices", function()
  local Pl, G, P = ns.plans, ns.guide, ns.planner
  local CLOAK = 3861 -- Long Silken Cloak: 45 s in the client's data
  EverlookCraftDB.castTimes = nil
  eq(Pl.castTime(CLOAK), 45, "the data")
  eq(select(2, Pl.castTime(CLOAK)), "data", "from the data")
  -- measured: the cast bar's 36.5 s
  MOCK.Fire("UNIT_SPELLCAST_START", "player", "cast-1", CLOAK)
  local t0 = GetTime()
  local keepGT = GetTime
  GetTime = function() return t0 + 36.5 end
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", CLOAK)
  GetTime = keepGT
  eq(Pl.castTime(CLOAK), 36.5, "measured")
  eq(select(2, Pl.castTime(CLOAK)), "measured", "yours first")
  Pl.noteCast(CLOAK, 38.5)
  eq(Pl.castTime(CLOAK), 37.5, "the average")
  eq(Pl.timeText(10 * 36.5), "~6 min", "ten cloaks"); eq(Pl.timeText(40), "~40 s", "seconds"); eq(Pl.timeText(4800), "~1 h 20 min", "hours")
  -- the planner: two recipes at the same price, the faster one with "value my time"; a big gold gap still wins
  local fx = {
    R({ spell = 61, name = "Slow", creates = 0, learn = 1, yellow = 50, green = 60, gray = 70, mats = { { 10, 1 } } }),
    R({ spell = 62, name = "Fast", creates = 0, learn = 1, yellow = 50, green = 60, gray = 70, mats = { { 11, 1 } } }),
  }
  local secs = { [61] = 60, [62] = 5 }
  local function first(pr, tc)
    return P.plan(fx, { from = 1, to = 40, side = "a", known = {}, oneTime = false, price = function(id) return pr[id] end, timeCost = tc }).steps[1].r.name
  end
  local perSec = 10000 / 600 -- 1g per 10 min
  local tc = function(r) return secs[r.spell] * perSec end
  eq(first({ [10] = 100, [11] = 105 }), "Slow", "without it: the cheaper one")
  eq(first({ [10] = 100, [11] = 105 }, tc), "Fast", "5c dearer, 55 s faster")
  eq(first({ [10] = 100, [11] = 5000 }, tc), "Slow", "49s dearer: gold wins")
  EverlookCraftDB.settings.timeGold = 0
  eq(Pl.timeCost(), nil, "0: off")
  EverlookCraftDB.settings.timeGold = 1
  check(math.abs(Pl.timeCost()({ spell = CLOAK }) - 37.5 * perSec) < 1e-6, "1g per 10 min")
  -- the guide: the step, the trip heading, the card
  local rt = Pl.calculate(197, 200, 120)
  local head, step
  for _, r in ipairs(G.rows(rt, 120)) do
    if r.tripHead and not head then head = r end
  end
  check(head.text:find("~%d+ [a-z]+$"), "trip heading: " .. head.text)
  check(head.trip.secs and head.trip.secs > 0, "the trip's time")
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 80; G.render()
  for i, v in ipairs(G.view) do if v.kind == "step" and not v.done and not step then step = EverlookCraftGuide.rows[i].right:GetText() end end
  check(step and step:find("craft ~%d+x") and step:find("~%d+ [a-z]+$"), "step: " .. tostring(step))
  local card = EverlookCraftGuide.card.left:GetText()
  check(card:find("left", 1, true), "card: " .. tostring(card))
  ns.settings().guideRows = nil
  EverlookCraftGuide:Hide()
  EverlookCraftDB.castTimes = nil
  EverlookCraftChar.routes[197] = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

local function plainOf(t) return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- counts every route worked out while fn runs: marks and the view must never plan again
local function countPlans(fn)
  local Pl = ns.plans
  local calc, async, n = Pl.calculate, Pl.calculateAsync, 0
  Pl.calculate = function(...) n = n + 1; return calc(...) end
  Pl.calculateAsync = function(...) n = n + 1; return async(...) end
  local ok, err = pcall(fn)
  Pl.calculate, Pl.calculateAsync = calc, async
  assert(ok, err)
  return n
end

step("right-click a step opens a menu (Show recipe, Find another recipe) and never marks it done", function()
  local G, Pl, UI = ns.guide, ns.plans, LibStub("EverlookUI-1")
  local rt = Pl.calculate(197, 200, 120)
  check(rt, "no route")
  G.openSteps = true
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 200; G.render()
  EverlookCraftChar.done[197] = {}
  local skillNow = Pl.skillNow(197)
  local ci = Pl.currentStep(rt, skillNow)
  local rec = Pl.recipe(197, rt.steps[ci].spell)
  local at2
  for i, v in ipairs(G.view) do if v.kind == "step" and v.i == ci then at2 = i end end
  check(at2, "the current step isn't in the list")
  local shown, skipped
  local select, skip = G.select, Pl.skip
  G.select = function(st) shown = st end
  Pl.skip = function(skill, spell, on) skipped = spell return Pl.saved(skill) end
  local plans = countPlans(function()
    local r = EverlookCraftGuide.rows[at2]
    r:GetScript("OnClick")(r, "RightButton")
    check(not EverlookCraftChar.done[197][ci], "right-click marked the step done")
    eq(Pl.currentStep(rt, skillNow), ci, "the step stopped being current")
    check(G.view[1].undo == nil, "an Undo line after a right-click")
    check(UI.IsPopupShown(), "no menu")
    local popup = UI.PopupFrames()
    local texts = {}
    for _, b in ipairs(popup.buttons) do if b:IsShown() then texts[#texts + 1] = b.text:GetText() end end
    eq(table.concat(texts, "|"), rec.name .. "|Show recipe|Find another recipe for this step|Never suggest this recipe", "the menu")
    popup.buttons[2]:GetScript("OnClick")(popup.buttons[2])
    check(shown == rt.steps[ci], "Show recipe didn't show the step's recipe")
    check(not UI.IsPopupShown(), "the menu stays open")
    r:GetScript("OnClick")(r, "RightButton")
    popup.buttons[3]:GetScript("OnClick")(popup.buttons[3])
    eq(skipped, rt.steps[ci].spell, "Find another recipe didn't leave this recipe out")
  end)
  G.select, Pl.skip = select, skip
  eq(plans, 0, "the menu planned a route")
  check(not EverlookCraftChar.done[197][ci], "marked done")
  eq(plainOf(EverlookCraftGuide.hint:GetText()), "Right-click a step: other recipe / show recipe", "the hint")
  ns.settings().guideRows = nil; G.openSteps = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("a step is done only by skill: it ticks once your skill passes its end, even when you made something else", function()
  local G, Pl = ns.guide, ns.plans
  local rt = Pl.calculate(197, 200, 120)
  EverlookCraftChar.done[197] = {}
  G.openSteps = true
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 200
  local prof = ns.scan.mine(197)
  local keep = prof.rank
  local ci = Pl.currentStep(rt, prof.rank)
  -- skill-ups from another recipe: the skill passes the step's end
  prof.rank = rt.steps[ci].to
  ns.onSkills()
  check(Pl.currentStep(rt, prof.rank) ~= ci, "the step is still current past its end")
  local row
  for _, v in ipairs(G.view) do if v.kind == "step" and v.i == ci then row = v end end
  check(not row or row.done, "the step isn't done past its end")
  check(not EverlookCraftChar.done[197][ci], "a mark was saved")
  prof.rank = keep
  ns.onSkills()
  eq(Pl.currentStep(rt, prof.rank), ci, "back below its end, the step is current again")
  ns.settings().guideRows = nil; G.openSteps = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("marks saved before v0.27.2 on steps your skill hasn't passed are cleared at load, with one line once", function()
  local G, Pl = ns.guide, ns.plans
  local rt = Pl.calculate(197, 200, 120)
  check(#rt.steps >= 3, "a route of three steps at least")
  local prof = ns.scan.mine(197)
  local keep = prof.rank
  prof.rank = rt.steps[1].to -- step 1 passed, 2 and 3 not
  EverlookCraftChar.done[197] = { [1] = true, [2] = true, [3] = true, [99] = true }
  local said = {}
  local print = ns.print
  ns.print = function(m) said[#said + 1] = m end
  G.reopened = nil
  ns.onSkills() -- as at login
  check(EverlookCraftChar.done[197][1], "the mark on a passed step went")
  check(not EverlookCraftChar.done[197][2] and not EverlookCraftChar.done[197][3] and not EverlookCraftChar.done[197][99], "a mark ahead of your skill stayed")
  eq(Pl.currentStep(rt, prof.rank), 2, "step 2 is open again")
  eq(table.concat(said, "|"), "Steps you had marked done are open again", "the note")
  -- once: a later skill change or an earlier route coming back with its marks says nothing more
  EverlookCraftChar.done[197][2] = true
  ns.onRoute(197)
  check(not EverlookCraftChar.done[197][2], "an earlier route's mark ahead of your skill stayed")
  eq(#said, 1, "the note twice")
  ns.onSkills()
  eq(#said, 1, "the note twice")
  -- nothing to clear: no note
  G.reopened = nil
  ns.onSkills()
  eq(#said, 1, "a note with nothing cleared")
  ns.print = print
  prof.rank = keep
  EverlookCraftChar.done[197] = {}
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("Done steps at the bottom, folded: every step marked done, each with Not done; only the marks change", function()
  local G, Pl = ns.guide, ns.plans
  local rt = Pl.calculate(197, 200, 120)
  check(#rt.steps >= 3, "a route of three steps at least")
  G.openSteps = true; G.doneOpen = nil
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 400
  local plans = countPlans(function()
    G.markDone(197, 1, true); G.markDone(197, 2, true); G.markDone(197, 3, true)
    local head
    for _, v in ipairs(G.view) do if v.toggle == "doneSteps" then head = v end end
    check(head, "no Done steps heading")
    eq(head.text, "+ Done steps (3)", "folded, with the count")
    for _, v in ipairs(G.view) do check(not v.doneStep, "folded, yet its rows show") end
    -- unfold: one row each, "Not done" on the right
    local hi
    for i, v in ipairs(G.view) do if v == head then hi = i end end
    EverlookCraftGuide.rows[hi]:GetScript("OnClick")(EverlookCraftGuide.rows[hi], "LeftButton")
    local marked = {}
    for i, v in ipairs(G.view) do
      if v.doneStep then
        marked[#marked + 1] = v.doneStep
        eq(plainOf(EverlookCraftGuide.rows[i].right:GetText()), "Not done", "Not done on the row")
        local r = Pl.recipe(197, rt.steps[v.doneStep].spell)
        check(plainOf(EverlookCraftGuide.rows[i].name:GetText()):find(r.name, 1, true), "the row names the step")
      end
    end
    eq(table.concat(marked, ","), "1,2,3", "every marked step, in route order")
    -- Not done on step 2
    for i, v in ipairs(G.view) do
      if v.doneStep == 2 then EverlookCraftGuide.rows[i]:GetScript("OnClick")(EverlookCraftGuide.rows[i], "LeftButton") break end
    end
    check(not EverlookCraftChar.done[197][2] and EverlookCraftChar.done[197][1] and EverlookCraftChar.done[197][3], "Not done changed the wrong marks")
    for _, v in ipairs(G.view) do if v.toggle == "doneSteps" then head = v end end
    eq(head.text, "- Done steps (2)", "two left")
    G.markDone(197, 1, false); G.markDone(197, 3, false)
    for _, v in ipairs(G.view) do check(v.toggle ~= "doneSteps", "the section stays with no step marked") end
  end)
  eq(plans, 0, "marks planned a route")
  check(Pl.saved(197) == rt, "the route changed")
  ns.settings().guideRows = nil; G.openSteps = nil; G.doneOpen = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("Back / Forward in the card step through the route: step n of m, the buttons act on it, and Back to where you are", function()
  local G, Pl = ns.guide, ns.plans
  local rt = Pl.calculate(197, 200, 120)
  ns.guide.open(197); G.render()
  local card = EverlookCraftGuide.card
  local skillNow = Pl.skillNow(197)
  local ci = Pl.currentStep(rt, skillNow)
  check(ci and #rt.steps >= 2, "a current step and another")
  local function nameOf(i) return Pl.recipe(197, rt.steps[i].spell).name end
  eq(card.name:GetText(), nameOf(ci), "the card on the current step")
  check(not card.home:IsShown(), "Back to where you are on the current step")
  -- the step bar above the card: Previous step / Step n of m, You are here / Next step, both always shown
  local bar = EverlookCraftGuide.steps
  check(bar:IsShown() and card.prev:GetParent() == bar and card.next:GetParent() == bar and card.home:GetParent() == bar, "not in the step bar")
  check(select(5, card:GetPoint()) < select(5, bar:GetPoint()), "the step bar isn't above the card")
  eq(plainOf(card.prev.label:GetText()), "< Previous step", "Previous label")
  eq(plainOf(card.next.label:GetText()), "Next step >", "Next label")
  eq(bar.where:GetText(), ("Step %d of %d"):format(ci, #rt.steps), "Step n of m")
  check(bar.here:IsShown() and bar.here:GetText() == "You are here", "You are here")
  local plans = countPlans(function()
    local dir = ci < #rt.steps and 1 or -1
    local btn = dir == 1 and card.next or card.prev
    btn:GetScript("OnClick")(btn, "LeftButton")
    local vi = ci + dir
    eq(card.name:GetText(), nameOf(vi), "stepped to the next step")
    check(plainOf(card.info:GetText()):find(("^step %d of %d"):format(vi, #rt.steps)), "says which step: " .. plainOf(card.info:GetText()))
    check(card.home:IsShown() and plainOf(card.home.label:GetText()):find("^Back"), "no way back")
    check(not bar.here:IsShown(), "You are here on another step")
    eq(bar.where:GetText(), ("Step %d of %d"):format(vi, #rt.steps), "Step n of m on another step")
    eq(select(1, G.currentStep()), vi, "the card's buttons act on the step shown")
    -- and the other way: back on the step you are on, the card follows your skill again
    local back = dir == 1 and card.prev or card.next
    back:GetScript("OnClick")(back, "LeftButton")
    eq(card.name:GetText(), nameOf(ci), "back on the current step")
    check(G.viewStep == nil and not card.home:IsShown(), "still browsing on the current step")
    -- two away, then Back to where you are
    btn:GetScript("OnClick")(btn, "LeftButton")
    card.home:GetScript("OnClick")(card.home, "LeftButton")
    eq(card.name:GetText(), nameOf(ci), "Back to where you are")
    eq(select(1, G.currentStep()), ci, "the buttons on the current step again")
    -- the ends: Back stops at step 1
    for _ = 1, #rt.steps + 2 do card.prev:GetScript("OnClick")(card.prev, "LeftButton") end
    eq(G.viewStep or ci, 1, "Back stops at the first step")
    check(not card.prev.__enabled, "Back enabled on step 1")
    check(card.prev:IsShown() and card.next:IsShown() and card.next.__enabled, "both buttons on step 1, Next usable")
    for _ = 1, #rt.steps + 2 do card.next:GetScript("OnClick")(card.next, "LeftButton") end
    check(not card.next.__enabled and card.prev.__enabled and card.next:IsShown(), "Next at the last step")
    eq(card.next.tipBody, "This is the last step of the route.", "Next's tooltip at the end")
    card.home:GetScript("OnClick")(card.home, "LeftButton")
  end)
  eq(plans, 0, "the view planned a route")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("New route from your skill now asks in the card first; Keep changes nothing; Replace keeps the old route under Earlier routes with its marks", function()
  local G, Pl = ns.guide, ns.plans
  local rt = Pl.calculate(197, 200, 120)
  EverlookCraftChar.done[197] = { [1] = true }
  ns.guide.open(197); G.render()
  local f = EverlookCraftGuide
  check(plainOf(f.reset.label:GetText()):find("^New route"), "label: " .. plainOf(f.reset.label:GetText()))
  local plans = countPlans(function()
    f.reset:GetScript("OnClick")(f.reset, "LeftButton")
    check(f.card.replace:IsShown() and f.card.keep:IsShown(), "no Replace / Keep in the card")
    check(plainOf(f.card.left:GetText()):find("^Replace your route%?"), "question: " .. plainOf(f.card.left:GetText()))
    check(not f.card.go:IsShown(), "Craft shows under the question")
    f.card.keep:GetScript("OnClick")(f.card.keep, "LeftButton")
    check(not f.card.replace:IsShown() and f.card.go:IsShown(), "Keep left the question")
  end)
  eq(plans, 0, "asking planned a route")
  check(Pl.saved(197) == rt and EverlookCraftChar.done[197][1], "Keep changed the route or its marks")
  -- Replace: the same target, the old route (and its marks) under Earlier routes
  local to
  local async = Pl.calculateAsync
  Pl.calculateAsync = function(skill, t, ...) to = t; return async(skill, t, ...) end
  f.reset:GetScript("OnClick")(f.reset, "LeftButton")
  f.card.replace:GetScript("OnClick")(f.card.replace, "LeftButton")
  Pl.calculateAsync = async
  eq(to, rt.to, "the new route's target")
  Pl.wait()
  check(Pl.saved(197) ~= rt, "no new route")
  local kept
  for _, h in ipairs(Pl.history()) do if h.route == rt then kept = h end end
  check(kept and kept.done and kept.done[1], "the old route isn't under Earlier routes with its marks")
  -- a mark comes back with its route when your skill has passed that step (one ahead of it is cleared: done is by skill)
  local prof = ns.scan.mine(197)
  local keepRank = prof.rank
  prof.rank = rt.steps[1].to
  Pl.useAgain(kept)
  prof.rank = keepRank
  check(Pl.saved(197) == rt and EverlookCraftChar.done[197][1], "Use again lost the marks")
  EverlookCraftGuide:Hide()
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("have / need everywhere: a Prep row counts like the Bring row, then what to do (36 / 39, buy 3 (3s for 3))", function()
  local G, Pl = ns.guide, ns.plans
  local me = ns.me()
  local keepBags, keepBank = me.bags, me.bank
  me.bags, me.bank = {}, {}
  local rt = Pl.calculate(197, 200, 120)
  -- an item the prep buys at the auction house
  local x
  for _, r in ipairs(G.rows(rt, 120)) do if r.prep and r.kind == "item" and r.need >= 6 then x = r break end end
  check(x, "no AH item in the prep")
  -- priced at the auction house: 1s each
  local unit = ns.prices.unit
  ns.prices.unit = function(id, ...) if id == x.id then return 100, "ah", "auction house" end return unit(id, ...) end
  eq(x.have, 0, "nothing in the bags yet")
  -- in the bags: all but 3
  me.bags[x.id] = x.need - 3
  G.openSteps = true
  ns.guide.open(197); G.offset = 0; ns.settings().guideRows = 400; G.render()
  local prepRow, bringRow
  for i, v in ipairs(G.view) do
    if v.prep and v.id == x.id then prepRow = { v = v, r = EverlookCraftGuide.rows[i] } end
    if v.mode == "bring" and v.id == x.id and not bringRow then bringRow = { v = v, r = EverlookCraftGuide.rows[i] } end
  end
  check(prepRow, "the prep row went")
  eq(prepRow.v.need, x.need, "the same need")
  eq(prepRow.v.have, x.need - 3, "have: what you own of it")
  eq(plainOf(prepRow.r.right:GetText()), ("%d / %d"):format(x.need - 3, x.need), "have / need on the right")
  local cost = plainOf(ns.money(300))
  check(plainOf(prepRow.r.name:GetText()):find(("buy 3 at the AH (%s for 3)"):format(cost), 1, true) or plainOf(prepRow.r.name:GetText()):find(("buy 3 (%s for 3)"):format(cost), 1, true),
    "what to do: " .. plainOf(prepRow.r.name:GetText()))
  -- the Bring row: have / need the same way (what is in your bags of what the trip brings)
  check(bringRow, "no Bring row")
  local b = bringRow.v
  eq(b.have, math.min(b.need, x.need - 3), "Bring counts the bags")
  local right = plainOf(bringRow.r.right:GetText())
  check(right == "in bags" or right == ("%d / %d"):format(b.have, b.need), "Bring: " .. right)
  -- no x / y in the guide that is not have / need: a row that is made says how many to make
  for i, v in ipairs(G.view) do
    if v.kind == "item" and v.mode == "make" and (v.first or v.later) then
      check(plainOf(EverlookCraftGuide.rows[i].right:GetText()):find("^make %d+$"), "a Make row: " .. plainOf(EverlookCraftGuide.rows[i].right:GetText()))
    end
    if v.kind == "item" and v.mode ~= "mail" and v.mode ~= "bring" and not (v.mode == "make" and (v.first or v.later)) then
      local t = plainOf(EverlookCraftGuide.rows[i].right:GetText())
      local h, n = t:match("^(%d+) / (%d+)")
      if h then check(tonumber(h) == math.min(v.have, v.need) and tonumber(n) == v.need, "not have / need: " .. t) end
    end
  end
  me.bags, me.bank = keepBags, keepBank
  ns.prices.unit = unit
  ns.settings().guideRows = nil; G.openSteps = nil
  EverlookCraftGuide:Hide()
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("prep row wording: 36 / 39 of Elixir of Wisdom, buy 3 (3s for 3)", function()
  local G = ns.guide
  ns.guide.open(197)
  local f = EverlookCraftGuide
  local r = f.rows[1]
  local id = 3383 -- Elixir of Wisdom
  local row = { kind = "item", mode = "ah", id = id, need = 39, have = 36, short = 3, prep = true, price = 100, e = { id = id, price = 100 } }
  -- paint the row as the guide does
  G.view = { row }
  local rows = G.rows
  G.rows = function() return { row } end
  G.offset = 0; G.render()
  G.rows = rows
  eq(plainOf(f.rows[1].right:GetText()), "36 / 39", "have / need")
  local name = plainOf(f.rows[1].name:GetText())
  check(name:find("buy 3 at the AH (3s for 3)", 1, true) or name:find("buy 3 (3s for 3)", 1, true), "name: " .. name)
  f:Hide()
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("merchant: a recipe this character knows is faded to half with a tick; one it doesn't is left as it is", function()
  local Ln = ns.learned
  local known, unknown
  for _, r in ipairs(ns.recipes(197)) do
    if r.item and r.item ~= 0 and Ln.recipeOfItem(r.item) == r then
      if not known then known = r elseif not unknown then unknown = r break end
    end
  end
  check(known and unknown, "two tailoring recipe items")
  local p = ns.scan.mine(197)
  local keepKnown = p.known
  p.known = { [known.spell] = true }
  local keepId, keepMF, keepPer = GetMerchantItemID, MerchantFrame, MERCHANT_ITEMS_PER_PAGE
  MerchantFrame = CreateFrame("Frame", "MerchantFrame", UIParent)
  MerchantFrame.page, MERCHANT_ITEMS_PER_PAGE = 1, 2
  MerchantFrame:Show()
  for i = 1, 2 do
    local c = CreateFrame("Frame", "MerchantItem" .. i, MerchantFrame)
    CreateFrame("Button", "MerchantItem" .. i .. "ItemButton", c)
  end
  GetMerchantItemID = function(i) return i == 1 and known.item or unknown.item end
  Ln.paint()
  eq(MerchantItem1:GetAlpha(), 0.45, "the known one is faded")
  eq(MerchantItem2:GetAlpha(), 1, "the other is not")
  p.known = {}
  Ln.paint()
  eq(MerchantItem1:GetAlpha(), 1, "not known any more: back to full")
  p.known = keepKnown
  MerchantFrame:Hide()
  GetMerchantItemID, MerchantFrame, MERCHANT_ITEMS_PER_PAGE = keepId, keepMF, keepPer
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("how to learn: a reputation vendor sells to both sides, and its standing is the one the game asks (Honored for +15 Agility)", function()
  local B = ns.browser
  local r = ns.recipeBySpell(23800) -- Enchant Weapon - Agility, Meilosh, Timbermaw Hold Honored
  check(r, "the recipe")
  local text = {}
  for _, l in ipairs(B.learnLines(r, "a")) do text[#text + 1] = tostring(l.text or l[1] or "") end
  local all = table.concat(text, " | ")
  check(all:find("Timbermaw Hold: Honored", 1, true), "standing: " .. all)
  check(not all:find("other faction", 1, true), "not the other faction's: " .. all)
  check(all:find("to both factions", 1, true), "both factions: " .. all)
  local r2 = ns.recipeBySpell(27837) -- Enchant 2H Weapon - Agility, Friendly
  local t2 = {}
  for _, l in ipairs(B.learnLines(r2, "h")) do t2[#t2 + 1] = tostring(l.text or l[1] or "") end
  check(table.concat(t2, " | "):find("Timbermaw Hold: Friendly", 1, true), "2H: " .. table.concat(t2, " | "))
end)

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
