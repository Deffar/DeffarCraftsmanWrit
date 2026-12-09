-- Deffar Craftsman's Writ: the character's standing with the trade faction (Horde: Durotar Supply and Logistics, Alliance: Azeroth Commerce
-- Authority; faction ids 2587 and 2586, GD-0012) and whether a writ quest was already handed in.
-- Every call here is a HYPOTHESIS on Forever until the human has seen it (plans/api-facts.md FOR-0226): C_Reputation.GetFactionDataByID is the
-- retail call, GetFactionInfoByID the older one, C_QuestLog.IsQuestFlaggedCompleted the quest flag. Each is capability-checked, nothing is
-- guessed when one is missing (the window then shows nothing for it), and /dcw rep prints what the client answered.
local _, F = ...
local R = {}
F.Reputation = R

R.FACTIONS = { Alliance = 2586, Horde = 2587 }

-- The faction id of the character's side, nil when the game does not say.
function R.FactionID()
    if type(UnitFactionGroup) ~= "function" then return nil end
    local group = UnitFactionGroup("player")
    return F.String(group) and R.FACTIONS[group] or nil
end

-- The standing's name ("Friendly"): the game's own label for the reaction number.
local function StandingLabel(reaction)
    if not F.Integer(reaction, 1, 8) then return nil end
    local label = _G["FACTION_STANDING_LABEL" .. reaction]
    return F.String(label) and label or nil
end

-- { name, standing (text or nil), current, max } or nil and why. `current` / `max` are the points into the present standing and what it spans,
-- nil when the client does not give the bounds.
function R.Read()
    local id = R.FactionID()
    if not id then return nil, "no faction" end
    local name, reaction, low, high, value
    if F.Has(_G.C_Reputation, "GetFactionDataByID") then
        local ok, data = pcall(_G.C_Reputation.GetFactionDataByID, id)
        if ok and F.Table(data) then
            name, reaction, value = data.name, data.reaction, data.currentStanding
            low, high = data.currentReactionThreshold, data.nextReactionThreshold
        end
    end
    if not name and type(_G.GetFactionInfoByID) == "function" then
        local ok, n, _, standing, barMin, barMax, barValue = pcall(_G.GetFactionInfoByID, id)
        if ok and F.String(n) then name, reaction, low, high, value = n, standing, barMin, barMax, barValue end
    end
    if not F.String(name) then return nil, "unreadable" end
    local result = { id = id, name = name, standing = StandingLabel(reaction), reaction = F.Integer(reaction, 1, 8) and reaction or nil }
    if F.Number(low) and F.Number(high) and F.Number(value) and high > low then
        result.current, result.max = value - low, high - low
    end
    return result
end

-- The Merchant's Favor the hand-ins give: currency 3402 (GD-0014). Like every call here a HYPOTHESIS on Forever until the human has seen it (FOR-0233):
-- C_CurrencyInfo.GetCurrencyInfo is the retail call, the global GetCurrencyInfo the older one. { name, count, icon, max } or nil when neither answers.
R.FAVOR_CURRENCY = 3402
function R.Favor()
    local id = R.FAVOR_CURRENCY
    local name, count, icon, max
    if F.Has(_G.C_CurrencyInfo, "GetCurrencyInfo") then
        local ok, data = pcall(_G.C_CurrencyInfo.GetCurrencyInfo, id)
        if ok and F.Table(data) then name, count, icon, max = data.name, data.quantity, data.iconFileID, data.maxQuantity end
    end
    if not F.String(name) and type(_G.GetCurrencyInfo) == "function" then
        local ok, n, amount, texture, _, _, totalMax = pcall(_G.GetCurrencyInfo, id)
        if ok then name, count, icon, max = n, amount, texture, totalMax end
    end
    if not (F.String(name) and name ~= "" and F.Number(count)) then return nil end
    return { id = id, name = name, count = count, icon = (F.Number(icon) or F.String(icon)) and icon or nil, max = (F.Number(max) and max > 0) and max or nil }
end

