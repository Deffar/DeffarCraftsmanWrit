-- Deffar Craftsman's Writ: the guide. The golden "?" left of the settings gear (both windows) opens a small window with the steps to follow, in order and in a few
-- words each, grouped under headings (G.STEPS: a group is { heading = "Name", step, step, ... }, a group without a heading is only steps; a [Name] in a step is a button or a tab and is shown in gold). The window is
-- a notice popup in the style of Deffar Profession Profit's "what's new" (Settings\WhatsNew.lua): the addon's window background, draggable by its top, the earthy
-- red X, a Close button, Escape closes it. It is also the "what's new" of the first release: after the first start of a version listed in G.NEW_IN it comes up once
-- on its own (G.MaybeShow, a few seconds after login, never in combat) with its title the addon's name and the version and a "Never show again" check box; the
-- Settings window's Display > Messages > "What's new after an update" turns it back on and /dcw new shows it at any time.
local _, F = ...
local G = {}
F.Guide = G

-- The versions whose news is this guide (a version with no entry shows nothing after the update).
G.NEW_IN = { ["0.1.0"] = true, ["0.1.1"] = true, ["0.1.2"] = true, ["0.1.3"] = true, ["0.1.4"] = true, ["0.1.5"] = true, ["0.1.6"] = true }

G.STEPS = {
    { "Type /dcw or click the minimap button." },   -- (a group with no heading: the first step, above Buy)
    { heading = "Buy",
        "Scan the auction house with Auctionator.",
        "Press [A] on a writ and buy the writ and its items.",
        "Take the items from the mailbox.",
        "Mail the items to an alt-character.",
        "Return the mail to your character." },
    { heading = "Route",
        "Select the [Writs] tab (top right).",
        "Click the [Held] tab.",
        "Click [Route].",
        "Click [Start].",
        "Follow the arrow: accept the writ and hand it in.",
        "At a Mailbox step, take the writs from the mailbox." },
    { heading = "Luck",
        "Open the luck window with /dcw luck or the [L] button (top left)." },
}

local WIDTH, LEFT, TOP = 420, 16, 46
local win

local function Build()
    local W = F.UI and F.UI.W
    if not W or type(CreateFrame) ~= "function" then return nil end
    win = CreateFrame("Frame", "DeffarCraftsmansWritGuide", UIParent)
    win:Hide()
    win:SetSize(WIDTH, 300)
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    win:SetFrameStrata("FULLSCREEN_DIALOG")
    win:SetToplevel(true)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    W.Box(win, F.Style.Background().window, { 0.20, 0.20, 0.20 })
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "DeffarCraftsmansWritGuide" end
    local handle = CreateFrame("Frame", nil, win)
    handle:SetPoint("TOPLEFT", 0, 0)
    handle:SetPoint("TOPRIGHT", -34, 0)
    handle:SetHeight(30)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() win:StartMoving() end)
    handle:SetScript("OnDragStop", function() win:StopMovingOrSizing() end)
    win.title = W.Text(win, "GameFontNormalLarge", W.GOLD)
    win.title:SetPoint("TOPLEFT", win, "TOPLEFT", LEFT, -14)
    win.title:SetText("Craftsman's Writ: how to")
    win.lines = {}
    win.close = W.MakeButton(win, "X", 22, 18)
    W.CloseStyle(win.close)
    win.close:SetPoint("TOPRIGHT", -8, -6)
    win.close:SetScript("OnClick", function() win:Hide() end)
    win.okay = W.MakeButton(win, "Close", 90, 22)
    win.okay:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -14, 14)
    win.okay:SetScript("OnClick", function() win:Hide() end)
    -- (the first-run popup only) the hover says where it is turned back on
    local tip = { "Never show again", { "Ticked", "no popup after updates" }, { "Back on", "Settings, Display, Messages" }, { "Read it", "/dcw new" } }
    win.never = W.MakeCheck(win, "Never show again", tip, 130, function() G.SetNever(not (F.db and F.db.showWhatsNew == false)) end)
    win.never:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 14, 17)
    win.never:Hide()
    return win
end

