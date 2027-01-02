-- The Craftsman's Writs window (/ecraft writs): your trade-logistics reputation (Azeroth Commerce Authority or Durotar
-- Supply and Logistics), how far it is to the next standing and to your goal, and three lists:
--   Hand in: the writs in your bags and the ones the plan buys that this character hasn't done, zone by zone (where
--     you are first), each with its customer, where they stand and a Waypoint button (TomTom, else the game's map
--     pin); writs in your bags it has already done at the end (writs are one-time quests: sell those).
--   Plan: the cheapest mix of writs (writ + the item it asks for, bought or crafted) for your goal, each writ once,
--     none above your level, within what the auction house has up, plus the one-time quests "You're Hired!" and
--     "Special Deliveries": how many, the gold and the reputation.
--   All writs: every writ for your side, ranked by gold per reputation; the ones that can't be ranked say why.
-- Unknowns are said plainly: a customer nobody has found yet, a spot that isn't confirmed, Artisan reputation no
-- player has seen yet. One filled button: send the plan to EverlookDB Auctions as one shopping list. It stays open on
-- its own: no other window opens or closes it.
local _, ns = ...

local UI = LibStub("EverlookUI-1")

local WW = {}
ns.writsWindow = WW

local ROW_H = 70
local DOT = "  \194\183  "
local MUTE, ON, GOLD, GREEN, WARN = "|cff8d94a3", "|cffffffff", "|cffffd100", "|cff62cf88", "|cffff9933"

local f, T

local function W() return ns.writs end
local function S() return ns.settings() end

local function commas(n)
  local s = tostring(math.floor(n + 0.5))
  local neg = s:sub(1, 1) == "-" and "-" or ""
  s = s:gsub("^-", "")
  s = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return neg .. s
end
WW.commas = commas

