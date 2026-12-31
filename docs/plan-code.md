# Trade faction plan code

`/ecraft trade` shows a link to the trade faction guide with the character's plan filled in:

    https://everlookdb.com/guides/trade-camps#p=<code>

The code holds numbers and bits only: no character, realm or account names. It is in the URL fragment, so it never
reaches the server. The addon writes it in `TradePlan.lua` (`P.encode`); `P.decode` there reads it back and the
tests (`tests/tradeplan.lua`) check both.

## Encoding

The bytes below, as URL-safe base64 (RFC 4648 section 5: `A-Z a-z 0-9 - _`) without `=` padding. Numbers are
unsigned and big-endian. A bitmap of n bits takes ceil(n / 8) bytes; bit i (counted from 1) is in byte ceil(i / 8),
the highest bit first (mask `0x80 >> ((i - 1) % 8)`); unused bits at the end are 0.

| Bytes | Field |
|---|---|
| 1 | format version: `1` |
| 1 | flags, see below |
| 3 | reputation with the side's trade faction, counted from Neutral 0, plus 42000 (0 = Hated -42000; 51500 = Honored 500) |
| 3 | Merchant's Favor on hand (capped at 16777215; 0 when unknown, see flag 32) |
| 1 | character level (0: unknown) |
| 1 | W, the number of writ bits (150 now) |
| ceil(W / 8) | writs done: bit i is the i-th Craftsman's Writ quest in quest ID order (94004, 94212, 94213, ... 94360) |
| 1 | P, the number of professions |
| 5 x P | per profession, in skill line order: skill line (2 bytes), skill (2 bytes), flags (1 byte: 1 = the addon has read its recipes) |
| 2 | R, the number of recipe bits |
| ceil(R / 8) | Merchant's Favor recipes the character knows: bit i is the i-th row of `tradeRecipes` in `Data.lua` |

Flags (byte 2):

| Bit | Meaning |
|---|---|
| 1 | Horde (else Alliance): Durotar Supply and Logistics 2587, else Azeroth Commerce Authority 2586 |
| 2 | Shipping Label done (quest 98247 Alliance, 98248 Horde) |
| 4 | You're Hired! done (100360 / 100361) |
| 8 | Special Deliveries done (100362 / 100363) |
| 16 | the game said the reputation (else the character hasn't met the faction: 0) |
| 32 | the game said the Favor (else the Favor field is 0 and means unknown) |

Writs since the hotfix of 8 December 2026: Journeyman 94004 and 94212-94255 (+175, level 10), Expert 94256-94315
(+225, level 20), Artisan 94316-94360 (+300, level 35). So bits 1-45 are Journeyman, 46-105 Expert, 106-150 Artisan.

## The recipe order

`tradeRecipes` in `Data.lua` is every recipe the trade vendors sell for Merchant's Favor (currency 3402), sorted by
recipe item ID, ascending. `tools/craft_addon_data.py` in the Quarry repo writes it (`trade_recipes()`), from the same
data the site builds from, so the site can make the same list: the recipe items whose vendor list has a Merchant's
Favor price. Each row is `{ recipe item, skill line, spell, Favor, standing (4 Neutral, 5 Friendly, 6 Honored),
standing known (1, from web/data/factions.json: AllTheThings) or not (0: Honored assumed), binds (0 no, 1 picked up, 2 equipped, 3 used, 4 quest), required
level, item level }`.

R in the code is the length of the addon's list. A decoder whose list has another length should not trust the recipe
bits (the addon's data is older or newer than the site's): read the rest and say the recipes need the addon updated.

## Example

Alliance, Honored 500 (9500), 100 Favor, level 60, Shipping Label and You're Hired! done: the code starts with
`01 36 00 C9 2C 00 00 64 3C`, which is `ATYAySwAAGQ8` in base64.
