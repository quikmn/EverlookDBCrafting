-- EverlookDB Crafting: a small read-only API for other addons (EverlookDB Auctions, CraftColors).
--
--   local api = EverlookCraftAPI
--   if api and api.version >= 1 then
--     local r = api.recipe(spellID)
--   end
--
--   api.version          number: goes up by one whenever something is added; nothing is ever removed
--   api.recipe(spell)    { name, learn, yellow, green, gray, learnKnown, mats = { { item, n } }, creates, yield } or nil:
--                        the recipe's skill colours (learn is an estimate unless learnKnown) and its reagents (the
--                        server's, where a profession window showed others than the client data)
--   api.chance(spell, s) the chance (0-1) that one craft raises skill s, or nil when the recipe is unknown
--   api.stock(item)      { bags, bank, alts }: how many this character has and how many your other characters have
--                        (the totals only; names are not handed out)
--   api.knownBy(spell)   how many of your characters know the recipe (a number; names stay in this addon)
--   api.guildKnows(spell) (v2) { name, ... }: guild members who told this session (guild sharing) that they know the
--                        recipe, sorted; empty when sharing is off. In memory only: never saved anywhere
--   api.professionColors() (v3) true when this addon colours the profession window's recipe names (the module that
--                        was CraftColors): CraftColors v0.6.0+ then stands down, so only one draws
--   api.favorBest(n)     (v4) the n (default 3) best Waylaid Crates for Merchant's Favor, as the Merchant's Favor
--                        window ranks them with its saved filters: { { id, name, favor, total, perFavor,
--                        perFavorText ("~1s 20c per Favor"), fill ("fill: 20 Peacebloom, auction house") } }; only
--                        ranked crates (ones with a price and a known Favor)
--   api.openFavor()      (v4) opens the Merchant's Favor window
--   api.embedFavor(parent) (v5) shows the whole Merchant's Favor list (filters, crates, "Add to shopping list")
--                        inside parent: EverlookDB Auctions' main window has it as its Merchant's Favor page
--   api.characters()     (v6) your characters who can trade with this one (this realm or a connected one, the same
--                        faction) and know recipes: { { key (the character's GUID, as this addon keys them), name,
--                        class (file name, "MAGE"), level, me (true for the one you're on), profs = { { skill (skill
--                        line), name ("Tailoring"), rank, max, known (recipes known) } } } }, you first, then by name
--   api.recipesOf(key)   (v6) the recipes a character from api.characters() knows that make an item: { { spell, name,
--                        skill (skill line), learn, creates, yield, mats = { { item, n } } } } (the server's reagents
--                        where a profession window showed others); nil for a character it doesn't list
--   api.bagsOf(key)      (v6) what that character had in its bags when last seen: { [item] = n }; nil as above
--   api.allRecipes()     (v7) every recipe in the data that makes an item and can be learned on your side: { { spell,
--                        name, skill (skill line), prof ("Tailoring"), learn, learnKnown, creates, yield, mats = { { item,
--                        n } }, item (the recipe item, or nil), fee (the trainer's fee in copper, or nil), price (what a
--                        vendor asks for the recipe item, copper, or nil), tier (0 trainer, 1 teacher or unlimited
--                        vendor, 2 limited vendor, 3 hard, 9 none), why ("drop", "quest", "rep", ... or ""), trained
--                        (a trainer teaches it), auto (taught with the rank) } }, by skill line then learn skill
--   The crafting queue (v8): this addon owns it (account wide, this PC only); EverlookDB Auctions reads and writes it.
--   api.queue()          { { spell, name, n (crafts to go), keep (how many to keep in stock, or nil), creates, yield,
--                        skill, prof, mats = { { item, n } }, status ("ready", "materials", "skill", "cooldown",
--                        "stocked"), statusText ("ready: 3 now"), can (crafts the bags allow now), profit (one craft
--                        after the 5% cut, or nil) } }, in queue order (Craft next goes top to bottom)
--   api.queueCount(spell) crafts queued of a recipe (0 when it isn't queued)
--   api.queueAdd(spell, n) adds n crafts (an entry already there grows); true, or false for a recipe the data lacks
--   api.queueSet(spell, n) sets the count (0 takes it off, unless it is kept in stock); adds the recipe when missing
--   api.queueRemove(spell) takes a recipe off the queue
--   api.queueKeep(spell, n) keep n of its item in stock (0 or nil: off): the count refills itself from what you have
--   api.queueClear()     empties the queue
--   api.queueMissing()   what the whole queue still needs to buy, after what you have on every character (shared out
--                        in queue order; materials you can make broken down, as the queue window shows them):
--                        { { item, n, vendor (a vendor sells it) } }
--   api.onQueue(fn)      fn() after the queue changes (an add, a craft, a refill)
--   api.openQueue()      opens the queue window
--   api.professions()    (v9) the professions the Skill-up planner can plan, yours first: { { id (skill line), name,
--                        rank, max (both nil for one you don't have) } }
--   api.openPlanner(id)  (v9) opens the Skill-up planner on that profession (a skill line; nil: the last one used),
--                        next to the window it was opened from
--   Plans (v10): the queue is a set of named plans, one open at a time; every queue call above works on the open one.
--   api.queuePlan()      the open plan: { id, name, char (the character it is for, or nil), n (recipes in it), plans
--                        (how many plans there are) }
--   api.queuePlans()     every plan: { { id, name, char, n, active } }
--   api.queueSetPlan(id) opens that plan (the queue window and every Queue button then use it); true or false
--
-- Every call reads what is already saved (the queue calls write only the queue): nothing is sent anywhere, and the
-- tables returned are copies.
local _, ns = ...

local api = { version = 10 }

function api.recipe(spell)
  local r = type(spell) == "number" and ns.recipeBySpell(spell)
  if not r then return nil end
  local mats = {}
  for _, m in ipairs((ns.matsOf(r))) do mats[#mats + 1] = { m[1], m[2] } end
  return { name = r.name, learn = r.learn, yellow = r.yellow, green = r.green, gray = r.gray, learnKnown = r.learnKnown,
    mats = mats, creates = r.creates, yield = r.yield }
end

function api.chance(spell, s)
  local r = type(spell) == "number" and ns.recipeBySpell(spell)
  if not r or type(s) ~= "number" then return nil end
  return ns.planner.chance(r, s)
end

function api.stock(item)
  if type(item) ~= "number" or not EverlookCraftDB then return nil end
  local h = ns.stock.have(item)
  return { bags = h.bags, bank = h.bank, mail = h.mail, alts = h.alts }
end

function api.knownBy(spell)
  if type(spell) ~= "number" or not EverlookCraftDB then return 0 end
  return #ns.scan.knownBy(spell)
end

function api.guildKnows(spell)
  if type(spell) ~= "number" or not ns.guild then return {} end
  local out = {}
  for i, n in ipairs(ns.guild.knows(spell)) do out[i] = n end
  return out
end

function api.professionColors()
  return ns.profColors ~= nil and ns.profColors.active() and true or false
end

function api.favorBest(n)
  local F = ns.favor
  if not F then return {} end
  n = type(n) == "number" and n or 3
  local out = {}
  for _, res in ipairs(F.current()) do
    if #out >= n then break end
    if res.perFavor and res.best then
      out[#out + 1] = { id = res.c.id, name = (ns.itemInfo(res.c.id)), favor = res.c.favor, total = res.total,
        perFavor = res.perFavor, perFavorText = F.perFavorText(res),
        fill = "fill: " .. F.optionName(res.best) .. ", " .. F.howText(res.best) }
    end
  end
  return out
end

-- The top window under the mouse (the one whose button was just clicked), or nil.
local function opener()
  local focus = GetMouseFoci and GetMouseFoci()[1] or GetMouseFocus and GetMouseFocus()
  local w = focus
  while w and w.GetParent and w:GetParent() and w:GetParent() ~= UIParent do w = w:GetParent() end
  if w and w ~= UIParent and w.IsShown and w:IsShown() and w.GetLeft and w:GetLeft() then return w end
end

-- Puts win next to from: right of it if it fits on screen, else left; with no room for either, against the screen
-- edge on the roomier side, so it covers as little as it can. Always on top.
local function besides(win, from)
  local ws, fs = win:GetEffectiveScale(), from:GetEffectiveScale()
  local sw = UIParent:GetWidth() * UIParent:GetEffectiveScale()
  local fl, fr, ft = from:GetLeft() * fs, from:GetRight() * fs, from:GetTop() * fs
  local w = win:GetWidth() * ws
  local x
  if fr + 8 + w <= sw then x = fr + 8
  elseif fl - 8 - w >= 0 then x = fl - 8 - w
  elseif sw - fr >= fl then x = math.max(0, sw - w)
  else x = 0 end
  win:ClearAllPoints()
  win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / ws, ft / ws)
  if win.Raise then win:Raise() end
end

-- The saved record of a character api.characters() lists (this realm or a connected one, the same faction), or nil.
local function listed(key)
  local db = EverlookCraftDB
  local c = type(key) == "string" and db and type(db.chars) == "table" and db.chars[key]
  if type(c) ~= "table" or type(c.profs) ~= "table" then return nil end
  if key ~= ns.guid() and not ns.canMail(c) then return nil end
  return c
end

local function knownCount(p)
  local n = 0
  for _ in pairs(type(p) == "table" and type(p.known) == "table" and p.known or {}) do n = n + 1 end
  return n
end

function api.characters()
  local out = {}
  local db = EverlookCraftDB
  if not db or type(db.chars) ~= "table" then return out end
  if ns.me then pcall(ns.me) end   -- this character's name and class, before it is listed
  local mine = ns.guid()
  for key in pairs(db.chars) do
    local c = listed(key)
    if c then
      local profs = {}
      for skill, p in pairs(c.profs) do
        local n = knownCount(p)
        if n > 0 then
          profs[#profs + 1] = { skill = skill, name = ns.profName(skill) or tostring(skill), rank = tonumber(p.rank),
            max = tonumber(p.max), known = n }
        end
      end
      if #profs > 0 then
        table.sort(profs, function(a, b)
          if (a.rank or 0) ~= (b.rank or 0) then return (a.rank or 0) > (b.rank or 0) end
          return a.name < b.name
        end)
        out[#out + 1] = { key = key, name = c.name or "?", class = c.class, level = c.level, me = key == mine, profs = profs }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.me ~= b.me then return a.me end
    return tostring(a.name) < tostring(b.name)
  end)
  return out
end

function api.recipesOf(key)
  local c = listed(key)
  if not c then return nil end
  local out = {}
  for skill, p in pairs(c.profs) do
    local rs = ns.recipes(skill)
    for spell in pairs(type(p) == "table" and type(p.known) == "table" and p.known or {}) do
      local r = rs and rs.bySpell[spell]
      if r and r.creates then
        local mats = {}
        for _, m in ipairs((ns.matsOf(r))) do mats[#mats + 1] = { m[1], m[2] } end
        out[#out + 1] = { spell = r.spell, name = r.name, skill = skill, learn = r.learn, creates = r.creates,
          yield = r.yield, mats = mats }
      end
    end
  end
  table.sort(out, function(a, b) return a.spell < b.spell end)
  return out
end

function api.bagsOf(key)
  local c = listed(key)
  if not c then return nil end
  return ns.stock.bagsOf(c)
end

function api.allRecipes()
  local out = {}
  local D = ns.DATA
  if not D then return out end
  local side = ns.side()
  for skill in pairs(D.profs) do
    local rs = ns.recipes(skill)
    for _, r in ipairs(rs or {}) do
      local skip = r.skip
      local why = r.why and r.why[side] or ""
      if r.creates and r.creates ~= 0 and why ~= "otherSide" and skip ~= "unavailable" and skip ~= "deprecated"
        and skip ~= "missing" and skip ~= "noMats" then
        local mats = {}
        for _, m in ipairs((ns.matsOf(r))) do mats[#mats + 1] = { m[1], m[2] } end
        local item = r.item and r.item ~= 0 and r.item or nil
        out[#out + 1] = { spell = r.spell, name = r.name, skill = skill, prof = ns.profName(skill), learn = r.learn,
          learnKnown = r.learnKnown, creates = r.creates, yield = r.yield, mats = mats, item = item,
          fee = (tonumber(r.fee) or 0) > 0 and r.fee or nil, price = item and ns.prices and ns.prices.pattern(r) or nil,
          tier = r.tier and r.tier[side] or 9, why = why or "", trained = r.trained, auto = r.auto }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.skill ~= b.skill then return a.skill < b.skill end
    if (a.learn or 0) ~= (b.learn or 0) then return (a.learn or 0) < (b.learn or 0) end
    return a.spell < b.spell
  end)
  return out
end

local function recipeOf(spell) return type(spell) == "number" and ns.recipeBySpell(spell) or nil end

function api.queue()
  local out = {}
  local L = ns.craftList
  if not L or not EverlookCraftDB then return out end
  for _, e in ipairs(L.entries()) do
    local r = recipeOf(e.spell)
    if r then
      local mats = {}
      for _, m in ipairs((ns.matsOf(r))) do mats[#mats + 1] = { m[1], m[2] } end
      local st = L.status(e, r)
      out[#out + 1] = { spell = r.spell, name = r.name, n = e.n, keep = e.keep, creates = r.creates ~= 0 and r.creates or nil,
        yield = r.yield or 1, skill = r.skill, prof = ns.profName(r.skill), mats = mats, status = st.key,
        statusText = st.text, can = st.can or 0, profit = L.profitEach(r) }
    end
  end
  return out
end

function api.queueCount(spell)
  local e = ns.craftList and EverlookCraftDB and type(spell) == "number" and ns.craftList.find(spell)
  return e and e.n or 0
end

function api.queueAdd(spell, n)
  if not ns.craftList or not recipeOf(spell) then return false end
  return (ns.craftList.add(spell, n)) and true or false
end

function api.queueSet(spell, n)
  local L = ns.craftList
  if not L or not recipeOf(spell) then return false end
  n = math.floor(tonumber(n) or 0)
  if L.find(spell) then return L.set(spell, n) and true or false end
  if n <= 0 then return true end
  return (L.add(spell, n)) and true or false
end

function api.queueRemove(spell)
  if not ns.craftList or type(spell) ~= "number" then return false end
  return ns.craftList.remove(spell) and true or false
end

function api.queueKeep(spell, n)
  if not ns.craftList or not recipeOf(spell) then return false end
  return (ns.craftList.setKeep(spell, n)) and true or false
end

function api.queueClear()
  if ns.craftList and EverlookCraftDB then ns.craftList.clear() end
end

function api.queueMissing()
  local out = {}
  if not ns.craftList or not EverlookCraftDB then return out end
  for _, m in ipairs(ns.craftList.tree().missing) do out[#out + 1] = { m.id, m.n, vendor = m.vendor and true or false } end
  return out
end

local function planInfo(p, act)
  return { id = p.id, name = p.name, char = p.char, n = #p.list, active = p == act or nil }
end

function api.queuePlan()
  local L = ns.craftList
  local p = L and EverlookCraftDB and L.active()
  if not p then return nil end
  local out = planInfo(p)
  out.plans = #L.plans()
  return out
end

function api.queuePlans()
  local out, L = {}, ns.craftList
  if not L or not EverlookCraftDB then return out end
  local act = L.active()
  for i, p in ipairs(L.plans()) do out[i] = planInfo(p, act) end
  return out
end

function api.queueSetPlan(id)
  local L = ns.craftList
  return (L and EverlookCraftDB and L.setActive(id)) and true or false
end

function api.onQueue(fn)
  if type(fn) == "function" and ns.craftList then table.insert(ns.craftList.listeners, fn) end
end

function api.openQueue()
  if ns.listWindow then ns.listWindow.open() end
end

function api.embedFavor(parent)
  if ns.favorWindow and parent then return ns.favorWindow.embed(parent) ~= nil end
end

function api.professions()
  local okP, list = pcall(ns.plannerProfessions or function() return {} end)
  local out = {}
  for i, p in ipairs(okP and list or {}) do out[i] = { id = p.id, name = p.name, rank = p.rank, max = p.max } end
  return out
end

function api.openPlanner(id)
  if not ns.openPlanner then return end
  local from = opener()
  local okO, win = pcall(ns.openPlanner, id)
  if okO and from and win and from ~= win then pcall(besides, win, from) end
end

-- Opened from another window (EverlookDB Auctions' main window): next to it, not under it.
function api.openFavor()
  if not ns.favorWindow then return end
  local from = opener()
  ns.favorWindow.open()
  local win = rawget(_G, "EverlookCraftFavor")
  if from and win and from ~= win then pcall(besides, win, from) end
end

-- Read-only: writes to the table are refused, so one addon can't break it for another.
EverlookCraftAPI = setmetatable({}, {
  __index = api,
  __newindex = function() error("EverlookCraftAPI is read-only", 2) end,
  __metatable = false,
})
