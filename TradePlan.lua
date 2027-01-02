-- The trade faction plan (/ecraft trade): for THIS character, what it has done with Azeroth Commerce Authority or
-- Durotar Supply and Logistics and what to do next, in the order of everlookdb.com's trade faction guide
-- (guides/trade-camps): the three one-time quests, then the Merchant's Favor recipes worth buying for its
-- professions, then Revered (the Packmule Treat) and Exalted (the Pack Kodo) from writs. Pure Lua over the data and the
-- game's answers, so the tests run it offline. Worked out only when the window opens; nothing is saved.
--
-- The plan code (P.encode) carries the same facts to the site's guide, in a link the player copies: no names, only
-- numbers and bits. Its format is in docs/plan-code.md.
local _, ns = ...

local P = {}
ns.tradePlan = P

P.URL = "https://everlookdb.com/guides/trade-camps#p="
P.CODE_VERSION = 1
P.STANDINGS = { [4] = "Neutral", [5] = "Friendly", [6] = "Honored", [7] = "Revered", [8] = "Exalted" }
-- the one-time quests, in the order they come: the Shipping Label (the first filled crate), then W.STEPS
P.LABEL = { key = "label", name = "Shipping Label", rep = 2000, favor = 50 }
-- the Favor an Artisan crate of crafted materials (Fabrics, Ingots, Parts) gives: what "about N crates" counts in
P.CRATE_FAVOR = 40
-- the reputation goals past Honored (the supply officer sells them)
P.GOALS = {
  { key = "pet", name = "Packmule Treat", what = "pet", standing = 7, favor = 1500, item = 284664 },
  { key = "kodo", name = "Reins of the Pack Kodo", what = "mount", standing = 8, favor = 6000, item = 262766, level = 60 },
}

-- WORTH IT: the Favor recipes a character at the level cap still wants. Only the professions it has. A recipe is worth
-- it when what it makes
--   - is no item (an enchant): learned at skill P.ENCHANT_SKILL or more (the lower enchants are for levelling);
--   - binds when picked up (gear, held items and tools for yourself): needs level P.BOP_LEVEL or more, or it is on a
--     spec's BiS list at everlookdb.com (P.BIS);
--   - binds when equipped or used (bags, gear to sell, gadgets like the glider): always;
--   - doesn't bind (potions, elixirs, food, kits, bombs): its level is P.ITEM_LEVEL or more (its required level, else
--     its item level when it has no required level), or its recipe is learned at skill P.CONSUMABLE_SKILL or more
--     (Potion of Elemental Purging needs level 40 and Potion of Venomous Blood 30, but both are learned at 275 and
--     up and used at 60).
-- Everything else is levelling filler: the bind-on-pickup sets up to level 50, lesser elixirs, early bombs and food.
-- Why 52 for bind-on-pickup: the Favor recipes' own items jump from the level-50 sets (item level 55, the Honored
-- 90-Favor belts, sandals, maces) to level 52 and up (item level 57 to 65: the relics, the wand, Enriched Thorium,
-- the glaive). Of the 20 items at 50, 13 are on no BiS list and the others at best 4th or lower in their slot; every
-- piece from 55 up is on one.
P.ENCHANT_SKILL, P.BOP_LEVEL, P.ITEM_LEVEL, P.CONSUMABLE_SKILL = 200, 52, 45, 250

