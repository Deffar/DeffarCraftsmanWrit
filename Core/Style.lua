-- Deffar Craftsman's Writ: the look the window shares, the same palette and helpers as Deffar Profession Profit's Style.lua (plans/dpp-style.md
-- is the rule: never choose a colour, a money format or a tooltip layout inline; add it here first). Plain functions and tables only.
--   items and units sage, percentages dusty teal; money keeps its gold, silver and copper (F.Money); the words in a tooltip are its grey; an item
--   is its icon and its name in the item's quality colour.
local _, F = ...
local S = {}
F.Style = S

S.DIM = { 0.7, 0.7, 0.73 }               -- the left side of a tooltip line
S.ORANGE = { 1, 0.65, 0.2 }
S.QUALITY = { [0] = {0.62, 0.62, 0.62}, [1] = {0.90, 0.90, 0.92}, [2] = {0.12, 1, 0},
    [3] = {0, 0.44, 0.87}, [4] = {0.64, 0.21, 0.93}, [5] = {1, 0.50, 0} }

local SAGE, SAND, TEAL, GREYTEXT = "|cffa5b88a", "|cffd2b787", "|cff8fb5a8", "|cffb3b3ba"
S.SAGE, S.SAND, S.TEAL, S.GREYTEXT = SAGE, SAND, TEAL, GREYTEXT
S.GREEN, S.RED = "|cff59e659", "|cffff6666"
S.GOLDCODE = "|cffffd100"
S.GREENRGB, S.REDRGB = { 0.349, 0.902, 0.349 }, { 1, 0.4, 0.4 }   -- S.GREEN and S.RED as colours for a text or a texture
-- The Route button's label: a map in front of the word (the game's font has no emoji, so it is a texture in the text), so it reads as a way-finder.
S.ROUTE_LABEL = "|TInterface\\Icons\\INV_Misc_Map_01:14:14:0:-1|t Route"
-- An NPC's name: the colour of the vendor line in Profession Profit's hover text (MaterialVendors.lua, 1, 0.82, 0.4), as a colour and as a code.
S.NPC, S.NPCCODE = { 1, 0.82, 0.4 }, "|cffffd166"
S.ORANGECODE = "|cffffa633"   -- S.ORANGE as a colour code

-- The game's own pictures for what a route step is, written into a text: the golden "!" of a quest to accept, the golden "?" of one to hand in, the minimap's
-- mailbox and flight master. S.Icon(kind) is "" for a kind it does not know.
S.ICONS = {
    accept = "Interface\\GossipFrame\\AvailableQuestIcon",
    turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
    mailbox = "Interface\\Minimap\\Tracking\\Mailbox",
    flight = "Interface\\Minimap\\Tracking\\FlightMaster",
}
function S.Icon(kind, size)
    local path = kind and S.ICONS[kind]
    if not path then return "" end
    size = size or 14
    return "|T" .. path .. ":" .. size .. ":" .. size .. ":0:0|t "
end

-- The ring that closes in on a map pin (Waypoint.lua): ring.tga (the title gold) with four golden-brown triangles under it (triangles.tga).
S.PULSE = { TEXTURE = "Interface\\AddOns\\DeffarCraftsmansWrit\\ring", TRIANGLES = "Interface\\AddOns\\DeffarCraftsmansWrit\\triangles",
    SIZE = 0.05, FROM = 3, TO = 0.8, CLOSE = 0.4375, FADE_IN = 0.225, FADE_OUT = 0.3125, LOOPS = 3, DEGREES = 90 }

function S.Paint(code, text) return code .. text .. "|r" end
function S.Percent(text) return S.Paint(TEAL, text) end
function S.Plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

