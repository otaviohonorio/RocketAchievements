-- RocketAchievements | Core.lua
-- Where to start earning achievement points, what each achievement gives, and each one followed LIVE: going right,
-- at risk, failed or done. (02/12/2026) The user: "algo mais completo, mais funcional e que seja possível acompanhar a
-- conquista acontecendo em tempo real, saber se esta dando certo ou falhando e com o objetivo de abrir o app e saber por
-- onde começar e ir conquistando os pontos (...) e até vendo o que pode ganhar com as conquistas"; and on raids: "quando
-- ela fica vermelha, é por que falhou (...) seria legal ter algo mais automatizado, que vai avisando".
local ADDON, ns = ...

ns.TITLE = "|cffff6a00Rocket|r Achievements"
ns.NAME = "Rocket Achievements"
ns.LOGO = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\Logo.png"
ns.LOGO_SEAL = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\Minimap.png"

-- The key is the English text, so a missing translation still reads.
ns.L = setmetatable({}, { __index = function(_, k) return k end })

---A word the GAME already has, in the player's language (GlobalStrings): never translated by us. `en` only when the
---client lacks it.
function ns.G(name, en)
    local v = rawget(_G, name)
    return type(v) == "string" and v ~= "" and v or en
end

---An expansion's name as the game writes it (EXPANSION_NAME<n>); empty for an achievement tied to none (the user,
---07/12: a lone dash looked ugly).
function ns.ExpansionName(exp)
    if type(exp) ~= "number" then return "" end
    return ns.G("EXPANSION_NAME" .. exp, "")
end

ns.defaults = {
    minimapButton = true,
    auto = true,          -- in an instance, follow its achievements by itself; on a boss pull, that boss's
    alertFail = true,     -- the warning when the game marks a criterion failed
    alertDone = true,     -- and when one is completed
    sound = true,
    tracker = true,       -- the live panel on the screen
    guideArrow = true,    -- the tracker sets the game's map pin on each new objective (Guide.lua)
    -- watch = { [achievementID] = true }: what the player follows (no limit of ten, the game's own tracker's)
    -- tracker position: trackerPos = { point, relPoint, x, y }; window position: pos
}

-- The development log is replaced by Log.lua (not in the package): here it does nothing.
ns.Log = setmetatable({ enabled = false }, {
    __index = function() return function() end end,
})

function ns.Print(...)
    print(ns.TITLE .. ":", ...)
end

--------------------------------------------------------------------------------
-- Events: many listeners per event, one frame.
--------------------------------------------------------------------------------
local listeners = {}
local frame = CreateFrame("Frame")

