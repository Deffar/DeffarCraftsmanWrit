-- Deffar Craftsman's Writ: the Crates books (the Crates Luck window, CrateLuckUI.lua, reads them). What the Waylaid Crates cost the character and what
-- the Merchant's Favor of each was worth: the same bookkeeping as the writs' (Core\Luck.lua), without the Coin Pouches (a crate gives a fixed number of
-- Favor, there is no luck in it).
--
-- Two things are booked:
--   * every purchase of a crate or of one of the materials that fill one (B.Record in Bought.lua calls CL.OnBought): units bought and copper paid;
--   * every FILL: a crate leaving the bags together with the materials of one of its bundles (BAG_UPDATE_DELAYED: the carried count of the crate
--     down by d and of a bundle's item down by d x its quantity). The cost is taken from the lots Bought.lua kept (the real price paid, oldest
--     first) and priced at the market where no lot is left, as a writ's hand-in is (L.Cost). The coins are the crate's Merchant's Favor
--     (Data\Crates.lua). HYPOTHESIS (FOR-0234): that filling a crate takes the crate and the bundle out of the bags in one bag update; /dcw cratedebug
--     prints every look at the bags and every booking.
--
-- Saved (optional fields of DeffarCraftsmansWritDB, schema 1): F.db.crateLuck[key] (lifetime, account-wide) and F.db.chars[character].crateLuck[key];
-- the session is memory only. key = a crate's item id, or 0 for the materials (units and copper bought, no fills). A stat is
-- { n = crates filled, s = copper paid for the fills, r = units at the real price, m = units at the market price, u = units with no price,
-- c = Merchant's Favor those fills gave, g = the silver the hand-ins pay for them (copper, F.CRATE_REFUND_PER_COIN a point), b = units bought, bs = copper paid for them }.
local _, F = ...
local CL = {}
F.CrateLuck = CL

local FIELDS = { "n", "s", "r", "m", "u", "c", "g", "b", "bs" }

CL.session = {}
CL.counts = nil
CL.debug = false

local function Say(text)
    if CL.debug then F.Print("crates: " .. text) end
end

---------------------------------------------------------------------------
-- The stores
---------------------------------------------------------------------------

function CL.Store(scope)
    if scope == "session" then return CL.session end
    local db = F.db
    if not db then return nil end
    if scope == "life" then
        if type(db.crateLuck) ~= "table" then db.crateLuck = {} end
        return db.crateLuck
    end
    local char = F.Luck.Char()
    if not char then return nil end
    if type(char.crateLuck) ~= "table" then char.crateLuck = {} end
    return char.crateLuck
end

local function Blank()
    return { n = 0, s = 0, r = 0, m = 0, u = 0, c = 0, g = 0, b = 0, bs = 0 }
end

local function Clean(stat)
    local out = Blank()
    if type(stat) == "table" then
        for _, field in ipairs(FIELDS) do
            if F.Number(stat[field]) and stat[field] >= 0 then out[field] = stat[field] end
        end
    end
    return out
end

-- Adds `delta` ({ field = amount }) to the stat of `key` in the session, this character's and the lifetime books.
local function Book(key, delta)
    for _, scope in ipairs(F.Luck.SCOPE_ORDER) do
        local store = CL.Store(scope)
        if store then
            local stat = store[key]
            if type(stat) ~= "table" then stat = Blank(); store[key] = stat end
            for field, amount in pairs(delta) do stat[field] = (F.Number(stat[field]) and stat[field] or 0) + amount end
        end
    end
end

local byCrate, materials
local function Index()
    if byCrate then return end
    byCrate, materials = {}, {}
    for _, crate in ipairs(F.CRATES or {}) do
        byCrate[crate.id] = crate
        for _, option in ipairs(crate.options) do materials[option.id] = true end
    end
end

function CL.CrateByID(id)
    Index()
    return byCrate[id]
end

local function Changed()
    if F.CrateLuckUI and F.CrateLuckUI.RefreshSoon then F.CrateLuckUI.RefreshSoon() end
end

---------------------------------------------------------------------------
-- Purchases
---------------------------------------------------------------------------

-- Bought.lua booked `quantity` units of `id` for `copper`: a crate is booked on its own row, a material on the Materials row.
function CL.OnBought(id, quantity, copper)
    Index()
    if not (F.Number(quantity) and quantity > 0 and F.Number(copper) and copper >= 0) then return end
    local key = byCrate[id] and id or (materials[id] and 0 or nil)
    if not key then return end
    Book(key, { b = quantity, bs = copper })
    Say(string.format("bought %d x %s for %s (row %d)", quantity, F.ItemName(id), F.Money(math.floor(copper + 0.5)), key))
    Changed()
end

---------------------------------------------------------------------------
-- Fills
---------------------------------------------------------------------------

-- What `count` crates filled with `option` cost: copper, units at the real price, at the market price, with no price.
local function Cost(crate, option, count)
    local spent, real, market, unpriced = 0, 0, 0, 0
    for _, item in ipairs({ { id = crate.id, qty = count }, { id = option.id, qty = option.qty * count } }) do
        local copper, taken, left = F.Bought.Take(item.id, item.qty)
        spent, real = spent + copper, real + taken
        if left > 0 then
            local price = F.Prices.Price(item.id)
            if price then spent, market = spent + price * left, market + left else unpriced = unpriced + left end
        end
    end
    return spent, real, market, unpriced
end

-- `count` crates were filled with `option`.
function CL.RecordFill(crate, option, count)
    local spent, real, market, unpriced = Cost(crate, option, count)
    local favor = F.CRATE_FAVOR and F.CRATE_FAVOR[crate.quality or 1] and F.CRATE_FAVOR[crate.quality or 1][crate.rank] or 0
    Book(crate.id, { n = count, s = spent, r = real, m = market, u = unpriced, c = favor * count, g = favor * count * (F.CRATE_REFUND_PER_COIN or 0) })
    Say(string.format("filled %d x %s with %d x %s: paid %s (%d real, %d market, %d unpriced units), %d Favor", count, crate.name, option.qty * count,
        option.name, F.Money(math.floor(spent + 0.5)), real, market, unpriced, favor * count))
    if F.CratesUI and F.CratesUI.RefreshSoon then F.CratesUI.RefreshSoon() end
    Changed()
end

-- Windows in which items leave the bags for another reason than a fill (stored, traded, mailed, sold, posted): no fill is booked while one is up.
local ELSEWHERE = { "BankFrame", "TradeFrame", "MerchantFrame", "MailFrame", "SendMailFrame", "AuctionHouseFrame", "GuildBankFrame", "VoidStorageFrame" }
local watched = setmetatable({}, { __mode = "k" })
local function Rebase() CL.counts = nil end
local function ItemsMoveElsewhere()
    local changed, shown = false, false
    for _, name in ipairs(ELSEWHERE) do
        local window = _G[name]
        if F.Table(window) then
            if not watched[window] then
                if not F.Has(window, "HookScript") then
                    if not CL.warnedWindow then
                        CL.warnedWindow = true
                        F.Print("crate fill tracking paused: an item-moving window cannot be watched.")
                    end
                    return true
                end
                window:HookScript("OnShow", Rebase)
                window:HookScript("OnHide", Rebase)
                watched[window], changed = true, true
            end
            if F.Has(window, "IsShown") and window:IsShown() then shown = true end
        end
    end
    return changed or shown
end

-- BAG_UPDATE_DELAYED: a crate that left the bags with a whole bundle of its materials is a fill. The first look only learns the counts; a look at
-- which any count is unreadable is not used at all (the last good look stays), and a look while another window moves items books nothing. A
-- material that left is given to one crate only.
function CL.OnBags()
    Index()
    -- A newly loaded or just-closed context breaks the comparison, including a bag event delivered after its OnHide.
    local elsewhere = ItemsMoveElsewhere()
    local now = {}
    for id in pairs(byCrate) do
        now[id] = F.OwnedKnown(id)
        if now[id] == nil then Say("a count could not be read: this look is skipped"); return end
    end
    for id in pairs(materials) do
        now[id] = F.OwnedKnown(id)
        if now[id] == nil then Say("a count could not be read: this look is skipped"); return end
    end
    local before = CL.counts
    CL.counts = now
    if not before then return end
    if elsewhere then Say("an item-moving window changed: nothing booked"); return end
    local ids = {}
    for id in pairs(byCrate) do ids[#ids + 1] = id end
    table.sort(ids)
    local taken = {}   -- [material id] = units already given to a crate in this look
    for _, id in ipairs(ids) do
        local crate = byCrate[id]
        local gone = (before[id] or 0) - (now[id] or 0)
        if gone >= 1 then
            local matched
            for _, option in ipairs(crate.options) do
                local lost = (before[option.id] or 0) - (now[option.id] or 0) - (taken[option.id] or 0)
                if lost >= option.qty * gone then matched = option; break end
            end
            if matched then
                taken[matched.id] = (taken[matched.id] or 0) + matched.qty * gone
                CL.RecordFill(crate, matched, gone)
            else
                Say("a " .. crate.name .. " left the bags without a bundle of its materials: not a fill")
            end
        end
    end
end

---------------------------------------------------------------------------
-- What the window reads
---------------------------------------------------------------------------

-- The rows of a scope: { key, crate, name, rank, stat }, the crates with anything booked, and the Materials row when something was bought;
-- `rank` (1-4, nil: all) keeps one rank's (the Materials row belongs to All).
function CL.Rows(scope, rank)
    Index()
    local store = CL.Store(scope) or {}
    local rows = {}
    for key, raw in pairs(store) do
        local stat = Clean(raw)
        local crate = F.Number(key) and byCrate[key] or nil
        if crate and (rank == nil or crate.rank == rank) and (stat.n > 0 or stat.b > 0) then
            rows[#rows + 1] = { key = key, crate = crate, name = (crate.name or ""):gsub("^Waylaid Crate: ", ""), rank = crate.rank, stat = stat }
        elseif key == 0 and rank == nil and stat.b > 0 then
            rows[#rows + 1] = { key = 0, name = "Materials bought", stat = stat }
        end
    end
    return rows
end

-- The sum of the stats of `rows`.
function CL.Total(rows)
    local total = Blank()
    for _, row in ipairs(rows) do
        for _, field in ipairs(FIELDS) do total[field] = total[field] + row.stat[field] end
    end
    return total
end

function CL.ResetSession()
    CL.session = {}
end

-- Starts again: the last look at the bags (a test or a reload begins with the bags as they are).
function CL.Start()
    CL.counts = nil
    byCrate, materials = nil, nil
end
