-- The crafting queue window (once the Crafting list): a tab per plan (+ New plan; the open tab's menu renames, clears
-- or deletes it), a search box (recipes, materials, professions, characters; matches in other plans one click away),
-- then the open plan: the recipes you plan to craft (with - and + for the count, a
-- Keep box for how many to keep in stock, and each one's status and profit), their material tree with what
-- you have on every character, a craft-or-buy switch on each material one of your characters can make, a Map button to
-- the nearest vendor for vendor goods, and "To buy" at the end. One filled button: send what is missing to EverlookDB
-- Auctions' shopping list (vendor goods stay off it). One of our windows at a time: it opens in the place of the one on
-- screen, with Back (and Esc) to return.
local _, ns = ...

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba

local LW = {}
ns.listWindow = LW

local ROW_H = 38
local INDENT = 18

---------------------------------------------------------------------------------------------------------------------
-- What the rows show

local function low(s) return tostring(s or ""):lower() end
local function has(text, q) return text ~= nil and text ~= "" and low(text):find(q, 1, true) ~= nil end
local function itemName(id) return (ns.itemInfo(id)) end

-- does a queued recipe match a search: its name, what it makes, its profession, who it's for or who knows it
function LW.matchRecipe(r, q, plan)
  if not r then return false end
  if has(r.name, q) or has(ns.profName(r.skill), q) then return true end
  if r.creates and r.creates ~= 0 and has(itemName(r.creates), q) then return true end
  if plan and has(plan.char, q) then return true end
  for _, who in ipairs(ns.scan.knownBy(r.spell)) do if has(who, q) then return true end end
  return false
end

-- how many recipes of a plan match a search (the recipe, or one of its materials by name)
function LW.planMatches(plan, q)
  local n = 0
  for _, e in ipairs(plan.list) do
    local r = ns.recipeBySpell(e.spell)
    local hit = LW.matchRecipe(r, q, plan)
    if not hit and r then
      for _, m in ipairs((ns.matsOf(r))) do if has(itemName(m[1]), q) then hit = true break end end
    end
    if hit then n = n + 1 end
  end
  return n
end

-- the search, trimmed and lower case ("" for none)
local function cleanQuery(query) return (low(query):gsub("^%s+", ""):gsub("%s+$", "")) end

-- the flat rows: a recipe, its materials (depth first), then "To buy". With a search: the recipes that match (all
-- their materials), the materials that match (under their recipe), what to buy that matches, and the other plans
-- that have a match (a click opens them).
function LW.rows(tree, query)
  tree = tree or ns.craftList.tree()
  local q = cleanQuery(query)
  local rows = {}
  local function walk(n)
    rows[#rows + 1] = n
    for _, k in ipairs(n.kids or {}) do walk(k) end
  end
  if q ~= "" then
    local L = ns.craftList
    local plan = L.active()
    -- a material is kept when its name or one under it matches, with the path down to it
    local function collect(n)
      local sub = {}
      for _, k in ipairs(n.kids or {}) do for _, x in ipairs(collect(k)) do sub[#sub + 1] = x end end
      if #sub > 0 or has(itemName(n.id), q) then table.insert(sub, 1, n) end
      return sub
    end
    for _, root in ipairs(tree.roots) do
      if LW.matchRecipe(root.r, q, plan) then
        walk(root)
      else
        local sub = {}
        for _, k in ipairs(root.kids or {}) do for _, x in ipairs(collect(k)) do sub[#sub + 1] = x end end
        if #sub > 0 then
          rows[#rows + 1] = root
          for _, x in ipairs(sub) do rows[#rows + 1] = x end
        end
      end
    end
    local buy = {}
    for _, m in ipairs(tree.missing) do
      if has(itemName(m.id), q) then buy[#buy + 1] = { buy = true, id = m.id, n = m.n, vendor = m.vendor } end
    end
    if #buy > 0 then
      rows[#rows + 1] = { head = true, text = "To buy" }
      for _, b in ipairs(buy) do rows[#rows + 1] = b end
    end
    if #rows == 0 then rows[#rows + 1] = { note = true, text = "Nothing in this plan matches." } end
    for _, p in ipairs(L.plans()) do
      if p ~= plan then
        local n = LW.planMatches(p, q)
        if n > 0 then rows[#rows + 1] = { also = p.id, name = p.name, n = n } end
      end
    end
    return rows
  end
  for _, root in ipairs(tree.roots) do walk(root) end
  if #tree.missing > 0 then
    rows[#rows + 1] = { head = true, text = "To buy" }
    for _, m in ipairs(tree.missing) do rows[#rows + 1] = { buy = true, id = m.id, n = m.n, vendor = m.vendor } end
  elseif #tree.roots > 0 then
    rows[#rows + 1] = { head = true, text = "To buy", done = true }
    rows[#rows + 1] = { note = true, text = "Nothing: you have every material on your characters." }
  end
  return rows
end

local STATUS_COLOR = { ready = "62cf88", stocked = "62cf88", materials = "ef5d5d", skill = "8d94a3", cooldown = "e0b453" }
LW.STATUS_COLOR = STATUS_COLOR

-- the second line of a recipe: profession, what it makes, its status (coloured), its profit each and the stock kept
function LW.rootDetail(n)
  local L = ns.craftList
  local e = L.find(n.spell) or { spell = n.spell, n = n.n }
  local st = L.status(e, n.r)
  -- "makes N" only when a craft makes more than one (else it is the count beside it; the tooltip says it too)
  local parts = { ns.profName(n.r.skill) }
  if n.makes ~= n.n then parts[#parts + 1] = ("makes %d"):format(n.makes) end
  parts[#parts + 1] = ("|cff%s%s|r"):format(STATUS_COLOR[st.key] or "8d94a3", st.text)
  local p = L.profitEach(n.r)
  if p then parts[#parts + 1] = (p >= 0 and "profit " or "loss ") .. ns.money(math.abs(p)) .. " each" end
  if e.keep and st.key ~= "stocked" then parts[#parts + 1] = ("%d of %d in stock"):format(L.stockOf(n.r.creates), e.keep) end
  return table.concat(parts, "  \194\183  ")
end

-- the muted second line of a material
function LW.detail(n)
  local parts = {}
  local where = ns.craftList.whereText(n.id)
  if n.have >= n.need then
    parts[#parts + 1] = ("need %d, you have it"):format(n.need)
  else
    parts[#parts + 1] = ("need %d, have %d"):format(n.need, n.have)
  end
  if where ~= "" then parts[#parts + 1] = where end
  if n.mode == "craft" and n.crafts then
    parts[#parts + 1] = ("craft %d x %s"):format(n.crafts, n.via.name)
  elseif n.cut then
    parts[#parts + 1] = "a loop: bought here"
  elseif n.vendor then
    parts[#parts + 1] = "vendor"
  end
  return table.concat(parts, "  \194\183  ")
end

---------------------------------------------------------------------------------------------------------------------
-- The window

local f, T

local function buildRow(list, i)
  local r = ns.widgets.RowCard(list, T)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(20, 20)
  r.name = UI.Text(r, T.font, T.text)
  r.name:SetWordWrap(false)
  r.detail = UI.Text(r, T.fontSmall + 1, T.muted)
  r.detail:SetWordWrap(false)
  r.right = UI.Text(r, T.font, T.text)
  r.right:SetJustifyH("RIGHT")
  r.right:SetWordWrap(false)
  r.check = ns.widgets.LineIcon(r, "check", 12, T.ok)
  -- keep N in stock: the count then refills itself from what you have
  r.keep = UI.EditBox(r, 38, 20)
  r.keep:SetNumeric(true)
  r.keep:SetMaxLetters(4)
  r.keep:SetJustifyH("RIGHT")
  r.keep:SetTextInsets(4, 6, 0, 0)
  local function saveKeep(self)
    local n = r.item and r.item.root and r.item
    if not n then return end
    local v = tonumber(self:GetText()) or 0
    local e = ns.craftList.find(n.spell)
    if (e and e.keep or 0) ~= v then ns.craftList.setKeep(n.spell, v) end
  end
  r.keep:SetScript("OnEnterPressed", function(self) saveKeep(self); self:ClearFocus() end)
  -- Escape: the number that was there comes back (leaving the box any other way keeps what you typed)
  r.keep:SetScript("OnEscapePressed", function(self)
    local n = r.item and r.item.root and r.item
    local e = n and ns.craftList.find(n.spell)
    self:SetText(e and e.keep and tostring(e.keep) or "")
    self:ClearFocus()
  end)
  r.keep:HookScript("OnEditFocusLost", saveKeep)
  r.keep:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Keep in stock", 1, 1, 1)
    GameTooltip:AddLine("How many of the item to keep. The queue then crafts what is missing by itself: it counts your bags, bank, mail, alts and auctions. Empty or 0: off.", nil, nil, nil, true)
    GameTooltip:Show()
  end)
  r.keep:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r.keepLabel = UI.Text(r, T.fontSmall + 1, T.muted)
  r.keepLabel:SetText("keep")
  -- buttons, right to left: remove, show, +, count, -  (recipes) or craft/buy, map (materials)
  r.remove = CreateFrame("Button", nil, r)
  r.remove:SetSize(20, 20)
  r.remove.icon = ns.widgets.LineIcon(r.remove, "close", 9, T.muted)
  r.remove.icon:SetPoint("CENTER")
  r.remove:SetScript("OnClick", function() if r.item and r.item.root then ns.craftList.remove(r.item.spell) end end)
  r.remove:SetScript("OnEnter", function(self) self.icon:SetVertexColor(rgba(T.danger)) end)
  r.remove:SetScript("OnLeave", function(self) self.icon:SetVertexColor(rgba(T.muted)) end)
  r.show = ns.widgets.SmallButton(r, "Show", function() if r.item and r.item.r then ns.browser.showRecipe(r.item.r) end end, 52)
  r.plus = ns.widgets.SmallButton(r, "+", function() if r.item then ns.craftList.set(r.item.spell, r.item.n + (IsShiftKeyDown() and 5 or 1)) end end, 22)
  r.count = UI.Text(r, T.font, T.text)
  r.count:SetJustifyH("CENTER")
  r.count:SetWidth(30)
  r.minus = ns.widgets.SmallButton(r, "-", function() if r.item then ns.craftList.set(r.item.spell, r.item.n - (IsShiftKeyDown() and 5 or 1)) end end, 22)
  r.mode = ns.widgets.SmallButton(r, "Craft", function()
    local n = r.item
    if n and n.via and not n.cut then ns.craftList.setMode(n.id, n.mode == "craft" and "buy" or "craft") end
  end, 56)
  r.map = ns.widgets.SmallButton(r, "Map", function()
    local it = r.item and ns.DATA.items[r.item.id]
    ns.widgets.MapTo(it and it[7])
  end, 46)
  r:SetScript("OnClick", function(self, button)
    local n = self.item
    if not n then return end
    if n.also then ns.craftList.setActive(n.also) return end
    if n.root and ns.browser.modifiedClick(n.r) then return end
    if button == "RightButton" and n.via and not n.cut then ns.craftList.setMode(n.id, n.mode == "craft" and "buy" or "craft") end
  end)
  r:HookScript("OnEnter", function(self)
    local n = self.item
    if not n or n.head or n.note then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if n.also then
      GameTooltip:AddLine(n.name, 1, 1, 1)
      GameTooltip:AddLine("Click: open this plan (the search stays).", nil, nil, nil, true)
    elseif n.root then
      GameTooltip:AddLine(n.r.name, 1, 1, 1)
      GameTooltip:AddLine(("%s, %d crafts, makes %d."):format(ns.profName(n.r.skill), n.n, n.makes), nil, nil, nil, true)
      local st = ns.craftList.status(ns.craftList.find(n.spell) or { spell = n.spell, n = n.n }, n.r)
      GameTooltip:AddLine("Status: " .. st.text, 1, 0.82, 0, true)
      if st.by and #st.by > 0 then GameTooltip:AddLine("Known by " .. table.concat(st.by, ", ") .. ".", 0.8, 0.8, 0.8, true) end
      GameTooltip:AddLine("- and + change the count (Shift: by 5). Each craft takes one off. Keep: how many to keep in stock (the count then refills itself). Shift-click: link it.", 0.55, 0.58, 0.64, true)
    else
      pcall(GameTooltip.SetItemByID, GameTooltip, n.id)
      local h = ns.stock.have(n.id)
      GameTooltip:AddLine(("%d in bags, %d in bank%s, %d on other characters"):format(h.bags, h.bank,
        (h.mail or 0) > 0 and (", " .. h.mail .. " in the mail") or "", h.alts), 1, 0.82, 0)
      local p, how, src = ns.prices.unit(n.id)
      GameTooltip:AddLine(p and ("%s each (%s)"):format(ns.money(p), how == "vendor" and "vendor" or src) or "No price yet", 0.8, 0.8, 0.8)
      if n.via and not n.cut then
        GameTooltip:AddLine(("Right-click: %s instead."):format(n.mode == "craft" and "buy it" or ("craft it (" .. n.via.name .. ")")), 0.55, 0.58, 0.64, true)
      end
    end
    GameTooltip:Show()
  end)
  r:HookScript("OnLeave", function() GameTooltip:Hide() end)
  return r
end

local function hideAll(r)
  for _, k in ipairs({ "remove", "show", "plus", "count", "minus", "mode", "map", "check", "keep", "keepLabel" }) do r[k]:Hide() end
end

local function paintRow(r, n)
  hideAll(r)
  r:SetSelected(false)
  r.bg:SetShown(not (n.head or n.note))
  r:EnableMouse(not (n.head or n.note))
  r.icon:ClearAllPoints()
  r.name:ClearAllPoints()
  r.detail:ClearAllPoints()
  r.right:ClearAllPoints()
  r.detail:SetText("")
  r.right:SetText("")
  U.SetFont(r.name, T.font)
  r.name:SetTextColor(rgba(T.text))
  if n.head or n.note then
    r.icon:Hide()
    r.name:SetPoint("BOTTOMLEFT", 4, 8)
    r.name:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    if n.head then
      U.SetFont(r.name, T.fontSmall + 1)
      r.name:SetText(n.text:upper())
      r.name:SetTextColor(rgba(n.done and T.ok or T.gold))
    else
      r.name:SetPoint("BOTTOMLEFT", 4, 14)
      r.name:SetText(n.text)
      r.name:SetTextColor(rgba(T.muted))
    end
    return
  end
  r:SetBase(n.root and T.surface or ns.widgets.mix(T.card, T.surface, 0.3))
  local x = 10 + (n.depth or 0) * INDENT
  r.icon:SetPoint("LEFT", x, 0)
  r.icon:Show()
  r.name:SetPoint("TOPLEFT", x + 28, -6)
  r.detail:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
  local rightEdge
  if n.also then
    -- a match in another plan: one click opens it
    ns.widgets.SetAnyIcon(r.icon, "list", T)
    r.name:SetText(("Also in \"%s\""):format(n.name))
    r.name:SetTextColor(rgba(T.accent))
    r.detail:SetText(("%d %s match%s. Click to open that plan."):format(n.n, n.n == 1 and "recipe" or "recipes", n.n == 1 and "es" or ""))
    r.name:SetPoint("RIGHT", r, "RIGHT", -10, 0)
    r.detail:SetPoint("RIGHT", r, "RIGHT", -10, 0)
    return
  end
  if n.root then
    ns.widgets.SetAnyIcon(r.icon, ns.recipeIcon(n.r), T)
    local _, _, q = ns.itemInfo(n.r.creates or 0)
    r.name:SetText(("|cff%s%s|r"):format(ns.qualityColor(n.r.creates and n.r.creates ~= 0 and q or 1), n.r.name))
    r.detail:SetText(LW.rootDetail(n))
    r.remove:SetPoint("RIGHT", -6, 0); r.remove:Show()
    r.show:SetPoint("RIGHT", r.remove, "LEFT", -6, 0); r.show:Show()
    r.plus:SetPoint("RIGHT", r.show, "LEFT", -10, 0); r.plus:Show()
    r.count:SetPoint("RIGHT", r.plus, "LEFT", -2, 0); r.count:SetText(n.n); r.count:Show()
    r.minus:SetPoint("RIGHT", r.count, "LEFT", -2, 0); r.minus:Show()
    local e = ns.craftList.find(n.spell)
    if n.r.creates and n.r.creates ~= 0 then
      r.keep:ClearAllPoints()
      r.keep:SetPoint("RIGHT", r.minus, "LEFT", -10, 0)
      if not (r.keep.HasFocus and r.keep:HasFocus()) then r.keep:SetText(e and e.keep and tostring(e.keep) or "") end
      r.keep:Show()
      r.keepLabel:ClearAllPoints()
      r.keepLabel:SetPoint("RIGHT", r.keep, "LEFT", -4, 0)
      r.keepLabel:Show()
      rightEdge = r.keepLabel
    else
      rightEdge = r.minus
    end
  elseif n.buy then
    local name, icon, q = ns.itemInfo(n.id)
    ns.widgets.SetAnyIcon(r.icon, icon, T)
    r.name:SetText(("|cff%s%s|r"):format(ns.qualityColor(q), name))
    local p = ns.prices.unit(n.id)
    r.detail:SetText(n.vendor and "from a vendor (not on the shopping list)" or "at the auction house")
    r.right:SetText(("x%d  %s"):format(n.n, p and ns.money(p * n.n) or ns.money(nil)))
    if n.vendor then
      r.map:SetPoint("RIGHT", -8, 0); r.map:Show()
      r.right:SetPoint("RIGHT", r.map, "LEFT", -8, 0)
    else
      r.right:SetPoint("RIGHT", -10, 0)
    end
    rightEdge = r.right
  else
    local name, icon, q = ns.itemInfo(n.id)
    ns.widgets.SetAnyIcon(r.icon, icon, T)
    r.name:SetText(("|cff%s%s|r"):format(ns.qualityColor(q), name))
    r.detail:SetText(LW.detail(n))
    local anchor
    if n.via and not n.cut then
      r.mode:SetText(n.mode == "craft" and "Craft" or "Buy")
      r.mode:SetPoint("RIGHT", -8, 0); r.mode:Show()
      anchor = r.mode
    elseif n.vendor and n.short > 0 then
      r.map:SetPoint("RIGHT", -8, 0); r.map:Show()
      anchor = r.map
    end
    if n.short <= 0 then
      r.check:ClearAllPoints()
      if anchor then r.check:SetPoint("RIGHT", anchor, "LEFT", -10, 0) else r.check:SetPoint("RIGHT", -12, 0) end
      r.check:Show()
      rightEdge = r.check
    else
      r.right:SetText(("|cffef5d5d%d short|r"):format(n.short))
      if n.mode == "craft" then r.right:SetText(("%d to craft"):format(n.short)) end
      if anchor then r.right:SetPoint("RIGHT", anchor, "LEFT", -8, 0) else r.right:SetPoint("RIGHT", -10, 0) end
      rightEdge = r.right
    end
  end
  r.name:SetPoint("RIGHT", rightEdge, "LEFT", -8, 0)
  r.detail:SetPoint("RIGHT", rightEdge, "LEFT", -8, 0)
end

---------------------------------------------------------------------------------------------------------------------
-- The plan tabs: one per plan (its name and count), "More" when they don't fit, and "+ New plan". A click on the open
-- plan's tab, or a right-click on any, opens its menu: Rename, Clear, Delete plan.

local TAB_GAP = 2
local TAB_X = 14 -- the x on the open plan's tab

local function confirm(owner, text, yes, fn)
  UI.OpenPopup(owner, { { title = true, text = text }, { value = "yes", text = yes }, { value = "no", text = "Keep it" } },
    nil, function(v) if v == "yes" then fn() end end, { width = 280 })
end

-- the name box sits over that plan's own tab (it was over the first tab, whichever plan you named). cancelTo: a plan
-- just made with + New plan; Escape takes it away again and opens the plan you were on (cancelTo's id).
function LW.startRename(plan, cancelTo)
  if not f or not plan then return end
  if f:IsShown() then LW.renderTabs() end
  local box = f.rename
  box.planId = plan.id
  box.cancelTo = cancelTo
  local tab
  for _, b in ipairs(f.tabs) do if b.planId == plan.id and b:IsShown() then tab = b break end end
  box:ClearAllPoints()
  if tab then
    box:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 3)
    box:SetWidth(math.max(160, tab:GetWidth()))
  else
    box:SetPoint("BOTTOMLEFT", f.strip, "BOTTOMLEFT", 0, 3)
    box:SetWidth(200)
  end
  box:SetText(plan.name)
  box:Show()
  box:SetFocus()
  if box.HighlightText then box:HighlightText() end
end

function LW.planMenu(owner, plan)
  local L = ns.craftList
  if not plan then return end
  local n = #plan.list
  local items = { { title = true, text = plan.name }, { value = "rename", text = "Rename" } }
  if n > 0 then items[#items + 1] = { value = "clear", text = "Clear: take every recipe off" } end
  items[#items + 1] = { value = "delete", text = "Delete plan" }
  UI.OpenPopup(owner, items, nil, function(v)
    if v == "rename" then
      LW.startRename(plan)
    elseif v == "clear" then
      confirm(owner, ("Take all %d %s off \"%s\"?"):format(n, n == 1 and "recipe" or "recipes", plan.name), "Clear it", function()
        L.setActive(plan.id)
        L.clear()
      end)
    elseif v == "delete" then
      LW.deletePlan(owner, plan)
    end
  end, { width = 220 })
end

-- Delete a plan: an empty one goes at once (nothing is lost), one with recipes asks first
function LW.deletePlan(owner, plan)
  local L = ns.craftList
  if not plan then return end
  local n = #plan.list
  if n == 0 then L.deletePlan(plan.id) return end
  confirm(owner, ("Delete \"%s\" and its %d %s?"):format(plan.name, n, n == 1 and "recipe" or "recipes"), "Delete plan",
    function() L.deletePlan(plan.id) end)
end

local function tabDesc(p)
  local who = p.char and ("For %s. "):format(p.char) or ""
  return ("%s%d %s. The x deletes this plan. Click it again, or right-click: rename, clear or delete."):format(who, #p.list,
    #p.list == 1 and "recipe" or "recipes")
end

local function planTab(i)
  local b = f.tabs[i]
  if b then return b end
  b = UI.Tab(f.strip, T)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(self, button)
    GameTooltip:Hide()
    local L = ns.craftList
    local p = L.plan(self.planId)
    if not p then return end
    if button == "RightButton" or p == L.active() then LW.planMenu(self, p) else L.setActive(p.id) end
  end)
  -- the x on the open plan's tab: delete it (an empty plan at once, one with recipes asks first)
  b.x = CreateFrame("Button", nil, b)
  b.x:SetSize(TAB_X, TAB_X)
  b.x:SetPoint("RIGHT", b, "RIGHT", -4, 1)
  b.x.icon = ns.widgets.LineIcon(b.x, "close", 8, T.muted)
  b.x.icon:SetPoint("CENTER")
  b.x:SetScript("OnEnter", function(self)
    self.icon:SetVertexColor(rgba(T.danger))
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Delete plan", 1, 1, 1)
    local p = ns.craftList.plan(b.planId)
    if p then
      GameTooltip:AddLine(#p.list == 0 and "It is empty: it goes at once." or "Asks first: it has recipes.", nil, nil, nil, true)
    end
    GameTooltip:Show()
  end)
  b.x:SetScript("OnLeave", function(self) self.icon:SetVertexColor(rgba(T.muted)); GameTooltip:Hide() end)
  b.x:SetScript("OnClick", function()
    GameTooltip:Hide()
    LW.deletePlan(b, ns.craftList.plan(b.planId))
  end)
  b.x:Hide()
  f.tabs[i] = b
  return b
end

-- which plans get a tab in `width` px (the open one always does); the rest go under More
function LW.fitTabs(widths, activeIndex, width, extra, moreW)
  local total = extra
  for _, w in ipairs(widths) do total = total + w + TAB_GAP end
  local shown = {}
  if not width or width <= 0 or total <= width then
    for i = 1, #widths do shown[i] = true end
    return shown, false
  end
  local room = width - extra - moreW - TAB_GAP
  local used = activeIndex and (widths[activeIndex] + TAB_GAP) or 0
  if activeIndex then shown[activeIndex] = true end
  for i, w in ipairs(widths) do
    if i ~= activeIndex and used + w + TAB_GAP <= room then
      shown[i] = true
      used = used + w + TAB_GAP
    end
  end
  return shown, true
end

function LW.renderTabs()
  local L = ns.craftList
  local plans, act = L.plans(), L.active()
  local widths, activeIndex = {}, nil
  for i, p in ipairs(plans) do
    local b = planTab(i)
    b.planId = p.id
    b.label:SetText(p.name)
    b.value:SetText(#p.list > 0 and tostring(#p.list) or "")
    b.desc = tabDesc(p)
    b:SetActive(p == act)
    widths[i] = b:FitWidth()
    b.x:SetShown(p == act)
    if p == act then
      activeIndex = i
      widths[i] = widths[i] + TAB_X - 4
      b:SetWidth(widths[i])
    end
  end
  for i = #plans + 1, #f.tabs do f.tabs[i]:Hide() end
  local newW = f.newTab:FitWidth()
  local moreW = f.moreTab:FitWidth()
  local shown, more = LW.fitTabs(widths, activeIndex, f.strip:GetWidth(), newW + TAB_GAP, moreW)
  local x = 0
  f.hidden = {}
  for i, p in ipairs(plans) do
    local b = f.tabs[i]
    b:ClearAllPoints()
    if shown[i] then
      b:SetPoint("BOTTOMLEFT", f.strip, "BOTTOMLEFT", x, 0)
      b:Show()
      x = x + widths[i] + TAB_GAP
    else
      b:Hide()
      f.hidden[#f.hidden + 1] = p
    end
  end
  f.moreTab:ClearAllPoints()
  if more then
    f.moreTab.value:SetText(tostring(#f.hidden))
    f.moreTab:FitWidth()
    f.moreTab:SetPoint("BOTTOMLEFT", f.strip, "BOTTOMLEFT", x, 0)
    f.moreTab:Show()
    x = x + f.moreTab:GetWidth() + TAB_GAP
  else
    f.moreTab:Hide()
  end
  f.newTab:ClearAllPoints()
  f.newTab:SetPoint("BOTTOMLEFT", f.strip, "BOTTOMLEFT", x, 0)
  f.newTab:Show()
end

local function make()
  if f then return f end
  f = ns.widgets.Window({ name = "EverlookCraftList", posKey = "list", title = "Crafting queue", icon = "list",
    width = 700, height = 560, minWidth = 520, minHeight = 360, point = "CENTER", x = -220, y = 20,
    hint = "Right-click a material: craft or buy. Craft next in your profession window goes top to bottom." })
  T = f.T

  -- the plans
  f.strip = UI.TabStrip(f.body, T)
  f.strip:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, 0)
  f.strip:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", 0, 0)
  f.tabs = {}
  f.newTab = UI.Tab(f.strip, T, function()
    local L = ns.craftList
    local was = L.active()
    -- already on a new plan nothing was done with: name that one (pressing this again doesn't pile up empty plans)
    if was and L.isBlank(was) then LW.startRename(was) return end
    local p = L.newPlan()
    if p then LW.startRename(p, was and was.id or false) end
  end)
  f.newTab.label:SetText("+ New plan")
  f.newTab.desc = "A new, empty plan. Queue buttons then add to it while it's open here."
  f.moreTab = UI.Tab(f.strip, T, function(self)
    local items = {}
    for _, p in ipairs(f.hidden or {}) do items[#items + 1] = { value = p.id, text = ("%s  (%d)"):format(p.name, #p.list) } end
    UI.OpenPopup(self, items, nil, function(id) ns.craftList.setActive(id) end, { width = 220 })
  end)
  f.moreTab.label:SetText("More")
  f.moreTab.desc = "The plans that don't fit here."
  f.strip:SetScript("OnSizeChanged", function() if f:IsShown() then LW.renderTabs() end end)
  -- renaming: a box over the tabs; Enter or a click elsewhere keeps the name, Escape doesn't
  f.rename = UI.EditBox(f.body, 220, 24)
  f.rename:SetPoint("BOTTOMLEFT", f.strip, "BOTTOMLEFT", 0, 3)
  f.rename:SetMaxLetters(40)
  f.rename:SetFrameLevel((f.strip:GetFrameLevel() or 0) + 10)
  f.rename:Hide()
  -- what the keys do, beside the box
  f.renameHint = UI.Text(f.body, T.fontSmall, T.muted)
  f.renameHint:SetPoint("LEFT", f.rename, "RIGHT", 8, 0)
  f.renameHint:Hide()
  f.rename:HookScript("OnShow", function(self)
    f.renameHint:SetText(self.cancelTo ~= nil and "Enter: make it  \194\183  Esc: cancel" or "Enter: keep  \194\183  Esc: cancel")
    f.renameHint:Show()
  end)
  f.rename:HookScript("OnHide", function() f.renameHint:Hide() end)
  local function keepName(self)
    if not self:IsShown() then return end
    local id = self.planId
    self.cancelTo = nil
    self:Hide()
    if id then ns.craftList.renamePlan(id, self:GetText()) end
  end
  f.rename:SetScript("OnEnterPressed", function(self) keepName(self); self:ClearFocus() end)
  f.rename:HookScript("OnEditFocusLost", keepName)
  -- Escape: the name stays as it was; a plan just made (and still empty) is taken away and you're back where you were
  f.rename:SetScript("OnEscapePressed", function(self)
    local id, back = self.planId, self.cancelTo
    self.planId, self.cancelTo = nil, nil
    self:Hide()
    self:ClearFocus()
    local L = ns.craftList
    local p = id and back ~= nil and L.plan(id)
    if p and #p.list == 0 then
      L.deletePlan(id)
      if back and L.plan(back) then L.setActive(back) end
    end
  end)

  -- the search, and what the open plan comes to
  f.search = ns.widgets.SearchBox(f.body, T, 200, "Search this plan", function(text)
    if text ~= LW.query then
      LW.query = text
      LW.render()
    end
  end)
  f.search:SetPoint("TOPLEFT", f.strip, "BOTTOMLEFT", 0, -8)
  f.planLine = UI.Text(f.body, T.fontSmall + 1, T.muted)
  f.planLine:SetPoint("LEFT", f.search, "RIGHT", 12, 0)
  f.planLine:SetWordWrap(false)
  -- Rename and Delete plan for the open plan, in plain sight (the tab's menu has them too)
  local function link(label, hover, tip, onClick)
    local b = CreateFrame("Button", nil, f.body)
    b.label = UI.Text(b, T.fontSmall + 1, T.muted)
    b.label:SetPoint("CENTER")
    b.label:SetText(label)
    b:SetSize(math.ceil((b.label.GetStringWidth and b.label:GetStringWidth() or 0)) + 6, 20)
    b:SetScript("OnEnter", function(self)
      self.label:SetTextColor(rgba(hover))
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(label, 1, 1, 1)
      GameTooltip:AddLine(tip, nil, nil, nil, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) self.label:SetTextColor(rgba(T.muted)); GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self) GameTooltip:Hide(); onClick(self) end)
    return b
  end
  f.planDelete = link("Delete plan", T.danger, "Delete the open plan. An empty plan goes at once; one with recipes asks first.",
    function(self) LW.deletePlan(self, ns.craftList.active()) end)
  f.planDelete:SetPoint("RIGHT", f.body, "RIGHT", -2, 0)
  f.planDelete:SetPoint("TOP", f.search, "TOP", 0, -3)
  f.planRename = link("Rename", T.accent, "Give the open plan another name. Enter keeps it, Esc cancels.",
    function() LW.startRename(ns.craftList.active()) end)
  f.planRename:SetPoint("RIGHT", f.planDelete, "LEFT", -8, 0)
  f.planLine:SetPoint("RIGHT", f.planRename, "LEFT", -10, 0)

  f.list = ns.widgets.VList(f.body, T, ROW_H, buildRow, paintRow, 3, "")
  f.list:SetPoint("TOPLEFT", f.search, "BOTTOMLEFT", 0, -8)
  f.list:SetPoint("BOTTOMRIGHT", f.body, "BOTTOMRIGHT", 0, 0)
  f.list.empty:SetText("")
  -- the empty state: a line icon, a title and what this is for, in the middle
  local e = CreateFrame("Frame", nil, f.body)
  e:SetSize(380, 140)
  e:SetPoint("CENTER", f.list, "CENTER", 0, 10)
  e.icon = ns.widgets.LineIcon(e, "list", 28, T.accent)
  e.icon:SetPoint("TOP", 0, 0)
  e.title = UI.Text(e, T.fontTitle + 1, T.text)
  e.title:SetPoint("TOP", e.icon, "BOTTOM", 0, -12)
  e.title:SetJustifyH("CENTER")
  e.text = UI.Text(e, T.font, T.muted)
  e.text:SetPoint("TOP", e.title, "BOTTOM", 0, -8)
  e.text:SetWidth(380)
  e.text:SetJustifyH("CENTER")
  e.text:SetText("A plan holds recipes you want to craft, on any of your characters; their materials go on your " ..
    "shopping list. Queue buttons add to the plan that is open here: \"Add to queue\" in Recipes, Queue in " ..
    "Merchant's Favor, \"Queue next steps\" in the skill-up guide, a right-click on a recipe in your profession " ..
    "window, and Crafting profit in EverlookDB Auctions.")
  f.emptyState = e
  local p = f:SetPrimary("Add to shopping list", function() LW.primary() end, 190)
  p:HookScript("OnEnter", function(self)
    if #ns.craftList.entries() == 0 then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Add to shopping list", 1, 1, 1)
    GameTooltip:AddLine(("Everything the plan \"%s\" still misses (all of it, also what a search hides) goes on the " ..
      "shopping list \"%s\". Vendor goods stay off it."):format(ns.craftList.planName(), ns.craftList.listName()),
      nil, nil, nil, true)
    GameTooltip:Show()
  end)
  p:HookScript("OnLeave", function() GameTooltip:Hide() end)
  f:HookScript("OnShow", function() LW.render() end) -- a hook: the window's own OnShow (Escape, one window at a time) stays
  f:SetScript("OnSizeChanged", function() if f:IsShown() then f.list:Render(); LW.renderTabs() end end)
  return f
end

function LW.primary()
  local tree = ns.craftList.tree()
  if #tree.roots == 0 then
    if ns.browserWindow then ns.browserWindow.open() end
    return
  end
  local ok, msg = ns.craftList.sendToAuctions()
  if ok then ns.print(ns.craftList.sentText(#ns.craftList.shoppingItems(tree), msg))
  elseif ok == nil then ns.print("loading item names, one moment...")
  else ns.print("couldn't send the list: " .. tostring(msg)) end
end

-- "For Isa  ·  3 recipes  ·  5 materials to buy, 2g 10s": the whole open plan, whatever the search shows
function LW.planText(tree)
  local L = ns.craftList
  local plan = L.active()
  local ah, vendor, unpriced = L.cost(tree)
  local parts = {}
  if plan and plan.char then parts[#parts + 1] = "For " .. plan.char end
  parts[#parts + 1] = ("%d %s"):format(#tree.roots, #tree.roots == 1 and "recipe" or "recipes")
  if #tree.missing == 0 then
    parts[#parts + 1] = "|cff62cf88you have every material|r"
  else
    local cost = ns.money(ah + vendor) .. (unpriced > 0 and (" |cff8d94a3+ " .. unpriced .. " without a price|r") or "")
    parts[#parts + 1] = ("%d %s to buy, %s"):format(#tree.missing, #tree.missing == 1 and "material" or "materials", cost)
  end
  return table.concat(parts, "  \194\183  ")
end

function LW.render()
  if not f or not f:IsShown() then return end
  local L = ns.craftList
  local tree = L.tree()
  local empty = #tree.roots == 0
  LW.renderTabs()
  f.sub:SetText(empty and "Plans of what you want to craft, on any of your characters."
    or "Things you plan to craft, on any of your characters. Their materials go on your shopping list.")
  f.planLine:SetText(empty and ((L.active() and L.active().char) and ("For " .. L.active().char) or "") or LW.planText(tree))
  local p = f.primary
  if empty then
    p:SetText("Browse recipes")
    p:SetUsable(true)
  else
    p:SetText("Add to shopping list")
    p:SetUsable(L.shoppingTarget() ~= nil and #L.shoppingItems(tree) > 0)
  end
  local searching = cleanQuery(LW.query) ~= ""
  f.emptyState.title:SetText(("Nothing in \"%s\" yet"):format(L.planName()))
  f.emptyState:SetShown(empty and not searching)
  f.hint:SetText(empty and "Queue buttons add to the plan that is open here."
    or "Right-click a material: craft or buy. Craft next in your profession window goes top to bottom.")
  local keep = f.shownPlan == (L.active() and L.active().id) and f.shownQuery == LW.query
  f.shownPlan, f.shownQuery = L.active() and L.active().id, LW.query
  f.list:SetItems((empty and not searching) and {} or LW.rows(tree, LW.query), keep)
end

function LW.open()
  make():Show()
  LW.render()
end

function LW.toggle()
  if f and f:IsShown() then f:Hide() else LW.open() end
end

function LW.applyScale() if f then f:SetScale(ns.settings().windowScale or 1) end end

local prevList, prevStock = ns.onList, ns.onStock
ns.onList = function() if prevList then prevList() end LW.render() end
ns.onStock = function() if prevStock then prevStock() end LW.render() end
