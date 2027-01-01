-- Trips: the rest of a route cut into legs you can do in one go, so you don't run mailbox, vendor, trainer and back
-- for every step. Each trip says what to bring (from your bags, bank, mail and alts, the rest to buy), what to learn
-- and from whom, what to craft, and what to sell or bank after. A trip is one load: it ends where it has to:
--   * the bags: what it carries (materials, and the products you keep) must fit your free slots, less SPARE. What
--     the route makes along the way (bolts) shrinks it: 4 Silk Cloth are 1 bolt; a product no later step uses is sold
--     after its step;
--   * the trainer: every recipe and rank of a trip comes from one trainer, so a trip ends before a step whose recipe
--     or rank that trainer doesn't teach (Artisan only in Dustwallow Marsh for the Alliance). A rank's trainers
--     teach the recipes from its skill up (DATA.ranks), so Georgio Bolero in Stormwind teaches Expert and all below.
-- Within a trip you go back to that same trainer when a recipe can first be learned (learn "at 115"): a walk across
-- town, not a run to the bank. Everything learnable at the trip's start is learned at once ("now").
-- Pure Lua: everything from the game comes in through ctx, so the tests run it offline.
local _, ns = ...
ns = ns or {}

local T = {}
ns.trips = T

T.SPARE = 2        -- bag slots a trip leaves free (loot, the mail you pick up)
T.DEFAULT_FREE = 64 -- free slots when the game can't tell: four 16-slot bags
T.MIN_ROOM = 16     -- bags fuller than this: trips are planned for this much room, and the guide asks you to make it
local EPS = 1e-9

-- the bag slots a set of items takes: { [id] = n } -> slots
local function slots(inv, stack)
  local n = 0
  for id, c in pairs(inv) do
    if c > EPS then n = n + math.ceil(c / stack(id) - 1e-6) end
  end
  return n
end
T.slots = slots

-- The skill a recipe reaches from s after `crafts` crafts on average (and the crafts that takes), at most to `to`.
local function reach(r, s, crafts, to, chance)
  local used = 0
  while s < to do
    local p = chance(r, s)
    if p <= 0 then p = 1 end
    if used + 1 / p > crafts + 1e-6 then break end
    used, s = used + 1 / p, s + 1
  end
  return s, used
end

-- the highest rank whose trainers teach recipes learned at `learn` (ranks[step] = { cap, skill to train it, ..., { trainers } })
local function rankFor(ranks, learn)
  local best
  for step, rk in pairs(ranks or {}) do
    if rk[2] <= learn and #(rk[5] or {}) > 0 and (not best or step > best) then best = step end
  end
  return best
end
T.rankFor = rankFor

