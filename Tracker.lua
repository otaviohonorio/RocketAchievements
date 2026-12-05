-- RocketAchievements | Tracker.lua
-- THE TRACKER: the one panel on the screen (the user, 02/12/2026: *"o guiar, rastrear e rota podem ser o mesmo botão e
-- ter tudo na mesma janela"*). On top, the ACTIVE achievement (Guide.lua): its next objective -- the nearest --, where
-- it is, our arrow turning toward it with the distance (the game's own quest arrow, minimap-questarrow, and the game's
-- "%s m"), and the buttons; under it, every other achievement tracked (by the player, the place's, the fight's) with its
-- state in the game's colours (green going right or condition met, orange at risk, red failed, white in progress), its
-- bar and, when the game runs a timer on a criterion, the time left. A click on one makes it the active one. It shows
-- while something is tracked and the option is on; it moves by dragging its title.
local ADDON, ns = ...
local L = ns.L

local Tracker = {}
ns.Tracker = Tracker

-- 340: the three buttons of the active block in every language (tools/rach_textos.py)
local WIDTH, ROW_H, MAX_ROWS, PAD = 340, 40, 8, 12
local ARROW = 40
local panel
local rows = {}

local STATE_COLOR = {
    ok = "GREEN_FONT_COLOR", met = "GREEN_FONT_COLOR", risk = "ORANGE_FONT_COLOR", failed = "RED_FONT_COLOR",
    progress = "HIGHLIGHT_FONT_COLOR", done = "GREEN_FONT_COLOR",
}
local ORDER = { failed = 1, risk = 2, ok = 3, met = 3, progress = 4, done = 5 }

local function Color(state)
    local c = rawget(_G, STATE_COLOR[state] or "HIGHLIGHT_FONT_COLOR") or HIGHLIGHT_FONT_COLOR
    return c
end

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function Height(fs)
    local ok, h = pcall(fs.GetStringHeight, fs)
    return (ok and tonumber(h)) or 14
end

local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, panel)
    r:SetSize(WIDTH - PAD * 2, ROW_H)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(28, 28)
    r.icon:SetPoint("TOPLEFT", 0, -2)
    r.name = Text(r, "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r, "RIGHT", -50, 0)
    r.name:SetWordWrap(false)
    r.state = Text(r, "GameFontHighlightSmall")
    r.state:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.count = Text(r, "GameFontHighlightSmall", "RIGHT")
    r.count:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -1)
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    r.bar:SetHeight(4)
    r.bar:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, -4)
    r.bar:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.bar.bg = r.bar:CreateTexture(nil, "BACKGROUND")
    r.bar.bg:SetAllPoints()
    r.bar.bg:SetColorTexture(0, 0, 0, 0.5)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button) Tracker.Click(self.id, button, self, false) end)
    r:SetScript("OnEnter", function(self) if self.id and ns.ShowAchievementTip then ns.ShowAchievementTip(self, self.id, "tracker") end end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = r
    return r
end

---The active achievement's block: its name and progress, the objective, our arrow, where, and the buttons.
local function BuildActive(p)
    local a = CreateFrame("Frame", nil, p)
    a:SetWidth(WIDTH - PAD * 2)
    a.head = CreateFrame("Button", nil, a)
    a.head:SetPoint("TOPLEFT")
    a.head:SetPoint("TOPRIGHT")
    a.icon = a.head:CreateTexture(nil, "ARTWORK")
    a.icon:SetSize(28, 28)
    a.icon:SetPoint("TOPLEFT", 0, -2)
    a.name = Text(a.head, "GameFontNormal")
    a.name:SetPoint("TOPLEFT", a.icon, "TOPRIGHT", 6, 0)
    a.name:SetWidth(WIDTH - PAD * 2 - 34 - 50)
    a.name:SetWordWrap(true)         -- two lines, never the game's "..." (the user's print of 02/12)
    a.name:SetMaxLines(2)
    a.count = Text(a.head, "GameFontHighlightSmall", "RIGHT")
    a.count:SetPoint("TOPRIGHT", 0, -1)
    a.bar = ns.Journey.Bar(a.head, WIDTH - PAD * 2 - 34, 9)
    a.head:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    a.head:SetScript("OnClick", function(self, button)
        local s = ns.Guide.CurrentStep()
        if s then Tracker.Click(s.root, button, self, true) end
    end)
    a.head:SetScript("OnEnter", function(self)
        local s = ns.Guide.CurrentStep()
        if s then ns.ShowAchievementTip(self, s.root, "trackerActive") end
    end)
    a.head:SetScript("OnLeave", GameTooltip_Hide)
    a.parent = Text(a, "GameFontHighlightSmall")
    a.parent:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    a.parent:SetWidth(WIDTH - PAD * 2)
    -- our arrow: the game's quest arrow (the one of the minimap), turned toward the objective
    a.arrow = a:CreateTexture(nil, "ARTWORK")
    a.arrow:SetAtlas("minimap-questarrow")
    a.arrow:SetSize(ARROW, ARROW)
    a.dist = Text(a, "GameFontHighlightSmall", "CENTER")
    a.dist:SetWidth(ARROW + 20)
    a.dist:SetPoint("TOP", a.arrow, "BOTTOM", 0, -2)
    a.step = Text(a, "GameFontHighlight")
    a.step:SetWidth(WIDTH - PAD * 2 - ARROW - 14)
    a.step:SetWordWrap(true)
    a.step:SetMaxLines(3)
    a.where = Text(a, "GameFontHighlightSmall")
    a.where:SetWidth(WIDTH - PAD * 2 - ARROW - 14)
    a.where:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    a.note = Text(a, "GameFontHighlightSmall")
    a.note:SetWidth(WIDTH - PAD * 2 - ARROW - 14)
    a.note:SetTextColor(ORANGE_FONT_COLOR:GetRGB())
    -- HOW IT IS DONE (02/12: never "do it as the game says"): our sentence for the kind of objective, then the
    -- achievement's own text (the game's), then the link to Wowhead (locations and the players' tips)
    a.help = Text(a, "GameFontHighlightSmall")
    a.help:SetWidth(WIDTH - PAD * 2)
    a.help:SetWordWrap(true)
    a.desc = Text(a, "GameFontHighlightSmall")
    a.desc:SetWidth(WIDTH - PAD * 2)
    a.desc:SetWordWrap(true)
    a.desc:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    a.wowhead = CreateFrame("Button", nil, a)
    a.wowhead:SetSize(WIDTH - PAD * 2, 14)
    a.wowhead.text = Text(a.wowhead, "GameFontNormalSmall")
    a.wowhead.text:SetPoint("LEFT")
    a.wowhead.text:SetText(L["Wowhead: locations and the players' tips"])
    a.wowhead:SetScript("OnClick", function()
        local s = ns.Guide.CurrentStep()
        if s then ns.ShowWowhead(s.id, s.name) end
    end)
    a.wowhead:SetScript("OnEnter", function(self) self.text:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB()) end)
    a.wowhead:SetScript("OnLeave", function(self) self.text:SetTextColor(NORMAL_FONT_COLOR:GetRGB()) end)
    local function B(label, w, click)
        local b = ns.Style.NewButton(a, label, w, 22)
        b:SetScript("OnClick", click)
        return b
    end
    -- the map pin: a square button with the game's pin, its name in the tooltip (the game's "Map Pin" is too long for a
    -- row of three in German, French or Portuguese: tools/rach_textos.py)
    a.pin = B("", 30, function() local s = ns.Guide.CurrentStep() if s then ns.Guide.Point(s, true) end end)
    a.pin:SetWidth(30)
    a.pin.icon = a.pin:CreateTexture(nil, "OVERLAY")
    a.pin.icon:SetAtlas("Waypoint-MapPin-Tracked")
    a.pin.icon:SetSize(18, 18)
    a.pin.icon:SetPoint("CENTER")
    a.pin:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip_SetTitle(GameTooltip, ns.G("MAP_PIN", "Map Pin"))
        GameTooltip_AddInstructionLine(GameTooltip, L["Click: put the map pin on the objective"])
        GameTooltip:Show()
    end)
    a.pin:SetScript("OnLeave", GameTooltip_Hide)
    a.pin:SetMotionScriptsWhileDisabled(true)
    a.skip = B(L["Skip"], 80, function() ns.Guide.Skip() end)
    a.nextB = B(L["Next"], 80, function() ns.Guide.Next() end)
    -- (05/12, a tester: "pode por um botao de parar de rastrear") the buttons say what they do: "Next" read as "the
    -- next objective" beside Skip; and stopping was only Shift + click or the menu. Stop: a square button with the
    -- game's red X, the game's words in its tooltip.
    local function Tip(b, title, line, instr)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip_SetTitle(GameTooltip, title)
            if line then GameTooltip_AddHighlightLine(GameTooltip, line, true) end
            if instr then GameTooltip_AddInstructionLine(GameTooltip, instr) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        b:SetMotionScriptsWhileDisabled(true)
    end
    Tip(a.skip, L["Skip"], L["Skip this objective: the next one of this achievement comes."])
    Tip(a.nextB, L["Next"], L["Guide the next achievement you track."])
    a.stop = B("", 30, function()
        local s = ns.Guide.CurrentStep()
        if s and s.root then
            ns.Guide.Track(s.root, false)
            if ns.RefreshWindow then ns.RefreshWindow() end
        end
    end)
    a.stop:SetWidth(30)
    a.stop.icon = a.stop:CreateTexture(nil, "OVERLAY")
    a.stop.icon:SetAtlas("common-icon-redx")
    a.stop.icon:SetSize(14, 14)
    a.stop.icon:SetPoint("CENTER")
    Tip(a.stop, ns.G("OBJECTIVES_STOP_TRACKING", "Stop Tracking"), nil, L["Click: stop tracking"])
    a.rule = a:CreateTexture(nil, "ARTWORK")
    ns.Style.Divider(a.rule)
    a.rule:SetHeight(1)
    return a
