-- Deffar Craftsman's Writ: the Waylaid Crates. A crate (a world drop, cheap at the auction house) is filled with ANY ONE of the bundles its tooltip
-- lists (so many of one item) and handed in for Merchant's Favor, a number that depends on the crate's quality and rank (Data\Crates.lua). This file works
-- out what filling one costs at the auction house: the crate itself plus its cheapest bundle, and what a point of Favor costs. Plain functions: the
-- price lookup is passed in, so nothing here reads the game (as Calc.lua).
local _, F = ...
local C = {}
F.Crates = C

-- What one bundle costs: { id, qty, name, unit = copper|nil, total = copper|nil }.
local function Priced(option, price)
    local unit = price(option.id)
    return { id = option.id, qty = option.qty, name = option.name, unit = unit, total = unit and unit * option.qty or nil }
end

-- The figures of one crate. `price(id)` gives one item's price in copper or nil. Returns
--   { crate, name, rank, level, kind, favor, price = copper|nil (the crate itself), options = { priced bundles, cheapest first (unpriced last) },
--     best = the cheapest priced bundle, or the first one when none has a price, guess = true when none has a price,
--     mats = copper|nil (the best bundle), total = copper|nil, refund = the silver the hand-in pays (copper), net = total - refund|nil (can be below 0),
--     perCoin = copper per Favor after the refund|nil (below 0 when the hand-in pays more than the crate and bundle cost), search = what the [A] / [T] button looks for }
-- `total` and `perCoin` are nil unless the crate AND its best bundle have a price: a partial sum would look like a bargain (as Calc.Evaluate).
function C.Evaluate(crate, price)
    local options = {}
    for index, option in ipairs(crate.options) do
        local priced = Priced(option, price)
        priced.index = index
        options[#options + 1] = priced
    end
    table.sort(options, function(a, b)
        if (a.total ~= nil) ~= (b.total ~= nil) then return a.total ~= nil end
        if a.total ~= b.total then return a.total < b.total end
        return a.index < b.index
    end)
    local best = options[1]
    local own = price(crate.id)
    local table_ = F.CRATE_FAVOR and F.CRATE_FAVOR[crate.quality or 1] or nil   -- (the Favor depends on the crate's quality, white or green, and its rank)
    local favor = table_ and table_[crate.rank] or nil
    local mats = best and best.total or nil
    local total = (own and mats) and (own + mats) or nil
    -- the hand-in pays silver too (50 copper a point of Favor, GD-0014): the crate costs that much less. `perCoin` is what a point of Favor costs after it,
    -- or the full price when the Crates window's "Include silver reward" is unticked (F.db.crateSilver): `refund` is what is taken off, `silver` what is paid.
    local silver = favor and favor * (F.CRATE_REFUND_PER_COIN or 0) or 0
    local refund = (F.db and F.db.crateSilver == false) and 0 or silver
    local row = {
        crate = crate, name = crate.name, rank = crate.rank, level = crate.level, kind = crate.kind, favor = favor,
        price = own, options = options, best = best, guess = best ~= nil and best.total == nil, mats = mats, total = total,
        silver = silver, refund = refund, net = total and (total - refund) or nil,
        perCoin = (total and favor and favor > 0) and (total - refund) / favor or nil,
    }
    -- what the button searches for: the crate (one), then the chosen bundle (its quantity). A search entry as Shopping.lua takes it.
    row.search = {
        key = crate.id, listName = crate.name,
        terms = {
            { id = crate.id, name = F.ItemName(crate.id, crate.name), need = 1 },
            best and { id = best.id, name = F.ItemName(best.id, best.name), need = best.qty } or nil,
        },
    }
    return row
end

-- Every crate (of one rank, or all of them when `rank` is nil), evaluated.
function C.Rows(price, rank)
    local rows = {}
    for _, crate in ipairs(F.CRATES or {}) do
        if rank == nil or crate.rank == rank then rows[#rows + 1] = C.Evaluate(crate, price) end
    end
    return rows
end

-- The crates carried (the Crates window's In bags tab), evaluated as already owned: the crate costs nothing now, so `total` is the bundle alone and `perCoin`
-- is what a point of Favor costs from here (the bundle less the silver back; below 0 when the hand-in pays more). `owned(id)` gives the count carried
-- (0 when none or unreadable); `bags(id)` the count in the bags alone, so `row.bank` is how many are in the bank. `row.held` is the count; the button looks for the bundles of all of them (less what is carried of the bundle), not the crate.
function C.Held(price, owned, bags)
    local rows = {}
    for _, crate in ipairs(F.CRATES or {}) do
        local count = owned and owned(crate.id) or 0
        if count > 0 then
            local row = C.Evaluate(crate, function(id) if id == crate.id then return 0 end return price(id) end)
            row.held = count
            row.bank = bags and math.max(0, count - bags(crate.id)) or 0
            if row.best then
                local need = row.best.qty * count
                local have = owned and owned(row.best.id) or 0
                need = math.max(0, need - have)
                row.search.terms = need > 0 and { { id = row.best.id, name = F.ItemName(row.best.id, row.best.name), need = need } } or {}
            else
                row.search.terms[1].need = count
            end
            rows[#rows + 1] = row
        end
    end
    return rows
end

-- The Merchant's Favor the sealed crates held are worth once handed in: { total, list = { { id, count, favor (one), quality, rank } } }. `held(id)` gives the
-- count carried (bags, bank, mail) or nil/0.
function C.Pending(held)
    local total, list = 0, {}
    for _, sealed in ipairs(F.SEALED_CRATES or {}) do
        local count = held and held(sealed.id) or 0
        local table_ = F.CRATE_FAVOR and F.CRATE_FAVOR[sealed.quality]
        local favor = table_ and table_[sealed.rank] or nil
        if F.Integer(count, 1, 1000000) and favor then
            total = total + count * favor
            list[#list + 1] = { id = sealed.id, count = count, favor = favor, quality = sealed.quality, rank = sealed.rank }
        end
    end
    return total, list
end

-- What the crates carried that are not filled yet would add once filled and handed in: { total, list = { { id, count, favor (one) } } }, as C.Pending.
function C.Unfilled(held)
    local total, list = 0, {}
    for _, crate in ipairs(F.CRATES or {}) do
        local count = held and held(crate.id) or 0
        local table_ = F.CRATE_FAVOR and F.CRATE_FAVOR[crate.quality or 1]
        local favor = table_ and table_[crate.rank] or nil
        if F.Integer(count, 1, 1000000) and favor then
            total = total + count * favor
            list[#list + 1] = { id = crate.id, count = count, favor = favor }
        end
    end
    return total, list
end

-- The cost of the next `count` units of a ladder ({ { quantity, price } } cheapest first), from `cursor` ({ level, left } = where the last purchase stopped),
-- or nil when the ladder has fewer units. Returns the cost and the cursor after.
local function Take(levels, cursor, count)
    local level, left, cost = cursor.level, cursor.left, 0
    while count > 0 do
        local step = levels[level]
        if not step then return nil end
        left = left or step.quantity
        local units = math.min(left, count)
        cost, count, left = cost + units * step.price, count - units, left - units
        if left == 0 then level, left = level + 1, nil end
    end
    return cost, { level = level, left = left }
end

-- How many crates are worth buying now. Buying climbs the ladders: each crate takes the cheapest crate left and each bundle the next units of its material,
-- so the cost of a coin rises with every fill. Fills are counted while that cost stays at or under `limit` (copper per coin: what the best OTHER crate costs
-- now; the silver the hand-in pays is taken off every fill). `levels(id)` gives an item's ladder or nil. Returns { n, coins, cost (what the n fills cost,
-- before the silver back), perCoin (the average after it), nextPerCoin (what the fill after the last costs, nil when
-- the supply ended), stopped = "price" | "ceiling" | "crate" | "material" | "cap" | "max" | "budget" }, or nil and "price" (no price or Favor) or
-- "listings" (a ladder is missing). `opts` (all optional, the controls on the Crates window): max = the most crates (0 buys none), budget = the
-- most copper the crates and their materials may cost together (before the silver back), limitWhy = what `limit` is ("ceiling" for the configured
-- per-coin ceiling, else "price": the next crate in line), price(id) = a single price for a material whose listings are not known: it is taken as
-- listed without end at that price and the result says `estimate`. A crate's own listings are never guessed: how many are sold at what price is the plan.
C.PLAN_CAP = 5000
function C.Plan(row, limit, levels, opts)
    opts = opts or {}
    local bundle = row.best
    if not (bundle and row.favor and row.favor > 0 and type(limit) == "number") then return nil, "price" end   -- (math.huge: no other crate to compare with)
    local crateLevels, matLevels, estimate = levels(row.crate.id), levels(bundle.id), nil
    if not matLevels and opts.price then
        local unit = opts.price(bundle.id)
        if F.Number(unit) and unit > 0 then matLevels, estimate = { { quantity = 1000000000, price = unit } }, true end
    end
    if not (crateLevels and matLevels) then return nil, "listings" end
    local crateAt, matAt = { level = 1 }, { level = 1 }
    local n, cost, stopped, nextPerCoin = 0, 0, nil, nil
    local cap = math.min(C.PLAN_CAP, opts.max or C.PLAN_CAP)
    while true do
        if n >= cap then stopped = (opts.max and n >= opts.max) and "max" or "cap"; break end
        local own, crateTo = Take(crateLevels, crateAt, 1)
        local mats, matTo = Take(matLevels, matAt, bundle.qty)
        if not own then stopped = "crate"; break end
        if not mats then stopped = "material"; break end
        local per = (own + mats - (row.refund or 0)) / row.favor
        if per > limit then stopped, nextPerCoin = opts.limitWhy or "price", per; break end
        if opts.budget and cost + own + mats > opts.budget then stopped = "budget"; break end
        n, cost, crateAt, matAt = n + 1, cost + own + mats, crateTo, matTo
    end
    return { n = n, coins = n * row.favor, cost = cost, perCoin = n > 0 and (cost - n * (row.refund or 0)) / (n * row.favor) or nil, nextPerCoin = nextPerCoin,
        stopped = stopped or "cap", limit = limit, estimate = estimate }
end

-- The saved controls (F.db.crateStop, crateMax, crateCeiling, crateBudget): { stop = true when a row stops where another crate gets cheaper,
-- max = the most crates or nil, ceiling = the most copper a coin may cost or nil, budget = the most copper to spend or nil }. A saved 0 is nil in all
-- three: 0 in a limit box means no limit (a Max crates of 0 read as "buy none" made every Buy 0).
function C.Options()
    local db = F.db or {}
    return {
        stop = db.crateStop == true,
        max = F.Integer(db.crateMax, 1, C.PLAN_CAP) and db.crateMax or nil,
        ceiling = F.Integer(db.crateCeiling, 1, 2000000000) and db.crateCeiling or nil,
        budget = F.Integer(db.crateBudget, 1, 2000000000) and db.crateBudget or nil,
    }
end

-- Works out `plan` / `planWhy` / `limit` of every row of `rows` (all the crates, not one tab): the limit of a row is the cost of a coin of the best OTHER
-- crate, so the cheapest row is compared with the second cheapest and every other row with the cheapest (its first fill is already dearer: n = 0).
-- `opts` as C.Options: stop = false drops that comparison, a ceiling is a second limit (the lower of the two holds), max, budget and price go to Plan.
function C.Annotate(rows, levels, opts)
    opts = opts or {}
    local first, second
    for _, row in ipairs(rows) do
        if row.perCoin then
            if not first or row.perCoin < first.perCoin then first, second = row, first
            elseif not second or row.perCoin < second.perCoin then second = row end
        end
    end
    for _, row in ipairs(rows) do
        row.plan, row.planWhy, row.limit = nil, nil, nil
        if row.perCoin then
            local limit, why = math.huge, nil   -- (the only priced crate has nobody to be compared with: its limit is the sky)
            if opts.stop ~= false then
                local other
                if row == first then other = second else other = first end   -- (`a and b or c` would pick `first` when there is no second)
                if other then limit, why = other.perCoin, "price" end
            end
            if opts.ceiling and opts.ceiling < limit then limit, why = opts.ceiling, "ceiling" end
            row.limit = limit
            row.plan, row.planWhy = C.Plan(row, limit, levels, { max = opts.max, budget = opts.budget, price = opts.price, limitWhy = why })
            -- the Auctionator list (the A button) asks for that many crates and as many bundles; with no plan, the Max crates if one is set, else one
            local count = (row.plan and row.plan.n > 0) and row.plan.n or ((opts.max and opts.max >= 1) and opts.max or 1)
            if row.search and row.search.terms then
                row.search.terms[1].need = count
                if row.search.terms[2] and row.best then row.search.terms[2].need = row.best.qty * count end
            end
        end
    end
    return first
end

-- The sum of a list of rows that have a total: what filling them all would cost and give.
function C.Total(rows)
    local total = { n = 0, cost = 0, favor = 0, unpriced = 0 }
    for _, row in ipairs(rows) do
        if row.total and row.favor then
            total.n, total.cost, total.favor = total.n + 1, total.cost + (row.net or row.total), total.favor + row.favor   -- (after the silver back)
        else
            total.unpriced = total.unpriced + 1
        end
    end
    total.perCoin = (total.favor > 0) and total.cost / total.favor or nil
    return total
end
