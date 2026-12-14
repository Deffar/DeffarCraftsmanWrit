-- Deffar Craftsman's Writ: asks the auction house for the listings of the crates and materials in view, so the Buy column and the buy fill-in have them
-- without each item being opened by hand. The game gives an item's price levels only when that item is searched on its own; the answer arrives as
-- COMMODITY_SEARCH_RESULTS_UPDATED and Core\Depth.lua keeps it. The call is the one Auctionator makes when a listing is opened (FOR-0256, HYPOTHESIS
-- from this addon): checked, and said once when missing.
-- One search at a time, only while the Crates window and the auction house are open, only after the auction house has been quiet, and never while a
-- buying, selling or cancelling frame is up: the player's own searches and purchases go first.
local _, F = ...
local R = {}
F.Reader = R

R.STEP = 0.5    -- seconds between looks
R.QUIET = 1.0   -- seconds since the last request (anyone's) before the next one
R.ANSWER = 5    -- seconds an answer is waited for, and left before the one retry
R.TRIES = 2     -- searches of an item that bring nothing before it is left until the auction house is opened again (sold out, or no answer)
-- Auctionator's commodity sort (Source_ModernAH\Constants\Main.lua), passed in the shape it passes it
R.SORTS = { sortOrder = 0, reverseSort = false }
R.BUSY_FRAMES = { "AuctionatorBuyCommodityFrame", "AuctionatorBuyItemFrame", "AuctionatorSellingFrame", "AuctionatorCancellingFrame" }
R.BUSY_PARTS = { "CommoditiesBuyFrame", "ItemBuyFrame", "CommoditiesSellFrame", "ItemSellFrame", "BuyDialog" }   -- of AuctionHouseFrame

local asked = {}    -- [itemID] = { time, tries, answered }
local waiting       -- { id, time } while a search is out
local busyAt = -10
local elapsed = 0
R.sent, R.answered, R.why = 0, 0, nil   -- (for /dcw depth)

local function Now()
    return type(GetTime) == "function" and GetTime() or 0
end

local function Shown(object)
    return F.Has(object, "IsShown") and object:IsShown() == true
end

-- On screen, not only flagged shown: a buy frame left shown under a hidden tab is not in the player's way.
local function Visible(object)
    if F.Has(object, "IsVisible") then return object:IsVisible() == true end
    return Shown(object)
end

local function Open()
    return F.CratesUI ~= nil and F.CratesUI.IsShown() == true and F.Prices.AuctionHouseOpen()
end

local NEEDED = { "SendSearchQuery", "MakeItemKey", "GetItemKeyInfo", "IsThrottledMessageSystemReady",
    "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo" }   -- (the last two read the answer: Core\Depth.lua)

local function Api()
    local api = _G.C_AuctionHouse
    for _, name in ipairs(NEEDED) do
        if not F.Has(api, name) then return nil end
    end
    return api
end

-- A buying, selling or cancelling frame is on screen: the player's moment.
local function PlayerFrame()
    for _, name in ipairs(R.BUSY_FRAMES) do
        if Visible(_G[name]) then return true end
    end
    for _, key in ipairs(R.BUSY_PARTS) do
        if F.Table(_G.AuctionHouseFrame) and Visible(_G.AuctionHouseFrame[key]) then return true end
    end
    return false
end

-- A search of Auctionator's that is not finished: a list or term search on the Shopping tab (many requests with gaps between them), or one item's
-- search that still waits for its answer or for the item to load (it repeats itself). Both are Auctionator internals: a missing one is skipped.
-- No time limit: an answer that never comes stops the reads (until Auctionator's next search ends or the auction house is closed, which unregisters
-- it) rather than risk sending over a search that is only slow.
local function AuctionatorSearching()
    local shopping = _G.AuctionatorShoppingFrame
    if F.Table(shopping) and shopping.searchRunning == true then return true end
    local internals = F.Table(_G.Auctionator) and F.Table(_G.Auctionator.AH) and _G.Auctionator.AH.Internals or nil
    local scan = F.Table(internals) and internals.searchScan or nil
    if not F.Has(scan, "IsEventRegistered") then return false end
    return scan:IsEventRegistered("COMMODITY_SEARCH_RESULTS_UPDATED") == true or scan:IsEventRegistered("ITEM_SEARCH_RESULTS_UPDATED") == true
        or (F.Has(scan, "GetScript") and scan:GetScript("OnUpdate") ~= nil)
end

-- Why nothing is sent now, or nil.
function R.Busy(api)
    if Now() - busyAt < R.QUIET then return "the auction house was just used" end
    if waiting and Now() - waiting.time < R.ANSWER then return "waiting for an answer" end
    if PlayerFrame() then return "buying or selling" end
    if AuctionatorSearching() then return "your search is running" end
    local queue = F.Table(_G.Auctionator) and F.Table(_G.Auctionator.AH) and _G.Auctionator.AH.Queue or nil
    if F.Table(queue) and F.Table(queue.queue) and #queue.queue > 0 then return "Auctionator has searches waiting" end
    local ok, ready = pcall(api.IsThrottledMessageSystemReady)
    if not (ok and ready == true) then return "the auction house is not ready" end
    return nil
end

-- The items whose listings the rows on the page need, top row first: the crate (not on the Held tab, it is already owned) and its cheapest bundle.
function R.Wants()
    local ui, list, seen = F.CratesUI, {}, {}
    local function Add(id)
        if id and not seen[id] then seen[id] = true; list[#list + 1] = id end
    end
    local held = ui.state and ui.state.bags
    for _, row in ipairs(ui.rows or {}) do
        local d = row.data
        if d and Shown(row) then
            if not held then Add(d.crate.id) end
            if d.best then Add(d.best.id) end
        end
    end
    return list
end

local function Due(id)
    if F.Depth.Levels(id) then return false end   -- (a fresh ladder is kept: nothing to ask)
    local last = asked[id]
    if not last then return true end
    if last.answered then return Now() - last.time >= F.Depth.TTL end   -- (its listings are old now)
    return last.tries < R.TRIES and Now() - last.time >= R.ANSWER
end

local function Note(id, answered)
    local last = asked[id]
    local tries = (last and not last.answered) and last.tries or 0
    asked[id] = { time = Now(), tries = tries + 1, answered = answered }
end

-- One look: sends at most one search. Returns the item asked for, or nil.
function R.Step()
    if not Open() then
        if R.frame then R.frame:Hide() end
        return nil
    end
    local api = Api()
    if not api then
        if not R.warned then
            R.warned = true
            F.Print("this client cannot be asked for listings: open an item's listing to fill in its Buy number.")
        end
        return nil
    end
    R.why = R.Busy(api)
    if R.why then return nil end
    for _, id in ipairs(R.Wants()) do
        if Due(id) then
            local key = api.MakeItemKey(id)
            if api.GetItemKeyInfo(key) then   -- (a search for an item the client has not loaded yet is ignored; asking for its info loads it)
                Note(id, false)
                waiting, busyAt = { id = id, time = Now() }, Now()
                R.sent = R.sent + 1
                api.SendSearchQuery(key, R.SORTS, false)
                return id
            end
        end
    end
    return nil
end

local function Safe(fn)
    local ok, problem = pcall(fn)
    if not ok then
        R.failed = true   -- (said once, then nothing more is sent)
        if R.frame then R.frame:Hide() end
        F.Print("stopped reading listings by itself: " .. tostring(problem))
    end
end

-- Looks every R.STEP while there is something to read for; the frame hides itself when the window or the auction house closes.
function R.Start()
    if R.failed or not (F.CratesUI and F.CratesUI.IsShown() == true) then return end   -- (R.Step also asks for the auction house)
    if not R.frame then
        R.frame = CreateFrame("Frame")
        R.frame:SetScript("OnUpdate", function(_, seconds)
            elapsed = elapsed + (seconds or 0)
            if elapsed < R.STEP then return end
            elapsed = 0
            Safe(R.Step)
        end)
    end
    R.frame:Show()
end

-- AUCTION_HOUSE_SHOW: a new visit asks again for what has no fresh ladder, after the auction house has settled.
function R.OnAuctionHouse()
    asked, waiting = {}, nil
    busyAt = Now()
    R.Start()
end

-- A request went to the auction house (ours or anyone's): the next one waits.
function R.OnSent()
    busyAt = Now()
end

-- Whether the answer for `id` is surely one this file asked for: not after R.ANSWER, nor with a frame up that may have asked itself.
function R.Mine(id)
    return waiting ~= nil and waiting.id == id and Now() - waiting.time < R.ANSWER and not PlayerFrame()
end

-- COMMODITY_SEARCH_RESULTS_UPDATED(itemID), after Core\Depth.lua has read it (`kept` = it had listings). An empty answer stays unanswered; a late
-- one still counts.
function R.OnListing(id, kept)
    if waiting and waiting.id == id then waiting = nil end
    local last = asked[id]
    if kept and last and not last.answered then
        last.answered = true
        R.answered = R.answered + 1
    end
end

function R.Status()
    return "read by itself: " .. R.sent .. " asked, " .. R.answered .. " answered" .. (R.why and (", waiting: " .. R.why) or "")
end
