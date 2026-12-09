-- Deffar Craftsman's Writ: what waits in the mailbox. An item bought at the auction house arrives by mail, and the game only lists a mailbox while it is
-- open, so the contents are read whenever the inbox updates (and shortly after the mailbox opens, the attachments can arrive late) and kept per
-- character (`chars[character].mail[item id] = count`). F.Held (Core\Base.lua) adds them to the bags and the bank: a writ bought and still in the
-- mail is held. The saved counts are as the mailbox last showed them: an item taken, or a mail that expired, is only noticed when the mailbox is
-- next open (FOR-0242: the calls and events are documented for Forever, not yet seen working for this). /dcw mail shows what the reader sees.
local _, F = ...
local M = {}
F.Mail = M

M.open = false
M.trace = false   -- /dcw mail trace: print every mail event and read
M.items = {}   -- every attachment the last read saw: { mail (inbox index), slot, id, count }, for the pick list (MailUI.lua)
M.last = nil   -- what the last read saw: { event, listed, mails = { { { slot, id, count, name } } } }, for /dcw mail
local MAX = 2147483647

local function Char()
    return F.Luck and F.Luck.Char and F.Luck.Char() or nil
end

-- How many of an item the saved mailbox holds (0 when unknown).
function M.Count(id)
    local char = Char()
    local mail = char and char.mail
    local count = type(mail) == "table" and mail[id] or nil
    return F.Integer(count, 0, MAX) and count or 0
end

local function Redraw()
    if F.UI and F.UI.RefreshSoon then F.UI.RefreshSoon() end
    if F.CratesUI and F.CratesUI.RefreshSoon then F.CratesUI.RefreshSoon() end
    if F.RouteUI and F.RouteUI.RefreshSoon then F.RouteUI.RefreshSoon() end
end

