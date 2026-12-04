local _, ns = ...

--[[============================================================================
  GoblinProbe v0.1.0 - Profiler.lua
  ----------------------------------------------------------------------------
  1. Per-Addon CPU & Hitch Profiler:
     - Uses C_AddOnProfiler.GetAddOnMetric(addonName, metric) passing addon NAME.
     - Computes per-sample DELTAS on cumulative CountTimeOver*Ms hitch counters
       instead of misusing static PeakTime.
     - Honest "CPU unavailable" state if C_AddOnProfiler is absent or disabled
       (never substitutes memory for CPU).
  2. Memory & Post-GC Trough Detector:
     - NEVER calls UpdateAddOnMemoryUsage() in combat.
     - Only updates memory when the /gprobe window is open (1.0s) or when
       optional background sampling is enabled (>=30s, out of combat).
     - Detects GC cycles via total collectgarbage("count") drops (>5%) and
       tracks post-GC memory troughs per addon to flag sustained growth
       ("Growing Trough") alongside short-term "High Allocation Rate".
     - Zero pairs().
============================================================================]]

local Profiler = {}
ns.Profiler = Profiler

local Core = ns.Core

Profiler.cpuAvailable = false
Profiler.cpuStatusReason = "Checking C_AddOnProfiler..."
Profiler.lastMemSampleTime = 0
Profiler.lastTotalLuaKB = 0
Profiler.gcCycleCount = 0
Profiler.snapshotTime = nil

-- Ordered list of loaded addon names & per-addon record map
local addonList = {}
local addonByName = {}
local sortedCPU = {}
local sortedMem = {}

-- Alert state for silent pill
Profiler.lastHitchAddon = nil
Profiler.lastHitchSeverityMs = 0
Profiler.sessionHitchEvents = 0

local METRIC = {}

local function ResolveMetrics()
    local e = Enum and Enum.AddOnProfilerMetric
    if not e then return end
    METRIC.recent = e.RecentAverageTime
    METRIC.peak = e.PeakTime
    METRIC.encounter = e.EncounterAverageTime
    METRIC.over5 = e.CountTimeOver5Ms
    METRIC.over10 = e.CountTimeOver10Ms
    METRIC.over50 = e.CountTimeOver50Ms
end

local function CheckProfilerAvailable()
    ResolveMetrics()
    if not C_AddOnProfiler then
        Profiler.cpuAvailable = false
        Profiler.cpuStatusReason = "CPU profiling unavailable (C_AddOnProfiler API not present on this build)."
        return false
    end
    if type(C_AddOnProfiler.IsEnabled) == "function" then
        local ok, enabled = pcall(C_AddOnProfiler.IsEnabled)
        if not ok or not enabled then
            Profiler.cpuAvailable = false
            Profiler.cpuStatusReason = "CPU profiling unavailable (C_AddOnProfiler.IsEnabled() returned false)."
            return false
        end
    end
    if type(C_AddOnProfiler.GetAddOnMetric) ~= "function" then
        Profiler.cpuAvailable = false
        Profiler.cpuStatusReason = "CPU profiling unavailable (GetAddOnMetric missing)."
        return false
    end
    Profiler.cpuAvailable = true
    Profiler.cpuStatusReason = "Active (C_AddOnProfiler)"
    return true
end

