-- Deffar Craftsman's Writ: fills in the quantity in Auctionator's buy window for a Waylaid Crate or a material that fills one. A shopping list fixes its
-- quantity when it is made, and how many crates are worth buying is only known once the game has shown the crate's listings, so a list made before that
-- asks for one. Filled in when the listing opens instead: a crate gets the Buy column's number (Core\Crates.lua `Plan`), a material what the crates held
-- still lack, both within Budget and Per coin. The buying stays with the player: only the number is set, Buy is never pressed.
--   * a number this file set is worked out again when the listings come again (prices moved, a failed purchase); a typed or clicked one is left alone
--   * a purchase that is confirmed sets the number to 0 until the listing is opened again, so a second press of Buy cannot repeat it
-- Auctionator internals (Source_ModernAH\Tabs\Buying\Commodity\Mixins\Main.lua): the frame AuctionatorBuyCommodityFrame, its expectedItemID, results,
-- selectedQuantity, UpdateView() and OnHide. Missing any of them nothing is filled and it is said once.
-- Only while the Crates window is open: the same materials are bought for writs and professions, and those numbers are not ours to change.
local _, F = ...
local B = {}
F.BuyFill = B

-- Since the auction house was opened, for Budget and Max crates: paid = { { id, quantity, copper, settled } }, the copper first taken off the ladder
-- and then replaced by what the purse really paid (Core\Bought.lua).
B.paid = {}
-- Since the mailbox was last opened, for what is held: a purchase goes to the mail, which the addon may not have read yet. got = units bought,
-- base = what was held before the first of them.
B.got, B.base = {}, {}
local visit      -- { id, n = the number set or nil, done = a purchase was confirmed } : the listing that is open
local watched    -- the frame whose OnHide ends a visit
local said       -- the warning about Auctionator's window was printed

function B.Reset()        -- the auction house opens
    B.paid, visit = {}, nil
end

function B.OnMailbox()    -- a complete read of the open mailbox (Core\Mail.lua): what was bought is counted there
    B.got, B.base = {}, {}
end

local function Warn(why)
    if said then return end
    said = true
    F.Print("Auctionator's buy window is not as expected (" .. why .. "): quantities are not filled in, check them yourself.")
end

local function Frame()
    local frame = _G.AuctionatorBuyCommodityFrame
    if not (F.Has(frame, "UpdateView") and F.Has(frame, "IsShown") and F.Has(frame, "HookScript") and F.Number(frame.selectedQuantity or 0)) then
        if type(_G.AuctionatorShoppingFrame) == "table" then Warn("a part is missing") end
        return nil
    end
    if watched ~= frame then
        frame:HookScript("OnHide", function() visit = nil end)
        watched = frame
    end
    return frame
end

local function WindowOpen()
    return F.CratesUI ~= nil and F.CratesUI.IsShown() == true
end

local function CrateById(id)
    for _, crate in ipairs(F.CRATES or {}) do
        if crate.id == id then return crate end
    end
    return nil
end

local function Held(id)
    local held = F.Held(id)
    if B.got[id] then return math.max(held, (B.base[id] or 0) + B.got[id]) end
    return held
end

-- Units and copper bought since the auction house opened: of one item, or (no id) the copper of everything.
local function Paid(id)
    local quantity, copper = 0, 0
    for _, entry in ipairs(B.paid) do
        if id == nil or entry.id == id then quantity, copper = quantity + entry.quantity, copper + entry.copper end
    end
    return quantity, copper
end

-- What `count` more units cost on a ladder from `cursor` ({ level, used }), and the cursor after; nil when the ladder has fewer.
local function Take(levels, cursor, count)
    local level, used, cost = cursor.level, cursor.used, 0
    while count > 0 do
        local step = levels[level]
        if not step then return nil end
        local units = math.min(step.quantity - used, count)
        cost, count, used = cost + units * step.price, count - units, used + units
        if used >= step.quantity then level, used = level + 1, 0 end
    end
    return cost, { level = level, used = used }
end

