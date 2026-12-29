---------------------------------------------------------
--  Spotlight - settings, slot assignments, unit lookup
--  Author: Dranged
---------------------------------------------------------
-- A grid of up to 20 unit frames, each showing what its slot
-- is assigned to. An assignment is a table:
--   { kind = "target" | "targettarget" | "focus" | "focustarget" | "player" | "pet"
--          | "boss" | "tank" | "healer" | "member",
--     n    = which tank / healer / boss (1, 2, ...),
--     name = the group member's name (kind "member"),
--     of   = nil (the unit itself) | "target" | "pet"   (tank, healer, member) }
-- NS.ResolveUnit turns one into a unit token out of combat; the frame's secure
-- "unit" attribute carries it through a fight.
local ADDON, NS = ...

local MAX_SLOTS = 20      -- EllesmereUI caps its own Extra Frames at the same number
NS.MAX_SLOTS = MAX_SLOTS

local DEFAULTS = {
    enabled = true,
    locked = false,     -- unlocked: drag the grid, click a frame to assign it. A new install starts unlocked.
    showSolo = true,    -- when the grid shows: alone, in a party, in a raid
    showParty = true,
    showRaid = true,
    perSize = true,     -- a layout of its own for a party and for each raid size
    layouts = {},       -- [tier] = { pos, cols, rows, grow, spacing, width, height }; see NS.Layout
    useEUI = true,      -- build the frames with EllesmereUI's raid frame code when it is running
    showTag = true,     -- the small label saying what a frame is (Target, Tank 1)
    hideEmpty = true,   -- hide a frame while its unit isn't there
    sample = true,      -- own frames: while unlocked, draw made-up units where nobody is
    theme = "auto",
    minimap = { hide = false },
    assign = {
        { kind = "target" },
        { kind = "targettarget" },
        { kind = "tank", n = 1 },
        { kind = "tank", n = 2 },
        { kind = "focus" },
    },
}

function NS.Print(msg)
    print("|cffffd100Spotlight:|r " .. tostring(msg))
end

local function Fill(db, defaults)
    for k, v in pairs(defaults) do
        if db[k] == nil then
            if type(v) == "table" then
                db[k] = {}
                Fill(db[k], v)
                for i, item in ipairs(v) do if db[k][i] == nil then db[k][i] = item end end
            else
                db[k] = v
            end
        end
    end
end

---------------------------------------------------------
--  SECTION: EllesmereUI's frame settings
---------------------------------------------------------
-- Read-only: the active profile's settings for one EllesmereUI module, from the
-- module itself when it is running (defaults filled in), else as saved.
local function EUIProfile(module)
    local E = _G.EllesmereUI
    local reg = type(E) == "table" and rawget(E, "_ModuleNS")
    local ns = type(reg) == "table" and rawget(reg, module)
    local live = type(ns) == "table" and type(ns.db) == "table" and ns.db.profile
    if type(live) == "table" then return live end
    local db = EllesmereUIDB
    if type(db) ~= "table" or type(db.profiles) ~= "table" then return nil end
    local p = db.profiles[db.activeProfile or "Default"]
    local saved = p and p.addons and p.addons[module]
    return type(saved) == "table" and saved or nil
end

function NS.RaidProfile()
    return EUIProfile("EllesmereUIRaidFrames")
end

local function Round(n)
    return type(n) == "number" and math.floor(n + 0.5) or nil
end

-- A raid size EllesmereUI has its own frame size for, or nil.
local function RaidOverride(rf, tier)
    local all = rf.raidSizeOverrides
    local ov = type(all) == "table" and (all[tonumber(tier)] or all[tostring(tier)])
    if type(ov) == "table" and (ov.width or ov.height) then return ov end
end

-- The size EllesmereUI gives a frame in a party or in a raid of that size.
function NS.EUISize(tier)
    local rf = NS.RaidProfile()
    if not rf then return nil end
    if tier == "party" then
        return Round(rf.partyFrameWidth or rf.frameWidth), Round(rf.partyFrameHeight or rf.frameHeight)
    end
    local ov = RaidOverride(rf, tier)
    return Round(ov and ov.width or rf.frameWidth), Round(ov and ov.height or rf.frameHeight)