end

---THE CLICKS of an achievement in the tracker, as the game's own objective tracker does them (02/12, the user: *"pela
---janela do rastreador eu não consigo mais desrastrear"*): Shift + click links it in the chat when the chat box is
---open, else STOPS TRACKING it; right click opens the menu; a click makes it the active one (on the active one: opens
---it in the game's window).
function Tracker.Click(id, button, owner, isActive)
    if not id then return end
    local chatOpen = ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow()
    if button == "RightButton" then
        return Tracker.Menu(owner, id, isActive)
    end
    if IsModifiedClick("CHATLINK") and chatOpen then
        local link = ns.Link(id)
        if link then ns.InsertLink(link) end
    elseif IsModifiedClick("QUESTWATCHTOGGLE") and ns.Guide.IsTracked(id) then
        ns.Guide.Track(id, false)
        if ns.RefreshWindow then ns.RefreshWindow() end
    elseif not isActive and ns.Guide.IsTracked(id) then
        ns.Guide.SetActive(id)
    else
        ns.OpenAchievement(id)
    end
end

---The menu of an achievement in the tracker: the game's own words where it has them (OBJECTIVES_VIEW_ACHIEVEMENT,
---OBJECTIVES_STOP_TRACKING, QUEST_LOG_UNTRACK_ALL), the game's menu (MenuUtil).
function Tracker.Menu(owner, id, isActive)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local info = ns.Info(id)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(info and info.name or "?")
        if not isActive and ns.Guide.IsTracked(id) then
            root:CreateButton(L["Guide this one"], function() ns.Guide.SetActive(id) end)
        end
        if isActive then
            local s = ns.Guide.CurrentStep()
            if s and s.place and s.reachable ~= false then
                root:CreateButton(ns.G("MAP_PIN", "Map Pin"), function() ns.Guide.Point(s, true) end)
            end
            if s and (s.missing or 0) > 1 then root:CreateButton(L["Skip"], function() ns.Guide.Skip() end) end
        end
        root:CreateButton(ns.G("OBJECTIVES_VIEW_ACHIEVEMENT", "Open Achievement"), function() ns.OpenAchievement(id) end)
        if ns.Guide.IsTracked(id) then
            root:CreateButton(ns.G("OBJECTIVES_STOP_TRACKING", "Stop Tracking"), function()
                ns.Guide.Track(id, false)
                if ns.RefreshWindow then ns.RefreshWindow() end
            end)
        end
        root:CreateDivider()
        root:CreateButton(ns.G("QUEST_LOG_UNTRACK_ALL", "Untrack All"), function()
            ns.Guide.UntrackAll()
            if ns.RefreshWindow then ns.RefreshWindow() end
        end)
    end)
