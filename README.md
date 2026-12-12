# Pixel Factory Tycoon

A complete, mobile-first Roblox tycoon/simulator built with **Rojo** and plain
Parts. Buy machines on a plot, machines drop pixelly parts, the parts roll
through upgraders to a seller, coins buy more machines, and rebirths give a
permanent coin bonus.

- No uploaded images, no meshes, no external assets.
- Place file: `PixelFactoryTycoon.rbxlx` (built by Rojo, see size below in the
  release report).
- 24 Luau scripts, all commented.
- Server authoritative. The client only asks.

---

## Play it

1. Get Rojo **7.7.1** (the pinned version):

   ```bash
   tools/get-rojo.sh          # Linux x86_64
   ./tools/rojo --version     # Rojo 7.7.1
   ```

   On macOS/Windows download the same 7.7.1 release from
   <https://github.com/rojo-rbx/rojo/releases/tag/v7.7.1> and use its binary.

2. Build the place:

   ```bash
   ./tools/rojo build default.project.json -o PixelFactoryTycoon.rbxlx
   ```

3. Open `PixelFactoryTycoon.rbxlx` in Roblox Studio and press **Play**.

### Roblox Studio settings for the full game

1. **Game Settings → Security → Enable Studio Access to API Services** (needed
   for saving, offline earnings and the leaderboard). Without it the server
   warns and runs in memory-only mode, so single-player testing still works.
2. **Game Settings → Options → Max Players** = 6 or 8. Six official pads exist;
   extra players get an overflow pad automatically.
3. Publish the place to a public experience.

---

## Project layout

```
default.project.json          Rojo project: maps src/ into the DataModel
PixelFactoryTycoon.rbxlx      Built place (do not hand edit)
tools/get-rojo.sh             Downloads pinned Rojo 7.7.1
tools/check-place.py          Verifies the built place
src/
  ReplicatedStorage/PixelFactoryTycoon/
    Config.luau               Every number: machines, plots, quests, rewards, IDs
    Util.luau                 Number formatting, retry, token-bucket rate limiter
    Remotes.luau              Remote list, created once on the server
    MachineModel.luau         Builds all 13 chunky machine models from Parts
    Client/
      App.luau                Client controller: state, remotes, build mode
      Signal.luau             Tiny event class
      Theme.luau              Pixel UI kit (panels, buttons, bars, text)
      Hud.luau                Top bar, bottom bar, 8 panels, toasts, modals
      PlotView.luau           Ghost preview, tap-to-place, selection, gamepad
      PartView.luau           Pooled part renderer + gold popups and sparks
      MachineView.luau        Machine motion and glow lights, client side
      LayoutCheck.luau        Phone layout proof, prints [PFT Layout]
      Tutorial.luau           First-minute steps, gold arrow and goal chip
  ServerScriptService/
    Main.server.luau          Boot, join/leave, validated + rate limited remotes
    Services/
      DataService.luau        DataStores, session lock, retry, autosave, offline pay
      WorldService.luau       Baseplate, plaza, six plot pads, signs, decoration
      PlotService.luau        Plot claim/unlock, build/upgrade/remove, starter kit
      PartService.luau        Pooled part simulation, sells, FX, production rate
      EconomyService.luau     Coins, rebirths, daily reward, quest claims, state
      QuestService.luau       Three daily quests, per-day deterministic
      AchievementService.luau Twelve achievements
      MonetizationService.luau Gamepasses and coin pack (disabled when ID is 0)
      LeaderboardService.luau  OrderedDataStore top 50 (rebirths, then coins)
  ServerStorage/              Empty: all models are built from Parts at runtime
  StarterGui/                 Empty: the HUD is built in code into PlayerGui
  StarterPlayer/StarterPlayerScripts/
    ClientMain.client.luau    Client entry point
```

Explorer after building:

```
ReplicatedStorage
└── PixelFactoryTycoon (Folder)
    ├── Config (ModuleScript)
    ├── Util (ModuleScript)
    ├── Remotes (ModuleScript)
    ├── MachineModel (ModuleScript)
    └── Client (Folder) → App, Signal, Theme, Hud, PlotView, PartView,
        MachineView, LayoutCheck, Tutorial
ServerScriptService
└── PixelFactoryTycoon (Folder)
    ├── Main (Script)
    └── Services (Folder) → 9 ModuleScripts
StarterPlayer
└── StarterPlayerScripts/PixelFactoryTycoon/ClientMain (LocalScript)
StarterGui/PixelFactoryTycoon (empty)
ServerStorage/PixelFactoryTycoon (empty)
Workspace                      ← PixelFactoryWorld (Folder) + FactorySpawn built at start
Lighting                       ← Atmosphere, Bloom, ColourCorrection, SunRays
```

