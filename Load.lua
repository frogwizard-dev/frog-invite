local ADDON, ns = ...

-- FrogInvite's own loading and slash command. Every other file is shared with Kit's invite part, which has its own
-- Part.lua in this one's place (Core.lua lists what a host gives).

ns.Print = FrogLib.Util.Printer("FrogInvite", "7fd07f")

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" then
        if name ~= ADDON then return end
        FrogInviteDB = FrogInviteDB or {}
        FrogLib.Util.CopyDefaults(ns.defaults, FrogInviteDB)
        ns.db = FrogInviteDB
    else
        self:UnregisterAllEvents()
        ns.Start()
    end
end)

SLASH_FROGINVITE1 = "/finvite"
SLASH_FROGINVITE2 = "/froginvite"
SlashCmdList.FROGINVITE = function(input)
    input = strtrim(input or "")
    local scale = input:match("^scale%s*([%d%.]*)$")
    if scale then
        scale = tonumber(scale)
        if scale and scale >= 0.5 and scale <= 2 then
            ns.db.scale = scale
            ns.Changed("scale")
        end
        ns.Print(("Panel scale: %.2f (/finvite scale 0.5 to 2)."):format(ns.db.scale))
        return
    end
    if input == "zones" then
        ns.db.zones = not ns.db.zones
        ns.Changed("zones")
        ns.Print("Leader's zone in the group finder: " .. (ns.db.zones and "on." or "off."))
        return
    end
    if input == "" then
        ns.Print("/finvite <name>: shows the panel as if <name> had invited you (matched against your group finder results).")
        ns.Print("/finvite <name> layer: the same, as if they were on another layer.")
        ns.Print("/finvite scale <0.5 to 2>: the panel's size.")
        ns.Print("/finvite zones: the leader's zone on each group finder listing, on or off.")
        return
    end
    ns.Test(input)
end