end

---COLLAPSED (the game's objective tracker has no close, it has a minimize button): only the header stays, with how
---many are tracked; a click on it (or on the button) opens it again. Kept in the settings.
function Tracker.SetCollapsed(on)
    ns.db.trackerCollapsed = on and true or false
    Tracker.hidden = false
    Tracker.Refresh()
end

function Tracker.IsCollapsed() return ns.db and ns.db.trackerCollapsed and true or false end

local function Build()
    if panel then return panel end
    panel = CreateFrame("Frame", ADDON .. "Tracker", UIParent)
    panel:SetSize(WIDTH, 80)
    panel:SetFrameStrata("MEDIUM")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        ns.db.trackerPos = { p, rp, x, y }
    end)
    local pos = ns.db.trackerPos
    if type(pos) == "table" and pos[1] then
        panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        panel:SetPoint("RIGHT", UIParent, "RIGHT", -60, 60)
    end
    panel.head = ns.Style.Window(panel, { seal = false, subtitle = "", noClose = true })
    panel.head.title:SetText(ns.TITLE)
    -- the game's minimize button of its objective tracker, in place of a close (closed, there was no way back)
    panel.collapse = CreateFrame("Button", nil, panel)
    panel.collapse:SetSize(18, 19)
    panel.collapse:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -8)
    panel.collapse:SetScript("OnClick", function() Tracker.SetCollapsed(not Tracker.IsCollapsed()) end)
    panel.collapse:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip_SetTitle(GameTooltip, ns.TITLE)
        GameTooltip_AddInstructionLine(GameTooltip, Tracker.IsCollapsed() and L["Click: show the tracker"] or L["Click: collapse the tracker"])
        GameTooltip:Show()
    end)
    panel.collapse:SetScript("OnLeave", GameTooltip_Hide)
    panel.count = Text(panel, "GameFontHighlightSmall", "RIGHT")
    panel.count:SetPoint("RIGHT", panel.collapse, "LEFT", -6, 0)
    panel.count:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    panel.active = BuildActive(panel)
    panel.more = Text(panel, "GameFontHighlightSmall")
    panel.more:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    -- the arrow turns as the player turns and walks: a look every 0.05 s while the panel shows
    local acc = 0
    panel:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc < 0.05 then return end
        acc = 0
        Tracker.UpdateArrow()
    end)
    panel:Hide()
    return panel
