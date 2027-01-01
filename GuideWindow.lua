-- The Skill-Up guide: a small movable checklist that walks your route. The current step on top (its live skill bar,
-- the chance of a skill-up now in the recipe's colour, crafts left and what to buy for 9 times out of 10), then one
-- shopping list (every material: have / need on your characters, its cost, auction house, vendor with Map or Buy at
-- an open merchant, or make it; the patterns to learn), what the crafts take from your bags (shrinks as you craft),
-- and every step with the rank trainings and tools. A section ticks green when it is done; right-click a step to mark
-- it done or not. "Add to shopping list" puts the auction house part on a shopping list there. "Queue next steps"
-- puts the current step and the two after it in the crafting queue (as many crafts as each still takes), so Craft
-- next in the profession window walks the route.
-- Crafting stays with the game: "Show recipe" selects the step's recipe in your profession window.
local _, ns = ...

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba
local try, plain = ns.try, ns.plain

local G = { offset = 0, renders = 0 }
ns.guide = G

local W, ROW, PAD = 380, 22, 14
local T

local function settings() return ns.settings() end

local function skillOf()
  return G.skill or (EverlookCraftChar and EverlookCraftChar.lastSkill)
end

local function route() local s = skillOf() return s and ns.plans.saved(s) end

---------------------------------------------------------------------------------------------------------------------
-- Rows

-- the rows of the checklist: { kind = "head" | "item" | "learn" | "step" | "train" | "tool" | "note", ... }
--   Shopping list: every material still to get (have / need on your characters, what the rest costs, where: auction
--     house, vendor with Map and Buy, or make it: click to buy it ready-made instead), the patterns to learn;
--   In your bags: what the steps take, bags / need (fetch the rest from the bank, mail it from your alts);
--   Steps: rank trainings, tools to make or buy, and the crafts.
function G.rows(rt, skillNow)
  local rows = {}
  if not rt then return rows end
  local shop = ns.plans.shopping(rt, skillNow)
  G.shop = shop
  local list, allHave = {}, true
  for _, e in ipairs(shop.items) do
    local row = { kind = "item", id = e.id, need = e.need, have = e.have, short = e.short, e = e,
      mode = e.make and "make" or (e.how or "none") }
    if e.short > 0 then allHave = false end
    list[#list + 1] = row
  end
  for _, l in ipairs(shop.learn) do
    list[#list + 1] = { kind = "learn", l = l, done = false }
    allHave = false
  end
  local total = ns.money(shop.total) .. (shop.unpriced > 0 and (" |cff8d94a3+ " .. shop.unpriced .. " ?|r") or "")
  rows[#rows + 1] = { kind = "head", text = "Shopping list", done = allHave, right = not allHave and total or nil }
  if #list == 0 then rows[#rows + 1] = { kind = "note", text = "Nothing: you have it all." } end
  for _, r in ipairs(list) do rows[#rows + 1] = r end

  -- what the crafts take from your bags, and where the rest of what you own is
  local bags, bagsDone = {}, true
  for _, e in ipairs(shop.items) do
    local h = ns.stock.have(e.id)
    if h.bags < e.need then bagsDone = false end
    local fetch = G.fetchFrom(h, e.need - h.bags)
    bags[#bags + 1] = { kind = "item", id = e.id, need = e.need, have = math.min(h.bags, e.need), mode = "bags", e = e,
      fetch = fetch, where = G.whereText(fetch) }
  end
  table.sort(bags, function(x, y) return (ns.itemInfo(x.id)) < (ns.itemInfo(y.id)) end)
  rows[#rows + 1] = { kind = "head", text = "In your bags", done = bagsDone }
  if #bags == 0 then rows[#rows + 1] = { kind = "note", text = "None: the route is done." } end
  for _, r in ipairs(G.errands(bags)) do rows[#rows + 1] = r end
  for _, r in ipairs(bags) do rows[#rows + 1] = r end

  -- the steps, with the rank trainings and tools where they fall
  local done = EverlookCraftChar.done[rt.skill] or {}
  local allDone = true
  local cur = ns.plans.currentStep(rt, skillNow)
  local stepRows = {}
  local trs, ti, tls, ki = rt.trainings or {}, 1, rt.tools or {}, 1
  local campSeen = {}
  for i, st in ipairs(rt.steps) do
    while trs[ti] and trs[ti].cap <= st.from do
      local tr = trs[ti]
      stepRows[#stepRows + 1] = { kind = "train", tr = tr, passed = skillNow and skillNow > tr.cap or false }
      ti = ti + 1
    end
    while tls[ki] and tls[ki].at <= st.from do
      if tls[ki].camp then campSeen[tls[ki].key] = true end
      stepRows[#stepRows + 1] = { kind = "tool", tl = tls[ki], have = not ns.plans.toolMissing(tls[ki]) }
      ki = ki + 1
    end
    -- a camp feature the step is crafted next to (a Fermenter): once, before the first step that needs it, also
    -- on a route planned before the data had them
    local rec = ns.plans.recipe(rt.skill, st.spell)
    for _, key in ipairs(rec and rec.tools or {}) do
      local tool = ns.DATA.tools and ns.DATA.tools[key]
      if tool and tool[3] == 1 and not campSeen[key] then
        campSeen[key] = true
        local item = tool[2][1]
        local price = item and ns.prices.unit(item)
        local tl = { key = key, name = tool[1], at = st.from, item = item, price = price, kind = price and "buy" or "get", camp = true }
        stepRows[#stepRows + 1] = { kind = "tool", tl = tl, have = not ns.plans.toolMissing(tl) }
      end
    end
    local isDone = done[i] or (skillNow and skillNow >= st.to) or false
    if not isDone then allDone = false end
    stepRows[#stepRows + 1] = { kind = "step", i = i, st = st, done = isDone, current = i == cur }
  end
  rows[#rows + 1] = { kind = "head", text = "Steps", done = allDone }
  for _, r in ipairs(stepRows) do rows[#rows + 1] = r end
  if rt.stall then rows[#rows + 1] = { kind = "note", text = ("The route stops at %d: nothing you can learn reliably raises it."):format(rt.stall), warn = true } end
  -- recipes left out with "not this one", each one click (Shift+right-click) from coming back
  local left = ns.plans.skippedList(rt.skill)
  if #left > 0 then
    rows[#rows + 1] = { kind = "head", text = "Left out", done = false, right = tostring(#left) }
    for _, spell in ipairs(left) do
      local r = ns.plans.recipe(rt.skill, spell)
      rows[#rows + 1] = { kind = "note", text = (r and r.name or ("recipe " .. spell)), skipped = spell }
    end
  end
  return rows
end

-- Where to fetch what your bags lack (short) from what you own (h: St.have), in the order to fetch it: this
-- character's bank, its mail, then your other characters, most first. { { where = "bank" | "mail" | "alt", n, c } },
-- only what is needed from each; what you own nowhere is left to the shopping list. Empty with "Buy everything for
-- the route" on (only bags count) or nothing short.
function G.fetchFrom(h, short)
  local out = {}
  if short <= 0 or settings().noOwn then return out end
  local function add(where, have, c)
    local n = math.min(have or 0, short)
    if n > 0 then out[#out + 1] = { where = where, n = n, c = c }; short = short - n end
  end
  add("bank", h.bank)
  add("mail", h.mail)
  if not settings().noAlts then
    for _, c in ipairs(h.byChar or {}) do
      if short <= 0 then break end
      add("alt", c.n, c)
    end
  end
  return out
end

-- a bags row's short note: "18 in bank, 3 in the mail, 10 on Isa, 4 on Bob +1 more" (nil: nothing to fetch); at most
-- maxAlts (default 2) characters by name, the rest counted
function G.whereText(fetch, maxAlts)
  maxAlts = maxAlts or 2
  local parts, alts, more = {}, 0, 0
  for _, f in ipairs(fetch or {}) do
    if f.where == "bank" then parts[#parts + 1] = f.n .. " in bank"
    elseif f.where == "mail" then parts[#parts + 1] = f.n .. " in the mail"
    elseif alts < maxAlts then alts = alts + 1; parts[#parts + 1] = ("%d on %s"):format(f.n, tostring(f.c.name or "?"))
    else more = more + 1 end
  end
  if #parts == 0 then return more > 0 and ("on %d other character%s"):format(more, more == 1 and "" or "s") or nil end
  return table.concat(parts, ", ") .. (more > 0 and (" +" .. more .. " more") or "")
end

-- "Silk Cloth 45, Mageweave Cloth 10" (at most two, then "+N more")
local function itemList(list)
  local parts = {}
  for k, x in ipairs(list) do
    if k > 2 then parts[#parts + 1] = "+" .. (#list - 2) .. " more"; break end
    parts[#parts + 1] = ("%s %d"):format((ns.itemInfo(x.id)), x.n)
  end
  return table.concat(parts, ", ")
end

-- The errands before you craft, from the bags rows' fetch lists: one note row each for the bank, the mailbox and
-- the two characters with the most to mail you (then one for the rest). Nothing when your bags cover it all.
function G.errands(bags)
  local bank, mail, byAlt, alts = {}, {}, {}, {}
  for _, r in ipairs(bags) do
    for _, f in ipairs(r.fetch or {}) do
      local x = { id = r.id, n = f.n }
      if f.where == "bank" then bank[#bank + 1] = x
      elseif f.where == "mail" then mail[#mail + 1] = x
      else
        local who = ns.stock.who(f.c)
        if not byAlt[who] then byAlt[who] = { who = who, n = 0, items = {} }; alts[#alts + 1] = byAlt[who] end
        byAlt[who].n = byAlt[who].n + f.n
        byAlt[who].items[#byAlt[who].items + 1] = x
      end
    end
  end
  local rows = {}
  local function add(label, list)
    table.sort(list, function(x, y) return x.n > y.n end)
    local what = #list > 2 and (#list .. " items") or itemList(list)
    rows[#rows + 1] = { kind = "note", errand = true, text = ("|cffe8eaef%s|r %s"):format(label, what), label = label, items = list }
  end
  if #bank > 0 then add("Get from your bank:", bank) end
  if #mail > 0 then add("Take from your mailbox:", mail) end
  table.sort(alts, function(x, y) return x.n > y.n end)
  for k, a in ipairs(alts) do
    if k > 2 then
      local names = {}
      for j = 3, #alts do names[#names + 1] = alts[j].who end
      rows[#rows + 1] = { kind = "note", errand = true, label = "Also mail from:",
        text = ("|cffe8eaefAlso mail from:|r %s"):format(table.concat(names, ", ")), alts = { unpack(alts, 3) } }
      break
    end
    add(("Mail from %s:"):format(a.who), a.items)
  end
  return rows
end

-- the tooltip of an errand row: every item and amount, and how old the counts are
local function errandTooltip(self, row)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine(row.label, 1, 1, 1)
  for _, x in ipairs(row.items or {}) do GameTooltip:AddLine(("  %d %s"):format(x.n, (ns.itemInfo(x.id))), 0.8, 0.8, 0.8) end
  for _, a in ipairs(row.alts or {}) do
    GameTooltip:AddLine(a.who, 0.8, 0.8, 0.8)
    for _, x in ipairs(a.items) do GameTooltip:AddLine(("  %d %s"):format(x.n, (ns.itemInfo(x.id))), 0.7, 0.7, 0.7) end
  end
  GameTooltip:AddLine("Bank as of your last visit there; other characters as of their last login.", 0.55, 0.58, 0.64, true)
  GameTooltip:Show()
end
G.errandTooltip = errandTooltip

-- switch an item between making it and buying it ready-made (the planner's choice, shared with the Crafting list)
function G.toggleMake(e)
  local mode = e.make and "buy" or "craft"
  if ns.craftList then ns.craftList.setMode(e.id, mode) end
  G.render()
  if ns.onRoute then ns.onRoute(skillOf()) end
end

-- send what the route still has to buy at the auction house to EverlookDB Auctions (else Auctionator)
function G.send()
  local rt = route()
  if not rt then return end
  local items = ns.plans.auctionItems(ns.plans.shopping(rt, ns.plans.skillNow(rt.skill)))
  local name = ns.profName(rt.skill) .. " skill-up"
  local function said(ok, msg)
    if ok then ns.print(ns.shoppingSaid(#items, name, msg))
    else ns.print("couldn't send the list: " .. tostring(msg)) end
  end
  local ok, msg = ns.craftList.sendList(name, items, said)
  if ok == nil then ns.print("loading item names, one moment...") else said(ok, msg) end
end

-- The current step and the next ones (count, default 3) into the crafting queue, with the crafts each still takes
-- (the safe number when the buffer is on). A step already queued with at least that many isn't added twice.
-- Returns how many steps were queued.
function G.queueNext(count)
  local rt = route()
  if not rt or not ns.craftList then return 0 end
  local skillNow = ns.plans.skillNow(rt.skill)
  local i = ns.plans.currentStep(rt, skillNow)
  if not i then
    ns.print("the route is done: nothing to queue.")
    return 0
  end
  local done = EverlookCraftChar.done[rt.skill] or {}
  local said, n = {}, 0
  for k = i, #rt.steps do
    if n >= (count or 3) then break end
    local st = rt.steps[k]
    if not done[k] and not (skillNow and skillNow >= st.to) then
      local a, b = ns.plans.craftsLeft(rt, st, skillNow and math.max(st.from, skillNow) or st.from)
      local crafts = settings().buffer and b or a
      local r = ns.plans.recipe(rt.skill, st.spell)
      if crafts and crafts > 0 and ns.craftList.atLeast(st.spell, crafts) then
        n = n + 1
        said[#said + 1] = ("%d %s"):format(crafts, r and r.name or ("spell " .. st.spell))
      end
    end
  end
  if n > 0 then
    ns.print(("in your crafting plan \"%s\": %s. Craft next in your profession window crafts them."):format(
      ns.craftList.planName(), table.concat(said, ", ")))
  end
  return n
end

---------------------------------------------------------------------------------------------------------------------
-- The window

local function text(parent, size, color, justify)
  local fs = UI.Text(parent, size, color)
  fs:SetWordWrap(false)
  if justify then fs:SetJustifyH(justify) end
  return fs
end

local function textWidth(fs)
  return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
end

-- the first of the texts (nils skipped) that fits in room; the last one otherwise (the string cuts it off)
local function fitText(fs, room, texts)
  local last
  for k = 1, table.maxn(texts) do
    local t = texts[k]
    if t then
      last = t
      fs:SetText(t)
      if room <= 0 or textWidth(fs) <= room then return t end
    end
  end
  return last
end
G.fitText = fitText

local function smallButton(parent, label, onClick, width)
  local b = UI.Button(parent, label, onClick, width or 44)
  b:SetHeight(18)
  U.SetFont(b.label, T.fontSmall)
  return b
end

-- the tooltip of a shopping or bags row: the item, where you have it, its price and where to buy it, the choice
local function itemTooltip(self, row)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  pcall(GameTooltip.SetItemByID, GameTooltip, row.id)
  local h = ns.stock.have(row.id)
  GameTooltip:AddLine(("Need %d: %d in bags, %d in bank%s, %d on other characters"):format(row.need, h.bags, h.bank,
    (h.mail or 0) > 0 and (", " .. h.mail .. " in the mail") or "", h.alts), 1, 0.82, 0)
  for k, c in ipairs(h.byChar) do if k <= 4 then GameTooltip:AddLine(("  %d on %s"):format(c.n, ns.stock.who(c)), 0.7, 0.7, 0.7) end end
  if h.bank > 0 or #h.byChar > 0 then
    GameTooltip:AddLine("Bank as of your last visit there; other characters as of their last login.", 0.55, 0.58, 0.64, true)
  end
  -- a shopping row: what you own is never bought, only the part still short
  if row.mode ~= "bags" and not settings().noOwn and row.have > 0 then
    local e = row.e or {}
    GameTooltip:AddLine(row.short > 0 and ("You have %d: only the %d short %s."):format(row.have, row.short,
      e.make and "are made" or "are priced") or "You have them all: nothing to buy.", 0.4, 0.81, 0.53, true)
  end
  if settings().noOwn then GameTooltip:AddLine("\"Buy everything for the route\" is on: only your bags count.", 0.7, 0.7, 0.7, true) end
  local e = row.e or {}
  if e.make then
    GameTooltip:AddLine(("Make it: %s. Crafted %s each%s."):format(e.make.name or "its recipe", ns.money(e.craftU),
      e.buyU and (", ready-made " .. ns.money(e.buyU)) or ""), 0.8, 0.8, 0.8, true)
    if e.buyU then GameTooltip:AddLine("Click: buy it ready-made instead.", 0.55, 0.58, 0.64, true) end
  else
    local p, how, src = ns.prices.unit(row.id)
    GameTooltip:AddLine(p and ("%s each (%s)"):format(ns.money(p), how == "vendor" and "vendor" or src)
      or "No price yet: not in the last auction house scan, and no vendor sells it.", 0.8, 0.8, 0.8, true)
    if how == "vendor" then
      local _, vname, zone = ns.plans.vendorOf(row.id)
      if vname then GameTooltip:AddLine(("Nearest vendor: %s, %s"):format(vname, zone), 0.8, 0.8, 0.8) end
    end
    if e.buying then
      local save = G.saving(e)
      GameTooltip:AddLine(save and ("Click: make it yourself instead, %s each, saves %s. More crafting and more items to carry."):format(ns.money(e.craftU), ns.money(save))
        or ("Click: make it yourself instead (crafted %s each)."):format(ns.money(e.craftU)), 0.55, 0.58, 0.64, true)
    end
  end
  GameTooltip:Show()
end

-- what making a bought item yourself would save on what you still need; nil when it saves nothing
function G.saving(e)
  if not (e and e.buying and e.craftU and e.price and e.short and e.short > 0) then return nil end
  local save = math.floor((e.price - e.craftU) * e.short)
  return save > 0 and save or nil
end

local function makeRow(f, i)
  local r = CreateFrame("Button", nil, f.list)
  r:SetHeight(ROW)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
  r:SetPoint("RIGHT", 0, 0)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.hl = U.Round(r, 4, "BACKGROUND")
  r.hl:SetAllPoints(r)
  r.hl:SetVertexColor(rgba(T.surface))
  r.hl:Hide()
  r.tick = r:CreateTexture(nil, "ARTWORK")
  r.tick:SetSize(12, 12)
  r.tick:SetPoint("LEFT", 2, 0)
  UI.SetIcon(r.tick, "check")
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 16)
  r.icon:SetPoint("LEFT", 18, 0)
  r.right = text(r, T.fontSmall + 1, T.text, "RIGHT")
  r.right:SetPoint("RIGHT", -4, 0)
  r.map = smallButton(r, "Map", function(self) if self.npcs then local id = ns.map.nearest(self.npcs); if id then ns.map.pin(id) else ns.print("no one for your side in the data.") end end end)
  r.map:SetPoint("RIGHT", -2, 0)
  -- "Buy" at an open merchant that sells it: what the route still lacks, in whole packs
  r.buy = smallButton(r, "Buy", function(self)
    if not self.id then return end
    local calls, why = ns.merchant.buyItem(self.id, self.n)
    if calls then ns.print(("bought %d %s."):format(self.n, (ns.itemInfo(self.id)))) else ns.print("nothing bought: " .. tostring(why) .. ".") end
    G.render()
  end)
  r.buy:SetPoint("RIGHT", -2, 0)
  r.name = text(r, T.font, T.text)
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
  r:SetScript("OnEnter", function(self)
    local row = self.row
    if not row then return end
    if row.kind == "item" or row.kind == "step" or row.kind == "learn" then self.hl:Show() end
    if row.kind == "item" then
      itemTooltip(self, row)
    elseif row.kind == "learn" then
      local l = row.l
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      if l.item then pcall(GameTooltip.SetItemByID, GameTooltip, l.item) else GameTooltip:AddLine(l.r.name, 1, 1, 1) end
      GameTooltip:AddLine(ns.options.learnLine(l), 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    elseif row.kind == "step" then
      local lines = ns.options.rowTooltip({ kind = "step", st = row.st }, skillOf())
      if lines then
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        for li, l in ipairs(lines) do if li == 1 then GameTooltip:AddLine(l, 1, 1, 1) else GameTooltip:AddLine(l, nil, nil, nil, true) end end
        GameTooltip:AddLine("Click: show it in your profession window. Right-click: done / not done.", 0.55, 0.58, 0.64, true)
        GameTooltip:AddLine("Shift+right-click: not this one, find me another recipe.", 0.55, 0.58, 0.64, true)
        GameTooltip:Show()
      end
    elseif row.kind == "note" and row.errand then
      errandTooltip(self, row)
    elseif row.kind == "note" and row.skipped then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(row.text, 1, 1, 1)
      GameTooltip:AddLine("Left out of your route. Shift+right-click: use it again.", 0.55, 0.58, 0.64, true)
      GameTooltip:Show()
    elseif row.kind == "train" or row.kind == "tool" then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(ns.options.rowTitle(row, skillOf()), 1, 1, 1)
      GameTooltip:AddLine(ns.options.rowDetail(row, skillOf()), nil, nil, nil, true)
      GameTooltip:Show()
    end
  end)
  r:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self, button)
    local row = self.row
    if not row then return end
    if row.kind == "item" then
      local e = row.e
      if button ~= "RightButton" and e and ((e.make and e.buyU) or e.buying) then G.toggleMake(e) end
      return
    end
    if row.kind == "note" and row.skipped then
      if button == "RightButton" and IsShiftKeyDown() then
        ns.plans.skip(route().skill, row.skipped, false)
        G.render()
      end
      return
    end
    if row.kind ~= "step" then return end
    if button ~= "RightButton" and ns.browser.modifiedClick(ns.plans.recipe(skillOf(), row.st.spell)) then return end
    if button == "RightButton" and IsShiftKeyDown() then
      local r = ns.plans.recipe(skillOf(), row.st.spell)
      local rt, why = ns.plans.skip(route().skill, row.st.spell, true)
      if rt then ns.print(("left out %s; the route now uses other recipes. Shift+right-click it under \"Left out\" to bring it back."):format(r and r.name or "that recipe"))
      else ns.print("couldn't plan a new route: " .. tostring(why)) end
      G.render()
      return
    end
    if button == "RightButton" then
      local d = EverlookCraftChar.done
      d[route().skill] = d[route().skill] or {}
      d[route().skill][row.i] = not d[route().skill][row.i] or nil
      G.render()
    else
      G.select(row.st)
    end
  end)
  return r
end

-- put the Map (or Buy) button on a row, the right text left of it
local function withButton(r, b)
  b:Show()
  r.right:ClearAllPoints()
  r.right:SetPoint("RIGHT", b, "LEFT", -6, 0)
end

-- the room a row's name has: from right of the icon to left of the right text (and the Map or Buy button)
local function nameRoom(r)
  local edge = (r:GetWidth() or 0) - 4
  for _, b in ipairs({ r.map, r.buy }) do
    if b:IsShown() then edge = (r:GetWidth() or 0) - 2 - (b:GetWidth() or 0) - 6 end
  end
  local rw = (r.right:GetText() or "") ~= "" and (textWidth(r.right) + 6) or 0
  return edge - rw - (18 + 16 + 6)
end

local function paintRow(r, row, rt, skillNow)
  r.row = row
  -- rows are reused while scrolling: the highlight is set fresh every time (the current step, or the row under the mouse)
  r.hl:SetShown(row.current or (r:IsMouseOver() and (row.kind == "item" or row.kind == "step" or row.kind == "learn")) or false)
  r.map:Hide()
  r.map.npcs = nil
  r.buy:Hide()
  r.buy.id = nil
  r.tick:Hide()
  r.icon:Show()
  r.icon:SetVertexColor(1, 1, 1)
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.name:SetTextColor(rgba(T.text))
  r.right:SetText("")
  r.right:ClearAllPoints()
  r.right:SetPoint("RIGHT", -4, 0)
  if row.kind == "head" then
    r.icon:Hide()
    r.name:SetPoint("LEFT", 18, 0)
    U.SetFont(r.name, T.fontSmall + 1)
    r.name:SetText(row.text:upper())
    r.name:SetTextColor(rgba(row.done and T.ok or T.gold))
    r.right:SetText(row.right or "")
    r.tick:SetShown(row.done)
    r.tick:SetVertexColor(rgba(T.ok))
    return
  end
  U.SetFont(r.name, T.font)
  if row.kind == "note" then
    r.icon:Hide()
    r.name:SetPoint("LEFT", 18, 0)
    r.name:SetText(row.text)
    r.name:SetTextColor(rgba(row.warn and T.danger or T.muted))
    return
  end
  if row.kind == "item" then
    local name, icon, q = ns.itemInfo(row.id)
    r.icon:SetTexture(icon)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local ok = row.have >= row.need
    r.tick:SetShown(ok)
    r.tick:SetVertexColor(rgba(T.ok))
    local count = ("%s%d / %d|r"):format(ok and "|cff62cf88" or "|cffe8eaef", math.min(row.have, row.need), row.need)
    local label = ("|cff%s%s|r"):format(ns.qualityColor(q), name)
    if row.mode == "make" then
      r.right:SetText(count)
      r.name:SetText("Make " .. label)
    elseif row.mode == "bags" then
      r.right:SetText(count)
      -- where the rest is, so you know to visit the bank or mail it over: "18 in bank, 10 on Isa"; too long for the
      -- row: fewer characters by name ("+2 more"), so the line never cuts off mid-word
      local function at(k) local t = G.whereText(row.fetch, k) return t and (label .. "  |cff8d94a3" .. t .. "|r") or nil end
      if row.where then fitText(r.name, nameRoom(r), { label .. "  |cff8d94a3" .. row.where .. "|r", at(1), at(0) })
      else r.name:SetText(label) end
    else
      local e = row.e
      local where = row.mode == "ah" and "AH" or row.mode == "vendor" and "vendor" or "find"
      -- bought, but you could make it for less: offered, your call (a click switches it)
      local save = G.saving(e)
      r.right:SetText(ok and count or ("%s  %s"):format(count, e.price and ns.money(e.price * row.short) or ns.money(nil)))
      if not ok and row.mode == "vendor" then
        if ns.merchant and ns.merchant.sells(row.id) then
          r.buy.id, r.buy.n = row.id, row.short
          withButton(r, r.buy)
        else
          local it = ns.DATA.items[row.id]
          if it and #it[7] > 0 then r.map.npcs = it[7]; withButton(r, r.map) end
        end
      end
      -- never under the right column: the saving shrinks to a green "make" (the tooltip says how much), then the
      -- where goes, then the name is cut off
      local w = "  |cff8d94a3" .. where .. "|r"
      fitText(r.name, nameRoom(r), {
        label .. w .. (save and ("  |cff62cf88make it: save %s|r"):format(ns.money(save)) or ""),
        save and (label .. w .. "  |cff62cf88make|r") or nil,
        save and (label .. "  |cff62cf88make|r") or nil,
        label .. w,
        label,
      })
    end
    return
  end
  if row.kind == "learn" then
    local l = row.l
    UI.SetIcon(r.icon, "scroll")
    r.icon:SetVertexColor(rgba(T.gold))
    r.name:SetText(("Learn %s"):format(l.r.name))
    r.right:SetText(l.how == "teacher" and "" or ns.money(l.price))
    local npcs = ns.options.learnNpcs(l, rt.skill)
    if npcs then r.map.npcs = npcs; withButton(r, r.map) end
    return
  end
  if row.kind == "train" or row.kind == "tool" then
    local title = ns.options.rowTitle(row, rt.skill)
    if row.kind == "train" then
      UI.SetIcon(r.icon, "book")
      r.icon:SetVertexColor(rgba(T.gold))
      local lvl = row.tr.level and (plain(try(UnitLevel, "player")) or 0) < row.tr.level
      r.name:SetText(title .. ("  |cff8d94a3at %d|r"):format(row.tr.at) .. (lvl and ("  |cffe06060level %d|r"):format(row.tr.level) or ""))
      r.right:SetText(ns.money(row.tr.fee))
    else
      local _, icon = ns.itemInfo(row.tl.item or 0)
      r.icon:SetTexture(icon)
      r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      r.name:SetText(title)
      r.right:SetText(row.tl.kind == "buy" and ns.money(row.tl.price) or "")
    end
    local passed = row.passed or row.have
    r.name:SetTextColor(rgba(passed and T.muted or T.gold))
    local npcs = not passed and ns.options.rowNpcs(row, rt.skill)
    if npcs then r.map.npcs = npcs; withButton(r, r.map) end
    r.tick:SetShown(passed and true or false)
    r.tick:SetVertexColor(rgba(T.ok))
    return
  end
  -- a step
  local st = row.st
  local rec = ns.plans.recipe(rt.skill, st.spell)
  r.icon:SetTexture(ns.recipeIcon(rec))
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local col = rec and ns.widgets.colorCode(ns.colorAt(rec, math.max(st.from, skillNow or 0))) or "|cffffffff"
  if row.done then col = "|cff8d94a3" end -- a step you finished is all grey: colour is for what is still ahead
  -- the skill it takes you from and to: "185-215  Elixir of Agility", then how many to craft
  r.name:SetText(("%s%d\226\128\147%d|r  %s"):format(col, st.from, st.to, rec and rec.name or "?"))
  if row.done then r.name:SetTextColor(rgba(T.muted)) end
  local left, left90 = ns.plans.craftsLeft(rt, st, skillNow)
  local made = not row.done and G.made(rt, st) or 0
  r.right:SetText(row.done and "done" or made > 0 and ("made %d \194\183 ~%d left"):format(made, left)
    or (settings().buffer and left90 > left) and ("craft ~%dx, buy %d"):format(left, left90) or ("craft ~%dx"):format(left))
  r.tick:SetShown(row.done)
  r.tick:SetVertexColor(rgba(T.ok))
end

local function makeFrame()
  if G.frame then return G.frame end
  T = UI.MakeTheme(ns.ACCENT)
  local f = CreateFrame("Frame", "EverlookCraftGuide", UIParent)
  f.eluiTheme = T
  f:SetWidth(W)
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  -- moving: the family's own mover (EverlookUI 30). The guide is held by its top left corner, so it never jumps
  -- when its height follows the steps
  UI.Movable(f, { name = "Crafting: guide", canMove = function() return not settings().guideLocked end,
    onMoved = function(self)
      local p, _, rp, x, y = self:GetPoint()
      EverlookCraftDB.guidePos = { p, rp, x, y }
    end })
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    G.offset = math.max(0, G.offset - delta * 3)
    G.render()
  end)
  UI.WindowChrome(f, T)
  -- the title bar: the guide's name, the gear to the planner, close
  UI.TitleBar(f, { title = "Skill-up guide", icon = "hammer", onGear = function() ns.app:Open("planner") end,
    gearTip = "Planner", gearDesc = "The route, its costs and the guide's settings." })
  f.gear = f.eluiGear
  -- count again now: your bags (and, with EverlookDB Auctions, its store), then the guide redrawn. The route stays;
  -- Start over plans a new one
  f.refresh = UI.IconButton(f, "refresh", "Refresh", function() G.refresh() end, 22, "R")
  f.refresh.tipBody = "Counts your bags again and updates have / need now. The route stays the same (Start over plans a new one). The guide also updates by itself a moment after your bags change."
  f.titleBar:AddRight(f.refresh, 2)
  f.sub = text(f, T.fontSmall + 1, T.muted)
  f.sub:SetPoint("TOPLEFT", PAD + 2, -34)
  f.sub:SetPoint("RIGHT", -PAD, 0)
  f.bar = ns.widgets.SkillBar(f, W - 2 * PAD - 4, T, 8)
  f.bar:SetPoint("TOPLEFT", PAD + 2, -52)

  -- the current step card
  f.card = CreateFrame("Frame", nil, f)
  f.card:SetPoint("TOPLEFT", PAD, -80)
  f.card:SetPoint("RIGHT", -PAD, 0)
  f.card:SetHeight(92)
  f.card.fill, f.card.edge = U.RoundBox(f.card, 6, T.card, T.divider)
  f.card.icon = f.card:CreateTexture(nil, "ARTWORK")
  f.card.icon:SetSize(30, 30)
  f.card.icon:SetPoint("TOPLEFT", 10, -10)
  f.card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  -- what the card is: the next thing to craft for a skill-up, from your last plan (top right, small)
  f.card.what = text(f.card, T.fontSmall, T.muted)
  f.card.what:SetPoint("TOPRIGHT", -10, -11)
  f.card.what:SetJustifyH("RIGHT")
  f.card.name = text(f.card, T.font + 1, T.text)
  f.card.name:SetPoint("TOPLEFT", f.card.icon, "TOPRIGHT", 8, -1)
  f.card.name:SetPoint("RIGHT", -10, 0)  -- the name wins; the small note hides when they would overlap (render)
  f.card.info = text(f.card, T.fontSmall + 1, T.muted)
  f.card.info:SetPoint("TOPLEFT", f.card.name, "BOTTOMLEFT", 0, -4)
  f.card.info:SetPoint("RIGHT", -10, 0)
  f.card.bar = ns.widgets.SkillBar(f.card, W - 2 * PAD - 20, T, 6, true)
  f.card.bar:SetPoint("TOPLEFT", 10, -48)
  f.card.go = UI.Button(f.card, "Show recipe", function() local _, st = G.currentStep(); if st then G.select(st) end end, 120, "accent")
  f.card.go:SetHeight(22)
  f.card.go:SetPoint("BOTTOMRIGHT", -8, 8)
  UI.Tooltip(f.card.go, "Show recipe", "Selects this step's recipe in your profession window (opens it when the game allows). Then press the game's Create.")
  f.card.left = text(f.card, T.fontSmall + 1, T.text)
  f.card.left:SetPoint("LEFT", f.card, "BOTTOMLEFT", 10, 19)
  f.card.left:SetPoint("RIGHT", f.card.go, "LEFT", -8, 0)

  f.list = CreateFrame("Frame", nil, f)
  f.list:SetPoint("TOPLEFT", PAD, -182)
  f.list:SetPoint("RIGHT", -PAD, 0)
  f.rows = {}
  -- the shared scroll bar: drag the thumb, or click above or below it to jump a page
  if UI.ScrollBar then
    f.track = UI.ScrollBar(f, {
      state = function() return G.offset, G.maxOff or 0, G.share or 1 end,
      set = function(v)
        local o = math.max(0, math.min(G.maxOff or 0, math.floor((tonumber(v) or 0) + 0.5)))
        if o ~= G.offset then G.offset = o; G.render() end
      end,
      page = function() return math.max(1, (G.shown or 1) - 1) end,
    })
    f.track:SetPoint("TOPLEFT", f.list, "TOPRIGHT", 1, 0)
  else
    f.track = f:CreateTexture(nil, "ARTWORK")
    f.track:SetWidth(3)
    f.track:SetPoint("TOPLEFT", f.list, "TOPRIGHT", 5, 0)
    f.track:SetColorTexture(1, 1, 1, 0.06)
    f.thumb = f:CreateTexture(nil, "OVERLAY")
    f.thumb:SetWidth(3)
    f.thumb:SetColorTexture(rgba(T.muted))
    f.thumb:Hide()
  end
  f.track:Hide()
  f.hint = text(f, T.fontSmall, T.muted)
  f.hint:SetPoint("BOTTOMLEFT", PAD + 2, 34)
  f.hint:SetPoint("RIGHT", -PAD, 0)
  f.hint:SetText("Right-click a step: done / not done. Shift+right-click: find another recipe.")
  -- what is left to buy at the auction house, as a shopping list there (EverlookDB Auctions, else Auctionator)
  f.send = UI.Button(f, "Add to shopping list", function() G.send() end, 146)
  f.send:SetHeight(20)
  U.SetFont(f.send.label, T.fontSmall)
  f.send:SetPoint("BOTTOMRIGHT", -PAD, 8)
  UI.Tooltip(f.send, "Add to shopping list", "Puts what the route still needs from the auction house on a shopping list in EverlookDB Auctions (else Auctionator), with the amounts.")
  f.queue = UI.Button(f, "Queue next steps", function() G.queueNext(3) end, 124)
  f.queue:SetHeight(20)
  U.SetFont(f.queue.label, T.fontSmall)
  f.queue:SetPoint("BOTTOMRIGHT", f.send, "BOTTOMLEFT", -6, 0)
  UI.Tooltip(f.queue, "Queue next steps", "Puts this step and the next two in your crafting queue, with the crafts each still takes. Then Craft next in your profession window crafts them, one click at a time.")

  -- start from scratch: a second click within 4 seconds does it (Undo in the planner brings the old route back)
  f.reset = UI.Button(f, "Start over", function(self)
    local b = f.reset
    if not b.armed or GetTime() - b.armed > 4 then
      b.armed = GetTime()
      b:SetText("Sure? Click")
      C_Timer.After(4, function() if b.armed and GetTime() - b.armed >= 4 then b.armed = nil; b:SetText("Start over") end end)
      return
    end
    b.armed = nil
    b:SetText("Start over")
    local skill = skillOf()
    local route, err = ns.plans.startOver(skill)
    if route then ns.print("a fresh route from your skill now; the old one is gone (Undo in the planner brings it back).")
    else ns.print(err or "couldn't work out a new route") end
    G.render()
  end, 84)
  f.reset:SetHeight(20)
  U.SetFont(f.reset.label, T.fontSmall)
  f.reset:SetPoint("BOTTOMLEFT", PAD, 8)
  UI.Tooltip(f.reset, "Start over", "Throws this route away: its marks, the recipes you swapped out and its shopping list. Works out a fresh route from your skill now with today's prices. Click twice. Undo in the planner brings the old one back.")

  -- no route yet: one button to the planner
  f.plan = UI.Button(f, "Plan a profession", function() ns.openPlanner() end, 150, "accent")
  f.plan:SetHeight(22)
  f.plan:SetPoint("TOPLEFT", PAD + 2, -60)
  UI.Tooltip(f.plan, "Plan a profession", "Opens the planner: pick a profession and a target, and the guide walks the cheapest route.")
  f.plan:Hide()

  UI.CloseOnEscape(f)
  local pos = EverlookCraftDB and EverlookCraftDB.guidePos
  if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 40) end
  f:Hide()
  G.frame = f
  G.applyScale()
  -- a place the game's mover saved by another corner: by its top left from now on (the guide's height follows its steps)
  if pos then UI.HoldTopLeft(f) end
  return f
end

function G.applyScale()
  if G.frame then G.frame:SetScale(settings().guideScale or 1) end
end

function G.currentStep()
  local rt = route()
  if not rt then return nil end
  local skillNow = ns.plans.skillNow(rt.skill)
  local i, st = ns.plans.currentStep(rt, skillNow)
  return i, st, rt, skillNow
end

-- select a step's recipe in the profession window; say what to craft either way
function G.select(st)
  local rt = route()
  if not rt then return end
  local rec = ns.plans.recipe(rt.skill, st.spell)
  local name = rec and rec.name or ("spell " .. st.spell)
  local left = ns.plans.craftsLeft(rt, st, ns.plans.skillNow(rt.skill))
  local ok = false
  local TS = C_TradeSkillUI
  if TS and TS.OpenRecipe then ok = pcall(TS.OpenRecipe, st.spell) end
  if not ok and TS and TS.SetRecipeItemNameFilter and ProfessionsFrame and ProfessionsFrame:IsShown() then
    ok = pcall(TS.SetRecipeItemNameFilter, name)
  end
  ns.print(("craft %d x %s%s."):format(left, name, ok and "" or (" in your " .. ns.profName(rt.skill) .. " window")))
end

function G.render()
  local f = G.frame
  if not f or not f:IsShown() then return end
  G.renders = G.renders + 1
  local rt = route()
  if not rt then
    f.titleBar:SetTitle("Skill-up guide")
    f.sub:SetText("No route yet. Plan one and this guide walks it with you.")
    f.card:Hide()
    for _, r in ipairs(f.rows) do r:Hide() end
    f.queue:SetUsable(false)
    f.reset:Hide()
    f.plan:Show()
    f:SetHeight(134)
    return
  end
  f.plan:Hide()
  local skillNow = ns.plans.skillNow(rt.skill)
  f.titleBar:SetTitle(ns.profName(rt.skill) .. " guide")
  local ci, cst = ns.plans.currentStep(rt, skillNow)
  -- a route for a profession this character hasn't learned (yet): said so, not "Skill ?"
  -- when this route was planned, so Start over shows: "new route at 11:10" for an hour (green), then its date
  local planned = ""
  if rt.at and date and time then
    local age = time() - rt.at
    planned = age < 3600 and ("  \194\183  |cff6fd16fnew route at %s|r"):format(date("%H:%M", rt.at))
      or ("  \194\183  planned %s"):format((date("%d %b", rt.at):gsub("^0", "")))
  end
  f.sub:SetText(("%s %d  \194\183  %s%s"):format(skillNow and ("Skill " .. skillNow .. " /") or "Not learned yet, route to", rt.to,
    ci and ("step %d of %d"):format(ci, #rt.steps) or (rt.stall and "route stops at " .. rt.stall or "done!"), planned))
  f.bar:Set(skillNow or rt.from, 0, rt.to)

  -- the current step
  local card = f.card
  if cst then
    card:Show()
    local rec = ns.plans.recipe(rt.skill, cst.spell)
    card.icon:SetTexture(ns.recipeIcon(rec))
    card.name:SetText(rec and rec.name or "?")
    -- it moves on by itself when your skill passes the step's end, or when you plan again
    local when = rt.at and date and date("%d %b", rt.at)
    card.what:SetText("Craft this next to level up  \194\183  " .. (when and ("from your plan of " .. (when:gsub("^0", ""))) or "from your plan"))
    local function wide(fs) return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() end
    local room = (card:GetWidth() or 0) - 10 - 30 - 8 - 10
    card.what:Show()
    if wide(card.name) + 12 + wide(card.what) > room then
      card.what:SetText("next")
      card.what:SetShown(wide(card.name) + 12 + wide(card.what) <= room)
    end
    local s = math.max(cst.from, skillNow or cst.from)
    local chance = rec and ns.planner.chance(rec, s) or 0
    local cname = rec and ns.colorAt(rec, s) or "gray"
    card.info:SetText(("%d\226\128\147%d  \194\183  %s%d%% skill-up now (%s)|r%s"):format(cst.from, cst.to, ns.widgets.colorCode(cname),
      math.floor(chance * 100 + 0.5), cname, rec and not rec.learnKnown and "  \194\183  learn ~" .. rec.learn or ""))
    card.bar:Set(s, cst.from, cst.to)
    local n, n90 = ns.plans.craftsLeft(rt, cst, skillNow)
    local made = G.made(rt, cst)
    -- one line left of Show recipe: the long wording while it fits, then shorter ones (never under the button)
    local pre = made > 0 and ("|cffffffffMade %d|r  \194\183  "):format(made) or ""
    local safe = n90 > n and settings().buffer
    fitText(card.left, (card:GetWidth() or 0) - 10 - 8 - (card.go:GetWidth() or 0) - 8, {
      pre .. (safe and ("~%d crafts left, buy for %d to be safe"):format(n, n90) or ("~%d crafts left"):format(n)),
      safe and (pre .. ("~%d crafts left, buy %d"):format(n, n90)) or nil,
      safe and (pre .. ("~%d left, buy %d"):format(n, n90)) or nil,
      pre .. ("~%d left"):format(n),
    })
  else
    card:Hide()
  end

  local rows = G.rows(rt, skillNow)
  local max = settings().guideRows or 18
  -- scrolled into a section, its heading stays on top (it takes a row, so the end is one row further)
  local maxOff = #rows - max
  if maxOff > 0 then maxOff = maxOff + 1 end
  G.offset = math.max(0, math.min(G.offset, maxOff))
  local top = cst and -182 or -80
  f.list:ClearAllPoints()
  f.list:SetPoint("TOPLEFT", PAD, top)
  f.list:SetPoint("RIGHT", -PAD, 0)
  local shown = math.min(max, #rows)
  local view, first = {}, G.offset + 1
  if G.offset > 0 and rows[first] and rows[first].kind ~= "head" then
    for j = first - 1, 1, -1 do
      if rows[j].kind == "head" then view[1] = rows[j] break end
    end
  end
  for j = first, #rows do
    if #view >= shown then break end
    view[#view + 1] = rows[j]
  end
  for i = 1, shown do
    local r = f.rows[i] or makeRow(f, i)
    f.rows[i] = r
    if view[i] then paintRow(r, view[i], rt, skillNow) end
    r:SetShown(view[i] ~= nil)
  end
  G.view = view
  -- a thin scrollbar when there is more than fits
  G.maxOff, G.shown, G.share = (#rows > max and maxOff > 0) and maxOff or 0, shown, #rows > 0 and max / #rows or 1
  if f.track.Update then
    f.track:SetHeight(shown * ROW)
    f.track:Update()
  elseif #rows > max and maxOff > 0 then
    local h = shown * ROW
    local th = math.max(16, math.floor(h * max / #rows))
    f.track:SetHeight(h)
    f.thumb:SetHeight(th)
    f.thumb:ClearAllPoints()
    f.thumb:SetPoint("TOP", f.track, "TOP", 0, -math.floor((h - th) * G.offset / maxOff + 0.5))
    f.track:Show(); f.thumb:Show()
  else
    f.track:Hide(); f.thumb:Hide()
  end
  for i = shown + 1, #f.rows do f.rows[i]:Hide() end
  f.list:SetHeight(shown * ROW)
  f:SetHeight(-top + shown * ROW + 56)
  local items = G.shop and ns.plans.auctionItems(G.shop) or {}
  f.send:SetShown(ns.craftList.shoppingTarget() ~= nil)
  f.queue:ClearAllPoints()
  if f.send:IsShown() then f.queue:SetPoint("BOTTOMRIGHT", f.send, "BOTTOMLEFT", -6, 0) else f.queue:SetPoint("BOTTOMRIGHT", -PAD, 8) end
  f.queue:SetUsable(cst ~= nil)
  f.reset:SetShown(route() ~= nil)
  f.send:SetUsable(#items > 0)
end

function G.open(skill)
  if skill then G.skill = skill end
  local f = makeFrame()
  f:Show()
  G.render()
end

-- Refresh: count this character's bags now (the 2 second wait after a bag change skipped) and redraw. With a shared
-- inventory (EverlookDB Auctions or Inventory) its own count is used, already kept up to date. Have / need, the
-- errands and the costs follow; the route is kept.
function G.refresh()
  local n = G.renders
  if ns.stock and ns.stock.readBags then ns.stock.readBags() end -- redraws through ns.onStock when it counted
  if G.renders == n then G.render() end
end

function G.toggle()
  local f = makeFrame()
  if f:IsShown() then f:Hide() else G.open() end
end

-- keep it live: skill-ups, bags, scans
local function live()
  if G.frame and G.frame:IsShown() then G.render() end
end
local prevSkills, prevStock, prevRoute = ns.onSkills, ns.onStock, ns.onRoute
ns.onSkills = function() if prevSkills then prevSkills() end live() end
ns.onStock = function() if prevStock then prevStock() end live() end
ns.onRoute = function(skill) if prevRoute then prevRoute(skill) end G.skill = skill; live() end
local prevScanned = ns.onScanned
ns.onScanned = function(skill)
  if prevScanned then prevScanned(skill) end
  if settings().autoGuide and ns.plans.saved(skill) and not (G.frame and G.frame:IsShown()) then G.open(skill) end
  live()
end
-- How many you've made on a step: counted per character as you craft the current step's recipe
-- (EverlookCraftChar.made["skill:spell:from"]), shown until the step ticks off.
function G.madeKey(rt, st) return ("%s:%s:%s"):format(tostring(rt.skill), tostring(st.spell), tostring(st.from)) end
function G.made(rt, st)
  local m = EverlookCraftChar and EverlookCraftChar.made
  return m and m[G.madeKey(rt, st)] or 0
end
function G.countCraft(spell)
  if not (EverlookCraftChar and EverlookCraftChar.routes) then return false end
  local counted = false
  for skill, rt in pairs(EverlookCraftChar.routes) do
    local _, st = ns.plans.currentStep(rt, (ns.plans.skillNow(skill)))
    if st and st.spell == spell then
      EverlookCraftChar.made = EverlookCraftChar.made or {}
      local k = G.madeKey(rt, st)
      EverlookCraftChar.made[k] = (EverlookCraftChar.made[k] or 0) + 1
      counted = true
    end
  end
  return counted
end
ns.on("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spell)
  if unit ~= "player" or (issecretvalue and issecretvalue(spell)) then return end
  if G.countCraft(spell) and G.frame and G.frame:IsShown() then G.render() end
end)
ns.on("CHAT_MSG_SKILL", function()
  if not EverlookCraftDB then return end
  C_Timer.After(0.2, function() ns.scan.updateSkills(); live() end)
end)
-- a merchant opens or closes (the Buy buttons), a recipe is learned at a trainer (the Learn rows tick)
for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "LEARNED_SPELL_IN_SKILL_LINE", "NEW_RECIPE_LEARNED" }) do
  ns.on(e, function() if C_Timer and C_Timer.After then C_Timer.After(0.5, live) end end)
end