---

## The game

### Loop

Claim a plot → place a Dropper → Conveyors carry parts → Upgraders multiply
their value → a Seller turns them into coins → spend coins on more machines and
better plots → Rebirth for a permanent x1.5 coin bonus.

Every player gets a free starter line once (dropper, conveyors, seller), plus
one fresh starter line after each rebirth.

### Machines (13)

| Machine | Cost | Role |
| --- | --- | --- |
| Conveyor | 25 | Moves parts, sets direction and speed |
| Dropper | 50 | Drops a part every 1.8 s |
| Seller | 150 | Turns parts into coins |
| Auto-Collector | 400 | Picks up stray parts in range and restarts them |
| Storage Silo | 600 | Holds parts and pays them out slowly with a bonus |
| Upgrader x2 | 750 | Doubles part value |
| Furnace | 1,400 | x3 value |
| Washer | 4,500 | x4 value |
| Upgrader x5 | 12,000 | x5 value |
| Painter | 18,000 | x6 value |
| Booster | 60,000 | +8% conveyor speed and x1.3 value on pass |
| Upgrader x10 | 250,000 | x10 value |
| Premium Dropper | 2,500,000 | Drops 45 coin gold parts |

Costs grow per unit owned; upgrades grow per level (max level per machine in
`Config.Machines`). A part visits each machine only once, so a conveyor loop
cannot farm the same upgrader.

### Plots (6)

| Plot | Grid | Unlock | Coin bonus |
| --- | --- | --- | --- |
| Scrap Yard | 8×8 | free | x1.00 |
| Steel Shed | 9×9 | 2,500 | x1.10 |
| Orange Line | 10×10 | 30,000 | x1.25 |
| Teal Plant | 11×11 | 400,000 | x1.45 |
| Gold Works | 12×12 | 6,000,000 | x1.70 |
| Pixel Mega | 13×13 | 90,000,000 | x2.00 |

Six pads exist in the world. Plot ownership is per server; builds are saved per
plot tier, so a player keeps their layout when they switch pads or rejoin. If
all six pads are taken, the server creates an overflow pad.

### Rebirth

Cost: `5000 * 8^rebirths`. Max 20. Each rebirth gives a permanent x1.5 coin
multiplier (up to x3325). Rebirth resets coins and machines; plots, quests and
achievements stay.

### Saving, offline and leaderboard

- One DataStore entry per player, written through `UpdateAsync`.
- Session lock per server, stale after 240 s. A player who joins while another
  server still holds a fresh lock is asked to rejoin.
- Four save attempts with backoff, autosave every 60 s, save on leave and on
  `BindToClose`.
- Saved: coins, rebirths, owned plots, current plot, every machine per plot
  tier, next machine id, lifetime stats, achievement unlocks, quests, streak
  date, processed purchase receipts.
- Offline: on join the player is paid `coins/minute * seconds away * 0.5`,
  capped at 8 hours. The rate is the plot's own recent production, saved every
  5 seconds.
- Leaderboard: OrderedDataStore, score = `rebirths * 1e12 + min(coins, 1e12-1)`,
  top 50, refreshed every 120 s. Names are cached in a second DataStore.

### Daily reward and quests

- Seven-day streak, rewards 400 → 50,000 coins (`Config.DailyRewards`), scaled by
  the rebirth multiplier. Missing a day resets the streak to 1.
- Three quests per UTC day, picked deterministically from six templates. Targets
  scale with rebirths. Progress is derived from lifetime stats, so it survives
  rejoins.
- Twelve achievements, paid once each (`Config.Achievements`).

### Monetization (hooks only)

All IDs are in `Config.Monetization` and are **0 by default**:

```lua
GamePasses = { DoubleCoins = 0, AutoCollect = 0, VIP = 0 }
Products   = { CoinPack = 0 }
```

- With an ID at 0 the button shows `SOON`, the prompt code never runs and
  `MarketplaceService.ProcessReceipt` is not replaced. Nothing errors.
- Set a real ID to enable it. Passes are verified on join and re-checked every
  60 s, so a purchase activates without a rejoin.
- `ProcessReceipt` runs on the server, checks `PurchaseId` against the profile
  so a retry cannot pay twice, grants, saves and returns `PurchaseGranted`.
- Effects: 2x Coins doubles sale coins, Auto-Collect sells stray parts every
  ~1.5 s, VIP adds +25% to sales, Coin Pack grants 250,000 coins.

---

## Phone first

- Every HUD root is `UDim2.fromScale(1, 1)`. Bars and panels use scale sizes and
  `UIListLayout`; the bottom bar gives each of its five tabs `0.2` of the width.
  Nothing in the HUD is wider than 400 px.
