-- Crafting from the addon's own windows, and the cast that follows.
--   Show a recipe: selects it in your profession window by its recipe ID. With that profession already open the game
--   answers at once (C_TradeSkillUI.OpenRecipe fires OPEN_RECIPE_RESPONSE in the same call). Closed, or another
--   profession on screen: the profession is opened first (C_TradeSkillUI.OpenTradeSkill) and the recipe picked the
--   moment its list is in (TRADE_SKILL_LIST_UPDATE). The game's window hears OPEN_RECIPE_RESPONSE only while
--   Blizzard_Professions is loaded, so it is loaded first.
--   Craft n: C_TradeSkillUI.CraftRecipe in the window on screen (QueueButton.lua's Q.craft, which also knows the older
--   windows); a closed window is opened by the same click and the craft starts once its list is in. Never in combat.
--   Neither function is protected in this client (no secure button needed), and nothing here writes to a Blizzard
--   frame: the game's own event handlers select the recipe.
-- The cast: your own tradeskill casts from UNIT_SPELLCAST_START to SUCCEEDED (or INTERRUPTED / FAILED), as a batch
-- ("3 of 9") when they follow each other. Each finished cast is timed for Plans.lua's crafting time (Pl.noteCast).
local _, ns = ...
local try, plain = ns.try, ns.plain

local C = { stats = {} }
ns.craftNow = C

local function now() return (GetTime and GetTime()) or 0 end
local function secret(v) return v ~= nil and issecretvalue and issecretvalue(v) end
local function L() return ns.craftList end

---------------------------------------------------------------------------------------------------------------------
-- The profession window

-- your own profession on screen (its skill line), or nil
function C.windowSkill()
  local Q = ns.queueButton
  if Q and Q.window() then return Q.skill() end
  return nil
end

-- the game's profession window loaded (it is load on demand: without it nobody hears OPEN_RECIPE_RESPONSE)
function C.loadUI()
  if rawget(_G, "ProfessionsFrame") then return true end
  local load = rawget(_G, "ProfessionsFrame_LoadUI")
  if load then try(load)
  elseif C_AddOns and C_AddOns.LoadAddOn then try(C_AddOns.LoadAddOn, "Blizzard_Professions") end
  return rawget(_G, "ProfessionsFrame") ~= nil
end

-- the recipe the window shows now (read only), or nil
function C.selectedID()
  local pf = rawget(_G, "ProfessionsFrame")
  local form = pf and pf.CraftingPage and pf.CraftingPage.SchematicForm
  local info = form and form.GetRecipeInfo and try(form.GetRecipeInfo, form)
  return type(info) == "table" and plain(info.recipeID) or nil
end

-- What waits for a profession to open: { id, r, skill, at, craft = n }. One at a time; it lapses after 6 seconds.
C.want = nil
local WAIT = 6

local function done(w, how)
  C.stats.last = { ms = math.floor((now() - w.at) * 1000 + 0.5), how = how, id = w.id }
  C.stats.n = (C.stats.n or 0) + 1
end

local function pick(id)
  local T = C_TradeSkillUI
  return T and T.OpenRecipe and (pcall(T.OpenRecipe, id)) or false
end

-- the window's list is in for the profession we opened: pick the recipe, then craft when that was asked for
local function arrived()
  local w = C.want
  if not w then return end
  if now() - w.at > WAIT then C.want = nil return end
  local T = C_TradeSkillUI
  if T and T.IsDataSourceChanging and try(T.IsDataSourceChanging) then return end
  if C.windowSkill() ~= w.skill then return end
  C.want = nil
  pick(w.id)
  done(w, "opened")
  if w.craft and w.craft > 0 and not (InCombatLockdown and InCombatLockdown()) then
    C.expect(w.r, w.craft)
    if not ns.queueButton.craft(w.r, w.craft) then C.expected = nil end
  end
  if ns.onCast then ns.onCast() end
end
C.arrived = arrived
ns.on("TRADE_SKILL_LIST_UPDATE", arrived)
ns.on("TRADE_SKILL_SHOW", arrived)

-- open recipe r's profession; w is what waits for it. true when the game was asked to open it.
local function open(r, w)
  local T = C_TradeSkillUI
  if not T then return false end
  C.loadUI()
  C.want = w
  local opened = T.OpenTradeSkill and plain(try(T.OpenTradeSkill, r.skill))
  if opened then return true end
  -- the game wouldn't open it by its skill line: OpenRecipe opens it too
  if pick(w.id) then return true end
  C.want = nil
  return false
end