function ns.On(event, fn)
    if not listeners[event] then
        listeners[event] = {}
        frame:RegisterEvent(event)
    end
    table.insert(listeners[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
    local list = listeners[event]
    for i = 1, #list do
        list[i](...)
    end
end)

ns.On("ADDON_LOADED", function(addon)
    if addon ~= ADDON then return end
    RocketAchievementsDB = RocketAchievementsDB or {}
    for k, v in pairs(ns.defaults) do
        if RocketAchievementsDB[k] == nil then RocketAchievementsDB[k] = v end
    end
    ns.db = RocketAchievementsDB
    ns.db.watch = type(ns.db.watch) == "table" and ns.db.watch or {}
    ns.db.minimap = type(ns.db.minimap) == "table" and ns.db.minimap or {}
    if ns.Log.Start then ns.Log.Start() end
end)

---The game's addon compartment (the menu by the minimap): a click opens the window, as every Rocket addon.
function RocketAchievements_OnCompartmentClick()
    ns.ToggleWindow()
end

--------------------------------------------------------------------------------
-- What the game says about one achievement, read safely. Every call in pcall: an id the client does not know answers
-- nil instead of an error, and a value blocked by Blizzard is never compared.
--------------------------------------------------------------------------------
local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
ns.Plain = Plain

---@return table|nil { id, name, points, completed, description, flags, icon, reward, account, earnedByMe, month, day, year }
function ns.Info(id)
    if type(id) ~= "number" or not GetAchievementInfo then return nil end
    local ok, aid, name, points, completed, month, day, year, description, flags, icon, reward, isGuild, wasEarnedByMe =
        pcall(GetAchievementInfo, id)
    if not ok or not Plain(aid) or type(Plain(name)) ~= "string" then return nil end
    if isGuild then return nil end
    flags = Plain(flags) or 0
    return {
        id = aid, name = name, points = Plain(points) or 0, completed = Plain(completed) and true or false,
        description = Plain(description) or "", flags = flags, icon = Plain(icon),
        reward = (type(Plain(reward)) == "string" and reward ~= "") and reward or nil,
        account = bit.band(flags, 0x20000) ~= 0, earnedByMe = Plain(wasEarnedByMe) and true or false,
        month = Plain(month), day = Plain(day), year = Plain(year),
    }
end

---The criteria of one achievement as the game says them now: text, done, quantity, required, eligible (false = the
---game marked it failed: the red "Failed" of its tracker), duration and elapsed (a timed criterion).
function ns.Criteria(id)
    local out = {}
    if not (GetAchievementNumCriteria and GetAchievementCriteriaInfo) then return out end
    local okN, n = pcall(GetAchievementNumCriteria, id)
    n = okN and Plain(n) or 0
    for i = 1, n do
        local ok, text, ctype, done, qty, req, _, cflags, asset, qtyText, criteriaID, eligible, duration, elapsed =
            pcall(GetAchievementCriteriaInfo, id, i)
        if ok then
            out[#out + 1] = {
                text = Plain(text) or "", done = Plain(done) and true or false, qty = Plain(qty) or 0,
                req = Plain(req) or 0, qtyText = Plain(qtyText), id = Plain(criteriaID), type = Plain(ctype),
                asset = Plain(asset),
                bar = Plain(cflags) and bit.band(Plain(cflags), 1) ~= 0 or false,
                eligible = Plain(eligible) ~= false, duration = Plain(duration), elapsed = Plain(elapsed),
            }
        end
    end
    return out
end

---Done and required over all criteria (a criterion with a quantity counts its quantity; one without counts 1).
function ns.Progress(criteria)
    local have, need = 0, 0
    for _, c in ipairs(criteria) do
        if c.req and c.req > 1 then
            have, need = have + math.min(c.qty or 0, c.req), need + c.req
        else
            have, need = have + (c.done and 1 or 0), need + 1
        end
    end
    return have, need
end

---Whether the game still lets this achievement be earned now (IsAchievementEligible; nil = it does not say).
function ns.Eligible(id)
    if not IsAchievementEligible then return nil end
    local ok, v = pcall(IsAchievementEligible, id)
    if not ok then return nil end
    v = Plain(v)
    if v == nil then return nil end
    return v and true or false
end

---The game's link of an achievement, for the chat.
function ns.Link(id)
    local ok, link = pcall(GetAchievementLink, id)
    return ok and Plain(link) or nil
end

---A link into the chat box, as the game's tracker does (ChatFrameUtil.InsertLink; the older global as a fallback).
function ns.InsertLink(link)
    local util = rawget(_G, "ChatFrameUtil")
    if util and util.InsertLink then return util.InsertLink(link) end
    local f = rawget(_G, "ChatEdit_InsertLink")
    if f then return f(link) end
end

---Opens the game's achievement window on one achievement (Blizzard_AchievementObjectiveTracker.lua:58-65).
function ns.OpenAchievement(id)
    if not AchievementFrame and AchievementFrame_LoadUI then pcall(AchievementFrame_LoadUI) end
    if not AchievementFrame then return end
    if not AchievementFrame:IsShown() and AchievementFrame_ToggleAchievementFrame then
        pcall(AchievementFrame_ToggleAchievementFrame)
    end
    if AchievementFrame_SelectAchievement then pcall(AchievementFrame_SelectAchievement, id) end
end

---The tooltip of one achievement: the game's link tooltip when it gives one (name, description, criteria, reward, in
---the player's language), and a line of ours on how it is followed.
function ns.ShowAchievementTip(owner, id, fromPanel)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local link = ns.Link(id)
    if link then
        GameTooltip:SetHyperlink(link)
    else
        local info = ns.Info(id)
        GameTooltip_SetTitle(GameTooltip, info and info.name or "?")
        if info then GameTooltip_AddNormalLine(GameTooltip, info.description) end
    end
    local risk = ns.AchRisk and ns.AchRisk[id]
    if risk and bit.band(risk, 1) ~= 0 then
        GameTooltip_AddErrorLine(GameTooltip, ns.L["This one can fail: the game marks it in red when it does."])
    end
    if risk and bit.band(risk, 2) ~= 0 then
        GameTooltip_AddNormalLine(GameTooltip, ns.L["It runs on a timer."])
    end
    GameTooltip_AddBlankLineToTooltip(GameTooltip)
    if fromPanel == "tracker" or fromPanel == "trackerActive" then
        GameTooltip_AddInstructionLine(GameTooltip, fromPanel == "tracker" and ns.L["Click: guide this one"]
            or ns.L["Click: open it in the achievements window"])
        GameTooltip_AddInstructionLine(GameTooltip, ns.L["Shift-click: stop tracking"])
        GameTooltip_AddInstructionLine(GameTooltip, ns.L["Right-click: more options"])
        GameTooltip:Show()
        return
    elseif fromPanel == "row" then
        GameTooltip_AddInstructionLine(GameTooltip, ns.L["Click: show the details"])
    elseif fromPanel then
        GameTooltip_AddInstructionLine(GameTooltip, ns.L["Click: open it in the achievements window"])
    else
        GameTooltip_AddInstructionLine(GameTooltip, ns.Live and ns.Live.IsWatched(id) and ns.L["Click: stop tracking"]
            or ns.L["Click: track it"])
    end
    GameTooltip_AddInstructionLine(GameTooltip, ns.L["Shift-click: link it in the chat"])
    GameTooltip:Show()
end
