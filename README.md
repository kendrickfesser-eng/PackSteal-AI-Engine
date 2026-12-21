# PackSteal AI Engine — Steal an Anime Pack (Roblox Luau)

Autonomous observe → analyze → decide → execute → evaluate → improve engine for
*Steal an Anime Pack*. The engine itself is UI-free; an optional cosmetic hub
window (`HubUI`) is included and shown by the client entry point — it is
presentation only and the AI modules never depend on it.

## File placement (Rojo) / manual Studio layout

```
ReplicatedStorage
└─ PackAI                (Folder)
   ├─ (init.lua becomes the PackAI ModuleScript)
   ├─ AIController       (ModuleScript)
   ├─ AcquisitionController
   ├─ CarryingController
   ├─ Config
   ├─ DecisionEngine
   ├─ DeliveryController
   ├─ HubUI              (ModuleScript — cosmetic PRESETS-style window)
   ├─ LearningMemory
   ├─ NavigationController
   ├─ ObservationEngine
   ├─ PackDetector
   ├─ BaseFinder         (own-plot detection — never another player's base)
   ├─ Mover              (fast travel: verified hops, ground snap, fallback)
   ├─ DeepScan           (find content the engine does not handle yet)
   ├─ PerformanceEvaluator
   ├─ PursuitMonitor
   ├─ RecoveryManager
   ├─ RoutePlanner
   └─ TraversalAnalyzer
ServerScriptService
└─ PackAIDevServer       (Script — dev harness, DELETE when wiring into the real game)
StarterPlayer/StarterPlayerScripts
└─ PackAIClient          (LocalScript — engine entry point)
```

### Rojo
`rojo serve` + sync with `default.project.json` (init.lua maps to the `PackAI`
ModuleScript automatically).

### Manual
Create the tree above and paste each `.lua` file's body into the matching
ModuleScript (drop the first `--!strict` line if your Studio version errors on
it — the rest runs fine without).

## Dependency map (what the engine verifies before use)

| System | Verified by | Module |
|---|---|---|
| Pack instances | CollectionService tags **or** `PackId` attribute + `ProximityPrompt` | PackDetector |
| Steal interaction | `StealPrompt` (ActionText/ObjectText contains steal) → executor prompt fire or `InputHoldBegin/End` | AcquisitionController |
| Carrying state | server attribute (`Stealing`/`Carrying`/…) **or** `CarryState` RemoteFunction **or** `FX.PackGrab` event — visual tools never count | CarryingController |
| Movement | `Mover`: verified CFrame hops (rate limited), ground snap, walk fallback, sidestep, teleport for long haul, fall recovery | Mover + TraversalAnalyzer |
| Map geometry | stage/plot/safe-zone instances with real BaseParts (anchors validated, not name-guessed) | RoutePlanner |
| Pursuit | real Player characters or tagged/attributed enemy models with HumanoidRootPart; only when moving toward you | PursuitMonitor |
| Base & slots | **positive ownership evidence only** (`OwnerId`/`HatcheryOwner`/values/text/own packs/RespawnLocation/first spawn); otherwise the spawn point, never a guessed plot | BaseFinder |
| Placement | `Packs.PlaceOwned` / `PackAI.PlacePack` — carry-state clear **or** a pack appearing on the pad, else failure | DeliveryController |
| Unknown content | whole-map walk + remote/tag inventory, signatures the engine does not handle are reported as NEW | DeepScan |

## v4 changes (fast steal + own base + luck targeting + deep scan)

* **Fixed the reason the AI never reached the pack**: `PursuitMonitor.segmentDanger`
  called `distanceToSegment`, which was declared later as a `local`, so every
  route plan threw and `Nav.navigate` returned false. It is now defined before
  first use.
* **`Mover`** replaces walk-only navigation: frame-paced verified hops
  (`HopStep` 150, `HopStudsPerSecond` 900), ground snap via raycast, walk-speed
  fallback when a hop is blocked, sidestep around geometry, verified teleport
  only for long hauls, and fall recovery. No fixed sleeps.
* **`BaseFinder`** decides which plot is yours from positive evidence and
  refuses to guess — the engine can no longer walk into another player's base.
  If no plot is proven yours, it returns the spawn point.
* **Luck targeting**: `PackDetector` scores every pack by luck multiplier
  (instance attributes `Luck`/`LuckMultiplier`/… then `Shared.Configs.PacksConfig`),
  with rarity/mutation/weight as tie-breakers. `Steal Best Luck Pack` takes the
  highest-luck reachable pack.
