-- UsefulPlatesAndTooltips module DoTInfo: declarative settings (/upt dot) and live preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
-- Based on DoesItDie options by Joe Greive (MIT).

local _, BIT = ...
local ns = BIT.Module("DoTInfo")
local Reg = BIT.SettingsRegistry

local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
local PREVIEW_WIDTH = 290
local PREVIEW_LAYOUT = BIT.Looks.PREVIEW_LAYOUT
local SIMULATION_STEP = 0.5

local PRESETS = {
    { id = "minimal", label = "Minimal", values = {
        showSkull = true, skullIcon = "skull", skullSize = 48, skullPulse = false,
        showMarkers = true, fillTexture = "flat", fillColor = "red", fillOpacity = 45, dotColors = "each",
        segmentDividers = false, outlineStyle = "none", pulseOutline = false,
        smoothMotion = true, flashOnApply = false,
        showSpark = false, showGlow = false, showShine = false, scrollStripes = false,
        particlesFx = false, showLabel = false,
    } },
    { id = "classic", label = "Classic", values = {
        showSkull = true, skullIcon = "skull2d", skullSize = 72, skullPulse = true,
        showMarkers = true, fillTexture = "stripes", fillColor = "red", fillOpacity = 100, dotColors = "each",
        segmentDividers = true, outlineStyle = "dashed", dashLength = 4, outlineThickness = 1, outlineColor = "red",
        outlineOpacity = 85, smoothMotion = true, flashOnApply = true, pulseOutline = true,
        showSpark = true, showGlow = true, glowSize = 7, showShine = true, shineInterval = 3, scrollStripes = true,
        particlesFx = false, showLabel = false,
    } },
    { id = "juicy", label = "Juicy", values = {
        showSkull = true, skullIcon = "skull2d", skullSize = 72, skullPulse = true,
        showMarkers = true, fillTexture = "fx_nebula", fillColor = "red", fillOpacity = 100, dotColors = "each",
        plateFillTexture = "fx_nebula", plateOutlineStyle = "none",
        segmentDividers = true, outlineStyle = "none", dashLength = 4, outlineThickness = 1, outlineColor = "red",
        outlineOpacity = 85, smoothMotion = true, flashOnApply = true, pulseOutline = false,
        showSpark = true, showGlow = true, glowSize = 7, showShine = true, shineInterval = 3, scrollStripes = false,
        particlesFx = true, showLabel = false,
    } },
    { id = "glass", label = "Glass", values = {
        showSkull = true, skullIcon = "boss", skullSize = 44, skullPulse = false,
        showMarkers = true, fillTexture = "gloss", fillColor = "sky", fillOpacity = 85, dotColors = "single",
        outlineStyle = "solid", outlineThickness = 1, outlineColor = "ice", outlineOpacity = 90,
        smoothMotion = true, flashOnApply = false, pulseOutline = false,
        showSpark = false, showGlow = true, glowSize = 4, showShine = true, shineInterval = 4, scrollStripes = false,
        particlesFx = false, showLabel = false,
    } },
    { id = "neon", label = "Neon", values = {
        showSkull = true, skullIcon = "skull", skullSize = 56, skullPulse = true,
        showMarkers = true, fillTexture = "scanlines", fillColor = "magenta", fillOpacity = 90, dotColors = "single",
        outlineStyle = "dashed", dashLength = 4, outlineThickness = 2, outlineColor = "cyan", outlineOpacity = 100,
        smoothMotion = true, flashOnApply = true, pulseOutline = true,
        showSpark = true, showGlow = true, glowSize = 10, showShine = false, scrollStripes = false,
        particlesFx = false, showLabel = false,
    } },
    { id = "blood", label = "Blood", values = {
        showSkull = true, skullIcon = "skull", skullSize = 56, skullPulse = true,
        showMarkers = true, fillTexture = "cylinder", fillColor = "crimson", fillOpacity = 95, dotColors = "single",
        outlineStyle = "solid", outlineThickness = 1, outlineColor = "maroon", outlineOpacity = 100,
        smoothMotion = true, flashOnApply = true, pulseOutline = false,
        showSpark = true, showGlow = false, showShine = false, scrollStripes = false,
        particlesFx = false, showLabel = false,
    } },
    { id = "frost", label = "Frost", values = {
        showSkull = true, skullIcon = "cross", skullSize = 44, skullPulse = false,
        showMarkers = true, fillTexture = "noise", fillColor = "ice", fillOpacity = 75, dotColors = "single",
        outlineStyle = "solid", outlineThickness = 1, outlineColor = "sky", outlineOpacity = 100,
        smoothMotion = true, flashOnApply = false, pulseOutline = false,
        showSpark = false, showGlow = true, glowSize = 5, showShine = true, shineInterval = 5, scrollStripes = false,
        particlesFx = false, showLabel = false,
    } },
    { id = "toxic", label = "Toxic", values = {
        showSkull = true, skullIcon = "check", skullSize = 48, skullPulse = true,
        showMarkers = true, fillTexture = "waves", fillColor = "lime", fillOpacity = 80, dotColors = "single",
        outlineStyle = "dashed", dashLength = 4, outlineThickness = 1, outlineColor = "forest", outlineOpacity = 100,
        smoothMotion = true, flashOnApply = true, pulseOutline = true,
        showSpark = false, showGlow = true, glowSize = 6, showShine = false, scrollStripes = false,
        particlesFx = false, showLabel = false,
    } },
    { id = "carbon", label = "Carbon", values = {
        showSkull = true, skullIcon = "boss", skullSize = 48, skullPulse = false,
        showMarkers = true, fillTexture = "carbon", fillColor = "charcoal", fillOpacity = 95, dotColors = "single",
        outlineStyle = "solid", outlineThickness = 1, outlineColor = "gold", outlineOpacity = 100,
        smoothMotion = true, flashOnApply = false, pulseOutline = false,
        showSpark = false, showGlow = false, showShine = true, shineInterval = 6, scrollStripes = false,
        particlesFx = false, showLabel = false,
    } },
    { id = "ember", label = "Ember", values = {
        showSkull = true, skullIcon = "skull", skullSize = 52, skullPulse = true,
        showMarkers = true, fillTexture = "bevel", fillColor = "amber", fillOpacity = 90, dotColors = "single",
        outlineStyle = "solid", outlineThickness = 2, outlineColor = "orange", outlineOpacity = 100,
        smoothMotion = true, flashOnApply = true, pulseOutline = true,
        showSpark = true, showGlow = true, glowSize = 7, showShine = false, scrollStripes = false,
        particlesFx = false, showLabel = false,
    } },
    { id = "debug", label = "Debug", values = {
        showSkull = true, skullIcon = "cross", skullPulse = false,
        showMarkers = true, fillTexture = "flat", fillOpacity = 60, dotColors = "each", segmentDividers = true,
        outlineStyle = "solid", outlineThickness = 1, outlineColor = "white", outlineOpacity = 100,
        smoothMotion = false, flashOnApply = true, pulseOutline = false,
        showSpark = false, showGlow = false, showShine = false, scrollStripes = false,
        particlesFx = false,
        showLabel = true, labelPosition = "left", labelSize = 10, labelColor = "white",
    } },
}

local previewPane
local previewSliders = {}
local simulation, savedSimulation
local stopSimulation -- forward declaration (fixes Lua 5.1 global fallback during combat stop)

local preview = {
    health = 60,
    dots = {
        { name = "Corruption", school = 32, damage = 27, tick = 4, refreshDue = true },
        { name = "Immolate", school = 4, damage = 18, tick = 5 },
    },
}

local function db() return ns.db or ns.DEFAULTS or {} end

local function previewTotal()
    local total = 0
    for _, dot in ipairs(preview.dots) do total = total + dot.damage end
    return total
end

local function setPreviewDamage(total)
    preview.dots[1].damage = total * 0.6
    preview.dots[2].damage = total * 0.4
end

local function refreshPreviewSliders()
    for i = 1, #previewSliders do
        if previewSliders[i].Refresh then previewSliders[i]:Refresh() end
    end
end

local function inCombat()
    local locked = InCombatLockdown and InCombatLockdown()
    local cOk, combat = pcall(UnitAffectingCombat, "player")
    return locked or (cOk and not (BIT.IsSecret and BIT.IsSecret(combat)) and combat == true)
end

local VERDICT_STYLES = {
    none = { icon = "Interface\\Common\\Indicator-Gray",
        bg = { 0.11, 0.11, 0.12 }, edge = { 0.32, 0.32, 0.34 }, text = { 0.72, 0.72, 0.72 } },
    survives = { icon = "Interface\\Common\\Indicator-Yellow",
        bg = { 0.19, 0.14, 0.04 }, edge = { 0.85, 0.62, 0.12 }, text = { 1, 0.82, 0.35 } },
    lethal = { icon = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
        bg = { 0.05, 0.19, 0.07 }, edge = { 0.30, 0.85, 0.35 }, text = { 0.55, 1, 0.55 } },
    dead = { icon = "Interface\\RaidFrame\\ReadyCheck-Ready",
        bg = { 0.10, 0.13, 0.10 }, edge = { 0.35, 0.50, 0.35 }, text = { 0.70, 0.85, 0.70 } },
}
local PREVIEW_MAX_HEALTH = 142

