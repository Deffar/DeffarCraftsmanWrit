-- Deffar Craftsman's Writ: the auction house's listings of the crates and their materials, as the game reports them. A crate and what fills it are
-- commodities, sold in stacks at a ladder of prices (so many units at this price, so many at the next): the cheapest unit is not the price of the
-- hundredth. Whenever the game says it has the listings of an item (COMMODITY_SEARCH_RESULTS_UPDATED(itemID), which also fires after every purchase,
-- FOR-0182), the ladder is kept here; the crate window then prices from the cheapest listing that is left, so a purchase shows at once, and works out
-- how many crates are worth buying before the cost of a coin passes the next crate's (Core\Crates.lua `Plan`).
-- Every game call is a HYPOTHESIS on Forever (FOR-0182 for the listings, FOR-0234 for this use): checked, quiet when missing, and the price of
-- Auctionator or TSM is used for an item with no ladder. Same reading as Deffar Profession Profit's `F.CommodityDepth`, kept as its own copy.
local _, F = ...
local D = {}
F.Depth = D

D.ladders = {}     -- [itemID] = { levels = { { quantity, price } } cheapest first, time = seconds }
D.gen = {}         -- [itemID] = a counter that goes up at every kept answer (a late retry of an empty answer must not undo a newer one)
D.pending = {}     -- [itemID] = { { quantity, time, won } }: purchases confirmed whose new listings have not arrived yet
D.TTL = 900        -- seconds a ladder is trusted (other players buy and sell while the window stays open)
D.WAIT = 2.5       -- seconds to wait for the game's own new listings after a purchase went through before taking the bought units off the ladder
D.GIVE_UP = 15     -- seconds after which a confirmed purchase that was never announced (it failed or was cancelled) is forgotten
D.EMPTY_WAIT = 1.5 -- seconds an empty answer is given to fill in before the item counts as sold out

local function After(seconds, fn)
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(seconds, fn) else fn() end
end

local function Now()
    return type(GetTime) == "function" and GetTime() or 0
end

-- The items worth keeping a ladder for: the crates and everything that fills one.
local wanted
function D.Wanted(id)
    if not wanted then
        wanted = {}
        for _, crate in ipairs(F.CRATES or {}) do
            wanted[crate.id] = true
            for _, option in ipairs(crate.options) do wanted[option.id] = true end
        end
    end
    return wanted[id] == true
end