-- What /dcw rep prints: the raw answers, so the next person to read the ledger can see what the client gave.
function R.Dump()
    local id = R.FactionID()
    F.Print("faction id for this side: " .. tostring(id))
    local favor = R.Favor()
    F.Print("Merchant's Favor (currency " .. R.FAVOR_CURRENCY .. "): " .. (favor and (favor.name .. " " .. favor.count .. (favor.max and (" / " .. favor.max) or "")) or "not readable"))
    if F.Has(_G.C_Reputation, "GetFactionDataByID") then
        local ok, data = pcall(_G.C_Reputation.GetFactionDataByID, id)
        if ok and F.Table(data) then
            local keys = {}
            for key, value in pairs(data) do
                if F.Readable(value) and (type(value) == "string" or type(value) == "number" or type(value) == "boolean") then
                    keys[#keys + 1] = key .. "=" .. tostring(value)
                end
            end
            table.sort(keys)
            F.Print("C_Reputation.GetFactionDataByID: " .. table.concat(keys, ", "))
        else
            F.Print("C_Reputation.GetFactionDataByID gave " .. tostring(ok and data or "an error"))
        end
    else
        F.Print("C_Reputation.GetFactionDataByID is missing")
    end
    if type(_G.GetFactionInfoByID) == "function" then
        local answers = { pcall(_G.GetFactionInfoByID, id) }
        local text = {}
        for index = 2, math.min(#answers, 10) do text[#text + 1] = tostring(F.Readable(answers[index]) and answers[index] or "?") end
        F.Print("GetFactionInfoByID: " .. table.concat(text, ", "))
    end
end

-- What /dcw talents prints: every node of the legacy Resourcefulness tree (treeID 1189, FOR-0174) with its name and rank, to find the node of
-- Diplomat (2% reputation per rank, reported 2026-12-04). Read only; nothing is guessed from it, the node is recorded in the ledger first.
function R.DumpTalents()
    local traits = _G.C_Traits
    local tree = 1189
    if not (F.Has(traits, "GetConfigIDByTreeID") and F.Has(traits, "GetTreeNodes") and F.Has(traits, "GetNodeInfo")) then
        F.Print("talents: C_Traits.GetConfigIDByTreeID / GetTreeNodes / GetNodeInfo is missing here.")
        return
    end
    local config = traits.GetConfigIDByTreeID(tree)
    F.Print("talents: tree " .. tree .. ", config " .. tostring(config))
    if not F.Integer(config, 1, 2147483647) then return end
    local nodes = traits.GetTreeNodes(tree)
    if not F.Table(nodes) then F.Print("talents: GetTreeNodes gave " .. tostring(nodes)); return end
    for _, node in ipairs(nodes) do
        local info = traits.GetNodeInfo(config, node)
        local name = "?"
        if F.Table(info) then
            local entry = info.activeEntry and info.activeEntry.entryID or (F.Table(info.entryIDs) and info.entryIDs[1]) or nil
            if entry and F.Has(traits, "GetEntryInfo") then
                local entryInfo = traits.GetEntryInfo(config, entry)
                local definition = F.Table(entryInfo) and entryInfo.definitionID or nil
                if definition and F.Has(traits, "GetDefinitionInfo") then
                    local def = traits.GetDefinitionInfo(definition)
                    if F.Table(def) then
                        name = F.Readable(def.overrideName) and def.overrideName or "?"
                        if (name == "?" or name == "") and def.spellID and F.Has(_G.C_Spell, "GetSpellInfo") then
                            local spell = _G.C_Spell.GetSpellInfo(def.spellID)
                            if F.Table(spell) and F.Readable(spell.name) then name = spell.name end
                        end
                    end
                end
            end
            print(string.format("  node %s: %s, rank %s/%s", tostring(node), tostring(name), tostring(info.currentRank), tostring(info.maxRanks)))
        else
            print("  node " .. tostring(node) .. ": no info")
        end
    end
end

---------------------------------------------------------------------------
-- Diplomat: the legacy Resourcefulness talent (tree 1189, node 110314, 5 ranks, "2% reputation per rank", reported 2026-12-04, FOR-0228).
-- The rank is read with C_Traits as Master Chef's is (FOR-0174); the node is only trusted when it reports five ranks. A rank the player set with
-- /dcw diplomat comes first, then the live read, then the last good read of this character, then 0. Whether the bonus applies to a writ's
-- reputation, and how the game rounds it, is NOT confirmed (FOR-0228): the figure shown is the writ's own times (1 + 2% x rank), to the nearest point.
---------------------------------------------------------------------------
R.DIPLOMAT = { tree = 1189, node = 110314, max = 5, step = 0.02 }

-- The rank the game reports, or nil and why.
function R.ReadDiplomat()
    local traits = _G.C_Traits
    if not (F.Has(traits, "GetConfigIDByTreeID") and F.Has(traits, "GetNodeInfo")) then return nil, "api" end
    local config = traits.GetConfigIDByTreeID(R.DIPLOMAT.tree)
    if not F.Integer(config, 1, 2147483647) then return nil, "config" end
    local node = traits.GetNodeInfo(config, R.DIPLOMAT.node)
    if not F.Table(node) then return nil, "node" end
    if F.Integer(node.currentRank, 0, R.DIPLOMAT.max) and node.maxRanks == R.DIPLOMAT.max then return node.currentRank end
    return nil, "shape"
end

-- The rank the figures use and where it came from: "manual", "game", "saved" or "unknown" (0).
function R.Diplomat()
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    if char and F.Integer(char.diplomat, 0, R.DIPLOMAT.max) then return char.diplomat, "manual" end
    local live = R.ReadDiplomat()
    if live then
        if char then char.diplomatSeen = live end
        return live, "game"
    end
    if char and F.Integer(char.diplomatSeen, 0, R.DIPLOMAT.max) then return char.diplomatSeen, "saved" end
    return 0, "unknown"
end

-- Sets (0-5) or clears (nil) the rank by hand. True when kept.
function R.SetDiplomat(rank)
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    if not char then return false end
    if rank ~= nil and not F.Integer(rank, 0, R.DIPLOMAT.max) then return false end
    char.diplomat = rank
    return true
end

-- A function that turns a writ's own reputation into what this character gains (read once, so a list of rows asks the game once).
function R.Gainer()
    local rank = R.Diplomat()
    local factor = 1 + R.DIPLOMAT.step * rank
    return function(rep) return math.floor(rep * factor + 0.5) end, rank
end

-- Whether the quest is in the quest log (the writ was used and the quest accepted; the writ item stays in the bags, observed 2026-12-04, FOR-0231):
-- true, false, or nil when the client cannot say.
function R.OnQuest(questID)
    if F.Has(_G.C_QuestLog, "IsOnQuest") then
        local ok, on = pcall(_G.C_QuestLog.IsOnQuest, questID)
        if ok and F.Readable(on) and type(on) == "boolean" then return on end
    end
    return nil
end

-- The quests this character handed in, kept in its saved record (`chars[character].done[quest] = true`). A writ quest is done once and for
-- ever, so a hand-in is never forgotten: not at a reset, not when the client stops reporting the flag.
local function Remember(questID)
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    if not char then return end
    if type(char.done) ~= "table" then char.done = {} end
    char.done[questID] = true
end

function R.Remember(questID) Remember(questID) end

-- How many writs are known handed in for this character.
function R.CountDone()
    local n = 0
    for _, writ in ipairs(F.WRITS or {}) do if R.Done(writ.quest) == true then n = n + 1 end end
    return n
end

-- At login, a few seconds in (the quest log is filled by then): the sweep, once, and one line when it found something.
function R.SweepSoon()
    local function Run()
        local found = R.Sweep()
        if found > 0 then
            F.Print(string.format("%d writ(s) you handed in before are now marked done.", found))
            if F.UI and F.UI.RefreshSoon then F.UI.RefreshSoon() end
        end
    end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(8, Run) else Run() end
end

-- Asks the client about every writ's quest, not only the ones a window lists, and remembers the handed-in ones for this character.
-- Returns how many were found handed in that were not known before, and how many the client could answer for (0: it cannot say).
function R.Sweep()
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    local found, answered = 0, 0
    for _, writ in ipairs(F.WRITS or {}) do
        local saved = char and type(char.done) == "table" and char.done[writ.quest] == true
        local done = R.Done(writ.quest)
        if done ~= nil then answered = answered + 1 end
        if done == true and not saved then found = found + 1 end
    end
    return found, answered
end

-- Whether the quest was handed in: true when the client's quest flag says so (and it is then remembered) or when it was seen done before,
-- false when it says not, or nil when the client cannot say and nothing was remembered.
function R.Done(questID)
    local flagged
    if F.Has(_G.C_QuestLog, "IsQuestFlaggedCompleted") then
        local ok, done = pcall(_G.C_QuestLog.IsQuestFlaggedCompleted, questID)
        if ok and F.Readable(done) and type(done) == "boolean" then flagged = done end
    end
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    local saved = char and type(char.done) == "table" and char.done[questID] == true
    if flagged == true then
        if not saved then Remember(questID) end
        return true
    end
    if saved then return true end
    return flagged
end
