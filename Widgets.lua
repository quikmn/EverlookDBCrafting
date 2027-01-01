-- Small pieces for our windows on top of EverlookUI: cost tiles and the skill bar with the rank caps marked.
local _, ns = ...

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba

local W = {}
ns.widgets = W

-- A row of tiles: { { label, value } ... }. tiles:Set(i, label, value[, note]). opts.lead: the first tile is the one
-- that matters (the total): wider, in the accent colour, its number bigger; the others a little smaller
W.TILE_H = 68   -- room above the label and below the value; the value centred in what is under the label
function W.Tiles(parent, n, width, T, opts)
  local H = W.TILE_H
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width, H)
  f.tiles = {}
  local gap = 8
  local lead = opts and opts.lead
  local w = math.floor((width - gap * (n - 1)) / n)
  local lw = w
  if lead and n > 1 then
    lw = math.floor((width - gap * (n - 1)) * 0.31)
    w = math.floor((width - gap * (n - 1) - lw) / (n - 1))
  end
  local x = 0
  for i = 1, n do
    local t = CreateFrame("Frame", nil, f)
    local tw = (lead and i == 1) and lw or w
    t:SetSize(tw, H)
    t:SetPoint("TOPLEFT", x, 0)
    x = x + tw + gap
    local isLead = lead and i == 1
    if isLead then
      t.bg, t.edge = U.RoundBox(t, 6, { T.accent[1] * 0.22, T.accent[2] * 0.22, T.accent[3] * 0.22, 0.95 }, T.accent)
    else
      t.bg, t.edge = U.RoundBox(t, 6, T.surface, T.border)
    end
    t.label = UI.Text(t, T.fontSmall, isLead and T.accent or T.muted)
    local labelTop = 11
    t.label:SetPoint("TOPLEFT", 10, -labelTop)
    t.label:SetPoint("RIGHT", -8, 0)
    t.label:SetWordWrap(false)
    t.value = UI.Text(t, isLead and (T.fontTitle + 5) or (T.fontTitle - 1), T.text)
    -- centred in the room under the label (every tile the same height as the first)
    local under = labelTop + T.fontSmall + 2
    t.value:SetPoint("LEFT", t, "TOPLEFT", 10, -math.floor(under + (H - under) / 2 + 0.5))
    t.value:SetPoint("RIGHT", -8, 0)
    t.value:SetWordWrap(false)
    t.under = under
    -- a short line under the value ("15 items have no price yet"), when there is one; the value moves up for it
    t.note = UI.Text(t, T.fontSmall, T.muted)
    t.note:SetPoint("BOTTOMLEFT", 10, 8)
    t.note:SetPoint("RIGHT", -8, 0)
    t.note:SetWordWrap(false)
    f.tiles[i] = t
  end
  -- tip: a string, or a list of lines (the first is the title)
  function f:Set(i, label, value, tip, note)
    local t = self.tiles[i]
    t.label:SetText(label)
    t.value:SetText(value)
    t.tip = tip
    local on = note ~= nil and note ~= ""
    if (t.noteOn or false) ~= on then
      t.noteOn = on
      t.value:ClearAllPoints()
      local room = H - t.under - (on and 20 or 0)
      t.value:SetPoint("LEFT", t, "TOPLEFT", 10, -math.floor(t.under + room / 2 + 0.5))
      t.value:SetPoint("RIGHT", -8, 0)
    end
    t.note:SetText(on and note or "")
  end
  for _, t in ipairs(f.tiles) do
    t:EnableMouse(true)
    UI.DragHandle(t) -- a tile has nothing to click: dragging it moves the window
    t:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(self.label:GetText(), 1, 1, 1)
      if type(self.tip) == "table" then
        for _, l in ipairs(self.tip) do GameTooltip:AddLine(l, nil, nil, nil, true) end
      else
        GameTooltip:AddLine(self.tip, nil, nil, nil, true)
      end
      GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  return f
end

