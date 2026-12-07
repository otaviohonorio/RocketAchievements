-- RocketAchievements | Scan.lua
-- Every achievement the player can still earn, read from the game in slices (no frame freezes), and an ESTIMATE of
-- the effort of each, so the list can start with the most points for the least work: "abrir o app e saber por onde
-- começar" (the user, 02/12/2026).
--
-- THE ESTIMATE, honestly. No table of the game says how long an achievement takes. What it does say, and is used:
--   * how much of it is already done (the criteria, live): a 9 of 10 is closer than a 0 of 10;
--   * where it is done: the root of its category (exploring is easier than rated PvP) and, for an instance, whether
--     it is a dungeon or a raid and whether it is of the current expansion or an old one (old ones are done alone);
--   * whether it can fail or runs on a timer (Data/Achievements.lua, from the game's criteria): a little harder;
--   * its points. A world event's achievement only counts while its event is on.
-- The result is a label (easy, medium, hard), never a number of minutes we do not have.
local ADDON, ns = ...
local L = ns.L

local Scan = {}
ns.Scan = Scan

local SKIP_ROOTS = { [1] = true, [81] = true, [15076] = true, [15234] = true }   -- statistics, feats, guild, legacy
-- Read for this character's points even though "where to start" leaves them out: a Feat or a Legacy achievement this
-- character earned counts in its points like any other (only Statistics and Guild are never points of a character).
local NEVER_ROOTS = { [1] = true, [15076] = true }
-- The weight of each root of the game's categories (Achievement_Category): 1 = the easiest kind of work.
local WEIGHT = {
    [97] = 1.0,      -- Exploration
    [96] = 1.5,      -- Quests
    [15246] = 1.5,   -- Collections
    [15606] = 1.5,   -- Housing
    [92] = 2.0,      -- Characters
    [169] = 2.0,     -- Professions
    [15117] = 2.0,   -- Pet Battles
    [15301] = 2.0,   -- Expansion Features
    [15625] = 2.0,   -- Talebound
    [15522] = 2.5,   -- Delves
    [201] = 3.0,     -- Reputation
    [155] = 3.0,     -- World Events
    [168] = 3.0,     -- Dungeons & Raids (refined by the instance below)
    [95] = 6.0,      -- Player vs. Player
}
local SLICE = 120          -- achievements read per frame

local entries, byId = {}, {}
local earned = {}          -- the ones already earned (light: no criteria read), shown at the list's end
local running, doneAt
local charPoints           -- the points of what THIS character earned (GetAchievementInfo's wasEarnedByMe)
local instOf               -- achievement -> instance map (from Data/Achievements.lua, built once)

local function InstanceOf(id)
    if not instOf then
        instOf = {}
        for m, list in pairs(ns.AchInstance or {}) do
            for _, a in ipairs(list) do instOf[a] = m end
        end
    end
    return instOf[id]
end

local function CurrentExpansion()
    local f = rawget(_G, "GetServerExpansionLevel") or rawget(_G, "GetExpansionLevel")
    local ok, v = pcall(f or function() end)
    return ok and type(v) == "number" and v or 11
end

---The weight of the kind of work: the root, refined for an instance (alone in an old one, a group in a current one).
local function Weight(root, id)
    local m = InstanceOf(id)
    local it = m and ns.AchInstanceType and ns.AchInstanceType[m]
    if it then
        local kind, exp = it[1], it[2]
        local old = exp < CurrentExpansion() - 1
        if kind == 2 then return old and 2.0 or 6.0 end     -- raid
        if kind == 1 then return old and 1.5 or 3.5 end     -- dungeon
        if kind == 3 or kind == 4 then return 6.0 end        -- battleground, arena
        return old and 2.0 or 3.0                            -- scenario
    end
    return WEIGHT[root] or 2.5
end

---What one achievement asks, measured: the effort, its label and the score that orders "where to start".
function Scan.Estimate(e)
    local remaining = e.need > 0 and (1 - e.have / e.need) or 1
    local effort = e.weight * (0.3 + remaining) + ((e.risk and e.risk > 0) and 1 or 0)
    e.effort = effort
    e.ease = effort <= 1.6 and "easy" or (effort <= 3.5 and "medium" or "hard")
    e.score = math.max(e.points, 1) / effort
    return e
end

local function Read(id, category, root, tally)
    local info = ns.Info(id)
    if not info then return nil end
    if info.completed and tally and info.earnedByMe then tally.points = tally.points + (info.points or 0) end
    if SKIP_ROOTS[root] then return nil end
    local have, need
    if info.completed then
        have, need = 1, 1
    else
        have, need = ns.Progress(ns.Criteria(id))
    end
    local e = {
        id = id, name = info.name, points = info.points, icon = info.icon, reward = info.reward,
        rewardKind = ns.AchReward and ns.AchReward[id] or (info.reward and "other") or nil,
        exp = ns.AchExpansion and ns.AchExpansion[id] or nil,   -- nil: tied to no expansion
        account = info.account, category = category, root = root, have = have, need = need,
        risk = ns.AchRisk and ns.AchRisk[id], event = root == 155, weight = Weight(root, id),
        description = info.description,
        done = info.completed or nil, day = info.day, month = info.month, year = info.year,
    }
    return Scan.Estimate(e)
end

---Reads everything again, a slice per frame; `onDone` when finished. A second call while one runs only adds the
---callback.
function Scan.Run(onDone)
    if running then
        if onDone then running.callbacks[#running.callbacks + 1] = onDone end
        return
    end
    if not (GetCategoryList and GetCategoryNumAchievements and GetAchievementInfo) then return end
    local ok, cats = pcall(GetCategoryList)
    if not ok or type(cats) ~= "table" then return end
    running = { callbacks = { onDone }, queue = {} }
    for _, c in ipairs(cats) do
        local root = ns.AchRoot and ns.AchRoot[c]
        if not (root and NEVER_ROOTS[root]) then
            local okN, n = pcall(GetCategoryNumAchievements, c)
            n = okN and ns.Plain(n) or 0
            for i = 1, n do running.queue[#running.queue + 1] = { c, i, root } end
        end
    end
    local fresh, freshById, freshDone, at = {}, {}, {}, 1
    local tally = { points = 0 }
    local function Step()
        local stop = math.min(at + SLICE - 1, #running.queue)
        for k = at, stop do
            local q = running.queue[k]
            local okI, id = pcall(GetAchievementInfo, q[1], q[2])
            id = okI and ns.Plain(id) or nil
            if type(id) == "number" and freshById[id] == nil then   -- false = read, not in the list
                freshById[id] = false
                local e = Read(id, q[1], q[3], tally)
                if e and e.done then
                    freshDone[#freshDone + 1] = e
                elseif e then
                    fresh[#fresh + 1] = e
                    freshById[id] = e
                end
            end
        end
        at = stop + 1
        running.at = at
        if at <= #running.queue then
            C_Timer.After(0, Step)
            return
        end
        for k, v in pairs(freshById) do if v == false then freshById[k] = nil end end
        entries, byId, earned, doneAt, charPoints = fresh, freshById, freshDone, GetTime(), tally.points
        local cbs = running.callbacks
        running = nil
        if ns.Log then ns.Log.Add("scan", { n = #entries }) end
        for _, cb in ipairs(cbs) do if cb then pcall(cb) end end
    end
    Step()
end

function Scan.Running() return running ~= nil end
---The points of what this character earned (nil before the first reading).
function Scan.CharPoints() return charPoints end
---How much of the reading is done, 0 to 1 (nil when none runs): the window's loading indicator shows it.
function Scan.Done()
    if not running then return nil end
    local n = #running.queue
    return n > 0 and math.min(((running.at or 1) - 1) / n, 1) or 0
end
function Scan.Entries() return entries end
---The ones already earned (the list shows them at its end, unless the filter hides them).
function Scan.Earned() return earned end
function Scan.Get(id) return byId[id] end
function Scan.ReadyAt() return doneAt end

---One achievement read again (after its criteria moved), keeping its place in the list.
function Scan.Refresh(id)
    local old = byId[id]
    if not old then return nil end
    local e = Read(id, old.category, old.root)
    if e and e.done then earned[#earned + 1] = e end     -- just earned: it moves to the list's end
    if not e or e.done then
        byId[id] = nil
        for i, x in ipairs(entries) do
            if x.id == id then table.remove(entries, i) break end
        end
        return nil
    end
    for k, v in pairs(e) do old[k] = v end
    return old
end

local EASE_ORDER = { easy = 1, medium = 2, hard = 3 }
local function Pct(e) return e.need > 0 and e.have / e.need or 0 end
Scan.Pct = Pct

-- The orders of the list's column headers: each a "comes first" with the score as the tie-break (the default order).
local SORTS = {
    score = function(a, b) return a.score > b.score end,
    name = function(a, b) return a.name < b.name end,
    cat = function(a, b) return (a.categoryName or "") < (b.categoryName or "") end,
    diff = function(a, b) return EASE_ORDER[a.ease] < EASE_ORDER[b.ease] end,
    pts = function(a, b) return a.points > b.points end,
    exp = function(a, b) return (a.exp or -1) > (b.exp or -1) end,      -- the newest first, none last
    pct = function(a, b) return Pct(a) > Pct(b) end,
}
local function Same(key, a, b)
    if key == "name" then return a.name == b.name end
    if key == "cat" then return (a.categoryName or "") == (b.categoryName or "") end
    if key == "diff" then return a.ease == b.ease end
    if key == "pts" then return a.points == b.points end
    if key == "exp" then return (a.exp or -1) == (b.exp or -1) end
    if key == "pct" then return Pct(a) == Pct(b) end
    return a.score == b.score
end

-- The reward kinds the filter names one by one; any other kind (customization, item...) is "other".
local REWARD_MAIN = { mount = true, pet = true, title = true, toy = true, decor = true, appearance = true }
function Scan.RewardKey(e)
    local k = e.rewardKind
    if k == nil then return "none" end
    return REWARD_MAIN[k] and k or "other"
end

-- a set of the filter: none ticked = all pass
local function InSet(set, k) return not (set and next(set)) or set[k] == true end

---"Where to start": the entries that pass the filter, best score first (or by a column's order). Every field combines.
---@param filter table|nil { text = string|nil, sort = "score"|"name"|"cat"|"diff"|"pts"|"pct",
---  reward = kind|nil (one kind: the Rewards tab's), category = id|nil (one category: an event's),
---  cats = { [root] = true }, exp = { [ExpansionID|"none"] = true }, rewards = { [kind|"other"|"none"] = true },
---  diff = { [ease] = true }, subs = { [a subcategory of the game] = true } (with cats: either passes) (each: the ones ticked; empty = all), started = bool (only the ones begun),
---  hideEvents = bool, hideRisk = bool (hide the ones that can fail or run on a timer),
---  inZone = function(e)|nil (only the ones of the player's zone), always = id|nil (shown whatever the filter says) }
local function Pass(filter, text, e)
        local ok = true
        if filter.reward then ok = e.rewardKind == filter.reward end
        if ok and filter.category then ok = e.category == filter.category end
        -- the category: a whole one of the game (cats, by its root) or one of its subcategories (subs); either counts
        local anyC, anyS = filter.cats and next(filter.cats), filter.subs and next(filter.subs)
        if anyC or anyS then
            ok = ok and ((anyC and filter.cats[e.root or e.category]) or (anyS and filter.subs[e.category])) and true
        end
        ok = ok and InSet(filter.exp, e.exp or "none")
            and InSet(filter.rewards, Scan.RewardKey(e)) and InSet(filter.diff, e.ease)
        if ok and filter.started and (e.have or 0) == 0 then ok = false end
        if ok and filter.hideRisk and e.risk and bit.band(e.risk, 3) ~= 0 then ok = false end
        if ok and filter.hideEvents and e.event and not filter.category then ok = false end
        if ok and filter.inZone and not filter.inZone(e) then ok = false end
        if ok and text and not e.name:lower():find(text, 1, true) then ok = false end
        return ok or e.id == filter.always
end

-- the earned ones: the latest first
local function Newer(a, b)
    local ka = (a.year or 0) * 10000 + (a.month or 0) * 100 + (a.day or 0)
    local kb = (b.year or 0) * 10000 + (b.month or 0) * 100 + (b.day or 0)
    if ka ~= kb then return ka > kb end
    return a.id < b.id
end

---The earned ones that pass the same filter (the list's end), the latest first.
function Scan.RankedEarned(filter)
    filter = filter or {}
    local text = filter.text and filter.text ~= "" and filter.text:lower() or nil
    local out = {}
    for _, e in ipairs(earned) do
        if e.id ~= filter.always and Pass(filter, text, e) then out[#out + 1] = e end
    end
    table.sort(out, Newer)
    return out
end

function Scan.Ranked(filter)
    filter = filter or {}
    local out = {}
    local text = filter.text and filter.text ~= "" and filter.text:lower() or nil
    for _, e in ipairs(entries) do
        if Pass(filter, text, e) then out[#out + 1] = e end
    end
    local key = SORTS[filter.sort or "score"] and (filter.sort or "score") or "score"
    if key == "cat" then
        for _, e in ipairs(out) do
            if e.categoryName == nil then
                local okC, n = pcall(GetCategoryInfo, e.category)
                e.categoryName = okC and ns.Plain(n) or ""
            end
        end
    end
    local first = SORTS[key]
    table.sort(out, function(a, b)
        if not Same(key, a, b) then return first(a, b) end
        if a.score ~= b.score then return a.score > b.score end
        return a.id < b.id
    end)
    return out
end

---The subcategories of the game under `root` that hold something still to earn, by name, with how many.
---@return table[] { { id, name, count }, ... }
-- the expansions ticked (`exp`, a set; empty or nil = all): the Category tree shows only what they have
local function InExp(exp, e) return not (exp and next(exp)) or exp[e.exp or "none"] == true end

function Scan.Subs(root, exp)
    local n, out = {}, {}
    for _, e in ipairs(entries) do
        if InExp(exp, e) and (e.root or e.category) == root and e.category ~= root then n[e.category] = (n[e.category] or 0) + 1 end
    end
    for c, k in pairs(n) do
        local ok, name = pcall(GetCategoryInfo, c)
        name = ok and ns.Plain(name)
        if type(name) == "string" and name ~= "" then out[#out + 1] = { c, name, k } end
    end
    table.sort(out, function(a, b) return a[2] < b[2] end)
    return out
end

---The roots of the game's categories that hold something still to earn, by name: the filter's Category submenu.
---@return table[] { { id, name }, ... }
function Scan.Roots(exp)
    local seen, out = {}, {}
    for _, e in ipairs(entries) do
        local r = e.root or e.category   -- a category our table does not know yet (a new patch): its own
        if r and not seen[r] and InExp(exp, e) then
            seen[r] = true
            local ok, name = pcall(GetCategoryInfo, r)
            name = ok and ns.Plain(name)
            if type(name) == "string" and name ~= "" then out[#out + 1] = { r, name } end
        end
    end
    table.sort(out, function(a, b) return a[2] < b[2] end)
    return out
end

---How many achievements still to earn give each kind of reward (the Summary tab's and the Rewards tab's counts).
function Scan.RewardCounts()
    local n = {}
    for _, e in ipairs(entries) do
        if e.rewardKind then n[e.rewardKind] = (n[e.rewardKind] or 0) + 1 end
    end
    return n
end

---The ones nearest to done: begun (something done), more than one step, best share first.
function Scan.Near(max)
    local out = {}
    for _, e in ipairs(entries) do
        if e.need > 1 and e.have > 0 and not e.event then out[#out + 1] = e end
    end
    table.sort(out, function(a, b)
        local pa, pb = Pct(a), Pct(b)
        if pa ~= pb then return pa > pb end
        return a.points > b.points
    end)
    for i = #out, (max or 4) + 1, -1 do out[i] = nil end
    return out
end

---Why the estimate says what it says, in the player's words: one line each (the row's drawer).
function Scan.Reasons(e)
    local L = ns.L
    local lines = {}
    if e.need > 1 then lines[#lines + 1] = L["Done: %d of %d"]:format(e.have, e.need) end
    local m = InstanceOf(e.id)
    local it = m and ns.AchInstanceType and ns.AchInstanceType[m]
    if it then
        local old = it[2] < CurrentExpansion() - 1
        local kind = it[1]
        lines[#lines + 1] = (kind == 2 and (old and L["A raid of an old expansion"] or L["A raid of a recent expansion"]))
            or (kind == 1 and (old and L["A dungeon of an old expansion"] or L["A dungeon of a recent expansion"]))
            or ((kind == 3 or kind == 4) and L["A battleground or an arena"]) or L["A scenario"]
    elseif e.root then
        local okR, rn = pcall(GetCategoryInfo, e.root)
        rn = okR and ns.Plain(rn)
        if type(rn) == "string" and rn ~= "" then lines[#lines + 1] = L["Kind of work: %s"]:format(rn) end
    end
    if e.risk and bit.band(e.risk, 1) ~= 0 then lines[#lines + 1] = L["This one can fail: the game marks it in red when it does."] end
    if e.risk and bit.band(e.risk, 2) ~= 0 then lines[#lines + 1] = L["It runs on a timer."] end
    if e.event then lines[#lines + 1] = L["Only while its world event is on."] end
    return lines
end

---The points within reach: the sum of the "easy" ones (what the header shows).
function Scan.EasyPoints()
    local n, pts = 0, 0
    for _, e in ipairs(entries) do
        if e.ease == "easy" and not e.event then n, pts = n + 1, pts + e.points end
    end
    return n, pts
end

ns.EASE_TEXT = { easy = L["Easy"], medium = L["Medium"], hard = L["Hard"] }
