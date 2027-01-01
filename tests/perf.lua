-- Offline timing of what runs on one completed craft, with the guide open: a route with its trips, about 70 items in
-- the bags and EverlookDB Inventory holding 10 characters. Each handler the game fires on a craft and the timers they
-- start, with the guide's redraws and Inventory's count calls counted. Budget: 2 ms of our work per craft.
local ROOT = ...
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
UnitLevel = function() return 30 end
MOCK.money = 1000 * 10000
GetMoney = function() return MOCK.money end
Settings = { RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end, RegisterAddOnCategory = function() end }
MOCK.skills = { { "Professions", true }, { "Tailoring", false, 140, 150 } }
GetNumSkillLines = function() return #MOCK.skills end
GetSkillLineInfo = function(i) local s = MOCK.skills[i]; if s then return s[1], s[2], nil, s[3], nil, nil, s[4] end end
GetRealmName = function() return "Mock Realm" end
IsShiftKeyDown = IsShiftKeyDown or function() return false end
IsMouseButtonDown = IsMouseButtonDown or function() return false end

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


local clock = os.clock
debugprofilestop = debugprofilestop or function() return clock() * 1000 end

-- timers in time order, with the game's clock moving to each (the mock runs them all at once, in no order)
local now, queue = 100, {}
GetTime = function() return now end
C_Timer.After = function(d, fn) queue[#queue + 1] = { at = now + (tonumber(d) or 0), fn = fn, n = #queue } end
local function flush()
  for _ = 1, 500 do
    if #queue == 0 then return end
    table.sort(queue, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
    local t = table.remove(queue, 1)
    now = math.max(now, t.at)
    t.fn()
  end
end

local listeners = {}
local CHARS = {}
for i = 1, 10 do CHARS[i] = { name = i == 1 and "Tester" or ("Alt" .. i), me = i == 1, here = true, other = i > 6, account = i > 6 and "B" or nil } end
local holdings = {}
local counts = 0
local function invCount(id)
  counts = counts + 1
  local h = holdings[id]
  local out = { chars = {} }
  for i, c in ipairs(CHARS) do
    local n = h and h[i] or 0
    out.chars[i] = { name = c.name, me = c.me, here = c.here, other = c.other, account = c.account,
      bags = c.me and n or 0, bank = c.me and 0 or n, reagents = 0, mail = 0, incoming = 0, ah = 0, equipped = 0 }
  end
  return out
end

step("loads", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  flush()
end)

local report = {}
step("one craft: the time of each handler and the guide's redraws", function()
  local S = ns.settings()
  S.useAuctions = false
  ns.stock.freeSlots = function() return 60 end
  local rt = ns.plans.calculate(197, 225)
  check(rt, "no route")
  local ids, seen = {}, {}
  for _, st in ipairs(rt.steps) do
    local r = ns.plans.recipe(197, st.spell)
    for _, m in ipairs(r and ns.matsOf(r) or {}) do if not seen[m[1]] then seen[m[1]] = true; ids[#ids + 1] = m[1] end end
  end
  for id in pairs(ns.DATA.items) do if #ids >= 70 then break end if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
  for k, id in ipairs(ids) do holdings[id] = { 20, k % 3 == 0 and 40 or 0, 0, k % 5 == 0 and 12 or 0, 0, 0, k % 7 == 0 and 30 or 0, 0, 0, 0 } end
  EverlookInventoryAPI = { version = 6, count = invCount,
    owned = function() local o = {} for id, h in pairs(holdings) do o[id] = h[1] + h[2] + h[4] + h[7] end return o end,
    bagsOf = function() return {} end, chars = function() local o = {} for i, c in ipairs(CHARS) do o[i] = { name = c.name, other = c.other, at = time() } end return o end,
    onChange = function(fn) listeners[#listeners + 1] = fn end, gold = function() return 0, {} end }
  ns.stock.listen()
  local G = ns.guide
  G.open(197)
  flush()
  check(EverlookCraftGuide:IsShown(), "guide shown")
  local trips = G.trips(rt, ns.plans.skillNow(197))
  report[#report + 1] = ("route: %d steps, %d trips, %d items, %d characters"):format(#rt.steps, #trips, #ids, #CHARS)
  local function time1(label, fn)
    local r0, c0 = G.renders, counts
    local t0 = clock()
    fn()
    local ms = (clock() - t0) * 1000
    report[#report + 1] = ("%-40s %8.2f ms  %2d redraws  %5d Inventory counts"):format(label, ms, G.renders - r0, counts - c0)
    return ms
  end
  time1("the guide's redraw (G.render)", function() G.render() end)
  local t0 = clock()
  for _ = 1, 20 do G.render() end
  report[#report + 1] = ("%-40s %8.2f ms (mean of 20)"):format("the guide's redraw", (clock() - t0) * 50)
  local spell = rt.steps[1].spell
  local total = 0
  for _ = 1, 19 do
    MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spell); MOCK.Fire("BAG_UPDATE_DELAYED")
    for _, fn in ipairs(listeners) do fn() end
    MOCK.Fire("CHAT_MSG_SKILL", "Your skill in Tailoring has increased to 141."); MOCK.Fire("SKILL_LINES_CHANGED"); flush()
  end
  local r0, c0, t0 = G.renders, counts, clock()
  for _ = 1, 20 do
    MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spell); for _ = 1, 4 do MOCK.Fire("BAG_UPDATE", 0) end; MOCK.Fire("BAG_UPDATE_DELAYED")
    for _ = 1, 2 do for _, fn in ipairs(listeners) do fn() end end
    MOCK.Fire("CHAT_MSG_SKILL", "Your skill in Tailoring has increased to 141."); MOCK.Fire("SKILL_LINES_CHANGED"); flush()
  end
  report[#report + 1] = ("%-40s %8.2f ms  %.1f redraws  %.0f Inventory counts (mean of 20)"):format("one craft, all of it", (clock() - t0) * 50, (G.renders - r0) / 20, (counts - c0) / 20)
  total = total + time1("UNIT_SPELLCAST_SUCCEEDED", function() MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", spell) end)
  total = total + time1("BAG_UPDATE x4 + BAG_UPDATE_DELAYED", function()
    for _ = 1, 4 do MOCK.Fire("BAG_UPDATE", 0) end
    MOCK.Fire("BAG_UPDATE_DELAYED")
  end)
  total = total + time1("Inventory's change x2", function() for _ = 1, 2 do for _, fn in ipairs(listeners) do fn() end end end)
  total = total + time1("CHAT_MSG_SKILL", function() MOCK.Fire("CHAT_MSG_SKILL", "Your skill in Tailoring has increased to 141.") end)
  total = total + time1("SKILL_LINES_CHANGED", function() MOCK.Fire("SKILL_LINES_CHANGED") end)
  total = total + time1("TRADE_SKILL_UPDATE", function() MOCK.Fire("TRADE_SKILL_UPDATE") end)
  total = total + time1("CHAT_MSG_LOOT", function() MOCK.Fire("CHAT_MSG_LOOT", "You create: [Bolt of Silk Cloth].") end)
  total = total + time1("the timers they start", function() flush() end)
  report[#report + 1] = ("%-40s %8.2f ms"):format("the handlers above, summed", total)
end)

step("where a redraw's time goes", function()
  local G = ns.guide
  local acc = {}
  local function wrap(tbl, name, label)
    local f = tbl[name]
    if type(f) ~= "function" then return end
    tbl[name] = function(...)
      local t0 = clock()
      local r = { f(...) }
      acc[label] = (acc[label] or 0) + (clock() - t0)
      return unpack(r)
    end
  end
  wrap(G, "rows", "G.rows"); wrap(G, "trips", "G.trips"); wrap(ns.trips, "build", "trips.build"); wrap(ns.trips, "prep", "trips.prep")
  wrap(ns.trips, "spend", "trips.spend"); wrap(ns.stock, "have", "stock.have"); wrap(ns.plans, "shopping", "plans.shopping")
  wrap(G, "paintCraft", "paintCraft"); wrap(G, "mailGroups", "mailGroups"); wrap(ns.plans, "currentStep", "currentStep")
  wrap(ns.sources, "cost", "sources.cost"); wrap(G, "patternCost", "patternCost"); wrap(ns.prices, "unit", "prices.unit")
  wrap(ns.plans, "craftsLeft", "craftsLeft"); wrap(ns.stock, "forRoute", "forRoute"); wrap(ns.craftNow, "state", "craftNow.state")
  local t0 = clock()
  for _ = 1, 20 do G.render() end
  local all = clock() - t0
  local keys = {}
  for k in pairs(acc) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return acc[a] > acc[b] end)
  report[#report + 1] = ("redraw %.2f ms; inside (nested, mean):"):format(all * 50)
  for _, k in ipairs(keys) do report[#report + 1] = ("   %-20s %6.2f ms"):format(k, acc[k] * 50) end
end)

for _, l in ipairs(report) do print("  " .. l) end
print(("%d passed, %d failed"):format(passes, #failures))
return #failures
