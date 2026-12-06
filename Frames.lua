-------------------------------------------------------------------------------
-- Tile - Frames (secure headers, buttons, updates, test mode)
-------------------------------------------------------------------------------

local _, ns = ...
local L = ns.L
local S, R, AnyS = ns.S, ns.R, ns.AnyS

local FLAT = "Interface\\Buttons\\WHITE8X8"

ns.buttons = {}
local testButtons = {}

local UNIT_EVENTS = {
    "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED",
    "UNIT_AURA", "UNIT_CONNECTION", "UNIT_NAME_UPDATE", "UNIT_FLAGS",
    "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UNIT_THREAT_SITUATION_UPDATE",
    "INCOMING_RESURRECT_CHANGED", "INCOMING_SUMMON_CHANGED", "PLAYER_FLAGS_CHANGED", "UNIT_FACTION",
}

local function V(v)
    if S(v) then return v end
    return v or 0
end

-------------------------------------------------------------------------------
-- Smooth bar filling: ONLY the client's native animation
-- (StatusBar:SetValue(value, interpolation)). If the client does not have it,
-- the option is unavailable and bars change instantly.
-------------------------------------------------------------------------------
local NATIVE_SMOOTH = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
ns.hasNativeSmooth = NATIVE_SMOOTH ~= nil

local function SetBarValue(bar, v, smooth)
    if smooth and NATIVE_SMOOTH then
        bar:SetValue(v, NATIVE_SMOOTH)
    else
        bar:SetValue(v)
    end
end


-------------------------------------------------------------------------------
-- Pet size: the players' size or their own
function ns.PetSize()
    local P = ns.P
    if P.pets.sameSize then return P.layout.width, P.layout.height end
    return P.pets.width, P.pets.height
end

-- Visuals of a button (real and test ones)
-------------------------------------------------------------------------------
local function NewBar(parent)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture(FLAT)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    return bar
end

-- Status icon: a texture inside its own frame (the box), with an optional
-- background and border. The rest of the code shows and hides the texture;
-- the box follows it so the background and border never stay alone.
local function SyncHolder(tex)
    tex.holder:SetShown(tex:IsShown())
end

local function NewElement(parent)
    local h = CreateFrame("Frame", nil, parent)
    h.bg = h:CreateTexture(nil, "BACKGROUND")
    h.bg:SetAllPoints()
    h.bg:Hide()
    h.edges = {}
    for i = 1, 4 do
        h.edges[i] = h:CreateTexture(nil, "BORDER")
        h.edges[i]:Hide()
    end
    local tex = h:CreateTexture(nil, "OVERLAY")
    tex.holder = h
    hooksecurefunc(tex, "Show", SyncHolder)
    hooksecurefunc(tex, "Hide", SyncHolder)
    hooksecurefunc(tex, "SetShown", SyncHolder)
    return tex
end

function ns.BuildVisuals(b)
    -- nothing behind the bars: a background below 100% opacity shows what is
    -- behind the frame. The border color is only the outline of each bar (below).
    b.health = NewBar(b)
    b.health.bg = b.health:CreateTexture(nil, "BACKGROUND")
    b.health.bg:SetAllPoints()
    if b.health.SetClipsChildren then b.health:SetClipsChildren(true) end

    b.pred = NewBar(b.health)
    b.pred:SetPoint("TOPLEFT", b.health:GetStatusBarTexture(), "TOPRIGHT")
    b.pred:SetPoint("BOTTOMLEFT", b.health:GetStatusBarTexture(), "BOTTOMRIGHT")

    b.absorb = NewBar(b.health)
    b.absorb:SetPoint("TOPLEFT", b.pred:GetStatusBarTexture(), "TOPRIGHT")
    b.absorb:SetPoint("BOTTOMLEFT", b.pred:GetStatusBarTexture(), "BOTTOMRIGHT")

    b.power = NewBar(b)
    b.power.bg = b.power:CreateTexture(nil, "BACKGROUND")
    b.power.bg:SetAllPoints()
    b.power.bg:SetColorTexture(0, 0, 0, 0.8)

    -- border color: a 1 px outline around the health bar and one around the
    -- resource bar (together they also fill the gap between both)
    local function Outline(bar)
        local o = CreateFrame("Frame", nil, b, "BackdropTemplate")
        o:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 1)
        o:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
        o:SetBackdrop({ edgeFile = FLAT, edgeSize = 1 })
        return o
    end
    b.healthEdge = Outline(b.health)
    b.powerEdge = Outline(b.power)

    local overlay = CreateFrame("Frame", nil, b)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(b.health:GetFrameLevel() + 5)
    b.overlay = overlay

    b.name = overlay:CreateFontString(nil, "OVERLAY")
    b.name:SetWordWrap(false)
    b.status = overlay:CreateFontString(nil, "OVERLAY")
    b.hpText = overlay:CreateFontString(nil, "OVERLAY")

    b.role = NewElement(overlay)
    b.leader = NewElement(overlay)
    b.raidIcon = NewElement(overlay)
    b.raidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    b.ready = NewElement(overlay)
    b.ready:Hide()
    -- layer for the status icons that go above the indicators
    b.topLayer = CreateFrame("Frame", nil, b)
    b.topLayer:SetAllPoints()
    b.topLayer:SetFrameLevel(overlay:GetFrameLevel() + 250)

    b.hl = CreateFrame("Frame", nil, b, "BackdropTemplate")
    b.hl:SetAllPoints()
    b.hl:SetBackdrop({ edgeFile = FLAT, edgeSize = 1 })
    b.hl:SetFrameLevel(overlay:GetFrameLevel() + 2)
    b.hl:SetAlpha(0)

    -- hover border: above the target one so both read when they coincide
    b.hover = CreateFrame("Frame", nil, b, "BackdropTemplate")
    b.hover:SetAllPoints()
    b.hover:SetBackdrop({ edgeFile = FLAT, edgeSize = 1 })
    b.hover:SetFrameLevel(overlay:GetFrameLevel() + 3)
    b.hover:SetAlpha(0)

    -- threat border: the whole frame, like the target and hover ones (below
    -- them, so they read on top when they coincide)
    b.aggro = CreateFrame("Frame", nil, b, "BackdropTemplate")
    b.aggro:SetAllPoints()
    b.aggro:SetBackdrop({ edgeFile = FLAT, edgeSize = 1 })
    b.aggro:SetFrameLevel(overlay:GetFrameLevel() + 1)
    b.aggro:Hide()

    -- the frame above the resource bar and the bottom strips: what the
    -- bottom positions (Bottom, Bottom left, Bottom right) are measured from
    b.area = CreateFrame("Frame", nil, b)
    b.area:SetAllPoints()

    b.ind, b.pool = {}, {}
end

-- What a position is measured from: the bottom ones sit above the resource
-- bar (and the bottom strips); the rest, on the whole frame
function ns.PointAnchor(b, point)
    if point and point:find("BOTTOM") and b.area then return b.area end
    return b
end

-- One shared font per frame text (name, status, health). Every frame's text
-- inherits it, so frames created later (on joining a group) use a font that
-- is already loaded, and a font change reaches every frame at once.
local TEXT_FONTS = {
    name = CreateFont("TileNameFont"),
    status = CreateFont("TileStatusFont"),
    health = CreateFont("TileHealthFont"),
}

function ns.ApplyTextFonts()
    local T = ns.P.texts
    for key, fontObject in pairs(TEXT_FONTS) do
        local font, outline = ns.FontOf(T[key])
        ns.SetFont(fontObject, font, T[key].size or 10, outline)
    end
end

local function PlaceText(fs, t, b, key)
    fs:SetFontObject(TEXT_FONTS[key])
    ns.AnchorText(fs, t, ns.PointAnchor(b, t.point))
    fs:SetShown(t.show)
end

-- Places a status icon: layer (priority), position, size, background and border.
-- The box grows by "pad" around the icon; the border goes outside the box.
local function PlaceElement(tex, e, b)
    local h = tex.holder
    local layer = e.onTop and b.topLayer or b.overlay
    h:SetParent(layer)
    h:SetFrameLevel(layer:GetFrameLevel())
    local pad = (e.bg or e.border) and (e.pad or 0) or 0
    local s = e.size + pad * 2
    h:ClearAllPoints()
    h:SetPoint(e.point, ns.PointAnchor(b, e.point), e.point, e.x, e.y)
    h:SetSize(s, s)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", pad, -pad)
    tex:SetPoint("BOTTOMRIGHT", -pad, pad)

    local c = e.bgColor
    h.bg:SetColorTexture(c.r, c.g, c.b, c.a or 1)
    h.bg:SetShown(e.bg and true or false)

    local t, bc = math.max(1, e.borderSize or 1), e.borderColor
    local E = h.edges
    E[1]:SetPoint("TOPLEFT", -t, t)          E[1]:SetPoint("TOPRIGHT", t, t)          E[1]:SetHeight(t)
    E[2]:SetPoint("BOTTOMLEFT", -t, -t)      E[2]:SetPoint("BOTTOMRIGHT", t, -t)      E[2]:SetHeight(t)
    E[3]:SetPoint("TOPLEFT", -t, 0)          E[3]:SetPoint("BOTTOMLEFT", -t, 0)       E[3]:SetWidth(t)
    E[4]:SetPoint("TOPRIGHT", t, 0)          E[4]:SetPoint("BOTTOMRIGHT", t, 0)       E[4]:SetWidth(t)
    for i = 1, 4 do
        E[i]:SetColorTexture(bc.r, bc.g, bc.b, bc.a or 1)
        E[i]:SetShown(e.border and true or false)
    end
