-- Deffar Craftsman's Writ: the Crates window. The window the main window's Crates tab opens (it hides, this one takes its place, as the Luck window):
-- one row per Waylaid Crate with an [A] / [T] button that searches the auction house for the crate and the cheapest bundle it can be filled with
-- (grouped in one search), what the crate and the bundle cost, the Merchant's Favor a hand-in gives and what one point of Favor costs. A rank tab
-- strip (All, Apprentice .. Artisan), a search box, sortable headings. The sums are Core\Crates.lua's, the searching Core\Shopping.lua's; this
-- file only draws and routes clicks. The look is Luck's (LuckUI.lua), the button is the main window's.
local _, F = ...
local U = {}
F.CratesUI = U
local W = F.UI.W
local S = F.Style

local SIDE, ROW_H, ROW_GAP, PAGE, ICON = W.SIDE, W.ROW_H, W.ROW_GAP, W.PAGE, W.ICON
local GOLD, TEXT, GREY = W.GOLD, W.TEXT, W.GREY
local TAB_Y, TAB_H, TAB_W, TAB_SHIFT, HANDLE_H = W.TAB_Y, W.TAB_H, W.TAB_W, W.TAB_SHIFT, W.HANDLE_H
local RANK_TAB_W = 100   -- the rank tabs are narrower than the Writs window's continents: five of them and the In bags tab have to fit in the strip
local ABTN = 22
-- the heights are the main window's, so the Crates window is as tall as the Writs window (12 rows and the footer) and the two replace each other
-- under the tab strip: the reputation bar and the Merchant's Favor counter (the main window's strip, W.BuildReputation), then the main window's two
-- toolbar rows: the hand-in and the search box, then the cheapest crate per coin
local LIMIT_Y = W.CHECK_Y                  -- the first row of the buying controls: the limits
local FILTER_Y = W.CHECK_Y + W.ROW_PITCH    -- the second: what to buy, with Search at its right end, flush above the top right of the columns
local HEAD_Y, ROWS_Y, FOOT_Y = W.HEAD_Y, W.ROWS_Y, W.FOOT_Y
local NAME_X = SIDE + 3 + ABTN + 4 + ICON + 4
local NAME_MIN, NAME_MAX, GAP, COL_PAD = 150, 230, 6, 2

local COLS = {
    { key = "qty",    head = "Qty" },
    { key = "item",   head = "Cheapest item", left = true },
    { key = "crate",  head = "Crate" },
    { key = "mats",   head = "Bundle" },
    { key = "total",  head = "Total" },
    { key = "coins",  head = "Coins" },
    { key = "per",    head = "Per coin" },
    { key = "buy",    head = "Buy" },
}
local HEADINGS = { name = "Crate" }
for _, col in ipairs(COLS) do HEADINGS[col.key] = col.head end
local SORTABLE = { name = true, qty = true, item = true, crate = true, mats = true, total = true, coins = true, per = true }
local DEFAULT_SORT = "per"

local state = { page = 1, rank = nil, search = "", selected = nil, bags = false }   -- selected: the crate id whose price details are open; bags: the In bags tab is showing (not saved)
local DETAIL_LINE = 17
local frame, rows = nil, {}
local list, all = {}, {}
local fillFocus
U.state, U.rows = state, rows

local function HideTip()
    if type(GameTooltip) == "table" then GameTooltip:Hide() end
end

---------------------------------------------------------------------------
-- The figures
---------------------------------------------------------------------------

-- The crate's name without the "Waylaid Crate: " every one has (the title says it).
local function ShortName(row)
    return (row.name or ""):gsub("^Waylaid Crate: ", "")
end

local function SortKey()
    local key = F.db and F.db.crateSort
    return SORTABLE[key] and key or DEFAULT_SORT
end

-- The coins column is the only one that starts with the biggest first.
local function SortDesc()
    if F.db and F.db.crateDesc ~= nil then return F.db.crateDesc end
    return SortKey() == "coins"
end

local function SortValue(row, key)
    if key == "name" then return ShortName(row):lower() end
    if key == "item" then return row.best and row.best.name:lower() or nil end
    if key == "qty" then return row.best and row.best.qty or nil end
    if key == "crate" then return row.price end
    if key == "mats" then return row.mats end
    if key == "total" then return row.total end
    if key == "coins" then return row.favor end
    if key == "per" then return row.perCoin end
    return nil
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
    if copper == nil then return S.Grey("-") end
    return F.Money(math.floor(copper + 0.5))
end

-- The Buy cell: how many crates are worth buying now (Core\Crates.lua `Plan`), a ? when the listings of the crate or its material are not known yet
-- (the cheapest row only: another row is dearer per coin at its first fill, so it has nothing to buy).
local function BuyText(row)
    if not row.perCoin then return S.Grey("-") end
    if row.plan then return row.plan.n > 0 and S.Paint(S.GOLDCODE, tostring(row.plan.n)) or S.Grey("0") end
    if row.planWhy == "listings" and row.limit and row.perCoin <= row.limit then return S.Grey("?") end
    return S.Grey("-")
end

-- The cells of a row: { key = text }.
local function Cells(row)
    local item, qty = S.Grey("-"), S.Grey("-")
    if row.best then
        item, qty = row.best.name, tostring(row.best.qty)
        if row.guess then item, qty = S.Grey(item .. " ?"), S.Grey(qty) end   -- (no bundle has a price: the first one, marked)
    end
    return {
        item = item, qty = qty,
        crate = row.held and S.Grey("x" .. row.held) or Money(row.price),   -- (In bags: how many are carried, the crate is paid for)
        mats = Money(row.mats),
        total = Money(row.total),
        coins = row.favor and tostring(row.favor) or S.Grey("-"),
        per = Money(row.perCoin),
        buy = BuyText(row),
    }
end

