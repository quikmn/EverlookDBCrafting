-- Offline tests for the trade faction plan (TradePlan.lua, TradePlanWindow.lua) against wowmock.lua and the real
-- Data.lua: the Merchant's Favor recipes in the data, the worth-it rule, what the game says about this character (the
-- one-time quests and their progress, standing, Favor, writs done, professions and known recipes), the plan (next quest
-- step, recipes to buy and whether you can now, Favor and crates, Revered and Exalted in writs), the plan code (its
-- exact bytes and a round trip), /ecraft trade, the window and its link.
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
local LEVEL = 60
UnitLevel = function() return LEVEL end
Settings = { RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end, RegisterAddOnCategory = function() end }
MOCK.skills = { { "Professions", true }, { "Tailoring", false, 300, 300 }, { "Enchanting", false, 250, 300 } }
GetNumSkillLines = function() return #MOCK.skills end
GetSkillLineInfo = function(i) local s = MOCK.skills[i]; if s then return s[1], s[2], nil, s[3], nil, nil, s[4] end end
GetRealmName = function() return "Mock Realm" end
IsShiftKeyDown = IsShiftKeyDown or function() return false end

-- the game: quests done and in the log, reputation, Merchant's Favor, the mount and pet journals
local DONE, LOG = {}, {}
C_QuestLog = {
  IsQuestFlaggedCompleted = function(q) return DONE[q] == true end,
  GetLogIndexForQuestID = function(q) return LOG[q] and 1 or nil end,
  GetQuestObjectives = function(q) local o = LOG[q]; if o then return { { numFulfilled = o[1], numRequired = o[2] } } end end,
}
local REP = { [2586] = 9500 }
C_Reputation = { GetFactionDataByID = function(id) local v = REP[id]; if v then return { name = "x", currentStanding = v } end end }
local FAVOR = 100
C_CurrencyInfo = { GetCurrencyInfo = function(id) if id == 3402 and FAVOR then return { name = "Merchant's Favor", quantity = FAVOR } end end }
local MOUNTED = false
C_MountJournal = {
  GetMountFromItem = function(item) if item == 262766 then return 777 end end,
  GetMountInfoByID = function(id) if id == 777 then return "Pack Kodo", 1, 1, false, true, 0, false, false, 0, false, MOUNTED end end,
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

local P
local TAILORING, ENCHANTING, LEATHERWORKING = 197, 333, 165
local function byName(name)
  for _, t in ipairs(P.recipes()) do if t.r and t.r.name == name then return t end end
  error("no Favor recipe " .. name)
end

step("loads in TOC order; the Merchant's Favor recipes in recipe item order, each a recipe of its profession", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  P = ns.tradePlan
  check(P and ns.tradePlanWindow, "modules missing")
  local rs = P.recipes()
  check(#rs >= 300, "only " .. #rs .. " Favor recipes")
  for i, t in ipairs(rs) do
    check(t.r ~= nil, "recipe item " .. t.item .. ": no recipe for spell " .. t.spell)
    eq(t.r.skill, t.skill, "skill of " .. t.item)
    if i > 1 then check(rs[i - 1].item < t.item, "order at " .. i) end
    check(t.standing >= 4 and t.standing <= 6, "standing of " .. t.item)
  end
  -- the standing each needs is known (AllTheThings), but for a few recipes only EG Link saw
  local unknown = 0
  for _, t in ipairs(rs) do if not t.standingKnown then unknown = unknown + 1 end end
  check(unknown <= 3, unknown .. " Favor recipes without a known standing")
  eq(byName("Wisdom's Leather Boots").standing, 4, "Wisdom's Leather Boots: Neutral")
  eq(byName("Enriched Thorium Helm").standing, 6, "BS 120: Honored")
  eq(byName("Brawler's Leather Boots").standing, 4, "LW 30: Neutral")
end)

step("worth it: endgame bind-on-pickup, anything that binds on equip or use, level 45+ goods, enchants from 200", function()
  local yes = { "Enriched Thorium Helm", "Legionite Glaive", "Totem of Thunder", "Gnomish Poultryizer", "Black Sandals",
    "Elixir of Greater Fortitude", "Major Frenzy Potion", "Wicked Smoothie", "Mystic Rugged Armor Kit",
    "Ultralight Goblin Glider", "Mageweave Reagent Bag", "SAF-T Disposable Parachute", "Enchant Cloak - Agility",
    "Enchant Necklace - Strength" }
  local no = { "Acolyte's Boots", "Brawler's Leather Belt", "Flame Gown", "Justicar's Gauntlet", "Mender's Leather Gloves",
    "Arcanite Blacksmith Hammer", "Elixir of Lesser Intellect", "Frenzy Potion", "Venomous Smoothie",
    "EZ-Thro Copper Bomb XL", "Forceful Thick Armor Kit", "Emergency Field Cloak", "Enchant Weapon - Insight" }
  for _, n in ipairs(yes) do check(P.worthIt(byName(n)), n .. " should be worth it") end
  for _, n in ipairs(no) do
    local ok, why = P.worthIt(byName(n))
    check(not ok and type(why) == "string", n .. " should be levelling filler")
  end
  local _, why = P.worthIt(byName("Acolyte's Boots"))
  eq(why, "binds when picked up, level 17", "why not")
  _, why = P.worthIt(byName("Enchant Weapon - Insight"))
  eq(why, "an enchant learned at 140", "why not, an enchant")
end)

local TOTEM, THORIUM_HELM, CLOAK_AGI, INSIGHT, BLACK_SANDALS, NECK_STR, FLAME_GOWN
step("setup: Tailoring 300 and Enchanting 250 read; knows Black Sandals and Enchant Weapon - Insight", function()
  local me = ns.me()
  BLACK_SANDALS, INSIGHT, FLAME_GOWN = byName("Black Sandals"), byName("Enchant Weapon - Insight"), byName("Flame Gown")
  TOTEM, CLOAK_AGI, NECK_STR, THORIUM_HELM = byName("Totem of Thunder"), byName("Enchant Cloak - Agility"),
    byName("Enchant Necklace - Strength"), byName("Enriched Thorium Helm")
  me.profs[TAILORING] = { rank = 300, max = 300, known = { [BLACK_SANDALS.spell] = true } }
  me.profs[ENCHANTING] = { rank = 250, max = 300, known = { [INSIGHT.spell] = true } }
  me.profs[LEATHERWORKING] = nil
end)

local S, PLAN
step("what the game says: quests and progress, standing, Favor, writs done, professions, known recipes, the mount", function()
  DONE = { [98247] = true, [100360] = true, [94004] = true, [94212] = true, [94256] = true, [94316] = true }
  LOG = { [100362] = { 1, 3 } }
  S = P.read()
  eq(S.side, "a", "side"); eq(S.level, 60, "level"); eq(S.value, 9500, "rep"); check(S.repKnown, "rep known")
  eq(S.favor, 100, "Favor")
  check(S.quests.label and S.quests.hired and not S.quests.special, "quests")
  check(S.progress.special and S.progress.special.have == 1 and S.progress.special.need == 3, "Special Deliveries 1/3")
  check(S.writDone[94004] and S.writDone[94316] and not S.writDone[94213], "writs done")
  check(S.profs[TAILORING] and S.profs[TAILORING].read and S.profs[ENCHANTING].rank == 250, "professions")
  check(S.known[BLACK_SANDALS.item] and S.known[INSIGHT.item] and not S.known[TOTEM.item], "known Favor recipes")
  eq(S.owned.kodo, false, "no Pack Kodo"); eq(S.owned.pet, nil, "no pet journal: unknown")
end)

step("the plan: next quest step, writs by rank, recipes worth buying and whether you can now, Favor and crates", function()
  PLAN = P.compute(S)
  eq(PLAN.standing, 6, "Honored"); eq(PLAN.next, 7, "next Revered"); eq(PLAN.toNext, 21000 - 9500, "to Revered")
  eq(PLAN.nextStep.key, "special", "next step")
  eq(ns.tradePlanWindow.stepText(PLAN.nextStep, S, PLAN), "Fulfil 2 more writs for Special Deliveries (+4,000 rep, 30 Favor).", "step text")
  eq(PLAN.ranks[2].done, 2, "Journeyman done"); eq(PLAN.ranks[2].total, 45, "Journeyman writs")
  eq(PLAN.ranks[3].done, 1, "Expert done"); eq(PLAN.ranks[3].total, 60, "Expert writs")
  eq(PLAN.ranks[4].done, 1, "Artisan done"); eq(PLAN.ranks[4].total, 45, "Artisan writs")
  check(not PLAN.ranks[4].locked, "level 60: nothing locked")
  local buy, need = {}, 0
  for _, b in ipairs(PLAN.buy) do buy[b.t.item] = b; need = need + b.t.favor end
  check(not buy[BLACK_SANDALS.item], "known: not to buy"); check(not buy[FLAME_GOWN.item], "filler: not to buy")
  check(not buy[INSIGHT.item], "known filler")
  check(not buy[THORIUM_HELM.item], "not a profession you have")
  check(buy[TOTEM.item] and not buy[TOTEM.item].now, "Totem of Thunder to buy, not now")
  eq(buy[TOTEM.item].why, "needs skill 300", "Totem of Thunder: Enchanting 300")
  eq(buy[CLOAK_AGI.item].why, "needs skill 300", "Cloak - Agility needs skill 300")
  eq(buy[NECK_STR.item].why, "needs more Favor", "Necklace - Strength: 120 Favor, you have 100")
  local bag = byName("Runecloth Reagent Bag")
  check(buy[bag.item] and buy[bag.item].now and buy[bag.item].why == nil, "Runecloth Reagent Bag: 60 Favor, buy now")
  eq(PLAN.favorNeed, need, "Favor for them"); eq(PLAN.favorShort, need - 100, "past what you have")
  eq(PLAN.crates, math.ceil((need - 100) / 40), "Artisan crates")
  for i = 2, #PLAN.buy do check(PLAN.buy[i - 1].t.standing <= PLAN.buy[i].t.standing, "standing first") end
  local tail
  for _, p in ipairs(PLAN.profs) do if p.skill == TAILORING then tail = p end end
  check(tail and tail.worthKnown == 1 and tail.worth > 1, "Tailoring: 1 of the worth-it ones known")
  -- Revered: 11,500 to go; Special Deliveries gives 4,000, then 7,500 from writs, Artisan first: 25
  local revered, exalted = PLAN.goals[1], PLAN.goals[2]
  eq(revered.repLeft, 11500, "Revered: rep left"); eq(revered.writs, 25, "Revered: writs")
  eq(exalted.repLeft, 42000 - 9500, "Exalted: rep left")
  -- 28,500 from writs: 44 Artisan (13,200), then 59 Expert (13,275), then 12 Journeyman (2,100)
  eq(exalted.writs, 44 + 59 + 12, "Exalted: writs"); eq(exalted.short, nil, "the writs are enough")
  eq(exalted.owned, false, "no Kodo yet")
end)

step("the plan at level 30: Artisan writs locked and left out, a short goal says so", function()
  LEVEL = 30
  local s = P.read()
  local plan = P.compute(s)
  check(plan.ranks[4].locked and plan.ranks[4].left == 0, "Artisan locked")
  check(plan.ranks[3].left == 59, "Expert open")
  check(plan.goals[2].short and plan.goals[2].short > 0, "Exalted short without Artisan writs")
  LEVEL = 60
end)

step("the plan code: its exact first bytes, URL-safe, and a round trip", function()
  local code = P.encode(S)
  check(code:match("^[A-Za-z0-9_%-]+$"), "URL-safe base64, no padding: " .. code)
  -- version 1; flags: Alliance, label and You're Hired! done, standing and Favor known = 2 + 4 + 16 + 32 = 54;
  -- 9500 + 42000 = 51500 = 00 C9 2C; Favor 100 = 00 00 64; level 60 = 3C  ->  01 36 00 C9 2C 00 00 64 3C
  eq(code:sub(1, 12), "ATYAySwAAGQ8", "the first nine bytes")
  local d = assert(P.decode(code))
  eq(d.version, 1, "version"); eq(d.side, "a", "side"); eq(d.value, 9500, "rep"); eq(d.favor, 100, "Favor"); eq(d.level, 60, "level")
  check(d.quests.label and d.quests.hired and not d.quests.special and d.repKnown, "flags")
  local n = 0
  for q in pairs(d.writDone) do n = n + 1; check(S.writDone[q], "writ " .. q) end
  eq(n, 4, "writs done")
  check(d.profs[TAILORING].rank == 300 and d.profs[TAILORING].read and d.profs[ENCHANTING].rank == 250, "professions")
  check(d.known[BLACK_SANDALS.item] and d.known[INSIGHT.item], "known recipes")
  n = 0
  for _ in pairs(d.known) do n = n + 1 end
  eq(n, 2, "only those")
  -- the writ bits are in quest order: 94004 is bit 1, 94212 bit 2 (byte 11 = 1100 0000)
  local h = S.writDone
  S.writDone = { [94004] = true, [94212] = true }
  local d2 = P.decode(P.encode(S))
  check(d2.writDone[94004] and d2.writDone[94212], "first two writs")
  S.writDone = h
  -- Horde, a negative standing, Favor unknown
  local s3 = { side = "h", value = -500, repKnown = true, quests = {}, writDone = {}, profs = {}, known = {} }
  local d3 = assert(P.decode(P.encode(s3)))
  check(d3.side == "h" and d3.value == -500 and d3.favor == nil and d3.level == nil, "Horde, -500, nothing else")
  check(P.url(S):find("^https://everlookdb%.com/guides/trade%-camps#p=") ~= nil, "the link")
  check(not P.url(S):find("Mock", 1, true), "no names")
  eq(P.decode("AAA"), nil, "too short")
end)

step("/ecraft trade: the window's lines, a recipe click opens Recipes, the link window", function()
  SlashCmdList.EVERLOOKCRAFT("trade")
  local f = rawget(_G, "EverlookCraftTradePlan")
  check(f and f:IsShown(), "window not shown")
  local items = ns.tradePlanWindow.items
  local heads, recipes, text = {}, 0, {}
  for _, e in ipairs(items) do
    if e.kind == "head" then heads[#heads + 1] = e.text end
    if e.kind == "recipe" then recipes = recipes + 1 end
    text[#text + 1] = e.text
  end
  eq(table.concat(heads, ", "), "Done, You have, To do", "headings")
  eq(recipes, #ns.tradePlanWindow.plan.buy, "a line per recipe to buy")
  local all = table.concat(text, "\n")
  check(all:find("Shipping Label (+2,000 rep, 50 Favor)", 1, true), "Shipping Label done")
  check(all:find("Artisan writs: 1 / 45", 1, true), "Artisan writs")
  check(all:find("Fulfil 2 more writs for Special Deliveries", 1, true), "next step")
  check(all:find("Reins of the Pack Kodo (Exalted, 6,000 Favor): 32,500 rep to go", 1, true), "Kodo goal")
  local shown
  local real = ns.browserWindow.show
  ns.browserWindow.show = function(spell) shown = spell end
  for _, e in ipairs(items) do if e.kind == "recipe" then ns.tradePlanWindow.click(e) break end end
  ns.browserWindow.show = real
  check(shown ~= nil, "a recipe click shows it in Recipes")
  for _, e in ipairs(items) do if e.click == "writs" then ns.tradePlanWindow.click(e) break end end
  eq(EverlookCraftDB.settings.writMode, "plan", "a goal click opens the writs plan")
  eq(EverlookCraftDB.settings.writTarget, 7, "for Revered")
  ns.tradePlanWindow.showLink()
  local link = rawget(_G, "EverlookCraftTradeLink")
  check(link and link:IsShown() and link.url == P.url(S), "the link window with the plan's link")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("the Merchant's Favor plan: the goals side by side in gold, the cheapest first, the path, one AH list, live ticks", function()
  local sent, bought = nil, {}
  -- 50 of everything up; what you buy is gone from the auction house
  EverlookDBAuctionsAPI = { version = 2,
    price = function(id) local q = 50 - (bought[id] or 0); if q > 0 then return 10000, 600, q, 3 end end,
    addShoppingList = function(name, items) sent = { name = name, items = items }; return true, true end }
  local TF = ns.tradeFocus
  local s = P.read()
  local plan = P.compute(s)
  local t0 = os.clock()
  local goals = TF.goals(s, plan)
  print(("         the three goals worked out in %.0f ms"):format((os.clock() - t0) * 1000))
  t0 = os.clock()
  ns.tradeFocus.goals(s, plan, { only = "pet" })
  print(("         one goal (the path view) in %.0f ms"):format((os.clock() - t0) * 1000))
  eq(goals[1].key, "recipes", "the recipes worth buying first")
  eq(goals.cheapest, "recipes", "the default: the cheapest goal with the recipes")
  eq(#goals, 3, "recipes, Revered, Exalted")
  for i = 1, 2 do
    check(not goals[i].unpriced, goals[i].key .. " priced: " .. tostring(goals[i].unpriced))
    check(goals[i].gold > 0, goals[i].key .. " costs gold")
  end
  check(goals[1].gold < goals[2].gold, "recipes < Revered")
  -- the Pack Kodo's 6,000 Favor is past one plan's 400 crates: it says so, and has no price
  check(goals[3].unpriced == nil or goals[3].unpriced:find("400 crates", 1, true), tostring(goals[3].unpriced))
  eq(goals[1].repNeed, 0, "Honored is enough for the recipes")
  eq(goals[1].favorNeed, plan.favorNeed - 100, "the Favor past what you have")
  check(goals[1].fp.favor >= goals[1].favorNeed, "the crates give the Favor")
  -- step 1: the choice, aligned rows with gold, one verdict
  local m = TF.model(s, plan, { goals = goals })
  eq(m.main.headline, "Where do you want to get to?", "the question")
  eq(#m.main.choice.rows, 3, "a row per goal")
  check(m.main.choice.rows[1].picked and not m.main.choice.rows[2].picked, "the cheapest picked")
  check(m.main.choice.verdict:find("^Cheapest: the recipes worth buying, %d+g"), m.main.choice.verdict)
  for i, r in ipairs(m.main.choice.rows) do check((r.amount or i == 3) and r.note:find("%.$"), "gold and a note: " .. r.label) end
  -- the path to Revered: one AH list, Special Deliveries before the writs, each writ at its customer, the recipes
  local g = goals[2]
  local steps = TF.steps(s, plan, g)
  eq(steps[1].key, "ah", "the auction house first")
  local keys, at = {}, {}
  for i, e in ipairs(steps) do keys[#keys + 1] = e.key; at[e.key] = at[e.key] or i end
  check(at.special and at.writ and at.special < at.writ, "Special Deliveries before the writs: " .. table.concat(keys, " "))
  check(at.recipe and at.recipe > at.writ, "the recipes after the reputation")
  for _, e in ipairs(steps) do
    check(not e.text:find("Vendor unknown", 1, true), "named: " .. e.text)
    if e.key == "recipe" then check(e.text:find("Redridge Mountains", 1, true), "the Favor vendor: " .. e.text) end
    if e.key == "writ" then check(e.pin, "a writ has Map") end
  end
  -- in the window: the focus is the main area, the lines are behind Show details
  local f = rawget(_G, "EverlookCraftTradePlan")
  EverlookCraftDB.settings.tradeGoal = "pet"
  ns.focus.lines = nil
  ns.tradePlanWindow.open()
  check(f:IsShown(), "the window")
  check(f.focus.host:IsShown() and not f.list:IsShown(), "the plan shown, the details hidden")
  check(ns.focus.lines and ns.focus.lines <= 12, "at most 12 lines: " .. tostring(ns.focus.lines))
  check(f.focus.host.pool.headline[1]:GetText() == "Go to the auction house and press Buy this list", "drawn: the AH step")
  local model = TF.live(function() end)
  eq(model.main.buttons[1].label, "Add to the AH list", "the one action")
  model.main.buttons[1].fn()
  check(sent and sent.name == TF.LIST, "one list: " .. tostring(sent and sent.name))
  eq(#sent.items, #steps[1].buy, "everything the goal buys")
  -- bought: the step ticks off by itself
  local me = ns.me()
  local bags = {}
  for _, it in ipairs(sent.items) do bags[it[1]] = it[2] end
  me.bags, bought = bags, bags
  ns.stock.memo = nil
  local after = TF.steps(s, plan, TF.goals(P.read(), plan)[2])
  check(after[1].key ~= "ah", "bought: the AH step is gone, now " .. tostring(after[1].key))
  me.bags, bought = {}, {}
  -- Show details: the old lines; Back to the plan
  f.focusDetails = true
  ns.tradeFocus.paint(f)
  check(f.list:IsShown() and not f.focus.host:IsShown() and f.focus.back:IsShown(), ("details: list %s host %s back %s shown %s"):format(
    tostring(f.list:IsShown()), tostring(f.focus.host:IsShown()), tostring(f.focus.back:IsShown()), tostring(f:IsShown())))
  f.focus.back:GetScript("OnClick")(f.focus.back)
  check(f.focus.host:IsShown(), "back to the plan")
  -- the picking view fits too
  TF.state.picking = true
  ns.tradeFocus.paint(f)
  check(ns.focus.lines <= 12, "the choice: at most 12 lines: " .. ns.focus.lines)
  TF.state.picking = false
  EverlookDBAuctionsAPI = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

print(("tradeplan: %d passed, %d failed"):format(passes, #failures))
return #failures
