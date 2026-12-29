---------------------------------------------------------
--  Spotlight - settings window, launcher, Options page
--  Author: Dranged
---------------------------------------------------------
local ADDON, NS = ...
local UI = NS.UI
local ICON = "Interface\\Icons\\INV_Misc_Lantern_01"
NS.ICON = ICON

local frame

local GROW = {
    { value = "RIGHT", label = "Across each row, then down" },
    { value = "DOWN", label = "Down each column, then across" },
}

local function Build()
    local db = NS.db
    frame = UI.Window({ name = "SpotlightConfig", title = "Spotlight", width = 560, height = 580 })
    local body = frame.body

    local function Set(key)
        return function(v) db[key] = v; NS.Rebuild() end
    end
    local function Get(key)
        return function() return db[key] end
    end

    -- Left column: switches.
    local y = 0
    local function Left(widget, step)
        widget:SetPoint("TOPLEFT", 0, y)
        y = y - (step or 28)
        return widget
    end
    Left(UI.Check(body, "Show the spotlight frames", Get("enabled"), function(v)
        db.enabled = v
        NS.Rebuild()
        UI.RefreshAll()
    end))
    -- When: each on its own, so the grid can stay up while you are alone.
    local when = {}
    for _, item in ipairs({ { "showSolo", "while solo" }, { "showParty", "in a party" }, { "showRaid", "in a raid" } }) do
        local c = UI.Check(body, "Show " .. item[2], Get(item[1]), Set(item[1]))
        c:SetPoint("TOPLEFT", 20, y)
        y = y - 26
        when[#when + 1] = c
    end
    y = y - 4
    Left(UI.Check(body, "Lock the frames in place", Get("locked"), function(v) NS.SetLocked(v) end))
    local hint = UI.Text(body, "Unlock to drag the grid, and to click a frame and pick what it shows.",
        "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 28, y + 2)
    hint:SetWidth(210)
    hint:SetWordWrap(true)
    y = y - 32
    local sample = Left(UI.Check(body, "Show sample units while unlocked", Get("sample"), Set("sample")))
    Left(UI.Check(body, "Label what each frame shows", Get("showTag"), Set("showTag")))
    Left(UI.Check(body, "Hide a frame while its unit is away", Get("hideEmpty"), Set("hideEmpty")))
    Left(UI.Check(body, "Show minimap button", function() return not db.minimap.hide end,
        function(v) UI.SetLauncherShown(db.minimap, v) end))
    -- With EllesmereUI's raid frames running, they build the frames: same look,
    -- buffs and debuffs, click and HoverCast bindings. Off: Spotlight draws its own.
    if NS.EUI and NS.EUI.Present() then
        Left(UI.Check(body, "Use EllesmereUI's raid frames", Get("useEUI"), function(v)
            db.useEUI = v
            NS.Print("Reload the UI to apply: /reload")
        end))
    end
    y = y - 8

    if NS.HasEllesmere() then
        Left(UI.Text(body, "Window look", "GameFontNormalSmall"), 16)
        Left(UI.Dropdown(body, 220, function()
            local items = {}
            for _, o in ipairs(NS.LookOptions()) do items[#items + 1] = { value = o.value, label = o.text } end
            return items
        end, Get("theme"), function(v) NS.SetLook(v) end), 34)
    end

    -- Right column: the layout for one group size.
    local ry = 0
    local function Right(widget, step)
        widget:SetPoint("TOPLEFT", 280, ry)
        ry = ry - (step or 44)
        return widget
    end
    local function LGet(key)
        return function() return NS.L()[key] end
    end
    local function LSet(key)
        return function(v) NS.L()[key] = v; NS.Rebuild() end
    end

    Right(UI.Check(body, "A layout for each group size", Get("perSize"), function(v)
        db.perSize = v
        NS.editTier = nil
        NS.Rebuild()
        UI.RefreshAll()
    end), 28)
    Right(UI.Text(body, "Layout", "GameFontNormalSmall"), 16)
    -- Which layout the settings below change. Picking one that isn't in use
    -- unlocks the grid and shows it, so it can be set up from anywhere.
    local layout = Right(UI.Dropdown(body, 230, function()
        local items, active = {}, NS.ActiveTier()
        for _, tier in ipairs(NS.TIERS) do
            items[#items + 1] = { value = tier, label = NS.TierLabel(tier) .. (tier == active and "  (in use now)" or "") }
        end
        return items
    end, NS.ShownTier, NS.EditTier), 26)
    local note = Right(UI.Text(body, "A party and each raid size keep their own place, shape and frame size.",
        "GameFontDisableSmall"), 32)
    note:SetWidth(230)
    note:SetWordWrap(true)

    -- Columns x rows. One gives way to the other past the most frames there can be.
    local cols, rows
    cols = Right(UI.Slider(body, "Columns", 1, NS.MAX_SLOTS, 1, 230, LGet("cols"), function(v)
        NS.SetGrid("cols", v)
        rows:Refresh()
    end))
    rows = Right(UI.Slider(body, "Rows", 1, NS.MAX_SLOTS, 1, 230, LGet("rows"), function(v)
        NS.SetGrid("rows", v)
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
        sources = NS.Sources()
        local items = {}
        for i, src in ipairs(sources) do
            local size = src.width and src.height and ("  " .. src.width .. " x " .. src.height) or ""
            items[#items + 1] = { value = i, label = src.label .. size }
        end
        return items
    end, function() return "Pick a size to copy" end, function(i)
        if sources[i] then NS.CopyFrom(sources[i]) end
    end), 34)

    local state = UI.Track({ Refresh = function()
        -- Sample units are for Spotlight's own frames: EllesmereUI's only ever show real units.
        if sample.SetActive then sample:SetActive(NS.mode ~= "eui") end
        if layout.SetActive then layout:SetActive(db.perSize) end
        for _, c in ipairs(when) do
            if c.SetActive then c:SetActive(db.enabled) end
        end
    end })
    state:Refresh()

    local reset = UI.Button(body, "Reset position", 120, 24, function()
        if InCombatLockdown() then NS.Print("Not in combat.") return end
        NS.L().pos = nil
        NS.PlaceBox()
    end)
    reset:SetPoint("BOTTOMLEFT", 0, 0)
    local close = UI.Button(body, "Close", 100, 24, function() frame:Hide() end)
    close:SetPoint("BOTTOMRIGHT", 0, 0)
end

function NS.ShowConfig()
    if not NS.db then return end
    if not frame then Build() end
    frame:Show()
end

function Spotlight_OnCompartmentClick()
    NS.ShowConfig()
end

UI.RegisterSettingsPage(ICON, "/spotlight", NS.ShowConfig)

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    if not NS.db then return end
    UI.Launcher({
        icon = ICON,
        db = NS.db.minimap,
        onLeft = NS.ShowConfig,
        lines = { "|cffffd100/spotlight unlock|r to set up the frames" },
    })
end)
