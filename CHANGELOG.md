# EverlookDB Crafting

## v0.33.5 (2027-01-02)

- Recipes: the detail says what the craft does, in the game's words ("Permanently enchant a Melee Weapon to add 15 Agility.").
- Recipes, How to learn: a reputation vendor's standing was shown one step too low. Enchant Weapon - Agility needs Timbermaw Hold Honored, not Friendly; Enchant 2H Weapon - Agility needs Friendly, not Neutral. The check behind the plans was right; only the line was wrong.
- Recipes, How to learn: a reputation's own vendor (Meilosh of the Timbermaw) no longer reads "Sold only by the other faction's vendors". It sells to both factions once you have the standing.

## v0.33.4 (2027-01-02)

- At a vendor, a recipe, pattern, formula or plan this character already knows is faded to half with a green tick, so what is still to learn stands out. Known from the profession window (open it once per profession) and from the game's own "Already known" line, which also covers one learned a moment ago.

## v0.33.3 (2027-01-02)

- "Send to" a crafter, on your other characters: a Don't show again button on the list and on the login toast. That list then brings no toast at login and no list at the mailbox; a new list from the crafter shows again. The toast's time sits on the item line, so it is no longer cut off.

## v0.33.2 (2027-01-02)

- Customize selection in the Merchant's Favor plan has a Save and plan button. Your ticks were already kept for the character as you made them; the button now opens the plan for them (the crates, the auction house list and the steps) and says Saved. It replaces Back to the goals, which did not fit in a narrow window. Change goal on the plan still goes back to the goals.

## v0.33.1 (2027-01-02)

- The Merchant's Favor plan has a Recalculate button, on the goal card and on the plan card. Scan the auction house, press it, and the plan is worked out again with the new prices. A card says what the goal costs now and what it cost before.
- Both cards say how old the prices are: "Prices from your auction house scan 10 min ago", and whether some are older than 2 days.
- The Value my time setting now explains that it also counts in the Favor plan: a higher value means fewer, bigger crates.

## v0.33.0 (2027-01-02)

- The Merchant's Favor plan counts your time. Each crate costs about 20 seconds to buy, fill and hand in, plus the cast of every craft its bundle needs. That time is counted at your Value my time setting (1g per 10 minutes by default), so a crate that needs 4 long crafts for 10 Favor no longer wins just because its materials are cheap.
- The plan's first card shows the two crate mixes side by side: at your time value, and the fewest hours. Each one gives its crates, crafts, gold and hours, for example "89 crates, 131g 50s, about 30 min. Fewest hours: 85 crates, 143g 75s, about 28 min". Use fewer crates switches to the fewest-hours mix, and Use the cheapest crates switches back.
- Mailing materials to an alt who crafts them isn't counted in the time yet.

## v0.32.1 (2027-01-02)

- Add to the AH list in the Merchant's Favor plan now gives feedback: the coin sound, the button flashes green and says "Added" with a tick, and a card names the list with an Open list button.

## v0.32.0 (2027-01-02)

- The guide shows what the rest of your route costs at the prices you have now, next to a new Recalculate button: "49g left". When something has no price yet it says "49g+ left". When prices have moved 2% or more since the route was planned, it adds the change in yellow: "49g left (+8%)".
- Recalculate plans the route again, from your skill now to the same target, with the prices you have now. Scan the auction house, come back and press it. When it is done, one line says what the rest costs now and what the new route saves against the old one at the same prices. Recipes you left out stay left out, and Undo in the planner brings the old route back.
- The line under the guide's title no longer says when the route was planned, to make room for the cost.

## v0.31.5 (2027-01-02)

- The Merchant's Favor plan leaves out bind-on-pickup items your class can never use. A priest no longer gets Idol of the Dream, Libram of Holy Alacrity, Totem of Thunder or plate. They bind to the crafter, so no one else could use them either. Customize selection still lists them, with the reason: "BoP, priests can't use it".

## v0.31.3 (2027-01-02)

- The Merchant's Favor plan takes the route to Honored in the game's order: the Shipping Label (your first filled Waylaid Crate, +2,000 reputation), You're Hired! (3 more crates, +3,000) and Special Deliveries (3 writs, +4,000). From Neutral that is exactly the 9,000 Honored needs, and Honored opens every Merchant's Favor recipe. Before, the Shipping Label had no step of its own and You're Hired! came first.
- Those three quests now always come before anything else in the plan. The plan no longer picks writs or Crate Return receipts in their place: receipts don't count for Special Deliveries.
- The 3 writs for Special Deliveries are the cheapest in gold, no longer the cheapest per reputation: once Special Deliveries gets you to your goal, the extra reputation from a dearer writ buys nothing. The AH list only has opened Craftsman's Writs this character hasn't done. It never has a sealed writ, because a sealed writ opens into a random writ that could be one you have already done. Each writ counts once per character.
- Each quest step names Marcy Baker (Redridge Mountains 9.6 70.9) or Dokimi (The Barrens 50.1 29.3) and has a Map button. The crates step counts only the crates left after the quests ("Fill 82 more Waylaid Crates").
- The Shipping Label's 50 Merchant's Favor now counts toward your recipes, so the plan asks for slightly fewer crates.

## v0.31.2 (2027-01-02)

