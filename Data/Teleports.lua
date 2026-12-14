-- Deffar Craftsman's Writ: the teleport spells a route can use (GD-0019 in plans/forever-game-data.md), from Wowhead's Forever class ability lists
-- (read 2026-12-11): the druid's Teleport: Moonglade and the mage's city teleports, with the level, the side the spell is for, and where it lands.
-- `dest` is where the player arrives: an ESTIMATE of the addon (the town's inn of Data\Inns.lua, Nighthaven's hand-in spots for Moonglade), good enough to weigh the
-- way on and to tell that the player has arrived (by the map); Wowhead does not give the arrival spot. `rune = true`: the spell uses a Rune of Teleportation.
local _, F = ...

F.TELEPORTS = {
    { id = 18960, name = "Teleport: Moonglade", class = "DRUID", level = 10,
        dest = { map = 1450, x = 56.3, y = 32.4, zone = "Moonglade", town = "Nighthaven", continent = "Kalimdor" } },
    { id = 3561, name = "Teleport: Stormwind", class = "MAGE", level = 20, side = "A", rune = true,
        dest = { map = 1453, x = 60.39, y = 75.27, zone = "Stormwind City", town = "Stormwind City", continent = "Eastern Kingdoms" } },
    { id = 3562, name = "Teleport: Ironforge", class = "MAGE", level = 20, side = "A", rune = true,
        dest = { map = 1455, x = 18.15, y = 51.45, zone = "Ironforge", town = "Ironforge", continent = "Eastern Kingdoms" } },
    { id = 3565, name = "Teleport: Darnassus", class = "MAGE", level = 30, side = "A", rune = true,
        dest = { map = 1457, x = 67.42, y = 15.65, zone = "Darnassus", town = "Darnassus", continent = "Kalimdor" } },
    { id = 1297659, name = "Teleport: Dalaran", class = "MAGE", level = 50, side = "A", rune = true,
        dest = { map = 1416, x = 12.06, y = 66.36, zone = "Alterac Mountains", town = "Dalaran", continent = "Eastern Kingdoms" } },
    { id = 3567, name = "Teleport: Orgrimmar", class = "MAGE", level = 20, side = "H", rune = true,
        dest = { map = 1454, x = 54.10, y = 68.41, zone = "Orgrimmar", town = "Orgrimmar", continent = "Kalimdor" } },
    { id = 3563, name = "Teleport: Undercity", class = "MAGE", level = 20, side = "H", rune = true,
        dest = { map = 1458, x = 67.74, y = 37.89, zone = "Undercity", town = "Undercity", continent = "Eastern Kingdoms" } },
    { id = 3566, name = "Teleport: Thunder Bluff", class = "MAGE", level = 30, side = "H", rune = true,
        dest = { map = 1456, x = 45.81, y = 64.71, zone = "Thunder Bluff", town = "Thunder Bluff", continent = "Kalimdor" } },
}

-- The reagent the mage's teleports use, and the passive "Reagent Economy" (the Resourcefulness legacy talent: class abilities no longer need reagents bought from
-- vendors; the page lists eight spells of that name, any one known counts). Whether one of these ids is the one the talent teaches is a HYPOTHESIS until /dcw teleport has been seen.
F.TELEPORT_RUNE = { id = 17031, name = "Rune of Teleportation", stack = 10 }
F.REAGENT_ECONOMY = { 1225503, 1262636, 1262638, 1262643, 1262647, 1262650, 1262654, 1262662 }

-- Where a Rune of Teleportation is sold in the capitals (the spots Wowhead's item page maps for its reagent vendors; the first of each town; an ESTIMATE of the
-- NPC's place): the route sends a mage without runes to the nearest one.
F.RUNE_VENDORS = {
    { map = 1453, x = 63.2, y = 74.8, zone = "Stormwind City", town = "Stormwind City", continent = "Eastern Kingdoms", side = "A" },
    { map = 1455, x = 30.4, y = 26.4, zone = "Ironforge", town = "Ironforge", continent = "Eastern Kingdoms", side = "A" },
    { map = 1457, x = 29.4, y = 70.0, zone = "Darnassus", town = "Darnassus", continent = "Kalimdor", side = "A" },
    { map = 1416, x = 21.6, y = 69.0, zone = "Alterac Mountains", town = "Dalaran", continent = "Eastern Kingdoms", side = "A" },
    { map = 1454, x = 46.0, y = 46.0, zone = "Orgrimmar", town = "Orgrimmar", continent = "Kalimdor", side = "H" },
    { map = 1456, x = 36.4, y = 54.2, zone = "Thunder Bluff", town = "Thunder Bluff", continent = "Kalimdor", side = "H" },
    { map = 1458, x = 82.0, y = 16.8, zone = "Undercity", town = "Undercity", continent = "Eastern Kingdoms", side = "H" },
}