* **`DeepScan`** streams every stage/plot, walks the map, and reports packs,
  interactables, pads, safe zones, CollectionService tags and every remote,
  split into used / recognised-but-unused / unknown. New signatures are listed.
* Faster everything: decision interval 0.1s, acquire verify 1.4s, delivery
  throttle 0.12s, delivery verify 2.5s, blacklist 8s.

Anything it cannot verify is marked unavailable and the engine routes around
it. Remote names are probed live in `Config.probe()` — nothing is invented.

## Setup

1. **Dev environment (Studio):** keep `PackAIDevServer`. Press Play. The harness
   builds 8 packs, a safe zone, your plot with 4 pads, the remotes, and
   simulates carry rules. `PackAIClient` starts the engine automatically.
2. **Real game:** delete `PackAIDevServer`. `Config.probe()` re-scans the real
   `ReplicatedStorage.Remotes` tree; verify `AI.status()` shows which remotes
   were found. If a remote the engine needs is absent, that path reports
   `missing/failed` in status instead of erroring.

## Configuration

Edit `src/ReplicatedStorage/PackAI/Config.lua` → `TUNABLES`, or call
`PackAI.Config.apply({ DecisionInterval = 0.2, PursuitPanicDistance = 30 })`.
Key knobs: decision/observation intervals, stuck windows, route-recalc and
acquisition/recovery limits, pursuit distances, learning persistence.

## Learning memory

`LearningMemory` records route/pack/method outcomes, computes shrunk
reliability estimates (1 attempt = 0.5 confidence; 5 attempts = full), and
feeds `RoutePlanner`/`DecisionEngine`. Persisted as JSON via writefile when the
environment allows (`PersistLearning = true`); corrupt saves are discarded on
load. Reset with `PackAI.AI:resetLearning()` after a game update.

## Test procedures (each with expected result)

Run from the command bar:
`require(game.ReplicatedStorage.PackAI).AI:start()` then observe `AI.status()`.

| # | Scenario | Expected result |
|---|---|---|
| 1 | No packs (delete all) | state stays `SEARCHING`, decision `idle/no_viable_packs`, no remotes fired |
| 2 | Many packs | `acquire` picks highest-utility pack, journey task runs |
| 3 | Invalid target (kill a pack mid-approach) | `FAILED/unavailable`, target blacklisted 20s, next cycle picks another |
| 4 | Steal succeeds (walk to pack, hold prompt) | `ACQUIRING → CARRYING` only after `Stealing=true`/FX event; nav to base begins |
| 5 | Steal rejected (too far) | `FAILED/not_confirmed`, rejection counted, pack blacklisted |
| 6 | Respawn mid-attempt | Recovery `no_character` waits for respawn, resets carry/nav, engine resumes |
| 7 | Carry ends unexpectedly mid-return | `carry_lost` acknowledged, objective void, clean reset |
| 8 | Pursuit starts (simulator walks at you) | threat > 0, route scoring avoids pursuer, wide detour candidate appears |
| 9 | Safe zone reached | `SAFE_ZONE_CHECK` logs zone status honestly (never fakes success) |
| 10 | No free slot (occupy all pads) | `delivery failed/server_rejected` → drop at base, no fake success |
| 11 | Placement succeeds | `COMPLETED`, delivery recorded, carry cleared, new cycle starts |
| 12 | Placement fails (server reject) | `FAILED`, memory records failure, no state reset lie |
| 13 | Nav route blocked (add wall part) | stuck detected ~2.5s → re-plan alternative → resumes progress |
| 14 | New cycle after completion | `SEARCHING` again, `cycles` incremented |

Metrics: `PackAI.AI:status()` prints delivery rate, route reliability, degrading
routes. Success means: deliveries increase, failed routes lose priority,
learned reliability correlates with real outcomes.

## Known limitations

- Remote *payload shapes* of the real game (e.g. `PlaceOwned` args) are
  invoked defensively and interpreted loosely; if the real game's placement
  contract differs, adjust `DeliveryController.deliver()` args — it is the one
  integration point marked clearly in code.
- Safe-zone entry is a geometric check on a real `SafeZone` part; if the real
  game protects via server state instead, add that check in
  `AIController` step 5 (marked `SAFE_ZONE_CHECK`).
