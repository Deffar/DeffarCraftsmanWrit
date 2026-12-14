-- Deffar Craftsman's Writ: the window. A flat table in the look of Deffar Profession Profit (plans/dpp-style.md): one row per writ with an [A]/[T]
-- button, the goods' icon and name, rank, the hand-in zone, what the document and the goods cost at the auction house, the reputation and the
-- cost of one reputation point. Click a heading to sort. Shift-click a row: the price details open under that row (the rows below move down); Ctrl-click: pin the hand-in on the
-- map. The sorting and filtering are in Calc.lua, the searching in Shopping.lua, the pin in Waypoint.lua; this file only draws and routes clicks.
local addonName, F = ...
local U = {}
F.UI = U

local SIDE = 8
local ROW_H, ROW_GAP, PAGE = 22, 1, 12   -- (12 rows a page, as Deffar Profession Profit's list)
local ABTN, ICON = 22, 18
local HANDLE_H = 30                       -- the title bar: the drag handle covers it
local TAB_Y, TAB_H, TAB_W = HANDLE_H, 24, 112   -- the tab strip under the title bar, as Profession Profit's (flat tabs, a thin rule beneath): All and a tab per continent
local TAB_SHIFT = TAB_H + 1                -- everything below the strip is that much lower
local REP_BAR_Y = 30 + TAB_SHIFT + 5           -- the reputation bar under the tab strip, and the faction's line under the bar
local REP_BAR_H = 8
local REP_Y = REP_BAR_Y + REP_BAR_H + 4
local FAVOR_H = 24                           -- the Merchant's Favor counter: the bar and the faction's line together (REP_Y + a line's 12 - REP_BAR_Y)
local CHECK_Y, ROW_PITCH = 52 + TAB_SHIFT + 17, 24   -- the toolbar's rows (View, Filters) as Profession Profit's captioned rows
local CAPTION_W, SLOT_W = 58, 124             -- a row's caption, and the fixed column width of a check box
-- The View row: its caption, three check boxes in slots, the Pouch box, then the Search label and box at the right edge. The box is 170 wide at most and is made
-- narrower (to SEARCH_MIN) when the window leaves less room than that after the Pouch box, so the two never overlap.
local POUCH_W, SEARCH_W, SEARCH_MIN, SEARCH_LABEL_W, VIEW_GAP = 60, 170, 60, 42, 14
local HEAD_Y = CHECK_Y + ROW_PITCH + 26
local ROWS_Y = HEAD_Y + 18
local FOOT_Y = ROWS_Y + PAGE * (ROW_H + ROW_GAP) + 4   -- (the footer's top with no detail panel open)
local DETAIL_LINE = 17   -- one item line of the detail panel
local NAME_X = SIDE + 3 + ABTN + 4 + ICON + 4
local NAME_MIN, NAME_MAX, GAP, COL_PAD = 100, 140, 6, 2   -- the name column asks for its longest name inside this (a longer one is cut: 150 writs have long names, and the window should stay near Profession Profit's width); the columns hug their text

local GOLD, TEXT, GREY = { 1, 0.82, 0 }, { 0.90, 0.90, 0.92 }, { 0.70, 0.70, 0.73 }
local GREEN, RED = { 0.35, 0.90, 0.35 }, { 1, 0.40, 0.40 }
local DIVIDER = { 0.30, 0.30, 0.30 }
-- Forever Delete Junk's flat look, as Profession Profit has it: rows alternate between two dark shades, a row under the pointer is lit gold-ish, the
-- one whose detail panel is open a little; tabs have no border.
local ROW, ROWALT = { 0.035, 0.035, 0.04, 0.9 }, { 0.065, 0.065, 0.073, 1 }
local ROWHOVER, ROWPICK = { 0.075, 0.065, 0.025, 0.95 }, { 0.055, 0.05, 0.02, 0.95 }
local TAB_BAR, TAB_ON, TAB_HOVER = { 0.035, 0.035, 0.04, 1 }, { 0.085, 0.07, 0.02, 1 }, { 0.07, 0.07, 0.075, 1 }

-- The columns after the name, left to right. `sort` is the key a click on the heading sorts by. Each column is as wide as its widest text
-- (U.Widths), as Profession Profit's.
local COLS = {
    { key = "rank",   head = "Rank",    sort = "rank",   left = true },
    { key = "zone",   head = "Zone",    sort = "zone",   left = true },
    { key = "rep",    head = "Rep",     sort = "rep" },
    { key = "perrep", head = "Per rep", sort = "perrep" },
    { key = "pouch",  head = "Pouch",   sort = "pouch", optional = true },   -- (only with the "Show pouch column" switch)
    { key = "doc",    head = "Writ",    sort = "doc" },
    { key = "goods",  head = "Items",   sort = "goods" },
    { key = "total",  head = "Total",   sort = "total" },
}

-- The columns shown: all of them, the optional ones only when their switch is on.
local function Cols()
    local list = {}
    for _, col in ipairs(COLS) do
        if not col.optional or F.db.showPouch then list[#list + 1] = col end
    end
    return list
end

local state = { page = 1, selected = nil, search = "", bags = false }   -- bags: the In bags tab is showing (not saved: the window opens on All)
local frame, rows, headings = nil, {}, {}
local data = { list = {} }
U.state, U.rows, U.headings, U.data = state, rows, headings, data   -- (the tests reach the window through these)

local function Color(texture, color) texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1) end

local function Box(target, fill, border)
    local background = target:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(target)
    Color(background, fill)
    local edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local edge = target:CreateTexture(nil, "BORDER")
        if side == "TOP" or side == "BOTTOM" then
            edge:SetPoint(side .. "LEFT", target, side .. "LEFT")
            edge:SetPoint(side .. "RIGHT", target, side .. "RIGHT")
            edge:SetHeight(1)
        else
            edge:SetPoint("TOP" .. side, target, "TOP" .. side)
            edge:SetPoint("BOTTOM" .. side, target, "BOTTOM" .. side)
            edge:SetWidth(1)
        end
        Color(edge, border)
        edges[#edges + 1] = edge
    end
    return background, edges
end

local function Text(parent, template, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    local c = color or TEXT
    fs:SetTextColor(c[1], c[2], c[3])
    return fs
end

local function SetText(fs, text, color)
    fs:SetText(text)
    local c = color or TEXT
    fs:SetTextColor(c[1], c[2], c[3])
end

local function HideTip()
    if type(GameTooltip) == "table" then GameTooltip:Hide() end
end

---------------------------------------------------------------------------
-- Widgets: a flat button (a golden border when it can act, greyed out when it cannot), a check box, a search box
---------------------------------------------------------------------------

local function PaintButton(button)
    local fill, border = { 0.06, 0.06, 0.07 }, { 0.34, 0.34, 0.37 }
    if button.hover then fill = { 0.10, 0.10, 0.12 } end
    if button.pressed then fill = { 0.14, 0.14, 0.16 } end
    if button.gold then border = GOLD end
    if button.edge and not button.idle then border = button.edge end   -- (a button with a border colour of its own: the Accept button's green)
    if button.idle then fill = { 0.04, 0.04, 0.045 } end
    Color(button.fill, fill)
    for _, edge in ipairs(button.edges) do Color(edge, border) end
    local c = button.idle and { 0.36, 0.36, 0.38 } or (button.accent or TEXT)
    button.label:SetTextColor(c[1], c[2], c[3])
end

-- The X that closes a window: an earthy red label (the same red as Profession Profit's Style.lua RUST).
local CLOSE_RED = { 0.78, 0.38, 0.33 }
-- A pop-up list that Escape closes (only the list: the window under it stays). It takes the keyboard while it is shown, lets every other key through and
-- keeps Escape from also opening the game menu; frames in UISpecialFrames would close the window under them as well, and an unnamed frame cannot be in it.
local function EscapeClose(popup)
    if type(popup.EnableKeyboard) ~= "function" or type(popup.HookScript) ~= "function" then return end
    popup:SetScript("OnKeyDown", function(self, key)
        local propagate = type(self.SetPropagateKeyboardInput) == "function"
        if key == "ESCAPE" then
            if propagate then self:SetPropagateKeyboardInput(false) end
            self:Hide()
        elseif propagate then
            self:SetPropagateKeyboardInput(true)
        end
    end)
    popup:HookScript("OnShow", function(self) self:EnableKeyboard(true) end)
    popup:HookScript("OnHide", function(self) self:EnableKeyboard(false) end)
end

local function CloseStyle(button)
    button.accent = CLOSE_RED
    PaintButton(button)
end

local function SetReady(button, ready)
    button.gold = ready == true
    button.idle = ready ~= true
    PaintButton(button)
end

-- The flat look and the hover / press feel of a button, put on a frame that already exists (the secure Accept button is made with its own template):
-- the box, the centred label, a lighter fill on hover, a lighter one still while pressed, reset on leave, mouse-up and hide. Every button goes through this.
local function Skin(button, text)
    button.pressed = false
    button.fill, button.edges = Box(button, { 0.06, 0.06, 0.07 }, { 0.34, 0.34, 0.37 })
    button.label = Text(button, nil, TEXT, "CENTER")
    button.label:SetPoint("CENTER")
    button.label:SetText(text)
    button:HookScript("OnEnter", function(self) self.hover = true; PaintButton(self) end)
    button:HookScript("OnLeave", function(self) self.hover, self.pressed = false, false; PaintButton(self) end)
    button:HookScript("OnMouseDown", function(self) self.pressed = true; PaintButton(self) end)
    button:HookScript("OnMouseUp", function(self) self.pressed = false; PaintButton(self) end)
    button:HookScript("OnHide", function(self) self.hover, self.pressed = false, false; PaintButton(self) end)
    return button
end

local function MakeButton(parent, text, width, height)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    return Skin(button, text)
end

-- A flat tab (Profession Profit's PaintTab / MakeTab): grey text on the bar, gold text on a warm fill with a gold underline when selected.
--
-- The Held tab (what is carried and banked) is not a region or a rank but another view: until it is hovered or picked it is pale sand (the palette's SAND, chosen with the reviewer) on a warm
-- grey-brown fill (`tab.accent = BAGS_TAB`), so it reads as a different kind of tab; picked it is the ordinary gold.
-- It also stands out by itself: a dim sand line under it and a thin rule at its left even when nothing is picked, and its count ("Held (3)").
local BAGS_TAB = { text = { 0.824, 0.718, 0.529 }, fill = { 0.095, 0.090, 0.070, 1 }, line = { 0.46, 0.39, 0.27 }, hoverText = { 0.95, 0.87, 0.72 }, hoverFill = { 0.135, 0.125, 0.095, 1 } }
local function BagsLabel(count) return (count and count > 0) and ("Held (" .. count .. ")") or "Held" end
local function PaintTab(tab)
    local fill, text = TAB_BAR, GREY
    if tab.accent then fill, text = tab.accent.fill, tab.accent.text end
    if tab.selected then fill, text = TAB_ON, GOLD end
    if tab.hover and not tab.selected then fill, text = TAB_HOVER, TEXT; if tab.accent then fill, text = tab.accent.hoverFill, tab.accent.hoverText end end
    Color(tab.fill, fill)
    tab.label:SetTextColor(text[1], text[2], text[3])
    if tab.accent then
        if not tab.rule then   -- (the thin rule at the left edge that sets the tab apart from the ones before it)
            tab.rule = tab:CreateTexture(nil, "ARTWORK")
            tab.rule:SetPoint("TOPLEFT", 0, 0)
            tab.rule:SetPoint("BOTTOMLEFT", 0, 0)
            tab.rule:SetWidth(1)
        end
        Color(tab.rule, tab.accent.line)
        Color(tab.marker, tab.selected and GOLD or tab.accent.line)
        tab.marker:Show()
    else
        tab.marker:SetShown(tab.selected == true)
    end
end

local function MakeTab(parent, label, width, height, onClick)
    local tab = CreateFrame("Button", nil, parent)
    tab:SetSize(width, height)
    tab:RegisterForClicks("LeftButtonUp")
    tab.fill = tab:CreateTexture(nil, "BACKGROUND")
    tab.fill:SetAllPoints()
    tab.label = Text(tab, nil, GREY, "CENTER")
    tab.label:SetPoint("CENTER")
    tab.label:SetText(label)
    tab.marker = tab:CreateTexture(nil, "ARTWORK")
    tab.marker:SetPoint("BOTTOMLEFT", 2, 1)
    tab.marker:SetPoint("BOTTOMRIGHT", -2, 1)
    tab.marker:SetHeight(2)
    Color(tab.marker, GOLD)
    tab:SetScript("OnEnter", function(self) self.hover = true; PaintTab(self) end)
    tab:SetScript("OnLeave", function(self) self.hover = false; PaintTab(self) end)
    tab:SetScript("OnClick", onClick)
    PaintTab(tab)
    return tab
end

-- The Writs / Crates tabs in the title bar, left of the X (the main window and the Crates window both have them): the one of the window shown is
-- gold, the other one's click opens the other window (`onPick`). Returns the two tabs.
local MODE_W = 62
local GEAR_X = 36                     -- the settings gear: left of the X, where Profession Profit's is (22 wide, the X at 8 from the edge)
local GUIDE_X = GEAR_X + 28          -- the guide's "?": left of the gear (18 wide), as Profession Profit's
local MODE_X = GUIDE_X + 22            -- the Writs / Crates tabs: left of the "?"
local function ModeTabs(parent, current, onPick, tip)
    local tabs = {}
    local previous
    for _, spec in ipairs({ { "crates", "Crates" }, { "writs", "Writs" } }) do
        local key = spec[1]
        local tab = MakeTab(parent, spec[2], MODE_W, 22, function() if key ~= current then onPick(key) end end)
        if previous then tab:SetPoint("RIGHT", previous, "LEFT", 0, 0) else tab:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -MODE_X, -4) end
        tab.selected = key == current
        PaintTab(tab)
        tabs[key] = tab
        previous = tab
    end
    return tabs
end

-- A small frame laid over part of a row (for its own tooltip) takes the mouse, so a click on it would never reach the row. SetPropagateMouseClicks
-- would pass it on, but the client BLOCKS that call for an addon in combat (ADDON_ACTION_BLOCKED, observed 2026-12-06), which stopped the window from
-- being built. So the click is forwarded by hand: a left-button release over the small frame does what a click on the row does (`onClick(row)`).
local function ForwardClicks(hit, row, onClick)
    hit:SetScript("OnMouseUp", function(self, button)
        if button ~= nil and button ~= "LeftButton" then return end
        if type(self.IsMouseOver) == "function" and not self:IsMouseOver() then return end
        onClick(row)
    end)
end

-- The hover text of a control, in the shared look: a spec { "Title", { "grey label", "figure" }, ..., { hint = "Click: ..." } }.
local function ShowControlTip(owner, tip)
    if type(GameTooltip) ~= "table" or not tip then return end
    if type(tip) == "function" then tip = tip() end
    local S = F.Style
    if not F.TipOwner(owner, "ANCHOR_CURSOR_RIGHT") then return end
    GameTooltip:ClearLines()
    S.Title(GameTooltip, tip[1])
    for index = 2, #tip do
        local line = tip[index]
        if line.hint then S.Hint(GameTooltip, line.hint) else S.Line(GameTooltip, line[1], line[2]) end
    end
    GameTooltip:Show()
end

-- A flat button that opens a list under it, a click outside the list closes it (Profession Profit's MakeDropdown).
local function MakeDropdown(parent, width, Items, Pick, tip)
    local button = MakeButton(parent, "", width, 18)
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", button, "LEFT", 6, 0)
    button.label:SetPoint("RIGHT", button, "RIGHT", -14, 0)
    button.label:SetJustifyH("LEFT")
    button.arrow = Text(button, nil, GREY, "RIGHT")
    button.arrow:SetPoint("RIGHT", button, "RIGHT", -5, 0)
    button.arrow:SetText("v")
    local popup = CreateFrame("Frame", nil, parent)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:EnableMouse(true)
    Box(popup, { 0.04, 0.04, 0.05 }, { 0.45, 0.45, 0.5 })
    popup:Hide()
    EscapeClose(popup)
    popup.entries = {}
    popup:SetScript("OnUpdate", function(self)
        local down = type(IsMouseButtonDown) == "function" and IsMouseButtonDown("LeftButton")
        if down and not (self:IsMouseOver() or button:IsMouseOver()) then self:Hide() end
    end)
    button.popup = popup
    function button.Open()
        local list = Items()
        popup:ClearAllPoints()
        popup:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -1)
        local widest = 0
        for index, item in ipairs(list) do
            local entry = popup.entries[index]
            if not entry then
                entry = CreateFrame("Button", nil, popup)
                entry:SetHeight(18)
                entry.hover = entry:CreateTexture(nil, "HIGHLIGHT")
                entry.hover:SetAllPoints()
                Color(entry.hover, { 1, 1, 1, 0.1 })
                entry.label = Text(entry, nil, TEXT)
                entry.label:SetPoint("LEFT", entry, "LEFT", 6, 0)
                entry.label:SetPoint("RIGHT", entry, "RIGHT", -6, 0)
                entry:SetScript("OnClick", function(self) popup:Hide(); Pick(self.value) end)
                popup.entries[index] = entry
            end
            entry:ClearAllPoints()
            entry:SetPoint("TOPLEFT", popup, "TOPLEFT", 1, -1 - (index - 1) * 18)
            entry.value = item.value
            entry.label:SetText(item.text)
            local w = entry.label:GetStringWidth()
            if F.Number(w) and w > widest then widest = w end
            entry:Show()
        end
        local wide = math.max(math.ceil(widest) + 14, 50)   -- as wide as its longest entry needs (6 px each side), no wider
        popup:SetSize(wide, #list * 18 + 2)
        for index = 1, #list do popup.entries[index]:SetWidth(wide - 2) end
        for index = #list + 1, #popup.entries do popup.entries[index]:Hide() end
        popup:Show()
    end
    button:SetScript("OnClick", function()
        if popup:IsShown() then popup:Hide() else button.Open() end
    end)
    button:HookScript("OnEnter", function(self) ShowControlTip(self, tip) end)
    button:HookScript("OnLeave", HideTip)
    parent:HookScript("OnHide", function() popup:Hide() end)
    return button
end

local function WithTip(widget, tip)
    widget:HookScript("OnEnter", function(self) ShowControlTip(self, tip) end)
    widget:HookScript("OnLeave", HideTip)
end

local function PaintCheck(box)
    local border = box.hover and { 0.62, 0.62, 0.66 } or { 0.34, 0.34, 0.37 }
    for _, edge in ipairs(box.edges) do Color(edge, border) end
end

local function MakeCheck(parent, label, tip, width, onClick)
    local box = CreateFrame("Button", nil, parent)
    box:SetSize(width, 18)
    local square = CreateFrame("Frame", nil, box)
    square:SetSize(14, 14)
    square:SetPoint("LEFT", box, "LEFT", 0, 0)
    box.fill, box.edges = Box(square, { 0.06, 0.06, 0.07 }, { 0.34, 0.34, 0.37 })
    box.mark = square:CreateTexture(nil, "ARTWORK")
    box.mark:SetSize(8, 8)
    box.mark:SetPoint("CENTER", square, "CENTER")
    Color(box.mark, GOLD)
    box.label = Text(box, nil, TEXT)
    box.label:SetPoint("LEFT", square, "RIGHT", 6, 0)
    box.label:SetText(label)
    box:SetScript("OnEnter", function(self) self.hover = true; PaintCheck(self); ShowControlTip(self, tip) end)
    box:SetScript("OnLeave", function(self) self.hover = false; PaintCheck(self); HideTip() end)
    box:SetScript("OnClick", onClick)
    return box
end

-- A flat one-line input box (as Deffar Profession Profit's budget boxes): `current()` gives the saved text, `commit(text)` runs when Enter is pressed or the box
-- loses focus (the caller saves and refreshes), Escape puts the saved text back. `numeric` takes digits only. As Profession Profit's Budget box: an optional
-- `icon` (a texture path, the money unit) and grey `hint` text ("empty = all gold") sit to the right of the box and show while it is empty.
-- An optional `live(text)` runs on every keystroke of the human (not on a text set by code), so what depends on the box follows as it is typed.
local function MakeInput(parent, width, maxLetters, numeric, current, commit, tip, hint, icon, live)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, 18)
    box.fill, box.edges = Box(box, { 0.06, 0.06, 0.07 }, { 0.34, 0.34, 0.37 })
    box:SetFontObject("GameFontHighlightSmall")
    box:SetAutoFocus(false)
    if numeric then box:SetNumeric(true) end
    box:SetMaxLetters(maxLetters)
    box:SetTextInsets(5, 5, 0, 0)
    box:SetJustifyH("RIGHT")
    local after = box
    if icon then
        box.icon = parent:CreateTexture(nil, "ARTWORK")
        box.icon:SetSize(12, 12)
        box.icon:SetPoint("LEFT", box, "RIGHT", 4, 0)
        box.icon:SetTexture(icon)
        after = box.icon
    end
    box.hint = Text(parent, nil, GREY)
    box.hint:SetPoint("LEFT", after, "RIGHT", 6, 0)
    box.hint:SetText(hint or "")
    local function Hint() box.hint:SetShown(box:GetText() == "") end
    -- the saved value goes back in (not while the human is typing in it)
    function box.Reload()
        if box.focused then return end
        box:SetText(current())
        Hint()
    end
    box:SetScript("OnEditFocusGained", function(self)
        self.focused = true
        for _, edge in ipairs(self.edges) do Color(edge, GOLD) end
        self:HighlightText()   -- a click selects the whole text, so typing replaces it
        Hint()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        self.focused = false
        for _, edge in ipairs(self.edges) do Color(edge, { 0.34, 0.34, 0.37 }) end
        commit(self:GetText())
        self:SetText(current())   -- (what was kept, so a refused text does not stay)
        Hint()
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self) self:SetText(current()); self:ClearFocus() end)
    box:SetScript("OnTextChanged", function(self, user)
        Hint()
        if user and live then live(self:GetText()) end
    end)
    box:SetScript("OnEnter", function(self) ShowControlTip(self, tip) end)
    box:SetScript("OnLeave", HideTip)
    Hint()
    return box
end

-- A small "x" inside the right end of a text box that clears it; the box calls U.ClearShown from its OnTextChanged.
local function AddClear(box)
    local clear = CreateFrame("Button", nil, box)
    clear:SetSize(14, 14)
    clear:SetPoint("RIGHT", box, "RIGHT", -2, 0)
    clear.label = Text(clear, nil, GREY, "CENTER")
    clear.label:SetAllPoints()
    clear.label:SetText("x")
    clear:SetScript("OnEnter", function(self) self.label:SetTextColor(TEXT[1], TEXT[2], TEXT[3]) end)
    clear:SetScript("OnLeave", function(self) self.label:SetTextColor(GREY[1], GREY[2], GREY[3]) end)
    clear:SetScript("OnClick", function()
        box:SetText("")
        if box.SetFocus then box:SetFocus() end
    end)
    clear:Hide()
    box.clearButton = clear
end

---------------------------------------------------------------------------
-- The data behind the rows
---------------------------------------------------------------------------

local function MySide()
    local group = type(UnitFactionGroup) == "function" and UnitFactionGroup("player") or nil
    if group == "Alliance" then return "A" end
    if group == "Horde" then return "H" end
    return nil
end

-- The status filter: its words and their order in the dropdown.
U.STATUS = { available = "Available", done = "Completed", all = "All" }
U.STATUS_ORDER = { "available", "done", "all" }

local function Matches(writ, name, search)
    if search == "" then return true end
    local hay = (name .. " " .. (writ.docName or "") .. " " .. (writ.zone or "") .. " " .. (writ.npc or "") .. " " .. (writ.prof or "")):lower()
    return hay:find(search, 1, true) ~= nil
end

-- The quests whose writ AND goods are carried, not handed in yet, for the character's side (the writs the gold bar counts, one stack never twice).
-- `owned(id)` is what counts as carried: the bags (the default, what a hand-in needs) or F.Held (bags, bank and mail: bought).
function U.ReadySet(owned)
    local mine = MySide()
    local _, _, picked = F.Calc.Pending(F.WRITS or {}, owned or F.Owned, function(quest) return F.Reputation.Done(quest) == true end,
        function(writ) return writ.side == nil or writ.side == mine end, (F.Reputation.Gainer()))
    local set = {}
    for _, quest in ipairs(picked) do set[quest] = true end
    return set
end

-- The quests that count as bought: the writ AND its goods held (bags, bank or mail), or with "Writ held only" ticked the writ alone.
function U.BoughtSet()
    if not F.db.writOnly then return U.ReadySet(F.Held) end
    local mine, set = MySide(), {}
    for _, writ in ipairs(F.WRITS or {}) do
        if (writ.side == nil or writ.side == mine) and F.Held(writ.doc) > 0 and F.Reputation.Done(writ.quest) ~= true then set[writ.quest] = true end
    end
    return set
end

-- One entry per writ that passes the filters: { writ, ev (Calc.Evaluate), name, done, ready (the In bags tab: the goods are carried too) }.
function U.BuildRows()
    local db, list = F.db, {}
    local cache = {}
    local function price(id)
        local value = cache[id]
        if value == nil then
            value = F.Prices.Price(id) or false
            cache[id] = value
        end
        return value or nil
    end
    local mine = MySide()
    local gain = F.Reputation.Gainer()
    local ready = U.ReadySet()
    local bought = U.BoughtSet()   -- (a writ bought is listed under Held only)
    -- "Show pouch column": the average an opened Coin Pouch of the writ's rank gave back (every character's books), in a column of its own
    -- (read also with the column off: the columns are measured for the figures as they read with it on, so the window does not change with the box)
    local backs = F.Luck.PouchAverages()
    for _, writ in ipairs(F.WRITS or {}) do
        local rankOk = db.rank == 0 or F.Calc.RankOf(writ.rep) == db.rank
        local sideOk = db.bothSides or writ.side == nil or writ.side == mine
        local placeOk
        if state.bags then placeOk = F.Held(writ.doc) > 0   -- the Held tab: the writs held, wherever they are handed in
        else placeOk = (db.continent == nil or writ.continent == db.continent) and (db.zone == nil or writ.zone == db.zone) end
        local main = F.Calc.Main(writ)
        local name = F.ItemName(main.id, main.name)
        if rankOk and sideOk and placeOk and (state.bags or (db.status or "available") == "all" or not bought[writ.quest]) and Matches(writ, name, state.search) then
            local seen = F.Reputation.Done(writ.quest)
            if seen == nil and not U.warnedDone then   -- the client cannot say (FOR-0226): every writ then counts as not handed in, and the player is told once
                U.warnedDone = true
                F.Print("the client cannot say which writs were handed in: Show: Available lists all of them, Completed none.")
            end
            local done = seen == true
            local status = db.status or "available"   -- Available: not handed in, Completed: handed in, All: both
            if status == "all" or (status == "done") == done then
                local back = backs[F.Calc.RankOf(writ.rep)]
                local pouch = db.showPouch and back or nil
                local ev = F.Calc.Evaluate(writ, price, gain, pouch and pouch.average or nil)
                if not (db.pricedOnly and not ev.total) then
                    -- netEv: the figures with the pouch taken off, for the column widths when the Pouch column is off
                    local netEv = pouch and ev or (back and F.Calc.Evaluate(writ, price, gain, back.average)) or nil
                    list[#list + 1] = { writ = writ, ev = ev, name = name, done = done, ready = ready[writ.quest] == true, bought = bought[writ.quest] == true, pouch = pouch, back = back, netEv = netEv }
                end
            end
        end
    end
    return F.Calc.Sort(list, db.sort, db.desc)
end

local function PriceText(copper)
    if copper == nil then return F.Style.Grey("-") end
    return F.Money(copper)
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------

local function HandIn(writ)
    if not writ.zone then return nil end
    return (writ.npc or "?") .. ", " .. writ.zone
end

local function ShowRowTip(row)
    local d = row.data
    if type(GameTooltip) ~= "table" or not d then return end
    local S, writ = F.Style, d.writ
    if not F.TipOwner(row, "ANCHOR_CURSOR_RIGHT") then return end
    GameTooltip:ClearLines()
    S.Title(GameTooltip, writ.docName or d.name)
    for _, good in ipairs(writ.goods) do
        S.Line(GameTooltip, "Deliver", S.ItemQty(good.id, good.name, good.qty))
    end
    local where = HandIn(writ)
    if where then
        S.Line(GameTooltip, "Hand in", where)
    else
        S.Line(GameTooltip, "Hand in", S.Paint(S.RED, "not known yet"))
    end
    if writ.prof then S.Line(GameTooltip, "Made by", writ.prof) end
    local need = F.Calc.RANK_LEVEL[F.Calc.RankOf(writ.rep) or 0]
    if need then
        local level = type(UnitLevel) == "function" and UnitLevel("player") or nil
        S.Line(GameTooltip, "Needs level", (F.Number(level) and level < need) and S.Paint(S.RED, tostring(need)) or tostring(need))
    end
    if state.bags then
        if d.ready then S.Good(GameTooltip, "Ready: the goods are in your bags")
        elseif d.bought and not F.db.writOnly then S.Reason(GameTooltip, "Bought: take it from the bank or the mail")
        else S.Reason(GameTooltip, "Not ready: the goods are missing, or it is done") end
    elseif d.bought then
        S.Good(GameTooltip, "Bought: held in bags, bank or mail")
    end
    S.Hint(GameTooltip, "Shift-click: Price details")
    S.Hint(GameTooltip, "Ctrl-click: Pin the hand-in")
    GameTooltip:Show()
end

-- A figure of a writ with the pouch gold counted in (`net`, `perRep` when the Pouch column is on): what is left to pay is a cost, what the pouch gives
-- back beyond it is a gain, so it reads as a profit: a green + when the pouch covers the cost, a red - when something is still to pay. Without the
-- Pouch column it is the plain price. `value` = the cost (copper), `netted` = whether the pouch gold is in it.
local function NetText(value, netted)
    if value == nil then return F.Style.Grey("-") end
    if not netted then return F.Money(value) end
    return F.Style.Signed(-value)
end

-- Over the Per rep cell: how the figure is worked out (short, as Profession Profit's profit tip).
local function ShowPerRepTip(row)
    local d = row.data
    if type(GameTooltip) ~= "table" or not d then return end
    local S = F.Style
    if not F.TipOwner(row, "ANCHOR_CURSOR_RIGHT") then return end
    GameTooltip:ClearLines()
    S.Title(GameTooltip, d.ev.back and "Net cost per reputation point" or "Cost per reputation point")
    S.Line(GameTooltip, "Writ", PriceText(d.ev.doc))
    S.Line(GameTooltip, "Items", PriceText(d.ev.goodsTotal))
    if d.ev.back then
        S.Line(GameTooltip, "Pouch gold", "-" .. F.Money(d.ev.back))
        S.Line(GameTooltip, "Net total", NetText(d.ev.net, true))
    else
        S.Line(GameTooltip, "Total", PriceText(d.ev.total))
    end
    S.Line(GameTooltip, "Reputation", "+" .. d.ev.gain)
    if d.ev.gain ~= d.writ.rep then S.Line(GameTooltip, "Writ itself", tostring(d.writ.rep)) end
    if #d.ev.missing > 0 then S.Reason(GameTooltip, "a price is missing") end
    GameTooltip:Show()
end

-- The Pouch cell's text: "+" and the average gold an opened Coin Pouch of the writ's rank gave back, "-" when none of that rank was opened yet.
local function PouchText(pouch)
    if not pouch then return F.Style.Grey("-") end
    return "+" .. F.Money(pouch.average)
end

-- Over the Pouch cell: what the figure is.
local function ShowPouchTip(row)
    local d = row.data
    if type(GameTooltip) ~= "table" or not d then return end
    local S = F.Style
    if not F.TipOwner(row, "ANCHOR_CURSOR_RIGHT") then return end
    GameTooltip:ClearLines()
    S.Title(GameTooltip, "Coin Pouch gold")
    if d.pouch then
        S.Line(GameTooltip, "Average", "+" .. F.Money(d.pouch.average))
        if d.pouch.low and d.pouch.high then S.Line(GameTooltip, "Range", F.Money(d.pouch.low) .. " to " .. F.Money(d.pouch.high)) end
        S.Line(GameTooltip, d.pouch.estimate and "Estimate" or "Opened", d.pouch.estimate and "none opened yet" or tostring(d.pouch.opened))
    else
        S.Reason(GameTooltip, "no pouch data for this rank")
    end
    GameTooltip:Show()
end

local function ShowSearchTip(button)
    local row = button:GetParent()
    local d = row.data
    if type(GameTooltip) ~= "table" or not d then return end
    local S = F.Style
    local tsm = F.Prices.Addon() == "tsm"
    if not F.TipOwner(button, "ANCHOR_RIGHT") then return end
    GameTooltip:ClearLines()
    S.Title(GameTooltip, tsm and "Search with TSM" or "Search with Auctionator")
    for _, entry in ipairs(F.Shopping.Terms(d.writ)) do
        GameTooltip:AddLine(S.ItemQty(entry.id, entry.name, entry.need), 1, 1, 1)
    end
    local cannot = F.Prices.CannotShop()
    if cannot and not F.Shopping.Available() then S.Reason(GameTooltip, cannot) end
    S.Hint(GameTooltip, "Click: Search the auction house")
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- The rows
---------------------------------------------------------------------------

local function PaintFill(row)
    local color = row.alt and ROWALT or ROW
    if row.data and state.selected == row.data.writ.quest then color = ROWPICK end
    if row.hover then color = ROWHOVER end
    Color(row.fill, color)
end

-- The one place a writ's hand-in is pinned (Ctrl-click). A writ with no known spot says so instead of doing nothing.
local function PinHandIn(writ)
    if not (writ.map and writ.x and writ.y) then
        F.Print(string.format("the hand-in of %s is not known yet%s.", F.ItemName(F.Calc.Main(writ).id, F.Calc.Main(writ).name),
            writ.zone and (": it is in " .. writ.zone) or ""))
        return
    end
    local result, why = F.Waypoint.Toggle({ map = writ.map, x = writ.x, y = writ.y })
    if result == "set" then
        F.Print(string.format("pinned %s, %s (%.1f, %.1f).", writ.npc or "the hand-in", writ.zone or "?", writ.x, writ.y))
    elseif result == "cleared" then
        F.Print("pin removed.")
    elseif why == "map" then
        F.Print("that map takes no pin: " .. (writ.zone or "?") .. ".")
    else
        F.Print("this client cannot place a map pin.")
    end
end

U.PinHandIn, U.MySide = PinHandIn, MySide   -- (the Crates window pins a hand-in the same way)

local function OnRowClick(row)
    local d = row.data
    if not d then return end
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
        state.selected = (state.selected ~= d.writ.quest) and d.writ.quest or nil
        HideTip()
        U.Refresh()
        return
    end
    if type(IsControlKeyDown) == "function" and IsControlKeyDown() then
        HideTip()
        PinHandIn(d.writ)
    end
end

local function MakeRow(index)
    local row = CreateFrame("Button", nil, frame)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(ROWS_Y + (index - 1) * (ROW_H + ROW_GAP)))
    row:SetSize(frame:GetWidth() - 2 * SIDE, ROW_H)
    row:RegisterForClicks("LeftButtonUp")
    row:Hide()
    row.fill = row:CreateTexture(nil, "BACKGROUND")
    row.fill:SetAllPoints()
    row.alt = index % 2 == 0
    Color(row.fill, row.alt and ROWALT or ROW)

    row.abtn = MakeButton(row, "A", ABTN, ROW_H - 6)
    row.abtn.accent = GOLD
    row.abtn:SetPoint("LEFT", row, "LEFT", 3, 0)
    row.abtn:SetScript("OnClick", function(self)
        local parent = self:GetParent()
        if parent.data then F.Shopping.Search(parent.data.writ) end
    end)
    row.abtn:HookScript("OnEnter", ShowSearchTip)
    row.abtn:HookScript("OnLeave", HideTip)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON, ICON)
    row.icon:SetPoint("LEFT", row, "LEFT", 3 + ABTN + 4, 0)
    -- the item's own tooltip over the icon, as Profession Profit's list
    local iconHit = CreateFrame("Frame", nil, row)
    iconHit:SetAllPoints(row.icon)
    iconHit:EnableMouse(true)
    ForwardClicks(iconHit, row, OnRowClick)
    iconHit:SetScript("OnEnter", function(self)
        local d = row.data
        local id = d and F.Calc.Main(d.writ).id
        if not (F.Integer(id, 1, 2147483647) and type(GameTooltip) == "table") then return end
        row.hover = true; PaintFill(row)
        if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
        if F.Has(GameTooltip, "SetItemByID") then GameTooltip:SetItemByID(id) else GameTooltip:SetHyperlink("item:" .. id) end
        GameTooltip:Show()
    end)
    iconHit:SetScript("OnLeave", function()
        HideTip()
        if not (type(row.IsMouseOver) == "function" and row:IsMouseOver()) then row.hover = false; PaintFill(row) end
    end)
    row.iconHit = iconHit
    row.name = Text(row, nil, TEXT)
    row.name:SetPoint("LEFT", row, "LEFT", NAME_X - SIDE, 0)
    row.cell = {}
    for _, col in ipairs(COLS) do row.cell[col.key] = Text(row, nil, TEXT, col.left and "LEFT" or "RIGHT") end

    -- the row's tooltips: over the item name and over the Per rep cell (placed with the columns, U.Layout), as in Profession Profit's list
    local function MakeHit(show)
        local hit = CreateFrame("Frame", nil, row)
        hit:SetSize(100, ROW_H)
        hit:EnableMouse(true)
        ForwardClicks(hit, row, OnRowClick)
        -- (the row's highlight follows the pointer over these squares too: a child gives the row no OnEnter, and leaving a child
        -- straight out of the row gives it no OnLeave, which would leave rows stuck with the hover colour)
        hit:SetScript("OnEnter", function()
            row.hover = true; PaintFill(row)
            show(row)
        end)
        hit:SetScript("OnLeave", function()
            HideTip()
            if not (type(row.IsMouseOver) == "function" and row:IsMouseOver()) then row.hover = false; PaintFill(row) end
        end)
        return hit
    end
    row.nameHit = MakeHit(ShowRowTip)
    row.perrepHit = MakeHit(ShowPerRepTip)
    row.pouchHit = MakeHit(ShowPouchTip)

    row:SetScript("OnClick", OnRowClick)
    row:SetScript("OnEnter", function(self) self.hover = true; PaintFill(self) end)   -- (the tooltips belong to the name and the Per rep cell)
    row:SetScript("OnLeave", function(self)
        -- a leave while the pointer is still on the row is the game re-finding the frame after a redraw, not the pointer going away
        if type(self.IsMouseOver) == "function" and self:IsMouseOver() then return end
        self.hover = false
        PaintFill(self)
        HideTip()
    end)
    return row
end

local function FillRow(row, d)
    row.data = d
    row:Show()
    local writ, ev = d.writ, d.ev
    local meta = F.ItemMeta(F.Calc.Main(writ).id)
    row.icon:SetTexture(meta.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local q = F.Style.QUALITY[meta.quality or 1] or TEXT
    local suffix = writ.goods[1] and writ.goods[1].qty > 1 and (" |cffa5b88ax" .. writ.goods[1].qty .. "|r") or ""
    row.name:SetText(d.name .. suffix)
    -- the row whose detail panel is open has its name in gold (as Profession Profit's)
    if state.selected == writ.quest then row.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    elseif d.done or (state.bags and not d.ready) then row.name:SetTextColor(GREY[1], GREY[2], GREY[3])
    else row.name:SetTextColor(q[1], q[2], q[3]) end
    local rank = F.Calc.RankOf(writ.rep)
    SetText(row.cell.rank, rank and F.Calc.RANKS[rank] or "?", GREY)
    SetText(row.cell.zone, writ.zone or "?", writ.zone and TEXT or GREY)
    row.cell.doc:SetText(PriceText(ev.doc))
    row.cell.goods:SetText(PriceText(ev.goodsTotal))
    row.cell.total:SetText(NetText(ev.net or ev.total, ev.net ~= nil))   -- (with the pouch column on: the total minus the pouch gold)
    SetText(row.cell.rep, tostring(ev.gain), TEXT)
    row.cell.perrep:SetText(NetText(ev.perRep, ev.net ~= nil))
    row.cell.pouch:SetText(PouchText(d.pouch))
    -- the button as Profession Profit's: a gold letter on a grey edge, there while a search is possible, greyed out while TSM is the only
    -- addon and its auction window is closed
    local shop = F.Shopping.Available()
    local tsmOnly = not shop and F.Prices.CannotShop() ~= nil
    row.abtn:SetShown(shop or tsmOnly)
    row.abtn.gold = nil
    row.abtn.idle = (tsmOnly and not F.Prices.TSMAuctionVisible()) or nil
    row.abtn.label:SetText(F.Prices.Addon() == "tsm" and "T" or "A")
    PaintButton(row.abtn)
    PaintFill(row)
end

---------------------------------------------------------------------------
-- Headings, the detail panel, the footer
---------------------------------------------------------------------------

-- No sort arrow in the text (as Profession Profit's headings): the column the list is sorted by is gold, the others grey.
local function HeadingText(col)
    return col.head
end

local function SortBy(key)
    if F.db.sort == key then
        local descending = F.db.desc
        if descending == nil then descending = F.Calc.DESCENDING[key] == true end
        F.db.desc = not descending
    else
        F.db.sort, F.db.desc = key, nil
    end
    state.page = 1
    U.Refresh()
end

local function MakeHeading(key, text, sortKey, left)
    local heading = CreateFrame("Button", nil, frame)
    heading:SetSize(60, 14)
    heading.label = Text(heading, nil, GREY, left and "LEFT" or "RIGHT")
    heading.label:SetAllPoints()
    heading.label:SetText(text)
    heading:SetScript("OnEnter", function(self) self.label:SetTextColor(TEXT[1], TEXT[2], TEXT[3]) end)
    heading:SetScript("OnLeave", function(self)
        local on = F.db.sort == sortKey
        self.label:SetTextColor((on and GOLD or GREY)[1], (on and GOLD or GREY)[2], (on and GOLD or GREY)[3])
    end)
    heading:SetScript("OnClick", function() SortBy(sortKey) end)
    headings[key] = heading
    heading.sortKey = sortKey
    return heading
end

-- The detail panel: the writ, then each good with its price each, the total and how old the price is, then the hand-in. Shift-click a good to
-- link it (the game's own item click: the chat box, or a search in Auctionator / TSM).
local function MakeDetail()
    local detail = CreateFrame("Frame", nil, frame)
    detail:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -ROWS_Y)   -- (U.PlaceVertical puts it under the open row)
    detail:SetSize(frame:GetWidth() - 2 * SIDE, 96)
    detail:Hide()
    Box(detail, { 0.045, 0.042, 0.02, 0.96 }, { 0.36, 0.30, 0.08 })
    detail.heads = {}
    for key, label in pairs({ name = "Item", each = "Each", total = "Total", age = "Price seen" }) do
        detail.heads[key] = Text(detail, nil, GREY, key == "name" and "LEFT" or "RIGHT")
        detail.heads[key]:SetText(label)
    end
    detail.lines = {}
    for i = 1, 4 do
        local line = CreateFrame("Button", nil, detail)
        line:SetHeight(16)
        line:RegisterForClicks("LeftButtonUp")
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(14, 14)
        line.icon:SetPoint("LEFT", line, "LEFT", 0, 0)
        line.name = Text(line, nil, TEXT)
        line.name:SetPoint("LEFT", line.icon, "RIGHT", 4, 0)
        line.each = Text(line, nil, TEXT, "RIGHT")
        line.total = Text(line, nil, TEXT, "RIGHT")
        line.age = Text(line, nil, GREY, "RIGHT")
        line:SetScript("OnEnter", function(self)
            if type(GameTooltip) ~= "table" or not self.itemID then return end
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            if F.Has(GameTooltip, "SetItemByID") then GameTooltip:SetItemByID(self.itemID) end
            F.Style.Hint(GameTooltip, "Shift-click: Search it")
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", HideTip)
        line:SetScript("OnClick", function(self)
            if self.itemID and type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then F.LinkItem(self.itemID, self.itemName) end
        end)
        detail.lines[i] = line
    end
    detail.where = Text(detail, nil, TEXT)
    detail.rep = Text(detail, nil, TEXT)
    return detail
end

local function AgeText(id)
    local age = F.Prices.Age(id)
    if age == nil then return "" end
    return age == 0 and "today" or (age .. "d ago")
end

local function FillDetailLine(line, id, label, qty, unit, total, name)
    line.itemID, line.itemName = id, name
    local meta = F.ItemMeta(id)
    line.icon:SetTexture(meta.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local q = F.Style.QUALITY[meta.quality or 1] or TEXT
    line.name:SetText(label)
    line.name:SetTextColor(q[1], q[2], q[3])
    line.each:SetText(PriceText(unit))
    line.total:SetText(qty and qty > 1 and PriceText(total) or "")
    line.age:SetText(AgeText(id))
    line:Show()
end

-- Paints the detail panel for the open row's entry `d` and returns its height (the writ line, one line per item, then the two summary lines).
local function PaintDetail(d)
    local detail = frame.detail
    for _, line in ipairs(detail.lines) do line:Hide() end
    local writ, ev = d.writ, d.ev
    FillDetailLine(detail.lines[1], writ.doc, writ.docName or "Writ", 1, ev.doc, ev.doc, writ.docName)
    for index, good in ipairs(writ.goods) do
        local line = detail.lines[index + 1]
        if line then
            local priced = ev.goods[index]
            FillDetailLine(line, good.id, F.ItemName(good.id, good.name) .. (good.qty > 1 and (" |cffa5b88ax" .. good.qty .. "|r") or ""),
                good.qty, priced and priced.unit, priced and priced.total, good.name)
        end
    end
    local where = HandIn(writ)
    detail.where:SetText(F.Style.Grey("Hand in: ") .. (where and (where .. (writ.x and string.format(" (%.1f, %.1f)", writ.x, writ.y) or "")) or "not known yet"))
    detail.rep:SetText(F.Style.Grey("Reputation: ") .. "+" .. ev.gain
        .. (ev.perRep and (F.Style.Grey("   Per point: ") .. NetText(ev.perRep, ev.net ~= nil) .. F.Style.Grey("   Total: ") .. NetText(ev.net or ev.total, ev.net ~= nil)) or F.Style.Grey("   (a price is missing)")))
    local height = 62 + (1 + #writ.goods) * DETAIL_LINE
    detail:SetHeight(height)
    return height
end

function U.LayoutDetail(pos, width)
    local detail = frame.detail
    detail:SetWidth(width - 2 * SIDE)
    local eachX = pos.doc.x - SIDE   -- the panel's figures sit under the table's price columns; the item's name ends before them
    local function Place(fs, key, y, justify)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", detail, "TOPLEFT", pos[key].x - SIDE, -y)
        fs:SetWidth(pos[key].w)
        fs:SetJustifyH(justify or "RIGHT")
    end
    detail.heads.name:ClearAllPoints()
    detail.heads.name:SetPoint("TOPLEFT", detail, "TOPLEFT", 8, -7)
    Place(detail.heads.each, "doc", 7)
    Place(detail.heads.total, "goods", 7)
    Place(detail.heads.age, "total", 7)
    for index, line in ipairs(detail.lines) do
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", detail, "TOPLEFT", 8, -(22 + (index - 1) * DETAIL_LINE))
        line:SetWidth(width - 2 * SIDE - 16)
        local function At(fs, key)
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", line, "LEFT", pos[key].x - SIDE - 8, 0)
            fs:SetWidth(pos[key].w)
        end
        At(line.each, "doc")
        At(line.total, "goods")
        At(line.age, "total")
        line.name:SetWidth(eachX - 8 - 22)
    end
    detail.where:ClearAllPoints()
    detail.where:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 8, 22)
    detail.where:SetWidth(width - 2 * SIDE - 16)
    detail.rep:ClearAllPoints()
    detail.rep:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 8, 6)
    detail.rep:SetWidth(width - 2 * SIDE - 16)
end

---------------------------------------------------------------------------
-- Layout and refresh
---------------------------------------------------------------------------

local function Measure(text)
    frame.measure:SetText(text)
    local width = frame.measure:GetStringWidth()
    return F.Number(width) and math.ceil(width) or 0
end

-- The widest text in each column over every row of the list (not just the page, so paging never changes the width), the heading included:
-- the same rule as Profession Profit's ComputeWidths.
function U.Widths(list)
    local widths = { name = Measure("Item") }
    for _, col in ipairs(COLS) do widths[col.key] = Measure(col.head) end
    for _, d in ipairs(list) do
        local writ, ev = d.writ, d.ev
        local rank = F.Calc.RankOf(writ.rep)
        local suffix = writ.goods[1] and writ.goods[1].qty > 1 and (" x" .. writ.goods[1].qty) or ""
        widths.name = math.max(widths.name, Measure((d.name or "") .. suffix))
        local texts = { rank = rank and F.Calc.RANKS[rank] or "?", zone = writ.zone or "?", rep = tostring(ev.gain),
            perrep = NetText(ev.perRep, ev.net ~= nil), pouch = PouchText(d.pouch or d.back), doc = PriceText(ev.doc), goods = PriceText(ev.goodsTotal), total = NetText(ev.net or ev.total, ev.net ~= nil) }
        -- with the Pouch column off the columns still have the width of the signed net figures (+ and -), so they are the same either way
        if d.netEv then
            texts.perrepNet, texts.totalNet = NetText(d.netEv.perRep, true), NetText(d.netEv.net or d.netEv.total, true)
        end
        for key, text in pairs(texts) do
            local column = key == "perrepNet" and "perrep" or key == "totalNet" and "total" or key
            widths[column] = math.max(widths[column], Measure(text))
        end
    end
    widths.name = math.max(NAME_MIN, math.min(NAME_MAX, widths.name + 2))
    for _, col in ipairs(COLS) do widths[col.key] = widths[col.key] + COL_PAD end
    return widths
end

-- Positions the headings, the cells and the window width for the column widths (only when they changed: re-anchoring a row under the pointer
-- would make the tooltip blink).
function U.Layout(widths)
    local key = tostring(widths.name) .. "|" .. tostring(widths.pouch)
    local active = Cols()
    for _, col in ipairs(active) do key = key .. "," .. widths[col.key] end
    if frame.layoutKey == key then return end
    frame.layoutKey = key
    local cols = {}
    for _, col in ipairs(active) do cols[#cols + 1] = { key = col.key, w = widths[col.key] } end
    local on = {}
    for _, col in ipairs(active) do on[col.key] = true end
    -- The window is as wide with the Pouch column off as with it on (the column's room is kept, the name takes it)
    local all = {}
    for _, col in ipairs(COLS) do all[#all + 1] = { key = col.key, w = widths[col.key] } end
    local _, _, _, wide = F.Style.Columns(all, { gap = GAP, nameX = NAME_X, minName = widths.name, rightPad = SIDE + 5, width = 0 })
    local pos, nameW, width = F.Style.Columns(cols, { gap = GAP, nameX = NAME_X, minName = widths.name, rightPad = SIDE + 5, width = math.max(F.Style.BASE_WIDTH, wide) })
    frame:SetWidth(width)
    if frame.search then   -- the Search box takes what is left of the View row after the Pouch box
        local room = width - SIDE - (SIDE + 6 + CAPTION_W + 3 * SLOT_W + POUCH_W + VIEW_GAP + SEARCH_LABEL_W + 6)
        frame.search:SetWidth(math.max(SEARCH_MIN, math.min(SEARCH_W, room)))
    end
    frame.pos = pos
    for _, row in ipairs(rows) do
        row:SetWidth(width - 2 * SIDE)
        row.name:SetWidth(nameW - 4)
        row.nameHit:ClearAllPoints()
        row.nameHit:SetPoint("LEFT", row, "LEFT", NAME_X - SIDE, 0)
        row.nameHit:SetWidth(nameW - 4)
        row.perrepHit:ClearAllPoints()
        row.perrepHit:SetPoint("LEFT", row, "LEFT", pos.perrep.x - SIDE, 0)
        row.perrepHit:SetWidth(pos.perrep.w)
        row.pouchHit:ClearAllPoints()
        row.pouchHit:SetShown(on.pouch == true)
        if on.pouch then
            row.pouchHit:SetPoint("LEFT", row, "LEFT", pos.pouch.x - SIDE, 0)
            row.pouchHit:SetWidth(pos.pouch.w)
        end
        for _, col in ipairs(COLS) do
            local cell = row.cell[col.key]
            cell:SetShown(on[col.key] == true)
            if on[col.key] then
                cell:ClearAllPoints()
                cell:SetPoint("LEFT", row, "LEFT", pos[col.key].x - SIDE, 0)
                cell:SetWidth(pos[col.key].w)
            end
        end
    end
    headings.name:SetWidth(nameW)
    for _, col in ipairs(COLS) do
        local heading = headings[col.key]
        heading:SetShown(on[col.key] == true)
        if on[col.key] then
            heading:ClearAllPoints()
            heading:SetPoint("TOPLEFT", frame, "TOPLEFT", pos[col.key].x, -HEAD_Y)
            heading:SetWidth(pos[col.key].w)
        end
    end
    frame.note:SetWidth(width - 2 * (SIDE + 4))
    U.LayoutDetail(pos, width)
end

-- The reputation waiting (a writ and its goods both in hand, not handed in yet), for the character's side: what the bags hold, and with what is
-- prepared in the mailbox too (an item in the mail counts: it is one Take away). Returns the points and writs of both together, then of the bags alone.
local function Pending()
    local mine = MySide()
    local function done(quest) return F.Reputation.Done(quest) == true end
    local function side(writ) return writ.side == nil or writ.side == mine end
    local gain = (F.Reputation.Gainer())
    local bagPoints, bagQuests = F.Calc.Pending(F.WRITS or {}, F.Owned, done, side, gain)
    local points, quests = F.Calc.Pending(F.WRITS or {}, function(id) return F.Owned(id) + F.Mail.Count(id) end, done, side, gain)
    return points, quests, bagPoints, bagQuests
end

-- The reputation strip of a window (the Writs window's `frame` or the Crates window's): the bar, the faction's line under it and, on the right
-- of that line, the Merchant's Favor the character holds. `host` carries the pieces (BuildRepStrip) and `host.repInfo` what the tooltip says.
function U.RefreshReputation(host)
    host = host or frame
    if not (host and host.repText) then return end
    local S = F.Style
    local text = host.repText
    local points, quests, bagPoints, bagQuests = Pending()
    local read = F.Reputation.Read()
    host.repInfo = { points = points, quests = quests, bagPoints = bagPoints, bagQuests = bagQuests, read = read }
    local waiting = points > 0 and ("   " .. S.Paint(S.GOLDCODE, "+" .. points .. " waiting")) or ""
    host.repPending:Hide()
    local favorLabel, favorValue = U.FavorText()
    host.favorLabel:SetText(favorLabel)
    host.favorText:SetText(favorValue)
    U.PlaceFavor(host)
    if not read then
        text:SetText(S.Grey("Reputation: not readable on this client") .. waiting)
        host.repTrack:Hide()
        return
    end
    local label = read.name .. (read.standing and (": " .. read.standing) or "")
    if read.current then label = label .. "  " .. S.Count(read.current) .. S.Grey(" / ") .. S.Count(read.max) end
    text:SetText(label)
    local across = text:GetStringWidth()   -- the bar is as wide as the faction's line (without what waits, so it does not change with the bags)
    host.repTrack:SetWidth(F.Number(across) and math.max(60, math.ceil(across)) or 200)
    host.repTrack:Show()
    text:SetText(label .. waiting)
    if read.current and read.max > 0 then
        local width = host.repTrack:GetWidth() - 2   -- (inside the bar's 1 px edge)
        local fill = math.floor(width * math.min(1, read.current / read.max))
        host.repBar:SetWidth(math.max(1, fill))
        host.repBar:Show()
        -- the gold part follows the standing and stops at the bar's end
        local room = math.max(0, read.max - read.current)
        local gold = math.floor(width * math.min(points, room) / read.max)
        if points > 0 and gold > 0 then
            host.repPending:SetWidth(gold)
            host.repPending:Show()
        end
    else
        host.repBar:Hide()
    end
end

-- The coin counter's text: the Merchant's Favor held (the currency the writs' and the crates' hand-ins feed), with its icon when the client gives one.
local function FavorValue(count, favor)
    local S = F.Style
    local icon = favor and favor.icon and (" |T" .. tostring(favor.icon) .. ":15:15:0:0|t") or ""
    local cap = favor and favor.max and (S.Grey(" / ") .. S.Count(favor.max)) or ""
    return S.Count(count) .. cap .. icon   -- (the icon ends the line, at the window's edge)
end

-- The counter's two columns: its label and its number.
function U.FavorText()
    local S = F.Style
    local favor = F.Reputation.Favor()
    if not favor then return S.Grey("Merchant's Favor:"), S.Grey("?") end
    return S.Grey(favor.name .. ":"), FavorValue(favor.count, favor)
end

-- The Pending Favor figure: what the sealed crates give, then in grey brackets what the crates not filled yet would add.
function U.PendingText()
    local S = F.Style
    local open = F.Crates.Unfilled(F.Held)
    local favor = F.Reputation.Favor()
    local icon = favor and favor.icon and (" |T" .. tostring(favor.icon) .. ":15:15:0:0|t") or ""
    return S.Count(F.Crates.Pending(F.Held)) .. (open > 0 and (" " .. S.Grey("(" .. open .. ")")) or "") .. icon
end

-- The label's colon stands a number column left of the number's right edge. The column has room for FAVOR_ROOM (or a wider number shown), so the
-- label stays where it is as the count changes and the Crates window's Pending Favor line under it, in the same two columns, never runs into it.
-- The Pending figure is measured on every tab and window, shown or not, so the label does not move from one to the next.
local FAVOR_ROOM = 9999
function U.PlaceFavor(host)
    local column = 0
    local function Fit(text)
        local width = text:GetStringWidth()
        if F.Number(width) then column = math.max(column, math.ceil(width)) end
    end
    Fit(host.favorText)
    for _, value in ipairs({ FavorValue(FAVOR_ROOM, F.Reputation.Favor()), U.PendingText() }) do
        host.favorMeasure:SetText(" " .. value)
        Fit(host.favorMeasure)
    end
    host.favorLabel:ClearAllPoints()
    host.favorLabel:SetPoint("RIGHT", host.favorText, "RIGHT", -column, 0)
end

-- Anchors `target` only when it is not already there: ClearAllPoints + SetPoint on a frame under the pointer makes the game drop and
-- re-find the frame under the mouse (OnLeave then OnEnter, a tooltip blink), so a row that has not moved must not be re-anchored.
local function PlaceAt(target, point, x, y)
    if target.placedPoint == point and target.placedX == x and target.placedY == y then return end
    target:ClearAllPoints()
    target:SetPoint(point, frame, point, x, -y)
    target.placedPoint, target.placedX, target.placedY = point, x, y
end

-- Puts every row and the footer at their heights. `openIndex` is the page row the detail panel sits under (nil: none) and `extra` the
-- height it adds: the rows below it and the whole footer move down by that much (as in Deffar Profession Profit's list). Returns the footer's top.
local function PlaceVertical(openIndex, extra)
    for index, row in ipairs(rows) do
        local y = ROWS_Y + (index - 1) * (ROW_H + ROW_GAP)
        if openIndex and index > openIndex then y = y + extra end
        PlaceAt(row, "TOPLEFT", SIDE, y)
    end
    local foot = FOOT_Y + (openIndex and extra or 0)
    if frame.dividerAt ~= foot then
        frame.dividerAt = foot
        frame.divider:ClearAllPoints()
        frame.divider:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -foot)
        frame.divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -foot)
    end
    PlaceAt(frame.prev, "TOPLEFT", SIDE, foot + 8)
    PlaceAt(frame.next, "TOPLEFT", SIDE + 32, foot + 8)
    PlaceAt(frame.pageText, "TOPLEFT", SIDE + 70, foot + 11)
    PlaceAt(frame.priceButton, "TOPLEFT", SIDE + 250, foot + 8)
    PlaceAt(frame.refreshButton, "TOPRIGHT", -SIDE, foot + 8)
    PlaceAt(frame.note, "TOPLEFT", SIDE + 4, foot + 34)
    return foot
end

function U.Refresh()
    if not frame or not frame:IsShown() then return end
    for _, col in ipairs(COLS) do headings[col.key].label:SetText(HeadingText(col)) end
    headings.name.label:SetText(HeadingText({ head = "Item", sort = "name" }))
    for _, heading in pairs(headings) do
        local on = F.db.sort == heading.sortKey
        local c = on and GOLD or GREY
        heading.label:SetTextColor(c[1], c[2], c[3])
    end
    -- the zone must belong to the continent in use (a saved zone of another continent, or a name no writ has, is dropped)
    if F.db.zone then
        local found = false
        for _, zone in ipairs(F.Calc.Zones(F.WRITS or {}, F.db.continent)) do if zone == F.db.zone then found = true end end
        if not found then F.db.zone = nil end
    end
    for _, tab in ipairs(frame.tabs) do
        tab.selected = tab.continent == F.db.continent and not state.bags
        PaintTab(tab)
    end
    frame.bagsTab.selected = state.bags
    local carried = 0
    for _, writ in ipairs(F.WRITS or {}) do if F.Held(writ.doc) > 0 then carried = carried + 1 end end
    frame.bagsTab.label:SetText(BagsLabel(carried))   -- (how many of the writs are carried: a reason to look)
    PaintTab(frame.bagsTab)
    frame.zoneButton.label:SetText(F.db.zone or "All zones")
    frame.zoneButton:SetShown(not state.bags)   -- (the In bags tab shows the writs carried, whatever zone they are handed in)
    frame.zoneLabel:SetShown(not state.bags)
    frame.routeButton:SetShown(state.bags)
    data.list = U.BuildRows()
    U.Layout(U.Widths(data.list))
    local total = #data.list
    local pages = math.max(1, math.ceil(total / PAGE))
    state.page = math.max(1, math.min(state.page, pages))
    local first = (state.page - 1) * PAGE
    for index = 1, PAGE do
        local d = data.list[first + index]
        if d then FillRow(rows[index], d) else rows[index].data = nil; rows[index]:Hide() end
    end
    F.TotalsUI.Refresh()
    frame.pageText:SetText("Page " .. state.page .. "/" .. pages .. "   " .. total .. " writ(s)" .. (total ~= #(F.WRITS or {}) and (" of " .. #(F.WRITS or {})) or ""))
    frame.prev:SetShown(pages > 1)
    frame.next:SetShown(pages > 1)
    if total == 0 then
        frame.empty:SetText(#(F.WRITS or {}) == 0 and "No writ data." or (state.bags and "No Craftsman's Writ in your bags (or none matches the search and filters)." or "No writ matches. Clear the search or loosen the filters."))
        frame.empty:Show()
    else
        frame.empty:Hide()
    end
    local name = F.Prices.Name()
    frame.priceButton:SetShown(F.Prices.BothLoaded())
    frame.priceButton.label:SetText("Prices: " .. (name or "?"))
    frame.note:SetText(name and "" or "No price addon: install Auctionator (or TSM) to price the writs.")
    frame.rankButton.label:SetText(F.db.rank == 0 and "All" or F.Calc.RANKS[F.db.rank])
    frame.statusButton.label:SetText(U.STATUS[F.db.status or "available"])
    frame.priced.mark:SetShown(F.db.pricedOnly == true)
    frame.both.mark:SetShown(F.db.bothSides == true)
    frame.writOnly.mark:SetShown(F.db.writOnly == true)
    frame.pouch.mark:SetShown(F.db.showPouch == true)
    U.RefreshReputation()

    -- the detail panel, when the shift-clicked writ is on this page
    local openIndex, extra
    if state.selected then
        for index = 1, PAGE do
            local d = rows[index].data
            if d and d.writ.quest == state.selected then openIndex = index; break end
        end
    end
    if openIndex then
        extra = PaintDetail(rows[openIndex].data) + ROW_GAP
        PlaceAt(frame.detail, "TOPLEFT", SIDE, ROWS_Y + openIndex * (ROW_H + ROW_GAP))
        frame.detail:Show()
    else
        frame.detail:Hide()
    end
    local foot = PlaceVertical(openIndex, extra or 0)
    -- the window is as tall as the footer, and the note under it when there is one (as Profession Profit's)
    local noteH = frame.note:GetStringHeight()
    noteH = F.Number(noteH) and math.ceil(noteH) or 0
    frame:SetHeight(noteH > 0 and (foot + 34 + noteH + 10) or (foot + 36))
end

-- Item names arrive a moment after the game loads them: one redraw for a burst of GET_ITEM_INFO_RECEIVED.
local pending
function U.RefreshSoon()
    if pending or not frame or not frame:IsShown() then return end
    pending = true
    local function Run() pending = false; U.Refresh() end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(0.3, Run) else Run() end
end

function U.Place()
    frame:ClearAllPoints()
    local db = F.db
    if db and F.Number(db.left) and F.Number(db.top) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.left, db.top)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

---------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------

local TIPS = {
    rank = function()
        return { "Rank", { "Shows", F.db.rank == 0 and "All" or F.Calc.RANKS[F.db.rank] }, { hint = "Click: Choose a rank" } }
    end,
    refresh = { "Refresh", { "Reads", "the auction prices again" } },
    luck = { "Luck", { "Shows", "what the writs cost and the pouches gave" }, { hint = "Click: Open" } },
    held = { "Held", { "Writs", "in bags, bank or mail" }, { "Bought ones", "leave the lists" }, { "Route", "needs them in hand" } },
    route = { "Route", { "Lists", "the stops for the ready writs" }, { hint = "Click: Open the route" } },
    totals = function() return F.TotalsUI.TIPS.toggle end,
    prices = function()
        local first = F.Prices.Name() or "?"
        return { "Price source", { "First", first }, { "Backup", first == "TSM" and "Auctionator" or "TSM" }, { hint = "Click: Switch" } }
    end,
    status = function()
        return { "Show", { "Shows", U.STATUS[F.db.status or "available"] }, { "Done", "the writ was handed in" }, { "All", "also the bought ones" }, { hint = "Click: Choose" } }
    end,
    priced = { "Priced only", { "Hides", "writs with a missing price" } },
    both = { "Both factions", { "Shows", "the other side's writs too" } },
    pouch = { "Pouch", { "Adds", "a Pouch column" }, { "Total, Per rep", "less the pouch average" } },
    writHeld = { "Writ held only", { "On", "a held writ leaves the list" }, { "Off", "its goods must be held too" }, { "Held", "bags, bank or mail" } },
    reputation = function(host)   -- (the window whose bar is under the pointer: its repInfo is what RefreshReputation read)
        local pending = host and host.repInfo or { points = 0, quests = 0 }
        local read = pending.read
        local tip = { read and read.name or "Reputation" }
        if read and read.current then tip[#tip + 1] = { "Standing", F.Style.Count(read.current) .. F.Style.Grey(" / ") .. F.Style.Count(read.max) } end
        local bags, mail = pending.bagPoints or pending.points, pending.points - (pending.bagPoints or pending.points)
        if bags > 0 then
            tip[#tip + 1] = { "In your bags", F.Style.Paint(F.Style.GOLDCODE, "+" .. bags) .. F.Style.Grey(" (" .. F.Style.Plural(pending.bagQuests or pending.quests, "writ", "writs") .. ")") }
        elseif mail <= 0 then
            tip[#tip + 1] = { "In your bags", F.Style.Grey("no writ with its goods") }
        end
        if mail > 0 then   -- (writs prepared in the mailbox: the goods and the writ are there, one Take away)
            tip[#tip + 1] = { "In the mailbox", F.Style.Paint(F.Style.GOLDCODE, "+" .. mail) .. F.Style.Grey(" (" .. F.Style.Plural(pending.quests - (pending.bagQuests or 0), "writ", "writs") .. ")") }
        end
        return tip
    end,
    zone = function()
        return { "Zone", { "Shows", F.db.zone or "all zones" }, { hint = "Click: Choose a zone" } }
    end,
}

-- The toolbar: rows of controls, each led by a grey caption naming its group (as Profession Profit's View / Value / Shopping rows). The
-- check boxes sit in fixed columns so they line up and never move; Search is anchored to the window's right edge.
local function Caption(text, y)
    local caption = Text(frame, nil, GREY)
    caption:SetPoint("LEFT", frame, "TOPLEFT", SIDE + 6, -(y + 9))
    caption:SetText(text)
end

local function BuildToolbar()
    -- Filters on the first row, View on the second: Search ends the View row, so it sits flush above the top right of the columns
    local row2 = CHECK_Y + ROW_PITCH
    Caption("Filters", CHECK_Y)
    Caption("View", row2)

    local search = CreateFrame("EditBox", nil, frame)
    search:SetSize(SEARCH_W, 18)
    search:SetPoint("RIGHT", frame, "TOPRIGHT", -SIDE, -(row2 + 9))
    search.fill, search.edges = Box(search, { 0.06, 0.06, 0.07 }, { 0.34, 0.34, 0.37 })
    search:SetFontObject("GameFontHighlightSmall")
    search:SetAutoFocus(false)
    search:SetMaxLetters(40)
    search:SetTextInsets(5, 18, 0, 0)
    search:SetScript("OnEditFocusGained", function(self)
        for _, edge in ipairs(self.edges) do Color(edge, GOLD) end
        self:HighlightText()   -- a click selects all the text, so typing replaces it
    end)
    search:SetScript("OnEditFocusLost", function(self) for _, edge in ipairs(self.edges) do Color(edge, { 0.34, 0.34, 0.37 }) end end)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged", function(self)
        state.search = (self:GetText() or ""):lower()
        if self.clearButton then self.clearButton:SetShown(self:GetText() ~= "") end
        state.page = 1
        U.Refresh()
    end)
    AddClear(search)
    frame.search = search
    local label = Text(frame, nil, GREY)
    label:SetPoint("RIGHT", search, "LEFT", -6, 0)
    label:SetText("Search")

    local function Check(text, tip, width, slot, onClick)
        local box = MakeCheck(frame, text, tip, width, onClick)
        box:SetPoint("LEFT", frame, "TOPLEFT", SIDE + 6 + CAPTION_W + (slot - 1) * SLOT_W, -(row2 + 9))
        return box
    end
    frame.priced = Check("Priced only", TIPS.priced, 90, 1, function()
        F.db.pricedOnly = not F.db.pricedOnly
        state.page = 1
        U.Refresh()
    end)
    frame.both = Check("Both factions", TIPS.both, 104, 2, function()
        F.db.bothSides = not F.db.bothSides
        state.page = 1
        U.Refresh()
    end)
    frame.writOnly = Check("Writ held only", TIPS.writHeld, 100, 3, function()
        F.db.writOnly = not F.db.writOnly
        state.page = 1
        U.Refresh()
    end)

    frame.pouch = Check("Pouch", TIPS.pouch, POUCH_W, 4, function()
        F.db.showPouch = not (F.db.showPouch == true)
        if not F.db.showPouch and F.db.sort == "pouch" then F.db.sort, F.db.desc = "perrep", nil end   -- (the column sorted by is gone)
        state.page = 1
        U.Refresh()
    end)

    -- Available / Completed / All: the writs not handed in, the ones handed in (they leave the first list and appear in the second), both
    local statusLabel = Text(frame, nil, GREY)
    statusLabel:SetPoint("LEFT", frame, "TOPLEFT", SIDE + 6 + CAPTION_W, -(CHECK_Y + 9))
    statusLabel:SetText("Show")
    frame.statusButton = MakeDropdown(frame, 96, function()
        local list = {}
        for _, key in ipairs(U.STATUS_ORDER) do list[#list + 1] = { value = key, text = U.STATUS[key] } end
        return list
    end, function(value)
        F.db.status = value
        state.page = 1
        U.Refresh()
    end, TIPS.status)
    frame.statusButton:SetPoint("LEFT", statusLabel, "RIGHT", 6, 0)

    local rankLabel = Text(frame, nil, GREY)
    rankLabel:SetPoint("LEFT", frame.statusButton, "RIGHT", 16, 0)
    rankLabel:SetText("Rank")
    frame.rankButton = MakeDropdown(frame, 110, function()
        local list = { { value = 0, text = "All" } }
        for rank, name in ipairs(F.Calc.RANKS) do list[#list + 1] = { value = rank, text = name } end
        return list
    end, function(value)
        F.db.rank = value
        state.page = 1
        U.Refresh()
    end, TIPS.rank)
    frame.rankButton:SetPoint("LEFT", rankLabel, "RIGHT", 6, 0)

    -- the zones of the continent in use (All: every zone a writ is handed in at)
    local zoneLabel = Text(frame, nil, GREY)
    frame.zoneLabel = zoneLabel
    zoneLabel:SetPoint("LEFT", frame.rankButton, "RIGHT", 16, 0)
    zoneLabel:SetText("Zone")
    frame.zoneButton = MakeDropdown(frame, 170, function()
        local list = { { value = false, text = "All zones" } }
        for _, zone in ipairs(F.Calc.Zones(F.WRITS or {}, F.db.continent)) do list[#list + 1] = { value = zone, text = zone } end
        return list
    end, function(value)
        F.db.zone = value or nil
        state.page = 1
        U.Refresh()
    end, TIPS.zone)
    frame.zoneButton:SetPoint("LEFT", zoneLabel, "RIGHT", 6, 0)

    -- the Held tab's Route button (first row, right end: Search is under it): the Route window takes this window's place (RouteUI.lua)
    frame.routeButton = MakeButton(frame, F.Style.ROUTE_LABEL, 70, 18)
    frame.routeButton:SetPoint("RIGHT", frame, "TOPRIGHT", -SIDE, -(CHECK_Y + 9))
    frame.routeButton:SetScript("OnClick", function() F.RouteUI.OpenFrom(frame) end)
    WithTip(frame.routeButton, TIPS.route)
    frame.routeButton:Hide()

    -- the Totals panel's button: outside the window, flush against its right edge at the height of the X; the panel opens at the edge and the button
    -- moves to the panel's far side (TotalsUI.lua)
    frame.totalsButton = MakeButton(frame, ">>", 26, 18)
    frame.totalsButton:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, -6)
    frame.totalsButton:SetScript("OnClick", function() F.TotalsUI.Toggle() end)
    WithTip(frame.totalsButton, TIPS.totals)
end

local function BuildFooter()
    frame.empty = Text(frame, nil, GREY, "CENTER")
    frame.empty:SetPoint("TOP", frame, "TOP", 0, -(ROWS_Y + 50))
    frame.empty:SetWordWrap(true)
    frame.empty:Hide()

    frame.divider = frame:CreateTexture(nil, "BORDER")
    frame.divider:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -FOOT_Y)
    frame.divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -FOOT_Y)
    frame.divider:SetHeight(1)
    Color(frame.divider, DIVIDER)

    local function Turn(delta)
        local pages = math.max(1, math.ceil(#data.list / PAGE))
        local target = state.page + delta
        if target >= 1 and target <= pages then state.page = target; U.Refresh() end
    end
    frame.prev = MakeButton(frame, "<", 28, 18)
    frame.prev:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(FOOT_Y + 8))
    frame.prev:SetScript("OnClick", function() Turn(-1) end)
    frame.next = MakeButton(frame, ">", 28, 18)
    frame.next:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 32, -(FOOT_Y + 8))
    frame.next:SetScript("OnClick", function() Turn(1) end)
    frame.pageText = Text(frame, nil, GREY)
    frame.pageText:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 70, -(FOOT_Y + 11))
    frame:SetScript("OnMouseWheel", function(_, delta) Turn(delta > 0 and -1 or 1) end)

    -- which addon the prices come from first, only when both TSM and Auctionator are loaded (one click switches; the other is the backup)
    frame.priceButton = MakeButton(frame, "Prices", 120, 18)
    frame.priceButton:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 250, -(FOOT_Y + 8))
    frame.priceButton:SetScript("OnClick", function()
        F.db.ahAddon = F.Prices.Addon() == "tsm" and "auctionator" or "tsm"
        U.Refresh()
    end)
    WithTip(frame.priceButton, TIPS.prices)
    frame.priceButton:Hide()

    frame.refreshButton = MakeButton(frame, "Refresh", 64, 18)
    frame.refreshButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -(FOOT_Y + 8))
    frame.refreshButton:SetScript("OnClick", function() state.page = 1; U.Refresh() end)
    WithTip(frame.refreshButton, TIPS.refresh)

    frame.note = Text(frame, nil, GREY)
    frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 4, -(FOOT_Y + 34))
    frame.note:SetWordWrap(true)
    frame.note:SetJustifyV("TOP")
end

-- The strip under a window's tab strip: the bar across, then the faction's line under it; the gold part of the bar is the reputation waiting in
-- the bags. On the right of the faction's line, the Merchant's Favor counter. Built on `host` (the Writs window or the Crates window), which keeps
-- the pieces (repTrack, repBar, repPending, repText, favorText); U.RefreshReputation(host) fills them.
local function BuildReputation(host)
    host = host or frame
    local bar = CreateFrame("Frame", nil, host)
    bar:SetPoint("TOPLEFT", host, "TOPLEFT", SIDE + 6, -REP_BAR_Y)
    bar:SetSize(200, REP_BAR_H)   -- (as wide as the faction's line under it: RefreshReputation)
    bar:EnableMouse(true)
    Box(bar, { 0.06, 0.06, 0.07 }, { 0.34, 0.34, 0.37 })
    host.repTrack = bar
    host.repBar = bar:CreateTexture(nil, "ARTWORK")
    host.repBar:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
    host.repBar:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 1, 1)
    Color(host.repBar, { 0.56, 0.71, 0.66 })   -- the dusty teal of the percentages
    host.repPending = bar:CreateTexture(nil, "OVERLAY")
    host.repPending:SetPoint("TOPLEFT", host.repBar, "TOPRIGHT", 0, 0)
    host.repPending:SetPoint("BOTTOMLEFT", host.repBar, "BOTTOMRIGHT", 0, 0)
    Color(host.repPending, { 1, 0.82, 0, 0.95 })   -- the title gold
    bar:SetScript("OnEnter", function(self) ShowControlTip(self, function() return TIPS.reputation(host) end) end)
    bar:SetScript("OnLeave", HideTip)
    host.repText = Text(host, nil, TEXT)
    host.repText:SetPoint("TOPLEFT", host, "TOPLEFT", SIDE + 6, -REP_Y)
    -- the Favor counter is one and a half times the size of the line beside it (2x was too big), centred on the bar and the faction's line (two rows)
    host.favorText = Text(host, nil, TEXT, "RIGHT")
    host.favorText:SetPoint("RIGHT", host, "TOPRIGHT", -(SIDE + 6), -(REP_BAR_Y + FAVOR_H / 2))
    host.favorLabel = Text(host, nil, TEXT, "RIGHT")   -- (placed a number column left of the number: U.PlaceFavor)
    host.favorLabel:SetPoint("RIGHT", host.favorText, "RIGHT", -100, 0)
    host.favorMeasure = Text(host, nil, TEXT)          -- never shown: the width of the widest number the column makes room for
    host.favorMeasure:Hide()
    for _, text in ipairs({ host.favorText, host.favorLabel, host.favorMeasure }) do
        local face, size, flags = text:GetFont()
        if F.String(face) and F.Number(size) then text:SetFont(face, size * 1.5, flags) end
    end
    -- the counter shows the currency's own game tooltip, as an item's icon shows the item's (the rows, the details panel): the hit area is label and number
    local favorHit = CreateFrame("Frame", nil, host)
    favorHit:SetPoint("TOPLEFT", host.favorLabel, "TOPLEFT")
    favorHit:SetPoint("BOTTOMRIGHT", host.favorText, "BOTTOMRIGHT")
    favorHit:EnableMouse(true)
    favorHit:SetScript("OnEnter", function(self)
        if type(GameTooltip) ~= "table" then return end
        if not F.TipOwner(self, "ANCHOR_LEFT") then return end
        local id = F.Reputation.FAVOR_CURRENCY
        local shown = false
        if F.Has(GameTooltip, "SetCurrencyByID") then shown = pcall(GameTooltip.SetCurrencyByID, GameTooltip, id)
        elseif F.Has(GameTooltip, "SetHyperlink") then shown = pcall(GameTooltip.SetHyperlink, GameTooltip, "currency:" .. id) end
        if not shown then   -- (the client would not draw it: the name at least)
            GameTooltip:ClearLines()
            GameTooltip:AddLine("Merchant's Favor", 1, 0.82, 0)
        end
        GameTooltip:Show()
    end)
    favorHit:SetScript("OnLeave", HideTip)
    host.favorHit = favorHit
end

local function Build()
    frame = CreateFrame("Frame", "DeffarCraftsmansWritFrame", UIParent)
    frame:SetSize(F.Style.BASE_WIDTH, FOOT_Y + 36)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:Hide()
    Box(frame, { 0, 0, 0, 0.92 }, { 0.20, 0.20, 0.20 })
    frame.measure = Text(frame, nil, TEXT)   -- never shown: only used to measure text widths
    frame.measure:Hide()
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "DeffarCraftsmansWritFrame" end
    frame:SetScript("OnShow", function() U.Refresh() end)
    U.Track("writs", frame)

    -- the drag handle covers the title strip only, left of the X: nothing clickable sits under it
    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", 34, 0)   -- (starts right of the Luck button: a handle over it would take its clicks)
    handle:SetPoint("TOPRIGHT", -(MODE_X + 2 * MODE_W + 4), 0)   -- (not over the Writs / Crates tabs, the gear and the X)
    handle:SetHeight(HANDLE_H)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() frame:StartMoving() end)
    handle:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local left, top = frame:GetLeft(), frame:GetTop()
        if F.db and F.Number(left) and F.Number(top) then F.db.left, F.db.top = left, top end
        U.Place()
    end)
    -- the Luck window: a button reading [L] at the top left, exactly where the luck window's back arrow is (22 x 18); this window hides and the luck
    -- window takes its place (LuckUI.lua), as Profession Profit's
    frame.luckTop = MakeButton(frame, "[L]", 22, 18)
    frame.luckTop:SetPoint("TOPLEFT", 8, -6)
    frame.luckTop:SetScript("OnClick", function() F.LuckUI.OpenFrom(frame) end)
    WithTip(frame.luckTop, TIPS.luck)
    local title = Text(frame, "GameFontNormal", GOLD)
    title:SetPoint("TOPLEFT", 36, -10)
    title:SetText("Craftsman's Writ")
    local close = MakeButton(frame, "X", 22, 18)
    CloseStyle(close)
    frame.close = close
    close:SetPoint("TOPRIGHT", -8, -6)
    close:SetScript("OnClick", function() frame:Hide() end)
    frame.modeTabs = ModeTabs(frame, "writs", function() F.CratesUI.OpenFrom(frame) end)
    if F.Guide then F.Guide.Attach(frame, MakeButton, ShowControlTip, GUIDE_X) end   -- (the "?", left of the gear)
    if F.Settings then F.Settings.Attach(frame, MakeButton, ShowControlTip, GEAR_X) end   -- (the gear, left of the X as Profession Profit's)

    -- the tab strip under the title bar (a flat bar, a thin rule beneath, as Profession Profit's profession tabs): the one tab of this window
    local strip = frame:CreateTexture(nil, "BACKGROUND")
    strip:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -TAB_Y)
    strip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -TAB_Y)
    strip:SetHeight(TAB_H)
    Color(strip, TAB_BAR)
    local stripRule = frame:CreateTexture(nil, "ARTWORK")
    stripRule:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(TAB_Y + TAB_H))
    stripRule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(TAB_Y + TAB_H))
    stripRule:SetHeight(1)
    Color(stripRule, DIVIDER)
    -- All, then a tab per continent: a click shows that continent's writs (the zone choice starts again at all zones)
    frame.tabs = {}
    local previous
    local names = { "All" }
    for _, continent in ipairs(F.Calc.CONTINENTS) do names[#names + 1] = continent end
    for _, name in ipairs(names) do
        local continent = name ~= "All" and name or nil
        local tab = MakeTab(frame, name, TAB_W, TAB_H, function()
            F.db.continent, F.db.zone = continent, nil
            state.bags = false
            state.page = 1
            U.Refresh()
        end)
        if previous then tab:SetPoint("LEFT", previous, "RIGHT", 0, 0) else tab:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -TAB_Y) end
        tab.continent = continent
        frame.tabs[#frame.tabs + 1] = tab
        previous = tab
    end

    -- the In bags tab at the right end of the strip: the writs carried, with what is ready to hand in
    local bagsTab = MakeTab(frame, "Held", TAB_W, TAB_H, function()
        state.bags = true
        state.page = 1
        U.Refresh()
    end)
    bagsTab:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -TAB_Y)
    bagsTab.accent = BAGS_TAB
    WithTip(bagsTab, TIPS.held)
    PaintTab(bagsTab)
    frame.bagsTab = bagsTab

    BuildReputation()
    BuildToolbar()

    local rule = frame:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(HEAD_Y - 6))
    rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(HEAD_Y - 6))
    rule:SetHeight(1)
    Color(rule, DIVIDER)

    MakeHeading("name", "Item", "name", true):SetPoint("TOPLEFT", frame, "TOPLEFT", NAME_X, -HEAD_Y)
    for _, col in ipairs(COLS) do MakeHeading(col.key, col.head, col.sort, col.left) end
    for index = 1, PAGE do rows[index] = MakeRow(index) end
    frame.detail = MakeDetail()
    BuildFooter()
    U.Layout(U.Widths({}))
    U.Place()
end

function U.Frame()
    if not frame then Build() end
    return frame
end

-- Whether the In bags tab is showing (RouteUI.lua follows it).
function U.BagsTab()
    return state.bags == true
end

-- The window that was open when the human last closed one of the addon's windows, and where it was (F.db.lastWindow, lastLeft, lastTop): /dcw and the
-- minimap button open that one again, there. Every window calls U.Track(key, frame) once, when it is built. A window swap (the Crates tab, the back
-- arrow) hides one and shows the next, so the last write is the window that is still up.
U.LAST = { writs = "UI", crates = "CratesUI", luck = "LuckUI", crateluck = "CrateLuckUI", route = "RouteUI" }
U.LAST_ORDER = { "crates", "luck", "crateluck", "route" }

function U.Track(key, window)
    window:HookScript("OnShow", function() if F.db then F.db.lastWindow = key end end)
    window:HookScript("OnHide", function(self)
        local left, top = self:GetLeft(), self:GetTop()
        if F.db and F.Number(left) and F.Number(top) then F.db.lastWindow, F.db.lastLeft, F.db.lastTop = key, left, top end
    end)
end

-- Opens the window that was open last, where it was; the main window when nothing is remembered.
function U.OpenLast()
    local db = F.db or {}
    local key, left, top = db.lastWindow, db.lastLeft, db.lastTop
    if not (F.Number(left) and F.Number(top)) then left, top = nil, nil end
    local module = key and key ~= "writs" and U.LAST[key] and F[U.LAST[key]] or nil
    if not module then U.ShowAt(left, top); return end
    if key == "route" then
        module.OpenFrom({ GetLeft = function() return left end, GetTop = function() return top end, Hide = function() end })
    elseif key == "crates" then
        module.ShowAt(left, top)
    else
        module.Show()
        if left then
            local window = module.Frame()
            window:ClearAllPoints()
            window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
    end
end

-- /dcw and the minimap button: an open window of the addon closes (and is remembered); with none open the last one opens again.
function U.Toggle()
    U.Frame()
    if frame:IsShown() then frame:Hide(); return end
    for _, key in ipairs(U.LAST_ORDER) do
        local module = F[U.LAST[key]]
        if module and module.IsShown and module.IsShown() then
            if key == "route" then module.Toggle() else module.Hide() end
            return
        end
    end
    U.OpenLast()
end

function U.Show()
    U.Frame()
    frame:Show()
end

-- Opens the window with its top left at the given screen point (the Luck window's back arrow: where that window was). Not saved.
function U.ShowAt(left, top)
    U.Frame()
    frame:Show()
    if F.Number(left) and F.Number(top) then
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
end

-- The look's pieces for the Luck window (LuckUI.lua), as Profession Profit's U.W.
U.NetText = NetText
U.W = { EscapeClose = EscapeClose, Box = Box, Text = Text, SetText = SetText, MakeButton = MakeButton, Skin = Skin, Paint = PaintButton, CloseStyle = CloseStyle, MakeTab = MakeTab, PaintTab = PaintTab, BAGS_TAB = BAGS_TAB, BagsLabel = BagsLabel, Color = Color, ShowTip = ShowControlTip,
    AddClear = AddClear, GOLD = GOLD, TEXT = TEXT, GREY = GREY, DIVIDER = DIVIDER, ROW = ROW, ROWALT = ROWALT, ROWHOVER = ROWHOVER, TAB_BAR = TAB_BAR,
    SIDE = SIDE, ROW_H = ROW_H, ROW_GAP = ROW_GAP, PAGE = PAGE, ICON = ICON, TAB_Y = TAB_Y, TAB_H = TAB_H, TAB_W = TAB_W, TAB_SHIFT = TAB_SHIFT,
    HANDLE_H = HANDLE_H, UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark", ModeTabs = ModeTabs, MODE_W = MODE_W, GEAR_X = GEAR_X, GUIDE_X = GUIDE_X, MODE_X = MODE_X, ForwardClicks = ForwardClicks,
    HEAD_Y = HEAD_Y, ROWS_Y = ROWS_Y, FOOT_Y = FOOT_Y, CHECK_Y = CHECK_Y, ROW_PITCH = ROW_PITCH, REP_BAR_Y = REP_BAR_Y, FAVOR_H = FAVOR_H, BuildReputation = BuildReputation, PlaceFavor = U.PlaceFavor, PendingText = U.PendingText,
    MakeCheck = MakeCheck, MakeInput = MakeInput, CAPTION_W = CAPTION_W, SLOT_W = SLOT_W }

-- The width the window has now: the Crates window takes the same, so the two look alike when one replaces the other.
function U.Width() return frame and frame:GetWidth() or F.Style.BASE_WIDTH end
