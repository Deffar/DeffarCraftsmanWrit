-- Deffar Craftsman's Writ: the flight paths. Two things in this file.
-- 1. The flight nodes the Route uses (T.Nodes): the flight masters of BOTH sides from the generated list (Data\Taxi.lua, F.TAXI: name, zone, map
--    position, side) merged with the nodes the game itself lists while a flight map is open (C_TaxiMap.GetAllTaxiNodes: nodeID, name, position on
--    the continent map, state 0 current / 1 reachable; only while the map is open and only this character's side, observed 2026-12-05,
--    FOR-0230). What the game lists is SAVED (DeffarCraftsmansWritDB.taxi, account-wide positions) with which nodes this character has
--    (chars[character].taxiKnown), so the route knows them without the map open. A character that never opened a map on a continent has its
--    side's whole list taken as available (T.Nodes marks it assumed).
-- 2. /dcw taxi, a READ-ONLY DIAGNOSTIC of what the client answers (nothing is changed or saved).
local _, F = ...
local T = {}
F.Taxi = T

local MAX_LINES = 70

local function Call(fn, ...)   -- a call that cannot stop the diagnostic: the answer, or "error: <why>"
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return "error: " .. tostring(a) end
    return a, b, c
end

local function Say(text) print("  " .. text) end

local function Text(value)
    if F.Readable(value) then return tostring(value) end
    return "(not readable)"
end

-- The continent map (uiMapID with mapType 2) the player is on, or nil: found by walking up the parents of the best map.
local function Continent(start)
    local map = _G.C_Map
    if not (F.Has(map, "GetBestMapForUnit") and F.Has(map, "GetMapInfo")) then return nil end
    local id = start or map.GetBestMapForUnit("player")
    for _ = 1, 8 do
        if not F.Integer(id, 1, 2147483647) then return nil end
        local info = map.GetMapInfo(id)
        if not F.Table(info) then return nil end
        if info.mapType == 2 then return id, info.name end
        id = info.parentMapID
    end
    return nil
end