local function EnsureAddonRecord(name)
    local rec = addonByName[name]
    if rec then return rec end
    rec = {
        name = name,
        -- CPU
        recentMs = 0,
        peakMs = 0,
        encounterMs = 0,
        prevOver5 = nil,
        prevOver10 = nil,
        prevOver50 = nil,
        deltaOver5 = 0,
        deltaOver10 = 0,
        deltaOver50 = 0,
        sessionOver5 = 0,
        sessionOver10 = 0,
        sessionOver50 = 0,
        -- Memory
        memKB = 0,
        prevMemKB = nil,
        prevMemTime = nil,
        allocRateKBps = 0,
        highAllocStreak = 0,
        isHighAlloc = false,
        -- Post-GC trough ring (last 6 troughs)
        troughs = {},
        troughGrowthKB = 0,
        isGrowingTrough = false,
        -- Snapshot
        snapKB = nil,
        snapDeltaKB = nil,
    }
    addonByName[name] = rec
    addonList[#addonList + 1] = name
    return rec
end

function Profiler.RefreshAddonList()
    local n = Core.GetNumAddOns()
    for i = 1, n do
        local name = Core.GetAddOnName(i)
        if name and name:sub(1, 9) ~= "Blizzard_" and Core.IsAddOnLoaded(name) then
            EnsureAddonRecord(name)
        end
    end
end

local function SafeMetric(addonName, metricEnum)
    if not metricEnum then return 0 end
    local ok, val = pcall(C_AddOnProfiler.GetAddOnMetric, addonName, metricEnum)
    if ok and type(val) == "number" then
        return val
    end
    return 0
end

function Profiler.SampleCPU()
    if not Profiler.cpuAvailable then
        if not CheckProfilerAvailable() then
            return
        end
    end

    local db = Core.DB()
    local thresh = tonumber(db.hitchThresholdMs) or 10
    local worstAddon = nil
    local worstMs = 0

    for i = 1, #addonList do
        local name = addonList[i]
        local rec = addonByName[name]
        if rec then
            rec.recentMs = SafeMetric(name, METRIC.recent)
            rec.peakMs = SafeMetric(name, METRIC.peak)
            rec.encounterMs = SafeMetric(name, METRIC.encounter)

            local c5 = SafeMetric(name, METRIC.over5)
            local c10 = SafeMetric(name, METRIC.over10)
            local c50 = SafeMetric(name, METRIC.over50)

            if rec.prevOver5 ~= nil then
                rec.deltaOver5 = math.max(0, c5 - rec.prevOver5)
                rec.deltaOver10 = math.max(0, c10 - rec.prevOver10)
                rec.deltaOver50 = math.max(0, c50 - rec.prevOver50)
                rec.sessionOver5 = rec.sessionOver5 + rec.deltaOver5
                rec.sessionOver10 = rec.sessionOver10 + rec.deltaOver10
                rec.sessionOver50 = rec.sessionOver50 + rec.deltaOver50
            else
                rec.deltaOver5 = 0
                rec.deltaOver10 = 0
                rec.deltaOver50 = 0
            end
            rec.prevOver5 = c5
            rec.prevOver10 = c10
            rec.prevOver50 = c50

            local hitMs = 0
            if rec.deltaOver50 > 0 and thresh <= 50 then
                hitMs = 50
            elseif rec.deltaOver10 > 0 and thresh <= 10 then
                hitMs = 10
            elseif rec.deltaOver5 > 0 and thresh <= 5 then
                hitMs = 5
            end
            if hitMs > worstMs then
                worstMs = hitMs
                worstAddon = name
            end
        end
    end

    if worstAddon and worstMs > 0 then
        Profiler.lastHitchAddon = worstAddon
        Profiler.lastHitchSeverityMs = worstMs
        Profiler.sessionHitchEvents = Profiler.sessionHitchEvents + 1
        if ns.UI and ns.UI.UpdatePill then
            ns.UI.UpdatePill()
        end
    end
end

function Profiler.SampleMemory(forceOutOfCombat)
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    local now = GetTime()
    if not forceOutOfCombat and (now - Profiler.lastMemSampleTime) < 0.9 then
        return false
    end
    if type(UpdateAddOnMemoryUsage) ~= "function" or type(GetAddOnMemoryUsage) ~= "function" then
        return false
    end

    UpdateAddOnMemoryUsage()
    Profiler.lastMemSampleTime = now

    local totalKB = 0
    if type(collectgarbage) == "function" then
        totalKB = collectgarbage("count") or 0
    end
    local gcHappened = false
    if Profiler.lastTotalLuaKB > 0 and totalKB < (Profiler.lastTotalLuaKB * 0.95) then
        gcHappened = true
        Profiler.gcCycleCount = Profiler.gcCycleCount + 1
    end
    Profiler.lastTotalLuaKB = totalKB

    for i = 1, #addonList do
        local name = addonList[i]
        local rec = addonByName[name]
        if rec and not rec.memRestricted then
            local okMem, rawKB = pcall(GetAddOnMemoryUsage, name)
            if not okMem then
                rec.memRestricted = true
                rawKB = 0
            end
            local kb = (type(rawKB) == "number") and rawKB or 0
            if rec.prevMemKB ~= nil and rec.prevMemTime ~= nil then
                local dt = now - rec.prevMemTime
                if dt > 0.1 then
                    local rate = (kb - rec.prevMemKB) / dt
                    rec.allocRateKBps = rate
                    if rate > 50 then
                        rec.highAllocStreak = rec.highAllocStreak + 1
                    else
                        rec.highAllocStreak = math.max(0, rec.highAllocStreak - 1)
                    end
                    rec.isHighAlloc = (rec.highAllocStreak >= 3)
                end
            end
            rec.prevMemKB = kb
            rec.prevMemTime = now
            rec.memKB = kb

            if rec.snapKB ~= nil then
                rec.snapDeltaKB = kb - rec.snapKB
            end

            if gcHappened then
                local tr = rec.troughs
                tr[#tr + 1] = kb
                if #tr > 6 then
                    table.remove(tr, 1)
                end
                if #tr >= 3 then
                    local rising = true
                    for k = 2, #tr do
                        if tr[k] <= tr[k - 1] then
                            rising = false
                            break
                        end
                    end
                    rec.troughGrowthKB = tr[#tr] - tr[1]
                    rec.isGrowingTrough = rising and (rec.troughGrowthKB > 100)
                end
            end
        end
    end

    return true
end

function Profiler.TakeSnapshot()
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("Cannot take memory snapshot during combat.")
        return false
    end
    Profiler.RefreshAddonList()
    Profiler.SampleMemory(true)
    Profiler.snapshotTime = GetTime()
    for i = 1, #addonList do
        local rec = addonByName[addonList[i]]
        if rec then
            rec.snapKB = rec.memKB
            rec.snapDeltaKB = 0
        end
    end
    ns.Print("Memory snapshot saved (no forced GC). Open again later to compare deltas.")
    return true
end

function Profiler.ResetHitchAlerts()
    Profiler.lastHitchAddon = nil
    Profiler.lastHitchSeverityMs = 0
    Profiler.sessionHitchEvents = 0
    for i = 1, #addonList do
        local rec = addonByName[addonList[i]]
        if rec then
            rec.sessionOver5 = 0
            rec.sessionOver10 = 0
            rec.sessionOver50 = 0
            rec.deltaOver5 = 0
            rec.deltaOver10 = 0
            rec.deltaOver50 = 0
        end
    end
end

local function SortCPUDesc(a, b)
    if a.recentMs ~= b.recentMs then
        return a.recentMs > b.recentMs
    end
    if a.sessionOver10 ~= b.sessionOver10 then
        return a.sessionOver10 > b.sessionOver10
    end
    return a.name < b.name
end

local function SortMemDesc(a, b)
    if a.memKB ~= b.memKB then
        return a.memKB > b.memKB
    end
    return a.name < b.name
end

function Profiler.GetCPURows()
    local n = #addonList
    for i = 1, n do
        sortedCPU[i] = addonByName[addonList[i]]
    end
    for i = #sortedCPU, n + 1, -1 do
        sortedCPU[i] = nil
    end
    table.sort(sortedCPU, SortCPUDesc)
    return sortedCPU
end

function Profiler.GetMemoryRows()
    local n = #addonList
    for i = 1, n do
        sortedMem[i] = addonByName[addonList[i]]
    end
    for i = #sortedMem, n + 1, -1 do
        sortedMem[i] = nil
    end
    table.sort(sortedMem, SortMemDesc)
    return sortedMem
end

function Profiler.GetTotalMemoryKB()
    local sum = 0
    for i = 1, #addonList do
        local rec = addonByName[addonList[i]]
        if rec then sum = sum + (rec.memKB or 0) end
    end
    return sum
end

local bgTicker = nil
local uiTicker = nil
local memTickAccum = 0
Profiler.activeTab = 1

function Profiler.SetActiveTab(tabIndex)
    Profiler.activeTab = tabIndex or 1
    if Profiler.activeTab == 2 then
        memTickAccum = 0
        Profiler.SampleMemory(true)
    end
end

function Profiler.SetWindowOpen(isOpen)
    if uiTicker then
        uiTicker:Cancel()
        uiTicker = nil
    end
    if isOpen then
        Profiler.RefreshAddonList()
        Profiler.SampleCPU()
        memTickAccum = 0
        if Profiler.activeTab == 2 then
            Profiler.SampleMemory(true)
        end
        if C_Timer and C_Timer.NewTicker then
            uiTicker = C_Timer.NewTicker(1.0, function()
                Profiler.SampleCPU()
                if Profiler.activeTab == 2 then
                    memTickAccum = memTickAccum + 1
                    if memTickAccum >= 3 then
                        memTickAccum = 0
                        Profiler.SampleMemory(false)
                    end
                end
                if ns.UI and ns.UI.RefreshIfOpen then
                    ns.UI.RefreshIfOpen()
                end
            end)
        end
    end
end

function Profiler.Init()
    CheckProfilerAvailable()
    Profiler.RefreshAddonList()

    -- Refresh addon list whenever LoadOnDemand addons load after login
    local lodFrame = CreateFrame("Frame")
    lodFrame:RegisterEvent("ADDON_LOADED")
    lodFrame:SetScript("OnEvent", function(_, _, loadedName)
        if loadedName and loadedName ~= "" and loadedName:sub(1, 9) ~= "Blizzard_" then
            EnsureAddonRecord(loadedName)
        end
    end)

    -- Lightweight background ticker:
    -- CPU delta check every 5s (C_AddOnProfiler is O(1) C-side read, zero heap walk).
    -- Memory sampling ONLY if user explicitly opts in AND >= 30s interval AND out of combat.
    if bgTicker then bgTicker:Cancel() end
    local tickCount = 0
    if C_Timer and C_Timer.NewTicker then
        bgTicker = C_Timer.NewTicker(5.0, function()
            tickCount = tickCount + 1
            if Profiler.cpuAvailable then
                Profiler.SampleCPU()
            end
            if tickCount >= 6 then
                tickCount = 0
                local db = Core.DB()
                if db.bgMemoryEnabled and not (InCombatLockdown and InCombatLockdown()) then
                    Profiler.SampleMemory(false)
                end
            end
        end)
    end
end
