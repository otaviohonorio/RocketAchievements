-- RocketAchievements | Guide.lua
-- THE GUIDE of the tracker: a step-by-step quest guide, for achievements (the user, 02/12/2026; then *"o guiar,
-- rastrear e rota podem ser o mesmo botão e ter tudo na mesma janela"*). "Track" puts
-- an achievement in the tracker (Tracker.lua); the active one shows on top its next objective -- the nearest one -- where
-- it is, our arrow turning toward it with the distance, and the game's map pin on it; when the game counts the
-- objective, the next comes by itself, and when the achievement is earned, the next tracked one.
--
-- WHERE AN OBJECTIVE IS (Data/Guide.lua, tools/conquistas_guia.py, all from the game's tables):
--   explore an area (criterion type 43)   the centre of its piece of the map (every one: 1646 of 1646)
--   complete a quest (27)                 its objective's area, or its turn-in (about half of the quests)
--   defeat a boss (165)                   the entrance of its dungeon or raid, which the game itself tells
--   another achievement (8, a meta)       the guide goes down into the part whose own objective is nearest
-- Any other objective (kill a creature, use an item, a reputation...) has no place in the client: the tracker says it in
-- the game's words, with no arrow. A place in ANOTHER WORLD of the game (the old Eversong Woods of the Burning Crusade,
-- on the world 530, beside the one of Midnight, on 0, with the same name) comes last and is said so: no arrow reaches it.
local ADDON, ns = ...
local L = ns.L

local Guide = {}
ns.Guide = Guide

local T_REP, T_RENOWN, T_SKILL = 46, 261, 7
local T_EXPLORE, T_QUEST, T_BOSS, T_META = 43, 27, 165, 8
local T_KILL, T_OBJECT, T_FISH = 0, 68, 72
local skipped = {}          -- "achievement:criterion index" skipped this session
local pointedKey            -- the step the arrow points at now (the arrow is set again only when it changes)
local step                  -- the current step (Guide.Step of the current achievement)

local function DB()
    ns.db.guide = type(ns.db.guide) == "table" and ns.db.guide or {}
    local g = ns.db.guide
    g.route = type(g.route) == "table" and g.route or {}
    return g
end

--------------------------------------------------------------------------------
-- Where
--------------------------------------------------------------------------------
local entrances
---The entrances of every dungeon and raid, as the game tells them (journalInstanceID -> { m, x, y, name }): the Rocket
---Mount's way, once.
local function Entrances()
    if entrances then return entrances end
    entrances = {}
    if not (C_Map and C_Map.GetMapChildrenInfo and C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap) then
        return entrances
    end
    local Ty = Enum and Enum.UIMapType or {}
    local ok, maps = pcall(C_Map.GetMapChildrenInfo, 946, nil, true)
    if not ok or type(maps) ~= "table" then return entrances end
    for _, kind in ipairs({ Ty.Zone, Ty.Continent }) do
        for _, info in ipairs(maps) do
            if type(info) == "table" and info.mapID and info.mapType == kind then
                local okE, list = pcall(C_EncounterJournal.GetDungeonEntrancesForMap, info.mapID)
                for _, d in ipairs(okE and type(list) == "table" and list or {}) do
                    local id = type(d) == "table" and d.journalInstanceID
                    if type(id) == "number" and not entrances[id] and type(d.position) == "table" and d.position.GetXY then
                        local x, y = d.position:GetXY()
                        if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                            entrances[id] = { m = info.mapID, x = x * 100, y = y * 100, name = d.name }
                        end
                    end
                end
            end
        end
    end
    return entrances
end
Guide.Entrances = Entrances
function Guide.__resetEntrances() entrances = nil end

local function MapName(m)
    local ok, info = pcall(C_Map.GetMapInfo, m)
    return ok and type(info) == "table" and ns.Plain(info.name) or nil
end

---The place of one criterion: { m, x, y (percent), name = what is there } or nil.
local PlaceOwn
---Where a criterion is done: its own place (its asset), else the place its CONDITIONS give (the area, zone, opponent
---tamer or instance the game's tables ask: Data/GuideCriteria.lua, tools/conquistas_condicoes.py).
function Guide.Place(c)
    -- a battleground or an arena has no place to walk to: it is queued from anywhere (Help says where)
    if Guide.PVP and Guide.PVP[c.type] then return nil end
    local p = PlaceOwn(c)
    if p then return p end
    local k = c.id and ns.GuideCriteria and ns.GuideCriteria[c.id]
    if not k then
        -- researched (Data/GuidesResearch.lua): the places of this criterion (the player's faction's first)
        local r = c.id and Guide.Researched("GuideCriteriaR", c.id)
        return r and Guide.Nearest(r) or nil
    end
    if k.npc then
        local p = Guide.Nearest(ns.GuideNpc and ns.GuideNpc[k.npc])
        if p then return p end
        -- (03/12) a tamer who stands there only while his world quest is up: that quest, followed live
        local q = ns.GuideCritQuest and ns.GuideCritQuest[c.id]
        local qk = q and Guide.QuestKind(q)
        if qk and qk.place then return qk.place end
        local qp = q and ns.GuideQuest and ns.GuideQuest[q]
        if qp then return { m = qp[1], x = qp[2] / 10, y = qp[3] / 10 } end
        return nil
    end
    if k.inst then
        local e = Entrances()[k.inst]
        return e and { m = e.m, x = e.x, y = e.y, name = e.name } or nil
    end
    return { m = k[1], x = k[2] / 10, y = k[3] / 10 }
end

function PlaceOwn(c)
    local a = c.asset
    if type(a) ~= "number" then return nil end
    local p
    if c.type == T_EXPLORE then
        p = ns.GuideExplore and ns.GuideExplore[a]
    elseif c.type == T_QUEST then
        -- the quest in the player's log: the game's own next point for it (the one its quest tracker uses)
        local w = Guide.QuestWaypoint(a)
        if w then return w end
        -- a world quest that is up right now: where the game draws it
        local qk = Guide.QuestKind(a)
        if qk and qk.place then return qk.place end
        -- a quest that starts from an item: where the item drops (Data/GuideItemDrop.lua, tools/missoes_item.py)
        if qk and qk.kind == "item" and ns.GuideItemDrop and ns.GuideItemDrop[qk.item] then
            return Guide.Nearest(ns.GuideItemDrop[qk.item])
        end
        p = ns.GuideQuest and ns.GuideQuest[a]
        -- a step of a chain: where the first step still missing of the chain starts (the game says it)
        if not p then
            local ch = Guide.Chain(a)
            if ch and ch.place then return ch.place end
        end
        -- who gives it (Data/GuidePlaces.lua: our data, tools/conquistas_lugares.py)
        if not p then
            return Guide.Nearest(ns.GuideQuestStart and ns.GuideQuestStart[a])
                or Guide.Nearest(Guide.Researched("GuideQuestStartR", a))
        end
    elseif c.type == T_KILL then
        return Guide.Nearest(ns.GuideNpc and ns.GuideNpc[a])
    elseif c.type == T_SKILL then
        -- a profession: its nearest trainer (Data/GuidePlaces.lua, TrinityCore's trainers)
        return Guide.Nearest(ns.GuideSkill and ns.GuideSkill[a])
    elseif c.type == T_REP or c.type == T_RENOWN then
        -- a reputation: the hubs of the quests that give it (Data/GuideFaction.lua, tools/conquistas_reputacao.py)
        return Guide.Nearest(ns.GuideFaction and ns.GuideFaction[a])
    elseif c.type == T_OBJECT or c.type == T_FISH then
        return Guide.Nearest(ns.GuideObject and ns.GuideObject[a])
    elseif c.type == T_BOSS then
        local inst = ns.GuideEncounter and ns.GuideEncounter[a]
        local e = inst and Entrances()[inst]
        if e then return { m = e.m, x = e.x, y = e.y, name = e.name } end
        return nil
    end
    if p then return { m = p[1], x = p[2] / 10, y = p[3] / 10 } end
    return nil
end

---A text of a written guide (Data/Guides.lua) in the player's language, with the GAME'S names filled in: {area:ID}
---(C_Map.GetAreaInfo), {map:ID} (the map's name), {quest:ID} (C_QuestLog.GetTitleForQuestID), {g:NAME} (GlobalStrings).
function Guide.Tx(t)
    if type(t) ~= "table" then return t end
    local loc = GetLocale and GetLocale() or "enUS"
    local s = t[loc] or (loc == "esMX" and t.esES) or t.enUS or ""
    s = s:gsub("{area:(%d+)}", function(id)
        local ok, n = pcall(C_Map.GetAreaInfo, tonumber(id))
        n = ok and ns.Plain(n)
        return type(n) == "string" and n ~= "" and n or "?"
    end)
    s = s:gsub("{map:(%d+)}", function(id)
        local ok, info = pcall(C_Map.GetMapInfo, tonumber(id))
        local n = ok and type(info) == "table" and ns.Plain(info.name)
        return type(n) == "string" and n ~= "" and n or "?"
    end)
    s = s:gsub("{quest:(%d+)}", function(id)
        local ok, n = pcall(C_QuestLog.GetTitleForQuestID, tonumber(id))
        n = ok and ns.Plain(n)
        return type(n) == "string" and n ~= "" and n or ("#" .. id)
    end)
    s = s:gsub("{g:([%w_]+)}", function(name) return ns.G(name, name) end)
    s = s:gsub("{cat:(%d+)}", function(id)
        local ok, n = pcall(rawget(_G, "GetCategoryInfo") or function() end, tonumber(id))
        n = ok and ns.Plain(n)
        return type(n) == "string" and n ~= "" and n or "?"
    end)
    s = s:gsub("{spell:(%d+)}", function(id)
        local f = C_Spell and C_Spell.GetSpellName
        local ok, n = pcall(f or function() end, tonumber(id))
        n = ok and ns.Plain(n)
        return type(n) == "string" and n ~= "" and n or ("#" .. id)
    end)
    -- {spec:ID}: a specialization's name in the player's language (GetSpecializationInfoByID; ChrSpecialization ids)
    s = s:gsub("{spec:(%d+)}", function(id)
        local ok, _, n = pcall(rawget(_G, "GetSpecializationInfoByID") or function() end, tonumber(id))
        n = ok and ns.Plain(n)
        return type(n) == "string" and n ~= "" and n or "?"
    end)
    -- {faction:ID}: the faction's name in the player's language (C_Reputation.GetFactionDataByID)
    s = s:gsub("{faction:(%d+)}", function(id)
        local f = C_Reputation and C_Reputation.GetFactionDataByID
        local ok, d = pcall(f or function() end, tonumber(id))
        local n = ok and type(d) == "table" and ns.Plain(d.name)
        return type(n) == "string" and n ~= "" and n or "?"
    end)
    -- {crit:ACHIEVEMENT:ASSET}: the game's own text of that criterion (a chest's name, in the player's language)
    s = s:gsub("{crit:(%d+):(%d+)}", function(a, asset)
        asset = tonumber(asset)
        for _, c in ipairs(ns.Criteria(tonumber(a)) or {}) do
            if c.asset == asset and c.text ~= "" then return c.text end
        end
        return "#" .. asset
    end)
    return s
end

---The AUTOMATIC guide of an achievement (Data/GuidesAuto.lua, tools/guias_auto.py: the treasure and rare points of
---every expansion, tied to the criteria by the game's tables), made into a guide like a written one: each point an area
---named by the game's own criterion text. Built once per achievement.
local autoCache = {}
function Guide.Auto(id)
    if not id then return nil end
    if autoCache[id] ~= nil then return autoCache[id] or nil end
    local e = ns.AchGuideAuto and ns.AchGuideAuto[id]
    if not e then autoCache[id] = false return nil end
    local g = { auto = true, id = id, zones = e.zones, areas = {} }
    for _, a in ipairs(e.areas or {}) do
        g.areas[#g.areas + 1] = {
            m = a[1], x = a[2], y = a[3], kind = a[4], asset = a[5], quest = a[6], r = 1.5,
            way = a[7] and { m = a[1], x = a[7], y = a[8] } or nil,
            text = { enUS = a[5] and ("{crit:" .. id .. ":" .. a[5] .. "}") or "" },
        }
    end
    autoCache[id] = g
    return g
end

---The guide of achievement `id`: the one written by hand (tools/guias), else the automatic one.
function Guide.Of(id)
    return (ns.AchGuide and ns.AchGuide[id]) or Guide.Auto(id)
end

---The written (or automatic) guide of a step's achievement (or of the achievement it is part of).
function Guide.GuideOf(s)
    if not s then return nil end
    return Guide.Of(s.id) or (s.root and Guide.Of(s.root))
end

---Whether an area of a guide is already got: the achievement's criterion of its asset is done; with no criterion of
---its own (a point tied by its quest), its hidden quest is done. `doneAssets`: asset -> done, of the guide's achievement.
function Guide.AreaGot(a, doneAssets)
    if a.asset and doneAssets and doneAssets[a.asset] ~= nil then return doneAssets[a.asset] end
    if a.quest and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local okQ, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, a.quest)
        return okQ and ns.Plain(done) and true or false
    end
    return false
end

---asset -> done of an automatic guide's achievement (nil for a written guide: its areas carry their own quest).
function Guide.DoneAssets(g)
    if not (g and g.auto) then return nil end
    local out = {}
    for _, c in ipairs(ns.Criteria(g.id) or {}) do
        if c.asset then out[c.asset] = c.done or out[c.asset] or false end
    end
    return out
end

---Of the places of one thing in our data ({ map, x, y, map, x, y, ... } in tenths of a percent), the one on the player's
---map nearest to the player, else the first (the most seen).
function Guide.Nearest(list)
    if type(list) ~= "table" or #list < 3 then return nil end
    local here = Guide.Here and Guide.Here()   -- (Here is defined further down the file)
    local hw = here and here.x and Guide.World and Guide.World(here.m, here.x, here.y)
    local best, bestD
    for k = 1, #list - 2, 3 do
        local p = { m = list[k], x = list[k + 1] / 10, y = list[k + 2] / 10 }
        local d
        if here and here.m == p.m and here.x then
            d = (p.x - here.x) ^ 2 + (p.y - here.y) ^ 2
        else
            -- not on the player's map: the nearest in the world, on the same continent (Elwynn -> Stormwind's
            -- trainer, never Orgrimmar's); else the list's order (the most seen first)
            local w = hw and Guide.World(p.m, p.x, p.y)
            if w and w.c == hw.c then d = 1e6 + math.sqrt((w.x - hw.x) ^ 2 + (w.y - hw.y) ^ 2) else d = 1e9 + k end
        end
        if not bestD or d < bestD then best, bestD = p, d end
    end
    return best
end

---Minutes as the game writes a time left ("2 Hr 30 Min", in the player's language: SecondsToTime).
function Guide.Minutes(m)
    if SecondsToTime then
        local ok, t = pcall(SecondsToTime, m * 60, true, false, 2)
        if ok and type(t) == "string" and t ~= "" then return t end
    end
    return tostring(m) .. " min"
end

---WHAT KIND a quest is (03/12/2026): "w" a world quest / area task, "t" a hidden counter, or the item that starts it
---(Data/GuideQuestKind.lua, tools/missoes_tipo.py, TrinityCore); a quest TrinityCore does not have is asked of the game
---(C_QuestLog.IsWorldQuest). A world quest comes with what the game says of it right now: active, where, how long.
---@return table|nil { kind = "world"|"hidden"|"item", item, active, minutes, place, zone }
function Guide.QuestKind(q)
    if type(q) ~= "number" then return nil end
    local k = ns.GuideQuestKind and ns.GuideQuestKind[q]
    if not k and C_QuestLog and C_QuestLog.IsWorldQuest then
        local ok, w = pcall(C_QuestLog.IsWorldQuest, q)
        if ok and ns.Plain(w) == true then k = "w" end
    end
    if not k then return nil end
    if type(k) == "number" then return { kind = "item", item = k } end
    if k == "t" then return { kind = "hidden" } end
    local r = { kind = "world" }
    if C_TaskQuest then
        local okA, active = pcall(C_TaskQuest.IsActive, q)
        r.active = okA and ns.Plain(active) == true
        local okZ, zone = pcall(C_TaskQuest.GetQuestZoneID, q)
        zone = okZ and ns.Plain(zone)
        if type(zone) == "number" and zone > 0 then r.zone = zone end
        if r.active and r.zone and C_TaskQuest.GetQuestLocation then
            local okL, x, y = pcall(C_TaskQuest.GetQuestLocation, q, r.zone)
            x, y = okL and ns.Plain(x), okL and ns.Plain(y)
            if type(x) == "number" and type(y) == "number" and (x > 0 or y > 0) then
                r.place = { m = r.zone, x = x * 100, y = y * 100, live = true }
            end
        end
        if r.active and C_TaskQuest.GetQuestTimeLeftMinutes then
            local okT, m = pcall(C_TaskQuest.GetQuestTimeLeftMinutes, q)
            m = okT and ns.Plain(m)
            if type(m) == "number" and m > 0 then r.minutes = m end
        end
    end
    return r
end

---The game's next point for a quest in the player's log (C_QuestLog.GetNextWaypoint: the one the game's own quest
---tracker navigates to). nil when the quest is not in the log or the game gives none.
function Guide.QuestWaypoint(q)
    if not (C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetNextWaypoint) then return nil end
    local okL, idx = pcall(C_QuestLog.GetLogIndexForQuestID, q)
    if not (okL and ns.Plain(idx)) then return nil end
    local ok, m, x, y = pcall(C_QuestLog.GetNextWaypoint, q)
    m, x, y = ok and ns.Plain(m), ok and ns.Plain(x), ok and ns.Plain(y)
    if type(m) == "number" and m > 0 and type(x) == "number" and type(y) == "number" and (x > 0 or y > 0) then
        return { m = m, x = x * 100, y = y * 100, inLog = true }
    end
    return nil
end

---THE CHAIN of a quest (02/12, the user: *"tem muitas coisas que precisa ir de mapa em mapa, ou fazer chain quests"*):
---its quest line (Data/Guide.lua, QuestLineXQuest), the quests of the line in the game's order
---(C_QuestLine.GetQuestLineQuests), the first one still not done up to it, and where that one starts
---(C_QuestLine.GetQuestLineInfo: the "!" the game draws on its map). nil when the quest is of no chain.
---@return table|nil { name, step, total, quest, questName, place }
function Guide.Chain(q)
    local line = ns.GuideQuestLine and ns.GuideQuestLine[q]
    if not (line and C_QuestLine and C_QuestLine.GetQuestLineQuests) then return nil end
    local ok, list = pcall(C_QuestLine.GetQuestLineQuests, line)
    if not ok or type(list) ~= "table" or #list == 0 then return nil end
    local nextQ, step = nil, nil
    for i, id in ipairs(list) do
        local okD, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
        if not (okD and ns.Plain(done)) then nextQ, step = id, i break end
        if id == q then break end
    end
    local done = nextQ == nil
    nextQ, step = nextQ or q, step or #list
    local ch = { step = step, total = #list, quest = nextQ, done = done }
    if C_QuestLine.GetQuestLineInfo then
        local okI, info = pcall(C_QuestLine.GetQuestLineInfo, nextQ, nil)
        if okI and type(info) == "table" then
            ch.name, ch.questName = ns.Plain(info.questLineName), ns.Plain(info.questName)
            local m = ns.Plain(info.startMapID)
            if type(m) == "number" and m > 0 then
                local okM, onMap = pcall(C_QuestLine.GetQuestLineInfo, nextQ, m)
                local x = okM and type(onMap) == "table" and ns.Plain(onMap.x)
                local y = okM and type(onMap) == "table" and ns.Plain(onMap.y)
                if type(x) == "number" and type(y) == "number" and (x > 0 or y > 0) then
                    ch.place = { m = m, x = x * 100, y = y * 100, name = ch.questName, chain = ch }
                end
            end
        end
    end
    -- the next step in the log: the game's own point for it
    local w = Guide.QuestWaypoint(nextQ)
    if w then w.chain = ch ch.place = w end
    return ch
end

---Where the player is: map and position (percent), or nil (in an instance the game gives none).
local function Here()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local okM, m = pcall(C_Map.GetBestMapForUnit, "player")
    m = okM and ns.Plain(m)
    if type(m) ~= "number" then return nil end
    local okP, pos = pcall(C_Map.GetPlayerMapPosition, m, "player")
    if not (okP and type(pos) == "table" and pos.GetXY) then return { m = m } end
    local x, y = pos:GetXY()
    x, y = ns.Plain(x), ns.Plain(y)
    if type(x) ~= "number" or type(y) ~= "number" then return { m = m } end
    return { m = m, x = x * 100, y = y * 100 }
end
Guide.Here = Here

---A place in the world: the continent (the game's "world": Eastern Kingdoms is 0, the Burning Crusade's lands 530...)
---and the position in yards, from the game (C_Map.GetWorldPosFromMapPos). nil when the game does not say.
local function World(m, x, y)
    if not (m and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(x / 100, y / 100))
    if not (ok and type(cont) == "number" and type(pos) == "table" and pos.GetXY) then return nil end
    local wx, wy = pos:GetXY()
    if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
    return { c = cont, x = wx, y = wy }
end
Guide.World = World

---Where the player is in the world (nil in an instance, where the game gives no position).
local function HereWorld(here)
    here = here or Here()
    return here and here.x and World(here.m, here.x, here.y) or nil
end

---Whether a place is in the player's world: false when it is in ANOTHER one (the old Eversong Woods of the Burning
---Crusade is on the world 530; the Eversong Woods of Midnight on 0, with the same name: the user's print of 02/12, the
---arrow never showed and going to the coordinate counted nothing). nil when it cannot be told.
function Guide.Reachable(place, hw)
    if not place then return nil end
    hw = hw or HereWorld()
    local pw = World(place.m, place.x, place.y)
    if not (hw and pw) then return nil end
    return hw.c == pw.c
end

---Whether the player is in zone `z` (the map the player is on, or one of its parents: a cave or a town inside it).
function Guide.InZone(z, here)
    here = here or Here()
    if not (z and here and C_Map and C_Map.GetMapInfo) then return false end
    local m = here.m
    for _ = 1, 6 do
        if m == z then return true end
        local ok, info = pcall(C_Map.GetMapInfo, m)
        m = ok and type(info) == "table" and ns.Plain(info.parentMapID) or nil
        if not m or m == 0 then return false end
    end
    return false
end

---The zone of an achievement (Data/Guide.lua: its name in the title) as a place to go to: the middle of its map.
function Guide.ZonePlace(z)
    if not z then return nil end
    return { m = z, x = 50, y = 50, name = MapName(z), zone = true }
end

---THE NEAREST HIDDEN PART IN SIGHT: of the vignettes the game shows now (the icon of a treasure or a rare on the
---minimap), one of `vset` (the hidden parts still missing), the nearest. nil when none is in range.
function Guide.Spot(vset)
    if not (vset and next(vset) and C_VignetteInfo and C_VignetteInfo.GetVignettes) then return nil end
    local here = Here()
    if not (here and here.x) then return nil end
    local ok, list = pcall(C_VignetteInfo.GetVignettes)
    if not ok or type(list) ~= "table" then return nil end
    local best, bestD
    for _, guid in ipairs(list) do
        local okI, vi = pcall(C_VignetteInfo.GetVignetteInfo, guid)
        local vid = okI and type(vi) == "table" and ns.Plain(vi.vignetteID)
        if vid and vset[vid] and not ns.Plain(vi.isDead) then
            local okP, pos = pcall(C_VignetteInfo.GetVignettePosition, guid, here.m)
            if okP and type(pos) == "table" and pos.GetXY then
                local x, y = pos:GetXY()
                x, y = ns.Plain(x), ns.Plain(y)
                if type(x) == "number" and type(y) == "number" then
                    local p = { m = here.m, x = x * 100, y = y * 100, name = ns.Plain(vi.name), live = true }
                    local d = (p.x - here.x) ^ 2 + (p.y - here.y) ^ 2
                    if not bestD or d < bestD then best, bestD = p, d end
                end
            end
        end
    end
    return best
end

--------------------------------------------------------------------------------
-- The step
--------------------------------------------------------------------------------
local KIND = { [T_EXPLORE] = "explore", [T_QUEST] = "quest", [T_BOSS] = "boss" }
-- the order of the steps (lower first): the same map by distance, the same world by yards, a step with no place (done
-- by its text), and last a place in another world (the arrow cannot get there from here)
local SAME_WORLD, NO_PLACE, OTHER_WORLD = 1e6, 3e6, 4e6
-- a step with no place of an achievement of the zone the player is in (treasures of the zone, its rares) comes before
-- the places far away: the player is where it is done
local ZONE_HERE = 5e5

-- HOW EACH KIND OF OBJECTIVE IS DONE, in the player's words (the user, 02/12/2026, on "do it as the game says": *"coisa
-- horrível dizer isso, parece que não respeita o jogador, explica, replica o que o jogo diz, ajuda o usuário"*). The kinds
-- are the game's criterion types (TrinityCore's CriteriaType, checked 02/12): the most used of the achievements.
-- the categories that start at a profession's trainer (category id -> skill line), and what comes after it: the
-- game itself then shows the places on the map (dig sites; schools of fish and recipes are anywhere)
Guide.CATEGORY_SKILL = { [15071] = 794, [171] = 356, [170] = 185 }
Guide.CATEGORY_HELP = {
    [15071] = L["{cat:15071}: learn it from a trainer (the arrow); then the dig sites show on your world map."],
    [171] = L["{cat:171}: learn it from a trainer (the arrow); then fish in any water, with a fishing pole."],
    [170] = L["{cat:170}: learn it from a trainer (the arrow); the trainer and the cooking vendors sell the recipes."],
}

---The researched places of `id` in table `name` (Data/GuidesResearch.lua): those of the player's faction (nameA /
---nameH) first, else the ones of any faction. Never the other faction's only (an enemy city).
function Guide.Researched(name, id)
    local okF, f = pcall(rawget(_G, "UnitFactionGroup") or function() end, "player")
    f = okF and ns.Plain(f)
    local own = ns[name .. (f == "Horde" and "H" or "A")]
    return (own and own[id]) or (ns[name] and ns[name][id]) or nil
end

-- how a researched achievement with no place is done (Data/GuidesResearch.lua GuideHow)
Guide.HOW = {
    anywhere = L["It is done anywhere: there is no place to go."],
    queue = L["It is done through a queue, from anywhere: the Group Finder."],
    menu = L["It is done from the game menu, not in the world."],
}

Guide.CLASS_HALL_CATEGORY = 15304   -- Legion Class Hall: Data/GuideCriteria.lua GuideClassHall

-- Covenant Sanctums: the sanctum's map of each covenant (C_Covenants.GetActiveCovenantID: 1 Kyrian, 2 Venthyr,
-- 3 Night Fae, 4 Necrolord; UiMap.csv: Elysian Hold, Sinfall, Heart of the Forest, Seat of the Primus)
Guide.COVENANT_CATEGORY = 15441
Guide.SANCTUM = { [1] = 1707, [2] = 1699, [3] = 1701, [4] = 1698 }

-- what a category is and how it starts, when that is not a place (research of 02/12/2026, warcraft.wiki.gg, Blizzard,
-- Method.gg): Talebound is a mode of its own; the Pandaria scenarios queue at the Lorewalkers with 3 players
Guide.CATEGORY_TEXT = {
    [15625] = L["{cat:15625} is a game mode of its own: open it from the game menu or the character screen, with a new hero."],
    [15627] = L["{cat:15625} is a game mode of its own: open it from the game menu or the character screen, with a new hero."],
    [15628] = L["{cat:15625} is a game mode of its own: open it from the game menu or the character screen, with a new hero."],
    [15631] = L["{cat:15625} is a game mode of its own: open it from the game menu or the character screen, with a new hero."],
    [15302] = L["A scenario of {map:424}: talk to Lorewalker Fu (normal) or Lorewalker Shin (heroic) at {area:6295} (the arrow); the queue needs 3 players."],
    [15605] = L["{cat:15605}: choose a hunt with Magister Astalor Bloodsworn (the arrow), then play the zone: the prey finds you."],
}

-- the categories reached by a teleport item (category id -> { item id, text }): Draenor Garrison -> the Garrison
-- Hearthstone (item 110560, ItemSparse), a toy
Guide.CATEGORY_ITEM = {
    [15303] = { 110560, L["Your garrison: use the %s (in your toy box) to go there."] },
}

-- the criteria done in a battleground or an arena (TrinityCore's CriteriaType: win/participate in a battleground,
-- win/participate in an arena, win any battleground, battleground rating): no place, the queue
Guide.PVP = { [1] = true, [15] = true, [32] = true, [33] = true, [130] = true, [132] = true }

local HELP = {
    [0] = L["Defeat %s."],
    [27] = L["Complete the quest %s. When you can take it, the game marks it on the map and the minimap."],
    [28] = L["Have %s cast on you."],
    [29] = L["Cast %s."],
    [110] = L["Cast %s on its target."],
    [34] = L["Learn %s."],
    [36] = L["Get the item %s."],
    [42] = L["Loot the item %s."],
    [41] = L["Use the item %s."],
    [46] = L["Raise your reputation: %s."],
    [68] = L["Use the object %s."],
    [72] = L["Fish in %s."],
    [7] = L["Raise the profession: %s."],
    [157] = L["Win pet battles: %s. Wild pets are in every zone: the paw icons on the minimap."],
    [158] = L["Win pet battles: %s. Wild pets are in every zone: the paw icons on the minimap."],
    [261] = L["Reach the renown: %s."],
}

---The sentence of a quest objective by its kind (03/12): a world quest followed live, a hidden counter, an item quest.
---false when the quest is of no known kind.
local function QuestKindHelp(s, c, what)
    local qk = c and c.type == 27 and what and Guide.QuestKind(c.asset)
    if not qk then return false end
    if qk.kind == "world" then
        local zn = (qk.zone and MapName(qk.zone)) or s.zoneName
        local wq = ns.G("WORLD_QUEST_BANNER", "World Quest")
        if qk.active then
            s.help = (qk.minutes and L["%s %s: up now, %s left. The arrow points at it."]:format(wq, what, Guide.Minutes(qk.minutes))
                or L["%s %s: up now. The arrow points at it."]:format(wq, what))
        elseif zn then
            s.help = L["%s %s: not up right now. It comes back in the rotation of %s; the game shows it on the map when it is up."]:format(wq, what, zn)
        else
            s.help = L["%s %s: not up right now. It comes back in the rotation; the game shows it on the map when it is up."]:format(wq, what)
        end
        if not s.zone and qk.zone then s.zone, s.zoneName = qk.zone, MapName(qk.zone) end
    elseif qk.kind == "hidden" then
        s.help = L["%s: it counts when you do it there; there is no quest to take."]:format(what)
    else
        local iname = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(qk.item)
        s.help = L["The quest %s starts from an item: %s. Get it, then use it to take the quest."]:format(what, iname or ("item " .. qk.item))
        s.startItem = qk.item
    end
    s.helpGeneric = s.help
    return true
end

---Fills what helps the player with an objective that has no place: the achievement's own text (the game's), how it is
---done, the hidden parts still missing (and the nearest one in sight: the arrow goes to it), and the zone to go to.
local function Help(s, c, info, id, here)
    s.desc = info.description
    local hid = ns.GuideHidden and ns.GuideHidden[id]
    if hid and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local vset, left = {}, 0
        for k = 2, #hid, 2 do
            local okQ, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, hid[k])
            if not (okQ and ns.Plain(done)) then
                left = left + 1
                vset[hid[k + 1]] = true
            end
        end
        s.hidden = { kind = hid[1], left = left, vset = vset }
        local spot = Guide.Spot(vset)
        if spot then
            s.place, s.reachable, s.spot = spot, true, true
        elseif ns.GuideVignette then
            -- none in sight: the nearest one the scout already saw (Data/GuidePlaces.lua), on the player's map first
            local best, bestD
            for vid in pairs(vset) do
                local p = Guide.Nearest(ns.GuideVignette[vid])
                if p then
                    local d = (here and here.m == p.m and here.x) and ((p.x - here.x) ^ 2 + (p.y - here.y) ^ 2) or 1e9
                    if not bestD or d < bestD then best, bestD = p, d end
                end
            end
            if best then s.place, s.known = best, true end
        end
    end
    local zone = ns.GuideZone and (ns.GuideZone[id] or ns.GuideZone[s.root])
    s.zone = zone
    s.zoneName = zone and MapName(zone)
    local what = c and ((c.text ~= "" and c.text) or c.qtyText) or nil
    if s.hidden then
        local togo = (c and c.req and c.req > 1) and (c.req - math.min(c.qty or 0, c.req)) or s.hidden.left
        local where = s.zoneName or what or ""
        s.help = (s.hidden.kind == 1
            and L["Open the treasure chests of %s: %d to go. A chest shows on the minimap when you are near; then the arrow points at it."]
            or L["Find the marked spots of %s: %d to go. Each shows on the minimap when you are near; then the arrow points at it."])
            :format(where, togo)
    elseif c and Guide.PVP[c.type] then
        -- a battleground or an arena: queued from anywhere, in the game's own Group Finder, on its PvP tab
        s.help = L["%s: queue for it from anywhere, in the %s, on the %s tab."]:format(what or info.name or "",
            ns.G("DUNGEONS_BUTTON", "Group Finder"), ns.G("PLAYER_V_PLAYER", "Player vs. Player"))
        s.noPlace = true
    elseif c and what and QuestKindHelp(s, c, what) then
        -- (03/12) the kind of the quest: a world quest is followed live; a hidden counter has nothing to take; an item
        -- quest starts from its item
    elseif c and HELP[c.type] and what then
        s.help = HELP[c.type]:format(what)
        s.helpGeneric = s.help          -- the sentence of the criteria type: researched text replaces it
    end
    if not s.place and zone and not Guide.InZone(zone, here) then
        s.place, s.toZone = Guide.ZonePlace(zone), true
        s.reachable = Guide.Reachable(s.place)
    end
