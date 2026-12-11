-- Deffar Craftsman's Writ: the small things every file uses. Accessible-value guards (the same pattern as the other Forever addons, FOR-0008 and
-- FOR-0009), chat output, money text and the item reads (icon, quality, name, link). No frames, no events, no saved data of its own.
local addonName, F = ...
F.VERSION = "0.1.3"
F.CALLER = addonName   -- Auctionator wants the calling addon's name as its first argument

local MAX_INT = 9007199254740991

function F.SafetyAvailable()
    return type(issecretvalue) == "function" and type(canaccessvalue) == "function"
        and type(issecrettable) == "function" and type(canaccesstable) == "function"
end

function F.Readable(value)
    return F.SafetyAvailable() and not issecretvalue(value) and canaccessvalue(value)
end

function F.Table(value)
    return F.Readable(value) and type(value) == "table"
        and not issecrettable(value) and canaccesstable(value)
end

function F.Has(object, method)
    return F.Table(object) and F.Readable(object[method]) and type(object[method]) == "function"
end

function F.String(value)
    return F.Readable(value) and type(value) == "string"
end

function F.Number(value)
    return F.Readable(value) and type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

function F.Integer(value, minimum, maximum)
    return F.Number(value) and value >= minimum and value <= maximum and value == math.floor(value)
end

function F.Print(message)
    print("|cffffd100DCW|r " .. message)
end

---------------------------------------------------------------------------
-- Money text: gold / silver / copper coloured like the game's coins, copper dropped once there is gold (3s20c, no spaces).
---------------------------------------------------------------------------
local GOLD_C, SILVER_C, COPPER_C = "|cffffd700", "|cffc7c7cf", "|cffeda55f"

function F.Money(copper)
    if not F.Number(copper) then return "?" end
    local negative = copper < 0
    local value = math.floor(math.abs(copper) + 0.5)
    local gold = math.floor(value / 10000)
    local silver = math.floor(value % 10000 / 100)
    local rest = value % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = GOLD_C .. gold .. "g|r" end
    if silver > 0 then parts[#parts + 1] = SILVER_C .. silver .. "s|r" end
    if rest > 0 and gold == 0 then parts[#parts + 1] = COPPER_C .. rest .. "c|r" end
    local text = #parts == 0 and (COPPER_C .. "0c|r") or table.concat(parts, "")
    if negative and value > 0 then text = "|cffff6060-|r" .. text end
    return text
end

---------------------------------------------------------------------------
-- Items. The generated data (Data\Writs.lua) carries each item's English name, so a row has a name before the game has loaded the item.
---------------------------------------------------------------------------
local meta = {}

-- { id, name, quality, icon } for an item id: the game's answer where it has one, else what the data knows. Asks the game to load an item it
-- does not have yet (GET_ITEM_INFO_RECEIVED then refreshes the window), at most once every few seconds per item.
function F.ItemMeta(id)
    local m = meta[id]
    if not m then
        m = { id = id }
        meta[id] = m
    end
    if not m.icon and F.Has(C_Item, "GetItemInfoInstant") then
        local _, _, _, _, icon = C_Item.GetItemInfoInstant(id)
        if F.Readable(icon) and (type(icon) == "number" or type(icon) == "string") then m.icon = icon end
    end
    if not m.loaded and F.Has(C_Item, "GetItemInfo") then
        local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(id)
        if F.String(name) and name ~= "" then
            m.name, m.loaded = name, true
            if F.Integer(quality, 0, 10) then m.quality = quality end
            if F.Readable(icon) and (type(icon) == "number" or type(icon) == "string") then m.icon = icon end
        end
    end
    if not m.loaded and F.Has(C_Item, "RequestLoadItemDataByID") then
        local now = type(GetTime) == "function" and GetTime() or 0
        if not m.askedAt or now - m.askedAt >= 5 then
            m.askedAt = now
            C_Item.RequestLoadItemDataByID(id)
        end
    end
    return m
end

-- The item's name: the game's, else the generated data's `fallback`.
function F.ItemName(id, fallback)
    local m = F.ItemMeta(id)
    return m.name or fallback or ("item " .. tostring(id))
end

-- An item for a chat line: its real link when the game has the item, else its name.
function F.ItemLink(id, name)
    if F.Integer(id, 1, MAX_INT) and F.Has(C_Item, "GetItemInfo") then
        local _, link = C_Item.GetItemInfo(id)
        if F.String(link) and link:find("|Hitem:", 1, true) then return link end
    end
    if F.String(name) and name ~= "" then return name end
    return id and ("item " .. tostring(id)) or "?"
end

-- A Shift-click on an item, handled as the game handles it on a bag item or a chat link: the link goes into an open chat box, and otherwise the
-- addons that hook ChatEdit_InsertLink take it (Auctionator searches its shopping window for the name, TSM does the same on Browse).
function F.LinkItem(id, name)
    local link = F.ItemLink(id, name)
    if type(_G.HandleModifiedItemClick) == "function" then
        _G.HandleModifiedItemClick(link)
        return true
    end
    if type(_G.ChatEdit_InsertLink) == "function" then
        _G.ChatEdit_InsertLink(link)
        return true
    end
    return false
end

-- The hover tips can be switched off (the settings window: Hover tips; saved as db.hoverTips, on unless it is false). Every tooltip the addon shows
-- starts with F.TipOwner instead of GameTooltip:SetOwner: false means "show nothing", and the caller returns.
function F.TipsOn()
    return not (F.db and F.db.hoverTips == false)
end

function F.TipOwner(owner, anchor)
    if type(GameTooltip) ~= "table" or not F.TipsOn() then return false end
    GameTooltip:SetOwner(owner, anchor)
    return true
end

-- What the character carries: the bags only (no bank).
-- nil when the game does not say (bookkeeping that compares two looks must not read that as an empty bag: Codex review 2026-12-06).
function F.OwnedKnown(id)
    local count
    if F.Has(C_Item, "GetItemCount") then count = C_Item.GetItemCount(id, false, false, false, false)
    elseif type(GetItemCount) == "function" then count = GetItemCount(id, false, false) end
    return F.Integer(count, 0, MAX_INT) and count or nil
end

-- The same, 0 when unreadable (a display count).
function F.Owned(id)
    return F.OwnedKnown(id) or 0
end

-- What the character holds: the bags, the bank (as the game last saw it: only known once the bank has been opened) and the mailbox (as it last
-- showed, Core\Mail.lua). 0 when unreadable. For a display only: the bookkeeping of fills compares bags with bags (F.OwnedKnown).
function F.Held(id)
    local count
    if F.Has(C_Item, "GetItemCount") then count = C_Item.GetItemCount(id, true, false, false, false)
    elseif type(GetItemCount) == "function" then count = GetItemCount(id, true, false) end
    count = F.Integer(count, 0, MAX_INT) and count or 0
    return math.max(count, F.Owned(id)) + (F.Mail and F.Mail.Count(id) or 0)
end
