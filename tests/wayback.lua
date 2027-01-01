-- Offline tests for "a way back" everywhere (against wowmock.lua, in their own Lua state): searches that clear,
-- number boxes that Escape puts back, Escape going back to the window you came from, map pins that come off again,
-- moving the skill-up cards cancelled, and the planner's Forget route and Undo.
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

local UIL
local BOLT_SPELL, CLOAK = 2963, 2387
local TAILORING = 197

step("loads", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  UIL = LibStub("EverlookUI-1")
  local me = ns.me()
  me.profs[TAILORING] = { rank = 60, max = 75, known = { [BOLT_SPELL] = true, [CLOAK] = true } }
  me.bags = {}
end)

step("the recipe browser's search: an x to clear it, Escape clears it first", function()
  ns.browserWindow.open(TAILORING, "linen")
  local f = EverlookCraftBrowser
  check(f and f:IsShown(), "the browser")
  f.search:GetScript("OnTextChanged")(f.search, true)
  eq(ns.browserWindow.query, "linen", "searching")
  check(f.search.clear and f.search.clear:IsShown(), "an x to clear the search")
  f.search:GetScript("OnEscapePressed")(f.search)
  f.search:GetScript("OnTextChanged")(f.search, true)
  eq(f.search:GetText(), "", "Escape clears the search")
  eq(ns.browserWindow.query, "", "and the list is whole again")
  f:Hide()
end)

step("Keep in stock: Escape puts the number back, Enter keeps the new one", function()
  local L = ns.craftList
  L.add(CLOAK, 2)
  L.setKeep(CLOAK, 4)
  ns.listWindow.open()
  local f = EverlookCraftList
  f.list:SetHeight(400)
  ns.listWindow.render()
  local row
  for _, r in ipairs(f.list.rows) do if r.item and r.item.root and r.item.spell == CLOAK then row = r end end
  check(row and row.keep:IsShown(), "the cloak's keep box")
  row.keep:SetText("9")
  row.keep:GetScript("OnEscapePressed")(row.keep)
  eq(row.keep:GetText(), "4", "Escape: the old number is back in the box")
  eq(L.find(CLOAK).keep, 4, "and nothing was saved")
  row.keep:SetText("6")
  row.keep:GetScript("OnEnterPressed")(row.keep)
  eq(L.find(CLOAK).keep, 6, "Enter keeps the new number")
  L.setKeep(CLOAK, 0)
  f:Hide()
end)

step("Merchant's Favor goal and the Writs reputation box: Escape puts the number back", function()
  local S = ns.settings()
  S.favorGoal = 200
  ns.favorWindow.open()
  local goal = EverlookCraftFavor.view.goal
  goal:SetText("999")
  goal:GetScript("OnEscapePressed")(goal)
  eq(goal:GetText(), "200", "the goal box")
  eq(S.favorGoal, 200, "the goal itself")
  EverlookCraftFavor:Hide()
  S.writGain = 500
  ns.writsWindow.open()
  local gain = EverlookCraftWrits.view.gain
  gain:SetText("12345")
  gain:GetScript("OnEscapePressed")(gain)
  eq(gain:GetText(), "500", "the reputation box")
  eq(S.writGain, 500, "the reputation goal itself")
  S.writGain, S.favorGoal = 0, 0
  EverlookCraftWrits:Hide()
end)

