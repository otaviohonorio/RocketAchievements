-- RocketAchievements | Commands.lua
-- `/rach` opens the window; `/rach tracker` shows the tracker, or collapses it when open. (`/ra` is the game's: raid chat.)
local ADDON, ns = ...
local L = ns.L

SLASH_ROCKETACHIEVEMENTS1 = "/rach"

SlashCmdList["ROCKETACHIEVEMENTS"] = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "tracker" then
        ns.Tracker.Toggle()
    elseif msg == "help" then
        ns.Print(L["/rach: open the window.  /rach tracker: show or collapse the tracker."])
    else
        ns.ToggleWindow()
    end
end