-- The listings the game holds for a commodity now: { { quantity, price } } cheapest first, or nil and why.
function D.Read(id)
    local api = _G.C_AuctionHouse
    if not (F.Has(api, "GetNumCommoditySearchResults") and F.Has(api, "GetCommoditySearchResultInfo")) then return nil, "api" end
    local ok, count = pcall(api.GetNumCommoditySearchResults, id)
    if not (ok and F.Integer(count, 0, 100000)) then return nil, "count" end
    local levels = {}
    for index = 1, count do
        local good, info = pcall(api.GetCommoditySearchResultInfo, id, index)
        if good and F.Table(info) and F.Integer(info.quantity, 1, 2147483647) and F.Number(info.unitPrice) and info.unitPrice > 0 then
            levels[#levels + 1] = { quantity = info.quantity, price = info.unitPrice }
        else
            return nil, "partial"
        end
    end
    if #levels == 0 then return nil, "empty" end
    table.sort(levels, function(a, b) return a.price < b.price end)
    return levels
end

local function Changed()
    if F.CratesUI and F.CratesUI.RefreshSoon then F.CratesUI.RefreshSoon() end
end

-- A search at the auction house (the [A] button, or any listing the game reports) settles in pieces: the game's listings arrive, then Auctionator or TSM
-- write the price they saw, a moment later. Every window that shows prices looks again at these seconds after a search, so the new price shows without
-- waiting for something else to refresh the window. Several answers in one second count as one search.
D.FOLLOW = { 1, 2, 4, 8, 15, 30 }
function D.Watch()
    local now = Now()
    if D.watchedAt and now - D.watchedAt < 1 then return end
    D.watchedAt = now
    for _, seconds in ipairs(D.FOLLOW) do
        After(seconds, function()
            Changed()
            if F.UI and F.UI.RefreshSoon then F.UI.RefreshSoon() end
        end)
    end
end

-- Forgets the purchases of an item that were announced as won (the listings now held already show them); requests still waiting for their
-- announcement stay.
function D.DropWon(id)
    local list = D.pending[id]
    if not list then return end
    for index = #list, 1, -1 do
        if list[index].won then table.remove(list, index) end
    end
end

-- COMMODITY_SEARCH_RESULTS_UPDATED(itemID): keeps the new ladder of a crate or one of its materials. An empty answer (the game clears the list
-- before it fills it) keeps the old ladder for a moment; when it is still empty after D.EMPTY_WAIT seconds the item is sold out and the ladder goes
-- (so no price stays "live" for listings that are gone). Returns true when a ladder was kept.
D.seen, D.seenWanted, D.lastWhy = 0, 0, nil   -- how many answers the game gave, how many were about a crate or a material, why the last one kept nothing
function D.Capture(id, quiet)   -- quiet: Core\Reader.lua asked, so no price addon is about to write a price to look for again
    D.seen = D.seen + 1
    if not quiet then D.Watch() end
    if not (F.Integer(id, 1, 2147483647) and D.Wanted(id)) then return false end
    D.seenWanted = D.seenWanted + 1
    local levels, why = D.Read(id)
    D.lastWhy = levels and nil or why
    if not levels then
        if why == "empty" and D.ladders[id] then
            local mine = (D.gen[id] or 0) + 1
            D.gen[id] = mine
            After(D.EMPTY_WAIT, function()
                if D.gen[id] ~= mine then return end   -- (a newer answer came in: this one is out of date)
                local again, reason = D.Read(id)
                if again then
                    D.ladders[id] = { levels = again, time = Now() }
                elseif reason == "empty" then
                    D.ladders[id] = nil
                else
                    D.lastWhy = reason
                    return
                end
                D.DropWon(id)
                Changed()
            end)
        end
        return false
    end
    D.gen[id] = (D.gen[id] or 0) + 1
    D.ladders[id] = { levels = levels, time = Now() }
    D.DropWon(id)   -- (these are the listings after the purchases that went through: nothing to take off by hand)
    Changed()
    return true
end

-- The ladder of an item while it is fresh, else nil.
function D.Levels(id)
    local ladder = D.ladders[id]
    if not ladder or Now() - ladder.time > D.TTL then return nil end
    return ladder.levels
end

-- The price of the cheapest unit still listed (copper), or nil without a fresh ladder. F.Prices.Lookup puts this before the price addons' figure.
function D.Cheapest(id)
    local levels = D.Levels(id)
    return levels and levels[1] and levels[1].price or nil
end

-- Takes `quantity` units off the cheapest end of an item's ladder (what a purchase used up).
function D.Consume(id, quantity)
    local ladder = D.ladders[id]
    if not (ladder and F.Integer(quantity, 1, 2147483647)) then return end
    local left, levels = quantity, ladder.levels
    while left > 0 and levels[1] do
        if levels[1].quantity > left then
            levels[1].quantity = levels[1].quantity - left
            left = 0
        else
            left = left - levels[1].quantity
            table.remove(levels, 1)
        end
    end
    if #levels == 0 then D.ladders[id] = nil end
end

-- What the cheapest `quantity` units on an item's ladder cost, or nil when the ladder is unknown or holds fewer.
function D.Cost(id, quantity)
    local ladder = D.ladders[id]
    if not ladder then return nil end
    local left, cost = quantity, 0
    for _, level in ipairs(ladder.levels) do
        local units = math.min(left, level.quantity)
        cost, left = cost + units * level.price, left - units
        if left == 0 then return cost end
    end
    return nil
end

-- ConfirmCommoditiesPurchase(itemID, quantity): a purchase was asked for. It is only a request: the units leave the ladder when the game announces the
-- purchase (AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION, D.OnWon) and its own fresh listings have not come within D.WAIT seconds (D.Capture then
-- replaces the ladder instead). A request that is never announced is forgotten after D.GIVE_UP seconds and changes nothing. Several requests for one
-- item at once are kept apart.
function D.OnConfirm(id, quantity)
    if not (F.Integer(id, 1, 2147483647) and D.Wanted(id) and F.Integer(quantity, 1, 2147483647)) then return end
    local list = D.pending[id]
    if not list then list = {}; D.pending[id] = list end
    local mine = { quantity = quantity, time = Now(), won = false, cost = D.Cost(id, quantity) }
    list[#list + 1] = mine
    if F.BuyFill then F.BuyFill.OnConfirm(id) end
    After(D.GIVE_UP, function()
        local now = D.pending[id]
        if not now or mine.won then return end
        for index, entry in ipairs(now) do
            if entry == mine then table.remove(now, index); break end
        end
    end)
end

-- AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION(item, quantity): the item is a plain name (FOR-0180) or a link. The oldest request of that item and
-- quantity that was not announced yet went through: after D.WAIT seconds, unless the game's own new listings came first, its units come off the ladder.
function D.OnWon(item, quantity)
    if not F.Integer(quantity, 1, 2147483647) then return end
    local linked = F.String(item) and tonumber(item:match("|Hitem:(%d+)")) or nil
    for id, list in pairs(D.pending) do
        if linked == id or (not linked and F.String(item) and F.ItemName(id) == item) then
            for _, mine in ipairs(list) do
                if not mine.won and mine.quantity == quantity then
                    mine.won = true
                    if F.BuyFill then F.BuyFill.OnWon(id, quantity, mine.cost) end
                    After(D.WAIT, function()
                        local now = D.pending[id]
                        if not now then return end   -- (the game's own listings came: nothing to take off by hand)
                        for index, entry in ipairs(now) do
                            if entry == mine then
                                table.remove(now, index)
                                D.Consume(id, quantity)
                                Changed()
                                return
                            end
                        end
                    end)
                    return
                end
            end
        end
    end
end

local hooked = false
function D.Hook()
    if hooked then return true end
    local api = _G.C_AuctionHouse
    if not (F.Has(api, "ConfirmCommoditiesPurchase") and type(hooksecurefunc) == "function") then return false end
    hooksecurefunc(api, "ConfirmCommoditiesPurchase", function(item, quantity) D.OnConfirm(item, quantity) end)
    hooked = true
    return true
end

-- What /dcw depth prints: what the client answers and what has been kept, so the next person to read the ledger can see it.
function D.Dump()
    local api = _G.C_AuctionHouse
    F.Print("C_AuctionHouse.GetNumCommoditySearchResults: " .. (F.Has(api, "GetNumCommoditySearchResults") and "there" or "missing")
        .. ", GetCommoditySearchResultInfo: " .. (F.Has(api, "GetCommoditySearchResultInfo") and "there" or "missing")
        .. ", ConfirmCommoditiesPurchase hooked: " .. tostring(hooked))
    F.Print(string.format("listing answers seen: %d (%d about a crate or a material), the last one that kept nothing said: %s", D.seen, D.seenWanted, tostring(D.lastWhy)))
    local n = 0
    for id, ladder in pairs(D.ladders) do
        n = n + 1
        local units = 0
        for _, level in ipairs(ladder.levels) do units = units + level.quantity end
        F.Print(string.format("%s: %d levels, %d units, cheapest %s, %ds ago", F.ItemName(id), #ladder.levels, units,
            F.Money(ladder.levels[1].price), math.floor(Now() - ladder.time)))
    end
    if n == 0 then F.Print("no listings kept yet: open a crate's listing at the auction house (click it in the results), then its material, and try again.") end
end
