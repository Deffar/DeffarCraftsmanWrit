-- Deffar Craftsman's Writ: the teleport spells of the character (Data\Teleports.lua): a druid's Teleport: Moonglade and a mage's city teleports. The route uses one
-- (Route.lua Ro.Teleports) where it saves time. A teleport has no cooldown (GD-0019), so it can be used again at once; a mage's spell uses a Rune of Teleportation
-- unless the Reagent Economy passive (the Resourcefulness legacy talent) is known. A spell counts as usable when it is known and, for a mage, a rune is in the bags
-- or the passive is known; mana is not looked at. Every call is capability-checked; the spell and talent ids are HYPOTHESES on Forever until /dcw teleport has been seen.
local _, F = ...
local T = {}
F.Teleport = T

T.CAST = 10   -- seconds of casting (Wowhead: 10 sec cast)

-- The class of this character as the game's class file ("DRUID", "MAGE"), or nil.
function T.Class()
    if type(_G.UnitClass) ~= "function" then return nil end
    local ok, _, file = pcall(_G.UnitClass, "player")
    if ok and F.String(file) and F.Readable(file) then return file end
    return nil
end

local function Side()
    local group = type(_G.UnitFactionGroup) == "function" and _G.UnitFactionGroup("player") or nil
    return group == "Alliance" and "A" or group == "Horde" and "H" or nil
end

-- Whether the character knows a spell (by id).
function T.Known(id)
    for _, name in ipairs({ "IsPlayerSpell", "IsSpellKnown" }) do
        local api = _G[name]
        if type(api) == "function" then
            local ok, known = pcall(api, id)
            if ok and F.Readable(known) then return known == true end
        end
    end
    return false
end

-- Whether the Reagent Economy passive is known (class abilities need no vendor reagents).
function T.Free()
    for _, id in ipairs(F.REAGENT_ECONOMY or {}) do
        if T.Known(id) then return true, id end
    end
    return false
end

-- The Runes of Teleportation in the bags (nil when the count cannot be read).
function T.Runes()
    return F.OwnedKnown((F.TELEPORT_RUNE or {}).id)
end

-- The name the game gives the spell, else the data's.
local function NameOf(entry)
    if F.Has(_G.C_Spell, "GetSpellName") then
        local ok, name = pcall(_G.C_Spell.GetSpellName, entry.id)
        if ok and F.String(name) and F.Readable(name) and name ~= "" then return name end
    end
    return entry.name
end

-- What this character can cast whatever it carries: the entries of Data\Teleports.lua for its class and side whose spell it knows.
function T.Spells()
    local class, side, list = T.Class(), Side(), {}
    if not class then return list end
    for _, entry in ipairs(F.TELEPORTS or {}) do
        if entry.class == class and (entry.side == nil or side == nil or entry.side == side) and T.Known(entry.id) then list[#list + 1] = entry end
    end
    return list
end

-- What the route planner is given: { sources = { { kind = "spell", id, name, teleport = true, dest, rune, cooldown = 0, left = 0 } }, runes = how many casts the bags
-- cover (math.huge when nothing is needed), buy = true when a mage without runes could buy them, cast } or nil when the character has no teleport.
function T.Env()
    local known = T.Spells()
    if #known == 0 then return nil end
    local free = T.Free()
    local owned = T.Runes()
    local sources, needs = {}, false
    for _, entry in ipairs(known) do
        sources[#sources + 1] = { kind = "spell", id = entry.id, name = NameOf(entry), teleport = true, dest = entry.dest, rune = entry.rune == true and not free, cooldown = 0, left = 0 }
        if entry.rune and not free then needs = true end
    end
    local runes = math.huge
    if needs then runes = owned or 0 end
    return { sources = sources, runes = runes, owned = owned or 0, buy = needs, free = free, cast = T.CAST }
end

-- What the planned route depends on, as text: the spells and the runes.
function T.Signature()
    local parts = {}
    for _, entry in ipairs(T.Spells()) do parts[#parts + 1] = entry.id end
    if #parts == 0 then return "-" end
    return table.concat(parts, ",") .. "/" .. tostring(T.Free() and "free" or T.Runes() or "?")
end

-- The nearest vendor of the runes (a spot of Data\Inns.lua's kind: { map, x, y, zone, town, continent }) of this character's side to a point, by the route's
-- own cost (`travel(a, b)` in yards), or nil.
function T.Vendor(from, travel)
    local side, best, bestYards = Side(), nil, nil
    for _, vendor in ipairs(F.RUNE_VENDORS or {}) do
        if vendor.side == nil or side == nil or vendor.side == side then
            local yards = from and travel and travel(from, vendor) or nil
            if yards and (not bestYards or yards < bestYards) then best, bestYards = vendor, yards end
        end
    end
    return best, bestYards
end

-- /dcw teleport: what the client says and what the route would use.
function T.Dump()
    local function Say(text) print("  " .. text) end
    F.Print("teleport:")
    Say("class: " .. tostring(T.Class() or "not readable") .. ", side: " .. tostring(Side() or "unknown"))
    for _, entry in ipairs(F.TELEPORTS or {}) do
        Say(string.format("%s %d (level %d%s): %s", entry.name, entry.id, entry.level, entry.side and (", " .. entry.side) or "", T.Known(entry.id) and "known" or "not known"))
    end
    local free, which = T.Free()
    Say("Reagent Economy: " .. (free and ("known (spell " .. which .. ")") or "not known"))
    local runes = T.Runes()
    Say("Rune of Teleportation " .. tostring((F.TELEPORT_RUNE or {}).id) .. ": " .. (runes == nil and "count not readable" or (runes .. " in the bags")))
    local env = T.Env()
    Say("used by the route: " .. (env and string.format("yes (%d spell(s), runes for %s)", #env.sources, env.runes == math.huge and "any number" or tostring(env.runes)) or "no (no teleport spell known)"))
    local state = F.RouteUI and F.RouteUI.state
    local plan = state and (state.route or state.plan)
    for index, line in ipairs(plan and plan.teleportNotes or {}) do
        if index <= 40 then Say("route: " .. line) end
    end
end
