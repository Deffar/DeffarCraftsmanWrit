-- Deffar Craftsman's Writ: the luck books. What each writ cost the character (the writ and its goods, at what was really paid where Bought.lua
-- tracked it, at the market price otherwise) and what the Coin Pouches it gave brought back when opened. Plain bookkeeping; the Luck window
-- (LuckUI.lua) only reads it.
--
-- A hand-in is QUEST_TURNED_IN(questID) of a writ's quest: the cost is booked then, and one Coin Pouch (the reward of every writ, one item
-- per rank: GD-0012) goes on the character's queue of unopened pouches. An opening is two things arriving together: the pouch count in the
-- bags dropping (BAG_UPDATE_DELAYED) and a money line ("Received 1 Gold, 42 Silver, 24 Copper.", chat observed 2026-12-03); the gold goes to
-- the oldest queued pouch of that item. A pouch with no queued hand-in (one from before the addon, or traded) is booked under a row of its
-- own per rank (key -1, -2, -3). Which chat event carries the money line is not known (FOR-0227): CHAT_MSG_MONEY, CHAT_MSG_SYSTEM and
-- CHAT_MSG_LOOT are all read, and /dcw luckdebug prints what arrives.
--
-- Saved (optional fields of the one DeffarCraftsmansWritDB, schema 1): F.db.luck[key] = stat, lifetime and account-wide;
-- F.db.chars[character].luck[key] = stat and .pouches[itemID] = { quest, ... } (unopened pouches, oldest first). The session is memory only.
-- A stat is { n = hand-ins, s = copper paid, r = units paid at the real price, m = units at the market price, u = units with no price,
-- p = pouches received, o = pouches opened, g = copper the opened pouches gave }.
local _, F = ...
local L = {}
F.Luck = L

L.POUCH_BY_REP = { [175] = 284584, [225] = 284585, [300] = 284586 }   -- the Coin Pouch of a Journeyman, Expert and Artisan writ (GD-0012, GD-0015)
L.POUCHES = { [284584] = 1, [284585] = 2, [284586] = 3 }             -- item -> rank
L.SCOPES = { session = "Session", char = "Character", life = "Lifetime" }
L.SCOPE_ORDER = { "session", "char", "life" }
local PAIR_WINDOW = 3   -- seconds between the bag change and the money line of one opening
local FIELDS = { "n", "s", "r", "m", "u", "p", "o", "g" }

L.session = {}
L.uses, L.moneys, L.counts = {}, {}, {}
L.debug = false

local function Say(text)
    if L.debug then F.Print("luck: " .. text) end
end

---------------------------------------------------------------------------
-- The stores
---------------------------------------------------------------------------

-- The key of a character is its exact full name and nothing else (FOR-0168, plans/decisions.md 2026-12-10, tasks/LESSONS.md "identity key"). UnitName has
-- returned only the first word of a two-part name, so the full name comes from GetUnitName(unit, true). The realm is NEVER part of the key: all the characters
-- are on one realm and the realm calls were empty or wrong in some sessions (a key that changes with the realm splits one character into two records).
function L.CharKey()
    local name
    if type(GetUnitName) == "function" then
        local ok, value = pcall(GetUnitName, "player", true)
        if ok then name = value end
    end
    if not F.String(name) or name == "" then return nil end
    return name
end

