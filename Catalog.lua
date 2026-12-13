-------------------------------------------------------------------------------
-- Tile - Spell catalog per class (WoW Forever)
--
-- Source: foreverdb.net (data extracted from the Forever client, Nov 2026).
-- Classic spells keep their Classic ID (rank 1). New Forever spells that come
-- from talents are stored by name ("n:..."): the aura they apply can have a
-- different ID than the talent, and the name covers all of them.
-- The client is in English, so spell names are in English.
--
-- Each group holds a single aura type (buff or debuff). The "from whom"
-- (mine / others / anyone) is chosen when adding it.
-- icon: spell whose icon stands for the group in the options.
-- family: equivalent spells (e.g. Fortitude and Prayer of Fortitude); in
-- "missing" mode one indicator is created per family.
-------------------------------------------------------------------------------

local _, ns = ...
local L = ns.L

local function S(class, key, note, extra)
    local e = { class = class, note = note }
    if type(key) == "number" then e.id = key else e.name = key end
    if extra then for k, v in pairs(extra) do e[k] = v end end
    return e
end

ns.CLASS_NAMES.GENERAL = "General"
-- racial abilities: by name, so a race Forever does not have just finds nothing
ns.CLASS_NAMES.RACIAL = "Racials"

ns.Catalog = {
    {
        key = "hots",
        icon = 139,
        name = "HoTs and shields",
        desc = "Heals over time and shields on allies.",
        auraType = "HELPFUL",
        origin = "mine",
        defaults = { type = "icons", point = "TOPRIGHT", x = -2, y = -2, width = 11, height = 11,
            max = 4, grow = "LEFT", timer = false, swipe = true },
        spells = {
            S("PRIEST", 139, "HoT", { rec = true }),
            S("PRIEST", 17, "Shield", { rec = true }),
            S("PRIEST", "Prayer of Mending", "Bounces between allies (talent)", { rec = true }),
            S("PRIEST", "Divine Aegis", "Shield after a crit (talent)"),
            S("PRIEST", 14893, "Inspiration: armor after a crit"),
            S("DRUID", 774, "HoT", { rec = true }),
            S("DRUID", 8936, "Heal + HoT", { rec = true }),
            S("DRUID", "Wild Growth", "Group HoT (talent)", { rec = true }),
            S("SHAMAN", "Riptide", "HoT, boosts Chain Heal (talent)", { rec = true }),
            S("SHAMAN", 16177, "Ancestral Fortitude: armor after a crit"),
            S("SHAMAN", 29203, "Healing Way (stacks)", { rec = true }),
            S("PALADIN", "Oath of Light", "Oath of Light (talent)", { rec = true }),
            S("PALADIN", "Light's Vigil", "Light's Vigil (talent)"),
        },
    },
    {
        key = "defensives",
        icon = 871,
        name = "Defensives",
        desc = "Damage reductions and immunities. Useful to know when a tank or a player is protected.",
        auraType = "HELPFUL",
        origin = "any",
        defaults = { type = "icons", point = "LEFT", x = 2, y = 0, width = 12, height = 12,
            max = 2, grow = "RIGHT", timer = true },
        spells = {
            S("WARRIOR", 871, "Shield Wall", { rec = true }),
            S("WARRIOR", 12975, "Last Stand", { rec = true }),
            S("WARRIOR", 2565, "Shield Block"),
            S("PALADIN", 642, "Divine Shield", { rec = true }),
            S("PALADIN", 498, "Divine Protection", { rec = true }),
            S("PALADIN", 1022, "Blessing of Protection", { rec = true }),
            S("PALADIN", "Templar's Bulwark", "Templar's Bulwark: absorbs (talent)", { rec = true }),
            S("PALADIN", 6940, "Blessing of Sacrifice"),
            S("DRUID", 22812, "Barkskin", { rec = true }),
            S("DRUID", 22842, "Frenzied Regeneration", { rec = true }),
            S("ROGUE", 5277, "Evasion", { rec = true }),
            S("HUNTER", 19263, "Deterrence", { rec = true }),
            S("MAGE", 11958, "Ice Block", { rec = true }),
            S("MAGE", 11426, "Ice Barrier"),
            S("MAGE", 1463, "Mana Shield"),
            S("WARLOCK", 6229, "Shadow Ward"),
            S("PRIEST", 6346, "Fear Ward"),
        },
    },
    {
        key = "raidbuffs",
        icon = 1126,
        name = "Raid buffs",
        desc = "Long raid buffs. Usually added in \"Missing\" mode and out of combat only: one warning is created per buff.",
        auraType = "HELPFUL",
        origin = "any",
        mode = "missing",
        defaults = { type = "square", point = "BOTTOMRIGHT", x = -2, y = 1, width = 6, height = 6,
            onlyOOC = true },
        spells = {
            S("PRIEST", 1243, "Fortitude", { family = "fort", rec = true }),
            S("PRIEST", 21562, "Prayer of Fortitude", { family = "fort", rec = true }),
            S("PRIEST", 14752, "Divine Spirit", { family = "spirit" }),
            S("PRIEST", 27681, "Prayer of Spirit", { family = "spirit" }),
            S("PRIEST", 976, "Shadow Protection", { family = "shadowprot" }),
            S("DRUID", 1126, "Mark of the Wild", { family = "motw", rec = true }),
            S("DRUID", 21849, "Gift of the Wild", { family = "motw", rec = true }),
            S("DRUID", 467, "Thorns", { family = "thorns" }),
            S("MAGE", 1459, "Arcane Intellect", { family = "int", rec = true }),
            S("MAGE", 23028, "Arcane Brilliance", { family = "int", rec = true }),
            S("PALADIN", 20217, "Blessing of Kings", { family = "kings", rec = true }),
            S("PALADIN", 25898, "Greater Blessing of Kings", { family = "kings", rec = true }),
            S("PALADIN", 19740, "Blessing of Might", { family = "might" }),
            S("PALADIN", 25782, "Greater Blessing of Might", { family = "might" }),
            S("PALADIN", 19742, "Blessing of Wisdom", { family = "wisdom" }),
            S("PALADIN", 25894, "Greater Blessing of Wisdom", { family = "wisdom" }),
            S("PALADIN", 1038, "Blessing of Salvation", { family = "salv" }),
            S("PALADIN", 25895, "Greater Blessing of Salvation", { family = "salv" }),
            S("PALADIN", 19977, "Blessing of Light", { family = "light" }),
            S("WARRIOR", 6673, "Battle Shout", { family = "shout" }),
        },
    },
    {
        key = "externals",
        icon = 10060,
        name = "Boosts and utility",
        desc = "Useful buffs cast on other players, and racial boosts.",
        auraType = "HELPFUL",
        origin = "any",
        defaults = { type = "icons", point = "RIGHT", x = -2, y = 0, width = 11, height = 11,
            max = 2, grow = "UP", timer = false },
        spells = {
            S("PRIEST", 10060, "Power Infusion", { rec = true }),
            S("DRUID", 29166, "Innervate", { rec = true }),
            S("PALADIN", 1044, "Blessing of Freedom", { rec = true }),
            S("RACIAL", "Blood Fury", "Orc"),
            S("RACIAL", "Berserking", "Troll"),
            S("RACIAL", "Stoneform", "Dwarf"),
            S("RACIAL", "Will of the Forsaken", "Undead"),
            S("RACIAL", "Perception", "Human"),
        },
    },
    {
        key = "soulstone",
        icon = 20707,
        name = "Soulstone",
        desc = "Who has a soulstone: a purple square on their frame.",
        auraType = "HELPFUL",
        origin = "any",
        defaults = { type = "square", point = "TOPLEFT", x = 2, y = -2, width = 6, height = 6,
            color = { r = 0.64, g = 0.19, b = 0.79, a = 1 }, swipe = false },
        spells = {
            S("WARLOCK", 20707, "Soulstone", { rec = true }),
        },
    },
}

