-- Deffar Craftsman's Writ: the mailbox helper. A pick list beside the mail window (the writs to take for the free bag slots, richest first, one continent,
-- zone by zone: Core\MailPlan.lua) and a coloured border with the writ's number on every mail of the plan on the page shown. The mail list itself
-- stays as the game sorts it, so the list says on which page each pick is and the button opens the next page that has one. Nothing here is
-- protected: the mail is still taken by the player.
local _, F = ...
local U = {}
F.MailUI = U

local W = F.UI.W
local S = F.Style
local GOLD, TEXT, GREY = W.GOLD, W.TEXT, W.GREY
local WIDTH, LINE_H, LINES = 300, 17, 13
local LIST_Y = 100                                  -- the first list line, from the top
local FOOT_Y = LIST_Y + LINES * LINE_H + 6          -- the divider above the pager
local COOLDOWN = 1.0                            -- seconds the button waits after a take (shown as a countdown), at the least: the game's answer may take longer
local PER_PAGE = 7                                  -- mails the game shows a page (INBOXITEMS_TO_DISPLAY)

local frame
local state = { page = 1, plan = nil, lines = {} }
U.state = state

local TIPS = {
    slots = function()
        local free = F.MailPlan.FreeSlots()
        return { "Slots", { "Fills", "this many bag slots" }, { "Empty", "all the free ones" }, { "Free now", free and tostring(free) or "?" } }
    end,
    select = function()
        if U.Step1Open() then return { "Take", { "Takes", "the plan's items in this mail" }, { hint = "Click: Take them" } } end
        return { "Select", { "Opens", "the first mail of the plan" }, { hint = "Click: Open it" } }
    end,
}

local function PerPage()
    return F.Integer(_G.INBOXITEMS_TO_DISPLAY, 1, 50) and _G.INBOXITEMS_TO_DISPLAY or PER_PAGE
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------

local function Slots()
    local typed = F.db and F.db.mailSlots
    if F.Integer(typed, 1, 500) then return typed end
    return F.MailPlan.FreeSlots() or 0
end

local function Continent()
    local name = F.db and F.db.mailContinent
    for _, known in ipairs(F.Calc.CONTINENTS) do if known == name then return name end end
    return F.Calc.CONTINENTS[1]
end

-- How many of an item the bags hold, counting what was just taken from the mailbox and has not shown up in the bags yet: the mailbox list changes at once
-- but the bags a moment later, and for that moment the item would be in neither (a writ whose document was taken would drop out of the plan, be dashed
-- out and come back). `state.arriving[id]` = { expect (the count the bags will have), time }.
local ARRIVE_WITHIN = 5   -- seconds: a take that never shows up in the bags (they were full) stops counting after this
local function BagsWith(id)
    local own = F.Owned(id)
    local arriving = state.arriving and state.arriving[id]
    if not arriving then return own end
    local now = type(_G.GetTime) == "function" and _G.GetTime() or 0
    if own >= arriving.expect or now - arriving.time > ARRIVE_WITHIN then state.arriving[id] = nil; return own end
    return arriving.expect
end

local function MakePlan()
    if not (F.Mail and F.MailPlan and F.UI and F.UI.MySide) then return nil end
    local side = F.UI.MySide()
    return F.MailPlan.Plan(F.WRITS or {}, {
        -- the writs of the frozen list only once a press has frozen it (the next batch of the route is not offered: the bags would fill), else the route's mailbox step
        continent = Continent(), only = state.snapshot and state.snapshot.only or (F.RouteUI and F.RouteUI.FetchSet and F.RouteUI.FetchSet() or nil),
        items = F.Mail.items or {}, space = Slots(),
        bags = BagsWith, done = function(quest) return F.Reputation.Done(quest) == true end,
        mine = function(writ) return writ.side == nil or writ.side == side end, gain = (F.Reputation.Gainer()),
    })
end

function U.Replan()
    local plan = MakePlan()
    if not plan then return end
    state.plan = plan
    U.Refresh()
    U.Highlight()
end