end

-- Fits the health bar depending on whether there is a mana bar
-- Bar indicators with their own strip (like the mana bar): each one takes a
-- strip of the frame on its side and the health bar shrinks to make room.
-- Top/bottom use their height; left/right, their width. They stack in list
-- order; at the bottom, above the mana bar.
local STRIP_SIDE = { stripTop = "top", stripBottom = "bottom", stripLeft = "left", stripRight = "right" }
ns.STRIP_SIDE = STRIP_SIDE

local function PlaceStrips(b, bottomStart)
    local ins = { top = 0, bottom = bottomStart, left = 0, right = 0 }
    local list = ns.P.indicators
    -- horizontal ones first (they cross the whole width), then the vertical ones
    for pass = 1, 2 do
        for i, cfg in ipairs(list) do
            local side = cfg.enabled and cfg.type == "bar" and cfg.kind == "aura" and STRIP_SIDE[cfg.span]
            local horiz = side == "top" or side == "bottom"
            if side and ((pass == 1) == horiz) then
                local size = math.max(1, horiz and cfg.height or cfg.width)
                local w = b.ind and b.ind[i]
                if w then
                    w:ClearAllPoints()
                    if side == "top" then
                        w:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1 - ins.top)
                        w:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -1 - ins.top)
                        w:SetHeight(size)
                    elseif side == "bottom" then
                        w:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1 + ins.bottom)
                        w:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1 + ins.bottom)
                        w:SetHeight(size)
                    elseif side == "left" then
                        w:SetPoint("TOPLEFT", b, "TOPLEFT", 1 + ins.left, -1 - ins.top)
                        w:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1 + ins.left, 1 + ins.bottom)
                        w:SetWidth(size)
                    else
                        w:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1 - ins.right, -1 - ins.top)
                        w:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1 - ins.right, 1 + ins.bottom)
                        w:SetWidth(size)
                    end
                end
                ins[side] = ins[side] + size + 1
            end
        end
    end
    return ins
end

local function AnchorHealth(b, powerShown)
    local P = ns.P
    local powerH = powerShown and P.bars.powerHeight or 0
    local ins = PlaceStrips(b, powerH > 0 and powerH + 1 or 0)
    b.health:ClearAllPoints()
    b.health:SetPoint("TOPLEFT", 1 + ins.left, -1 - ins.top)
    b.health:SetPoint("BOTTOMRIGHT", -1 - ins.right, 1 + ins.bottom)
    -- incoming heals and shields measure the same as health
    local fw = b.isPet and (ns.PetSize()) or P.layout.width
    local hw = math.max(1, fw - 2 - ins.left - ins.right)
    b.pred:SetWidth(hw)
    b.absorb:SetWidth(hw)
    b.power:SetShown(powerH > 0)
    b.powerEdge:SetShown(powerH > 0)
    b.powerShown = powerShown
    b.area:ClearAllPoints()
    b.area:SetPoint("TOPLEFT")
    b.area:SetPoint("BOTTOMRIGHT", 0, ins.bottom)
end
ns.AnchorHealth = AnchorHealth

function ns.LayoutButton(b, isPet)
    local P = ns.P
    local LY, B, T, E = P.layout, P.bars, P.texts, P.elements
    local w = isPet and (ns.PetSize()) or LY.width

    b.isPet = isPet
    local bc = B.borderColor
    b.healthEdge:SetBackdropBorderColor(bc.r, bc.g, bc.b, bc.a or 1)
    b.powerEdge:SetBackdropBorderColor(bc.r, bc.g, bc.b, bc.a or 1)
    ns.SetBarTexture(b.health, B.healthTex)
    ns.SetBgTexture(b.health.bg, B.bgTex)
    ns.SetBarTexture(b.pred, B.healPredTex or B.healthTex)
    ns.SetBarTexture(b.absorb, B.absorbTex or B.healthTex)
    ns.SetBarTexture(b.power, B.powerTex)
    b.power.bg:SetColorTexture(0, 0, 0, B.powerBgAlpha or 0.8)
    local pc, ac = B.healPredColor, B.absorbColor
    b.pred:SetStatusBarColor(pc.r, pc.g, pc.b, pc.a)
    b.absorb:SetStatusBarColor(ac.r, ac.g, ac.b, ac.a)
    b.isPet = isPet
    AnchorHealth(b, B.showPower and not isPet)
    b.power:ClearAllPoints()
    b.power:SetPoint("BOTTOMLEFT", 1, 1)
    b.power:SetPoint("BOTTOMRIGHT", -1, 1)
    b.power:SetHeight(B.powerHeight)

    ns.ApplyTextFonts()
    PlaceText(b.name, T.name, b, "name")
    b.name:SetWidth(math.max(10, w * T.name.width / 100))
    PlaceText(b.status, T.status, b, "status")
    PlaceText(b.hpText, T.health, b, "health")

    PlaceElement(b.role, E.role, b)
    PlaceElement(b.leader, E.leader, b)
    PlaceElement(b.raidIcon, E.raidIcon, b)
    PlaceElement(b.ready, E.ready, b)

    local tc, gc, oc = B.targetColor, B.aggroColor, B.hoverColor
    b.hl:SetBackdropBorderColor(tc.r, tc.g, tc.b, tc.a)
    b.hover:SetBackdropBorderColor(oc.r, oc.g, oc.b, oc.a)
    if not B.hoverHighlight then b.hover:SetAlpha(0) end
    b.aggro:SetBackdropBorderColor(gc.r, gc.g, gc.b, gc.a)

    ns.BuildIndicators(b)
end

-------------------------------------------------------------------------------
-- Updates
-------------------------------------------------------------------------------
local function UnitColor(unit, isPet, testClass)
    local r, g, blue = ns.ClassColorOf(unit, testClass, isPet)
    if r then return r, g, blue end
    return 0.5, 0.5, 0.5
end

local TextColor = ns.ColorText

-- Low -> half -> full health gradient (Colors page) by health percentage (0..1)
local function Gradient(pct)
    pct = math.max(0, math.min(1, pct))
    local G = ns.P.colors.gradient
    local a, b, t = G.low, G.mid, pct * 2
    if pct >= 0.5 then a, b, t = G.mid, G.high, pct * 2 - 1 end
    return a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t
end

-- Readable health percentage, or nil when the game hides it
local function HealthPct(b, testPct)
    if testPct then return testPct end
    if not b.unit then return nil end
    local cur, max = UnitHealth(b.unit), UnitHealthMax(b.unit)
    if AnyS(cur, max) or not max or max <= 0 then return nil end
    return cur / max
end

-- Color of the health bar and its background (the missing health)
-- Color for a mode (class | custom | gradient). Brightness only darkens the
-- class color and the gradient; a hand-picked color is shown as is.
-- If the game hides the health, the gradient uses the class color.
-- Returns r, g, b, a. Used by the health bar, its background and the resource bar.
local function ModeColor(mode, custom, brightness, cr, cg, cb, pct)
    if mode == "custom" then return custom.r, custom.g, custom.b, custom.a or 1 end
    local r, g, bl = cr, cg, cb
    if mode == "gradient" and pct then r, g, bl = Gradient(pct) end
    local k = brightness or 1
    return r * k, g * k, bl * k, 1
end

-- Resource bar: resource color, class color or a chosen one (with brightness)
local function PowerColor(b, pr, pg, pb, testClass)
    local B, O = ns.P.bars, ns.P.offline
    if b.offline and O.power == "custom" then
        local c = O.powerColor
        b.power:SetStatusBarColor(c.r, c.g, c.b, c.a or 1)
        return
    end
    local mode = B.powerColor or "power"
    if mode == "class" then
        local cr, cg, cb = UnitColor(b.unit, b.isPet, testClass)
        b.power:SetStatusBarColor(ModeColor("class", nil, B.powerBrightness, cr, cg, cb))
    else
        b.power:SetStatusBarColor(ModeColor(mode == "custom" and "custom" or "class", B.powerCustom,
            B.powerBrightness, pr, pg, pb))
    end
end