local function Matches(row)
    if state.search == "" then return true end
    if (row.name or ""):lower():find(state.search, 1, true) then return true end
    for _, option in ipairs(row.options) do
        if option.name:lower():find(state.search, 1, true) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------

local TIPS = {
    writs = { "Writs", { hint = "Click: Show the writs" } },
    luck = { "Luck", { "Shows", "what the crates cost and gave" }, { hint = "Click: Open" } },
    held = { "Held", { "Crates", "in your bags and bank" }, { "Per coin", "the crate is paid for" } },
    search = { "Search", { "Matches", "a crate or what fills it" }, { "Esc", "clears" } },
    coins = { "Coins", { "Merchant's Favor", "a hand-in gives" } },
    per = { "Per coin", { "Crate and bundle", "per Favor" }, { "Silver", "taken off when included" }, { "?", "no price: not counted" } },
    buy = { "Buy", { "Crates", "to buy within the limits above" }, { "?", "listings not read yet" } },
}

-- Why a row's plan ends (Core\Crates.lua `Plan`, `stopped`).
local STOPS = { price = "a cheaper crate is next", ceiling = "your per coin limit", max = "your max", budget = "your budget",
    crate = "no more crates listed", material = "no more materials listed", cap = "5000 crates" }
U.STOPS = STOPS   -- (Core\BuyFill.lua says the same reason in the chat)

local function ShowRowTip(row)
    local d = row.data
    if type(GameTooltip) ~= "table" or not d then return end
    if not F.TipOwner(row, "ANCHOR_CURSOR_RIGHT") then return end
    GameTooltip:ClearLines()
    S.Title(GameTooltip, d.name)
    S.Line(GameTooltip, "Crate", d.held and ("held x" .. d.held .. ((d.bank or 0) > 0 and (", " .. d.bank .. " in the bank or mail") or "")) or Money(d.price))
    if d.silver and d.silver > 0 then S.Line(GameTooltip, "Silver returned", Money(d.silver)) end
    for index, option in ipairs(d.options) do
        local best = d.best == option
        local text = S.ItemQty(option.id, option.name, option.qty)
        S.Line(GameTooltip, text, option.total and Money(option.total) or S.Grey("?"))
        if best and not d.guess and index == 1 then GameTooltip:AddLine(S.Paint(S.GOLDCODE, "   the one searched"), 1, 1, 1) end
    end
    if d.plan and (d.plan.n > 0 or d.plan.stopped == "max" or d.plan.stopped == "budget" or d.plan.stopped == "ceiling") then
        S.Line(GameTooltip, "Buy", d.plan.n .. " (" .. Money(d.plan.cost) .. ")")
        S.Line(GameTooltip, "Stops at", STOPS[d.plan.stopped] or "?")
        if d.plan.nextPerCoin then S.Line(GameTooltip, "Then per coin", Money(d.plan.nextPerCoin)) end
        if d.plan.estimate then S.Line(GameTooltip, "Material", "at scan price") end
    elseif d.planWhy == "listings" and d.limit and d.perCoin and d.perCoin <= d.limit then
        S.Line(GameTooltip, "Buy", S.Grey("listings not read yet"))
    end
    S.Hint(GameTooltip, "Shift-click: Price details")
    S.Hint(GameTooltip, "Ctrl-click: Pin the hand-in")
    GameTooltip:Show()
end

local function ShowSearchTip(button)
    local row = button:GetParent()
    local d = row.data
    if type(GameTooltip) ~= "table" or not d then return end
    local tsm = F.Prices.Addon() == "tsm"
    if not F.TipOwner(button, "ANCHOR_RIGHT") then return end
    GameTooltip:ClearLines()
    S.Title(GameTooltip, tsm and "Search with TSM" or "Search with Auctionator")
    for _, entry in ipairs(d.search.terms) do
        GameTooltip:AddLine(S.ItemQty(entry.id, entry.name, entry.need), 1, 1, 1)
    end
    local cannot = F.Prices.CannotShop()
    if cannot and not F.Shopping.Available() then S.Reason(GameTooltip, cannot) end
    S.Hint(GameTooltip, "Click: Search the auction house")
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- The price details (as the main window's): Shift-click a row and the crate and each bundle it can be filled with open under it, with the price
-- each, the total and how old the price is; Shift-click an item there and the game's own item click happens (F.LinkItem: the chat box, or a search
-- in Auctionator / TSM).
---------------------------------------------------------------------------

-- Where the sealed crate is handed in: the player's side (Dokimi for the Horde, Marcy Baker for the Alliance), or nil when the side is not known.
local function HandIn()
    local side = F.UI.MySide and F.UI.MySide()
    return side and F.CRATE_HANDIN and F.CRATE_HANDIN[side] or nil
end

local function AgeText(id)
    if F.Depth.Cheapest(id) then return "live" end   -- (priced from the listings the game just reported: Core\Depth.lua)
    local age = F.Prices.Age(id)
    if age == nil then return "" end
    return age == 0 and "today" or (age .. "d ago")
end

