local _, ns = ...

-- The leader's zone on each listing in the group finder's browse list, after what it's listed for
-- ("Hall of Thanes   Arathi Highlands"). The game gives the zone for the leader only. The rows are
-- Blizzard's (Blizzard_GroupFinder_VanillaStyle, load on demand): a hook after each row's update
-- and a font string of our own on it, kept in our tables, never as a key on their frame.

local Browse = {}
ns.Browse = Browse

local rows = setmetatable({}, { __mode = "k" }) -- [row] = true, every row the hook has seen
local zones = setmetatable({}, { __mode = "k" }) -- [row] = our font string
local GAP, ROOM = 10, 30 -- space after the activity and before what's right of it; less room than ROOM: no zone

-- The left edge of whatever shows in the row's right-hand part ("Roles:" and role icons, a comment,
-- group members' icons), or nil when nothing does.
local function Leftmost(frame)
    local left
    for _, region in ipairs({ frame:GetRegions() }) do
        local x = region:IsShown() and region:GetLeft()
        if x and region:GetWidth() > 0 and (not left or x < left) then left = x end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        local x = child:IsShown() and Leftmost(child)
        if x and (not left or x < left) then left = x end
    end
    return left
end

-- Sized from where things are, so it needs the row laid out: false when it isn't yet.
local function Update(row)
    local zone = zones[row]
    local area = ns.on and ns.db.zones and row.resultID and ns.Finder.LeaderZone(row.resultID)
    if not area then
        if zone then zone:Hide() end
        return true
    end
    local from = row.ActivityName:GetRight()
    local to = Leftmost(row.DataDisplay) or row.DataDisplay:GetRight()
    if not (from and to) then
        if zone then zone:Hide() end
        return false
    end
    local room = to - from - 2 * GAP
    if room < ROOM then
        if zone then zone:Hide() end
        return true
    end
    if not zone then
        zone = row:CreateFontString(nil, "ARTWORK", "GameFontDisableLeft")
        zone:SetWordWrap(false)
        zones[row] = zone
    end
    zone:ClearAllPoints()
    zone:SetPoint("LEFT", row.ActivityName, "RIGHT", GAP, 0)
    zone:SetText(area)
    zone:SetWidth(0) -- unbounded, to measure the whole name; then no wider than the room
    zone:SetWidth(math.min(room, zone:GetStringWidth()))
    zone:Show()
    return true
end

-- A row not laid out yet (filled as it's taken from the pool) gets one more try next frame.
local function Refresh(row)
    local ok, done = pcall(Update, row)
    if ok and not done then
        C_Timer.After(0, function() pcall(Update, row) end)
    end
end

local hooked
local function Hook()
    if hooked or type(LFGBrowseSearchEntry_Update) ~= "function" then return end
    hooked = true
    hooksecurefunc("LFGBrowseSearchEntry_Update", function(row)
        if row and row.ActivityName and row.DataDisplay then
            rows[row] = true
            Refresh(row)
        end
    end)
end

-- At login if the group finder's already loaded, else once it is.
function Browse.AddonLoaded(name)
    if name == "Blizzard_GroupFinder_VanillaStyle" then Hook() end
end

function Browse.Start()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    if loaded and loaded("Blizzard_GroupFinder_VanillaStyle") then Hook() end
    Browse.Toggled() -- (started again in the same session: the rows drawn while it was off)
end

-- The setting turned off or on, or the whole of it (ns.on; the hook stays, drawing nothing): the rows already drawn
-- follow now.
function Browse.Toggled()
    for row in pairs(rows) do
        if row:IsShown() then Refresh(row) elseif zones[row] then zones[row]:Hide() end
    end
end