local function chosenKillIcon()
    local entry = ns.findById and ns.lists and ns.findById(ns.lists.icons, db().skullIcon)
    return entry and entry.path or VERDICT_STYLES.lethal.icon
end

local function setVerdict(kind, text, detail)
    if not previewPane then return end
    local style = VERDICT_STYLES[kind]
    local badge = previewPane.statusBadge
    badge:SetBackdropColor(style.bg[1], style.bg[2], style.bg[3], 0.95)
    badge:SetBackdropBorderColor(style.edge[1], style.edge[2], style.edge[3], 0.9)
    badge.accent:SetColorTexture(style.edge[1], style.edge[2], style.edge[3], 1)
    badge.icon:SetTexture((kind == "lethal" and chosenKillIcon())
        or (kind == "dead" and BIT.Art and BIT.Art.Texture and BIT.Art.Texture("rangeIn"))
        or style.icon)
    previewPane.status:SetText(text)
    previewPane.status:SetTextColor(style.text[1], style.text[2], style.text[3])
    local hasDetail = type(detail) == "string" and detail ~= ""
    previewPane.status:ClearAllPoints()
    if hasDetail then
        previewPane.status:SetPoint("TOPLEFT", badge, "TOPLEFT", 38, -4)
        previewPane.status:SetPoint("RIGHT", badge, "RIGHT", -10, 0)
        previewPane.statusDetail:SetText(detail)
        previewPane.statusDetail:Show()
    else
        previewPane.status:SetPoint("LEFT", badge.icon, "RIGHT", 8, 0)
        previewPane.status:SetPoint("RIGHT", badge, "RIGHT", -10, 0)
        previewPane.statusDetail:SetText("")
        previewPane.statusDetail:Hide()
    end
end

local function updatePreview()
    if previewPane then
        previewPane.healthBar:SetValue(preview.health)
        previewPane.plateHealthBar:SetValue(preview.health)
        local total, health = previewTotal(), preview.health
        local function pct(v) return math.floor(v + 0.5) .. "%" end
        previewPane.healthPercent:SetText(pct(health))
        previewPane.healthValue:SetText(tostring(math.floor(PREVIEW_MAX_HEALTH * health / 100 + 0.5)))
        if health <= 0 then
            setVerdict("dead", BIT.L("Target died"), "")
        elseif total <= 0 then
            setVerdict("none", BIT.L("No DoTs on the target"), "")
        elseif total * (tonumber(db().killMargin) or 100) / 100 >= health then
            setVerdict("lethal", BIT.L("DoTs kill it"), string.format(BIT.L("%s vs %s"), pct(total), pct(health)))
        else
            setVerdict("survives", string.format(BIT.L("Survives by %s"), pct(health - total)),
                string.format(BIT.L("%s vs %s"), pct(total), pct(health)))
        end
    end
    if ns.refresh then ns.refresh() end
end

local function syncDisplayHost()
    if not previewPane or not previewPane:IsVisible() then return end
    local paused = inCombat() and true or false
    previewPane.combatNote:SetShown(paused)
    previewPane.mock:SetAlpha(paused and 0.3 or 1)
    previewPane.mockPlate:SetAlpha(paused and 0.3 or 1)
    previewPane.simulateButton:SetEnabled(not paused)
    previewPane.flashButton:SetEnabled(not paused)
    if paused ~= previewPane.previewPaused then
        previewPane.previewPaused = paused
        if paused and simulation then stopSimulation() end
        ns.setDisplayHost((not paused) and previewPane.host or nil)
        ns.setPlatePreview((not paused) and previewPane.plateHost or nil, preview)
    end
end

stopSimulation = function()
    if simulation then
        simulation:Cancel()
        simulation = nil
        if savedSimulation then
            preview.health = savedSimulation.health
            for i = 1, #preview.dots do
                preview.dots[i].damage = savedSimulation.dots[i] or 0
            end
            savedSimulation = nil
            updatePreview()
            refreshPreviewSliders()
        end
    end
    if previewPane and previewPane.simulateButton then
        previewPane.simulateButton:SetText(BIT.L("Simulate"))
    end
end

local function startSimulation()
    stopSimulation()
    local savedDots = {}
    for i = 1, #preview.dots do savedDots[i] = preview.dots[i].damage end
    savedSimulation = { health = preview.health, dots = savedDots }
    preview.health = 80
    setPreviewDamage(0)
    local step, deadHold = 0, 0
    simulation = C_Timer.NewTicker(SIMULATION_STEP, function()
        if deadHold > 0 then
            deadHold = deadHold - 1
            if deadHold <= 0 then stopSimulation() end
            return
        end
        step = step + 1
        local doFlash, dealt, lead = false, 0, nil
        if step == 1 then
            preview.dots[1].damage = 32
            doFlash = true
        elseif step == 5 then
            preview.dots[2].damage = 50
            doFlash = true
        else
            for _, dot in ipairs(preview.dots) do
                local tick = math.min(dot.damage, dot.tick)
                dot.damage = dot.damage - tick
                dealt = dealt + tick
                if dot.damage > 0 and (not lead or dot.school == 1) then lead = dot end
            end
            preview.health = math.max(0, preview.health - dealt)
        end
        updatePreview()
        refreshPreviewSliders()
        if doFlash then
            ns.playFlash()
        elseif dealt > 0 and ns._onTargetCombatFX then
            lead = lead or preview.dots[1]
            ns._onTargetCombatFX(step % 4 == 0, lead and lead.school)
        end
        if preview.health <= 0 or (step > 5 and previewTotal() <= 0) then deadHold = 2 end
    end)
    if previewPane and previewPane.simulateButton then
        previewPane.simulateButton:SetText(BIT.L("Stop"))
    end
    updatePreview()
    refreshPreviewSliders()
end

local function copyMarkerStyleToPlates()
    local s = db()
    s.plateFillTexture, s.plateFillColor, s.plateFillOpacity = s.fillTexture, s.fillColor, s.fillOpacity
    s.plateDotColors, s.plateIcon = s.dotColors, s.skullIcon
    s.plateOutlineStyle, s.plateDashLength = s.outlineStyle, s.dashLength
    s.plateOutlineThickness = math.min(s.outlineThickness or 1, 3)
    s.plateOutlineColor, s.plateOutlineOpacity = s.outlineColor, s.outlineOpacity
    s.plateMarkerHeight, s.plateMarkerAnchor = s.markerHeight, s.markerAnchor
    updatePreview()
end

local function applyPreset(preset)
    local canonical = BIT.Presets and type(BIT.Presets.ModuleValues) == "function"
        and BIT.Presets.ModuleValues(preset.id, "DoTInfo") or nil
    local source = canonical or preset.values
    local mapIcon = BIT.Art and type(BIT.Art.MapKillIcon) == "function" and BIT.Art.MapKillIcon or nil
    local style = mapIcon and BIT.Art.Get() or nil
    for k, v in pairs(source) do
        if mapIcon and (k == "skullIcon" or k == "plateIcon") then v = mapIcon(v, style) end
        db()[k] = v
    end
    if not canonical then copyMarkerStyleToPlates() end
    updatePreview()
    if ns.refreshPlates then pcall(ns.refreshPlates) end
    if ns.refreshFocus then pcall(ns.refreshFocus) end
    ns.print(string.format(BIT.L("%s preset applied to the target frame and nameplates."), BIT.L(preset.label)))
end

---------------------------------------------------------------------------------------------
-- Live Preview Pane (mounted in Settings Dock)
---------------------------------------------------------------------------------------------