-- The skill bar: 0 to `max`, filled to `value`, with thin marks at the rank caps (75, 150, 225) and labels under it.
function W.SkillBar(parent, width, T, height, bare)
  local f = CreateFrame("Frame", nil, parent)
  height = height or 10
  f:SetSize(width, height + 14)
  f.track = U.Round(f, height / 2, "BACKGROUND")
  f.track:SetPoint("TOPLEFT", 0, 0)
  f.track:SetSize(width, height)
  f.track:SetVertexColor(rgba(T.surface))
  f.fill = U.Round(f, height / 2, "ARTWORK")
  f.fill:SetPoint("TOPLEFT", 0, 0)
  f.fill:SetSize(1, height)
  f.fill:SetVertexColor(rgba(T.accentFill or T.accent))
  f.marks, f.labels = {}, {}
  for i, cap in ipairs({ 75, 150, 225 }) do
    local m = U.Solid(f, "OVERLAY", rgba(T.bg))
    m:SetSize(2, height)
    f.marks[i] = m
    local l = UI.Text(f, T.fontSmall, T.muted)
    l:SetText(tostring(cap))
    f.labels[i] = l
  end
  f.lo = UI.Text(f, T.fontSmall, T.muted)
  f.lo:SetPoint("TOPLEFT", 0, -(height + 3))
  f.hi = UI.Text(f, T.fontSmall, T.muted, "OVERLAY")
  f.hi:SetPoint("TOPRIGHT", 0, -(height + 3))
  f.hi:SetJustifyH("RIGHT")
  function f:Set(value, lo, hi)
    lo, hi = lo or 0, math.max((lo or 0) + 1, hi or 300)
    local w = self:GetWidth()
    local frac = math.max(0, math.min(1, ((value or lo) - lo) / (hi - lo)))
    self.fill:SetWidth(math.max(1, w * frac))
    self.fill:SetShown(frac > 0)
    -- noMarks (reputation, Favor): the sentence above says the numbers with their units
    self.lo:SetText((bare or self.noMarks) and "" or tostring(lo))
    self.hi:SetText((bare or self.noMarks) and "" or tostring(hi))
    for i, cap in ipairs({ 75, 150, 225 }) do
      local inside = not self.noMarks and cap > lo and cap < hi -- noMarks: not a skill bar (reputation, Favor)
      local x = w * (cap - lo) / (hi - lo)
      self.marks[i]:ClearAllPoints()
      self.marks[i]:SetPoint("TOPLEFT", x - 1, 0)
      self.marks[i]:SetShown(inside)
      self.labels[i]:ClearAllPoints()
      self.labels[i]:SetPoint("TOP", self, "TOPLEFT", x, -(self.track:GetHeight() + 3))
      self.labels[i]:SetShown(not bare and inside and x > 30 and x < w - 30)
    end
  end
  return f
end

-- A route being worked out (Plans.calculateAsync): "Working out the route... 168 to 194" over a thin bar that
-- fills as it goes, the percentage on the right. f:Set(job) shows a job's progress; the skill named is how far
-- through the range the work is (from + the share done of the points to the target).
function W.routeProgressText(job)
  local p = job and job.progress
  if not p then return "" end
  local at = math.floor(job.from + (job.to - job.from) * math.min(1, p.frac or 0) + 0.5)
  return ("Working out the route... %d to %d"):format(job.from, math.max(job.from, at))
end

