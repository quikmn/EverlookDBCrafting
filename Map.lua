-- Map: the nearest of some NPCs (trainers, vendors) for your side, and a pin on the world map (and in TomTom, when
-- installed) for it. Nearest by world distance when the client can tell it (same continent), else your zone first.
-- The pin helper follows EverlookDB Quests' DungeonQuests.lua (our own code).
local _, ns = ...
local try, plain = ns.try, ns.plain

local M = {}
ns.map = M

local function npc(id) return ns.DATA and ns.DATA.npcs[id] end

-- can `side` ("a"/"h") use an NPC on side s? ("n" both, "?" unknown counts as usable, "x" hostile to both)
function M.usable(s, side) return s ~= nil and s ~= "x" and (s == "n" or s == "?" or s == side) end

local function worldPos(map, x, y)
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local cont, pos = try(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x / 100, y / 100))
  cont = plain(cont)
  if not cont or not pos then return nil end
  local px, py = try(pos.GetXY, pos)
  px, py = plain(px), plain(py)
  if not px then return nil end
  return cont, px, py
end

function M.here()
  local map = C_Map and plain(try(C_Map.GetBestMapForUnit, "player"))
  if not map then return nil end
  local pos = try(C_Map.GetPlayerMapPosition, map, "player")
  local x, y
  if pos then x, y = try(pos.GetXY, pos); x, y = plain(x), plain(y) end
  return map, x and x * 100 or nil, y and y * 100 or nil
end

-- the nearest usable NPC of `ids`: id, yards (nil when not known), zone name
function M.nearest(ids, side)
  side = side or ns.side()
  local map, x, y = M.here()
  local cont, wx, wy
  if map and x then cont, wx, wy = worldPos(map, x, y) end
  local myCont = map and ns.DATA.zones[map] and ns.DATA.zones[map][2]
  local best, bestD, bestRank
  for _, id in ipairs(ids or {}) do
    local n = npc(id)
    if n and M.usable(n[2], side) and n[6] ~= 1 and n[3] and n[3] ~= 0 then
      local d, rank
      if cont then
        local c2, x2, y2 = worldPos(n[3], n[4], n[5])
        if c2 == cont then d = math.sqrt((x2 - wx) ^ 2 + (y2 - wy) ^ 2) end
      end
      if d then rank = 0
      elseif n[3] == map then rank, d = 1, (x and math.sqrt((n[4] - x) ^ 2 + (n[5] - y) ^ 2) * 10 or 0)
      elseif myCont and ns.DATA.zones[n[3]] and ns.DATA.zones[n[3]][2] == myCont then rank, d = 2, 0
      else rank, d = 3, 0 end
      if not best or rank < bestRank or (rank == bestRank and d < bestD) then best, bestD, bestRank = id, d, rank end
    end
  end
  if not best then return nil end
  local n = npc(best)
  return best, bestRank == 0 and bestD or nil, ns.DATA.zones[n[3]] and ns.DATA.zones[n[3]][1] or "?"
end

