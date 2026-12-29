---------------------------------------------------------
--  Spotlight - the slot menu
--  Author: Dranged
---------------------------------------------------------
-- A popout list under an unlocked frame, as Cell's Spotlight Frame has: one
-- row per thing a slot can show. Rows with an arrow open a second list beside
-- them: tanks and healers by number, and the people in your group for
-- Player, Player's Target and Player's Pet.
local ADDON, NS = ...
local UI = NS.UI

local issecret = issecretvalue or function() return false end
local ROW_H, PAD = 20, 3
local MAIN_W, SUB_W = 190, 170
local ROLE_W = 250             -- "Healer 2's Target" and who that is now
local PER_COLUMN = 20           -- a 40-player raid lists in two columns

local main, sub
local slot, cover       -- the slot being set, and the frame cover it opened from

---------------------------------------------------------
--  SECTION: The lists
---------------------------------------------------------
local function ClassColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function OpenSub(row)
    sub.owner = row
    sub:Fill(row.item.sub(), row.item.subWidth or SUB_W)
    sub:ClearAllPoints()
    sub:SetPoint("TOPLEFT", row, "TOPRIGHT", PAD + 1, PAD)
    sub:Show()
end

local function MakeRow(list)
    local row = CreateFrame("Button", nil, list)
    row:SetHeight(ROW_H)
    row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
    row:GetHighlightTexture():SetVertexColor(1, 1, 1)
    row:GetHighlightTexture():SetAlpha(0.08)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.text:SetPoint("LEFT", 8, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.arrow = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.arrow:SetPoint("RIGHT", -6, 0)
    row.arrow:SetText(">")
    row.hint = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.hint:SetPoint("RIGHT", -8, 0)
    row.hint:SetJustifyH("RIGHT")
    row.hint:SetWordWrap(false)
    row.text:SetPoint("RIGHT", row.hint, "LEFT", -4, 0)
    row:SetScript("OnEnter", function(self)
        if list ~= main then return end
        if self.item.sub then OpenSub(self) else sub:Hide() end
    end)
    row:SetScript("OnClick", function(self)
        local item = self.item
        if item.sub then OpenSub(self) return end
        if item.pick then item.pick() end
    end)
    return row
end

local function MakeList(name)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    UI.Backdrop(f, 0.03, 0.03, 0.035, 0.97)
    f.rows = {}
    f:Hide()

    -- items: { text, class = token for the colour, hint, header, off, sel, sub = function, pick = function }
    function f:Fill(items, width)
        local columns = math.max(1, math.ceil(#items / PER_COLUMN))
        local perCol = math.ceil(#items / columns)
        local r, g, b = NS.AccentColor()
        for i, item in ipairs(items) do
            local row = self.rows[i]
            if not row then
                row = MakeRow(self)
                self.rows[i] = row
                if NS.NoteThemeFonts then pcall(NS.NoteThemeFonts, row) end
            end
            row.item = item
            local col, pos = math.floor((i - 1) / perCol), (i - 1) % perCol
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", PAD + col * width, -PAD - pos * ROW_H)
            row:SetWidth(width)
            row.text:SetText(item.text)
            row.hint:SetText(item.hint or "")
            row.arrow:SetShown(item.sub ~= nil)
            row:EnableMouse(not (item.header or item.off))
            if item.header then row.text:SetTextColor(r, g, b)
            elseif item.off then row.text:SetTextColor(0.5, 0.5, 0.5)
            else row.text:SetTextColor(ClassColor(item.class)) end
            row.sel:SetColorTexture(r, g, b, 0.25)
            row.sel:SetShown(item.sel and true or false)
            row:Show()
        end
        for i = #items + 1, #self.rows do self.rows[i]:Hide() end
        self:SetSize(columns * width + PAD * 2, perCol * ROW_H + PAD * 2)
    end
    return f
end

---------------------------------------------------------
--  SECTION: What the rows are
---------------------------------------------------------
local function Pick(a)
    return function()
        local s = slot
        NS.CloseSlotMenu()
        NS.SetAssign(s, a)
    end
end

-- The people in your group, you included. of: nil | "target" | "pet".
local function Members(of)
    local cur = NS.GetAssign(slot)
    local items = {}
    for _, unit in ipairs(NS.GroupUnits()) do
        local name = UnitName(unit)
        if name and not issecret(name) then
            local _, class = UnitClass(unit)
            local a = { kind = "member", name = name, class = class, of = of }
            items[#items + 1] = { text = name, class = class, pick = Pick(a), sel = NS.SameAssign(a, cur) }
        end
    end
    if #items < 2 then items[#items + 1] = { text = "Nobody else in your group.", off = true } end
    return items
end

-- Tank 1-3 or Healer 1-3, then their targets. The hint names who fills it now.
local function Roles(kind)
    local cur = NS.GetAssign(slot)
    local items = {}
    for _, of in ipairs({ false, "target" }) do
        for n = 1, 3 do
            local a = { kind = kind, n = n, of = of or nil }
            local unit = NS.ResolveUnit({ kind = kind, n = n })
            local who = unit and UnitName(unit)
            if who and issecret(who) then who = nil end
            items[#items + 1] = { text = NS.AssignLabel(a), hint = who, pick = Pick(a), sel = NS.SameAssign(a, cur) }
        end
    end
    return items
end

local function MainItems()
    local cur = NS.GetAssign(slot)
    local kind, of = cur and cur.kind, cur and cur.of
    local items = { { text = "Slot " .. slot .. ": " .. (NS.AssignLabel(cur) or "empty"), header = true } }
    for _, k in ipairs(NS.FIXED_ORDER) do
        local a = { kind = k }
        items[#items + 1] = { text = NS.AssignLabel(a), pick = Pick(a), sel = kind == k }
    end
    items[#items + 1] = { text = "Tank", sel = kind == "tank", subWidth = ROLE_W, sub = function() return Roles("tank") end }
    items[#items + 1] = { text = "Healer", sel = kind == "healer", subWidth = ROLE_W, sub = function() return Roles("healer") end }
    items[#items + 1] = { text = "Player", sel = kind == "member" and not of, sub = function() return Members(nil) end }
    items[#items + 1] = { text = "Player's Target", sel = kind == "member" and of == "target",
        sub = function() return Members("target") end }
    items[#items + 1] = { text = "Player's Pet", sel = kind == "member" and of == "pet",
        sub = function() return Members("pet") end }
    local boss = { kind = "boss", n = 1 }
    items[#items + 1] = { text = NS.AssignLabel(boss), pick = Pick(boss), sel = kind == "boss" }
    items[#items + 1] = { text = "Clear", pick = Pick(nil), off = cur == nil }
    return items
end

---------------------------------------------------------
--  SECTION: Opening and closing
---------------------------------------------------------
local function Build()
    main = MakeList("SpotlightMenu")
    sub = MakeList("SpotlightSubMenu")
    sub:SetFrameLevel(main:GetFrameLevel() + 10)
    main:SetScript("OnHide", function() sub:Hide() end)
    tinsert(UISpecialFrames, "SpotlightMenu")       -- Esc closes it

    -- A click anywhere else closes it. A click on the frame it opened from is
    -- that frame's own to handle: it toggles the menu.
    pcall(main.RegisterEvent, main, "GLOBAL_MOUSE_DOWN")
    main:SetScript("OnEvent", function(self)
        if not self:IsShown() then return end
        if self:IsMouseOver() or (sub:IsShown() and sub:IsMouseOver()) then return end
        if cover and cover:IsMouseOver() then return end
        self:Hide()
    end)
end

-- Opens the menu under a slot's frame; a second call for the same slot closes it.
function NS.OpenSlotMenu(i, anchor)
    if not main then Build() end
    if main:IsShown() and slot == i then main:Hide() return end
    slot, cover = i, anchor
    sub:Hide()
    main:Fill(MainItems(), MAIN_W)
    main:ClearAllPoints()
    main:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    main:Show()
end

function NS.CloseSlotMenu()
    if main then main:Hide() end
end
