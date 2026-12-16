-------------------------------------------------------------------------------
-- Tile - Minimap button (LibFlatyUI's, on LibDBIcon): click opens the
-- options, drag moves it around the minimap (saved for the whole account)
-------------------------------------------------------------------------------

local ADDON, ns = ...
local L = ns.L

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    ns.minimapButton = ns.UI.MinimapButton({
        name = ADDON, version = ns.version,
        icon = "Interface\\AddOns\\Tile\\Media\\IconRound",
        db = ns.db.minimap,
        onClick = ns.ToggleOptions,
        info = function() return { { L["Active profile"], ns.activeName } } end,
    })
end)
