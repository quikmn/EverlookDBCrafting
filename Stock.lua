-- Stock across your characters: what each one has in its bags (the reagent bag too) and, from its last bank visit, in
-- its bank and reagent bank. Kept per character in EverlookCraftDB (this PC only, never uploaded). Bags are counted
-- again 2 seconds after they change; the bank while it is open.
-- With EverlookDB Auctions (API v7) loaded, its inventory is the one store for every EverlookDB addon: it also knows
-- each character's mail (and mail on its way from another of yours), auctions and guild bank. Then this file reads
-- from there (mail counts as having it) and doesn't count by itself; without it, everything works as before.
local _, ns = ...
local try, plain = ns.try, ns.plain

local St = {}
ns.stock = St

-- EverlookDB Inventory (EverlookInventoryAPI), the one store when it is loaded: it also knows the characters on your
-- other WoW accounts (from the EverlookDB App). Handed out in the shape EverlookDB Auctions' inventory has (count's
-- chars with me, name, bags, bank, mail, listed), only the characters that can mail you; one on another account
-- carries other = true and its account's name.
local adapter
local listening = false
local function fromInventory(api)
  if adapter and adapter.api == api then return adapter end
  local function n(v) return tonumber(v) or 0 end
  -- Inventory copies its record on each count: the guide asks for the same items many times per redraw, so the
  -- answers are kept until Inventory says something changed (St.listen); without that signal nothing is kept
  local memo = {}
  St.dropCounts = function() memo = {}; St.charList = nil end
  adapter = {
    api = api,
    count = function(item)
      if listening and memo[item] ~= nil then return memo[item] or nil end
      local out = adapter.read(item)
      if listening then memo[item] = out or false end
      return out
    end,
    read = function(item)
      local r = api.count(item)
      if type(r) ~= "table" then return nil end
      local out = { chars = {} }
      for _, e in ipairs(type(r.chars) == "table" and r.chars or {}) do
        -- a character with none of it is left out (most are, for most items): fewer tables per count
        if type(e) == "table" and (e.me or e.here) and (e.me or n(e.bags) + n(e.bank) + n(e.reagents) + n(e.mail)
          + n(e.incoming) + n(e.ah) + n(e.equipped) > 0) then
          out.chars[#out.chars + 1] = { name = e.name, me = e.me, other = e.other, account = e.account,
            bags = n(e.bags), bank = n(e.bank) + n(e.reagents), mail = n(e.mail) + n(e.incoming), listed = n(e.ah),
            worn = n(e.equipped) }
        end
      end
      return out
    end,
    owned = function(withAlts) return api.owned(withAlts) end,
    bagsOf = function(name, realmID) return api.bagsOf(name, realmID) end,
    characters = function() return api.chars() end,
    onChange = function(fn) return api.onChange(fn) end,
  }
  return adapter
end

-- The shared inventory: EverlookDB Inventory's, else EverlookDB Auctions' (EverlookDBAuctionsAPI.inventory), or nil.
function St.shared()
  local inv = rawget(_G, "EverlookInventoryAPI")
  if type(inv) == "table" and (tonumber(inv.version) or 0) >= 1 and type(inv.count) == "function" then
    return fromInventory(inv)
  end
  local api = rawget(_G, "EverlookDBAuctionsAPI")
  if not api or (tonumber(api.version) or 0) < 7 then return nil end
  inv = api.inventory
  return type(inv) == "table" and type(inv.count) == "function" and inv or nil
end

local BAGS = { 0, 1, 2, 3, 4, 5 }                         -- backpack, four bags, the reagent bag
local BANK = { -1, 6, 7, 8, 9, 10, 11, 12, -3 }           -- bank, bank bags, reagent bank

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return plain(try(C_Container.GetContainerNumSlots, bag)) or 0 end
  return plain(try(GetContainerNumSlots, bag)) or 0
end

local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = try(C_Container.GetContainerItemInfo, bag, slot)
    if info then return plain(info.itemID), plain(info.stackCount) end
    return nil
  end
  local _, count, _, _, _, _, _, _, _, id = try(GetContainerItemInfo, bag, slot)
  return plain(id), plain(count)
end

function St.count(bags)
  local out = {}
  for _, bag in ipairs(bags) do
    for slot = 1, numSlots(bag) do
      local id, n = slotItem(bag, slot)
      if id then out[id] = (out[id] or 0) + (n or 1) end
    end
  end
  return out
end

function St.readBags()
  if St.shared() then return end
  local me = ns.me()
  if not me then return end
  me.bags, me.bagsAt = St.count(BAGS), time()
  if ns.onStock then ns.onStock() end
