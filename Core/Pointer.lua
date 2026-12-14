-- Deffar Craftsman's Writ: the pointer, an arrow of our own on the screen that points at the next stop of a started route and says how many yards
-- away it is. The game's own arrow (the super-tracked user waypoint) never showed on Forever (observed 2026-12-04, FOR-0230), so this one is
-- drawn here: the game's Minimap arrow texture turned by (the direction to the target - the way the player faces), the colour by the distance
-- (the palette's green, orange and red). Above it the name: ZONE: NPC, the zone green when the player is in it and red when not, the NPC in the
-- colour of Profession Profit's vendor line. Under it the buttons of the route: Fly (takes the flight listed on the open flight map) and Accept (a
-- secure item button: the player's click uses the writ). Plain map calls, each capability-checked: the player's map and position, the target put
-- on the player's map through the continent (C_Map.GetWorldPosFromMapPos, then GetMapPosFromWorldPos), the map's size in yards
-- (C_Map.GetMapWorldSize) and GetPlayerFacing. When one is missing, or the target is on another continent, the arrow is hidden and the text says
-- why. It is not clickable (it never blocks the world) except while Shift is held: then it can be dragged, and the place is saved.
-- The technique is the one the installed Profession Planner's guide arrow shows works on Forever (All Rights Reserved: no code copied).
local _, F = ...
local P = {}
F.Pointer = P
local W = F.UI.W
local S = F.Style

local ARROW_SIZE, INTERVAL, WIDTH, STOP_SIZE = 72, 0.05, 260, 22
local FLY_PAD, FLY_MAX = 20, 520   -- the Fly button: room round its text, and the widest it gets
local ROW_Y = 22 + ARROW_SIZE + 4 + 24 + 6   -- the first button row: under the arrow (22 down, its size) and the yards line (about 24 high)
local CLOSE, MEDIUM, ARRIVED = 25, 150, 6   -- yards: green up to CLOSE, orange up to MEDIUM, red above; "arrived" inside ARRIVED
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local frame, target, held = nil, nil, false
local pendingBuild = false

local function InCombat() return type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true end

-- Pure: the direction and the distance. `east` and `south` are the yards from the player to the target (map x runs east, y runs south), `facing`
-- is GetPlayerFacing (radians, counter-clockwise from north). Returns the arrow's rotation (counter-clockwise, 0 = up) and the distance.
function P.Solve(east, south, facing)
    local bearing = atan2(-east, -south)   -- the direction to the target, counter-clockwise from north
    return bearing - facing, math.sqrt(east * east + south * south)
end

-- The colour of a distance, from the palette (the time-left colours of Profession Profit: green, orange, red).
function P.Color(distance)
    if distance <= CLOSE then return S.GREENRGB end
    if distance <= MEDIUM then return S.ORANGE end
    return S.REDRGB
end

-- The line above the arrow: "Zone: NPC", the zone green when the player is in it (point.same) and red when not, the NPC in its colour.
function P.NameText(point)
    local npc = point.name and (S.Icon(point.icon, 16) .. S.Paint(S.NPCCODE, point.name)) or ""   -- (the icon of a quest to accept or hand in, a mailbox, a flight master)
    if not point.zone then return npc end
    return S.Paint(point.same and S.GREEN or S.RED, point.zone) .. (npc ~= "" and (": " .. npc) or "")
end

local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
    return nil
end

-- What does not change from one look to the next is worked out once: a map's continent and size, and where a target lies on the map the player is on. The arrow
-- looks 20 times a second, and every look used to ask the game for all of it again (about six calls, most of them making new vector objects: garbage and CPU).
local mapInfo = {}                                   -- map id -> { continent, width, height }
local targetAt = setmetatable({}, { __mode = "k" })  -- target table -> { map, x, y, id (the player's map), continent, tx, ty }

-- The target as { yards east, yards south } from the player, or nil and a reason ("api", "continent", "here").
function P.Offset(point)
    local map = _G.C_Map
    if not (F.Has(map, "GetBestMapForUnit") and F.Has(map, "GetPlayerMapPosition") and F.Has(map, "GetWorldPosFromMapPos")
        and F.Has(map, "GetMapPosFromWorldPos") and F.Has(map, "GetMapWorldSize") and type(_G.CreateVector2D) == "function") then
        return nil, "api"
    end
    local id = Try(map.GetBestMapForUnit, "player")
    local mine = F.Integer(id, 1, 2147483647) and Try(map.GetPlayerMapPosition, id, "player") or nil
    if not (F.Table(mine) and F.Has(mine, "GetXY")) then return nil, "here" end
    local info = mapInfo[id]
    if not info then
        local myContinent = Try(map.GetWorldPosFromMapPos, id, mine)
        local width, height = Try(map.GetMapWorldSize, id)
        if myContinent ~= nil and F.Number(width) and F.Number(height) and width > 0 and height > 0 then
            info = { continent = myContinent, width = width, height = height }
            mapInfo[id] = info
        end
    end
    local at = targetAt[point]
    if not (at and at.id == id and at.map == point.map and at.x == point.x and at.y == point.y) then
        local continent, world = Try(map.GetWorldPosFromMapPos, point.map, _G.CreateVector2D(point.x / 100, point.y / 100))
        if not (F.Table(world) and continent ~= nil) then return nil, "api" end
        at = { id = id, map = point.map, x = point.x, y = point.y, continent = continent }
        if info and info.continent == continent then
            local _, there = Try(map.GetMapPosFromWorldPos, continent, world, id)
            if F.Table(there) and F.Has(there, "GetXY") then at.tx, at.ty = there:GetXY() end
        end
        if at.tx ~= nil or (info and info.continent ~= continent) then targetAt[point] = at end   -- (a look that could not finish is made again)
    end
    if not info then return nil, "api" end
    if info.continent ~= at.continent then return nil, "continent" end
    local mx, my = mine:GetXY()
    if not (F.Number(mx) and F.Number(my) and F.Number(at.tx) and F.Number(at.ty)) then return nil, "api" end
    return (at.tx - mx) * info.width, (at.ty - my) * info.height
end

local function UpdateNow()
    if not (frame and target) then return end
    if held then return end   -- on a flight: the route waits (P.Hold)
    frame.icon:Hide()
    if target.text then   -- a step with no place to walk to (the Hearthstone, a teleport): the arrow is not drawn, its icon is, and the text is said
        frame.arrow:Hide()
        if target.icon then
            frame.icon:SetTexture(target.icon)
            frame.icon:Show()
        end
        frame.distance:SetText(target.text)
        frame.distance:SetTextColor(W.GOLD[1], W.GOLD[2], W.GOLD[3])
        return
    end
    local east, south = P.Offset(target)
    local facing = type(_G.GetPlayerFacing) == "function" and Try(_G.GetPlayerFacing) or nil
    if not east then
        frame.arrow:Hide()
        local why = south
        frame.distance:SetText(why == "continent" and ("On another continent: " .. (target.zone or "?"))
            or why == "here" and "Direction not available here" or "Direction not available")
        frame.distance:SetTextColor(S.REDRGB[1], S.REDRGB[2], S.REDRGB[3])
        return
    end
    local distance = math.sqrt(east * east + south * south)
    local color = P.Color(distance)
    frame.distance:SetTextColor(color[1], color[2], color[3])
    if distance <= ARRIVED then
        frame.arrow:Hide()
        frame.distance:SetText(target.wait or "You have arrived")
        frame.distance:SetTextColor(W.GOLD[1], W.GOLD[2], W.GOLD[3])
        return
    end
    if not F.Number(facing) then   -- the yards are known, the way the player faces is not: say so instead of a bare number
        frame.distance:SetText(string.format("%d yards (no direction)", math.floor(distance + 0.5)))
        frame.arrow:Hide()
        return
    end
    frame.distance:SetText(string.format("%d yards", math.floor(distance + 0.5)))
    frame.arrow:SetRotation((P.Solve(east, south, facing)))
    frame.arrow:SetVertexColor(color[1], color[2], color[3])
    frame.arrow:Show()
end

-- Never throws from the OnUpdate: a map call that refuses or returns something odd is said once, and the next look tries again.
local warned = false
local function Update()
    local ok, why = pcall(UpdateNow)
    if not ok and not warned then
        warned = true
        F.Print("pointer: could not update the arrow (" .. tostring(why) .. ").")
    end
end

---------------------------------------------------------------------------
-- The buttons under the arrow
---------------------------------------------------------------------------

-- A secure button that uses a writ: using an item is a protected action that only the player's own click may run. Its item is set by FillAccept,
-- out of combat only (a secure frame cannot be changed in combat); the quest dialog the click opens is accepted by RouteUI.OnQuestDetail.
-- The button is NOT a child of the window it sits on (`host`), and not anchored to it either: a protected frame in a window's tree, or with the window in
-- its anchor graph, would tie the window's showing, hiding, moving and resizing in combat to a protected frame (review 2026-12-05, discussion with the
-- reviewer 2026-12-05). It is its own frame, anchored to UIParent only: `P.Slot` says where it goes inside the host (dx, dy from the host's top left),
-- `P.Sync` puts it there and shows it with the host. Both work out of combat only; in combat the button stays as it was (frozen, not dimmed: whether a
-- protected frame's alpha or mouse can be changed in combat is not known), and its tooltip says so. Its only action is "use this writ's document", so
-- a stale click does no harm. Call this out of combat.
P.secures = {}
function P.MakeAccept(host, name, width)
    local use = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
    use.host = host
    P.secures[#P.secures + 1] = use
    use:SetFrameStrata(host:GetFrameStrata())
    use:SetSize(width, 22)
    use:RegisterForClicks("AnyUp", "AnyDown")   -- (the game acts on the press or the release, by the player's key-down setting)
    W.Skin(use, "Accept")   -- the same flat look and hover / press feel as every button
    use.accent = W.GOLD
    use:HookScript("OnEnter", function(self)
        if self.tip then W.ShowTip(self, self.tip); return end
        if type(GameTooltip) == "table" then
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            S.Title(GameTooltip, self.writ and self.writ.hearth and (self.writ.hearth.teleport and "Teleport" or "Go home") or "Accept writ")
            if self.writ and self.writ.hearth then
                GameTooltip:AddLine(self.writ.hearth.name, 1, 1, 1)
                if F.Number(self.writ.hearth.left) and self.writ.hearth.left > 0 then
                    GameTooltip:AddLine("Ready in " .. F.Hearth.Clock(self.writ.hearth.left), 0.6, 0.6, 0.6)
                end
                S.Hint(GameTooltip, "Click: Use it")
            elseif self.writ then
                local main = F.Calc.Main(self.writ)
                GameTooltip:AddLine(F.ItemName(main.id, main.name), 1, 1, 1)
                S.Hint(GameTooltip, "Click: Use the writ and accept its quest")
            else
                GameTooltip:AddLine("None to accept here", 0.6, 0.6, 0.6)
            end
            if InCombat() and (use.stale or use.pending) then GameTooltip:AddLine("Changes wait until combat ends", 0.6, 0.6, 0.6) end
            GameTooltip:Show()
        end
    end)
    use:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    use:Hide()
    host:HookScript("OnShow", function() P.Sync(use) end)
    host:HookScript("OnHide", function() use.paused = false; P.Sync(use) end)   -- (a drag cut short by the hiding never says it stopped)
    return use
end

-- Where the button goes: the host's top left plus (dx, dy), in UIParent's terms, the button's scale made the host's so that the offsets need no
-- other conversion (an offset is in the units of the frame it moves). Out of combat only. Sets use.placed to false when the host's place or the scales
-- cannot be read, and the button then stays hidden (the geometry report says so).
local function Readable(value) return F.Number(value) and value > -100000 and value < 100000 end

local function PutButton(use)
    local host, slot = use.host, use.slot
    if not (host and slot and type(host.GetLeft) == "function") then use.placed = false; return end
    local left, top = host:GetLeft(), host:GetTop()
    local hostScale = type(host.GetEffectiveScale) == "function" and host:GetEffectiveScale() or nil
    local uiScale = type(UIParent.GetEffectiveScale) == "function" and UIParent:GetEffectiveScale() or nil
    if not (Readable(left) and Readable(top) and F.Number(hostScale) and F.Number(uiScale) and hostScale > 0 and uiScale > 0) then
        use.placed = false
        return
    end
    use:ClearAllPoints()
    use:SetScale(hostScale / uiScale)
    use:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left + slot.dx, top + slot.dy)
    use.placed = true
end

-- The button follows its host: placed and shown when the host is up and it has something to show (a writ, or `keep`: the small one under the arrow
-- stays up, grey), hidden when not. Out of combat only: in combat it waits (what was asked is kept in `pending`, PLAYER_REGEN_ENABLED syncs them all).
function P.Sync(use)
    if InCombat() then
        use.stale = true
        return
    end
    if use.pending then   -- asked for in combat: done now (FillAccept ends with a Sync)
        local pending = use.pending
        use.pending = nil
        P.FillAccept(use, pending.writ, pending.short, pending.count)
        return
    end
    use.stale = false
    local up = use.host ~= nil and use.host:IsShown() == true and use.paused ~= true
    if up then
        use:SetFrameLevel(use.host:GetFrameLevel() + 10)
        PutButton(use)
    end
    use:SetShown(up and use.placed ~= false and (use.writ ~= nil or use.keep == true))
end

-- Says where in the host the button goes (dx right, dy up: negative is down) and puts it there. Out of combat only; in combat the slot is kept.
function P.Slot(use, dx, dy)
    use.slot = { dx = dx, dy = dy }
    P.Sync(use)
end

-- A drag of the host: the button is taken away while it lasts (out of combat) and put back at its end; in combat it is marked and catches up after.
function P.Pause(use)
    if not use then return end
    if InCombat() then use.stale = true; return end   -- (no drag starts in combat; a pause there would have nothing to end it)
    use.paused = true
    P.Sync(use)
end

function P.Resume(use)
    if not use then return end
    use.paused = false
    P.Sync(use)
end

function P.SyncAll()
    for _, use in ipairs(P.secures) do P.Sync(use) end   -- (a drag in progress keeps its pause: only Resume or the host's hiding ends it)
end

-- Gives the button its writ (nil hides it, or with `short` leaves it up and grey, so a place for it stays). Out of combat only: returns false when it could not.
-- `short`: the label is just "Accept" (the writ is in the tooltip), for the small button under the arrow.
function P.FillAccept(use, writ, short, count)
    if InCombat() then
        use.pending = { writ = writ, short = short == true, count = count }   -- the last thing asked for is done when combat ends (Sync)
        P.Sync(use)
        return false
    end
    use.pending = nil
    use.keep = short == true
    use:SetAttribute("macrotext", nil)
    if not writ then
        use.writ = nil
        use:SetAttribute("type", nil)
        use:SetAttribute("item", nil)
        use:SetAttribute("spell", nil)
        if short then
            use.label:SetText(use.idleLabel or "Accept")
            use.idle = true   -- nothing to use: the greyed look of an idle button
            use.edge = nil
            W.Paint(use)
        end
        P.Sync(use)
        return true
    end
    use.writ = writ
    if writ.fill then
        use:SetAttribute("type", "macro")
        use:SetAttribute("item", nil)
        use:SetAttribute("spell", nil)
        use:SetAttribute("macrotext", writ.fill)
        use.label:SetText("Fill crate")
        use.idle, use.accent, use.edge = false, S.GREENRGB, S.GREENRGB
        W.Paint(use)
        P.Sync(use)
        return true
    end
    if writ.hearth then   -- the way home: the Hearthstone (an item) or Astral Recall (a spell); the same secure button, set out of combat
        local home = writ.hearth
        use:SetAttribute("type", home.kind == "spell" and "spell" or "item")
        use:SetAttribute("item", home.kind == "item" and ("item:" .. home.id) or nil)
        use:SetAttribute("spell", home.kind == "spell" and home.name or nil)
        use.label:SetText(short and (home.teleport and "Teleport" or "Go home") or ("Use " .. home.name))
        use.idle = false
        use.accent = S.GREENRGB
        use.edge = S.GREENRGB
        W.Paint(use)
        P.Sync(use)
        return true
    end
    use:SetAttribute("type", "item")
    use:SetAttribute("item", "item:" .. writ.doc)
    use:SetAttribute("spell", nil)
    local main = F.Calc.Main(writ)
    -- (the small button under the arrow counts the writs of the stop still to accept: "Accept (3)", then grey when none is left)
    use.label:SetText(short and (F.Integer(count, 1, 99) and ("Accept (" .. count .. ")") or "Accept") or ("Accept: " .. F.ItemName(main.id, main.name)))
    use.idle = false
    use.accent = S.GREENRGB   -- a writ to accept: green text and border (grey when idle, below)
    use.edge = S.GREENRGB
    W.Paint(use)
    P.Sync(use)
    return true
end

local AuditSoon   -- (defined below, after Layout)

-- Puts the buttons in their places: Fly first (only when a flight is on offer), then the row of Accept and Route. Out of combat only.
local function Layout()
    if not frame then return end
    if InCombat() then return end
    -- (anchored to the frame itself, not to the yards text: a fixed place whatever the text does)
    local row = ROW_Y + (frame.fly:IsShown() and 28 or 0)
    frame.fly:ClearAllPoints()
    frame.fly:SetPoint("TOP", frame, "TOP", 0, -ROW_Y)
    P.Slot(frame.accept, 10, -row)
    frame.route:ClearAllPoints()
    frame.route:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(10 + STOP_SIZE + 4), -row)
    frame.stop:ClearAllPoints()
    frame.stop:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -row)
    if frame:IsShown() then AuditSoon() end
end

-- One look, a second after the first completed layout while the arrow is up: do the buttons that should be there have a place inside the arrow and the
-- screen? Reports what is unexpected (with the numbers), not that a button is "invisible": a readable rectangle does not prove its pixels are exposed.
-- /dcw pointer says more. Not repeated (the layout runs on every refresh).
local audited = false
local function Audit()
    if not (frame and frame:IsShown()) or InCombat() or frame.accept.paused then audited = false; return end   -- not the moment (a drag, combat): the next layout asks again
    -- every rectangle in screen units (a place and a size are in the units of their frame's scale)
    local function Rect(f)
        local scale = type(f.GetEffectiveScale) == "function" and f:GetEffectiveScale() or nil
        if not (F.Number(scale) and scale > 0) then return nil end
        local l, b, w, h = f:GetLeft(), f:GetBottom(), f:GetWidth(), f:GetHeight()
        if not (Readable(l) and Readable(b) and F.Number(w) and F.Number(h)) then return nil end
        return l * scale, b * scale, w * scale, h * scale
    end
    local left, bottom, width, height = Rect(frame)
    local _, _, screenW, screenH = Rect(UIParent)
    if not left then
        F.Print("pointer: unexpected geometry: the arrow's own place cannot be read.")
        return
    end
    local bad = {}
    for _, entry in ipairs({ { "Accept", frame.accept }, { "Route", frame.route }, { "Fly", frame.fly } }) do
        local button = entry[2]
        if entry[1] ~= "Fly" or frame.flyName then
            local bl, bb, bw, bh = Rect(button)
            if not button:IsVisible() then
                bad[#bad + 1] = entry[1] .. " is not visible"
            elseif not bl then
                bad[#bad + 1] = entry[1] .. " has no readable place"
            elseif bl < left - 1 or bl + bw > left + width + 1 or bb < bottom - 1 or bb + bh > bottom + height + 1 then
                bad[#bad + 1] = string.format("%s lies outside the arrow (%d,%d %dx%d, the arrow %d,%d %dx%d)", entry[1], bl, bb, bw, bh, left, bottom, width, height)
            elseif screenW and (bl < 0 or bb < 0 or bl + bw > screenW or bb + bh > screenH) then
                bad[#bad + 1] = entry[1] .. " lies off the screen"
            end
        end
    end
    if #bad > 0 then F.Print("pointer: unexpected geometry: " .. table.concat(bad, "; ") .. " (/dcw pointer has the numbers).") end
end

function AuditSoon()
    if audited or type(_G.C_Timer) ~= "table" or type(_G.C_Timer.After) ~= "function" then return end
    audited = true
    _G.C_Timer.After(1, Audit)
end

function P.SetAccept(writ, count)
    if not frame then return end
    P.FillAccept(frame.accept, writ, true, count)
    Layout()
end

-- The Fly button for the flight to the node of that name (nil hides it): shown only while the flight map lists the node as reachable.
function P.SetFly(name, seconds)
    if not frame then return end
    local index = name and F.Taxi.IsOpen() and F.Taxi.IndexOf(name) or nil
    frame.flyName = index and name or nil
    frame.fly:SetShown(index ~= nil)
    -- the time of the flight when it is known (the table or the player's own flights): "Fly to Menethil Harbor, Wetlands (1:29)"
    if index then
        W.SetText(frame.fly.label, "Fly to " .. name .. (F.Number(seconds) and (" (" .. F.Taxi.Clock(seconds) .. ")") or ""), S.GREENRGB)
        -- as wide as its text, never narrower than the Accept, Route and X row; it grows to both sides of the arrow (the frame and the row stay)
        local wide = F.Has(frame.fly.label, "GetStringWidth") and frame.fly.label:GetStringWidth() or 0
        frame.fly:SetWidth(math.min(FLY_MAX, math.max(WIDTH - 20, F.Number(wide) and (wide + FLY_PAD) or 0)))
    end
    Layout()
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------

function P.Place()
    frame:ClearAllPoints()
    local db = F.db
    if db and F.Number(db.pointerLeft) and F.Number(db.pointerTop) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.pointerLeft, db.pointerTop)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    end
end

local function Build()
    frame = CreateFrame("Frame", "DeffarCraftsmansWritPointer", UIParent)
    frame:SetSize(WIDTH, ROW_Y + 28 + 28 + 6)
    frame:SetFrameStrata("FULLSCREEN")   -- over the Route window (DIALOG), under the tooltips
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(false)   -- only while Shift is held (below): it never blocks the world
    frame:RegisterForDrag("LeftButton")
    frame:Hide()
    P.Place()
    frame.arrow = frame:CreateTexture(nil, "ARTWORK")
    frame.arrow:SetSize(ARROW_SIZE, ARROW_SIZE)
    frame.arrow:SetPoint("TOP", frame, "TOP", 0, -22)
    frame.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
    frame.arrow:SetDesaturated(true)   -- grey, so the colour tint shows true
    frame.icon = frame:CreateTexture(nil, "ARTWORK")   -- where the arrow is, for a step that is cast: the spell's or the Hearthstone's picture
    frame.icon:SetSize(ARROW_SIZE, ARROW_SIZE)
    frame.icon:SetPoint("CENTER", frame.arrow, "CENTER", 0, 0)
    frame.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    frame.icon:Hide()
    frame.name = W.Text(frame, "GameFontNormalLarge", W.TEXT, "CENTER")
    frame.name:SetPoint("BOTTOM", frame.arrow, "TOP", 0, 4)
    frame.distance = W.Text(frame, "GameFontHighlightLarge", W.TEXT, "CENTER")
    frame.distance:SetPoint("TOP", frame.arrow, "BOTTOM", 0, -4)
    local half = (WIDTH - 20 - 8 - STOP_SIZE) / 2   -- the row under the arrow: Accept at the left, Route, then the X that ends the route (not in a corner: a long NPC name would run under it)
    frame.accept = P.MakeAccept(frame, "DeffarCraftsmansWritPointerAccept", half)
    P.FillAccept(frame.accept, nil, true)
    local route = W.MakeButton(frame, F.Style.ROUTE_LABEL, half, 22)
    route:SetScript("OnClick", function() F.RouteUI.Toggle() end)
    route:HookScript("OnEnter", function(self)
        if type(GameTooltip) == "table" then
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            S.Title(GameTooltip, "Route")
            S.Hint(GameTooltip, "Click: Open or close the route")
            GameTooltip:Show()
        end
    end)
    route:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    frame.route = route
    -- the X right of the Route button: ends the route and takes the arrow away (not a secure button: it works in combat too)
    local stop = W.MakeButton(frame, "X", STOP_SIZE, 22)
    stop:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -ROW_Y)
    stop.accent, stop.edge = S.REDRGB, S.REDRGB   -- red text and a red border: it ends the route (the Stop button's red)
    stop.label:ClearAllPoints()
    stop.label:SetPoint("CENTER", stop, "CENTER", 1, 0)   -- (the capital X sits a pixel left of the middle of a square box in this font)
    W.Paint(stop)
    stop:SetScript("OnClick", function() F.RouteUI.Stop() end)
    stop:HookScript("OnEnter", function(self)
        if type(GameTooltip) == "table" then
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            S.Title(GameTooltip, "Stop")
            S.Hint(GameTooltip, "Click: End the route")
            GameTooltip:Show()
        end
    end)
    stop:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    frame.stop = stop
    for _, button in ipairs({ frame.accept, route, stop }) do   -- over the frame's own regions, whatever order they were made in
        button:SetFrameLevel(frame:GetFrameLevel() + 5)
    end
    local fly = W.MakeButton(frame, "Fly", WIDTH - 20, 22)
    fly.accent = S.GREENRGB   -- a flight to take: green text and border, as the Accept button's
    fly.edge = S.GREENRGB
    W.Paint(fly)
    fly:SetScript("OnClick", function()
        local name = frame.flyName
        if not name or held then return end
        local ok, why = F.Taxi.Take(name)
        if not ok then F.Print("could not take the flight to " .. name .. ": " .. tostring(why)) end
    end)
    fly:HookScript("OnEnter", function(self)
        if type(GameTooltip) == "table" then
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            S.Title(GameTooltip, "Fly")
            S.Hint(GameTooltip, "Click: Take this flight")
            GameTooltip:Show()
        end
    end)
    fly:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    fly:Hide()
    frame.fly = fly
    -- moving: hold Shift, then drag (as the Profession Planner's arrow); the place is saved
    -- (not in combat: the secure Accept button cannot follow the arrow then)
    frame:SetScript("OnDragStart", function(self)
        if InCombat() then return end
        if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() then
            P.Pause(frame.accept)
            self:StartMoving()
        end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local left, top = self:GetLeft(), self:GetTop()
        if F.db and F.Number(left) and F.Number(top) then F.db.pointerLeft, F.db.pointerTop = left, top end
        P.Place()
        P.Resume(frame.accept)
    end)
    frame:SetScript("OnEnter", function(self)
        if type(GameTooltip) == "table" then
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            S.Title(GameTooltip, "Arrow")
            S.Hint(GameTooltip, "Drag: Move")
            GameTooltip:Show()
        end
    end)
    frame:SetScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("MODIFIER_STATE_CHANGED")
    watch:SetScript("OnEvent", function()
        if frame:IsShown() and type(_G.IsShiftKeyDown) == "function" then
            frame:EnableMouse(_G.IsShiftKeyDown() and not (type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown()))
        end
    end)
    local since = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < INTERVAL then return end
        since = 0
        Update()
    end)
end

-- Points the arrow at { map, x, y (percent), name, zone, same }; nil takes it away.
function P.Set(point)
    if not point then P.Clear(); return end
    if not frame then
        if InCombat() then target, pendingBuild = point, true; return end   -- the secure Accept button is made out of combat
        Build()
    end
    target = point
    frame.name:SetText(P.NameText(point))
    frame:Show()
    Layout()   -- (the buttons' places, also when no writ or flight is told yet)
    Update()
end

-- The route is paused (the player is on a flight path): the arrow is not drawn and says so; false hands it back to its target.
-- `text` (optional) is what the arrow says while held: the time left of the flight, said again every second.
function P.Hold(on, text)
    on = on == true
    if held == on then
        if on and frame and text and frame.heldText ~= text then
            frame.heldText = text
            frame.distance:SetText(text)
        end
        return
    end
    held = on
    if not frame then return end
    if on then
        P.SetFly(nil)   -- (the Fly button goes: the flight it took is under way)
        frame.arrow:Hide()
        frame.icon:Hide()
        frame.heldText = text or "On a flight: route paused"
        frame.distance:SetText(frame.heldText)
        frame.distance:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])
    else
        frame.heldText = nil
        Update()
    end
end

function P.IsHeld() return held end

function P.Clear()
    held = false
    target = nil
    if frame then
        frame:Hide()
        P.SetFly(nil)
        P.SetAccept(nil)
    end
end

-- Now, and once more a moment later: a frame that was just shown, resized or clamped may not have its final place until the next frame.
local soon = false
function P.SyncSoon()
    P.SyncAll()
    if soon or type(_G.C_Timer) ~= "table" or type(_G.C_Timer.After) ~= "function" then return end
    soon = true
    _G.C_Timer.After(0.2, function() soon = false; P.SyncAll() end)
end

-- What the client says about the arrow and its buttons (/dcw pointer): for a button that does not show.
function P.Dump()
    if not frame then F.Print("pointer: no arrow yet (Start a route first)."); return end
    local function Say(text) print("  " .. text) end
    F.Print(string.format("pointer: frame shown=%s visible=%s strata=%s level=%s size=%sx%s alpha=%s",
        tostring(frame:IsShown()), tostring(frame:IsVisible()), tostring(frame:GetFrameStrata()), tostring(frame:GetFrameLevel()),
        tostring(frame:GetWidth()), tostring(frame:GetHeight()), tostring(frame:GetEffectiveAlpha())))
    for _, entry in ipairs({ { "accept", frame.accept }, { "route", frame.route }, { "fly", frame.fly } }) do
        local button = entry[2]
        local point, _, relative, x, y = button:GetPoint(1)
        local parent = button:GetParent()
        Say(string.format("%s: shown=%s visible=%s alpha=%s strata=%s level=%s parent=%s size=%sx%s scale=%s point=%s %s %s,%s label=%q",
            entry[1], tostring(button:IsShown()), tostring(button:IsVisible()), tostring(button.GetEffectiveAlpha and button:GetEffectiveAlpha()),
            tostring(button:GetFrameStrata()), tostring(button:GetFrameLevel()), tostring(parent and parent.GetName and parent:GetName() or parent),
            tostring(button:GetWidth()), tostring(button:GetHeight()), tostring(button:GetScale()), tostring(point), tostring(relative and relative.GetName and relative:GetName() or relative),
            tostring(x), tostring(y), tostring(button.label and button.label:GetText())))
        Say(string.format("   rect left=%s bottom=%s width=%s height=%s", tostring(button:GetLeft()), tostring(button:GetBottom()), tostring(button:GetWidth()), tostring(button:GetHeight())))
    end
    Say(string.format("accept: placed=%s stale=%s paused=%s pending=%s", tostring(frame.accept.placed), tostring(frame.accept.stale), tostring(frame.accept.paused),
        tostring(frame.accept.pending ~= nil)))
    Say(string.format("arrow rect left=%s bottom=%s width=%s height=%s", tostring(frame:GetLeft()), tostring(frame:GetBottom()), tostring(frame:GetWidth()), tostring(frame:GetHeight())))
    Say("in combat: " .. tostring(type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown()))
end

-- Out of combat again: the secure buttons catch up with their windows, and an arrow asked for in combat is built.
local regen = CreateFrame("Frame")
regen:RegisterEvent("PLAYER_REGEN_ENABLED")
regen:RegisterEvent("UI_SCALE_CHANGED")      -- the buttons are placed in UIParent's terms: placed again when the scale or the screen changes
regen:RegisterEvent("DISPLAY_SIZE_CHANGED")
regen:SetScript("OnEvent", function()
    if InCombat() then P.SyncAll(); return end   -- (a scale change in combat: marked, done after)
    if pendingBuild and target then
        pendingBuild = false
        P.Set(target)
    end
    if F.CrateFill then F.CrateFill.Refresh() end
    P.SyncAll()
    -- the window may have changed in combat (a Stop, a writ accepted): its secure button is placed and filled again from the current plan
    if F.RouteUI and type(F.RouteUI.RefreshSoon) == "function" then F.RouteUI.RefreshSoon() end
end)

function P.Target() return target end
function P.Frame() return frame end
