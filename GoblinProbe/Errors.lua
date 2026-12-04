local _, ns = ...

--[[============================================================================
  GoblinProbe v0.1.0 - Errors.lua
  ----------------------------------------------------------------------------
  - BugGrabber coexistence: subscribes to BugGrabber_BugGrabbed if BugGrabber
    is loaded; only installs seterrorhandler wrapper otherwise.
  - Wrapped in pcall + strict re-entrancy guard.
  - NEVER calls debuglocals() and NEVER formats secret values.
  - Captures LUA_WARNING, ADDON_ACTION_BLOCKED, and ADDON_ACTION_FORBIDDEN.
  - Deduplicates errors by (addonName, fileLine, msgSig), caps at 200 unique
    entries, and trims SavedVariables on logout.
  - Builds anonymized GitHub issue reports using GetBuildInfo() at runtime.
  - Zero pairs().
============================================================================]]

local Errors = {}
ns.Errors = Errors

local Core = ns.Core

local MAX_UNIQUE_ERRORS = 200
local MAX_TAINT_LOG = 100
local MAX_STACK_LEN = 1200

Errors.mode = "initializing"
Errors.sessionErrorCount = 0
Errors.sessionTaintCount = 0

local errorByKey = {}
local prevHandler = nil
local handlerInstalled = false
local bugGrabberConnected = false
local eventsRegistered = false
local inHandler = false