- Executor-only helpers (`fireproximityprompt`, `writefile`) are optional;
  without them the engine falls back to `InputHoldBegin/End` and session-only
  memory.
- Enemy AI is detected via real instances/tags only; a game update that removes
  those markers simply means no enemy threat data (feature flagged off).

## VPZ HUB — mobile game scanner (executor script)

`ScriptHub.lua` is a self-contained, mobile-friendly scanner hub — one modern
window (logo tile, auto-laid tab pills, gradient divider, pill bubble when
minimized) with tabs SCANNER · BYPASS · SEND plus one tab per game we support.
Run it from an executor:

`loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/ScriptHub.lua"))()`

* **Game tabs** — each game tab appears only in the game it is built for and is
  hidden everywhere else: TFS (the TFS game: `ReplicatedStorage.TFS`,
  `Workspace.TFSLocal` / `TFSPets` or a `TFSHud` screen) and PACK (the anime
  pack game: `Workspace.Game.Packs` or `Remotes.Packs` + `Workspace.Plots`).
  On first open the tab downloads its hub script from this repo and mounts it
  inside the same window — no second window. If download or compile fails the
  tab shows the error and retries on the next tap; the scanner's tables sit
  untouched while a game tab is open. Adding another game = one entry in the
  tab table (label, file, host key, detect).

* **Remotes** — walks the whole DataModel and sweeps `getinstances()` in memory,
  listing every RemoteEvent, RemoteFunction, UnreliableRemoteEvent, BindableEvent
  and BindableFunction (path, parent class, client listener count, OUTSIDE / HOT badges).
* **Bypass probe** — executor API (hookmetamethod, sethiddenproperty, setthreadidentity,
  firesignal, fireproximityprompt, fireclickdetector, firetouchinterest, getconnections,
  getinstances, …), the game metatable (writable or readonly), client listeners per
  remote, proximity prompts / click detectors / touch transmitters, hot remote names
  (give / kick / admin / shop …) and scripts named like checks.
* **Filters** — REMOTES · HOT (name-matched, outside the tree, or with client
  listeners) · BYPASS (every finding with an on / off / info dot).
* **Live console** — the bottom panel streams timestamped scan steps
  (`HH:MM:SS  …`) with a live clock and LIVE / IDLE dot; RESCAN re-runs the scan.
* **COPY** — copies the full text report (stats, bypass list, remotes, interactions,
  check scripts, hot remotes) to the clipboard to paste back for analysis.
* **Fire a remote** — tap a remote card to open the sheet: type arguments (comma
  separated Lua values) and press FIRE (FireServer) or INVOKE (InvokeServer); the
  reply or the error shows on the sheet and arguments are remembered per remote.
* **Live spy** — the SPY button in the console header hooks `__namecall`
  (hookmetamethod); every FireServer / InvokeServer / Fire / Invoke call streams
  into the console and bumps a `callN` counter on the card. Tap SPY again to unhook.
* **New remotes** — `game.DescendantAdded` catches remotes created after the scan
  and adds them with a NEW badge, no RESCAN needed (badges: NEW / SAVED / OUT / HOT
  / ×listeners / callN).
* **Copy one path** — hold a remote card (0.45s) to copy just its path, with a
  short COPIED flash on the card.
* **Saved scan** — each scan is written to `vpz_last_scan.txt`; on the next launch
  a SAVED SCAN card offers to reload it (rows marked SAVED; firing needs RESCAN).
* **BYPASS tab** — third tab: 45 plain-word detectors — the 15 bypass checks
  (script source, arg templates, fire-only remotes, client stats, bypass score,
  admin UIs, admin tools, attributes, cash values, nil objects, namecall hooks,
  cold remotes, unreliable remotes, safe zones, key strings) plus 30 mechanic
  finders (leaderstats, shop UI, gamepasses, trade, rebirth, pets, gacha,
  quests, collectibles, portals, stages, doors, NPCs, enemies, combat, effects,
  healing, movement modifiers, vehicles, time cycle, events, daily, UI buttons,
  upgrades, loot, crafting, auto, level/XP, network, verbs). An intro explains
  the dots and how they read; every card has its COPY and COPY ALL packs the
  whole bypass report.
