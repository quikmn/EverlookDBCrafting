-- Offline tests for Merchant's Favor (Favor.lua, FavorWindow.lua) against wowmock.lua and the real Data.lua: the
-- crates in the data (fill ONE bundle), the cost of a crate as the cheapest single bundle (never the sum), crafting
-- a bundle when one of your characters knows a cheaper recipe, "count my bags as free", crates that can't be ranked
-- (no Favor known, no price) sorting last with a reason, the filters, what goes to the shopping list and the Crafting
-- list, the tooltip line on a crate, /ecraft favor and the window.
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
UnitLevel = function() return 30 end
Settings = { RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end, RegisterAddOnCategory = function() end }
MOCK.skills = { { "Professions", true }, { "Tailoring", false, 60, 75 } }
GetNumSkillLines = function() return #MOCK.skills end
GetSkillLineInfo = function(i) local s = MOCK.skills[i]; if s then return s[1], s[2], nil, s[3], nil, nil, s[4] end end
GetRealmName = function() return "Mock Realm" end
IsShiftKeyDown = IsShiftKeyDown or function() return false end

local PRICES = {}
local sent
EverlookDBAuctionsAPI = {
  version = 2,
  price = function(id) local p = PRICES[id]; if p then return p, 600, 20, 3 end end,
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

local F
local HERBS, FABRICS, ART_ORE, EXP_ORE = 248682, 248702, 248697, 248692
local PEACE, SILVER, EARTH, MAGE, BRIAR = 2447, 765, 2449, 785, 2450
local LINEN, BOLT, HIDE, BOLT_SPELL = 2589, 2996, 4231, 2963

local function find(rows, id) for i, r in ipairs(rows) do if r.c.id == id then return r, i end end end

step("loads in TOC order; 30 crates, each with its bundles", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  F = ns.favor
  check(F and ns.favorWindow, "modules missing")
  -- one crate with an unknown Favor, whatever the data knows by now (the "unknown" paths below)
  ns.DATA.crates[ART_ORE][6] = 0
  local cs = F.crates()
  eq(#cs, 30, "crates")
  local h = F.crate(HERBS)
  eq(#h.bundles, 5, "Apprentice Herbs bundles")
  eq(h.bundles[1].id, PEACE, "first bundle"); eq(h.bundles[1].n, 20, "20 Peacebloom")
  eq(h.favor, 5, "Favor"); eq(h.money, 250, "money"); eq(h.rep, 0, "no reputation"); eq(h.level, 10, "level")
  eq(F.crate(ART_ORE).favor, nil, "Artisan Favor unknown")
  eq(ns.DATA.trade.npc.a, 256390, "Marcy Baker")
end)

step("setup: you know Bolt of Linen Cloth; nothing in your bags", function()
  local me = ns.me()
  me.profs[197] = { rank = 60, max = 75, known = { [BOLT_SPELL] = true } }
  me.bags, me.bank = {}, {}
  EverlookCraftDB.settings.favorBagsFree = false
end)

step("a crate costs its cheapest ONE bundle plus the crate, never the sum", function()
  PRICES = { [PEACE] = 10, [SILVER] = 5, [EARTH] = 30, [MAGE] = 40, [BRIAR] = 50, [HERBS] = 50 }
  local res = F.evaluate(F.crate(HERBS))
  eq(res.best.id, SILVER, "cheapest bundle")
  eq(res.best.cost, 100, "20 Silverleaf at 5c")
  eq(res.crate.cost, 50, "crate on the AH")
  eq(res.total, 150, "total = crate + one bundle")
  eq(res.perFavor, 30, "per Favor")
  eq(#res.options, 5, "the other bundles stay as alternatives")
  eq(res.options[2].id, PEACE, "next cheapest second")
  check(res.why == nil, "ranked")
end)

step("a bundle you can craft cheaper is crafted (a known recipe); an unpriced bundle sorts after the priced", function()
  PRICES[LINEN] = 22
  PRICES[BOLT] = 120
  PRICES[FABRICS] = 100
  local res = F.evaluate(F.crate(FABRICS))
  eq(res.best.id, BOLT, "bolts")
  eq(res.best.how, "craft", "crafted, linen is cheaper")
  eq(res.best.unit, 44, "2 linen per bolt")
  eq(res.best.cost, 880, "20 bolts")
  eq(res.options[2].id, HIDE, "hide second"); check(res.options[2].cost == nil, "hide has no price")
  eq(F.howText(res.best), "craft: Bolt of Linen Cloth", "how")
  local r, n = F.craftNeed(res)
  eq(r.spell, BOLT_SPELL, "recipe"); eq(n, 20, "crafts")
  local items = F.shoppingItems(res)
  eq(#items, 2, "crate + linen"); eq(items[1][1], FABRICS, "the crate"); eq(items[2][1], LINEN, "linen"); eq(items[2][2], 40, "40 linen")
end)

step("count my bags as free: what you have costs nothing (off: at value)", function()
  local me = ns.me()
  me.bags = { [SILVER] = 15, [HERBS] = 1 }
  local res = F.evaluate(F.crate(HERBS))
  eq(res.total, 150, "off: owned counts at value")
  -- the shopping list never buys what you have, whatever the switch says
  local items = F.shoppingItems(res)
  eq(#items, 1, "off: only silverleaf (you have the crate)"); eq(items[1][1], SILVER, "silverleaf"); eq(items[1][2], 5, "off: 5 silverleaf")
  EverlookCraftDB.settings.favorBagsFree = true
  res = F.evaluate(F.crate(HERBS), { bagsFree = true })
  eq(res.best.id, SILVER, "silverleaf"); eq(res.best.buy, 5, "5 to buy"); eq(res.best.cost, 25, "5 x 5c")
  eq(res.crate.how, "owned", "the crate is yours"); eq(res.total, 25, "total")
  eq(#F.shoppingItems(res), 1, "only silverleaf to buy"); eq(F.shoppingItems(res)[1][2], 5, "5 silverleaf")
  EverlookCraftDB.settings.favorBagsFree = false
  me.bags = {}
end)

step("a crate not on the auction house, or with unknown Favor, sorts last and says why", function()
  PRICES[ART_ORE] = nil
  local rows = F.rank({})
  local herbs, hi = find(rows, HERBS)
  local art, ai = find(rows, ART_ORE)
  check(herbs.perFavor and not art.perFavor, "ranked / not ranked")
  check(ai > hi, "unranked after ranked")
  check(art.why:find("Favor isn't known", 1, true), "why: " .. tostring(art.why))
  local exp = find(rows, EXP_ORE)
  check(exp.why and exp.why:find("no price for any bundle", 1, true), "no bundle price: " .. tostring(exp.why))
  PRICES[2775] = 100; PRICES[3858] = 200 -- Gold Ore, Mithril Ore
  exp = find(F.rank({}), EXP_ORE)
  check(exp.why and exp.why:find("isn't on the auction house", 1, true), "crate price: " .. tostring(exp.why))
  for i = 2, #rows do
    if rows[i].perFavor and rows[i - 1].perFavor then check(rows[i].perFavor >= rows[i - 1].perFavor, "sorted by gold per Favor") end
  end
  -- sorted by the cheapest total (crate + fill) instead
  local byTotal = F.rank({ sort = "total" })
  local ranked = 0
  for i = 1, #byTotal do
    if byTotal[i].perFavor then
      ranked = ranked + 1
      eq(byTotal[i].total, byTotal[i].best.cost + byTotal[i].crate.cost, "total = crate + fill")
      if i > 1 and byTotal[i - 1].perFavor then check(byTotal[i].total >= byTotal[i - 1].total, "sorted by total") end
    end
  end
  check(ranked > 1, "ranked rows to sort by total")
end)

step("a crate with no priced bundle: the reason once, and nothing to shop for", function()
  local saved = PRICES
  PRICES = { [HERBS] = 50 }
  local res = F.evaluate(F.crate(HERBS))
  check(res.best == nil and res.why, "not ranked")
  local l2, l3 = ns.favorWindow.lines(res)
  check(l2:find("5 bundles, none with a price yet", 1, true), "line 2: " .. l2)
  check(not l2:find("no price for any bundle", 1, true), "the reason isn't said twice")
  check(l3:find("Not ranked: no price for any bundle", 1, true), "line 3: " .. l3)
  eq(#F.shoppingItems(res), 0, "no list with only the crate on it")
  PRICES = saved
end)

step("filters: your level, a tier", function()
  local rows = F.rank({ level = 15 })
  for _, r in ipairs(rows) do check(r.c.level <= 15, "level filter") end
  eq(#rows, 14, "Apprentice and Journeyman crates (all level 10)")
  rows = F.rank({ tier = 3 })
  for _, r in ipairs(rows) do eq(r.c.tier, 3, "tier filter") end
end)

step("Add to crafting list puts the bolt recipe on it", function()
  ns.craftList.clear()
  local ok = F.addToList(F.evaluate(F.crate(FABRICS)))
  check(ok, "added")
  eq(ns.craftList.find(BOLT_SPELL).n, 20, "20 bolts")
  local ok2, why = F.addToList(F.evaluate(F.crate(HERBS)))
  check(not ok2 and why:find("bought", 1, true), "a bought bundle has nothing to craft")
  ns.craftList.clear()
end)

step("the tooltip line on a crate", function()
  local lines = {}
  local t = { Line = function(_, a, b, o) lines[#lines + 1] = { a, b, o } end, Detail = function(_, a, b, o) lines[#lines + 1] = { a, b, o } end }
  ns.tooltips.lines(t, HERBS)
  eq(lines[1][1], "Merchant's Favor", "label")
  eq(lines[1][2], "5", "value: the Favor alone")
  -- money only ever alone in the right-hand column
  check(lines[2][1] == "Gold per Favor" and lines[2][2]:find("^~%d"), "gold per Favor: " .. tostring(lines[2][2]))
  check(lines[3][1] == "Cheapest fill" and lines[3][3].note:find("20 Silverleaf", 1, true), "cheapest fill line")
  check(not lines[3][2]:find("Silverleaf", 1, true), "no words next to the money")
  lines = {}
  ns.tooltips.lines(t, ART_ORE)
  check(lines[1][2]:find("unknown", 1, true), "unknown Favor said plainly")
end)

step("re-check: a crate's text read into bundles; what differs from the data", function()
  local p = F.parseBundles("|cnIQ1:\n- 20 Peacebloom\n- 10 Earthroot|r")
  eq(#p, 2, "two bundles"); eq(p[1].n, 20, "count"); eq(p[1].name, "Peacebloom", "name"); eq(p[2].name, "Earthroot", "second")
  eq(#F.parseBundles("Use: Fill it with one of:\nRequires Level 10\n"), 0, "no bundle lines")
  eq(#F.parseBundles(nil), 0, "nothing loaded")
  local d = { level = 10, favor = 5, bundles = { { id = PEACE, n = 20 }, { id = SILVER, n = 20 } } }
  local nameOf = function(id) return ({ [PEACE] = "Peacebloom", [SILVER] = "Silverleaf", [EARTH] = "Earthroot" })[id] end
  local ch, learned = F.diffLive(d, { level = 10, bundles = { { id = PEACE, n = 20 }, { id = SILVER, n = 20 } } }, nameOf)
  eq(#ch, 0, "the same: no change"); eq(#learned, 0, "nothing learned")
  ch = F.diffLive(d, { level = 15, favor = 8, bundles = { { id = PEACE, n = 15 }, { id = EARTH, n = 10 } } }, nameOf)
  local all = table.concat(ch, "; ")
  check(all:find("level 15 (was 10)", 1, true), all)
  check(all:find("Peacebloom 15 (was 20)", 1, true), all)
  check(all:find("new bundle 10 Earthroot", 1, true), all)
  check(all:find("no more 20 Silverleaf", 1, true), all)
  check(all:find("Favor 8 (was 5)", 1, true), all)
  -- an unknown name: it is said, and no bundle is called gone (it may be the renamed one)
  ch = F.diffLive(d, { bundles = { { id = PEACE, n = 20 } }, missing = { "20 Frobnitz" } }, nameOf)
  all = table.concat(ch, "; ")
  check(all:find("new bundle 20 Frobnitz", 1, true) and not all:find("no more", 1, true), all)
  ch, learned = F.diffLive({ level = 35, bundles = {} }, { favor = 25 }, nameOf)
  eq(#ch, 0, "Favor the data didn't know is no change"); check(learned[1]:find("Favor 25", 1, true), "learned")
end)

step("re-check: the game's values are used where safe", function()
  local savedPrices = PRICES
  PRICES = { [PEACE] = 10, [SILVER] = 5, [EARTH] = 30, [MAGE] = 40, [BRIAR] = 50, [HERBS] = 50 }
  local txt = "Fill:\n- 20 Peacebloom\n- 30 Silverleaf\n- 10 Earthroot\n- 10 Mageroyal\n- 10 Briarthorn"
  check(F.applyRead(HERBS, 12, txt, "1.60.1.71309"), "read")
  F.reset()
  local c = F.crate(HERBS)
  eq(c.level, 12, "the game's level"); eq(#c.changes, 2, "level and silverleaf: " .. table.concat(c.changes, "; "))
  eq(c.data.level, 10, "the data's level kept")
  local res = F.evaluate(c)
  eq(res.best.id, SILVER, "silverleaf"); eq(res.best.n, 30, "30 from the game"); eq(res.best.cost, 150, "30 x 5c")
  -- a name no item matches: the data's bundles stay, the change is shown
  F.applyRead(HERBS, 10, "- 20 Peacebloom\n- 20 Frobnitz Leaf", "1.60.1.71309")
  F.reset()
  c = F.crate(HERBS)
  eq(#c.bundles, 5, "the data's bundles kept")
  check(table.concat(c.changes, ";"):find("Frobnitz", 1, true), "said")
  check(F.applyRead(HERBS, 10, "nothing here") == nil, "no bundle lines: not read")
  EverlookCraftDB.favorLive = {}
  F.reset()
  eq(F.crate(HERBS).level, 10, "back to the data")
  check(F.crate(HERBS).changes == nil, "no changes")
  PRICES = savedPrices
end)

step("a turn-in's Favor fills in what the data doesn't know (Artisan crates rank)", function()
  check(not F.noteTurnIn(12345, 25), "not a crate quest")
  check(not F.noteTurnIn(91902, 0), "no Favor")
  check(F.noteTurnIn(91902, 25), "Artisan gathered quest")
  eq(F.crate(ART_ORE).favor, 25, "Favor seen")
  check(F.crate(ART_ORE).learned[1]:find("25", 1, true), "learned")
  check(F.crate(ART_ORE).changes == nil or #F.crate(ART_ORE).changes == 0, "no change: the data didn't know")
  EverlookCraftDB.favorLive = {}
  F.reset()
  eq(F.crate(ART_ORE).favor, nil, "back to unknown")
end)

step("Re-check in game: items load late, every crate is read, a changed one is marked; the Favor you have", function()
  local savedItem, savedSpell, savedCur = C_Item, C_Spell.GetSpellDescription, C_CurrencyInfo
  local names = {}
  for _, c in ipairs(F.crates()) do for _, b in ipairs(c.bundles) do names[b.id] = ns.itemInfo(b.id) end end
  local loaded = {}
  C_Item = {
    GetItemInfo = function(id)
      if not loaded[id] then loaded[id] = true; return nil end -- the first ask: not loaded yet
      local c = F.crate(id)
      return "Waylaid Crate", nil, 1, 1, c and c.data.level or 0
    end,
    GetItemSpell = function(id) return "Stock Crate", 900000 + (id - 248000) end,
    RequestLoadItemDataByID = function() end,
  }
  C_Spell.GetSpellDescription = function(spell)
    local id = spell - 900000 + 248000
    local c = F.crate(id)
    local t = { "Fill:" }
    for _, b in ipairs(c.data.bundles) do
      local n = b.n
      if id == HERBS and b.id == SILVER then n = 25 end -- the game changed this one
      t[#t + 1] = ("- %d %s"):format(n, names[b.id])
    end
    return table.concat(t, "\n")
  end
  C_CurrencyInfo = { GetCurrencyInfo = function(id) if id == 3402 then return { quantity = 90 } end end }
  local sum
  MOCK.timers = {}
  check(F.recheck(function(s) sum = s end), "started")
  check(sum == nil and #MOCK.timers == 1, "waits for the items")
  check(not F.recheck(), "one at a time")
  local fns = MOCK.timers; MOCK.timers = {}
  for _, fn in ipairs(fns) do fn() end
  check(sum, "finished")
  eq(sum.checked, 30, "every crate read"); eq(#sum.unread, 0, "none left")
  eq(#sum.changed, 1, "one changed"); eq(sum.changed[1].c.id, HERBS, "herbs")
  eq(sum.favor, 90, "Favor you have")
  local text = F.recheckText(sum)
  check(text:find("1 crate changed in game", 1, true) and text:find("Silverleaf 25 (was 20)", 1, true), text)
  check(text:find("You have 90 Merchant's Favor", 1, true), text)
  eq(F.crate(HERBS).bundles[2].n, 25, "the game's count used")
  eq(EverlookCraftDB.favorCheck.checked, 30, "kept for the window")
  C_Item, C_Spell.GetSpellDescription, C_CurrencyInfo = savedItem, savedSpell, savedCur
  EverlookCraftDB.favorLive = {}
  F.reset()
end)

step("bulk plan: the cheapest mix for a Favor goal, within what the auction house has", function()
  local saved = PRICES
  PRICES = { [PEACE] = 10, [SILVER] = 5, [EARTH] = 30, [MAGE] = 40, [BRIAR] = 50, [HERBS] = 50,
    [LINEN] = 22, [BOLT] = 120, [FABRICS] = 100 }
  local rows = { F.evaluate(F.crate(HERBS)), F.evaluate(F.crate(FABRICS)) }
  eq(rows[1].perFavor, 30, "herbs 150 / 5"); eq(rows[2].perFavor, 98, "fabrics 980 / 10")
  local none = function() return 0 end
  local function qty(t) return function(id) return t[id] end end
  eq(F.plan(rows, 0, { have = none }).crates, 0, "no goal, no plan")
  -- two herb crates up: then the fabrics crate
  local plan = F.plan(rows, 12, { have = none, qty = qty({ [HERBS] = 2, [SILVER] = 40 }) })
  eq(plan.crates, 3, "crates"); eq(plan.favor, 20, "Favor"); eq(plan.gold, 150 * 2 + 980, "gold")
  eq(plan.picks[1].c.id, HERBS, "most first"); eq(plan.picks[1].n, 2, "two herbs")
  local buy = {}
  for _, it in ipairs(plan.buy) do buy[it[1]] = it[2] end
  eq(buy[HERBS], 2, "2 herb crates"); eq(buy[SILVER], 40, "40 silverleaf"); eq(buy[FABRICS], 1, "the fabrics crate")
  eq(buy[LINEN], 40, "linen for 20 bolts"); eq(plan.crafts[1][2], 20, "20 bolts to craft")
  check(plan.short == nil, "goal reached")
  -- only 30 silverleaf up: the second herb crate takes peacebloom (still cheaper per Favor than fabrics)
  plan = F.plan(rows, 10, { have = none, qty = qty({ [SILVER] = 30 }) })
  buy = {}
  for _, it in ipairs(plan.buy) do buy[it[1]] = it[2] end
  eq(plan.crates, 2, "two herbs"); eq(buy[SILVER], 20, "20 silverleaf"); eq(buy[PEACE], 20, "then peacebloom")
  eq(plan.gold, 150 + 250, "gold")
  -- a crate count: the cheapest crates
  plan = F.plan(rows, 1, { unit = "crates", have = none })
  eq(plan.crates, 1, "one crate"); eq(plan.picks[1].c.id, HERBS, "the cheapest total")
  -- yours first: an owned crate and 15 silverleaf aren't bought (at value unless "my bags free")
  local owned = { [HERBS] = 1, [SILVER] = 15 }
  plan = F.plan(rows, 5, { have = function(id) return owned[id] or 0 end })
  eq(plan.crates, 1, "one"); eq(plan.gold, 150, "at value")
  eq(#plan.buy, 1, "only silverleaf"); eq(plan.buy[1][1], SILVER, "silverleaf"); eq(plan.buy[1][2], 5, "5 more")
  plan = F.plan(rows, 5, { have = function(id) return owned[id] or 0 end, bagsFree = true })
  eq(plan.gold, 25, "free: 5 silverleaf")
  -- nothing left on the auction house: short, says why
  plan = F.plan(rows, 100, { have = none, qty = qty({ [HERBS] = 1, [FABRICS] = 0 }) })
  eq(plan.crates, 1, "only one crate up"); check(plan.short and plan.short:find("no more", 1, true), "short: " .. tostring(plan.short))
  -- "You're Hired!" (once): +25 Favor once the plan has 3 crates, 4 while the Shipping Label isn't done
  local hired = { key = "hired", favor = 25, crates = 3, done = false }
  plan = F.plan(rows, 40, { have = none, hired = hired, labelDone = true })
  eq(plan.crates, 3, "3 herb crates + You're Hired!"); eq(plan.favor, 40, "15 + 25"); check(plan.hired == hired, "counted")
  plan = F.plan(rows, 40, { have = none, hired = hired, labelDone = false })
  eq(plan.crates, 4, "one more for the Shipping Label"); eq(plan.favor, 45, "20 + 25")
  hired.done = true
  plan = F.plan(rows, 40, { have = none, hired = hired, labelDone = true })
  eq(plan.crates, F.plan(rows, 40, { have = none }).crates, "done: crates alone"); check(plan.hired == nil, "not counted")
  check(ns.favorWindow.planLine(F.plan(rows, 40, { have = none, hired = { favor = 25, crates = 3 }, labelDone = true }))
    :find("You're Hired!", 1, true), "said on the plan bar")
  -- to EverlookDB Auctions as one list
  sent = nil
  plan = F.plan(rows, 10, { have = none })
  check(F.sendPlan(plan), "sent")
  eq(sent.name, F.PLAN_LIST, "the bulk list")
  check(not F.sendPlan(F.plan(rows, 0, { have = none })), "no plan, nothing sent")
  -- time counts: fabrics from crafted bolts is cheapest in gold (linen at 1c), but 20 crafts a crate; the fewest-hours
  -- mix takes the herb crates, which fill from the auction house
  PRICES = { [PEACE] = 10, [SILVER] = 5, [EARTH] = 30, [MAGE] = 40, [BRIAR] = 50, [HERBS] = 50,
    [LINEN] = 1, [BOLT] = 120, [FABRICS] = 100 }
  rows = { F.evaluate(F.crate(HERBS)), F.evaluate(F.crate(FABRICS)) }
  local cheap = F.plan(rows, 10, { have = none, perSecond = 0 })
  eq(cheap.picks[1].c.id, FABRICS, "gold only: fabrics")
  local cast = ns.plans.castTime(cheap.crafts[1][1].spell)
  eq(cheap.seconds, F.CRATE_SECONDS + 20 * cast, "one crate and its 20 crafts")
  local quick = F.plan(rows, 10, { have = none, perSecond = F.FAST })
  eq(quick.picks[1].c.id, HERBS, "fewest hours: herbs"); eq(quick.crates, 2, "two herb crates")
  eq(quick.seconds, 2 * F.CRATE_SECONDS, "no crafts"); eq(#quick.crafts, 0, "nothing to craft")
  check(quick.gold > cheap.gold, "more gold for less time")
  eq(ns.tradeFocus.hours(40 * 60), "about 40 min", "minutes"); eq(ns.tradeFocus.hours(6 * 3600 + 8 * 60), "about 6 h 10 min", "hours")
  check(ns.tradeFocus.mixText(cheap):find("^1 crate, 20 crafts, "), "the mix in words: " .. ns.tradeFocus.mixText(cheap))
  PRICES = saved
end)

step("/ecraft favor opens the window; the primary sends the picked crate's shopping list", function()
  SlashCmdList.EVERLOOKCRAFT("favor")
  check(EverlookCraftFavor and EverlookCraftFavor:IsShown(), "window not shown")
  local top = ns.favorWindow.rows[1]
  check(top and top.perFavor, "a ranked crate first")
  -- a row's Shopping list button looks greyed (not just unclickable) when there is nothing to buy
  local list = EverlookCraftFavor.list
  for _, r in ipairs(list.rows) do
    if r:IsShown() and r.item then
      local want = #F.shoppingItems(r.item) > 0 and 1 or 0.4
      eq(r.shop:GetAlpha(), want, "shop button look for " .. r.item.c.id)
    end
  end
  sent = nil
  ns.favorWindow.primary()
  check(sent and sent.name:find("^Favor: ") ~= nil, "list sent under the crate's own name: " .. tostring(sent and sent.name))
  check(#sent.items >= 1, "items")
  ns.favorWindow.selected = FABRICS
  ns.favorWindow.render()
  ns.favorWindow.primary()
  eq(sent.items[1][1], FABRICS, "the picked crate")
  EverlookCraftDB.settings.favorTier = 1
  ns.favorWindow.render()
  for _, r in ipairs(ns.favorWindow.rows) do eq(r.c.tier, 1, "tier chip") end
  EverlookCraftDB.settings.favorTier = 0
  -- too low for any crate: the empty list says why and how to see them
  UnitLevel = function() return 5 end
  ns.favorWindow.render()
  eq(#ns.favorWindow.rows, 0, "no crate at level 5")
  check(ns.favorWindow.emptyText():find("open at level 10", 1, true), "empty text: " .. ns.favorWindow.emptyText())
  UnitLevel = function() return 30 end
  ns.favorWindow.render()
  SlashCmdList.EVERLOOKCRAFT("favor")
  check(not EverlookCraftFavor:IsShown(), "favor toggles")
  -- inside another addon's window (EverlookDB Auctions' Merchant's Favor page): the same list, its own button
  local page = CreateFrame("Frame", nil, UIParent)
  page:SetSize(800, 500)
  page:Show()
  check(EverlookCraftAPI.version >= 5 and EverlookCraftAPI.embedFavor(page), "embedded")
  local v = ns.favorWindow.embed(page)
  check(v.list and #v.list.items > 0, "embedded list has crates")
  check(not EverlookCraftFavor:IsShown(), "embedding opens no window")
  check(v.primary and (v.hint:GetText() or ""):find("Turn in", 1, true), "embedded: its button and where to turn in")
  ns.app:Open("favor")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("api (v4): the best crates for EverlookDB Auctions' main window, and opening the window", function()
  local api = EverlookCraftAPI
  check(api.version >= 4, "api version")
  local best = api.favorBest(2)
  check(#best >= 1 and #best <= 2, "at most two: " .. #best)
  local ranked = {}
  for _, r in ipairs(ns.favor.current()) do if r.perFavor and r.best then ranked[#ranked + 1] = r end end
  eq(best[1].id, ranked[1].c.id, "the best first, as the window ranks them")
  check(best[1].perFavorText:find("per Favor", 1, true), "per Favor text: " .. tostring(best[1].perFavorText))
  check(best[1].fill:find("^fill: "), "what to fill it with: " .. tostring(best[1].fill))
  check(best[1].name and best[1].favor and best[1].total, "name, Favor and total")
  if EverlookCraftFavor then EverlookCraftFavor:Hide() end
  api.openFavor()
  check(EverlookCraftFavor and EverlookCraftFavor:IsShown(), "openFavor opens the Merchant's Favor window")
  EverlookCraftFavor:Hide()
  check(not pcall(function() api.favorBest = nil end), "still read-only")
end)

step("the window: Re-check and the bulk plan bar, in the window and on the Auctions page", function()
  local FW = ns.favorWindow
  FW.open()
  local v = EverlookCraftFavor.view
  check(v.recheck and v.goal and v.sendPlan and v.planText, "controls")
  check(v.planText.text:GetText():find("Type a goal", 1, true), "no goal: " .. tostring(v.planText.text:GetText()))
  EverlookCraftDB.settings.favorGoal = 20
  FW.render()
  check(FW.plan and FW.plan.crates > 0, "a plan")
  check(v.planText.text:GetText():find("Favor", 1, true), "plan line: " .. v.planText.text:GetText())
  eq(v.goal:GetText(), "20", "the goal in the box")
  sent = nil
  FW.sendPlan()
  check(sent and sent.name == ns.favor.PLAN_LIST, "plan sent")
  EverlookCraftDB.settings.favorGoalUnit = "crates"
  FW.render()
  check(FW.plan.crates == 20 or (FW.plan.crates > 0 and FW.plan.short), "20 crates, or says why not: " .. FW.plan.crates)
  EverlookCraftDB.settings.favorGoal, EverlookCraftDB.settings.favorGoalUnit = 0, "favor"
  FW.render()
  check(FW.plan == nil, "goal cleared")
  for _, w in ipairs({ v }) do check(w.status ~= nil, "status") end
  EverlookCraftFavor:Hide()
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)


step("recipe tooltip: 'this faction' gets the trade-logistics faction's name", function()
  local lines = { "Pattern: Nethergeld Cuffs", "Requires Friendly with this faction." }
  _G.FakeTipTextLeft1 = { GetText = function() return lines[1] end, SetText = function(_, t) lines[1] = t end }
  _G.FakeTipTextLeft2 = { GetText = function() return lines[2] end, SetText = function(_, t) lines[2] = t end }
  local tip = { GetName = function() return "FakeTip" end, NumLines = function() return 2 end }
  check(ns.tooltips.nameFaction(tip, "Alliance"), "changed")
  check(lines[2]:find("^Requires Friendly with Azeroth Commerce Authority"), lines[2])
  check(lines[2]:sub(-1) == ".", "ends with a full stop: " .. lines[2])
  lines[2] = "Requires Friendly with this faction."
  ns.tooltips.nameFaction(tip, "Horde")
  check(lines[2]:find("Durotar Supply and Logistics", 1, true), lines[2])
  lines[2] = "Requires Tailoring (205)"
  check(not ns.tooltips.nameFaction(tip, "Alliance"), "other lines left alone")
end)

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