-- The bind-on-pickup Favor items on everlookdb.com's BiS lists (web/data/bis.json of 2027-01-01): item made -> how many
-- specs list it, in a set (any phase, any budget) or among the 3 best alternatives for its slot. A 10th alternative
-- 20 DPS behind doesn't count: every slot lists 10 to 15.
P.BIS = {
  [220606] = 1, -- Idol of the Dream (level 55): druid_feral_cat
  [228176] = 3, -- Totem of Thunder (level 60): shaman_elemental, shaman_enhancement, shaman_restoration
  [249385] = 9, -- Brilliant Wand (level 55): mages, shadow priest, warlocks
  [249441] = 1, -- Talons of Wrath (level 40): druid_balance
  [249442] = 1, -- Libram of Invocation (level 40): paladin_retribution
  [250563] = 1, -- Warder's Sabatons (level 47): paladin_protection
  [250572] = 1, -- Sentinel's Waistguard (level 50): paladin_protection
  [250573] = 1, -- Warder's Waistguard (level 50): paladin_protection
  [250583] = 1, -- Warder's Wristguards (level 45): paladin_protection
  [250595] = 1, -- Enriched Thorium Breastplate (level 57): paladin_protection
  [250596] = 1, -- Enriched Thorium Leggings (level 58): paladin_protection
  [250597] = 1, -- Enriched Thorium Helm (level 58): paladin_protection
  [250619] = 2, -- Legionite Glaive (level 58): druid_feral_cat, hunter_bm
  [252474] = 1, -- Skulker's Leather Waistguard (level 50): druid_feral_cat
}

local try, plain = ns.try, ns.plain

---------------------------------------------------------------------------------------------------------------------
-- The data

