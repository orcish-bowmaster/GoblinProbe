local _, ns = ...

--[[============================================================================
  GoblinProbe v0.1.0 - UI.lua
  ----------------------------------------------------------------------------
  Obsidian / tarnished-gold / crimson-accent 3-tab window (/gprobe), silent
  alert pill, pre-highlighted Copy Report EditBox, Blizzard Settings panel,
  and AddonCompartment launcher. Zero pairs().
============================================================================]]

local UI = {}
ns.UI = UI

local Core = ns.Core
local Profiler = ns.Profiler
local Errors = ns.Errors

local MAIN_W, MAIN_H = 680, 560
local ROW_COUNT = 13

local frame
local pill
local reportPopup
local activeTab = 1
local selectedErrorIndex = 1
local errScrollOffset = 0

local tabBtns = {}
local tabPanels = {}
local cpuRows = {}
local memRows = {}
local errRows = {}
local suiteRows = {}
local setRows = {}
local setNameBox
local setScrollOffset = 0

local cpuStatusText
local memStatusText
local errStatusText
local errDetailText
local bgMemCheck

-- ---- Styling Helpers (matching GoblinFrame) ----

local function MakeCard(parent, w, h)
    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    card:SetSize(w, h)
    card:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    card:SetBackdropColor(0.10, 0.088, 0.070, 0.90)
    card:SetBackdropBorderColor(0.32, 0.26, 0.16, 0.95)
    return card
end

local function MakeButton(parent, width, height, text, onClick, isPrimary)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetHeight(height)
    b:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", 0, 0)
    b.labelFs = fs
    b.isPrimary = isPrimary and true or false
    b.minWidth = width

    local function ApplyVisual(self, hovered)
        if not self:IsEnabled() then
            self:SetBackdropColor(0.11, 0.10, 0.085, 0.65)
            self:SetBackdropBorderColor(0.28, 0.24, 0.17, 0.65)
            self.labelFs:SetTextColor(0.50, 0.46, 0.39, 1)
        elseif self.isPrimary then
            if hovered then
                self:SetBackdropColor(0.46, 0.14, 0.11, 0.98)
                self:SetBackdropBorderColor(0.86, 0.68, 0.30, 1)
            else
                self:SetBackdropColor(0.36, 0.10, 0.08, 0.96)
                self:SetBackdropBorderColor(0.68, 0.50, 0.22, 0.98)
            end
            self.labelFs:SetTextColor(1.0, 0.85, 0.28, 1)
        else
            if hovered then
                self:SetBackdropColor(0.20, 0.17, 0.13, 0.98)
                self:SetBackdropBorderColor(0.72, 0.58, 0.30, 1)
            else
                self:SetBackdropColor(0.14, 0.12, 0.095, 0.95)
                self:SetBackdropBorderColor(0.38, 0.31, 0.19, 0.95)
            end
            self.labelFs:SetTextColor(0.92, 0.89, 0.82, 1)
        end
    end

    function b:SetText(str)
        self.labelFs:SetText(str or "")
        local w = math.ceil(self.labelFs:GetStringWidth() or 0)
        self:SetWidth(math.max(self.minWidth, w + 20))
    end

    b:SetScript("OnEnter", function(self) ApplyVisual(self, true) end)
    b:SetScript("OnLeave", function(self) ApplyVisual(self, false) end)
    if onClick then
        b:SetScript("OnClick", onClick)
    end
    b:SetText(text)
    ApplyVisual(b, false)
    return b
end

-- ---- Copy Report Popup (Pre-highlighted EditBox) ----

