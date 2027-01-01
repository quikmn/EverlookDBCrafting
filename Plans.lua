-- Plans: runs the planner for a profession of this character with what the addon knows (recipes you know, your skill,
-- today's prices, your stock) and keeps the result per character (EverlookCraftChar.routes), so the amounts don't
-- jump after a /reload. A kept route is used until the target or a switch changes, or you press Recalculate.
-- Pl.shopping turns a route into the one shopping list the planner and the guide show: every material still to get
-- (have / need, price, where: auction house, vendor or make it), the patterns and fees still to pay.
local _, ns = ...
local try, plain = ns.try, ns.plain

local Pl = {}
ns.plans = Pl

-- the switches a route depends on: a change means a new route
local function keyOf(s)
  return table.concat({ s.vendorPatterns and 1 or 0, s.ahPatterns and 1 or 0, s.noAlts and 1 or 0, s.buffer and 1 or 0,
    s.noOwn and 1 or 0, s.sellBack and 1 or 0 }, "")
end
Pl.keyOf = keyOf

function Pl.skillNow(skill)
  local p = ns.scan.mine(skill)
  return p and p.rank or nil, p and p.max or nil, p
end

-- the default target: the next rank's cap above your skill, else 300
function Pl.defaultTarget(skill)
  local rank, max = Pl.skillNow(skill)
  rank = rank or 1
  if max and max > rank and max < 300 then return max end
  for _, cap in ipairs({ 75, 150, 225, 300 }) do
    if cap > rank then return cap end
  end
  return 300
end

function Pl.saved(skill)
  return EverlookCraftChar and EverlookCraftChar.routes[skill]
end

-- the saved route, when it still fits the target and switches
function Pl.current(skill, target)
  local r = Pl.saved(skill)
  if not r then return nil end
  if target and r.to ~= target then return nil end
  if r.key ~= keyOf(ns.settings()) then return nil end
  return r
end

---------------------------------------------------------------------------------------------------------------------
-- Reputation: a vendor pattern behind a standing (the data's recipeItems[item].rep = { faction name, standing 0 Hated
-- .. 7 Exalted }) counts once you have it. Read from the reputation panel (by name); unknown counts as not met.

local function standingOf(name)
  local CR = C_Reputation
  if CR and CR.GetNumFactions and CR.GetFactionDataByIndex then
    for i = 1, plain(try(CR.GetNumFactions)) or 0 do
      local d = try(CR.GetFactionDataByIndex, i)
      if type(d) == "table" and plain(d.name) == name then return plain(d.reaction) end
    end
  end
  for i = 1, plain(try(GetNumFactions)) or 0 do
    local n, _, standing = try(GetFactionInfo, i)
    if plain(n) == name then return plain(standing) end
  end
end

function ns.repOk(r)
  local ri = r and r.item and r.item ~= 0 and ns.DATA.recipeItems[r.item]
  local rep = ri and ri.rep
  if not rep then return false end
  local standing = standingOf(rep[1])   -- 1 Hated .. 8 Exalted
  return type(standing) == "number" and standing - 1 >= rep[2]
end

---------------------------------------------------------------------------------------------------------------------
-- Crafting time: a recipe's cast in seconds. Your own casts, measured (EverlookCraftDB.castTimes[spell] = { s, n }: the
-- average of the last casts), else the client's base time (CastTimes.lua). WoW Forever's casts are long: Long Silken
-- Cloak takes 36.5 s, ten of them six minutes.

function Pl.castTime(spell)
  local m = EverlookCraftDB and EverlookCraftDB.castTimes and EverlookCraftDB.castTimes[spell]
  if m and m.s then return m.s, "measured" end
  local C = ns.CAST
  return (C and (C.by[spell] or C.DEFAULT)) or 3, "data"
end

-- one cast measured: kept as a running average over the last 10
function Pl.noteCast(spell, secs)
  if not (EverlookCraftDB and spell and secs and secs > 0.2 and secs < 600) then return end
  EverlookCraftDB.castTimes = EverlookCraftDB.castTimes or {}
  local m = EverlookCraftDB.castTimes[spell] or { s = secs, n = 0 }
  local k = math.min(m.n, 9)
  m.s = math.floor(((m.s * k + secs) / (k + 1)) * 10 + 0.5) / 10
  m.n = m.n + 1
  EverlookCraftDB.castTimes[spell] = m
end

-- "~6 min", "~1 h 20 min", "~40 s"
function Pl.timeText(secs)
  if not secs then return "?" end
  if secs < 60 then return ("~%d s"):format(math.max(1, math.floor(secs + 0.5))) end
  local min = math.floor(secs / 60 + 0.5)
  if min < 60 then return ("~%d min"):format(min) end
  return ("~%d h %d min"):format(math.floor(min / 60), min % 60)
end

-- what one craft's time is worth with "value my time" (copper), nil when it is off
function Pl.timeCost()
  local g = tonumber(ns.settings().timeGold) or 0
  if g <= 0 then return nil end
  local perSec = g * 10000 / 600
  return function(r) return Pl.castTime(r.spell) * perSec end
end

-- "Prefer things I can use" for this profession: settings.preferUse[skill], on for Alchemy until you switch it off
function Pl.preferOn(skill)
  local p = ns.settings().preferUse
  local v = nil
  if type(p) == "table" then v = p[skill] end
  if v == nil then return skill == 171 end
  return v == true
end
function Pl.setPreferOn(skill, on)
  local s = ns.settings()
  if type(s.preferUse) ~= "table" then s.preferUse = {} end
  s.preferUse[skill] = on and true or false
end

-- What "Prefer things I can use" did, one line each, for the route's summary: { text, spell (the step it is about) }
local function productName(r)
  return r and r.creates and r.creates ~= 0 and (ns.itemInfo(r.creates)) or (r and r.name) or "?"
end
local function drinkOrUse(name)
  return (name:find("Potion") or name:find("Elixir") or name:find("Flask") or name:find("Draught")) and "drink" or "use"