end

-- Free bag slots now (backpack, bags, reagent bag), from the game; nil when the game can't tell
function St.freeSlots()
  local get = C_Container and C_Container.GetContainerNumFreeSlots or rawget(_G, "GetContainerNumFreeSlots")
  if not get then return nil end
  local free, any = 0, false
  for _, bag in ipairs(BAGS) do
    -- a bag for one kind of thing (a herb pouch, a soul bag: family ~= 0) holds no cloth; the reagent bag holds materials
    local n, family = try(get, bag)
    n, family = plain(n), plain(family)
    if type(n) == "number" and (bag == 5 or not family or family == 0) then free, any = free + n, true end
  end
  return any and free or nil
end

-- How many of an item go in one bag slot: the game's stack size; before it has loaded the item, 20 for a material
-- (cloth, thread, dye), 10 for a good that trades (a bolt), 1 for anything else a recipe makes (a shirt)
function St.stackSize(id)
  local n = C_Item and C_Item.GetItemMaxStackSizeByID and plain(try(C_Item.GetItemMaxStackSizeByID, id))
  if not n and GetItemInfo then n = plain(select(8, try(GetItemInfo, id))) end
  if type(n) == "number" and n > 0 then return n end
  local m = ns.DATA and ns.DATA.made and ns.DATA.made[id]
  if m then return m[2] == 1 and 10 or 1 end
  return 20
end

function St.readBank()
  if St.shared() then return end
  local me = ns.me()
  if not me then return end
  me.bank, me.bankAt = St.count(BANK), time()
  if ns.onStock then ns.onStock() end
end

