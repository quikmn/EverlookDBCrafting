-- Offline tests for crafting plans (CraftList.lua, CraftListWindow.lua) against wowmock.lua, in their own Lua state:
-- the old single queue split into plans by who crafts it, the plan for this character opening at login, new, rename,
-- clear and delete, Queue buttons naming the plan they add to, a craft taking one off in another plan, the window's
-- plan tabs (More when they don't fit, the open tab's menu), the search (recipes, materials, professions,
-- characters, matches in other plans one click away), the empty state, the list's scroll bar (drag, track, wheel),
-- the home's skill line for a profession not learned yet, and the API's plans (v10).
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

local L, LW
local BOLT_SPELL, CLOAK, VEST, ROUGH, HEAL = 2963, 2387, 2385, 3918, 1245246
local LINEN, THREAD = 2589, 2320
local ME

local function planNamed(name)
  for _, p in ipairs(L.plans()) do if p.name == name then return p end end
end

step("loads; the old single queue (v0.18) is waiting to be split", function()
  loadToc()
  MOCK.Fire("ADDON_LOADED", ADDON)
  L, LW = ns.craftList, ns.listWindow
  check(L and LW and L.plans and L.newPlan, "plans missing")
  local me = ns.me()
  ME = me.name
  me.profs[197] = { rank = 60, max = 75, known = { [BOLT_SPELL] = true, [CLOAK] = true } }
  me.bags = { [LINEN] = 4 }
  EverlookCraftDB.chars["Player-1-Fake"] = { name = "Fake", profs = { [202] = { rank = 150, max = 150, known = { [ROUGH] = true } } }, bags = {}, bank = {} }
  EverlookCraftDB.plans, EverlookCraftDB.planActive = nil, nil
  EverlookCraftDB.list = { { spell = CLOAK, n = 2 }, { spell = ROUGH, n = 5 }, { spell = HEAL, n = 3 }, { spell = VEST, n = 1 } }
end)