-- Color of the health bar and its background (the missing health): same options
function ns.UpdateBarColor(b, testClass, testPct)
    local B = ns.P.bars
    local cr, cg, cb = UnitColor(b.unit, b.isPet, testClass)
    local pct
    if B.healthColor == "gradient" or B.bgColor == "gradient" then pct = HealthPct(b, testPct) end
    local O = ns.P.offline
    if b.offline and O.health == "custom" then
        local c = O.healthColor
        b.health:SetStatusBarColor(c.r, c.g, c.b, c.a or 1)
    else
        b.health:SetStatusBarColor(ModeColor(B.healthColor, B.customColor, B.healthBrightness, cr, cg, cb, pct))
    end
    local r, g, bl, a = ModeColor(B.bgColor, B.bgCustom, B.bgBrightness, cr, cg, cb, pct)
    local D = ns.P.dead
    if b.dead and D.bg == "custom" then
        local c = D.bgColor
        r, g, bl, a = c.r, c.g, c.b, 1
    elseif b.dead and D.bg == "class" then
        r, g, bl, a = cr, cg, cb, 1
    end
    b.health.bg:SetVertexColor(r, g, bl, 1)
    b.bgColorAlpha = a
    ns.UpdateBgAlpha(b)
end

-- Background opacity: the option (and the custom color's own opacity),
-- dimmed to 40% when the unit is offline (like the real frames); dead and
-- ghost players have their own (Bars, Dead / ghost players).
-- With SetAlpha: the vertex color alpha does not apply to every texture
-- (the game's raid frame atlas ignores it).
function ns.UpdateBgAlpha(b, down)
    if down ~= nil then b.bgDown = down end
    local base = b.dead and ns.P.dead.bgAlpha or ns.P.bars.bgAlpha * (b.bgDown and 0.4 or 1)
    b.health.bg:SetAlpha(base * (b.bgColorAlpha or 1))
end

-- Status text: every state has its own switch and color (ns.STATUS_STATES)
function ns.StatusColor(b, key)
    local s = key and ns.STATUS_STATES[key]
    local c = s and ns.P.texts.status[s.color]
    if c then b.status:SetTextColor(c.r, c.g, c.b, c.a or 1) else b.status:SetTextColor(1, 1, 1, 1) end
end

local SUMMON_TEXT = { [1] = "Summon", [2] = "Summon accepted", [3] = "Summon declined" }

-- Whether each state applies to a unit: its text, or nil
local STATE_TEXT = {
    offline = function(u) return R(UnitIsConnected(u)) == false and L["Offline"] or nil end,
    res = function(u)
        local deadish = R(UnitIsGhost(u)) or R(UnitIsDead(u))
        return deadish and UnitHasIncomingResurrection and R(UnitHasIncomingResurrection(u)) and L["Resurrecting"] or nil
    end,
    ghost = function(u) return R(UnitIsGhost(u)) and L["Ghost"] or nil end,
    dead = function(u) return not R(UnitIsGhost(u)) and R(UnitIsDead(u)) and L["Dead"] or nil end,
    charm = function(u) return UnitIsCharmed and R(UnitIsCharmed(u)) and L["Charmed"] or nil end,
    summon = function(u)
        if not (C_IncomingSummon and C_IncomingSummon.IncomingSummonStatus) then return nil end
        local ok, st = pcall(C_IncomingSummon.IncomingSummonStatus, u)
        st = ok and R(st)
        return st and SUMMON_TEXT[st] and L[SUMMON_TEXT[st]] or nil
    end,
    afk = function(u) return UnitIsAFK and R(UnitIsAFK(u)) and L["AFK"] or nil end,
}

-- What the status text says: text and key (for the color) of the first
-- state turned on that applies, in the profile's order; and whether they
-- are "down" (offline or dead: the background and health text are dimmed,
-- whatever the text shows)
local function StatusOf(u)
    local T = ns.P.texts.status
    local down = R(UnitIsConnected(u)) == false or R(UnitIsGhost(u)) or R(UnitIsDead(u)) or false
    for _, key in ipairs(T.order) do
        if T[ns.STATUS_STATES[key].show] then
            local text = STATE_TEXT[key](u)
            if text then return text, key, down end
        end
    end
    return nil, nil, down
end

function ns.UpdateColors(b, testClass, testPct)
    local T = ns.P.texts
    local r, g, bl = UnitColor(b.unit, b.isPet, testClass)
    ns.UpdateBarColor(b, testClass, testPct)
    local O = ns.P.offline
    if b.offline and O.name == "custom" then
        local c = O.nameColor
        b.name:SetTextColor(c.r, c.g, c.b, c.a or 1)
    elseif b.offline and O.name == "class" then
        b.name:SetTextColor(r, g, bl, 1)
    elseif b.dead and ns.P.dead.name == "custom" then
        local c = ns.P.dead.nameColor
        b.name:SetTextColor(c.r, c.g, c.b, c.a or 1)
    elseif b.dead and ns.P.dead.name == "class" then
        b.name:SetTextColor(r, g, bl, 1)
    else
        TextColor(b.name, T.name, r, g, bl)
    end
    ns.StatusColor(b, b.statusKey)
    TextColor(b.hpText, T.health, r, g, bl)
end

-- Offline or not: when it changes, the colors, the resource bar and the
-- opacity follow (the offline look)
local function SetOffline(b, offline)
    if b.offline == offline then return end
    b.offline = offline
    ns.UpdateColors(b)
    ns.UpdatePower(b)
    ns.UpdateRange(b)
end

-- Dead or ghost (and online): the same, with the dead look
local function SetDead(b, dead)
    if b.dead == dead then return end
    b.dead = dead
    ns.UpdateColors(b)
    ns.UpdateRange(b)
end

local function Abbrev(n)
    if n >= 1000000 then return ("%.1fm"):format(n / 1000000) end
    if n >= 10000 then return ("%dk"):format(n / 1000) end
    if n >= 1000 then return ("%.1fk"):format(n / 1000) end
    return tostring(n)
end

-- Health text with values hidden by the game (without creating functions per call)
local function SecretHealthText(fs, format, u, cur)
    if format == "percent" and UnitHealthPercent and CurveConstants and CurveConstants.ScaleTo100 then
        fs:SetFormattedText("%d%%", UnitHealthPercent(u, false, CurveConstants.ScaleTo100))
    elseif format == "deficit" and UnitHealthMissing and AbbreviateNumbers then
        fs:SetText(AbbreviateNumbers(UnitHealthMissing(u)))
    elseif AbbreviateNumbers then
        fs:SetText(AbbreviateNumbers(cur))
    else
        error(L["not supported"])
    end
end

local function HealthText(b, u, cur, max)
    local t = ns.P.texts.health
    local fs = b.hpText
    if not t.show then fs:SetText("") return end
    if not AnyS(cur, max) then
        if not max or max <= 0 or (t.hideFull and cur >= max) then fs:SetText("") return end
        if t.format == "deficit" then fs:SetText("-" .. Abbrev(max - cur))
        elseif t.format == "percent" then fs:SetText(("%d%%"):format(cur / max * 100))
        elseif t.format == "current" then fs:SetText(Abbrev(cur))
        else fs:SetText(Abbrev(cur) .. "/" .. Abbrev(max)) end
        return
    end
    -- secret values: whatever the client allows, otherwise nothing
    if not pcall(SecretHealthText, fs, t.format, u, cur) then fs:SetText("") end
end

-- Incoming heals and shields. Kept apart from health: so their changes do
-- not set the health bar again (and do not cut its animation).
function ns.UpdatePrediction(b, max)
    local u = b.unit
    local B = ns.P.bars
    if not S(max) and max == nil then max = UnitHealthMax(u) end
    if B.showHealPred and UnitGetIncomingHeals then
        b.pred:SetMinMaxValues(0, V(max))
        b.pred:SetValue(V(UnitGetIncomingHeals(u)))
        b.pred:Show()
    else
        b.pred:Hide()
    end
    if B.showAbsorb and UnitGetTotalAbsorbs then
        b.absorb:SetMinMaxValues(0, V(max))
        b.absorb:SetValue(V(UnitGetTotalAbsorbs(u)))
        b.absorb:Show()
    else
        b.absorb:Hide()
    end
    -- bar indicators that measure shields or incoming heals
    ns.UpdateUnitBars(b)
end

-- Sets the max of a bar only if it changed. Returns true if it changed.
-- Secret values cannot be compared: it is always set.
local function SetBarMax(bar, max, cacheKey, holder)
    if S(max) then
        bar:SetMinMaxValues(0, max)
        holder[cacheKey] = nil
        return true
    end
    max = max or 0
    if holder[cacheKey] == max then return false end
    holder[cacheKey] = max
    bar:SetMinMaxValues(0, max)
    return true
end

-- full: also everything that does not change with each hit (unit change,
-- raid reorder, max change...)
function ns.UpdateHealth(b, full)
    local u = b.unit
    local B = ns.P.bars
    local sameUnit = b.lastHealthUnit == u
    if not sameUnit then full = true end
    b.lastHealthUnit = u

    local max, cur = UnitHealthMax(u), UnitHealth(u)
    local maxChanged = SetBarMax(b.health, max, "cacheHealthMax", b) or full
    -- smooth only for the same unit (when the player changes, jump directly)
    SetBarValue(b.health, V(cur), B.smooth and sameUnit)
    if B.healthColor == "gradient" or B.bgColor == "gradient" then ns.UpdateBarColor(b) end
    -- incoming heals and shields have their own events: here only
    -- when the max (their scale) changes
    if maxChanged then ns.UpdatePrediction(b, max) end

    -- players only: a pet cannot be offline (it despawns with its owner)
    SetOffline(b, not b.isPet and R(UnitIsConnected(u)) == false)
    SetDead(b, not b.isPet and not b.offline and (R(UnitIsGhost(u)) or R(UnitIsDead(u))) and true or false)
    local text, key, down = StatusOf(u)
    -- status and transparency only when they change
    if full or text ~= b.cacheStatus or key ~= b.statusKey then
        b.cacheStatus, b.statusKey = text, key
        b.status:SetText(ns.P.texts.status.show and text or "")
        ns.StatusColor(b, key)
        ns.UpdateBgAlpha(b, down and true or false)
        if down then b.hpText:SetText("") end
    end
    if not down then HealthText(b, u, cur, max) end
end

-- Mana/energy/rage value: what arrives on each tick (UNIT_POWER_UPDATE)
function ns.UpdatePowerValue(b)
    if not b.powerShown then return end
    local u = b.unit
    SetBarValue(b.power, V(UnitPower(u)), ns.P.bars.powerSmooth and b.lastPowerUnit == u)
end

-- Everything about the resource bar: type, color, max and value
function ns.UpdatePower(b)
    local B = ns.P.bars
    local u = b.unit
    local want = B.showPower and not b.isPet
    local ptype, token = UnitPowerType(u)
    if want and B.powerOnlyMana then
        local pt = R(ptype)
        if pt ~= nil and pt ~= 0 then want = false end
    end
    if want ~= b.powerShown then AnchorHealth(b, want) end
    if not want then return end
    if b.lastPowerUnit ~= u then b.cachePowerMax = nil end
    SetBarMax(b.power, UnitPowerMax(u), "cachePowerMax", b)
    ns.UpdatePowerValue(b)
    b.lastPowerUnit = u
    token = R(token)
    PowerColor(b, ns.PowerColorOf(token))
end

-- In Forever characters have a surname: UnitName returns (name, surname)
-- and NameUtil.FormatUnitNameForDisplay gives the full name
function ns.UnitDisplayName(u)
    if ns.P.texts.name.surname ~= false and NameUtil and NameUtil.FormatUnitNameForDisplay then
        local ok, n = pcall(NameUtil.FormatUnitNameForDisplay, u)
        if ok and n then return n end
    end
    return (UnitName(u))
end

function ns.UpdateName(b)
    b.name:SetText(ns.UnitDisplayName(b.unit))
end

-- Is this status icon shown right now? (always, only during ready checks or
-- only out of combat)
local function ElementOn(key)
    local e = ns.P.elements[key]
    if not e.show then return false end
    local when = e.when or "always"
    if when == "ready" then return ns.readyActive and true or false end
    if when == "ooc" then return not InCombatLockdown() end
    return true
end

-- Role, leader and marker (the ones that depend on "when")
local function UpdateStateIcons()
    for _, b in ipairs(ns.buttons) do
        if b.unit then
            ns.UpdateRole(b)
            ns.UpdateLeader(b)
            ns.UpdateRaidIcon(b)
        end
    end
end

function ns.UpdateRole(b)
    if not ElementOn("role") or b.isPet then b.role:Hide() return end
    local role = UnitGroupRolesAssigned and R(UnitGroupRolesAssigned(b.unit))
    local atlas = (role == "TANK" and "roleicon-tiny-tank") or (role == "HEALER" and "roleicon-tiny-healer")
        or (role == "DAMAGER" and "roleicon-tiny-dps")
    if atlas and pcall(b.role.SetAtlas, b.role, atlas) then b.role:Show() else b.role:Hide() end
end

function ns.UpdateLeader(b)
    if not ElementOn("leader") or b.isPet then b.leader:Hide() return end
    local u = b.unit
    if R(UnitIsGroupLeader(u)) then
        b.leader:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
        b.leader:Show()
    elseif UnitIsGroupAssistant and R(UnitIsGroupAssistant(u)) then
        b.leader:SetTexture("Interface\\GroupFrame\\UI-Group-AssistantIcon")
        b.leader:Show()
    else
        b.leader:Hide()
    end
end

function ns.UpdateRaidIcon(b)
    if not ElementOn("raidIcon") then b.raidIcon:Hide() return end
    -- the index can be secret; SetSpriteSheetCell takes it as is
    local idx = GetRaidTargetIndex(b.unit)
    if S(idx) or idx then
        b.raidIcon:SetSpriteSheetCell(idx, 4, 4)
        b.raidIcon:Show()
    else
        b.raidIcon:Hide()
    end
end

-- Ready check marks: the game's atlases (READY_CHECK_*_ATLAS, what its own
-- ready check uses)
local READY_ATLAS = {
    ready = READY_CHECK_READY_ATLAS,
    notready = READY_CHECK_NOT_READY_ATLAS,
    waiting = READY_CHECK_WAITING_ATLAS,
}

-- Puts the mark of a state on the icon; false if there is none
local function SetReadyIcon(tex, status)
    local atlas = status and READY_ATLAS[status]
    if not atlas then return false end
    tex:SetAtlas(atlas)
    return true
end

function ns.UpdateReady(b)
    if not ns.P.elements.ready.show or b.isPet or not ns.readyActive then b.ready:Hide() return end
    local status = GetReadyCheckStatus and R(GetReadyCheckStatus(b.unit))
    b.ready:SetShown(SetReadyIcon(b.ready, status))
end

function ns.UpdateTarget(b)
    if not ns.P.bars.targetHighlight then b.hl:SetAlpha(0) return end
    local is = UnitIsUnit("target", b.unit)
    if S(is) then
        if b.hl.SetAlphaFromBoolean then pcall(b.hl.SetAlphaFromBoolean, b.hl, is, 1, 0) end
    else
        b.hl:SetAlpha(is and 1 or 0)
    end
end

function ns.UpdateThreat(b)
    if not ns.P.bars.aggro then b.aggro:Hide() return end
    local t = R(UnitThreatSituation and UnitThreatSituation(b.unit))
    b.aggro:SetShown(t and t >= 2 or false)
end

-- Friendly spell (by name, any rank) used to check a pet's range, per class
local PET_RANGE_SPELL = {
    HUNTER = "Mend Pet",
    PRIEST = "Lesser Heal",
    DRUID = "Healing Touch",
    SHAMAN = "Healing Wave",
    PALADIN = "Holy Light",
    WARLOCK = "Health Funnel",
}

function ns.UpdateRange(b)
    local u = b.unit
    local alpha = ns.P.bars.rangeAlpha
    -- offline: their own opacity (Bars, Offline players), in range or not
    if b.offline then b:SetAlpha(ns.P.offline.alpha) return end
    -- dead / ghost: their own opacity in range; out of range, the lower one
    local full = b.dead and ns.P.dead.alpha or 1
    alpha = math.min(alpha, full)
    if R(UnitIsUnit("player", u)) == true then b:SetAlpha(full) return end
    -- too far to be seen at all (another zone, far away): faded
    if R(UnitIsVisible(u)) == false then b:SetAlpha(alpha) return end
    -- pets: UnitInRange does not check them; a friendly spell of the player's
    -- class does. nil = the game cannot tell (e.g. Mend Pet on another
    -- hunter's pet): not faded.
    if b.isPet then
        local spell = PET_RANGE_SPELL[select(2, UnitClass("player"))]
        local ok, petInRange = false, nil
        if spell and C_Spell and C_Spell.IsSpellInRange then
            ok, petInRange = pcall(C_Spell.IsSpellInRange, spell, u)
        end
        if not ok or petInRange == nil then b:SetAlpha(full) return end
        if S(petInRange) then
            if b.SetAlphaFromBoolean then pcall(b.SetAlphaFromBoolean, b, petInRange, full, alpha) end
            return
        end
        b:SetAlpha(petInRange and full or alpha)
        return
    end
    -- like the Blizzard raid frames: only fade when the game checked the range
    -- and the unit is out of it
    local inRange, checked = UnitInRange(u)
    if S(checked) then
        if b.SetAlphaFromBoolean then pcall(b.SetAlphaFromBoolean, b, inRange, full, alpha) end
        return
    end
    if not checked then b:SetAlpha(full) return end
    if S(inRange) then
        if b.SetAlphaFromBoolean then pcall(b.SetAlphaFromBoolean, b, inRange, full, alpha) end
        return
    end
    b:SetAlpha(inRange and full or alpha)
end

function ns.UpdateButton(b)
    if not b.unit or not UnitExists(b.unit) then return end
    ns.UpdateColors(b)
    ns.UpdateName(b)
    ns.UpdatePower(b)
    ns.UpdateHealth(b, true)
    ns.UpdateRole(b)
    ns.UpdateLeader(b)
    ns.UpdateRaidIcon(b)
    ns.UpdateReady(b)
    ns.UpdateTarget(b)
    ns.UpdateThreat(b)
    ns.UpdateRange(b)
    ns.UpdateAuras(b)
end

function ns.UpdateAllButtons()
    if not ns.P then return end
    for _, b in ipairs(ns.buttons) do
        if b.unit and b:IsVisible() then ns.UpdateButton(b) end
    end
end

-------------------------------------------------------------------------------
-- Per-button events
-------------------------------------------------------------------------------
local auraDirty = {}

local function OnButtonEvent(b, event)
    if event == "UNIT_AURA" then
        auraDirty[b] = true
    elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
        ns.UpdateHealth(b)
    elseif event == "UNIT_CONNECTION" or event == "UNIT_FLAGS" or event == "INCOMING_RESURRECT_CHANGED"
        or event == "INCOMING_SUMMON_CHANGED" or event == "PLAYER_FLAGS_CHANGED" or event == "UNIT_FACTION" then
        ns.UpdateHealth(b, true)
    elseif event == "UNIT_HEAL_PREDICTION" or event == "UNIT_ABSORB_AMOUNT_CHANGED" then
        -- only its bars: do not touch the health bar (it would cut its animation)
        ns.UpdatePrediction(b)
    elseif event == "UNIT_POWER_UPDATE" then
        -- every tick: only the value
        ns.UpdatePowerValue(b)
    elseif event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
        ns.UpdatePower(b)
    elseif event == "UNIT_NAME_UPDATE" then
        ns.UpdateName(b)
        ns.UpdateColors(b)
    elseif event == "UNIT_THREAT_SITUATION_UPDATE" then
        ns.UpdateThreat(b)
    end
end

local function SetButtonUnit(b, unit)
    if b.unit == unit then return end
    b:UnregisterAllEvents()
    b.unit = unit
    ns.SetIndicatorsUnit(b, unit)
    if unit then
        for _, e in ipairs(UNIT_EVENTS) do
            pcall(b.RegisterUnitEvent, b, e, unit)
        end
        ns.UpdateButton(b)
    end
end

local function InitButton(header, name)
    local b = _G[name]
    if not b or b.tileInit then return end
    b.tileInit = true
    local isPet = header.isPet
    -- clicks (target / menu) cannot be registered in combat: a button created
    -- in combat gets them as soon as it ends
    ns.RunOOC("clicks:" .. name, function() pcall(b.RegisterForClicks, b, "AnyUp") end)
    ns.BuildVisuals(b)
    ns.LayoutButton(b, isPet)
    b:SetScript("OnEvent", OnButtonEvent)
    b:HookScript("OnAttributeChanged", function(self, attr, value)
        if attr == "unit" then SetButtonUnit(self, value) end
    end)
    b:HookScript("OnShow", function(self) if self.unit then ns.UpdateButton(self) end end)
    b:HookScript("OnEnter", function(self)
        local B = ns.P.bars
        if B.hoverHighlight then self.hover:SetAlpha(1) end
        if self.unit and B.showTooltip and not (B.tooltipNoCombat and InCombatLockdown()) then
            GameTooltip_SetDefaultAnchor(GameTooltip, self)
            GameTooltip:SetUnit(self.unit)
            GameTooltip:Show()
        end
    end)
    b:HookScript("OnLeave", function(self) self.hover:SetAlpha(0) GameTooltip:Hide() end)
    b:HookScript("OnHide", function(self) self.hover:SetAlpha(0) end)
    table.insert(ns.buttons, b)
    SetButtonUnit(b, b:GetAttribute("unit"))
end

-------------------------------------------------------------------------------
-- Headers and anchors
-------------------------------------------------------------------------------
local INIT_SNIPPET = [[
    local header = self:GetParent()
    self:SetWidth(header:GetAttribute("tile-width"))
    self:SetHeight(header:GetAttribute("tile-height"))
    self:SetAttribute("*type1", "target")
    self:SetAttribute("*type2", "togglemenu")
    header:CallMethod("InitButton", self:GetName())
]]

-- Moving in combat. Insecure code cannot move the anchors then (they hold the
-- secure headers), so a secure snippet on the handle places them where the
-- mouse is released; meanwhile an outline follows the cursor.
local HANDLE_GAP = 3

-- mouse down: where the handle was grabbed (fraction of its size)
local SNIPPET_DOWN = [[
    if button ~= "LeftButton" then return end
    grabX, grabY = self:GetMousePosition()
]]
-- mouse up: the anchor's top left goes where the grab point puts it. Not when
-- the drag was a live one (out of combat, see "tile-live").
local SNIPPET_UP = ([[
    if button ~= "LeftButton" or not grabX or self:GetAttribute("tile-live") then
        grabX, grabY = nil, nil
        return
    end
    local w, h = self:GetWidth(), self:GetHeight()
    local a = self:GetParent()
    a:ClearAllPoints()
    a:SetPoint("TOPLEFT", "$cursor", (1 - grabX) * w + %d, (1 - grabY) * h)
    grabX, grabY = nil, nil
]]):format(HANDLE_GAP)

-- Outline shown while dragging in combat
local ghost
-- size of what moves with the anchor: its frames, and the pets when they are
-- attached to the group (they hang from the pet anchor, at the same scale)
local function ContentRect(a)
    local frames = { a:GetChildren() }
    if a == ns.anchor and ns.P.pets.attach then
        for _, c in ipairs({ ns.petAnchor:GetChildren() }) do frames[#frames + 1] = c end
    end
    local l, r, t, b
    for _, c in ipairs(frames) do
        if c ~= a.handle and c ~= ns.petAnchor.handle and c:IsShown() then
            local cl, cb, cw, ch = c:GetRect()
            if cl and cw > 0 and ch > 0 then
                l = l and math.min(l, cl) or cl
                b = b and math.min(b, cb) or cb
                r = r and math.max(r, cl + cw) or cl + cw
                t = t and math.max(t, cb + ch) or cb + ch
            end
        end
    end
    if not l then return 40, 40 end
    return r - a:GetLeft(), a:GetTop() - b
end

local function StartGhost(a)
    if not ghost then
        ghost = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        ghost:SetFrameStrata("TOOLTIP")
        ghost:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
        ghost:SetScript("OnUpdate", function(self)
            local cx, cy = GetCursorPosition()
            local e = self:GetEffectiveScale()
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", cx / e + self.ox, cy / e + self.oy)
        end)
    end
    local c = ns.ACCENT
    ghost:SetBackdropColor(c[1], c[2], c[3], 0.15)
    ghost:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    ghost:SetScale(a:GetScale())
    ghost:SetSize(ContentRect(a))
    local cx, cy = GetCursorPosition()
    local e = a:GetEffectiveScale()
    ghost.ox, ghost.oy = a:GetLeft() - cx / e, a:GetTop() - cy / e
    ghost:Show()
end

local function CreateAnchor(name, label, posKey)
    local a = CreateFrame("Frame", name, UIParent, "SecureFrameTemplate")
    a:SetSize(10, 10)
    a:SetMovable(true)
    a:SetClampedToScreen(true)

    -- drag handle: a small upright rectangle with grip dots (2 x 3), green on hover
    local handle = CreateFrame("Button", nil, a, "SecureHandlerMouseUpDownTemplate,BackdropTemplate")
    handle:SetSize(16, 30)
    handle:SetPoint("TOPRIGHT", a, "TOPLEFT", -HANDLE_GAP, 0)
    handle:SetAttribute("_onmousedown", SNIPPET_DOWN)
    handle:SetAttribute("_onmouseup", SNIPPET_UP)
    handle:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    handle:SetBackdropColor(0.08, 0.1, 0.15, 0.95)
    handle:SetBackdropBorderColor(0.16, 0.2, 0.27, 1)
    handle.dots = {}
    for row = 0, 2 do
        for col = 0, 1 do
            local d = handle:CreateTexture(nil, "OVERLAY")
            d:SetTexture("Interface\\AddOns\\Tile\\Media\\Dot")
            d:SetSize(3, 3)
            d:SetPoint("CENTER", handle, "CENTER", col == 0 and -2.5 or 2.5, (1 - row) * 6)
            handle.dots[#handle.dots + 1] = d
        end
    end
    local function Paint(hover)
        if hover then
            local c = ns.ACCENT
            handle:SetBackdropBorderColor(c[1], c[2], c[3], 1)
        else
            handle:SetBackdropBorderColor(0.16, 0.2, 0.27, 1)
        end
        for _, d in ipairs(handle.dots) do
            if hover then d:SetVertexColor(unpack(ns.ACCENT)) else d:SetVertexColor(0.6, 0.64, 0.71) end
        end
    end
    Paint(false)
    handle.label = label
    handle:RegisterForClicks("LeftButtonUp")
    -- Out of combat: move on mouse down (not OnDragStart), the drag threshold
    -- would leave a gap between the cursor and the frames. In combat: the
    -- outline follows the cursor and the secure snippet places the frames on
    -- release. If the frames did not move, it was a click.
    local function SavePosition(self)
        local left, top = a:GetLeft(), a:GetTop()
        self.dragged = left ~= self.startLeft or top ~= self.startTop
        local p, _, rp, x, y = a:GetPoint(1)
        local s = a:GetScale()
        ns.db.pos[posKey] = { p, "UIParent", rp, x * s, y * s }
    end
    local function StopMoving(self)
        if self.moving then
            self.moving = false
            a:StopMovingOrSizing()
            if not InCombatLockdown() then self:SetAttribute("tile-live", nil) end
            SavePosition(self)
        elseif self.ghosting then
            self.ghosting = false
            ghost:Hide()
            SavePosition(self)
        end
    end
    handle.StopMoving = StopMoving
    handle:HookScript("OnMouseDown", function(self, button)
        self.dragged = false
        if button ~= "LeftButton" then return end
        self.startLeft, self.startTop = a:GetLeft(), a:GetTop()
        if InCombatLockdown() then
            self.ghosting = true
            StartGhost(a)
        else
            self.moving = true
            self:SetAttribute("tile-live", true)
            a:StartMoving()
        end
    end)
    handle:HookScript("OnMouseUp", StopMoving)
    handle:HookScript("OnHide", StopMoving)
    -- click (without dragging): open the options, like /tile
    handle:SetScript("OnClick", function(self)
        if self.dragged then return end
        if ns.OpenOptions then ns.OpenOptions() end
    end)
    handle:SetScript("OnEnter", function(self)
        Paint(true)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.title or "Tile")
        GameTooltip:AddLine(L["Drag to move · Click to open the options"], 1, 1, 1)
        GameTooltip:Show()
    end)
    handle:SetScript("OnLeave", function()
        Paint(false)
        GameTooltip:Hide()
    end)
    handle:Hide()
    handle:SetAlpha(0)   -- seen only with the mouse over the frames (see HandleFade)
    a.handle = handle
    a.posKey = posKey
    return a
end

local GROUP_ORDERS = {
    GROUP = { "GROUP", "1,2,3,4,5,6,7,8" },
    ROLE  = { "ASSIGNEDROLE", "TANK,HEALER,DAMAGER,NONE" },
    CLASS = { "CLASS", "WARRIOR,PALADIN,PRIEST,DRUID,SHAMAN,ROGUE,MAGE,WARLOCK,HUNTER,DEATHKNIGHT,MONK,DEMONHUNTER,EVOKER" },
}

local function GroupFilter()
    local out = {}
    for i = 1, 8 do
        if ns.P.layout.groups[i] then out[#out + 1] = tostring(i) end
    end
    if #out == 0 then return "1,2,3,4,5,6,7,8" end
    return table.concat(out, ",")
end

local function SetHeaderLayout(h, isPet)
    local P = ns.P
    local LY = P.layout
    local w, hh = LY.width, LY.height
    if isPet then w, hh = ns.PetSize() end
    h:SetAttribute("tile-width", w)
    h:SetAttribute("tile-height", hh)

    h:SetAttribute("showRaid", true)
    h:SetAttribute("showParty", LY.showParty)
    h:SetAttribute("showPlayer", LY.showPlayer)
    h:SetAttribute("showSolo", LY.showSolo)

    if LY.orientation == "horizontal" then
        h:SetAttribute("point", "LEFT")
        h:SetAttribute("xOffset", LY.spacing)
        h:SetAttribute("yOffset", 0)
        h:SetAttribute("columnAnchorPoint", "TOP")
    else
        h:SetAttribute("point", "TOP")
        h:SetAttribute("xOffset", 0)
        h:SetAttribute("yOffset", -LY.spacing)
        h:SetAttribute("columnAnchorPoint", "LEFT")
    end
    h:SetAttribute("columnSpacing", LY.groupSpacing)
    h:SetAttribute("maxColumns", 8)
    h:SetAttribute("sortMethod", LY.sortByName and "NAME" or "INDEX")
    h:SetAttribute("groupFilter", GroupFilter())

    if isPet then
        h:SetAttribute("unitsPerColumn", P.pets.perColumn)
        h:SetAttribute("filterOnPet", true)
        h:SetAttribute("useOwnerUnit", false)
    else
        h:SetAttribute("unitsPerColumn", 5)
        local go = GROUP_ORDERS[LY.groupBy] or GROUP_ORDERS.GROUP
        h:SetAttribute("groupBy", go[1])
        h:SetAttribute("groupingOrder", go[2])
    end

    local i = 1
    local child = h:GetAttribute("child1")
    while child do
        child:SetSize(w, hh)
        if child.tileInit then ns.LayoutButton(child, isPet) end
        i = i + 1
        child = h:GetAttribute("child" .. i)
    end
end

local function CreateHeader(name, parent, template, isPet)
    local h = CreateFrame("Frame", name, parent, template)
    h.isPet = isPet
    h.InitButton = InitButton
    h:SetAttribute("template", "SecureUnitButtonTemplate")
    h:SetAttribute("initialConfigFunction", INIT_SNIPPET)
    SetHeaderLayout(h, isPet)
    h:SetPoint("TOPLEFT", parent, "TOPLEFT")
    return h
end

local function AnchorPets()
    local h = ns.petHeader
    h:ClearAllPoints()
    if ns.P.pets.attach then
        local gs = ns.P.layout.groupSpacing
        if ns.P.layout.orientation == "horizontal" then
            h:SetPoint("TOPLEFT", ns.header, "BOTTOMLEFT", 0, -gs)
        else
            h:SetPoint("TOPLEFT", ns.header, "TOPRIGHT", gs, 0)
        end
    else
        h:SetPoint("TOPLEFT", ns.petAnchor, "TOPLEFT")
    end
end

function ns.ApplyPositions()
    for _, a in ipairs({ ns.anchor, ns.petAnchor }) do
        -- saved in screen units, placed in the profile's scale
        local p, s = ns.db.pos[a.posKey], ns.P.layout.scale
        a:ClearAllPoints()
        a:SetPoint(p[1], UIParent, p[3], p[4] / s, p[5] / s)
    end
end

local function UpdateHandles()
    local name = ns.activeName or "?"
    ns.anchor.handle.title = ("Tile · %s"):format(name)
    ns.petAnchor.handle.title = (L["Pets · %s"]):format(name)
    -- the handles are secure: shown or hidden out of combat
    ns.RunOOC("handles", function()
        local unlocked = not ns.db.locked
        ns.anchor.handle:SetShown(unlocked)
        ns.petAnchor.handle:SetShown(unlocked and ns.P.pets.enabled and not ns.P.pets.attach)
    end)
end

-- Unlocked, a handle shows only while the mouse is over it or over the
-- frames it moves (the pets too when they hang from the group). Alpha, not
-- Show/Hide: the handles are secure, and alpha also works in combat.
local fadeFrame = CreateFrame("Frame")
fadeFrame:Hide()
local fadeWait = 0

local function MouseOverContent(a)
    for _, c in ipairs({ a:GetChildren() }) do
        if c:IsShown() and c:IsMouseOver() then return true end
    end
    return false
end

local LINGER = 0.4   -- seconds it stays after the mouse leaves (to reach it)

local function HandleFade()
    if not ns.anchor then return end
    local now = GetTime()
    for _, a in ipairs({ ns.anchor, ns.petAnchor }) do
        local h = a.handle
        if h.moving or h.ghosting or MouseOverContent(a)
            or (a == ns.anchor and ns.P.pets.attach and MouseOverContent(ns.petAnchor)) then
            h.lastOver = now
        end
        h:SetAlpha(h.lastOver and now - h.lastOver < LINGER and 1 or 0)
    end
end

fadeFrame:SetScript("OnUpdate", function(_, elapsed)
    fadeWait = fadeWait - elapsed
    if fadeWait > 0 then return end
    fadeWait = 0.05
    HandleFade()
end)

-- Combat is about to start: an out-of-combat drag ends here, while its
-- attribute can still be cleared
function ns.StopDrags()
    if not ns.anchor then return end
    for _, a in ipairs({ ns.anchor, ns.petAnchor }) do
        if a.handle.moving then a.handle:StopMoving() end
    end
end

-- Applies the whole active profile (out of combat)
function ns.ApplyProfile()
    ns.RunOOC("profile", function()
        ns.CompileIndicators()
        -- hidden while the attributes change: a shown header lays out the
        -- whole group again on each one. Showing it lays it out once.
        ns.header:Hide()
        ns.petHeader:Hide()
        ns.ApplyPositions()
        local scale = ns.P.layout.scale
        ns.anchor:SetScale(scale)
        ns.petAnchor:SetScale(scale)
        -- also lays out every frame and builds its indicators
        SetHeaderLayout(ns.header, false)
        SetHeaderLayout(ns.petHeader, true)
        AnchorPets()
        -- the header anchors its frames without clearing the old points: a
        -- frame would keep the previous layout's anchor too (stairs)
        for _, h in ipairs({ ns.header, ns.petHeader }) do
            local i = 1
            local b = h:GetAttribute("child1")
            while b do
                b:ClearAllPoints()
                i = i + 1
                b = h:GetAttribute("child" .. i)
            end
        end
        if not ns.framesOff then
            ns.header:Show()
            if ns.P.pets.enabled then ns.petHeader:Show() end
        end
        UpdateHandles()
        if ns.testing then ns.LayoutTest() end
        ns.UpdateAllButtons()
    end)
end

function ns.SetLocked(locked)
    ns.db.locked = locked
    UpdateHandles()
    fadeFrame:SetShown(not locked)
    HandleFade()
    if ns.OnLockChanged then ns.OnLockChanged() end
end

-------------------------------------------------------------------------------
-- Global events and timers
-------------------------------------------------------------------------------
local gev = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_TARGET_CHANGED", "RAID_TARGET_UPDATE",
    "PLAYER_ROLES_ASSIGNED", "UNIT_PET", "PARTY_LEADER_CHANGED",
    "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    -- on a fresh login the unit data is not ready yet when the frames are
    -- created: refresh them once the loading screen ends
    "PLAYER_ENTERING_WORLD" }) do
    pcall(gev.RegisterEvent, gev, e)
end
gev:SetScript("OnEvent", function(_, event)
    if not ns.header then return end
    if event == "PLAYER_TARGET_CHANGED" then
        for _, b in ipairs(ns.buttons) do if b.unit then ns.UpdateTarget(b) end end
    elseif event == "RAID_TARGET_UPDATE" then
        for _, b in ipairs(ns.buttons) do if b.unit then ns.UpdateRaidIcon(b) end end
    elseif event == "READY_CHECK" or event == "READY_CHECK_CONFIRM" then
        local started = not ns.readyActive
        ns.readyActive = true
        for _, b in ipairs(ns.buttons) do if b.unit then ns.UpdateReady(b) end end
        if started then UpdateStateIcons() end
    elseif event == "READY_CHECK_FINISHED" then
        -- the icons stay a few seconds to see who was not ready
        C_Timer.After(6, function()
            ns.readyActive = false
            for _, b in ipairs(ns.buttons) do b.ready:Hide() end
            UpdateStateIcons()
        end)
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        UpdateStateIcons()
    else
        ns.UpdateAllButtons()
        if event == "PLAYER_ENTERING_WORLD" then
            -- fonts from other addons (SharedMedia...) may not be loaded yet
            -- on a fresh login: text set with them stays blank until the font
            -- is applied again
            C_Timer.After(0.5, ns.RefreshFonts)
            C_Timer.After(3, ns.RefreshFonts)
        end
    end
end)

-- Applies the shared text fonts again (via a standard font, so the game
-- really reloads them; every frame's text follows) and sets the texts
-- again. Safe in combat.
function ns.RefreshFonts()
    if not ns.P then return end
    local T = ns.P.texts
    for key, fontObject in pairs(TEXT_FONTS) do
        local _, outline = ns.FontOf(T[key])
        pcall(fontObject.SetFont, fontObject, STANDARD_TEXT_FONT, T[key].size or 10, outline or "")
    end
    ns.ApplyTextFonts()
    ns.UpdateAllButtons()
end

local rangeElapsed = 0
gev:SetScript("OnUpdate", function(_, elapsed)
    for b in pairs(auraDirty) do
        auraDirty[b] = nil
        if b.unit and b:IsVisible() then ns.UpdateAuras(b) end
    end
    rangeElapsed = rangeElapsed + elapsed
    if rangeElapsed > 0.25 then
        rangeElapsed = 0
        for _, b in ipairs(ns.buttons) do
            if b.unit and b:IsVisible() then ns.UpdateRange(b) end
        end
    end
end)

-------------------------------------------------------------------------------
-- Creation
-------------------------------------------------------------------------------
function ns.CreateFrames()
    ns.CompileIndicators()
    ns.anchor = CreateAnchor("TileAnchor", "Tile", "main")
    ns.petAnchor = CreateAnchor("TilePetAnchor", L["Pets"], "pets")
    ns.ApplyPositions()
    ns.anchor:SetScale(ns.P.layout.scale)
    ns.petAnchor:SetScale(ns.P.layout.scale)

    ns.header = CreateHeader("TileHeader", ns.anchor, "SecureGroupHeaderTemplate", false)
    ns.petHeader = CreateHeader("TilePetHeader", ns.petAnchor, "SecureGroupPetHeaderTemplate", true)
    AnchorPets()
    ns.header:SetShown(not ns.framesOff)
    ns.petHeader:SetShown(not ns.framesOff and ns.P.pets.enabled)

    ns.SetLocked(ns.db.locked)
end

-------------------------------------------------------------------------------
-- Test mode
-------------------------------------------------------------------------------
local TEST_CLASSES = { "WARRIOR", "PRIEST", "MAGE", "ROGUE", "DRUID", "HUNTER", "WARLOCK", "PALADIN", "SHAMAN", "PRIEST" }
-- first name and surname, as Forever shows them
local TEST_NAMES = { "Thrall Stonehammer", "Jaina Brightvalor", "Uther Clearlight", "Valeera Coldblood",
    "Malfurion Stormbrow", "Rexxar Longfang", "Guldan Shadowvile", "Tirion Dawnward", "Nobundo Tidecall",
    "Anduin Blackwolf" }
local NUM_TEST_PETS = 10
-- role of each test class (for "Group by: role")
local TEST_ROLE = { WARRIOR = "TANK", PRIEST = "HEALER", PALADIN = "HEALER" }
-- pets simulated depending on the group size
local TEST_PETS = { party = 2, raid10 = 3, raid20 = 5, raid40 = 10 }

local function TestClass(i)
    if i == 1 then
        local _, class = UnitClass("player")
        class = R(class)
        if class then return class end
    end
    return TEST_CLASSES[(i - 1) % #TEST_CLASSES + 1]
end
local function TestName(i)
    if i == 1 then return ns.UnitDisplayName("player") or TEST_NAMES[1] end -- number 1 is you
    local n = TEST_NAMES[(i - 1) % #TEST_NAMES + 1]
    if ns.P.texts.name.surname == false then n = n:match("^(%S+)") or n end
    return n
end

local function NewTestButton(parent, isPet, i)
    local b = CreateFrame("Frame", nil, parent)
    -- above the real (hidden) frames, so the mouse reaches the test ones
    local header = isPet and ns.petHeader or ns.header
    if header then b:SetFrameLevel(header:GetFrameLevel() + 5) end
    ns.BuildVisuals(b)
    -- mouse over as on the real frames (hover border); clicks pass through
    b:SetMouseMotionEnabled(true)
    b:SetMouseClickEnabled(false)
    b:SetScript("OnEnter", function(self)
        if ns.P.bars.hoverHighlight then self.hover:SetAlpha(1) end
    end)
    b:SetScript("OnLeave", function(self) self.hover:SetAlpha(0) end)
    b:SetScript("OnHide", function(self) self.hover:SetAlpha(0) end)
    b.isPet = isPet
    b.testIndex = i
    table.insert(testButtons, b)
    return b
end

local function FillTest(b)
    local P = ns.P
    local B, T = P.bars, P.texts
    local i = b.testIndex
    -- what the preview simulates (Profiles page, Preview): account settings
    local PV = ns.db.preview
    -- test pets: alternately a hunter's and a warlock's (their owner's color)
    local class = b.isPet and (i % 2 == 1 and "HUNTER" or "WARLOCK") or TestClass(i)
    b.testClass = class
    -- #5 is the offline player (its look follows Bars, Offline players)
    b.offline = PV.offline and i == 5 and not b.isPet
    local deadSim = PV.dead and not b.isPet and (i == 7 or i == 8 or i == 12)
    b.dead = deadSim and not b.offline
    ns.UpdateColors(b, class)

    b.name:SetText(b.isPet and (L["Pet %d"]):format(i) or TestName(i))
    local hp = 0.35 + ((i * 37) % 65) / 100
    if i == 4 then hp = 1 end
    if PV.health == "full" then hp = 1 elseif PV.health == "low" then hp = 0.2 end
    b.health:SetMinMaxValues(0, 10000)
    b.health:SetValue(hp * 10000)
    ns.UpdateBarColor(b, class, (deadSim and i ~= 8) and 0 or hp)   -- for the gradient
    b.pred:SetMinMaxValues(0, 10000)
    b.pred:SetValue((PV.heals and i % 3 == 0 and B.showHealPred) and 1500 or 0)
    b.pred:SetShown(B.showHealPred)
    b.absorb:SetMinMaxValues(0, 10000)
    b.absorb:SetValue((PV.heals and i % 4 == 0 and B.showAbsorb) and 1000 or 0)
    b.absorb:SetShown(B.showAbsorb)

    local wantPower = B.showPower and not b.isPet
    if wantPower and B.powerOnlyMana and (class == "WARRIOR" or class == "ROGUE") then wantPower = false end
    AnchorHealth(b, wantPower)
    b.power:SetMinMaxValues(0, 100)
    b.power:SetValue(60)
    local token = (class == "WARRIOR" and "RAGE") or (class == "ROGUE" and "ENERGY") or "MANA"
    local pr, pg, pb = ns.PowerColorOf(token)
    PowerColor(b, pr, pg, pb, class)

    -- one example of each state
    local TS = T.status
    local stext, skey
    -- (the first group has two, so they are seen at any test size)
    if b.offline and TS.showOffline then stext, skey = L["Offline"], "offline"
    elseif deadSim and i == 7 and TS.showDead then stext, skey = L["Dead"], "dead"
    elseif deadSim and i == 8 and TS.showGhost then stext, skey = L["Ghost"], "ghost"
    elseif deadSim and i == 12 and TS.showRes then stext, skey = L["Resurrecting"], "res"
    elseif PV.states and not b.isPet and i == 3 and TS.showAFK then stext, skey = L["AFK"], "afk"
    elseif PV.states and not b.isPet and i == 9 and TS.showCharm then stext, skey = L["Charmed"], "charm"
    elseif PV.states and not b.isPet and i == 11 and TS.showSummon then stext, skey = L["Summon"], "summon" end
    local dead = skey == "dead" or skey == "ghost" or skey == "res"
    local down = dead or b.offline
    b.cacheStatus, b.statusKey = stext, skey
    b.status:SetText((stext and TS.show) and stext or "")
    ns.StatusColor(b, skey)
    ns.UpdateBgAlpha(b, down and true or false)   -- like the real frames
    if dead then b.health:SetValue(0) end
    if down then
        b.hpText:SetText("")
    else
        HealthText(b, nil, math.floor(hp * 10000), 10000)
    end
    local full = b.dead and P.dead.alpha or 1
    b:SetAlpha(b.offline and P.offline.alpha or (PV.range and i % 9 == 0 and math.min(B.rangeAlpha, full)) or full)

    b.hl:SetAlpha((PV.target and B.targetHighlight and i == 3) and 1 or 0)
    b.aggro:SetShown(PV.threat and B.aggro and i == 1)

    local E = P.elements
    b.role:Hide()
    if PV.icons and E.role.show and not b.isPet then
        local role = TEST_ROLE[class] or "DAMAGER"
        local atlas = role == "TANK" and "roleicon-tiny-tank" or (role == "HEALER" and "roleicon-tiny-healer" or "roleicon-tiny-dps")
        if pcall(b.role.SetAtlas, b.role, atlas) then b.role:Show() end
    end
    b.leader:SetShown(PV.icons and E.leader.show and i == 1 and not b.isPet)
    b.leader:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
    b.raidIcon:SetShown(PV.icons and E.raidIcon.show and i == 2 and not b.isPet)
    b.raidIcon:SetSpriteSheetCell(8, 4, 4)
    -- simulated ready check: almost everyone ready, some waiting and some not
    local rstate = (i % 7 == 0) and "notready" or ((i % 5 == 3) and "waiting" or "ready")
    b.ready:SetShown(PV.ready and E.ready.show and not b.isPet and SetReadyIcon(b.ready, rstate))

    -- in the Indicators preview only the indicator matters: drop what test mode
    -- simulates on the player (threat, target, leader, role, marker and ready).
    -- Health, name, texts and mana stay.
    if b.previewAll then
        b.aggro:Hide()
        b.hl:SetAlpha(0)
        b.role:Hide()
        b.leader:Hide()
        b.raidIcon:Hide()
        b.ready:Hide()
    end
    ns.TestAuras(b, i, b.previewAll)
end

-- Standalone frame with test data (the Indicators tab preview).
-- only: index of the only indicator shown (nil = all)
local function FillPreview(b, only)
    b.testIndex = 1
    b.testClass = TestClass(1)
    b.previewAll = true
    b.previewOnly = only
    ns.LayoutButton(b, false)
    FillTest(b)
    b:SetAlpha(1)
end

-- profile: the one to draw (the one being edited in the options). The drawing
-- code reads ns.P and ns.compiled, so they point to it while the frame is
-- filled and go back to the shown profile afterwards (even on an error).
function ns.FillPreviewButton(b, only, profile)
    local shownP, shownCompiled = ns.P, ns.compiled
    if profile and profile ~= shownP then
        ns.P, ns.compiled = profile, {}
        ns.CompileIndicators()
    end
    local ok, err = pcall(FillPreview, b, only)
    ns.P, ns.compiled = shownP, shownCompiled
    if not ok then error(err, 0) end
end

local function PositionGrid(list, parent, w, h, perGroup, ox, oy)
    local LY = ns.P.layout
    ox, oy = ox or 0, oy or 0
    for idx, b in ipairs(list) do
        local n = idx - 1
        local g, p = math.floor(n / perGroup), n % perGroup
        local x, y
        if LY.orientation == "horizontal" then
            x = p * (w + LY.spacing)
            y = -g * (h + LY.groupSpacing)
        else
            x = g * (w + LY.groupSpacing)
            y = -p * (h + LY.spacing)
        end
        b:SetSize(w, h)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", parent, "TOPLEFT", x + ox, y + oy)
    end
end

function ns.LayoutTest()
    local P = ns.P
    local LY = P.layout
    local size = ns.testSize or "raid20"
    local count = ns.SIZE_TEST[size] or 20
    local petCount = TEST_PETS[size] or 5

    -- same as the Blizzard header: filters by group, by "show myself" and by
    -- "show in party", and sorts by "group by" and the name
    local anyGroup = false
    for g = 1, 8 do if LY.groups[g] then anyGroup = true end end
    local hideAll = ns.framesOff or (size == "party" and not LY.showParty)
    local order = {}
    local go = GROUP_ORDERS[LY.groupBy] or GROUP_ORDERS.GROUP
    local n = 0
    for key in go[2]:gmatch("[^,]+") do n = n + 1 order[key] = n end
    local function SortKey(i)
        if LY.groupBy == "ROLE" then return order[TEST_ROLE[TestClass(i)] or "DAMAGER"] or 99 end
        if LY.groupBy == "CLASS" then return order[TestClass(i)] or 99 end
        return math.ceil(i / 5)
    end

    local main, pets = {}, {}
    for _, b in ipairs(testButtons) do
        local i = b.testIndex
        if b.isPet then
            if i <= petCount and not hideAll then pets[#pets + 1] = b else b:Hide() end
        elseif i <= count and not hideAll
            and (not anyGroup or LY.groups[math.ceil(i / 5)])
            and (i ~= 1 or LY.showPlayer) then
            main[#main + 1] = b
        else
            b:Hide()
        end
    end
    table.sort(main, function(x, y)
        local kx, ky = SortKey(x.testIndex), SortKey(y.testIndex)
        if kx ~= ky then return kx < ky end
        if LY.sortByName then
            local nx, ny = TestName(x.testIndex), TestName(y.testIndex)
            if nx ~= ny then return nx < ny end
        end
        return x.testIndex < y.testIndex
    end)
    for _, b in ipairs(main) do
        b:SetShown(ns.testing)
        ns.LayoutButton(b, false)
        FillTest(b)
    end
    for _, b in ipairs(pets) do
        b:SetShown(ns.testing and P.pets.enabled and ns.db.preview.pets)
        ns.LayoutButton(b, true)
        FillTest(b)
    end
    PositionGrid(main, ns.anchor, LY.width, LY.height, 5)
    if P.pets.attach then
        local groups = math.ceil(#main / 5)
        local ox, oy = 0, 0
        if LY.orientation == "horizontal" then
            oy = -groups * (LY.height + LY.groupSpacing)
        else
            ox = groups * (LY.width + LY.groupSpacing)
        end
        local pw, ph = ns.PetSize()
        PositionGrid(pets, ns.anchor, pw, ph, P.pets.perColumn, ox, oy)
    else
        local pw, ph = ns.PetSize()
        PositionGrid(pets, ns.petAnchor, pw, ph, P.pets.perColumn)
    end
end

-- force: true/false to set it; size: party | raid10 | raid20 | raid40
-- followSize: the profile shown (and edited) becomes the one the simulated
-- group size uses
function ns.ToggleTest(force, size, followSize)
    if size then ns.testSize = size end
    if force ~= nil then ns.testing = force else ns.testing = not ns.testing end
    ns.testSize = ns.testSize or "raid20"
    local sizeProfile = ns.CharProfiles()[ns.testSize]
    if followSize and ns.testing and sizeProfile ~= ns.OFF then ns.SetEditName(sizeProfile) end
    ns.db.testing, ns.db.testSize = ns.testing, ns.testSize   -- remembered after /reload
    if ns.testing and #testButtons == 0 then
        for i = 1, 40 do NewTestButton(ns.anchor, false, i) end
        for i = 1, NUM_TEST_PETS do NewTestButton(ns.petAnchor, true, i) end
    end
    if not ns.testing then
        for _, b in ipairs(testButtons) do b:Hide() end
    end
    ns.header:SetAlpha(ns.testing and 0 or 1)
    ns.petHeader:SetAlpha(ns.testing and 0 or 1)
    -- the active profile depends on the simulated size
    ns.ActivateProfile(true)
    if ns.OnTestChanged then ns.OnTestChanged() end
end