function UI.ShowReportPopup(title, bodyText)
    if not reportPopup then
        reportPopup = CreateFrame("Frame", "GoblinProbeReportPopup", UIParent, "BackdropTemplate")
        reportPopup:SetSize(560, 380)
        reportPopup:SetPoint("CENTER")
        reportPopup:SetFrameStrata("DIALOG")
        reportPopup:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        reportPopup:SetBackdropColor(0.075, 0.065, 0.052, 0.98)
        reportPopup:SetBackdropBorderColor(0.55, 0.44, 0.22, 1)
        reportPopup:EnableMouse(true)
        reportPopup:SetMovable(true)
        reportPopup:RegisterForDrag("LeftButton")
        reportPopup:SetScript("OnDragStart", reportPopup.StartMoving)
        reportPopup:SetScript("OnDragStop", reportPopup.StopMovingOrSizing)

        local t = reportPopup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t:SetPoint("TOPLEFT", 14, -12)
        reportPopup.titleFs = t

        local closeBtn = MakeButton(reportPopup, 64, 22, "Close", function()
            reportPopup:Hide()
        end)
        closeBtn:SetPoint("TOPRIGHT", -12, -10)

        local sf = CreateFrame("ScrollFrame", "GoblinProbeReportScroll", reportPopup, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 14, -40)
        sf:SetPoint("BOTTOMRIGHT", -34, 42)

        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true)
        eb:SetAutoFocus(true)
        eb:SetFontObject(ChatFontNormal)
        eb:SetWidth(500)
        eb:SetScript("OnEscapePressed", function() reportPopup:Hide() end)
        sf:SetScrollChild(eb)
        reportPopup.editBox = eb

        local hint = reportPopup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hint:SetPoint("BOTTOMLEFT", 14, 14)
        hint:SetText("|cff9f9480Press Ctrl+C to copy. Zero character or realm names included.|r")
    end

    reportPopup.titleFs:SetText(title or "|cffffd100GoblinProbe Report|r")
    reportPopup.editBox:SetText(bodyText or "")
    reportPopup:Show()
    reportPopup.editBox:SetFocus()
    reportPopup.editBox:HighlightText()
end

-- ---- Silent Alert Pill ----

function UI.UpdatePill()
    local db = Core.DB()
    if not db.pill.enabled then
        if pill then pill:Hide() end
        return
    end

    if not pill then
        pill = CreateFrame("Button", "GoblinProbePill", UIParent, "BackdropTemplate")
        pill:SetSize(130, 22)
        pill:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        pill:SetBackdropColor(0.08, 0.07, 0.055, 0.92)
        pill:SetBackdropBorderColor(0.45, 0.36, 0.20, 0.95)
        pill:SetMovable(true)
        pill:EnableMouse(true)
        pill:RegisterForDrag("LeftButton")
        pill:SetScript("OnDragStart", pill.StartMoving)
        pill:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local p, _, _, x, y = self:GetPoint()
            db.pill.point, db.pill.x, db.pill.y = p, math.floor(x + 0.5), math.floor(y + 0.5)
        end)
        pill:SetScript("OnClick", function()
            if Errors.sessionErrorCount > 0 or Errors.sessionTaintCount > 0 then
                activeTab = 3
            elseif Profiler.lastHitchAddon then
                activeTab = 1
            end
            UI.Show()
        end)

        local fs = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("CENTER", 0, 0)
        pill.fs = fs

        if db.pill.point and db.pill.x and db.pill.y then
            pill:SetPoint(db.pill.point, UIParent, db.pill.point, db.pill.x, db.pill.y)
        else
            pill:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 110, -10)
        end
    end

    local errs = Errors.sessionErrorCount
    local taints = Errors.sessionTaintCount
    local hitchAddon = Profiler.lastHitchAddon

    if errs > 0 or taints > 0 then
        pill:SetBackdropBorderColor(0.85, 0.25, 0.20, 1)
        pill.fs:SetText(string.format("|cffff5555! %d Err / %d Taint|r", errs, taints))
        pill:SetWidth(math.max(120, math.ceil(pill.fs:GetStringWidth() or 0) + 18))
        pill:Show()
    elseif hitchAddon then
        pill:SetBackdropBorderColor(0.88, 0.65, 0.20, 1)
        pill.fs:SetText(string.format("|cffffd100! Hitch: %s >%dms|r", hitchAddon:sub(1, 14), Profiler.lastHitchSeverityMs))
        pill:SetWidth(math.max(130, math.ceil(pill.fs:GetStringWidth() or 0) + 18))
        pill:Show()
    elseif not db.pill.hideWhenHealthy then
        pill:SetBackdropBorderColor(0.32, 0.26, 0.16, 0.9)
        pill.fs:SetText("|cff88dd88Doc: Healthy|r")
        pill:SetWidth(104)
        pill:Show()
    else
        pill:Hide()
    end
end

-- ---- Tab Switching & Refresh ----

