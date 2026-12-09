-- Deffar Craftsman's Writ: the arithmetic. What one writ costs (the writ document plus the goods it asks for, at today's auction prices), what it
-- earns in reputation, and the cost of one reputation point. Plain functions: the price lookup is passed in, so nothing here reads the game.
local _, F = ...
local C = {}
F.Calc = C

-- The three ranks of a writ and the base reputation each one gives (Data\Writs.lua carries the number of every writ; this is the table it
-- falls into: GD-0012, GD-0015) and the level a rank needs (the Journeyman level is not published: false).
C.RANKS = { "Journeyman", "Expert", "Artisan" }
C.RANK_REP = { 175, 225, 300 }
-- What a Coin Pouch of each rank gives, the least and the most (copper): 70s to 1g, 1.75g to 2.5g, 4g to 6g (the human's figures from the game). The Totals
-- panel's worst and max luck, and the average a rank has before any pouch of it was opened (the middle of the range).
C.POUCH_RANGE = { { 7000, 10000 }, { 17500, 25000 }, { 40000, 60000 } }
C.RANK_LEVEL = { false, 20, 35 }

-- The continents the window has a tab for (Data\Writs.lua gives each writ its `continent`; a writ with no known hand-in has none and shows
-- under All only).
C.CONTINENTS = { "Eastern Kingdoms", "Kalimdor" }

-- The zones the writs hand in at, sorted by name. `continent` (a name of C.CONTINENTS) keeps only that continent's; nil is all of them.
function C.Zones(writs, continent)
    local seen, list = {}, {}
    for _, writ in ipairs(writs) do
        if writ.zone and not seen[writ.zone] and (continent == nil or writ.continent == continent) then
            seen[writ.zone] = true
            list[#list + 1] = writ.zone
        end
    end
    table.sort(list)
    return list
end

-- The reputation waiting in the bags: the writs whose document and goods are all carried and not handed in yet. `owned(id)` is how many of an
-- item the character carries, `done(quest)` whether the quest was handed in (true: a writ quest is done once) and `mine(writ)` whether it is a writ of the character's side.
-- Two writs that ask for the same item share what is carried (the richest writ is served first), so one stack is never counted twice.
-- Returns the points and the quests counted.
function C.Pending(writs, owned, done, mine, gain)
    local stock, picked = {}, {}
    local function have(id)
        if stock[id] == nil then stock[id] = owned(id) end
        return stock[id]
    end
    local order = {}
    for _, writ in ipairs(writs) do
        if mine(writ) and not done(writ.quest) then order[#order + 1] = writ end
    end
    table.sort(order, function(a, b)
        if a.rep ~= b.rep then return a.rep > b.rep end
        return a.quest < b.quest
    end)
    local points, quests = 0, 0
    for _, writ in ipairs(order) do
        local need = { [writ.doc] = 1 }
        for _, good in ipairs(writ.goods) do need[good.id] = (need[good.id] or 0) + good.qty end
        local ok = true
        for id, qty in pairs(need) do
            if have(id) < qty then ok = false; break end
        end
        if ok then
            for id, qty in pairs(need) do stock[id] = stock[id] - qty end
            points, quests = points + (gain and gain(writ.rep) or writ.rep), quests + 1
            picked[#picked + 1] = writ.quest
        end
    end
    return points, quests, picked
end

-- The goods a writ is named after (its first one): the item the row shows and the list is named by.
function C.Main(writ)
    return writ.goods[1]
end

function C.RankOf(rep)
    for index, value in ipairs(C.RANK_REP) do
        if rep == value then return index end
    end
    return nil
end

-- The cost of a writ. `price(id)` gives one item's price in copper or nil. Returns
--   { doc = copper|nil, goods = { { id, qty, unit, total } }, goodsTotal = copper|nil, total = copper|nil, perRep = copper per point|nil,
--     missing = { item ids with no price } }
-- `total` and `perRep` are nil unless every item (the document and all the goods) has a price: a partial sum would look like a bargain.
-- `back` (copper, optional) is the gold the writ's Coin Pouch is expected to give back: `net` is the total minus it and `perRep` is then the NET cost per
-- point (it can be negative); `total` stays the gross cost (the window shows `net or total`).
function C.Evaluate(writ, price, gain, back)
    local points = gain and gain(writ.rep) or writ.rep   -- (the reputation the hand-in gives this character: Diplomat adds to the writ's own)
    local result = { goods = {}, missing = {}, gain = points }
    local doc = price(writ.doc)
    result.doc = doc
    if not doc then result.missing[#result.missing + 1] = writ.doc end
    local goodsTotal, complete = 0, true
    for _, entry in ipairs(writ.goods) do
        local unit = price(entry.id)
        local total = unit and unit * entry.qty or nil
        result.goods[#result.goods + 1] = { id = entry.id, qty = entry.qty, unit = unit, total = total }
        if total then
            goodsTotal = goodsTotal + total
        else
            complete = false
            result.missing[#result.missing + 1] = entry.id
        end
    end
    result.goodsTotal = complete and goodsTotal or nil
    if doc and complete then
        result.total = doc + goodsTotal
        if F.Number(back) and back > 0 then result.back, result.net = back, result.total - back end
        result.perRep = points > 0 and (result.net or result.total) / points or nil
    end
    return result
end

-- Sort keys: what a heading click sorts by. Each returns a number or a string, or nil when the row has no value (those rows go last in either
-- direction). `ev` is the row's C.Evaluate result.
C.KEYS = {
    perrep = function(r) return r.ev.perRep end,
    pouch  = function(r) return r.pouch and r.pouch.average or nil end,
    total  = function(r) return r.ev.net or r.ev.total end,
    doc    = function(r) return r.ev.doc end,
    goods  = function(r) return r.ev.goodsTotal end,
    rep    = function(r) return r.ev.gain or r.writ.rep end,
    rank   = function(r) return r.writ.rep end,
    name   = function(r) return (r.name or ""):lower() end,
    zone   = function(r) return r.writ.zone and r.writ.zone:lower() or nil end,   -- (a writ with no known hand-in goes last)
}

-- The default direction of each key: the cheapest first for money, the most for reputation.
C.DESCENDING = { rep = true, rank = true }

-- Sorts `rows` (each { writ, ev, name }) in place by `key`; `descending` overrides the key's default direction when it is not nil.
-- Rows without a value for the key stay at the end; ties break on the cost per point, then the name, so the order never jumps.
function C.Sort(rows, key, descending)
    local get = C.KEYS[key] or C.KEYS.perrep
    if descending == nil then descending = C.DESCENDING[key] == true end
    table.sort(rows, function(a, b)
        local x, y = get(a), get(b)
        if x == nil or y == nil then
            if x == nil and y == nil then return (a.name or "") < (b.name or "") end
            return x ~= nil
        end
        if x ~= y then
            if descending then return x > y end
            return x < y
        end
        local p, q = a.ev.perRep, b.ev.perRep
        if p ~= q then
            if p == nil then return false end
            if q == nil then return true end
            return p < q
        end
        return (a.name or "") < (b.name or "")
    end)
    return rows
end
