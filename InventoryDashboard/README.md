# InventoryDashboard — Steal an Anime Pack inventory companion

A mobile-first, modular Luau dashboard that reads the player's Units from the
game's own Units screen (authorized read-only: no remotes are invoked, nothing
is written into the game).

## Run

Executor (one line):

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/InventoryDashboard/init.luau"))()
```

Console: `getgenv().InventoryDashboard.open() / hide() / toggle() / go("Units") / setSource("mock") / destroy()`

Roblox Studio: put every file below in `ReplicatedStorage/InventoryDashboard/…`
as a ModuleScript (same names, `.luau` dropped), then from a LocalScript in
`StarterPlayerScripts`:

```lua
local root = game:GetService("ReplicatedStorage").InventoryDashboard
local ctx = { Players = game:GetService("Players"), CoreGui = game:GetService("CoreGui") }
ctx.Types = require(root.Shared.Types)
ctx.Config = require(root.Shared.Config)
ctx.Theme = require(root.Shared.Theme)
ctx.Util = require(root.Shared.Util)
ctx.ErrorManager = require(root.Shared.ErrorManager)(ctx)
ctx.Provider = require(root.Data.Provider)(ctx)
ctx.Normalizer = require(root.Data.Normalizer)(ctx)
ctx.Store = require(root.State.Store)(ctx)
ctx.Income = require(root.Logic.Income)(ctx)
ctx.Ranking = require(root.Logic.Ranking)(ctx)
ctx.Duplicates = require(root.Logic.Duplicates)(ctx)
ctx.SortSearch = require(root.Logic.SortSearch)(ctx)
ctx.Mutations = require(root.Logic.Mutations)(ctx)
ctx.Diff = require(root.Logic.Diff)(ctx)
ctx.Cleaner = require(root.UI.Cleaner)(ctx)
ctx.Components = require(root.UI.Components)(ctx)
ctx.Layout = require(root.UI.Layout)(ctx)
ctx.Notifications = require(root.UI.Notifications)(ctx)
ctx.FilterSheet = require(root.UI.FilterSheet)(ctx)
ctx.PageOverview = require(root.Pages.Overview)(ctx)
ctx.PageUnits = require(root.Pages.Units)(ctx)
ctx.PagePacks = require(root.Pages.Packs)(ctx)
ctx.PageAnalytics = require(root.Pages.Analytics)(ctx)
ctx.PageIndex = require(root.Pages.IndexPage)(ctx)
ctx.PageDetails = require(root.Pages.Details)(ctx)
ctx.PageSettings = require(root.Pages.Settings)(ctx)
local app = require(root.App)(ctx).new({ Source = "gameui" })
app:start()
```

## Architecture (dependency order)

| File | Type | Depends on | Purpose |
|---|---|---|---|
| `Shared/Types.luau` | types + lists | — | CharacterRecord / Snapshot / StoreState types, rarity, mutation, grade order, sort labels |
| `Shared/Config.luau` | constants | — | 2s refresh, card sizes, page list, game terms, ignored screens |
| `Shared/Theme.luau` | colours | — | dark palette + rarity tier colours |
| `Shared/Util.luau` | pure helpers | — | number format / parse (K…Dc), text trim, validators |
| `Shared/ErrorManager.luau` | init | Util | one error sink (module, operation, message, context) + short user text |
| `Data/Provider.luau` | init | Config, Util, Types | **only reader of game data**: `readGameCards()` (game's Units cards in PlayerGui), `readHud()` (cash/income label), `readGrowingPacks()` (Workspace.Game.Packs), `readIndex()` (INDEX screen x/y), `newGameUi()`, `newMock()` (labelled mock) |
| `Data/Normalizer.luau` | init | Util, Config | validate + normalise raw records, snapshot build, snapshot diff by Id |
| `State/Store.luau` | init | Config, ErrorManager | single shared state: GetState / SetState / Update / Subscribe / Unsubscribe / Destroy |
| `Logic/Income.luau` | init | Util | income per record, totals, equipped totals, stats (best / worst by real income) |
| `Logic/Ranking.luau` | init | Income, Types | best / worst / ranked copy, rarity rank |
| `Logic/Duplicates.luau` | init | Income, Util | name groups + identity groups (same unit, different mutation/grade kept apart) |
| `Logic/SortSearch.luau` | init | Util, Income, Ranking | filter chips (rarity / mutation / grade / equipped), search, sort modes |
| `Logic/Mutations.luau` | init | Income | rarity / mutation / grade buckets with counts and income |
| `Logic/Diff.luau` | init | Normalizer | describe snapshot changes |
| `UI/Cleaner.luau` | init | — | tracks connections / instances / functions / threads per page |
| `UI/Components.luau` | init | Theme | card, label, button, pill, statCard, imageBox, skeleton, scroller |
| `UI/Layout.luau` | init | Config | `grid(width, minCardWidth, gap)` → columns + card width; window size from viewport |
| `UI/Notifications.luau` | init | Theme, Components | compact toasts at the top, never over the bottom nav |
| `UI/FilterSheet.luau` | init | Theme, Components, Types, Cleaner | bottom-sheet filter picker: Apply, Clear, Cancel |
| `Pages/Overview.luau` | init | Theme, Components, Util, Income, Ranking, Cleaner | overview stats, economy, best / worst, last changes |
| `Pages/Units.luau` | init | Theme, Components, Util, Income, Layout, Types, SortSearch, Cleaner, FilterSheet | search, sort button, filter sheet, responsive grid, skeletons, per-id card updates, empty state |
| `Pages/Packs.luau` | init | Theme, Components, Util, Cleaner | Growing Packs from Workspace.Game.Packs (no invented timers) |
| `Pages/Analytics.luau` | init | Theme, Components, Util, Income, Mutations, Duplicates, Cleaner | totals, average, median, rarity / mutation / grade breakdown, duplicates |
| `Pages/IndexPage.luau` | init | Theme, Components, Cleaner | Index progress only when the game's INDEX screen shows x / y |
| `Pages/Details.luau` | init | Theme, Components, Util, Income, Ranking, Cleaner | character inspection overlay + comparison with best |
| `Pages/Settings.luau` | init | Theme, Components, Config, Cleaner | data source (live / mock), what the game exposes, status |
| `App.luau` | init | all of the above | bootstrap, window, navigation state machine, provider sync, snapshot diff, render, cleanup |
| `init.luau` | executor entry | — | fetches modules from GitHub once, builds ctx, starts App |

Data pipeline (one direction):
Provider → Normalizer → Store → Income.stats → Diff → pages render (current page only).

## Verified game data (from the game's Units screen)

- Unit name, `Lvl N`, income `N ¥` (`¥/s`), artwork (ImageLabel), rarity/mutation
  when written on the card, equipped mark (`✓` / "Equipped").
- Cash: read from the HUD `$` label only while it is on screen.
- Growing Packs: `Workspace.Game.Packs` models with `PackId` (+ optional
  `Rarity`, `Mutation`, `Weight`, `Progress`, `TimeLeft`, `Ready` attributes).
- Index: `x / y` counter while the INDEX screen is open.

Not available from the game (shown as `N/A`, never invented): capacity, base
income, grade, mutation multiplier, pack countdowns when no attribute exists.

## Requirement checklist

| Area | Status |
|---|---|
| 1–5 terminology, navigation (Overview, Units, Packs, Analytics, Index, Settings), feature reference | done |
| 6 normalised character model + validation | done |
| 7 comparison (details vs best) | done (in `Pages/Details`) |
| 8 duplicate detection | done |
| 9 income ranking engine | done |
| 10 rarity explorer | done (Analytics page) |
| 11–12 mutation and grade intelligence | done (Analytics page) |
| 13–14 best / worst engines | done |
| 15 snapshot change detector | done |
| 16 Growing Packs page | done (depends on game's Workspace attributes) |
| 17 Units overview / equipped count | done |
| 18 Equip Best info panel | done (no simulated action) |
| 19 Index page | done (depends on game's INDEX screen) |
| 20 cash / income separation | done |
| 21–27 mobile layout, comparison, filter sheet, drawer-free nav, artwork, state, skeletons | done |
| 28 notifications | done |
| 29–30 responsive QA at 320 / 360 / 375 / 390 / 414 / 430 / tablet / desktop | **not executed** |
| Suggested module split (Shared / Data / Logic / UI / Pages / Controllers) | done as above (Controllers are inside `App.luau`) |

## Not tested

No Roblox / executor runtime is available in this chat: the Luau files were
written and reviewed but not executed in Studio or in game. The mobile widths
(320 → desktop) still need a live pass in Studio's device emulator.
