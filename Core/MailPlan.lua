-- Deffar Craftsman's Writ: which mails to take. With a mailbox full of bought writs and goods and a few free bag slots, this picks the writs to fetch:
-- the ones worth the most reputation first, on one continent, until the slots are used, each with the mails that hold its document and goods, then
-- orders them zone by zone. Plain functions: everything the game says is passed in, so nothing here reads it.
local _, F = ...
local P = {}
F.MailPlan = P

-- The free general bag slots (a reagent bag takes only reagents: not counted). nil when the game does not say.
function P.FreeSlots()
    if not (F.Has(C_Container, "GetContainerNumFreeSlots") and F.Integer(_G.NUM_BAG_SLOTS, 0, 20)) then return nil end
    local total = 0
    for bag = 0, _G.NUM_BAG_SLOTS do
        local ok, free, family = pcall(C_Container.GetContainerNumFreeSlots, bag)
        if ok and F.Readable(free) and F.Integer(free, 0, 1000) and (family == nil or family == 0) then total = total + free end
    end
    return total
end

-- The writs of a continent that can be completed from the bags and the mailbox together and still need something from the mailbox.
-- `ctx` = { continent (or only: a set of quests), items = { { mail, slot, id, count } } (what the mailbox holds), bags(id), done(quest), mine(writ), gain(rep), space (slots to fill) }.
-- Returns { picks = { { writ, n, zone, gain, items = { { mail, slot, id, count } }, slots, zone index } } in route order (zone by zone, the richest zone
-- first, the richest writ first in it), zones = { { name, index, gain, picks } }, used = slots used, space, left = writs that were complete but did not fit,
-- byMail = { [mail index] = pick } (the first pick of a mail), bySlot = { ["mail:slot"] = pick } (every attachment) }.
function P.Plan(writs, ctx)
    local plan = { picks = {}, zones = {}, used = 0, space = ctx.space or 0, left = 0, byMail = {}, bySlot = {} }
    local mailOf, mailTotal = {}, {}
    for _, item in ipairs(ctx.items or {}) do
        local list = mailOf[item.id]
        if not list then list = {}; mailOf[item.id] = list end
        list[#list + 1] = item
        mailTotal[item.id] = (mailTotal[item.id] or 0) + item.count
    end
    local gain = ctx.gain or function(rep) return rep end
    local order = {}
    for _, writ in ipairs(writs) do
        -- `ctx.only` (a set of quests, the writs the Route window's mailbox step takes) replaces the continent: those writs, wherever they are handed in
        local wanted = ctx.only and ctx.only[writ.quest] == true or (ctx.only == nil and writ.continent == ctx.continent)
        if wanted and ctx.mine(writ) and not ctx.done(writ.quest) then
            local need, short, fromMail = { [writ.doc] = 1 }, false, false
            for _, good in ipairs(writ.goods) do need[good.id] = (need[good.id] or 0) + good.qty end
            for id, qty in pairs(need) do
                local bags = ctx.bags(id)
                if bags + (mailTotal[id] or 0) < qty then short = true end
                if bags < qty then fromMail = true end
            end
            if not short and fromMail then order[#order + 1] = writ end
        end
    end
    table.sort(order, function(a, b)
        local ga, gb = gain(a.rep), gain(b.rep)
        if ga ~= gb then return ga > gb end
        return a.quest < b.quest
    end)
    local pool, taken = {}, {}
    local function Stock(id)
        if pool[id] == nil then pool[id] = ctx.bags(id) end
        return pool[id]
    end
    for _, writ in ipairs(order) do
        local need = { [writ.doc] = 1 }
        for _, good in ipairs(writ.goods) do need[good.id] = (need[good.id] or 0) + good.qty end
        local ids = {}
        for id in pairs(need) do ids[#ids + 1] = id end
        table.sort(ids)
        local chosen, got, ok = {}, {}, true
        for _, id in ipairs(ids) do
            local lack = need[id] - Stock(id)
            local added = 0
            if lack > 0 then
                for _, item in ipairs(mailOf[id] or {}) do
                    if lack <= 0 then break end
                    if not taken[item] then
                        chosen[#chosen + 1] = item
                        lack = lack - item.count
                        added = added + item.count
                    end
                end
                if lack > 0 then ok = false; break end
            end
            got[id] = added
        end
        if ok then
            if plan.used + #chosen > plan.space then
                plan.left = plan.left + 1
            else
                for _, item in ipairs(chosen) do taken[item] = true end
                for _, id in ipairs(ids) do pool[id] = Stock(id) + got[id] - need[id] end
                plan.used = plan.used + #chosen
                plan.picks[#plan.picks + 1] = { writ = writ, zone = writ.zone or "?", gain = gain(writ.rep), items = chosen, slots = #chosen }
            end
        end
    end
    -- zone by zone: the zone holding the richest pick first, then the next, the richest writ first inside a zone
    local byZone, zones = {}, {}
    for _, pick in ipairs(plan.picks) do
        local zone = byZone[pick.zone]
        if not zone then zone = { name = pick.zone, gain = 0, picks = {} }; byZone[pick.zone] = zone; zones[#zones + 1] = zone end
        zone.picks[#zone.picks + 1] = pick
        if pick.gain > zone.gain then zone.gain = pick.gain end
    end
    table.sort(zones, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.name < b.name
    end)
    plan.picks = {}
    for index, zone in ipairs(zones) do
        zone.index = index
        for _, pick in ipairs(zone.picks) do
            plan.picks[#plan.picks + 1] = pick
            pick.n, pick.zoneIndex = #plan.picks, index
            for _, item in ipairs(pick.items) do
                if not plan.byMail[item.mail] then plan.byMail[item.mail] = pick end
                plan.bySlot[item.mail .. ":" .. item.slot] = pick
            end
        end
    end
    plan.zones = zones
    return plan
end

-- The mail pages (INBOXITEMS_TO_DISPLAY mails each) that hold the items of a pick, in order, no repeats.
function P.Pages(pick, perPage)
    local seen, pages = {}, {}
    for _, item in ipairs(pick.items) do
        local page = math.ceil(item.mail / perPage)
        if not seen[page] then seen[page] = true; pages[#pages + 1] = page end
    end
    table.sort(pages)
    return pages
end