local function MakeDetail()
    local detail = CreateFrame("Frame", nil, frame)
    detail:SetSize(S.BASE_WIDTH - 2 * SIDE, 96)
    detail:Hide()
    W.Box(detail, { 0.045, 0.042, 0.02, 0.96 }, { 0.36, 0.30, 0.08 })
    detail.heads = {}
    for key, label in pairs({ name = "Item", each = "Each", total = "Total", age = "Price seen" }) do
        detail.heads[key] = W.Text(detail, nil, GREY, key == "name" and "LEFT" or "RIGHT")
        detail.heads[key]:SetText(label)
    end
    detail.lines = {}
    for i = 1, 6 do   -- the crate and up to five bundles
        local line = CreateFrame("Button", nil, detail)
        line:SetHeight(16)
        line:RegisterForClicks("LeftButtonUp")
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(14, 14)
        line.icon:SetPoint("LEFT", line, "LEFT", 0, 0)
        line.name = W.Text(line, nil, TEXT)
        line.name:SetPoint("LEFT", line.icon, "RIGHT", 4, 0)
        line.each = W.Text(line, nil, TEXT, "RIGHT")
        line.total = W.Text(line, nil, TEXT, "RIGHT")
        line.age = W.Text(line, nil, GREY, "RIGHT")
        line:SetScript("OnEnter", function(self)
            if type(GameTooltip) ~= "table" or not self.itemID then return end
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            if F.Has(GameTooltip, "SetItemByID") then GameTooltip:SetItemByID(self.itemID) end
            S.Hint(GameTooltip, "Shift-click: Search it")
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", HideTip)
        line:SetScript("OnClick", function(self)
            if self.itemID and type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then F.LinkItem(self.itemID, self.itemName) end
        end)
        detail.lines[i] = line
    end
    detail.searched = W.Text(detail, nil, TEXT)
    detail.favor = W.Text(detail, nil, TEXT)
    return detail
end

local function FillLine(line, id, label, qty, unit, total, name)
    line.itemID, line.itemName = id, name
    local meta = F.ItemMeta(id)
    line.icon:SetTexture(meta.icon or W.UNKNOWN_ICON)
    local q = S.QUALITY[meta.quality or 1] or TEXT
    line.name:SetText(label)
    line.name:SetTextColor(q[1], q[2], q[3])
    line.each:SetText(Money(unit))
    line.total:SetText(qty > 1 and Money(total) or "")
    line.age:SetText(AgeText(id))
    line:Show()
end

-- Paints the details of `d` (an evaluated crate) and returns the panel's height.
local function PaintDetail(d)
    local detail = frame.detail
    for _, line in ipairs(detail.lines) do line:Hide() end
    FillLine(detail.lines[1], d.crate.id, F.ItemName(d.crate.id, d.name), 1, (not d.held) and d.price or nil, (not d.held) and d.price or nil, d.name)
    for index, option in ipairs(d.options) do
        local line = detail.lines[index + 1]
        if line then
            local label = F.ItemName(option.id, option.name) .. (option.qty > 1 and (" " .. S.Paint(S.SAGE, "x" .. option.qty)) or "")
            if index == 1 and not d.guess then label = label .. S.Paint(S.GOLDCODE, "  <- searched") end
            FillLine(line, option.id, label, option.qty, option.unit, option.total, option.name)
        end
    end
    local spot = HandIn()
    detail.searched:SetText(S.Grey("Hand in the sealed crate: ")
        .. (spot and (spot.npc .. ", " .. spot.zone .. string.format(" (%.1f, %.1f)", spot.x, spot.y)) or "Dokimi (Horde) or Marcy Baker (Alliance)")
        .. S.Grey("   Level ") .. d.level)
    detail.favor:SetText(S.Grey("Merchant's Favor: ") .. (d.favor and ("+" .. d.favor) or "?")
        .. (d.silver and d.silver > 0 and (S.Grey("   Silver returned: ") .. Money(d.silver)) or "")
        .. (d.perCoin and (S.Grey("   Per coin: ") .. Money(d.perCoin) .. S.Grey("   Total: ") .. Money(d.total)) or S.Grey("   (a price is missing)")))
    local height = 62 + (1 + #d.options) * DETAIL_LINE
    detail:SetHeight(height)
    return height
end

-- The columns of the panel follow the window's: Each under the bundle's price, Total under the total, Price seen over the last two.
local function PlaceDetail()
    local detail, pos = frame.detail, frame.pos
    if not pos then return end
    local width = frame:GetWidth() - 2 * SIDE
    detail:SetWidth(width)
    local function Put(fs, x, w, y, anchor)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, -y)
        fs:SetWidth(w)
    end
    local eachX, eachW = pos.mats.x - SIDE, pos.mats.w
    local totalX, totalW = pos.total.x - SIDE, pos.total.w
    local ageX = pos.coins.x - SIDE
    local ageW = pos.per.x + pos.per.w - pos.coins.x
    detail.heads.name:ClearAllPoints()
    detail.heads.name:SetPoint("TOPLEFT", detail, "TOPLEFT", 8, -7)
    Put(detail.heads.each, eachX, eachW, 7, detail)
    Put(detail.heads.total, totalX, totalW, 7, detail)
    Put(detail.heads.age, ageX, ageW, 7, detail)
    for index, line in ipairs(detail.lines) do
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", detail, "TOPLEFT", 8, -(22 + (index - 1) * DETAIL_LINE))
        line:SetWidth(width - 16)
        line.name:SetWidth(math.max(60, eachX - 8 - 22))
        for _, spec in ipairs({ { "each", eachX, eachW }, { "total", totalX, totalW }, { "age", ageX, ageW } }) do
            local fs = line[spec[1]]
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", line, "LEFT", spec[2] - 8, 0)
            fs:SetWidth(spec[3])
        end
    end
    detail.searched:ClearAllPoints()
    detail.searched:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 8, 22)
    detail.searched:SetWidth(width - 16)
    detail.favor:ClearAllPoints()
    detail.favor:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 8, 6)
    detail.favor:SetWidth(width - 16)
end

-- Shift-click opens or closes the details of a row (one open at a time); Ctrl-click pins the hand-in (one place for every crate).
local function RowClick(row)
    local d = row.data
    if not d then return end
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
        state.selected = (state.selected ~= d.crate.id) and d.crate.id or nil
        HideTip()
        U.Refresh()
        return
    end
    if type(IsControlKeyDown) == "function" and IsControlKeyDown() then
        HideTip()
        local spot = HandIn()
        if spot then
            F.UI.PinHandIn(spot)
        else
            F.Print("turn the sealed crate in to Dokimi (Horde, The Barrens) or Marcy Baker (Alliance, Redridge Mountains): your side is not known.")
        end
    end
