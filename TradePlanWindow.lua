-- The trade faction plan window (/ecraft trade): what this character has done with its side's trade-logistics faction
-- and what to do next, in short lines under three headings:
--   Done: the one-time quests, the standing and the reputation to the next one, Merchant's Favor on hand, the writs done
--     by rank (a rank above your level shows locked), the Favor recipes you know.
--   You have: your professions and skill, and per profession how many of the recipes worth buying you know.
--   To do: the next one-time quest step, the recipes worth buying that you don't know (price, standing, whether you can
--     buy it now) and the Favor still needed (about how many Artisan crafted crates), then Revered and Exalted as
--     reputation and about how many writs.
-- Click a recipe to see it in Recipes; click a goal for the writs plan. One filled button: the link to the same plan on
-- everlookdb.com (copy it: the game can't open a browser). Worked out when the window opens and when a quest, your
-- reputation or a profession window changes it while open, never in combat.
local _, ns = ...

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba

local PW = {}
ns.tradePlanWindow = PW

local ROW_H = 24
local DOT = "  \194\183  "
local MUTE, ON, GOLD, GREEN, WARN = "|cff8d94a3", "|cffffffff", "|cffffd100", "|cff62cf88", "|cffff9933"
local GREEN_C, MUTE_C = { 0.38, 0.81, 0.53, 1 }, { 0.55, 0.58, 0.64, 1 }

local f, T, link

local function P() return ns.tradePlan end
local function W() return ns.writs end
local commas = function(n) return ns.writsWindow.commas(n) end

---------------------------------------------------------------------------------------------------------------------
-- The lines (no frames: the tests read them). Each { kind = "head" | "done" | "todo" | "lock" | "note" | "recipe",
-- text, right, tip = { lines }, t (a recipe), click = "writs" | "favor" }

local function standingText(plan, s)
  local name = W().STANDINGS[plan.standing]
  if plan.next then
    local lo, hi = W().STARTS[plan.standing], W().STARTS[plan.next]
    return ("%s%s|r %s / %s%s%s to %s"):format(GOLD, name, commas(s.value - lo), commas(hi - lo), DOT,
      commas(plan.toNext), W().STANDINGS[plan.next])
  end
  return GOLD .. name .. "|r"
end

-- what the next one-time quest step says
function PW.stepText(c, s, plan)
  local npc = ns.DATA and ns.DATA.trade and ns.DATA.trade.npc[s.side]
  local who = npc and ns.sources.npcAt(npc) or npc and ns.DATA.npcs[npc] and ns.DATA.npcs[npc][1]
    or (s.side == "h" and "Dokimi" or "Marcy Baker")
  local gives = ("+%s rep, %d Favor, once per character"):format(commas(c.rep), c.favor)
  if c.key == "label" then
    return ("Fill a Waylaid Crate and hand it in to %s: the Shipping Label, %s."):format(who, gives)
  elseif c.key == "hired" then
    if c.need then
      local left = math.max(0, c.need - c.have)
      return ("Hand in %d more crate%s for You're Hired! (%s)."):format(left, left == 1 and "" or "s", gives)
    end
    return ("Take You're Hired! from %s and hand in %d more crates: %s."):format(who, c.crates or 3, gives)
  elseif c.key == "special" then
    if c.need then
      local left = math.max(0, c.need - c.have)
      return ("Fulfil %d more writ%s for Special Deliveries (%s)."):format(left, left == 1 and "" or "s", gives)
    end
    local done = 0
    for _, r in pairs(plan.ranks) do done = done + r.done end
    if done >= (c.writs or 3) then
      return ("Take Special Deliveries from %s: the writs you've done count (%s)."):format(who, gives)
    end
    return ("Take Special Deliveries from %s and fulfil %d writs: %s."):format(who, c.writs or 3, gives)
  end
  return c.name
end

function PW.lines(s, plan)
  local out = {}
  local function add(kind, text, o)
    o = o or {}
    o.kind, o.text = kind, text
    out[#out + 1] = o
  end
  -- Done
  add("head", "Done")
  for _, c in ipairs(plan.chain) do
    if c.done then add("done", ("%s (+%s rep, %d Favor)"):format(c.name, commas(c.rep), c.favor)) end
  end
  add(s.repKnown and "done" or "note", W().factionName(s.side) .. ": " .. standingText(plan, s)
    .. (s.repKnown and "" or (DOT .. MUTE .. "not met yet|r")))
  add(s.favor and "done" or "note", s.favor and ("Merchant's Favor: %s%s|r"):format(ON, commas(s.favor))
    or "Merchant's Favor: open the Currency tab once so the game says it")
  for tier = 2, 4 do
    local r = plan.ranks[tier]
    if r then
      local text = ("%s writs: %d / %d"):format(W().TIERS[tier], r.done, r.total)
      if r.locked then add("lock", text .. DOT .. MUTE .. "from level " .. r.level .. "|r")
      else add(r.done >= r.total and "done" or "note", text) end
    end
  end
  if #plan.knownList > 0 then
    local tip = {}
    for i, t in ipairs(plan.knownList) do
      if i > 25 then tip[#tip + 1] = ("... and %d more"):format(#plan.knownList - 25) break end
      tip[#tip + 1] = P().name(t)
    end
    add("done", ("Favor recipes you know: %d"):format(#plan.knownList), { tip = tip })
  end
  -- You have
  add("head", "You have")
  if #plan.profs == 0 then
    add("note", "No profession with Favor recipes. Open your profession window once so the addon can read it.")
  end
  for _, p in ipairs(plan.profs) do
    local text = ("%s %d%s%d of %d recipes worth buying"):format(p.name, p.rank, DOT, p.worthKnown, p.worth)
    if not p.read then text = text .. DOT .. WARN .. "open its window once to read your recipes|r" end
    add(p.read and (p.worthKnown == p.worth and "done" or "note") or "note", text,
      { tip = { ("%d of its %d Merchant's Favor recipes are worth buying at level 60; you know %d of all %d."):format(
        p.worth, p.favor, p.favorKnown, p.favor) } })
  end
  if #plan.otherProfs > 0 then
    local t = {}
    for _, p in ipairs(plan.otherProfs) do t[#t + 1] = ("%s %d"):format(p.name, p.rank) end
    add("note", "Also: " .. table.concat(t, ", ") .. DOT .. MUTE .. "no Favor recipes|r")
  end
  -- To do
  add("head", "To do")
  if plan.nextStep then add("todo", PW.stepText(plan.nextStep, s, plan)) end
  for _, b in ipairs(plan.buy) do
    local t = b.t
    local right = ("%s%d Favor|r%s%s"):format(ON, t.favor, DOT, P().STANDINGS[t.standing] .. (t.standingKnown and "" or "~"))
    right = right .. DOT .. (b.now and (GREEN .. "buy now|r") or (MUTE .. b.why .. "|r"))
    add("recipe", P().name(t), { t = t, right = right, tip = {
      ("%s, %d Merchant's Favor at the %s recipe vendor."):format(ns.profName(t.skill), t.favor, W().factionName(s.side)),
      "Needs " .. P().STANDINGS[t.standing] .. (t.standingKnown and "." or " (not confirmed: the data has no standing for it)."),
      b.now and "You can buy it now." or ("Not yet: " .. b.why .. "."), "Click: see it in Recipes." } })
  end
  if #plan.buy > 0 then
    local text = ("Favor for these: %s%s|r"):format(ON, commas(plan.favorNeed))
    if plan.favorShort > 0 then
      text = text .. ("%s%s more than you have, about %d Artisan crates of crafted materials"):format(DOT,
        commas(plan.favorShort), plan.crates)
    else
      text = text .. DOT .. GREEN .. "you have enough|r"
    end
    add("todo", text, { click = "favor", tip = { ("An Artisan crate of crafted materials (Fabrics, Ingots or Parts) gives %d Favor."):format(P().CRATE_FAVOR),
      "Click: Waylaid Crates by gold per Favor." } })
  elseif #plan.profs > 0 then
    add("done", "You know every Favor recipe worth buying for your professions.")
  end
  for _, e in ipairs(plan.goals) do
    local g = e.goal
    local name = ("%s (%s, %s Favor)"):format(g.name, P().STANDINGS[g.standing], commas(g.favor))
    if e.owned then add("done", name .. ": you have it")
    elseif e.repLeft <= 0 then add("todo", name .. ": buy it now" .. (s.favor and s.favor < g.favor and (DOT .. MUTE .. "needs more Favor|r") or ""))
    else
      local text = ("%s: %s rep to go"):format(name, commas(e.repLeft))
      if plan.chainLeft > 0 then text = text .. ", the quests above first" end
      if e.writs > 0 then text = text .. (", then about %d writs"):format(e.writs) end
      if e.short then text = text .. DOT .. WARN .. commas(e.short) .. " more than your writs give|r" end
      local tip = { "Writs you can still do at your level: " ..
        ("%d Artisan, %d Expert, %d Journeyman."):format(plan.ranks[4] and plan.ranks[4].left or 0,
          plan.ranks[3] and plan.ranks[3].left or 0, plan.ranks[2] and plan.ranks[2].left or 0),
        "Counted with the most reputation first; the writs plan picks the cheapest ones." }
      if e.short then
        local v = ns.writs.RECEIPT.vendor[s.side] or ns.writs.RECEIPT.vendor.a
        tip[#tip + 1] = ("Crate Return: a Forged Delivery Receipt (15 Favor, %s, %s %.1f %.1f) on an empty Waylaid Crate gives +50 rep, any number of times."):format(
          v.name, ns.map.zoneName(v.map) or "zone unknown", v.x, v.y)
      end
      tip[#tip + 1] = "Click: the writs plan for " .. P().STANDINGS[g.standing] .. "."
      add(e.short and "lock" or "todo", text, { click = "writs", standing = g.standing, tip = tip })
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The window

local function rowTooltip(owner, e)
  if not e.tip then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine(e.t and P().name(e.t) or (e.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), 1, 1, 1, true)
  for _, l in ipairs(e.tip) do GameTooltip:AddLine(l, 0.8, 0.8, 0.8, true) end
  GameTooltip:Show()
end

local function buildRow(list)
  local r = ns.widgets.RowCard(list, T)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 16)
  r.icon:SetPoint("LEFT", 10, 0)
  r.text = UI.Text(r, T.fontSmall + 1, T.text)
  r.text:SetPoint("LEFT", 34, 0)
  r.text:SetWordWrap(false)
  r.right = UI.Text(r, T.fontSmall + 1, T.muted)
  r.right:SetPoint("RIGHT", -10, 0)
  r.right:SetJustifyH("RIGHT")
  r.text:SetPoint("RIGHT", r.right, "LEFT", -10, 0)
  r:SetScript("OnClick", function(self) PW.click(self.item) end)
  r:HookScript("OnEnter", function(self) if self.item then rowTooltip(self, self.item) end end)
  r:HookScript("OnLeave", function() GameTooltip:Hide() end)
  return r
end

local ICONS = { done = { "check", GREEN_C }, todo = { "target", nil }, lock = { "lock", MUTE_C }, note = { "dot", MUTE_C } }

local function paintRow(r, e)
  r.item = e
  r.right:SetText(e.right or "")
  if e.kind == "head" then
    r.icon:Hide()
    r.text:SetPoint("LEFT", 6, 0)
    r.text:SetText(GOLD .. e.text .. "|r")
    r:SetBase({ 0, 0, 0, 0 })
    r:EnableMouse(false)
    return
  end
  r:EnableMouse(true)
  r.text:SetPoint("LEFT", 34, 0)
  r.text:SetText(e.text)
  r:SetBase(T.surface)
  r:SetSelected(false)
  if e.kind == "recipe" then
    local _, icon = ns.itemInfo(e.t.item)
    ns.widgets.SetAnyIcon(r.icon, icon, T)
  else
    local ic = ICONS[e.kind] or ICONS.note
    UI.SetIcon(r.icon, ic[1])
    r.icon:SetVertexColor(rgba(ic[2] or T.accent))
  end
end

function PW.click(e)
  if not e then return end
  if e.t then ns.browserWindow.show(e.t.spell)
  elseif e.click == "favor" then ns.favorWindow.open()
  elseif e.click == "writs" then
    local s = ns.settings()
    s.writTarget, s.writGain, s.writMode = e.standing or 8, 0, "plan"
    ns.writsWindow.open()
  end
end

local function make()
  if f then return f end
  f = ns.widgets.Window({ name = "EverlookCraftTradePlan", posKey = "tradeplan", title = "Trade faction plan", icon = "flag",
    width = 760, height = 620, minWidth = 640, minHeight = 360, point = "CENTER", x = 200, y = 10,
    top = ns.widgets.HEAD + 34, hint = "This character only. Click a line for more." })
  T = f.T
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", 16, -ns.widgets.HEAD)
  bar:SetPoint("RIGHT", f, "RIGHT", -16, 0)
  bar:SetHeight(24)
  local prev
  for _, b in ipairs({ { "Craftsman's Writs", function() ns.writsWindow.open() end, 128 },
                       { "Merchant's Favor", function() ns.favorWindow.open() end, 124 },
                       { "Recipes", function() ns.browserWindow.open() end, 80 } }) do
    local btn = ns.widgets.SmallButton(bar, b[1], b[2], b[3])
    if prev then btn:SetPoint("LEFT", prev, "RIGHT", 6, 0) else btn:SetPoint("LEFT", 0, 0) end
    prev = btn
  end
  f.list = ns.widgets.VList(f.body, T, ROW_H, buildRow, paintRow, 2, "Nothing yet.")
  f.list:SetAllPoints(f.body)
  local primary = f:SetPrimary("Show on everlookdb.com", function() PW.showLink() end, 190)
  primary:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Show on everlookdb.com", 1, 1, 1)
    GameTooltip:AddLine("A link to the trade faction guide with this plan filled in. Copy it with Ctrl+C and paste it in your browser. It holds numbers only: no names.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  primary:HookScript("OnLeave", function() GameTooltip:Hide() end)
  -- the main area: the Merchant's Favor plan (TradeFocus.lua); these lines are its details
  ns.tradeFocus.attach(f, { hide = { bar, f.list }, details = function() end,
    note = "what you have done, your professions, every recipe" })
  f:HookScript("OnShow", function() PW.render() end)
  return f
end

function PW.showLink()
  local url = P().url(PW.state or P().read())
  link = link or UI.LinkWindow("EverlookCraftTradeLink", T, "Ctrl+C copies the link. Paste it in your browser: the guide opens on your plan.", url)
  link:SetLink(nil, url)
  link:Show()
  if link:IsShown() and link.box then link.box:SetText(url); link.box:HighlightText() end
end

local dirty
function PW.render()
  if not (f and f:IsShown()) then return end
  if ns.try(rawget(_G, "InCombatLockdown")) then dirty = true return end
  dirty = false
  local s = P().read()
  local plan = P().compute(s)
  PW.state, PW.plan = s, plan
  f.sub:SetText(W().factionName(s.side) .. ": " .. standingText(plan, s) ..
    (s.favor and (DOT .. commas(s.favor) .. " Favor") or ""))
  PW.items = PW.lines(s, plan)
  f.list:SetItems(PW.items, true)
  ns.tradeFocus.paint(f)
end

function PW.open() make():Show(); PW.render() end
function PW.toggle() if f and f:IsShown() then f:Hide() else PW.open() end end
function PW.applyScale() if f then f:SetScale(ns.settings().windowScale or 1) end end

-- repaint while open: a quest turned in, your reputation, a profession window read, Favor changed; after combat
local prevChange = ns.writs.onChange
ns.writs.onChange = function() if prevChange then prevChange() end PW.render() end
local prevScanned = ns.onScanned
ns.onScanned = function(skill) if prevScanned then prevScanned(skill) end PW.render() end
ns.on("CURRENCY_DISPLAY_UPDATE", function() PW.render() end)
-- what you buy or take from the mail ticks the plan's steps: once per burst of bag changes
local stockSoon
local prevStock = ns.onStock
ns.onStock = function()
  if prevStock then prevStock() end
  if not (f and f:IsShown()) or stockSoon then return end
  stockSoon = true
  C_Timer.After(0.3, function() stockSoon = false; PW.render() end)
end
ns.on("PLAYER_REGEN_ENABLED", function() if dirty then PW.render() end end)
