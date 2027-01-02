-- UsefulPlatesAndTooltips module DoTInfo: the focus frame. The damage marker (and optionally the kill icon) on
-- the focus frame's health bar, for your DoTs on the focused mob. From Does It Die v0.8.0's Focus.lua by Joe
-- Greive (MIT; based on toughnuts99's patch, issue #12), rebuilt on this module's nameplate widgets
-- (ns.barMarker): the look is the Nameplates tab's, the mode (focusMode) is the focus frame's own.
--
-- Tracking is per mob already (ns.dotBreakdownForUnit) and UNIT_COMBAT reports hits on the focus, so this is only
-- display. The same secret-value trick as the nameplates: StatusBars are fed the mob's hidden health and do the
-- comparing. The widgets hang off a frame of our own rather than the bar's parent: unit frame addons may put the
-- bar in a clipping frame, which would cut off a kill icon beside the bar. So they're hidden by hand whenever
-- there's no focus, the bar isn't visible or there are no DoTs, and pinned so the nameplate refresh leaves them
-- alone. Bar: EllesmereUI's focus frame, else Blizzard's (BIT.Plate.UnitFrame("focus")).

local ADDON_NAME, BIT = ...
-- UsefulPlatesAndTooltips's own namespace for the module, shared by its files.
local ns = BIT.Module("DoTInfo")

local UPDATE_INTERVAL = 0.2
local LAYER_CHECK_INTERVAL = 1
local MAX_LEVEL = 10000

local isSecret = BIT.IsSecret
local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame

local host = createOverlayFrame("Frame", nil, UIParent)
host:SetAllPoints(UIParent)
local widgets, lastBar
local layerCheckedAt, layerBar, topStrata, topLevel, slowLayerLogged = -math.huge, nil, nil, nil, false

-- For /dotinfo marker: the focus widgets and the bar they were last drawn on.
function ns.focusState() return widgets, lastBar end

-- The look the nameplates use, except the mode.
local focusLook = setmetatable({}, { __index = function(_, key)
    if key == "nameplateMode" then return ns.db.focusMode end
    return ns.db[key]
end })

local function fxTexPath(id)
    if ns._fxTexPath then return ns._fxTexPath(id) end
    if type(id) ~= "string" or id:sub(1, 3) ~= "fx_" then return nil end
    local entry = (BIT.Looks and BIT.Looks.Texture and BIT.Looks.Texture(id))
        or (ns.lists and ns.lists.fills and ns.findById and ns.findById(ns.lists.fills, id))
    if entry and entry.id == id and entry.path then return entry.path end
    return "Interface\\AddOns\\" .. (ADDON_NAME or "UsefulPlatesAndTooltips") .. "\\Core\\Textures\\Fill\\Fill_" .. id
end

local function hide()
    if widgets then
        if BIT.TextOverlay and lastBar then BIT.TextOverlay.Release(lastBar, "dot_focus") end
        if widgets.particlesFx then
            if widgets.particlesFx.Stop then widgets.particlesFx:Stop() else widgets.particlesFx:SetEnabled(false) end
        end
        if widgets.focusScroll then widgets.focusScroll:SetEnabled(false) end
        if widgets.waveFront then widgets.waveFront:SetEnabled(false) end
        widgets._focusLastTotal = 0
        widgets._focusLastScale = nil
        ns.barMarker.hide(widgets)
    end
end

function ns._focusParticles(w, bar, span)
    local vert, rev = BIT.BarFX.BarAxis(w.marker)
    local dir = BIT.BarFX.Direction(vert, rev)
    if not w.particlesFx then
        -- Sits at w.marker (+10) + 5 = +15, strictly above cueLayer (+14) and below iconWindow (+16).
        w.particlesFx = BIT.BarFX.AttachParticles(w.marker, { barHost = bar, visibilityHost = bar, anchorTex = span, direction = dir, poolSize = 10, levelOffset = 5, priority = 3 })
    end
    local part = w.particlesFx
    if part.SetPriority then part:SetPriority(3) end
    part:SetHost(w.marker, nil, bar, bar)
    part:SetAnchor(span, dir)
    return part
end

-- Lightweight BarFX on the focus frame (works on Blizzard, ElvUI, DaylightUI, HydraUI, EllesmereUI, X-Perl).
local function syncFocusBarFX(w, bar, entries, total, maxHealth)
    if not ns.db or not w or not w.marker then return end
    local db = ns.db
    local active = not w.hidden and not w.refused and db.showMarkers ~= false
    if BIT.TextOverlay and bar then
        if active and total ~= nil and total > 0 then
            BIT.TextOverlay.Hold(bar, "dot_focus", topStrata, topLevel and math.min(topLevel + 15, MAX_LEVEL - 3) or ((w.clip and w.clip:GetFrameLevel() or 0) + 4))
        else
            BIT.TextOverlay.Release(bar, "dot_focus")
        end
    end
    if not BIT.BarFX then return end
    local span = w.span or w.marker:GetStatusBarTexture()
    if not span then
        if w.focusScroll then w.focusScroll:SetEnabled(false) end
        if w.waveFront then w.waveFront:SetEnabled(false) end
        if w.particlesFx then w.particlesFx:SetEnabled(false) end
        return
    end
    if ns.syncPlateLiquid and ns.syncPlateLiquid(w, entries, total, db, active, bar) then
        -- None of the effects made for a flat fill; a landing DoT still splashes below.
        active = false
        local now, scale = total or 0, w.animScale
        if db.flashOnApply ~= false and now > 0 and ((w._focusLastTotal or 0) <= 0
            or (w._focusLastScale == scale and now > (w._focusLastTotal or 0) + 1.5)) then
            BIT.LiquidFX.Splash(w, 0.6)
            if w.particlesFx and w.particlesFx.enabled then w.particlesFx:Burst(1) end
        end
        if w.focusScroll then w.focusScroll:SetEnabled(false) end
        if w.waveFront then w.waveFront:SetEnabled(false) end
        w._focusLastTotal, w._focusLastScale = now, scale
        if db.particlesFx == true then
            local part = ns._focusParticles(w, bar, span)
            part:SetStyle(BIT.BarFX.SchoolKey(entries[1].school, false), nil, nil, nil, 1)
            part:SetDotIcons(entries, w.segments, db.plateDotColors == "single" and span or nil)
            part:SetEnabled(true)
        elseif w.particlesFx then
            w.particlesFx:SetEnabled(false)
        end
        return
    end
    local lead = entries and entries[1] or nil
    if entries then
        for i = 1, #entries do
            if entries[i].school == 1 then lead = entries[i] break end
        end
    end
    local pr, pg, pb = 1, 0.2, 0.2
    if db.plateDotColors ~= "single" and lead and type(ns.dotColor) == "function" then
        local lc = ns.dotColor(lead, db.plateDotColors)
        pr, pg, pb = lc[1], lc[2], lc[3]
    elseif type(ns.colorOf) == "function" then
        pr, pg, pb = ns.colorOf(db.plateFillColor, db.plateFillOpacity)
    end
    local reduced = BIT.GlobalReducedMotion and BIT.GlobalReducedMotion()
    local scrollPath = active and w.clip and BIT.BarFX.AttachScroll
        and not reduced
        and fxTexPath(db.plateFillTexture) or nil
    local wantWave = active and w.clip and not reduced and db.wavyFront == true
        and BIT.BarFX.AttachWaveFront ~= nil and total ~= nil and total > 0
    if wantWave then
        local maxSeg = w.segments and #w.segments or 8
        local edgeEntry = entries and entries[math.min(#entries, maxSeg)] or lead
        local wr, wg, wb = pr, pg, pb
        if db.plateDotColors ~= "single" and edgeEntry and type(ns.dotColor) == "function" then
            local ec = ns.dotColor(edgeEntry, db.plateDotColors)
            wr, wg, wb = ec[1], ec[2], ec[3]
        end
        if not w.waveFront then
            w.waveFront = BIT.BarFX.AttachWaveFront(w.clip, span, {
                layerHost = w.clip,
                barHost = bar,
                heightHost = w.marker,
                maskBar = bar,
                levelOffset = 2,
                reverse = w.reverse == true,
            })
        else
            w.waveFront:SetHost(w.clip, w.clip, bar, w.marker)
            w.waveFront:SetSpan(span)
            w.waveFront:SetMask(bar)
            w.waveFront:SetReverse(w.reverse == true)
        end
        w.waveFront:SetColor(wr, wg, wb, (db.plateFillOpacity or 85) / 100)
        w.waveFront:SetEnabled(true)
    elseif w.waveFront then
        w.waveFront:SetEnabled(false)
    end
    if scrollPath then
        if not w.focusScroll then
            w.focusScroll = BIT.BarFX.AttachScroll(w.clip, span, scrollPath, {
                layerHost = w.clip,
                barHost = bar,
                maskBar = bar,
                visibilityHost = bar,
                levelOffset = 1,
                blend = "ADD",
                speedU = 0.09,
                speedV = 0.02,
            })
        else
            w.focusScroll:SetHost(w.clip, w.clip, bar, bar)
            w.focusScroll:SetSpan(span, bar)
            w.focusScroll:SetMask(bar)
            w.focusScroll:SetTexture(scrollPath)
        end
        w.focusScroll:SetSpeed(w.reverse and -0.09 or 0.09, 0.02)
        w.focusScroll:SetColor(pr, pg, pb, 0.28 * ((db.plateFillOpacity or 85) / 100))
        w.focusScroll:SetEnabled(true)
    elseif w.focusScroll then
        w.focusScroll:SetEnabled(false)
    end
    local wantPart = active and db.particlesFx == true
    if wantPart then
        local part = ns._focusParticles(w, bar, span)
        part:SetStyle(BIT.BarFX.SchoolKey(lead and lead.school or nil, false), pr, pg, pb, 1)
        part:ClearIcons()
        part:SetEnabled(true)
    elseif w.particlesFx then
        w.particlesFx:SetEnabled(false)
    end
    local prevTotal = w._focusLastTotal or 0
    local prevScale = w._focusLastScale
    local curScale = w.animScale
    w._focusLastTotal = active and (total or 0) or 0
    w._focusLastScale = active and curScale or nil
    if active and db.flashOnApply ~= false and total and total > 0
        and (prevTotal <= 0 or (prevScale == curScale and total > prevTotal + 1.5)) then
        local fr, fg, fb = pr, pg, pb
        if db.plateDotColors ~= "single" and entries and #entries > 0 and type(ns.dotColor) == "function" then
            local newest = entries[1]
            for i = 2, #entries do
                if (entries[i].appliedAt or 0) >= (newest.appliedAt or 0) then newest = entries[i] end
            end
            local c = ns.dotColor(newest, db.plateDotColors)
            fr, fg, fb = c[1], c[2], c[3]
        end
        if ns.flashPlate then
            ns.flashPlate(w, fr, fg, fb)
        else
            local layer = w.cueLayer or w.clip
            if w.clip and BIT.BarFX.CreateSpanPunch then
                if not w.punch then
                    w.punch = BIT.BarFX.CreateSpanPunch(w.clip, span, { layerHost = layer, levelOffset = 1, reverse = w.reverse == true })
                end
                w.punch:SetReverse(w.reverse == true)
                w.punch:Play(fr, fg, fb)
            end
            if w.clip and BIT.BarFX.CreateGlint then
                if not w.glint then
                    w.glint = BIT.BarFX.CreateGlint(layer, span, { layerHost = layer, levelOffset = 1, duration = 0.85 })
                end
                w.glint:SetColor(fr * 0.35 + 0.65, fg * 0.35 + 0.65, fb * 0.35 + 0.65)
                w.glint:Play(w.reverse == true)
            end
            if w.particlesFx and w.particlesFx.enabled then w.particlesFx:Burst(5, 0.95) end
        end
        if w.focusScroll and w.focusScroll.enabled then w.focusScroll:AddEnergy(0.7) end
        if w.waveFront and w.waveFront.enabled then w.waveFront:Splash(0.85) end
    end
end

function ns._onFocusCombatFX(isCrit, school)
    if not widgets or widgets.hidden or not BIT.BarFX then return end
    if BIT.LiquidFX and BIT.LiquidFX.Has(widgets) then
        BIT.LiquidFX.Splash(widgets, isCrit and 0.6 or 0.25, isCrit,
            ns.db and ns.db.plateDotColors ~= "single" and school or nil)
        if widgets.particlesFx and widgets.particlesFx.enabled then
            widgets.particlesFx:IconBurst(BIT.BarFX.SchoolKey(school, false), isCrit and 4 or 1)
        end
        return
    end
    if widgets.focusScroll and widgets.focusScroll.enabled then
        widgets.focusScroll:AddEnergy(isCrit and 0.9 or 0.6)
    end
    if widgets.waveFront and widgets.waveFront.enabled then
        widgets.waveFront:Splash(isCrit and 1.0 or 0.45)
    end
    local key = BIT.BarFX.SchoolKey and BIT.BarFX.SchoolKey(school, false) or nil
    local part = widgets.particlesFx and widgets.particlesFx.enabled and widgets.particlesFx or nil
    if part and key ~= nil and part.styleKey == key then
        if isCrit then
            if key == "bleed" then part:TriggerCrit() else part:Burst(4, 1.15) end
        else
            part:Burst(2, 0.7)
        end
    end
end

local function shown(bar)
    local ok, visible = pcall(bar.IsVisible, bar)
    return not ok or isSecret(visible) or visible ~= false
end

local function dead()
    local ok, isDead = pcall(UnitIsDeadOrGhost, "focus")
    return ok and not isSecret(isDead) and isDead == true
end

-- Highest strata/level anywhere in the focus frame: the bar's own level isn't enough, since Blizzard's focus frame
-- (like the target frame) has art layered far above its health bar, and can re-layer it any time.
local STRATA_RANK = BIT.STRATA_RANK
local MAX_LAYER_FRAMES = 300 -- other addons can hang many frames under a unit frame (Does It Die PR #40)
local SLOW_LAYER_MS = 10

-- Hidden frames are left out (the frame itself always counts): they draw nothing, so they cannot cover the marker,
-- and counting them pulled it out of the focus frame's layer. Edit Mode keeps a hidden selection frame (MEDIUM,
-- level 1000) under every Blizzard unit frame whose own art is LOW, and the marker followed it into the strata of the
-- world map, above the map's art.
local function topLayer(root)
    if BIT.TopLayer then return BIT.TopLayer(root, MAX_LAYER_FRAMES) end
    return "BACKGROUND", 0, 0, false
end

-- The frame that holds `bar`: its topmost ancestor below UIParent.
local function frameRoot(region)
    local current = region
    for _ = 1, 20 do
        local ok, parent = pcall(current.GetParent, current)
        if not ok or isSecret(parent) or type(parent) ~= "table" or parent == UIParent then return current end
        current = parent
    end
    return current
end

-- Keeps the widgets above everything on the frame that holds `bar` (looked at most once a second).
local function updateLayering(w, bar, now)
    if bar ~= layerBar or now - layerCheckedAt >= LAYER_CHECK_INTERVAL then
        layerCheckedAt, layerBar = now, bar
        local root = BIT.Frames and BIT.Frames.Root(bar, "focus") or frameRoot(bar)
        local clock = type(debugprofilestop) == "function" and debugprofilestop or nil
        local started = clock and clock()
        local ok, strata, level, visited, sawSecret = pcall(topLayer, root)
        local ms = started and (clock() - started)
        local capped = ok and type(visited) == "number" and visited > MAX_LAYER_FRAMES
        if ok and not slowLayerLogged and (capped or (ms and ms > SLOW_LAYER_MS)) and ns.trace then
            slowLayerLogged = true
            ns.trace(string.format("SLOW focus layer check (logged once): %s frames, %.1f ms",
                capped and ("over " .. MAX_LAYER_FRAMES .. " (stopped there)") or tostring(visited), ms or -1))
        end
        if ok and strata then
            if BIT.Frames and BIT.Frames.BlizzardFloor then
                strata, level = BIT.Frames.BlizzardFloor(root, strata, level)
            end
            if sawSecret then
                -- Secret strata/levels in Forever cannot be compared (DoesItDie PR #56): add a safe margin above them.
                if (STRATA_RANK[strata] or 0) < STRATA_RANK.HIGH then strata = "HIGH" end
                level = math.min(level + 1000, MAX_LEVEL - 18)
            end
            if strata ~= topStrata or level ~= topLevel then
                topStrata, topLevel = strata, level
                if ns.trace then
                    ns.trace(string.format("LAYER focus frame top is %s/%d%s; focus marker placed above it", strata, level,
                        sawSecret and " (secret layer margin)" or ""))
                end
            end
        end
    end
    if not topStrata then return end
    -- The nameplates' own placement (keepAbove) runs on every draw and only rewrites what it placed when the bar's
    -- level changed; follow it, so this runs again whenever it did. Compare fields directly (no per-tick strings).
    if w.focusBarLevel == w.barLevel and w.focusBarStrata == w.barStrata
        and w.focusTopStrata == topStrata and w.focusTopLevel == topLevel then return end
    w.focusBarLevel, w.focusBarStrata, w.focusTopStrata, w.focusTopLevel = w.barLevel, w.barStrata, topStrata, topLevel
    w.marker:SetFrameStrata(topStrata)
    if w.clip then w.clip:SetFrameStrata(topStrata) end
    if w.cueLayer then w.cueLayer:SetFrameStrata(topStrata) end
    w.iconWindow:SetFrameStrata(topStrata)
    -- Above CastPrediction's focus overlay (topLevel + 1..8): marker (+10), clip (+11),
    -- cueLayer (+14), particlesFx (+15), and kill icon (+16/+17) cleanly separated.
    w.marker:SetFrameLevel(math.min(topLevel + 10, MAX_LEVEL - 8))
    if w.clip then w.clip:SetFrameLevel(math.min(topLevel + 11, MAX_LEVEL - 7)) end
    if w.cueLayer then w.cueLayer:SetFrameLevel(math.min(topLevel + 14, MAX_LEVEL - 4)) end
    w.iconWindow:SetFrameLevel(math.min(topLevel + 16, MAX_LEVEL - 2))
    w.iconBar:SetFrameLevel(math.min(topLevel + 17, MAX_LEVEL - 1))
end

-- The marker can only be moved onto the focus bar out of combat, and a marker that stays on the screen is never drawn on
-- the Forever unit frames. The first DoT on the focus comes in a fight, so the widgets are made and hung on the bar
-- before that, whenever it is safe (as the target frame's marker is at login). Hidden until there is something to show.
local function prepare()
    local frameHost, bar = BIT.Plate.UnitFrame("focus")
    if InCombatLockdown() or type(bar) ~= "table" then return frameHost, bar end
    local hang = ns.db.markerParent ~= "screen" and bar or nil
    if widgets and widgets.healthBar == bar and widgets.hungOn == hang then return frameHost, bar end
    -- the first call only makes the widgets, the second moves the marker onto the bar
    widgets = ns.barMarker.widgetsFor(host, bar, hang)
    if widgets.hungOn ~= hang then widgets = ns.barMarker.widgetsFor(host, bar, hang) end
    widgets.pinned = true
    hide()
    return frameHost, bar
end

local function refresh()
    local db = ns.db
    if not db or not ns.barMarker then return end
    if db.focusMode == "off" then return hide() end
    local okExists, exists = pcall(UnitExists, "focus")
    if not okExists or isSecret(exists) or not exists or dead() then
        -- Prepare focus widgets once out of combat so the first combat DoT on focus can draw without taint.
        if not widgets and not InCombatLockdown() then prepare() end
        return hide()
    end
    local frameHost, bar = prepare()
    if type(bar) ~= "table" or not shown(bar) then return hide() end
    if BIT.Frames and BIT.Frames.CoveredByWorldMap
        and BIT.Frames.CoveredByWorldMap(frameHost or bar, topStrata) then
        return hide()
    end
    lastBar = bar
    local entries, total = ns.dotBreakdownForUnit("focus")
    if total <= 0 then return hide() end
    -- the marker hangs on the focus bar itself (as on the target frame, see Core.lua applyMarkerParent)
    widgets = ns.barMarker.widgetsFor(host, bar, ns.db.markerParent ~= "screen" and bar or nil)
    widgets.pinned = true
    local maxHP = UnitHealthMax("focus")
    if not ns.barMarker.draw(widgets, entries, total, maxHP, UnitHealth("focus"), focusLook, false, "focus") then
        return hide()
    end
    local prevStrata = topStrata
    updateLayering(widgets, bar, GetTime())
    if topStrata ~= prevStrata and BIT.Frames and BIT.Frames.CoveredByWorldMap
        and BIT.Frames.CoveredByWorldMap(frameHost or bar, topStrata) then
        return hide()
    end
    syncFocusBarFX(widgets, bar, entries, total, maxHP)
end

function ns.refreshFocus()
    if not ns.off then pcall(refresh) end
end

if BIT.Style and type(BIT.Style.Subscribe) == "function" then
    BIT.Style.Subscribe("*", function()
        if not ns.off then pcall(refresh) end
    end)
end

local driver = CreateFrame("Frame")
local sinceUpdate = 0
local reportedError = false
driver:SetScript("OnUpdate", function(self, elapsed)
    -- switched off in UsefulPlatesAndTooltips (Core.lua decides at ADDON_LOADED): stop for good
    if ns.off then self:SetScript("OnUpdate", nil) return end
    sinceUpdate = sinceUpdate + elapsed
    if sinceUpdate < UPDATE_INTERVAL then return end
    sinceUpdate = 0
    local ok, err = pcall(refresh)
    if not ok then
        pcall(hide)
        if not reportedError and ns.trace then
            reportedError = true
            ns.trace("ERROR in focus update: " .. tostring(err))
            ns.print("Focus display error (logged): " .. tostring(err))
        end
    end
end)
if ns.addDriver then ns.addDriver(driver) end
if BIT.Perf then BIT.Perf.Watch(driver, "OnUpdate", "DoTInfo.focus") end
