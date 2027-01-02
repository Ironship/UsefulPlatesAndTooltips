-- UsefulPlatesAndTooltips module DoTInfo: nameplates. Based on the standalone DoT addon's nameplate code
-- at e4faef4 by Joe Greive (MIT); it lives only here now and is edited directly.
-- The damage marker (and optionally the kill icon) on every enemy nameplate that has your
-- DoTs on it, using the per-mob tracking in Core.lua (ns.dotBreakdownForUnit). Same secret-value trick as
-- the target frame: StatusBars are fed the mob's hidden health and do the comparing.
--
-- Widgets are cached and parented to the Blizzard nameplate frame (which WoW recycles between mobs).
-- Bar dimensions are copied separately: parenting to the native StatusBar hid the overlay in-game.
-- They're lighter than the target marker: fill, per-DoT segments and a
-- thin outline in the Marker tab's style; presets match their fill and DoT colors to the target marker.
--
-- Also the probe (/dotinfo plates): what the addon can reach on nameplates, logged, with a test bar on each.

local ADDON_NAME, BIT = ...
-- UsefulPlatesAndTooltips's own namespace for the module, shared by its four files.
local ns = BIT.Module("DoTInfo")

local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
local MAX_PLATES = 40
-- The 40 slots are polled on this beat so the marker follows DoT ticks and health.
-- A tick lands once a second or slower, and the death check hides within one beat
-- (L11-3): 5 Hz keeps that late by at most a fifth of a second and cuts the 40
-- UnitExists per beat -- 400/s at 10 Hz -- to 200/s.
local UPDATE_INTERVAL = 0.2
local MAX_SEGMENTS = 8 -- same per-DoT capacity as the target marker
local OUTLINE_THICKNESS = 1
local ICON_BAR_LENGTH = 10000 -- see the kill icon notes in Core.lua
local FALLBACK_LEVEL = 200    -- frame level when the plate's own level can't be read
local TEST_SECONDS = 8
local TEST_BAR_WIDTH, TEST_BAR_HEIGHT = 90, 6

ns.lists.nameplateModes = {
    { id = "off",        label = "Off" },
    { id = "marker",     label = "Marker only" },
    { id = "markerIcon", label = "Marker and kill icon" },
}
ns.lists.nameplateIconPositions = {
    { id = "left",  label = "Left of the bar" },
    { id = "right", label = "Right of the bar" },
    { id = "above", label = "Above the bar" },
    { id = "below", label = "Below the bar" },
}
ns.lists.plateFillDirections = {
    { id = "auto", label = "Follow health bar" },
    { id = "ltr", label = "Left to right" },
    { id = "rtl", label = "Right to left" },
}

local testBars = {}
local hideTestBarsAt = 0

local isSecret = BIT.IsSecret or function(v) return type(issecretvalue) == "function" and issecretvalue(v) or false end

-- "secret", "nil", "error: ...", or the value.
local function describe(ok, value)
    if not ok then return "error: " .. tostring(value) end
    if isSecret(value) then return "secret" end
    if value == nil then return "nil" end
    return tostring(value)
end

local function call(fn, ...)
    if type(fn) ~= "function" then return "missing" end
    return describe(pcall(fn, ...))
end

-- Probe only: preserve each raw coordinate so hidden layout values never enter arithmetic.
local function geometry(region)
    if type(region) ~= "table" then return "missing" end
    local rect = "missing"
    if type(region.GetRect) == "function" then
        local ok, left, bottom, width, height = pcall(region.GetRect, region)
        if ok then
            rect = table.concat({ describe(true, left), describe(true, bottom),
                describe(true, width), describe(true, height) }, ",")
        else
            rect = describe(false, left)
        end
    end
    return "rect(" .. rect .. ") scale=" .. call(region.GetEffectiveScale, region)
        .. " local=" .. call(region.GetScale, region)
        .. " ignoreParent=" .. call(region.IsIgnoringParentScale, region)
        .. " visible=" .. call(region.IsVisible, region)
end

local findHealthBar = BIT.Plate.HealthBar

---------------------------------------------------------------------------
-- Nameplate display
---------------------------------------------------------------------------

local widgetsByPlate = setmetatable({}, { __mode = "k" }) -- Blizzard nameplate frame -> our widgets
local refusedBars = setmetatable({}, { __mode = "k" })    -- bars that refused SetPoint/SetAllPoints
local pendingMarkerReveals = {}                           -- newly shown markers revealed on the next frame
local animatingPlates = {}                                -- plates/focus bars currently gliding (smoothMotion)
local animatedPlateFX = setmetatable({}, { __mode = "k" }) -- nameplates currently running BarFX (capped for AoE pulls)
local MAX_ANIMATED_PLATES = 8
local SMOOTH_RATE = 10
local SMOOTH_SEED = 0.01                                  -- tiny initial width so fresh markers/gated twins activate on frame 0

local function approach(shown, target, elapsed)
    if BIT.BarFX and BIT.BarFX.Ease then
        return BIT.BarFX.Ease(shown, target, elapsed, SMOOTH_RATE)
    end
    if ns._approach then return ns._approach(shown, target, elapsed) end
    local d = target - shown
    if math.abs(d) < math.max(0.05, math.abs(target) * 0.002) then return target end
    if not elapsed or elapsed <= 0 then return shown end
    shown = shown + d * (1 - math.exp(-math.min(elapsed, 0.05) * SMOOTH_RATE))
    if math.abs(target - shown) < math.max(0.05, math.abs(target) * 0.002) then return target end
    return shown
end

local function fxTexPath(id)
    if ns._fxTexPath then return ns._fxTexPath(id) end
    if type(id) ~= "string" or id:sub(1, 3) ~= "fx_" then return nil end
    local entry = (BIT.Looks and BIT.Looks.Texture and BIT.Looks.Texture(id))
        or (ns.lists and ns.lists.fills and ns.findById and ns.findById(ns.lists.fills, id))
    if entry and entry.id == id and entry.path then return entry.path end
    return "Interface\\AddOns\\" .. (ADDON_NAME or "UsefulPlatesAndTooltips") .. "\\Core\\Textures\\Fill\\Fill_" .. id
end

local function isBlizzardPlateBar(plate, healthBar, path)
    if not healthBar or not plate then return false end
    if type(path) == "string" and path:sub(1, 10) == "UnitFrame." then return true end
    local uf = plate.UnitFrame
    if type(uf) ~= "table" then return false end
    if healthBar == uf.healthBar or healthBar == uf.HealthBar then return true end
    local hbc = uf.HealthBarsContainer
    return type(hbc) == "table" and (healthBar == hbc.healthBar or healthBar == hbc.HealthBar) or false
end

local function noteAnchorRefusal(bar, err)
    if not refusedBars[bar] and ns.trace then
        ns.trace("PLATES anchor refused: " .. tostring(err))
    end
    refusedBars[bar] = true
end

local function coverSpan(texture, span)
    texture:SetPoint("TOPLEFT", span, "TOPLEFT")
    texture:SetPoint("BOTTOMRIGHT", span, "BOTTOMRIGHT")
end

local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame

local function invisibleBar(parent)
    local bar = createOverlayFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture(WHITE)
    bar:SetStatusBarColor(0, 0, 0, 0)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    return bar
end

local function positiveGeometry(value)
    return not isSecret(value) and type(value) == "number" and value > 0 and value < math.huge
end

