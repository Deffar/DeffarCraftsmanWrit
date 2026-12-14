-- Deffar Craftsman's Writ: the way home. The Hearthstone (an item, 1 hour cooldown) or a shaman's Astral Recall (a spell, 15 minutes) takes the player to the
-- inn the character is bound to; the route uses it where that is quicker than the way on foot or by air (Route.lua Ro.Hearths).
-- What is read from the client: the bind location's NAME (GetBindLocation: "Goldshire"; the game gives no position), whether the Hearthstone is carried or
-- Astral Recall is known, and their cooldowns. The place is the innkeeper of Data\Inns.lua whose town, inn or zone has that name. Every call is a
-- HYPOTHESIS on Forever until /dcw hearth has been seen to answer (plans/api-facts.md FOR-0249).
local _, F = ...
local H = {}
F.Hearth = H

H.ITEM, H.SPELL = 6948, 556   -- the Hearthstone and Astral Recall
H.ITEM_COOLDOWN, H.SPELL_COOLDOWN = 3600, 900   -- seconds (Wowhead's Forever page: Astral Recall 15 min; the Hearthstone 1 hour)
H.CAST = 10   -- seconds of casting, both

local function Lower(text) return F.String(text) and text:lower() or nil end

-- The side of this character: "A", "H" or nil.
local function Side()
    local group = type(_G.UnitFactionGroup) == "function" and _G.UnitFactionGroup("player") or nil
    return group == "Alliance" and "A" or group == "Horde" and "H" or nil
end

-- The name the game gives the bind location, or nil.
function H.BindName()
    if type(_G.GetBindLocation) ~= "function" then return nil end
    local ok, name = pcall(_G.GetBindLocation)
    if ok and F.String(name) and F.Readable(name) and name ~= "" then return name end
    return nil
end

-- The innkeeper entry of Data\Inns.lua (a side this character can use) the name stands for: the town, then the inn, then the zone, whole words first, then
-- a part of one. nil when the name matches nothing (the bind location is not in the list).
function H.Find(name, side)
    local want = Lower(name)
    if not want then return nil end
    local mine = {}
    for _, inn in ipairs(F.INNS or {}) do
        if inn.side == nil or side == nil or inn.side == side then mine[#mine + 1] = inn end
    end
    for _, field in ipairs({ "town", "inn", "zone" }) do
        for _, inn in ipairs(mine) do if Lower(inn[field]) == want then return inn end end
    end
    for _, field in ipairs({ "town", "inn", "zone" }) do
        for _, inn in ipairs(mine) do
            local have = Lower(inn[field])
            if have and (have:find(want, 1, true) or want:find(have, 1, true)) then return inn end
        end
    end
    return nil
end

-- The place the character is bound to: the entry of Data\Inns.lua, or nil and why ("no name", "no match").
function H.Inn()
    local name = H.BindName()
    if not name then return nil, "the client does not say where the character is bound" end
    local inn = H.Find(name, Side())
    if not inn then return nil, "no innkeeper of the list is at \"" .. name .. "\"" end
    return inn, name
end

-- The seconds left of a cooldown given the client's start and duration (0 when it is not running).
local function Left(start, duration)
    if not (F.Number(start) and F.Number(duration)) then return nil end
    if start < 0 or duration < 0 then return nil end
    if start == 0 or duration == 0 then return 0 end
    local now = type(_G.GetTime) == "function" and _G.GetTime() or nil
    if not F.Number(now) then return nil end
    local left = start + duration - now
    if left > duration + 60 then left = left - 4294967.296 end   -- (GetTime counts milliseconds in 32 bits: after 49.7 days of PC uptime it starts again and the time left comes out too long)
    if left > duration + 60 then return nil end
    return math.max(0, left)
end

-- The seconds left on the Hearthstone's cooldown, or nil when it cannot be read.
function H.ItemLeft()
    local start, duration
    if F.Has(_G.C_Container, "GetItemCooldown") then
        local ok, a, b = pcall(_G.C_Container.GetItemCooldown, H.ITEM)
        if ok then start, duration = a, b end
    elseif type(_G.GetItemCooldown) == "function" then
        local ok, a, b = pcall(_G.GetItemCooldown, H.ITEM)
        if ok then start, duration = a, b end
    end
    return Left(start, duration)
end

-- The seconds left on Astral Recall's cooldown, or nil when it cannot be read.
function H.SpellLeft()
    local start, duration
    if F.Has(_G.C_Spell, "GetSpellCooldown") then
        local ok, info = pcall(_G.C_Spell.GetSpellCooldown, H.SPELL)
        if ok and F.Table(info) then start, duration = info.startTime, info.duration end
    elseif type(_G.GetSpellCooldown) == "function" then
        local ok, a, b = pcall(_G.GetSpellCooldown, H.SPELL)
        if ok then start, duration = a, b end
    end
    return Left(start, duration)
end

local function SpellKnown()
    if type(_G.IsPlayerSpell) == "function" then
        local ok, known = pcall(_G.IsPlayerSpell, H.SPELL)
        if ok and F.Readable(known) then return known == true end
    end
    if type(_G.IsSpellKnown) == "function" then
        local ok, known = pcall(_G.IsSpellKnown, H.SPELL)
        if ok and F.Readable(known) then return known == true end
    end
    return false
end

local function SpellName()
    if F.Has(_G.C_Spell, "GetSpellName") then
        local ok, name = pcall(_G.C_Spell.GetSpellName, H.SPELL)
        if ok and F.String(name) and name ~= "" then return name end
    end
    return "Astral Recall"
end

-- Saved labels are informational; executable spell names come from the known spell identity.
-- The picture of a way home or of a teleport: the spell's (kind "spell") or the item's icon, a file id the client gives, or nil.
function H.Icon(kind, id)
    if not F.Integer(id, 1, 2147483647) then return nil end
    local calls = kind == "spell" and { { _G.C_Spell, "GetSpellTexture" }, { _G, "GetSpellTexture" } } or { { _G.C_Item, "GetItemIconByID" }, { _G, "GetItemIcon" } }
    for _, call in ipairs(calls) do
        if F.Has(call[1], call[2]) then
            local ok, icon = pcall(call[1][call[2]], id)
            if ok and F.Readable(icon) and (F.Integer(icon, 1, 2147483647) or F.String(icon)) then return icon end
        end
    end
    return nil
end

function H.NameOf(kind)
    if kind == "spell" then return SpellName() end
    if kind == "item" then return "Hearthstone" end
    return nil
end

-- The ways home this character has: { { kind = "item" | "spell", id, name, cooldown (seconds), left (seconds before it can be used now) } }. A cooldown
-- that cannot be read is excluded until a readable answer arrives.
function H.Sources()
    local list = {}
    local owned, itemLeft, spellLeft = F.OwnedKnown(H.ITEM), H.ItemLeft(), H.SpellLeft()
    if owned and owned > 0 and itemLeft ~= nil then
        list[#list + 1] = { kind = "item", id = H.ITEM, name = "Hearthstone", cooldown = H.ITEM_COOLDOWN, left = itemLeft }
    end
    if SpellKnown() and spellLeft ~= nil then
        list[#list + 1] = { kind = "spell", id = H.SPELL, name = SpellName(), cooldown = H.SPELL_COOLDOWN, left = spellLeft }
    end
    return list
end

-- What the route planner is given: { inn, sources, cast } or nil when the character cannot go home or the place is not known.
function H.Env()
    local sources = H.Sources()
    if #sources == 0 then return nil end
    local inn = H.Inn()
    if not inn then return nil end
    return { inn = inn, sources = sources, cast = H.CAST }
end

local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
H.Clock = Clock

-- /dcw hearth: what the client says and what the route would use.
function H.Dump()
    local function Say(text) print("  " .. text) end
    F.Print("hearth:")
    local name = H.BindName()
    Say("GetBindLocation: " .. (type(_G.GetBindLocation) == "function" and tostring(name or "nothing readable") or "MISSING"))
    local inn, why = H.Inn()
    Say(inn and string.format("inn: %s, %s (map %d, %.1f %.1f)%s", tostring(inn.town), tostring(inn.zone), inn.map, inn.x, inn.y, inn.inn and (", " .. inn.inn) or "")
        or ("inn: none (" .. tostring(why) .. ")"))
    local owned = F.OwnedKnown(H.ITEM)
    Say(string.format("Hearthstone %d: %s, cooldown left %s", H.ITEM, owned == nil and "count not readable" or (owned > 0 and "carried" or "not carried"),
        H.ItemLeft() and Clock(H.ItemLeft()) or "not readable"))
    Say(string.format("Astral Recall %d: %s, cooldown left %s", H.SPELL, SpellKnown() and "known" or "not known", H.SpellLeft() and Clock(H.SpellLeft()) or "not readable"))
    Say("used by the route: " .. (H.Env() and "yes" or "no (it needs a way home and a known inn)"))
    -- the legs of the route shown (open the Route window first): what each would cost on foot or by air, and from the inn
    local state = F.RouteUI and F.RouteUI.state
    local plan = state and (state.route or state.plan)
    if not (plan and plan.hearthNotes) then
        Say("route: none planned yet (open the Route window, then run /dcw hearth again)")
    else
        for index, line in ipairs(plan.hearthNotes) do
            if index <= 40 then Say("route: " .. line) end
        end
    end
end

-- The seconds left before the way home of that kind can be used, or nil when unavailable.
function H.LeftOf(kind)
    if kind == "spell" then return H.SpellLeft() end
    if kind == "item" then return H.ItemLeft() end
    return nil
end

-- What the planned route depends on, as text: the bind location, and for each way home whether it can be used now (else the minutes left in fives).
function H.Signature()
    local parts = { H.BindName() or "-" }
    for _, source in ipairs(H.Sources()) do
        parts[#parts + 1] = source.kind .. (source.left > 0 and tostring(math.ceil(source.left / 300)) or "0")
    end
    return table.concat(parts, ",")
end
