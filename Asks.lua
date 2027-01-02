-- Asks: what a skill-up route wants from your other characters, shown on those characters.
-- The character with the route (Why) writes, whenever its guide counts the Prep, what it still needs from each other
-- character (EverlookCraftDB.asks: account-wide, every character of this WoW account sees it). Logging on to one of
-- them (Isa): a toast "Crafting plan on Why needs things from Isa: 17 Bolt of Mageweave, 8 Blue Dye [Show list]".
-- The list says where each item is on Isa (bags, bank, mailbox), ticks what was sent, and at the mailbox "Fill mail
-- to Why" puts the recipient and the items from the bags on the Send Mail page (only what is asked, a stack split when
-- needed); you press Send. What Isa sends to Why is noted (sent), and Why counts it as in its mailbox until it lands.
--
-- EverlookCraftDB.asks[fromGuid] = { from = name, realm, skill, at (when the list last changed),
--   chars = { [altName] = { items = { [id] = n }, sent = { [id] = n }, base = { [id] = n }, other = true|nil,
--     money (gold asked for the trips, copper), sentMoney, back = { [id] = skill } (items you leave with the alt
--     because your bags are too small: mailed back when the route reaches that skill) } } }
-- base (Why's side): what Why had of the item when it first saw it sent; the sent part counts until Why has that much
-- more. Not with EverlookDB Inventory, which counts mail on its way itself.
--
-- Other WoW accounts: this table is in this account's saved variables only, so an alt on another account can't see
-- it. The EverlookDB App copies only EverlookDB Inventory's character records between accounts.
local _, ns = ...

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba

local A = {}
ns.asks = A

local MAX_ATTACH = 12

local function db()
  if not EverlookCraftDB then return {} end
  EverlookCraftDB.asks = EverlookCraftDB.asks or {}
  return EverlookCraftDB.asks
end
A.db = db

-- a character's name without its realm
local function short(name) return (tostring(name or ""):gsub("%-.*$", "")) end
A.short = short

---------------------------------------------------------------------------------------------------------------------
-- The route's character: what it asks for

-- From the guide's Prep mail groups (G.mailGroups: { { name, other, items = { { id, n } } } }, what is still to
-- come): the list per character. Nothing asked: the entry goes (what is on its way stays until it lands). `at`
-- changes only with the list.
function A.publish(skill, groups)
  local guid = ns.guid()
  local me = ns.me and ns.me()
  if not guid or not me then return end
  local all = db()
  local want = {}
  for _, g in ipairs(groups or {}) do
    local k = short(g.name)
    local w = want[k] or { items = {}, other = g.other and true or nil }
    local any = false
    for _, x in ipairs(g.items or {}) do w.items[x.id] = (w.items[x.id] or 0) + x.n; any = true end
    -- gold for the trips, and what you leave with the alt to have it mailed back (back: item -> the skill it's for)
    if (g.money or 0) > 0 then w.money = (w.money or 0) + g.money; any = true end
    for id, at in pairs(g.back or {}) do w.back = w.back or {}; w.back[id] = at end
    if any then want[k] = w end
  end
  local cur = all[guid]
  if not cur and not next(want) then return end
  cur = cur or { chars = {} }
  cur.from, cur.realm, cur.skill = me.name, me.realm, skill
  local changed = false
  for alt, w in pairs(want) do
    local c = cur.chars[alt]
    if not c then c = { items = {}, sent = {} }; cur.chars[alt] = c; changed = true end
    for id, n in pairs(w.items) do if c.items[id] ~= n then changed = true end end
    for id in pairs(c.items) do if not w.items[id] then changed = true end end
    if c.money ~= w.money then changed = true end
    c.items, c.other, c.money, c.back = w.items, w.other, w.money, w.back
  end
  for alt, c in pairs(cur.chars) do
    if not want[alt] then
      if next(c.items or {}) or c.money then changed = true end
      c.items, c.money, c.back = {}, nil, nil
      if not (c.sent and next(c.sent)) then cur.chars[alt] = nil end
    end
  end
  if not next(cur.chars) then all[guid] = nil return end
  if changed or not cur.at then cur.at = time() end
  all[guid] = cur
end

-- What this character has on its way from its asks (sent by the alt, not counted here yet), for ns.stock.have: n.
-- here: what it has now (bags, bank, mailbox). Counted off as it lands.
function A.incoming(id, here)
  local e = db()[ns.guid() or ""]
  if not e then return 0 end
  local n = 0
  for _, c in pairs(e.chars or {}) do
    local s = c.sent and c.sent[id]
    if s and s > 0 then
      c.base = c.base or {}
      if not c.base[id] then c.base[id] = here end
      local left = s - math.max(0, here - c.base[id])
      if left <= 0 then c.sent[id], c.base[id] = nil, nil else n = n + left end
    end
  end
  return n
end

---------------------------------------------------------------------------------------------------------------------
-- The alt: what it is asked for

-- Every ask for this character: { { guid, from, at, skill, items = { { id, n, sent, left } }, left (items still to
-- send) } }, the newest first. Not for the character's own route.
-- "Don't show again": this character is not shown this list by itself again (no toast at login, no list at the mailbox)
-- until the route asks something new of it (the ask's `at` changes only with the list).
-- EverlookCraftDB.asksHidden["Isa@<route guid>"] = the ask's at
local function hiddenKey(ask)
  local me = ns.me and ns.me()
  return me and ask and ask.guid and (short(me.name) .. "@" .. ask.guid) or nil
end
function A.hidden(ask)
  local k = hiddenKey(ask)
  local h = k and EverlookCraftDB and EverlookCraftDB.asksHidden
  return (h and h[k] ~= nil and h[k] == ask.at) or false
end
function A.hide(ask)
  local k = hiddenKey(ask)
  if not k or not EverlookCraftDB then return end
  EverlookCraftDB.asksHidden = EverlookCraftDB.asksHidden or {}
  EverlookCraftDB.asksHidden[k] = ask.at or 0
  if A.frame then A.frame:Hide() end
  if A.toastFrame then A.toastFrame:Hide() end
end

function A.forMe()
  local me = ns.me and ns.me()
  local guid = ns.guid()
  if not me or not guid then return {} end
  local name = short(me.name)
  local out = {}
  for g, e in pairs(db()) do
    local c = g ~= guid and e.chars and e.chars[name]
    if c and (next(c.items or {}) or (c.money or 0) > 0) then
      local x = { guid = g, from = e.from or "?", at = e.at, skill = e.skill, items = {}, left = 0 }
      for id, n in pairs(c.items) do
        local sent = c.sent and c.sent[id] or 0
        local left = math.max(0, n - sent)
        x.items[#x.items + 1] = { id = id, n = n, sent = sent, left = left, back = c.back and c.back[id] or nil }
        if left > 0 then x.left = x.left + 1 end
      end
      -- gold asked: { money, moneySent, moneyLeft }
      if (c.money or 0) > 0 then
        x.money, x.moneySent = c.money, c.sentMoney or 0
        x.moneyLeft = math.max(0, x.money - x.moneySent)
        if x.moneyLeft > 0 then x.left = x.left + 1 end
      end
      table.sort(x.items, function(p, q) if p.n ~= q.n then return p.n > q.n end return p.id < q.id end)
      out[#out + 1] = x
    end
  end
  table.sort(out, function(p, q) return (p.at or 0) > (q.at or 0) end)
  return out
end

-- Mail sent: what of it an ask of this character wanted from the recipient is noted as sent. to: the recipient as
-- typed. items: { [id] = n }. -> true when it counted for an ask
function A.noteSent(to, items, money)
  local me = ns.me and ns.me()
  if not me or not to then return false end
  local who, name = short(to):lower(), short(me.name)
  local any = false
  for _, e in pairs(db()) do
    local c = e.chars and e.chars[name]
    if c and short(e.from):lower() == who then
      c.sent = c.sent or {}
      if (money or 0) > 0 and (c.money or 0) > 0 then c.sentMoney = (c.sentMoney or 0) + money; any = true end
      for id, n in pairs(items) do
        if c.items and c.items[id] then
          c.sent[id] = (c.sent[id] or 0) + n
          if c.base then c.base[id] = nil end
          any = true
        end
      end
    end
  end
  if any and A.changed then A.changed() end
  return any
end

---------------------------------------------------------------------------------------------------------------------
-- The mailbox: Send Mail filled with an ask

-- this character's bags: { { bag, slot, id, n } } of the items in `want` ({ [id] = true }), unlocked ones
local function bagSlots(want)
  local out = {}
  local C = C_Container
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local slots = (C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)) or 0
    for slot = 1, slots do
      local info = C and C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
      if type(info) == "table" and info.itemID and want[info.itemID] and not info.isLocked then
        out[#out + 1] = { bag = bag, slot = slot, id = info.itemID, n = info.stackCount or 1 }
      end
    end
  end
  return out
end
A.bagSlots = bagSlots

-- Send Mail filled for an ask: the recipient, a subject, then what is still to send from the bags (the biggest
-- stacks first, the last one split) into the free attachment slots. -> attached { [id] = n }, missing { [id] = n }
-- (not in the bags, or no attachment slot left)
function A.fill(ask)
  local C = C_Container
  local attached, missing = {}, {}
  if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, nil, 2) end
  if SendMailNameEditBox and SendMailNameEditBox.SetText then SendMailNameEditBox:SetText(short(ask.from)) end
  if SendMailSubjectEditBox and SendMailSubjectEditBox.SetText and (SendMailSubjectEditBox:GetText() or "") == "" then
    SendMailSubjectEditBox:SetText("Crafting materials")
  end
  local used = {}
  for i = 1, MAX_ATTACH do if GetSendMailItem and GetSendMailItem(i) then used[i] = true end end
  local function freeSlot()
    for i = 1, MAX_ATTACH do if not used[i] then used[i] = true return i end end
  end
  -- the gold asked, in the money field
  if (ask.moneyLeft or 0) > 0 and SendMailMoney and MoneyInputFrame_SetCopper then
    pcall(MoneyInputFrame_SetCopper, SendMailMoney, ask.moneyLeft)
    attached.money = ask.moneyLeft
  end
  local want, set = {}, {}
  for _, it in ipairs(ask.items) do if it.left > 0 then want[it.id], set[it.id] = it.left, true end end
  local slots = bagSlots(set)
  table.sort(slots, function(p, q) if p.id ~= q.id then return p.id < q.id end return p.n > q.n end)
  for _, s in ipairs(slots) do
    local need = want[s.id] or 0
    if need > 0 then
      local i = freeSlot()
      if not i then break end
      if ClearCursor then ClearCursor() end
      local k = math.min(need, s.n)
      if k < s.n then
        if C and C.SplitContainerItem then C.SplitContainerItem(s.bag, s.slot, k) end
      elseif C and C.PickupContainerItem then
        C.PickupContainerItem(s.bag, s.slot)
      end
      if ClickSendMailItemButton then ClickSendMailItemButton(i) end
      want[s.id] = need - k
      attached[s.id] = (attached[s.id] or 0) + k
    end
  end
  if ClearCursor then ClearCursor() end
  for id, n in pairs(want) do if n > 0 then missing[id] = n end end
  return attached, missing
end

---------------------------------------------------------------------------------------------------------------------
-- The toast and the list

local T
local W, ROW, PAD = 420, 22, 14

local function text(parent, size, color, justify)
  local fs = UI.Text(parent, size, color)
  fs:SetWordWrap(false)
  if justify then fs:SetJustifyH(justify) end
  return fs
end

local function clock(t) return t and date and date("%H:%M", t) or "?" end
A.clock = clock

-- "17 Bolt of Mageweave, 8 Blue Dye" (at most three, then "+N more"): what is still to send
function A.summary(ask)
  local parts, n = {}, 0
  if (ask.moneyLeft or 0) > 0 then n = 1; parts[1] = ns.money(ask.moneyLeft, true) end
  for _, it in ipairs(ask.items) do
    if it.left > 0 then
      n = n + 1
      if n <= 3 then parts[#parts + 1] = ("%d %s"):format(it.left, (ns.itemInfo(it.id))) end
    end
  end
  if n > 3 then parts[#parts + 1] = ("+%d more"):format(n - 3) end
  return table.concat(parts, ", ")
end

-- where an item is on this character: "12 in bags, 5 in bank, 2 in the mailbox"
function A.where(id)
  local h = ns.stock.have(id)
  local parts = {}
  if h.bags > 0 then parts[#parts + 1] = h.bags .. " in bags" end
  if h.bank > 0 then parts[#parts + 1] = h.bank .. " in bank" end
  if (h.mail or 0) > 0 then parts[#parts + 1] = h.mail .. " in the mailbox" end
  return #parts > 0 and table.concat(parts, ", ") or "none here", h
end

local function theme()
  if not T then T = UI.MakeTheme(ns.ACCENT) end
  return T
end

local function makeToast()
  if A.toastFrame then return A.toastFrame end
  theme()
  local f = CreateFrame("Frame", "EverlookCraftAskToast", UIParent)
  f.eluiTheme = T
  f:SetSize(W, 78)
  f:SetFrameStrata("DIALOG")
  f:SetPoint("TOP", UIParent, "TOP", 0, -140)
  UI.WindowChrome(f, T)
  f.title = text(f, T.font + 1, T.text)
  f.title:SetPoint("TOPLEFT", PAD, -12)
  f.title:SetPoint("RIGHT", -36, 0)
  f.close = UI.CloseButton(f, T)
  f.close:ClearAllPoints()
  f.close:SetPoint("TOPRIGHT", -8, -8)
  f.body = text(f, T.font, T.muted)
  f.body:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
  f.body:SetPoint("RIGHT", -PAD, 0)
  f.show = UI.Button(f, "Show list", function() f:Hide(); A.open() end, 100, "accent")
  f.show:SetHeight(20)
  f.show:SetPoint("BOTTOMRIGHT", -PAD, 10)
  f.later = UI.Button(f, "Later", function() f:Hide() end, 70)
  f.later:SetHeight(20)
  f.later:SetPoint("RIGHT", f.show, "LEFT", -6, 0)
  f.never = UI.Button(f, "Don't show again", function() A.hide(f.ask) end, 130)
  f.never:SetHeight(20)
  f.never:SetPoint("RIGHT", f.later, "LEFT", -6, 0)
  UI.Tooltip(f.never, "Don't show again", "Not shown again for this list: no toast at login, no list at the mailbox. A new list from the crafter shows again.")
  f.when = text(f, T.fontSmall + 1, T.muted)
  f.when:SetPoint("BOTTOMLEFT", PAD, 14)
  f.when:SetPoint("RIGHT", f.never, "LEFT", -6, 0)
  f:Hide()
  A.toastFrame = f
  return f
end

-- The toast: the newest ask with something still to send. -> the ask shown, or nil
function A.toast()
  local me = ns.me and ns.me()
  for _, ask in ipairs(A.forMe()) do
    if ask.left > 0 and not A.hidden(ask) then
      local f = makeToast()
      f.ask = ask
      f.title:SetText(("Crafting plan on %s needs things from %s"):format(short(ask.from), short(me and me.name)))
      f.body:SetText(("%s  |cff8d94a3· asked at %s|r"):format(A.summary(ask), clock(ask.at)))
      f.when:SetText("")
      f:Show()
      return ask
    end
  end
  if A.toastFrame then A.toastFrame:Hide() end
  return nil
end

local function makeWindow()
  if A.frame then return A.frame end
  theme()
  local f = CreateFrame("Frame", "EverlookCraftAsks", UIParent)
  f.eluiTheme = T
  f:SetWidth(W)
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  UI.Movable(f, { name = "Crafting: send to your crafter" })
  UI.WindowChrome(f, T)
  UI.TitleBar(f, { title = "Send to your crafter", icon = "hammer" })
  f.sub = text(f, T.font, T.muted)
  f.sub:SetPoint("TOPLEFT", PAD + 2, -34)
  f.sub:SetPoint("RIGHT", -PAD, 0)
  f.rows = {}
  f.fill = UI.Button(f, "Fill mail", function() A.fillNow() end, 150, "accent")
  f.fill:SetHeight(22)
  f.fill:SetPoint("BOTTOMRIGHT", -PAD, 10)
  f.never = UI.Button(f, "Don't show again", function() A.hide(A.forMe()[1]) end, 150)
  f.never:SetHeight(22)
  f.never:SetPoint("BOTTOMLEFT", PAD, 10)
  UI.Tooltip(f.never, "Don't show again", "Not shown again for this list: no toast at login, no list at the mailbox. A new list from the crafter shows again.")
  UI.Tooltip(f.fill, "Fill mail", "Opens Send Mail with the recipient and attaches what is still to send from your bags (a stack split when needed). You press Send.")
  f.hint = text(f, T.fontSmall + 1, T.muted)
  f.hint:SetPoint("BOTTOMLEFT", PAD + 2, 40)
  f.hint:SetPoint("RIGHT", -PAD, 0)
  UI.CloseOnEscape(f)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  f:Hide()
  A.frame = f
  return f
end

local function row(f, i)
  local r = f.rows[i]
  if r then return r end
  r = CreateFrame("Frame", nil, f)
  r:SetHeight(ROW)
  r:SetPoint("TOPLEFT", PAD, -56 - (i - 1) * ROW)
  r:SetPoint("RIGHT", -PAD, 0)
  r.tick = r:CreateTexture(nil, "ARTWORK")
  r.tick:SetSize(12, 12)
  r.tick:SetPoint("LEFT", 2, 0)
  UI.SetIcon(r.tick, "check")
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 16)
  r.icon:SetPoint("LEFT", 18, 0)
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.right = text(r, T.font, T.text, "RIGHT")
  r.right:SetPoint("RIGHT", -4, 0)
  r.name = text(r, T.font, T.text)
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
  f.rows[i] = r
  return r
end

-- the mailbox is open
local function atMailbox()
  return (MailFrame and MailFrame.IsShown and MailFrame:IsShown()) or false
end
A.atMailbox = atMailbox

-- The list, redrawn: each item asked, where it is here, ticked once sent; "All sent to Why" when done.
function A.render()
  local f = A.frame
  if not f or not f:IsShown() then return end
  local ask = A.forMe()[1]
  local n = 0
  if not ask then
    f.titleBar:SetTitle("Send to your crafter")
    f.sub:SetText("Nothing asked of this character.")
    f.fill:Hide()
    f.hint:SetText("")
  else
    local me = ns.me and ns.me()
    f.titleBar:SetTitle(("Send to %s"):format(short(ask.from)))
    local bank = false
    if (ask.money or 0) > 0 then
      -- gold for the trips: trainers, recipes, vendor goods
      n = n + 1
      local r = row(f, n)
      r.icon:SetTexture(133784)
      local done = ask.moneyLeft <= 0
      r.tick:SetShown(done)
      r.tick:SetVertexColor(rgba(T.ok))
      r.name:SetText(("%s  |cff8d94a3%s|r"):format(ns.money(ask.money), done and "sent" or "gold for the trips"))
      r.right:SetText(done and "|cff62cf88sent|r" or "")
      r:Show()
    end
    for _, it in ipairs(ask.items) do
      n = n + 1
      local r = row(f, n)
      local name, icon, q = ns.itemInfo(it.id)
      r.icon:SetTexture(icon)
      local where, h = A.where(it.id)
      local done = it.left <= 0
      if not done and h.bags < it.left and h.bank > 0 then bank = true end
      r.tick:SetShown(done)
      r.tick:SetVertexColor(rgba(T.ok))
      -- left with this character for a while (bags too small): mailed back when the route gets there
      if it.back then where = ("mail back at %d"):format(it.back) .. (where ~= "none here" and (", " .. where) or "") end
      r.name:SetText(("%d x |cff%s%s|r  |cff8d94a3%s|r"):format(it.n, ns.qualityColor(q), name, done and "sent" or where))
      r.right:SetText(done and "|cff62cf88sent|r" or it.sent > 0 and ("%d / %d"):format(it.sent, it.n) or "")
      r:Show()
    end
    if ask.left == 0 then
      f.sub:SetText(("|cff62cf88All sent to %s.|r  Asked at %s."):format(short(ask.from), clock(ask.at)))
      f.fill:Hide()
      f.hint:SetText("")
    else
      f.sub:SetText(("For %s's crafting plan, asked at %s. Mail these from %s."):format(short(ask.from), clock(ask.at), short(me and me.name)))
      f.fill:SetText(("Fill mail to %s"):format(short(ask.from)))
      f.fill:SetShown(atMailbox())
      f.hint:SetText(bank and "Some are in your bank: take them out first." or atMailbox() and "Then press Send." or "At a mailbox, Fill mail puts them in.")
    end
  end
  for i = n + 1, #f.rows do f.rows[i]:Hide() end
  f.never:SetShown(ask ~= nil and ask.left > 0)
  f:SetHeight(56 + math.max(1, n) * ROW + 70)
end

function A.open()
  local f = makeWindow()
  f:Show()
  A.render()
end

function A.fillNow()
  local ask = A.forMe()[1]
  if not ask or ask.left == 0 then return end
  local attached, missing = A.fill(ask)
  local miss = {}
  for id, n in pairs(missing) do miss[#miss + 1] = ("%d %s"):format(n, (ns.itemInfo(id))) end
  if #miss > 0 then ns.print(("not in your bags, or no room in the mail: %s."):format(table.concat(miss, ", "))) end
  A.render()
  return attached, missing
end

function A.changed()
  A.render()
  if A.toastFrame and A.toastFrame:IsShown() then A.toast() end
end

---------------------------------------------------------------------------------------------------------------------
-- Events

-- what is attached when Send is pressed, counted once the game says it went
local sending
function A.onSendMail(to)
  local items = {}
  for i = 1, MAX_ATTACH do
    local id, count
    if GetSendMailItem then local _; _, id, _, count = GetSendMailItem(i) end
    if type(id) ~= "number" and GetSendMailItemLink then
      local link = GetSendMailItemLink(i)
      id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    end
    if type(id) == "number" then items[id] = (items[id] or 0) + (tonumber(count) or 1) end
  end
  local money = GetSendMailMoney and tonumber(GetSendMailMoney()) or 0
  sending = (next(items) or money > 0) and { to = to, items = items, money = money } or nil
end
if hooksecurefunc and type(SendMail) == "function" then hooksecurefunc("SendMail", function(to) A.onSendMail(to) end) end
ns.on("MAIL_SEND_SUCCESS", function()
  if sending then A.noteSent(sending.to, sending.items, sending.money) end
  sending = nil
end)
ns.on("MAIL_FAILED", function() sending = nil end)
ns.on("PLAYER_LOGIN", function()
  if C_Timer and C_Timer.After then C_Timer.After(4, function() A.toast() end) else A.toast() end
end)
ns.on("MAIL_SHOW", function()
  -- at the mailbox with something to send: the list opens by itself
  local ask = A.forMe()[1]
  if ask and ask.left > 0 and not A.hidden(ask) then A.open() end
end)
for _, e in ipairs({ "MAIL_CLOSED", "BAG_UPDATE_DELAYED" }) do
  ns.on(e, function() if A.frame and A.frame:IsShown() then A.render() end end)
end