end

---Turns our arrow toward the active objective and writes the distance (hidden where the game gives no position).
function Tracker.UpdateArrow()
    if not (panel and panel.active:IsShown()) then return end
    local a = panel.active
    local angle, yards = ns.Guide.Arrow()
    if angle then
        a.arrow:SetRotation(angle)
        a.arrow:SetDesaturated(false)
        a.arrow:SetAlpha(1)
        a.dist:SetText(ns.G("IN_GAME_NAVIGATION_RANGE", "%s yds"):format(BreakUpLargeNumbers(math.floor(yards + 0.5))))
    else
        a.arrow:SetRotation(0)
        a.arrow:SetDesaturated(true)
        a.arrow:SetAlpha(0.35)
        a.dist:SetText("")
    end
end

---Draws the active block from `y` down; returns the y under it.
local function DrawActive(s, y)
    local a = panel.active
    a:ClearAllPoints()
    a:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -y)
    local ay = 0
    a.icon:SetTexture(s.icon or 134400)
    a.name:SetText(s.name or "?")
    a.count:SetText((s.need or 0) > 1 and ("%s/%s"):format(BreakUpLargeNumbers(s.have), BreakUpLargeNumbers(s.need)) or "")
    local nameH = math.max(Height(a.name), 14)
    a.bar:SetPoint("TOPLEFT", a.head, "TOPLEFT", 34, -(nameH + 4))
    a.bar:SetValue((s.need or 0) > 0 and s.have / s.need or 0)
    local headH = math.max(32, nameH + 4 + 9 + 2)
    a.head:SetHeight(headH)
    ay = ay + headH + 6
    a.parent:ClearAllPoints()
    if s.root ~= s.id then
        local root = ns.Info(s.root)
        a.parent:SetText(L["Part of: %s"]:format(root and root.name or "?"))
        a.parent:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -ay)
        a.parent:Show()
        ay = ay + Height(a.parent) + 6
    else
        a.parent:Hide()
    end
    a.arrow:ClearAllPoints()
    a.arrow:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -ay)
    local tx = ARROW + 14
    a.step:ClearAllPoints()
    a.step:SetPoint("TOPLEFT", a, "TOPLEFT", tx, -ay)
    a.step:SetText(ns.Guide.StepText(s))
    local ty = ay + Height(a.step) + 4
    a.where:ClearAllPoints()
    a.where:SetPoint("TOPLEFT", a, "TOPLEFT", tx, -ty)
    local where
    if s.travel then
        -- the trip, leg by leg (Travel.lua): what to do now, where, then the next one and the whole way's time
        where = L["Way there (%d to go)"]:format(s.travel.n) .. ": " .. s.travel.text
            .. (s.place and ("|n" .. ns.Guide.PlaceText(s.place)) or "")
            .. (s.travel.after and ("|n" .. L["Then: %s"]:format(s.travel.after)) or "")
            .. "|n" .. L["The whole way: about %s."]:format(ns.Travel.Clock(s.travel.seconds))
    elseif s.timeTravel then
        where = s.timeTravel .. "|n" .. (ns.Guide.PlaceText(s.place) or "")
    elseif s.route then
        where = L["Way there, step %d of %d"]:format(s.route.i, s.route.n) .. ": " .. s.route.text
            .. (s.place and ("|n" .. ns.Guide.PlaceText(s.place)) or "")
    elseif s.area then
        where = (s.inArea and L["You are at the spot: "] or L["Best spot: "]) .. s.area .. "|n" .. (ns.Guide.PlaceText(s.place) or "")
    elseif s.chain then
        -- a chain: its name, the step, and the quest that starts that step (the game's words)
        where = L["Chain %s: step %d of %d — %s"]:format(s.chain.name or "?", s.chain.step, s.chain.total,
            s.chain.questName or "?") .. "|n" .. (ns.Guide.PlaceText(s.place) or "")
    elseif s.spot then
        where = L["In sight: %s"]:format(s.place.name or "?")
    elseif s.toZone then
        where = L["Go to %s"]:format(s.zoneName or "?")
    else
        where = ns.Guide.PlaceText(s.place)
    end
    a.where:SetText(where or "")
    a.where:SetShown(where ~= nil)
    if where then ty = ty + Height(a.where) + 2 end
    a.note:ClearAllPoints()
    if s.reachable == false and not s.timeTravel and not s.travel then
        -- no way found from here (no portal of the travel map joins the two; tools/rotas_viagem.py --check keeps this
        -- from happening for the guides' places): the capital's portal room is the way
        a.note:SetText(L["Go to your faction's capital: its portal room takes you there."])
        a.note:SetPoint("TOPLEFT", a, "TOPLEFT", tx, -ty)
        a.note:Show()
        ty = ty + Height(a.note) + 2
    else
        a.note:Hide()
    end
    ay = math.max(ty, ay + ARROW + 16) + 6
    a.help:ClearAllPoints()
    local help = s.help
    if s.tips and #s.tips > 0 then help = (help and (help .. "|n") or "") .. "• " .. table.concat(s.tips, "|n• ") end
    if help then
        a.help:SetText(help)
        a.help:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -ay)
        a.help:Show()
        ay = ay + Height(a.help) + 4
    else
        a.help:Hide()
    end
    a.desc:ClearAllPoints()
    if s.desc and s.desc ~= "" and s.desc ~= s.text then
        a.desc:SetText(s.desc)
        a.desc:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -ay)
        a.desc:Show()
        ay = ay + Height(a.desc) + 4
    else
        a.desc:Hide()
    end
    a.wowhead:ClearAllPoints()
    -- Wowhead only as an EXTRA, never in place of the way (the user's rule, 02/12): under a guided step it is not shown
    if not s.guide and (not s.place or s.toZone or s.help) then
        a.wowhead:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -ay)
        a.wowhead:Show()
        ay = ay + 16
    else
        a.wowhead:Hide()
    end
    ay = ay + 4
    a.pin:ClearAllPoints()
    a.pin:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -ay)
    a.pin:SetEnabled(s.place ~= nil and s.reachable ~= false)
    a.pin.icon:SetDesaturated(not (s.place ~= nil and s.reachable ~= false))
    a.skip:ClearAllPoints()
    a.skip:SetPoint("LEFT", a.pin, "RIGHT", 6, 0)
    a.skip:SetEnabled((s.missing or 0) > 1)
    a.nextB:ClearAllPoints()
    a.nextB:SetPoint("LEFT", a.skip, "RIGHT", 6, 0)
    a.nextB:SetEnabled(#ns.Guide.Tracked() > 1)
    a.stop:ClearAllPoints()
    a.stop:SetPoint("LEFT", a.nextB, "RIGHT", 6, 0)
    ay = ay + 22 + 10
    a.rule:ClearAllPoints()
    a.rule:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -ay)
    a.rule:SetPoint("TOPRIGHT", a, "TOPRIGHT", 0, -ay)
    ay = ay + 8
    a:SetHeight(ay)
    a:Show()
    Tracker.UpdateArrow()
    return y + ay