-- Records saved by 0.1.0 and 0.1.1 are keyed "Name-Realm" (or "Name-?"). The one belonging to this character moves under its plain name, whole, nothing
-- dropped: the key must be exactly "<name>-<something>", so a short-name record ("Taric-...") is never taken for "Taric Protector". More than one real
-- candidate is ambiguous: none is moved (the history stays in the file) and the character starts a fresh record.
local function MigrateLegacy(chars, key)
    -- A character name has no hyphen, so a saved key with a hyphen right after the name is a legacy "Name-Realm" one. A name that itself contains a hyphen
    -- would make a plain key of another character look like one: no migration then.
    if key:find("-", 1, true) then return end
    local prefix = key .. "-"
    local found, unknownRealm
    for saved, record in pairs(chars) do
        if type(saved) == "string" and saved:sub(1, #prefix) == prefix and type(record) == "table" then
            if saved == prefix .. "?" then
                unknownRealm = saved
            else
                if found then return end
                found = saved
            end
        end
    end
    found = found or unknownRealm
    if found then chars[key] = chars[found]; chars[found] = nil end
end

local function Char()
    local db = F.db
    if not db then return nil end
    local key = L.CharKey()
    if not key then
        if not L.warnedIdentity then
            L.warnedIdentity = true
            local ok, raw = pcall(function() return tostring(type(GetUnitName) == "function" and GetUnitName("player", true) or nil) end)
            F.Print("full character name unavailable (the client gave " .. (ok and raw or "an error") .. "): character records are paused; Session and Lifetime still count.")
        end
        return nil
    end
    L.warnedIdentity = nil
    if type(db.chars) ~= "table" then db.chars = {} end
    if type(db.chars[key]) ~= "table" then MigrateLegacy(db.chars, key) end
    local char = db.chars[key]
    if type(char) ~= "table" then char = {}; db.chars[key] = char end
    if type(char.luck) ~= "table" then char.luck = {} end
    if type(char.pouches) ~= "table" then char.pouches = {} end
    return char
end

-- The table of stats of a scope, or nil when the saved data is not there.
function L.Store(scope)
    if scope == "session" then return L.session end
    local db = F.db
    if not db then return nil end
    if scope == "life" then
        if type(db.luck) ~= "table" then db.luck = {} end
        return db.luck
    end
    local char = Char()
    return char and char.luck or nil
end

L.Char = Char   -- (the saved record of this character: Reputation.lua keeps its Diplomat rank there)

local function Blank()
    return { n = 0, s = 0, r = 0, m = 0, u = 0, p = 0, o = 0, g = 0 }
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
    for _, scope in ipairs(L.SCOPE_ORDER) do
        local store = L.Store(scope)
        if store then
            local stat = store[key]
            if type(stat) ~= "table" then stat = Blank(); store[key] = stat end
            for field, amount in pairs(delta) do stat[field] = (F.Number(stat[field]) and stat[field] or 0) + amount end
        end
    end
end

---------------------------------------------------------------------------
-- The writs
---------------------------------------------------------------------------

local byQuest
function L.WritByQuest(quest)
    if not byQuest then
        byQuest = {}
        for _, writ in ipairs(F.WRITS or {}) do byQuest[writ.quest] = writ end
    end
    return byQuest[quest]
end

-- What one hand-in of `writ` cost: { copper, real units, market units, unpriced units }. Each item (the writ document once, each good in its
-- quantity) is taken from the lots Bought.lua kept (the real price paid); units with no lot are priced at the market, or counted as unpriced.
function L.Cost(writ)
    local items = { { id = writ.doc, qty = 1 } }
    for _, good in ipairs(writ.goods) do items[#items + 1] = { id = good.id, qty = good.qty } end
    local spent, real, market, unpriced = 0, 0, 0, 0
    for _, item in ipairs(items) do
        local copper, taken, left = F.Bought.Take(item.id, item.qty)
        spent, real = spent + copper, real + taken
        if left > 0 then
            local price = F.Prices.Price(item.id)
            if price then spent, market = spent + price * left, market + left else unpriced = unpriced + left end
        end
    end
    return spent, real, market, unpriced
end

-- QUEST_TURNED_IN(questID): a writ was handed in.
function L.OnTurnIn(quest)
    local writ = L.WritByQuest(quest)
    if not writ then return false end
    if F.Reputation and F.Reputation.Remember then F.Reputation.Remember(writ.quest) end   -- (done for good: the quest flag may not be set yet at this event)
    local spent, real, market, unpriced = L.Cost(writ)
    local pouch = L.POUCH_BY_REP[writ.rep]
    Book(writ.quest, { n = 1, s = spent, r = real, m = market, u = unpriced, p = pouch and 1 or 0 })
    if pouch then
        local char = Char()
        if char then
            local queue = char.pouches[pouch]
            if type(queue) ~= "table" then queue = {}; char.pouches[pouch] = queue end
            queue[#queue + 1] = writ.quest
            while #queue > 200 do table.remove(queue, 1) end   -- (a pouch thrown away or traded never opens: the queue must not grow for ever)
        end
    end
    Say(string.format("handed in quest %d, paid %s (%d real, %d market, %d unpriced units)", writ.quest, F.Money(math.floor(spent + 0.5)), real, market, unpriced))
    return true
end

---------------------------------------------------------------------------
-- The pouches
---------------------------------------------------------------------------

-- The gold of one opening goes to the oldest queued pouch of the item (or to the no-writ row of its rank).
function L.RecordOpening(itemID, copper)
    local char = Char()
    local queue = char and char.pouches[itemID]
    local quest = type(queue) == "table" and table.remove(queue, 1) or nil
    local key = quest or -(L.POUCHES[itemID] or 0)
    Book(key, { o = 1, g = copper })
    if not quest then Book(key, { p = 1 }) end   -- (a pouch with no hand-in: received too, so the row adds up)
    Say(string.format("opened a Coin Pouch (%d): %s, booked on %s", itemID, F.Money(copper), tostring(key)))
    if F.UI and F.UI.RefreshSoon then F.UI.RefreshSoon() end
    if F.LuckUI and F.LuckUI.RefreshSoon then F.LuckUI.RefreshSoon() end
end

-- The copper in a money line ("Received 1 Gold, 42 Silver, 24 Copper."), or nil when the text holds no amount.
function L.ParseMoney(text)
    if not F.String(text) then return nil end
    text = text:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local total, found = 0, false
    for amount, unit in text:gmatch("(%d+)%s*(%a+)") do
        local word = unit:lower()
        local worth = (word == "gold" or word == "g") and 10000 or (word == "silver" or word == "s") and 100 or (word == "copper" or word == "c") and 1 or nil
        if worth then total, found = total + tonumber(amount) * worth, true end
    end
    return found and total or nil
end

local function Expire(list, now)
    while list[1] and now - list[1].time > PAIR_WINDOW do table.remove(list, 1) end
end

-- A bag change that lost a pouch and a money line within PAIR_WINDOW seconds are one opening.
function L.Pair()
    local now = GetTime()
    Expire(L.uses, now)
    Expire(L.moneys, now)
    while L.uses[1] and L.moneys[1] do
        local use, money = table.remove(L.uses, 1), table.remove(L.moneys, 1)
        L.RecordOpening(use.id, money.copper)
    end
end

-- BAG_UPDATE_DELAYED: a Coin Pouch less in the bags than at the last look is a pouch used (or sold or thrown away: then no money line comes).
function L.OnBags()
    local now = GetTime()
    local counts = {}
    for id in pairs(L.POUCHES) do
        counts[id] = F.OwnedKnown(id)
        if counts[id] == nil then
            L.uses, L.moneys, L.rebase = {}, {}, true
            return false
        end
    end
    if L.rebase then
        L.counts, L.uses, L.moneys, L.rebase = counts, {}, {}, nil
        return false
    end
    for id, count in pairs(counts) do
        local before = L.counts[id]
        if before and count < before then
            for _ = 1, before - count do L.uses[#L.uses + 1] = { id = id, time = now } end
            Say("a Coin Pouch (" .. id .. ") left the bags")
        end
        L.counts[id] = count
    end
    L.Pair()
end

-- CHAT_MSG_MONEY / CHAT_MSG_SYSTEM / CHAT_MSG_LOOT text: an amount of money is kept for a moment to pair with a pouch leaving the bags.
function L.OnChat(event, text)
    local copper = L.ParseMoney(text)
    if not copper then return end
    if L.debug then Say(event .. ": " .. tostring(text)) end
    L.moneys[#L.moneys + 1] = { copper = copper, time = GetTime() }
    L.Pair()
end

-- The unopened pouches this character holds, from the queue: { total, [rank] = n }.
function L.Waiting()
    local char = Char()
    local total, by = 0, {}
    for id, rank in pairs(L.POUCHES) do
        local queue = char and char.pouches[id]
        local n = type(queue) == "table" and #queue or 0
        by[rank] = n
        total = total + n
    end
    return total, by
end

---------------------------------------------------------------------------
-- What the window reads
---------------------------------------------------------------------------

-- The rank (1-3) a book key belongs to.
function L.RankOfKey(key)
    if key < 0 then return F.Integer(-key, 1, #F.Calc.RANKS) and -key or nil end   -- (a stored key outside the three ranks is ignored)
    local writ = L.WritByQuest(key)
    return writ and F.Calc.RankOf(writ.rep) or nil
end

-- The rows of a scope: { key, writ, name, rank, stat }, only those with anything booked; `rank` (1-3, nil: all) keeps one rank's.
function L.Rows(scope, rank)
    local store = L.Store(scope) or {}
    local rows = {}
    local gain = F.Reputation and F.Reputation.Gainer and F.Reputation.Gainer() or function(rep) return rep end
    for key, raw in pairs(store) do
        local stat = Clean(raw)
        local r = F.Number(key) and L.RankOfKey(key) or nil
        if r and (rank == nil or r == rank) and (stat.n > 0 or stat.p > 0 or stat.o > 0) then
            local writ = key > 0 and L.WritByQuest(key) or nil
            local name
            if writ then
                local main = F.Calc.Main(writ)
                name = F.ItemName(main.id, main.name)
            else
                name = "Coin Pouches, " .. F.Calc.RANKS[r] .. " (no writ)"
            end
            -- the reputation the hand-ins gave: the writ's own points plus the Diplomat bonus the character has NOW (the books keep counts, not points,
            -- so an older hand-in is worked out the same way); a row with no writ (a pouch with no hand-in) gave none
            rows[#rows + 1] = { key = key, writ = writ, name = name, rank = r, stat = stat, rep = writ and stat.n * gain(writ.rep) or 0 }
        end
    end
    return rows
end

-- The sum of the stats of `rows`, with what the figures need: { n, s, r, m, u, p, o, g, profit, average (copper a pouch gave, or nil) }.
-- What an opened Coin Pouch gave back on average per rank, from every character's books (a pouch is the same whoever opens it), with what a pouch of
-- the rank can give at the least and the most (F.Calc.POUCH_RANGE):
-- { [rank] = { average = copper, opened = how many pouches that is from, low, high, estimate = true when no pouch of the rank was opened yet:
-- the average is then the middle of the range } }.
function L.PouchAverages()
    local averages = {}
    for rank = 1, #F.Calc.RANKS do
        local total = L.Total(L.Rows("life", rank))
        local range = F.Calc.POUCH_RANGE[rank]
        if total.average and total.o > 0 then
            averages[rank] = { average = total.average, opened = total.o, low = range and range[1], high = range and range[2] }
        elseif range then
            averages[rank] = { average = (range[1] + range[2]) / 2, opened = 0, low = range[1], high = range[2], estimate = true }
        end
    end
    return averages
end

function L.Total(rows)
    local total = Blank()
    for _, row in ipairs(rows) do
        for _, field in ipairs(FIELDS) do total[field] = total[field] + row.stat[field] end
    end
    total.profit = total.g - total.s
    total.average = total.o > 0 and total.g / total.o or nil
    total.rep = 0
    for _, row in ipairs(rows) do total.rep = total.rep + (row.rep or 0) end
    return total
end

-- Reputation points per gold paid (the Paid column, before the pouches' gold back): nil when nothing was paid.
function L.RepPerGold(rep, paid)
    if not (F.Number(rep) and F.Number(paid) and paid > 0) then return nil end
    return rep / (paid / 10000)
end

function L.ResetSession()
    L.session = {}
end

-- Starts again: the lists of the last look at the bags (a test or a reload begins with the bags as they are).
function L.Start()
    L.uses, L.moneys, L.counts = {}, {}, {}
    L.rebase = nil
    byQuest = nil
end

-- For Deffar Restock: the copper the Coin Pouch of the writ `docID` has given back on average (the middle of its rank's range before any pouch of
-- the rank was opened), or nil when the writ is unknown. Read only.
_G.DeffarCraftsmansWritAPI = {
    PouchBack = function(docID)
        for _, writ in ipairs(F.WRITS or {}) do
            if writ.doc == docID then
                local rank = F.Calc.RankOf(writ.rep)
                local entry = rank and L.PouchAverages()[rank] or nil
                return entry and entry.average or nil
            end
        end
        return nil
    end,
}
