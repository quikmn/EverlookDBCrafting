-- The Skill-Up guide: a small movable checklist that walks your route. The current step on top (its live skill bar,
-- the chance of a skill-up now in the recipe's colour, crafts left and what to buy for 9 times out of 10), then the
-- route as trips (Trips.lua: one load of your bags each): the current trip in full (what to bring from your bags,
-- bank, mail and alts or buy, what to make first, what to learn and from which trainer, the steps with their tools,
-- what to sell or bank after), the later trips one line each, and the whole route's shopping list, folded. A section
-- ticks green when it is done; a step is done when your skill passes its end (right-click a step: find another recipe
-- or show the recipe; marks saved by older versions are listed under Done steps at the bottom, each with Not done). Back / Forward in the card step through the route's steps. "Add to shopping list" puts the auction
-- house part on a shopping list there. "Queue next steps" puts the current step and the two after it in the crafting
-- queue (as many crafts as each still takes), so Craft next in the profession window walks the route.
-- The step card crafts: "Craft 9" (what the step still takes, capped by the materials in your bags) and "Craft 1",
-- opening the profession window with the same click when it is closed; the book selects the step's recipe in that
-- window. While crafting, a cast bar under the step line (CraftNow.lua follows the casts).
local _, ns = ...

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba
local try, plain = ns.try, ns.plain

local G = { offset = 0, renders = 0 }
ns.guide = G

-- 440 wide: the bottom bar's three buttons side by side with room, and the rows' long lines at the family's body size
local W, ROW, PAD = 440, 22, 14
local STEPBAR = 24 -- the step bar above the card (Previous step / Step n of m / Next step)
local T
local LINK = "|cff7fb4ff" -- a word in a row you can click (Undo, Not done)

local function settings() return ns.settings() end

local function skillOf()
  return G.skill or (EverlookCraftChar and EverlookCraftChar.lastSkill)
end

local function route() local s = skillOf() return s and ns.plans.saved(s) end

---------------------------------------------------------------------------------------------------------------------
-- Rows

-- The trips of a route from skill s (ns.trips.build) with what the game and the addon know: your free bag slots (plus
-- the room the route's own items in your bags take), what you own where, the trainers for your side.
function G.trips(rt, skillNow)
  local Pl, St = ns.plans, ns.stock
  local buffer = settings().buffer
  local noOwn, noAlts = settings().noOwn, ns.routeNoAlts()
  -- every item the route still uses, for the room its stacks in your bags already take
  local need = Pl.remaining(rt, skillNow)
  local free = St.freeSlots and St.freeSlots()
  local assumed = free == nil
  free = free or ns.trips.DEFAULT_FREE
  if not assumed then
    for id in pairs(need) do
      local b = St.have(id).bags
      if b > 0 then free = free + math.ceil(b / St.stackSize(id) - 1e-6) end
    end
  end
  -- a step after step i that uses an item: looked up when asked (a few times per redraw), no sets built per redraw
  local function laterUse(id, i)
    for j = i + 1, #rt.steps do
      local r = Pl.recipe(rt.skill, rt.steps[j].spell)
      local mats = r and ns.matsOf(r)
      if mats then for _, m in ipairs(mats) do if m[1] == id then return true end end end
    end
    return false
  end
  local side = rt.side or ns.side()
  local _, maxSkill = Pl.skillNow(rt.skill)
  local done = EverlookCraftChar.done[rt.skill] or {}
  local ctx = {
    skillNow = skillNow, free = free,
    stack = St.stackSize, recipe = function(spell) return Pl.recipe(rt.skill, spell) end,
    knows = function(spell) return Pl.knows(rt.skill, spell) end,
    matsOf = ns.matsOf, makerOf = function(id) return Pl.makerOf(rt, id) end,
    have = function(id)
      local h = St.have(id)
      if noOwn then return { bags = h.bags, bank = 0, mail = 0, byChar = {} } end
      return h
    end,
    noAlts = noAlts,
    crafts = function(st, s) local n, n90 = Pl.craftsLeft(rt, st, s) return buffer and n90 or n end,
    done = function(i) return done[i] end,
    chance = ns.planner.chance, ranks = ns.DATA.ranks[rt.skill], side = side, maxSkill = maxSkill,
    usable = function(id) local n = ns.DATA.npcs[id] return n ~= nil and ns.map.usable(n[2], side) end,
    nearest = function(ids) return (ns.map.nearest(ids, side)) end,
    laterUse = laterUse,
  }
  -- the quests before the Discolored potions: their items come on the trip with the first Discolored step
  local qc = Pl.questChain(rt, skillNow)
  if qc then
    -- the first step still ahead from the Discolored one on: the trip with its first part brings them
    local first
    for i = qc.at, #rt.steps do
      if not done[i] and not (skillNow and skillNow >= rt.steps[i].to) then first = i; break end
    end
    ctx.extra = function(steps)
      for _, c in ipairs(steps) do
        if c.i == first and (c.part or 1) == 1 then return qc.items end
      end
    end
  end
  -- Fetch from a character only when it is worth logging on to: what it saves (its items at what buying them costs,
  -- less postage and a few minutes of your time) is at least the set gold and share of the route's materials. Cheap
  -- vendor goods are bought, never fetched. Planned first with every character, then again without what is left out
  -- (St.skip: have / need, shopping list, planner agree).
  St.skip = nil
  local trips = ns.trips.build(rt, ctx)
  local skipped, plan = {}, {}
  local s = settings()
  if s.cheapFetch ~= false and not noAlts and not noOwn then
    plan = ns.trips.fetchPlan(trips, {
      price = function(id) return (ns.prices.unit(id)) end,
      how = function(id) local _, how = ns.prices.unit(id) return how end,
      keyOf = St.charKey, gold = math.floor((tonumber(s.fetchGold) or 2) * 10000 + 0.5), share = (tonumber(s.fetchShare) or 10) / 100,
      takeCheap = s.fetchCheap, postage = 30, logonMin = 3, per10 = math.max(1, tonumber(s.timeGold) or 1) * 10000 })
    local skip, any = {}, false
    for _, x in ipairs(plan) do
      if #x.skip > 0 then
        skip[x.key] = x.ids; any = true
        local cost = 0
        for _, e in ipairs(x.skip) do cost = cost + (e.value or 0) end
        skipped[#skipped + 1] = { key = x.key, c = x.c, items = x.skip, cost = cost, ids = x.ids, worth = x.worth, saves = x.saves }
      end
    end
    if any then
      St.skip = skip
      trips = ns.trips.build(rt, ctx)
    end
  end
  trips.fetchPlan = plan
  trips.free, trips.assumed, trips.skipped = free, assumed, skipped
  -- what each trip costs on the way, and where each product it clears out goes: sold, or disenchanted by one of your
  -- enchanters when that is clearly worth more
  local DE = ns.disenchant
  local enchanters = DE and DE.enchanters() or {}
  local pay = {
    how = function(id) local _, how = ns.prices.unit(id) return how end,
    vendor = function(id) return (ns.prices.unit(id)) end,
    recipeFee = function(r) return r.fee end,
    -- a pattern costs the trip's gold only when it is bought from its vendor on the way (the AH's is the prep's)
    pattern = function(r)
      local c = G.patternCost(r)
      if c.owned or c.pick ~= "vendor" then return 0 end
      return ns.prices.pattern and ns.prices.pattern(r) or nil
    end,
  }
  local valuesOf = {}
  for _, t in ipairs(trips) do
    t.spend = ns.trips.spend(t, pay)
    for _, o in ipairs(t.outs or {}) do
      if DE then
        valuesOf[o.id] = valuesOf[o.id] or DE.values(o.id)
        o.values = valuesOf[o.id]
        o.outlet = ns.trips.outlet(o.values, enchanters)
      end
    end
  end
  return trips
end

-- an NPC as "Georgio Bolero, Stormwind City"
function G.npcName(id)
  local n = id and ns.DATA.npcs[id]
  if not n then return nil end
  local z = n[3] and n[3] ~= 0 and ns.DATA.zones[n[3]]
  return z and ("%s, %s"):format(n[1], z[1]) or n[1]
end

-- Where a trip goes, in the order you go there: the vendors of what it buys on the way (the one nearest the trainer
-- when its city has one), then its trainer. places = { { npc, role = "vendor" | "trainer", name, zone } }.
-- -> places, texts (for the heading, longest first: "to Jormund Stonebrow, Ironforge"; in two cities "to Ironforge
-- (vendor), then Stormwind City (trainer)"), full ("Fillius Fizzlespinner, Ironforge (vendor), then ...")
function G.tripPlaces(t, vendorIds)
  local places, seen = {}, {}
  local function add(npc, role)
    local n = npc and ns.DATA.npcs[npc]
    if not n or seen[npc] then return end
    seen[npc] = true
    local z = n[3] and n[3] ~= 0 and ns.DATA.zones[n[3]]
    -- a pattern vendor out of town: by its town ("Thalanaar (Feralas)"), the place you travel to
    local zone = role == "pattern" and ns.sources.place(npc) or (z and z[1]) or nil
    places[#places + 1] = { npc = npc, role = role, name = n[1], zone = zone }
  end
  -- a pattern's vendor first (it may be far: the guide says so and offers a route without it)
  -- only when it is bought from its vendor (not on the AH, not already yours)
  for _, x in ipairs(t.patterns or {}) do
    if not ns.plans.knows(t.skill or skillOf(), x.r.spell) then
      local c = G.patternCost(x.r)
      if c.vendor and not c.owned and c.pick == "vendor" and (c.minutes or 1) > 0 then add(c.vendor, "pattern") end
    end
  end
  for _, id in ipairs(vendorIds or {}) do add(G.vendorFor(id, t), "vendor") end
  add(t.trainer, "trainer")
  if #places == 0 then return places, {}, nil end
  local full = {}
  for _, p in ipairs(places) do full[#full + 1] = (p.zone and ("%s, %s"):format(p.name, p.zone) or p.name) .. " (" .. p.role .. ")" end
  local zones, zseen = {}, {}
  for _, p in ipairs(places) do
    local z = p.zone or p.name
    if not zseen[z] then zseen[z] = true; zones[#zones + 1] = { zone = z, role = p.role, roles = { p.role } }
    else for _, x in ipairs(zones) do if x.zone == z and x.roles[#x.roles] ~= p.role then x.roles[#x.roles + 1] = p.role end end end
  end
  local texts
  if #zones == 1 then
    -- one city: the trainer by name (the vendor is in the same city), else the one vendor
    local main = places[#places]
    texts = { "to " .. (main.zone and ("%s, %s"):format(main.name, main.zone) or main.name), "to " .. main.name, main.zone and ("to " .. main.zone) or nil }
  else
    local long, short = {}, {}
    for _, x in ipairs(zones) do long[#long + 1] = ("%s (%s)"):format(x.zone, table.concat(x.roles, ", ")); short[#short + 1] = x.zone end
    texts = { "to " .. table.concat(long, ", then "), "to " .. table.concat(short, ", then ") }
  end
  return places, texts, table.concat(full, ", then ")
end

-- the vendor to buy an item at on a trip: the one nearest the trip's trainer, in its city; else the nearest to you
function G.vendorFor(id, t)
  local it = ns.DATA.items[id]
  local ids = it and it[7]
  if not (ids and #ids > 0) then return nil end
  return (t and t.trainer and ns.map.nearestTo(ids, t.trainer)) or (ns.map.nearest(ids))
end

-- where to buy a recipe's pattern on trip t: its vendor of your side nearest the trip's trainer, the others, the
-- auction house (ns.sources.pattern), kept for the render
G.srcMemo = setmetatable({}, { __mode = "k" })
function G.patternSource(r, t)
  local key = t or G
  G.srcMemo[key] = G.srcMemo[key] or {}
  local m = G.srcMemo[key]
  if m[r] == nil then m[r] = ns.sources.pattern(r, t and t.trainer or nil) or false end
  return m[r] or nil
end

-- "New route without this pattern": leave its recipe out and plan again (Left out brings it back)
function G.skipPattern(r)
  local rt, why = ns.plans.skip(route().skill, r.spell, true)
  if rt then ns.print(("left out %s (its pattern is a far stop); the route now uses other recipes. Shift+right-click it under \"Left out\" to bring it back."):format(r.name))
  else ns.print("couldn't plan a new route: " .. tostring(why)) end
  G.srcMemo = setmetatable({}, { __mode = "k" })
  G.render()
end

local function rankName(tr) return ns.DATA.rankNames and ns.DATA.rankNames[tr.step] or ("rank " .. tr.step) end

-- A pattern the route needs, costed (ns.sources.cost: the AH, its vendor with the trip from your city, a summon), with
-- what you own of it (bags, bank, mailbox) and your picks (EverlookCraftChar.patterns[item] = { searched = time you
-- searched it at the AH, anyway = you picked the vendor without an AH price }). Once per render.
function G.patternCost(r)
  G.pcMemo = G.pcMemo or {}
  local item = r.item
  local c = G.pcMemo[item]
  if c then return c end
  local S = ns.sources
  local bop = S.bop(item)
  local ah
  if not bop then
    local p, qty, age, src = ns.prices.ahListing(item)
    if p then ah = { price = p, qty = qty, age = age, src = src } end
  end
  local picks = EverlookCraftChar.patterns and EverlookCraftChar.patterns[item] or {}
  local now = time()
  G.home = G.home or S.home(ns.side())
  c = S.cost(r, { side = ns.side(), home = G.home, goldPer10 = tonumber(settings().timeGold), summon = S.summonCost(), ah = ah, bop = bop,
    searched = picks.searched and math.max(0, now - picks.searched) or nil, anyway = picks.anyway, useAH = picks.ah,
    ahUnder = math.floor((tonumber(settings().patternAHUnder) or 10) * 10000 + 0.5) })
  local h = ns.stock.have(item)
  c.bags, c.bank, c.mail = h.bags or 0, h.bank or 0, h.mail or 0
  c.owned = c.bags + c.bank + c.mail > 0
  c.r = r
  c.name = (ns.itemInfo(item)) or ("Pattern: " .. r.name)
  G.pcMemo[item] = c
  return c
end

-- where a pattern you own is: "in your bags", "in your mailbox", "in your bank"
function G.patternWhere(c)
  return c.bags > 0 and "in your bags" or c.mail > 0 and "in your mailbox" or c.bank > 0 and "in your bank" or nil
end

-- your pick for a pattern: "Go to the vendor anyway" (on) or back to checking the AH (off); "searched" when you
-- searched it at the AH just now
function G.patternPick(item, key, on)
  EverlookCraftChar.patterns = EverlookCraftChar.patterns or {}
  local p = EverlookCraftChar.patterns[item] or {}
  EverlookCraftChar.patterns[item] = p
  if key == "anyway" then p.anyway = on or nil
  elseif key == "ah" then p.ah = on
  else p.searched = on and time() or nil end
  G.pcMemo = nil
  G.render()
end

-- the auction house is open (a Search button on the patterns to check)
G.ahOpen = false
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
  ns.on(e, function(ev) G.ahOpen = ev == "AUCTION_HOUSE_SHOW"; if G.frame and G.frame:IsShown() then G.pcMemo = nil; G.render() end end)
end

-- A click on a row that is a pattern: Shift links it in chat when the chat box is open, else searches it at the
-- auction house (and counts as looked at: a price or "none seen" decides); Ctrl: the game's own item click (dress-up)
function G.patternClick(item, button)
  if button == "RightButton" or not item then return false end
  local ctrl = IsControlKeyDown and IsControlKeyDown()
  local shift = IsShiftKeyDown and IsShiftKeyDown()
  if not ctrl and not shift then return false end
  local link = ns.plain(ns.itemLink(item))
  if not link then
    local name, _, q = ns.itemInfo(item)
    link = name and ("|cff%s|Hitem:%d::::::::::::|h[%s]|h|r"):format(ns.qualityColor(q), item, name) or nil
  end
  if ctrl then
    if link and HandleModifiedItemClick then pcall(HandleModifiedItemClick, link)
    elseif link and DressUpItemLink then pcall(DressUpItemLink, link) end
    return "ctrl"
  end
  local chat = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
  if chat and link and ChatEdit_InsertLink then pcall(ChatEdit_InsertLink, link) return "chat" end
  return G.searchPattern(item) or "none"
end

-- search a pattern at the open auction house; remembered, so the guide can say "none seen" when the search finds none
function G.searchPattern(item)
  local how = G.shiftItem(item)
  if how == "eah" or how == "ah" then
    EverlookCraftChar.patterns = EverlookCraftChar.patterns or {}
    EverlookCraftChar.patterns[item] = EverlookCraftChar.patterns[item] or {}
    EverlookCraftChar.patterns[item].searched = time()
    G.pcMemo = nil
    if C_Timer and C_Timer.After then C_Timer.After(2, function() G.pcMemo = nil; if G.frame and G.frame:IsShown() then G.render() end end) end
  end
  return how
end

-- The pattern's own tooltip (the game's item: binds, requirements, other addons' lines), then ours: both ways, the
-- options with what each costs, the verdict, the other vendors, what a click does
function G.patternTooltip(owner, c)
  GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
  if not (c.item and pcall(GameTooltip.SetItemByID, GameTooltip, c.item)) then GameTooltip:AddLine(c.name, 1, 1, 1) end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Skill-up guide: " .. c.r.name, 1, 0.82, 0)
  if c.owned then GameTooltip:AddLine("You have it " .. G.patternWhere(c) .. ".", 0.38, 0.81, 0.53, true) end
  GameTooltip:AddLine(ns.sources.bothText(c) .. ".", 0.9, 0.9, 0.9, true)
  local ol = ns.sources.optionLines(c)
  for _, l in ipairs(ol.lines) do
    GameTooltip:AddDoubleLine((l.pick and "> " or "  ") .. l.label .. "  " .. l.detail, l.right, 0.8, 0.8, 0.8, 1, 1, 1)
  end
  GameTooltip:AddLine(ol.verdict, ol.warn and 1 or 0.38, ol.warn and 0.69 or 0.81, ol.warn and 0.25 or 0.53, true)
  if c.minutes and c.minutes > 0 then
    GameTooltip:AddLine(("The trip: about %d min from %s (flight paths, a boat to another continent; an estimate), back by hearthstone. Your time: %s per 10 min (Value my time)."):format(
      c.minutes, c.home and c.home.name or "your city", ns.money(math.max(1, tonumber(settings().timeGold) or 1) * 10000)), 0.55, 0.58, 0.64, true)
  elseif c.vendor and not c.minutes then
    GameTooltip:AddLine("Where the vendor stands isn't in our data: the trip is counted as a long one. Not verified.", 0.55, 0.58, 0.64, true)
  end
  if c.unknownSide then GameTooltip:AddLine("This vendor's faction isn't in our data: they may not serve you. Not verified.", 1, 0.69, 0.25, true) end
  if c.limited then GameTooltip:AddLine("Limited stock: the vendor may be sold out; it comes back after a while.", 0.55, 0.58, 0.64, true) end
  local info = ns.sources.vendors(c.item, ns.side())
  local others = {}
  for _, id in ipairs(info.mine) do if id ~= c.vendor then others[#others + 1] = ns.sources.npcPlace(id) or "?" end end
  for _, id in ipairs(info.unknown) do if id ~= c.vendor then others[#others + 1] = (ns.sources.npcPlace(id) or "?") .. " (side not known)" end end
  if #others > 0 then GameTooltip:AddLine("Also sold by: " .. table.concat(others, "; ") .. ".", 0.55, 0.58, 0.64, true) end
  if c.ah and c.ah.src then GameTooltip:AddLine("AH price: " .. c.ah.src .. ".", 0.55, 0.58, 0.64, true) end
  GameTooltip:AddLine("Shift+click: search it at the auction house (or link it in chat). Ctrl+click: the item.", 0.55, 0.58, 0.64, true)
  GameTooltip:Show()
end

-- "5 Empty Vial: vendor, on the trip (20c)", "20 Sungrass: Isa mails it"
function G.notOnListLines(list)
  local out = { "Vendor goods are bought on the trip; what your alts hold comes by mail. Neither is on the AH list." }
  for _, x in ipairs(list) do
    local v = x.how == "vendor" and ns.plans.vendorOf(x.id)
    out[#out + 1] = x.how == "vendor" and ("%d %s: not on the AH, from %s%s"):format(x.n, (ns.itemInfo(x.id)), v and ns.sources.npcAt(v) or "vendor unknown", x.cost and (" (" .. ns.money(x.cost) .. ")") or "")
      or ("%d %s: %s mails it"):format(x.n, (ns.itemInfo(x.id)), tostring(x.c.name))
  end
  return out
end

-- the rows of the checklist: { kind = "head" | "item" | "learn" | "step" | "train" | "tool" | "note", ... }
-- Prep first (mail from your alts, one heading per character and a row per item; the AH list; gray bolts to make),
-- then every trip written out, the current one first (a click on its heading folds it):
--   Bring: "2 x Bolt of Mageweave", ticked when that many are in your bags (else "1 / 2"), where the rest is (bank,
--     mail, alts) and what to buy (Buy at an open merchant); ticked in blue when the rest waits in this character's
--     mailbox, in gold when it is vendor goods the trip's gold pays for; the heading says "Ready to go" when it is
--     all in the bags, the mailbox or paid for ("pick up 3 things from your mailbox first");
--   Train: every recipe and rank of the trip in one visit, at the trainer who teaches them all;
--   Craft: its steps and the tools they need, each followed by where its products go (sold at the vendor nearest the
--     trainer, or mailed to your enchanter) and how often to clear them out;
--   Then: what to bank for later, the next trip.
-- A Gold row in Prep (and per trip in Bring) sets the trips' costs against what you carry; a trip too big for your
-- bags stays one trip and says how to make room (G.bagWarning).
-- Then the shopping list of the whole route (folded; click its heading).
-- The player's answer: "ah" (one AH trip) or "vendor". A route planned the other way (or by an older version) is
-- planned again from your skill now with that choice; what you already bought counts as yours.
function G.choose(kind)
  local rt = route()
  if not rt then return end
  local want = kind == "vendor"
  if rt.vendorStops == want then
    rt.tripChosen = true
    G.render()
    return
  end
  local job, err = ns.plans.calculateAsync(rt.skill, rt.to, nil, { vendorStops = want, tripChosen = true })
  if not job then ns.print(err) end
end

-- The one question as rows: both options side by side with what each comes to, then the verdict.
function G.choiceRows(rt, ch)
  local out, M = {}, ns.moneyIcons or ns.money
  local v = ch.vendor
  local onlyTxt
  if #ch.ah.only > 0 then
    local parts = {}
    for k, x in ipairs(ch.ah.only) do
      if k > 3 then parts[#parts + 1] = ("+%d more"):format(#ch.ah.only - 3) break end
      parts[#parts + 1] = ("%d %s (%s)"):format(x.n, (ns.itemInfo(x.id)) or "?", x.npc and ns.sources.npcAt(x.npc) or "vendor unknown")
    end
    onlyTxt = "Not on the AH, from a vendor either way: " .. table.concat(parts, "; ")
  end
  local old = rt.vendorStops ~= false and rt.tripChosen == nil and (ns.plans.skillNow(rt.skill) or 0) > (rt.from or 0)
  out[#out + 1] = { kind = "head", text = old and "Finish the rest" or "How do you want to buy?", choiceHead = true }
  out[#out + 1] = { kind = "note", choice = "ah", pick = ch.pick == "ah",
    text = ("|cffe8eaefAll at the auction house:|r %s%s, one visit, then craft"):format(M(ch.ah.total), ch.unpriced > 0 and (" + %d not priced yet"):format(ch.unpriced) or ""),
    texts = { ("|cffe8eaefAuction house:|r %s, one visit"):format(M(ch.ah.total)) },
    act = old and "Finish with one AH trip" or "Buy it all at the AH",
    tip = { title = "Everything at the auction house", lines = { ("%s for what the rest of the route needs, at today's AH prices (vendor goods too, at the AH price)."):format(ns.money(ch.ah.total)),
      onlyTxt or "Everything is on the AH.", "Then the guide asks for no other stop but the trainers the route needs." } } }
  out[#out + 1] = { kind = "note", choice = "vendor", pick = ch.pick == "vendor",
    text = ("|cffe8eaefVendors where cheaper:|r %s + %s travel, ~%d min, %d stop%s"):format(M(v.goods), M(v.travel), v.minutes, v.stops, v.stops == 1 and "" or "s"),
    texts = { ("|cffe8eaefVendors:|r %s + %s travel, %d stop%s"):format(M(v.goods), M(v.travel), v.stops, v.stops == 1 and "" or "s") },
    act = "Plan the vendor route",
    tip = { title = "Vendors where they are cheaper", lines = { ("Goods and patterns: %s."):format(ns.money(v.goods)),
      ("Travel: ~%d min to %d stop%s, valued at your time (%s per 10 min, Value my time)."):format(v.minutes, v.stops, v.stops == 1 and "" or "s", ns.money(math.max(0, tonumber(ns.settings().timeGold) or 1) * 10000)),
      "Flight, boat and portal fares are not in our data: not counted." } } }
  local d = math.abs(ch.saves)
  out[#out + 1] = { kind = "note", choiceVerdict = true, warn = ch.unpriced > 0,
    text = ch.unpriced > 0 and ("%d item%s have no AH price yet: scan the auction house to compare"):format(ch.unpriced, ch.unpriced == 1 and "" or "s")
      or ch.pick == "ah" and (ch.saves == 0 and "Both come to the same: the auction house saves the trips"
      or ("The auction house is cheaper once travel is counted (by %s)"):format(M(d)))
      or ("The vendor route saves %s after travel"):format(M(d)) }
  return out
end

-- The quests before the Discolored potions as guide rows (ns.plans.questChain): a heading that says where the rule
-- comes from, then one row per quest with its giver on Map and what to bring; done ones ticked.
local function needText(e)
  local name = e.name or (ns.itemInfo(e.id)) or ("item " .. e.id)
  local t = ("%d %s"):format(e.n, name)
  if e.from and #e.from > 0 then
    local w = {}
    for _, f in ipairs(e.from) do w[#w + 1] = ("%s %d%%"):format(f.name, math.floor(f.chance * 100 + 0.5)) end
    t = t .. " (farm: " .. table.concat(w, ", ") .. ")"
  elseif e.handed then
    t = t .. " (the quest before gives it)"
  end
  return t
end
function G.questRows(qc)
  local out = {}
  local first = qc.quests[1]
  local src = "From players' recordings, not in the game data: the characters that have this trainer's recipes had done these quests first."
  out[#out + 1] = { kind = "note", warn = true, questHead = true,
    text = qc.side == "a" and "Quests first: Odd Child teaches the Discolored potions only after these"
      or "Quests first: the Discolored potions come only after these",
    texts = { "Quests first (players' recordings)" },
    tip = { title = "Quests before the Discolored potions", lines = { src,
      "Their items are on the auction house list and the trip: buy them with the rest.",
      "Allow Discolored potions off (the planner's settings) plans routes without them." } } }
  for _, q in ipairs(qc.quests) do
    local need = {}
    for _, e in ipairs(q.needs) do need[#need + 1] = needText(e) end
    local zone = ns.map.zoneName and ns.map.zoneName(q.map) or nil
    local where = q.who .. (zone and (", " .. zone) or "")
    local text = ("Quest: %s (%s)"):format(q.title, where)
    local texts = { ("Quest: %s (%s)"):format(q.title, q.who), "Quest: " .. q.title }
    if #need > 0 and not q.done then
      local bring = ": bring " .. table.concat(need, ", ")
      text = ("Quest: %s (%s)"):format(q.title, q.who) .. bring
      table.insert(texts, 1, q.title .. bring)
    end
    local lines = { ("From %s%s %.1f %.1f."):format(q.who, zone and (", " .. zone) or "", q.x or 0, q.y or 0) }
    if #need > 0 then lines[#lines + 1] = "Asks for: " .. table.concat(need, ", ") .. "." else lines[#lines + 1] = "Asks for no items: accept it and hand it in." end
    lines[#lines + 1] = src
    out[#out + 1] = { kind = "note", quest = q, done = q.done, right = q.done and "handed in" or nil,
      npcs = (not q.done and q.npc and q.npc ~= 0) and { q.npc } or nil, why = "Quest", what = q.title,
      text = text, texts = texts,
      tip = { title = q.title, lines = lines } }
  end
  return out
end

function G.rows(rt, skillNow)
  local rows = {}
  if not rt then return rows end
  -- prices as the route's choice says: one AH trip (the default), or vendor stops
  ns.routeVendorStops = rt.vendorStops
  G.pcMemo, G.home = nil, nil
  local trips = G.trips(rt, skillNow) -- first: it decides which characters are worth fetching from (St.skip)
  G.tripList = trips
  local shop = ns.plans.shopping(rt, skillNow)
  G.shop = shop
  local byId = {}
  for _, e in ipairs(shop.items) do byId[e.id] = e end
  local trip = trips[1]
  local done = EverlookCraftChar.done[rt.skill] or {}
  local cur = ns.plans.currentStep(rt, skillNow)
  -- a step just marked done (G.markDone): one line on top to take it back, for this session
  local lm = G.lastMark
  if lm and lm.skill == rt.skill and done[lm.i] and rt.steps[lm.i] then
    local r = ns.plans.recipe(rt.skill, rt.steps[lm.i].spell)
    rows[#rows + 1] = { kind = "note", undo = lm.i, text = ("|cffe8eaefMarked done:|r %s"):format(r and r.name or "?"),
      right = LINK .. "Undo|r", texts = { ("Marked done: %s"):format(r and r.name or "?") } }
  end
  -- Prep, for the whole route: mail it over from your alts, buy the auction house part, make the intermediates with no
  -- skill-ups left. It all waits in your mailbox and bank (the bags can't hold it); each trip loads its part
  local prep = ns.trips.prep(trips, skillNow, function(id) local _, how = ns.prices.unit(id) return how end)
  -- bags too small for a trip: what it first needs later can stay with an alt and come back by mail; the prep
  -- doesn't ask that alt to send it now
  local carryAlt = G.carryAlt()
  local carryPlans, carried = {}, {}
  if carryAlt then
    for k, t in ipairs(trips) do
      if t.over then
        carryPlans[k] = ns.trips.carryLater(t, ns.matsOf, ns.stock.stackSize, t.over)
        for _, p in ipairs(carryPlans[k]) do carried[p.id] = true end
      end
    end
    local keepMail = {}
    for _, a in ipairs(prep.mail) do
      if tostring(a.c.name) == tostring(carryAlt.name) then
        local items, n = {}, 0
        for _, x in ipairs(a.items) do if not carried[x.id] then items[#items + 1] = x; n = n + x.n end end
        a.items, a.n = items, n
      end
      if #a.items > 0 then keepMail[#keepMail + 1] = a end
    end
    prep.mail = keepMail
    prep.left = #prep.mail + #prep.buy + #prep.make
  end
  -- Prep is split by trip: what trip 1 needs is to do now (it is what the step card counts); what only later trips
  -- need is folded below with its own count. The mail from your alts stays whole: you log on to them once
  local howOf = function(id) local _, how = ns.prices.unit(id) return how end
  local now1 = trips[1] and ns.trips.prep({ trips[1] }, skillNow, howOf) or { buy = {}, make = {} }
  local nowN = {}
  for _, x in ipairs(now1.buy) do nowN["b" .. x.id] = x.n end
  for _, x in ipairs(now1.make) do nowN["m" .. x.id] = x.n end
  local nowBuy, laterBuy, nowMake, laterMake = {}, {}, {}, {}
  for _, x in ipairs(prep.buy) do
    local a = math.min(x.n, nowN["b" .. x.id] or 0)
    if a > 0 then nowBuy[#nowBuy + 1] = { id = x.id, n = a } end
    if x.n - a > 0 then laterBuy[#laterBuy + 1] = { id = x.id, n = x.n - a } end
  end
  for _, x in ipairs(prep.make) do
    local a = math.min(x.n, nowN["m" .. x.id] or 0)
    if a > 0 then nowMake[#nowMake + 1] = { id = x.id, n = a, crafts = math.ceil(x.crafts * a / x.n - 1e-9), r = x.r } end
    if x.n - a > 0 then laterMake[#laterMake + 1] = { id = x.id, n = x.n - a, crafts = x.crafts - math.ceil(x.crafts * a / x.n - 1e-9), r = x.r } end
  end
  prep.nowBuy, prep.laterBuy, prep.nowMake, prep.laterMake = nowBuy, laterBuy, nowMake, laterMake
  prep.left = #prep.mail + #nowBuy + #nowMake
  prep.laterLeft = #laterBuy + #laterMake
  -- what trip 1 needs that the AH list doesn't have: vendor goods (bought on the trip) and what your alts mail
  local notOnList = {}
  for _, b in ipairs(trips[1] and trips[1].bring or {}) do
    if (b.buy or 0) > 0 and howOf(b.id) == "vendor" then
      local u = ns.prices.unit(b.id)
      notOnList[#notOnList + 1] = { id = b.id, n = b.buy, how = "vendor", cost = u and u * b.buy or nil, npc = G.vendorFor(b.id, trips[1]) }
    end
  end
  for _, a in ipairs(prep.mail) do
    for _, x in ipairs(a.items) do notOnList[#notOnList + 1] = { id = x.id, n = x.n, how = "mail", c = a.c } end
  end
  prep.notOnList = notOnList
  G.prep = prep
  -- Gold: what the trips cost on the way (trainers, recipes, vendor goods), against what you carry; short, one of
  -- your characters with the gold is asked to mail it (rounded up to 10s)
  local gold = plain(try(GetMoney)) or 0
  local goldNeed, cum, unpriced = 0, {}, 0
  for k, t in ipairs(trips) do
    goldNeed = goldNeed + (t.spend and t.spend.total or 0)
    unpriced = unpriced + (t.spend and t.spend.unpriced or 0)
    cum[k] = goldNeed
  end
  local goldShort = math.max(0, goldNeed - gold)
  local goldAsk
  if goldShort > 0 and not settings().noAlts then
    local ask = math.ceil(goldShort / 1000 - 1e-9) * 1000
    for _, c in ipairs(ns.stock.gold and ns.stock.gold() or {}) do
      if not c.me and c.money >= ask then goldAsk = { c = c, n = ask } break end
    end
  end
  G.gold = { need = goldNeed, have = gold, short = goldShort, ask = goldAsk, cum = cum }
  if goldShort > 0 then prep.left = prep.left + 1 end
  -- the patterns the route still needs, costed: each is a prep to-do while it is to be bought on the AH or its AH price
  -- is still to be looked at; bought from its vendor, it is the trip's (its first stop)
  local pats, seenPat = {}, {}
  for k, t in ipairs(trips) do
    for _, x in ipairs(t.patterns or {}) do
      if not seenPat[x.r.item] and not ns.plans.knows(rt.skill, x.r.spell) then
        seenPat[x.r.item] = true
        local c = G.patternCost(x.r)
        c.later = k > 1
        pats[#pats + 1] = c
      end
    end
  end
  -- only its far vendor has it first (the guide's banner says the same), then in route order
  table.sort(pats, function(a, b) if a.farOnly ~= b.farOnly then return a.farOnly end return (a.r.learn or 0) < (b.r.learn or 0) end)
  G.pats = pats
  G.farOnly = {}
  for _, c in ipairs(pats) do
    if not c.owned and c.pick ~= "vendor" then
      if c.later then prep.laterLeft = prep.laterLeft + 1 else prep.left = prep.left + 1 end
    end
    if c.farOnly and not c.owned then G.farOnly[#G.farOnly + 1] = c end
  end
  -- 5 points or less to the rank's cap (and the route goes past it): a yellow note on top, with the trainer and Map
  local capC = ns.cap and ns.cap.info(rt.skill, rt.side)
  if capC and capC.near and (not rt.to or rt.to > capC.max) then
    rows[#rows + 1] = { kind = "note", capNear = capC, text = ns.cap.nearText(capC), npcs = capC.trainer and { capC.trainer } or nil,
      why = "Train", what = capC.rankName,
      texts = { ("|cffffd100%d to your cap (%d):|r train %s"):format(capC.max - capC.rank, capC.max, capC.rankName) } }
  end
  -- planned before v0.28.1 (no AH price, trip or summon in the pattern's cost): said once on top, never replaced by itself
  if not rt.patternCosts and #pats > 0 then
    rows[#rows + 1] = { kind = "note", oldCosts = true, warn = true, text = "Planned before pattern costs and travel were counted",
      texts = { "Planned before pattern costs were counted", "Planned before pattern costs" },
      tip = { title = "An older route", lines = { "This route was planned before the auction house price of its patterns, the trip to their vendors and a warlock summon were counted.",
        "New route from your skill now plans it again with them (it asks first; this route stays under Earlier routes)." } } }
  end
  -- the one question before anything is bought: everything at the AH, or vendors with the trips counted
  if not rt.tripChosen then
    local ok, ch = pcall(ns.plans.tripChoice, rt, skillNow, pats)
    if ok and ch and (ch.ah.total > 0 or ch.vendor.total > 0) then
      G.choice = ch
      for _, r in ipairs(G.choiceRows(rt, ch)) do rows[#rows + 1] = r end
    end
  else
    rows[#rows + 1] = { kind = "note", done = true, choiceMade = true,
      text = rt.vendorStops and "Vendor route: vendors where they are cheaper" or "One trip: everything at the auction house",
      right = "change", tip = { title = "Your choice for this route", lines = { "Click: ask again, with today's prices." } } }
  end
  -- a route planned by an older version with recipes now left out by default (the Discolored potions): said on top
  local excl = ns.plans.excludedIn(rt)
  if #excl > 0 then
    rows[#rows + 1] = { kind = "note", excluded = excl, warn = true, text = "This route uses Discolored potions",
      texts = { "Uses Discolored potions" },
      tip = { title = "Discolored potions", lines = { "They are left out of routes by default: only a special trainer teaches them (Odd Child by the way down to the Deadmines, Apothecary Renferrel in The Sepulcher).",
        "New route without them plans from your skill now to the same target. \"Allow Discolored potions\" in the planner's settings lets routes use them." } } }
  end
  local pubGroups = {}
  local prepDone = prep.left == 0
  local buyRows, makeRows
  if trip then
    local me = ns.me and ns.me()
    rows[#rows + 1] = { kind = "head", text = "Prep for trip 1 (now) on " .. tostring(me and me.name or "this character"), done = prepDone,
      right = prepDone and "done" or ("%d to do"):format(prep.left), texts = { "Prep for trip 1 (now)", "Prep for trip 1" } }
    -- Patterns first: each the pattern itself (its icon, its tooltip, Shift+click searches it), its options side by
    -- side (the AH, its vendor with the trip, with a summon; the right column what each comes to with your time) and
    -- the verdict. One you have is one ticked line
    local function patternRows(c)
      if c.owned then
        if not prepDone then rows[#rows + 1] = { kind = "pat", c = c, done = true, right = G.patternWhere(c) } end
      else
        local ol = ns.sources.optionLines(c)
        local status = c.pick == "ah" and "buy on the AH" or c.pick == "vendor" and ("at " .. (ns.sources.npcAt(c.vendor) or "vendor unknown"))
          or c.pick == "check" and "|cffffb040check the AH|r" or "|cffe06060no source|r"
        rows[#rows + 1] = { kind = "pat", c = c, head = true, right = status }
        for _, l in ipairs(ol.lines) do rows[#rows + 1] = { kind = "patopt", c = c, opt = l } end
        rows[#rows + 1] = { kind = "patverdict", c = c, text = ol.verdict, short = ol.short, warn = ol.warn, check = c.pick == "check", anyway = c.anyway }
        if c.pick == "check" and not G.ahOpen then
          rows[#rows + 1] = { kind = "note", patSearch = c, text = ("|cffe8eaefAt the auction house:|r search %s"):format(c.name),
            texts = { "|cffe8eaefAt the auction house:|r search it (Shift+click it)" } }
        end
      end
    end
    for _, c in ipairs(pats) do if not c.later then patternRows(c) end end
    -- what the trips bring in all: an item asked of a character has arrived once this character has that much
    local routeNeed = {}
    for _, t in ipairs(trips) do for _, b in ipairs(t.bring) do routeNeed[b.id] = (routeNeed[b.id] or 0) + b.n end end
    local trip1Need, laterNeed = {}, {}
    for _, b in ipairs(trips[1].bring) do trip1Need[b.id] = (trip1Need[b.id] or 0) + b.n end
    for id, n in pairs(routeNeed) do laterNeed[id] = n - (trip1Need[id] or 0) end
    -- have / need as the Bring rows count them (what the trips bring, and what of it you have on your characters),
    -- then what to do about the rest: "192 / 231, buy 39 (2g 35s for 39)"
    function buyRows(list, needOf)
      for _, x in ipairs(list) do
        local price, how = ns.prices.unit(x.id)
        local need = math.max(x.n, needOf[x.id] or 0)
        local h = ns.stock.have(x.id)
        rows[#rows + 1] = { kind = "item", mode = how == "ah" and "ah" or "none", id = x.id, need = need, have = need - x.n, short = x.n,
          e = byId[x.id] or { id = x.id, price = price, how = how }, prep = true, price = price, owned = h.bags + h.bank + (h.mail or 0) }
      end
    end
    function makeRows(list, needOf, bought)
      local buyOf = {}
      for _, x in ipairs(bought) do buyOf[x.id] = x.n end
      for _, m in ipairs(list) do
        -- the Bring rows' count of it (what you have of what the trips bring) plus what is made now
        local own = math.max(0, (needOf[m.id] or 0) - (buyOf[m.id] or 0))
        local from = {}
        for _, mm in ipairs(ns.matsOf(m.r)) do from[#from + 1] = { id = mm[1], n = m.crafts * mm[2] } end
        rows[#rows + 1] = { kind = "item", mode = "make", id = m.id, need = own + m.n, have = own, short = m.n, e = byId[m.id] or { id = m.id, make = m.r },
          prepMake = true, from = from }
      end
    end
    local groups, arrived = G.mailGroups(rt, prep, routeNeed)
    G.mailList = groups
    for _, g in ipairs(groups) do pubGroups[#pubGroups + 1] = g end
    if goldAsk then pubGroups[#pubGroups + 1] = { name = goldAsk.c.name, other = goldAsk.c.other, items = {}, money = goldAsk.n } end
    -- the characters whose part has all arrived: one quiet line, until the next Refresh or route
    local arrivedLine = #arrived > 0 and { kind = "note", done = true, arrived = arrived,
      text = ("Everything from %s has arrived"):format(table.concat(arrived, " and ")),
      texts = { ("Everything from %d characters has arrived"):format(#arrived) } } or nil
    if prepDone then
      rows[#rows + 1] = { kind = "note", done = true, text = "Prep done" }
      if arrivedLine then rows[#rows + 1] = arrivedLine end
    else
      rows[#rows + 1] = { kind = "note", text = "Into your mailbox and bank, not your bags: each trip loads its part.",
        texts = { "Into your mailbox and bank: each trip loads its part.", "Into your mailbox and bank." } }
      if arrivedLine then rows[#rows + 1] = arrivedLine end
      -- one heading per character, then a row per item still to come
      -- said as what you do: log on to that character and send it (not "mail from", which reads as a pick-up here)
      local meName = tostring(me and me.name or "this character")
      for _, g in ipairs(groups) do
        local who = tostring(g.name)
        local label = ("Log on to %s and mail these to %s"):format(who, meName)
        local acct = g.other and "  |cff8d94a3(other account)|r" or ""
        rows[#rows + 1] = { kind = "note", errand = true, mailHead = true, label = label .. (g.other and " (other account)" or ""), items = g.items,
          right = ("%d to mail"):format(g.left),
          text = "|cffe8eaef" .. label .. "|r" .. acct,
          texts = { g.other and ("|cffe8eaefLog on to %s and mail to %s|r  |cff8d94a3(other account)|r"):format(who, meName) or nil,
            ("|cffe8eaefLog on to %s and mail to %s|r"):format(who, meName), ("|cffe8eaefLog on to %s, mail to %s|r"):format(who, meName) } }
        -- how old what we know of their bags is: a count from a while ago is said as such, never as fact
        local age = ns.stock.ageOf and ns.stock.ageOf({ name = g.name, other = g.other })
        if age then
          local ago = time() - age.bagsAt
          local agoText = ago < 3600 and ("%d min ago"):format(math.max(1, math.floor(ago / 60))) or ("%d h %d min ago"):format(math.floor(ago / 3600), math.floor(ago % 3600 / 60))
          local asOf = age.live and ("%s's bags: live"):format(who) or ("%s's bags as of %s \194\183 %s"):format(who, date("%H:%M", age.bagsAt), agoText)
          rows[#rows + 1] = { kind = "note", mailAge = age, warn = age.stale or nil,
            text = age.stale and ("|cffffb040%s: may be out of date, log on to %s to check|r"):format(asOf, who) or ("|cff8d94a3%s|r"):format(asOf),
            texts = { age.stale and ("|cffffb040May be out of date: log on to %s to check|r"):format(who) or ("|cff8d94a3%s|r"):format(asOf) } }
          for _, x in ipairs(g.items) do x.probably = age.stale or nil end
        end
        -- what logging on to them saves: the main items, then what rides along
        local fp
        for _, x in ipairs(trips.fetchPlan or {}) do if tostring(x.c.name) == who and x.worth then fp = x end end
        if fp and fp.saves > 0 then
          local main, along, acc = {}, {}, 0
          for _, e in ipairs(fp.fetch) do
            local nm = ("%d %s"):format(e.n, (ns.itemInfo(e.id)))
            if e.value and fp.value > 0 and acc < fp.value * 0.8 then main[#main + 1] = nm; acc = acc + e.value else along[#along + 1] = nm end
          end
          local pct = math.floor(fp.share * 100 + 0.5)
          local save = ("saves %s, %d%% of the route's materials"):format(ns.money(fp.saves), pct)
          rows[#rows + 1] = { kind = "note", fetchWhy = fp,
            text = ("From %s: %s (%s)%s"):format(who, table.concat(main, ", "), save, #along > 0 and (" + %s along with it"):format(table.concat(along, ", ")) or ""),
            texts = { ("From %s: %s (%s)"):format(who, table.concat(main, ", "), save), ("From %s: %s"):format(who, save), ("Saves %s"):format(ns.money(fp.saves)) },
            tip = { title = ("Why log on to %s"):format(who), lines = {
              ("What %s has for the route costs %s to buy now; postage and ~3 min of your time (%s) off: saves %s."):format(who, ns.money(fp.value), ns.money(fp.detour), ns.money(fp.saves)),
              ("That is %d%% of the route's materials. Worth it from %s (Fetch from alts only when it saves at least ...)."):format(pct, ns.money(fp.bar)),
              #along > 0 and ("Along with it, since you log on anyway: %s."):format(table.concat(along, ", ")) or nil } } }
        end
        for _, x in ipairs(g.items) do
          rows[#rows + 1] = { kind = "item", mode = "mail", id = x.id, need = x.n, have = 0, short = x.n, e = byId[x.id] or { id = x.id },
            probably = x.probably, from = g.name }
        end
      end
      -- what isn't worth fetching (cheap vendor goods, characters that would save too little): bought instead, one
      -- line, folded; a click lists each
      local nw, nwCost = {}, 0
      for _, x in ipairs(trips.skipped or {}) do
        for _, it in ipairs(x.items) do nw[#nw + 1] = { it = it, c = x.c, x = x }; nwCost = nwCost + (it.value or 0) end
      end
      if #nw > 0 then
        table.sort(nw, function(a, b) return (a.it.value or 0) > (b.it.value or 0) end)
        local parts = {}
        for k2, e in ipairs(nw) do
          if k2 > 3 then parts[#parts + 1] = ("+%d more"):format(#nw - 3) break end
          parts[#parts + 1] = ("%d %s (%s%s)"):format(e.it.n, (ns.itemInfo(e.it.id)), e.it.why == "vendor" and "vendor, " or "", ns.money(e.it.value))
        end
        rows[#rows + 1] = { kind = "note", notWorth = nw, toggle = "notWorth",
          text = ("%sNot worth fetching: %s, bought instead"):format(G.notWorthOpen and "- " or "+ ", table.concat(parts, ", ")),
          texts = { ("%sNot worth fetching: %d item%s (%s), bought instead"):format(G.notWorthOpen and "- " or "+ ", #nw, #nw == 1 and "" or "s", ns.money(nwCost)),
            ("%sNot worth fetching: %d, bought"):format(G.notWorthOpen and "- " or "+ ", #nw) } }
        if G.notWorthOpen then
          for _, e in ipairs(nw) do
            local why = e.it.why == "vendor" and "a vendor sells it" or ("%s would save only %s"):format(tostring(e.c.name), ns.money(math.max(0, e.x.saves or 0)))
            rows[#rows + 1] = { kind = "note", text = ("   %d %s on %s  |cff8d94a3%s|r"):format(e.it.n, (ns.itemInfo(e.it.id)), tostring(e.c.name), why),
              right = ns.money(e.it.value), texts = { ("   %d %s on %s"):format(e.it.n, (ns.itemInfo(e.it.id)), tostring(e.c.name)) } }
          end
        end
      end
      -- have / need as the Bring rows count them (what the trips bring in all, and what of it you have on your
      -- characters), then what to do about the rest: "192 / 231, buy 39 (2g 35s for 39)"
      buyRows(nowBuy, trip1Need)
      -- one action for everything still to buy: every missing item on the one AH list (never only some of them)
      local ahN, ahCost = 0, 0
      for _, x in ipairs(prep.buy) do
        local p, how = ns.prices.unit(x.id)
        if how ~= "vendor" then ahN = ahN + 1; ahCost = ahCost + (p or 0) * x.n end
      end
      if ahN > 0 then
        rows[#rows + 1] = { kind = "note", addList = ("Add all %d to the AH list"):format(ahN),
          text = ("|cffe8eaef%d item%s to buy at the auction house|r (%s)"):format(ahN, ahN == 1 and "" or "s", ns.money(ahCost)),
          texts = { ("|cffe8eaef%d to buy at the AH|r"):format(ahN) },
          tip = { title = "Everything still to buy", lines = { "One click puts every item the route still needs from the auction house on your list in EverlookDB Auctions (its Shopping tab), with the counts above." } } }
      end
      -- what the AH list doesn't have: vendor goods (bought on the trip) and what your alts mail
      if #prep.buy > 0 and #notOnList > 0 then
        local parts = {}
        for k2, x in ipairs(notOnList) do
          if k2 > 3 then parts[#parts + 1] = ("+%d more"):format(#notOnList - 3) break end
          parts[#parts + 1] = ("%d %s (%s)"):format(x.n, (ns.itemInfo(x.id)), x.how == "vendor" and ("from " .. (ns.plans.vendorOf(x.id) and ns.sources.npcAt((ns.plans.vendorOf(x.id))) or "vendor unknown")) or ("from " .. tostring(x.c.name)))
        end
        rows[#rows + 1] = { kind = "note", notOnList = notOnList, text = "Not on the AH list: " .. table.concat(parts, ", "),
          texts = { ("Not on the AH list: %d item%s (vendor, your alts)"):format(#notOnList, #notOnList == 1 and "" or "s") },
          tip = { title = "Not on the AH list", lines = G.notOnListLines(notOnList) } }
      end
      makeRows(nowMake, trip1Need, nowBuy)
    end
    -- gold for the trips: ticked when you carry enough; short, who can mail it
    if goldNeed > 0 then
      local needT, haveT = ns.money(goldNeed), ns.money(gold)
      local tip = { title = "Gold for the trips", lines = {} }
      for k, t in ipairs(trips) do
        if t.spend and t.spend.total > 0 then tip.lines[#tip.lines + 1] = ("Trip %d: %s"):format(k, ns.money(t.spend.total)) end
      end
      tip.lines[#tip.lines + 1] = "Trainer ranks, recipes learned at the trainer, recipes bought from vendors, and vendor materials bought on the way."
      if unpriced > 0 then tip.lines[#tip.lines + 1] = ("%d cost%s not in the data: not counted."):format(unpriced, unpriced == 1 and "" or "s") end
      rows[#rows + 1] = { kind = "note", gold = true, done = goldShort == 0, tip = tip,
        right = goldShort > 0 and ("|cffffb040short %s|r"):format(ns.money(goldShort)) or nil,
        text = ("|cffe8eaefGold for the trips:|r %s  |cff8d94a3you carry %s|r"):format(needT, haveT),
        texts = { ("|cffe8eaefGold for the trips:|r %s, you carry %s"):format(needT, haveT), ("|cffe8eaefGold:|r %s, you carry %s"):format(needT, haveT),
          ("|cffe8eaefGold:|r %s"):format(needT) } }
      if goldAsk then
        local meName = tostring(me and me.name or "this character")
        local who = tostring(goldAsk.c.name)
        local amount = ns.money(goldAsk.n)
        rows[#rows + 1] = { kind = "note", errand = true, goldAsk = goldAsk, label = ("Log on to %s and mail %s to %s"):format(who, ns.money(goldAsk.n, true), meName),
          text = ("|cffe8eaefLog on to %s and mail %s to %s|r"):format(who, amount, meName) .. (goldAsk.c.other and "  |cff8d94a3(other account)|r" or ""),
          texts = { ("|cffe8eaefLog on to %s, mail %s to %s|r"):format(who, amount, meName), ("|cffe8eaefMail %s from %s|r"):format(amount, who) } }
      end
    end
  end
  -- what only later trips need: folded, its own count (never in the step card's)
  if trip and (prep.laterLeft or 0) > 0 then
    rows[#rows + 1] = { kind = "head", text = (G.laterOpen and "- " or "+ ") .. "Prep for later trips", done = false, toggle = "laterPrep",
      right = ("%d to do"):format(prep.laterLeft) }
    if G.laterOpen then
      local routeNeed, trip1Need, laterNeed = {}, {}, {}
      for _, t in ipairs(trips) do for _, b in ipairs(t.bring) do routeNeed[b.id] = (routeNeed[b.id] or 0) + b.n end end
      for _, b in ipairs(trips[1].bring) do trip1Need[b.id] = (trip1Need[b.id] or 0) + b.n end
      for id, n in pairs(routeNeed) do laterNeed[id] = n - (trip1Need[id] or 0) end
      for _, c in ipairs(G.pats or {}) do
        if c.later and not c.owned then
          rows[#rows + 1] = { kind = "pat", c = c, head = true, right = c.pick == "ah" and "buy on the AH" or c.pick == "vendor" and "on its trip" or "|cffffb040check the AH|r" }
        end
      end
      buyRows(prep.laterBuy, laterNeed)
      makeRows(prep.laterMake, laterNeed, prep.laterBuy)
    end
  end
  if trip then
    -- every trip written out, the current one first: what to bring (ticked when it is in your bags: that's what you
    -- carry), what to learn, what to craft, what after. A click on a trip's heading folds it
    G.collapsed = G.collapsed or {}
    -- the bags, handed out trip by trip: what the first trip carries isn't there for the next
    local bagsUsed, madeFromOf = {}, {}
    local function bagsLeft(id) return math.max(0, ns.stock.have(id).bags - (bagsUsed[id] or 0)) end
    -- the quests before the Discolored potions: once, before the first row that learns or crafts one
    local qc, questShown = ns.plans.questChain(rt, skillNow), false
    local function questRows()
      if questShown or not qc then return end
      questShown = true
      for _, r in ipairs(G.questRows(qc)) do rows[#rows + 1] = r end
    end
    for k, t in ipairs(trips) do
      local key = ("%d-%d"):format(t.from, t.to)
      local open = not G.collapsed[key]
      -- What the trip carries: what is made before you go (bolts, at the bank) goes as the product, not its raw
      -- material (the slot count already assumes that). Its material is the prep's and the Make row's; an
      -- intermediate made for points during the trip is a step, and its material stays here.
      local use, madeFrom = {}, {}
      for _, m in ipairs(t.make) do
        for _, mm in ipairs(ns.matsOf(m.r)) do
          use[mm[1]] = (use[mm[1]] or 0) + m.crafts * mm[2]
          madeFrom[m.id] = madeFrom[m.id] or {}
          madeFrom[m.id][#madeFrom[m.id] + 1] = { id = mm[1], n = m.crafts * mm[2] }
        end
      end
      -- made on the way (the recipe comes later in the trip): one row for the product that takes either, "58 x Bolt
      -- of Runecloth: 35 bolts + 115 Runecloth, make at 205", ticked by the bolts and the cloth in your bags together
      for _, m in ipairs(t.makeLater or {}) do
        for _, mm in ipairs(ns.matsOf(m.r)) do use[mm[1]] = (use[mm[1]] or 0) + m.crafts * mm[2] end
      end
      local list, byBring = {}, {}
      for _, b in ipairs(t.bring) do
        local n = b.n - (use[b.id] or 0)
        byBring[b.id] = b
        if n > 0 then list[#list + 1] = { id = b.id, n = n, b = b } end
      end
      for _, m in ipairs(t.make) do
        local x
        for _, y in ipairs(list) do if y.id == m.id then x = y end end
        if x then x.n = x.n + m.n else list[#list + 1] = { id = m.id, n = m.n, made = true } end
      end
      for _, m in ipairs(t.makeLater or {}) do
        local x
        for _, y in ipairs(list) do if y.id == m.id then x = y end end
        if not x then x = { id = m.id, n = 0 }; list[#list + 1] = x end
        x.own = x.n -- the product you bring as it is
        x.n = x.n + m.n
        x.later = m
        x.mix = {}
        for _, mm in ipairs(ns.matsOf(m.r)) do
          x.mix[#x.mix + 1] = { id = mm[1], q = mm[2], n = m.crafts * mm[2], b = byBring[mm[1]] }
        end
      end
      -- bags too small for it: what could stay with an alt and be mailed back at the step that first needs it
      local carryPlan, pickupOf = carryPlans[k] or {}, {}
      for _, p in ipairs(carryPlan) do pickupOf[p.id] = p end
      local away = 0 -- slots already left with the alt
      -- vendor goods are bought on the way: covered when the gold left after the trips before this one pays for
      -- them, in the spend list's order (the first one it can't pay in full as far as it goes)
      local paid = {}
      do
        local avail = gold - (cum[k - 1] or 0)
        for _, e in ipairs(t.spend and t.spend.list or {}) do
          if e.kind == "vendor" and e.id then
            if not e.cost or e.cost <= avail then
              paid[e.id] = (paid[e.id] or 0) + e.n; avail = avail - (e.cost or 0)
            else
              local each = e.cost / math.max(1, e.n)
              local n = each > 0 and math.max(0, math.floor(avail / each + 1e-6)) or 0
              paid[e.id] = (paid[e.id] or 0) + n
              avail = -1
            end
          end
        end
      end
      local bring, toBring, fromMail, onTheWay = {}, 0, 0, 0
      for _, x in ipairs(list) do
        -- bags only count as brought, first come first served over the trips; where the rest is: this character's
        -- bank and mailbox, then your alts (the prep's), no more than the row needs
        local b, fetch, left = x.b, {}, x.n
        local function add(where, n, c)
          n = math.min(n or 0, left)
          if n > 0 then fetch[#fetch + 1] = { where = where, n = n, c = c }; left = left - n end
        end
        local have = math.min(bagsLeft(x.id), x.n)
        bagsUsed[x.id] = (bagsUsed[x.id] or 0) + have
        if x.mix and have < x.n then
          -- the rest as its material: as many as the cloth in your bags makes
          local y = x.later.r.yield or 1
          local crafts = math.ceil((x.n - have) / y - 1e-6)
          for _, mm in ipairs(x.mix) do crafts = math.min(crafts, math.floor(bagsLeft(mm.id) / mm.q + 1e-6)) end
          crafts = math.max(0, crafts)
          for _, mm in ipairs(x.mix) do bagsUsed[mm.id] = (bagsUsed[mm.id] or 0) + crafts * mm.q end
          have = math.min(x.n, have + crafts * y)
        end
        left = x.n - have
        if x.mix then
          -- where the rest is: the material's places (the bolts you own are in your bags or bank already)
          for _, mm in ipairs(x.mix) do
            if mm.b then add("bank", mm.b.bank); add("mail", mm.b.mail); for _, a in ipairs(mm.b.alts or {}) do add("alt", a.n, a.c) end end
          end
        end
        if b and not x.made then
          add("bank", b.bank); add("mail", b.mail)
          for _, a in ipairs(b.alts or {}) do add("alt", a.n, a.c) end
        end
        -- this character's mailbox: taken before you go, so it counts as packed (the bank doesn't: not on the way)
        local inMail = 0
        if have < x.n and not settings().noOwn then
          local rest = x.n - have
          if b and not x.made then inMail = math.min(rest, b.mail or 0) end
          if x.mix and inMail < rest then
            local y = x.later.r.yield or 1
            local crafts = math.huge
            for _, mm in ipairs(x.mix) do crafts = math.min(crafts, math.floor(((mm.b and mm.b.mail) or 0) / mm.q + 1e-6)) end
            if crafts == math.huge then crafts = 0 end
            inMail = math.min(rest, inMail + crafts * y)
          end
        end
        local price, how = ns.prices.unit(x.id)
        local buy = (b and not x.made and how == "vendor") and math.min(b.buy, x.n) or 0
        -- vendor goods the gold pays for: bought on the way, never missing
        local onVendor = 0
        if buy > 0 then
          onVendor = math.min(buy, paid[x.id] or 0, math.max(0, x.n - have - inMail))
          paid[x.id] = (paid[x.id] or 0) - onVendor
        end
        local pickup = pickupOf[x.id]
        local held = 0
        if pickup and have < x.n then
          for _, c in ipairs(ns.stock.have(x.id).byChar or {}) do if c.name == carryAlt.name then held = c.n end end
        end
        if held > 0 and have + held >= math.min(x.n, pickup.n) then
          -- left with the alt for now: not missing; mailed back at the step that needs it
          away = away + math.min(pickup.slots, math.ceil(held / ns.stock.stackSize(x.id) - 1e-6))
        elseif have + inMail + onVendor < x.n then
          pickup = nil
          toBring = toBring + 1
        else
          pickup = nil
          if inMail > 0 then fromMail = fromMail + 1 end
          if onVendor > 0 then onTheWay = onTheWay + 1 end
        end
        local covered = not pickup and have + inMail + onVendor >= x.n
        bring[#bring + 1] = { kind = "item", mode = "bring", id = x.id, need = x.n, have = have, short = x.n - have,
          inMail = inMail, onVendor = onVendor, covered = covered,
          b = b, e = byId[x.id] or { id = x.id, price = price, how = how }, fetch = fetch, where = G.whereText(fetch),
          buyN = buy, how = how, price = price, made = x.made, mix = x.mix, own = x.own, later = x.later, -- the auction house part is the prep's
          pickup = pickup, pickupAlt = pickup and carryAlt or nil }
      end
      -- gold: what this trip and the ones before it cost on the way, against what you carry
      local goldRow
      if t.spend and t.spend.total > 0 then
        local short = math.max(0, (cum[k] or 0) - gold)
        if short > 0 then toBring = toBring + 1 end
        local tip = { title = ("Gold for trip %d: %s"):format(k, ns.money(t.spend.total)), lines = {} }
        for _, e in ipairs(t.spend.list) do
          local what = e.kind == "vendor" and ("%d %s"):format(e.n, (ns.itemInfo(e.id))) or e.kind == "rank" and rankName(e.tr) or (e.r and e.r.name) or "?"
          tip.lines[#tip.lines + 1] = ("%s  %s"):format(what, ns.money(e.cost))
        end
        if k > 1 then tip.lines[#tip.lines + 1] = ("With the trips before it: %s."):format(ns.money(cum[k])) end
        goldRow = { kind = "note", gold = true, done = short == 0, tip = tip,
          right = short > 0 and ("|cffffb040short %s|r"):format(ns.money(short)) or "|cff62cf88carried|r",
          text = ("|cffe8eaefGold|r %s  |cff8d94a3trainer, recipes, vendor goods|r"):format(ns.money(t.spend.total)),
          texts = { ("|cffe8eaefGold|r %s"):format(ns.money(t.spend.total)) } }
      end
      -- bags: still short after what is left with the alt
      local overNow = (t.over and not trips.assumed) and (t.over - away) or 0
      if overNow > 0 then toBring = toBring + 1 end
      -- what you left with the alt: it is asked to mail it back, for the step that needs it
      for _, p in ipairs(carryPlan) do
        local held = 0
        for _, c in ipairs(ns.stock.have(p.id).byChar or {}) do if c.name == carryAlt.name then held = c.n end end
        if held > 0 then
          pubGroups[#pubGroups + 1] = { name = carryAlt.name, other = carryAlt.other, items = { { id = p.id, n = math.min(held, p.n) } }, back = { [p.id] = p.at } }
        end
      end
      for id, from in pairs(madeFrom) do
        -- the Make row says from what and where: "from 800 Silk Cloth in your bank"
        for _, f in ipairs(from) do
          local bb = byBring[f.id]
          local at = {}
          if bb and bb.bank > 0 then at[#at + 1] = "bank" end
          if bb and bb.mail > 0 then at[#at + 1] = "mailbox" end
          f.at = #at > 0 and table.concat(at, " and ") or nil
        end
        madeFromOf[k .. ":" .. id] = from
      end
      -- the trip's patterns, as things to bring: in your bags (or mailbox) it is packed; bought from its vendor on the
      -- way it is covered like vendor goods; to buy on the AH or still to check there (Prep), it is missing
      for _, x in ipairs(t.patterns or {}) do
        if not ns.plans.knows(rt.skill, x.r.spell) then
          local c = G.patternCost(x.r)
          local have = c.bags > 0 and 1 or 0
          local inMail = have == 0 and c.mail > 0 and 1 or 0
          local onWay = have + inMail == 0 and c.pick == "vendor" and 1 or 0
          if have + inMail + onWay == 0 then toBring = toBring + 1
          elseif inMail > 0 then fromMail = fromMail + 1
          elseif onWay > 0 then onTheWay = onTheWay + 1 end
          bring[#bring + 1] = { kind = "item", mode = "pattern", id = c.item, c = c, need = 1, have = have, short = 1 - have,
            inMail = inMail, onVendor = onWay, covered = have + inMail + onWay > 0, buyN = 0, e = { id = c.item } }
        end
      end
      -- what is still missing first, then by name
      table.sort(bring, function(x, y)
        local mx, my = not x.covered and x.have < x.need, not y.covered and y.have < y.need
        if mx ~= my then return mx end
        return (ns.itemInfo(x.id)) < (ns.itemInfo(y.id))
      end)
      -- Packed is the gate: a trip you haven't packed shows what to pack, and its steps open once it is (or on
      -- Start anyway). Without it you would stall halfway: said where, for the trip you are on
      local ready = toBring == 0
      -- all of it in the bags: the Bring list folds; else it stays open for the mailbox and the vendor
      local inBags = ready and fromMail == 0 and onTheWay == 0
      G.started = G.started or {}
      local stepsOpen = ready or G.started[key] or G.openSteps or false
      if k == 1 then G.curPacked = ready or G.started[key] or G.openSteps or false end
      -- how long its crafting takes: steps, what is made first and on the way
      local secs = 0
      for _, c in ipairs(t.steps) do secs = secs + c.n * ns.plans.castTime(c.r.spell) end
      for _, m in ipairs(t.make) do secs = secs + m.crafts * ns.plans.castTime(m.r.spell) end
      for _, m in ipairs(t.makeLater or {}) do secs = secs + m.crafts * ns.plans.castTime(m.r.spell) end
      t.secs = secs
      -- where it goes: the vendors of what it buys on the way, then the trainer
      local vendorIds = {}
      for _, r in ipairs(bring) do
        if r.buyN > 0 and r.how == "vendor" then vendorIds[#vendorIds + 1] = r.id; r.vendorNpc = G.vendorFor(r.id, t) end
      end
      local places, destTexts, destFull = G.tripPlaces(t, vendorIds)
      t.places, t.destFull = places, destFull
      rows[#rows + 1] = { kind = "head", tripHead = true, text = ("%sTrip %d of %d, %d-%d  %s"):format(open and "" or "+ ", k, #trips, t.from, t.to, ns.plans.timeText(secs)), -- upper-cased: no en dash
        done = ready, right = not ready and ("|cffffb040Not packed: %d missing|r"):format(toBring)
          or fromMail > 0 and ("|cff62cf88Ready to go|r |cff5aa9ff\194\183 pick up %d thing%s from your mailbox first|r"):format(fromMail, fromMail == 1 and "" or "s")
          or "|cff62cf88Ready to go|r",
        rights = ready and fromMail > 0 and { ("|cff62cf88Ready to go|r |cff5aa9ff\194\183 pick up %d from your mailbox|r"):format(fromMail),
          ("|cff62cf88Ready to go|r |cff5aa9ff\194\183 %d in mailbox|r"):format(fromMail), "|cff62cf88Ready to go|r" } or nil,
        toggle = "trip", key = key, trip = t, current = k == 1, packed = ready, fromMail = fromMail }
      -- the trip you are on is short: what is missing, in words, with how to get it, first thing under its heading
      if k == 1 then G.missing = nil end
      if k == 1 and not ready then
        local miss = {}
        for _, r in ipairs(bring) do
          local short = r.need - r.have - (r.inMail or 0) - (r.onVendor or 0)
          if not r.covered and not r.pickup and short > 0 then
            local how, npc
            if r.mode == "pattern" then how = r.c.pick == "ah" and "buy it on the AH (Prep)" or "check the AH first (Prep)"
            elseif r.how == "vendor" then
              npc = G.vendorFor(r.id, t)
              local u = ns.prices.unit(r.id)
              how = ("buy at %s%s"):format(npc and ns.sources.npcAt(npc) or "vendor unknown", u and (", " .. ns.money(u * short)) or "")
            else
              local alt, bank
              for _, f in ipairs(r.fetch or {}) do if f.where == "alt" and not alt then alt = f.c elseif f.where == "bank" then bank = true end end
              how = bank and "take it from your bank" or alt and ("%s mails it (Prep)"):format(tostring(alt.name))
                or r.how == "ah" and "buy it on the AH (Prep)" or "find it"
            end
            miss[#miss + 1] = { id = r.id, n = short, how = how, npc = npc }
          end
        end
        if #miss > 0 then
          local m1 = miss[1]
          local first = ("%d %s"):format(m1.n, (ns.itemInfo(m1.id)))
          local more = #miss > 1 and (", +%d more"):format(#miss - 1) or ""
          G.missing = { list = miss, short = first .. more }
          local tipLines = {}
          for _, m in ipairs(miss) do tipLines[#tipLines + 1] = ("%d %s: %s"):format(m.n, (ns.itemInfo(m.id)), m.how) end
          rows[#rows + 1] = { kind = "note", warn = true, missing = miss, npcs = m1.npc and { m1.npc } or nil, why = "Buy", what = first,
            text = ("Missing for this trip: %s (%s)%s"):format(first, m1.how, more),
            texts = { ("Missing for this trip: %s%s"):format(first, more), ("Missing: %s%s"):format(first, more) },
            tip = { title = "Missing for this trip", lines = tipLines } }
        end
      end
      -- where it goes, right under the heading (the heading has no room for it), with the Map to the first place
      if open and #places > 0 then
        local texts = {}
        for _, d in ipairs(destTexts) do texts[#texts + 1] = "|cffe8eaefGo " .. d .. "|r" end
        rows[#rows + 1] = { kind = "note", dest = true, npcs = { places[1].npc },
          why = places[1].role == "pattern" and "Trip " .. k .. ": the pattern stop" or ("Trip %d: go here"):format(k),
          text = "|cffe8eaefGo to|r " .. destFull, texts = texts,
          tip = { title = ("Where trip %d goes"):format(k), lines = { destFull .. ".", ("Map: pins %s."):format(places[1].name) } } }
      end
      -- a pattern whose vendor is a long way from the trip's trainer: said, with a route without it
      if open then
        for _, x in ipairs(t.patterns or {}) do
          local src = not ns.plans.knows(rt.skill, x.r.spell) and G.patternCost(x.r)
          if src and src.far and src.vendor and not src.owned and src.pick == "vendor" then
            local where = ns.sources.place(src.vendor) or "?"
            local name = (ns.itemInfo(x.r.item))
            rows[#rows + 1] = { kind = "note", farStop = x.r, warn = true,
              text = ("Far stop: %s, for %s  |cff8d94a3%s|r"):format(where, name, ns.sources.mins(src)),
              texts = { ("Far stop: %s, for %s"):format(where, name), ("Far stop: %s, for 1 pattern"):format(where),
                ("Far stop: %s, for 1 pattern"):format(ns.DATA.towns[src.vendor] or where), ("Far stop: %s"):format(ns.DATA.towns[src.vendor] or where) },
              tip = { title = "Far stop", lines = {
                ("%s is sold by %s, about %s from %s (estimate: flight paths, or a boat to another continent)."):format(name, ns.sources.npcPlace(src.vendor) or "?", ns.sources.mins(src), src.home and src.home.name or "your city"),
                "New route without it: plans again without this recipe; trainer recipes of about the same cost take its place.",
                "It goes under Left out; Shift+right-click it there to bring it back." } } }
          end
        end
      end
      if open and k == 1 and not ready then
        local bagsLeftNow = function(id) return ns.stock.have(id).bags end
        -- what the mailbox holds is taken and the vendor goods bought before you go: only real shortages are said
        local mailNow = function(id) return settings().noOwn and 0 or (ns.stock.have(id).mail or 0) end
        local stop = ns.trips.stall(t, bagsLeftNow, ns.matsOf, ns.planner.chance, { gold = gold, spend = t.spend and t.spend.list, mail = mailNow })
        G.stall = stop
        if stop then
          local what = stop.money and ("short %s for %s"):format(ns.money(stop.short),
              stop.what.kind == "rank" and rankName(stop.what.tr) or (stop.what.r and stop.what.r.name) or "training")
            or stop.id and ("short %d %s"):format(stop.short, (ns.itemInfo(stop.id))) or "short of materials"
          rows[#rows + 1] = { kind = "note", stall = stop, warn = true, text = ("With what you carry you'd stop at %d: %s"):format(stop.at, what),
            texts = { ("You'd stop at %d: %s"):format(stop.at, what), ("You'd stop at %d"):format(stop.at) } }
          -- short only for the last part: the steps open, you start now and get the rest before you need it
          local from = math.max(t.from, skillNow or t.from)
          if stop.at > from then
            stepsOpen = true
            G.curPacked = true
            rows[#rows + 1] = { kind = "note", startNow = { from = from, to = stop.at }, done = true,
              text = ("|cff62cf88Start now:|r you have enough for %d-%d; get the rest before %d"):format(from, stop.at, stop.at),
              texts = { ("|cff62cf88Start now:|r enough for %d-%d"):format(from, stop.at) } }
          end
        end
      elseif k == 1 then
        G.stall = nil
      end
      -- the slots: materials + the room kept for what the steps make before each clear-out
      local slotsUse = (t.outRoom or 0) > 0 and ("%d + %d"):format(t.matSlots or t.slots, t.outRoom) or tostring(t.slots)
      -- made only for the rows that show it (the open trip): no tooltip tables for folded trips
      local function slotsTipFor() return { title = "Bag room", lines = {
        ("Materials at the fullest point: %d slots."):format(t.matSlots or t.slots),
        (t.outRoom or 0) > 0 and ("Kept free for what you make before you clear it out: %d slots."):format(t.outRoom) or nil,
        ("Free now: %d (%d kept spare for loot and mail)."):format(trips.free, ns.trips.SPARE) } } end
      if open and overNow > 0 then G.bagWarning(rows, t, overNow, carryAlt, carryPlan, rt, k == 1) end
      if open and inBags and not G.openSteps then
        -- packed: the Bring list folds to one line
        rows[#rows + 1] = { kind = "note", done = true, right = slotsUse .. " / " .. (k == 1 and trips.free or t.slots) .. " slots", text = "All packed", tip = slotsTipFor() }
      end
      if open and not (inBags and not G.openSteps) then
        local slotsText = slotsUse .. " slots"
        if k == 1 then
          slotsText = trips.assumed and "64 slots?" or (trips.free - ns.trips.SPARE < ns.trips.MIN_ROOM and ("|cffe06060%d free: make room|r"):format(trips.free))
            or (slotsUse .. " / " .. trips.free .. " slots")
        end
        rows[#rows + 1] = { kind = "head", sub = true, text = "Bring", done = ready, right = slotsText, tip = slotsTipFor() }
        if goldRow then rows[#rows + 1] = goldRow end
        if k == 1 then
          for _, r in ipairs(G.errands(bring, true)) do rows[#rows + 1] = r end
          local toBuy = {}
          for _, r in ipairs(bring) do
            if r.buyN > 0 and r.how == "vendor" then toBuy[#toBuy + 1] = { id = r.id, n = r.buyN } end
          end
          if #toBuy > 0 then
            local v = toBuy[1] and G.vendorFor(toBuy[1].id, t)
            local vn = v and G.npcName(v)
            local vshort = v and ns.DATA.npcs[v] and ns.DATA.npcs[v][1]
            local n, s = #toBuy, #toBuy == 1 and "" or "s"
            rows[#rows + 1] = { kind = "note", buyAll = toBuy, npcs = v and not (ns.merchant and ns.merchant.sells and ns.merchant.sells(toBuy[1].id)) and { v } or nil,
              why = "Buy", what = ("this trip's %d item%s"):format(n, s),
              text = vn and ("|cffe8eaefAt %s:|r buy what this trip needs (%d item%s)"):format(vn, n, s)
                or ("|cffe8eaefVendor unknown:|r what this trip needs from a merchant (%d item%s)"):format(n, s),
              texts = { vn and ("|cffe8eaefAt %s:|r buy this trip's %d item%s"):format(vn, n, s) or nil,
                vshort and ("|cffe8eaefAt %s:|r buy %d item%s"):format(vshort, n, s) or nil,
                ("|cffe8eaefVendor unknown:|r %d item%s"):format(n, s) } }
          end
        end
        for _, m in ipairs(t.make) do
          -- the ones still giving points (the first crafts are skill-ups); the rest were the prep's
          if not (skillNow and m.r.gray and skillNow >= m.r.gray) then
            rows[#rows + 1] = { kind = "item", mode = "make", id = m.id, need = m.n, have = 0, short = m.n, e = byId[m.id] or { id = m.id, make = m.r },
              first = true, from = madeFromOf[k .. ":" .. m.id] }
          end
        end
        for _, r in ipairs(bring) do rows[#rows + 1] = r end
        if #bring == 0 then rows[#rows + 1] = { kind = "note", text = "Nothing: you have it all in your bags." } end
      end
      if open and not stepsOpen then
        rows[#rows + 1] = { kind = "note", toggle = "start", key = key, text = "Steps open when packed (or |cffe8eaefStart anyway|r)",
          texts = { "Steps open when packed (|cffe8eaefStart anyway|r)" } }
      end
      if open and stepsOpen then
        -- Train: all from one trainer; what can be learned now at once, the rest when the skill gets there
        local train, trained = {}, true
        local function when(at) return at <= t.from and "now" or ("at " .. at) end
        for _, x in ipairs(t.ranks) do
          local _, max = ns.plans.skillNow(rt.skill)
          local passed = max and max >= x.tr.newCap or false
          if not passed then trained = false end
          train[#train + 1] = { kind = "train", tr = x.tr, passed = passed, npcs = t.trainer and { t.trainer } or nil, when = when(x.at), at = x.at }
        end
        for _, x in ipairs(t.learn) do
          local known = ns.plans.knows(rt.skill, x.r.spell)
          if not known then trained = false end
          -- a lone trainer's recipe (Odd Child): there, not at the trip's trainer
          train[#train + 1] = { kind = "learn", l = { spell = x.r.spell, r = x.r, how = "trainer", price = x.r.fee, at = x.r.learn,
            npcs = x.r.special and { x.r.special } or t.trainer and { t.trainer } or nil, special = x.r.special }, done = known, when = when(x.at), at = x.at }
        end
        for _, x in ipairs(t.patterns) do
          -- learned from the pattern you bring (it is on the Bring list; the Prep group says where to get it)
          local known = ns.plans.knows(rt.skill, x.r.spell)
          if not known then trained = false end
          train[#train + 1] = { kind = "learn", l = { spell = x.r.spell, r = x.r, item = x.r.item, how = "pattern", pat = G.patternCost(x.r) },
            done = known, when = x.at <= t.from and "now" or ("at " .. x.at), at = x.at }
        end
        table.sort(train, function(x, y) return x.at < y.at end)
        -- Craft: one list in skill order, top to bottom as you go: the steps with their tools, and each recipe or rank
        -- to learn right after the crafts that reach it ("at 160: Learn ..."), greyed until your skill is there. The
        -- trainer for all of them is on the heading: stay by the trainer
        for _, r in ipairs(train) do r.notYet = (skillNow or 0) < r.at end
        rows[#rows + 1] = { kind = "head", sub = true, text = "Craft", done = false,
          right = t.trainer and #train > 0 and ("at " .. G.npcName(t.trainer)) or nil,
          rights = { t.trainer and #train > 0 and ns.DATA.npcs[t.trainer] and ("at " .. ns.DATA.npcs[t.trainer][1]) or nil } }
        local craftAt = #rows
        local ti = 1
        local function trainUpTo(s)
          while train[ti] and (s == nil or train[ti].at <= s) do
            if train[ti].l and ns.plans.isDiscolored(train[ti].l.r) then questRows() end
            rows[#rows + 1] = train[ti]; ti = ti + 1
          end
        end
        local allDone = true
        local tls, ki = rt.tools or {}, 1
        local campSeen = {}
        for _, tl in ipairs(tls) do if tl.at < t.from then ki = ki + 1; if tl.camp then campSeen[tl.key] = true end end end
        for _, c in ipairs(t.steps) do
          local st = c.st
          trainUpTo(c.from)
          while tls[ki] and tls[ki].at <= c.from do
            if tls[ki].camp then campSeen[tls[ki].key] = true end
            rows[#rows + 1] = { kind = "tool", tl = tls[ki], have = not ns.plans.toolMissing(tls[ki]) }
            ki = ki + 1
          end
          -- a camp feature the step is crafted next to (a Fermenter): once, before the first step that needs it, also
          -- on a route planned before the data had them
          local rec = ns.plans.recipe(rt.skill, st.spell)
          for _, tkey in ipairs(rec and rec.tools or {}) do
            local tool = ns.DATA.tools and ns.DATA.tools[tkey]
            if tool and tool[3] == 1 and not campSeen[tkey] then
              campSeen[tkey] = true
              local item = tool[2][1]
              local price = item and ns.prices.unit(item)
              local tl = { key = tkey, name = tool[1], at = st.from, item = item, price = price, kind = price and "buy" or "get", camp = true }
              rows[#rows + 1] = { kind = "tool", tl = tl, have = not ns.plans.toolMissing(tl) }
            end
          end
          -- an intermediate made on the trip, once its recipe is learned and the skill is there: before the step
          -- that needs it
          for _, m in ipairs(t.makeLater or {}) do
            if m.before == c.i then
              rows[#rows + 1] = { kind = "item", mode = "make", id = m.id, need = m.n, have = 0, short = m.n,
                e = byId[m.id] or { id = m.id, make = m.r }, later = true, at = m.at, learnIt = m.learn }
            end
          end
          local isDone = done[c.i] or (skillNow and skillNow >= st.to) or false
          if not isDone then allDone = false end
          if not isDone and ns.plans.isDiscolored(rec) then questRows() end
          rows[#rows + 1] = { kind = "step", i = c.i, st = st, done = isDone, current = (c.i == cur and k == 1) or c.i == G.viewStep, part = c.part, parts = c.parts,
            chunkTo = c.part and c.to or nil, trainer = t.trainer }
          -- where the step's products go, and when: sold at the vendor nearest the trainer, or mailed to an enchanter
          if not isDone then
            for _, o in ipairs(t.outs or {}) do
              if o.i == c.i then rows[#rows + 1] = G.outRow(o, t) end
            end
          end
        end
        trainUpTo(nil)
        rows[craftAt].done = allDone and trained
        -- Then
        rows[#rows + 1] = { kind = "head", sub = true, text = "Then", done = false }
        local any = false
        for _, x in ipairs(t.keep) do
          any = true
          local name = ns.itemInfo(x.id)
          rows[#rows + 1] = { kind = "note", text = ("Bank %d %s: a later trip needs them"):format(x.n, name),
            texts = { ("Bank %d %s for later"):format(x.n, name), ("Bank %d %s"):format(x.n, name) } }
        end
        local nx = trips[k + 1]
        if nx then
          local nextAt = nx.trainer and G.npcName(nx.trainer)
          local nextShort = nx.trainer and ns.DATA.npcs[nx.trainer] and ns.DATA.npcs[nx.trainer][1]
          rows[#rows + 1] = t.why == "trainer" and { kind = "note", text = ("Next: another trainer at %d%s"):format(t.to, nextAt and (", " .. nextAt) or ""),
              texts = { nextShort and ("Next: another trainer at %d, %s"):format(t.to, nextShort) or nil, ("Next: another trainer at %d"):format(t.to) } }
            or t.why == "bags" and { kind = "note", text = "Next: your bags are full, back for the next load", texts = { "Next: bags full, back for the next load" } }
            or { kind = "note", text = "Next: the next trip" }
          any = true
        end
        if not any then rows[#rows + 1] = { kind = "note", text = "Nothing: the route is done after this." } end
      end
    end
  else
    rows[#rows + 1] = { kind = "head", text = "Steps", done = true }
    rows[#rows + 1] = { kind = "note", text = "None: the route is done." }
  end
  if rt.stall then rows[#rows + 1] = { kind = "note", text = ("The route stops at %d: nothing you can learn reliably raises it."):format(rt.stall), warn = true } end
  -- the shopping list of the whole route: folded, click the heading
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
  rows[#rows + 1] = { kind = "head", text = (G.shopOpen and "- " or "+ ") .. "Shopping list, whole route", done = allHave,
    right = not allHave and total or nil, toggle = "shop" }
  if G.shopOpen then
    if #list == 0 then rows[#rows + 1] = { kind = "note", text = "Nothing: you have it all." } end
    for _, r in ipairs(list) do rows[#rows + 1] = r end
  end
  -- what your other characters are asked for: the prep's mail, gold for the trips, what they keep for you
  if trip and ns.asks and ns.asks.publish then ns.asks.publish(rt.skill, pubGroups) end
  -- recipes left out with "not this one", each one click (Shift+right-click) from coming back
  local left = ns.plans.skippedList(rt.skill)
  if #left > 0 then
    rows[#rows + 1] = { kind = "head", text = "Left out", done = false, right = tostring(#left) }
    for _, spell in ipairs(left) do
      local r = ns.plans.recipe(rt.skill, spell)
      rows[#rows + 1] = { kind = "note", text = (r and r.name or ("recipe " .. spell)), skipped = spell }
    end
  end
  -- recipes you don't want on any character (Never suggest this recipe), each one click from coming back
  local never = {}
  for spell in pairs(settings().neverSpells or {}) do
    local r = ns.plans.recipe(rt.skill, spell)
    if r then never[#never + 1] = r end
  end
  local byDefault = next(ns.plans.defaultExcluded(rt.skill)) ~= nil
  if #never > 0 or byDefault then
    table.sort(never, function(a, b) return a.name < b.name end)
    rows[#rows + 1] = { kind = "head", text = "Recipes you don't want", done = false, right = tostring(#never + (byDefault and 1 or 0)) }
    for _, r in ipairs(never) do rows[#rows + 1] = { kind = "note", text = r.name, skipped = r.spell, never = true } end
    -- left out by default: Shift+right-click allows them (the planner's "Allow Discolored potions")
    if byDefault then
      rows[#rows + 1] = { kind = "note", text = "excluded by default: " .. ns.plans.DEFAULT_EXCLUDE_NAME, skipped = 0, byDefault = true,
        tip = { title = "Excluded by default", lines = { "Only a special trainer teaches them, far from town.", "Shift+right-click: allow them (\"Allow Discolored potions\" in the planner's settings) and plan again." } } }
    end
  end
  -- the steps marked done by an older version, folded: each one click from "Not done"
  local marked = {}
  for i, st in ipairs(rt.steps) do if done[i] then marked[#marked + 1] = { i = i, st = st } end end
  if #marked > 0 then
    rows[#rows + 1] = { kind = "head", text = ("%sDone steps (%d)"):format(G.doneOpen and "- " or "+ ", #marked), done = false, toggle = "doneSteps" }
    if G.doneOpen then
      for _, m in ipairs(marked) do
        local r = ns.plans.recipe(rt.skill, m.st.spell)
        rows[#rows + 1] = { kind = "note", doneStep = m.i, right = LINK .. "Not done|r",
          text = ("%d\226\128\147%d  %s"):format(m.st.from, m.st.to, r and r.name or "?") }
      end
    end
  end
  return rows
end

-- "Find another recipe for this step": leave the step's recipe out and plan the route again with other recipes
function G.otherRecipe(st)
  local r = ns.plans.recipe(skillOf(), st.spell)
  local rt, why = ns.plans.skip(route().skill, st.spell, true)
  if rt then ns.print(("left out %s; the route now uses other recipes. Shift+right-click it under \"Left out\" to bring it back."):format(r and r.name or "that recipe"))
  else ns.print("couldn't plan a new route: " .. tostring(why)) end
  G.render()
end

-- Never suggest it (this account, every character): left out for good, the rest of the route planned again from
-- your skill now; Recipes you don't want (the planner's settings) brings it back
function G.never(st, spells, what)
  local rt, why = ns.plans.never(route().skill, spells)
  if rt then ns.print(("%s won't be suggested again; the rest of the route is planned without it. Recipes you don't want (planner settings) brings it back."):format(what or "That recipe"))
  else ns.print("couldn't plan a new route: " .. tostring(why)) end
  G.render()
end

-- Right-click a step: a small menu at the pointer. A step is done only when your skill passes its end, so there is no
-- "mark done" here.
G.STEP_MENU = { { value = "show", text = "Show recipe" }, { value = "other", text = "Find another recipe for this step" } }
function G.stepMenu(owner, row)
  local st = row.st
  local r = ns.plans.recipe(skillOf(), st.spell)
  local items = { { value = "title", text = r and r.name or "this step", title = true } }
  for _, it in ipairs(G.STEP_MENU) do items[#items + 1] = it end
  items[#items + 1] = { value = "never", text = "Never suggest this recipe" }
  local npc = r and r.special
  local sp = npc and ns.DATA.npcs[npc]
  if sp then items[#items + 1] = { value = "neverNpc", text = ("...or any other from %s"):format(sp[1]) } end
  UI.OpenPopup(owner, items, nil, function(v)
    if v == "show" then G.select(st) elseif v == "other" then G.otherRecipe(st)
    elseif v == "never" then G.never(st, { st.spell }, r and r.name)
    elseif v == "neverNpc" and sp then
      G.never(st, ns.spellsOf(npc), ("%s's recipes"):format(sp[1]))
    end
  end, { atCursor = true, width = 260 })
end

-- Take back a mark an older version saved (Undo, Not done): only the marks change, never the route (no recalculation).
-- Marking one done keeps it as the Undo line on top of the list for this session.
function G.markDone(skill, i, on)
  local d = EverlookCraftChar.done
  d[skill] = d[skill] or {}
  d[skill][i] = on and true or nil
  if on then
    G.lastMark = { skill = skill, i = i }
  elseif G.lastMark and G.lastMark.skill == skill and G.lastMark.i == i then
    G.lastMark = nil
  end
  G.render()
end

-- The prep's mail, one group per character, only what is still to come: { { name, other, left, items = { { id, n } } } },
-- and the names of the characters whose part has all arrived (on this character now: bags, bank, mailbox, as much as
-- the trips bring in all). The route remembers what it asked for (EverlookCraftChar.prepMail, per route), as you log
-- over to the alt to send it and back, so "Everything from Isa has arrived" can be said; Refresh forgets those.
-- need: id -> what the trips bring in all.
local function charKey(c) return tostring(c.name) .. "\1" .. tostring(c.account or "") .. (c.other and "\1o" or "") end
function G.mailGroups(rt, prep, need)
  local store = EverlookCraftChar.prepMail or {}
  EverlookCraftChar.prepMail = store
  local mem = store[rt.skill]
  if not mem or mem.at ~= rt.at then mem = { at = rt.at, chars = {} }; store[rt.skill] = mem end
  local groups, byKey, pending, arrived = {}, {}, {}, {}
  for _, a in ipairs(prep.mail) do
    local k = charKey(a.c)
    local g = { name = a.c.name, other = a.c.other and true or nil, items = {}, left = 0 }
    byKey[k], groups[#groups + 1], pending[k] = g, g, {}
    local m = mem.chars[k] or { name = a.c.name, other = a.c.other and true or nil, items = {} }
    mem.chars[k] = m
    for _, x in ipairs(a.items) do
      g.items[#g.items + 1] = { id = x.id, n = x.n }
      g.left = g.left + 1
      pending[k][x.id] = true
      m.items[x.id] = math.max(m.items[x.id] or 0, x.n)
    end
  end
  local keys = {}
  for k in pairs(mem.chars) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local m = mem.chars[k]
    local ids = {}
    for id in pairs(m.items) do if not (pending[k] and pending[k][id]) then ids[#ids + 1] = id end end
    table.sort(ids)
    local got = false
    for _, id in ipairs(ids) do
      local h = ns.stock.have(id)
      if need[id] and h.bags + h.bank + (h.mail or 0) >= need[id] and not G.forgetArrived then
        got = true
      else
        m.items[id] = nil -- arrived and seen (Refresh), or the plan changed: not asked for any more
      end
    end
    if not next(m.items) then mem.chars[k] = nil
    elseif got and not byKey[k] then arrived[#arrived + 1] = tostring(m.name) end
  end
  G.forgetArrived = nil
  return groups, arrived
end

-- The character to leave things with when the bags are too small: one of yours that can mail you, on this WoW
-- account first (the Asks list reaches it). { name, other } or nil; none with "don't count my alts".
function G.carryAlt()
  if settings().noAlts then return nil end
  local best
  local guid, realms = ns.guid(), ns.mailRealms()
  for g, c in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do
    if type(c) == "table" and g ~= guid and c.name and ns.canMail(c, realms) then
      if not best or (c.level or 0) > (best.level or 0) then best = { name = c.name, level = c.level } end
    end
  end
  if best then return best end
  for _, c in ipairs(ns.stock.gold and ns.stock.gold() or {}) do
    if not c.me then return { name = c.name, other = c.other } end
  end
  return nil
end

-- bags a crafter can use, and their slots (special bags left out: they don't hold cloth)
G.BAGS = { [4238] = 6, [5762] = 6, [4240] = 8, [4241] = 8, [5763] = 10, [4245] = 10, [5764] = 10, [5765] = 10,
  [10050] = 12, [10051] = 12, [14046] = 14, [14155] = 16, [14156] = 18 }

-- the biggest bag one of your characters can make (a recipe they know) or a vendor sells: { id, slots, who } or nil
function G.bestBag()
  local best
  local function see(id, who)
    local n = G.BAGS[id]
    if n and (not best or n > best.slots) then best = { id = id, slots = n, who = who } end
  end
  local guid = ns.guid()
  for g, c in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do
    for skill, p in pairs(type(c) == "table" and c.profs or {}) do
      for spell in pairs(p.known or {}) do
        local r = ns.plans.recipe(skill, spell)
        if r and r.creates and G.BAGS[r.creates] then see(r.creates, g == guid and "you" or c.name) end
      end
    end
  end
  for id in pairs(G.BAGS) do
    local it = ns.DATA.items[id]
    if it and it[4] then see(id, "vendor") end
  end
  return best
end

-- The warning on a trip that doesn't fit your bags, with the ways to make room: bank what the trip doesn't use (the
-- biggest first), bigger bags, or leave what the trip needs later with an alt and have it mailed back.
function G.bagWarning(rows, t, over, alt, plan, rt, current)
  -- counted with the 2 slots kept spare on both sides, as the Bring line counts your free slots
  local need, have = t.slots + ns.trips.SPARE, t.room + ns.trips.SPARE
  rows[#rows + 1] = { kind = "note", warn = true, bagsShort = over,
    text = ("Short on bag room: this trip needs %d slots, you have %d free"):format(need, have),
    texts = { ("Short on bag room: needs %d slots, you have %d"):format(need, have), ("Bags: %d slots short"):format(over) },
    tip = { title = "Short on bag room", lines = { ("Materials at the fullest point: %d slots."):format(t.matSlots or t.slots),
      ("Kept free for what you make before a clear-out: %d."):format(t.outRoom or 0),
      ("And %d spare for loot and mail. You have %d free."):format(ns.trips.SPARE, have),
      "The trip stays one trip (one trainer, one place): make room, or leave part with an alt." } } }
  rows[#rows + 1] = { kind = "note", text = ("Make room for about %d:"):format(over) }
  if current then
    -- what is in your bags that the route doesn't use, the most slots first
    local uses = ns.plans.remaining(rt, ns.plans.skillNow(rt.skill))
    local me = ns.me and ns.me()
    local bags = me and ns.stock.bagsOf(me) or {}
    local list = {}
    for id, n in pairs(bags) do
      if not uses[id] and n > 0 and not G.BAGS[id] then
        list[#list + 1] = { id = id, n = n, slots = math.ceil(n / ns.stock.stackSize(id) - 1e-6) }
      end
    end
    table.sort(list, function(x, y) if x.slots ~= y.slots then return x.slots > y.slots end return x.id < y.id end)
    local parts, freed = {}, 0
    for k, x in ipairs(list) do
      if k > 3 then break end
      parts[#parts + 1] = ("%d %s (%d slot%s)"):format(x.n, (ns.itemInfo(x.id)), x.slots, x.slots == 1 and "" or "s")
      freed = freed + x.slots
    end
    if #parts > 0 then
      rows[#rows + 1] = { kind = "note", bankThese = list, text = "|cffe8eaefBank what the trip doesn't use:|r " .. table.concat(parts, ", "),
        texts = { ("|cffe8eaefBank what the trip doesn't use:|r %d items, %d slots"):format(#list, freed), "|cffe8eaefBank what the trip doesn't use|r" },
        tip = { title = "In your bags, not used by the route", lines = (function()
          local l = {}
          for _, x in ipairs(list) do l[#l + 1] = ("%d %s: %d slot%s"):format(x.n, (ns.itemInfo(x.id)), x.slots, x.slots == 1 and "" or "s") end
          return l
        end)() } }
    end
  end
  local bag = G.bestBag()
  -- only a bag bigger than your smallest (an empty bag slot counts as 0)
  local C = C_Container
  local numSlots = C and C.GetContainerNumSlots or rawget(_G, "GetContainerNumSlots")
  if bag and numSlots then
    local smallest
    for b = 1, 4 do
      local n = plain(try(numSlots, b)) or 0
      if not smallest or n < smallest then smallest = n end
    end
    if smallest and bag.slots <= smallest then bag = nil end
  end
  if bag then
    local name = ns.itemInfo(bag.id)
    local who = bag.who == "vendor" and "a vendor sells it" or bag.who == "you" and "you can make it" or (bag.who .. " can make it")
    rows[#rows + 1] = { kind = "note", bag = bag, text = ("|cffe8eaefOr get bigger bags:|r %s (%d slots), %s"):format(name, bag.slots, who),
      texts = { ("|cffe8eaefOr bigger bags:|r %s (%d slots)"):format(name, bag.slots) } }
  end
  if alt and #plan > 0 then
    local parts = {}
    for _, p in ipairs(plan) do parts[#parts + 1] = ("%d %s"):format(p.n, (ns.itemInfo(p.id))) end
    local first = plan[#plan]
    for _, p in ipairs(plan) do if p.at < first.at then first = p end end
    local trainer = t.trainer and ns.DATA.npcs[t.trainer] and ns.DATA.npcs[t.trainer][1]
    local where = trainer and ("the mailbox near " .. trainer) or "a mailbox"
    local who = tostring(alt.name)
    rows[#rows + 1] = { kind = "note", carryLater = plan, alt = alt,
      text = ("|cffe8eaefOr carry part later:|r mail %s to %s now and have %s mail it back; pick it up at %s when you reach %d")
        :format(table.concat(parts, ", "), who, who, where, first.at),
      texts = { ("|cffe8eaefOr carry part later:|r leave %s with %s, pick it up at %d"):format(table.concat(parts, ", "), who, first.at),
        ("|cffe8eaefOr leave part with %s|r until %d"):format(who, first.at) },
      tip = { title = "Carry part later", lines = {
        ("Mail these to %s now: %s."):format(who, table.concat(parts, ", ")),
        ("When you log on to %s, the list of what to send asks to mail them back to %s."):format(who, tostring(ns.me and ns.me() and ns.me().name or "you")),
        ("Pick them up at %s before the step at %d. Mail between your characters takes about an hour on another account, minutes on this one."):format(where, first.at) } } }
  end
end

-- The row under a step that says where its products go and when: sold at the vendor nearest the trip's trainer, or
-- disenchanted (mailed to your enchanter, a mail of 12 at a time). Hover: vendor, AH and disenchant values.
function G.outRow(o, t)
  local name = ns.itemInfo(o.id)
  local out = o.outlet or { how = "sell", where = "vendor" }
  local v = o.values or {}
  local tip = { title = name, lines = {
    ("vendor %s, AH %s, disenchant %s"):format(ns.money(v.vendor), v.ah and ns.money(v.ah) or "no price",
      v.de and ("~" .. ns.money(v.de)) or "can't"),
    v.ah and "AH: the lowest price less the 5% cut. Forty of the same piece rarely sell at it." or nil } }
  local row = { kind = "note", out = o, tip = tip, icon = o.id }
  if out.how == "de" then
    local who = out.who
    local per = math.min(12, o.every and o.every * (o.yield or 1) or o.n)
    local batch = o.n > per and (", %d per mail"):format(per) or ""
    if who.me then
      row.text = ("|cffe8eaefDisenchant|r %d %s yourself  |cff8d94a3enchanting %d|r"):format(o.n, name, who.skill)
      row.texts = { ("|cffe8eaefDisenchant|r %d %s yourself"):format(o.n, name) }
    else
      row.text = ("|cffe8eaefDisenchant|r %d %s: mail to %s (enchanter, %d)%s"):format(o.n, name, tostring(who.name), who.skill, batch)
      row.texts = { ("|cffe8eaefDisenchant:|r mail %d to %s (enchanter, %d)"):format(o.n, tostring(who.name), who.skill),
        ("|cffe8eaefDisenchant:|r mail to %s"):format(tostring(who.name)) }
    end
    tip.lines[#tip.lines + 1] = ("Disenchanting is worth about %s each (%s), more than selling."):format(ns.money(out.value), v.deFrom or "estimate")
    if not who.me then tip.lines[#tip.lines + 1] = ("Mail them to %s at a mailbox as you go: 12 to a mail, 30c postage each."):format(tostring(who.name)) end
    return row
  end
  local vendor = t.trainer and ns.map.nearestTo(ns.map.tradeVendors(), t.trainer) or nil
  local vname = vendor and ns.DATA.npcs[vendor] and ns.DATA.npcs[vendor][1]
  local every = o.every and (", every %d crafts"):format(o.every) or ""
  if out.where == "ah" then
    row.text = ("|cffe8eaefSell|r %d %s at the auction house%s"):format(o.n, name, every)
    row.texts = { ("|cffe8eaefSell|r %d %s at the AH"):format(o.n, name), ("|cffe8eaefSell|r %d %s"):format(o.n, name) }
  else
    row.text = ("|cffe8eaefSell|r %d %s at %s%s"):format(o.n, name, vname or "any merchant", every)
    row.texts = { ("|cffe8eaefSell|r %d %s at %s"):format(o.n, name, vname or "any merchant"), ("|cffe8eaefSell|r %d %s"):format(o.n, name) }
    if vendor then row.npcs, row.why, row.what = { vendor }, "Sell", ("%d %s"):format(o.n, name) end
  end
  if o.every then tip.lines[#tip.lines + 1] = ("Your bags keep %d slots for them: clear them out every %d crafts."):format(t.outRoom or 0, o.every) end
  return row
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
-- the two characters with the most to mail you (then one for the rest; none with noAlts: the prep has them).
-- Nothing when your bags cover it all.
function G.errands(bags, noAlts)
  local bank, mail, byAlt, alts = {}, {}, {}, {}
  for _, r in ipairs(bags) do
    for _, f in ipairs(r.fetch or {}) do
      local x = { id = r.id, n = f.n }
      if f.where == "bank" then bank[#bank + 1] = x
      elseif f.where == "mail" then mail[#mail + 1] = x
      elseif not noAlts then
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
  if #bank > 0 then add("Take from your bank:", bank) end
  if #mail > 0 then add("Take from your mailbox:", mail) end
  table.sort(alts, function(x, y) return x.n > y.n end)
  for k, a in ipairs(alts) do
    if k > 2 then
      local names = {}
      for j = 3, #alts do names[#names + 1] = alts[j].who end
      rows[#rows + 1] = { kind = "note", errand = true, label = "Also log on to and mail over:",
        text = ("|cffe8eaefAlso log on to and mail over:|r %s"):format(table.concat(names, ", ")), alts = { unpack(alts, 3) } }
      break
    end
    add(("Log on to %s and mail to %s:"):format(a.who, tostring(ns.me and ns.me() and ns.me().name or "this character")), a.items)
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

-- Shift+click on an item: searched for at the auction house when it is open (EverlookDB Auctions' own search when
-- its window has one to offer, else the game's search bar), else its link in the chat line you are typing in, else
-- a chat line opened with it. -> "eah" | "ah" | "chat" | "open" | nil
function G.shiftItem(id)
  local name = id and ns.itemInfo(id)
  local link = id and ns.plain(ns.itemLink(id))
  if id and not link and name then
    -- not loaded by the game yet: the link as the game writes it, in the item's quality colour
    local _, _, q = ns.itemInfo(id)
    link = ("|cff%s|Hitem:%d::::::::::::|h[%s]|h|r"):format(ns.qualityColor(q), id, name)
  end
  local eah = rawget(_G, "EverlookDBAuctionsAPI")
  if name and type(eah) == "table" and type(eah.search) == "function" then
    local ok, done = pcall(eah.search, name, true)
    if ok and done then return "eah" end
  end
  local ah = rawget(_G, "AuctionHouseFrame")
  local bar = ah and ah.IsShown and ah:IsShown() and ah.SearchBar
  if name and bar then
    if ah.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then pcall(ah.SetDisplayMode, ah, AuctionHouseFrameDisplayMode.Buy) end
    if bar.SetSearchText then pcall(bar.SetSearchText, bar, name)
    elseif bar.SearchBox and bar.SearchBox.SetText then bar.SearchBox:SetText(name) end
    if bar.StartSearch then pcall(bar.StartSearch, bar) end
    return "ah"
  end
  if not link then return nil end
  local chat = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
  if chat and ChatEdit_InsertLink then pcall(ChatEdit_InsertLink, link) return "chat" end
  if ChatFrame_OpenChat then pcall(ChatFrame_OpenChat, link) return "open" end
  return nil
end

-- switch an item between making it and buying it ready-made (the planner's choice, shared with the Crafting list)
function G.toggleMake(e)
  local mode = e.make and "buy" or "craft"
  if ns.craftList then ns.craftList.setMode(e.id, mode) end
  G.render()
  if ns.onRoute then ns.onRoute(skillOf()) end
end

-- buy at the open merchant everything a trip needs from it: { { id, n } }
function G.buyAll(list)
  local got = {}
  for _, x in ipairs(list or {}) do
    local calls, why = ns.merchant.buyItem(x.id, x.n)
    if calls then got[#got + 1] = ("%d %s"):format(x.n, (ns.itemInfo(x.id)))
    else ns.print(("%s not bought: %s."):format((ns.itemInfo(x.id)), tostring(why))) end
  end
  if #got > 0 then ns.print("bought " .. table.concat(got, ", ") .. ".") end
  G.render()
end

-- send what the route still has to buy at the auction house to EverlookDB Auctions (else Auctionator)
-- what "Add to the AH list" puts on it: { { id, n[, planned] } }
function G.sendItems(rt)
  local items = ns.plans.auctionItems(ns.plans.shopping(rt, ns.plans.skillNow(rt.skill)))
  -- the prep's auction house list, when there is one: the whole route's, less what your alts mail over
  if G.prep and #G.prep.buy > 0 then
    items = {}
    for _, x in ipairs(G.prep.buy) do
      local _, how = ns.prices.unit(x.id)
      if how ~= "vendor" then items[#items + 1] = { x.id, x.n } end
    end
  end
  -- the patterns the guide buys on the AH, at the price it counted
  for _, c in ipairs(G.pats or {}) do
    if not c.owned and c.pick == "ah" and c.ah then items[#items + 1] = { c.item, 1, planned = { count = 1, each = c.ah.price, at = time() } } end
  end
  return items
end

-- the button's words: exactly what it adds ("Add 4 Goldthorn +2 more to the AH list")
function G.sendLabel(items)
  if not items or #items == 0 then return "Nothing to buy at the AH" end
  local first = items[1]
  local more = #items > 1 and (" +%d more"):format(#items - 1) or ""
  return ("Add %d %s%s to the AH list"):format(first[2], (ns.itemInfo(first[1])) or "?", more)
end

function G.send()
  local rt = route()
  if not rt then return end
  local items = G.sendItems(rt)
  local name = ns.profName(rt.skill) .. " skill-up"
  local total = 0
  for _, it in ipairs(items) do
    local each = it.planned and it.planned.each or ns.prices.unit(it[1])
    if each then total = total + each * it[2] end
  end
  local button = G.sendButton or (G.frame and G.frame.send)
  G.sendButton = nil
  -- nothing to buy at the AH: the card says so (and what is still needed elsewhere)
  if #items == 0 then
    local notOn = G.prep and G.prep.notOnList or {}
    local parts = {}
    for k, x in ipairs(notOn) do
      if k > 4 then parts[#parts + 1] = ("+%d more"):format(#notOn - 4) break end
      parts[#parts + 1] = ("%d %s (%s)"):format(x.n, (ns.itemInfo(x.id)), x.how == "vendor" and "vendor" or ("from " .. tostring(x.c.name)))
    end
    ns.print("nothing to add: the route needs nothing from the auction house.")
    ns.cheer({ button = button, ok = false, title = "Nothing added", place = "The route needs nothing from the auction house.",
      extra = #parts > 0 and ("Still needed: " .. table.concat(parts, "; ") .. ".") or nil, done = "Nothing to add", chime = false })
    return false
  end
  local function said(ok, msg, saved)
    name = saved or name
    if ok then ns.print(ns.shoppingSaid(#items, name, msg))
    else ns.print("couldn't send the list: " .. tostring(msg)) end
    -- the card: what went on the list, and what didn't (vendor goods, your alts' mail)
    local extra
    local notOn = G.prep and G.prep.notOnList or {}
    if ok and #notOn > 0 then
      local parts = {}
      for k, x in ipairs(notOn) do
        if k > 4 then parts[#parts + 1] = ("+%d more"):format(#notOn - 4) break end
        parts[#parts + 1] = ("%d %s (%s)"):format(x.n, (ns.itemInfo(x.id)), x.how == "vendor" and ("vendor" .. (x.cost and (", " .. ns.money(x.cost)) or "")) or ("from " .. tostring(x.c.name)))
      end
      extra = "Also needed, not on the AH list: " .. table.concat(parts, "; ") .. "."
    end
    local api = rawget(_G, "EverlookDBAuctionsAPI")
    local openFn = api and (api.openShoppingList or api.openList)
    ns.cheer({ button = button, ok = ok, icon = ok and "check" or "map", title = ok and "Added to your auction house list" or "Nothing added",
      who = ok and ('"%s"'):format(name) or nil,
      place = ok and ("%d item%s, %s planned"):format(#items, #items == 1 and "" or "s", ns.money(total)) or tostring(msg),
      err = not ok and tostring(msg) or nil, extra = extra,
      dist = ok and (openFn and nil or "At the auction house: its Shopping tab") or nil,
      open = ok and openFn and { label = "Open list", fn = function() pcall(openFn, name) end } or nil, done = ok and "Added" or "Not added", chime = ok })
  end
  -- the route's own range (its start, not your skill now): sent again after a skill-up, the same list is updated
  local ok, msg, saved = ns.craftList.sendList(name, items, said, nil, { source = "EverlookDB Crafting \194\183 Skill-up guide",
    why = ("%s skill-up %d to %d on %s: materials to buy"):format(ns.profName(rt.skill), rt.from or 0, rt.to or 0, (UnitName and UnitName("player")) or "you"),
    reason = ("%s %d to %d"):format(ns.profName(rt.skill), rt.from or 0, rt.to or 0) })
  if ok == nil then ns.print("loading item names, one moment...") else said(ok, msg, saved) end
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
  U.SetFont(b.label, T.fontSmall + 1)
  return b
end

-- a word you can click, as wide as its text ("Back to where you are")
local function linkButton(parent, label, onClick)
  local b = CreateFrame("Button", nil, parent)
  b.label = text(b, T.fontSmall + 1, T.text)
  b.label:SetPoint("LEFT", 0, 0)
  function b:SetText(t)
    self.label:SetText(LINK .. t .. "|r")
    self:SetSize(math.ceil(textWidth(self.label)) + 2, 16)
  end
  b:SetText(label)
  b:SetScript("OnClick", function(self, button) onClick(self, button) end)
  b:SetScript("OnEnter", function(self)
    self.label:SetAlpha(0.8)
    if self.tip then
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(self.tip, 1, 1, 1)
      if self.tipBody then GameTooltip:AddLine(self.tipBody, nil, nil, nil, true) end
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(self) self.label:SetAlpha(1); GameTooltip:Hide() end)
  return b
end

---------------------------------------------------------------------------------------------------------------------
-- The card's craft buttons and cast bar (CraftNow.lua does the crafting and follows the cast)

local MORE_H = 18   -- the "N more below" strip under the list: its own room, over no row
local CAST_H = 44   -- the cast rows' height in the card, while they show: the whole run, then this craft

-- a button that can't act now: dimmed but still hoverable, so its tooltip says why
local function setBlocked(b, on)
  b.blocked = on and true or nil
  b:SetAlpha(on and 0.45 or 1)
  b:EnableMouse(true)
end

-- the bottom row (step line and buttons) sits above the cast row while that shows
function G.placeCard(card, casting)
  local extra = casting and CAST_H or 0
  card.go:ClearAllPoints()
  card.go:SetPoint("BOTTOMRIGHT", -8, 8 + extra)
  card.one:ClearAllPoints()
  card.one:SetPoint("RIGHT", card.go, "LEFT", -6, 0)
  card.show:ClearAllPoints()
  card.show:SetPoint("RIGHT", card.one:IsShown() and card.one or card.go, "LEFT", -4, 0)
  card.left:ClearAllPoints()
  card.left:SetPoint("LEFT", card, "BOTTOMLEFT", 10, 19 + extra)
  card.left:SetPoint("RIGHT", card.show, "LEFT", -8, 0)
  if math.abs((card:GetHeight() or 0) - (92 + extra)) >= 0.5 then
    card:SetHeight(92 + extra)
    -- the list under the card moves with it in the same frame: one anchor, no redraw (the bars appear at once when a
    -- craft starts, the redraw comes later)
    if G.placeList then G.placeList() end
  end
end

-- The list's top under the card (its height: the bars while crafting), the "N more below" strip under the list, and
-- the window's height: set from the last redraw's numbers whenever one of them changes, so nothing is ever drawn over
-- anything else
function G.placeList()
  local f = G.frame
  if not (f and f.list and G.listBase) then return end
  local card = f.card
  local top = G.listBase - (card:IsShown() and math.floor((card:GetHeight() or 92) - 92 + 0.5) or 0)
  f.list:ClearAllPoints()
  f.list:SetPoint("TOPLEFT", PAD, top)
  f.list:SetPoint("RIGHT", -PAD, 0)
  local strip = f.more:IsShown() and MORE_H or 0
  f:SetHeight(-top + (G.listShown or 0) * ROW + strip + 56)
end

-- Two bars that never share: on top the whole run of Craft N ("19 of 22 · ~10 s left", a thin gold bar that fills a
-- step per craft and smoothly between), under it this craft ("2 s left on this one", refilled for each craft)
function G.makeCastRow(card)
  local c = CreateFrame("Frame", nil, card)
  c:SetPoint("BOTTOMLEFT", 10, 8)
  c:SetPoint("RIGHT", -10, 0)
  c:SetHeight(38)
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(14, 14)
  c.icon:SetPoint("TOPLEFT", 0, 0)
  c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  c.name = text(c, T.fontSmall + 1, T.text)
  c.name:SetPoint("LEFT", c.icon, "RIGHT", 6, 0)
  c.time = text(c, T.fontSmall + 1, T.muted, "RIGHT")
  c.time:SetPoint("RIGHT", c, "TOPRIGHT", 0, -7)
  c.name:SetPoint("RIGHT", c.time, "LEFT", -8, 0)
  c.track = U.Round(c, 1.5, "BACKGROUND")
  c.track:SetPoint("BOTTOMLEFT", 0, 0)
  c.track:SetPoint("RIGHT", 0, 0)
  c.track:SetHeight(3)
  c.track:SetVertexColor(rgba(T.surface))
  c.fill = U.Round(c, 1.5, "ARTWORK")
  c.fill:SetPoint("BOTTOMLEFT", 0, 0)
  c.fill:SetHeight(3)
  c.fill:SetWidth(1)
  c.fill:SetVertexColor(rgba(T.accentFill or T.accent))
  c.one = text(c, T.fontSmall + 1, T.muted)
  c.one:SetPoint("BOTTOMLEFT", 0, 6)
  c.one:SetText("This one")
  c.oneTime = text(c, T.fontSmall + 1, T.muted, "RIGHT")
  c.oneTime:SetPoint("BOTTOMRIGHT", 0, 6)
  -- the whole run: under the name line
  c.btrack = U.Round(c, 1, "BACKGROUND")
  c.btrack:SetPoint("TOPLEFT", 0, -17)
  c.btrack:SetPoint("RIGHT", 0, 0)
  c.btrack:SetHeight(2)
  c.btrack:SetVertexColor(rgba(T.surface))
  c.bfill = U.Round(c, 1, "ARTWORK")
  c.bfill:SetPoint("TOPLEFT", 0, -17)
  c.bfill:SetHeight(2)
  c.bfill:SetWidth(1)
  c.bfill:SetVertexColor(1, 0.82, 0.2)
  c:Hide()
  -- per-frame work only while a craft casts: the bar moves, the seconds count down (text 10 times a second)
  c.tick = function(self, elapsed)
    self.acc = (self.acc or 0) + (elapsed or 0)
    G.paintCast(self.acc >= 0.1)
    if self.acc >= 0.1 then self.acc = 0 end
  end
  return c
end

local function secs(s)
  if not s then return "?" end
  if s < 60 then return ("%d s"):format(math.ceil(s - 1e-6)) end
  return ns.plans.timeText(s)
end

-- the cast row from CraftNow's view; texts too when `full`
function G.paintCast(full)
  local f = G.frame
  local c = f and f.card and f.card.cast
  if not c then return end
  local v = ns.craftNow and ns.craftNow.view()
  if not v then
    c:Hide()
    c:SetScript("OnUpdate", nil)
    return
  end
  local w = math.max(1, (c:GetWidth() or 0))
  c.fill:SetWidth(math.max(1, w * (v.frac or 0)))
  c.bfill:SetShown(v.batchFrac ~= nil)
  c.btrack:SetShown(v.batchFrac ~= nil)
  if v.batchFrac then c.bfill:SetWidth(math.max(1, w * v.batchFrac)) end
  local state = v.failed and 1 or v.over and 2 or 3
  if state ~= c.state then
    c.state = state
    if v.failed then c.fill:SetVertexColor(rgba(T.danger or T.muted))
    elseif v.over then c.fill:SetVertexColor(rgba(T.ok or T.accent))
    else c.fill:SetVertexColor(rgba(T.accentFill or T.accent)) end
  end
  -- the texts change only when a shown number does (whole seconds, the count): no new strings per frame
  -- compared number by number: no key string per frame
  local k1, k2, k3, k4 = state * 100000 + (v.casting and 50000 or 0) + v.n * 100 + (v.total or 0), v.done,
    math.ceil((v.left or 0) - 1e-6), math.ceil((v.batchLeft or 0) - 1e-6)
  if full ~= false and (k1 ~= c.k1 or k2 ~= c.k2 or k3 ~= c.k3 or k4 ~= c.k4 or v.r ~= c.kr) then
    c.k1, c.k2, c.k3, c.k4, c.kr = k1, k2, k3, k4, v.r
    c.icon:SetTexture(ns.recipeIcon(v.r))
    local name = v.r and v.r.name or "?"
    -- the whole run, on the name line
    local run
    if v.failed then run = ("|cffff6060Interrupted|r: %d made"):format(v.done)
    elseif v.over then run = ("|cff6fd16f%d made|r"):format(v.done)
    elseif v.total then
      local bl = v.batchLeft and secs(v.batchLeft)
      if bl and bl:sub(1, 1) ~= "~" then bl = "~" .. bl end   -- timeText already says "~4 min"
      run = bl and ("%d of %d \194\183 %s left"):format(v.n, v.total, bl) or ("%d of %d"):format(v.n, v.total)
    else run = v.n > 0 and ("#%d"):format(v.n) or "" end
    c.time:SetText(run)
    fitText(c.name, w - 14 - 6 - 8 - textWidth(c.time), { name })
    -- this craft, on its own line
    c.one:SetShown(not (v.over or v.failed))
    c.oneTime:SetText(v.casting and ("%s left on this one"):format(secs(v.left)) or (v.over or v.failed) and "" or "next one starting")
  end
  c:Show()
  if v.casting then
    if not c:GetScript("OnUpdate") then c.acc = 0; c:SetScript("OnUpdate", c.tick) end
  else
    c:SetScript("OnUpdate", nil)
  end
end

-- the current step's recipe and how many crafts it still takes
local function stepRecipe()
  local _, st, rt, skillNow = G.currentStep()
  if not st then return nil end
  local rec = ns.plans.recipe(rt.skill, st.spell)
  local n = ns.plans.craftsLeft(rt, st, skillNow)
  return rec, math.max(1, n or 1), st
end

function G.craft(n)
  local rec = stepRecipe()
  if not rec then return false end
  if G.capNow and G.capNow.skill == rec.skill then
    ns.print(("|cffff5a5aNo skill-up: you're capped at %d/%d. %s first.|r"):format(G.capNow.rank, G.capNow.max, ns.cap.howText(G.capNow)))
    return false
  end
  local how = ns.craftNow.craft(rec, n)
  if not how then
    local st = ns.craftNow.state(rec, n)
    ns.print(st.usable and ("couldn't start %s here: open your %s window and press Create."):format(rec.name, ns.profName(rec.skill))
      or ("%s: %s"):format(rec.name, st.why or st.text))
  end
  G.paintCraft()
  return how
end

-- A step whose recipe you don't know yet: what to do to learn it, as the card's main button.
-- { kind = "use" (the pattern is in your bags: the button uses it) | "mail" | "bank" | "ah" | "vendor" | "trainer" |
-- "none", text (the button), why (its tooltip), item, npc }
function G.learnAction(rec)
  local isPattern = rec.item and rec.item ~= 0 and not rec.trained and not rec.auto
  if isPattern then
    local c = G.patternCost(rec)
    local pn = c.name or "the pattern"
    if c.bags > 0 then
      return { kind = "use", item = c.item, text = "Use the pattern", why = ("Uses %s from your bags: you learn %s, then this button crafts."):format(pn, rec.name) }
    elseif c.mail > 0 then
      return { kind = "mail", text = "Take the pattern from your mailbox", why = ("%s waits in your mailbox: take it, then use it here."):format(pn) }
    elseif c.bank > 0 then
      return { kind = "bank", text = "Take the pattern from your bank", why = ("%s is in your bank: take it, then use it here."):format(pn) }
    elseif c.pick == "ah" and c.ah then
      return { kind = "ah", item = c.item, text = ("Buy pattern on the AH (%s)"):format(ns.money(c.ah.price, true)),
        why = ("%s is on the auction house for %s. At the auction house this button searches for it."):format(pn, ns.money(c.ah.price)) }
    elseif c.vendor then
      local who = ns.DATA.npcs[c.vendor] and ns.DATA.npcs[c.vendor][1] or "vendor unknown"
      return { kind = "vendor", npc = c.vendor, text = ("Buy pattern: %s%s"):format(who, c.vprice and (" (" .. ns.money(c.vprice, true) .. ")") or ""),
        why = ("%s sells %s: %s. The button pins it on your map."):format(who, pn, ns.sources.npcAt(c.vendor) or "place not known") }
    end
    return { kind = "none", text = "Find the pattern first", why = ("No vendor of %s is known and the auction house has none today."):format(pn) }
  end
  local npcs = rec.special and { rec.special } or ns.options.learnNpcs({ how = "trainer", r = rec }, rec.skill)
  local id = npcs and npcs[1] and ns.map.nearest(npcs)
  local who = id and ns.DATA.npcs[id] and ns.DATA.npcs[id][1]
  local fee = rec.fee and (" (" .. ns.money(rec.fee, true) .. ")") or ""
  if who then
    return { kind = "trainer", npc = id, npcs = npcs, text = ("Learn from %s%s"):format(who, fee),
      why = ("%s teaches %s: %s. The button pins the trainer on your map."):format(who, rec.name, ns.sources.npcAt(id) or "place not known") }
  end
  return { kind = "trainer", text = "Learn it (trainer unknown)" .. fee, why = ("Which %s trainer teaches %s isn't in our data."):format(ns.profName(rec.skill), rec.name) }
end

-- the main button's click on a learn action
function G.learnClick(a)
  if not a then return end
  if (a.kind == "trainer" or a.kind == "vendor") and a.npc then
    local rec = stepRecipe()
    ns.map.pin(a.npc, { why = a.kind == "trainer" and "Learn" or "Buy", what = rec and rec.name or nil, source = "Skill-up guide" })
  elseif a.kind == "ah" then
    local api = rawget(_G, "EverlookDBAuctionsAPI")
    local name = ns.itemInfo(a.item)
    if not (api and api.search and name and api.search(name, true)) then ns.print("open the auction house: " .. (name or "the pattern") .. " is there.") end
  else
    ns.print(a.why)
  end
end

-- the secure button over the main one that uses a pattern from your bags (only a secure button may use an item);
-- its item is set out of combat only
function G.useButton(card)
  if card.use then return card.use end
  local b = CreateFrame("Button", "EverlookCraftGuideUse", card, "SecureActionButtonTemplate")
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "item")
  b:SetAllPoints(card.go)
  b:SetFrameLevel(card.go:GetFrameLevel() + 5)
  b:SetScript("OnEnter", function() local e = card.go:GetScript("OnEnter"); if e then e(card.go) end end)
  b:SetScript("OnLeave", function() local e = card.go:GetScript("OnLeave"); if e then e(card.go) end end)
  b:Hide()
  card.use = b
  return b
end

-- the buttons' labels and states for the current step
function G.paintCraft()
  local f = G.frame
  local card = f and f.card
  if not card then return end
  local rec, n = stepRecipe()
  if G.curPacked == false then
    G.craftState = nil
    local rt = route()
    local ok, items = pcall(G.sendItems, rt)
    G.sendNow = ok and items or nil
    card.go:SetText(G.sendLabel(G.sendNow))
    setBlocked(card.go, false)
    card.one:Hide()
  elseif rec then
    local st = ns.craftNow.state(rec, n)
    -- at the rank's cap a craft gives nothing: the buttons stay dimmed, the tooltip says why
    if G.capNow and G.capNow.skill == rec.skill then
      st = { key = "capped", text = ("Capped at %d"):format(G.capNow.max), usable = false, n = 0,
        why = ("No skill-up at %d/%d: %s first."):format(G.capNow.rank, G.capNow.max, ns.cap.howText(G.capNow)) }
    end
    -- not known yet: the way to learn it is the button (it turns into Craft once it is learned)
    G.learnNow = nil
    if st.key == "unknown" then
      local a = G.learnAction(rec)
      G.learnNow = a
      st = { key = "unknown", n = 0, usable = false, text = a.text, why = a.why, learn = a }
    end
    G.craftState, G.craftWant = st, n
    card.go:SetText(st.text)
    setBlocked(card.go, not st.usable and not st.learn)
    local wantUse = st.learn and st.learn.kind == "use"
    if (wantUse or card.use) and not (InCombatLockdown and InCombatLockdown()) then
      local u = G.useButton(card)
      if wantUse then u:SetAttribute("item", "item:" .. st.learn.item) end
      u:SetShown(wantUse and true or false)
    end
    -- Craft 1 beside Craft n, when n is more than one and crafting can start
    local one = st.n > 1 and (st.usable or st.key == "combat" or st.key == "casting")
    card.one:SetShown(one)
    setBlocked(card.one, not st.usable)
  end
  local w = math.ceil(textWidth(card.go.label)) + 24
  if math.abs((card.go:GetWidth() or 0) - math.max(76, w)) >= 1 then card.go:SetWidth(math.max(76, w)) end
  local casting = ns.craftNow.view() ~= nil
  G.placeCard(card, casting)
end

function G.goTip()
  if G.curPacked == false then return G.sendLabel(G.sendNow) end
  local st = G.craftState
  if not st then return nil end
  return st.key == "missing" and "Missing materials" or st.text
end

function G.goBody()
  if G.curPacked == false then
    local items = G.sendNow or {}
    if #items == 0 then return "The trip you are on isn't packed, and nothing of it is on the auction house: the Bring list says where the rest comes from." end
    local parts = {}
    for k, it in ipairs(items) do
      if k > 8 then parts[#parts + 1] = ("+%d more"):format(#items - 8) break end
      parts[#parts + 1] = ("%d %s"):format(it[2], (ns.itemInfo(it[1])) or "?")
    end
    return "Puts these on your auction house list (EverlookDB Auctions: its Shopping tab): " .. table.concat(parts, ", ") .. "."
  end
  local st = G.craftState
  if not st then return nil end
  local rec = stepRecipe()
  local name = rec and rec.name or "it"
  if st.key == "ready" then
    local s = ("Crafts %d %s now (%s in total)."):format(st.n, name, ns.plans.timeText(st.n * ns.plans.castTime(rec.spell)))
    if st.opens then s = s .. " Opens your " .. ns.profName(rec.skill) .. " window first." end
    if st.why then s = s .. "\n" .. st.why end
    return s
  end
  return st.why
end

function G.oneBody()
  local st = G.craftState
  local rec = stepRecipe()
  if not (st and rec) then return nil end
  if st.usable then return ("Crafts one %s (%s)."):format(rec.name, secs(ns.plans.castTime(rec.spell))) end
  return st.why
end

-- a cast started, ended or changed: the cast row and buttons; the whole guide when the row comes or goes
function G.onCast()
  local f = G.frame
  if not (f and f:IsShown()) then return end
  local shown = ns.craftNow.view() ~= nil
  if shown ~= ((f.card:GetHeight() or 92) > 92) then
    G.render()
  else
    G.paintCraft()
    G.paintCast()
  end
end
local prevCast = ns.onCast
ns.onCast = function() if prevCast then prevCast() end G.onCast() end
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
  ns.on(e, function() if G.frame and G.frame:IsShown() then G.paintCraft() end end)
end

local MAILBLUE = { 0.353, 0.663, 1.000, 1 } -- |cff5aa9ff: what waits in your mailbox

-- A Bring row that is covered: what is in your bags, what waits in your mailbox, what the trip buys at the vendor.
-- -> nil when it isn't covered, else { full (the tooltip's line, no colours), texts (longest first, coloured) }
-- "150 ready in your bags, 81 ready for pickup in your mailbox"; "buy 100 at Tharynn on the way \194\183 25s for 100"
function G.bringStatus(row)
  if row.pickup or not (row.covered or row.have >= row.need) then return nil end
  local bags, mail, vend = math.min(row.have, row.need), row.inMail or 0, row.onVendor or 0
  local only = (bags > 0 and 1 or 0) + (mail > 0 and 1 or 0) + (vend > 0 and 1 or 0) == 1
  local green, blue, gold = "|cff62cf88", "|cff5aa9ff", "|cfff5c657"
  local vname
  if vend > 0 then
    local v = row.vendorNpc
    vname = v and ns.DATA.npcs[v] and ns.DATA.npcs[v][1] or (ns.plans.vendorOf and select(2, ns.plans.vendorOf(row.id)))
  end
  local p = row.price or (row.e and row.e.price)
  local cost = p and ("%s for %d"):format(ns.money(math.floor(p * vend + 0.5)), vend) or nil
  local function parts(long)
    local out = {}
    if bags > 0 then
      out[#out + 1] = green .. (long == 2 and (only and "ready in your bags" or ("%d ready in your bags"):format(bags))
        or (only and "in bags" or ("%d in bags"):format(bags))) .. "|r"
    end
    if mail > 0 then
      out[#out + 1] = blue .. (long == 2 and (only and "ready for pickup in your mailbox" or ("%d ready for pickup in your mailbox"):format(mail))
        or (only and "in mailbox" or ("%d in mailbox"):format(mail))) .. "|r"
    end
    if vend > 0 then
      local at = vname and (" at " .. vname) or " (vendor unknown)"
      out[#out + 1] = gold .. (long == 2 and (("buy %d%s on the way"):format(vend, at) .. (cost and (" \194\183 " .. cost) or ""))
        or long == 1 and (("buy %d on the way"):format(vend) .. (cost and (" \194\183 " .. cost) or ""))
        or ("buy %d"):format(vend)) .. "|r"
    end
    return table.concat(out, ", ")
  end
  local full = parts(2):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return { full = full, texts = { parts(2), parts(1), parts(0) } }
end

-- the tooltip of a shopping or bags row: the item, where you have it, its price and where to buy it, the choice
local function itemTooltip(self, row)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  pcall(GameTooltip.SetItemByID, GameTooltip, row.id)
  local h = ns.stock.have(row.id)
  GameTooltip:AddLine(("Need %d: %d in bags, %d in bank%s, %d on other characters"):format(row.need, h.bags, h.bank,
    (h.mail or 0) > 0 and (", " .. h.mail .. " in the mail") or "", h.alts), 1, 0.82, 0)
  for k, c in ipairs(h.byChar) do if k <= 4 then GameTooltip:AddLine(("  %d on %s"):format(c.n, ns.stock.who(c)), 0.7, 0.7, 0.7) end end
  local st = row.mode == "bring" and G.bringStatus(row)
  if st then
    -- the same words as the row, in full: "150 ready in your bags, 81 ready for pickup in your mailbox"
    GameTooltip:AddLine(st.full:sub(1, 1):upper() .. st.full:sub(2) .. ".", 0.4, 0.81, 0.53, true)
    if (row.inMail or 0) > 0 then
      GameTooltip:AddLine(("|cffe8eaef%d in your bags|r + |cff5aa9ff%d in your mailbox|r = %d / %d"):format(math.min(row.have, row.need), row.inMail,
        math.min(row.need, row.have + row.inMail), row.need), 1, 1, 1, true)
      GameTooltip:AddLine("In your mailbox: take it before you go.", 0.353, 0.663, 1, true)
    end
    if (row.onVendor or 0) > 0 then GameTooltip:AddLine("Bought on the way: the gold you carry pays for it.", 0.961, 0.776, 0.341, true) end
  end
  if h.bank > 0 or #h.byChar > 0 or (h.mail or 0) > 0 then
    GameTooltip:AddLine("Bank and mailbox as of your last visit there; other characters as of their last login.", 0.55, 0.58, 0.64, true)
  end
  -- a shopping row: what you own is never bought, only the part still short
  if row.mode ~= "bags" and row.mode ~= "bring" and row.mode ~= "mail" and not settings().noOwn and row.have > 0 then
    local e = row.e or {}
    GameTooltip:AddLine(row.short > 0 and ("You have %d: only the %d short %s."):format(row.have, row.short,
      e.make and "are made" or "are priced") or "You have them all: nothing to buy.", 0.4, 0.81, 0.53, true)
  end
  if row.mix then
    -- bolts or their cloth: either counts in your bags
    local parts = {}
    if (row.own or 0) > 0 then parts[#parts + 1] = ("%d %s"):format(row.own, (ns.itemInfo(row.id))) end
    for _, mm in ipairs(row.mix) do parts[#parts + 1] = ("%d %s"):format(mm.n, (ns.itemInfo(mm.id))) end
    GameTooltip:AddLine(("Bring %s. You make the rest at %d on this trip; in your bags, each %d %s count as one."):format(
      table.concat(parts, " + "), row.later.at or 0, row.mix[1].q, (ns.itemInfo(row.mix[1].id))), 0.8, 0.8, 0.8, true)
  end
  if settings().noOwn then GameTooltip:AddLine("\"Buy everything for the route\" is on: only your bags count.", 0.7, 0.7, 0.7, true) end
  local e = row.e or {}
  -- make or buy: the same two lines and verdict as the planner's What you need (Plans.makeBuy)
  local function makeBuyLines()
    local mb = ns.plans.makeBuy(e, route())
    if not mb then return false end
    GameTooltip:AddDoubleLine(mb.buy.label, ("%s  (%s each)"):format(ns.money(mb.buy.total), ns.money(mb.buy.each)), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(mb.make.label, ("%s  (%s each)"):format(ns.money(mb.make.total), ns.money(mb.make.each)), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddLine("One craft: " .. mb.make.of, 0.55, 0.58, 0.64, true)
    local good = mb.verdict:find("^Making saves") or mb.verdict:find("^Buying saves")
    GameTooltip:AddLine(mb.verdict, good and 0.4 or 0.8, good and 0.81 or 0.8, good and 0.53 or 0.8, true)
    return true
  end
  if e.make then
    if not makeBuyLines() then
      GameTooltip:AddLine(("Make %d yourself: %s each."):format(e.short or e.need or 0, ns.money(e.craftU)), 0.8, 0.8, 0.8, true)
    end
    if e.buyU then GameTooltip:AddLine("Click: buy it instead.", 0.55, 0.58, 0.64, true) end
  else
    local p, how, src = ns.prices.unit(row.id)
    GameTooltip:AddLine(p and ("%s each (%s)"):format(ns.money(p), how == "vendor" and "vendor" or src)
      or "No price yet: not in the last auction house scan, and no vendor sells it.", 0.8, 0.8, 0.8, true)
    if how == "vendor" then
      local _, vname, zone = ns.plans.vendorOf(row.id)
      if vname then GameTooltip:AddLine(("Nearest vendor: %s, %s"):format(vname, zone), 0.8, 0.8, 0.8) end
    end
    if e.buying then
      local mk = G.makeInstead(e)
      makeBuyLines()
      if mk then GameTooltip:AddLine(("Making them takes %s."):format(mk.mats), 0.55, 0.58, 0.64, true) end
      GameTooltip:AddLine("Click: make it yourself instead (more crafting and more items to carry).", 0.55, 0.58, 0.64, true)
    end
  end
  GameTooltip:Show()
end

-- A bought item you could make (e.buying): what making the part still short takes and costs.
-- -> { mats = "45 Mageweave Cloth", cost, save (nil: buying is cheaper), line } or nil (no recipe or no price)
function G.makeInstead(e)
  local r = e and e.buying and e.makeR
  if not (r and e.craftU and e.short and e.short > 0) then return nil end
  local crafts = math.ceil(e.short / (r.yield or 1) - 1e-6)
  local parts = {}
  for _, m in ipairs(ns.matsOf(r)) do parts[#parts + 1] = ("%d %s"):format(crafts * m[2], (ns.itemInfo(m[1]))) end
  local mats = table.concat(parts, ", ")
  local cost = math.floor(e.craftU * crafts * (r.yield or 1) + 0.5)
  local save = G.saving(e)
  local line = save and ("Make %d yourself: %s for %d (%s), making saves %s in total."):format(e.short, ns.money(cost), e.short, mats, ns.money(save))
    or ("Buying is cheaper: making %d takes %s, %s for %d."):format(e.short, mats, ns.money(cost), e.short)
  return { mats = mats, cost = cost, save = save, line = line }
end

-- what making a bought item yourself would save on what you still need; nil when it saves nothing
function G.saving(e)
  if not (e and e.buying and e.craftU and e.price and e.short and e.short > 0) then return nil end
  local save = math.floor((e.price - e.craftU) * e.short)
  return save > 0 and save or nil
end

-- the pattern a row is about (its Prep rows, its Bring row, the trip's Learn row, the shopping list's): nil for others
function G.rowPattern(row)
  if row.kind == "pat" or row.kind == "patopt" or row.kind == "patverdict" then return row.c end
  if row.kind == "item" and row.mode == "pattern" then return row.c end
  if row.kind == "learn" then return row.l.pat or row.patC end
  if row.patSearch then return row.patSearch end
  return nil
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
  r.right = text(r, T.font, T.text, "RIGHT")
  r.right:SetPoint("RIGHT", -4, 0)
  r.map = smallButton(r, "Map", function(self)
    if not self.npcs then return end
    local id = ns.map.nearest(self.npcs)
    if id then ns.map.pin(id, G.pinContext(self)) else ns.print("no one for your side in the data.") end
    G.render()
  end)
  r.map:SetPoint("RIGHT", -2, 0)
  -- a row's own action ("New route without it" on a far stop)
  r.act = smallButton(r, "", function(self) if self.fn then self.fn() end end, 140)
  r.act:SetPoint("RIGHT", -2, 0)
  r.act:Hide()
  -- "Buy" at an open merchant that sells it: what the route still lacks, in whole packs
  r.buy = smallButton(r, "Buy", function(self)
    if self.fn then self.fn() return end
    if self.all then G.buyAll(self.all) return end
    if not self.id then return end
    local calls, why = ns.merchant.buyItem(self.id, self.n)
    if calls then ns.print(("bought %d %s."):format(self.n, (ns.itemInfo(self.id)))) else ns.print("nothing bought: " .. tostring(why) .. ".") end
    G.render()
  end)
  r.buy:SetPoint("RIGHT", -2, 0)
  r.name = text(r, T.font, T.text)
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
  -- a pattern's option lines: the option's name in its own column ("AH", "Vendor", "Summon"), so the details align
  r.col = text(r, T.font, T.muted)
  r.col:SetPoint("LEFT", 34, 0)
  r.col:Hide()
  r:SetScript("OnEnter", function(self)
    local row = self.row
    if not row then return end
    local pc = G.rowPattern(row)
    if pc then
      self.hl:Show()
      G.patternTooltip(self, pc)
      return
    end
    if row.kind == "item" or row.kind == "step" or row.kind == "learn" or row.toggle or row.undo or row.doneStep then self.hl:Show() end
    if row.undo or row.doneStep then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(row.undo and "Undo" or "Not done", 1, 1, 1)
      GameTooltip:AddLine("Click: the step is not done and back in the route where it was. The route stays the same.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
      return
    end
    if row.tip and row.kind ~= "item" then
      -- a row with its own explanation: gold, bag room, where a step's products go
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(row.tip.title or "", 1, 1, 1)
      for k = 1, table.maxn(row.tip.lines or {}) do
        local l = row.tip.lines[k]
        if l then GameTooltip:AddLine(l, 0.8, 0.8, 0.8, true) end
      end
      GameTooltip:Show()
      return
    end
    if row.toggle == "start" then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine("Start anyway", 1, 1, 1)
      GameTooltip:AddLine("Shows the trip's steps before everything is in your bags. You'll stop where the materials run out.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    elseif row.toggle == "trip" then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(("Trip %d: %d\226\128\147%d"):format(row.trip.n, row.trip.from, row.trip.to), 1, 1, 1)
      GameTooltip:AddLine("A trip is one load of your bags: you take it all with you, buy and learn at one place, and craft until the trip's skill is reached.", 0.8, 0.8, 0.8, true)
      if row.trip.destFull then
        GameTooltip:AddLine("To: " .. row.trip.destFull .. ".", 1, 0.82, 0, true)
        GameTooltip:AddLine(("Map: pins %s."):format(row.trip.places[1].name), 0.55, 0.58, 0.64, true)
      else
        GameTooltip:AddLine("Nothing to buy or learn on this trip: craft where you are.", 1, 0.82, 0, true)
      end
      if row.trip.secs then
        GameTooltip:AddLine(("Time: %s of crafting, each cast as you last cast it, else the game's base time."):format(ns.plans.timeText(row.trip.secs)), 0.8, 0.8, 0.8, true)
      end
      GameTooltip:AddLine("Ready to go: all of it in your bags or this character's mailbox, and the gold for the vendor goods it buys on the way.", 0.8, 0.8, 0.8, true)
      GameTooltip:AddLine("Click: fold or unfold it.", 0.55, 0.58, 0.64, true)
      GameTooltip:Show()
    elseif row.toggle == "doneSteps" then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine("Done steps", 1, 1, 1)
      GameTooltip:AddLine("Steps you marked done in an older version. Not done puts one back in the route. Click to show or hide them.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    elseif row.toggle == "laterPrep" then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine("Prep for later trips", 1, 1, 1)
      GameTooltip:AddLine("What only the trips after this one need. It isn't in the step card's count: get it before those trips. Click to show or hide it.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    elseif row.toggle == "notWorth" then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine("Not worth fetching", 1, 1, 1)
      GameTooltip:AddLine("Bought instead of mailed from your characters: cheap vendor goods, and what a character holds when logging on to it would save less than you set (Fetch from alts only when it saves at least ...).", 0.8, 0.8, 0.8, true)
      for _, e in ipairs(row.notWorth) do
        GameTooltip:AddDoubleLine(("%d %s on %s%s"):format(e.it.n, (ns.itemInfo(e.it.id)), tostring(e.c.name), e.it.why == "vendor" and " (vendor)" or ""), ns.money(e.it.value), 0.8, 0.8, 0.8, 1, 1, 1)
      end
      GameTooltip:AddLine("Click: show or hide the list.", 0.55, 0.58, 0.64, true)
      GameTooltip:Show()
    elseif row.toggle then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine("Shopping list, whole route", 1, 1, 1)
      GameTooltip:AddLine("Every material the rest of the route needs, have / need on your characters. Click to show or hide it.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    elseif row.kind == "note" and row.trip then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(("Trip %d: %d\226\128\147%d"):format(row.trip.n, row.trip.from, row.trip.to), 1, 1, 1)
      for _, b in ipairs(row.trip.bring) do GameTooltip:AddLine(("  bring %d %s"):format(b.n, (ns.itemInfo(b.id))), 0.8, 0.8, 0.8) end
      for _, c in ipairs(row.trip.steps) do
        local rec = ns.plans.recipe(skillOf(), c.st.spell)
        GameTooltip:AddLine(("  craft %d %s (%d\226\128\147%d)"):format(c.n, rec and rec.name or "?", c.from, c.to), 0.7, 0.7, 0.7)
      end
      GameTooltip:Show()
    elseif row.kind == "item" then
      itemTooltip(self, row)
    elseif row.kind == "learn" then
      local l = row.l
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      if l.item then pcall(GameTooltip.SetItemByID, GameTooltip, l.item) else GameTooltip:AddLine(l.r.name, 1, 1, 1) end
      if row.srcLines then
        for _, line in ipairs(row.srcLines) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
        GameTooltip:AddLine("Map: pins the vendor named first.", 0.55, 0.58, 0.64, true)
      else
        GameTooltip:AddLine(ns.options.learnLine(l), 0.8, 0.8, 0.8, true)
      end
      GameTooltip:Show()
    elseif row.kind == "step" then
      local lines = ns.options.rowTooltip({ kind = "step", st = row.st }, skillOf())
      if lines then
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        for li, l in ipairs(lines) do if li == 1 then GameTooltip:AddLine(l, 1, 1, 1) else GameTooltip:AddLine(l, nil, nil, nil, true) end end
        GameTooltip:AddLine("Click: show it in your profession window. Right-click: find another recipe or show the recipe.", 0.55, 0.58, 0.64, true)
        GameTooltip:AddLine("Done when your skill passes the step's end.", 0.55, 0.58, 0.64, true)
        GameTooltip:Show()
      end
    elseif row.kind == "note" and row.errand then
      errandTooltip(self, row)
    elseif row.kind == "note" and row.skipped then
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(row.text, 1, 1, 1)
      GameTooltip:AddLine(row.never and "Never suggested, on any of your characters. Shift+right-click: suggest it again (the route is planned again)."
        or "Left out of your route. Shift+right-click: use it again.", 0.55, 0.58, 0.64, true)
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
    -- a pattern: Shift+click searches it at the AH (links it with the chat box open), Ctrl+click is the item's own click
    local pc = G.rowPattern(row)
    if pc and G.patternClick(pc.item, button) then G.render() return end
    if row.patSearch and button ~= "RightButton" and G.ahOpen then G.searchPattern(row.patSearch.item); G.render() return end
    if row.oldCosts and button ~= "RightButton" then G.confirmNew = true; G.render() return end
    if row.choiceMade and button ~= "RightButton" then local rt = route(); if rt then rt.tripChosen = nil end; G.render() return end
    if row.undo or row.doneStep then
      G.markDone(route().skill, row.undo or row.doneStep, false)
      return
    end
    if row.toggle == "doneSteps" then
      G.doneOpen = not G.doneOpen
      G.render()
      return
    end
    if row.toggle == "laterPrep" then
      G.laterOpen = not G.laterOpen
      G.render()
      return
    end
    if row.toggle == "notWorth" then
      G.notWorthOpen = not G.notWorthOpen
      G.render()
      return
    end
    if row.toggle == "shop" then
      G.shopOpen = not G.shopOpen
      G.render()
      return
    end
    if row.toggle == "start" then
      G.started = G.started or {}
      G.started[row.key] = true
      G.render()
      return
    end
    if row.toggle == "trip" then
      G.collapsed = G.collapsed or {}
      G.collapsed[row.key] = not G.collapsed[row.key] or nil
      G.render()
      return
    end
    if row.kind == "item" then
      local e = row.e
      if button ~= "RightButton" and IsShiftKeyDown() then G.shiftItem(row.id) return end
      if button ~= "RightButton" and e and ((e.make and e.buyU) or e.buying) then G.toggleMake(e) end
      return
    end
    if row.kind == "note" and row.skipped then
      if button == "RightButton" and IsShiftKeyDown() then
        if row.byDefault then
          settings().allowDiscolored = true
          local old = route()
          ns.plans.calculateAsync(old.skill, old.to, nil, {})
        elseif row.never then
          settings().neverSpells[row.skipped] = nil
          local old = route()
          ns.plans.calculateAsync(old.skill, old.to, nil, {})
        else
          ns.plans.skip(route().skill, row.skipped, false)
        end
        G.render()
      end
      return
    end
    if row.kind ~= "step" then return end
    local rec = ns.plans.recipe(skillOf(), row.st.spell)
    if button ~= "RightButton" and IsShiftKeyDown() and rec and rec.creates and rec.creates ~= 0 then G.shiftItem(rec.creates) return end
    if button ~= "RightButton" and ns.browser.modifiedClick(rec) then return end
    if button == "RightButton" and IsShiftKeyDown() then
      G.otherRecipe(row.st)
      return
    end
    if button == "RightButton" then
      G.stepMenu(self, row)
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

-- what a Map button's pin is for: "Buy" + "Pattern: Azure Silk Cloak", from this profession's guide
function G.pinContext(b)
  local skill = skillOf()
  return { why = b.why, what = b.what, source = (skill and ns.profName(skill) or "Crafting") .. " guide" }
end

-- the Map button on a row, for npcs, with what it is for (why "Buy", what "100 Bleach"); while our pin is on one of
-- them the button says Unpin and the right text "pinned"
function G.setMap(r, npcs, why, what)
  r.map.npcs, r.map.why, r.map.what = npcs, why, what
  local on = ns.map.pinnedAny and ns.map.pinnedAny(npcs, what)
  r.pinOn = on and true or false
  r.map:SetText(on and "Unpin" or "Map")
  r.map:SetWidth(on and 50 or 44)
  withButton(r, r.map)
end

-- the room a row's name has: from right of the icon to left of the right text (and the Map or Buy button)
local function nameRoom(r)
  local edge = (r:GetWidth() or 0) - 4
  for _, b in ipairs({ r.map, r.buy, r.act }) do
    if b:IsShown() then edge = (r:GetWidth() or 0) - 2 - (b:GetWidth() or 0) - 6 end
  end
  local rw = (r.right:GetText() or "") ~= "" and (textWidth(r.right) + 6) or 0
  if r.pinOn then rw = rw + 50 end -- "pinned" goes in after the name is fitted
  local indent = ((r.row and r.row.kind == "item" and r.row.mode == "mail") or (r.row and r.row.icon)) and 30 or 18
  return edge - rw - (indent + 16 + 6)
end

-- A pattern's Prep rows. "pat": the pattern itself (icon, name; only a far vendor has it: orange, with where),
-- "patopt": one option (its name in the column, the detail, what it comes to with your time on the right, ticked when
-- picked), "patverdict": the verdict with "Go to the vendor anyway" / "Search AH" while the AH price is to be looked at
local ORANGE = "|cffffb040"
function G.paintPattern(r, row)
  local c = row.c
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  if row.kind == "pat" then
    local name, icon, q = ns.itemInfo(c.item)
    name = name or c.name
    r.icon:SetTexture(icon)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.right:SetText(row.right or "")
    r.tick:SetShown(row.done or false)
    r.tick:SetVertexColor(rgba(T.ok))
    local label = ("|cff%s%s|r"):format(ns.qualityColor(q), name)
    if c.farOnly and not row.done then
      local who = ns.DATA.npcs[c.vendor] and ns.DATA.npcs[c.vendor][1] or "?"
      local place = ns.sources.place(c.vendor) or "?"
      local town = ns.DATA.towns and ns.DATA.towns[c.vendor] or place
      fitText(r.name, nameRoom(r), {
        ORANGE .. ("%s: binds on pickup, only from %s, %s|r"):format(name, who, place),
        ORANGE .. ("%s: binds on pickup, only from %s, %s|r"):format(name, who, town),
        ORANGE .. ("%s: only from %s, %s|r"):format(name, who, town),
        ORANGE .. ("%s: only sold in %s|r"):format(name, town), ORANGE .. name .. "|r" })
    else
      r.name:SetText(label)
    end
    return
  end
  r.icon:Hide()
  if row.kind == "patopt" then
    local o = row.opt
    r.col:SetText(o.label)
    r.col:SetTextColor(rgba(o.pick and T.ok or T.muted))
    r.col:Show()
    r.name:SetPoint("LEFT", 34 + 58, 0)
    r.right:SetText(o.right or "")
    r.tick:ClearAllPoints()
    r.tick:SetPoint("LEFT", 18, 0)
    r.tick:SetShown(o.pick or false)
    r.tick:SetVertexColor(rgba(T.ok))
    if o.key == "walk" and c.vendor and not c.owned then G.setMap(r, { c.vendor }, "Buy", c.name) end
    fitText(r.name, nameRoom(r) - 52, { o.detail, o.short })
    r.name:SetTextColor(rgba(o.pick and T.text or T.muted))
    return
  end
  -- the verdict
  r.name:SetPoint("LEFT", 34, 0)
  local room = (r:GetWidth() or 0) - 34 - 8
  if row.check then
    r.act:SetText("Go to the vendor anyway")
    r.act:SetWidth(math.ceil(textWidth(r.act.label)) + 20)
    r.act.fn = function() G.patternPick(c.item, "anyway", true) end
    r.act:Show()
    room = room - (r.act:GetWidth() or 0) - 6
    if G.ahOpen then
      r.buy:SetText("Search AH")
      r.buy:SetWidth(math.ceil(textWidth(r.buy.label)) + 20)
      r.buy.fn = function() G.searchPattern(c.item); G.render() end
      r.buy:ClearAllPoints()
      r.buy:SetPoint("RIGHT", r.act, "LEFT", -4, 0)
      r.buy:Show()
      room = room - (r.buy:GetWidth() or 0) - 4
    end
  elseif c.ah and c.vendor and c.ahState ~= "bop" and (c.pick == "ah" or c.pick == "vendor") then
    -- the tick: Buy on the AH (on: the AH list; off: its vendor), remembered for this pattern
    local on = c.pick == "ah"
    r.act:SetText((on and "|TInterface\\Buttons\\UI-CheckBox-Check:16:16|t" or "|TInterface\\Buttons\\UI-CheckBox-Up:16:16|t") .. " Buy on the AH")
    r.act:SetWidth(math.ceil(textWidth(r.act.label)) + 20)
    r.act.fn = function() G.patternPick(c.item, "ah", not on) end
    r.act:Show()
    room = room - (r.act:GetWidth() or 0) - 6
  elseif row.anyway then
    r.act:SetText("Check the AH instead")
    r.act:SetWidth(math.ceil(textWidth(r.act.label)) + 20)
    r.act.fn = function() G.patternPick(c.item, "anyway", false) end
    r.act:Show()
    room = room - (r.act:GetWidth() or 0) - 6
  end
  local col = row.warn and ORANGE or "|cff62cf88"
  fitText(r.name, room, { col .. row.text .. "|r", row.short and (col .. row.short .. "|r") or nil, col .. (row.text:match("^([^:]+)") or row.text) .. "|r" })
end

local paintRow0
-- while our pin is on this row's NPC: "pinned" in the right column, the button says Unpin
local function paintRow(r, row, rt, skillNow)
  paintRow0(r, row, rt, skillNow)
  if r.map:IsShown() and r.pinOn then
    local t = r.right:GetText() or ""
    if not t:find("pinned", 1, true) then r.right:SetText((t ~= "" and (t .. "  ") or "") .. "|cff5aa9ffpinned|r") end
  end
end
function paintRow0(r, row, rt, skillNow)
  r.row = row
  -- rows are reused while scrolling: the highlight is set fresh every time (the current step, or the row under the mouse)
  r.hl:SetShown(row.current or (r:IsMouseOver() and (row.kind == "item" or row.kind == "step" or row.kind == "learn")) or false)
  r.map:Hide()
  r.map.npcs, r.map.why, r.map.what = nil, nil, nil
  r.pinOn = false
  r.map:SetText("Map")
  r.map:SetWidth(44)
  r.act:Hide()
  r.act.fn = nil
  r.act:SetWidth(140)
  r.buy:Hide()
  r.buy.id, r.buy.all, r.buy.fn = nil, nil, nil
  r.buy:SetText("Buy")
  r.buy:SetWidth(44)
  r.buy:ClearAllPoints()
  r.buy:SetPoint("RIGHT", -2, 0)
  r.col:Hide()
  r.tick:Hide()
  r.icon:Show()
  r.icon:SetSize(16, 16)
  r.icon:SetVertexColor(1, 1, 1)
  r.icon:ClearAllPoints()
  r.icon:SetPoint("LEFT", row.kind == "item" and row.mode == "mail" and 30 or 18, 0)
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.name:SetTextColor(rgba(T.text))
  r.right:SetText("")
  r.right:ClearAllPoints()
  r.right:SetPoint("RIGHT", -4, 0)
  if row.kind == "head" then
    -- a trip's heading stands out (white, bigger); its Bring / Train / Craft / Then sit under it, smaller and in
    r.icon:Hide()
    r.name:SetPoint("LEFT", row.sub and 28 or 18, 0)
    U.SetFont(r.name, row.tripHead and T.font + 2 or T.font)
    r.name:SetText(row.text:upper())
    r.name:SetTextColor(rgba(row.done and T.ok or row.tripHead and T.text or T.gold))
    if row.texts then
      -- too long for the row: shorter wordings, fitted against the shortest right text (the tooltip has it all)
      r.right:SetText(row.rights and row.rights[#row.rights] or row.right or "")
      local rw = (r.right:GetText() or "") ~= "" and (textWidth(r.right) + 8) or 0
      local room = (r:GetWidth() or 0) - (row.sub and 28 or 18) - 4 - rw - (r.map:IsShown() and ((r.map:GetWidth() or 0) + 6) or 0)
      local list = { row.text:upper() }
      for _, t in ipairs(row.texts) do list[#list + 1] = t:upper() end
      fitText(r.name, room, list)
    end
    r.right:SetText(row.right or "")
    if row.rights then fitText(r.right, (r:GetWidth() or 0) - 28 - 8 - textWidth(r.name) - (r.map:IsShown() and ((r.map:GetWidth() or 0) + 6) or 0), { row.right, unpack(row.rights) }) end
    r.tick:SetShown(row.done)
    r.tick:SetVertexColor(rgba(T.ok))
    r.tick:ClearAllPoints()
    r.tick:SetPoint("LEFT", row.sub and 12 or 2, 0)
    return
  end
  r.tick:ClearAllPoints()
  r.tick:SetPoint("LEFT", row.kind == "item" and row.mode == "mail" and 14 or 2, 0)
  U.SetFont(r.name, T.font)
  if row.kind == "pat" or row.kind == "patopt" or row.kind == "patverdict" then
    G.paintPattern(r, row)
    return
  end
  if row.kind == "note" then
    r.icon:Hide()
    r.name:SetPoint("LEFT", 18, 0)
    if row.icon then
      -- where a step's products go: their icon, set in under the step
      local _, icon = ns.itemInfo(row.icon)
      r.icon:SetTexture(icon)
      r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      r.icon:ClearAllPoints()
      r.icon:SetPoint("LEFT", 30, 0)
      r.icon:SetSize(14, 14)
      r.icon:Show()
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    end
    if row.npcs then G.setMap(r, row.npcs, row.why or "Go to", row.what) end
    if row.farStop then
      local rec = row.farStop
      r.act:SetText("New route without it")
      r.act.fn = function() G.skipPattern(rec) end
      withButton(r, r.act)
    end
    if row.addList then
      r.act:SetText(row.addList)
      r.act:SetWidth(math.ceil(textWidth(r.act.label)) + 20)
      r.act.fn = function() G.sendButton = r.act; G.send() end
      withButton(r, r.act)
    end
    if row.excluded then
      r.act:SetText("New route without them")
      r.act:SetWidth(math.ceil(textWidth(r.act.label)) + 20)
      r.act.fn = function()
        local old = route()
        local job, err = ns.plans.calculateAsync(old.skill, old.to, nil, {})
        if not job then ns.print(err) end
      end
      withButton(r, r.act)
    end
    if row.choice then
      r.act:SetText(row.act)
      r.act:SetWidth(math.ceil(textWidth(r.act.label)) + 20)
      r.act.fn = function() G.choose(row.choice) end
      withButton(r, r.act)
    end
    if row.oldCosts then
      r.act:SetText("New route from your skill now")
      r.act:SetWidth(math.ceil(textWidth(r.act.label)) + 20)
      r.act.fn = function() G.confirmNew = true; G.render() end
      withButton(r, r.act)
    end
    if row.patSearch then
      local _, icon = ns.itemInfo(row.patSearch.item)
      r.icon:SetTexture(icon)
      r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      r.icon:ClearAllPoints()
      r.icon:SetPoint("LEFT", 34, 0)
      r.icon:SetSize(14, 14)
      r.icon:Show()
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    end
    r.name:SetText(row.text)
    r.name:SetTextColor(rgba(row.warn and T.danger or (row.pick or row.choiceVerdict) and T.text or T.muted))
    -- a character to mail from: how many items are still to send, ticked when all of them are here
    if row.right then r.right:SetText(row.right) end
    r.tick:SetShown(row.done or false)
    r.tick:SetVertexColor(rgba(T.ok))
    -- too long for the row: shorter wordings (the tooltip has it all)
    if row.texts then fitText(r.name, nameRoom(r), { row.text, unpack(row.texts) }) end
    -- at an open merchant: buy everything this trip needs from it at once
    if row.buyAll and ns.merchant and ns.merchant.sells then
      local here = {}
      for _, x in ipairs(row.buyAll) do if ns.merchant.sells(x.id) then here[#here + 1] = x end end
      if #here > 0 then r.buy.all = here; withButton(r, r.buy) end
    end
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
    if row.mode == "make" and row.prepMake then
      -- have / need, then what to do: "make 39 from 117 Wool Cloth"
      r.right:SetText(count)
      local parts = {}
      for _, f in ipairs(row.from or {}) do parts[#parts + 1] = ("%d %s"):format(f.n, (ns.itemInfo(f.id))) end
      local mk = ("make %d"):format(row.short) .. (#parts > 0 and (" from " .. table.concat(parts, ", ")) or "")
      fitText(r.name, nameRoom(r), { label .. "  |cff8d94a3" .. mk .. " now: no skill-ups left in it|r", label .. "  |cff8d94a3" .. mk .. "|r",
        label .. ("  |cff8d94a3make %d|r"):format(row.short), label })
    elseif row.mode == "make" and row.later then
      -- made on the trip: once it can be ("at 205"), after learning it when you don't know it yet. Right: how many
      -- to make (not a have / need: it isn't made yet)
      r.right:SetText(("make %d"):format(row.need))
      local when = ("at %d"):format(row.at or 0)
      fitText(r.name, nameRoom(r), { "Make " .. label .. "  |cff8d94a3" .. when .. (row.learnIt and ", learn it first" or "") .. "|r",
        "Make " .. label .. "  |cff8d94a3" .. when .. "|r", "Make " .. label })
    elseif row.mode == "make" and row.first then
      r.right:SetText(("make %d"):format(row.need))
      -- from what and where: "from 800 Silk Cloth in your bank"
      local from, fromShort = {}, {}
      for _, f in ipairs(row.from or {}) do
        local nm = ns.itemInfo(f.id)
        from[#from + 1] = ("%d %s"):format(f.n, nm) .. (f.at and (" in your " .. f.at) or "")
        fromShort[#fromShort + 1] = ("%d %s"):format(f.n, nm)
      end
      local fromText = #from > 0 and ("first, from " .. table.concat(from, ", ")) or nil
      local fromShortText = #fromShort > 0 and ("from " .. table.concat(fromShort, ", ")) or nil
      fitText(r.name, nameRoom(r), { fromText and ("Make " .. label .. "  |cff8d94a3" .. fromText .. "|r") or nil,
        fromShortText and ("Make " .. label .. "  |cff8d94a3" .. fromShortText .. "|r") or nil,
        "Make " .. label .. "  |cff8d94a3first, at the bank: a quarter of the room|r", "Make " .. label .. "  |cff8d94a3first|r", "Make " .. label })
    elseif row.mode == "make" then
      r.right:SetText(count)
      r.name:SetText("Make " .. label)
    elseif row.mode == "mail" then
      -- one item a character mails you: how many, ticked once it is here
      -- from an old count of their bags: "probably on Why"
      local maybe = (not ok and row.probably) and ("  |cffffb040probably on %s|r"):format(tostring(row.from)) or ""
      r.right:SetText(("%s%s%d|r"):format(ok and "|cff62cf88" or "|cffe8eaef", (not ok and row.probably) and "~" or "", row.need))
      fitText(r.name, nameRoom(r), { label .. (ok and "  |cff8d94a3here|r" or maybe), label })
    elseif row.mode == "pattern" then
      -- the pattern the trip learns from: in your bags, in your mailbox, bought from its vendor on the way (gold), or
      -- still to get (the Prep group says how)
      local c = row.c
      if ok then
        r.right:SetText(count)
        fitText(r.name, nameRoom(r), { label .. "  |cff8d94a3in your bags|r", label })
      elseif (row.inMail or 0) > 0 then
        r.tick:SetShown(true); r.tick:SetVertexColor(rgba(MAILBLUE))
        r.right:SetText("|cff5aa9ff1 / 1|r")
        fitText(r.name, nameRoom(r), { label .. "  |cff8d94a3ready for pickup in your mailbox|r", label })
      elseif (row.onVendor or 0) > 0 then
        r.tick:SetShown(true); r.tick:SetVertexColor(rgba(T.gold))
        r.right:SetText("|cfff5c657\226\128\148 / 1|r")
        if c.vendor then G.setMap(r, { c.vendor }, "Buy", c.name) end
        local who = c.vendor and ns.DATA.npcs[c.vendor] and ns.DATA.npcs[c.vendor][1] or "vendor unknown"
        local place = c.vendor and ns.sources.place(c.vendor)
        fitText(r.name, nameRoom(r), {
          label .. ("  |cfff5c657buy at %s, %s on the way (%s)|r"):format(who, place or "?", ns.money(c.vprice)),
          label .. ("  |cfff5c657buy at %s on the way|r"):format(who), label .. "  |cfff5c657buy on the way|r", label })
      else
        r.right:SetText(count)
        local what = c.pick == "ah" and "buy it on the AH first (Prep)" or c.pick == "check" and "check the AH first (Prep)" or "no source: pick another recipe"
        fitText(r.name, nameRoom(r), { label .. "  |cffffb040" .. what .. "|r", label })
      end
    elseif row.mode == "bring" then
      -- "2 x Bolt of Mageweave": have / need (what is in your bags), ticked green when that many are; blue when the
      -- rest waits in this character's mailbox, gold when it is vendor goods the trip's gold pays for
      r.right:SetText(count)
      label = ("%d x %s"):format(row.need, label)
      local st = G.bringStatus(row)
      if st and not ok then
        r.tick:SetShown(true)
        r.tick:SetVertexColor(rgba((row.inMail or 0) > 0 and MAILBLUE or T.gold))
        -- the count agrees with the status: vendor goods "— / 30" (gold: bought on the way, the status says so), else
        -- bags + mailbox "24 / 24" (blue)
        if (row.onVendor or 0) > 0 then r.right:SetText(("|cfff5c657%s / %d|r"):format(row.have > 0 and tostring(math.min(row.have, row.need)) or "\226\128\148", row.need))
        else r.right:SetText(("|cff5aa9ff%d / %d|r"):format(math.min(row.need, row.have + (row.inMail or 0)), row.need)) end
      end
      if st and not (row.mix and ok) then
        -- a vendor row carries its Buy button (at an open merchant) or the map to the vendor
        if (row.onVendor or 0) > 0 and ns.merchant and ns.merchant.sells(row.id) then
          r.buy.id, r.buy.n = row.id, row.onVendor
          withButton(r, r.buy)
        elseif (row.onVendor or 0) > 0 then
          local it = ns.DATA.items[row.id]
          if it and #it[7] > 0 then G.setMap(r, it[7], "Buy", ("%d %s"):format(row.onVendor, (ns.itemInfo(row.id)))) end
        end
        local list = {}
        for _, t in ipairs(st.texts) do list[#list + 1] = label .. "  " .. t end
        list[#list + 1] = label
        fitText(r.name, nameRoom(r), list)
        return
      end
      if row.mix then
        -- bolts or their cloth: "35 bolts + 115 Runecloth, make at 205"
        local parts, short = {}, {}
        if (row.own or 0) > 0 then parts[#parts + 1] = ("%d bolts"):format(row.own); short[#short + 1] = tostring(row.own) end
        for _, mm in ipairs(row.mix) do
          parts[#parts + 1] = ("%d %s"):format(mm.n, (ns.itemInfo(mm.id)))
          short[#short + 1] = parts[#parts]
        end
        local how, howShort = table.concat(parts, " + "), table.concat(short, " + ")
        local at = ("make at %d"):format(row.later.at or 0)
        fitText(r.name, nameRoom(r), { label .. "  |cff8d94a3" .. how .. ", " .. at .. "|r", label .. "  |cff8d94a3" .. howShort .. ", " .. at .. "|r",
          label .. "  |cff8d94a3" .. howShort .. "|r", label .. "  |cff8d94a3or cloth, " .. at .. "|r", label })
        return
      end
      if row.pickup then
        -- the bags are too small: this stays with an alt and comes back by mail for the step that needs it
        r.right:SetText("|cff8d94a3later|r")
        local who = tostring(row.pickupAlt and row.pickupAlt.name or "your alt")
        fitText(r.name, nameRoom(r), { label .. ("  |cff8d94a3with %s, pick it up at %d|r"):format(who, row.pickup.at),
          label .. ("  |cff8d94a3pick up at %d|r"):format(row.pickup.at), label })
        return
      end
      -- where the rest is, then what to buy: "18 in bank, 10 on Isa; buy 12 at a vendor"
      local vn = row.how == "vendor" and G.vendorFor and G.vendorFor(row.id) or nil
      local buy = row.buyN > 0 and (row.how == "vendor" and ("buy %d at %s"):format(row.buyN, vn and ns.sources.npcAt(vn) or "a merchant (vendor unknown)")
        or row.how == "ah" and ("buy %d at the AH"):format(row.buyN) or ("find %d"):format(row.buyN)) or nil
      if buy and row.how == "vendor" and ns.merchant and ns.merchant.sells(row.id) then
        r.buy.id, r.buy.n = row.id, row.buyN
        withButton(r, r.buy)
      elseif buy and row.how == "vendor" then
        local it = ns.DATA.items[row.id]
        if it and #it[7] > 0 then G.setMap(r, it[7], "Buy", ("%d %s"):format(row.buyN, (ns.itemInfo(row.id)))) end
      end
      local function at(k)
        local t = G.whereText(row.fetch, k)
        local both = t and buy and (t .. "; " .. buy) or t or buy
        return both and (label .. "  |cff8d94a3" .. both .. "|r") or nil
      end
      fitText(r.name, nameRoom(r), { at(2), at(1), at(0), buy and (label .. "  |cff8d94a3" .. buy .. "|r") or nil, label })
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
      if row.prep then
        -- the prep's AH part: have / need on the right, what to buy after the name: "buy 39 (2g 35s for 39)"
        r.right:SetText(count)
        local p = row.price or e.price
        local cost = p and ("%s for %d"):format(ns.money(p * row.short), row.short) or "no price yet"
        local buy = ("buy %d"):format(row.short)
        local at = row.mode == "ah" and " at the AH" or ""
        fitText(r.name, nameRoom(r), {
          save and (label .. ("  |cff8d94a3%s%s (%s)|r  |cff62cf88making saves %s|r"):format(buy, at, cost, ns.money(save))) or nil,
          label .. ("  |cff8d94a3%s%s (%s)|r"):format(buy, at, cost),
          label .. ("  |cff8d94a3%s (%s)|r"):format(buy, cost),
          label .. ("  |cff8d94a3%s|r"):format(buy),
          label })
        return
      end
      r.right:SetText(ok and count or ("%s  %s"):format(count, e.price and ns.money(e.price * row.short) or ns.money(nil)))
      if not ok and row.mode == "vendor" then
        if ns.merchant and ns.merchant.sells(row.id) then
          r.buy.id, r.buy.n = row.id, row.short
          withButton(r, r.buy)
        else
          local it = ns.DATA.items[row.id]
          if it and #it[7] > 0 then G.setMap(r, it[7], "Buy", ("%d %s"):format(row.short, (ns.itemInfo(row.id)))) end
        end
      end
      -- never under the right column: the saving shrinks to a green "make" (the tooltip says how much), then the
      -- where goes, then the name is cut off
      local w = "  |cff8d94a3" .. where .. "|r"
      local mk = not ok and G.makeInstead(e)
      fitText(r.name, nameRoom(r), {
        mk and save and (label .. w .. ("  |cff62cf88making saves %s in total|r"):format(ns.money(save))) or nil,
        mk and not save and (label .. w .. "  |cff8d94a3buying is cheaper|r") or nil,
        label .. w .. (save and ("  |cff62cf88make: saves %s|r"):format(ns.money(save)) or ""),
        save and (label .. w .. "  |cff62cf88make|r") or nil,
        save and (label .. "  |cff62cf88make|r") or nil,
        label .. w,
        label,
      })
    end
    return
  end
  if row.kind == "learn" and row.l.pat then
    -- in a trip: learned from the pattern you bring, with the pattern's own icon and tooltip
    local l, c = row.l, row.l.pat
    local _, icon = ns.itemInfo(c.item)
    r.icon:SetTexture(icon)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.right:SetText(row.done and "known" or "")
    local pre = row.when and row.when ~= "now" and ("|cff8d94a3%s:|r "):format(row.when) or ""
    if row.done then
      r.name:SetText(pre .. "Learn " .. l.r.name)
    elseif c.bags > 0 then
      fitText(r.name, nameRoom(r), { pre .. ("Learn %s from the pattern in your bags"):format(l.r.name), pre .. ("Learn %s from the pattern"):format(l.r.name), pre .. "Learn " .. l.r.name })
    elseif c.mail > 0 then
      fitText(r.name, nameRoom(r), { pre .. ("Learn %s from the pattern in your mailbox |cff5aa9ff(take it first)|r"):format(l.r.name),
        pre .. ("Learn %s  |cff5aa9ffpattern in your mailbox|r"):format(l.r.name), pre .. "Learn " .. l.r.name })
    elseif c.bank > 0 then
      fitText(r.name, nameRoom(r), { pre .. ("Learn %s from the pattern in your bank |cff5aa9ff(take it first)|r"):format(l.r.name),
        pre .. ("Learn %s  |cff5aa9ffpattern in your bank|r"):format(l.r.name), pre .. "Learn " .. l.r.name })
    elseif c.pick == "vendor" and not c.owned then
      fitText(r.name, nameRoom(r), { pre .. ("Learn %s  |cff8d94a3from the pattern you buy on the way|r"):format(l.r.name),
        pre .. ("Learn %s  |cff8d94a3pattern bought on the way|r"):format(l.r.name), pre .. "Learn " .. l.r.name })
    else
      fitText(r.name, nameRoom(r), { pre .. ("Learn %s from %s  |cffffb040not in your bags yet|r"):format(l.r.name, c.name),
        pre .. ("Learn %s  |cffffb040pattern not in your bags yet|r"):format(l.r.name), pre .. ("Learn %s  |cffffb040no pattern yet|r"):format(l.r.name), pre .. "Learn " .. l.r.name })
    end
    r.tick:SetShown(row.done or false)
    r.tick:SetVertexColor(rgba(T.ok))
    if row.done or row.notYet then r.name:SetTextColor(rgba(T.muted)) end
    if row.notYet then r.icon:SetVertexColor(rgba(T.muted)) end
    return
  end
  if row.kind == "learn" and not row.done and row.l.item and row.l.item ~= 0 and (row.l.how == "vendor" or row.l.how == "ah") and row.l.r then
    -- the shopping list's pattern: the pattern itself, where the guide gets it
    local l = row.l
    local c = G.patternCost(l.r)
    row.patC = c
    local name, icon, q = ns.itemInfo(c.item)
    r.icon:SetTexture(icon)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local label = ("|cff%s%s|r"):format(ns.qualityColor(q), name or c.name)
    local price = c.owned and "" or c.pick == "ah" and c.ah and ns.money(c.ah.price) or c.vprice and ns.money(c.vprice) or ""
    r.right:SetText(c.owned and (G.patternWhere(c) or "") or price)
    if not c.owned and c.pick == "vendor" and c.vendor then G.setMap(r, { c.vendor }, "Buy", c.name) end
    local what = c.owned and nil or c.pick == "ah" and "on the AH" or c.pick == "vendor" and ("from " .. (ns.sources.npcAt(c.vendor) or "vendor unknown"))
      or c.pick == "check" and "|cffffb040check the AH first|r" or "|cffe06060no source|r"
    fitText(r.name, nameRoom(r), { what and (label .. "  |cff8d94a3" .. what .. "|r") or nil, label })
    r.tick:SetShown(c.owned)
    r.tick:SetVertexColor(rgba(T.ok))
    return
  end
  if row.kind == "learn" then
    local l = row.l
    UI.SetIcon(r.icon, "scroll")
    r.icon:SetVertexColor(rgba(T.gold))
    r.right:SetText(row.done and "known" or l.how == "teacher" and "" or ns.money(l.price))
    local npcs = not row.done and not row.notYet and (l.npcs or ns.options.learnNpcs(l, rt.skill))
    if npcs then G.setMap(r, npcs, "Learn", l.r.name) end
    local who = l.npcs and l.npcs[1] and G.npcName(l.npcs[1])
    r.map.why, r.map.what = "Learn", l.r.name
    -- a pattern: which vendor, where, and the auction house ("Buy Pattern: Azure Silk Cloak from Brienna Starglow,
    -- Thalanaar (Feralas)")
    local src = l.how == "vendor" and (l.src or G.patternSource(l.r, nil))
    if src and not row.done then
      local name = (ns.itemInfo(l.r.item)) or l.r.name
      local pt = ns.sources.patternText(l.r, src, name)
      r.map:Hide()
      r.right:ClearAllPoints()
      r.right:SetPoint("RIGHT", -4, 0)
      if pt.npcs and not row.notYet then G.setMap(r, pt.npcs, "Buy", name) end
      r.right:SetText(src.vendor and ns.money(l.price) or pt.ahShort and ns.money(src.ah.price) or "")
      local pre = row.when and row.when ~= "buy now" and ("|cff8d94a3%s:|r "):format((row.when:gsub("^buy now, ", ""))) or ""
      local list = {}
      for _, tx in ipairs(pt.texts) do list[#list + 1] = pre .. tx end
      fitText(r.name, nameRoom(r), list)
      if pt.warn then r.name:SetTextColor(rgba(T.danger)) end
      if row.notYet then r.name:SetTextColor(rgba(T.muted)); r.icon:SetVertexColor(rgba(T.muted)) end
      row.srcLines = pt.lines
      r.tick:SetShown(false)
      return
    end
    -- a lone trainer's recipe: who, where, the landmark, in orange (a trip of its own)
    -- (a teacher in your own city is an ordinary Learn row: no trip)
    if l.special and not row.done and ns.sources.minutesFrom(ns.sources.home(rt.side), l.special) ~= 0 then
      local spName = ns.DATA.npcs[l.special] and ns.DATA.npcs[l.special][1] or "?"
      -- the skill it needs: an estimate unless a trainer window confirmed it, and what AllTheThings says when it differs
      local rec = l.r
      local need = rec.learnKnown and ("needs %d"):format(rec.learn)
        or rec.attLearn and ("needs ~%d (estimated; AllTheThings says %d)"):format(rec.learn, rec.attLearn)
        or ("needs ~%d (estimated)"):format(rec.learn)
      local needShort = rec.learnKnown and ("needs %d"):format(rec.learn) or ("needs ~%d, estimated"):format(rec.learn)
      fitText(r.name, nameRoom(r), { ("Learn %s at %s, %s"):format(rec.name, ns.specialWhere(l.special), need),
        ("Learn %s at %s, %s"):format(rec.name, ns.specialWhere(l.special), needShort),
        ("Learn %s at %s"):format(rec.name, ns.specialWhere(l.special)), ("Learn %s at %s"):format(rec.name, spName) })
      r.name:SetTextColor(1, 0.69, 0.25)
      r.tick:SetShown(false)
      return
    end
    -- in a trip: when ("now", "at 115"); the trainer is in the heading
    if row.when and row.when ~= "now" and row.when ~= "buy now" then
      -- later in the trip: "at 160: Learn Crimson Silk Pantaloons", after the crafts that get you there
      fitText(r.name, nameRoom(r), { ("|cff8d94a3%s:|r Learn %s"):format(row.when, l.r.name), ("Learn %s"):format(l.r.name) })
    elseif row.when then fitText(r.name, nameRoom(r), { ("Learn %s  |cff8d94a3%s|r"):format(l.r.name, row.when), ("Learn %s"):format(l.r.name) })
    else fitText(r.name, nameRoom(r), { who and ("Learn %s  |cff8d94a3at %s|r"):format(l.r.name, who) or nil, ("Learn %s"):format(l.r.name) }) end
    r.tick:SetShown(row.done or false)
    r.tick:SetVertexColor(rgba(T.ok))
    if row.done or row.notYet then r.name:SetTextColor(rgba(T.muted)) end
    if row.notYet then r.icon:SetVertexColor(rgba(T.muted)) end
    return
  end
  if row.kind == "train" or row.kind == "tool" then
    local title = ns.options.rowTitle(row, rt.skill)
    if row.kind == "train" then
      UI.SetIcon(r.icon, "book")
      r.icon:SetVertexColor(rgba(T.gold))
      local lvl = row.tr.level and (plain(try(UnitLevel, "player")) or 0) < row.tr.level
      local when = row.when or ("at " .. row.tr.at)
      r.name:SetText((when ~= "now" and ("|cff8d94a3%s:|r %s"):format(when, title) or (title .. "  |cff8d94a3now|r")) .. (lvl and ("  |cffe06060level %d|r"):format(row.tr.level) or ""))
      r.right:SetText(ns.money(row.tr.fee))
    else
      local _, icon = ns.itemInfo(row.tl.item or 0)
      r.icon:SetTexture(icon)
      r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      r.name:SetText(title)
      r.right:SetText(row.tl.kind == "buy" and ns.money(row.tl.price) or "")
    end
    local passed = row.passed or row.have
    r.name:SetTextColor(rgba((passed or row.notYet) and T.muted or T.gold))
    if row.notYet then r.icon:SetVertexColor(rgba(T.muted)) end
    local npcs = not passed and not row.notYet and (row.npcs or ns.options.rowNpcs(row, rt.skill))
    if npcs then G.setMap(r, npcs, row.kind == "train" and "Train" or "Get", (title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) end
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
  local head = ("%s%d\226\128\147%d|r  %s"):format(col, st.from, st.to, rec and rec.name or "?")
  r.name:SetText(head)
  if row.done then r.name:SetTextColor(rgba(T.muted)) end
  local left, left90 = ns.plans.craftsLeft(rt, st, skillNow)
  local made = not row.done and G.made(rt, st) or 0
  -- and how long that takes: WoW Forever's casts are long
  local tm = not row.done and rec and ("  \194\183  " .. ns.plans.timeText(left * ns.plans.castTime(rec.spell))) or ""
  r.right:SetText(row.done and "done" or made > 0 and ("made %d \194\183 ~%d left"):format(made, left) .. tm
    or (settings().buffer and left90 > left) and ("craft ~%dx, buy %d"):format(left, left90) .. tm or ("craft ~%dx"):format(left) .. tm)
  -- the recipe's name never gets cut: the right side gets shorter first ("craft ~20x, buy 22 · ~15 min", then
  -- "~20x · ~15 min", then "~20x")
  local rights = not row.done and {
    made > 0 and ("~%d left"):format(left) .. tm or ("~%dx"):format(left) .. tm,
    made > 0 and ("~%d left"):format(left) or ("~%dx"):format(left) } or {}
  -- a recipe you don't know yet: where to learn it, with the Map button
  local learnAt, learnShort
  if not row.done and rec and not st.known and not ns.plans.knows(rt.skill, st.spell) then
    local ids = row.trainer and (rec.trained or (rec.item or 0) == 0) and { row.trainer }
      or ns.options.rowNpcs({ kind = "step", st = st }, rt.skill)
      or ns.options.learnNpcs({ r = rec, how = "trainer" }, rt.skill)
    local id = ids and ns.map.nearest(ids)
    if id then
      learnAt = "learn at " .. (G.npcName(id) or "?")
      learnShort = "learn at " .. ((ns.DATA.npcs[id] or {})[1] or "?")
      G.setMap(r, { id }, "Learn", rec.name)
    end
  end
  -- a step split over two trips (the bags are full): this trip's part
  if row.part then
    head = head .. ("  |cff8d94a3part %d of %d|r"):format(row.part, row.parts)
    r.name:SetText(head)
  end
  for _, rtxt in ipairs(rights) do
    local room = nameRoom(r)
    if room <= 0 or textWidth(r.name) <= room then break end
    r.right:SetText(rtxt)
  end
  -- a step of crafts the route makes anyway (bolts for later steps): says so while it fits
  if not row.done and (st.need or learnAt) then
    local need = st.need and "you need them for later" or nil
    local both = learnAt and need and (need .. "; " .. learnAt) or learnAt or need
    fitText(r.name, nameRoom(r), { head .. "  |cff8d94a3" .. both .. "|r", learnAt and (head .. "  |cff8d94a3" .. learnAt .. "|r") or nil,
      learnShort and (head .. "  |cff8d94a3" .. learnShort .. "|r") or nil, need and (head .. "  |cff8d94a3for later|r") or nil, head })
  end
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
  -- "New route from your skill now" plans a new one
  f.refresh = UI.IconButton(f, "refresh", "Refresh", function() G.refresh() end, 22, "R")
  f.refresh.tipBody = "Counts your bags again and updates have / need now. The route stays the same (New route from your skill now plans a new one). The guide also updates by itself a moment after your bags change."
  f.titleBar:AddRight(f.refresh, 2)
  -- plan the same route again with the prices you have now (after an AH scan): the cost line says what changed
  f.recalc = UI.Button(f, "Recalculate", function(self) G.recalculate(self) end, 90)
  f.recalc:SetHeight(18)
  U.SetFont(f.recalc.label, T.fontSmall + 1)
  f.recalc:SetPoint("TOPRIGHT", -PAD, -31)
  UI.Tooltip(f.recalc, "Recalculate", "Works out the cheapest route again, from your skill now to the same target, with the auction prices you have now. Scan the auction house first for today's prices. Recipes you left out stay left out; Undo in the planner brings the old route back.")
  -- what the rest of the route costs at the prices you have now, beside Recalculate (G.costText)
  f.cost = text(f, T.font, T.text)
  f.cost:SetPoint("RIGHT", f.recalc, "LEFT", -8, 0)
  f.cost:SetWordWrap(false)
  f.sub = text(f, T.font, T.muted)
  f.sub:SetPoint("TOPLEFT", PAD + 2, -34)
  f.sub:SetPoint("RIGHT", f.cost, "LEFT", -8, 0)
  f.sub:SetWordWrap(false)
  f.bar = ns.widgets.SkillBar(f, W - 2 * PAD - 4, T, 8)
  f.bar:SetPoint("TOPLEFT", PAD + 2, -52)

  -- a pattern only a far vendor sells (binds on pickup): impossible to miss, above the step bar, with the Map to its
  -- vendor and a route without it
  f.banner = CreateFrame("Frame", nil, f)
  f.banner:SetPoint("TOPLEFT", PAD, -70)
  f.banner:SetPoint("RIGHT", -PAD, 0)
  f.banner:SetHeight(60)
  f.banner.eluiTheme = T
  f.banner.fill, f.banner.edge = U.RoundBox(f.banner, 6, { 0.30, 0.17, 0.04, 0.92 }, { 1, 0.69, 0.25, 0.9 })
  f.banner.text = UI.Text(f.banner, T.font, T.text)
  f.banner.text:SetPoint("TOPLEFT", 10, -8)
  f.banner.text:SetPoint("RIGHT", -10, 0)
  f.banner.text:SetJustifyH("LEFT")
  f.banner.text:SetWordWrap(true)
  f.banner.why = UI.Text(f.banner, T.fontSmall + 1, T.muted)
  f.banner.why:SetPoint("TOPLEFT", f.banner.text, "BOTTOMLEFT", 0, -4)
  f.banner.why:SetPoint("RIGHT", -10, 0)
  f.banner.why:SetJustifyH("LEFT")
  f.banner.why:SetWordWrap(true)
  f.banner.skip = smallButton(f.banner, "New route without it", function(self) if self.r then G.skipPattern(self.r) end end, 140)
  f.banner.skip:SetPoint("BOTTOMRIGHT", -8, 8)
  f.banner.map = smallButton(f.banner, "Map", function(self)
    if self.c and self.c.vendor then ns.map.pin(self.c.vendor, { why = "Buy", what = self.c.name, source = (ns.profName(skillOf()) or "Crafting") .. " guide" }) end
    G.render()
  end, 44)
  f.banner.map:SetPoint("RIGHT", f.banner.skip, "LEFT", -6, 0)
  f.banner:Hide()
  -- the rank cap: red, on top
  f.capBanner = CreateFrame("Frame", nil, f)
  f.capBanner:SetHeight(48)
  f.capBanner.fill, f.capBanner.edge = U.RoundBox(f.capBanner, 6, { 0.32, 0.06, 0.06, 0.94 }, { 1, 0.35, 0.35, 0.95 })
  f.capBanner.text = UI.Text(f.capBanner, T.font, T.text)
  f.capBanner.text:SetPoint("TOPLEFT", 10, -8)
  f.capBanner.text:SetPoint("RIGHT", -10, 0)
  f.capBanner.text:SetJustifyH("LEFT")
  f.capBanner.text:SetWordWrap(true)
  f.capBanner.map = smallButton(f.capBanner, "Map", function(self)
    if self.npc then ns.map.pin(self.npc, { why = "Train", what = self.what, source = (ns.profName(skillOf()) or "Crafting") .. " guide" }) end
    G.render()
  end, 44)
  f.capBanner.map:SetPoint("BOTTOMRIGHT", -8, 8)
  f.capBanner:Hide()

  -- the current step card
  f.card = CreateFrame("Frame", nil, f)
  f.card:SetPoint("TOPLEFT", PAD, -80 - STEPBAR - 6)
  f.card:SetPoint("RIGHT", -PAD, 0)
  f.card:SetHeight(92)
  f.card.fill, f.card.edge = U.RoundBox(f.card, 6, T.card, T.divider)
  f.card.icon = f.card:CreateTexture(nil, "ARTWORK")
  f.card.icon:SetSize(30, 30)
  f.card.icon:SetPoint("TOPLEFT", 10, -10)
  f.card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  -- what the card is: the next thing to craft for a skill-up, from your last plan (top right, small)
  f.card.what = text(f.card, T.fontSmall + 1, T.muted)
  f.card.what:SetPoint("TOPRIGHT", -10, -11)
  f.card.what:SetJustifyH("RIGHT")
  f.card.name = text(f.card, T.font + 1, T.text)
  f.card.name:SetPoint("TOPLEFT", f.card.icon, "TOPRIGHT", 8, -2)
  f.card.name:SetPoint("RIGHT", -10, 0)  -- the name wins; the small note hides when they would overlap (render)
  -- the step bar above the card, full width: Previous step / Step n of m (and the way back) / Next step. Only the
  -- view changes: the route and its marks stay
  f.steps = CreateFrame("Frame", nil, f)
  f.steps:SetPoint("TOPLEFT", PAD, -78)
  f.steps:SetPoint("RIGHT", -PAD, 0)
  f.steps:SetHeight(STEPBAR)
  f.steps.eluiTheme = T
  f.card.prev = UI.Button(f.steps, "< Previous step", function() G.stepView(-1) end, 118)
  f.card.prev:SetPoint("LEFT", 0, 0)
  f.card.next = UI.Button(f.steps, "Next step >", function() G.stepView(1) end, 118)
  f.card.next:SetPoint("RIGHT", 0, 0)
  for _, b in ipairs({ f.card.prev, f.card.next }) do
    b:SetHeight(STEPBAR)
    b:SetMotionScriptsWhileDisabled(true)
    b.label:SetTextColor(rgba(T.text))
    local enter, leave = b:GetScript("OnEnter"), b:GetScript("OnLeave")
    b:SetScript("OnEnter", function(self)
      if self:IsEnabled() then enter(self) end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(self == f.card.prev and "Previous step" or "Next step", 1, 1, 1)
      GameTooltip:AddLine(self.tipBody, nil, nil, nil, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) leave(self); GameTooltip:Hide() end)
  end
  f.steps.where = text(f.steps, T.font, T.text)
  f.steps.where:SetJustifyH("CENTER")
  -- stepped away from where you are: the way back, beside "Step n of m"
  f.card.home = linkButton(f.steps, "Back to where you are", function() G.viewHome() end)
  f.card.home.tip = "Back to where you are"
  f.card.home.tipBody = "The card follows your skill again: the step you are on now."
  f.steps.here = text(f.steps, T.fontSmall + 1, T.muted)
  f.card.home:Hide()
  f.card.info = text(f.card, T.font, T.muted)
  f.card.info:SetPoint("TOPLEFT", f.card.name, "BOTTOMLEFT", 0, -4)
  f.card.info:SetPoint("RIGHT", -10, 0)
  f.card.bar = ns.widgets.SkillBar(f.card, W - 2 * PAD - 20, T, 6, true)
  f.card.bar:SetPoint("TOPLEFT", 10, -48)
  -- the step's buttons, right to left: the primary (Craft n, else what stops it: "Missing 3 Bolt of Silk Cloth"; the
  -- trip you are on isn't packed: Fill shopping list), Craft 1, and the book: show the recipe in the game's window.
  -- A button that can't act now stays hoverable, dimmed, and its tooltip says why
  f.card.go = UI.Button(f.card, "Craft", function(self)
    if G.curPacked == false then G.sendButton = self; G.send() return end
    if G.craftState and G.craftState.learn then G.learnClick(G.craftState.learn) return end
    if self.blocked then return end
    G.craft(G.craftWant or 1)
  end, 90, "accent")
  f.card.go:SetHeight(22)
  UI.Tooltip(f.card.go, function() return G.goTip() end, function() return G.goBody() end)
  -- "Learn it first" on a recipe from a pattern: the pattern's own tooltip (binds, where it is sold, the AH, the verdict)
  local goEnter = f.card.go:GetScript("OnEnter")
  f.card.go:SetScript("OnEnter", function(self)
    local rec = stepRecipe()
    local st = G.craftState
    if G.curPacked ~= false and st and st.key == "unknown" and rec and rec.item and rec.item ~= 0 and not rec.trained and not rec.auto then
      G.patternTooltip(self, G.patternCost(rec))
      return
    end
    if goEnter then goEnter(self) end
  end)
  f.card.one = UI.Button(f.card, "Craft 1", function(self)
    if self.blocked then return end
    G.craft(1)
  end, 58)
  f.card.one:SetHeight(22)
  U.SetFont(f.card.one.label, T.fontSmall + 1)
  UI.Tooltip(f.card.one, "Craft 1", function() return G.oneBody() end)
  f.card.show = UI.IconButton(f.card, "book", "Show recipe", function()
    local _, st = G.currentStep(); if st then G.select(st) end
  end, 22, "R")
  f.card.show.tipBody = "Selects this step's recipe in your profession window, and opens the window when it is closed."
  f.card.left = text(f.card, T.font, T.text)
  -- "New route from your skill now" asks here first: Replace / Keep
  f.card.replace = UI.Button(f.card, "Replace", function() G.newRoute(true) end, 70, "accent")
  f.card.replace:SetHeight(22)
  UI.Tooltip(f.card.replace, "Replace your route", "Works out a new route from your skill now, with today's prices and everything you own counted. Your current route stays under Earlier routes in the planner, with its done marks; Use again there brings it back.")
  f.card.keep = UI.Button(f.card, "Keep", function() G.newRoute(false) end, 56)
  f.card.keep:SetHeight(22)
  UI.Tooltip(f.card.keep, "Keep your route", "Nothing changes.")
  f.card.replace:Hide(); f.card.keep:Hide()
  -- while crafting: the cast under the step line (recipe icon, "3 of 9", this craft's time left, the batch's)
  f.card.cast = G.makeCastRow(f.card)
  G.placeCard(f.card, false)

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
  -- "12 more below": a chevron and the count in the accent colour, in a strip of its own under the list (no row under
  -- it, nothing see-through); a click scrolls a page down
  f.more = CreateFrame("Button", nil, f)
  f.more:SetHeight(MORE_H)
  f.more:SetPoint("TOPLEFT", f.list, "BOTTOMLEFT", 0, 0)
  f.more:SetPoint("RIGHT", f.list, "RIGHT", 0, 0)
  f.more:SetFrameLevel(f.list:GetFrameLevel() + 20)
  f.more.text = text(f.more, T.fontSmall + 1, ns.ACCENT)
  f.more.text:SetPoint("CENTER", 8, 0)
  f.more.icon = f.more:CreateTexture(nil, "ARTWORK")
  f.more.icon:SetSize(12, 12)
  f.more.icon:SetPoint("RIGHT", f.more.text, "LEFT", -4, 0)
  UI.SetIcon(f.more.icon, "chevron")
  f.more.icon:SetVertexColor(ns.ACCENT[1], ns.ACCENT[2], ns.ACCENT[3])
  f.more:SetScript("OnClick", function()
    G.offset = math.min(G.maxOff or 0, G.offset + math.max(1, (G.shown or 1) - 1))
    G.render()
  end)
  f.more:Hide()
  f.hint = text(f, T.fontSmall + 1, T.muted)
  f.hint:SetPoint("BOTTOMLEFT", PAD + 2, 34)
  f.hint:SetPoint("RIGHT", -PAD, 0)
  f.hint:SetText("Right-click a step: other recipe / show recipe")
  -- what is left to buy at the auction house, as a shopping list there (EverlookDB Auctions, else Auctionator)
  f.send = UI.Button(f, "Add to shopping list", function(self) G.sendButton = self; G.send() end, 146)
  f.send:SetHeight(20)
  U.SetFont(f.send.label, T.fontSmall + 1)
  f.send:SetPoint("BOTTOMRIGHT", -PAD, 8)
  UI.Tooltip(f.send, "Add to shopping list", "Puts what the route still needs from the auction house on a shopping list in EverlookDB Auctions (else Auctionator), with the amounts.")
  f.queue = UI.Button(f, "Queue next steps", function(self)
    local n = G.queueNext(3)
    ns.cheer({ button = self, ok = n > 0, icon = n > 0 and "check" or "map", title = n > 0 and ("Queued %d step%s"):format(n, n == 1 and "" or "s") or "Nothing queued",
      who = n > 0 and "In your crafting queue" or nil, place = n > 0 and "Craft next in your profession window crafts them, one click at a time." or "These steps are already in your crafting queue.",
      done = n > 0 and "Queued" or "Already queued", chime = n > 0 })
  end, 124)
  f.queue:SetHeight(20)
  U.SetFont(f.queue.label, T.fontSmall + 1)
  f.queue:SetPoint("BOTTOMRIGHT", f.send, "BOTTOMLEFT", -6, 0)
  UI.Tooltip(f.queue, "Queue next steps", "Puts this step and the next two in your crafting queue, with the crafts each still takes. Then Craft next in your profession window crafts them, one click at a time.")

  -- a new route from your skill now: asks in the card first (Replace / Keep); the old one stays under Earlier routes
  f.reset = UI.Button(f, "New route from your skill now", function() G.confirmNew = true; G.render() end, 170)
  f.reset:SetHeight(20)
  U.SetFont(f.reset.label, T.fontSmall + 1)
  f.reset:SetPoint("BOTTOMLEFT", PAD, 8)
  UI.Tooltip(f.reset, "New route from your skill now", "Works out a new route from your skill now to the same target, with today's prices and everything you own counted. Asks first. Your current route stays under Earlier routes in the planner.")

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

-- the step the card shows: the one you are on, or the one you stepped to with Back / Forward (the buttons then act on
-- that one)
function G.currentStep()
  local rt = route()
  if not rt then return nil end
  local skillNow = ns.plans.skillNow(rt.skill)
  local i, st = ns.plans.currentStep(rt, skillNow)
  local v = G.viewing(rt, i)
  if v then return v, rt.steps[v], rt, skillNow end
  return i, st, rt, skillNow
end

-- the step Back / Forward stepped to, when it isn't the one you are on (nil: the card follows your skill)
function G.viewing(rt, cur)
  local v = G.viewStep
  if not (v and rt and rt.steps[v]) or G.viewSkill ~= rt.skill or v == cur then return nil end
  return v
end

-- Back / Forward: one step through the route (only the view changes; the route and its marks stay). Landing on the
-- step you are on follows your skill again.
function G.stepView(delta)
  local rt = route()
  if not rt then return end
  local cur = ns.plans.currentStep(rt, ns.plans.skillNow(rt.skill))
  local from = G.viewing(rt, cur) or cur or (#rt.steps + 1)
  local to = math.max(1, math.min(#rt.steps, from + delta))
  G.viewStep, G.viewSkill = to ~= cur and to or nil, rt.skill
  G.render()
end

-- the step bar: "Step n of m" in the middle, beside it "You are here" or the way back; both buttons always there,
-- greyed out at the ends
function G.paintSteps(idx, total, away, cur)
  local f = G.frame
  local sb, card = f.steps, f.card
  local first, last = idx <= 1, idx >= total
  for _, x in ipairs({ { card.prev, not first, first and "This is the first step of the route." or "Shows the step before this one. Only the view changes: the route stays the same." },
      { card.next, not last, last and "This is the last step of the route." or "Shows the step after this one. Only the view changes: the route stays the same." } }) do
    local b, on = x[1], x[2]
    b:Show()
    b:SetEnabled(on)
    b.__enabled = on
    b:SetAlpha(on and 1 or 0.45)
    b.tipBody = x[3]
  end
  sb.where:SetText(("Step %d of %d"):format(idx, total))
  sb.where:ClearAllPoints()
  card.home:ClearAllPoints()
  sb.here:ClearAllPoints()
  local room = (sb:GetWidth() or (W - 2 * PAD)) - (card.prev:GetWidth() or 118) - (card.next:GetWidth() or 118) - 16
  card.home:SetText("Back to where you are")
  sb.here:SetText("You are here")
  local extra = away and card.home or sb.here
  local ew = away and (card.home:GetWidth() or 0) or math.ceil(textWidth(sb.here))
  -- the long wording while it fits, then "Back to step 1" (the step you are on), then "Back"
  for _, t in ipairs({ cur and ("Back to step %d"):format(cur) or nil, "Back" }) do
    if not (away and textWidth(sb.where) + 8 + ew > room) then break end
    card.home:SetText(t); ew = card.home:GetWidth() or 0
  end
  sb.where:SetPoint("CENTER", sb, "CENTER", -(ew + 8) / 2, 0)
  extra:SetPoint("LEFT", sb.where, "RIGHT", 8, 0)
  card.home:SetShown(away)
  sb.here:SetShown(not away)
end

function G.viewHome()
  G.viewStep = nil
  G.render()
end

-- select a step's recipe in the profession window; say what to craft either way
function G.select(st)
  local rt = route()
  if not rt then return end
  local rec = ns.plans.recipe(rt.skill, st.spell)
  local name = rec and rec.name or ("spell " .. st.spell)
  local left = ns.plans.craftsLeft(rt, st, ns.plans.skillNow(rt.skill))
  -- by its recipe ID (the window's own, for a faction twin); the window opens first when it is closed
  local ok = rec and ns.craftNow.showRecipe(rec)
  if not ok then ns.print(("craft %d x %s in your %s window."):format(left, name, ns.profName(rt.skill))) end
  return ok
end

-- The banner on top: the first pattern of the route that only a far vendor sells (binds on pickup), where and how far,
-- why the route kept it, Map and New route without it. -> its height with the gap under it (0: none)
-- The cap banner, red, above everything: "Your Alchemy is capped at 75/75 · crafting gives no skill now · Train
-- Journeyman at Lilyssia Nightbreeze, Stormwind City", with Map. Returns its height (0: not capped)
function G.paintCap(f, rt)
  local b = f.capBanner
  local c = ns.cap and ns.cap.info(rt.skill, rt.side)
  G.capNow = c and c.capped and c or nil
  if not G.capNow or (rt.to and c.max >= rt.to) then G.capNow = nil; b:Hide() return 0 end
  b.text:SetText(ns.cap.bannerText(c))
  b.map.npc = c.trainer
  b.map.what = c.rankName
  b.map:SetShown(c.trainer ~= nil)
  b:SetPoint("TOPLEFT", PAD, -70)
  b:SetPoint("RIGHT", -PAD, 0)
  local h = math.floor(8 + (b.text:GetStringHeight() or 14) + 6 + 18 + 8 + 0.5)
  b:SetHeight(h)
  b:Show()
  return h + 8
end

function G.paintBanner(f, rt, top)
  local b = f.banner
  local c = G.farOnly and G.farOnly[1]
  if not c then b:Hide() return 0 end
  local who = ns.DATA.npcs[c.vendor] and ns.DATA.npcs[c.vendor][1] or "?"
  local place = ns.sources.place(c.vendor) or "?"
  local from = c.home and c.home.name or "your city"
  b.text:SetText(("|cffffb040This route needs %s:|r binds on pickup, only sold by %s in %s (about %s from %s)."):format(
    c.name, who, place, c.minutes and (c.minutes .. " min") or "a long way", from))
  -- why it was kept
  local st
  for _, x in ipairs(rt.steps) do if x.spell == c.r.spell then st = x break end end
  local span = st and ("%d-%d"):format(st.from, st.to) or ""
  local why = not rt.patternCosts and "Kept: this route was planned before pattern costs and travel were counted."
    or rt.avoidFar and ("Kept: no other recipe you can learn gives points at %s."):format(span)
    or ("Kept: \"Avoid patterns that need a long trip\" was off; the trip counted as %s of your time."):format(ns.money(c.walkValue))
  if (#G.farOnly > 1) then why = why .. (" And %d more like it (Prep)."):format(#G.farOnly - 1) end
  b.why:SetText(why)
  b.skip.r = c.r
  b.map.c = c
  local on = ns.map.pinnedAny and ns.map.pinnedAny({ c.vendor })
  b.map:SetText(on and "Unpin" or "Map")
  b:SetPoint("TOPLEFT", PAD, -70 - (top or 0))
  b:SetPoint("RIGHT", -PAD, 0)
  local th = (b.text:GetStringHeight() or 14) + 4 + (b.why:GetStringHeight() or 12)
  local h = math.floor(8 + th + 6 + 18 + 8 + 0.5)
  b:SetHeight(h)
  b:Show()
  return h + 8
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
    f.recalc:Hide()
    f.cost:Hide()
    f.plan:Show()
    f.banner:Hide()
    f.capBanner:Hide()
    f:SetHeight(134)
    return
  end
  f.plan:Hide()
  local skillNow = ns.plans.skillNow(rt.skill)
  f.titleBar:SetTitle(ns.profName(rt.skill) .. " guide")
  local ci, cst = ns.plans.currentStep(rt, skillNow)
  -- a route for a profession this character hasn't learned (yet): said so, not "Skill ?"
  local planned = ""
  -- planned with vendor prices only: said until it is planned again with auction prices
  if rt.unchecked then planned = planned .. "  \194\183  |cffffb040not price-checked: scan the AH, then Recalculate|r" end
  f.recalc:Show()
  f.recalc:SetUsable(not ns.plans.busy())
  f.recalc:SetText(ns.plans.busy() and "Working..." or "Recalculate")
  f.sub:SetText(("%s %d  \194\183  %s%s"):format(skillNow and ("Skill " .. skillNow .. " /") or "Not learned yet, route to", rt.to,
    ci and ("step %d of %d"):format(ci, #rt.steps) or (rt.stall and "route stops at " .. rt.stall or "done!"), planned))
  f.bar:Set(skillNow or rt.from, 0, rt.to)

  G.curPacked = nil
  ns.stock.memo = {}
  local okRows, rows = pcall(G.rows, rt, skillNow)
  ns.stock.memo = nil
  if not okRows then error(rows, 0) end
  -- what the rest of the route costs at the prices you have now, after the rows worked out its shopping list
  f.cost:SetText(G.costText(rt, G.shop and G.shop.total))
  f.cost:Show()
  -- the banner: a pattern only a far vendor sells; everything under it moves down by its height
  local ch = G.paintCap(f, rt)
  local bh = ch + G.paintBanner(f, rt, ch)
  -- the current step, or the one Back / Forward stepped to
  local card = f.card
  local vi = G.viewing(rt, ci)
  local vst = vi and rt.steps[vi] or cst
  local function wide(fs) return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() end
  if vst or G.confirmNew then
    card:Show()
  else
    card:Hide()
  end
  f.steps:SetShown(vst ~= nil)
  f.steps:ClearAllPoints()
  f.steps:SetPoint("TOPLEFT", PAD, -78 - bh)
  f.steps:SetPoint("RIGHT", -PAD, 0)
  card:ClearAllPoints()
  card:SetPoint("TOPLEFT", PAD, (vst and (-80 - STEPBAR - 6) or -80) - bh)
  card:SetPoint("RIGHT", -PAD, 0)
  card.replace:SetShown(G.confirmNew or false)
  card.keep:SetShown(G.confirmNew or false)
  if vst then
    local rec = ns.plans.recipe(rt.skill, vst.spell)
    card.icon:SetTexture(ns.recipeIcon(rec))
    card.icon:Show()
    card.bar:Show()
    card.name:SetText(rec and rec.name or "?")
    -- the step bar: Previous / Step n of m / Next, greyed out at the ends
    local idx = vi or ci
    G.paintSteps(idx, #rt.steps, vi ~= nil, ci)
    local room = (card:GetWidth() or 0) - 10 - 30 - 8 - 10
    local used = math.min(wide(card.name), room - 20)
    if vi then
      -- stepped away: the way back is in the step bar (which step it is starts the line below)
      card.what:Hide()
    else
      -- it moves on by itself when your skill passes the step's end, or when you plan again
      card.what:ClearAllPoints()
      card.what:SetPoint("TOPRIGHT", -10, -11)
      local when = rt.at and date and date("%d %b", rt.at)
      card.what:SetText("Craft this next to level up  \194\183  " .. (when and ("from your plan of " .. (when:gsub("^0", ""))) or "from your plan"))
      card.what:Show()
      if used + 12 + wide(card.what) > room then
        card.what:SetText("next")
        card.what:SetShown(used + 12 + wide(card.what) <= room)
      end
    end
    local s = math.max(vst.from, skillNow or vst.from)
    local chance = rec and ns.planner.chance(rec, s) or 0
    local cname = rec and ns.colorAt(rec, s) or "gray"
    local passed = skillNow and skillNow >= vst.to
    local marked = vi and (EverlookCraftChar.done[rt.skill] or {})[vi]
    card.info:SetText((vi and ("|cffe8eaefstep %d of %d|r  \194\183  "):format(vi, #rt.steps) or "")
      .. ("%d\226\128\147%d  \194\183  %s%d%% skill-up now (%s)|r%s"):format(vst.from, vst.to, ns.widgets.colorCode(cname),
      math.floor(chance * 100 + 0.5), cname, (vst.need and "  \194\183  for later" or "")
      .. (rec and not rec.learnKnown and "  \194\183  learn ~" .. rec.learn or "")))
    card.bar:Set(s, vst.from, vst.to)
    local n, n90 = ns.plans.craftsLeft(rt, vst, skillNow)
    local made = G.made(rt, vst)
    -- the step line, left of the buttons: the long wording while it fits, then shorter ones (never under a button).
    -- Each figure says what it counts: made so far, crafts left in this step, the time they take in total
    local pre = made > 0 and ("|cffffffffMade %d|r, "):format(made) or ""
    local safe = n90 > n and settings().buffer
    local total = ns.plans.timeText(n * ns.plans.castTime(vst.spell))
    -- the prep isn't done: that comes first
    local prepLeft = G.prep and G.prep.left or 0
    if G.missing and not vi then
      pre = ("|cffffb040Missing: %s|r, "):format(G.missing.short) .. pre
    elseif prepLeft > 0 and not vi then pre = ("|cffffb040Prep first: %d thing%s to gather|r, "):format(prepLeft, prepLeft == 1 and "" or "s") .. pre end
    -- a step you stepped to: where it stands first
    if vi then
      pre = (passed and ("|cff62cf88Done: your skill is past %d|r, "):format(vst.to) or marked and "|cff8d94a3Marked done|r, "
        or vi > (ci or 0) and "|cff8d94a3Ahead|r, " or "|cff8d94a3Before yours|r, ") .. pre
    end
    G.paintCraft()
    local buttons = (card.go:GetWidth() or 0) + 4 + (card.show:GetWidth() or 0) + (card.one:IsShown() and (card.one:GetWidth() or 0) + 6 or 0)
    if passed then
      card.left:SetText(("|cff62cf88Done: your skill is past %d|r"):format(vst.to))
    else
      fitText(card.left, (card:GetWidth() or 0) - 10 - 8 - buttons - 8, {
        safe and (pre .. ("~%d crafts left (%s in total), buy for %d to be safe"):format(n, total, n90)) or nil,
        pre .. ("~%d crafts left (%s in total)"):format(n, total),
        pre .. ("~%d crafts left (%s)"):format(n, total),
        pre .. ("~%d crafts left"):format(n),
        pre .. ("~%d left"):format(n),
        G.missing and not vi and ("|cffffb040Missing: %s|r"):format(G.missing.short) or nil,
        prepLeft > 0 and not vi and ("|cffffb040Prep: %d to gather|r, ~%d crafts left"):format(prepLeft, n) or nil,
        prepLeft > 0 and not vi and ("|cffffb040Prep: %d to gather|r, ~%d left"):format(prepLeft, n) or nil,
        prepLeft > 0 and not vi and ("|cffffb040Prep first: %d to gather|r"):format(prepLeft) or nil,
      })
    end
    G.paintCast()
  elseif G.confirmNew then
    -- the route is done: the card only asks
    card.icon:Hide(); card.bar:Hide(); card.what:Hide()
    card.name:SetText("New route from your skill now")
    card.info:SetText("")
  end
  if G.confirmNew then
    -- "New route from your skill now" asks here first, in place of the step line and its buttons
    card.go:Hide(); card.one:Hide(); card.show:Hide(); card.cast:Hide()
    card.keep:ClearAllPoints(); card.keep:SetPoint("BOTTOMRIGHT", -8, 8)
    card.replace:ClearAllPoints(); card.replace:SetPoint("RIGHT", card.keep, "LEFT", -6, 0)
    card.left:ClearAllPoints()
    card.left:SetPoint("LEFT", card, "BOTTOMLEFT", 10, 19)
    card.left:SetPoint("RIGHT", card.replace, "LEFT", -8, 0)
    card:SetHeight(92)
    fitText(card.left, (card:GetWidth() or 0) - 10 - 8 - (card.replace:GetWidth() or 0) - 6 - (card.keep:GetWidth() or 0) - 8, {
      "|cffe8eaefReplace your route?|r Your current one stays under Earlier routes",
      "|cffe8eaefReplace your route?|r It stays under Earlier routes",
      "|cffe8eaefReplace your route?|r" })
    -- the line above says what happens to the one you have
    fitText(card.info, (card:GetWidth() or 0) - 10 - 30 - 8 - 10, { "Your current route stays under Earlier routes in the planner, with its marks.",
      "Your current route stays under Earlier routes, with its marks.", "Your current route stays under Earlier routes." })
  else
    card.go:Show(); card.show:Show()
  end

  local max = settings().guideRows or 18
  -- scrolled into a section, its heading stays on top (it takes a row, so the end is one row further)
  local maxOff = #rows - max
  if maxOff > 0 then maxOff = maxOff + 1 end
  G.offset = math.max(0, math.min(G.offset, maxOff))
  G.listBase = (card:IsShown() and -(182 + (vst and STEPBAR + 6 or 0)) or -80) - bh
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
  local below = #rows - (G.offset + shown)
  if below > 0 and (G.maxOff or 0) > 0 then
    f.more.text:SetText(("%d more below"):format(below))
    f.more:Show()
  else
    f.more:Hide()
  end
  G.listShown = shown
  G.placeList()
  local items = G.shop and ns.plans.auctionItems(G.shop) or {}
  f.send:SetShown(ns.craftList.shoppingTarget() ~= nil)
  -- the bottom bar: each button as wide as its label, so the three never overlap; the hint above in its shorter
  -- wording when the long one doesn't fit
  -- the long label while the three fit side by side, else "New route" (its tooltip says the rest)
  local roomBar = W - 2 * PAD - 12 - (f.send:IsShown() and (math.ceil(textWidth(f.send.label)) + 24) or 0) - (math.ceil(textWidth(f.queue.label)) + 24)
  f.reset:SetText("New route from your skill now")
  if math.ceil(textWidth(f.reset.label)) + 24 > roomBar then f.reset:SetText("New route") end
  for _, b in ipairs({ f.reset, f.queue, f.send }) do
    local w = math.ceil(textWidth(b.label)) + 24
    if math.abs((b:GetWidth() or 0) - w) >= 1 then b:SetWidth(w) end
  end
  fitText(f.hint, W - 2 * PAD - 4, { "Right-click a step: other recipe / show recipe",
    "Right-click: other recipe / show recipe", "Right-click: other recipe" })
  f.queue:ClearAllPoints()
  if f.send:IsShown() then f.queue:SetPoint("BOTTOMRIGHT", f.send, "BOTTOMLEFT", -6, 0) else f.queue:SetPoint("BOTTOMRIGHT", -PAD, 8) end
  f.queue:SetUsable(cst ~= nil)
  f.reset:SetShown(route() ~= nil)
  f.send:SetUsable(#items > 0)
end

-- The cost beside Recalculate: what the rest of the route still costs at the prices you have now (left: Pl.shopping's
-- total, less what you own), "48g left", in whole gold from 10g; "48g+ left" when something has no price yet. When prices
-- moved by G.COST_MOVE or more since the route was planned (Plans.priceCheck), "(+8%)" in yellow: Recalculate plans
-- again with them.
G.COST_MOVE = 0.02
function G.leftMoney(c)
  if c >= 100000 then return ns.money(math.floor(c / 10000 + 0.5) * 10000) end
  return ns.money(c)
end
function G.costText(rt, left)
  if not left then return "" end
  -- something without a price yet: at least this much, "49g+ left"
  local unpriced = G.shop and G.shop.unpriced or 0
  local s = G.leftMoney(left) .. (unpriced > 0 and "|cffffb040+|r" or "") .. " left"
  local _, _, share = ns.plans.priceCheck(rt)
  if share and math.abs(share) >= G.COST_MOVE then
    local pct = math.floor(share * 100 + (share > 0 and 0.5 or -0.5))
    s = s .. (" |cffffd100(%s%d%%)|r"):format(pct > 0 and "+" or "", pct)
  end
  return s
end
-- Recalculate: the same target from your skill now, with the prices you have now; the recipes you left out stay out.
-- When it is done, one line compares the two routes at today's prices: what the rest of the old one costs now against
-- the new one.
function G.recalculate(button)
  local skill = skillOf()
  local rt = skill and ns.plans.saved(skill)
  if not rt or ns.plans.busy() then return end
  local now = ns.plans.skillNow(skill)
  local before = ns.plans.shopping(rt, now).total
  G.viewStep, G.lastMark = nil, nil
  local job, err = ns.plans.calculateAsync(skill, rt.to, nil, { gate = true, onDone = function(new)
    if not new then return end
    local after = ns.plans.shopping(new, ns.plans.skillNow(skill)).total
    local saves = before - after
    local title = saves >= 100 and ("%s left, saves %s"):format(ns.money(after, true), ns.money(saves, true))
      or ("%s left to buy"):format(ns.money(after, true))
    ns.cheer({ button = G.frame and G.frame.recalc or button, ok = true, icon = "check", title = title,
      who = "Recalculated with the prices you have now",
      place = saves >= 100 and ("The old route would cost %s at these prices."):format(ns.money(before, true))
        or "The route you had is still the cheapest at these prices.",
      done = "Recalculated", chime = false })
  end })
  if not job then ns.print(err) end
  G.render()
end
-- "New route from your skill now", answered in the card: Replace works one out (the current route is kept under
-- Earlier routes, with its marks), Keep changes nothing
function G.newRoute(yes)
  G.confirmNew = nil
  if not yes then G.render() return end
  local skill = skillOf()
  G.viewStep, G.lastMark = nil, nil
  local job, err = ns.plans.startOver(skill, function(rt)
    if rt then ns.print("a new route from your skill now. Your earlier one is under Earlier routes in the planner.") end
  end)
  if not job then ns.print(err or "couldn't work out a new route") end
  G.render()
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
  G.forgetArrived = true -- "Everything from Isa has arrived" goes
  if ns.stock and ns.stock.readBags then ns.stock.readBags() end -- redraws through ns.onStock when it counted
  if G.renders == n then G.render() end
end

function G.toggle()
  local f = makeFrame()
  if f:IsShown() then f:Hide() else G.open() end
end

-- keep it live: skill-ups, bags, scans
-- One redraw for a burst of events: a craft fires the cast, the skill line, the skill list and the bags' change
-- (EverlookDB Inventory's own, after its read) within a moment of each other; they are drawn once, G.SOON after the
-- first, not once each. While a batch of crafts runs (Craft 9) the step card and its cast bar are painted on each
-- cast (cheap) and the whole guide is redrawn when the batch ends, or every G.BATCH_EVERY seconds of a long one.
G.SOON, G.BATCH_EVERY = 0.3, 6
local soonPending, soonFirst = false, nil
local function clock() return (GetTime and GetTime()) or 0 end
function G.soon()
  if not (G.frame and G.frame:IsShown()) then return end
  if not (C_Timer and C_Timer.After) then G.render() return end
  if soonPending then return end
  soonPending, soonFirst = true, soonFirst or clock()
  local function fire()
    local v = ns.craftNow and ns.craftNow.view and ns.craftNow.view()
    if v and not v.over and clock() - (soonFirst or 0) < G.BATCH_EVERY then C_Timer.After(0.5, fire) return end
    soonPending, soonFirst = false, nil
    if G.frame and G.frame:IsShown() then G.render() end
  end
  C_Timer.After(G.SOON, fire)
end
local function live() G.soon() end
-- A step is done only when your skill has passed its end: marks saved by older versions on a step your skill hasn't
-- passed are cleared at load (and when an earlier route comes back with its marks), with one line the first time.
function G.openEarlyMarks(skill)
  local n = 0
  if skill then n = ns.plans.openEarlyMarks(skill)
  else for s in pairs(EverlookCraftChar and EverlookCraftChar.done or {}) do n = n + ns.plans.openEarlyMarks(s) end end
  if n > 0 and not G.reopened then
    G.reopened = true
    ns.print("Steps you had marked done are open again")
  end
  return n
end
local prevSkills, prevStock, prevRoute = ns.onSkills, ns.onStock, ns.onRoute
ns.onSkills = function() G.openEarlyMarks() if prevSkills then prevSkills() end live() end
ns.onStock = function() if prevStock then prevStock() end live() end
ns.onRoute = function(skill)
  G.openEarlyMarks(skill)
  if prevRoute then prevRoute(skill) end
  G.skill = skill
  -- a different route: Back / Forward, the Undo line and the question start fresh
  G.viewStep, G.lastMark, G.confirmNew = nil, nil, nil
  live()
end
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
  if G.countCraft(spell) then G.soon() end
end)
ns.on("CHAT_MSG_SKILL", function()
  if not EverlookCraftDB then return end
  live()   -- claims the one redraw now; the skill list read below falls into it
  C_Timer.After(0.2, function() ns.scan.updateSkills(); live() end)
end)
-- a merchant opens or closes (the Buy buttons), a recipe is learned at a trainer (the Learn rows tick)
for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "LEARNED_SPELL_IN_SKILL_LINE", "NEW_RECIPE_LEARNED", "LEARNED_SPELL_IN_TAB",
  "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "TRAINER_UPDATE", "TRAINER_CLOSED" }) do
  ns.on(e, function() if C_Timer and C_Timer.After then C_Timer.After(0.5, live) else live() end end)
end
-- a recipe learned (at a trainer, from a pattern): "You have learned how to create a new item: Elixir of Lesser
-- Fortitude." The profession window isn't open to list it, so it is marked known here and the guide redrawn
function G.learnedLine(msg)
  msg = plain(msg)
  if type(msg) ~= "string" then return nil end
  local name
  for _, g in ipairs({ "ERR_LEARN_RECIPE_S", "ERR_LEARN_SPELL_S" }) do
    local f = rawget(_G, g)
    if type(f) == "string" then
      local pat = "^" .. f:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
      name = msg:match(pat)
      if name then break end
    end
  end
  name = name or msg:match("^You have learned how to create a new item: (.+)%.$") or msg:match("^You have learned a new spell: (.+)%.$")
  if not name then return nil end
  name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h%[?(.-)%]?|h", "%1")
  local hit
  for skill in pairs(ns.DATA.profs) do
    local rec = ns.scan.mine(skill)
    if rec then
      for _, r in ipairs(ns.recipes(skill) or {}) do
        if r.name == name then
          rec.known = rec.known or {}
          rec.known[r.spell] = true
          hit = r
        end
      end
    end
  end
  if hit then live() end
  return hit
end
ns.on("CHAT_MSG_SYSTEM", function(_, msg) G.learnedLine(msg) end)

-- an item name the game had not loaded yet arrives: redraw once things settle (a list asks for many at once)
local namesPending = false
ns.on("GET_ITEM_INFO_RECEIVED", function()
  if namesPending or not (G.frame and G.frame:IsShown()) then return end
  namesPending = true
  C_Timer.After(0.5, function()
    namesPending = false
    if G.frame and G.frame:IsShown() then G.render() end
  end)
end)
