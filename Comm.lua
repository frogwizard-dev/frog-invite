local _, ns = ...

-- Asking the inviter's own FrogInvite for their group's listing, for when the group finder can't show it (it
-- lists groups on your own layer only): a hidden addon whisper, which reaches any layer. Their FrogInvite answers
-- from their group's own listing (C_LFGList.GetActiveEntryInfo) and party; a player without FrogInvite never
-- sees the question. Everything in an answer is checked and shown as plain text (its | escaped, no control
-- characters), so another client can't put links, pictures, colours or line breaks on the panel, and what one
-- player's client sends is kept for that player only (Finder.Add).
--
-- The messages, fields between tabs; an answer is one to three messages, its header last (the game lets a
-- client send only a few addon messages at once):
--   ?1                         the question (version 1)
--   N                          the answer when not listed
--   C comment part             none to two, before the header (none when the game keeps the comment from addons)
--   L 1 activities playstyle newPlayers autoAccept members leader zone member...
--                              the header, ending the answer: the zone only from the group's leader, then as many
--                              members as fit ("name,class,level,role,leader", the leader first, five at most)

local Comm = {}
ns.Comm = Comm

local issecret, Safe = FrogLib.issecret, FrogLib.Safe
local Finder = ns.Finder
local PREFIX = "FrogInvite"
local WAIT = 15 -- seconds an answer is waited for
local UNLISTED_KEEP = 5 * 60 -- seconds a "not listed" answer is remembered (their FrogInvite won't answer again soon)
local MAX_MEMBERS = 5 -- members sent: a party, or a raid's leader and four more
local MESSAGE = 250 -- bytes a message may hold (the game's limit is 255)
local ANSWER_GAP, ANSWER_BURST, ANSWER_WINDOW = 10, 2, 20 -- one answer a player in 10 s, two in all in 20 s
local CONTROL = "[%z\1-\31\127]" -- control characters, spelt out (%c follows the C locale)

-- Registered (or already, by an earlier load): older clients answer true, newer ones 0 (Success) or 1 (DuplicatePrefix).
local registered = false
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    local ok, result = pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    registered = ok and (result == nil or result == true or result == 0 or result == 1)
end

local asked = {} -- [name key] = { name (as asked), at, comment = { parts } }, while an answer's awaited
local unlistedAt, unlistedName = {}, {} -- [name key] = when they said they aren't listed, and their name
local answered = {} -- [name key] = when we answered them

local function Send(text, target)
    if not (registered and C_ChatInfo.SendAddonMessage) then return false end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, "WHISPER", target)
    return ok and (result == nil or result == true or result == 0)
end

-- Text on one line (control characters made spaces), at most `most` bytes, never cut inside a letter.
local function Clean(text, most)
    text = text:gsub(CONTROL, " ")
    if #text <= most then return text end
    local cut = most
    while cut > 0 and text:byte(cut + 1) >= 0x80 and text:byte(cut + 1) < 0xC0 do cut = cut - 1 end
    return text:sub(1, cut)
end

-- Text from another client, shown as written: on one line, its | escaped (no links, pictures or colours).
local function Plain(value, most)
    if type(value) ~= "string" or value == "" then return nil end
    return (Clean(value, most):gsub("|", "||"))
end

-- A character name: letters of any alphabet (bytes past 127 are UTF-8 letters), and a Forever surname after one
-- space. Spelt out byte by byte, as %a follows the C locale.
local function IsName(name)
    return type(name) == "string" and #name <= 48 and (name:find("^[A-Za-z\128-\255]+$")
        or name:find("^[A-Za-z\128-\255]+ [A-Za-z\128-\255]+$")) ~= nil
end

