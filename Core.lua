local _, ns = ...

-- FrogInvite: when someone invites you to a group, a panel under the invite shows their group
-- finder listing (what it's for, its comment, who's in it), matched against every member of every
-- group in your results and those seen in the last half hour. A search only lists your own layer's
-- groups, so a listing not there is looked for through Quick Join (friends' and guild members'
-- groups) and by asking the inviter's own FrogInvite (Comm.lua). Still not found: a button searches
-- the finder a category a click (not for an inviter on another layer, whom no search can find), a
-- Who button asks /who for their level, guild and zone, and their last chat channel line shows.
--
-- These files are shared with Kit's invite part (_tools/build_kit.py builds it from them). The host (FrogInvite's
-- Load.lua, Kit's Invite\Part.lua) gives ns.db (the settings, ns.defaults' shape) and calls ns.Start at login,
-- ns.Stop to switch it all off, ns.Changed(key) after a setting changes and ns.Test for its test command.

local Finder, Who, Panel, Ads, Comm = ns.Finder, ns.Who, ns.Panel, ns.Ads, ns.Comm

-- The invite being looked into: { inviter, guid, crossShard (they're on another layer), categories =
-- { { id, name } }, next (index into them), searching (a category name, while its search runs), failed,
-- noListing (their FrogInvite says they aren't listed), live (the game holds their listing now),
-- who = { info, asking, none } }, or nil.
local state
local events = CreateFrame("Frame")
local ANSWER_FRESH = 120 -- seconds an answer from their FrogInvite counts as what they're in now

local function NextCategory()
    -- A group seen before: its own category first.
    if state.entry and not state.ownTried then
        local id = Finder.CategoryOf(state.entry)
        for _, category in ipairs(state.categories) do
            if category.id == id then return category, true end
        end
    end
    return state.categories[state.next]
end

local function Refresh()
    if not state then return end
    local entry, live = Finder.Find(state.inviter)
    state.entry, state.live = entry, live
    local source = entry and entry.source
    local view = { invite = state, inviter = state.inviter, entry = entry, live = live, test = state.test,
        relation = state.relation }
    if not entry then
        -- Not in the group finder: who they are, what they said last in a chat channel, and the button that asks /who.
        local who = state.who
        view.who = who.info
        view.adText, view.adChannel, view.adAgo = Ads.Last(state.inviter)
        if who.asking then
            view.whoButton, view.whoBusy = "Asking /who...", true
        elseif who.none then
            view.whoNote = "Not found by /who: offline, or asked too soon after another /who."
            view.whoButton = "Ask /who again"
        elseif not (who.info and who.info.level) then
            view.whoButton = "Who is " .. state.inviter .. "?"
        end
    end
    -- From their FrogInvite lately, or from Quick Join while the game still has it: what they're in now.
    local fromAddon = source == "addon" and GetTime() - entry.seenAt < ANSWER_FRESH
    local fromQuickJoin = source == "quickjoin" and live
    -- No search can help: the listing came from their FrogInvite or Quick Join, or (not in your results) they're on
    -- another layer (a search lists your own layer's groups only) or their FrogInvite says they aren't listed.
    local noSearch = fromAddon or fromQuickJoin or (not live and (state.crossShard or state.noListing))
    local category, own = NextCategory()
    if state.searching then
        view.status = "Searching " .. state.searching .. "..."
        view.busy = true
    elseif fromAddon then
        view.status = state.crossShard
            and "Sent by their own FrogInvite: they're on another layer, which your group finder can't see."
            or "Sent by their own FrogInvite."
    elseif fromQuickJoin then
        view.status = "From Quick Join, where the game shares your friends' and guild members' groups on any layer."
    elseif entry and live and state.searched then
        view.status = "From your group finder results (your Looking For Group window now shows " .. state.searched .. ")."
    elseif entry and live then
        view.status = "From your group finder results."
    elseif state.noListing then
        view.status = entry and "Seen earlier, but their FrogInvite says their group isn't listed now."
            or "Their FrogInvite says their group isn't listed in the group finder."
    elseif state.failed and not noSearch then
        view.status = "The search didn't go through (searching too often?). Try again in a moment."
    elseif entry then
        view.status = state.crossShard
            and "Seen earlier. They're on another layer now, which your group finder can't see, so it may have changed."
            or "Seen earlier, no longer in your results: it may have changed."
    elseif state.crossShard then
        view.status = "They're on another layer, and the group finder only lists your own layer's groups."
    elseif #state.categories == 0 then
        view.status = "The group finder isn't available."
    elseif not category then
        view.status = "Not listed in any group finder category."
    elseif state.next > 1 then
        view.status = "Not found yet."
    else
        view.status = "Not in your group finder results."
    end
    if noSearch then
        view.button = nil
    elseif category then
        view.button = (entry and own) and ("Refresh (" .. category.name .. ")") or ("Search " .. category.name
            .. (#state.categories > 1 and (" (%d/%d)"):format(state.next, #state.categories) or ""))
    elseif #state.categories > 0 then
        view.button = "Search again from the start"
    end
    Panel:Show(view)
end

-- The panel's button (a click: the only way a search may start).
function ns.SearchNext()
    if not state or state.searching then return end
    local category, own = NextCategory()
    if not category then
        state.next = 1 -- every category tried: round again
        state.ownTried = nil
        category, own = NextCategory()
        if not category then return end
    end
    state.failed = nil
    if Finder.Search(category.id) then
        state.searching = category.name
        state.pending = { own = own, categoryID = category.id, name = category.name }
        -- No answer at all: the button back after a while.
        local mine = state.pending
        C_Timer.After(10, function()
            if state and state.pending == mine then
                state.searching, state.pending, state.failed = nil, nil, true
                Refresh()
            end
        end)
    else
        state.failed = true
    end
    Refresh()
end

-- The Who button (a click: the only way a /who may go out).
function ns.AskWho()
    if not state or state.who.asking then return end
    local who = state.who
    who.none = nil
    if not Who.Send(state.inviter) then
        Who.Done() -- the answers go back to chat
        who.none = true
        Refresh()
        return
    end
    local mine = {}
    who.asking = mine
    C_Timer.After(Who.WAIT, function()
        if state and state.who == who and who.asking == mine then
            who.asking, who.none = nil, true
            Who.Done()
            Refresh()
        end
    end)
    Refresh()
end

-- The who list changed: the answer, if it's there. Not in this list: someone else's /who, perhaps; ours may yet
-- come, and the timeout says "not found".
local function WhoAnswered()
    local who = state and state.who
    if not (who and who.asking) then return end
    local answer = Who.Find(state.inviter)
    if not answer then return end
    Who.Done()
    -- Keep what the invite already said where the /who leaves it out.
    local info = who.info or {}
    for key, value in pairs(answer) do
        if value ~= nil and value ~= "" then info[key] = value end
    end
    who.info, who.asking, who.none = info, nil, nil
    Refresh()
end

-- The inviter's FrogInvite answered (Comm.lua): their listing, or false when they aren't listed.
function ns.Answered(name, entry)
    if not (state and Finder.Same(name, state.inviter)) then return end
    state.noListing = entry == false
    Refresh()
end

-- Someone said something in a chat channel (Ads.lua): the inviter's line shown if the panel waits on them.
function ns.ChatLine(sender)
    if state and not state.entry and Finder.Same(sender, state.inviter) then Refresh() end
end

-- The panel's gone, or another invite takes its place.
function ns.Closed()
    if state and state.who and state.who.asking then Who.Done() end
    state = nil
    events:UnregisterEvent("SOCIAL_QUEUE_UPDATE")
end

local function Start(inviter, test, guid, crossShard)
    if not ns.on then return end -- (switched off in the moment before an invite's panel comes up)
    if type(inviter) ~= "string" or FrogLib.issecret(inviter) or inviter == "" then return end
    ns.Closed()
    -- Race and class from the invite; level and zone too for a friend or guild member (then no /who is needed).
    state = { inviter = inviter, guid = guid, crossShard = crossShard, categories = Finder.Categories(), next = 1,
        test = test, noListing = Comm.Unlisted(inviter), who = { info = Who.FromKnown(inviter, Who.FromGUID(guid)) },
        relation = Finder.Relation(inviter, guid) }
    Finder.Snapshot()
    local _, live = Finder.Find(inviter)
    -- Not in your results: Quick Join has friends' and guild members' groups on any layer (and tells when one
    -- changes); failing that, their own FrogInvite is asked (the answer comes as ns.Answered), but not for a test.
    if not live then
        if guid then events:RegisterEvent("SOCIAL_QUEUE_UPDATE") end
        if not Finder.FromQuickJoin(guid, inviter) and not test then Comm.Ask(inviter) end
    end
    Refresh()
end

-- From an invite, the inviter's GUID, picked out by its look (a Forever update put a new field in front of it, so
-- its place depends on the game's version; hidden values are passed over), and whether they're on another layer:
-- that new field, isCrossShard, read only where that update put it (sixth, with the GUID eighth).
local function InviteDetails(...)
    for i = 2, select("#", ...) do
        local value = select(i, ...)
        if type(value) == "string" and not FrogLib.issecret(value) and value:find("^Player%-") then
            return value, i == 8 and FrogLib.Safe((select(6, ...))) == true
        end
    end
end

ns.defaults = {
    scale = 1.15, -- the panel's size
    zones = true, -- the leader's zone on each group finder listing (Browse.lua)
}

local EVENTS = { "ADDON_LOADED", "PARTY_INVITE_REQUEST", "PARTY_INVITE_CANCEL", "LFG_LIST_SEARCH_RESULTS_RECEIVED",
    "LFG_LIST_SEARCH_RESULT_UPDATED", "LFG_LIST_SEARCH_FAILED", "GROUP_JOINED", "WHO_LIST_UPDATE", "CHAT_MSG_ADDON" }

events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        ns.Browse.AddonLoaded(...)
    elseif event == "PARTY_INVITE_REQUEST" then
        -- Once the game's own popup is up (the one with role buttons takes a moment), so the
        -- panel can sit under it.
        local inviter, guid, crossShard = (...), InviteDetails(...)
        C_Timer.After(0.15, function() Start(inviter, nil, guid, crossShard) end)
    elseif event == "PARTY_INVITE_CANCEL" or event == "GROUP_JOINED" then
        if Panel:IsShown() then Panel:Hide() end
    elseif event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then
        Finder.Snapshot()
        if state then
            local pending = state.pending
            if pending and state.searching then
                -- Results for another category are someone else's search (the group finder's own Refresh): ours is
                -- still to come.
                local category = Finder.ResultsCategory()
                if category and category ~= pending.categoryID then return Refresh() end
                -- Ours: if they still aren't in, the next click tries the next category.
                if pending.own then
                    state.ownTried = true
                else
                    state.next = state.next + 1
                end
                state.searched = pending.name
            end
            state.searching, state.pending = nil, nil
            Refresh()
        end
    elseif event == "LFG_LIST_SEARCH_RESULT_UPDATED" then
        -- The finder sends these all the time while it's open: read only for an invite (which takes a fresh snapshot
        -- as it starts, so nothing missed in between is lost).
        if not state then return end
        local resultID = ...
        Finder.Updated(resultID)
        -- News for the panel: the inviter's own listing changing, or an update that makes a not-yet-found inviter findable.
        if state and not state.searching and ((state.entry and state.entry.id and FrogLib.Safe(resultID) == state.entry.id)
            or (not state.entry and Finder.Find(state.inviter))) then Refresh() end
    elseif event == "CHAT_MSG_ADDON" then
        Comm.Received(...)
    elseif event == "SOCIAL_QUEUE_UPDATE" then
        if state and state.guid and not state.live and Finder.FromQuickJoin(state.guid, state.inviter) then Refresh() end
    elseif event == "WHO_LIST_UPDATE" then
        WhoAnswered()
    elseif event == "LFG_LIST_SEARCH_FAILED" then
        if state and state.searching then
            state.searching, state.pending, state.failed = nil, nil, true
            Refresh()
        end
    end
end)

-- At login, once the host's settings are in place: everything listens.
function ns.Start()
    ns.on = true
    for _, event in ipairs(EVENTS) do pcall(events.RegisterEvent, events, event) end
    ns.Browse.Start()
    Ads.Start()
end

-- Switched off (Kit's part): no events, no panel, no zones on the group finder's rows, no chat lines kept.
function ns.Stop()
    ns.on = false
    events:UnregisterAllEvents()
    if Panel:IsShown() then Panel:Hide() else ns.Closed() end
    ns.Browse.Toggled()
    Ads.Stop()
    Finder.Forget()
end

-- A setting changed (scale, zones): the panel and the group finder's rows follow.
function ns.Changed(key)
    if key == "zones" then ns.Browse.Toggled() elseif state then Refresh() end
end

-- A test: the panel as if `input` ("Name", or "Name layer" as if they were on another layer) had invited you. No
-- invite popup to sit under, and their FrogInvite isn't asked.
function ns.Test(input)
    local name = input:match("^(.-)%s+[Ll][Aa][Yy][Ee][Rr]$")
    Start(name or input, true, nil, name ~= nil)
end