-- Show recipe r in the profession window. "now" (selected in this call), "opening" (picked once its list is in) or
-- false (this client can't).
function C.showRecipe(r)
  if not r then return false end
  local id = L().castID(r)
  local w = { id = id, r = r, skill = r.skill, at = now() }
  if C.windowSkill() == r.skill then
    C.want = nil
    C.loadUI()
    if not pick(id) then return false end
    done(w, "open")
    return "now"
  end
  return open(r, w) and "opening" or false
end

---------------------------------------------------------------------------------------------------------------------
-- Crafting

-- what `crafts` crafts of r lack in your bags: { { id, short }, ... } (the biggest gap first)
function C.missing(r, crafts)
  local out = {}
  for _, m in ipairs((ns.matsOf(r))) do
    local need = (m[2] or 1) * (crafts or 1)
    local short = need - L().bagCount(m[1])
    if short > 0 then out[#out + 1] = { m[1], short } end
  end
  table.sort(out, function(a, b) return a[2] > b[2] end)
  return out
end

-- casting or channelling anything (a value the game hides counts as casting), or a cast of ours going
function C.busy()
  if C.cast.cur then return true end
  for _, fn in ipairs({ rawget(_G, "UnitCastingInfo"), rawget(_G, "UnitChannelInfo") }) do
    local v = try(fn, "player")
    if secret(v) or v ~= nil then return true end
  end
  return false
end

-- Can you craft r now, and how many (up to `want`)? { key, n, text, usable, why }:
--   ready     n crafts now (opens = the window opens first)
--   casting   a craft is going (the cast bar shows it)
--   combat    not in combat
--   missing   not one craft's worth of materials: "Missing 3 Bolt of Silk Cloth"
--   unknown   you don't know the recipe
--   enchant   it makes no item (an enchant): cast it in the game's window on what it enchants
--   cooldown  its own cooldown runs
function C.state(r, want)
  want = math.max(1, math.floor(want or 1))
  if not r then return { key = "none", n = 0, usable = false, text = "Craft" } end
  if not (r.creates and r.creates ~= 0) then
    return { key = "enchant", n = 0, usable = false, text = "Craft",
      why = "An enchant goes on an item: cast it in your profession window." }
  end
  local me = ns.me()
  local p = me and me.profs[r.skill]
  if p and p.known and next(p.known) and not L().knowsMe(r) then
    return { key = "unknown", n = 0, usable = false, text = "Learn it first", why = "You don't know this recipe yet." }
  end
  local can = L().canNow(r)
  if can < 1 then
    local miss = C.missing(r, 1)
    local m = miss[1]
    local lines = {}
    for _, x in ipairs(miss) do lines[#lines + 1] = ("%d %s"):format(x[2], (ns.itemInfo(x[1]))) end
    return { key = "missing", n = 0, usable = false, missing = miss,
      text = m and ("Missing %d %s"):format(m[2], (ns.itemInfo(m[1]))) or "Missing materials",
      why = "Your bags are short of one craft by: " .. table.concat(lines, ", ") .. "." }
  end
  local n = math.min(want, can)
  local cd = L().cooldown(r)
  if cd then
    return { key = "cooldown", n = n, usable = false, text = ("Ready in %s"):format(ns.plans.timeText(cd)),
      why = "The recipe's own cooldown runs." }
  end
  if InCombatLockdown and InCombatLockdown() then
    return { key = "combat", n = n, usable = false, text = ("Craft %d"):format(n), why = "Not in combat: craft after the fight." }
  end
  if C.busy() then
    return { key = "casting", n = n, usable = false, text = ("Craft %d"):format(n), why = "A craft is going: wait for it to end." }
  end
  return { key = "ready", n = n, usable = true, text = ("Craft %d"):format(n), opens = C.windowSkill() ~= r.skill,
    why = n < want and ("Your bags make %d of the %d crafts this step takes."):format(n, want) or nil }
end

-- the batch about to start: its size, for "3 of 9"
function C.expect(r, n) C.expected = { spell = r.spell, n = n, at = now() } end

-- Craft n of recipe r: now in the window on screen, or once the window this click opens is in. "crafting",
-- "opening" or false.
function C.craft(r, n)
  local st = C.state(r, n)
  if not st.usable then return false end
  n = st.n
  if C.windowSkill() == r.skill then
    C.expect(r, n)
    if ns.queueButton.craft(r, n) then return "crafting" end
    C.expected = nil
    return false
  end
  return open(r, { id = L().castID(r), r = r, skill = r.skill, at = now(), craft = n }) and "opening" or false
end

---------------------------------------------------------------------------------------------------------------------
-- The cast: C.cast.cur = { spell, guid, start, finish, t0 } while a craft casts; C.cast.batch = { spell, r, total,
-- done, t0, over, failed } from the first cast until a moment after the last. ns.onCast() hears each change.

local K = { cur = nil, batch = nil }
C.cast = K
C.LINGER = 3   -- seconds the bar stays after a batch ends ("9 made" / "Interrupted")
C.GAP = 2      -- seconds between two casts of one batch at most

local function notify() if ns.onCast then ns.onCast() end end

-- how many the game's own "Create" box asks for (read only), or nil
local function windowCount()
  local pf = rawget(_G, "ProfessionsFrame")
  local box = pf and pf.CraftingPage and pf.CraftingPage.CreateMultipleInputBox
  local v = box and box.GetValue and plain(try(box.GetValue, box))
  return type(v) == "number" and v > 1 and v or nil
end

local function finish(b, failed)
  b.over, b.failed = true, failed or nil
  local token = {}
  b.token = token
  if C_Timer and C_Timer.After then
    C_Timer.After(C.LINGER, function()
      if K.batch == b and b.token == token then K.batch = nil; notify() end
    end)
  end
end

-- a batch that stops early: no new cast came after a success
local function watchGap(b)
  if not (C_Timer and C_Timer.After) then return end
  local n = b.done
  C_Timer.After(C.GAP, function()
    if K.batch == b and not b.over and not K.cur and b.done == n then finish(b); notify() end
  end)
end

function C.onStart(unit, guid, spell)
  if unit ~= "player" or secret(spell) then return end
  local r = ns.recipeBySpell and ns.recipeBySpell(spell)
  if not r then return end
  local t = now()
  local start, stop = t, t + ns.plans.castTime(r.spell)
  local _, _, _, s, e = try(rawget(_G, "UnitCastingInfo"), "player")
  s, e = plain(s), plain(e)
  if type(s) == "number" and type(e) == "number" and e > s then start, stop = s / 1000, e / 1000 end
  local b = K.batch
  if not (b and b.spell == r.spell and not b.over) then
    local x = C.expected
    local total = (x and x.spell == r.spell and t - x.at < 10) and x.n or windowCount()
    b = { spell = r.spell, r = r, total = total, done = 0, t0 = t }
    K.batch = b
  end
  C.expected = nil
  K.cur = { spell = spell, guid = plain(guid), start = start, finish = stop, t0 = t }
  notify()
end

local function same(cur, guid, spell)
  if not cur then return false end
  local g = plain(guid)
  if cur.guid and g then return cur.guid == g end
  return cur.spell == spell
end

function C.onSucceeded(unit, guid, spell)
  if unit ~= "player" or secret(spell) then return end
  local cur, b = K.cur, K.batch
  if not same(cur, guid, spell) then return end
  K.cur = nil
  -- timed under the data's spell (a faction twin's cast counts for its recipe)
  ns.plans.noteCast(b and b.spell or spell, now() - cur.t0)
  if b then
    b.done = b.done + 1
    if b.total and b.done >= b.total then finish(b) else watchGap(b) end
  end
  notify()
end

function C.onFailed(unit, guid, spell)
  if unit ~= "player" or secret(spell) then return end
  if not same(K.cur, guid, spell) then return end   -- a cast that never started (or another one) failed
  K.cur = nil
  if K.batch then finish(K.batch, true) end
  notify()
end

ns.on("UNIT_SPELLCAST_START", function(_, ...) C.onStart(...) end)
ns.on("UNIT_SPELLCAST_SUCCEEDED", function(_, ...) C.onSucceeded(...) end)
ns.on("UNIT_SPELLCAST_INTERRUPTED", function(_, ...) C.onFailed(...) end)
ns.on("UNIT_SPELLCAST_FAILED", function(_, ...) C.onFailed(...) end)

-- What the cast bar shows now, or nil: { r, done, total, n (this cast's number), left (s, this cast), frac,
-- batchLeft (s, the rest of the batch), over, failed, casting }
-- one table, filled again on each call (the cast bar asks every frame while it casts: no garbage per frame); read it
-- before the next call
local viewT = {}
function C.view()
  local b, cur = K.batch, K.cur
  if not b then return nil end
  local t = now()
  local v = viewT
  v.r, v.done, v.total, v.over, v.failed, v.casting = b.r, b.done, b.total, b.over, b.failed, cur ~= nil
  v.left, v.batchLeft, v.batchFrac = nil, nil, nil
  if cur then
    local dur = math.max(0.1, cur.finish - cur.start)
    v.left = math.max(0, cur.finish - t)
    v.frac = math.min(1, math.max(0, (t - cur.start) / dur))
    v.n = b.done + 1
    if b.total then v.batchLeft = v.left + math.max(0, b.total - v.n) * ns.plans.castTime(b.spell) end
  else
    v.frac = (b.over and not b.failed) and 1 or 0
    v.n = b.done
  end
  -- the whole run: the crafts done and this one's part, smooth between them
  if b.total and b.total > 0 then v.batchFrac = math.min(1, (b.done + (cur and v.frac or 0)) / b.total) end
  return v
end
