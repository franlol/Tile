-------------------------------------------------------------------------------
-- Tile - Indicators
-- Each indicator watches some auras and draws them at a fixed spot of the
-- frame: icon, several icons, color square, bar, text, border or tint.
--
-- Real auras are chosen and drawn by the game with its native aura
-- containers (CustomAuraContainerTemplate). The addon only sets up the
-- look: textures, texts and sweep. That way they work the same in combat
-- and in instances, where the game does not let addons read auras.
--
-- There are two exceptions that do not use the container:
--   · "Missing": out of combat only (reads the unit's auras).
--   · Shield or incoming heal bars: unit data.
--   · Unit squares (kind heal / threat): a heal being cast on the player,
--     and how many enemies are attacking them.
--   · Private auras (kind private): boss mechanics hidden from every aura
--     API. The addon gives the game one empty frame per aura and the game
--     draws the icon in it (C_UnitAuras.AddPrivateAuraAnchor).
-- Test mode draws sample auras with the same pieces.
-------------------------------------------------------------------------------

local _, ns = ...
local L = ns.L
local S, R = ns.S, ns.R

local GetAuraDataByIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
local AddPrivateAuraAnchor = C_UnitAuras and C_UnitAuras.AddPrivateAuraAnchor
local RemovePrivateAuraAnchor = C_UnitAuras and C_UnitAuras.RemovePrivateAuraAnchor

local FLAT = "Interface\\Buttons\\WHITE8X8"
local DISPEL_KINDS = { "Magic", "Curse", "Disease", "Poison", "Bleed" }

ns.DISPEL_COLORS = {
    Magic   = { 0.2, 0.6, 1.0 },
    Curse   = { 0.6, 0.0, 1.0 },
    Disease = { 0.6, 0.4, 0.0 },
    Poison  = { 0.0, 0.6, 0.0 },
    Bleed   = { 1.0, 0.4, 0.0 },
    none    = { 0.85, 0.1, 0.1 },
}

-- Native icons for each type (the ones from the Blizzard raid frames)
ns.DISPEL_ICONS = {
    Magic   = "Interface\\RaidFrame\\Raid-Icon-DebuffMagic",
    Curse   = "Interface\\RaidFrame\\Raid-Icon-DebuffCurse",
    Disease = "Interface\\RaidFrame\\Raid-Icon-DebuffDisease",
    Poison  = "Interface\\RaidFrame\\Raid-Icon-DebuffPoison",
    Bleed   = "raidframe-icon-debuffbleed",   -- atlas (no file of its own)
}

-- Text with the type icon in front (for the options)
function ns.DispelLabel(t, text, size)
    local icon = ns.DISPEL_ICONS[t]
    if not icon then return text end
    size = size or 14
    if C_Texture.GetAtlasInfo(icon) then
        return ("|A:%s:%d:%d|a %s"):format(icon, size, size, text)
    end
    return ("|T%s:%d:%d:0:0|t %s"):format(icon, size, size, text)
end

-- Color of a debuff type: the profile one (configurable) or the standard one
function ns.DispelColor(t)
    local c = ns.P and ns.P.dispelColors and ns.P.dispelColors[t]
    if c then return c.r, c.g, c.b end
    local d = ns.DISPEL_COLORS[t]
    if d then return d[1], d[2], d[3] end
    return nil
end

-- Tint texture: solid or gradient (the opacity is in the image itself,
-- because the game changes the vertex color when drawing the type)
function ns.DispelTintAsset(shape)
    if shape == "solid" then return FLAT end
    return LibStub("LibFlatyUI-1.0").Media("background",
        shape == "down" and "Flaty: Gradient down" or "Flaty: Gradient up")
end

-------------------------------------------------------------------------------
-- What each indicator is
-------------------------------------------------------------------------------
-- Bars that measure something of the unit (not an aura): shields or incoming heals
local function UnitMeasure(cfg)
    local m = cfg.kind == "aura" and cfg.type == "bar" and cfg.barMeasure
    return m == "absorb" or m == "heal"
end
ns.IndicatorUnitMeasure = UnitMeasure

-- "Missing": list of buffs, out of combat only
local function Missing(cfg)
    return cfg.kind == "aura" and cfg.watch == "spells" and cfg.mode == "missing" and not UnitMeasure(cfg)
end

-- Unit squares: not auras, the unit's own data
--   heal: lights up while someone casts a heal on the player
--   threat: how many enemies are attacking the player (the number)
local function UnitSquare(cfg)
    return cfg.kind == "heal" or cfg.kind == "threat"
end
ns.IndicatorUnitSquare = UnitSquare

-- Private auras: drawn by the game itself, the addon only places them
local function Private(cfg)
    return cfg.kind == "private"
end

-- Shows debuffs with a type (magic, poison...): its color can come from the type
local function Typed(cfg)
    if UnitSquare(cfg) or Private(cfg) then return false end
    return cfg.kind ~= "aura" or cfg.watch == "dispellable" or cfg.watch == "debuffTypes"
end
ns.IndicatorTyped = Typed

local function WidgetType(cfg)
    if cfg.kind == "raiddebuff" then return "icon" end
    if cfg.kind == "debuffs" or Private(cfg) then return "icons" end
    if cfg.kind == "heal" then return "fill" end
    if cfg.kind == "threat" then return "square" end
    return cfg.type
end

local function ClockSweep(cfg)
    local s = cfg.swipeStyle or "clock"
    return s == "clock" or s == "clockReverse"
end

-------------------------------------------------------------------------------
-- Indicators of the active profile
-------------------------------------------------------------------------------
ns.compiled = {}
-- settings signature of each indicator (see NativeKey), redone on every compile
local settingsSig = {}

function ns.CompileIndicators()
    wipe(ns.compiled)
    wipe(settingsSig)
    for i, cfg in ipairs(ns.P.indicators) do
        -- a spell list with every spell turned off watches nothing
        local watchesNothing = cfg.kind == "aura" and cfg.watch == "spells" and not UnitMeasure(cfg)
            and ns.AllSpellsOff(cfg)
        if cfg.enabled and not watchesNothing then
            local c = { index = i, cfg = cfg, kind = cfg.kind }
            if Missing(cfg) then
                c.byID = {}
                for _, key in ipairs(ns.ActiveSpells(cfg)) do
                    ns.AddSpellKey(c.byID, nil, key, true, ns.KeyRank(cfg, key))
                end
            end
            table.insert(ns.compiled, c)
        end
    end
end

-- Which auras the game picks for an indicator: filter, extra filters and order
local function Query(cfg)
    local sort = AuraContainerSortMethod
    if cfg.kind == "raiddebuff" then
        return "HARMFUL", { isBossAura = true }, sort and sort.UnitFrameDebuff
    elseif cfg.kind == "debuffs" then
        -- maxDuration (native) also drops auras without duration
        return cfg.onlyDispellable and "HARMFUL|RAID" or "HARMFUL",
            cfg.hidePermanent and { maxDuration = math.huge } or nil
    elseif cfg.watch == "dispellable" then
        -- the ones I can dispel (the game decides), without the unchecked types
        local excluded = {}
        for kind, on in pairs(cfg.dispelTypes) do
            if not on then excluded[kind] = true end
        end
        return "HARMFUL|RAID", { excludeDispelTypes = excluded }
    elseif cfg.watch == "debuffTypes" then
        -- the checked types, even if my class cannot dispel them
        local included = {}
        for kind, on in pairs(cfg.dispelTypes) do
            if on then included[kind] = true end
        end
        return "HARMFUL", { includeDispelTypes = included }
    end
    -- buffs: by spell (every ID of each one) or all of them when there is no list
    local filter = "HELPFUL" .. ((cfg.mine and not cfg.others) and "|PLAYER" or "")
    local cand = {}
    local spells = ns.ActiveSpells(cfg)
    if #spells > 0 then
        local ids = {}
        for _, key in ipairs(spells) do
            for _, id in ipairs(ns.KeyIDs(key, ns.KeyRank(cfg, key))) do ids[id] = true end
        end
        cand.includeSpellIDs = ids
    end
    if cfg.others then cand.isFromPlayerOrPlayerPet = false end
    return filter, next(cand) and cand or nil
end

-------------------------------------------------------------------------------
-- Shared pieces (used by the native button and the sample widget)
-------------------------------------------------------------------------------
local INSET = {
    TOPLEFT = { 1, -1 }, TOP = { 0, -1 }, TOPRIGHT = { 2, -1 },
    LEFT = { 1, 0 }, CENTER = { 0, 0 }, RIGHT = { 2, 0 },
    BOTTOMLEFT = { 1, -1 }, BOTTOM = { 0, -1 }, BOTTOMRIGHT = { 2, -1 },
}

local function TextCfg(cfg)
    return cfg.timerText or ns.indicatorDefaults.timerText, cfg.stacksText or ns.indicatorDefaults.stacksText
end

local function NewBorder(f)
    local t = f:CreateTexture(nil, "BACKGROUND")
    t:SetPoint("TOPLEFT", -1, 1)
    t:SetPoint("BOTTOMRIGHT", 1, -1)
    t:SetColorTexture(0, 0, 0, 1)
    return t
end

local function BorderColor(cfg)
    local c = cfg.borderColor or ns.indicatorDefaults.borderColor
    return c.r, c.g, c.b, c.a or 1
end

-- Border of icons, squares and bars: thickness, color and whether it shows
local function StyleBorder(t, cfg)
    local s = math.max(1, cfg.borderSize or 1)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", -s, s)
    t:SetPoint("BOTTOMRIGHT", s, -s)
    t:SetColorTexture(BorderColor(cfg))
    t:SetShown(cfg.showBorder ~= false)
end

-- Icon texture: without the icon's own frame and, when the indicator is not
-- square, cropped to its proportions ("stretch" deforms it instead)
local ICON_IN, ICON_SPAN = 0.08, 0.84
local function IconCoords(tex, cfg, w, h)
    local l, r, t, b = ICON_IN, ICON_IN + ICON_SPAN, ICON_IN, ICON_IN + ICON_SPAN
    if cfg.iconFit ~= "stretch" and w and h and w > 0 and h > 0 then
        if w > h then
            local cut = ICON_SPAN * (1 - h / w) / 2
            t, b = t + cut, b - cut
        elseif h > w then
            local cut = ICON_SPAN * (1 - w / h) / 2
            l, r = l + cut, r - cut
        end
    end
    tex:SetTexCoord(l, r, t, b)
end

local function SweepColor(cfg)
    local c = cfg.swipeColor or ns.indicatorDefaults.swipeColor
    return c.r, c.g, c.b, c.a or 1
end

-- The cooldown goes inside a frame that clips it to the icon (overflow:hidden).
-- StyleSweep makes it square, so on icons that are not square the sweep is
-- not stretched and its edge (spark) moves with it
local function NewCooldown(f)
    local clip = CreateFrame("Frame", nil, f)
    clip:SetAllPoints()
    clip:SetClipsChildren(true)
    local cd = CreateFrame("Cooldown", nil, clip, "CooldownFrameTemplate")
    cd:SetAllPoints()
    cd:SetHideCountdownNumbers(true)
    return cd
end

-- Drain (vertical, horizontal or thin bar at the bottom): alternative to the clock
local function NewDrain(f)
    local d = CreateFrame("StatusBar", nil, f)
    d:SetStatusBarTexture(FLAT)
    d:SetMinMaxValues(0, 1)
    d.bg = d:CreateTexture(nil, "BACKGROUND")
    d.bg:SetAllPoints()
    d.bg:SetTexture(FLAT)
    -- spark: the game's cast bar spark, on the end of the fill. It is sized
    -- to fit the icon; the clip only trims it at the very start and end.
    d.clip = CreateFrame("Frame", nil, d)
    d.clip:SetAllPoints(f)
    d.clip:SetClipsChildren(true)
    local holder = CreateFrame("Frame", nil, d.clip)
    holder:SetAllPoints()
    d.spark = holder:CreateTexture(nil, "OVERLAY")
    d.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    d.spark:SetBlendMode("ADD")
    return d
end

local function SparkColor(cfg)
    local c = cfg.sparkColor or ns.indicatorDefaults.sparkColor
    return c.r, c.g, c.b, c.a or 1
end

-- The spark sits on the moving end of the fill (the right or the top).
-- It is exactly as long as the bar is thick (cross), so it never sticks out
-- of the icon's sides, whatever its proportions. Its thickness depends on
-- the icon's short side. bottom: it rises from the bar's bottom edge (the
-- "thin bar" style, so it shows over the icon instead of below it).
local SPARK_IN, SPARK_OUT = 0.2, 0.8   -- the spark's part of the texture (its glow is longer)
local function PlaceSpark(drain, cfg, vertical, cross, short, bottom)
    local spark, fill = drain.spark, drain:GetStatusBarTexture()
    local along = math.min(10, math.max(4, math.floor(short * 0.35 + 0.5)))
    spark:ClearAllPoints()
    if vertical then
        spark:SetPoint("CENTER", fill, "TOP")
        spark:SetSize(cross, along)
        -- the texture is a vertical line: turned 90 degrees
        spark:SetTexCoord(0, SPARK_OUT, 1, SPARK_OUT, 0, SPARK_IN, 1, SPARK_IN)
    else
        if bottom then
            spark:SetPoint("BOTTOM", fill, "BOTTOMRIGHT")
        else
            spark:SetPoint("CENTER", fill, "RIGHT")
        end
        spark:SetSize(along, cross)
        spark:SetTexCoord(0, 1, SPARK_IN, SPARK_OUT)
    end
    spark:SetVertexColor(SparkColor(cfg))
    spark:SetShown(cfg.swipeSpark and true or false)
end

-- Layer above the sweep for the texts
local function NewTop(f, above)
    local top = CreateFrame("Frame", nil, f)
    top:SetAllPoints()
    top:SetFrameLevel((above or f):GetFrameLevel() + 2)
    return top
end

local function StyleSweep(cd, drain, cfg, h)
    local style = cfg.swipeStyle or "clock"
    if cd then
        -- the clock is square (the icon's longest side) and the icon clips it,
        -- like overflow:hidden: the sweep and its edge stay together
        local w, h = cd:GetParent():GetParent():GetSize()
        local side = math.max(w or 0, h or 0, 1)
        cd:ClearAllPoints()
        cd:SetPoint("CENTER")
        cd:SetSize(side, side)
        cd:SetReverse(style ~= "clockReverse")
        cd:SetSwipeColor(SweepColor(cfg))
        -- spark of the clock: its edge
        cd:SetDrawEdge(cfg.swipeSpark and true or false)
        if cd.SetEdgeColor then
            cd:SetEdgeColor(SparkColor(cfg))
        elseif cd.SetEdgeTexture then
            cd:SetEdgeTexture("Interface\\Cooldown\\edge", SparkColor(cfg))
        end
    end
    if not drain then return end
    drain:ClearAllPoints()
    local pw, ph = drain:GetParent():GetSize()
    pw, ph = (pw and pw > 0) and pw or 10, (ph and ph > 0) and ph or 10
    local short = math.min(pw, ph)
    if style == "bar" then
        local size = math.max(2, math.floor((h or 10) * 0.15 + 0.5))
        drain:SetPoint("BOTTOMLEFT")
        drain:SetPoint("BOTTOMRIGHT")
        drain:SetHeight(size)
        drain:SetOrientation("HORIZONTAL")
        drain:SetStatusBarColor(1, 1, 1, 0.95)
        drain.bg:SetVertexColor(SweepColor(cfg))
        PlaceSpark(drain, cfg, false, math.min(ph, size * 3), short, true)
    else
        drain:SetAllPoints()
        local vertical = style == "drainV"
        drain:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
        drain:SetStatusBarColor(SweepColor(cfg))
        drain.bg:SetVertexColor(0, 0, 0, 0)
        PlaceSpark(drain, cfg, vertical, vertical and pw or ph, short)
    end
end

-- Time / stack text over an element
local function StyleTimer(fs, cfg, anchor, r, g, b)
    local tt = TextCfg(cfg)
    local o = INSET[tt.point or "CENTER"] or INSET.CENTER
    ns.StyleText(fs, tt, anchor, o[1], o[2])
    ns.ColorText(fs, tt, r, g, b)
end

local function StyleCount(fs, cfg, anchor, r, g, b)
    local _, st = TextCfg(cfg)
    local o = INSET[st.point or "BOTTOMRIGHT"] or INSET.CENTER
    ns.StyleText(fs, st, anchor, o[1], o[2])
    ns.ColorText(fs, st, r, g, b)
end

-- The "Text" type: the text itself goes where the indicator is
local function StyleMainText(fs, cfg, anchor, r, g, b)
    local tt = TextCfg(cfg)
    local font, outline = ns.FontOf(tt)
    ns.SetFont(fs, font, tt.size or 9, outline)
    fs:ClearAllPoints()
    local p = cfg.point or "CENTER"
    fs:SetPoint(p, anchor, p)
    fs:SetJustifyH(p:find("LEFT") and "LEFT" or (p:find("RIGHT") and "RIGHT" or "CENTER"))
    local c = cfg.color
    fs:SetTextColor(c.r, c.g, c.b, c.a or 1)
end

-- Stacks next to the text ("Text" type)
local function StyleSideCount(fs, cfg, main)
    local _, st = TextCfg(cfg)
    local font, outline = ns.FontOf(st)
    ns.SetFont(fs, font, st.size or 9, outline)
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", main, "RIGHT", 1, 0)
    ns.ColorText(fs, st)
end

-- The four lines of a border of thickness th
local function PlaceEdges(edges, th)
    for edge, tex in pairs(edges) do
        tex:ClearAllPoints()
        if edge == "TOP" or edge == "BOTTOM" then
            tex:SetPoint(edge .. "LEFT")
            tex:SetPoint(edge .. "RIGHT")
            tex:SetHeight(th)
        else
            tex:SetPoint("TOP" .. edge)
            tex:SetPoint("BOTTOM" .. edge)
            tex:SetWidth(th)
        end
    end
end

local function NewEdges(f)
    local edges = {}
    for _, edge in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local tex = f:CreateTexture(nil, "OVERLAY")
        tex:SetTexture(FLAT)
        edges[edge] = tex
    end
    return edges
end

local function PlaceTypeIcon(icon, cfg, anchor)
    local pos = cfg.typeIconPos or {}
    local sz = cfg.typeIconSize or 14
    icon:ClearAllPoints()
    icon:SetPoint(pos.point or "CENTER", anchor, pos.point or "CENTER", pos.x or 0, pos.y or 0)
    icon:SetSize(sz, sz)
end

-- Border and tint color: the debuff type one or the indicator one
local function FrameColor(cfg, kind)
    if Typed(cfg) and cfg.dispelColor then
        local r, g, b = ns.DispelColor(kind or "none")
        if r then return r, g, b end
        return ns.DispelColor("none")
    end
    return cfg.color.r, cfg.color.g, cfg.color.b
end

-------------------------------------------------------------------------------
-- Native button: the game assigns it an aura and fills its pieces
-------------------------------------------------------------------------------
local function DispelColorMap(cfg, noneR, noneG, noneB, noneA)
    local map = { None = CreateColor(noneR, noneG, noneB, noneA) }
    for _, kind in ipairs(DISPEL_KINDS) do
        map[kind] = CreateColor(FrameColor(cfg, kind))
    end
    return map
end

-- The game sets the color based on the aura type
local function AddDispelTexture(button, tex, colors)
    button:AddDispelTypeTexture(tex, {
        showAlways = true,
        style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
        customDispelColorMap = colors,
    })
end

local function AddTypeIcon(button, cfg)
    local icon = button:CreateTexture(nil, "OVERLAY", nil, 1)
    PlaceTypeIcon(icon, cfg, button)
    local assets = {}
    for _, kind in ipairs(DISPEL_KINDS) do assets[kind] = { asset = ns.DISPEL_ICONS[kind] } end
    button:AddDispelTypeTexture(icon, {
        style = Enum.CustomAuraButtonDispelTypeTextureStyle.CustomAsset,
        customDispelAssetMap = assets,
    })
end

local function BuildFrameButton(button, cfg, wt)
    local typed = Typed(cfg) and cfg.dispelColor
    local colors = typed and DispelColorMap(cfg, ns.DispelColor("none"))
    local function Paint(tex)
        if typed then
            AddDispelTexture(button, tex, colors)
        else
            tex:SetVertexColor(cfg.color.r, cfg.color.g, cfg.color.b, 1)
        end
    end
    if wt == "overlay" then
        -- the intensity goes in a separate frame: the game changes the vertex color
        local tint = CreateFrame("Frame", nil, button)
        tint:SetAllPoints()
        tint:SetAlpha(cfg.overlayAlpha or 0.6)
        local tex = tint:CreateTexture(nil, "OVERLAY")
        tex:SetAllPoints()
        tex:SetTexture(ns.DispelTintAsset(cfg.tintShape))
        Paint(tex)
    else
        local edges = NewEdges(button)
        PlaceEdges(edges, math.max(1, cfg.width or 2))
        for _, tex in pairs(edges) do Paint(tex) end
    end
    if Typed(cfg) and cfg.typeIcon then AddTypeIcon(button, cfg) end
end

local function BuildTextButton(button, cfg)
    local show = cfg.textShow or "time"
    local top = NewTop(button)
    local main = top:CreateFontString(nil, "OVERLAY")
    StyleMainText(main, cfg, button)
    if show == "time" then
        button:SetDurationText(main, {})
    elseif show == "name" then
        button:SetSpellName(main)
    elseif show == "stacks" then
        button:SetApplicationCount(main, {})
    elseif show == "caster" then
        button:SetCasterName(main, {})
    else
        main:SetText(cfg.customText or "")
    end
    if cfg.stacks and show ~= "stacks" then
        local count = top:CreateFontString(nil, "OVERLAY")
        StyleSideCount(count, cfg, main)
        button:SetApplicationCount(count, {})
    end
end

local function BuildAuraButton(button, cfg, wt)
    button:EnableMouse(false)
    if wt == "border" or wt == "overlay" then return BuildFrameButton(button, cfg, wt) end
    if wt == "text" then return BuildTextButton(button, cfg) end

    local w, h = button:GetSize()
    local border = NewBorder(button)
    StyleBorder(border, cfg)
    if wt == "icon" and Typed(cfg) and cfg.dispelColor and cfg.showBorder ~= false then
        -- white base: the game paints it with the type color (no type: the
        -- "No type" color of the Colors page, as the frame border and tint)
        border:SetColorTexture(1, 1, 1, 1)
        AddDispelTexture(button, border, DispelColorMap(cfg, ns.DispelColor("none")))
    end
    local above = button
    if wt == "icon" then
        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        IconCoords(icon, cfg, w, h)
        button:SetIcon(icon)
    elseif wt == "square" then
        local tex = button:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        tex:SetColorTexture(cfg.color.r, cfg.color.g, cfg.color.b, cfg.color.a or 1)
    elseif wt == "bar" then
        local bg = button:CreateTexture(nil, "BORDER")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.5)
        local bar = CreateFrame("StatusBar", nil, button)
        bar:SetAllPoints()
        bar:SetStatusBarTexture(FLAT)
        local c = cfg.color
        bar:SetStatusBarColor(c.r, c.g, c.b, c.a or 1)
        bar:SetOrientation(cfg.barOrient == "VERTICAL" and "VERTICAL" or "HORIZONTAL")
        bar:SetReverseFill(cfg.barReverse and true or false)
        if cfg.barMeasure == "stacks" then
            button:SetApplicationBar(bar, { maxApplications = math.max(1, cfg.barMaxStacks or 5) })
        else
            button:SetDurationBar(bar, {})
        end
        above = bar
    end
    if wt ~= "bar" and cfg.swipe ~= false then
        if ClockSweep(cfg) then
            local cd = NewCooldown(button)
            StyleSweep(cd, nil, cfg)
            button:SetDurationCooldown(cd)
            above = cd
        else
            local drain = NewDrain(button)
            StyleSweep(nil, drain, cfg, h)
            local dir = Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.ElapsedTime
            button:SetDurationBar(drain, { direction = dir })
            above = drain
        end
    end
    local top = NewTop(button, above)
    if cfg.timer then
        local fs = top:CreateFontString(nil, "OVERLAY")
        StyleTimer(fs, cfg, button)
        button:SetDurationText(fs, {})
    end
    if cfg.stacks then
        local fs = top:CreateFontString(nil, "OVERLAY")
        StyleCount(fs, cfg, button)
        button:SetApplicationCount(fs, {})
    end
    return w
end

-- Native container of an indicator, attached to its widget
local function NewContainer(w, cfg)
    local filter, candidates, sort = Query(cfg)
    local wt = WidgetType(cfg)
    local container = CreateFrame("AuraContainer", nil, w:GetParent(), "CustomAuraContainerTemplate")
    container:Hide()
    container:SetFrameLevel(w:GetFrameLevel())
    local options = { candidateFilters = candidates, sortMethod = sort }
    if wt == "icons" then
        container:SetPoint(cfg.point, w, cfg.point)
        container:SetFlowLayoutAnchorPoint(cfg.point)
        local vertical = cfg.grow == "UP" or cfg.grow == "DOWN"
        container:SetFlowLayoutAxis(vertical and AnchorUtil.FlowLayoutAxis.Vertical or AnchorUtil.FlowLayoutAxis.Horizontal)
        container:SetFlowLayoutGrowthDirection(
            cfg.grow == "LEFT" and AnchorUtil.FlowDirection.Left or AnchorUtil.FlowDirection.Right,
            cfg.grow == "UP" and AnchorUtil.FlowDirection.Up or AnchorUtil.FlowDirection.Down)
        options.maxFrameCount = cfg.max
        options.layout = { elementSpacing = cfg.spacing, elementWidth = cfg.width, elementHeight = cfg.height }
        options.initializeFrame = function(button)
            button:SetSize(cfg.width, cfg.height)
            BuildAuraButton(button, cfg, "icon")
        end
        container:AddAuraGroup("auras", filter, options)
    else
        container:SetSize(1, 1)
        container:SetPoint("CENTER", w, "CENTER")
        options.initializeFrame = function(button)
            button:SetSize(w:GetSize())
            button:SetPoint("TOPLEFT", w, "TOPLEFT")
            button:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT")
            BuildAuraButton(button, cfg, wt)
        end
        container:AddAuraSlot("aura", filter, options)
    end
    return container
end

-- Signature of everything that defines a container: if it does not change, it is reused
local function Sig(v, out)
    if type(v) == "table" then
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, c) return tostring(a) < tostring(c) end)
        out[#out + 1] = "{"
        for _, k in ipairs(keys) do
            out[#out + 1] = tostring(k) .. "="
            Sig(v[k], out)
            out[#out + 1] = ","
        end
        out[#out + 1] = "}"
    else
        out[#out + 1] = tostring(v)
    end
    return out
end

-- The settings part is the same on every frame: worked out once per compile
local function NativeKey(w, cfg)
    local s = settingsSig[cfg]
    if not s then
        local filter, candidates, sort = Query(cfg)
        s = table.concat(Sig({ cfg, ns.P.dispelColors, ns.P.general, filter, candidates, sort }, {}))
        settingsSig[cfg] = s
    end
    return s .. w:GetFrameLevel()
end

-- Out of combat only: containers cannot be created in combat
local function AttachNative(b, w, cfg)
    if b.testIndex or Missing(cfg) or UnitMeasure(cfg) or UnitSquare(cfg) or Private(cfg) then
        if w.native then
            w.native:Hide()
            w.native:SetUnit("none")
            w.native, w.nativeKey, w.nativeUnit = nil, nil, nil
        end
        return
    end
    local key = NativeKey(w, cfg)
    if w.native and w.nativeKey == key then return end
    if w.native then
        w.native:Hide()
        w.native:SetUnit("none")
    end
    w.native, w.nativeKey, w.nativeUnit = nil, nil, nil
    local ok, result = pcall(NewContainer, w, cfg)
    if ok then
        w.native, w.nativeKey = result, key
    end
end

-------------------------------------------------------------------------------
-- Own widget: test mode, options preview, "Missing" and shield or heal
-- bars. Created once per type and placed again.
-------------------------------------------------------------------------------
local function NewIcon(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.wtype = "icon"
    f.border = NewBorder(f)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetAllPoints()
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.cd = NewCooldown(f)
    f.drain = NewDrain(f)
    f.drain:SetFrameLevel(f.cd:GetFrameLevel())
    f.top = NewTop(f, f.cd)
    f.timerText = f.top:CreateFontString(nil, "OVERLAY")
    f.count = f.top:CreateFontString(nil, "OVERLAY")
    f:Hide()
    return f
end

local creators = {}

creators.icon = NewIcon

creators.icons = function(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.wtype = "icons"
    f.icons = {}
    return f
end

creators.square = function(parent)
    local f = NewIcon(parent)
    f.wtype = "square"
    f.tex:SetTexCoord(0, 1, 0, 1)
    f.tex:SetTexture(FLAT)
    return f
end

creators.bar = function(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.wtype = "bar"
    f.border = NewBorder(f)
    f.bg = f:CreateTexture(nil, "BORDER")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 0.5)
    f.bar = CreateFrame("StatusBar", nil, f)
    f.bar:SetAllPoints()
    f.bar:SetStatusBarTexture(FLAT)
    f.bar:SetMinMaxValues(0, 1)
    f.top = NewTop(f, f.bar)
    f.timerText = f.top:CreateFontString(nil, "OVERLAY")
    f.count = f.top:CreateFontString(nil, "OVERLAY")
    f:Hide()
    return f
end

-- Incoming heal square. The amount is secret: only a bar can take it. Two
-- bars from 0 to 1 (the border behind, the color in front): any heal fills
-- them, none leaves them empty, so the border only shows with the color.
creators.fill = function(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.wtype = "fill"
    f.edge = CreateFrame("StatusBar", nil, f)
    f.edge:SetStatusBarTexture(FLAT)
    f.edge:SetMinMaxValues(0, 1)
    f.bar = CreateFrame("StatusBar", nil, f)
    f.bar:SetAllPoints()
    f.bar:SetStatusBarTexture(FLAT)
    f.bar:SetMinMaxValues(0, 1)
    f.bar:SetFrameLevel(f.edge:GetFrameLevel() + 1)
    f:Hide()
    return f
end

creators.text = function(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.wtype = "text"
    f.top = NewTop(f)
    f.timerText = f.top:CreateFontString(nil, "OVERLAY")
    f.count = f.top:CreateFontString(nil, "OVERLAY")
    f:Hide()
    return f
end

creators.border = function(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.wtype = "border"
    f.edges = NewEdges(f)
    f.typeIcon = f:CreateTexture(nil, "OVERLAY", nil, 7)
    f:Hide()
    return f
end

creators.overlay = function(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.wtype = "overlay"
    f.tint = CreateFrame("Frame", nil, f)
    f.tint:SetAllPoints()
    f.tex = f.tint:CreateTexture(nil, "OVERLAY")
    f.tex:SetAllPoints()
    f.typeIcon = f:CreateTexture(nil, "OVERLAY", nil, 7)
    f:Hide()
    return f
end

local function GrowOffset(cfg, i)
    local step
    if cfg.grow == "UP" or cfg.grow == "DOWN" then step = cfg.height + cfg.spacing
    else step = cfg.width + cfg.spacing end
    local n = (i - 1) * step
    if cfg.grow == "LEFT" then return -n, 0
    elseif cfg.grow == "UP" then return 0, n
    elseif cfg.grow == "DOWN" then return 0, -n end
    return n, 0
end

-- Style of an own icon or square (the same as its native button)
local function StyleIconWidget(f, cfg)
    StyleBorder(f.border, cfg)
    if f.wtype == "icon" then IconCoords(f.tex, cfg, f:GetSize()) end
    StyleSweep(f.cd, f.drain, cfg, f:GetHeight())
    f.swipeOn = cfg.swipe ~= false and ClockSweep(cfg)
    f.cd:SetDrawSwipe(f.swipeOn)
    f.drainOn = cfg.swipe ~= false and not ClockSweep(cfg)
    StyleTimer(f.timerText, cfg, f)
    StyleCount(f.count, cfg, f)
    if f.wtype == "square" then
        local c = cfg.color
        f.tex:SetVertexColor(c.r, c.g, c.b, c.a or 1)
    end
end

local function LayoutWidget(w, cfg, b)
    w.previewClass, w.previewIsPet = b.testClass, b.testIndex and b.isPet or nil
    w:ClearAllPoints()
    local t = w.wtype
    if t == "border" then
        local th = math.max(1, cfg.width or 2)
        if cfg.borderInside then
            w:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
            w:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
        else
            w:SetPoint("TOPLEFT", b, "TOPLEFT", -th + 1, th - 1)
            w:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", th - 1, -th + 1)
        end
        PlaceEdges(w.edges, th)
        PlaceTypeIcon(w.typeIcon, cfg, w)
        return
    elseif t == "overlay" then
        w:SetAllPoints(b.health)
        w.tint:SetAlpha(cfg.overlayAlpha or 0.6)
        w.tex:SetTexture(ns.DispelTintAsset(cfg.tintShape))
        PlaceTypeIcon(w.typeIcon, cfg, w)
        return
    end

    w:SetPoint(cfg.point, ns.PointAnchor(b, cfg.point), cfg.point, cfg.x, cfg.y)
    if t == "text" then
        local size = TextCfg(cfg).size or 9
        w:SetSize(math.max(10, size * 2.5), size + 2)
        StyleMainText(w.timerText, cfg, w)
        StyleSideCount(w.count, cfg, w.timerText)
        return
    end
    w:SetSize(cfg.width, cfg.height)
    -- span a whole side of the frame (like the threat line)
    if t == "bar" and (cfg.span == "width" or cfg.span == "height") then
        local LY = ns.P.layout
        local fw, fh = LY.width, LY.height
        if b.isPet then fw, fh = ns.PetSize() end
        if cfg.span == "width" then w:SetWidth(math.max(1, fw - 2)) else w:SetHeight(math.max(1, fh - 2)) end
    end
    if t == "fill" then
        local s = math.max(1, cfg.borderSize or 1)
        w.edge:ClearAllPoints()
        w.edge:SetPoint("TOPLEFT", -s, s)
        w.edge:SetPoint("BOTTOMRIGHT", s, -s)
        w.edge:SetStatusBarColor(BorderColor(cfg))
        w.edge:SetShown(cfg.showBorder ~= false)
        local c = cfg.color
        w.bar:SetStatusBarColor(c.r, c.g, c.b, c.a or 1)
        return
    end
    if t == "bar" then
        StyleBorder(w.border, cfg)
        w.bar:SetOrientation(cfg.barOrient == "VERTICAL" and "VERTICAL" or "HORIZONTAL")
        w.bar:SetReverseFill(cfg.barReverse and true or false)
        local c = cfg.color
        w.bar:SetStatusBarColor(c.r, c.g, c.b, c.a or 1)
        -- shields / heals: no background, so it is invisible when empty
        w.bg:SetShown(not UnitMeasure(cfg))
        StyleTimer(w.timerText, cfg, w)
        StyleCount(w.count, cfg, w)
    elseif t == "icons" then
        for i = 1, math.max(cfg.max, #w.icons) do
            local icon = w.icons[i]
            if not icon and i <= cfg.max then
                icon = NewIcon(w)
                w.icons[i] = icon
            end
            if icon then
                icon:ClearAllPoints()
                local x, y = GrowOffset(cfg, i)
                icon:SetPoint(cfg.point, w, cfg.point, x, y)
                icon:SetSize(cfg.width, cfg.height)
                icon.previewClass, icon.previewIsPet = w.previewClass, w.previewIsPet
                StyleIconWidget(icon, cfg)
                icon:Hide()
            end
        end
    else
        StyleIconWidget(w, cfg)
    end
end

-------------------------------------------------------------------------------
-- Private auras: one empty slot frame per aura (1st, 2nd...), laid out like
-- the icons. The game shows the unit's Nth private aura in the Nth slot.
-------------------------------------------------------------------------------
local function ClearPrivateAnchors(p)
    for _, slot in ipairs(p.slots) do
        if slot.anchorID then
            if RemovePrivateAuraAnchor then pcall(RemovePrivateAuraAnchor, slot.anchorID) end
            slot.anchorID = nil
        end
    end
    p.unit = nil
end

-- The slots follow the button's unit (nil: none)
local function SetPrivateUnit(w, unit)
    local p = w.priv
    if not p or not p.active or p.unit == unit then return end
    ClearPrivateAnchors(p)
    p.unit = unit
    if not unit or not AddPrivateAuraAnchor then return end
    local cfg = p.cfg
    for i = 1, cfg.max do
        local slot = p.slots[i]
        local ok, id = pcall(AddPrivateAuraAnchor, {
            unitToken = unit,
            auraIndex = i,
            parent = slot,
            showCooldownFrame = cfg.swipe ~= false,
            showCooldownEdge = false,
            showCountdownNumbers = cfg.timer and true or false,
            showDispelIcon = false,
            isContainer = false,
            iconInfo = {
                iconAnchor = { point = "CENTER", relativeTo = slot, relativePoint = "CENTER",
                    offsetX = 0, offsetY = 0 },
                iconWidth = cfg.width,
                iconHeight = cfg.height,
                -- without it the game leaves the debuff border at 40x40;
                -- same ratio as the raid frames (11 px icon at scale 1)
                borderScale = cfg.width / 11,
            },
        })
        if ok then slot.anchorID = id end
    end
end

-- The widget goes back to the pool: its slots stop showing auras
local function ReleasePrivate(w)
    local p = w.priv
    if not p then return end
    ClearPrivateAnchors(p)
    for _, slot in ipairs(p.slots) do slot:Hide() end
    p.active, p.cfg = false, nil
end

-- Out of combat (when applying the profile): places the slots and anchors them
local function AttachPrivate(b, w, cfg)
    if b.testIndex or not Private(cfg) then return end
    local p = w.priv
    if not p then
        p = { slots = {} }
        w.priv = p
    end
    for i = 1, math.max(cfg.max, #p.slots) do
        local slot = p.slots[i]
        if not slot and i <= cfg.max then
            slot = CreateFrame("Frame", nil, w:GetParent())
            p.slots[i] = slot
        end
        if slot then
            slot:ClearAllPoints()
            local x, y = GrowOffset(cfg, i)
            slot:SetPoint(cfg.point, w, cfg.point, x, y)
            slot:SetSize(cfg.width, cfg.height)
            slot:SetFrameLevel(w:GetFrameLevel())
            slot:SetShown(i <= cfg.max)
        end
    end
    p.cfg, p.active = cfg, true
    SetPrivateUnit(w, b.unit)
end

local function HideWidget(w)
    if not w then return end
    for _, ic in ipairs(w.icons or {}) do ic:Hide() end
    if w.tex and w.tex.SetDesaturated then w.tex:SetDesaturated(false) end
    w:Hide()
end

-- Creates/reuses the widgets and containers of every indicator of a
-- button. Called out of combat (when applying the profile).
function ns.BuildIndicators(b)
    b.ind = b.ind or {}
    b.pool = b.pool or {}
    for _, w in pairs(b.ind) do
        HideWidget(w)
        if w.native then w.native:Hide() end
        ReleasePrivate(w)
        local p = b.pool[w.wtype]
        if not p then p = {} b.pool[w.wtype] = p end
        table.insert(p, w)
    end
    wipe(b.ind)
    for _, c in ipairs(ns.compiled) do
        local cfg = c.cfg
        local wt = WidgetType(cfg)
        local p = b.pool[wt]
        local w
        -- prefer the one this same indicator already had (keeps its container)
        for i = #(p or {}), 1, -1 do
            if p[i].cfgRef == cfg then w = table.remove(p, i) break end
        end
        w = w or (p and table.remove(p))
        if not w then
            w = creators[wt]((wt == "border") and b or b.overlay)
        end
        w.cfgRef = cfg
        LayoutWidget(w, cfg, b)
        -- drawing order = list order, like layers: the higher row, in front
        local layer = #ns.P.indicators - c.index
        w:SetFrameLevel(b.overlay:GetFrameLevel() + (wt == "border" and 1 or (3 + layer * 3)))
        b.ind[c.index] = w
        AttachNative(b, w, cfg)
        AttachPrivate(b, w, cfg)
    end
    -- the leftover ones are no longer used: their containers, without a unit
    for _, p in pairs(b.pool) do
        for _, w in ipairs(p) do
            if w.native then
                w.native:SetUnit("none")
                w.native, w.nativeKey, w.nativeUnit = nil, nil, nil
            end
            w.cfgRef = nil
        end
    end
    -- own strips: their place depends on the others and on the mana bar
    if ns.AnchorHealth then ns.AnchorHealth(b, b.powerShown) end
end

-- The button's unit changed: the containers and private aura slots follow the new one
function ns.SetIndicatorsUnit(b, unit)
    for _, w in pairs(b.ind or {}) do
        if w.native then
            w.native:Hide()
            w.native:SetUnit(unit or "none")
            w.nativeUnit = unit
        end
        SetPrivateUnit(w, unit)
    end
end

-------------------------------------------------------------------------------
-- Paint sample auras (test mode) and "Missing" on the own widget
-------------------------------------------------------------------------------
local function FormatTime(t)
    if t >= 60 then return ("%dm"):format(math.ceil(t / 60)) end
    if t >= 3 then return ("%d"):format(math.ceil(t)) end
    return ("%.1f"):format(t)
end

-- Class color for the time and stack texts
local function ColorTexts(w, cfg)
    if w.wtype == "text" then return end
    local tt, st = TextCfg(cfg)
    local r, g, b
    if tt.colorMode == "class" or st.colorMode == "class" then
        r, g, b = ns.ClassColorOf(nil, w.previewClass, w.previewIsPet)
    end
    ns.ColorText(w.timerText, tt, r, g, b)
    ns.ColorText(w.count, st, r, g, b)
end

local function PaintFrame(w, cfg, kind)
    local r, g, b = FrameColor(cfg, kind)
    if w.wtype == "overlay" then
        w.tex:SetVertexColor(r, g, b, 1)
    else
        for _, tex in pairs(w.edges) do tex:SetVertexColor(r, g, b, 1) end
    end
    local file = Typed(cfg) and cfg.typeIcon and kind and ns.DISPEL_ICONS[kind]
    if file and not w.typeIcon:SetAtlas(file) then w.typeIcon:SetTexture(file) end
    w.typeIcon:SetShown(file and true or false)
    w:Show()
end

local function PaintText(w, cfg, a)
    local show = cfg.textShow or "time"
    local fs = w.timerText
    if show == "time" then
        fs:SetText(FormatTime(a.expirationTime - GetTime()))
    elseif show == "custom" then
        fs:SetText(cfg.customText or "")
    elseif show == "name" then
        fs:SetText(a.spellId and ns.GetSpellName(a.spellId) or "")
    elseif show == "stacks" then
        fs:SetText(a.applications > 0 and a.applications or "")
    elseif show == "caster" then
        fs:SetText(UnitName("player") or "")
    end
    w.count:SetText((cfg.stacks and show ~= "stacks" and a.applications > 1) and a.applications or "")
    w:Show()
end

-- a: { icon, duration, expirationTime, applications, dispelName, spellId }
local function PaintAura(w, cfg, a)
    local wt = w.wtype
    if wt == "border" or wt == "overlay" then return PaintFrame(w, cfg, a.dispelName) end
    if wt == "text" then return PaintText(w, cfg, a) end
    local remain = a.expirationTime - GetTime()
    if wt == "icon" then
        w.tex:SetTexture(a.icon)
        w.tex:SetDesaturated(false)
        -- by type: the type color, or the "No type" one (Colors page)
        local r, g, b
        if Typed(cfg) and cfg.dispelColor then
            r, g, b = ns.DispelColor(a.dispelName or "none")
            if not r then r, g, b = ns.DispelColor("none") end
        end
        if r then w.border:SetColorTexture(r, g, b, 1) else w.border:SetColorTexture(BorderColor(cfg)) end
    end
    if wt == "bar" then
        if cfg.barMeasure == "stacks" then
            w.bar:SetMinMaxValues(0, math.max(1, cfg.barMaxStacks or 5))
            w.bar:SetValue(a.applications)
        else
            w.bar:SetMinMaxValues(0, 1)
            w.bar:SetValue(remain / a.duration)
        end
    else
        if w.swipeOn then w.cd:SetCooldown(a.expirationTime - a.duration, a.duration) else w.cd:Clear() end
        w.drain:SetValue(1 - remain / a.duration)
        w.drain:SetShown(w.drainOn)
    end
    ColorTexts(w, cfg)
    w.timerText:SetText(cfg.timer and FormatTime(remain) or "")
    w.count:SetText((cfg.stacks and a.applications > 1) and a.applications or "")
    w:Show()
end

-- "Missing": the widget is shown steady, without time
local function ShowMissing(w, cfg)
    local wt = w.wtype
    if wt == "border" or wt == "overlay" then return PaintFrame(w, cfg, nil) end
    if wt == "icons" then
        for i, ic in ipairs(w.icons) do
            if i == 1 then ShowMissing(ic, cfg) else ic:Hide() end
        end
        w:Show()
        return
    end
    local key = ns.ActiveSpells(cfg)[1] or cfg.spells[1]
    if wt == "text" then
        local show = cfg.textShow or "time"
        if show == "custom" and (cfg.customText or "") ~= "" then
            w.timerText:SetText(cfg.customText)
        elseif show == "name" then
            w.timerText:SetText((ns.SpellKeyInfo(key)) or "!")
        else
            w.timerText:SetText("!")
        end
        w.count:SetText("")
        w:Show()
        return
    end
    if wt == "icon" then
        local _, icon = ns.SpellKeyInfo(key)
        w.tex:SetTexture(icon or ns.QUESTION_ICON)
        w.tex:SetDesaturated(true)
        w.border:SetColorTexture(BorderColor(cfg))
    elseif wt == "bar" then
        w.bar:SetMinMaxValues(0, 1)
        w.bar:SetValue(1)
    end
    if w.cd then w.cd:Clear() end
    if w.drain then w.drain:Hide() end
    w.timerText:SetText("")
    w.count:SetText("")
    w:Show()
end

local function PaintIcons(w, cfg, list)
    for i, ic in ipairs(w.icons) do
        local a = list[i]
        if a and i <= cfg.max then PaintAura(ic, cfg, a) else ic:Hide() end
    end
    w:SetShown(#list > 0)
end

-------------------------------------------------------------------------------
-- Update
-------------------------------------------------------------------------------
-- Shield or incoming heal bar (unit data)
local function ShowUnitBar(w, unit, cfg)
    local max = UnitHealthMax(unit)
    local value
    if cfg.barMeasure == "absorb" then value = UnitGetTotalAbsorbs and UnitGetTotalAbsorbs(unit)
    else value = UnitGetIncomingHeals and UnitGetIncomingHeals(unit) end
    w.bar:SetMinMaxValues(0, S(max) and max or (max or 0))
    w.bar:SetValue(S(value) and value or (value or 0))
    w.timerText:SetText("")
    w.count:SetText("")
    w:Show()
end

-- Incoming heal square: full with any heal being cast, empty without
local function ShowHealSquare(w, unit)
    local v = UnitGetIncomingHeals and UnitGetIncomingHeals(unit)
    if not S(v) then v = v or 0 end
    w.edge:SetValue(v)
    w.bar:SetValue(v)
    w:Show()
end

-- Enemies the game gives a unit's threat on: the nameplates, and the
-- bosses without one (nameplates off or out of their range)
local enemies = {}
local PLATE_UNITS, BOSS_UNITS = {}, {}
for i = 1, 40 do PLATE_UNITS[i] = "nameplate" .. i end
for i = 1, MAX_BOSS_FRAMES or 5 do BOSS_UNITS[i] = "boss" .. i end

local function CollectEnemies()
    wipe(enemies)
    local plates = 0
    for _, u in ipairs(PLATE_UNITS) do
        if UnitExists(u) then
            plates = plates + 1
            enemies[plates] = u
        end
    end
    for _, u in ipairs(BOSS_UNITS) do
        if UnitExists(u) then
            local dup = false
            for k = 1, plates do
                local ok, same = pcall(UnitIsUnit, u, enemies[k])
                -- the game does not say: it counts with its nameplate
                if not ok or S(same) or same then dup = true break end
            end
            if not dup then enemies[#enemies + 1] = u end
        end
    end
end

-- How many of them the unit is tanking (it has their aggro)
local function ThreatCount(unit)
    local n = 0
    for _, e in ipairs(enemies) do
        local st = R(UnitThreatSituation(unit, e))
        if st and st >= 2 then n = n + 1 end
    end
    return n
end

local function ShowThreatSquare(w, n)
    if n > 0 then
        w.cd:Clear()
        w.drain:Hide()
        w.count:SetText(n)
        w:Show()
    else
        HideWidget(w)
    end
end

-- After a change of shields, incoming heals or max health
function ns.UpdateUnitBars(b)
    local unit = b.unit
    if not unit or not b.ind then return end
    local inCombat = InCombatLockdown()
    for _, c in ipairs(ns.compiled) do
        local w = b.ind[c.index]
        local heal = c.kind == "heal"
        if w and (heal or UnitMeasure(c.cfg)) then
            if c.cfg.onlyOOC and inCombat then HideWidget(w)
            elseif heal then ShowHealSquare(w, unit)
            else ShowUnitBar(w, unit, c.cfg) end
        end
    end
end

-- Threat squares of every frame. Threat changes come in bursts (one event
-- per enemy and per player): they are gathered and counted at most five
-- times per second.
local threatDirty, threatElapsed = true, 0

local threatList = {}
local function UpdateThreatSquares()
    local list = threatList
    wipe(list)
    for _, c in ipairs(ns.compiled) do
        if c.kind == "threat" then list[#list + 1] = c end
    end
    if #list == 0 then return end
    CollectEnemies()
    local inCombat = InCombatLockdown()
    for _, b in ipairs(ns.buttons) do
        if b.unit and b.ind and b:IsVisible() then
            local n = #enemies > 0 and ThreatCount(b.unit) or 0
            for _, c in ipairs(list) do
                local w = b.ind[c.index]
                if w then
                    if c.cfg.onlyOOC and inCombat then HideWidget(w) else ShowThreatSquare(w, n) end
                end
            end
        end
    end
end

local threatFrame = CreateFrame("Frame")
for _, e in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE",
    "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "INSTANCE_ENCOUNTER_ENGAGE_UNIT",
    "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }) do
    pcall(threatFrame.RegisterEvent, threatFrame, e)
end
threatFrame:SetScript("OnEvent", function() threatDirty = true end)
threatFrame:SetScript("OnUpdate", function(_, elapsed)
    threatElapsed = threatElapsed + elapsed
    if not threatDirty or threatElapsed < 0.2 then return end
    threatElapsed, threatDirty = 0, false
    if ns.P and ns.header then UpdateThreatSquares() end
end)

-- Does it have any of the buffs? true / false, or nil if the game does not tell
local function HasAura(unit, cfg, byID)
    if not GetAuraDataByIndex then return nil end
    local filter = "HELPFUL" .. ((cfg.mine and not cfg.others) and "|PLAYER" or "")
    for i = 1, 40 do
        local ok, a = pcall(GetAuraDataByIndex, unit, i, filter)
        if not ok then return nil end
        if not a then return false end
        local id = a.spellId
        if S(id) then return nil end
        if byID[id] then
            if not cfg.others then return true end
            local src = R(a.sourceUnit)
            if src ~= "player" and src ~= "pet" then return true end
        end
    end
    return nil
end

function ns.UpdateAuras(b)
    local unit = b.unit
    if not unit or not b.ind then return end
    local inCombat = InCombatLockdown()
    for _, c in ipairs(ns.compiled) do
        local cfg, w = c.cfg, b.ind[c.index]
        if not w then
            -- nothing
        elseif w.native then
            w:Hide()
            if w.nativeUnit ~= unit then
                w.native:SetUnit(unit)
                w.nativeUnit = unit
            end
            w.native:SetShown(not (cfg.onlyOOC and inCombat))
        elseif Private(cfg) then
            HideWidget(w)
            SetPrivateUnit(w, unit)
        elseif UnitMeasure(cfg) then
            if cfg.onlyOOC and inCombat then HideWidget(w) else ShowUnitBar(w, unit, cfg) end
        elseif c.kind == "heal" then
            if cfg.onlyOOC and inCombat then HideWidget(w) else ShowHealSquare(w, unit) end
        elseif c.kind == "threat" then
            -- counted for every frame at once (it reads every enemy): soon
            threatDirty = true
        elseif Missing(cfg) and not inCombat and HasAura(unit, cfg, c.byID) == false then
            ShowMissing(w, cfg)
        else
            HideWidget(w)
        end
    end
end

-------------------------------------------------------------------------------
-- Fake data for test mode and the options preview
-------------------------------------------------------------------------------
function ns.TestAuras(b, i, all)
    if not b.ind then return end
    local now = GetTime()
    for _, c in ipairs(ns.compiled) do
        local cfg, w = c.cfg, b.ind[c.index]
        if w then
            w.previewClass, w.previewIsPet = b.testClass, b.isPet
            for _, icon in ipairs(w.icons or {}) do
                icon.previewClass, icon.previewIsPet = b.testClass, b.isPet
            end
            -- sample type: one of the checked ones
            local kind
            if cfg.kind == "aura" and Typed(cfg) then
                for _, k in ipairs(DISPEL_KINDS) do
                    if cfg.dispelTypes[k] then kind = k break end
                end
            end
            local function Fake(key, n, dispel)
                local _, icon = ns.SpellKeyInfo(key)
                local dur = 15 + (i * 7 + n * 5) % 30
                return { icon = icon or 136207, duration = dur, expirationTime = now + dur * (0.3 + ((i + n) % 7) / 10),
                    applications = (n == 2) and 3 or 0, dispelName = dispel,
                    spellId = key ~= nil and ns.KeyIDs(key)[1] or nil }
            end
            HideWidget(w)
            -- all: the Indicators preview shows the indicator being edited
            -- (b.previewOnly) or, otherwise, all of them at once
            local focus = all
            -- test mode with "Indicators" off in the Preview: none
            local off = not all and ns.db.preview and ns.db.preview.indicators == false
            local skip = off or (b.previewOnly and c.index ~= b.previewOnly)
                or (cfg.kind == "aura" and Typed(cfg) and not kind)
            if skip then
                -- nothing
            elseif c.kind == "heal" then
                -- follows "Incoming heals" of the Preview, like the heal bar
                local on = focus or ((ns.db.preview or {}).heals ~= false and i % 4 == 2)
                w.edge:SetValue(on and 1 or 0)
                w.bar:SetValue(on and 1 or 0)
                w:Show()
            elseif c.kind == "threat" then
                -- follows "Threat" of the Preview: the first frame (as the
                -- threat border) with several enemies, a few others with one
                if focus or ((ns.db.preview or {}).threat ~= false and (i == 1 or i % 7 == 5)) then
                    ColorTexts(w, cfg)
                    w.timerText:SetText("")
                    ShowThreatSquare(w, (i == 1 or focus) and 3 or 1)
                end
            elseif UnitMeasure(cfg) then
                w.bar:SetMinMaxValues(0, 100)
                w.bar:SetValue((i % 3 == 0 or focus) and (15 + (i * 13) % 40) or 0)
                w:Show()
            elseif Missing(cfg) then
                if i % 4 == 1 or (focus and i % 3 == 1) then ShowMissing(w, cfg) end
            elseif cfg.kind == "aura" then
                if (i + c.index) % 3 ~= 0 or (focus and i % 2 == 1) then
                    local spells = ns.ActiveSpells(cfg)
                    local first = spells[1] or cfg.spells[1]
                    if w.wtype == "icons" then
                        local list = {}
                        for n = 1, math.min(cfg.max, math.max(1, #spells)) do
                            list[n] = Fake(spells[n] or first, n)
                        end
                        PaintIcons(w, cfg, list)
                    elseif w.wtype == "border" or w.wtype == "overlay" then
                        -- on a few frames, so it does not cover the whole test mode
                        if i % 6 == 4 or focus then PaintAura(w, cfg, Fake(first, 1, kind)) end
                    else
                        PaintAura(w, cfg, Fake(first, 1, kind))
                    end
                end
            elseif cfg.kind == "raiddebuff" then
                if i % 5 == 2 or (focus and i % 3 == 1) then PaintAura(w, cfg, Fake(20475, 1, "Magic")) end
            elseif cfg.kind == "debuffs" then
                local n = i % 3
                if focus and n == 0 then n = 1 end
                if all then n = cfg.max end
                local list = {}
                for k = 1, math.min(cfg.max, n) do
                    list[k] = Fake(nil, k, k == 1 and "Poison" or nil)
                    list[k].icon = (k == 1) and 136016 or 136207
                end
                PaintIcons(w, cfg, list)
            elseif Private(cfg) then
                if i % 6 == 3 or focus then
                    local list = {}
                    for k = 1, focus and cfg.max or 1 do
                        list[k] = Fake(nil, k)
                        list[k].applications = 0
                    end
                    PaintIcons(w, cfg, list)
                end
            end
        end
    end
end
