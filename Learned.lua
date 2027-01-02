-- Learned: at a merchant, a recipe this character already knows is faded to half and carries a green tick, so what is
-- still to buy stands out. Known from this character's profession scans (Scan.lua: the profession window opened once),
-- and from the game's own tooltip line "Already known" (that also covers a recipe learned a moment ago).
-- Runs only when the merchant page is drawn (at most 10 to 12 buttons); nothing on a timer.
local _, ns = ...

local UI = LibStub("EverlookUI-1")
local try, plain = ns.try, ns.plain

local L = {}
ns.learned = L

local FADE = 0.45

-- recipe item -> recipe, built once on first use
local byItem
local function recipeOfItem(id)
  if not byItem then
    byItem = {}
    local D = ns.DATA
    for skill in pairs(D and D.profs or {}) do
      for _, r in ipairs(ns.recipes(skill) or {}) do
        if r.item and r.item ~= 0 and not byItem[r.item] then byItem[r.item] = r end
      end
    end
  end
  return byItem[id]
end
L.recipeOfItem = recipeOfItem

-- the game's tooltip for a merchant slot says "Already known"
local function tooltipKnown(index)
  local T = C_TooltipInfo
  if not (T and T.GetMerchantItem) then return false end
  local info = plain(try(T.GetMerchantItem, index))
  local known = ITEM_SPELL_KNOWN or "Already known"
  for _, line in ipairs(type(info) == "table" and info.lines or {}) do
    if line.leftText == known then return true end
  end
  return false
end

-- a recipe item (item class 9), by the game's data
function L.isRecipe(id)
  local f = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
  if not f then return false end
  local _, _, _, _, _, classID = try(f, id)
  return plain(classID) == 9
end

-- this character knows the recipe an item teaches. -> true, false (not known or not a recipe)
function L.known(id, index)
  if type(id) ~= "number" then return false end
  local r = recipeOfItem(id)
  if r then
    local p = ns.scan and ns.scan.mine(r.skill)
    if p and p.known and p.known[r.spell] then return true end
  end
  if index and (r or L.isRecipe(id)) then return tooltipKnown(index) end
  return false
end

-- the tick on a button: its own frame on the merchant window, so the cell's fade leaves it bright
local ticks = {}
local function tick(i, b)
  local f = ticks[i]
  if not f then
    f = CreateFrame("Frame", nil, MerchantFrame)
    f:SetSize(22, 22)
    f.t = f:CreateTexture(nil, "OVERLAY")
    f.t:SetAllPoints()
    UI.SetIcon(f.t, "check")
    f.t:SetVertexColor(0.38, 0.81, 0.53)
    ticks[i] = f
  end
  f:ClearAllPoints()
  f:SetPoint("TOPRIGHT", b, "TOPRIGHT", 7, 7)
  f:SetFrameLevel((b:GetFrameLevel() or 1) + 5)
  return f
end

-- the page as it stands: every merchant button marked or cleared
function L.paint()
  local per = tonumber(MERCHANT_ITEMS_PER_PAGE) or 10
  local page = MerchantFrame and tonumber(MerchantFrame.page) or 1
  local buyback = MerchantFrame and MerchantFrame.selectedTab == 2
  if not (MerchantFrame and MerchantFrame:IsShown()) then return end
  for i = 1, per do
    local cell = _G["MerchantItem" .. i]
    if cell then
      local index = (page - 1) * per + i
      local id = not buyback and plain(try(GetMerchantItemID, index)) or nil
      local known = id and L.known(id, index) or false
      cell:SetAlpha(known and FADE or 1)
      local button = _G["MerchantItem" .. i .. "ItemButton"] or cell
      if known then tick(i, button):Show() elseif ticks[i] then ticks[i]:Hide() end
    end
  end
end

local function paintSoon()
  if MerchantFrame and MerchantFrame:IsShown() then try(L.paint) end
end

if hooksecurefunc then
  if type(MerchantFrame_UpdateMerchantInfo) == "function" then hooksecurefunc("MerchantFrame_UpdateMerchantInfo", paintSoon) end
  if type(MerchantFrame_UpdateBuybackInfo) == "function" then hooksecurefunc("MerchantFrame_UpdateBuybackInfo", paintSoon) end
end
for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_UPDATE", "NEW_RECIPE_LEARNED" }) do
  ns.on(e, function() if C_Timer and C_Timer.After then C_Timer.After(0, paintSoon) else paintSoon() end end)
end