-- the usable NPC of `ids` nearest to NPC `near`, in its zone (a vendor in the trainer's city): id, or nil
function M.nearestTo(ids, near, side)
  side = side or ns.side()
  local at = npc(near)
  if not at or not at[3] or at[3] == 0 then return nil end
  local best, bestD
  for _, id in ipairs(ids or {}) do
    local n = npc(id)
    if n and id ~= near and M.usable(n[2], side) and n[6] ~= 1 and n[3] == at[3] then
      local d = (n[4] - at[4]) ^ 2 + (n[5] - at[5]) ^ 2
      if not best or d < bestD then best, bestD = id, d end
    end
  end
  return best
end

-- vendors who buy anything: the trade goods vendors (thread, dye, vials, flux, salt) of the data
local TRADE = { 2320, 2321, 4291, 8343, 14341, 2324, 2604, 6260, 3371, 3372, 2880, 2678 }
local tradeVendors
function M.tradeVendors()
  if tradeVendors then return tradeVendors end
  local seen, out = {}, {}
  for _, id in ipairs(TRADE) do
    local it = ns.DATA and ns.DATA.items[id]
    for _, v in ipairs(it and it[7] or {}) do if not seen[v] then seen[v] = true; out[#out + 1] = v end end
  end
  tradeVendors = out
  return out
end

function M.zoneName(map)
  local z = ns.DATA.zones[map]
  return z and z[1] or ("map " .. tostring(map))
end

-- The pin we set last: { map, x, y, npc, lines = { from, what, place }, tomtom = TomTom's waypoint, game = true,
-- before = the waypoint you had }. Pressing Map (or Waypoint) again on the same spot takes it off, and the waypoint you
-- had before comes back. One pin of ours at a time. Every pin says what it is and why: with TomTom its waypoint's
-- title (TomTom's own pin and arrow show it), without it the game's map pin, whose tooltip gets our lines.
local last

local function gameCan(map)
  return C_Map and C_Map.SetUserWaypoint and UiMapPoint
    and (not C_Map.CanSetUserWaypointOnMap or try(C_Map.CanSetUserWaypointOnMap, map)) and true or false
end

-- is our last pin still up?
local function lastUp()
  if not last then return false end
  if last.tomtom then return true end
  if last.game then
    if C_Map and C_Map.HasUserWaypoint then return plain(try(C_Map.HasUserWaypoint)) and true or false end
    return true
  end
  return false
end

function M.pinnedAt(map, x, y)
  return lastUp() and last.map == map and last.x == x and last.y == y
end

-- is our pin on one of these NPCs, for the same thing (what: "Pattern: Azure Silk Cloak"; nil: anything)? A vendor
-- pinned for a pattern is not "pinned" on the thread row that vendor also sells.
function M.pinnedAny(ids, what)
  if not (ids and lastUp() and last.npc) then return false end
  if what and last.what and what ~= last.what then return false end
  for _, id in ipairs(ids) do if id == last.npc then return true end end
  return false
end

function M.current() return lastUp() and last or nil end

local function sound(kit)
  local id = SOUNDKIT and SOUNDKIT[kit]
  if id and PlaySound then pcall(PlaySound, id) end
end

-- the place in plain words: "Thalanaar, Feralas, 89.0, 46.0"
local function placeText(map, x, y, npcId)
  local zone = M.zoneName(map)
  local town = npcId and ns.DATA.towns and ns.DATA.towns[npcId]
  return ("%s%s \194\183 %.1f, %.1f"):format(town and (town .. ", ") or "", zone, x, y)
end

-- How far a spot is from you: "~1,240 yards from you", "Kalimdor, far from you", "in your zone", or nil
function M.distanceText(map, x, y)
  local here, hx, hy = M.here()
  if not here then return nil end
  local c1, px, py
  if hx then c1, px, py = worldPos(here, hx, hy) end
  local c2, qx, qy = worldPos(map, x, y)
  if c1 and c2 and c1 == c2 then
    local d = math.sqrt((px - qx) ^ 2 + (py - qy) ^ 2)
    local n = math.floor(d / 10 + 0.5) * 10
    local s = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return ("~%s yards from you"):format(s)
  end
  local z = ns.DATA.zones[map]
  local zh = ns.DATA.zones[here]
  if here == map then return "in your zone" end
  local cont = z and ({ [0] = "Eastern Kingdoms", [1] = "Kalimdor" })[z[2]]
  if cont and zh and zh[2] ~= z[2] then return cont .. ", far from you" end
  if cont then return cont end
  return nil
end

-- The pin's words. ctx (optional): { why = "Buy" | "Learn" | "Sell" | "Train" | "Go to", what = "Pattern: Azure Silk
-- Cloak", source = "Tailoring guide" }. -> from, what ("Buy Pattern: Azure Silk Cloak from Brienna Starglow"), place
function M.lines(name, map, x, y, ctx, npcId)
  ctx = ctx or {}
  local from = ctx.source and ("From your %s (%s)"):format(ctx.source, ns.NAME or "EverlookDB Crafting")
    or ("From %s"):format(ns.NAME or "EverlookDB Crafting")
  local what
  if ctx.why and ctx.what then
    what = ("%s %s %s %s"):format(ctx.why, ctx.what, ctx.why == "Sell" and "at" or (ctx.why == "Deliver" or ctx.why == "Turn in") and "to" or "from", name)
  elseif ctx.why then
    what = ("%s: %s"):format(ctx.why, name)
  else
    what = name
  end
  return from, what, placeText(map, x, y, npcId)
end

-- The toast: a small card with a pin icon that says where the pin went, with Open map, Remove pin, Dismiss and an x in
-- its corner. Stays 4 seconds (and as long as the mouse is on it), then fades.
M.TOAST_SECS = 4
local toast
local function makeToast()
  if toast then return toast end
  local UI = LibStub("EverlookUI-1")
  local T = UI.MakeTheme(ns.ACCENT)
  local f = CreateFrame("Frame", "EverlookCraftPinToast", UIParent)
  f.eluiTheme = T
  f:SetSize(430, 112)
  f:SetFrameStrata("DIALOG")
  f:SetPoint("TOP", UIParent, "TOP", 0, -180)
  UI.WindowChrome(f, T)
  local function fs(size, color)
    local t = UI.Text(f, size, color)
    t:SetWordWrap(false)
    t:SetJustifyH("LEFT")
    return t
  end
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(22, 22)
  f.icon:SetPoint("TOPLEFT", 14, -12)
  UI.SetIcon(f.icon, "map")
  f.icon:SetVertexColor(ns.ACCENT[1], ns.ACCENT[2], ns.ACCENT[3])
  f.title = fs(T.font + 1, T.text)
  f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, 0)
  f.title:SetPoint("RIGHT", -40, 0)
  -- close: the x in the corner and Dismiss do the same
  local function dismiss() f.gen = f.gen + 1; f:Hide(); f:SetAlpha(1) end
  f.close = UI.CloseButton(f, T)
  f.close:ClearAllPoints()
  f.close:SetPoint("TOPRIGHT", -8, -8)
  f.close:SetScript("OnClick", dismiss)
  f.dismiss = UI.Button(f, "Dismiss", dismiss, 74)
  f.dismiss:SetHeight(20)
  f.dismiss:SetPoint("BOTTOMRIGHT", -14, 10)
  f.who = fs(T.font, T.gold)
  f.who:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
  f.who:SetPoint("RIGHT", -14, 0)
  f.place = fs(T.font, T.text)
  f.place:SetPoint("TOPLEFT", f.who, "BOTTOMLEFT", 0, -4)
  f.place:SetPoint("RIGHT", -14, 0)
  f.dist = fs(T.fontSmall + 1, T.muted)
  f.dist:SetPoint("BOTTOMLEFT", 14, 14)
  f.remove = UI.Button(f, "Remove pin", function() M.unpin(true) end, 96)
  f.remove:SetHeight(20)
  f.remove:SetPoint("RIGHT", f.dismiss, "LEFT", -6, 0)
  f.open = UI.Button(f, "Open map", function() if f.onOpen then f.onOpen() elseif f.map then M.openMap(f.map) end end, 86, "accent")
  f.open:SetHeight(20)
  f.open:SetPoint("RIGHT", f.remove, "LEFT", -6, 0)
  f.dist:SetPoint("RIGHT", f.open, "LEFT", -6, 0)
  -- a longer note that wraps (what isn't on the list), above the buttons
  f.extra = UI.Text(f, T.fontSmall + 1, T.muted)
  f.extra:SetPoint("TOPLEFT", f.place, "BOTTOMLEFT", 0, -6)
  f.extra:SetPoint("RIGHT", -14, 0)
  f.extra:SetJustifyH("LEFT")
  f.extra:SetWordWrap(true)
  f:EnableMouse(true)
  f.gen = 0
  local function later(secs)
    f.gen = f.gen + 1
    local g = f.gen
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(secs, function()
      if g ~= f.gen or not f:IsShown() then return end
      if f:IsMouseOver() then later(2) return end
      if UIFrameFadeOut then
        UIFrameFadeOut(f, 0.6, 1, 0)
        C_Timer.After(0.65, function() if g == f.gen then f:Hide(); f:SetAlpha(1) end end)
      else
        f:Hide()
      end
    end)
  end
  f.later = later
  f:SetScript("OnEnter", function() f.gen = f.gen + 1; f:SetAlpha(1) end)
  f:SetScript("OnLeave", function() later(3) end)
  f:Hide()
  toast = f
  return f
end

-- show the card. c = { ok, title, who, place, dist, map, err, icon ("map" | "check"), extra (a wrapping note),
-- open = { label, fn } (in place of Open map), noRemove }
function M.toast(c)
  local f = makeToast()
  local T = f.eluiTheme
  f.map = c.map
  f.onOpen = c.open and c.open.fn or nil
  f.open:SetText(c.open and c.open.label or "Open map")
  local UI = LibStub("EverlookUI-1")
  UI.SetIcon(f.icon, c.icon or "map")
  local col = c.icon == "check" and T.ok or ns.ACCENT
  f.icon:SetVertexColor(col[1], col[2], col[3])
  f.extra:SetText(c.extra or "")
  f.extra:SetShown(c.extra ~= nil)
  f:SetHeight(112 + (c.extra and math.ceil((f.extra:GetStringHeight() or 12) + 6) or 0))
  f.title:SetText(c.title)
  local tc = (c.err or c.warn) and T.danger or T.text
  f.title:SetTextColor(tc[1], tc[2], tc[3])
  f.who:SetText(c.who or "")
  f.place:SetText(c.err or c.place or "")
  if c.err then f.place:SetTextColor(T.danger[1], T.danger[2], T.danger[3]) else f.place:SetTextColor(T.text[1], T.text[2], T.text[3]) end
  f.dist:SetText(c.dist or "")
  f.remove:SetShown(c.ok and not c.noRemove and true or false)
  f.open:SetShown(c.map ~= nil or c.open ~= nil)
  if f.open:IsShown() then
    f.open:ClearAllPoints()
    if f.remove:IsShown() then f.open:SetPoint("RIGHT", f.remove, "LEFT", -6, 0) else f.open:SetPoint("RIGHT", f.dismiss, "LEFT", -6, 0) end
  end
  -- the bottom line runs to the first button shown, else to the edge
  f.dist:ClearAllPoints()
  f.dist:SetPoint("BOTTOMLEFT", 14, 14)
  local right = f.open:IsShown() and f.open or f.remove:IsShown() and f.remove or f.dismiss
  f.dist:SetPoint("RIGHT", right, "LEFT", -6, 0)
  f:SetAlpha(1)
  f:Show()
  f.later(M.TOAST_SECS)
  return f
end

-- Feedback for a button that did something (Add to shopping list, Queue next steps): a quiet chime, a short flash
-- on the button with its label "Added" and a tick for 1.5 s, and the card saying what happened.
-- c = the card (M.toast), plus button, done ("Added"), chime (false: no sound)
M.CHIME = 120 -- SOUNDKIT.LOOT_WINDOW_COIN_SOUND, in the 1.x client
function M.cheer(c)
  local b = c.button
  if c.chime ~= false and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND) or M.CHIME, "SFX") end
  if b and b.label and b.GetText then
    local UI = LibStub("EverlookUI-1")
    if not b.cheerGlow then
      b.cheerGlow = b:CreateTexture(nil, "OVERLAY")
      b.cheerGlow:SetAllPoints(b)
      b.cheerGlow:SetColorTexture(0.38, 0.81, 0.53, 0.45)
      b.cheerTick = b:CreateTexture(nil, "OVERLAY")
      b.cheerTick:SetSize(12, 12)
      UI.SetIcon(b.cheerTick, "check")
      b.cheerTick:SetVertexColor(0.38, 0.81, 0.53)
    end
    b.cheerGen = (b.cheerGen or 0) + 1
    local g = b.cheerGen
    if not b.cheerLabel then b.cheerLabel = b:GetText() end
    b:SetText(c.done or "Added")
    b.cheerTick:ClearAllPoints()
    b.cheerTick:SetPoint("RIGHT", b.label, "LEFT", -3, 0)
    b.cheerTick:Show()
    b.cheerGlow:SetAlpha(1)
    b.cheerGlow:Show()
    if C_Timer and C_Timer.After then
      for k = 1, 6 do C_Timer.After(k * 0.08, function() if g == b.cheerGen then b.cheerGlow:SetAlpha(1 - k / 6) end end) end
      C_Timer.After(1.5, function()
        if g ~= b.cheerGen then return end
        b:SetText(b.cheerLabel); b.cheerLabel = nil
        b.cheerTick:Hide(); b.cheerGlow:Hide()
      end)
    end
  end
  c.noRemove = true
  return M.toast(c)
end
ns.cheer = M.cheer

-- open the world map on a zone
function M.openMap(map)
  if OpenWorldMap then pcall(OpenWorldMap, map) return end
  if WorldMapFrame then
    if not WorldMapFrame:IsShown() and ToggleWorldMap then pcall(ToggleWorldMap) end
    if WorldMapFrame.SetMapID then pcall(WorldMapFrame.SetMapID, WorldMapFrame, map) end
  end
end

-- the game's map pin: its tooltip on the world map says whose it is, and the on-screen marker too (when the client
-- has one). Only while the game's waypoint is ours (same spot).
local function oursInGame()
  if not (lastUp() and last.game and C_Map and C_Map.GetUserWaypoint) then return false end
  local wp = try(C_Map.GetUserWaypoint)
  if not wp or not wp.position then return false end
  local px, py = try(wp.position.GetXY, wp.position)
  px, py = plain(px), plain(py)
  return plain(wp.uiMapID) == last.map and px and math.abs(px * 100 - last.x) < 0.2 and math.abs(py * 100 - last.y) < 0.2 or false