local function Split(text, separator)
    local fields = {}
    for field in (text .. separator):gmatch("(.-)" .. separator) do fields[#fields + 1] = field end
    return fields
end

local function Number(value, low, high)
    local number = tonumber(value)
    if number and number >= low and number <= high and number % 1 == 0 then return number end
end

-- Whether a name is yours (a namesake with another surname isn't).
local function IsMe(name)
    local first, surname = UnitName("player")
    first, surname = Safe(first), Safe(surname)
    if type(first) ~= "string" then return false end
    return Finder.Same(name, type(surname) == "string" and surname ~= "" and (first .. " " .. surname) or first)
end

------------------------------------------------------------------------------
-- Asking
------------------------------------------------------------------------------

-- Asks `name`'s FrogInvite for their listing (not again while an answer's awaited). True when the question went.
function Comm.Ask(name)
    local key, target = Finder.Key(name), Finder.Target(name)
    if not (key and target) then return false end
    local now = GetTime()
    for other, ask in pairs(asked) do
        if now - ask.at >= WAIT then asked[other] = nil end
    end
    for other, at in pairs(unlistedAt) do
        if now - at >= UNLISTED_KEEP then unlistedAt[other], unlistedName[other] = nil, nil end
    end
    local ask = asked[key]
    if ask and Finder.Same(ask.name, name) then return true end
    if not Send("?1", target) then return false end
    asked[key] = { name = name, at = now, comment = {} }
    return true
end

-- Whether `name`'s FrogInvite said in the last few minutes that they aren't listed.
function Comm.Unlisted(name)
    local key = Finder.Key(name)
    local at = key and unlistedAt[key]
    return at ~= nil and GetTime() - at < UNLISTED_KEEP and Finder.Same(unlistedName[key], name)
end

local ROLES = { TANK = true, HEALER = true, DAMAGER = true }

local function ReadMember(field)
    local name, class, level, role, leader = field:match("^([^,]+),([A-Z]+),(%d+),([A-Z]+),([01])$")
    if not IsName(name) or #class > 16 then return nil end
    return { name = name, class = class, level = Number(level, 1, 100), role = ROLES[role] and role or nil,
        leader = leader == "1" }
end

-- The header (and the comment parts before it) as a group finder entry in Finder's shape, its source "addon".
local function ReadAnswer(fields, ask, sender)
    if fields[2] ~= "1" then return nil end -- another version of the answer
    local activities, members = {}, {}
    for id in (fields[3] or ""):gmatch("%d+") do
        id = Number(id, 1, 1e7)
        if id and #activities < 10 then activities[#activities + 1] = id end
    end
    for i = 10, #fields do
        local member = #members < MAX_MEMBERS and ReadMember(fields[i])
        if member then members[#members + 1] = member end
    end
    -- The zone is the leader's, and only the leader sends one: on their row.
    local zone = Plain(fields[9], 64)
    for _, member in ipairs(members) do
        if member.leader and Finder.Same(member.name, sender) then member.area = zone end
    end
    return {
        source = "addon", leader = IsName(fields[8]) and fields[8] or nil,
        comment = Plain(table.concat(ask.comment), 512), friends = 0, guildMates = 0,
        numMembers = math.max(Number(fields[7], 1, 40) or 1, #members), delisted = false,
        autoAccept = fields[6] == "1", generalPlaystyle = Number(fields[4], 0, 9), newPlayerFriendly = fields[5] == "1",
        activities = activities, members = members, seenAt = GetTime(),
    }
end

-- A piece of an answer to our question.
local function Answered(key, ask, sender, text)
    local kind = text:sub(1, 1)
    if kind == "N" then
        asked[key] = nil
        unlistedAt[key], unlistedName[key] = GetTime(), ask.name
        Finder.Drop(ask.name, "addon")
        ns.Answered(ask.name, false)
    elseif kind == "C" then
        -- A comment the game keeps from addons comes as a protected |K token, meaningless elsewhere: left out.
        local part = text:sub(3, 2 + MESSAGE)
        if #ask.comment < 2 and not part:find("|K", 1, true) then ask.comment[#ask.comment + 1] = part end
    elseif kind == "L" then
        asked[key] = nil
        local entry = ReadAnswer(Split(text, "\t"), ask, sender)
        if not entry then return end
        unlistedAt[key], unlistedName[key] = nil, nil
        Finder.Add(entry, ask.name)
        ns.Answered(ask.name, entry)
    end
end

------------------------------------------------------------------------------
-- Answering
------------------------------------------------------------------------------

-- Not too often: one answer a player in ANSWER_GAP seconds, ANSWER_BURST in all in ANSWER_WINDOW (an answer is up
-- to three messages, and the game lets only a few go at once).
local function MayAnswer(key, now)
    if answered[key] and now - answered[key] < ANSWER_GAP then return false end
    local recent = 0
    for other, at in pairs(answered) do
        if now - at >= ANSWER_WINDOW then answered[other] = nil else recent = recent + 1 end
    end
    if recent >= ANSWER_BURST then return false end
    answered[key] = now
    return true
end

local function GroupUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
    end
    return units
end

local function IsLeader(unit)
    return Safe(UnitIsGroupLeader(unit)) == true or not IsInGroup() -- on your own, you lead your listing
end

-- A member as "name,class,level,role,leader", or nil when the game won't say. The name has its Forever surname.
local function MemberField(unit)
    local name, surname = UnitName(unit)
    name, surname = Safe(name), Safe(surname)
    if type(surname) == "string" and surname ~= "" and type(name) == "string"
        and RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
        name = name .. " " .. surname
    end
    local _, class = UnitClass(unit)
    class = Safe(class)
    if not IsName(name) or type(class) ~= "string" or not class:find("^[A-Z]+$") then return nil end
    local level = Safe(UnitLevel(unit))
    local role = UnitGroupRolesAssigned and Safe(UnitGroupRolesAssigned(unit))
    return ("%s,%s,%d,%s,%s"):format(name, class, type(level) == "number" and level > 0 and level or 0,
        ROLES[role] and role or "NONE", IsLeader(unit) and "1" or "0")
end

local function Readable(value)
    if type(value) ~= "table" or issecret(value) then return false end
    return not canaccesstable or canaccesstable(value) == true
end

-- Our group's listing, in messages. Nil when it can't be read (hidden while chat is restricted): no answer then.
local function Listing()
    if not (C_LFGList.HasActiveEntryInfo and Safe(C_LFGList.HasActiveEntryInfo())) then return { "N" } end
    local ok, info = pcall(C_LFGList.GetActiveEntryInfo)
    if not ok or not Readable(info) then return nil end
    local ids = {}
    if Readable(info.activityIDs) then
        for _, id in ipairs(info.activityIDs) do
            id = Safe(id)
            if type(id) == "number" and #ids < 10 then ids[#ids + 1] = tostring(id) end
        end
    end
    -- The leader and up to four more.
    local leaderField, fields = nil, {}
    for _, unit in ipairs(GroupUnits()) do
        if not leaderField and IsLeader(unit) then
            leaderField = MemberField(unit)
        elseif #fields < MAX_MEMBERS - 1 then
            fields[#fields + 1] = MemberField(unit)
        end
    end
    if leaderField then table.insert(fields, 1, leaderField) end
    local messages = {}
    -- The comment: one the game keeps from addons is a protected |K token, so it's left out.
    local comment = Safe(info.comment)
    local rest = type(comment) == "string" and not comment:find("|K", 1, true) and comment:gsub(CONTROL, " ") or ""
    for _ = 1, 2 do
        if rest == "" then break end
        local part = Clean(rest, MESSAGE - 10)
        if part == "" then break end
        messages[#messages + 1] = "C\t" .. part
        rest = rest:sub(#part + 1)
    end
    -- The zone only from the leader, as the group finder shows it.
    local zone = IsLeader("player") and GetRealZoneText and Safe(GetRealZoneText())
    local playstyle = Safe(info.generalPlaystyle)
    local header = table.concat({ "L", "1", table.concat(ids, ","),
        type(playstyle) == "number" and tostring(playstyle) or "0", Safe(info.newPlayerFriendly) and "1" or "0",
        Safe(info.autoAccept) and "1" or "0", tostring(math.max(GetNumGroupMembers(), 1)),
        leaderField and leaderField:match("^[^,]+") or "", type(zone) == "string" and Clean(zone, 64) or "" }, "\t")
    for _, field in ipairs(fields) do
        if #header + 1 + #field > MESSAGE then break end
        header = header .. "\t" .. field
    end
    messages[#messages + 1] = header
    return messages
end

local function Ignored(sender)
    if not (C_FriendList and C_FriendList.IsIgnored) then return false end
    local ok, ignored = pcall(C_FriendList.IsIgnored, sender)
    return ok and Safe(ignored) == true
end

local function Answer(key, sender)
    if Ignored(sender) or not MayAnswer(key, GetTime()) then return end
    local messages = Listing()
    if not messages then return end
    for _, message in ipairs(messages) do
        if not Send(message, sender) then return end
    end
end

------------------------------------------------------------------------------

-- CHAT_MSG_ADDON: a question to answer, or a piece of an answer we asked for.
function Comm.Received(prefix, text, channel, sender)
    if prefix ~= PREFIX or channel ~= "WHISPER" then return end
    if type(text) ~= "string" or issecret(text) or type(sender) ~= "string" or issecret(sender) then return end
    local key = Finder.Key(sender)
    if not key or IsMe(sender) then return end
    if text == "?1" then return Answer(key, sender) end
    local ask = asked[key]
    if ask and GetTime() - ask.at < WAIT and Finder.Same(sender, ask.name) then Answered(key, ask, sender, text) end
end
