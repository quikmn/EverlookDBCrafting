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

step("worth it: bind-on-pickup from level 52 or on a BiS list, anything that binds on equip or use, level 45+ goods or goods learned from 250, enchants from 200", function()
  local yes = { "Enriched Thorium Helm", "Legionite Glaive", "Totem of Thunder", "Gnomish Poultryizer", "Satchel of Dark Iron Bombs",
    "Talons of Wrath", "Warder's Waistguard", "Skulker's Leather Waistguard",
    "Elixir of Greater Fortitude", "Major Frenzy Potion", "Wicked Smoothie", "Mystic Rugged Armor Kit",
    "Ultralight Goblin Glider", "Mageweave Reagent Bag", "SAF-T Disposable Parachute", "Enchant Cloak - Agility",
    "Enchant Necklace - Strength", "Potion of Elemental Purging", "Potion of Venomous Blood" }
  local no = { "Dragonfire Potion", "Acolyte's Boots", "Brawler's Leather Belt", "Flame Gown", "Justicar's Gauntlet", "Mender's Leather Gloves",
    "Arcanite Blacksmith Hammer", "Elixir of Lesser Intellect", "Frenzy Potion", "Venomous Smoothie",
    "EZ-Thro Copper Bomb XL", "Forceful Thick Armor Kit", "Emergency Field Cloak", "Enchant Weapon - Insight",
    -- the level-50 sets (item level 55) on no BiS list, or not in a slot's 3 best
    "Black Sandals", "Golden Sandals", "Radiant Sandals", "Prowler's Leather Waistguard", "Officer's Waistguard",
    "Thorium Greatmace", "Stalker's Mail Belt", "Netherpearl Shoulders" }
  for _, n in ipairs(yes) do check(P.worthIt(byName(n)), n .. " should be worth it") end
  for _, n in ipairs(no) do
    local ok, why = P.worthIt(byName(n))
    check(not ok and type(why) == "string", n .. " should be levelling filler")
  end
  local _, why = P.worthIt(byName("Acolyte's Boots"))
  eq(why, "binds when picked up, level 17", "why not")
  _, why = P.worthIt(byName("Enchant Weapon - Insight"))
  eq(why, "an enchant learned at 140", "why not, an enchant")
  -- the short reason the Customize list shows
  local _, _, r = P.worthIt(byName("Black Sandals"))
  eq(r, "levelling gear, BoP level 50", "reason: levelling gear")
  _, _, r = P.worthIt(byName("Brilliant Wand"))
  eq(r, "on 9 specs' BiS lists", "reason: BiS")
  _, _, r = P.worthIt(byName("Talons of Wrath"))
  eq(r, "on 1 spec's BiS list", "reason: BiS below the cut")
  _, _, r = P.worthIt(byName("Gnomish Poultryizer"))
  eq(r, "endgame, BoP level 60", "reason: endgame")
  _, _, r = P.worthIt(byName("Enchant Cloak - Agility"))
  eq(r, "enchant, skill 300", "reason: enchant")
  -- a potion needing level 30 or 40 but learned at 275 and up is used at 60
  _, _, r = P.worthIt(byName("Potion of Elemental Purging"))
  eq(r, "skill 280, level 40", "reason: consumable learned at 280")
  _, _, r = P.worthIt(byName("Potion of Venomous Blood"))
  eq(r, "skill 275, level 30", "reason: consumable learned at 275")
  _, _, r = P.worthIt(byName("Dragonfire Potion"))
  eq(r, "levelling, level 35", "Dragonfire Potion: learned at 245, level 35")
  -- bind-on-pickup gear the class can never use: a priest gets no libram, idol, totem or plate; a paladin keeps the libram
  local KIND = { ["Idol of the Dream"] = { 4, 8 }, ["Libram of Holy Alacrity"] = { 4, 7 }, ["Totem of Thunder"] = { 4, 9 },
    ["Enriched Thorium Helm"] = { 4, 4 }, ["Brilliant Wand"] = { 2, 19 } }
  local kindOf = {}
  for n, k in pairs(KIND) do kindOf[byName(n).r.creates] = k end
  local savedItem, savedClass = C_Item, UnitClass
  C_Item = setmetatable({ GetItemInfoInstant = function(id)
    local k = kindOf[id]
    if k then return id, "", "", "", 0, k[1], k[2] end
  end }, { __index = savedItem })
  local CLASS = "PRIEST"
  UnitClass = function(u) if u == "player" then return CLASS, CLASS, 5 end return savedClass(u) end
  for _, n in ipairs({ "Idol of the Dream", "Libram of Holy Alacrity", "Totem of Thunder", "Enriched Thorium Helm" }) do
    local ok, why, r = P.worthIt(byName(n))
    check(not ok, n .. " should be left out for a priest")
    eq(r, "BoP, priests can't use it", n .. ": reason")
    eq(why, "binds when picked up and priests can't use it", n .. ": why not")
  end
  check(P.worthIt(byName("Brilliant Wand")), "a priest keeps the wand")
  CLASS = "PALADIN"
  check(P.worthIt(byName("Libram of Holy Alacrity")), "a paladin keeps the libram")
  check(not P.worthIt(byName("Idol of the Dream")), "a paladin gets no idol")
  C_Item, UnitClass = savedItem, savedClass
  -- every BiS entry is a bind-on-pickup Favor item
  local made = {}
  for _, t in ipairs(P.recipes()) do if t.binds == 1 and t.r then made[t.r.creates] = true end end
  for item in pairs(P.BIS) do check(made[item], "P.BIS " .. item .. " is no bind-on-pickup Favor item") end
end)

