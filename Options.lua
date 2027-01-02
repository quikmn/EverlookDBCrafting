-- The main window (/ecraft options; a bare /ecraft opens the guide): the Skill-Up planner, your characters and their stock, where prices come from, the
-- guide's settings and the data's sources, on EverlookUI's settings window (search box at the top finds any setting).
-- Chat commands follow the one pattern of every EverlookDB addon (EverlookUI COMMANDS.md).
local ADDON, ns = ...

local UI = LibStub("EverlookUI-1")
local U = UI.Util
local rgba = U.rgba

local app = UI:NewApp({
  name = ns.NAME,
  addon = ADDON,
  banner = "Interface\\AddOns\\" .. ADDON .. "\\Media\\CraftingBanner", -- the forge at night: the first page and the /edb page
  slash = ns.SLASH,
  aliases = { "/eprof" },
  windowDesc = "the skill-up guide (the planner when you have no route yet); /ecraft options opens this window",
  tagline = "Skill-up routes at today's prices, a live guide, and your materials on every character.",
  accent = ns.ACCENT,
  searchTop = true,
  width = 760,
  height = 600,
  position = function() return EverlookCraftDB end,
  feedbackURL = "https://everlookdb.com/professions.html",
  siteURL = "https://everlookdb.com/professions.html",
  aiAbout = "EverlookDB Crafting plans the cheapest reliable way to level a profession (only recipes you can learn now for your faction), with prices from EverlookDB Auctions or Auctionator, shows a live guide window, and counts your materials on all your characters.",
})
ns.app = app
function ns.print(msg) app:Print(msg) end

local O = { skill = nil, target = nil }
ns.options = O

local function S() return ns.settings() end
local function setting(key, field, label, desc, keywords, after)
  app:Setting({ key = key, type = "bool", label = label, desc = desc, keywords = keywords,
    get = function() return S()[field] end, set = function(v) S()[field] = v and true or false end,
    default = ns.DEFAULTS.settings[field], after = after })
end

local function routeChanged() if O.refreshPlanner then O.refreshPlanner() end end

setting("vendorpatterns", "vendorPatterns", "Patterns from vendors",
  "Recipes whose pattern a vendor sells (the site's main route has them too). Off: trainer recipes only.",
  { "vendor", "recipe", "pattern", "plans", "schematic", "formula" }, routeChanged)
setting("ahpatterns", "ahPatterns", "Patterns from the auction house",
  "Also drop recipes whose pattern is for sale on the auction house right now (its price counts). Off: never a drop, quest or reputation recipe.",
  { "auction", "drop", "pattern", "buy recipe" }, routeChanged)
setting("vendorstops", "vendorStops", "Vendor stops where cheaper (new routes)",
  "Off (default): one trip to the auction house buys everything the route needs that the AH has, vendor goods and patterns too, at the AH price; only what the AH has none of comes from a named vendor, and your other characters' materials are bought, not mailed. On: vendors where they are cheaper, with the trips. The guide asks this once per route, with both totals.",
  { "vendor", "auction", "one trip", "travel", "stops" }, routeChanged)
setting("noalts", "noAlts", "Don't count my alts' materials",
  "Only this character's bags and bank count as owned; materials on your other characters are bought.",
  { "alts", "twinks", "other characters", "bank", "stock" }, routeChanged)
setting("cheapfetch", "cheapFetch", "Fetch from alts only when it's worth it",
  "Logging on to another character and mailing costs time and postage. A character is asked for its part only when that saves at least the gold and the share of the route's materials set below (what it holds, at what buying it costs now, less 30c a mail and 3 minutes of your time). Then everything it holds for the route comes along, except cheap vendor goods, which are always bought. Off: every character is asked for everything.",
  { "alts", "mail", "cheap", "fetch", "buy", "log on" }, routeChanged)
app:Setting({ key = "fetch.gold", type = "number", label = "Fetch only when it saves at least (gold)", min = 0, max = 50, step = 0.5,
  fmt = "%.1fg", desc = "A character whose part saves less than this isn't asked; it is bought instead. A vendor good worth less than this is always bought.",
  keywords = { "alts", "cheap", "fetch", "gold", "amount" }, default = ns.DEFAULTS.settings.fetchGold,
  get = function() return S().fetchGold end, set = function(v) S().fetchGold = math.floor(v * 10 + 0.5) / 10 end, after = routeChanged })
app:Setting({ key = "fetch.share", type = "number", label = "... and at least this share of the materials (%)", min = 0, max = 100, step = 1,
  fmt = "%d%%", desc = "A character is asked only when its part is at least this share of what the route's materials cost.",
  keywords = { "alts", "share", "percent", "fetch" }, default = ns.DEFAULTS.settings.fetchShare,
  get = function() return S().fetchShare end, set = function(v) S().fetchShare = math.floor(v + 0.5) end, after = routeChanged })
setting("fetchcheap", "fetchCheap", "Also take cheap vendor goods from alts",
  "When you log on to a character anyway, also mail the cheap vendor goods it holds (dyes, thread) instead of buying them.",
  { "alts", "vendor", "cheap", "dye", "thread" }, routeChanged)
app:Setting({ key = "timegold", type = "number", label = "Value my time (gold per 10 min of crafting)", min = 0, max = 10, step = 0.25,
  fmt = "%.2fg", desc = "Crafting takes long on WoW Forever (a 36 s cast is six minutes for ten). When two recipes cost about the same, the route takes the faster one: each craft's time counts at this much gold per 10 minutes. It only breaks close choices and is never in the costs shown; applies to the next route you calculate. The Merchant's Favor plan counts each crate's time (filling, handing in and its crafts) at this value too, so a higher value means fewer, bigger crates. 0: off.",
  keywords = { "time", "cast", "minutes", "faster", "value" }, default = ns.DEFAULTS.settings.timeGold,
  get = function() return S().timeGold end, set = function(v) S().timeGold = math.floor(v * 100 + 0.5) / 100 end })
setting("avoidfar", "avoidFarPatterns", "Avoid patterns that need a long trip",
  "A pattern that only its vendor sells (it binds on pickup, or the auction house has none), with that vendor about 10 minutes or more from your city: the route uses another recipe whenever one works. When no other recipe works, the route keeps it and the guide says so at the top. Applies to the next route you calculate.",
  { "pattern", "trip", "travel", "far", "bind", "vendor" }, routeChanged)
app:Setting({ key = "patternahunder", type = "number", label = "Buy patterns on the AH when under (gold)", min = 0, max = 50, step = 1,
  fmt = "%dg", desc = "A pattern the auction house has for less than this is bought there and goes on your AH list, not fetched from its vendor on a trip, even when the trip looks a little cheaper. Untick Buy on the AH in the pattern's Prep row to get it from the vendor. 0: off (the cheaper of the two, with your time counted).",
  keywords = { "pattern", "recipe", "auction", "cheap", "vendor", "trip" }, default = ns.DEFAULTS.settings.patternAHUnder,
  get = function() return S().patternAHUnder end, set = function(v) S().patternAHUnder = math.floor(v + 0.5) end,
  after = routeChanged })
app:Setting({ key = "summongold", type = "number", label = "Warlock summon costs about (gold)", min = 0, max = 20, step = 0.5,
  fmt = "%.1fg", desc = "What a warlock summon to a far pattern vendor costs. The guide compares it with the trip there (valued with Value my time) and the auction house.",
  keywords = { "summon", "warlock", "travel", "pattern" }, default = ns.DEFAULTS.settings.summonGold,
  get = function() return S().summonGold end, set = function(v) S().summonGold = math.floor(v * 10 + 0.5) / 10 end,
  after = routeChanged })
