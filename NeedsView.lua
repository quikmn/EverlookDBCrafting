-- The planner's "What you need": the rest of the route's needs grouped by where you get them (Plans.needs), each group
-- with its own header, total and action, and the same columns everywhere: have / need, the price each, and what the
-- ones you still need cost ("16g 38s for 258"). An item you could make or buy shows the two ways as two aligned
-- lines (buy first) and one verdict line (Plans.makeBuy). What you already have is one line that opens on a click.
local _, ns = ...

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba

local V = {}
ns.needsView = V

local GROUPS = { "ah", "vendors", "make", "learn", "have" }
V.TITLES = { ah = "Auction house", vendors = "Vendors", make = "Make yourself", learn = "Learn", have = "Already have" }

-- column widths, from the right: what they cost, the price each, have / need
local COL_TOTAL, COL_EACH, COL_HAVE = 118, 92, 76
local LINE_H, SUB_H, HEAD_H = 22, 17, 30

local function plural(n, one, many) return ("%d %s"):format(n, n == 1 and one or (many or one .. "s")) end
V.plural = plural

-- "16g 38s for 258", "6s 35c each": an amount always says what it is for
function V.forN(copper, n) if not copper then return "|cff8d94a3no price|r" end return ("%s for %d"):format(ns.money(copper), n) end
function V.each(copper) if not copper then return "|cff8d94a3no price|r" end return ns.money(copper) .. " each" end