-- A ladder without its cheapest `units`.
local function Rest(levels, units)
    local left = {}
    for _, step in ipairs(levels) do
        local used = math.min(step.quantity, units)
        units = units - used
        if step.quantity > used then left[#left + 1] = { quantity = step.quantity - used, price = step.price } end
    end
    return left
end

-- The bundles the crates bought in this visit still need: the money (taken off the Budget before more crates are offered; nil without a price) and the
-- units of each material, which come off its ladder first, so the next crate is planned on what is left.
local function Reserved(rows)
    local need = {}
    for _, row in ipairs(rows) do
        local bought = Paid(row.crate.id)
        if bought > 0 then
            if not row.best then return nil, {} end
            need[row.best.id] = (need[row.best.id] or 0) + bought * row.best.qty
        end
    end
    local total, owed, priced = 0, {}, true
    for id, units in pairs(need) do
        units = math.max(0, units - Paid(id))
        if units > 0 then
            owed[id] = units
            local levels = F.Depth.Levels(id)
            local cost = levels and Take(levels, { level = 1, used = 0 }, units)
            if not cost then
                local price = F.Prices.Price(id)
                if price then cost = units * price else priced, cost = false, 0 end
            end
            total = total + cost
        end
    end
    return priced and total or nil, owed
end

-- How many of a crate to buy: the Buy column's plan, less what this visit already took from Max crates and the Budget.
-- (number, why) ; nil = Auctionator's number stays; a third value true = the listings are still to come.
local function CrateQuantity(id)
    local options = F.Crates.Options()
    options.price = F.Prices.Price
    local rows = F.Crates.Rows(F.Prices.Price, nil)
    local limited = options.max or options.budget
    if options.max then options.max = math.max(0, options.max - Paid(id)) end
    local reserved, owed = Reserved(rows)
    if options.budget then
        if not reserved then return nil, "a price is missing for crates already bought" end
        local _, spent = Paid()
        options.budget = options.budget - spent - reserved
    end
    F.Crates.Annotate(rows, function(item)
        local levels = F.Depth.Levels(item)
        if levels and owed[item] then return Rest(levels, owed[item]) end
        return levels
    end, options)
    for _, row in ipairs(rows) do
        if row.crate.id == id then
            if not row.perCoin then return nil, "no scan price for it or its materials" end
            if not row.plan then return nil, nil, row.planWhy == "listings" end
            if not (limited or row.limit < math.huge) then return nil end   -- (no limit: nothing says how many)
            return row.plan.n, F.CratesUI.STOPS[row.plan.stopped]
        end
    end
    return nil
end

-- How many of a material the crates held still lack (each with its cheapest bundle), whole bundles, as far as the Budget and Per coin allow on the
-- listings now open. A crate bought in this visit counts what was paid for it; one held from before counts as paid (as the Held tab).
local function MaterialQuantity(id)
    local users, other = {}, false
    for _, row in ipairs(F.Crates.Rows(F.Prices.Price, nil)) do
        if row.best and row.best.id ~= id and Held(row.crate.id) > 0 then
            for _, option in ipairs(row.options) do other = other or option.id == id end
        end
        if row.best and row.best.id == id and row.favor and row.favor > 0 then
            local crates = Held(row.crate.id)
            if crates > 0 then
                local bought, copper = Paid(row.crate.id)
                users[#users + 1] = { row = row, crates = crates, bought = bought, share = bought > 0 and copper / bought or 0 }
            end
        end
    end
    if #users == 0 then
        if other then return 0, "another bundle is cheaper for your crates now" end   -- (also when this one's price has just jumped)
        return nil
    end
    table.sort(users, function(a, b)
        if a.row.favor ~= b.row.favor then return a.row.favor > b.row.favor end
        return a.row.crate.id < b.row.crate.id
    end)
    local levels = F.Depth.Levels(id)
    if not levels then return nil, nil, true end
    local options = F.Crates.Options()
    local remaining
    if options.budget then
        local _, spent = Paid()
        remaining = options.budget - spent
    end
    local spare, cursor, total, cost, why = Held(id), { level = 1, used = 0 }, 0, 0, nil
    for _, user in ipairs(users) do
        local qty = user.row.best.qty
        for index = 1, math.min(user.crates, F.Crates.PLAN_CAP) do
            local covered = math.min(spare, qty)
            spare = spare - covered
            local units = qty - covered
            if units > 0 then
                local price, after = Take(levels, cursor, units)
                if not price then why = "no more materials listed"; break end
                if remaining and cost + price > remaining then why = "your budget"; break end
                local share = index <= user.bought and user.share or 0
                if options.ceiling and (share + price * qty / units - (user.row.refund or 0)) / user.row.favor > options.ceiling then
                    why = "your per coin limit"
                    break
                end
                total, cost, cursor = total + units, cost + price, after
            end
        end
    end
    if total == 0 then return 0, why or "you hold what your crates need" end
    return total, why or "what your crates still need"
end

-- The number for an item: (n, why) ; nil = Auctionator's own number stays (why, when there is something to say); third value = wait for listings.
function B.Quantity(id)
    if CrateById(id) then return CrateQuantity(id) end
    return MaterialQuantity(id)
end

local function Set(frame, quantity)
    frame.selectedQuantity = quantity
    frame:UpdateView()   -- (Auctionator redraws the box, the total and the Buy button from it)
    return frame.selectedQuantity
end

local function Fill(id)
    if not WindowOpen() then return end
    local frame = Frame()
    if not (frame and frame:IsShown()) then return end
    if frame.expectedItemID == nil then Warn("no item"); return end
    if frame.expectedItemID ~= id then return end
    local again = visit ~= nil and visit.id == id
    if again and (visit.done or visit.n == nil or frame.selectedQuantity ~= visit.n) then return end   -- (bought, not ours, or typed over)
    if not (F.Table(frame.results) and #frame.results > 0) then return end   -- (an empty answer comes before the listings)
    local quantity, why, waiting = B.Quantity(id)
    if waiting then return end
    if not again then visit = { id = id } end
    local name = F.ItemName(id)
    if not quantity then
        if why then F.Print(name .. ": quantity not filled in (" .. why .. "), check it yourself.") end
        return
    end
    if again and quantity == visit.n then return end
    visit.n = Set(frame, quantity)
    F.Print(string.format("%s: quantity set to %d (%s).", name, visit.n, why or "?"))
end

local function Safe(fn, ...)
    local ok, problem = pcall(fn, ...)
    if not ok and not B.failed then
        B.failed = true   -- (said once: Auctionator's window changed, or a fault of ours)
        F.Print("could not fill in the buy quantity, check it yourself: " .. tostring(problem))
    end
end

local function Later(id)
    local function Run() Safe(Fill, id) end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(0, Run) else Run() end
end

-- COMMODITY_SEARCH_RESULTS_UPDATED(itemID), after Core\Depth.lua has kept the ladder. A frame later, when Auctionator has read the same answer.
function B.OnListing(id)
    if F.Integer(id, 1, 2147483647) and F.Depth.Wanted(id) then Later(id) end
end

-- A limit was changed in the Crates window while a listing is open.
function B.Refresh()
    if visit then Later(visit.id) end
end

-- A purchase was asked for (Core\Depth.lua `OnConfirm`): what is held is noted before it arrives, and a number this file set drops to 0.
function B.OnConfirm(id)
    if B.base[id] == nil then B.base[id] = F.Held(id) end
    if not (visit and visit.id == id) then return end
    visit.done = true
    if not visit.n then return end
    Safe(function()
        local frame = Frame()
        if frame and frame.expectedItemID == id then
            visit.n = Set(frame, 0)
            F.Print(F.ItemName(id) .. ": buying, the quantity is 0 now. Open the listing again to plan more.")
        end
    end)
end

-- The purchase went through (Core\Depth.lua `OnWon`): counted. `cost` = what the units cost on the ladder when it was confirmed, or nil.
function B.OnWon(id, quantity, cost)
    B.got[id] = (B.got[id] or 0) + quantity
    B.paid[#B.paid + 1] = { id = id, quantity = quantity, copper = cost or quantity * (F.Prices.Price(id) or 0) }
    B.Refresh()
end

-- What the purse really paid (Core\Bought.lua `Record`): it replaces the figure taken from the ladder.
function B.OnPaid(id, quantity, copper)
    for _, entry in ipairs(B.paid) do
        if not entry.settled and entry.id == id and entry.quantity == quantity then
            entry.copper, entry.settled = copper, true
            B.Refresh()
            return
        end
    end
    if not F.Depth.Wanted(id) then return end
    B.paid[#B.paid + 1] = { id = id, quantity = quantity, copper = copper, settled = true }
    B.Refresh()
end
