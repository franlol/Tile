-------------------------------------------------------------------------------
-- Tile - Core
-- Raid frames for healers built for WoW Forever (12.x engine).
-- In instances and in combat the client can return "secret values": they can
-- be passed to widgets (SetValue, SetText, SetTexture...) but cannot be
-- compared or used in math. The whole addon goes through the helpers here.
-------------------------------------------------------------------------------

local ADDON, ns = ...
local L = ns.L
-- From the TOC; "dev" when running from the repository (not packaged)
ns.version = C_AddOns.GetAddOnMetadata("Tile", "Version") or ""
if ns.version:find("^@") then ns.version = "dev" end

-------------------------------------------------------------------------------
-- Brand color: the green of the icon. Change it here and the whole addon
-- (texts, headers, underlines, checkmarks, sliders, hovers...) follows.
-------------------------------------------------------------------------------
ns.ACCENT_HEX = "45c072"
ns.ACCENT = {
    tonumber(ns.ACCENT_HEX:sub(1, 2), 16) / 255,
    tonumber(ns.ACCENT_HEX:sub(3, 4), 16) / 255,
    tonumber(ns.ACCENT_HEX:sub(5, 6), 16) / 255,
}
-- Text in the brand color (for chat and labels)
function ns.AccentText(s)
    return "|cff" .. ns.ACCENT_HEX .. s .. "|r"
end

-------------------------------------------------------------------------------
-- Secret values
-------------------------------------------------------------------------------
local issecretvalue = _G.issecretvalue or function() return false end

function ns.S(v) return issecretvalue(v) end

function ns.R(v)
    if issecretvalue(v) then return nil end
    return v
end

function ns.AnyS(...)
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

-------------------------------------------------------------------------------
-- Utilities
-------------------------------------------------------------------------------
local function CopyDefaults(src, dst)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end
ns.CopyDefaults = CopyDefaults

ns.GetSpellName = (C_Spell and C_Spell.GetSpellName) or function(id)
    return (GetSpellInfo and GetSpellInfo(id)) or nil
end

ns.GetSpellIcon = (C_Spell and C_Spell.GetSpellTexture) or function(id)
    return GetSpellTexture and GetSpellTexture(id)
end

function ns.SpellIDFromName(name)
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(name)
        if info and info.spellID then return info.spellID end
    elseif GetSpellInfo then
        local id = select(7, GetSpellInfo(name))
        if id then return id end
    end
end

-------------------------------------------------------------------------------
-- Native index name -> every spell ID (every rank)
--
-- A spell's identity is its name, as the client gives it. IDs are not written
-- by hand: the client is asked for them by walking its spells in the
-- background (a few thousand per frame), only for the names the addon uses.
-- The index is saved and rebuilt when the client version changes, so new
-- ranks, new IDs or expansions are picked up on their own.
-------------------------------------------------------------------------------
local SCAN_MAX, SCAN_STEP = 1500000, 5000
local pending = {}   -- [lowercase name] = { left = IDs still to check, ids = {} }
local scanID = 1
local scanFrame = CreateFrame("Frame")
scanFrame:Hide()

local function ClientBuild()
    local version, build = GetBuildInfo()
    return tostring(version) .. "." .. tostring(build)
end

local function Index()
    local idx = ns.db.spellIndex
    if type(idx) ~= "table" or idx.build ~= ClientBuild() then
        idx = { build = ClientBuild(), names = {} }
        ns.db.spellIndex = idx
    end
    return idx
end

