-- Deffar Craftsman's Writ: the Totals panel. The >> button outside the Writs window's right edge (at the height of the X) opens it at that edge: what
-- it costs to buy every writ the list shows (the writ documents and their goods), what the Coin Pouches are expected to give back, the result, and the
-- reputation the hand-ins give with how much is left to Exalted after. Plain sums over the list `UI.lua` builds (`F.UI.data.list`).
local _, F = ...
local T = {}
F.TotalsUI = T

local WIDTH = 300
local LABEL_X, ROW_Y, ROW_PITCH = 14, 66, 20

-- The points each standing spans: Neutral, Friendly, Honored, Revered (the reaction numbers 4 to 7). What is left to Exalted from a standing is the rest of
-- it and every standing after it.
T.BANDS = { [4] = 3000, [5] = 6000, [6] = 12000, [7] = 21000 }

-- The points still to earn for Exalted after `gain` more, or nil when the standing is not known. `read` is Reputation.Read(): { reaction, current, max }.
-- 0 when Exalted is reached.
function T.Remaining(read, gain)
    if not (read and F.Number(read.current) and F.Number(read.max)) then return nil end
    local left
    if F.Integer(read.reaction, 4, 7) then
        left = read.max - read.current
        for reaction = read.reaction + 1, 7 do left = left + T.BANDS[reaction] end
    elseif F.Integer(read.reaction, 8, 8) then
        left = 0
    else
        return nil
    end
    return math.max(0, left - (gain or 0))
end

