-- Deffar Craftsman's Writ: the route through the hand-ins of the writs ready in the bags (the In bags tab's Route button). Plain functions, no
-- frames. The writs are grouped by hand-in spot (several writs of one NPC are one stop) and the stops are put in an order that keeps a
-- continent together and goes to the nearest stop next. This is a good order, NOT a proven fastest one: the game's flight paths, boats and
-- zeppelins are not known to the addon, so the steps say where to go and the player chooses how (FOR-0229).
--
-- Distance between two stops: another continent counts as very far (a continent is finished before the next starts); with the world position
-- of every stop (C_Map.GetWorldPosFromMapPos, a HYPOTHESIS on Forever: FOR-0229) it is the straight distance on the continent; without it, stops
-- on the same map are compared by their map percentages and stops on different maps are equally far, so a zone is finished before the next.
local _, F = ...
local Ro = {}
F.Route = Ro

local FAR, MAP_FAR = 1e9, 1e5
local NEAR_BOXES = 3   -- the mailboxes weighed at each end of a leg
local DETOUR = 0.15   -- a mailbox is visited on the way when it adds no more than this share of the leg

-- Groups writs by hand-in spot. Returns the stops ({ key, npc, zone, continent, map, x, y, writs }) and the writs with no known spot.
function Ro.Stops(writs)
    local byKey, stops, unknown = {}, {}, {}
    for _, writ in ipairs(writs) do
        if writ.map and writ.x and writ.y then
            local key = writ.map .. ":" .. writ.x .. ":" .. writ.y
            local stop = byKey[key]
            if not stop then
                stop = { key = key, npc = writ.npc, zone = writ.zone, continent = writ.continent, map = writ.map, x = writ.x, y = writ.y, writs = {} }
                byKey[key] = stop
                stops[#stops + 1] = stop
            end
            stop.writs[#stop.writs + 1] = writ
        else
            unknown[#unknown + 1] = writ
        end
    end
    return stops, unknown
end

local function Hypot(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

-- The distance between two points (a stop, or the player: { map, x, y, continent = nil, world = { c, x, y } | nil }).
local function Distance(a, b, useWorld, travel)
    if a.continent and b.continent and a.continent ~= b.continent then return FAR end
    if travel then   -- the way over the zone exits (and a flight), not the straight line over the mountains
        local cost = travel(a, b)
        if cost then return cost end
    end
    if useWorld and a.world and b.world then
        if a.world.c ~= b.world.c then return FAR end
        return Hypot(a.world.x, a.world.y, b.world.x, b.world.y)
    end
    if a.map == b.map then return Hypot(a.x, a.y, b.x, b.y) end
    return MAP_FAR
end

-- Puts the stops in order. `env.world(point)` gives { c, x, y } (the position on the continent) or nil; `env.player` is the player's point or nil;
-- `env.travel(a, b)` (optional) gives the cost of getting from point a to point b in yards of walking (the zone exits, rides and flights, RouteUI.lua)
-- or nil when it does not know: then the straight distance is used.
-- Starts at the stop nearest the player; with no player position at the continent with the most stops, at its first zone by name.
function Ro.Order(stops, env)
    env = env or {}
    local world = env.world
    local list = {}
    for _, stop in ipairs(stops) do
        stop.world = world and world(stop) or nil
        list[#list + 1] = stop
    end
    local useWorld = world ~= nil
    for _, stop in ipairs(list) do if not stop.world then useWorld = false end end
    if env.player and world and not env.player.world then env.player.world = world(env.player) end

    local function Before(a, b)   -- the tie-break of every choice: zone, then the NPC, then the spot (the order never jumps)
        if (a.zone or "") ~= (b.zone or "") then return (a.zone or "") < (b.zone or "") end
        if (a.npc or "") ~= (b.npc or "") then return (a.npc or "") < (b.npc or "") end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end

    local current, ordered = env.player, {}
    if not current then   -- no player position: the continent with the most stops first, its first zone by name
        local count = {}
        for _, stop in ipairs(list) do count[stop.continent or ""] = (count[stop.continent or ""] or 0) + 1 end
        table.sort(list, function(a, b)
            local ca, cb = count[a.continent or ""], count[b.continent or ""]
            if ca ~= cb then return ca > cb end
            if (a.continent or "") ~= (b.continent or "") then return (a.continent or "") < (b.continent or "") end
            return Before(a, b)
        end)
        current = table.remove(list, 1)
        ordered[1] = current
    end
    while #list > 0 do
        local best, bestAt
        for index, stop in ipairs(list) do
            local far = Distance(current, stop, useWorld, env.travel)
            if not best or far < best or (far == best and Before(stop, list[bestAt])) then best, bestAt = far, index end
        end
        current = table.remove(list, bestAt)
        ordered[#ordered + 1] = current
    end
    return ordered
end

-- The position on the continent of a point { map, x, y } (x, y in percent): { c = continent id, x, y } or nil. A HYPOTHESIS (FOR-0229).
function Ro.WorldOf(point)
    local map = _G.C_Map
    if not (F.Has(map, "GetWorldPosFromMapPos") and type(_G.CreateVector2D) == "function") then return nil end
    local ok, continent, position = pcall(map.GetWorldPosFromMapPos, point.map, _G.CreateVector2D(point.x / 100, point.y / 100))
    if not ok then return nil end
    if not (F.Integer(continent, 0, 2147483647) and F.Table(position) and F.Has(position, "GetXY")) then return nil end
    local x, y = position:GetXY()
    if not (F.Number(x) and F.Number(y)) then return nil end
    return { c = continent, x = x, y = y }
end

-- The player's point { map, x, y } (percent) or nil. Only a map some stop is on is useful for the local comparison; the world position covers
-- the rest where the client gives it.
function Ro.PlayerPoint()
    local map = _G.C_Map
    if not (F.Has(map, "GetBestMapForUnit") and F.Has(map, "GetPlayerMapPosition")) then return nil end
    local ok, id = pcall(map.GetBestMapForUnit, "player")
    if not (ok and F.Integer(id, 1, 2147483647)) then return nil end
    local okPosition, position = pcall(map.GetPlayerMapPosition, id, "player")
    if not okPosition then return nil end
    if not (F.Table(position) and F.Has(position, "GetXY")) then return nil end
    local x, y = position:GetXY()
    if not (F.Number(x) and F.Number(y)) then return nil end
    return { map = id, x = x * 100, y = y * 100 }
end

-- The whole plan for `writs` (the ready ones): { steps = { { stop, points, crossing = continent name or nil } }, unknown = n, points = total, world = bool }.
-- `gain(rep)` is what a writ gives this character (Diplomat); `env` as Ro.Order.
function Ro.Plan(writs, gain, env)
    env = env or {}
    local stops, unknown = Ro.Stops(writs)
    local ordered = Ro.Order(stops, env)
    local steps, total, previous = {}, 0, env.startContinent
    for _, stop in ipairs(ordered) do
        local points = 0
        for _, writ in ipairs(stop.writs) do points = points + (gain and gain(writ.rep) or writ.rep) end
        total = total + points
        local crossing = previous and stop.continent and previous ~= stop.continent and stop.continent or nil
        previous = stop.continent or previous
        steps[#steps + 1] = { stop = stop, points = points, crossing = crossing }
    end
    local world = #ordered > 0
    for _, stop in ipairs(ordered) do if not stop.world then world = false end end
    return { steps = steps, unknown = #unknown, points = total, world = world }
end

---------------------------------------------------------------------------
-- The route with the mailbox: writs in the bags and writs waiting in the mailbox, one zone after the other
---------------------------------------------------------------------------

-- The items a writ asks for: { [id] = qty } (the document and the goods).
function Ro.Need(writ)
    local need = { [writ.doc] = 1 }
    for _, good in ipairs(writ.goods) do need[good.id] = (need[good.id] or 0) + good.qty end
    return need
end

-- The writs that can be handed in from the bags and the mailbox together, the richest first when the stock is short.
-- `ctx` = { bags(id), mail(id) (what the mailbox last held), ready (set of quests: writ and goods carried), done(quest), mine(writ), gain(rep) }.
-- Returns { { writ, mail = true when something comes from the mailbox, slots = the stacks to take from it, stacks = the bag slots the writ holds } },
-- the writs ready in the bags first. A writ whose items are not all in the bags and the mailbox together is left out. The result's `missing` lists the
-- writs that are left out for lack of goods while the writ document itself is carried (in the bags or the mailbox): { { writ, items = { { id, qty = how
-- many are lacking } } } }, in the order of the writs.
function Ro.Candidates(writs, ctx)
    local gain = ctx.gain or function(rep) return rep end
    local list = {}
    for _, writ in ipairs(writs) do
        if ctx.mine(writ) and not ctx.done(writ.quest) then list[#list + 1] = writ end
    end
    table.sort(list, function(a, b)
        local ra, rb = ctx.ready[a.quest] == true, ctx.ready[b.quest] == true
        if ra ~= rb then return ra end
        local ga, gb = gain(a.rep), gain(b.rep)
        if ga ~= gb then return ga > gb end
        return a.quest < b.quest
    end)
    local bags, mail, result = {}, {}, { missing = {} }
    local incomplete = {}
    local function Pool(pool, source, id)
        if pool[id] == nil then pool[id] = source(id) end
        return pool[id]
    end
    for _, writ in ipairs(list) do
        local need, slots, ok = Ro.Need(writ), 0, true
        local ids = {}
        for id in pairs(need) do ids[#ids + 1] = id end
        table.sort(ids)
        if ctx.ready[writ.quest] == true then
            for _, id in ipairs(ids) do bags[id] = math.max(0, Pool(bags, ctx.bags, id) - need[id]) end
        else
            for _, id in ipairs(ids) do
                local lack = need[id] - Pool(bags, ctx.bags, id)
                if lack > 0 and Pool(mail, ctx.mail, id) < lack then ok = false end
            end
            if ok then
                for _, id in ipairs(ids) do
                    local have = Pool(bags, ctx.bags, id)
                    local lack = math.max(0, need[id] - have)
                    bags[id] = math.max(0, have - need[id])
                    if lack > 0 then mail[id] = mail[id] - lack; slots = slots + 1 end
                end
            end
        end
        if ok and (ctx.ready[writ.quest] == true or slots > 0) then
            result[#result + 1] = { writ = writ, mail = slots > 0, slots = slots, stacks = 1 + #writ.goods }
        elseif not ok and Pool(bags, ctx.bags, writ.doc) + Pool(mail, ctx.mail, writ.doc) >= 1 then
            incomplete[#incomplete + 1] = writ
        end
    end
    -- Deficit recommendations share only stock left after every feasible route candidate has been selected.
    for _, writ in ipairs(incomplete) do
        local need, items = Ro.Need(writ), {}
        for id, qty in pairs(need) do
            local fromBags = math.min(qty, Pool(bags, ctx.bags, id))
            local fromMail = math.min(qty - fromBags, Pool(mail, ctx.mail, id))
            bags[id], mail[id] = bags[id] - fromBags, mail[id] - fromMail
            local lack = qty - fromBags - fromMail
            if id ~= writ.doc and lack > 0 then items[#items + 1] = { id = id, qty = lack } end
        end
        if #items > 0 then result.missing[#result.missing + 1] = { writ = writ, items = items } end
    end
    return result
end

-- The route in trips: every writ of a zone, then the nearest zone, a continent finished before the next; before a zone whose writs wait in the
-- mailbox a mailbox step (the nearest mailbox of the player's side: the mailbox the way to the zone passes) takes the writs of that zone and, with
-- the free bag slots left, the ones of the nearest zones after it. A hand-in frees the bag slots of its writ (its stacks, less the Coin Pouch it gives),
-- so a full bag is emptied by the zones whose writs are carried before a mailbox is visited. `cands` is Ro.Candidates. `env` = { world, player, travel,
-- free (bag slots now, nil: no limit), mailboxes = { { map, x, y, zone, continent } } }.
-- Returns as Ro.Plan, with steps for a mailbox { stop = { mailbox = true, fetch = { writs }, slots, writs = {} }, points = 0 } and `left` = writs
-- that stayed in the mailbox (no slot, no mailbox known).
function Ro.Trips(cands, gain, env)
    env = env or {}
    local info, writs = {}, {}
    for _, cand in ipairs(cands) do info[cand.writ] = cand; writs[#writs + 1] = cand.writ end
    local stops, unknown = Ro.Stops(writs)
    local world = env.world
    local useWorld = world ~= nil
    local zones, byZone = {}, {}
    for _, stop in ipairs(stops) do
        stop.world = world and world(stop) or nil
        if not stop.world then useWorld = false end
        local key = (stop.continent or "") .. ":" .. (stop.zone or "")
        local zone = byZone[key]
        if not zone then zone = { key = key, writs = {} }; byZone[key] = zone; zones[#zones + 1] = zone end
        for _, writ in ipairs(stop.writs) do zone.writs[#zone.writs + 1] = writ end
    end
    local mailboxes = {}
    for _, box in ipairs(env.mailboxes or {}) do
        local copy = { map = box.map, x = box.x, y = box.y, zone = box.zone, continent = box.continent, name = box.name }
        copy.world = world and world(copy) or nil
        mailboxes[#mailboxes + 1] = copy
    end
    if env.player and world and not env.player.world then env.player.world = world(env.player) end
    -- (remembered per pair of points for this plan: the zone choice below asks for the same leg again and again, and the way over the zone exits is slow to work out)
    local memo = setmetatable({}, { __mode = "k" })
    local function Dist(a, b)
        local row = memo[a]
        if not row then row = setmetatable({}, { __mode = "k" }); memo[a] = row end
        local far = row[b]
        if far == nil then far = Distance(a, b, useWorld, env.travel); row[b] = far end
        return far
    end
    -- The mailboxes worth a travel cost for a leg from a to b: the NEAR_BOXES nearest each end by the straight line (the cost of the way over the zone
    -- exits is worked out for these only: for every mailbox it was seconds of work), the ones on the same map before the others when no continent
    -- position is known.
    local function Near(point)
        local list = {}
        for index, box in ipairs(mailboxes) do
            local far
            if point.world and box.world and point.world.c == box.world.c then far = Hypot(point.world.x, point.world.y, box.world.x, box.world.y)
            elseif point.map == box.map then far = Hypot(point.x, point.y, box.x, box.y)
            else far = FAR end
            list[#list + 1] = { box = box, far = far, index = index }
        end
        table.sort(list, function(a, b)
            if a.far ~= b.far then return a.far < b.far end
            return a.index < b.index
        end)
        local result = {}
        for index = 1, math.min(NEAR_BOXES, #list) do result[index] = list[index].box end
        return result
    end
    local function BoxesFor(a, b)
        local seen, result = {}, {}
        for _, list in ipairs({ Near(a), Near(b) }) do
            for _, box in ipairs(list) do
                if not seen[box] then seen[box] = true; result[#result + 1] = box end
            end
        end
        return result
    end
    local function Before(a, b)
        if (a.zone or "") ~= (b.zone or "") then return (a.zone or "") < (b.zone or "") end
        if (a.npc or "") ~= (b.npc or "") then return (a.npc or "") < (b.npc or "") end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end
    local function StopsOf(list) return (Ro.Stops(list)) end
    for _, zone in ipairs(zones) do   -- (the tie-break of the zones: their first stop)
        zone.first = StopsOf(zone.writs)[1]
        table.sort(zone.writs, function(a, b)
            local ga, gb = gain and gain(a.rep) or a.rep, gain and gain(b.rep) or b.rep
            if ga ~= gb then return ga > gb end
            return a.quest < b.quest
        end)
    end

    local current = env.player
    if not current then   -- no player position: the continent with the most writs first, its first zone by name
        local count = {}
        for _, zone in ipairs(zones) do count[zone.first.continent or ""] = (count[zone.first.continent or ""] or 0) + #zone.writs end
        table.sort(zones, function(a, b)
            local ca, cb = count[a.first.continent or ""], count[b.first.continent or ""]
            if ca ~= cb then return ca > cb end
            return Before(a.first, b.first)
        end)
        current = zones[1] and zones[1].first or nil
    end
    local free = env.free or math.huge
    local fetched, steps, total, previous = {}, {}, 0, env.startContinent
    local boxes = 0

    local function Nearest(from, list)   -- the stop of the list nearest `from`, its distance
        local best, bestAt
        for _, stop in ipairs(list) do
            local far = Dist(from, stop)
            if not best or far < best or (far == best and Before(stop, bestAt)) then best, bestAt = far, stop end
        end
        return bestAt, best
    end
    local function Emit(step)
        local stop = step.stop
        local crossing = previous and stop.continent and previous ~= stop.continent and stop.continent or nil
        previous = stop.continent or previous
        step.crossing = crossing
        total = total + (step.points or 0)
        steps[#steps + 1] = step
    end

    -- What a zone costs to do and to leave: the stops of `now` nearest first from `from` (the walking inside the zone), then the way out of the last one to the
    -- nearest stop of another zone with writs left (nothing when no zone is left: the last zone is left for free). A zone that ends far from where the way on
    -- starts (Winterspring's southern writs: a run back north to the flight master) is done last, where leaving it costs nothing, not before a zone that is a flight away.
    local function WayOut(zone, now, from)
        local rest, at, inside = StopsOf(now), from, 0
        while #rest > 0 do
            local stop, far = Nearest(at, rest)
            for index, other in ipairs(rest) do if other == stop then table.remove(rest, index) break end end
            inside = inside + far
            at = stop
        end
        local out
        for _, other in ipairs(zones) do
            if other ~= zone and #other.writs > 0 then
                local _, far = Nearest(at, StopsOf(other.writs))
                if not out or far < out then out = far end
            end
        end
        return inside + (out or 0)
    end

    while true do
        local best
        for _, zone in ipairs(zones) do
            if #zone.writs > 0 then
                local carried, wait = {}, {}
                for _, writ in ipairs(zone.writs) do
                    if info[writ].mail and not fetched[writ] then wait[#wait + 1] = writ else carried[#carried + 1] = writ end
                end
                local fit, room = {}, free
                for _, writ in ipairs(wait) do
                    if info[writ].slots <= room then fit[#fit + 1] = writ; room = room - info[writ].slots end
                end
                local now = {}
                for _, writ in ipairs(carried) do now[#now + 1] = writ end
                for _, writ in ipairs(fit) do now[#now + 1] = writ end
                if #now > 0 then
                    local target = Nearest(current, StopsOf(now))
                    local cost, box
                    if #fit == 0 then
                        cost = Dist(current, target)
                    else
                        for _, candidate in ipairs(BoxesFor(current, target)) do
                            local through = Dist(current, candidate) + Dist(candidate, target)
                            if not cost or through < cost then cost, box = through, candidate end
                        end
                    end
                    -- a zone whose writs are in the mailbox with no mailbox known is not doable; one whose only writs wait is not either
                    if cost and (#fit == 0 or box) then
                        local rank = cost + WayOut(zone, now, box or current)
                        if not best or rank < best.rank or (rank == best.rank and (cost < best.cost or (cost == best.cost and Before(target, best.target)))) then
                            best = { zone = zone, cost = cost, rank = rank, box = box, fit = fit, now = now, target = target, carried = carried }
                        end
                    end
                end
            end
        end
        if not best then break end
        local zone = best.zone
        local box, fit = best.box, best.fit
        local onTheWay = false
        if not box and free > 0 then   -- a mailbox on the way (a small detour on the leg to the next zone) is visited for the writs waiting there
            local waiting = false
            for _, other in ipairs(zones) do
                for _, writ in ipairs(other.writs) do
                    if info[writ].mail and not fetched[writ] and info[writ].slots <= free then waiting = true end
                end
            end
            if waiting then
                local leg, bestDetour = best.cost, nil
                for _, candidate in ipairs(BoxesFor(current, best.target)) do
                    local detour = Dist(current, candidate) + Dist(candidate, best.target) - leg
                    if detour <= leg * DETOUR and (not bestDetour or detour < bestDetour) then bestDetour, box = detour, candidate end
                end
                onTheWay = box ~= nil
            end
        end
        if box then   -- the mailbox first: the writs of this zone, then the nearest zones' with the slots left
            local take, slots = {}, 0
            for _, writ in ipairs(fit) do take[#take + 1] = writ; slots = slots + info[writ].slots end
            -- the other writs taken with the slots left are the ones whose hand-in lies nearest to ANY stop of the next zone (not only its first), so what is
            -- handed in on the way is taken, and not left to be fetched on a later trip back
            local anchors = StopsOf(best.now)
            local others = {}
            for _, other in ipairs(zones) do
                if other ~= zone then
                    for _, writ in ipairs(other.writs) do
                        if info[writ].mail and not fetched[writ] then
                            local spot = StopsOf({ writ })[1]
                            if spot.continent == best.target.continent then
                                local far = Dist(best.target, spot)
                                for _, anchor in ipairs(anchors) do far = math.min(far, Dist(anchor, spot)) end
                                others[#others + 1] = { writ = writ, far = far }
                            end
                        end
                    end
                end
            end
            table.sort(others, function(a, b)
                if a.far ~= b.far then return a.far < b.far end
                return a.writ.quest < b.writ.quest
            end)
            local room = free - slots
            for _, entry in ipairs(others) do
                if info[entry.writ].slots <= room then take[#take + 1] = entry.writ; room = room - info[entry.writ].slots; slots = slots + info[entry.writ].slots end
            end
            if #take > 0 then
                for _, writ in ipairs(take) do fetched[writ] = true end
                free = free - slots
                boxes = boxes + 1
                local stop = { key = "mailbox:" .. boxes .. ":" .. box.map .. ":" .. box.x .. ":" .. box.y, mailbox = true, npc = "Mailbox", zone = box.zone,
                    continent = box.continent, map = box.map, x = box.x, y = box.y, writs = {}, fetch = take, slots = slots, world = box.world }
                Emit({ stop = stop, points = 0 })
                current = stop
            else
                onTheWay = false
            end
        end
        if not onTheWay then
            -- the stops of the zone, the nearest first
            local rest = StopsOf(best.now)
            while #rest > 0 do
                local stop = Nearest(current, rest)
                for index, other in ipairs(rest) do if other == stop then table.remove(rest, index) break end end
                local points = 0
                for _, writ in ipairs(stop.writs) do
                    points = points + (gain and gain(writ.rep) or writ.rep)
                    free = free + math.max(0, info[writ].stacks - 1)
                end
                Emit({ stop = stop, points = points })
                current = stop
            end
            local handed, keep = {}, {}
            for _, writ in ipairs(best.now) do handed[writ] = true end
            for _, writ in ipairs(zone.writs) do if not handed[writ] then keep[#keep + 1] = writ end end
            zone.writs = keep
        end
    end
    -- With no mailbox step the same stops are also ordered stop by stop (Ro.Order, which may leave a zone and come back); that order is taken when its
    -- travel is clearly shorter (5 %): the zone by zone order is a good one, not a proven shortest
    if boxes == 0 and #steps > 1 then
        local function Cost(list)
            local at, sum = env.player, 0
            for _, stop in ipairs(list) do
                if at then sum = sum + Dist(at, stop) end
                at = stop
            end
            return sum
        end
        local plain = {}
        for _, step in ipairs(steps) do plain[#plain + 1] = step.stop end
        local alternative = Ro.Order((Ro.Stops(writs)), env)
        if Cost(alternative) < Cost(plain) * 0.95 then
            steps, total, previous = {}, 0, env.startContinent
            for _, stop in ipairs(alternative) do
                local points = 0
                for _, writ in ipairs(stop.writs) do points = points + (gain and gain(writ.rep) or writ.rep) end
                Emit({ stop = stop, points = points })
            end
        end
    end
    local left = 0
    for _, zone in ipairs(zones) do left = left + #zone.writs end
    local worldOk = #steps > 0
    for _, step in ipairs(steps) do if not step.stop.world then worldOk = false end end
    return { steps = steps, unknown = #unknown, points = total, world = worldOk, left = left }
end

---------------------------------------------------------------------------
-- The way home: a Hearthstone (or Astral Recall) step where it is quicker than the way to the next stop
---------------------------------------------------------------------------

Ro.STOP_SECONDS = 30   -- the time spent at a stop (the hand-ins, the mailbox): only for the clock the cooldowns run on
Ro.HEARTH_MIN = 90     -- the seconds a hearth must save to be worth a step (the cast and the loading are in the cost, this is the room above them)
Ro.HEARTH_USES = 8     -- the most hearth steps one route gets

-- The step for a way home: the stop table (no writs, `saves` the seconds it is worth).
function Ro.HomeStop(inn, source, index, saving)
    return { key = "hearth:" .. index .. ":" .. inn.map .. ":" .. inn.x .. ":" .. inn.y, hearth = true, npc = source.name, source = source.kind, sourceId = source.id,
        sourceName = source.name, town = inn.town, zone = inn.zone, continent = inn.continent, map = inn.map, x = inn.x, y = inn.y, writs = {}, saves = saving }
end

-- Whether going home NOW is quicker than going from `from` to `stop`: the way home that can be used this moment (its cooldown has run out) and the seconds
-- it saves, or nil. `env` as for Ro.Hearths. A cost that is not known, or a saving under Ro.HEARTH_MIN, is nil.
function Ro.HomeNow(env, from, stop)
    local hearth = env and env.hearth
    if not (hearth and hearth.inn and F.Table(hearth.sources) and env.travel and F.Number(env.speed) and env.speed > 0 and from and stop) then return nil end
    local home = { map = hearth.inn.map, x = hearth.inn.x, y = hearth.inn.y }
    local directYards, viaYards = env.travel(from, stop), env.travel(home, stop)
    if not (directYards and viaYards) then return nil end
    local saving = directYards / env.speed - ((hearth.cast or 10) + viaYards / env.speed)
    if saving < Ro.HEARTH_MIN then return nil end
    for _, source in ipairs(hearth.sources) do
        if (source.left or 0) <= 0 then return source, saving end
    end
    return nil
end

-- Puts "Use Hearthstone" steps into `plan` (Ro.Trips) where going home first is quicker than the way from the step before. `env.hearth` =
-- { inn = { map, x, y, zone, town, continent }, sources = { { kind, id, name, cooldown, left } }, cast }: what the character can use and where it lands.
-- The route runs on a clock (the legs, the cast, Ro.STOP_SECONDS a stop) so a cooldown that runs out during the route frees the hearth again: a source
-- is used at a leg only when its cooldown has run out by the time that leg starts, and again one cooldown after each use. Of the legs of one
-- cooldown window the one where it saves most is taken. `env.travel(a, b)` is the cost in yards of walking, `env.speed` the yards a second.
-- A leg whose cost is not known is not a place for a hearth. Returns the plan (steps changed in place).
function Ro.Hearths(plan, env)
    local hearth = env and env.hearth
    plan.hearthNotes = {}
    if not (hearth and hearth.inn and F.Table(hearth.sources) and #hearth.sources > 0 and env.travel and F.Number(env.speed) and env.speed > 0) then
        plan.hearthNotes[1] = "no trip home was weighed: " .. (not (env and env.hearth) and "no way home was found (no Hearthstone in the bags, no Astral Recall) or the bind place is not in the list of innkeepers"
            or "the planner was not given what it needs")
        return plan
    end
    local inn, cast = hearth.inn, hearth.cast or 10
    local home = { map = inn.map, x = inn.x, y = inn.y }
    local function Seconds(a, b)
        local yards = a and b and env.travel(a, b)
        return yards and yards / env.speed or nil
    end
    local ready = {}
    for index, source in ipairs(hearth.sources) do ready[index] = source.left or 0 end
    for _ = 1, Ro.HEARTH_USES do
        local candidates, at, clock, before = {}, env.player, 0, nil
        for index, step in ipairs(plan.steps) do
            local stop = step.stop
            if stop.hearth then
                at, clock, before = home, clock + cast, true
            else
                local direct, via = Seconds(at, stop), Seconds(home, stop)
                if direct and via and not before then
                    for number, source in ipairs(hearth.sources) do
                        local saving = direct - (cast + via)
                        if ready[number] <= clock and saving >= Ro.HEARTH_MIN then
                            candidates[#candidates + 1] = { index = index, source = number, saving = saving, at = clock }
                        end
                    end
                end
                clock, at, before = clock + (direct or 0) + Ro.STOP_SECONDS, stop, false
            end
        end
        local best
        if #candidates > 0 then
            local window = candidates[1].at + (hearth.sources[candidates[1].source].cooldown or 3600)
            for _, candidate in ipairs(candidates) do
                if candidate.at < window and (not best or candidate.saving > best.saving) then best = candidate end
            end
        end
        if not best then break end
        local source = hearth.sources[best.source]
        table.insert(plan.steps, best.index, { points = 0, stop = Ro.HomeStop(inn, source, best.index, best.saving) })
        ready[best.source] = best.at + (source.cooldown or 3600)
    end
    -- why each leg of the final route got a hearth or not (/dcw hearth)
    do
        local at, clock = env.player, 0
        local notes = plan.hearthNotes
        notes[1] = string.format("bound at %s, %s; %s", tostring(inn.town), tostring(inn.zone), (function()
            local list = {}
            for number, source in ipairs(hearth.sources) do list[#list + 1] = string.format("%s ready in %ds", source.name, math.max(0, math.floor(source.left or 0))) end
            return table.concat(list, ", ")
        end)())
        for index, step in ipairs(plan.steps) do
            local stop = step.stop
            if stop.hearth then
                at, clock = home, clock + cast
                notes[#notes + 1] = string.format("step %d: trip home (saves about %ds)", index, math.floor(stop.saves or 0))
            else
                local direct, via = Seconds(at, stop), Seconds(home, stop)
                notes[#notes + 1] = string.format("step %d %s (%s): from the step before %s, from home %s%s", index, tostring(stop.npc), tostring(stop.zone),
                    direct and (math.floor(direct) .. " s") or "unknown", via and (math.floor(via) .. " s") or "unknown",
                    (direct and via) and string.format(", the trip home would save %d s (needs %d)", math.floor(direct - (cast + via)), Ro.HEARTH_MIN) or "")
                clock, at = clock + (direct or 0) + Ro.STOP_SECONDS, stop
            end
        end
    end
    -- the continent changes again: a hearth ends on the inn's continent
    local previous = env.startContinent
    for _, step in ipairs(plan.steps) do
        local continent = step.stop.continent
        step.crossing = previous and continent and previous ~= continent and continent or nil
        previous = continent or previous
    end
    return plan
end

---------------------------------------------------------------------------
-- Teleport spells (Teleport.lua): a druid's Teleport: Moonglade, a mage's city teleports
---------------------------------------------------------------------------

Ro.TELEPORT_MIN = 90   -- the seconds a teleport must save to be worth a step (as Ro.HEARTH_MIN)

-- The step for a teleport spell: a trip home's step (`hearth`) that lands where the spell does (the planner and the window treat it as one) and `teleport`.
function Ro.TeleportStop(source, index, saving)
    local dest = source.dest
    return { key = "teleport:" .. index .. ":" .. source.id, hearth = true, teleport = true, npc = source.name, source = "spell", sourceId = source.id,
        sourceName = source.name, town = dest.town, zone = dest.zone, continent = dest.continent, map = dest.map, x = dest.x, y = dest.y, writs = {}, saves = saving,
        rune = source.rune == true }
end

-- The step that buys the runes: at a vendor of Data\Teleports.lua, no writs.
function Ro.VendorStop(vendor, item, qty, index)
    return { key = "vendor:" .. index .. ":" .. item.id, vendor = true, npc = "Buy " .. qty .. " " .. item.name, buy = { id = item.id, name = item.name, qty = qty },
        town = vendor.town, zone = vendor.zone, continent = vendor.continent, map = vendor.map, x = vendor.x, y = vendor.y, writs = {} }
end

local function Spot(stop) return { map = stop.map, x = stop.x, y = stop.y } end

-- The seconds a list of steps takes from `env.player`: the legs (an unknown leg counts 0), a cast for each teleport or trip home, Ro.STOP_SECONDS a stop.
local function StepsSeconds(steps, env)
    local at, total = env.player, 0
    for _, step in ipairs(steps) do
        local stop = step.stop
        if stop.hearth then
            total, at = total + (stop.teleport and F.Teleport and F.Teleport.CAST or 10), Spot(stop)
        else
            local yards = at and env.travel(at, stop)
            total, at = total + (yards and yards / env.speed or 0) + Ro.STOP_SECONDS, stop
        end
    end
    return total
end

-- One pass over `steps` that puts a teleport before each stop it saves at least Ro.TELEPORT_MIN seconds on (the best of the spells), as many as `runes` allow
-- (a spell that uses a rune uses one each). Returns the new list and the runes used. Teleports already in the list are not looked at again.
local function TeleportPass(steps, env, tele, runes)
    local out, at, before, used = {}, env.player, false, 0
    local cast = tele.cast or 10
    local budget = runes   -- the runes there are to cast with: the bags', and what a purchase step in the list adds once it is reached
    for _, step in ipairs(steps) do
        local stop = step.stop
        if stop.hearth or stop.vendor then
            if stop.vendor then
                stop.buy.before = used   -- (the casts before this step use the runes of the bags)
                budget = budget + (stop.buy.qty or 0)
            end
            at, before = Spot(stop), stop.hearth == true
            out[#out + 1] = step
        else
            local direct = at and env.travel(at, stop)
            direct = direct and direct / env.speed or nil
            local best
            if direct and not before then
                for _, source in ipairs(tele.sources) do
                    if not source.rune or used < budget then
                        local via = env.travel(Spot(source.dest), stop)
                        local saving = via and direct - (cast + via / env.speed) or nil
                        if saving and saving >= Ro.TELEPORT_MIN and (not best or saving > best.saving) then best = { source = source, saving = saving } end
                    end
                end
            end
            if best then
                out[#out + 1] = { points = 0, stop = Ro.TeleportStop(best.source, #out + 1, best.saving) }
                if best.source.rune then used = used + 1 end
                at = Spot(best.source.dest)
            end
            out[#out + 1] = step
            at, before = stop, false
        end
    end
    return out, used
end

-- Puts teleport steps into `plan` (Ro.Trips, after Ro.Hearths) where casting is quicker than the way from the step before. `env.teleport` = Teleport.Env(): { sources,
-- runes (the casts the bags cover), buy (a mage who needs runes), cast }. A mage with too few runes gets a step that buys the missing ones at the nearest vendor
-- (after the first mailbox step when the route has one, else first) when the route, with the buying and the trip, is quicker than the one the bags allow.
function Ro.Teleports(plan, env)
    local tele = env and env.teleport
    plan.teleportNotes = {}
    local notes = plan.teleportNotes
    if not (tele and F.Table(tele.sources) and #tele.sources > 0 and env.travel and F.Number(env.speed) and env.speed > 0) then
        notes[1] = "no teleport was weighed: " .. (not (env and env.teleport) and "no teleport spell is known" or "the planner was not given what it needs")
        return plan
    end
    local base = plan.steps
    local owned = tele.runes or 0
    local steps, used = TeleportPass(base, env, tele, owned)
    notes[#notes + 1] = string.format("%d teleport spell(s) known, runes for %s", #tele.sources, owned == math.huge and "any number" or tostring(owned))
    if tele.buy and owned ~= math.huge and F.Teleport then
        local wanted, wantedUsed = TeleportPass(base, env, tele, math.huge)
        if wantedUsed > used then
            -- the vendor goes after the first mailbox step, else first; the teleports are planned again from there
            local at, position = env.player, 1
            for index, step in ipairs(base) do
                if step.stop.mailbox then position, at = index + 1, Spot(step.stop); break end
            end
            local vendor = F.Teleport.Vendor(at, env.travel)
            local item = F.TELEPORT_RUNE
            if vendor and item then
                local with = {}
                for index, step in ipairs(base) do
                    if index == position then with[#with + 1] = { points = 0, stop = Ro.VendorStop(vendor, item, wantedUsed - owned, #with + 1) } end
                    with[#with + 1] = step
                end
                if position > #base then with[#with + 1] = { points = 0, stop = Ro.VendorStop(vendor, item, wantedUsed - owned, #with + 1) } end
                local planned, plannedUsed = TeleportPass(with, env, tele, owned)
                local have, buy = StepsSeconds(steps, env), StepsSeconds(planned, env)
                notes[#notes + 1] = string.format("%d rune(s) more would allow %d cast(s): %ds without buying, %ds with the trip to %s", wantedUsed - owned, wantedUsed, math.floor(have),
                    math.floor(buy), tostring(vendor.town))
                if buy < have and plannedUsed > owned then
                    steps, used = planned, plannedUsed
                    for _, step in ipairs(steps) do
                        if step.stop.vendor then
                            step.stop.buy.qty = plannedUsed - owned   -- (the casts of the route less the runes already carried)
                            step.stop.buy.total = plannedUsed - (step.stop.buy.before or 0)   -- (the bags hold this many once it is done: what the casts after it use)
                            step.stop.npc = "Buy " .. step.stop.buy.qty .. " " .. step.stop.buy.name
                        end
                    end
                end
            end
        end
    end
    -- the stops of the zone a teleport lands in are put in the order that is nearest from where it lands (the trips were ordered from where the player stood)
    local function ZoneKey(stop) return (stop.continent or "") .. ":" .. (stop.zone or "") end
    local function Plain(stop) return not (stop.hearth or stop.mailbox or stop.vendor) end
    local function Cost(from, list)
        local at, total = from, 0
        for _, step in ipairs(list) do
            local yards = env.travel(at, step.stop)
            if not yards then return nil end
            total, at = total + yards, step.stop
        end
        return total
    end
    for index, step in ipairs(steps) do
        local after = steps[index + 1]
        if step.stop.teleport and after and Plain(after.stop) then
            local key, last = ZoneKey(after.stop), index + 1
            while steps[last + 1] and Plain(steps[last + 1].stop) and ZoneKey(steps[last + 1].stop) == key do last = last + 1 end
            if last > index + 1 then
                local run = {}
                for i = index + 1, last do run[#run + 1] = steps[i] end
                local from, left, ordered = Spot(step.stop), {}, {}
                for _, item in ipairs(run) do left[#left + 1] = item end
                while #left > 0 do
                    local best, bestAt, bestYards
                    for i, item in ipairs(left) do
                        local yards = env.travel(from, item.stop)
                        if yards and (not bestYards or yards < bestYards) then best, bestAt, bestYards = i, item, yards end
                    end
                    if not best then ordered = nil; break end
                    table.remove(left, best)
                    ordered[#ordered + 1] = bestAt
                    from = bestAt.stop
                end
                local was, now = Cost(Spot(step.stop), run), ordered and Cost(Spot(step.stop), ordered)
                if ordered and was and now and now < was then
                    for offset, item in ipairs(ordered) do steps[index + offset] = item end
                    notes[#notes + 1] = string.format("step %d: the stops after it are put nearest first (%d yards instead of %d)", index, math.floor(now), math.floor(was))
                end
            end
        end
    end
    plan.steps = steps
    for index, step in ipairs(steps) do
        if step.stop.teleport then notes[#notes + 1] = string.format("step %d: %s (saves about %ds)", index, tostring(step.stop.sourceName), math.floor(step.stop.saves or 0)) end
        if step.stop.vendor then notes[#notes + 1] = string.format("step %d: %s at %s", index, tostring(step.stop.npc), tostring(step.stop.town)) end
    end
    -- the continent changes again: a teleport ends on its own continent
    local previous = env.startContinent
    for _, step in ipairs(steps) do
        local continent = step.stop.continent
        step.crossing = previous and continent and previous ~= continent and continent or nil
        previous = continent or previous
    end
    return plan
end

-- Whether a flight beats walking, and which flight. Times in seconds from yards: on the ground, in the air, and what taking a flight costs
-- (finding the flight master, waiting, taking off). These are the addon's own estimates, NOT game data. `player` and `stop` are positions on the
-- continent { c, x, y } (Ro.WorldOf); `nodes` are the known flight nodes ({ id, name, world = { c, x, y } }). Returns nil when walking is as good,
-- else { from = the node nearest the player, to = the node nearest the stop, walk = yards on foot, saved = seconds }. Every known node is taken
-- as reachable from every other one (what the flight map listed from Booty Bay, FOR-0230).
-- WINDING: the way on foot is longer than the straight line (hills, water, one pass between two zones: Ironforge to Menethil Harbor is a straight
-- 1100 yards in the air and a long loop by Loch Modan on the ground), so the straight walk is multiplied.
Ro.RUN, Ro.FLY, Ro.WAIT, Ro.MARGIN, Ro.WINDING = 10, 30, 15, 10, 1.5   -- (RUN: the speed used when the client does not tell the player's own)

-- How fast the player travels on the ground, yards a second, for weighing a flight against walking. It is read, in this order: (1) the Riding skill
-- (the skill line named "Riding": 75 is a +60 % mount, 150 and more +100 %, on the base run speed of 7); (2) the run speed seen while mounted
-- (GetUnitSpeed, kept in the saved settings by Ro.NoteSpeed); (3) the run speed the client reports on foot; (4) Ro.RUN. A HYPOTHESIS on Forever
-- (FOR-0246): the skill line name and GetUnitSpeed are the Classic calls. Returns the speed and where it came from.
Ro.BASE_SPEED = 7
local RIDING_BONUS = { { 150, 1.0 }, { 75, 0.6 } }   -- { riding skill needed, speed bonus }

-- The speed bonus of the Riding skill ({ bonus, rank }) or nil when the skill cannot be read or is not learned.
function Ro.RidingBonus()
    if type(_G.GetNumSkillLines) ~= "function" or type(_G.GetSkillLineInfo) ~= "function" then return nil end
    local ok, count = pcall(_G.GetNumSkillLines)
    if not (ok and F.Integer(count, 0, 500)) then return nil end
    for index = 1, count do
        local read, name, header, _, rank = pcall(_G.GetSkillLineInfo, index)
        if read and F.Readable(name) and name == "Riding" and header ~= true and F.Integer(rank, 0, 1000) then
            for _, step in ipairs(RIDING_BONUS) do
                if rank >= step[1] then return step[2], rank end
            end
            return nil
        end
    end
    return nil
end

-- The run speed the client reports ("run" is the second value of GetUnitSpeed), nil when it does not.
local function RunSpeed()
    if type(_G.GetUnitSpeed) ~= "function" then return nil end
    local ok, _, run = pcall(_G.GetUnitSpeed, "player")
    if ok and F.Readable(run) and F.Number(run) and run > 0 and run < 100 then return run end
    return nil
end

-- What raises the mounted speed besides the Riding skill, read from Wowhead Forever's item pages (2026-12-09, GD-0016). The sources ADD to each other and to the
-- Riding skill's: 100 % + 60 % + 3 % is 163 % of the base run speed, not 160 % times 1.03. Two exceptions:
--   * the sources whose text says "This effect does not stack with similar effects" (Outrider's Gloves, Xorothian Footwraps, 5 % each): of those and the
--     sum of the others only the HIGHEST counts (the human: a sum of 9 % beats a single 5 %);
--   * the Gift of Galloping (+10 %, "stacking with all other mounted movement speed bonuses"): added on top of whatever counts.
-- `zones` = the maps a source works in (all when absent). The enchant numbers 464 and 930 are Classic's, and the name of the Gift's aura, UNVERIFIED.
local DESERT = { [1446] = true, [1451] = true, [1418] = true }                   -- Tanaris, Silithus, Badlands: "Desert areas" (a guess at the list)
local PLAGUELANDS = { [1422] = true, [1423] = true }
Ro.STACKING = {
    items = {
        [11122] = { 0.03, "Carrot on a Stick" },                                   -- trinket
        [274648] = { 0.07, "The Desert Rose", zones = DESERT },                    -- trinket: "in Desert areas"
        [284266] = { 0.06, "Wintersaber Hide Lined Gloves", zones = { [1452] = true } },   -- "in Winterspring"
    },
    enchants = { [464] = { 0.04, "Mithril Spurs" }, [930] = { 0.02, "Riding Skill (gloves)" } },
    set = { name = "Rider of the Plaguelands", bonus = 0.05, need = 2, items = { [284100] = true, [284101] = true, [284102] = true }, zones = PLAGUELANDS },
}
Ro.SINGLE = {
    items = { [287010] = { 0.05, "Outrider's Gloves" }, [282631] = { 0.05, "Xorothian Footwraps" } },
}
Ro.GIFT = { name = "Gift of Galloping", bonus = 0.10 }
-- The paladin talent Pursuit of Justice (spell 26022, a passive with a hidden aura): "Mod Mounted Speed % - Doesn't Stack with Anything", +8 % at rank 1 and
-- +15 % at rank 2, so it competes with the two 5 % items for the single highest.
Ro.PURSUIT = { id = 26022, name = "Pursuit of Justice", bonus = { 0.08, 0.15 } }

-- The aura of that name on the player, read the way the client allows: the retail call, else the buff list.
local function HasBuff(name)
    local auras = _G.C_UnitAuras
    if type(auras) == "table" and type(auras.GetAuraDataBySpellName) == "function" then
        local ok, data = pcall(auras.GetAuraDataBySpellName, "player", name)
        if ok and data then return true end
        if ok then return false end
    end
    if type(_G.UnitBuff) == "function" then
        for index = 1, 40 do
            local ok, buff = pcall(_G.UnitBuff, "player", index)
            if not ok or buff == nil then break end
            if buff == name then return true end
        end
    end
    return false
end

-- The rank of Pursuit of Justice the player has (0 = none): the talent list by name where the client gives it, else the spell being known (then rank 1, the lowest: a
-- speed seen on a mount corrects it). HYPOTHESIS on Forever: the Classic talent calls.
local function PursuitRank()
    if type(_G.GetNumTalentTabs) == "function" and type(_G.GetNumTalents) == "function" and type(_G.GetTalentInfo) == "function" then
        local okTabs, tabs = pcall(_G.GetNumTalentTabs)
        if okTabs and F.Integer(tabs, 0, 10) then
            for tab = 1, tabs do
                local okCount, count = pcall(_G.GetNumTalents, tab)
                if okCount and F.Integer(count, 0, 100) then
                    for index = 1, count do
                        local ok, name, _, _, _, rank = pcall(_G.GetTalentInfo, tab, index)
                        if ok and name == Ro.PURSUIT.name then return F.Integer(rank, 0, 2) and rank or 0 end
                    end
                end
            end
        end
    end
    local known = _G.IsPlayerSpell or _G.IsSpellKnown
    if type(known) == "function" then
        local ok, result = pcall(known, Ro.PURSUIT.id)
        if ok and result == true then return 1 end
    end
    return 0
end

-- What the player wears and has on, read once: the item numbers (and how many of a set), the enchant numbers and whether the buff is on.
-- Cached until the gear is read again (Ro.CheckSpeed, a change of equipment).
local function Worn()
    if Ro.worn then return Ro.worn end
    local worn = { items = {}, enchants = {}, set = 0, buff = false }
    if type(_G.GetInventoryItemID) == "function" then
        for slot = 1, 19 do
            local okId, id = pcall(_G.GetInventoryItemID, "player", slot)
            if okId and F.Integer(id, 1, 2147483647) then
                worn.items[id] = true
                if Ro.STACKING.set.items[id] then worn.set = worn.set + 1 end
            end
            if type(_G.GetInventoryItemLink) == "function" then
                local okLink, link = pcall(_G.GetInventoryItemLink, "player", slot)
                local enchant = okLink and F.String(link) and tonumber(link:match("item:%d+:(%d+)")) or nil
                if enchant and enchant > 0 then worn.enchants[enchant] = true end
            end
        end
    end
    worn.buff = HasBuff(Ro.GIFT.name)
    worn.pursuit = PursuitRank()
    Ro.worn = worn
    return worn
end

-- The mounted-speed bonus the gear gives in a zone (`map`: a uiMapID, nil = none of the zone sources): the total as a fraction and the list of what makes it
-- up, { name, bonus }. The sum of the sources that stack, or the single highest of those that do not (the two 5 % items, Pursuit of Justice), whichever is MORE; then the
-- Gift of Galloping on top.
function Ro.GearBonus(map)
    local worn = Worn()
    local sum, group = 0, {}
    local function Add(name, bonus) sum = sum + bonus; group[#group + 1] = { name, bonus } end
    for id, entry in pairs(Ro.STACKING.items) do
        if worn.items[id] and (not entry.zones or (map and entry.zones[map])) then Add(entry[2], entry[1]) end
    end
    for id, entry in pairs(Ro.STACKING.enchants) do
        if worn.enchants[id] then Add(entry[2], entry[1]) end
    end
    local set = Ro.STACKING.set
    if worn.set >= set.need and (map and set.zones[map]) then Add(set.name, set.bonus) end
    table.sort(group, function(a, b) return a[1] < b[1] end)
    local best
    for id, entry in pairs(Ro.SINGLE.items) do
        if worn.items[id] and (not best or entry[1] > best[2]) then best = { entry[2], entry[1] } end
    end
    if worn.pursuit and worn.pursuit > 0 then
        local bonus = Ro.PURSUIT.bonus[math.min(worn.pursuit, #Ro.PURSUIT.bonus)]
        if not best or bonus > best[2] then best = { Ro.PURSUIT.name, bonus } end
    end
    local total, list = sum, group
    if best and best[2] > sum then total, list = best[2], { best } end
    if worn.buff then
        total = total + Ro.GIFT.bonus
        local copy = {}
        for index, entry in ipairs(list) do copy[index] = entry end
        list = copy
        list[#list + 1] = { Ro.GIFT.name, Ro.GIFT.bonus }
    end
    return total, list
end

-- The gear and the Riding skill as one text: what a speed seen on a mount was seen with (a change of either makes the speed seen stale).
local function Signature(map)
    local bonus = Ro.RidingBonus()
    return tostring(bonus or "-") .. "/" .. tostring((Ro.GearBonus(map)))
end

-- The map the player is in (a uiMapID), nil when it cannot be read.
local function PlayerMap()
    local player = Ro.PlayerPoint()
    return player and player.map or nil
end

-- Kept while the player rides a ground mount (not on a flight path): the speed of the mount the player really has, with the skill and the gear it was
-- seen with.
function Ro.NoteSpeed()
    if not (F.db and type(_G.IsMounted) == "function" and _G.IsMounted() == true) then return end
    if type(_G.UnitOnTaxi) == "function" and _G.UnitOnTaxi("player") == true then return end
    local run = RunSpeed()
    if run and run > Ro.BASE_SPEED + 0.5 and run < 40 then F.db.rideSpeed, F.db.rideSig = run, Signature(PlayerMap()) end
end

-- The speed is worked out again (the worn gear and the buff are read afresh): called when the Start button is pressed and when the gear changes.
-- Returns the speed, where it came from and a text of the parts ("Riding 75 +60%, Carrot on a Stick +3%: 163 % of the run speed").
function Ro.CheckSpeed()
    Ro.worn = nil
    local map = PlayerMap()
    local speed, source = Ro.Speed(map)
    local bonus, rank = Ro.RidingBonus()
    local parts = {}
    if bonus then parts[#parts + 1] = string.format("Riding %d +%d%%", rank, math.floor(bonus * 100 + 0.5)) end
    for _, entry in ipairs(select(2, Ro.GearBonus(map))) do parts[#parts + 1] = string.format("%s +%d%%", entry[1], math.floor(entry[2] * 100 + 0.5)) end
    local text = string.format("%d %% of the run speed (%s)", math.floor(speed / Ro.BASE_SPEED * 100 + 0.5), source)
    if #parts > 0 then text = table.concat(parts, ", ") .. ": " .. text end
    return speed, source, text
end

-- The travel speed in yards a second for a zone (`map`, default the one the player is in: the zone sources work only there).
function Ro.Speed(map)
    if Ro.speedOverride then return Ro.speedOverride, "set" end
    map = map or PlayerMap()
    local bonus, rank = Ro.RidingBonus()
    if bonus then
        local gear, list = Ro.GearBonus(map)
        -- a speed seen on a mount with this very skill and gear is the truest (a mount's own speed, a talent or a buff the lists above do not know)
        local seen = F.db and F.db.rideSpeed
        if F.Number(seen) and seen > Ro.BASE_SPEED and F.db.rideSig == Signature(map) then return seen, "mount seen" end
        return Ro.BASE_SPEED * (1 + bonus + gear), "Riding " .. rank .. (#list > 0 and (" and " .. F.Style.Plural(#list, "item", "items")) or "")
    end
    local saved = F.db and F.db.rideSpeed
    if F.Number(saved) and saved > Ro.BASE_SPEED then return saved, "mount seen" end
    local run = RunSpeed()
    if run then return run, "on foot" end
    return Ro.RUN, "estimate"
end

-- The flight node nearest each end: from, yards to it, to, yards from it. `walker` (optional) = { toNode(node), fromNode(node) } gives the yards of the
-- real way on foot (over the zone exits, Zones.WalkYards: nil when it cannot say) from the player to a node and from a node to the stop; "nearest" is then
-- by that way, not the straight line: a master over a steep hill in the next zone is not the near one.
local function NearestNodes(player, stop, nodes, walker)
    local from, fromAt, to, toAt
    for _, node in ipairs(nodes) do
        local world = node.world
        if world and world.c == player.c then
            local near = walker and walker.toNode(node) or Hypot(player.x, player.y, world.x, world.y)
            if not fromAt or near < fromAt then from, fromAt = node, near end
            local far = walker and walker.fromNode(node) or Hypot(stop.x, stop.y, world.x, world.y)
            if not toAt or far < toAt then to, toAt = node, far end
        end
    end
    return from, fromAt, to, toAt
end

-- The seconds a flight between two nodes takes in the air: the time of the table or the player's own flights (Taxi.lua T.Seconds) when it has one,
-- else the straight line at Ro.FLY yards a second. Second value: "measured", "table" or "estimate".
local function AirSeconds(from, to)
    local known, source = nil, nil
    if F.Taxi and F.Taxi.Seconds then known, source = F.Taxi.Seconds(from, to) end
    if known then return known, source end
    return Hypot(from.world.x, from.world.y, to.world.x, to.world.y) / Ro.FLY, "estimate"
end
Ro.AirSeconds = AirSeconds

-- The seconds a flight from the player to the stop takes (the same estimate as Ro.Flight), or nil when there is no usable pair of nodes.
function Ro.FlightSeconds(player, stop, nodes, speed, walker)
    if not (player and stop and nodes) or player.c ~= stop.c then return nil end
    local from, fromAt, to, toAt = NearestNodes(player, stop, nodes, walker)
    if not (from and to) or from.id == to.id then return nil end
    speed = speed or Ro.Speed()
    return fromAt / speed + Ro.WAIT + (AirSeconds(from, to)) + toAt / speed
end

-- A second value says why there is no flight (for /dcw leg). `walkYards` (optional) is the real way on foot (over the zone exits, Zones.WalkYards);
-- without it the straight line times Ro.WINDING stands for it.
function Ro.Flight(player, stop, nodes, walkYards, speed, walker)
    if not (player and stop) then return nil, "the player's or the stop's place on the continent cannot be read" end
    if player.c ~= stop.c then return nil, "another continent (player " .. tostring(player.c) .. ", stop " .. tostring(stop.c) .. ")" end
    if not nodes then return nil, "no flight nodes for this continent" end
    local from, fromAt, to, toAt = NearestNodes(player, stop, nodes, walker)
    if not (from and to) then return nil, "no flight node has a place on this continent" end
    if from.id == to.id then return nil, "the node nearest the player and the node nearest the stop are the same (" .. tostring(from.name) .. ")" end
    local straight = Hypot(player.x, player.y, stop.x, stop.y)
    local walk = walkYards or straight * Ro.WINDING
    local air, source = AirSeconds(from, to)
    speed = speed or Ro.Speed()
    local walking = walk / speed
    local flying = fromAt / speed + Ro.WAIT + air + toAt / speed
    if flying + Ro.MARGIN >= walking then
        return nil, string.format("walking is as good: %ds on foot against %ds by air (%s to %s, %d yards to the first, %d from the last)",
            walking, flying, tostring(from.name), tostring(to.name), fromAt, toAt)
    end
    return { from = from, to = to, walk = walk, straight = straight, saved = walking - flying, air = air, source = source, flying = flying, walking = walking }
end
