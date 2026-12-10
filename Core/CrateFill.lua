-- One hardware click fills one held crate. The native two-line macro is confirmed on build 71346 (FOR-0250);
-- the protected button uses Pointer's existing UIParent ownership and out-of-combat positioning (FOR-0222/0223).
local _, F = ...
local C = {}
F.CrateFill = C

local host, rows, active, dx, dy, after = nil, {}, false, 0, 0, nil
local successors
local press, pending
local function Combat() return type(InCombatLockdown) == "function" and InCombatLockdown() == true end

-- Read bags only. Bank/mail counts cannot supply a native /use action. An unknown eligible price/count makes
-- that crate unsafe to choose: do not spend a known expensive bundle while another bundle's cost is unknown.
function C.Choose(list, owned, price, last, following)
    local start
    for i, row in ipairs(list) do if row.crate.id == last then start = i % #list + 1; break end end
    -- A consumed row can disappear before confirmation. Keep its surviving successor ahead of earlier rows.
    if not start and following then
        for _, id in ipairs(following) do
            for i, row in ipairs(list) do if row.crate.id == id then start = i; break end end
            if start then break end
        end
    end
    start = start or 1
    for offset = 0, #list - 1 do
        local index = (start + offset - 1) % #list + 1
        local row = list[index]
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

local function Name(id, fallback)
    local name = F.ItemName(id, fallback)
    if type(name) == "string" and name ~= "" and not name:find("[\r\n]") then return name end
end

local function Macro(target)
    local crate, material = Name(target.crate.id, target.crate.name), Name(target.bundle.id, target.bundle.name)
    if crate and material then return "/use [nocombat] " .. crate .. "\n/use [nocombat] " .. material end
end

local function Tip(target)
    if pending or press then return { "Fill crate", { hint = "Waiting for the fill to finish." } } end
    if not target then return { "Fill crate", { hint = "No ready crate with a fully priced bundle in your bags." },
        { hint = "Bank and mail items must be collected first." } } end
    return { "Fill crate", { "Crate", F.ItemName(target.crate.id, target.crate.name) },
        { "Material", target.bundle.qty .. " x " .. F.ItemName(target.bundle.id, target.bundle.name) },
        { "Cheapest held bundle", F.Money(target.bundle.total) }, { hint = "Click: Fill one crate. Changes wait until combat ends." } }
end

local function Completed(target)
    local crate, material = F.OwnedKnown(target.crate.id), F.OwnedKnown(target.bundle.id)
    return crate ~= nil and material ~= nil and crate <= target.have - 1 and material <= target.bundle.have - target.bundle.qty
end

function C.OnBags()
    -- On key-down clients the fill may finish before mouse-up. Keep the same selection through that press.
    if press then return end
    if pending and Completed(pending) then
        after, successors, pending = pending.crate.id, pending.following, nil
        if F.CratesUI then F.CratesUI.RefreshSoon() end
    end
    C.Refresh()
end

local function Wait(target)
    pending, press = target, nil
    C.OnBags()
    if pending ~= target then return end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(10, function()
            if pending ~= target then return end
            pending = nil
            F.Print("crate fill was not confirmed. Check your bags, then click Fill crate to retry.")
            C.Refresh()
        end)
    end
end

function C.Refresh()
    if not host or Combat() then return end
    if not C.button then
        local use = F.Pointer.MakeAccept(host, "DeffarCraftsmansWritFillCrate", 100)
        use:SetFrameStrata("FULLSCREEN")   -- same overlay layer as the pointer, above the DIALOG host
        C.button, use.idleLabel = use, "Fill crate"
        host:HookScript("OnHide", function()
            -- A key-down fill can report its losses after hiding. Keep the attempt until confirmation or timeout.
            if press then Wait(press) end
            C.Refresh()
        end)
        use:HookScript("PreClick", function(_, button, down)
            if Combat() or button ~= "LeftButton" then
                if not Combat() then F.Pointer.FillAccept(use, nil, active) end
                return
            end
            if not press then
                C.Refresh()
                if not C.target or not use:IsShown() or pending then return end
                press = C.target
                press.following = {}
                for offset = 1, #rows do
                    press.following[#press.following + 1] = rows[(press.index + offset - 1) % #rows + 1].crate.id
                end
                if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
                    local held = press
                    C_Timer.After(10, function()
                        if press ~= held then return end
                        Wait(held)
                    end)
                end
            end
            -- A completed key-down action must not repeat on release. Recheck both counts before native dispatch.
            if not active or not host:IsShown() or Completed(press) then
                F.Pointer.FillAccept(use, nil, active)
                return
            end
            local current = C.Choose({ { crate = press.crate } }, F.OwnedKnown, F.Prices.Price)
            if not current or current.bundle.id ~= press.bundle.id or not Macro(current) then
                F.Pointer.FillAccept(use, nil, active)
            else
                F.Pointer.FillAccept(use, { fill = Macro(current) }, true)
            end
        end)
        use:HookScript("PostClick", function(_, button, down)
            if button ~= "LeftButton" or down or not press then return end
            Wait(press)
        end)
    end
    if press then return end
    C.target = active and not pending and host:IsShown() and C.Choose(rows, F.OwnedKnown, F.Prices.Price, after, successors) or nil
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
