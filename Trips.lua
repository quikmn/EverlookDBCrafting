-- Trips: the rest of a route cut into legs you can do in one go, so you don't run mailbox, vendor, trainer and back
-- for every step. Each trip says what to bring (from your bags, bank, mail and alts, the rest to buy), what to learn
-- and from whom, what to craft, and what to sell or bank after. A trip ends only at the trainer:
--   * the bags never cut a trip. Its slots are what it carries at the fullest point (materials, and the products a
--     later step uses; what the route makes along the way shrinks it: 4 Silk Cloth are 1 bolt) plus the room kept
--     for what a step makes and the trip clears out after it (sold, or mailed to an enchanter). More than your free
--     slots less SPARE: trip.over, and the guide says how to make room;
--   * the trainer: every recipe and rank of a trip comes from one trainer, so a trip ends before a step whose recipe
--     or rank that trainer doesn't teach (Artisan only in Dustwallow Marsh for the Alliance), or who doesn't serve
--     you yet: a trainer serves from the learn skill of the highest rank it trains (T.trainerMin: Timothy
--     Worthington, Artisan, from 200; Georgio Bolero, Expert, from 125). So a route from 152 learns its 160 and 190
--     recipes from Georgio Bolero in Stormwind, and the trip to Timothy starts at 200.
-- Within a trip you go back to that same trainer when a recipe can first be learned (learn "at 115"): a walk across
-- town, not a run to the bank. Everything learnable at the trip's start is learned at once ("now").
-- Pure Lua: everything from the game comes in through ctx, so the tests run it offline.
local _, ns = ...
ns = ns or {}

local T = {}
ns.trips = T

T.SPARE = 2        -- bag slots a trip leaves free (loot, the mail you pick up)
T.DEFAULT_FREE = 64 -- free slots when the game can't tell: four 16-slot bags
T.MIN_ROOM = 16     -- bags fuller than this: the guide asks you to make room
T.OUT_CAP = 12      -- free slots a trip keeps at most for what it makes before a clear-out (one mail holds 12)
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

-- The skill a trainer serves you from: the learn skill of the highest rank it trains. An Artisan trainer (Timothy
-- Worthington) turns away anyone below Artisan's 200 ("come back when you have learned more of the essentials"), an
-- Expert one (Georgio Bolero) anyone below 125; classic-db's trainer gossip says the same (skill conditions 200 and
-- 125 on their menus). It does not teach the ranks below to everyone.
function T.trainerMin(ranks, id)
  local min = 1
  for _, rk in pairs(ranks or {}) do
    for _, x in ipairs(rk[5] or {}) do if x == id and (rk[2] or 1) > min then min = rk[2] end end
  end
  return min
end

