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

-- The pin we set last: { map, x, y, label, tomtom = TomTom's waypoint, game = true, before = the waypoint you had }.
-- Pressing Map (or Waypoint) again on the same spot takes it off, and the waypoint you had before comes back.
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

-- Take our pin off again (the game's waypoint you had before it comes back). True when there was one.
function M.unpin()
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
  return done
end

local REMOVE_HINT = " Press it again to take the pin off."

-- set a pin; game/tomtom say where it may go ("first": TomTom, else the game's; "both")
local function set(map, x, y, label, how)
  local before = lastUp() and last.before or nil
  local hadOurs = lastUp() and last.game
  local rec = { map = map, x = x, y = y, label = label }
  local tt = rawget(_G, "TomTom")
  local function tomtom()
    if not (tt and tt.AddWaypoint) then return false end
    local ok, uid = pcall(tt.AddWaypoint, tt, map, x / 100, y / 100, { title = label, from = ns.NAME })
    if ok then rec.tomtom = uid or true end
    return ok and true or false
  end
  local function game()
    if not gameCan(map) then return false end
    -- the waypoint you had (not one of ours): it comes back when our pin goes
    if not hadOurs and C_Map.GetUserWaypoint then before = try(C_Map.GetUserWaypoint) or nil end
    local ok = pcall(function()
      C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, x / 100, y / 100))
      if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    end)
    if ok then rec.game = true end
    return ok and true or false
  end
  -- our earlier TomTom pin goes: one pin of ours at a time
  if last and last.tomtom and tt and tt.RemoveWaypoint then pcall(tt.RemoveWaypoint, tt, last.tomtom) end
  local pinned
  if how == "first" then
    pinned = tomtom()
    if not pinned then
      pinned = game()
    elseif hadOurs and C_Map and C_Map.ClearUserWaypoint then
      pcall(C_Map.ClearUserWaypoint)
      if before then pcall(C_Map.SetUserWaypoint, before) end
      before = nil
    end
  else
    local g = game()
    pinned = tomtom() or g
  end
  rec.before = rec.game and before or nil
  last = pinned and rec or nil
  return pinned
end

-- A waypoint on a spot (uiMapID, x, y in 0-100): TomTom's when installed, else the game's own map pin (followed on
-- screen). Prints where it is; true when one was set. Asked again for the spot it is on: the waypoint goes (false).
function M.pinAt(map, x, y, label)
  if not map or map == 0 or not x or not y then
    ns.print("no known spot for that.")
    return false
  end
  if M.pinnedAt(map, x, y) then
    M.unpin()
    ns.print(("waypoint removed: %s."):format(label or "?"))
    return false
  end
  local pinned = set(map, x, y, label, "first")
  ns.print(("%s%s, %s %.1f %.1f.%s"):format(pinned and "waypoint: " or "", label or "?", M.zoneName(map), x, y,
    pinned and REMOVE_HINT or ""))
  return pinned
end

-- Pin an NPC on the world map (followed on screen) and in TomTom, if installed. Prints where it is. Asked again for
-- the NPC it is on: the pin goes (false).
function M.pin(id)
  local n = npc(id)
  if not n or not n[3] or n[3] == 0 then
    ns.print("no known spot for that NPC.")
    return false
  end
  local map, x, y, label = n[3], n[4], n[5], n[1]
  if M.pinnedAt(map, x, y) then
    M.unpin()
    ns.print(("pin removed: %s."):format(label))
    return false
  end
  local pinned = set(map, x, y, label, "both")
  ns.print(("%s%s, %s %.1f %.1f.%s"):format(pinned and "pinned " or "", label, M.zoneName(map), x, y,
    pinned and REMOVE_HINT or ""))
  return pinned
end
