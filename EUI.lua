---------------------------------------------------------
--  Spotlight - unit frames built by EllesmereUI
--  Author: Dranged
---------------------------------------------------------
-- With EllesmereUI's Raid & Party Frames running, a Spotlight frame is made by
-- EllesmereUI's own code, the way its Extra Frames feature makes a duplicate
-- (EUI_RaidFrames_ExtraFrames.lua, XF.EnsureBuilt): a secure unit button,
-- flagged as an extra frame, run through its secure set-up and its styling,
-- and added to its list of buttons. From there the look, the buffs and
-- debuffs, the click and HoverCast bindings, the tooltip and every settings
-- change are EllesmereUI's, as on a raid frame.
--
-- What is left to this file is what Extra Frames does for its own buttons and
-- EllesmereUI does not do for anyone else's: telling a frame its unit changed
-- hands, and passing on the unit's events. Units that send no events (a
-- target's target, a raid member's target) are read on a timer.
--
-- Everything here leans on EllesmereUI's internals, which it may rename. Each
-- call is checked first and run protected; the first failure is printed once,
-- and a failure while building sends Spotlight back to its own frames.
local ADDON, NS = ...

local EUI = {}
NS.EUI = EUI

local issecret = issecretvalue or function() return false end

local R             -- EllesmereUI raid frames' namespace
local I             -- its internals table (reading a missing key from it errors: use rawget)
local GetFFD, UpdateButton
local made = {}     -- the buttons built here
local failed        -- the first error, already printed

local NEED_R = { "_StyleButtonSecure", "_RefreshAssignedButton", "_UpdateButtonHealth", "_UpdateButtonRange" }
local NEED_I = { "StyleButton", "UpdateButton", "GetFFD", "allButtons", "PixelSnap", "IsPowerBarEnabled" }

