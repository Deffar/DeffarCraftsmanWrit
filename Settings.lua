-- Deffar Craftsman's Writ: the settings window, opened by the gear at the top right of the Writs and the Crates window (left of the X, as in Profession Profit; the Writs / Crates tabs are left of it).
-- It is Deffar Profession Profit's settings window (Settings\Settings.lua: a sidebar of pages, sections with a heading bar that fold with a click,
-- switch rows with a grey help line, square toggles that are gold when on), with this addon's title and switches. It holds the addon's LOGIC and
-- DISPLAY switches; the controls used while looking at a list (filters, the buying rows, Search) stay on the windows. Every setting is saved in the
-- one DeffarCraftsmansWritDB (Core\Core.lua `CleanDB`). Built the first time it is opened (nothing is created at load).
local _, F = ...
local G = {}
F.Settings = G

local WIDTH, HEIGHT = 540, 340
local HEAD_H = 30                                       -- the title bar, as in the main window
local NAV_W = 150                                       -- the sidebar of pages
local BAR_H, ROW_H, ROW_GAP, SECTION_GAP = 24, 32, 8, 10   -- a section's heading bar, a two-line row, the gap between rows and between sections
local COG = "Interface\\AddOns\\DeffarCraftsmansWrit\\SettingsCog"

local GOLD, TEXT, GREY = {1, 0.82, 0}, {0.90, 0.90, 0.92}, {0.70, 0.70, 0.73}
local HEADER = {0.95, 0.76, 0}
local WIN, EDGE = {0, 0, 0, 0.92}, {0.20, 0.20, 0.20}
local BAR, RULE = {0.035, 0.035, 0.04, 1}, {0.16, 0.16, 0.18}   -- the sidebar, thin rules
local PANEL, HEADBAR, ROWALT = {0.045, 0.045, 0.05, 1}, {0.125, 0.125, 0.14, 1}, {0.065, 0.065, 0.073, 1}

local function Color(texture, color)
    texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
end