ns.CatalogByKey = {}
for _, g in ipairs(ns.Catalog) do ns.CatalogByKey[g.key] = g end

-- Spell key (for the indicator lists)
function ns.CatalogKey(e)
    return e.id or ("n:" .. e.name)
end

ns.ORIGIN_LABEL = { mine = "mine", others = "others", any = "all" }

-- Look of an indicator: what is copied from the player's own one. Spells,
-- name, origin, mode and position stay the group's.
local LOOK = { "width", "height", "iconFit", "showBorder", "borderColor", "borderSize", "dispelColor",
    "swipe", "swipeStyle", "swipeColor", "swipeSpark", "sparkColor", "timer", "stacks",
    "timerText", "stacksText" }
local LOOK_ICONS = { "max", "grow", "spacing" }

-- Same family of widget: one icon and several icons look alike
local function Family(t)
    return (t == "icon" or t == "icons") and "icon" or t
end

-- The player's indicator to copy the look from: one of their own (a buff
-- list) of the same family; best one that already watches a spell of the
-- group, then the same type, then the last one in the list
local function LookModel(g, list, t)
    -- the group's spells: their keys and every ID they have
    local inGroup = {}
    for _, e in ipairs(g.spells) do
        local key = ns.CatalogKey(e)
        inGroup[key] = true
        for _, id in ipairs(ns.KeyIDs(key)) do inGroup[id] = true end
    end
    local function SharesSpell(ind)
        for _, key in ipairs(ind.spells or {}) do
            if inGroup[key] then return true end
            for _, id in ipairs(ns.KeyIDs(key)) do
                if inGroup[id] then return true end
            end
        end
        return false
    end
    local best, bestScore = nil, 0
    for i, ind in ipairs(list) do
        if ind.kind == "aura" and ind.watch == "spells" and Family(ind.type) == Family(t)
            and not ns.IndicatorUnitMeasure(ind) then
            local score = 1 + i / 1000
            if ind.type == t then score = score + 1 end
            if SharesSpell(ind) then score = score + 2 end
            if score > bestScore then best, bestScore = ind, score end
        end
    end
    return best
