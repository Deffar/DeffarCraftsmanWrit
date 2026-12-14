-- Deffar Craftsman's Writ: the Route window, opened by the Route button of the In bags tab. Like the Luck window it takes the main window's
-- place (that window hides) and the return arrow at its top left goes back. It lists the stops for the writs that are ready (writ and goods
-- carried), nearest next, one continent at a time (Core\Route.lua): the step number, the hand-in, and the reputation in a column at the right.
-- With the writs waiting in the mailbox (the saved mailbox, Core\Mail.lua) the route is zone by zone and a "Mailbox" step is put before the zone
-- whose writs are in the mail (Route.Trips); the steps are shown 12 to a page (mouse wheel or the pager). It shows the planned route first and does nothing else; Start locks that route and begins: the current stop (the first one not finished) is
-- pinned on the map, pointed at by the arrow (Core\Pointer.lua) and offered through the Accept button (a click uses its writ, the quest dialog is
-- accepted for the player). On a long way the arrow first goes to the flight master nearest the player and the stop is reached by a flight the
-- Fly button takes (Core\Taxi.lua, Route.Flight). A stop whose writs were all handed in stays in the list, with a dashed line through its text, and
-- the next one becomes the current stop. A started route goes on when this window is closed: the pin and the arrow follow the hand-ins; it ends
-- on Stop or after its last step. Under the steps a summary of the run: reputation, what was spent, what the Coin Pouches gave back. A click on a
-- line pins that stop. The order is a good one, not a proven fastest (FOR-0229).
local _, F = ...
local U = {}
F.RouteUI = U
local W = F.UI.W
local S = F.Style

local SIDE, GOLD, TEXT, GREY = W.SIDE, W.GOLD, W.TEXT, W.GREY
local GREEN = S.GREENRGB
local WIDTH = 380   -- narrower than the other windows: a step line is a zone, an NPC and a figure
local LINE_H = 16
local CROSSED = 15                                -- yards: within this of a zone exit that is walked, the player counts as across it
local LATCHED = 300                               -- yards: an exit once reached stays behind the player this far, until the next zone is entered
local PAGE_STEPS, PAGE_EXTRA = 12, 3                 -- the steps on a page, and the lines kept for a crossing or two on top (the window keeps its height)
-- the step columns: the number, the zone, the NPC, the coordinates and the reputation (the NPC takes what is left)
local NUM_W, ZONE_W, COORD_W, REP_W, GAP = 18, 100, 50, 38, 5
local NPC_W
local BOX_W, BOX_PAD, BOX_LABEL_W = 250, 8, 150   -- the summary box: its own width, whatever the window's
local BOX_ROWS = 8                                  -- the title and seven figures
local DASH, DASH_GAP = 5, 3
local TOP = 34
local FULL = WIDTH - 2 * SIDE
NPC_W = FULL - NUM_W - ZONE_W - COORD_W - REP_W - 4 * GAP
local ZONE_X = NUM_W + GAP
local NPC_X = ZONE_X + ZONE_W + GAP
local COORD_X = NPC_X + NPC_W + GAP

local frame, lines = nil, {}
-- A line of chat about the route (the Settings switch "Route messages" turns them off); a refusal or a fault is said with F.Print whatever the switch says.
local function Chat(text)
    if F.db and F.db.routeMessages == false then return end
    F.Print(text)
end
local state = { pinned = nil, openMap = false, started = false, route = nil, current = nil, base = nil, leg = nil, page = 1 }
U.state, U.lines = state, lines

