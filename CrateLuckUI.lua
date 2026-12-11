-- Deffar Craftsman's Writ: the Crates Luck window. The Writs Luck window's build (LuckUI.lua) for the Waylaid Crates: opened from the [L] button of the
-- Crates window (which hides, this one takes its place) and left with the back arrow; a tab strip (All and a rank each), Session / Character /
-- Lifetime under it, a sortable page of rows (one per crate filled or bought), a Total row, a summary and the footer with the pages. A row says how
-- many crates were filled, what they cost (the real price paid where the purchase was seen, the market price otherwise), the Merchant's Favor
-- they gave and what a crate and a coin cost on average. The books are Core\CrateLuck.lua's; this file only draws.
local _, F = ...
local U = {}
F.CrateLuckUI = U
local W = F.UI.W
local S = F.Style

local SIDE, ROW_H, ROW_GAP, PAGE, ICON = W.SIDE, W.ROW_H, W.ROW_GAP, W.PAGE, W.ICON
local GOLD, TEXT, GREY = W.GOLD, W.TEXT, W.GREY
local TAB_Y, TAB_H, TAB_W, TAB_SHIFT, HANDLE_H = W.TAB_Y, W.TAB_H, W.TAB_W, W.TAB_SHIFT, W.HANDLE_H
local FILTER_Y = 30 + TAB_SHIFT + 8            -- the scope row under the tab strip
local HEAD_Y = FILTER_Y + 30
local ROWS_Y = HEAD_Y + 18
local NAME_X = SIDE + 3 + ICON + 4
local NAME_MIN, NAME_MAX, GAP, COL_PAD = 100, 140, 6, 2

local COLS = {
    { key = "n",      head = "Filled" },
    { key = "b",      head = "Bought" },
    { key = "s",      head = "Paid" },
    { key = "c",      head = "Coins" },
    { key = "g",      head = "Returned" },
    { key = "avg",    head = "Per crate" },
    { key = "per",    head = "Per coin" },
}
local HEADINGS = { name = "Crate" }
for _, col in ipairs(COLS) do HEADINGS[col.key] = col.head end

local state = { page = 1, rank = nil, search = "", scope = nil }
local frame, rows = nil, {}
local list, total = {}, nil
U.state, U.rows = state, rows

local function HideTip()
    if type(GameTooltip) == "table" then GameTooltip:Hide() end
end

---------------------------------------------------------------------------
-- The figures
---------------------------------------------------------------------------

-- What the sort reads for a row.
local function SortValue(row, key)
    local stat = row.stat
    if key == "name" then return (row.name or ""):lower() end
    if key == "avg" then return stat.n > 0 and stat.s / stat.n or nil end
    if key == "per" then return stat.c > 0 and (stat.s - stat.g) / stat.c or nil end
    return stat[key]
end

local function SortKey() return F.db.crateLuckSort or "n" end
local function SortDesc()
    if F.db.crateLuckDesc ~= nil then return F.db.crateLuckDesc end
    return SortKey() ~= "name" and SortKey() ~= "avg" and SortKey() ~= "per"   -- (the dearest is not what one looks for: the cheapest first)
end

local function Arrange(items)
    local key, descending = SortKey(), SortDesc()
    table.sort(items, function(a, b)
        local x, y = SortValue(a, key), SortValue(b, key)
        if x == nil or y == nil then
            if x == nil and y == nil then return (a.name or "") < (b.name or "") end
            return x ~= nil
        end
        if x ~= y then
            if descending then return x > y end
            return x < y
        end
        return (a.name or "") < (b.name or "")
    end)
    return items
end

local function Money(copper)
    return F.Money(math.floor(copper + 0.5))
end

-- The cells of a row (or of the Total row): { key = text }.
local function Cells(stat)
    local paid = stat.n > 0 and Money(stat.s) or S.Grey("-")
    if stat.u > 0 then paid = paid .. " " .. S.Paint(S.ORANGECODE, "?") end   -- (some units had no price: left out)
    return {
        n = stat.n > 0 and tostring(stat.n) or S.Grey("-"),
        b = stat.b > 0 and tostring(stat.b) or S.Grey("-"),
        s = paid,
        c = stat.c > 0 and tostring(stat.c) or S.Grey("-"),
        g = stat.g > 0 and Money(stat.g) or S.Grey("-"),
        avg = stat.n > 0 and Money(stat.s / stat.n) or S.Grey("-"),
        per = stat.c > 0 and Money((stat.s - stat.g) / stat.c) or S.Grey("-"),
    }
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------

