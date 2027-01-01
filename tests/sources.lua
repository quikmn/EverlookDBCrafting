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
step("Who at 140 (Alliance): the guide's route to 150, and with the pattern kept: where to buy it and the far stop", function()
  local rows, rt = rowsFor(140, 150)
  local names = {}
  for _, st in ipairs(rt.steps) do
    local r = ns.plans.recipe(TAILORING, st.spell)
    names[#names + 1] = ("%d-%d %s"):format(st.from, st.to, r and r.name or "?")
  end
  whoSteps = table.concat(names, "; ")
  print("         route 140-150: " .. whoSteps)
  -- the pattern on the route (as if the way there cost nothing): its row names the vendor; the trip goes there first
  -- the recipes it would rather use are left out until the route takes the pattern
  local real = ns.sources.travelCost
  ns.sources.travelCost = function() return 0 end
  EverlookCraftChar.skipped[TAILORING] = {}
  for _ = 1, 10 do
    local got = ns.plans.calculate(TAILORING, 160, 140)
    local has = false
    for _, st in ipairs(got.steps) do
      if st.spell == AZURE_CLOAK then has = true elseif st.from < 150 then EverlookCraftChar.skipped[TAILORING][st.spell] = true end
    end
    if has then break end
  end
  ns.sources.travelCost = real
  local kept = ns.plans.saved(TAILORING)
  local hasIt = false
  for _, st in ipairs(kept.steps) do if st.spell == AZURE_CLOAK then hasIt = true end end
  check(hasIt, "the route takes the pattern")
  ns.guide.openSteps = true -- the trip's steps open before it is packed (Start anyway)
  rows = ns.guide.rows(kept, 140)
  local learn, far, dest
  for _, row in ipairs(rows) do
    if row.kind == "learn" and row.l.r.spell == AZURE_CLOAK and row.l.src then learn = row end
    if row.farStop and row.farStop.spell == AZURE_CLOAK then far = row end
    if row.dest then dest = dest or row end
  end
  check(learn, "the pattern's row")
  eq(learn.l.src.vendor, BRIENNA, "the vendor for your side")
  check(far and far.text:find("^Far stop: Thalanaar %(Feralas%), for Pattern: Azure Silk Cloak"), far and far.text or "no far stop")
  check(dest and dest.text:find("Thalanaar (Feralas) (pattern)", 1, true), dest and dest.text or "no destination")
  -- rendered: the row says where, with Map; the far stop has its button
  ns.guide.render()
  local frame = EverlookCraftGuide
  check(frame and frame:IsShown(), "the guide")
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

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
