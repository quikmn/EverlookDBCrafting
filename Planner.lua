-- The Skill-Up planner: the cheapest reliable route from your skill to a target. Pure Lua (no game calls), so the
-- tests run it offline and check it against the site's own route code (everlookdb.com/professions).
--
-- The route follows the site's rule for every professions guide, in this order (the site's web/route.js):
--   1. every step must reliably give its skill-ups: a recipe you know, or one you can learn now for your faction
--      (trainer, a one-off teacher outside a dungeon, a vendor pattern). Dungeon, drop, quest and unknown recipes are
--      never in it (with "Patterns from the auction house" on, a drop whose pattern is up for sale today is); a vendor
--      pattern behind a reputation only once you have that standing (o.repOk; the site, not knowing you, never does).
--      Orange recipes first (always a point), then yellow; a yellow one replaces an orange one only when the orange
--      one would cost more than P.ORANGE_WORTH times as much per point. Green only when nothing orange or yellow
--      exists at that skill, and the step says so (st.green);
--   2. then the cheapest per skill point, in gold at today's prices, less what the craft reliably gets back
--      (o.back: its vendor price, or selling a good that trades at the auction house);
--   3. two that cost about the same (within P.NEAR per point): the one whose product is worth more (o.worth);
--   4. a step sticks with the recipe in hand unless another of the same colour is clearly cheaper, so steps stay long.
-- The skill-up chance is the classic one: orange always, yellow to green (gray - skill) / (gray - yellow), gray never.
-- One-time costs (a pattern, a trainer fee) are then weighed by trying the route without each such recipe and keeping
-- whichever is cheaper, as long as it has no more yellow or green points.
-- Crafts the route must make anyway (a material of a later step it makes rather than buys: Bolts of Silk Cloth for
-- the silk shirts) are skill-ups too: their cost is already in the steps that use them, so while one is still owed
-- it costs nothing in the rule above and wins at every skill where it gives a point by colour (orange, then yellow;
-- green only by rule 1). So they are made as soon as they are learnable, and paid-for crafts fill only the points
-- they leave. How many are owed (P.demand) depends on the route, so the route is made again until it stays the same.
-- A cooldown recipe (Mooncloth) is never one; what you own of the material is used first.
local _, ns = ...
ns = ns or {}

local P = {}
ns.planner = P

P.CAP = 300
P.STRETCH = 30            -- nothing learnable yet: assume the trainer teaches the next recipe up to 30 points early
P.BREAKS = { [75] = true, [150] = true, [225] = true }
P.Z90 = 1.2816            -- the 90% point of the normal distribution
P.MAIN_TIER = 2
P.NEAR = 0.12             -- "about the same" cost per skill point
P.STICK = 0.15            -- a step keeps its recipe unless another of the same colour is more than this much cheaper
P.ORANGE_WORTH = 2        -- orange before yellow, up to this many times the yellow cost per point
local EPS = 1e-9
local COLORS = { "orange", "yellow", "green" }
local FACTOR = { [0] = 1, [1] = 1.1, [2] = 1.6, [3] = 4 }
local COOLDOWN = 1000
local INF = math.huge

function P.tierFactor(t) return FACTOR[t] or INF end

-- the chance that one craft of r raises skill s
function P.chance(r, s)
  if s < r.learn or s >= r.gray then return 0 end
  if s < r.yellow then return 1 end
  return math.min(1, math.max(0, (r.gray - s) / (r.gray - r.yellow)))
end