end

---The tracked achievements in the order of the panel: the fight's first, then the red, the orange, the rest.
function Tracker.Ordered()
    local list = {}
    local enc = ns.Live.Encounter()
    for id, f in pairs(ns.Live.Followed()) do
        list[#list + 1] = { id = id, f = f, fight = enc and enc.set[id] and 0 or 1 }
    end
    table.sort(list, function(a, b)
        if a.fight ~= b.fight then return a.fight < b.fight end
        local oa, ob = ORDER[a.f.state] or 9, ORDER[b.f.state] or 9
        if oa ~= ob then return oa < ob end
        return a.id < b.id
    end)
    return list
end

function Tracker.Refresh()
    if not ns.db then return end
    local list = Tracker.Ordered()
    local s = ns.Guide and ns.Guide.CurrentStep()
    -- in a fight, the fight's achievements first: the active block waits under the header until the pull ends
    local enc = ns.Live.Encounter()
    if enc then s = nil end
    if not ns.db.tracker or (#list == 0 and not s) or Tracker.hidden then
        if panel then panel:Hide() end
        return
    end
    Build()
    local collapsed = Tracker.IsCollapsed()
    panel.collapse:SetNormalAtlas(collapsed and "ui-questtrackerbutton-expand-all" or "ui-questtrackerbutton-collapse-all")
    panel.collapse:SetPushedAtlas(collapsed and "ui-questtrackerbutton-expand-all-pressed" or "ui-questtrackerbutton-collapse-all-pressed")
    panel.count:SetText(L["%d tracked"]:format(#list))
    if collapsed then
        panel.active:Hide()
        for _, r in ipairs(rows) do r:Hide() end
        panel.more:SetText("")
        panel:SetHeight(36)
        panel:Show()
        return
    end
    local y = 40
    if s then
        y = DrawActive(s, y)
    else
        panel.active:Hide()
    end
    local shown = 0
    for _, it in ipairs(list) do
        if shown >= MAX_ROWS then break end
        if not (s and it.id == s.root) then
            shown = shown + 1
            local r = Row(shown)
            local f = it.f
            r.id = it.id
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -(y + (shown - 1) * ROW_H))
            r.icon:SetTexture(f.icon or 134400)
            r.name:SetText(f.name or "?")
            local c = Color(f.state)
            local text = ns.Live.STATE[f.state] or ""
            if f.timer then
                local left = f.timer.duration - f.timer.elapsed - (GetTime() - f.timer.at)
                if left > 0 then text = text .. "  " .. SecondsToClock(left) end
            end
            -- while you're here: its next objective is close (Guide.Near), worth doing on the way
            local near = ns.Guide and ns.Guide.Near and ns.Guide.Near(it.id)
            if near then
                text = L["Near you: %s"]:format(ns.G("IN_GAME_NAVIGATION_RANGE", "%s yds"):format(
                    BreakUpLargeNumbers(math.floor(near + 0.5))))
                c = GREEN_FONT_COLOR
            end
            r.state:SetText(text)
            r.state:SetTextColor(c:GetRGB())
            local need = (f.need or 0) > 0 and f.need or 1
            r.count:SetText(((f.need or 0) > 1) and ("%d/%d"):format(f.have or 0, f.need) or "")
            r.bar:SetMinMaxValues(0, need)
            r.bar:SetValue(f.have or 0)
            r.bar:SetStatusBarColor(c:GetRGB())
            r:Show()
        end
    end
    for i = shown + 1, #rows do rows[i]:Hide() end
    local others = 0
    for _, it in ipairs(list) do if not (s and it.id == s.root) then others = others + 1 end end
    local extra = others - shown
    panel.more:ClearAllPoints()
    panel.more:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -(y + shown * ROW_H))
    panel.more:SetText(extra > 0 and L["and %d more"]:format(extra) or "")
    panel:SetHeight(y + shown * ROW_H + (extra > 0 and 18 or 0) + PAD)
    panel:Show()
    -- a timer on the screen counts down by itself, one look per second while it runs
    local timed = false
    for i = 1, math.min(#list, MAX_ROWS) do if list[i].f.timer then timed = true end end
    if timed and not Tracker.ticking then
        Tracker.ticking = true
        C_Timer.After(1, function() Tracker.ticking = false Tracker.Refresh() end)
    end
end

---The X: hidden until something new is tracked (an instance, a pull) or the player opens it from the window.
function Tracker.Hide()
    Tracker.hidden = true
    if panel then panel:Hide() end
end

function Tracker.Show()
    Tracker.hidden = false
    if ns.db then ns.db.trackerCollapsed = false end
    Tracker.Refresh()
end

---Shown and open: collapse it; collapsed: open it (the minimap button's menu and /rach tracker).
function Tracker.Toggle()
    if panel and panel:IsShown() and not Tracker.IsCollapsed() then
        Tracker.SetCollapsed(true)
    else
        Tracker.Show()
    end
end

function Tracker.Panel() return panel end

ns.On("PLAYER_LOGIN", function()
    ns.Live.OnChange(Tracker.Refresh)
    ns.On("ENCOUNTER_START", function() Tracker.hidden = false Tracker.Refresh() end)
    ns.On("ZONE_CHANGED_NEW_AREA", function() Tracker.hidden = false Tracker.Refresh() end)
end)