local FIT_TTL = 0.5
local function fitMarker(w, force)
    local bar = w.healthBar
    local db = ns.db
    local heightPct = db and db.plateMarkerHeight or 100
    local anchor = db and db.plateMarkerAnchor or "bottom"
    local now = type(GetTime) == "function" and GetTime() or nil
    if not force and not w.refused and now and w.geometryBar == bar and w.fitHeightPct == heightPct and w.fitAnchor == anchor
        and w.fitAt and (now - w.fitAt) < FIT_TTL then
        return true
    end
    w.fitAt, w.fitHeightPct, w.fitAnchor = now, heightPct, anchor
    local ok, width, height = pcall(bar.GetSize, bar)
    local barOK, barScale = pcall(bar.GetEffectiveScale, bar)
    local ownOK, ownScale = pcall(w.marker.GetEffectiveScale, w.marker)
    if ok and barOK and ownOK and positiveGeometry(width) and positiveGeometry(height)
        and positiveGeometry(barScale) and positiveGeometry(ownScale) then
        -- the visible bar, where it is smaller than the HealthBar frame (Blizzard's Camelot frames; 0, 0 anywhere else),
        -- plus any reduced marker height / vertical position setting.
        local top, bottom = 0, 0
        if BIT.Plate.MarkerInsets then
            top, bottom = BIT.Plate.MarkerInsets(bar, heightPct, anchor)
        elseif BIT.Plate.BarInset then
            top, bottom = BIT.Plate.BarInset(bar)
        end
        local ratio = barScale / ownScale
        width, height = width * ratio, (height - top - bottom) * ratio
        local offset = -top * ratio
        if positiveGeometry(width) and positiveGeometry(height) then
            if w.refused or w.geometryBar ~= bar or w.geometryWidth ~= width or w.geometryHeight ~= height or w.geometryOffset ~= offset then
                w.marker:ClearAllPoints()
                local okPt, errPt = pcall(w.marker.SetPoint, w.marker, "TOPLEFT", bar, "TOPLEFT", 0, offset)
                if not okPt then
                    w.refused = true
                    w.geometryBar = nil
                    noteAnchorRefusal(bar, errPt)
                    return false
                end
                w.refused = false
                w.marker:SetSize(width, height)
                w.geometryBar, w.geometryWidth, w.geometryHeight, w.geometryOffset = bar, width, height, offset
            end
            return true
        end
    end
    -- Hidden layout values stay in native anchors, never in arithmetic or a guessed size.
    w.geometryBar, w.geometryWidth, w.geometryHeight, w.geometryOffset = nil, nil, nil, nil
    w.marker:ClearAllPoints()
    local okAll, errAll = pcall(w.marker.SetAllPoints, w.marker, bar)
    if not okAll then
        w.refused = true
        noteAnchorRefusal(bar, errAll)
        return false
    end
    w.refused = false
    return true
end

local function createWidgets(plate, healthBar)
    local host = BIT.Plate.WidgetHost(plate)
    local w = { healthBar = healthBar, host = host, markerHost = host, plate = plate }

    -- Marker: filled from the bar's left edge to the remaining DoT damage, on the mob's (secret) health scale.
    w.marker = invisibleBar(host)
    fitMarker(w)
    w.span = w.marker:GetStatusBarTexture()
    w.clip = createOverlayFrame("Frame", nil, w.marker)
    w.clip:SetAllPoints(w.marker)
    -- Cue layer sits inside w.clip (inherits overkill clip) at +18, strictly above segments so gold refresh cues & outlines stay crisp.
    w.cueLayer = createOverlayFrame("Frame", nil, w.clip)
    w.cueLayer:SetAllPoints(w.clip)
    w.fill = w.clip:CreateTexture(nil, "ARTWORK")
    coverSpan(w.fill, w.span)

    -- Per-DoT segments: running-total bars, each segment between the previous bar's fill end and its own.
    w.segments = {}
    for i = 1, MAX_SEGMENTS do
        local bar = invisibleBar(w.marker)
        bar:SetAllPoints(w.marker)
        local fillEnd = bar:GetStatusBarTexture()
        local texture = w.clip:CreateTexture(nil, "ARTWORK", nil, 1)
        if i == 1 then
            texture:SetPoint("TOPLEFT", w.marker, "TOPLEFT")
        else
            texture:SetPoint("TOPLEFT", w.segments[i - 1].fillEnd, "TOPRIGHT")
        end
        texture:SetPoint("BOTTOMRIGHT", fillEnd, "BOTTOMRIGHT")
        local divider = w.clip:CreateTexture(nil, "OVERLAY", nil, 1)
        divider:SetColorTexture(0, 0, 0, 0.85)
        divider:SetWidth(1)
        divider:SetPoint("TOP", fillEnd, "TOPRIGHT")
        divider:SetPoint("BOTTOM", fillEnd, "BOTTOMRIGHT")
        divider:Hide()
        local refresh = w.cueLayer:CreateTexture(nil, "OVERLAY", nil, 3)
        refresh:SetColorTexture(1, 0.82, 0.2, 1)
        refresh:SetWidth(3)
        refresh:SetPoint("TOP", fillEnd, "TOPRIGHT")
        refresh:SetPoint("BOTTOM", fillEnd, "BOTTOMRIGHT")
        refresh:Hide()
        w.segments[i] = { bar = bar, fillEnd = fillEnd, texture = texture, divider = divider, refresh = refresh,
            target = 0, shown = 0, idle = true, _covered = false }
    end
    w.refresh = w.cueLayer:CreateTexture(nil, "OVERLAY", nil, 3)
    w.refresh:SetColorTexture(1, 0.82, 0.2, 1)
    w.refresh:SetWidth(3)
    w.refresh:SetPoint("TOP", w.span, "TOPRIGHT")
    w.refresh:SetPoint("BOTTOM", w.span, "BOTTOMRIGHT")
    w.refresh:Hide()

    w.edges = {}
    for _, points in ipairs({ { true, "TOPLEFT", "TOPRIGHT" }, { true, "BOTTOMLEFT", "BOTTOMRIGHT" },
        { false, "TOPLEFT", "BOTTOMLEFT" }, { false, "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = w.cueLayer:CreateTexture(nil, "OVERLAY")
        edge:SetPoint(points[2], w.span, points[2])
        edge:SetPoint(points[3], w.span, points[3])
        if points[1] then edge:SetHeight(OUTLINE_THICKNESS) else edge:SetWidth(OUTLINE_THICKNESS) end
        table.insert(w.edges, { texture = edge, horizontal = points[1] })
    end

    -- Kill icon: a clipped window; the icon rides the end of a very long bar with max = current health and
    -- value = remaining damage, so it only slides into the window when damage >= health.
    w.iconWindow = createOverlayFrame("Frame", nil, host)
    w.iconWindow:SetClipsChildren(true)
    w.iconBar = invisibleBar(w.iconWindow)
    w.iconBar:SetPoint("RIGHT", w.iconWindow, "RIGHT")
    w.icon = w.iconBar:CreateTexture(nil, "OVERLAY")
    w.icon:SetPoint("RIGHT", w.iconBar:GetStatusBarTexture(), "RIGHT")
    -- Matching 2D breathing pulse (alpha + subtle 0.88 scale + 1 px float, 100% C++ AnimationGroup).
    if type(w.icon.CreateAnimationGroup) == "function" then
        local okP, pulse = pcall(w.icon.CreateAnimationGroup, w.icon)
        if okP and type(pulse) == "table" then
            pcall(pulse.SetLooping, pulse, "BOUNCE")
            local okA, a = pcall(pulse.CreateAnimation, pulse, "Alpha")
            if okA and type(a) == "table" then
                pcall(a.SetFromAlpha, a, 1)
                pcall(a.SetToAlpha, a, 0.68)
                pcall(a.SetDuration, a, 0.7)
                pcall(a.SetSmoothing, a, "IN_OUT")
            end
            local okS, s = pcall(pulse.CreateAnimation, pulse, "Scale")
            if okS and type(s) == "table" then
                if type(s.SetScaleFrom) == "function" and type(s.SetScaleTo) == "function" then
                    pcall(s.SetScaleFrom, s, 1, 1)
                    pcall(s.SetScaleTo, s, 0.88, 0.88)
                elseif type(s.SetScale) == "function" then
                    pcall(s.SetScale, s, 0.88, 0.88)
                end
                pcall(s.SetDuration, s, 0.7)
                pcall(s.SetSmoothing, s, "IN_OUT")
            end
            local okT, t = pcall(pulse.CreateAnimation, pulse, "Translation")
            if okT and type(t) == "table" and type(t.SetOffset) == "function" then
                pcall(t.SetOffset, t, 0, 1.0)
                pcall(t.SetDuration, t, 0.7)
                pcall(t.SetSmoothing, t, "IN_OUT")
            end
            w.iconPulse = pulse
        end
    end
    -- the weapon icon beside the skull's logic: lit by the DoTs plus one swing (SwingIcon.lua)
    w.swing = ns.SwingIcon and ns.SwingIcon.New(w.iconWindow, w.iconBar) or nil

    widgetsByPlate[plate] = w
    return w
end

-- Above the plate's health bar, in its strata. Done on every draw, not only when the widgets are made:
-- the client re-levels plates while they live (the target's, overlapping ones), and with some of
-- Blizzard's nameplate settings the bar then ended above a marker levelled once, covering it. Its level
-- can be secret in Forever; then a fixed high level.
local function keepAbove(w)
    local healthBar = w.healthBar
    local ok, level = pcall(healthBar.GetFrameLevel, healthBar)
    if not ok or isSecret(level) or type(level) ~= "number" then level = FALLBACK_LEVEL end
    local okStrata, strata = pcall(healthBar.GetFrameStrata, healthBar)
    if not okStrata or isSecret(strata) or type(strata) ~= "string" then strata = nil end
    if level == w.barLevel and strata == w.barStrata then return end
    w.barLevel, w.barStrata = level, strata
    if strata then
        w.marker:SetFrameStrata(strata)
        w.clip:SetFrameStrata(strata)
        if w.cueLayer then w.cueLayer:SetFrameStrata(strata) end
        w.iconWindow:SetFrameStrata(strata)
    end
    -- Unified plate ladder: CastPrediction (+4..+8), DoTInfo marker/clip (+9/+10), RogueAuras (+11..+15),
    -- cueLayer (+18), particles (+19), HealPrediction (+20..+31),
    -- Execute (+32/+33), ShieldsInfo edge (+34/+35), CastPrediction kill (+36/+37), DoTInfo kill (+38/+39).
    w.marker:SetFrameLevel(math.min(level + 9, 9999))
    w.clip:SetFrameLevel(math.min(level + 10, 9999))
    if w.cueLayer then w.cueLayer:SetFrameLevel(math.min(level + 18, 9999)) end
    w.iconWindow:SetFrameLevel(math.min(level + 38, 9999))
    w.iconBar:SetFrameLevel(math.min(level + 39, 9999))
end

-- Nameplates have their own look (plate* settings), separate from the target marker: enemy plates are red.
local STYLE_KEYS = {
    "plateFillTexture", "plateFillColor", "plateFillOpacity", "plateDotColors", "plateOutlineStyle",
    "plateDashLength", "plateOutlineThickness", "plateOutlineColor", "plateOutlineOpacity", "plateIcon",
    "nameplateIconSize", "nameplateIconPosition", "plateIconOffsetX", "plateIconOffsetY", "plateFillDirection",
    "swingKill", "hideOverkill", "plateMarkerHeight", "plateMarkerAnchor", "skullPulse",
}

-- Pushes the look settings onto one plate's widgets when any of them changed since the last time.
local function applyStyle(w, db)
    local reverse = db.plateFillDirection == "rtl"
    if db.plateFillDirection ~= "ltr" and db.plateFillDirection ~= "rtl" then
        if BIT.Plate and type(BIT.Plate.FillsReversed) == "function" then
            reverse = BIT.Plate.FillsReversed(w.healthBar) == true
        elseif type(w.healthBar.GetReverseFill) == "function" then
            local ok, value = pcall(w.healthBar.GetReverseFill, w.healthBar)
            reverse = ok and not isSecret(value) and value == true
        end
    end
    if type(w.marker.SetReverseFill) ~= "function" then reverse = false end
    w.reverse = reverse
    if BIT.SettingsChanged then
        local applied = BIT.SettingsChanged(w.signature, db, STYLE_KEYS, reverse)
        if not applied then return end
        w.signature = applied
    end
    fitMarker(w)
    if ns._clipToHealth then ns._clipToHealth(w.clip, w.marker, w.healthBar, db.hideOverkill, reverse) end

    if type(w.marker.SetReverseFill) == "function" then w.marker:SetReverseFill(reverse) end
    local start, finish = reverse and "RIGHT" or "LEFT", reverse and "LEFT" or "RIGHT"
    for i, segment in ipairs(w.segments) do
        if type(segment.bar.SetReverseFill) == "function" then segment.bar:SetReverseFill(reverse) end
        segment.texture:ClearAllPoints()
        if i == 1 then
            segment.texture:SetPoint("TOP" .. start, w.marker, "TOP" .. start)
        else
            segment.texture:SetPoint("TOP" .. start, w.segments[i - 1].fillEnd, "TOP" .. finish)
        end
        segment.texture:SetPoint("BOTTOM" .. finish, segment.fillEnd, "BOTTOM" .. finish)
        segment.divider:ClearAllPoints()
        segment.divider:SetPoint("TOP", segment.fillEnd, "TOP" .. finish)
        segment.divider:SetPoint("BOTTOM", segment.fillEnd, "BOTTOM" .. finish)
        segment.refresh:ClearAllPoints()
        segment.refresh:SetPoint("TOP", segment.fillEnd, "TOP" .. finish)
        segment.refresh:SetPoint("BOTTOM", segment.fillEnd, "BOTTOM" .. finish)
    end
    w.refresh:ClearAllPoints()
    w.refresh:SetPoint("TOP", w.span, "TOP" .. finish)
    w.refresh:SetPoint("BOTTOM", w.span, "BOTTOM" .. finish)

    local lists = ns.lists
    local style = ns.findById(lists.fills, db.plateFillTexture)
    local path = (style.path and not style.gradient) and style.path or nil
    local wrap = style.tiled and "REPEAT" or nil
    w.fill:SetShown(path ~= nil and db.plateDotColors == "single")
    if path then
        w.fill:SetTexture(path, wrap, wrap)
        w.fill:SetHorizTile(style.tiled or false)
        w.fill:SetVertTile(style.tiled or false)
        if style.raw then
            local _, _, _, alpha = ns.colorOf(db.plateFillColor, db.plateFillOpacity)
            w.fill:SetVertexColor(1, 1, 1, alpha) -- a texture with colours of its own
        else
            w.fill:SetVertexColor(ns.colorOf(db.plateFillColor, db.plateFillOpacity))
        end
    end
    for _, segment in ipairs(w.segments) do
        segment.texture:SetTexture(path or WHITE, wrap, wrap)
        segment.texture:SetHorizTile(style.tiled or false)
        segment.texture:SetVertTile(style.tiled or false)
    end

    local r, g, b, a = ns.colorOf(db.plateOutlineColor, db.plateOutlineOpacity)
    for _, edge in ipairs(w.edges) do
        if db.plateOutlineStyle == "dashed" then
            local file = (edge.horizontal and "DashH" or "DashV") .. db.plateDashLength
            edge.texture:SetTexture(ns.textureDir .. file, "REPEAT", "REPEAT")
            edge.texture:SetHorizTile(edge.horizontal)
            edge.texture:SetVertTile(not edge.horizontal)
        else
            edge.texture:SetTexture(WHITE)
            edge.texture:SetHorizTile(false)
            edge.texture:SetVertTile(false)
        end
        if edge.horizontal then
            edge.texture:SetHeight(db.plateOutlineThickness)
        else
            edge.texture:SetWidth(db.plateOutlineThickness)
        end
        edge.texture:SetVertexColor(r, g, b, a)
        edge.texture:SetShown(db.plateOutlineStyle ~= "none")
    end

    local size = db.nameplateIconSize
    w.iconWindow:SetSize(size, size)
    w.iconBar:SetSize(ICON_BAR_LENGTH, size)
    w.icon:SetSize(size, size)
    w.icon:SetTexture(ns.findById(lists.icons, db.plateIcon).path)
    if w.swing then ns.SwingIcon.Style(w.swing, size, db.swingKill) end
    local x, y = db.plateIconOffsetX or 0, db.plateIconOffsetY or 0
    local function anchorIcon(region)
        w.iconWindow:ClearAllPoints()
        if db.nameplateIconPosition == "left" then
            w.iconWindow:SetPoint("RIGHT", region, "LEFT", -4 + x, y)
        elseif db.nameplateIconPosition == "above" then
            w.iconWindow:SetPoint("BOTTOM", region, "TOP", x, 4 + y)
        elseif db.nameplateIconPosition == "below" then
            w.iconWindow:SetPoint("TOP", region, "BOTTOM", x, -4 + y)
        else
            local rightPad = region == w.healthBar and (BIT.Plate and type(BIT.Plate.RightEdgeOffset) == "function")
                and BIT.Plate.RightEdgeOffset(w.plate, w.healthBar) or 4
            w.iconWindow:SetPoint("LEFT", region, "RIGHT", rightPad + x, y)
        end
    end
    if not pcall(anchorIcon, w.healthBar) and w.plate and w.plate ~= w.healthBar then
        pcall(anchorIcon, w.plate)
    end
end

local function disablePlateFX(w, keepLiquid)
    if not keepLiquid and BIT.LiquidFX then BIT.LiquidFX.Drop(w) end
    if w.particlesFx then
        if w.particlesFx.Stop then w.particlesFx:Stop() else w.particlesFx:SetEnabled(false) end
    end
    if w.scrollFx then
        w.scrollFx:SetEnabled(false)
    end
    animatedPlateFX[w] = nil
end

local function currentTargetPlate()
    if not (C_NamePlate and type(C_NamePlate.GetNamePlateForUnit) == "function") then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, "target")
    return (ok and not isSecret(plate) and type(plate) == "table") and plate or nil
end

-- One liquid per DoT over the plate's segments, or one over the whole marker. bar: the focus frame's health bar, for
-- its shape and room for particles; a nameplate's liquid stays inside its bar and gives way when many are up.
-- True when it drew them.
local liquidOpts = {}
function ns.syncPlateLiquid(w, entries, total, db, active, bar)
    local LiquidFX = BIT.LiquidFX
    if not LiquidFX then return false end
    if not active or not entries or #entries == 0 or not total or total <= 0 or not LiquidFX.On() then
        LiquidFX.Drop(w)
        return false
    end
    local o = liquidOpts
    o.parent, o.layer, o.size, o.maskBar = w.clip, w.clip, w.marker, bar
    o.front, o.alpha = w.reverse and "LEFT" or "RIGHT", (db.plateFillOpacity or 85) / 100
    o.spill, o.low = bar and 14 or 0, bar == nil and not w.liquidFirst
    local mode = db.plateDotColors
    local single = mode == "single"
    local count = single and 1 or math.min(#entries, MAX_SEGMENTS)
    local top = bar and 2 or 7 -- levels free between the fill and the cue layer
    local rgb
    if single then
        local r, g, b = ns.colorOf(db.plateFillColor, db.plateFillOpacity)
        rgb = { r, g, b }
    end
    for i = 1, count do
        local segment, entry = w.segments[i], entries[i]
        o.span = single and w.span or segment.texture
        o.mute = single and w.fill or segment.texture
        o.tuck = i > 1
        o.level = math.max(1, top + 1 - i)
        o.school, o.theme = entry.school, ns._liquidTheme(entry, mode, rgb, bar ~= nil)
        if LiquidFX.Sync(w, i, o) then segment.divider:Hide() end
    end
    LiquidFX.Keep(w, count)
    return LiquidFX.Has(w)
end

-- A DoT landed: moving fills speed up and particles, where they are switched on, burst.
local function stirPlateFX(w)
    if BIT.LiquidFX then BIT.LiquidFX.Splash(w, 0.6) end
    if w.scrollFx and w.scrollFx.enabled then
        w.scrollFx:AddEnergy(0.7)
    end
    if w.particlesFx and w.particlesFx.enabled then
        w.particlesFx:Burst(5, 0.95)
    end
end

function ns.flashPlate(w, r, g, b)
    if not BIT.BarFX or not w or not w.clip or not w.span then return end
    if BIT.LiquidFX and BIT.LiquidFX.Has(w) then return stirPlateFX(w) end -- a flash only washes a liquid out
    local layer = w.cueLayer or w.clip
    if BIT.BarFX.CreateSpanPunch then
        if not w.punch then
            w.punch = BIT.BarFX.CreateSpanPunch(w.clip, w.span, {
                layerHost = layer,
                levelOffset = 1,
                reverse = w.reverse == true,
            })
        end
        w.punch:SetReverse(w.reverse == true)
        w.punch:Play(r or 1, g or 1, b or 1)
    end
    if BIT.BarFX.CreateGlint then
        if not w.glint then
            w.glint = BIT.BarFX.CreateGlint(layer, w.span, {
                layerHost = layer,
                levelOffset = 1,
                duration = 0.85,
            })
        end
        if type(r) == "number" and type(g) == "number" and type(b) == "number" then
            w.glint:SetColor(r * 0.35 + 0.65, g * 0.35 + 0.65, b * 0.35 + 0.65)
        end
        local rev = w.reverse == true
        w.glint:Play(rev)
        if w.markerReveal then
            w.glintReveal = rev
            pendingMarkerReveals[w] = true
        end
    end
    stirPlateFX(w)
end

-- Lightweight BarFX on enemy nameplates (target plate always wins a slot).
local function syncPlateBarFX(w, entries, total, maxHealth, db, showMarker, unit, isTarget)
    if w.pinned then return end -- Focus.lua owns BarFX on its pinned widget set
    if isTarget == nil then
        local targetPlate = (unit ~= nil) and currentTargetPlate() or nil
        isTarget = (unit == nil) or w.isFixedTarget == true or (targetPlate ~= nil and w.plate == targetPlate)
    end
    if BIT.TextOverlay and w.healthBar then
        if showMarker then
            BIT.TextOverlay.Hold(w.healthBar, "dot", w.barStrata, math.min((w.barLevel or FALLBACK_LEVEL) + 35, 9999), w.plate)
        else
            BIT.TextOverlay.Release(w.healthBar, "dot")
        end
    end
    if not BIT.BarFX or not db then return end
    w.liquidFirst = isTarget
    local liquid = ns.syncPlateLiquid(w, entries, total, db, showMarker)
    local scrollPath = showMarker and not liquid and w.clip and BIT.BarFX.AttachScroll
        and not (BIT.GlobalReducedMotion and BIT.GlobalReducedMotion())
        and fxTexPath(db.plateFillTexture) or nil
    local wantPart = showMarker and db.particlesFx == true
    if not wantPart and not scrollPath then
        disablePlateFX(w, liquid)
        return
    end
    w.fxUnit = unit
    if not animatedPlateFX[w] then
        local targetPlate = (unit ~= nil) and currentTargetPlate() or nil
        local count, victim = 0, nil
        for other in pairs(animatedPlateFX) do
            if other.hidden then
                animatedPlateFX[other] = nil
            else
                count = count + 1
                if not victim and not other.isFixedTarget and not (targetPlate ~= nil and other.plate == targetPlate) then
                    victim = other
                end
            end
        end
        if count >= MAX_ANIMATED_PLATES then
            if isTarget and victim then
                disablePlateFX(victim, true) -- its liquid is not ours to take
            else
                disablePlateFX(w, liquid)
                return
            end
        end
    end
    local span = w.span or w.marker:GetStatusBarTexture()
    if not span then
        disablePlateFX(w, liquid)
        return
    end
    local lead = entries and entries[1] or nil
    if entries then
        for i = 1, #entries do
            if entries[i].school == 1 then lead = entries[i] break end
        end
    end
    local pr, pg, pb = ns.colorOf(db.plateFillColor, db.plateFillOpacity)
    if db.plateDotColors ~= "single" and lead then
        local lc = ns.dotColor(lead, db.plateDotColors)
        pr, pg, pb = lc[1], lc[2], lc[3]
    end
    local isPrev = (unit == nil)
    local visHost = (not isPrev) and w.healthBar or nil
    if scrollPath then
        if not w.scrollFx then
            w.scrollFx = BIT.BarFX.AttachScroll(w.clip, span, scrollPath, {
                layerHost = w.clip,
                barHost = w.healthBar,
                visibilityHost = visHost,
                levelOffset = 1,
                blend = "ADD",
                speedU = 0.09,
                speedV = 0.02,
            })
        else
            w.scrollFx:SetHost(w.clip, w.clip, w.healthBar, visHost)
            w.scrollFx:SetSpan(span, w.healthBar)
            w.scrollFx:SetTexture(scrollPath)
        end
        w.scrollFx:SetSpeed(w.reverse and -0.09 or 0.09, 0.02)
        w.scrollFx:SetColor(pr, pg, pb, 0.28 * ((db.plateFillOpacity or 85) / 100))
        w.scrollFx:SetEnabled(true)
    elseif w.scrollFx then
        w.scrollFx:SetEnabled(false)
    end
    if wantPart then
        local vert, rev = BIT.BarFX.BarAxis(w.marker)
        local dir = BIT.BarFX.Direction(vert, rev)
        local styleKey = BIT.BarFX.SchoolKey(lead and lead.school or nil, false)
        local prio = isTarget and 3 or 1
        if not w.particlesFx then
            -- Level +10 above w.marker (+9 -> +19): strictly above cueLayer (+18) and below HealPrediction (+20).
            w.particlesFx = BIT.BarFX.AttachParticles(w.marker, { barHost = w.healthBar, visibilityHost = visHost, anchorTex = span, direction = dir, poolSize = 8, levelOffset = 10, priority = prio, clampToBar = true, preview = isPrev })
        end
        w.particlesFx.preview = isPrev
        if w.particlesFx.SetPriority then w.particlesFx:SetPriority(prio) end
        w.particlesFx:SetHost(w.marker, nil, w.healthBar, visHost)
        w.particlesFx:SetAnchor(span, dir)
        w.particlesFx:SetStyle(styleKey, pr, pg, pb, 1)
        if liquid then
            w.particlesFx:SetDotIcons(entries, w.segments, db.plateDotColors == "single" and span or nil)
        else
            w.particlesFx:ClearIcons()
        end
        w.particlesFx:SetEnabled(true)
    elseif w.particlesFx then
        if w.particlesFx.Stop then w.particlesFx:Stop() else w.particlesFx:SetEnabled(false) end
    end
    animatedPlateFX[w] = true
end

local function hideWidgets(w)
    if w.hidden then return end
    w.hidden = true
    w.displayDamage = 0
    w.markerReveal = nil
    w.iconReveal = nil
    w.glintReveal = nil
    w._lastTotal, w._lastScale = 0, nil
    pendingMarkerReveals[w] = nil
    animatingPlates[w] = nil
    if w.punch then w.punch:Stop() end
    if w.glint then w.glint:Stop() end
    if BIT.TextOverlay and w.healthBar then BIT.TextOverlay.Release(w.healthBar, "dot") end
    disablePlateFX(w)
    w.animScale, w.animTarget, w.animShown, w.animCount, w.animMaxHealth, w.animMoving, w.animHold = nil, 0, 0, 0, nil, false, 0
    if w.gateItems then
        for _, item in pairs(w.gateItems) do item.damage = 0 end
    end
    if (ns.Retail or ns.RogueNative) and (ns.Retail or ns.RogueNative).UpdatePoisonOffset then (ns.Retail or ns.RogueNative).UpdatePoisonOffset(w.plate) end
    w.marker:SetValue(0)
    for i = 1, #w.segments do
        local segment = w.segments[i]
        segment.target, segment.shown, segment.planName = 0, 0, nil
        if not segment.idle then
            segment.idle = true
            segment.bar:SetMinMaxValues(0, 1)
            segment.bar:SetValue(0)
            segment.texture:Hide()
            segment.divider:Hide()
            if segment.refresh then segment.refresh:Hide() end
        end
    end
    w.marker:SetAlpha(1)
    w.marker:Hide()
    w.iconWindow:Hide()
    w.iconArmed = nil
    if w.iconPulse and w.iconPulseOn then
        w.iconPulseOn = false
        pcall(w.iconPulse.Stop, w.iconPulse)
    end
end

local function drawPlateBody(w, entries, total, maxHealth, health, db, iconOnly, unit, daylightTint, perDot, count)
    local scaleKey
    if unit ~= nil then
        scaleKey = ns.Internals and ns.Internals.unitKey and ns.Internals.unitKey(unit) or unit
    else
        scaleKey = "preview"
    end
    local smooth = db.smoothMotion == true
    local fresh = scaleKey ~= w.animScale
    local prevTarget = w.animTarget
    w.animScale, w.animTarget, w.animCount = scaleKey, total, count
    w.animDaylightTint, w.animIconOnly, w.animMaxHealth = daylightTint, iconOnly, maxHealth
    if not smooth then
        w.animShown = total
        w.animHold = 0
    elseif fresh then
        w.animShown = math.min(total, SMOOTH_SEED)
        w.animHold = 0
    elseif BIT.BarFX and total > (w.animShown or 0) + 1 and total > (prevTarget or 0) + 1 then
        w.animHold = 0.10
    elseif total <= (w.animShown or 0) then
        w.animHold = 0
    end
    w.marker:SetMinMaxValues(0, maxHealth)
    w.marker:SetValue(w.animShown)
    local moving = w.animShown ~= w.animTarget or (w.animHold or 0) > 0
    -- Aura-gated segments (RogueAuras.lua): where each DoT segment sits, and which of them its aura-gated twin draws.
    -- A liquid draws them all itself: the game's own twin is a flat texture that would lie over it.
    local gateApi = ns.RogueNative
    local items = gateApi and gateApi.Covers and (w.gateItems or {}) or nil
    local liquid = items ~= nil and not daylightTint and not iconOnly and db.showMarkers and ns._liquidOn()
    if items then
        w.gateItems = items
        for _, item in pairs(items) do item.damage = 0 end
    end
    local running, prevShown = 0, 0
    for i = 1, #w.segments do
        local segment = w.segments[i]
        local entry = i <= count and entries[i] or nil
        local covered = false
        if i <= count then
            running = running + entry.damage
            -- The last segment also covers any DoTs beyond MAX_SEGMENTS.
            if i == count then running = total end
            segment.target = running
            if not smooth then
                segment.shown = running
            elseif fresh or segment.idle then
                segment.shown = math.min(running, prevShown + SMOOTH_SEED)
            end
            if segment.shown ~= segment.target then moving = true end
            if items and not daylightTint and not iconOnly and entry.name then
                local item = items[entry.name]
                if not item then
                    item = {}
                    items[entry.name] = item
                end
                local segDmg = math.max(0, segment.shown - prevShown)
                if segDmg <= 0 and entry.damage > 0 then segDmg = math.min(entry.damage, SMOOTH_SEED) end
                item.offset, item.damage = prevShown, segDmg
                segment.planName = entry.name
                -- An estimate made while casting has no aura yet (the twin is shown by the game only once the
                -- DoT lands): keep drawing it.
                covered = not liquid and not entry.provisional and gateApi.Covers(w.plate, entry.name, w.reverse)
                if liquid then item.damage, segment.planName = 0, nil end
            else
                segment.planName = nil
            end
            prevShown = segment.shown
            local color = ns.dotColor(entry, db.plateDotColors)
            segment.texture:SetVertexColor(color[1], color[2], color[3], db.plateFillOpacity / 100)
            segment.bar:SetMinMaxValues(0, maxHealth)
            segment.bar:SetValue(segment.shown)
            segment.idle = false
            segment._covered = covered
            segment.texture:SetShown(not covered)
            segment.divider:SetShown(db.segmentDividers and not covered and i < count or false)
            if segment.refresh then
                segment.refresh:SetShown(entry.refreshDue and db.refreshCue ~= false or false)
            end
        else
            segment.target, segment.shown, segment.planName = 0, 0, nil
            if not segment.idle then
                segment.idle = true
                segment.bar:SetMinMaxValues(0, 1)
                segment.bar:SetValue(0)
                segment.texture:Hide()
                segment.divider:Hide()
                if segment.refresh then segment.refresh:Hide() end
            end
        end
    end
    w.animMoving = moving
    if items then gateApi.SetPlan(w.plate, items, w.reverse) end
    local anyDue = false
    if not perDot and db.refreshCue ~= false then
        for i = 1, #entries do
            if entries[i].refreshDue then anyDue = true; break end
        end
    end
    if w.refresh then w.refresh:SetShown(anyDue) end
    local lethal = ns.lethalDamage and ns.lethalDamage(entries, false) or total
    w.iconBar:SetMinMaxValues(0, health)
    w.iconBar:SetValue(lethal)
    if w.swing and db.swingKill then
        local swingTotal = unit ~= nil and (ns.lethalDamage and ns.lethalDamage(entries, true) or total) or lethal
        ns.SwingIcon.Draw(w.swing, health, swingTotal)
    end
end

-- Draws one plate's widgets. maxHealth and health may be secret (real plates) or plain (the options preview):
-- they only ever go into StatusBar min/max, never into Lua math. Returns false if drawing failed.
local function drawPlate(w, entries, total, maxHealth, health, db, iconOnly, unit, daylightTint, daylightSkull)
    if w.refused then
        hideWidgets(w)
        return false
    end
    keepAbove(w)
    applyStyle(w, db)
    if w.refused then
        hideWidgets(w)
        return false
    end
    local showMarker = db.showMarkers and not iconOnly and not daylightTint
    local perDot = db.plateDotColors ~= "single"
    local count = perDot and math.min(#entries, MAX_SEGMENTS) or 0
    local ok = pcall(drawPlateBody, w, entries, total, maxHealth, health, db, iconOnly, unit, daylightTint, perDot, count)
    if not ok then
        hideWidgets(w)
        return false
    end
    w.hidden = false
    if showMarker then
        if not w.marker:IsShown() then
            -- Lay out a hidden -> shown StatusBar invisibly for one frame so stale/unlaid-out
            -- StatusBarTexture geometry never flashes at full/previous-mob width on DoT apply.
            w.marker:SetAlpha(0)
            w.marker:Show()
            w.markerReveal = true
            pendingMarkerReveals[w] = true
        end
    else
        w.markerReveal = nil
        w.glintReveal = nil
        if not w.iconReveal then pendingMarkerReveals[w] = nil end
        w.marker:SetAlpha(1)
        w.marker:Hide()
    end
    animatingPlates[w] = (showMarker and w.animMoving) and true or nil
    w.displayDamage = showMarker and (w.animShown or total) or 0
    local isTarget = false
    if not w.pinned then
        local targetPlate = (unit ~= nil) and currentTargetPlate() or nil
        isTarget = (unit == nil) or w.isFixedTarget == true or (targetPlate ~= nil and w.plate == targetPlate)
        syncPlateBarFX(w, entries, total, maxHealth, db, showMarker, unit, isTarget)
        local prevTotal = w._lastTotal or 0
        local prevScale = w._lastScale
        local curScale = w.animScale
        w._lastTotal = showMarker and (total or 0) or 0
        w._lastScale = showMarker and curScale or nil
        local landed = showMarker and isTarget and BIT.BarFX and total and total > 0
            and (prevTotal <= 0 or (prevScale == curScale and total > prevTotal + 1.5))
        if landed and db.plateFlash ~= true then
            stirPlateFX(w)
        elseif landed then
            local fr, fg, fb = 1, 1, 1
            if db.plateDotColors == "single" then
                fr, fg, fb = ns.colorOf(db.plateFillColor, db.plateFillOpacity)
            elseif entries and #entries > 0 then
                local newest = entries[1]
                for i = 2, #entries do
                    if (entries[i].appliedAt or 0) >= (newest.appliedAt or 0) then newest = entries[i] end
                end
                local c = ns.dotColor(newest, db.plateDotColors)
                fr, fg, fb = c[1], c[2], c[3]
            end
            ns.flashPlate(w, fr, fg, fb)
        end
    end
    if (ns.Retail or ns.RogueNative) and (ns.Retail or ns.RogueNative).UpdatePoisonOffset then (ns.Retail or ns.RogueNative).UpdatePoisonOffset(w.plate, maxHealth) end
    -- UI-3: the kill icon is part of the marker set: with showMarkers off it
    -- must hide too, not linger alone on the plate.
    -- A window going hidden -> shown renders one frame with the icon bar's stale/unlaid-out fill (full width),
    -- flashing the icon on every new DoT. Show it transparent first; the next OnUpdate frame (or next draw) reveals it.
    if not (db.showMarkers and db.nameplateMode == "markerIcon" and not daylightSkull
        and (not unit or not ns.shielded(unit, entries))) then
        w.iconWindow:Hide()
        w.iconArmed = nil
        w.iconReveal = nil
        w._wasLethal = false
        w.iconPopPending = nil
        if not w.markerReveal and not w.glintReveal then pendingMarkerReveals[w] = nil end
        if w.iconPulse and w.iconPulseOn then
            w.iconPulseOn = false
            pcall(w.iconPulse.Stop, w.iconPulse)
        end
    else
        local lethal = ns.lethalDamage and ns.lethalDamage(entries, false) or total
        local nowLethal = not isSecret(health) and type(health) == "number" and health > 0 and lethal >= health
        if w.iconArmed then
            w.iconWindow:SetAlpha(1)
            if w.iconReveal then
                w.iconReveal = nil
                if not w.markerReveal and not w.glintReveal then pendingMarkerReveals[w] = nil end
            end
            if nowLethal and (not w._wasLethal or w.iconPopPending) then
                w._wasLethal = true
                w.iconPopPending = nil
                if unit ~= nil and BIT.BarFX and BIT.BarFX.PopIn
                    and not (BIT.GlobalReducedMotion and BIT.GlobalReducedMotion()) then
                    BIT.BarFX.PopIn(w.iconWindow, 1.32)
                end
            elseif not nowLethal then
                w._wasLethal = false
                w.iconPopPending = nil
            end
        else
            w.iconWindow:SetAlpha(0)
            w.iconWindow:Show()
            w.iconArmed = true
            w.iconReveal = true
            w._wasLethal = nowLethal and true or false
            w.iconPopPending = (nowLethal and unit ~= nil) and true or nil
            pendingMarkerReveals[w] = true
        end
        if w.iconPulse then
            local wantPulse = db.skullPulse == true
            if wantPulse ~= (w.iconPulseOn == true) then
                w.iconPulseOn = wantPulse
                if wantPulse then pcall(w.iconPulse.Play, w.iconPulse) else pcall(w.iconPulse.Stop, w.iconPulse) end
            end
        end
    end
    return true
end

-- hangOn: a frame the marker should hang on instead of the widget host (the focus frame's bar, see Focus.lua). A marker
-- hung on the screen was never drawn on the unit frames of the Forever client; one on its bar is. The unit frames'
-- bars cannot be reparented to in combat, so the move waits for the end of it.
local function widgetsFor(plate, healthBar, hangOn)
    local w = widgetsByPlate[plate]
    if w then
        local host = BIT.Plate.WidgetHost(plate)
        if w.host ~= host then
            w.host = host
            w.iconWindow:SetParent(host)
            w.barLevel, w.barStrata = nil, nil
        end
        local want = hangOn or host
        if w.markerHost ~= want then
            -- only a bar of a unit frame is off limits in combat: a plate's host is moved to whenever it changes, as before
            local restricted = hangOn ~= nil or w.hungOn ~= nil
            if not (restricted and type(InCombatLockdown) == "function" and InCombatLockdown()) then
                w.marker:SetParent(want)
                w.markerHost, w.hungOn = want, hangOn
                w.barLevel, w.barStrata = nil, nil
                fitMarker(w, true)
            end
        end
        if hangOn and BIT.OwnOverlays then BIT.OwnOverlays[w.marker] = true end
        if w.healthBar == healthBar then
            fitMarker(w)
            return w
        end
        -- UI-1: the client recycles the plate frame between mobs with a new
        -- health bar object. Reuse the single widget set and re-anchor it
        -- instead of building a second set and leaking the first.
        if BIT.TextOverlay and w.healthBar then BIT.TextOverlay.Release(w.healthBar, "dot") end
        w.healthBar = healthBar
        w.barLevel, w.barStrata = nil, nil
        w._lastTotal, w._lastScale = 0, nil
        fitMarker(w, true)
        -- the icon is anchored to w.healthBar in applyStyle, which exits
        -- early when the style signature is unchanged: force it to re-run
        -- so the icon follows the marker to the new bar.
        w.signature = nil
        return w
    end
    return createWidgets(plate, healthBar)
end

-- The options window's mock nameplate: { plate, healthBar } plus its preview state ({ health, dots } in % of
-- max health), or nil. Drawn by the same code as real plates, with plain numbers.
local previewPlate, previewState

local function updatePlate(unit, plate, db)
    local w0 = widgetsByPlate[plate]
    -- A plate with no DoT is the common case: it hides at once, before the death check below.
    local entries, total = ns.dotBreakdownForUnit(unit)
    if total <= 0 then
        if w0 then hideWidgets(w0) end
        return
    end
    -- UI-2: a dead mob's marker must hide at once, not hang until expiry.
    -- Read defensively: on Forever the answer can be secret in combat,
    -- and a secret must never hide a living mob's marker (nor error out).
    if type(UnitIsDeadOrGhost) == "function" then
        local ok, dead = pcall(UnitIsDeadOrGhost, unit)
        if ok and not isSecret(dead) and dead == true then
            if w0 then hideWidgets(w0) end
            return
        end
    end
    local healthBar, barPath = findHealthBar(plate, unit)
    if BIT.SABCompat and type(BIT.SABCompat.Draws) == "function" and not (previewPlate and previewState) then
        local isBlizzBar = isBlizzardPlateBar(plate, healthBar, barPath)
        local sabSkip = (isBlizzBar and BIT.SABCompat.Draws("dots", "plate"))
            or (not isBlizzBar and healthBar ~= nil and BIT.SABCompat.Draws("dots", "plateExternal", healthBar))
        if sabSkip then
            if w0 then hideWidgets(w0) end
            return
        end
    end
    if healthBar and refusedBars[healthBar] then healthBar = nil end
    local iconOnly = not healthBar
    if iconOnly and db.nameplateMode ~= "markerIcon" then
        if w0 then hideWidgets(w0) end
        return
    end
    -- Without a visible bar (or on a bar that refused anchoring), seat only the kill icon beside the plate.
    local w = widgetsFor(plate, healthBar or plate)
    if w.refused and healthBar and healthBar ~= plate then
        iconOnly = true
        if db.nameplateMode ~= "markerIcon" then
            hideWidgets(w)
            return
        end
        w = widgetsFor(plate, plate)
    end
    local daylightTint, daylightSkull = false, false
    if not iconOnly and healthBar and BIT.Plate.DaylightDotDisplay then
        daylightTint, daylightSkull = BIT.Plate.DaylightDotDisplay("nameplate", unit, healthBar)
    end
    local okMax, maxHp = pcall(UnitHealthMax, unit)
    local okHp, curHp = pcall(UnitHealth, unit)
    if not (okMax and okHp) then return end
    drawPlate(w, entries, total, maxHp, curHp, db, iconOnly, unit, daylightTint, daylightSkull)
end

-- For Focus.lua: the same widgets on another health bar (the focus frame's), hosted by a frame of its own.
-- A widget set marked pinned belongs to its owner, which hides it itself: the plate refresh leaves it alone.
ns.barMarker = { widgetsFor = widgetsFor, draw = drawPlate, hide = hideWidgets }

function ns.nameplateDamageBase(plate, bar)
    local w = widgetsByPlate[plate]
    return w and w.healthBar == bar and w.displayDamage or 0
end

function ns.setPlatePreview(host, state)
    local old = previewPlate
    previewPlate, previewState = host, state
    ns._platePreviewing = host ~= nil and state ~= nil
    if ns._platePreviewing and ns.wake then ns.wake() end
    if old and not host then
        local w = widgetsByPlate[old.plate]
        if w then hideWidgets(w) end
    end
end

-- Exposed for Execute.lua's enemy nameplate execute icons.
ns.plateHealthBar = findHealthBar
ns.platePreview = function() return previewState and previewPlate or nil end

local function fireCombatOnPlate(w, isCrit, key, school)
    if not w or w.hidden then return end
    if BIT.LiquidFX and BIT.LiquidFX.Has(w) then
        BIT.LiquidFX.Splash(w, isCrit and 0.6 or 0.25, isCrit, ns.db and ns.db.plateDotColors ~= "single" and school or nil)
        if w.particlesFx and w.particlesFx.enabled then w.particlesFx:IconBurst(key, isCrit and 3 or 1) end
        return
    end
    if w.scrollFx and w.scrollFx.enabled then
        w.scrollFx:AddEnergy(isCrit and 0.9 or 0.6)
    end
    local part = w.particlesFx and w.particlesFx.enabled and w.particlesFx or nil
    local sameStyle = part and key ~= nil and part.styleKey == key
    if isCrit then
        if sameStyle then
            if key == "bleed" then part:TriggerCrit() else part:Burst(4, 1.15) end
        end
    else
        if sameStyle then part:Burst(2, 0.7) end
    end
end

-- Fires DoT tick splashes and bleed crit gushes on the target's nameplate (Platynator's fixed target display too,
-- and the /upt mock plate during Simulate).
function ns._onPlateCombatFX(isCrit, school)
    local key = BIT.BarFX and BIT.BarFX.SchoolKey(school, false) or nil
    local w
    if previewPlate and previewState then
        w = widgetsByPlate[previewPlate.plate]
    else
        local plate = currentTargetPlate()
        if plate then w = widgetsByPlate[plate] end
    end
    fireCombatOnPlate(w, isCrit, key, school)
    if not (previewPlate and previewState) and BIT.Plate and type(BIT.Plate.TargetDisplayHost) == "function" then
        local fixedHost = BIT.Plate.TargetDisplayHost()
        local fw = fixedHost and widgetsByPlate[fixedHost] or nil
        if fw and fw ~= w then fireCombatOnPlate(fw, isCrit, key, school) end
    end
end

local function updatePreviewPlate(db)
    if type(previewPlate.healthBar.SetReverseFill) == "function" then
        previewPlate.healthBar:SetReverseFill(db.plateFillDirection == "rtl")
    end
    local entries, total = {}, 0
    for _, dot in ipairs(previewState.dots) do
        if dot.damage > 0 then
            table.insert(entries, dot)
            total = total + dot.damage
        end
    end
    local w = widgetsFor(previewPlate.plate, previewPlate.healthBar)
    -- UI-4: a dead mock shows "Target died", not widgets on a corpse.
    if total <= 0 or db.nameplateMode == "off" or (previewState.health or 1) <= 0 then return hideWidgets(w) end
    drawPlate(w, entries, total, 100, math.max(previewState.health, 0.01), db)
end

local seenPlates = {}
local EMPTY_PLATES = {}

-- Platynator's fixed target display (DoesItDie 6101b81): the target's marker and kill icon are drawn a second
-- time on that display's bar, in the nameplate look. The widgets hang off Plate.TargetDisplayHost() (not the
-- plate's host and not a Blizzard plate), and seenPlates hides them as soon as no fixed display shows.
local function updatePlatyTarget(unit, plate, db)
    if type(Platynator) ~= "table" or not BIT.Plate.TargetDisplayBar then return end
    local entries, total = ns.dotBreakdownForUnit(unit)
    if total <= 0 then return end
    if type(UnitIsDeadOrGhost) == "function" then
        local ok, dead = pcall(UnitIsDeadOrGhost, unit)
        if ok and not isSecret(dead) and dead == true then return end
    end
    local ok, bar = pcall(BIT.Plate.TargetDisplayBar, plate, unit)
    if not ok or type(bar) ~= "table" or refusedBars[bar] then return end
    local host = BIT.Plate.TargetDisplayHost and BIT.Plate.TargetDisplayHost()
    if not host then return end
    if BIT.SABCompat and type(BIT.SABCompat.Draws) == "function" and not (previewPlate and previewState)
        and BIT.SABCompat.Draws("dots", "plateExternal", bar) then
        local w0 = widgetsByPlate[host]
        if w0 then hideWidgets(w0) end
        return
    end
    seenPlates[host] = true
    local fw = widgetsFor(host, bar)
    fw.isFixedTarget = true
    local okMax, maxHp = pcall(UnitHealthMax, unit)
    local okHp, curHp = pcall(UnitHealth, unit)
    if not (okMax and okHp) then return end
    drawPlate(fw, entries, total, maxHp, curHp, db, false, unit)
end

local function refreshPlates()
    local db = ns.db
    for k in pairs(seenPlates) do seenPlates[k] = nil end
    if db and previewPlate and previewState then
        seenPlates[previewPlate.plate] = true
        updatePreviewPlate(db)
    end
    if db and db.nameplateMode ~= "off" and C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        -- The target's plate, by frame (UnitIsUnit is secret in dungeons), for Platynator's fixed target display.
        local targetPlate
        local okTE, targetExists = pcall(UnitExists, "target")
        if type(Platynator) == "table" and okTE and not isSecret(targetExists) and targetExists then
            local ok, found = pcall(C_NamePlate.GetNamePlateForUnit, "target")
            if ok and not isSecret(found) and type(found) == "table" then targetPlate = found end
        end
        for unit in pairs(BIT.Plate and BIT.Plate.VisibleUnits or EMPTY_PLATES) do
            local okE, exists = pcall(UnitExists, unit)
            if okE and not isSecret(exists) and exists then
                local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
                local forbidden = false
                if ok and not isSecret(plate) and type(plate) == "table" and type(plate.IsForbidden) == "function" then
                    local okF, f = pcall(plate.IsForbidden, plate)
                    forbidden = okF and not isSecret(f) and f == true
                end
                if ok and not isSecret(plate) and type(plate) == "table" and not forbidden then
                    seenPlates[plate] = true
                    pcall(updatePlate, unit, plate, db)
                    if plate == targetPlate then pcall(updatePlatyTarget, unit, plate, db) end
                end
            end
        end
    end
    for plate, w in pairs(widgetsByPlate) do
        if not seenPlates[plate] and not w.pinned then hideWidgets(w) end
    end
end

function ns.refreshPlates()
    if not ns.off then pcall(refreshPlates) end
end

if BIT.Style and type(BIT.Style.Subscribe) == "function" then
    BIT.Style.Subscribe("*", function()
        if not ns.off then pcall(refreshPlates) end
    end)
end

-- Immediate single-plate update on DoT cast/reveal so the plate plan and gated twin switch cleanly
-- in the same frame non-gated native segments step aside, without waiting for the 0.2s poll.
function ns.refreshPlateForKey(key)
    local db = ns.db
    if not db or db.nameplateMode == "off" or not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
    local unit = key and ns._unitForKey and ns._unitForKey(key) or nil
    if not unit then return end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    local forbidden = false
    if ok and not isSecret(plate) and type(plate) == "table" and type(plate.IsForbidden) == "function" then
        local okF, f = pcall(plate.IsForbidden, plate)
        forbidden = okF and not isSecret(f) and f == true
    end
    if not (ok and not isSecret(plate) and type(plate) == "table" and not forbidden) then return end
    local plateUnit = ns._plateTokenFor and ns._plateTokenFor(unit) or unit
    if not plateUnit or not plateUnit:match("^nameplate%d+$") then return end
    local okE, exists = pcall(UnitExists, plateUnit)
    if not okE or isSecret(exists) or not exists then return end
    pcall(updatePlate, plateUnit, plate, db)
    local okTE, targetExists = pcall(UnitExists, "target")
    if type(Platynator) == "table" and okTE and not isSecret(targetExists) and targetExists then
        local okT, targetPlate = pcall(C_NamePlate.GetNamePlateForUnit, "target")
        if okT and targetPlate == plate then pcall(updatePlatyTarget, plateUnit, plate, db) end
    end
end

local function animatePlate(w, elapsed)
    if w.hidden or not w.marker:IsShown() then return false end
    local hold = w.animHold or 0
    if hold > 0 then
        if elapsed >= hold then
            elapsed = elapsed - hold
            w.animHold = 0
        else
            w.animHold = hold - elapsed
            return true
        end
    end
    local moved = false
    if w.animShown ~= w.animTarget then
        w.animShown = approach(w.animShown, w.animTarget, elapsed)
        w.marker:SetValue(w.animShown)
        moved = true
    end
    local count = w.animCount or 0
    local items = (not w.animDaylightTint and not w.animIconOnly) and w.gateItems or nil
    local prevShown = 0
    for i = 1, count do
        local segment = w.segments[i]
        if segment.shown ~= segment.target then
            segment.shown = approach(segment.shown, segment.target, elapsed)
            segment.bar:SetValue(segment.shown)
            moved = true
        end
        if items and segment.planName then
            local item = items[segment.planName]
            if item then
                local segDmg = math.max(0, segment.shown - prevShown)
                if segDmg <= 0 and segment.target > prevShown then segDmg = SMOOTH_SEED end
                item.offset, item.damage = prevShown, segDmg
            end
        end
        prevShown = segment.shown
    end
    if moved then
        w.displayDamage = w.animShown
        local gateApi = ns.RogueNative
        if items and gateApi and gateApi.SetPlan then
            gateApi.SetPlan(w.plate, items, w.reverse)
        end
        local rn = ns.Retail or ns.RogueNative
        if rn and rn.UpdatePoisonOffset then
            rn.UpdatePoisonOffset(w.plate, w.animMaxHealth)
        end
    end
    return moved
end

local driver = CreateFrame("Frame")
local sinceUpdate = 0
local animAcc = 0
local ANIM_STEP = 1 / 60
local reportedError = false
driver:SetScript("OnUpdate", function(self, elapsed)
    -- switched off in UsefulPlatesAndTooltips (Core.lua decides at ADDON_LOADED): stop for good
    if ns.off then self:SetScript("OnUpdate", nil) return end
    if next(pendingMarkerReveals) ~= nil then
        for w in pairs(pendingMarkerReveals) do
            pendingMarkerReveals[w] = nil
            if w.markerReveal then
                w.markerReveal = nil
                if w.marker:IsShown() then w.marker:SetAlpha(1) end
            end
            if w.iconReveal then
                w.iconReveal = nil
                if w.iconArmed and w.iconWindow:IsShown() then
                    w.iconWindow:SetAlpha(1)
                    if w.iconPopPending then
                        w.iconPopPending = nil
                        if BIT.BarFX and BIT.BarFX.PopIn
                            and not (BIT.GlobalReducedMotion and BIT.GlobalReducedMotion()) then
                            BIT.BarFX.PopIn(w.iconWindow, 1.32)
                        end
                    end
                end
            end
            if w.glintReveal ~= nil then
                local rev = w.glintReveal
                w.glintReveal = nil
                if w.glint and not w.glint.playing then w.glint:Play(rev) end
            end
        end
    end
    if next(animatingPlates) ~= nil then
        -- Cap smooth nameplate interpolation to 60 Hz (cuts 144-240 FPS SetValue / SetPlan traffic by 60-75%).
        animAcc = animAcc + elapsed
        if animAcc >= ANIM_STEP then
            local dt = animAcc
            animAcc = 0
            for w in pairs(animatingPlates) do
                local ok, moving = pcall(animatePlate, w, dt)
                if not ok or not moving then
                    animatingPlates[w] = nil
                    w.animMoving = false
                end
            end
        end
    else
        animAcc = 0
    end
    sinceUpdate = sinceUpdate + elapsed
    if sinceUpdate < UPDATE_INTERVAL then return end
    sinceUpdate = 0
    local ok, err = pcall(refreshPlates)
    if not ok and not reportedError and ns.trace then
        reportedError = true
        ns.trace("ERROR in nameplate update: " .. tostring(err))
        ns.print("Nameplate display error (logged): " .. tostring(err))
    end
end)
if ns.addDriver then ns.addDriver(driver) end
if BIT.Perf then BIT.Perf.Watch(driver, "OnUpdate", "DoTInfo.plates") end
if BIT.SABCompat and type(BIT.SABCompat.OnChange) == "function" then
    BIT.SABCompat.OnChange(function()
        if not ns.off then pcall(refreshPlates) end
    end)
end

local function testBar(i)
    if not testBars[i] then
        local bar = createOverlayFrame("StatusBar", nil, UIParent)
        bar:SetSize(TEST_BAR_WIDTH, TEST_BAR_HEIGHT)
        bar:SetStatusBarTexture(WHITE)
        bar:SetStatusBarColor(1, 0, 1, 1)
        bar:SetFrameStrata("HIGH")
        local back = bar:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints()
        back:SetColorTexture(0, 0, 0, 0.8)
        bar:Hide()
        testBars[i] = bar
    end
    return testBars[i]
end

local hider = CreateFrame("Frame")
hider:Hide()
hider:SetScript("OnUpdate", function(self)
    if GetTime() < hideTestBarsAt then return end
    for _, bar in ipairs(testBars) do bar:Hide() end
    self:Hide()
end)

-- Checks one nameplate unit; returns a log line and whether the test bar could be shown.
local function probePlate(unit, index)
    local parts = { unit }
    table.insert(parts, "guid=" .. call(UnitGUID, unit))
    table.insert(parts, "attackable=" .. call(UnitCanAttack, "player", unit))
    table.insert(parts, "health=" .. call(UnitHealth, unit))
    table.insert(parts, "max=" .. call(UnitHealthMax, unit))

    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then
        table.insert(parts, "plate API missing")
        return table.concat(parts, " "), false
    end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not ok then
        table.insert(parts, "plate: error " .. tostring(plate))
        return table.concat(parts, " "), false
    end
    if not plate then
        table.insert(parts, "plate: nil")
        return table.concat(parts, " "), false
    end
    local forbidden = plate.IsForbidden and plate:IsForbidden()
    table.insert(parts, "forbidden=" .. tostring(forbidden))
    if forbidden then return table.concat(parts, " "), false end

    local healthBar, path = findHealthBar(plate, unit)
    table.insert(parts, "healthBar=" .. path)
    if BIT.Plate and BIT.Plate.PlatynatorProbe then
        local platyInfo = BIT.Plate.PlatynatorProbe(plate, unit)
        if platyInfo then table.insert(parts, "platyForUnit=" .. platyInfo) end
    end
    if BIT.Plate and BIT.Plate.TargetDisplayBar then
        local okTarget, targetPlate = pcall(C_NamePlate.GetNamePlateForUnit, "target")
        if okTarget and targetPlate == plate then
            local okBar, targetBar = pcall(BIT.Plate.TargetDisplayBar, plate, unit, true)
            table.insert(parts, "platyTarget=" .. (okBar and targetBar and geometry(targetBar) or "none"))
        end
    end
    local function layout(name, region)
        table.insert(parts, name .. "=" .. geometry(region))
    end
    layout("plateRect", plate)
    layout("unitRect", plate.UnitFrame)
    layout("containerRect", plate.UnitFrame and plate.UnitFrame.HealthBarsContainer)
    if healthBar then
        table.insert(parts, "barForbidden=" .. tostring(healthBar.IsForbidden and healthBar:IsForbidden() or false))
        table.insert(parts, "barSize=" .. call(healthBar.GetWidth, healthBar) .. "x" .. call(healthBar.GetHeight, healthBar))
        table.insert(parts, "barScale=" .. call(healthBar.GetEffectiveScale, healthBar))
        table.insert(parts, "barVisible=" .. call(healthBar.IsVisible, healthBar))
        layout("barRect", healthBar)
        local textureOK, texture = pcall(healthBar.GetStatusBarTexture, healthBar)
        if textureOK then layout("barFillRect", texture) end
        layout("barBackgroundRect", healthBar.bgTexture)
        layout("selectedBorderRect", healthBar.selectedBorder)
    end
    -- Where the marker has to be drawn above: the frame levels and strata of the plate, its unit frame, the
    -- bar, the bar's own child frames, and the marker if there is one.
    local function layer(name, f)
        if type(f) ~= "table" then return end
        table.insert(parts, name .. "=" .. call(f.GetFrameStrata, f) .. "/" .. call(f.GetFrameLevel, f))
    end
    layer("plateLayer", plate)
    layer("unitFrameLayer", plate.UnitFrame)
    layer("barLayer", healthBar)
    if healthBar and healthBar.GetChildren then
        local children = { pcall(healthBar.GetChildren, healthBar) }
        for i = 2, #children do layer("barChild" .. (i - 1), children[i]) end
    end
    local w = widgetsByPlate[plate]
    if w then
        layer("markerLayer", w.marker)
        table.insert(parts, "markerShown=" .. call(w.marker.IsShown, w.marker))
        table.insert(parts, "markerSize=" .. call(w.marker.GetWidth, w.marker) .. "x" .. call(w.marker.GetHeight, w.marker))
        table.insert(parts, "markerScale=" .. call(w.marker.GetEffectiveScale, w.marker))
        table.insert(parts, "markerVisible=" .. call(w.marker.IsVisible, w.marker))
        layout("markerRect", w.marker)
        layout("spanRect", w.span)
        layout("fillRect", w.fill)
        layout("segmentBarRect", w.segments[1].bar)
        layout("segmentEndRect", w.segments[1].fillEnd)
        layout("segmentTextureRect", w.segments[1].texture)
    end

    local bar = testBar(index)
    bar:ClearAllPoints()
    local anchorOK, anchorErr = pcall(bar.SetPoint, bar, "BOTTOM", plate, "TOP", 0, 2)
    table.insert(parts, "anchorPlate=" .. (anchorOK and "ok" or ("error " .. tostring(anchorErr))))
    if healthBar then
        if type(healthBar.GetInheritableForbiddenAspects) == "function" then
            local layoutPath = (Enum and Enum.ScriptObjectPropagationPath and Enum.ScriptObjectPropagationPath.Layout) or 1
            table.insert(parts, "barAspects=" .. call(healthBar.GetInheritableForbiddenAspects, healthBar, layoutPath))
        end
        local probeAnchor = testBar(MAX_PLATES + 1)
        probeAnchor:ClearAllPoints()
        local ok2, err2 = pcall(probeAnchor.SetPoint, probeAnchor, "TOPLEFT", healthBar, "TOPLEFT")
        table.insert(parts, "anchorHealthBar=" .. (ok2 and "ok" or ("error " .. tostring(err2))))
        probeAnchor:ClearAllPoints()
        probeAnchor:Hide()
    end
    local feedOK, feedErr = pcall(function()
        bar:SetMinMaxValues(0, UnitHealthMax(unit))
        bar:SetValue(UnitHealth(unit))
    end)
    table.insert(parts, "feedHealth=" .. (feedOK and "ok" or ("error " .. tostring(feedErr))))

    local shown = anchorOK and feedOK
    if shown then bar:Show() end
    return table.concat(parts, " "), shown
end

function ns.probeNameplates()
    local inInstance, instanceType = IsInInstance()
    local metadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    ns.trace("PLATES geometryProbe=2 version=" .. call(metadata, ADDON_NAME, "Version")
        .. " retail=" .. tostring(ns.Retail ~= nil) .. " build=" .. call(GetBuildInfo)
        .. " UIParent=" .. geometry(UIParent))
    local getCVar = C_CVar and C_CVar.GetCVar or GetCVar
    local settings = {}
    for _, name in ipairs({ "nameplateSize", "nameplateStyle", "nameplateGlobalScale",
        "NamePlateHorizontalScale", "NamePlateVerticalScale", "nameplateSelectedScale",
        "nameplateMinScale", "nameplateMaxScale", "uiScale", "useUiScale" }) do
        table.insert(settings, name .. "=" .. call(getCVar, name))
    end
    ns.trace("PLATES settings " .. table.concat(settings, " "))
    ns.trace(string.format("PLATES probe: C_NamePlate=%s GetNamePlateForUnit=%s instance=%s (%s) inCombat=%s",
        tostring(C_NamePlate ~= nil), tostring(C_NamePlate ~= nil and C_NamePlate.GetNamePlateForUnit ~= nil),
        tostring(inInstance), tostring(instanceType), call(UnitAffectingCombat, "player")))
    for _, bar in ipairs(testBars) do bar:Hide() end

    local found, shown = 0, 0
    for i = 1, MAX_PLATES do
        local unit = "nameplate" .. i
        if UnitExists(unit) then
            found = found + 1
            local line, ok = probePlate(unit, found)
            ns.trace("PLATES " .. line)
            if ok then shown = shown + 1 end
        end
    end

    hideTestBarsAt = GetTime() + TEST_SECONDS
    hider:Show()
    ns.trace(string.format("PLATES probe done: %d nameplates, %d test bars shown", found, shown))
    ns.print(string.format("Nameplate probe: %d nameplates found, %d magenta test bars shown for %d seconds. "
        .. "Results are in the log (/reload to save it).", found, shown, TEST_SECONDS))
end