local replanning
function U.RefreshSoon()
    if replanning or not (frame and frame:IsShown()) then return end
    replanning = true
    local function Run() replanning = false; U.Replan() end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(0.3, Run) else Run() end
end

---------------------------------------------------------------------------
-- The marks on the mail rows
---------------------------------------------------------------------------

local function Mark(button)
    if button.dcwMark then return button.dcwMark end
    local mark = CreateFrame("Frame", nil, button)
    mark:SetAllPoints(button)
    mark.edges = {}
    for _, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", 2, nil }, { "BOTTOMLEFT", "BOTTOMRIGHT", 2, nil }, { "TOPLEFT", "BOTTOMLEFT", nil, 2 }, { "TOPRIGHT", "BOTTOMRIGHT", nil, 2 } }) do
        local edge = mark:CreateTexture(nil, "OVERLAY")
        edge:SetPoint(spec[1], mark, spec[1], 0, 0)
        edge:SetPoint(spec[2], mark, spec[2], 0, 0)
        if spec[3] then edge:SetHeight(spec[3]) else edge:SetWidth(spec[4]) end
        mark.edges[#mark.edges + 1] = edge
    end
    mark.number = mark:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    mark.number:SetPoint("TOPLEFT", mark, "TOPLEFT", 3, -2)
    mark:Hide()
    button.dcwMark = mark
    return mark
end

-- The number that picks a zone's colour: the zone's place in the route (the same colour as the step line on an item tooltip, RouteUI.lua), else the plan's own.
local function ZoneNumber(zoneName, own)
    return F.RouteUI and F.RouteUI.ZoneIndex and F.RouteUI.ZoneIndex(zoneName) or own
end

-- The number a pick shows: the step it had when the list was frozen (the plan under it is made again after each take and renumbers).
local function StepNumber(pick)
    local frozen = state.snapshot and state.snapshot.n[pick.writ.quest]
    return frozen or pick.n
end

-- Puts the pick's border and number on a button, or takes the mark away (`pick` nil).
local function Paint(button, pick)
    if pick then
        local mark = Mark(button)
        local colour = S.ZoneColour(ZoneNumber(pick.writ.zone, pick.zoneIndex))
        for _, edge in ipairs(mark.edges) do W.Color(edge, colour) end
        mark.number:SetText(tostring(StepNumber(pick)))
        mark.number:SetTextColor(colour[1], colour[2], colour[3])
        mark:Show()
    elseif button.dcwMark then
        button.dcwMark:Hide()
    end
end

-- Marks the mails of the plan on the page the mail window shows now, and the attachments of the opened mail that belong to a pick.
function U.Highlight()
    local plan = state.plan
    for index = 1, PerPage() do
        local button = _G["MailItem" .. index .. "Button"]
        if type(button) == "table" then
            Paint(button, plan and button.IsShown and button:IsShown() and button.index and plan.byMail[button.index] or nil)
        end
    end
    U.UpdateButton()
    local opened = _G.InboxFrame and _G.InboxFrame.openMailID
    local last = F.Integer(_G.ATTACHMENTS_MAX_RECEIVE, 1, 32) and _G.ATTACHMENTS_MAX_RECEIVE or 16
    for slot = 1, last do
        local button = _G["OpenMailAttachmentButton" .. slot]
        if type(button) == "table" then
            -- the number is the step the item is taken at: Take takes every planned item of the open mail at once, so an item of a later writ
            -- in the mail of step 1 shows 1 (and the colour of that step), not its own writ's number
            local own = plan and F.Integer(opened, 1, 100000) and button.IsShown and button:IsShown() and plan.bySlot[opened .. ":" .. slot] or nil
            Paint(button, own and plan.byMail[opened] or nil)
        end
    end
end

---------------------------------------------------------------------------
-- The pick list
---------------------------------------------------------------------------

local function PagesText(pick)
    local pages = F.MailPlan.Pages(pick, PerPage())
    local parts = {}
    for _, page in ipairs(pages) do parts[#parts + 1] = tostring(page) end
    return "p" .. table.concat(parts, ",")
end

-- The pick of the plan made now for a writ (nil: it is no longer in the mailbox, or not in this plan).
local function LivePick(quest)
    for _, pick in ipairs(state.plan and state.plan.picks or {}) do
        if pick.writ.quest == quest then return pick end
    end
    return nil
end

-- The list as it was when the first Take was pressed: the plan under it is made again after every take (the mails move), but the list keeps its steps and a
-- pick whose writ has left the plan is dashed out. { zones = { { name, index, picks = { { writ, n, gain, zoneIndex, pages } } } }, n = { [quest] = n } }.
local function Freeze(plan)
    local snapshot = { zones = {}, n = {}, only = {} }
    for _, zone in ipairs(plan.zones) do
        local copy = { name = zone.name, index = zone.index, picks = {} }
        for _, pick in ipairs(zone.picks) do
            copy.picks[#copy.picks + 1] = { writ = pick.writ, n = pick.n, gain = pick.gain, zoneIndex = pick.zoneIndex, pages = PagesText(pick) }
            snapshot.n[pick.writ.quest] = pick.n
            snapshot.only[pick.writ.quest] = true
        end
        snapshot.zones[#snapshot.zones + 1] = copy
    end
    return snapshot
end

-- A new list is made at the next plan: after the window is shown again, a continent or the slots are changed, or the mailbox is closed.
function U.ResetList()
    state.snapshot = nil
end

-- The lines of the list: a zone heading, then its picks (`done`: the pick is taken).
local function Lines()
    local list = {}
    local source = state.snapshot or state.plan
    if not source then return list end
    for _, zone in ipairs(source.zones) do
        list[#list + 1] = { zone = zone }
        for _, pick in ipairs(zone.picks) do
            list[#list + 1] = { pick = pick, zone = zone, done = state.snapshot ~= nil and LivePick(pick.writ.quest) == nil }
        end
    end
    return list
end

local function ShowPickTip(line)
    local shown = line.data and line.data.pick
    if not shown or type(GameTooltip) ~= "table" then return end
    if not F.TipOwner(line, "ANCHOR_RIGHT") then return end
    local pick = LivePick(shown.writ.quest) or shown   -- (a taken pick has no mail any more)
    GameTooltip:ClearLines()
    S.Title(GameTooltip, pick.writ.docName or "Writ")
    S.Line(GameTooltip, "Hand in", (pick.writ.npc or "?") .. ", " .. (pick.writ.zone or "?"))
    S.Line(GameTooltip, "Reputation", "+" .. pick.gain)
    for _, item in ipairs(pick.items or {}) do
        local first = state.plan and state.plan.byMail[item.mail]
        local with = first and first ~= pick and (", with step " .. first.n) or ""   -- (its mail is taken at an earlier step: Take takes it then)
        S.Line(GameTooltip, "Take", S.ItemQty(item.id, nil, item.count) .. " " .. S.Paint(S.GREYTEXT, "page " .. math.ceil(item.mail / PerPage()) .. with))
    end
    if pick.items then S.Hint(GameTooltip, "Click: Open its mail") end
    GameTooltip:Show()
end

local function MakeLine(parent, index)
    local line = CreateFrame("Button", nil, parent)
    line:SetSize(WIDTH - 2 * W.SIDE, LINE_H)
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", W.SIDE, -(LIST_Y + (index - 1) * LINE_H))
    line.dashes = {}   -- (the dashes through a taken pick, RouteUI.Strike)
    line.n = W.Text(line, nil, TEXT, "RIGHT")
    line.n:SetPoint("LEFT", line, "LEFT", 0, 0)
    line.n:SetWidth(20)
    line.name = W.Text(line, nil, TEXT)
    line.name:SetPoint("LEFT", line, "LEFT", 26, 0)
    line.name:SetWidth(150)
    if F.Has(line.name, "SetWordWrap") then line.name:SetWordWrap(false) end
    line.gain = W.Text(line, nil, S.GREENRGB, "RIGHT")
    line.gain:SetPoint("RIGHT", line, "RIGHT", -52, 0)
    line.pages = W.Text(line, nil, GREY, "RIGHT")
    line.pages:SetPoint("RIGHT", line, "RIGHT", 0, 0)
    line:SetScript("OnEnter", ShowPickTip)
    line:SetScript("OnClick", function(self)
        local pick = self.data and self.data.pick and LivePick(self.data.pick.writ.quest)
        if pick and pick.items[1] then U.OpenMail(pick.items[1].mail) end
    end)
    line:SetScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    return line
end

-- The mails of the plan in its order (writ 1's mails, then writ 2's ...), none twice.
local function Sequence()
    local list, seen = {}, {}
    for _, pick in ipairs(state.plan and state.plan.picks or {}) do
        for _, item in ipairs(pick.items) do
            if not seen[item.mail] then seen[item.mail] = true; list[#list + 1] = item.mail end
        end
    end
    return list
end

-- The first mail of the plan (step 1: the plan is made again when a mail is taken, so the next one becomes the first); nil when nothing is picked.
function U.FirstMail()
    return Sequence()[1]
end

-- Turns the mail window to the page of a mail and opens it (the click the player would make on its row: the game's own handler does the rest).
function U.OpenMail(index)
    local inbox = _G.InboxFrame
    if not (F.Integer(index, 1, 100000) and type(inbox) == "table") then return false end
    local per = PerPage()
    inbox.pageNum = math.ceil(index / per)
    if type(inbox.Update) == "function" then inbox:Update() end
    local button = _G["MailItem" .. ((index - 1) % per + 1) .. "Button"]
    if type(button) == "table" and button.index == index and inbox.openMailID ~= index and type(button.Click) == "function" then button:Click() end
    U.Highlight()
    return true
end

-- Whether the first mail of the plan is the one open now.
function U.Step1Open()
    local first = U.FirstMail()
    return first ~= nil and _G.InboxFrame ~= nil and _G.InboxFrame.openMailID == first
end

-- The slots of a mail whose items are in the plan, with the item each one must still hold.
local function PickedSlots(mail)
    local list = {}
    for key, pick in pairs(state.plan and state.plan.bySlot or {}) do
        local m, slot = key:match("^(%d+):(%d+)$")
        if tonumber(m) == mail then
            for _, item in ipairs(pick.items) do
                if item.mail == mail and item.slot == tonumber(slot) then list[#list + 1] = { slot = item.slot, id = item.id } end
            end
        end
    end
    table.sort(list, function(a, b) return a.slot < b.slot end)
    return list
end

function U.Cancel(reason)
    state.queue, state.request, state.pending, state.settling, state.coolUntil = nil, nil, 0, false, nil
    state.stamp = (state.stamp or 0) + 1
    if reason then F.Print("mail take stopped: " .. reason) end
    U.UpdateButton()
end

-- Takes one attachment; the next waits for a complete inbox read proving that this item's quantity decreased.
function U.Pump()
    local queue = state.queue
    if not queue or state.request then return end
    if not F.Mail.open or not F.Mail.Scan("before take") then U.Cancel("mailbox contents unavailable"); return end
    local entry = table.remove(queue.slots, 1)
    if not entry or type(TakeInboxItem) ~= "function" or type(GetInboxItem) ~= "function" then U.Cancel("attachment unavailable"); return end
    local slot = entry.slot
    local ok, _, id = pcall(GetInboxItem, queue.mail, slot)
    if not (ok and F.Integer(id, 1, 2147483647) and id == entry.id) then
        -- the plan's slot no longer holds it (the list moved): the same item in another slot of this mail, not one a queued take is for
        slot = nil
        local last = F.Integer(_G.ATTACHMENTS_MAX_RECEIVE, 1, 32) and _G.ATTACHMENTS_MAX_RECEIVE or 16
        for other = 1, last do
            local claimed = false
            for _, queued in ipairs(queue.slots) do if queued.slot == other then claimed = true end end
            local read, _, otherId = pcall(GetInboxItem, queue.mail, other)
            if not claimed and read and F.Integer(otherId, 1, 2147483647) and otherId == entry.id then slot = other; break end
        end
        if not slot then U.Cancel("the attachment moved"); return end
    end
    local count
    for _, item in ipairs(F.Mail.items) do
        if item.mail == queue.mail and item.slot == slot and item.id == entry.id then count = item.count; break end
    end
    local bags = F.OwnedKnown(entry.id)
    if not count or bags == nil then U.Cancel("attachment or bag count unavailable"); return end
    local request = { id = entry.id, count = count, total = F.Mail.Count(entry.id), bags = bags, mail = queue.mail, slot = slot }
    state.request, state.pending, state.settling = request, 1, true
    local taken, result = pcall(TakeInboxItem, queue.mail, slot)
    if not taken or result == false then U.Cancel(taken and "the game refused the item" or tostring(result)); return end
    if type(_G.GetTime) == "function" then state.coolUntil = _G.GetTime() + COOLDOWN end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(10, function()
            if state.request ~= request then return end
            if F.Mail.open and F.Mail.Scan("take timeout") then U.OnInboxUpdate() end
            if state.request == request then U.Cancel("item not confirmed; press Take to retry") end
        end)
    end
end

-- A take is on its way, or the list has not caught up with it yet.
function U.Busy()
    return (state.pending or 0) > 0 or state.settling == true
end

-- The list is right again: the plan is made again.
function U.Settle()
    state.settling = false
    U.Replan()
end

-- Whether the button must wait: a take is on its way, the list has not caught up, or the countdown after a take has not run out. The seconds left of that
-- countdown (0 while only the game's answer is awaited), nil when the button is free.
function U.Waiting()
    local now = type(_G.GetTime) == "function" and _G.GetTime() or nil
    local left = (now and state.coolUntil) and math.max(0, state.coolUntil - now) or 0
    if U.Busy() or left > 0 then return left end
    return nil
end

-- An unrelated inbox event is not confirmation: only a complete read with the requested quantity removed advances the queue.
function U.OnInboxUpdate()
    local request = state.request
    if not request or not F.Mail.open or not F.Mail.complete then return end
    if F.Mail.Count(request.id) > request.total - request.count then return end
    local read, _, id, _, count = pcall(GetInboxItem, request.mail, request.slot)
    if not read or not F.Readable(id) or not F.Readable(count) then return end
    if id == request.id and F.Integer(count, 1, 2147483647) and count >= request.count then
        local bags = F.OwnedKnown(request.id)
        if bags == nil or bags < request.bags + request.count then return end
    end
    state.arriving = state.arriving or {}
    local before = state.arriving[request.id]
    state.arriving[request.id] = { expect = math.max(request.bags, before and before.expect or 0) + request.count,
        time = type(_G.GetTime) == "function" and _G.GetTime() or 0 }
    state.request, state.pending = nil, 0
    if state.queue and #state.queue.slots > 0 then U.Pump() else state.queue = nil; U.Settle() end
end

-- After each read of the mailbox: a plan made again (at once when a take is settling, else soon).
function U.OnScan(why)
    if F.Mail.open then state.scanned = true end   -- (a read away from a mailbox, after a purchase or at login, is not this visit's)
    U.Reveal()
    if not U.Busy() then U.RefreshSoon() return end
    if (state.pending or 0) > 0 or why ~= "next frame" then return end
    U.Settle()
end

-- Select opens step 1; with step 1 open it takes the plan's items of that mail (the first at once, the rest as each take goes through).
function U.Select()
    if U.Waiting() then return end   -- (the button shows the countdown: a press now does nothing, so it cannot be spammed)
    local first = U.FirstMail()
    if not first then return end
    if not state.snapshot and state.plan then state.snapshot = Freeze(state.plan) end   -- (the list keeps its steps from the first press)
    if U.Step1Open() then
        local slots = PickedSlots(first)
        if #slots == 0 then return end
        state.queue = { mail = first, slots = slots }
        U.Pump()
    else
        state.queue = nil
        U.OpenMail(first)
    end
    U.UpdateButton()
end

-- The button's label and look: "Take" in green when it can be pressed, "Waiting" in orange while the last take goes through (Select: the same wait, no green).
function U.UpdateButton()
    local button = frame and frame.goButton
    if not button then return end
    local take = U.Step1Open()
    local waiting = U.Waiting()
    state.waitShown = waiting ~= nil
    button.label:SetText(waiting and "Waiting" or (take and "Take" or "Select"))
    local colour = waiting and S.ORANGE or (take and S.GREENRGB or nil)
    button.accent, button.edge = colour, colour
    W.Paint(button)
end

function U.Refresh()
    if not (frame and frame:IsShown()) then return end
    local plan = state.plan
    local list = Lines()
    local pages = math.max(1, math.ceil(#list / LINES))
    state.page = math.max(1, math.min(state.page, pages))
    for index = 1, LINES do
        local line, data = state.lines[index], list[(state.page - 1) * LINES + index]
        line.data = data
        if not data then
            line:Hide()
            F.RouteUI.Strike(line, false, {})
        elseif data.pick then
            local pick = data.pick
            local colour = S.ZoneColour(ZoneNumber(pick.writ.zone, pick.zoneIndex))
            local dim = data.done == true
            line.n:SetText(tostring(pick.n))
            line.n:SetTextColor(dim and GREY[1] or colour[1], dim and GREY[2] or colour[2], dim and GREY[3] or colour[3])
            line.name:SetText(F.ItemName(F.Calc.Main(pick.writ).id, F.Calc.Main(pick.writ).name))
            line.name:SetTextColor(dim and GREY[1] or TEXT[1], dim and GREY[2] or TEXT[2], dim and GREY[3] or TEXT[3])
            line.gain:SetText("+" .. pick.gain)
            line.pages:SetText(pick.pages or PagesText(pick))
            line:Show()
            F.RouteUI.Strike(line, dim, { { line.name, 150 } })   -- (a taken pick keeps its place and is dashed out)
        else
            local colour = S.ZoneColour(ZoneNumber(data.zone.name, data.zone.index))
            line.n:SetText("")
            line.name:SetText(data.zone.name)
            line.name:SetTextColor(colour[1], colour[2], colour[3])
            line.gain:SetText("")
            line.pages:SetText("")
            line:Show()
            F.RouteUI.Strike(line, false, {})
        end
    end
    frame.prev:SetShown(pages > 1)
    frame.next:SetShown(pages > 1)
    frame.pageText:SetText(pages > 1 and ("Page " .. state.page .. "/" .. pages) or "")
    if state.snapshot then
        local total, taken = 0, 0
        for _, entry in ipairs(list) do
            if entry.pick then total = total + 1; if entry.done then taken = taken + 1 end end
        end
        frame.summary:SetText(string.format("%d of %d writ(s) taken", taken, total))
    elseif plan then
        frame.summary:SetText(string.format("%d writ(s), %d of %d slot(s)%s", #plan.picks, plan.used, plan.space, plan.left > 0 and (", " .. plan.left .. " left out") or ""))
    else
        frame.summary:SetText("")
    end
    frame.empty:SetShown(#list == 0)
    for _, tab in ipairs(frame.tabs) do
        tab.selected = tab.continent == Continent()
        W.PaintTab(tab)
    end
    frame.slots.Reload()
    frame.goButton:SetShown(plan ~= nil and #plan.picks > 0)
end

local function Build()
    frame = CreateFrame("Frame", "DeffarCraftsmansWritMailFrame", UIParent)
    frame:SetSize(WIDTH, FOOT_Y + 38)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:Hide()
    W.Box(frame, S.Background().window, { 0.20, 0.20, 0.20 })
    -- dragged by its top; the new place lasts until the window is hidden, the next one starts beside the mail window again
    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", 0, 0)
    handle:SetPoint("TOPRIGHT", -34, 0)
    handle:SetHeight(W.HANDLE_H)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() frame:StartMoving() end)
    handle:SetScript("OnDragStop", function() frame:StopMovingOrSizing(); frame.moved = true end)
    local title = W.Text(frame, "GameFontNormal", GOLD)
    title:SetPoint("TOPLEFT", 10, -10)
    title:SetText("Writs to take")
    local close = W.MakeButton(frame, "X", 22, 18)
    W.CloseStyle(close)
    close:SetPoint("TOPRIGHT", -8, -6)
    close:SetScript("OnClick", function() state.dismissed = true; frame:Hide(); U.Highlight() end)   -- (closed by hand: it stays closed for this visit)
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "DeffarCraftsmansWritMailFrame" end

    -- the continent: two flat tabs under the title bar, the one in use gold
    frame.tabs = {}
    local previous
    for _, name in ipairs(F.Calc.CONTINENTS) do
        local tab = W.MakeTab(frame, name, (WIDTH - 2 * W.SIDE) / #F.Calc.CONTINENTS, 24, function()
            F.db.mailContinent = name
            state.page = 1
            U.ResetList()
            U.Replan()
        end)
        tab.continent = name
        if previous then tab:SetPoint("LEFT", previous, "RIGHT", 0, 0) else tab:SetPoint("TOPLEFT", frame, "TOPLEFT", W.SIDE, -34) end
        frame.tabs[#frame.tabs + 1] = tab
        previous = tab
        tab:HookScript("OnEnter", function(self) W.ShowTip(self, { name, { "Picks", "writs handed in there" } }) end)
        tab:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    end

    -- the slots to fill: a number box (empty: every free slot), as the toolbar's boxes
    local label = W.Text(frame, nil, GREY)
    label:SetPoint("TOPLEFT", frame, "TOPLEFT", W.SIDE + 2, -66)
    label:SetText("Slots")
    frame.slots = W.MakeInput(frame, 46, 3, true, function() return F.Integer(F.db.mailSlots, 1, 500) and tostring(F.db.mailSlots) or "" end, function(text)
        local value = tonumber(text)
        F.db.mailSlots = F.Integer(value, 1, 500) and value or nil
        U.ResetList()
        U.Replan()
    end, TIPS.slots)
    frame.slots:SetPoint("LEFT", label, "RIGHT", 8, 0)
    frame.summary = W.Text(frame, nil, GREY)
    frame.summary:SetPoint("TOPLEFT", frame, "TOPLEFT", W.SIDE + 2, -88)

    for index = 1, LINES do state.lines[index] = MakeLine(frame, index) end
    frame.empty = W.Text(frame, nil, GREY, "CENTER")
    frame.empty:SetPoint("TOP", frame, "TOP", 0, -(LIST_Y + 30))
    frame.empty:SetWidth(WIDTH - 40)
    frame.empty:SetWordWrap(true)
    frame.empty:SetText("No writ to take here: the mail holds no complete writ of this continent.")

    frame.divider = frame:CreateTexture(nil, "BORDER")
    frame.divider:SetPoint("TOPLEFT", frame, "TOPLEFT", W.SIDE, -FOOT_Y)
    frame.divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -W.SIDE, -FOOT_Y)
    frame.divider:SetHeight(1)
    W.Color(frame.divider, W.DIVIDER)
    frame.prev = W.MakeButton(frame, "<", 22, 18)
    frame.prev:SetPoint("TOPLEFT", frame, "TOPLEFT", W.SIDE, -(FOOT_Y + 8))
    frame.prev:SetScript("OnClick", function() state.page = state.page - 1; U.Refresh() end)
    frame.next = W.MakeButton(frame, ">", 22, 18)
    frame.next:SetPoint("LEFT", frame.prev, "RIGHT", 4, 0)
    frame.next:SetScript("OnClick", function() state.page = state.page + 1; U.Refresh() end)
    frame.pageText = W.Text(frame, nil, GREY)
    frame.pageText:SetPoint("LEFT", frame.next, "RIGHT", 8, 0)
    frame.goButton = W.MakeButton(frame, "Select", 70, 18)
    frame.goButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -W.SIDE, -(FOOT_Y + 8))
    frame.goButton:SetScript("OnClick", U.Select)
    frame.goButton:HookScript("OnEnter", function(self) W.ShowTip(self, TIPS.select) end)
    frame.goButton:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    frame:SetScript("OnShow", function() U.ResetList(); U.Replan() end)
    -- the countdown on the button, a tenth of a second at a time, only while it waits
    local since = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 0.1 then return end
        since = 0
        if state.waitShown or U.Waiting() then U.UpdateButton() end
    end)
    frame:SetScript("OnHide", function() frame.moved, frame.besideOpen, frame.anchoredTo = nil, nil, nil; if F.Mail.open then state.dismissed = true end; U.ResetList() end)   -- (hidden by Escape or the X with the mailbox open: it stays closed for this visit)
    -- the wheel turns the list's pages, up for the previous one
    frame:SetScript("OnMouseWheel", function(_, delta)
        state.page = state.page + (delta > 0 and -1 or 1)
        U.Refresh()
    end)
end

function U.Frame()
    if not frame then Build() end
    return frame
end

---------------------------------------------------------------------------
-- The mail window
---------------------------------------------------------------------------

-- Beside the mail window, or beside the Open Mail window while that one is up (the game puts it where this list would sit).
function U.Place()
    if not frame or frame.moved or type(_G.MailFrame) ~= "table" then return end
    local open = _G.OpenMailFrame
    local anchor = (type(open) == "table" and open.IsShown and open:IsShown()) and open or _G.MailFrame
    -- once an opened mail has pushed the list aside it stays there for the visit: going back beside the mail window and out again with every mail made it jump
    if anchor == open then frame.besideOpen = true elseif frame.besideOpen then return end
    if frame.anchoredTo == anchor then return end
    frame.anchoredTo = anchor
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, -10)
end

local hooked
local function HookMail()
    if hooked then return end
    local inbox, mail = _G.InboxFrame, _G.MailFrame
    if type(inbox) ~= "table" or type(mail) ~= "table" then return end
    hooked = true
    -- the page was turned or a mail taken: the rows are redrawn, so the marks are too
    if type(_G.hooksecurefunc) == "function" and type(inbox.Update) == "function" then
        _G.hooksecurefunc(inbox, "Update", function() U.Highlight() end)
    end
    if mail.HookScript then
        mail:HookScript("OnHide", function() if frame then frame:Hide() end end)
    end
    local open = _G.OpenMailFrame
    if type(open) == "table" and open.HookScript then
        open:HookScript("OnShow", U.Place)
        open:HookScript("OnHide", U.Place)
    end
    -- the opened mail's attachment buttons are redrawn by OpenMailFrame:Update
    if type(open) == "table" and type(_G.hooksecurefunc) == "function" and type(open.Update) == "function" then
        _G.hooksecurefunc(open, "Update", function() U.Highlight() end)
    end
end

-- Whether the list has anything to say: at least one writ it could take, planned from this visit's first read of the mailbox (the saved mail is the last visit's
-- until then). Goods in the bags or a writ in the mailbox that cannot be completed give a list of nothing, so they do not open it.
function U.Relevant()
    if not state.scanned then return false end
    local plan = MakePlan()
    return plan ~= nil and #plan.picks > 0
end

-- Shows the list when the mailbox is open, it has something to say and the human did not close it on this visit (called at MAIL_SHOW and after every read of
-- the mailbox, which can bring the first writ).
function U.Reveal()
    -- only with the mail window up: reads also come when it is closed, and a MAIL_SHOW can arrive without the window
    if state.dismissed or not F.Mail.open or type(_G.MailFrame) ~= "table" or (_G.MailFrame.IsShown and not _G.MailFrame:IsShown()) then return end
    if frame and frame:IsShown() then return end
    if not U.Relevant() then return end
    U.Frame()
    frame.anchoredTo = nil
    U.Place()
    frame:Show()
end

-- MAIL_SHOW / MAIL_CLOSED, from Core\Mail.lua
function U.OnEvent(event)
    if event == "MAIL_SHOW" then
        HookMail()
        if type(_G.MailFrame) ~= "table" then return end
        state.dismissed, state.scanned = nil, nil
        U.Frame()
        frame.anchoredTo = nil
        U.Place()
        U.Reveal()
    elseif event == "MAIL_CLOSED" then
        state.dismissed, state.scanned = nil, nil
        U.Cancel()
        if frame then frame:Hide() end
        if F.RouteUI and F.RouteUI.OnMailClosed then F.RouteUI.OnMailClosed() end   -- (a started route is planned again for what the mailbox changed)
    end
end
