-- RocketAchievements | Live.lua
-- Following achievements LIVE: what the player chose (no limit of ten) and, by itself, those of the instance he is in
-- and of the boss he pulled. (02/12/2026) The user: "em raids (...) quando ela fica vermelha, é por que falhou, tem um
-- controle ali dentro, mas seria legal ter algo mais automatizado, que vai avisando".
--
-- THE SIGNAL IS THE GAME'S: each criterion's `eligible` (GetAchievementCriteriaInfo) and IsAchievementEligible -- what
-- paints the game's own tracker red ("Failed", Blizzard_AchievementObjectiveTracker.lua:130-131). The combat log is
-- closed to addons since 12.0, so nothing finer exists.
--
-- ITS MEANING CHANGES FROM FIGHT TO FIGHT, and that is why this file looks at CHANGES, not at a colour. Learnt from
-- the Instance Achievement Tracker's Midnight raids (read, not copied): some achievements start red and turn green
-- when the condition is met (everyone /kneel to Salhadaar), some go red for a moment and come back (Vaelgor &
-- Ezzorak's tethers: it waits 10 s before calling it failed). So, per achievement, the state at the pull is the
-- reference: red -> green is "condition met"; green -> red is "at risk" at once and "failed" only if it STAYS red
-- for CONFIRM seconds or the boss dies with it red. The game's own completion (ACHIEVEMENT_EARNED) is the final word.
local ADDON, ns = ...
local L = ns.L

local Live = {}
ns.Live = Live

local CONFIRM = 10           -- seconds red before a green -> red becomes "failed" (the tether case above)
local TICK = 1               -- the game sends no event for every flip of `eligible`: a look per second in a fight

-- id -> { source = "watch"/"instance"/"encounter", start = bool|nil, red = bool, redSince = t, state = string,
--         have, need, criteria = {...}, timer = { duration, elapsed, at } }
local followed = {}
local encounter            -- { id, name, list = {achievementIDs} } while a boss fight is on
local instanceMap
local ticker
local listeners = {}

function Live.OnChange(fn) listeners[#listeners + 1] = fn end
local function Changed()
    for _, fn in ipairs(listeners) do pcall(fn) end
end

-- The states, in the words the screen uses (Locales): what the player reads at a glance.
Live.STATE = {
    progress = ns.G("IN_PROGRESS", "In Progress"), ok = L["Going right"], met = L["Condition met"], risk = L["At risk"],
    failed = ns.G("FAILED", "Failed"), done = ns.G("COMPLETE", "Complete"),
}

local function Alert(text, sound)
    if not ns.db then return end
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo["RAID_WARNING"])
    end
    ns.Print(text)
    if ns.db.sound and sound and PlaySound then pcall(PlaySound, sound) end
end

---Is the achievement red now (any criterion not eligible, or the achievement itself not eligible)?
local function RedNow(id, crit)
    for _, c in ipairs(crit) do
        if not c.done and c.eligible == false then return true end
    end
    if #crit == 0 then
        local e = ns.Eligible(id)
        if e == false then return true end
    end
    return false
end

local function Read(id, f)
    local info = ns.Info(id)
    if not info then return false end
    f.name, f.icon, f.points, f.description = info.name, info.icon, info.points, info.description
    local crit = ns.Criteria(id)
    f.criteria = crit
    f.have, f.need = ns.Progress(crit)
    f.timer = nil
    for _, c in ipairs(crit) do
        if c.duration and c.duration > 0 and c.elapsed and c.elapsed < c.duration then
            f.timer = { duration = c.duration, elapsed = c.elapsed, at = GetTime() }
        end
    end
    if info.completed then
        f.state = "done"
        return true
    end
    local red = RedNow(id, crit)
    if f.start == nil then f.start = red end
    local now = GetTime()
    if red then
        if not f.red then f.redSince = now end
        if f.start == false then
            -- green at the pull, red now: at risk at once, failed when it stays red
            f.state = (now - (f.redSince or now) >= CONFIRM) and "failed" or "risk"
        else
            f.state = f.state == "met" and "risk" or "progress"
        end
    else
        f.redSince = nil
        if f.start == true then f.state = "met"
        elseif encounter and encounter.set and encounter.set[id] then f.state = "ok"
        else f.state = "progress" end
    end
    f.red = red
    return true
end

---Looks at every followed achievement again; warns on the changes that matter.
function Live.Update()
    for id, f in pairs(followed) do
        local before = f.state
        if Read(id, f) and f.state ~= before and before ~= nil then
            if f.state == "failed" and ns.db.alertFail then
                Alert(L["Failed: %s"]:format(f.name), SOUNDKIT and SOUNDKIT.RAID_WARNING)
            elseif f.state == "risk" and ns.db.alertFail then
                Alert(L["At risk: %s"]:format(f.name), nil)
            elseif f.state == "met" and ns.db.alertDone then
                Alert(L["Condition met: %s"]:format(f.name), SOUNDKIT and SOUNDKIT.READY_CHECK)
            end
            if ns.Log then ns.Log.Add("estado", { id = id, de = before, para = f.state, red = f.red, start = f.start }) end
        end
    end
    Changed()
end

local function Follow(id, source)
    local f = followed[id]
    if f then
        if source == "encounter" or f.source ~= "watch" then f.source = f.source == "watch" and "watch" or source end
        return f
    end
    f = { source = source }
    if Read(id, f) and f.state ~= "done" then
        followed[id] = f
        return f
    end
    return nil
end

local function Unfollow(source)
    for id, f in pairs(followed) do
        if f.source == source then followed[id] = nil end
    end
end

---What the player chose, followed always.
function Live.Watch(id, on)
    if not ns.db then return end
    ns.db.watch[id] = on and true or nil
    if on then
        local f = Follow(id, "watch")
        if f then f.source = "watch" end
    else
        local f = followed[id]
        if f and f.source == "watch" then followed[id] = nil end
        Live.Reload()
    end
    Changed()
end

function Live.IsWatched(id) return ns.db and ns.db.watch[id] and true or false end

local function StartTicker()
    if not ticker then ticker = C_Timer.NewTicker(TICK, Live.Update) end
end

local function StopTicker()
    if ticker then ticker:Cancel() ticker = nil end
end

---The instance's achievements, by itself (option `auto`).
local function EnterInstance()
    Unfollow("instance")
    instanceMap = nil
    if not (ns.db and ns.db.auto) then return end
    local ok, _, kind, _, _, _, _, _, mapID = pcall(GetInstanceInfo)
    if not ok or not kind or kind == "none" or type(mapID) ~= "number" then return end
    instanceMap = mapID
    local list = ns.AchInstance and ns.AchInstance[mapID]
    local n = 0
    for _, id in ipairs(list or {}) do
        if Follow(id, "instance") then n = n + 1 end
    end
    if n > 0 then
        ns.Print(L["%d achievement(s) of this place you do not have yet: they are being tracked."]:format(n))
    end
end

function Live.Reload()
    for id in pairs(ns.db and ns.db.watch or {}) do Follow(id, "watch") end
    EnterInstance()
    Changed()
end

function Live.Followed() return followed end
function Live.Encounter() return encounter end
function Live.InstanceMap() return instanceMap end

---The pull: the achievements of THIS fight come first, with their state at the pull as the reference.
local function EncounterStart(encounterID, name)
    encounterID = ns.Plain(encounterID)
    if not (ns.db and ns.db.auto) or type(encounterID) ~= "number" then return end
    local list = ns.AchEncounter and ns.AchEncounter[encounterID]
    encounter = { id = encounterID, name = name, set = {} }
    local lines = {}
    for _, id in ipairs(list or {}) do
        encounter.set[id] = true
        local f = Follow(id, "encounter")
        if not f then encounter.set[id] = nil end
        if f then
            f.start, f.red, f.redSince = nil, nil, nil
            Read(id, f)
            local risk = ns.AchRisk and ns.AchRisk[id]
            lines[#lines + 1] = (ns.Link(id) or f.name) .. ((risk and risk > 0) and (" " .. L["(can fail)"]) or "")
        end
    end
    if #lines > 0 then
        ns.Print(L["In this fight: %s"]:format(table.concat(lines, ", ")))
        StartTicker()
    end
    Changed()
end

local function EncounterEnd(encounterID, _, _, _, success)
    encounterID, success = ns.Plain(encounterID), ns.Plain(success)
    if not encounter or encounter.id ~= encounterID then return end
    Live.Update()
    if success == 1 then
        for id in pairs(encounter.set) do
            local f = followed[id]
            if f and f.state ~= "done" and f.red and f.start == false and ns.db.alertFail then
                Alert(L["Failed: %s"]:format(f.name), SOUNDKIT and SOUNDKIT.RAID_WARNING)
                f.state = "failed"
            end
        end
    end
    encounter = nil
    StopTicker()
    -- the fight's own achievements go back to being the instance's (or leave, if they were only the fight's)
    for id, f in pairs(followed) do
        if f.source == "encounter" then
            f.source = (ns.AchInstance and instanceMap and ns.AchInstance[instanceMap]) and "instance" or nil
            if not f.source then followed[id] = nil end
        end
        f.start = nil
    end
    Changed()
end

ns.On("PLAYER_LOGIN", function() C_Timer.After(2, Live.Reload) end)
ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(1, function() EnterInstance() Changed() end) end)
ns.On("ZONE_CHANGED_NEW_AREA", function() EnterInstance() Changed() end)
ns.On("CRITERIA_UPDATE", function() if next(followed) then Live.Update() end end)
ns.On("TRACKED_ACHIEVEMENT_UPDATE", function() if next(followed) then Live.Update() end end)
ns.On("ENCOUNTER_START", EncounterStart)
ns.On("ENCOUNTER_END", EncounterEnd)
ns.On("ACHIEVEMENT_EARNED", function(id)
    id = ns.Plain(id)
    local f = id and followed[id]
    if f then
        if ns.db.alertDone then Alert(ns.G("ACHIEVEMENT_UNLOCKED", "Achievement Earned") .. ": " .. f.name, nil) end
        followed[id] = nil
        if ns.db.watch then ns.db.watch[id] = nil end
    end
    if ns.Scan and id then ns.Scan.Refresh(id) end
    Changed()
end)