function W.Progress(parent, width, T, barH)
  barH = barH or 4
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width, 14 + 4 + barH)
  f.label = UI.Text(f, T.fontSmall + 1, T.text)
  f.label:SetPoint("TOPLEFT", 0, 0)
  f.label:SetWordWrap(false)
  f.pct = UI.Text(f, T.fontSmall + 1, T.muted)
  f.pct:SetPoint("TOPRIGHT", 0, 0)
  f.pct:SetJustifyH("RIGHT")
  f.label:SetPoint("RIGHT", f.pct, "LEFT", -8, 0)
  f.track = U.Round(f, barH / 2, "BACKGROUND")
  f.track:SetPoint("BOTTOMLEFT", 0, 0)
  f.track:SetPoint("BOTTOMRIGHT", 0, 0)
  f.track:SetHeight(barH)
  f.track:SetVertexColor(rgba(T.surfaceHi or T.surface))
  f.fill = U.Round(f, barH / 2, "ARTWORK")
  f.fill:SetPoint("BOTTOMLEFT", 0, 0)
  f.fill:SetHeight(barH)
  f.fill:SetWidth(1)
  f.fill:SetVertexColor(rgba(T.accentFill or T.accent))
  function f:Set(job)
    local frac = math.max(0, math.min(1, job and job.progress and job.progress.frac or 0))
    self.label:SetText(W.routeProgressText(job))
    self.pct:SetText(("%d%%"):format(math.floor(frac * 100)))
    local w = self:GetWidth()
    self.fill:SetWidth(math.max(1, w * frac))
    self.fill:SetShown(frac > 0)
  end
  return f
end

-- the colour of a recipe at a skill, as a text colour code
function W.colorCode(name)
  local c = ns.COLORS[name] or ns.COLORS.gray
  return ("|cff%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255)
end

---------------------------------------------------------------------------------------------------------------------
-- The house look for our own windows (the guide, the Crafting list, the recipe browser): dark slate, a thin blue line
-- along the top, a line icon and title with one muted line under it, row cards, plain buttons and one filled primary
-- button in the footer. Every window moves on its own, never closes another, and remembers its place and size.

function W.theme() return UI.MakeTheme(ns.ACCENT) end

-- a colour t of the way from a to b, opaque (a see-through fill would show the rim drawn under it)
function W.mix(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, 1 }
end

-- a small plain button (lists, cards)
function W.SmallButton(parent, label, onClick, width, style)
  local T = UI.ThemeOf(parent)
  local b = UI.Button(parent, label, onClick, width or 52, style)
  b:SetHeight(20)
  U.SetFont(b.label, T.fontSmall + 1)
  return b
end

-- a filter chip or tab: plain, and while active a blue rim and text (never filled: the one filled button is the primary)
function W.Chip(parent, label, onClick, width)
  local T = UI.ThemeOf(parent)
  local b = UI.Button(parent, label, onClick, width or 70)
  b:SetHeight(22)
  U.SetFont(b.label, T.fontSmall + 1)
  function b:SetActive(on)
    self.active = on
    self.bg:SetVertexColor(rgba(on and W.mix(T.surface, T.accent, 0.16) or T.surface))
    self.border:SetColor(rgba(on and T.accent or T.border))
    self.label:SetTextColor(rgba(on and T.text or T.muted))
  end
  b:HookScript("OnLeave", function(self) self:SetActive(self.active) end)
  b:SetActive(false)
  return b
end

-- a line icon ("map", "hammer") in a colour
function W.LineIcon(parent, name, size, color, layer)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  t:SetSize(size or 14, size or 14)
  if UI.SetIcon(t, name) and color then t:SetVertexColor(rgba(color)) end
  return t
end

local function savePos(f)
  local d = EverlookCraftDB
  if not d or not f.posKey then return end
  d.windows = d.windows or {}
  local p, _, rp, x, y = f:GetPoint()
  d.windows[f.posKey] = { p, rp, x, y, math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5) }
end