-- The cost of one unit of each material: its price, or crafting it from a recipe of the pool when that is cheaper
-- (a recipe that needs a cooldown is bought, not made). base(id) -> { e = copper, gold = copper, est = bool }.
-- Same algorithm as the site's analyse(): the memo keeps only answers made outside a loop.
-- choice(id) (optional): "buy" never crafts it, "craft" crafts it even when buying is cheaper (the player's pick).
P.CRAFT_MARGIN = 0.9
P.BULK_MARGIN = 0.6
-- ... or at the usual margin when it saves at least this much on each one (5s: a Bolt of Mageweave made for 1g 75s
-- instead of 1g 97s is worth the crafts; 3 scraps for 63c instead of an 84c leather is not)
P.BULK_SAVE = 500

local function costing(pool, base, matsOf, choice, hassle)
  local makers = {}
  for _, r in ipairs(pool) do
    if r.creates and r.creates ~= 0 and r.skip ~= "unavailable" and r.skip ~= "missing" and #matsOf(r) > 0 then
      makers[r.creates] = makers[r.creates] or {}
      table.insert(makers[r.creates], r)
    end
  end
  local memo, stack, depth = {}, {}, 0
  local function cost(id)
    if memo[id] then return memo[id] end
    local b = base(id)
    local best = { e = b.e, gold = b.gold, est = b.est, via = nil }
    local pick = choice and choice(id)
    local forced = pick == "craft"
    if makers[id] and not stack[id] and pick ~= "buy" then
      stack[id], depth = true, depth + 1
      for _, r in ipairs(makers[id]) do
        if r.skip ~= "cooldown" then
          local e, gold, est = 0, 0, false
          for _, m in ipairs(matsOf(r)) do
            local x = cost(m[1])
            e, gold, est = e + x.e * m[2], gold + x.gold * m[2], est or x.est
          end
          e = e / r.yield
          -- crafting a material yourself must save real money: a few coppers aren't worth hundreds of extra crafts. When it
          -- takes more items than it makes (3 scraps for 1 leather), that's 3x the mail, bag space and vendor trips: much more
          local items = 0
          for _, m in ipairs(matsOf(r)) do items = items + m[2] end
          local margin = not hassle and 1 or items > r.yield and P.BULK_MARGIN or P.CRAFT_MARGIN
          local worth = e < best.e * margin
            or (hassle and items > r.yield and e < best.e * P.CRAFT_MARGIN and best.e - e >= P.BULK_SAVE)
          if worth or (forced and not best.via) then best = { e = e, gold = gold / r.yield, est = est, via = r } end
        end
      end
      stack[id], depth = nil, depth - 1
    end
    if depth == 0 then memo[id] = best end
    return best
  end
  return cost
end
P.costing = costing

function P.colorAt(r, s)
  return s < r.yellow and "orange" or s < r.green and "yellow" or "green"
end

-- The recipe for skill point s (the site's pickAt): recipe, colour, chance; nil when nothing gives a point.
-- Scratch lists for pickAt (it runs hundreds of thousands of times in one plan: no tables made per call). Per
-- colour: recipes, chances and scores in the order of `usable`.
local scratch = {}
for _, color in ipairs(COLORS) do scratch[color] = { r = {}, c = {}, score = {}, n = 0 } end
local abs = math.abs

function P.pickAt(usable, s, costOf, worthOf, prev)
  local O, Y, G = scratch.orange, scratch.yellow, scratch.green
  O.n, Y.n, G.n = 0, 0, 0
  local lowO, lowY, lowG = INF, INF, INF
  for i = 1, #usable do
    local r = usable[i]
    -- P.chance and P.colorAt, inline
    if s >= r.learn and s < r.gray then
      local c, l
      if s < r.yellow then c, l = 1, O
      else
        c = (r.gray - s) / (r.gray - r.yellow)
        if c > 1 then c = 1 elseif c < 0 then c = 0 end
        l = s < r.green and Y or G
      end
      if c > 0 then
        local score = costOf(r) / c
        if score < INF then
          local n = l.n + 1
          l.n, l.r[n], l.c[n], l.score[n] = n, r, c, score
          if l == O then if score < lowO then lowO = score end
          elseif l == Y then if score < lowY then lowY = score end
          elseif score < lowG then lowG = score end
        end
      end
    end
  end
  for k = 1, 3 do
    local color = COLORS[k]
    local l = scratch[color]
    local best = k == 1 and lowO or k == 2 and lowY or lowG
    -- orange comes first, but not at any price
    local skip = l.n == 0 or (k == 1 and Y.n > 0 and best > lowY * P.ORANGE_WORTH + EPS)
    if not skip then
      local R, C, S = l.r, l.c, l.score
      if prev then
        for i = 1, l.n do
          if R[i] == prev and S[i] <= best * (1 + P.STICK) + EPS then return prev, color, C[i] end
        end
      end
      local pr, pc, ps, pl
      local near = best * (1 + P.NEAR) + EPS
      for i = 1, l.n do
        local score = S[i]
        if score <= near then
          local r, c = R[i], C[i]
          local left = score - math.max(0, worthOf and worthOf(r) or 0) / c
          if not pr or left < pl - EPS
            or (abs(left - pl) <= EPS and (score < ps - EPS
              or (abs(score - ps) <= EPS and r.yellow > pr.yellow))) then
            pr, pc, ps, pl = r, c, score, left
          end
        end
      end
      return pr, color, pc
    end
  end
  return nil
end

-- The site's buildGuide: steps, the skill the route stalls at (nil: it reaches `to`), and how many points of each
-- colour it has ({ orange, yellow, green }).
-- need ({ [recipe] = crafts }, optional): crafts the route makes anyway (P.demand). Until they are used up they cost
-- nothing, so they win wherever they give a point; a step of them has st.sunk (those crafts) and st.need.
-- The recipes that give a point at each skill from..to-1, in the order of `usable` (a recipe outside learn..gray
-- never does, so pickAt over these picks exactly what it picks over all of them). Kept per usable list: the
-- rounds of P.guideWithNeeds walk the same one.
local activeCache = setmetatable({}, { __mode = "k" })
local function activeLists(usable, from, to)
  local c = activeCache[usable]
  if c and c.from <= from and c.to >= to then return c.lists end
  local lists = {}
  for s = from, to - 1 do lists[s] = {} end
  for _, r in ipairs(usable) do
    for s = math.max(from, r.learn), math.min(to - 1, r.gray - 1) do
      local l = lists[s]
      l[#l + 1] = r
    end
  end
  activeCache[usable] = { from = from, to = to, lists = lists }
  return lists
end

-- Progress and yielding, for a plan worked out a little per frame (Plans.lua). Set for one P.plan run
-- (P.plan's o.pulse and o.progress): pulse() is called once per skill point the planner walks and may yield;
-- progress.frac goes from 0 to 1 and progress.s is the skill point being looked at.
local run = nil
local function mark(frac, s)
  if not run then return end
  local p = run.progress
  if p then
    if frac > p.frac then p.frac = frac end
    if s then p.s = s end
  end
  if run.pulse then run.pulse() end
end

function P.guide(usable, costOf, from, to, worthOf, need, lo, hi)
  local points, prev, stall = {}, nil, nil
  local count = { orange = 0, yellow = 0, green = 0 }
  local owed = {}
  if need then for r, n in pairs(need) do owed[r] = n end end
  local pickCost = need and function(r) if (owed[r] or 0) > EPS then return 0 end return costOf(r) end or costOf
  local active = activeLists(usable, from, to)
  lo, hi = lo or 0, hi or 0
  local span = to - from
  for s = from, to - 1 do
    if run then mark(lo + (hi - lo) * (s - from) / span, s) end
    local here = active[s]
    -- an owed craft that is orange or yellow here comes before anything paid for (a free filler included: the owed
    -- one's points are lost once it turns gray); green ones only by rule 1, below
    local best, color, c
    if need then
      local mine = {}
      for _, r in ipairs(here) do
        if (owed[r] or 0) > EPS and P.chance(r, s) > 0 and P.colorAt(r, s) ~= "green" then mine[#mine + 1] = r end
      end
      if #mine > 0 then best, color, c = P.pickAt(mine, s, costOf, worthOf, prev) end
    end
    if not best then best, color, c = P.pickAt(here, s, pickCost, worthOf, prev) end
    local early = false
    if not best then
      for _, r in ipairs(usable) do
        if not (s >= r.learn or s >= r.gray or r.yellow - s > P.STRETCH) then
          if not best or r.learn < best.learn or (r.learn == best.learn and costOf(r) < costOf(best)) then best = r end
        end
      end
      early = best ~= nil
      if best then color, c = P.colorAt(best, s), 1 end
    end
    if not best then stall = s break end
    local sunk = 0
    if not early and (owed[best] or 0) > EPS then
      sunk = math.min(1 / c, owed[best])
      owed[best] = owed[best] - 1 / c
    end
    points[#points + 1] = { s = s, r = best, chance = c, early = early, color = color, sunk = sunk }
    count[color] = count[color] + 1
    prev = best
  end
  local steps = {}
  for _, pt in ipairs(points) do
    local last = steps[#steps]
    if last and last.r == pt.r and not P.BREAKS[pt.s] then
      last.to = pt.s
      last.crafts = last.crafts + 1 / pt.chance
      last.var = last.var + (1 - pt.chance) / (pt.chance * pt.chance)
      last.early = last.early or pt.early
      last.green = last.green or pt.color == "green"
      last.sunk = last.sunk + pt.sunk
    else
      steps[#steps + 1] = { from = pt.s, to = pt.s, r = pt.r, crafts = 1 / pt.chance,
        var = (1 - pt.chance) / (pt.chance * pt.chance), early = pt.early, green = pt.color == "green", sunk = pt.sunk }
    end
  end
  for _, st in ipairs(steps) do
    st.need = st.sunk > 0 or nil
    st.n = math.ceil(st.crafts - 1e-6)
    -- crafts owed anyway (whole ones) are already paid for in the steps that use what they make
    st.owed = math.min(st.n, math.ceil(st.sunk - 1e-6))
    st.n90 = math.max(st.n, math.ceil(st.crafts + P.Z90 * math.sqrt(st.var) - 1e-6))
  end
  return steps, stall, count
end

-- The crafts a route must make anyway (the site's demandOf): { [recipe] = crafts } for every material of its steps
-- that is made rather than bought (cost(id).via), and for what those are made of. What a step of the recipe itself
-- already counts as owed (st.owed) is not counted again; what you own of a material (owned) is used first.
P.NEED_ROUNDS = 6
function P.demand(steps, cost, matsOf, owned)
  local need, left = {}, {}
  local function take(id, n, guard)
    local via = cost(id).via
    if not via or via.skip == "cooldown" or guard >= 12 then return end
    if owned and (owned[id] or 0) > 0 then
      if left[id] == nil then left[id] = owned[id] end
      local use = math.min(n, left[id])
      left[id], n = left[id] - use, n - use
      if n <= EPS then return end
    end
    local crafts = math.ceil(n / via.yield - 1e-6)
    need[via] = (need[via] or 0) + crafts
    for _, m in ipairs(matsOf(via)) do take(m[1], crafts * m[2], guard + 1) end
  end
  for _, st in ipairs(steps) do
    local k = st.n - (st.owed or 0)
    if k > EPS then
      for _, m in ipairs(matsOf(st.r)) do take(m[1], k * m[2], 0) end
    end
  end
  return need
end

local function sameNeed(a, b)
  for r, n in pairs(a) do if (b[r] or 0) ~= n then return false end end
  for r, n in pairs(b) do if (a[r] or 0) ~= n then return false end end
  return true
end

-- P.guide with the crafts it owes: made, their demand worked out, made again until the demand stays the same
-- a demand as a string, to see one come round again (the rounds can swing between two demands)
local function needKey(need)
  local parts = {}
  for r, n in pairs(need) do parts[#parts + 1] = tostring(r.spell) .. "=" .. ("%.17g"):format(n) end
  table.sort(parts)
  return table.concat(parts, ",")
end

function P.guideWithNeeds(usable, costOf, from, to, worthOf, cost, matsOf, owned, lo, hi)
  lo, hi = lo or 0, hi or 0
  local need = {}
  -- the first pass gets half the span, each round after it half of what is left
  local mid = lo + (hi - lo) / 2
  local steps, stall, count = P.guide(usable, costOf, from, to, worthOf, nil, lo, mid)
  local seen = {}
  for _ = 1, P.NEED_ROUNDS do
    local next = P.demand(steps, cost, matsOf, owned)
    if sameNeed(next, need) then break end
    need = next
    -- P.guide gives the same answer for the same demand: a demand seen before is not walked again
    local key = needKey(need)
    local done = seen[key]
    local a = mid
    mid = mid + (hi - mid) / 2
    if done then
      steps, stall, count = done[1], done[2], done[3]
      mark(mid)
    else
      steps, stall, count = P.guide(usable, costOf, from, to, worthOf, need, a, mid)
      seen[key] = { steps, stall, count }
    end
  end
  mark(hi)
  return steps, stall, count, need
end

-- The expected crafts and their variance from skill a to b with recipe r (each skill point a geometric draw).
function P.meanVar(r, a, b)
  local mean, var = 0, 0
  for s = a, b - 1 do
    local p = P.chance(r, s)
    if p <= 0 then p = 1 end
    mean, var = mean + 1 / p, var + (1 - p) / (p * p)
  end
  return mean, var
end

-- Crafts expected (and at 90%) to go from skill a to b with recipe r, on its own: the remaining part of a step.
function P.craftsBetween(r, a, b)
  local mean, var = P.meanVar(r, a, b)
  return math.ceil(mean - 1e-6), math.max(math.ceil(mean - 1e-6), math.ceil(mean + P.Z90 * math.sqrt(var) - 1e-6))
end

-- The 90% buffer of a whole route: enough crafts to reach the target 9 times out of 10 (the sum of every step's
-- draws, normal approximation), shared out over the steps by their variance, so an orange step gets none and the
-- route doesn't pay for a 90% margin on every single step. Sets st.extra (crafts on top of the mean) and st.n90.
function P.spreadBuffer(steps)
  local total = 0
  for _, st in ipairs(steps) do total = total + (st.var or 0) end
  local buffer = P.Z90 * math.sqrt(total)
  for _, st in ipairs(steps) do
    st.extra = total > 0 and buffer * (st.var or 0) / total or 0
    st.n90 = math.max(st.n, math.ceil(st.crafts + st.extra - 1e-6))
  end
  return buffer
end

-- What a recipe takes to learn for this plan: nil when it can't be in the route at all.
-- Known recipes always can (and cost nothing more). Otherwise tier <= 2 for your side, a vendor pattern only with
-- that switch on, a tier-3 recipe only when its pattern is for sale on the auction house and that switch is on.
local function repPattern(r, o)
  return (r.tier[o.side] or 9) == 3 and r.why and r.why[o.side] == "rep" and r.item and r.item ~= 0
    and o.repOk and o.repOk(r) and o.patternPrice and o.patternPrice(r) or nil
end
P.repPattern = repPattern

local function learnable(r, o)
  if o.known and o.known[r.spell] then return 0, 0 end
  if r.needsCd then return nil end
  -- a vendor pattern behind a reputation you already have (o.repOk): as good as any vendor pattern
  local rp = repPattern(r, o)
  if rp then
    -- o.repTravel (one AH trip): its vendor's trip is weighed too, as for a gold vendor's pattern
    local way = o.repTravel and o.travel and o.oneTime ~= false and o.travel(r) or 0
    return 1, rp + (r.fee or 0) + way, nil, way
  end
  local t = r.tier[o.side] or 9
  if t <= P.MAIN_TIER then
    local pattern = r.item and r.item ~= 0 and not r.trained and not r.auto
    if pattern and o.vendorPatterns == false then return nil end
    -- o.travel(r): what the way to its vendor is worth (a far stop), copper to choose by; never in a total
    -- a recipe only a lone trainer teaches (SpellTrainers.lua) counts its trip too
    local way = (pattern or r.special) and o.travel and o.oneTime ~= false and o.travel(r) or 0
    return t, (pattern and o.patternPrice and o.patternPrice(r) or 0) + (r.fee or 0) + way, pattern and o.patternPrice and o.patternPrice(r) == nil, way
  end
  if t == 3 and o.ahPatterns and r.item and r.item ~= 0 and o.ahPatternPrice then
    local pr = o.ahPatternPrice(r)
    if pr then return 1, pr end
  end
  return nil
end
P.learnable = learnable

-- One route: the pool, its steps (never a recipe in `excluded`; those still count as ways to make a material), and
-- its cost in gold (materials per craft, less what the crafts reliably get back, plus one-time costs).
-- The pool of a plan (what you can learn), what each material costs and each recipe per craft: the same for every
-- route tried with the same choices (only `excluded` differs between them), so worked out once per key.
local function prepare(recipes, o, base)
  local pool, tierOf, once, onceUnknown, wayOf = {}, {}, {}, {}, {}
  for _, r in ipairs(recipes) do
    local t, cost, unknown, way = learnable(r, o)
    if t then
      pool[#pool + 1] = r
      tierOf[r], once[r], onceUnknown[r], wayOf[r] = t, cost or 0, unknown, way or 0
    end
  end
  local matsOf = o.matsOf or function(r) return r.mats end
  local cost = costing(pool, base, matsOf, o.choice, o.hassle)
  local rcost, est, net = {}, {}, {}
  for _, r in ipairs(pool) do
    local e, isEst = 0, false
    for _, m in ipairs(matsOf(r)) do
      local x = cost(m[1])
      e, isEst = e + x.e * m[2], isEst or x.est
    end
    rcost[r], est[r] = e, isEst
    net[r] = math.max(0, e - (o.back and o.back(r) or 0))
  end
  -- o.timeCost(r): what one craft's cast time is worth ("value my time"), copper; it breaks close choices and is
  -- never in the totals
  local memo = {}
  local function costOf(r)
    local v = memo[r]
    if v == nil then
      local fac = P.tierFactor(tierOf[r])
      v = net[r] * fac + (fac - 1) * 0.01 + (o.timeCost and o.timeCost(r) or 0)
      memo[r] = v
    end
    return v
  end
  local backOf = {}
  if o.back then for _, r in ipairs(pool) do backOf[r] = o.back(r) end end
  return { pool = pool, once = once, onceUnknown = onceUnknown, matsOf = matsOf, cost = cost, rcost = rcost, est = est,
    net = net, costOf = costOf, backOf = backOf, wayOf = wayOf }
end

local function route(recipes, o, excluded, base, prep, lo, hi)
  prep = prep or prepare(recipes, o, base)
  local pool, once, onceUnknown, matsOf, cost = prep.pool, prep.once, prep.onceUnknown, prep.matsOf, prep.cost
  local rcost, est, net, costOf = prep.rcost, prep.est, prep.net, prep.costOf
  local usable = {}
  for _, r in ipairs(pool) do
    if not excluded[r] and (r.skip == nil or r.skip == "") and costOf(r) < INF then usable[#usable + 1] = r end
  end
  local steps, stall, points, need = P.guideWithNeeds(usable, costOf, o.from, o.to, o.worth, cost, matsOf, o.owned, lo, hi)
  -- way: what the trips to one-time teachers and vendors are worth in the total (never money you pay)
  local total, gross, seen, way = 0, 0, {}, 0
  local wayOf = prep.wayOf
  for _, st in ipairs(steps) do
    st.each, st.est = rcost[st.r], est[st.r]
    local paid = st.n - st.owed
    gross = gross + paid * rcost[st.r]
    st.back = o.back and o.back(st.r) or nil
    total = total + paid * net[st.r]
    if not seen[st.r] then
      seen[st.r] = true
      st.once, st.onceUnknown = once[st.r], onceUnknown[st.r]
      total = total + (once[st.r] or 0)
      way = way + (wayOf[st.r] or 0)
    end
  end
  -- a recipe made only for a material (no step of its own) is learned all the same
  for _, r in ipairs(pool) do
    if need[r] and not seen[r] then total, way = total + (once[r] or 0), way + (wayOf[r] or 0) end
  end
  return { steps = steps, stall = stall, total = total, gross = gross, cost = cost, once = once, pool = pool, points = points,
    way = way }
end

-- The shopping list of a route, the site's shopping(): each step's materials, expanded into what they are made of
-- wherever crafting them is cheaper. count(step) -> how many crafts to shop for.
function P.shopping(res, matsOf, count, owned)
  matsOf = matsOf or function(r) return r.mats end
  local raw, crafted = {}, {}
  -- owned ({ [id] = n }): intermediates you have are used before any are crafted, so their materials aren't bought
  local left = {}
  local function take(id, n, guard)
    local c = res.cost(id)
    if c.via and owned and (owned[id] or 0) > 0 then
      if left[id] == nil then left[id] = owned[id] end
      local use = math.min(n, left[id])
      left[id], n = left[id] - use, n - use
      if n <= 0 then return end
    end
    if c.via and guard < 12 then
      -- n needed; each craft makes `yield` of them, and you can only craft whole times
      local crafts = math.ceil(n / c.via.yield - 1e-6)
      local cur = crafted[id]
      if cur then cur.crafts, cur.made = cur.crafts + crafts, cur.made + crafts * c.via.yield
      else crafted[id] = { crafts = crafts, made = crafts * c.via.yield, via = c.via } end
      for _, m in ipairs(matsOf(c.via)) do take(m[1], crafts * m[2], guard + 1) end
    else
      raw[id] = (raw[id] or 0) + n
    end
  end
  -- what earlier steps make is used by later ones before anything is bought (a step of bolts feeds the shirts)
  local made = {}
  for _, st in ipairs(res.steps) do
    for _, m in ipairs(matsOf(st.r)) do
      local n = count(st) * m[2]
      local use = math.min(n, made[m[1]] or 0)
      if use > 0 then made[m[1]] = made[m[1]] - use end
      if n - use > 0 then take(m[1], n - use, 0) end
    end
    if st.r.creates and st.r.creates ~= 0 then made[st.r.creates] = (made[st.r.creates] or 0) + count(st) * st.r.yield end
  end
  local rawList, craftedList = {}, {}
  for id, n in pairs(raw) do rawList[#rawList + 1] = { id = id, n = math.ceil(n - 1e-6) } end
  for id, v in pairs(crafted) do craftedList[#craftedList + 1] = { id = id, n = v.made, crafts = v.crafts, via = v.via } end
  table.sort(rawList, function(x, y) return x.id < y.id end)
  table.sort(craftedList, function(x, y) return x.id < y.id end)
  return rawList, craftedList
end

-- The rank trainings a route passes: at each cap you still have to raise (75, 150, 225), the next rank.
-- ranks[step] = { cap, req, level, fee }; maxSkill = your current maximum (75 for Apprentice ...).
function P.trainings(ranks, from, to, maxSkill)
  local out = {}
  if not ranks then return out end
  for step = 2, 4 do
    local prev, rk = ranks[step - 1], ranks[step]
    if prev and rk then
      local cap = prev[1]
      if cap < to and cap >= from and (not maxSkill or maxSkill <= cap) then
        out[#out + 1] = { step = step, at = rk[2], cap = cap, level = rk[3], fee = rk[4], newCap = rk[1] }
      end
    end
  end
  return out
end

-- The tools a route needs (a blacksmith hammer, a runed rod: DATA.tools, key -> { name, { items that count } }).
-- For each, before the first step that needs it: nothing when you have one (o.hasItem) or an earlier step makes one;
-- else make one, with the cheapest recipe of this profession you can learn by then (its own tools first), or buy the
-- cheapest one that has a price (o.price), or, with neither, a "get" step naming the tool. cost(id) prices materials.
function P.toolSteps(steps, recipes, o, cost)
  local out = {}
  if not o.tools then return out end
  local matsOf = o.matsOf or function(r) return r.mats end
  local handled, made = {}, {}
  local function need(key, at, guard)
    if handled[key] or guard > 4 then return end
    handled[key] = true
    local tool = o.tools[key]
    if not tool then return end
    -- a camp feature (a Fermenter) is placed at a campfire each time: the step stays as a reminder, also with one in bags
    local camp = tool[3] == 1
    local isItem = {}
    for _, id in ipairs(tool[2]) do
      if not camp and (made[id] or (o.hasItem and o.hasItem(id))) then return end
      isItem[id] = true
    end
    local best, bestCost
    for _, r in ipairs(recipes) do
      if r.creates and isItem[r.creates] and r.learn <= at and (r.skip == nil or r.skip == "") and learnable(r, o) then
        local c = 0
        for _, m in ipairs(matsOf(r)) do c = c + cost(m[1]).e * m[2] end
        if not bestCost or c < bestCost then best, bestCost = r, c end
      end
    end
    local t = { key = key, name = tool[1], at = at, camp = camp or nil }
    if best then
      for _, k in ipairs(best.tools or {}) do need(k, at, guard + 1) end
      t.kind, t.r, t.item = "make", best, best.creates
    else
      for _, id in ipairs(tool[2]) do
        local pr = o.price and o.price(id)
        if pr and (not t.price or pr < t.price) then t.kind, t.item, t.price = "buy", id, pr end
      end
      if not t.kind then t.kind, t.item = "get", tool[2][1] end
    end
    out[#out + 1] = t
  end
  for _, st in ipairs(steps) do
    for _, key in ipairs(st.r.tools or {}) do need(key, st.from, 0) end
    if st.r.creates and st.r.creates ~= 0 then made[st.r.creates] = true end
  end
  return out
end

-- "Prefer things I can use": a step whose product the player can't use (o.noUse(r) says why: Rage Potion for a Warlock)
-- gives way to the route without it when that costs at most P.PREFER_SHARE more than what the route pays for that
-- recipe (its crafts and its one-time cost), or P.PREFER_GOLD, whichever is more (o.prefer = { share, gold } sets
-- them). Never at the price of reaching less far or of more yellow or green points. What it did is kept for the
-- route's notes: res.prefer = { kept = { { over = recipe, with = recipe, extra = copper, why } },
-- stayed = { { r = recipe, cheaper = copper or nil (nothing else reaches as far), why } } }.
P.PREFER_SHARE = 0.2
P.PREFER_GOLD = 10000
function P.preferUse(res, excluded, banned, routeOf, prep, o, reach)
  local share = o.prefer and o.prefer.share or P.PREFER_SHARE
  local gold = o.prefer and o.prefer.gold or P.PREFER_GOLD
  local kept, stayed, tried = {}, {}, {}
  local function spend(rt, r)
    local c, any = 0, false
    for _, st in ipairs(rt.steps) do
      if st.r == r then c, any = c + (st.n - st.owed) * (prep.net[r] or 0), true end
    end
    return any and c + (prep.once[r] or 0) or 0
  end
  for _ = 1, 8 do
    local cand, why
    for _, st in ipairs(res.steps) do
      if not tried[st.r] then
        local w = o.noUse(st.r)
        if w then cand, why = st, w break end
      end
    end
    if not cand then break end
    local r = cand.r
    tried[r] = true
    excluded[r] = true
    local alt = routeOf(excluded)
    local allow = math.max(share * spend(res, r), gold)
    local extra = alt.total - res.total
    local asReliable = alt.points.green <= res.points.green
      and alt.points.green + alt.points.yellow <= res.points.green + res.points.yellow
    local reaches = reach(alt) >= reach(res)
    -- in gold you pay (the total also values the trips to far vendors)
    local money = (alt.total - alt.way) - (res.total - res.way)
    local with
    for _, st in ipairs(alt.steps) do
      if st.from <= cand.from and st.to >= cand.from then with = st.r break end
    end
    -- what takes its place must be something you can use, or the swap buys nothing
    local better = with and not o.noUse(with)
    if reaches and asReliable and extra <= allow and better then
      kept[#kept + 1] = { over = r, with = with, extra = math.max(0, money), why = why,
        trip = alt.way - res.way >= 100 and alt.way - res.way or nil }
      res = alt
    else
      if not banned[r] then excluded[r] = nil end
      -- trip: the other choice needs a long trip (what made it dearer is mostly the trip, not the gold)
      -- noBetter: what would take its place is no use to you either
      stayed[#stayed + 1] = { r = r, cheaper = reaches and asReliable and better and money or nil, why = why,
        trip = reaches and asReliable and better and (alt.way - res.way) > math.max(allow, money) or nil,
        noBetter = reaches and asReliable and not better or nil }
    end
  end
  if #kept == 0 and #stayed == 0 then return res end
  local inRoute = {}
  for _, st in ipairs(res.steps) do inRoute[st.r] = true end
  local k, s = {}, {}
  for _, x in ipairs(kept) do if not inRoute[x.over] then k[#k + 1] = x end end
  for _, x in ipairs(stayed) do if inRoute[x.r] then s[#s + 1] = x end end
  return setmetatable({ prefer = { kept = k, stayed = s } }, { __index = res })
end

--[[ The plan.
o = {
  from, to             skill now and the target (to <= 300)
  side                 "a" or "h"
  known                { [spell] = true }: recipes you know (always usable, nothing to learn)
  price(id)            copper per unit you would pay (vendor, auction house), or nil when unknown
  estimate(id)         copper per unit to choose by when there is no price (never shown in totals); default 1
  patternPrice(r)      what a vendor pattern costs (nil: unknown)
  vendorPatterns       false: leave out recipes that need a vendor pattern
  ahPatterns           true: also recipes whose pattern ahPatternPrice(r) finds on the auction house
  banned               { [spell] = true }: recipes the player left out; never a step (still a way to make a material)
  owned                { [id] = n }: materials you have; a second pass counts them as free where they cover the need
  buffer               true: shop for the 90% buffer (n90, P.spreadBuffer) instead of the expected crafts
  choice(id)           "buy" / "craft": the player's pick for a material that can be made (nil: the cheaper way)
  repOk(r)             true when you have the reputation a recipe's vendor pattern asks for
  travel(r)            copper the way to a vendor pattern's vendor is worth (a far stop): weighed with the one-time
                       costs, never in a total
  oneTime              false: ignore pattern and fee costs (the site's route, for the parity tests)
  back(r)              copper one craft reliably gets back (its vendor price, a good that sells): taken off its cost
  worth(r)             copper one craft's product is worth beyond back(r), to choose between two that cost about the same
  matsOf(r)            the reagents of a recipe (the server's, where a profession window showed others)
  ranks, maxSkill      for the rank trainings (P.trainings)
  tools, hasItem(id)   DATA.tools and whether you have an item, for the tool steps (P.toolSteps)
}
returns { steps, stall, trainings, tools = { { key, name, at, kind = make|buy|get, r, item, price } },
  shop = { raw = { { id, n, price } }, crafted = { { id, n, crafts, via } } },
  totals = { mats, matsUnpriced, patterns, patternsUnknown, fees, feesUnknown, total }, estimated }
]]
-- memo (one P.plan run): routes already worked out, by the choices they were made with, the materials counted as
-- free and the recipes left out. The same route is asked for again and again: by every round of the one-time-cost
-- search, and by the plan made without auction house patterns.
local function excludedKey(excluded)
  local parts = {}
  for r in pairs(excluded) do parts[#parts + 1] = r.spell end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function planOnce(recipes, o, memo, lo, hi)
  memo = memo or { routes = {}, preps = {} }
  lo, hi = lo or 0, hi or 0
  local matsOf = o.matsOf or function(r) return r.mats end
  o.matsOf = matsOf
  local function makeBase(free)
    return function(id)
      if free and free[id] then return { e = 0, gold = 0 } end
      local pr = o.price and o.price(id)
      if pr then return { e = pr, gold = pr } end
      local est = o.estimate and o.estimate(id) or 1
      return { e = est, gold = est, est = true }
    end
  end
  local function freeKey(free)
    if not free then return "" end
    local parts = {}
    for id in pairs(free) do parts[#parts + 1] = id end
    table.sort(parts)
    return table.concat(parts, ",")
  end
  -- recipes the player left out ("not this one"): never a step, still a way to make a material
  local banned = {}
  if o.banned then
    for _, r in ipairs(recipes) do if o.banned[r.spell] then banned[r] = true end end
  end
  local reach = function(r) return r.stall or o.to end
  -- a lone trainer's recipes go together: leaving one out for another of the same trainer saves no trip (Timothy
  -- Worthington teaches Black Mageweave Headband, Shoulders and Simple Black Dress)
  local byTrainer = {}
  for _, r in ipairs(recipes) do
    if r.special then byTrainer[r.special] = byTrainer[r.special] or {}; table.insert(byTrainer[r.special], r) end
  end
  local function bestWith(base, fkey, o, lo, hi)
    local pkey = (o.ahPatterns and "ah" or "-") .. "|" .. fkey
    local prep = memo.preps[pkey]
    if not prep then prep = prepare(recipes, o, base); memo.preps[pkey] = prep end
    local function routeOf(excluded, a, b)
      local key = pkey .. "|" .. excludedKey(excluded)
      local res = memo.routes[key]
      if res then if b then mark(b) end return res end
      res = route(recipes, o, excluded, base, prep, a, b)
      memo.routes[key] = res
      return res
    end
    local excluded = {}
    for r in pairs(banned) do excluded[r] = true end
    -- progress: the first route a fifth of the span, each round of the search half of what is left
    local at = lo + (hi - lo) / 5
    local res = routeOf(excluded, lo, at)
    if o.oneTime == false then mark(hi) return res end
    for _ = 1, 12 do
      local tried, improved = {}, false
      local cands = {}
      for _, st in ipairs(res.steps) do
        if (st.once or 0) > 0 and not tried[st.r] then tried[st.r] = true; cands[#cands + 1] = st end
      end
      table.sort(cands, function(x, y) return x.once > y.once end)
      local roundEnd = at + (hi - at) / 2
      local each = (roundEnd - at) / math.max(1, #cands)
      for _, st in ipairs(cands) do
        excluded[st.r] = true
        local also = {}
        if st.r.special and not (st.r.item and st.r.item ~= 0) then
          for _, r in ipairs(byTrainer[st.r.special] or {}) do
            if not excluded[r] and not (o.known and o.known[r.spell]) then excluded[r] = true; also[#also + 1] = r end
          end
        end
        local alt = routeOf(excluded, at, at + each)
        at = at + each
        -- never at the price of more yellow or green points (reliable skill-ups come before gold), unless the
        -- recipe alone costs more than ORANGE_WORTH times all the materials of the route (not at any price)
        local asReliable = alt.points.green <= res.points.green
          and alt.points.green + alt.points.yellow <= res.points.green + res.points.yellow
        if reach(alt) >= reach(res) and alt.total < res.total - 1 and (asReliable or (st.once or 0) > P.ORANGE_WORTH * res.gross) then
          res, improved = alt, true
          break
        end
        if not banned[st.r] then excluded[st.r] = nil end
        for _, r in ipairs(also) do if not banned[r] then excluded[r] = nil end end
      end
      if not improved then break end
      at = roundEnd
    end
    if o.noUse then res = P.preferUse(res, excluded, banned, routeOf, prep, o, reach) end
    mark(hi)
    return res
  end
  -- Patterns from the auction house are an extra choice: switching them on must never make the route dearer. Plan
  -- without them too and keep the cheaper one, as long as it gets as far.
  local withoutAH = setmetatable({ ahPatterns = false }, { __index = o })
  local function best(base, fkey, a, b)
    local two = o.ahPatterns and o.oneTime ~= false
    local m = two and (a + b) / 2 or b
    local res = bestWith(base, fkey, o, a, m)
    if two then
      local alt = bestWith(base, fkey, withoutAH, m, b)
      if reach(alt) >= reach(res) and alt.total < res.total then res = alt end
    end
    return res
  end
  local count = function(st) return o.buffer and st.n90 or st.n end
  -- progress: the plan with no materials free gets most of the span, the second pass (what you own) the rest
  local first = o.owned and lo + (hi - lo) * 0.7 or hi
  local res = best(makeBase(nil), freeKey(nil), lo, first)
  P.spreadBuffer(res.steps)
  -- second pass: materials you already have enough of cost nothing
  if o.owned then
    local raw, crafted = P.shopping(res, matsOf, count)
    local free, any = {}, false
    for _, list in ipairs({ raw, crafted }) do
      for _, x in ipairs(list) do
        if (o.owned[x.id] or 0) >= x.n then free[x.id], any = true, true end
      end
    end
    if any then res = best(makeBase(free), freeKey(free), first, hi); P.spreadBuffer(res.steps) end
  end
  mark(hi)
  local raw, crafted = P.shopping(res, matsOf, count, o.owned)
  -- the tools: one craft's materials, or the tool itself, join the shopping list
  local tools = P.toolSteps(res.steps, recipes, o, res.cost)
  local function add(id, n)
    for _, x in ipairs(raw) do if x.id == id then x.n = x.n + n return end end
    raw[#raw + 1] = { id = id, n = n }
  end
  for _, tl in ipairs(tools) do
    if tl.kind == "make" then
      for _, m in ipairs(matsOf(tl.r)) do add(m[1], m[2]) end
    elseif tl.kind == "buy" then
      add(tl.item, 1)
    end
  end
  table.sort(raw, function(x, y) return x.id < y.id end)
  local t = { mats = 0, matsUnpriced = 0, patterns = 0, patternsUnknown = 0, fees = 0, feesUnknown = 0 }
  local estimated = false
  for _, x in ipairs(raw) do
    local need = x.n - math.min(x.n, o.owned and o.owned[x.id] or 0)
    x.need = need
    x.price = o.price and o.price(x.id) or nil
    if need > 0 then
      if x.price then t.mats = t.mats + need * x.price else t.matsUnpriced = t.matsUnpriced + 1 end
    end
  end
  local seen = {}
  for _, st in ipairs(res.steps) do
    if st.est then estimated = true end
    local r = st.r
    if seen[r] then st.again = true end
    if not seen[r] and not (o.known and o.known[r.spell]) then
      seen[r] = true
      local pattern = r.item and r.item ~= 0 and not r.trained and not r.auto
      if pattern then
        local pr = (r.tier[o.side] or 9) <= P.MAIN_TIER and o.patternPrice and o.patternPrice(r)
          or repPattern(r, o) or (o.ahPatternPrice and o.ahPatternPrice(r))
        if repPattern(r, o) then st.rep = true end
        st.patternPrice = pr
        if pr then t.patterns = t.patterns + pr else t.patternsUnknown = t.patternsUnknown + 1 end
      elseif r.trained or r.fee then
        st.fee = r.fee
        if r.fee then t.fees = t.fees + r.fee else t.feesUnknown = t.feesUnknown + 1 end
      end
    end
  end
  local trainings = P.trainings(o.ranks, o.from, o.to, o.maxSkill)
  for _, tr in ipairs(trainings) do
    if tr.fee then t.fees = t.fees + tr.fee else t.feesUnknown = t.feesUnknown + 1 end
  end
  t.total = t.mats + t.patterns + t.fees
  return { steps = res.steps, stall = res.stall, trainings = trainings, tools = tools, shop = { raw = raw, crafted = crafted },
    totals = t, estimated = estimated, from = o.from, to = o.to, prefer = res.prefer }
end

-- "Patterns from the auction house" is one more choice: it must never show a bigger total. With it on, the plan is
-- also made without it, and the one with the smaller total (what you pay: materials, patterns, fees) wins, as long as
-- it gets as far and leaves no more materials or patterns unpriced.
-- o.pulse() (optional) is called once per skill point the planner walks, and may yield (a plan worked out a little
-- per frame); o.progress (optional table) gets frac (0 to 1) and s (the skill point being looked at).
function P.plan(recipes, o)
  local outer = run
  run = (o.pulse or o.progress) and { pulse = o.pulse, progress = o.progress } or nil
  if o.progress then o.progress.frac = o.progress.frac or 0 end
  -- no pcall here: a coroutine can't yield through one in Lua 5.1 (a failed run leaves `run` set; the next plan sets its own)
  local res = P.planRun(recipes, o)
  run = outer
  return res
end

function P.planRun(recipes, o)
  local memo = { routes = {}, preps = {} }
  local two = o.ahPatterns and o.oneTime ~= false
  local res = planOnce(recipes, o, memo, 0, two and 0.75 or 1)
  if two then
    local alt = planOnce(recipes, setmetatable({ ahPatterns = false }, { __index = o }), memo, 0.75, 1)
    -- an unknown trainer fee is common and small; an unpriced material or pattern could hide a big cost
    local unknown = function(p) return p.totals.matsUnpriced + p.totals.patternsUnknown end
    if (alt.stall or o.to) >= (res.stall or o.to) and unknown(alt) <= unknown(res) and alt.totals.total < res.totals.total then
      res = alt
    end
  end
  return res
end

return P
