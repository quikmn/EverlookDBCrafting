-- Trainers that teach a recipe but train no rank of its profession: a lone NPC somewhere (Odd Child in Moonbrook,
-- Apothecary Renferrel in The Sepulcher). From the data (DATA.spellTrainers: classic-db, EG Link and the trainer
-- windows players recorded with the EverlookDB Collector). A row marked only = 1 lists every trainer that teaches
-- the recipe, rank trainers too: not every rank trainer does (Georgio Bolero doesn't teach Black Mageweave
-- Shoulders). Such a recipe is learned from the nearest of them for your faction, pinned on the map, and counted as a
-- trip from your city when that one isn't in it; one that stands in no town, or far away, is a far trip ("Avoid
-- patterns that need a long trip" steers clear of it).
local _, ns = ...

-- minutes from a capital to such a trainer when the data has no spot for the way there: an estimate, said so
ns.SPECIAL_MINUTES = 20

local D = ns.DATA

-- the trainers of a spell that train no rank ({ npc, ... }, only = 1 when no rank trainer teaches it), or nil
function ns.spellTrainers(spell)
  return D.spellTrainers and D.spellTrainers[spell]
end

-- the nearest of them for a side ("a" | "h"), from your city; nil when none is for that side
function ns.trainerFor(spell, side, home)
  local list = ns.spellTrainers(spell)
  if not list then return nil end
  local best, bestM
  for _, id in ipairs(list) do
    local n = D.npcs[id]
    if n and (n[2] == side or n[2] == "n" or n[2] == "both") then
      local m = ns.sources and home and ns.sources.minutesFrom(home, id) or ns.SPECIAL_MINUTES
      if not bestM or m < bestM then best, bestM = id, m end
    end
  end
  return best, bestM
end

-- "Odd Child, Westfall 42.8 71.8"
function ns.specialWhere(id)
  local n = id and D.npcs[id]
  if not n then return nil end
  local z = n[3] and n[3] ~= 0 and D.zones and D.zones[n[3]]
  if n[4] and n[4] ~= 0 then return ("%s, %s %.1f %.1f"):format(n[1], z and z[1] or "?", n[4], n[5]) end
  return z and ("%s, %s"):format(n[1], z[1]) or n[1]
end

-- the recipes a trainer teaches that only lone trainers teach (for "...or any other from Odd Child")
function ns.spellsOf(npc)
  local out = {}
  for spell, list in pairs(D.spellTrainers or {}) do
    if list.only then for _, id in ipairs(list) do if id == npc then out[#out + 1] = spell end end end
  end
  table.sort(out)
  return out
end

-- the recipe tables: a recipe only lone trainers teach gets the nearest one for your side (r.special); a pattern
-- that drops too stays a pattern (the trainer is another way)
function ns.patchSpecials(rs, skill)
  local side = ns.side and ns.side() or "a"
  local home = ns.sources and ns.sources.home and ns.sources.home(side)
  for _, r in ipairs(rs) do
    local list = ns.spellTrainers(r.spell)
    if list and list.only and not (r.item and r.item ~= 0) then
      r.special = ns.trainerFor(r.spell, side, home)
    end
  end
end