step("Escape in a window you came to from another goes back there; on its own it closes", function()
  local queue, browser
  ns.listWindow.open()
  queue = EverlookCraftList
  check(queue:IsShown(), "the queue")
  ns.browserWindow.open(TAILORING)
  browser = EverlookCraftBrowser
  check(browser:IsShown() and not queue:IsShown(), "the browser took the queue's place")
  eq(browser.eluiCameFrom, queue, "it knows where it came from")
  browser:GetScript("OnKeyDown")(browser, "ESCAPE")
  check(queue:IsShown() and not browser:IsShown(), "Escape: back in the queue")
  -- Add to queue keeps you in the browser (no jump to the queue on every recipe); Open queue goes there
  ns.browserWindow.open(TAILORING)
  ns.browserWindow.selected = CLOAK
  local n = ns.craftList.find(CLOAK).n
  browser.primary:GetScript("OnClick")(browser.primary)
  eq(ns.craftList.find(CLOAK).n, n + 1, "added")
  check(browser:IsShown() and not queue:IsShown(), "still in the browser after Add to queue")
  check(browser.toQueue and browser.toQueue:IsShown(), "an Open queue button")
  browser.toQueue:GetScript("OnClick")(browser.toQueue)
  check(queue:IsShown() and not browser:IsShown(), "Open queue goes to the queue")
  queue:Hide()
  -- from the browser on its own: Open queue, then Escape brings the browser back
  ns.browserWindow.open(TAILORING)
  check(browser:IsShown() and not browser.eluiCameFrom, "the browser on its own")
  browser.toQueue:GetScript("OnClick")(browser.toQueue)
  check(queue:IsShown() and not browser:IsShown() and queue.eluiCameFrom == browser, "the queue, from the browser")
  queue:GetScript("OnKeyDown")(queue, "ESCAPE")
  check(browser:IsShown() and not queue:IsShown(), "Escape there: back in the browser")
  browser:GetScript("OnKeyDown")(browser, "ESCAPE")
  check(not queue:IsShown() and not browser:IsShown(), "Escape again closes it")
end)

step("a window opened on its own: Escape closes it", function()
  ns.listWindow.open()
  local queue = EverlookCraftList
  check(queue:IsShown() and not queue.eluiCameFrom, "the queue on its own")
  queue:GetScript("OnKeyDown")(queue, "ESCAPE")
  check(not queue:IsShown(), "Escape in a window opened on its own closes it")
end)

