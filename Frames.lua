---------------------------------------------------------
--  Spotlight - the grids and their unit frames
--  Author: Dranged
---------------------------------------------------------
-- Each spotlight (Core.lua) is drawn by a view: a box, its slots, a drag bar
-- and a hover tab. A deleted spotlight's view is kept and given to the next
-- new one, since the game can't destroy frames.
-- A grid is columns x rows of slots. Each slot has a placeholder box, a cover that
-- takes the clicks while the grid is unlocked, and one secure unit frame.
-- With EllesmereUI's Raid & Party Frames running, that frame is built by
-- EllesmereUI (EUI.lua) and is one of its raid frames in all but position.
-- Without it, the frame is drawn here in the same WoW Forever / Blizzard
-- style: a 1px dark edge, a class-coloured health fill, level and name on the
-- left, health on the right, a power bar along the bottom.
-- Assignments and layout change out of combat only.
local ADDON, NS = ...

local issecret = issecretvalue or function() return false end
local WHITE = "Interface\\Buttons\\WHITE8X8"
local HP_FILL = "Interface\\RaidFrame\\RaidFrameHPFill"
local ROLES = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local ROLE_TC = {
    TANK = { 0, 19 / 64, 22 / 64, 41 / 64 },
    HEALER = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
    DAMAGER = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 },
}
local EDGE = { 0.078, 0.078, 0.078 }        -- the Blizzard-style 1px ring
local BACK = { 0.066, 0.066, 0.066 }        -- missing health
local HOSTILE, NEUTRAL, FRIENDLY = { 0.78, 0.25, 0.25 }, { 0.85, 0.77, 0.36 }, { 0.09, 0.67, 0.19 }
local POWER = { MANA = { 0.25, 0.45, 1 }, RAGE = { 0.78, 0.2, 0.2 }, ENERGY = { 1, 0.9, 0.3 }, FOCUS = { 1, 0.5, 0.25 } }

local views = {}    -- every view made; view.g is its spotlight, nil while it is spare
local viewOf = setmetatable({}, { __mode = "k" })   -- spotlight -> view
local buttons = {}  -- every frame drawn here (own mode), all views together
local dirty         -- a rebuild is waiting for combat to end
local derived = false   -- some own-drawn frame shows a unit the game sends no events for
local probe         -- the first EllesmereUI-built frame, made while choosing the mode

---------------------------------------------------------
--  SECTION: Made-up units (Show sample units while unlocked)
---------------------------------------------------------
local ENEMY = { name = "Firesworn", level = "??", color = HOSTILE, hp = 0.62, max = 1860000, ptype = "MANA", pp = 1 }
local PET = { name = "Cat", level = 60, color = FRIENDLY, hp = 0.9, max = 3100, ptype = "FOCUS", pp = 0.8 }
local TANKS = {
    { name = "Aldric", class = "WARRIOR", hp = 0.84, max = 9800, ptype = "RAGE", pp = 0.45, role = "TANK" },
    { name = "Torvald", class = "DRUID", hp = 1, max = 9100, ptype = "RAGE", pp = 0.2, role = "TANK" },
    { name = "Hale", class = "PALADIN", hp = 0.55, max = 8700, ptype = "MANA", pp = 0.6, role = "TANK" },
}
local HEALERS = {
    { name = "Brenna", class = "PRIEST", hp = 1, max = 5200, ptype = "MANA", pp = 0.7, role = "HEALER" },
    { name = "Mossie", class = "DRUID", hp = 0.78, max = 5600, ptype = "MANA", pp = 0.35, role = "HEALER" },
    { name = "Sunniva", class = "PALADIN", hp = 0.93, max = 6100, ptype = "MANA", pp = 0.9, role = "HEALER" },
}