-- "Prefer things I can use": per profession (the planner's profession), on for Alchemy until switched off
app:Setting({ key = "preferuse", type = "bool", label = "Prefer things I can use",
  desc = "The route picks recipes whose product this character can use (class restrictions, and what a potion or a piece of gear is for: mana potions for a caster, Strength for a Warrior), when that costs little more: up to the share or the gold set below, whichever is more, for that recipe's crafts. What it swapped, and what it kept because the other choice costs too much, show under Route. For the profession picked above; on for Alchemy until you switch it off. Applies to the next route you calculate.",
  keywords = { "use", "class", "prefer", "potion", "rage", "mana", "warlock", "drink", "wear" },
  default = true,
  get = function() local skill = O.selected and O.selected() return skill and ns.plans.preferOn(skill) or false end,
  set = function(v) local skill = O.selected and O.selected() if skill then ns.plans.setPreferOn(skill, v) end end,
  after = routeChanged })
setting("preferany", "preferUseAny", "... things any of my characters can use",
  "Count what any of your characters can use (their classes), not only this one. A Rage Potion is fine when you have a Warrior to drink it.",
  { "alts", "class", "prefer", "use" }, routeChanged)
app:Setting({ key = "prefershare", type = "number", label = "... pay up to this much more (%)", min = 0, max = 100, step = 5,
  fmt = "%d%%", desc = "Prefer things I can use swaps a recipe when the route without it costs at most this share more than what that recipe's crafts cost, or the gold below, whichever is more.",
  keywords = { "prefer", "use", "share", "percent", "more" }, default = ns.DEFAULTS.settings.preferShare,
  get = function() return S().preferShare end, set = function(v) S().preferShare = math.floor(v + 0.5) end, after = routeChanged })
app:Setting({ key = "prefergold", type = "number", label = "... or up to this much more (gold)", min = 0, max = 20, step = 0.5,
  fmt = "%.1fg", desc = "Prefer things I can use swaps a recipe when the route without it costs at most this much more, or the share above, whichever is more.",
  keywords = { "prefer", "use", "gold", "more" }, default = ns.DEFAULTS.settings.preferGold,
  get = function() return S().preferGold end, set = function(v) S().preferGold = math.floor(v * 10 + 0.5) / 10 end, after = routeChanged })
setting("allowdiscolored", "allowDiscolored", "Allow Discolored potions",
  "The Discolored healing potions (Alchemy) are left out of routes by default, for both factions: only a special trainer teaches them, Odd Child by the way down to the Deadmines or Apothecary Renferrel in The Sepulcher. Switch this on to let routes use them.",
  { "discolored", "odd child", "renferrel", "healing potion", "alchemy", "exclude" }, routeChanged)
setting("noown", "noOwn", "Buy everything for the route",
  "What you already have isn't planned in: every material is on the shopping list, and only your bags count as bought. Tools you have still count.",
  { "own", "bags", "bank", "stock", "buy all", "fresh" }, routeChanged)
setting("buffer", "buffer", "Shop for the 90% safety buffer",
  "Buy enough to reach the target 9 times out of 10, not just the expected number of crafts. The extra crafts go to the steps whose skill-ups are least certain (yellow and green), never to orange ones.",
  { "safety", "buffer", "extra", "spare" }, routeChanged)
setting("sellback", "sellBack", "Count selling crafts on the auction house",
  "Off: a route is cheapest in what you pay; only what a vendor gives for the crafts is taken off. On: crafts that sell well on the auction house count at that price, so a dear craft you resell can win a step.",
  { "sell", "resell", "profit", "back", "auction" }, routeChanged)
setting("profitbox", "profitBox", "Profit box in the profession window",
  "Under the selected recipe: what its materials cost at the auction house and what it sells for there after the 5% cut. Also the Best profit button above the recipe list.",
  { "profit", "price", "sell", "auction", "money", "gold" }, function() if ns.profitBox and ns.profitBox.update then
    local page = rawget(_G, "ProfessionsFrame") and ProfessionsFrame.CraftingPage
    if page and page.SchematicForm then ns.profitBox.update(page.SchematicForm) end
    if ns.profitBox.button then ns.profitBox.button:SetShown(ns.settings().profitBox ~= false) end
  end end)
setting("auctions", "useAuctions", "Prices from EverlookDB Auctions",
  "The lowest buyout from EverlookDB Auctions' scans for your realm and side, when that addon is installed.",
  { "price", "ah", "auction", "scan", "eah" }, routeChanged)
setting("auctionator", "useAuctionator", "Prices from Auctionator",
  "Auctionator's last scan, for materials EverlookDB Auctions has no price for (or when it isn't installed).",
  { "price", "ah", "auction", "scan" }, routeChanged)
app:Setting({ key = "guide.scale", type = "number", label = "Guide size", min = 0.6, max = 1.6, step = 0.05,
  fmt = "%.2f", desc = "How big the guide window is.", keywords = { "scale", "zoom", "size" }, default = 1,
  get = function() return S().guideScale end,
  set = function(v) S().guideScale = v end, after = function() if ns.guide then ns.guide.applyScale() end end })
app:Setting({ key = "guide.rows", type = "number", label = "Guide rows", min = 8, max = 40, step = 1,
  desc = "How many rows the guide shows before it scrolls.", keywords = { "height", "rows", "lines" }, default = 18,
  get = function() return S().guideRows end,
  set = function(v) S().guideRows = math.floor(v + 0.5) end, after = function() if ns.guide then ns.guide.render() end end })
setting("guide.lock", "guideLocked", "Lock the guide in place", "The guide window can't be dragged while locked.",
  { "lock", "move", "drag" })
setting("guide.auto", "autoGuide", "Open the guide with the profession window",
  "When you open a profession that has a route, its guide opens too.", { "automatic", "open", "show" })

app:Setting({ key = "windows.scale", type = "number", label = "Window size", min = 0.6, max = 1.6,
  step = 0.05, fmt = "%.2f", desc = "How big the Crafting list, the recipe browser, the Merchant's Favor and the Craftsman's Writs windows are.",
  keywords = { "scale", "zoom", "size", "list", "browser", "recipes", "favor", "crates", "window" }, default = 1,
  get = function() return S().windowScale end, set = function(v) S().windowScale = v end,
  after = function()
    if ns.listWindow then ns.listWindow.applyScale() end
    if ns.browserWindow then ns.browserWindow.applyScale() end
    if ns.favorWindow then ns.favorWindow.applyScale() end
    if ns.writsWindow then ns.writsWindow.applyScale() end
    if ns.tradePlanWindow then ns.tradePlanWindow.applyScale() end
  end })
setting("browser.otherside", "otherSide", "Show the other faction's recipes",
  "The recipe browser also lists recipes only the other faction can learn.", { "faction", "horde", "alliance", "other side" },
  function() if ns.browserWindow then ns.browserWindow.render() end end)

app:Movable({ what = "the guide window", get = function() return S().guideLocked end,
  set = function(locked) S().guideLocked = locked and true or false end })

---------------------------------------------------------------------------------------------------------------------
-- Planner page

local function myProfs()
  local me = ns.me()
  local out = {}
  for id, p in pairs(me and me.profs or {}) do
    if ns.DATA.profs[id] and #(ns.recipes(id) or {}) > 0 then out[#out + 1] = { id = id, p = p } end
  end
  table.sort(out, function(x, y) return ns.profName(x.id) < ns.profName(y.id) end)
  return out
end

function O.selected()
  if O.skill and ns.DATA.profs[O.skill] then return O.skill end
  local last = EverlookCraftChar and EverlookCraftChar.lastSkill
  if last and ns.DATA.profs[last] then O.skill = last return last end
  local mine = myProfs()
  O.skill = mine[1] and mine[1].id or 197
  return O.skill
end

-- where the route starts: what you set, else your skill now (1 when not read yet)
function O.fromOf(skill)
  if O.from and O.fromFor == skill then return O.from end
  return ns.plans.skillNow(skill) or 1
end

function O.targetOf(skill)
  if O.target and O.targetFor == skill then return O.target end
  local saved = ns.plans.saved(skill)
  return saved and saved.to or ns.plans.defaultTarget(skill)
end

-- the pattern's own name (what to look for at the vendor or the auction house)
local function patternName(r)
  if not (r.item and r.item ~= 0) then return nil end
  return (ns.itemInfo(r.item))
end

local function learnText(r, st)
  if st.known then return "known" end
  if st.again then return "learned above" end
  if r.auto then return "taught with the rank" end
  local pattern = r.item and r.item ~= 0 and not r.trained
  if pattern then
    local name = "|cffffd060" .. patternName(r) .. "|r "
    if st.rep then
      local ri = ns.DATA.recipeItems[r.item]
      local src = ns.sources and ns.sources.pattern(r, nil)
      local who = src and src.vendor and ns.sources.npcAt(src.vendor) or "vendor unknown"
      return name .. "from " .. who .. " " .. ns.money(st.patternPrice) .. (ri and ri.rep and (" (" .. ri.rep[1] .. ", you have the standing)") or "")
    end
    if (r.tier[ns.side()] or 9) <= 2 then
      local src = ns.sources and ns.sources.pattern(r, nil)
      local who = src and src.vendor and ns.sources.npcAt(src.vendor)
      return name .. "from " .. (who or "vendor unknown") .. " " .. ns.money(st.patternPrice) .. ((r.tier[ns.side()] == 2) and " (limited stock)" or "")
    end
    return name .. "from the auction house " .. ns.money(st.patternPrice)
  end
  if r.trained then return "trainer " .. ns.money(st.fee) end
  return "teacher"
end

-- a recipe to learn on the shopping list, in words: where and what it costs
function O.learnLine(l)
  if l.how == "trainer" then return ("At the trip's trainer (the Craft heading names them), %s."):format(ns.money(l.price)) end
  if l.how == "teacher" then return "From a teacher; who and the fee are not in our data." end
  local name = patternName(l.r) or "the pattern"
  if l.how == "vendor" then
    local src = ns.sources and ns.sources.pattern(l.r, nil)
    local who = src and src.vendor and ns.sources.npcAt(src.vendor)
    return ("Buy %s from %s, %s, and read it."):format(name, who or "vendor unknown", ns.money(l.price))
  end
  return ("Buy %s at the auction house, %s, and read it."):format(name, ns.money(l.price))
end

-- who to go to for a recipe to learn: its pattern's vendors, else the trainers of the rank that teaches it
function ns.optionsLearnNpcs(l, skill) return O.learnNpcs(l, skill) end
function O.learnNpcs(l, skill)
  local r = l.r
  if l.how == "vendor" and r.item and r.item ~= 0 then
    local ri = ns.DATA.recipeItems[r.item]
    if ri and #ri[2] > 0 then
      local ids = {}
      for i = 1, #ri[2], 2 do ids[#ids + 1] = ri[2][i] end
      return ids
    end
  elseif l.how == "trainer" then
    local ranks, best = ns.DATA.ranks[skill], nil
    for step, rk in pairs(ranks or {}) do
      if (rk[2] or 1) <= (r.learn or 1) and #rk[5] > 0 and (not best or step > best) then best = step end
    end
    if not best then return nil end
    -- only trainers who serve you when you learn it (an Artisan trainer not below 200)
    local now = ns.plans and ns.plans.skillNow(skill) or 0
    return ns.trips.serving(ranks, ranks[best][5], math.max(now or 0, r.learn or 1))
  end
end

-- route rows: trainings, steps, the stall
local function routeRows(route)
  local rows = {}
  if not route then return rows end
  local trs = {}
  for _, tr in ipairs(route.trainings or {}) do trs[#trs + 1] = tr end
  local ti, ki, tls = 1, 1, route.tools or {}
  for _, st in ipairs(route.steps) do
    while trs[ti] and trs[ti].cap <= st.from do rows[#rows + 1] = { kind = "train", tr = trs[ti] }; ti = ti + 1 end
    -- a tool to make or buy before the first step that needs it
    while tls[ki] and tls[ki].at <= st.from do rows[#rows + 1] = { kind = "tool", tl = tls[ki] }; ki = ki + 1 end
    rows[#rows + 1] = { kind = "step", st = st }
  end
  while trs[ti] do rows[#rows + 1] = { kind = "train", tr = trs[ti] }; ti = ti + 1 end
  if route.stall then rows[#rows + 1] = { kind = "stall", at = route.stall } end
  return rows
end
O.routeRows = routeRows

function ns.planRankText(tr) return O.rowTitle({ kind = "train", tr = tr }, O.selected()) .. (" (from %d)"):format(tr.at or tr.cap or 0) end
function O.rowTitle(row, skill)
  if row.kind == "train" then
    local rank = ns.DATA.rankNames[row.tr.step] or "the next rank"
    local rk = ns.DATA.ranks[skill] and ns.DATA.ranks[skill][row.tr.step]
    -- Cooking, First Aid and Fishing's higher ranks: a book to buy and read, or a quest, not a trainer
    if rk and #rk[5] == 0 and rk[6] and rk[6] ~= 0 then return ("%s: buy and read %s"):format(rank, (ns.itemInfo(rk[6]))) end
    if rk and #rk[5] == 0 and #rk[8] > 0 then return ("%s: from the quest %s"):format(rank, rk[8][2] or "?") end
    return ("Train %s"):format(rank)
  elseif row.kind == "stall" then
    return ("The route stops at %d"):format(row.at)
  elseif row.kind == "tool" then
    local tl = row.tl
    local verb = tl.kind == "make" and "Make" or tl.kind == "buy" and "Buy" or "Get"
    local name = tl.item and (ns.itemInfo(tl.item)) or tl.name or "a tool"
    if tl.camp then return ("%s a %s, place it at your campfire"):format(verb, name) end
    return ("%s %s"):format(verb, name)
  end
  local r = ns.plans.recipe(skill, row.st.spell)
  return r and r.name or ("spell " .. row.st.spell)
end

function O.rowDetail(row, skill)
  if row.kind == "train" then
    local tr = row.tr
    local parts = { ("at skill %d"):format(tr.at) }
    if tr.level then parts[#parts + 1] = ("level %d"):format(tr.level) end
    parts[#parts + 1] = "fee " .. ns.money(tr.fee)
    parts[#parts + 1] = ("raises the cap to %d"):format(tr.newCap)
    return table.concat(parts, "  \194\183  ")
  elseif row.kind == "stall" then
    return "Nothing you can learn reliably for your side raises it further. Turn on more pattern sources, or see the site's guide."
  elseif row.kind == "tool" then
    local tl = row.tl
    local parts = { ("a tool (%s) the steps from %d need"):format(tl.name or "?", tl.at) }
    if tl.camp then
      -- a camp feature: crafted next to it, not from your bags
      parts[1] = ("the steps from %d are crafted next to a %s. Light your own campfire (one in town may go out), "
        .. "place it there and craft them all in one go: you can place one camp item an hour, so bring every material")
        :format(tl.at, (ns.itemInfo(tl.item or 0)) or tl.name or "camp feature")
    end
    if tl.kind == "make" then
      local r = tl.spell and ns.recipeBySpell(tl.spell)
      parts[#parts + 1] = "craft one: " .. (r and r.name or "its recipe")
    elseif tl.kind == "buy" then
      parts[#parts + 1] = "buy one for " .. ns.money(tl.price)
    else
      parts[#parts + 1] = "no vendor or recipe for it in the data"
    end
    return table.concat(parts, "  \194\183  ")
  end
  local st = row.st
  local r = ns.plans.recipe(skill, st.spell)
  local col = r and ns.widgets.colorCode(ns.colorAt(r, st.from)) or "|cffffffff"
  local crafts = (st.n90 > st.n and S().buffer) and ("~%d crafts, buy for %d to be safe"):format(st.n, st.n90) or ("~%d crafts"):format(st.n)
  local each = (st.est and "\226\137\136 " or "") .. ns.money(st.each) .. " each"
  if st.est then each = "\226\137\136 price unknown" end
  local tools = ""
  for _, key in ipairs(r and r.tools or {}) do
    local tool = ns.DATA.tools and ns.DATA.tools[key]
    if tool then tools = tools .. "  \194\183  needs " .. tool[1] end
  end
  -- a green step: only when nothing orange or yellow exists at that skill, and it says so
  local green = st.green and "  \194\183  |cff40c040green: nothing orange or yellow here, many crafts per point|r" or ""
  -- crafts the route makes anyway, for later steps: their skill-ups come free
  if st.need then green = green .. "  \194\183  |cff8d94a3you need them for later: made now, while they still give points|r" end
  -- "Prefer things I can use" kept a product you can't use: say so on its step
  local route = ns.plans.saved(skill)
  for _, x in ipairs(route and route.prefer and route.prefer.stayed or {}) do
    if x.spell == st.spell then green = green .. "  \194\183  |cffffb040you can't use these: sell them|r" end
  end
  return ("%s%d\226\128\147%d|r  \194\183  %s  \194\183  %s  \194\183  %s%s%s"):format(col, st.from, st.to, crafts, each,
    r and learnText(r, st) or "", tools, green)
end

-- the NPCs a row's Map button looks among
function O.rowNpcs(row, skill)
  if row.kind == "train" then
    local rk = ns.DATA.ranks[skill] and ns.DATA.ranks[skill][row.tr.step]
    if not rk then return nil end
    if #rk[5] > 0 then return ns.trips.serving(ns.DATA.ranks[skill], rk[5], row.tr.at or rk[2]) end
    if #rk[7] > 0 then return rk[7] end
    return nil
  elseif row.kind == "tool" then
    local it = row.tl.kind == "buy" and ns.DATA.items[row.tl.item]
    if it and it[7] and #it[7] > 0 then return it[7] end
    return nil
  elseif row.kind == "step" and not row.st.known then
    local r = ns.plans.recipe(skill, row.st.spell)
    local ri = r and r.item ~= 0 and ns.DATA.recipeItems[r.item]
    if ri and #ri[2] > 0 and not r.trained then
      local ids = {}
      for i = 1, #ri[2], 2 do ids[#ids + 1] = ri[2][i] end
      return ids
    end
  end
end

-- What a craft does, in the game's words: an enchant's own text ("Permanently enchant gloves to increase Agility by
-- 5."), or the use text of the item it makes (Lesser Mana Oil). nil while the game hasn't loaded it (asked for, so the
-- next hover has it) or when there is none (Enchanted Leather, a material).
local function spellText(id)
  if not id or id == 0 then return nil end
  local get = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
  local ok, t = pcall(get, id)
  if ok and type(t) == "string" and t ~= "" then return t end
  if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, id) end
end

function O.effectText(r, spell)
  if r.creates and r.creates ~= 0 then
    local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    local ok, _, useSpell = pcall(getSpell, r.creates)
    if ok and useSpell then return spellText(useSpell) end
    return nil
  end
  return spellText(spell)
end

function O.rowTooltip(row, skill)
  if row.kind ~= "step" then return nil end
  local r = ns.plans.recipe(skill, row.st.spell)
  if not r then return nil end
  local est = r.learnKnown and "" or "~"
  local lines = { r.name, ("learn %s%d  \194\183  |cffff8040%d|r  |cffffff00%d|r  |cff40c040%d|r  |cff808080%d|r"):format(est, r.learn, r.learn, r.yellow, r.green, r.gray) }
  local effect = O.effectText(r, row.st.spell)
  if effect then lines[#lines + 1] = "|cffffffff" .. effect .. "|r" end
  if not r.learnKnown then lines[#lines + 1] = "~ the learn skill is an estimate (no trainer window has confirmed it yet)." end
  -- do you know it, and if not, where to get it (the recipe browser's learn lines, with the vendors' names)
  if ns.plans.knows(skill, row.st.spell) then
    lines[#lines + 1] = "|cff62cf88You know this recipe.|r"
  else
    lines[#lines + 1] = "|cffffb040You don't know this recipe yet.|r Get it:"
    local B = ns.browser
    for _, l in ipairs(B and B.learnLines and B.learnLines(r) or {}) do
      local text = l.text
      if l.npcs and #l.npcs > 0 and B.npcLabel then
        local names = {}
        for i = 1, math.min(#l.npcs, 2) do names[#names + 1] = B.npcLabel(l.npcs[i]) end
        text = text .. ": " .. table.concat(names, "; ") .. (#l.npcs > 2 and (" and " .. (#l.npcs - 2) .. " more") or "")
      end
      lines[#lines + 1] = "  " .. (l.warn and "|cffff8060" or "|cffd8d8d8") .. text .. "|r"
    end
  end
  for _, m in ipairs(ns.matsOf(r)) do
    local name = ns.itemInfo(m[1])
    local have = ns.stock.usable(m[1])
    lines[#lines + 1] = ("%d x %s  (you have %d)"):format(m[2], name, have)
  end
  for _, key in ipairs(r.tools or {}) do
    local tool = ns.DATA.tools and ns.DATA.tools[key]
    if tool then
      local have = false
      for _, id in ipairs(tool[2]) do if (ns.stock.usable(id) or 0) > 0 then have = true end end
      lines[#lines + 1] = ("Needs a tool: %s  (%s)"):format(tool[1], have and "you have one" or "you have none")
    end
  end
  return lines
end

-- the shopping list of the selected profession's route, from your skill now (nil: no route)
-- the profession of the route the "Current route" line shows: the picked one when it has a route, else the last one
-- worked out on this character
function O.currentSkill()
  local skill = O.selected()
  if skill and ns.plans.saved(skill) then return skill end
  local last = EverlookCraftChar and EverlookCraftChar.lastSkill
  if last and ns.plans.saved(last) then return last end
  return skill
end

-- scroll the planner to a group of "What you need"
function O.jumpTo(key)
  local sec = app.sections and app.sections.planner
  local f = O.needs
  local y = f and f:GroupY(key)
  if not (sec and sec.scroll and y and f:GetTop() and sec.scroll:GetScrollChild()) then return end
  local child = sec.scroll:GetScrollChild()
  local top = child:GetTop() - f:GetTop() + y - 8
  local max = sec.scroll.GetVerticalScrollRange and sec.scroll:GetVerticalScrollRange() or top
  sec.scroll:SetVerticalScroll(math.max(0, math.min(top, max)))
  if sec.scroll.UpdateBar then sec.scroll.UpdateBar() end
end

-- The tiles' texts: money with coin icons; what has no price is said in words under it and listed on hover, and the
-- total then reads "at least". Returns { value, note, missing = { names } } for materials, patterns, trainers, total.
local function tilesText(route)
  local t = route.totals
  local mats, pats = {}, {}
  for _, x in ipairs(route.raw or {}) do
    if x.price == nil and (x.n or 0) > 0 then mats[#mats + 1] = ((ns.itemInfo(x.id)) or ("item " .. x.id)) .. " x" .. x.n end
  end
  local skill = route.skill
  for _, st in ipairs(route.steps or {}) do
    local r = skill and ns.plans.recipe(skill, st.spell)
    if r and not st.known and not st.again and st.patternPrice == nil and r.item and r.item ~= 0 and not r.trained and not r.auto then
      pats[#pats + 1] = (ns.itemInfo(r.item)) or ("Pattern: " .. r.name)
    end
  end
  local function amount(v, unknown, what, list)
    local out = { missing = list }
    if v == 0 and (unknown or 0) == 0 then out.value = "|cff8d94a3none|r" return out end
    out.value = ns.moneyIcons(v)
    if unknown and unknown > 0 then
      out.note = ("%d %s no price yet"):format(unknown, what(unknown))
      if v == 0 then out.value = "|cff8d94a3?|r" end
    end
    return out
  end
  local function items(n) return n == 1 and "has" or "have" end
  local a = amount(t.mats, t.matsUnpriced, items, mats)
  local b = amount(t.patterns, t.patternsUnknown, items, pats)
  local c = amount(t.fees, t.feesUnknown, function(n) return n == 1 and "fee has" or "fees have" end, {})
  local items = t.matsUnpriced + t.patternsUnknown
  local d = { value = ns.moneyIcons(t.total), missing = {} }
  for _, n in ipairs(mats) do d.missing[#d.missing + 1] = n end
  for _, n in ipairs(pats) do d.missing[#d.missing + 1] = n end
  if items + t.feesUnknown > 0 then
    d.atLeast = true
    d.note = items > 0 and ("%d %s no price yet"):format(items, items == 1 and "item has" or "items have")
      or ("%d %s unknown"):format(t.feesUnknown, t.feesUnknown == 1 and "trainer fee is" or "trainer fees are")
  end
  return a, b, c, d
end
O.tilesText = tilesText

app:Section("planner", "Skill-up planner", function(stack)
  local T = stack.T
  UI.Header(stack, "Skill-up planner", "The cheapest way to your target at today's prices. Every step is a recipe you know or can learn now for your faction, orange first, then yellow.")
  -- the route you are on, always here: what it is, when it was worked out and what it was estimated to cost, and
  -- whether prices have moved since (Plans.priceCheck)
  local cur = CreateFrame("Frame")
  cur:SetSize(stack.width, 46)
  cur.bg = U.Round(cur, 6, "BACKGROUND")
  cur.bg:SetAllPoints(cur)
  cur.bg:SetVertexColor(rgba(T.surface))
  cur.text = UI.Text(cur, T.font, T.text)
  cur.text:SetPoint("TOPLEFT", 10, -8)
  cur.text:SetWordWrap(false)
  cur.sub = UI.Text(cur, T.fontSmall + 1, T.muted)
  cur.sub:SetPoint("TOPLEFT", cur.text, "BOTTOMLEFT", 0, -4)
  cur.sub:SetWordWrap(false)
  cur.recalc = ns.widgets.SmallButton(cur, "Recalculate", function()
    local skill = O.currentSkill and O.currentSkill()
    if not skill or ns.plans.busy() then return end
    local rt = ns.plans.saved(skill)
    local job, err, why = ns.plans.calculateAsync(skill, rt and rt.to, nil, { gate = true })
    if not job then app:Print(why == "noprices" and (err .. " Or plan with vendor prices only in the planner.") or err) end
    O.refreshPlanner()
  end, 96)
  cur.recalc:SetPoint("RIGHT", -8, 0)
  cur.guide = ns.widgets.SmallButton(cur, "Open guide", function()
    local skill = O.currentSkill and O.currentSkill()
    if skill and ns.guide then ns.guide.open(skill) end
  end, 90)
  cur.guide:SetPoint("RIGHT", cur.recalc, "LEFT", -6, 0)
  cur.text:SetPoint("RIGHT", cur.guide, "LEFT", -10, 0)
  cur.sub:SetPoint("RIGHT", cur.guide, "LEFT", -10, 0)
  function cur:Refresh()
    local skill = O.currentSkill()
    local rt = skill and ns.plans.saved(skill)
    if not rt then
      self.text:SetText("No route yet.")
      self.sub:SetText("Pick a profession and a target below, then Calculate.")
      self.guide:Hide(); self.recalc:Hide()
      return
    end
    self.guide:Show(); self.recalc:Show()
    if self.recalc.SetUsable then self.recalc:SetUsable(not ns.plans.busy()) end
    local me = ns.me and ns.me()
    self.text:SetText(("Current route: %s %d to %d%s"):format(ns.profName(skill), rt.from, rt.to, me and me.name and (" on " .. me.name) or ""))
    local line = ("Calculated %s, estimate %s in total."):format(date("%d %b %H:%M", rt.at), ns.moneyIcons(rt.totals and rt.totals.total))
    if rt.unchecked then
      line = "|cffffb040Not price-checked (vendor prices only): scan the AH, then Recalculate.|r  " .. line
    end
    local now, _, share = ns.plans.priceCheck(rt)
    if now and math.abs(share) >= ns.plans.DRIFT then
      line = line .. ("  |cffffd100Prices changed: now about %s (%s%d%%). Recalculate for today's route.|r"):format(ns.money(now),
        share > 0 and "+" or "", math.floor(share * 100 + (share > 0 and 0.5 or -0.5)))
    end
    -- a pattern only a far vendor sells: said here, before you start the route
    local far = ns.sources and ns.sources.farOnlyIn(rt) or {}
    if far[1] then
      local c = far[1]
      local who = ns.DATA.npcs[c.vendor] and ns.DATA.npcs[c.vendor][1] or "?"
      line = ("|cffffb040Needs %s: binds on pickup, only sold by %s in %s (about %s from %s).|r"):format(
        (ns.itemInfo(c.item)) or ("Pattern: " .. c.r.name), who, ns.sources.place(c.vendor) or "?", c.minutes and (c.minutes .. " min") or "a long way",
        c.home and c.home.name or "your city") .. (#far > 1 and (" And %d more."):format(#far - 1) or "") .. "  " .. line
    end
    self.sub:SetText(line)
  end
  stack:Add(cur, 46, 10)
  O.current = cur
  UI.Dropdown(stack, {
    label = "Profession", desc = "Your professions first. Open a profession window once so the planner knows your recipes.",
    keywords = { "profession", "tailoring", "alchemy", "blacksmithing" },
    items = function()
      local out, mine = {}, {}
      for _, m in ipairs(myProfs()) do
        mine[m.id] = true
        out[#out + 1] = { value = m.id, text = ("%s  %s/%s"):format(ns.profName(m.id), m.p.rank or "?", m.p.max or "?") }
      end
      for _, p in ipairs(ns.professionList()) do
        if not mine[p.id] and #(ns.recipes(p.id) or {}) > 0 then out[#out + 1] = { value = p.id, text = p.name .. "  (not yours)" } end
      end
      return out
    end,
    get = function() return O.selected() end,
    set = function(v) O.skill, O.target, O.targetFor = v, nil, nil end,
    after = function() routeChanged() end,
  })
  UI.Stat(stack, "Your skill", function()
    local skill = O.selected()
    local rank, max, rec = ns.plans.skillNow(skill)
    if not rank then return "|cff8d94a3not learned (or not read yet)|r" end
    local n = 0
    for _ in pairs(rec.known or {}) do n = n + 1 end
    return ("%d / %d  \194\183  %s"):format(rank, max or 0, n > 0 and (n .. " recipes known") or "|cff8d94a3open its window once to read your recipes|r")
  end)
  UI.Slider(stack, {
    label = "From skill", desc = "Where the route starts. Default: your skill now. Set it higher to plan ahead.",
    keywords = { "from", "start", "current", "skill" }, min = 1, max = 299, step = 1,
    get = function() return O.fromOf(O.selected()) end,
    set = function(v) O.from, O.fromFor = math.floor(v + 0.5), O.selected() end,
  })
  UI.Slider(stack, {
    label = "Target skill", desc = "Where the route ends. Default: the next rank's cap above your skill.",
    keywords = { "target", "goal", "skill", "level" }, min = 2, max = 300, step = 1,
    get = function() return O.targetOf(O.selected()) end,
    set = function(v) O.target, O.targetFor = math.floor(v + 0.5), O.selected() end,
  })
  UI.Header(stack, "Route choices")
  app:Widget(stack, "vendorpatterns")
  app:Widget(stack, "ahpatterns")
  app:Widget(stack, "avoidfar")
  app:Widget(stack, "summongold")
  app:Widget(stack, "vendorstops")
  app:Widget(stack, "noalts")
  app:Widget(stack, "cheapfetch")
  app:Widget(stack, "fetch.gold")
  app:Widget(stack, "fetch.share")
  app:Widget(stack, "fetchcheap")
  app:Widget(stack, "noown")
  app:Widget(stack, "buffer")
  app:Widget(stack, "sellback")
  app:Widget(stack, "preferuse")
  app:Widget(stack, "preferany")
  app:Widget(stack, "prefershare")
  app:Widget(stack, "prefergold")
  app:Widget(stack, "allowdiscolored")
  -- no auction prices to plan with: this block instead of a route that looks priced (Prices.readiness)
  local gate = CreateFrame("Frame")
  gate:SetSize(stack.width, 1)
  gate.bg = U.Round(gate, 6, "BACKGROUND")
  gate.bg:SetAllPoints(gate)
  gate.bg:SetVertexColor(0.35, 0.22, 0.05, 0.55)
  gate.text = UI.Text(gate, T.font, T.text)
  gate.text:SetPoint("TOPLEFT", 12, -10)
  gate.text:SetPoint("RIGHT", -12, 0)
  gate.text:SetJustifyH("LEFT")
  gate.age = UI.Text(gate, T.fontSmall + 1, T.muted)
  gate.age:SetPoint("TOPLEFT", gate.text, "BOTTOMLEFT", 0, -4)
  gate.age:SetPoint("RIGHT", -12, 0)
  gate.age:SetJustifyH("LEFT")
  gate.scan = ns.widgets.SmallButton(gate, "How to scan", function()
    local r = gate.r or {}
    app:Print(r.auctions and "open the auction house: EverlookDB Auctions scans it by itself (the bar along its bottom, about 30 s to 1 min). Then press Calculate here."
      or r.auctionator and "open the auction house and press Full Scan in Auctionator (about 1 min). Then press Calculate here."
      or "install EverlookDB Auctions, open the auction house and let it scan (about 1 min). Then press Calculate here.")
  end, 100)
  gate.feed = ns.widgets.SmallButton(gate, "Price feed (App)", function()
    O.feedLink = O.feedLink or UI.LinkWindow("EverlookCraftFeedLink", T,
      "The EverlookDB App brings other players' newest scans (the Price Feed). Ctrl+C copies the link.",
      "https://everlookdb.com/everlookdb-app.html")
    O.feedLink:Show()
  end, 124)
  gate.anyway = ns.widgets.SmallButton(gate, "Plan anyway with vendor prices only", function()
    local skill = O.selected()
    local job, err = ns.plans.calculateAsync(skill, O.targetOf(skill), O.fromOf(skill), { vendorOnly = true })
    if not job then app:Print(err) end
    O.refreshPlanner()
  end, 236)
  function gate:Refresh()
    local skill = O.selected()
    local r = skill and ns.prices.readiness(skill, O.fromOf(skill), O.targetOf(skill))
    self.r = r
    local on = r ~= nil and not r.ok and not ns.plans.busy()
    self:SetShown(on)
    if not on then stack:SetHeightOf(self, 1) return end
    self.text:SetText(ns.prices.readinessText(r))
    local parts = { ("Auction prices for %d of the %d materials"):format(r.priced, r.n) }
    if r.newest then parts[#parts + 1] = ("newest %s old"):format(ns.prices.ageText(r.newest)) end
    parts[#parts + 1] = r.feed and "price feed: has data" or "price feed: none yet"
    self.age:SetText(table.concat(parts, "  \194\183  "))
    local y = 10 + (self.text:GetStringHeight() or 14) + 4 + (self.age:GetStringHeight() or 12) + 10
    local x = 12
    for _, b in ipairs({ self.scan, self.feed, self.anyway }) do
      local show = b ~= self.feed or r.auctions
      b:SetShown(show)
      if show then
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", x, -y)
        x = x + b:GetWidth() + 8
      end
    end
    stack:SetHeightOf(self, math.floor(y + 22 + 12 + 0.5))
  end
  stack:Add(gate, 1, 8)
  O.gate = gate
  local row = UI.ButtonRow(stack, {
    { label = "Calculate", width = 150, style = "accent", onClick = function()
      -- a route is worked out a little per frame (the game never stops); while it runs this button cancels it
      if ns.plans.busy() then ns.plans.cancel() O.refreshPlanner() return end
      local skill = O.selected()
      local job, err, why = ns.plans.calculateAsync(skill, O.targetOf(skill), O.fromOf(skill), { gate = true })
      if not job and why ~= "noprices" then app:Print(err) end
      O.refreshPlanner()
    end, desc = "Work out the cheapest route with today's prices and keep it for this character. While it works, the button cancels (the route you had stays)." },
    { label = "Open guide", width = 130, onClick = function() if ns.guide then ns.guide.open(O.selected()) end end,
      desc = "The small checklist window that walks the route as you craft." },
    { label = "Forget route", width = 110, onClick = function()
      if ns.plans.forget(O.selected()) then app:Print("route forgotten. Undo brings it back.") end
      O.refreshPlanner()
    end, desc = "Takes this profession's route away: back to no route. Undo brings it back.",
      keywords = { "forget", "delete", "remove", "clear", "route" } },
    { label = "Undo", width = 70, onClick = function()
      ns.plans.undo(O.selected())
      O.refreshPlanner()
    end, desc = "Back to the route you had before the last Calculate or Forget route, with the steps you had marked done.",
      keywords = { "undo", "back", "previous", "route" } },
    refresh = function(f)
      local saved = ns.plans.current(O.selected(), O.targetOf(O.selected()))
      local busy = ns.plans.busy()
      f.buttons[1]:SetText(busy and "Cancel" or saved and "Recalculate" or "Calculate")
      -- no prices to plan with: the block above says what to do; Calculate waits
      local skill = O.selected()
      local r = skill and ns.prices.readiness(skill, O.fromOf(skill), O.targetOf(skill))
      f.buttons[1]:SetUsable(busy or not r or r.ok or (ns.plans.saved(skill) and ns.plans.saved(skill).unchecked) or false)
      f.buttons[2]:SetUsable(ns.plans.saved(O.selected()) ~= nil)
      f.buttons[3]:SetUsable(not busy and ns.plans.saved(O.selected()) ~= nil)
      f.buttons[4]:SetUsable(not busy and ns.plans.canUndo(O.selected()))
    end,
  })
  O.buttons = row

  -- the route being worked out: a bar under the buttons while it runs, nothing otherwise
  local prog = CreateFrame("Frame")
  prog:SetSize(stack.width, 1)
  prog.bar = ns.widgets.Progress(prog, stack.width, T)
  prog.bar:SetPoint("TOPLEFT", 0, -4)
  prog.bar:Hide()
  function prog:Refresh() O.showProgress(ns.plans.job) end
  stack:Add(prog, 1, 0)
  O.progress = prog
  function O.showProgress(job)
    local on = job ~= nil
    if on then prog.bar:Set(job) end
    if prog.bar:IsShown() ~= on then
      prog.bar:SetShown(on)
      stack:SetHeightOf(prog, on and 30 or 1)
      if O.buttons and O.buttons.Refresh then O.buttons:Refresh() end
    end
  end

  UI.Header(stack, "Route")
  local info = UI.Note(stack, function()
    local skill = O.selected()
    local route = ns.plans.saved(skill)
    if not route then return "No route yet. Pick a target and press Calculate." end
    local parts = { ("%s %d to %d, calculated %s for %s."):format(ns.profName(skill), route.from, route.to,
      date("%d %b %H:%M", route.at), route.side == "h" and "Horde" or "Alliance") }
    if route.to ~= O.targetOf(skill) or route.key ~= ns.plans.keyOf(S()) then
      parts[#parts + 1] = "|cffffd100The target or a switch changed: press Calculate for a new route.|r"
    end
    if route.unchecked then
      parts[#parts + 1] = "|cffffb040Not price-checked: this route was planned with vendor prices only (no auction house prices then). What only the AH sells has no price, and the route may not be the cheapest. Scan the AH and Recalculate.|r"
    end
    for _, l in ipairs(ns.plans.preferLines(route)) do parts[#parts + 1] = l.text end
    if route.estimated and not route.unchecked then
      parts[#parts + 1] = "\226\137\136 Some materials have no price: the route chose by an estimate, and totals count only real prices."
    end
    local ids = {}
    for _, x in ipairs(route.raw or {}) do ids[#ids + 1] = x.id end
    local newest, oldest, src = ns.prices.ages(ids)
    if src and newest then
      local old = oldest and oldest > 86400 * 2
      parts[#parts + 1] = ("%sAuction prices (%s): %s to %s old.%s|r"):format(old and "|cffffd100" or "|cff8d94a3", src,
        ns.prices.ageText(newest), ns.prices.ageText(oldest), old and " Scan the auction house and recalculate for today's." or "")
    elseif not src and not route.unchecked and (ns.prices.auctionsLoaded() or ns.prices.auctionatorLoaded()) then
      parts[#parts + 1] = "|cffffd100No auction prices for this route yet: scan the auction house, then recalculate.|r"
    end
    return table.concat(parts, " ")
  end)
  O.info = info

  -- tiles and the bar
  local box = CreateFrame("Frame")
  local TH = ns.widgets.TILE_H
  box:SetSize(stack.width, TH + 48)
  box.tiles = ns.widgets.Tiles(box, 4, stack.width, T, { lead = true })
  box.tiles:SetPoint("TOPLEFT", 0, 0)
  box.resale = UI.Text(box, T.fontSmall + 1, T.muted)
  box.resale:SetPoint("TOPLEFT", 0, -(TH + 6))
  box.resale:SetPoint("RIGHT", 0, 0)
  box.resale:SetWordWrap(false)
  box.bar = ns.widgets.SkillBar(box, stack.width, T, 8)
  box.bar:SetPoint("TOPLEFT", 0, -(TH + 24))
  stack:Add(box, TH + 48, 8)
  O.box = box

  -- what the route needs, by where you get it, one click from its group below: "Need: AH 45g 20s  Vendors 38g ..."
  local strip = CreateFrame("Frame")
  strip:SetSize(stack.width, 24)
  strip.label = UI.Text(strip, T.fontSmall + 1, T.muted)
  strip.label:SetPoint("LEFT", 0, 0)
  strip.label:SetText("Need:")
  strip.chips = {}
  function strip:Refresh()
    local route = ns.plans.saved(O.selected())
    local g = route and ns.plans.needs(route, (ns.plans.skillNow(O.selected()))) or nil
    local items = ns.needsView.summary(g)
    local x = 40
    for i, it in ipairs(items) do
      local c = self.chips[i]
      if not c then
        c = ns.widgets.Chip(self, "", function(b) O.jumpTo(b.key) end, 100)
        self.chips[i] = c
      end
      c.key = it.key
      -- planned with vendor prices only: what the AH sells has no price yet, never "0c"
      local amount = (route.unchecked and it.key == "ah") and "|cff8d94a3no prices yet|r" or ns.money(it.amount)
      c:SetText(("%s  %s"):format(it.label, amount))
      local w = math.max(70, (c.label.GetStringWidth and c.label:GetStringWidth() or 80) + 20)
      c:SetWidth(w)
      c:ClearAllPoints()
      c:SetPoint("LEFT", x, 0)
      c:Show()
      x = x + w + 6
    end
    for i = #items + 1, #self.chips do self.chips[i]:Hide() end
    self.label:SetShown(#items > 0)
  end
  stack:Add(strip, 24, 8)
  O.strip = strip

  local list = UI.List(stack, {
    rowHeight = 40, max = 80, icon = function(row)
      if row.kind == "train" then return ns.profIcon(O.selected()) end
      if row.kind == "stall" then return "Interface\Icons\INV_Misc_QuestionMark" end
      if row.kind == "tool" then return (select(2, ns.itemInfo(row.tl.item or 0))) end
      return ns.recipeIcon(ns.plans.recipe(O.selected(), row.st.spell))
    end,
    empty = "The steps show here once you press Calculate.",
    items = function() return routeRows(ns.plans.saved(O.selected())) end,
    title = function(row) return O.rowTitle(row, O.selected()) end,
    detail = function(row) return O.rowDetail(row, O.selected()) end,
    color = function(row)
      if row.kind == "train" then return T.gold end
      if row.kind == "stall" then return T.danger end
      if row.kind == "tool" then return T.gold end
      if row.st.known then return T.text end
      return nil
    end,
    tooltip = function(row) return O.rowTooltip(row, O.selected()) end,
    onClick = function(row)
      if row.kind == "step" then ns.browser.modifiedClick(ns.plans.recipe(O.selected(), row.st.spell)) end
    end,
    buttons = { { label = "Map", width = 56, shown = function(row) return O.rowNpcs(row, O.selected()) ~= nil end,
      onClick = function(row)
        local id = ns.map.nearest(O.rowNpcs(row, O.selected()))
        if id then ns.map.pin(id, { why = row.kind == "step" and "Learn" or "Go to", what = row.kind == "step" and ns.plans.recipe(O.selected(), row.st.spell) and ns.plans.recipe(O.selected(), row.st.spell).name or nil, source = ns.profName(O.selected()) .. " route" }) else app:Print("no one for your side in the data.") end
      end } },
  })
  O.list = list

  -- what the rest of the route needs, grouped by where you get it (NeedsView.lua)
  UI.Header(stack, "What you need", "The rest of the route, by where you get it: each group has its total and its button. Ticks off as things land in your bags.")
  O.needs = ns.needsView.Build(stack, {
    route = function() return ns.plans.saved(O.selected()) end,
    skillNow = function() return (ns.plans.skillNow(O.selected())) end,
    onChange = function() O.refreshPlanner() end,
    print = function(msg) app:Print(msg) end,
  })

  -- earlier routes on this character: read-only, one click makes one current again
  UI.Header(stack, "Earlier routes", "The last routes worked out on this character, with what they were estimated to cost then.")
  UI.List(stack, {
    rowHeight = 40, max = 10,
    empty = "None yet: each route you calculate is kept here.",
    items = function()
      local out, cur = {}, ns.plans.saved(O.selected())
      for _, h in ipairs(ns.plans.history()) do if not ns.plans.sameRoute(h.route, cur) then out[#out + 1] = h end end
      return out
    end,
    icon = function(h) return ns.profIcon(h.skill) end,
    title = function(h) return ("%s %d to %d"):format(ns.profName(h.skill), h.from, h.to) end,
    detail = function(h) return ("Calculated %s. Estimate then: %s in total."):format(date("%d %b %H:%M", h.at), ns.money(h.total)) end,
    tooltip = function(h)
      local g = h.groups or {}
      return { ("%s %d to %d"):format(ns.profName(h.skill), h.from, h.to), ("Calculated %s."):format(date("%d %b %H:%M", h.at)),
        ("Estimate then: %s in total. Auction house %s, vendors %s, trainers %s, patterns %s."):format(ns.money(h.total),
          ns.money(g.ah or 0), ns.money(g.vendors or 0), ns.money(g.trainers or 0), ns.money(g.patterns or 0)),
        "Use again makes it your current route (Undo brings back the one you have now)." }
    end,
    buttons = { { label = "Use again", width = 90, onClick = function(h)
      if ns.plans.useAgain(h) then O.skill = h.skill; app:Print(("back on the %s route %d to %d."):format(ns.profName(h.skill), h.from, h.to)) end
      O.refreshPlanner()
    end } },
  })

  function O.refreshPlanner()
    local skill = O.selected()
    local route = ns.plans.saved(skill)
    if route then
      local a, b, c, d = tilesText(route)
      local function tip(text, x)
        if not x.missing or #x.missing == 0 then return text end
        local lines = { text, ("No price yet (%d):"):format(#x.missing) }
        for i, n in ipairs(x.missing) do
          if i > 12 then lines[#lines + 1] = ("and %d more"):format(#x.missing - 12) break end
          lines[#lines + 1] = "  " .. n
        end
        return lines
      end
      box.tiles:Set(1, d.atLeast and "TOTAL, AT LEAST" or "TOTAL", d.value, tip(d.atLeast
        and "Materials, patterns and trainers with a price. What has no price yet isn't in it: never a guessed price."
        or "Materials, patterns and trainers. Never a guessed price.", d), d.note)
      box.tiles:Set(2, "MATERIALS", a.value, tip("What the materials you don't have yet cost (the AH and vendors).", a), a.note)
      box.tiles:Set(3, "PATTERNS", b.value, tip("Vendor patterns (and auction house patterns, when that switch is on) for recipes you don't know yet.", b), b.note)
      box.tiles:Set(4, "TRAINERS", c.value, "Recipe fees and rank training.", c.note)
      -- what comes back for sure (vendor prices, goods that sell every day) chose the route; the rest is a maybe
      -- short: what the crafts bring back for sure is in the total; what the auction house might pay is not
      local backText = route.back and ("Crafts bring back %s in total (counted)"):format(ns.money(route.back)) or nil
      local resaleText = route.resale and ("AH resale up to %s (not counted)"):format(ns.money(route.resale)) or nil
      box.resale:SetText(backText and resaleText and (backText .. ";  " .. resaleText) or backText or resaleText or "")
      local rank = ns.plans.skillNow(skill)
      box.bar:Set(rank or route.from, 0, route.to)
    else
      for i, l in ipairs({ "TOTAL", "MATERIALS", "PATTERNS", "TRAINERS" }) do box.tiles:Set(i, l, "\226\128\148") end
      box.resale:SetText("")
      box.bar:Set(ns.plans.skillNow(skill) or 0, 0, O.targetOf(skill))
    end
    stack:RefreshAll()
  end
  O.refreshPlanner()
end, { icon = "hammer", desc = "The cheapest reliable route to your target, at today's prices." })

---------------------------------------------------------------------------------------------------------------------
-- Recipes and the Crafting list (their own windows; these pages open them and hold their settings)

app:Section("recipes", "Recipes", function(stack)
  UI.Header(stack, "Recipe browser")
  UI.ButtonRow(stack, {
    { label = "Open recipe browser", width = 180, style = "accent", onClick = function() ns.browserWindow.open() end,
      desc = "Its own window: it stays open when this one closes.", keywords = { "browser", "recipes", "all recipes", "search" } },
  })
  UI.Stat(stack, "In the data", function()
    local n, unknown = 0, 0
    local side = ns.side()
    for _, p in ipairs(ns.professionList()) do
      for _, r in ipairs(ns.recipes(p.id) or {}) do
        n = n + 1
        if not ns.browser.hasSource(r, side) then unknown = unknown + 1 end
      end
    end
    return ("%d recipes, %d with no known source yet"):format(n, unknown)
  end)
  app:Widget(stack, "browser.otherside")
  app:Widget(stack, "windows.scale")
  UI.Note(stack, "\"Source unknown\" means no trainer, vendor, drop or quest for the recipe is in EverlookDB's data yet: the addon never guesses one. A learn skill marked ~ is an estimate.")
end, { icon = "book", desc = "Every recipe of a profession, learned or not: search by name or reagent, where each reagent comes from, how to learn it, and which of your characters know it." })

app:Section("list", "Crafting queue", function(stack)
  UI.Header(stack, "Crafting queue")
  UI.ButtonRow(stack, {
    { label = "Open crafting queue", width = 180, style = "accent", onClick = function() ns.listWindow.open() end,
      desc = "Its own window: it stays open when this one closes.", keywords = { "plan", "queue", "craft list", "crafting list", "shopping", "materials", "craft next", "keep in stock", "restock" } },
  })
  UI.Stat(stack, "In your queue", function()
    local tree = ns.craftList.tree()
    if #tree.roots == 0 then return "|cff8d94a3nothing yet|r" end
    return ("%d recipe%s, %d material%s to buy"):format(#tree.roots, #tree.roots == 1 and "" or "s", #tree.missing, #tree.missing == 1 and "" or "s")
  end)
  UI.Stat(stack, "Shopping list", function()
    local api = rawget(_G, "EverlookDBAuctionsAPI")
    if api and (api.version or 0) >= 2 then return "|cff62cf88EverlookDB Auctions found|r" end
    if api then return "|cffffd100update EverlookDB Auctions for shopping lists|r" end
    return "|cff8d94a3EverlookDB Auctions not installed|r"
  end)
  UI.Note(stack, "One queue for everything you plan to craft: add to it from the recipe browser, by right-clicking a recipe in your profession window, with \"Queue next steps\" in the skill-up guide, and from Crafting profit in EverlookDB Auctions (it shares this queue). In the profession window, the button \"Craft next\" under it crafts the first recipe that is ready, skipping those without materials; each craft takes one off its count. Keep: how many of an item to keep in stock; the count then refills itself, counting bags, bank, mail, alts and auctions. Materials you can make break down into their own materials when one of your characters knows the recipe; right-click one in the queue to buy it instead. Vendor goods have a Map button to the nearest vendor and stay off the shopping list. \"Send missing to Auctions\" saves the rest as the shopping list \"Crafting queue\" in EverlookDB Auctions (else Auctionator); its Buy materials buys for the whole queue.")
end, { icon = "list", desc = "Queue what to craft: every material, what you have in bags, bank, mail and on your other characters, craft or buy, what is missing, and Craft next in the profession window." })

setting("favor.bags", "favorBagsFree", "Merchant's Favor: count my bags as free",
  "Crates and materials you have on your characters cost nothing in the Merchant's Favor ranking. Off: they count at their auction price.",
  { "favor", "crate", "waylaid", "bags", "free", "owned" })

app:Section("favor", "Merchant's Favor", function(stack)
  UI.Header(stack, "Waylaid Crates")
  UI.ButtonRow(stack, {
    { label = "Open Merchant's Favor", width = 190, style = "accent", onClick = function() ns.favorWindow.open() end,
      desc = "Its own window: it stays open when this one closes.", keywords = { "favor", "crate", "waylaid", "trade logistics", "reputation" } },
  })
  UI.Stat(stack, "Cheapest crate", function()
    local best = ns.favor.current()[1]
    if not best or not best.perFavor then return "|cff8d94a3no prices yet|r" end
    return ("%s, %s"):format((ns.itemInfo(best.c.id):gsub("^Waylaid Crate: ", "")), ns.favor.perFavorText(best))
  end)
  app:Widget(stack, "favor.bags")
  UI.Note(stack, "A Waylaid Crate lists several bundles; fill it with ONE and hand the Sealed Crate to Marcy Baker (Three Corners, Redridge) or Dokimi (west of the Crossroads) for Merchant's Favor. Its cost here is the crate on the auction house plus the cheapest bundle, each item bought or crafted (a recipe one of your characters knows), whichever is cheaper. Crate turn-ins give no Trade Logistics reputation. Performance Bonus doubles the Favor 5-15% of the time and isn't counted. Artisan crates' Favor isn't known yet.")
end, { icon = "bag", desc = "Which Waylaid Crate gives the most Merchant's Favor for the least gold, at today's prices." })

app:Section("writs", "Craftsman's Writs", function(stack)
  UI.Header(stack, "Craftsman's Writs")
  UI.ButtonRow(stack, {
    { label = "Open Craftsman's Writs", width = 190, style = "accent", onClick = function() ns.writsWindow.open() end,
      desc = "Its own window: it stays open when this one closes.",
      keywords = { "writ", "writs", "craftsman", "reputation", "rep", "trade logistics", "commerce authority", "supply and logistics" } },
  })
  UI.Stat(stack, "Your standing", function()
    local st = ns.writs.status()
    return ("%s: %s"):format(st.name, ns.writs.STANDINGS[st.standing])
  end)
  UI.Note(stack, "A Sealed Writ drops from monsters all over the world and opens into a random Craftsman's Writ of its rank. Hand in the writ and the crafted item it asks for at its customer (you don't need the profession) for Azeroth Commerce Authority or Durotar Supply and Logistics reputation: Journeyman +175, Expert +225 (level 20), Artisan +300 (level 35). Each writ once per character. \"You're Hired!\" (+3,000) and \"Special Deliveries\" (+4,000) from Dokimi or Marcy Baker are in the plan too. Writs aren't bound, so the plan buys the cheapest ones per reputation on the auction house, with the item bought or crafted (a recipe one of your characters knows), whichever is cheaper.")
end, { icon = "scroll", desc = "Reputation with your side's trade-logistics faction for the least gold: what to buy, what to hand in today, and where." })

---------------------------------------------------------------------------------------------------------------------
-- Characters and stock

local function ago(t)
  if not t then return "never" end
  local d = time() - t
  if d < 3600 then return math.max(1, math.floor(d / 60)) .. " min ago" end
  if d < 86400 * 2 then return math.floor(d / 3600) .. " h ago" end
  return math.floor(d / 86400) .. " days ago"
end

local function charRows()
  local out = {}
  for guid, c in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do out[#out + 1] = { guid = guid, c = c } end
  table.sort(out, function(x, y) return (x.c.name or "") < (y.c.name or "") end)
  return out
end

app:Section("characters", "Characters", function(stack)
  UI.Header(stack, "Characters", "Your characters this addon has seen, their professions and what they carry. Kept only on this PC, in this addon's own saved variables: never uploaded.")
  UI.List(stack, {
    rowHeight = 40,
    empty = "No characters yet. Log in and open your bags.",
    icon = function() return "user" end,
    items = charRows,
    title = function(e)
      local c = e.c
      return ("%s%s|r  |cff8d94a3%s \194\183 %s|r"):format(e.guid == ns.guid() and "|cffffd100" or "|cffffffff", c.name or "?",
        c.realm or (c.realmID and ("realm " .. c.realmID)) or "?",
        c.side == "h" and "Horde" or "Alliance")
    end,
    detail = function(e)
      local c = e.c
      local profs = {}
      for id, p in pairs(c.profs or {}) do
        if ns.DATA.profs[id] then profs[#profs + 1] = ("%s %s"):format(ns.profName(id), p.rank or "?") end
      end
      table.sort(profs)
      local profText = #profs > 0 and table.concat(profs, ", ") or "no professions read"
      local k = ns.stock.charCounts(c)
      if k.shared then
        -- counted by EverlookDB Auctions: its bags, never this addon's old copy
        if not k.bags then return ("%s  \194\183  bags not seen yet"):format(profText) end
        return ("%s  \194\183  %d in bags%s"):format(profText, k.bags, k.seenAt and (" (seen " .. ago(k.seenAt) .. ")") or "")
      end
      return ("%s  \194\183  %d in bags, %d in bank (bank %s)"):format(profText, k.bags or 0, k.bank or 0, ago(k.bankAt))
    end,
    buttons = { { label = "Forget", width = 80, confirm = true, shown = function(e) return e.guid ~= ns.guid() end,
      onClick = function(e) EverlookCraftDB.chars[e.guid] = nil; app:Refresh() end } },
  })
  UI.Note(stack, "Open each character's bank once so its bank counts. Materials on your other characters of the same faction on this realm (or a connected one) count as owned unless \"Don't count my alts' materials\" is on.")
end, { icon = "user" })

---------------------------------------------------------------------------------------------------------------------
-- Prices

app:Section("prices", "Prices", function(stack)
  UI.Header(stack, "Prices", "Where the planner's prices come from. A material with no price shows \"?\": it is never guessed in a total.")
  UI.Stat(stack, "EverlookDB Auctions", function()
    return ns.prices.auctionsLoaded() and "|cff62cf88found|r: lowest buyout of your realm's scans" or "|cff8d94a3not installed|r"
  end)
  UI.Stat(stack, "Auctionator", function()
    return ns.prices.auctionatorLoaded() and "|cff62cf88found|r: its last scan" or "|cff8d94a3not installed|r"
  end)
  app:Widget(stack, "auctions")
  app:Widget(stack, "auctionator")
  UI.Header(stack, "Vendors")
  UI.Note(stack, "Vendor goods (thread, dyes, vials, flux) cost what a merchant last showed you, else what WoW Forever's vendors charge in EverlookDB's data. Visiting a merchant updates them; a merchant with only a few in stock is never used. When the auction house sells a vendor good for less, the cheaper price counts.")
end, { icon = "coins" })

---------------------------------------------------------------------------------------------------------------------
-- Guide

app:Section("guide", "Guide window", function(stack)
  UI.Header(stack, "Guide window", "A small checklist that walks your route: what to buy at the auction house and vendors, materials still needed, and the steps with your live skill.")
  app:Widget(stack, "guide.scale")
  app:Widget(stack, "guide.rows")
  app:Widget(stack, "guide.lock")
  app:Widget(stack, "guide.auto")
  UI.ButtonRow(stack, {
    { label = "Open guide", width = 140, style = "accent", onClick = function() if ns.guide then ns.guide.open() end end,
      desc = "Opens the guide of your last route.", keywords = { "show", "checklist" } },
  })
  UI.Note(stack, "Right-click a step in the guide to mark it done (or not). The guide selects the step's recipe in your profession window; crafting stays with the game's Create button. Under What you need, Make instead and Buy instead switch a material between crafting it and buying it; at an open merchant, Buy all here gets what the route still lacks from that vendor.")
end, { icon = "check" })

---------------------------------------------------------------------------------------------------------------------
-- About

app:Section("about", "About", function(stack)
  UI.Header(stack, "About", "Data from everlookdb.com, the same rules as the site's professions guide.")
  UI.Note(stack, "Every step must reliably give its skill-ups: a recipe you know, or one you can learn now for your faction (a trainer, a teacher outside a dungeon, a vendor pattern). Dungeon, drop, quest and unknown recipes are never in the route; a reputation vendor's pattern only once you have the standing. A learn skill marked ~ is an estimate.")
  UI.Note(stack, "Orange recipes come first because they always give a point, then yellow ones; a yellow one replaces an orange one only when the orange one would cost more than twice as much per point. Green is used only when nothing orange or yellow exists, and the step says so. Among those the planner takes the least gold per skill point, after what a craft gets back for sure: its vendor price, or its auction price for potions, bolts, bars and other goods that sell every day. When two recipes cost about the same, the one whose product is worth more wins.")
  UI.Header(stack, "Sources")
  UI.Note(stack, "WoW Forever client data, classic-db (CMaNGOS, GPL-3.0), Efficient Games' EG Link (CC BY 4.0, changed by EverlookDB) and AllTheThings (MIT, changed by EverlookDB). Prices: EverlookDB Auctions or Auctionator, on your PC.")
  UI.Stat(stack, "Data build", function() return ns.DATA and ns.DATA.build or "?" end)
  UI.Header(stack, "Chat commands")
  UI.Note(stack, "/ecraft  the skill-up guide, or the planner when you have no route (also /eprof)\n/ecraft options  this window\n/ecraft plan [profession]  the planner\n/ecraft guide  the guide window\n/ecraft recipes [words]  the recipe browser, searching for words\n/ecraft queue  the crafting queue (also /ecraft list)\n/ecraft queue add <recipe> [count]  queue a recipe\n/ecraft queue keep <recipe> <count>  keep that many in stock (0: off)\n/ecraft queue next  queue the guide's next steps\n/ecraft queue clear  empty it\n/ecraft favor  Waylaid Crates ranked by gold per Merchant's Favor\n/ecraft writs  Craftsman's Writs: reputation plan and what to hand in\n/ecraft trade  the trade faction plan: what this character has done and what to do next\n/ecraft colors [on | off]  the profession window colours (was CraftColors)\n/ecraft skillcards [on | off | move | reset | test]  the skill-up cards\n/ecraft status  what the addon knows\n/ecraft search <words>  find a setting\n/ecraft help  all of this in chat")
end, { icon = "info" })

---------------------------------------------------------------------------------------------------------------------
-- Commands

-- Opens the main window on the Skill-up planner, on a profession (a skill line, or the start of its name) when given.
-- Returns the window.
function ns.openPlanner(prof)
  if type(prof) == "number" and ns.DATA.profs[prof] then
    O.skill, O.target, O.targetFor = prof, nil, nil
  elseif type(prof) == "string" and U.Trim(prof) ~= "" then
    local rest = U.Trim(prof):lower()
    for _, p in ipairs(ns.professionList()) do
      if p.name:lower():sub(1, #rest) == rest then O.skill, O.target, O.targetFor = p.id, nil, nil break end
    end
  end
  app:Open("planner")
  if O.refreshPlanner then O.refreshPlanner() end
  return app.window
end

-- The professions the planner can plan, yours first: { { id, name, rank, max (nil when not yours) } }
function ns.plannerProfessions()
  local out, mine = {}, {}
  for _, m in ipairs(myProfs()) do
    mine[m.id] = true
    out[#out + 1] = { id = m.id, name = ns.profName(m.id), rank = m.p.rank, max = m.p.max }
  end
  for _, p in ipairs(ns.professionList()) do
    if not mine[p.id] and #(ns.recipes(p.id) or {}) > 0 then out[#out + 1] = { id = p.id, name = p.name } end
  end
  return out
end

-- A bare /ecraft opens what you use: the skill-up guide when a route is saved, else the planner. The guide's gear
-- (and /ecraft options) opens this window with every setting.
function app:Toggle()
  if self:IsShown() then self:Close() return end
  local g = ns.guide
  if g and g.frame and g.frame:IsShown() then g.frame:Hide() return end
  local skill = (g and g.skill) or (EverlookCraftChar and EverlookCraftChar.lastSkill)
  if g and skill and ns.plans.saved(skill) then g.open(skill) return end
  ns.openPlanner()
end

app:Command("plan", "plan [profession]", "the Skill-up planner, for a profession", function(rest)
  ns.openPlanner(rest)
end, { "planner", "route" })

app:Command("guide", "guide", "open or close the guide window", function()
  if ns.guide then ns.guide.toggle() end
end)

app:Command("recipes", "recipes [words]", "the recipe browser, searching for a recipe or reagent", function(rest)
  rest = U.Trim(rest or "")
  if rest == "" then ns.browserWindow.toggle() return end
  -- a profession's name picks it; anything else is a search
  for _, p in ipairs(ns.professionList()) do
    if p.name:lower() == rest:lower() then ns.browserWindow.open(p.id, "") return end
  end
  ns.browserWindow.open(nil, rest)
end, { "recipe", "browser", "browse" })

app:Command("queue", "queue [add <recipe> [count] | keep <recipe> <count> | next | clear]", "the crafting queue", function(rest)
  rest = U.Trim(rest or "")
  local verb, args = rest:match("^(%S+)%s*(.*)$")
  verb = verb and verb:lower()
  if verb == "add" then
    local name, n = args:match("^(.-)%s+(%d+)$")
    name = name or args
    local r = ns.browser.findByName(name)
    if not r then app:Print(("no recipe called \"%s\"."):format(name)) return end
    ns.craftList.add(r.spell, tonumber(n) or 1)
    app:Print(ns.craftList.addedText(r))
    ns.listWindow.open()
  elseif verb == "keep" then
    local name, n = args:match("^(.-)%s+(%d+)$")
    local r = name and ns.browser.findByName(name)
    if not r then app:Print("/ecraft queue keep <recipe> <count>, like: keep bolt of silk cloth 20") return end
    if not ns.craftList.setKeep(r.spell, tonumber(n)) then app:Print(r.name .. " makes no item to keep.") return end
    local e = ns.craftList.find(r.spell)
    app:Print(e and e.keep and ("keeping %d of %s: %d to craft now."):format(e.keep, r.name, e.n)
      or ("%s: no longer kept in stock."):format(r.name))
    ns.listWindow.open()
  elseif verb == "next" then
    if ns.guide then ns.guide.queueNext(3) end
  elseif verb == "clear" then
    ns.craftList.clear()
    app:Print(("your crafting plan \"%s\" is empty."):format(ns.craftList.planName()))
  else
    ns.listWindow.toggle()
  end
end, { "list", "craft", "craftlist" })

app:Command("favor", "favor", "Merchant's Favor: Waylaid Crates ranked by gold per Favor", function()
  ns.favorWindow.toggle()
end, { "crates", "crate", "waylaid" })

app:Command("writs", "writs", "Craftsman's Writs: reputation plan and what to hand in", function()
  ns.writsWindow.toggle()
end, { "writ", "craftsman" })

app:Command("trade", "trade", "the trade faction plan: what this character has done and what to do next", function()
  ns.tradePlanWindow.toggle()
end, { "faction", "camp", "camps", "tradeplan" })

app:StatusLines(function()
  local chars, profs = 0, 0
  for _, c in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do
    chars = chars + 1
    for _ in pairs(c.profs or {}) do profs = profs + 1 end
  end
  local lines = { ("%d characters, %d professions read. Prices: %s."):format(chars, profs,
    ns.prices.auctionsLoaded() and "EverlookDB Auctions" or ns.prices.auctionatorLoaded() and "Auctionator" or "none (vendor goods only)") }
  local list = ns.craftList.entries()
  if #list > 0 then lines[#lines + 1] = ("Crafting queue: %d recipes."):format(#list) end
  for skill, r in pairs(EverlookCraftChar and EverlookCraftChar.routes or {}) do
    lines[#lines + 1] = ("Route: %s %d to %d, %d steps."):format(ns.profName(skill), r.from, r.to, #r.steps)
  end
  return lines
end)

ns.onRoute = function() if O.refreshPlanner and app:IsShown() then O.refreshPlanner() end end
-- a route being worked out: the planner's bar moves with it (only the bar: the page is drawn again when it is done)
local prevProgress = ns.onPlanProgress
ns.onPlanProgress = function(job, running)
  if prevProgress then prevProgress(job, running) end
  if O.showProgress then
    O.showProgress(running)
    if not running and app:IsShown() and O.refreshPlanner then O.refreshPlanner() end
  end
end
ns.onSkills = function() if O.refreshPlanner and app:IsShown() then O.refreshPlanner() end end

app:RegisterSlash("EVERLOOKCRAFT") -- /ecraft, also /eprof
