# Forever Tradeskilling (FTS)

A World of Warcraft: Forever add-on. Replaces the recipe list inside the profession window (same size, no extra
panel) with a list of **every recipe of the profession, known or not**, with:

- **Source** for recipes you don't have: Trainer, Vendor, Favor, Quest, Dungeon, Drop, World Drop, with NPCs, zones,
  faction, vendor coordinates, and the reputation it needs next to yours
- **Merchant's Favor**: what a Favor recipe costs, how much you have, and the three cheapest Waylaid Crates to fill at
  current prices. Hovering a crate lists every bundle it takes, cheapest first, the crate's own AH price and the cost
  per Favor. `/fts crates` ranks them all
- **Recipe item AH price** (`$` in the list): what the recipe itself costs on the auction house
- **Mats** cost, per reagent: the vendor price when merchants sell it, Auctionator's AH price otherwise (hover a recipe
  for the breakdown)
- **Profit** per craft: the result's worth (AH price after the 5% cut, or vendor price, whichever is better) minus mats
- **%**: that profit as a share of the mats. 10s on 10g of mats is 1%, orange under 10%
- **Sort** by profit, %, recipe or source (click the column headers); mats cost is in the tooltip and sheet
- **Filter**: All / Unknown / Can learn (a trainer, vendor or quest has it for your skill, faction and reputation) / Known, minimum profit (`50s`, `1g20s`, `2` = 2 gold, `10%` of the mats, or both: `50s 10%`), "Priced" (hide recipes with a missing price), "Recipe on AH", search by name or source (`favor`, `trainer`, `quest`...)

Click a known recipe and Blizzard's recipe pane shows it as usual. Click an unknown one and an FTS sheet covers that
pane: where to learn it, the recipe item and its AH price, each reagent's price, the profit, how many crafts pay the
recipe back, and "Search AH" buttons (Auctionator, AH open). Shift-click links. Switch back to Blizzard's list with
the `<` button; bring FTS back from Blizzard's Filter menu ("Forever Tradeskilling list") or `/fts`.

## Fish

`/fts fish` (or the **Fish** button under the list; it also opens by itself when you open Fishing) lists every raw
fish on Forever with what it sells for (AH after the cut, or vendor), its best zone and its **share of catches**
there, coloured common (15%+), uncommon (5-15%) or rare (under 5%). "Hide rare" and "This zone" narrow it to easy,
local catches; sort by price, share or name. Hover a fish for every zone's share, pools and day/night notes.

Shares come from Wowhead's Forever catch counts (`tools/data/wowhead_fish.txt`): a fish's count in a zone divided by
all fish counted there. `/fts catches` counts your own catches per zone (off by default); after 30 in a zone, your
numbers replace Wowhead's there. Five fish have no Wowhead counts yet and show their zones (from AllTheThings) without a share.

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

Vendor prices come from Auctionator once you have visited a merchant (your reputation discount included). Until then
`VendorDB.lua` has the standard price: `tools/gen_vendor.py` builds it from the client's item table
([wago.tools](https://wago.tools) CSV) for the reagents Wowhead lists as sold by vendors (`tools/data/vendor_items.txt`).

`FavorDB.lua` has the bundles each Waylaid Crate takes. `tools/gen_favor.py` builds it from the client's spell tables
(wago.tools) and ATT. The Favor a crate earns isn't in the client: those numbers are from player guides, and the Artisan
ones (shown with `?`) are unconfirmed.

Only Auctionator's public `Auctionator.API.v1` is used.

## Install

```sh
tools/link.sh            # symlinks ForeverTradeskilling/ into _forever_/Interface/AddOns
```

Then `/reload` (or restart the game) and open a profession.

## Commands

- `/fts`: show/hide the panel
- `/fts fish`: show/hide the fish list
- `/fts crates`: print the Waylaid Crates your level can use, cheapest Favor first (fill plus the crate, unless you have it)
- `/fts catches`: count your own fishing catches, on/off (off by default; FTS ignores loot unless it is on)
- `/fts dump`: print what the client returns for the open profession (recipe counts, learned/unlearned, source text samples). Use this first if something looks empty.
- `/fts reset`: default settings
- `/fts debug`: print errors from event handlers

## Development

```sh
luajit tests/smoke.lua   # loads the add-on against a stubbed client and checks scan, pricing, filters, sorting
luajit tests/idle.lua    # checks the add-on stays quiet while its window is closed, and while you loot and fish
```

LuaJIT is Lua 5.1 compatible, like the game (`brew install luajit`). The stubs prove the Lua runs; they can't prove
the real client answers the same way. `/fts dump` in game is the real check.

## Known gaps

- Some vendor-sold reagents may have limited stock or be missing from `VendorDB.lua`; Winter Veil ones are left out.
  Visiting the merchant with Auctionator fills in any that are missing.
- Guides disagree on whether Favor recipes need reputation. FTS shows what AllTheThings lists; the vendor has the last word.
- Recipes AllTheThings doesn't know show `?` as their source.
- NPC names come from the client's cache; an NPC you have never seen may show as `NPC #id` until it is cached.
- Enchants that make no item have a cost but no profit.
- Fish shares are Wowhead's recorded catches, not exact drop rates, and are relative to the other fish counted in
  that zone (junk and trunks aren't counted).

## License

MIT, see [LICENSE](LICENSE). `SourceDB.lua` and `FishDB.lua` include data derived from AllTheThings (MIT, notice in
`SourceDB.lua`); fish catch counts come from Wowhead's Forever database.
