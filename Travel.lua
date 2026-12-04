-- Rocket addons | Travel.lua -- the SAME file in every addon that guides (Achievements, Mount): tools/rotas_viagem.py
-- --check compares them; change it in one, copy it to the others.
--
-- THE WAY THERE (the user, 03/12/2026: *"pedi para montar as rotas"*, step by step like a quest guide; lesson
-- L-151): when the objective is on another continent -- or a portal makes it much nearer -- the player gets the trip
-- step by step: "Take the portal to Dornogal" (the arrow at the portal), "Use your Hearthstone", "Cast Teleport:
-- Valdrakken", and then the objective itself.
--
-- A shortest-path search (Dijkstra) over
--   * flying or walking in a straight line on one continent (the game's "world": GetWorldPosFromMapPos), at SPEED;
--   * the portals and passages of Data/Travel.lua (one way, of the player's side or both);
--   * the Hearthstone and the items like it, when the player has one ready and the game says where it is bound
--     (GetBindLocation: an inn's area, or a city of the travel map);
--   * the player's own teleport spells and items (a mage's "Teleport:", a dungeon's "Path of", a toy).
-- The result is a list of legs; the step on top is the first one, and the plan is made again as the player moves on
-- (a new zone, a landing): what is left is always the way from where they stand.
local ADDON, ns = ...
local L = ns.L

local Travel = {}
ns.Travel = Travel

local SPEED = 25          -- yd/s: a mount on the ground and in the air, between the two (only to compare ways)
local PORTAL = 8          -- s: through a portal (the loading screen)
local CAST = 18           -- s: a teleport's cast and its loading screen
local SHORTCUT = 0.6      -- a way through portals on the same continent: at most this share of the straight one...
local SHORTCUT_MIN = 90   -- ...and at least this many seconds shorter
local MAX_WAIT = 300      -- s: a teleport that is ready later than this is left out

-- how a passage is taken (tools/rotas_viagem.py HOW)
local KIND = { [0] = "portal", [1] = "npc", [2] = "walk", [3] = "teleporter", [4] = "console", [5] = "boat" }
-- seconds through each kind: a boat counts its expected wait and ride (no timetable: the mean, as a planner without
-- one does), a way on foot its walk, the rest a loading screen
local COST = { [2] = 10, [4] = 10, [5] = 240 }

local function Plain(v) return ns.Plain and ns.Plain(v) or v end

local function Side()
    local ok, f = pcall(rawget(_G, "UnitFactionGroup") or function() end, "player")
    f = ok and Plain(f)
    return f == "Alliance" and 1 or (f == "Horde" and 2 or 0)
end

local function MapName(m)
    if not (m and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, m)
    return ok and type(info) == "table" and Plain(info.name) or nil
end
Travel.MapName = MapName

-- An end of Data/Travel.lua: { world map, wx, wy, UiMap, x, y } -> a node
local function Node(e) return { c = e[1], wx = e[2], wy = e[3], m = e[4], x = e[5], y = e[6] } end

local function Yards(a, b)
    if a.c ~= b.c then return nil end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
end

--------------------------------------------------------------------------------
-- What the player has: cooldowns, the bind point, the teleports
--------------------------------------------------------------------------------
---Seconds until an item can be used (0 now), or nil when the player has none of it.
local function ItemWait(item)
    local have = false
    if C_Item and C_Item.GetItemCount then
        local ok, n = pcall(C_Item.GetItemCount, item)
        n = ok and Plain(n)
        have = type(n) == "number" and n > 0
    end
    if not have then
        local hasToy = rawget(_G, "PlayerHasToy")
        local ok, t = pcall(hasToy or function() end, item)
        have = ok and Plain(t) == true
    end
    if not have then return nil end
    if not (C_Container and C_Container.GetItemCooldown) then return 0 end
    local ok, start, duration = pcall(C_Container.GetItemCooldown, item)
    start, duration = ok and Plain(start), ok and Plain(duration)
    if type(start) ~= "number" or type(duration) ~= "number" or start <= 0 or duration <= 1.5 then return 0 end
    local now = rawget(_G, "GetTime") and GetTime() or 0
    local left = start + duration - now
    return left > 0 and left or 0
end
Travel.ItemWait = ItemWait

---Seconds until a spell the player knows can be cast (0 now), or nil when the player does not know it.
local function SpellWait(spell)
    if not (C_SpellBook and C_SpellBook.IsSpellKnown) then return nil end
    local ok, known = pcall(C_SpellBook.IsSpellKnown, spell)
    if not (ok and Plain(known) == true) then return nil end
    if not (C_Spell and C_Spell.GetSpellCooldown) then return 0 end
    local okC, cd = pcall(C_Spell.GetSpellCooldown, spell)
    local start = okC and type(cd) == "table" and Plain(cd.startTime)
    local duration = okC and type(cd) == "table" and Plain(cd.duration)
    if type(start) ~= "number" or type(duration) ~= "number" or start <= 0 or duration <= 1.5 then return 0 end
    local now = rawget(_G, "GetTime") and GetTime() or 0
    local left = start + duration - now
    return left > 0 and left or 0
end
Travel.SpellWait = SpellWait

---The character's key in the saved bind points ("Name-Realm"), or nil when the game does not say.
local function CharKey()
    local okN, n = pcall(rawget(_G, "UnitName") or function() end, "player")
    local okR, r = pcall(rawget(_G, "GetRealmName") or function() end)
    n, r = okN and Plain(n), okR and Plain(r)
    if type(n) ~= "string" or n == "" or type(r) ~= "string" or r == "" then return nil end
    return n .. "-" .. r
end

local function Round(v) return math.floor(v * 10 + 0.5) / 10 end

---(03/12) The inn the player binds at, as the game says where they stand at that moment (HEARTHSTONE_BOUND: they are
---beside the innkeeper). The table of inns (TrinityCore's) stops at Cataclysm; this covers every inn of every
---expansion for a character that binds with the addon on. Saved with the area name, so a later bind elsewhere (made
---with the addon off) never takes the player to the old one.
function Travel.RecordBind()
    local G, key = ns.Guide, CharKey()
    if not (ns.db and key and G and G.Here and G.World) then return false end
    local okB, name = pcall(rawget(_G, "GetBindLocation") or function() end)
    name = okB and Plain(name)
    local here = G.Here()
    local w = here and here.x and G.World(here.m, here.x, here.y)
    if type(name) ~= "string" or name == "" or not w then return false end
    ns.db.binds = type(ns.db.binds) == "table" and ns.db.binds or {}
    ns.db.binds[key] = { name = name, e = { w.c, Round(w.x), Round(w.y), here.m, Round(here.x), Round(here.y) } }
    return true
end
-- the bind point's name may change only after the event: read it a moment later
ns.On("HEARTHSTONE_BOUND", function() C_Timer.After(0.5, Travel.RecordBind) end)

---Where the Hearthstone takes the player: the inn this character bound at with the addon on (RecordBind), else the inn
---of the area the game names (GetBindLocation), else a city of the travel map with that name. nil when the game does
---not say or the place is not known.
function Travel.Bind()
    local okB, name = pcall(rawget(_G, "GetBindLocation") or function() end)
    name = okB and Plain(name)
    if type(name) ~= "string" or name == "" then return nil end
    local key = CharKey()
    local mine = key and ns.db and type(ns.db.binds) == "table" and ns.db.binds[key]
    if type(mine) == "table" and mine.name == name and type(mine.e) == "table" then return Node(mine.e), name end
    if C_Map and C_Map.GetAreaInfo then
        for area, e in pairs(ns.TravelInns or {}) do
            local ok, an = pcall(C_Map.GetAreaInfo, area)
            if ok and Plain(an) == name then return Node(e), name end
        end
    end
    for _, p in ipairs(ns.TravelPortals or {}) do
        for _, e in ipairs({ p[1], p[2] }) do
            if MapName(e[4]) == name then return Node(e), name end
        end
    end
    return nil, name
end

---The teleports the player can use now (or within MAX_WAIT): { node, kind = "hearth"|"spell"|"item", id, wait }.
function Travel.Teleports()
    local out = {}
    -- the Hearthstone and the items like it: the one ready first
    local bind, bindName = Travel.Bind()
    if bind then
        local best, bestWait
        for _, item in ipairs(ns.TravelHearth or {}) do
            local w = ItemWait(item)
            if w and (not bestWait or w < bestWait) then best, bestWait = item, w end
        end
        if best and bestWait <= MAX_WAIT then
            out[#out + 1] = { node = bind, kind = "hearth", id = best, wait = bestWait, bindName = bindName }
        end
    end
    for spell, e in pairs(ns.TravelSpells or {}) do
        local w = SpellWait(spell)
        if w and w <= MAX_WAIT then out[#out + 1] = { node = Node(e), kind = "spell", id = spell, wait = w } end
    end
    for item, e in pairs(ns.TravelItems or {}) do
        local w = ItemWait(item)
        if w and w <= MAX_WAIT then
            out[#out + 1] = { node = Node({ e[2], e[3], e[4], e[5], e[6], e[7] }), kind = "item", id = item, wait = w }
        end
    end
    return out
end

--------------------------------------------------------------------------------
-- The search
--------------------------------------------------------------------------------
---The way from `from` to `goal` (nodes: { c, wx, wy }), or nil when walking there is as good (or nothing joins them).
---`side` 1 Alliance, 2 Horde, 0 neither; `teleports` from Travel.Teleports.
---@return table|nil { legs = { { kind, place = {m,x,y}|nil, to = {m,x,y}, id, wait, seconds } }, seconds }
function Travel.Search(from, goal, side, teleports)
    if not (from and goal and from.c and goal.c) then return nil end
    -- the nodes: 1 the start, 2 the goal, then each usable portal's entrance (odd) and exit (even)
    local nodes, hop = { from, goal }, {}
    for i, p in ipairs(ns.TravelPortals or {}) do
        local fac = p[3]
        if fac == 0 or fac == side then
            nodes[#nodes + 1] = Node(p[1])
            local a = #nodes
            nodes[#nodes + 1] = Node(p[2])
            hop[a] = { to = #nodes, cost = COST[p[5] or 0] or PORTAL, kind = KIND[p[5] or 0] or "portal", portal = i }
        end
    end
    local cast = {}
    for _, t in ipairs(teleports or {}) do
        nodes[#nodes + 1] = t.node
        cast[#cast + 1] = { to = #nodes, cost = CAST + (t.wait or 0), t = t }
    end
    local n = #nodes
    local dist, prev, how, done = {}, {}, {}, {}
    for i = 1, n do dist[i] = math.huge end
    dist[1] = 0
    for _ = 1, n do
        local u, best = nil, math.huge
        for i = 1, n do
            if not done[i] and dist[i] < best then u, best = i, dist[i] end
        end
        if not u or u == 2 then break end
        done[u] = true
        local function Relax(v, cost, h)
            if not done[v] and best + cost < dist[v] then dist[v], prev[v], how[v] = best + cost, u, h end
        end
        -- by air or on foot, on the same continent: to the goal and to every portal's entrance
        local here = nodes[u]
        local yd = Yards(here, goal)
        if yd then Relax(2, yd / SPEED, "go") end
        for a in pairs(hop) do
            local y = Yards(here, nodes[a])
            if y then Relax(a, y / SPEED, "go") end
        end
        -- through a portal
        if hop[u] then Relax(hop[u].to, hop[u].cost, hop[u]) end
        -- a teleport, from the start only
        if u == 1 then
            for _, c in ipairs(cast) do Relax(c.to, c.cost, c) end
        end
    end
    if dist[2] == math.huge then return nil end
    -- the straight way (the same continent): a plan only when it is much shorter
    local direct = Yards(from, goal)
    if direct and not (dist[2] < direct / SPEED * SHORTCUT and direct / SPEED - dist[2] >= SHORTCUT_MIN) then
        return nil
    end
    local legs, v = {}, 2
    while prev[v] do
        local h, u = how[v], prev[v]
        if type(h) == "table" then
            local at, to = nodes[u], nodes[v]
            if h.t then
                table.insert(legs, 1, { kind = h.t.kind, id = h.t.id, wait = h.t.wait, bindName = h.t.bindName,
                                        to = { m = to.m, x = to.x, y = to.y }, seconds = h.cost })
            else
                table.insert(legs, 1, { kind = h.kind, place = { m = at.m, x = at.x, y = at.y },
                                        to = { m = to.m, x = to.x, y = to.y }, seconds = h.cost, portal = h.portal })
            end
        end
        v = u
    end
    if #legs == 0 then return nil end
    return { legs = legs, seconds = dist[2] }
end

--------------------------------------------------------------------------------
-- The way for a step
--------------------------------------------------------------------------------
local cache = { key = nil, plan = nil }

---The way from where the player stands to `place` ({ m, x, y }), cached while neither moves much; nil when there is
---no need (the straight way) or no position (in an instance).
function Travel.For(place)
    if not (place and ns.Guide and ns.Guide.Here and ns.Guide.World) then return nil end
    local here = ns.Guide.Here()
    if not (here and here.x) then return nil end
    local hw = ns.Guide.World(here.m, here.x, here.y)
    local gw = ns.Guide.World(place.m, place.x, place.y)
    if not (hw and gw) then return nil end
    local key = ("%d:%d:%d>%d:%d:%d"):format(here.m, here.x / 3, here.y / 3, place.m, place.x * 10, place.y * 10)
    if cache.key == key and cache.at and (GetTime() - cache.at) < 30 then return cache.plan end
    local plan = Travel.Search({ c = hw.c, wx = hw.x, wy = hw.y }, { c = gw.c, wx = gw.x, wy = gw.y }, Side(),
        Travel.Teleports())
    cache.key, cache.plan, cache.at = key, plan, GetTime()
    return plan
end

function Travel.Clear() cache.key = nil end

---"4:12"
function Travel.Clock(secs)
    local s = math.max(0, math.ceil(secs or 0))
    return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end

local function SpellName(id)
    local ok, n = pcall(C_Spell and C_Spell.GetSpellName or function() end, id)
    n = ok and Plain(n)
    return type(n) == "string" and n ~= "" and n or ("#" .. id)
end

local function ItemName(id)
    local ok, n = pcall(C_Item and C_Item.GetItemNameByID or function() end, id)
    n = ok and Plain(n)
    return type(n) == "string" and n ~= "" and n or ("#" .. id)
end

---What a leg says to do, in the player's words, with the game's own names.
function Travel.LegText(leg)
    local to = MapName(leg.to and leg.to.m) or "?"
    local text
    if leg.kind == "hearth" then
        text = L["Use %s to go to %s."]:format(ItemName(leg.id), leg.bindName or to)
    elseif leg.kind == "spell" then
        text = L["Cast %s to go to %s."]:format(SpellName(leg.id), to)
    elseif leg.kind == "item" then
        text = L["Use %s to go to %s."]:format(ItemName(leg.id), to)
    elseif leg.kind == "npc" then
        text = L["Talk to the one who takes you to %s (the arrow)."]:format(to)
    elseif leg.kind == "walk" then
        text = L["Go through here to %s (the arrow)."]:format(to)
    elseif leg.kind == "boat" then
        text = L["Take the boat to %s (the arrow)."]:format(to)
    elseif leg.kind == "console" then
        text = L["On board, use the navigation console to go to %s."]:format(to)
    elseif leg.kind == "teleporter" then
        text = L["Take the teleporter to %s (the arrow)."]:format(to)
    else
        text = L["Take the portal to %s (the arrow)."]:format(to)
    end
    if leg.wait and leg.wait > 0 then
        text = text .. " " .. L["Ready in %s."]:format(Travel.Clock(leg.wait))
    end
    return text
end