- The HUD keeps the Roblox top bar out of the way (`IgnoreGuiInset = false`) and
  clips to the device safe area, so the phone home bar and rounded corners never
  cover a button or the coin counter.
- Every button is at least 56 px tall, has a pressed state, and works on touch,
  mouse and gamepad. No action depends on hover.
- Panels are 55% of the screen height with a scrolling body, so they work at
  392x844 and on smaller phones.
- `LayoutCheck` waits for a real viewport, walks every visible GuiObject about
  3 s after join, and prints one line:

  ```
  [PFT Layout] PASS: <n> objects inside <w>x<h>
  ```

  On a problem it prints `FAIL` and one line per object that is more than 2 px
  outside the screen, or per pair of buttons that overlap. It runs again on every
  viewport change.
- First join: a 3 step tutorial (tap your plot, buy a dropper, watch it sell)
  with a gold arrow and one short line. SKIP is always available. After it, a
  small goal chip stays visible and advances by itself: BUY A DROPPER, EARN 100
  COINS, REBUILD ONCE.

---

## The look

Lighting is baked into `default.project.json`, not left to Studio:

| Setting | Value |
| --- | --- |
| Technology | Future |
| GlobalShadows / ShadowSoftness | true / 0.35 |
| Brightness / ClockTime | 2 / 14 |
| ExposureCompensation | 0.15 |
| Atmosphere | density 0.3, haze 1.2 |
| Sky | Roblox built-in sky textures |
| Bloom | 0.5 / 20 / 1.1 |
| ColorCorrection | saturation 0.08, contrast 0.05 |
| Workspace | StreamingEnabled, 512 / 2048 studs |

Materials, not flat colours:

- ground `Grass` / `Ground`, paths and plaza `Cobblestone` / `Concrete`
- plot floor `Concrete`, borders and fences `Metal`
- walls and machine bodies `Metal` (walls `Reflectance` 0.1)
- belts `Rubber`, crates `Wood`, pipes `CorrodedMetal`
- one `Neon` accent per machine, lattice and signage

Every machine repeats the same readable recipe: a `Base` pad on the floor, a
`Body` with a clear silhouette, one `Moving` part, and one `Glow` part. The
server turns a machine's `Running` attribute on when it does work; the client
`MachineView` animates the moving part and lights the glow. Nothing is sent
over the network for the animation.

Machine part counts (limit 40, checked by `tools/runtime-check.py`):

| Machine | Parts | Machine | Parts |
| --- | --- | --- | --- |
| Conveyor | 15 | Furnace | 13 |
| Dropper | 15 | Washer | 13 |
| Seller | 14 | Painter | 16 |
| Auto-Collector | 13 | Upgrader x5 | 13 |
| Storage Silo | 14 | Booster | 13 |
| Upgrader x2 | 12 | Upgrader x10 | 13 |
| Premium Dropper | 14 | | |

World budget: the starting world is 571 parts and 14 PointLights (plot lamps
and the shop front). The part renderer caps live parts at 600.

---

## Technical notes

- **Server authority.** Buying, upgrading, removing, claiming plots, rebirths,
  quest claims and daily rewards are RemoteFunctions. Every argument is
  validated: machine type must exist in `Config`, cells must be integers inside
  the owner's grid, the cell must be free, the price is recomputed on the
  server and the coins are deducted server side.
- **Rate limits.** Token buckets per player per action (`Config.RateLimits`).
  Exceeding a limit returns a message, never an error.
- **Remote errors never reach the client.** Handlers run in `pcall` and always
  return `{ ok = boolean, message = string }`.
- **Parts.** Pooled Lua tables, fixed 20 Hz grid movement, no physics and no
  Humanoids. Clients receive one flat snapshot at 8 Hz (`id, x, y, z, colour,
  plot`) and interpolate pooled cubes. Caps: 200 parts per plot, 600 global.
- **No per-frame `Instance.new`.** UI is built on open/close, parts and effects
  are pooled, machine models are created only when a machine is built.
- **Mobile first.** Buttons are at least 44 px, the bottom bar is always
  visible, no action depends on hover. `UserInputService.TouchTapInWorld`
  places machines; Panel UI uses scalable layouts and `UISizeConstraint`.
- **Console.** Every button is `Selectable`; opening a panel sets
  `GuiService.SelectedObject`. Gamepad: X rotates, A places, B closes, the left
  stick / D-pad moves the build cursor.
- **Pixel look.** Flat bright colours, hard edges, `Neon` accents and
  `Enum.Font.Arcade`. Gold-on-ink panels with 2 px strokes.

---

## Setup steps for the owner

