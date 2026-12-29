---------------------------------------------------------
--  Spotlight - settings window, launcher, Options page
--  Author: Dranged
---------------------------------------------------------
local ADDON, NS = ...
local UI = NS.UI
local ICON = "Interface\\Icons\\INV_Misc_Lantern_01"
NS.ICON = ICON

local frame
local selected      -- the spotlight the window is showing

local GROW = {
    { value = "RIGHT", label = "Across each row, then down" },
    { value = "DOWN", label = "Down each column, then across" },
}
local TAB = {
    { value = "TOPLEFT", label = "Above, left" }, { value = "TOP", label = "Above, centre" },
    { value = "TOPRIGHT", label = "Above, right" },
    { value = "BOTTOMLEFT", label = "Below, left" }, { value = "BOTTOM", label = "Below, centre" },
    { value = "BOTTOMRIGHT", label = "Below, right" },
    { value = "LEFT", label = "Left side" }, { value = "RIGHT", label = "Right side" },
}
local COMBAT = {
    { value = "any", label = "In and out of combat" },
    { value = "in", label = "Only in combat" },
    { value = "out", label = "Only out of combat" },
}
local GROUPS = { { "solo", "Solo" }, { "party", "In a party" }, { "raid", "In a raid" } }
local PLACES = {
    { "world", "In the open world" }, { "dungeon", "In a dungeon" },
    { "raidInstance", "In a raid instance" }, { "bg", "In a battleground" },
}

-- The spotlight the settings are for. A deleted one gives way to the first.
local function G()
    for _, g in ipairs(NS.db.grids) do
        if g == selected then return g end
    end
    selected = NS.db.grids[1]
    return selected
end

-- What the list says after a spotlight's name.
local function State(g)
    if not g.enabled then return "off" end
    if not g.locked then return "unlocked" end
    return nil
end

