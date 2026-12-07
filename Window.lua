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
local filter = { text = "" }     -- the search, kept for the session (the rest of the filter is saved: Filters)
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
        if window then window.pages.start.always = nil end
        ns.RefreshWindow()
    end)
    return busca
end

-- (05/12) THE FILTER (the user: "um filtro mais robusto, filtrar por mais campos"): ONE button, as the game's mount
-- journal has it: checkboxes on top, a submenu per field with Check All / Uncheck All, and the game's red X clears it
-- all. Every field combines with the others and with the search; none ticked in a submenu = all of it. Saved between
-- sessions (ns.db.filters; the search text is only the session's). The Rewards tab has the same button without the
-- Reward submenu and the events box (its own tabs pick the kind, and its counts are the Summary's).
-- (03/12) The expansion of each achievement: Data/Achievements.lua (ns.AchExpansion, tools/conquistas_dados.py); the
-- names are the game's (EXPANSION_NAME<n>), newest first, then the ones tied to no expansion (PvP, professions...).
local MAX_EXPANSION = 11
local SETS = { "cats", "exp", "rewards", "diff", "subs" }
local REWARD_FILTER = { "mount", "pet", "title", "toy", "decor", "appearance", "other" }
local filterButtons = {}

local function Filters()
    local db = ns.db
    if type(db.filters) ~= "table" then db.filters = { hideEvents = true } end
    local f = db.filters
    for _, k in ipairs(SETS) do if type(f[k]) ~= "table" then f[k] = {} end end
    if type(db.expFilter) == "table" then        -- the expansion filter's place until 05/12
        for k, v in pairs(db.expFilter) do f.exp[k] = v end
        db.expFilter = nil
    end
    return f
end
ns.Filters = Filters

---How many filters are on (the button's number). `rewardsTab`: the Rewards tab's button, which has no Reward submenu.
local function FilterCount(rewardsTab)
    local f, n = Filters(), 0
    for _, k in ipairs(SETS) do
        if (k ~= "rewards" or not rewardsTab) and next(f[k]) then n = n + 1 end
    end
    for _, k in ipairs({ "zone", "started", "hideRisk", "hideEarned" }) do if f[k] then n = n + 1 end end
    return n
end

local function FilterLabel(b)
    local n, word = FilterCount(b.rewardsTab), ns.G("FILTER", "Filter")
    local t = n > 0 and ("%s (%d)"):format(word, n) or word
    if b.SetText then b:SetText(t) elseif rawget(b, "Text") then b.Text:SetText(t) end
end

local function FilterChanged()
    if window then window.pages.start.always = nil end
    for _, b in ipairs(filterButtons) do
        FilterLabel(b)
        if b.ValidateResetState then b:ValidateResetState() end
    end
    ns.RefreshWindow()
end

local function Flip(k)
    local f = Filters()
    f[k] = not f[k]
    FilterChanged()
end

local function Toggle(set, k)
    local f = Filters()
    f[set][k] = not f[set][k] or nil
    FilterChanged()
end

local function Refresh() return rawget(_G, "MenuResponse") and MenuResponse.Refresh or nil end

-- a field's submenu, as the game's "Sources": Check All, Uncheck All, then one box per value
local function SetMenu(root, title, set, items)
    local sub = root:CreateButton(title)
    sub:CreateButton(ns.G("CHECK_ALL", "Check All"), function()
        local f = Filters()
        for _, it in ipairs(items) do f[set][it[1]] = true end
        FilterChanged()
        return Refresh()
    end)
    sub:CreateButton(ns.G("UNCHECK_ALL", "Uncheck All"), function()
        Filters()[set] = {}
        FilterChanged()
        return Refresh()
    end)
    for _, it in ipairs(items) do
        sub:CreateCheckbox(it[2], function() return Filters()[set][it[1]] == true end, function() Toggle(set, it[1]) end)
    end
    return sub
end

local function ExpItems()
    local out = {}
    for i = MAX_EXPANSION, 0, -1 do
        local name = rawget(_G, "EXPANSION_NAME" .. i)
        if type(name) == "string" and name ~= "" then out[#out + 1] = { i, name } end
    end
    out[#out + 1] = { "none", L["Tied to no expansion"] }
    return out
end

local function RewardItems()
    local out = {}
    for _, k in ipairs(REWARD_FILTER) do out[#out + 1] = { k, RewardName(k) } end
    out[#out + 1] = { "none", ns.G("NONE", "None") }
    return out
end

local function DiffItems()
    local out = {}
    for _, k in ipairs({ "easy", "medium", "hard" }) do out[#out + 1] = { k, ns.EASE_TEXT[k] } end
    return out
end

local function FilterButton(page, rewardsTab)
    local b = CreateFrame("DropdownButton", nil, page, "WowStyle1FilterDropdownTemplate")
    b.rewardsTab = rewardsTab
    S.SkinDropdown(b)
    if rawget(b, "baseFontObject") ~= nil and rawget(_G, "GameFontHighlight") then b.baseFontObject = GameFontHighlight end
    if b.SetupMenu then
        b:SetupMenu(function(_, root)
            root:CreateCheckbox(L["Only the ones in this zone"], function() return Filters().zone end,
                function() Flip("zone") end)
            root:CreateCheckbox(L["Only the ones begun"], function() return Filters().started end,
                function() Flip("started") end)
            root:CreateDivider()
            SetMenu(root, ns.G("CATEGORY", "Category"), "cats", ns.Scan.Roots())
            SetMenu(root, ns.G("EXPANSION_FILTER_TEXT", "Expansion"), "exp", ExpItems())
            if not rewardsTab then SetMenu(root, ns.G("REWARD", "Reward"), "rewards", RewardItems()) end
            SetMenu(root, L["Difficulty"], "diff", DiffItems())
            root:CreateDivider()
            if not rewardsTab then
                root:CreateCheckbox(L["Hide world events"], function() return Filters().hideEvents end,
                    function() Flip("hideEvents") end)
            end
            root:CreateCheckbox(L["Hide the ones that can fail or run on a timer"], function() return Filters().hideRisk end,
                function() Flip("hideRisk") end)
            root:CreateCheckbox(L["Hide earned"], function() return Filters().hideEarned end,
                function() Flip("hideEarned") end)
        end)
    end
    -- the game's reset (the red X on the button's corner), as in its collections' filters
    if b.SetDefaultCallback then b:SetDefaultCallback(function() ns.db.filters = nil FilterChanged() end) end
    if b.SetIsDefaultCallback then
        b:SetIsDefaultCallback(function()
            return FilterCount(b.rewardsTab) == 0 and (b.rewardsTab or Filters().hideEvents == true)
        end)
    end
    filterButtons[#filterButtons + 1] = b
    FilterLabel(b)
    return b
end

-- The maps the player is on, from the zone up (a zone's achievement counts in its city and its subzones).
local function HereMaps()
    local here = ns.Guide and ns.Guide.Here and ns.Guide.Here()
    local set, m = {}, here and here.m
    for _ = 1, 6 do
        if not m or m == 0 then break end
        set[m] = true
        local ok, info = pcall(C_Map.GetMapInfo, m)
        m = ok and type(info) == "table" and ns.Plain(info.parentMapID) or nil
    end
    return set
end

---The list's query: the saved filter, the session's search, and `extra` (the tab's own fields) on top.
local function Query(extra)
    local f = Filters()
    local q = { text = filter.text, cats = f.cats, exp = f.exp, diff = f.diff, started = f.started,
        hideRisk = f.hideRisk, subs = next(f.exp) and f.subs or nil }
    if f.zone then
        local maps = HereMaps()
        q.inZone = function(e)
            local z = ns.GuideZone and ns.GuideZone[e.id]
            return z ~= nil and maps[z] == true
        end
    end
    for k, v in pairs(extra) do q[k] = v end
    return q
end

---The list's items: the ones still to earn, then (07/12, the user: a filter with only earned ones left the list blank,
---"será que tá funcionando") the earned ones that pass the same filter, after a line "Earned (N)". With "Hide earned"
---ticked they stay out, and an empty list says how many it hides, with a button that shows them.
local function WithEarned(list, open, q, hide, emptyText)
    local done = ns.Scan.RankedEarned(q)
    local items = {}
    for _, e in ipairs(open) do items[#items + 1] = e end
    if hide then
        if #open == 0 and #done > 0 then
            list:SetEmptyAction(L["Show earned"], function() Flip("hideEarned") end)
            return items, L["You have earned every achievement of this filter (%d hidden by \"Hide earned\")."]:format(#done)
        end
        list:SetEmptyAction(nil)
        return items, emptyText
    end
    list:SetEmptyAction(nil)
    if #done > 0 then
        local word = ns.G("ACHIEVEMENTFRAME_FILTER_COMPLETED", "Earned")
        items[#items + 1] = { sep = true, text = #open == 0
            and L["You have earned every achievement of this filter (%d)."]:format(#done)
            or ("%s (%d)"):format(word, #done) }
        for _, e in ipairs(done) do items[#items + 1] = e end
    end
    return items, emptyText
end

-- (07/12, the user: "escolhendo por exemplo Lich King, ali tem conquistas ligadas ao Torneio Argênteo, então isso
-- poderia ser um filtro"; picked the row of buttons, preview C) With an expansion picked, a row over the list with the
-- game's own subcategories that hold its achievements still to earn (Expansion Features > Argent Tournament...), the
-- most first, and All; a click narrows the list to one, again (or All) goes back. Kept in the saved filter (subs).
local SUB_ROW_H, SUB_GAP = 26, 4
local function SubLabel(cat, dup)
    local okN, name = pcall(GetCategoryInfo, cat)
    name = okN and ns.Plain(name) or "?"
    local okP, _, parent = pcall(GetCategoryInfo, cat)
    parent = okP and ns.Plain(parent)
    if dup and type(parent) == "number" and parent > 0 then
        local okR, pname = pcall(GetCategoryInfo, parent)
        pname = okR and ns.Plain(pname)
        if type(pname) == "string" and pname ~= "" then return pname .. ": " .. name end
    end
    return name
end

local function SubChips(page, q)
    local f = Filters()
    local cats, counts, total = {}, {}, 0
    if next(f.exp) then
        local wide = {}
        for k, v in pairs(q) do wide[k] = v end
        wide.subs, wide.always = nil, nil
        for _, e in ipairs(ns.Scan.Ranked(wide)) do
            local c = e.category
            if counts[c] == nil then cats[#cats + 1] = c counts[c] = 0 end
            counts[c] = counts[c] + 1
            total = total + 1
        end
        table.sort(cats, function(a, b) if counts[a] ~= counts[b] then return counts[a] > counts[b] end return a < b end)
    end
    -- a subcategory kept from another expansion (or now empty) would empty the list: it goes
    for c in pairs(f.subs) do if counts[c] == nil then f.subs[c] = nil end end
    local sig = {}
    for _, c in ipairs(cats) do sig[#sig + 1] = c .. ":" .. counts[c] end
    sig = table.concat(sig, ",")
    if rawget(page, "subSig") ~= sig then
        if rawget(page, "subRow") then page.subRow:Hide() end
        page.subSig, page.subRow, page.subCats = sig, nil, cats
        if #cats > 0 then
            local names, seen = {}, {}
            for i, c in ipairs(cats) do names[i] = SubLabel(c, false) seen[names[i]] = (seen[names[i]] or 0) + 1 end
            local labels = { ("%s (%d)"):format(ns.G("ACHIEVEMENTFRAME_FILTER_ALL", "All"), total) }
            for i, c in ipairs(cats) do
                labels[#labels + 1] = ("%s (%d)"):format(seen[names[i]] > 1 and SubLabel(c, true) or names[i], counts[c])
            end
            local row = S.Tabs(page, EDGE + 6, CONTROLS_Y - 32, labels, function(i)
                local fs = Filters()
                local c = cats[i - 1]
                fs.subs = (c and not fs.subs[c]) and { [c] = true } or {}
                FilterChanged()
            end)
            -- the buttons in lines, as wide as the list
            local x, line, maxW = 0, 0, 896
            for _, b in ipairs(row.tabs) do
                local w = b:GetWidth()
                if x > 0 and x + w > maxW then x, line = 0, line + 1 end
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", row, "TOPLEFT", x, -line * SUB_ROW_H)
                x = x + w + 2
            end
            row.lines = line + 1
            page.subRow = row
        end
    end
    local row = rawget(page, "subRow")
    if row then
        local sel = 1
        for i, c in ipairs(page.subCats) do if f.subs[c] then sel = i + 1 end end
        row:Select(sel)
        row:Show()
        page.list:SetTop(row.lines * SUB_ROW_H + SUB_GAP)
    else
        page.list:SetTop(0)
    end
end

local function StartTab(page)
    page.search = Search(page)
    page.filter = FilterButton(page, false)
    page.filter:SetPoint("LEFT", page.search, "RIGHT", 8, 0)
    page.list = ns.NewList(page, { key = "start", top = HEADERS_Y, bottom = FOOTER,
        empty = L["Nothing matches the filter."] })
end

local function RewardsTab(page)
    local labels = {}
    for i, k in ipairs(REWARD_KINDS) do labels[i] = RewardName(k) end
    page.kindRow = S.Tabs(page, EDGE + 6, CONTROLS_Y, labels, function(i) rewardKind = REWARD_KINDS[i] ns.RefreshWindow() end)
    page.filter = FilterButton(page, true)
    page.filter:SetPoint("TOPRIGHT", page, "TOPRIGHT", -(EDGE + 6), CONTROLS_Y - 2)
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
    filter.text = ""
    local page = window.pages.start
    page.search:SetText("")
    page.list.open = id
    page.always = id      -- shown even when the saved filter leaves it out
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
        local f = Filters()
        local q = Query({ sort = page.list:Sort(), rewards = f.rewards, hideEvents = f.hideEvents, always = page.always })
        SubChips(page, q)
        q.subs = next(f.exp) and next(f.subs) and f.subs or nil
        local list = ns.Scan.Ranked(q)
        if not reading then page.list:SetItems(WithEarned(page.list, list, q, f.hideEarned)) end
        local pts = 0
        for _, e in ipairs(list) do pts = pts + e.points end
        Status(reading and "" or L["%d achievements in the list · %s points"]:format(#list, Fmt(pts)))
    elseif tab == "rewards" then
        for i, k in ipairs(REWARD_KINDS) do if k == rewardKind then page.kindRow:Select(i) end end
        local q = Query({ reward = rewardKind, sort = page.list:Sort() })
        local list = ns.Scan.Ranked(q)
        if not reading then page.list:SetItems(WithEarned(page.list, list, q, Filters().hideEarned)) end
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
        local q = e and { category = e.category, sort = page.list:Sort() }
        local list = q and ns.Scan.Ranked(q) or {}
        if not reading and e then page.list:SetItems(WithEarned(page.list, list, q, false)) end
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

-- "Only the ones in this zone": the list follows the player into the next zone
ns.On("ZONE_CHANGED_NEW_AREA", function()
    if type(ns.db) == "table" and type(ns.db.filters) == "table" and ns.db.filters.zone then ns.RefreshWindow() end
end)