end

---------------------------------------------------------
--  SECTION: Layouts, one per group size
---------------------------------------------------------
-- The sizes EllesmereUI's raid frames switch between, plus a party (which is
-- also you alone). Each has its own position, shape and frame size.
NS.TIERS = { "party", "10", "15", "20", "25", "30", "40" }
local TIER_LABEL = { party = "Party" }

function NS.TierLabel(tier)
    return TIER_LABEL[tier] or (tier .. " Man")
end

-- The group size in force. In a raid this asks EllesmereUI, so the grid changes
-- at the member counts its raid frames change at; without it, at the usual ones.
function NS.ActiveTier()
    if not NS.db.perSize or not IsInRaid() then return "party" end
    local tier = NS.EUI and NS.EUI.Tier and NS.EUI.Tier()
    if tier then return tier end
    local n = GetNumGroupMembers() or 0
    if n <= 10 then return "10" elseif n <= 15 then return "15" elseif n <= 20 then return "20"
    elseif n <= 25 then return "25" elseif n <= 30 then return "30" end
    return "40"
end

-- The layout on screen: the one for your group, or the one picked in the
-- settings window while the grid is unlocked.
function NS.ShownTier()
    if NS.editTier and not NS.db.locked and NS.db.perSize then return NS.editTier end
    return NS.ActiveTier()
end

local LAYOUT_KEYS = { "pos", "cols", "rows", "grow", "spacing", "width", "height" }
local LAYOUT_DEFAULTS = { cols = 5, rows = 1, grow = "RIGHT", spacing = 0 }
local lastTier      -- the layout last on screen: a new one starts as its copy

local function CopyLayout(from, to)
    for _, k in ipairs(LAYOUT_KEYS) do
        local v = from[k]
        if type(v) == "table" then
            to[k] = {}
            for kk, vv in pairs(v) do to[k][kk] = vv end
        else
            to[k] = v
        end
    end
end

-- The layout for a group size. One that doesn't exist yet starts as a copy of
-- the layout you were just using, with the frame size EllesmereUI uses there.
function NS.Layout(tier)
    local db = NS.db
    local L = db.layouts[tier]
    if not L then
        L = {}
        local from = db.layouts[lastTier or "party"] or db.layouts.party
        if from then
            CopyLayout(from, L)
            L.width, L.height = nil, nil
        end
        db.layouts[tier] = L
    end
    for k, v in pairs(LAYOUT_DEFAULTS) do
        if L[k] == nil then L[k] = v end
    end
    if not L.width or not L.height then
        local w, h = NS.EUISize(tier)
        L.width, L.height = L.width or w or 125, L.height or h or 60
    end
    return L
end

function NS.L()
    local tier = NS.ShownTier()
    local L = NS.Layout(tier)
    lastTier = tier
    return L
end

-- Picks the layout to set up, from the settings window. Unlocks the grid, so
-- what the sliders change is what is on screen. nil: back to your group's.
function NS.EditTier(tier)
    if tier == NS.ActiveTier() then tier = nil end
    if tier and NS.db.locked then
        if InCombatLockdown() then NS.Print("Not in combat.") return end
        NS.db.locked = false
    end
    NS.editTier = tier
    NS.Rebuild()
    if NS.UI and NS.UI.RefreshAll then NS.UI.RefreshAll() end
end

function NS.SlotCount()
    local L = NS.L()
    return math.min(MAX_SLOTS, L.cols * L.rows)
end

-- Sets the columns or the rows. The other one gives way where the two would
-- make more than MAX_SLOTS frames.
function NS.SetGrid(key, n)
    local L = NS.L()
    local other = key == "cols" and "rows" or "cols"
    n = math.max(1, math.min(MAX_SLOTS, math.floor(n + 0.5)))
    L[key] = n
    L[other] = math.max(1, math.min(L[other], math.floor(MAX_SLOTS / n)))
    NS.Rebuild()
