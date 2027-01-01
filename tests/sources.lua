-- Offline tests for where a pattern is sold and the pins that say what they are for (against wowmock.lua, in their
-- own Lua state): Pattern: Azure Silk Cloak's vendors from the data (with their side, town and the way there), the
-- guide's pattern row, the far stop and the route without it, and the map pin's words in TomTom, the game's pin
-- tooltip, the chat line and the card.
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

local TAILORING, AZURE_CLOAK, AZURE_PATTERN = 197, 8786, 7089
local JUNHA, BRIENNA, NORVIN = 6574, 6576, 251997
local said = {}

step("loads", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  ns.settings().vendorStops = true -- these check the vendor route; the one-trip picks are checked below
  ns.print = function(s) said[#said + 1] = s end
  EverlookDBAuctionsAPI = { version = 2, price = function(id)
    local it = ns.DATA.items[id]
    if id == AZURE_PATTERN or id >= 999000 then return nil end
    return math.max(5, (it and it[4] or 0) * 3 + (id * 7919) % 2000), 1800, 40
  end }
  ns.settings().useAuctions = true
end)

step("data: Pattern: Azure Silk Cloak is sold by Jun'ha, Brienna Starglow and Norvin Alderman, not called a drop", function()
  local ri = ns.DATA.recipeItems[AZURE_PATTERN]
  local got = {}
  for i = 1, #ri[2], 2 do got[ri[2][i]] = ri[2][i + 1] end
  eq(got[JUNHA], 1, "Jun'ha, limited")
  eq(got[BRIENNA], 1, "Brienna Starglow, limited")
  check(got[NORVIN] ~= nil, "Norvin Alderman (a WoW Forever vendor, players' recordings)")
  eq(ri[1], 1500, "15s")
  eq(ns.DATA.items[AZURE_PATTERN][6], "pattern", "kind")
  eq(ns.DATA.npcs[BRIENNA][2], "a", "Brienna serves the Alliance")
  eq(ns.DATA.npcs[NORVIN][2], "?", "Norvin's side isn't known")
  eq(ns.DATA.towns[BRIENNA], "Thalanaar", "her town: the flight point next to her")
  eq(ns.DATA.towns[JUNHA], "Hammerfall", "Jun'ha's")
  eq(ns.sources.npcPlace(BRIENNA), "Brienna Starglow, Thalanaar (Feralas)", "in words")
  eq(ns.DATA.world[BRIENNA][1], 1, "Kalimdor")
end)

-- a trainer in Stormwind, one in Orgrimmar
local function trainerIn(map, side)
  for id, n in pairs(ns.DATA.npcs) do
    if n[3] == map and n[2] == side then
      for _, rk in pairs(ns.DATA.ranks[TAILORING]) do for _, t in ipairs(rk[5]) do if t == id then return id end end end
    end
  end
end

step("Alliance: Brienna Starglow, a far stop from Stormwind; Norvin in the tooltip, side not known; Horde: Jun'ha", function()
  local sw = assert(trainerIn(1453, "a"), "a Stormwind tailoring trainer")
  local r = ns.plans.recipe(TAILORING, AZURE_CLOAK)
  local info = ns.sources.pattern(r, sw)
  eq(info.vendor, BRIENNA, "your side's vendor")
  check(info.far and info.minutes == ns.sources.OTHER_CONTINENT, "another continent: far, " .. tostring(info.minutes))
  local pt = ns.sources.patternText(r, info, "Pattern: Azure Silk Cloak")
  check(pt.texts[1]:find("^Buy Pattern: Azure Silk Cloak from Brienna Starglow, Thalanaar %(Feralas%)"), pt.texts[1])
  local tip = table.concat(pt.lines, "\n")
  check(tip:find("Norvin Alderman, Alterac Mountains (side not known)", 1, true), tip)
  check(tip:find("Limited stock", 1, true), "limited said")
  check(tip:find("Not on the auction house", 1, true) == nil, "a vendor: no 'pick another'")
  FACTION = "Horde"
  local og = assert(trainerIn(1454, "h"), "an Orgrimmar tailoring trainer")
  info = ns.sources.pattern(r, og)
  eq(info.vendor, JUNHA, "the Horde's vendor")
  FACTION = "Alliance"
end)

step("no vendor for your side and none on the AH: says so, and where the other side buys it", function()
  local fake = 999001
  ns.DATA.recipeItems[fake] = { 1000, { JUNHA, 1 } }
  ns.DATA.items[fake] = { "Pattern: Test Robe", 1, 134939, nil, 2, "pattern", {} }
  local r = { spell = 1, name = "Test Robe", item = fake }
  local info = ns.sources.pattern(r, nil)
  check(info.vendor == nil and #info.otherSide == 1, "only the Horde's")
  local pt = ns.sources.patternText(r, info, "Pattern: Test Robe")
  check(pt.warn and pt.texts[1]:find("not sold to Alliance; a Horde alt can buy it", 1, true), pt.texts[1])
  local tip = table.concat(pt.lines, "\n")
  check(tip:find("Jun'ha, Hammerfall (Arathi Highlands)", 1, true), tip)
  check(tip:find("pick another recipe", 1, true), "what to do instead: " .. tip)
  -- on the auction house: how many and the price
  local old = EverlookDBAuctionsAPI.price
  EverlookDBAuctionsAPI.price = function(id) if id == fake then return 1480, 600, 3 end return old(id) end
  info = ns.sources.pattern(r, nil)
  pt = ns.sources.patternText(r, info, "Pattern: Test Robe")
  tip = table.concat(pt.lines, "\n")
  check(tip:find("Or on the AH: 3 listed, ", 1, true) and tip:find("(10 min ago)", 1, true), tip)
  EverlookDBAuctionsAPI.price = old
  ns.DATA.recipeItems[fake], ns.DATA.items[fake] = nil, nil
end)

step("the planner: a far pattern costs its travel (to choose by), never in the totals", function()
  local sw = trainerIn(1453, "a")
  local r = ns.plans.recipe(TAILORING, AZURE_CLOAK)
  local c, m = ns.sources.travelCost(r, sw, "a", 1)
  eq(m, 25, "minutes")
  eq(c, 25000, "2g 50s at 1g per 10 minutes")
  eq(ns.sources.travelCost(r, sw, "a", 3), 75000, "valued like your time")
  eq(ns.sources.travelCost({ spell = 1, item = 0 }, sw, "a", 1), 0, "a trainer recipe: nothing")
end)

local function rowsFor(from, to)
  MOCK.skills[2][3], MOCK.skills[2][4] = from, 150
  local me = ns.me()
  me.profs[TAILORING] = { rank = from, max = 150, known = {}, at = time() }
  me.bags = {}
  local rt = assert(ns.plans.calculate(TAILORING, to, from))
  ns.guide.open(TAILORING)
  return ns.guide.rows(rt, from), rt
end

local whoSteps
step("Who at 140 (Alliance, Stormwind, 1g per 10 min): \"Avoid patterns that need a long trip\" on, no Azure Silk Cloak", function()
  ns.settings().timeGold = 1
  eq(ns.settings().avoidFarPatterns, true, "on by default")
  eq(ns.sources.bop(AZURE_PATTERN), true, "Pattern: Azure Silk Cloak binds on pickup (Binds.lua)")
  eq(ns.sources.home("a").name, "Stormwind", "the city you start from")
  local _, rt = rowsFor(140, 150)
  local names = {}
  for _, st in ipairs(rt.steps) do
    local r = ns.plans.recipe(TAILORING, st.spell)
    names[#names + 1] = ("%d-%d %s"):format(st.from, st.to, r and r.name or "?")
    check(st.spell ~= AZURE_CLOAK, "no Azure Silk Cloak: " .. table.concat(names, "; "))
  end
  whoSteps = table.concat(names, "; ")
  print("         route 140-150: " .. whoSteps)
  eq(rt.patternCosts, 1, "costed the v0.28.1 way")
  eq(rt.avoidFar, true, "with the setting on")
  local extra, c = ns.sources.planExtra(ns.plans.recipe(TAILORING, AZURE_CLOAK), { side = "a", home = ns.sources.home("a"), goldPer10 = 1, summon = 30000, avoid = true })
  check(extra >= ns.sources.AVOID, "put last: " .. tostring(extra))
  eq(c.minutes, 25, "Thalanaar is another continent from Stormwind")
end)

-- the route 140-160 with the pattern: the other recipes up to 150 left out until the route takes it
local function forcePattern()
  EverlookCraftChar.skipped[TAILORING] = {}
  for _ = 1, 40 do
    local got = ns.plans.calculate(TAILORING, 160, 140)
    local has = false
    for _, st in ipairs(got.steps) do
      if st.spell == AZURE_CLOAK then has = true elseif st.from < 150 then EverlookCraftChar.skipped[TAILORING][st.spell] = true end
    end
    if has then break end
  end
  local kept = ns.plans.saved(TAILORING)
  local hasIt = false
  for _, st in ipairs(kept.steps) do if st.spell == AZURE_CLOAK then hasIt = true end end
  check(hasIt, "the route takes the pattern")
  return kept
end

local function plainText(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function find(rows, fn) for _, row in ipairs(rows) do if fn(row) then return row end end end

step("setting off, the pattern on the route: the banner on top, first in Prep in orange, bought on the trip", function()
  ns.settings().avoidFarPatterns = false
  local kept = forcePattern()
  eq(kept.avoidFar, false, "planned with the setting off")
  ns.guide.openSteps = true
  local rows = ns.guide.rows(kept, 140)
  local first = find(rows, function(r) return r.kind == "pat" end)
  check(first and first.c.item == AZURE_PATTERN and first.c.farOnly, "the pattern row, only a far vendor has it")
  -- Prep's first row under its heading is the pattern
  local k
  for j, r in ipairs(rows) do if r.kind == "head" and r.text:find("^Prep") then k = j break end end
  eq(rows[k + 1].kind, "pat", "first thing in Prep")
  local v = find(rows, function(r) return r.kind == "patverdict" end)
  check(v.text:find("^Only from the vendor %(binds on pickup%)"), v.text)
  check(not v.check, "binds on pickup: no AH to check, no gate")
  local ah = find(rows, function(r) return r.kind == "patopt" and r.opt.key == "ah" end)
  eq(ah.opt.detail, "not sold on the AH (binds on pickup)", "the AH line")
  local bring = find(rows, function(r) return r.kind == "item" and r.mode == "pattern" end)
  check(bring and bring.onVendor == 1 and bring.covered, "bought from its vendor on the way")
  local learn = find(rows, function(r) return r.kind == "learn" and r.l.pat end)
  check(learn and learn.l.pat.item == AZURE_PATTERN, "the trip's Learn row is the pattern's")
  check(find(rows, function(r) return r.farStop end), "the far stop")
  check(find(rows, function(r) return r.dest and r.text:find("Thalanaar (Feralas) (pattern)", 1, true) end), "the trip goes there first")
  ns.guide.render()
  local b = EverlookCraftGuide.banner
  check(b:IsShown(), "the banner")
  local t = b.text:GetText()
  check(t:find("This route needs Pattern: Azure Silk Cloak:", 1, true) and t:find("binds on pickup, only sold by Brienna Starglow in Thalanaar (Feralas) (about 25 min from Stormwind)", 1, true), t)
  check(b.why:GetText():find("was off", 1, true), b.why:GetText())
  check(b.map:IsShown() and b.skip:IsShown(), "Map and New route without it")
end)

step("setting on, no other recipe for 140-150: kept, and the banner says why", function()
  ns.settings().avoidFarPatterns = true
  local kept = forcePattern()
  eq(kept.avoidFar, true, "planned with the setting on")
  ns.guide.rows(kept, 140)
  ns.guide.render()
  local why = EverlookCraftGuide.banner.why:GetText()
  check(why:find("^Kept: no other recipe you can learn gives points at 1%d%d%-1%d%d"), why)
  -- the planner's summary says it before you start
  local far = ns.sources.farOnlyIn(kept)
  eq(far[1] and far[1].item, AZURE_PATTERN, "the planner's summary sees it")
end)

step("a pattern you can buy on the AH (not bind on pickup): the options side by side and one verdict", function()
  local S = ns.sources
  local r = ns.plans.recipe(TAILORING, AZURE_CLOAK)
  local home = S.home("a")
  local base = { side = "a", home = home, goldPer10 = 1, summon = 30000 }
  local function with(t) local o = {} for k2, v2 in pairs(base) do o[k2] = v2 end for k2, v2 in pairs(t) do o[k2] = v2 end return o end
  -- 1g 80c on the AH, 10 min ago: the AH wins against 15s + 25 min (2g 65s) and the summon (3g 65s)
  local c = S.cost(r, with({ ah = { price = 18000, qty = 3, age = 600 } }))
  eq(c.pick, "ah", "the AH")
  eq(c.walk, 1500 + 25000, "15s + 25 min at 1g per 10 min")
  eq(c.summonTotal, 1500 + 30000 + 5000, "15s + 3g + 5 min")
  local ol = S.optionLines(c)
  eq(ol.lines[1].detail, "3 listed, 10 min ago", "the AH line")
  eq(plainText(ol.lines[1].right), "1g 80s", "its price")
  check(ol.lines[1].pick and not ol.lines[2].pick, "the AH ticked")
  eq(plainText(ol.lines[2].detail), "Brienna Starglow, Thalanaar: 15s + ~25 min", "the vendor line")
  eq(plainText(ol.lines[2].right), "2g 65s", "what it comes to with your time")
  eq(ol.lines[3].label, "Summon", "the summon line")
  eq(plainText(ol.verdict), "Buy it on the AH: saves the ~25 min trip for 1g 65s more", "the verdict")
  eq(plainText(S.bothText(c)), "Get it on the AH (1g 80s) or from Brienna Starglow, Thalanaar (Feralas) (15s, ~25 min away)", "both ways")
  -- dearer on the AH than the trip: the vendor, and by how much
  c = S.cost(r, with({ ah = { price = 40000, qty = 1, age = 600 } }))
  eq(c.pick, "vendor", "the vendor")
  eq(plainText(S.optionLines(c).verdict), "Buy it from the vendor: saves 1g 35s even with the trip", "why the vendor")
  -- no AH price, or one from days ago: check the AH first
  eq(S.cost(r, with({})).pick, "check", "not seen")
  eq(S.cost(r, with({ ah = { price = 18000, age = 3 * 86400 } })).pick, "check", "3 days old")
  eq(S.optionLines(S.cost(r, with({}))).verdict, "Check the AH first: it may save the ~25 min trip", "the check")
  -- searched, none seen: the vendor; your pick: the vendor
  local none = S.cost(r, with({ searched = 60 }))
  eq(none.pick, "vendor", "none on the AH")
  eq(S.optionLines(none).lines[1].detail, "none seen (you searched 1 min ago)", "said so")
  local any = S.cost(r, with({ anyway = true }))
  check(any.pick == "vendor" and any.anyway, "go to the vendor anyway")
  -- binds on pickup: never a check
  eq(S.cost(r, with({ bop = true })).pick, "vendor", "binds on pickup")
  -- under "Buy patterns on the AH when under" (10g): the AH by default even when the trip is a little cheaper (the
  -- Rage Potion case: 80s on the AH, 51s + a trip); the verdict still says what the trip would save; unticked: vendor
  local cheap = S.cost(r, with({ ah = { price = 40000, qty = 1, age = 600 }, ahUnder = 100000 }))
  check(cheap.pick == "ah" and cheap.cheapAH, "under 10g: the AH")
  eq(plainText(S.optionLines(cheap).verdict), "Buy it on the AH: 1g 35s more than the vendor with the trip, and no trip", "says what it costs")
  eq(S.cost(r, with({ ah = { price = 40000, qty = 1, age = 600 }, ahUnder = 100000, useAH = false })).pick, "vendor", "unticked: the vendor")
  eq(S.cost(r, with({ ah = { price = 18000, qty = 1, age = 600 }, useAH = false })).pick, "vendor", "unticked wins over the cheaper AH too")
  eq(S.cost(r, with({ ah = { price = 150000, qty = 1, age = 600 }, ahUnder = 100000 })).pick, "vendor", "15g: not cheap, the trip")
  -- route choice: the cheapest of the three, less the vendor's price
  eq(S.planExtra({ item = 0 }, base), 0, "no pattern")
end)

step("the AH check is a must: no AH price keeps Prep and the trip open until you look or pick the vendor", function()
  ns.BINDS[AZURE_PATTERN] = 0 -- as if it could be sold
  local kept = ns.plans.saved(TAILORING)
  local rows = ns.guide.rows(kept, 140)
  local pat = find(rows, function(r) return r.kind == "pat" end)
  eq(pat.c.pick, "check", "no AH price: check it")
  check(ns.guide.prep.left >= 1, "a prep to-do")
  local v = find(rows, function(r) return r.kind == "patverdict" end)
  check(v.check and v.text:find("^Check the AH first"), v.text)
  check(find(rows, function(r) return r.patSearch end).text:find("At the auction house:|r search Pattern: Azure Silk Cloak", 1, true), "what to do at the AH")
  local head = find(rows, function(r) return r.tripHead end)
  check(not head.packed, "the trip isn't Ready to go")
  local bring = find(rows, function(r) return r.kind == "item" and r.mode == "pattern" end)
  check(not bring.covered, "the pattern is missing from Bring")
  check(not find(rows, function(r) return r.dest and r.text:find("Thalanaar", 1, true) end), "no trip to the vendor before the AH is checked")
  -- "Go to the vendor anyway": decided; it is bought on the trip
  ns.guide.patternPick(AZURE_PATTERN, "anyway", true)
  rows = ns.guide.rows(kept, 140)
  pat = find(rows, function(r) return r.kind == "pat" end)
  eq(pat.c.pick, "vendor", "your pick")
  check(find(rows, function(r) return r.kind == "patverdict" end).anyway, "with a way back")
  check(find(rows, function(r) return r.kind == "item" and r.mode == "pattern" end).covered, "covered: bought on the way")
  ns.guide.patternPick(AZURE_PATTERN, "anyway", false)
  -- a fresh AH price: the AH; it goes on the shopping list at that price
  local old = EverlookDBAuctionsAPI.price
  EverlookDBAuctionsAPI.price = function(id) if id == AZURE_PATTERN then return 18000, 600, 3 end return old(id) end
  rows = ns.guide.rows(kept, 140)
  pat = find(rows, function(r) return r.kind == "pat" end)
  eq(pat.c.pick, "ah", "the AH")
  eq(pat.right, "buy on the AH", "its status")
  local sent
  EverlookDBAuctionsAPI.version = 9
  EverlookDBAuctionsAPI.addShoppingList = function(name, items) sent = items return true, true end
  ns.guide.send()
  local got
  for _, it in ipairs(sent or {}) do if it[1] == AZURE_PATTERN then got = it end end
  check(got and got[2] == 1 and got.planned.each == 18000, "on the AH list at 1g 80s")
  EverlookDBAuctionsAPI.addShoppingList, EverlookDBAuctionsAPI.version = nil, 2
  -- the pattern in your bags: ticked, the Learn row says so, the trip is packed for it
  local me = ns.me()
  me.bags[AZURE_PATTERN] = 1
  rows = ns.guide.rows(kept, 140)
  check(find(rows, function(r) return r.kind == "item" and r.mode == "pattern" end).have == 1, "in your bags")
  me.bags[AZURE_PATTERN] = nil
  -- bought on the AH, in the mailbox (EverlookDB Inventory counts the purchase as mail on its way): owned, no vendor
  -- stop, the Learn row says to take it from the mailbox
  EverlookInventoryAPI = { version = 6, count = function(id)
      local n = id == AZURE_PATTERN and 1 or 0
      return { chars = { { me = true, here = true, name = "Me", bags = (me.bags[id] or 0), bank = 0, reagents = 0, mail = 0, incoming = n, ah = 0 } } }
    end, owned = function() return {} end, bagsOf = function() return {} end, chars = function() return {} end, onChange = function() end }
  rows = ns.guide.rows(kept, 140)
  local pb = find(rows, function(r) return r.kind == "item" and r.mode == "pattern" end)
  check(pb.inMail == 1 and pb.covered, "the pattern: in your mailbox")
  check(find(rows, function(r) return r.kind == "pat" end).done, "Prep: got it")
  check(not find(rows, function(r) return r.dest and r.text:find("Thalanaar", 1, true) end), "no vendor stop")
  local keepTO, keepOS, keepRows = ns.guide.tripsOpen, ns.guide.openSteps, ns.settings().guideRows
  ns.guide.tripsOpen, ns.guide.openSteps = true, true
  ns.guide.open(TAILORING); ns.settings().guideRows = 80; ns.guide.render()
  local learnText
  for i, v in ipairs(ns.guide.view) do
    if v.kind == "learn" and v.l.pat then learnText = EverlookCraftGuide.rows[i].name:GetText() end
  end
  check(learnText and learnText:find("from the pattern in your mailbox", 1, true), "Learn row: " .. tostring(learnText))
  -- the step card, when you don't know the recipe: the way to learn it is its button, never a dead Craft
  local azure = ns.recipeBySpell(8786)
  ns.guide.pcMemo = nil
  local la = ns.guide.learnAction(azure)
  eq(la.kind, "mail", "in the mailbox"); eq(la.text, "Take the pattern from your mailbox", "its text")
  me.bags[AZURE_PATTERN] = 1
  ns.guide.pcMemo = nil
  la = ns.guide.learnAction(azure)
  eq(la.kind, "use", "in the bags: the button uses it"); eq(la.item, AZURE_PATTERN, "the pattern")
  me.bags[AZURE_PATTERN] = nil
  ns.guide.pcMemo = nil
  local cloak = ns.recipeBySpell(3861)
  la = ns.guide.learnAction(cloak)
  check(la.kind == "trainer" and la.npc and la.text:find("^Learn from "), "a trainer recipe: " .. la.text)
  ns.settings().guideRows, ns.guide.tripsOpen, ns.guide.openSteps = keepRows, keepTO, keepOS
  EverlookInventoryAPI = nil
  ns.guide.rows(kept, 140)
  EverlookDBAuctionsAPI.price = old
  ns.BINDS[AZURE_PATTERN] = 1
end)

step("a pattern row is the pattern: its tooltip, Shift+click searches it at the AH (or links it), Ctrl+click", function()
  local kept = ns.plans.saved(TAILORING)
  ns.guide.offset = 0
  ns.guide.render()
  local row
  for _, r in ipairs(EverlookCraftGuide.rows) do if r:IsShown() and r.row and r.row.kind == "pat" then row = r end end
  check(row, "the pattern row on screen")
  local tipItem, tipLines = nil, {}
  local realTip = GameTooltip
  local noop = function() end
  GameTooltip = { SetOwner = noop, Show = noop, Hide = noop, SetItemByID = function(_, id) tipItem = id end,
    AddLine = function(_, t) tipLines[#tipLines + 1] = t end, AddDoubleLine = function(_, a, b2) tipLines[#tipLines + 1] = a .. " | " .. b2 end }
  row:GetScript("OnEnter")(row)
  GameTooltip = realTip
  eq(tipItem, AZURE_PATTERN, "the pattern's own tooltip")
  local tip = table.concat(tipLines, "\n")
  check(tip:find("binds on pickup", 1, true) and tip:find("Shift+click: search it at the auction house", 1, true), tip)
  local searched
  EverlookDBAuctionsAPI.search = function(text, exact) searched = { text, exact } return true end
  MOCK.mods.shift = true
  row:GetScript("OnClick")(row, "LeftButton")
  check(searched and searched[1] == "Pattern: Azure Silk Cloak" and searched[2], "searched at the AH")
  check(EverlookCraftChar.patterns[AZURE_PATTERN].searched, "remembered as looked at")
  local linked
  ChatEdit_GetActiveWindow = function() return {} end
  ChatEdit_InsertLink = function(l) linked = l end
  row:GetScript("OnClick")(row, "LeftButton")
  check(linked and linked:find("Pattern: Azure Silk Cloak", 1, true), "linked in chat")
  ChatEdit_GetActiveWindow, ChatEdit_InsertLink = nil, nil
  MOCK.mods.shift = nil
  MOCK.mods.ctrl = true
  local clicked
  HandleModifiedItemClick = function(l) clicked = l end
  row:GetScript("OnClick")(row, "LeftButton")
  check(clicked and clicked:find("Pattern: Azure Silk Cloak", 1, true), "the item's own click")
  MOCK.mods.ctrl, HandleModifiedItemClick, EverlookDBAuctionsAPI.search = nil, nil, nil
  EverlookCraftChar.patterns = nil
end)

step("a route planned before v0.28.1 with a pattern: one line on top, New route asks first", function()
  local kept = ns.plans.saved(TAILORING)
  kept.patternCosts = nil
  local rows = ns.guide.rows(kept, 140)
  local old = find(rows, function(r) return r.oldCosts end)
  check(old and old.text == "Planned before pattern costs and travel were counted", "the note")
  eq(ns.plans.saved(TAILORING), kept, "never replaced by itself")
  kept.patternCosts = 1
  EverlookCraftChar.skipped[TAILORING] = {}
end)

step("New route without it: the pattern's recipe is left out and the route planned again", function()
  local r = ns.plans.recipe(TAILORING, AZURE_CLOAK)
  ns.guide.skipPattern(r)
  for _ = 1, 400 do if not ns.plans.job then break end ns.plans.step() end
  local rt = ns.plans.saved(TAILORING)
  for _, st in ipairs(rt.steps) do check(st.spell ~= AZURE_CLOAK, "no Azure Silk Cloak step") end
  check(EverlookCraftChar.skipped[TAILORING][AZURE_CLOAK], "left out (Left out brings it back)")
  ns.plans.skip(TAILORING, AZURE_CLOAK, false)
  for _ = 1, 400 do if not ns.plans.job then break end ns.plans.step() end
end)

step("a pin says what it is for: TomTom's title only (no unlabelled game pin), the chat line and the card", function()
  local tt, game = nil, nil
  TomTom = { AddWaypoint = function(_, map, x, y, o) tt = { map, x, y, o.title } return { 1 } end, RemoveWaypoint = function() tt = "removed" end }
  C_Map = { SetUserWaypoint = function(p) game = p end, ClearUserWaypoint = function() game = nil end, HasUserWaypoint = function() return game ~= nil end }
  UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m, x, y } end }
  SOUNDKIT = { UI_MAP_WAYPOINT_CLICK_TO_PLACE = 1, UI_MAP_WAYPOINT_REMOVE = 2 }
  local played = {}
  PlaySound = function(k) played[#played + 1] = k end
  local ctx = { why = "Buy", what = "Pattern: Azure Silk Cloak", source = "Tailoring guide" }
  check(ns.map.pin(BRIENNA, ctx), "pinned")
  eq(tt[4], "From your Tailoring guide (EverlookDB Crafting)\nBuy Pattern: Azure Silk Cloak from Brienna Starglow\nThalanaar, Feralas \194\183 89.0, 46.0", "TomTom's title")
  check(game == nil, "no game pin as well")
  eq(said[#said], "Pinned on your map (TomTom): Brienna Starglow, Thalanaar (Feralas) 89.0 46.0 \194\183 for Pattern: Azure Silk Cloak. Press Map again to remove.", "chat")
  eq(played[#played], 1, "the ding")
  local card = EverlookCraftPinToast
  check(card and card:IsShown(), "the card")
  eq(card.who:GetText(), "Brienna Starglow \194\183 Pattern: Azure Silk Cloak", "who and what")
  eq(card.place:GetText(), "Thalanaar, Feralas \194\183 89.0, 46.0", "where")
  check(card.open:IsShown() and card.remove:IsShown(), "Open map and Remove pin")
  check(ns.map.pinnedAny({ JUNHA, BRIENNA }), "the guide's row knows its pin is up")
  -- Remove pin: confirmed
  card.remove:GetScript("OnClick")(card.remove)
  eq(tt, "removed", "TomTom's waypoint taken off")
  check(said[#said]:find("^pin removed: Brienna Starglow", 1) ~= nil, said[#said])
  eq(card.title:GetText(), "Pin removed", "the card says so")
  eq(played[#played], 2, "its sound")
  check(not ns.map.pinnedAny({ BRIENNA }), "no pin")
end)

step("without TomTom: the game's pin, and its tooltip on the world map says whose it is and why", function()
  TomTom = nil
  local way
  C_Map = {
    SetUserWaypoint = function(p) way = p end, ClearUserWaypoint = function() way = nil end,
    HasUserWaypoint = function() return way ~= nil end,
    GetUserWaypoint = function() return way and { uiMapID = way[1], position = { GetXY = function() return way[2], way[3] end } } end,
  }
  WaypointLocationPinMixin = { OnMouseEnter = function() end }
  check(ns.map.pin(BRIENNA, { why = "Buy", what = "Pattern: Azure Silk Cloak", source = "Tailoring guide" }), "the game's pin")
  eq(way[1], 1444, "Feralas")
  -- the world map's pin tooltip (hooked when our first game pin goes up)
  local lines = {}
  local realTip = GameTooltip
  GameTooltip = { AddLine = function(_, t) lines[#lines + 1] = t end, Show = function() end }
  WaypointLocationPinMixin.OnMouseEnter()
  GameTooltip = realTip
  local all = table.concat(lines, "\n")
  check(all:find("From your Tailoring guide (EverlookDB Crafting)", 1, true) and all:find("Buy Pattern: Azure Silk Cloak from Brienna Starglow", 1, true), all)
  check(said[#said]:find("^Pinned on your map: Brienna Starglow", 1) ~= nil, said[#said])
  -- someone else's pin at another spot: no lines of ours
  way = { 1453, 0.5, 0.5 }
  check(not ns.map.addPinLines({ AddLine = function() end, Show = function() end }), "not ours")
  ns.map.unpin()
  C_Map, UiMapPoint = nil, nil
end)

step("a pin that can't be set: the card says why, in red", function()
  TomTom = nil
  C_Map = { SetUserWaypoint = function() end, CanSetUserWaypointOnMap = function() return false end }
  UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m, x, y } end }
  check(not ns.map.pin(BRIENNA, { why = "Buy", what = "Pattern: Azure Silk Cloak" }), "not pinned")
  local card = EverlookCraftPinToast
  check(card.title:GetText():find("^Couldn't pin Brienna Starglow"), card.title:GetText())
  check(card.place:GetText():find("can't put a pin", 1, true), card.place:GetText())
  check(not card.remove:IsShown(), "nothing to remove")
  C_Map, UiMapPoint = nil, nil
end)

step("Odd Child: lone trainers from the data teach the Discolored potions; routes steer clear, Never suggest removes them", function()
  local ALCH, DISC = 171, 1244646
  local r = ns.plans.recipe(ALCH, DISC)
  check(r and r.special == 249713, "Discolored Healing Potion is Odd Child's")
  eq(r.learn, 115, "learn: the data's estimate, 115"); check(not r.learnKnown, "an estimate, said so"); eq(r.attLearn, 135, "AllTheThings says 135")
  eq(r.tier.a, 0, "Alliance can learn it")
  eq(r.fee, 500, "5s")
  eq(ns.specialWhere(249713), "Odd Child, Westfall 42.8 71.8", "where")
  eq(ns.DATA.npcs[249713][1], "Odd Child", "pinnable")
  -- the data's lone trainers, only these teach it; Alliance: Odd Child, Horde: Apothecary Renferrel (The Sepulcher)
  local list = ns.spellTrainers(DISC)
  check(list and list.only, "only lone trainers teach it (data)")
  eq((ns.trainerFor(DISC, "a", ns.sources.home("a"))), 249713, "Alliance: Odd Child")
  eq((ns.trainerFor(DISC, "h", ns.sources.home("h"))), 1937, "Horde: Apothecary Renferrel")
  local keepF = ns.faction
  ns.faction = function() return "h" end
  local fake = { { spell = DISC, item = 0, tier = { a = 0, h = 0 } } }
  ns.patchSpecials(fake, ALCH)
  ns.faction = keepF
  eq(fake[1].special, 1937, "Horde: Renferrel's")
  check(ns.DATA.towns[1937] ~= nil, "Renferrel stands in a town: no far trip")
  -- a recipe rank trainers teach too is no lone trainer's (no trip, no avoid)
  local shared
  for spell, list in pairs(ns.DATA.spellTrainers) do if not list.only then shared = spell break end end
  check(shared, "a recipe rank trainers teach too")
  local rs
  for skill in pairs(ns.DATA.profs) do rs = rs or (ns.plans.recipe(skill, shared)) end
  check(rs and rs.special == nil, "so it has no lone trainer: " .. tostring(shared))
  -- Black Mageweave Shoulders: the data names only Timothy Worthington (Dustwallow Marsh) and Daryl Stack
  -- (Hillsbrad), not Georgio Bolero (Stormwind's Artisan tailor): Alliance learn it from Timothy. Gloves: any tailor
  -- Handstitched Leather Pants: every teacher listed, the nearest in Stormwind: no trip
  local hp = ns.plans.recipe(165, 2153)
  check(ns.spellTrainers(2153).only, "2153: every teacher listed")
  check(hp.special and ns.sources.minutesFrom(ns.sources.home("a"), hp.special) == 0, "the nearest in your city: " .. tostring(hp.special))
  eq(ns.sources.planExtra(hp, { side = "a", home = ns.sources.home("a"), goldPer10 = 1, avoid = true }), 0, "no trip")
  local sh = ns.plans.recipe(197, 12074)
  check(ns.spellTrainers(12074) and ns.spellTrainers(12074).only, "12074: only the trainers the data names")
  eq(sh.special, 11052, "Shoulders: Timothy Worthington")
  local gl = ns.plans.recipe(197, 12053)
  eq(gl.special, nil, "Gloves: any Artisan tailor")
  local at = ns.options.learnNpcs({ how = "trainer", r = gl }, 197) or {}
  local georgio = false
  for _, id in ipairs(at) do if id == 1346 then georgio = true end end
  check(georgio, "Gloves: Georgio Bolero teaches them")
  local home = ns.sources.home("a")
  check(ns.sources.planExtra(sh, { side = "a", home = home, goldPer10 = 1, avoid = true }) >= ns.sources.AVOID,
    "Shoulders from Stormwind: a far trip, avoided")
  -- Major Discolored Healing Potion: learn 250, known
  local major = ns.plans.recipe(ALCH, 1231583)
  check(major and major.learn == 250 and major.learnKnown, "Major Discolored: learn 250, known")
  eq(ns.DATA.towns[249713], nil, "Odd Child is in no town: a far trip")
  -- Healing Potion (1244433) is First Aid's, never Alchemy's
  check(ns.plans.recipe(129, 1244433) and not ns.plans.recipe(ALCH, 1244433), "Healing Potion is First Aid")
  -- the trip there from Stormwind: counted; with "avoid", only when nothing else works
  local home = ns.sources.home("a")
  local extra = ns.sources.planExtra(r, { side = "a", home = home, goldPer10 = 1, avoid = true })
  check(extra >= ns.sources.AVOID, "avoided: " .. tostring(extra))
  local extra2 = ns.sources.planExtra(r, { side = "a", home = home, goldPer10 = 1, avoid = false })
  check(extra2 > 0 and extra2 < ns.sources.AVOID, "counted as a trip: " .. tostring(extra2))
  MOCK.skills = { { "Professions", true }, { "Alchemy", false, 115, 150 } }
  ns.scan.updateSkills()
  local function uses(rt, spells)
    for _, st in ipairs(rt.steps) do if spells[st.spell] then return st.spell end end
  end
  local odd = {}
  for _, spell in ipairs(ns.spellsOf(249713)) do odd[spell] = true end
  check(odd[DISC] and odd[1244645], "Odd Child's set: " .. #ns.spellsOf(249713))
  local S = ns.settings()
  S.avoidFarPatterns = true
  local rt = ns.plans.calculate(ALCH, 150)
  check(rt, "no Alchemy route")
  eq(uses(rt, odd), nil, "avoid on: no Odd Child recipe")
  -- Never suggest: the set is left out even with avoid off
  S.avoidFarPatterns = false
  S.neverSpells = {}
  for spell in pairs(odd) do S.neverSpells[spell] = true end
  rt = ns.plans.calculate(ALCH, 150)
  eq(uses(rt, odd), nil, "never: none of Odd Child's")
  S.neverSpells, S.avoidFarPatterns = nil, true
  -- kept (forced): the Learn row names Odd Child, the landmark, in orange, with Map
  local G = ns.guide
  rt = { skill = ALCH, side = "a", from = 115, to = 135, tools = {}, trainings = {}, key = ns.plans.keyOf(S), at = time(),
    steps = { { spell = DISC, from = 115, to = 135, n = 30, n90 = 30 } } }
  EverlookCraftChar.routes[ALCH], EverlookCraftChar.done[ALCH] = rt, {}
  G.tripsOpen = true
  G.open(ALCH); G.offset = 0; S.guideRows = 60; G.render()
  local said, mapTo
  for i, v in ipairs(G.view) do
    if v.kind == "learn" and v.l.special then
      local row = EverlookCraftGuide.rows[i]
      said = row.name:GetText()
      mapTo = row.map:IsShown() and row.map.npcs and row.map.npcs[1]
    end
  end
  check(said and said:find("Learn Discolored Healing Potion at Odd Child, Westfall 42.8 71.8", 1, true), tostring(said))
  check(said:find("~115", 1, true) and said:find("estimated", 1, true), "the learn skill, marked estimated: " .. said)
  eq(mapTo, 249713, "Map pins Odd Child")
  -- the step menu: Never suggest this recipe, ...or any other from Odd Child
  local items
  local keepPopup = LibStub("EverlookUI-1").OpenPopup
  LibStub("EverlookUI-1").OpenPopup = function(_, list) items = list end
  G.stepMenu(UIParent, { st = rt.steps[1] })
  LibStub("EverlookUI-1").OpenPopup = keepPopup
  local texts = {}
  for _, it in ipairs(items) do texts[#texts + 1] = it.text end
  local joined = table.concat(texts, "|")
  check(joined:find("Never suggest this recipe", 1, true) and joined:find("...or any other from Odd Child", 1, true), joined)
  S.guideRows, G.tripsOpen = nil, nil
  EverlookCraftChar.routes[ALCH] = nil
  EverlookCraftGuide:Hide()
  MOCK.skills = { { "Professions", true }, { "Tailoring", false, 140, 150 } }
  ns.scan.updateSkills()
end)

-- A place the player must go is named (NPC, city or zone, coordinates) or said to be unknown: no UI string of the
-- addon says "at its vendor", "in your city", "your trainer" and the like, which send a player nowhere.
step("no vague places in the UI text: every place named, or said unknown", function()
  local BAD = { "at its vendor", "in your city", "its trainer", "your trainer", "nearby", "at a vendor", "at the vendor:", "its teacher" }
  local EXACT = { ["a vendor"] = true, ["its vendor"] = true } -- a fallback name standing in for a place
  local files = {}
  for line in io.lines(ROOT .. "/EverlookDBCrafting.toc") do
    local f = line:match("^([%w_]+%.lua)%s*$")
    if f and f ~= "Data.lua" then files[#files + 1] = f end
  end
  local hits = {}
  for _, f in ipairs(files) do
    local n = 0
    for line in io.lines(ROOT .. "/" .. f) do
      n = n + 1
      local code = line:gsub("%-%-.*$", "")
      for str in code:gmatch('"([^"]*)"') do
        local low = str:lower()
        for _, b in ipairs(BAD) do
          local i = low:find(b, 1, true)
          while i do
            if i == 1 or not low:sub(i - 1, i - 1):match("%a") then hits[#hits + 1] = ("%s:%d: %s"):format(f, n, str) break end
            i = low:find(b, i + 1, true)
          end
        end
        if EXACT[low] then hits[#hits + 1] = ("%s:%d: %s"):format(f, n, str) end
      end
    end
  end
  check(#hits == 0, "vague places:\n  " .. table.concat(hits, "\n  "))
end)

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
