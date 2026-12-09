-- Deffar Craftsman's Writ: the Missing items window. A writ whose document is carried but whose goods are not in the bags or the mailbox is left out of
-- the route (Route.lua, Ro.Candidates); this window lists what is lacking, a Buy button for each item and one for all of them. It comes up when a
-- route is started with something missing, and the Route window's Missing button opens it. The buying is a search at the auction house
-- (Shopping.lua): this addon never confirms a purchase.
local _, F = ...
local M = {}
F.MissingUI = M

local WIDTH, VIEW_W, VIEW_H = 420, 396, 192
local ROW_H, ICON_SIZE = 24, 18
local NAME_X, NAME_W, QTY_W, COST_W, BUY_W = 28, 190, 34, 56, 50
local THUMB_W = 3
local win, rows = nil, {}
M.rows = rows
M.list = {}   -- what the window shows: { { id, name, qty, writs = { "name", ... } } }

-- The items lacking, one entry per item (two writs that both lack the same good add up), by name. `missing` is Route.Candidates' `missing`.
function M.Aggregate(missing)
    local byId, list = {}, {}
    for _, entry in ipairs(missing or {}) do
        local writ = entry.writ
        local main = #(writ.goods or {}) > 0 and F.Calc.Main(writ) or nil
        local writName = main and F.ItemName(main.id, main.name) or F.ItemName(writ.doc, writ.docName)
        for _, item in ipairs(entry.items) do
            local row = byId[item.id]
            if not row then
                local name = item.id
                for _, good in ipairs(entry.writ.goods or {}) do if good.id == item.id then name = good.name end end
                row = { id = item.id, fallback = name, qty = 0, writs = {} }
                byId[item.id] = row
                list[#list + 1] = row
            end
            row.qty = row.qty + item.qty
            row.writs[#row.writs + 1] = writName
        end
    end
    for _, row in ipairs(list) do row.name = F.ItemName(row.id, row.fallback) end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return list
end

-- How many different items are lacking (the number on the Route window's button).
function M.Count(missing)
    return #M.Aggregate(missing)
end

-- The search a Buy press starts: Shopping.Search takes an entry with `terms` (the items and how many), a `listName` and a `key`.
local function Entry(items, name)
    local terms = {}
    for _, item in ipairs(items) do terms[#terms + 1] = { id = item.id, name = item.name, need = item.qty } end
    return { terms = terms, listName = name, key = "missing:" .. name }
end

function M.Buy(item)
    F.Shopping.Search(Entry({ item }, item.name))
end

function M.BuyAll()
    if #M.list == 0 then return end
    F.Shopping.Search(Entry(M.list, "Missing items"))
end

local function ShowBuyTip(button, items)
    if type(GameTooltip) ~= "table" or not F.TipOwner(button, "ANCHOR_RIGHT") then return end
    local S = F.Style
    GameTooltip:ClearLines()
    S.Title(GameTooltip, F.Prices.Addon() == "tsm" and "Search with TSM" or "Search with Auctionator")
    for _, item in ipairs(items) do GameTooltip:AddLine(S.ItemQty(item.id, item.name, item.qty), 1, 1, 1) end
    local cannot = F.Prices.CannotShop()
    if cannot and not F.Shopping.Available() then S.Reason(GameTooltip, cannot) end
    S.Hint(GameTooltip, "Click: Search the auction house")
    GameTooltip:Show()
end

local function HideTip() if type(GameTooltip) == "table" then GameTooltip:Hide() end end

-- Moves the list: `offset` is how far the rows have been pushed up (pixels), kept between 0 and the end.
function M.SetScroll(offset)
    if not win then return end
    local most = math.max(0, #M.list * ROW_H - VIEW_H)
    offset = math.max(0, math.min(most, offset))
    win.offset = offset
    win.content:ClearAllPoints()
    win.content:SetPoint("TOPLEFT", win.view, "TOPLEFT", 0, offset)
    local thumb = win.thumb
    if most > 0 then
        local height = math.max(16, VIEW_H * VIEW_H / (#M.list * ROW_H))
        thumb:SetHeight(height)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", win.view, "TOPRIGHT", 0, -(offset / most) * (VIEW_H - height))
        thumb:Show()
    else
        thumb:Hide()
    end
end

local function Row(index)
    local row = rows[index]
    if row then return row end
    local W = F.UI.W
    row = CreateFrame("Frame", nil, win.content)
    row:SetSize(VIEW_W - THUMB_W - 3, ROW_H)
    row:SetPoint("TOPLEFT", win.content, "TOPLEFT", 0, -(index - 1) * ROW_H)
    row.fill = row:CreateTexture(nil, "BACKGROUND")
    row.fill:SetAllPoints()
    W.Color(row.fill, index % 2 == 0 and W.ROWALT or W.ROW)
    row.alt = index % 2 == 0
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.name = W.Text(row, nil, W.TEXT)
    row.name:SetPoint("LEFT", row, "LEFT", NAME_X, 0)
    row.name:SetWidth(NAME_W)
    if F.Has(row.name, "SetWordWrap") then row.name:SetWordWrap(false) end
    row.qty = W.Text(row, nil, W.TEXT, "RIGHT")
    row.qty:SetPoint("LEFT", row, "LEFT", NAME_X + NAME_W + 4, 0)
    row.qty:SetWidth(QTY_W)
    row.cost = W.Text(row, nil, W.GREY, "RIGHT")
    row.cost:SetPoint("LEFT", row, "LEFT", NAME_X + NAME_W + 4 + QTY_W + 4, 0)
    row.cost:SetWidth(COST_W)
    row.buy = W.MakeButton(row, "Buy", BUY_W, ROW_H - 6)
    row.buy.accent = W.GOLD
    row.buy:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.buy:SetScript("OnClick", function() if row.item then M.Buy(row.item) end end)
    row.buy:HookScript("OnEnter", function(self) if row.item then ShowBuyTip(self, { row.item }) end end)
    row.buy:HookScript("OnLeave", HideTip)
    -- the item's own tooltip over the icon and the name, and the writs that ask for it
    local hit = CreateFrame("Frame", nil, row)
    hit:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    hit:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", NAME_X + NAME_W, 0)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self)
        local item = row.item
        if not (item and F.Integer(item.id, 1, 2147483647) and type(GameTooltip) == "table") then return end
        if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
        GameTooltip:ClearLines()
        if F.Has(GameTooltip, "SetItemByID") then GameTooltip:SetItemByID(item.id) else GameTooltip:SetHyperlink("item:" .. item.id) end
        for _, name in ipairs(item.writs) do F.Style.Line(GameTooltip, "For", name) end
        GameTooltip:Show()
    end)
    hit:SetScript("OnLeave", HideTip)
    rows[index] = row
    return row
end

-- The window's rows, its text and its buttons, from what is lacking now.
function M.Update()
    if not win then return end
    local W = F.UI.W
    local missing = F.RouteUI.Missing()
    M.list = M.Aggregate(missing)
    for index, item in ipairs(M.list) do
        local row = Row(index)
        local meta = F.ItemMeta(item.id)
        row.item = item
        row.icon:SetTexture(meta.icon or W.UNKNOWN_ICON)
        row.name:SetText(item.name)
        row.qty:SetText("x" .. item.qty)
        local unit = F.Prices.Price(item.id)
        row.cost:SetText(F.Number(unit) and F.Money(unit * item.qty) or F.Style.Grey("-"))
        row:Show()
    end
    for index = #M.list + 1, #rows do rows[index].item = nil; rows[index]:Hide() end
    win.content:SetSize(VIEW_W - THUMB_W - 3, math.max(ROW_H, #M.list * ROW_H))
    if #M.list == 0 then
        W.SetText(win.intro, "Nothing is missing: every writ you carry has its goods.", W.GREY)
    else
        W.SetText(win.intro, F.Style.Plural(#missing, "writ is", "writs are") .. " left out of the route: the goods are not in your bags or the mailbox.", W.GREY)
    end
    win.buyAll:SetShown(#M.list > 0)
    M.SetScroll(win.offset or 0)
end

local function Build()
    local W = F.UI and F.UI.W
    if not W or type(CreateFrame) ~= "function" then return nil end
    win = CreateFrame("Frame", "DeffarCraftsmansWritMissingFrame", UIParent)
    win:Hide()
    win:SetSize(WIDTH, 30 + 30 + VIEW_H + 14 + 22 + 16)
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    win:SetFrameStrata("FULLSCREEN_DIALOG")
    win:SetToplevel(true)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:EnableMouseWheel(true)
    win.bg = W.Box(win, F.Style.Background().window, { 0.20, 0.20, 0.20 })
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "DeffarCraftsmansWritMissingFrame" end
    local handle = CreateFrame("Frame", nil, win)
    handle:SetPoint("TOPLEFT", 0, 0)
    handle:SetPoint("TOPRIGHT", -34, 0)
    handle:SetHeight(30)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() win:StartMoving() end)
    handle:SetScript("OnDragStop", function() win:StopMovingOrSizing() end)
    win.title = W.Text(win, "GameFontNormalLarge", W.GOLD)
    win.title:SetPoint("TOPLEFT", win, "TOPLEFT", 16, -14)
    win.title:SetText("Missing items")
    win.close = W.MakeButton(win, "X", 22, 18)
    W.CloseStyle(win.close)
    win.close:SetPoint("TOPRIGHT", -8, -6)
    win.close:SetScript("OnClick", function() win:Hide() end)
    win.intro = W.Text(win, nil, W.GREY)
    win.intro:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -40)
    win.intro:SetWidth(WIDTH - 28)
    if F.Has(win.intro, "SetWordWrap") then win.intro:SetWordWrap(false) end
    -- the list: a clipped view over a taller column of rows, moved by the wheel (a thin bar on the right shows where it is)
    win.view = CreateFrame("Frame", nil, win)
    win.view:SetSize(VIEW_W, VIEW_H)
    win.view:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -60)
    win.view:SetClipsChildren(true)
    win.view:EnableMouseWheel(true)
    win.content = CreateFrame("Frame", nil, win.view)
    win.content:SetSize(VIEW_W - THUMB_W - 3, VIEW_H)
    win.content:SetPoint("TOPLEFT", win.view, "TOPLEFT", 0, 0)
    win.thumb = win.view:CreateTexture(nil, "OVERLAY")
    win.thumb:SetSize(THUMB_W, 16)
    W.Color(win.thumb, W.GOLD)
    win.thumb:Hide()
    win.offset = 0
    local function Wheel(_, delta) M.SetScroll((win.offset or 0) - delta * ROW_H * 2) end
    win:SetScript("OnMouseWheel", Wheel)
    win.view:SetScript("OnMouseWheel", Wheel)
    win.buyAll = W.MakeButton(win, "Buy all", 80, 22)
    win.buyAll.accent = W.GOLD
    win.buyAll:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 14, 14)
    win.buyAll:SetScript("OnClick", function() M.BuyAll() end)
    win.buyAll:HookScript("OnEnter", function(self) ShowBuyTip(self, M.list) end)
    win.buyAll:HookScript("OnLeave", HideTip)
    win.okay = W.MakeButton(win, "Close", 90, 22)
    win.okay:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -14, 14)
    win.okay:SetScript("OnClick", function() win:Hide() end)
    win:SetScript("OnShow", function() M.Update() end)
    return win
end

-- Opens the window with what is lacking now.
function M.Show()
    if not win and not Build() then return end
    win:Show()
    M.Update()
end

function M.Hide() if win then win:Hide() end end
function M.IsShown() return win ~= nil and win:IsShown() end
function M.Frame() return win end   -- (tests)

-- Called when the bags or the mailbox may have changed: a window that is open follows (an item bought leaves the list).
function M.Refresh()
    if M.IsShown() then M.Update() end
end
