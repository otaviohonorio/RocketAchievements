-- RocketAchievements | Minimap.lua
-- The minimap button that opens the options window, drawn like the other Rocket addons' buttons (RocketLab and
-- RocketMeter Minimap.lua: the game's ring at 50, its dark disc at 24, the icon at 18, all centred) with the addon's
-- own logo (Textures/Minimap.png, the seal). The position is kept as an angle and the radius follows
-- the minimap's size, so it survives an enlarged minimap. The options window has the box that hides it.
local ADDON, ns = ...
local L = ns.L

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local DEFAULT_ANGLE = 270       -- the other Rocket buttons start at 200, 210, 235 and 250
local ICON = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\Minimap.png"
local button


local function UpdatePosition()
    local angle = math.rad(ns.db.minimap.angle or DEFAULT_ANGLE)
    ns.Style.MinimapPoint(button, angle)   -- round or square: Style.lua (26/11)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local px, py = GetCursorPosition()
    px, py = px / scale, py / scale
    ns.db.minimap.angle = math.deg(math.atan2(py - my, px - mx)) % 360
    UpdatePosition()
end

-- The state line of the tooltip: how many achievements are followed now.
local function StateText()
    local n = 0
    for _ in pairs(ns.Live and ns.Live.Followed() or {}) do n = n + 1 end
    return L["Tracked now: %d"]:format(n)
end

function MinimapButton.Create()
    if button then return button end
    button = CreateFrame("Button", ADDON .. "MinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("AnyUp")
    button:RegisterForDrag("LeftButton")
    button:SetMovable(true)

    local disc = button:CreateTexture(nil, "BACKGROUND")
    disc:SetSize(24, 24)
    disc:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    disc:SetPoint("CENTER", button, "CENTER")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", button, "CENTER")
    icon:SetTexture(ICON)
    icon:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", OnDragUpdate) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then return MinimapButton.Menu(self) end
        ns.ToggleWindow()
    end)
    button:SetScript("OnEnter", function(self)
        -- The minimap tooltip of every Rocket addon (13/10, the visual identity): the title; the state, white; a
        -- blank line; one green line per action, the verb in the infinitive. No "drag to move".
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip_SetTitle(GameTooltip, ns.TITLE)
        GameTooltip_AddHighlightLine(GameTooltip, StateText())
        GameTooltip_AddBlankLineToTooltip(GameTooltip)
        GameTooltip_AddInstructionLine(GameTooltip, L["Click: open the window"])
        GameTooltip_AddInstructionLine(GameTooltip, L["Right-click: the tracker and more options"])
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)

    ns.Style.MinimapFollow(UpdatePosition)
    UpdatePosition()
    button:SetShown(ns.db.minimapButton ~= false)
    return button
end

---THE MENU of the right click (02/12, the user: *"quando fecho essa janela do rastreador não consigo abrir de volta (...)
---clique com opções no icone no minimapa"*): the window, the tracker shown or collapsed, the tracking tab, untrack all.
function MinimapButton.Menu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return ns.Tracker.Toggle() end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(ns.TITLE)
        root:CreateButton(L["Open the window"], function() ns.ToggleWindow() end)
        local open = ns.Tracker.Panel() and ns.Tracker.Panel():IsShown() and not ns.Tracker.IsCollapsed()
        root:CreateButton(open and L["Collapse the tracker"] or L["Show the tracker"], function() ns.Tracker.Toggle() end)
        root:CreateButton(L["Tracked achievements"], function()
            if not (ns.Window() and ns.Window():IsShown()) then ns.ToggleWindow() end
            ns.SetWindowTab("follow")
        end)
        root:CreateDivider()
        root:CreateButton(ns.G("QUEST_LOG_UNTRACK_ALL", "Untrack All"), function() ns.Guide.UntrackAll() end)
    end)
end

---The box of the options window.
function MinimapButton.SetHidden(hide)
    ns.db.minimapButton = not hide
    if button then button:SetShown(not hide) end
end

ns.On("PLAYER_LOGIN", MinimapButton.Create)