-- The sums for a list of rows ({ writ, ev, done } as UI.BuildRows makes them): every writ the filters show, the handed-in ones too when Show says so (the
-- panel follows the filters: Show, Rank, Zone, the continent tab and the rest); one with no price is counted for its reputation but not for the money.
-- `averages` = Luck.PouchAverages() ({ [rank] = { average } }).
-- The pouch gold is worked three ways: worst luck (the least one pouch ever gave, per writ of its rank), average luck (the average) and max luck (the most);
-- (`Calc.POUCH_RANGE`: 70s to 1g, 1.75g to 2.5g, 4g to 6g by rank). The average is the opened pouches' own, or the middle of the range before any was opened.
-- Returns { shown, counted, handedIn (how many of them), unpriced, noPouch, estimated (writs whose average is the middle of the range), doc, goods, total, rep,
--   worst / avg / best = { back, result (cost: total - back) }, back and result = the average's }.
function T.Compute(list, averages)
    local sum = { shown = #list, counted = 0, handedIn = 0, unpriced = 0, noPouch = 0, estimated = 0, doc = 0, goods = 0, total = 0, back = 0, result = 0, rep = 0,
        worst = { back = 0 }, avg = { back = 0 }, best = { back = 0 } }
    averages = averages or {}
    for _, d in ipairs(list) do
        if d.done then sum.handedIn = sum.handedIn + 1 end
        sum.counted = sum.counted + 1
        sum.rep = sum.rep + (d.ev.gain or d.writ.rep or 0)
        if d.ev.total then
            sum.doc = sum.doc + (d.ev.doc or 0)
            sum.goods = sum.goods + (d.ev.goodsTotal or 0)
            sum.total = sum.total + d.ev.total
            local pouch = averages[F.Calc.RankOf(d.writ.rep)]
            if pouch then
                sum.avg.back = sum.avg.back + pouch.average
                sum.worst.back = sum.worst.back + (pouch.low or pouch.average)
                sum.best.back = sum.best.back + (pouch.high or pouch.average)
                if pouch.estimate then sum.estimated = sum.estimated + 1 end
            else
                sum.noPouch = sum.noPouch + 1
            end
        else
            sum.unpriced = sum.unpriced + 1
        end
    end
    for _, scenario in ipairs({ sum.worst, sum.avg, sum.best }) do scenario.result = sum.total - scenario.back end
    sum.back, sum.result = sum.avg.back, sum.avg.result
    return sum
end

local win, rows = nil, {}
T.rows = rows

local TIPS = {
    toggle = { "Totals", { "Shows", "what all writs shown cost" }, { hint = "Click: Open / Close" } },
}
T.TIPS = TIPS

-- The rows of the panel, top to bottom: { key, label, divider (a rule above it) }.
local LAYOUT = {
    { "writs",  "Writ documents" },
    { "goods",  "Items" },
    { "total",  "Total to buy" },
    { "head",   "", true },
    { "worst",  "Worst luck" },
    { "avg",    "Avg luck" },
    { "best",   "Max luck" },
    { "rep",    "Reputation", true },
    { "left",   "Left to Exalted" },
}

local function Hover(owner, spec)
    owner:EnableMouse(true)
    owner:SetScript("OnEnter", function(self) if F.UI.W.ShowTip then F.UI.W.ShowTip(self, spec(self)) end end)
    owner:SetScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
end

-- What each figure says when the pointer rests on it (short: the formula, not sentences).
local function Spec(key)
    local sum = T.sum
    if not sum then return nil end
    if key == "worst" or key == "avg" or key == "best" then
        local titles = { worst = "Worst luck", avg = "Average luck", best = "Max luck" }
        local per = { worst = "the least one pouch gave", avg = "the average pouch", best = "the most one pouch gave" }
        local scenario = sum[key]
        local spec = { titles[key], { "Pouches", per[key] }, { "Total", F.Money(sum.total) }, { "Pouches back", "-" .. F.Money(scenario.back) },
            { "Result", F.UI.NetText(scenario.result, true) } }
        if sum.noPouch > 0 then spec[#spec + 1] = { "No data", F.Style.Plural(sum.noPouch, "writ", "writs") } end
        if key == "avg" and sum.estimated > 0 then spec[#spec + 1] = { "Estimate", "no pouch opened yet for " .. F.Style.Plural(sum.estimated, "writ", "writs") } end
        return spec
    elseif key == "left" then
        local read = F.Reputation.Read()
        local spec = { "Left to Exalted", { "Now", T.Remaining(read, 0) and tostring(T.Remaining(read, 0)) or "?" }, { "These writs", "+" .. sum.rep } }
        return spec
    end
    return nil
end

local function Row(index, key, label, divider)
    local W = F.UI.W
    local y = ROW_Y + (index - 1) * ROW_PITCH + (divider and 6 or 0)
    local row = { key = key }
    row.label = W.Text(win, nil, W.GREY)
    row.label:SetPoint("TOPLEFT", win, "TOPLEFT", LABEL_X, -y)
    row.label:SetText(label)
    row.value = W.Text(win, nil, W.TEXT, "RIGHT")
    row.value:SetPoint("TOPRIGHT", win, "TOPRIGHT", -LABEL_X, -y)
    row.value:SetWidth(96)
    row.extra = W.Text(win, nil, W.TEXT, "RIGHT")   -- (the luck rows: the pouch gold, left of the result)
    row.extra:SetPoint("TOPRIGHT", win, "TOPRIGHT", -(LABEL_X + 96), -y)
    row.extra:SetWidth(90)
    if divider then
        row.rule = win:CreateTexture(nil, "BORDER")
        row.rule:SetPoint("TOPLEFT", win, "TOPLEFT", LABEL_X, -(y - 4))
        row.rule:SetPoint("TOPRIGHT", win, "TOPRIGHT", -LABEL_X, -(y - 4))
        row.rule:SetHeight(1)
        W.Color(row.rule, { 0.30, 0.30, 0.30 })
    end
    row.hit = CreateFrame("Frame", nil, win)
    row.hit:SetPoint("TOPLEFT", win, "TOPLEFT", LABEL_X, -y)
    row.hit:SetSize(WIDTH - 2 * LABEL_X, ROW_PITCH - 2)
    Hover(row.hit, function() return Spec(key) end)
    rows[key] = row
    return row
end

-- Fills the panel from the window's list.
function T.Update()
    if not win then return end
    local W = F.UI.W
    local S = F.Style
    local list = F.UI.data and F.UI.data.list or {}
    local sum = T.Compute(list, F.Luck.PouchAverages())
    T.sum = sum
    W.SetText(win.intro, S.Plural(sum.counted, "writ", "writs") .. (sum.handedIn > 0 and (", " .. sum.handedIn .. " done") or ""), W.GREY)
    rows.writs.value:SetText(sum.unpriced == sum.counted and sum.counted > 0 and S.Grey("-") or F.Money(sum.doc))
    rows.goods.value:SetText(sum.unpriced == sum.counted and sum.counted > 0 and S.Grey("-") or F.Money(sum.goods))
    rows.total.value:SetText(sum.unpriced == sum.counted and sum.counted > 0 and S.Grey("-") or F.Money(sum.total))
    rows.head.extra:SetText(S.Grey("Pouches"))
    rows.head.value:SetText(S.Grey("Cost"))
    local none = sum.unpriced == sum.counted and sum.counted > 0
    for _, key in ipairs({ "worst", "avg", "best" }) do
        local scenario = sum[key]
        rows[key].extra:SetText(scenario.back > 0 and ("+" .. F.Money(scenario.back)) or S.Grey("-"))
        rows[key].value:SetText(none and S.Grey("-") or F.UI.NetText(scenario.result, true))
    end
    rows.rep.value:SetText("+" .. sum.rep)
    local left = T.Remaining(F.Reputation.Read(), sum.rep)
    if left == nil then rows.left.value:SetText(S.Grey("?"))
    elseif left == 0 then rows.left.value:SetText(S.Paint(S.GREEN, "Exalted"))
    else rows.left.value:SetText(tostring(left)) end
    local notes = {}
    if sum.unpriced > 0 then notes[#notes + 1] = S.Plural(sum.unpriced, "writ has", "writs have") .. " no price" end
    if sum.noPouch > 0 then notes[#notes + 1] = S.Plural(sum.noPouch, "writ has", "writs have") .. " no pouch data" end
    if sum.estimated > 0 then notes[#notes + 1] = "average luck is an estimate until pouches are opened" end
    W.SetText(win.note, table.concat(notes, ", "), W.GREY)
end

local function Build()
    local W = F.UI and F.UI.W
    local main = F.UI and F.UI.Frame and F.UI.Frame()
    if not (W and main) or type(CreateFrame) ~= "function" then return nil end
    win = CreateFrame("Frame", "DeffarCraftsmansWritTotalsFrame", main)
    win:Hide()
    local height = ROW_Y + #LAYOUT * ROW_PITCH + 12 + 36
    win:SetSize(WIDTH, height)
    win:SetPoint("TOPLEFT", main, "TOPRIGHT", 0, 0)
    win:EnableMouse(true)
    win.bg = W.Box(win, F.Style.Background().window, { 0.20, 0.20, 0.20 })
    win.title = W.Text(win, "GameFontNormalLarge", W.GOLD)
    win.title:SetPoint("TOPLEFT", win, "TOPLEFT", 36, -14)   -- (right of the back button)
    win.title:SetText("Totals")
    win.close = W.MakeButton(win, "X", 22, 18)
    W.CloseStyle(win.close)
    win.close:SetPoint("TOPRIGHT", -8, -6)
    win.close:SetScript("OnClick", function() T.Close() end)
    -- the button that closes the panel is where the one that opened it was: the panel's top left, at the height of the X
    win.back = W.MakeButton(win, "<<", 26, 18)
    win.back:SetPoint("TOPLEFT", win, "TOPLEFT", 0, -6)
    win.back:SetScript("OnClick", function() T.Close() end)
    win.back:HookScript("OnEnter", function(self) F.UI.W.ShowTip(self, { "Totals", { hint = "Click: Close" } }) end)
    win.back:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    win.intro = W.Text(win, nil, W.GREY)
    win.intro:SetPoint("TOPLEFT", win, "TOPLEFT", LABEL_X, -40)
    for index, entry in ipairs(LAYOUT) do Row(index, entry[1], entry[2], entry[3]) end
    win.note = W.Text(win, nil, W.GREY)
    win.note:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", LABEL_X, 12)
    win.note:SetWidth(WIDTH - 2 * LABEL_X)
    if F.Has(win.note, "SetWordWrap") then win.note:SetWordWrap(true) end
    win:SetScript("OnShow", function() T.Update() end)
    return win
end

function T.IsShown() return win ~= nil and win:IsShown() end
function T.Frame() return win end   -- (tests)

local function Paint()
    local main = F.UI and F.UI.Frame and F.UI.Frame()
    if not (main and main.totalsButton) then return end
    -- one button at a time at the same place: ">>" outside the window while the panel is closed, "<<" inside the panel's top left while it is open
    main.totalsButton:SetShown(not T.IsShown())
    if win then win.back:SetShown(T.IsShown()) end
end

function T.Open()
    if not win and not Build() then return end
    win:Show()
    T.Update()
    Paint()
end

function T.Close()
    if win then win:Hide() end
    Paint()
end

function T.Toggle()
    if T.IsShown() then T.Close() else T.Open() end
end

-- Called after the window's list was rebuilt: an open panel follows it.
function T.Refresh()
    if T.IsShown() then T.Update() end
end