step("a map pin: Map again takes it off, and the waypoint you had comes back", function()
  local oldMap, oldPoint, oldTT = C_Map, UiMapPoint, rawget(_G, "TomTom")
  local way = "mine"
  C_Map = {
    SetUserWaypoint = function(p) way = p end,
    ClearUserWaypoint = function() way = nil end,
    HasUserWaypoint = function() return way ~= nil end,
    GetUserWaypoint = function() return way end,
  }
  UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m, x, y } end }
  TomTom = nil
  local M = ns.map
  local said = {}
  local oldPrint = ns.print
  ns.print = function(s) said[#said + 1] = s end
  check(M.pinAt(1433, 30, 40, "A spot"), "pinned")
  check(type(way) == "table" and way[1] == 1433, "the game's waypoint is ours")
  check(said[#said]:find("again", 1, true), "says how to take it off: " .. said[#said])
  check(M.pinnedAt(1433, 30, 40), "known as pinned")
  check(not M.pinAt(1433, 30, 40, "A spot"), "asked again: off")
  eq(way, "mine", "the waypoint you had before is back")
  check(said[#said]:find("removed", 1, true), "says so: " .. said[#said])
  -- another spot replaces ours; taking that off still brings yours back
  M.pinAt(1433, 30, 40, "A spot")
  M.pinAt(1433, 50, 60, "Another")
  check(type(way) == "table" and way[2] == 0.5, "the second pin")
  M.pinAt(1433, 50, 60, "Another")
  eq(way, "mine", "yours again")
  -- you cleared it yourself: Map sets it again instead of 'removing' nothing
  M.pinAt(1433, 30, 40, "A spot")
  way = nil
  check(M.pinAt(1433, 30, 40, "A spot"), "set again after you cleared it")
  M.unpin()
  -- TomTom: its waypoint is taken off too
  local added, removed = 0, 0
  TomTom = { AddWaypoint = function() added = added + 1; return { id = added } end, RemoveWaypoint = function(_, uid) removed = removed + 1 end }
  check(M.pinAt(1433, 30, 40, "A spot"), "TomTom waypoint")
  check(not M.pinAt(1433, 30, 40, "A spot"), "again: off")
  eq(removed, 1, "TomTom's waypoint removed")
  ns.print = oldPrint
  C_Map, UiMapPoint, TomTom = oldMap, oldPoint, oldTT
end)

step("moving the skill-up cards: Escape leaves and puts them back; right-click keeps the new spot", function()
  local K, S = ns.skillCards, ns.settings()
  S.skillPos = { -300, -200 }
  check(K.move(true), "moving")
  local m
  for _, fr in ipairs({ UIParent:GetChildren() }) do if fr.__scripts and fr.__scripts.OnDragStop and fr:IsShown() and fr.eluiEscape then m = fr end end
  check(m, "the mover")
  S.skillPos = { -700, -100 } -- dragged somewhere
  m:GetScript("OnKeyDown")(m, "ESCAPE")
  check(not K.moving(), "Escape leaves moving")
  check(S.skillPos[1] == -300 and S.skillPos[2] == -200, "the old spot is back")
  -- from the default spot: Escape goes back to the default
  S.skillPos = nil
  K.move(true)
  S.skillPos = { -700, -100 }
  m:GetScript("OnKeyDown")(m, "ESCAPE")
  eq(S.skillPos, nil, "back at the default spot")
  -- right-click: done, the new spot stays
  K.move(true)
  S.skillPos = { -500, -100 }
  m:GetScript("OnMouseUp")(m, "RightButton")
  check(not K.moving() and S.skillPos[1] == -500, "right-click keeps it")
  S.skillPos = nil
end)

step("the planner: Forget route goes back to no route, Undo brings back the route and its marks", function()
  local Pl, C = ns.plans, EverlookCraftChar
  check(not Pl.canUndo(TAILORING), "nothing to undo yet")
  local first = Pl.calculate(TAILORING, 75)
  check(first, "a route")
  check(Pl.canUndo(TAILORING), "Undo after the first Calculate")
  -- marks stay only on a step your skill has passed (done is by skill): pass step 1
  local prof = ns.scan.mine(TAILORING)
  local keepRank = prof.rank
  C.done[TAILORING][1] = true
  local second = Pl.calculate(TAILORING, 70)
  prof.rank = first.steps[1].to
  check(second and Pl.saved(TAILORING) == second and not C.done[TAILORING][1], "a new route, marks gone")
  check(Pl.undo(TAILORING), "undo")
  check(Pl.saved(TAILORING) == first and C.done[TAILORING][1], "the route before, with its marks")
  check(Pl.undo(TAILORING), "undo again")
  check(Pl.saved(TAILORING) == second, "swaps back")
  Pl.undo(TAILORING)
  check(Pl.forget(TAILORING), "forget")
  eq(Pl.saved(TAILORING), nil, "no route")
  check(not Pl.forget(TAILORING), "nothing left to forget")
  check(Pl.undo(TAILORING), "undo the forget")
  check(Pl.saved(TAILORING) == first and C.done[TAILORING][1], "it is back, marks too")
  prof.rank = keepRank
  -- the very first Calculate undone: no route again
  C.routes[TAILORING], C.done[TAILORING], C.prev[TAILORING] = nil, nil, nil
  Pl.calculate(TAILORING, 75)
  Pl.undo(TAILORING)
  eq(Pl.saved(TAILORING), nil, "undo of the first route: none again")
  -- the planner page has the buttons
  ns.openPlanner(TAILORING)
  local row = ns.options.buttons
  eq(row.buttons[3]:GetText(), "Forget route", "Forget route button")
  eq(row.buttons[4]:GetText(), "Undo", "Undo button")
  row.buttons[4]:GetScript("OnClick")(row.buttons[4])
  check(Pl.saved(TAILORING), "Undo on the page brings the route back")
  row.buttons[3]:GetScript("OnClick")(row.buttons[3])
  eq(Pl.saved(TAILORING), nil, "Forget route on the page")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

print(("wayback: %d passed, %d failed"):format(passes, #failures))
return #failures
