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

## Slate — standalone script hub GUI (executor script)

`ScriptHub.lua` is a self-contained, minimal script hub window — no Rayfield,
no PackAI dependency. Run it from an executor:

`loadstring(game:HttpGet("https://raw.githubusercontent.com/kendrickfesser-eng/PackSteal-AI-Engine/main/ScriptHub.lua"))()`

* **Catalog** — edit the `CATALOG` table near the top of the file: `run = function() ... end`
  for built-in code, `url = "https://..."` or `source = "..."` for remote scripts.
  Ten built-in scripts ship (Fullbright, Clear Fog, Day / Night, Infinite Jump,
  Speed Boost, Anti-AFK, Reset Character, Rejoin, Server Hop, Copy Server Info).
* **Search + categories** — the sidebar has All, Favorites, Recent and one entry per
  category used in the catalog; the search box filters name, description, category and tags.
* **Run + status** — every script row has Run, Auto and a favorite star; the row shows
  running / done (with time) / failed, and the status bar and toasts mirror it.
* **Key gate** — default key `SLATE`; change `CONFIG.Key.Keys` (or `CONFIG.Key.Validate`)
  before sharing. The unlock is remembered when the executor allows `writefile`.
* **Settings** — dark / light theme, window size, toggle keybind (default `RightControl`),
  Auto-load on inject (runs the scripts marked Auto when the hub loads).
* **Console** — `_G.ScriptHub.show() / hide() / toggle() / destroy() / run("id")`.

Config is saved to `slate_hub.lua` via `writefile`; without it, settings are session-only
and the Settings footer says so.