end
M.oursInGame = oursInGame

function M.addPinLines(tip)
  if not (tip and oursInGame()) then return false end
  tip:AddLine(" ")
  tip:AddLine(last.lines[1], 0.35, 0.66, 1)
  tip:AddLine(last.lines[2], 1, 0.82, 0, true)
  tip:AddLine(last.lines[3], 0.9, 0.9, 0.9)
  tip:Show()
  return true
end

local hooked
local screenLabel
local function hookGamePin()
  if hooked then return end
  hooked = true
  if hooksecurefunc and WaypointLocationPinMixin and WaypointLocationPinMixin.OnMouseEnter then
    hooksecurefunc(WaypointLocationPinMixin, "OnMouseEnter", function() M.addPinLines(GameTooltip) end)
  end
end

-- under the on-screen waypoint marker (SuperTrackedFrame, when the client has it): what the pin is for
local function showScreenLabel()
  local st = rawget(_G, "SuperTrackedFrame")
  if not st then return end
  if not screenLabel then
    screenLabel = st:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    screenLabel:SetPoint("TOP", st, "BOTTOM", 0, -18)
  end
  if oursInGame() then
    screenLabel:SetText(last.lines[2])
    screenLabel:Show()
  else
    screenLabel:Hide()
  end
end
M.showScreenLabel = showScreenLabel