local function EscapePattern(str)
    return (str:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
end

local function AnonymizeText(s)
    if type(s) ~= "string" or s == "" then return "" end
    s = s:gsub("Player%-%d+%-%x+", "Player-0-REDACTED")
    if type(UnitName) == "function" then
        local ok, pName = pcall(UnitName, "player")
        if ok and type(pName) == "string" and #pName >= 2 then
            s = s:gsub(EscapePattern(pName), "<Player>")
        end
    end
    if type(GetRealmName) == "function" then
        local ok, rName = pcall(GetRealmName)
        if ok and type(rName) == "string" and #rName >= 2 then
            s = s:gsub(EscapePattern(rName), "<Realm>")
            local compact = rName:gsub("[%s%-']", "")
            if #compact >= 2 and compact ~= rName then
                s = s:gsub(EscapePattern(compact), "<Realm>")
            end
        end
    end
    return s
end

local function TrimString(s, maxLen)
    if type(s) ~= "string" then return "" end
    if #s > maxLen then
        return s:sub(1, maxLen) .. "\n... (trimmed)"
    end
    return s
end

local function ExtractBlame(msg, stack)
    local combined = (msg or "") .. "\n" .. (stack or "")
    local addon = nil
    local fileLine = nil
    local fallbackAddon = nil
    local fallbackFileLine = nil

    for line in combined:gmatch("[^\r\n]+") do
        -- Skip GoblinProbe's own error handler frames so we blame the real caller
        if not line:find("GoblinProbe[/\\]Errors%.lua", 1) then
            local a = line:match("Interface[/\\]AddOns[/\\]([^/\\:\"%]]+)")
                or line:match("%[string \"@?Interface[/\\]AddOns[/\\]([^/\\:\"]+)")
            local fl = line:match("([^/\\:\"%[]+%.lua:%d+)")
            if a then
                if a:sub(1, 9) ~= "Blizzard_" then
                    if not addon then addon = a end
                    if not fileLine and fl then fileLine = fl end
                else
                    if not fallbackAddon then fallbackAddon = a end
                    if not fallbackFileLine and fl then fallbackFileLine = fl end
                end
            elseif not fileLine and fl then
                fileLine = fl
            end
        end
        if addon and fileLine then
            break
        end
    end

    if not addon then
        addon = fallbackAddon or (combined:find("Blizzard_", 1, true) and "Blizzard UI") or "Unknown"
    end
    if not fileLine then
        fileLine = fallbackFileLine or "unknown:0"
    end

    return addon, fileLine
end

local function ClassifyTags(msg, stack)
    local lower = ((msg or "") .. " " .. (stack or "")):lower()
    local tags = {}
    if lower:find("secret", 1, true) or lower:find("c_secrets", 1, true) then
        tags[#tags + 1] = "secret value"
    end
    if lower:find("taint", 1, true) or lower:find("blocked from an action", 1, true) or lower:find("forbidden", 1, true) then
        tags[#tags + 1] = "taint"
    end
    if lower:find("attempt to call global", 1, true) or lower:find("attempt to index global", 1, true) or lower:find("a nil value", 1, true) then
        tags[#tags + 1] = "nil global"
    end
    if lower:find("combat lockdown", 1, true) or lower:find("incombatlockdown", 1, true) or lower:find("during combat", 1, true) then
        tags[#tags + 1] = "combat lockdown"
    end
    return table.concat(tags, ", ")
end

local function NormalizeMsgSig(msg)
    local s = tostring(msg or "")
    -- Strip hex addresses and long numbers so identical errors deduplicate cleanly
    s = s:gsub("0x%x+", "0xADDR")
    s = s:gsub("table: %x+", "table: ADDR")
    if #s > 140 then
        s = s:sub(1, 140)
    end
    return s
end

local function RebuildIndex()
    errorByKey = {}
    local list = Core.DB().errors
    for i = 1, #list do
        local e = list[i]
        if e and e.key then
            errorByKey[e.key] = e
        end
    end
end

local function EvictIfFull(list)
    while #list >= MAX_UNIQUE_ERRORS do
        local oldestIdx = 1
        local oldestTime = list[1] and list[1].lastSeen or 0
        for i = 2, #list do
            local t = list[i] and list[i].lastSeen or 0
            if t < oldestTime then
                oldestTime = t
                oldestIdx = i
            end
        end
        local removed = table.remove(list, oldestIdx)
        if removed and removed.key then
            errorByKey[removed.key] = nil
        end
    end
end

function Errors.RecordError(rawMsg, rawStack, sourceTag)
    local msg = TrimString(Core.SafeToString(rawMsg), 500)
    local stack = TrimString(Core.SafeToString(rawStack or ""), MAX_STACK_LEN)
    local addon, fileLine = ExtractBlame(msg, stack)
    local sig = NormalizeMsgSig(msg)
    local key = addon .. "|" .. fileLine .. "|" .. sig
    local now = (type(time) == "function" and time()) or 0

    local list = Core.DB().errors
    local entry = errorByKey[key]
    if entry then
        entry.count = (entry.count or 1) + 1
        entry.lastSeen = now
        if stack ~= "" and (#(entry.stack or "") == 0) then
            entry.stack = stack
        end
    else
        EvictIfFull(list)
        entry = {
            key = key,
            addon = addon,
            fileLine = fileLine,
            message = msg,
            stack = stack,
            tags = ClassifyTags(msg, stack),
            source = sourceTag or "lua",
            count = 1,
            firstSeen = now,
            lastSeen = now,
        }
        list[#list + 1] = entry
        errorByKey[key] = entry
    end

    Errors.sessionErrorCount = Errors.sessionErrorCount + 1
    if ns.UI then
        if ns.UI.UpdatePill then ns.UI.UpdatePill() end
        if ns.UI.RefreshIfOpen then ns.UI.RefreshIfOpen() end
    end
end

function Errors.RecordTaint(kind, addonName, funcName)
    local a = Core.SafeToString(addonName or "Unknown")
    local f = Core.SafeToString(funcName or "unknown")
    local now = (type(time) == "function" and time()) or 0
    local log = Core.DB().taintLog
    log[#log + 1] = {
        kind = kind,
        addon = a,
        func = f,
        time = now,
    }
    while #log > MAX_TAINT_LOG do
        table.remove(log, 1)
    end
    Errors.sessionTaintCount = Errors.sessionTaintCount + 1
    if ns.UI then
        if ns.UI.UpdatePill then ns.UI.UpdatePill() end
        if ns.UI.RefreshIfOpen then ns.UI.RefreshIfOpen() end
    end
end

local function SafeCaptureError(errObj)
    if inHandler then return end
    inHandler = true
    local ok = pcall(function()
        local msg = Core.SafeToString(errObj)
        local stack = ""
        if type(debugstack) == "function" then
            local sok, st = pcall(debugstack, 3, 12, 6)
            if sok and type(st) == "string" then
                stack = st
            end
        end
        Errors.RecordError(msg, stack, "errorhandler")
    end)
    inHandler = false
    return ok
end

local function OnBugGrabberError(_, errTable)
    if inHandler then return end
    inHandler = true
    pcall(function()
        if type(errTable) == "table" then
            local msg = Core.SafeToString(errTable.message or "Lua Error")
            local stack = Core.SafeToString(errTable.stack or "")
            Errors.RecordError(msg, stack, "BugGrabber")
        end
    end)
    inHandler = false
end

local function IsBugGrabberPresent()
    if type(_G.BugGrabber) == "table" then return true end
    if Core.IsAddOnLoaded("BugGrabber") or Core.IsAddOnLoaded("!BugGrabber") then
        return true
    end
    return false
end

local function ImportBugGrabberStartupErrors(bg)
    if type(bg) ~= "table" or type(bg.GetDB) ~= "function" then return end
    local okDb, bgDb = pcall(bg.GetDB, bg)
    if not okDb or type(bgDb) ~= "table" then return end
    local sessionId = nil
    if type(bg.GetSessionId) == "function" then
        local okSid, sid = pcall(bg.GetSessionId, bg)
        if okSid then sessionId = sid end
    end
    for i = 1, #bgDb do
        local e = bgDb[i]
        if type(e) == "table" and (sessionId == nil or e.session == sessionId) then
            local msg = Core.SafeToString(e.message or "Lua Error")
            local stack = Core.SafeToString(e.stack or "")
            Errors.RecordError(msg, stack, "BugGrabber")
        end
    end
end

local function TryConnectBugGrabber()
    if bugGrabberConnected then return true end
    local bg = _G.BugGrabber
    if type(bg) ~= "table" then return false end

    if type(bg.RegisterCallback) == "function" then
        local ok = pcall(bg.RegisterCallback, Errors, "BugGrabber_BugGrabbed", OnBugGrabberError)
        if ok then
            bugGrabberConnected = true
            Errors.mode = "BugGrabber"
            ImportBugGrabberStartupErrors(bg)
            return true
        end
    end
    return false
end

local function InstallFallbackHandler()
    if handlerInstalled or bugGrabberConnected then return end
    if IsBugGrabberPresent() then
        -- BugGrabber is loaded (or loading); do not overwrite its seterrorhandler
        Errors.mode = "BugGrabber (pending)"
        return
    end
    if type(geterrorhandler) ~= "function" or type(seterrorhandler) ~= "function" then
        Errors.mode = "events-only"
        return
    end
    prevHandler = geterrorhandler()
    seterrorhandler(function(err)
        SafeCaptureError(err)
        if type(prevHandler) == "function" then
            pcall(prevHandler, err)
        end
    end)
    handlerInstalled = true
    Errors.mode = "standalone"
end

local function EnsureEventFrame()
    if eventsRegistered then return end
    eventsRegistered = true
    local ef = CreateFrame("Frame")
    ef:RegisterEvent("ADDON_LOADED")
    ef:RegisterEvent("LUA_WARNING")
    ef:RegisterEvent("ADDON_ACTION_BLOCKED")
    ef:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    ef:SetScript("OnEvent", function(_, event, arg1, arg2)
        if event == "ADDON_LOADED" then
            if not bugGrabberConnected and IsBugGrabberPresent() then
                TryConnectBugGrabber()
            end
        elseif event == "LUA_WARNING" then
            -- Avoid duplicate warning records when BugGrabber is already forwarding them
            if bugGrabberConnected then return end
            Errors.RecordError("LUA_WARNING: " .. Core.SafeToString(arg2 or arg1), "", "LUA_WARNING")
        elseif event == "ADDON_ACTION_BLOCKED" then
            Errors.RecordTaint("BLOCKED", arg1, arg2)
        elseif event == "ADDON_ACTION_FORBIDDEN" then
            Errors.RecordTaint("FORBIDDEN", arg1, arg2)
        end
    end)
end

function Errors.InitEarly()
    RebuildIndex()
    EnsureEventFrame()
    if IsBugGrabberPresent() then
        if not TryConnectBugGrabber() then
            Errors.mode = "BugGrabber (pending)"
        end
    else
        InstallFallbackHandler()
    end
end

function Errors.InitLogin()
    RebuildIndex()
    EnsureEventFrame()
    if IsBugGrabberPresent() then
        if not TryConnectBugGrabber() then
            Errors.mode = "BugGrabber (no callback)"
        end
    elseif not handlerInstalled then
        InstallFallbackHandler()
    end
end

function Errors.GetErrors()
    local list = Core.DB().errors
    local copy = {}
    for i = 1, #list do
        copy[i] = list[i]
    end
    table.sort(copy, function(a, b)
        return (a.lastSeen or 0) > (b.lastSeen or 0)
    end)
    return copy
end

function Errors.GetTaintLog()
    return Core.DB().taintLog
end

function Errors.ClearAll()
    local db = Core.DB()
    db.errors = {}
    db.taintLog = {}
    errorByKey = {}
    Errors.sessionErrorCount = 0
    Errors.sessionTaintCount = 0
    if ns.UI then
        if ns.UI.UpdatePill then ns.UI.UpdatePill() end
        if ns.UI.RefreshIfOpen then ns.UI.RefreshIfOpen() end
    end
end

function Errors.TrimSavedVariables()
    local db = Core.DB()
    while #db.errors > MAX_UNIQUE_ERRORS do
        table.remove(db.errors, 1)
    end
    for i = 1, #db.errors do
        local e = db.errors[i]
        if e then
            e.message = TrimString(e.message or "", 500)
            e.stack = TrimString(e.stack or "", MAX_STACK_LEN)
        end
    end
    while #db.taintLog > MAX_TAINT_LOG do
        table.remove(db.taintLog, 1)
    end
end

function Errors.BuildIssueReport(entry)
    local lines = {}
    lines[#lines + 1] = "### Bug Report (Anonymized via GoblinProbe v" .. ns.VERSION .. ")"
    lines[#lines + 1] = "- **Client Build**: `" .. Core.GetBuildString() .. "`"
    if entry then
        local ver = Core.GetAddOnMetadata(entry.addon, "Version") or "unknown"
        lines[#lines + 1] = "- **Addon**: `" .. tostring(entry.addon) .. "` (Version: `" .. tostring(ver) .. "`)"
        lines[#lines + 1] = "- **Location**: `" .. tostring(entry.fileLine) .. "`"
        lines[#lines + 1] = "- **Occurrences**: " .. tostring(entry.count or 1)
        if entry.tags and entry.tags ~= "" then
            lines[#lines + 1] = "- **Tags**: " .. entry.tags
        end
        lines[#lines + 1] = ""
        lines[#lines + 1] = "**Error Message:**"
        lines[#lines + 1] = "```text"
        lines[#lines + 1] = AnonymizeText(tostring(entry.message or ""))
        lines[#lines + 1] = "```"
        if entry.stack and entry.stack ~= "" then
            lines[#lines + 1] = "**Stack Trace:**"
            lines[#lines + 1] = "```text"
            lines[#lines + 1] = AnonymizeText(tostring(entry.stack))
            lines[#lines + 1] = "```"
        end
    else
        local errs = Errors.GetErrors()
        local taints = Errors.GetTaintLog()
        lines[#lines + 1] = "- **Error Catcher Mode**: `" .. tostring(Errors.mode) .. "`"
        lines[#lines + 1] = "- **CPU Profiler**: `" .. tostring(ns.Profiler and ns.Profiler.cpuStatusReason or "n/a") .. "`"
        lines[#lines + 1] = "- **Unique Errors**: " .. tostring(#errs) .. " | **Taint Events**: " .. tostring(#taints)
        lines[#lines + 1] = ""
        local limit = math.min(#errs, 5)
        for i = 1, limit do
            local e = errs[i]
            lines[#lines + 1] = string.format("%d. `%s` (%s) x%d: %s", i, e.addon, e.fileLine, e.count or 1, AnonymizeText(e.message))
        end
    end
    return table.concat(lines, "\n")
end