* **SEND tab** — second tab for what to send the AI, best first: 1 FIRST
  (summary), 2 OP (top targets), 3 BEST (bypass detectors), 4-5 HIGH (bypass,
  remotes), 6 GOOD (checks + hot), 7-8 OK (interactions, diff) — tickable,
  each with a one-line reason, a preview and its own COPY; COPY SELECTED packs
  every ticked section into one send pack.
* **Webhook SEND** — a webhook URL box in the SEND tab posts the ticked send
  pack with the executor `request()` (Discord URLs are sent as JSON content);
  the HTTP code / status shows next to it and the URL is saved to
  `vpz_webhook.txt` so it survives a rejoin.
* **Watch mode** — the WATCH button in the console header re-checks remotes,
  prompts, click detectors and check scripts every 4s and only adds / logs what
  is new; tap again to stop and see how many it found.
* **Diff** — a new scan is compared with the saved scan on disk: remotes that
  appeared, vanished and listener-count changes become the copyable DIFF section.
* **Mobile** — the window scales to the viewport, touch-drag on the top bar,
  big buttons, and a rounded VPZ HUB pill bubble brings the window back after
  minimize (× closes, RightControl toggles).

Console: `_G.VPZ.show() / hide() / toggle() / rescan() / copy() / report()`.


## TFS HUB — automation + remote / UI / data tools (executor script)

`TFSHub.lua` is a self-contained, mobile-friendly hub built from the
VPZ BYPASS scan of the TFS game (Trade, TradeEvent, Shop, Purchase, Gift,
ThrowGift, CommunityGift, Admin, Cook, CookEvent, CookMove, CarryPlace,
Climb, Debug, Feedback, GetData + TFSHud / TFSOverlay). It runs as the TFS
game tab of `ScriptHub.lua` (loaded automatically, `getgenv().TFS_HOST`),
and on its own:

`loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/TFSHub.lua"))()`

* **LOAD sub-tab** — loads the scripts we built (TFS HUB, VPZ HUB, ANIME PACK
  HUB, MOVEMENT SCANNER, OVERFLOW.CX) or any raw script URL in one tap.

* **AUTO tab** — seven toggles, each with its own interval (− / +) and live
  status: auto pick prompts (pick / huge / colossal / large / big / free /
  open in reach, `fireproximityprompt` → hold fallback), auto claim
  (claim / collect buttons), auto accept trades (accept / confirm buttons),
  auto cook (invokes Cook or fires CookEvent with the saved arguments),
  CookMove spam (unreliable remote, fast loop), auto HUD buttons (presses the
  buttons you mark AUTO in the UI tab, or the HUD Auto button), auto tools
  (equips and activates backpack tools). STOP ALL turns every toggle off.
* **REMOTES tab** — every remote under `ReplicatedStorage.TFS.Remotes`
  (falls back to all ReplicatedStorage remotes when the folder is absent)
  with FUNC / REMOTE / SPAM tags and SPAM · FIRE-ONLY · HOT badges. Tap a
  card for the fire sheet: comma-separated Lua arguments, FIRE / INVOKE,
  ×10 burst, CLEAR, the reply or error; arguments are remembered per remote
  and saved to `tfs_hub_args.txt`. Hold a card (0.45s) to copy its path.
* **UI tab** — every TextButton / ImageButton in PlayerGui, searchable and
  grouped by screen (TFSHud, TFSOverlay …). Tap to press it (firesignal →
  getconnections direct call), hold to mark it AUTO for the HUD auto toggle.
* **DATA tab** — live ping, streaming, camera and part count; the day cycle
  (watching ClockTime for a change); bypass clues (namecall hook probe,
  fire-only count, unreliable remotes, leaderstats, cash-like value objects);
  player health / WalkSpeed / JumpPower / attributes; GET DATA invokes the
  GetData remote and shows + copies the reply.
* **Mobile** — window scales to the viewport, touch-drag on the top bar,
  big buttons, a TFS bubble brings the window back after minimize (× closes,
  RightControl toggles).

Console: `_G.TFS.show() / hide() / toggle() / rescan() / report() / destroy()`.


## PACK HUB — anime pack game tab (executor script)

`PackHub.lua` is the PACK game tab of `ScriptHub.lua` (shown only in the
anime pack game — `Workspace.Game.Packs` or `Remotes.Packs` + `Workspace.Plots`)
and runs on its own too:

`loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/PackHub.lua"))()`