local TIPS = {
    back = { "Waylaid Crates", { hint = "Click: Back" } },
    session = { "Session", { "Counts", "since login or reload" } },
    char = { "Character", { "Counts", "this character, saved" } },
    life = { "Lifetime", { "Counts", "all characters, saved" } },
    reset = { "Reset session", { "Clears", "this session's counts" } },
    search = { "Search", { "Matches", "part of a crate's name" }, { "Esc", "clears" } },
    paid = { "Paid", { "Real", "what the auction house charged" }, { "Market", "today's price, if never seen" }, { "?", "an item with no price" } },
    bought = { "Bought", { "Crates", "bought at the auction house" }, { "Materials", "all the bundles' items together" } },
    coins = { "Coins", { "Merchant's Favor", "the filled crates gave" } },
    refund = { "Returned", { "Silver", "the hand-ins pay for them" } },
    per = { "Per coin", { "Paid", "less the silver returned, per Favor" } },
}

local function ShowRowTip(row)
    local d = row.data
    if type(GameTooltip) ~= "table" or not d then return end
    local stat = d.stat
    if not F.TipOwner(row, "ANCHOR_CURSOR_RIGHT") then return end
    GameTooltip:ClearLines()
    S.Title(GameTooltip, d.crate and d.crate.name or d.name)
    if d.crate then S.Line(GameTooltip, "Filled", S.Count(stat.n)) end
    if stat.n > 0 then
        S.Line(GameTooltip, "Paid", Money(stat.s))
        S.Line(GameTooltip, "Units at the real price", S.Count(stat.r))
        if stat.m > 0 then S.Line(GameTooltip, "Units at the market price", S.Count(stat.m)) end
        if stat.u > 0 then S.Line(GameTooltip, "Units with no price", S.Paint(S.ORANGECODE, tostring(stat.u))) end
        if stat.c > 0 then S.Line(GameTooltip, "Merchant's Favor", S.Count(stat.c)) end
        if stat.g > 0 then S.Line(GameTooltip, "Silver returned", Money(stat.g)) end
    end
    if stat.b > 0 then
        S.Line(GameTooltip, d.crate and "Crates bought" or "Units bought", stat.b .. " for " .. Money(stat.bs))
        S.Line(GameTooltip, "Each", Money(stat.bs / stat.b))
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Layout and refresh
---------------------------------------------------------------------------

local function Measure(text)
    frame.measure:SetText(text)
    local width = frame.measure:GetStringWidth()
    return F.Number(width) and math.ceil(width) or 0
end

local function Widths()
    local widths = { name = Measure(HEADINGS.name) }
    for _, col in ipairs(COLS) do widths[col.key] = Measure(col.head) end
    local function Take(row)
        widths.name = math.max(widths.name, Measure(row.name or ""))
        for key, text in pairs(Cells(row.stat)) do widths[key] = math.max(widths[key], Measure(text)) end
    end
    for _, row in ipairs(list) do Take(row) end
    if total then
        for key, text in pairs(Cells(total)) do widths[key] = math.max(widths[key], Measure(text)) end
    end
    widths.name = math.max(NAME_MIN, math.min(NAME_MAX, widths.name + 2))
    for _, col in ipairs(COLS) do widths[col.key] = widths[col.key] + COL_PAD end
    return widths
end

