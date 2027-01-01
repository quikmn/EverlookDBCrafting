-- Offline tests for Craftsman's Writs (Writs.lua, WritsWindow.lua) against wowmock.lua and the real Data.lua: the writs
-- in the data (customers, spots, unknowns), your side, what one writ costs (the writ plus its item, bought or crafted
-- with a recipe one of your characters knows), the plan (cheapest per reputation, each writ once per character, none
-- above your level, the auction house's quantities, what you have first, unknown customers left out, the one-time
-- quests "You're Hired!" and "Special Deliveries"), the hand-in order, your standing and goal,
-- the waypoint (TomTom, else the game's pin), the shopping list, /ecraft writs and the window.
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
UnitFactionGroup = function() return "Alliance", "Alliance" end
UnitLevel = function() return 40 end
Settings = { RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end, RegisterAddOnCategory = function() end }
MOCK.skills = { { "Professions", true } }
GetNumSkillLines = function() return #MOCK.skills end
GetSkillLineInfo = function(i) local s = MOCK.skills[i]; if s then return s[1], s[2], nil, s[3], nil, nil, s[4] end end
GetRealmName = function() return "Mock Realm" end
IsShiftKeyDown = IsShiftKeyDown or function() return false end

-- the game: quests done, your reputation
local DONE = {}
C_QuestLog = { IsQuestFlaggedCompleted = function(q) return DONE[q] == true end }
local REP = { [2586] = 4000 }
C_Reputation = { GetFactionDataByID = function(id) local v = REP[id]; if v then return { name = "x", currentStanding = v } end end }

local PRICES, QTY = {}, {}
local sent
EverlookDBAuctionsAPI = {
  version = 2,
  price = function(id) local p = PRICES[id]; if p then return p, 600, QTY[id] or 20, 3 end end,
  addShoppingList = function(name, items) sent = { name = name, items = items }; return true, true end,
}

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

local W
-- writ items (and their quests)
local OGRE, SHADOWP, WISDOM = 264011, 264014, 264012     -- Journeyman Alchemy: Alterac, Duskwood, Arathi
local RED_BOOTS, SPIDER = 264052, 264055                 -- made Alliance only and Horde only below
local FROST = 264056                                     -- Expert Alchemy, Badlands
local KEY, CHROMATIC, GHOST = 264023, 264121, 264159     -- object (disputed), customer unknown, object
local SHOT = 264037                                      -- 200 Crafted Solid Shot
local OGRE_ITEM, SHADOWP_ITEM, WISDOM_ITEM, FROST_ITEM = 3391, 6048, 3383, 6050
local EARTH, KINGS, VIAL, OGRE_SPELL = 2449, 3356, 3372, 3188
local DUSKWOOD, ALTERAC = 1431, 1416

local function find(rows, id) for i, r in ipairs(rows) do if r.w.id == id then return r, i end end end
local function always(n) return function() return n end end

step("loads in TOC order; 150 writs with their customers, spots and unknowns", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  W = ns.writs
  check(W and ns.writsWindow, "modules missing")
  eq(#W.all(), 150, "writs")
  local o = W.get(OGRE)
  eq(o.quest, 94004, "quest"); eq(o.tier, 2, "Journeyman"); eq(o.skill, 171, "Alchemy"); eq(o.rep, 175, "rep")
  eq(o.item, OGRE_ITEM, "item"); eq(o.n, 1, "one"); eq(o.npc, 257281, "Sos'mol"); eq(o.map, ALTERAC, "Alterac")
  eq(o.side, "n", "both sides"); check(not o.seen, "no turn-in seen"); check(o.pouch, "coin pouch")
  check(not W.get(SHADOWP).seen, "the +75 a player saw before the hotfix confirms nothing now")
  eq(W.get(SHOT).n, 200, "200 shot")
  eq(W.get(FROST).rep, 225, "Expert +225"); eq(W.get(FROST).level, 20, "Expert: level 20"); eq(o.level, 10, "Journeyman: 10")
  local c = W.get(CHROMATIC)
  eq(c.tier, 4, "Artisan"); eq(c.rep, 300, "Artisan +300"); eq(c.level, 35, "Artisan: level 35")
  check(c.npc == nil and c.who == nil and c.map == nil, "customer unknown")
  local k = W.get(KEY)
  check(k.object and k.disputed and k.who == "Battered Trunk" and k.map == DUSKWOOD, "the trunk, spot disputed")
  check(W.get(GHOST).object and W.get(GHOST).map ~= nil, "a tombstone")
  local unknown, artisan = 0, 0
  for _, w in ipairs(W.all()) do
    if not w.map then unknown = unknown + 1 end
    if w.tier == 4 then artisan = artisan + 1 end
  end
  eq(unknown, 10, "writs with no spot"); eq(artisan, 45, "Artisan writs")
  eq(W.byQuest(94255).id, SPIDER, "by quest")
  eq(ns.DATA.writ.sealed[262889], 3, "Sealed Expert's Writ"); eq(ns.DATA.writ.quill, 262896, "Forger's Quill")
  eq(W.faction("a"), 2586, "ACA"); eq(W.faction("h"), 2587, "DSL")
  eq(ns.DATA.writ.hired.a, 100360, "You're Hired!, Alliance"); eq(ns.DATA.writ.special.h, 100363, "Special Deliveries, Horde")
  local steps = W.steps("h", function(q) return q == 100361 end)
  eq(#steps, 2, "two one-time quests"); eq(steps[1].name, "You're Hired!", "first"); eq(steps[1].quest, 100361, "Horde's")
  check(steps[1].done and not steps[2].done, "done per quest"); eq(steps[2].rep, 4000, "+4000")
end)

step("your side: Alliance-only and Horde-only writs", function()
  -- every writ is open to both sides since the hotfix of 2026-12-08; the addon still handles one that isn't
  for _, w in ipairs(W.all()) do eq(w.side, "n", "both sides: " .. w.id) end
  W.get(RED_BOOTS).side, W.get(SPIDER).side = "a", "h"
  check(W.forSide(W.get(RED_BOOTS), "a") and not W.forSide(W.get(RED_BOOTS), "h"), "Red Woolen Boots: Alliance")
  check(W.forSide(W.get(SPIDER), "h") and not W.forSide(W.get(SPIDER), "a"), "Spider Silk Slippers: Horde")
  local a = W.rank({ side = "a", isDone = always(false), bags = always(0) })
  local h = W.rank({ side = "h", isDone = always(false), bags = always(0) })
  eq(#a, 149, "Alliance: 150 less the Horde-only one"); eq(#h, 149, "Horde: 150 less the Alliance-only one")
  check(find(a, RED_BOOTS) and not find(a, SPIDER), "Alliance list")
  check(find(h, SPIDER) and not find(h, RED_BOOTS), "Horde list")
  eq(W.side(), "a", "yours"); EverlookCraftDB.settings.writSide = "h"; eq(W.side(), "h", "picked"); EverlookCraftDB.settings.writSide = nil
end)

step("setup: you know Elixir of Ogre Strength; nothing in your bags", function()
  local me = ns.me()
  me.profs[171] = { rank = 160, max = 225, known = { [OGRE_SPELL] = true } }
  me.bags, me.bank = {}, {}
end)

step("a writ costs the writ plus its item, the item crafted when that is cheaper", function()
  PRICES = { [SHADOWP] = 1000, [SHADOWP_ITEM] = 500, [OGRE] = 800, [OGRE_ITEM] = 5000, [EARTH] = 10, [KINGS] = 20 }
  local res = W.evaluate(W.get(SHADOWP))
  eq(res.writ.cost, 1000, "writ"); eq(res.writ.how, "ah", "on the auction house")
  eq(res.item.cost, 500, "potion"); eq(res.item.how, "ah", "bought")
  eq(res.total, 1500, "total"); eq(res.perRep, 1500 / 175, "1500 / 175")
  check(res.why == nil, "ranked")
  res = W.evaluate(W.get(OGRE))
  eq(res.item.how, "craft", "crafted: known recipe")
  local vial = ns.prices.unit(VIAL)
  check(vial, "the vial has a vendor price")
  eq(res.item.cost, 30 + vial, "earthroot + kingsblood + vial")
  eq(W.itemHow(res.item), "craft: Elixir of Ogre Strength", "how")
  eq(res.total, 800 + 30 + vial, "total")
end)

step("unranked writs say why; you have it: nothing to pay", function()
  local res = W.evaluate(W.get(WISDOM))
  check(not res.perRep and res.why:find("isn't on the auction house", 1, true), "no writ price: " .. tostring(res.why))
  PRICES[WISDOM] = 100
  res = W.evaluate(W.get(WISDOM))
  check(not res.perRep and res.why:find("no price for", 1, true), "no item price: " .. tostring(res.why))
  local owned = { [WISDOM] = 1, [WISDOM_ITEM] = 1 }
  res = W.evaluate(W.get(WISDOM), { have = function(id) return owned[id] or 0 end })
  eq(res.writ.how, "owned", "your writ"); eq(res.total, 0, "nothing to pay"); eq(W.itemHow(res.item), "you have it", "item")
  PRICES[WISDOM] = nil
  local rows = W.rank({ side = "a", isDone = always(false), bags = always(0) })
  local _, iRanked = find(rows, SHADOWP)
  local _, iNot = find(rows, WISDOM)
  check(iRanked < iNot, "ranked first")
  for i = 2, #rows do
    if rows[i].perRep and rows[i - 1].perRep then check(rows[i].perRep >= rows[i - 1].perRep, "sorted by gold per reputation") end
  end
end)

step("plan: cheapest per reputation, within the auction house's quantities, each writ once, none above your level", function()
  PRICES = { [SHADOWP] = 1000, [SHADOWP_ITEM] = 500, [OGRE] = 800, [OGRE_ITEM] = 5000, [EARTH] = 10, [KINGS] = 20,
    [FROST] = 2000, [FROST_ITEM] = 1000 }
  QTY = {}
  local none = function() return 0 end
  local rows = { W.evaluate(W.get(SHADOWP)), W.evaluate(W.get(OGRE)), W.evaluate(W.get(FROST)) }
  for _, r in ipairs(rows) do r.done, r.bags = false, 0 end
  -- per rep: Ogre ~ (800+30+vial)/175, Shadow 1500/175, Frost 3000/225
  eq(W.plan(rows, 0, { have = none }).writs, 0, "no need, no plan")
  local plan = W.plan(rows, 350, { have = none, qty = function(id) return ({ [OGRE] = 1 })[id] end })
  eq(plan.writs, 2, "two writs"); eq(plan.rep, 350, "rep")
  eq(plan.picks[1].res.w.id, OGRE, "the cheapest per rep first"); eq(plan.picks[2].res.w.id, SHADOWP, "then shadow protection")
  local buy = {}
  for _, it in ipairs(plan.buy) do buy[it[1]] = it[2] end
  eq(buy[OGRE], 1, "the ogre writ"); eq(buy[SHADOWP], 1, "the shadow writ"); eq(buy[SHADOWP_ITEM], 1, "the potion")
  eq(buy[EARTH], 1, "earthroot to craft"); eq(buy[KINGS], 1, "kingsblood"); check(buy[OGRE_ITEM] == nil, "the elixir is crafted, not bought")
  eq(plan.crafts[1][1].spell, OGRE_SPELL, "craft"); eq(plan.crafts[1][2], 1, "one elixir")
  eq(plan.vendor[1][1], VIAL, "the vial from a vendor")
  -- one-time quests: each writ once, then the next cheapest; then short
  plan = W.plan(rows, 1000, { have = none })
  eq(plan.writs, 3, "three different writs"); eq(plan.rep, 575, "175 + 175 + 225")
  for _, p in ipairs(plan.picks) do eq(p.n, 1, "once each") end
  check(plan.short and plan.short:find("no more", 1, true), "short: " .. tostring(plan.short))
  -- done: out for good
  rows[2].done = true
  plan = W.plan(rows, 175, { have = none })
  eq(plan.picks[1].res.w.id, SHADOWP, "ogre done: shadow protection")
  rows[2].done = false
  -- above your level: out
  rows[2].low = true
  plan = W.plan(rows, 175, { have = none })
  eq(plan.picks[1].res.w.id, SHADOWP, "ogre too high: shadow protection")
  rows[2].low = nil
  local low = W.rank({ side = "a", isDone = always(false), bags = always(0), level = 15 })
  local fr = find(low, FROST)
  check(fr.low and fr.why == "it needs level 20" and not fr.perRep, "Expert at 15: " .. tostring(fr.why))
  check(not find(low, OGRE).low, "Journeyman at 15")
  -- yours first: an owned writ and potion cost nothing
  local owned = { [SHADOWP] = 1, [SHADOWP_ITEM] = 1 }
  plan = W.plan(rows, 175, { have = function(id) return owned[id] or 0 end })
  eq(plan.picks[1].res.w.id, SHADOWP, "yours"); eq(plan.gold, 0, "free"); eq(#plan.buy, 0, "nothing to buy")
  -- nothing up at all: short, says why
  plan = W.plan(rows, 1000, { have = none, qty = function() return 0 end })
  eq(plan.writs, 0, "none"); check(plan.short and plan.short:find("no more", 1, true), "short: " .. tostring(plan.short))
end)

step("plan: You're Hired! and Special Deliveries, once each", function()
  local none = function() return 0 end
  local rows = { W.evaluate(W.get(SHADOWP)), W.evaluate(W.get(OGRE)), W.evaluate(W.get(FROST)) }
  for _, r in ipairs(rows) do r.done, r.bags = false, 0 end
  local function steps(done) return W.steps("a", function(q) return done[q] == true end) end
  -- 3 crates at 10s for +3000: cheaper per rep than any writ, so first; the third writ brings Special Deliveries
  local plan = W.plan(rows, 7000, { have = none, steps = steps({}), crateCost = 1000, labelDone = true })
  eq(#plan.steps, 2, "both"); eq(plan.steps[1].step.key, "hired", "You're Hired! first"); eq(plan.steps[1].crates, 3, "3 crates")
  eq(plan.steps[1].gold, 3000, "3 crates' gold"); eq(plan.steps[2].step.key, "special", "then Special Deliveries")
  eq(plan.writs, 3, "three writs"); eq(plan.rep, 3000 + 575 + 4000, "rep"); eq(plan.favor, 55, "25 + 30 Favor")
  local line = ns.writsWindow.planLine(plan, { need = 7000 })
  check(line:find("3 writs + You're Hired! + Special Deliveries", 1, true), "plan bar: " .. line)
  -- the Shipping Label not done yet: one more crate, and its +2000
  plan = W.plan(rows, 3000, { have = none, steps = steps({}), crateCost = 1000, labelDone = false })
  eq(plan.steps[1].crates, 4, "4 crates"); eq(plan.steps[1].rep, 5000, "+3000 and the label's +2000"); eq(plan.writs, 0, "enough")
  -- You're Hired! done: Special Deliveries with the third writ
  plan = W.plan(rows, 4000, { have = none, steps = steps({ [100360] = true }), crateCost = 1000, labelDone = true })
  eq(#plan.steps, 1, "one"); eq(plan.steps[1].step.key, "special", "Special Deliveries"); eq(plan.writs, 3, "after 3 writs")
  -- no crate price: You're Hired! stays out, and so does Special Deliveries (it comes after)
  plan = W.plan(rows, 1000, { have = none, steps = steps({}) })
  eq(#plan.steps, 0, "neither"); eq(plan.rep, 575, "writs only")
  -- both done: writs only
  plan = W.plan(rows, 1000, { have = none, steps = steps({ [100360] = true, [100362] = true }), crateCost = 1000 })
  eq(#plan.steps, 0, "done")
end)

step("plan: unknown customers stay out, unconfirmed reputation is counted and said", function()
  PRICES[CHROMATIC] = 10; PRICES[13513] = 10
  PRICES[264116] = 100000; PRICES[9224] = 100000 -- Potion of Demonslaying: Artisan, customer known
  local rows = { W.evaluate(W.get(CHROMATIC)), W.evaluate(W.get(264116)) }
  for _, r in ipairs(rows) do r.done, r.bags = false, 0 end
  check(rows[1].perRep < rows[2].perRep, "the unknown one is cheaper")
  local plan = W.plan(rows, 300, { have = function() return 0 end })
  eq(plan.skipped, 1, "one left out"); eq(plan.picks[1].res.w.id, 264116, "the known customer")
  eq(plan.unconfirmed, 300, "Artisan reputation not seen yet")
  local line = ns.writsWindow.planLine(plan, { need = 300 })
  check(line:find("not confirmed", 1, true), "said: " .. line)
  eq(W.repText(W.get(CHROMATIC)), "+300 rep (not confirmed yet)", "rep text")
  eq(W.repText(W.get(SHADOWP)), "+175 rep (not confirmed yet)", "the new reputation, not seen at a turn-in yet")
  eq(W.whereText(W.get(CHROMATIC)), "customer unknown", "where")
  check(W.whereText(W.get(SHADOWP)):find("Kzixx, Duskwood 81.4 19.8", 1, true), "where: " .. W.whereText(W.get(SHADOWP)))
end)

step("hand in: in your bags or in the plan, zone by zone from where you are; done last", function()
  local rows = W.rank({ side = "a", isDone = function(q) return q == 94212 end,
    bags = function(id) return ({ [OGRE] = 1, [WISDOM] = 1, [CHROMATIC] = 1 })[id] or 0 end })
  local plan = { picks = { { res = find(rows, SHADOWP) }, { res = find(rows, FROST) } } }
  local list = W.today(rows, plan, DUSKWOOD)
  eq(#list, 5, "ogre, wisdom (done), chromatic, shadow, frost")
  eq(list[1].w.id, SHADOWP, "Duskwood first (you are there)"); eq(list[1].todo, "plan", "to buy")
  -- then the Eastern Kingdoms: Alterac (ogre), Badlands (frost); no spot after; done last
  eq(list[2].w.id, OGRE, "Alterac Mountains"); eq(list[2].todo, "bags", "in bags")
  eq(list[3].w.id, FROST, "Badlands")
  eq(list[4].w.id, CHROMATIC, "no spot last of the to-dos")
  eq(list[5].w.id, WISDOM, "done (sell it) at the end"); eq(list[5].todo, "done", "done")
  check(W.isDone(94004) == false, "not done"); DONE[94004] = true; check(W.isDone(94004), "done"); DONE[94004] = nil
end)

step("your standing, the next one, the goal", function()
  local st = W.status("a")
  eq(st.value, 4000, "value"); eq(st.standing, 5, "Friendly"); eq(st.next, 6, "Honored next"); eq(st.toNext, 5000, "to Honored")
  eq(st.target, 42000, "Exalted"); eq(st.need, 38000, "need")
  EverlookCraftDB.settings.writTarget = 6
  eq(W.status("a").need, 5000, "Honored")
  EverlookCraftDB.settings.writGain = 1000
  st = W.status("a")
  eq(st.need, 1000, "+1000"); eq(st.targetName, "+1000", "name")
  EverlookCraftDB.settings.writGain = 0; EverlookCraftDB.settings.writTarget = 8
  st = W.status("h")
  check(not st.known, "never met"); eq(st.value, 0, "Neutral 0"); eq(st.standing, 4, "Neutral"); eq(st.need, 42000, "all of it")
  REP[2586] = 42500
  st = W.status("a")
  eq(st.standing, 8, "Exalted"); eq(st.need, 0, "goal reached"); check(st.next == nil, "nothing next")
  check(ns.writsWindow.standingLine(st):find("goal Exalted reached", 1, true), ns.writsWindow.standingLine(st))
  REP[2586] = 4000
  local line = ns.writsWindow.standingLine(W.status("a"))
  check(line:find("1,000 / 6,000", 1, true) and line:find("5,000 to Honored", 1, true) and line:find("38,000 more", 1, true), line)
end)

step("the tooltip lines on a writ", function()
  PRICES = { [SHADOWP] = 1000, [SHADOWP_ITEM] = 500 }
  local lines = {}
  local t = { Line = function(_, a, b, o) lines[#lines + 1] = { a, b, o } end, Detail = function(_, a, b, o) lines[#lines + 1] = { a, b, o } end }
  ns.tooltips.lines(t, SHADOWP)
  eq(lines[1][1], "Craftsman's Writ", "label"); eq(lines[1][2], "+175 rep", "rep alone")
  check(lines[2][1] == "Customer" and lines[2][2]:find("Kzixx", 1, true), "customer")
  check(lines[3][1] == "Gold per rep" and lines[3][2]:find("^~%d"), "gold per rep: " .. tostring(lines[3][2]))
  lines = {}
  ns.tooltips.lines(t, SPIDER)
  check(lines[3][1] == "Side" and lines[3][2] == "Horde only", "the other side's writ")
  lines = {}
  ns.tooltips.lines(t, CHROMATIC)
  check(lines[1][3].note:find("not confirmed", 1, true) and lines[2][2] == "customer unknown", "unknowns said")
end)

step("waypoint: TomTom when installed, else the game's map pin; no spot says so", function()
  local tt
  TomTom = { AddWaypoint = function(_, map, x, y, o) tt = { map, x, y, o.title } end }
  local pinned
  C_Map = { SetUserWaypoint = function(p) pinned = p end }
  UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m, x, y } end }
  check(W.waypoint(W.get(SHADOWP)), "set")
  eq(tt[1], DUSKWOOD, "TomTom map"); check(math.abs(tt[2] - 0.814) < 1e-9, "x"); check(tt[4]:find("^From your Craftsman's Writs %(EverlookDB Crafting%)\nDeliver .+ to Kzixx\nDuskwood") ~= nil, "title: what, for whom, where: " .. tostring(tt[4]))
  check(pinned == nil, "TomTom only")
  TomTom = nil
  check(W.waypoint(W.get(OGRE)), "game pin")
  eq(pinned[1], ALTERAC, "the game's pin")
  check(not W.waypoint(W.get(CHROMATIC)), "no spot")
  C_Map, UiMapPoint = nil, nil
end)

step("sealed writs and the Forger's Quill in your bags", function()
  local me = ns.me()
  me.bags = { [262889] = 2, [262896] = 1 }
  local sealed, any, quills = W.sealed()
  check(any, "some"); eq(sealed[3], 2, "two Expert"); eq(quills, 1, "a quill")
  local short = ns.writsWindow.notes()
  check(short:find("Open your sealed writs", 1, true) and short:find("2 Expert", 1, true), short)
  check(short:find("You're Hired!: +3,000 once", 1, true), "the one-time quest: " .. short)
  check(not short:find("daily", 1, true), "no daily reset: " .. short)
  me.bags = {}
end)

step("/ecraft writs: the window, its lists and the plan sent to Auctions", function()
  PRICES = { [SHADOWP] = 1000, [SHADOWP_ITEM] = 500, [OGRE] = 800, [OGRE_ITEM] = 5000, [EARTH] = 10, [KINGS] = 20 }
  QTY = { [OGRE] = 1, [SHADOWP] = 1 }
  EverlookCraftDB.settings.writTarget = 5 -- Friendly: 4000 > 3000, reached
  SlashCmdList.EVERLOOKCRAFT("writs")
  check(EverlookCraftWrits and EverlookCraftWrits:IsShown(), "window not shown")
  eq(ns.writsWindow.plan.writs, 0, "goal reached: no plan")
  EverlookCraftDB.settings.writGain = 300
  ns.writsWindow.render()
  local plan = ns.writsWindow.plan
  eq(plan.writs, 2, "two writs for 300"); eq(plan.rep, 350, "rep")
  EverlookCraftDB.settings.writMode = "plan"
  ns.writsWindow.render()
  eq(#EverlookCraftWrits.list.items, 2, "the plan list")
  EverlookCraftDB.settings.writMode = "all"
  ns.writsWindow.render()
  eq(#EverlookCraftWrits.list.items, 149, "every Alliance writ")
  EverlookCraftDB.settings.writMode = "today"
  ns.writsWindow.render()
  eq(#EverlookCraftWrits.list.items, 2, "today: the plan's two")
  for _, r in ipairs(EverlookCraftWrits.list.rows) do
    if r:IsShown() and r.item then check(r.l2:GetText():find("|cff5aa9ff", 1, true), "zone first on line 2") end
  end
  sent = nil
  ns.writsWindow.sendPlan()
  check(sent and sent.name == "Writs: plan", "one list: " .. tostring(sent and sent.name))
  local got = {}
  for _, it in ipairs(sent.items) do got[it[1]] = it[2] end
  eq(got[OGRE], 1, "ogre writ"); eq(got[SHADOWP], 1, "shadow writ"); eq(got[SHADOWP_ITEM], 1, "the potion"); eq(got[EARTH], 1, "earthroot")
  EverlookCraftDB.settings.writGain = 0; EverlookCraftDB.settings.writTarget = 8
  SlashCmdList.EVERLOOKCRAFT("writs")
  check(not EverlookCraftWrits:IsShown(), "writs toggles")
  -- the Merchant's Favor window opens it too
  SlashCmdList.EVERLOOKCRAFT("favor")
  EverlookCraftFavor.view.writs:GetScript("OnClick")(EverlookCraftFavor.view.writs)
  check(EverlookCraftWrits:IsShown(), "Writs button in Merchant's Favor")
end)

print(("writs: %d passed, %d failed"):format(passes, #failures))
return #failures
