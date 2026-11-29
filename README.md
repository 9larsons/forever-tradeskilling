# Forever Tradeskilling (FTS)

A World of Warcraft: Forever add-on. Replaces the recipe list inside the profession window (same size, no extra
panel) with a list of **every recipe of the profession, known or not**, with:

- **Source** for recipes you don't have: Trainer, Vendor, Quest, Dungeon, Drop, World Drop, with NPCs, zones and faction
- **Recipe item AH price** (`$` in the list): what the recipe itself costs on the auction house
- **Mats** cost (cheapest of Auctionator's AH price and the vendor price, per reagent)
- **Profit** per craft: the result's worth (AH price after the 5% cut, or vendor price, whichever is better) minus mats
- **Sort** by profit, recipe or source (click the column headers); mats cost is in the tooltip and sheet
- **Filter**: All / Known / Unknown, minimum profit (`50s`, `1g20s`, `2` = 2 gold), "Priced" (hide recipes with a missing price), "Recipe on AH", name search

Click a known recipe and Blizzard's recipe pane shows it as usual. Click an unknown one and an FTS sheet covers that
pane: where to learn it, the recipe item and its AH price, each reagent's price, the profit, how many crafts pay the
recipe back, and "Search AH" buttons (Auctionator, AH open). Shift-click links. Switch back to Blizzard's list with
the `<` button; bring FTS back from Blizzard's Filter menu ("Forever Tradeskilling list") or `/fts`.

Prices come from [Auctionator](https://www.curseforge.com/wow/addons/auctionator) (optional but you want it: scan
the AH with it to fill prices). Without Auctionator, FTS uses vendor prices only.

## How it gets the data

Recipes, reagents and results come from the client: on Forever it already knows every recipe of your profession,
unlearned ones included (`C_TradeSkillUI.GetAllRecipeIDs()`, `GetRecipeSchematic()`). Blizzard's Forever UI just
forces `SetShowUnlearned(false)`.

Where recipes come from does not: `GetRecipeSourceText()` returns nothing on Forever. `SourceDB.lua` fills that in.
It is generated from [AllTheThings](https://github.com/ATTWoWAddon/AllTheThings)' Forever data (MIT) by
`tools/gen_sources.py`, which parses ATT's data files as text (it never runs them). Refresh it with:

```sh
tools/fetch_att.sh
```

Only Auctionator's public `Auctionator.API.v1` is used.

## Install

```sh
tools/link.sh            # symlinks ForeverTradeskilling/ into _forever_/Interface/AddOns
```

Then `/reload` (or restart the game) and open a profession.

## Commands

- `/fts`: show/hide the panel
- `/fts dump`: print what the client returns for the open profession (recipe counts, learned/unlearned, source text samples). Use this first if something looks empty.
- `/fts reset`: default settings
- `/fts debug`: print errors from event handlers

## Development

```sh
luajit tests/smoke.lua   # loads the add-on against a stubbed client and checks scan, pricing, filters, sorting
```

LuaJIT is Lua 5.1 compatible, like the game (`brew install luajit`). The stubs prove the Lua runs; they can't prove
the real client answers the same way. `/fts dump` in game is the real check.

## Known gaps

- Recipes AllTheThings doesn't know show `?` as their source.
- NPC names come from the client's cache; an NPC you have never seen may show as `NPC #id` until it is cached.
- Enchants that make no item have a cost but no profit.