local function Box(frame, fill, border)
    local background = frame:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(frame)
    Color(background, fill)
    local edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local edge = frame:CreateTexture(nil, "BORDER")
        if side == "TOP" or side == "BOTTOM" then
            edge:SetPoint(side .. "LEFT", frame, side .. "LEFT")
            edge:SetPoint(side .. "RIGHT", frame, side .. "RIGHT")
            edge:SetHeight(1)
        else
            edge:SetPoint("TOP" .. side, frame, "TOP" .. side)
            edge:SetPoint("BOTTOM" .. side, frame, "BOTTOM" .. side)
            edge:SetWidth(1)
        end
        Color(edge, border)
        edges[#edges + 1] = edge
    end
    return background, edges
end

-- A coloured rectangle drawn on `frame`, positioned from its top-left corner.
local function Rect(frame, layer, color, x, y, w, h)
    local t = frame:CreateTexture(nil, layer)
    t:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
    t:SetSize(w, h)
    Color(t, color)
    return t
end

local function Label(parent, text, x, y, color, template)
    local label = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    label:SetJustifyH("LEFT")
    label:SetText(text)
    local c = color or TEXT
    label:SetTextColor(c[1], c[2], c[3])
    return label
end

-- A section (a subcategory): a slightly lighter dark body with a still lighter heading bar, no outlines. Click the bar to fold it: a folded
-- section is only its bar (every section starts folded; one left open stays open, db.settingsOpen). Rows stack down from the bar with a fixed gap, every second row gets a slightly brighter
-- band, and the body grows to fit what was added. Positions are worked out by Relayout (below), which stacks a page's sections one under another.
local function LaySection(page, title, width)
    local section = { page = page, width = width, used = BAR_H + ROW_GAP, rows = 0, innerX = 12, innerWidth = width - 24, items = {}, title = title }
    local kept = F.db and F.db.settingsOpen
    section.open = type(kept) == "table" and kept[title] == true   -- folded unless it was left open (saved between sessions)
    section.body = Rect(page, "BACKGROUND", PANEL, 0, 0, width, section.used)
    section.body:SetDrawLayer("BACKGROUND", 1)
    section.bar = Rect(page, "BACKGROUND", HEADBAR, 0, 0, width, BAR_H)
    section.bar:SetDrawLayer("BACKGROUND", 2)
    section.heading = Label(page, title, 12, 0, HEADER, "GameFontHighlight")
    section.mark = Label(page, "+", width - 20, 0, GREY, "GameFontHighlight")
    section.hit = CreateFrame("Button", nil, page)
    section.hit:SetSize(width, BAR_H)
    section.hit:RegisterForClicks("LeftButtonUp")
    section.hit:SetScript("OnEnter", function() Color(section.bar, { 0.16, 0.16, 0.18, 1 }) end)
    section.hit:SetScript("OnLeave", function() Color(section.bar, HEADBAR) end)
    page.sections = page.sections or {}
    page.sections[#page.sections + 1] = section
    -- A row of the section: returns its offset under the section's top (negative); `place(offset)` is what the row's own region is set up with.
    function section:Row(height, gap)
        height, gap = height or ROW_H, gap or ROW_GAP
        self.rows = self.rows + 1
        local y = -self.used
        if self.rows % 2 == 0 then
            local band = Rect(self.page, "BACKGROUND", ROWALT, 0, 0, self.width, height + gap)
            band:SetDrawLayer("BACKGROUND", 2)
            self:Add(band, 0, y + gap / 2)
        end
        self.used = self.used + height + gap
        return y
    end
    function section:Add(region, x, y) self.items[#self.items + 1] = { region = region, x = x, y = y } end
    function section:Height() return self.open and self.used or BAR_H end
    -- Puts the section's pieces `top` down the page and shows or hides its rows.
    function section:Place(top)
        local page = self.page
        for _, piece in ipairs({ self.body, self.bar }) do piece:ClearAllPoints(); piece:SetPoint("TOPLEFT", page, "TOPLEFT", 0, top) end
        self.body:SetHeight(self:Height())
        self.heading:ClearAllPoints(); self.heading:SetPoint("TOPLEFT", page, "TOPLEFT", 12, top - (BAR_H - 12) / 2)
        self.mark:ClearAllPoints(); self.mark:SetPoint("TOPLEFT", page, "TOPLEFT", self.width - 20, top - (BAR_H - 12) / 2)
        self.mark:SetText(self.open and "-" or "+")
        self.hit:ClearAllPoints(); self.hit:SetPoint("TOPLEFT", page, "TOPLEFT", 0, top)
        for _, item in ipairs(self.items) do
            item.region:ClearAllPoints()
            item.region:SetPoint("TOPLEFT", page, "TOPLEFT", item.x, top + item.y)
            item.region:SetShown(self.open)
        end
    end
    section.hit:SetScript("OnClick", function()
        section.open = not section.open
        if F.db and type(F.db.settingsOpen) == "table" then F.db.settingsOpen[title] = section.open or nil end
        G.Relayout(page)
    end)
    return section
end

-- Stacks a page's sections under its title, each one SECTION_GAP under the one above.
function G.Relayout(page)
    local y = -46
    for _, section in ipairs(page.sections or {}) do
        section:Place(y)
        y = y - section:Height() - SECTION_GAP
    end
end

local function PaintToggle(button)
    local on = button.checked and true or false
    local track = button.track
    -- On: gold border and gold square on the dark track. Off: grey border and a dark grey square.
    -- Hovered (as in FJunk's buttons): a lighter track, the gold turns pale gold, the grey lightens, the label turns white.
    local hover = button.hover
    Color(track.fill, hover and { 0.10, 0.10, 0.12 } or { 0.12, 0.12, 0.13 })
    if on then
        local gold = hover and { 1, 0.93, 0.55 } or GOLD
        for _, edge in ipairs(track.edges) do Color(edge, gold) end
        Color(button.knob, gold)
    else
        local edge = hover and { 0.52, 0.52, 0.56 } or { 0.34, 0.34, 0.37 }
        for _, e in ipairs(track.edges) do Color(e, edge) end
        Color(button.knob, hover and { 0.42, 0.42, 0.46 } or { 0.30, 0.30, 0.33 })
    end
    button.knob:ClearAllPoints()
    button.knob:SetPoint(on and "RIGHT" or "LEFT", track, on and "RIGHT" or "LEFT", on and -3 or 3, 0)
    local text = button.hover and { 1, 1, 1 } or TEXT
    button.label:SetTextColor(text[1], text[2], text[3])
end

-- A sidebar entry: no border, a gold marker and gold text when selected.
local function PaintNav(button)
    local fill, text = BAR, GREY
    if button.selected then fill, text = { 0.085, 0.07, 0.02, 1 }, GOLD end
    if button.hover and not button.selected then fill, text = { 0.07, 0.07, 0.075, 1 }, TEXT end
    Color(button.fill, fill)
    button.label:SetTextColor(text[1], text[2], text[3])
    button.marker:SetShown(button.selected == true)
end

local function Hover(button, paint)
    button:SetScript("OnEnter", function(self) self.hover = true; paint(self) end)
    button:SetScript("OnLeave", function(self) self.hover = false; paint(self) end)
    button:HookScript("OnHide", function(self) self.hover = false; paint(self) end)
end

-- A switch with its label and an optional line of help under it; the whole row clicks.
local function Toggle(parent, text, help, width, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, help and 32 or 20)
    button:RegisterForClicks("LeftButtonUp")
    local track = CreateFrame("Frame", nil, button)
    track:SetSize(30, 14)
    track:SetPoint("LEFT", button, "LEFT", 0, 0)
    track.fill, track.edges = Box(track, { 0.12, 0.12, 0.13 }, { 0.34, 0.34, 0.37 })
    button.track = track
    button.knob = track:CreateTexture(nil, "ARTWORK")
    button.knob:SetSize(8, 8)
    button.label = Label(button, text, 40, 0, TEXT, "GameFontHighlight")
    button.label:SetWidth(width - 40)
    button.label:SetHeight(16)
    button.label:SetWordWrap(false)
    if help then
        button.help = Label(button, help, 40, -17, GREY, "GameFontHighlightSmall")
        button.help:SetWidth(width - 40)
        button.help:SetHeight(12)
        button.help:SetWordWrap(false)
    end
    function button:SetChecked(value) self.checked = value and true or false; PaintToggle(self) end
    button:SetScript("OnClick", onClick)
    Hover(button, PaintToggle)
    PaintToggle(button)
    return button
end

-- A row with a dropdown at its right end, as the main window's dropdowns: a flat button with the saved choice that opens a list under it; a click on an entry picks
-- it, a click anywhere else (or hiding the window) closes the list. `choices` are the entries (a saved choice that is not among them is listed too).
local function ChoiceRow(parent, text, help, width, choices, get, set)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, ROW_H)
    row.label = Label(row, text, 0, 0, TEXT, "GameFontHighlight")
    row.help = Label(row, help, 0, -17, GREY, "GameFontHighlightSmall")
    row.help:SetWidth(width - 150)
    row.help:SetHeight(12)
    row.help:SetWordWrap(false)
    local button = CreateFrame("Button", nil, row)
    button:SetSize(120, 18)
    button:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -1)
    button:RegisterForClicks("LeftButtonUp")
    button.fill, button.edges = Box(button, { 0.06, 0.06, 0.07 }, { 0.34, 0.34, 0.37 })
    button.text = Label(button, "", 0, 0, TEXT, "GameFontHighlightSmall")
    button.text:ClearAllPoints()
    button.text:SetPoint("LEFT", button, "LEFT", 6, 0)
    button.text:SetPoint("RIGHT", button, "RIGHT", -14, 0)
    button.arrow = Label(button, "v", 0, 0, GREY, "GameFontHighlightSmall")
    button.arrow:ClearAllPoints()
    button.arrow:SetPoint("RIGHT", button, "RIGHT", -5, 0)
    row.button = button
    local popup = CreateFrame("Frame", nil, UIParent)
    popup:SetFrameStrata("TOOLTIP")   -- (above the settings window, which is a FULLSCREEN_DIALOG)
    popup:EnableMouse(true)
    Box(popup, { 0.04, 0.04, 0.05 }, { 0.45, 0.45, 0.5 })
    popup:Hide()
    if F.UI and F.UI.W and F.UI.W.EscapeClose then F.UI.W.EscapeClose(popup) end
    popup:SetScript("OnUpdate", function(self)
        local down = type(IsMouseButtonDown) == "function" and IsMouseButtonDown("LeftButton")
        if down and not (self:IsMouseOver() or button:IsMouseOver()) then self:Hide() end
        if type(button.IsVisible) == "function" and not button:IsVisible() then self:Hide() end   -- (a folded section or a closed window takes the list with it)
    end)
    row.popup, row.entries = popup, {}
    function row:Reload() button.text:SetText(get()) end
    local function Open()
        local list = {}
        local current = get()
        local found = false
        for _, choice in ipairs(choices) do list[#list + 1] = choice; if choice == current then found = true end end
        if not found then list[#list + 1] = current end
        popup:ClearAllPoints()
        popup:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -1)
        popup:SetSize(120, #list * 18 + 2)
        for index, choice in ipairs(list) do
            local entry = row.entries[index]
            if not entry then
                entry = CreateFrame("Button", nil, popup)
                entry:SetSize(118, 18)
                entry.hover = entry:CreateTexture(nil, "HIGHLIGHT")
                entry.hover:SetAllPoints()
                Color(entry.hover, { 1, 1, 1, 0.1 })
                entry.label = Label(entry, "", 0, 0, TEXT, "GameFontHighlightSmall")
                entry.label:ClearAllPoints()
                entry.label:SetPoint("LEFT", entry, "LEFT", 6, 0)
                entry.label:SetPoint("RIGHT", entry, "RIGHT", -6, 0)
                entry:SetScript("OnClick", function(self)
                    popup:Hide()
                    if not row.off then set(self.value); row:Reload() end
                end)
                row.entries[index] = entry
            end
            entry:ClearAllPoints()
            entry:SetPoint("TOPLEFT", popup, "TOPLEFT", 1, -1 - (index - 1) * 18)
            entry.value = choice
            entry.label:SetText(choice)
            entry.label:SetTextColor(choice == current and GOLD[1] or TEXT[1], choice == current and GOLD[2] or TEXT[2], choice == current and GOLD[3] or TEXT[3])
            entry:Show()
        end
        for index = #list + 1, #row.entries do row.entries[index]:Hide() end
        popup:Show()
    end
    button:SetScript("OnClick", function()
        if row.off then return end
        if popup:IsShown() then popup:Hide() else Open() end
    end)
    return row
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local win
local switches = {}   -- every switch, by saved setting: Refresh sets it from F.db
local choiceRows = {}  -- the choice rows (a dropdown): Refresh reads their saved choice again

-- Each switch: its default (a saved nil reads as that) and `invert` for a setting saved the other way round (minimapHidden: the switch says "shown").
local SETTINGS = {
    autoSearch    = { default = true },
    hoverTips     = { default = true },
    minimapHidden = { default = false, invert = true },
    replanAfterMail = { default = true },
    openMapAtStart = { default = true },
    useHearth = { default = true },
    useTeleports = { default = true },
    routeMessages = { default = true },
    showWhatsNew = { default = true },
}

local function IsOn(key)
    local spec = SETTINGS[key]
    local value = F.db and F.db[key]
    if value == nil then value = spec.default end
    if spec.invert then return value ~= true end
    return value == true
end

function G.Refresh()
    for key, toggle in pairs(switches) do toggle:SetChecked(IsOn(key)) end
    for _, row in ipairs(choiceRows) do row:Reload() end
end

local function Build()
    local W = F.UI and F.UI.W
    if not W or type(CreateFrame) ~= "function" then return nil end
    win = CreateFrame("Frame", "DeffarCraftsmansWritSettings", UIParent)
    win:Hide()
    win:SetSize(WIDTH, HEIGHT)
    win:SetPoint("CENTER", UIParent, "CENTER", 40, 20)
    win:SetFrameStrata("FULLSCREEN_DIALOG")
    win:SetToplevel(true)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    Box(win, WIN, EDGE)
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "DeffarCraftsmansWritSettings" end

    local handle = CreateFrame("Frame", nil, win)
    handle:SetPoint("TOPLEFT", 0, 0)
    handle:SetPoint("TOPRIGHT", -44, 0)
    handle:SetHeight(HEAD_H - 1)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() win:StartMoving() end)
    handle:SetScript("OnDragStop", function() win:StopMovingOrSizing() end)
    Label(win, "Craftsman's Writ - Settings", 14, -10, GOLD, "GameFontNormal")
    local close = W.MakeButton(win, "X", 22, 18)
    W.CloseStyle(close)
    win.close = close
    close:SetPoint("TOPRIGHT", -8, -6)
    close:SetScript("OnClick", function() win:Hide() end)
    win:SetScript("OnShow", G.Refresh)

    local CW = WIDTH - NAV_W - 28   -- a page's width
    Rect(win, "BACKGROUND", BAR, 1, -HEAD_H - 1, NAV_W, HEIGHT - HEAD_H - 2):SetDrawLayer("BACKGROUND", 1)

    local pages, navButtons = {}, {}
    win.pagesByKey = pages
    local function ShowPage(key)
        for pageKey, page in pairs(pages) do page:SetShown(pageKey == key) end
        for _, button in ipairs(navButtons) do
            button.selected = button.key == key
            PaintNav(button)
        end
    end
    local function NewPage(key, label, subtitle)
        local page = CreateFrame("Frame", nil, win)
        page:SetSize(CW, HEIGHT - HEAD_H - 30)
        page:SetPoint("TOPLEFT", win, "TOPLEFT", NAV_W + 14, -(HEAD_H + 14))
        page:Hide()
        Label(page, label, 0, 0, GOLD, "GameFontNormalLarge")
        Label(page, subtitle, 0, -22, GREY)
        pages[key] = page
        local button = CreateFrame("Button", nil, win)
        button:SetSize(NAV_W - 20, 30)
        button:RegisterForClicks("LeftButtonUp")
        button.key = key
        button.fill = button:CreateTexture(nil, "BACKGROUND")
        button.fill:SetAllPoints()
        button.marker = button:CreateTexture(nil, "ARTWORK")
        button.marker:SetPoint("LEFT", button, "LEFT", 0, 0)
        button.marker:SetSize(2, 18)
        Color(button.marker, GOLD)
        button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        button.label:SetPoint("LEFT", button, "LEFT", 14, 0)
        button.label:SetText(label)
        button:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -(HEAD_H + 12) - #navButtons * 34)
        button:SetScript("OnClick", function() ShowPage(key) end)
        Hover(button, PaintNav)
        PaintNav(button)
        navButtons[#navButtons + 1] = button
        return page
    end
    -- A switch row of a section: sized from its own content (two lines with help text, one without).
    local function Switch(section, key, text, help, after)
        local toggle = Toggle(section.page, text, help, section.innerWidth, function()
            if not F.db then return end
            local nowOn = not IsOn(key)
            if SETTINGS[key].invert then F.db[key] = not nowOn else F.db[key] = nowOn end   -- (`a and b or c` would pick c when b is false)
            G.Refresh()
            if after then after() end
        end)
        section:Add(toggle, section.innerX, section:Row(help and ROW_H or 20))
        switches[key] = toggle
        return toggle
    end

    local auction = NewPage("auction", "Auction house", "What the [A] button does there.")
    local section = LaySection(auction, "Shopping list", CW)
    Switch(section, "autoSearch", "Search the list at once", "Opens Auctionator's search with the new list.")
    section = LaySection(auction, "Price addon", CW)
    local ahNames = { auto = "Auto", auctionator = "Auctionator", tsm = "TSM" }
    local ahRow = ChoiceRow(section.page, "Prices come from", "Auto takes TSM when it is loaded.", section.innerWidth, { "Auto", "Auctionator", "TSM" },
        function() return ahNames[F.db and F.db.ahAddon or "auto"] or "Auto" end,
        function(choice)
            F.db.ahAddon = choice:lower()
            G.Refresh()
            if F.UI and F.UI.Refresh and F.UI.IsShown and F.UI.IsShown() then F.UI.Refresh() end
        end)
    section:Add(ahRow, section.innerX, section:Row(ROW_H))
    choiceRows[#choiceRows + 1] = ahRow
    G.ahRow = ahRow

    local route = NewPage("route", "Route", "How a route starts and follows the mail.")
    section = LaySection(route, "Start", CW)
    Switch(section, "openMapAtStart", "Open the map at Start", "Opens the world map once when the route begins.")
    Switch(section, "useHearth", "Use the Hearthstone", "Adds a trip-home step (Hearthstone or Astral Recall) when it saves time.", function()
        if F.RouteUI and F.RouteUI.state then F.RouteUI.state.cache = nil end   -- (the route shown is made again without or with the trip home)
        if F.RouteUI and F.RouteUI.RefreshSoon then F.RouteUI.RefreshSoon() end
    end)
    Switch(section, "useTeleports", "Use teleport spells", "Adds a cast step (a druid's Teleport: Moonglade, a mage's city teleports) when it saves time.", function()
        if F.RouteUI and F.RouteUI.state then F.RouteUI.state.cache = nil end
        if F.RouteUI and F.RouteUI.RefreshSoon then F.RouteUI.RefreshSoon() end
    end)
    section = LaySection(route, "Mailbox", CW)
    Switch(section, "replanAfterMail", "Update the route after the mail", "Plans the steps left again from where you stand when the mailbox is closed.")
    section = LaySection(route, "Messages", CW)
    Switch(section, "routeMessages", "Route messages", "Says in chat when a route starts, resumes or is updated.")

    local display = NewPage("display", "Display", "What the windows show.")
    section = LaySection(display, "Tooltips", CW)
    Switch(section, "hoverTips", "Hover tips", "Shows a tip when the pointer rests on a control or a row.", function()
        if F.db.hoverTips == false and type(_G.GameTooltip) == "table" then _G.GameTooltip:Hide() end   -- (one that is open goes at once)
    end)
    section = LaySection(display, "Minimap", CW)
    Switch(section, "minimapHidden", "Minimap button", "The button that opens the window.", function()
        if F.Minimap then F.Minimap.Toggle(not (F.db.minimapHidden == true)) end
    end)
    section = LaySection(display, "Messages", CW)
    Switch(section, "showWhatsNew", "What's new after an update", "A short list once per version; /dcw new reads it any time.")

    for _, page in pairs(pages) do G.Relayout(page) end
    ShowPage("auction")
    return win
end

function G.IsShown() return win ~= nil and win:IsShown() end

-- The switch of a saved setting (nil until the window is built).
function G.SwitchOf(key) return switches[key] end

-- The section of a page by its title (tests).
function G.SectionOf(title)
    for _, page in pairs(win and win.pagesByKey or {}) do
        for _, section in ipairs(page.sections or {}) do if section.title == title then return section end end
    end
end

-- Opens the window (built on first use), or closes it when it is open.
function G.Toggle()
    if not win and not Build() then return false end
    if win:IsShown() then win:Hide() else win:Show() end
    return true
end

-- The gear at the top right of a window, left of the X (`x` from the right edge, passed by the window): SettingsCog.tga (the cog of Forever Delete Junk) in a flat
-- square button. `make` is UI.lua's MakeButton, `showTip(owner, spec)` its tooltip shower.
function G.Attach(frame, make, showTip, x)
    local button = make(frame, "", 22, 18)
    button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(x or 36), -6)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetTexture(COG)
    button.icon:SetSize(16, 16)
    button.icon:SetPoint("CENTER")
    button:SetScript("OnClick", function() G.Toggle() end)
    button:HookScript("OnEnter", function(self) showTip(self, { "Settings", { hint = "Click: open the settings." } }) end)
    button:HookScript("OnLeave", function() if type(_G.GameTooltip) == "table" then _G.GameTooltip:Hide() end end)
    frame.settingsButton = button
    return button
end
