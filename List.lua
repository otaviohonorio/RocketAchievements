-- RocketAchievements | List.lua
-- The list of the window, made as the Rocket Mount's (the user, 02/12/2026: *"tente deixar a aparencia dele mais
-- semelhante ao mount"*): the same card (Journey.lua and Textures/Card.png, the Mount's own files, at the same size:
-- 887 x 70), the icon round in the renown ring, the column headers that order the list, the number with its bar at
-- the right, and a click that opens the DRAWER under the card -- the achievement's text, what is missing, the reward,
-- why it is easy or hard -- closed by a card with the buttons (follow live, open it in the game's window, Wowhead).
-- Every measure is the Mount's (RocketMount/Window.lua), so the two windows line up.
local ADDON, ns = ...
local L = ns.L
local S = ns.Style

-- THE MOUNT'S GEOMETRY. The card art is 1774 x 140 at 2 px per point: the row's card is 887 x 70, which is the list's
-- width (910) less its borders (3 + 3), the scroll bar (17) -- and that holds only because the list is the Mount's.
local G = {
    SEP_H = 30,                -- the line "Earned (N)" before the earned ones
    LIST_W = 910, SCROLLBAR_W = 17, ROW_PAD = 44, ROW_H = 70, ROW_GAP = 4,
    ROW_ICON = 36, ICON_INSET = 24, HEADER_H = 22, PCT_W = 56, PCT_INSET = 20,
    -- the drawer (tools/arte_cartao_adaptar.py: Drawer.png, the side bands; DrawerStone.png, its stone)
    DRAWER_GAP = -3, DRAWER_X = 5.84, DRAWER_W = 875.32, DRAWER_SIDE = 5.5, DRAWER_PAD = 12,
    FOOT_H = 70, FOOT_OVER = 3, FOOT_GAP = 8, FOOT_RIGHT = 34,
    DRAWER_ART_W = 1751, DRAWER_FILE_W = 2048, DRAWER_BODY_FILE_H = 1024, DRAWER_STONE = 1024,
}
G.ICON_FRAME = math.floor(56 * G.ROW_ICON / 42 + 0.5)                 -- the game's frame is 56 around an icon of 42
G.ROW_W = G.LIST_W - 3 - 3 - G.SCROLLBAR_W - G.ROW_PAD                 -- 843: the row's own frame (the card is 887)
G.NAME_X = G.ICON_INSET + G.ROW_ICON + 14 - G.ROW_PAD                  -- 30
G.PCT_X = G.ROW_W - G.PCT_INSET - G.PCT_W
-- THE COLUMNS (x from the row's frame). The line under the name holds the reward: the longest of the game in ptBR
-- ("Farewell to Arms", 634 px at 10) fits in two lines of 360 (the rest of a longer one is in the drawer).
G.COLS = {
    { key = "name", x = G.NAME_X, w = 360 },
    { key = "cat", x = 400, w = 160 },
    { key = "diff", x = 570, w = 84 },
    { key = "pts", x = 664, w = 50, justify = "RIGHT" },
    { key = "pct", x = G.PCT_X, w = G.PCT_W, justify = "RIGHT" },
}
G.DRAWER_TEXT_X = G.ICON_INSET + G.ROW_ICON + 14 - G.DRAWER_X
G.DRAWER_TEXT_W = 640
G.DRAWER_TEXT_TOP = -G.DRAWER_GAP + G.DRAWER_PAD
ns.ListGeometry = G

local COL = {}
for _, c in ipairs(G.COLS) do COL[c.key] = c end

local EASE_COLOR = { easy = "GREEN_FONT_COLOR", medium = "YELLOW_FONT_COLOR", hard = "ORANGE_FONT_COLOR" }
local STATE_COLOR = { failed = "RED_FONT_COLOR", risk = "ORANGE_FONT_COLOR", ok = "GREEN_FONT_COLOR", met = "GREEN_FONT_COLOR" }
local SUB_LINES = 2
local MAX_CRITERIA = 8

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function Color(name) return rawget(_G, name) or HIGHLIGHT_FONT_COLOR end

local function CategoryName(cat)
    local ok, name = pcall(GetCategoryInfo, cat)
    return ok and ns.Plain(name) or ""
end

---Fills a two-line text by whole words from its start; what does not fit is left out (the drawer and the tooltip have
---it whole). Never the game's "...": the user's rule of 22/10 (lesson of the Rocket Mount's FitWhy).
local function Fit(fs, text, width)
    fs:SetText(text)
    local okT, cut = pcall(function() return fs:IsTruncated() end)
    if okT and cut == false then return end
    local words = {}
    for w in text:gmatch("%S+") do words[#words + 1] = w end
    local room = width * SUB_LINES * 0.9
    local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
    for n = #words - 1, 1, -1 do
        fs:SetText(table.concat(words, " ", 1, n))
        local okC, c = pcall(function() return fs:IsTruncated() end)
        local okW, w = pcall(measure, fs)
        if (okC and c == false) or ((not okC or c == nil) and okW and type(w) == "number" and w <= room) then return end
    end
end

--------------------------------------------------------------------------------
-- One list
--------------------------------------------------------------------------------
local ListMixin = {}

---@param page Frame the tab's page
---@param opts table { key = the list's name (its order is kept in ns.db.sort[key]), top = the headers' y,
---  bottom = the list's bottom from the page's bottom, follow = true for the Following tab (the state instead of the
---  difficulty), empty = text when there is nothing }
function ns.NewList(page, opts)
    local list = setmetatable({ page = page, key = opts.key, follow = opts.follow, rows = {} }, { __index = ListMixin })
    list.headers = {}
    -- the list's top, a point that moves (SetTop): a row of buttons over the list pushes it down
    list.anchor = CreateFrame("Frame", nil, page)
    list.anchor:SetSize(1, 1)
    list.anchor:SetPoint("TOPLEFT", page, "TOPLEFT", 0, opts.top)
    list.baseTop = opts.top
    local labels = {
        name = ns.G("ACHIEVEMENTS", "Achievements"), cat = ns.G("CATEGORY", "Category"),
        diff = opts.follow and L["State"] or L["Difficulty"], pts = L["Points"], pct = "%",
    }
    for _, c in ipairs(G.COLS) do
        local h = CreateFrame("Button", nil, page)
        h:SetSize(c.w, G.HEADER_H - 4)
        h:SetPoint("TOPLEFT", list.anchor, "TOPLEFT", 4 + 3 + G.ROW_PAD + c.x, 0)
        h.text = Text(h, "GameFontNormalSmall", c.justify)
        h.text:SetAllPoints()
        h.text:SetText(labels[c.key])
        h.arrow = h:CreateTexture(nil, "ARTWORK")
        h.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        h.arrow:SetSize(9, 8)
        h.arrow:Hide()
        h.key, h.justify = c.key, c.justify
        h:SetHighlightTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight", "ADD")
        h:SetScript("OnClick", function(self) list:SortBy(self.key) end)
        h:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip_SetTitle(GameTooltip, labels[self.key])
            GameTooltip_AddInstructionLine(GameTooltip, L["Click: order the list by this column (again: the recommended order)"])
            GameTooltip:Show()
        end)
        h:SetScript("OnLeave", GameTooltip_Hide)
        list.headers[c.key] = h
    end

    local top = -G.HEADER_H      -- from the anchor
    local box = CreateFrame("Frame", nil, page, "WowScrollBoxList")
    local bar = CreateFrame("EventFrame", nil, page, "MinimalScrollBar")
    bar:SetPoint("TOPRIGHT", list.anchor, "TOPLEFT", 4 + G.LIST_W - 3, top)
    bar:SetPoint("BOTTOMRIGHT", page, "BOTTOMLEFT", 4 + G.LIST_W - 3, opts.bottom + 3)
    local view = CreateScrollBoxListLinearView()
    view:SetPadding(0, 0, G.ROW_PAD, 0, G.ROW_GAP)
    view:SetElementExtentCalculator(function(_, item) return list:Extent(item) end)
    view:SetElementFactory(function(factory, item)
        if item.sep then
            factory("Frame", function(row, it) list:FillSep(row, it) end)
        else
            factory("Button", function(row, it) list:Fill(row, it) end)
        end
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(box, bar,
        { CreateAnchor("TOPLEFT", list.anchor, "TOPLEFT", 4 + 3, top),
          CreateAnchor("BOTTOMRIGHT", page, "BOTTOMLEFT", 4 + G.LIST_W - 3 - G.SCROLLBAR_W, opts.bottom + 3) },
        { CreateAnchor("TOPLEFT", list.anchor, "TOPLEFT", 4 + 3, top),
          CreateAnchor("BOTTOMRIGHT", page, "BOTTOMLEFT", 4 + G.LIST_W - 3, opts.bottom + 3) })
    list.box, list.bar, list.view = box, bar, view

    list.empty = Text(page, "GameFontHighlight", "CENTER")
    list.empty:SetPoint("TOP", list.anchor, "TOPLEFT", G.LIST_W / 2 + 4, top - 60)
    list.empty:SetWidth(G.LIST_W - 120)
    list.empty:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    list.emptyText = opts.empty
    -- under the text, when the filter hides what would show (the earned ones): the button that shows them again
    list.emptyButton = S.SkinButton(CreateFrame("Button", nil, page, "UIPanelButtonTemplate"))
    list.emptyButton:SetPoint("TOP", list.empty, "BOTTOM", 0, -14)
    list.emptyButton:SetHeight(22)
    list.emptyButton:Hide()

    list:BuildDrawer()
    list:UpdateHeaders()
    return list
end

---Moves the list's top `down` pixels under where it was made (0: back to its place).
function ListMixin:SetTop(down)
    self.anchor:ClearAllPoints()
    self.anchor:SetPoint("TOPLEFT", self.page, "TOPLEFT", 0, self.baseTop - (down or 0))
end

function ListMixin:Sort()
    local by = ns.db and ns.db.sort and ns.db.sort[self.key]
    return by or "score"
end

function ListMixin:SortBy(key)
    ns.db.sort = type(ns.db.sort) == "table" and ns.db.sort or {}
    if self:Sort() == key then ns.db.sort[self.key] = nil else ns.db.sort[self.key] = key end
    self:UpdateHeaders()
    if ns.RefreshWindow then ns.RefreshWindow() end
end

---The header's arrow on the column that orders the list (none on the recommended order).
function ListMixin:UpdateHeaders()
    local by = self:Sort()
    for key, h in pairs(self.headers) do
        h.arrow:SetShown(by == key)
        h.arrow:ClearAllPoints()
        if h.justify == "RIGHT" then
            local ok, sw = pcall(h.text.GetStringWidth, h.text)
            sw = ok and tonumber(sw) or 0
            h.arrow:SetPoint("RIGHT", h, "RIGHT", -(sw + 3), 0)
        else
            local ok, sw = pcall(h.text.GetStringWidth, h.text)
            sw = ok and tonumber(sw) or 0
            h.arrow:SetPoint("LEFT", h, "LEFT", sw + 3, 0)
        end
    end
end

function ListMixin:SetShown(on)
    for _, h in pairs(self.headers) do h:SetShown(on) end
    self.box:SetShown(on)
    self.bar:SetShown(on)
    if not on then self.empty:Hide() self.emptyButton:Hide() end
end

---The button under the empty list's text (nil: none): `label`, `onClick`.
function ListMixin:SetEmptyAction(label, onClick)
    self.emptyAction = label and { label, onClick } or nil
end

---The items: Scan entries (or, on the Following tab, { entry, state, source }). Keeps the scroll.
function ListMixin:SetItems(items, emptyText)
    self.items = items
    local open = self.open
    if open then
        local still = false
        for _, it in ipairs(items) do if self:Id(it) == open then still = true break end end
        if not still then self.open = nil end
    end
    self.box:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants.RetainScrollPosition)
    self.empty:SetText(#items == 0 and (emptyText or self.emptyText or "") or "")
    self.empty:SetShown(#items == 0)
    local act = #items == 0 and self.emptyAction
    if act then
        local b = self.emptyButton
        b:SetText(act[1])
        local tw = b.GetTextWidth and tonumber(b:GetTextWidth()) or 0
        b:SetWidth(math.max(140, tw + 30))
        b:SetScript("OnClick", act[2])
    end
    self.emptyButton:SetShown(act and true or false)
end

function ListMixin:Redraw()
    if self.items then
        self.box:SetDataProvider(CreateDataProvider(self.items), ScrollBoxConstants.RetainScrollPosition)
    end
end

function ListMixin:Id(item) return item.entry and item.entry.id or item.id end
local function Entry(item) return item.entry or item end

function ListMixin:Extent(item)
    if item.sep then return G.SEP_H end
    if self.open and self:Id(item) == self.open then
        return G.ROW_H + G.DRAWER_GAP + self:DrawerHeight()
    end
    return G.ROW_H
end

--------------------------------------------------------------------------------
-- The row
--------------------------------------------------------------------------------
local seed = 0
-- Which recycled frames were already built: a table of our own (a field on the frame would read as set in the
-- harness, where every unknown field answers a function -- the Mount's lesson)
local built = setmetatable({}, { __mode = "k" })
local function BuildRow(list, row)
    if built[row] then return end
    built[row] = true
    row:SetSize(G.ROW_W, G.ROW_H)
    row.top = CreateFrame("Frame", nil, row)
    row.top:SetPoint("TOPLEFT")
    row.top:SetPoint("TOPRIGHT")
    row.top:SetHeight(G.ROW_H)
    row.cardBox = CreateFrame("Frame", nil, row)
    row.cardBox:SetPoint("TOPLEFT", row.top, "TOPLEFT", -G.ROW_PAD, 0)
    row.cardBox:SetPoint("BOTTOMRIGHT", row.top, "BOTTOMRIGHT", 0, 0)
    seed = seed + 1
    row.card = ns.Journey.Card(row, row.cardBox, G.ROW_H, seed)
    row.icon = row:CreateTexture(nil, "BORDER")
    row.icon:SetSize(G.ROW_ICON, G.ROW_ICON)
    row.icon:SetPoint("LEFT", row.top, "LEFT", G.ICON_INSET - G.ROW_PAD, 0)
    row.ring = ns.Journey.Ring(row, row.icon, G.ICON_FRAME)
    -- followed live: the game's own tracked pin on the ring
    row.watch = row:CreateTexture(nil, "OVERLAY")
    row.watch:SetSize(16, 16)
    row.watch:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -6, 6)
    row.watch:SetAtlas("Waypoint-MapPin-Tracked")
    if row.SetHitRectInsets then row:SetHitRectInsets(-G.ROW_PAD, 0, 0, 0) end

    row.name = Text(row, "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.top, "TOPLEFT", G.NAME_X, -13)
    row.name:SetWidth(COL.name.w)
    row.name:SetWordWrap(false)
    -- the line under the name: the reward, else the description; white on the card (the Mount's, 04/11)
    row.sub = Text(row, "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.sub:SetWidth(COL.name.w)
    row.sub:SetWordWrap(true)
    row.sub:SetMaxLines(SUB_LINES)
    row.cat = Text(row, "GameFontHighlightSmall")
    row.cat:SetPoint("LEFT", row.top, "LEFT", COL.cat.x, 0)
    row.cat:SetWidth(COL.cat.w)
    row.cat:SetMaxLines(2)
    row.diff = Text(row, "GameFontHighlightSmall")
    row.diff:SetPoint("LEFT", row.top, "LEFT", COL.diff.x, 0)
    row.diff:SetWidth(COL.diff.w)
    row.diff:SetMaxLines(2)
    row.pts = Text(row, "GameFontHighlightLarge", "RIGHT")
    row.pts:SetPoint("RIGHT", row.top, "LEFT", COL.pts.x + COL.pts.w, 0)
    row.pts:SetWidth(COL.pts.w)
    row.pct = Text(row, "GameFontHighlight", "RIGHT")
    row.pct:SetPoint("RIGHT", row.top, "RIGHT", -G.PCT_INSET, 6)
    row.pct:SetWidth(G.PCT_W)
    row.bar = ns.Journey.Bar(row, G.PCT_W, 9)
    row.bar:SetPoint("TOPRIGHT", row.pct, "BOTTOMRIGHT", 0, -4)
    row.date = Text(row, "GameFontHighlightSmall", "RIGHT")
    row.date:SetPoint("TOPRIGHT", row.pct, "BOTTOMRIGHT", 0, -16)
    row.date:SetTextColor(GREEN_FONT_COLOR:GetRGB())
    row.check = row:CreateTexture(nil, "OVERLAY")
    row.check:SetAtlas("event-scheduler-green-checkmark-2x")
    row.check:SetSize(22, 20)
    row.check:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 6, -4)

    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", function(self)
        local e = self.entry
        if not e then return end
        if IsModifiedClick("CHATLINK") then
            local link = ns.Link(e.id)
            if link then ns.InsertLink(link) end
            return
        end
        list.open = (list.open ~= e.id) and e.id or nil
        list:Redraw()
    end)
    row:SetScript("OnEnter", function(self)
        if self.card.state ~= "selected" then self.card:SetState("hover") end
        if self.entry then ns.ShowAchievementTip(self, self.entry.id, "row") end
    end)
    row:SetScript("OnLeave", function(self)
        if self.card.state == "hover" then self.card:SetState("normal") end
        GameTooltip_Hide()
    end)
end

---The line before the earned ones: "Earned (N)" on the quest tracker's header band, centred.
function ListMixin:FillSep(row, item)
    if not built[row] then
        built[row] = true
        row.band = row:CreateTexture(nil, "ARTWORK", nil, -1)
        row.band:SetAtlas("ui-questtracker-secondary-objective-header")
        row.band:SetSize(320, 32)
        row.band:SetPoint("CENTER")
        row.text = Text(row, "GameFontNormal", "CENTER")
        row.text:SetPoint("CENTER", row, "CENTER", 0, 1)
    end
    row:SetSize(G.ROW_W, G.SEP_H)
    row.text:SetText(item.text or "")
end

-- An earned one: the card without colour, the icon in colour with the game's green check, 100% and the date in green.
local function Done(row, on)
    row.card.art:SetDesaturated(on)
    row.card.art:SetVertexColor(on and 0.55 or 1, on and 0.55 or 1, on and 0.55 or 1)
    row.check:SetShown(on)
    row.date:SetShown(on)
    row.bar.fill:SetDesaturated(on)
    row.bar.fill:SetVertexColor(on and 0.1 or 1, on and 1 or 1, on and 0.1 or 1)
    local c = on and LIGHTGRAY_FONT_COLOR or NORMAL_FONT_COLOR
    row.name:SetTextColor(c:GetRGB())
end

function ListMixin:Fill(row, item)
    BuildRow(self, row)
    local e = Entry(item)
    row.entry = e
    row.icon:SetTexture(e.icon or 134400)
    row.name:SetText(e.name or "?")
    Fit(row.sub, e.reward or e.description or "", COL.name.w)
    row.cat:SetText(CategoryName(e.category))
    if self.follow then
        local c = Color(STATE_COLOR[item.state] or "HIGHLIGHT_FONT_COLOR")
        local why = (item.source == "encounter" and L["this fight"]) or (item.source == "instance" and L["this place"])
            or L["chosen by you"]
        row.diff:SetText(c:WrapTextInColorCode(ns.Live.STATE[item.state] or "") .. "|n" .. why)
    else
        local c = Color(EASE_COLOR[e.ease] or "HIGHLIGHT_FONT_COLOR")
        row.diff:SetText(c:WrapTextInColorCode(ns.EASE_TEXT[e.ease] or ""))
    end
    row.pts:SetText((e.points or 0) > 0 and tostring(e.points) or "")
    local share = (e.need or 0) > 0 and (e.have or 0) / e.need or 0
    row.pct:SetText(("%d%%"):format(math.floor(share * 100)))
    row.bar:SetValue(share)
    local done = e.done == true
    Done(row, done)
    if done then
        row.pct:SetText(GREEN_FONT_COLOR:WrapTextInColorCode("100%"))
        row.date:SetText(ns.Summary.Date(e))
        row.diff:SetText(LIGHTGRAY_FONT_COLOR:WrapTextInColorCode(ns.EASE_TEXT[e.ease] or ""))
    end
    row.watch:SetShown(not done and ns.Live.IsWatched(e.id))
    local open = self.open == e.id
    row.card:SetState(open and "selected" or "normal")
    row:SetHeight(open and self:Extent(item) or G.ROW_H)
    row.cardBox:SetSize(G.ROW_W + G.ROW_PAD, G.ROW_H)
    self:PlaceDrawer(row, open)
end

--------------------------------------------------------------------------------
-- The drawer: one per list, moved to the open row
--------------------------------------------------------------------------------
function ListMixin:BuildDrawer()
    local d = CreateFrame("Frame", nil, self.box)
    d:Hide()
    d.bg = d:CreateTexture(nil, "BACKGROUND", nil, -8)
    d.bg:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\Textures\\DrawerStone.png")
    d.bg:SetPoint("TOPLEFT", d, "TOPLEFT", G.DRAWER_SIDE - 1, 0)
    d.bg:SetPoint("TOPRIGHT", d, "TOPRIGHT", -(G.DRAWER_SIDE - 1), 0)
    d.body = d:CreateTexture(nil, "BACKGROUND", nil, -6)
    d.body:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\Textures\\Drawer.png")
    d.body:SetPoint("TOPLEFT")
    d.body:SetPoint("TOPRIGHT")
    d.foot = CreateFrame("Frame", nil, d)
    d.foot:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", -G.DRAWER_X, 0)
    d.foot:SetSize(G.ROW_W + G.ROW_PAD, G.FOOT_H)
    d.foot.art = d.foot:CreateTexture(nil, "BACKGROUND", nil, -5)
    d.foot.art:SetAllPoints(d.foot)
    d.foot.art:SetTexture(ns.Journey.CARD_FILE)
    local A = ns.Journey.CARD_ART
    d.foot.art:SetTexCoord(0, A[1] / A[3], 0, A[2] / A[4])

    d.text = CreateFrame("Frame", nil, d)
    d.text:SetPoint("TOPLEFT", d, "TOPLEFT", G.DRAWER_TEXT_X, -G.DRAWER_TEXT_TOP)
    d.text:SetSize(G.DRAWER_TEXT_W, 1)
    d.blocks = {}

    local function Button(label, width)
        local b = S.SkinButton(CreateFrame("Button", nil, d.foot, "UIPanelButtonTemplate"))
        b:SetSize(width, 22)
        b.minW = width
        if label then b:SetText(label) end
        return b
    end
    -- THE ONE BUTTON (02/12: "o guiar, rastrear e rota podem ser o mesmo botão"): Track puts it in the tracker, which
    -- guides the active one objective by objective (Guide.lua) and brings the tracker back even when closed on its X
    d.follow = Button(nil, 110)
    d.follow:SetScript("OnClick", function()
        local id = d.id
        if not id then return end
        ns.Guide.Track(id, not ns.Live.IsWatched(id))
        if ns.Live.IsWatched(id) and ns.Tracker then ns.Tracker.Show() end
        if ns.RefreshWindow then ns.RefreshWindow() end
    end)
    d.openAch = Button(L["Open the achievement"], 150)
    d.openAch:SetScript("OnClick", function() if d.id then ns.OpenAchievement(d.id) end end)
    d.wowhead = Button("Wowhead", 100)
    d.wowhead:SetScript("OnClick", function() if d.id then ns.ShowWowhead(d.id, d.name) end end)
    d.buttons = { d.wowhead, d.openAch, d.follow }      -- from the right
    self.drawer = d
end

local function Block(d, i)
    local b = d.blocks[i]
    if b then return b end
    b = {}
    b.label = Text(d.text, "GameFontNormal")
    b.label:SetWidth(G.DRAWER_TEXT_W)
    b.value = Text(d.text, "GameFontHighlight")
    b.value:SetWidth(G.DRAWER_TEXT_W)
    b.value:SetWordWrap(true)
    d.blocks[i] = b
    return b
end

---The blocks of one achievement's drawer: its text, what is missing, the reward, why the estimate says what it says.
function ns.DrawerBlocks(e)
    local out = {}
    if e.description and e.description ~= "" then out[#out + 1] = { nil, e.description } end
    local crit = ns.Criteria(e.id)
    local missing, lines = 0, {}
    for _, c in ipairs(crit) do
        if not c.done then
            missing = missing + 1
            if #lines < MAX_CRITERIA then
                local t = c.text ~= "" and c.text or (c.qtyText or "")
                if c.req and c.req > 1 then t = ("%s (%s/%s)"):format(t, BreakUpLargeNumbers(c.qty), BreakUpLargeNumbers(c.req)) end
                lines[#lines + 1] = "|cffff2020x|r  " .. t
            end
        end
    end
    if missing > MAX_CRITERIA then lines[#lines + 1] = L["and %d more"]:format(missing - MAX_CRITERIA) end
    if #crit > 1 and missing > 0 then
        out[#out + 1] = { L["Criteria — %d of %d missing"]:format(missing, #crit), table.concat(lines, "|n") }
    end
    if e.reward then out[#out + 1] = { ns.G("REWARD", "Reward"), e.reward } end
    local why = ns.Scan.Reasons(e)
    if #why > 0 then
        out[#out + 1] = { L["Why this estimate"], table.concat(why, "|n") }
    end
    return out
end

local function Height(fs)
    local ok, h = pcall(fs.GetStringHeight, fs)
    return (ok and tonumber(h)) or 14
end

---Fills the drawer's text for `e` and returns its height.
function ListMixin:FillDrawer(e)
    local d = self.drawer
    d.id, d.name = e.id, e.name
    local y = 0
    local blocks = ns.DrawerBlocks(e)
    for i, b in ipairs(blocks) do
        local blk = Block(d, i)
        blk.label:ClearAllPoints()
        blk.value:ClearAllPoints()
        if b[1] then
            blk.label:SetPoint("TOPLEFT", d.text, "TOPLEFT", 0, -y)
            blk.label:SetText(b[1])
            blk.label:Show()
            y = y + Height(blk.label) + 4
        else
            blk.label:Hide()
        end
        blk.value:SetPoint("TOPLEFT", d.text, "TOPLEFT", 0, -y)
        blk.value:SetText(b[2])
        blk.value:Show()
        y = y + Height(blk.value) + 12
    end
    for i = #blocks + 1, #d.blocks do
        d.blocks[i].label:Hide()
        d.blocks[i].value:Hide()
    end
    d.follow:SetText(ns.Live.IsWatched(e.id) and L["Stop tracking"] or L["Track"])
    d.follow:SetShown(not e.done)
    d.buttons = e.done and { d.wowhead, d.openAch } or { d.wowhead, d.openAch, d.follow }
    -- each button the width of its text in the player's language (at least its own), laid from the right
    local x = -G.FOOT_RIGHT
    for _, b in ipairs(d.buttons) do
        local tw = b.GetTextWidth and tonumber(b:GetTextWidth()) or 0
        b:SetWidth(math.max(b.minW, tw + 30))
        b:ClearAllPoints()
        b:SetPoint("RIGHT", d.foot, "RIGHT", x, 0)
        x = x - b:GetWidth() - G.FOOT_GAP
    end
    self.textH = math.max(y - 12, 0)
    return self.textH
end

function ListMixin:DrawerHeight()
    return math.max(G.DRAWER_TEXT_TOP + (self.textH or 0) + G.DRAWER_PAD + G.FOOT_H - G.FOOT_OVER, G.FOOT_H)
end

function ListMixin:PlaceDrawer(row, open)
    local d = self.drawer
    if open then
        if rawget(d, "owner") ~= row then
            d:SetParent(row)
            d:ClearAllPoints()
            d:SetPoint("TOPLEFT", row.top, "BOTTOMLEFT", -G.ROW_PAD + G.DRAWER_X, -G.DRAWER_GAP)
            d.owner = row
        end
        local before = self.textH
        self:FillDrawer(row.entry)
        local h = self:DrawerHeight()
        d:SetSize(G.DRAWER_W, h)
        local bodyH = math.max(h - G.FOOT_H + G.FOOT_OVER, 0.01)
        d.body:SetHeight(bodyH)
        d.body:SetTexCoord(0, G.DRAWER_ART_W / G.DRAWER_FILE_W, 0, math.min(1, bodyH * 2 / G.DRAWER_BODY_FILE_H))
        local stoneW = G.DRAWER_W - 2 * (G.DRAWER_SIDE - 1)
        d.bg:SetHeight(bodyH)
        d.bg:SetTexCoord(0, math.min(1, stoneW / G.DRAWER_STONE), 0, math.min(1, bodyH / G.DRAWER_STONE))
        d:Show()
        -- the height measured is the one the row got: when the text came out another height, the row is drawn again
        if before ~= self.textH and not self.redrawing then
            self.redrawing = true
            C_Timer.After(0, function() self.redrawing = nil self:Redraw() end)
        end
    elseif rawget(d, "owner") == row then
        d:Hide()
        d.owner = nil
    end
end
