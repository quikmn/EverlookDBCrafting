-- Offline tests for crafting from the guide (CraftNow.lua and the guide's step card) against wowmock.lua, in their own
-- Lua state: Craft n capped by the materials in your bags, "Missing 3 Bolt of Silk Cloth", not in combat (dimmed with
-- a tooltip), a closed window opened by the same click and the craft started once its list is in, the cast bar's
-- states (casting "3 of 9", done, interrupted, a failed second cast that never started), the measured cast time, and
-- Show recipe by the recipe ID: immediate with the window open, picked on arrival when it opens, the twin's ID, the
-- window's UI loaded first. Before v0.27 the game's window dropped the answer when it wasn't loaded (a mock of
-- Blizzard_Professions' OPEN_RECIPE_RESPONSE handling shows both).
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
MOCK.time = 1000
MOCK.SetGroup(1)
UnitFactionGroup = function() return "Alliance", "Alliance" end
UnitLevel = function() return 30 end
Settings = { RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end, RegisterAddOnCategory = function() end }
MOCK.skills = { { "Professions", true }, { "Tailoring", false, 160, 225 } }
GetNumSkillLines = function() return #MOCK.skills end
GetSkillLineInfo = function(i) local s = MOCK.skills[i]; if s then return s[1], s[2], nil, s[3], nil, nil, s[4] end end
GetRealmName = function() return "Mock Realm" end
BAGS = {}
C_Item = { GetItemCount = function(id) return BAGS[id] or 0 end }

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

local CLOAK = 8789          -- Long Silken Cloak? read from the data below
local C, G, R

-- A stand-in for the game: the profession window (Blizzard_Professions, load on demand) and C_TradeSkillUI. It
-- handles OPEN_RECIPE_RESPONSE the way Blizzard_ProfessionsFrame.lua does: selected now for the profession on screen,
-- else held for the next TRADE_SKILL_LIST_UPDATE; and only once the frame exists.
local W = { open = nil, loaded = false, selected = nil, crafted = {}, log = {} }
local function fireList()
  MOCK.Fire("TRADE_SKILL_LIST_UPDATE")
  if W.loaded and W.held and W.open == W.held.skill then W.selected, W.held = W.held.id, nil end
end
local function loadUI()
  if W.loaded then return end
  W.loaded = true
  ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
  ProfessionsFrame.CraftingPage = { SchematicForm = { GetRecipeInfo = function() return W.selected and { recipeID = W.selected } end },
    RecipeList = { ScrollBox = CreateFrame("Frame") } }
  if W.open then ProfessionsFrame:Show() else ProfessionsFrame:Hide() end
end
ProfessionsFrame_LoadUI = function() loadUI(); return true end
local function respond(id, skill)
  if not W.loaded then W.log[#W.log + 1] = "dropped" return end  -- nobody listens: the answer is lost
  if W.open == skill then W.selected = id else W.held = { id = id, skill = skill } end
end
local function openWindow(skill)
  W.open = skill
  loadUI()                                   -- TRADE_SKILL_SHOW loads it (UIParent)
  ProfessionsFrame:Show()
  MOCK.Fire("TRADE_SKILL_SHOW")
  fireList()
end
local function gameAPI()
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return W.open and { professionName = "Tailoring", professionID = W.open, skillLevel = 160, maxSkillLevel = 225 } or {} end,
    IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end, IsNPCCrafting = function() return false end,
    IsDataSourceChanging = function() return false end,
    CraftRecipe = function(id, n) W.crafted[#W.crafted + 1] = { id, n } end,
    -- the server opens a profession after a round trip: W.pending runs it
    OpenTradeSkill = function(skill) W.pending = function() openWindow(skill) end; return true end,
    OpenRecipe = function(id)
      local r = ns.recipeBySpell(id)
      local skill = r and r.skill or 197
      if W.open == skill then respond(id, skill)   -- synchronous, like the client's OPEN_RECIPE_RESPONSE
      else
        -- closed: the response comes now (before the window exists, unless loaded), the window after the round trip
        respond(id, skill)
        W.pending = function() openWindow(skill) end
      end
    end,
  }
end
local function server() local p = W.pending; W.pending = nil; if p then MOCK.time = MOCK.time + 0.15; p() end end
local function closeWindow() W.open = nil; if ProfessionsFrame then ProfessionsFrame:Hide() end; MOCK.Fire("TRADE_SKILL_CLOSE") end

step("loads in TOC order", function()
  gameAPI()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  C, G = ns.craftNow, ns.guide
  check(C and G and ns.queueButton, "modules missing")
  for _, r in ipairs(ns.recipes(197)) do if r.name == "Long Silken Cloak" then R = r end end
  check(R, "Long Silken Cloak in the data")
  CLOAK = R.spell
  local me = ns.me()
  me.profs[197] = { rank = 160, max = 225, known = { [CLOAK] = true } }
  me.bags, me.bank = {}, {}
end)

local function matsFor(k)
  BAGS = {}
  for _, m in ipairs((ns.matsOf(R))) do BAGS[m[1]] = m[2] * k end
end

step("Craft n: as many as the step takes, capped by the materials in your bags", function()
  matsFor(9)
  local st = C.state(R, 9)
  eq(st.key, "ready", "ready"); eq(st.n, 9, "all nine"); eq(st.text, "Craft 9", "label")
  matsFor(2)
  st = C.state(R, 9)
  eq(st.n, 2, "two crafts' worth"); eq(st.text, "Craft 2", "label")
  check(st.why and st.why:find("2 of the 9", 1, true), "says the cap: " .. tostring(st.why))
  eq(C.state(R, 1).text, "Craft 1", "one")
end)

step("missing materials: the button names what is short for one craft and can't be used", function()
  matsFor(1)
  local big = C.missing(R, 1)[1]
  eq(big, nil, "one craft's worth: nothing missing")
  local m = ns.matsOf(R)[1]
  BAGS[m[1]] = m[2] - 3 >= 0 and m[2] - 3 or 0
  local short = m[2] - BAGS[m[1]]
  local st = C.state(R, 9)
  eq(st.key, "missing", "missing"); check(not st.usable, "usable")
  eq(st.text, ("Missing %d %s"):format(short, (ns.itemInfo(m[1]))), "label")
  check(st.why:find("short of one craft", 1, true), "tooltip: " .. st.why)
end)

step("not in combat, not while casting, not a recipe you don't know", function()
  matsFor(9)
  MOCK.combat = true
  local st = C.state(R, 9)
  eq(st.key, "combat", "combat"); check(not st.usable, "usable in combat"); eq(st.text, "Craft 9", "keeps its count")
  check(not C.craft(R, 9) and #W.crafted == 0, "crafted in combat")
  MOCK.combat = false
  UnitCastingInfo = function() return "Something" end
  eq(C.state(R, 9).key, "casting", "casting")
  UnitCastingInfo = nil
  ns.me().profs[197].known = { [2963] = true }
  eq(C.state(R, 9).key, "unknown", "not known")
  ns.me().profs[197].known = { [CLOAK] = true }
end)

step("Craft with the window closed: the same click opens it, the craft starts when its list is in", function()
  matsFor(9)
  W.crafted = {}
  eq(C.craft(R, 9), "opening", "opening")
  eq(#W.crafted, 0, "nothing before the window")
  server()
  eq(#W.crafted, 1, "crafted on arrival"); eq(W.crafted[1][1], CLOAK, "the recipe"); eq(W.crafted[1][2], 9, "nine")
  eq(W.selected, CLOAK, "and shown")
  eq(C.want, nil, "nothing left waiting")
  W.crafted = {}
  eq(C.craft(R, 2), "crafting", "window open: crafts at once")
  eq(W.crafted[1][2], 2, "two")
  C.expected = nil
end)

step("the cast bar: 3 of 9 with this cast's time and the batch's, then done", function()
  C.expect(R, 9)
  local dur = ns.plans.castTime(CLOAK)
  for i = 1, 2 do
    MOCK.Fire("UNIT_SPELLCAST_START", "player", "Cast-" .. i, CLOAK)
    MOCK.time = MOCK.time + dur
    MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-" .. i, CLOAK)
  end
  MOCK.Fire("UNIT_SPELLCAST_START", "player", "Cast-3", CLOAK)
  MOCK.time = MOCK.time + 10
  local v = C.view()
  eq(v.n, 3, "the third"); eq(v.total, 9, "of nine"); check(v.casting, "casting")
  check(math.abs(v.left - (dur - 10)) < 0.01, "this cast's time left " .. v.left)
  check(math.abs(v.batchLeft - (dur - 10 + 6 * dur)) < 0.01, "the batch's " .. v.batchLeft)
  check(v.frac > 0 and v.frac < 1, "the bar moves")
  -- the guide shows it under the step line
  EverlookCraftChar.routes[197] = { skill = 197, from = 150, to = 190, steps = { { spell = CLOAK, from = 150, to = 190, n = 9, n90 = 11 } } }
  EverlookCraftChar.lastSkill = 197
  G.openSteps = true   -- the trip counts as packed: the card offers Craft, not Fill shopping list
  G.open(197)
  local cast = G.frame.card.cast
  check(cast:IsShown(), "cast row shown")
  -- two bars: the whole run on the name line, this craft under it
  check(cast.name:GetText():find("Long Silken Cloak", 1, true), "name: " .. cast.name:GetText())
  check(cast.time:GetText():find("^3 of 9 \194\183 ~") and cast.time:GetText():find("left", 1, true), "the run: " .. cast.time:GetText())
  check(cast.oneTime:GetText():find("left on this one", 1, true), "this one: " .. cast.oneTime:GetText())
  check(cast.bfill:IsShown(), "the run's bar")
  local vv = C.view()
  check(math.abs(vv.batchFrac - (2 + vv.frac) / 9) < 0.001, "the run's bar: 2 done and this one's part")
  check(cast:GetScript("OnUpdate"), "ticks while casting")
  eq(G.frame.card:GetHeight(), 92 + 44, "the card makes room")
  -- the list moves with the card in the same frame, with no redraw: never drawn under the bars
  do
    local f = G.frame
    local r0 = G.renders
    local _, _, _, _, y1 = f.list:GetPoint(1)
    local h1 = f:GetHeight()
    G.placeCard(f.card, false)
    local _, _, _, _, y0 = f.list:GetPoint(1)
    eq(y0 - y1, 44, "bars gone: the list moves up by their height")
    eq(h1 - f:GetHeight(), 44, "and the window shrinks by as much")
    G.placeCard(f.card, true)
    local _, _, _, _, y2 = f.list:GetPoint(1)
    eq(y2, y1, "bars back: the list under them again")
    eq(G.renders, r0, "no redraw for it")
  end
  check(G.frame.card.go.blocked, "Craft blocked while casting")
  for i = 3, 9 do
    if i > 3 then MOCK.Fire("UNIT_SPELLCAST_START", "player", "Cast-" .. i, CLOAK) end
    MOCK.time = MOCK.time + dur
    MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-" .. i, CLOAK)
  end
  v = C.view()
  check(v.over and not v.failed, "done"); eq(v.done, 9, "nine made")
  check(cast.time:GetText():find("9 made", 1, true), "says so: " .. cast.time:GetText())
  eq(cast:GetScript("OnUpdate"), nil, "no per-frame work once it ends")
  MOCK.RunTimers()
  eq(C.view(), nil, "gone after a moment")
  check(not cast:IsShown(), "row hidden")
  eq(G.frame.card:GetHeight(), 92, "the card back to its size")
end)

step("the cast bar: interrupted, and a second cast that fails to start changes nothing", function()
  C.expect(R, 5)
  MOCK.Fire("UNIT_SPELLCAST_START", "player", "Cast-A", CLOAK)
  MOCK.Fire("UNIT_SPELLCAST_FAILED", "player", "Cast-B", CLOAK)   -- clicked again while casting
  check(C.view().casting and not C.view().over, "the running cast goes on")
  MOCK.time = MOCK.time + 4
  MOCK.Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-A", CLOAK)
  local v = C.view()
  check(v.over and v.failed, "interrupted"); eq(v.done, 0, "none made")
  check(G.frame.card.cast.time:GetText():find("Interrupted", 1, true), "says so")
  MOCK.RunTimers()
  eq(C.view(), nil, "gone after a moment")
  -- a batch that stops early (materials ran out) ends on its own
  C.expect(R, 5)
  MOCK.Fire("UNIT_SPELLCAST_START", "player", "Cast-C", CLOAK)
  MOCK.time = MOCK.time + 30
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-C", CLOAK)
  MOCK.RunTimers()
  check(C.view().over, "no next cast: over")
  MOCK.RunTimers()
  eq(C.view(), nil, "and gone")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("the measured cast time comes from the same events (one tracker)", function()
  EverlookCraftDB.castTimes = nil
  MOCK.Fire("UNIT_SPELLCAST_START", "player", "Cast-M", CLOAK)
  MOCK.time = MOCK.time + 36.5
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-M", CLOAK)
  eq(ns.plans.castTime(CLOAK), 36.5, "measured")
  MOCK.Fire("UNIT_SPELLCAST_START", "player", "Cast-N", CLOAK)
  MOCK.time = MOCK.time + 5
  MOCK.Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-N", CLOAK)
  eq(ns.plans.castTime(CLOAK), 36.5, "an interrupted cast isn't timed")
  MOCK.RunTimers(); MOCK.RunTimers()
end)

step("Show recipe: immediate by the recipe ID with the window open; the twin's window ID", function()
  W.selected = nil
  local t0 = MOCK.time
  eq(C.showRecipe(R), "now", "now")
  eq(W.selected, CLOAK, "selected"); eq(MOCK.time - t0, 0, "in the same call")
  eq(C.stats.last.ms, 0, "measured 0 ms")
  ns.me().profs[197].ids = { [CLOAK] = 99789 }
  C.showRecipe(R)
  eq(W.selected, 99789, "the window's own ID")
  ns.me().profs[197].ids = nil
end)

step("Show recipe: the window closed and its UI never loaded; picked when its list is in", function()
  closeWindow()
  -- before: OpenRecipe alone, Blizzard_Professions not loaded: the answer is dropped, the window opens on another recipe
  W.loaded, ProfessionsFrame, W.selected, W.held, W.log = false, nil, 2963, nil, {}
  pcall(C_TradeSkillUI.OpenRecipe, CLOAK)
  server()
  eq(W.log[1], "dropped", "old path: the answer was dropped")
  eq(W.selected, 2963, "old path: not the step's recipe")
  -- after
  closeWindow()
  W.loaded, ProfessionsFrame, W.selected, W.held, W.log = false, nil, 2963, nil, {}
  local t0 = MOCK.time
  eq(C.showRecipe(R), "opening", "opening")
  check(W.loaded, "the window's UI loaded first")
  server()
  eq(W.selected, CLOAK, "the step's recipe")
  eq(#W.log, 0, "nothing dropped")
  check(C.stats.last.how == "opened" and C.stats.last.ms == math.floor((MOCK.time - t0) * 1000 + 0.5), "timed: " .. C.stats.last.ms .. " ms")
  -- the guide's book button takes the same path
  W.selected = nil
  G.frame.card.show:GetScript("OnClick")(G.frame.card.show)
  eq(W.selected, CLOAK, "book button")
end)

step("the guide card: Craft 9 and Craft 1, a dimmed button keeps its tooltip", function()
  matsFor(9)
  EverlookCraftChar.made = nil
  G.render()
  local card = G.frame.card
  local n = ns.plans.craftsLeft(ns.plans.saved(197), ns.plans.saved(197).steps[1], 160)
  eq(card.go:GetText(), ("Craft %d"):format(math.min(n, 9)), "primary")
  check(card.one:IsShown() and card.one:GetText() == "Craft 1", "Craft 1 beside it")
  MOCK.combat = true
  MOCK.Fire("PLAYER_REGEN_DISABLED")
  check(card.go.blocked, "blocked")
  check(G.goBody():find("combat", 1, true), "tooltip says why: " .. tostring(G.goBody()))
  W.crafted = {}
  card.go:GetScript("OnClick")(card.go)
  eq(#W.crafted, 0, "a blocked click crafts nothing")
  MOCK.combat = false
  MOCK.Fire("PLAYER_REGEN_ENABLED")
  check(not card.go.blocked, "usable after combat")
  card.one:GetScript("OnClick")(card.one)
  eq(W.crafted[1] and W.crafted[1][2], 1, "Craft 1 crafts one")
  C.expected = nil
  BAGS = {}
  G.render()
  check(card.go:GetText():find("^Missing %d+ "), "missing label: " .. card.go:GetText())
  check(not card.one:IsShown(), "no Craft 1 without materials")
  check(card.left:GetText():find("crafts left", 1, true) or card.left:GetText():find("left", 1, true), "step line: " .. card.left:GetText())
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