-- the trainers of `list` who serve you at skill `at` (all of them when none would: better a trainer than none)
function T.serving(ranks, list, at)
  local out = {}
  for _, id in ipairs(list or {}) do if T.trainerMin(ranks, id) <= (at or 0) then out[#out + 1] = id end end
  if #out == 0 then return list end
  return out
end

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
  makeLater = { { id, n, crafts, r, before (the step that needs it), at (the skill it can be made at), learn (true: not
  known yet, learn it first) } } (made on the trip: the recipe isn't known or the skill too low at its start),
  patterns = { r }, ranks = { tr }, trainer (npc id), trainers = { ids }, sell = { { id, n } }, keep = { { id, n } },
  slots (the most it carries: matSlots + outRoom), matSlots (materials and kept products at the fullest point),
  outRoom (free slots kept for what a step makes before it is cleared out), outs = { { i, id, n, slots, every (clear
  out every so many crafts; nil: after the step) } }, room (your free slots less SPARE), over (slots short; nil: it
  fits), why = "trainer" | nil (the end of the route) }
  learn, patterns and ranks entries have .at: the skill to learn them at (the trip's start: now), and .i: the step
  that needs them
]]
function T.build(rt, ctx)
  local trips = {}
  if not rt or not rt.steps then return trips end
  local stack = ctx.stack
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
  local before = {} -- recipes learned on earlier trips: known at the start of this one
  -- an intermediate's recipe you can use at skill s with what you know then (before the trip: nothing it learns)
  local function canMake(r, s, set)
    if not r or (r.learn or 0) > (s or 0) then return false end
    return r.auto or (ctx.knows and ctx.knows(r.spell)) or (set and set[r.spell]) or false
  end
  -- a trip's load: what to carry and make first, and the most bag slots it takes. chunks in order.
  local function load(chunks)
    local carry, make, made, later = {}, {}, {}, {}
    local start = chunks[1] and chunks[1].from or 0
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
          -- made before you go only with a recipe you know and the skill for it now; else made on the trip once it is
          -- learned (carry its material), or bought when the step needs it before then
          local when = "now"
          if short > 0 and not canMake(maker, start, before) then
            when = (maker.learn or 0) <= c.from and "later" or "buy"
          end
          if short > 0 and when == "buy" then
            raw[m[1]] = (raw[m[1]] or 0) + short
            short = 0
          end
          if short > 0 then
            -- an intermediate you don't have: made before you go (bolts take a quarter of the cloth's room)
            local y = maker.yield or 1
            local crafts = math.ceil(short / y - 1e-6)
            local into = when == "now" and make or later
            into[m[1]] = into[m[1]] or { id = m[1], n = 0, crafts = 0, r = maker, before = c.i, at = math.max(start, maker.learn or 0),
              learn = not (maker.auto or (ctx.knows and ctx.knows(maker.spell)) or before[maker.spell]) or nil }
            into[m[1]].n, into[m[1]].crafts = into[m[1]].n + crafts * y, into[m[1]].crafts + crafts
            for _, mm in ipairs(ctx.matsOf(maker)) do
              want(mm[1], crafts * mm[2])
              raw[mm[1]] = (raw[mm[1]] or 0) + crafts * mm[2]
              -- made on the way: until then the bags hold its material, not the product
              if when == "later" then carry[mm[1]] = (carry[mm[1]] or 0) + crafts * mm[2] end
            end
            if when == "later" then carry[m[1]] = carry[m[1]] - short end
          end
        end
      end
      if c.r.creates and c.r.creates ~= 0 then made[c.r.creates] = (made[c.r.creates] or 0) + c.n * (c.r.yield or 1) end
    end
    -- the bags through the trip: what is carried, less what each step uses, plus what it makes. A product a later
    -- step uses is kept (it counts as material); one no later step uses is cleared out after its step (sold, or
    -- mailed to an enchanter): the trip keeps free room for the largest such batch, at most OUT_CAP slots (a bigger
    -- batch is cleared every so many crafts, next to a vendor or at a mailbox)
    local inv = {}
    for id, n in pairs(carry) do inv[id] = n end
    local peak = slots(inv, stack)
    local sell, keep, outs = {}, {}, {}
    local outPeak = 0
    for k, c in ipairs(chunks) do
      -- what is made on the way before this step: its material becomes the product (the peak is checked before)
      for _, m in pairs(later) do
        if m.before == c.i then
          for _, mm in ipairs(ctx.matsOf(m.r)) do inv[mm[1]] = math.max(0, (inv[mm[1]] or 0) - m.crafts * mm[2]) end
          inv[m.id] = (inv[m.id] or 0) + m.n
        end
      end
      for _, m in ipairs(ctx.matsOf(c.r)) do inv[m[1]] = math.max(0, (inv[m[1]] or 0) - c.n * m[2]) end
      local id = c.r.creates
      local usedLater = false
      if id and id ~= 0 then
        usedLater = ctx.laterUse and ctx.laterUse(id, c.i) or false
        for j = k + 1, #chunks do
          for _, m in ipairs(ctx.matsOf(chunks[j].r)) do if m[1] == id then usedLater = true end end
        end
        if usedLater then inv[id] = (inv[id] or 0) + c.n * (c.r.yield or 1) end
      end
      peak = math.max(peak, slots(inv, stack))
      if id and id ~= 0 and not usedLater then
        local n = c.n * (c.r.yield or 1)
        local sl = slots({ [id] = n }, stack)
        outPeak = math.max(outPeak, sl)
        outs[#outs + 1] = { i = c.i, id = id, n = n, slots = sl, yield = c.r.yield or 1, stack = stack(id) }
        local x
        for _, y in ipairs(sell) do if y.id == id then x = y end end
        if x then x.n = x.n + n else sell[#sell + 1] = { id = id, n = n } end
      end
    end
    local outRoom = math.min(outPeak, T.OUT_CAP)
    for _, o in ipairs(outs) do
      -- more than the room kept for it: cleared every so many crafts
      if o.slots > outRoom and outRoom > 0 then o.every = math.max(1, math.floor(outRoom * o.stack / o.yield + 1e-6)) end
    end
    -- what is left that a later trip uses: bank it (or keep it, if it fits)
    for id, n in pairs(inv) do
      if n >= 1 - 1e-6 and ctx.laterUse and ctx.laterUse(id, chunks[#chunks].i) then keep[#keep + 1] = { id = id, n = math.floor(n + 1e-6) } end
    end
    table.sort(keep, function(x, y) return x.id < y.id end)
    local makeList, laterList = {}, {}
    for _, m in pairs(make) do makeList[#makeList + 1] = m end
    table.sort(makeList, function(x, y) return x.id < y.id end)
    for _, m in pairs(later) do laterList[#laterList + 1] = m end
    table.sort(laterList, function(x, y) return x.id < y.id end)
    return peak + outRoom, raw, makeList, sell, keep, laterList, { mat = peak, out = outRoom, outs = outs }
  end

  local trip
  local function close(why)
    if not trip or #trip.steps == 0 then return end
    trip.why = why
    local peak, raw, make, sell, keep, later, at = load(trip.steps)
    -- what else the trip brings (the items the quests before the Discolored potions ask for): ctx.extra(steps)
    local extra = ctx.extra and ctx.extra(trip.steps)
    for id, n in pairs(extra or {}) do raw[id] = (raw[id] or 0) + n end
    trip.slots, trip.make, trip.sell, trip.keep, trip.makeLater = peak, make, sell, keep, later
    trip.matSlots, trip.outRoom, trip.outs = at.mat, at.out, at.outs
    -- more than the bags hold: still one trip (one trainer, one place); the guide warns and says how to make room
    local has = (ctx.free or T.DEFAULT_FREE) - T.SPARE
    trip.room = has
    trip.over = peak > has and (peak - has) or nil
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
    for spell in pairs(learned) do before[spell] = true end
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
    -- only the trainers who serve you at the skill you learn it at: at 152 not the Artisan trainer, who serves from 200
    if teach and ctx.ranks then
      local k2 = rankFor(ctx.ranks, r.learn)
      if k2 then only(T.serving(ctx.ranks, ctx.ranks[k2][5], math.max(trip.from, r.learn))) end
    end
    if rank and ctx.ranks and ctx.ranks[rank.step] and #(ctx.ranks[rank.step][5] or {}) > 0 then
      only(T.serving(ctx.ranks, ctx.ranks[rank.step][5], math.max(trip.from, rank.at or rank.cap or 0)))
    end
    -- a trip ends only where its trainer can't teach the next step: never for the bags (the guide warns when they
    -- are too small and says how to make room)
    local cut
    if #trip.steps > 0 and allowed and #allowed == 0 then cut = "trainer" end
    local chunk = { i = c.i, st = c.st, r = r, n = c.n, from = c.from, to = c.to }
    if cut then
      close(cut)
    else
      trip.allowed = allowed
      -- learned as soon as it can be: now, at the trip's start, or when the skill reaches it
      -- i: the step that needs it (what it costs is paid before that step)
      if teach then learned[r.spell] = true; trip.learn[#trip.learn + 1] = { r = r, at = math.max(trip.from, r.learn), i = c.i } end
      if pattern then learned[r.spell] = true; trip.patterns[#trip.patterns + 1] = { r = r, at = math.max(trip.from, r.learn), i = c.i } end
      if rank then ranked[rank] = true; trip.ranks[#trip.ranks + 1] = { tr = rank, at = math.max(trip.from, rank.at), i = c.i } end
      partsOf[c.i] = (partsOf[c.i] or 0) + 1
      chunk.part = partsOf[c.i]
      trip.steps[#trip.steps + 1] = chunk
      trip.to = chunk.to
      k = k + 1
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

-- What a trip costs on the way: the vendor materials it buys, the ranks and trainer recipes it learns, the patterns it
-- buys. p = { how(id) ("vendor" | "ah" | nil), vendor(id) (price each), recipeFee(r), pattern(r) }.
-- -> { list = { { kind = "vendor" | "rank" | "learn" | "pattern", cost (nil: unknown), i (the step that needs it),
--   at, id, n, tr, r } }, total, unpriced }, vendor goods first, then in skill order
function T.spend(t, p)
  local out = { list = {}, total = 0, unpriced = 0 }
  local function add(e)
    if e.cost then out.total = out.total + e.cost else out.unpriced = out.unpriced + 1 end
    out.list[#out.list + 1] = e
  end
  for _, b in ipairs(t.bring or {}) do
    if (b.buy or 0) > 0 and p.how(b.id) == "vendor" then
      local u = p.vendor(b.id)
      add({ kind = "vendor", id = b.id, n = b.buy, cost = u and math.floor(u * b.buy + 0.5), at = t.from, first = true })
    end
  end
  for _, x in ipairs(t.ranks or {}) do add({ kind = "rank", tr = x.tr, i = x.i, at = x.at, cost = x.tr.fee }) end
  for _, x in ipairs(t.learn or {}) do add({ kind = "learn", r = x.r, i = x.i, at = x.at, cost = p.recipeFee(x.r) }) end
  for _, x in ipairs(t.patterns or {}) do add({ kind = "pattern", r = x.r, i = x.i, at = x.at, cost = p.pattern(x.r) }) end
  table.sort(out.list, function(x, y)
    if (x.first or false) ~= (y.first or false) then return x.first or false end
    return (x.at or 0) < (y.at or 0)
  end)
  return out
end

-- Sell it or disenchant it: what a product the trip clears out after its step should go to. v = { vendor (what a
-- vendor pays, each), ah (the auction price less the cut, each), de (disenchanting one is worth, nil: can't), skill
-- (the enchanting skill it takes) }; enchanters = { { name, skill, me } }, your characters that can disenchant.
-- Disenchanted only when one of them has the skill and it beats the better of vendor and AH by DE_RATIO and DE_MIN
-- (postage off for an alt). -> { how = "sell" | "de", where ("vendor" | "ah"), who (the enchanter), value, vendor,
-- ah, de, skill }
T.DE_RATIO, T.DE_MIN, T.POSTAGE = 1.2, 100, 30
function T.outlet(v, enchanters)
  local where, best = "vendor", v.vendor or 0
  if v.ah and v.ah > best then where, best = "ah", v.ah end
  local out = { how = "sell", where = where, value = best, vendor = v.vendor, ah = v.ah, de = v.de, skill = v.skill }
  if not (v.de and v.skill) then return out end
  local who
  for _, e in ipairs(enchanters or {}) do
    if (e.skill or 0) >= v.skill then
      if not who or (e.me and not who.me) or ((e.me or false) == (who.me or false) and e.skill > who.skill) then who = e end
    end
  end
  if not who then return out end
  local net = v.de - (who.me and 0 or T.POSTAGE)
  if net >= best * T.DE_RATIO and net - best >= T.DE_MIN then out.how, out.who, out.value = "de", who, net end
  return out
end

-- Bags too small for a trip: what it carries that it first needs later in the trip, to leave with an alt and have
-- mailed back, the latest first, until `over` slots are freed. Not what the first step needs, nor the material of
-- what is made before you go (that is carried as the product). -> { { id, n, slots, at (the skill it is first needed
-- at), i (that step) } }, freed
function T.carryLater(t, matsOf, stack, over)
  local first = {}
  for k, c in ipairs(t.steps or {}) do
    local function see(id) if not first[id] then first[id] = { k = k, at = c.from, i = c.i } end end
    for _, m in ipairs(t.makeLater or {}) do
      if m.before == c.i then for _, mm in ipairs(matsOf(m.r)) do see(mm[1]) end end
    end
    for _, m in ipairs(matsOf(c.r)) do see(m[1]) end
  end
  local madeFrom = {}
  for _, m in ipairs(t.make or {}) do for _, mm in ipairs(matsOf(m.r)) do madeFrom[mm[1]] = true end end
  local cand = {}
  for _, b in ipairs(t.bring or {}) do
    local f = first[b.id]
    if f and f.k > 1 and not madeFrom[b.id] then
      cand[#cand + 1] = { id = b.id, n = b.n, slots = math.ceil(b.n / stack(b.id) - 1e-6), at = f.at, i = f.i }
    end
  end
  table.sort(cand, function(x, y) if x.at ~= y.at then return x.at > y.at end return x.slots > y.slots end)
  local out, freed = {}, 0
  for _, x in ipairs(cand) do
    if freed >= (over or 0) then break end
    out[#out + 1] = x
    freed = freed + x.slots
  end
  return out, freed
end

-- Where a trip stops with what you take along: your bags, this character's mailbox (taken before you go), the
-- vendor goods bought at the start as far as the gold goes (in the spend list's order; the first one you can't pay
-- in full is bought as far as the gold goes, the rest not), then the intermediates made first, then the steps in
-- order, each as far as its materials last (what earlier steps make counts). bags(id) -> n.
-- pay = { gold (copper you carry), spend (T.spend's list), mail(id) -> n (nil: none) }: a step also stops when you
-- can't pay for the rank or recipe it needs.
-- -> nil when it goes all the way, else { at (the skill you'd reach), id (the material that runs out), short } or
-- { at, money = true, short (copper), what (the spend entry) }
function T.stall(t, bags, matsOf, chance, pay)
  local inv = {}
  local mail = pay and pay.mail
  local function has(id)
    if inv[id] == nil then inv[id] = (bags(id) or 0) + (mail and mail(id) or 0) end
    return inv[id]
  end
  local gold = pay and pay.gold
  if gold then
    for _, e in ipairs(pay.spend or {}) do
      if e.kind == "vendor" and e.id and (e.n or 0) > 0 then
        if not e.cost or e.cost <= gold then
          inv[e.id] = has(e.id) + e.n
          gold = gold - (e.cost or 0)
        else
          local each = e.cost / e.n
          local n = each > 0 and math.floor(gold / each + 1e-6) or 0
          inv[e.id] = has(e.id) + n
          gold = gold - math.floor(n * each + 0.5)
          break
        end
      end
    end
  end
  local function craft(r, n)
    local can = n
    for _, m in ipairs(matsOf(r)) do can = math.min(can, math.floor(has(m[1]) / m[2] + 1e-6)) end
    can = math.max(0, can)
    for _, m in ipairs(matsOf(r)) do inv[m[1]] = has(m[1]) - can * m[2] end
    if r.creates and r.creates ~= 0 then inv[r.creates] = has(r.creates) + can * (r.yield or 1) end
    return can
  end
  for _, m in ipairs(t.make or {}) do craft(m.r, m.crafts) end
  for _, c in ipairs(t.steps or {}) do
    if gold then
      for _, e in ipairs(pay.spend or {}) do
        if e.i == c.i and e.kind ~= "vendor" and e.cost then
          gold = gold - e.cost
          if gold < 0 then return { at = c.from, money = true, short = -gold, what = e, step = c } end
        end
      end
    end
    for _, m in ipairs(t.makeLater or {}) do
      if m.before == c.i then craft(m.r, m.crafts) end
    end
    local need = {}
    for _, m in ipairs(matsOf(c.r)) do need[#need + 1] = { id = m[1], q = m[2] } end
    local did = craft(c.r, c.n)
    if did < c.n then
      local id, short = nil, 0
      for _, x in ipairs(need) do
        local miss = (c.n - did) * x.q - math.max(0, has(x.id))
        if miss > short then id, short = x.id, math.ceil(miss - 1e-6) end
      end
      local at = reach(c.r, c.from, did, c.to, chance)
      return { at = at, id = id, short = short, step = c }
    end
  end
  return nil
end

-- The characters not worth a trip: everything the trips would take from one character, at what it costs to buy
-- (price(id): the vendor's, else the auction house's; nil: nobody sells it). When that is below `limit` (copper), the
-- character is left out for the items that have a price: logging on and postage cost more. Items nobody sells are
-- still fetched. Per character, not per item. keyOf(c) -> a character's key.
-- -> { { key, c, cost, items = { { id, n, price } }, ids = { [id] = true } } }, most expensive first
function T.cheapAlts(trips, price, limit, keyOf)
  local by, list = {}, {}
  for _, t in ipairs(trips) do
    for _, b in ipairs(t.bring or {}) do
      for _, a in ipairs(b.alts or {}) do
        local k = keyOf(a.c)
        local x = by[k]
        if not x then x = { key = k, c = a.c, cost = 0, items = {}, by = {}, unpriced = false }; by[k] = x; list[#list + 1] = x end
        local p = price(b.id)
        if p then
          x.cost = x.cost + p * a.n
          if x.by[b.id] then x.by[b.id].n = x.by[b.id].n + a.n
          else x.by[b.id] = { id = b.id, n = a.n, price = p }; x.items[#x.items + 1] = x.by[b.id] end
        end
      end
    end
  end
  local out = {}
  for _, x in ipairs(list) do
    if #x.items > 0 and x.cost < limit then
      x.ids = {}
      for _, it in ipairs(x.items) do x.ids[it.id] = true end
      table.sort(x.items, function(p, q) return p.n > q.n end)
      x.by = nil
      out[#out + 1] = x
    end
  end
  table.sort(out, function(p, q) return p.cost > q.cost end)
  return out
end

-- Which of your other characters are worth logging on to, by what they would save (v0.28.2; replaces the flat
-- "cheap alt" rule). Per character, per item it holds for the trips: value = how many x what buying it costs now
-- (price(id); how(id) == "vendor" when a vendor sells it). A vendor good worth less than o.gold is always bought
-- (unless o.takeCheap); an item nobody sells is always fetched (and then the log-on is paid anyway). A character is
-- worth it when what it saves (its items' value less the detour: o.postage a mail of T.MAIL_ITEMS, and o.logonMin
-- minutes of your time at o.per10 copper per 10 minutes) is at least o.gold and o.share of the route's materials
-- (what the trips bring, at the same prices); then everything it holds rides along but the cheap vendor goods.
-- -> { { key, c, worth, value, saves, share (of the route's materials, 0-1), detour, fetch = { { id, n, price, value } }
--   (the most valuable first), skip = { { id, n, price, value, why = "vendor" | "alt" } }, ids = { [id] = true } (skip) } },
--   matTotal. Characters with nothing for the trips aren't listed.
T.MAIL_ITEMS = 12
function T.fetchPlan(trips, o)
  local by, list, matTotal = {}, {}, 0
  for _, t in ipairs(trips) do
    for _, b in ipairs(t.bring or {}) do
      local p = o.price(b.id)
      if p then matTotal = matTotal + p * b.n end
      for _, a in ipairs(b.alts or {}) do
        local k = o.keyOf(a.c)
        local x = by[k]
        if not x then x = { key = k, c = a.c, items = {}, order = {} }; by[k] = x; list[#list + 1] = x end
        if not x.items[b.id] then x.items[b.id] = 0; x.order[#x.order + 1] = b.id end
        x.items[b.id] = x.items[b.id] + a.n
      end
    end
  end
  local out = {}
  for _, x in ipairs(list) do
    local fetch, skip, cand, forced, value = {}, {}, {}, false, 0
    for _, id in ipairs(x.order) do
      local n, p = x.items[id], o.price(id)
      local v = p and p * n or nil
      local e = { id = id, n = n, price = p, value = v }
      if not p then forced = true; fetch[#fetch + 1] = e
      elseif o.how(id) == "vendor" and v < o.gold and not o.takeCheap then e.why = "vendor"; skip[#skip + 1] = e
      else cand[#cand + 1] = e; value = value + v end
    end
    local mails = math.ceil((#fetch + #cand) / T.MAIL_ITEMS - 1e-9)
    local detour = (o.postage or 30) * mails + math.floor((o.logonMin or 3) / 10 * (o.per10 or 10000) + 0.5)
    local saves = value - detour
    local bar = math.max(o.gold or 0, (o.share or 0) * matTotal)
    local worth = forced or saves >= bar
    for _, e in ipairs(cand) do
      if worth then fetch[#fetch + 1] = e else e.why = "alt"; skip[#skip + 1] = e end
    end
    table.sort(fetch, function(a, b) return (a.value or math.huge) > (b.value or math.huge) end)
    local ids = {}
    for _, e in ipairs(skip) do ids[e.id] = true end
    out[#out + 1] = { key = x.key, c = x.c, worth = worth, value = value, saves = saves, detour = detour, bar = bar,
      share = matTotal > 0 and value / matTotal or 0, fetch = fetch, skip = skip, ids = ids, forced = forced }
  end
  table.sort(out, function(a, b) return a.value > b.value end)
  return out, matTotal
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
