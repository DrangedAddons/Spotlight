---------------------------------------------------------
--  Spotlight - settings, spotlights, layouts, unit lookup
--  Author: Dranged
---------------------------------------------------------
-- A spotlight is a grid of up to 20 unit frames. There can be several, each
-- with its own slots, layouts, switches and load conditions (NS.db.grids).
-- Every function here that works on one takes it as its first argument, g.
--
-- Each slot of a spotlight shows what it is assigned to. An assignment:
--   { kind = "target" | "targettarget" | "focus" | "focustarget" | "player" | "pet"
--          | "boss" | "tank" | "healer" | "member",
--     n    = which tank / healer / boss (1, 2, ...),
--     name = the group member's name (kind "member"),
--     of   = nil (the unit itself) | "target" | "pet"   (boss, tank, healer, member; a boss has no pet) }
-- NS.ResolveUnit turns one into a unit token out of combat; the frame's secure
-- "unit" attribute carries it through a fight.
local ADDON, NS = ...

local issecret = issecretvalue or function() return false end
local MAX_SLOTS = 20      -- EllesmereUI caps its own Extra Frames at the same number
NS.MAX_SLOTS = MAX_SLOTS
NS.MAX_GRIDS = 8          -- spotlights; every frame of every one is in EllesmereUI's update passes
NS.MAX_BOSSES = 10        -- boss1..boss10 on the menu; the game fills as many as the fight has

-- Shared by every spotlight.
local DEFAULTS = {
    useEUI = true,      -- build the frames with EllesmereUI's raid frame code when it is running
    sample = true,      -- own frames: while unlocked, draw made-up units where nobody is
    theme = "auto",
    minimap = { hide = false },
}

-- One spotlight.
local GRID_DEFAULTS = {
    name = "Spotlight",
    enabled = true,
    locked = false,     -- unlocked: drag the grid, click a frame to pick its unit. A new one starts unlocked.
    showTag = true,     -- the small label saying what a frame is (Target, Tank 1)
    hideEmpty = true,   -- hide a frame while its unit isn't there
    perSize = true,     -- a layout of its own for a party and for each raid size
    layouts = {},       -- [tier] = { pos, cols, rows, grow, spacing, width, height }; see NS.Layout
    -- Load conditions: the spotlight shows where every ticked group type and place applies.
    load = { solo = true, party = true, raid = true,
             world = true, dungeon = true, raidInstance = true, bg = true,
             combat = "any" },      -- "any" | "in" | "out"
    assign = {},
}
local FIRST_ASSIGN = {
    { kind = "target" }, { kind = "targettarget" }, { kind = "tank", n = 1 }, { kind = "tank", n = 2 }, { kind = "focus" },
}

function NS.Print(msg)
    print("|cffffd100Spotlight:|r " .. tostring(msg))
end

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, vv in pairs(v) do t[k] = Copy(vv) end
    return t
end

local function Fill(db, defaults)
    for k, v in pairs(defaults) do
        if db[k] == nil then
            db[k] = Copy(v)
        elseif type(v) == "table" and type(db[k]) == "table" and next(v) ~= nil and #v == 0 then
            Fill(db[k], v)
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

function NS.UnitFramesProfile()
    return EUIProfile("EllesmereUIUnitFrames")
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
--  SECTION: The spotlights
---------------------------------------------------------
-- What a spotlight is doing this session and isn't saved: the layout picked
-- for editing, and the layout last on screen.
local runtime = setmetatable({}, { __mode = "k" })
local function RT(g)
    local r = runtime[g]
    if not r then r = {}; runtime[g] = r end
    return r
end

function NS.Grids()
    return NS.db.grids
end

local function UniqueName(base)
    local taken = {}
    for _, g in ipairs(NS.db.grids) do taken[g.name] = true end
    if not taken[base] then return base end
    local n = 2
    while taken[base .. " " .. n] do n = n + 1 end
    return base .. " " .. n
end