end
function Pl.preferLines(route)
  local pf = route and route.prefer
  if not pf then return {} end
  local out = {}
  for _, x in ipairs(pf.kept or {}) do
    local over = Pl.recipe(route.skill, x.over)
    local with = x.with and Pl.recipe(route.skill, x.with)
    local wn = with and productName(with) or "another recipe"
    local more = (x.extra or 0) >= 1 and ("+" .. ns.money(x.extra)) or "no extra cost"
    if x.trip then more = more .. (", plus a trip worth %s of your time"):format(ns.money(x.trip)) end
    out[#out + 1] = { spell = x.with, text = ("Picked %s over %s: you can %s it (%s)."):format(wn, productName(over),
      with and drinkOrUse(wn) or "use", more) }
  end
  for _, x in ipairs(pf.stayed or {}) do
    local r = Pl.recipe(route.skill, x.spell)
    local n = productName(r)
    local why = x.why and x.why:find("^Classes") and (" (" .. x.why .. ")") or ""
    local lead
    if x.noBetter then lead = "nothing you can use gives these points for about the same"
    elseif not x.cheaper then lead = "nothing else gives these points as reliably"
    elseif x.trip then
      lead = x.cheaper >= 1 and ("cheaper by %s, and the other choice needs a long trip"):format(ns.money(x.cheaper))
        or "the other choice needs a long trip"
    else lead = ("cheaper by %s"):format(ns.money(math.max(0, x.cheaper))) end
    out[#out + 1] = { spell = x.spell, text = ("Kept %s: %s; you can't use %s%s: sell it."):format(n, lead, n, why) }
  end
  return out
end

-- a recipe's cast is timed from its start to its success by CraftNow.lua's cast tracker (the guide's cast bar reads
-- the same events), which calls Pl.noteCast

-- the player's pick for a material that can be made: "buy", "craft" or nil (the cheaper way); shared with the
-- Crafting list
function Pl.choice(id)
  local c = EverlookCraftDB and EverlookCraftDB.craftBuy and EverlookCraftDB.craftBuy[id]
  return (c == "buy" or c == "craft") and c or nil
end

-- Keep the route a change is about to replace (and the steps you marked done), so the change can be undone.
local function stash(skill)
  local c = EverlookCraftChar
  c.prev = c.prev or {}
  local old = c.routes[skill]
  c.prev[skill] = old and { route = old, done = c.done[skill] } or { none = true }
end

-- is there something to undo for this profession (the route before the last Calculate, or the one you forgot)?
function Pl.canUndo(skill)
  local c = EverlookCraftChar
  return c ~= nil and c.prev ~= nil and c.prev[skill] ~= nil
end

-- Undo the last Calculate or Forget: the route from before is back with its marks (no route, when there was none).
-- Undo again swaps them back. Returns true when something changed.
function Pl.undo(skill)
  local c = EverlookCraftChar
  local p = c and c.prev and c.prev[skill]
  if not p then return false end
  local cur, curDone = c.routes[skill], c.done[skill]
  c.routes[skill] = p.route
  c.done[skill] = p.route and (p.done or {}) or nil
  c.prev[skill] = cur and { route = cur, done = curDone } or { none = true }
  if ns.onRoute then ns.onRoute(skill) end
  return true
end

-- Forget a profession's route: back to "no route yet" (Undo brings it back). Returns true when there was one.
function Pl.forget(skill)
  local c = EverlookCraftChar
  if not c or not c.routes[skill] then return false end
  stash(skill)
  c.routes[skill] = nil
  c.done[skill] = nil
  if ns.onRoute then ns.onRoute(skill) end
  return true
end

-- Work out a route (nothing is kept: commit does that). opts (optional): pulse and progress for the planner (a
-- route worked out a little per frame), fresh = true plans as if no recipe had been left out (Start over).
local function compute(skill, to, from, opts)
  opts = opts or {}
  local recipes = ns.recipes(skill)
  if not recipes then return nil, "no data for this profession" end
  -- one AH trip or vendor stops: the choice asked for (the guide's box), else the setting
  ns.routeVendorStops = opts.vendorStops
  local s = ns.settings()
  local rank, max, rec = Pl.skillNow(skill)
  from = math.max(1, from or rank or 1)
  to = math.min(300, to or Pl.defaultTarget(skill))
  if to <= from then return nil, "the target must be above the starting skill (" .. from .. ")" end
  local known = rec and rec.known or {}
  local P = ns.planner
  local ranks = ns.DATA.ranks[skill]
  -- what one craft reliably gets back (taken off its cost), and what its product is worth at best (for ties)
  -- back and worth are asked for thousands of times in one plan, and today's prices don't change while it runs: kept
  local backMemo, worthMemo = {}, {}
  local backOnce
  local function back(r)
    local v = backMemo[r]
    if v == nil then v = backOnce(r); backMemo[r] = v end
    return v
  end
  function backOnce(r)
    if not r.creates or r.creates == 0 then return 0 end
    -- routes count only what a vendor pays for the crafts, unless you plan to sell them on the auction house
    -- ("Count selling crafts on the auction house"): otherwise a dear craft that resells looks free
    return (ns.prices.back(r.creates, not s.sellBack or opts.vendorOnly)) * r.yield
  end
  -- a material -> the highest gray skill of a recipe that uses it: a product is useful while that is still ahead
  local later = {}
  for _, r in ipairs(recipes) do
    if r.skip == nil or r.skip == "" then
      for _, m in ipairs(ns.matsOf(r)) do later[m[1]] = math.max(later[m[1]] or 0, r.gray) end
    end
  end
  local worthOnce
  local function worth(r)
    local v = worthMemo[r]
    if v == nil then v = worthOnce(r); worthMemo[r] = v end
    return v
  end
  function worthOnce(r)
    if not r.creates or r.creates == 0 then return 0 end
    if opts.vendorOnly then return back(r) end
    local v = ns.prices.worth(r.creates)
    if (later[r.creates] or 0) > r.yellow then v = math.max(v, (ns.prices.unit(r.creates)) or 0) end
    return math.max(0, v * r.yield - back(r))
  end
  -- a pattern costs the cheapest of the auction house, its vendor with the trip there from your city (valued like your
  -- time) and its vendor with a warlock summon; "Avoid patterns that need a long trip" puts one only a far vendor has
  -- last (Sources.lua). Never in a total
  local homeCity = ns.sources.home(ns.side())
  local avoidFar = s.avoidFarPatterns ~= false
  local travelMemo = {}
  local function travel(r)
    local v = travelMemo[r]
    if v == nil then
      v = ns.sources.planExtra(r, { side = ns.side(), home = homeCity, goldPer10 = tonumber(s.timeGold), summon = ns.sources.summonCost(), avoid = avoidFar }) or 0
      travelMemo[r] = v
    end
    return v
  end
  -- "Prefer things I can use" (Use.lua): a product no character it is for can use gives way when the other choice
  -- costs little more
  local classes = Pl.preferOn(skill) and ns.use.classes(s.preferUseAny) or {}
  local noUse
  if #classes > 0 then
    local memoUse = {}
    noUse = function(r)
      local v = memoUse[r]
      if v == nil then v = r.creates and r.creates ~= 0 and ns.use.noUse(r.creates, classes) or false; memoUse[r] = v end
      return v or nil
    end
  end
  local res = P.plan(recipes, {
    repTravel = not ns.vendorStops(),
    noUse = noUse, prefer = { share = (tonumber(s.preferShare) or 20) / 100, gold = (tonumber(s.preferGold) or 1) * 10000 },
    from = from, to = to, side = ns.side(), known = known, travel = travel,
    -- "Plan anyway with vendor prices only" (no auction prices yet): what only the AH sells has no price
    price = opts.vendorOnly and function(id) return ns.prices.vendor(id) end or function(id) return (ns.prices.unit(id)) end,
    estimate = ns.prices.estimator(),
    patternPrice = ns.prices.pattern, ahPatternPrice = s.ahPatterns and not opts.vendorOnly and function(r)
      -- one that binds on pickup is never on the AH, whatever a price says (the guide agrees)
      if ns.sources.bop(r.item) then return nil end
      return ns.prices.patternAH(r)
    end or nil,
    vendorPatterns = s.vendorPatterns, ahPatterns = s.ahPatterns and not opts.vendorOnly, hassle = true,
    owned = ns.stock.owned(), buffer = s.buffer, matsOf = ns.matsOf,
    ranks = ranks, maxSkill = (from == (rank or from)) and max or nil,
    tools = ns.DATA.tools, hasItem = function(id) return (ns.stock.usable(id) or 0) > 0 end,
    choice = Pl.choice, repOk = s.vendorPatterns ~= false and ns.repOk or nil,
    back = back, worth = worth, timeCost = Pl.timeCost(),
    banned = Pl.bannedFor(skill, opts.banned or (EverlookCraftChar.skipped and EverlookCraftChar.skipped[skill]) or nil),
    pulse = opts.pulse, progress = opts.progress,
  })
  local out = {
    skill = skill, from = from, to = to, key = keyOf(s), at = time(), side = ns.side(), stall = res.stall,
    estimated = res.estimated, totals = res.totals, steps = {}, trainings = res.trainings, raw = {}, crafted = {},
    startSkill = from ~= rank and from or nil,
    -- patterns were costed with the AH, the trip from homeCity and a summon (v0.28.1); avoidFar: that setting then
    patternCosts = 1, home = homeCity.name, avoidFar = avoidFar,
    -- planned with vendor prices only: not price-checked until planned again with auction prices
    unchecked = opts.vendorOnly or nil,
    -- true: the vendor route; false: one AH trip (the default)
    vendorStops = ns.vendorStops(), tripChosen = opts.tripChosen or nil,
  }
  local resale, resaleAny, backSum = 0, false, 0
  for _, st in ipairs(res.steps) do
    out.steps[#out.steps + 1] = { spell = st.r.spell, from = st.from, to = st.to + 1, n = st.n, n90 = st.n90,
      crafts = st.crafts, var = st.var, extra = st.extra,
      each = st.each, est = st.est or nil, early = st.early or nil, patternPrice = st.patternPrice, fee = st.fee,
      known = known[st.r.spell] or nil, again = st.again or nil, rep = st.rep or nil, green = st.green or nil,
      back = st.back and st.back > 0 and st.back or nil, need = st.need or nil }
    backSum = backSum + (st.back or 0) * st.n
    if st.r.creates and st.r.creates ~= 0 then
      local p = ns.prices.ah(st.r.creates)
      if p then resale, resaleAny = resale + p * st.r.yield * st.n * 0.95, true end
    end
  end
  out.resale = resaleAny and resale or nil
  -- what "Prefer things I can use" did: { who, kept = { { over, with, extra, why } }, stayed = { { spell, cheaper, why } } }
  if res.prefer and (#res.prefer.kept > 0 or #res.prefer.stayed > 0) then
    local pf = { who = ns.use.whoText(classes), kept = {}, stayed = {} }
    for _, x in ipairs(res.prefer.kept) do
      pf.kept[#pf.kept + 1] = { over = x.over.spell, with = x.with and x.with.spell or nil, extra = x.extra, why = x.why, trip = x.trip }
    end
    for _, x in ipairs(res.prefer.stayed) do
      pf.stayed[#pf.stayed + 1] = { spell = x.r.spell, cheaper = x.cheaper, why = x.why, trip = x.trip, noBetter = x.noBetter }
    end
    out.prefer = pf
  end
  -- what the crafts reliably get back (vendor prices, goods that sell): already taken off when the route was chosen
  out.back = backSum > 0 and backSum or nil
  -- the tools to make or buy first: { key, name, at (the skill of the first step that needs it), kind, spell, item, price }
  out.tools = {}
  for _, tl in ipairs(res.tools or {}) do
    out.tools[#out.tools + 1] = { key = tl.key, name = tl.name, at = tl.at, kind = tl.kind, spell = tl.r and tl.r.spell or nil,
      item = tl.item, price = tl.price, camp = tl.camp }
  end
  for _, x in ipairs(res.shop.raw) do out.raw[#out.raw + 1] = { id = x.id, n = x.n, price = x.price } end
  for _, x in ipairs(res.shop.crafted) do out.crafted[#out.crafted + 1] = { id = x.id, n = x.n, crafts = x.crafts, spell = x.via.spell } end
  -- a material the steps make themselves (bolts made while they still give points): made too, not bought, when more
  -- is needed than those steps made (Pl.makerOf)
  local listed = {}
  for _, c in ipairs(out.crafted) do listed[c.id] = true end
  for _, st in ipairs(res.steps) do
    local id = st.need and st.r.creates
    if id and id ~= 0 and not listed[id] then
      listed[id] = true
      out.crafted[#out.crafted + 1] = { id = id, n = 0, crafts = 0, spell = st.r.spell }
    end
  end
  return out
end

-- Keep a worked-out route: the one it replaces is stashed for Undo, the step marks start again. skipped (optional):
-- the recipes left out that came with it ({} for none), set at the same time.
local function commit(skill, out, skipped)
  if skipped then
    local sk = EverlookCraftChar.skipped
    sk[skill] = next(skipped) and skipped or nil
  end
  stash(skill) -- the route this replaces: Undo brings it back, with its marks
  EverlookCraftChar.routes[skill] = out
  EverlookCraftChar.lastSkill = skill
  -- marks belong to the old route
  EverlookCraftChar.done[skill] = {}
  Pl.remember(out)
  if ns.onRoute then ns.onRoute(skill) end
  return out
end

--[[ Route history: the last Pl.HISTORY routes worked out on this character (EverlookCraftChar.history, newest first),
so an estimate can be looked at again after the shopping started. Read-only; "Use again" makes one the current route.
entry = { skill, from, to, at, total, groups = { ah, vendors, trainers, patterns } (at the time), route } ]]
Pl.HISTORY = 10
function Pl.remember(out)
  local c = EverlookCraftChar
  c.history = c.history or {}
  local g = Pl.needs(out, out.from)
  table.insert(c.history, 1, { skill = out.skill, from = out.from, to = out.to, at = out.at, total = out.totals and out.totals.total,
    groups = g.totals, route = out })
  while #c.history > Pl.HISTORY do table.remove(c.history) end
end

-- The current route in the history (a route from before the history was kept, or one saved over a reload is looked
-- up by when it was worked out), with a copy of its done marks for Use again. Returns its entry.
function Pl.keepInHistory(skill)
  local c = EverlookCraftChar
  local cur = c and c.routes[skill]
  if not cur then return nil end
  c.history = c.history or {}
  local entry
  for _, h in ipairs(c.history) do
    if h.route == cur or (h.skill == skill and h.at == cur.at and h.from == cur.from and h.to == cur.to) then entry = h break end
  end
  if not entry then Pl.remember(cur); entry = c.history[1] end
  local marks = {}
  for i, v in pairs(c.done[skill] or {}) do marks[i] = v end
  entry.done = marks
  return entry
end

-- the same route as an earlier one (the saved variables hand back copies after a reload, so also by when)
function Pl.sameRoute(a, b)
  return a ~= nil and b ~= nil and (a == b or (a.skill == b.skill and a.at == b.at and a.from == b.from and a.to == b.to))
end

function Pl.history()
  return EverlookCraftChar and EverlookCraftChar.history or {}
end

-- Make an earlier route the current one again (Undo brings back the one it replaces). Returns it, or nil.
function Pl.useAgain(entry)
  if not (entry and entry.route and entry.skill) or Pl.job then return nil end
  stash(entry.skill)
  EverlookCraftChar.routes[entry.skill] = entry.route
  local marks = {}
  for i, v in pairs(entry.done or {}) do marks[i] = v end
  EverlookCraftChar.done[entry.skill] = marks
  EverlookCraftChar.lastSkill = entry.skill
  if ns.onRoute then ns.onRoute(entry.skill) end
  return entry.route
end

-- What the route costs today against the estimate: now (copper), the estimate, and the change as a share (0.1 = 10%
-- dearer). The materials part moves by how much the route's materials moved (those priced both then and now);
-- patterns and fees stay as they were.
Pl.DRIFT = 0.10
function Pl.priceCheck(route)
  if not (route and route.totals and route.raw) then return nil end
  local was, now = 0, 0
  for _, x in ipairs(route.raw) do
    local p = ns.prices.unit(x.id)
    if x.price and p then
      local need = x.n
      was, now = was + need * x.price, now + need * p
    end
  end
  if was <= 0 then return nil end
  local est = route.totals.total
  -- the materials part of the estimate, moved by how much the same materials moved
  local nowTotal = est + (route.totals.mats or 0) * (now / was - 1)
  return nowTotal, est, est > 0 and (nowTotal - est) / est or 0
end

-- Calculate a route now and keep it, all at once. from defaults to your skill (1 when unknown), to to the default
-- target. In the game the planner page, Start over and "not this one" use Pl.calculateAsync instead.
function Pl.calculate(skill, to, from)
  local out, err = compute(skill, to, from)
  if not out then return nil, err end
  return commit(skill, out)
end

--[[ A route worked out a little per frame, so the game never stops. One at a time (Pl.job). The work runs in a
coroutine; a frame driver resumes it for Pl.BUDGET_MS of each frame (debugprofilestop), and it yields inside the
planner's loops (once per skill point it walks) when the frame's time is up, or after Pl.MAX_PULSES points at most.
Nothing changes until it is done: the route, the left-out recipes and the marks are set at once at the end (commit).
Cancel throws the work away; the old route stays.
job = { skill, from, to, progress = { frac (0..1), s (the skill point being looked at) }, resumes, pulses } ]]
Pl.BUDGET_MS = 6
Pl.MAX_PULSES = 4000
Pl.job = nil
local clock = function() return debugprofilestop and debugprofilestop() or (GetTime and GetTime() * 1000) or 0 end
local driver

local function notify(job)
  if ns.onPlanProgress then ns.onPlanProgress(job, Pl.job) end
end

local function finish(job, out, err)
  if Pl.job == job then Pl.job = nil end
  if driver and not Pl.job then driver:Hide() end
  local route
  if out and not job.cancelled then route = commit(job.skill, out, job.skipped) end
  notify(job)
  if job.onDone then job.onDone(route, (not out) and err or nil, job) end
end

-- Resume the job for up to budget milliseconds (Pl.BUDGET_MS). Returns true while it still has work.
function Pl.step(budget)
  local job = Pl.job
  if not job then return false end
  job.deadline = clock() + (budget or Pl.BUDGET_MS)
  job.count = 0
  job.resumes = job.resumes + 1
  local ok, out, err = coroutine.resume(job.co)
  if not ok then
    finish(job, nil, tostring(out))
    if ns.print then ns.print("couldn't work out the route: " .. tostring(out)) end
    return false
  end
  if coroutine.status(job.co) == "dead" then finish(job, out, err) return false end
  notify(job)
  return true
end

-- Run the job to its end now (tests, and a /reload-safe fallback). Returns the route or nil, why.
function Pl.wait()
  local job = Pl.job
  if not job then return nil, "nothing to wait for" end
  local route, why
  local was = job.onDone
  job.onDone = function(r, e, j) route, why = r, e; if was then was(r, e, j) end end
  while Pl.job == job do Pl.step(1e9) end
  return route, why
end

function Pl.cancel()
  local job = Pl.job
  if not job then return false end
  job.cancelled = true
  Pl.job = nil
  if driver then driver:Hide() end
  notify(job)
  if job.onDone then job.onDone(nil, "cancelled", job) end
  return true
end

function Pl.busy() return Pl.job ~= nil end

-- Start working out a route (see above). opts: banned / skipped (the left-out recipes to plan with and keep),
-- onDone(route, err, job). Returns the job, or nil and why (one is running already, no data, a target below the
-- start: those are known at once).
function Pl.calculateAsync(skill, to, from, opts)
  opts = opts or {}
  if Pl.job then return nil, "a route is being worked out already" end
  if not ns.recipes(skill) then return nil, "no data for this profession" end
  local rank = Pl.skillNow(skill)
  from = math.max(1, from or rank or 1)
  to = math.min(300, to or Pl.defaultTarget(skill))
  if to <= from then return nil, "the target must be above the starting skill (" .. from .. ")" end
  -- no auction prices to plan with: the route it replaces was planned with vendor prices only, so this one is too
  -- (until there are prices); opts.gate (the planner's Calculate): no plan at all, unless asked for one with vendor
  -- prices only (opts.vendorOnly)
  local vendorOnly = opts.vendorOnly
  if not vendorOnly then
    local ready = ns.prices.readiness(skill, from, to)
    if not ready.ok then
      local cur = EverlookCraftChar and EverlookCraftChar.routes and EverlookCraftChar.routes[skill]
      if cur and cur.unchecked then vendorOnly = true
      elseif opts.gate then return nil, ns.prices.readinessText(ready), "noprices" end
    end
  end
  local job = { skill = skill, from = from, to = to, progress = { frac = 0, s = from }, resumes = 0, pulses = 0,
    maxRun = 0, run = 0, skipped = opts.skipped, onDone = opts.onDone }
  local function pulse()
    job.pulses, job.count = job.pulses + 1, job.count + 1
    if job.count >= Pl.MAX_PULSES or clock() >= job.deadline then
      if job.count > job.maxRun then job.maxRun = job.count end
      coroutine.yield()
    end
  end
  job.co = coroutine.create(function()
    return compute(skill, to, from, { pulse = pulse, progress = job.progress, banned = opts.banned, vendorOnly = vendorOnly, vendorStops = opts.vendorStops, tripChosen = opts.tripChosen })
  end)
  Pl.job = job
  if CreateFrame then
    driver = driver or CreateFrame("Frame")
    driver:SetScript("OnUpdate", function() Pl.step() end)
    driver:Show()
  end
  notify(job)
  return job
end

-- Start over: the recipes you left out ("find me another recipe") count again, the step marks go, and a fresh route
-- is worked out from your skill now with today's prices (a little per frame). Undo in the planner brings the old route
-- back. Returns the job, or nil and why.
function Pl.startOver(skill, onDone)
  local c = EverlookCraftChar
  if not c or not skill then return nil, "no profession" end
  local old = c.routes[skill]
  -- the route it replaces stays under Earlier routes, with its marks; the new one goes to the same target
  Pl.keepInHistory(skill)
  return Pl.calculateAsync(skill, old and old.to or nil, nil, { banned = {}, skipped = {}, onDone = onDone })
end

-- "Not this one": leave a recipe out of this character's routes (on = false brings it back), then plan again from
-- the skill you have now to the same target, a little per frame; the recipe is left out once the new route is in.
-- Returns the job, or nil and why.
function Pl.skip(skill, spell, on, onDone)
  local now = EverlookCraftChar.skipped[skill] or {}
  local set = {}
  for k, v in pairs(now) do set[k] = v end
  set[spell] = on ~= false or nil
  local old = Pl.saved(skill)
  return Pl.calculateAsync(skill, old and old.to or nil, nil, { banned = set, skipped = set, onDone = onDone })
end

-- Recipes you don't want, on every character of this account (settings.neverSpells = { [spell] = true }): never a
-- step, like the ones left out on this character. -> the set the planner leaves out (nil: none)
function Pl.bannedFor(skill, charSet)
  local never = ns.settings().neverSpells
  local byDefault = Pl.defaultExcluded(skill)
  if not (never and next(never)) and not next(byDefault) then return charSet end
  local out = {}
  for k, v in pairs(charSet or {}) do out[k] = v end
  for spell in pairs(never or {}) do out[spell] = true end
  for spell in pairs(byDefault) do out[spell] = true end
  return out
end

-- Left out by default, for both factions, until allowed (settings.allowDiscolored): the Discolored healing potions.
-- Only a special trainer teaches them (Odd Child by the way down to the Deadmines, Apothecary Renferrel in The
-- Sepulcher), and some of them also come as a recipe item, so nothing else keeps them out. Every Alchemy recipe whose
-- name has "Discolored", from the data. -> { [spell] = true } ({} when allowed or another profession)
Pl.DEFAULT_EXCLUDE_NAME = "Discolored potions (special trainer)"
local discolored
function Pl.defaultExcluded(skill)
  if skill ~= 171 or ns.settings().allowDiscolored == true then return {} end
  if not discolored then
    discolored = {}
    for _, r in ipairs(ns.recipes(171) or {}) do
      if r.name and r.name:find("Discolored", 1, true) then discolored[r.spell] = true end
    end
  end
  return discolored
end

-- the recipes of a route that are left out by default now (a route planned by an older version): { spell, ... }
function Pl.excludedIn(route)
  local out = {}
  if not route then return out end
  local ex = Pl.defaultExcluded(route.skill)
  for _, st in ipairs(route.steps or {}) do
    if ex[st.spell] then out[#out + 1] = st.spell end
  end
  return out
end

-- The quests before the Discolored potions: Odd Child teaches them only after "My First Alchemy Set" and "My First Real
-- Potion" (Alliance), Quinn Yorick's line in Silverpine on the Horde side. That comes from the players' recordings
-- (the characters with Odd Child's trainer window had done both quests first), not from the game data. The chain and
-- what each quest asks for: ns.DATA.recipeQuests (EG Link, AllTheThings).
-- -> nil (the route has no Discolored step, or its chain is done), else { at = the first Discolored step,
--    quests = { { q, title, npc, who, map, x, y, needs = { { id, n } }, done } }, items = { [id] = n } (what the
--    open quests ask for that can be bought: on the AH list and the trip), farm = { { id, n, from = { { name, chance } } } } }
Pl.QUEST_CHAIN_ITEM = 4597 -- Recipe: Minor Discolored Healing Potion, the chain's reward
local function isDiscolored(r) return r and r.name and r.name:find("Discolored", 1, true) and true or false end
Pl.isDiscolored = isDiscolored
function Pl.questDone(q)
  local f = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or rawget(_G, "IsQuestFlaggedCompleted")
  return plain(try(f, q)) == true
end
function Pl.questChain(route, skillNow)
  if not (route and route.skill == 171 and route.steps) then return nil end
  local at
  for i, st in ipairs(route.steps) do
    if isDiscolored(Pl.recipe(route.skill, st.spell)) then at = i; break end
  end
  if not at or (skillNow and skillNow >= route.steps[at].to) then return nil end
  local by = ns.DATA.recipeQuests and ns.DATA.recipeQuests[Pl.QUEST_CHAIN_ITEM]
  local chain = by and by[route.side or ns.side()]
  if not chain then return nil end
  -- a Discolored recipe you know: the chain is behind you
  for _, r in ipairs(ns.recipes(171) or {}) do
    if isDiscolored(r) and Pl.knows(171, r.spell) then return nil end
  end
  local out = { at = at, side = route.side or ns.side(), quests = {}, items = {}, farm = {} }
  local open = 0
  local names = ns.DATA.questItems or {}
  for _, c in ipairs(chain) do
    local q = { q = c[1], title = c[2], npc = c[3], who = c[4], map = c[5], x = c[6], y = c[7], needs = {}, done = Pl.questDone(c[1]) }
    -- a giver the NPC list lacks (a quest-only NPC): added, so Map pins it
    if q.npc and q.npc ~= 0 and not ns.DATA.npcs[q.npc] and q.map and q.map ~= 0 then
      ns.DATA.npcs[q.npc] = { q.who, route.side or ns.side(), q.map, q.x, q.y, 0 }
    end
    local nd = c[8] or {}
    for k = 1, #nd, 2 do
      local id, n = nd[k], nd[k + 1]
      local e = { id = id, n = n, name = names[id] and names[id][1] or nil }
      q.needs[#q.needs + 1] = e
      if not q.done then
        if ns.DATA.items[id] then
          out.items[id] = (out.items[id] or 0) + n
        elseif names[id] and names[id][2] then
          e.from = {}
          for j = 2, #names[id], 2 do e.from[#e.from + 1] = { name = names[id][j], chance = names[id][j + 1] } end
          out.farm[#out.farm + 1] = e
        else
          e.handed = true -- a quest item the quest before gives you
        end
      end
    end
    if not q.done then open = open + 1 end
    out.quests[#out.quests + 1] = q
  end
  if open == 0 then return nil end
  return out
end

-- Never suggest these (one recipe, or all of a lone trainer's), then plan the rest of the route again from your skill
-- now to the same target. -> the job, or nil and why
function Pl.never(skill, spells, onDone)
  local s = ns.settings()
  s.neverSpells = s.neverSpells or {}
  for _, spell in ipairs(spells) do s.neverSpells[spell] = true end
  local old = Pl.saved(skill)
  local set = {}
  for k, v in pairs(EverlookCraftChar.skipped[skill] or {}) do set[k] = v end
  return Pl.calculateAsync(skill, old and old.to or nil, nil, { banned = set, skipped = set, onDone = onDone })
end

-- the recipes left out of this profession's routes: { spell, ... }
function Pl.skippedList(skill)
  local out = {}
  for spell in pairs(EverlookCraftChar and EverlookCraftChar.skipped and EverlookCraftChar.skipped[skill] or {}) do out[#out + 1] = spell end
  table.sort(out)
  return out
end

function Pl.recipe(skill, spell)
  local rs = ns.recipes(skill)
  return rs and rs.bySpell[spell]
end

-- do you know a recipe now: the last profession window, or the spell book (learned at a trainer since)
function Pl.knows(skill, spell)
  local _, _, rec = Pl.skillNow(skill)
  if rec and rec.known and rec.known[spell] then return true end
  return plain(try(IsPlayerSpell, spell)) == true
end

-- the step your skill is in now (the first not marked done that you haven't passed), its index
function Pl.currentStep(route, skillNow)
  local done = EverlookCraftChar.done[route.skill] or {}
  for i, st in ipairs(route.steps) do
    local passed = skillNow and skillNow >= st.to
    if not passed and not done[i] then return i, st end
  end
  return nil
end

-- Crafts left in a step from skill s: expected, and with its share of the route's 90% buffer (the share shrinks with
-- the variance still ahead). A route saved before the buffer was shared out falls back to the step's own 90%.
function Pl.craftsLeft(route, st, s)
  local r = Pl.recipe(route.skill, st.spell)
  if not s or s <= st.from or not r then return st.n, st.n90 end
  if not st.var then return ns.planner.craftsBetween(r, s, st.to) end
  local mean, var = ns.planner.meanVar(r, s, st.to)
  local n = math.ceil(mean - 1e-6)
  local extra = (st.extra or 0) * (st.var > 0 and var / st.var or 0)
  return n, math.max(n, math.ceil(mean + extra - 1e-6))
end

-- who makes an item for this route: nil (buy it), else the recipe. The player's pick (Pl.choice) first, then what the
-- route chose; "craft" on an item the route buys takes a recipe of this profession, else one your characters know.
function Pl.makerOf(route, id)
  local pick = Pl.choice(id)
  if pick == "buy" then return nil end
  for _, c in ipairs(route.crafted or {}) do
    if c.id == id then return Pl.recipe(route.skill, c.spell) or ns.recipeBySpell(c.spell) end
  end
  for _, tl in ipairs(route.tools or {}) do
    if tl.kind == "make" and tl.item == id and tl.spell then return Pl.recipe(route.skill, tl.spell) or ns.recipeBySpell(tl.spell) end
  end
  if pick == "craft" then return Pl.makerHere(route, id) or (ns.craftList and ns.craftList.knownMaker(id)) end
end

-- a recipe of the route's profession that makes an item and that you know or can learn reliably (the lowest first)
function Pl.makerHere(route, id)
  local best
  for _, r in ipairs(ns.recipes(route.skill) or {}) do
    if r.creates == id and (r.skip == nil or r.skip == "") and #r.mats > 0
        and (Pl.knows(route.skill, r.spell) or (r.tier[route.side or ns.side()] or 9) <= 2) then
      if not best or r.learn < best.learn then best = r end
    end
  end
  return best
end

-- does the route still need a tool: no item of it on any of your characters (tools are never used up)
local function toolMissing(tl)
  local tool = ns.DATA.tools and ns.DATA.tools[tl.key]
  for _, id in ipairs(tool and tool[2] or { tl.item }) do
    if (ns.stock.usable(id) or 0) > 0 then return false end
  end
  return true
end
Pl.toolMissing = toolMissing

-- What the rest of the route still needs (from your skill now): { [id] = n } for direct materials of the remaining
-- A step is done only when your skill has passed its end (v0.27.2). Marks saved by older versions on a step your
-- skill hasn't passed are cleared (with no route or no skill known yet, nothing changes). Returns how many.
function Pl.openEarlyMarks(skill)
  local c = EverlookCraftChar
  local marks, rt = c and c.done and c.done[skill], c and c.routes and c.routes[skill]
  if not marks then return 0 end
  local now = Pl.skillNow(skill)
  if not (rt and rt.steps and now) then return 0 end
  local n = 0
  for i in pairs(marks) do
    local st = rt.steps[i]
    if not (st and st.to and now >= st.to) then marks[i] = nil; n = n + 1 end
  end
  return n
end

-- crafts, intermediates (made, as the route or your pick says) with their own materials for the part you don't have,
-- and a tool you have none of.
function Pl.remaining(route, skillNow)
  local need, made = {}, {}
  local done = EverlookCraftChar.done[route.skill] or {}
  local buffer = ns.settings().buffer
  -- what you own of an intermediate covers it once: two steps that take bolts share the bolts you have
  local used = {}
  local function take(id, n, guard)
    local r = guard < 8 and Pl.makerOf(route, id)
    need[id] = (need[id] or 0) + n
    if r then
      local have = math.max(0, ns.stock.forRoute(id) - (used[id] or 0))
      used[id] = (used[id] or 0) + math.min(n, have)
      local short = math.max(0, n - have)
      local crafts = math.ceil(short / (r.yield or 1) - 1e-6)
      for _, mm in ipairs(ns.matsOf(r)) do take(mm[1], crafts * mm[2], guard + 1) end
    end
  end
  local lastTo
  local camps = {} -- camp features the steps ahead are crafted next to (a Fermenter): key -> the item that places it
  for i, st in ipairs(route.steps) do
    if not done[i] and not (skillNow and skillNow >= st.to) then
      lastTo = st.to
      local r = Pl.recipe(route.skill, st.spell)
      if r then
        local n, n90 = Pl.craftsLeft(route, st, skillNow and math.max(st.from, skillNow) or st.from)
        local crafts = buffer and n90 or n
        for _, m in ipairs(ns.matsOf(r)) do
          -- what earlier steps make feeds later ones first
          local want = crafts * m[2]
          local use = math.min(want, made[m[1]] or 0)
          if use > 0 then made[m[1]] = made[m[1]] - use end
          if want - use > 0 then take(m[1], want - use, 0) end
        end
        if r.creates and r.creates ~= 0 then made[r.creates] = (made[r.creates] or 0) + crafts * (r.yield or 1) end
        for _, key in ipairs(r.tools or {}) do
          local tool = ns.DATA.tools and ns.DATA.tools[key]
          if tool and tool[3] == 1 then camps[key] = tool[2][1] end
        end
      end
    end
  end
  -- what the quests before the Discolored potions ask for (Pl.questChain)
  local qc = Pl.questChain(route, skillNow)
  if qc then for id, n in pairs(qc.items) do take(id, n, 0) end end
  -- tools for the steps still ahead
  for _, tl in ipairs(route.tools or {}) do
    if lastTo and tl.item and (tl.kind == "make" or tl.kind == "buy") and toolMissing(tl) then take(tl.item, 1, 0) end
    if tl.camp then camps[tl.key] = nil end
  end
  -- one of each camp feature you have none of (also on a route planned before the data had them)
  for key, item in pairs(camps) do
    if item and toolMissing({ key = key, item = item }) then take(item, 1, 0) end
  end
  return need
end

---------------------------------------------------------------------------------------------------------------------
-- The shopping list

-- the nearest vendor of an item for your side: npc id, its name, zone
function Pl.vendorOf(id)
  local it = ns.DATA.items[id]
  if not (it and it[7] and #it[7] > 0) then return nil end
  local npc, _, zone = ns.map.nearest(it[7])
  if not npc then return nil end
  return npc, ns.DATA.npcs[npc][1], zone
end

-- what crafting one costs: its materials at today's prices / its yield; nil when a material has no price
function Pl.craftUnit(r)
  local c = 0
  for _, m in ipairs(ns.matsOf(r)) do
    local p = ns.prices.unit(m[1])
    if not p then return nil end
    c = c + p * m[2]
  end
  return c / (r.yield or 1)
end

--[[ The shopping list of a route from skill s on:
  items = { { id, need, have, short, price, how ("ah" | "vendor" | nil: no price), cost (of the short part),
              make (recipe: you make it), craftU, buyU (both prices of an item you can make or buy), buying (your pick) } }
          sorted: auction house, vendors, no price, then what you make; by name in each
  learn = { { spell, r, item (pattern), price, how ("vendor" | "ah" | "trainer" | "teacher"), at } }: recipes to learn
  train = { { tr, fee } }: ranks still to train
  total, unpriced (how many have no price), buyCount (items to buy) ]]
function Pl.shopping(route, s)
  local out = { items = {}, learn = {}, train = {}, total = 0, unpriced = 0, buyCount = 0 }
  if not route then return out end
  local need = Pl.remaining(route, s)
  for id, n in pairs(need) do
    local have = ns.stock.forRoute(id)
    local e = { id = id, need = n, have = math.min(have, n), short = math.max(0, n - have) }
    e.make = Pl.makerOf(route, id)
    local price, how = ns.prices.unit(id)
    if e.make then
      e.craftU = Pl.craftUnit(e.make)
      e.buyU = price
      e.buyHow = how
    else
      e.price, e.how = price, how
      if e.short > 0 then
        out.buyCount = out.buyCount + 1
        if price then e.cost = price * e.short; out.total = out.total + e.cost else out.unpriced = out.unpriced + 1 end
      end
    end
    out.items[#out.items + 1] = e
  end
  -- an item the route makes and that is for sale is a choice (e.buyU); one it buys but could make, too (e.buying)
  -- and an item bought that you could make in this profession: offered the other way round
  for _, e in ipairs(out.items) do
    if not e.make then
      local r = Pl.makerHere(route, e.id)
      if r then e.buying, e.craftU, e.makeR = true, Pl.craftUnit(r), r end
    end
  end
  local order = { ah = 1, vendor = 2 }
  local function rank(e) return e.make and 4 or order[e.how] or 3 end
  table.sort(out.items, function(x, y)
    if rank(x) ~= rank(y) then return rank(x) < rank(y) end
    return (ns.itemInfo(x.id)) < (ns.itemInfo(y.id))
  end)
  -- recipes still to learn, once each, for the steps ahead
  local done, seen = EverlookCraftChar.done[route.skill] or {}, {}
  for i, st in ipairs(route.steps) do
    if not done[i] and not (s and s >= st.to) and not seen[st.spell] then
      seen[st.spell] = true
      local r = Pl.recipe(route.skill, st.spell)
      if r and not st.known and not Pl.knows(route.skill, st.spell) and not r.auto then
        local pattern = r.item and r.item ~= 0 and not r.trained
        local e = { spell = st.spell, r = r, at = st.from }
        if pattern then
          e.item = r.item
          e.price = st.patternPrice
          e.how = ((r.tier[route.side or ns.side()] or 9) <= 2 or st.rep) and "vendor" or "ah"
        elseif r.trained or r.fee then
          e.price, e.how = st.fee or r.fee, "trainer"
        else
          e.how = "teacher"
        end
        if e.price then out.total = out.total + e.price elseif e.how ~= "teacher" then out.unpriced = out.unpriced + 1 end
        out.learn[#out.learn + 1] = e
      end
    end
  end
  local _, max = Pl.skillNow(route.skill)
  for _, tr in ipairs(route.trainings or {}) do
    if not (max and max >= tr.newCap) then
      out.train[#out.train + 1] = { tr = tr, fee = tr.fee }
      if tr.fee then out.total = out.total + tr.fee else out.unpriced = out.unpriced + 1 end
    end
  end
  return out
end

--[[ The one question before anything is bought: everything at the auction house, or vendors for what they sell
cheaper, with the trips counted. For the rest of the route from skill s; pats: the guide's patterns (Sources.cost).
-> { ah = { total, only = { { id, n, npc } } (what the AH has none of: from a vendor either way) },
     vendor = { total, goods, travel (your time in copper), minutes, stops },
     saves (copper the vendor route saves after travel; negative: it costs more), pick ("ah" | "vendor") } ]]
Pl.STOP_MIN = 3 -- minutes for a vendor in your city (walk there, buy)
function Pl.tripChoice(route, s, pats)
  local keep = ns.routeVendorStops
  local per10 = math.max(0, tonumber(ns.settings().timeGold) or 1) * 10000
  local home = ns.sources.home(route.side or ns.side())
  local out = { ah = { total = 0, only = {} }, vendor = { total = 0, goods = 0, travel = 0, minutes = 0, stops = 0 } }
  out.unpriced = 0
  local function goods(vs)
    ns.routeVendorStops = vs
    local shop = Pl.shopping(route, s)
    if not vs then for _, e in ipairs(shop.items) do if not e.make and e.short > 0 and not e.cost then out.unpriced = out.unpriced + 1 end end end
    local sum, stops = 0, {}
    for _, e in ipairs(shop.items) do
      if not e.make and e.short > 0 and e.cost then
        sum = sum + e.cost
        if e.how == "vendor" then
          local npc = Pl.vendorOf(e.id)
          stops[npc or 0] = true
          if not vs then out.ah.only[#out.ah.only + 1] = { id = e.id, n = e.short, npc = npc } end
        end
      end
    end
    return sum, stops
  end
  local ok, err = pcall(function()
    local ahGoods = goods(false)
    local vGoods, vStops = goods(true)
    out.ah.total, out.vendor.goods = ahGoods, vGoods
    for npc in pairs(vStops) do
      local m = npc ~= 0 and ns.sources.minutesFrom(home, npc) or nil
      out.vendor.minutes = out.vendor.minutes + ((m and m > 0) and m or Pl.STOP_MIN)
      out.vendor.stops = out.vendor.stops + 1
    end
    for _, c in ipairs(pats or {}) do
      if not c.owned then
        local ahP = c.ah and c.ahState ~= "bop" and c.ah.price or nil
        out.ah.total = out.ah.total + (ahP or c.vprice or 0)
        if not ahP and c.vendor then out.ah.only[#out.ah.only + 1] = { id = c.item, n = 1, npc = c.vendor } end
        -- the vendor route: its vendor and the way there when that comes to less than the AH price
        local walk = c.vendor and ((c.vprice or 0) + math.floor((c.minutes or 0) / 10 * per10 + 0.5)) or nil
        if walk and (not ahP or walk < ahP) then
          out.vendor.goods = out.vendor.goods + (c.vprice or 0)
          out.vendor.minutes = out.vendor.minutes + ((c.minutes or 0) > 0 and c.minutes or Pl.STOP_MIN)
          out.vendor.stops = out.vendor.stops + 1
        else
          out.vendor.goods = out.vendor.goods + (ahP or c.vprice or 0)
        end
      end
    end
  end)
  ns.routeVendorStops = keep
  if not ok then error(err, 0) end
  out.vendor.travel = math.floor(out.vendor.minutes / 10 * per10 + 0.5)
  out.vendor.total = out.vendor.goods + out.vendor.travel
  out.saves = out.ah.total - out.vendor.total
  out.pick = out.saves > 0 and "vendor" or "ah"
  return out
end

--[[ What the rest of a route needs, grouped by where you get it (the planner's "What you need"):
  ah      = { items, total, unpriced }       auction house, and what has no price at all (a scan may find it)
  vendors = { list = { { npc, name, zone, items, total } }, total }   one entry per vendor (the nearest that sells it)
  make    = { items }                        what you make yourself (bolts ...)
  learn   = { trainer = { names, list, total, unknown }, patterns = { list, total, unknown }, ranks = { list, total, unknown },
              teacher = { list }, total, count }
  have    = { items }                        what you already have all of
  totals  = { ah, vendors, trainers (recipes and ranks), patterns }, total: the same as Pl.shopping's total
Items are Pl.shopping's entries. ]]
function Pl.needs(route, s, shop)
  -- one source of truth with the guide's Prep: which alts' items are fetched and which are bought instead ("Not worth
  -- fetching") is the guide's fetch plan (St.skip); worked out here too, so the planner's list and the AH list never
  -- count an alt's stock the guide buys instead (9 Mageroyal on an alt, not worth logging on for: 44 on the list, not 35)
  if not shop then Pl.fetchPlanFor(route, s) end
  shop = shop or Pl.shopping(route, s)
  local g = {
    ah = { items = {}, total = 0, unpriced = 0 }, vendors = { list = {}, total = 0 }, make = { items = {} },
    learn = { trainer = { names = {}, list = {}, total = 0, unknown = 0 }, patterns = { list = {}, total = 0, unknown = 0 },
      ranks = { list = {}, total = 0, unknown = 0 }, teacher = { list = {} }, total = 0, count = 0 },
    have = { items = {} },
  }
  local byVendor = {}
  for _, e in ipairs(shop.items) do
    if e.make then
      g.make.items[#g.make.items + 1] = e
    elseif e.short <= 0 then
      g.have.items[#g.have.items + 1] = e
    elseif e.how == "vendor" then
      local npc, name, zone = Pl.vendorOf(e.id)
      local key = npc or 0
      local v = byVendor[key]
      if not v then
        v = { npc = npc, name = name or "Vendor unknown", zone = zone, items = {}, total = 0 }
        byVendor[key] = v
        g.vendors.list[#g.vendors.list + 1] = v
      end
      v.items[#v.items + 1] = e
      v.total = v.total + (e.cost or 0)
      g.vendors.total = g.vendors.total + (e.cost or 0)
    else
      g.ah.items[#g.ah.items + 1] = e
      if e.cost then g.ah.total = g.ah.total + e.cost else g.ah.unpriced = g.ah.unpriced + 1 end
    end
  end
  table.sort(g.vendors.list, function(a, b) return a.total > b.total end)
  -- the dearest first (what has no price last): what moves the total is on top
  table.sort(g.ah.items, function(a, b)
    if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
    if a.cost and b.cost and a.cost ~= b.cost then return a.cost > b.cost end
    return (ns.itemInfo(a.id) or "") < (ns.itemInfo(b.id) or "")
  end)
  local L = g.learn
  for _, l in ipairs(shop.learn) do
    L.count = L.count + 1
    local bucket = l.how == "trainer" and L.trainer or l.how == "teacher" and L.teacher or L.patterns
    bucket.list[#bucket.list + 1] = l
    if l.how == "trainer" then L.trainer.names[#L.trainer.names + 1] = l.r.name end
    if l.how ~= "teacher" then
      if l.price then bucket.total = bucket.total + l.price else bucket.unknown = bucket.unknown + 1 end
    end
  end
  for _, t in ipairs(shop.train) do
    L.ranks.list[#L.ranks.list + 1] = t
    if t.fee then L.ranks.total = L.ranks.total + t.fee else L.ranks.unknown = L.ranks.unknown + 1 end
  end
  L.total = L.trainer.total + L.patterns.total + L.ranks.total
  g.totals = { ah = g.ah.total, vendors = g.vendors.total, trainers = L.trainer.total + L.ranks.total, patterns = L.patterns.total }
  g.total = g.totals.ah + g.totals.vendors + g.totals.trainers + g.totals.patterns
  g.shop = shop
  return g
end

--[[ Make or buy, for an item that can be either (a shopping entry with e.make and a price, or one bought that you
could make: e.buying). The same two lines everywhere (planner, guide, tooltips), buy first:
  { buy = { label = "Buy 258 from the AH", total, each }, make = { label = "Make 258 yourself", total, each, of = "3 Wool Cloth" },
    chosen = "buy" | "make", verdict = "Making saves 4g 46s in total" | "Buying chosen: ..." }
n: how many (default: what is still short, else what the route needs). nil when it isn't a choice. ]]
function Pl.makeBuy(e, route, n)
  if not e then return nil end
  local r = e.make or e.makeR
  local buyU, craftU = e.make and e.buyU or e.price, e.craftU
  if not r or not buyU then return nil end
  n = n or (e.short and e.short > 0 and e.short) or e.need or 1
  local vnpc = (e.make and e.buyHow or e.how) == "vendor" and Pl.vendorOf(e.id) or nil
  local how = (e.make and e.buyHow or e.how) == "vendor" and (vnpc and ns.sources.npcAt(vnpc) or "vendor unknown") or "the AH"
  local out = { chosen = e.make and "make" or "buy", n = n }
  out.buy = { label = ("Buy %d from %s"):format(n, how), each = buyU, total = buyU * n }
  local of = {}
  for _, m in ipairs(ns.matsOf(r)) do of[#of + 1] = ("%d %s"):format(m[2], (ns.itemInfo(m[1])) or ("item " .. m[1])) end
  local per = (r.yield or 1) > 1 and (" (makes %d)"):format(r.yield) or ""
  out.make = { label = ("Make %d yourself"):format(n), each = craftU, total = craftU and craftU * n or nil, of = table.concat(of, ", ") .. per }
  local save = craftU and (buyU - craftU) * n or nil
  local pick = Pl.choice(e.id)
  local crafts = math.ceil(n / (r.yield or 1) - 1e-6)
  if out.chosen == "buy" then
    if not save then out.verdict = "Buying chosen: a material to make it has no price"
    elseif save <= 0 then out.verdict = ("Buying saves %s in total"):format(ns.money(-save))
    else
      local skill = route and Pl.skillNow(route.skill)
      local tc = Pl.timeCost()
      local secs = crafts * Pl.castTime(r.spell)
      local why
      if pick == "buy" then why = "your pick (Make instead switches)"
      elseif skill and r.learn and r.learn > skill then why = ("you can't make it yet, learned at %d"):format(r.learn)
      elseif tc and tc(r) * crafts >= save then why = ("saves %s of crafting at your time value"):format(Pl.timeText(secs))
      else why = ("making saves only %s for %d crafts (%s)"):format(ns.money(save), crafts, Pl.timeText(secs)) end
      out.verdict = ("Making would save %s; buying chosen: %s"):format(ns.money(save), why)
    end
  else
    if not save then out.verdict = "Making chosen: a material has no price"
    elseif save >= 0 then out.verdict = ("Making saves %s in total"):format(ns.money(save))
    else
      local why = pick == "craft" and "your pick (Buy instead switches)" or "the crafts give skill points on the way"
      out.verdict = ("Buying would save %s; making chosen: %s"):format(ns.money(-save), why)
    end
  end
  return out
end

-- Add what the route still needs from the auction house to EverlookDB Auctions' shopping list (else Auctionator's),
-- named "<Profession> skill-up", with what the plan counted on: per item { count, each, at } and for the list
-- { total, at, source, openCmd, char, reason }, so the list says where it came from and what it was meant to cost.
-- report(ok, msg) is called with the outcome. Returns what L.sendList returns.
Pl.SOURCE = "EverlookDB Crafting \194\183 Skill-up planner"
-- St.skip for a route, as the guide's Prep decides it (GuideWindow's G.trips sets it)
function Pl.fetchPlanFor(route, s)
  if not (route and route.steps and ns.guide and ns.guide.trips) then return end
  local ok, err = pcall(ns.guide.trips, route, s or Pl.skillNow(route.skill))
  if not ok and ns.debug then ns.debug("fetch plan: " .. tostring(err)) end
end

function Pl.sendNeeds(route, report, seen)
  if not route then return false, "no route" end
  local g = Pl.needs(route, (Pl.skillNow(route.skill)))
  local items = {}
  for _, e in ipairs(g.ah.items) do
    items[#items + 1] = { e.id, e.short, planned = { count = e.short, each = e.price, at = route.at } }
  end
  local me = ns.me and ns.me() or {}
  local plan = {
    total = g.ah.total, at = route.at, sentAt = time(), source = Pl.SOURCE, openCmd = "/ecraft plan",
    char = me.name and (me.name .. (me.realm and ("-" .. me.realm) or "")) or nil,
    reason = ("%s %d to %d"):format(ns.profName(route.skill), route.from, route.to),
  }
  local name = ns.profName(route.skill) .. " skill-up"
  if seen then seen(items, g.ah.total) end
  local function said(ok, msg, saved)
    if report then report(ok, ok and ns.shoppingSaid(#items, saved or name, msg) or ("couldn't send the list: " .. tostring(msg)), saved or name) end
  end
  local ok, msg, saved = ns.craftList.sendList(name, items, said, nil, plan)
  if ok ~= nil then said(ok, msg, saved) end
  return ok, msg, items, plan
end

-- the shopping list's items for the auction house: { { id, n } } (what you still have to buy there, plus what has no
-- price at all: a scan may find it)
function Pl.auctionItems(shop)
  local items = {}
  for _, e in ipairs(shop.items) do
    if not e.make and e.short > 0 and e.how ~= "vendor" then
      items[#items + 1] = { e.id, e.short }
    end
  end
  return items
end