-- the header line of a group: "Auction house", "14 items · 45g 20s" (counts and the total, never a bare number)
function V.groupText(key, g)
  if key == "ah" then
    local n = #g.ah.items
    return plural(n, "item") .. "  \194\183  " .. ns.money(g.ah.total) .. " in total"
  elseif key == "vendors" then
    local n = 0
    for _, v in ipairs(g.vendors.list) do n = n + #v.items end
    return plural(n, "item") .. " at " .. plural(#g.vendors.list, "vendor") .. "  \194\183  " .. ns.money(g.vendors.total) .. " in total"
  elseif key == "make" then
    return plural(#g.make.items, "material") .. " you craft"
  elseif key == "learn" then
    local L = g.learn
    local n = L.count + #L.ranks.list
    local unknown = L.trainer.unknown + L.patterns.unknown + L.ranks.unknown
    return plural(n, "recipe or rank", "recipes and ranks") .. "  \194\183  " .. ns.money(L.total) .. " in total" ..
      (unknown > 0 and (" (%d fee%s unknown)"):format(unknown, unknown == 1 and "" or "s") or "")
  end
  return plural(#g.have.items, "material")
end

-- The page's lines, top to bottom: { kind, ... } (built from Plans.needs; pure, so the tests read it)
function V.lines(g, route, openHave)
  local out = {}
  local function add(l) out[#out + 1] = l return l end
  local function item(e, how)
    add({ kind = "item", e = e, how = how })
    local mb = ns.plans.makeBuy(e, route)
    if mb and (e.short > 0 or e.make) then
      add({ kind = "way", e = e, w = mb.buy, chosen = mb.chosen == "buy" })
      add({ kind = "way", e = e, w = mb.make, chosen = mb.chosen == "make", of = mb.make.of })
      add({ kind = "verdict", e = e, text = mb.verdict, mb = mb })
    end
  end
  if #g.ah.items > 0 then
    add({ kind = "group", key = "ah" })
    add({ kind = "cols" })
    for _, e in ipairs(g.ah.items) do item(e, "ah") end
  end
  if #g.vendors.list > 0 then
    add({ kind = "group", key = "vendors" })
    add({ kind = "cols" })
    for _, v in ipairs(g.vendors.list) do
      add({ kind = "vendor", v = v })
      for _, e in ipairs(v.items) do item(e, "vendor") end
    end
  end
  if #g.make.items > 0 then
    add({ kind = "group", key = "make" })
    add({ kind = "cols", make = true })
    for _, e in ipairs(g.make.items) do item(e, "make") end
  end
  local L = g.learn
  if L.count + #L.ranks.list > 0 then
    add({ kind = "group", key = "learn" })
    if #L.trainer.list > 0 then add({ kind = "trainer", list = L.trainer.list, total = L.trainer.total, unknown = L.trainer.unknown }) end
    for _, t in ipairs(L.ranks.list) do add({ kind = "rank", t = t }) end
    for _, l in ipairs(L.patterns.list) do add({ kind = "pattern", l = l }) end
    for _, l in ipairs(L.teacher.list) do add({ kind = "teacher", l = l }) end
  end
  if #g.have.items > 0 then
    add({ kind = "haveToggle", n = #g.have.items, open = openHave })
    if openHave then for _, e in ipairs(g.have.items) do add({ kind = "item", e = e, how = "have" }) end end
  end
  return out
end

local function heightOf(l)
  if l.kind == "group" then return HEAD_H end
  if l.kind == "verdict" then return LINE_H end
  if l.kind == "way" or l.kind == "cols" then return SUB_H end
  return LINE_H
end

-- Build the view into a stack. opts: route() (the route shown), skillNow(), onChange() (after Make / Buy instead),
-- print(msg). Returns the frame; frame:Refresh() redraws it, frame:GroupY(key) is where a group starts (for jumps).
function V.Build(stack, opts)
  local T = stack.T
  local f = CreateFrame("Frame")
  f:SetSize(stack.width, 40)
  f.pool, f.groupY, f.openHave = {}, {}, false
  f.empty = UI.Text(f, T.fontSmall + 1, T.muted)
  f.empty:SetPoint("TOPLEFT", 0, -2)
  f.empty:SetWidth(stack.width)

  local function newLine()
    local r = CreateFrame("Button", nil, f)
    r:SetHeight(LINE_H)
    r.bg = U.Round(r, 4, "BACKGROUND")
    r.bg:SetAllPoints(r)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.left = UI.Text(r, T.font, T.text)
    r.left:SetWordWrap(false)
    r.cTotal = UI.Text(r, T.fontSmall + 1, T.text)
    r.cTotal:SetJustifyH("RIGHT")
    r.cTotal:SetWordWrap(false)
    r.cEach = UI.Text(r, T.fontSmall + 1, T.muted)
    r.cEach:SetJustifyH("RIGHT")
    r.cEach:SetWordWrap(false)
    r.cHave = UI.Text(r, T.fontSmall + 1, T.text)
    r.cHave:SetJustifyH("RIGHT")
    r.cHave:SetWordWrap(false)
    r.btn = ns.widgets.SmallButton(r, "", function(b) if b.run then b.run(b) end end, 90)
    r:SetScript("OnEnter", function(self)
      if self.hover then self.bg:SetVertexColor(rgba(T.surfaceHi)) end
      local tip = self.tip and self.tip()
      if tip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        for i, line in ipairs(tip) do
          if type(line) == "table" then GameTooltip:AddDoubleLine(line[1], line[2], 1, 1, 1, 1, 1, 1)
          elseif i == 1 then GameTooltip:AddLine(line, 1, 1, 1) else GameTooltip:AddLine(line, nil, nil, nil, true) end
        end
        GameTooltip:Show()
      end
    end)
    r:SetScript("OnLeave", function(self)
      if self.hover then self.bg:SetVertexColor(rgba(self.bgColor or T.bg)) end
      GameTooltip:Hide()
    end)
    r:SetScript("OnClick", function(self) if self.click then self.click() end end)
    return r
  end

  -- place the columns of a line: total, each, have / need from the right; the left text up to the first one used
  local function columns(r, indent, right)
    right = right or 0
    r.cTotal:ClearAllPoints(); r.cEach:ClearAllPoints(); r.cHave:ClearAllPoints(); r.left:ClearAllPoints()
    r.cTotal:SetPoint("RIGHT", r, "RIGHT", -8 - right, 0); r.cTotal:SetWidth(COL_TOTAL)
    r.cEach:SetPoint("RIGHT", r, "RIGHT", -8 - right - COL_TOTAL - 6, 0); r.cEach:SetWidth(COL_EACH)
    r.cHave:SetPoint("RIGHT", r, "RIGHT", -8 - right - COL_TOTAL - COL_EACH - 12, 0); r.cHave:SetWidth(COL_HAVE)
    r.left:SetPoint("LEFT", r, "LEFT", indent, 0)
    local used = (r.cHave:GetText() or "") ~= "" and (COL_TOTAL + COL_EACH + COL_HAVE + 18)
      or (r.cEach:GetText() or "") ~= "" and (COL_TOTAL + COL_EACH + 12) or (r.cTotal:GetText() or "") ~= "" and (COL_TOTAL + 6) or 0
    r.left:SetPoint("RIGHT", r, "RIGHT", -8 - right - used - 6, 0)
  end

  local function itemTip(e)
    return function()
      local lines = { (ns.itemInfo(e.id)) or ("item " .. e.id) }
      local where = ns.craftList and ns.craftList.whereText(e.id) or ""
      lines[#lines + 1] = where ~= "" and ("You have: " .. where) or "You have none."
      lines[#lines + 1] = { "Have / need", ("%d / %d"):format(e.have, e.need) }
      local mb = ns.plans.makeBuy(e, opts.route())
      if mb then
        lines[#lines + 1] = { mb.buy.label, ns.money(mb.buy.total) .. "  (" .. V.each(mb.buy.each) .. ")" }
        lines[#lines + 1] = { mb.make.label, (mb.make.total and ns.money(mb.make.total) or "?") .. "  (" .. V.each(mb.make.each) .. ")" }
        lines[#lines + 1] = "One craft: " .. mb.make.of
        lines[#lines + 1] = mb.verdict
      elseif e.price then
        lines[#lines + 1] = { "Each", V.each(e.price) }
        if e.short > 0 then lines[#lines + 1] = { ("The %d you still need"):format(e.short), ns.money(e.cost) } end
      end
      return lines
    end
  end

  local function paint(r, l, y)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -y)
    r:SetPoint("RIGHT", f, "RIGHT", 0, 0)
    r:SetHeight(heightOf(l))
    r.icon:Hide(); r.btn:Hide(); r.btn.run = nil
    r.left:SetText(""); r.cTotal:SetText(""); r.cEach:SetText(""); r.cHave:SetText("")
    r.tip, r.click, r.hover, r.bgColor = nil, nil, false, nil
    r.bg:Show()
    r.bg:SetVertexColor(rgba(T.surface))
    U.SetFont(r.left, T.font)
    r.left:SetTextColor(rgba(T.text))
    r.cEach:SetTextColor(rgba(T.muted))
    local right = 0
    local function button(label, width, run, usable)
      r.btn:SetText(label)
      r.btn:SetWidth(width)
      r.btn:ClearAllPoints()
      r.btn:SetPoint("RIGHT", r, "RIGHT", -6, 0)
      r.btn.run = run
      r.btn:Show()
      if r.btn.SetUsable then r.btn:SetUsable(usable ~= false) end
      right = width + 6
    end
    local route = opts.route()
    if l.kind == "group" then
      r.bg:Hide()
      U.SetFont(r.left, T.font + 1)
      r.left:SetText(("|cffffd100%s|r   |cff8d94a3%s|r"):format(V.TITLES[l.key], V.groupText(l.key, f.g)))
      if l.key == "ah" then
        local target = ns.craftList and ns.craftList.shoppingTarget()
        button("Add to auction house list", 178, function(self) V.send(opts, self) end, target ~= nil)
        r.btn.tipText = target and ("Adds these %d items to %s's shopping list \"%s skill-up\", with how many and the price the plan counted on, so you can check the total there before you buy."):format(#f.g.ah.items, target, ns.profName(route.skill))
          or "Needs EverlookDB Auctions (or Auctionator) for a shopping list."
      end
      columns(r, 0, right)
    elseif l.kind == "cols" then
      r.bg:Hide()
      r.cHave:SetText("|cff8d94a3have / need|r")
      r.cEach:SetText("|cff8d94a3price each|r")
      r.cTotal:SetText(l.make and "|cff8d94a3cost to make|r" or "|cff8d94a3cost of the rest|r")
      columns(r, 26, right)
    elseif l.kind == "item" then
      local e = l.e
      r.hover = true
      r.icon:SetTexture((select(2, ns.itemInfo(e.id))))
      r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", 6, 0); r.icon:Show()
      r.left:SetText((ns.itemInfo(e.id)) or ("item " .. e.id))
      local ok = e.have >= e.need
      r.cHave:SetText(("%s%d / %d|r"):format(ok and "|cff62cf88" or "|cffe8eaef", e.have, e.need))
      if l.how == "make" then
        r.cEach:SetText(V.each(e.craftU))
        r.cTotal:SetText(e.short > 0 and V.forN(e.craftU and e.craftU * e.short, e.short) or "|cff62cf88you have them|r")
      elseif l.how == "have" then
        r.cTotal:SetText("|cff62cf88you have them|r")
      else
        r.cEach:SetText(V.each(e.price))
        r.cTotal:SetText(V.forN(e.cost, e.short))
      end
      r.tip = itemTip(e)
      columns(r, 28, right)
    elseif l.kind == "way" then
      r.bg:Hide()
      U.SetFont(r.left, T.fontSmall + 1)
      r.left:SetTextColor(rgba(l.chosen and T.text or T.muted))
      r.left:SetText((l.chosen and "> " or "   ") .. l.w.label .. (l.of and ("  |cff8d94a3(one craft: " .. l.of .. ")|r") or ""))
      r.cEach:SetText(V.each(l.w.each))
      r.cTotal:SetText(l.w.total and ns.money(l.w.total) or "|cff8d94a3no price|r")
      r.tip = itemTip(l.e)
      columns(r, 40, right)
    elseif l.kind == "verdict" then
      r.bg:Hide()
      U.SetFont(r.left, T.fontSmall + 1)
      r.left:SetTextColor(rgba(T.muted))
      r.left:SetText("   " .. l.text)
      local e = l.e
      button(e.make and "Buy instead" or "Make instead", 96, function()
        if ns.craftList then ns.craftList.setMode(e.id, e.make and "buy" or "craft") end
        if opts.onChange then opts.onChange() end
      end)
      r.tip = function() return { l.text } end
      columns(r, 40, right)
    elseif l.kind == "vendor" then
      local v = l.v
      r.bg:SetVertexColor(rgba(T.bg))
      local names = {}
      for _, e in ipairs(v.items) do names[#names + 1] = (ns.itemInfo(e.id)) end
      r.left:SetText(("%s%s"):format(v.name, v.zone and ("|cff8d94a3, " .. v.zone .. "|r") or ""))
      r.cTotal:SetText(ns.money(v.total) .. " here")
      local sells = false
      for _, e in ipairs(v.items) do if ns.merchant and ns.merchant.sells(e.id) then sells = true end end
      if sells then
        button("Buy all here", 96, function()
          local got = {}
          for _, e in ipairs(v.items) do
            local calls, why = ns.merchant.buyItem(e.id, e.short)
            if calls then got[#got + 1] = ("%d %s"):format(e.short, (ns.itemInfo(e.id)))
            elseif opts.print then opts.print(("%s not bought: %s."):format((ns.itemInfo(e.id)), tostring(why))) end
          end
          if #got > 0 and opts.print then opts.print("bought " .. table.concat(got, ", ") .. ".") end
        end)
      elseif v.npc then
        button("Map", 56, function() ns.map.pin(v.npc, { why = "Buy", what = table.concat(names, ", "), source = ns.profName(route.skill) .. " plan" }) end)
      end
      r.tip = function() return { v.name .. (v.zone and (", " .. v.zone) or ""), "Sells: " .. table.concat(names, ", "), { "These cost", ns.money(v.total) } } end
      columns(r, 8, right)
    elseif l.kind == "trainer" then
      local names = {}
      for _, x in ipairs(l.list) do names[#names + 1] = x.r.name end
      local npcs = ns.optionsLearnNpcs and ns.optionsLearnNpcs(l.list[1], route.skill)
      local tid = npcs and ns.map.nearest(npcs)
      local tname = tid and ns.sources.npcAt(tid) or "trainer unknown"
      r.left:SetText(("At %s: "):format(tname) .. table.concat(names, ", "))
      r.cTotal:SetText(ns.money(l.total) .. (l.unknown > 0 and " + ?" or "") .. " for " .. #l.list)
      if npcs then button("Map", 56, function() local id = ns.map.nearest(npcs); if id then ns.map.pin(id, { why = "Learn", what = table.concat(names, ", "), source = ns.profName(route.skill) .. " plan" }) end end) end
      r.tip = function()
        local t = { ("Learn at %s: %s"):format(tname, plural(#l.list, "recipe")) }
        for _, x in ipairs(l.list) do t[#t + 1] = { x.r.name .. (" (from %d)"):format(x.at or x.r.learn or 0), ns.money(x.price) } end
        return t
      end
      columns(r, 8, right)
    elseif l.kind == "rank" then
      local tr = l.t.tr
      r.left:SetText(ns.planRankText and ns.planRankText(tr) or ("Train the next rank at %d"):format(tr.at or 0))
      r.cTotal:SetText(ns.money(l.t.fee) .. " fee")
      columns(r, 8, right)
    elseif l.kind == "pattern" then
      local x = l.l
      local src = x.how == "vendor" and ns.sources.pattern(x.r, nil)
      local where = src and src.vendor and ("from " .. (ns.sources.npcAt(src.vendor) or "vendor unknown"))
        or x.how == "vendor" and "from a merchant (vendor unknown)" or "at the auction house"
      r.left:SetText(("Pattern: %s  |cff8d94a3%s|r"):format(x.r.name, where))
      r.cTotal:SetText(x.price and (ns.money(x.price) .. " each") or "|cff8d94a3no price|r")
      local npcs = ns.optionsLearnNpcs and ns.optionsLearnNpcs(x, route.skill)
      if npcs then button("Map", 56, function() local id = ns.map.nearest(npcs); if id then ns.map.pin(id, { why = "Buy", what = (x.r.item and x.r.item ~= 0 and ns.itemInfo(x.r.item)) or x.r.name, source = ns.profName(route.skill) .. " plan" }) end end) end
      columns(r, 8, right)
    elseif l.kind == "teacher" then
      r.left:SetText(("%s  |cff8d94a3from a teacher (who: not in our data)|r"):format(l.l.r.name))
      columns(r, 8, right)
    elseif l.kind == "haveToggle" then
      r.hover = true
      r.left:SetTextColor(rgba(T.muted))
      r.left:SetText(("%s You already have %s of these"):format(l.open and "-" or "+", l.n == 1 and "1" or tostring(l.n)))
      r.click = function() f.openHave = not f.openHave; f:Refresh() end
      columns(r, 8, right)
    end
    if r.btn.tipText then UI.Tooltip(r.btn, r.btn:GetText() or "", r.btn.tipText); r.btn.tipText = nil end
  end

  function f:Refresh()
    local route = opts.route()
    for _, r in ipairs(self.pool) do r:Hide() end
    self.groupY = {}
    if not route then
      self.g = nil
      self.empty:SetText("Press Calculate first.")
      self.empty:Show()
      stack:SetHeightOf(self, 20)
      return
    end
    self.g = ns.plans.needs(route, opts.skillNow())
    local lines = V.lines(self.g, route, self.openHave)
    if #lines == 0 then
      self.empty:SetText("|cff62cf88You have everything the route still needs.|r")
      self.empty:Show()
      stack:SetHeightOf(self, 20)
      return
    end
    self.empty:Hide()
    local y = 0
    for i, l in ipairs(lines) do
      local r = self.pool[i] or newLine()
      self.pool[i] = r
      if l.kind == "group" then
        if i > 1 then y = y + 8 end
        self.groupY[l.key] = y
      end
      paint(r, l, y)
      r:Show()
      y = y + heightOf(l) + ((l.kind == "item" or l.kind == "vendor" or l.kind == "trainer" or l.kind == "rank" or l.kind == "pattern"
        or l.kind == "teacher" or l.kind == "haveToggle") and 2 or 0)
    end
    self.lines = lines
    stack:SetHeightOf(self, math.max(20, y))
  end
  function f:GroupY(key) return self.groupY[key] end
  stack:Add(f, 40, 0)
  return f
end

-- Add the auction house group to the shopping list (Plans.sendNeeds), saying what happened
function V.send(opts, button)
  local route = opts.route()
  if not route then return end
  local items, total
  local ok = ns.plans.sendNeeds(route, function(okSent, msg, saved)
    if opts.print then opts.print(msg) end
    -- the chime, the button's flash and the card: what went on the list
    if ns.cheer then
      local name = saved or (ns.profName(route.skill) .. " skill-up")
      local api = rawget(_G, "EverlookDBAuctionsAPI")
      local openFn = api and (api.openShoppingList or api.openList)
      ns.cheer({ button = button and button.label and button or nil, ok = okSent, icon = okSent and "check" or "map",
        title = okSent and "Added to your auction house list" or "Nothing added", who = okSent and ('"%s"'):format(name) or nil,
        place = okSent and items and ("%d item%s, %s planned"):format(#items, #items == 1 and "" or "s", ns.money(total or 0)) or tostring(msg),
        err = not okSent and tostring(msg) or nil, dist = okSent and not openFn and "At the auction house: its Shopping tab" or nil,
        open = okSent and openFn and { label = "Open list", fn = function() pcall(openFn, name) end } or nil,
        done = okSent and "Added" or "Not added", chime = okSent })
    end
  end, function(its, tot) items, total = its, tot end)
  if ok == nil and opts.print then opts.print("loading item names, one moment...") end
end

-- The strip under the route totals: "Need:  AH 45g 20s   Vendors 38g   Trainers 9g 34s   Patterns 19s", each a link
-- to its group. Returns { { key, label, amount } } for what the route needs (pure, for the tests).
function V.summary(g)
  local out = {}
  if not g then return out end
  local function add(key, label, amount, show) if show then out[#out + 1] = { key = key, label = label, amount = amount } end end
  add("ah", "AH", g.totals.ah, #g.ah.items > 0)
  add("vendors", "Vendors", g.totals.vendors, #g.vendors.list > 0)
  add("learn", "Trainers", g.totals.trainers, #g.learn.trainer.list + #g.learn.ranks.list > 0)
  add("learn", "Patterns", g.totals.patterns, #g.learn.patterns.list > 0)
  return out
end

return V