-- W.Window{ name, posKey, title, icon, width, height, minWidth, minHeight, hint, top, settings } -> f with f.T,
-- f.titleBar (the title bar: name and icon, the gear when `settings` names a section of the main window, close),
-- f.sub (a muted line under the bar), f.body (the area between header and footer; `top` px from the window's top,
-- default W.HEAD), f.footer, f.hint and f:SetPrimary(label, onClick, width)
W.HEAD = (UI.TITLEBAR_H or 28) + 28 -- the title bar, then the muted line
function W.Window(o)
  local T = W.theme()
  local f = CreateFrame("Frame", o.name, UIParent)
  f.eluiTheme, f.T, f.posKey = T, T, o.posKey
  f:SetSize(o.width, o.height)
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:SetResizable(true)
  local minW, minH = o.minWidth or o.width, o.minHeight or 360
  if f.SetResizeBounds then f:SetResizeBounds(minW, minH) elseif f.SetMinResize then f:SetMinResize(minW, minH) end
  -- moving and resizing: the family's own (EverlookUI 30), never the game's
  UI.Movable(f, { name = o.title or o.name, onMoved = savePos })
  UI.WindowChrome(f, T)
  local section = o.settings
  UI.TitleBar(f, { title = o.title or "", icon = o.icon or "hammer",
    onGear = section and function() if ns.app then ns.app:Open(section) end end,
    gearTip = "Settings", gearDesc = section and "This window's settings in the main window." or nil })
  f.close = f.eluiClose

  f.sub = UI.Text(f, T.fontSmall + 1, T.muted)
  f.sub:SetPoint("TOPLEFT", 18, -((UI.TITLEBAR_H or 28) + 8))
  f.sub:SetPoint("RIGHT", f, "RIGHT", -18, 0)
  f.sub:SetWordWrap(false)

  f.footer = CreateFrame("Frame", nil, f)
  f.footer:SetPoint("BOTTOMLEFT", 1, 1)
  f.footer:SetPoint("BOTTOMRIGHT", -1, 1)
  f.footer:SetHeight(46)
  local line = U.Solid(f.footer, "ARTWORK", rgba(T.divider))
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 0, 0)
  line:SetPoint("TOPRIGHT", 0, 0)
  f.hint = UI.Text(f.footer, T.fontSmall, T.muted)
  f.hint:SetPoint("LEFT", 18, 0)
  f.hint:SetPoint("RIGHT", f.footer, "RIGHT", -26, 0)
  f.hint:SetWordWrap(false)
  f.hint:SetText(o.hint or "")

  f.body = CreateFrame("Frame", nil, f)
  f.body:SetPoint("TOPLEFT", 16, -(o.top or W.HEAD))
  f.body:SetPoint("BOTTOMRIGHT", -16, 46 + 10)

  function f:SetPrimary(label, onClick, width)
    if not self.primary then
      self.primary = UI.Button(self.footer, label, onClick, width or 170, "accent")
      self.primary:SetPoint("RIGHT", -26, 0)
      self.hint:SetPoint("RIGHT", self.primary, "LEFT", -12, 0)
    end
    self.primary:SetText(label)
    return self.primary
  end

  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -3, 3)
  for i = 0, 2 do
    for j = 0, i do
      local d = U.Solid(grip, "ARTWORK", T.muted[1], T.muted[2], T.muted[3], 0.5)
      d:SetSize(2, 2)
      d:SetPoint("BOTTOMRIGHT", -(2 + j * 4), 2 + (i - j) * 4)
    end
  end
  UI.Sizable(f, grip, { onSized = savePos, minW = minW, minH = minH })
  f.grip = grip

  UI.CloseOnEscape(f)
  -- Escape in a window you came to from another of ours goes back there (like its Back link); else it closes
  f.eluiEscape = function(self)
    if self.eluiCameFrom and not self.eluiHosted and UI.HandBack then UI.HandBack(self) return true end
  end
  -- one of our windows (EverlookUI 22): opening it takes the place of the one on screen (the guide -> the planner),
  -- with a back link; inside the EverlookDB window (/edb) it is drawn in the page as one of Crafting's tabs
  if UI.FamilyWindow then UI.FamilyWindow(f) end
  local pos = EverlookCraftDB and EverlookCraftDB.windows and EverlookCraftDB.windows[o.posKey]
  if pos then
    f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    if pos[5] and pos[6] then f:SetSize(math.max(minW, pos[5]), math.max(minH, pos[6])) end
  else
    f:SetPoint(o.point or "CENTER", UIParent, o.point or "CENTER", o.x or 0, o.y or 0)
  end
  f:SetScale(ns.settings().windowScale or 1)
  if pos then UI.HoldTopLeft(f) end -- a place the game's mover saved by another corner: by its top left from now on
  f:Hide()
  return f