-- A profit in a tooltip or a figure: only the sign is coloured (green +, red -), the amount keeps the gold, silver and copper of any money
-- (the same as Profession Profit's Style.Signed).
function S.Signed(copper)
    if not F.Number(copper) then return "?" end
    local value = math.floor(math.abs(copper) + 0.5)
    if value == 0 then return F.Money(0) end
    return (copper > 0 and (S.GREEN .. "+|r") or (S.RED .. "-|r")) .. F.Money(value)
end

function S.Count(n) return S.Paint(SAGE, tostring(n)) end
function S.Grey(text) return S.Paint(GREYTEXT, text) end

-- "|cffrrggbb" for an item quality (0 grey ... 5 orange).
function S.QualityCode(quality)
    local c = S.QUALITY[quality or 1] or S.QUALITY[1]
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- "[icon] Name": the item's icon in front and the name in its quality colour. `fallback` is the data's name until the game has the item.
function S.ItemLabel(id, fallback)
    local meta = F.ItemMeta(id)
    return (meta.icon and ("|T" .. tostring(meta.icon) .. ":0|t ") or "")
        .. S.QualityCode(meta.quality) .. (meta.name or fallback or ("Item " .. tostring(id))) .. "|r"
end

-- "[icon] Name x5": a quantity after the label in sage.
function S.ItemQty(id, fallback, quantity)
    return S.ItemLabel(id, fallback) .. " " .. S.Paint(SAGE, "x" .. quantity)
end

-- A tooltip line: a grey label on the left, the figure on the right.
function S.Line(tip, left, right)
    tip:AddDoubleLine(left, right, S.DIM[1], S.DIM[2], S.DIM[3], 1, 1, 1)
end

function S.Title(tip, text) tip:AddLine(text, 1, 0.82, 0) end

-- The click lines of a tooltip ("Shift-click: Price details"): the hint blue, one short line each.
S.HINT = { 0.5, 0.8, 1 }
function S.Hint(tip, text) tip:AddLine(text, S.HINT[1], S.HINT[2], S.HINT[3]) end

function S.Reason(tip, text) tip:AddLine(text, S.DIM[1], S.DIM[2], S.DIM[3], true) end
function S.Good(tip, text) tip:AddLine(S.Paint(S.GREEN, text), 1, 1, 1, true) end
function S.Missing(tip, names) tip:AddLine(S.Paint(S.RED, "Missing:") .. " " .. names, 1, 1, 1, true) end
function S.Note(tip, text) tip:AddLine(text, S.ORANGE[1], S.ORANGE[2], S.ORANGE[3], true) end

---------------------------------------------------------------------------
-- Columns (the rule of Deffar Profession Profit's tables): the number columns are as wide as their content, a small gap apart, at the right edge;
-- the name column is the flexible one and takes whatever width is left. `cols` is the visible columns left to right, { { key, w } }; `opts` is
-- { gap, nameX (where the name starts, from the window's left edge), minName, rightPad, width (the width asked for, 0 for none) }. Returns
-- positions ({ [key] = { x, w } }, x from the window's left edge), the name column's width, the window width and the least width that fits.
---------------------------------------------------------------------------
S.BASE_WIDTH = 660   -- the least width of a window: as Deffar Profession Profit's, and a window is only wider when its columns need it

-- The general backgrounds, as Profession Profit's (its TSM-coloured set is not used here): the window, the strip the tabs sit on, the two row shades.
S.BACKGROUNDS = { default = { window = { 0, 0, 0, 0.92 }, tabBar = { 0.035, 0.035, 0.04, 1 }, row = { 0.035, 0.035, 0.04, 0.9 }, rowAlt = { 0.065, 0.065, 0.073, 1 } } }
function S.Background() return S.BACKGROUNDS.default end

-- The colours that tell zones apart (the mail window's picks): one colour a zone, from the first, repeating after the last.
S.ZONES = { { 0.95, 0.70, 0.25 }, { 0.40, 0.80, 0.95 }, { 0.60, 0.90, 0.45 }, { 0.90, 0.50, 0.75 }, { 0.80, 0.65, 1.0 }, { 0.95, 0.55, 0.45 } }
function S.ZoneColour(index) return S.ZONES[((index or 1) - 1) % #S.ZONES + 1] end
-- The same colour as a text colour code ("|cfff2b340").
function S.ZoneCode(index)
    local c = S.ZoneColour(index)
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

function S.Columns(cols, opts)
    local total = 0
    for _, c in ipairs(cols) do total = total + c.w end
    local need = opts.nameX + opts.minName + #cols * opts.gap + total + opts.rightPad
    local width = math.max(opts.width or 0, need)
    local right = width - opts.rightPad
    local pos = {}
    for i = #cols, 1, -1 do
        local c = cols[i]
        pos[c.key] = { x = right - c.w, w = c.w }
        right = right - c.w - opts.gap
    end
    return pos, right - opts.nameX, width, need
end
