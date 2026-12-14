local _, ns = ...

-- What players said lately in chat channels (LookingForGroup, General, Trade, World...), which reach every layer:
-- an inviter whose listing the group finder can't show (it lists your own layer's groups only), or who never
-- listed one, has often said there what the group's for. Each player's last line, for up to a quarter of an
-- hour. Heard only while you're not in a group (the game won't let anyone invite you then), and forgotten on
-- joining one. Two sets of flat tables by name key take turns (no table made per line, no clean-up loop): the
-- newer one fills, and every half of that quarter hour, or once it holds MAX / 2 players, it becomes the older and
-- the old older is emptied, so at most MAX players are kept. While chat is restricted the game hides the lines,
-- and those are left out.

local Ads = {}
ns.Ads = Ads

local issecret = FrogLib.issecret
local KEEP = 15 * 60 -- the longest a line is kept (seconds)
local MAX = 400 -- the most players kept

local function Set()
    return { text = {}, channel = {}, name = {}, at = {}, count = 0, started = GetTime() }
end
local newer, older = Set(), Set()

local function Turn(now)
    newer, older = older, newer
    wipe(newer.text)
    wipe(newer.channel)
    wipe(newer.name)
    wipe(newer.at)
    newer.count, newer.started = 0, now
end

-- The channel as it reads without its number and zone ("2. Trade - City" is "Trade").
local function ChannelName(channelName, baseName)
    local name = type(baseName) == "string" and baseName ~= "" and baseName or channelName
    if type(name) ~= "string" then return "Channel" end
    return (name:gsub("^%d+%.%s*", ""):gsub("%s+%-%s.*$", ""))
end

-- CHAT_MSG_CHANNEL: its text, sender, channel name and base name kept; the inviter's line shown if the panel's up.
local function Heard(text, sender, channelName, baseName)
    if type(text) ~= "string" or issecret(text) or text == "" then return end
    local key = ns.Finder.Key(sender)
    if not key then return end
    local now = GetTime()
    if newer.at[key] == nil then newer.count = newer.count + 1 end
    newer.text[key], newer.channel[key], newer.name[key], newer.at[key] = text, ChannelName(channelName, baseName),
        sender, now
    if now - newer.started > KEEP / 2 or newer.count >= MAX / 2 then Turn(now) end
    ns.ChatLine(sender)
end

local function Lookup(set, key, name)
    local at = set.at[key]
    local ago = at and GetTime() - at
    if ago and ago <= KEEP and ns.Finder.Same(set.name[key], name) then return set.text[key], set.channel[key], ago end
end

-- What `name` said last in a channel, if in the last quarter of an hour (a namesake's line passed over): text,
-- channel, seconds ago; or nil.
function Ads.Last(name)
    local key = ns.Finder.Key(name)
    if not key then return nil end
    local text, channel, ago = Lookup(newer, key, name)
    if text then return text, channel, ago end
    return Lookup(older, key, name)
end

-- Listening only while not in a group; joining one lets go of every line (new sets, the old ones freed).
local events = CreateFrame("Frame")
local function Listen()
    if IsInGroup() then
        events:UnregisterEvent("CHAT_MSG_CHANNEL")
        newer, older = Set(), Set()
    else
        events:RegisterEvent("CHAT_MSG_CHANNEL")
    end
end
events:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_CHANNEL" then
        local text, sender, _, channelName, _, _, _, _, baseName = ...
        Heard(text, sender, channelName, baseName)
    else
        Listen()
    end
end)

-- From login (Core's ns.Start) until switched off.
function Ads.Start()
    pcall(events.RegisterEvent, events, "GROUP_JOINED")
    pcall(events.RegisterEvent, events, "GROUP_LEFT")
    Listen()
end

function Ads.Stop()
    events:UnregisterAllEvents()
    newer, older = Set(), Set()
end
