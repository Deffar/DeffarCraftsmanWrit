-- One hardware click fills one held crate. The native two-line macro is confirmed on build 71346 (FOR-0250);
-- the protected button uses Pointer's existing UIParent ownership and out-of-combat positioning (FOR-0222/0223).
-- The button stays ready while earlier fills are still running: the game queues the casts itself. What the button must not do is count the same crate
-- or material twice before the bags have caught up, so every fill pressed and not yet seen leaving the bags is kept in `inflight` and taken off the
-- stock the next choice works from.
local _, F = ...
local C = {}
F.CrateFill = C

local host, rows, active, dx, dy = nil, {}, false, 0, 0
local inflight = {}   -- fills pressed whose crate or material has not been seen leaving the bags yet
local warnedAt         -- when the last "not confirmed" line was printed
local press           -- the fill of the physical press in progress (a key-down click is followed by its release), not queued yet
local function Combat() return type(InCombatLockdown) == "function" and InCombatLockdown() == true end

-- Whether the player is in the middle of a cast or a channel (the fill is one): the game takes no second use then, so a click would book a fill that never runs.
local function Casting()
    for _, name in ipairs({ "UnitCastingInfo", "UnitChannelInfo" }) do
        local api = _G[name]
        if type(api) == "function" then
            local ok, busy = pcall(function() return api("player") ~= nil end)
            if ok and busy then return true end
        end
    end
    return false
end

-- Read bags only. Bank/mail counts cannot supply a native /use action. An unknown eligible price/count makes
-- that crate unsafe to choose: do not spend a known expensive bundle while another bundle's cost is unknown.
-- The first row (the top of the Held list) with a crate and a full bundle is the one: the button stays on it until none of it is left.
function C.Choose(list, owned, price)
    for index, row in ipairs(list) do
        local count = owned(row.crate.id)
        if count and count > 0 then
            local best, uncertain
            for _, option in ipairs(row.crate.options) do
                local have = owned(option.id)
                if have == nil then uncertain = true
                elseif have >= option.qty then
                    local unit = price(option.id)
                    if not F.Number(unit) or unit <= 0 then uncertain = true
                    elseif not best or unit * option.qty < best.total then
                        best = { id = option.id, qty = option.qty, name = option.name, total = unit * option.qty, have = have }
                    end
                end
            end
            if best and not uncertain then return { crate = row.crate, bundle = best, have = count, index = index } end
        end
    end
end

-- What is in the bags less what the fills still running will take.
local function Stock(id)
    local count = F.OwnedKnown(id)
    if count == nil then return nil end
    for _, fill in ipairs(inflight) do
        if fill.crate.id == id then count = count - fill.crateLeft end
        if fill.bundle.id == id then count = count - fill.matLeft end
    end
    return count
end

-- A fill is owed one crate and its bundle's quantity. The bags are watched for DROPS of those items between one look and the next (`last`): a drop
-- pays the oldest fills that still owe that item, a rise (a purchase, a mail take) changes nothing owed, so gathering more in between neither hides a
-- loss nor counts it twice.
local last = {}   -- [item id] = the count at the last look, kept while a fill is pressed or owed

local function NewFill(target)
    local crate, material = target.crate.id, target.bundle.id
    for _, id in ipairs({ crate, material }) do
        if last[id] == nil then last[id] = F.OwnedKnown(id) end
    end
    return { crate = target.crate, bundle = target.bundle, crateLeft = 1, matLeft = target.bundle.qty,
        crateStock = Stock(crate), matStock = Stock(material) }
end

