-- Deffar Craftsman's Writ: what the writs and their goods really cost at the auction house. The same method as Deffar Profession Profit's
-- Luck\Bought.lua (FOR-0180, FOR-0194): when the game reports a purchase, the gold that just left the purse is charged to the item, kept as
-- lots (units and the unit price paid, used oldest first), so the Luck window's Paid figure is what the character really paid.
--
-- Commodity purchases: AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION(item, quantity). Single auctions (a writ, a piece of gear): the bid is
-- watched with hooksecurefunc(C_AuctionHouse, "PlaceBid") and AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID) says it went through. The purse is read
-- when the auction house opens and on every PLAYER_MONEY; each drop is kept with its time, and a purchase takes the unused drops of the previous
-- 2 seconds (the money may leave a moment before or after). Gold spent in those same seconds on something else is charged by mistake.
--
-- Only the items of a writ (the writ document and the goods it asks for) are kept; every other purchase is ignored.
-- Saved: F.db.bought[itemID] = { n = units bought, c = copper paid, p = last unit price, t = time }, F.db.lots[itemID] = { { q = units left,
-- p = unit price paid, t = time }, ... } oldest first.
-- Not confirmed for writs on Forever: that a writ is bought with PlaceBid (FOR-0194 declares the call, FOR-0180 saw the commodity event only).
local _, F = ...
local B = {}
F.Bought = B

B.EVENT = "AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION"
B.seen = 0           -- commodity purchase notifications seen
B.skipped = {}       -- reason -> count
B.drops, B.pending = {}, {}
B.claims = {}        -- single-auction purchases whose purse drop has not been seen yet: { amount, time }
local MAX = 2147483647
local LOOKBACK, FLUSH_DELAY, MAX_RETRIES = 2, 0.6, 3   -- seconds, seconds, tries
local retries, scheduled = 0, false

local function Skip(reason)
    B.skipped[reason] = (B.skipped[reason] or 0) + 1
    return nil, reason
end

local function Now()
    return type(time) == "function" and time() or 0
end

local function ClaimDrop(claim, drop)
    if drop.used or math.abs(drop.time - claim.time) > LOOKBACK + 3 then return end
    local paid = math.min(claim.amount, drop.amount)
    claim.amount, drop.amount = claim.amount - paid, drop.amount - paid
    if drop.amount == 0 then drop.used = true end
end

---------------------------------------------------------------------------
-- The purse
---------------------------------------------------------------------------

-- Copper the character holds, or nil when it cannot be read.
function B.Money()
    if type(GetMoney) ~= "function" then return nil end
    local money = GetMoney()
    if F.Number(money) and money >= 0 then return money end
    return nil
end

-- The purse at this moment becomes the starting point (the auction house just opened, or the addon loaded).
function B.Snapshot()
    B.baseline = B.Money()
end

