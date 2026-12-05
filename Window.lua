-- RocketAchievements | Window.lua
-- The main window, made as the Rocket Mount's (the user, 02/12/2026: *"tente deixar a aparencia dele mais semelhante ao
-- mount"*): the same size (920), the header with the counters at the right, the tabs on top, the list of cards
-- (List.lua) with its column headers and drawer, and the footer line (who, how many; a note) over "Report a problem".
-- And more information (the same day: *"falta informações gerais em cima, os pontos atuais e etc (...) tem mais dados
-- que podemos colocar"*), from the research of what achievement hunters ask for
-- (.release/pesquisa-conquistas-2026-12-02/jogadores-o-que-querem-ver.md):
--   Summary         the next milestone of points, what is easy now, the rewards still to earn by kind, the events, the
--                   ones nearly done, the latest earned, and the game's own summary categories with their bars
--   Where to start  every achievement still to earn, the most points for the least work first (Scan.lua's estimate)
--   Rewards         the same list, one kind of reward at a time (mounts, pets, titles, toys, decor, appearances)
--   Events          the world events of the calendar, now and in the next 30 days, each with its achievements
--   Following       what is followed live and its state (Live.lua)
--   Settings        the switches
-- Preview approved by the user on 02/12: mockup/PREVIA Rocket Achievements v2 - *.png (mockup/scripts/rach_v2.py).
local ADDON, ns = ...
local L = ns.L
local S = ns.Style

local WINDOW_W = 920                         -- the Rocket Mount's: its list (910) is what the card art is made for
local DONATE_ROW = ns.DONATE_ROW or 22
local WINDOW_H = 660 + DONATE_ROW
local EDGE = 12
local TABS_Y = -68                           -- the Mount's CONTROLS_Y: the tabs' row under the header
local CONTROLS_Y = -100                      -- the row of each tab's own controls (search, filter, kinds, events)
local HEADERS_Y = -132                       -- the list's column headers
local FOOTER = 26 + DONATE_ROW               -- the Mount's footer: the status line over "Report a problem"
local COUNTER_Y, COUNTER_H, COUNTER_PAD, COUNTER_GAP = -28, 22, 10, 8
local SEARCH_W = 220
local X0 = 16                                -- the Summary's margin
local window

local REWARD_KINDS = { "mount", "pet", "title", "toy", "decor", "appearance" }
local function RewardName(kind)
    local names = {   -- the game's own words (GlobalStrings), in the player's language
        mount = ns.G("MOUNTS", "Mounts"), pet = ns.G("PETS", "Pets"), title = ns.G("PAPERDOLL_SIDEBAR_TITLES", "Titles"),
        toy = ns.G("TOY_BOX", "Toy Box"), decor = ns.G("HOUSING_ITEM_TOAST_TYPE_DECOR", "Decor"),
        appearance = ns.G("APPEARANCE_LABEL", "Appearance"), customization = L["Customization"],
        item = ns.G("ENCOUNTER_JOURNAL_ITEM", "Item"), other = ns.G("OTHER", "Other"),
    }
    return names[kind] or kind
end
ns.RewardName = RewardName

-- the list's filter (Where to start), kept for the session
local filter = { reward = nil, hideEvents = true, text = "" }
local rewardKind = "mount"     -- the Rewards tab's kind
local eventCat                 -- the Events tab's category

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function Fmt(n) return n and BreakUpLargeNumbers(n) or "?" end

--------------------------------------------------------------------------------
-- The header's counters (the Mount's boxes: label gold at the left, value white at the right, each its own size)
--------------------------------------------------------------------------------
local function Counter(head, label, tip)
    local c = CreateFrame("Frame", nil, head)
    c:SetSize(130, COUNTER_H)
    c.bg = S.Slice(c, "RocketField.png", 8, 0, "BACKGROUND", -7)
    c.value = Text(c, "GameFontHighlightSmall", "RIGHT")
    c.value:SetPoint("RIGHT", -COUNTER_PAD, 0)
    c.label = Text(c, "GameFontNormalSmall")
    c.label:SetPoint("LEFT", COUNTER_PAD, 0)
    c.label:SetText(label)
    c:EnableMouse(true)
    c:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip_SetTitle(GameTooltip, label)
        GameTooltip_AddNormalLine(GameTooltip, tip, true)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", GameTooltip_Hide)
    return c
end

local function LayCounters()
    local right
    for _, c in ipairs(window.counters) do
        local lw = tonumber(c.label:GetStringWidth()) or 0
        local vw = tonumber(c.value:GetStringWidth()) or 0
        c:SetWidth(math.ceil(COUNTER_PAD + lw + 16 + vw + COUNTER_PAD))
        c:ClearAllPoints()
        if right then
            c:SetPoint("TOPRIGHT", right, "TOPLEFT", -COUNTER_GAP, 0)
        else
            c:SetPoint("TOPRIGHT", window, "TOPRIGHT", -EDGE - 24, COUNTER_Y)
        end
        right = c
    end
end

local function UpdateCounters()
    local acc = ns.Summary.AccountPoints()
    local done, total = ns.Summary.Completed()
    window.cDone.value:SetText(done and (Fmt(done) .. " / " .. Fmt(total)) or "?")
    local char = ns.Scan.CharPoints()
    window.cChar.value:SetText(char and Fmt(char) or "-")
    window.cAccount.value:SetText(Fmt(acc))
    LayCounters()
end

--------------------------------------------------------------------------------
-- The bar of the game's achievement summary (AchievementFrameSummaryCategoryTemplate, Blizzard_AchievementUI.xml):
-- its frame cut from UI-Achievement-Header, the green fill of UI-Character-Skills-Bar, the label gold at the left and
-- the count white at the right. Made of the same files here (the template lives in a window that loads on demand).
--------------------------------------------------------------------------------
local HEADER_FILE = "Interface\\AchievementFrame\\UI-Achievement-Header"
local function GameBar(parent, w)
    local b = CreateFrame("StatusBar", nil, parent)
    b:SetSize(w, 21)
    b:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
    b:SetStatusBarColor(0, 1, 0)
    b:SetMinMaxValues(0, 1)
    local fill = b:GetStatusBarTexture()
    if fill and fill.SetDrawLayer then fill:SetDrawLayer("BORDER") end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetColorTexture(0, 0, 0, 0.5)
    b.bg:SetPoint("TOPLEFT", 0, -3)
    b.bg:SetPoint("BOTTOMRIGHT", 0, 3)
    local l = b:CreateTexture(nil, "OVERLAY")
    l:SetTexture(HEADER_FILE)
    l:SetSize(32, 48)
    l:SetPoint("TOPLEFT", -15, 16)
    l:SetTexCoord(0.423828125, 0.486, 0.56640625, 0.75)
    local r = b:CreateTexture(nil, "OVERLAY")
    r:SetTexture(HEADER_FILE)
    r:SetSize(32, 48)
    r:SetPoint("TOPRIGHT", 15, 16)
    r:SetTexCoord(0.486, 0.423828125, 0.56640625, 0.75)
    local m = b:CreateTexture(nil, "OVERLAY")
    m:SetTexture(HEADER_FILE)
    m:SetPoint("TOPLEFT", l, "TOPRIGHT")
    m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
    m:SetTexCoord(0.889224609375, 0.486, 0.56640625, 0.75)
    b.label = Text(b, "GameFontNormal")
    b.label:SetPoint("LEFT", 6, 4)
    b.text = Text(b, "GameFontHighlight", "RIGHT")
    b.text:SetPoint("RIGHT", -5, 3)
    function b:Set(label, done, total, from)
        self.label:SetText(label)
        self.text:SetText(Fmt(done) .. "/" .. Fmt(total))
        from = from or 0
        local span = math.max((total or 1) - from, 1)
        self:SetValue(math.max(0, math.min(1, ((done or 0) - from) / span)))
    end
    return b
end

--------------------------------------------------------------------------------
-- The Summary tab
--------------------------------------------------------------------------------
local COLW = (WINDOW_W - X0 * 2 - 24) / 2
local LX, RX = X0, X0 + COLW + 24
local CAT_COLS, CAT_GAP = 3, 24
local NEAR_N, RECENT_N, EVENTS_N = 4, 3, 2

local function SummaryTab(page)
    local y = CONTROLS_Y + 6
    -- left: progress
    y = S.Section(page, LX, y, COLW, ns.G("ACHIEVEMENT_CATEGORY_PROGRESS", "Progress Overview"))
    page.milestone = GameBar(page, COLW - 12)
    page.milestone:SetPoint("TOPLEFT", page, "TOPLEFT", LX + 6, y)
    y = y - 26
    page.missing = Text(page, "GameFontHighlightSmall")
    page.missing:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    page.missing:SetPoint("TOPLEFT", page, "TOPLEFT", LX + 8, y)
    y = y - 22
    page.easy = CreateFrame("Button", nil, page)
    page.easy:SetPoint("TOPLEFT", page, "TOPLEFT", LX + 8, y)
    page.easy:SetSize(COLW - 16, 32)
    page.easy.text = Text(page.easy, "GameFontHighlight")
    page.easy.text:SetPoint("TOPLEFT")
    page.easy.hint = Text(page.easy, "GameFontHighlightSmall")
    page.easy.hint:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    page.easy.hint:SetPoint("TOPLEFT", page.easy.text, "BOTTOMLEFT", 0, -4)
    page.easy.hint:SetText(L["Click: see them in Where to start"])
    page.easy:SetScript("OnClick", function() ns.SetWindowTab("start") end)
    y = y - 42
    -- left: the rewards still to earn, each kind a box (a click opens it in the Rewards tab)
    y = S.Section(page, LX, y, COLW, L["Rewards still to earn"])
    page.kinds = {}
    for i, k in ipairs(REWARD_KINDS) do
        local c = CreateFrame("Button", nil, page)
        c:SetHeight(COUNTER_H)
        c.bg = S.Slice(c, "RocketField.png", 8, 0, "BACKGROUND", -7)
        -- (05/12) the focus art has an opaque middle: on the HIGHLIGHT layer it was drawn over the label (the text
        -- vanished under the mouse). It sits right above the box's own art instead, shown while the mouse is on it.
        c.hl = S.Slice(c, "RocketFieldFocus.png", 8, 0, "BACKGROUND", -6)
        c.hl:Hide()
        c:SetScript("OnEnter", function(self) self.hl:Show() end)
        c:SetScript("OnLeave", function(self) self.hl:Hide() end)
        c.label = Text(c, "GameFontNormalSmall")
        c.label:SetPoint("LEFT", COUNTER_PAD, 0)
        c.label:SetText(RewardName(k))
        c.value = Text(c, "GameFontHighlightSmall", "RIGHT")
        c.value:SetPoint("RIGHT", -COUNTER_PAD, 0)
        c.kind = k
        c:SetScript("OnClick", function(self) rewardKind = self.kind ns.SetWindowTab("rewards") end)
        page.kinds[i] = c
    end
    page.kindsY = y
    y = y - 2 * (COUNTER_H + 6) - 8
    -- left: the events
    y = S.Section(page, LX, y, COLW, ns.G("EVENTS_LABEL", "Events"))
    page.events = {}
    for i = 1, EVENTS_N do
        local b = CreateFrame("Button", nil, page)
        b:SetPoint("TOPLEFT", page, "TOPLEFT", LX + 8, y)
        b:SetSize(COLW - 16, 34)
        b.name = Text(b, "GameFontNormal")
        b.name:SetPoint("TOPLEFT")
        b.when = Text(b, "GameFontHighlightSmall", "RIGHT")
        b.when:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
        b.when:SetPoint("TOPRIGHT", 0, -1)
        b.left = Text(b, "GameFontHighlightSmall")
        b.left:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -4)
        b:SetScript("OnClick", function(self) if self.cat then eventCat = self.cat ns.SetWindowTab("events") end end)
        page.events[i] = b
        y = y - 40
    end
    page.noEvent = Text(page, "GameFontHighlightSmall")
    page.noEvent:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    page.noEvent:SetPoint("TOPLEFT", page.events[1], "TOPLEFT")
    page.noEvent:SetWidth(COLW - 16)
    local leftEnd = y

    -- right: nearly done
    y = CONTROLS_Y + 6
    y = S.Section(page, RX, y, COLW, L["Nearly done"])
    page.near = {}
    for i = 1, NEAR_N do
        local c = S.Card(page)
        c:SetSize(COLW, 40)
        c:SetPoint("TOPLEFT", page, "TOPLEFT", RX, y)
        c.icon = c:CreateTexture(nil, "ARTWORK")
        c.icon:SetSize(28, 28)
        c.icon:SetPoint("LEFT", 8, 0)
        c.name = Text(c, "GameFontNormal")
        c.name:SetPoint("TOPLEFT", 44, -6)
        c.name:SetWidth(COLW - 44 - 50)
        c.name:SetWordWrap(false)
        c.pts = Text(c, "GameFontHighlight", "RIGHT")
        c.pts:SetPoint("TOPRIGHT", -10, -6)
        c.count = Text(c, "GameFontHighlightSmall", "RIGHT")
        c.count:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
        c.count:SetPoint("BOTTOMRIGHT", -10, 6)
        c.bar = ns.Journey.Bar(c, COLW - 44 - 80, 9)
        c.bar:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 44, 8)
        c:SetScript("OnClick", function(self) if self.id then ns.ShowInList(self.id) end end)
        c:SetScript("OnEnter", function(self) if self.id then ns.ShowAchievementTip(self, self.id, "row") end end)
        c:SetScript("OnLeave", GameTooltip_Hide)
        page.near[i] = c
        y = y - 44
    end
    y = y - 4
    y = S.Section(page, RX, y, COLW, L["Latest earned"])
    page.recent = {}
    for i = 1, RECENT_N do
        local b = CreateFrame("Button", nil, page)
        b:SetPoint("TOPLEFT", page, "TOPLEFT", RX + 8, y)
        b:SetSize(COLW - 16, 24)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(22, 22)
        b.icon:SetPoint("LEFT")
        b.name = Text(b, "GameFontHighlight")
        b.name:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
        b.name:SetWidth(COLW - 16 - 30 - 70)
        b.name:SetWordWrap(false)
        b.date = Text(b, "GameFontHighlightSmall", "RIGHT")
        b.date:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
        b.date:SetPoint("RIGHT")
        b:SetScript("OnClick", function(self) if self.id then ns.OpenAchievement(self.id) end end)
        b:SetScript("OnEnter", function(self) if self.id then ns.ShowAchievementTip(self, self.id, true) end end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        page.recent[i] = b
        y = y - 28
    end
    -- across: the game's summary categories, three to a row
    y = math.min(y, leftEnd) - 2
    y = S.Section(page, LX, y, WINDOW_W - X0 * 2, L["By category"])
    local cw = (WINDOW_W - X0 * 2 - 12 - (CAT_COLS - 1) * CAT_GAP) / CAT_COLS
    page.catW = cw
    page.cats = {}
    for i = 1, 12 do
        local b = GameBar(page, cw)
        b:SetPoint("TOPLEFT", page, "TOPLEFT", LX + 6 + ((i - 1) % CAT_COLS) * (cw + CAT_GAP), y - math.floor((i - 1) / CAT_COLS) * 28)
        b:Hide()
        page.cats[i] = b
    end
    page.bottom = y - 4 * 28
end

local function RefreshSummary(page)
    local acc = ns.Summary.AccountPoints()
    local ms = ns.Summary.Milestone(acc)
    page.milestone:SetShown(ms ~= nil)
    if ms then
        page.milestone:Set(L["Next milestone: %s points"]:format(Fmt(ms.to)), acc, ms.to, ms.from)
        page.missing:SetText(L["%s points to go."]:format(Fmt(ms.missing)))
    end
    local reading = ns.Scan.Running() or not ns.Scan.ReadyAt()
    local n, pts = ns.Scan.EasyPoints()
    page.easy.text:SetText(reading and L["Reading your achievements..."] or
        (L["Easy now:"] .. " " .. GREEN_FONT_COLOR:WrapTextInColorCode(L["%d achievements · %s points"]:format(n, Fmt(pts)))))
    -- the reward boxes, laid in rows of what fits
    local counts = ns.Scan.RewardCounts()
    local x, row = 0, 0
    local maxW = COLW - 12
    for _, c in ipairs(page.kinds) do
        c.value:SetText(reading and "-" or tostring(counts[c.kind] or 0))
        local w = math.ceil(COUNTER_PAD + (tonumber(c.label:GetStringWidth()) or 0) + 12 + (tonumber(c.value:GetStringWidth()) or 0) + COUNTER_PAD)
        c:SetWidth(w)
        if x > 0 and x + w > maxW then x, row = 0, row + 1 end
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", page, "TOPLEFT", LX + 6 + x, page.kindsY - row * (COUNTER_H + 6))
        c:SetShown(row < 2)
        x = x + w + 6
    end
    -- events
    local evs = ns.Events.List()
    for i, b in ipairs(page.events) do
        local e = evs[i]
        b.cat = e and e.category
        b:SetShown(e ~= nil)
        if e then
            b.name:SetText(e.title)
            b.when:SetText(e.now and L["until %s"]:format(ns.Events.Day(e.finish)) or L["starts %s"]:format(ns.Events.Day(e.start)))
            local missing, total = ns.Events.Missing(e)
            b.left:SetText(reading and "" or L["%d of %d achievements still to earn"]:format(missing, total or missing))
        end
    end
    page.noEvent:SetShown(#evs == 0)
    page.noEvent:SetText(ns.Events.Blocked() and L["The calendar is not readable here; open the window again out of combat."]
        or L["No world event with achievements in the next 30 days."])
    -- nearly done
    local near = ns.Scan.Near(NEAR_N)
    for i, c in ipairs(page.near) do
        local e = near[i]
        c:SetShown(e ~= nil)
        c.id = e and e.id
        if e then
            c.icon:SetTexture(e.icon or 134400)
            c.name:SetText(e.name)
            c.pts:SetText(e.points > 0 and tostring(e.points) or "")
            c.count:SetText(("%s/%s"):format(Fmt(e.have), Fmt(e.need)))
            c.bar:SetValue(e.have / e.need)
        end
    end
    -- latest
    local recent = ns.Summary.Recent(RECENT_N)
    for i, b in ipairs(page.recent) do
        local info = recent[i]
        b:SetShown(info ~= nil)
        b.id = info and info.id
        if info then
            b.icon:SetTexture(info.icon or 134400)
            b.name:SetText(info.name)
            b.date:SetText(ns.Summary.Date(info))
        end
    end
    -- categories
    local cats = ns.Summary.Categories()
    for i, b in ipairs(page.cats) do
        local c = cats[i]
        b:SetShown(c ~= nil)
        if c then b:Set(c.name, c.done, c.total) end
    end
end

--------------------------------------------------------------------------------
-- The list tabs
--------------------------------------------------------------------------------
local function Search(page)
    local busca = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
    busca:SetSize(SEARCH_W, COUNTER_H)
    busca:SetPoint("TOPLEFT", page, "TOPLEFT", EDGE + 6, CONTROLS_Y)
    busca:SetAutoFocus(false)
    S.SkinField(busca)
    -- the template's own part first (it hides the instructions and shows the clear button): the Mount's lesson of 05/10
    busca:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then SearchBoxTemplate_OnTextChanged(self) end
        local t = self:GetText() or ""
        if t == filter.text then return end
        filter.text = t
        ns.RefreshWindow()
    end)
    return busca
end

local function FilterButton(page, anchor)
    local f = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
    f:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
    S.SkinDropdown(f)
    if rawget(f, "baseFontObject") ~= nil and rawget(_G, "GameFontHighlight") then f.baseFontObject = GameFontHighlight end
    if f.SetupMenu then
        f:SetupMenu(function(_, root)
            root:CreateTitle(ns.G("REWARD", "Reward"))
            root:CreateRadio(ns.G("ALL", "All"), function() return filter.reward == nil end,
                function() filter.reward = nil ns.RefreshWindow() end)
            root:CreateRadio(L["With a reward"], function() return filter.reward == "any" end,
                function() filter.reward = "any" ns.RefreshWindow() end)
            for _, k in ipairs(REWARD_KINDS) do
                root:CreateRadio(RewardName(k), function() return filter.reward == k end,
                    function() filter.reward = k ns.RefreshWindow() end)
            end
            root:CreateDivider()
            root:CreateCheckbox(L["Hide world events"], function() return filter.hideEvents end,
                function() filter.hideEvents = not filter.hideEvents ns.RefreshWindow() end)
            root:CreateCheckbox(L["Hide the hard ones"], function() return filter.hideHard end,
                function() filter.hideHard = not filter.hideHard ns.RefreshWindow() end)
        end)
    end
    return f
end

-- (03/12) THE EXPANSION FILTER (the user: "preciso de filtros por expansão na tela"): the game's filter button, the
-- same on Where to start and Rewards, saved between sessions (ns.db.expFilter). Ticked = shown; none ticked = all.
-- The expansion of each achievement: Data/Achievements.lua (ns.AchExpansion, tools/conquistas_dados.py); the names are
-- the game's (EXPANSION_NAME<n>), newest first, then the achievements tied to no expansion (PvP, professions...).
local MAX_EXPANSION = 11
local expButtons = {}

local function ExpCount()
    local n = 0
    for _ in pairs(ns.db and ns.db.expFilter or {}) do n = n + 1 end
    return n
end

local function ExpLabel()
    local n, word = ExpCount(), ns.G("EXPANSION_FILTER_TEXT", "Expansion")
    return n > 0 and ("%s (%d)"):format(word, n) or word
end

local function ExpChanged()
    for _, b in ipairs(expButtons) do
        if b.SetText then b:SetText(ExpLabel()) elseif rawget(b, "Text") then b.Text:SetText(ExpLabel()) end
        if b.ValidateResetState then b:ValidateResetState() end
    end
    ns.RefreshWindow()
end

local function ExpToggle(k)
    ns.db.expFilter = type(ns.db.expFilter) == "table" and ns.db.expFilter or {}
    ns.db.expFilter[k] = not ns.db.expFilter[k] or nil
    ExpChanged()
end

local function ExpansionButton(page)
    local f = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
    S.SkinDropdown(f)
    if rawget(f, "baseFontObject") ~= nil and rawget(_G, "GameFontHighlight") then f.baseFontObject = GameFontHighlight end
    if f.SetupMenu then
        f:SetupMenu(function(_, root)
            root:CreateTitle(ns.G("EXPANSION_FILTER_TEXT", "Expansion"))
            for i = MAX_EXPANSION, 0, -1 do
                local name = rawget(_G, "EXPANSION_NAME" .. i)
                if type(name) == "string" and name ~= "" then
                    root:CreateCheckbox(name, function() return ns.db.expFilter and ns.db.expFilter[i] end,
                        function() ExpToggle(i) end)
                end
            end
            root:CreateDivider()
            root:CreateCheckbox(L["Tied to no expansion"], function() return ns.db.expFilter and ns.db.expFilter.none end,
                function() ExpToggle("none") end)
        end)
    end
    -- the game's reset (the red X on the button's corner), as in its collections' filters
    if f.SetDefaultCallback then f:SetDefaultCallback(function() ns.db.expFilter = nil ExpChanged() end) end
    if f.SetIsDefaultCallback then f:SetIsDefaultCallback(function() return ExpCount() == 0 end) end
    expButtons[#expButtons + 1] = f
    if f.SetText then f:SetText(ExpLabel()) end
    return f
end

local function StartTab(page)
    page.search = Search(page)
    page.filter = FilterButton(page, page.search)
    page.exp = ExpansionButton(page)
    page.exp:SetPoint("LEFT", page.filter, "RIGHT", 8, 0)
    page.list = ns.NewList(page, { key = "start", top = HEADERS_Y, bottom = FOOTER,
        empty = L["Nothing matches the filter."] })
end

local function RewardsTab(page)
    local labels = {}
    for i, k in ipairs(REWARD_KINDS) do labels[i] = RewardName(k) end
    page.kindRow = S.Tabs(page, EDGE + 6, CONTROLS_Y, labels, function(i) rewardKind = REWARD_KINDS[i] ns.RefreshWindow() end)
    page.exp = ExpansionButton(page)
    page.exp:SetPoint("TOPRIGHT", page, "TOPRIGHT", -(EDGE + 6), CONTROLS_Y - 2)
    page.list = ns.NewList(page, { key = "rewards", top = HEADERS_Y, bottom = FOOTER,
        empty = L["No achievement still to earn gives this kind of reward."] })
end

local function EventsTab(page)
    page.list = ns.NewList(page, { key = "events", top = HEADERS_Y, bottom = FOOTER,
        empty = L["No achievement of this event is missing."] })
    page.none = Text(page, "GameFontHighlight")
    page.none:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    page.none:SetPoint("TOPLEFT", page, "TOPLEFT", EDGE + 6, CONTROLS_Y - 4)
end

---The events' row: one tab per event (made again when the events change), the one on now first.
local function EventChips(page, evs)
    local sig = {}
    for _, e in ipairs(evs) do sig[#sig + 1] = e.category end
    sig = table.concat(sig, ",")
    if rawget(page, "sig") ~= sig then
        if rawget(page, "row") then page.row:Hide() end
        page.sig = sig
        page.row = nil
        if #evs > 0 then
            local labels = {}
            for i, e in ipairs(evs) do labels[i] = e.title end
            page.row = S.Tabs(page, EDGE + 6, CONTROLS_Y, labels, function(i) eventCat = evs[i].category ns.RefreshWindow() end)
        end
    end
    local sel = 1
    for i, e in ipairs(evs) do if e.category == eventCat then sel = i end end
    if evs[sel] then eventCat = evs[sel].category end
    if rawget(page, "row") then page.row:Select(sel) end
    return evs[sel]
end

---The Tracking tab: every achievement in the tracker (the player's, the place's, the fight's) and, on top, the two
---buttons of the whole list: track the ones of this zone (the guide takes them one by one, the nearest objective first)
---and stop tracking them all.
local function FollowTab(page)
    page.zone = S.NewButton(page, L["Track this zone's"], 150, 22)
    page.zone:SetPoint("TOPLEFT", page, "TOPLEFT", EDGE + 6, CONTROLS_Y)
    page.zone:SetScript("OnClick", function()
        local n = ns.Guide.TrackZone()
        if n == 0 then ns.Print(L["No achievement still to earn has an objective on the map of this zone."]) end
        ns.RefreshWindow()
    end)
    page.zone:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip_SetTitle(GameTooltip, L["Track this zone's"])
        GameTooltip_AddNormalLine(GameTooltip, L["Tracks the achievements still to earn with an objective on the map you are on, the easiest first. The tracker guides them one by one."], true)
        GameTooltip:Show()
    end)
    page.zone:SetScript("OnLeave", GameTooltip_Hide)
    page.clear = S.NewButton(page, L["Stop tracking all"], 140, 22)
    page.clear:SetPoint("LEFT", page.zone, "RIGHT", 8, 0)
    page.clear:SetScript("OnClick", function() ns.Guide.UntrackAll() ns.RefreshWindow() end)
    page.show = S.NewButton(page, L["Show the tracker"], 130, 22)
    page.show:SetPoint("LEFT", page.clear, "RIGHT", 8, 0)
    page.show:SetScript("OnClick", function() ns.Tracker.Show() end)
    local note = Text(page, "GameFontHighlightSmall")
    note:SetPoint("LEFT", page.show, "RIGHT", 14, 0)
    note:SetPoint("RIGHT", page, "RIGHT", -EDGE - 6, 0)
    note:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    note:SetText(L["Green: going right · orange: at risk · red: failed."])
    page.list = ns.NewList(page, { key = "follow", top = HEADERS_Y, bottom = FOOTER, follow = true,
        empty = L["Nothing tracked yet. Click an achievement in Where to start, or enter a dungeon or raid."] })
end

local function OptionsTab(page)
    local y = CONTROLS_Y + 6
    local col = X0 + 300
    local w = 420
    y = S.Section(page, X0, y, w, L["Tracking achievements"])
    local function Check(key, label, tip, after)
        y = S.Check(page, X0, y, col, label, tip, function() return ns.db[key] end, function(v)
            ns.db[key] = v and true or false
            if after then after() end
        end)
    end
    Check("auto", L["Track the place's achievements by itself"],
        L["In a dungeon or raid, the achievements you do not have yet are tracked; on a boss pull, those of that fight come first."],
        function() ns.Live.Reload() end)
    Check("tracker", L["Tracker on the screen"], L["The panel with the next objective of the active achievement, the arrow, and every other tracked one with its state."],
        function() ns.Tracker.Show() end)
    Check("guideArrow", L["Map pin on the next objective"], L["Each new objective sets the game's map pin and its navigation on the screen."],
        function() ns.Guide.Refresh() end)
    Check("alertFail", L["Warn when one is at risk or fails"], L["A warning in the middle of the screen and a line in the chat."])
    Check("alertDone", L["Warn when a condition is met or one is earned"], L["A warning in the middle of the screen and a line in the chat."])
    Check("sound", L["Sound with the warnings"], L["The game's own warning sound."])
    y = S.Section(page, X0, y, w, L["Window"])
    Check("minimapButton", L["Minimap button"], L["The button opens this window with a click."],
        function() if ns.MinimapButton then ns.MinimapButton.SetHidden(not ns.db.minimapButton) end end)
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local TABS = {
    { "summary", function() return ns.G("ACHIEVEMENT_SUMMARY_CATEGORY", "Summary") end, SummaryTab },
    { "start", function() return L["Where to start"] end, StartTab },
    { "rewards", function() return ns.G("REWARDS", "Rewards") end, RewardsTab },
    { "events", function() return ns.G("EVENTS_LABEL", "Events") end, EventsTab },
    { "follow", function() return L["Tracking"] end, FollowTab },
    { "options", function() return ns.G("SETTINGS", "Settings") end, OptionsTab },
}
ns.WINDOW_TABS = TABS

local function Build()
    local f = CreateFrame("Frame", ADDON .. "Window", UIParent, "ButtonFrameTemplate")
    f:SetSize(WINDOW_W, WINDOW_H)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        ns.db.pos = { p, rp, x, y }
    end)
    local pos = ns.db.pos
    if type(pos) == "table" and pos[1] then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("CENTER") end
    tinsert(UISpecialFrames, f:GetName())
    window = f
    f.head = S.Window(f, { subtitle = L["Where to start"] })

    f.cDone = Counter(f.head, ns.G("ACHIEVEMENTFRAME_FILTER_COMPLETED", "Earned"), L["Achievements earned of all the game has (the game's own count)."])
    f.cChar = Counter(f.head, L["This character"], L["The points of what this character earned itself."])
    f.cAccount = Counter(f.head, L["Account points"], L["The points of all your characters: the number the game's achievement window shows."])
    f.counters = { f.cDone, f.cChar, f.cAccount }

    local labels = {}
    f.pages = {}
    for i, t in ipairs(TABS) do
        local page = CreateFrame("Frame", nil, f)
        page:SetAllPoints(f)
        page:Hide()
        t[3](page)
        f.pages[t[1]] = page
        labels[i] = t[2]()
    end
    f.tabRow = S.Tabs(f, EDGE + 6, TABS_Y, labels, function(i) ns.SetWindowTab(TABS[i][1]) end)

    -- the loading ring of the game (the Auction House's), over the list while the achievements are read
    local loading = CreateFrame("Frame", nil, f, "SpinnerTemplate")
    loading:SetSize(72, 72)
    loading:SetPoint("CENTER", f, "CENTER", 0, -40)
    loading.text = loading:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    loading.text:SetPoint("BOTTOM", loading, "TOP", 0, 10)
    loading.text:SetText(L["Reading your achievements..."])
    loading.pct = loading:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    loading.pct:SetPoint("CENTER", loading, "CENTER")
    loading:SetScript("OnUpdate", function(self)
        local done = ns.Scan.Done()
        self.pct:SetText(done and ("%d%%"):format(math.floor(done * 100)) or "")
    end)
    loading:Hide()
    f.loading = loading

    -- the footer (the Mount's): a bronze line closes the list; under it the status at the left and the note at the
    -- right; "Report a problem" centred under them
    f.footRule = f:CreateTexture(nil, "ARTWORK")
    S.Divider(f.footRule)
    f.footRule:SetHeight(1)
    f.footRule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, FOOTER - 2)
    f.footRule:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, FOOTER - 2)
    f.status = Text(f, "GameFontHighlightSmall")
    f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", EDGE + 4, 8 + DONATE_ROW)
    -- the family's "a list in progress" (Donate.lua): what to report here is the arrows, the places, the effort
    f.note = ns.EvolvingNote(f, L["An arrow that leads to the wrong place, a place or a step that is missing, an effort that does not match, a text that is wrong or could say more: tell us. Every report is read, and the next version has it."], -EDGE - 4, 6 + DONATE_ROW)
    f.donate = ns.DonateFooter(f)

    f:SetScript("OnShow", function(self)
        self:Raise()
        ns.Events.Open()
        if ns.Scan.Running() or not ns.Scan.ReadyAt() or ns.Summary.stale then
            ns.Summary.stale = nil
            ns.Scan.Run(ns.RefreshWindow)
        end
        ns.RefreshWindow()
    end)
    f:Hide()
    return f
end

function ns.SetWindowTab(key)
    if not window then return end
    local index = 1
    for i, t in ipairs(TABS) do if t[1] == key then index = i end end
    key = TABS[index][1]
    for k, page in pairs(window.pages) do page:SetShown(k == key) end
    window.tabRow:Select(index)
    window.head.SetSubtitle(TABS[index][2]())
    window.tab = key
    ns.db.windowTab = key
    ns.RefreshWindow()
end

---Opens Where to start on one achievement, with its drawer open (the Summary's "nearly done").
function ns.ShowInList(id)
    if not window then return end
    filter.text, filter.reward, filter.hideHard = "", nil, false
    local page = window.pages.start
    page.search:SetText("")
    page.list.open = id
    ns.SetWindowTab("start")
    local box = page.list.box
    if box.ScrollToElementDataByPredicate then
        pcall(box.ScrollToElementDataByPredicate, box, function(e) return (e.entry or e).id == id end)
    end
end

local function Status(text) window.status:SetText(text or "") end

function ns.RefreshWindow()
    if not (window and window:IsShown()) then return end
    UpdateCounters()
    local reading = ns.Scan.Running() or not ns.Scan.ReadyAt()
    local tab = window.tab
    window.loading:SetShown(reading and tab ~= "options" and tab ~= "follow")
    local page = window.pages[tab]
    if not page then return end
    if rawget(page, "list") then page.list:SetShown(not reading or tab == "follow") end
    if tab == "summary" then
        RefreshSummary(page)
        local n = ns.Scan.EasyPoints()
        Status(reading and "" or L["%d achievements still to earn · %d easy now"]:format(#ns.Scan.Entries(), n))
    elseif tab == "start" then
        local f = {}
        for k, v in pairs(filter) do f[k] = v end
        f.sort = page.list:Sort()
        f.exp = ns.db.expFilter
        local list = ns.Scan.Ranked(f)
        if not reading then page.list:SetItems(list) end
        local pts = 0
        for _, e in ipairs(list) do pts = pts + e.points end
        Status(reading and "" or L["%d achievements in the list · %s points"]:format(#list, Fmt(pts)))
    elseif tab == "rewards" then
        for i, k in ipairs(REWARD_KINDS) do if k == rewardKind then page.kindRow:Select(i) end end
        local list = ns.Scan.Ranked({ reward = rewardKind, sort = page.list:Sort(), exp = ns.db.expFilter })
        if not reading then page.list:SetItems(list) end
        local pts = 0
        for _, e in ipairs(list) do pts = pts + e.points end
        Status(reading and "" or L["%d achievements give %s · %s points"]:format(#list, RewardName(rewardKind), Fmt(pts)))
    elseif tab == "events" then
        local evs = ns.Events.List()
        local e = EventChips(page, evs)
        page.none:SetShown(#evs == 0)
        page.none:SetText(ns.Events.Blocked() and L["The calendar is not readable here; open the window again out of combat."]
            or L["No world event with achievements in the next 30 days."])
        page.list:SetShown(not reading and e ~= nil)
        local list = e and ns.Scan.Ranked({ category = e.category, sort = page.list:Sort() }) or {}
        if not reading and e then page.list:SetItems(list) end
        if e then
            local missing, total = ns.Events.Missing(e)
            local when = e.now and L["until %s"]:format(ns.Events.Day(e.finish))
                or L["from %s to %s"]:format(ns.Events.Day(e.start), ns.Events.Day(e.finish))
            Status(reading and "" or (e.title .. "  ·  " .. when .. "  ·  "
                .. L["%d of %d achievements still to earn"]:format(missing, total or missing)))
        else
            Status("")
        end
    elseif tab == "follow" then
        local items = {}
        for _, it in ipairs(ns.Tracker.Ordered()) do
            local e = ns.Scan.Get(it.id) or {
                id = it.id, name = it.f.name, icon = it.f.icon, points = it.f.points or 0,
                have = it.f.have or 0, need = it.f.need or 0, description = it.f.description,
            }
            items[#items + 1] = { entry = e, state = it.f.state, source = it.f.source }
        end
        page.list:SetItems(items)
        local s = ns.Guide.CurrentStep()
        Status(L["%d tracked"]:format(#items) .. (s and ("  ·  " .. L["Active: %s"]:format(s.name or "?")) or ""))
    else
        Status("")
    end
end

function ns.ToggleWindow()
    window = window or Build()
    if not window:IsShown() then
        window:Show()
        ns.SetWindowTab(ns.db.windowTab or "summary")
    else
        window:Hide()
    end
end

function ns.Window() return window end

ns.On("PLAYER_LOGIN", function()
    ns.Live.OnChange(function() if window and window.tab == "follow" then ns.RefreshWindow() end end)
end)