step("the old queue becomes plans by who crafts it: you, Fake's Engineering, Alchemy no one has", function()
  local plans = L.plans()
  eq(EverlookCraftDB.list, nil, "the old list is gone")
  eq(#plans, 3, "three plans")
  local mine = planNamed(ME .. ": Tailoring")
  check(mine, "no plan for your Tailoring")
  eq(mine.char, ME, "for you")
  eq(#mine.list, 2, "the cloak and the vest")
  local fake = planNamed("Fake: Engineering")
  check(fake and fake.char == "Fake" and #fake.list == 1, "Fake's plan")
  local alch = planNamed("Alchemy")
  check(alch and alch.char == nil and alch.list[1].spell == HEAL, "Alchemy plan with no one")
  eq(L.plans(), plans, "split once")
end)

step("at login the plan made for this character opens", function()
  L.setActive(planNamed("Fake: Engineering").id)
  MOCK.Fire("PLAYER_LOGIN")
  eq(L.active().name, ME .. ": Tailoring", "your plan")
  -- a plan you chose among your own stays open
  local mine2 = L.newPlan("Bags")
  L.pickDefault()
  eq(L.active(), mine2, "the last used of your plans")
  L.deletePlan(mine2.id)
end)

step("Queue buttons add to the open plan and say which; counts are per plan", function()
  L.setActive(planNamed("Alchemy").id)
  L.add(CLOAK, 1)
  eq(L.find(CLOAK).n, 1, "the cloak in Alchemy")
  check(L.addedText(ns.recipeBySpell(CLOAK)):find("\"Alchemy\"", 1, true), "names the plan: " .. L.addedText(ns.recipeBySpell(CLOAK)))
  eq(L.find(CLOAK, planNamed(ME .. ": Tailoring")).n, 2, "your plan's count untouched")
  L.remove(CLOAK)
  eq(#L.entries(), 1, "removed from Alchemy only")
  check(L.find(CLOAK, planNamed(ME .. ": Tailoring")), "still in your plan")
end)

step("a craft takes one off in the plan that has it, open or not", function()
  L.setActive(planNamed("Alchemy").id)
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", CLOAK)
  eq(L.find(CLOAK, planNamed(ME .. ": Tailoring")).n, 1, "one off the cloak in your plan")
  MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", CLOAK)
  eq(L.find(CLOAK, planNamed(ME .. ": Tailoring")), nil, "the last one takes it off that plan")
  L.setActive(planNamed(ME .. ": Tailoring").id)
  L.add(CLOAK, 2)
end)

step("new, rename, clear and delete; names stay unique; the last plan can't vanish", function()
  local n0 = #L.plans()
  local p = L.newPlan()
  eq(p.name, "New plan", "name")
  eq(L.active(), p, "opened")
  eq(p.char, ME, "for you")
  eq(L.newPlan().name, "New plan 2", "unique name")
  check(L.renamePlan(p.id, "  Alchemy  "), "rename")
  eq(p.name, "Alchemy 2", "renamed, kept unique")
  check(not L.renamePlan(p.id, "   "), "blank name refused")
  L.add(VEST, 2)
  L.clear()
  eq(#p.list, 0, "cleared")
  check(L.plan(p.id), "the plan stays after Clear")
  L.deletePlan(p.id)
  L.deletePlan(planNamed("New plan 2").id)
  eq(#L.plans(), n0, "deleted")
  local d = EverlookCraftDB
  local saved, savedActive = d.plans, d.planActive
  d.plans = { { id = 99, name = "Only", list = {} } }
  d.planActive = 99
  L.deletePlan(99)
  eq(#L.plans(), 1, "a fresh plan")
  eq(L.active().name, "My plan", "named My plan")
  d.plans, d.planActive = saved, savedActive
  L.setActive(planNamed(ME .. ": Tailoring").id)
end)

step("search: recipes, materials (with their recipe), professions and characters; other plans one click away", function()
  local tree = L.tree()
  local function names(rows)
    local out = {}
    for _, r in ipairs(rows) do
      out[#out + 1] = r.root and r.r.name or r.also and ("also:" .. r.name) or r.head and ("head:" .. r.text)
        or r.note and "note" or r.buy and ("buy:" .. ns.itemInfo(r.id)) or ns.itemInfo(r.id)
    end
    return table.concat(out, ", ")
  end
  local all = LW.rows(tree, "")
  local cloak = LW.rows(tree, "linen cloak")
  check(cloak[1].root and cloak[1].r.spell == CLOAK, "recipe by name: " .. names(cloak))
  check(#cloak < #all, "filtered")
  local thread = LW.rows(tree, "  THREAD ")
  for _, r in ipairs(thread) do
    check(r.root or r.head or r.buy or r.also or (ns.itemInfo(r.id)):lower():find("thread"), "a row that doesn't match: " .. names(thread))
  end
  check(thread[1].root, "a material under its recipe: " .. names(thread))
  local prof = LW.rows(tree, "tailoring")
  local roots, rootsAll = 0, 0
  for _, r in ipairs(prof) do if r.root then roots = roots + 1 end end
  for _, r in ipairs(all) do if r.root then rootsAll = rootsAll + 1 end end
  eq(roots, rootsAll, "profession: every recipe of the plan")
  local fake = LW.rows(tree, "fake")
  eq(fake[1].note, true, "nothing here: " .. names(fake))
  local also = fake[#fake]
  check(also.also == planNamed("Fake: Engineering").id and also.n == 1, "also in Fake's plan: " .. names(fake))
  local eng = LW.rows(tree, "engineering")
  check(eng[#eng].also, "a profession in another plan")
end)

step("the window: a tab per plan, the open one marked; a click opens a plan, the open tab's menu", function()
  LW.open()
  local f = EverlookCraftList
  check(f and f:IsShown(), "window")
  check(f.strip and f.search and f.newTab, "tabs and search")
  local shown = 0
  for i, p in ipairs(L.plans()) do
    local b = f.tabs[i]
    check(b:IsShown(), "tab hidden: " .. p.name)
    eq(b.label:GetText(), p.name, "tab label")
    eq(b.active, p == L.active(), "active mark")
    shown = shown + 1
  end
  eq(shown, 3, "three tabs")
  check(not f.moreTab:IsShown(), "More without overflow")
  local fakeTab
  for _, b in ipairs(f.tabs) do if b.planId == planNamed("Fake: Engineering").id then fakeTab = b end end
  fakeTab:GetScript("OnClick")(fakeTab, "LeftButton")
  eq(L.active().name, "Fake: Engineering", "a click opens the plan")
  check(fakeTab.active, "its tab is marked")
  check(f.planLine:GetText():find("For Fake", 1, true), "who it's for: " .. tostring(f.planLine:GetText()))
  fakeTab:GetScript("OnClick")(fakeTab, "LeftButton")
  check(LibStub("EverlookUI-1").IsPopupShown(), "the open tab's menu")
  LibStub("EverlookUI-1").ClosePopup()
  L.setActive(planNamed(ME .. ": Tailoring").id)
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("+ New plan: the name box sits on the new plan's tab; Escape takes the plan away and you're back where you were", function()
  local f = EverlookCraftList
  local before, was = #L.plans(), L.active()
  f.newTab:GetScript("OnClick")(f.newTab, "LeftButton")
  eq(#L.plans(), before + 1, "a new plan")
  check(f.rename:IsShown(), "its name box")
  local tab
  for _, b in ipairs(f.tabs) do if b.planId == f.rename.planId then tab = b end end
  local _, rel = f.rename:GetPoint()
  check(tab and rel == tab, "the box is over the new plan's own tab")
  check(f.renameHint:IsShown() and f.renameHint:GetText():find("Esc", 1, true), "says how to cancel")
  f.rename:GetScript("OnEscapePressed")(f.rename)
  eq(#L.plans(), before, "Escape: the new plan is gone")
  eq(L.active(), was, "and the plan you were on is open again")
  check(not f.rename:IsShown() and not f.renameHint:IsShown(), "box and hint gone")
  -- Enter keeps it
  f.newTab:GetScript("OnClick")(f.newTab, "LeftButton")
  f.rename:SetText("Gifts")
  f.rename:GetScript("OnEnterPressed")(f.rename)
  eq(L.active().name, "Gifts", "Enter: the plan is made with its name")
  L.deletePlan(L.active().id)
  L.setActive(was.id)
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("removing a plan is in plain sight: an x on the open tab, Rename and Delete plan in the plan line", function()
  local UIL = LibStub("EverlookUI-1")
  local f = EverlookCraftList
  local was = L.active()
  local before = #L.plans()
  local function tabOf(p) for _, b in ipairs(f.tabs) do if b.planId == p.id and b:IsShown() then return b end end end
  -- the x shows on the open plan's tab only
  for i, p in ipairs(L.plans()) do eq(f.tabs[i].x:IsShown(), p == was, "x on the open tab only: " .. p.name) end
  check(f.planRename:IsShown() and f.planDelete:IsShown(), "Rename and Delete plan under the tabs")
  -- an empty plan: the x deletes it at once
  local p = L.newPlan("Scratch")
  local tab = tabOf(p)
  check(tab and tab.x:IsShown(), "the new plan's x")
  tab.x:GetScript("OnClick")(tab.x, "LeftButton")
  check(not UIL.IsPopupShown(), "an empty plan doesn't ask")
  eq(#L.plans(), before, "gone at once")
  -- a plan with recipes asks first
  p = L.newPlan("Scratch")
  L.add(VEST, 2)
  tab = tabOf(p)
  tab.x:GetScript("OnClick")(tab.x, "LeftButton")
  check(UIL.IsPopupShown(), "a plan with recipes asks first")
  check(L.plan(p.id), "still there while it asks")
  UIL.ClosePopup()
  check(L.plan(p.id), "closing the question keeps the plan")
  -- the plan line's links
  f.planRename:GetScript("OnClick")(f.planRename, "LeftButton")
  check(f.rename:IsShown() and f.rename.planId == p.id, "Rename opens the name box")
  f.rename:GetScript("OnEscapePressed")(f.rename)
  check(L.plan(p.id) and p.name == "Scratch", "Escape on a plain rename keeps the plan and its name")
  f.planDelete:GetScript("OnClick")(f.planDelete, "LeftButton")
  check(UIL.IsPopupShown(), "Delete plan asks for a plan with recipes")
  UIL.ClosePopup()
  L.clear()
  f.planDelete:GetScript("OnClick")(f.planDelete, "LeftButton")
  check(not L.plan(p.id), "Delete plan on an empty plan: gone at once")
  L.setActive(was.id)
  eq(#L.plans(), before, "plans as before")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("new plans you leave untouched don't pile up", function()
  local f = EverlookCraftList
  local was = L.active()
  local before = #L.plans()
  f.newTab:GetScript("OnClick")(f.newTab, "LeftButton")
  f.rename:GetScript("OnEnterPressed")(f.rename) -- Enter on the default name
  eq(L.active().name, "New plan", "a new plan with the default name")
  local blank = L.active()
  -- + New plan again: no second empty plan, the name box is on the one you have
  f.newTab:GetScript("OnClick")(f.newTab, "LeftButton")
  eq(#L.plans(), before + 1, "pressing it again doesn't make another")
  eq(f.rename.planId, blank.id, "the name box is on the empty one")
  f.rename:GetScript("OnEscapePressed")(f.rename)
  check(L.plan(blank.id), "Escape there keeps it (it was there before the press)")
  -- going to another plan takes the untouched one away
  L.setActive(was.id)
  eq(#L.plans(), before, "left untouched: taken away")
  -- one you named, or put a recipe in, stays
  local named = L.newPlan("Gifts")
  L.setActive(was.id)
  check(L.plan(named.id), "a named plan stays")
  L.deletePlan(named.id)
  local used = L.newPlan()
  L.add(VEST, 1)
  L.setActive(was.id)
  check(L.plan(used.id), "a plan with a recipe stays")
  L.deletePlan(used.id)
  L.setActive(was.id)
  eq(#L.plans(), before, "plans as before")
end)

step("tabs that don't fit go under More; the open one always shows", function()
  local shown, more = LW.fitTabs({ 100, 100, 100, 100 }, 4, 330, 90, 60)
  check(more, "overflow")
  check(shown[4], "the open plan shows")
  local n = 0
  for i = 1, 4 do if shown[i] then n = n + 1 end end
  eq(n, 1, "room for the open one only: 330 - 92 new - 62 more")
  shown, more = LW.fitTabs({ 50, 50 }, 1, 400, 90, 60)
  check(not more and shown[1] and shown[2], "everything fits")
  shown, more = LW.fitTabs({ 50, 50 }, 1, nil, 90, 60)
  check(not more, "no width yet: all")
end)

step("the search box filters the open plan; a match elsewhere opens that plan with one click", function()
  local f = EverlookCraftList
  f.list:SetHeight(400)
  f.search:SetText("linen cloak")
  f.search:GetScript("OnTextChanged")(f.search, true)
  check(f.list.items[1].root and f.list.items[1].r.spell == CLOAK, "filtered list")
  check(f.search.clear:IsShown(), "x to clear")
  f.search:SetText("rough")
  f.search:GetScript("OnTextChanged")(f.search, true)
  local last = f.list.items[#f.list.items]
  check(last.also, "also in another plan")
  local row
  for _, r in ipairs(f.list.rows) do if r.item == last then row = r end end
  check(row, "the also row is drawn")
  row:GetScript("OnClick")(row, "LeftButton")
  eq(L.active().name, "Fake: Engineering", "opened")
  check(f.list.items[1].root and f.list.items[1].r.spell == ROUGH, "the search stays: " .. tostring(f.list.items[1].text))
  f.search:GetScript("OnEscapePressed")(f.search)
  f.search:GetScript("OnTextChanged")(f.search, true)
  eq(LW.query, "", "Escape clears")
  L.setActive(planNamed(ME .. ": Tailoring").id)
end)

step("an empty plan says what plans are for and how things get there, with no typed commands", function()
  local f = EverlookCraftList
  local p = L.newPlan("Empty")
  check(f.emptyState:IsShown(), "empty state")
  local text = f.emptyState.text:GetText() .. " " .. f.hint:GetText() .. " " .. f.sub:GetText()
  check(text:find("Queue", 1, true), "how things get here")
  check(not text:find("/ecraft", 1, true), "a typed command: " .. text)
  eq(f.primary.label:GetText(), "Browse recipes", "button")
  for _, w in ipairs({ "recording", "pause", "streaming" }) do check(not text:lower():find(w), "word " .. w) end
  L.deletePlan(p.id)
  check(not f.emptyState:IsShown(), "entries again")
  check(f.sub:GetText():find("shopping list", 1, true), "the purpose line")
end)

step("the list's scroll bar: drag the thumb, click the track, the wheel", function()
  local f = EverlookCraftList
  local v = f.list
  v:SetHeight(200) -- 4 rows of 38 + 3
  local items = {}
  for i = 1, 40 do items[i] = { note = true, text = "row " .. i } end
  v:SetItems(items)
  local bar = v.bar
  check(bar.Update and bar:IsShown(), "the shared scroll bar shows")
  bar:SetHeight(200)
  bar:Update()
  local cy = 300
  local oldCursor, oldDown = GetCursorPosition, IsMouseButtonDown
  GetCursorPosition = function() return 10, cy end
  IsMouseButtonDown = function() return true end
  bar.thumb:GetScript("OnMouseDown")(bar.thumb, "LeftButton")
  cy = 300 - (200 - bar.thumb:GetHeight()) / 2
  bar.thumb:GetScript("OnUpdate")(bar.thumb, 0)
  local maxOff = 40 - v:Visible()
  eq(v.offset, math.floor(maxOff / 2 + 0.5), "dragged half way")
  IsMouseButtonDown = function() return false end
  bar.thumb:GetScript("OnUpdate")(bar.thumb, 0)
  local before = v.offset
  cy = 100
  bar:GetScript("OnMouseDown")(bar, "LeftButton")
  eq(v.offset, before + v:Visible() - 1, "a page down")
  v:GetScript("OnMouseWheel")(v, 1)
  eq(v.offset, before + v:Visible() - 4, "the wheel up")
  GetCursorPosition, IsMouseButtonDown = oldCursor, oldDown
  v:SetItems({ items[1] })
  check(not bar:IsShown(), "no bar when everything fits")
  LW.render()
end)

step("the home's skill line: a route for a profession not learned yet says so, never ?", function()
  local H = ns.home
  local oldRoute = ns.planButton.route
  ns.guide.skill = 171
  ns.planButton.route = function() return { to = 208, steps = { { from = 1, to = 50 }, { from = 50, to = 208 } } } end
  local s = H.status()
  ns.planButton.route = oldRoute
  ns.guide.skill = nil
  check(s and not s:find("?", 1, true), "a ? in: " .. tostring(s))
  check(s:find("Alchemy (not learned yet) to 208", 1, true), "status: " .. s)
end)

step("API v10: the open plan, every plan, open another", function()
  local api = EverlookCraftAPI
  eq(api.version, 10, "version")
  L.setActive(planNamed(ME .. ": Tailoring").id)
  local p = api.queuePlan()
  eq(p.name, ME .. ": Tailoring", "open plan")
  eq(p.plans, 3, "how many")
  local list = api.queuePlans()
  eq(#list, 3, "every plan")
  local fake
  for _, x in ipairs(list) do if x.name == "Fake: Engineering" then fake = x end end
  check(fake and fake.char == "Fake" and fake.n == 1 and not fake.active, "Fake's plan")
  check(api.queueSetPlan(fake.id), "open it")
  eq(api.queueCount(ROUGH), 5, "the queue calls use the open plan")
  check(not api.queueSetPlan(12345), "no such plan")
  check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

print(("%d passed, %d failed"):format(passes, #failures))
return #failures
