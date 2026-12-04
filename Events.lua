-- RocketAchievements | Events.lua
-- The world events of the game's calendar, now and in the next 30 days, each with its category of achievements
-- (Data/Achievements.lua: ns.AchHoliday, from the game's Holidays tables). The research of 02/12/2026: the veterans'
-- advice is to do an event's achievements while it is on, and no addon puts that beside "where to start".
--
-- How it reads: C_Calendar.GetDayEvent(monthOffset, day, i) for each day, the offset counted from the month the
-- calendar is SHOWING (C_Calendar.GetMonthInfo(0)), so the player's calendar is never moved. A holiday's eventID is
-- its Holidays id (checked 02/12: the Kalimdor Cup is 1395 in the calendar and in the table). In a restricted place
-- (an encounter, a key, a match) the calendar's fields come as blocked values: then nothing is read now, and the tab
-- says so.
local ADDON, ns = ...

local Events = {}
ns.Events = Events

Events.DAYS = 30
local cache, blocked

local function Plain(v) return ns.Plain(v) end

---A CalendarTime as a number that orders (year, month, day, hour, minute).
local function Stamp(t)
    if type(t) ~= "table" then return nil end
    local y, m, d = Plain(t.year), Plain(t.month), Plain(t.monthDay)
    if type(y) ~= "number" or type(m) ~= "number" or type(d) ~= "number" then return nil end
    return (((y * 100 + m) * 100 + d) * 100 + (Plain(t.hour) or 0)) * 100 + (Plain(t.minute) or 0)
end

---Day/month of a CalendarTime: 06/12.
function Events.Day(t)
    if type(t) ~= "table" then return "" end
    return ("%02d/%02d"):format(Plain(t.monthDay) or 0, Plain(t.month) or 0)
end

local function Read()
    blocked = false
    local out, byId = {}, {}
    local C = rawget(_G, "C_Calendar")
    local D = rawget(_G, "C_DateAndTime")
    if not (C and C.GetDayEvent and C.GetNumDayEvents and C.GetMonthInfo and D and D.GetCurrentCalendarTime) then
        return out
    end
    local okN, now = pcall(D.GetCurrentCalendarTime)
    local okS, shown = pcall(C.GetMonthInfo, 0)
    if not (okN and type(now) == "table" and okS and type(shown) == "table") then return out end
    local ny, nm, nd = Plain(now.year), Plain(now.month), Plain(now.monthDay)
    local sy, sm = Plain(shown.year), Plain(shown.month)
    if not (ny and nm and nd and sy and sm) then return out end
    local nowStamp = Stamp(now)
    local base = (ny * 12 + nm) - (sy * 12 + sm)      -- the offset of THIS month from the one the calendar shows
    local y, m, d = ny, nm, nd
    for _ = 0, Events.DAYS do
        local offset = base + ((y * 12 + m) - (ny * 12 + nm))
        local okC, n = pcall(C.GetNumDayEvents, offset, d)
        n = okC and Plain(n) or 0
        for i = 1, n do
            local okE, ev = pcall(C.GetDayEvent, offset, d, i)
            if okE and type(ev) == "table" then
                local kind = ev.calendarType
                if issecretvalue and issecretvalue(kind) then
                    blocked = true
                    return {}
                end
                local id = Plain(ev.eventID)
                local cat = type(id) == "number" and ns.AchHoliday and ns.AchHoliday[id]
                if kind == "HOLIDAY" and cat then
                    local e = byId[cat]
                    if not e then
                        e = { id = id, category = cat, title = Plain(ev.title), start = ev.startTime, finish = ev.endTime }
                        byId[cat] = e
                        out[#out + 1] = e
                    end
                    local s, f = Stamp(ev.startTime), Stamp(ev.endTime)
                    e.now = (s and f and s <= nowStamp and nowStamp <= f) or e.now
                    e.sort = math.min(e.sort or math.huge, s or math.huge)
                end
            end
        end
        -- the next day
        local days = 31
        if m == 4 or m == 6 or m == 9 or m == 11 then days = 30
        elseif m == 2 then days = ((y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0) and 29 or 28 end
        d = d + 1
        if d > days then d, m = 1, m + 1 end
        if m > 12 then m, y = 1, y + 1 end
    end
    table.sort(out, function(a, b)
        if (a.now and 1 or 0) ~= (b.now and 1 or 0) then return a.now and true or false end
        return (a.sort or 0) < (b.sort or 0)
    end)
    for _, e in ipairs(out) do
        if type(e.title) ~= "string" or e.title == "" then
            local okT, t = pcall(GetCategoryInfo, e.category)
            e.title = okT and Plain(t) or "?"
        end
    end
    return out
end

---The events on and coming (the ones with achievements), the ones on first. Read once per opening of the window.
function Events.List(fresh)
    if fresh or not cache then cache = Read() end
    return cache
end

---True when the last reading met the calendar's blocked values (a restricted place).
function Events.Blocked() return blocked end

---What is missing of one event's category, and its total.
function Events.Missing(e)
    local missing, points = 0, 0
    for _, a in ipairs(ns.Scan.Entries()) do
        if a.category == e.category then missing, points = missing + 1, points + a.points end
    end
    local okT, total = pcall(GetCategoryNumAchievements, e.category, true)
    return missing, Plain(okT and total) or nil, points
end

-- The calendar asks the server for its events when it opens (the game's own calendar does this on show); the list is
-- read again when they arrive.
function Events.Open()
    local C = rawget(_G, "C_Calendar")
    if C and C.OpenCalendar then pcall(C.OpenCalendar) end
end
ns.On("CALENDAR_UPDATE_EVENT_LIST", function()
    cache = nil
    if ns.RefreshWindow then ns.RefreshWindow() end
end)
