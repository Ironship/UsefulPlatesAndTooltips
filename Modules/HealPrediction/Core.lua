-- UsefulPlatesAndTooltips module HealPrediction: the incoming healing the client already knows,
-- drawn on Blizzard's unit frames as a segment that starts at the
-- health edge and reaches as far as the heal will (the classic heal-prediction look).
--
-- The number comes straight from the client (UnitGetIncomingHeals): on both clients this is the
-- native projection the raid frames themselves use, fed by the healer's own addon-visible casts
-- or by the game's own bookkeeping. Direct healing only redraws what the client reports; own
-- targeted HoTs are separate description-based estimates. Everything the client reports as a
-- secret value flows into StatusBar setters untouched, exactly like ShieldsInfo's absorb bars.
--
-- v1 draws the player's OWN incoming heals (UnitGetIncomingHeals(unit, "player")); the switch
-- "All healers" asks for the client's total (UnitGetIncomingHeals(unit)) instead, where the
-- client can tell. /upt healprobe prints what is readable right now.
local ADDON_NAME, BIT = ...
local ns = BIT.Module("HealPrediction")

local UPDATE_INTERVAL = 0.2

local DEFAULTS = {
    target = true,   -- the target frame
    player = true,   -- the player frame
    focus = true,
    targettarget = true,
    pet = true,      -- the pet frame (direct incoming heals and your heals over time cast on the pet)
    party = true,    -- classic and compact party frames
    raid = true,     -- raid frames (the compact container)
    nameplates = true, -- accessible nameplates (Blizzard, Plater, Platynator, EllesmereUI, etc.)
    allHealers = false, -- ask for the client's total instead of only your own heals
    fillColor = "green",
    fillOpacity = 55,
    fillTexture = "smooth", -- the shared texture catalog (Core/Looks.lua), one per band (matches Classic preset)
    otherTexture = "smooth",
    hotTexture = "smooth",
    showOthers = true,  -- the other healers' share, behind your own (needs the client to tell them apart)
    otherColor = "cyan",
    otherOpacity = 40,
    showHots = true,    -- your own heals over time, which the client's projection leaves out
    hotColor = "gold",
    hotOpacity = 40,
    hotWhole = true,    -- draw the whole healing a heal over time still has to do (not only the next hotHorizon seconds)
    hotHorizon = 4,     -- seconds of each heal over time drawn ahead, when hotWhole is off
    showFood = true,    -- the health the food you are eating still has to give, as one more heal over time on your frame
    showDrink = true,   -- the mana the drink you are drinking still has to give, on your mana bar
    heightPercent = 100, -- full interior height by default (matches DoTInfo / CastPrediction / Blizzard native)
    showText = true,          -- a small number for the incoming heal ("~120")
    textPosition = "outside", -- "outside" | "left" | "right" | "above" | "center" | "segment"
    textColor = "green",      -- distinct from white health text (BIT.Looks palette id or "#rrggbb")
    textSize = 10,            -- font size in px (8..18)
    overheal = false,   -- draw the part past full health outside the bar's far end, in its own color
    overColor = "cyan",
    overOpacity = 70,
    particlesFx = false,
    debug = false,
}

local COLOR_PRESETS = {
    { id = "green",  label = "Green",  rgb = { 0.3, 1, 0.3 } },
    { id = "cyan",   label = "Cyan",   rgb = { 0.2, 0.9, 1 } },
    { id = "gold",   label = "Gold",   rgb = { 1, 0.85, 0.1 } },
    { id = "white",  label = "White",  rgb = { 1, 1, 1 } },
    { id = "purple", label = "Purple", rgb = { 0.7, 0.3, 1 } },
    { id = "black",  label = "Black",  rgb = { 0, 0, 0 } },
}
local COLOR_BY_ID = {}
for _, preset in ipairs(COLOR_PRESETS) do COLOR_BY_ID[preset.id] = preset.rgb end
-- The shared palette (Core/Looks.lua) is authoritative for every shared color name; a saved "#rrggbb" id is read by colorOf.
do
    for _, preset in ipairs(BIT.Looks and BIT.Looks.Palette or {}) do
        COLOR_BY_ID[preset.id] = preset.rgb
    end
end

local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"

local settings
local function db() return settings end

local function print(msg)
    if BIT.SayModule then
        BIT.SayModule("HealPrediction", msg, "66ff99")
    elseif DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ff99HealPrediction|r: " .. tostring(msg))
    end
end

local warned = false
local function trace(msg)
    if settings and settings.debug then print(msg) end
end

local isSecret = BIT.IsSecret or function(v) return type(issecretvalue) == "function" and issecretvalue(v) or false end

