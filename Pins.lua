-- RocketAchievements | Pins.lua
-- THE GUIDE ON THE MAPS (the user, 02/12/2026: *"eu quero ver o guia, guiando mesmo, mostrando os caminhos, minimapa,
-- mapa mundi, setas, caminhos"*): the points of the ACTIVE achievement's guide -- its route (portals, ways in, numbered
-- in order), its farming areas, and the objective now -- drawn on the world map (a data provider of the game's map, the
-- Rocket Mount's way: MapPins.lua) and on the minimap (pins that follow the player, at the minimap's own scale; at the
-- edge when far, like the game's quest arrows there).
--
-- The world map is never opened nor changed by code (the Mount's rule of 02/10): the provider only draws when the
-- PLAYER opens it, and redraws itself (its own RefreshAllData, never the map's RefreshAllDataProviders).
local ADDON, ns = ...
local L = ns.L

local Pins = {}
ns.Pins = Pins
local TEMPLATE = "RocketAchievementsMapPinTemplate"

-- the game's art for each kind of point (tools/ver_atlas.py --check)
local ATLAS = {
    portal = "mageportalalliance", flight = "FlightMaster_Argus-Taxi_Frame_Yellow", console = "FlightMaster_VindicaarArgus-TaxiNode_Neutral",
    npc = "Waypoint-MapPin-Untracked", entrance = "Waypoint-MapPin-Untracked", walk = "Waypoint-MapPin-Untracked",
    ship = "Waypoint-MapPin-Untracked",
    kill = "vignettekill", rare = "vignettekillelite", loot = "vignetteloot", event = "vignettekill",
    fish = "Waypoint-MapPin-Untracked", gather = "Waypoint-MapPin-Untracked",
    now = "Waypoint-MapPin-Tracked",
}
Pins.ATLAS = ATLAS

---Every point to draw now: { m, x, y, kind, label, n (the step's number), r (an area's radius, percent), now }.
function Pins.Points()
    local out = {}
    local s = ns.Guide and ns.Guide.CurrentStep()
    if not s then return out end
    local g = ns.Guide.GuideOf and ns.Guide.GuideOf(s)
    if g then
        for i, st in ipairs(g.route or {}) do
            if st.m then
                out[#out + 1] = { m = st.m, x = st.x, y = st.y, kind = st.kind, label = ns.Guide.Tx(st.text), n = i }
            end
        end
        local doneAssets = ns.Guide.DoneAssets(g)
        for _, a in ipairs(g.areas or {}) do
            if not ns.Guide.AreaGot(a, doneAssets) then
                out[#out + 1] = { m = a.m, x = a.x, y = a.y, r = a.r, kind = a.kind, label = ns.Guide.Tx(a.text) }
            end
        end
    end
    -- the trip (Travel.lua): every leg that starts at a place (a portal, a passage), numbered in order
    if s.travel then
        for i, leg in ipairs(s.travel.legs) do
            if leg.place and i > 1 then
                out[#out + 1] = { m = leg.place.m, x = leg.place.x, y = leg.place.y, kind = "portal",
                                  label = ns.Travel.LegText(leg), n = i }
            end
        end
    end
    if s.place and s.reachable ~= false then
        out[#out + 1] = { m = s.place.m, x = s.place.x, y = s.place.y, kind = "now",
                          label = ns.Guide.StepText(s), now = true }
    end
    return out
end

--------------------------------------------------------------------------------
-- The world map
--------------------------------------------------------------------------------
RocketAchievementsMapPinMixin = CreateFromMixins and MapCanvasPinMixin and CreateFromMixins(MapCanvasPinMixin) or {}

function RocketAchievementsMapPinMixin:OnLoad()
    if self.UseFrameLevelType then self:UseFrameLevelType("PIN_FRAME_LEVEL_AREA_POI") end
end

function RocketAchievementsMapPinMixin:OnAcquired(p)
    self.p = p
    self:SetPosition(p.x / 100, p.y / 100)
    self.Icon:SetAtlas(ATLAS[p.kind] or ATLAS.walk)
    local size = p.now and 26 or 22
    self.Icon:SetSize(size, size)
    self.Number:SetText(p.n and tostring(p.n) or "")
    -- an area: a soft round glow of its size under the skull (the map's own canvas size makes percent into points)
    if p.r and self.GetMap then
        local map = self:GetMap()
        local w = map and map.ScrollContainer and map.ScrollContainer.Child and map.ScrollContainer.Child:GetWidth()
        if type(w) == "number" and w > 0 then
            local d = w * p.r * 2 / 100
            self.Area:SetSize(d, d)
            self.Area:Show()
        else
            self.Area:Hide()
        end
    else
        self.Area:Hide()
    end
end

function RocketAchievementsMapPinMixin:OnMouseEnter()
    local p = self.p
    if not p then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip_SetTitle(GameTooltip, ns.TITLE)
    if p.n then GameTooltip_AddNormalLine(GameTooltip, L["Way there, step %d"]:format(p.n)) end
    GameTooltip_AddHighlightLine(GameTooltip, p.label or "", true)
    GameTooltip:Show()
end

function RocketAchievementsMapPinMixin:OnMouseLeave()
    GameTooltip:Hide()
end

RocketAchievementsMapDataProviderMixin = CreateFromMixins and MapCanvasDataProviderMixin
    and CreateFromMixins(MapCanvasDataProviderMixin) or {}

function RocketAchievementsMapDataProviderMixin:RemoveAllData()
    self:GetMap():RemoveAllPinsByTemplate(TEMPLATE)
end

function RocketAchievementsMapDataProviderMixin:RefreshAllData()
    self:RemoveAllData()
    local map = self:GetMap()
    local mapID = map and map.GetMapID and map:GetMapID()
    if not mapID then return end
    for _, p in ipairs(Pins.Points()) do
        if p.m == mapID then pcall(map.AcquirePin, map, TEMPLATE, p) end
    end
end

local provider
local function Provider()
    if provider or not (WorldMapFrame and WorldMapFrame.AddDataProvider and CreateFromMixins) then return provider end
    provider = CreateFromMixins(RocketAchievementsMapDataProviderMixin)
    WorldMapFrame:AddDataProvider(provider)
    return provider
end

--------------------------------------------------------------------------------
-- The minimap
--------------------------------------------------------------------------------
-- How many yards the minimap shows across, at each zoom, outdoors and indoors (the game's minimap scale; the values
-- every map addon uses -- measured, not ours).
local SIZE = {
    outdoor = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 },
    indoor = { [0] = 300, 240, 180, 120, 80, 50 },
}
local mini = {}

local function MiniPin(i)
    if mini[i] then return mini[i] end
    local f = CreateFrame("Frame", nil, Minimap)
    f:SetSize(16, 16)
    f.icon = f:CreateTexture(nil, "OVERLAY")
    f.icon:SetAllPoints()
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
        if not self.p then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip_SetTitle(GameTooltip, ns.TITLE)
        GameTooltip_AddHighlightLine(GameTooltip, self.p.label or "", true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    mini[i] = f
    return f
end

---Where a point goes on the minimap: the offset in pixels from its centre, and whether it is past the edge.
function Pins.MinimapOffset(p, hw, facing, zoom, indoors, rotate, radiusPx)
    local w = ns.Guide.World(p.m, p.x, p.y)
    if not (w and hw and w.c == hw.c) then return nil end
    local yards = (indoors and SIZE.indoor or SIZE.outdoor)[zoom or 0] or SIZE.outdoor[0]
    local scale = radiusPx / (yards / 2)
    -- the world's x is north and y west: on the minimap, right is east (-y) and up is north (+x)
    local dx, dy = -(w.y - hw.y) * scale, (w.x - hw.x) * scale
    if rotate and facing then
        local c, s = math.cos(-facing), math.sin(-facing)
        dx, dy = dx * c - dy * s, dx * s + dy * c
    end
    local dist = math.sqrt(dx * dx + dy * dy)
    local edge = dist > radiusPx - 6
    if edge and dist > 0 then
        local k = (radiusPx - 6) / dist
        dx, dy = dx * k, dy * k
    end
    return dx, dy, edge
end

function Pins.UpdateMinimap()
    if not Minimap then return end
    local points = Pins.Points()
    local hw = ns.Guide.World and (function()
        local h = ns.Guide.Here()
        return h and h.x and ns.Guide.World(h.m, h.x, h.y)
    end)()
    local okZ, zoom = pcall(Minimap.GetZoom, Minimap)
    local okI, indoors = pcall(rawget(_G, "IsIndoors") or function() return false end)
    local okR, rot = pcall(GetCVar, "rotateMinimap")
    local okF, facing = pcall(rawget(_G, "GetPlayerFacing") or function() end)
    local radius = (Minimap:GetWidth() or 140) / 2
    local shown = 0
    for _, p in ipairs(points) do
        local dx, dy, edge = nil, nil, nil
        if hw then
            dx, dy, edge = Pins.MinimapOffset(p, hw, okF and ns.Plain(facing) or nil, okZ and zoom or 0,
                okI and indoors, okR and rot == "1", radius)
        end
        -- far points of the route and areas are only drawn on the edge when they are the objective now
        if dx and (not edge or p.now) then
            shown = shown + 1
            local f = MiniPin(shown)
            f.p = p
            f.icon:SetAtlas(p.now and (edge and "waypoint-mappin-minimap-tracked" or ATLAS.now) or (ATLAS[p.kind] or ATLAS.walk))
            f:ClearAllPoints()
            f:SetPoint("CENTER", Minimap, "CENTER", dx, dy)
            f:Show()
        end
    end
    for i = shown + 1, #mini do mini[i]:Hide() end
end

---Redraws the world map's pins (only when it shows: never opens it) and the minimap's.
function Pins.Refresh()
    local pr = Provider()
    if pr and WorldMapFrame and WorldMapFrame:IsShown() then pcall(pr.RefreshAllData, pr) end
    Pins.UpdateMinimap()
end

ns.On("PLAYER_LOGIN", function()
    Provider()
    local f = CreateFrame("Frame")
    local acc = 0
    f:SetScript("OnUpdate", function(_, e)
        acc = acc + (e or 0)
        if acc < 0.1 then return end
        acc = 0
        if ns.Guide and ns.Guide.CurrentStep() then Pins.UpdateMinimap() end
    end)
end)
