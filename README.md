<p align="center">
  <img src="docs/readme/brand/goblinprobe-banner.png" width="100%" alt="GoblinProbe, addon CPU and hitch profiler, memory watch, and clean bug reports for World of Warcraft Forever">
</p>

<p align="center">
  <b>Find out which addon is stuttering your game, leaking memory, or throwing Lua errors in seconds.</b><br>
  Uses Blizzard's built-in <code>C_AddOnProfiler</code> for zero-lag CPU tracking, watches post-GC memory troughs, and turns messy Lua errors into clean one-copy bug reports.<br>
  Plays nicely with BugGrabber, stays silent when everything is healthy, and has zero dependencies.
</p>

<p align="center">
  <img src="docs/readme/brand/badge-client.svg" alt="client: WoW Forever 1.60.1 (16001)">
  <img src="docs/readme/brand/badge-version.svg" alt="version: v0.1.0">
  <img src="docs/readme/brand/badge-deps.svg" alt="dependencies: zero (pure Lua)">
  <br>
  <img src="docs/readme/brand/badge-feature1.svg" alt="profiler: CPU + memory troughs">
  <img src="docs/readme/brand/badge-feature2.svg" alt="errors: anonymized bug reports">
  <img src="docs/readme/brand/badge-license.svg" alt="license: MIT">
</p>

<p align="center">
  <a href="https://github.com/orcish-bowmaster/GoblinProbe/releases/latest"><img src="docs/readme/brand/download.svg" alt="Download GoblinProbe v0.1.0"></a>
</p>

<p align="center">
  <a href="#what-it-does-in-plain-english">What it does</a> ·
  <a href="#cpu-and-hitch-profiler">CPU & hitches</a> ·
  <a href="#memory-and-leak-watch">Memory watch</a> ·
  <a href="#lua-errors-and-bug-reports">Errors & reports</a> ·
  <a href="#goblinworks-hub-and-addon-sets">Hub & sets</a> ·
  <a href="#the-goblinworks-family">GoblinWorks family</a> ·
  <a href="#get-goblinprobe">Get it</a>
</p>

<br>

Think of **GoblinProbe** like a check-engine light for your WoW addons. When everything is running smoothly, it stays completely invisible. The moment an addon causes a big stutter or throws a Lua error, a tiny pill lights up so you can see **exactly which addon did it** and copy a clean bug report without sharing your character name or realm.

| | | |
|---|---|---|
| **Live CPU & Hitch Profiler** reads Blizzard's native `C_AddOnProfiler` with zero heap-walk lag (`0.00 ms` overhead on Tab 1) | **Smart Memory Trough Watch** only checks memory when you open Tab 2 (every 3s, never in combat) and flags rising post-GC troughs | **Deduplicated Lua Error Catcher** groups spammy errors cleanly, blames the real offending addon, and tags `taint` / `secret value` / `nil global` |
| **BugGrabber Friendly** automatically subscribes to `BugGrabber` if you already use it instead of fighting over the error handler | **1-Click Anonymized Reports** strips your character name, realm, and `Player-` GUID so you can safely paste into GitHub or Discord | **GoblinWorks Hub & Addon Sets** opens any loaded GoblinWorks addon in 1 click and saves/switches account-wide addon sets |

## What it does in plain English

Type **`/gprobe`** to open the 4-tab diagnostic & control window:

1. **Tab 1 - CPU & Hitches:** Shows every loaded addon ranked by how much CPU time it uses per frame (`Recent Avg`, `Encounter`, `Peak`) plus live hitch counts (`>5ms`, `>10ms`, `>50ms`).
2. **Tab 2 - Memory & Leaks:** Shows how much RAM each addon is using, its allocation rate (`KB/s`), and whether its memory floor keeps climbing after garbage collection (`Growing Trough`).
3. **Tab 3 - Errors & Taint:** Lists every captured Lua error and Blizzard `ADDON_ACTION_BLOCKED` / `FORBIDDEN` taint event, deduplicated so one broken loop does not flood you with 500 copies.
4. **Tab 4 - Hub & Sets:** A 1-click launcher for the whole GoblinWorks family plus account-wide **Addon Sets** so you can swap between Raid, Leveling, and Minimal addon loadouts without clicking 30 checkboxes.

## CPU and hitch profiler

