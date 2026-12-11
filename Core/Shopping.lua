-- Deffar Craftsman's Writ: the [A] / [T] button on a row searches the auction house for the writ document and the goods it asks for.
-- Auctionator: one shopping list (CreateShoppingList(caller, name, searchStrings) with ConvertToSearchString(caller, { searchString, isExact,
-- quantity }), Auctionator\Source\API\v1\ShoppingLists.lua, FOR-0178), the Shopping tab shown first and the search started with the event its own
-- Search button fires (FOR-0187: these are Auctionator internals, each piece checked and a missing one skipped). TSM: the filter
-- "<name>/exact/x<n>;..." typed into its Browse box (Prices.lua TSMTypeAndSearch), or one item linked per press when that fails.
-- The buying stays with the player: this addon never confirms a purchase.
local _, F = ...
local Sh = {}
F.Shopping = Sh

Sh.LIST_PREFIX = "Craftsman's Writ - "
Sh.tsmCursor = {}   -- [quest id] = the item the next [T] press links when the box cannot be typed into

local function AuctionatorAPI()
    local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    if type(api) == "table" and type(api.CreateShoppingList) == "function" then return api end
    return nil
end

function Sh.Available()
    return AuctionatorAPI() ~= nil
end

-- What to search for a writ: the document first (one), then the goods with their quantities. { { id, name, need } }.
-- A Waylaid Crate row (Crates.lua) is a search entry of its own: it carries its `terms`, a `listName` and a `key`.
function Sh.Terms(writ)
    if writ.terms then return writ.terms end
    local list = { { id = writ.doc, name = F.ItemName(writ.doc, writ.docName), need = 1 } }
    for _, entry in ipairs(writ.goods) do
        list[#list + 1] = { id = entry.id, name = F.ItemName(entry.id, entry.name), need = entry.qty }
    end
    return list
end

local function SearchString(api, name, quantity)
    if type(api.ConvertToSearchString) == "function" then
        local ok, text = pcall(api.ConvertToSearchString, F.CALLER, { searchString = name, isExact = true, quantity = quantity })
        if ok and F.String(text) and text ~= "" then return text end
    end
    return '"' .. name .. '"'
end

-- Deletes the lists this addon made earlier except `keep`, so each press leaves one list instead of one per writ (the list manager is an
-- Auctionator internal, FOR-0187: every piece is checked, and a failure leaves the old lists as they were). Returns how many were deleted.
function Sh.ClearOldLists(keep)
    local manager = type(_G.Auctionator) == "table" and type(_G.Auctionator.Shopping) == "table" and _G.Auctionator.Shopping.ListManager or nil
    if not (type(manager) == "table" and F.Has(manager, "GetCount") and F.Has(manager, "GetByIndex") and F.Has(manager, "Delete")) then return 0 end
    local names = {}
    for index = 1, manager:GetCount() do
        local ok, list = pcall(manager.GetByIndex, manager, index)
        local name = ok and type(list) == "table" and F.Has(list, "GetName") and list:GetName() or nil
        if F.String(name) and name ~= keep and name:sub(1, #Sh.LIST_PREFIX) == Sh.LIST_PREFIX then names[#names + 1] = name end
    end
    local deleted = 0
    for _, name in ipairs(names) do
        if pcall(manager.Delete, manager, name) then deleted = deleted + 1 end
    end
    return deleted
end

local SHOPPING_TAB = "AuctionatorTabs_Shopping"
local busSource = {}

local function AtAuctionHouse()
    local window = _G.AuctionHouseFrame
    return type(window) == "table" and F.Has(window, "IsShown") and window:IsShown() == true
end

-- Shows Auctionator's Shopping tab when the auction house is open and another tab is showing (its Shopping frame only listens for a new list
-- while it is showing, FOR-0187). True when it is showing after.
function Sh.ShowShoppingTab()
    if not AtAuctionHouse() then return false end
    local shopping = _G.AuctionatorShoppingFrame
    if type(shopping) == "table" and F.Has(shopping, "IsShown") and shopping:IsShown() then return true end
    local stub = _G.LibStub   -- (a TABLE in the game, callable through its metatable: ask it with :GetLibrary)
    local lib = (type(stub) == "table" or type(stub) == "function") and F.Has(stub, "GetLibrary") and stub:GetLibrary("LibAHTab-1-0", true) or nil
    if F.Has(lib, "DoesIDExist") and F.Has(lib, "SetSelected") and lib:DoesIDExist(SHOPPING_TAB) then
        lib:SetSelected(SHOPPING_TAB)
        return true
    end
    local button = _G[SHOPPING_TAB]
    if type(button) == "table" and F.Has(button, "Click") then
        button:Click()
        return true
    end
    return false
end

-- Asks Auctionator to search the list called `name`. True when the request was sent.
function Sh.SearchList(name)
    if not AtAuctionHouse() then return false end
    local auctionator = _G.Auctionator
    local shopping = type(auctionator) == "table" and auctionator.Shopping or nil
    local events = type(shopping) == "table" and shopping.Tab and shopping.Tab.Events or nil
    local manager = type(shopping) == "table" and shopping.ListManager or nil
    local bus = type(auctionator) == "table" and auctionator.EventBus or nil
    if not (type(events) == "table" and events.ListSearchRequested and F.Has(manager, "GetByName")
        and F.Has(bus, "RegisterSource") and F.Has(bus, "Fire") and F.Has(bus, "UnregisterSource")) then return false end
    local list = manager:GetByName(name)
    if not list then return false end
    bus:RegisterSource(busSource, "DeffarCraftsmansWrit")
    bus:Fire(busSource, events.ListSearchRequested, list)
    bus:UnregisterSource(busSource)
    return true
end

-- The [A] press: one Auctionator list for the writ. Returns the number of search terms, or nil when no list could be made.
function Sh.SendList(writ)
    local api = AuctionatorAPI()
    if not api then
        F.Print("Auctionator is not loaded, or is too old to take shopping lists.")
        return nil
    end
    local terms, shown = {}, {}
    for _, entry in ipairs(Sh.Terms(writ)) do
        terms[#terms + 1] = SearchString(api, entry.name, entry.need)
        shown[#shown + 1] = F.ItemLink(entry.id, entry.name) .. (entry.need > 1 and (" x" .. entry.need) or "")
    end
    local listName = Sh.LIST_PREFIX .. (writ.listName or F.ItemName(F.Calc.Main(writ).id, F.Calc.Main(writ).name))
    local auto = not (F.db and F.db.autoSearch == false)
    if auto and not Sh.ShowShoppingTab() and AtAuctionHouse() and not Sh.tabWarned then
        Sh.tabWarned = true   -- said once per session, so a missing piece is never a silent failure
        F.Print("could not switch Auctionator to its Shopping tab: open it and pick the list yourself.")
    end
    Sh.ClearOldLists(listName)
    local ok, problem = pcall(api.CreateShoppingList, F.CALLER, listName, terms)
    if not ok then
        F.Print("Auctionator did not accept the list: " .. tostring(problem))
        return nil
    end
    if auto then Sh.SearchList(listName) end
    F.Print("search list: " .. table.concat(shown, ", "))
    return #terms
end

-- The [T] press: the writ and its goods in one TSM Browse search. Returns true when a search was started.
function Sh.TSMSearch(writ)
    if not F.Prices.TSMAuctionVisible() then
        F.Print("open TSM's auction window on its Browse tab first (it does the searching).")
        return false
    end
    local list = Sh.Terms(writ)
    local parts, shown = {}, {}
    for _, entry in ipairs(list) do
        parts[#parts + 1] = entry.name .. "/exact/x" .. entry.need
        shown[#shown + 1] = F.ItemLink(entry.id, entry.name) .. (entry.need > 1 and (" x" .. entry.need) or "")
    end
    local function Typed()
        local ok, done, why = pcall(F.Prices.TSMTypeAndSearch, table.concat(parts, ";"))
        if not ok then return false, tostring(done) end
        return done, why
    end
    local done, why = Typed()
    if not done then   -- on the results page: Exit Scan goes back to the search page, then try again
        local ok, back = pcall(F.Prices.TSMExitScanButton)
        if ok and back and type(back.Click) == "function" then
            pcall(back.Click, back)
            done, why = Typed()
        end
    end
    if done then
        F.Print("TSM: " .. table.concat(shown, ", "))
        return true
    end
    Sh.tsmWhy = why   -- (/dcw tsmfind says it)
    -- linked: one item per press (TSM turns a linked item into a search when no chat box takes it)
    if type(ChatEdit_GetActiveWindow) == "function" and ChatEdit_GetActiveWindow() ~= nil then
        F.Print("close the chat box first: a linked item goes into it, not into the search.")
        return false
    end
    local key = writ.quest or writ.key
    local index = Sh.tsmCursor[key] or 1
    if index > #list then index = 1 end
    local entry = list[index]
    local link = F.ItemLink(entry.id, entry.name)
    if not link:find("|Hitem:", 1, true) then
        F.Print(entry.name .. ": the game has not loaded the item yet, press again in a moment.")
        return false
    end
    if type(ChatEdit_InsertLink) ~= "function" then
        F.Print("this client has no ChatEdit_InsertLink, so TSM cannot be asked to search.")
        return false
    end
    Sh.tsmCursor[key] = index + 1
    ChatEdit_InsertLink(link)
    F.Print(string.format("TSM %d/%d: %s - buy %d. Or type: %s/exact/x%d", index, #list, link, entry.need, entry.name, entry.need)
        .. (Sh.tsmWhy and (" (typing into TSM failed: " .. tostring(Sh.tsmWhy) .. ")") or ""))
    return true
end

-- The press of a row's A or T button. With TSM as the price source the T search runs (TSM's own window is brought up first when the game's is
-- showing); otherwise Auctionator's list is made (the game's window is brought back first when TSM's is on top of it).
function Sh.Search(writ)
    if #Sh.Terms(writ) == 0 then
        F.Print("the required items are already held: nothing to buy.")
        return false
    end
    if F.Depth and F.Depth.Watch then F.Depth.Watch() end   -- (the price the search finds shows in the windows as soon as it is known)
    local function After(fn)   -- (TSM builds its window a moment after its tab is clicked)
        if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(0.6, fn) else fn() end
    end
    local tsmOpen = F.Prices.TSMAuctionVisible()
    if F.Prices.Addon() == "tsm" then
        if tsmOpen then
            Sh.TSMSearch(writ)
            return
        end
        if F.Prices.AuctionHouseOpen() and F.Prices.TSMShowWindow() then
            After(function() Sh.TSMSearch(writ) end)
            return
        end
    end
    local cannot = F.Prices.CannotShop()
    if cannot and not Sh.Available() then
        F.Print(cannot .. ": open TSM's auction window and press T again to search there.")
        return
    end
    if tsmOpen and Sh.Available() and F.Prices.TSMShowDefaultUI() then
        After(function() Sh.SendList(writ) end)
        return
    end
    Sh.SendList(writ)
end
