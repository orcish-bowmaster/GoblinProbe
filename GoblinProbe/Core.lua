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
    if type(GoblinProbeDB.addonSets) ~= "table" then
        GoblinProbeDB.addonSets = {}
    end
    if type(GoblinProbeDB.addonSetOrder) ~= "table" then
        GoblinProbeDB.addonSetOrder = {}
    end
    return GoblinProbeDB
end

Core.GOBLIN_SUITE = {
    { name = "GoblinFrame",   slash = "/gf",       fn = "GoblinFrame_OnAddonCompartmentClick",   desc = "Unit Frames & HUD" },
    { name = "GoblinStacks",  slash = "/gstacks",  fn = "GoblinStacks_OnAddonCompartmentClick",  desc = "Consumables & Restock" },
    { name = "GoblinExpress", slash = "/gexpress", fn = "GoblinExpress_OnAddonCompartmentClick", desc = "Fast Mail & Inbox" },
    { name = "GoblinIntel",   slash = "/gintel",   fn = "GoblinIntel_OnAddonCompartmentClick",   desc = "Combat Log & XP" },
    { name = "GoblinProbe",   slash = "/gprobe",   fn = "GoblinProbe_OnAddonCompartmentClick",   desc = "Profiler & Errors" },
    { name = "GoblinMixer",   slash = "/gmix",     fn = "GoblinMixer_OnAddonCompartmentClick",   desc = "Audio & Presets" },
    { name = "GoblinKeys",    slash = "/gkeys",    fn = "GoblinKeys_OnAddonCompartmentClick",    desc = "Keybind Backups" },
    { name = "GoblinTempo",   slash = "/gtempo",   fn = "GoblinTempo_OnAddonCompartmentClick",   desc = "Cast & Swing Bar" },
    { name = "GoblinFocus",   slash = "/gfocus",   fn = "GoblinFocus_OnAddonCompartmentClick",   desc = "Target & Focus" },
    { name = "GoblinMeter",   slash = "/gmeter",   fn = "GoblinMeter_OnAddonCompartmentClick",   desc = "Damage Meter" },
}

function Core.GetAddOnStatus(addonName)
    local loaded = Core.IsAddOnLoaded(addonName)
    local exists = false
    local enabled = false
    local n = Core.GetNumAddOns()
    local charName = (type(UnitName) == "function" and UnitName("player")) or nil
    for i = 1, n do
        local nm = Core.GetAddOnName(i)
        if nm == addonName then
            exists = true
            if C_AddOns and type(C_AddOns.GetAddOnEnableState) == "function" then
                local ok, st = pcall(C_AddOns.GetAddOnEnableState, addonName, charName)
                if ok and type(st) == "number" then
                    enabled = (st > 0)
                end
            else
                enabled = loaded
            end
            break
        end
    end
    return exists, loaded, enabled
end

function Core.OpenGoblinAddon(entry)
    if not entry then return end
    if entry.name == ADDON_NAME then
        ns.Print("GoblinProbe is already open.")
        return
    end
    if not Core.IsAddOnLoaded(entry.name) then
        ns.Print(entry.name .. " is not loaded. Enable it in AddOns or an Addon Set.")
        return
    end
    local fn = entry.fn and _G[entry.fn]
    if type(fn) == "function" then
        pcall(fn)
        return
    end
    ns.Print("Use " .. tostring(entry.slash) .. " to open " .. tostring(entry.name) .. ".")
end

function Core.SaveAddonSet(setName)
    local name = tostring(setName or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        ns.Print("Enter a name for the Addon Set first.")
        return false
    end
    local db = EnsureDB()
    local list = {}
    local n = Core.GetNumAddOns()
    local charName = (type(UnitName) == "function" and UnitName("player")) or nil
    for i = 1, n do
        local nm = Core.GetAddOnName(i)
        if type(nm) == "string" and nm ~= "" and not nm:match("^Blizzard_") then
            local isOn = false
            if C_AddOns and type(C_AddOns.GetAddOnEnableState) == "function" then
                local ok, st = pcall(C_AddOns.GetAddOnEnableState, nm, charName)
                if ok and type(st) == "number" and st > 0 then
                    isOn = true
                end
            elseif Core.IsAddOnLoaded(nm) then
                isOn = true
            end
            if isOn then
                list[#list + 1] = nm
            end
        end
    end
    if not db.addonSets[name] then
        db.addonSetOrder[#db.addonSetOrder + 1] = name
    end
    db.addonSets[name] = {
        addons = list,
        count = #list,
        ts = (type(GetServerTime) == "function" and GetServerTime()) or 0,
    }
    ns.Print(string.format("Saved Addon Set '%s' (%d enabled addons).", name, #list))
    return true
end

function Core.ApplyAddonSet(setName)
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("Cannot switch Addon Sets during combat.")
        return false
    end
    local db = EnsureDB()
    local rec = db.addonSets[setName]
    if not rec or type(rec.addons) ~= "table" then
        ns.Print("Addon Set not found: " .. tostring(setName))
        return false
    end
    if not (C_AddOns and type(C_AddOns.EnableAddOn) == "function" and type(C_AddOns.DisableAddOn) == "function") then
        ns.Print("C_AddOns enable/disable API unavailable.")
        return false
    end
    local keep = {}
    for i = 1, #rec.addons do
        keep[rec.addons[i]] = true
    end
    keep[ADDON_NAME] = true -- Always keep GoblinProbe enabled
    local n = Core.GetNumAddOns()
    for i = 1, n do
        local nm = Core.GetAddOnName(i)
        if type(nm) == "string" and nm ~= "" and not nm:match("^Blizzard_") then
            if keep[nm] then
                pcall(C_AddOns.EnableAddOn, nm)
            else
                pcall(C_AddOns.DisableAddOn, nm)
            end
        end
    end
    ns.Print("Applying Addon Set '" .. tostring(setName) .. "' and reloading UI...")
    if type(ReloadUI) == "function" then
        ReloadUI()
    end
    return true
end

function Core.DeleteAddonSet(setName)
    local db = EnsureDB()
    if not db.addonSets[setName] then return false end
    db.addonSets[setName] = nil
    for i = #db.addonSetOrder, 1, -1 do
        if db.addonSetOrder[i] == setName then
            table.remove(db.addonSetOrder, i)
        end
    end
    ns.Print("Deleted Addon Set '" .. tostring(setName) .. "'.")
    return true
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