T.ContinentOf = Continent   -- the continent map above a map (the player's map without an argument)

function T.Dump()
    F.Print("taxi: which calls exist (a flight master's map should be open for the node list)")
    local names = { "NumTaxiNodes", "TaxiNodeName", "TaxiNodeGetType", "TaxiNodeCursorPosition", "TakeTaxiNode", "TaxiNodeSetCurrent", "issecurefunction" }
    local have = {}
    for _, name in ipairs(names) do have[#have + 1] = name .. "=" .. (type(_G[name]) == "function" and "yes" or "no") end
    Say(table.concat(have, ", "))
    Say("C_TaxiMap: " .. (F.Table(_G.C_TaxiMap) and "yes" or "no")
        .. ", GetAllTaxiNodes=" .. (F.Has(_G.C_TaxiMap, "GetAllTaxiNodes") and "yes" or "no")
        .. ", GetTaxiNodesForMap=" .. (F.Has(_G.C_TaxiMap, "GetTaxiNodesForMap") and "yes" or "no"))
    if type(_G.issecurefunction) == "function" then
        Say("issecurefunction(TakeTaxiNode) = " .. tostring(Call(_G.issecurefunction, "TakeTaxiNode")))
    end
    Say("last flight request: " .. tostring(T.last or "none"))
    local frame = _G.TaxiFrame or _G.FlightMapFrame
    Say("flight map frame: " .. (F.Table(frame) and (tostring(frame.GetName and frame:GetName() or "?") .. (frame:IsShown() and ", open" or ", closed")) or "none found"))

    local lines = 0
    if type(_G.NumTaxiNodes) == "function" then
        local count = Call(_G.NumTaxiNodes)
        Say("NumTaxiNodes() = " .. tostring(count))
        if F.Integer(count, 1, 1000) then
            for index = 1, count do
                if lines >= MAX_LINES then Say("... " .. (count - index + 1) .. " more nodes not printed"); break end
                local kind = type(_G.TaxiNodeGetType) == "function" and Call(_G.TaxiNodeGetType, index) or "?"
                local name = type(_G.TaxiNodeName) == "function" and Call(_G.TaxiNodeName, index) or "?"
                local x, y = "?", "?"
                if type(_G.TaxiNodeCursorPosition) == "function" then
                    local px, py = Call(_G.TaxiNodeCursorPosition, index)
                    x, y = px, py
                end
                Say(string.format("node %d: %s | %s | cursor %s, %s", index, Text(kind), Text(name),
                    F.Number(x) and string.format("%.4f", x) or tostring(x), F.Number(y) and string.format("%.4f", y) or tostring(y)))
                lines = lines + 1
            end
        end
    end

    local continent, continentName = Continent()
    Say("continent map: " .. tostring(continent) .. " " .. Text(continentName))
    if continent and F.Has(_G.C_TaxiMap, "GetAllTaxiNodes") then
        local nodes = Call(_G.C_TaxiMap.GetAllTaxiNodes, continent)
        if F.Table(nodes) then
            Say("C_TaxiMap.GetAllTaxiNodes(" .. continent .. "): " .. #nodes .. " nodes")
            for index, node in ipairs(nodes) do
                if index > 12 then Say("... " .. (#nodes - 12) .. " more"); break end
                local position = F.Table(node) and node.position
                Say(string.format("  id %s | %s | state %s | faction %s | at %s, %s", tostring(node.nodeID), Text(node.name), tostring(node.state),
                    tostring(node.faction), F.Table(position) and tostring(position.x) or "?", F.Table(position) and tostring(position.y) or "?"))
            end
        else
            Say("C_TaxiMap.GetAllTaxiNodes(" .. continent .. ") gave " .. tostring(nodes))
        end
    end
    T.DumpPointer()
    F.Print("taxi: send me these lines (a flight master's map open, then once more away from any).")
end

-- What an arrow of our own would need (the game's super-tracked arrow with the yards never showed on Forever, observed 2026-12-04, FOR-0230):
-- the facing, the player's and a point's position on the continent, and what the client's own navigation arrow (C_Navigation) answers.
function T.DumpPointer()
    Say("pointer: GetPlayerFacing=" .. (type(_G.GetPlayerFacing) == "function" and tostring(Call(_G.GetPlayerFacing)) or "missing"))
    local names = { "IsSuperTrackingUserWaypoint", "SetSuperTrackedUserWaypoint", "GetSuperTrackedContent" }
    local have = {}
    for _, name in ipairs(names) do have[#have + 1] = name .. "=" .. (F.Has(_G.C_SuperTrack, name) and "yes" or "no") end
    Say("C_SuperTrack: " .. (F.Table(_G.C_SuperTrack) and "yes" or "no") .. ", " .. table.concat(have, ", ")
        .. (F.Has(_G.C_SuperTrack, "IsSuperTrackingUserWaypoint") and (", tracking now=" .. tostring(Call(_G.C_SuperTrack.IsSuperTrackingUserWaypoint))) or ""))
    local nav = _G.C_Navigation
    Say("C_Navigation: " .. (F.Table(nav) and "yes" or "no")
        .. (F.Has(nav, "GetDistance") and (", GetDistance=" .. tostring(Call(nav.GetDistance))) or ", GetDistance=no")
        .. (F.Has(nav, "GetTargetState") and (", GetTargetState=" .. tostring(Call(nav.GetTargetState))) or ", GetTargetState=no")
        .. (F.Has(nav, "GetFrame") and ", GetFrame=yes" or ", GetFrame=no"))
    local point = F.Route and F.Route.PlayerPoint()
    if point then
        local world = F.Route.WorldOf(point)
        Say(string.format("player: map %s at %.1f, %.1f; on the continent: %s", tostring(point.map), point.x, point.y,
            world and string.format("continent %s at %.1f, %.1f", tostring(world.c), world.x, world.y) or "GetWorldPosFromMapPos gave nothing"))
    else
        Say("player: GetPlayerMapPosition gave nothing here (the map position is not readable, e.g. in an instance)")
    end
end

---------------------------------------------------------------------------
-- The nodes
---------------------------------------------------------------------------

local MATCH = 300   -- yards: a master of the generated list this close to a node the game listed is that node

local function Side()
    local group = type(_G.UnitFactionGroup) == "function" and _G.UnitFactionGroup("player") or nil
    return group == "Alliance" and "A" or group == "Horde" and "H" or nil
end

local function Hypot(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

-- What the open flight map lists is saved: the positions account-wide, the nodes this character has under its own name. Returns how many nodes.
function T.Record()
    local continent = Continent()
    if not (continent and F.Has(_G.C_TaxiMap, "GetAllTaxiNodes") and F.db and F.Luck and F.Luck.Char) then return 0 end
    local ok, nodes = pcall(_G.C_TaxiMap.GetAllTaxiNodes, continent)
    local char = F.Luck.Char()
    if not (ok and F.Table(nodes) and char) then return 0 end
    if type(F.db.taxi) ~= "table" then F.db.taxi = {} end
    local key = tostring(continent)
    local store = F.Table(F.db.taxi[key]) and F.db.taxi[key] or {}
    F.db.taxi[key] = store
    if type(char.taxiKnown) ~= "table" then char.taxiKnown = {} end
    local known, count = {}, 0
    for _, node in ipairs(nodes) do
        local position = F.Table(node) and node.position
        if F.Integer(node.nodeID, 1, 2147483647) and (node.state == 0 or node.state == 1) and F.String(node.name) and F.Readable(node.name)
            and F.Table(position) and F.Number(position.x) and F.Number(position.y) then
            local id = tostring(node.nodeID)
            store[id] = { name = node.name, x = position.x, y = position.y, side = Side() }
            known[id] = true
            count = count + 1
        end
    end
    if count > 0 then char.taxiKnown[key] = known end
    T.session = nil
    return count
end

-- The flight nodes of a continent map for this character: { id, name, town, zone, map, x, y (percent on that map), world, known, side }.
-- `known` is true (the game listed it for this character), false (the game's list for this character does not have it) or nil (this character
-- never opened a flight map here: the side's list is assumed, FOR-0230). Only the nodes of this character's side.
function T.Nodes(continent)
    local key = tostring(continent)
    T.session = T.session or {}
    if T.session[key] then return T.session[key] end
    local list = {}
    local mine = Side()
    local recorded = F.db and F.db.taxi and F.db.taxi[key]
    local char = F.Luck and F.Luck.Char and F.Luck.Char()
    local known = char and char.taxiKnown and char.taxiKnown[key]
    for id, node in pairs(F.Table(recorded) and recorded or {}) do
        if F.Table(node) and F.Number(node.x) and F.Number(node.y) and F.String(node.name) and (node.side == nil or mine == nil or node.side == mine) then
            local town, zone = node.name:match("^(.-),%s*(.+)$")
            local entry = { id = id, name = node.name, town = town or node.name, zone = zone or node.name, map = continent, x = node.x * 100, y = node.y * 100,
                side = node.side, known = F.Table(known) and known[id] == true or nil }
            if F.Table(known) and known[id] ~= true then entry.known = false end
            entry.world = F.Route.WorldOf(entry)
            list[#list + 1] = entry
        end
    end
    for _, master in ipairs(F.TAXI or {}) do
        -- (the continent is not in the list: the game says which one is above the master's map)
        if (master.side == nil or mine == nil or master.side == mine) and Continent(master.map) == continent then
            local world = F.Route.WorldOf(master)
            local matched = false
            for _, node in ipairs(list) do
                if world and node.world and node.world.c == world.c and Hypot(world, node.world) < MATCH then
                    matched = true
                    -- the game's node is a place on the continent's flight map; the master's own map (the town's, Ironforge's) is where a pin and the world map belong
                    node.pin = node.pin or { map = master.map, x = master.x, y = master.y }
                    break
                end
            end
            if not matched then
                local entry = { id = "m" .. tostring(master.id), name = master.name, town = master.name, zone = master.zone, map = master.map, x = master.x,
                    y = master.y, world = world, side = master.side }
                if F.Table(known) then entry.known = false end   -- (this character listed the continent and this master is not in its list)
                list[#list + 1] = entry
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    T.session[key] = list
    return list
end

-- Whether a flight map is open (the game's own frame, else the event flag).
function T.IsOpen()
    local frame = _G.TaxiFrame
    if F.Table(frame) and F.Has(frame, "IsShown") then return frame:IsShown() == true end
    return T.open == true
end

-- The index of a REACHABLE node on the open flight map by its name, or nil.
function T.IndexOf(name)
    if not (type(_G.NumTaxiNodes) == "function" and type(_G.TaxiNodeName) == "function" and type(_G.TaxiNodeGetType) == "function") then return nil end
    local ok, count = pcall(_G.NumTaxiNodes)
    if not (ok and F.Integer(count, 1, 1000)) then return nil end
    for index = 1, count do
        local _, node = pcall(_G.TaxiNodeName, index)
        local _, kind = pcall(_G.TaxiNodeGetType, index)
        if node == name and kind == "REACHABLE" then return index end
    end
    return nil
end

-- Takes the flight to the node of that name from the open flight map. Whether an addon may call TakeTaxiNode is NOT known (FOR-0230, a
-- HYPOTHESIS): the call is wrapped, and a refusal comes back as false and a reason.
-- One flight request at a time. The call returning is not the flight starting: the player is looked at for a few seconds (UnitOnTaxi, whatever the
-- flight map does), and what the game said meanwhile (UI_ERROR_MESSAGE) is kept for the report. Two outcomes are told apart: "refused" (the call threw or
-- answered false) and "departure unconfirmed" (the call went through, no flight was seen). No state is kept after an unconfirmed one: Fly can be clicked again.
local WATCH_SECONDS, WATCH_STEP = 4, 0.5
local pending, said = nil, nil
local errors = CreateFrame("Frame")
errors:SetScript("OnEvent", function(_, _, ...)
    local text
    for index = 1, select("#", ...) do
        local value = select(index, ...)
        if type(value) == "string" then text = value end   -- (the message text; its place in the arguments is not relied on)
    end
    if pending and text then said = text end
end)

function T.Pending() return pending ~= nil end

local function Watch(request, waited)
    if pending ~= request then return end
    local readable, onTaxi = pcall(_G.UnitOnTaxi, "player")   -- (a read that throws is a read that says nothing: the watch goes on to its end)
    if readable and onTaxi == true then   -- the flight began
        pending, T.last = nil, "taking off to " .. request.name
        errors:UnregisterAllEvents()
        return
    end
    if waited >= WATCH_SECONDS then
        pending = nil
        errors:UnregisterAllEvents()
        T.last = "departure to " .. request.name .. " unconfirmed" .. (said and (", the game said: " .. said) or "")
        F.Print("route: the flight to " .. request.name .. " did not start" .. (said and (" (the game said: " .. said .. ")") or "")
            .. ". It may not allow an addon to take it: click the node on the flight map yourself, or press Fly to try again.")
        return
    end
    _G.C_Timer.After(WATCH_STEP, function() Watch(request, waited + WATCH_STEP) end)
end

-- Takes the flight to the node of that name from the open flight map. Whether an addon may call TakeTaxiNode is NOT known (FOR-0230, a
-- HYPOTHESIS): the call is wrapped, and a refusal comes back as false and a reason.
function T.Take(name)
    if pending then return false, "the last request is still being watched" end
    local index = T.IndexOf(name)
    if not index then return false, "that flight is not on the open flight map" end
    if type(_G.TakeTaxiNode) ~= "function" then return false, "the client has no TakeTaxiNode" end
    local ok, why = pcall(_G.TakeTaxiNode, index)
    if not ok then T.last = "refused: " .. tostring(why); return false, tostring(why) end
    if why == false then T.last = "refused"; return false, "the client refused" end
    if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" and type(_G.UnitOnTaxi) == "function" then
        local request = { name = name }
        pending, said = request, nil
        T.last = "asked for " .. name
        pcall(errors.RegisterEvent, errors, "UI_ERROR_MESSAGE")
        _G.C_Timer.After(WATCH_STEP, function() Watch(request, WATCH_STEP) end)
    else   -- nothing to watch with: said, not silent
        T.last = "asked for " .. name .. ", cannot be confirmed"
        F.Print("route: asked for the flight to " .. name .. "; this client cannot tell whether it started. If it did not, click the node on the flight map yourself.")
    end
    return true
end

---------------------------------------------------------------------------
-- Flight times: the seconds a flight takes between two nodes, from the table of Data\FlightTimes.lua and from the player's own flights
---------------------------------------------------------------------------

-- A flight taken is timed from the loss of control to its return (PLAYER_CONTROL_LOST / PLAYER_CONTROL_GAINED, TakeTaxiNode and TaxiRequestEarlyLanding
-- as hooks): the nodes it began and ended at are read from the flight map at the request (state 0 is the node the player is at, the slot is the one
-- asked for). A flight that was asked to land early, or took under 5 seconds, is not kept. Kept in DeffarCraftsmansWritDB.flightTimes[side]["from-to"] =
-- up to 5 measured seconds, the median is the time used; a measurement is kept only when it is 3 seconds or more off the table's time (or a
-- time was kept for that pair already), so the table's number stays as long as it is right. Whether the calls and events are seen on Forever is
-- NOT known (FOR-0247: a HYPOTHESIS): /dcw flight says what the last flight did.
local SAMPLES, OFF = 5, 3

local byName
local function NodeId(node)   -- the game's node id (a number) of a node of T.Nodes: its own id, else the id the table gives its name
    if not F.Table(node) then return nil end
    local own = tonumber(node.id)
    if own then return own end
    if not byName then
        byName = {}
        for id, name in pairs(F.FLIGHT_NODES or {}) do byName[name] = id end
    end
    return F.String(node.name) and byName[node.name] or nil
end
T.NodeId = NodeId

local function Median(list)
    local copy = {}
    for _, value in ipairs(list) do copy[#copy + 1] = value end
    table.sort(copy)
    local n = #copy
    if n == 0 then return nil end
    if n % 2 == 1 then return copy[(n + 1) / 2] end
    return math.floor((copy[n / 2] + copy[n / 2 + 1]) / 2 + 0.5)
end

local function Kept(side, a, b)
    local entry = F.db and F.db.flightTimes and F.db.flightTimes[side or ""]
    return F.Table(entry) and F.Table(entry[a .. "-" .. b]) and entry[a .. "-" .. b] or nil
end

-- The seconds a flight between two node ids takes, and where that comes from: "measured" (the player's own flights) or "table" (Data\FlightTimes.lua).
function T.SecondsById(a, b, side)
    side = side or Side()
    local kept = Kept(side, a, b)
    if kept and #kept > 0 then return Median(kept), "measured" end
    local row = F.FLIGHT_TIMES and F.FLIGHT_TIMES[side or ""]
    local value = row and row[a] and row[a][b]
    if F.Number(value) then return value, "table" end
    return nil
end

-- The same for two nodes of T.Nodes (nil when either has no game node id and no name the table knows).
function T.Seconds(from, to)
    local a, b = NodeId(from), NodeId(to)
    if not (a and b) or a == b then return nil end
    return T.SecondsById(a, b)
end

-- Keeps a measurement; returns the time used before and after, and whether it was kept.
function T.Learn(a, b, seconds)
    if not (F.db and F.Number(seconds) and seconds >= 5 and seconds < 3600) then return nil end
    local side = Side()
    if not side then return nil end
    local before, source = T.SecondsById(a, b, side)
    local kept = Kept(side, a, b)
    if not kept then
        if before and math.abs(seconds - before) < OFF then return before, before, false end   -- (the table is right: nothing to change)
        if type(F.db.flightTimes) ~= "table" then F.db.flightTimes = {} end
        if type(F.db.flightTimes[side]) ~= "table" then F.db.flightTimes[side] = {} end
        kept = {}
        F.db.flightTimes[side][a .. "-" .. b] = kept
    end
    kept[#kept + 1] = math.floor(seconds + 0.5)
    while #kept > SAMPLES do table.remove(kept, 1) end
    return before, Median(kept), true, source
end

local trip   -- the flight asked for: { from, to (node ids), names, asked, lost, early }

local function NodesNow()
    local continent = Continent()
    if not (continent and F.Has(_G.C_TaxiMap, "GetAllTaxiNodes")) then return nil end
    local ok, nodes = pcall(_G.C_TaxiMap.GetAllTaxiNodes, continent)
    return ok and F.Table(nodes) and nodes or nil
end

-- The post-hook of TakeTaxiNode(slot): which node the flight starts at and which it goes to.
function T.OnTakeNode(slot)
    trip = nil
    local nodes = NodesNow()
    if not nodes then return end
    local name = type(_G.TaxiNodeName) == "function" and select(2, pcall(_G.TaxiNodeName, slot)) or nil
    local from, to
    for _, node in ipairs(nodes) do
        if F.Table(node) and F.Integer(node.nodeID, 1, 2147483647) then
            if node.state == 0 then from = node end
            if (F.Integer(node.slotIndex, 1, 1000) and node.slotIndex == slot) or (F.String(name) and F.Readable(name) and node.name == name) then to = to or node end
        end
    end
    if from and to and from.nodeID ~= to.nodeID then
        trip = { from = from.nodeID, to = to.nodeID, fromName = F.String(from.name) and from.name or "?", toName = F.String(to.name) and to.name or "?", asked = _G.GetTime() }
    end
end

function T.OnControlLost()
    if trip and not trip.lost and _G.GetTime() - trip.asked <= 5 then trip.lost = _G.GetTime() end
end

function T.OnEarlyLanding()
    if trip then trip.early = true end
end

local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
T.Clock = Clock

-- The flight under way: { from, to, fromName, toName, expected (seconds, or nil), source, elapsed } or nil.
function T.Flight()
    if not (trip and trip.lost) then return nil end
    local expected, source = T.SecondsById(trip.from, trip.to)
    return { from = trip.from, to = trip.to, fromName = trip.fromName, toName = trip.toName, expected = expected, source = source, elapsed = _G.GetTime() - trip.lost }
end

-- The control is back: the flight is over. A time that is off from the one used is said and kept.
function T.OnControlGained()
    local flight = trip
    trip = nil
    if not (flight and flight.lost) then return end
    local elapsed = _G.GetTime() - flight.lost
    T.lastFlight = string.format("%s to %s took %s%s", flight.fromName, flight.toName, Clock(elapsed), flight.early and " (landed early: not kept)" or "")
    if flight.early or elapsed < 5 then return end
    local before, after, changed = T.Learn(flight.from, flight.to, elapsed)
    if changed then
        F.Print(string.format("flight %s to %s took %s (the timer said %s): the timer is now %s.", flight.fromName, flight.toName, Clock(elapsed),
            before and Clock(before) or "nothing", Clock(after)))
    end
    if F.RouteUI then F.RouteUI.RefreshSoon() end
end

-- Hooks the game's calls once (after login: the addon only watches, nothing it does is protected).
local hooked = false
function T.Hook()
    if hooked or type(_G.hooksecurefunc) ~= "function" then return end
    hooked = true
    if type(_G.TakeTaxiNode) == "function" then pcall(_G.hooksecurefunc, "TakeTaxiNode", function(slot) pcall(T.OnTakeNode, slot) end) end
    if type(_G.TaxiRequestEarlyLanding) == "function" then pcall(_G.hooksecurefunc, "TaxiRequestEarlyLanding", T.OnEarlyLanding) end
end

-- /dcw flight: what the flight timer knows.
function T.DumpFlights()
    local function Count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
    local side = Side()
    F.Print(string.format("flight: side %s; table pairs %d; measured pairs %d; TakeTaxiNode %s, TaxiRequestEarlyLanding %s, hooks %s.", tostring(side),
        Count(F.FLIGHT_TIMES and F.FLIGHT_TIMES[side or ""]), Count(F.db and F.db.flightTimes and F.db.flightTimes[side or ""]),
        type(_G.TakeTaxiNode) == "function" and "there" or "MISSING", type(_G.TaxiRequestEarlyLanding) == "function" and "there" or "MISSING", hooked and "set" or "not set"))
    F.Print("flight: last flight: " .. tostring(T.lastFlight or "none seen") .. "; under way: " .. (trip and (trip.fromName .. " to " .. trip.toName) or "none"))
    local kept = F.db and F.db.flightTimes and F.db.flightTimes[side or ""]
    for key, list in pairs(F.Table(kept) and kept or {}) do print("  " .. key .. ": " .. table.concat(list, ", ") .. " (used " .. tostring(Median(list)) .. ")") end
end

-- Loaded flight times are trusted only when they are what the code writes: side -> "from-to" -> up to 5 seconds.
function T.CleanTimes(saved)
    if type(saved.flightTimes) ~= "table" then saved.flightTimes = {}; return end
    for side, entries in pairs(saved.flightTimes) do
        if (side ~= "A" and side ~= "H") or type(entries) ~= "table" then
            saved.flightTimes[side] = nil
        else
            for key, list in pairs(entries) do
                local good = type(key) == "string" and key:match("^%d+%-%d+$") and type(list) == "table" and #list > 0
                if good then
                    for _, value in ipairs(list) do if not (F.Number(value) and value >= 5 and value < 3600) then good = false end end
                end
                if not good then entries[key] = nil end
            end
        end
    end
end

-- Loaded values are trusted only when they are what the code writes: the saved node lists and the nodes a character has (a hand-edited or older file
-- must not throw from the arrow or the route). Drops what does not fit; `chars` is DeffarCraftsmansWritDB.chars.
function T.Clean(taxi, chars)
    for key, store in pairs(taxi) do
        if type(key) ~= "string" or type(store) ~= "table" then
            taxi[key] = nil
        else
            for id, node in pairs(store) do
                local good = type(id) == "string" and type(node) == "table" and type(node.name) == "string" and F.Number(node.x) and F.Number(node.y)
                    and node.x >= 0 and node.x <= 1 and node.y >= 0 and node.y <= 1 and (node.side == nil or node.side == "A" or node.side == "H")
                if not good then store[id] = nil end
            end
        end
    end
    for _, char in pairs(chars) do
        if type(char) == "table" and char.taxiKnown ~= nil then
            if type(char.taxiKnown) ~= "table" then
                char.taxiKnown = nil
            else
                for key, known in pairs(char.taxiKnown) do
                    if type(known) ~= "table" then
                        char.taxiKnown[key] = nil
                    else
                        for id, flag in pairs(known) do if flag ~= true then known[id] = nil end end
                    end
                end
            end
        end
    end
end

-- The flight map opened or closed: the nodes it lists are saved a moment after it opens (they are not there at the event), and the route is
-- looked at again.
function T.OnOpened()
    T.open = true
    local function Learn()
        T.Record()
        if F.RouteUI then F.RouteUI.RefreshSoon() end
    end
    if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then _G.C_Timer.After(0.3, Learn) else Learn() end
end

function T.OnClosed()
    T.open = false
    if F.RouteUI then F.RouteUI.RefreshSoon() end
end