local function Sample(a)
    if not a then return nil end
    local s
    if a.kind == "target" then return ENEMY
    elseif a.kind == "targettarget" then return TANKS[1]
    elseif a.kind == "boss" then return a.of == "target" and TANKS[1] or ENEMY
    elseif a.kind == "focus" then return HEALERS[1]
    elseif a.kind == "focustarget" then return TANKS[2]
    elseif a.kind == "pet" then return PET
    elseif a.kind == "tank" then s = TANKS[((a.n or 1) - 1) % #TANKS + 1]
    elseif a.kind == "healer" then s = HEALERS[((a.n or 1) - 1) % #HEALERS + 1]
    elseif a.kind == "member" then
        s = { name = a.name or "?", class = a.class, hp = 0.88, max = 6400, ptype = "MANA", pp = 0.75 }
    end
    if a.of == "target" then return ENEMY end
    if a.of == "pet" then return PET end
    return s
end

---------------------------------------------------------
--  SECTION: Painting one frame
---------------------------------------------------------
local function Short(n)
    if n >= 1e6 then return ("%.2fM"):format(n / 1e6) end
    if n >= 1e3 then return ("%dK"):format(n / 1e3) end
    return tostring(math.floor(n))
end

local function ClassColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.6, 0.6, 0.6
end

local function UnitColor(unit)
    if UnitIsPlayer(unit) then
        local _, class = UnitClass(unit)
        return ClassColor(class)
    end
    -- An NPC by how it stands to you; grey once another group has tagged it.
    local okTap, tapped = pcall(UnitIsTapDenied or function() end, unit)
    if okTap and tapped and not issecret(tapped) then return 0.6, 0.6, 0.6 end
    local ok, reaction = pcall(UnitReaction, unit, "player")
    if ok and reaction and not issecret(reaction) then
        local c = reaction <= 3 and HOSTILE or reaction == 4 and NEUTRAL or FRIENDLY
        return c[1], c[2], c[3]
    end
    return FRIENDLY[1], FRIENDLY[2], FRIENDLY[3]
end

local function SetRole(b, role)
    local tc = ROLE_TC[role]
    if tc then
        b.role:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
        b.role:Show()
    else
        b.role:Hide()
    end
end

local function SetPower(b, ptype, cur, max)
    local c = POWER[ptype] or POWER.MANA
    b.power:SetStatusBarColor(c[1], c[2], c[3])
    pcall(function()
        b.power:SetMinMaxValues(0, max)
        b.power:SetValue(cur)
    end)
end

-- Health goes straight from the game to the bar: in a group it is a secret
-- value that a bar accepts and Lua arithmetic doesn't.
local function PaintUnit(b, unit)
    b.hp:SetStatusBarColor(UnitColor(unit))
    local cur, max = UnitHealth(unit), UnitHealthMax(unit)
    pcall(function()
        b.hp:SetMinMaxValues(0, max)
        b.hp:SetValue(cur)
    end)

    local name, level = UnitName(unit), UnitLevel(unit)
    if name and not issecret(name) and type(level) == "number" and not issecret(level) then
        b.name:SetText((level > 0 and level or "??") .. " " .. name)
    else
        pcall(b.name.SetText, b.name, name)
    end

    local text = ""
    local okDead, dead = pcall(UnitIsDeadOrGhost, unit)
    local okOn, online = pcall(UnitIsConnected, unit)
    if okOn and not issecret(online) and online == false then
        text = "Offline"
        b.hp:SetStatusBarColor(0.4, 0.4, 0.4)
    elseif okDead and not issecret(dead) and dead then
        text = "Dead"
    elseif cur and not issecret(cur) then
        text = Short(cur)
    elseif AbbreviateNumbers then
        local ok, s = pcall(AbbreviateNumbers, cur)
        if ok then text = s end
    end
    pcall(b.value.SetText, b.value, text)

    local _, ptype = UnitPowerType(unit)
    SetPower(b, ptype, UnitPower(unit), UnitPowerMax(unit))
    SetRole(b, UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit))

    local sel = false
    if unit ~= "target" then
        local ok, same = pcall(UnitIsUnit, unit, "target")
        sel = ok and not issecret(same) and same and true or false
    end
    b.sel:SetShown(sel)
end

local function PaintSample(b, s)
    if s.class then b.hp:SetStatusBarColor(ClassColor(s.class))
    else b.hp:SetStatusBarColor(s.color[1], s.color[2], s.color[3]) end
    b.hp:SetMinMaxValues(0, 1)
    b.hp:SetValue(s.hp)
    b.name:SetText((s.level or 60) .. " " .. s.name)
    b.value:SetText(Short(s.max * s.hp))
    SetPower(b, s.ptype, s.pp, 1)
    SetRole(b, s.role)
    b.sel:Hide()
end

local function Paint(b)
    local g = b.view.g
    if not g then return end
    local a = NS.GetAssign(g, b.slot)
    local unit = b.unit
    local live = unit and UnitExists(unit) and true or false
    local sample = (not live) and b.sampleOn and Sample(a) or nil

    b.tag:SetText(g.showTag and NS.AssignLabel(a) or "")
    if live then
        PaintUnit(b, unit)
    elseif sample then
        PaintSample(b, sample)
    end
    -- The game's unit watch shows and hides a watched frame through combat;
    -- out of combat this does the same at once.
    if not InCombatLockdown() then
        if b.watch then b:SetShown(live)
        elseif b.sampleOn then b:SetShown(live or sample ~= nil) end
    end
end

local function PaintAll()
    for i = 1, #buttons do
        local b = buttons[i]
        if b:IsShown() or b.watch or b.sampleOn then Paint(b) end
    end
end
NS.PaintAll = PaintAll

---------------------------------------------------------
--  SECTION: Building one frame
---------------------------------------------------------
local UNIT_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_NAME_UPDATE",
    "UNIT_CONNECTION", "UNIT_LEVEL" }

