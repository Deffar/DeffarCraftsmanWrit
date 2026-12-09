-- Deffar Craftsman's Writ: the way from the zone the player is in to the zone of a stop, over the places where one zone's map crosses into the
-- next and the boats, zeppelins, trams and portals between maps (Data\Zones.lua). Plain functions, no frames. The route's arrow and pin go to the exit of the zone the player is in, then, in the next zone,
-- to its exit, and so on; the stop itself once the player is in its zone (RouteUI.lua, U.Leg).
--
-- The way is the cheapest in yards walked between the places (Dijkstra over the maps): from the player's spot to an exit, the arrival spot of that
-- crossing on the next map (the exit of that map that leads back, the nearest one when there are several) to its next exit, and so on. Yards come
-- from the map's size when `env.size(map)` gives it, else a map counts as 1000 yards across.
local _, F = ...
local Z = {}
F.Zones = Z

-- What taking a boat, zeppelin, tram or portal costs, in yards of walking (the addon's own estimate of the wait and the ride in seconds at 10 yards
-- a second, NOT game data): so a ride is chosen over a long walk and not over a short one.
Z.RIDE = { boat = 1200, zeppelin = 1200, tram = 300, portal = 100 }

-- What the player is told on arriving at a boarding place.
Z.WAIT = { boat = "Wait for the boat", zeppelin = "Wait for the zeppelin", tram = "Wait for the tram", portal = "Step into the portal" }

-- The race keys a ride can be limited to (`race = "skyborne"` in Data\Zones.lua) and the words of the player's race name that match each: the Skyborne Portal
-- of Dalaran is for the sky elves. The race name is read from the client (UnitRace: the name in the player's language and the English one).
Z.RACE_WORDS = { skyborne = { "skyborne", "sky elf", "sky elves", "high elf" } }

-- The player's race names in lower case ("skyborne skyborne"), "" when the client does not say.
function Z.MyRace()
    if type(_G.UnitRace) ~= "function" then return "" end
    local ok, localized, english = pcall(_G.UnitRace, "player")
    if not ok then return "" end
    return (tostring(localized or "") .. " " .. tostring(english or "")):lower()
end

-- Whether a ride's race limit lets the player take it (no limit: yes). `race` is Z.MyRace()'s text.
local function RaceAllows(e, race)
    if not e.race then return true end
    for _, word in ipairs(Z.RACE_WORDS[e.race] or { e.race }) do
        if race:find(word, 1, true) then return true end
    end
    return false
end

-- The point where a crossing from `map` through exit `e` arrives on the next map: that map's exit leading back, the nearest one to `e` (by
-- `env.world(point)`, the position on the continent) when several lead back, else the first.
local function Arrival(exits, map, e, env)
    local best, bestAt
    for _, back in ipairs(exits[e.to] or {}) do
        if back.to == map and back.kind == e.kind then
            if not env.world then return back.x, back.y end
            local a, b = env.world({ map = map, x = e.x, y = e.y }), env.world({ map = e.to, x = back.x, y = back.y })
            local far = (a and b and a.c == b.c) and math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) or 1e9
            if not best or far < best then best, bestAt = far, back end
        end
    end
    if bestAt then return bestAt.x, bestAt.y end
    if e.kind then   -- a ride with no pin leading back (a boat that goes on to a second port): a pin of the same kind there, else the pin itself
        for _, back in ipairs(exits[e.to] or {}) do if back.kind == e.kind then return back.x, back.y end end
    end
    return e.x, e.y
end

local function Size(map, env)
    local w, h = 1000, 1000
    if env.size then
        local sw, sh = env.size(map)
        if F.Number(sw) and F.Number(sh) and sw > 0 and sh > 0 then w, h = sw, sh end
    end
    return w, h
end

local function Straight(map, ax, ay, bx, by, env)
    local w, h = Size(map, env)
    local dx, dy = (ax - bx) * w / 100, (ay - by) * h / 100
    return math.sqrt(dx * dx + dy * dy)
end