Built from the scan + PackAI engine knowledge: `Workspace.Game.Packs.Stage1..10`
(SpawnedPacks, Enemy, Hitbox), `Workspace.Plots.<n>.PlotModel` (SpawnPoint,
PlacedPacks, Treadmil, Chest, Giftbox, HatcheryModel), `ReplicatedStorage.Remotes.*`
(Packs.PlaceOwned / Merge / EquipBest, Trade, Daily.Claim, FreeGift.Claim,
Offline.Claim, Index.ClaimReward, Economy.SellHeld, Treadmill.AutoTap /
Upgrade / Boost, Rebirth.Request, Summon.Roll, …), leaderstats Cash · Speed ·
Money/s (StringValue) and the prompts (pack / steal / open / treadmill / …).

* **STEAL sub-tab** — green/gray toggle switches: Auto steal · best luck
  (stream every zone → scan → prefers packs with a steal prompt → travel →
  steal prompt with fire + hold retries → carry confirm by attribute, pack
  removal or PackId on the character → travel home → place with
  `Packs.PlaceOwned` / PlacePack / Place / PlaceUnit / Deliver `{ Position,
  PackId }` or a place prompt; no base found = steal still counts), Auto sell
  (SellHeld → SellInventory fallback), Auto claim (Daily, FreeGift, Offline,
  Index — 30s), Treadmill autotap (0.4s), Equip best (Packs.EquipBest after
  placing), Auto rebirth (60s), **Anti-AFK** (built in: Space key via
  VirtualInputManager every 45s, VirtualUser / keypress fallback), **Auto
  load** (saved toggles restore on join, queue_on_teleport runs the scanner
  again after a teleport) and **Auto equip best** (smart-scans the open
  inventory grid, ranks by rarity words + boost values, presses the best item
  then its Equip button). Buttons: STEAL BEST NOW, STOP, EQUIP BEST INV,
  CLAIM NOW. Failed targets are blacklisted for 8s and every attempt is
  recorded in the steal history.
* **WAVE sub-tab** — live dungeon dashboard: WAVE and the live wave text
  (boss incoming / skipped), WAVES DONE, DUNGEONS DONE (rewards panel seen),
  PITY (X/180 parsed from the HUD), HITS (combo damage changes), DROPS and
  RAREST DROP (from the Rewards UI), UNITS / ENEMIES, ZONE (overworld /
  lobby / dungeon), ANTI-AFK and EQUIP BEST — plus COPY.
* **PACKS sub-tab** — SCAN streams all zones (`RequestStreamAroundAsync`) and
  ranks packs by luck score (attribute → `PacksConfig` → rarity/mutations),
  best luck marked BEST; tap a row to steal that pack once.
* **MOVE sub-tab** — verified CFrame hops with an adaptive pace (snap-back
  detection lowers the pace, clean hops raise it), rate budget, blocked-hop
  sidestep then walk fallback at the game's own WalkSpeed; TEST runs the
  snap-back speed ladder (MovementScanner verdicts OK / SNAP / PARTIAL / FAIL
  per hop size) and sets the fastest safe step. Nothing writes WalkSpeed.
* **REMOTES sub-tab** — every remote under ReplicatedStorage.Remotes,
  searchable, CORE / SPAM / NO LISTENER badges, fire sheet with saved
  arguments (`pack_hub_args.txt`), ×10 burst, hold to copy the path.
* **UI sub-tab** — PlayerGui buttons, searchable; tap to press, hold to copy.
* **DASH sub-tab** — live dashboard of everything it is doing (state, task,
  target, packs, base, carry, move, snap-backs, snap test, network, claims,
  HISTORY — ok/FAIL steal history with the last attempt, DUNGEON wave/done/
  zone, DROPS + rarest, ANTI-AFK ticks + equip state, last error), an ISSUES
  block that says in plain words what is wrong, and COPY (also the COPY
  DASHBOARD REPORT card) for sending the report back; the copied report now
  includes steal history, drops, dungeon stats, anti-AFK and equip lines.
* **Auto load** — the scanner opens the game tab for the current game by
  itself on start; with Auto load on, PackHub restores the saved toggles from
  `pack_hub_flags.txt`, saves them on every switch, and queues the scanner
  loader with `queue_on_teleport` so it comes back after a teleport/rejoin.

Console: `_G.PACK.show() / hide() / toggle() / steal() / scan() / report() / destroy()`
(standalone run only; the hosted tab is stopped with the hub).
