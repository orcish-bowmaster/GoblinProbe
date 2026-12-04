# GoblinProbe

**Part of the GoblinWorks suite for WoW Forever (1.60.1).**

Lightweight per-addon CPU/hitch profiler, post-GC memory leak detector, and BugGrabber-safe Lua error & taint catcher for **WoW Forever (`1.60.1` / Interface `16001`)**.

## Features

- **Per-Addon CPU & Hitch Profiler**: Reads `C_AddOnProfiler.GetAddOnMetric(addonName, metric)` and computes per-sample deltas on `CountTimeOver5Ms` / `CountTimeOver10Ms` / `CountTimeOver50Ms`. Displays an honest "CPU profiling unavailable" notice if the API is disabled.
- **Post-GC Memory & Leak Detector**: Never calls `UpdateAddOnMemoryUsage()` during combat. Samples only when `/gprobe` is open (1s) or on an opt-in 30s out-of-combat background interval. Tracks post-GC memory troughs to flag sustained growth alongside high allocation rates, plus non-forced memory snapshots.
- **BugGrabber-Safe Lua Error & Taint Catcher**: Subscribes to `BugGrabber_BugGrabbed` if BugGrabber is installed; otherwise installs a `pcall` + re-entrancy-guarded `seterrorhandler` wrapper without calling `debuglocals()`. Also logs `LUA_WARNING`, `ADDON_ACTION_BLOCKED`, and `ADDON_ACTION_FORBIDDEN`.
- **Anonymized Issue Reports**: One-click pre-highlighted `EditBox` using runtime `GetBuildInfo()` and `C_AddOns.GetAddOnMetadata`, with zero character or realm names.
- **Silent Alert Pill**: Stays hidden when healthy and lights up only when errors, taint events, or hitch spikes occur.

## Commands

- `/gprobe` (or `/goblinprobe`) - Toggle window
- `/gprobe cpu` / `/gprobe mem` / `/gprobe errors` - Open directly to a tab
- `/gprobe clear` - Clear error log, taint log, and hitch alerts
- `/gprobe pill` - Toggle silent-when-healthy mode for the status pill
- `/gprobe report` - Open anonymized summary report

## License

MIT License. Copyright (c) 2026 orcish-bowmaster.