local cache
-- the Merchant's Favor recipes, in the data's order (the plan code's recipe bits): { item, skill, spell, favor,
-- standing, standingKnown, binds, reqLevel, ilvl, r (the recipe, nil when the data lost it), makesItem }
function P.recipes()
  if cache then return cache end
  local out, byItem = {}, {}
  for _, row in ipairs(ns.DATA and ns.DATA.tradeRecipes or {}) do
    local rs = ns.recipes(row[2])
    local r = rs and rs.bySpell[row[3]]
    local t = { item = row[1], skill = row[2], spell = row[3], favor = row[4], standing = row[5], standingKnown = row[6] == 1,
      binds = row[7], reqLevel = row[8], ilvl = row[9], r = r }
    t.makesItem = r ~= nil and (r.creates or 0) ~= 0 or (r == nil and row[9] > 0)
    out[#out + 1] = t
    byItem[t.item] = t
  end
  out.byItem = byItem
  cache = out
  return out
end
function P.reset() cache = nil end

-- the recipe's name (the pattern's, else the recipe's)
function P.name(t)
  local it = ns.DATA and ns.DATA.items and ns.DATA.items[t.item]
  return it and it[1] or (t.r and t.r.name) or ("item " .. t.item)
end

-- Who can use a bind-on-pickup item, by its item class and subclass: the classes at the level cap that can wear or
-- wield it (Classic proficiencies). A class missing from the list can never use the item, and bound to the crafter it
-- can't go to anyone else: a priest gets nothing from a libram, an idol, a totem, mail or plate.
local ALL = nil -- anyone
P.USERS = {
  [4] = { -- armor
    [2] = "WARRIOR PALADIN HUNTER ROGUE SHAMAN DRUID", [3] = "WARRIOR PALADIN HUNTER SHAMAN", [4] = "WARRIOR PALADIN",
    [6] = "WARRIOR PALADIN SHAMAN", [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN",
  },
  [2] = { -- weapons
    [0] = "WARRIOR PALADIN HUNTER SHAMAN", [1] = "WARRIOR PALADIN HUNTER SHAMAN", [2] = "WARRIOR HUNTER ROGUE",
    [3] = "WARRIOR HUNTER ROGUE", [4] = "WARRIOR PALADIN ROGUE SHAMAN PRIEST DRUID", [5] = "WARRIOR PALADIN SHAMAN DRUID",
    [6] = "WARRIOR PALADIN HUNTER", [7] = "WARRIOR PALADIN HUNTER ROGUE MAGE WARLOCK", [8] = "WARRIOR PALADIN HUNTER",
    [10] = "WARRIOR HUNTER SHAMAN DRUID PRIEST MAGE WARLOCK", [13] = "WARRIOR HUNTER ROGUE SHAMAN DRUID",
    [15] = "WARRIOR HUNTER ROGUE SHAMAN DRUID PRIEST MAGE WARLOCK", [16] = "WARRIOR HUNTER ROGUE",
    [18] = "WARRIOR HUNTER ROGUE", [19] = "PRIEST MAGE WARLOCK",
  },
}
P.CLASS_NAMES = { WARRIOR = "warriors", PALADIN = "paladins", HUNTER = "hunters", ROGUE = "rogues", PRIEST = "priests",
  SHAMAN = "shamans", MAGE = "mages", WARLOCK = "warlocks", DRUID = "druids" }

-- Can this character's class use the item? true when it can or we can't tell (unknown item, no class).
function P.canUse(item)
  if not item or item == 0 then return true end
  if not UnitClass then return true end
  local _, class = UnitClass("player")
  if not class then return true end
  local info = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  if not info then return true end
  local ok, _, _, _, _, _, classID, subclassID = pcall(info, item)
  if not ok or not classID then return true end
  local users = P.USERS[classID] and P.USERS[classID][subclassID]
  if users == ALL or users == nil then return true end
  return (" " .. users .. " "):find(" " .. class .. " ", 1, true) ~= nil, class
end

-- Is the recipe worth buying at the level cap (the rule above)? The second result says why not, the third in a few
-- words why or why not (the Customize list: "on 3 specs' BiS lists", "levelling gear, BoP level 45").
function P.worthIt(t)
  if not t.makesItem then
    local learn = t.r and t.r.learn or 0
    if learn >= P.ENCHANT_SKILL then return true, nil, ("enchant, skill %d"):format(learn) end
    return false, ("an enchant learned at %d"):format(learn), ("levelling enchant, skill %d"):format(learn)
  end
  if t.binds == 1 then
    local creates = t.r and t.r.creates
    local usable, class = P.canUse(creates)
    if not usable then
      local who = P.CLASS_NAMES[class] or "your class"
      return false, ("binds when picked up and %s can't use it"):format(who), ("BoP, %s can't use it"):format(who)
    end
    local bis = creates and P.BIS[creates]
    if bis then
      return true, nil, bis == 1 and "on 1 spec's BiS list" or ("on %d specs' BiS lists"):format(bis)
    end
    if t.reqLevel >= P.BOP_LEVEL then return true, nil, ("endgame, BoP level %d"):format(t.reqLevel) end
    return false, ("binds when picked up, level %d"):format(t.reqLevel), ("levelling gear, BoP level %d"):format(t.reqLevel)
  end
  if t.binds == 2 then return true, nil, "binds when equipped: sells" end
  if t.binds == 3 then return true, nil, "binds when used" end
  local level = t.reqLevel > 1 and t.reqLevel or t.ilvl
  if level >= P.ITEM_LEVEL then return true, nil, ("level %d"):format(level) end
  local learn = t.r and t.r.learn or 0
  if learn >= P.CONSUMABLE_SKILL then return true, nil, ("skill %d, level %d"):format(learn, level) end
  return false, ("level %d"):format(level), ("levelling, level %d"):format(level)
end

-- The player's own picks (Customize selection), per character: { [recipe item] = true (include) | false (leave out),
-- ["skill:<id>"] = false (the whole profession left out; a recipe's own pick still wins) }
function P.picks()
  local c = rawget(_G, "EverlookCraftChar")
  if type(c) ~= "table" then return {} end
  c.favorPicks = type(c.favorPicks) == "table" and c.favorPicks or {}
  return c.favorPicks
end
local function skillKey(skill) return "skill:" .. skill end
P.skillKey = skillKey
-- what the plan does without a pick of its own: nothing when the profession is left out, else the rule
local function default(t, picks)
  if picks[skillKey(t.skill)] == false then return false end
  return (P.worthIt(t))
end
-- does the plan buy it: the player's pick, else the profession's, else the rule. picks: P.read()'s (nil: the saved ones)
function P.wanted(t, picks)
  picks = picks or P.picks()
  local p = picks[t.item]
  if p ~= nil then return p end
  return default(t, picks)
end
function P.setPick(item, want)
  local t = P.recipes().byItem[item]
  local picks = P.picks()
  if t and want == default(t, picks) then picks[item] = nil else picks[item] = want end
end
-- the whole profession: include = false leaves every recipe of it out; true takes it back to the rule (the suggested
-- ones), or every recipe of it when the rule suggests none of those not yet learned. known: { [recipe item] = true }
function P.setProfession(skill, include, known)
  local picks = P.picks()
  known = known or {}
  for _, t in ipairs(P.recipes()) do if t.skill == skill then picks[t.item] = nil end end
  if not include then picks[skillKey(skill)] = false return end
  picks[skillKey(skill)] = nil
  local any = false
  for _, t in ipairs(P.recipes()) do
    if t.skill == skill and not known[t.item] and P.worthIt(t) then any = true break end
  end
  if not any then
    for _, t in ipairs(P.recipes()) do if t.skill == skill and not known[t.item] then picks[t.item] = true end end
  end
end
function P.resetPicks()
  local c = rawget(_G, "EverlookCraftChar")
  if type(c) == "table" then c.favorPicks = {} end
end
function P.customized()
  return next(P.picks()) ~= nil
end

---------------------------------------------------------------------------------------------------------------------
-- The game

local function W() return ns.writs end

-- the progress of a quest in the log: have, need (its first objective), or nil when it isn't in the log
function P.questProgress(q)
  local Q = C_QuestLog
  if not (Q and Q.GetQuestObjectives) then return nil end
  if Q.GetLogIndexForQuestID and not plain(try(Q.GetLogIndexForQuestID, q)) then return nil end
  local obj = plain(try(Q.GetQuestObjectives, q))
  local o = type(obj) == "table" and obj[1]
  if type(o) ~= "table" then return nil end
  local have, need = plain(o.numFulfilled), plain(o.numRequired)
  if type(have) ~= "number" or type(need) ~= "number" or need <= 0 then return nil end
  return have, need
end

-- has this character got the pet or the mount: true, false, or nil when the game doesn't say
function P.owned(goal)
  if goal.what == "mount" and C_MountJournal and C_MountJournal.GetMountFromItem then
    local id = plain(try(C_MountJournal.GetMountFromItem, goal.item))
    if type(id) ~= "number" then return nil end
    local collected = plain(select(11, try(C_MountJournal.GetMountInfoByID, id)))
    if collected == nil then return nil end
    return collected and true or false
  elseif goal.what == "pet" and C_PetJournal and C_PetJournal.GetPetInfoByItemID then
    local species = plain(select(13, try(C_PetJournal.GetPetInfoByItemID, goal.item)))
    if type(species) ~= "number" then return nil end
    local n = plain(try(C_PetJournal.GetNumCollectedInfo, species))
    if type(n) ~= "number" then return nil end
    return n > 0
  end
  return nil
end

-- does this character know the recipe: its profession window said so (the scan), or the game's spell list does
local function knows(t)
  if t.r and ns.browser.knownByMe(t.r) then return true end
  local f = rawget(_G, "IsPlayerSpell")
  return f ~= nil and plain(try(f, t.spell)) == true
end

-- Everything the plan needs from the game, read once: { side, level, value, repKnown, favor (nil unknown), quests =
-- { label, hired, special } (done), progress = { hired = { have, need }, special = ... }, writDone = { [quest] = true },
-- profs = { [skill] = { rank, max, read } }, known = { [recipe item] = true }, owned = { [goal key] = true/false },
-- picks = { [recipe item] = want } (Customize selection) }
function P.read()
  local side = W().side()
  local s = { side = side, level = W().level(), quests = {}, progress = {}, writDone = {}, profs = {}, known = {}, owned = {} }
  local fid = W().faction(side)
  local v = fid and W().readRep(fid)
  s.value, s.repKnown = v or 0, v ~= nil
  s.favor = ns.favor.favorHave()
  s.quests.label = (W().labelDone(side))
  for _, st in ipairs(W().steps(side)) do
    s.quests[st.key] = st.done
    if not st.done and st.quest then
      local have, need = P.questProgress(st.quest)
      if have then s.progress[st.key] = { have = have, need = need } end
    end
  end
  for _, w in ipairs(W().all()) do
    if W().isDone(w.quest) then s.writDone[w.quest] = true end
  end
  local me = ns.me()
  for skill, p in pairs(me and me.profs or {}) do
    if p.rank then s.profs[skill] = { rank = p.rank, max = p.max, read = p.known ~= nil } end
  end
  for _, t in ipairs(P.recipes()) do
    if s.profs[t.skill] and knows(t) then s.known[t.item] = true end
  end
  for _, g in ipairs(P.GOALS) do s.owned[g.key] = P.owned(g) end
  s.picks = {}
  for k, v in pairs(P.picks()) do s.picks[k] = v end
  return s
end

---------------------------------------------------------------------------------------------------------------------
-- The plan

local function startOf(standing) return W().STARTS[standing] end

-- the writs in quest order (the plan code's writ bits)
function P.writs()
  local out = {}
  for _, w in ipairs(W().all()) do out[#out + 1] = w end
  table.sort(out, function(a, b) return a.quest < b.quest end)
  return out
end

-- s: P.read()'s table. Returns {
--   standing, next, toNext, chain = { { key, name, rep, favor, done, have, need } }, nextStep (the first not done),
--   ranks = { [tier] = { done, total, level, locked, left (not done, can do) } },
--   profs = { { skill, name, rank, read, worth, worthKnown, favor, favorKnown } } (by name; otherProfs: no Favor recipes),
--   knownList = { t } (Favor recipes it knows), buy = { { t, now, why } } (worth it, not known: standing, then Favor),
--   favorNeed (for buy), favorShort (past what it has), crates (about how many Artisan crafted crates),
--   goals = { { goal, owned, repLeft, writs (about how many), short (reputation the writs can't give) } } }
function P.compute(s)
  local out = { chain = {}, ranks = {}, profs = {}, knownList = {}, buy = {}, goals = {} }
  out.standing = W().standingOf(s.value)
  if out.standing < 8 then out.next, out.toNext = out.standing + 1, startOf(out.standing + 1) - s.value end
  -- the one-time quests
  local chain = { P.LABEL }
  for _, st in ipairs(W().STEPS) do chain[#chain + 1] = st end
  local chainLeft = 0
  for _, st in ipairs(chain) do
    local c = { key = st.key, name = st.name, rep = st.rep, favor = st.favor, crates = st.crates, writs = st.writs,
      done = s.quests[st.key] and true or false }
    local pr = s.progress[st.key]
    if pr then c.have, c.need = pr.have, pr.need end
    out.chain[#out.chain + 1] = c
    if not c.done then
      chainLeft = chainLeft + c.rep
      out.nextStep = out.nextStep or c
    end
  end
  -- writs by rank
  local level = s.level
  for _, w in ipairs(P.writs()) do
    local r = out.ranks[w.tier]
    if not r then
      r = { done = 0, total = 0, left = 0, level = W().MIN_LEVEL[w.tier] or 0, rep = w.rep or 0, writs = {} }
      out.ranks[w.tier] = r
    end
    r.total = r.total + 1
    if s.writDone[w.quest] then r.done = r.done + 1
    elseif not (level and w.level and level < w.level) then r.left = r.left + 1; r.writs[#r.writs + 1] = w end
    r.locked = level ~= nil and level < r.level
  end
  -- professions and recipes
  local perSkill = {}
  for skill, p in pairs(s.profs) do
    perSkill[skill] = { skill = skill, name = ns.profName(skill), rank = p.rank, read = p.read, worth = 0, worthKnown = 0,
      favor = 0, favorKnown = 0 }
  end
  for _, t in ipairs(P.recipes()) do
    local p = perSkill[t.skill]
    if p then
      local known = s.known[t.item] or false
      p.favor = p.favor + 1
      if known then p.favorKnown = p.favorKnown + 1; out.knownList[#out.knownList + 1] = t end
      if P.wanted(t, s.picks or {}) then
        p.worth = p.worth + 1
        if known then p.worthKnown = p.worthKnown + 1
        else
          local why
          local learn = t.r and t.r.learn or 0
          if out.standing < t.standing then why = "needs " .. P.STANDINGS[t.standing]
          elseif p.rank < learn then why = ("needs skill %d"):format(learn)
          elseif s.favor == nil or s.favor < t.favor then why = "needs more Favor" end
          out.buy[#out.buy + 1] = { t = t, now = why == nil, why = why }
        end
      end
    end
  end
  out.otherProfs = {}
  for _, p in pairs(perSkill) do
    if p.favor > 0 then out.profs[#out.profs + 1] = p else out.otherProfs[#out.otherProfs + 1] = p end
  end
  table.sort(out.profs, function(a, b) return a.name < b.name end)
  table.sort(out.otherProfs, function(a, b) return a.name < b.name end)
  table.sort(out.buy, function(a, b)
    if a.t.standing ~= b.t.standing then return a.t.standing < b.t.standing end
    if a.t.favor ~= b.t.favor then return a.t.favor < b.t.favor end
    return P.name(a.t) < P.name(b.t)
  end)
  local need = 0
  for _, b in ipairs(out.buy) do need = need + b.t.favor end
  out.favorNeed = need
  out.favorShort = math.max(0, need - (s.favor or 0))
  out.crates = math.ceil(out.favorShort / P.CRATE_FAVOR)
  -- the reputation goals: what the quests left give first, then the writs it can still do, the most reputation first
  local pool = {}
  for tier = 4, 2, -1 do
    local r = out.ranks[tier]
    if r and r.rep > 0 then for _ = 1, r.left do pool[#pool + 1] = r.rep end end
  end
  for _, g in ipairs(P.GOALS) do
    local e = { goal = g, owned = s.owned[g.key], repLeft = math.max(0, startOf(g.standing) - s.value) }
    local rest = e.repLeft - chainLeft
    e.writs = 0
    for _, rep in ipairs(pool) do
      if rest <= 0 then break end
      rest, e.writs = rest - rep, e.writs + 1
    end
    if rest > 0 then e.short = rest end
    out.goals[#out.goals + 1] = e
  end
  out.chainLeft = chainLeft
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The plan code (docs/plan-code.md): bytes, then URL-safe base64 without padding

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

local function b64(bytes)
  local out = {}
  for i = 1, #bytes, 3 do
    local a, b, c = bytes[i], bytes[i + 1], bytes[i + 2]
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local q = { math.floor(n / 262144) % 64, math.floor(n / 4096) % 64, math.floor(n / 64) % 64, n % 64 }
    local keep = c and 4 or b and 3 or 2
    for k = 1, keep do out[#out + 1] = B64:sub(q[k] + 1, q[k] + 1) end
  end
  return table.concat(out)
end

local function unb64(s)
  local val = {}
  for i = 1, #B64 do val[B64:sub(i, i)] = i - 1 end
  local bytes, acc, bits = {}, 0, 0
  for i = 1, #s do
    local v = val[s:sub(i, i)]
    if not v then return nil end
    acc, bits = acc * 64 + v, bits + 6
    if bits >= 8 then
      bits = bits - 8
      local p = 2 ^ bits
      bytes[#bytes + 1] = math.floor(acc / p) % 256
      acc = acc % p
    end
  end
  return bytes
end

local function put(bytes, n, width)
  n = math.max(0, math.floor(n))
  for k = width - 1, 0, -1 do bytes[#bytes + 1] = math.floor(n / 256 ^ k) % 256 end
end

-- a bitmap of n bits, bit i (from 1) in byte ceil(i/8), the highest bit first
local function bitmap(bytes, n, isSet)
  for i = 0, math.ceil(n / 8) - 1 do
    local b = 0
    for k = 0, 7 do
      local idx = i * 8 + k + 1
      if idx <= n and isSet(idx) then b = b + 2 ^ (7 - k) end
    end
    bytes[#bytes + 1] = b
  end
end

-- s: P.read()'s table -> the code
function P.encode(s)
  local bytes = { P.CODE_VERSION }
  local flags = (s.side == "h" and 1 or 0) + (s.quests.label and 2 or 0) + (s.quests.hired and 4 or 0)
    + (s.quests.special and 8 or 0) + (s.repKnown and 16 or 0) + (s.favor ~= nil and 32 or 0)
  bytes[#bytes + 1] = flags
  put(bytes, math.max(-42000, math.min(42999, s.value or 0)) + 42000, 3)
  put(bytes, math.min(16777215, s.favor or 0), 3)
  bytes[#bytes + 1] = math.min(255, s.level or 0)
  local writs = P.writs()
  bytes[#bytes + 1] = #writs
  bitmap(bytes, #writs, function(i) return s.writDone[writs[i].quest] end)
  local profs = {}
  for skill, p in pairs(s.profs) do profs[#profs + 1] = { skill = skill, rank = p.rank or 0, read = p.read } end
  table.sort(profs, function(a, b) return a.skill < b.skill end)
  bytes[#bytes + 1] = math.min(255, #profs)
  for i = 1, math.min(255, #profs) do
    local p = profs[i]
    put(bytes, p.skill, 2)
    put(bytes, p.rank, 2)
    bytes[#bytes + 1] = p.read and 1 or 0
  end
  local rs = P.recipes()
  put(bytes, #rs, 2)
  bitmap(bytes, #rs, function(i) return s.known[rs[i].item] end)
  return b64(bytes)
end

-- the code -> { version, side, quests, repKnown, value, favor (nil unknown), level (nil), writDone = { [quest] }, profs =
-- { [skill] = { rank, read } }, known = { [recipe item] } }, or nil and why (for the tests and the site's own decoder)
function P.decode(code)
  local b = unb64(code or "")
  if not b or #b < 10 then return nil, "too short" end
  if b[1] ~= P.CODE_VERSION then return nil, "version " .. tostring(b[1]) end
  local pos = 2
  local function take(width)
    local n = 0
    for _ = 1, width do n = n * 256 + (b[pos] or 0); pos = pos + 1 end
    return n
  end
  local function bits(n)
    local out = {}
    for i = 1, n do
      local byte = b[pos + math.floor((i - 1) / 8)] or 0
      out[i] = math.floor(byte / 2 ^ (7 - (i - 1) % 8)) % 2 == 1
    end
    pos = pos + math.ceil(n / 8)
    return out
  end
  local s = { version = b[1], quests = {}, writDone = {}, profs = {}, known = {} }
  local flags = take(1)
  local function flag(k) return math.floor(flags / k) % 2 == 1 end
  s.side = flag(1) and "h" or "a"
  s.quests.label, s.quests.hired, s.quests.special = flag(2), flag(4), flag(8)
  s.repKnown = flag(16)
  s.value = take(3) - 42000
  local favor = take(3)
  s.favor = flag(32) and favor or nil
  local level = take(1)
  s.level = level > 0 and level or nil
  local writs = P.writs()
  local wb = bits(take(1))
  for i, on in ipairs(wb) do if on and writs[i] then s.writDone[writs[i].quest] = true end end
  for _ = 1, take(1) do
    local skill, rank, read = take(2), take(2), take(1)
    s.profs[skill] = { rank = rank, read = read % 2 == 1 }
  end
  local rs = P.recipes()
  for i, on in ipairs(bits(take(2))) do if on and rs[i] then s.known[rs[i].item] = true end end
  return s
end

function P.url(s) return P.URL .. P.encode(s) end