local function Ring(parent, r, g, b)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = f:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(r, g, b, 1)
        if side == "TOP" or side == "BOTTOM" then
            t:SetHeight(1)
            t:SetPoint(side .. "LEFT")
            t:SetPoint(side .. "RIGHT")
        else
            t:SetWidth(1)
            t:SetPoint("TOP" .. side)
            t:SetPoint("BOTTOM" .. side)
        end
    end
    return f
end

local function MakeButton(view, i)
    local b = CreateFrame("Button", "SpotlightUnit" .. view.n .. "_" .. i, view.box, "SecureUnitButtonTemplate")
    b.view, b.slot = view, i
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("type1", "target")
    b:SetAttribute("type2", "togglemenu")

    local edge = b:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(EDGE[1], EDGE[2], EDGE[3], 1)
    local back = b:CreateTexture(nil, "BORDER")
    back:SetPoint("TOPLEFT", 1, -1)
    back:SetPoint("BOTTOMRIGHT", -1, 1)
    back:SetColorTexture(BACK[1], BACK[2], BACK[3], 1)

    b.hp = CreateFrame("StatusBar", nil, b)
    b.hp:SetStatusBarTexture(HP_FILL)
    b.hp:SetPoint("TOPLEFT", 1, -1)
    b.power = CreateFrame("StatusBar", nil, b)
    b.power:SetStatusBarTexture(WHITE)
    b.power:SetPoint("BOTTOMLEFT", 1, 1)
    b.power:SetPoint("BOTTOMRIGHT", -1, 1)
    local pbg = b.power:CreateTexture(nil, "BACKGROUND")
    pbg:SetAllPoints()
    pbg:SetColorTexture(0.42, 0.42, 0.42, 0.4)

    local over = CreateFrame("Frame", nil, b)
    over:SetAllPoints()
    over:SetFrameLevel(b:GetFrameLevel() + 3)
    b.name = over:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.name:SetPoint("LEFT", b.hp, "LEFT", 8, -2)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.value = over:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.value:SetPoint("RIGHT", b.hp, "RIGHT", -6, -2)
    b.name:SetPoint("RIGHT", b.value, "LEFT", -4, 0)
    b.tag = over:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.tag:SetPoint("TOPLEFT", 4, -3)
    b.tag:SetPoint("RIGHT", -4, 0)
    b.tag:SetJustifyH("LEFT")
    b.tag:SetWordWrap(false)
    b.role = over:CreateTexture(nil, "OVERLAY")
    b.role:SetTexture(ROLES)
    b.role:SetSize(13, 13)
    b.role:SetPoint("BOTTOMLEFT", b.hp, "BOTTOMLEFT", 2, 2)
    b.role:Hide()
    b.sel = Ring(over, 1, 1, 1)
    b.sel:Hide()

    b:SetScript("OnEnter", function(self)
        if self.unit and UnitExists(self.unit) and GameTooltip_SetDefaultAnchor then
            GameTooltip_SetDefaultAnchor(GameTooltip, self)
            pcall(GameTooltip.SetUnit, GameTooltip, self.unit)
        end
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnEvent", Paint)

    if NS.NoteThemeFonts then pcall(NS.NoteThemeFonts, b) end
    return b
end

local function SetUnit(b, unit)
    if b.unit == unit then return end
    b.unit = unit
    b:SetAttribute("unit", unit)
    b:UnregisterAllEvents()
    if unit then
        for _, e in ipairs(UNIT_EVENTS) do pcall(b.RegisterUnitEvent, b, e, unit) end
    end
end

local function IsDerived(unit)
    return unit and unit ~= "target" and unit:find("target$") ~= nil
end

-- One own-drawn frame, placed and pointed at its unit.
local function ApplyOwn(b, g, unit, a, w, h, powerH)
    SetUnit(b, unit)
    b:SetSize(w, h)
    b.hp:SetSize(w - 2, h - 2 - powerH)
    b.power:SetHeight(powerH)
    -- Unlocked with samples on: always there, a made-up unit standing in for
    -- an absent one. Otherwise there while the unit is.
    b.sampleOn = a ~= nil and NS.db.sample and not g.locked or false
    b.watch = a ~= nil and not b.sampleOn or false
    if UnregisterUnitWatch then UnregisterUnitWatch(b) end
    if b.watch and RegisterUnitWatch then RegisterUnitWatch(b) end
    if not (b.watch or b.sampleOn) then b:Hide() end
    Paint(b)
end

---------------------------------------------------------
--  SECTION: Slots
---------------------------------------------------------
local function MakeSlot(view, i)
    local box = view.box
    local s = CreateFrame("Frame", "SpotlightSlot" .. view.n .. "_" .. i, box)
    s:SetFrameStrata("BACKGROUND")      -- the placeholder sits under the unit frame

    local edge = s:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(EDGE[1], EDGE[2], EDGE[3], 0.8)
    local back = s:CreateTexture(nil, "BORDER")
    back:SetPoint("TOPLEFT", 1, -1)
    back:SetPoint("BOTTOMRIGHT", -1, 1)
    back:SetColorTexture(BACK[1], BACK[2], BACK[3], 0.8)
    s.label = s:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    s.label:SetPoint("LEFT", 4, 0)
    s.label:SetPoint("RIGHT", -4, 0)
    s.label:SetWordWrap(false)
    s.place = { edge, back, s.label }

    -- Unlocked: a plain button over the slot takes the clicks.
    local cover = CreateFrame("Button", nil, s)
    cover:SetAllPoints()
    cover:SetFrameStrata("MEDIUM")
    cover:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cover:SetHighlightTexture(WHITE)
    cover:GetHighlightTexture():SetVertexColor(1, 1, 1)
    cover:GetHighlightTexture():SetAlpha(0.12)
    cover.ring = Ring(cover, NS.AccentColor())
    cover.num = cover:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cover.num:SetPoint("TOPRIGHT", -4, -3)
    cover.num:SetText(i)
    cover:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            NS.CloseSlotMenu()
            NS.SetAssign(view.g, i, nil)
        else
            NS.OpenSlotMenu(view.g, i, self)
        end
    end)
    cover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Slot " .. i .. ": " .. (NS.AssignLabel(NS.GetAssign(view.g, i), true) or "empty"))
        GameTooltip:AddLine("Click to pick a unit.", 1, 1, 1)
        GameTooltip:AddLine("Right-click to clear.", 1, 1, 1)
        GameTooltip:Show()
    end)
    cover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cover:Hide()
    s.cover = cover

    -- The unit frame: EllesmereUI's, or one drawn here.
    if NS.mode == "eui" then
        local b, err
        if view.n == 1 and i == 1 then b, probe = probe, nil end
        if not b then b, err = NS.EUI.Make(view.n .. "_" .. i, box) end
        if b then s.b = b else NS.Print("Slot " .. i .. ": EllesmereUI couldn't build the frame: " .. tostring(err)) end
    else
        s.b = MakeButton(view, i)
        buttons[#buttons + 1] = s.b
    end
    if NS.NoteThemeFonts then pcall(NS.NoteThemeFonts, s) end
    view.slots[i] = s
    return s
end

-- The placeholder: what the slot is for, shown wherever the unit frame isn't.
local function PaintPlace(s, a, shown)
    for _, region in ipairs(s.place) do region:SetShown(shown) end
    if not shown then return end
    s.label:SetText(a and NS.AssignLabel(a) or "+")
    -- A member's name keeps its class colour while they're away.
    local c = a and a.kind == "member" and not a.of and a.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[a.class]
    if c then s.label:SetTextColor(c.r, c.g, c.b) else s.label:SetTextColor(0.7, 0.7, 0.7) end
end

---------------------------------------------------------
--  SECTION: Layout and assignments (out of combat)
---------------------------------------------------------
local laidOut       -- a grid has been laid out once
local MakeView

-- The drag bar is exactly as wide as the grid. On a wide grid it is one line:
-- name, hint, Settings, Lock. Where that doesn't fit, the hint goes first,
-- then the buttons move to a line of their own under the name, and on the
-- narrowest grids to a line each.
local BAR_ROW = 20
local function FitHandle(view, w)
    local h = view.handle
    local title, hint, lock, settings = h.title, h.hint, h.lock, h.settings
    local tw = (title.GetUnboundedStringWidth and title:GetUnboundedStringWidth() or title:GetStringWidth() or 0)
    local function Btn(b, bw, point, x, y)
        b:ClearAllPoints()
        b:SetSize(bw, 18)
        b:SetPoint(point, h, point, x, y)
        local fs = b.GetFontString and b:GetFontString()
        if fs then
            fs:SetWidth(math.max(1, bw - 6))
            fs:SetWordWrap(false)
        end
    end
    title:ClearAllPoints()
    hint:ClearAllPoints()
    local rows
    if w >= tw + 142 then
        rows = 1
        title:SetPoint("LEFT", 6, 0)
        Btn(lock, 54, "RIGHT", -2, 0)
        Btn(settings, 70, "RIGHT", -58, 0)
        hint:SetPoint("LEFT", title, "RIGHT", 8, 0)
        hint:SetPoint("RIGHT", settings, "LEFT", -6, 0)
    else
        title:SetPoint("TOPLEFT", 6, -5)
        title:SetPoint("TOPRIGHT", -6, -5)
        if w >= 112 then
            rows = 2
            local bw = math.floor((w - 6) / 2)
            Btn(settings, bw, "BOTTOMLEFT", 2, 2)
            Btn(lock, bw, "BOTTOMRIGHT", -2, 2)
        else
            rows = 3
            Btn(settings, w - 4, "BOTTOMLEFT", 2, 2 + BAR_ROW)
            Btn(lock, w - 4, "BOTTOMLEFT", 2, 2)
        end
    end
    -- The hint shows whole or not at all.
    local hw = (hint.GetUnboundedStringWidth and hint:GetUnboundedStringWidth() or hint:GetStringWidth() or 0)
    hint:SetShown(rows == 1 and w >= tw + 142 + hw + 14)
    h:SetSize(w, 2 + rows * BAR_ROW)
end

local function ViewFor(g)
    local view = viewOf[g]
    if view then return view end
    for _, spare in ipairs(views) do
        if not spare.g then view = spare break end
    end
    view = view or MakeView()
    view.g, view.tier = g, nil
    viewOf[g] = view
    return view
end

-- Each layout has its own place on screen.
function NS.PlaceBox(g)
    local view = viewOf[g]
    if not view then return end
    local p = NS.L(g).pos
    view.box:ClearAllPoints()
    if p then view.box:SetPoint(p.point, UIParent, p.rel, p.x, p.y)
    else view.box:SetPoint("CENTER", UIParent, "CENTER", 0, 140) end
end

-- When a spotlight shows: its load conditions. Unlocked, it always shows, so
-- it can be set up anywhere. The place (open world, dungeon...) is checked
-- here, on arriving. Group type and combat go to the game's own state driver,
-- so joining a group or starting a fight takes effect inside a fight too.
local function ShowGrid(view)
    local g, box = view.g, view.box
    if UnregisterStateDriver then UnregisterStateDriver(box, "visibility") end
    if not g.enabled then box:Hide() return end
    if not g.locked then box:Show() return end
    if not NS.PlaceOk(g) then box:Hide() return end
    local ld = g.load
    local raid, party, solo = ld.raid ~= false, ld.party ~= false, ld.solo ~= false
    local combat = ld.combat ~= "any" and ld.combat or nil      -- "in" | "out"
    local now
    if IsInRaid() then now = raid elseif IsInGroup() then now = party else now = solo end
    if combat then
        local fighting = UnitAffectingCombat and UnitAffectingCombat("player") and true or false
        if (combat == "in") ~= fighting then now = false end
    end
    box:SetShown(now and true or false)
    if RegisterStateDriver and not (raid and party and solo and not combat) then
        local first = combat == "in" and "[nocombat] hide; " or combat == "out" and "[combat] hide; " or ""
        RegisterStateDriver(box, "visibility", first .. ("[group:raid] %s; [group:party] %s; %s"):format(
            raid and "show" or "hide", party and "show" or "hide", solo and "show" or "hide"))
    end
end

local function RebuildOne(g)
    local view = ViewFor(g)
    local box = view.box
    local eui = NS.mode == "eui"
    -- Everything below comes from the layout for the group size in force.
    local L = NS.L(g)
    local w, h = L.width, L.height
    if eui then w, h = NS.EUI.Snap(w, h) end    -- whole screen pixels, as EllesmereUI sizes its own
    laidOut = true
    local rf = NS.RaidProfile()
    local powerH = rf and rf.powerHeight or 4
    local gap = L.spacing
    local cols, rows = L.cols, L.rows
    local count = NS.SlotCount(g)
    local boxW = cols * w + (cols - 1) * gap
    box:SetSize(boxW, rows * h + (rows - 1) * gap)
    if not view.dragging then NS.PlaceBox(g) end
    view.handle.title:SetText(g.name .. (g.perSize and (": " .. NS.TierLabel(NS.ShownTier(g))) or ""))
    FitHandle(view, boxW)
    view.tab.text:SetText(g.name)
    view.tab:SetWidth(math.max(64, (view.tab.text:GetStringWidth() or 0) + 14))
    local spot = NS.TAB_SPOTS[L.tab] or NS.TAB_SPOTS.TOPLEFT
    view.tab:ClearAllPoints()
    view.tab:SetPoint(spot[1], box, spot[2], spot[3], spot[4])
    view.tab.below = spot[4] < 0
    ShowGrid(view)

    for i = 1, NS.MAX_SLOTS do
        local used = i <= count
        local s = view.slots[i]
        if used and not s then s = MakeSlot(view, i) end
        if s then
            local a = used and NS.GetAssign(g, i) or nil
            local unit = NS.ResolveUnit(a)
            -- Slots number across each row, or down each column.
            local x, y = (i - 1) % cols, math.floor((i - 1) / cols)
            if L.grow == "DOWN" then x, y = math.floor((i - 1) / rows), (i - 1) % rows end
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", box, "TOPLEFT", x * (w + gap), -y * (h + gap))
            s:SetSize(w, h)
            s:SetShown(used)
            s.cover:SetShown(used and not g.locked)
            PaintPlace(s, a, used and (not g.locked or (a ~= nil and not g.hideEmpty)))

            local b = s.b
            if b then
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", s, "TOPLEFT", 0, 0)
                if eui then
                    NS.EUI.Size(b, w, h)
                    NS.EUI.SetUnit(b, unit)
                    NS.EUI.SetTag(b, g.showTag and NS.AssignLabel(a) or "")
                else
                    ApplyOwn(b, g, unit, a, w, h, powerH)
                end
            end
        end
    end
    view.handle:SetShown(not g.locked)
    view.tab:SetShown(g.locked)
    if g.locked and NS.CloseSlotMenu then NS.CloseSlotMenu(g) end
    -- Another group size took over: the settings window shows that layout's values.
    local tier = NS.ShownTier(g)
    if tier ~= view.tier then
        view.tier = tier
        return true
    end
end

-- Lays out one spotlight, or all of them (g nil). Out of combat; a call inside
-- a fight is kept for its end.
function NS.Rebuild(g)
    if not NS.mode then return end
    if InCombatLockdown() then dirty = true return end
    local changed = false
    if g then
        changed = RebuildOne(g)
    else
        dirty = false
        for _, each in ipairs(NS.db.grids) do
            if RebuildOne(each) then changed = true end
        end
    end
    derived = false
    for i = 1, #buttons do
        local b = buttons[i]
        if b.view.g and IsDerived(b.unit) then derived = true break end
    end
    if changed and NS.UI and NS.UI.RefreshAll then NS.UI.RefreshAll() end
end

-- A deleted spotlight: its view is emptied and kept for the next new one.
function NS.DropGrid(g)
    local view = viewOf[g]
    if not view then return end
    if NS.CloseSlotMenu then NS.CloseSlotMenu(g) end
    if UnregisterStateDriver then UnregisterStateDriver(view.box, "visibility") end
    view.box:Hide()
    for _, s in pairs(view.slots) do
        local b = s.b
        if b and NS.mode == "eui" then
            NS.EUI.SetUnit(b, nil)
        elseif b then
            SetUnit(b, nil)
            if UnregisterUnitWatch then UnregisterUnitWatch(b) end
            b.watch, b.sampleOn = false, false
            b:Hide()
        end
    end
    view.g = nil
    viewOf[g] = nil
end

-- EllesmereUI resized a frame it built (its raid size changed, or a setting):
-- put Spotlight's size back, once, after it has finished.
local queued
function NS.QueueRebuild()
    if queued or NS.mode ~= "eui" or not laidOut then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        NS.Rebuild()
    end)