local ask = BIT.TryCall or function(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

local plainAsk = BIT.SafeCall or function(fn, ...)
    local a, b = ask(fn, ...)
    if isSecret(a) then return nil end
    if isSecret(b) then return a end
    return a, b
end

-- How far ahead each of your heals over time is drawn: the whole healing it still has to do (its description's
-- total, running down as the ticks land), or, with "Whole remaining effect" off, only the next hotHorizon seconds.
-- The horizon used to be the only mode (4 s by default), which drew about one tick of a 12 s Rejuvenation.
function ns.HotHorizon()
    if not settings or settings.hotWhole ~= false then return math.huge end
    return tonumber(settings.hotHorizon) or 4
end

local function colorOf(id, opacityPercent)
    if BIT.Looks and BIT.Looks.Rgba then return BIT.Looks.Rgba(id, opacityPercent, "green") end
    local rgb = COLOR_BY_ID[id] or COLOR_BY_ID.green
    return rgb[1], rgb[2], rgb[3], (tonumber(opacityPercent) or 100) / 100
end
ns.ColorOf = colorOf

---------------------------------------------------------------------------------------------
-- The reading
---------------------------------------------------------------------------------------------

-- What the client says is coming to this unit from the player (allHealers: from everyone the
-- client tracks). nil when the API is missing or refused; a secret value is a value and is
-- returned untouched -- it only ever reaches the setters.
local function readIncoming(unit, allHealers)
    if type(UnitGetIncomingHeals) ~= "function" then return nil end
    local ok, v
    if allHealers then
        ok, v = pcall(UnitGetIncomingHeals, unit)
    else
        ok, v = pcall(UnitGetIncomingHeals, unit, "player")
    end
    if not ok then return nil end
    return v
end
ns.ReadIncoming = readIncoming

---------------------------------------------------------------------------------------------
-- The overlay: a clipping frame at the health edge, and the segment inside it
---------------------------------------------------------------------------------------------

-- healthBar -> { clip = Frame, bar = StatusBar, label = FontString, unit = unit }
local overlays = setmetatable({}, { __mode = "k" })
local pendingSmooth = {}
local pendingManaSmooth = false

local function setBarValue(bar, value, immediate)
    if BIT.SetSmoothBarValue then
        BIT.SetSmoothBarValue(bar, value, immediate)
    else
        bar:SetValue(value)
    end
end

local function hasNativeSmooth()
    return BIT.HasSmoothBarInterpolation and BIT.HasSmoothBarInterpolation() or false
end

local function hideLayer(layer)
    if not layer then return end
    if layer.barShown then
        layer.barShown = false
        pcall(setBarValue, layer.bar, 0, true)
    end
    pcall(layer.clip.Hide, layer.clip)
end

local function hideOverlay(o)
    if not o then return end
    if o.healthBar then pendingSmooth[o.healthBar] = nil end
    if not o.shown then return end
    o.shown = false
    o.barShown = false
    o.hadHot = false
    o.fxHadHot = false
    o.labelShown = false
    o.lblPlainAmt = nil
    pcall(setBarValue, o.bar, 0, true)
    pcall(o.clip.Hide, o.clip)
    hideLayer(o.others)
    hideLayer(o.hot)
    hideLayer(o.overDirect)
    hideLayer(o.overHot)
    if o.labelHost then pcall(o.labelHost.Hide, o.labelHost) end
    if BIT.SmoothBridge then BIT.SmoothBridge.HideOwner(o) end
    if BIT.TextOverlay and o.healthBar then BIT.TextOverlay.Release(o.healthBar, "heal") end
    if o._sabAnyLive then
        o._sabAnyLive = false
        if o.bar then pcall(o.bar.SetAlpha, o.bar, 1) end
        if o.others and o.others.bar then pcall(o.others.bar.SetAlpha, o.others.bar, 1) end
        if o.hot and o.hot.bar then pcall(o.hot.bar.SetAlpha, o.hot.bar, 1) end
        if o.overDirect and o.overDirect.bar then pcall(o.overDirect.bar.SetAlpha, o.overDirect.bar, 1) end
        if o.overHot and o.overHot.bar then pcall(o.overHot.bar.SetAlpha, o.overHot.bar, 1) end
    end
    if o.particlesFx then
        if o.particlesFx.Stop then o.particlesFx:Stop() else o.particlesFx:SetEnabled(false) end
    end
end

local usableBar = BIT.UsableFrame or function(frame)
    if isSecret(frame) or type(frame) ~= "table" then return nil end
    if type(frame.IsForbidden) == "function" then
        local ok, forbidden = pcall(frame.IsForbidden, frame)
        if not ok or isSecret(forbidden) or forbidden then return nil end
    end
    return frame
end

-- The health bar's width, for the segment's own scale: the very same number the health bar
-- uses (the fill fraction is heal / maxHealth of the bar's whole width). A secret or missing
-- width falls back to 150, like DoTInfo's shine sweep does.
local function healthBarWidth(healthBar)
    local width = ask(healthBar.GetWidth, healthBar)
    if isSecret(width) or type(width) ~= "number" or width <= 0 or width == math.huge then return 150 end
    return width
end

local function healthBarHeight(healthBar)
    local height = ask(healthBar.GetHeight, healthBar)
    if isSecret(height) or type(height) ~= "number" or height <= 0 or height == math.huge then return 20 end
    return height
end

local function plainLevel(frame)
    local lvl = ask(frame.GetFrameLevel, frame)
    if isSecret(lvl) or type(lvl) ~= "number" then return 200 end
    return lvl
end

-- One band of the overlay: a clipping frame and the status bar inside it.
local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame
local function newLayer(parent, healthBar, levelOffset, withLabel, noMask)
    local clip = createOverlayFrame("Frame", nil, parent)
    clip:SetClipsChildren(true)
    local lvl = math.min(plainLevel(healthBar) + levelOffset, 9999)
    clip:SetFrameLevel(lvl)
    local bar = createOverlayFrame("StatusBar", nil, clip)
    if type(bar.SetFrameLevel) == "function" then pcall(bar.SetFrameLevel, bar, lvl) end
    bar:SetStatusBarTexture(WHITE)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    -- The frame's own HealthBarMask keeps the segment inside the visible bar; overheal bands
    -- sit past the bar's far end and must stay unmasked so the mask does not clip them to invisible.
    if not noMask and BIT.UI and BIT.UI.BarMask then BIT.UI.BarMask.ApplyToBar(bar, healthBar, true) end
    local layer = { clip = clip, bar = bar }
    if withLabel then
        layer.label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall", 7)
        local font = (type(GameFontHighlightSmall) == "table" and type(GameFontHighlightSmall.GetFont) == "function"
            and GameFontHighlightSmall:GetFont()) or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
        pcall(layer.label.SetFont, layer.label, font, 10, "OUTLINE")
        layer.label:SetPoint("LEFT", bar:GetStatusBarTexture(), "RIGHT", 2, 0)
    end
    clip:Hide()
    return layer
end

local function plateHostFor(plate, healthBar)
    if type(plate) ~= "table" then return healthBar end
    if BIT.Plate and type(BIT.Plate.TargetDisplayHost) == "function" and plate == BIT.Plate.TargetDisplayHost() then
        return plate
    end
    local host = BIT.Plate and type(BIT.Plate.WidgetHost) == "function" and BIT.Plate.WidgetHost(plate) or plate
    if usableBar(host) then return host end
    return healthBar
end

-- Nameplates change strata/level dynamically (target selection, overlap): keep every band above
-- the health bar and below kill icons (+20).
local function keepPlateAbove(o, healthBar)
    if not o.isPlate then return end
    local strata = ask(healthBar.GetFrameStrata, healthBar)
    if isSecret(strata) or type(strata) ~= "string" then strata = nil end
    local lvl = plainLevel(healthBar)
    if o.barStrata == strata and o.barLevel == lvl then return end
    local function raise(layer, offset)
        if not layer then return end
        if strata and type(layer.clip.SetFrameStrata) == "function" then
            pcall(layer.clip.SetFrameStrata, layer.clip, strata)
        end
        if type(layer.clip.SetFrameLevel) == "function" then
            pcall(layer.clip.SetFrameLevel, layer.clip, math.min(lvl + offset, 9999))
        end
        if strata and type(layer.bar.SetFrameStrata) == "function" then
            pcall(layer.bar.SetFrameStrata, layer.bar, strata)
        end
        if type(layer.bar.SetFrameLevel) == "function" then
            pcall(layer.bar.SetFrameLevel, layer.bar, math.min(lvl + offset, 9999))
        end
    end
    -- Unified plate ladder: ShieldsInfo(full) +1..+3, CastPrediction +4..+8, DoTInfo +9..+19,
    -- HealPrediction +20..+31 (others +20, own +21, hot +22, Smooth Animated Bars +23/+24, overDirect +25,
    -- overHot +26, Smooth Animated Bars overheal +27, particles +29, labelHost +31), Execute +32/+33, ShieldsInfo(edge) +34/+35, Kill icons +36..+39.
    raise(o.others, 20)
    raise(o, 21)
    raise(o.hot, 22)
    raise(o.overDirect, 25)
    raise(o.overHot, 26)
    if o.labelHost then
        if strata and type(o.labelHost.SetFrameStrata) == "function" then
            pcall(o.labelHost.SetFrameStrata, o.labelHost, strata)
        end
        if type(o.labelHost.SetFrameLevel) == "function" then
            pcall(o.labelHost.SetFrameLevel, o.labelHost, math.min(lvl + 31, 9999))
        end
    end
    o.barStrata, o.barLevel = strata, lvl
end

-- The overlay for one health bar, created once and reused: the other healers' band at the back, your own
-- direct heal over it, and your heals over time after the direct heal's end. Creation can run in combat,
-- where the client may refuse a child of a protected bar: the build is wrapped and nothing is
-- cached on failure, so the next tick retries. Nameplate overlays are parented to the plate's widget host
-- (not the native StatusBar) so they stay visible and remain creatable on plates in combat.
local function overlayFor(healthBar, plate)
    if type(healthBar) ~= "table" then return nil end
    if not usableBar(healthBar) then return nil end
    local isPlate = type(plate) == "table"
    local parent = isPlate and plateHostFor(plate, healthBar) or healthBar
    local o = overlays[healthBar]
    if o then
        if isPlate then
            o.isPlate = true
            o.plate = plate
            if o.parent ~= parent then
                pcall(o.clip.SetParent, o.clip, parent)
                if o.others then pcall(o.others.clip.SetParent, o.others.clip, parent) end
                if o.hot then pcall(o.hot.clip.SetParent, o.hot.clip, parent) end
                if o.overDirect then pcall(o.overDirect.clip.SetParent, o.overDirect.clip, parent) end
                if o.overHot then pcall(o.overHot.clip.SetParent, o.overHot.clip, parent) end
                if o.labelHost then
                    pcall(o.labelHost.SetParent, o.labelHost, parent)
                    pcall(o.labelHost.ClearAllPoints, o.labelHost)
                    pcall(o.labelHost.SetAllPoints, o.labelHost, healthBar)
                end
                if o.fxHost then
                    pcall(o.fxHost.SetParent, o.fxHost, parent)
                    pcall(o.fxHost.ClearAllPoints, o.fxHost)
                    pcall(o.fxHost.SetAllPoints, o.fxHost, healthBar)
                end
                o.parent = parent
                o.layoutSignature, o.layW, o.barLevel, o.barStrata, o.lblPos = nil, nil, nil, nil, nil
            end
        end
        return o
    end
    if not isPlate and plainAsk(InCombatLockdown) == true and plainAsk(healthBar.IsProtected, healthBar) == true then return nil end
    local ok, built = pcall(function()
        -- Skip BarMask on plates so Platynator's edgeMask/scaled mask is never copied onto plate overlays.
        -- Plate ladder (+20..+31) and unit frame ladder (+1..+14) give each band, Smooth Animated Bars (+23/+24 or +4/+5),
        -- Smooth Animated Bars overheal (+27 or +8), particles (+29 or +12), and labelHost (+31 or +14) a strictly unique level.
        local others = newLayer(parent, healthBar, isPlate and 20 or 1, false, isPlate)
        local own = newLayer(parent, healthBar, isPlate and 21 or 2, true, isPlate)
        local hot = newLayer(parent, healthBar, isPlate and 22 or 3, false, isPlate)
        -- Overheal bands (Show overheal): their clips sit past the bar's far end (layoutOverlay
        -- anchors them), so only the part of each band beyond full health is ever visible.
        local overDirect = newLayer(parent, healthBar, isPlate and 25 or 6, false, true)
        local overHot = newLayer(parent, healthBar, isPlate and 26 or 7, false, true)
        -- Unclipped host for own.label created after overHot so parent.children[1..5] stay stable
        -- and own.bar.fontString / own.bar.children[2] stay intact in mock tests.
        local labelHost = createOverlayFrame("Frame", nil, parent)
        labelHost:SetAllPoints(healthBar)
        labelHost:SetFrameLevel(math.min(plainLevel(healthBar) + (isPlate and 31 or 14), 9999))
        labelHost:Hide()
        pcall(own.label.SetParent, own.label, labelHost)
        -- Unclipped non-protected host for particlesFx so emitters can always be attached during combat.
        local fxHost = createOverlayFrame("Frame", nil, parent)
        fxHost:SetAllPoints(healthBar)
        if BIT.OwnOverlays then BIT.OwnOverlays[fxHost] = true end
        return { clip = own.clip, bar = own.bar, label = own.label, labelHost = labelHost, fxHost = fxHost,
            others = others, hot = hot, overDirect = overDirect, overHot = overHot,
            parent = parent, isPlate = isPlate, plate = isPlate and plate or nil, unit = nil, height = nil, colors = nil }
    end)
    if not ok or type(built) ~= "table" then return nil end
    overlays[healthBar] = built
    return built
end

local function validRegion(r)
    return r ~= nil and (type(r) == "table" or type(r) == "userdata")
end

-- Anchors each band's clip cleanly after the previous band so own direct heals, other healers' share,
-- and your heals over time never bleed into one another, and crops overheal at the bar's far end.
local function layoutOverlay(o, healthBar, hasDirectHeal, hasOthers)
    local scaleRatio = 1
    if o.isPlate then
        local barScale = ask(healthBar.GetEffectiveScale, healthBar)
        local ownScale = ask(o.clip.GetEffectiveScale, o.clip)
        if not isSecret(barScale) and not isSecret(ownScale)
            and type(barScale) == "number" and barScale > 0
            and type(ownScale) == "number" and ownScale > 0 then
            scaleRatio = barScale / ownScale
        end
    end
    local width = healthBarWidth(healthBar) * scaleRatio
    local height = healthBarHeight(healthBar) * scaleRatio
    local topInset, bottomInset = 0, 0
    if BIT.Plate and type(BIT.Plate.BarInset) == "function" then
        topInset, bottomInset = BIT.Plate.BarInset(healthBar)
        topInset, bottomInset = topInset * scaleRatio, bottomInset * scaleRatio
    end
    local visibleHeight = math.max(2, height - topInset - bottomInset)
    local fraction = (tonumber(db().heightPercent) or 100) / 100
    local fullHeight = fraction >= 1
    local segmentHeight = math.max(2, math.floor(visibleHeight * fraction + 0.5))
    -- Bars that fill right to left (e.g. EllesmereUI's inverted drain) mirror the bands: they grow
    -- left from the green's left end, the same layDirection DoesItLive uses for its heal bar.
    local reversed = plainAsk(healthBar.GetReverseFill, healthBar) == true
    local orientation = ask(healthBar.GetOrientation, healthBar)
    local vertical = not isSecret(orientation) and orientation == "VERTICAL"
    local overEnabled = db().overheal == true
    local directFlag = hasDirectHeal and true or false
    local othersFlag = hasOthers and true or false
    local fill = ask(healthBar.GetStatusBarTexture, healthBar)
    if isSecret(fill) then fill = nil end
    local ownFill = ask(o.bar.GetStatusBarTexture, o.bar)
    if isSecret(ownFill) then ownFill = nil end
    local othersFill = o.others and ask(o.others.bar.GetStatusBarTexture, o.others.bar) or nil
    if isSecret(othersFill) then othersFill = nil end
    if o.layW == width and o.layH == height and o.layTop == topInset and o.layBot == bottomInset
        and o.laySegH == segmentHeight and o.layFull == fullHeight and o.layDirect == directFlag
        and o.layOthers == othersFlag and o.layRev == reversed and o.layOver == overEnabled
        and o.layVert == vertical and o.healthFill == fill and o.ownFill == ownFill and o.othersFill == othersFill then
        return
    end
    local signature = true -- sentinel kept for error reset (o.layW = nil cleared alongside)
    o.layW, o.layH, o.layTop, o.layBot = width, height, topInset, bottomInset
    o.laySegH, o.layFull, o.layDirect, o.layOthers = segmentHeight, fullHeight, directFlag, othersFlag
    o.layRev, o.layOver, o.layVert = reversed, overEnabled, vertical
    local hasFill = validRegion(fill)
    local hasOwnFill = hasDirectHeal and validRegion(ownFill)
    local hasOthersFill = hasOthers and validRegion(othersFill)
    if vertical then
        -- Vertical bars grow along the height axis: the same chained bands mirrored onto
        -- the fill's moving top edge (bottom edge when the bar fills downward). The height
        -- percent applies across the bar here.
        local length = height
        local thick = math.max(2, math.floor(width * fraction + 0.5))
        local function anchorClipV(clip, after)
            clip:ClearAllPoints()
            if after then
                if reversed then
                    clip:SetPoint("TOPLEFT", after, "BOTTOMLEFT")
                    clip:SetPoint("BOTTOMRIGHT", healthBar, "BOTTOMRIGHT")
                else
                    clip:SetPoint("BOTTOMLEFT", after, "TOPLEFT")
                    clip:SetPoint("TOPRIGHT", healthBar, "TOPRIGHT")
                end
            else
                clip:SetAllPoints(healthBar)
            end
        end
        -- anchorPoint is the moving edge on `anchor` the band grows away from: the clip's
        -- edge at the fill's moving edge for a clip-anchored band, or the fill's own top
        -- (bar filling upward) / bottom (downward) for the overheal bands. The band's
        -- StatusBar must be VERTICAL too: a default StatusBar fills across its width.
        local function sizeBarV(layer, barAnchor, anchorPoint)
            local anchor = barAnchor or layer.clip
            layer.bar:ClearAllPoints()
            layer.bar:SetOrientation("VERTICAL")
            layer.bar:SetReverseFill(reversed)
            if reversed then
                layer.bar:SetPoint("TOPLEFT", anchor, anchorPoint or "TOPLEFT", 0, 0)
            else
                layer.bar:SetPoint("BOTTOMLEFT", anchor, anchorPoint or "BOTTOMLEFT", 0, 0)
            end
            layer.bar:SetWidth(fullHeight and width or thick)
            layer.bar:SetHeight(length)
        end
        anchorClipV(o.clip, hasFill and fill or nil)
        sizeBarV(o)
        if o.others then
            if hasOwnFill then
                anchorClipV(o.others.clip, ownFill)
                sizeBarV(o.others, o.clip, reversed and "TOPLEFT" or "BOTTOMLEFT")
            else
                anchorClipV(o.others.clip, hasFill and fill or nil)
                sizeBarV(o.others)
            end
        end
        if o.hot then
            local after = (hasOthersFill and othersFill) or (hasOwnFill and ownFill) or (hasFill and fill or nil)
            anchorClipV(o.hot.clip, after)
            sizeBarV(o.hot)
        end
        if o.overDirect then
            if db().overheal == true and hasFill then
                for _, layer in ipairs({ o.overDirect, o.overHot }) do
                    layer.clip:ClearAllPoints()
                    if reversed then
                        layer.clip:SetPoint("TOPLEFT", healthBar, "BOTTOMLEFT", 0, 0)
                        layer.clip:SetPoint("BOTTOMRIGHT", healthBar, "BOTTOMRIGHT", 0, -length)
                    else
                        layer.clip:SetPoint("BOTTOMLEFT", healthBar, "TOPLEFT", 0, 0)
                        layer.clip:SetPoint("TOPRIGHT", healthBar, "TOPRIGHT", 0, length)
                    end
                end
                sizeBarV(o.overDirect, fill, reversed and "BOTTOMLEFT" or "TOPLEFT")
                local overAfter = (hasOthersFill and othersFill) or (hasOwnFill and ownFill) or (hasFill and fill or nil)
                if overAfter then
                    sizeBarV(o.overHot, overAfter, reversed and "BOTTOMLEFT" or "TOPLEFT")
                else
                    hideLayer(o.overHot)
                end
            else
                hideLayer(o.overDirect)
                hideLayer(o.overHot)
            end
        end
        o.layoutSignature, o.healthFill, o.ownFill, o.othersFill = signature, fill, ownFill, othersFill
        o.reversed = reversed
        o.vertical = true
        o.overReady = db().overheal == true and hasFill
        return
    end
    -- Secret-safe: each anchor is the preceding fill's moving right edge; no Lua math on values.
    local function anchorClip(clip, after)
        clip:ClearAllPoints()
        if after then
            if reversed then
                clip:SetPoint("TOPRIGHT", after, "TOPLEFT")
                clip:SetPoint("BOTTOMLEFT", healthBar, "BOTTOMLEFT")
            else
                clip:SetPoint("TOPLEFT", after, "TOPRIGHT")
                clip:SetPoint("BOTTOMRIGHT", healthBar, "BOTTOMRIGHT")
            end
        else
            clip:SetAllPoints(healthBar)
        end
    end
    -- Full height (100%) pins both ends to the visible interior (pixel-exact);
    -- partial height (< 100%) pins only the top end so SetHeight takes effect cleanly.
    local function sizeBar(layer, barAnchor, anchorPoint, yOffset)
        local anchor = barAnchor or layer.clip
        layer.bar:ClearAllPoints()
        layer.bar:SetOrientation("HORIZONTAL") -- reset when a bar switched from vertical
        layer.bar:SetReverseFill(reversed)
        if reversed then
            layer.bar:SetPoint("TOPRIGHT", anchor, anchorPoint or "TOPRIGHT", 0, yOffset ~= nil and yOffset or -topInset)
        else
            layer.bar:SetPoint("TOPLEFT", anchor, anchorPoint or "TOPLEFT", 0, yOffset ~= nil and yOffset or -topInset)
        end
        layer.bar:SetWidth(width)
        if fullHeight then
            -- Only ownFill/othersFill already carry bottomInset on their BOTTOM edge; o.hot.clip is pinned to healthBar.BOTTOM.
            local bottomY = (barAnchor and (barAnchor == ownFill or barAnchor == othersFill)) and 0 or bottomInset
            if reversed then
                layer.bar:SetPoint("BOTTOMRIGHT", anchor,
                    anchorPoint == "TOPLEFT" and "BOTTOMLEFT" or "BOTTOMRIGHT", 0, bottomY)
            else
                layer.bar:SetPoint("BOTTOMLEFT", anchor,
                    anchorPoint == "TOPRIGHT" and "BOTTOMRIGHT" or "BOTTOMLEFT", 0, bottomY)
            end
        else
            layer.bar:SetHeight(segmentHeight)
        end
    end
    anchorClip(o.clip, hasFill and fill or nil)
    sizeBar(o)
    if o.others then
        -- Other healers' StatusBar receives the total incoming heal (own + others, secret-safe), so it
        -- begins at o.clip's TOPLEFT (identical anchor to o.bar — zero vertical rounding drift) while
        -- its own clip begins at ownFill's right edge (zero overlap with own).
        if hasOwnFill then
            anchorClip(o.others.clip, ownFill)
            sizeBar(o.others, o.clip, reversed and "TOPRIGHT" or "TOPLEFT")
        else
            anchorClip(o.others.clip, hasFill and fill or nil)
            sizeBar(o.others)
        end
    end
    if o.hot then
        -- After the furthest direct-heal edge: other healers' total when visible, else own direct heal, else health.
        local after = (hasOthersFill and othersFill) or (hasOwnFill and ownFill) or (hasFill and fill or nil)
        anchorClip(o.hot.clip, after)
        -- When anchored to othersFill/ownFill, clip TOPLEFT already sits at -topInset; only healthFill starts at y = 0.
        sizeBar(o.hot, nil, nil, (hasOthersFill or hasOwnFill) and 0 or -topInset)
    end
    if o.overDirect then
        if db().overheal == true and hasFill then
            -- Clips past the bar's far end: only the part of each band's fill beyond full
            -- health shows there, in the overheal color. The bars carry the same values as
            -- the bands inside the bar (presence only, never summed), anchored the same way.
            for _, layer in ipairs({ o.overDirect, o.overHot }) do
                layer.clip:ClearAllPoints()
                if reversed then
                    layer.clip:SetPoint("TOPRIGHT", healthBar, "TOPLEFT", 0, -topInset)
                    layer.clip:SetPoint("BOTTOMLEFT", healthBar, "BOTTOMLEFT", -width, bottomInset)
                else
                    layer.clip:SetPoint("TOPLEFT", healthBar, "TOPRIGHT", 0, -topInset)
                    layer.clip:SetPoint("BOTTOMRIGHT", healthBar, "BOTTOMRIGHT", width, bottomInset)
                end
            end
            sizeBar(o.overDirect, fill, reversed and "TOPLEFT" or "TOPRIGHT", -topInset)
            local overAfter = (hasOthersFill and othersFill) or (hasOwnFill and ownFill) or (hasFill and fill or nil)
            if overAfter then
                sizeBar(o.overHot, overAfter, reversed and "TOPLEFT" or "TOPRIGHT",
                    (hasOthersFill or hasOwnFill) and 0 or -topInset)
            else
                hideLayer(o.overHot)
            end
        else
            hideLayer(o.overDirect)
            hideLayer(o.overHot)
        end
    end
    o.layoutSignature, o.healthFill, o.ownFill, o.othersFill = signature, fill, ownFill, othersFill
    o.reversed = reversed
    o.vertical = false
    o.overReady = db().overheal == true and hasFill
end

local textureCache = {}
local function resolveTextureEntry(textureId)
    local id = textureId or "flat"
    local cached = textureCache[id]
    if cached then return cached[1], cached[2], cached[3] end
    local entry = BIT.Looks and BIT.Looks.Texture(id) or nil
    local path = entry and not entry.gradient and entry.path or WHITE
    local tiled = entry and not entry.gradient and entry.tiled or false
    local raw = entry and entry.raw or false
    -- Do not cache dynamic LibSharedMedia lookups permanently in case LSM registers late.
    if id:sub(1, 4) ~= "lsm:" or entry ~= nil then
        textureCache[id] = { path, tiled, raw }
    end
    return path, tiled, raw
end

local function applyPaintLayer(layer, path, tiled, r, g, b, a)
    layer.bar:SetStatusBarTexture(path)
    local fill = layer.bar:GetStatusBarTexture()
    if fill then
        if tiled then
            fill:SetTexture(path, "REPEAT", "REPEAT")
            fill:SetHorizTile(true)
            fill:SetVertTile(true)
        else
            fill:SetHorizTile(false)
            fill:SetVertTile(false)
        end
    end
    layer.bar:SetStatusBarColor(r, g, b, a)
    if BIT.UI and BIT.UI.BarMask then BIT.UI.BarMask.Refresh(layer.bar) end
    local pk = layer.paintKey
    if pk then
        pk[1], pk[2], pk[3], pk[4], pk[5], pk[6] = path, tiled, r, g, b, a
    else
        layer.paintKey = { path, tiled, r, g, b, a }
    end
end

local function paintLayer(layer, color, opacity, textureId)
    local r, g, b, a = colorOf(color, opacity)
    local path, tiled, raw = resolveTextureEntry(textureId)
    if raw then r, g, b = 1, 1, 1 end
    local last = layer.paintKey
    if last and last[1] == path and last[2] == tiled and last[3] == r and last[4] == g and last[5] == b and last[6] == a then return end
    pcall(applyPaintLayer, layer, path, tiled, r, g, b, a)
end

local function paintOverlay(o)
    paintLayer(o, db().fillColor, db().fillOpacity, db().fillTexture)
    if o.others then paintLayer(o.others, db().otherColor, db().otherOpacity, db().otherTexture) end
    if o.hot then paintLayer(o.hot, db().hotColor, db().hotOpacity, db().hotTexture) end
    -- Water caustics on overflowing heal bands when caustics texture is active; flat otherwise.
    local overTex = (db().fillTexture == "fx_caustics" or db().hotTexture == "fx_caustics") and "fx_caustics" or "flat"
    if o.overDirect then paintLayer(o.overDirect, db().overColor, db().overOpacity, overTex) end
    if o.overHot then paintLayer(o.overHot, db().overColor, db().overOpacity, overTex) end
end

-- Feeds one band: the value goes to the status bar untouched (it may be secret); a plain zero hides it.
local function setLayer(layer, maxHealth, value, immediate, ownerOverlay)
    if not layer then return end
    if value == nil or (not isSecret(value) and (type(value) ~= "number" or value <= 0)) then
        if layer.barShown then
            layer.barShown = false
            pcall(setBarValue, layer.bar, 0, true)
        end
        layer.clip:Hide()
        return
    end
    layer.bar:SetMinMaxValues(0, maxHealth)
    -- WoW's C++ StatusBar snaps when SetValue(..., ExponentialEaseOut) runs on a hidden frame.
    -- Show freshly appearing bands at 0 on frame 0 and apply the target value on frame 1 so they glide in smoothly.
    if not layer.barShown and not immediate and ownerOverlay and not ownerOverlay.sample and hasNativeSmooth() then
        setBarValue(layer.bar, 0, true)
        layer.bar:Show()
        layer.clip:Show()
        layer.barShown = true
        ownerOverlay.needsSmooth = true
        return
    end
    setBarValue(layer.bar, value, immediate)
    layer.bar:Show()
    layer.clip:Show()
    layer.barShown = true
end

local function styleLabel(o)
    local s = db()
    local size = tonumber(s and s.textSize) or DEFAULTS.textSize
    if size ~= size or size < 8 then size = 8 elseif size > 18 then size = 18 end
    size = math.floor(size + 0.5)
    local colorId = (s and type(s.textColor) == "string" and s.textColor ~= "") and s.textColor or DEFAULTS.textColor
    if o.labelFontSize ~= size then
        local font = (type(GameFontHighlightSmall) == "table" and type(GameFontHighlightSmall.GetFont) == "function"
            and GameFontHighlightSmall:GetFont()) or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
        pcall(o.label.SetFont, o.label, font, size, "OUTLINE")
        o.labelFontSize = size
    end
    if o.labelColorId ~= colorId then
        local r, g, b = colorOf(colorId, 100)
        pcall(o.label.SetTextColor, o.label, r, g, b, 1)
        o.labelColorId = colorId
    end
end

local function setLabel(o, healthBar, incoming, hot, everyone)
    local amount
    if not isSecret(incoming) and (incoming == nil or type(incoming) == "number") then
        -- Match the anchor: the label sits at the furthest band's end, which is the total
        -- direct heal (everyone, when readable) plus the HoT band, not just our own direct.
        local direct = incoming
        if type(everyone) == "number" and not isSecret(everyone) then direct = everyone end
        amount = (direct or 0) + (hot or 0)
    end
    local isSec = isSecret(incoming) or isSecret(everyone)
    if isSec and hot and hot > 0 and amount == nil then
        amount = hot
    end
    -- A secret direct heal (the combat case on Retail) cannot be summed with the plain HoT
    -- amount, but with no HoT band it can still be shown as the value itself, the way
    -- ShieldsInfo shows a secret absorb: straight into the font string, never read by Lua.
    local secretAmount = isSec and not (hot and hot > 0)
        and (C_StringUtil and type(C_StringUtil.TruncateWhenZero) == "function")
        and (everyone or incoming) or nil
    local shown = (db().showText and ((amount and amount > 0) or secretAmount ~= nil)) and true or false
    if o.labelShown ~= shown then
        if o.labelHost then pcall(o.labelHost.SetShown, o.labelHost, shown) end
        o.label:SetShown(shown)
        o.labelShown = shown
        if not shown then o.lblPlainAmt = nil end
    end
    if shown then
        styleLabel(o)
        local pos = db().textPosition or DEFAULTS.textPosition
        local overOn = o.overReady == true
        local layTop = o.layTop or 0
        local layBot = o.layBot or 0
        local layH = o.layH or 20
        local anchorBar = (pos == "segment")
            and ((hot and hot > 0 and o.hot.bar) or (everyone and o.others and o.others.bar) or o.bar)
            or healthBar
        local anchorTex = (pos == "segment") and anchorBar:GetStatusBarTexture() or healthBar
        if o.lblPos ~= pos or o.lblAnchor ~= anchorTex or o.lblVert ~= o.vertical
            or o.lblRev ~= o.reversed or o.lblCompact ~= o.compact or o.lblPlate ~= o.isPlate
            or o.lblUnit ~= o.unit or o.lblTop ~= layTop or o.lblBot ~= layBot or o.lblH ~= layH
            or o.lblOver ~= overOn then
            local yMid = (layBot - layTop) * 0.5
            o.label:ClearAllPoints()
            if pos == "segment" then
                if o.vertical then
                    if o.reversed then
                        o.label:SetPoint("TOP", anchorTex, "BOTTOM", 0, -2)
                    else
                        o.label:SetPoint("BOTTOM", anchorTex, "TOP", 0, 2)
                    end
                elseif o.reversed then
                    o.label:SetPoint("RIGHT", anchorTex, "LEFT", -2, 0)
                else
                    o.label:SetPoint("LEFT", anchorTex, "RIGHT", 2, 0)
                end
            elseif pos == "center" then
                o.label:SetPoint("CENTER", healthBar, "CENTER", 0, yMid)
            elseif pos == "left" then
                o.label:SetPoint("RIGHT", healthBar, "LEFT", -6, yMid)
            elseif pos == "right" then
                o.label:SetPoint("LEFT", healthBar, "RIGHT", 6, yMid)
            elseif pos == "above" then
                o.label:SetPoint("BOTTOM", healthBar, "TOP", 0, 2 - layTop)
            elseif o.vertical then
                if o.compact then
                    o.label:SetPoint("TOPRIGHT", healthBar, "TOPRIGHT", -2, -2)
                elseif overOn then
                    -- Vertical overheal extends past the bar's far end (TOP/BOTTOM), so keep "outside" text beside it.
                    o.label:SetPoint("LEFT", healthBar, "RIGHT", 4, 0)
                elseif o.reversed then
                    o.label:SetPoint("TOP", healthBar, "BOTTOM", 0, -4)
                else
                    o.label:SetPoint("BOTTOM", healthBar, "TOP", 0, 4)
                end
            elseif o.compact then
                if layH >= 24 then
                    o.label:SetPoint("TOPRIGHT", healthBar, "TOPRIGHT", -2, -2 - layTop)
                else
                    o.label:SetPoint("RIGHT", healthBar, "RIGHT", -3, yMid)
                end
            elseif o.isPlate or o.unit == "target" or o.unit == "focus" or o.unit == "nameplates" then
                if overOn and o.reversed then
                    o.label:SetPoint("BOTTOMLEFT", healthBar, "TOPLEFT", 0, 2 - layTop)
                else
                    o.label:SetPoint("RIGHT", healthBar, "LEFT", -6, yMid)
                end
            else
                if overOn and not o.reversed then
                    -- Overheal extends past the right end of player/pet/party bars; sit just above that edge to avoid overlap.
                    o.label:SetPoint("BOTTOMRIGHT", healthBar, "TOPRIGHT", 0, 2 - layTop)
                else
                    o.label:SetPoint("LEFT", healthBar, "RIGHT", 6, yMid)
                end
            end
            o.lblPos, o.lblAnchor, o.lblVert, o.lblRev = pos, anchorTex, o.vertical, o.reversed
            o.lblCompact, o.lblPlate, o.lblUnit = o.compact, o.isPlate, o.unit
            o.lblTop, o.lblBot, o.lblH, o.lblOver = layTop, layBot, layH, overOn
        end
        if secretAmount ~= nil then
            o.lblPlainAmt = nil
            -- Do not concatenate "~" in Lua: TruncateWhenZero(secret 0) yields a secret ""
            -- that Lua concatenation would turn into a stray "~" on every zero-heal bar.
            -- C_StringUtil.WrapString keeps it empty on zero and wraps nonzero numbers.
            local okFmt, formatted = pcall(C_StringUtil.TruncateWhenZero, secretAmount)
            if okFmt then
                if type(C_StringUtil.WrapString) == "function" then
                    local okWrap, wrapped = pcall(C_StringUtil.WrapString, formatted, "~", "")
                    if okWrap then pcall(o.label.SetText, o.label, wrapped) else pcall(o.label.SetText, o.label, formatted) end
                else
                    pcall(o.label.SetText, o.label, formatted)
                end
            else
                o.label:SetShown(false)
                if o.labelHost then o.labelHost:SetShown(false) end
                o.labelShown = false
            end
        else
            local rounded = math.floor(amount + 0.5)
            if o.lblPlainAmt ~= rounded then
                o.lblPlainAmt = rounded
                o.label:SetText(string.format("~%d", rounded))
            end
        end
    end
end

local function applyHealBar(o, healthBar, maxHealth, incoming, plainZero, everyone, hot, immediate)
    keepPlateAbove(o, healthBar)
    paintOverlay(o)
    layoutOverlay(o, healthBar, not plainZero, everyone ~= nil)
    o.healthBar = healthBar
    o.needsSmooth = false
    -- Keep the direct band empty while only the other bands carry healing.
    if plainZero then
        o.barShown = false
        o.bar:SetMinMaxValues(0, maxHealth)
        setBarValue(o.bar, 0, true)
        o.bar:Show()
        o.clip:Show()
    else
        setLayer(o, maxHealth, incoming, immediate, o)
    end
    setLayer(o.others, maxHealth, everyone, immediate, o)
    setLayer(o.hot, maxHealth, hot, immediate, o)
    if o.overReady then
        setLayer(o.overDirect, maxHealth, everyone or incoming, immediate, o)
        setLayer(o.overHot, maxHealth, hot, immediate, o)
    end
    if o.needsSmooth then
        pendingSmooth[healthBar] = o
    else
        pendingSmooth[healthBar] = nil
    end
    setLabel(o, healthBar, plainZero and 0 or incoming, hot, everyone)
    o.shown = true
    ns._syncHealBarFX(o, healthBar, not plainZero, hot ~= nil, everyone ~= nil, not plainZero and not isSecret(incoming))
end

-- Lightweight particles + optional Smooth Animated Bars bridge on primary unit frames, party frames & nameplates.
local PRIMARY_FX_UNITS = { player = true, target = true, focus = true }
local function restoreHealNativeAlpha(o)
    if not o._sabAnyLive then return end
    o._sabAnyLive = false
    if o.bar then pcall(o.bar.SetAlpha, o.bar, 1) end
    if o.others and o.others.bar then pcall(o.others.bar.SetAlpha, o.others.bar, 1) end
    if o.hot and o.hot.bar then pcall(o.hot.bar.SetAlpha, o.hot.bar, 1) end
    if o.overDirect and o.overDirect.bar then pcall(o.overDirect.bar.SetAlpha, o.overDirect.bar, 1) end
    if o.overHot and o.overHot.bar then pcall(o.overHot.bar.SetAlpha, o.overHot.bar, 1) end
end

function ns._syncHealBarFX(o, healthBar, hasDirect, hasHot, hasOthers, hasPlainDirect)
    if not settings then return end
    local isPlate = o.isPlate == true and not o.sample
    local isGroup = not o.sample and not isPlate and type(o.unit) == "string"
        and (o.unit:match("^party%d+$") ~= nil or o.unit:match("^raid%d+$") ~= nil or (o.compact == true and o.unit == "player"))
    local capped = isPlate or isGroup
    local allow = o.sample or capped or (type(o.unit) == "string" and PRIMARY_FX_UNITS[o.unit] == true)
    local overLayer = (o.overReady and settings.overheal == true)
        and ((o.overHot and o.overHot.barShown and o.overHot)
            or (o.overDirect and o.overDirect.barShown and o.overDirect)) or nil
    local styleKey
    if o.sample then
        local cls = BIT.PlayerClass and BIT.PlayerClass() or nil
        styleKey = o.sampleFxStyle or ((cls == "DRUID" or cls == "SHAMAN") and "nature_heal" or "holy")
    else
        styleKey = (ns.Hots and ns.Hots.StyleFor) and ns.Hots.StyleFor(o.unit) or "holy"
    end
    local maskTarget = isPlate and nil or healthBar
    local visHost = isPlate and healthBar or nil
    if BIT.TextOverlay and healthBar and not o.sample then
        if hasDirect or hasHot or hasOthers then
            local baseLvl = isPlate and (o.barLevel or plainLevel(healthBar)) or plainLevel(healthBar)
            local rawStrata = isPlate and o.barStrata or ask(healthBar.GetFrameStrata, healthBar)
            local strata = (not isSecret(rawStrata) and type(rawStrata) == "string") and rawStrata or nil
            BIT.TextOverlay.Hold(healthBar, "heal", strata, math.min(baseLvl + (isPlate and 35 or 14), 9999), isPlate and o.plate or nil)
        else
            BIT.TextOverlay.Release(healthBar, "heal")
        end
    end
    if BIT.SmoothBridge then
        local canSab = allow and not o.sample and not o.vertical and (hasDirect or hasHot or hasOthers or overLayer ~= nil)
            and BIT.SmoothBridge.IsEnabled()
        if canSab and isPlate then
            local isTarget = o.unit == "target"
            if not isTarget and type(UnitIsUnit) == "function" and type(o.unit) == "string" then
                isTarget = plainAsk(UnitIsUnit, o.unit, "target") == true
            end
            canSab = BIT.SmoothBridge.ClaimPlate(o, isTarget, restoreHealNativeAlpha)
        elseif canSab and isGroup and type(BIT.SmoothBridge.ClaimGroup) == "function" then
            local isPriority = o.unit == "player" or (type(o.unit) == "string" and o.unit:match("^party%d+$") ~= nil)
            canSab = BIT.SmoothBridge.ClaimGroup(o, isPriority, restoreHealNativeAlpha)
        end
        if canSab then
            local baseLvl = isPlate and (o.barLevel or plainLevel(healthBar)) or plainLevel(healthBar)
            local rawStrata = isPlate and o.barStrata or ask(healthBar.GetFrameStrata, healthBar)
            local strata = (not isSecret(rawStrata) and type(rawStrata) == "string") and rawStrata or nil
            local healTheme = BIT.SmoothBridge.ThemeForSchool(styleKey, true, false)
            local othersTheme = BIT.SmoothBridge.ThemeForSchool("water", true, false) or healTheme
            local s = o._sabSpec
            if not s then s = {}; o._sabSpec = s end
            local function syncBand(slotKey, layer, active, lvlOff, theme, colId, opId, useMask)
                if not active or not layer or not layer.bar then
                    BIT.SmoothBridge.HideSlot(o, slotKey)
                    return false
                end
                local r, g, b, a = colorOf(colId, opId)
                -- Smooth Animated Bars liquids have soft translucent edges & glows; scale mid opacities up gently so waves stay vivid.
                local sabAlpha = (type(a) == "number" and not isSecret(a) and a > 0.01) and math.min(1, 0.42 + 0.58 * a) or a
                s.active = true
                s.parent = layer.clip
                s.anchorBar = layer.bar
                s.copyFrom = layer.bar
                s.reverse = o.reversed == true
                s.vertical = false
                s.theme = theme
                s.r, s.g, s.b, s.alpha = r, g, b, sabAlpha
                s.maskBar = useMask and maskTarget or nil
                s.level = math.min(baseLvl + lvlOff, 9999)
                s.strata = strata
                s.spill = false
                return BIT.SmoothBridge.SyncBar(o, slotKey, s)
            end
            local liveDirect = syncBand("direct", o, hasDirect, isPlate and 23 or 4, healTheme, settings.fillColor, settings.fillOpacity, true)
            local liveOthers = (not hasDirect) and syncBand("others", o.others, hasOthers, isPlate and 23 or 4, othersTheme, settings.otherColor, settings.otherOpacity, true) or false
            if hasDirect then BIT.SmoothBridge.HideSlot(o, "others") end
            local liveHot = syncBand("hot", o.hot, hasHot, isPlate and 24 or 5, healTheme, settings.hotColor, settings.hotOpacity, true)
            local liveOverDirect = syncBand("overDirect", o.overDirect, overLayer == o.overDirect, isPlate and 27 or 8, "tidal", settings.overColor, settings.overOpacity, false)
            local liveOverHot = syncBand("overHot", o.overHot, overLayer == o.overHot, isPlate and 27 or 8, "tidal", settings.overColor, settings.overOpacity, false)
            local anyLive = liveDirect or liveOthers or liveHot or liveOverDirect or liveOverHot
            if anyLive or o._sabAnyLive then
                o._sabAnyLive = anyLive
                if o.bar then pcall(o.bar.SetAlpha, o.bar, liveDirect and 0 or 1) end
                if o.others and o.others.bar then pcall(o.others.bar.SetAlpha, o.others.bar, liveOthers and 0 or 1) end
                if o.hot and o.hot.bar then pcall(o.hot.bar.SetAlpha, o.hot.bar, liveHot and 0 or 1) end
                if o.overDirect and o.overDirect.bar then pcall(o.overDirect.bar.SetAlpha, o.overDirect.bar, liveOverDirect and 0 or 1) end
                if o.overHot and o.overHot.bar then pcall(o.overHot.bar.SetAlpha, o.overHot.bar, liveOverHot and 0 or 1) end
            end
        else
            BIT.SmoothBridge.HideOwner(o)
            restoreHealNativeAlpha(o)
        end
    end
    if not BIT.BarFX then return end
    -- Particles mean your healing is landing (an active HoT/bandage/food ticking, or a direct heal cast of yours);
    -- never for resting HP, secret-zero placeholders, or other healers' share alone.
    local wantPart = allow and settings.particlesFx == true and (hasHot or hasPlainDirect)
    if not wantPart then
        if o.particlesFx then o.particlesFx:SetEnabled(false) end
        o.fxHadHot = hasHot and true or false
        return
    end
    local anchorLayer = (hasHot and o.hot) or (hasPlainDirect and o) or (hasDirect and o) or (hasOthers and o.others) or o
    local anchorBar = anchorLayer.bar or o.bar
    local anchorTex = anchorBar and anchorBar:GetStatusBarTexture() or nil
    if not anchorTex then
        if o.particlesFx then o.particlesFx:SetEnabled(false) end
        return
    end
    local dir = BIT.BarFX.Direction(o.vertical == true, o.reversed == true)
    local partParent = isPlate and (o.parent or healthBar) or o.fxHost or healthBar
    local partLayerHost = isPlate and (o.hot and o.hot.bar or o.bar) or healthBar
    if not o.particlesFx then
        -- Unclipped non-protected host (o.fxHost / plate widget host): labelHost hides when Show a number is off.
        -- Plate: o.hot.bar (+22) + 7 = +29 (above Smooth Animated Bars overheal +27, below labelHost +31). Unit frame: healthBar + 12 (below labelHost +14).
        local okP, part = pcall(BIT.BarFX.AttachParticles, partParent, { layerHost = partLayerHost, barHost = healthBar, visibilityHost = visHost, anchorTex = anchorTex, direction = dir, poolSize = capped and 10 or 16, levelOffset = isPlate and 7 or 12, clampToBar = (overLayer == nil), preview = o.sample == true })
        if okP then o.particlesFx = part end
    end
    if o.particlesFx then
        local fxTex = anchorTex
        local colId, opId = hasHot and settings.hotColor or settings.fillColor, hasHot and settings.hotOpacity or settings.fillOpacity
        local hr, hg, hb = colorOf(colId, opId)
        o.particlesFx.preview = (o.sample == true)
        o.particlesFx.clampToBar = (overLayer == nil)
        o.particlesFx:SetHost(partParent, partLayerHost, healthBar, visHost)
        o.particlesFx:SetAnchor(fxTex, dir)
        o.particlesFx:SetStyle(styleKey, hr, hg, hb, 1)
        o.particlesFx:SetEnabled(true)
        -- A heal over time just put on you: one burst as it lands, then the gentle trail while it ticks.
        if hasHot and not o.fxHadHot then o.particlesFx:Burst(5, 0.9) end
        o.fxHadHot = hasHot and true or false
    end
end

-- Nameplate overlays hang off the visible plate host rather than healthBar itself, so we must
-- verify the health bar is actually visible (neither hidden under Platynator's hiddenFrame nor
-- faded to alpha 0 by name-only / SmartFriendlyNameplates modes).
local function visiblePlateBar(bar)
    if not usableBar(bar) then return false end
    if BIT.Plate and type(BIT.Plate.VisibleHealthBar) == "function" then
        return BIT.Plate.VisibleHealthBar(bar) == true
    end
    if plainAsk(bar.IsVisible, bar) == false then return false end
    local alpha = plainAsk(bar.GetEffectiveAlpha, bar)
    return type(alpha) ~= "number" or alpha > 0
end

-- One unit's incoming heals on one health bar. Secret-safe: the reading (plain or secret) is
-- fed only into SetMinMaxValues/SetValue; only a proven-plain zero hides the segment.
local function updateBar(unit, healthBar, enabled, plate, compact)
    local o = type(healthBar) == "table" and overlays[healthBar] or nil
    -- Pre-create out of combat (ShieldsInfo does the same): creation is refused in combat on
    -- protected bars, and the first heal of a fight must not be the first creation attempt.
    if not o and enabled and plate == nil and type(healthBar) == "table" and not isSecret(unit) and type(unit) == "string"
        and plainAsk(InCombatLockdown) ~= true then
        o = overlayFor(healthBar, plate)
    end
    if type(healthBar) ~= "table" or not enabled or isSecret(unit) or type(unit) ~= "string" then
        if o then o.snap = true end
        hideOverlay(o)
        return
    end
    if plate ~= nil and not visiblePlateBar(healthBar) then
        if o then o.snap = true end
        hideOverlay(o)
        return
    end
    if (unit == "target" or unit == "focus" or unit == "targettarget" or unit == "pet" or plate ~= nil)
        and type(UnitExists) == "function" and plainAsk(UnitExists, unit) == false then
        if o then o.snap = true end
        hideOverlay(o)
        return
    end
    if type(UnitIsDeadOrGhost) == "function" then
        local ok, dead = pcall(UnitIsDeadOrGhost, unit)
        if ok and not isSecret(dead) and dead == true then
            if o then o.snap = true end
            hideOverlay(o)
            return
        end
    end
    local incoming = readIncoming(unit, db().allHealers)
    local plainZero = incoming == nil or (not isSecret(incoming) and (type(incoming) ~= "number" or incoming <= 0))
    -- The other healers' share: the client's total behind your own band (when "All healers" already
    -- draws the total in your color there is nothing to add).
    local everyone
    if db().showOthers ~= false and not db().allHealers then
        everyone = readIncoming(unit, true)
        if everyone ~= nil and not isSecret(everyone) and (type(everyone) ~= "number" or everyone <= 0) then
            everyone = nil
        end
    end
    -- Where the client cannot tell the healers apart the two readings are equal: nothing of theirs to show.
    if everyone ~= nil and not isSecret(everyone) and not isSecret(incoming) and type(incoming) == "number"
        and everyone <= incoming then
        everyone = nil
    end
    local hot = ns.Hots and ns.Hots.AmountFor(unit, ns.HotHorizon()) or nil
    if plainZero and everyone == nil and hot == nil then
        if o then o.unit = unit; o.snap = false end
        hideOverlay(o)
        return
    end
    local maxHealth = ask(UnitHealthMax, unit)
    if maxHealth == nil then
        if o then o.snap = true end
        hideOverlay(o)
        return
    end
    local plateChanged = plate ~= nil and o ~= nil and o.plate ~= plate
    if not o or plateChanged then
        o = overlayFor(healthBar, plate)
        if not o then return end
        o.plate = plate
    end
    local immediate = o.snap == true or o.unit ~= unit or plateChanged
    o.unit = unit
    o.lastEnabled = enabled and true or false
    o.compact = compact and true or false
    local ok, err = pcall(applyHealBar, o, healthBar, maxHealth, incoming, plainZero, everyone, hot, immediate)
    if ok then
        o.hadHot = hot ~= nil
        o.snap = false
    else
        o.layoutSignature, o.layW, o.lblPos, o.lblPlainAmt = nil, nil, nil, nil
        o.shown = true
        hideOverlay(o)
        if o.lastError ~= err then
            o.lastError = err
            trace("ERROR in display update: " .. tostring(err))
            print("Display error: " .. tostring(err))
        end
    end
end
ns.UpdateBar = updateBar

---------------------------------------------------------------------------------------------
-- Which frames to draw on (the same representations ShieldsInfo supports)
---------------------------------------------------------------------------------------------

local function playerBar()
    if BIT.Plate and BIT.Plate.UnitFrame then return select(2, BIT.Plate.UnitFrame("player")) end
    return type(_G.PlayerFrameHealthBar) == "table" and _G.PlayerFrameHealthBar or nil
end

local function targetBar()
    if BIT.Plate and BIT.Plate.UnitFrame then return select(2, BIT.Plate.UnitFrame("target")) end
    return type(_G.TargetFrameHealthBar) == "table" and _G.TargetFrameHealthBar or nil
end

local function focusBar()
    if BIT.Plate and BIT.Plate.UnitFrame then return select(2, BIT.Plate.UnitFrame("focus")) end
    return type(_G.FocusFrameHealthBar) == "table" and _G.FocusFrameHealthBar or nil
end

local function targetTargetBar()
    if BIT.Plate and BIT.Plate.UnitFrame then return select(2, BIT.Plate.UnitFrame("targettarget")) end
    local frame = _G.TargetFrameToT or (type(_G.TargetFrame) == "table" and _G.TargetFrame.totFrame)
    if type(frame) == "table" then
        local bar = frame.HealthBar or frame.healthbar or frame.healthBar
        if type(bar) == "table" then return bar end
    end
    return type(_G.TargetFrameToTHealthBar) == "table" and _G.TargetFrameToTHealthBar or nil
end

local function petBar()
    -- Plate.UnitFrame("pet") resolves to the target frame, so the pet frame is read directly:
    -- Retail's global health bar first, then the frame's own health bar fields.
    if type(_G.PetFrameHealthBar) == "table" then return _G.PetFrameHealthBar end
    local frame = _G.PetFrame
    if type(frame) == "table" then
        local bar = frame.HealthBar or frame.healthbar or frame.healthBar
        if type(bar) == "table" then return bar end
    end
    return nil
end

local function memberUnit(frame)
    -- A compact frame can display a member's vehicle instead: displayedUnit wins when
    -- present (ShieldsInfo's memberUnit does the same); a present-but-secret token does
    -- not fall back to a different unit. CompactPartyFrame uses "player" for the player's own slot.
    local unit = frame and frame.displayedUnit
    if unit == nil and frame then unit = frame.unit or ask(frame.GetAttribute, frame, "unit") end
    if isSecret(unit) or type(unit) ~= "string" then return nil end
    if unit == "player" or unit:match("^party%d+$") or unit:match("^raid%d+$") then return unit end
    return nil
end

local function isFrameForbidden(frame)
    if type(frame.IsForbidden) ~= "function" then return false end
    local ok, forbidden = pcall(frame.IsForbidden, frame)
    return not ok or isSecret(forbidden) or forbidden == true
end

local groupBarsScratch, groupSeenScratch, groupOutScratch = {}, {}, {}
local groupPool, groupPoolUsed = {}, 0
local groupBarsDirty = true
local clearArray = BIT.ClearArray or function(t)
    for i = #t, 1, -1 do t[i] = nil end
end
local clearMap = BIT.ClearMap or function(t)
    for k in pairs(t) do t[k] = nil end
end

local function pushGroupEntry(bars, unit, bar, compact)
    groupPoolUsed = groupPoolUsed + 1
    local entry = groupPool[groupPoolUsed]
    if not entry then
        entry = {}
        groupPool[groupPoolUsed] = entry
    end
    entry.unit, entry.bar, entry.compact, entry.kind = unit, bar, compact and true or false, nil
    bars[#bars + 1] = entry
end

local function collectMember(frame, bars, compact)
    if type(frame) ~= "table" or isFrameForbidden(frame) then return end
    local unit = memberUnit(frame)
    if not unit then return end
    local bar = frame.HealthBar or frame.healthBar
    if type(frame.HealthBarContainer) == "table" and type(frame.HealthBarContainer.HealthBar) == "table" then
        bar = frame.HealthBarContainer.HealthBar
    end
    if type(bar) ~= "table" then return end
    pushGroupEntry(bars, unit, bar, compact)
end

local function poolFrames(pool, bars, compact)
    if type(pool) ~= "table" then return end
    local members = pool.unitFrames or pool.activeFrames
    if type(members) == "table" then
        for _, frame in pairs(members) do
            collectMember(frame, bars, compact)
        end
    end
end

-- Classic party frames, the PartyFrame pool, the compact party/raid members and the EUI raid
-- members: one bar is listed once no matter how many owners report it.
local function groupBars(useCached)
    if useCached and not groupBarsDirty then return groupOutScratch end
    groupBarsDirty = false
    groupPoolUsed = 0
    local bars, seen, out = groupBarsScratch, groupSeenScratch, groupOutScratch
    clearArray(bars)
    clearMap(seen)
    clearArray(out)
    for i = 1, 4 do
        local g = _G["PartyMemberFrame" .. i]
        local bar = g and (g.HealthBar or g.healthBar)
        if type(bar) ~= "table" then bar = _G["PartyMemberFrame" .. i .. "HealthBar"] end
        if type(bar) == "table" then pushGroupEntry(bars, "party" .. i, bar, false) end
    end
    local pf = _G.PartyFrame
    if type(pf) == "table" then poolFrames(pf.PartyMemberFramePool, bars, false) end
    local cpf = _G.CompactPartyFrame
    if type(cpf) == "table" and type(cpf.memberUnitFrames) == "table" then
        for _, frame in pairs(cpf.memberUnitFrames) do collectMember(frame, bars, true) end
    else
        for i = 1, 5 do
            local frame = _G["CompactPartyFrameMember" .. i]
            if type(frame) == "table" and plainAsk(frame.IsVisible, frame) ~= false then
                collectMember(frame, bars, true)
            end
        end
    end
    local crc = _G.CompactRaidFrameContainer
    if type(crc) == "table" then
        if type(crc.memberUnitFrames) == "table" then
            for _, frame in pairs(crc.memberUnitFrames) do collectMember(frame, bars, true) end
        else
            poolFrames(crc, bars, true)
        end
    end
    if BIT.Plate and BIT.Plate.CollectGroupFrames then
        local before = #bars
        BIT.Plate.CollectGroupFrames(bars)
        for i = before + 1, #bars do
            if bars[i].compact == nil then bars[i].compact = true end
        end
    end
    for _, b in ipairs(bars) do
        if not seen[b.bar] then
            seen[b.bar] = true
            out[#out + 1] = b
        end
    end
    return out
end

local MAX_PLATES = 40
local PLATE_UNITS = {}
for i = 1, MAX_PLATES do PLATE_UNITS[i] = "nameplate" .. i end

local function nameplateHealthBar(plate)
    if not usableBar(plate) then return nil end
    if BIT.Plate and type(BIT.Plate.HealthBar) == "function" then
        local bar = BIT.Plate.HealthBar(plate)
        return visiblePlateBar(bar) and bar or nil
    end
    local uf = plate.UnitFrame
    if type(uf) == "table" then
        local container = uf.HealthBarsContainer
        local bar = (type(container) == "table" and (container.healthBar or container.HealthBar))
            or uf.healthBar or uf.HealthBar
        if visiblePlateBar(bar) then return bar end
    end
    return nil
end

local plateOutScratch, plateSeenScratch, plateBarsSeenScratch = {}, {}, {}
local platePool, platePoolUsed = {}, 0
local function pushPlateEntry(out, unit, bar, plate)
    platePoolUsed = platePoolUsed + 1
    local entry = platePool[platePoolUsed]
    if not entry then
        entry = {}
        platePool[platePoolUsed] = entry
    end
    entry.unit, entry.bar, entry.plate = unit, bar, plate
    out[#out + 1] = entry
end

local function nameplateBars()
    local out, seenPlates, seenBars = plateOutScratch, plateSeenScratch, plateBarsSeenScratch
    platePoolUsed = 0
    clearArray(out)
    clearMap(seenPlates)
    clearMap(seenBars)
    if type(C_NamePlate) ~= "table" then return out end
    if type(C_NamePlate.GetNamePlateForUnit) == "function" then
        local visible = BIT.Plate and BIT.Plate.VisibleUnits or nil
        if visible then
            for unit in pairs(visible) do
                if type(UnitExists) ~= "function" or plainAsk(UnitExists, unit) == true then
                    local plate = ask(C_NamePlate.GetNamePlateForUnit, unit)
                    if usableBar(plate) and not seenPlates[plate] then
                        seenPlates[plate] = true
                        local bar = nameplateHealthBar(plate)
                        if bar and not seenBars[bar] then
                            seenBars[bar] = true
                            pushPlateEntry(out, unit, bar, plate)
                        end
                    end
                end
            end
        else
            for i = 1, MAX_PLATES do
                local unit = PLATE_UNITS[i]
                if type(UnitExists) ~= "function" or plainAsk(UnitExists, unit) == true then
                    local plate = ask(C_NamePlate.GetNamePlateForUnit, unit)
                    if usableBar(plate) and not seenPlates[plate] then
                        seenPlates[plate] = true
                        local bar = nameplateHealthBar(plate)
                        if bar and not seenBars[bar] then
                            seenBars[bar] = true
                            pushPlateEntry(out, unit, bar, plate)
                        end
                    end
                end
            end
        end
    elseif type(C_NamePlate.GetNamePlates) == "function" then
        local ok, plates = pcall(C_NamePlate.GetNamePlates)
        if ok and type(plates) == "table" then
            for _, plate in ipairs(plates) do
                if usableBar(plate) and not seenPlates[plate] then
                    seenPlates[plate] = true
                    local uf = plate.UnitFrame
                    local unit = not isSecret(uf) and type(uf) == "table"
                        and ((not isSecret(uf.displayedUnit) and type(uf.displayedUnit) == "string" and uf.displayedUnit ~= "" and uf.displayedUnit)
                            or (not isSecret(uf.unit) and type(uf.unit) == "string" and uf.unit ~= "" and uf.unit))
                        or plate.namePlateUnitToken
                    if not isSecret(unit) and type(unit) == "string" and unit ~= "" then
                        local bar = nameplateHealthBar(plate)
                        if bar and not seenBars[bar] then
                            seenBars[bar] = true
                            pushPlateEntry(out, unit, bar, plate)
                        end
                    end
                end
            end
        end
    end
    -- Platynator's fixed target display (DoesItDie 6101b81): incoming heals and HoTs on its bar too.
    if BIT.Plate and type(BIT.Plate.TargetDisplayBar) == "function" then
        local bar = BIT.Plate.TargetDisplayBar()
        local host = type(BIT.Plate.TargetDisplayHost) == "function" and BIT.Plate.TargetDisplayHost() or nil
        if visiblePlateBar(bar) and host and not seenBars[bar] then
            seenBars[bar] = true
            pushPlateEntry(out, "target", bar, host)
        end
    end
    return out
end

---------------------------------------------------------------------------------------------
-- The mana a drink still has to give, on the player's mana bar
---------------------------------------------------------------------------------------------

-- The segment starts at the end of the current mana and runs on to what the drink will have restored, like the heal segment
-- on the health bar. It is a StatusBar anchored to the mana bar's fill (the maximum may be secret in combat; a StatusBar
-- takes it), clipped to the mana bar. Uses BIT.Plate.PowerBar (ElvUI, DaylightUI, EllesmereUI, Blizzard).
local manaOverlay -- { clip, bar, host }

local function usableManaBar(bar)
    return type(bar) == "table" and plainAsk(bar.IsForbidden, bar) ~= true and plainAsk(bar.IsVisible, bar) == true
        and plainAsk(bar.GetObjectType, bar) == "StatusBar"
end

local function playerManaBar()
    if BIT.Plate and BIT.Plate.PowerBar then
        local bar = BIT.Plate.PowerBar("player")
        if usableManaBar(bar) then return bar end
    end
    -- Additional unit-frame addon fallbacks for the drink mana bar (HydraUI, X-Perl).
    local hydra = _G["HydraUI Player"]
    if type(hydra) == "table" and usableManaBar(hydra.Power) then return hydra.Power end
    local xperl = _G.XPerl_Player
    if type(xperl) == "table" and type(xperl.statsFrame) == "table" and usableManaBar(xperl.statsFrame.manaBar) then
        return xperl.statsFrame.manaBar
    end
    if usableManaBar(_G.XPerl_PlayerstatsFramemanaBar) then return _G.XPerl_PlayerstatsFramemanaBar end
    local frame = _G.PlayerFrame
    local content = type(frame) == "table" and frame.PlayerFrameContent
    local main = type(content) == "table" and content.PlayerFrameContentMain
    local area = type(main) == "table" and main.ManaBarArea
    local bar = type(area) == "table" and area.ManaBar
    if usableManaBar(bar) then return bar end
    if usableManaBar(_G.PlayerFrameManaBar) then return _G.PlayerFrameManaBar end
end

local function hideMana()
    pendingManaSmooth = false
    if manaOverlay then
        if manaOverlay.shown then
            manaOverlay.shown = false
            pcall(setBarValue, manaOverlay.bar, 0, true)
        end
        if BIT.SmoothBridge then BIT.SmoothBridge.HideOwner(manaOverlay) end
        if manaOverlay._sabLive then
            manaOverlay._sabLive = false
            pcall(manaOverlay.bar.SetAlpha, manaOverlay.bar, 1)
        end
        if manaOverlay.particlesFx then manaOverlay.particlesFx:SetEnabled(false) end
        manaOverlay.clip:Hide()
    end
end

local function applyManaOverlay(o, fill, span, alpha, amount, maxMana, reversed, vertical, topIn, botIn)
    topIn, botIn = topIn or 0, botIn or 0
    if o.fill ~= fill or o.span ~= span or o.reversed ~= reversed or o.vertical ~= vertical
        or o.topIn ~= topIn or o.botIn ~= botIn then
        o.bar:ClearAllPoints()
        o.bar:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
        o.bar:SetReverseFill(reversed)
        if vertical then
            if reversed then
                o.bar:SetPoint("TOPLEFT", fill, "BOTTOMLEFT")
                o.bar:SetPoint("TOPRIGHT", fill, "BOTTOMRIGHT")
            else
                o.bar:SetPoint("BOTTOMLEFT", fill, "TOPLEFT")
                o.bar:SetPoint("BOTTOMRIGHT", fill, "TOPRIGHT")
            end
            o.bar:SetHeight(span)
        else
            if reversed then
                o.bar:SetPoint("TOPRIGHT", fill, "TOPLEFT", 0, -topIn)
                o.bar:SetPoint("BOTTOMRIGHT", fill, "BOTTOMLEFT", 0, botIn)
            else
                o.bar:SetPoint("TOPLEFT", fill, "TOPRIGHT", 0, -topIn)
                o.bar:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT", 0, botIn)
            end
            o.bar:SetWidth(span)
        end
        o.fill, o.span, o.reversed, o.vertical, o.topIn, o.botIn = fill, span, reversed, vertical, topIn, botIn
    end
    if o.alpha ~= alpha then
        o.bar:SetStatusBarColor(0.3, 0.6, 1, alpha)
        o.alpha = alpha
    end
    o.bar:SetMinMaxValues(0, maxMana)
    if not o.shown and hasNativeSmooth() then
        setBarValue(o.bar, 0, true)
        o.clip:Show()
        o.shown = true
        pendingManaSmooth = true
        return
    end
    setBarValue(o.bar, amount, not o.shown)
    o.shown = true
end

local function updateMana()
    local powerType = plainAsk(UnitPowerType, "player")
    if powerType ~= nil and powerType ~= 0 then return hideMana() end
    local amount = settings and settings.player ~= false and settings.showDrink ~= false and ns.Hots
        and ns.Hots.ManaFor("player", ns.HotHorizon()) or nil
    if not amount then return hideMana() end
    local alpha = (tonumber(settings.hotOpacity) or 40) / 100
    if alpha <= 0 then return hideMana() end
    local maxMana = ask(UnitPowerMax, "player", 0)
    if maxMana == nil or (not isSecret(maxMana) and (type(maxMana) ~= "number" or maxMana <= 0)) then
        return hideMana()
    end
    local host = playerManaBar()
    local fill = host and plainAsk(host.GetStatusBarTexture, host) or nil
    if not fill then return hideMana() end
    if not manaOverlay then
        if plainAsk(InCombatLockdown) == true and plainAsk(host.IsProtected, host) == true then return hideMana() end
        local clip = createOverlayFrame("Frame", nil, host)
        clip:SetClipsChildren(true)
        local bar = createOverlayFrame("StatusBar", nil, clip)
        bar:SetStatusBarTexture(WHITE)
        manaOverlay = { clip = clip, bar = bar }
    end
    local o = manaOverlay
    if o.host ~= host then
        o.clip:SetParent(host)
        o.clip:ClearAllPoints()
        o.clip:SetAllPoints(host)
        if BIT.UI and BIT.UI.BarMask then BIT.UI.BarMask.ApplyToBar(o.bar, host, true) end
        o.host, o.fill, o.span, o.reversed, o.vertical, o.topIn, o.botIn = host, nil, nil, nil, nil, nil, nil
    end
    -- Mana bar ladder: CastPrediction ManaCost (+2/+3/+4), HealPrediction Drink (+6/+7/+8/+9).
    local lvl = math.min(plainLevel(host) + 6, 9999)
    if o.level ~= lvl then
        o.clip:SetFrameLevel(lvl)
        if type(o.bar.SetFrameLevel) == "function" then pcall(o.bar.SetFrameLevel, o.bar, math.min(lvl + 1, 9999)) end
        o.level = lvl
    end
    local orientation = ask(host.GetOrientation, host)
    local vertical = not isSecret(orientation) and orientation == "VERTICAL"
    local span = vertical and healthBarHeight(host) or healthBarWidth(host)
    local reversed = plainAsk(host.GetReverseFill, host) == true
    local topIn, botIn = 0, 0
    if not vertical and BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.UnmaskedInset) == "function" then
        topIn, botIn = BIT.UI.BarMask.UnmaskedInset(host)
    end
    local texId = (settings.hotTexture == "fx_caustics" or settings.fillTexture == "fx_caustics") and "fx_caustics" or "flat"
    if o.drinkTex ~= texId then
        local path, tiled = resolveTextureEntry(texId)
        o.bar:SetStatusBarTexture(path)
        local mFill = o.bar:GetStatusBarTexture()
        if mFill then
            if tiled then
                mFill:SetTexture(path, "REPEAT", "REPEAT")
                mFill:SetHorizTile(true)
                mFill:SetVertTile(true)
            else
                mFill:SetHorizTile(false)
                mFill:SetVertTile(false)
            end
        end
        if BIT.UI and BIT.UI.BarMask then BIT.UI.BarMask.Refresh(o.bar) end
        o.drinkTex = texId
        o.alpha = nil
    end
    local ok = pcall(applyManaOverlay, o, fill, span, alpha, amount, maxMana, reversed, vertical, topIn, botIn)
    if not ok then
        o.fill, o.span, o.alpha, o.reversed, o.vertical, o.topIn, o.botIn = nil, nil, nil, nil, nil, nil, nil
    end
    o.clip:SetShown(ok)
    local sabLive = false
    if BIT.SmoothBridge then
        local s = o._sabSpec
        if not s then s = {}; o._sabSpec = s end
        local rawStrata = ask(host.GetFrameStrata, host)
        s.active = ok and not vertical
        s.parent = o.clip
        s.anchorBar = o.bar
        s.copyFrom = o.bar
        s.reverse = reversed
        s.vertical = vertical
        s.theme = "nagrand"
        s.r, s.g, s.b, s.alpha = 0.3, 0.6, 1, alpha
        s.maskBar = host
        s.level = math.min(lvl + 2, 9999)
        s.strata = (not isSecret(rawStrata) and type(rawStrata) == "string") and rawStrata or nil
        s.spill = false
        sabLive = BIT.SmoothBridge.SyncBar(o, "drink", s)
    end
    if o._sabLive ~= sabLive then
        o._sabLive = sabLive
        pcall(o.bar.SetAlpha, o.bar, sabLive and 0 or 1)
    end
    if BIT.BarFX then
        local drinkTex = ok and o.bar:GetStatusBarTexture() or nil
        local dir = BIT.BarFX.Direction(vertical, reversed)
        if ok and settings.particlesFx == true and drinkTex then
            if not o.particlesFx then
                -- Mana bar ladder: Drink clip (+6), bar (+7), Smooth Animated Bars (+8), particles (+10).
                local okP, part = pcall(BIT.BarFX.AttachParticles, host, { barHost = host, anchorTex = drinkTex, direction = dir, style = "drink", poolSize = 8, levelOffset = 10 })
                if okP then o.particlesFx = part end
            end
            if o.particlesFx then
                o.particlesFx:SetHost(host, nil, host)
                o.particlesFx:SetAnchor(drinkTex, dir)
                o.particlesFx:SetStyle("drink", 0.62, 0.88, 1, 1)
                o.particlesFx:SetEnabled(true)
            end
        elseif o.particlesFx then
            o.particlesFx:SetEnabled(false)
        end
    end
end

local seenScratch = {}
local dirtyUnits = {}
local hasDirtyUnits, hotDirty, plateDirtySweep = false, false, false
local FULL_SWEEP_INTERVAL = 1.0
local function anySurfaceEnabled()
    return settings and (settings.player or settings.target or settings.focus or settings.targettarget
        or settings.pet or settings.party or settings.raid or settings.nameplates)
end

function ns.MarkHotDirty()
    hotDirty = true
end

local function updatePrimaryUnit(unit, bar, enabled, full, hasHots, seen)
    if full and type(bar) == "table" then seen[bar] = true end
    if full or dirtyUnits[unit] or hasHots then
        updateBar(unit, bar, enabled)
        return
    end
    local o = type(bar) == "table" and overlays[bar] or nil
    if o and (o.hadHot or o.shown) then
        updateBar(unit, bar, enabled)
    end
end

local function updateAll(incremental)
    if not settings then return end
    if not anySurfaceEnabled() then
        for _, o in pairs(overlays) do
            if not o.sample then hideOverlay(o) end
        end
        hideMana()
        if ns.afterRefresh then pcall(ns.afterRefresh) end
        return
    end
    local full = not incremental
    if full then
        clearMap(seenScratch)
        groupBarsDirty = true
    end
    local seen = seenScratch
    local hasHots = ns.Hots and type(ns.Hots.HasAnyActive) == "function" and ns.Hots.HasAnyActive() or false
    local pBar, tBar, fBar, ttBar, petB = playerBar(), targetBar(), focusBar(), targetTargetBar(), petBar()
    updatePrimaryUnit("player", pBar, settings.player, full, hasHots, seen)
    updatePrimaryUnit("target", tBar, settings.target, full, hasHots, seen)
    updatePrimaryUnit("focus", fBar, settings.focus, full, hasHots, seen)
    updatePrimaryUnit("targettarget", ttBar, settings.targettarget, full, hasHots, seen)
    updatePrimaryUnit("pet", petB, settings.pet, full, hasHots, seen)
    if (settings.party or settings.raid) and (type(IsInGroup) ~= "function" or plainAsk(IsInGroup) ~= false) then
        local gBars = groupBars(not full)
        for i = 1, #gBars do
            local entry = gBars[i]
            if entry.bar ~= pBar then
                local isRaid = entry.kind == "raid" or (entry.kind == nil and entry.unit:sub(1, 4) == "raid")
                local wanted = isRaid and settings.raid or settings.party
                if full then
                    if type(entry.bar) == "table" then seen[entry.bar] = true end
                    updateBar(entry.unit, entry.bar, wanted, nil, entry.compact)
                else
                    local o = overlays[entry.bar]
                    if dirtyUnits[entry.unit] or (o and o.hadHot) then
                        updateBar(entry.unit, entry.bar, wanted, nil, entry.compact)
                    end
                end
            end
        end
    end
    if settings.nameplates then
        if full or plateDirtySweep then
            local pBars = nameplateBars()
            for i = 1, #pBars do
                local entry = pBars[i]
                if full and type(entry.bar) == "table" then seen[entry.bar] = true end
                updateBar(entry.unit, entry.bar, settings.nameplates, entry.plate)
            end
            plateDirtySweep = false
        elseif hasDirtyUnits or (ns.Hots and ns.Hots.HasAnyActive()) then
            local pBars = nameplateBars()
            for i = 1, #pBars do
                local entry = pBars[i]
                local o = overlays[entry.bar]
                if dirtyUnits[entry.unit] or (o and o.hadHot) then
                    updateBar(entry.unit, entry.bar, settings.nameplates, entry.plate)
                end
            end
        end
        -- Immediately hide any plate overlay whose health bar turned hidden / name-only / alpha 0.
        for healthBar, o in pairs(overlays) do
            if o.isPlate and o.shown and not o.sample and not visiblePlateBar(healthBar) then
                o.snap = true
                hideOverlay(o)
            end
        end
    end
    if hasDirtyUnits then
        clearMap(dirtyUnits)
        hasDirtyUnits = false
    end
    if full then
        -- Replaced primary bars, departed group bars and hidden nameplates must all leave the display.
        -- (the settings window's sample bar is not one of them: its overlay belongs to the preview, which draws and hides it itself)
        for healthBar, o in pairs(overlays) do
            if not seen[healthBar] and not o.sample then hideOverlay(o) end
        end
    end
    if full or hasHots or (manaOverlay and manaOverlay.shown) then
        local okMana, errMana = pcall(updateMana)
        if not okMana then
            hideMana()
            trace("ERROR in mana update: " .. tostring(errMana))
        end
    end
    if ns.afterRefresh then pcall(ns.afterRefresh) end
end
ns.UpdateAll = updateAll

---------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------

local UNIT_EVENTS = {
    UNIT_HEAL_PREDICTION = true,
}

local function migrateSettings(s)
    if type(s) ~= "table" then return end
    if s.heightDefaultVersion ~= 1 then
        if s.heightPercent == 45 then s.heightPercent = 100 end
        s.heightDefaultVersion = 1
    end
    -- The incoming-heal number is on by default; saved values from when it was off follow once.
    if s.textDefaultVersion ~= 1 then
        s.showText = true
        s.textDefaultVersion = 1
    end
    -- "Show overheal outside the bar" is off by default; saved values from when it was on follow once.
    if s.overhealDefaultVersion ~= 2 then
        if s.overheal == true then s.overheal = false end
        s.overhealDefaultVersion = 2
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("PLAYER_FOCUS_CHANGED")
frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
frame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
frame:RegisterEvent("PLAYER_DEAD")
if type(frame.RegisterUnitEvent) == "function" then
    pcall(frame.RegisterUnitEvent, frame, "UNIT_DISPLAYPOWER", "player")
else
    pcall(frame.RegisterEvent, frame, "UNIT_DISPLAYPOWER")
end
for event in pairs(UNIT_EVENTS) do frame:RegisterEvent(event) end

local platesDirty = false
frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        if BIT.ShouldRun and not BIT.ShouldRun("HealPrediction") then
            ns.off = true
            self:UnregisterAllEvents()
            self:SetScript("OnUpdate", nil)
            if ns.Hots and type(ns.Hots.Disable) == "function" then ns.Hots.Disable() end
            return
        end
        settings = BIT.Settings("HealPrediction", DEFAULTS)
        migrateSettings(settings)
        ns.settings = settings
        updateAll()
        self:UnregisterEvent("ADDON_LOADED")
        return
    end
    if not settings then return end
    if event == "PLAYER_DEAD" then
        hideMana()
        return
    end
    if event == "UNIT_DISPLAYPOWER" then
        if isSecret(arg1) or arg1 ~= "player" then return end
        local powerType = plainAsk(UnitPowerType, "player")
        if powerType ~= nil and powerType ~= 0 then hideMana() end
        return
    end
    if event == "NAME_PLATE_UNIT_REMOVED" then
        if not isSecret(arg1) and type(arg1) == "string" then
            local rawPlate = (type(C_NamePlate) == "table" and type(C_NamePlate.GetNamePlateForUnit) == "function")
                and ask(C_NamePlate.GetNamePlateForUnit, arg1) or nil
            local plate = (not isSecret(rawPlate) and type(rawPlate) == "table") and rawPlate or nil
            local bar = plate and nameplateHealthBar(plate) or nil
            local o = bar and overlays[bar] or nil
            if o then
                o.snap = true; o.unit = nil
                hideOverlay(o)
            else
                -- Platynator / Plater may hide its display before our handler runs, leaving
                -- nameplateHealthBar nil or returning a different bar: clear any overlay bound to this plate or unit.
                for _, ov in pairs(overlays) do
                    if ov.isPlate and ((plate and ov.plate == plate) or ov.unit == arg1) then
                        ov.snap = true; ov.unit = nil
                        hideOverlay(ov)
                    end
                end
            end
        end
        if settings.nameplates then platesDirty = true; plateDirtySweep = true end
        return
    end
    if event == "NAME_PLATE_UNIT_ADDED" then
        if type(C_NamePlate) == "table" and type(C_NamePlate.GetNamePlateForUnit) == "function"
            and not isSecret(arg1) and type(arg1) == "string" then
            local plate = ask(C_NamePlate.GetNamePlateForUnit, arg1)
            local bar = nameplateHealthBar(plate)
            local o = bar and overlays[bar] or nil
            if o then o.snap = true end
        end
        if settings.nameplates then platesDirty = true; plateDirtySweep = true end
        return
    end
    if UNIT_EVENTS[event] then
        if not isSecret(arg1) and type(arg1) == "string" and arg1 ~= "" then
            dirtyUnits[arg1] = true
            hasDirtyUnits = true
        end
        if ns.onHealPredictionEvent then
            ns.onHealPredictionEvent(arg1)
        end
        return
    end
    if event == "PLAYER_TARGET_CHANGED" then
        local tBar = targetBar()
        if type(tBar) == "table" and overlays[tBar] then overlays[tBar].snap = true end
        local ttBar = targetTargetBar()
        if type(ttBar) == "table" and overlays[ttBar] then overlays[ttBar].snap = true end
    elseif event == "PLAYER_FOCUS_CHANGED" then
        local fBar = focusBar()
        if type(fBar) == "table" and overlays[fBar] then overlays[fBar].snap = true end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        groupBarsDirty = true
        for _, o in pairs(overlays) do o.snap = true end
    end
    -- World, group, target or focus changes.
    updateAll(false)
end)

-- Periodic updates advance HoTs, flush dirty incoming-heal units, and run a 1s discovery sweep.
local sinceUpdate, sinceFull = 0, 0
frame:SetScript("OnUpdate", function(self, elapsed)
    if not settings then return end
    if next(pendingSmooth) ~= nil then
        for healthBar, o in pairs(pendingSmooth) do
            pendingSmooth[healthBar] = nil
            if o and o.shown and type(o.unit) == "string" then
                updateBar(o.unit, healthBar, o.lastEnabled ~= false, o.plate, o.compact)
            end
        end
    end
    if pendingManaSmooth then
        pendingManaSmooth = false
        pcall(updateMana)
    end
    sinceUpdate = sinceUpdate + elapsed
    sinceFull = sinceFull + elapsed
    if sinceUpdate < UPDATE_INTERVAL and not ((platesDirty or hasDirtyUnits) and sinceUpdate >= 0.05) then return end
    local doFull = sinceFull >= FULL_SWEEP_INTERVAL or hotDirty
    sinceUpdate, platesDirty, hotDirty = 0, false, false
    if doFull then sinceFull = 0 end
    if not anySurfaceEnabled() then return end
    local ok, err = pcall(updateAll, not doFull)
    if not ok and not warned then
        warned = true
        print("Update error (logged once): " .. tostring(err))
    end
end)
if BIT.Perf then BIT.Perf.Watch(frame, "OnEvent", "HealPrediction") end
if BIT.Perf then BIT.Perf.Watch(frame, "OnUpdate", "HealPrediction") end

---------------------------------------------------------------------------------------------
-- The probe: what the client answers right now
---------------------------------------------------------------------------------------------

local function probeValue(v)
    if v == nil then return "nil" end
    if isSecret(v) then return "secret" end
    if type(v) == "number" then return tostring(math.floor(v + 0.5)) end
    return "unknown"
end

function ns.Probe()
    local lines = {}
    lines[#lines + 1] = "UnitGetIncomingHeals " .. (type(UnitGetIncomingHeals) == "function" and "present" or "missing")
        .. "; C_UnitAuras " .. (type(C_UnitAuras) == "table" and "present" or "missing")
    local function line(unit, hot)
        if type(UnitExists) == "function" then
            local ok, exists = pcall(UnitExists, unit)
            if not ok or isSecret(exists) or not exists then return end
        end
        if hot == nil and ns.Hots then hot = ns.Hots.AmountFor(unit, ns.HotHorizon()) end
        lines[#lines + 1] = string.format("%s: own %s, all %s, hot %s, maxHealth %s", unit,
            probeValue(readIncoming(unit, false)), probeValue(readIncoming(unit, true)),
            probeValue(hot), probeValue(ask(UnitHealthMax, unit)))
    end
    line("player")
    line("target")
    line("focus")
    line("targettarget")
    line("pet")
    for i = 1, 40 do
        local unit = "raid" .. i
        if type(UnitExists) == "function" then
            local ok, exists = pcall(UnitExists, unit)
            if not ok or isSecret(exists) or not exists then break end
            line(unit)
        else
            break
        end
    end
    for i = 1, 4 do line("party" .. i) end
    for _, entry in ipairs(nameplateBars()) do
        local own = readIncoming(entry.unit, false)
        local all = readIncoming(entry.unit, true)
        local hot = ns.Hots and ns.Hots.AmountFor(entry.unit, ns.HotHorizon()) or nil
        local isTarget = plainAsk(UnitIsUnit, entry.unit, "target") == true
        local hasIncoming = isSecret(own) or (type(own) == "number" and own > 0)
            or isSecret(all) or (type(all) == "number" and all > 0)
            or (type(hot) == "number" and hot > 0)
        if isTarget or hasIncoming then line(entry.unit, hot) end
    end
    for _, text in ipairs(lines) do print(text) end
    return lines
end

local function findNameplateBar(unit)
    local plates = nameplateBars()
    for _, entry in ipairs(plates) do
        if unit == "nameplate" then
            if plainAsk(UnitIsUnit, entry.unit, "target") == true then return entry.unit, entry.bar, false end
        elseif entry.unit == unit then
            return entry.unit, entry.bar, false
        end
    end
    if unit == "nameplate" and plates[1] then return plates[1].unit, plates[1].bar, true end
    return nil, nil, false
end

if BIT.RegisterCommand then
    BIT.RegisterCommand("healprobe", function() ns.Probe() end)
    -- ponytail: temporary HoT diagnosis; remove once the overlay is confirmed in game.
    BIT.RegisterCommand("healdebug", function(unit)
        if not unit or unit == "" then unit = "player" end
        local bars = { player = playerBar, target = targetBar, focus = focusBar, targettarget = targetTargetBar, pet = petBar }
        local resolvedUnit, bar, fellBack, enabledKey = unit, nil, false, unit
        if bars[unit] then
            bar = bars[unit]()
        elseif unit == "nameplate" or unit:match("^nameplate%d+$") then
            resolvedUnit, bar, fellBack = findNameplateBar(unit)
            enabledKey = "nameplates"
            if not resolvedUnit then print("No matching nameplate visible.") return end
            if fellBack then
                print("Target has no visible nameplate; falling back to " .. resolvedUnit .. ".")
            end
        else
            print("/upt healdebug player|target|focus|targettarget|pet|nameplate|nameplateN")
            return
        end
        if not ns.Hots then print("Hots module not loaded") return end
        for _, text in ipairs(ns.Hots.Debug(resolvedUnit)) do print(text) end
        -- what the client itself projects for the unit (a HoT's next tick may be in it) and what the bar can show
        print(string.format("%s: client incoming own %s, all %s; health %s / %s; horizon used %s", resolvedUnit,
            probeValue(readIncoming(resolvedUnit, false)), probeValue(readIncoming(resolvedUnit, true)),
            probeValue(ask(UnitHealth, resolvedUnit)), probeValue(ask(UnitHealthMax, resolvedUnit)),
            tostring(ns.HotHorizon())))
        local o = type(bar) == "table" and overlays[bar] or nil
        local function safe(value)
            if isSecret(value) then return "SECRET" end
            return tostring(value)
        end
        local function shown(f) local ok, v = pcall(f.IsShown, f) return ok and safe(v) or "?" end
        local assist = safe(ask(UnitCanAssist, "player", resolvedUnit))
        print(string.format("%s bar=%s width=%s overlay=%s shown=%s assist=%s enabled=%s", resolvedUnit, tostring(bar),
            type(bar) == "table" and safe(ask(bar.GetWidth, bar)) or "-", o and "yes" or "no",
            o and tostring(o.shown) or "-", assist, tostring(settings and settings[enabledKey])))
        if o and o.label then
            local okText, text = pcall(o.label.GetText, o.label)
            print("number label: shown=" .. shown(o.label) .. " text=" .. (okText and safe(text) or "?")
                .. " (Show a number: " .. tostring(settings and settings.showText) .. ")")
        end
        if o and o.hot then
            local ok, v = pcall(o.hot.bar.GetValue, o.hot.bar)
            local okW, w = pcall(o.hot.clip.GetWidth, o.hot.clip)
            print(string.format("hot layer: clip shown=%s bar shown=%s value=%s clipWidth=%s", shown(o.hot.clip),
                shown(o.hot.bar), ok and safe(v) or "?", okW and safe(w) or "?"))
        end
    end)
end

-- The settings tab's sample: the very same overlay, on a mock bar, with plain numbers.
-- flag: the setting that switches this frame on ("target" by default; "player", "party" ... for the preview's other mocks)
function ns.DrawSample(healthBar, maxHealth, heal, others, hot, flag)
    if not settings then return false end
    local o = overlayFor(healthBar)
    if not o then return false end
    o.sample = true
    if settings[flag or "target"] == false then
        hideOverlay(o)
        return true
    end
    local incoming = settings.allHealers and others or heal
    local everyone = settings.showOthers ~= false and not settings.allHealers and others or nil
    if everyone ~= nil and (everyone <= 0 or (type(incoming) == "number" and everyone <= incoming)) then
        everyone = nil
    end
    local hasDirect = incoming ~= nil and incoming > 0
    local hasOthers = everyone ~= nil and everyone > 0
    local shownHot = settings.showHots ~= false and hot or nil
    if not hasDirect and not hasOthers and (not shownHot or shownHot <= 0) then
        hideOverlay(o)
        return true
    end
    local ok = pcall(function()
        paintOverlay(o)
        layoutOverlay(o, healthBar, hasDirect, hasOthers)
        setLayer(o, maxHealth, incoming, true)
        if not hasDirect then
            o.bar:SetMinMaxValues(0, maxHealth)
            setBarValue(o.bar, 0, true)
            o.bar:Show()
            o.clip:Show()
        end
        setLayer(o.others, maxHealth, everyone, true)
        setLayer(o.hot, maxHealth, shownHot, true)
        if o.overReady then
            setLayer(o.overDirect, maxHealth, everyone or incoming, true)
            setLayer(o.overHot, maxHealth, shownHot, true)
        end
        o.unit = flag or "target"
        o.compact = false
        setLabel(o, healthBar, incoming, shownHot, everyone)
        o.shown = true
        ns._syncHealBarFX(o, healthBar, hasDirect, shownHot ~= nil and shownHot > 0, hasOthers, hasDirect)
    end)
    return ok
end

function ns.HideSample(healthBar)
    local o = overlays[healthBar]
    if o then hideOverlay(o) end
end

-- Shared with the options module.
ns._settings = function() return settings end
ns._defaults = function() return DEFAULTS end
ns._updateAll = updateAll
ns.DEFAULTS = DEFAULTS

if BIT.SmoothBridge then
    BIT.SmoothBridge.RegisterRefresh(function()
        if settings then
            updateAll(false)
            updateMana()
        end
    end)
end

if BIT.RegisterWaker then
    BIT.RegisterWaker("HealPrediction", function()
        if not settings and type(BIT.Settings) == "function" then
            settings = BIT.Settings("HealPrediction", DEFAULTS)
            migrateSettings(settings)
            ns.settings = settings
        end
    end)
end