-- Moves every saved position of a spotlight, so a new or copied one doesn't
-- sit exactly on top of another.
local function Nudge(g, dy)
    for _, L in pairs(g.layouts) do
        if L.pos then L.pos.y = (L.pos.y or 0) + dy end
    end
end

-- A new spotlight: empty, or a copy of another (slots, layouts, switches and
-- load conditions). It starts unlocked, a little below the others.
function NS.NewGrid(from)
    local db = NS.db
    if #db.grids >= NS.MAX_GRIDS then return nil end
    local g
    if from then
        g = Copy(from)
        g.name = UniqueName(from.name .. " copy")
        Nudge(g, -80)
    else
        g = { name = UniqueName("Spotlight " .. (#db.grids + 1)) }
        g.layouts = { party = { pos = { point = "CENTER", rel = "CENTER", x = 0, y = 140 - 80 * #db.grids } } }
    end
    Fill(g, GRID_DEFAULTS)
    g.locked = false
    db.grids[#db.grids + 1] = g
    return g
end

-- Removes a spotlight. The last one stays. Out of combat.
function NS.DeleteGrid(g)
    local grids = NS.db.grids
    if #grids < 2 then return false end
    for i, other in ipairs(grids) do
        if other == g then
            table.remove(grids, i)
            if NS.DropGrid then NS.DropGrid(g) end
            return true
        end
    end
    return false
end

-- Load conditions: is this a place the spotlight is for? (Its group types are
-- checked where the grid is shown: the game does that part itself, in combat too.)
function NS.PlaceKey()
    local _, kind = IsInInstance()
    if kind == "party" or kind == "scenario" then return "dungeon" end
    if kind == "raid" then return "raidInstance" end
    if kind == "pvp" or kind == "arena" then return "bg" end
    return "world"
end

function NS.PlaceOk(g)
    return g.load[NS.PlaceKey()] ~= false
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
function NS.ActiveTier(g)
    if not g.perSize or not IsInRaid() then return "party" end
    local tier = NS.EUI and NS.EUI.Tier and NS.EUI.Tier()
    if tier then return tier end
    local n = GetNumGroupMembers() or 0
    if n <= 10 then return "10" elseif n <= 15 then return "15" elseif n <= 20 then return "20"
    elseif n <= 25 then return "25" elseif n <= 30 then return "30" end
    return "40"
end

-- The layout on screen: the one for your group, or the one picked in the
-- settings window while the spotlight is unlocked.
function NS.ShownTier(g)
    local edit = RT(g).editTier
    if edit and not g.locked and g.perSize then return edit end
    return NS.ActiveTier(g)
end

local LAYOUT_KEYS = { "pos", "cols", "rows", "grow", "spacing", "width", "height", "tab" }
local LAYOUT_DEFAULTS = { cols = 5, rows = 1, grow = "RIGHT", spacing = 0, tab = "TOPLEFT" }

-- Where the hover tab of a locked spotlight sits, just outside the grid:
-- { the tab's own point, the grid's point, x, y }. Each layout picks one, since
-- the side with room depends on where that layout puts the grid.
NS.TAB_SPOTS = {
    TOPLEFT = { "BOTTOMLEFT", "TOPLEFT", 0, 2 }, TOP = { "BOTTOM", "TOP", 0, 2 }, TOPRIGHT = { "BOTTOMRIGHT", "TOPRIGHT", 0, 2 },
    BOTTOMLEFT = { "TOPLEFT", "BOTTOMLEFT", 0, -2 }, BOTTOM = { "TOP", "BOTTOM", 0, -2 },
    BOTTOMRIGHT = { "TOPRIGHT", "BOTTOMRIGHT", 0, -2 },
    LEFT = { "RIGHT", "LEFT", -2, 0 }, RIGHT = { "LEFT", "RIGHT", 2, 0 },
}

local function CopyLayout(from, to)
    for _, k in ipairs(LAYOUT_KEYS) do to[k] = Copy(from[k]) end
end

-- The layout for a group size. One that doesn't exist yet starts as a copy of
-- the layout you were just using, with the frame size EllesmereUI uses there.
function NS.Layout(g, tier)
    local L = g.layouts[tier]
    if not L then
        L = {}
        local from = g.layouts[RT(g).lastTier or "party"] or g.layouts.party
        if from then
            CopyLayout(from, L)
            L.width, L.height = nil, nil
        end
        g.layouts[tier] = L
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

function NS.L(g)
    local tier = NS.ShownTier(g)
    local L = NS.Layout(g, tier)
    RT(g).lastTier = tier
    return L
end

-- Picks the layout to set up, from the settings window. Unlocks the spotlight,
-- so what the sliders change is what is on screen. nil: back to your group's.
function NS.EditTier(g, tier)
    if tier == NS.ActiveTier(g) then tier = nil end
    if tier and g.locked then
        if InCombatLockdown() then NS.Print("Not in combat.") return end
        g.locked = false
    end
    RT(g).editTier = tier
    NS.Rebuild(g)
    if NS.UI and NS.UI.RefreshAll then NS.UI.RefreshAll() end
end

function NS.SlotCount(g)
    local L = NS.L(g)
    return math.min(MAX_SLOTS, L.cols * L.rows)
end

-- Sets the columns or the rows. The other one gives way where the two would
-- make more than MAX_SLOTS frames.
function NS.SetGrid(g, key, n)
    local L = NS.L(g)
    local other = key == "cols" and "rows" or "cols"
    n = math.max(1, math.min(MAX_SLOTS, math.floor(n + 0.5)))
    L[key] = n
    L[other] = math.max(1, math.min(L[other], math.floor(MAX_SLOTS / n)))
    NS.Rebuild(g)
end

---------------------------------------------------------
--  SECTION: Copying a size from somewhere else
---------------------------------------------------------
local UNIT_FRAMES = {
    { "player", "Player frame" }, { "target", "Target frame" }, { "targettarget", "Target of Target" },
    { "focus", "Focus frame" }, { "pet", "Pet frame" },
}

-- What "Copy from" offers: EllesmereUI's party and raid frame sizes (one per
-- raid size it has), its unit frames, and this spotlight's own other layouts.
-- Each: { label, width, height, spacing } or { label, layout }.
function NS.Sources(g)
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
    local uf = NS.UnitFramesProfile()
    if uf then
        for _, item in ipairs(UNIT_FRAMES) do
            local u = uf[item[1]]
            -- The health bar's size: the frame without its cast bar and portrait.
            if type(u) == "table" and u.frameWidth and u.healthHeight then
                out[#out + 1] = { label = "EUI " .. item[2], width = Round(u.frameWidth), height = Round(u.healthHeight) }
            end
        end
    end
    local shown = NS.ShownTier(g)
    for _, tier in ipairs(NS.TIERS) do
        if tier ~= shown and g.layouts[tier] then
            out[#out + 1] = { label = NS.TierLabel(tier) .. " layout", layout = g.layouts[tier] }
        end
    end
    return out
end

-- An EllesmereUI source gives its frame size (and the raid frames' spacing).
-- Another layout gives everything, position included.
function NS.CopyFrom(g, src)
    if InCombatLockdown() then NS.Print("Not in combat.") return end
    local L = NS.L(g)
    if src.layout then
        CopyLayout(src.layout, L)
    else
        L.width, L.height = src.width or L.width, src.height or L.height
        if src.spacing then L.spacing = src.spacing end
    end
    NS.Rebuild(g)
    if NS.UI and NS.UI.RefreshAll then NS.UI.RefreshAll() end
end

---------------------------------------------------------
--  SECTION: Settings saved by older versions
---------------------------------------------------------
-- 0.1.0 saved a frame count and a frames-per-line count. Up to 0.3.0 there was
-- one layout at the top level (LAYOUT_KEYS without "tab"). Up to 0.4.0 there was one spotlight, its
-- settings at the top level.
local OLD_GRID_KEYS = { "enabled", "locked", "showTag", "hideEmpty", "perSize", "layouts", "assign" }

local function Migrate(db)
    if db.grids then return end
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

    local g = { name = "Spotlight 1" }
    local had = false
    for _, k in ipairs(OLD_GRID_KEYS) do
        if db[k] ~= nil then had = true end
        g[k], db[k] = db[k], nil
    end
    if db.showSolo ~= nil or db.showParty ~= nil or db.showRaid ~= nil then
        g.load = { solo = db.showSolo ~= false, party = db.showParty ~= false, raid = db.showRaid ~= false }
    end
    db.showSolo, db.showParty, db.showRaid = nil, nil, nil
    if not had then g.assign = Copy(FIRST_ASSIGN) end     -- a new install
    db.grids = { g }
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
-- live: with who fills a numbered boss, tank or healer right now, where the
-- game says: "Boss 1 (Chillhowl)", "Tank 2 (Aldric)'s Target".
function NS.AssignLabel(a, live)
    if not a then return nil end
    if FIXED[a.kind] then return FIXED[a.kind] end
    local base
    if a.kind == "boss" then base = "Boss " .. (a.n or 1)
    elseif a.kind == "tank" then base = "Tank " .. (a.n or 1)
    elseif a.kind == "healer" then base = "Healer " .. (a.n or 1)
    elseif a.kind == "member" then base = a.name or "?"
    else return nil end
    if live and a.kind ~= "member" then
        local unit = NS.ResolveUnit({ kind = a.kind, n = a.n })
        local who = unit and UnitExists(unit) and UnitName(unit)
        if who and not issecret(who) then base = base .. " (" .. who .. ")" end
    end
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
    if a.kind == "boss" then return "boss" .. (a.n or 1) .. (a.of == "target" and "target" or "") end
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

function NS.SetAssign(g, slot, a)
    g.assign[slot] = a or false
    NS.Rebuild(g)
end

function NS.GetAssign(g, slot)
    return g.assign[slot] or nil
end

---------------------------------------------------------
--  SECTION: Events and slash command
---------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" and name == ADDON then
        SpotlightCharDB = SpotlightCharDB or {}
        local db = SpotlightCharDB
        Migrate(db)
        Fill(db, DEFAULTS)
        for _, g in ipairs(db.grids) do Fill(g, GRID_DEFAULTS) end
        -- Up to 0.4.0 a boss slot always meant the boss's target.
        if (db.schema or 1) < 2 then
            for _, g in ipairs(db.grids) do
                for _, a in pairs(g.assign) do
                    if type(a) == "table" and a.kind == "boss" and not a.of then a.of = "target" end
                end
            end
            db.schema = 2
        end
        NS.db = db
        self:UnregisterEvent("ADDON_LOADED")
        self:RegisterEvent("PLAYER_LOGIN")
    elseif event == "PLAYER_LOGIN" then
        NS.BuildFrames()
    end
end)

-- Locks or unlocks one spotlight, or all of them (g nil). A locked one goes
-- back to your group's own layout.
function NS.SetLocked(g, on)
    if InCombatLockdown() then NS.Print("Not in combat.") return end
    for _, each in ipairs(NS.db.grids) do
        if g == nil or each == g then
            each.locked = on and true or false
            if each.locked then RT(each).editTier = nil end
        end
    end
    NS.Rebuild(g)
    if NS.UI and NS.UI.RefreshAll then NS.UI.RefreshAll() end
end

SLASH_SPOTLIGHT1 = "/spotlight"
SLASH_SPOTLIGHT2 = "/spot"
SlashCmdList.SPOTLIGHT = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if not NS.db then return end
    if msg == "lock" then NS.SetLocked(nil, true)
    elseif msg == "unlock" or msg == "edit" then NS.SetLocked(nil, false)
    else
        NS.ShowConfig()
    end
end
