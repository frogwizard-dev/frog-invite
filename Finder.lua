local _, ns = ...

-- The group finder side: reading listings out of the search results, remembering every group seen
-- (by each member's name, so an invite from any of them matches) and running searches. Forever's
-- finder is the vanilla-style one (leader, members, activities, comment; one category a search),
-- and anything the game may hide is read safely: left out, never compared. A search only lists
-- groups on your own layer; Quick Join (friends' and guild members' groups) and the inviter's own
-- FrogInvite (Comm.lua) reach the others. Their entries say so in `source` and belong to the one
-- player they were found for (`owner`): kept under that name only, never under the names they list.

local Finder = {}
ns.Finder = Finder

local issecret, Safe = FrogLib.issecret, FrogLib.Safe
local KEEP = 30 * 60 -- how long a group seen in the results is remembered (seconds)

local seen = {} -- [name key] = entry, for every member of every group seen
local current = {} -- [search result ID] = true, for the results the game holds now
local social = {} -- [search result ID] = true, for listings the game has given through Quick Join

-- Whether the game holds a listing now, so it can be read afresh (a Quick Join one only while the game still has
-- it, as Blizzard's Quick Join list checks).
local function Live(id)
    if id == nil then return false end
    if current[id] then return true end
    return social[id] == true and C_LFGList.HasSearchResultInfo ~= nil
        and Safe(C_LFGList.HasSearchResultInfo(id)) == true
end

-- Where a listing the game holds came from: nil for your search results, "quickjoin" for Quick Join.
local function SourceOf(id)
    if current[id] then return nil end
    return social[id] and "quickjoin" or nil
end

-- A name as a key: lowercased, without its realm or a Forever surname (after a space); nil when it's hidden or
-- missing.
function Finder.Key(name)
    if type(name) ~= "string" or issecret(name) or name == "" then return nil end
    return (name:match("^[^%- ]+") or name):lower()
end

-- A name's two parts, lowercased: the first name, and what follows it (on Forever the surname, which stands where a
-- realm does elsewhere: "First Surname" or "First-Surname"), or nil.
local function Parts(name)
    if type(name) ~= "string" or issecret(name) then return nil end
    local first, second = name:match("^([^%- ]+)[%- ]+([^%- ]+)")
    if first then return first:lower(), second:lower() end
    first = name:match("^[^%- ]+")
    return first and first:lower(), nil
end

-- Whether two names can be the same player: the same first name, and the same surname (or realm) where both have
-- one. Keys hold the first name only, so namesakes share one; this tells them apart.
function Finder.Same(a, b)
    local firstA, secondA = Parts(a)
    local firstB, secondB = Parts(b)
    return firstA ~= nil and firstA == firstB and (secondA == nil or secondB == nil or secondA == secondB)
end

-- A name as a whisper or exact /who wants it: the whole name, a Forever surname joined on as a realm is
-- ("First-Surname", as Blizzard's own exact /who writes it), or nil.
function Finder.Target(name)
    if type(name) ~= "string" or issecret(name) or name == "" then return nil end
    if not name:find(" ", 1, true) then return name end
    local replace = C_NameUtil and C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator
    if replace then
        local ok, target = pcall(replace, name)
        if ok and type(target) == "string" and not issecret(target) and target ~= "" then return target end
    end
    return (name:gsub(" ", "-", 1))
end

-- A table the game hands over can itself be secret (while chat is restricted): type() still says "table", and
-- indexing one throws, so it's checked first.
local function Readable(value)
    if type(value) ~= "table" or issecret(value) then return false end
    return not canaccesstable or canaccesstable(value) == true
end

local function Roles(roles)
    if not Readable(roles) then return nil end
    return { tank = Safe(roles.tank), healer = Safe(roles.healer), dps = Safe(roles.dps) }
end

local function Player(info)
    if not Readable(info) then return nil end
    return {
        name = Safe(info.name), level = Safe(info.level), area = Safe(info.areaName),
        class = Safe(info.classFilename), className = Safe(info.className),
        role = Safe(info.assignedRole), roles = Roles(info.lfgRoles), leader = Safe(info.isLeader),
    }
end

-- One search result as a plain table, or nil when the game won't give it.
local function Read(id, source)
    local ok, info = pcall(C_LFGList.GetSearchResultInfo, id)
    if not ok or not Readable(info) then return nil end
    local entry = {
        id = id,
        source = source,
        leader = Safe(info.leaderName),
        comment = Safe(info.comment),
        commentRaw = info.comment, -- may be secret while chat is restricted: only ever handed to SetText
        friends = (Safe(info.numCharFriends) or 0) + (Safe(info.numBNetFriends) or 0),
        guildMates = Safe(info.numGuildMates) or 0,
        numMembers = Safe(info.numMembers) or 0,
        age = Safe(info.age),
        delisted = Safe(info.isDelisted),
        autoAccept = Safe(info.autoAccept),
        generalPlaystyle = Safe(info.generalPlaystyle), -- the group type: learning, relaxed...
        newPlayerFriendly = Safe(info.newPlayerFriendly),
        activities = {},
        members = {},
        seenAt = GetTime(),
    }
    if Readable(info.activityIDs) then
        for _, activityID in ipairs(info.activityIDs) do
            activityID = Safe(activityID)
            if activityID then entry.activities[#entry.activities + 1] = activityID end
        end
    end
    for i = 1, math.min(entry.numMembers, 40) do
        local fine, player = pcall(C_LFGList.GetSearchResultPlayerInfo, id, i)
        player = fine and Player(player)
        if player then entry.members[#entry.members + 1] = player end
    end
    if #entry.members == 0 then
        -- Only the leader, when the members can't be read.
        local fine, player = pcall(C_LFGList.GetSearchResultLeaderInfo, id)
        player = fine and Player(player)
        if player then
            player.leader = true
            entry.members[1] = player
        end
    end
    return entry
end

local function Remember(entry)
    local leader = Finder.Key(entry.leader)
    if leader then seen[leader] = entry end
    for _, member in ipairs(entry.members) do
        local key = Finder.Key(member.name)
        if key then seen[key] = entry end
    end
end

-- Reads every result the game holds now into the memory (on each search's results).
function Finder.Snapshot()
    wipe(current)
    local ok, _, results = pcall(C_LFGList.GetSearchResults)
    if ok and Readable(results) then
        for _, id in ipairs(results) do
            id = Safe(id)
            if id then
                current[id] = true
                local entry = Read(id)
                if entry then Remember(entry) end
            end
        end
    end
    -- Forget groups not seen for a while.
    local now = GetTime()
    for key, entry in pairs(seen) do
        if now - entry.seenAt > KEEP then seen[key] = nil end
    end
end

-- Switched off: every group remembered let go (nothing is read or pruned while off).
function Finder.Forget()
    wipe(seen)
    wipe(current)
    wipe(social)
end

-- One of your search results changed (members joined or left, delisted): read again.
function Finder.Updated(id)
    id = Safe(id)
    if not (id and current[id]) then return end
    local entry = Read(id)
    if entry then Remember(entry) end
end

-- A group learnt of for one player some other way (Quick Join, their FrogInvite): kept under their name only, so
-- what one player's client sends is never filed under the other names it lists, and never over a search result
-- the game holds for them now. True when it was kept.
function Finder.Add(entry, name)
    local key = Finder.Key(name)
    if not key then return false end
    local held, live = Finder.Find(name)
    if live and held.source == nil then return false end
    entry.owner = name
    seen[key] = entry
    return true
end

-- Forgets what was learnt for `name` from `source` ("addon": their FrogInvite says they aren't listed now;
-- "quickjoin": Quick Join no longer has them).
function Finder.Drop(name, source)
    local key = Finder.Key(name)
    local entry = key and seen[key]
    if entry and entry.source == source and Finder.Same(entry.owner, name) then seen[key] = nil end
end

-- The listing of the group the player with this GUID is in, through Quick Join (Social Queue), or nil.
local function QuickJoinEntry(guid)
    local quickJoin = C_SocialQueue
    if not (quickJoin and quickJoin.GetGroupForPlayer and quickJoin.GetGroupQueues) then return nil end
    if type(guid) ~= "string" or issecret(guid) or guid == "" then return nil end
    local ok, group = pcall(quickJoin.GetGroupForPlayer, guid)
    if not ok or type(group) ~= "string" or issecret(group) then return nil end
    local fine, queues = pcall(quickJoin.GetGroupQueues, group)
    if not fine or not Readable(queues) then return nil end
    for _, queue in ipairs(queues) do
        local data = Readable(queue) and Readable(queue.queueData) and queue.queueData
        local id = data and Safe(data.queueType) == "lfglist" and Safe(data.lfgListID)
        if type(id) == "number" then
            social[id] = true
            local entry = Read(id, "quickjoin")
            if entry then return entry end
        end
    end
end

-- The group of `name` (with this GUID) through Quick Join: the game shares the groups of your friends, guild
-- members and community members whatever layer they're on, a listed one with its search result (Blizzard's Quick
-- Join list reads it the same way). The entry, or nil.
function Finder.FromQuickJoin(guid, name)
    local entry = QuickJoinEntry(guid)
    if entry then Finder.Add(entry, name) else Finder.Drop(name, "quickjoin") end
    return entry
end

local function Has(entry, key)
    if Finder.Key(entry.leader) == key then return true end
    for _, member in ipairs(entry.members) do
        if Finder.Key(member.name) == key then return true end
    end
    return false
end

-- The group `name` is in: its entry and whether the game holds it now (then it's read afresh), or nil.
function Finder.Find(name)
    local key = Finder.Key(name)
    if not key then return nil end
    local entry = seen[key]
    if not entry then return nil end
    -- One learnt for a player is theirs alone: a namesake's invite doesn't get it.
    if entry.owner and not Finder.Same(entry.owner, name) then return nil end
    if Live(entry.id) then
        local fresh = Read(entry.id, SourceOf(entry.id))
        -- A Quick Join listing found for this player is theirs even when its member list leaves them out.
        if fresh and (Has(fresh, key) or (entry.owner and fresh.source)) then
            if fresh.source then
                fresh.owner = entry.owner
                seen[key] = fresh
            else
                Remember(fresh)
            end
            return fresh, true
        end
    end
    return entry, false
end

------------------------------------------------------------------------------
-- Activities and categories
------------------------------------------------------------------------------

local function Activity(id)
    local ok, info = pcall(C_LFGList.GetActivityInfoTable, id)
    if ok and Readable(info) then return info end
end

local function FirstActivity(entry)
    return entry.activities[1] and Activity(entry.activities[1])
end

-- The names of what a group's listed for.
function Finder.ActivityNames(entry)
    local names = {}
    for _, id in ipairs(entry.activities) do
        local activity = Activity(id)
        local short, full = activity and Safe(activity.shortName), activity and Safe(activity.fullName)
        names[#names + 1] = (short ~= "" and short) or full or ("Activity " .. id)
    end
    return names
end

-- The dungeon's own banner art, to try in turn as { file, { left, right, top, bottom } } (a missing
-- file won't set): its journal pictures, then its lore painting and group finder background by name.
local LORE = "Interface\\EncounterJournal\\UI-EJ-LOREBG-"
local BACKGROUND = "Interface\\LFGFrame\\UI-LFG-BACKGROUND-"
local LORE_CUT = { 0.08, 0.69, 0.23, 0.35 } -- the painting inside the lore picture's frame
local BACKGROUND_CUT = { 0, 1, 0.31, 0.69 }

function Finder.Art(entry)
    local activity = FirstActivity(entry)
    if not activity then return nil end
    local tries = {}
    local mapID = Safe(activity.mapID)
    local journalAPI = C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap and EJ_GetInstanceInfo
    if mapID and mapID > 0 and journalAPI then
        local ok, journal = pcall(C_EncounterJournal.GetInstanceForGameMap, mapID)
        if ok and journal then
            local fine, _, _, background, _, lore = pcall(EJ_GetInstanceInfo, journal)
            if fine and lore and lore ~= 0 then tries[#tries + 1] = { lore, LORE_CUT } end
            if fine and background and background ~= 0 then tries[#tries + 1] = { background, { 0, 1, 0.3, 0.5 } } end
        end
    end
    local name = Safe(activity.fullName)
    local token = type(name) == "string" and name:gsub("[^%a]", "")
    if token and token ~= "" then
        tries[#tries + 1] = { LORE .. token, LORE_CUT }
        tries[#tries + 1] = { BACKGROUND .. token, BACKGROUND_CUT }
    end
    return tries
end

-- The online guild roster by name key: { level, zone, class, className }, read once a second at most (a panel asks
-- for each member row).
local roster, rosterAt = {}, nil
local function Roster()
    local now = GetTime()
    if rosterAt and now - rosterAt < 1 then return roster end
    rosterAt = now
    wipe(roster)
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, GetNumGuildMembers() do
            local memberName, _, _, level, className, zone, _, _, online, _, class = GetGuildRosterInfo(i)
            local key = Safe(online) and Finder.Key(memberName)
            if key then
                roster[key] = { level = Safe(level), zone = Safe(zone), className = Safe(className), class = Safe(class) }
            end
        end
    end
    return roster
end

-- A friend's info (online ones), or nil.
local function Friend(name)
    if not (C_FriendList and C_FriendList.GetFriendInfo) then return nil end
    local ok, info = pcall(C_FriendList.GetFriendInfo, name)
    if ok and Readable(info) and Safe(info.connected) then return info end
end

-- Where a player is, for those the game will say: a friend's or a guild member's zone.
function Finder.KnownZone(name)
    local key = Finder.Key(name)
    if not key then return nil end
    local friend = Friend(name)
    local area = friend and Safe(friend.area)
    if area and area ~= "" then return area end
    local member = Roster()[key]
    if member and member.zone and member.zone ~= "" then return member.zone end
end

-- Level, zone and class for a friend or guild member, without a /who: { level, area, className, class }, or nil.
function Finder.Known(name)
    local key = Finder.Key(name)
    if not key then return nil end
    local friend = Friend(name)
    if friend then
        return { level = Safe(friend.level), area = Safe(friend.area), className = Safe(friend.className) }
    end
    local member = Roster()[key]
    if member then
        return { level = member.level, area = member.zone, className = member.className, class = member.class }
    end
end

-- What the inviter is to you: "friend", "guild" or "ignored", or nil.
function Finder.Relation(name, guid)
    if type(guid) == "string" and not issecret(guid) and C_FriendList then
        if C_FriendList.IsIgnoredByGuid and Safe(C_FriendList.IsIgnoredByGuid(guid)) then return "ignored" end
        if C_FriendList.IsFriend and Safe(C_FriendList.IsFriend(guid)) then return "friend" end
        if IsGuildMember and Safe(IsGuildMember(guid)) then return "guild" end
    end
    local key = Finder.Key(name)
    if key and Friend(name) then return "friend" end
    if key and Roster()[key] then return "guild" end
end

-- The level range its activity suggests (the first one's): min, max, or nil.
function Finder.LevelRange(entry)
    local activity = FirstActivity(entry)
    if not activity then return nil end
    local low, high = Safe(activity.minLevelSuggestion), Safe(activity.maxLevelSuggestion)
    if type(low) == "number" and low > 0 then return low, (type(high) == "number" and high >= low) and high or nil end
end

-- The roles a listing still wants ({ "tank", ... }), from the game's member counts, or nil.
function Finder.OpenRoles(entry)
    if not (C_LFGList.GetSearchResultMemberCounts and Live(entry.id)) then return nil end
    local ok, counts = pcall(C_LFGList.GetSearchResultMemberCounts, entry.id)
    if not ok or not Readable(counts) then return nil end
    local open = {}
    for _, role in ipairs({ "TANK", "HEALER", "DAMAGER" }) do
        local left = Safe(counts[role .. "_REMAINING"])
        if type(left) == "number" and left > 0 then open[#open + 1] = role == "DAMAGER" and "damage" or role:lower() end
    end
    return open
end

-- The category the game's current results are for (their first's), or nil when there are none.
function Finder.ResultsCategory()
    local ok, _, results = pcall(C_LFGList.GetSearchResults)
    if not ok or not Readable(results) then return nil end
    local id = Safe(results[1])
    local fine, info = id and pcall(C_LFGList.GetSearchResultInfo, id)
    if not fine or not Readable(info) or not Readable(info.activityIDs) then return nil end
    local activity = Activity(Safe(info.activityIDs[1]) or 0)
    return activity and Safe(activity.categoryID)
end

-- The zone a listing's leader is in, as the game gives it for the leader alone (the members' it
-- leaves out), or nil.
function Finder.LeaderZone(id)
    local ok, info = pcall(C_LFGList.GetSearchResultLeaderInfo, id)
    if not ok or not Readable(info) then return nil end
    local area = Safe(info.areaName)
    if type(area) == "string" and area ~= "" then return area end
end

-- How many players its activity takes (the first one's), or nil.
function Finder.MaxPlayers(entry)
    local activity = FirstActivity(entry)
    local count = activity and Safe(activity.maxNumPlayers)
    if type(count) == "number" and count > 0 then return count end
end

-- The group type the leader picked (Enum.LFGEntryGeneralPlaystyle): its name in Blizzard's words,
-- and a key for its colour; nil when none was picked.
local PLAYSTYLES = { [1] = "learning", [2] = "relaxed", [3] = "competitive", [4] = "expert" }
local PLAYSTYLE_NAMES = { learning = "Learning", relaxed = "Relaxed", competitive = "Competitive", expert = "Expert" }

function Finder.Playstyle(entry)
    local key = PLAYSTYLES[entry.generalPlaystyle or 0]
    if not key then return nil end
    local name
    if GetGeneralPlaystyleString then
        local ok, text = pcall(GetGeneralPlaystyleString, entry.generalPlaystyle)
        if ok and type(text) == "string" and not issecret(text) and text ~= "" then name = text end
    end
    return name or PLAYSTYLE_NAMES[key], key
end

-- The category a group's listed in (its first activity's), or nil.
function Finder.CategoryOf(entry)
    local activity = FirstActivity(entry)
    return activity and Safe(activity.categoryID)
end

local function CategoryName(id)
    local ok, info = pcall(C_LFGList.GetLfgCategoryInfo, id)
    return ok and Readable(info) and Safe(info.name) or ("Category " .. id)
end

-- The categories to search, the one Blizzard's group finder has picked first: { { id, name } }.
function Finder.Categories()
    local categories = {}
    local ok, available = pcall(C_LFGList.GetAvailableCategories)
    if not ok or not Readable(available) then return categories end
    local picked
    pcall(function() picked = LFGBrowseFrame.CategoryDropdown:GetValue() end)
    for _, id in ipairs(available) do
        local fine, activities = pcall(C_LFGList.GetAvailableActivities, id)
        if fine and Readable(activities) and #activities > 0 then
            local category = { id = id, name = CategoryName(id) }
            if id == picked then table.insert(categories, 1, category) else categories[#categories + 1] = category end
        end
    end
    return categories
end

-- Searches a whole category (every activity in it, whatever your level). Only from a click: the
-- game restricts C_LFGList.Search, so the panel's button runs it.
function Finder.Search(categoryID)
    local ok, activities = pcall(C_LFGList.GetAvailableActivities, categoryID)
    if not ok or not Readable(activities) then return false end
    return (pcall(C_LFGList.Search, categoryID, 0, 0, nil, false, nil, activities))
end
