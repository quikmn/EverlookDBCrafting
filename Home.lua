-- EverlookDB Crafting's page in the EverlookDB home (/edb): where your route stands, and one click to the guide (or
-- the planner), the crafting queue, the recipe browser, Merchant's Favor, Craftsman's Writs and the planner.
local ADDON, ns = ...
local UI = LibStub and LibStub("EverlookUI-1", true)
if not (UI and UI.RegisterHomePage) then return end

local H = {}
ns.home = H

-- the profession the guide walks: its saved route, while there is still skill to gain on it
function H.route()
  local skill = (ns.guide and ns.guide.skill) or (EverlookCraftChar and EverlookCraftChar.lastSkill)
  if not skill or not ns.planButton then return nil end
  local rt = ns.planButton.route(skill)
  return rt and skill, rt
end

local function left(skill, rt, now)
  local done = EverlookCraftChar.done and EverlookCraftChar.done[skill] or {}
  local n = 0
  for i, st in ipairs(rt.steps or {}) do
    if not (now and now >= st.to) and not done[i] then n = n + 1 end
  end
  return n
end

-- "3 steps left"
function H.stepsLeft()
  local skill, rt = H.route()
  if not skill then return nil end
  local n = left(skill, rt, ns.plans.skillNow(skill))
  if n == 0 then return nil end
  return ("%d %s left"):format(n, n == 1 and "step" or "steps")
end

-- "Tailoring 151 / 225 · 3 steps left"
function H.status()
  local skill, rt = H.route()
  if not skill then return nil end
  local now = ns.plans.skillNow(skill)
  local text = ("%s %s / %d"):format(ns.profName(skill), now or "?", rt.to)
  local steps = H.stepsLeft()
  if steps then text = text .. " \194\183 " .. steps end
  return text
end

function H.openGuide()
  local skill = H.route()
  if ns.guide then ns.guide.open(skill) end
end

function H.openPlanner() ns.openPlanner() end
function H.openQueue() ns.listWindow.open() end
function H.openRecipes() ns.browserWindow.open() end
function H.openFavor() ns.favorWindow.open() end
function H.openWrits() ns.writsWindow.open() end

local function queueValue()
  local n = ns.craftList and EverlookCraftDB and #ns.craftList.entries() or 0
  if n == 0 then return "empty" end
  return n == 1 and "1 recipe" or (n .. " recipes")
end

function H.rows()
  local hasRoute = H.route() ~= nil
  local rows = {}
  if hasRoute then
    rows[#rows + 1] = { label = "Skill-up guide", icon = "book", value = H.stepsLeft, onClick = H.openGuide,
      desc = "The checklist that walks your route: what to buy, what to craft next." }
  else
    rows[#rows + 1] = { label = "Plan a profession", icon = "target", onClick = H.openPlanner,
      desc = "Pick a profession and a target: the cheapest way to level it at today's prices." }
  end
  rows[#rows + 1] = { label = "Crafting queue", icon = "list", value = queueValue, onClick = H.openQueue,
    desc = "Everything you plan to craft, and the materials still to get." }
  rows[#rows + 1] = { label = "Recipes", icon = "search", onClick = H.openRecipes,
    desc = "Every recipe: who teaches it, what it takes and what it costs." }
  rows[#rows + 1] = { label = "Merchant's Favor", icon = "coins", onClick = H.openFavor,
    desc = "Waylaid Crates ranked by gold per Favor." }
  rows[#rows + 1] = { label = "Craftsman's Writs", icon = "scroll", onClick = H.openWrits,
    desc = "Your reputation plan and today's hand-ins." }
  if hasRoute then
    rows[#rows + 1] = { label = "Planner", icon = "map", onClick = H.openPlanner,
      desc = "Plan another profession or a new target." }
  end
  return rows
end

-- the gold button: the guide when there is a route, else the planner
H.primary = {
  label = function() return H.route() and "Open guide" or "Plan a profession" end,
  onClick = function() if H.route() then H.openGuide() else H.openPlanner() end end,
}

H.page = UI.RegisterHomePage({
  addon = ADDON,
  status = H.status,
  rows = H.rows,
  primary = H.primary,
  settings = function() ns.app:Open() end,
})