-- The "Never show again" box: ticked, no popup comes after later updates; unticked, it comes back. The window stays open (Close closes it); the Settings window's
-- switch shows the same setting.
function G.SetNever(never)
    if not F.db then return end
    F.db.showWhatsNew = not never
    if win then win.never.mark:SetShown(never == true) end
    if F.Settings and F.Settings.Refresh then F.Settings.Refresh() end
    if never then F.Print("update notes are off. Turn them back on in the settings (Display > Messages), or type /dcw new to read them.") end
end

-- The text of a step: a [Name] in gold.
local function Paint(text)
    return (text:gsub("%[(.-)%]", F.Style.GOLDCODE .. "[%1]|r"))
end

-- Writes the steps into the window (a heading in sand, then the steps numbered on from the one before) and sizes the window to them.
local function Fill()
    local S = F.Style
    local y, number, index = TOP, 0, 0
    local function Line(text, x, font)
        index = index + 1
        local line = win.lines[index]
        if not line then
            line = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            line:SetJustifyH("LEFT")
            line:SetWordWrap(true)
            win.lines[index] = line
        end
        if line.SetFontObject then line:SetFontObject(font or "GameFontHighlight") end
        line:SetTextColor(1, 1, 1)
        line:SetWidth(WIDTH - x - LEFT)
        line:SetText(text)
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", win, "TOPLEFT", x, -y)
        line:Show()
        local height = line:GetStringHeight()
        y = y + math.max(14, F.Number(height) and height or 14) + 5
    end
    for group, entry in ipairs(G.STEPS) do
        if group > 1 then y = y + 8 end
        if entry.heading then Line(S.SAND .. entry.heading .. "|r", LEFT, "GameFontNormal") end
        for _, step in ipairs(entry) do
            number = number + 1
            Line(S.SAND .. number .. ".|r " .. Paint(step), LEFT + 10)
        end
    end
    for hidden = index + 1, #win.lines do win.lines[hidden]:Hide() end
    win:SetHeight(y + 48)
end

-- Opens the window: as the how-to (the "?"), or, with `news`, as the first-run popup (the version in the title, the "Never show again" box).
function G.Show(news)
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return nil end   -- (the window is not for a fight)
    if not win and not Build() then return nil end
    win.title:SetText(news and ("Craftsman's Writ " .. F.VERSION) or "Craftsman's Writ: how to")
    win.never:SetShown(news == true)
    if news then win.never.mark:SetShown(F.db ~= nil and F.db.showWhatsNew == false) end   -- (the box shows the saved setting)
    Fill()
    win:Show()
    if win.Raise then win:Raise() end
    return win
end

-- After the first start of a version with news: shown once (when the popup is on and the player is not in combat). Returns true when shown.
function G.MaybeShow()
    if not (F.db and F.db.showWhatsNew ~= false) then return false end
    if F.db.whatsNewSeen == F.VERSION or not G.NEW_IN[F.VERSION] then return false end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return false end
    F.db.whatsNewSeen = F.VERSION   -- (seen the moment it is shown: it does not come back after a reload)
    return G.Show(true) ~= nil
end

-- A few seconds after login (the game is still loading the first moments).
function G.Schedule()
    if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then _G.C_Timer.After(6, G.MaybeShow) end
end

-- The "?" opens the guide, a second click closes it.
function G.Toggle()
    if win and win:IsShown() then win:Hide(); return end
    G.Show()
end

function G.IsShown() return win ~= nil and win:IsShown() end
function G.Frame() return win end   -- (tests)

-- The golden "?" at the top right, left of the gear (Settings.lua), as Profession Profit's (Professions\RankUp.lua): a square 18 wide with a gold "?" at `x` from the
-- window's right edge. `make` is UI.lua's MakeButton, `showTip(owner, spec)` its tooltip shower.
function G.Attach(frame, make, showTip, x)
    local button = make(frame, "?", 18, 18)
    button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(x or 64), -6)
    button.accent = F.UI.W.GOLD   -- (the gold "?" stays gold under the pointer)
    F.UI.W.Paint(button)
    button:SetScript("OnClick", function() G.Toggle() end)
    button:HookScript("OnEnter", function(self) showTip(self, { "How to use it", { hint = "Click: open the guide." } }) end)
    button:HookScript("OnLeave", function() if type(_G.GameTooltip) == "table" then _G.GameTooltip:Hide() end end)
    frame.guideButton = button
    return button
end
