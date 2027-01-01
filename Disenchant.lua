-- Disenchant: what a crafted item is worth disenchanted, which of your characters can do it, and the skill it takes.
-- The value is EverlookDB Auctions' (api.disenchant: players' own disenchants where it has them) when it is loaded,
-- else an estimate from the disenchant odds below and today's auction prices of the materials (a lesser essence with
-- no price counts as a third of the greater).
-- Odds: classic-db (CMaNGOS, GPL-3.0, https://github.com/cmangos/classic-db), Classic DB 1.12.1, as EverlookDB's
-- DisenchantValue carries them (Data/DisenchantingProbabilities.lua). WoW Forever can differ.
local _, ns = ...
local try, plain = ns.try, ns.plain

local D = {}
ns.disenchant = D

D.SKILL = 333 -- Enchanting

-- [item class: 2 weapon, 4 armor][quality] = { { low item level, high item level, chance %, count, item, ... } }
D.ODDS = {
  [4] = {
    [2] = {
      {5,15,10,1,10938,10,2,10938,40,1,10940,40,2,10940},
      {16,20,10,1,10939,10,2,10939,37.5,2,10940,37.5,3,10940,5,1,10978},
      {21,25,25,4,10940,25,5,10940,25,6,10940,10,1,10978,7.5,1,10998,7.5,2,10998},
      {26,30,10,1,11082,10,2,11082,37.5,1,11083,37.5,2,11083,5,1,11084},
      {31,35,18.75,2,11083,18.75,3,11083,18.75,4,11083,18.75,5,11083,10,1,11134,10,2,11134,5,1,11138},
      {36,40,10,1,11135,10,2,11135,37.5,1,11137,37.5,2,11137,5,1,11139},
      {41,45,18.75,2,11137,18.75,3,11137,18.75,4,11137,18.75,5,11137,10,1,11174,10,2,11174,5,1,11177},
      {46,50,10,1,11175,10,2,11175,37.5,1,11176,37.5,2,11176,5,1,11178},
      {51,55,18.75,2,11176,18.75,3,11176,18.75,4,11176,18.75,5,11176,5,1,14343,10,1,16202,10,2,16202},
      {56,60,5,1,14344,10,1,16203,10,2,16203,37.5,1,16204,37.5,2,16204},
      {61,65,5,1,14344,20,2,16203,18.75,2,16204,18.75,3,16204,18.75,4,16204,18.75,5,16204},
    },
    [3] = {
      {5,25,100,1,10978}, {26,30,100,1,11084}, {31,35,100,1,11138}, {36,40,100,1,11139}, {41,45,100,1,11177},
      {46,50,100,1,11178}, {51,55,100,1,14343}, {56,65,100,1,14344}, {66,74,99.5,1,14344,0.5,1,20725},
    },
    [4] = {
      {5,45,33.3333,2,11177,33.3333,3,11177,33.3333,4,11177}, {46,50,33.3333,2,11178,33.3333,3,11178,33.3333,4,11178},
      {51,55,33.3333,2,14343,33.3333,3,14343,33.3333,4,14343}, {56,60,100,1,20725}, {61,92,50,1,20725,50,2,20725},
    },
  },
  [2] = {
    [2] = {
      {5,15,40,1,10938,40,2,10938,10,1,10940,10,2,10940},
      {16,20,37.5,1,10939,37.5,2,10939,10,2,10940,10,3,10940,5,1,10978},
      {21,25,5,4,10940,5,5,10940,5,6,10940,10,1,10978,37.5,1,10998,37.5,2,10998},
      {26,30,37.5,1,11082,37.5,2,11082,10,1,11083,10,2,11083,5,1,11084},
      {31,35,5,2,11083,5,3,11083,5,4,11083,5,5,11083,37.5,1,11134,37.5,2,11134,5,1,11138},
      {36,40,37.5,1,11135,37.5,2,11135,10,1,11137,10,2,11137,5,1,11139},
      {41,45,5,2,11137,5,3,11137,5,4,11137,5,5,11137,37.5,1,11174,37.5,2,11174,5,1,11177},
      {46,50,37.5,1,11175,37.5,2,11175,10,1,11176,10,2,11176,5,1,11178},
      {51,55,5.5,2,11176,5.5,3,11176,5.5,4,11176,5.5,5,11176,3,1,14343,37.5,1,16202,37.5,2,16202},
      {56,60,3,1,14344,37.5,1,16203,37.5,2,16203,11,1,16204,11,2,16204},
      {61,65,3,1,14344,75,2,16203,5.5,2,16204,5.5,3,16204,5.5,4,16204,5.5,5,16204},
    },
  },
}
D.ODDS[2][3], D.ODDS[2][4] = D.ODDS[4][3], D.ODDS[4][4]

-- lesser essence -> greater (3 lesser make 1 greater)
D.GREATER = { [10938] = 10939, [10998] = 11082, [11134] = 11135, [11174] = 11175, [16202] = 16203 }

-- the Enchanting skill an item level takes (Classic): up to 20 any, then 25 more per 5 levels
function D.skillFor(ilvl)
  if not ilvl then return nil end
  if ilvl <= 20 then return 1 end
  return math.min(300, 25 * math.ceil((ilvl - 20) / 5))
end

-- quality, item level, class (2 weapon, 4 armor) of an item the game has loaded; nil before that
function D.info(id)
  local get = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
  if not get then return nil end
  local r = { try(get, id) }
  local q, ilvl, class = plain(r[3]), plain(r[4]), plain(r[12])
  if type(ilvl) ~= "number" or type(q) ~= "number" then return nil end
  return q, ilvl, class
end

-- the auction price of a material; a lesser essence without one: a third of the greater
local function matPrice(id)
  local p = ns.prices.ah(id)
  if not p and D.GREATER[id] then
    local g = ns.prices.ah(D.GREATER[id])
    p = g and g / 3
  end
  return p
end

-- the estimate from the odds: nil when it can't be disenchanted or a material has no price
function D.estimate(id)
  local q, ilvl, class = D.info(id)
  local byQ = q and D.ODDS[class or 0] and D.ODDS[class][q]
  if not byQ then return nil end
  for _, row in ipairs(byQ) do
    if ilvl >= row[1] and ilvl <= row[2] then
      local v = 0
      for k = 3, #row, 3 do
        local p = matPrice(row[k + 2])
        if not p then return nil end
        v = v + row[k] / 100 * row[k + 1] * p
      end
      return math.floor(v + 0.5)
    end
  end
  return nil
end

-- what disenchanting one is worth: EverlookDB Auctions' value, else the estimate; -> copper, source
function D.value(id)
  local api = rawget(_G, "EverlookDBAuctionsAPI")
  if type(api) == "table" and type(api.disenchant) == "function" then
    local v = plain(try(api.disenchant, id))
    if type(v) == "number" and v > 0 then return v, "EverlookDB Auctions" end
  end
  local v = D.estimate(id)
  if v then return v, "estimate" end
  return nil
end

-- Your characters that can disenchant (Enchanting, any skill), this one included when it has it, and the others
-- that can mail it: { { name, skill, me } }, the highest skill first. From this addon's records of each character's
-- professions (this WoW account: EverlookDB Inventory doesn't carry professions).
function D.enchanters()
  local out = {}
  local guid, realms = ns.guid(), ns.mailRealms()
  for g, c in pairs(EverlookCraftDB and EverlookCraftDB.chars or {}) do
    local p = type(c) == "table" and c.profs and c.profs[D.SKILL]
    if p and p.rank and p.rank > 0 and (g == guid or ns.canMail(c, realms)) then
      out[#out + 1] = { name = c.name or "?", skill = p.rank, me = g == guid or nil }
    end
  end
  table.sort(out, function(x, y) if x.skill ~= y.skill then return x.skill > y.skill end return tostring(x.name) < tostring(y.name) end)
  return out
end

-- the three values of one product, each: { vendor, ah (less the cut), de, deFrom, skill }
function D.values(id)
  local m = ns.DATA and ns.DATA.made and ns.DATA.made[id]
  local vendor = m and m[1] or nil
  if not vendor then
    local get = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
    local sp = get and plain(select(11, try(get, id)))
    vendor = type(sp) == "number" and sp or nil
  end
  local ah = ns.prices.ah(id)
  local de, from = D.value(id)
  local _, ilvl = D.info(id)
  return { vendor = vendor, ah = ah and math.floor(ah * (1 - ns.prices.AH_CUT) + 0.5) or nil, de = de, deFrom = from,
    skill = de and D.skillFor(ilvl) or nil }
end