-- Reads the inbox into the saved counts. An empty inbox read while the mailbox is not known to be open is not believed (it would wipe what the
-- last visit saw). Returns true when it was saved.
function M.Scan(event)
    if M.trace then print("  mail trace: read (" .. tostring(event) .. "), mailbox " .. (M.open and "open" or "not open") .. ", listed " .. tostring(type(GetInboxNumItems) == "function" and (GetInboxNumItems()) or "no call")) end
    if type(GetInboxNumItems) ~= "function" or type(GetInboxItem) ~= "function" then return false end
    local ok, shown = pcall(GetInboxNumItems)
    if not ok or not F.Readable(shown) or not F.Integer(shown, 0, 1000) then return false end
    local limit = F.Integer(_G.ATTACHMENTS_MAX_RECEIVE, 1, 32) and _G.ATTACHMENTS_MAX_RECEIVE or 16
    local counts, seen, flat = {}, {}, {}
    for mail = 1, shown do
        local items = {}
        for slot = 1, limit do
            local read, name, id, _, count = pcall(GetInboxItem, mail, slot)
            if read and F.Readable(id) and F.Readable(count) and F.Integer(id, 1, MAX) and F.Integer(count, 1, MAX) then
                counts[id] = (counts[id] or 0) + count
                items[#items + 1] = { slot = slot, id = id, count = count, name = F.String(name) and name or "?" }
                flat[#flat + 1] = { mail = mail, slot = slot, id = id, count = count }
            end
        end
        seen[#seen + 1] = items
    end
    M.last = { event = event or "scan", listed = shown, open = M.open, mails = seen }
    if shown == 0 and not M.open then return false end
    M.items = flat
    local char = Char()
    if not char then return false end
    local before = char.mail
    char.mail = counts
    local changed = type(before) ~= "table"
    if not changed then
        for id, count in pairs(counts) do if before[id] ~= count then changed = true end end
        for id in pairs(before) do if counts[id] == nil then changed = true end end
    end
    if changed then Redraw() end
    if F.MailUI then F.MailUI.OnScan(event) end   -- (the mails moved: the plan is made again)
    return true
end

-- Asks the game for the inbox (CheckInbox, when this client has it) and reads it after each delay in `delays`: a bought writ is seen without the
-- mailbox being opened.
local function Ask(why, delays)
    if M.trace then print("  mail trace: asking for the inbox (" .. why .. ")") end
    if type(CheckInbox) == "function" then pcall(CheckInbox) end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        for _, delay in ipairs(delays) do C_Timer.After(delay, function() M.Scan(why) end) end
    end
end

function M.OnPurchase() Ask("auction purchase", { 2, 5, 10 }) end
function M.OnLogin() Ask("login", { 3 }) end

-- MAIL_SHOW opens the mailbox: it is read again after a moment (the list is not there at once). MAIL_INBOX_UPDATE reads it, MAIL_CLOSED shuts it.
-- UPDATE_PENDING_MAIL (the game's new mail notice) asks for the inbox.
function M.OnEvent(event)
    if M.trace then print("  mail trace: " .. event) end
    if F.MailUI and (event == "MAIL_SHOW" or event == "MAIL_CLOSED") then F.MailUI.OnEvent(event) end
    if event == "MAIL_INBOX_UPDATE" and F.MailUI then F.MailUI.OnInboxUpdate() end
    if event == "UPDATE_PENDING_MAIL" then
        Ask(event, { 1, 3 })
    elseif event == "MAIL_SHOW" then
        M.open = true
        if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
            C_Timer.After(0.6, function() M.Scan("after open") end)
            C_Timer.After(2.5, function() M.Scan("after open") end)
        end
    elseif event == "MAIL_INBOX_UPDATE" then
        M.Scan(event)
        -- the list is complete one frame after the event (as Syndicator reads it): once more then
        if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(0, function() M.Scan("next frame") end) end
    elseif event == "MAIL_CLOSED" then
        M.open = false
    end
end

-- /dcw mail: what the reader sees right now and what it kept, and the held writs.
function M.Dump()
    F.Print(string.format("mail: the mailbox is %s; GetInboxNumItems %s, GetInboxItem %s.", M.open and "open" or "not known to be open",
        type(GetInboxNumItems) == "function" and "there" or "MISSING", type(GetInboxItem) == "function" and "there" or "MISSING"))
    M.Scan("dump")
    local last = M.last
    if not last then print("  nothing could be read (the inbox calls are missing or the count is unreadable)."); return end
    print(string.format("  %d mail(s) listed.", last.listed))
    for index, items in ipairs(last.mails) do
        local parts = {}
        for _, item in ipairs(items) do parts[#parts + 1] = string.format("%s (%d) x%d", item.name, item.id, item.count) end
        print(string.format("  mail %d: %s", index, #parts > 0 and table.concat(parts, ", ") or "no attachment read"))
    end
    local char, saved = Char(), 0
    for _ in pairs(char and char.mail or {}) do saved = saved + 1 end
    print(string.format("  saved: %d item id(s) for this character.", saved))
    local docs = 0
    for _, writ in ipairs(F.WRITS or {}) do
        if F.Held(writ.doc) > 0 then
            docs = docs + 1
            print(string.format("  writ held: %s (bags %d, mail %d, held %d)", writ.docName or writ.quest, F.Owned(writ.doc), M.Count(writ.doc), F.Held(writ.doc)))
            local missing = {}
            for _, good in ipairs(writ.goods) do
                if F.Held(good.id) < good.qty then missing[#missing + 1] = string.format("%s (%d) %d of %d", good.name or "?", good.id, F.Held(good.id), good.qty) end
            end
            local done = F.Reputation and F.Reputation.Done(writ.quest) == true
            local why
            if done then why = "it was handed in"
            elseif F.db and F.db.writOnly then why = "Writ held only is ticked: the writ is enough"
            elseif #missing > 0 then why = "goods not held: " .. table.concat(missing, ", ") .. " (tick Writ held only to move it on the writ alone)"
            else why = "writ and goods held" end
            local side = F.UI and F.UI.MySide and F.UI.MySide() or nil
            local mine = writ.side == nil or writ.side == side or (F.db and F.db.bothSides == true)
            print("    leaves the Writs list: " .. ((done or (F.db and F.db.writOnly) or #missing == 0) and "yes" or "no") .. " (" .. why .. ")" .. (mine and "" or "; it is the other side's writ"))
        end
    end
    if docs == 0 then print("  no writ document is held (bags, bank or mail).") end
end