-- PLAYER_MONEY: a drop since the last reading is remembered with its time; a rise just moves the starting point.
function B.OnMoney()
    local now = B.Money()
    if not now then return end
    if B.baseline and now < B.baseline then
        local at = GetTime()
        local drop = { time = at, amount = B.baseline - now }
        B.drops[#B.drops + 1] = drop
        -- the gold of a single-auction purchase (booked at its own price) is not also charged to the next commodity purchase
        for index = #B.claims, 1, -1 do
            local claim = B.claims[index]
            if at - claim.time > LOOKBACK + 3 then
                table.remove(B.claims, index)
            else
                ClaimDrop(claim, drop)
                if claim.amount == 0 then table.remove(B.claims, index) end
            end
        end
        while #B.drops > 0 and at - B.drops[1].time > 30 do table.remove(B.drops, 1) end
    end
    B.baseline = now
end

---------------------------------------------------------------------------
-- Which item
---------------------------------------------------------------------------

-- Every item a writ uses (the document and the goods) and every Waylaid Crate with the materials that fill one: { [itemID] = true }.
function B.Items()
    if B.items then return B.items end
    local set = {}
    for _, writ in ipairs(F.WRITS or {}) do
        set[writ.doc] = true
        for _, good in ipairs(writ.goods) do set[good.id] = true end
    end
    for _, crate in ipairs(F.CRATES or {}) do
        set[crate.id] = true
        for _, option in ipairs(crate.options) do set[option.id] = true end
    end
    B.items = set
    return set
end

-- An item ID, a link or a plain name -> the itemID of a writ item, or nil.
function B.Resolve(item)
    local items = B.Items()
    if type(item) == "number" then return items[item] and item or nil end
    if not F.String(item) then return nil end
    local id = tonumber(item:match("|Hitem:(%d+)"))
    if id then return items[id] and id or nil end
    local name = item:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%[", ""):gsub("%]$", ""):lower()
    for candidate in pairs(items) do
        local meta = F.ItemMeta(candidate)
        if meta.name and meta.name:lower() == name then return candidate end
    end
    return nil
end

---------------------------------------------------------------------------
-- Lots
---------------------------------------------------------------------------

local MAX_LOTS = 300

local function Lots(id, create)
    local db = F.db
    if not db then return nil end
    if type(db.lots) ~= "table" then
        if not create then return nil end
        db.lots = {}
    end
    local list = db.lots[id]
    if type(list) ~= "table" then
        if not create then return nil end
        list = {}
        db.lots[id] = list
    end
    return list
end

local function GoodLot(lot)
    return type(lot) == "table" and F.Number(lot.q) and lot.q > 0 and F.Number(lot.p) and lot.p >= 0
end

-- One purchase: `quantity` units at `unit` copper each, behind the lots already there (they are used oldest first).
function B.AddLot(id, quantity, unit)
    if not (F.Integer(quantity, 1, MAX) and F.Number(unit) and unit >= 0) then return end
    local list = Lots(id, true)
    if not list then return end
    local last = list[#list]
    if GoodLot(last) and math.abs(last.p - unit) < 0.5 then
        last.q = last.q + quantity   -- the same price as the newest lot: one lot
    else
        list[#list + 1] = { q = quantity, p = unit, t = Now() }
    end
    while #list > MAX_LOTS do
        local a, b = list[1], list[2]
        if GoodLot(a) and GoodLot(b) then
            a.p = (a.p * a.q + b.p * b.q) / (a.q + b.q)
            a.q = a.q + b.q
            table.remove(list, 2)
        else
            table.remove(list, 1)
        end
    end
end

-- How many units the lots hold.
function B.LotUnits(id)
    local list = Lots(id, false)
    local units = 0
    for _, lot in ipairs(list or {}) do
        if GoodLot(lot) then units = units + lot.q end
    end
    return units
end

-- Uses `quantity` units from the oldest lots. Returns the copper those units were bought for, how many came from lots, and how many
-- were not covered by any lot (the caller prices those at market).
function B.Take(id, quantity)
    local list = Lots(id, false)
    local copper, taken = 0, 0
    local left = quantity
    while list and left > 0 and #list > 0 do
        local lot = list[1]
        if not GoodLot(lot) then
            table.remove(list, 1)
        else
            local n = math.min(lot.q, left)
            copper, taken, left = copper + n * lot.p, taken + n, left - n
            lot.q = lot.q - n
            if lot.q <= 0 then table.remove(list, 1) end
        end
    end
    return copper, taken, left
end

function B.Record(id, quantity, copper)
    local db = F.db
    if not db then return end
    if type(db.bought) ~= "table" then db.bought = {} end
    local entry = db.bought[id]
    if type(entry) ~= "table" then entry = {}; db.bought[id] = entry end
    local n = F.Integer(entry.n, 0, MAX) and entry.n or 0
    local c = (F.Number(entry.c) and entry.c >= 0) and entry.c or 0
    entry.n, entry.c, entry.p, entry.t = n + quantity, c + copper, copper / quantity, Now()
    B.AddLot(id, quantity, copper / quantity)
    if F.CrateLuck then F.CrateLuck.OnBought(id, quantity, copper) end   -- (a crate or a crate material: the Crates books count the purchase too)
    if F.BuyFill then F.BuyFill.OnPaid(id, quantity, copper) end   -- (the real price comes off the Crates window's Budget)
    B.last = { id = id, quantity = quantity, copper = copper, time = GetTime() }
end

-- The average unit price paid for an item and how many units that covers; nil when nothing was tracked.
function B.Average(id)
    local entry = F.db and type(F.db.bought) == "table" and F.db.bought[id]
    if type(entry) == "table" and F.Integer(entry.n, 1, MAX) and F.Number(entry.c) and entry.c >= 0 then
        return entry.c / entry.n, entry.n
    end
    return nil
end

local function Schedule(delay)
    if scheduled then return end
    scheduled = true
    C_Timer.After(delay, function()
        scheduled = false
        B.Flush()
    end)
end

-- The gold of a purchase that was booked at its own price: the unused drop of that amount (just before or just after this) is marked used.
function B.Claim(amount)
    local now = GetTime()
    for index = #B.claims, 1, -1 do
        if now - B.claims[index].time > LOOKBACK + 3 then table.remove(B.claims, index) end   -- (a claim nothing matched expires)
    end
    local claim = { amount = amount, time = now }
    for _, drop in ipairs(B.drops) do
        ClaimDrop(claim, drop)
        if claim.amount == 0 then return end
    end
    B.claims[#B.claims + 1] = claim
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(LOOKBACK + 3, function()
            if GetTime() - claim.time < LOOKBACK + 3 then return end
            for index, pending in ipairs(B.claims) do
                if pending == claim then table.remove(B.claims, index); return end
            end
        end)
    end
end

-- Charges the pending purchases with the unused gold drops from just before the first of them.
function B.Flush()
    if #B.pending == 0 then return end
    -- A known bid can complete after the purse event. Do not assign its spend to commodities while that outcome is unresolved.
    local waiting = false
    for id, bid in pairs(B.bids or {}) do
        if GetTime() - bid.time <= LOOKBACK + 3 then waiting = true
        else B.bids[id], B.uncertain = nil, true end
    end
    if waiting then Schedule(FLUSH_DELAY); return end
    if B.uncertain then
        B.uncertain = nil
        for _, drop in ipairs(B.drops) do drop.used = true end
        B.pending = {}
        F.Print("purchase cost unclear after an unconfirmed bid: no commodity price saved.")
        return
    end
    local from = B.pending[1].time - LOOKBACK
    local spend, used = 0, {}
    for _, drop in ipairs(B.drops) do
        if not drop.used and drop.time >= from then spend = spend + drop.amount; used[#used + 1] = drop end
    end
    if spend <= 0 then
        retries = retries + 1
        if retries <= MAX_RETRIES then Schedule(FLUSH_DELAY) return end   -- the purse may not have updated yet
        retries = 0
        B.skipped.nomoney = (B.skipped.nomoney or 0) + #B.pending
        B.pending = {}
        return
    end
    retries = 0
    for _, drop in ipairs(used) do drop.used = true end
    local weights, total = {}, 0
    for index, line in ipairs(B.pending) do
        weights[index] = line.quantity * ((F.Prices and F.Prices.Price(line.id)) or 1)
        total = total + weights[index]
    end
    for index, line in ipairs(B.pending) do B.Record(line.id, line.quantity, spend * weights[index] / total) end
    B.pending = {}
    if F.UI and F.UI.RefreshSoon then F.UI.RefreshSoon() end
end

-- AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION(item, quantity). When the item is one of a writ's it is queued and charged a moment later
-- (Flush), once the purse has updated. Returns true when queued.
function B.OnPurchase(item, quantity)
    if not F.Integer(quantity, 1, MAX) then return nil end
    B.seen = B.seen + 1
    local id = B.Resolve(item)
    if not id then return Skip("notawrititem") end
    B.pending[#B.pending + 1] = { time = GetTime(), id = id, quantity = quantity }
    Schedule(FLUSH_DELAY)
    return true
end

---------------------------------------------------------------------------
-- Single auctions (the writ itself, gear). The bid is watched with hooksecurefunc(C_AuctionHouse.PlaceBid) (an addon cannot call it) and
-- AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID) says it went through (FOR-0194; not yet seen on Forever for a writ). The item is read from
-- C_AuctionHouse.GetAuctionInfoByID(auctionID) when the bid is placed.
---------------------------------------------------------------------------

B.bids = {}          -- [auctionID] = { id, amount }: bids placed, until the purchase is reported
B.bidsSeen, B.bidsRecorded = 0, 0   -- for /dcw status

function B.OnBid(auctionID, amount)
    if not (F.Integer(auctionID, 1, MAX) and F.Number(amount) and amount > 0) then return end
    B.bidsSeen = B.bidsSeen + 1
    local api = _G.C_AuctionHouse
    local info = F.Has(api, "GetAuctionInfoByID") and api.GetAuctionInfoByID(auctionID) or nil
    local id = F.Table(info) and F.Table(info.itemKey) and info.itemKey.itemID or nil
    if not F.Integer(id, 1, MAX) and F.Table(info) and F.String(info.itemLink) then id = tonumber(info.itemLink:match("|Hitem:(%d+)")) end
    if not F.Integer(id, 1, MAX) then return Skip("nobiditem") end
    if not B.Items()[id] then return Skip("notawrititem") end
    B.bids[auctionID] = { id = id, amount = amount, time = GetTime() }
end

-- AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID): the bid that was placed went through (a buyout): what was paid is the price of one.
function B.OnPurchaseCompleted(auctionID)
    local bid = B.bids[auctionID]
    if not bid then return nil end
    B.bids[auctionID] = nil
    B.Record(bid.id, 1, bid.amount)
    B.bidsRecorded = B.bidsRecorded + 1
    B.Claim(bid.amount)
    if F.UI and F.UI.RefreshSoon then F.UI.RefreshSoon() end
    return bid.id
end

local bidsHooked = false
function B.HookBids()
    if bidsHooked then return true end
    local api = _G.C_AuctionHouse
    if not (F.Has(api, "PlaceBid") and type(hooksecurefunc) == "function") then return false end
    hooksecurefunc(api, "PlaceBid", function(auctionID, amount) B.OnBid(auctionID, amount) end)
    bidsHooked = true
    return true
end

-- /dcw paid [item link] 40s x3: adds purchases made before they were tracked (price of one, how many).
function B.Paid(link, copper, count)
    local id = F.String(link) and tonumber(link:match("|Hitem:(%d+)")) or nil
    if not (F.Integer(id, 1, MAX) and F.Number(copper) and copper > 0 and F.Integer(count, 1, 100000)) then return nil end
    B.Record(id, count, copper * count)
    return id
end

-- "40s", "1g 20s", "2g50s5c", a bare number is copper -> copper, or nil.
function B.ParseMoney(text)
    if not F.String(text) then return nil end
    local total, found = 0, false
    for amount, unit in text:gmatch("(%d+)%s*([gsc])") do
        total = total + tonumber(amount) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
        found = true
    end
    if found then return total end
    return tonumber(text:match("^%s*(%d+)%s*$"))
end