-- How many of an item: { bags, bank, mail (this character), alts (your others on this realm or a connected one, same
-- faction: mail crosses neither realms nor factions, so those characters don't count), byChar = { { name, n } } }.
-- mail is only known with EverlookDB Auctions or EverlookDB Inventory. With EverlookDB Inventory, alts on your other
-- WoW account count too: their byChar entries have other = true, and res.other is how many of alts are there.
-- St.who(c) names one: "Isa (other account)".
local function rawHave(id)
  local inv = St.shared()
  if inv then
    local r = try(inv.count, id)
    local res = { bags = 0, bank = 0, mail = 0, alts = 0, byChar = {} }
    for _, e in ipairs(type(r) == "table" and r.chars or {}) do
      if e.me then
        res.bags, res.bank, res.mail = e.bags or 0, e.bank or 0, e.mail or 0
      else
        local n = (e.bags or 0) + (e.bank or 0) + (e.mail or 0)
        if n > 0 then
          res.alts = res.alts + n
          res.byChar[#res.byChar + 1] = { name = e.name or "?", n = n, other = e.other and true or nil, account = e.account }
          if e.other then res.other = (res.other or 0) + n end
        end
      end
    end
    table.sort(res.byChar, function(x, y) return x.n > y.n end)
    return res
  end
  local db = EverlookCraftDB
  local guid, realms = ns.guid(), ns.mailRealms()
  local res = { bags = 0, bank = 0, mail = 0, alts = 0, byChar = {} }
  for g, c in pairs(db and db.chars or {}) do
    local b, k = (c.bags or {})[id] or 0, (c.bank or {})[id] or 0
    if g == guid then
      res.bags, res.bank = b, k
    elseif b + k > 0 and ns.canMail(c, realms) then
      res.alts = res.alts + b + k
      res.byChar[#res.byChar + 1] = { name = c.name or "?", n = b + k }
    end
  end
  table.sort(res.byChar, function(x, y) return x.n > y.n end)
  return res
end

-- Characters left out for some items: St.skip = { [St.charKey(c)] = { [id] = true } } (nil: none). The guide sets it
-- for the route: a character the route would only fetch a few coppers' worth from is bought instead (GuideWindow,
-- "buy instead of fetching when it's cheap"), so have / need, the shopping list and the planner all agree.
St.skip = nil
function St.charKey(c)
  return tostring(c and c.name) .. "\1" .. tostring(c and c.account or "") .. (c and c.other and "\1o" or "")
end

-- St.memo: while the guide works out its rows (St.memo = {} then nil), an item's answer is worked out once per set of
-- left-out characters (St.skip) and shared: the guide asks for the same items many times per redraw. Read only.
St.memo = nil
function St.have(id)
  local memo = St.memo
  if memo then
    local byId = memo[St.skip or false]
    if not byId then byId = {}; memo[St.skip or false] = byId end
    local r = byId[id]
    if r then return r end
    r = St.haveNow(id)
    byId[id] = r
    return r
  end
  return St.haveNow(id)
end
function St.haveNow(id)
  local res = rawHave(id)
  -- mail an alt sent for this character's route, not seen here yet (Asks.lua); EverlookDB Inventory counts it itself
  if ns.asks and ns.asks.incoming and not St.shared() then
    local n = ns.asks.incoming(id, res.bags + res.bank + (res.mail or 0))
    if n > 0 then res.mail = (res.mail or 0) + n end
  end
  local skip = St.skip
  if not skip then return res end
  local keep = {}
  for _, c in ipairs(res.byChar) do
    local sk = skip[St.charKey(c)]
    if sk and sk[id] then
      res.alts = res.alts - c.n
      if c.other then res.other = (res.other or 0) - c.n end
    else
      keep[#keep + 1] = c
    end
  end
  res.byChar = keep
  return res
end

-- How old what we know of a character's bags is: { bagsAt, at (last seen), live, stale } or nil when not known.
-- Stale: older than St.STALE (30 min), or the character was played after its bags were read; a live peer (EverlookDB
-- Inventory with both clients online) is never stale. Our own record (no Inventory): its bagsAt, the same way.
St.STALE = 1800
function St.ageOf(c)
  if type(c) ~= "table" then return nil end
  local inv = St.shared()
  local rec
  if inv and type(inv.characters) == "function" then
    local list = St.charList
    if not list then list = try(inv.characters) or {}; if listening then St.charList = list end end
    for _, x in ipairs(list) do
      if x.name == c.name and (not c.account or x.account == c.account) and (not x.other) == (not c.other) then rec = x break end
    end
  else
    for _, x in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do if x.name == c.name then rec = x break end end
  end
  if not rec then return nil end
  local bagsAt = tonumber(rec.bagsAt) or tonumber(rec.at)
  if not bagsAt then return nil end
  local at = tonumber(rec.lastSeen) or tonumber(rec.at)
  local live = rec.live and true or false
  local stale = not live and ((time() - bagsAt > St.STALE) or (at ~= nil and at > bagsAt + 300))
  return { bagsAt = bagsAt, at = at, live = live, stale = stale }
end

-- Gold on your characters that can mail you: { { name, money, me, other, account } }, the most first. EverlookDB
-- Inventory's (your other WoW account too), else EverlookDB Auctions' inventory, else this addon's own record (the
-- gold each character had when last played here).
function St.gold()
  local out = {}
  local inv = rawget(_G, "EverlookInventoryAPI")
  local list
  if type(inv) == "table" and type(inv.gold) == "function" then
    local _, l = try(inv.gold, true)
    list = type(l) == "table" and l or nil
  end
  if not list then
    local api = rawget(_G, "EverlookDBAuctionsAPI")
    local ai = api and (tonumber(api.version) or 0) >= 7 and api.inventory
    if type(ai) == "table" and type(ai.gold) == "function" then
      local _, l = try(ai.gold)
      list = type(l) == "table" and l or nil
    end
  end
  if list then
    for _, e in ipairs(list) do
      if type(e) == "table" and (e.me or e.here ~= false) then
        out[#out + 1] = { name = e.name or "?", money = tonumber(e.money) or 0, me = e.me and true or nil,
          other = e.other and true or nil, account = e.account }
      end
    end
  else
    local guid, realms = ns.guid(), ns.mailRealms()
    for g, c in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do
      if type(c) == "table" and c.money and (g == guid or ns.canMail(c, realms)) then
        out[#out + 1] = { name = c.name or "?", money = c.money, me = g == guid or nil }
      end
    end
  end
  table.sort(out, function(x, y) return x.money > y.money end)
  return out
end

-- a character of St.have's byChar as a name: "Isa (other account)" for one on your other WoW account
function St.who(c)
  if type(c) ~= "table" then return "?" end
  return tostring(c.name or "?") .. (c.other and " (other account)" or "")
end

-- the amount that counts for planning: bags and bank, plus your alts' unless "don't count my alts" is on
function St.usable(id)
  local h = St.have(id)
  return h.bags + h.bank + (h.mail or 0) + (ns.settings().noAlts and 0 or h.alts)
end

-- What counts as "have" on a skill-up route: St.usable, or with "Buy everything for the route" (noOwn) only your
-- bags, where what you buy lands (nothing you already had is planned in, but what you buy now ticks off).
function St.forRoute(id)
  if ns.settings().noOwn then return St.have(id).bags end
  if ns.routeNoAlts() then local h = St.have(id) return h.bags + h.bank + (h.mail or 0) end
  return St.usable(id)
end

-- every item you have, for the planner: { [id] = n } (your alts on this realm or a connected one, as St.have);
-- empty with "Buy everything for the route" on
function St.owned()
  local out = St.ownedAll()
  if ns.settings().noAlts or ns.settings().noOwn then return out end
  if ns.routeNoAlts() then return St.ownedAll(true) end
  -- less what the characters left out for an item have of it (St.skip)
  for _, items in pairs(St.skip or {}) do
    for id in pairs(items) do
      if out[id] then
        local h = rawHave(id)
        local n = 0
        for _, c in ipairs(h.byChar) do local sk = St.skip[St.charKey(c)]; if sk and sk[id] then n = n + c.n end end
        out[id] = math.max(0, out[id] - n)
      end
    end
  end
  return out
end

-- here: this character only (one AH trip)
function St.ownedAll(here)
  local out = {}
  if ns.settings().noOwn then return out end
  local noAlts = here or ns.settings().noAlts
  local inv = St.shared()
  if inv then
    local t = try(inv.owned, not noAlts)
    return type(t) == "table" and t or out
  end
  local guid, realms = ns.guid(), ns.mailRealms()
  for g, c in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do
    if g == guid or (not noAlts and ns.canMail(c, realms)) then
      for _, t in ipairs({ c.bags or {}, c.bank or {} }) do
        for id, n in pairs(t) do out[id] = (out[id] or 0) + n end
      end
    end
  end
  return out
end

-- What a character had in its bags when last seen ({ [item] = n }, a copy), for Crafting profit's "can make it now".
function St.bagsOf(c)
  if type(c) ~= "table" then return nil end
  local inv = St.shared()
  if inv and c.name then
    local b = try(inv.bagsOf, c.name, c.realmID)
    if type(b) == "table" then return b end
  end
  local out = {}
  for id, n in pairs(type(c.bags) == "table" and c.bags or {}) do out[id] = n end
  return out
end

-- What one character carries, for the Characters list: { bags, bank, bankAt, seenAt, shared }. bags/bank are item
-- totals, nil when not known. With EverlookDB Auctions' inventory this addon stops counting, so its own saved counts
-- are old: the bags come from the inventory instead (when it has seen the character), and the bank, which the
-- inventory doesn't hand out per character, is left out rather than shown stale.
local function total(t)
  local n = 0
  for _, v in pairs(type(t) == "table" and t or {}) do n = n + (tonumber(v) or 0) end
  return n
end
function St.charCounts(c)
  if type(c) ~= "table" then return {} end
  local inv = St.shared()
  if not inv then
    return { bags = c.bags and total(c.bags) or nil, bank = c.bank and total(c.bank) or nil, bankAt = c.bankAt,
      seenAt = c.bagsAt }
  end
  local res = { shared = true }
  local b = c.name and try(inv.bagsOf, c.name, c.realmID)
  if type(b) == "table" then res.bags = total(b) end
  local list = type(inv.characters) == "function" and try(inv.characters)
  for _, e in ipairs(type(list) == "table" and list or {}) do
    if e.name == c.name then res.seenAt = tonumber(e.at); break end
  end
  return res
end

-- EverlookDB Inventory (or Auctions) read new counts: the kept answers go, the windows that show them follow
function St.listen()
  local inv = St.shared()
  if listening or not inv or type(inv.onChange) ~= "function" then return end
  listening = true
  pcall(inv.onChange, function()
    if St.dropCounts then St.dropCounts() end
    if ns.onStock then pcall(ns.onStock) end
  end)
end

local pending = false
ns.on("BAG_UPDATE_DELAYED", function()
  if not EverlookCraftDB or pending then return end
  pending = true
  -- half a second: what you just bought or took from the mail ticks off right away (a burst of bag events counts once)
  C_Timer.After(0.5, function()
    pending = false
    St.readBags()
    if St.bankOpen then St.readBank() end
  end)
end)
ns.on("PLAYER_ENTERING_WORLD", function()
  St.listen()
  if EverlookCraftDB then C_Timer.After(3, St.readBags) end
end)
ns.on("BANKFRAME_OPENED", function()
  if not EverlookCraftDB then return end
  St.bankOpen = true
  C_Timer.After(0.5, St.readBank)
end)
ns.on("BANKFRAME_CLOSED", function() St.bankOpen = false end)
-- sorting the bank fires this once per slot: count it once things settle
local bankPending = false
ns.on("PLAYERBANKSLOTS_CHANGED", function()
  if not St.bankOpen or not EverlookCraftDB or bankPending then return end
  bankPending = true
  C_Timer.After(0.5, function()
    bankPending = false
    if St.bankOpen then St.readBank() end
  end)
end)