1. Publish the built place to a new experience.
2. Enable **Studio Access to API Services** for testing; live servers need API
   access anyway.
3. Set **Max Players** to 6 or 8.
4. Optional: create the passes/products in the Roblox dashboard, then put their
   IDs in `src/ReplicatedStorage/PixelFactoryTycoon/Config.luau` and rebuild.
5. Optional: add a thumbnail, description and icon in the dashboard. The game
   uses no uploaded assets, so there is nothing else to upload.

---

## Testing checklist

Data / saving
- [ ] Join with API access on, buy machines, leave, rejoin: machines and coins return.
- [ ] Join, wait 60 s, close the server: coins and machines save (BindToClose).
- [ ] Join the same account on a second server at the same time: the second
      join is refused with the "data busy" message, never overwrites.

Core loop
- [ ] Starter line drops parts, they reach the seller and coins go up.
- [ ] Placing a conveyor in front of the dropper moves parts further.
- [ ] Upgrader placed in the line multiplies the sale value (watch the popup).
- [ ] A conveyor loop does not multiply the same part twice.
- [ ] Seller sells, storage silo holds and pays, collector restarts stray parts.
- [ ] Booster visibly speeds up the line (and raises sale value).
- [ ] Removing a machine refunds half and frees the cell.
- [ ] Placing on an occupied cell or outside the grid is refused.

Plots
- [ ] Claim a plot from the pad prompt and from Rebirth → Plots.
- [ ] Unlock plot 2 with coins; the coin total drops by 2,500.
- [ ] Switch plots: machines come back with the pad.
- [ ] Two players in one server cannot use the same pad.
- [ ] Player 7+ gets an overflow pad.

Progression
- [ ] Rebirth with enough coins: coins reset, machines clear, new starter line,
      multiplier rises, next cost is x8.
- [ ] Daily reward claims once, streak goes 1 → 2 on the next day (change the
      system clock or wait), claim is blocked after claiming.
- [ ] Quests progress from sales, coins, builds, upgrades, rebirths and daily claims.
- [ ] All twelve achievements unlock at their thresholds and pay once.
- [ ] Offline: leave for 10+ minutes, rejoin, get half of the estimated earnings
      capped at 8 hours.
- [ ] Leaderboard shows the top 50 with rebirths then coins; your row is gold.

Mobile / console / PC
- [ ] Phone: tap a shop item, tap a cell, rotate, cancel. Panel scrolls.
- [ ] Phone: top bar and bottom bar do not overlap on a small screen.
- [ ] Gamepad: open panels with the d-pad, select with A, close with B; in build
      mode the stick moves the cursor and X rotates.
- [ ] PC: R rotates, Escape closes, mouse hover moves the ghost.

Monetization
- [ ] With every ID at 0: pass/product buttons read SOON, tapping them shows a
      message and no prompt opens.
- [ ] With a real pass ID: buy the pass, wait up to 60 s, the button reads ACTIVE
      and the effect applies.
- [ ] With a real product ID: buy the coin pack, coins are granted once; a
      repeated receipt does not grant twice.

---

## Rebuild and verify

```bash
./tools/get-rojo.sh
./tools/get-luau.sh
./tools/rojo build default.project.json -o PixelFactoryTycoon.rbxlx
python3 tools/check-place.py PixelFactoryTycoon.rbxlx
python3 tools/runtime-check.py
```

`check-place.py` fails if the file is under 100 KB, a service is missing, any
script has an empty `Source`, placeholder text exists, the lighting settings or
effects are missing, or StreamingEnabled is off. It also fails on any HUD width
over 400 px, on a missing device safe area flag, and when the `[PFT Layout]`
printer is absent. It also scans every script for
removed or legacy API members (`UserInputService.LastInputType`, `TouchTapIn`,
`TouchTapOut`, `MouseEnter`, `SelectionImageObject`, `:FindFirstChild` on a
service) and fails the build when one appears.

`runtime-check.py` runs the real model and world builders in the Luau
interpreter with small Roblox stubs. It fails if a machine model reaches 40
parts, if a machine base floats, if a plot does not rest on the ground, if the
starting world reaches 6,000 parts, or if there are 30 or more PointLights.

## Known limits

- Parts are simulated on the grid, not with physics. This is deliberate: 200+
  parts per plot would destroy mobile performance with real physics.
- Plot pads are shared per server; builds are per plot tier, so two players who
  own the same tier use different pads and the same layout recipe.
- The leaderboard reads only the first page (top 50).
- DataStore calls can fail; the game retries and, for a locked profile, asks the
  player to rejoin instead of risking a rollback.

## Credits

Design, code and art (from Parts) for this project. Built with Rojo 7.7.1.