- Customize selection is grouped by profession. Each profession the addon reads for this character has a header with its icon, "6 of 14 included", the Favor of what is included, and its own Include tick box. Untick it to leave the whole profession out of the goals, the Favor, the crates, the AH list and the steps. Tick it again to get its suggested recipes back. The box shows a bar when only some of its recipes are included. The chevron on the header hides or shows its recipes.
- Each recipe has the icon of what it makes (the formula's icon for an enchant). Hover the row or the icon to see the game's item tooltip. Shift-click links it in chat and Ctrl-click tries it on. The Want / Don't want buttons are now an Include tick box. Click anywhere on the row to tick or untick it. A recipe left out is dimmed and stays where it is, so you can tick it back.
- The list opens shorter. Professions with recipes included open, showing those recipes first. The rest are behind "Show the other 53 recipes". Professions with nothing included stay closed.
- Under the summary, a second line says what the plan for the included recipes costs: crates, writs and gold in total. It changes with every tick. Back to suggested also undoes the professions you left out. Standing and Favor now sit in their own columns ("Friendly120 Favor" ran together).
- Potion of Elemental Purging (level 40, skill 280) and Potion of Venomous Blood (level 30, skill 275) now count as worth buying. A potion, elixir or other consumable whose recipe is learned at skill 250 or more now counts whatever its required level. No other Favor recipe changes. Dragonfire Potion (skill 245, level 35) still doesn't count.

## v0.31.1 (2027-01-01)

- Merchant's Favor recipes worth buying: a bind-on-pickup item now counts only when it is still useful at level 60. That means required level 52 or higher, or a place on a spec's BiS list on everlookdb.com (in a set, or among the 3 best choices for its slot). The level-50 sets (item level 55 belts, sandals and maces) no longer count: 13 of those 20 items are on no BiS list, and the rest rank 4th or lower in their slot. Seven lower pieces count now because they are on a BiS list: Talons of Wrath, Libram of Invocation, Warder's Wristguards, Warder's Sabatons, Warder's Waistguard, Sentinel's Waistguard and Skulker's Leather Waistguard. Tailoring keeps only the two reagent bags. For Tailoring and Alchemy that is 19 recipes and 3,060 Favor, and Honored is enough.
- Customize selection in the goal step: every Merchant's Favor recipe for your professions, with its Favor, the standing it needs and a short reason ("levelling gear, BoP level 45", "on 9 specs' BiS lists", "enchant, skill 250"). Each recipe has a Want / Don't want button. The goals, the Favor, the AH list and the steps then count only what you want. Your choices are saved per character. Back to suggested undoes them.
- The recipes goal is now called "Only the recipes worth buying" (or "Only your chosen recipes"). The verdict line says "no pet or mount". It never adds the pet or the mount.
- Crate Return in the plan: when a goal needs more reputation than the writs give at a good price, the plan uses Forged Delivery Receipts. Each receipt costs 15 Favor from Dianne Softstep (Redridge Mountains 9.0 76.6) or Kurvelk Shadowhoof (The Barrens 49.8 30.0). Used on an empty Waylaid Crate and handed to Marcy Baker or Dokimi, it gives +50 reputation, as many times as you like. The step names the vendor and has a Map button. It shows the cost per 1,000 reputation next to the writs' cost, and it says that Favor spent on receipts doesn't go to recipes. The empty crates go on the AH list.
- The crates step now says why there are so many: crates are the only source of Merchant's Favor (writs give reputation). It also says what the Favor is for (the recipes, the pet or mount, the receipts) and that fewer recipes means fewer crates. Crates give Favor and no reputation; hand-ins recorded up to 31 Dec match our data. The 40 Favor for an Artisan crafted crate comes from AllTheThings and no one has recorded it at a hand-in yet; the step says so.
- The Shipping Label, You're Hired! and Special Deliveries now say "once per character". This explains why they show again on another character. The quest you can repeat is Crate Return.

## v0.31.0 (2027-01-01)

- /ecraft trade and /ecraft writs open on the Merchant's Favor plan: one thing to do now, the next 3 steps, and the old lists behind Show details.
- Step 1 asks for the goal, with the options side by side in gold: the recipes worth buying for your professions, Revered (the Packmule Treat and the recipes it unlocks) and Exalted (the Pack Kodo). Each option says the reputation, the writs, the crates and the Favor. One line names the cheapest, and it is picked by default. A goal the auction house can't fully supply says why and shows no price.
- Then the path: one auction house list ("Favor plan") with every writ, crate and item the goal needs, the one-time quests where the plan takes them (You're Hired!, Special Deliveries), the crates for Marcy Baker or Dokimi, each writ at its customer, and each recipe at its vendor. Every place is named with its coordinates and has a Map button. The steps tick off as you buy, hand in and learn. Only this character's bags, bank and mail count, because it hands the writs and crates in.
- Merchant's Favor bulk plan: a crate or bundle you already have now counts even when the auction house has none left.

## v0.30.0 (2027-01-01)

- One trip to the auction house is now the default. Everything the route needs that the AH has goes on one AH list at the AH price: materials, vials and other vendor goods, and patterns. Only what the AH has none of comes from a vendor, and that vendor is named with city and coordinates.
- The guide asks one question on top of a new route: "All at the auction house: 38g 20s, one visit" with Buy it all at the AH, or "Vendors where cheaper: 25g 10s + 4g travel, ~40 min, 6 stops" with Plan the vendor route. One line says which is cheaper once travel is counted. Travel is counted as your time (Value my time). Flight, boat and portal fares are not in our data, so they are not counted; the tooltip says so. Items with no AH price yet are counted and named. The answer is kept per route. On an older route the same box offers Finish with one AH trip, which plans the rest from your skill now; what you already bought counts.
- Cause of "bought the whole AH list and still missing Goldthorn": the list left out what another character held (8 Wild Steelbloom, 4 Goldthorn and 3 Stranglekelp on Why, 2 Sungrass on Isa), but no one was asked to mail them. On a one-trip route, other characters' materials no longer count; they go on the list. New setting: Vendor stops where cheaper (new routes), off by default.
- Patterns: a pattern only sold by a vendor outside your city, including Merchant's Favor recipes, is avoided whenever another recipe works. A pattern that binds on pickup is never priced from the AH. Prep names the vendor ("at Soolie Berryfizz, Ironforge 66.6 54.7") instead of "at its vendor" or "in your city".
- The step card's Fill shopping list button now says what it adds, for example "Add 4 Goldthorn +2 more to the AH list". Prep has one action for everything still to buy: Add all N to the AH list.
- No UI text names a vague place any more ("at its vendor", "in your city", "your trainer"). Every place is named, or the text says "vendor unknown" or "trainer unknown". A test checks this.
- Discolored potions, when you allow them: the guide shows their quest chain before the first one. Alliance: My First Alchemy Set (5 Empty Vial, 5 Peacebloom, 5 Silverleaf) and My First Real Potion (3 Murloc Eye), both from Odd Child, Westfall. Horde: Quinn Yorick's line in Silverpine Forest. Its Discolored Worg Hearts are farmed from Bloodsnout Worg (46%), Mottled Worg (39%) and Worg (39%). The quest items are on the AH list and the trip. The rule that the trainer teaches only after the chain comes from players' recordings, not the game data, and the guide says so.
- Data: the quest chains that give the Discolored recipes, with what each quest asks for (EG Link, AllTheThings) and drop chances (classic-db).

## v0.29.1 (2027-01-01)

- The Discolored healing potions (Minor to Major) are left out of every Alchemy route by default, for the Alliance and the Horde. Only a special trainer teaches them: Odd Child by the way down to the Deadmines, or Apothecary Renferrel in The Sepulcher. Minor and Major Discolored Healing Potion also come as a recipe item, so the addon took them for ordinary trainer recipes and sent you to a Stormwind trainer for them. New setting: Allow Discolored potions, off by default. The guide lists them under Recipes you don't want as "excluded by default: Discolored potions (special trainer)"; Shift+right-click allows them.
- A route planned by an older version that uses one says so on top: "This route uses Discolored potions", with New route without them.

## v0.29.0 (2027-01-01)

- Prefer things I can use: the planner picks recipes whose product your character can use, when that costs little more. It reads the item's class restriction and what it is for: mana potions for a caster, Strength for a Warrior, armour type and stats for gear. A Warlock's Alchemy route leaves out Rage Potion and Great Rage Potion (Warrior, Druid only). The default limit is 20% or 1g more for that recipe's crafts, whichever is more. On for Alchemy by default and available for every profession. It can count all your characters' classes, not only this one. Under Route it says what it did: "Picked Swiftness Potion over Rage Potion: you can drink it (+88s)". When it keeps a recipe, it says why: "Kept Rage Potion: cheaper by 1g 6s; you can't use Rage Potion (Classes: Warrior, Druid): sell it."
- No auction house prices: Calculate waits. A block says what is missing and how old it is, with How to scan, Price feed (App) and Plan anyway with vendor prices only. It also shows when prices are older than 2 days or cover fewer than 60% of the materials. A route planned with vendor prices only says "Not price-checked" in the planner and the guide until you plan it again with prices.
- Planner totals use coin icons. When something has no price, the tile reads "TOTAL, AT LEAST" and says "9 items have no price yet" under the amount. Hovering the tile lists those items. The AH chip says "no prices yet" on a vendor-only route. A bare "+ 15 ?" no longer shows.
- The step card on a recipe you don't know yet shows how to learn it, not a dimmed Craft button. It can be Use the pattern (in your bags: the button uses it), Take the pattern from your mailbox or bank, Buy pattern on the AH (at the auction house it searches for it), Buy pattern from the vendor (pins it on the map) or Learn from the trainer (pins the trainer). Once you learn the recipe, the button crafts.
- Cards: the map-pin card has an x and a Dismiss button, and it stays 4 s instead of 8. Skill-up cards and the card that says an alt's plan needs things have an x too. The mouse on a card keeps it up.
- Data: who can use what each recipe makes, from the client tables.

## v0.28.11 (2027-01-01)

- The AH list and the guide's Prep now count the same. An alt's items that aren't worth fetching (Fetch from alts only when it saves at least ...) are bought instead, and the list sent from the planner now buys them too. Before, the planner's list took them off (9 Mageroyal on another account: the list said 35, the guide 44).
- When Prep buys something an alt has because fetching it isn't worth it, a line says so under the AH part: "9 Mageroyal on Why aren't worth fetching: buy 9 more (2s 25c)", with Add 9 to the list. Sending again updates the same list.
- Patterns the AH has for less than 10g are bought there by default, even when the trip to their vendor looks a little cheaper. The verdict says what the trip would save. Each pattern's Prep verdict has a Buy on the AH tick: untick it to get the pattern from its vendor; it is remembered. New setting: Buy patterns on the AH when under (gold), 10 by default, 0 turns it off.
- A pattern in your mailbox (or bank) counts as yours: no vendor stop, and its Learn row says "Learn Rage Potion from the pattern in your mailbox (take it first)". A pattern bought on the AH counts once EverlookDB Inventory has it as mail on its way.

## v0.28.10 (2027-01-01)

- Planner: the Total, Materials, Patterns and Trainers tiles are 12 px taller. There is room above the label and below the value, and the value sits in the middle of the space under the label. What is below the tiles moves down with them.

## v0.28.9 (2027-01-01)

- Not every trainer teaches every recipe of its rank. Georgio Bolero in Stormwind doesn't teach Black Mageweave Shoulders, Headband or Simple Black Dress: the data names only Timothy Worthington (Dustwallow Marsh) and Daryl Stack (Hillsbrad Foothills). The guide used to send you to Georgio for them. Now a recipe that only some trainers teach is learned from the nearest of them for your faction. If that trainer isn't in your city, it counts as a trip, and a far one when it is 10 minutes or more away or in no town.
- Routes leave out a far trainer's recipes together. Leaving out Black Mageweave Shoulders no longer brings in Black Mageweave Headband from the same far trainer. An Alliance Tailoring route from Stormwind now goes 185-195 Red Mageweave Pants, 195-200 Mageweave Bag, 200-210 Red Mageweave Headband... with no trip to Dustwallow.
- Data from everlookdb.com of today: 185 recipes with the full list of trainers that teach them.

## v0.28.8 (2027-01-01)

- Trainers that teach a recipe but train no rank now come from the data (classic-db, EG Link and the trainer windows players recorded), no longer from a hand-made list. A recipe only such trainers teach (59 of them) names the nearest one for your faction in its Learn row, with Map. For Discolored Healing Potion that is Odd Child in Westfall for the Alliance and Apothecary Renferrel in The Sepulcher for the Horde. A recipe that rank trainers teach too is learned from them as before.
- The far-trip rule is unchanged: such a trainer is a far trip when it is 10 minutes or more away or stands in no town.
- Learn skills from today's data: Major Discolored Healing Potion 250, Minor Discolored Healing Potion 50, both confirmed.

## v0.28.7 (2027-01-01)

- Skill-up guide: when a craft starts and the cast bars appear in the step card, the list under the card moves down in the same frame. Before, the list's first rows were drawn under the bars until the next redraw.
- "12 more below" has a strip of its own under the list. Before, it was drawn over the last row, see-through. The window is taller by the strip while it shows.

## v0.28.6 (2027-01-01)

- Data from everlookdb.com of today, with the trainer windows players recorded: the Discolored healing potions (Lesser to Major) are trainer recipes with their fees, taught by Odd Child in Moonbrook (Alliance) and Apothecary Renferrel in The Sepulcher (Horde).
- Horde are never sent to Odd Child.
- A lone trainer that stands in no town (Odd Child, at the Deadmines' entrance) counts as a far trip: with "Avoid patterns that need a long trip" on (the default), routes use its recipes only when nothing else works.
- The Learn row for such a trainer gives the skill it needs and says when that is an estimate: "needs ~115 (estimated; AllTheThings says 135)".

## v0.28.5 (2027-01-01)

- Skill-up guide: while a Craft N run casts, the step card has two bars, each with its own line. On top, the whole run: "19 of 22 · ~10 s left" with a thin gold bar that fills a step per craft and moves smoothly between. Under it, this craft: "2 s left on this one" with its own bar that starts over for each craft.
- Less garbage for the Lua garbage collector, so fewer stalls after a craft. Measured offline (tests/perf.py, a route with 10 characters): 450 KB to 331 KB of Crafting's own garbage per craft; the cast bars went from 83 KB per second to none. The guide asks for each item's count once per redraw instead of many times. It skips characters with none of an item. Tooltips are built only for rows that show them. The cast bars change their text only when a shown number changes.

## v0.28.4 (2027-01-01)

- Skill-up guide: when the list has more rows than fit, a line at its bottom says "12 more below" in the accent colour, with a down chevron. Clicking it scrolls a page down. It goes away at the end of the list.

## v0.28.3 (2027-01-01)

- The rank cap can't be missed. At 75/75 (150, 225) with a route that goes on, a red banner on top of the guide says "Your Alchemy is capped at 75/75 · crafting gives no skill now · Train Journeyman at <trainer>, <city>", with Map (and the level it needs when you are too low). Craft and Craft 1 are dimmed and say why. A craft at the cap from the profession window, with or without a route, shows a red card with a warning sound and a red chat line: on the first craft, then every 5th. Five points before the cap a yellow note says "4 points to your cap (150): train Expert at <trainer> before then", with Map.
- Skill-up guide: Prep is split by trip. "Prep for trip 1 (now)" is what the step card counts. "Prep for later trips" is folded below with its own count.
- When the trip you are on is short, the first line under it says what is missing and how to get it: "Missing for this trip: 5 Empty Vial (buy at <vendor>, 20c)". The step card says "Missing: 5 Empty Vial" instead of "Prep first: 5 things to gather".
- When a trip is short only for its last part, its steps open anyway with "Start now: you have enough for 175-220; get the rest before 220". Craft works.
- Fetching from alts only when it's worth it (replaces "buy instead of fetching when it's cheap"). A character is worth logging on to when what it holds for the route saves at least 2g and 10% of the route's materials, after postage and about 3 minutes of your time. Vendor goods are always bought, so 4 Empty Vial on an alt are no longer a reason to log on. Once you log on to an alt anyway, its cheap auction house items come along. Prep says "From Isa: 120 Heavy Leather (saves 6g, 40% of the route's materials) + 8 Silk Cloth along with it". A folded line lists the rest: "Not worth fetching: 20 Red Dye (vendor, 10s), bought instead". New settings: "Fetch from alts only when it saves at least [2g] and [10%] of the materials", and "Also take cheap vendor goods from alts".
- Each "Log on to Why and mail these" group says how old Why's bag count is: "Why's bags as of 07:11 · 1 h 20 min ago". It is in orange when the count is older than 30 minutes or Why was played after it was read: "May be out of date: log on to Why to check". Its items then read "probably on Why". A live count from EverlookDB Inventory is never called old.
- Items that reach you by mail, from anyone, take the alt's line away once you have what the route needs.
- Add to shopping list, Fill shopping list and the planner's Add to auction house list give feedback: a short chime, and the button flashes and says "Added" with a tick for 1.5 seconds. A card says what happened: "Added to your auction house list", the list's name as EverlookDB Auctions saved it ("Tailoring 150–230 · Who-Am"), how many items and the planned total. It also lists what is not on the AH list and where to get it: "Also needed, not on the AH list: 5 Empty Vial (vendor, 20c); 20 Sungrass (from Isa)". With nothing to add, the card says so. Queue next steps does the same: "Queued 3 steps", or "These steps are already in your crafting queue".
- Sending the list again after a skill-up updates the same list. The list's range is now the route's, not your skill at the time.
- Bags are counted half a second after they change, not 2 seconds.
- The guide redraws as soon as you learn a recipe at a trainer ("You have learned how to create a new item: ..."). Before, a Learn row could stay unticked until something else redrew the guide. It also redraws after the trainer window and the profession window change.
- Odd Child, a lone trainer in Westfall (42.5 71.5, in Moonbrook by the house that leads down to the Deadmines), teaches the Discolored healing potions. This was recorded by EverlookDB; no other data has it. Routes now count the trip to Odd Child from your city, and with "Avoid patterns that need a long trip" they use these recipes only when nothing else works. Kept in a route, the Learn row says "Learn Discolored Healing Potion at Odd Child, Westfall 42.5 71.5 (in Moonbrook, by the house that leads down to the Deadmines)" in orange, with Map. It no longer points to a Stormwind trainer.
- Right-click a step: "Never suggest this recipe", and for a lone trainer's recipe "...or any other from Odd Child". The route is planned again from your skill, and these recipes are never used again on any of your characters. They are listed under "Recipes you don't want" at the bottom of the guide. Shift+right-click one there to allow it again.
- Skill-up cards sit at the top centre of the screen, just under the top bar, and are animated. The card slides down with a small pop. The bar fills from the old value with a glint, the skill counts up, the +N glows once and the icon bounces. A second skill-up while the card is up continues on the same card. New settings: "At the top centre of the screen" (off: at the right, under EverlookDB Auctions' loot cards) and "Animate the cards".

## v0.28.2 (2027-01-01)

- Fixed the lag after each craft with the skill-up guide open. A craft fires several events at once: the cast, the skill-up, the skill list and the bag change (EverlookDB Inventory's, after its read). Each one redrew the whole guide, and each redraw asked EverlookDB Inventory about every item again. Now a burst of events gives one redraw, a moment after the craft. During a batch (Craft 9), the step card and its cast bar update on each cast and the whole guide redraws when the batch ends, or every 6 seconds in a long batch. EverlookDB Inventory's counts are kept until it says something changed. Measured offline (a 9-step Tailoring route, 70 items, 10 characters): one craft took about 50 ms of our work, with 5 redraws and 400 Inventory counts. It now takes about 6 ms, with 1 redraw and 15 counts (tests/perf.py).

## v0.28.1 (2027-01-01)

- Skill-up guide: the patterns your route needs are in Prep now, not on the trip. Each pattern has its options on aligned lines, with what each costs once your time is counted: "AH 3 listed, 10 min ago 1g 80s", "Vendor Brienna Starglow, Thalanaar: 15s + ~25 min 2g 65s", "Summon 15s + warlock summon ~3g + ~5 min 3g 65s". The option the guide picks is ticked, and one verdict line follows: "Buy it on the AH: saves the ~25 min trip for 1g 65s more", or "Buy it from the vendor: saves 1g 35s even with the trip". The trip is counted from the city you are in (Stormwind, Ironforge or Theramore; Orgrimmar, Undercity or Thunder Bluff), else your hearthstone's city. It is an estimate by flight path, with a hearthstone back.
- You must check the AH before the guide sends you to a vendor that is a trip away. With no AH price, or one older than a day, the pattern says "Check the AH first". Prep is then not done, and the trip is not "Ready to go". At the auction house, Search AH (or Shift+click the pattern) searches for it. If the search finds none, the vendor wins. "Go to the vendor anyway" decides without an AH price, and "Check the AH instead" takes that back. A pattern that binds on pickup can't be on the AH. The guide then says "not sold on the AH (binds on pickup)" and weighs only the trip and the summon.
- A pattern the guide buys on the AH goes on "Add to shopping list" at the price it counted.
- A pattern row is the pattern itself, everywhere: in Prep, in the trip's Bring list, on the Learn row, in the shopping list, and on the card's "Learn it first" button. It has the pattern's icon and name, and the game's own tooltip for it (binds, requirements, other addons' lines). Our lines follow: both ways ("Get it on the AH (1g 80s) or from Brienna Starglow, Thalanaar (Feralas) (15s, ~25 min away)"), the options, the verdict and the other vendors. Shift+click searches it on the AH, or links it when the chat box is open. Ctrl+click is the item's own click.
- The trip lists the pattern under Bring: ticked when it is in your bags or mailbox, in gold when you buy it from its vendor on the way, missing while it is still to buy on the AH or check. The Learn row says "Learn Azure Silk Cloak from the pattern in your bags". The trip only goes to the pattern's vendor when the vendor is the pick.
- New setting, on by default: "Avoid patterns that need a long trip". A pattern that binds on pickup and whose vendor is about 10 minutes or more from your city is used only when no other recipe works. Stormwind to Thalanaar (Feralas) is about 25 minutes, so a tailor at 140 in Stormwind no longer gets Azure Silk Cloak. New setting: "Warlock summon costs about", 3g to start.
- Skill-up routes pick patterns by the same cost: the cheapest of the AH price, the vendor price plus the trip (valued like "Value my time") and the vendor price plus a summon. The totals still show what you pay.
- If a route still needs a far pattern that binds on pickup, you can't miss it. An orange banner at the top of the guide says "This route needs Pattern: Azure Silk Cloak: binds on pickup, only sold by Brienna Starglow in Thalanaar (Feralas) (about 25 min from Stormwind)", with Map, "New route without it" and why the route kept it ("no other recipe you can learn gives points at 140-150"). It is also the first row in Prep, and the planner's route summary says it before you start.
- A route planned before this version that has a pattern shows one line on top: "Planned before pattern costs and travel were counted", with "New route from your skill now". That button asks first, as before; the route is never replaced by itself.
- Skill-up guide: step names no longer get cut off ("150-170 Long Silken..."). The right side gets shorter first: "craft ~20x, buy 22 · ~15 min", then "~20x · ~15 min", then "~20x".
- Skill-up planner: Total is the first tile, highlighted and bigger; Materials, Patterns and Trainers follow, with labels that fit.

## v0.28.0 (2027-01-01)

- Skill-up guide: a pattern row says where to buy it: "Buy Pattern: Azure Silk Cloak from Brienna Starglow, Thalanaar (Feralas) 15s", with a Map button that pins that vendor. You get the vendor of your faction (or of both factions) nearest the trip's trainer. The tooltip names the other vendors, says "Limited stock" when it can sell out, and shows the auction house when it has the pattern: "Or on the AH: 3 listed, 14s 80c each (10 min ago)". If no vendor sells to your faction, the row says so in red, names where a character of the other faction can buy it, and suggests picking another recipe. Vendors whose faction isn't in our data are marked "side not known".
- Pattern vendors come from more sources now: WoW Forever's own vendors that players recorded (for example Norvin Alderman, "Cloaks", Alterac Mountains, sells Pattern: Azure Silk Cloak). 75 patterns gained vendors and 14 of them had none before. 491 patterns sold by vendors were filed as "drop" in the item data; they now count as patterns.
- Skill-up routes: if a pattern's nearest vendor is a long way from your trainer, the travel costs time when the route picks recipes: about 25 minutes to another continent, less on the same one, valued like "Value my time" (at least 1g per 10 minutes). A trainer recipe that costs about the same wins. The travel never shows in the totals.
- Skill-up guide: a trip with a pattern vendor in another place lists that vendor as its first stop: "Go to Thalanaar (Feralas), then Stormwind City". A vendor about 10 minutes or more from the trainer gets its own line, "Far stop: Thalanaar (Feralas), for Pattern: Azure Silk Cloak", with a "New route without it" button. The button plans the route again without that recipe. To get the recipe back, Shift+right-click it under "Left out".
- Map pins say what they are for. TomTom's waypoint title (on its map pin and its arrow) reads "From your Tailoring guide (EverlookDB Crafting)", then "Buy Pattern: Azure Silk Cloak from Brienna Starglow", then "Thalanaar, Feralas, 89.0, 46.0". Vendor goods, trainers, sell stops and writ customers get the same three lines. If TomTom is installed, only its waypoint is set, with no unlabelled game pin on top. Without TomTom, the game's map pin shows these lines when you hover over it on the world map.
- Pressing Map always says where the pin went. In chat: "Pinned on your map: Brienna Starglow, Thalanaar (Feralas) 89.0 46.0 · for Pattern: Azure Silk Cloak. Press Map again to remove." A small card also opens with a sound. It shows the NPC, what the pin is for, the place, how far it is ("Kalimdor, far from you"), and Open map and Remove pin buttons. The card stays 8 seconds, stays longer while the mouse is over it, then fades. If a pin can't be set, the card says why in red. Removing a pin is confirmed the same way.
- Skill-up guide: while a row's NPC is pinned, the row shows "pinned" and its button reads Unpin.

## v0.27.5 (2027-01-01)

- Skill-up guide: a ticked Bring row no longer shows "0 / 24". Items waiting in this character's mailbox count in have / need, in blue: "24 / 24", or "30 / 30" for 18 in your bags and 12 in the mailbox (the tooltip shows the split). Vendor goods the trip buys on the way show "— / 30" in gold, next to "buy 30 at Outfitter Eric on the way".

## v0.27.4 (2027-01-01)

- Skill-up guide: a trip is "Ready to go" when everything it brings is in your bags or in this character's mailbox, and you carry the gold for the vendor goods it buys on the way. With items in the mailbox the heading says "Ready to go · pick up 3 things from your mailbox first". Before, it said "Not packed" until all of it was in the bags, even vendor goods you buy on the trip.
- Skill-up guide: each Bring row says where its count is: "ready in your bags", "ready for pickup in your mailbox" (ticked in blue), or both: "150 ready in your bags, 81 ready for pickup in your mailbox". Have / need still counts your bags.
- Skill-up guide: vendor goods say "buy 100 at Outfitter Eric on the way · 25s for 100", ticked in gold when the trip's gold pays for them. They count as missing only when you are short of gold.
- Skill-up guide: "With what you carry you'd stop at ..." now takes the mailbox and the vendor goods your gold pays for into account, so it only names real shortages. Short of gold, it stops at the first item you can't pay for.
- Skill-up guide: every trip says where it goes, on a line under its heading with a Map button: "Go to Jormund Stonebrow, Ironforge", or "Go to Ironforge (vendor), then Stormwind City (trainer)" when it needs two cities. The vendor line names the vendor: "At Outfitter Eric, Ironforge: buy what this trip needs". The trip's tooltip says what a trip is, where it goes, and how long it takes.
- Item tooltips: with EverlookDB Auctions v0.59.2 or later, which shows who can make an item in its own Crafting section, "You can make this", "Your alt can make this" and "Guild can make this" are left out here, so nothing shows twice. "Used in" and the skill-up route stay. With its Crafting section turned off, these lines show as before.

## v0.27.3 (2027-01-01)

- Item tooltips are narrower and easier to read. Lines from EverlookDB addons never make a tooltip wider than about 300 pixels; a long list of names or a long note wraps on its own line under its label.
- The lines come in sections with a short header: Prices, Crafting, Disenchant, Gear, Who has it. "You can make this", "Guild can make this" and "Used in" sit under Crafting.

## v0.27.2 (2027-01-01)

- Skill-up guide: a step is done only when your skill has passed its end. Right-click no longer marks a step done: marking one early only hid a step you still had to level through. If you level past a step with another recipe (gloves instead of the planned shoulders), the guide follows your skill as before.
- Skill-up guide: right-click a step for a small menu: "Show recipe" and "Find another recipe for this step" (Shift+right-click still does the second). The hint at the bottom says "Right-click a step: other recipe / show recipe".
- Skill-up guide: steps marked done by v0.27.1 or older that your skill hasn't passed are open again at login, with one line in chat: "Steps you had marked done are open again". Marks on steps you have passed stay under Done steps, each with Not done.
- Skill-up guide: a step bar above the card, full width: "< Previous step", "Step 5 of 12" and "Next step >". Both buttons are always there, greyed out at the first and last step with a tooltip that says so. Next to "Step 5 of 12" it says "You are here", or "Back to where you are" when you look at another step. The small arrows beside the recipe name and the link at the card's top right are gone.

## v0.27.1 (2027-01-01)

- Skill-up guide: a step marked done by accident can be taken back. Right-click still marks a step done, and now a line on top of the list says so: "Marked done: Black Mageweave Shoulders  Undo" (for the session). Undo puts that exact step back where it was. Before, the step disappeared with no way back, and the guide jumped to the next one.
- Skill-up guide: "Done steps (3)" at the bottom, folded, lists every step you marked done, each with "Not done". Undo and Not done only change the marks: the route stays, nothing is worked out again.
- Skill-up guide: Back and Forward arrows either side of the recipe name in the step card step through the route's steps. The card then says "step 4 of 12" and how that step stands (done, marked done, ahead), Craft and Show recipe act on the step shown, and "Back to where you are" returns to the step your skill is on. Only the view changes.
- Skill-up guide: "Start over" is now "New route from your skill now" and asks in the step card first: "Replace your route?" with Replace and Keep. The new route keeps the current target and counts everything you own. The route it replaces stays under Earlier routes in the planner with its done marks, and Use again brings it back with them.
- Skill-up guide: Prep rows count have / need like the Bring rows, then say what to do: "Bolt of Woolen Cloth  buy 39 at the AH (2g 35s for 39)  192 / 231", or "make 39 from 117 Wool Cloth". Before, a Prep row said "0 / 39", which read as "you have none" when 192 were in your bags. Make rows in a trip say "make 39" on the right, not "0 / 39". Every "x / y" in the guide, the planner and the tooltips is now have / need; the item tooltip's "Needed / you have" is "Have / need".

## v0.27.0 (2027-01-01)

- Skill-up guide: craft from the step card. "Craft 9" crafts what the step still takes, capped by the materials in your bags, and "Craft 1" crafts one. With the profession window closed, the same click opens it and the craft starts once its recipes are in. When the bags lack a craft's worth, the button says what is short ("Missing 3 Bolt of Silk Cloth"). In combat, while a craft casts, or for a recipe you don't know, the button is dimmed and its tooltip says why. The book icon shows the recipe in the game's window.
- Skill-up guide: a cast bar in the step card while you craft: the recipe, "3 of 9", the time left on this craft and for the whole batch. It also says "9 made" or "Interrupted" for a moment when the batch ends. It only updates every frame while a craft casts. The same casts keep measuring each recipe's crafting time.
- Show recipe is immediate and picks the right recipe every time. Before, the game's profession window wasn't loaded the first time in a session, so it missed the answer and opened on another recipe; a faction twin's recipe was asked for by the wrong ID. Now the window is loaded first, the recipe is selected by the window's own ID, and a closed window is opened first with the recipe selected as soon as its list is in. This also applies to Show recipe in the recipe browser.
- Skill-up planner: Calculate no longer freezes the game. The route is worked out a little each frame, 6 ms at most. While it works, the button says Cancel and a bar shows how far it is ("Working out the route... 168 to 194, 45%"). Cancel keeps the route you had. The new route, its left-out recipes and the cleared marks are set together when it is done. Start over and "find another recipe" in the guide work the same way, with a progress line above the guide's buttons. Only one route is worked out at a time.
- Skill-up planner: routes are worked out 6 to 12 times faster with the same results. Tailoring 1 to 300 took 30 s in the test harness and now takes 2.4 s; 168 to 225 went from 0.31 s to 0.05 s. The one-time-cost search asked for the same route many times, and walked all recipes at every skill point. Now each route is worked out once per run, only the recipes that give a point at a skill are checked there, and a demand the planner has seen before is not walked again. 15 fixed routes in tests/golden_routes.txt check that nothing changed.
- Skill-up planner: "Shopping list" is now "What you need", grouped by where you get it. Each group has a header with its count and total. Auction house has the "Add to auction house list" button, dearest first. Vendors are listed per vendor with one Map, or "Buy all here" at an open merchant. Make yourself, and Learn (trainer recipes in one row per trainer, ranks, patterns with where to buy them). What you already have is one line that opens on a click. Every row has the same columns: have / need, price each, and what the ones you still need cost ("16g 38s for 258"). A strip under the route totals ("Need: AH 35g 94s, Vendors 16g 6s, Trainers 50s") jumps to each group.
- Make or buy is shown as two aligned lines, buy first ("Buy 258 from the AH ... 16g 38s, 6s 35c each" and "Make 258 yourself ... 11g 92s, 4s 62c each"). A verdict line follows: "Making saves 4g 46s in total", or when the dearer way was chosen, why ("Making would save 1g 20s; buying chosen: you can't make it yet, learned at 205", "... saves ~43 min of crafting at your time value", "... your pick"). The tooltip repeats the same lines.
- Skill-up planner: the current route is always at the top: "Current route: Tailoring 168 to 225 on Brannoc", when it was calculated and its estimate, with Open guide and Recalculate. When today's prices move the estimate by 10% or more, it says "Prices changed: now about 82g (+10%)". /ecraft plan opens the page.
- Skill-up planner: Earlier routes. The last 10 routes on each character, with when they were calculated and what they were estimated to cost then, in total and per group. Use again makes one current (Undo brings back the one you had).
- Add to auction house list sends what the plan counted on: how many of each and the price each, and for the list its total, when it was planned, the character, the reason ("Tailoring 168 to 225") and where it came from ("EverlookDB Crafting · Skill-up planner", /ecraft plan). EverlookDB Auctions versions that don't read these ignore them.

## v0.26.0 (2027-01-01)

- Skill-up guide: crafting time. Each step says how long its crafts take ("craft ~10x · ~6 min"), each trip heading says its total ("Trip 1 of 3, 112-135 ~48 min"), and the top card says "~6 min left in this step". The times come from your own casts, measured as you craft (an average of the last ten for each recipe), else from the game's base cast time, which can be longer than in game: Long Silken Cloak is 45 s in the data and 36.5 s on the cast bar.
- New setting "Value my time", 1g per 10 minutes of crafting to start. When two recipes cost about the same, the route takes the faster one. A big gold difference still wins, and the time is never in the costs shown. 0 turns it off. It applies to the next route you calculate.
- Skill-up guide: a trainer only serves you from the skill of the highest rank it trains. Timothy Worthington (Artisan, Dustwallow Marsh) turns you away below 200, Georgio Bolero (Expert) below 125. A route from 152 now learns its 160 and 190 recipes from an Expert trainer, and the trip to Timothy starts at 200. Before, the trip from 152 sent you to Timothy for everything, and he wouldn't train you. The Map buttons for recipes and ranks follow the same rule.
- Skill-up guide: the bags no longer split a trip. A trip is one trainer and one place. When materials and the room for what you make don't fit, the trip says "Short on bag room: this trip needs 28 slots, you have 24 free", then how to make room: bank what the trip doesn't use (the biggest first, with slots each), get a bigger bag one of your characters can make or a vendor sells, or carry part later ("Or carry part later: mail 110 Silk Cloth to Isa now and have Isa mail it back; pick it up at the mailbox near Timothy Worthington when you reach 170"). What you leave with the alt goes on that character's list of what to send, with the skill it is for, and its Bring row says "with Isa, pick it up at 170". Short room counts as missing on the trip heading.
- Skill-up guide: money is part of the prep. Prep has a row "Gold for the trips: 27g 90s, you carry 3g 45s", ticked when you have enough. It counts trainer ranks, recipes learned at the trainer, recipes bought from vendors and vendor materials bought on the way. When you are short, it says by how much, and when one of your characters has the gold: "Log on to Mirelle and mail 24g 50s to Brannoc" (rounded up to 10s). The request is on that character's list too, and Fill mail puts the gold in. Each trip's Bring list has a Gold row (ticked, or "short 1g 20s", counting the trips before it), and "Not packed" counts it. "With what you carry you'd stop at" also stops at the first rank or recipe you can't pay for: "short 6g 15s for Artisan".
- Skill-up guide: room to craft. A trip keeps free slots for the largest batch a step makes before it is cleared out, at most 12. The Bring line counts both: "14 + 12 / 24 slots" (materials + output room). Each step says where its products go and when, with a Map button: "Sell 20 Azure Silk Pants at Elaine Compton, every 12 crafts", at the trade goods vendor nearest the trip's trainer.
- Skill-up guide: disenchant instead of selling. Each product is compared three ways: what a vendor pays, the auction price after the 5% cut, and what disenchanting it is worth. That value comes from EverlookDB Auctions when it is installed, else from the Classic disenchant odds and the auction prices of the materials. When one of your characters has Enchanting high enough for the item and disenchanting beats both by 20% and 1s each (postage off), the step says "Disenchant 20 Azure Silk Pants: mail to Mirelle (enchanter, 225), 12 per mail", or "Disenchant them yourself". With no enchanter, it is never suggested. Hover shows all three: "vendor 12s, AH 15s, disenchant ~24s".

## v0.25.1 (2027-01-01)

- Skill-up guide: when a trip makes something on the way (Bolts of Runecloth once you learn them at 205), its bag room now counts the cloth you carry until then, not the bolts, and the trip is split when the cloth doesn't fit. The Bring list has one row that takes either: "76 x Bolt of Runecloth  35 bolts + 205 Runecloth, make at 205". It counts the bolts and the cloth in your bags together, 5 cloth for one bolt.
## v0.25.0 (2027-01-01)

- Skill-up guide: an intermediate is made before a trip only when you know its recipe and have the skill for it now. Otherwise the trip brings its material and makes it on the way, right before the step that needs it: "Make Bolt of Runecloth at 205, learn it first". Before, a trip at 152 said to make Bolts of Runecloth first, which you can't do before 205.
- Skill-up guide: a trip's steps and what to learn are one list in skill order: "150-160 ...", "at 160: Learn Crimson Silk Pantaloons", "160-190 ...", "at 200: Train Artisan". A row to learn stays grey, without a Map button, until your skill gets there. The trainer is named once, on the Craft heading.
- Skill-up guide: packing comes first. A trip you haven't packed says "Not packed: 4 missing", lists what is missing first with where to get it, and says where you would stop with what you carry ("With what you carry you'd stop at 175: short 12 Bolt of Silk Cloth"). Its steps open once everything is in your bags, or when you click Start anyway. On a packed trip, "Ready to go", the Bring list folds to "All packed" and the steps open. While the trip you're on isn't packed, the top card's button is "Fill shopping list".
- Skill-up guide: Prep lists only what is still to do. An item that has arrived leaves the list. When everything from a character has arrived, its group goes and one line says "Everything from Isa has arrived" until the next Refresh. With nothing left, it says "Prep done". Characters on your other account are marked "(other account)", without the 1 hour wait: that mail arrives in minutes.
- New: when you log on to a character your route asks things of, it says so: "Crafting plan on Why needs things from Isa: 17 Bolt of Mageweave, 8 Blue Dye", with when it was asked, and a Show list button. The list shows each item and where it is on that character (bags, bank, mailbox), and ticks what you have sent. At the mailbox it opens by itself, and "Fill mail to Why" fills in the recipient and attaches what is asked from your bags, splitting a stack where needed. You press Send. When everything is sent it says "All sent to Why" and stops asking. Back on Why, what was sent counts as in the mailbox until it arrives. This works between characters on the same WoW account.
- Skill-up routes: a material that takes several items to make, such as a bolt from cloth, is now made when it saves at least 5s each and 10% of the price: a Bolt of Mageweave made for 1g 75s instead of 1g 97s. Before, making had to cost 40% less than buying. Start over to get the new route.
- Skill-up guide: a row you buy but could make says what making costs: "or make: 45 Mageweave Cloth (saves 1g 98s)", with the materials, cost and saving in the tooltip. When making costs more, it says "buying is cheaper".
- Skill-up guide: Shift+click on any item row (Prep, Bring, Make, the shopping list) or on a step searches for that item at the open auction house. Otherwise it puts the item's link in the chat line you are typing, or opens chat with it.
- New setting, on by default: "Buy instead of fetching from another character when it's cheap", with the amount (1g to start). When everything the route would take from one of your other characters costs less than that to buy, the route leaves that character out and buys its part instead. This saves logging on to it and paying postage for a few coppers' worth. Prep says so in one line: "Buying 8 Blue Dye (3c) instead of fetching from Isa". Your own bank and mailbox always count, and items nobody sells are still fetched. The shopping list and the planner follow the same rule.

## v0.24.1 (2027-01-01)

- Skill-up guide: every trip is written out, the current one first: each thing to bring on its own row ("2 x Bolt of Mageweave"), ticked when that many are in your bags or "1 / 2" when only some are, and the trip says "Ready to go" once all of it is in your bags. Then its trainer, steps and what to sell or bank. Click a trip's heading to fold it. The trips show while the prep is still open. The prep lists what to mail per character: "Log on to Isa and mail these to Why", then a row per item that ticks once it is on this character (bags, bank or mailbox). Characters on your other account say that mail takes 1 hour. Long lines switch to shorter wordings and are no longer cut off.
- Skill-up guide: what you make before a trip (bolts at the bank) is brought as bolts ("195 x Bolt of Silk Cloth", ticked by the bolts in your bags), not as the cloth. The cloth is only in Prep and in the Make row ("first, from 780 Silk Cloth in your bank"). Bolts made for skill-ups during the trip still bring their cloth.
- Skill-up guide: wider (440) with larger text: rows, counts and headings use the normal text size of the other EverlookDB windows, and trip headings are larger. The three buttons at the bottom size to their labels and no longer overlap. The hint above them uses a shorter wording when the long one doesn't fit.

## v0.24.0 (2027-01-01)

- Skill-up routes: the bolts (and other materials) later steps need are now steps of their own, made as soon as you can learn them and while they still give points: orange first, then yellow ("112-115 Bolt of Silk Cloth, you need them for later"). Their points count, so fewer paid-for crafts fill the route; before, they were only a "Make" row and their skill-ups were lost once they turned gray. The Make row keeps only what is made after that. Start over to get the new route.
- Skill-up guide: the route comes in trips, one load of your bags each. The current trip in full: what to bring (from your bags, bank, mailbox and alts, the rest to buy, with Buy at an open vendor for the whole trip), what to make first (bolts take a quarter of the room), what to learn and from whom (one trainer for the trip: "Georgio Bolero, Stormwind City"; now, or at the skill it can first be learned), the steps, and what to sell or bank after. Later trips are one line each. The trips follow your free bag slots (2 kept spare; special bags like herb pouches don't count) and update when your bags change or you press Refresh. The whole route's shopping list is folded at the bottom.
- Skill-up guide: a Prep section comes first, for the whole route: mail from your alts ("Mail from Mirelle: Silk Cloth 30"), one auction house list (Add to shopping list sends it to EverlookDB Auctions) and the bolts to make now because they give no skill-ups any more. It all goes to your mailbox and bank; vendor goods are bought on each trip. "Prep done" once everything is on this character; until then the trips are one line each (click to see the first) and the current step says "Prep first". Each trip then starts by loading its part from the bank and mailbox.
- Skill-up guide: crafted items no longer show as "item 7046" before the game has loaded them: the recipe's name stands in, and the guide redraws when the name arrives.
- Skill-up guide: a step whose recipe you don't know yet has a Map button to its trainer or vendor, and says "learn at ..." when there is room.

## v0.23.2 (2027-01-01)

- Skill-up guide: a Refresh button in the title bar (next to the planner cog) counts your bags again at once and updates have / need, the errands and the costs. The route stays; Start over plans a new one. The guide still updates by itself 2 seconds after your bags change.
- Skill-up guide: "Made 10 · ~5 crafts left" showed broken characters between the two; it shows a dot again, and the line gets shorter instead of running under Show recipe.
- Skill-up guide: a shopping row never runs under its count and cost. When "make it: save ..." doesn't fit it becomes a green "make" (the tooltip says how much it saves), then "AH" or "vendor" goes.

## v0.23.1 (2027-01-01)

- Skill-up guide: "In your bags" says where the rest of what you own is, on each row ("18 in bank, 45 on Isa") and in short errands above them ("Get from your bank: 3 items", "Mail from Isa: Silk Cloth 45"). Hover for every item; the bank count is from your last visit there, other characters' from their last login.
- Shopping list tooltip: says how many you have and that only the part still short is priced.
- Costs: materials you already own are no longer priced. Owned intermediates like bolts now take their cloth off the planner's total, and when two steps use bolts, the bolts you have count once: before, both steps counted them and the list came up short on cloth.

## v0.23.0 (2026-12-31)

- New trade faction plan (`/ecraft trade`, also a button in Craftsman's Writs and a row in /edb). For this character: the one-time quests done and the next step ("Fulfil 2 more writs for Special Deliveries"), your standing and Merchant's Favor, writs done by rank, your professions and how many of their Favor recipes worth buying you know, the ones still to buy with their price, standing and whether you can buy them now, the Favor that takes (about how many Artisan crates), and Revered and Exalted in writs.
- "Worth buying" leaves out levelling filler: bind-on-pickup items under level 50, potions, food and kits under level 45 and enchants learned under 200. Bags, gadgets and gear that binds when equipped always count.
- "Show on everlookdb.com" gives a link to the trade faction guide with your plan in it. It holds numbers only, no names.
- Data: everlookdb.com's newest sources for the same game build: how and by which side some recipes are learned (the Leatherworking trainer belts are Alliance only), vendors and NPC spots.

## v0.22.12 (2026-12-23)

- 278 recipes that are not in WoW Forever, most of them from Season of Discovery, are gone from the recipe lists.
- Materials, training costs, and where trainers and vendors stand follow the newest WoW Forever data.
- Craftsman's Writs: the six writs marked for one faction only are open to both.
- Skill-up guide: learning a rank or a recipe at a trainer refreshes the open guide. It waited for an event this version of the game does not have.

## v0.22.11 (2026-12-13)

- With the new EverlookDB Inventory addon installed, skill-up plans, the crafting list and shopping count the materials on your characters on your other WoW account too, shown as "40 on Isa (other account)".

## v0.22.10 (2026-12-13)

- Profession window: the craft count you type or click up no longer jumps back to 1 when the game refreshes the window by itself. It stays until you pick another recipe or start crafting.

## v0.22.9 (2026-12-13)

- Skill-up routes are now cheapest in what you pay. Before, a craft that resells well on the auction house counted as nearly free, so a route could pick a 27g craft over an 86s one. Want that back? Turn on "Count selling crafts on the auction house" under Route choices.

## v0.22.8 (2026-12-13)

- Skill-up guide: the header says when the route was planned, in green ("new route at 11:10") for the first hour, so you can see that Start over worked.

## v0.22.7 (2026-12-13)

- Skill-up guide: the current step counts what you've made ("Made 3 · ~11 crafts left") until it ticks off.

## v0.22.6 (2026-12-13)

- Skill-up routes no longer include patterns that cost a token instead of gold, like Mystic Thick Armor Kit from the Desolace centaurs (Carved Centaur Totems) and the Spiritcaller patterns. Recalculate your route to drop them.

## v0.22.5 (2026-12-12)
- Planner: materials that take more items than they make (3 leather scraps for 1 Light Leather) are now bought ready-made unless making them saves at least 40%. Hundreds of scraps through the mail and your bags aren't worth a few silver.
- Skill-up guide: when you could make a material you're buying for less, its shopping-list row says so ("make it: save 55s"). Click the row to make it yourself, click again to go back to buying. Your call.

## v0.22.4 (2026-12-12)
- Planner: a material is only made from scratch when that saves at least 10% over buying it ready-made. Before, saving a few coppers was enough, so a Leatherworking route could have you buy hundreds of Ruined Leather Scraps and turn them into Light Leather one by one.
- Skill-up guide: scrolling the list no longer leaves random rows highlighted.
- Skill-up guide: the next recipe's name shows in full at the top again (it could shrink to "..").

## v0.22.3 (2026-12-12)
- Planner: turning on "Patterns from the auction house" really can't raise your total any more. The last fix compared the routes after taking off what the crafts sell for, but the Total you see doesn't take that off, so a route could still show more (100g instead of 88g). It now compares the Total you see.
## v0.22.2 (2026-12-12)
- New "Start over" button in the skill-up guide (bottom left, click twice). It throws away the route, its marks, the recipes you swapped out and its shopping list, then works out a fresh route from your skill now with today's prices. Undo in the planner brings the old one back.
## v0.22.1 (2026-12-12)
- The profit box no longer covers the game's red "Requires ..." line (for example "Requires Fermenter" on Shadow Oil): it sits below it.
## v0.22.0 (2026-12-12)
- New in the profession window: under the selected recipe, "Buy mats on AH for" and "Sell on AH after cut", from your newest auction scan, with the profit or loss beside it. A material a vendor sells for less counts at the vendor price. Hover for each price and how old the prices are.
- New "Best profit" button above the recipe list: the recipes you know, most gold per craft first. Click one to select it. Both can be turned off in the settings ("Profit box in the profession window").
## v0.21.2 (2026-12-12)
- A recipe you saw at a trainer, but which no trainer teaches in our data, no longer lists every Artisan trainer as a place to learn it. The tooltip says a trainer you visited listed it and, from now on, names that trainer.
## v0.21.1 (2026-12-12)
- Planner: "Patterns from the auction house" can no longer make your route more expensive. It now also plans the route without those patterns and keeps the cheaper one, so a pricey drop recipe like Greater Arcane Elixir is only picked when it actually saves gold.
## v0.21.0 (2026-12-09)
- Reputation recipes (the Merchant's Favor ones) now use Blizzard's new, much lower material counts, so the planner, your plans and the guide cost them right.
- Craftsman's Writs are one-time quests now: each writ once per character. The Writs window marks the ones you've done and no longer counts down to a daily reset.
- Writ reputation is up: Journeyman +175, Expert +225, Artisan +300. Expert writs need level 20 and Artisan writs level 35; the plan leaves out the ones you can't take yet.
- The reputation plan now includes "You're Hired!" (+3,000) and "Special Deliveries" (+4,000), and the Merchant's Favor plan counts the 25 Favor "You're Hired!" gives.

## v0.20.1 (2026-12-08)
- Windows no longer jump when you drag or resize them. The guide, the planner, the queue and the other Crafting windows follow your mouse and stay where you put them, also when the guide gets longer or shorter afterwards.

## v0.20.0 (2026-12-08)
- Crafting queue: deleting a plan is now in plain sight. The open plan's tab has a small x, and Rename and Delete plan sit on the line under the tabs. An empty plan goes at once; a plan with recipes asks first.
- Crafting queue: empty "New plan" tabs no longer pile up. Pressing "+ New plan" while you're on an untouched new plan just lets you name that one, and a new plan you leave without naming it or adding anything is taken away.
- Crafting queue and Recipes: Esc now closes these windows, and they open in each other's place with a Back link like the other windows. Esc in a window you came to from another takes you back there.
- Recipes: "Add to queue" keeps you in Recipes, so you can add several in a row; the new "Open queue" button beside it takes you to the queue. The search box has an x, and Esc clears it.
- Skill-up planner: "Forget route" takes a profession's route away again, and "Undo" brings back the route you had before the last Calculate or Forget, with the steps you had marked done.
- Map and Waypoint buttons: press the same one again and the pin comes off the map, and the map pin you had before is back.
- Moving the skill-up cards: Esc puts them back where they were; right-click keeps the new spot.
- Esc in the "keep" box, the Merchant's Favor goal and the Writs reputation box puts back the number that was there.

## v0.19.3 (2026-12-08)
- Skill-up guide: the card says what it is, "Craft this next to level up", and which plan it comes from. It moves on by itself when your skill passes the step.
- Crafting queue: the name box for a plan now sits on that plan's own tab instead of covering the first one. It says what the keys do: Enter keeps the name, Esc cancels. Pressing Esc after "+ New plan" takes the new plan away again and opens the plan you were on.

## v0.19.2 (2026-12-08)
- Skill-up guide: finished steps are now all grey. Before, a done step could still show in green or orange, which looked like the step you were on.

## v0.19.1 (2026-12-08)
- A picture at the top of the planner and of the Crafting page in the EverlookDB window (/edb): a smith at the forge at night.

## v0.19.0 (2026-12-08)
- The crafting queue now holds plans: a tab for each, so you can see what you planned and for whom. Make a new plan, rename, clear or delete one (click its tab again, or right-click it). Your old queue is split into plans by who crafts it, like "Fake: Engineering".
- The plan made for the character you're on opens by itself. Queue buttons add to the open plan and say which one.
- Search box at the top: finds recipes, materials, professions and characters in the plan, and points to other plans with a match, one click away.
- The scrollbar in the crafting queue and the skill-up guide can be dragged, and a click above or below it jumps a page.
- A route for a profession this character hasn't learned yet says so, instead of showing "?" for the skill.

## v0.18.0 (2026-12-08)
- Every window has the same slim title bar: drag it to move the window; the gear and close sit on the right.

## v0.17.0 (2026-12-08)
- In the EverlookDB window (/edb), Crafting has tabs: the guide, the crafting queue, recipes, Merchant’s Favor, Craftsman’s Writs and the planner show right inside it.
- Opening one Crafting window from another (the guide’s planner, say) puts it in the same spot, with a link at the top to go back, instead of stacking windows.

## v0.16.0 (2026-12-08)
- Has its own page in the EverlookDB window (/edb): where your skill-up route stands, and the guide, crafting queue, recipes, Merchant's Favor, Craftsman's Writs and the planner in one click.

## v0.15.0 (2026-12-08)
- /ecraft now opens your skill-up guide, or the planner when you haven't planned a route yet. The gear in the guide (or /ecraft options) opens the window with every setting.
- No route yet? The guide shows a "Plan a profession" button.
- Every button that fills your auction house shopping list now says "Add to shopping list", and the reply names the list. The craft queue button is simply "Queue".

## v0.14.0 (2026-12-08)
- Skill-up guide: recipes that have to be crafted next to a camp feature (a Fermenter for Viridian Dye, a Tanning Rack, Spinning Wheel, Iron Oven, Master Forge and more) now get a step before them: buy one, light your own campfire, place it and craft them all there. It's on the shopping list too, with its price.
- Fresh recipe and price data.

## v0.13.2 (2026-12-08)
- Skill-up guide: every step says the skill it takes you from and to, and how many to craft, like "185–215 Elixir of Agility, craft ~27x".

## v0.13.1 (2026-12-08)
- Skill-up guide: when you scroll the list, the section you're in keeps its title at the top (Shopping list, In your bags, Steps), and a thin scrollbar shows where you are.

## v0.13.0 (2026-12-05)
- New: Craftsman's Writs (/ecraft writs, or the Writs button in Merchant's Favor). Pick a goal (Friendly to Exalted, or an amount) and see your standing, the cheapest writs per reputation on the auction house (the writ plus the item it asks for, bought or crafted with a recipe you know), the gold and the days it takes, each writ once a day.
- "Hand in today" lists the writs in your bags and the ones you're buying, zone by zone, with the customer and a Waypoint button. Writs you've done today are marked.
- "Send plan to Auctions" puts every writ and item on one shopping list in EverlookDB Auctions.
- Writ tooltips show the reputation, the customer and the gold per reputation. Customers nobody has found yet and Artisan reputation nobody has reported yet are marked as such.

## v0.12.1 (2026-12-05)
- Recipe tooltips that say "Requires Friendly with this faction." now name the faction (Azeroth Commerce Authority for the Alliance, Durotar Supply and Logistics for the Horde) and show where you stand with it.

## v0.12.0 (2026-12-05)
- Merchant's Favor: new "Buy for" bar. Type how much Favor (or how many crates) you want, and it works out the cheapest mix of crates and bundles, within what the auction house has up. "Send plan to Auctions" puts everything on one shopping list in EverlookDB Auctions.
- Merchant's Favor: new "Re-check" button. It reads every Waylaid Crate from the game as it is now (level and bundles), marks any crate that changed in game and ranks it by the game's values, and reads prices again. The window also shows how much Favor you have.
- When you turn in a crate, the Favor it really paid is remembered, so crates whose Favor wasn't known yet (Artisan) get ranked too.
- Recipe and price data refreshed.

## v0.11.8 (2026-12-03)
- The Skill-up planner opens from EverlookDB Auctions too: its new "Level a profession" page has a button for every profession.

## v0.11.7 (2026-12-01)
- Recipe tooltips (patterns, formulas, plans) now list what the recipe uses, with how many you have, and any tool it needs.

## v0.11.6 (2026-12-01)
- Guide: "not this one". Shift+right-click a step when you can't get that recipe, and the route is planned again with other recipes. Skipped recipes are listed under "Left out"; Shift+right-click one there to use it again.

## v0.11.5 (2026-12-01)
- Guide and skill-up planner: hovering a step now says whether you know the recipe, and if you don't, where to get it (for example "Sold by 1 vendor for your side, 2g: Lorelae Wintersong, Moonglade").

## v0.11.4 (2026-12-01)
- Recipe tooltips: "Learnable at Enchanting 285   You 267" in one line, instead of a separate "Learnable later by" line with your skill repeated under it.

## v0.11.3 (2026-11-29)
- Ctrl+click a recipe in the skill-up planner, the guide window, the recipe browser or the crafting queue to try on what it makes in the dressing room. Shift+click puts its link in chat, now in the planner and guide window too.

## v0.11.2 (2026-11-29)
- Skill-up planner: hovering a step now says what the craft does, like "Permanently enchant gloves to increase Agility by 5." or what the item it makes does when used, so you can tell at a glance which one you want.
- Recipe and price data refreshed: the planner's routes match the website's again.

## v0.11.1 (2026-11-27)
- Characters list: bag counts are up to date again, and old bank counts are no longer shown as if they were current.
- The recipe browser's "can make now" counts what is in your bags right now.

## v0.11.0 (2026-11-27)
- Skill-up planner: routes are more reliable. Orange recipes come first because they always give a point, then yellow ones. A green recipe is only used when nothing orange or yellow exists at that skill, and the step says so.
- Skill-up planner: the cheapest route now counts what a craft gets back for sure: its vendor price, or its auction price for potions, bolts, bars and other goods that sell every day. When two recipes cost about the same, the one whose product is worth more wins. The planner shows what the crafts get back.
- A recipe taught by a pattern is planned from the skill the pattern asks for, so no step sends you to a pattern you can't learn yet.
- Recipe data refreshed.

## v0.10.0 (2026-11-27)
- New: a "Skill-up plan" button under your profession window, beside Craft next. A click opens the skill-up planner for that profession, or your route's guide when you have one; right-click always opens the planner. Turn it off in /ecraft > Profession window.
- The first time you open a profession window, a one-time tip in chat says how /ecraft plan finds the cheapest way to level it.

## v0.9.3 (2026-11-26)
- Windows: whichever window you click comes to the front. Click the auction house (or bags, spellbook...) and it shows over this window; click this window to bring it back.

## v0.9.2 (2026-11-26)
- A recipe whose learn skill is only an estimate now reads like "learn at ~30 or 85" when the data gives two figures.
- Skill-up planner: shopping list rows without a Map, Buy or Make instead button use the whole row for their details, so fewer lines are cut off. Hover a row to read a cut-off line in full.
- Settings search: the sidebar lights the page of the top result while you search.

## v0.9.1 (2026-11-26)
- Crafting queue: the window opens wider, so each recipe's status, profit and stock line is no longer cut off. "makes 5" only shows when a craft makes more than one.

## v0.9.0 (2026-11-25)
- New: one crafting queue. The Crafting list is now the crafting queue, and EverlookDB Auctions' Crafting profit uses the same queue: queue a recipe there with a click and it shows up here, and the other way round.
- Queue from anywhere: "Add to queue" in the recipe browser, right-click a recipe in your profession window (queue 1, 5, 10 or all you can make), "Queue next steps" in the skill-up guide (this step and the next two, as many crafts as each still takes), or `/ecraft queue add <recipe> [count]`.
- Craft next: a button under your profession window says what comes next, like "Craft next: 5 Bolt of Silk Cloth". Each click crafts the first recipe in the queue that is ready (you know it and the materials are in your bags), skips the ones without materials, and ticks them off as they're made. It never crafts by itself, and waits while you're casting or in combat.
- Each recipe in the queue shows whether it's ready, needs materials, needs skill (and which of your characters knows it) or is on cooldown, and what one craft earns at the auction house.
- Keep in stock: type how many of an item to keep in a recipe's Keep box (or `/ecraft queue keep <recipe> <count>`). When you have fewer, counting your bags, bank, mail, alts and auctions, the queue refills itself.

## v0.8.0 (2026-11-24)
- With EverlookDB Auctions installed, your materials are counted in one place for both addons, and now include what waits in your mailbox and mail you sent to an alt that hasn't been picked up yet. Skill-up routes, the shopping list and the Crafting list take them off what to buy, and tooltips say "3 in the mail".
## v0.7.0 (2026-11-24)
- EverlookDB Auctions can now show recipes you don't know yet in its Crafting profit list (Easy to get, All recipes), with how to learn each one, using this addon's recipe data.

## v0.6.3 (2026-11-24)
- Recipe data refreshed: over 200 more patterns (Blacksmithing, First Aid and others) now show where they drop, as seen by players.

## v0.6.2 (2026-11-22)
- Skill-up cards: no more "+43" and fireworks after logging in; a jump the addon didn't see happen counts as one point.

## v0.6.1 (2026-11-22)
- Skill-up cards: the new skill in green, and +1 (or +N) on every card.

## v0.6.0 (2026-11-22)
- Skill-up cards: "Hurray! Tailoring 151" at the top right whenever any profession or secondary skill rises (crafting, gathering, Fishing, Cooking, First Aid, Lockpicking, Poisons). A thin bar shows how far you are toward the rank's cap; a hint says the rank to train when you hit the cap, or the next step of your route ("next: Bolt of Silk Cloth x12"). Several skill-ups at once add up on one card (+3).
- Fireworks every 25 points, at a rank's cap and at 300.
- With EverlookDB Auctions the cards sit right under its loot cards, so they never cover each other.
- `/ecraft skillcards on | off | move | reset | test`, and a new "Skill-up cards" settings page: fireworks, an optional soft sound (off), and weapon and defense skills too (off).

## v0.5.0 (2026-11-22)
- Skill-up planner: one shopping list for the whole route. Every material and pattern with have / need on your characters, what the rest costs and where to get it (auction house, the nearest vendor, or make it yourself). It ticks off as you buy.
- "Send to auction house" puts what's left on a shopping list in EverlookDB Auctions, or Auctionator if you use that. The Crafting list can send to Auctionator now too.
- Plan from any skill: "From skill" starts at your skill now, or wherever you set it.
- The safety margin is smarter: enough crafts to reach your target 9 times out of 10 for the whole route, so you buy less. Steps read "~140 crafts, buy for 155 to be safe".
- Buy it or make it: click a material you'd craft (a bolt, a bar) to buy it ready-made instead, with both prices shown.
- New setting "Buy everything for the route": what you already have isn't planned in.
- When the auction house sells a vendor good for less, the cheaper price is used. Merchants with only a few in stock are never counted on.
- Patterns from reputation vendors are used once you have the standing.
- The guide shows the recipes to learn (with a Map button to the trainer or vendor), tools to make or buy, rank books and quests, the level a rank needs, and a Buy button at an open merchant.
- The planner shows how old the auction prices are.

## v0.4.0 (2026-11-22)
- More Merchant's Favor recipes now show where to buy them and are used in the leveling routes.
- EverlookDB Auctions' Crafting profit page can now include the recipes your alts know.

## v0.3.0 (2026-11-22)
- The whole Merchant's Favor list now also shows inside EverlookDB Auctions' main window, on its Merchant's Favor page.
- EverlookDB Auctions' new Merchant's Favor page shows your three best Waylaid Crates and opens the full window.
- Tooltips have a tidier look shared by every EverlookDB addon: recipes in their skill colour, your characters in class colours.
- New setting "Solid tooltip background" (on by default, Tooltips page).

## v0.2.1 (2026-11-21)
- Works again after today's WoW Forever client update: your characters, alts' materials and saved trainer and merchant prices are found again.

## v0.2.0 (2026-11-21)
- The CraftColors addon is now part of EverlookDB Crafting: recipe names in their skill-up colour, your chance of a skill-up and how many you can make. Your CraftColors settings carry over.
- Merchant's Favor (`/ecraft favor`): every Waylaid Crate ranked by gold per Favor at today's prices, with filters, a Map button to the turn-in NPC and a shopping list for EverlookDB Auctions.
- Materials on characters of the other faction or another realm no longer count as yours (mail can't reach them).
- Crafting list: "Send missing to Auctions" no longer fails while item names are loading.
- Smaller fixes: the merchant buy bar, bank sorting, chat links, cut-off labels and page icons.

## v0.1.1 (2026-11-20)
- The addon has its own icon in the addon list.

## v0.1.0 (2026-11-20)
- New addon. `/ecraft` (also `/eprof`) opens the window with a search box that finds any setting.
- Skill-up planner: the cheapest route to your target at today's prices, only through recipes you can reliably learn.
- Skill-up guide: a small movable checklist with a live skill bar and what to buy and make next.
- Crafting list (`/ecraft list`): plan crafts across your characters and send missing materials to EverlookDB Auctions.
- Recipe browser (`/ecraft recipes`): every recipe, where its reagents come from and how to learn it.
- Item tooltips, guild crafters, a "Buy what the route needs" bar at merchants, and recipe tools added to the route.
- Prices from EverlookDB Auctions or Auctionator; trainer fees and merchant prices you see are remembered.
