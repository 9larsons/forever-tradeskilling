# Forever Tradeskilling (FTS)

A World of Warcraft: Forever add-on. Puts a panel next to the profession window that lists **every recipe of the
profession, known or not**, with:

- **Source** for recipes you don't have: Trainer, Vendor, Drop, World Drop, Quest (and the vendor/zone the game names)
- **Mats** cost (cheapest of Auctionator's AH price and the vendor price, per reagent)
- **Profit** per craft: the result's worth (AH price after the 5% cut, or vendor price, whichever is better) minus mats
- **Sort** by profit, recipe, source or mats cost (click the column headers)
- **Filter**: All / Known / Unknown, minimum profit (`50s`, `1g20s`, `2` = 2 gold), "Priced" (hide recipes with a missing price), name search

Click a known recipe and it is selected in Blizzard's list. Click an unknown one and Blizzard's own detail pane shows
it greyed out (with its "unlearned recipe" source button), and the FTS details box shows the source text, each
reagent's price and the profit maths. Shift-click links the recipe in chat.

Prices come from [Auctionator](https://www.curseforge.com/wow/addons/auctionator) (optional but you want it: scan
the AH with it to fill prices). Without Auctionator, FTS uses vendor prices only.

## How it gets the data

No scraped database. On Forever the client already knows every recipe of your profession, unlearned ones included:
`C_TradeSkillUI.GetAllRecipeIDs()` returns them, `GetRecipeSchematic()` gives their reagents and result,
`GetRecipeSourceText()` gives where they come from. Blizzard's Forever UI (`Camelot` game type) forces
`SetShowUnlearned(false)` so you never see them. FTS reads them and shows them.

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

- Recipe sources are whatever text the game gives. If Forever's client returns none for some recipes, they show as `?`.
  A fallback source database (e.g. built from AllTheThings' MIT-licensed Forever data) is the planned fix.
- No skill-level column for unknown recipes yet (the game's recipe info doesn't carry it directly).
- Enchants that make no item have a cost but no profit.