local function buildPreview(pane)
    local SIDE = 12
    local CARD_WIDTH = PREVIEW_WIDTH - 2 * SIDE
    local RULE = BIT.UI.COLOR.divider
    previewPane = pane
    previewSliders = {}

    BIT.UI.PreviewHeader(pane, "Live preview", SIDE)

    local scene = BIT.UI.Preview.Scene(pane, CARD_WIDTH, 190)
    scene:SetPoint("TOP", pane, "TOP", 0, -10)

    local targetMock = BIT.UI.Preview.TargetFrame(scene, {
        name = "Murloc Raider", level = "12", health = preview.health, layerFrame = pane,
    })
    targetMock.frame:SetPoint("TOP", scene, "TOP", 0, -4)
    pane.healthPercent = targetMock.healthPercent
    pane.healthValue = targetMock.healthValue
    pane.healthBar = targetMock.healthBar
    pane.host = targetMock.host
    pane.mock = targetMock.frame

    local plateMock = BIT.UI.Preview.Nameplate(scene, {
        width = 190, name = "Murloc Raider", level = "12", health = preview.health,
    })
    plateMock.frame:SetPoint("BOTTOM", scene, "BOTTOM", 0, 22)
    pane.mockPlate = plateMock.frame
    pane.plateHealthBar = plateMock.bar
    pane.plateHost = { plate = plateMock.frame, healthBar = plateMock.bar }

    local noteLayer = CreateFrame("Frame", nil, scene)
    noteLayer:SetAllPoints(scene)
    noteLayer:SetFrameLevel(targetMock.frame:GetFrameLevel() + 10)
    pane.combatNote = noteLayer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pane.combatNote:SetPoint("CENTER", scene, "CENTER")
    pane.combatNote:SetWidth(CARD_WIDTH - 24)
    pane.combatNote:SetText(BIT.L("In combat: the marker and kill icon are showing on your target. The preview resumes after combat."))
    pane.combatNote:Hide()

    local badge = CreateFrame("Frame", nil, pane, BackdropTemplateMixin and "BackdropTemplate" or nil)
    badge:SetSize(CARD_WIDTH, 36)
    badge:SetPoint("TOP", scene, "BOTTOM", 0, -8)
    if type(badge.SetBackdrop) == "function" then
        badge:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    end
    badge.accent = badge:CreateTexture(nil, "ARTWORK")
    badge.accent:SetPoint("TOPLEFT", 1, -1)
    badge.accent:SetPoint("BOTTOMLEFT", 1, 1)
    badge.accent:SetWidth(3)
    badge.icon = badge:CreateTexture(nil, "ARTWORK")
    badge.icon:SetSize(18, 18)
    badge.icon:SetPoint("LEFT", badge, "LEFT", 12, 0)
    pane.statusDetail = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pane.statusDetail:SetPoint("BOTTOMLEFT", badge, "BOTTOMLEFT", 38, 4)
    pane.statusDetail:SetPoint("RIGHT", badge, "RIGHT", -10, 0)
    pane.statusDetail:SetJustifyH("LEFT")
    pane.statusDetail:SetWordWrap(false)
    pane.statusDetail:SetTextColor(0.75, 0.75, 0.75)
    pane.status = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pane.status:SetPoint("TOPLEFT", badge, "TOPLEFT", 38, -4)
    pane.status:SetPoint("RIGHT", badge, "RIGHT", -10, 0)
    pane.status:SetJustifyH("LEFT")
    pane.status:SetWordWrap(false)
    pane.statusBadge = badge

    local tryIt = BIT.Looks.TryItHeader(pane, badge, 0, -14)
    local health = BIT.Looks.Rows.Slider(pane, "Target health", 0, 100, 1,
        function() return preview.health end,
        function(v) stopSimulation(); preview.health = v; updatePreview() end,
        { layout = PREVIEW_LAYOUT, suffix = "%", register = function(r) previewSliders[#previewSliders + 1] = r end })
    health:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -6)
    local damage = BIT.Looks.Rows.Slider(pane, "DoT damage", 0, 100, 1,
        function() return math.floor(previewTotal() + 0.5) end,
        function(v) stopSimulation(); setPreviewDamage(v); updatePreview() end,
        { layout = PREVIEW_LAYOUT, suffix = "%",
          tooltip = "Remaining damage of two sample DoTs, in % of the target's max health.",
          register = function(r) previewSliders[#previewSliders + 1] = r end })
    damage:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, 0)

    local simBlock = CreateFrame("Frame", nil, pane)
    simBlock:SetPoint("TOPLEFT", damage, "BOTTOMLEFT", 6, -10)
    simBlock:SetPoint("RIGHT", pane, "RIGHT", -SIDE, 0)
    simBlock:SetHeight(40)
    local simHead = simBlock:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    simHead:SetPoint("TOPLEFT", simBlock, "TOPLEFT", 0, 0)
    simHead:SetText(BIT.L("SIMULATE"))
    local hc = BIT.UI.COLOR.heading
    simHead:SetTextColor(hc[1], hc[2], hc[3])
    local simRule = simBlock:CreateTexture(nil, "ARTWORK")
    simRule:SetColorTexture(RULE[1], RULE[2], RULE[3], RULE[4])
    simRule:SetHeight(1)
    simRule:SetPoint("TOPLEFT", simHead, "TOPRIGHT", 8, -5)
    simRule:SetPoint("TOPRIGHT", simBlock, "TOPRIGHT", 0, -5)
    pane.flashButton = BIT.UI.FitButton(simBlock, BIT.L("Flash"), 64, function() ns.playFlash() end)
    pane.flashButton:SetHeight(22)
    pane.flashButton:SetPoint("BOTTOMRIGHT", simBlock, "BOTTOMRIGHT", 0, 0)
    pane.simulateButton = BIT.UI.FitButton(simBlock, BIT.L("Simulate"), 96, function()
        if simulation then stopSimulation() else startSimulation() end
    end)
    pane.simulateButton:SetHeight(22)
    pane.simulateButton:SetPoint("RIGHT", pane.flashButton, "LEFT", -6, 0)

    BIT.UI.PreviewHint(pane, "While this window is open, the marker and kill icon are drawn here instead of on your target.", SIDE)

    pane:RegisterEvent("PLAYER_REGEN_DISABLED")
    pane:RegisterEvent("PLAYER_REGEN_ENABLED")
    pane:SetScript("OnEvent", function() syncDisplayHost() end)

    return {
        refresh = function()
            updatePreview()
            refreshPreviewSliders()
        end,
        onShow = function()
            ns.setPreviewState(preview)
            pane.previewPaused = nil
            syncDisplayHost()
            refreshPreviewSliders()
            updatePreview()
            if ns.refreshPlates then pcall(ns.refreshPlates) end
            if ns.refreshFocus then pcall(ns.refreshFocus) end
        end,
        onHide = function()
            stopSimulation()
            ns.setPreviewState(nil)
            ns.setDisplayHost(nil)
            ns.setPlatePreview(nil)
        end,
        stop = stopSimulation,
    }
end

---------------------------------------------------------------------------------------------
-- OFF-state preview + Hub registration + Standalone fallback
---------------------------------------------------------------------------------------------

local function buildDoTPreview(parent)
    local scene = CreateFrame("Frame", nil, parent)
    scene:SetSize(560, 120)
    scene.title = scene:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    scene.title:SetPoint("TOPLEFT", 12, -4)
    scene.title:SetText(BIT.L("DoTInfo sample (not your bars)"))
    scene.bar = CreateFrame("StatusBar", nil, scene)
    scene.bar:SetSize(180, 20)
    scene.bar:SetPoint("TOPLEFT", 12, -30)
    scene.bar:SetStatusBarTexture(WHITE)
    scene.bar:SetStatusBarColor(0.65, 0.2, 0.85)
    scene.bar:SetMinMaxValues(0, 100)
    scene.bar:SetValue(60)
    local back = scene.bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.12, 0.04, 0.16, 1)
    scene.label = scene:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    scene.label:SetPoint("TOPLEFT", 12, -56)
    scene.label:SetText(BIT.L("450 over 3 ticks"))
    scene.label:SetHeight(14)
    return scene
end

local function renderDoTPreview(scene, style)
    BIT.Style.ApplyText(scene.title, style, "text")
    BIT.Style.ApplyText(scene.label, style, "text")
    local fontSize = style.fontSize or 12
    local barH = math.max(20, fontSize + 6)
    local barDepth = 4 + fontSize + 8
    local labDepth = barDepth + barH + 4
    scene.bar:ClearAllPoints()
    scene.bar:SetPoint("TOPLEFT", 12, -barDepth)
    scene.bar:SetSize(180, barH)
    scene.label:ClearAllPoints()
    scene.label:SetPoint("TOPLEFT", 12, -labDepth)
    scene:SetSize(560, labDepth + fontSize + 16)
end

function ns.openOptions()
    if not ns.db then return end
    if BIT.OpenSettings then BIT.OpenSettings("DoTInfo") end
end

function ns.registerOptions()
    if type(BIT.UI.RegisterSettingsLauncher) == "function" then
        BIT.UI.RegisterSettingsLauncher("DoTInfo",
            BIT.L("Open the options window with a live preview. You can also type /dotinfo."), ns.openOptions)
    end
end

if BIT.RegisterTab then
    BIT.RegisterTab("DoTInfo", {
        title = "DoTInfo",
        summary = "Marks on the target's health bar the damage your DoTs still have to deal, with a kill icon when they will finish it.",
        buildPreview = buildDoTPreview,
        previewRender = renderDoTPreview,
        capabilities = { roles = { "text" }, shapes = false, geometry = false, border = false, font = true, scale = false, opacity = true },
    })
    BIT.tabWords.dot, BIT.tabWords.did = "DoTInfo", "DoTInfo"
end

if BIT.Art and type(BIT.Art.Subscribe) == "function" then
    BIT.Art.Subscribe(function() if previewPane then updatePreview() end end)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
    BIT.Presets.Subscribe(function() if previewPane then updatePreview() end end)
end

---------------------------------------------------------------------------------------------
-- Declarative Page & 87 Forever / 78 Retail Options (100% parity)
---------------------------------------------------------------------------------------------

if Reg then
    local PID = "healthbars.dots"
    local function getK(k) return function() return db()[k] end end
    local function setK(k) return function(v) db()[k] = v; updatePreview() end end
    local function listFills()
        local l = ns.lists and ns.lists.fills or BIT.Looks.Textures()
        if l then l.kind = "texture" end
        return l
    end
    local function listPlateFills()
        local src = listFills() or {}
        local out = { kind = "texture" }
        for i = 1, #src do
            local e = src[i]
            if not e.gradient then out[#out + 1] = e end
        end
        return out
    end
    local function listOf(field) return function() return ns.lists and ns.lists[field] or {} end end

    -- Predicates (inverted for `disabled = ...`)
    local function markersOff() return not db().showMarkers end
    local function targetOff() return not (db().showMarkers and db().targetMarkers ~= false) end
    local function anyBarOff()
        local s = db()
        return not (s.showMarkers and (s.targetMarkers ~= false or s.focusMode ~= "off" or s.nameplateMode ~= "off"))
    end
    local function outlineOff() return targetOff() or db().outlineStyle == "none" end
    local function killOff() return not db().showSkull end
    local function execOff() return not db().execShow end
    local function execPlatesOff() return not (db().execShow and db().execPlates and db().nameplateMode ~= "off") end
    local function platesOff()
        local s = db()
        return not (s.showMarkers and (s.nameplateMode ~= "off" or s.focusMode ~= "off"))
    end
    local function plateIconOff()
        local s = db()
        return not (s.showMarkers and (s.nameplateMode == "markerIcon" or s.focusMode == "markerIcon"))
    end
    local function plateOutlineOff() return platesOff() or db().plateOutlineStyle == "none" end

    local RESET_KEYS = {
        "showSkull", "skullIcon", "skullSize", "swingKill", "killMargin", "skullPosition", "skullPulse", "skullOffsetX", "skullOffsetY",
        "execShow", "execPlates", "execSize", "execOffsetX", "execOffsetY", "execPlateSize", "execPlatePosition", "execPlateOffsetX", "execPlateOffsetY",
        "showMarkers", "targetMarkers", "focusMode", "nameplateMode", "dotColors", "fillTexture", "fillColor", "fillOpacity",
        "fillDirection", "markerHeight", "markerAnchor", "segmentDividers", "hideOverkill",
        "outlineStyle", "dashLength", "outlineThickness", "outlineColor", "outlineOpacity", "partyDots", "partyDotColor",
        "smoothMotion", "flashOnApply", "showSpark", "pulseOutline", "showGlow", "glowSize", "showShine", "shineInterval",
        "scrollStripes", "particlesFx", "wavyFront", "showLabel", "labelPosition", "labelSize", "labelColor",
        "plateIcon", "nameplateIconSize", "nameplateIconPosition", "plateIconOffsetX", "plateIconOffsetY",
        "plateDotColors", "plateFillTexture", "plateFillDirection", "plateFillColor", "plateFillOpacity",
        "plateMarkerHeight", "plateMarkerAnchor", "plateOutlineStyle", "plateDashLength", "plateOutlineThickness",
        "plateOutlineColor", "plateOutlineOpacity",
        "waitFirstTick", "refreshCue", "procDots", "deathMark", "targetOverMouseover", "estimateDuringCast",
        "countCrits", "nativeSpreadRetail", "nativeAllDotsRetail", "debug",
        "nativeDots", "nativeStacks", "nativeAllDots", "nativeGateReplace", "nativeGate", "nativeShowAll",
    }

    Reg.RegisterPage({
        id = PID,
        groupId = "healthbars",
        title = "DoTs, Bleeds & Kill Icons",
        subtitle = "Marks on the target's health bar the damage your DoTs still have to deal, with a kill icon when they will finish it.",
        order = 1,
        moduleName = "DoTInfo",
        legacyTabName = "DoTInfo",
        tabWords = { "dot", "did", "dotinfo", "dots" },
        previewBuilder = buildPreview,
        presets = {
            list = PRESETS,
            tooltip = "Applies a visual preset to both target frame and nameplate DoT markers; accuracy settings stay untouched.",
            apply = applyPreset,
        },
        testAction = {
            label = "Flash",
            tooltip = "Play the DoT apply flash on the live preview.",
            combatSafe = false,
            run = function() if ns.playFlash then ns.playFlash() end end,
        },
        resetLabel = "Reset section",
        onReset = function()
            local defs = ns.DEFAULTS or {}
            local mapIcon = BIT.Art and type(BIT.Art.MapKillIcon) == "function" and BIT.Art.MapKillIcon or nil
            local style = mapIcon and BIT.Art.Get() or nil
            for _, k in ipairs(RESET_KEYS) do
                if defs[k] ~= nil then
                    local val = defs[k]
                    if mapIcon and (k == "skullIcon" or k == "plateIcon") then val = mapIcon(val, style) end
                    db()[k] = val
                end
            end
            updatePreview()
            if ns.refreshPlates then pcall(ns.refreshPlates) end
            if ns.refreshFocus then pcall(ns.refreshFocus) end
        end,
    })

    -- Section 1: Where to Show (grid2 + dropdowns)
    Reg.RegisterSection({
        id = "where", pageId = PID, title = "Where to Show", order = 1, layout = "grid2",
        keywords = { "dot", "marker", "target", "focus", "nameplate", "party", "overkill", "where" },
    })
    Reg.RegisterOptions({
        { id = "dotinfo.showMarkers", pageId = PID, sectionId = "where", type = "checkbox", label = "Show damage marker",
          tooltip = "Marks the damage your DoTs still have to deal on the target's health bar. If the health ends inside it, the target dies.",
          keywords = { "dot", "marker", "enable", "damage" }, get = getK("showMarkers"), set = setK("showMarkers") },
        { id = "dotinfo.targetMarkers", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on target frame",
          disabled = markersOff,
          tooltip = "Keep this on to show the marker on your screen's target health bar. Plater changes nameplates, not that frame; if you use a separate unit frame addon, set its bar on the Frames page. Turn off to keep the marker on nameplates and the focus frame only. On Retail this also hides the rogue's aura icons above the target bar. The kill icon has its own switch in the Kill icon tab.",
          keywords = { "target", "frame", "rogue", "icons" }, get = getK("targetMarkers"), set = setK("targetMarkers") },
        { id = "dotinfo.hideOverkill", pageId = PID, sectionId = "where", type = "checkbox", label = "Hide overkill damage",
          disabled = markersOff,
          tooltip = "Clips the DoT overlay at the enemy's current health on the target frame, focus frame and nameplates, so lethal DoTs don't extend past remaining health. The kill icon and damage numbers still use the full estimate.",
          keywords = { "overkill", "clip", "health" }, get = getK("hideOverkill"), set = setK("hideOverkill") },
        { id = "dotinfo.partyDots", pageId = PID, sectionId = "where", type = "checkbox", label = "Share DoTs with party",
          tooltip = "Shares your DoT estimates in open-world parties and raids with group members who also enable this option (compatible with DoesItDie), so the marker and kill icon include everyone's DoTs.",
          keywords = { "party", "share", "sync", "group", "raid" }, get = getK("partyDots"), set = setK("partyDots") },
        { id = "dotinfo.focusMode", pageId = PID, sectionId = "where", type = "dropdown", label = "Show on focus frame",
          disabled = markersOff, options = listOf("nameplateModes"),
          tooltip = "Draws the same marker (and optionally the kill icon) on your focus frame's health bar for your DoTs on the focused enemy, in the nameplate look (Nameplates tab).",
          keywords = { "focus", "frame", "dot" }, get = getK("focusMode"), set = setK("focusMode") },
        { id = "dotinfo.nameplateMode", pageId = PID, sectionId = "where", type = "dropdown", label = "Show on nameplates",
          disabled = markersOff, options = listOf("nameplateModes"),
          tooltip = "Draws a marker (and optionally the kill icon) on every enemy nameplate with your DoTs on it, in its own look on the Nameplates tab.",
          keywords = { "nameplates", "plates", "dot", "skull" }, get = getK("nameplateMode"), set = setK("nameplateMode") },
        { id = "dotinfo.partyDotColor", pageId = PID, sectionId = "where", type = "color", indent = 1, label = "Party DoT color",
          disabled = function() return not db().partyDots end,
          tooltip = "Segment color used for party members' shared DoTs.",
          keywords = { "party", "color", "shared" }, get = getK("partyDotColor"), set = setK("partyDotColor") },
    })

    -- Section 2: Kill Icon
    Reg.RegisterSection({
        id = "kill_icon", pageId = PID, title = "Kill Icon", order = 2,
        keywords = { "kill", "skull", "lethal", "weapon", "swing", "margin", "pulse", "position", "offset" },
    })
    Reg.RegisterOptions({
        { id = "dotinfo.showSkull", pageId = PID, sectionId = "kill_icon", type = "checkbox", label = "Show kill icon",
          tooltip = "Shows an icon at the chosen position when your DoTs on the target will kill it.",
          keywords = { "kill", "skull", "lethal" }, get = getK("showSkull"), set = setK("showSkull") },
        { id = "dotinfo.skullIcon", pageId = PID, sectionId = "kill_icon", type = "dropdown", indent = 1, label = "Kill icon",
          disabled = killOff, options = listOf("icons"),
          keywords = { "skull", "icon", "crosshair", "blades", "sunglasses" }, get = getK("skullIcon"), set = setK("skullIcon") },
        { id = "dotinfo.skullSize", pageId = PID, sectionId = "kill_icon", type = "slider", indent = 1, label = "Kill icon size",
          disabled = killOff, min = 12, max = 128, step = 1,
          keywords = { "skull", "size" }, get = getK("skullSize"), set = setK("skullSize") },
        { id = "dotinfo.swingKill", pageId = PID, sectionId = "kill_icon", type = "checkbox", indent = 1, label = "Count one weapon hit",
          disabled = killOff,
          tooltip = "A weapon icon shows when your DoTs plus one average hit of your best weapon attack (melee swing, wand or ranged shot) would kill; the kill icon itself still means the DoTs alone are enough. The hit is the character sheet's average: armor, misses and crits are not counted, and the Kill margin applies. The marker itself still shows only the DoTs.",
          keywords = { "weapon", "swing", "wand", "melee", "auto attack" }, get = getK("swingKill"), set = setK("swingKill") },
        { id = "dotinfo.killMargin", pageId = PID, sectionId = "kill_icon", type = "slider", indent = 1, label = "Kill margin",
          disabled = killOff, min = 50, max = 100, step = 5, suffix = "%",
          tooltip = "The icon shows only when this share of the estimated DoT damage is enough to kill. Lower it if mobs that heal or regenerate survive the icon; 100% compares the full estimate. The marker always shows the full estimate.",
          keywords = { "margin", "threshold", "safety", "regen" }, get = getK("killMargin"), set = setK("killMargin") },
        { id = "dotinfo.skullPosition", pageId = PID, sectionId = "kill_icon", type = "dropdown", indent = 1, label = "Kill icon position",
          disabled = killOff,
          options = {
              { id = "portrait", label = "Portrait" },
              { id = "left", label = "Left of the bar" },
              { id = "right", label = "Right of the bar" },
              { id = "above", label = "Above the bar" },
              { id = "below", label = "Below the bar" },
          },
          keywords = { "position", "portrait", "skull" }, get = getK("skullPosition"), set = setK("skullPosition") },
        { id = "dotinfo.skullPulse", pageId = PID, sectionId = "kill_icon", type = "checkbox", indent = 1, label = "Pulse",
          disabled = killOff, tooltip = "Gently pulses the icon while it's showing.",
          keywords = { "pulse", "animation", "skull" }, get = getK("skullPulse"), set = setK("skullPulse") },
        { id = "dotinfo.skullOffsetX", pageId = PID, sectionId = "kill_icon", type = "slider", indent = 1, label = "Icon horizontal offset",
          disabled = killOff, min = -120, max = 120, step = 1,
          tooltip = "Pixels right (+) or left (-) of the chosen position.",
          keywords = { "offset", "x", "horizontal", "skull" }, get = getK("skullOffsetX"), set = setK("skullOffsetX") },
        { id = "dotinfo.skullOffsetY", pageId = PID, sectionId = "kill_icon", type = "slider", indent = 1, label = "Icon vertical offset",
          disabled = killOff, min = -120, max = 120, step = 1,
          tooltip = "Pixels up (+) or down (-) from the chosen position.",
          keywords = { "offset", "y", "vertical", "skull" }, get = getK("skullOffsetY"), set = setK("skullOffsetY") },
    })

    -- Section 3: Marker Fill & Outline
    Reg.RegisterSection({
        id = "marker_style", pageId = PID, title = "Marker Fill & Outline", order = 3,
        keywords = { "fill", "color", "rainbow", "texture", "opacity", "direction", "height", "divider", "outline", "dash" },
    })
    Reg.RegisterOptions({
        { id = "dotinfo.dotColors", pageId = PID, sectionId = "marker_style", type = "dropdown", label = "DoT colors",
          disabled = targetOff, options = listOf("dotColors"),
          tooltip = "One color, or one segment per DoT with green poisons, purple curses/shadow damage and red bleeds. Rainbow gives each spell a separate color.",
          keywords = { "colors", "rainbow", "effect type", "school", "bleed", "poison" }, get = getK("dotColors"), set = setK("dotColors") },
        { id = "dotinfo.fillTexture", pageId = PID, sectionId = "marker_style", type = "dropdown", label = "Fill style",
          disabled = targetOff, options = listFills,
          keywords = { "fill", "texture", "pattern", "stripes", "nebula" }, get = getK("fillTexture"), set = setK("fillTexture") },
        { id = "dotinfo.fillColor", pageId = PID, sectionId = "marker_style", type = "color", indent = 1, label = "Fill color",
          disabled = function() return targetOff() or db().dotColors ~= "single" end,
          tooltip = "Used when DoT colors is set to one color.",
          keywords = { "fill color", "single color" }, get = getK("fillColor"), set = setK("fillColor") },
        { id = "dotinfo.fillOpacity", pageId = PID, sectionId = "marker_style", type = "slider", label = "Fill opacity",
          disabled = targetOff, min = 0, max = 100, step = 5, suffix = "%",
          keywords = { "opacity", "alpha" }, get = getK("fillOpacity"), set = setK("fillOpacity") },
        { id = "dotinfo.fillDirection", pageId = PID, sectionId = "marker_style", type = "dropdown", label = "Fill direction",
          disabled = targetOff, options = listOf("plateFillDirections"),
          tooltip = "Which end of the target health bar the marker starts from. Follow health bar turns it around on a mirrored bar that drains the other way; choose Right to left if your unit frame addon is not recognized.",
          keywords = { "direction", "mirrored", "reversed", "left", "right" }, get = getK("fillDirection"), set = setK("fillDirection") },
        { id = "dotinfo.markerHeight", pageId = PID, sectionId = "marker_style", type = "slider", label = "Marker height",
          disabled = targetOff, min = 25, max = 100, step = 5, suffix = "%",
          tooltip = "Portion of the target health bar's height the marker covers. Lower values leave part of the health bar uncovered.",
          keywords = { "height", "thin", "bar" }, get = getK("markerHeight"), set = setK("markerHeight") },
        { id = "dotinfo.markerAnchor", pageId = PID, sectionId = "marker_style", type = "dropdown", indent = 1, label = "Vertical position",
          disabled = function() return targetOff() or (db().markerHeight or 100) >= 100 end,
          options = listOf("markerAnchors"),
          tooltip = "Where the reduced-height marker sits on the target health bar.",
          keywords = { "anchor", "top", "bottom", "center" }, get = getK("markerAnchor"), set = setK("markerAnchor") },
        { id = "dotinfo.segmentDividers", pageId = PID, sectionId = "marker_style", type = "checkbox", label = "Show dividers between DoTs",
          disabled = function() return markersOff() or (db().dotColors == "single" and db().plateDotColors == "single") end,
          keywords = { "dividers", "separator", "segments" }, get = getK("segmentDividers"), set = setK("segmentDividers") },
        { id = "dotinfo.outlineStyle", pageId = PID, sectionId = "marker_style", type = "dropdown", label = "Outline",
          disabled = targetOff, options = listOf("outlines"),
          keywords = { "outline", "border", "dashed", "solid" }, get = getK("outlineStyle"), set = setK("outlineStyle") },
        { id = "dotinfo.dashLength", pageId = PID, sectionId = "marker_style", type = "dropdown", indent = 1, label = "Dash length",
          disabled = function() return targetOff() or db().outlineStyle ~= "dashed" end,
          options = listOf("dashLengths"),
          keywords = { "dash", "length", "outline" }, get = getK("dashLength"), set = setK("dashLength") },
        { id = "dotinfo.outlineThickness", pageId = PID, sectionId = "marker_style", type = "slider", indent = 1, label = "Outline thickness",
          disabled = outlineOff, min = 1, max = 8, step = 1,
          keywords = { "outline", "thickness" }, get = getK("outlineThickness"), set = setK("outlineThickness") },
        { id = "dotinfo.outlineColor", pageId = PID, sectionId = "marker_style", type = "color", indent = 1, label = "Outline color",
          disabled = outlineOff, keywords = { "outline", "color" }, get = getK("outlineColor"), set = setK("outlineColor") },
        { id = "dotinfo.outlineOpacity", pageId = PID, sectionId = "marker_style", type = "slider", indent = 1, label = "Outline opacity",
          disabled = outlineOff, min = 0, max = 100, step = 5, suffix = "%",
          keywords = { "outline", "opacity" }, get = getK("outlineOpacity"), set = setK("outlineOpacity") },
    })

    -- Section 4: Visual Effects & Text
    Reg.RegisterSection({
        id = "effects_text", pageId = PID, title = "Visual Effects & Text", order = 4,
        keywords = { "smooth", "flash", "spark", "pulse", "glow", "shine", "stripes", "particles", "wavy", "text", "label" },
    })
    Reg.RegisterOptions({
        { id = "dotinfo.smoothMotion", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Smooth motion",
          disabled = markersOff, tooltip = "The marker grows in when it appears and glides to new values instead of jumping.",
          keywords = { "smooth", "glide", "animation" }, get = getK("smoothMotion"), set = setK("smoothMotion") },
        { id = "dotinfo.flashOnApply", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Flash on new DoT",
          disabled = targetOff, keywords = { "flash", "apply", "effect" }, get = getK("flashOnApply"), set = setK("flashOnApply") },
        { id = "dotinfo.showSpark", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Spark",
          disabled = targetOff, tooltip = "A bright flare on the marker's edge when a DoT lands.",
          keywords = { "spark", "flare", "edge" }, get = getK("showSpark"), set = setK("showSpark") },
        { id = "dotinfo.pulseOutline", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Pulse the outline",
          disabled = outlineOff, keywords = { "pulse", "outline" }, get = getK("pulseOutline"), set = setK("pulseOutline") },
        { id = "dotinfo.showGlow", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Glow",
          disabled = outlineOff, tooltip = "Soft halo in the outline color.",
          keywords = { "glow", "halo" }, get = getK("showGlow"), set = setK("showGlow") },
        { id = "dotinfo.glowSize", pageId = PID, sectionId = "effects_text", type = "slider", indent = 1, label = "Glow thickness",
          disabled = function() return outlineOff() or not db().showGlow end, min = 2, max = 16, step = 1,
          keywords = { "glow", "thickness", "size" }, get = getK("glowSize"), set = setK("glowSize") },
        { id = "dotinfo.showShine", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Shine sweep",
          disabled = targetOff, keywords = { "shine", "sweep", "glint" }, get = getK("showShine"), set = setK("showShine") },
        { id = "dotinfo.shineInterval", pageId = PID, sectionId = "effects_text", type = "slider", indent = 1, label = "Shine every",
          disabled = function() return targetOff() or not db().showShine end, min = 2, max = 10, step = 1, suffix = "s",
          keywords = { "shine", "interval", "seconds" }, get = getK("shineInterval"), set = setK("shineInterval") },
        { id = "dotinfo.scrollStripes", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Scroll stripes",
          disabled = function() return targetOff() or db().fillTexture ~= "stripes" or db().dotColors ~= "single" end,
          tooltip = "Animates the diagonal stripes fill (Single color + Diagonal stripes only).",
          keywords = { "scroll", "stripes", "animate" }, get = getK("scrollStripes"), set = setK("scrollStripes") },
        { id = "dotinfo.particlesFx", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "School particles & crit gush",
          disabled = anyBarOff,
          tooltip = "Emits lightweight school particles on target, focus and enemy nameplate DoT bars (bleed heartbeat & blood crit gush, poison venom motes, fire embers, shadow wisps).",
          keywords = { "particles", "bleed", "crit", "gush", "poison", "embers", "fx" }, get = getK("particlesFx"), set = setK("particlesFx") },
        { id = "dotinfo.wavyFront", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Wavy liquid front (target & focus)",
          disabled = function() local s = db(); return not (s.showMarkers and (s.targetMarkers ~= false or s.focusMode ~= "off")) end,
          tooltip = "Adds an animated spring-wave crest with velocity-lit tips along the leading edge of target and focus DoT bars. Off by default.",
          keywords = { "wavy", "wave", "liquid", "spring" }, get = getK("wavyFront"), set = setK("wavyFront") },
        { id = "dotinfo.showLabel", pageId = PID, sectionId = "effects_text", type = "checkbox", label = "Show text",
          tooltip = "Remaining DoT damage next to the health bar (a per-DoT breakdown with DoT colors).",
          keywords = { "text", "label", "number", "remaining" }, get = getK("showLabel"), set = setK("showLabel") },
        { id = "dotinfo.labelPosition", pageId = PID, sectionId = "effects_text", type = "dropdown", indent = 1, label = "Text position",
          disabled = function() return not db().showLabel end, options = listOf("labelPositions"),
          keywords = { "text position", "label" }, get = getK("labelPosition"), set = setK("labelPosition") },
        { id = "dotinfo.labelSize", pageId = PID, sectionId = "effects_text", type = "slider", indent = 1, label = "Text size",
          disabled = function() return not db().showLabel end, min = 8, max = 20, step = 1,
          keywords = { "text size", "font size" }, get = getK("labelSize"), set = setK("labelSize") },
        { id = "dotinfo.labelColor", pageId = PID, sectionId = "effects_text", type = "color", indent = 1, label = "Text color",
          disabled = function() return not db().showLabel end,
          keywords = { "text color", "label color" }, get = getK("labelColor"), set = setK("labelColor") },
    })

    -- Section 5: Nameplates & Focus Appearance (collapsible)
    Reg.RegisterSection({
        id = "nameplates", pageId = PID, title = "Nameplates & Focus Appearance", order = 5,
        collapsible = true, collapsedByDefault = true,
        showActionWhenCollapsed = true,
        headerAction = {
            label = "Copy from Marker tab",
            tooltip = "Copies target marker fill, color, outline, height and kill icon to nameplates and focus.",
            onClick = copyMarkerStyleToPlates,
        },
        keywords = { "nameplates", "focus", "plate", "icon", "fill", "outline", "copy" },
    })
    Reg.RegisterOptions({
        { id = "dotinfo.plateIcon", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "Kill icon",
          disabled = plateIconOff, options = listOf("icons"), keywords = { "nameplate", "skull", "icon" },
          get = getK("plateIcon"), set = setK("plateIcon") },
        { id = "dotinfo.nameplateIconSize", pageId = PID, sectionId = "nameplates", type = "slider", label = "Kill icon size",
          disabled = plateIconOff, min = 12, max = 128, step = 1, keywords = { "nameplate", "skull", "size" },
          get = getK("nameplateIconSize"), set = setK("nameplateIconSize") },
        { id = "dotinfo.nameplateIconPosition", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "Kill icon position",
          disabled = plateIconOff, options = listOf("nameplateIconPositions"), keywords = { "nameplate", "skull", "position" },
          get = getK("nameplateIconPosition"), set = setK("nameplateIconPosition") },
        { id = "dotinfo.plateIconOffsetX", pageId = PID, sectionId = "nameplates", type = "slider", label = "Icon horizontal offset",
          disabled = plateIconOff, min = -180, max = 180, step = 1,
          tooltip = "Pixels right (+) or left (-) of the chosen position.", keywords = { "nameplate", "offset", "x" },
          get = getK("plateIconOffsetX"), set = setK("plateIconOffsetX") },
        { id = "dotinfo.plateIconOffsetY", pageId = PID, sectionId = "nameplates", type = "slider", label = "Icon vertical offset",
          disabled = plateIconOff, min = -120, max = 120, step = 1,
          tooltip = "Pixels up (+) or down (-) from the chosen position.", keywords = { "nameplate", "offset", "y" },
          get = getK("plateIconOffsetY"), set = setK("plateIconOffsetY") },
        { id = "dotinfo.plateDotColors", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "DoT colors",
          disabled = platesOff, options = listOf("dotColors"),
          tooltip = "By effect type: green poisons, purple curses/shadow damage and red bleeds. Rainbow: a separate color per spell.",
          keywords = { "nameplate", "colors", "rainbow" }, get = getK("plateDotColors"), set = setK("plateDotColors") },
        { id = "dotinfo.plateFillTexture", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "Fill style",
          disabled = platesOff, options = listPlateFills, keywords = { "nameplate", "fill", "texture" },
          get = getK("plateFillTexture"), set = setK("plateFillTexture") },
        { id = "dotinfo.plateFillDirection", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "Fill direction",
          disabled = platesOff, options = listOf("plateFillDirections"), keywords = { "nameplate", "direction" },
          get = getK("plateFillDirection"), set = setK("plateFillDirection") },
        { id = "dotinfo.plateFillColor", pageId = PID, sectionId = "nameplates", type = "color", indent = 1, label = "Fill color",
          disabled = function() return platesOff() or db().plateDotColors ~= "single" end, keywords = { "nameplate", "fill color" },
          get = getK("plateFillColor"), set = setK("plateFillColor") },
        { id = "dotinfo.plateFillOpacity", pageId = PID, sectionId = "nameplates", type = "slider", label = "Fill opacity",
          disabled = platesOff, min = 0, max = 100, step = 5, suffix = "%", keywords = { "nameplate", "opacity" },
          get = getK("plateFillOpacity"), set = setK("plateFillOpacity") },
        { id = "dotinfo.plateMarkerHeight", pageId = PID, sectionId = "nameplates", type = "slider", label = "Marker height",
          disabled = platesOff, min = 25, max = 100, step = 5, suffix = "%",
          tooltip = "Portion of the nameplate and focus health bar's height the marker covers.",
          keywords = { "nameplate", "height" }, get = getK("plateMarkerHeight"), set = setK("plateMarkerHeight") },
        { id = "dotinfo.plateMarkerAnchor", pageId = PID, sectionId = "nameplates", type = "dropdown", indent = 1, label = "Vertical position",
          disabled = function() return platesOff() or (db().plateMarkerHeight or 100) >= 100 end,
          options = listOf("markerAnchors"), tooltip = "Where the reduced-height marker sits on nameplates and the focus frame.",
          keywords = { "nameplate", "anchor", "vertical" }, get = getK("plateMarkerAnchor"), set = setK("plateMarkerAnchor") },
        { id = "dotinfo.plateFlash", pageId = PID, sectionId = "nameplates", type = "checkbox", label = "Flash on new DoT",
          disabled = platesOff, tooltip = "Brightens the target's nameplate marker for a moment when a DoT lands or is refreshed.",
          keywords = { "nameplate", "flash", "glow" }, get = getK("plateFlash"), set = setK("plateFlash") },
        { id = "dotinfo.plateOutlineStyle", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "Outline",
          disabled = platesOff, options = listOf("outlines"), keywords = { "nameplate", "outline" },
          get = getK("plateOutlineStyle"), set = setK("plateOutlineStyle") },
        { id = "dotinfo.plateDashLength", pageId = PID, sectionId = "nameplates", type = "dropdown", indent = 1, label = "Dash length",
          disabled = function() return platesOff() or db().plateOutlineStyle ~= "dashed" end,
          options = listOf("dashLengths"), keywords = { "nameplate", "dash" },
          get = getK("plateDashLength"), set = setK("plateDashLength") },
        { id = "dotinfo.plateOutlineThickness", pageId = PID, sectionId = "nameplates", type = "slider", indent = 1, label = "Outline thickness",
          disabled = plateOutlineOff, min = 1, max = 3, step = 1, keywords = { "nameplate", "outline", "thickness" },
          get = getK("plateOutlineThickness"), set = setK("plateOutlineThickness") },
        { id = "dotinfo.plateOutlineColor", pageId = PID, sectionId = "nameplates", type = "color", indent = 1, label = "Outline color",
          disabled = plateOutlineOff, keywords = { "nameplate", "outline", "color" },
          get = getK("plateOutlineColor"), set = setK("plateOutlineColor") },
        { id = "dotinfo.plateOutlineOpacity", pageId = PID, sectionId = "nameplates", type = "slider", indent = 1, label = "Outline opacity",
          disabled = plateOutlineOff, min = 0, max = 100, step = 5, suffix = "%", keywords = { "nameplate", "outline", "opacity" },
          get = getK("plateOutlineOpacity"), set = setK("plateOutlineOpacity") },
    })

    -- Section 6: Execute & Finisher Icon (collapsible)
    Reg.RegisterSection({
        id = "execute", pageId = PID, title = "Execute & Finisher Icon", order = 6,
        collapsible = true, collapsedByDefault = true,
        note = "Cast prediction has its own kill icon (Cast & Channel Prediction). If you use both, set both, or switch one off.",
        keywords = { "execute", "finisher", "hammer of wrath", "shadowburn", "eviscerate", "ferocious bite", "shadow word death" },
    })
    Reg.RegisterOptions({
        { id = "dotinfo.execShow", pageId = PID, sectionId = "execute", type = "checkbox", label = "Show execute / finisher icon",
          tooltip = "Shows Execute, Hammer of Wrath, Shadow Word: Death, Shadowburn, Ferocious Bite or Eviscerate above the target portrait when its estimated hit would kill the target. Learns real hit ratios from the damage meter after combat.",
          keywords = { "execute", "finisher", "icon", "kill" }, get = getK("execShow"), set = setK("execShow") },
        { id = "dotinfo.execPlates", pageId = PID, sectionId = "execute", type = "checkbox", indent = 1, label = "Also on enemy nameplates",
          disabled = execOff,
          tooltip = "Shows the execute icon beside enemy nameplates too. Finishers (Ferocious Bite, Eviscerate) show only on the target's plate.",
          keywords = { "execute", "nameplates" }, get = getK("execPlates"), set = setK("execPlates") },
        { id = "dotinfo.execSize", pageId = PID, sectionId = "execute", type = "slider", indent = 1, label = "Execute icon size",
          disabled = execOff, min = 16, max = 64, step = 1, keywords = { "execute", "size" },
          get = getK("execSize"), set = setK("execSize") },
        { id = "dotinfo.execOffsetX", pageId = PID, sectionId = "execute", type = "slider", indent = 1, label = "Execute horizontal offset",
          disabled = execOff, min = -120, max = 120, step = 1, tooltip = "Pixels right (+) or left (-) of the portrait.",
          keywords = { "execute", "offset", "x" }, get = getK("execOffsetX"), set = setK("execOffsetX") },
        { id = "dotinfo.execOffsetY", pageId = PID, sectionId = "execute", type = "slider", indent = 1, label = "Execute vertical offset",
          disabled = execOff, min = -120, max = 120, step = 1, tooltip = "Pixels up (+) or down (-) above the portrait.",
          keywords = { "execute", "offset", "y" }, get = getK("execOffsetY"), set = setK("execOffsetY") },
        { id = "dotinfo.execPlateSize", pageId = PID, sectionId = "execute", type = "slider", indent = 2, label = "Nameplate execute icon size",
          disabled = execPlatesOff, min = 12, max = 48, step = 1, keywords = { "execute", "nameplate", "size" },
          get = getK("execPlateSize"), set = setK("execPlateSize") },
        { id = "dotinfo.execPlatePosition", pageId = PID, sectionId = "execute", type = "dropdown", indent = 2, label = "Nameplate execute position",
          disabled = execPlatesOff, options = listOf("nameplateIconPositions"), keywords = { "execute", "nameplate", "position" },
          get = getK("execPlatePosition"), set = setK("execPlatePosition") },
        { id = "dotinfo.execPlateOffsetX", pageId = PID, sectionId = "execute", type = "slider", indent = 2, label = "Nameplate execute horizontal offset",
          disabled = execPlatesOff, min = -180, max = 180, step = 1,
          tooltip = "Pixels right (+) or left (-) of the chosen nameplate position.", keywords = { "execute", "nameplate", "offset", "x" },
          get = getK("execPlateOffsetX"), set = setK("execPlateOffsetX") },
        { id = "dotinfo.execPlateOffsetY", pageId = PID, sectionId = "execute", type = "slider", indent = 2, label = "Nameplate execute vertical offset",
          disabled = execPlatesOff, min = -120, max = 120, step = 1,
          tooltip = "Pixels up (+) or down (-) from the chosen nameplate position.", keywords = { "execute", "nameplate", "offset", "y" },
          get = getK("execPlateOffsetY"), set = setK("execPlateOffsetY") },
    })

    -- Section 7: Advanced Behavior & Accuracy
    Reg.RegisterSection({
        id = "behavior", pageId = PID, title = "Advanced: Behavior, Accuracy & Diagnostics", order = 7,
        advanced = true,
        keywords = { "behavior", "tick", "pandemic", "refresh", "ignite", "deep wounds", "death mark", "crit", "mouseover", "cast", "debug", "spread" },
    })
    Reg.RegisterOptions({
        { id = "dotinfo.waitFirstTick", pageId = PID, sectionId = "behavior", type = "dropdown", label = "Wait for first tick",
          clientFilter = "forever", hidden = function() return ns.Retail end, options = listOf("waitModes"),
          tooltip = "Whether a new DoT counts before its first tick lands. \"When unsure\" waits for finishers with unknown combo points and spells the addon hasn't seen tick yet.",
          keywords = { "tick", "wait", "first tick" }, get = getK("waitFirstTick"), set = setK("waitFirstTick") },
        { id = "dotinfo.refreshCue", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Show refresh marks",
          tooltip = ns.Retail
            and "A gold edge when the estimated time left is within the 30% Pandemic refresh window."
            or "A gold edge on that DoT's segment while the time left is inside the refresh window: one tick, three seconds, or a quarter of the duration, whichever is longer. The damage number stays off unless you turn it on.",
          keywords = { "refresh", "pandemic", "gold edge", "clip" }, get = getK("refreshCue"), set = setK("refreshCue") },
        { id = "dotinfo.procDots", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Ignite, Deep Wounds, traps",
          clientFilter = "forever", hidden = function() return ns.Retail end,
          tooltip = "Mages and warriors: a critical hit lights Ignite (a share of the fire crit over 4 s) or Deep Wounds (a share of your weapon damage over 12 s), with no cast to say so. Assumes you have the talent (when the talent tree can be read and shows no points, nothing is drawn). A crit counts as yours when you cast at that mob just before, or, for Deep Wounds, swing at it while alone; the first tick confirms it. Traps (Immolation Trap) are tracked as well.",
          keywords = { "ignite", "deep wounds", "traps", "immolation", "mage", "warrior", "hunter" },
          get = getK("procDots"), set = setK("procDots") },
        { id = "dotinfo.deathMark", pageId = PID, sectionId = "behavior", type = "dropdown", label = "Death Mark burst",
          clientFilter = "forever", hidden = function() return ns.Retail or not (ns.lists and ns.lists.deathMarkModes) end,
          options = listOf("deathMarkModes"),
          tooltip = "Rogues: adds Death Mark's burst to the estimate while it's up. \"Count stored DoT damage (safe)\" predicts its share of your own DoT ticks inside its 6 seconds (Garrote and Rupture double), up to the cap: melee hits aren't counted, so it stays safe in groups. \"Assume it reaches its cap\" counts the full cap, which can show the kill icon early if you don't deal enough damage.",
          keywords = { "death mark", "rogue", "burst", "garrote", "rupture" }, get = getK("deathMark"), set = setK("deathMark") },
        { id = "dotinfo.targetOverMouseover", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Target beats mouseover",
          tooltip = "For packs of mobs with the same name. With the mouse over a second mob of the pack, the addon can't tell which of the two your spell goes to and hides the estimate. With this on, your target (or focus, or the soft target when nothing is targeted) wins over the mob under the mouse. (If you cast with @mouseover macros, the estimate could then show on the wrong mob.)",
          keywords = { "mouseover", "target", "macro", "packs" }, get = getK("targetOverMouseover"), set = setK("targetOverMouseover") },
        { id = "dotinfo.estimateDuringCast", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Estimate during casting",
          tooltip = "Shows a DoT with a cast time while you're still casting it. Once the cast lands the normal estimate takes over; an interrupted or failed cast removes it.",
          keywords = { "casting", "immolate", "vampiric touch", "unstable affliction" }, get = getK("estimateDuringCast"), set = setK("estimateDuringCast") },
        { id = "dotinfo.countCrits", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Count crits",
          clientFilter = "forever", hidden = function() return ns.Retail end,
          tooltip = "Raises remaining-damage estimates by your observed DoT crit rate (blended with your character sheet) and Forever DoT crit-bonus talents (Pandemic, Ruin, Vengeance, Elemental Fury), which are also factored into tick learning. Off by default so the kill icon stays conservative; tick learning always excludes crits.",
          keywords = { "crit", "critical", "pandemic", "ruin", "vengeance" }, get = getK("countCrits"), set = setK("countCrits") },
        { id = "dotinfo.retailInfo", pageId = PID, sectionId = "behavior", type = "button", label = "Retail damage estimate",
          buttonText = "Info", clientFilter = "retail", hidden = function() return not ns.Retail end,
          tooltip = "The skull means estimated damage exceeds health. It is a prediction, not a confirmed kill.",
          keywords = { "retail", "info", "estimate" },
          onClick = function()
              ns.print(BIT.L("Rogue bleed and poison icons use WoW's aura timers. DoT damage is estimated from your casts and spell descriptions; dispels, immunities, procs and damage modifiers may change it."))
          end },
        { id = "dotinfo.tickViewer", pageId = PID, sectionId = "behavior", type = "button", label = "Learned tick sizes",
          buttonText = "View", clientFilter = "forever", hidden = function() return ns.Retail end,
          tooltip = "What each of your DoTs really ticks for, learned from earlier casts and used instead of the tooltip's number. You can also type /dotinfo ticks.",
          keywords = { "ticks", "learned", "viewer", "meter" },
          onClick = function() if ns.toggleTickViewer then ns.toggleTickViewer() end end },
        { id = "dotinfo.resetTicks", pageId = PID, sectionId = "behavior", type = "button", label = "Forget learned sizes",
          buttonText = "Reset", clientFilter = "forever", hidden = function() return ns.Retail end,
          tooltip = "Forget the tick sizes learned from earlier casts.",
          keywords = { "forget", "reset", "ticks", "learned" },
          onClick = function() if ns.resetLearnedTicks then ns.resetLearnedTicks() end end },
        { id = "dotinfo.nativeSpreadRetail", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Native segments for spread/AoE DoTs",
          clientFilter = "retail", hidden = function() return not ns.Retail end,
          disabled = function() local s = db(); return not (s.showMarkers ~= false and (s.targetMarkers ~= false or s.nameplateMode ~= "off")) end,
          tooltip = "Draws a native aura segment (matched by debuff ID) for DoTs that spread or hit extra enemies — such as Shared Agony, Seed of Corruption, Twin Moons, Sunfire, Double-Clawed Rake, Primal Wrath, Flame Shock, Living Bomb, Wildfire Bomb and Death Knight diseases — wherever Lua has no cast estimate on that mob. On by default on Retail.",
          keywords = { "native", "spread", "aoe", "retail", "seed", "twin moons", "sunfire", "primal wrath" },
          get = getK("nativeSpreadRetail"), set = setK("nativeSpreadRetail") },
        { id = "dotinfo.nativeAllDotsRetail", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Native segment for every DoT (experimental)",
          clientFilter = "retail", hidden = function() return not ns.Retail end,
          disabled = function() local s = db(); return not (s.showMarkers ~= false and (s.targetMarkers ~= false or s.nameplateMode ~= "off")) end,
          tooltip = "Draws a segment from the real aura (its start, time left and removal) for every tracked DoT you know, wherever Lua has no DoT of its own on that mob: other mobs and effects nothing announces. One or two extra aura frames per spell on every hostile nameplate: check /upt perf before keeping it on. Off by default on Retail.",
          keywords = { "native", "all dots", "retail", "experimental" },
          get = getK("nativeAllDotsRetail"), set = setK("nativeAllDotsRetail") },
        { id = "dotinfo.openFrames", pageId = PID, sectionId = "behavior", type = "button", label = "Another unit frame addon",
          buttonText = "Open Frames",
          tooltip = "ElvUI, Shadowed Unit Frames and other unit frame addons: where their health bars are is set once for every marker, on the Frames page.",
          keywords = { "elvui", "frames", "unit frame", "picker" },
          onClick = function() if BIT.OpenSettings then BIT.OpenSettings("Frames") end end },
        { id = "dotinfo.debug", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Debug lines in chat",
          tooltip = ns.Retail and "Prints each DoT cast and damage estimate to chat." or "Prints each DoT cast, matched tick and estimate to chat.",
          keywords = { "debug", "log", "chat" }, get = getK("debug"), set = setK("debug") },
    })

    -- Section 8: Advanced Native Auras (Forever only)
    Reg.RegisterSection({
        id = "native_auras", pageId = PID, title = "Advanced: Native Auras (Forever)", order = 8,
        advanced = true,
        hidden = function() return ns.Retail end,
        keywords = { "native", "aura", "deadly poison", "stacks", "gate", "forever", "experimental" },
    })
    Reg.RegisterOptions({
        { id = "dotinfo.nativeDots", pageId = PID, sectionId = "native_auras", type = "checkbox", label = "Native aura segments",
          clientFilter = "forever",
          tooltip = "Deadly Poison, Deep Wound, Ignite, Righteous Judgement, Immolation Trap, Explosive Trap, Wyvern Sting and Flamestrike are drawn from the real aura: its start, time left and removal come from the game, the size from the spell description and your stats. Switch it off to go back to the plain estimates (the old guesses for traps and Wyvern Sting return). Takes effect at once.",
          keywords = { "native", "deadly poison", "traps", "ignite", "deep wounds" }, get = getK("nativeDots"), set = setK("nativeDots") },
        { id = "dotinfo.nativeStacks", pageId = PID, sectionId = "native_auras", type = "checkbox", indent = 1, label = "Deadly Poison stack count",
          clientFilter = "forever", disabled = function() return not db().nativeDots end,
          tooltip = "A small number above the bar's left end with the stacks of your Deadly Poison on that mob (the game draws it, the addon cannot read it).",
          keywords = { "deadly poison", "stacks", "rogue" }, get = getK("nativeStacks"), set = setK("nativeStacks") },
        { id = "dotinfo.nativeAllDots", pageId = PID, sectionId = "native_auras", type = "checkbox", indent = 1, label = "Native segment for every DoT (experimental)",
          clientFilter = "forever", disabled = function() local s = db(); return not (s.showMarkers ~= false and s.nativeDots ~= false) end,
          tooltip = "Draws a segment from the real aura (its start, time left and removal) for every damage over time you know, wherever Lua has no DoT of its own on that mob: other mobs, mobs out of sight, effects nothing announces. The size comes from the spell description and your stats. One or two extra aura frames per spell on every hostile nameplate: check /upt perf before keeping it on. On by default in this beta. The spells of \"Native aura segments\" are drawn this way whenever that option is on.",
          keywords = { "native", "all dots", "experimental" }, get = getK("nativeAllDots"), set = setK("nativeAllDots") },
        { id = "dotinfo.nativeGateReplace", pageId = PID, sectionId = "native_auras", type = "checkbox", label = "Aura-gated segments on nameplates (experiment)",
          clientFilter = "forever",
          disabled = function() local s = db(); return not (s.showMarkers and s.nativeDots ~= false and s.nameplateMode ~= "off" and s.plateDotColors ~= "single") end,
          tooltip = "The DoT segments on nameplates are drawn by the game's own aura frames, with the length the addon calculates (they still drop tick by tick), so a segment is shown only while the real aura is on the mob: when a mob resets after you run away, a DoT is dispelled or resisted, it disappears at once instead of a few seconds later. The addon never reads the aura. Only DoTs whose spell puts the aura on the target itself are drawn this way (not traps or poisons), and only with a colour per DoT (not \"One colour\"). The kill icon and the damage number still use the addon's own numbers. On by default in this beta.",
          keywords = { "aura-gated", "nameplates", "dispel", "reset", "experiment" }, get = getK("nativeGateReplace"), set = setK("nativeGateReplace") },
        { id = "dotinfo.nativeGate", pageId = PID, sectionId = "native_auras", type = "checkbox", label = "Aura-gated segment on the target frame (experiment)",
          clientFilter = "forever",
          disabled = function() local s = db(); return not (s.showMarkers ~= false and s.nativeDots ~= false and not s.nativeGateReplace) end,
          tooltip = "An experiment: a second thin row under the bar (cyan) as long as the addon's own remaining damage of a DoT it draws (so it drops tick by tick like the segment on the bar), but shown only while the real aura is on the mob: the game shows and hides it, the addon never reads the aura. Watch it when a mob resets after you run away, a DoT is dispelled or resisted. Needs \"Native segment for every DoT\" for DoTs the addon does not have fixed segments for. On by default in this beta.",
          keywords = { "aura-gated", "target", "cyan", "experiment" }, get = getK("nativeGate"), set = setK("nativeGate") },
        { id = "dotinfo.nativeShowAll", pageId = PID, sectionId = "native_auras", type = "checkbox", label = "Show native next to plain segments",
          clientFilter = "forever",
          disabled = function() local s = db(); return not (s.nativeDots ~= false and (s.nativeAllDots or s.nativeGateReplace or s.nativeGate)) end,
          tooltip = "For checking the native segments: they are normally hidden wherever the addon draws the same DoT itself (a warlock's own Corruption, for instance). With this on they are drawn anyway, white and half transparent in a thin row under the bar, starting at its left edge, so you can compare their length and time left with the plain segment on the bar. Cast a single DoT on a mob and watch both. Off by default.",
          keywords = { "diagnostics", "native", "compare" }, get = getK("nativeShowAll"), set = setK("nativeShowAll") },
    })
end
