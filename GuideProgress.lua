-- The guide while a route is worked out (New route from your skill now, "not this one", the planner's Calculate): a small progress line
-- above its bottom buttons, in the place of the hint, until the new route is in. Plans.calculateAsync drives it.
local _, ns = ...

local PAD = 14
local bar

local function ensure(f)
  if bar then return bar end
  local T = ns.widgets.theme()
  bar = ns.widgets.Progress(f, 100, T, 3)
  bar:SetPoint("BOTTOMLEFT", PAD + 2, 30)
  bar:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
  bar:SetFrameLevel(f:GetFrameLevel() + 5)
  bar:Hide()
  return bar
end

local prev = ns.onPlanProgress
ns.onPlanProgress = function(job, running)
  if prev then prev(job, running) end
  local G = ns.guide
  local f = G and G.frame
  if not f then return end
  local b = ensure(f)
  if running then
    b:Set(running)
    if not b:IsShown() then b:Show(); if f.hint then f.hint:Hide() end end
  elseif b:IsShown() then
    b:Hide()
    if f.hint then f.hint:Show() end
  end
end