-- The started route is kept with the character (chars[character].route: the writs of each step in order, the Luck totals at Start and whether it is
-- finished) so it survives a /reload and a relog; Stop removes it. Written to disk by the game at a reload or logout.
local function Save()
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    if not char then return end
    if not (state.started == true and state.route) then char.route = nil; return end
    local quests = {}
    for index, step in ipairs(state.route.steps) do
        local list = {}
        local stop = step.stop
        if stop.mailbox then   -- (a mailbox step: where it is and the writs it takes)
            list.mailbox = { map = stop.map, x = stop.x, y = stop.y, zone = stop.zone, continent = stop.continent }
            list.fetch = {}
            for _, writ in ipairs(stop.fetch or {}) do list.fetch[#list.fetch + 1] = writ.quest end
        end
        if stop.hearth then   -- (a Hearthstone step: where it lands and what is used)
            list.hearth = { map = stop.map, x = stop.x, y = stop.y, zone = stop.zone, continent = stop.continent, town = stop.town, source = stop.source,
                sourceId = stop.sourceId, sourceName = stop.sourceName, done = stop.homeDone == true, low = stop.homeLow, teleport = stop.teleport == true, rune = stop.rune == true }
        end
        if stop.vendor then   -- (a step that buys the runes of a teleport: where, and how many the bags are to hold after it)
            list.vendor = { map = stop.map, x = stop.x, y = stop.y, zone = stop.zone, town = stop.town, continent = stop.continent,
                id = stop.buy.id, name = stop.buy.name, qty = stop.buy.qty, total = stop.buy.total, bought = stop.bought == true }
        end
        for _, writ in ipairs(stop.writs) do list[#list + 1] = writ.quest end
        quests[index] = list
    end
    local base = {}
    for _, key in ipairs({ "n", "s", "g", "o" }) do base[key] = F.Number(state.base and state.base[key]) and state.base[key] or 0 end
    char.route = { quests = quests, base = base, finished = state.finished == true, unknown = state.route.unknown or 0, world = state.route.world == true,
        startedAt = state.startedAt, finishedAt = state.finishedAt }
end

local TIP_BACK = { "Craftsman's Writ", { hint = "Click: Back" } }

local function PinStop(point, quiet)
    local at = point.pin or point   -- (a flight master: its town's map, not the continent's flight map the arrow reads)
    local spot = { map = at.map, x = at.x, y = at.y }
    if F.Waypoint.Pinned(spot) then return true end
    local result = F.Waypoint.Toggle(spot, quiet)
    return result ~= nil   -- (nil: the client refused or lacks the call)
end

local function Line(index)
    local line = lines[index]
    if line then return line end
    line = CreateFrame("Button", nil, frame)
    line:SetHeight(LINE_H)
    line:SetWidth(FULL)
    line.num = W.Text(line, nil, TEXT)
    line.num:SetPoint("LEFT", line, "LEFT", 0, 0)
    line.num:SetWidth(NUM_W)
    line.text = W.Text(line, nil, TEXT)   -- a line of words over the whole width (the heading, a note)
    if F.Has(line.text, "SetWordWrap") then line.text:SetWordWrap(false) end
    line.zone, line.npc, line.coord = W.Text(line, nil, TEXT), W.Text(line, nil, TEXT), W.Text(line, nil, GREY)
    for _, column in ipairs({ { line.zone, ZONE_X, ZONE_W }, { line.npc, NPC_X, NPC_W }, { line.coord, COORD_X, COORD_W } }) do
        column[1]:SetPoint("LEFT", line, "LEFT", column[2], 0)
        column[1]:SetWidth(column[3])
        if F.Has(column[1], "SetWordWrap") then column[1]:SetWordWrap(false) end
    end
    line.rep = W.Text(line, nil, GREEN, "RIGHT")
    line.rep:SetPoint("RIGHT", line, "RIGHT", 0, 0)
    line.dashes = {}
    line:SetScript("OnClick", function(self) if self.stop then PinStop(self.stop, false) end end)
    line:SetScript("OnEnter", function(self)
        if self.stop and type(GameTooltip) == "table" then
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            S.Title(GameTooltip, (self.stop.npc or "Hand-in") .. ", " .. (self.stop.zone or "?"))
            for _, writ in ipairs(self.stop.writs) do
                local main = F.Calc.Main(writ)
                GameTooltip:AddLine(F.ItemName(main.id, main.name), 1, 1, 1)
            end
            S.Hint(GameTooltip, "Click: Pin this stop")
            GameTooltip:Show()
        end
    end)
    line:SetScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    lines[index] = line
    return line
end

-- A dashed line through the text of a line (a finished step): small dashes over each column's text (the zone, the NPC, the coordinates), made once
-- and reused. `on` false hides them. `columns` is a list of { fontstring, widest }.
local function Strike(line, on, columns)
    local used = 0
    if on then
        for _, column in ipairs(columns) do
            local width = column[1]:GetStringWidth()
            -- the middle of the letters sits a little below the middle of the text's box (the box holds room for the tails of g and y under the line)
            local height = F.Has(column[1], "GetStringHeight") and column[1]:GetStringHeight() or nil
            local drop = F.Number(height) and math.floor(height * 0.2 + 0.5) or 2
            if F.Number(width) and width > 0 then
                for step = 1, math.ceil(math.min(width, column[2]) / (DASH + DASH_GAP)) do
                    used = used + 1
                    local dash = line.dashes[used]
                    if not dash then
                        dash = line:CreateTexture(nil, "OVERLAY")
                        dash:SetSize(DASH, 1)
                        W.Color(dash, GREY)
                        line.dashes[used] = dash
                    end
                    dash:ClearAllPoints()
                    dash:SetPoint("LEFT", column[1], "LEFT", (step - 1) * (DASH + DASH_GAP), -drop)
                    dash:Show()
                end
            end
        end
    end
    for index = used + 1, #line.dashes do line.dashes[index]:Hide() end
end

U.Strike = Strike   -- (the mailbox list dashes a finished pick the same way, MailUI.lua)

-- The first writ of a stop that is carried but not accepted yet (the writ item starts the quest; the item stays in the bags, FOR-0231), or nil.
function U.NextToAccept(stop)
    for _, writ in ipairs(stop.writs) do
        -- (a writ handed in is not offered again: its document may still be carried when the player has two)
        if F.Reputation.OnQuest(writ.quest) ~= true and F.Reputation.Done(writ.quest) ~= true and F.Owned(writ.doc) > 0 then return writ end
    end
    return nil
end

-- How many writs of a stop are carried and not accepted yet (what the arrow's Accept button counts down).
function U.CountToAccept(stop)
    local n = 0
    for _, writ in ipairs(stop.writs) do
        if F.Reputation.OnQuest(writ.quest) ~= true and F.Reputation.Done(writ.quest) ~= true and F.Owned(writ.doc) > 0 then n = n + 1 end
    end
    return n
end

-- The window's Accept button: placed under the summary and given the writ out of combat only (Pointer.lua FillAccept; the arrow has one too).
local function InCombat() return type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true end

local function SetUse(writ, y)
    if not frame.use then   -- made when first needed, out of combat (a secure frame; Pointer.lua MakeAccept)
        if InCombat() then return end
        frame.use = F.Pointer.MakeAccept(frame, "DeffarCraftsmansWritUseButton", FULL)
    end
    local use = frame.use
    if not F.Pointer.FillAccept(use, writ) then return end
    if writ then F.Pointer.Slot(use, SIDE, -y) end   -- (where in the window; the button itself is anchored to the screen: Pointer.lua)
end

-- The writs the route takes from the mailbox at its (next) mailbox step (a set of quests), or nil when the route has none: the mail window then picks
-- those writs (MailUI.lua) instead of the richest ones. Before a route is started, the first mailbox step of the route as it would be made now.
function U.FetchSet()
    local step
    if state.started and state.route then
        if not (state.current and state.finished ~= true) then return nil end
        -- the current step if it is the mailbox, else the next mailbox step to come: the mail is taken for the route, whatever step the player is at
        for index = state.current, #state.route.steps do
            local candidate = state.route.steps[index]
            if candidate.stop.mailbox and #(candidate.stop.fetch or {}) > 0 then step = candidate; break end
        end
    else
        -- no route started: the writs of the first mailbox step of the route as it would be made now, so what is taken from the mailbox before a route is
        -- started is what the route asks for (and not every writ of a continent, which fills the bags the route's mailbox step needs)
        local ok, plan = pcall(U.CachedPlan)
        if not (ok and plan) then return nil end
        for _, candidate in ipairs(plan.steps) do
            if candidate.stop.mailbox and #(candidate.stop.fetch or {}) > 0 then step = candidate; break end
        end
    end
    if not step then return nil end
    local set = {}
    for _, writ in ipairs(step.stop.fetch or {}) do set[writ.quest] = true end
    return next(set) and set or nil
end

-- The pseudo writ the secure button takes for a Hearthstone step: { hearth = { kind, id, name, left } }.
function U.HomeWrit(stop)
    local left = stop.teleport and 0 or F.Hearth.LeftOf(stop.source)   -- (a teleport spell has no cooldown)
    if left == nil then return nil end
    return { hearth = { kind = stop.source, id = stop.sourceId, name = stop.sourceName or "Hearthstone", left = left, teleport = stop.teleport == true } }
end

-- Whether the quest is one of the locked route's writs and the route is not finished.
local function OnRoute(id)
    if state.started ~= true or state.finished == true or not state.route then return false end
    for _, step in ipairs(state.route.steps) do
        for _, writ in ipairs(step.stop.writs) do
            if writ.quest == id then return true end
        end
    end
    return false
end

-- The quest dialog of a writ of the started route is accepted (the Accept button's click opened it). Another quest, or a writ of a finished or other
-- route, is left alone.
function U.OnQuestDetail()
    if not state.started then return false end
    local id = type(_G.GetQuestID) == "function" and _G.GetQuestID() or nil
    if not F.Integer(id, 1, 2147483647) then return false end
    for _, writ in ipairs(OnRoute(id) and F.WRITS or {}) do
        if writ.quest == id then
            if type(_G.AcceptQuest) ~= "function" then
                F.Print("route: the client has no AcceptQuest, accept the writ's quest yourself.")
                return false
            end
            local ok, why = pcall(_G.AcceptQuest)
            if not ok then
                F.Print("route: could not accept the writ's quest (" .. tostring(why) .. "), accept it yourself.")
                return false
            end
            return true
        end
    end
    return false
end

-- What planning asks the game for over and over (the size of a map, the position of a point on the continent) and what it works out from it (the cost
-- of a leg between two points) is kept for two minutes: a plan asked the game thousands of times and froze it for seconds. A change of the functions
-- that answer (a test) or of the speed clears it.
local MEMO_SECONDS = 120
local memo = { sizes = {}, world = {}, travel = {} }
local function Memo()
    local now = type(_G.GetTime) == "function" and _G.GetTime() or 0
    if memo.worldFn ~= F.Route.WorldOf or memo.map ~= _G.C_Map or (memo.at and now - memo.at > MEMO_SECONDS) then
        memo = { sizes = {}, world = {}, travel = {}, worldFn = F.Route.WorldOf, map = _G.C_Map, at = now }
    end
    return memo
end

-- The yards across and down a map (nil when the client does not say).
local function MapSize(map)
    if not F.Has(_G.C_Map, "GetMapWorldSize") then return nil end
    local cache = Memo().sizes
    local known = cache[map]
    if known == nil then
        local ok, width, height = pcall(_G.C_Map.GetMapWorldSize, map)
        known = ok and F.Number(width) and F.Number(height) and { width, height } or false
        cache[map] = known
    end
    if known then return known[1], known[2] end
    return nil
end

-- The position of a point on the continent (Route.WorldOf), asked once for each point.
local function World(point)
    local cache = Memo().world
    local key = point.map .. ":" .. point.x .. ":" .. point.y
    local known = cache[key]
    if known == nil then known = F.Route.WorldOf(point) or false; cache[key] = known end
    return known or nil
end

-- The cost of getting from point a to point b ({ map, x, y }) in yards of walking, for ordering the stops: the cheaper of the way over the zone
-- exits and rides (Core\Zones.lua: a mountain between two zones is not crossed, the exits are walked to) and a flight when the flight nodes are
-- known (the Route window's own estimate, Route.FlightSeconds). nil when neither is known: the order then uses the straight distance.
-- The real way on foot from a point to a flight master and from a master to a point (over the zone exits, with the slow ways of Data\Passes.lua), for
-- choosing the nearest masters: `a` and `b` are { map, x, y }; a master's own place is `node.pin` when it has one (its town's map).
local function Walker(a, b)
    local env = { size = MapSize, world = World, side = F.UI.MySide() }
    return {
        toNode = function(node) return F.Zones.WalkYards(a, node.pin or node, env) end,
        fromNode = function(node) return F.Zones.WalkYards(node.pin or node, b, env) end,
    }
end
U.Walker = Walker

local function Travel(a, b, nodesOf, speed)
    local walk = F.Zones.Distance(a, b, { size = MapSize, world = World, side = F.UI.MySide() })
    local nodes = nodesOf(b.map)
    if nodes then
        -- the cost is in yards of walking: the seconds of a flight times the player's own speed (the mount, F.Route.Speed)
        local seconds = F.Route.FlightSeconds(a.world or World(a), b.world or World(b), nodes, speed, Walker(a, b))
        if seconds and (not walk or seconds * speed < walk) then return seconds * speed end
    end
    return walk
end

-- What the planner and the trip-home check are given: where the player is, the speed and the cost of a leg (`env.travel`, memoised).
local function Environment()
    local byContinent = {}
    local function NodesOf(map)   -- the usable flight nodes of the continent a map is on, asked once
        local continent = F.Taxi.ContinentOf(map)
        if not continent then return nil end
        if byContinent[continent] == nil then
            local usable, nodes = {}, F.Taxi.Nodes(continent)
            for _, node in ipairs(nodes or {}) do if node.known ~= false then usable[#usable + 1] = node end end
            byContinent[continent] = nodes and usable or false
        end
        return byContinent[continent] or nil
    end
    F.Route.NoteSpeed()
    local speed = F.Route.Speed()
    local env = { world = World, player = F.Route.PlayerPoint(), speed = speed }
    env.travel = function(a, b)
        local cache = Memo().travel
        local key = speed .. "|" .. a.map .. ":" .. a.x .. ":" .. a.y .. ">" .. b.map .. ":" .. b.x .. ":" .. b.y
        if cache[key] == nil then cache[key] = Travel(a, b, NodesOf, speed) or false end
        return cache[key] or nil
    end
    return env
end

-- What Route.Candidates is given: what the bags and the mailbox hold, which writs are ready, and whose writs these are.
local function Context(gain)
    local side = F.UI.MySide()
    return { bags = F.Owned, mail = F.Mail.Count, ready = F.UI.ReadySet(), gain = gain,
        done = function(quest) return F.Reputation.Done(quest) == true end,
        mine = function(writ) return writ.side == nil or writ.side == side end }
end

-- The writs the player carries the document of and cannot hand in for lack of goods, as Route.Candidates lists them: { { writ, items = { { id, qty } } } }.
-- Worked out again at each call (the bags change).
function U.Missing()
    return F.Route.Candidates(F.WRITS or {}, Context(F.Reputation.Gainer())).missing
end

function U.Plan()
    local gain = F.Reputation.Gainer()
    local env = Environment()
    -- the writs of the bags and of the mailbox together, zone by zone, a mailbox step before the zone whose writs wait in the mail
    local side = F.UI.MySide()
    local ctx = Context(gain)
    local boxes = {}
    for _, box in ipairs(F.MAILBOXES or {}) do
        if box.side == nil or side == nil or box.side == side then boxes[#boxes + 1] = box end
    end
    env.mailboxes, env.free = boxes, F.MailPlan.FreeSlots()
    if not (F.db and F.db.useTeleports == false) then env.teleport = F.Teleport.Env() end   -- (a teleport spell the character knows: Route.Teleports puts it in where it saves time)
    if not (F.db and F.db.useHearth == false) then env.hearth = F.Hearth.Env() end   -- (the way home: where the bind is and what the character can use; Route.Hearths puts it in where it saves time)
    local clock = type(_G.debugprofilestop) == "function" and _G.debugprofilestop or nil
    local began = clock and clock() or nil
    local cands = F.Route.Candidates(F.WRITS or {}, ctx)
    local plan = F.Route.Teleports(F.Route.Hearths(F.Route.Trips(cands, gain, env), env), env)
    plan.missing = cands.missing   -- (the writs left out for lack of goods: the Missing window lists them)
    -- a plan that takes long is said once in a while, so a slow character can be told from the figure
    local took = began and (clock() - began) / 1000 or nil
    local now = type(_G.GetTime) == "function" and _G.GetTime() or 0
    if took and took > 1 and now - (state.slowSaid or -60) >= 30 then
        state.slowSaid = now
        F.Print(string.format("route: planning took %.1f s (%d writs, %d steps).", took, #cands, #plan.steps))
    end
    return plan
end

-- What the planned route depends on, as text: the free bag slots, the side, the map the player is in, the writs ready in the bags, what the mailbox holds and
-- how many writs are handed in. The plan is kept while it is the same (a bag event or a hand-in changes it), so opening the window again, or pressing
-- Start, does not plan again.
local function StockKey()
    local ids, order, parts = {}, {}, {}
    for _, writ in ipairs(F.WRITS or {}) do
        ids[writ.doc] = true
        for _, good in ipairs(writ.goods) do ids[good.id] = true end
    end
    for id in pairs(ids) do order[#order + 1] = id end
    table.sort(order)
    for _, id in ipairs(order) do
        local count = F.OwnedKnown(id)
        parts[#parts + 1] = id .. ":" .. (count == nil and "?" or tostring(count)) .. ":" .. F.Mail.Count(id)
    end
    return table.concat(parts, ",")
end

local function Signature()
    local parts = { tostring(F.MailPlan.FreeSlots()), tostring(F.UI.MySide()), F.Hearth.Signature(), tostring(F.db and F.db.useHearth), F.Teleport.Signature(), tostring(F.db and F.db.useTeleports) }
    local player = F.Route.PlayerPoint()
    parts[#parts + 1] = player and tostring(player.map) or "-"
    local ready = {}
    for quest in pairs(F.UI.ReadySet()) do ready[#ready + 1] = quest end
    table.sort(ready)
    parts[#parts + 1] = table.concat(ready, ",")
    local done = {}
    for _, writ in ipairs(F.WRITS or {}) do
        if F.Reputation.Done(writ.quest) == true then done[#done + 1] = writ.quest end
    end
    parts[#parts + 1] = StockKey() .. "/" .. table.concat(done, ",")
    return table.concat(parts, "|")
end

-- What the steps still to do depend on, for the plan made again after the mail: the writs ready in the bags, the mail the writs hold and the free bag slots
-- (the place the player stands in and the hand-ins are left out: they change all the time and are not what the mailbox changed).
local function MaterialKey()
    local ready = {}
    for quest in pairs(F.UI.ReadySet()) do ready[#ready + 1] = quest end
    table.sort(ready)
    return table.concat(ready, ",") .. "|" .. StockKey() .. "|" .. tostring(F.MailPlan.FreeSlots())
end

function U.CachedPlan()
    local signature = Signature()
    if state.cache and state.cache.signature == signature then return state.cache.plan end
    local plan = U.Plan()
    state.cache = { signature = signature, plan = plan }
    return plan
end

-- Whether every writ of a stop was handed in: a finished step of a started route.
-- Whether the player stands at the inn of a Hearthstone step (200 yards: the hearth lands at the inn, not on the innkeeper).
local AT_INN = 200
local function AtInn(stop)
    local player = F.Route.PlayerPoint()
    local here, there = player and F.Route.WorldOf(player), F.Route.WorldOf(stop)
    if not (here and there and here.c == there.c) then return false end
    return math.sqrt((here.x - there.x) ^ 2 + (here.y - there.y) ^ 2) <= AT_INN
end

-- Whether the player is within `yards` of a stop (on the same continent).
local SKIP_HOME = 300   -- yards from the stop after a trip home: the player has walked on, the step is dropped
local function Near(stop, yards)
    local player = F.Route.PlayerPoint()
    local here, there = player and F.Route.WorldOf(player), F.Route.WorldOf(stop)
    if not (here and there and here.c == there.c) then return false end
    return math.sqrt((here.x - there.x) ^ 2 + (here.y - there.y) ^ 2) <= yards
end

-- Whether the way home of a trip-home step has been used: its cooldown has started (it was up and now has time left, or it is near its whole length), so the
-- player is on the way home or there, wherever the inn is placed. Not left to the position alone: the arrival spot of the Hearthstone and of Astral Recall
-- is the inn, but the inn's place comes from a map list and the player may stand a little off it.
local USED_JUMP = 30
local TELEPORT_JUMP_PERCENT = 4   -- (the same on the map percentages)
local TELEPORT_JUMP = 400   -- yards the player moves between two looks (a second apart) for a cast to be told from walking, running or a mount
local function HomeUsed(stop)
    if stop.homeDone then return true end
    if stop.teleport then   -- a teleport spell has no cooldown to watch: it was cast when the player is in its zone after being elsewhere, or jumped there
        local player = F.Route.PlayerPoint()
        if not player then return false end   -- (a loading screen: the last place seen is kept)
        local now = { point = player, world = F.Route.WorldOf(player) }
        local before = stop.seenAt
        stop.seenAt = now
        if not (before and player.map == stop.map) then return false end
        local moved
        if before.world and now.world then   -- (yards where the client gives the world position)
            moved = before.world.c ~= now.world.c or math.sqrt((before.world.x - now.world.x) ^ 2 + (before.world.y - now.world.y) ^ 2) > TELEPORT_JUMP
        else   -- (else the map percentages: another map, or a long way on this one)
            moved = before.point.map ~= player.map or math.sqrt((before.point.x - player.x) ^ 2 + (before.point.y - player.y) ^ 2) > TELEPORT_JUMP_PERCENT
        end
        if moved then stop.homeDone, stop.homeDirty = true, true; return true end
        return false
    end
    local left = F.Hearth.LeftOf(stop.source)
    if left == nil then return false end
    if stop.homeLow ~= nil and left > stop.homeLow + USED_JUMP then return true end
    if stop.homeLow == nil or left < stop.homeLow then
        if stop.homeLow == nil or left == 0 then stop.homeDirty = true end
        stop.homeLow = left
    end
    return false
end
U.HomeUsed = HomeUsed

-- The picture of a step: a mailbox, nothing for the way home, the golden "!" while a writ of the NPC is still to accept (its Accept button), the golden "?"
-- when they are all accepted and only the hand-in is left.
function U.StopIcon(stop)
    if stop.mailbox then return "mailbox" end
    if stop.hearth or stop.vendor then return nil end
    for _, writ in ipairs(stop.writs or {}) do
        if F.Reputation.Done(writ.quest) ~= true and F.Reputation.OnQuest(writ.quest) ~= true then return "accept" end
    end
    return "turnin"
end

-- `reached` is false while an earlier step is still to do: the runes in the bags then are the ones the earlier casts use, so a rune step does not count
-- them yet.
local function StopDone(stop, reached)
    if stop.hearth then return stop.homeDone == true end
    if stop.vendor then   -- the runes are in the bags (once seen there the step stays done: the next cast uses them up)
        if stop.bought then return true end
        if reached == false then return false end
        local count = F.OwnedKnown(stop.buy.id)
        if count ~= nil and count >= (stop.buy.total or 0) then stop.bought, stop.homeDirty = true, true; return true end   -- (homeDirty: saved at once)
        return false
    end
    if stop.mailbox then   -- accepting a quest does not supply its goods: every required item must be carried until hand-in
        local needed = {}
        for _, writ in ipairs(stop.fetch or {}) do
            if F.Reputation.Done(writ.quest) ~= true then
                for id, qty in pairs(F.Route.Need(writ)) do
                    needed[id] = (needed[id] or 0) + qty
                end
            end
        end
        for id, qty in pairs(needed) do
            local count = F.OwnedKnown(id)
            if count == nil or count < qty then return false end
        end
        return true
    end
    for _, writ in ipairs(stop.writs) do
        if F.Reputation.Done(writ.quest) ~= true then return false end
    end
    return true
end
U.StopDone = StopDone

-- The route to show and how far it is: before Start the route is planned again every time (it follows the bags and the player's place), after
-- Start it is the locked one. Returns the plan, whether it is started, the done flags by step, how many are done and the current step.
local function Progress()
    local started = state.started == true and state.route ~= nil
    local plan = started and state.route or U.CachedPlan()
    local done, doneCount, current = {}, 0, nil
    if started then
        local dirty = false
        for index, step in ipairs(plan.steps) do
            if step.stop.hearth and index == state.current and not step.stop.homeDone then
                if (not step.stop.teleport and AtInn(step.stop)) or HomeUsed(step.stop) then step.stop.homeDone, dirty = true, true end
            end
            -- a finished route stays finished until Stop (a quest flag that is cleared, by an abandoned and reset quest, must not bring the old steps back)
            done[index] = state.finished == true or StopDone(step.stop, current == nil)
            if step.stop.homeDirty then step.stop.homeDirty, dirty = nil, true end
            if done[index] then doneCount = doneCount + 1 elseif not current then current = index end
        end
        -- a Hearthstone step the player went past (a step after it is done) is done too: walking on is allowed
        local later = false
        for index = #plan.steps, 1, -1 do
            local after = plan.steps[index + 1]
            if plan.steps[index].stop.hearth and not done[index] and after and not after.stop.hearth and Near(after.stop, SKIP_HOME) then later = true end   -- (the stop after it is in reach: walked)
            if plan.steps[index].stop.hearth and later and not done[index] then
                done[index], doneCount, plan.steps[index].stop.homeDone, dirty = true, doneCount + 1, true, true
            end
            if done[index] and not plan.steps[index].stop.hearth then later = true end
        end
        current = nil
        for index = 1, #plan.steps do if not done[index] then current = index; break end end
        if current == nil and #plan.steps > 0 and state.finished ~= true then state.finished = true; state.finishedAt = U.Now(); Save() end
        if dirty then Save() end
    end
    return plan, started, done, doneCount, current
end

-- Whether the client can say if a writ of the route was handed in: when it cannot, no step is ticked off by itself (FOR-0226 is not confirmed).
local function Blind(plan)
    for _, step in ipairs(plan.steps) do
        for _, writ in ipairs(step.stop.writs) do
            if F.Reputation.Done(writ.quest) == nil then return true end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Where the arrow and the pin go: the stop, or the flight master nearest the player first
---------------------------------------------------------------------------

local function ZoneIs(zone)   -- whether the player is in the zone of that name (the zone texts of the game)
    if not zone then return false end
    for _, name in ipairs({ "GetZoneText", "GetRealZoneText" }) do
        local text = type(_G[name]) == "function" and _G[name]() or nil
        if F.String(text) and text ~= "" and (text == zone or text:find(zone, 1, true) ~= nil) then return true end
    end
    return false
end

-- The leg for a stop: { key, target = { map, x, y, name, zone, same }, fly = the node to fly to (a flight map is open) or nil }. A flight is offered
-- only when the nodes are known (Taxi.lua), Route.Flight finds it quicker than walking and the player is not on a flight already.
local function BaseLeg(stop)
    local player = F.Route.PlayerPoint()
    local leg = { key = stop.key, target = { map = stop.map, x = stop.x, y = stop.y, name = stop.npc, zone = stop.zone, icon = U.StopIcon(stop),
        same = player ~= nil and player.map == stop.map or ZoneIs(stop.zone) } }
    if stop.mailbox then leg.target.wait = "Open the mailbox: Select, then Take" end
    if stop.vendor then leg.target.wait = stop.npc .. " from the vendor" end
    if stop.hearth then   -- no way to walk: the arrow says to use it, with the cooldown while it runs
        local left = stop.teleport and 0 or F.Hearth.LeftOf(stop.source)
        leg.target.name = (stop.sourceName or "Hearthstone") .. " to " .. tostring(stop.town or stop.zone)
        leg.target.icon = F.Hearth.Icon(stop.source, stop.sourceId)
        if left == nil then leg.target.text = "Hearth cooldown unavailable"
        else leg.target.text = left > 0 and ((stop.sourceName or "Hearthstone") .. " ready in " .. F.Hearth.Clock(left)) or ("Use " .. (stop.sourceName or "Hearthstone") .. ": 10 s cast") end
        return leg
    end
    if not player or (type(_G.UnitOnTaxi) == "function" and _G.UnitOnTaxi("player") == true) then return leg end
    local continent = F.Taxi.ContinentOf(stop.map)
    local nodes = continent and F.Taxi.Nodes(continent) or nil
    if not nodes then return leg end
    local usable = {}
    for _, node in ipairs(nodes) do if node.known ~= false then usable[#usable + 1] = node end end
    -- (the way on foot is the one over the zone exits when it is known, not the straight line: a mountain range between two zones is not crossed)
    local walkYards = F.Zones.WalkYards(player, stop, { size = MapSize, world = F.Route.WorldOf, side = F.UI.MySide() })
    local flight = F.Route.Flight(F.Route.WorldOf(player), F.Route.WorldOf(stop), usable, walkYards, nil, Walker(player, stop))
    if not flight then return leg end
    if F.Taxi.IsOpen() then   -- at the flight master with the map open: the Fly button takes the flight, the arrow stays on the stop
        leg.fly = flight.to
        leg.flySeconds = flight.source ~= "estimate" and flight.air or nil   -- (only a real time is shown: the table's or the player's own)
        return leg
    end
    local from = flight.from
    leg.key = stop.key .. ":" .. tostring(from.id)
    leg.master = from   -- (the flight master the leg is for, also when the way to it goes over zone exits)
    -- (a master this character has not been seen to have, from the list of both sides or a character that never opened this continent's map, is said to be unconfirmed)
    local sure = from.known == true and "" or ", unconfirmed"
    leg.target = { map = from.map, x = from.x, y = from.y, pin = from.pin, name = "Flight master (" .. from.town .. sure .. ")", zone = from.zone, icon = "flight", same = ZoneIs(from.zone) }
    return leg
end

-- The crossing the player takes next to get into the zone of a place { map, x, y } (a stop, or the town of a flight master) from the zone he or she
-- is in (Core\Zones.lua, Data\Zones.lua), nil when the player is in that zone, in a zone no way is known from, or the position cannot be read.
function U.NextCrossing(place)
    local player = F.Route.PlayerPoint()
    if not (player and place and place.map) or player.map == place.map then return nil end
    local hops = F.Zones.Path(player, place.map, { size = MapSize, world = F.Route.WorldOf, side = F.UI.MySide() })
    local hop = hops and hops[1] or nil
    -- on the exit of a walk (not a boat or a portal: those are waited for): the player is as good as across. The arrow would point back at the exit from
    -- the moment the player passes it (it is gone inside a few yards) until the game's map changes to the next zone, so the next hop is taken here already
    if hop and not hop.kind and player.map == hop.map then
        local width, height = MapSize(hop.map)
        local dx, dy = (player.x - hop.x) * (width or 1000) / 100, (player.y - hop.y) * (height or 1000) / 100
        local yards = math.sqrt(dx * dx + dy * dy)
        local key = hop.map .. ":" .. hop.x .. ":" .. hop.y .. ">" .. hop.to
        -- reaching the exit is remembered: the real border can be a good way past the pin, and beyond CROSSED yards the exit would be behind the player
        -- again; it is let go when the player is more than LATCHED yards from it (turned back) or the map changes
        if yards <= CROSSED then state.crossedAt = key end
        if state.crossedAt == key then
            if yards <= LATCHED then hop = hops[2] else state.crossedAt = nil end
        end
    elseif state.crossedAt and not (hop and player.map == hop.map) then
        state.crossedAt = nil
    end
    return hop
end

-- The leg for a stop: where the player is headed (the stop, or the flight master when a flight is quicker than the whole way on foot) and, when
-- that is in another zone, the exit of the zone the player is in towards it (the arrow and the pin go to each border in turn).
function U.Leg(stop)
    local leg = BaseLeg(stop)
    if leg.fly or stop.hearth then return leg end
    local goal = leg.target.pin or leg.target   -- (a flight master: its town's map, not the continent's flight map the arrow reads)
    local hop = U.NextCrossing(goal)
    if not hop then
        -- in the stop's zone with a ridge between the player and it: the opening in the ridge first (Data\Passes.lua)
        local player = F.Route.PlayerPoint()
        -- a place that only an NPC's teleport leads to (the Azshara plateau, in either direction): the NPC first, the arrow says to speak to it
        local teleport = player and goal.map == player.map and goal.x and F.Zones.Teleport(player.map, player, goal, { size = MapSize })
        if teleport then
            leg.key = leg.key .. ":teleport:" .. player.map .. "@" .. teleport.x .. "," .. teleport.y
            leg.target = { map = player.map, x = teleport.x, y = teleport.y, name = teleport.npc, zone = F.Zones.Name(player.map) or "", same = true,
                wait = "Speak to " .. teleport.npc .. ": teleport " .. (teleport.up and "up" or "down") }
            return leg
        end
        local pass = player and goal.map == player.map and goal.x and F.Zones.Pass(player.map, player, goal, { size = MapSize })
        if pass then
            leg.key = leg.key .. ":pass:" .. player.map .. "@" .. pass.x .. "," .. pass.y
            leg.target = { map = player.map, x = pass.x, y = pass.y, name = pass.name or "Mountain pass", zone = F.Zones.Name(player.map) or "", same = true }
        end
        return leg
    end
    local place = hop.note and (hop.name .. ", " .. hop.note) or hop.name
    leg.key = leg.key .. ":exit:" .. hop.map .. ">" .. hop.to .. "@" .. hop.x .. "," .. hop.y
    leg.target = { map = hop.map, x = hop.x, y = hop.y, name = hop.kind and hop.name or ("Exit to " .. place), zone = F.Zones.Name(hop.map) or "", same = true }
    if hop.kind then   -- a boat, zeppelin, tram or portal: on arriving the arrow says to wait for it (or to step in), with where it goes
        leg.target.wait = (F.Zones.WAIT[hop.kind] or "Wait") .. (hop.name:find(" to ", 1, true) and (" to " .. hop.name:match(" to (.*)$")) or "")
    end
    leg.crossing = hop
    return leg
end

-- /dcw leg: why the current stop's leg is a flight or a walk, in numbers.
function U.DumpLeg()
    local function Say(text) print("  " .. text) end
    if not (state.started and state.route and state.current) then F.Print("leg: no started route (press Start first)."); return end
    local stop = state.route.steps[state.current].stop
    F.Print(string.format("leg: step %d of %d: %s, %s (map %s, %.1f %.1f)", state.current, #state.route.steps, tostring(stop.zone), tostring(stop.npc),
        tostring(stop.map), stop.x or -1, stop.y or -1))
    local player = F.Route.PlayerPoint()
    local pw = player and F.Route.WorldOf(player)
    local sw = F.Route.WorldOf(stop)
    Say(string.format("player: %s", player and string.format("map %s, %.1f %.1f, world %s", tostring(player.map), player.x, player.y,
        pw and string.format("%s %d %d", tostring(pw.c), pw.x, pw.y) or "none") or "no position"))
    Say(string.format("stop world: %s", sw and string.format("%s %d %d", tostring(sw.c), sw.x, sw.y) or "none"))
    local continent = F.Taxi.ContinentOf(stop.map)
    local nodes = continent and F.Taxi.Nodes(continent) or nil
    Say("continent map: " .. tostring(continent) .. ", nodes: " .. tostring(nodes and #nodes or "none"))
    local usable, unknown, noWorld = {}, 0, 0
    for _, node in ipairs(nodes or {}) do
        if node.known ~= false then usable[#usable + 1] = node else unknown = unknown + 1 end
        if not node.world then noWorld = noWorld + 1 end
    end
    Say(string.format("usable %d, not known to this character %d, without a world place %d", #usable, unknown, noWorld))
    local flight, why = F.Route.Flight(pw, sw, usable, nil, nil, player and Walker(player, stop) or nil)
    if flight then
        Say(string.format("FLIGHT: %s -> %s, saves %d s; walking %d yards straight; %d s on foot against %d s by air (the flight itself %d s, %s)", tostring(flight.from.name),
            tostring(flight.to.name), flight.saved, flight.straight, flight.walking, flight.flying, flight.air, tostring(flight.source)))
    else
        Say("no flight: " .. tostring(why))
    end
    local hops = player and F.Zones.Path(player, stop.map, { size = MapSize, world = F.Route.WorldOf, side = F.UI.MySide() }) or nil
    if hops == nil then Say("zone crossings: no way known from the player's map to map " .. tostring(stop.map))
    elseif #hops == 0 then Say("zone crossings: the player is in the stop's zone")
    else
        local list = {}
        for _, hop in ipairs(hops) do list[#list + 1] = string.format("%s (%.1f %.1f) %s%s", tostring(F.Zones.Name(hop.map)), hop.x, hop.y, hop.kind and "" or "to ", tostring(hop.name)) end
        Say("zone crossings: " .. table.concat(list, "; then "))
    end
    Say("flight map open: " .. tostring(F.Taxi.IsOpen()) .. ", on a flight: " .. tostring(type(_G.UnitOnTaxi) == "function" and _G.UnitOnTaxi("player")))
end

-- The ride the route takes to cross to another continent before step `index`, as text for the list: ": Zeppelin to Orgrimmar, Tirisfal" (the cheapest way over the
-- exits and rides of Data\Zones.lua from the step before, the player's own side only: the same one the arrow goes to), or " (boat, zeppelin or portal)" when no
-- way is known. Worked out for the lines that are drawn only.
function U.RideNote(plan, index)
    local step = plan.steps[index]
    local before = index > 1 and plan.steps[index - 1].stop or F.Route.PlayerPoint()
    if not (step and before and before.map and step.stop.map) then return " (boat, zeppelin or portal)" end
    local hops = F.Zones.Path(before, step.stop.map, { size = MapSize, world = World, side = F.UI.MySide() })
    for _, hop in ipairs(hops or {}) do
        if hop.kind then return ": " .. (hop.note and (hop.name .. ", " .. hop.note) or hop.name) end
    end
    return " (boat, zeppelin or portal)"
end

-- The leg of the stop, worked out at most every LEG_EVERY seconds while the step, the zone the player is in and the flight map stay as they are. Working it out
-- (the flight and the zone exits) allocated about a megabyte a time and was done every second of a started route (/dcw memory: 70 MB of garbage a minute, about 2 % CPU);
-- the arrow turns and counts the yards to the same target on its own, so a leg two seconds old points the same way. A new step, zone or flight map is worked out at once.
local LEG_EVERY = 2
local function LegOf(stop)
    local player = F.Route.PlayerPoint()
    local open = F.Taxi.IsOpen() == true
    local now = type(_G.GetTime) == "function" and _G.GetTime() or nil
    local c = state.legCache
    if now and c and c.stop == stop and c.map == (player and player.map) and c.open == open and now >= c.at and now - c.at < LEG_EVERY then return c.leg end
    local leg = U.Leg(stop)
    state.legCache = now and { stop = stop, map = player and player.map, open = open, at = now, leg = leg } or nil
    return leg
end

-- The current stop is the pin and the arrow's target; when it changes (a hand-in, a flight master reached) the next one is pinned (the map opens
-- on Start's press only). Runs with the window closed too: a started route goes on. The route ends after its last step.
local function Follow(plan, current)
    local stop = current and plan.steps[current].stop or nil
    local changed = state.current ~= current
    state.current = current
    if changed and F.MailUI and F.MailUI.RefreshSoon then F.MailUI.RefreshSoon() end   -- (a mailbox step: the mail window picks that step's writs)
    -- on a flight path the route waits: no new pin, no new target, the arrow says so (it picks up again where the player lands)
    if stop and type(_G.UnitOnTaxi) == "function" and _G.UnitOnTaxi("player") == true then
        -- (the time left of the flight: the table's or the player's own time, counted down; past it the arrow says it is longer than that)
        local flight = F.Taxi.Flight()
        local text
        if flight and flight.expected then
            local left = flight.expected - flight.elapsed
            text = left > 0 and ("On a flight: " .. F.Taxi.Clock(left) .. " left") or "On a flight: longer than expected"
        end
        F.Pointer.Hold(true, text)
        return
    end
    F.Pointer.Hold(false)
    if stop then
        local leg = LegOf(stop)
        if state.pinned ~= leg.key then
            -- a pin the client refused is tried again at the next look
            if PinStop(leg.target, not state.openMap) then state.pinned = leg.key else state.pinned = nil end
        end
        F.Pointer.Set(leg.target)
        F.Pointer.SetFly(leg.fly and leg.fly.name or nil, leg.flySeconds)
        if stop.hearth then
            F.Pointer.SetAccept(U.HomeWrit(stop))   -- (the Go home button: the Hearthstone or Astral Recall)
        else
            F.Pointer.SetAccept(U.NextToAccept(stop), #stop.writs > 1 and U.CountToAccept(stop) or nil)   -- (one NPC with several writs: "Accept (3)")
        end
    else
        state.pinned = nil
        F.Pointer.Clear()
    end
    state.openMap = false
end

-- The seconds since 1970 (a clock that keeps counting across a reload: the session's start is kept with the route).
function U.Now()
    if type(_G.time) == "function" then return _G.time() end
    return os and os.time and os.time() or 0
end

-- "1:05:09" or "5:09".
function U.Duration(seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

-- The seconds the steps still to do take, from where the player is: the legs (Route.Hearths' costs, the player's own speed and flights), a trip home's cast,
-- and Route.STOP_SECONDS at each stop. Second value: true when a leg's cost was not known (counted as nothing).
function U.Eta(plan, done, current)
    if not (plan and current) then return nil end
    local env = Environment()
    local at, seconds, unknown = env.player, 0, false
    for index = current, #plan.steps do
        if not (done and done[index]) then
            local stop = plan.steps[index].stop
            if stop.hearth then
                seconds = seconds + F.Hearth.CAST
                at = { map = stop.map, x = stop.x, y = stop.y }
            else
                local yards = at and env.travel(at, stop)
                if yards then seconds = seconds + yards / env.speed else unknown = true end
                seconds = seconds + F.Route.STOP_SECONDS
                at = stop
            end
        end
    end
    return seconds, unknown
end

-- The two timers of the summary: how long the run has lasted, and the time left (worked out when the step changes and every 45 seconds, counted down
-- between). Said again every second (Retarget); `done` is nil then (the estimate keeps what it had).
local ETA_EVERY = 45
function U.TickSummary(plan, done, current)
    local box = frame and frame.summary
    if not (box and box.values and box.values[6] and box.values[7]) then return end
    local now = type(_G.GetTime) == "function" and _G.GetTime() or 0
    local key = tostring(current) .. ":" .. #plan.steps
    if state.finished ~= true and done and (not state.eta or state.eta.key ~= key or now - state.eta.at > ETA_EVERY) then
        local seconds, unknown = U.Eta(plan, done, current)
        state.eta = seconds and { key = key, at = now, seconds = seconds, unknown = unknown } or nil
    end
    local last = state.finished == true and state.finishedAt or U.Now()
    box.values[6]:SetText(state.startedAt and U.Duration(last - state.startedAt) or S.Grey("-"))
    if state.finished == true or not state.eta then
        box.values[7]:SetText(S.Grey("-"))
    else
        local left = math.max(0, state.eta.seconds - (now - state.eta.at))
        box.values[7]:SetText("~" .. U.Duration(left) .. (state.eta.unknown and "+" or ""))
    end
end

-- A started route does not plan again, so a way home that comes off cooldown on the way is offered here: when the current step is a stop (not a trip home, not
-- right after one) and a way home can be used now and is quicker than the way from where the player is, a trip home is put before it. Looked at every 10
-- seconds at the most, and only when a way home is ready (two leg costs, memoised); `env` is for the tests.
local HOME_EVERY = 10
function U.CheckHome(env)
    if not (state.started and state.route and state.current and state.finished ~= true) then return false end
    if F.db and F.db.useHearth == false then return false end   -- (the switch "Use the Hearthstone")
    local now = type(_G.GetTime) == "function" and _G.GetTime() or 0
    if not env and state.homeCheckedAt and now - state.homeCheckedAt < HOME_EVERY then return false end
    state.homeCheckedAt = now
    if type(_G.UnitOnTaxi) == "function" and _G.UnitOnTaxi("player") == true then return false end
    local steps, index = state.route.steps, state.current
    local step, before = steps[index], steps[index - 1]
    if not step or step.stop.hearth or (before and before.stop.hearth) or (steps[index + 1] and steps[index + 1].stop.hearth) then return false end
    local hearth = F.Hearth.Env()
    if not hearth then return false end
    local ready = false
    for _, source in ipairs(hearth.sources) do if (source.left or 0) <= 0 then ready = true end end
    if not ready then return false end
    env = env or Environment()
    env.hearth = hearth
    local player = env.player
    local source, saving = F.Route.HomeNow(env, player, step.stop)
    if not source then return false end
    table.insert(steps, index, { points = 0, stop = F.Route.HomeStop(hearth.inn, source, index, saving) })
    Save()
    Chat(string.format("route: %s to %s saves about %s: a trip home is the next step.", source.name, tostring(hearth.inn.town), F.Taxi.Clock(saving)))
    return true
end

-- Once a second the leg is looked at again (the player moves, a flight master is reached, the zone changes); nothing is redrawn.
function U.Retarget()
    if state.started and state.route and state.current then
        U.CheckHome()
        -- a trip home whose way home has just been used is done: the route moves on to the next step (the window and the arrow are drawn again)
        local step = state.route.steps[state.current]
        if step and step.stop.hearth then
            local used = U.HomeUsed(step.stop)
            if used or step.stop.homeDirty then U.RefreshSoon() end
        end
        Follow(state.route, state.current)
    end
    if state.started and state.route and frame and frame.summary and frame.summary:IsShown() then U.TickSummary(state.route, nil, state.current) end
end

---------------------------------------------------------------------------
-- The summary of the run: what the hand-ins gave and what they cost
---------------------------------------------------------------------------

local function LuckTotal()
    return F.Luck.Total(F.Luck.Rows("char"))
end

-- { rep, handed, spent, back, opened }: the reputation of the steps done, and the Luck books (Core\Luck.lua) since Start.
function U.Summary(plan, done)
    local rep = 0
    for index, step in ipairs(plan.steps) do if done[index] then rep = rep + step.points end end
    local now, base = LuckTotal(), state.base or {}
    return { rep = rep, handed = now.n - (base.n or 0), spent = now.s - (base.s or 0), back = now.g - (base.g or 0), opened = now.o - (base.o or 0) }
end

-- The run that ended by itself (its last writ handed in), kept for the summary until the next Start: { rep, handed, spent, back, opened, seconds, steps }.
-- Saved with the character, so the summary is still there after a /reload; every figure is checked when read.
function U.LastRun()
    if state.lastRun then return state.lastRun end
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    local saved = char and char.lastRun
    if type(saved) ~= "table" then return nil end
    local run = {}
    for _, key in ipairs({ "rep", "handed", "spent", "back", "opened", "steps" }) do
        if not F.Number(saved[key]) then return nil end
        run[key] = saved[key]
    end
    run.seconds = F.Number(saved.seconds) and saved.seconds or nil
    state.lastRun = run
    return run
end

local function ForgetLastRun()
    state.lastRun = nil
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    if char then char.lastRun = nil end
end

-- The last writ of the route was handed in: the route ends by itself (the pin and the arrow go, the next plan is made) and the summary of the run stays in
-- the window and is said in chat. The Route window opens to show it when it is not in combat.
function U.Finish(plan, done)
    state.ending = true
    local run = U.Summary(plan, done)
    local finishedAt = state.finishedAt or U.Now()
    run.seconds = state.startedAt and math.max(0, finishedAt - state.startedAt) or nil
    run.steps = #plan.steps
    state.lastRun = run
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    if char then char.lastRun = { rep = run.rep, handed = run.handed, spent = run.spent, back = run.back, opened = run.opened, seconds = run.seconds, steps = run.steps } end
    U.Stop()
    state.ending = nil
    local function Money(copper) return copper > 0 and F.Money(math.floor(copper + 0.5)) or "0" end
    Chat(string.format("route finished: +%d reputation, %d hand-ins, spent %s, Coin Pouches returned %s%s.", run.rep, run.handed, Money(run.spent), Money(run.back),
        run.seconds and (", " .. U.Duration(run.seconds)) or ""))
    if not InCombat() and not state.restoring then   -- (a route found finished at login ends quietly: the window is not opened by a /reload)
        U.Frame()
        if frame and not frame:IsShown() then
            local main = F.UI.Frame and F.UI.Frame()
            U.OpenFrom(main and main:IsShown() and main or nil)
        end
    end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function Paint(button, color)   -- the button's text in a palette colour (PaintButton in UI.lua repaints with button.accent)
    button.accent = color
    button.label:SetTextColor(color[1], color[2], color[3])
end

-- "Calculating route...": everything of the list is hidden (the Start button too) until the plan is drawn.
function U.ShowCalculating()
    if not frame then return end
    for _, line in ipairs(lines) do line.stop = nil; line:Hide() end
    for _, label in pairs(frame.head) do label:Hide() end
    for _, part in pairs(frame.pager) do part:Hide() end
    frame.summary:Hide()
    frame.start:Hide()
    frame.missing:Hide()
    frame.note:SetText("")
    frame.calc:Show()
end

function U.Refresh()
    local shown = frame ~= nil and frame:IsShown()
    local started = state.started == true and state.route ~= nil
    if not shown and not started then return end
    -- a plan to make takes a moment: the window says so first and the work is done in the next frame (a started route is not planned again)
    if shown and not started and not state.computeNow and type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function"
        and not (state.cache and state.cache.signature == Signature()) then
        if state.computing then return end
        state.computing = true
        U.ShowCalculating()
        _G.C_Timer.After(0.05, function()
            state.computing, state.computeNow = false, true
            local ok, why = pcall(U.Refresh)
            state.computeNow = false
            if not ok then F.Print("route: could not plan (" .. tostring(why) .. ").") end
        end)
        return
    end
    if frame then frame.calc:Hide() end
    local plan, _, done, doneCount, current = Progress()
    if started and state.finished == true and not state.ending then U.Finish(plan, done); return end
    state.plan = plan
    state.done = done
    if not shown then Follow(plan, current); return end
    local stops = #plan.steps
    local finished = started and stops > 0 and current == nil
    local currentStop = current and plan.steps[current].stop
    frame.start:SetShown(stops > 0)
    frame.start.label:SetText(started and "Stop" or "Start")
    Paint(frame.start, started and S.REDRGB or GREEN)
    -- the writs left out for lack of goods: the Missing button (with the number of items) opens the window that lists them
    local lacking = F.MissingUI.Count(U.Missing())
    frame.missing:SetShown(lacking > 0)
    frame.missing.label:SetText("Missing (" .. lacking .. ")")
    F.MissingUI.Refresh()
    local y, used = TOP, 0
    local function Next()
        used = used + 1
        local line = Line(used)
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -y)
        line:Show()
        y = y + LINE_H
        return line
    end
    local function Put(text, color)   -- a line of text over the whole width
        local line = Next()
        line.stop = nil
        W.SetText(line.num, "", TEXT)
        W.SetText(line.rep, "", GREEN)
        for _, column in ipairs({ line.zone, line.npc, line.coord }) do column:SetText("") end
        line.text:ClearAllPoints()
        line.text:SetPoint("LEFT", line, "LEFT", 0, 0)
        line.text:SetWidth(FULL)
        W.SetText(line.text, text, color or TEXT)
        Strike(line, false)
    end
    local function PutStep(index, step)   -- the number, then the zone, the NPC and the coordinates in their own columns (dashed when finished), the reputation at the right
        local line = Next()
        local stop = step.stop
        line.stop = stop
        line.text:SetText("")
        W.SetText(line.num, tostring(index), TEXT)
        local npc = (stop.npc or "?") .. (#stop.writs > 1 and ("  x" .. #stop.writs) or "")
        if stop.mailbox then npc = "Mailbox: " .. S.Plural(#(stop.fetch or {}), "writ", "writs") end
        if stop.hearth then npc = (stop.sourceName or "Hearthstone") .. ": " .. tostring(stop.town or stop.zone) end
        local where = string.format("%.0f, %.0f", stop.x, stop.y)
        if done[index] then   -- finished: all grey, so the dashes read as one struck line
            W.SetText(line.zone, stop.zone or "?", GREY)
            W.SetText(line.npc, npc, GREY)
            W.SetText(line.coord, where, GREY)
        else
            W.SetText(line.zone, stop.zone or "?", index == current and GOLD or TEXT)
            W.SetText(line.npc, S.Icon(U.StopIcon(stop), 12) .. ((stop.mailbox or stop.hearth or stop.vendor) and S.Paint(S.ORANGECODE, npc) or S.Paint(S.NPCCODE, npc)), TEXT)
            W.SetText(line.coord, where, GREY)
        end
        line.rep:SetWidth(REP_W)
        W.SetText(line.rep, (stop.mailbox or stop.hearth or stop.vendor) and "" or ("+" .. step.points), GREEN)
        Strike(line, done[index] == true, { { line.zone, ZONE_W }, { line.npc, NPC_W }, { line.coord, COORD_W } })
    end
    if stops == 0 then
        SetUse(nil)
        Put("No writ is ready to hand in.", GREY)
        Put("A writ is ready when its goods are in your bags too.", GREY)
    else
        local writs, boxes, homes = 0, 0, 0
        for _, step in ipairs(plan.steps) do
            writs = writs + #step.stop.writs
            if step.stop.mailbox then boxes = boxes + 1 end
            if step.stop.hearth then homes = homes + 1 end
        end
        local mailText = (boxes > 0 and (", " .. S.Plural(boxes, "mailbox visit", "mailbox visits")) or "")
            .. (homes > 0 and (", " .. S.Plural(homes, "trip home", "trips home")) or "")
        if finished then
            Put(string.format("Route finished: %d steps, +%d reputation", stops, plan.points), GREEN)
        elseif started then
            Put(string.format("Started: %d of %d steps done, +%d reputation", doneCount, stops, plan.points), GOLD)
        else
            Put(S.Plural(writs, "writ", "writs") .. ", " .. S.Plural(stops - boxes - homes, "stop", "stops") .. mailText .. ", +" .. plan.points .. " reputation", GREY)
        end
        y = y + 4
        -- the current stop: the writ to accept (a click on the button), or the word that all are accepted
        if currentStop then
            local toAccept = U.NextToAccept(currentStop)
            if currentStop.hearth then   -- the way home: its button, with how long it saves
                SetUse(U.HomeWrit(currentStop), y)
                y = y + 26
            elseif toAccept then
                SetUse(toAccept, y)
                y = y + 26
            else
                SetUse(nil)
                Put("Accepted: hand in at " .. (currentStop.npc or "the NPC") .. ".", GREEN)
            end
        else
            SetUse(nil)
        end
        if started and Blind(plan) then
            Put("Hand-ins cannot be read here: steps are not ticked off by themselves.", S.ORANGE)
        end
        local head = frame.head   -- the column names above the steps
        head.zone:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + ZONE_X, -y)
        head.npc:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + NPC_X, -y)
        head.coord:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + COORD_X, -y)
        head.rep:SetPoint("TOPRIGHT", frame, "TOPLEFT", SIDE + FULL, -y)
        for _, label in pairs(head) do label:Show() end
        y = y + LINE_H
        -- the steps, 12 to a page: the page of the current step shows when the current step changes, the pager and the wheel turn it
        local pages = math.max(1, math.ceil(stops / PAGE_STEPS))
        if current ~= state.shownCurrent then state.shownCurrent = current; if current then state.page = math.ceil(current / PAGE_STEPS) end end
        state.page = math.max(1, math.min(state.page or 1, pages))
        state.pages = pages
        local listTop = y
        local first, last = (state.page - 1) * PAGE_STEPS + 1, math.min(stops, state.page * PAGE_STEPS)
        for index = first, last do
            local step = plan.steps[index]
            if step.crossing then Put("Cross to " .. step.crossing .. U.RideNote(plan, index), S.ORANGE) end
            PutStep(index, step)
        end
        if pages > 1 then y = math.max(y, listTop + (PAGE_STEPS + PAGE_EXTRA) * LINE_H) end   -- (every page is as tall: the window does not jump)
        local pager = frame.pager
        pager.prev:ClearAllPoints(); pager.prev:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(y + 4))
        pager.next:ClearAllPoints(); pager.next:SetPoint("LEFT", pager.prev, "RIGHT", 4, 0)
        pager.text:ClearAllPoints(); pager.text:SetPoint("LEFT", pager.next, "RIGHT", 8, 0)
        pager.text:SetText(string.format("Page %d/%d   %s", state.page, pages, S.Plural(stops, "step", "steps")))
        for _, part in pairs(pager) do part:SetShown(pages > 1) end
        if pages > 1 then y = y + 26 end
    end
    for index = used + 1, #lines do lines[index].stop = nil; lines[index]:Hide() end
    if stops == 0 then
        for _, label in pairs(frame.head) do label:Hide() end
        state.pages = 1
        for _, part in pairs(frame.pager) do part:Hide() end
    end
    -- the summary of the run: a box of its own (its width and columns do not depend on the window's)
    local box = frame.summary
    if started and stops > 0 then
        y = y + 8
        local sum = U.Summary(plan, done)
        box.caption:SetText("Summary")
        local function Money(copper) return copper > 0 and F.Money(math.floor(copper + 0.5)) or S.Grey("-") end
        local rows = {
            { "Reputation", S.Paint(S.GREEN, "+" .. sum.rep) },
            { "Hand-ins", tostring(sum.handed) },
            { "Spent", Money(sum.spent) },
            { "Coin Pouches returned (" .. sum.opened .. " opened)", Money(sum.back) },
            { "Net", S.Signed(sum.back - sum.spent) },
            { "Session duration", "" },
            { "Estimated time left", "" },
        }
        for index, row in ipairs(rows) do
            W.SetText(box.labels[index], row[1], GREY)
            box.values[index]:SetText(row[2])
        end
        U.TickSummary(plan, done, current)
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -y)
        box:Show()
        y = y + BOX_PAD * 2 + BOX_ROWS * LINE_H
    elseif not started and U.LastRun() then   -- the run that ended by itself: its summary stays until the next Start
        local run = U.LastRun()
        y = y + 8
        local function Money(copper) return copper > 0 and F.Money(math.floor(copper + 0.5)) or S.Grey("-") end
        box.caption:SetText("Last route")
        local rows = {
            { "Reputation", S.Paint(S.GREEN, "+" .. run.rep) },
            { "Hand-ins", tostring(run.handed) },
            { "Spent", Money(run.spent) },
            { "Coin Pouches returned (" .. run.opened .. " opened)", Money(run.back) },
            { "Net", S.Signed(run.back - run.spent) },
            { "Route time", run.seconds and U.Duration(run.seconds) or S.Grey("-") },
            { "Steps", tostring(run.steps) },
        }
        for index, row in ipairs(rows) do
            W.SetText(box.labels[index], row[1], GREY)
            box.values[index]:SetText(row[2])
        end
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -y)
        box:Show()
        y = y + BOX_PAD * 2 + BOX_ROWS * LINE_H
    else
        box:Hide()
    end
    y = y + 8
    -- only what is wrong or left out is said under the list (no explanation of how the route works)
    local note = ""
    if plan.left and plan.left > 0 then note = S.Plural(plan.left, "writ waits", "writs wait") .. " in the mailbox with no room or no mailbox known: a later run takes them." end
    if stops > 0 and not plan.world then note = note .. (note ~= "" and " " or "") .. "Distances are rough: the game gave no continent positions." end
    if plan.unknown > 0 then note = note .. (note ~= "" and " " or "") .. S.Plural(plan.unknown, "ready writ has", "ready writs have") .. " no known hand-in and are left out." end
    frame.note:ClearAllPoints()
    frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -y)
    frame.note:SetWidth(FULL)
    frame.note:SetText(note)
    local noteH = note ~= "" and frame.note:GetStringHeight() or 0
    frame:SetHeight(y + (F.Number(noteH) and math.ceil(noteH) or 30) + 12)
    F.Pointer.SyncSoon()   -- the window is final (its height, and so the clamping, may have moved it): the secure button is placed again
    Follow(plan, current)
end

-- The events (a bag change, a hand-in, a quest accepted, a flight map) redraw the window and move the route on, also with the window closed.
local pending = false
function U.RefreshSoon()
    if pending or not (state.started or U.IsShown()) then return end
    -- a route not yet started is planned from scratch with every item taken at a mailbox (the stock changes): once, when the mailbox is closed
    if not state.started and F.Mail and F.Mail.open then state.afterMail = true; return end
    pending = true
    local function Run() pending = false; U.Refresh() end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(0.3, Run) else Run() end
end

-- The Start / Stop button: Start locks the route as it is now and notes the Luck books for the summary; Stop gives it up (the window plans again).
-- Ends the route and takes the arrow away (the Stop button of the Route window and of the arrow). Safe to call when no route is running. In combat the secure
-- Accept button cannot be changed: it clears when combat ends, which is said once (it keeps its last writ until then).
function U.Stop()
    local was = state.started == true
    state.started, state.route, state.pinned, state.base, state.finished, state.crossedAt, state.cache = false, nil, nil, nil, nil, nil, nil
    state.startedAt, state.finishedAt, state.eta, state.planKey = nil, nil, nil, nil
    Save()   -- (a route that is stopped is not brought back at the next login)
    local pointer = F.Pointer.Frame()
    local accept = pointer and pointer.accept
    local left = InCombat() and accept and F.Has(accept, "IsShown") and accept:IsShown()
    F.Pointer.Clear()
    if left then Chat("route ended. The Accept button goes away when combat ends.") end
    U.Refresh()
    return was
end

-- A step as text, to tell whether the steps still to do are the same after a new plan: the writs it hands in, or the writs a mailbox step takes.
local function StepKey(step)
    local list = {}
    for _, writ in ipairs(step.stop.mailbox and (step.stop.fetch or {}) or step.stop.writs) do list[#list + 1] = writ.quest end
    return (step.stop.mailbox and "M" or step.stop.hearth and "H" or step.stop.vendor and "V" or "S") .. ":" .. table.concat(list, ",")
end

-- The steps of the started route that are still to do are planned again: from where the player stands, with the bags and the mailbox as they are now (the
-- writs taken at a mailbox, the ones taken beyond what the step asked for). The steps done stay as they were (the list, the count and the summary keep them).
-- Returns true when the steps changed. Not when the route is finished, or the plan finds nothing to do (the route is left as it is).
function U.Replan()
    if not (state.started == true and state.route and state.finished ~= true) then return false end
    local old = state.route
    local _, _, done = Progress()
    local fresh
    local ok, result = pcall(U.Plan)
    fresh = ok and result or nil
    if not (fresh and #fresh.steps > 0) then return false end
    local steps, points, before, after = {}, 0, {}, {}
    for index, step in ipairs(old.steps) do
        if done[index] then steps[#steps + 1] = step; points = points + (step.points or 0) else before[#before + 1] = StepKey(step) end
    end
    local kept = #steps
    for _, step in ipairs(fresh.steps) do
        steps[#steps + 1] = step
        points = points + (step.points or 0)
        after[#after + 1] = StepKey(step)
    end
    state.planKey = MaterialKey()
    if table.concat(before, ";") == table.concat(after, ";") then return false end
    state.route = { steps = steps, unknown = fresh.unknown, points = points, world = fresh.world, left = fresh.left }
    state.missing = fresh.missing
    state.cache, state.pinned, state.eta = nil, nil, nil
    Save()
    U.Refresh()
    Chat(string.format("route updated: %d step(s) left (were %d).", #after, #before))
    return true
end

-- The mail window was closed: the steps still to do are planned again when the mailbox changed what the writs and the bags hold (the switch "Update the
-- route after the mail" of the Settings window), a moment later so that what was taken has reached the bags.
function U.OnMailClosed()
    if state.afterMail then   -- (the window waited for the mailbox: it is drawn once now, a moment later so that what was taken has reached the bags)
        state.afterMail = nil
        if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then _G.C_Timer.After(0.6, U.RefreshSoon) else U.RefreshSoon() end
    end
    if F.db and F.db.replanAfterMail == false then return end
    if not (state.started == true and state.route and state.finished ~= true) then return end
    local function Run()
        if not (state.started == true and state.route and state.finished ~= true) then return end
        if state.planKey == MaterialKey() then return end
        local ok, why = pcall(U.Replan)
        if not ok then F.Print("route: could not update after the mail (" .. tostring(why) .. ").") end
    end
    if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then _G.C_Timer.After(0.6, Run) else Run() end
end

function U.StartStop()
    -- Resolve a pending restore before a new Start can replace this character's saved route.
    if not state.started and not state.restored then
        U.Restore()
        if state.started then return end
        if not state.restored then F.Print("route: could not start: this character's saved data is not readable yet (try again in a moment)."); return end
    end
    if state.started then
        U.Stop()
        return
    end
    -- the mounted speed is read again from the Riding skill and the worn gear (the flights the route picks depend on it): the route shown is made again only
    -- when the speed is not the one it was made with, else it is used as shown
    local before = F.Route.Speed()
    local speed, _, speedText = F.Route.CheckSpeed()
    if speed ~= before then state.cache = nil end
    local plan = U.CachedPlan()
    if #plan.steps == 0 then F.Print("route: could not start: no writ is ready to hand in (the writ and its goods must be in your bags or the mailbox)."); return end
    Chat("travel speed: " .. speedText)
    state.cache = nil
    state.route, state.started, state.pinned, state.openMap, state.base, state.finished = plan, true, nil, not (F.db and F.db.openMapAtStart == false), LuckTotal(), nil
    state.startedAt, state.finishedAt, state.eta = U.Now(), nil, nil
    state.planKey = MaterialKey()
    ForgetLastRun()
    Save()
    U.Refresh()
    if F.MissingUI.Count(U.Missing()) > 0 then F.MissingUI.Show() end   -- (a writ carried without its goods is not in this route: say so and offer to buy)
end

-- At login (a /reload or a relog): a route that was started and not stopped is taken up again, the same steps in the same order. The steps are
-- built from the saved writs (the data is the addon's own); the window is built too, so that the once-a-second look at the leg runs with it closed.
function U.Restore()
    if state.started or state.restored then return false end
    local char = F.Luck and F.Luck.Char and F.Luck.Char() or nil
    if not char then return false end
    state.restored = true
    local saved = char.route
    if type(saved) ~= "table" or type(saved.quests) ~= "table" then return false end
    local byQuest = {}
    for _, writ in ipairs(F.WRITS or {}) do byQuest[writ.quest] = writ end
    local gain = F.Reputation.Gainer()
    local steps, total, previous = {}, 0, nil
    for _, list in ipairs(saved.quests) do
        local writs = {}
        if type(list) == "table" then
            for _, quest in ipairs(list) do if byQuest[quest] then writs[#writs + 1] = byQuest[quest] end end
        end
        local stop = F.Route.Stops(writs)[1]
        local box = type(list) == "table" and list.mailbox
        if type(box) == "table" and F.Number(box.map) and F.Number(box.x) and F.Number(box.y) then   -- a mailbox step
            local fetch = {}
            for _, quest in ipairs(type(list.fetch) == "table" and list.fetch or {}) do if byQuest[quest] then fetch[#fetch + 1] = byQuest[quest] end end
            stop = { key = "mailbox:" .. #steps + 1 .. ":" .. box.map .. ":" .. box.x .. ":" .. box.y, mailbox = true, npc = "Mailbox",
                zone = F.String(box.zone) and box.zone or nil, continent = F.String(box.continent) and box.continent or nil,
                map = box.map, x = box.x, y = box.y, writs = {}, fetch = fetch, slots = 0 }
            for _, writ in ipairs(fetch) do stop.slots = stop.slots + 1 + #writ.goods end
            steps[#steps + 1] = { stop = stop, points = 0 }
            previous = stop.continent or previous
            stop = nil
        end
        local home = type(list) == "table" and list.hearth
        local function TeleportEntry(id)
            for _, entry in ipairs(F.TELEPORTS or {}) do if entry.id == id then return entry end end
        end
        local vendor = type(list) == "table" and list.vendor
        if vendor ~= nil then   -- a step that buys the runes of a teleport
            local rune = F.TELEPORT_RUNE
            if type(vendor) ~= "table" or not F.Number(vendor.map) or not F.Number(vendor.x) or not F.Number(vendor.y) or not rune or vendor.id ~= rune.id
                or not F.Integer(vendor.qty, 1, 1000) or not F.Integer(vendor.total, 1, 1000) then
                F.Print("saved route has an invalid purchase step: route not resumed; Start makes a new route.")
                return false
            end
            stop = { key = "vendor:" .. #steps + 1 .. ":" .. rune.id, vendor = true, npc = "Buy " .. vendor.qty .. " " .. rune.name,
                buy = { id = rune.id, name = rune.name, qty = vendor.qty, total = vendor.total },
                town = F.String(vendor.town) and vendor.town or nil, zone = F.String(vendor.zone) and vendor.zone or nil, continent = F.String(vendor.continent) and vendor.continent or nil,
                map = vendor.map, x = vendor.x, y = vendor.y, writs = {}, bought = vendor.bought == true }
            steps[#steps + 1] = { stop = stop, points = 0, crossing = previous and stop.continent and previous ~= stop.continent and stop.continent or nil }
            previous = stop.continent or previous
            stop = nil
        end
        local entry = type(home) == "table" and home.teleport == true and TeleportEntry(home.sourceId) or nil
        if home ~= nil and (type(home) ~= "table" or not F.Number(home.map) or not F.Number(home.x) or not F.Number(home.y)
            or not (entry or (home.source == "item" and home.sourceId == F.Hearth.ITEM) or (home.source == "spell" and home.sourceId == F.Hearth.SPELL))
            or not F.String(home.sourceName) or home.sourceName == "") then
            F.Print("saved route has an invalid trip home: route not resumed; Start makes a new route.")
            return false
        end
        if type(home) == "table" and F.Number(home.map) and F.Number(home.x) and F.Number(home.y) and (home.source == "item" or home.source == "spell") then   -- a Hearthstone step
            local actionName = entry and home.sourceName or F.Hearth.NameOf(home.source)
            stop = { key = "hearth:" .. #steps + 1 .. ":" .. home.map .. ":" .. home.x .. ":" .. home.y, hearth = true, npc = actionName, teleport = entry and true or nil, rune = entry and entry.rune == true or nil,
                source = home.source, sourceId = home.sourceId, sourceName = actionName,
                town = F.String(home.town) and home.town or nil, zone = F.String(home.zone) and home.zone or nil, continent = F.String(home.continent) and home.continent or nil,
                map = home.map, x = home.x, y = home.y, writs = {}, homeDone = home.done == true,
                homeLow = (F.Number(home.low) and home.low >= 0) and home.low or nil }
            steps[#steps + 1] = { stop = stop, points = 0, crossing = previous and stop.continent and previous ~= stop.continent and stop.continent or nil }
            previous = stop.continent or previous
            stop = nil
        end
        if stop then
            local points = 0
            for _, writ in ipairs(stop.writs) do points = points + (gain and gain(writ.rep) or writ.rep) end
            total = total + points
            local crossing = previous and stop.continent and previous ~= stop.continent and stop.continent or nil
            previous = stop.continent or previous
            steps[#steps + 1] = { stop = stop, points = points, crossing = crossing }
        end
    end
    if #steps == 0 then char.route = nil; return false end
    local base = {}
    for _, key in ipairs({ "n", "s", "g", "o" }) do
        local value = type(saved.base) == "table" and saved.base[key] or nil
        base[key] = F.Number(value) and value or 0
    end
    state.route = { steps = steps, unknown = F.Integer(saved.unknown, 0, 1000) and saved.unknown or 0, points = total, world = saved.world == true }
    state.started, state.pinned, state.openMap, state.base = true, nil, false, base
    state.finished = saved.finished == true or nil
    state.startedAt = F.Number(saved.startedAt) and saved.startedAt or nil
    state.finishedAt = F.Number(saved.finishedAt) and saved.finishedAt or nil
    state.eta = nil
    state.planKey = MaterialKey()
    U.Frame()
    state.restoring = true
    U.Refresh()
    state.restoring = nil
    if not state.started then return true end   -- (it was finished and has ended: nothing is resumed)
    Chat("route resumed (" .. #steps .. " step(s)). Stop ends it.")
    return true
end

function U.RestoreSoon()
    local function Run()
        U.Restore()
        if not state.started and not state.restored and type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then
            _G.C_Timer.After(3, Run)
        end
    end
    if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then _G.C_Timer.After(3, Run) else Run() end
end

local function Build()
    frame = CreateFrame("Frame", "DeffarCraftsmansWritRouteFrame", UIParent)
    frame:SetSize(WIDTH, 120)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:Hide()
    W.Box(frame, { 0, 0, 0, 0.92 }, { 0.20, 0.20, 0.20 })
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "DeffarCraftsmansWritRouteFrame" end
    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", 34, 0)
    handle:SetPoint("TOPRIGHT", -100, 0)
    handle:SetHeight(W.HANDLE_H)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    -- (the secure Accept button is taken away while the window is dragged and put back at the end; not dragged in combat: it could not follow)
    handle:SetScript("OnDragStart", function()
        if InCombat() then return end
        F.Pointer.Pause(frame.use)
        frame:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        F.Pointer.Resume(frame.use)
    end)

    -- the way back to the main window: the return arrow at the top left, the same bars as the Luck window's (LuckUI.lua)
    local back = W.MakeButton(frame, "", 22, 18)
    back:SetPoint("TOPLEFT", 8, -6)
    back.bars = {}
    local function Bar(x, y, w, h)
        local bar = back:CreateTexture(nil, "OVERLAY")
        bar:SetSize(w, h)
        bar:SetPoint("TOPLEFT", back, "TOPLEFT", 4 + x, -(3 + y))
        W.Color(bar, TEXT)
        back.bars[#back.bars + 1] = bar
    end
    Bar(0, 2, 2, 2); Bar(2, 1, 1, 4); Bar(3, 0, 1, 6)
    Bar(4, 2, 9, 2)
    Bar(11, 2, 2, 8)
    Bar(5, 8, 8, 2)
    local function Tint(color) for _, bar in ipairs(back.bars) do W.Color(bar, color) end end
    back:SetScript("OnClick", function() U.Back() end)
    back:HookScript("OnEnter", function(self) Tint(GOLD); W.ShowTip(self, TIP_BACK) end)
    back:HookScript("OnLeave", function() Tint(TEXT); if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    frame.back = back
    local title = W.Text(frame, "GameFontNormal", GOLD)
    title:SetPoint("TOPLEFT", 36, -10)
    title:SetText("Route")
    local close = W.MakeButton(frame, "X", 22, 18)
    W.CloseStyle(close)
    frame.close = close
    close:SetPoint("TOPRIGHT", -8, -6)
    close:SetScript("OnClick", function() frame:Hide() end)   -- (a started route goes on)
    local start = W.MakeButton(frame, "Start", 54, 18)
    start:SetPoint("TOPRIGHT", close, "TOPLEFT", -6, 0)
    start:SetScript("OnClick", function()   -- (a fault is said in chat, not left to the game's error display, which is often off)
        local ok, why = pcall(U.StartStop)
        if not ok then F.Print("route: could not start (" .. tostring(why) .. "). Please send this line.") end
    end)
    start:HookScript("OnEnter", function(self)
        if type(GameTooltip) == "table" then
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            S.Title(GameTooltip, state.started and "Stop" or "Start")
            S.Hint(GameTooltip, state.started and "Click: End this route" or "Click: Lock this route and begin")
            GameTooltip:Show()
        end
    end)
    start:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    start:Hide()
    frame.start = start
    -- the Missing button, left of Start: shown while a writ is carried whose goods are not (the list and the buy buttons are MissingUI.lua)
    local missing = W.MakeButton(frame, "Missing", 84, 18)
    missing.accent = GOLD
    missing:SetPoint("TOPRIGHT", start, "TOPLEFT", -6, 0)
    missing:SetScript("OnClick", function() F.MissingUI.Show() end)
    missing:HookScript("OnEnter", function(self)
        if type(GameTooltip) == "table" then
            if not F.TipOwner(self, "ANCHOR_RIGHT") then return end
            GameTooltip:ClearLines()
            S.Title(GameTooltip, "Missing items")
            S.Line(GameTooltip, "Left out", "goods not carried")
            S.Hint(GameTooltip, "Click: List them and buy")
            GameTooltip:Show()
        end
    end)
    missing:HookScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
    missing:Hide()
    frame.missing = missing
    -- the summary box: the title, then four rows of a label at the left and a figure at the right, all inside a box of a fixed width
    local box = CreateFrame("Frame", nil, frame)
    box:SetSize(BOX_W, BOX_PAD * 2 + BOX_ROWS * LINE_H)
    W.Box(box, { 0.05, 0.05, 0.06, 0.95 }, { 0.28, 0.28, 0.30 })
    local caption = W.Text(box, nil, GOLD)
    caption:SetPoint("TOPLEFT", box, "TOPLEFT", BOX_PAD, -BOX_PAD)
    caption:SetText("Summary")
    box.caption = caption
    box.labels, box.values = {}, {}
    for index = 1, BOX_ROWS - 1 do
        local row = -(BOX_PAD + index * LINE_H)
        local label = W.Text(box, nil, GREY)
        label:SetPoint("TOPLEFT", box, "TOPLEFT", BOX_PAD, row)
        label:SetWidth(BOX_LABEL_W)
        if F.Has(label, "SetWordWrap") then label:SetWordWrap(false) end
        local value = W.Text(box, nil, TEXT, "RIGHT")
        value:SetPoint("TOPRIGHT", box, "TOPRIGHT", -BOX_PAD, row)
        value:SetWidth(BOX_W - 2 * BOX_PAD - BOX_LABEL_W)
        box.labels[index], box.values[index] = label, value
    end
    box:Hide()
    frame.summary = box
    frame.head = {}
    for key, text in pairs({ zone = "Zone", npc = "NPC", coord = "Coords", rep = "Rep" }) do
        frame.head[key] = W.Text(frame, nil, GREY, key == "rep" and "RIGHT" or nil)
        frame.head[key]:SetText(text)
        frame.head[key]:Hide()
    end
    -- the pager under the steps (as the other windows': < > and the page, the mouse wheel turns it)
    local function Turn(delta)
        local pages = state.pages or 1
        local target = (state.page or 1) + delta
        if target >= 1 and target <= pages then state.page = target; U.Refresh() end
    end
    frame.pager = { prev = W.MakeButton(frame, "<", 28, 18), next = W.MakeButton(frame, ">", 28, 18), text = W.Text(frame, nil, GREY) }
    frame.pager.prev:SetScript("OnClick", function() Turn(-1) end)
    frame.pager.next:SetScript("OnClick", function() Turn(1) end)
    for _, part in pairs(frame.pager) do part:Hide() end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) Turn(delta > 0 and -1 or 1) end)
    frame.calc = W.Text(frame, nil, GREY)
    frame.calc:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -TOP)
    frame.calc:SetText("Calculating route...")
    frame.calc:Hide()
    frame.note = W.Text(frame, nil, GREY)
    frame.note:SetWordWrap(true)
    frame.note:SetJustifyV("TOP")
    frame:SetScript("OnShow", function() U.Refresh() end)
    F.UI.Track("route", frame)
    -- the ticker: a started route looks at its leg again once a second, with the window open or not
    local ticker, since = CreateFrame("Frame"), 0
    ticker:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 1 then return end
        since = 0
        -- a map call that refuses must not throw from the ticker every second: said once, the route goes on at the next look
        local ok, why = pcall(U.Retarget)
        if not ok and not U.warned then
            U.warned = true
            F.Print("route: could not follow the stop (" .. tostring(why) .. ").")
        end
    end)
end

function U.Frame()
    if not frame then Build() end
    return frame
end

function U.IsShown() return frame ~= nil and frame:IsShown() end

-- The place of a hand-in zone among the zones of the route (1 for the first zone it visits, 2 for the next ...): the number that picks the zone's colour
-- (`Style.ZoneColour`), the same colour in the mail window's list and on the step line of an item tooltip. nil when there is no route to count by.
function U.ZoneIndex(name)
    local plan = (state.started and state.route) or (state.cache and state.cache.plan) or state.plan
    if not (plan and F.String(name)) then return nil end
    local seen, count = {}, 0
    for _, step in ipairs(plan.steps) do
        local zone = step.stop.zone
        if zone and not step.stop.mailbox and not step.stop.hearth and not seen[zone] then
            count = count + 1
            seen[zone] = count
        end
    end
    return seen[name]
end

-- The steps of the route (the numbers of its list) that hand in a writ with this item, the writ's document or one of its goods; steps already done are left
-- out. Empty when no route is shown or running. `plan` is for the tests.
function U.StepsOf(itemId, plan)
    local steps = {}
    plan = plan or (state.started and state.route) or state.plan
    if not (F.Integer(itemId, 1, 2147483647) and plan) then return steps end
    for index, step in ipairs(plan.steps) do
        if not (state.done and state.done[index]) then
            local found = false
            for _, writ in ipairs(step.stop.writs or {}) do
                if writ.doc == itemId then found = true end
                for _, good in ipairs(writ.goods or {}) do if good.id == itemId then found = true end end
            end
            if found then steps[#steps + 1] = index end
        end
    end
    return steps
end

-- A line on the game's item tooltip for an item of a writ in the route: "Writ route   Step: 14" (the first steps, up to three). Off with the Hover tips switch.
local function AddStepLine(tooltip, data)
    if tooltip ~= _G.GameTooltip and tooltip ~= _G.ItemRefTooltip then return end
    if F.db and F.db.hoverTips == false then return end
    local id = data and F.Integer(data.id, 1, 2147483647) and data.id or nil
    if not id and F.Has(tooltip, "GetItem") then
        local _, link = tooltip:GetItem()
        id = F.String(link) and tonumber(link:match("item:(%d+)")) or nil
    end
    local steps = U.StepsOf(id)
    if #steps == 0 then return end
    -- each step in the colour of its zone, as the mail window's list colours that zone
    local plan = (state.started and state.route) or (state.cache and state.cache.plan) or state.plan
    local shown = {}
    for index = 1, math.min(3, #steps) do
        local zoneIndex = plan and plan.steps[steps[index]] and U.ZoneIndex(plan.steps[steps[index]].stop.zone)
        local text = (index == 1 and "Step: " or "") .. tostring(steps[index])
        shown[index] = zoneIndex and F.Style.Paint(F.Style.ZoneCode(zoneIndex), text) or text
    end
    tooltip:AddDoubleLine("Writ route", table.concat(shown, ", ") .. (#steps > 3 and ", ..." or ""), 0.6, 0.6, 0.6, 1, 1, 1)
end
U.AddStepLine = AddStepLine

-- Called once at login: the item tooltips of the game get the step line (TooltipDataProcessor on this client, else the old OnTooltipSetItem script).
function U.HookTooltips()
    if U.tipHooked then return end
    U.tipHooked = true
    local processor, kinds = _G.TooltipDataProcessor, _G.Enum and _G.Enum.TooltipDataType
    if type(processor) == "table" and F.Has(processor, "AddTooltipPostCall") and kinds and kinds.Item then
        processor.AddTooltipPostCall(kinds.Item, function(tooltip, data) pcall(AddStepLine, tooltip, data) end)
    elseif type(_G.GameTooltip) == "table" and F.Has(_G.GameTooltip, "HookScript") then
        _G.GameTooltip:HookScript("OnTooltipSetItem", function(tooltip) pcall(AddStepLine, tooltip) end)
    end
end

-- The window is out of the way in combat: hidden when combat starts and shown again when it ends (only if it was open). The secure Accept button is its own
-- frame (Pointer.lua) and cannot be hidden in combat: it catches up with the window after combat.
function U.OnCombatStart()
    if frame and frame:IsShown() then
        state.hidByCombat = true
        frame:Hide()
    end
end

function U.OnCombatEnd()
    if not state.hidByCombat then return end
    state.hidByCombat = nil
    if frame and not frame:IsShown() then frame:Show() end
end

-- The main window's Route button: that window hides and this one opens with its top left exactly where the main window's was. Not saved. A started
-- route is shown as it is (with its summary), a finished one until Stop.
function U.OpenFrom(main)
    if InCombat() then F.Print("the route window opens after combat."); return end
    U.Frame()
    local left = main and main:GetLeft()
    local top = main and main:GetTop()
    if main then main:Hide() end
    state.openMap = false
    frame:Show()
    frame:ClearAllPoints()
    if F.Number(left) and F.Number(top) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    F.Pointer.SyncSoon()   -- shown before it was placed: the secure button is put where the window finally is
end

-- The Route button under the arrow: opens the window (over the main one when that is open), or closes it again.
function U.Toggle()
    if U.IsShown() then
        frame:Hide()
        state.hidByCombat = nil
        return
    end
    if InCombat() then F.Print("the route window opens after combat."); return end
    local main = F.UI.Frame and F.UI.Frame()
    if main and not main:IsShown() then main = nil end
    U.OpenFrom(main)
end

-- The back arrow: this window closes (a started route goes on) and the main window opens with its top left where this one's was.
function U.Back()
    local left = frame and frame:GetLeft()
    local top = frame and frame:GetTop()
    if frame then frame:Hide() end
    if type(GameTooltip) == "table" then GameTooltip:Hide() end
    F.UI.ShowAt(left, top)
end