end

-- A click that fails says so once in the chat (a silent click is the worst way to find a bug).
local warned
local function OnRowClick(row)
    local ok, problem = pcall(RowClick, row)
    if not ok and not warned then
        warned = true
        F.Print("the Crates window could not handle that click: " .. tostring(problem))
    end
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
    for _, row in ipairs(list) do
        widths.name = math.max(widths.name, Measure(ShortName(row)))
        for key, text in pairs(Cells(row)) do widths[key] = math.max(widths[key], Measure(text)) end
    end
    widths.name = math.max(NAME_MIN, math.min(NAME_MAX, widths.name + 2))
    for _, col in ipairs(COLS) do widths[col.key] = widths[col.key] + COL_PAD end
    return widths
end

local function Layout(widths)
    local want = math.max(S.BASE_WIDTH, F.UI.Width and F.UI.Width() or 0)   -- (the main window's width)
    local key = tostring(widths.name) .. "/" .. want
    for _, col in ipairs(COLS) do key = key .. "," .. widths[col.key] end
    if frame.layoutKey == key then return end
    frame.layoutKey = key
    local cols = {}
    for _, col in ipairs(COLS) do cols[#cols + 1] = { key = col.key, w = widths[col.key] } end
    local pos, nameW, width = S.Columns(cols, { gap = GAP, nameX = NAME_X, minName = widths.name, rightPad = SIDE + 5, width = want })
    frame:SetWidth(width)
    frame.pos = pos
    for _, row in ipairs(rows) do
        row:SetWidth(width - 2 * SIDE)
        row.name:SetWidth(nameW - 4)
        row.nameHit:ClearAllPoints()
        row.nameHit:SetPoint("LEFT", row, "LEFT", NAME_X - SIDE, 0)
        row.nameHit:SetWidth(nameW - 4)
        for _, col in ipairs(COLS) do
            local cell = row.cell[col.key]
            cell:ClearAllPoints()
            cell:SetPoint("LEFT", row, "LEFT", pos[col.key].x - SIDE, 0)
            cell:SetWidth(pos[col.key].w)
        end
    end
    frame.heads.name:SetWidth(nameW)
    for _, col in ipairs(COLS) do
        local heading = frame.heads[col.key]
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", frame, "TOPLEFT", pos[col.key].x, -HEAD_Y)
        heading:SetWidth(pos[col.key].w)
    end
end

local function PaintFill(row)
    local color = row.alt and W.ROWALT or W.ROW
    if row.hover then color = W.ROWHOVER end
    W.Color(row.fill, color)
end

-- The Held tab's line under the Merchant's Favor counter: what the sealed crates carried will give once handed in. The buying rows are hidden on that tab,
-- so the line takes the place of the first of them.
function U.RefreshPending()
    local line, hit = frame.pendingText, frame.pendingHit
    if not line then return end
    line:SetShown(state.bags == true)
    frame.pendingLabel:SetShown(state.bags == true)
    hit:SetShown(state.bags == true)
    if not state.bags then return end
    local _, list = F.Crates.Pending(F.Held)
    frame.pendingList = list
    frame.unfilledList = select(2, F.Crates.Unfilled(F.Held))
    line:SetText(W.PendingText())   -- (W.PlaceFavor, with the counter's refresh, makes room for it)
end

function U.Refresh()
    if not frame or not frame:IsShown() then return end
    local every
    if state.bags then
        every = F.Crates.Held(F.Prices.Price, F.Held, F.Owned)   -- (the crates held, bags and bank: no buying plan, the crate is already paid for)
    else
        every = F.Crates.Rows(F.Prices.Price, nil)
        local options = F.Crates.Options()
        options.price = F.Prices.Price   -- (a material whose listings are not open yet is priced from the scan)
        F.Crates.Annotate(every, F.Depth.Levels, options)   -- (how many to buy is worked out against every crate, not only the tab's)
    end
    all = {}
    for _, row in ipairs(every) do if state.bags or state.rank == nil or row.rank == state.rank then all[#all + 1] = row end end
    list = {}
    for _, row in ipairs(all) do if Matches(row) then list[#list + 1] = row end end
    Arrange(list)
    local target = F.CrateFill.SetRows(frame, list, state.bags, SIDE, 2 - FILTER_Y)   -- center the 22px button on the 18px Search row
    if target and target.crate.id ~= fillFocus then
        state.selected, fillFocus = target.crate.id, target.crate.id
        state.page = math.floor((target.index - 1) / PAGE) + 1
    end
    Layout(Widths())
    for _, tab in ipairs(frame.tabs) do
        tab.selected = tab.rank == state.rank and not state.bags
        W.PaintTab(tab)
    end
    frame.bagsTab.selected = state.bags
    local carried = 0
    for _, crate in ipairs(F.CRATES or {}) do if F.Held(crate.id) > 0 then carried = carried + 1 end end
    frame.bagsTab.label:SetText(W.BagsLabel(carried))   -- (how many kinds of crate are carried: a reason to look)
    W.PaintTab(frame.bagsTab)
    for _, control in ipairs(frame.controls) do control:SetShown(not state.bags) end   -- (the buying rows have nothing to say about crates already carried)
    U.RefreshPending()
    for _, box in ipairs({ frame.maxBox, frame.ceilingBox, frame.ceilingCopperBox, frame.budgetBox }) do   -- (a box's hint and coin icon are not its children)
        if box.icon then box.icon:SetShown(not state.bags) end
        if state.bags then box.hint:Hide() end
    end
    for key, heading in pairs(frame.heads) do
        local c = SortKey() == key and GOLD or GREY
        heading.label:SetTextColor(c[1], c[2], c[3])
    end

    local pages = math.max(1, math.ceil(#list / PAGE))
    state.page = math.max(1, math.min(state.page, pages))
    local first = (state.page - 1) * PAGE
    local shown = 0
    local shop = F.Shopping.Available()
    local tsmOnly = not shop and F.Prices.CannotShop() ~= nil
    local openIndex
    for index = 1, PAGE do
        local d = list[first + index]
        if d and d.crate.id == state.selected then openIndex = index end
    end
    local extra = 0
    if openIndex then extra = PaintDetail(list[first + openIndex]) + 4 end
    for index = 1, PAGE do
        local row, d = rows[index], list[first + index]
        if d then
            shown = shown + 1
            row.data = d
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(ROWS_Y + (index - 1) * (ROW_H + ROW_GAP) + ((openIndex and index > openIndex) and extra or 0)))
            row:Show()
            local meta = F.ItemMeta(d.crate.id)
            row.icon:SetTexture(meta.icon or W.UNKNOWN_ICON)
            row.name:SetText(ShortName(d))
            local q = (index == openIndex) and GOLD or (S.QUALITY[meta.quality or 2] or TEXT)   -- (the open row's name is gold, as the main window's)
            row.name:SetTextColor(q[1], q[2], q[3])
            for key, text in pairs(Cells(d)) do row.cell[key]:SetText(text) end
            row.abtn:SetShown(shop or tsmOnly)
            row.abtn.idle = (tsmOnly and not F.Prices.TSMAuctionVisible()) or nil
            row.abtn.label:SetText(F.Prices.Addon() == "tsm" and "T" or "A")
            W.Paint(row.abtn)
            PaintFill(row)
        else
            row.data = nil
            row:Hide()
        end
    end

    if openIndex then
        PlaceDetail()
        frame.detail:ClearAllPoints()
        frame.detail:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(ROWS_Y + openIndex * (ROW_H + ROW_GAP)))
        frame.detail:Show()
    else
        frame.detail:Hide()
    end
    local foot = FOOT_Y + extra   -- (the footer is where the main window's is: under 12 rows)
    if #list == 0 then
        frame.empty:SetText(state.bags and "No Waylaid Crate in your bags or bank (or none matches the search)." or "No crate matches. Clear the search.")
        frame.empty:Show()
    else
        frame.empty:Hide()
    end
    F.UI.RefreshReputation(frame)
    if not state.bags then frame.maxBox.Reload(); frame.ceilingBox.Reload(); frame.ceilingCopperBox.Reload(); frame.budgetBox.Reload() end   -- (Reload shows a hint again)
    frame.stopCheck.mark:SetShown(F.db.crateStop == true)
    frame.silverCheck.mark:SetShown(F.db.crateSilver ~= false)
    frame.divider:ClearAllPoints()
    frame.divider:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -foot)
    frame.divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -foot)
    frame.prev:ClearAllPoints(); frame.prev:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(foot + 8))
    frame.next:ClearAllPoints(); frame.next:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 32, -(foot + 8))
    frame.pageText:ClearAllPoints(); frame.pageText:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + 70, -(foot + 11))
    frame.pageText:SetText("Page " .. state.page .. "/" .. pages .. "   " .. #list .. " crate(s)")
    frame.refreshButton:ClearAllPoints()
    frame.refreshButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -(foot + 8))
    frame.prev:SetShown(pages > 1)
    frame.next:SetShown(pages > 1)
    frame:SetHeight(foot + 36)
    if F.CrateFill.button then F.Pointer.Sync(F.CrateFill.button) end
    F.Reader.Start()   -- (the listings of the rows now on the page)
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
    if db and F.Number(db.crateLeft) and F.Number(db.crateTop) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.crateLeft, db.crateTop)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    if F.CrateFill.button then F.Pointer.Sync(F.CrateFill.button) end
end

local function SortBy(key)
    if SortKey() == key then
        F.db.crateDesc = not SortDesc()
    else
        F.db.crateSort, F.db.crateDesc = key, nil
    end
    state.page = 1
    U.Refresh()
end

local function MakeRow(index)
    local row = CreateFrame("Button", nil, frame)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(ROWS_Y + (index - 1) * (ROW_H + ROW_GAP)))
    row:SetSize(S.BASE_WIDTH - 2 * SIDE, ROW_H)
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", OnRowClick)
    row:Hide()
    row.fill = row:CreateTexture(nil, "BACKGROUND")
    row.fill:SetAllPoints()
    row.alt = index % 2 == 0
    W.Color(row.fill, row.alt and W.ROWALT or W.ROW)

    -- the search button, as the main window's: a gold letter on a grey edge, A for Auctionator, T for TSM
    row.abtn = W.MakeButton(row, "A", ABTN, ROW_H - 6)
    row.abtn.accent = GOLD
    row.abtn:SetPoint("LEFT", row, "LEFT", 3, 0)
    row.abtn:SetScript("OnClick", function(self)
        local parent = self:GetParent()
        if parent.data then F.Shopping.Search(parent.data.search) end
    end)
    row.abtn:HookScript("OnEnter", ShowSearchTip)
    row.abtn:HookScript("OnLeave", HideTip)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON, ICON)
    row.icon:SetPoint("LEFT", row, "LEFT", 3 + ABTN + 4, 0)
    -- the item's own tooltip over the icon, as the Writs window's and Profession Profit's list
    local iconHit = CreateFrame("Frame", nil, row)
    iconHit:SetAllPoints(row.icon)
    iconHit:EnableMouse(true)
    W.ForwardClicks(iconHit, row, OnRowClick)
    iconHit:SetScript("OnEnter", function(self)
        local id = row.data and row.data.crate.id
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
    for _, col in ipairs(COLS) do row.cell[col.key] = W.Text(row, nil, TEXT, col.left and "LEFT" or "RIGHT") end
    -- the tooltip belongs to the crate's name: every bundle and what it costs
    local hit = CreateFrame("Frame", nil, row)
    hit:SetSize(100, ROW_H)
    hit:EnableMouse(true)
    W.ForwardClicks(hit, row, OnRowClick)   -- (a click on the name is a click on the row)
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

local BuildControls

---------------------------------------------------------------------------
-- The buying rows: how many crates to buy at most, where a row stops, a per-coin ceiling and a budget. Saved in F.db
-- (crateMax, crateStop, crateCeiling, crateBudget; Core\Crates.lua `Options`), all empty = no limit, stop at the next crate in line ON = the old behaviour.
---------------------------------------------------------------------------

-- Copper as typed back into a box: "1g 20s 5c" (the amounts that are there).
local function PlainMoney(copper)
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "g" end
    if silver > 0 then parts[#parts + 1] = silver .. "s" end
    if rest > 0 then parts[#parts + 1] = rest .. "c" end
    return table.concat(parts, " ")
end

-- What a money box says: "" or 0 = none (nil), a bare number is gold, "5g 20s 3c" is read as typed; anything else keeps the old value (false).
local function ReadMoney(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if text == "" then return nil end
    local copper
    if text:match("^%d+$") then copper = tonumber(text) * 10000 else copper = F.Bought.ParseMoney(text) end
    if copper == 0 then return nil end
    if F.Integer(copper, 1, 2000000000) then return copper end
    return false
end

local GOLD_ICON = "Interface\\MoneyFrame\\UI-GoldIcon"   -- (a bare number in a money box is gold, as Profession Profit's Budget box; the backslashes are doubled: Lua drops a single one and the coin never showed)
local SILVER_ICON = "Interface\\MoneyFrame\\UI-SilverIcon"
local COPPER_ICON = "Interface\\MoneyFrame\\UI-CopperIcon"

local CONTROL_TIPS = {
    max = { "Max crates", { "Buy", "at most this many of a crate" }, { "Empty or 0", "no limit" } },
    stop = { "Stop at next in line", { "On", "stop when a coin costs more than the next crate's" }, { "Off", "ignore the other crates" } },
    ceiling = { "Max per coin", { "Stop", "when a coin costs more than this" }, { "Silver, copper", "both empty: no limit" } },
    budget = { "Budget", { "Stop", "when crates and materials cost more" }, { "Empty", "no limit" } },
    silver = { "Include silver reward", { "On", "per coin less the silver returned" }, { "Off", "per coin at the full price" } },
}

function BuildControls()
    local x0 = SIDE + 6 + W.CAPTION_W
    frame.controls = {}   -- everything of the two rows, hidden on the In bags tab
    local function Caption(text, y)
        local caption = W.Text(frame, nil, GREY)
        caption:SetPoint("LEFT", frame, "TOPLEFT", SIDE + 6, -(y + 9))
        caption:SetText(text)
        frame.controls[#frame.controls + 1] = caption
    end
    local function Label(text, x, y)
        local label = W.Text(frame, nil, GREY)
        label:SetPoint("LEFT", frame, "TOPLEFT", x, -(y + 9))
        label:SetText(text)
        frame.controls[#frame.controls + 1] = label
    end
    local function Place(box, x, y) box:SetPoint("LEFT", frame, "TOPLEFT", x, -(y + 9)) end
    local function Changed()
        U.Refresh()
        F.BuyFill.Refresh()   -- (an open listing follows the new limits)
    end
    Caption("Buy", FILTER_Y)
    Caption("Limits", LIMIT_Y)

    -- a grid, as Profession Profit's budget row: columns of a label and its box, the boxes the same width. Limits row: the check box, Per coin
    -- and Budget; Buy row: Max crates, under the check box
    local LABEL_W, BOX_W = 66, 70
    local col1, col2, col3 = x0, x0 + 165, x0 + 335
    local function Box(label, column, y, numeric, maxLetters, current, commit, tip, icon)
        Label(label, column, y)
        local box = W.MakeInput(frame, BOX_W, maxLetters, numeric, current, commit, tip, nil, icon, commit)   -- (the rows below follow every keystroke)
        Place(box, column + LABEL_W, y)
        return box
    end

    frame.stopCheck = W.MakeCheck(frame, "Stop at next in line", CONTROL_TIPS.stop, 140, function()
        F.db.crateStop = not (F.db.crateStop == true)
        Changed()
    end)
    Place(frame.stopCheck, col1, LIMIT_Y)
    -- (not in frame.controls: the Held tab's Per coin follows it too, so it stays there)
    frame.silverCheck = W.MakeCheck(frame, "Include silver reward", CONTROL_TIPS.silver, 160, function()
        F.db.crateSilver = F.db.crateSilver == false
        Changed()
        F.BuyFill.Refresh()
    end)
    Place(frame.silverCheck, col2, FILTER_Y)

    -- Per coin: silver AND copper (a coin costs well under a gold), as Profession Profit's Min profit boxes; saved in copper as db.crateCeiling,
    -- both boxes empty (or 0) = no limit
    local function CeilingCommit()
        local silver, copper = tonumber(frame.ceilingBox:GetText()) or 0, tonumber(frame.ceilingCopperBox:GetText()) or 0
        if F.Integer(silver, 0, 20000000) and F.Integer(copper, 0, 99) then
            local total = silver * 100 + copper
            F.db.crateCeiling = total > 0 and total or nil
        end
        Changed()
    end
    Label("Per coin", col2, LIMIT_Y)
    frame.ceilingBox = W.MakeInput(frame, 40, 6, true,
        function() return F.db.crateCeiling and tostring(math.floor(F.db.crateCeiling / 100)) or "" end,
        CeilingCommit, CONTROL_TIPS.ceiling, nil, SILVER_ICON, CeilingCommit)
    Place(frame.ceilingBox, col2 + LABEL_W, LIMIT_Y)
    frame.ceilingCopperBox = W.MakeInput(frame, 26, 2, true,
        function() return F.db.crateCeiling and tostring(F.db.crateCeiling % 100) or "" end,
        CeilingCommit, CONTROL_TIPS.ceiling, nil, COPPER_ICON, CeilingCommit)
    Place(frame.ceilingCopperBox, col2 + LABEL_W + 60, LIMIT_Y)

    frame.budgetBox = Box("Budget", col3, LIMIT_Y, false, 14,
        function() return F.db.crateBudget and PlainMoney(F.db.crateBudget) or "" end,
        function(text)
            local copper = ReadMoney(text)
            if copper ~= false then F.db.crateBudget = copper end
            Changed()
        end, CONTROL_TIPS.budget, GOLD_ICON)

    frame.maxBox = Box("Max crates", col1, FILTER_Y, true, 4,
        function() return F.db.crateMax and F.db.crateMax > 0 and tostring(F.db.crateMax) or "" end,
        function(text)
            local number = tonumber(text)
            F.db.crateMax = (number and number >= 1 and number <= F.Crates.PLAN_CAP) and math.floor(number) or nil
            Changed()
        end, CONTROL_TIPS.max)
    for _, control in ipairs({ frame.stopCheck, frame.maxBox, frame.ceilingBox, frame.ceilingCopperBox, frame.budgetBox }) do frame.controls[#frame.controls + 1] = control end
end

local function Build()
    frame = CreateFrame("Frame", "DeffarCraftsmansWritCratesFrame", UIParent)
    frame:SetSize(S.BASE_WIDTH, 360)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:Hide()
    W.Box(frame, { 0, 0, 0, 0.92 }, { 0.20, 0.20, 0.20 })
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "DeffarCraftsmansWritCratesFrame" end
    frame:SetScript("OnShow", function() U.Refresh() end)
    F.UI.Track("crates", frame)
    frame.measure = W.Text(frame, nil, TEXT)   -- never shown: only used to measure text widths
    frame.measure:Hide()

    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", 34, 0)
    handle:SetPoint("TOPRIGHT", -(W.MODE_X + 2 * W.MODE_W + 4), 0)   -- (not over the Writs / Crates tabs, the gear and the X)
    handle:SetHeight(HANDLE_H)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
        F.Pointer.Pause(F.CrateFill.button)
        frame:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local left, top = frame:GetLeft(), frame:GetTop()
        if F.db and F.Number(left) and F.Number(top) then F.db.crateLeft, F.db.crateTop = left, top end
        U.Place()
        F.Pointer.Resume(F.CrateFill.button)
    end)
    local title = W.Text(frame, "GameFontNormal", GOLD)
    title:SetPoint("TOPLEFT", 36, -10)
    title:SetText("Waylaid Crates")
    -- the Crates Luck window: [L] at the top left, where the Writs window's is; this window hides and the luck window takes its place (CrateLuckUI.lua)
    frame.luckTop = W.MakeButton(frame, "[L]", 22, 18)
    frame.luckTop:SetPoint("TOPLEFT", 8, -6)
    frame.luckTop:SetScript("OnClick", function() F.CrateLuckUI.OpenFrom(frame) end)
    frame.luckTop:HookScript("OnEnter", function(self) W.ShowTip(self, TIPS.luck) end)
    frame.luckTop:HookScript("OnLeave", HideTip)
    local close = W.MakeButton(frame, "X", 22, 18)
    W.CloseStyle(close)
    frame.close = close
    close:SetPoint("TOPRIGHT", -8, -6)
    close:SetScript("OnClick", function() frame:Hide() end)
    frame.modeTabs = W.ModeTabs(frame, "crates", function() U.Back() end, TIPS.writs)
    if F.Guide then F.Guide.Attach(frame, W.MakeButton, W.ShowTip, W.GUIDE_X) end   -- (the "?", left of the gear)
    if F.Settings then F.Settings.Attach(frame, W.MakeButton, W.ShowTip, W.GEAR_X) end   -- (the gear, left of the X as Profession Profit's)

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
        local tab = W.MakeTab(frame, name, RANK_TAB_W, TAB_H, function()
            state.rank, state.bags, state.page = rank, false, 1
            U.Refresh()
        end)
        if previous then tab:SetPoint("LEFT", previous, "RIGHT", 0, 0) else tab:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -TAB_Y) end
        tab.rank = rank
        frame.tabs[#frame.tabs + 1] = tab
        previous = tab
    end
    -- the In bags tab at the right end of the strip, where the Writs window's is (UI.lua): the crates carried
    local bagsTab = W.MakeTab(frame, "Held", TAB_W, TAB_H, function()
        state.bags, state.page = true, 1
        U.Refresh()
    end)
    bagsTab:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -TAB_Y)
    bagsTab:HookScript("OnEnter", function(self) W.ShowTip(self, TIPS.held) end)
    bagsTab:HookScript("OnLeave", HideTip)
    bagsTab.accent = W.BAGS_TAB   -- (teal: another kind of tab than the ranks)
    W.PaintTab(bagsTab)
    frame.bagsTab = bagsTab

    local search = CreateFrame("EditBox", nil, frame)
    search:SetSize(170, 18)
    search:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -SIDE, -(FILTER_Y))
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
        heading:SetScript("OnClick", function() if SORTABLE[key] then SortBy(key) end end)
        frame.heads[key] = heading
    end
    Heading("name", "LEFT")
    frame.heads.name:SetPoint("TOPLEFT", frame, "TOPLEFT", NAME_X, -HEAD_Y)
    for _, col in ipairs(COLS) do Heading(col.key, col.left and "LEFT" or "RIGHT") end
    frame.heads.coins:HookScript("OnEnter", function(self) W.ShowTip(self, TIPS.coins) end)
    frame.heads.coins:HookScript("OnLeave", HideTip)
    frame.heads.per:HookScript("OnEnter", function(self) W.ShowTip(self, TIPS.per) end)
    frame.heads.per:HookScript("OnLeave", HideTip)
    frame.heads.buy:HookScript("OnEnter", function(self) W.ShowTip(self, TIPS.buy) end)
    frame.heads.buy:HookScript("OnLeave", HideTip)
    local rule = frame:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(HEAD_Y - 6))
    rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -(HEAD_Y - 6))
    rule:SetHeight(1)
    W.Color(rule, W.DIVIDER)

    for index = 1, PAGE do rows[index] = MakeRow(index) end
    frame.detail = MakeDetail()

    frame.empty = W.Text(frame, nil, GREY, "CENTER")
    frame.empty:SetPoint("TOP", frame, "TOP", 0, -(ROWS_Y + 40))
    frame.empty:SetWordWrap(true)
    frame.empty:Hide()

    BuildControls()
    W.BuildReputation(frame)   -- (the Favor counter the Pending Favor line hangs from)
    -- the Held tab's Pending Favor line: under the Merchant's Favor counter, in its two columns (colon under colon, coin under coin; U.PlaceFavor keeps
    -- the colon clear of either number); the hover lists the sealed crates and what each gives
    local function Big(text)   -- (the size of the Favor counter: one and a half times a normal line)
        local face, size, flags = text:GetFont()
        if F.String(face) and F.Number(size) then text:SetFont(face, size * 1.5, flags) end
    end
    local down = -(LIMIT_Y + 9 - (W.REP_BAR_Y + W.FAVOR_H / 2))
    frame.pendingLabel = W.Text(frame, nil, GREY, "RIGHT")
    frame.pendingLabel:SetPoint("RIGHT", frame.favorLabel, "RIGHT", 0, down)
    frame.pendingLabel:SetText("Pending Favor:")
    Big(frame.pendingLabel)
    frame.pendingLabel:Hide()
    frame.pendingText = W.Text(frame, nil, TEXT, "RIGHT")
    frame.pendingText:SetPoint("RIGHT", frame.favorText, "RIGHT", 0, down)
    Big(frame.pendingText)
    frame.pendingText:Hide()
    frame.pendingHit = CreateFrame("Frame", nil, frame)
    frame.pendingHit:SetPoint("TOPLEFT", frame.pendingLabel, "TOPLEFT")
    frame.pendingHit:SetPoint("BOTTOMRIGHT", frame.pendingText, "BOTTOMRIGHT")
    frame.pendingHit:EnableMouse(true)
    frame.pendingHit:Hide()
    frame.pendingHit:SetScript("OnEnter", function(self)
        if type(GameTooltip) ~= "table" or not F.TipOwner(self, "ANCHOR_LEFT") then return end
        GameTooltip:ClearLines()
        S.Title(GameTooltip, "Pending Favor")
        for _, entry in ipairs(frame.pendingList or {}) do
            S.Line(GameTooltip, S.ItemQty(entry.id, F.ItemName(entry.id), entry.count), S.Count(entry.count * entry.favor))
        end
        if #(frame.pendingList or {}) == 0 then GameTooltip:AddLine(S.Grey("No sealed crate held"), 1, 1, 1) end
        if #(frame.unfilledList or {}) > 0 then
            GameTooltip:AddLine(S.Grey("(not filled yet)"), 1, 1, 1)
            for _, entry in ipairs(frame.unfilledList) do
                S.Line(GameTooltip, S.ItemQty(entry.id, F.ItemName(entry.id), entry.count), S.Grey("(" .. (entry.count * entry.favor) .. ")"))
            end
        end
        GameTooltip:Show()
    end)
    frame.pendingHit:SetScript("OnLeave", HideTip)
    frame.divider = frame:CreateTexture(nil, "BORDER")
    frame.divider:SetHeight(1)
    W.Color(frame.divider, W.DIVIDER)
    frame.prev = W.MakeButton(frame, "<", 28, 18)
    frame.next = W.MakeButton(frame, ">", 28, 18)
    frame.pageText = W.Text(frame, nil, GREY)
    frame.refreshButton = W.MakeButton(frame, "Refresh", 64, 18)
    frame.refreshButton:SetScript("OnClick", function() state.page = 1; U.Refresh() end)
    local function Turn(delta)
        local target = state.page + delta
        local last = math.max(1, math.ceil(#list / PAGE))
        if target >= 1 and target <= last then state.page = target; U.Refresh() end
    end
    frame.prev:SetScript("OnClick", function() Turn(-1) end)
    frame.next:SetScript("OnClick", function() Turn(1) end)
    frame:SetScript("OnMouseWheel", function(_, delta) Turn(delta > 0 and -1 or 1) end)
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

-- The main window's Crates tab: that window hides and this one opens with its top left exactly where the main window's was. Not saved.
function U.OpenFrom(main)
    local left = main and main:GetLeft()
    local top = main and main:GetTop()
    if main then main:Hide() end
    U.Show()
    if F.Number(left) and F.Number(top) then
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
    if F.CrateFill.button then F.Pointer.Sync(F.CrateFill.button) end
end

-- The Crates Luck window's back arrow: this window opens with its top left at the given screen point (where that window was). Not saved.
function U.ShowAt(left, top)
    U.Show()
    if F.Number(left) and F.Number(top) then
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
    if F.CrateFill.button then F.Pointer.Sync(F.CrateFill.button) end
end

-- The Writs tab: this window closes and the main window opens with its top left where this one's was.
function U.Back()
    local left = frame and frame:GetLeft()
    local top = frame and frame:GetTop()
    if frame then frame:Hide() end
    HideTip()
    F.UI.ShowAt(left, top)
end