end

-- EllesmereUI's frames or Spotlight's own. Decided once per session: with
-- EllesmereUI's raid frames loaded, wait for them to finish starting, then
-- build the first frame through them; any failure means own frames.
local function ChooseMode(tries)
    if NS.mode then return end
    local E = NS.EUI
    if not (NS.db.useEUI and E and E.Present()) then
        NS.mode = "own"
    elseif InCombatLockdown() then
        dirty = "mode"      -- secure frames can't be set up in a fight; try again after it
        return
    else
        local ready, why = E.Ready()
        if ready then
            local b, err = E.Make("1_1", ViewFor(NS.db.grids[1]).box)
            if b then
                probe = b
                NS.mode = "eui"
            else
                NS.Print("EllesmereUI couldn't build the frames (" .. tostring(err) .. "). Using Spotlight's own.")
                NS.mode = "own"
            end
        elseif tries < 20 then
            C_Timer.After(0.5, function() ChooseMode(tries + 1) end)
            return
        else
            NS.Print("EllesmereUI's raid frames aren't ready (" .. tostring(why) .. "). Using Spotlight's own.")
            NS.mode = "own"
        end
    end
    NS.Rebuild()
    if NS.UI and NS.UI.RefreshAll then NS.UI.RefreshAll() end
end

---------------------------------------------------------
--  SECTION: A view: the box, its hover tab and its drag bar
---------------------------------------------------------
function MakeView()
    local view = { n = #views + 1, slots = {} }
    views[view.n] = view
    local box = CreateFrame("Frame", "SpotlightFrame" .. view.n, UIParent)
    box:SetFrameStrata("LOW")
    box:SetMovable(true)
    box:SetClampedToScreen(true)
    box:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    box:Hide()
    view.box = box

    -- Locked: a tab just outside the grid (the layout says which side) that
    -- shows only under the mouse. A plain button, so it works in a fight
    -- (unlocking itself doesn't).
    local tab = CreateFrame("Button", "SpotlightTab" .. view.n, box, "BackdropTemplate")
    tab:SetFrameStrata("MEDIUM")
    tab:SetSize(64, 14)
    tab:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 2)
    tab:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    do
        local r, g, b = NS.AccentColor()
        NS.UI.Backdrop(tab, 0.06, 0.06, 0.07, 0.95, r, g, b, 1)
    end
    tab.text = NS.UI.Text(tab, "Spotlight", "GameFontHighlightSmall")
    tab.text:SetPoint("CENTER")
    tab:SetAlpha(0)
    tab:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        GameTooltip:SetOwner(self, self.below and "ANCHOR_BOTTOM" or "ANCHOR_TOP")
        GameTooltip:AddLine(view.g and view.g.name or "Spotlight")
        GameTooltip:AddLine("Click to unlock.", 1, 1, 1)
        GameTooltip:AddLine("Right-click for settings.", 1, 1, 1)
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function(self)
        self:SetAlpha(0)
        GameTooltip:Hide()
    end)
    tab:SetScript("OnClick", function(_, mouse)
        if not view.g then return end
        if mouse == "RightButton" then NS.ShowConfig(view.g) else NS.SetLocked(view.g, false) end
    end)
    tab:Hide()
    view.tab = tab
    if NS.NoteThemeFonts then pcall(NS.NoteThemeFonts, tab) end

    -- Unlocked: a bar above the grid to drag it by.
    local handle = CreateFrame("Frame", nil, box, "BackdropTemplate")
    handle:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 2)
    handle:SetSize(300, 22)
    NS.UI.Backdrop(handle)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        if InCombatLockdown() then return end
        view.dragging = true
        box:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        box:StopMovingOrSizing()
        view.dragging = nil
        if not view.g then return end
        local point, _, rel, x, y = box:GetPoint()
        NS.L(view.g).pos = { point = point, rel = rel, x = x, y = y }
    end)
    -- FitHandle places these for the grid's width.
    handle.title = NS.UI.Text(handle, "Spotlight", "GameFontNormalSmall")
    handle.title:SetJustifyH("LEFT")
    handle.title:SetWordWrap(false)
    handle.lock = NS.UI.Button(handle, "Lock", 54, 18, function() NS.SetLocked(view.g, true) end)
    handle.settings = NS.UI.Button(handle, "Settings", 70, 18, function() NS.ShowConfig(view.g) end)
    handle.hint = NS.UI.Text(handle, "Drag to move. Click a frame to pick its unit.", "GameFontDisableSmall")
    handle.hint:SetJustifyH("LEFT")
    handle.hint:SetWordWrap(false)
    handle:Hide()
    view.handle = handle
    if NS.NoteThemeFonts then pcall(NS.NoteThemeFonts, handle) end
    return view
