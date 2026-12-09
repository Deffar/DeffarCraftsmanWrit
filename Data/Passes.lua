-- Deffar Craftsman's Writ: places where walking is slower than the map says (written by hand, NOT generated): openings in the mountains INSIDE a zone and
-- zone exits whose way is much longer than the straight line.
--
-- Openings in the mountains INSIDE a zone, written by hand (reported by players, NOT generated: Data\Zones.lua is for the borders between zones).
-- F.ZONE_PASSES[uiMapID] = { { x, y (percent, the opening), name, wall = { x1, y1, x2, y2, ... } (percent: the ridge the opening is in, as a line through two or more points) } }.
-- A walk from one side of the wall to the other goes through the opening (Core\Zones.lua, Z.Pass): the arrow points to it first, and the route's walking
-- time counts the way over it. A wall's points are an estimate: the opening is the fact, the ridge is a line drawn along it.
local _, F = ...
-- F.ZONE_EXTRA[uiMapID][destination uiMapID] = the walk added through that zone exit (a steep or winding way: the straight line is too short), as a number of
-- yards, or as { map, a = { x, y }, b = { x, y }, times } = the yards between two places of a map (percent) counted `times` times (the detour is walked
-- there and back). Both directions are listed.
F.ZONE_EXTRA = {
    -- Un'Goro Crater <-> Tanaris: the way is a long steep hill that goes south, away from Gadgetzan's flight master, from 25.6 45.5 to 28 58 on the Tanaris
    -- map (the human's coordinates), and back north again: running back to the flight master of Un'Goro is quicker than walking into Tanaris.
    -- Counted twice (down and back up): that reading is a guess.
    [1449] = { [1446] = { map = 1446, a = { 25.6, 45.5 }, b = { 28, 58 }, times = 2 } },
    [1446] = { [1449] = { map = 1446, a = { 25.6, 45.5 }, b = { 28, 58 }, times = 2 } },
}

-- F.ZONE_ISLANDS[uiMapID] = { { name, x1, y1, x2, y2 (percent: the island), extra (yards) } }: a walk between a place on the island and one off it is not a walk:
-- it is the wait for a boat (or a slow swim). `extra` is the cost in yards of walking, the addon's own estimate (like Zones.RIDE), added to the straight line.
F.ZONE_ISLANDS = {
    -- Feralas: Feathermoon Stronghold is on an island: the boat is long to wait for, swimming is a third slower than walking
    [1444] = { { name = "Feathermoon Stronghold", x1 = 22, y1 = 39, x2 = 36, y2 = 55, extra = 2500 } },
}

-- F.ZONE_TELEPORTS[uiMapID] = { { name, x1, y1, x2, y2 (percent: the place that only the teleporter leads to), extra (yards), up = { x, y, npc, then = { x, y } }, down = { ... } } }:
-- a place inside a zone that is reached (and left) by speaking to an NPC: `up` is the NPC below (where it stands, and where it puts the player), `down` the NPC
-- above. A walk between a place on it and one off it goes to that NPC first (Core\Zones.lua, Z.Teleport): the arrow points to the NPC, and the route's walking time
-- counts the way there, `extra` for the conversation and the teleport, and the way on from where it lands.
F.ZONE_TELEPORTS = {
    -- Azshara: the plateau with Rayan Dawnrisen and Archmage Xylem. Sanath Lim-yo (28.1 50.1) teleports up to 26.5 46.3, Nyrill stands there and teleports back down (the human's
    -- coordinates). The plateau's edges are an estimate, and so is where Nyrill puts the player down (taken to be Sanath's place).
    [1447] = { {
        name = "Azshara plateau", x1 = 24, y1 = 35, x2 = 34, y2 = 47.5, extra = 150,
        up = { x = 28.1, y = 50.1, npc = "Sanath Lim-yo", ["then"] = { x = 26.5, y = 46.3 } },
        down = { x = 26.5, y = 46.3, npc = "Nyrill", ["then"] = { x = 28.1, y = 50.1 } },
    } },
}

F.ZONE_PASSES = {
    -- Dustwallow Marsh: the opening in the ridge south of The Ravenous (the way from the Wyrmbog side to the north without the long way round on the road)
    [1445] = {
        { x = 53.2, y = 63.8, name = "Mountain pass", wall = { 36, 63.8, 62, 63.8 } },
    },
    -- Feralas: the only way through the ridge that runs from the north-west to the south between the west coast and the inland (the line of the ridge is the human's, south to north)
    [1444] = {
        { x = 47.6, y = 44.7, name = "Mountain passage", wall = { 50, 53.4, 47.6, 44.7, 46.4, 36.4, 44, 33 } },
    },
}