local function Layout(widths)
    local key = tostring(widths.name)
    for _, col in ipairs(COLS) do key = key .. "," .. widths[col.key] end
    if frame.layoutKey == key then return end
    frame.layoutKey = key
    local cols = {}
    for _, col in ipairs(COLS) do cols[#cols + 1] = { key = col.key, w = widths[col.key] } end
    local pos, nameW, width = S.Columns(cols, { gap = GAP, nameX = NAME_X, minName = widths.name, rightPad = SIDE + 5, width = S.BASE_WIDTH })
    frame:SetWidth(width)
    frame.pos = pos
    local function Place(row)
        row:SetWidth(width - 2 * SIDE)
        row.name:SetWidth(nameW - 4)
        if row.nameHit then
            row.nameHit:ClearAllPoints()
            row.nameHit:SetPoint("LEFT", row, "LEFT", NAME_X - SIDE, 0)
            row.nameHit:SetWidth(nameW - 4)
        end
        for _, col in ipairs(COLS) do
            local cell = row.cell[col.key]
            cell:ClearAllPoints()
            cell:SetPoint("LEFT", row, "LEFT", pos[col.key].x - SIDE, 0)
            cell:SetWidth(pos[col.key].w)
        end
    end
    for _, row in ipairs(rows) do Place(row) end
    Place(frame.total)
    frame.heads.name:SetWidth(nameW)
    for _, col in ipairs(COLS) do
        local heading = frame.heads[col.key]
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", frame, "TOPLEFT", pos[col.key].x, -HEAD_Y)
        heading:SetWidth(pos[col.key].w)
    end
    frame.summary:SetWidth(width - 2 * (SIDE + 6))
    frame.note:SetWidth(width - 2 * (SIDE + 6))
end

local function PaintFill(row)
    local color = row.alt and W.ROWALT or W.ROW
    if row.hover then color = W.ROWHOVER end
    W.Color(row.fill, color)
end

local function PaintScope(scope)
    local on = state.scope == scope.key
    local c = (on or scope.hover) and (on and GOLD or TEXT) or GREY
    scope.label:SetTextColor(c[1], c[2], c[3])
    scope.marker:SetShown(on)
end

-- The sum of the crate rows (the Materials row has units of other items and only adds to what was bought).
local function SumRows(rows)
    local sum = F.CrateLuck.Total({})
    local materials = { b = 0, bs = 0 }
    for _, row in ipairs(rows) do
        if row.crate then
            for field, value in pairs(row.stat) do sum[field] = sum[field] + value end
        else
            materials.b, materials.bs = materials.b + row.stat.b, materials.bs + row.stat.bs
        end
    end
    return sum, materials
end

local function Summary(totals, materials)
    local lines = {}
    if totals.n > 0 then
        local text = S.Count(totals.n) .. S.Grey(totals.n == 1 and " crate filled for " or " crates filled for ") .. Money(totals.s)
            .. S.Grey(", ") .. S.Count(totals.c) .. S.Grey(" Merchant's Favor")
        if totals.c > 0 then
            text = text .. S.Grey(" (") .. Money(totals.s / totals.n) .. S.Grey(" a crate, ") .. Money((totals.s - totals.g) / totals.c) .. S.Grey(" a coin after ")
                .. Money(totals.g) .. S.Grey(" returned)")
        end
        lines[#lines + 1] = text
    end
    if totals.b > 0 or materials.b > 0 then
        local text = S.Grey("Bought: ") .. S.Count(totals.b) .. S.Grey(totals.b == 1 and " crate for " or " crates for ") .. Money(totals.bs)
        if materials.b > 0 then text = text .. S.Grey(", materials for ") .. Money(materials.bs) end
        lines[#lines + 1] = text
    end
    local favor = F.Reputation.Favor()
    if favor then lines[#lines + 1] = S.Grey(favor.name .. " held: ") .. S.Count(favor.count) end
    if totals.u > 0 then lines[#lines + 1] = S.Paint(S.ORANGECODE, totals.u .. " item(s) had no price and are left out of Paid.") end
    return table.concat(lines, "\n")
end

local function Matches(row)
    if state.search == "" then return true end
    return (row.name or ""):lower():find(state.search, 1, true) ~= nil
end

function U.Refresh()
    if not frame or not frame:IsShown() then return end
    state.scope = F.db.crateLuckScope
    if not F.Luck.SCOPES[state.scope] then state.scope = "char"; F.db.crateLuckScope = "char" end
    local all = F.CrateLuck.Rows(state.scope, state.rank)
    list = {}
    for _, row in ipairs(all) do if Matches(row) then list[#list + 1] = row end end
    Arrange(list)
    local materials
    total, materials = SumRows(list)
    state.materials = materials
    Layout(Widths())
    for _, tab in ipairs(frame.tabs) do
        tab.selected = tab.rank == state.rank
        W.PaintTab(tab)
    end
    for _, scope in pairs(frame.scopes) do PaintScope(scope) end
    frame.reset:SetShown(state.scope == "session")
    for key, heading in pairs(frame.heads) do
        local on = SortKey() == key
        local c = on and GOLD or GREY
        heading.label:SetTextColor(c[1], c[2], c[3])
    end

    local pages = math.max(1, math.ceil(#list / PAGE))
    state.page = math.max(1, math.min(state.page, pages))
    local first = (state.page - 1) * PAGE
    local shown = 0
    for index = 1, PAGE do
        local row, d = rows[index], list[first + index]
        if d then
            shown = shown + 1
            row.data = d
            row:Show()
            local meta = F.ItemMeta(d.crate and d.crate.id or 0)
            row.icon:SetTexture(d.crate and (meta.icon or W.UNKNOWN_ICON) or "Interface\\Icons\\INV_Misc_Bag_10")
            row.name:SetText(d.name)
            local q = S.QUALITY[meta.quality or 1] or TEXT
            row.name:SetTextColor(q[1], q[2], q[3])
            for key, text in pairs(Cells(d.stat)) do row.cell[key]:SetText(text) end
            PaintFill(row)
        else
            row.data = nil
            row:Hide()
        end
    end

    -- under the last row: the Total row (the whole list, not just the page), the summary, then the footer
    -- (a list of several pages is always as tall as a full page: nothing moves when the last page is short)
    local y = ROWS_Y + (pages > 1 and PAGE or math.max(shown, 1)) * (ROW_H + ROW_GAP) + 4
    local totalRow = frame.total
    if #list > 0 then
        totalRow.data = nil
        for key, text in pairs(Cells(total)) do totalRow.cell[key]:SetText(text) end
        totalRow:ClearAllPoints()
        totalRow:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -y)
        totalRow:Show()
        y = y + ROW_H + ROW_GAP + 6
        frame.empty:Hide()
    else
        totalRow:Hide()
        frame.empty:SetText(#all == 0 and "Nothing filled or bought yet. Buy a Waylaid Crate and fill it." or "No crate matches. Clear the search.")
        frame.empty:Show()
    end
    frame.summary:SetText(Summary(total, state.materials or { b = 0, bs = 0 }))
    frame.summary:ClearAllPoints()
    frame.summary:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 6, -y)
    local summaryH = frame.summary:GetStringHeight()
    summaryH = F.Number(summaryH) and math.ceil(summaryH) or 0
    local foot = y + summaryH + (summaryH > 0 and 10 or 4)
    frame.divider:ClearAllPoints()
    frame.divider:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -foot)
    frame.divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -foot)
    frame.prev:ClearAllPoints(); frame.prev:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(foot + 8))
    frame.next:ClearAllPoints(); frame.next:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 32, -(foot + 8))
    frame.pageText:ClearAllPoints(); frame.pageText:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 70, -(foot + 11))
    frame.pageText:SetText("Page " .. state.page .. "/" .. pages .. "   " .. #list .. " row(s)")
    frame.prev:SetShown(pages > 1)
    frame.next:SetShown(pages > 1)
    frame.height = foot + 36
    frame:SetHeight(foot + 36)
end

local pending
function U.RefreshSoon()
    if pending or not frame or not frame:IsShown() then return end
    pending = true
    local function Run() pending = false; U.Refresh() end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(0.3, Run) else Run() end
end

---------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------

function U.Place()
    frame:ClearAllPoints()
    local db = F.db
    if db and F.Number(db.crateLuckLeft) and F.Number(db.crateLuckTop) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.crateLuckLeft, db.crateLuckTop)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

local function SortBy(key)
    if SortKey() == key then
        F.db.crateLuckDesc = not SortDesc()
    else
        F.db.crateLuckSort, F.db.crateLuckDesc = key, nil
    end
    state.page = 1
    U.Refresh()
end

local function MakeRow(index)
    local row = CreateFrame("Button", nil, frame)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(ROWS_Y + (index - 1) * (ROW_H + ROW_GAP)))
    row:SetSize(S.BASE_WIDTH - 2 * SIDE, ROW_H)
    row:Hide()
    row.fill = row:CreateTexture(nil, "BACKGROUND")
    row.fill:SetAllPoints()
    row.alt = index % 2 == 0
    W.Color(row.fill, row.alt and W.ROWALT or W.ROW)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON, ICON)
    row.icon:SetPoint("LEFT", row, "LEFT", 3, 0)
    -- the item's own tooltip over the icon, as the main window's and Profession Profit's list (no click action on a Luck row, so nothing to pass on)
    local iconHit = CreateFrame("Frame", nil, row)
    iconHit:SetAllPoints(row.icon)
    iconHit:EnableMouse(true)
    iconHit:SetScript("OnEnter", function(self)
        local id = row.data and row.data.crate and row.data.crate.id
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
    row.name = W.Text(row, nil, TEXT)
    row.name:SetPoint("LEFT", row, "LEFT", NAME_X - SIDE, 0)
    row.cell = {}
    for _, col in ipairs(COLS) do row.cell[col.key] = W.Text(row, nil, TEXT, "RIGHT") end
    -- the tooltip belongs to the crate's name (as in the main window)
    local hit = CreateFrame("Frame", nil, row)
    hit:SetSize(100, ROW_H)
    hit:EnableMouse(true)   -- (no click action on a Luck row, so nothing to pass on)
    hit:SetScript("OnEnter", function() row.hover = true; PaintFill(row); ShowRowTip(row) end)
    hit:SetScript("OnLeave", function()
        HideTip()
        if not (type(row.IsMouseOver) == "function" and row:IsMouseOver()) then row.hover = false; PaintFill(row) end
    end)
    row.nameHit = hit
    row:SetScript("OnEnter", function(self) self.hover = true; PaintFill(self) end)
    row:SetScript("OnLeave", function(self)
        if type(self.IsMouseOver) == "function" and self:IsMouseOver() then return end
        self.hover = false
        PaintFill(self)
        HideTip()
    end)
    return row
end

local function Build()
    frame = CreateFrame("Frame", "DeffarCraftsmansWritCrateLuckFrame", UIParent)
    frame:SetSize(S.BASE_WIDTH, 360)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:Hide()
    W.Box(frame, { 0, 0, 0, 0.92 }, { 0.20, 0.20, 0.20 })
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "DeffarCraftsmansWritCrateLuckFrame" end
    frame:SetScript("OnShow", function() U.Refresh() end)
    F.UI.Track("crateluck", frame)
    frame.measure = W.Text(frame, nil, TEXT)   -- never shown: only used to measure text widths
    frame.measure:Hide()

    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", 34, 0)
    handle:SetPoint("TOPRIGHT", -34, 0)
    handle:SetHeight(HANDLE_H)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() frame:StartMoving() end)
    handle:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local left, top = frame:GetLeft(), frame:GetTop()
        if F.db and F.Number(left) and F.Number(top) then F.db.crateLuckLeft, F.db.crateLuckTop = left, top end
        U.Place()
    end)

    -- the way back to the main window: the return arrow at the top left, drawn from plain bars as Profession Profit's is
    local back = W.MakeButton(frame, "", 22, 18)
    back:SetPoint("TOPLEFT", 8, -6)
    back.bars = {}
    local function Bar(x, y, w, h)
        local bar = back:CreateTexture(nil, "OVERLAY")
        bar:SetSize(w, h)
        bar:SetPoint("TOPLEFT", back, "TOPLEFT", 4 + x, -(3 + y))
        W.Color(bar, TEXT)
        back.bars[#back.bars + 1] = bar
    end
    Bar(0, 2, 2, 2); Bar(2, 1, 1, 4); Bar(3, 0, 1, 6)
    Bar(4, 2, 9, 2)
    Bar(11, 2, 2, 8)
    Bar(5, 8, 8, 2)
    local function Tint(color) for _, bar in ipairs(back.bars) do W.Color(bar, color) end end
    back:SetScript("OnClick", function() U.Back() end)
    back:HookScript("OnEnter", function(self) Tint(GOLD); W.ShowTip(self, TIPS.back) end)
    back:HookScript("OnLeave", function() Tint(TEXT); HideTip() end)
    frame.back = back
    local title = W.Text(frame, "GameFontNormal", GOLD)
    title:SetPoint("TOPLEFT", 36, -10)
    title:SetText("Waylaid Crates Luck")
    local close = W.MakeButton(frame, "X", 22, 18)
    W.CloseStyle(close)
    frame.close = close
    close:SetPoint("TOPRIGHT", -8, -6)
    close:SetScript("OnClick", function() frame:Hide() end)

    -- the tab strip: all the crates, or one rank's
    local strip = frame:CreateTexture(nil, "BACKGROUND")
    strip:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -TAB_Y)
    strip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -TAB_Y)
    strip:SetHeight(TAB_H)
    W.Color(strip, W.TAB_BAR)
    local stripRule = frame:CreateTexture(nil, "ARTWORK")
    stripRule:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(TAB_Y + TAB_H))
    stripRule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(TAB_Y + TAB_H))
    stripRule:SetHeight(1)
    W.Color(stripRule, W.DIVIDER)
    frame.tabs = {}
    local names = { "All" }
    for _, name in ipairs(F.CRATE_RANKS or {}) do names[#names + 1] = name end
    local previous
    for index, name in ipairs(names) do
        local rank = index > 1 and (index - 1) or nil
        local tab = W.MakeTab(frame, name, TAB_W, TAB_H, function()
            state.rank, state.page = rank, 1
            U.Refresh()
        end)
        if previous then tab:SetPoint("LEFT", previous, "RIGHT", 0, 0) else tab:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -TAB_Y) end
        tab.rank = rank
        frame.tabs[#frame.tabs + 1] = tab
        previous = tab
    end

    -- Session / Character / Lifetime: plain text on its own row, the one in use gold with a thin underline
    frame.scopes = {}
    local x = SIDE + 6
    for _, spec in ipairs({ { "session", "Session", 64 }, { "char", "Character", 76 }, { "life", "Lifetime", 64 } }) do
        local scope = CreateFrame("Button", nil, frame)
        scope:SetSize(spec[3], 20)
        scope:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -FILTER_Y)
        scope:RegisterForClicks("LeftButtonUp")
        scope.key = spec[1]
        scope.label = W.Text(scope, nil, GREY, "CENTER")
        scope.label:SetAllPoints()
        scope.label:SetText(spec[2])
        scope.marker = scope:CreateTexture(nil, "ARTWORK")
        scope.marker:SetPoint("BOTTOMLEFT", 4, 0)
        scope.marker:SetPoint("BOTTOMRIGHT", -4, 0)
        scope.marker:SetHeight(2)
        W.Color(scope.marker, GOLD)
        scope:SetScript("OnClick", function() F.db.crateLuckScope = spec[1]; state.page = 1; U.Refresh() end)
        scope:SetScript("OnEnter", function(self) self.hover = true; PaintScope(self); W.ShowTip(self, TIPS[spec[1]]) end)
        scope:SetScript("OnLeave", function(self) self.hover = false; PaintScope(self); HideTip() end)
        frame.scopes[spec[1]] = scope
        x = x + spec[3] + 4
    end
    frame.reset = W.MakeButton(frame, "Reset session", 96, 20)
    frame.reset:SetPoint("LEFT", frame.scopes.life, "RIGHT", 16, 0)
    frame.reset:SetScript("OnClick", function() F.CrateLuck.ResetSession(); U.Refresh() end)
    frame.reset:HookScript("OnEnter", function(self) W.ShowTip(self, TIPS.reset) end)
    frame.reset:HookScript("OnLeave", HideTip)

    local search = CreateFrame("EditBox", nil, frame)
    search:SetSize(150, 18)
    search:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -(FILTER_Y + 1))
    search.fill, search.edges = W.Box(search, { 0.06, 0.06, 0.07 }, { 0.34, 0.34, 0.37 })
    search:SetFontObject("GameFontHighlightSmall")
    search:SetAutoFocus(false)
    search:SetMaxLetters(40)
    search:SetTextInsets(5, 18, 0, 0)
    W.AddClear(search)
    search:SetScript("OnEditFocusGained", function(self) for _, edge in ipairs(self.edges) do W.Color(edge, GOLD) end; self:HighlightText() end)
    search:SetScript("OnEditFocusLost", function(self) for _, edge in ipairs(self.edges) do W.Color(edge, { 0.34, 0.34, 0.37 }) end end)
    search:SetScript("OnTextChanged", function(self)
        if self.clearButton then self.clearButton:SetShown(self:GetText() ~= "") end
        state.search = (self:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        state.page = 1
        U.Refresh()
    end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEscapePressed", function(self)
        if self:GetText() ~= "" then self:SetText("") else self:ClearFocus() end
    end)
    search:HookScript("OnEnter", function(self) W.ShowTip(self, TIPS.search) end)
    search:HookScript("OnLeave", HideTip)
    frame.search = search
    local searchLabel = W.Text(frame, nil, GREY)
    searchLabel:SetPoint("RIGHT", search, "LEFT", -6, 0)
    searchLabel:SetText("Search")

    -- the headings are buttons: a click sorts by that column, the sorted one is gold
    frame.heads = {}
    local function Heading(key, justify)
        local heading = CreateFrame("Button", nil, frame)
        heading:SetSize(60, 14)
        heading.label = W.Text(heading, nil, GREY, justify)
        heading.label:SetAllPoints()
        heading.label:SetText(HEADINGS[key])
        heading:SetScript("OnEnter", function(self) self.label:SetTextColor(TEXT[1], TEXT[2], TEXT[3]) end)
        heading:SetScript("OnLeave", function(self) local c = SortKey() == key and GOLD or GREY; self.label:SetTextColor(c[1], c[2], c[3]) end)
        heading:SetScript("OnClick", function() SortBy(key) end)
        frame.heads[key] = heading
    end
    Heading("name", "LEFT")
    frame.heads.name:SetPoint("TOPLEFT", frame, "TOPLEFT", NAME_X, -HEAD_Y)
    for _, col in ipairs(COLS) do Heading(col.key, "RIGHT") end
    for key, tip in pairs({ s = TIPS.paid, b = TIPS.bought, c = TIPS.coins, g = TIPS.refund, per = TIPS.per }) do
        frame.heads[key]:HookScript("OnEnter", function(self) W.ShowTip(self, tip) end)
        frame.heads[key]:HookScript("OnLeave", HideTip)
    end
    local rule = frame:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(HEAD_Y - 6))
    rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(HEAD_Y - 6))
    rule:SetHeight(1)
    W.Color(rule, W.DIVIDER)

    for index = 1, PAGE do rows[index] = MakeRow(index) end

    -- the Total row: gold-tinted, under the last row
    frame.total = MakeRow(1)
    frame.total.nameHit:Hide()
    frame.total:EnableMouse(false)
    W.Color(frame.total.fill, { 0.09, 0.075, 0.02, 0.95 })
    frame.total.name:SetText("Total")
    frame.total.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    frame.total.icon:Hide()
    frame.total.iconHit:Hide()
    frame.total.name:ClearAllPoints()
    frame.total.name:SetPoint("LEFT", frame.total, "LEFT", 6, 0)
    frame.total.fill:SetAllPoints()
    frame.total:SetScript("OnEnter", nil)
    frame.total:SetScript("OnLeave", nil)

    frame.empty = W.Text(frame, nil, GREY, "CENTER")
    frame.empty:SetPoint("TOP", frame, "TOP", 0, -(ROWS_Y + 40))
    frame.empty:SetWordWrap(true)
    frame.empty:Hide()

    frame.summary = W.Text(frame, nil, TEXT)
    frame.summary:SetWordWrap(true)
    frame.summary:SetJustifyV("TOP")
    frame.divider = frame:CreateTexture(nil, "BORDER")
    frame.divider:SetHeight(1)
    W.Color(frame.divider, W.DIVIDER)
    frame.prev = W.MakeButton(frame, "<", 28, 18)
    frame.next = W.MakeButton(frame, ">", 28, 18)
    frame.pageText = W.Text(frame, nil, GREY)
    local function Turn(delta)
        local target = state.page + delta
        local last = math.max(1, math.ceil(#list / PAGE))
        if target >= 1 and target <= last then state.page = target; U.Refresh() end
    end
    frame.prev:SetScript("OnClick", function() Turn(-1) end)
    frame.next:SetScript("OnClick", function() Turn(1) end)
    frame:SetScript("OnMouseWheel", function(_, delta) Turn(delta > 0 and -1 or 1) end)
    frame.note = W.Text(frame, nil, GREY)   -- (kept empty, as Profession Profit's: the sizing counts its height)
    frame.note:SetWordWrap(true)
    U.Place()
end

function U.Frame()
    if not frame then Build() end
    return frame
end

function U.IsShown() return frame ~= nil and frame:IsShown() end
function U.Hide() if frame then frame:Hide() end end

function U.Show()
    U.Frame()
    frame:Show()
end

function U.Toggle()
    U.Frame()
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

-- The Crates window's [L] button: that window hides and this one opens with its top left exactly where the Crates window's was. Not saved.
function U.OpenFrom(crates)
    local left = crates and crates:GetLeft()
    local top = crates and crates:GetTop()
    if crates then crates:Hide() end
    U.Show()
    if F.Number(left) and F.Number(top) then
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
end

-- The back arrow: this window closes and the Crates window opens with its top left where this one's was.
function U.Back()
    local left = frame and frame:GetLeft()
    local top = frame and frame:GetTop()
    if frame then frame:Hide() end
    HideTip()
    F.CratesUI.ShowAt(left, top)
end