end

-- A scrolling list of same-height rows that only builds the rows it shows. build(list, i) -> row;
-- paint(row, item, index). list:SetItems(items), list:Render(). The wheel scrolls; the shared EverlookUI scroll bar on
-- the right shows where you are: drag its thumb, or click above or below it to jump a page.
function W.VList(parent, T, rowH, build, paint, gap, emptyText)
  local v = CreateFrame("Frame", nil, parent)
  v.rows, v.items, v.offset, v.gap = {}, {}, 0, gap or 2
  v:EnableMouseWheel(true)
  v.eluiTheme = v.eluiTheme or T
  local barW = UI.SCROLLBAR_W or 12
  if UI.ScrollBar then
    v.bar = UI.ScrollBar(v, {
      state = function()
        local n = v:Visible()
        local m = math.max(0, #v.items - n)
        return v.offset, m, #v.items > 0 and n / #v.items or 1
      end,
      set = function(pos)
        local o = math.floor((tonumber(pos) or 0) + 0.5)
        if o ~= v.offset then v.offset = o; v:Render() else v.bar:Update() end
      end,
      page = function() return math.max(1, v:Visible() - 1) end,
    })
    v.bar:SetPoint("TOPRIGHT", v, "TOPRIGHT", 0, 0)
    v.bar:SetPoint("BOTTOMRIGHT", v, "BOTTOMRIGHT", 0, 0)
  else
    -- an older EverlookUI: a bar that only shows where you are
    v.bar = U.Round(v, 2, "ARTWORK")
    v.bar:SetWidth(4)
    v.bar:SetVertexColor(T.muted[1], T.muted[2], T.muted[3], 0.45)
    barW = 6
  end
  v.bar:Hide()
  v.empty = UI.Text(v, T.font, T.muted)
  v.empty:SetPoint("TOPLEFT", 6, -8)
  v.empty:SetPoint("RIGHT", v, "RIGHT", -12, 0)
  v.empty:SetText(emptyText or "Nothing here.")
  v.empty:Hide()
  function v:Visible()
    return math.max(1, math.floor(((self:GetHeight() or 0) + self.gap) / (rowH + self.gap)))
  end
  function v:Render()
    local items, n = self.items, self:Visible()
    self.offset = math.max(0, math.min(self.offset, #items - n))
    local scrolls = #items > n
    for i = 1, n do
      local item = items[i + self.offset]
      local row = self.rows[i]
      if not row and item ~= nil then
        row = build(self, i)
        row:SetHeight(rowH)
        self.rows[i] = row
      end
      if row then
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -(i - 1) * (rowH + self.gap))
        row:SetPoint("RIGHT", self, "RIGHT", scrolls and -(barW + 4) or 0, 0)
        if item ~= nil then
          row.item = item
          paint(row, item, i + self.offset)
          row:Show()
        else
          row.item = nil
          row:Hide()
        end
      end
    end
    for i = n + 1, #self.rows do self.rows[i].item = nil; self.rows[i]:Hide() end
    if self.emptyFn then self.empty:SetText(self.emptyFn()) end
    self.empty:SetShown(#items == 0)
    if self.bar.Update then
      self.bar:Update()
    elseif scrolls then
      local h = self:GetHeight()
      local bh = math.max(24, h * n / #items)
      self.bar:SetHeight(bh)
      self.bar:ClearAllPoints()
      self.bar:SetPoint("TOPRIGHT", self, "TOPRIGHT", -1, -(h - bh) * self.offset / (#items - n))
      self.bar:Show()
    else
      self.bar:Hide()
    end
  end
  function v:SetItems(items, keepOffset)
    self.items = items or {}
    if not keepOffset then self.offset = 0 end
    self:Render()
  end
  function v:ScrollTo(index)
    local n = self:Visible()
    if index <= self.offset then self.offset = index - 1
    elseif index > self.offset + n then self.offset = index - n end
    self:Render()
  end
  v:SetScript("OnMouseWheel", function(self, delta)
    self.offset = self.offset - delta * 3
    self:Render()
  end)
  v:SetScript("OnSizeChanged", function(self) self:Render() end)
  return v
end

-- A search box like EverlookUI's (a search icon, a muted hint while empty, an x to clear it): onChange(text) after
-- each change; Escape clears it first, then leaves the box.
function W.SearchBox(parent, T, width, hint, onChange)
  local box = UI.EditBox(parent, width, 26)
  box:SetTextInsets(26, 24, 0, 0)
  box:SetMaxLetters(60)
  box.icon = W.LineIcon(box, "search", 12, T.muted, "OVERLAY")
  box.icon:SetPoint("LEFT", 9, 0)
  box.hintText = UI.Text(box, T.font, T.muted)
  box.hintText:SetPoint("LEFT", 26, 0)
  box.hintText:SetPoint("RIGHT", box, "RIGHT", -24, 0)
  box.hintText:SetWordWrap(false)
  box.hintText:SetText(hint or "Search")
  box.clear = CreateFrame("Button", nil, box)
  box.clear:SetSize(22, 22)
  box.clear:SetPoint("RIGHT", -2, 0)
  box.clear.x = UI.Text(box.clear, T.font, T.muted)
  box.clear.x:SetPoint("CENTER")
  box.clear.x:SetText("x")
  box.clear:SetScript("OnEnter", function(self) self.x:SetTextColor(rgba(T.text)) end)
  box.clear:SetScript("OnLeave", function(self) self.x:SetTextColor(rgba(T.muted)) end)
  box.clear:SetScript("OnClick", function() box:SetText(""); box:ClearFocus() end)
  box.clear:Hide()
  box:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    self.hintText:SetShown(t == "")
    self.clear:SetShown(t ~= "")
    if onChange then onChange(t) end
  end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEscapePressed", function(self)
    if (self:GetText() or "") ~= "" then self:SetText("") else self:ClearFocus() end
  end)
  return box
end

-- a row card: a rounded fill a shade lighter than the window, lit on hover, with a blue edge while selected
function W.RowCard(parent, T)
  local r = CreateFrame("Button", nil, parent)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.base = T.surface
  r.bg = U.Round(r, 5, "BACKGROUND")
  r.bg:SetAllPoints(r)
  r.bg:SetVertexColor(rgba(T.surface))
  -- the card's resting colour (a nested row sits a shade darker)
  function r:SetBase(c)
    self.base = c
    if not self.selected then self.bg:SetVertexColor(rgba(c)) end
  end
  r.sel = U.Solid(r, "ARTWORK", rgba(T.accent))
  r.sel:SetWidth(3)
  r.sel:SetPoint("TOPLEFT", 0, -6)
  r.sel:SetPoint("BOTTOMLEFT", 0, 6)
  r.sel:Hide()
  function r:SetSelected(on)
    self.selected = on
    self.sel:SetShown(on)
    self.bg:SetVertexColor(rgba(on and T.surfaceHi or self.base))
  end
  r:HookScript("OnEnter", function(self) self.bg:SetVertexColor(rgba(T.surfaceHi)) end)
  r:HookScript("OnLeave", function(self) if not self.selected then self.bg:SetVertexColor(rgba(self.base)) end end)
  return r
end

-- a game icon (trimmed) or a line icon name, on a texture
function W.SetAnyIcon(tex, icon, T)
  if UI.IsIconName(icon) then
    UI.SetIcon(tex, icon)
    tex:SetVertexColor(rgba(T.accent))
  else
    tex:SetTexture(icon or 134400)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tex:SetVertexColor(1, 1, 1)
    tex:Show()
  end
end

-- pin the nearest of some NPCs for your side (Map buttons)
function W.MapTo(npcs, ctx)
  local id = npcs and ns.map.nearest(npcs)
  if id then ns.map.pin(id, ctx) else ns.print("no one for your side in the data.") end
end
