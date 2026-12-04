local ADDON_NAME, ns = ...

--[[============================================================================
  GoblinProbe v0.1.0 - Core.lua
  ----------------------------------------------------------------------------
  Database defaults, safe runtime helpers, modern C_AddOns wrappers, and
  event bootstrap. Zero deprecated globals, zero pairs().
============================================================================]]

ns.ADDON_NAME = ADDON_NAME
ns.VERSION = "0.1.0"

local Core = {}
ns.Core = Core

local DEFAULTS = {
    frameScale = 1.0,
    hitchThresholdMs = 10,
    bgMemoryEnabled = false,
    pill = {
        enabled = true,
        hideWhenHealthy = true,
        point = nil,
        x = nil,
        y = nil,
    },
    errors = {},
    taintLog = {},
}

function ns.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd100[GoblinProbe]|r " .. tostring(msg))
    end
end

function Core.GetBuildString()
    if type(GetBuildInfo) == "function" then
        local ver, build, dateStr, toc = GetBuildInfo()
        return string.format("%s.%s (TOC %s, %s)", tostring(ver or "?"), tostring(build or "?"), tostring(toc or "?"), tostring(dateStr or "?"))
    end
    return "unknown"
end

function Core.IsSecret(val)
    if type(issecretvalue) == "function" then
        local ok, res = pcall(issecretvalue, val)
        if ok and res then return true end
    end
    return false
end

function Core.SafeToString(val)
    if Core.IsSecret(val) then
        return "<secret>"
    end
    local ok, s = pcall(tostring, val)
    if ok and type(s) == "string" then
        return s
    end
    return "<unprintable>"
end

function Core.GetNumAddOns()
    if C_AddOns and type(C_AddOns.GetNumAddOns) == "function" then
        return C_AddOns.GetNumAddOns() or 0
    end
    return 0
end

function Core.GetAddOnName(index)
    if C_AddOns and type(C_AddOns.GetAddOnInfo) == "function" then
        local name = C_AddOns.GetAddOnInfo(index)
        return name
    end
    return nil
end

function Core.IsAddOnLoaded(name)
    if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function" then
        local loaded = C_AddOns.IsAddOnLoaded(name)
        return loaded and true or false
    end
    return false
end

function Core.GetAddOnMetadata(name, field)
    if C_AddOns and type(C_AddOns.GetAddOnMetadata) == "function" then
        local ok, val = pcall(C_AddOns.GetAddOnMetadata, name, field)
        if ok and val and val ~= "" then
            return val
        end
    end
    return nil
end

local function EnsureDB()
    if type(GoblinProbeDB) ~= "table" then
        GoblinProbeDB = {}
    end
    if type(GoblinProbeDB.frameScale) ~= "number" then
        GoblinProbeDB.frameScale = DEFAULTS.frameScale
    end
    if type(GoblinProbeDB.hitchThresholdMs) ~= "number" then
        GoblinProbeDB.hitchThresholdMs = DEFAULTS.hitchThresholdMs
    end
    if type(GoblinProbeDB.bgMemoryEnabled) ~= "boolean" then
        GoblinProbeDB.bgMemoryEnabled = DEFAULTS.bgMemoryEnabled
    end
    if type(GoblinProbeDB.pill) ~= "table" then
        GoblinProbeDB.pill = {}
    end
    if type(GoblinProbeDB.pill.enabled) ~= "boolean" then
        GoblinProbeDB.pill.enabled = DEFAULTS.pill.enabled
    end
    if type(GoblinProbeDB.pill.hideWhenHealthy) ~= "boolean" then
        GoblinProbeDB.pill.hideWhenHealthy = DEFAULTS.pill.hideWhenHealthy
    end
    if type(GoblinProbeDB.errors) ~= "table" then
        GoblinProbeDB.errors = {}
    end
    if type(GoblinProbeDB.taintLog) ~= "table" then
        GoblinProbeDB.taintLog = {}
    end
    return GoblinProbeDB
end

function Core.DB()
    return EnsureDB()
end

local bootFrame = CreateFrame("Frame")
bootFrame:RegisterEvent("ADDON_LOADED")
bootFrame:RegisterEvent("PLAYER_LOGIN")
bootFrame:RegisterEvent("PLAYER_LOGOUT")

bootFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        EnsureDB()
        if ns.Errors and ns.Errors.InitEarly then
            ns.Errors.InitEarly()
        end
    elseif event == "PLAYER_LOGIN" then
        EnsureDB()
        if ns.Errors and ns.Errors.InitLogin then
            ns.Errors.InitLogin()
        end
        if ns.Profiler and ns.Profiler.Init then
            ns.Profiler.Init()
        end
        if ns.UI and ns.UI.Init then
            ns.UI.Init()
        end
    elseif event == "PLAYER_LOGOUT" then
        if ns.Errors and ns.Errors.TrimSavedVariables then
            ns.Errors.TrimSavedVariables()
        end
    end
end)
