-- The rank cap: at 75/75 (150, 225) a craft gives no skill until you train the next rank. Said loudly: a red banner on
-- top of the guide with the trainer and Map, Craft buttons dimmed with the reason, a yellow note 5 points before, and a
-- warning card with a sound on the first craft at the cap (then every 5th), with or without a route.
local _, ns = ...
local try, plain = ns.try, ns.plain

local C = {}
ns.cap = C

C.NEAR = 5      -- points before the cap the yellow note shows
C.EVERY = 5     -- crafts at the cap between warnings
C.SOUND = 8959  -- SOUNDKIT.RAID_WARNING

-- { skill, rank, max, step, rankName, level, trainer, tooLow, near, capped } or nil (no cap ahead: 300, or unknown)
function C.info(skill, side)
  local rank, max = ns.plans.skillNow(skill)
  if type(rank) ~= "number" or type(max) ~= "number" or max >= 300 then return nil end
  local capped, near = rank >= max, (max - rank) <= C.NEAR
  if not (capped or near) then return nil end
  local step = max % 75 == 0 and (max / 75 + 1) or nil
  local rk = step and ns.DATA.ranks[skill] and ns.DATA.ranks[skill][step]
  local out = { skill = skill, rank = rank, max = max, step = step, capped = capped, near = near and not capped,
    rankName = step and ns.DATA.rankNames[step] or "the next rank" }
  if rk then
    out.level = rk[3]
    side = side or ns.side()
    local usable = {}
    for _, id in ipairs(ns.trips.serving(ns.DATA.ranks[skill], rk[5] or {}, rank)) do
      local n = ns.DATA.npcs[id]
      if n and ns.map.usable(n[2], side) then usable[#usable + 1] = id end
    end
    out.trainer = #usable > 0 and (ns.map.nearest(usable, side)) or nil
    if #(rk[5] or {}) == 0 and rk[6] and rk[6] ~= 0 then out.book = rk[6] end
    local mine = plain(try(UnitLevel, "player"))
    if type(out.level) == "number" and type(mine) == "number" and mine < out.level then out.tooLow = true end
  end
  return out
end

-- "Train Journeyman at Lilyssia Nightbreeze, Stormwind City" (+ " (needs level 10)")
function C.howText(c)
  local how
  if c.book then how = ("Read %s"):format((ns.itemInfo(c.book)))
  elseif c.trainer then how = ("Train %s at %s, %s"):format(c.rankName, ns.DATA.npcs[c.trainer][1], ns.sources.place(c.trainer) or "?")
  else how = ("Train %s"):format(c.rankName) end
  if c.tooLow then how = how .. (" (needs level %d)"):format(c.level) end
  return how
end

-- the banner's first line
function C.bannerText(c)
  return ("|cffff5a5aYour %s is capped at %d/%d|r \194\183 crafting gives no skill now \194\183 %s"):format(ns.profName(c.skill), c.rank, c.max, C.howText(c))
end

-- the yellow note before the cap
function C.nearText(c)
  local left = c.max - c.rank
  return ("|cffffd100%d point%s to your cap (%d):|r %s before then"):format(left, left == 1 and "" or "s", c.max,
    (C.howText(c):gsub("^Train", "train"):gsub("^Read", "read")))
end

-- A craft at the cap: the card and the sound on the first, then every C.EVERY-th; a red chat line each time it warns
C.count = {}
function C.onCraft(spell)
  local r = ns.recipeBySpell and ns.recipeBySpell(spell)
  if not r or not r.skill then return end
  local c = C.info(r.skill)
  if not (c and c.capped) then C.count[r.skill] = nil return end
  local n = (C.count[r.skill] or 0) + 1
  C.count[r.skill] = n
  if n ~= 1 and (n - 1) % C.EVERY ~= 0 then return end
  local msg = ("No skill-up: you're capped at %d/%d. %s first."):format(c.rank, c.max, C.howText(c))
  ns.print("|cffff5a5a" .. msg .. "|r")
  if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or C.SOUND, "Master") end
  if ns.map and ns.map.toast then
    ns.map.toast({ title = ("No skill-up: %s is capped at %d/%d"):format(ns.profName(c.skill), c.rank, c.max), warn = true,
      who = C.howText(c) .. " first.", place = n > 1 and ("%d crafts at the cap so far, none gave a point."):format(n) or "A craft at the cap gives no point.",
      map = c.trainer and ns.DATA.npcs[c.trainer][3] or nil })
  end
  C.lastWarned = { skill = r.skill, n = n, msg = msg }
  return msg
end

ns.on("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spell)
  if unit ~= "player" or (issecretvalue and issecretvalue(spell)) then return end
  spell = plain(spell)
  if type(spell) == "number" then C.onCraft(spell) end
end)