-- Within this many yards of an opening in a ridge the player counts as through it.
Z.PASS_NEAR = 30

-- The opening in a ridge (Data\Passes.lua) a walk from a to b on one map has to go through: the ridge lies between the two (the straight line from a to b crosses
-- it, or a bend of it), and a is not at the opening yet. nil when the way is open. `a`, `b` = { x, y } in percent on `map`.
function Z.Pass(map, a, b, env)
    env = env or {}
    for _, pass in ipairs((env.passes or F.ZONE_PASSES or {})[map] or {}) do
        local wall = pass.wall
        if wall and Straight(map, a.x, a.y, pass.x, pass.y, env) > Z.PASS_NEAR then
            -- the wall is a line of points { x1, y1, x2, y2, x3, y3, ... }: every stretch between two points is a piece of the ridge
            for index = 1, #wall - 3, 2 do
                local rx, ry, sx, sy = b.x - a.x, b.y - a.y, wall[index + 2] - wall[index], wall[index + 3] - wall[index + 1]
                local cross = rx * sy - ry * sx
                if cross ~= 0 then
                    local t = ((wall[index] - a.x) * sy - (wall[index + 1] - a.y) * sx) / cross
                    local u = ((wall[index] - a.x) * ry - (wall[index + 1] - a.y) * rx) / cross
                    if t > 0 and t < 1 and u >= 0 and u <= 1 then return pass end
                end
            end
        end
    end
    return nil
end

-- The yards a walk between two places of a map is longer by an island: when one place is on an island (Data\Passes.lua F.ZONE_ISLANDS) and the other is not,
-- the boat is waited for. Two places on the same island, or both off it, add nothing.
function Z.IslandExtra(map, ax, ay, bx, by, env)
    local total = 0
    for _, island in ipairs((env.islands or F.ZONE_ISLANDS or {})[map] or {}) do
        local function On(x, y) return x >= island.x1 and x <= island.x2 and y >= island.y1 and y <= island.y2 end
        if On(ax, ay) ~= On(bx, by) then total = total + (island.extra or 0) end
    end
    return total
end

-- The teleporter a walk from a to b on one map has to use (Data\Passes.lua F.ZONE_TELEPORTS): one place is on the teleporter's plateau and the other is not. Returns
-- { x, y, npc, up (true when going up), land = { x, y }, extra, name } (the NPC to speak to, where the teleport puts the player), nil when the way is open.
function Z.Teleport(map, a, b, env)
    env = env or {}
    for _, tp in ipairs((env.teleports or F.ZONE_TELEPORTS or {})[map] or {}) do
        local function On(p) return p.x >= tp.x1 and p.x <= tp.x2 and p.y >= tp.y1 and p.y <= tp.y2 end
        local onA, onB = On(a), On(b)
        if onA ~= onB then
            local door = onB and tp.up or tp.down
            return { x = door.x, y = door.y, npc = door.npc, up = onB, land = door["then"], extra = tp.extra or 0, name = tp.name }
        end
    end
    return nil
end

-- Yards on foot between two points of one map: straight, or through the opening of a ridge between them, and the boat to or from an island.
local function Yards(map, ax, ay, bx, by, env)
    local island = Z.IslandExtra(map, ax, ay, bx, by, env)
    local teleport = Z.Teleport(map, { x = ax, y = ay }, { x = bx, y = by }, env)
    if teleport then   -- to the NPC, the teleport, and on from where it lands
        return Straight(map, ax, ay, teleport.x, teleport.y, env) + teleport.extra + Straight(map, teleport.land.x, teleport.land.y, bx, by, env) + island
    end
    local pass = Z.Pass(map, { x = ax, y = ay }, { x = bx, y = by }, env)
    if pass then
        return Straight(map, ax, ay, pass.x, pass.y, env) + Straight(map, pass.x, pass.y, bx, by, env) + island
    end
    return Straight(map, ax, ay, bx, by, env) + island
end