end
Guide.HELP = HELP

---Applies a written guide to a step: out of the achievement's zones, the WAY THERE (the game's chain first while it is
---not done, then the step after the last one the player already got past -- its `arrive` map --, else the first one);
---in them, the NEAREST BEST SPOT; and the tips.
function Guide.ApplyGuide(s, g, here)
    s.guide = g
    local tips = {}
    for _, t in ipairs(g.tips or {}) do tips[#tips + 1] = Guide.Tx(t) end
    s.tips = tips
    local inZone = false
    for _, z in ipairs(g.zones or {}) do
        if Guide.InZone(z, here) then inZone = true break end
    end
    -- an automatic guide has no way there of its own: out of its zones, the arrow goes to its nearest point (the time
    -- travel and the way there (Travel.lua) take it from there)
    if inZone or (g.auto and not g.route) then
        local best, bestD
        local doneAssets = Guide.DoneAssets(g)
        for _, a in ipairs(g.areas or {}) do
            -- a treasure (or a rare) of the list already got -> not pointed at
            local got = Guide.AreaGot(a, doneAssets)
            local d = got and 9e9 or nil
            if d then
                -- got: skipped
            elseif here and here.m == a.m and here.x then d = (a.x - here.x) ^ 2 + (a.y - here.y) ^ 2
            elseif Guide.InZone(a.m, here) then d = 1e6
            else
                -- out of the zone: by the distance in the world, when both are in the same one
                local w, hw = Guide.World(a.m, a.x, a.y), here and here.x and Guide.World(here.m, here.x, here.y)
                d = (w and hw and w.c == hw.c) and (2e6 + math.sqrt((w.x - hw.x) ^ 2 + (w.y - hw.y) ^ 2)) or 3e6
            end
            if d < 9e9 and (not bestD or d < bestD) then best, bestD = a, d end
        end
        if best then
            s.place = { m = best.m, x = best.x, y = best.y }
            s.reachable = inZone or Guide.Reachable(s.place)
            local t = Guide.Tx(best.text)
            s.area = t ~= "" and t or nil
            s.inArea = here and here.m == best.m and here.x and bestD <= (best.r or 4) ^ 2
        end
        return
    end
    local route = g.route or {}
    local cur
    for i, st in ipairs(route) do
        if st.kind == "chain" then
            local ch = Guide.Chain(st.quest)
            if ch and not ch.done then cur = { i = i, st = st, place = ch.place, chain = ch } break end
        end
    end
    if not cur then
        local after = 0
        for i, st in ipairs(route) do
            if st.arrive and Guide.InZone(st.arrive, here) then after = i end
        end
        for i = after + 1, #route do
            if route[i].kind ~= "chain" then
                cur = { i = i, st = route[i], place = route[i].m and { m = route[i].m, x = route[i].x, y = route[i].y } }
                break
            end
        end
    end
    if cur then
        s.route = { i = cur.i, n = #route, text = Guide.Tx(cur.st.text) }
        s.place = cur.place
        s.chain = cur.chain or s.chain
        s.reachable = s.place and Guide.Reachable(s.place) or nil
    end
end

---The step to do now in achievement `id`: of the criteria still missing, the nearest one with a place in the player's
---world, then one with no place (first when the achievement is of the zone the player is in), then one in another world.
---A meta goes down into the part whose own step is nearest.
---@return table|nil { id, index, text, kind, place, reachable, missing, total, root, rank, desc, help, hidden, zone... }
function Guide.Step(id, depth)
    depth = depth or 0
    local info = ns.Info(id)
    if not info or info.completed then return nil end
    local crit = ns.Criteria(id)
    local here = Here()
    local hw = HereWorld(here)
    local zoneHere = ns.GuideZone and ns.GuideZone[id] and Guide.InZone(ns.GuideZone[id], here)
    local best, bestRank, missing = nil, nil, 0
    for i, c in ipairs(crit) do
        if not c.done then
            missing = missing + 1
            if not skipped[id .. ":" .. i] then
                local place, rank, sub, reach = Guide.Place(c), nil, nil, nil
                if place then
                    reach = Guide.Reachable(place, hw)
                    if here and here.m == place.m and here.x and reach ~= false then
                        rank = (place.x - here.x) ^ 2 + (place.y - here.y) ^ 2
                    elseif reach == false and ns.TimeTravel and ns.TimeTravel[place.m] then
                        -- the old version of the zone: the NPC that takes the player there is a place of this world
                        rank = SAME_WORLD + 5e5 + i
                    elseif reach == false then
                        rank = OTHER_WORLD + i
                    else
                        local pw = hw and World(place.m, place.x, place.y)
                        rank = SAME_WORLD + (pw and math.sqrt((pw.x - hw.x) ^ 2 + (pw.y - hw.y) ^ 2) or i)
                    end
                elseif c.type == T_META and depth < 3 and type(c.asset) == "number" then
                    sub = Guide.Step(c.asset, depth + 1)
                    rank = sub and sub.rank or (NO_PLACE + i)
                else
                    rank = (zoneHere and ZONE_HERE or NO_PLACE) + i
                end
                if not bestRank or rank < bestRank then
                    best, bestRank = { c = c, i = i, place = place, sub = sub, reach = reach }, rank
                end
            end
        end
    end
    if best and best.sub then
        local sub = best.sub
        sub.root = id
        return sub
    end
    local s = { id = id, name = info.name, icon = info.icon, missing = missing, total = #crit, root = id,
                rank = bestRank or ((zoneHere and ZONE_HERE or NO_PLACE)) }
    if best then s.reachable = best.reach end
    if best then
        local c = best.c
        s.index, s.place, s.kind = best.i, best.place, KIND[c.type]
        s.text = (c.text ~= "" and c.text) or c.qtyText or info.description
        if c.req and c.req > 1 then s.text = ("%s (%s/%s)"):format(s.text, BreakUpLargeNumbers(c.qty), BreakUpLargeNumbers(c.req)) end
    else
        s.text = info.description           -- a one-step achievement: its description is the step
    end
    if s.place and s.place.chain then s.chain = s.place.chain end
    -- THE OLD VERSION OF A ZONE (the user, 02/12: never "it is in another world"): the place is in an old version reached
    -- through an NPC (Data/Guides.lua: TimeTravel, researched): the arrow goes to the NPC, and the panel says what to do
    local tt = s.place and s.reachable == false and ns.TimeTravel and ns.TimeTravel[s.place.m]
    if tt then
        s.target = s.place
        s.place = { m = tt.m, x = tt.x, y = tt.y }
        s.reachable = Guide.Reachable(s.place)
        s.timeTravel = Guide.Tx(tt.text)
    end
    -- THE WRITTEN GUIDE (tools/guias/*.json): the way there, then the best spots
    local g = Guide.Of(id)
    if g and g.auto then
        -- the automatic guide (treasure and rare points): the game's words and what is in sight or the scout measured
        -- come first; then the nearest point still missing
        Help(s, best and best.c, info, id, here)
        if not (s.spot or s.known) then
            local keep, keepR = s.place, s.reachable
            Guide.ApplyGuide(s, g, here)
            if not s.place then s.place, s.reachable = keep, keepR end
        end
    elseif g then
        Guide.ApplyGuide(s, g, here)
    end
    if not s.place and not (g and g.auto) then Help(s, best and best.c, info, id, here) end
    -- a world quest up right now has its place from the game: its sentence (time left) still goes with it
    if s.place and not s.help and best and best.c then
        local bc = best.c
        QuestKindHelp(s, bc, (bc.text ~= "" and bc.text) or bc.qtyText)
    end
    -- THE INSTANCE the game says the achievement is done in (Data/GuideCriteria.lua): its entrance, unless the player
    -- is already inside it
    if not s.place or s.toZone then
        local gi = ns.GuideAchInstance and (ns.GuideAchInstance[id] or (s.root and ns.GuideAchInstance[s.root]))
        local okI, _, _, _, _, _, _, _, instMap = pcall(rawget(_G, "GetInstanceInfo") or function() end)
        if gi and not (okI and instMap == gi[2]) then
            local e = Entrances()[gi[1]]
            if e then
                s.place = { m = e.m, x = e.x, y = e.y, name = e.name }
                s.reachable = Guide.Reachable(s.place)
                s.toZone = nil
                s.entrance = e.name
            end
        elseif gi then
            s.inside = true
        end
    end
    -- THE CATEGORY'S WAY IN (the Darkmoon Faire's portals, Torghast's door; a profession's trainer): the nearest one
    if not s.place then
        local okC, cat = pcall(rawget(_G, "GetAchievementCategory") or function() end, id)
        cat = okC and ns.Plain(cat)
        local cp = cat and ns.GuideCategoryPlace and ns.GuideCategoryPlace[cat]
        if cat == Guide.CLASS_HALL_CATEGORY and ns.GuideClassHall then
            -- the player's class hall: the teleport spell of the class, else its portal (the arrow)
            local _, cls = pcall(rawget(_G, "UnitClass") or function() end, "player")
            local okU, _, token = pcall(rawget(_G, "UnitClass") or function() end, "player")
            local h = okU and ns.GuideClassHall[ns.Plain(token)]
            if h then
                local okM, mi = pcall(C_Map.GetMapInfo, h.map)
                local hall = okM and type(mi) == "table" and ns.Plain(mi.name) or ""
                if h.spell then
                    local okS, sn = pcall(C_Spell and C_Spell.GetSpellName or function() end, h.spell)
                    sn = okS and ns.Plain(sn)
                    s.help = L["Your class hall, %s: cast %s to go there."]:format(hall, type(sn) == "string" and sn or ("#" .. h.spell))
                    s.noPlace = true
                else
                    cp = h
                    s.help = L["Your class hall, %s: the arrow takes you to its way in."]:format(hall)
                end
            end
        end
        if cat and Guide.CATEGORY_TEXT[cat] then
            s.help = Guide.Tx({ enUS = Guide.CATEGORY_TEXT[cat] })    -- the game's names filled in ({cat:}, {area:}, {map:})
            s.noPlace = not cp or nil
        end
        if cat == Guide.COVENANT_CATEGORY then
            -- the player's covenant's sanctum: where it is on its zone (the game's own maps)
            local okC, cov = pcall(C_Covenants and C_Covenants.GetActiveCovenantID or function() end)
            local sanctum = okC and Guide.SANCTUM[ns.Plain(cov) or 0]
            local okI, mi = pcall(C_Map.GetMapInfo, sanctum or 0)
            local parent = okI and type(mi) == "table" and ns.Plain(mi.parentMapID)
            if sanctum and parent and C_Map.GetMapRectOnMap then
                local okR, x1, x2, y1, y2 = pcall(C_Map.GetMapRectOnMap, sanctum, parent)
                if okR and type(x1) == "number" and type(x2) == "number" and type(y1) == "number" and type(y2) == "number" then
                    cp = { parent, (x1 + x2) / 2 * 1000, (y1 + y2) / 2 * 1000 }
                    local okP, pi = pcall(C_Map.GetMapInfo, parent)
                    s.help = L["Your covenant's sanctum, %s: in %s (the arrow)."]:format(ns.Plain(mi.name) or "",
                        okP and type(pi) == "table" and ns.Plain(pi.name) or "")
                end
            end
        end
        local sk = cat and Guide.CATEGORY_SKILL[cat]
        local it = cat and Guide.CATEGORY_ITEM[cat]
        if it then
            -- reached by a teleport item (the Garrison Hearthstone): the item, by its name in the game
            local okN, name = pcall(C_Item and C_Item.GetItemNameByID or function() end, it[1])
            name = okN and ns.Plain(name)
            s.help = it[2]:format(type(name) == "string" and name ~= "" and name or ("#" .. it[1]))
            s.noPlace = true
        end
        if not cp and sk then
            cp = ns.GuideSkill and ns.GuideSkill[sk]
            s.help = s.help or Guide.Tx({ enUS = Guide.CATEGORY_HELP[cat] })
        end
        local p = cp and Guide.Nearest(cp)
        if p then
            s.place = p
            s.reachable = Guide.Reachable(s.place)
        end
    end
    -- THE PLACES IN ITS NAME (the Abundance caves), or RESEARCHED (Data/GuidesResearch.lua): the nearest one
    if not s.place then
        local ps = (ns.GuideAchPlaces and ns.GuideAchPlaces[id]) or Guide.Researched("GuideAchPlacesR", id)
        local p = ps and Guide.Nearest(ps)
        if p then
            s.place = p
            s.reachable = Guide.Reachable(s.place)
        end
    end
    -- THE PLACE IN ITS NAME (a Skyriding race's start, a glyph), on the game's own map points
    if not s.place or s.toZone then
        local ap = ns.GuideAchPlace and ns.GuideAchPlace[id]
        if ap then
            s.place = { m = ap[1], x = ap[2] / 10, y = ap[3] / 10 }
            s.reachable = Guide.Reachable(s.place)
            s.toZone = nil
        end
    end
    -- RESEARCHED with no place: how it is done, or that it can no longer be done
    if not s.place then
        local how = ns.GuideHow and ns.GuideHow[id]
        if how then
            s.help = s.help or Guide.HOW[how]
            s.noPlace = true
        elseif ns.GuideGone and ns.GuideGone[id] then
            s.help = L["This achievement can no longer be done: the content that gave it left the game."]
            s.noPlace, s.gone = true, true
        end
    end
    -- WHAT TO DO, researched achievement by achievement (Data/HowText/<locale>.lua, tools/guias_como.py): the sentence
    -- of this criterion, else the one of the whole achievement, replaces the generic sentence of the criteria type; with
    -- a live count already on top (hidden spots left) or a trip through time, it goes first in the tips
    Guide.ApplyHow(s, id, crit)
    -- THE WAY THERE (Travel.lua; the user, 03/12/2026: the trip planned step by step, like a quest guide): the objective on
    -- another continent, or much nearer through a portal -> the first leg of the trip is the step on top (the arrow at
    -- the portal; a teleport to cast has no place), the objective waits in s.target
    if s.place and ns.Travel then
        local plan = ns.Travel.For(s.place)
        if plan then
            local leg = plan.legs[1]
            s.travel = { n = #plan.legs, legs = plan.legs, seconds = plan.seconds, text = ns.Travel.LegText(leg),
                         after = plan.legs[2] and ns.Travel.LegText(plan.legs[2]) or nil }
            s.target = s.target or s.place
            s.place = leg.place and { m = leg.place.m, x = leg.place.x, y = leg.place.y } or nil
            s.reachable = leg.place and true or nil
        end
    end
    local have, need = ns.Progress(crit)
    s.have, s.need = have, need
    return s
end

---Puts the researched what-to-do sentences of an achievement (and of the step's criterion) on a step.
function Guide.ApplyHow(s, id, crit)
    local c = s.index and crit and crit[s.index]
    local hc = c and c.id and ns.HowCrit and ns.HowCrit[c.id]
    local ha = ns.HowAch and ns.HowAch[id]
    if not (hc or ha) then return end
    local lines = {}
    if hc then lines[#lines + 1] = Guide.Tx({ enUS = hc }) end
    if ha then lines[#lines + 1] = Guide.Tx({ enUS = ha }) end
    s.how = true
    -- a help of our own for this case (the garrison's hearthstone, the class hall, a queue) stays on top
    if s.hidden or s.timeTravel or (s.help and s.help ~= s.helpGeneric) then
        local tips = {}
        for _, l in ipairs(lines) do tips[#tips + 1] = l end
        for _, t in ipairs(s.tips or {}) do tips[#tips + 1] = t end
        s.tips = tips
    else
        s.help = lines[1]
        if lines[2] then
            local tips = { lines[2] }
            for _, t in ipairs(s.tips or {}) do tips[#tips + 1] = t end
            s.tips = tips
        end
    end
end

---The kind of a step in the player's words: the game's own for a quest and a boss (GlobalStrings), ours for "explore"
---(the game has no word of its own for it alone).
local function KindText(kind)
    if kind == "explore" then return L["Explore"] end
    if kind == "quest" then return ns.G("BATTLE_PET_SOURCE_2", "Quest") end
    if kind == "boss" then return ns.G("BOSS", "Boss") end
    return nil
end

---The step's line: "Explore: Goldshire".
function Guide.StepText(s)
    if not s then return "" end
    local k = KindText(s.kind)
    return k and (k .. ": " .. (s.text or "")) or (s.text or "")
end

---The place's line: "Elwynn Forest  38.4, 61.3" (or the entrance's name).
function Guide.PlaceText(p)
    if not p then return nil end
    local where = MapName(p.m) or ""
    if p.name and p.name ~= "" then where = p.name .. " — " .. where end
    return ("%s  %.1f, %.1f"):format(where, p.x, p.y)
end

--------------------------------------------------------------------------------
-- What is tracked: ONE list (the user, 02/12/2026: "o guiar, rastrear e rota podem ser o mesmo botão e ter tudo na
-- mesma janela"). "Track" puts an achievement in the tracker; the active one (the first, or the one clicked in the
-- tracker) is guided step by step; the others wait under it, with their live state.
--------------------------------------------------------------------------------
Guide.TRACK_ZONE_MAX = 20

---The tracked achievements in the player's order (the order they were tracked in), the ones not yet earned.
local function Tracked()
    local g = DB()
    g.order = type(g.order) == "table" and g.order or {}
    local out, seen = {}, {}
    local function Take(id)
        if seen[id] or not ns.Live.IsWatched(id) then return end
        seen[id] = true
        local info = ns.Info(id)
        if info and not info.completed then out[#out + 1] = id end
    end
    for _, id in ipairs(g.order) do Take(id) end
    local rest = {}
    for id in pairs(ns.db.watch or {}) do if not seen[id] then rest[#rest + 1] = id end end
    table.sort(rest)
    for _, id in ipairs(rest) do Take(id) end
    return out
end
Guide.Tracked = Tracked

---The active achievement: the one chosen, while it is tracked; else the first tracked.
function Guide.Current()
    local g = DB()
    local list = Tracked()
    for _, id in ipairs(list) do if id == g.current then return id end end
    g.current = list[1]
    return g.current
end

---Makes `id` (tracked) the active one: its next objective comes to the top of the tracker, with the arrow.
function Guide.SetActive(id)
    DB().current = id
    pointedKey = nil
    Guide.Refresh()
end

---THE ONE BUTTON: tracks `id` (on) or stops tracking it. The first one tracked becomes the active one.
function Guide.Track(id, on, quiet)
    ns.Live.Watch(id, on)
    local g = DB()
    g.order = type(g.order) == "table" and g.order or {}
    for i = #g.order, 1, -1 do if g.order[i] == id then table.remove(g.order, i) end end
    if on then
        g.order[#g.order + 1] = id
        -- the one just tracked is the one the player wants now: it becomes the active one (a zone's batch, `quiet`,
        -- keeps the first of the batch: TrackZone sets it)
        if not quiet or not (g.current and ns.Live.IsWatched(g.current)) then g.current = id pointedKey = nil end
        if ns.Tracker then ns.Tracker.hidden = false end
    elseif g.current == id then
        g.current = nil
        pointedKey = nil
    end
    if not quiet then Guide.Refresh() end
end

function Guide.IsTracked(id) return ns.Live.IsWatched(id) end

---The next tracked achievement after the active one.
function Guide.Next()
    local list = Tracked()
    if #list == 0 then return end
    local g, at = DB(), 0
    for i, id in ipairs(list) do if id == g.current then at = i end end
    g.current = list[at % #list + 1]
    pointedKey = nil
    Guide.Refresh()
end

---Skips the objective on top (for this session): the next one of the same achievement comes.
function Guide.Skip()
    if step and step.index then skipped[step.id .. ":" .. step.index] = true end
    pointedKey = nil
    Guide.Refresh()
end

---Tracks the achievements of the zone the player is in: the ones still to earn with an objective on this map, the best
---estimate first (up to TRACK_ZONE_MAX). The first of them becomes the active one. Returns how many.
function Guide.TrackZone()
    local here = Here()
    if not (here and ns.GuideMaps) then return 0 end
    local list = {}
    for _, e in ipairs(ns.Scan.Entries()) do
        local maps = ns.GuideMaps[e.id]
        if maps and not e.event then
            for _, m in ipairs(maps) do
                if m == here.m then list[#list + 1] = e break end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.id < b.id
    end)
    local n = math.min(#list, Guide.TRACK_ZONE_MAX)
    for i = 1, n do Guide.Track(list[i].id, true, true) end
    if n > 0 then DB().current = list[1].id end
    pointedKey = nil
    Guide.Refresh()
    return n
end

---Stops tracking every achievement the player tracked.
function Guide.UntrackAll()
    for _, id in ipairs(Tracked()) do Guide.Track(id, false, true) end
    DB().current = nil
    pointedKey = nil
    Guide.Refresh()
end

--------------------------------------------------------------------------------
-- The arrow: the game's map pin, and our own arrow in the tracker
--------------------------------------------------------------------------------
---Sets the game's map pin (and its navigation on the screen) on the objective's place. True when the pin was set.
---Never for a place in another world: the game cannot navigate there, and the pin would only mislead.
function Guide.Point(s, say)
    local p = s and s.place
    if not p or s.reachable == false then return false end
    if not (C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.SetUserWaypoint and UiMapPoint) then return false end
    local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, p.m)
    if not (ok and can) then return false end
    local set = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(p.m, p.x / 100, p.y / 100))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    end)
    if set and say then
        local link
        if C_Map.GetUserWaypointHyperlink then
            local okL, l = pcall(C_Map.GetUserWaypointHyperlink)
            if okL and type(l) == "string" and l ~= "" then link = l end
        end
        ns.Print(L["Map pin on %s."]:format(Guide.StepText(s)) .. (link and ("  " .. link) or ""))
    end
    return set
end

---OUR ARROW (the user's print of 02/12: *"faltou uma seta também, tive que ir olhando o mapa e abrindo toda hora"*):
---where the objective is from where the player looks, and how far. The rotation is counter-clockwise from "ahead"; the
---world's x points north and y west, and the game's facing counts from the north, counter-clockwise (GetPlayerFacing).
---nil in an instance (no position), in another world, or when the game does not say.
---@return number|nil rotation, number|nil yards
function Guide.Arrow(s)
    s = s or step
    if not (s and s.place and s.reachable ~= false) then return nil end
    local hw = HereWorld()
    if not hw then return nil end
    local tw = World(s.place.m, s.place.x, s.place.y)
    if not (tw and tw.c == hw.c) then return nil end
    local okF, facing = pcall(rawget(_G, "GetPlayerFacing") or function() end)
    facing = okF and ns.Plain(facing)
    if type(facing) ~= "number" then return nil end
    local dx, dy = tw.x - hw.x, tw.y - hw.y
    local angle = math.atan2(dy, dx) - facing
    return angle, math.sqrt(dx * dx + dy * dy)
end

---The objective on top, the achievement it belongs to and how it is going (for the tracker).
function Guide.CurrentStep() return step end

-- REPLANNING while the player moves (the quest guide studied on 03/12/2026: the plan is redone after 50 yards moved
-- when it is older than 30 s, and at once on arriving at the step's place); never on every frame
Guide.REPLAN_YARDS, Guide.REPLAN_AGE, Guide.ARRIVE_YARDS = 50, 30, 8
local plannedAt, plannedFrom = 0, nil

---Whether the plan should be redone now: true after REPLAN_YARDS moved with a plan older than REPLAN_AGE seconds, on
---arriving within ARRIVE_YARDS of the step's place, or on another continent than the plan's.
function Guide.ShouldReplan()
    if not step then return false end
    local hw = HereWorld()
    if not hw then return false end
    if not plannedFrom or plannedFrom.c ~= hw.c then return true end
    local moved = math.sqrt((hw.x - plannedFrom.x) ^ 2 + (hw.y - plannedFrom.y) ^ 2)
    local p = step.place
    local pw = p and World(p.m, p.x, p.y)
    if pw and pw.c == hw.c and moved > 1 and math.sqrt((pw.x - hw.x) ^ 2 + (pw.y - hw.y) ^ 2) <= Guide.ARRIVE_YARDS then
        return true
    end
    return moved >= Guide.REPLAN_YARDS and (GetTime() - plannedAt) >= Guide.REPLAN_AGE
end

-- "WHILE YOU'RE HERE" (the quest guide studied on 03/12/2026): another tracked achievement whose next objective is this
-- close is worth doing on the way; the tracker says so on its line
Guide.NEAR_YARDS = 300

---Yards to the next objective of a tracked achievement when it is near (same continent, no trip, within NEAR_YARDS).
function Guide.Near(id)
    local s = Guide.Step(id)
    if not (s and s.place) or s.travel then return nil end
    local hw = HereWorld()
    local pw = World(s.place.m, s.place.x, s.place.y)
    if not (hw and pw and hw.c == pw.c) then return nil end
    local d = math.sqrt((pw.x - hw.x) ^ 2 + (pw.y - hw.y) ^ 2)
    return d <= Guide.NEAR_YARDS and d or nil
end

function Guide.Refresh()
    if not ns.db then return end
    local id = Guide.Current()
    step = id and Guide.Step(id) or nil
    plannedAt, plannedFrom = GetTime(), HereWorld()
    if step and ns.db.guideArrow ~= false then
        -- the key has the place: a treasure in sight, or the zone, moves the pin when it changes
        local p = step.place
        local key = step.id .. ":" .. tostring(step.index) .. (p and (":" .. math.floor(p.x * 10) .. ":" .. math.floor(p.y * 10)) or "")
        if key ~= pointedKey and step.place then
            pointedKey = key
            Guide.Point(step, false)
        end
    end
    if ns.Tracker then ns.Tracker.Refresh() end
    if ns.RefreshWindow and ns.Window and ns.Window() and ns.Window().tab == "follow" then ns.RefreshWindow() end
end

--------------------------------------------------------------------------------
-- By itself: the objective done, the achievement earned, the zone changed
--------------------------------------------------------------------------------
local pending = false
local function Soon()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function() pending = false Guide.Refresh() end)
end

ns.On("PLAYER_LOGIN", function()
    ns.On("CRITERIA_UPDATE", Soon)
    ns.On("QUEST_TURNED_IN", Soon)
    ns.On("ZONE_CHANGED_NEW_AREA", Soon)
    -- a treasure or a rare coming into the minimap's range: the arrow can point at it
    ns.On("VIGNETTE_MINIMAP_UPDATED", Soon)
    ns.On("VIGNETTES_UPDATED", Soon)
    -- the plan changes with: a quest taken (its next point), landing from a flight, entering or leaving an instance,
    -- the hearthstone bound to another inn
    ns.On("QUEST_ACCEPTED", Soon)
    ns.On("PLAYER_CONTROL_GAINED", Soon)
    ns.On("PLAYER_ENTERING_WORLD", Soon)
    ns.On("HEARTHSTONE_BOUND", function() C_Timer.After(1, Guide.Refresh) end)
    -- moving: a light look every 2 s, only while something is tracked (Guide.ShouldReplan)
    C_Timer.NewTicker(2, function()
        if step and Guide.ShouldReplan() then Soon() end
    end)
    ns.On("ACHIEVEMENT_EARNED", function(id)
        local g = DB()
        if g.current == id then
            local info = ns.Info(id)
            ns.Print(L["%s earned: the next tracked one comes."]:format(info and info.name or "?"))
            g.current = nil
            pointedKey = nil
        end
        Soon()
    end)
    C_Timer.After(2, Guide.Refresh)
end)
