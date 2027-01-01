-- The focus view: one thing to do now, as a big instruction with its button, the next 3 steps under it, and
-- everything else behind "Show details". Plain words, room to breathe. One component for every surface: the
-- Merchant's Favor plan draws it in its window (F.draw into a host frame); the guide's redesign mockups use F.show
-- (its own window).
-- A model:
--   { title, progress = { text, now, from, to, noMarks }, main = { step, headline, body, choice, buttons = { { label,
--     style, tip, fn } }, cast = { frac, text } }, next = { text | { text, npc, why, what }, ... }, detailsOpen,
--     detailsNote, onDetails, nextMore (steps after the 3 shown) }
--   choice = { rows = { { label, amount (copper), note, picked, fn } }, verdict, warn = { text, button, fn } }
local ADDON, ns = ...
local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba

local F = {}
ns.focus = F

local W, PAD = 460, 18
local GAP = 16            -- between sections
local ROW = 30            -- a row of the next steps

local function T() return F.theme end

local function text(parent, size, color)
  local fs = UI.Text(parent, size, color)
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(true)
  if fs.SetSpacing then fs:SetSpacing(3) end
  return fs
end

local function build()
  if F.frame then return F.frame end
  F.theme = F.theme or UI.MakeTheme(ns.ACCENT)
  local t = F.theme
  local f = CreateFrame("Frame", "EverlookCraftFocus", UIParent)
  f.eluiTheme = t
  f:SetWidth(W)
  f:SetFrameStrata("MEDIUM")
  UI.WindowChrome(f, t)
  UI.TitleBar(f, { title = "Skill-up guide", icon = "hammer" })
  f.pool = {}
  F.frame = f
  return f
end

local function tipOn(w, tip)
  w:SetScript("OnEnter", tip and function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for i, l in ipairs(type(tip) == "table" and tip or { tip }) do
      if i == 1 then GameTooltip:AddLine(l, 1, 1, 1) else GameTooltip:AddLine(l, 0.8, 0.8, 0.8, true) end
    end
    GameTooltip:Show()
  end or nil)
  w:SetScript("OnLeave", tip and function() GameTooltip:Hide() end or nil)
end

-- a fresh set of widgets per draw (a prototype: drawn a few times for the mockups)
local function take(f, kind, make)
  f.pool[kind] = f.pool[kind] or { n = 0 }
  local p = f.pool[kind]
  p.n = p.n + 1
  local w = p[p.n]
  if not w then w = make(); p[p.n] = w end
  w:Show()
  return w
end
local function resetPool(f)
  for _, p in pairs(f.pool) do
    for i = 1, #p do p[i]:Hide() end
    p.n = 0
  end
end

local lines = 0
local function countLines(fs, size)
  local h = fs:GetStringHeight() or 0
  local n = math.max(1, math.floor(h / (size + 3) + 0.5))
  lines = lines + n
  return n
end

function F.show(model)
  local f = build()
  f.titleBar:SetTitle(model.title or "Skill-up guide")
  local h = F.draw(f, model, W, 30 + 14)
  f:SetHeight(h)
  f:Show()
  return f, F.lines
end