-- Take our pin off again (the game's waypoint you had before it comes back). True when there was one. say: print
-- and show the card ("Pin removed: ...").
function M.unpin(say)
  if not last then return false end
  local was = last
  last = nil
  local done = false
  local tt = rawget(_G, "TomTom")
  if was.tomtom and tt and tt.RemoveWaypoint then done = pcall(tt.RemoveWaypoint, tt, was.tomtom) or done end
  if was.game and C_Map and C_Map.ClearUserWaypoint then
    done = pcall(C_Map.ClearUserWaypoint) or done
    if was.before then pcall(C_Map.SetUserWaypoint, was.before) end
  end
  showScreenLabel()
  if say then
    sound("UI_MAP_WAYPOINT_REMOVE")
    ns.print(("pin removed: %s, %s."):format(was.name or "?", was.lines[3]))
    M.toast({ title = "Pin removed", who = was.lines[2], place = was.lines[3] })
  end
  if ns.guide and ns.guide.render then pcall(ns.guide.render) end
  return done
end

-- set a pin: TomTom's when installed (its title says what it is; no unlabelled game pin as well), else the game's.
-- -> true, or false and why
local function set(rec)
  local before = lastUp() and last.before or nil
  local hadOurs = lastUp() and last.game
  local tt = rawget(_G, "TomTom")
  -- our earlier pin goes: one pin of ours at a time
  if last and last.tomtom and tt and tt.RemoveWaypoint then pcall(tt.RemoveWaypoint, tt, last.tomtom) end
  if tt and tt.AddWaypoint then
    local title = table.concat(rec.lines, "\n")
    local ok, uid = pcall(tt.AddWaypoint, tt, rec.map, rec.x / 100, rec.y / 100, { title = title, from = ns.NAME, persistent = false })
    if ok then
      rec.tomtom = uid or true
      if hadOurs and C_Map and C_Map.ClearUserWaypoint then
        pcall(C_Map.ClearUserWaypoint)
        if before then pcall(C_Map.SetUserWaypoint, before) end
      end
      last = rec
      return true
    end
  end
  if not gameCan(rec.map) then
    last = nil
    return false, "the game can't put a pin on this map (a dungeon or a map without pins)"
  end
  -- the waypoint you had (not one of ours): it comes back when our pin goes
  if not hadOurs and C_Map.GetUserWaypoint then before = try(C_Map.GetUserWaypoint) or nil end
  local ok = pcall(function()
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(rec.map, rec.x / 100, rec.y / 100))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  end)
  if not ok then
    last = nil
    return false, "the game refused the pin"
  end
  rec.game, rec.before = true, before
  last = rec
  hookGamePin()
  showScreenLabel()
  return true
