local _, ns = ...

-- Who the inviter is, when they aren't in the group finder: race and class straight away (from the
-- invite's GUID) and level, guild and zone from a /who. SendWho only runs from a click, so the
-- panel's Who button sends it; the answer is the who list (WHO_LIST_UPDATE, or a line in chat for a
-- short list), read by name, and no answer in a few seconds means they weren't found.

local Who = {}
ns.Who = Who

local issecret, Safe = FrogLib.issecret, FrogLib.Safe
Who.WAIT = 5 -- seconds to wait for an answer

-- Race and class from the inviter's GUID: { class, className, race }, or nil.
function Who.FromGUID(guid)
    if type(guid) ~= "string" or issecret(guid) or guid == "" or not GetPlayerInfoByGUID then return nil end
    local ok, className, class, race = pcall(GetPlayerInfoByGUID, guid)
    if not ok then return nil end
    class, className, race = Safe(class), Safe(className), Safe(race)
    if type(class) ~= "string" or class == "" then return nil end
    return { class = class, className = className, race = race }
end

-- A who list row as a plain table, or nil.
local function Row(index)
    if C_FriendList and C_FriendList.GetWhoInfo then
        local ok, info = pcall(C_FriendList.GetWhoInfo, index)
        -- (a table the game hides throws when indexed)
        if not ok or type(info) ~= "table" or issecret(info) or (canaccesstable and not canaccesstable(info)) then
            return nil
        end
        return {
            name = Safe(info.fullName), guild = Safe(info.fullGuildName), level = Safe(info.level),
            race = Safe(info.raceStr), className = Safe(info.classStr), class = Safe(info.filename),
            area = Safe(info.area),
        }
    elseif GetWhoInfo then
        local ok, name, guild, level, race, className, area, class = pcall(GetWhoInfo, index)
        if not ok then return nil end
        return {
            name = Safe(name), guild = Safe(guild), level = Safe(level), race = Safe(race),
            className = Safe(className), class = Safe(class), area = Safe(area),
        }
    end
end

-- `name` in the who list the game holds now (not a namesake with another surname), or nil.
function Who.Find(name)
    if not ns.Finder.Key(name) then return nil end
    local count = 0
    if C_FriendList and C_FriendList.GetNumWhoResults then
        local ok, results = pcall(C_FriendList.GetNumWhoResults)
        count = ok and Safe(results) or 0
    elseif GetNumWhoResults then
        local ok, results = pcall(GetNumWhoResults)
        count = ok and Safe(results) or 0
    end
    for i = 1, math.min(tonumber(count) or 0, 50) do
        local row = Row(i)
        if row and ns.Finder.Same(row.name, name) then return row end
    end
end

-- Sends the /who (only from a click). True when the game took it. An exact name (WHO_TAG_EXACT, as the game's own
-- name-click /who) with its Forever surname ("First-Surname", as Blizzard writes it there), so a short name can't be
-- lost among longer ones nor a namesake answer; the answer goes to the who list rather than chat (SetWhoToUi) until
-- Who.Done, so WHO_LIST_UPDATE always comes and nothing is printed.
local toUi = false
function Who.Send(name)
    local target = ns.Finder.Target(name)
    if not target then return false end
    local filter = WHO_TAG_EXACT and (WHO_TAG_EXACT .. target) or ('n-"' .. (target:match("^[^%-]+") or target) .. '"')
    if C_FriendList and C_FriendList.SetWhoToUi then
        pcall(C_FriendList.SetWhoToUi, true)
        toUi = true
    end
    if C_FriendList and C_FriendList.SendWho then
        return (pcall(C_FriendList.SendWho, filter))
    elseif SendWho then
        return (pcall(SendWho, filter))
    end
    return false
end

-- The answer came (or didn't): /who answers go back to chat, unless a who list window is open (it wants them).
function Who.Done()
    if not toUi then return end
    toUi = false
    local open = (_G.WhoFrame and _G.WhoFrame:IsShown()) or (_G.LFGWhoListFrame and _G.LFGWhoListFrame:IsShown())
    if not open then pcall(C_FriendList.SetWhoToUi, false) end
end

-- Level, zone and class without a /who, for a friend or guild member (FrogInvite.Finder.Known), merged into `info`.
function Who.FromKnown(name, info)
    local known = ns.Finder.Known(name)
    if not known then return info end
    info = info or {}
    for key, value in pairs(known) do
        if value ~= nil and value ~= "" then info[key] = value end
    end
    return info
end