-- the second and third line of a row
function WW.lines(res)
  local w = res.w
  local l2, l3 = {}, {}
  if w.map then
    l2[#l2 + 1] = "|cff5aa9ff" .. ns.map.zoneName(w.map) .. "|r"
    l2[#l2 + 1] = ("%s%s|r %.1f %.1f"):format(ON, w.who or "customer", w.x, w.y)
  else
    l2[#l2 + 1] = WARN .. (w.who and (w.who .. ": spot unknown") or "customer unknown") .. "|r"
  end
  l2[#l2 + 1] = ns.profName(w.skill)
  if w.object then l2[#l2 + 1] = "an object, not a person" end
  if w.disputed then l2[#l2 + 1] = WARN .. "spot not confirmed|r" end
  if w.side ~= "n" then l2[#l2 + 1] = (w.side == "h" and "Horde" or "Alliance") .. " only" end
  -- the cost: writ + item = total
  local writ
  if res.writ.how == "owned" then writ = ("writ %s (you have %d)"):format(ns.money(0), res.writ.have)
  elseif res.writ.cost then writ = "writ " .. ON .. ns.money(res.writ.cost) .. "|r"
  else writ = "writ: not on the auction house" end
  local it = res.item
  local item = it.cost and (("%s %s%s|r (%s)"):format(W().title(w), ON, ns.money(it.cost), W().itemHow(it)))
    or (W().title(w) .. ": no price")
  l3[#l3 + 1] = writ .. "  +  " .. item .. (res.total and ("  =  " .. ON .. ns.money(res.total) .. "|r") or "")
  if res.why and not res.total then l3 = { MUTE .. "Not ranked: " .. res.why .. "|r" } end
  return table.concat(l2, DOT), table.concat(l3, DOT)
end

-- what the status column says
function WW.statusText(res)
  if res.done then return GREEN .. "done|r" end
  if res.low then return WARN .. "level " .. res.w.level .. "|r" end
  if res.bags > 0 then return ON .. "in your bags|r" end
  if res.writ.how == "owned" then return ON .. "on an alt|r" end
  if res.writ.how == "ah" then return MUTE .. "buy|r" end
  return MUTE .. "-|r"
end

local function tooltip(owner, res)
  local w = res.w
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine("Craftsman's Writ: " .. W().title(w), 1, 1, 1)
  GameTooltip:AddLine(("%s writ, %s. Hand in the writ and %s."):format(W().tierName(w), ns.profName(w.skill),
    w.n > 1 and (w.n .. " " .. ns.itemInfo(w.item)) or ns.itemInfo(w.item)), 0.8, 0.8, 0.8, true)
  GameTooltip:AddLine("Customer: " .. W().whereText(w), 0.8, 0.8, 0.8, true)
  if w.disputed then GameTooltip:AddLine("Two spots are listed for this one; the waypoint uses the last one seen.", 1, 0.6, 0.2, true) end
  if not w.map then GameTooltip:AddLine("Nobody has found this writ's customer yet, so it stays out of the plan.", 1, 0.6, 0.2, true) end
  GameTooltip:AddLine(W().repText(w) .. " with " .. W().factionName() .. (w.pouch and ", and a coin pouch" or "") .. ".", 1, 0.82, 0, true)
  if w.rep and not w.seen then
    GameTooltip:AddLine("No player has reported this turn-in yet; the reputation is what the quest data says.", 0.55, 0.58, 0.64, true)
  end
  GameTooltip:AddLine("Once per character" .. (w.level and w.level > 0 and (", from level " .. w.level) or "") .. ".", 0.55, 0.58, 0.64)
  if res.done then GameTooltip:AddLine("You've done this one: sell the writ.", 0.4, 0.8, 0.53) end
  if res.why then GameTooltip:AddLine("Not ranked: " .. res.why, 1, 0.5, 0.5, true) end
  GameTooltip:Show()
end

local function buildRow(list)
  local r = ns.widgets.RowCard(list, T)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(28, 28)
  r.icon:SetPoint("LEFT", 12, 0)
  r.rank = UI.Text(r, T.fontSmall, T.muted)
  r.rank:SetPoint("TOPLEFT", 8, -4)
  r.name = UI.Text(r, T.font, T.text)
  r.name:SetPoint("TOPLEFT", 50, -7)
  r.name:SetWordWrap(false)
  r.l2 = UI.Text(r, T.fontSmall + 1, T.muted)
  r.l2:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4)
  r.l2:SetWordWrap(false)
  r.l3 = UI.Text(r, T.fontSmall + 1, T.muted)
  r.l3:SetPoint("TOPLEFT", r.l2, "BOTTOMLEFT", 0, -4)
  r.l3:SetWordWrap(false)
  r.rep = UI.Text(r, T.font, T.text)
  r.rep:SetJustifyH("RIGHT")
  r.per = UI.Text(r, T.font, T.text)
  r.per:SetJustifyH("RIGHT")
  r.state = UI.Text(r, T.fontSmall + 1, T.muted)
  r.state:SetJustifyH("RIGHT")
  r.way = ns.widgets.SmallButton(r, "Waypoint", function() if r.item then W().waypoint(r.item.w) end end, 84)
  r.way:SetPoint("TOPRIGHT", -8, -10)
  r.way:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Waypoint", 1, 1, 1)
    GameTooltip:AddLine("Puts a waypoint on this writ's customer: in TomTom when it is installed, else on the game's map. Click again to take it off.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  r.way:HookScript("OnLeave", function() GameTooltip:Hide() end)
  r.rep:SetPoint("TOPRIGHT", -102, -8)
  r.per:SetPoint("TOPRIGHT", r.rep, "BOTTOMRIGHT", 0, -4)
  r.state:SetPoint("TOPRIGHT", r.per, "BOTTOMRIGHT", 0, -4)
  for _, t in ipairs({ r.name, r.l2, r.l3 }) do t:SetPoint("RIGHT", r, "RIGHT", -250, 0) end
  r:SetScript("OnClick", function(self)
    if not self.item then return end
    if IsShiftKeyDown() then
      local link = ns.itemLink(self.item.w.id)
      if link and ChatEdit_InsertLink then pcall(ChatEdit_InsertLink, link) end
    end
  end)
  r:HookScript("OnEnter", function(self) if self.item then tooltip(self, self.item) end end)
  r:HookScript("OnLeave", function() GameTooltip:Hide() end)
  return r
end

local function paintRow(r, e, i)
  local res = e.res or e
  r.item = res
  local w = res.w
  local _, icon, q = ns.itemInfo(w.item)
  ns.widgets.SetAnyIcon(r.icon, icon, T)
  local mode = S().writMode
  r.rank:SetText(mode ~= "today" and res.perRep and tostring(i) or "")
  local copies = e.n and e.n > 1 and ("  " .. ON .. "x" .. e.n .. "|r") or ""
  r.name:SetText(("|cff%s%s|r  %s%s|r%s"):format(ns.qualityColor(q), W().title(w), MUTE, W().tierName(w), copies))
  local l2, l3 = WW.lines(res)
  r.l2:SetText(l2)
  r.l3:SetText(l3)
  if w.rep then
    r.rep:SetText(GOLD .. "+" .. (e.rep or w.rep) .. " rep|r" .. (w.seen and "" or (WARN .. " *|r")))
  else
    r.rep:SetText(MUTE .. "rep unknown|r")
  end
  if e.gold and e.n then r.per:SetText(ON .. "~" .. ns.money(e.gold) .. "|r")
  else r.per:SetText(res.perRep and (MUTE .. "per rep:|r ~" .. ns.money(res.perRep)) or (MUTE .. "per rep: ?|r")) end
  r.state:SetText(WW.statusText(res))
  r.way:SetUsable(w.map ~= nil)
  r:SetBase(T.surface)
  r:SetSelected(false)
  if res.done then r:SetAlpha(0.6) else r:SetAlpha(1) end
end

local function chip(parent, label, onClick, width) return ns.widgets.Chip(parent, label, onClick, width) end

local function tipOn(frame, title, text)
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title, 1, 1, 1)
    GameTooltip:AddLine(text, 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function make()
  if f then return f end
  f = ns.widgets.Window({ name = "EverlookCraftWrits", posKey = "writs", title = "Craftsman's Writs", icon = "scroll",
    width = 820, height = 640, minWidth = 780, minHeight = 420, point = "CENTER", x = 240, y = 10, top = 184,
    hint = "Hand in a writ and the item it asks for at its customer, once per writ per character." })
  T = f.T
  local v = { host = f }
  -- the goal: a standing, or this much more reputation; and the side
  local goalBar = CreateFrame("Frame", nil, f)
  goalBar:SetPoint("TOPLEFT", 16, -ns.widgets.HEAD)
  goalBar:SetPoint("RIGHT", f, "RIGHT", -16, 0)
  goalBar:SetHeight(26)
  local gl = UI.Text(goalBar, T.fontSmall + 1, T.muted)
  gl:SetPoint("LEFT", 0, 0)
  gl:SetText("Goal")
  v.targets = {}
  local prev = gl
  for t = 5, 8 do
    local b = chip(goalBar, W().STANDINGS[t], function() S().writTarget = t; S().writGain = 0; WW.render() end, 72)
    b:SetPoint("LEFT", prev, "RIGHT", prev == gl and 8 or 4, 0)
    v.targets[t] = b
    prev = b
  end
  local orl = UI.Text(goalBar, T.fontSmall + 1, T.muted)
  orl:SetPoint("LEFT", prev, "RIGHT", 10, 0)
  orl:SetText("or +")
  v.gain = UI.EditBox(goalBar, 64, 22)
  v.gain:SetPoint("LEFT", orl, "RIGHT", 6, 0)
  v.gain:SetNumeric(true)
  v.gain:SetMaxLetters(5)
  local function setGain(box)
    local n = tonumber(box:GetText() or "") or 0
    if n ~= (tonumber(S().writGain) or 0) then S().writGain = n; WW.render() end
  end
  v.gain:SetScript("OnEnterPressed", function(self) setGain(self); self:ClearFocus() end)
  -- Escape: the number that was there comes back
  v.gain:SetScript("OnEscapePressed", function(self)
    local g = tonumber(S().writGain) or 0
    self:SetText(g > 0 and tostring(g) or "")
    self:ClearFocus()
  end)
  v.gain:HookScript("OnEditFocusLost", function(self) setGain(self) end)
  local rl = UI.Text(goalBar, T.fontSmall + 1, T.muted)
  rl:SetPoint("LEFT", v.gain, "RIGHT", 6, 0)
  rl:SetText("reputation")
  v.horde = chip(goalBar, "Horde", function() S().writSide = "h"; WW.render() end, 58)
  v.horde:SetPoint("RIGHT", 0, 0)
  v.alliance = chip(goalBar, "Alliance", function() S().writSide = "a"; WW.render() end, 66)
  v.alliance:SetPoint("RIGHT", v.horde, "LEFT", -4, 0)
  -- what the list shows, and the writ ranks
  local showBar = CreateFrame("Frame", nil, f)
  showBar:SetPoint("TOPLEFT", goalBar, "BOTTOMLEFT", 0, -6)
  showBar:SetPoint("RIGHT", f, "RIGHT", -16, 0)
  showBar:SetHeight(24)
  local sl = UI.Text(showBar, T.fontSmall + 1, T.muted)
  sl:SetPoint("LEFT", 0, 0)
  sl:SetText("Show")
  v.modes = {}
  prev = sl
  for _, m in ipairs({ { "today", "Hand in", 74 }, { "plan", "Plan", 56 }, { "all", "All writs", 80 } }) do
    local b = chip(showBar, m[2], function() S().writMode = m[1]; WW.render() end, m[3])
    b:SetPoint("LEFT", prev, "RIGHT", prev == sl and 8 or 4, 0)
    v.modes[m[1]] = b
    prev = b
  end
  v.tiers = {}
  local right
  for t = 4, 0, -1 do
    if t ~= 1 then
      local b = chip(showBar, t == 0 and "All" or W().TIERS[t], function() S().writTier = t; WW.render() end, t == 0 and 40 or 84)
      if right then b:SetPoint("RIGHT", right, "LEFT", -4, 0) else b:SetPoint("RIGHT", 0, 0) end
      v.tiers[t] = b
      right = b
    end
  end
  -- the plan: what it comes to
  local planBar = CreateFrame("Frame", nil, f)
  planBar:SetPoint("TOPLEFT", showBar, "BOTTOMLEFT", 0, -6)
  planBar:SetPoint("RIGHT", f, "RIGHT", -16, 0)
  planBar:SetHeight(24)
  local pl = UI.Text(planBar, T.fontSmall + 1, T.muted)
  pl:SetPoint("LEFT", 0, 0)
  pl:SetText("Plan")
  prev = pl
  v.favor = ns.widgets.SmallButton(planBar, "Merchant's Favor", function() ns.favorWindow.open() end, 124)
  v.favor:SetPoint("RIGHT", 0, 0)
  tipOn(v.favor, "Merchant's Favor", "Opens the Waylaid Crates window: which crate gives the most Merchant's Favor for the least gold.")
  v.trade = ns.widgets.SmallButton(planBar, "Trade plan", function() ns.tradePlanWindow.open() end, 92)
  v.trade:SetPoint("RIGHT", v.favor, "LEFT", -6, 0)
  tipOn(v.trade, "Trade faction plan", "What this character has done with the trade faction and what to do next: the quests, the recipes worth buying, Revered and Exalted.")
  v.planText = CreateFrame("Button", nil, planBar)
  v.planText:SetPoint("LEFT", prev, "RIGHT", 12, 0)
  v.planText:SetPoint("RIGHT", v.trade, "LEFT", -10, 0)
  v.planText:SetHeight(22)
  v.planText.text = UI.Text(v.planText, T.fontSmall + 1, T.muted)
  v.planText.text:SetAllPoints(v.planText)
  v.planText.text:SetJustifyH("LEFT")
  v.planText.text:SetWordWrap(false)
  v.planText:SetScript("OnEnter", function(self) WW.planTooltip(self) end)
  v.planText:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- notes: sealed writs to open, the Forger's Quill, the Shipping Label and the one-time quests (hover for all of them)
  v.notes = CreateFrame("Button", nil, f)
  v.notes:SetPoint("TOPLEFT", planBar, "BOTTOMLEFT", 0, -8)
  v.notes:SetPoint("RIGHT", f, "RIGHT", -16, 0)
  v.notes:SetHeight(18)
  v.notes.text = UI.Text(v.notes, T.fontSmall + 1, T.muted)
  v.notes.text:SetAllPoints(v.notes)
  v.notes.text:SetJustifyH("LEFT")
  v.notes.text:SetWordWrap(false)
  v.notes:SetScript("OnEnter", function(self) WW.notesTooltip(self) end)
  v.notes:SetScript("OnLeave", function() GameTooltip:Hide() end)
  v.list = ns.widgets.VList(f.body, T, ROW_H, buildRow, paintRow, 4, "Nothing here yet.")
  v.list:SetAllPoints(f.body)
  v.list.emptyFn = WW.emptyText
  v.primary = f:SetPrimary("Add to shopping list", function() WW.sendPlan() end, 190)
  tipOn(v.primary, "Add to shopping list", "Puts every writ and item the plan buys at the auction house (or the " ..
    "materials, when crafting it is cheaper) on one shopping list, \"" .. W().PLAN_LIST .. "\", in EverlookDB Auctions, " ..
    "minus what you already have. Buy them in its Shopping tab.")
  -- the main area: the Merchant's Favor plan (TradeFocus.lua); the bars and the writ list are its details
  ns.tradeFocus.attach(f, { hide = { goalBar, showBar, planBar, v.notes, v.list }, details = function() end,
    note = "every writ, the hand-in list, the goal in reputation" })
  f:HookScript("OnShow", function() WW.render() end)
  f:HookScript("OnSizeChanged", function() if f:IsShown() then v.list:Render() end end)
  f.view, f.list = v, v.list
  return f
end

-- the header: "Azeroth Commerce Authority: Friendly 1,200 / 6,000  ·  4,800 to Honored  ·  goal Exalted: 40,800 more"
function WW.standingLine(st)
  local W_ = W()
  local t = { ON .. st.name .. "|r: " }
  local name = W_.STANDINGS[st.standing]
  if st.next then
    local lo, hi = W_.STARTS[st.standing], W_.STARTS[st.next]
    t[1] = t[1] .. ("%s%s|r %s / %s"):format(GOLD, name, commas(st.value - lo), commas(hi - lo))
    t[#t + 1] = commas(st.toNext) .. " to " .. W_.STANDINGS[st.next]
  else
    t[1] = t[1] .. GOLD .. name .. "|r " .. commas(st.value - W_.STARTS[8]) .. " / 999"
  end
  if st.need > 0 then t[#t + 1] = ("goal %s: %s%s more|r"):format(st.targetName, ON, commas(st.need))
  else t[#t + 1] = GREEN .. "goal " .. st.targetName .. " reached|r" end
  if not st.known then t[#t + 1] = MUTE .. "not met yet: counted from Neutral|r" end
  return table.concat(t, DOT)
end

-- "23 writs" / "23 writs + You're Hired!" (the one-time quests the plan takes)
local function planWhat(plan)
  local t = ("%d writ%s"):format(plan.writs, plan.writs == 1 and "" or "s")
  for _, x in ipairs(plan.steps or {}) do t = t .. " + " .. x.step.name end
  return t
end

-- what the plan bar says: "23 writs + You're Hired! · +9,875 rep · ~45g"
function WW.planLine(plan, st)
  if st and st.need <= 0 then return GREEN .. "Goal reached. Pick a higher one to plan more.|r" end
  if not plan or (plan.writs == 0 and #(plan.steps or {}) == 0) then
    return "|cffff8080No plan: " .. (plan and plan.short or "nothing to buy") .. ".|r"
  end
  local t = ("%s%s|r%s%s+%s rep|r%s%s~%s|r"):format(ON, planWhat(plan), DOT, GOLD, commas(plan.rep), DOT, ON, ns.money(plan.gold))
  if plan.short then t = t .. DOT .. WARN .. "short: " .. plan.short .. "|r" end
  if plan.unconfirmed > 0 then t = t .. DOT .. WARN .. "* " .. commas(plan.unconfirmed) .. " not confirmed|r" end
  return t
end

function WW.planTooltip(owner)
  local plan = WW.plan
  if not plan or (plan.writs == 0 and #(plan.steps or {}) == 0) then return end
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
  GameTooltip:AddLine(("%s for +%s reputation, ~%s"):format(planWhat(plan), commas(plan.rep), ns.money(plan.gold, true)), 1, 1, 1)
  for _, x in ipairs(plan.steps or {}) do
    local how = x.crates and ("%d stocked Waylaid Crates"):format(x.crates) or "comes with your third writ"
    GameTooltip:AddDoubleLine(("%s  |cffffd100+%s|r  (%s)"):format(x.step.name, commas(x.rep), how),
      x.gold > 0 and ("~" .. ns.money(x.gold)) or "free", 1, 1, 1, 1, 1, 1)
  end
  if (plan.favor or 0) > 0 then
    GameTooltip:AddLine(("The quests also give %d Merchant's Favor."):format(plan.favor), 0.4, 0.8, 0.53, true)
  end
  for i, p in ipairs(plan.picks) do
    if i > 20 then GameTooltip:AddLine(("... and %d more"):format(#plan.picks - 20), 0.55, 0.58, 0.64); break end
    GameTooltip:AddDoubleLine(("%d x %s  |cffffd100+%d|r"):format(p.n, W().title(p.res.w), p.rep), "~" .. ns.money(p.gold), 1, 1, 1, 1, 1, 1)
  end
  for _, x in ipairs(plan.crafts) do GameTooltip:AddLine(("Craft: %d x %s"):format(x[2], x[1].name), 0.4, 0.8, 0.53) end
  for _, x in ipairs(plan.vendor) do GameTooltip:AddLine(("Vendor: %d %s"):format(x[2], (ns.itemInfo(x[1]))), 0.7, 0.72, 0.78) end
  if plan.unconfirmed > 0 then
    GameTooltip:AddLine(("* %s of it is writ reputation no player has reported yet: it is what the quest data says."):format(
      commas(plan.unconfirmed)), 1, 0.6, 0.2, true)
  end
  if plan.skipped > 0 then
    GameTooltip:AddLine(("%d writ%s left out: nobody has found the customer yet."):format(plan.skipped, plan.skipped == 1 and "" or "s"), 0.55, 0.58, 0.64, true)
  end
  GameTooltip:AddLine("Each writ once per character. Each item at its lowest price; deeper auctions can cost more.", 0.55, 0.58, 0.64, true)
  GameTooltip:Show()
end

-- the notes line, and its tooltip lines
function WW.notes()
  local W_ = W()
  local short, long = {}, {}
  local sealed, any, quills = W_.sealed()
  if any then
    local parts = {}
    for t = 2, 4 do if sealed[t] then parts[#parts + 1] = ("%d %s"):format(sealed[t], W_.TIERS[t]) end end
    short[#short + 1] = GOLD .. "Open your sealed writs|r (" .. table.concat(parts, ", ") .. ")"
    long[#long + 1] = "You have Sealed Writs in your bags: open them (right-click) to see which Craftsman's Writ you get. Each opens into a random writ of its rank, which may be one you've done: each writ counts once per character. Buy opened writs, not sealed ones."
  end
  long[#long + 1] = "A Forger's Quill (Honored, 15 Merchant's Favor) swaps a writ for another of the same rank." ..
    (quills > 0 and (" You have " .. quills .. ".") or "")
  if quills > 0 then short[#short + 1] = quills .. " Forger's Quill" .. (quills == 1 and "" or "s") end
  local labelDone = W_.labelDone()
  if not labelDone then
    short[#short + 1] = "Shipping Label: +2,000 once"
    long[#long + 1] = "The Shipping Label (it appears the first time you seal a Waylaid Crate) gives +2,000 reputation once. The plan counts it with \"You're Hired!\"."
  end
  for _, x in ipairs(W_.steps()) do
    if not x.done then
      if x.key == "hired" then
        short[#short + 1] = "You're Hired!: +3,000 once"
        long[#long + 1] = "\"You're Hired!\" (from Dokimi or Marcy Baker, after the Shipping Label): stock 3 more Waylaid Crates for +3,000 reputation, 25 Merchant's Favor and a Sealed Journeyman's Writ. Once per character."
      elseif x.key == "special" then
        long[#long + 1] = "\"Special Deliveries\" (after \"You're Hired!\"): fulfil 3 Craftsman's Writs for +4,000 reputation, 30 Merchant's Favor and a Sealed Writ of your choice. Writs you hand in before you have the quest count too."
      end
    end
  end
  long[#long + 1] = "Each writ is a one-time quest: once per character. Expert writs need level 20, Artisan writs level 35."
  long[#long + 1] = "Sealed crates give Merchant's Favor, not reputation."
  if #short == 0 then short[1] = "Hover for notes" end
  return table.concat(short, DOT), long
end

function WW.notesTooltip(owner)
  local _, long = WW.notes()
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
  GameTooltip:AddLine("Craftsman's Writs", 1, 1, 1)
  for _, l in ipairs(long) do GameTooltip:AddLine(l, 0.8, 0.8, 0.8, true) end
  GameTooltip:Show()
end

function WW.emptyText()
  local m = S().writMode
  if m == "today" then return "No writs to hand in: none in your bags you haven't done, and the plan buys none. See Plan or All writs." end
  if m == "plan" then return "No plan: scan the auction house in EverlookDB Auctions for writ prices, or pick a goal." end
  return "No writ matches the filters."
end

function WW.sendPlan()
  local plan = WW.plan or W().currentPlan()
  local ok, msg = W().sendPlan(plan)
  if ok == nil then ns.print("loading item names, one moment...")
  else ns.print(ok and msg or ("couldn't send the plan: " .. tostring(msg))) end
  if ok and #plan.crafts > 0 then
    local t = {}
    for _, x in ipairs(plan.crafts) do t[#t + 1] = x[2] .. " x " .. x[1].name end
    ns.print("Craft for the plan: " .. table.concat(t, ", ") .. ".")
  end
end

-- the list for the current mode
function WW.items(rows, plan)
  local m = S().writMode
  if m == "plan" then return plan and plan.picks or {} end
  if m == "all" then return rows end
  return W().today(rows, plan)
end

function WW.render()
  if not (f and f:IsShown()) then return end
  local s = S()
  local v = f.view
  local st = W().status()
  local rows = W().current()
  local plan = W().currentPlan(rows, st)
  WW.rows, WW.plan, WW.st = rows, plan, st
  f.sub:SetText(WW.standingLine(st))
  local gain = tonumber(s.writGain) or 0
  for t, b in pairs(v.targets) do b:SetActive(gain <= 0 and (tonumber(s.writTarget) or 8) == t) end
  if not v.gain:HasFocus() then v.gain:SetText(gain > 0 and tostring(gain) or "") end
  local side = W().side()
  v.alliance:SetActive(side == "a")
  v.horde:SetActive(side == "h")
  for m, b in pairs(v.modes) do b:SetActive((s.writMode or "today") == m) end
  for t, b in pairs(v.tiers) do b:SetActive((s.writTier or 0) == t) end
  v.planText.text:SetText(WW.planLine(plan, st))
  v.notes.text:SetText((WW.notes()))
  local src = ns.prices.auctionsLoaded() and "EverlookDB Auctions" or ns.prices.auctionatorLoaded() and "Auctionator" or nil
  f.hint:SetText(src and ("Prices: %s. Each writ once per character; you don't need the profession."):format(src)
    or "|cffffd100No auction prices: install EverlookDB Auctions (or Auctionator) and scan the auction house.|r")
  v.primary:SetUsable(ns.favor.auctionsCanShop() and plan ~= nil and #plan.buy > 0)
  v.list:SetItems(WW.items(rows, plan), true)
  ns.tradeFocus.paint(f)
end

function WW.open()
  make():Show()
  WW.render()
end

function WW.toggle()
  if f and f:IsShown() then f:Hide() else WW.open() end
end

function WW.applyScale() if f then f:SetScale(ns.settings().windowScale or 1) end end

ns.writs.onChange = function() WW.render() end
local prevStock = ns.onStock
ns.onStock = function() if prevStock then prevStock() end WW.render() end
local prevScanned = ns.onScanned
ns.onScanned = function(skill) if prevScanned then prevScanned(skill) end WW.render() end