scanFrame:SetScript("OnUpdate", function(self)
    local last = math.min(SCAN_MAX, scanID + SCAN_STEP - 1)
    for id = scanID, last do
        local name = ns.GetSpellName(id)
        if name then
            local p = pending[name:lower()]
            if p then p.ids[#p.ids + 1] = id end
        end
    end
    local step = last - scanID + 1
    scanID = last + 1
    if scanID > SCAN_MAX then scanID = 1 end

    local names, finished = Index().names, false
    for lower, p in pairs(pending) do
        p.left = p.left - step
        if p.left <= 0 then
            table.sort(p.ids)
            names[lower] = (#p.ids > 0) and p.ids or false   -- false: does not exist in this client
            pending[lower] = nil
            finished = true
        end
    end
    if finished and ns.OnSpellIndexUpdated then ns.OnSpellIndexUpdated() end
    if not next(pending) then self:Hide() end
end)

-- Every ID for a name (sorted list), or nil while they are still being looked up
function ns.SpellIDs(name)
    if not name or name == "" or not ns.db then return nil end
    local lower = name:lower()
    local v = Index().names[lower]
    if v == nil then
        if not pending[lower] then
            pending[lower] = { left = SCAN_MAX, ids = {} }
            scanFrame:Show()
        end
        return nil
    end
    return v or nil
end

-- One ID for a name (the spellbook one if known, otherwise the first)
function ns.ResolveName(name)
    if not name or name == "" then return nil end
    local id = ns.SpellIDFromName(name)
    if id then return id end
    local ids = ns.SpellIDs(name)
    return ids and ids[1]
end

-- Name of a spell key (number or "n:Name")
function ns.KeyName(key)
    if type(key) == "number" then return ns.GetSpellName(key) end
    if type(key) == "string" then return key:match("^n:(.+)$") or key end
end

-- Every ID of a spell key. Matching is ONLY by ID: the name is only used to
-- find, once, every ID (ranks).
-- pick: IDs chosen by hand ({ [id] = true }). If there are any, only those;
-- if there are none, every ID of the spell.
function ns.KeyIDs(key, pick)
    if type(pick) == "number" then return { pick } end
    if type(pick) == "table" and next(pick) then
        local out = {}
        for id in pairs(pick) do out[#out + 1] = id end
        table.sort(out)
        return out
    end
    local out = {}
    if type(key) == "number" then out[1] = key end
    local name = ns.KeyName(key)
    if name then
        for _, id in ipairs(ns.SpellIDs(name) or {}) do
            if id ~= key then out[#out + 1] = id end
        end
    end
    return out
end

-- Registers a key in a lookup table by ID
function ns.AddSpellKey(byID, _, key, value, rankID)
    for _, id in ipairs(ns.KeyIDs(key, rankID)) do
        if byID[id] == nil then byID[id] = value end
    end
end

-- IDs chosen by hand for a spell of an indicator ({ [id] = true }),
-- or nil when there are none (= every ID of the spell)
function ns.KeyRank(cfg, key)
    local r = cfg.ranks and cfg.ranks[key]
    if type(r) == "table" and next(r) then return r end
end

-- A spell of an indicator can be turned off without removing it
-- (ranks[key] = false): it does not count at all
function ns.SpellOff(cfg, key)
    return cfg.ranks ~= nil and cfg.ranks[key] == false
end

-- The spell keys of an indicator that are on
function ns.ActiveSpells(cfg)
    local out = {}
    for _, key in ipairs(cfg.spells or {}) do
        if not ns.SpellOff(cfg, key) then out[#out + 1] = key end
    end
    return out
end

-- It has spells, but every one is off: it watches nothing
function ns.AllSpellsOff(cfg)
    return cfg.spells ~= nil and #cfg.spells > 0 and #ns.ActiveSpells(cfg) == 0
end

-- When the index finds new IDs: the indicators are rebuilt with them
function ns.OnSpellIndexUpdated()
    if ns.ClearIconCache then ns.ClearIconCache() end
    if ns.P and ns.header and ns.ApplyProfile then ns.ApplyProfile() end
    if ns.OnSpellResolved then ns.OnSpellResolved() end
end

-- Name and icon of a spell key (number or "n:Name")
-- Icon of a key: many NPC (internal) spells have the question mark icon; the
-- first real icon is searched among every ID with the same name. Display
-- only: detection uses every ID.
local QUESTION_ICON = 134400
local iconCache = {}
local function KeyIcon(key, first)
    local c = iconCache[key]
    if c ~= nil then return c or nil end
    local icon = first and ns.GetSpellIcon(first)
    if not icon or icon == QUESTION_ICON then
        local name = ns.KeyName(key)
        local ids = name and ns.SpellIDs(name)
        if not ids and name and ns.db and Index().names[name:lower()] == nil then
            return icon -- still searching: not cached
        end
        for _, id in ipairs(ids or {}) do
            local t = ns.GetSpellIcon(id)
            if t and t ~= QUESTION_ICON then
                icon = t
                break
            end
        end
    end
    iconCache[key] = icon or false
    return icon
end
ns.QUESTION_ICON = QUESTION_ICON

function ns.SpellKeyInfo(key)
    if type(key) == "number" then
        return ns.GetSpellName(key) or ("?" .. key), KeyIcon(key, key), key
    end
    local name = type(key) == "string" and (key:match("^n:(.+)$") or key) or nil
    if not name then return "?", nil end
    local id = ns.ResolveName(name)
    return (id and ns.GetSpellName(id)) or name, KeyIcon(key, id), id
end

-- the index changed: icons are looked up again
function ns.ClearIconCache() wipe(iconCache) end

-- Turns what the user types into a spell key.
-- A name is stored as a name (any rank works); its icon and ID are looked up
-- in the background.
function ns.ParseSpellInput(txt)
    txt = (txt or ""):trim()
    if txt == "" then return nil end
    local n = tonumber(txt)
    if n then return n end
    local id = ns.SpellIDFromName(txt)
    if id then return id end
    ns.ResolveName(txt)
    return "n:" .. txt
end

-------------------------------------------------------------------------------
-- Queue for things that cannot be done in combat
-------------------------------------------------------------------------------
ns.pending = {}
ns.pendingOrder = {}
function ns.RunOOC(key, func)
    if InCombatLockdown() then
        if not ns.pending[key] then table.insert(ns.pendingOrder, key) end
        ns.pending[key] = func
    else
        func()
    end
end

-------------------------------------------------------------------------------
-- Profiles
-------------------------------------------------------------------------------
function ns.CharKey()
    return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
end

function ns.CharProfiles()
    local c = ns.db.chars[ns.charKey]
    if not c then
        c = {}
        ns.db.chars[ns.charKey] = c
    end
    for _, k in ipairs(ns.SIZE_KEYS) do
        if not c[k] then
            -- a character that never chose: Clear (the look Tile starts with), if it exists
            c[k] = ns.db.profiles.Clear and "Clear" or "Default"
        elseif c[k] ~= ns.OFF and not ns.db.profiles[c[k]] then
            c[k] = "Default"
        end
    end
    -- battlegrounds: a character that never chose starts with what its group
    -- size there uses
    c.bg = c.bg or {}
    for _, bg in ipairs(ns.BATTLEGROUNDS) do
        local v = c.bg[bg.key]
        if not v then
            c.bg[bg.key] = c[bg.size]
        elseif v ~= ns.OFF and not ns.db.profiles[v] then
            c.bg[bg.key] = "Default"
        end
    end
    return c
end

-- Battleground the player is in (ns.BATTLEGROUNDS entry), or nil
function ns.CurrentBattleground()
    local _, instanceType, _, _, _, _, _, mapID = GetInstanceInfo()
    if instanceType ~= "pvp" then return nil end
    return ns.BG_BY_MAP[mapID]
end

-- What this character uses right now: a profile name or ns.OFF. Test mode
-- simulates a group size, never a battleground.
function ns.AssignedProfile()
    local c = ns.CharProfiles()
    if not ns.testing then
        local bg = ns.CurrentBattleground()
        if bg then return c.bg[bg.key] end
    end
    return c[ns.SizeKey()]
end

-- No frames right now (in test mode: the simulated size is disabled)
function ns.FramesOff()
    return ns.AssignedProfile() == ns.OFF
end

-- Real group size (ignoring test mode)
function ns.RealSizeKey()
    if IsInRaid() then
        local n = GetNumGroupMembers()
        if n <= 10 then return "raid10" end
        if n <= 20 then return "raid20" end
        return "raid40"
    end
    return "party"
end

function ns.SizeKey()
    if ns.testing then return ns.testSize or "raid20" end
    return ns.RealSizeKey()
end

-- Profile being shown right now. In test mode it is the one being edited in
-- the options: that way every change is visible at once.
function ns.ActiveProfileName()
    if ns.testing and ns.editName and ns.db.profiles[ns.editName] then return ns.editName end
    local name = ns.AssignedProfile()
    if ns.db.profiles[name] then return name end
    -- no frames: the loaded profile stays, nothing to rebuild
    if ns.activeName and ns.db.profiles[ns.activeName] then return ns.activeName end
    return "Default"
end

-- Profile being edited in the options (the active one by default)
function ns.EditedProfileName()
    if ns.editName and ns.db.profiles[ns.editName] then return ns.editName end
    return ns.ActiveProfileName()
end
function ns.EP() return ns.db.profiles[ns.EditedProfileName()] end

-- Changes the profile being edited; it is remembered per character
function ns.SetEditName(name)
    ns.editName = name
    ns.CharProfiles().editing = name
end

function ns.ActivateProfile(force)
    local name, off = ns.ActiveProfileName(), ns.FramesOff()
    if name == ns.activeName and off == ns.framesOff and not force then return end
    ns.activeName, ns.framesOff = name, off
    ns.P = ns.db.profiles[name]
    if ns.header and ns.ApplyProfile then ns.ApplyProfile() end
    if ns.OnProfileChanged then ns.OnProfileChanged() end
end

-- After changing an option of the edited profile
function ns.ProfileChanged()
    if ns.EditedProfileName() == ns.activeName then
        ns.ApplyProfile()
    end
end

-------------------------------------------------------------------------------
-- Export / import (as Sigil): the profile as Lua text, read back without any
-- access to the game (empty environment)
-------------------------------------------------------------------------------
local EXPORT_TAG = "TILE1:"

local function Serialize(v, out)
    local t = type(v)
    if t == "table" then
        out[#out + 1] = "{"
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do
            out[#out + 1] = "["
            Serialize(k, out)
            out[#out + 1] = "]="
            Serialize(v[k], out)
            out[#out + 1] = ","
        end
        out[#out + 1] = "}"
    elseif t == "string" then
        out[#out + 1] = ("%q"):format(v):gsub("\n", "n")
    elseif t == "number" or t == "boolean" then
        out[#out + 1] = tostring(v)
    else
        out[#out + 1] = "nil"
    end
    return out
end

-- The profile being edited, as text
function ns.ExportProfile()
    return EXPORT_TAG .. table.concat(Serialize(ns.EP(), {}))
end

-- Replaces every setting of the profile being edited with the text's.
-- Returns true, or false and the reason.
function ns.ImportProfile(text)
    local body = text and text:match("^%s*" .. EXPORT_TAG .. "(.+)$")
    if not body then return false, L["This is not a Tile profile."] end
    local chunk = loadstring("return " .. body)
    if not chunk then return false, L["The text is damaged."] end
    setfenv(chunk, {})
    local ok, data = pcall(chunk)
    if not ok or type(data) ~= "table" or type(data.layout) ~= "table" or type(data.bars) ~= "table" then
        return false, L["The text is damaged."]
    end
    -- missing settings get their defaults (and older exports their updates)
    ns.FixProfile(data)
    data.pos = nil   -- older exports: the position is no longer part of a profile
    local p = ns.EP()
    wipe(p)
    for k, v in pairs(data) do p[k] = v end
    ns.ProfileChanged()
    return true
end

-------------------------------------------------------------------------------
-- Hide the Blizzard raid frames
-------------------------------------------------------------------------------
local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()

function ns.HideBlizzard()
    if not ns.db.hideBlizzard then return end
    ns.RunOOC("hideBlizzard", function()
        ns.blizzHidden = true
        for _, name in ipairs({ "CompactRaidFrameManager", "CompactRaidFrameContainer", "CompactPartyFrame", "PartyFrame" }) do
            local f = _G[name]
            if f then
                pcall(f.UnregisterAllEvents, f)
                pcall(f.SetParent, f, hiddenParent)
            end
        end
    end)
end

-- General options that only apply after /reload: the language, and showing
-- the Blizzard frames again once they were hidden
function ns.NeedsReload()
    local lang = ns.translations[ns.db.language] and ns.db.language or "enUS"
    return lang ~= ns.language or (ns.blizzHidden and not ns.db.hideBlizzard) or false
end

-------------------------------------------------------------------------------
-- Load the database
-------------------------------------------------------------------------------
local function LoadDB()
    TileDB = CopyDefaults(ns.dbDefaults, TileDB)
    ns.db = TileDB
    ns.SetLanguage(ns.db.language)
    if not ns.db.profiles.Default then
        ns.db.profiles.Default = ns.NewProfile()
    end
    ns.AddPresetProfiles(ns.db)
    for _, p in pairs(ns.db.profiles) do ns.FixProfile(p) end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")

ev:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        LoadDB()
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        ns.charKey = ns.CharKey()
        local editing = ns.CharProfiles().editing
        ns.editName = editing and ns.db.profiles[editing] and editing or nil
        ns.activeName = ns.ActiveProfileName()
        ns.P = ns.db.profiles[ns.activeName]
        if not ns.db.pos then
            -- the position used to be kept per profile: the one in use now stays
            local s = ns.P.layout.scale
            ns.db.pos = {}
            for k, d in pairs(ns.DEFAULT_POS) do
                local p = ns.P.pos and ns.P.pos[k]
                ns.db.pos[k] = p and { p[1], "UIParent", p[3], p[4] * s, p[5] * s } or ns.DeepCopy(d)
            end
            for _, prof in pairs(ns.db.profiles) do prof.pos = nil end
        end
        ns.framesOff = ns.FramesOff()
        ns.CreateFrames()
        -- test mode is remembered too
        if ns.db.testing then ns.ToggleTest(true, ns.db.testSize) end
        ns.HideBlizzard()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "GROUP_ROSTER_UPDATE" then
        if ns.header then ns.ActivateProfile() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if ns.StopDrags then ns.StopDrags() end
        if ns.UpdateAllButtons then ns.UpdateAllButtons() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        local order = ns.pendingOrder
        ns.pendingOrder = {}
        for _, key in ipairs(order) do
            local func = ns.pending[key]
            ns.pending[key] = nil
            if func then func() end
        end
        if ns.UpdateAllButtons then ns.UpdateAllButtons() end
    end
end)

-------------------------------------------------------------------------------
-- Commands
-------------------------------------------------------------------------------
SLASH_TILE1 = "/tile"
SlashCmdList.TILE = function(msg)
    msg = (msg or ""):lower():trim()
    if msg == "lock" or msg == "bloquear" then
        ns.SetLocked(true)
    elseif msg == "unlock" or msg == "mover" or msg == "desbloquear" then
        ns.SetLocked(false)
    elseif msg == "test" or msg == "prueba" then
        ns.ToggleTest(nil, nil, true)
    elseif msg == "reset" then
        ns.RunOOC("reset", function()
            ns.db.pos = ns.DeepCopy(ns.DEFAULT_POS)
            ns.ApplyPositions()
        end)
    else
        ns.ToggleOptions()
    end
end
