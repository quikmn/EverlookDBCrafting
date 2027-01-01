-- Who can use what a recipe makes, for the planner's "Prefer things I can use". The data (Data.lua's made: the
-- client's class restriction and what the item is for) says the facts; the classes' wants below are the judgement:
--   - a class restriction ("Classes: Warrior, Druid" on Rage Potion) is a fact: anyone else can't use it at all;
--   - a consumable is for what its spell does: mana, rage or energy, a stat, attack or spell power, healing. A class
--     with no use for any of those (a Warlock and Elixir of Ogre's Strength) has no use for it. Healing, Stamina and
--     anything the data can't place (swiftness, water breathing, a protection potion) are for everyone;
--   - gear: its armour type (the best a class wears: a Warlock wants cloth) or weapon kind (what it can wield), and
--     its stats (some stat the class wants; Stamina alone suits everyone).
-- Nothing known about an item: no preference either way.
local _, ns = ...
ns = ns or {}

local U = {}
ns.use = U

U.BIT = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024 }
U.NAME = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest", SHAMAN = "Shaman",
  MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
local ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local WHAT = { str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit", ap = "attack power",
  sp = "spell power", mana = "mana", rage = "rage", energy = "energy", heal = "healing" }
local ARMOR = { c = "cloth", l = "leather", m = "mail", p = "plate", s = "shields" }

local function set(s)
  local t = {}
  for w in s:gmatch("%S+") do t[w] = true end
  return t
end
local CASTER = "int spi sta sp mana heal"
local HYBRID = "str agi int spi sta ap sp mana heal"
local WANT = {
  WARRIOR = set("str agi sta ap rage heal"), ROGUE = set("str agi sta ap energy heal"),
  HUNTER = set("agi int spi sta ap mana heal"), PALADIN = set(HYBRID), SHAMAN = set(HYBRID),
  DRUID = set(HYBRID .. " rage energy"), PRIEST = set(CASTER), MAGE = set(CASTER), WARLOCK = set(CASTER),
}
U.WANT = WANT
-- the armour a class wants (its best types while levelling: mail until plate at 40) and the weapons it can wield
local WEARS = { WARRIOR = set("p m s"), PALADIN = set("p m s"), HUNTER = set("m l"), SHAMAN = set("m l s"),
  ROGUE = set("l"), DRUID = set("l"), PRIEST = set("c"), MAGE = set("c"), WARLOCK = set("c") }
-- weapon subclasses: 0 axe, 1 two-hand axe, 2 bow, 3 gun, 4 mace, 5 two-hand mace, 6 polearm, 7 sword, 8 two-hand
-- sword, 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand
local WIELDS = { WARRIOR = set("0 1 2 3 4 5 6 7 8 10 13 15 16 18"), PALADIN = set("0 1 4 5 6 7 8"),
  HUNTER = set("0 1 2 3 6 7 8 10 13 15 16 18"), ROGUE = set("2 3 4 7 13 15 16 18"), PRIEST = set("4 10 15 19"),
  SHAMAN = set("0 1 4 5 10 13 15"), MAGE = set("7 10 15 19"), WARLOCK = set("7 10 15 19"), DRUID = set("4 5 10 13 15") }
local WEAPON = { [0] = "axes", [1] = "two-hand axes", [2] = "bows", [3] = "guns", [4] = "maces", [5] = "two-hand maces",
  [6] = "polearms", [7] = "swords", [8] = "two-hand swords", [10] = "staves", [13] = "fist weapons", [15] = "daggers",
  [16] = "thrown weapons", [18] = "crossbows", [19] = "wands" }

local function has(mask, b) return math.floor(mask / b) % 2 == 1 end

-- "Warrior, Druid" for a class mask
function U.classesText(mask)
  local out = {}
  for _, c in ipairs(ORDER) do if has(mask, U.BIT[c]) then out[#out + 1] = U.NAME[c] end end
  return table.concat(out, ", ")
end

-- the parsed tag of an item: { mask, kind = "use" | "armor" | "weapon", what = { token... }, armor, weapon }; nil when
-- nothing is known
local parsed = {}
local function info(item)
  local v = parsed[item]
  if v ~= nil then return v or nil end
  local m = ns.DATA and ns.DATA.made and ns.DATA.made[item]
  local mask, tag = m and m[3] or 0, m and m[4] or ""
  if mask == 0 and tag == "" then parsed[item] = false return nil end
  v = { mask = mask, what = {} }
  local head, rest = tag:match("^([^:]*):(.*)$")
  if head then
    if head:sub(1, 1) == "w" then v.kind, v.weapon = "weapon", tonumber(head:sub(2))
    else v.kind, v.armor = "armor", ARMOR[head] and head or nil end
  else
    v.kind, rest = "use", tag
  end
  for w in (rest or ""):gmatch("[^,]+") do v.what[#v.what + 1] = w end
  parsed[item] = v
  return v
end
U.info = info

local function names(list)
  local out = {}
  for _, w in ipairs(list) do out[#out + 1] = WHAT[w] or w end
  return table.concat(out, " and ")
end

-- Can a character of `class` (the game's file token, "WARLOCK") use `item`? true, false, or nil (the data doesn't
-- say). The second value, when false: why, short ("Classes: Warrior, Druid", "for rage", "plate armour").
function U.check(item, class)
  local v = item and info(item)
  if not v or not class or not U.BIT[class] then return nil end
  if v.mask ~= 0 and not has(v.mask, U.BIT[class]) then return false, "Classes: " .. U.classesText(v.mask) end
  local want = WANT[class]
  if v.kind == "armor" and v.armor and not WEARS[class][v.armor] then return false, ARMOR[v.armor] .. " armour" end
  if v.kind == "weapon" and v.weapon and WEAPON[v.weapon] and not WIELDS[class][tostring(v.weapon)] then
    return false, WEAPON[v.weapon]
  end
  if #v.what == 0 then return v.mask ~= 0 or v.kind ~= "use" or nil end
  for _, w in ipairs(v.what) do
    if want[w] or w == "sta" or w == "heal" then return true end
  end
  return false, (v.kind == "use" and "for " or "") .. names(v.what)
end

-- The classes the planner prefers for: this character's, or (settings.preferUseAny) every character of yours.
function U.classes(any)
  local out, seen = {}, {}
  local me = ns.me and ns.me()
  local function add(c) if c and U.BIT[c] and not seen[c] then seen[c] = true; out[#out + 1] = c end end
  add(me and me.class)
  if any then
    local db = ns.db and ns.db()
    for _, c in pairs(db and db.chars or {}) do add(c.class) end
  end
  return out
end

-- nil when one of `classes` can use it (or nothing is known); else why not, for the first class
function U.noUse(item, classes)
  local why
  for _, c in ipairs(classes or {}) do
    local ok, w = U.check(item, c)
    if ok ~= false then return nil end
    why = why or w
  end
  return why
end

-- who the preference is for, for the notes: "a Warlock", "your characters"
function U.whoText(classes)
  if #classes == 1 then
    local n = U.NAME[classes[1]] or "?"
    return (n:match("^[AEIOU]") and "an " or "a ") .. n
  end
  return "any of your characters"
end

return U