end

local function CopyLook(ind, model)
    for _, k in ipairs(LOOK) do
        if model[k] ~= nil then ind[k] = ns.DeepCopy(model[k]) end
    end
    if ind.type == "icons" and model.type == "icons" then
        for _, k in ipairs(LOOK_ICONS) do
            if model[k] ~= nil then ind[k] = model[k] end
        end
    end
end

-- Creates indicators from a catalog group.
-- entries: chosen entries · origin: mine | others | any · mode: present | missing
-- current: the profile's indicators; the new ones take the look of the
-- closest one of them (nil: the group's own look)
-- Returns the list of new indicators (one, or one per family when "missing").
function ns.CatalogMakeIndicators(g, entries, origin, mode, current)
    local out = {}
    local function Make(name, list)
        local ind = ns.DeepCopy(g.defaults)
        ind.name = name
        ind.kind = "aura"
        ind.mine = origin == "mine"
        ind.others = origin == "others"
        ind.mode = mode
        ind.spells = {}
        for _, e in ipairs(list) do table.insert(ind.spells, ns.CatalogKey(e)) end
        if mode == "missing" then
            ind.type = (ind.type == "icons") and "icon" or ind.type
            ind.onlyOOC = true
        end
        local model = current and LookModel(g, current, ind.type)
        if model then CopyLook(ind, model) end
        table.insert(out, ns.FixIndicator(ind))
    end
    if mode == "missing" then
        -- one warning per buff family
        local fams, order = {}, {}
        for _, e in ipairs(entries) do
            local f = e.family or ns.CatalogKey(e)
            if not fams[f] then fams[f] = {} table.insert(order, f) end
            table.insert(fams[f], e)
        end
        for i, f in ipairs(order) do
            local first = fams[f][1]
            Make((L["Missing: %s"]):format(L[first.note]), fams[f])
            -- so they do not overlap: side by side
            out[i].x = (out[i].x or 0) - (i - 1) * ((out[i].width or 6) + 2)
        end
    else
        Make(("%s · %s"):format(L[g.name], L[ns.ORIGIN_LABEL[origin] or origin]), entries)
    end
    return out
end

-- Recommended entries of a group for a class
function ns.CatalogRecommended(g, class)
    local out = {}
    for _, e in ipairs(g.spells) do
        if e.rec and (e.class == class or e.class == "GENERAL") then table.insert(out, e) end
    end
    return out
end