local function Build()
    local db = NS.db
    frame = UI.Window({ name = "SpotlightConfig", title = "Spotlight", width = 850, height = 620 })
    local body = frame.body
    local COL2, COL3 = 250, 560

    local function Heading(text, x, y)
        local h = UI.Text(body, text, "GameFontNormal")
        h:SetPoint("TOPLEFT", x, y)
        return h
    end
    local function Changed()
        NS.Rebuild(G())
        UI.RefreshAll()
    end
    -- A setting of the selected spotlight.
    local function Get(key)
        return function() return G()[key] end
    end
    local function Set(key)
        return function(v) G()[key] = v; Changed() end
    end

    ---------------------------------------------------------
    -- Column 1: the spotlights, and what they all share.
    ---------------------------------------------------------
    Heading("Spotlights", 0, 0)
    local list = UI.List(body, 220, 20, NS.MAX_GRIDS, function(row, g)
        local state = State(g)
        UI.RenderRow(row, g.name .. (state and ("  |cff808080" .. state .. "|r") or ""))
    end, function(_, g)
        selected = g
        UI.RefreshAll()
    end)
    list:SetPoint("TOPLEFT", 0, -20)
    UI.Track({ Refresh = function()
        list.selected = G()
        list:SetData(db.grids)
    end })

    local function Add(from)
        if InCombatLockdown() then NS.Print("Not in combat.") return end
        local g = NS.NewGrid(from)
        if not g then NS.Print("That's the most spotlights there can be: " .. NS.MAX_GRIDS .. ".") return end
        selected = g
        Changed()
    end
    local by = -20 - (NS.MAX_GRIDS * 20 + 4) - 6
    local new = UI.Button(body, "New", 70, 22, function() Add(nil) end)
    new:SetPoint("TOPLEFT", 0, by)
    local copy = UI.Button(body, "Copy", 70, 22, function() Add(G()) end)
    copy:SetPoint("LEFT", new, "RIGHT", 5, 0)
    -- Delete asks once: the button turns into "Sure?" until the next click or change.
    local delete, arming
    delete = UI.Button(body, "Delete", 70, 22, function()
        if InCombatLockdown() then NS.Print("Not in combat.") return end
        if not arming then
            arming = G()
            delete:SetText("Sure?")
            return
        end
        local g = arming
        arming = nil
        if g == G() and NS.DeleteGrid(g) then selected = nil end
        UI.RefreshAll()
    end)
    delete:SetPoint("LEFT", copy, "RIGHT", 5, 0)
    UI.Track({ Refresh = function()
        if arming ~= G() then arming = nil end
        if not arming then delete:SetText("Delete") end
        delete:SetEnabled(#db.grids > 1)
        local room = #db.grids < NS.MAX_GRIDS
        new:SetEnabled(room)
        copy:SetEnabled(room)
    end })

    local y = by - 40
    local function Left(widget, step)
        widget:SetPoint("TOPLEFT", 0, y)
        y = y - (step or 28)
        return widget
    end
    Heading("All spotlights", 0, y)
    y = y - 22
    local sample = Left(UI.Check(body, "Show sample units while unlocked", function() return db.sample end,
        function(v) db.sample = v; NS.Rebuild() end))
    Left(UI.Check(body, "Show minimap button", function() return not db.minimap.hide end,
        function(v) UI.SetLauncherShown(db.minimap, v) end))
    -- With EllesmereUI's raid frames running, they build the frames: same look,
    -- buffs and debuffs, click and HoverCast bindings. Off: Spotlight draws its own.
    if NS.EUI and NS.EUI.Present() then
        Left(UI.Check(body, "Use EllesmereUI's raid frames", function() return db.useEUI end, function(v)
            db.useEUI = v
            NS.Print("Reload the UI to apply: /reload")
        end))
    end
    if NS.HasEllesmere() then
        y = y - 6
        Left(UI.Text(body, "Window look", "GameFontNormalSmall"), 16)
        Left(UI.Dropdown(body, 220, function()
            local items = {}
            for _, o in ipairs(NS.LookOptions()) do items[#items + 1] = { value = o.value, label = o.text } end
            return items
        end, function() return db.theme end, function(v) NS.SetLook(v) end), 34)
    end

    ---------------------------------------------------------
    -- Column 2: the selected spotlight, and when it loads.
    ---------------------------------------------------------
    local my = 0
    local function Mid(widget, step, indent)
        widget:SetPoint("TOPLEFT", COL2 + (indent or 0), my)
        my = my - (step or 28)
        return widget
    end
    local title = Heading("", COL2, 0)
    UI.Track({ Refresh = function() title:SetText(G().name) end })
    my = -22
    Mid(UI.Text(body, "Name", "GameFontNormalSmall"), 16)
    Mid(UI.Edit(body, 220, false, Get("name"), function(text)
        text = text:match("^%s*(.-)%s*$")
        if text ~= "" then G().name = text end
        Changed()
    end), 32, 6)
    Mid(UI.Check(body, "Show this spotlight", Get("enabled"), Set("enabled")))
    Mid(UI.Check(body, "Lock it in place", Get("locked"), function(v) NS.SetLocked(G(), v) end))
    local hint = Mid(UI.Text(body, "Unlock to drag the grid, and to click a frame and pick what it shows.",
        "GameFontDisableSmall"), 32, 28)
    hint:SetWidth(240)
    hint:SetWordWrap(true)
    Mid(UI.Check(body, "Label what each frame shows", Get("showTag"), Set("showTag")))
    Mid(UI.Check(body, "Hide a frame while its unit is away", Get("hideEmpty"), Set("hideEmpty")), 36)

    -- Load conditions: the spotlight is there only where a ticked group type
    -- and a ticked place both apply, and the combat rule holds.
    Heading("Load conditions", COL2, my)
    my = my - 22
    local load = {}
    local function LoadCheck(item)
        local c = Mid(UI.Check(body, item[2], function() return G().load[item[1]] ~= false end, function(v)
            G().load[item[1]] = v
            Changed()
        end), 24)
        load[#load + 1] = c
    end
    Mid(UI.Text(body, "Group", "GameFontNormalSmall"), 16)
    for _, item in ipairs(GROUPS) do LoadCheck(item) end
    my = my - 6
    Mid(UI.Text(body, "Place", "GameFontNormalSmall"), 16)
    for _, item in ipairs(PLACES) do LoadCheck(item) end
    my = my - 6
    Mid(UI.Text(body, "Combat", "GameFontNormalSmall"), 16)
    load[#load + 1] = Mid(UI.Dropdown(body, 220, function() return COMBAT end,
        function() return G().load.combat or "any" end, function(v)
            G().load.combat = v
            Changed()
        end), 30)
    local loadNote = Mid(UI.Text(body, "", "GameFontDisableSmall"), 20)
    loadNote:SetWidth(260)
    loadNote:SetWordWrap(true)

    ---------------------------------------------------------
    -- Column 3: the selected spotlight's layout for one group size.
    ---------------------------------------------------------
    local ry = 0
    local function Right(widget, step)
        widget:SetPoint("TOPLEFT", COL3, ry)
        ry = ry - (step or 44)
        return widget
    end
    local function LGet(key)
        return function() return NS.L(G())[key] end
    end
    local function LSet(key)
        return function(v) NS.L(G())[key] = v; NS.Rebuild(G()) end
    end
    Heading("Layout", COL3, 0)
    ry = -22
    Right(UI.Check(body, "A layout for each group size", Get("perSize"), function(v)
        G().perSize = v
        NS.EditTier(G(), nil)
    end), 28)
    -- Which layout the settings below change. Picking one that isn't in use
    -- unlocks the spotlight and shows it, so it can be set up from anywhere.
    local layout = Right(UI.Dropdown(body, 230, function()
        local items, active = {}, NS.ActiveTier(G())
        for _, tier in ipairs(NS.TIERS) do
            items[#items + 1] = { value = tier, label = NS.TierLabel(tier) .. (tier == active and "  (in use now)" or "") }
        end
        return items
    end, function() return NS.ShownTier(G()) end, function(tier) NS.EditTier(G(), tier) end), 26)
    local note = Right(UI.Text(body, "A party and each raid size keep their own place, shape and frame size.",
        "GameFontDisableSmall"), 32)
    note:SetWidth(230)
    note:SetWordWrap(true)

    -- Columns x rows. One gives way to the other past the most frames there can be.
    local cols, rows
    cols = Right(UI.Slider(body, "Columns", 1, NS.MAX_SLOTS, 1, 230, LGet("cols"), function(v)
        NS.SetGrid(G(), "cols", v)
        rows:Refresh()
    end))
    rows = Right(UI.Slider(body, "Rows", 1, NS.MAX_SLOTS, 1, 230, LGet("rows"), function(v)
        NS.SetGrid(G(), "rows", v)
        cols:Refresh()
    end), 36)
    Right(UI.Text(body, "Up to " .. NS.MAX_SLOTS .. " frames.", "GameFontDisableSmall"), 20)
    Right(UI.Text(body, "Slot order", "GameFontNormalSmall"), 16)
    Right(UI.Dropdown(body, 230, function() return GROW end, LGet("grow"), LSet("grow")), 34)
    Right(UI.Slider(body, "Spacing", 0, 20, 1, 230, LGet("spacing"), LSet("spacing")))
    Right(UI.Slider(body, "Frame width", 40, 300, 1, 230, LGet("width"), LSet("width")))
    Right(UI.Slider(body, "Frame height", 20, 150, 1, 230, LGet("height"), LSet("height")), 40)

    -- Takes a frame size from EllesmereUI's raid, party or unit frames, or a
    -- whole layout from another group size.
    local sources = {}
    Right(UI.Text(body, "Copy from", "GameFontNormalSmall"), 16)
    Right(UI.Dropdown(body, 230, function()
        sources = NS.Sources(G())
        local items = {}
        for i, src in ipairs(sources) do
            local size = src.width and src.height and ("  " .. src.width .. " x " .. src.height) or ""
            items[#items + 1] = { value = i, label = src.label .. size }
        end
        return items
    end, function() return "Pick a size to copy" end, function(i)
        if sources[i] then NS.CopyFrom(G(), sources[i]) end
    end), 30)
    -- The tab that unlocks a locked spotlight: which side of the grid it is on.
    Right(UI.Text(body, "Unlock tab", "GameFontNormalSmall"), 16)
    Right(UI.Dropdown(body, 230, function() return TAB end, LGet("tab"), LSet("tab")), 32)
    Right(UI.Button(body, "Reset position", 120, 22, function()
        if InCombatLockdown() then NS.Print("Not in combat.") return end
        NS.L(G()).pos = nil
        NS.PlaceBox(G())
    end))

    local state = UI.Track({ Refresh = function()
        local g = G()
        -- Sample units are for Spotlight's own frames: EllesmereUI's only ever show real units.
        if sample.SetActive then sample:SetActive(NS.mode ~= "eui") end
        if layout.SetActive then layout:SetActive(g.perSize) end
        for _, c in ipairs(load) do
            if c.SetActive then c:SetActive(g.enabled) end
        end
        -- Says why a spotlight you can't see isn't there.
        local ld = g.load
        if not (ld.solo or ld.party or ld.raid) then
            loadNote:SetText("|cffff6060No group type is ticked: it never loads.|r")
        elseif not (ld.world or ld.dungeon or ld.raidInstance or ld.bg) then
            loadNote:SetText("|cffff6060No place is ticked: it never loads.|r")
        elseif not g.locked then
            loadNote:SetText("Unlocked, it shows everywhere.")
        else
            loadNote:SetText("")
        end
    end })
    state:Refresh()

    local close = UI.Button(body, "Close", 100, 24, function() frame:Hide() end)
    close:SetPoint("BOTTOMRIGHT", 0, 0)
end

-- Opens the settings, on one spotlight if given.
function NS.ShowConfig(g)
    if not NS.db then return end
    if type(g) == "table" and g.layouts then selected = g end
    if not frame then Build() end
    frame:Show()
    UI.RefreshAll()
end

function Spotlight_OnCompartmentClick()
    NS.ShowConfig()
end

UI.RegisterSettingsPage(ICON, "/spotlight", function() NS.ShowConfig() end)

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    if not NS.db then return end
    UI.Launcher({
        icon = ICON,
        db = NS.db.minimap,
        onLeft = function() NS.ShowConfig() end,
        lines = { "|cffffd100/spotlight unlock|r to set up the frames" },
    })
end)