-- The yards added to the walk through the exit from `map` to `to` (Data\Passes.lua F.ZONE_EXTRA: a number, or the yards between two places times a count).
function Z.Extra(extra, map, to, env)
    local entry = (extra[map] or {})[to]
    if F.Number(entry) then return entry end
    if type(entry) == "table" and entry.map and entry.a and entry.b then
        return Straight(entry.map, entry.a[1], entry.a[2], entry.b[1], entry.b[2], env) * (entry.times or 1)
    end
    return 0
end

-- The crossings to take from `start` ({ map, x, y } in percent) to reach the map `goal`: a list of { map, x, y (the exit, on that map), to (the
-- map it leads to), name (that zone, or the label of a ride), note, kind (nil: on foot; boat, zeppelin, tram or portal) }. {} when the player is there already, nil when no way is known. `env` = { exits = F.ZONE_EXITS,
-- size = function(map) -> yards across, down, world = function(point) -> { c, x, y }, side = "A" or "H" (a ride of the other side is not taken) }.
-- `goalPoint` ({ x, y } on the goal map) adds the last walk to it: the second value is the whole cost in yards of walking (rides counted as
-- Z.RIDE), nil when no way is known.
function Z.Path(start, goal, env, goalPoint)
    env = env or {}
    local extra = env.extra or F.ZONE_EXTRA or {}   -- yards added to the walk through an exit that is slower than the map says (Data\Passes.lua)
    local exits = env.exits or F.ZONE_EXITS or {}
    if not (start and start.map and goal) then return nil end
    if start.map == goal then return {}, goalPoint and Yards(goal, start.x, start.y, goalPoint.x, goalPoint.y, env) or 0 end
    local arrive = { [start.map] = { cost = 0, x = start.x, y = start.y } }
    local race = env.race or Z.MyRace()
    local done = {}
    while true do
        local map, node
        for m, n in pairs(arrive) do
            if not done[m] and (not node or n.cost < node.cost or (n.cost == node.cost and m < map)) then map, node = m, n end
        end
        if not map then return nil end
        if map == goal then break end
        done[map] = true
        for _, e in ipairs(exits[map] or {}) do
            if not done[e.to] and not (e.side and env.side and e.side ~= env.side) and RaceAllows(e, race) then
                local cost = node.cost + Yards(map, node.x, node.y, e.x, e.y, env) + (e.kind and Z.RIDE[e.kind] or 0) + Z.Extra(extra, map, e.to, env)
                local known = arrive[e.to]
                if not known or cost < known.cost then
                    local ax, ay = Arrival(exits, map, e, env)
                    arrive[e.to] = { cost = cost, x = ax, y = ay, from = map, via = e }
                end
            end
        end
    end
    local hops, at = {}, goal
    while arrive[at].from do
        local node = arrive[at]
        table.insert(hops, 1, { map = node.from, x = node.via.x, y = node.via.y, to = at, name = node.via.name, note = node.via.note, kind = node.via.kind })
        at = node.from
    end
    local last = arrive[goal]
    return hops, last.cost + (goalPoint and Yards(goal, last.x, last.y, goalPoint.x, goalPoint.y, env) or 0)
end

-- The cost in yards of walking (rides counted) from point a to point b ({ map, x, y }), nil when no way is known.
function Z.Distance(a, b, env)
    if not (a and b and b.map) then return nil end
    local _, cost = Z.Path(a, b.map, env, b)
    return cost
end

-- The yards on foot from a to b when the way holds no ride, else nil (a flight is weighed against walking, not against a boat).
function Z.WalkYards(a, b, env)
    if not (a and b and b.map) then return nil end
    local hops, cost = Z.Path(a, b.map, env, b)
    if not hops then return nil end
    for _, hop in ipairs(hops) do if hop.kind then return nil end end
    return cost
end

-- The first crossing to take, or nil (there already, or no way known).
function Z.Next(start, goal, env)
    local hops = Z.Path(start, goal, env)
    return hops and hops[1] or nil
end

-- The zone's name for a map id, nil when not known.
function Z.Name(map)
    return F.ZONE_NAMES and F.ZONE_NAMES[map] or nil
end
