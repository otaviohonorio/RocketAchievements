-- RocketAchievements | Summary.lua
-- The numbers of the Summary tab and of the window's header, all asked of the game: the account's points, this
-- character's (Scan.lua adds what this character earned), how many are done, the game's own summary categories with
-- their progress, the latest earned and the next milestone of points. The user, 02/12/2026: *"falta informações gerais
-- em cima, os pontos atuais e etc"*.
local ADDON, ns = ...

local Summary = {}
ns.Summary = Summary

-- The categories of the game's own summary (Blizzard_AchievementUI.lua, ACHIEVEMENTUI_SUMMARYCATEGORIES, client
-- 12.1.7): its global once the game's window has loaded, this copy before.
local SUMMARY = { 92, 96, 97, 15522, 95, 168, 169, 201, 155, 15117, 15246 }
Summary.MILESTONE = 1000   -- the next round thousand of points

local function Num(f, ...)
    if type(f) ~= "function" then return nil end
    local ok, a, b = pcall(f, ...)
    if not ok then return nil end
    return ns.Plain(a), ns.Plain(b)
end

---The account's points (the game's header number).
function Summary.AccountPoints()
    local v = Num(rawget(_G, "GetTotalAchievementPoints"))
    return type(v) == "number" and v or nil
end

---Done and the total of the account (GetNumCompletedAchievements: total, completed).
function Summary.Completed()
    local total, done = Num(rawget(_G, "GetNumCompletedAchievements"))
    if type(total) ~= "number" or type(done) ~= "number" then return nil end
    return done, total
end

---The next milestone of points and the one before it: { from, to, missing }.
function Summary.Milestone(points)
    if type(points) ~= "number" then return nil end
    local step = Summary.MILESTONE
    local from = math.floor(points / step) * step
    return { from = from, to = from + step, missing = from + step - points }
end

---The game's summary categories, each with what is done and its total, its subcategories included (one level, as the
---game's own AchievementFrame_GetCategoryTotalNumAchievements).
function Summary.Categories()
    local cats = rawget(_G, "ACHIEVEMENTUI_SUMMARYCATEGORIES")
    if type(cats) ~= "table" or #cats == 0 then cats = SUMMARY end
    local parentOf = {}
    local okL, list = pcall(GetCategoryList)
    if okL and type(list) == "table" then
        for _, c in ipairs(list) do
            local _, parent = Num(GetCategoryInfo, c)
            if type(parent) == "number" then parentOf[c] = parent end
        end
    end
    local out = {}
    for _, id in ipairs(cats) do
        local name = Num(GetCategoryInfo, id)
        local total, done = Num(GetCategoryNumAchievements, id, true)
        total, done = total or 0, done or 0
        for c, p in pairs(parentOf) do
            if p == id then
                local t, d = Num(GetCategoryNumAchievements, c, true)
                total, done = total + (t or 0), done + (d or 0)
            end
        end
        if type(name) == "string" and name ~= "" and total > 0 then
            out[#out + 1] = { id = id, name = name, done = done, total = total }
        end
    end
    return out
end

---The latest achievements earned (the game's own list), with their date.
function Summary.Recent(max)
    local out = {}
    local ok, a, b, c, d, e = pcall(rawget(_G, "GetLatestCompletedAchievements") or function() end)
    if not ok then return out end
    for _, id in ipairs({ a, b, c, d, e }) do
        id = ns.Plain(id)
        local info = type(id) == "number" and ns.Info(id)
        if info then out[#out + 1] = info end
        if #out >= (max or 3) then break end
    end
    return out
end

---A date of the game's (day, month, year of two digits) in the player's short form: 02/12/26.
function Summary.Date(info)
    if not (info and info.day and info.month) then return "" end
    return ("%02d/%02d/%02d"):format(info.day, info.month, (info.year or 0) % 100)
end

-- What this character earned changes its points: read again when the window shows (the reading is in slices).
ns.On("ACHIEVEMENT_EARNED", function()
    Summary.stale = true
    if ns.RefreshWindow then ns.RefreshWindow() end
end)