local function Guard(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not failed then
        failed = tostring(err)
        NS.Print("EllesmereUI frame update failed: " .. failed)
    end
    return ok, err
end

---------------------------------------------------------
--  SECTION: Finding EllesmereUI's raid frame code
---------------------------------------------------------
local function Find()
    if R then return true end
    local E = _G.EllesmereUI
    local reg = type(E) == "table" and rawget(E, "_ModuleNS")
    local ns = type(reg) == "table" and rawget(reg, "EllesmereUIRaidFrames")
    local int = type(ns) == "table" and rawget(ns, "_internals")
    if type(int) ~= "table" then return false end
    R, I = ns, int
    return true
end

-- EllesmereUI's Raid & Party Frames are loaded.
function EUI.Present()
    return Find()
end

-- They have finished starting up and still have everything this file calls.
-- Returns false and the reason while they haven't.
function EUI.Ready()
    if not Find() then return false, "not loaded" end
    if rawget(I, "broken") then return false, "a raid frames file failed to load" end
    for _, k in ipairs(NEED_R) do
        if type(R[k]) ~= "function" then return false, "no " .. k end
    end
    for _, k in ipairs(NEED_I) do
        if rawget(I, k) == nil then return false, "no " .. k end
    end
    if type(R.db) ~= "table" or type(R.db.profile) ~= "table" then return false, "settings not loaded" end
    GetFFD, UpdateButton = rawget(I, "GetFFD"), rawget(I, "UpdateButton")
    -- Its own buttons are styled a moment after login; wait for the first one.
    local first = rawget(I, "allButtons")[1]
    if not first then return false, "no raid frames yet" end
    local ok, d = pcall(GetFFD, first)
    if not ok or type(d) ~= "table" or not d.styled then return false, "raid frames not styled yet" end
    return true
end

local function Proxy()
    return R._scaledExtraProxy or R._scaledProfile or R.db.profile
end

---------------------------------------------------------
--  SECTION: Repainting one frame
---------------------------------------------------------
-- Range fading is for group members. EllesmereUI's check reads anyone else as
-- out of range, so those stay at full strength.
local function Range(b, unit)
    if b.spotGroup then R._UpdateButtonRange(unit, b) else b:SetAlpha(1) end
end

local function Power(b, d, unit, typeChanged)
    if d.power and d.power:IsShown() and R._RFPowerTypeEdge and UnitPowerPercent and CurveConstants then
        if typeChanged or d._pwType == nil then R._RFPowerTypeEdge(d, unit) end
        local pct = UnitPowerPercent(unit, d._pwType, true, CurveConstants.ScaleTo100)
        d.power:SetValue(pct)
        if d._pwtOn and R.RF_TextPower then R.RF_TextPower(d, unit, pct, d._pwType, true) end
    end
    local tp = d._txP
    if tp and tp.reads and tp.reads.pp and R.RF_TextRepaintCustom then R.RF_TextRepaintCustom(d, unit, "pp") end
end

local function Absorb(b, d, unit, event)
    if not R._MarkAbsorbDirty then return end
    if event == "UNIT_HEAL_PREDICTION" then
        if Proxy().healPrediction then
            if R._AbArm then R._AbArm(b, unit, d) end
            R._MarkAbsorbDirty(b, unit)
        end
        return
    end
    local maxMods = event == "UNIT_MAX_HEALTH_MODIFIERS_CHANGED"
    if not maxMods and R._AbArm then R._AbArm(b, unit, d) end
    R._MarkAbsorbDirty(b, unit)
    if event == "UNIT_HEAL_ABSORB_AMOUNT_CHANGED" and R.UpdateHealAbsorbTextFor then
        R.UpdateHealAbsorbTextFor(b, unit)
    end
    local tp = d._txP
    if tp and tp.reads and not maxMods and R.RF_TextRepaintCustom then
        R.RF_TextRepaintCustom(d, unit, event == "UNIT_ABSORB_AMOUNT_CHANGED" and "abs" or "habs")
    end
    if maxMods then
        d._rmhPct = nil
        R._UpdateButtonHealth(b, unit)
        if R._ResettleButtonHealth then R._ResettleButtonHealth(b) end
    end
end

-- The frame's unit is a different person, or the frame was hidden a while:
-- everything again, as EllesmereUI does when a raid frame gets a new member.
local function RefreshNow(b, unit)
    local d = GetFFD(b)
    local guid = UnitGUID(unit)
    b.spotGuid = (not issecret(guid)) and guid or nil
    b.spotStale = nil
    d._clsTok, d._pwType, d._rmhPct, d._lastGuid = nil, nil, nil, nil
    local _, class = UnitClass(unit)
    d.classToken = class
    if d.pingFrame then d.pingFrame:Hide() end
    R._RefreshAssignedButton(b, unit)
    Range(b, unit)
end

-- Buffs and debuffs: EllesmereUI's aura containers, pointed at the unit again.
local function RefreshAuras(b, unit)
    if not R.RFC_OnUnitAssigned then return end
    local d = GetFFD(b)
    d.rfcUnit = nil
    R.RFC_OnUnitAssigned(b, d, unit)
end

function EUI.Refresh(b)
    local unit = b.spotUnit
    if not unit or not UnitExists(unit) then return end
    Guard(RefreshAuras, b, unit)
    Guard(RefreshNow, b, unit)
end

-- Refreshes only when somebody else is in the unit now. A hidden identity
-- (a secret GUID) counts as changed.
local function Check(b, unit)
    local guid = UnitGUID(unit)
    if issecret(guid) then guid = nil end
    if guid == nil or guid ~= b.spotGuid then EUI.Refresh(b) end
end

local function TargetBorder(b, unit)
    local d = GetFFD(b)
    local same = UnitIsUnit(unit, "target")
    local now = (not issecret(same) and same) and true or false
    if now ~= d._isTarget then
        d._isTarget = now
        if d.ApplyBorderColor then d.ApplyBorderColor() end
    end
end

---------------------------------------------------------
--  SECTION: Events
---------------------------------------------------------
local UNIT_EVENTS = {
    "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_DISPLAYPOWER",
    "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_PREDICTION",
    "UNIT_MAX_HEALTH_MODIFIERS_CHANGED", "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE",
    "UNIT_NAME_UPDATE", "UNIT_CONNECTION", "UNIT_IN_RANGE_UPDATE",
}

local function OnUnitEvent(b, event)
    local unit = b.spotUnit
    if not unit then return end
    -- Hidden frames skip the work and repaint in full when they show.
    if not b:IsVisible() then b.spotStale = true return end
    local d = GetFFD(b)
    if event == "UNIT_HEALTH" then
        R._UpdateButtonHealth(b, unit)
    elseif event == "UNIT_MAXHEALTH" then
        R._UpdateButtonHealth(b, unit)
        if R._ResettleButtonHealth then R._ResettleButtonHealth(b) end
        if d._absActive and R._MarkAbsorbDirty then R._MarkAbsorbDirty(b, unit) end
    elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_DISPLAYPOWER" then
        Power(b, d, unit, event == "UNIT_DISPLAYPOWER")
    elseif event == "UNIT_ABSORB_AMOUNT_CHANGED" or event == "UNIT_HEAL_ABSORB_AMOUNT_CHANGED"
        or event == "UNIT_HEAL_PREDICTION" or event == "UNIT_MAX_HEALTH_MODIFIERS_CHANGED" then
        Absorb(b, d, unit, event)
    elseif event == "UNIT_THREAT_LIST_UPDATE" or event == "UNIT_THREAT_SITUATION_UPDATE" then
        if R.RF_PaintThreat then R.RF_PaintThreat(d, Proxy(), unit, nil) end
    elseif event == "UNIT_IN_RANGE_UPDATE" then
        Range(b, unit)
    elseif event == "UNIT_FLAGS" then
        if R._UpdateCombatIconFor then R._UpdateCombatIconFor(unit, b) end
    elseif event == "UNIT_LEVEL" then
        if R._RFRepaintLevel then R._RFRepaintLevel(b) end
    else    -- UNIT_NAME_UPDATE, UNIT_CONNECTION
        UpdateButton(b)
        if event == "UNIT_CONNECTION" then Range(b, unit) end
    end
end

local function Each(fn, ...)
    for i = 1, #made do
        local b = made[i]
        if b.spotUnit and b:IsVisible() then Guard(fn, b, b.spotUnit, ...) end
    end
end

local driver
local function StartDriver()
    if driver then return end
    driver = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UNIT_PET", "RAID_TARGET_UPDATE",
        "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "PLAYER_FLAGS_CHANGED", "PLAYER_ROLES_ASSIGNED", "GROUP_ROSTER_UPDATE" }) do
        pcall(driver.RegisterEvent, driver, e)
    end
    driver:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_TARGET_CHANGED" then
            Each(function(b, unit)
                if unit == "target" or b.spotDerived then EUI.Refresh(b) else TargetBorder(b, unit) end
            end)
        elseif event == "PLAYER_FOCUS_CHANGED" then
            Each(function(b, unit)
                if unit == "focus" or unit == "focustarget" then EUI.Refresh(b) end
            end)
        elseif event == "UNIT_PET" then
            Each(function(b, unit)
                if unit:find("pet", 1, true) then EUI.Refresh(b) end
            end)
        elseif event == "GROUP_ROSTER_UPDATE" then
            Each(Check)
        elseif event == "READY_CHECK" or event == "READY_CHECK_CONFIRM" or event == "READY_CHECK_FINISHED" then
            local ready = rawget(I, "UpdateReadyCheck")
            if ready then
                Each(function(b, unit)
                    if b.spotGroup then ready(b, unit) end
                end)
            end
        else    -- raid markers, roles, AFK flags, and the icons that change with combat
            Each(function(b) UpdateButton(b) end)
        end
    end)

    -- Units with no events of their own: health and power every 0.2 s, and
    -- everything (name, auras, colours) once a second or when the unit changes hands.
    local since, tick = 0, 0
    driver:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 0.2 then return end
        since = 0
        tick = tick + 1
        for i = 1, #made do
            local b = made[i]
            local unit = b.spotUnit
            if unit and b.spotDerived and b:IsVisible() and UnitExists(unit) then
                if tick % 5 == 0 then
                    EUI.Refresh(b)
                else
                    Guard(function()
                        R._UpdateButtonHealth(b, unit)
                        Power(b, GetFFD(b), unit, false)
                    end)
                    Guard(Check, b, unit)
                end
            end
        end
    end)
