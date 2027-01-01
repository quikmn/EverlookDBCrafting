-- Trainers that aren't a profession's regular trainers: a lone NPC somewhere that teaches a few recipes. Recorded in
-- WoW Forever by EverlookDB (the trainer window's list, its place and who it serves); the client data and classic-db
-- don't have them. A recipe only such a trainer teaches is named with that trainer, pinned on the map, and counted
-- as a trip from your city ("Avoid patterns that need a long trip" steers clear of it, like a far pattern).
local _, ns = ...

-- npc -> { name, side ("a" | "h" | "both"), map (uiMapID), x, y, zone, near (a landmark), skill, spells = { [spell] = fee } }
-- The learn skill is the data's (the site's estimate unless a trainer window confirmed it): the Learn row says so.
ns.SPECIAL_TRAINERS = {
  [249713] = {
    name = "Odd Child", side = "a", map = 1436, x = 42.5, y = 71.5, zone = "Westfall",
    near = "in Moonbrook, by the house that leads down to the Deadmines",
    skill = 171,
    spells = { [1244645] = 100, [1244646] = 500, [1244647] = 1500, [1244648] = 5000, [1231583] = 10000, [4508] = 10 },
  },
}

-- minutes from a capital to a special trainer, when the data has no way there: an estimate, said so
ns.SPECIAL_MINUTES = 20

local D = ns.DATA
for id, t in pairs(ns.SPECIAL_TRAINERS) do
  if D.npcs and not D.npcs[id] then D.npcs[id] = { t.name, t.side, t.map, t.x, t.y, 0 } end
end

-- the special trainer that teaches a spell (nil: none we know of)
local bySpell
function ns.specialTrainer(spell)
  if not bySpell then
    bySpell = {}
    for id, t in pairs(ns.SPECIAL_TRAINERS) do for s in pairs(t.spells) do bySpell[s] = id end end
  end
  local id = bySpell[spell]
  return id, id and ns.SPECIAL_TRAINERS[id]
end

-- "Odd Child, Westfall 42.5 71.5"
function ns.specialWhere(id)
  local t = ns.SPECIAL_TRAINERS[id]
  if not t then return nil end
  return ("%s, %s %.1f %.1f"):format(t.name, t.zone, t.x, t.y)
end

-- the recipe tables: taught by the trainer (its fee; the skill its window asked for), for its side
function ns.patchSpecials(rs, skill)
  -- a trainer for the other faction is not yours (Horde learn Discolored Healing Potion from Apothecary Renferrel)
  local mine = ns.faction and ns.faction()
  for id, t in pairs(ns.SPECIAL_TRAINERS) do
    if t.skill == skill and (t.side == "both" or not mine or t.side == mine) then
      for spell, fee in pairs(t.spells) do
        local r = rs.bySpell[spell]
        if r then
          r.special = id
          -- only that trainer teaches it (a pattern that drops too stays a pattern; the trainer is another way)
          if not (r.item and r.item ~= 0) then
            r.trained, r.fee = true, r.fee or fee
            for _, side in ipairs(t.side == "both" and { "a", "h" } or { t.side }) do
              if r.tier and (r.tier[side] or 9) > 0 then r.tier[side] = 0 end
            end
          end
        end
      end
    end
  end
end