- Uses Blizzard's modern **`C_AddOnProfiler.GetAddOnMetric(addonName, metric)`** API directly (no `/console scriptProfile 1` reload required).
- Tracks **per-sample deltas** on `CountTimeOver5Ms`, `CountTimeOver10Ms`, and `CountTimeOver50Ms` so you see *new* hitches happening right now rather than stale session peaks.
- Automatically picks up Load-on-Demand addons as they load and skips Blizzard's secure `Blizzard_*` internal addons cleanly.

## Memory and leak watch

- Walking Lua's memory heap (`UpdateAddOnMemoryUsage`) is heavy, so GoblinProbe **never** runs it in combat and **never** runs it on Tab 1.
- When you switch to Tab 2 (**Memory & Leaks**), it samples every 3 seconds and watches the **post-GC troughs** (the lowest memory point after WoW cleans up garbage) so normal sawtooth memory usage is not falsely flagged as a leak.
- Includes a **Take Snapshot** button so you can compare memory before and after opening a window or running a dungeon.

## Lua errors and bug reports

- Installs early at `ADDON_LOADED` so startup errors are caught too.
- Never calls `debuglocals()` and wraps all formatting in `pcall` with a re-entrancy guard, so `16001` secret-value errors never crash the error catcher itself.
- Click **Copy Report** on any error to open a pre-highlighted box with the WoW build (`GetBuildInfo()`), offending addon version, tags, error message, and stack trace, with your character name, realm, and player GUID automatically stripped out.

## GoblinWorks hub and addon sets

Open Tab 4 (**`/gprobe hub`** or **`/gprobe sets`**) to manage your whole addon setup from one place:
- **Suite Launcher:** Lists all 10 GoblinWorks addons with their live status (`Loaded`, `Disabled`, `Reload`, or `Not Installed`) and a 1-click **Open** button for every loaded addon.
- **Account-Wide Addon Sets:** Type a preset name (like `Raid`, `Solo`, or `Testing`) and click **Save Current Set** to snapshot your currently enabled addons. Click **Apply & Reload** out of combat to switch sets instantly. GoblinProbe always keeps itself enabled so you can never lock yourself out of your sets.

## The GoblinWorks family

GoblinProbe is part of **GoblinWorks**, a suite of lightweight, zero-dependency addons built specifically for **WoW Forever (`1.60.1`)**:

<p align="center">
  <img src="docs/readme/brand/goblinworks-family.png" width="100%" alt="The GoblinWorks addon family for World of Warcraft Forever">
</p>

- [**GoblinFrame**](https://github.com/orcish-bowmaster/GoblinFrame) (`/gf`) - Graphics & FPS tuner with 5 tiers, 1-click FPS benchmarks, and safe rollback.
- [**GoblinStacks**](https://github.com/orcish-bowmaster/GoblinStacks) (`/gstacks`) - Consumable checklists, bags/bank tooltips, 1-click vendor restock, and native AH sync.
- [**GoblinExpress**](https://github.com/orcish-bowmaster/GoblinExpress) (`/gexpress`) - Smart mailbox Open All, Gold Only looting, alt routing, and COD protection.
- [**GoblinIntel**](https://github.com/orcish-bowmaster/GoblinIntel) (`/gintel`) - Live open-world combat bar, spell icon sequence, idle vs move gaps, and XP grind timer.
- [**GoblinProbe**](https://github.com/orcish-bowmaster/GoblinProbe) (`/gprobe`) - Per-addon CPU/hitch profiler, memory leak tracker, and anonymized Lua error reports.

## Get GoblinProbe

Built and tested for **World of Warcraft Forever `1.60.1` (`## Interface: 16001`)**.

1. Download **`GoblinProbe-v0.1.0.zip`** from the [Latest Release](https://github.com/orcish-bowmaster/GoblinProbe/releases/latest).
2. Extract the **`GoblinProbe`** folder into:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\
   ```
3. Launch or restart WoW Forever and type **`/gprobe`** in chat.

<details>
<summary><strong>Slash command reference</strong></summary>

| Command | Action |
|---|---|
| `/gprobe` or `/goblinprobe` | Toggle the GoblinProbe window |
| `/gprobe cpu` | Open directly to the CPU & Hitches tab |
| `/gprobe mem` | Open directly to the Memory & Leaks tab |
| `/gprobe errors` | Open directly to the Errors & Taint tab |
| `/gprobe hub` or `/gprobe sets` | Open directly to the GoblinWorks Hub & Addon Sets tab |
| `/gprobe report` | Open the anonymized Copy Report popup |
| `/gprobe clear` | Clear all logged errors, taint events, and hitch alerts |
| `/gprobe pill` | Toggle silent alert pill visibility |

</details>

## License

MIT. See [LICENSE](LICENSE).