end

---------------------------------------------------------
--  SECTION: Building and assigning (out of combat)
---------------------------------------------------------
-- A size on whole screen pixels, the way EllesmereUI sizes its own frames.
function EUI.Snap(w, h)
    local snap = rawget(I, "PixelSnap")
    local ok, sw, sh = pcall(function() return snap(math.max(10, w)), snap(math.max(10, h)) end)
    if ok and sw and sh then return sw, sh end
    return w, h
end

-- Gives the frame Spotlight's size, then fits the parts EllesmereUI lays out
-- for the raid frames' size: the health bar's height and the name's width.
-- (Its Extra Frames do the same for their size offsets, in XF.Layout.)
-- EllesmereUI's own resize passes set the raid size again on every frame it
-- knows; the OnSizeChanged hook in EUI.Make notices and comes back here.
local function Size(b, w, h)
    local s = R._scaledProfile or R.db.profile
    local snap = rawget(I, "PixelSnap")
    b.spotW, b.spotH = w, h
    b:SetSize(w, h)
    local d = GetFFD(b)
    local powerH = rawget(I, "IsPowerBarEnabled")(s) and snap(s.powerHeight or 4) or 0
    local topBarH = (s.topNameBarEnabled and snap(s.topNameBarHeight or 20)) or 0
    if d.health and R.RF_HealthPowerInset then
        local hasPower = d.power and d.power:IsShown()
        d.health:SetHeight((hasPower and snap(h - R.RF_HealthPowerInset(s, powerH)) or h) - topBarH)
    end
    if d.AnchorTexts then
        d.AnchorTexts()
        if R.RF_TextNameWidth then R.RF_TextNameWidth(d, w) end
    end
