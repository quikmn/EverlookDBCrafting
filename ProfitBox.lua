-- Under the name of the recipe selected in the profession window: what its materials cost to buy and what what it
-- makes sells for at the auction house after the 5% cut, from the newest prices there are (EverlookDB Auctions' last
-- scan, else Auctionator). A material a vendor sells for less counts at the vendor price. Hover for each price.
-- Only a fontstring box of our own on the game's recipe form, refreshed after the game's Init: nothing protected.
local _, ns = ...
local try, plain = ns.try, ns.plain

local B = {}
ns.profitBox = B

ns.DEFAULTS.settings.profitBox = true

local box

local function where(how) return how == "vendor" and "vendor" or "auction house" end

local function ago(sec)
  sec = tonumber(sec)
  if not sec then return nil end
  if sec < 3600 then return ("%d min old"):format(math.max(1, math.floor(sec / 60))) end
  if sec < 86400 then return ("%d h old"):format(math.floor(sec / 3600)) end
  return ("%d days old"):format(math.floor(sec / 86400))
end

-- { buy, buyMissing, sell, product, yield, lines = { tooltip lines } } for a recipe ID, or nil
function B.figures(recipeID)
  local Pr = ns.prices
  local r = ns.recipeBySpell(recipeID)
  local mats = ns.profColors and ns.profColors.reagents(recipeID)
  if not mats or #mats == 0 then return nil end
  local out = { buy = 0, buyMissing = 0, lines = {} }
  local oldest
  for _, m in ipairs(mats) do
    local id, n = m[1], m[2]
    local unit, how, _, age = Pr.unit(id)
    local name = ns.itemInfo and ns.itemInfo(id) or ("item " .. id)
    if unit then
      out.buy = out.buy + unit * n
      out.lines[#out.lines + 1] = { ("%d x %s"):format(n, name), ns.money(unit * n) .. " |cff8d94a3" .. where(how) .. "|r" }
      if how == "ah" and age then oldest = math.max(oldest or 0, age) end
    else
      out.buyMissing = out.buyMissing + 1
      out.lines[#out.lines + 1] = { ("%d x %s"):format(n, name), "|cff8d94a3no price|r" }
    end
  end
  local product, yield = r and r.creates, r and r.yield or 1
  if not product or product == 0 then
    local T = C_TradeSkillUI
    local okS, sch = pcall(T and T.GetRecipeSchematic or error, recipeID, false)
    if okS and type(sch) == "table" then
      product = plain(sch.outputItemID)
      yield = plain(sch.quantityMin) or 1
    end
  end
  out.product, out.yield = product, math.max(1, yield or 1)
  if product and product ~= 0 then
    local p, _, age = Pr.ah(product)
    if p then
      out.sell = p * out.yield * (1 - Pr.AH_CUT)
      if age then oldest = math.max(oldest or 0, age) end
    end
  end
  out.age = ago(oldest)
  return out
end

local function make(form)
  local f = CreateFrame("Frame", nil, form)
  f:SetSize(260, 32)

  f.buy = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.buy:SetPoint("TOPLEFT", 0, 0)
  f.buy:SetJustifyH("LEFT")
  f.sell = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.sell:SetPoint("TOPLEFT", f.buy, "BOTTOMLEFT", 0, -3)
  f.sell:SetJustifyH("LEFT")
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(self)
    local x = self.figures
    if not x then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Auction house prices")
    for _, l in ipairs(x.lines) do GameTooltip:AddDoubleLine(l[1], l[2], 0.85, 0.85, 0.85, 1, 1, 1) end
    if x.sell then
      local name = ns.itemInfo and ns.itemInfo(x.product) or "it"
      GameTooltip:AddDoubleLine(("Sell %d x %s, less 5%%"):format(x.yield, name), ns.money(x.sell), 0.85, 0.85, 0.85, 1, 1, 1)
    end
    GameTooltip:AddLine("A material a vendor sells for less counts at the vendor price." ..
      (x.age and (" Prices: up to " .. x.age .. ".") or ""), 0.55, 0.58, 0.64, true)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return f
end

-- Under the recipe's name, and under the game's own lines there (the red "Requires Fermenter", its description) so
-- it never covers them.
local function shown(fs)
  if not (fs and fs.IsShown and fs:IsShown()) then return false end
  local t = fs.GetText and fs:GetText()
  return type(t) == "string" and t ~= ""
end
function B.place(form)
  if not box then return end
  box:ClearAllPoints()
  local below
  for _, key in ipairs({ "OutputText", "RequiredTools", "Description" }) do
    local fs = form[key]
    if key == "OutputText" and fs then below = fs elseif shown(fs) then below = fs end
  end
  if below then
    box:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -4)
  elseif form.OutputIcon then
    box:SetPoint("TOPLEFT", form.OutputIcon, "TOPRIGHT", 10, -22)
  else
    box:SetPoint("TOPLEFT", form, "TOPLEFT", 70, -45)
  end
end

function B.update(form, info)
  if not form then return end
  local on = ns.settings().profitBox ~= false
  local recipeID = info and plain(info.recipeID)
  if not recipeID and form.GetRecipeInfo then
    local cur = form:GetRecipeInfo()
    recipeID = cur and plain(cur.recipeID)
  end
  local x = on and recipeID and B.figures(recipeID)
  if not x then
    if box then box:Hide() end
    return
  end
  box = box or make(form)
  B.place(form)
  box.figures = x
  local buy = x.buyMissing > 0 and (ns.money(x.buy) .. " |cff8d94a3+ " .. x.buyMissing .. " without a price|r") or ns.money(x.buy)
  if x.buy == 0 and x.buyMissing > 0 then buy = "|cff8d94a3no prices yet|r" end
  box.buy:SetText("|cffc7c7cfBuy mats on AH for:|r  " .. buy)
  if x.sell then
    local diff = x.buyMissing == 0 and x.sell - x.buy or nil
    local tag = ""
    if diff then
      tag = diff >= 0 and ("  |cff3fc76f+" .. ns.money(diff, true) .. "|r") or ("  |cffe05555-" .. ns.money(-diff, true) .. "|r")
    end
    box.sell:SetText("|cffc7c7cfSell on AH after cut:|r  " .. ns.money(x.sell) .. tag)
  else
    box.sell:SetText("|cffc7c7cfSell on AH after cut:|r  |cff8d94a3not on the auction house|r")
  end
  box:Show()
end

---------------------------------------------------------------------------------------------------------------------
-- Best profit: a button over the recipe list opens the recipes you know in this profession, most profit per craft
-- first (what it sells for after the cut, less what its materials cost). Click one to select it; Esc or Close shuts it.

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local list
local ROWS, ROW_H = 14, 20

-- the known recipes of the open profession with both prices: { { id, name, profit, buy, sell } }, best first
function B.ranked()
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs) then return {} end
  local ok, ids = pcall(T.GetAllRecipeIDs)
  local out = {}
  for _, id in ipairs(ok and ids or {}) do
    id = plain(id)
    local okI, info = pcall(T.GetRecipeInfo, id)
    if okI and type(info) == "table" and plain(info.learned) then
      local x = B.figures(id)
      if x and x.sell and x.buyMissing == 0 then
        out[#out + 1] = { id = id, name = plain(info.name) or "?", profit = x.sell - x.buy, buy = x.buy, sell = x.sell }
      end
    end
  end
  table.sort(out, function(a, b) return a.profit > b.profit end)
  return out
end

local function makeList(anchor)
  local T = UI.MakeTheme(ns.ACCENT)
  local f = CreateFrame("Frame", "EverlookCraftProfitList", anchor)
  f.eluiTheme = T
  f:SetSize(290, 40 + ROWS * ROW_H + 34)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f.fill, f.edge = U.RoundBox(f, 6, T.bg, T.divider)
  f.title = UI.Text(f, T.font, T.text)
  f.title:SetPoint("TOPLEFT", 10, -9)
  f.title:SetText("Best profit per craft")
  f.note = UI.Text(f, T.font, T.dim or T.text)
  f.note:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  f.note:SetPoint("RIGHT", -10, 0)
  f.note:SetJustifyH("LEFT")
  f.rows = {}
  for i = 1, ROWS do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(270, ROW_H)
    b:SetPoint("TOPLEFT", 10, -40 - (i - 1) * ROW_H)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.06)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.name:SetPoint("LEFT", 2, 0)
    b.name:SetPoint("RIGHT", -92, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.profit = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.profit:SetPoint("RIGHT", -2, 0)
    b.profit:SetJustifyH("RIGHT")
    b:SetScript("OnClick", function(self)
      if not self.id then return end
      f:Hide()
      local TS = C_TradeSkillUI
      if TS and TS.OpenRecipe then pcall(TS.OpenRecipe, self.id) end
    end)
    b:SetScript("OnEnter", function(self)
      if not self.e then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(self.e.name)
      GameTooltip:AddDoubleLine("Buy mats on AH for", ns.money(self.e.buy), 0.85, 0.85, 0.85, 1, 1, 1)
      GameTooltip:AddDoubleLine("Sell on AH after cut", ns.money(self.e.sell), 0.85, 0.85, 0.85, 1, 1, 1)
      GameTooltip:AddLine("Click: select it", 0.55, 0.58, 0.64)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.rows[i] = b
  end
  f.close = ns.widgets.SmallButton(f, "Close", function() f:Hide() end, 80)
  f.close:SetPoint("BOTTOMRIGHT", -10, 8)
  UI.CloseOnEscape(f)
  f:Hide()
  return f
end

function B.toggleList(button)
  list = list or makeList(button)
  if list:IsShown() then list:Hide() return end
  local r = B.ranked()
  local n = 0
  for i, b in ipairs(list.rows) do
    local e = r[i]
    b.id, b.e = e and e.id, e
    if e then
      n = n + 1
      b.name:SetText(e.name)
      b.profit:SetText(e.profit >= 0 and ("|cff3fc76f+" .. ns.money(e.profit, true) .. "|r") or ("|cffe05555-" .. ns.money(-e.profit, true) .. "|r"))
      b:Show()
    else
      b:Hide()
    end
  end
  list.note:SetText(n > 0 and "Recipes you know, priced from your last auction scan." or
    "No recipe you know has prices for all its materials and for what it makes yet. Scan the auction house first.")
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -4)
  list:Show()
  if list.Raise then list:Raise() end
end

local function addButton(page)
  local rl = page.RecipeList
  if not rl or B.button then return end
  local b = ns.widgets.SmallButton(rl, "Best profit", function() B.toggleList(B.button) end, 90)
  local search = rl.SearchBox
  if search then b:SetPoint("BOTTOMLEFT", search, "TOPLEFT", -4, 6) else b:SetPoint("BOTTOMLEFT", rl, "TOPLEFT", 0, 4) end
  B.button = b
  b:SetShown(ns.settings().profitBox ~= false)
  if b.SetScript then
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Best profit")
      GameTooltip:AddLine("The recipes you know, most gold per craft first: sold at the auction house after the 5% cut, less what the materials cost there.", 0.85, 0.85, 0.85, true)
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end
  rl:HookScript("OnHide", function() if list then list:Hide() end end)
end

local hooked
-- the last 20 calls that reset the profession window's craft count, with where they came from
function B.trace(what, noStack)
  if not (EverlookCraftDB and debugstack) then return end
  local t = EverlookCraftDB.countTrace or {}
  EverlookCraftDB.countTrace = t
  t[#t + 1] = date("%H:%M:%S") .. " " .. what .. (noStack and "" or ("\n" .. (debugstack(3, 14, 0) or "")))
  while #t > 40 do table.remove(t, 1) end
end

function B.tryHook()
  if hooked then return true end
  local page = rawget(_G, "ProfessionsFrame") and ProfessionsFrame.CraftingPage
  local form = page and page.SchematicForm
  if not (form and form.Init) then return false end
  hooked = true
  addButton(page)
  hooksecurefunc(form, "Init", function(self, info) B.update(self, info) end)
  B.keepCount(page, form)
  -- for a bug report: which event makes the game's window refresh itself (EverlookCraftDB.countTrace, no stack)
  local pf = rawget(_G, "ProfessionsFrame")
  if pf and pf.HookScript then
    pf:HookScript("OnEvent", function(_, e) B.trace("event " .. tostring(e), true) end)
  end
  -- the game fills in its "Requires ..." line on its own too (a tool placed, a campfire lit): keep below it
  if form.UpdateRequiredTools then hooksecurefunc(form, "UpdateRequiredTools", function(self) B.place(self) end) end
  if form:IsShown() then B.update(form) end
  return true
end

-- The craft count box: the game's window refreshes itself now and then (in bursts) and every refresh puts the count back
-- to 1, while you were typing 20 or clicking it up. Your number is kept: set by you (typed, or the arrows) for this
-- recipe, it comes back after such a reset, until you pick another recipe or start crafting.
local wanted, wantedFor, restoring
local function recipeOf(form)
  local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
  return info and plain(info.recipeID)
end
function B.keepCount(page, form)
  local qty = page.CreateMultipleInputBox
  if not (qty and qty.SetValue and qty.GetValue) then return end
  local function mine()
    if restoring then return end
    local v = tonumber(plain(qty:GetValue()))
    wanted, wantedFor = v and v > 1 and v or nil, recipeOf(form)
  end
  if qty.HookScript then qty:HookScript("OnTextChanged", function(_, userInput) if userInput then mine() end end) end
  for _, m in ipairs({ "Increment", "Decrement" }) do
    if type(qty[m]) == "function" then hooksecurefunc(qty, m, mine) end
  end
  for _, k in ipairs({ "IncrementButton", "DecrementButton" }) do
    local b = qty[k]
    if b and b.HookScript then b:HookScript("OnMouseUp", function() C_Timer.After(0, mine) end) end
  end
  hooksecurefunc(qty, "SetValue", function(_, v)
    if restoring or not wanted then return end
    v = tonumber(plain(v))
    if v == wanted then return end
    if recipeOf(form) ~= wantedFor then wanted = nil; return end
    C_Timer.After(0, function()
      if not wanted or recipeOf(form) ~= wantedFor then return end
      restoring = true
      pcall(qty.SetValue, qty, wanted)
      restoring = false
    end)
  end)
  -- crafting: the game counts the box down itself
  ns.on("UNIT_SPELLCAST_START", function(_, unit) if unit == "player" then wanted = nil end end)
end

ns.on("ADDON_LOADED", function(_, name)
  if name == "Blizzard_Professions" then B.tryHook() end
end)
ns.on("PLAYER_LOGIN", function() B.tryHook() end)