local function SelectTab(idx)
    activeTab = idx
    if Profiler and Profiler.SetActiveTab then
        Profiler.SetActiveTab(idx)
    end
    for i = 1, 4 do
        if tabPanels[i] then
            if i == idx then tabPanels[i]:Show() else tabPanels[i]:Hide() end
        end
        if tabBtns[i] then
            tabBtns[i].isPrimary = (i == idx)
            if i == idx then
                tabBtns[i]:SetBackdropColor(0.36, 0.10, 0.08, 0.96)
                tabBtns[i]:SetBackdropBorderColor(0.68, 0.50, 0.22, 0.98)
                tabBtns[i].labelFs:SetTextColor(1.0, 0.85, 0.28, 1)
            else
                tabBtns[i]:SetBackdropColor(0.14, 0.12, 0.095, 0.95)
                tabBtns[i]:SetBackdropBorderColor(0.38, 0.31, 0.19, 0.95)
                tabBtns[i].labelFs:SetTextColor(0.92, 0.89, 0.82, 1)
            end
        end
    end
    UI.Refresh()
end

function UI.Refresh()
    if not frame or not frame:IsShown() then return end

    -- Tab 1: CPU & Hitches
    if activeTab == 1 then
        if Profiler.cpuAvailable then
            cpuStatusText:SetText("|cff88dd88" .. Profiler.cpuStatusReason .. "|r  |cff9f9480(Hitch counts are per-sample deltas from CountTimeOver*Ms)|r")
            local rows = Profiler.GetCPURows()
            for i = 1, ROW_COUNT do
                local r = cpuRows[i]
                local d = rows[i]
                if d then
                    r.nameFs:SetText(d.name)
                    r.avgFs:SetText(string.format("%.2f ms", d.recentMs))
                    r.encFs:SetText(string.format("%.2f ms", d.encounterMs))
                    r.peakFs:SetText(string.format("%.2f ms", d.peakMs))
                    local hColor = (d.sessionOver50 > 0 and "|cffff5555") or (d.sessionOver10 > 0 and "|cffffd100") or "|cffcccccc"
                    r.hitchFs:SetText(string.format("%s%d / %d / %d|r", hColor, d.sessionOver5, d.sessionOver10, d.sessionOver50))
                    r:Show()
                else
                    r:Hide()
                end
            end
        else
            cpuStatusText:SetText("|cffff7755" .. Profiler.cpuStatusReason .. "|r")
            for i = 1, ROW_COUNT do cpuRows[i]:Hide() end
        end
    end

    -- Tab 2: Memory & Leaks
    if activeTab == 2 then
        local totalMB = Profiler.GetTotalMemoryKB() / 1024
        local combatNote = (InCombatLockdown and InCombatLockdown()) and " |cffff6644(Paused in combat)|r" or ""
        memStatusText:SetText(string.format("Total AddOn RAM: |cffffd100%.2f MB|r  |  GC Troughs Observed: |cff88ccff%d|r%s", totalMB, Profiler.gcCycleCount, combatNote))
        if bgMemCheck then
            bgMemCheck:SetChecked(Core.DB().bgMemoryEnabled)
        end
        local rows = Profiler.GetMemoryRows()
        for i = 1, ROW_COUNT do
            local r = memRows[i]
            local d = rows[i]
            if d then
                r.nameFs:SetText(d.name)
                r.memFs:SetText(string.format("%.2f MB", (d.memKB or 0) / 1024))
                local rate = d.allocRateKBps or 0
                local rColor = d.isHighAlloc and "|cffff8844" or "|cffcccccc"
                r.rateFs:SetText(string.format("%s%+.1f KB/s|r", rColor, rate))
                if d.snapDeltaKB ~= nil then
                    r.snapFs:SetText(string.format("%+.0f KB", d.snapDeltaKB))
                else
                    r.snapFs:SetText("|cff777777--|r")
                end
                if d.isGrowingTrough then
                    r.flagFs:SetText("|cffff5555Growing Trough|r")
                elseif d.isHighAlloc then
                    r.flagFs:SetText("|cffffbb44High Alloc Rate|r")
                else
                    r.flagFs:SetText("|cff77aa77Normal|r")
                end
                r:Show()
            else
                r:Hide()
            end
        end
    end

    -- Tab 3: Lua Errors & Taint
    if activeTab == 3 then
        local errs = Errors.GetErrors()
        local taints = Errors.GetTaintLog()
        errStatusText:SetText(string.format("Catcher: |cffffd100%s|r  |  Unique Errors: |cffff6666%d|r / 200  |  Taint Events: |cffffbb44%d|r", Errors.mode, #errs, #taints))
        if selectedErrorIndex > #errs then selectedErrorIndex = math.max(1, #errs) end
        local maxErrOff = math.max(0, #errs - 8)
        if errScrollOffset > maxErrOff then errScrollOffset = maxErrOff end
        if errScrollOffset < 0 then errScrollOffset = 0 end

        for i = 1, 8 do
            local r = errRows[i]
            local idx = i + errScrollOffset
            local e = errs[idx]
            if e then
                r.errIndex = idx
                local selPrefix = (idx == selectedErrorIndex) and "|cffffd100> |r" or ""
                r.labelFs:SetText(string.format("%s|cffff8866[%dx]|r |cffffd100%s|r (%s) %s", selPrefix, e.count or 1, e.addon, e.fileLine, (e.tags ~= "" and ("[" .. e.tags .. "]") or "")))
                local oneLineMsg = (e.message or ""):gsub("[\r\n]+", " ")
                r.msgFs:SetText(oneLineMsg:sub(1, 92))
                r:Show()
            else
                r.errIndex = nil
                r:Hide()
            end
        end

        local sel = errs[selectedErrorIndex]
        if sel then
            errDetailText:SetText(string.format("|cffffd100%s|r (%s) x%d\n%s\n|cff9f9480%s|r", sel.addon, sel.fileLine, sel.count or 1, sel.message or "", (sel.stack or ""):sub(1, 360)))
        elseif #taints > 0 then
            local lastT = taints[#taints]
            errDetailText:SetText(string.format("|cffffbb44Last Taint (%s):|r Addon %s blocked on %s", lastT.kind, lastT.addon, lastT.func))
        else
            errDetailText:SetText("|cff88dd88No Lua errors or taint events recorded.|r")
        end
    end

    -- Tab 4: GoblinWorks Hub & Addon Sets
    if activeTab == 4 then
        for i = 1, #Core.GOBLIN_SUITE do
            local entry = Core.GOBLIN_SUITE[i]
            local r = suiteRows[i]
            if r and entry then
                local exists, loaded, enabled = Core.GetAddOnStatus(entry.name)
                local badge
                if loaded then
                    badge = "|cff88ee88Loaded|r"
                elseif exists and enabled then
                    badge = "|cffffd100Reload|r"
                elseif exists then
                    badge = "|cff888888Disabled|r"
                else
                    badge = "|cff555555Not Installed|r"
                end
                r.nameFs:SetText(string.format("|cffffd100%s|r  %s", entry.name, badge))
                r.descFs:SetText("|cff9f9480" .. entry.desc .. " (" .. entry.slash .. ")|r")
                if r.openBtn then
                    if loaded and entry.name ~= ns.ADDON_NAME then
                        r.openBtn:Enable()
                        r.openBtn:SetAlpha(1.0)
                    else
                        r.openBtn:Disable()
                        r.openBtn:SetAlpha(0.45)
                    end
                end
            end
        end

        local db = Core.DB()
        local order = db.addonSetOrder or {}
        local maxOff = math.max(0, #order - 5)
        if setScrollOffset > maxOff then setScrollOffset = maxOff end
        if setScrollOffset < 0 then setScrollOffset = 0 end
        for i = 1, 5 do
            local r = setRows[i]
            local sName = order[i + setScrollOffset]
            local rec = sName and db.addonSets[sName]
            if sName and rec then
                r.setName = sName
                r.nameFs:SetText(string.format("|cffffd100%s|r  |cff9f9480(%d addons)|r", sName, rec.count or #(rec.addons or {})))
                r:Show()
            else
                r.setName = nil
                r:Hide()
            end
        end
    end
end

function UI.RefreshIfOpen()
    if frame and frame:IsShown() then
        UI.Refresh()
    end
end

local function BuildMainWindow()
    frame = CreateFrame("Frame", "GoblinProbeMainFrame", UIParent, "BackdropTemplate")
    frame:SetSize(MAIN_W, MAIN_H)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    frame:SetBackdropColor(0.075, 0.065, 0.052, 0.96)
    frame:SetBackdropBorderColor(0.42, 0.34, 0.20, 0.95)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetScript("OnShow", function()
        Profiler.SetWindowOpen(true)
        UI.Refresh()
    end)
    frame:SetScript("OnHide", function()
        Profiler.SetWindowOpen(false)
    end)

    -- Header
    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24)
    icon:SetPoint("TOPLEFT", 14, -12)
    icon:SetTexture("Interface\\AddOns\\GoblinProbe\\Media\\GoblinProbe")

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText("|cffffd100GoblinProbe|r |cff9f9480v" .. ns.VERSION .. "|r")

    local closeBtn = MakeButton(frame, 26, 22, "X", function() frame:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -12, -12)

    local reportBtn = MakeButton(frame, 110, 22, "Copy Report", function()
        local errs = Errors.GetErrors()
        local entry = (activeTab == 3) and errs[selectedErrorIndex] or nil
        UI.ShowReportPopup("|cffffd100GoblinProbe Anonymized Report|r", Errors.BuildIssueReport(entry))
    end)
    reportBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)

    -- Tabs
    local tabNames = { "CPU & Hitches", "Memory & Leaks", "Errors & Taint", "Hub & Sets" }
    for i = 1, 4 do
        local tb = MakeButton(frame, 114, 24, tabNames[i], function() SelectTab(i) end, i == 1)
        if i == 1 then
            tb:SetPoint("TOPLEFT", 14, -46)
        else
            tb:SetPoint("LEFT", tabBtns[i - 1], "RIGHT", 6, 0)
        end
        tabBtns[i] = tb

        local p = MakeCard(frame, MAIN_W - 28, MAIN_H - 92)
        p:SetPoint("TOPLEFT", 14, -78)
        tabPanels[i] = p
    end

    -- ---- TAB 1: CPU & Hitches ----
    local p1 = tabPanels[1]
    cpuStatusText = p1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cpuStatusText:SetPoint("TOPLEFT", 12, -10)

    local resetHitchBtn = MakeButton(p1, 96, 22, "Reset Hitches", function()
        Profiler.ResetHitchAlerts()
        UI.UpdatePill()
        UI.Refresh()
    end)
    resetHitchBtn:SetPoint("TOPRIGHT", -10, -8)

    local hAddon = p1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hAddon:SetPoint("TOPLEFT", 12, -36)
    hAddon:SetWidth(205)
    hAddon:SetJustifyH("LEFT")
    hAddon:SetText("Addon")

    local hAvg = p1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hAvg:SetPoint("TOPLEFT", 222, -36)
    hAvg:SetWidth(80)
    hAvg:SetJustifyH("RIGHT")
    hAvg:SetText("Recent Avg")

    local hEnc = p1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hEnc:SetPoint("TOPLEFT", 307, -36)
    hEnc:SetWidth(80)
    hEnc:SetJustifyH("RIGHT")
    hEnc:SetText("Encounter")

    local hPeak = p1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hPeak:SetPoint("TOPLEFT", 392, -36)
    hPeak:SetWidth(80)
    hPeak:SetJustifyH("RIGHT")
    hPeak:SetText("Peak")

    local hHitch = p1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hHitch:SetPoint("TOPLEFT", 482, -36)
    hHitch:SetWidth(150)
    hHitch:SetJustifyH("RIGHT")
    hHitch:SetText("Hitches (>5/>10/>50ms)")

    for i = 1, ROW_COUNT do
        local row = CreateFrame("Frame", nil, p1)
        row:SetSize(MAIN_W - 52, 26)
        row:SetPoint("TOPLEFT", 12, -56 - (i - 1) * 28)

        row.nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.nameFs:SetPoint("LEFT", 0, 0)
        row.nameFs:SetWidth(205)
        row.nameFs:SetJustifyH("LEFT")

        row.avgFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.avgFs:SetPoint("LEFT", 210, 0)
        row.avgFs:SetWidth(80)
        row.avgFs:SetJustifyH("RIGHT")

        row.encFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.encFs:SetPoint("LEFT", 295, 0)
        row.encFs:SetWidth(80)
        row.encFs:SetJustifyH("RIGHT")

        row.peakFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.peakFs:SetPoint("LEFT", 380, 0)
        row.peakFs:SetWidth(80)
        row.peakFs:SetJustifyH("RIGHT")

        row.hitchFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.hitchFs:SetPoint("LEFT", 475, 0)
        row.hitchFs:SetWidth(140)
        row.hitchFs:SetJustifyH("RIGHT")

        cpuRows[i] = row
    end

    -- ---- TAB 2: Memory & Leaks ----
    local p2 = tabPanels[2]
    memStatusText = p2:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    memStatusText:SetPoint("TOPLEFT", 12, -10)

    local snapBtn = MakeButton(p2, 110, 22, "Take Snapshot", function()
        Profiler.TakeSnapshot()
        UI.Refresh()
    end, true)
    snapBtn:SetPoint("TOPRIGHT", -10, -8)

    bgMemCheck = CreateFrame("CheckButton", nil, p2, "UICheckButtonTemplate")
    bgMemCheck:SetSize(22, 22)
    bgMemCheck:SetPoint("BOTTOMLEFT", 10, 8)
    bgMemCheck:SetScript("OnClick", function(self)
        Core.DB().bgMemoryEnabled = self:GetChecked() and true or false
    end)
    local bgLbl = p2:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bgLbl:SetPoint("LEFT", bgMemCheck, "RIGHT", 4, 0)
    bgLbl:SetText("Allow 30s background memory sampling (out of combat only)")

    local h2 = p2:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h2:SetPoint("TOPLEFT", 12, -36)
    h2:SetText("Addon                                        Current RAM     Alloc Rate      Snap Delta      Status")

    for i = 1, ROW_COUNT do
        local row = CreateFrame("Frame", nil, p2)
        row:SetSize(MAIN_W - 52, 26)
        row:SetPoint("TOPLEFT", 12, -56 - (i - 1) * 27)

        row.nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.nameFs:SetPoint("LEFT", 0, 0)
        row.nameFs:SetWidth(205)
        row.nameFs:SetJustifyH("LEFT")

        row.memFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.memFs:SetPoint("LEFT", 210, 0)
        row.memFs:SetWidth(85)
        row.memFs:SetJustifyH("RIGHT")

        row.rateFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.rateFs:SetPoint("LEFT", 300, 0)
        row.rateFs:SetWidth(90)
        row.rateFs:SetJustifyH("RIGHT")

        row.snapFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.snapFs:SetPoint("LEFT", 395, 0)
        row.snapFs:SetWidth(85)
        row.snapFs:SetJustifyH("RIGHT")

        row.flagFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.flagFs:SetPoint("LEFT", 495, 0)
        row.flagFs:SetWidth(120)
        row.flagFs:SetJustifyH("RIGHT")

        memRows[i] = row
    end

    -- ---- TAB 3: Lua Errors & Taint ----
    local p3 = tabPanels[3]
    p3:EnableMouseWheel(true)
    p3:SetScript("OnMouseWheel", function(_, delta)
        errScrollOffset = math.max(0, errScrollOffset + (delta > 0 and -2 or 2))
        UI.Refresh()
    end)

    errStatusText = p3:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    errStatusText:SetPoint("TOPLEFT", 12, -10)

    local clearBtn = MakeButton(p3, 86, 22, "Clear All", function()
        Profiler.ResetHitchAlerts()
        Errors.ClearAll()
    end)
    clearBtn:SetPoint("TOPRIGHT", -10, -8)

    local errDnBtn = MakeButton(p3, 36, 22, "Dn", function()
        errScrollOffset = errScrollOffset + 4
        UI.Refresh()
    end)
    errDnBtn:SetPoint("RIGHT", clearBtn, "LEFT", -6, 0)

    local errUpBtn = MakeButton(p3, 36, 22, "Up", function()
        errScrollOffset = math.max(0, errScrollOffset - 4)
        UI.Refresh()
    end)
    errUpBtn:SetPoint("RIGHT", errDnBtn, "LEFT", -4, 0)

    for i = 1, 8 do
        local row = CreateFrame("Button", nil, p3, "BackdropTemplate")
        row:SetSize(MAIN_W - 52, 34)
        row:SetPoint("TOPLEFT", 12, -38 - (i - 1) * 36)
        row:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        row:SetBackdropColor(0.13, 0.11, 0.085, 0.85)
        row:SetBackdropBorderColor(0.28, 0.22, 0.14, 0.8)
        row:SetScript("OnClick", function(self)
            if self.errIndex then
                selectedErrorIndex = self.errIndex
                UI.Refresh()
            end
        end)

        row.labelFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.labelFs:SetPoint("TOPLEFT", 6, -4)
        row.labelFs:SetWidth(MAIN_W - 66)
        row.labelFs:SetJustifyH("LEFT")
        row.labelFs:SetWordWrap(false)
        if row.labelFs.SetMaxLines then row.labelFs:SetMaxLines(1) end

        row.msgFs = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.msgFs:SetPoint("BOTTOMLEFT", 6, 4)
        row.msgFs:SetWidth(MAIN_W - 66)
        row.msgFs:SetJustifyH("LEFT")
        row.msgFs:SetWordWrap(false)
        if row.msgFs.SetMaxLines then row.msgFs:SetMaxLines(1) end

        errRows[i] = row
    end

    local detailCard = MakeCard(p3, MAIN_W - 52, 126)
    detailCard:SetPoint("BOTTOMLEFT", 12, 10)
    errDetailText = detailCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    errDetailText:SetPoint("TOPLEFT", 8, -8)
    errDetailText:SetPoint("BOTTOMRIGHT", -8, 8)
    errDetailText:SetJustifyH("LEFT")
    errDetailText:SetJustifyV("TOP")

    -- ---- TAB 4: GoblinWorks Hub & Addon Sets ----
    local p4 = tabPanels[4]
    local hubHdr = p4:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hubHdr:SetPoint("TOPLEFT", 12, -10)
    hubHdr:SetText("|cffffd100GoblinWorks Suite Launcher|r  |cff9f9480(1-click open any loaded GoblinWorks addon)|r")

    local colW = 308
    for i = 1, #Core.GOBLIN_SUITE do
        local entry = Core.GOBLIN_SUITE[i]
        local col = (i <= 5) and 0 or 1
        local rowIdx = (i <= 5) and i or (i - 5)
        local row = CreateFrame("Frame", nil, p4, "BackdropTemplate")
        row:SetSize(colW, 38)
        row:SetPoint("TOPLEFT", 12 + col * (colW + 12), -32 - (rowIdx - 1) * 42)
        row:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        row:SetBackdropColor(0.13, 0.11, 0.085, 0.85)
        row:SetBackdropBorderColor(0.28, 0.22, 0.14, 0.80)

        row.nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.nameFs:SetPoint("TOPLEFT", 8, -5)
        row.nameFs:SetWidth(220)
        row.nameFs:SetJustifyH("LEFT")

        row.descFs = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.descFs:SetPoint("BOTTOMLEFT", 8, 5)
        row.descFs:SetWidth(220)
        row.descFs:SetJustifyH("LEFT")

        row.openBtn = MakeButton(row, 54, 22, "Open", function()
            Core.OpenGoblinAddon(entry)
        end, false)
        row.openBtn:SetPoint("RIGHT", -6, 0)

        suiteRows[i] = row
    end

    local setsHdr = p4:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    setsHdr:SetPoint("TOPLEFT", 12, -250)
    setsHdr:SetText("|cffffd100Account-Wide Addon Sets|r  |cff9f9480(Save current enabled addons and switch with 1 click)|r")

    setNameBox = CreateFrame("EditBox", nil, p4, "InputBoxTemplate")
    setNameBox:SetSize(220, 22)
    setNameBox:SetPoint("TOPLEFT", 18, -274)
    setNameBox:SetAutoFocus(false)
    setNameBox:SetScript("OnEnterPressed", function(self)
        if Core.SaveAddonSet(self:GetText()) then
            self:SetText("")
            self:ClearFocus()
            UI.Refresh()
        end
    end)

    local saveSetBtn = MakeButton(p4, 120, 22, "Save Current Set", function()
        if Core.SaveAddonSet(setNameBox:GetText()) then
            setNameBox:SetText("")
            setNameBox:ClearFocus()
            UI.Refresh()
        end
    end, true)
    saveSetBtn:SetPoint("LEFT", setNameBox, "RIGHT", 10, 0)

    local setUpBtn = MakeButton(p4, 34, 22, "Up", function()
        setScrollOffset = math.max(0, setScrollOffset - 2)
        UI.Refresh()
    end)
    setUpBtn:SetPoint("TOPRIGHT", -52, -274)

    local setDnBtn = MakeButton(p4, 34, 22, "Dn", function()
        setScrollOffset = setScrollOffset + 2
        UI.Refresh()
    end)
    setDnBtn:SetPoint("LEFT", setUpBtn, "RIGHT", 4, 0)

    for i = 1, 5 do
        local row = CreateFrame("Frame", nil, p4, "BackdropTemplate")
        row:SetSize(MAIN_W - 52, 28)
        row:SetPoint("TOPLEFT", 12, -304 - (i - 1) * 31)
        row:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        row:SetBackdropColor(0.13, 0.11, 0.085, 0.85)
        row:SetBackdropBorderColor(0.28, 0.22, 0.14, 0.80)

        row.nameFs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.nameFs:SetPoint("LEFT", 10, 0)
        row.nameFs:SetWidth(380)
        row.nameFs:SetJustifyH("LEFT")

        row.delBtn = MakeButton(row, 44, 20, "Del", function()
            if row.setName then
                Core.DeleteAddonSet(row.setName)
                UI.Refresh()
            end
        end)
        row.delBtn:SetPoint("RIGHT", -6, 0)

        row.applyBtn = MakeButton(row, 114, 20, "Apply & Reload", function()
            if row.setName then
                Core.ApplyAddonSet(row.setName)
            end
        end, true)
        row.applyBtn:SetPoint("RIGHT", row.delBtn, "LEFT", -6, 0)

        setRows[i] = row
    end

    SelectTab(activeTab)
    frame:Hide()
end

function UI.Show()
    if not frame then BuildMainWindow() end
    frame:Show()
    SelectTab(activeTab)
end

function UI.Toggle()
    if not frame then BuildMainWindow() end
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        SelectTab(activeTab)
    end
end

function UI.Init()
    UI.UpdatePill()
end

-- ---- Blizzard Settings Registration ----

if Settings and type(Settings.RegisterCanvasLayoutCategory) == "function" then
    local panel = CreateFrame("Frame")
    panel.name = "GoblinProbe"
    local h = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    h:SetPoint("TOPLEFT", 16, -16)
    h:SetText("|cffffd100GoblinProbe v" .. ns.VERSION .. "|r")
    local desc = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -8)
    desc:SetText("Per-addon CPU/hitch profiler, post-GC memory leak detector, and Lua error catcher (/gprobe).")
    local btn = MakeButton(panel, 180, 26, "Open GoblinProbe", function()
        if SettingsPanel and SettingsPanel:IsShown() and type(SettingsPanel.Close) == "function" then
            SettingsPanel:Close()
        end
        UI.Toggle()
    end, true)
    btn:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, "GoblinProbe")
    if ok and category then
        pcall(Settings.RegisterAddOnCategory, category)
    end
end

-- ---- Slash Command & Addon Compartment ----

SLASH_GOBLINPROBE1 = "/gprobe"
SLASH_GOBLINPROBE2 = "/goblinprobe"
SlashCmdList.GOBLINPROBE = function(msg)
    local cmd = ((msg or ""):match("^%s*(%S*)") or ""):lower()
    if cmd == "" or cmd == "ui" then
        UI.Toggle()
    elseif cmd == "cpu" then
        activeTab = 1
        UI.Show()
    elseif cmd == "mem" or cmd == "memory" then
        activeTab = 2
        UI.Show()
    elseif cmd == "err" or cmd == "errors" then
        activeTab = 3
        UI.Show()
    elseif cmd == "hub" or cmd == "sets" then
        activeTab = 4
        UI.Show()
    elseif cmd == "clear" then
        Profiler.ResetHitchAlerts()
        Errors.ClearAll()
        ns.Print("Cleared error log, taint log, and hitch alerts.")
    elseif cmd == "pill" then
        local db = Core.DB()
        db.pill.hideWhenHealthy = not db.pill.hideWhenHealthy
        UI.UpdatePill()
        ns.Print("Alert pill always-show: " .. (db.pill.hideWhenHealthy and "OFF (silent when healthy)" or "ON"))
    elseif cmd == "report" then
        UI.ShowReportPopup("|cffffd100GoblinProbe Anonymized Report|r", Errors.BuildIssueReport(nil))
    else
        ns.Print("Commands: /gprobe, /gprobe cpu, /gprobe mem, /gprobe errors, /gprobe clear, /gprobe pill, /gprobe report")
    end
end

function GoblinProbe_OnAddonCompartmentClick()
    UI.Toggle()
end