-- Draw a model into host (a frame with room for width), from y down. Returns the height used (y included).
function F.draw(f, model, width, y)
  F.theme = F.theme or f.eluiTheme or UI.MakeTheme(ns.ACCENT)
  local t = T()
  f.pool = f.pool or {}
  resetPool(f)
  lines = 0
  local inner = width - 2 * PAD
  y = y or 14

  -- progress: one sentence and a bar
  local pr = model.progress
  if pr then
    local s = take(f, "text12", function() return text(f, t.font + 1, t.text) end)
    s:ClearAllPoints(); s:SetPoint("TOPLEFT", PAD, -y); s:SetWidth(inner)
    s:SetTextColor(rgba(t.text))
    s:SetText(pr.text)
    countLines(s, t.font + 1)
    y = y + s:GetStringHeight() + 8
    local bar = take(f, "bar", function() return ns.widgets.SkillBar(f, inner, t, 8) end)
    bar:ClearAllPoints(); bar:SetPoint("TOPLEFT", PAD, -y)
    bar.noMarks = pr.noMarks
    bar:Set(pr.now, pr.from or 0, pr.to)
    y = y + 24 + GAP
  end

  -- the one thing to do now
  local m = model.main
  local card = take(f, "card", function()
    local c = CreateFrame("Frame", nil, f)
    c.bg, c.edge = U.RoundBox(c, 8, { t.accent[1] * 0.16, t.accent[2] * 0.16, t.accent[3] * 0.16, 0.95 }, t.accent)
    return c
  end)
  card:ClearAllPoints(); card:SetPoint("TOPLEFT", PAD, -y); card:SetWidth(inner)
  local cy = 16
  local cw = inner - 32
  if m.step then
    local k = take(f, "kicker", function() return text(card, t.fontSmall + 1, t.muted) end)
    k:SetParent(card); k:ClearAllPoints(); k:SetPoint("TOPLEFT", 16, -cy); k:SetWidth(cw)
    k:SetText(m.step)
    countLines(k, t.fontSmall + 1)
    cy = cy + k:GetStringHeight() + 6
  end
  local h = take(f, "headline", function() return text(card, t.fontTitle + 3, t.text) end)
  h:SetParent(card); h:ClearAllPoints(); h:SetPoint("TOPLEFT", 16, -cy); h:SetWidth(cw)
  h:SetText(m.headline)
  countLines(h, t.fontTitle + 3)
  cy = cy + h:GetStringHeight() + 10
  if m.body then
    local b = take(f, "body", function() return text(card, t.font + 1, t.text) end)
    b:SetParent(card); b:ClearAllPoints(); b:SetPoint("TOPLEFT", 16, -cy); b:SetWidth(cw)
    b:SetTextColor(0.80, 0.82, 0.86)
    b:SetText(m.body)
    countLines(b, t.font + 1)
    cy = cy + b:GetStringHeight() + 12
  end
  -- the choice: the options on aligned lines, one verdict line
  if m.choice then
    for _, row in ipairs(m.choice.rows) do
      local r = take(f, "opt", function()
        local o = CreateFrame("Button", nil, card)
        o.bg, o.edge = U.RoundBox(o, 6, t.surface, t.border)
        o.radio = o:CreateTexture(nil, "ARTWORK")
        o.radio:SetSize(14, 14)
        o.radio:SetPoint("TOPLEFT", 12, -14)
        o.label = text(o, t.font + 1, t.text)
        o.label:SetPoint("TOPLEFT", 34, -12)
        o.amount = UI.Text(o, t.font + 2, t.text)
        o.amount:SetPoint("TOPRIGHT", -12, -12)
        o.amount:SetJustifyH("RIGHT")
        o.note = text(o, t.fontSmall + 1, t.muted)
        o.note:SetPoint("TOPLEFT", o.label, "BOTTOMLEFT", 0, -4)
        return o
      end)
      r.label:SetWidth(cw - 34 - 110)
      r.note:SetWidth(cw - 34 - 12)
      r.label:SetText(row.label)
      r.note:SetText(row.note or "")
      -- as tall as its words: a label on two lines pushes the note down
      local rh = math.max(52, math.ceil(12 + r.label:GetStringHeight() + 4 + (row.note and r.note:GetStringHeight() or 0) + 12))
      r:SetParent(card); r:ClearAllPoints(); r:SetPoint("TOPLEFT", 16, -cy); r:SetSize(cw, rh)
      r:SetScript("OnClick", row.fn)
      r.amount:SetText(row.amount and ns.moneyIcons(row.amount) or (row.amountText or ""))
      r.note:SetText(row.note or "")
      UI.SetIcon(r.radio, row.picked and "check" or "dot")
      if row.picked then
        r.edge:SetVertexColor(rgba(t.accent))
        r.radio:SetVertexColor(rgba(t.accent))
      else
        r.edge:SetVertexColor(rgba(t.border))
        r.radio:SetVertexColor(rgba(t.muted))
      end
      lines = lines + 2
      cy = cy + rh + 8
    end
    if m.choice.verdict then
      local v = take(f, "verdict", function() return text(card, t.font + 1, t.text) end)
      v:SetParent(card); v:ClearAllPoints(); v:SetPoint("TOPLEFT", 16, -cy); v:SetWidth(cw)
      v:SetText(m.choice.verdict)
      countLines(v, t.font + 1)
      cy = cy + v:GetStringHeight() + 10
    end
    if m.choice.warn then
      local w = take(f, "warn", function() return text(card, t.font, t.text) end)
      w:SetParent(card); w:ClearAllPoints(); w:SetPoint("TOPLEFT", 16, -cy); w:SetWidth(cw)
      w:SetTextColor(1, 0.69, 0.25)
      w:SetText(m.choice.warn.text)
      countLines(w, t.font)
      cy = cy + w:GetStringHeight() + 8
      if m.choice.warn.button then
        local wb = take(f, "warnbtn", function() return UI.Button(card, "", nil, 200) end)
        wb:SetParent(card); wb:ClearAllPoints(); wb:SetPoint("TOPLEFT", 16, -cy); wb:SetHeight(24)
        wb:SetText(m.choice.warn.button); wb:SetWidth(math.max(120, (wb.label:GetStringWidth() or 100) + 28))
        wb:SetScript("OnClick", m.choice.warn.fn)
        cy = cy + 24 + 12
      end
    end
  end
  -- a cast going: one bar for the batch, one for this craft
  if m.cast then
    local cb = take(f, "castbar", function()
      local b = CreateFrame("Frame", nil, card)
      b:SetHeight(6)
      b.track = b:CreateTexture(nil, "BACKGROUND"); b.track:SetAllPoints(b); b.track:SetColorTexture(1, 1, 1, 0.08)
      b.fill = b:CreateTexture(nil, "ARTWORK"); b.fill:SetPoint("TOPLEFT"); b.fill:SetPoint("BOTTOMLEFT")
      b.fill:SetColorTexture(t.accent[1], t.accent[2], t.accent[3], 0.9)
      return b
    end)
    cb:SetParent(card); cb:ClearAllPoints(); cb:SetPoint("TOPLEFT", 16, -cy); cb:SetWidth(cw)
    cb.fill:SetWidth(math.max(1, cw * m.cast.frac))
    local ct = take(f, "casttext", function() return text(card, t.fontSmall + 1, t.muted) end)
    ct:SetParent(card); ct:ClearAllPoints(); ct:SetPoint("TOPLEFT", 16, -(cy + 12)); ct:SetWidth(cw)
    ct:SetText(m.cast.text)
    countLines(ct, t.fontSmall + 1)
    cy = cy + 12 + ct:GetStringHeight() + 14
  end
  -- the button(s): the action, big
  if m.buttons and #m.buttons > 0 then
    local x = 16
    for _, bt in ipairs(m.buttons) do
      local style = bt.style or "accent"
      local b = take(f, "btn-" .. style, function() return UI.Button(card, "", nil, 160, style ~= "normal" and style or nil) end)
      b:SetParent(card); b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, -cy); b:SetHeight(32)
      b:SetText(bt.label)
      b:SetWidth(math.max(120, (b.label:GetStringWidth() or 120) + 36))
      b:SetScript("OnClick", bt.fn)
      tipOn(b, bt.tip)
      x = x + b:GetWidth() + 10
    end
    cy = cy + 32 + 16
  end
  card:SetHeight(cy)
  y = y + cy + GAP

  -- next: the 3 steps after it
  if model.next and #model.next > 0 then
    local nh = take(f, "nexthead", function() return UI.Text(f, t.fontSmall + 1, t.muted) end)
    nh:ClearAllPoints(); nh:SetPoint("TOPLEFT", PAD + 2, -y)
    nh:SetText("Then" .. (model.nextMore and ("  \194\183  %d more after these"):format(model.nextMore) or ""))
    lines = lines + 1
    y = y + 20
    for i, s in ipairs(model.next) do
      if i > 3 then break end
      local n = take(f, "num", function() return UI.Text(f, t.font, t.muted) end)
      n:ClearAllPoints(); n:SetPoint("TOPLEFT", PAD + 2, -(y + 7))
      n:SetText(i .. ".")
      local e = type(s) == "table" and s or { text = s }
      local r = take(f, "nextrow", function() return text(f, t.font + 1, t.text) end)
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", PAD + 22, -(y + 6)); r:SetWidth(inner - 24 - ((e.npc or e.pin) and 56 or 0))
      r:SetTextColor(0.80, 0.82, 0.86)
      r:SetText(e.text)
      if e.npc or e.pin then
        local mb = take(f, "mapbtn", function() return UI.Button(f, "Map", nil, 48) end)
        mb:ClearAllPoints(); mb:SetPoint("TOPRIGHT", f, "TOPLEFT", PAD + inner, -(y + 2)); mb:SetSize(48, 22)
        mb:SetText("Map")
        mb:SetScript("OnClick", e.pin or function() ns.map.pin(e.npc, { why = e.why or "Go to", what = e.what, source = model.title }) end)
        tipOn(mb, { "Map", "Pins it on your map." })
      end
      countLines(r, t.font + 1)
      y = y + math.max(ROW, r:GetStringHeight() + 14)
    end
    y = y + GAP - 6
  end

  -- details: collapsed; the toggle looks like a link with its chevron
  local d = take(f, "details", function()
    local b = CreateFrame("Button", nil, f)
    b:SetHeight(22)
    b.chev = b:CreateTexture(nil, "ARTWORK")
    b.chev:SetSize(14, 14)
    b.chev:SetPoint("LEFT", 0, 0)
    b.chev:SetVertexColor(rgba(t.accent))
    b.label = UI.Text(b, t.font + 1, t.accent)
    b.label:SetPoint("LEFT", b.chev, "RIGHT", 6, 0)
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetColorTexture(t.accent[1], t.accent[2], t.accent[3], 0.6)
    b.line:SetHeight(1)
    b.line:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -1)
    b.line:SetPoint("TOPRIGHT", b.label, "BOTTOMRIGHT", 0, -1)
    return b
  end)
  d:ClearAllPoints(); d:SetPoint("TOPLEFT", PAD + 2, -y)
  d:SetScript("OnClick", model.onDetails)
  UI.SetIcon(d.chev, model.detailsOpen and "chevron" or "chevron-right")
  d.label:SetText((model.detailsOpen and "Hide details" or "Show details") .. (model.detailsNote and ("  |cff8d94a3" .. model.detailsNote .. "|r") or ""))
  d:SetWidth(inner)
  lines = lines + 1
  y = y + 22 + 16
  F.lines = lines
  return y, lines
end

return F