end

-- A frame for slot i, or nil and the error. Call EUI.Ready() first.
function EUI.Make(i, parent)
    local b = CreateFrame("Button", "SpotlightEUI" .. i, parent, "SecureUnitButtonTemplate")
    b:Hide()
    local ok, err = pcall(function()
        GetFFD(b)._isExtra = true       -- before styling, so it never enters the raid frames' own routing
        R._StyleButtonSecure(b)
        rawget(I, "StyleButton")(b)
    end)
    if not ok then return nil, tostring(err) end
    local all = rawget(I, "allButtons")
    all[#all + 1] = b       -- EllesmereUI's restyle and resize passes now cover it

    local tracker = CreateFrame("Frame")
    tracker:SetScript("OnEvent", function(_, event) Guard(OnUnitEvent, b, event) end)
    b.spotTracker = tracker
    b:HookScript("OnShow", function(self) EUI.Refresh(self) end)
    b:HookScript("OnSizeChanged", function(self, w, h)
        if not self.spotW or not NS.QueueRebuild then return end
        w, h = w or self:GetWidth(), h or self:GetHeight()
        if math.abs(w - self.spotW) > 0.05 or math.abs(h - self.spotH) > 0.05 then NS.QueueRebuild() end
    end)

    -- The label saying what the slot shows, on top of EllesmereUI's layers.
    local over = CreateFrame("Frame", nil, b)
    over:SetAllPoints()
    over:SetFrameLevel(b:GetFrameLevel() + 20)
    b.spotTag = over:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.spotTag:SetPoint("TOPLEFT", 3, -2)
    b.spotTag:SetPoint("RIGHT", -3, 0)
    b.spotTag:SetJustifyH("LEFT")
    b.spotTag:SetWordWrap(false)
    if NS.NoteThemeFonts then pcall(NS.NoteThemeFonts, b.spotTag) end

    made[#made + 1] = b
    StartDriver()
    return b
end

-- Points the frame at a unit token, or at nobody. The game's unit watch then
-- shows it while that unit exists, in combat too.
function EUI.SetUnit(b, unit)
    if b.spotUnit == unit then
        if unit and b:IsVisible() and UnitExists(unit) then Guard(Check, b, unit) end
        return
    end
    local tracker = b.spotTracker
    tracker:UnregisterAllEvents()
    UnregisterUnitWatch(b)
    b.spotUnit, b.spotGuid = unit, nil
    if not unit then
        b:SetAttribute("unit", nil)
        b:Hide()
        Guard(function() GetFFD(b)._lastGuid = nil end)
        return
    end
    -- "raid3target" and the like: no unit events, so the timer above reads them.
    b.spotDerived = unit ~= "target" and unit:find("target$") ~= nil
    b.spotGroup = unit == "player" or unit:find("^raid%d+$") ~= nil or unit:find("^party%d+$") ~= nil
    b:SetAttribute("unit", unit)    -- EllesmereUI's own hook paints it if the unit is there
    if not b.spotDerived then
        for _, e in ipairs(UNIT_EVENTS) do pcall(tracker.RegisterUnitEvent, tracker, e, unit) end
        local p = R.db.profile
        if p.showCombatIndicator then pcall(tracker.RegisterUnitEvent, tracker, "UNIT_FLAGS", unit) end
        if R.RF_TextWanted and R.RF_TextWanted("level") then pcall(tracker.RegisterUnitEvent, tracker, "UNIT_LEVEL", unit) end
    end
    RegisterUnitWatch(b)
    if b:IsVisible() and UnitExists(unit) then EUI.Refresh(b) end
end

function EUI.Size(b, w, h)
    Guard(Size, b, w, h)
end

-- The raid size EllesmereUI's raid frames are laid out for right now ("10",
-- "15", "20", "25", "30" or "40"), from its own rule: the sizes you added
-- there and the member counts they switch at. nil if it can't be asked.
function EUI.Tier()
    if not Find() then return nil end
    local resolve, count = R._RFResolveTierOverride, R._GetEffectiveRaidSize
    if type(resolve) ~= "function" or type(count) ~= "function" then return nil end
    local ok, tier = pcall(function() return (resolve(count())) end)
    if ok and tier then return tostring(tier) end
    return nil
end

function EUI.SetTag(b, text)
    b.spotTag:SetText(text or "")
end
