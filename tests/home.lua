-- Offline tests for the page in the EverlookDB home (Home.lua) against wowmock.lua, in its own Lua state: it
-- registers, shows where the route stands, its rows open the addon's windows, and the gold button is the guide with a
-- route, else the planner.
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
C_Item = { GetItemCount = function() return 0 end }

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

local UI, page
local function labels(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.label end
  return table.concat(out, ", ")
end

step("registers its page when it loads", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  MOCK.Fire("PLAYER_LOGIN")
  UI = LibStub("EverlookUI-1")
  page = UI.homePages[ADDON]
  check(page, "no page in UI.homePages")
  check(type(page.settings) == "function", "settings link")
  ns.me().profs[197] = { rank = 60, max = 75, known = {} }
end)

step("no route: Plan a profession, no status", function()
  EverlookCraftChar.routes[197] = nil
  EverlookCraftChar.lastSkill = nil
  eq(page.status(), nil, "status")
  eq(labels(page.rows()), "Plan a profession, Crafting queue, Recipes, Merchant's Favor, Craftsman's Writs, Trade faction plan", "rows")
  eq(page.primary.label(), "Plan a profession", "gold button")
  local opened
  local realOpen = ns.app.Open
  ns.app.Open = function(_, id) opened = id end
  page.primary.onClick()
  eq(opened, "planner", "gold button opens the planner")
  opened = nil
  page.rows()[1].onClick()
  eq(opened, "planner", "first row opens the planner")
  opened = "none"
  page.settings()
  eq(opened, nil, "settings opens the window on its own page")
  ns.app.Open = realOpen
end)

step("a route: where it stands, the guide row and gold button", function()
  EverlookCraftChar.lastSkill = 197
  EverlookCraftChar.routes[197] = { from = 50, to = 125, at = time(), side = "a",
    steps = { { spell = 1, from = 50, to = 60, n = 10, n90 = 12 }, { spell = 2, from = 60, to = 90, n = 30, n90 = 35 }, { spell = 3, from = 90, to = 110, n = 20, n90 = 24 }, { spell = 4, from = 110, to = 125, n = 15, n90 = 18 } } }
  EverlookCraftChar.done = EverlookCraftChar.done or {}
  EverlookCraftChar.done[197] = { [3] = true }
  eq(page.status(), "Tailoring 60 / 125 \194\183 2 steps left", "status")
  local rows = page.rows()
  eq(labels(rows), "Skill-up guide, Crafting queue, Recipes, Merchant's Favor, Craftsman's Writs, Trade faction plan, Planner", "rows")
  eq(rows[1].value(), "2 steps left", "guide row value")
  eq(page.primary.label(), "Open guide", "gold button")
  page.primary.onClick()
  check(ns.guide.frame and ns.guide.frame:IsShown(), "guide shown"); eq(ns.guide.skill, 197, "for Tailoring")
  ns.guide.frame:Hide()
  rows[1].onClick()
  check(ns.guide.frame:IsShown(), "guide row opens the guide")
  ns.guide.frame:Hide()
  -- walked to the end: plan anew
  ns.me().profs[197].rank = 125
  eq(page.primary.label(), "Plan a profession", "finished route")
  ns.me().profs[197].rank = 60
end)

step("each row opens its window", function()
  local calls = {}
  local function spy(t, k) local real = t[k]; t[k] = function(...) calls[#calls + 1] = k; return real(...) end end
  spy(ns.listWindow, "open"); spy(ns.browserWindow, "open"); spy(ns.favorWindow, "open"); spy(ns.writsWindow, "open")
  local rows = page.rows()
  for i = 2, 5 do rows[i].onClick() end
  eq(table.concat(calls, " "), "open open open open", "four windows")
  -- one window at a time: each opened in the place of the one before, which knows the way back
  local favor, writs = rawget(_G, "EverlookCraftFavor"), rawget(_G, "EverlookCraftWrits")
  check(favor and writs, "the favor and writs windows")
  if favor and writs then
    check(writs:IsShown() and not favor:IsShown(), "the writs window took the favor window's place")
    check(writs.eluiCameFrom == favor, "with a way back")
    check(writs.titleBar and writs.titleBar.back == writs.eluiBack and writs.eluiBack:IsShown(), "the way back sits in the title bar")
    -- drawn inside the EverlookDB window: its title bar hides (the home's is the one), and comes back on its own
    local home = CreateFrame("Frame", nil, UIParent)
    home:SetSize(800, 560)
    check(writs.titleBar:IsShown(), "title bar shown on its own")
    UI.HostFrame(writs, home)
    check(not writs.titleBar:IsShown(), "title bar hidden inside the home")
    UI.UnhostFrame(writs)
    check(writs.titleBar:IsShown(), "title bar back on its own")
  end
  rows[6].onClick()
  local trade = rawget(_G, "EverlookCraftTradePlan")
  check(trade and trade:IsShown(), "the trade faction plan row opens its window")
  eq(rows[2].value(), "empty", "queue value")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