end

function NS.BuildFrames()
    local driver = CreateFrame("Frame")
    for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
        "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UNIT_TARGET", "UNIT_PET", "PLAYER_ROLES_ASSIGNED",
        "INSTANCE_ENCOUNTER_ENGAGE_UNIT" }) do
        pcall(driver.RegisterEvent, driver, e)
    end
    driver:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            -- Lock before the fight: the frames can't change inside one.
            for _, g in ipairs(NS.db.grids) do
                if not g.locked then NS.SetLocked(nil, true) break end
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if dirty == "mode" then
                dirty = nil
                ChooseMode(0)
            elseif dirty then
                NS.Rebuild()
            end
        elseif event == "UNIT_TARGET" then
            if derived then PaintAll() end
        elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED"
            or event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then      -- a boss unit has somebody else in it
            PaintAll()
        else
            NS.Rebuild()
        end
    end)
    -- "Target of target" and the like send no events of their own.
    local since = 0
    driver:SetScript("OnUpdate", function(_, elapsed)
        if not derived then return end
        since = since + elapsed
        if since < 0.25 then return end
        since = 0
        for i = 1, #buttons do
            local b = buttons[i]
            if IsDerived(b.unit) and (b:IsShown() or b.watch) then Paint(b) end
        end
    end)

    ChooseMode(0)
end
