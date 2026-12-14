-- Deffar Craftsman's Writ: lifecycle. Saved settings, events and slash commands.
--
-- What it does: /dcw opens a window listing every Craftsman's Writ (the daily quests that a tradable writ item starts) with what the writ and
-- the goods it asks for cost at the auction house, the reputation it gives with the trade faction and the cost of one reputation point, so the
-- cheapest reputation can be found. The list itself (Data\Writs.lua) is generated from Wowhead's Forever database (tools\dcw_catalog\).
--
-- SavedVariables: DeffarCraftsmansWritDB, account-wide, schema version 1:
--   version, sort (a Calc.KEYS key, default "perrep"; reset to it at every login), desc (true/false, absent = the key's default direction), rank (0 = all, 1-3 = Journeyman,
--   Expert, Artisan), continent (a Calc.CONTINENTS name, absent = all), zone (a hand-in zone name, absent = all), status ("available" | "done" | "all": the writs not handed in, the ones handed in, both), pricedOnly, bothSides, writOnly (a writ held, bags, bank or mail, leaves the list without its goods), mailContinent / mailSlots (the mail window's pick list: the continent, and how many bag slots to fill, absent = every free one), autoSearch (booleans), ahAddon ("auto" | "tsm" | "auctionator"), tsmSource,
--   minimapHidden, minimapAngle, left/top (window position, optional)
--   lastWindow ("writs" | "crates" | "luck" | "crateluck" | "route", the window open when one was last closed) and lastLeft/lastTop (where it was).
-- Optional, from the Luck window (Core\Bought.lua, Core\Luck.lua, LuckUI.lua): bought, lots (what the auction house charged, per item), luck (lifetime
--   books per writ), chars[character] = { luck, pouches, done, mail, diplomat, taxiKnown, route } (its books, its unopened Coin Pouches, the writ quests it handed in (never cleared), what its mailbox held when last open (item id -> count), its Diplomat rank, the flight nodes it has), taxi (the flight nodes the game listed, per continent map: Core\Taxi.lua), pointerLeft/pointerTop (the arrow's place), luckScope ("session" | "char" |
--   "life"), luckSort (a column key), luckDesc, luckLeft/luckTop (the Luck window's position).
-- From the Crates Luck window (Core\CrateLuck.lua, CrateLuckUI.lua): crateLuck[key] (lifetime books per crate item id, 0 = the materials bought) and
--   chars[character].crateLuck, crateLuckScope, crateLuckSort, crateLuckDesc, crateLuckLeft/crateLuckTop.
-- From the Crates window's buying rows (Core\Crates.lua `Options`): crateStop (true: a row stops where another crate gets cheaper per coin), crateMax (the most
--   crates, absent = no limit), crateCeiling (the most copper a coin may cost), crateBudget (the most copper to spend), all absent = no limit.
-- A file saved by a newer version is used read-only in memory (never overwritten).
local addonName, F = ...
local loadedAt = type(_G.GetTime) == "function" and _G.GetTime() or nil   -- (the start of this session: /dcw memory says the CPU as a share of the time since)

local DEFAULTS = { version = 1, sort = "perrep", rank = 0, status = "available", pricedOnly = false, bothSides = false,
    autoSearch = true, ahAddon = "auto", minimapHidden = false, crateStop = false, crateSilver = true, hoverTips = true, writOnly = false, showPouch = false, replanAfterMail = true,
    routeMessages = true, openMapAtStart = true, useHearth = true, useTeleports = true, showWhatsNew = true }

local function CleanDB(saved)
    if type(saved) ~= "table" then saved = {} end
    -- the status filter replaced the Hide done checkbox: a file from before has hideDone (false = all, anything else = the writs still to do)
    if saved.status == nil and saved.hideDone == false then saved.status = "all" end
    -- the Pouch column switch was "Subtract pouch gold" (subtractPouch) before it became a column: its saved choice is carried over, before the defaults fill in
    if type(saved.subtractPouch) == "boolean" and saved.showPouch == nil then saved.showPouch = saved.subtractPouch end
    saved.subtractPouch = nil
    for key, value in pairs(DEFAULTS) do
        if saved[key] == nil then saved[key] = value end
    end
    -- values from an older or edited file that the code cannot use are put back to their defaults
    -- both lists open sorted by the cheapest (the Writs by the cost of a reputation point, the Crates by the cost of a coin) at every login: a
    -- heading clicked in an earlier session is not kept; the sort chosen now lasts until the game is left
    saved.sort, saved.desc = DEFAULTS.sort, nil
    saved.crateSort, saved.crateDesc = nil, nil
    if not F.Integer(saved.rank, 0, #F.Calc.RANKS) then saved.rank = 0 end
    local known = false
    for _, name in ipairs(F.Calc.CONTINENTS) do if saved.continent == name then known = true end end
    if not known then saved.continent = nil end
    if type(saved.zone) ~= "string" or saved.zone == "" then saved.zone = nil end
    if saved.status ~= "available" and saved.status ~= "done" and saved.status ~= "all" then saved.status = DEFAULTS.status end
    saved.hideDone = nil
    -- the Crates window's buying controls (optional: nil = no limit): the most crates, a per-coin ceiling and a budget (copper)
    if not F.Integer(saved.crateMax, 0, 5000) then saved.crateMax = nil end
    for _, key in ipairs({ "crateCeiling", "crateBudget" }) do
        if not F.Integer(saved[key], 1, 2000000000) then saved[key] = nil end
    end
    for _, key in ipairs({ "pricedOnly", "bothSides", "autoSearch", "minimapHidden", "crateStop", "crateSilver", "hoverTips", "writOnly", "showPouch", "replanAfterMail", "routeMessages", "openMapAtStart", "useHearth", "useTeleports", "showWhatsNew" }) do
        if type(saved[key]) ~= "boolean" then saved[key] = DEFAULTS[key] end
    end
    local pickedContinent = false
    for _, name in ipairs(F.Calc.CONTINENTS) do if saved.mailContinent == name then pickedContinent = true end end
    if not pickedContinent then saved.mailContinent = nil end
    if saved.mailSlots ~= nil and not F.Integer(saved.mailSlots, 1, 500) then saved.mailSlots = nil end
    if type(saved.settingsOpen) ~= "table" then saved.settingsOpen = {} end   -- the settings window's sections left open: title -> true
    if saved.ahAddon ~= "tsm" and saved.ahAddon ~= "auctionator" then saved.ahAddon = "auto" end
    if not F.String(saved.whatsNewSeen) then saved.whatsNewSeen = nil end   -- the version the first-run guide was shown for
    for _, key in ipairs({ "bought", "lots", "luck", "chars" }) do
        if type(saved[key]) ~= "table" then saved[key] = {} end
    end
    if not F.Luck.SCOPES[saved.luckScope] then saved.luckScope = "char" end
    if not F.Luck.SCOPES[saved.crateLuckScope] then saved.crateLuckScope = "char" end
    if type(saved.crateLuck) ~= "table" then saved.crateLuck = {} end
    if type(saved.crateLuckSort) ~= "string" then saved.crateLuckSort = nil end
    if type(saved.crateLuckDesc) ~= "boolean" then saved.crateLuckDesc = nil end
    if saved.crateLuckLeft ~= nil and not (F.Number(saved.crateLuckLeft) and F.Number(saved.crateLuckTop)) then saved.crateLuckLeft, saved.crateLuckTop = nil, nil end
    if type(saved.luckSort) ~= "string" then saved.luckSort = nil end
    if type(saved.luckDesc) ~= "boolean" then saved.luckDesc = nil end
    if saved.crateLeft ~= nil and not (F.Number(saved.crateLeft) and F.Number(saved.crateTop)) then saved.crateLeft, saved.crateTop = nil, nil end
    if not (F.Number(saved.rideSpeed) and saved.rideSpeed > 7 and saved.rideSpeed < 40) then saved.rideSpeed = nil end   -- (the run speed seen on a ground mount)
    if type(saved.taxi) ~= "table" then saved.taxi = {} end
    F.Taxi.Clean(saved.taxi, saved.chars)
    F.Taxi.CleanTimes(saved)
    if saved.pointerLeft ~= nil and not (F.Number(saved.pointerLeft) and F.Number(saved.pointerTop)) then saved.pointerLeft, saved.pointerTop = nil, nil end
    if saved.luckLeft ~= nil and not (F.Number(saved.luckLeft) and F.Number(saved.luckTop)) then saved.luckLeft, saved.luckTop = nil, nil end
    if saved.left ~= nil and not (F.Number(saved.left) and F.Number(saved.top)) then saved.left, saved.top = nil, nil end
    -- the window open when one was last closed and where it was (UI.lua `Track`): a name of the list and a place, or nothing
    if saved.lastWindow ~= nil and not (F.String(saved.lastWindow) and F.UI.LAST[saved.lastWindow]) then saved.lastWindow = nil end
    if saved.lastLeft ~= nil and not (F.Number(saved.lastLeft) and F.Number(saved.lastTop)) then saved.lastLeft, saved.lastTop = nil, nil end
    return saved
end

local function Init()
    local saved = _G.DeffarCraftsmansWritDB
    if type(saved) == "table" and F.Number(saved.version) and saved.version > DEFAULTS.version then
        -- written by a newer version: keep it as it is on disk, work on a deep copy (the code writes into the nested tables: the node lists, the books)
        local function Copy(value)
            if type(value) ~= "table" then return value end
            local out = {}
            for key, inner in pairs(value) do out[key] = Copy(inner) end
            return out
        end
        F.db, F.readOnly = CleanDB(Copy(saved)), true
        return
    end
    saved = CleanDB(saved)
    _G.DeffarCraftsmansWritDB = saved
    F.db = saved
end

local function Status()
    local known, total = 0, #(F.WRITS or {})
    for _, writ in ipairs(F.WRITS or {}) do
        if writ.map then known = known + 1 end
    end
    F.Print(string.format("version %s, %d writs (%d with a hand-in spot), prices from %s.", F.VERSION, total, known, F.Prices.Name() or "no addon"))
    local rep = F.Reputation.Read()
    F.Print(rep and (rep.name .. (rep.standing and (": " .. rep.standing) or "")) or "reputation: not readable here (/dcw rep says what the client answered).")
end

local function Help()
    F.Print("/dcw opens the window, /dcw guide the how-to (/dcw new the first-run popup), /dcw luck the Luck window (what the writs cost, what the Coin Pouches gave). /dcw minimap shows or hides the minimap button,")
    print("  /dcw status, /dcw rep (what the client says about the reputation), /dcw diplomat 0-5|auto (your Diplomat rank, which adds 2% reputation a rank), /dcw talents, /dcw done (look up every writ already handed in), /dcw taxi (what the client says about flight paths), /dcw mail (what the mailbox reader sees), /dcw mail trace (print every mail event), /dcw pointer (the arrow and its buttons), /dcw route (the route window), /dcw crates (the Waylaid Crates window), /dcw depth (the auction house listings it has kept), /dcw crateluck (what the crates cost and gave), /dcw cratedebug on|off, /dcw leg (why the current stop is a flight or a walk), /dcw luckdebug on|off, /dcw paid [item link] 40s x3,")
    print("  /dcw autosearch on|off (Auctionator opens its search at once), /dcw tsmfind (why [T] could not type into TSM).")
end

-- /dcw memory: what the addon holds, and how much of that is only garbage the game has not cleared yet. The game's addon list counts garbage too, so its figure
-- climbs and falls; the "kept" figure after a full clean is what the addon really needs. The CPU needs the game's profiler (/console scriptProfile 1, then /reload).
local function MemoryReport()
    if type(_G.UpdateAddOnMemoryUsage) ~= "function" or type(_G.GetAddOnMemoryUsage) ~= "function" then F.Print("memory: this client does not report it."); return end
    _G.UpdateAddOnMemoryUsage()
    local now = _G.GetAddOnMemoryUsage(addonName)
    collectgarbage("collect")
    _G.UpdateAddOnMemoryUsage()
    local kept = _G.GetAddOnMemoryUsage(addonName)
    F.Print(string.format("memory: %.1f MB now, %.1f MB kept after cleaning (%.1f MB was garbage).", now / 1024, kept / 1024, math.max(0, now - kept) / 1024))
    if type(_G.GetCVar) == "function" and _G.GetCVar("scriptProfile") == "1" and type(_G.UpdateAddOnCPUUsage) == "function" and type(_G.GetAddOnCPUUsage) == "function" then
        _G.UpdateAddOnCPUUsage()
        local ms = _G.GetAddOnCPUUsage(addonName)
        local seconds = loadedAt and type(_G.GetTime) == "function" and (_G.GetTime() - loadedAt) or nil
        if seconds and seconds >= 1 then
            F.Print(string.format("cpu: %.0f ms in %.0f s since login or the last /reload (%.2f %% of one core).", ms, seconds, ms / (seconds * 10)))
        else
            F.Print(string.format("cpu: %.0f ms in all since login or the last /reload.", ms))
        end
    else
        F.Print("cpu: type /console scriptProfile 1, then /reload, then /dcw memory again to see it.")
    end
end

local function Slash(message)
    local word, rest = (message or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "" then
        F.UI.Toggle()
    elseif word == "guide" then
        F.Guide.Show()
    elseif word == "new" then
        F.Guide.Show(true)
    elseif word == "memory" then
        MemoryReport()
    elseif word == "minimap" then
        local shown = F.Minimap.Toggle()
        F.Print(shown and "minimap button shown." or "minimap button hidden (/dcw minimap shows it again).")
    elseif word == "status" then
        Status()
    elseif word == "rep" then
        F.Reputation.Dump()
    elseif word == "depth" then
        F.Depth.Dump()
        F.Print(F.Reader.Status())
    elseif word == "diplomat" then
        local rank, source = F.Reputation.Diplomat()
        if rest == "" then
            F.Print(string.format("Diplomat rank %d (%s). /dcw diplomat 0-5 sets it by hand, /dcw diplomat auto reads the talent again.", rank, source))
        elseif rest:lower() == "auto" then
            F.Reputation.SetDiplomat(nil)
            F.Print(string.format("Diplomat rank %d (%s).", F.Reputation.Diplomat()))
        elseif F.Reputation.SetDiplomat(tonumber(rest)) then
            F.Print("Diplomat rank set to " .. rest .. " (the reputation of every writ is counted with it).")
        else
            F.Print("/dcw diplomat 0-5 (the ranks you have), or /dcw diplomat auto.")
        end
    elseif word == "talents" then
        F.Reputation.DumpTalents()
    elseif word == "taxi" then
        F.Taxi.Dump()
    elseif word == "done" then
        local found, answered = F.Reputation.Sweep()
        if answered == 0 then F.Print("done: the client cannot say which quests were handed in.")
        else F.Print(string.format("done: %d of %d writs were already handed in before; %d newly found.", F.Reputation.CountDone(), #F.WRITS, found)) end
        F.UI.RefreshSoon()
    elseif word == "mail" then
        if rest:lower() == "trace" then
            F.Mail.trace = not F.Mail.trace
            F.Print("mail trace " .. (F.Mail.trace and "on: every mail event and read is printed." or "off."))
        else
            F.Mail.Dump()
        end
    elseif word == "pointer" then
        F.Pointer.Dump()
    elseif word == "route" then
        F.RouteUI.Toggle()
    elseif word == "crates" then
        F.CratesUI.Toggle()
    elseif word == "leg" then
        F.RouteUI.DumpLeg()
    elseif word == "teleport" then
        F.Teleport.Dump()
    elseif word == "hearth" then
        F.Hearth.Dump()
    elseif word == "flight" then
        F.Taxi.DumpFlights()
    elseif word == "speed" then
        F.Route.NoteSpeed()
        local speed, source = F.Route.Speed()
        local bonus, rank = F.Route.RidingBonus()
        F.Print(string.format("speed: %.1f yards a second (%s); Riding skill %s; saved mount speed %s; GetUnitSpeed %s, GetSkillLineInfo %s.", speed, source,
            bonus and (rank .. ", +" .. math.floor(bonus * 100 + 0.5) .. "%") or "not read", tostring(F.db and F.db.rideSpeed or "none"),
            type(_G.GetUnitSpeed) == "function" and "there" or "MISSING", type(_G.GetSkillLineInfo) == "function" and "there" or "MISSING"))
    elseif word == "luck" then
        F.LuckUI.Toggle()
    elseif word == "crateluck" then
        F.CrateLuckUI.Toggle()
    elseif word == "cratedebug" then
        rest = rest:lower()
        if rest == "on" or rest == "off" then
            F.CrateLuck.debug = rest == "on"
            F.Print("crate debug " .. rest .. ": every purchase and every crate fill is printed.")
        else
            F.Print("crate debug is " .. (F.CrateLuck.debug and "on" or "off") .. " (/dcw cratedebug on|off).")
        end
    elseif word == "luckdebug" then
        rest = rest:lower()
        if rest == "on" or rest == "off" then
            F.Luck.debug = rest == "on"
            F.Print("luck debug " .. rest .. ": every money line and every Coin Pouch leaving the bags is printed.")
        else
            F.Print("luck debug is " .. (F.Luck.debug and "on" or "off") .. " (/dcw luckdebug on|off).")
        end
    elseif word == "paid" then
        -- /dcw paid [item link] 40s x3: purchases made before they were tracked (the price of one, how many)
        local link, remainder = rest:match("^(|c.-|r)%s*(.*)$")
        local count = tonumber((remainder or ""):match("[xX]%s*(%d+)")) or 1
        local copper = link and F.Bought.ParseMoney((remainder:gsub("[xX]%s*%d+", "")))
        local id = copper and F.Bought.Paid(link, copper, count)
        if id then
            F.Print(string.format("noted: %d x %s at %s each.", count, F.ItemName(id), F.Money(math.floor(copper + 0.5))))
        else
            F.Print("/dcw paid [item link] 40s x3 notes what you paid for a writ or its goods before the addon saw it (the price of one, then how many).")
        end
    elseif word == "autosearch" then
        rest = rest:lower()
        if rest == "on" or rest == "off" then
            F.db.autoSearch = rest == "on"
            F.Print("autosearch " .. rest .. ".")
        else
            F.Print("autosearch is " .. (F.db.autoSearch and "on" or "off") .. " (/dcw autosearch on|off).")
        end
    elseif word == "tsmfind" then
        for _, line in ipairs(F.Prices.TSMDescribeBoxes()) do print("  " .. line) end
        F.Print("last typing problem: " .. tostring(F.Shopping.tsmWhy))
    else
        Help()
    end
end

-- An event the client does not know raises an error in RegisterEvent: one such event must not stop the ones after it from being registered.
local function Listen(frame, name)
    local ok, result = pcall(frame.RegisterEvent, frame, name)
    ok = ok and result ~= false   -- (a client may answer false instead of raising)
    if not ok and not F.listenWarned then
        F.listenWarned = true
        F.Print("this client does not know the event " .. tostring(name) .. ": what depends on it will not update.")
    end
    return ok
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then return end
        self:UnregisterEvent("ADDON_LOADED")
        Init()
        -- item names arrive after the game loads them; the daily flag and the standing change while the window is open
        Listen(self, "GET_ITEM_INFO_RECEIVED")
        Listen(self, "QUEST_TURNED_IN")
        Listen(self, "QUEST_DETAIL")     -- the dialog a used writ opens: accepted while the Route panel is open (RouteUI.lua)
        Listen(self, "QUEST_ACCEPTED")   -- the writ is accepted: the Route window moves on to the next one
        Listen(self, "TAXIMAP_OPENED")   -- a flight map opened or closed: its nodes are saved (Taxi.lua) and the route looks at its leg again
        Listen(self, "TAXIMAP_CLOSED")
        Listen(self, "PLAYER_EQUIPMENT_CHANGED")   -- the worn gear decides the mounted speed (Route.lua)
        Listen(self, "PLAYER_REGEN_DISABLED")   -- the Route window hides in combat and comes back after it (RouteUI.lua)
        Listen(self, "PLAYER_REGEN_ENABLED")
        Listen(self, "PLAYER_CONTROL_LOST")     -- a flight is timed from the loss of control to its return (Taxi.lua)
        Listen(self, "PLAYER_CONTROL_GAINED")
        Listen(self, "UPDATE_FACTION")
        Listen(self, "COMMODITY_SEARCH_RESULTS_UPDATED")   -- the listings of a crate or a material (Core\Depth.lua): the price follows a purchase at once
        Listen(self, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")     -- any request to the auction house: Core\Reader.lua waits after it
        Listen(self, "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
        Listen(self, "CURRENCY_DISPLAY_UPDATE")   -- the Merchant's Favor counter on the right of the faction's line (a hand-in changes it)
        for _, name in ipairs({ "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "UPDATE_PENDING_MAIL" }) do
            Listen(self, name)   -- the mailbox contents, saved while it is open (Core\Mail.lua, FOR-0242): a bought writ waiting in the mail is held
        end
        Listen(self, "BAG_UPDATE_DELAYED")   -- what is carried decides the reputation shown as waiting, and a Coin Pouch leaving the bags is an opening
        for _, name in ipairs({ "PLAYER_MONEY", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_PURCHASE_COMPLETED", F.Bought.EVENT,
            "CHAT_MSG_MONEY", "CHAT_MSG_SYSTEM", "CHAT_MSG_LOOT" }) do
            Listen(self, name)   -- the purse and the auction house (Bought.lua), the money line of an opened pouch (Luck.lua, FOR-0227)
        end
    elseif event == "PLAYER_LOGIN" then
        if F.db and not F.db.minimapHidden then F.Minimap.Create() end
        F.Bought.Snapshot()
        F.Bought.HookBids()
        F.Depth.Hook()
        F.Mail.OnLogin()
        F.Taxi.Hook()
        F.RouteUI.HookTooltips()
        F.Reputation.SweepSoon()
        F.RouteUI.RestoreSoon()
        F.Guide.Schedule()   -- (the guide comes up once after the first start of a version that has it as its news)
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        local kept = F.Depth.Capture(arg1, F.Reader.Mine(arg1))
        F.Reader.OnListing(arg1, kept)
        F.BuyFill.OnListing(arg1)
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED" then
        F.Reader.OnSent()
    elseif event == "PLAYER_MONEY" then
        F.Bought.OnMoney()
    elseif event == "AUCTION_HOUSE_SHOW" then
        F.BuyFill.Reset()
        F.Reader.OnAuctionHouse()
        F.Bought.Snapshot()
        F.Bought.HookBids()
        F.Depth.Hook()
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        F.Bought.OnPurchaseCompleted(arg1)
        F.Mail.OnPurchase()
    elseif event == F.Bought.EVENT then
        F.Bought.OnPurchase(arg1, arg2)
        F.Depth.OnWon(arg1, arg2)
        F.Mail.OnPurchase()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        F.Route.worn = nil
    elseif event == "PLAYER_REGEN_DISABLED" then
        F.RouteUI.OnCombatStart()
    elseif event == "PLAYER_REGEN_ENABLED" then
        F.RouteUI.OnCombatEnd()
    elseif event == "QUEST_DETAIL" then
        F.RouteUI.OnQuestDetail()
    elseif event == "TAXIMAP_OPENED" then
        F.Taxi.OnOpened()
    elseif event == "TAXIMAP_CLOSED" then
        F.Taxi.OnClosed()
    elseif event == "PLAYER_CONTROL_LOST" then
        F.Taxi.OnControlLost()
    elseif event == "PLAYER_CONTROL_GAINED" then
        F.Taxi.OnControlGained()
    elseif event == "CHAT_MSG_MONEY" or event == "CHAT_MSG_SYSTEM" or event == "CHAT_MSG_LOOT" then
        F.Luck.OnChat(event, arg1)
    else
        if event == "QUEST_TURNED_IN" then F.Luck.OnTurnIn(arg1) end
        if event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE" or event == "MAIL_CLOSED" or event == "UPDATE_PENDING_MAIL" then F.Mail.OnEvent(event) end
        if event == "BAG_UPDATE_DELAYED" then F.Luck.OnBags(); F.CrateLuck.OnBags(); F.CrateFill.OnBags(); F.MailUI.OnInboxUpdate() end
        F.UI.RefreshSoon()
        F.LuckUI.RefreshSoon()
        F.RouteUI.RefreshSoon()
        F.MissingUI.Refresh()
        F.CratesUI.RefreshSoon()
        F.MailUI.RefreshSoon()
    end
end)

SLASH_DEFFARCRAFTSMANSWRIT1 = "/dcw"
SlashCmdList["DEFFARCRAFTSMANSWRIT"] = Slash
