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

local function setFocusNativeAlpha(w, sabLive)
    if w._sabLive == sabLive then return end
    w._sabLive = sabLive
    local a = sabLive and 0 or 1
    if w.fill then w.fill:SetAlpha(a) end
    if w.segments then
        for i = 1, #w.segments do
            w.segments[i].texture:SetAlpha(a)
            w.segments[i].divider:SetAlpha(a)
        end
    end
end

local function hide()
    if widgets then
        if BIT.SmoothBridge then BIT.SmoothBridge.HideOwner(widgets) end
        if BIT.TextOverlay and lastBar then BIT.TextOverlay.Release(lastBar, "dot_focus") end
        setFocusNativeAlpha(widgets, false)
        if widgets.particlesFx then
            if widgets.particlesFx.Stop then widgets.particlesFx:Stop() else widgets.particlesFx:SetEnabled(false) end
        end
        ns.barMarker.hide(widgets)
    end
end

-- Lightweight BarFX + optional Smooth Animated Bars bridge on the focus frame (works on Blizzard, ElvUI, DaylightUI, HydraUI, EllesmereUI, X-Perl).
local function syncFocusBarFX(w, bar, entries, total, maxHealth)
    if not ns.db or not w or not w.marker then return end
    local db = ns.db
    local active = not w.hidden and not w.refused and db.showMarkers ~= false
    local sabLive = false
    if BIT.SmoothBridge then
        local fr, fg, fb = 1, 0.2, 0.2
        if type(ns.colorOf) == "function" then
            fr, fg, fb = ns.colorOf(db.plateFillColor, db.plateFillOpacity)
        end
        local s = w._sabSpec
        if not s then s = {}; w._sabSpec = s end
        if not w._sabColorFn and type(ns.dotColor) == "function" then
            w._sabColorFn = function(e) return ns.dotColor(e, ns.db.plateDotColors) end
        end
        local clipHost = w.clip or w.marker
        s.active = active and total ~= nil and total > 0
        s.parent = clipHost
        s.anchorBar = w.marker
        s.entries = entries
        s.total = total
        s.maxHealth = maxHealth
        s.reverse = w.reverse == true
        s.dotColors = db.plateDotColors
        s.colorFn = w._sabColorFn
        s.fillR, s.fillG, s.fillB = fr, fg, fb
        s.alpha = (db.plateFillOpacity or 80) / 100
        s.maskBar = bar
        s.level = topLevel and math.min(topLevel + 12, MAX_LEVEL - 6) or ((clipHost:GetFrameLevel() or 0) + 1)
        s.strata = topStrata
        sabLive = BIT.SmoothBridge.SyncDoTs(w, s)
    end
    setFocusNativeAlpha(w, sabLive)
    if BIT.TextOverlay and bar then
        if active and total ~= nil and total > 0 then
            BIT.TextOverlay.Hold(bar, "dot_focus", topStrata, topLevel and math.min(topLevel + 15, MAX_LEVEL - 3) or ((w.clip and w.clip:GetFrameLevel() or 0) + 4))
        else
            BIT.TextOverlay.Release(bar, "dot_focus")
        end
    end
    if not BIT.BarFX then return end
    local wantPart = active and db.particlesFx == true
    if not wantPart then
        if w.particlesFx then w.particlesFx:SetEnabled(false) end
        return
    end
    local span = w.marker:GetStatusBarTexture()
    if not span then return end
    local vert, rev = BIT.BarFX.BarAxis(w.marker)
    local dir = BIT.BarFX.Direction(vert, rev)
    local lead = entries and entries[1] or nil
    if entries then
        for i = 1, #entries do
            if entries[i].school == 1 then lead = entries[i] break end
        end
    end
    local styleKey = BIT.BarFX.SchoolKey(lead and lead.school or nil, false)
    local pr, pg, pb = 1, 0.2, 0.2
    if db.plateDotColors ~= "single" and lead and type(ns.dotColor) == "function" then
        local lc = ns.dotColor(lead, db.plateDotColors)
        pr, pg, pb = lc[1], lc[2], lc[3]
    elseif type(ns.colorOf) == "function" then
        pr, pg, pb = ns.colorOf(db.plateFillColor, db.plateFillOpacity)
    end
    if not w.particlesFx then
        -- Sits at w.marker (+10) + 5 = +15, strictly above cueLayer (+14) and below iconWindow (+16).
        w.particlesFx = BIT.BarFX.AttachParticles(w.marker, { barHost = bar, visibilityHost = bar, anchorTex = span, direction = dir, poolSize = 10, levelOffset = 5 })
    end
    w.particlesFx:SetHost(w.marker, nil, bar, bar)
    w.particlesFx:SetAnchor(span, dir)
    w.particlesFx:SetStyle(styleKey, pr, pg, pb, 1)
    w.particlesFx:SetEnabled(true)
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
    -- Smooth Animated Bars (+12/+13), cueLayer (+14), particlesFx (+15), and kill icon (+16/+17) cleanly separated.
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

if BIT.SmoothBridge then
    BIT.SmoothBridge.RegisterRefresh(function()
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