end

function NS.FrameSize()
    local L = NS.L()
    return L.width, L.height
end

---------------------------------------------------------
--  SECTION: Copying a size from somewhere else
---------------------------------------------------------
local UNIT_FRAMES = {
    { "player", "Player frame" }, { "target", "Target frame" }, { "targettarget", "Target of Target" },
    { "focus", "Focus frame" }, { "pet", "Pet frame" },
}

-- What "Copy from" offers: EllesmereUI's party and raid frame sizes (one per
-- raid size it has), its unit frames, and Spotlight's own other layouts.
-- Each: { label, width, height, spacing } or { label, layout }.
function NS.Sources()
    local out = {}
    local rf = NS.RaidProfile()
    if rf then
        local w, h = NS.EUISize("party")
        out[#out + 1] = { label = "EUI Party frames", width = w, height = h }
        local gap = Round(rf.cellSpacing)
        for _, tier in ipairs({ "10", "15", "20", "25", "30", "40" }) do
            if tier == "20" or RaidOverride(rf, tier) then
                w, h = NS.EUISize(tier)
                out[#out + 1] = { label = "EUI " .. tier .. " Man raid", width = w, height = h, spacing = gap }
            end
        end
    end
    local uf = EUIProfile("EllesmereUIUnitFrames")
    if uf then
        for _, item in ipairs(UNIT_FRAMES) do
            local u = uf[item[1]]
            -- The health bar's size: the frame without its cast bar and portrait.
            if type(u) == "table" and u.frameWidth and u.healthHeight then
                out[#out + 1] = { label = "EUI " .. item[2], width = Round(u.frameWidth), height = Round(u.healthHeight) }
            end
        end
    end
    local shown = NS.ShownTier()
    for _, tier in ipairs(NS.TIERS) do
        if tier ~= shown and NS.db.layouts[tier] then
            out[#out + 1] = { label = "Spotlight " .. NS.TierLabel(tier) .. " layout", layout = NS.db.layouts[tier] }
        end
    end
    return out
end

-- An EllesmereUI source gives its frame size (and the raid frames' spacing).
-- Another Spotlight layout gives everything, position included.
function NS.CopyFrom(src)
    if InCombatLockdown() then NS.Print("Not in combat.") return end
    local L = NS.L()
    if src.layout then
        CopyLayout(src.layout, L)
    else
        L.width, L.height = src.width or L.width, src.height or L.height
        if src.spacing then L.spacing = src.spacing end
    end
    NS.PlaceBox()
    NS.Rebuild()
    if NS.UI and NS.UI.RefreshAll then NS.UI.RefreshAll() end
end

-- 0.1.0 saved a frame count and a frames-per-line count; up to 0.3.0 there
-- was one layout, kept at the top level of the settings.
local function Migrate(db)
    if db.slots then
        if not db.cols then
            local per = math.max(1, math.min(db.perLine or db.slots, db.slots))
            local lines = math.ceil(db.slots / per)
            if db.grow == "DOWN" then db.cols, db.rows = lines, per else db.cols, db.rows = per, lines end
            while db.cols * db.rows > MAX_SLOTS do
                if db.rows > 1 then db.rows = db.rows - 1 else db.cols = db.cols - 1 end
            end
        end
        db.slots, db.perLine = nil, nil
    end
    if not db.layouts and (db.cols or db.pos or db.width) then
        local L = {}
        CopyLayout(db, L)
        -- "Same size as the raid frames" was on: take the size from EllesmereUI again.
        if db.matchRaid ~= false then L.width, L.height = nil, nil end
        db.layouts = { party = L }
    end
    for _, k in ipairs(LAYOUT_KEYS) do db[k] = nil end
    db.matchRaid = nil
end

---------------------------------------------------------
--  SECTION: Assignments
---------------------------------------------------------
local FIXED = {
    target = "Target", targettarget = "Target of Target", focus = "Focus", focustarget = "Focus Target",
    player = "Me", pet = "My Pet",
}
NS.FIXED_ORDER = { "target", "targettarget", "focus", "focustarget", "player", "pet" }

-- What a slot shows, in words: "Target", "Tank 2", "Fenwick's Target".
function NS.AssignLabel(a)
    if not a then return nil end
    if FIXED[a.kind] then return FIXED[a.kind] end
    if a.kind == "boss" then return "Boss " .. (a.n or 1) .. " Target" end
    local base
    if a.kind == "tank" then base = "Tank " .. (a.n or 1)
    elseif a.kind == "healer" then base = "Healer " .. (a.n or 1)
    elseif a.kind == "member" then base = a.name or "?"
    else return nil end
    if a.of == "target" then return base .. "'s Target" end
    if a.of == "pet" then return base .. "'s Pet" end
    return base
end

function NS.SameAssign(a, b)
    if not a or not b then return a == b end
    return a.kind == b.kind and (a.n or 1) == (b.n or 1) and a.name == b.name and a.of == b.of
end

-- Every unit token of the group, you included, in roster order.
function NS.GroupUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        if IsInGroup() then
            for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
        end
    end
    return units
end

-- The raid roster's own role column marks main tanks where no role was picked.
local function IsRole(unit, want)
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
    if role == want then return true end
    if want == "TANK" and IsInRaid() then
        local i = tonumber(unit:match("^raid(%d+)$"))
        if i then
            local _, _, _, _, _, _, _, _, _, rosterRole = GetRaidRosterInfo(i)
            return rosterRole == "MAINTANK"
        end
    end
    return false
end

local function PetOf(unit)
    if unit == "player" then return "pet" end
    local kind, i = unit:match("^(%a+)(%d+)$")
    return kind and (kind .. "pet" .. i) or nil
end

-- The unit token for an assignment right now, or nil when nobody fills it.
function NS.ResolveUnit(a)
    if not a then return nil end
    if FIXED[a.kind] then return a.kind end
    if a.kind == "boss" then return "boss" .. (a.n or 1) .. "target" end
    local unit
    if a.kind == "member" then
        for _, u in ipairs(NS.GroupUnits()) do
            if UnitName(u) == a.name then unit = u break end
        end
    else
        local want, seen = a.kind == "tank" and "TANK" or "HEALER", 0
        for _, u in ipairs(NS.GroupUnits()) do
            if IsRole(u, want) then
                seen = seen + 1
                if seen == (a.n or 1) then unit = u break end
            end
        end
    end
    if not unit then return nil end
    if a.of == "target" then return unit .. "target" end
    if a.of == "pet" then return PetOf(unit) end
    return unit
end

function NS.SetAssign(slot, a)
    NS.db.assign[slot] = a or false
    NS.Rebuild()
end

function NS.GetAssign(slot)
    return NS.db.assign[slot] or nil
end

---------------------------------------------------------
--  SECTION: Events and slash command
---------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == ADDON then
        SpotlightCharDB = SpotlightCharDB or {}
        Migrate(SpotlightCharDB)
        Fill(SpotlightCharDB, DEFAULTS)
        NS.db = SpotlightCharDB
        self:UnregisterEvent("ADDON_LOADED")
        self:RegisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_LOGIN" then
        NS.BuildFrames()
    end
end)

function NS.SetLocked(on)
    if InCombatLockdown() then NS.Print("Not in combat.") return end
    NS.db.locked = on and true or false
    if NS.db.locked then NS.editTier = nil end     -- locked: your group's own layout again
    NS.Rebuild()
    if NS.UI and NS.UI.RefreshAll then NS.UI.RefreshAll() end
end

SLASH_SPOTLIGHT1 = "/spotlight"
SLASH_SPOTLIGHT2 = "/spot"
SlashCmdList.SPOTLIGHT = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if not NS.db then return end
    if msg == "lock" then NS.SetLocked(true)
    elseif msg == "unlock" or msg == "edit" then NS.SetLocked(false)
    else
        NS.ShowConfig()
    end
end