-- The fills that owe something: those running, oldest first, then the press in progress (its own losses count too, or they would be paid to nobody).
local function Owing()
    local list = {}
    for _, fill in ipairs(inflight) do list[#list + 1] = fill end
    if press then list[#list + 1] = press end
    return list
end

local function Pay(id, lost)
    for _, fill in ipairs(Owing()) do
        if lost <= 0 then return end
        if fill.crate.id == id and fill.crateLeft > 0 then
            local paid = math.min(lost, fill.crateLeft)
            fill.crateLeft, lost = fill.crateLeft - paid, lost - paid
        end
        if fill.bundle.id == id and fill.matLeft > 0 then
            local paid = math.min(lost, fill.matLeft)
            fill.matLeft, lost = fill.matLeft - paid, lost - paid
        end
    end
end

-- Looks at the bags and drops the fills they have paid. True when one was dropped.
local function Settle()
    local ids = {}
    for _, fill in ipairs(Owing()) do ids[fill.crate.id], ids[fill.bundle.id] = true, true end
    for id in pairs(ids) do
        local now = F.OwnedKnown(id)
        if now ~= nil then
            if last[id] ~= nil and now < last[id] then Pay(id, last[id] - now) end
            last[id] = now
        end
    end
    local dropped = false
    for index = #inflight, 1, -1 do
        local fill = inflight[index]
        if fill.crateLeft == 0 and fill.matLeft == 0 then table.remove(inflight, index); dropped = true end
    end
    if #inflight == 0 and not press then last = {} end
    return dropped
end

-- Whether the fill of a press has already happened (a key-down click is followed by its release): what is left to use is one crate and one bundle less
-- than when it was pressed.
local function Done(fill)
    local crate, material = Stock(fill.crate.id), Stock(fill.bundle.id)
    return crate ~= nil and material ~= nil and crate <= fill.crateStock - 1 and material <= fill.matStock - fill.bundle.qty
end

local function Name(id, fallback)
    local name = F.ItemName(id, fallback)
    if type(name) == "string" and name ~= "" and not name:find("[\r\n]") then return name end
end

local function Macro(target)
    local crate, material = Name(target.crate.id, target.crate.name), Name(target.bundle.id, target.bundle.name)
    if crate and material then return "/use [nocombat] " .. crate .. "\n/use [nocombat] " .. material end
end

local function Tip(target)
    if press or (not target and #inflight > 0) then return { "Fill crate", { hint = "Waiting for the fill to finish." } } end
    if not target then return { "Fill crate", { hint = "No ready crate with a fully priced bundle in your bags." },
        { hint = "Bank and mail items must be collected first." } } end
    return { "Fill crate", { "Crate", F.ItemName(target.crate.id, target.crate.name) },
        { "Material", target.bundle.qty .. " x " .. F.ItemName(target.bundle.id, target.bundle.name) },
        { "Cheapest held bundle", F.Money(target.bundle.total) }, { hint = "Click: Fill one crate. Changes wait until combat ends." } }
end

function C.OnBags()
    -- On key-down clients the fill may finish before mouse-up. Keep the same selection through that press.
    if press then return end
    if Settle() and F.CratesUI then F.CratesUI.RefreshSoon() end
    C.Refresh()
end

-- The press is over: its fill runs now. It stays on the books until the bags show both losses, or 10 seconds pass (a fill that never happened).
local function Queue(fill)
    press = nil
    inflight[#inflight + 1] = fill
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(10, function()
            for index, other in ipairs(inflight) do
                if other == fill then
                    table.remove(inflight, index)
                    local now = type(GetTime) == "function" and GetTime() or 0
                    if not warnedAt or now - warnedAt >= 5 then   -- (several fills ending together are one line)
                        warnedAt = now
                        F.Print("crate fill was not confirmed. Check your bags, then click Fill crate to retry.")
                    end
                    C.Refresh()
                    return
                end
            end
        end)
    end
    C.OnBags()
end

function C.Refresh()
    if not host or Combat() then return end
    if not C.button then
        local use = F.Pointer.MakeAccept(host, "DeffarCraftsmansWritFillCrate", 100)
        use:SetFrameStrata("FULLSCREEN")   -- same overlay layer as the pointer, above the DIALOG host
        C.button, use.idleLabel = use, "Fill crate"
        host:HookScript("OnHide", function()
            -- A key-down fill can report its losses after hiding. Keep the attempt until confirmation or timeout.
            if press then Queue(press) end
            C.Refresh()
        end)
        use:HookScript("PreClick", function(_, button, down)
            if Combat() or button ~= "LeftButton" then
                if not Combat() then F.Pointer.FillAccept(use, nil, active) end
                return
            end
            if Casting() and not press then   -- (a cast is running: this click does nothing, and the next one after it arms the button again)
                F.Pointer.FillAccept(use, nil, active)
                return
            end
            Settle()   -- (an earlier fill may have finished since the press began: what is left is counted from the bags as they are)
            if not press then
                C.Refresh()
                if not C.target or not use:IsShown() then return end
                press = NewFill(C.target)
                if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                    local held = press
                    C_Timer.After(10, function()
                        if press ~= held then return end
                        Queue(held)
                    end)
                end
            end
            -- A completed key-down action must not repeat on release. Recheck both counts before native dispatch.
            if not active or not host:IsShown() or Done(press) then
                F.Pointer.FillAccept(use, nil, active)
                return
            end
            local current = C.Choose({ { crate = press.crate } }, Stock, F.Prices.Price)
            if not current or current.bundle.id ~= press.bundle.id or not Macro(current) then
                F.Pointer.FillAccept(use, nil, active)
            else
                F.Pointer.FillAccept(use, { fill = Macro(current) }, true)
            end
        end)
        use:HookScript("PostClick", function(_, button, down)
            if button ~= "LeftButton" or down or not press then return end
            Queue(press)
        end)
    end
    if press then return end
    Settle()
    C.target = active and host:IsShown() and C.Choose(rows, Stock, F.Prices.Price) or nil
    C.button.tip = Tip(C.target)
    F.Pointer.Slot(C.button, dx, dy)
    local macro = C.target and Macro(C.target)
    F.Pointer.FillAccept(C.button, macro and { fill = macro } or nil, active)
end

function C.SetRows(window, list, held, x, y)
    host, rows, active, dx, dy = window, list, held, x, y
    C.Refresh()
    return C.target
end