end

-- pin a spot with its words, say where it went (chat and the card), or take it off when it is the one up
local function pinSpot(map, x, y, name, ctx, npcId)
  local from, what, place = M.lines(name, map, x, y, ctx, npcId)
  if M.pinnedAt(map, x, y) then
    M.unpin(true)
    return false
  end
  local rec = { map = map, x = x, y = y, npc = npcId, name = name, what = ctx and ctx.what or nil, lines = { from, what, place } }
  local ok, why = set(rec)
  local forWhat = ctx and ctx.what and (" \194\183 for " .. ctx.what) or ""
  local where = npcId and ns.sources and ns.sources.npcPlace(npcId) or (name .. ", " .. M.zoneName(map))
  if ok then
    sound("UI_MAP_WAYPOINT_CLICK_TO_PLACE")
    ns.print(("Pinned on your %s: %s %.1f %.1f%s. Press Map again to remove."):format(rec.tomtom and "map (TomTom)" or "map",
      where, x, y, forWhat))
    M.toast({ ok = true, title = rec.tomtom and "Pinned on your map (TomTom)" or "Pinned on your map",
      who = name .. (ctx and ctx.what and (" \194\183 " .. ctx.what) or ""), place = place, dist = M.distanceText(map, x, y), map = map })
  else
    ns.print(("couldn't pin %s: %s. It is at %s %.1f %.1f."):format(name, why, M.zoneName(map), x, y))
    M.toast({ title = "Couldn't pin " .. name, who = what, err = why .. ".", place = place, map = map })
  end
  return ok
end

-- A waypoint on a spot (uiMapID, x, y in 0-100). label: what it is ("Writ: ..."). Asked again for the spot it is on:
-- the waypoint goes (false).
function M.pinAt(map, x, y, label, ctx)
  if not map or map == 0 or not x or not y then
    ns.print("no known spot for that.")
    return false
  end
  return pinSpot(map, x, y, label or "?", ctx)
end

-- Pin an NPC. ctx (optional): what for ({ why, what, source }, M.lines). Asked again for the NPC it is on: the pin
-- goes (false).
function M.pin(id, ctx)
  local n = npc(id)
  if not n or not n[3] or n[3] == 0 then
    ns.print("no known spot for that NPC.")
    return false
  end
  return pinSpot(n[3], n[4], n[5], n[1], ctx, id)
end