local TOTEM, THORIUM_HELM, CLOAK_AGI, INSIGHT, BLACK_SANDALS, NECK_STR, FLAME_GOWN
step("setup: Tailoring 300 and Enchanting 250 read; knows Black Sandals, Mageweave Reagent Bag and Enchant Weapon - Insight", function()
  local me = ns.me()
  BLACK_SANDALS, INSIGHT, FLAME_GOWN = byName("Black Sandals"), byName("Enchant Weapon - Insight"), byName("Flame Gown")
  TOTEM, CLOAK_AGI, NECK_STR, THORIUM_HELM = byName("Totem of Thunder"), byName("Enchant Cloak - Agility"),
    byName("Enchant Necklace - Strength"), byName("Enriched Thorium Helm")
  me.profs[TAILORING] = { rank = 300, max = 300, known = { [BLACK_SANDALS.spell] = true, [byName("Mageweave Reagent Bag").spell] = true } }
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
  eq(ns.tradePlanWindow.stepText(PLAN.nextStep, S, PLAN), "Fulfil 2 more writs for Special Deliveries (+4,000 rep, 30 Favor, once per character).", "step text")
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
  eq(n, 3, "only those")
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
  check(m.main.choice.verdict:find("^Cheapest: the recipes worth buying %(no pet or mount%), %d+g"), m.main.choice.verdict)
  check(m.main.choice.rows[1].label:find("^Only the recipes worth buying: "), m.main.choice.rows[1].label)
  eq(goals[1].goal, nil, "the recipes goal has no pet or mount")
  for _, b in ipairs(goals[1].recipes) do check(b.t.standing <= goals[1].standing, "a recipe past the goal's standing") end
  eq(m.main.buttons[2].label, "Customize selection", "the choice can be customized")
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

step("Customize selection: every Favor recipe of yours with Favor, standing and a reason; picks change the plan, saved per character, Back to suggested", function()
  local TF = ns.tradeFocus
  P.resetPicks()
  local s = P.read()
  local plan = P.compute(s)
  local sel = TF.selection(s, plan)
  local byItem = {}
  for _, r in ipairs(sel.rows) do
    byItem[r.t.item] = r
    check(r.t.skill == TAILORING or r.t.skill == ENCHANTING, "only your professions: " .. r.name)
    check(type(r.reason) == "string" and r.reason ~= "" and r.favor > 0 and P.STANDINGS[r.standing], "reason, Favor, standing: " .. r.name)
    eq(r.want, (P.worthIt(r.t)), "the rule sets the start: " .. r.name)
  end
  eq(sel.changed, 0, "no picks yet")
  eq(sel.want, #plan.buy, "wanted and not learned = the plan's recipes")
  local flame = byItem[FLAME_GOWN.item]
  check(flame and not flame.want and flame.reason:find("^levelling gear, BoP level"), "Flame Gown: " .. tostring(flame and flame.reason))
  check(byItem[BLACK_SANDALS.item].known, "learned ones are listed as learned")
  -- want the Flame Gown, don't want the Totem of Thunder
  P.setPick(FLAME_GOWN.item, true)
  P.setPick(TOTEM.item, false)
  eq(EverlookCraftChar.favorPicks[FLAME_GOWN.item], true, "saved per character")
  s = P.read()
  plan = P.compute(s)
  local buy = {}
  for _, b in ipairs(plan.buy) do buy[b.t.item] = true end
  check(buy[FLAME_GOWN.item] and not buy[TOTEM.item], "the plan buys the picks only")
  sel = TF.selection(s, plan)
  eq(sel.changed, 2, "two picks")
  check(TF.selectionLine(sel):find("^You include %d+ recipes: [%d,]+ Merchant's Favor in total, needs %a+%.$"), TF.selectionLine(sel))
  local goals = TF.goals(s, plan, { only = "recipes" })
  check(goals[1].key == "recipes" and goals[1].label:find("^Only your chosen recipes: "), goals[1].label)
  local has = false
  for _, b in ipairs(goals[1].recipes) do if b.t.item == FLAME_GOWN.item then has = true end end
  check(has, "the goal counts the picked recipe")
  -- a pick back to the rule is no pick
  P.setPick(TOTEM.item, true)
  eq(EverlookCraftChar.favorPicks[TOTEM.item], nil, "back to the rule: not saved")
  -- the window: Customize selection opens the list, Back to suggested resets, Save and plan opens the plan
  local f = rawget(_G, "EverlookCraftTradePlan")
  EverlookCraftDB.settings.tradeGoal = nil
  TF.state.picking, TF.state.customizing = true, false
  ns.tradePlanWindow.open()
  local m = TF.live(function() TF.paint(f) end)
  eq(m.main.buttons[2].label, "Customize selection", "the button in the goal step")
  m.main.buttons[2].fn()
  check(TF.state.customizing and f.focus.custom and f.focus.custom:IsShown() and not f.focus.host:IsShown(), "the list shown")
  local c = f.focus.custom
  check(c.line:GetText():find("Your own ticks: 1 recipe.", 1, true), c.line:GetText())
  check(c.line:GetText():find("^You include %d+ recipes: [%d,]+ Merchant's Favor in total, needs %a+%."), c.line:GetText())
  check(c.cost:GetText():find("^The plan for them: ") or c.cost:GetText():find("^The plan for them has no full price yet: "), "the cost line: " .. c.cost:GetText())
  -- by profession: a header each (Enchanting, Tailoring), open with its included recipes first, the rest behind a line
  local heads = {}
  for _, it in ipairs(c.items) do if it.kind == "prof" then heads[#heads + 1] = it.g.name end end
  eq(table.concat(heads, ","), "Enchanting,Tailoring", "a header per profession you have")
  local tail
  for _, g in ipairs(c.sel.groups) do if g.skill == TAILORING then tail = g end end
  check(tail.total > 0 and tail.included > 0 and tail.included < tail.total, "Tailoring: some included")
  eq(TF.groupState(tail), "mixed", "Tailoring: mixed")
  local shown, other = 0, nil
  for _, it in ipairs(c.items) do
    if it.g == tail and it.kind == "recipe" then shown = shown + 1; check(it.r.want and not it.r.known, "only the included show first: " .. it.r.name) end
    if it.g == tail and it.kind == "other" then other = it end
  end
  eq(shown, tail.included, "the included Tailoring recipes")
  check(other and other.n == #tail.rows - tail.included, "the rest behind Show the other N recipes")
  check(#c.items < #sel.rows, "fewer lines than recipes: " .. #c.items)
  -- a row: the item's icon, the game's tooltip of what it makes, an Include tick box
  -- the row frame showing the first line that matches (scrolled to it: the mock's list may show one row)
  local function rowFor(pred)
    for i, it in ipairs(c.items) do
      if pred(it) then
        c.list:ScrollTo(i)
        for _, r in ipairs(c.list.rows) do if r.item == it then return r end end
      end
    end
  end
  local row = rowFor(function(it) return it.kind == "recipe" end)
  local rec = row and row.item.r
  check(row, "a recipe row"); check(row.icon:IsShown(), "icon shown"); check(row.box:IsShown(), "box shown"); eq(row.box.label:GetText(), "Include", "label")
  eq(row.box.state, true, "ticked: included")
  check(rec.item == (rec.t.r.creates ~= 0 and rec.t.r.creates or rec.t.item), "the tooltip shows what it makes")
  row.icon:GetScript("OnEnter")(row.icon)
  check(GameTooltip:IsShown(), "the item tooltip")
  row.icon:GetScript("OnLeave")(row.icon)
  -- a click on the row leaves it out; the row stays where it was, dimmed; the summary and cost follow
  local lineBefore = c.line:GetText()
  local n = #c.items
  row:GetScript("OnClick")(row, "LeftButton")
  check(not P.wanted(rec.t), "the click left it out")
  eq(#c.items, n, "the row stays")
  eq(row.item.r.t, rec.t, "in its place")
  eq(row.box.state, false, "unticked")
  check(row.name:GetAlpha() < 1, "dimmed")
  check(c.line:GetText() ~= lineBefore, "the summary follows")
  row.box:GetScript("OnClick")(row.box)
  check(P.wanted(rec.t), "the tick box includes it again")
  -- Shift-click links it and doesn't tick
  local linked
  local oldShift, oldInsert = IsShiftKeyDown, ChatEdit_InsertLink
  IsShiftKeyDown, ChatEdit_InsertLink = function() return true end, function(l) linked = l end
  row:GetScript("OnClick")(row, "LeftButton")
  IsShiftKeyDown, ChatEdit_InsertLink = oldShift, oldInsert
  check(linked and P.wanted(rec.t), "Shift-click: a link, no tick")
  -- the whole profession: out, back to the suggested, saved with the picks
  local isTail = function(it) return it.kind == "prof" and it.g.skill == TAILORING end
  local head = rowFor(isTail)
  head.box:GetScript("OnClick")(head.box)
  eq(EverlookCraftChar.favorPicks["skill:" .. TAILORING], false, "Tailoring left out, saved per character")
  s = P.read(); plan = P.compute(s)
  for _, b in ipairs(plan.buy) do check(b.t.skill ~= TAILORING, "no Tailoring in the plan: " .. P.name(b.t)) end
  for _, g in ipairs(c.sel.groups) do if g.skill == TAILORING then eq(TF.groupState(g), false, "unticked"); eq(g.favor, 0, "no Favor") end end
  local goals = TF.goals(s, plan, { only = "recipes" })
  if goals[1] and goals[1].key == "recipes" then
    for _, b in ipairs(goals[1].recipes) do check(b.t.skill ~= TAILORING, "the goal has no Tailoring") end
  end
  -- one recipe of a left-out profession can still be included
  P.setPick(FLAME_GOWN.item, true)
  check(P.wanted(FLAME_GOWN), "a recipe's own tick wins over the profession")
  P.setPick(FLAME_GOWN.item, false)
  eq(EverlookCraftChar.favorPicks[FLAME_GOWN.item], nil, "back to the profession's: no pick")
  TF.paintCustom(f, true)
  head = rowFor(isTail)
  head.box:GetScript("OnClick")(head.box)
  eq(EverlookCraftChar.favorPicks["skill:" .. TAILORING], nil, "Tailoring back")
  for _, g in ipairs(c.sel.groups) do if g.skill == TAILORING then eq(g.included, g.suggested, "the suggested ones") end end
  -- the chevron: a click on the header hides the profession's recipes
  n = #c.items
  head = rowFor(isTail)
  head:GetScript("OnClick")(head, "LeftButton")
  check(#c.items < n, "Tailoring closed")
  head = rowFor(isTail)
  head:GetScript("OnClick")(head, "LeftButton")
  eq(#c.items, n, "and open again")
  -- a tick costs little: the summary and the plan's numbers again
  local t0 = os.clock()
  row = rowFor(function(it) return it.kind == "recipe" and not it.r.known end)
  for _ = 1, 6 do row.box:GetScript("OnClick")(row.box) end
  local ms = (os.clock() - t0) * 1000 / 6
  print(("         a tick: %.1f ms"):format(ms))
  check(ms < 250, "a tick took " .. ms .. " ms")
  -- Save and plan: with your own ticks, the plan for them opens (the "recipes" goal), with a Saved card
  P.setPick(FLAME_GOWN.item, true)
  check(P.customized(), "a tick of your own")
  local card
  local keepCheer = ns.cheer
  ns.cheer = function(x) card = x end
  c.done:GetScript("OnClick")(c.done)
  ns.cheer = keepCheer
  eq(EverlookCraftDB.settings.tradeGoal, "recipes", "Save and plan: your chosen recipes are the goal")
  check(not TF.state.customizing and not TF.state.picking and f.focus.host:IsShown() and not c:IsShown(), "the plan shown")
  check(card and card.title == "Saved" and card.who:find("^Planning your %d+ chosen recipe"), "the Saved card: " .. tostring(card and card.who))
  m.main.buttons[2].fn()
  P.setPick(FLAME_GOWN.item, false)
  c.reset:GetScript("OnClick")(c.reset)
  check(not P.customized(), "Back to suggested: no picks, no profession left out")
  check(not c.reset:IsEnabled(), "nothing to reset")
  c.done:GetScript("OnClick")(c.done)
  check(not TF.state.customizing and f.focus.host:IsShown() and not c:IsShown(), "Save and plan with no ticks: back to the goals")
  TF.state.picking = false
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("Crate Return: receipts fill the reputation the writs can't give, at the scribe's named spot, with the Favor trade-off", function()
  local TF, W = ns.tradeFocus, ns.writs
  -- no writs left on the auction house: only the one-time quests and the receipts
  local wp = W.plan({}, 1000, { have = function() return 0 end, qty = function() return 100 end, steps = {},
    receipt = { crate = 250000, crateGold = 5000, favorGold = 15 * 300 } })
  eq(wp.receipts, 20, "1,000 rep: 20 receipts")
  eq(wp.receiptFavor, 300, "300 Favor")
  eq(wp.rep, 1000, "the reputation")
  eq(wp.gold, 20 * 5000, "the crates' gold (the Favor is bought with crates in the Favor plan)")
  eq(wp.buy[1][1], 250000, "the empty crates on the AH list"); eq(wp.buy[1][2], 20, "20 of them")
  -- a writ cheaper per reputation goes first
  local cheap = { w = { id = 1, quest = 1, rep = 300, item = 2, n = 1, map = 1433, x = 1, y = 1, seen = true }, writ = { cost = 0, how = "owned", have = 1 },
    item = { id = 2, n = 1, unit = 100, how = "ah", have = 0, buy = 1 } }
  local wp2 = W.plan({ cheap }, 1000, { have = function(id) return id == 1 and 1 or 0 end, qty = function() return 100 end, steps = {},
    receipt = { crate = 250000, crateGold = 5000, favorGold = 4500 } })
  eq(wp2.writs, 1, "the writ first"); eq(wp2.receipts, 14, "then 14 receipts for the last 700")
  -- in the path: the scribe named with zone and coordinates and a Map button, the Favor trade-off, the hand-in
  EverlookDBAuctionsAPI = { version = 2, price = function() return 10000, 600, 50, 3 end, addShoppingList = function() return true, true end }
  local s = P.read()
  local plan = P.compute(s)
  local goals = TF.goals(s, plan, { only = "pet", wrows = {}, receipt = { crate = 250000, crateGold = 5000, favorGold = 4500 } })
  local g
  for _, x in ipairs(goals) do if x.key == "pet" then g = x end end
  check(g and g.wp.receipts > 0, "the pet goal takes receipts when no writ is left")
  eq(g.favorNeed, math.max(0, g.favor + g.wp.receiptFavor - s.favor - g.wp.favor), "the receipts' Favor is in the Favor to get")
  local steps = TF.steps(s, plan, g)
  local at = {}
  for i, e in ipairs(steps) do at[e.key] = at[e.key] or i end
  check(at.receipts and at.crateReturn and at.crates and at.crates < at.receipts and at.receipts < at.crateReturn, "crates, then receipts, then the hand-in")
  local r = steps[at.receipts]
  check(r.text:find("Dianne Softstep, Redridge Mountains 9.0 76.6", 1, true), r.text)
  check(r.pin, "a Map button")
  check(r.body:find("doesn't go to recipes", 1, true) and r.body:find("per 1,000 rep", 1, true), r.body)
  check(steps[at.crateReturn].text:find("Marcy Baker", 1, true), steps[at.crateReturn].text)
  local c = steps[at.crates]
  check(c.body:find("Favor only comes from crates; writs give reputation.", 1, true) and c.body:find("for the Packmule Treat", 1, true), c.body)
  EverlookDBAuctionsAPI = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("a new character at Neutral, Tailoring and Alchemy, the recipes: the three quests to Honored, the 3 cheapest opened writs it hasn't done, no sealed writ, no receipt", function()
  local TF, W = ns.tradeFocus, ns.writs
  local ALCHEMY = 171
  local me = ns.me()
  local savedProfs = me.profs
  me.profs = { [TAILORING] = { rank = 300, max = 300, known = {} }, [ALCHEMY] = { rank = 300, max = 300, known = {} } }
  DONE, LOG, REP, FAVOR = {}, {}, { [2586] = 0 }, 0
  P.resetPicks()
  -- the writs: 50g each, but four Journeyman writs at 1g (one of them done by this character) and an Artisan writ at
  -- 1g 50s, cheaper per reputation than the 1g ones but dearer in gold; every item 1g; sealed writs at 1 copper
  local PRICE = {}
  EverlookDBAuctionsAPI = { version = 2,
    price = function(id)
      if ns.DATA.writ.sealed[id] then return 1, 600, 50, 3 end
      if PRICE[id] then return PRICE[id], 600, 5, 3 end
      if W.get(id) then return 500000, 600, 5, 3 end
      return 10000, 600, 50, 3 end,
    addShoppingList = function() return true, true end }
  ns.stock.memo = nil
  local journey, artisan = {}, nil
  for _, w in ipairs(W.all()) do
    local ok = w.map and w.rep and W.forSide(w, "a") and (w.level or 0) <= 60 and W.evaluate(w).item.how == "ah"
    if ok and w.tier == 2 and #journey < 4 then journey[#journey + 1] = w end
    if ok and w.tier == 4 and not artisan then artisan = w end
  end
  check(#journey == 4 and artisan, "test writs")
  for _, w in ipairs(journey) do PRICE[w.id] = 10000 end
  PRICE[artisan.id] = 15000
  DONE[journey[1].quest] = true
  check(W.evaluate(artisan).perRep < W.evaluate(journey[2]).perRep, "the Artisan writ is cheaper per reputation")
  local s = P.read()
  eq(s.value, 0, "Neutral 0"); check(not s.quests.label and not s.quests.hired and not s.quests.special, "no quest done")
  local plan = P.compute(s)
  eq(plan.chainLeft, 2000 + 3000 + 4000, "the three quests")
  eq(W.STARTS[6], 9000, "Honored at 9,000 from Neutral")
  local goals = TF.goals(s, plan, { only = "recipes" })
  local g = goals[1]
  eq(g.key, "recipes", "the recipes goal"); eq(g.standing, 6, "needs Honored"); eq(g.repNeed, 9000, "9,000 reputation")
  check(not g.unpriced, "priced: " .. tostring(g.unpriced))
  -- exactly the three quests: You're Hired! with the Shipping Label, then Special Deliveries with 3 writs; no receipt
  local keys = {}
  for _, x in ipairs(g.wp.steps) do keys[#keys + 1] = x.step.key end
  eq(table.concat(keys, ","), "hired,special", "the quests the plan takes")
  eq(g.wp.steps[1].crates, 4, "the Shipping Label's crate and 3 more"); eq(g.wp.steps[1].rep, 5000, "+2,000 and +3,000")
  eq(g.wp.steps[2].rep, 4000, "+4,000")
  eq(g.wp.writs, 3, "3 writs"); eq(g.wp.receipts, 0, "no Crate Return")
  local writRep = 0
  for _, p in ipairs(g.wp.picks) do writRep = writRep + p.rep end
  eq(g.wp.rep - writRep, 9000, "the quests alone make Honored")
  eq(g.wp.favor, 50 + 25 + 30, "the quests' Favor, the Shipping Label's too")
  -- the writs: the 3 cheapest in gold, opened, not the one done, not the Artisan writ
  local picked = {}
  for _, p in ipairs(g.wp.picks) do picked[p.res.w.id] = true end
  check(picked[journey[2].id] and picked[journey[3].id] and picked[journey[4].id], "the three 1g writs")
  check(not picked[journey[1].id], "the done writ is skipped")
  check(not picked[artisan.id], "cheaper per reputation, but dearer in gold")
  local buy = TF.merge(g.wp.buy, g.fp.buy)
  local writsOnList = 0
  for _, it in ipairs(buy) do
    check(not ns.DATA.writ.sealed[it[1]], "a sealed writ on the AH list: " .. it[1])
    if W.get(it[1]) then writsOnList = writsOnList + it[2]; check(picked[it[1]], "a writ the plan didn't pick: " .. it[1]) end
  end
  eq(writsOnList, 3, "3 opened writs on the AH list")
  -- the path: the AH, the Shipping Label, You're Hired!, the other crates, Special Deliveries, the 3 writs, the recipes
  local steps = TF.steps(s, plan, g)
  local order = {}
  for _, e in ipairs(steps) do if order[#order] ~= e.key then order[#order + 1] = e.key end end
  eq(table.concat(order, ","), "ah,label,hired,crates,special,writ,recipe", "the steps")
  local at = {}
  for _, e in ipairs(steps) do at[e.key] = at[e.key] or e end
  local MARCY = "Marcy Baker, Redridge Mountains 9.6 70.9"
  eq(at.label.text, "Fill 1 Waylaid Crate and hand it in to " .. MARCY .. ": Shipping Label, +2,000 rep.", "step: Shipping Label")
  eq(at.hired.text, "Take You're Hired! from " .. MARCY .. " and hand in 3 more crates: +3,000 rep.", "step: You're Hired!")
  eq(at.crates.text, ("Fill %d more Waylaid Crates and hand them in to %s: %s Favor from all %d crates."):format(g.fp.crates - 4,
    MARCY, ns.writsWindow.commas(g.fp.favor), g.fp.crates), "step: the crates")
  eq(at.special.text, "Take Special Deliveries from " .. MARCY .. " and fulfil 3 writs: +4,000 rep, and you are Honored.", "step: Special Deliveries")
  check(at.special.body:find("once per character", 1, true) and at.special.body:find("never sealed", 1, true), at.special.body)
  for _, k in ipairs({ "label", "hired", "crates", "special" }) do check(at[k].npc, k .. ": a Map button") end
  for i = 1, math.min(#steps, 9) do print(("         %d. %s"):format(i, steps[i].text)) end
  for _, e in ipairs(steps) do
    if e.key == "writ" then check(e.pin and e.body:find("once per character", 1, true), "writ: " .. e.body) end
  end
  me.profs = savedProfs
  P.resetPicks()
  EverlookDBAuctionsAPI = nil
  ns.stock.memo = nil
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

print(("tradeplan: %d passed, %d failed"):format(passes, #failures))
return #failures