--[[ T.build(rt, ctx) -> trips
ctx = {
  skillNow           your skill (nil: not learned yet)
  free               bag slots a trip can fill (free now, plus what the route's own items in your bags take)
  stack(id)          items per bag slot
  recipe(spell)      the recipe of a step
  knows(spell)       true when you know it
  matsOf(r)          its reagents
  makerOf(id)        the recipe that makes an intermediate (nil: bought)
  have(id)           { bags, bank, mail, byChar = { { name, n } } } (St.have); counted off trip by trip
  crafts(st, s)      crafts left in a step from skill s
  done(i)            true for a step you marked done
  chance(r, s)       the skill-up chance
  ranks, side        DATA.ranks[skill], "a" / "h"
  usable(npc)        true when your side can use that trainer
  nearest(ids)       the nearest of some NPCs (id)
  laterUse(id, i)    true when a step after step i uses item id
  noAlts             true: don't fetch from other characters
}
a trip = { n, from, to, steps = { { i, st, r, n, from, to, part, parts } }, bring = { { id, n, bags, bank, mail, alts =
  { { c, n } }, buy } }, make = { { id, n, r } } (made before you go: from materials in `bring`), learn = { r },
  patterns = { r }, ranks = { tr }, trainer (npc id), trainers = { ids }, sell = { { id, n } }, keep = { { id, n } },
  slots (the most it carries), why = "bags" | "trainer" | nil (the end of the route) }
  learn, patterns and ranks entries have .at: the skill to learn them at (the trip's start: now)
]]
function T.build(rt, ctx)
  local trips = {}
  if not rt or not rt.steps then return trips end
  local stack, chance = ctx.stack, ctx.chance
  local room = math.max(T.MIN_ROOM, (ctx.free or T.DEFAULT_FREE) - T.SPARE)
  -- the steps still ahead, as chunks: { i, st, r, n, from, to }
  local ahead = {}
  for i, st in ipairs(rt.steps) do
    local passed = ctx.skillNow and ctx.skillNow >= st.to
    local r = ctx.recipe(st.spell)
    if r and not passed and not (ctx.done and ctx.done(i)) then
      local s = math.max(st.from, ctx.skillNow or st.from)
      ahead[#ahead + 1] = { i = i, st = st, r = r, n = ctx.crafts(st, s), from = s, to = st.to }
    end
  end
  -- what you own, counted off as trips use it: id -> { bags, bank, mail, alts = { { c, n } } }
  local ledger = {}
  local function own(id)
    if not ledger[id] then
      local h = ctx.have(id)
      local alts = {}
      if not ctx.noAlts then for _, c in ipairs(h.byChar or {}) do alts[#alts + 1] = { c = c, n = c.n } end end
      ledger[id] = { bags = h.bags or 0, bank = h.bank or 0, mail = h.mail or 0, alts = alts }
    end
    return ledger[id]
  end
  local function ownTotal(id)
    local o = own(id)
    local n = o.bags + o.bank + o.mail
    for _, a in ipairs(o.alts) do n = n + a.n end
    return n
  end
  local learned, ranked = {}, {}
  -- a trip's load: what to carry and make first, and the most bag slots it takes. chunks in order.
  local function load(chunks)
    local carry, make, made = {}, {}, {}
    local free = {} -- what you own, used by this trip only (a peek, not counted off)
    local function avail(id)
      if free[id] == nil then free[id] = ownTotal(id) end
      return free[id]
    end
    local function want(id, n)
      local use = math.min(n, avail(id))
      free[id] = free[id] - use
      return n - use, use
    end
    local raw = {} -- id -> n to bring (owned or bought), the materials of what is made first included
    for _, c in ipairs(chunks) do
      for _, m in ipairs(ctx.matsOf(c.r)) do
        local n = c.n * m[2]
        local use = math.min(n, made[m[1]] or 0)
        if use > 0 then made[m[1]] = made[m[1]] - use end
        n = n - use
        if n > 0 then
          carry[m[1]] = (carry[m[1]] or 0) + n
          local maker = ctx.makerOf(m[1])
          local short = maker and want(m[1], n) or 0
          raw[m[1]] = (raw[m[1]] or 0) + (n - short)
          if short > 0 then
            -- an intermediate you don't have: made before you go (bolts take a quarter of the cloth's room)
            local y = maker.yield or 1
            local crafts = math.ceil(short / y - 1e-6)
            make[m[1]] = make[m[1]] or { id = m[1], n = 0, crafts = 0, r = maker }
            make[m[1]].n, make[m[1]].crafts = make[m[1]].n + crafts * y, make[m[1]].crafts + crafts
            for _, mm in ipairs(ctx.matsOf(maker)) do
              want(mm[1], crafts * mm[2])
              raw[mm[1]] = (raw[mm[1]] or 0) + crafts * mm[2]
            end
          end
        end
      end
      if c.r.creates and c.r.creates ~= 0 then made[c.r.creates] = (made[c.r.creates] or 0) + c.n * (c.r.yield or 1) end
    end
    -- the bags through the trip: what is carried, less what each step uses, plus what it makes; a product no later
    -- step uses is sold after its step, one a later step uses is kept
    local inv = {}
    for id, n in pairs(carry) do inv[id] = n end
    local peak = slots(inv, stack)
    local sell, keep = {}, {}
    for k, c in ipairs(chunks) do
      for _, m in ipairs(ctx.matsOf(c.r)) do inv[m[1]] = math.max(0, (inv[m[1]] or 0) - c.n * m[2]) end
      local id = c.r.creates
      if id and id ~= 0 then inv[id] = (inv[id] or 0) + c.n * (c.r.yield or 1) end
      peak = math.max(peak, slots(inv, stack))
      if id and id ~= 0 then
        local usedLater = ctx.laterUse and ctx.laterUse(id, c.i)
        for j = k + 1, #chunks do
          for _, m in ipairs(ctx.matsOf(chunks[j].r)) do if m[1] == id then usedLater = true end end
        end
        if not usedLater then
          local n = inv[id]
          inv[id] = 0
          local x
          for _, y in ipairs(sell) do if y.id == id then x = y end end
          if x then x.n = x.n + n else sell[#sell + 1] = { id = id, n = n } end
        end
      end
    end
    -- what is left that a later trip uses: bank it (or keep it, if it fits)
    for id, n in pairs(inv) do
      if n >= 1 - 1e-6 and ctx.laterUse and ctx.laterUse(id, chunks[#chunks].i) then keep[#keep + 1] = { id = id, n = math.floor(n + 1e-6) } end
    end
    table.sort(keep, function(x, y) return x.id < y.id end)
    local makeList = {}
    for _, m in pairs(make) do makeList[#makeList + 1] = m end
    table.sort(makeList, function(x, y) return x.id < y.id end)
    return peak, raw, makeList, sell, keep
  end

  local trip
  local function close(why)
    if not trip or #trip.steps == 0 then return end
    trip.why = why
    local peak, raw, make, sell, keep = load(trip.steps)
    trip.slots, trip.make, trip.sell, trip.keep = peak, make, sell, keep
    -- bring: from your bags, the bank, the mail, your alts, the rest bought; counted off for the next trips
    trip.bring = {}
    local ids = {}
    for id in pairs(raw) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local n = math.ceil(raw[id] - 1e-6)
      if n > 0 then
        local o = own(id)
        local b = { id = id, n = n, alts = {} }
        local left = n
        local function from(field)
          local k = math.min(left, o[field]); o[field] = o[field] - k; left = left - k; return k
        end
        b.bags, b.bank, b.mail = from("bags"), from("bank"), from("mail")
        for _, a in ipairs(o.alts) do
          if left <= 0 then break end
          local k = math.min(left, a.n)
          if k > 0 then a.n, left = a.n - k, left - k; b.alts[#b.alts + 1] = { c = a.c, n = k } end
        end
        b.buy = left
        trip.bring[#trip.bring + 1] = b
      end
    end
    -- the trainer: the nearest of those who teach all of the trip's recipes and ranks
    if trip.allowed then
      local ids2 = {}
      for _, id in ipairs(trip.allowed) do ids2[#ids2 + 1] = id end
      trip.trainers = ids2
      trip.trainer = ctx.nearest and ctx.nearest(ids2) or ids2[1]
    end
    -- what it banks for later is there for the next trips
    for _, x in ipairs(keep) do local o = own(x.id); o.bank = o.bank + x.n end
    trips[#trips + 1] = trip
    trip = nil
  end
  local function open(from)
    trip = { n = #trips + 1, from = from, to = from, steps = {}, learn = {}, patterns = {}, ranks = {} }
  end
  local trainings = rt.trainings or {}
  local partsOf = {} -- step index -> how many chunks it has so far
  local k = 1
  while k <= #ahead do
    local c = ahead[k]
    if not trip then open(c.from) end
    local r = c.r
    -- what this step needs from a trainer, and whether it can be had at the trip's start
    local new = not learned[r.spell] and not ctx.knows(r.spell) and not r.auto
    local teach = new and (r.trained or (r.item or 0) == 0)
    local pattern = new and not teach
    local rank
    for _, tr in ipairs(trainings) do
      if not ranked[tr] and c.from >= tr.cap and not (ctx.maxSkill and ctx.maxSkill > tr.cap) then rank = tr end
    end
    -- the trainers who teach it all: this step's recipe and rank with the trip's
    local allowed = trip.allowed
    local function only(list)
      local mine = {}
      for _, id in ipairs(list or {}) do if not ctx.usable or ctx.usable(id) then mine[#mine + 1] = id end end
      if not allowed then allowed = mine return end
      local keep2, set = {}, {}
      for _, id in ipairs(mine) do set[id] = true end
      for _, id in ipairs(allowed) do if set[id] then keep2[#keep2 + 1] = id end end
      allowed = keep2
    end
    if teach and ctx.ranks then
      local k2 = rankFor(ctx.ranks, r.learn)
      if k2 then only(ctx.ranks[k2][5]) end
    end
    if rank and ctx.ranks and ctx.ranks[rank.step] and #(ctx.ranks[rank.step][5] or {}) > 0 then only(ctx.ranks[rank.step][5]) end
    local cut
    if #trip.steps > 0 and allowed and #allowed == 0 then cut = "trainer" end
    local chunk = { i = c.i, st = c.st, r = r, n = c.n, from = c.from, to = c.to }
    if not cut then
      local cand = { unpack(trip.steps) }
      cand[#cand + 1] = chunk
      if load(cand) > room then
        if #trip.steps > 0 then
          cut = "bags"
        else
          -- one step alone is more than the bags hold: as many crafts as fit, the rest in the next trip
          local lo, hi = 1, c.n
          while lo < hi do
            local mid = math.floor((lo + hi + 1) / 2)
            chunk.n = mid
            if load({ chunk }) <= room then lo = mid else hi = mid - 1 end
          end
          local s2, used = reach(r, c.from, lo, c.to, chance)
          if s2 <= c.from then s2, used = c.from + 1, lo end
          if s2 >= c.to then chunk.n, chunk.to = c.n, c.to
          else chunk.n, chunk.to = math.max(1, math.ceil(used - 1e-6)), s2 end
        end
      end
    end
    if cut then
      close(cut)
    else
      trip.allowed = allowed
      -- learned as soon as it can be: now, at the trip's start, or when the skill reaches it
      if teach then learned[r.spell] = true; trip.learn[#trip.learn + 1] = { r = r, at = math.max(trip.from, r.learn) } end
      if pattern then learned[r.spell] = true; trip.patterns[#trip.patterns + 1] = { r = r, at = math.max(trip.from, r.learn) } end
      if rank then ranked[rank] = true; trip.ranks[#trip.ranks + 1] = { tr = rank, at = math.max(trip.from, rank.at) } end
      partsOf[c.i] = (partsOf[c.i] or 0) + 1
      chunk.part = partsOf[c.i]
      trip.steps[#trip.steps + 1] = chunk
      trip.to = chunk.to
      if chunk.to < c.to then
        -- the rest of a split step starts the next trip: the bags are full
        c.from, c.n = chunk.to, math.max(1, c.n - chunk.n)
        close("bags")
      else
        k = k + 1
      end
    end
  end
  close(nil)
  for _, t in ipairs(trips) do
    for _, c in ipairs(t.steps) do
      c.parts = partsOf[c.i]
      if c.parts == 1 then c.part, c.parts = nil, nil end
    end
  end
  return trips
end

-- "Trip 3: 125-150, bring 160 Silk Cloth, 30 Fine Thread +2 more; train Bolt of Mageweave at Georgio Bolero"
-- The prep before the trips, for the whole route: everything the trips bring that is on your other characters (mail
-- it over) or at the auction house (buy it now; it waits in the mailbox), and the intermediates whose skill-ups are
-- already gone at your skill (make them now: a bolt takes a quarter of the cloth's room). Vendor goods are bought on
-- each trip, at the vendor where you are; intermediates that still give points are made on their trip.
-- how(id): "vendor" | "ah" | nil. -> { mail = { { c, items = { { id, n } }, n } }, buy = { { id, n } }, make = { { id, n, crafts, r } }, left }
function T.prep(trips, skillNow, how)
  local byAlt, alts, buy, make = {}, {}, {}, {}
  local buyBy, makeBy = {}, {}
  for _, t in ipairs(trips) do
    for _, b in ipairs(t.bring or {}) do
      for _, a in ipairs(b.alts or {}) do
        -- one entry per character: St.have hands out a new table per item, so by name (and account), not by table
        local key = tostring(a.c.name) .. "\1" .. tostring(a.c.account or "") .. (a.c.other and "\1o" or "")
        if not byAlt[key] then byAlt[key] = { c = a.c, items = {}, n = 0, by = {} }; alts[#alts + 1] = byAlt[key] end
        local x = byAlt[key]
        if x.by[b.id] then x.by[b.id].n = x.by[b.id].n + a.n
        else x.by[b.id] = { id = b.id, n = a.n }; x.items[#x.items + 1] = x.by[b.id] end
        x.n = x.n + a.n
      end
      if (b.buy or 0) > 0 and how(b.id) ~= "vendor" then
        if buyBy[b.id] then buyBy[b.id].n = buyBy[b.id].n + b.buy
        else buyBy[b.id] = { id = b.id, n = b.buy }; buy[#buy + 1] = buyBy[b.id] end
      end
    end
    for _, m in ipairs(t.make or {}) do
      if skillNow and m.r.gray and skillNow >= m.r.gray then
        if makeBy[m.id] then makeBy[m.id].n, makeBy[m.id].crafts = makeBy[m.id].n + m.n, makeBy[m.id].crafts + m.crafts
        else makeBy[m.id] = { id = m.id, n = m.n, crafts = m.crafts, r = m.r }; make[#make + 1] = makeBy[m.id] end
      end
    end
  end
  table.sort(alts, function(x, y) return x.n > y.n end)
  for _, a in ipairs(alts) do a.by = nil; table.sort(a.items, function(x, y) return x.n > y.n end) end
  table.sort(buy, function(x, y) return x.id < y.id end)
  table.sort(make, function(x, y) return x.id < y.id end)
  return { mail = alts, buy = buy, make = make, left = #alts + #buy + #make }
end

-- items: how many materials to name (default 2, the rest counted)
function T.summary(t, nameOf, npcName, rankName, items)
  items = items or 2
  local parts = {}
  local bring = {}
  local list = {}
  for _, b in ipairs(t.bring or {}) do list[#list + 1] = b end
  table.sort(list, function(x, y) return x.n > y.n end)
  for k, b in ipairs(list) do
    if k > items then bring[#bring + 1] = "+" .. (#list - items) .. (items > 0 and " more" or " items"); break end
    bring[#bring + 1] = ("%d %s"):format(b.n, nameOf(b.id))
  end
  parts[1] = ("Trip %d: %d\226\128\147%d"):format(t.n, t.from, t.to)
  if #bring > 0 then parts[#parts + 1] = "bring " .. table.concat(bring, ", ") end
  local learn = {}
  for _, x in ipairs(t.ranks or {}) do learn[#learn + 1] = rankName and rankName(x.tr) or ("rank " .. x.tr.step) end
  for _, x in ipairs(t.learn or {}) do learn[#learn + 1] = x.r.name end
  if #learn > 0 then
    local at = t.trainer and npcName and npcName(t.trainer)
    parts[#parts + 1] = "train " .. table.concat(learn, ", ", 1, math.min(#learn, 3)) .. (#learn > 3 and (" +" .. (#learn - 3)) or "") .. (at and (" at " .. at) or "")
  end
  return parts[1] .. (#parts > 1 and (", " .. table.concat(parts, "; ", 2)) or "")
end

return T
