-- UsefulPlatesAndTooltips module CastPrediction: declarative settings (/upt cast) and live preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...

local ns = BIT.Module("CastPrediction")
local Reg = BIT.SettingsRegistry

local PREVIEW_WIDTH = 290
local SIDE = 12
local HEALTH_SCALE = 10

local panel
local hostsSet = false
local preview = { health = 35, spell = 3 }

local SAMPLE_SPELLS = {
    { name = "Frostbolt",      spellID = 116,   min = 410, max = 450, school = 16, cost = 100 },
    { name = "Fireball",       spellID = 133,   min = 600, max = 760, school = 4,  cost = 140 },
    { name = "Shadow Bolt",    spellID = 686,   min = 480, max = 540, school = 32, cost = 130 },
    { name = "Lightning Bolt", spellID = 403,   min = 430, max = 490, school = 8,  cost = 105 },
    { name = "Pyroblast",      spellID = 11366, min = 780, max = 980, school = 4,  cost = 170 },
    { name = "Aimed Shot",     spellID = 19434, min = 380, max = 440, school = 1,  cost = 120 },
    { name = "Arcane Missiles (channel)", spellID = 5143, min = 280, max = 320, school = 64, cost = 85, channel = true },
    { name = "Eviscerate",     spellID = 2098,  min = 410, max = 500, school = 1,  cost = 35, costType = 3, preview = true },
    { name = "Ferocious Bite", spellID = 22568, min = 520, max = 640, school = 1,  cost = 35, costType = 3, preview = true },
}

local PRESETS = {
    { id = "minimal", label = "Minimal", values = {
        fillColor = "school", fillOpacity = 45, castTexture = "flat", channelTexture = "flat",
        finisherTexture = "flat", finisherColor = "school", finisherOpacity = 45,
        outlineStyle = "none", pulseOutline = false, showLabel = false,
        showKillIcon = false, showKillSpellIcon = true,
        nameplateMode = "marker", plateFillColor = "school", plateFillOpacity = 45, plateOutlineStyle = "none",
        particlesFx = false,
    } },
    { id = "classic", label = "Classic", values = {
        fillColor = "school", fillOpacity = 70, castTexture = "bevel", channelTexture = "dash_v",
        finisherTexture = "fire_v", finisherColor = "school", finisherOpacity = 70,
        outlineStyle = "none", outlineColor = "white", outlineOpacity = 100, pulseOutline = true,
        showLabel = false, labelMode = "amount", labelSize = 10,
        showKillIcon = false, showKillSpellIcon = true,
        nameplateMode = "marker", plateFillColor = "school", plateFillOpacity = 75, plateOutlineStyle = "none",
        particlesFx = false,
    } },
    { id = "juicy", label = "Juicy", values = {
        fillColor = "school", fillOpacity = 75, castTexture = "fx_flames", channelTexture = "fx_caustics",
        finisherTexture = "fire_v", finisherColor = "school", finisherOpacity = 75,
        outlineStyle = "none", outlineColor = "white", outlineOpacity = 95, pulseOutline = false,
        showLabel = false, labelMode = "amount", labelSize = 10,
        showKillIcon = false, showKillSpellIcon = true,
        nameplateMode = "marker", plateFillColor = "school", plateFillOpacity = 80,
        plateOutlineStyle = "none", plateOutlineColor = "white", plateOutlineOpacity = 90,
        particlesFx = true,
    } },
    { id = "glass", label = "Glass", values = {
        fillColor = "school", fillOpacity = 80, castTexture = "gloss", channelTexture = "dash_v",
        outlineStyle = "solid", outlineColor = "ice", outlineOpacity = 90, pulseOutline = false,
        plateFillColor = "school", plateFillOpacity = 80,
        plateOutlineStyle = "solid", plateOutlineColor = "ice", plateOutlineOpacity = 90,
        particlesFx = false,
    } },
    { id = "neon", label = "Neon", values = {
        fillColor = "school", fillOpacity = 85, castTexture = "scanlines", channelTexture = "dash_v",
        outlineStyle = "solid", outlineColor = "cyan", outlineOpacity = 100, pulseOutline = true,
        plateFillColor = "school", plateFillOpacity = 85,
        plateOutlineStyle = "solid", plateOutlineColor = "cyan", plateOutlineOpacity = 100,
        particlesFx = false,
    } },
}

local function db() return ns._settings() end
local function currentSpell() return SAMPLE_SPELLS[preview.spell] or SAMPLE_SPELLS[1] end

local function inCombat()
    if type(InCombatLockdown) == "function" then
        local ok, locked = pcall(InCombatLockdown)
        if ok and not (BIT.IsSecret and BIT.IsSecret(locked)) and locked == true then return true end
    end
    if type(UnitAffectingCombat) == "function" then
        local ok, combat = pcall(UnitAffectingCombat, "player")
        if ok and not (BIT.IsSecret and BIT.IsSecret(combat)) and combat == true then return true end
    end
    return false
end

local function previewState()
    local spell = currentSpell()
    local health = preview.health * HEALTH_SCALE
    local estimate = db().estimate
    local scale = preview.simScale
    local sMin = scale and math.floor(spell.min * scale + 0.5) or spell.min
    local sMax = scale and math.floor(spell.max * scale + 0.5) or spell.max
    return {
        name = spell.name, spellID = spell.spellID, min = sMin, max = sMax,
        value = estimate == "min" and sMin or estimate == "max" and sMax or (sMin + sMax) / 2,
        school = spell.school, channel = spell.channel, preview = spell.preview,
        health = health, maxHealth = 100 * HEALTH_SCALE, cost = spell.cost, costType = spell.costType,
    }
end

local function updatePreview()
    if not panel then return end
    ns.setPreviewState(hostsSet and not inCombat() and previewState() or nil)
    if panel.targetHealthBar then panel.targetHealthBar:SetValue(preview.health) end
    if panel.plateHealthBar then panel.plateHealthBar:SetValue(preview.health) end
    if panel.healthPercent then panel.healthPercent:SetText(string.format("%d%%", preview.health)) end
    if panel.healthValue then panel.healthValue:SetText(tostring(preview.health * 10)) end
    if panel.spellButton then panel.spellButton:SetText(currentSpell().name) end
    if panel.healthSlider then panel.healthSlider:Refresh() end
    ns._refresh()
end

local function changed()
    if ns.InvalidateView then ns.InvalidateView() end
    updatePreview()
end

local function releasePreview()
    ns.setPreviewState(nil)
    ns.setDisplayHost(nil)
    ns.setPlatePreview(nil)
end

local function syncDisplayHost()
    if not (panel and panel:IsVisible()) then return end
    if inCombat() then
        if panel.combatNote then panel.combatNote:Show() end
        if panel.mockFrame then panel.mockFrame:SetAlpha(0.3) end
        if panel.mockPlate then panel.mockPlate:SetAlpha(0.3) end
        if hostsSet then
            hostsSet = false
            releasePreview()
            ns._refresh()
        end
    elseif not hostsSet then
        hostsSet = true
        if panel.combatNote then panel.combatNote:Hide() end
        if panel.mockFrame then panel.mockFrame:SetAlpha(1) end
        if panel.mockPlate then panel.mockPlate:SetAlpha(1) end
        ns.setDisplayHost(panel.host)
        ns.setPlatePreview(panel.plateHost)
        updatePreview()
    end
end

local function isRetail() return ns.Talents and ns.Talents.IsRetail and ns.Talents.IsRetail() or false end
local function statsInDescription()
    if type(BIT.DescriptionHasStats) == "function" then return BIT.DescriptionHasStats() end
    if ns.DescriptionHasStats then return ns.DescriptionHasStats() and true or false end
    return isRetail()
end

local function hasApplicableAuras()
    if not (ns.Auras and ns.Auras.LIST and type(ns.Auras.AppliesHere) == "function") then return false end
    local pClass = ns.Talents and ns.Talents.PlayerClass and ns.Talents.PlayerClass() or nil
    for _, entry in ipairs(ns.Auras.LIST) do
        if (entry.class == nil or entry.class == pClass) and not entry.verify and ns.Auras.AppliesHere(entry) then
            return true
        end
    end
    return false
end

---------------------------------------------------------------------------------------------
-- Live preview pane (mounted in Settings Dock)
---------------------------------------------------------------------------------------------

local function buildPreview(pane)
    panel = pane
    BIT.UI.PreviewHeader(pane, "Live preview", SIDE)

    local scene = BIT.UI.Preview.Scene(pane, PREVIEW_WIDTH - 2 * SIDE, 152)
    scene:SetPoint("TOP", pane, "TOP", 0, -10)

    local mock = BIT.UI.Preview.TargetFrame(scene, {
        name = "Murloc Raider", level = "12", health = preview.health, layerFrame = pane,
    })
    mock.frame:SetPoint("TOP", scene, "TOP", 0, -2)
    pane.host = mock.host
    pane.mockFrame = mock.frame
    pane.targetHealthBar = mock.healthBar
    pane.healthPercent = mock.healthPercent
    pane.healthValue = mock.healthValue

    local plateMock = BIT.UI.Preview.Nameplate(scene, { name = "Murloc Raider", level = "12", health = preview.health })
    plateMock.frame:SetPoint("TOP", mock.frame, "BOTTOM", 0, 2)
    pane.mockPlate = plateMock.frame
    pane.plateHost = { plate = plateMock.frame, healthBar = plateMock.bar }
    pane.plateHealthBar = plateMock.bar

    local noteLayer = CreateFrame("Frame", nil, scene)
    noteLayer:SetAllPoints(scene)
    noteLayer:SetFrameLevel(mock.frame:GetFrameLevel() + 10)
    pane.combatNote = noteLayer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pane.combatNote:SetPoint("CENTER", scene, "CENTER")
    pane.combatNote:SetWidth(PREVIEW_WIDTH - 60)
    pane.combatNote:SetJustifyH("CENTER")
    pane.combatNote:SetText(BIT.L("In combat: the marker is on your target. The preview resumes after combat."))
    pane.combatNote:Hide()

    local tryIt = BIT.Looks.TryItHeader(pane, scene)
    local sim

    local healthSlider = BIT.Looks.PreviewSlider(pane, "Target health", 1, 100,
        function() return preview.health end,
        function(v)
            if sim and sim.Stop then sim:Stop() end
            preview.health = math.max(1, math.min(100, math.floor(v + 0.5)))
            updatePreview()
        end)
    healthSlider:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -4)
    pane.healthSlider = healthSlider

    local spellRow = CreateFrame("Frame", nil, pane)
    spellRow:SetHeight(44)
    spellRow:SetPoint("TOPLEFT", healthSlider, "BOTTOMLEFT", 6, -2)
    spellRow:SetPoint("RIGHT", pane, "RIGHT", -SIDE, 0)
    local spellLabel = spellRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    spellLabel:SetPoint("TOPLEFT", 0, 0)
    spellLabel:SetText(BIT.L("Sample spell"))
    pane.spellButton = BIT.UI.FitButton(spellRow, currentSpell().name, PREVIEW_WIDTH - 2 * SIDE, function()
        if sim and sim.Stop then sim:Stop() end
        preview.spell = preview.spell % #SAMPLE_SPELLS + 1
        updatePreview()
    end)
    pane.spellButton:ClearAllPoints()
    pane.spellButton:SetPoint("TOPLEFT", spellRow, "TOPLEFT", 0, -18)
    pane.spellButton:SetPoint("TOPRIGHT", spellRow, "TOPRIGHT", 0, -18)

    local function estimateOf(spell)
        local est = db().estimate
        return (est == "min" and spell.min or est == "max" and spell.max or (spell.min + spell.max) / 2) / HEALTH_SCALE
    end
    local saved, lastPhase, lastWave
    sim = BIT.Looks.Simulate(pane, spellRow, {
        x = 0, y = -8, length = 8,
        text = "Plays the selected sample spell: first a non-lethal hit (or ticking channel), then a lethal finish that shows the kill icon.",
        start = function()
            saved = { health = preview.health, spell = preview.spell }
            lastPhase, lastWave = 0, 0
            preview.simScale = nil
        end,
        frame = function(t)
            local spellIdx = saved and saved.spell or preview.spell
            local spell = SAMPLE_SPELLS[spellIdx] or SAMPLE_SPELLS[1]
            preview.spell = spellIdx
            local estPct = estimateOf(spell)
            local minPct = spell.min / HEALTH_SCALE
            if spell.channel then
                local waves = 5
                local lethalHp = math.max(15, math.floor(minPct - 4))
                local flashNow = false
                if t < 4.0 then
                    local done = math.min(waves, math.floor(t / 0.7))
                    preview.simScale = (waves - done) / waves
                    preview.health = 72 - estPct * (done / waves)
                    if done > lastWave then flashNow = true; lastWave = done end
                else
                    local done = math.min(waves, math.floor((t - 4.0) / 0.7))
                    local tag = 10 + done
                    preview.simScale = (waves - done) / waves
                    preview.health = math.max(1, lethalHp * (1 - done / waves))
                    if done > 0 and tag > lastWave then flashNow = true; lastWave = tag end
                end
                preview.health = math.max(1, math.floor(preview.health + 0.5))
                updatePreview()
                if flashNow and ns.playFlash then ns.playFlash() end
                return
            end
            local startHp = math.min(95, math.max(72, math.ceil(minPct + 18)))
            local afterFirst = math.max(12, math.min(math.floor(minPct - 6), math.floor(startHp - estPct + 0.5)))
            local phase
            preview.simScale = nil
            if t < 2.2 then preview.health = startHp; phase = 1
            elseif t < 3.0 then preview.health = startHp - (startHp - afterFirst) * ((t - 2.2) / 0.8); phase = 2
            elseif t < 5.8 then preview.health = afterFirst; phase = 3
            elseif t < 6.6 then preview.health = afterFirst - (afterFirst - 1) * ((t - 5.8) / 0.8); phase = 4
            else preview.health = 1; preview.simScale = 0; phase = 5 end
            preview.health = math.max(1, math.floor(preview.health + 0.5))
            updatePreview()
            if (phase == 2 or phase == 4) and lastPhase ~= phase and ns.playFlash then ns.playFlash() end
            lastPhase = phase
        end,
        finish = function()
            lastPhase, lastWave = nil, nil
            preview.simScale = nil
            if saved then preview.health, preview.spell = saved.health, saved.spell; saved = nil end
            updatePreview()
        end,
    })

    BIT.UI.PreviewHint(pane, "Same marker on mock frames; sample damage is illustrative. Raise target health to hide "
        .. "the kill icon. While in combat, the marker returns to your target.", SIDE)

    local sinceCheck = 0
    pane:SetScript("OnUpdate", function(_, elapsed)
        sinceCheck = sinceCheck + (elapsed or 0)
        if sinceCheck < 0.25 then return end
        sinceCheck = 0
        syncDisplayHost()
    end)
    pane:RegisterEvent("PLAYER_REGEN_DISABLED")
    pane:RegisterEvent("PLAYER_REGEN_ENABLED")
    pane:SetScript("OnEvent", function() syncDisplayHost() end)

    return {
        refresh = updatePreview,
        onShow = function()
            updatePreview()
            syncDisplayHost()
        end,
        onHide = function()
            if sim and sim.Stop then sim:Stop() end
            hostsSet = false
            releasePreview()
        end,
        stop = function() if sim and sim.Stop then sim:Stop() end end,
    }
end

local function renderPreview(sample, style)
    BIT.Style.ApplyText(sample.title, style, "text")
    BIT.Style.ApplyText(sample.label, style, "text")
end

---------------------------------------------------------------------------------------------
-- Hub metadata + Waker + Declarative Page & Options
---------------------------------------------------------------------------------------------

if BIT.RegisterTab then
    BIT.RegisterTab("CastPrediction", {
        title = "Cast prediction",
        summary = "The damage the spell you are casting should deal, drawn on enabled unit frames and the target's nameplate. Channels show estimated damage remaining until the channel ends. Crits, procs and resists cannot be predicted.",
        buildPreview = function(pane)
            local sample = CreateFrame("Frame", nil, pane)
            sample:SetSize(PREVIEW_WIDTH, 90)
            sample.title = sample:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            sample.title:SetPoint("TOPLEFT", 12, -8)
            sample.title:SetText(BIT.L("CastPrediction sample"))
            sample.label = sample:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            sample.label:SetPoint("TOPLEFT", 12, -34)
            sample.label:SetText(BIT.L("Frostbolt 410-450 (estimate)"))
            return sample
        end,
        previewRender = renderPreview,
        capabilities = { roles = { "text" }, shapes = false, geometry = false, border = false, font = true, scale = false, opacity = true },
    })
    BIT.tabWords.cast, BIT.tabWords.castpred = "CastPrediction", "CastPrediction"
end

if BIT.RegisterWaker then
    BIT.RegisterWaker("CastPrediction", function() ns.ensureDB() end)
end

ns.openOptions = function()
    if BIT.OpenSettings then BIT.OpenSettings("CastPrediction") end
end

if BIT.Art and type(BIT.Art.Subscribe) == "function" then
    BIT.Art.Subscribe(function() if panel then updatePreview() end end)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
    BIT.Presets.Subscribe(function() if panel then updatePreview() end end)
end

if Reg then
    local PID = "healthbars.cast"
    local function getK(k) return function() return db()[k] end end
    local function setK(k) return function(v) db()[k] = v; changed() end end
    local function colorSchool() return BIT.Looks.ColorList({ { id = "school", label = "Spell school" } }) end
    local function texList() return BIT.Looks.Textures() end

    local function markerOff() return not db().showMarker end
    local function framesOff() local s = db(); return not (s.showMarker or s.showKillIcon) end
    local function iconOff() return not db().showKillIcon end
    local function outlineOff() local s = db(); return not (s.showMarker and s.outlineStyle ~= "none") end
    local function textOff() local s = db(); return not (s.showMarker and s.showLabel) end
    local function platesOff() local s = db(); return not (s.showMarker and s.nameplateMode ~= "off") end
    local function plateOutlineOff() return platesOff() or db().plateOutlineStyle == "none" end
    local function plateIconOff()
        local s = db()
        return not (s.showMarker and s.showKillIcon and s.nameplateMode == "markerIcon")
    end
    local function finisherOff() return not db().finisherPreview end

    local RESET_KEYS = {
        "showTargetFrame", "showFocusFrame", "showPartyFrames", "showRaidFrames", "showNameplates", "nameplateMode",
        "targetOverMouseover", "showManaCost", "showMarker",
        "fillColor", "fillOpacity", "castTexture", "channelTexture", "outlineStyle", "outlineColor",
        "outlineOpacity", "pulseOutline", "particlesFx",
        "showKillIcon", "showKillSpellIcon", "killIcon", "killIconSize", "killIconPosition",
        "killIconOffsetX", "killIconOffsetY",
        "finisherTexture", "finisherColor", "finisherOpacity",
        "showLabel", "labelMode", "labelPosition", "labelSize", "labelColor",
        "plateFillColor", "plateFillOpacity", "plateOutlineStyle", "plateOutlineColor", "plateOutlineOpacity",
        "plateIconSize", "plateIconPosition", "plateIconOffsetX", "plateIconOffsetY",
        "estimate", "castOnly", "finisherPreview", "learn", "manualPower", "manualPowerValue", "useAuras", "useTalents",
        "talentForce", "auraForce",
    }

    local TALENT_CHOICES = {
        { id = "auto", label = "Auto (detect)" },
        { id = "off",  label = "Off" },
        { id = "max",  label = "Max rank" },
    }
    local AURA_CHOICES = {
        { id = "auto", label = "Auto (read)" },
        { id = "off",  label = "Off" },
    }

    Reg.RegisterPage({
        id = PID,
        groupId = "healthbars",
        title = "Cast & Channel Prediction",
        subtitle = "Predicted damage of your cast or channel in flight on target frames and nameplates, plus mana cost preview.",
        order = 2,
        moduleName = "CastPrediction",
        legacyTabName = "CastPrediction",
        tabWords = { "cast", "castpred", "castprediction" },
        previewBuilder = buildPreview,
        presets = {
            list = PRESETS,
            tooltip = "Applies Minimal, Classic, Juicy, Glass or Neon cast/channel bar styling to both target frames and nameplates.",
            apply = function(preset)
                local vals = (BIT.Presets and type(BIT.Presets.ModuleValues) == "function"
                    and BIT.Presets.ModuleValues(preset.id, "CastPrediction")) or preset.values
                for k, v in pairs(vals) do db()[k] = v end
                changed()
            end,
        },
        resetLabel = "Reset section",
        onReset = function()
            local defs = ns._defaults and ns._defaults() or {}
            local mapIcon = BIT.Art and type(BIT.Art.MapKillIcon) == "function" and BIT.Art.MapKillIcon or nil
            local style = mapIcon and BIT.Art.Get() or nil
            for _, k in ipairs(RESET_KEYS) do
                if k == "talentForce" or k == "auraForce" then
                    db()[k] = {}
                else
                    local val = defs[k]
                    if mapIcon and k == "killIcon" then val = mapIcon(val, style) end
                    db()[k] = val
                end
            end
            changed()
        end,
    })

    -- Section 1: Where to Show (grid2 + nameplate mode)
    Reg.RegisterSection({
        id = "where", pageId = PID, title = "Where to Show", order = 1, layout = "grid2",
        keywords = { "cast", "channel", "target", "focus", "party", "raid", "nameplate", "mana cost", "mouseover" },
    })
    Reg.RegisterOptions({
        { id = "castpred.showMarker", pageId = PID, sectionId = "where", type = "checkbox", label = "Show the marker",
          tooltip = "The predicted damage, drawn across enabled health bars while a cast is in flight.",
          keywords = { "cast", "marker", "enable" }, get = getK("showMarker"), set = setK("showMarker") },
        { id = "castpred.showTargetFrame", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on target frame",
          disabled = framesOff, tooltip = "Show the prediction on the Blizzard or configured target frame.",
          keywords = { "target", "frame" }, get = getK("showTargetFrame"), set = setK("showTargetFrame") },
        { id = "castpred.showFocusFrame", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on focus frame",
          disabled = framesOff, tooltip = "Also show the prediction on the focus frame when it represents the cast's target.",
          keywords = { "focus", "frame" }, get = getK("showFocusFrame"), set = setK("showFocusFrame") },
        { id = "castpred.showPartyFrames", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on party frames",
          disabled = framesOff, tooltip = "Show the prediction only if a party frame represents the cast's recipient. Ordinary damage casts target enemies, not party members.",
          keywords = { "party", "frames" }, get = getK("showPartyFrames"), set = setK("showPartyFrames") },
        { id = "castpred.showRaidFrames", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on raid frames",
          disabled = framesOff, tooltip = "Show the prediction only if a raid frame represents the cast's recipient. Ordinary damage casts target enemies, not raid members.",
          keywords = { "raid", "frames" }, get = getK("showRaidFrames"), set = setK("showRaidFrames") },
        { id = "castpred.showManaCost", pageId = PID, sectionId = "where", type = "checkbox", label = "Show mana cost on your mana bar",
          tooltip = isRetail()
            and "While you cast a spell with a cast time, marks its estimated mana cost on your mana bar."
            or "While you cast a spell with a cast time, marks its estimated cost to the right of your remaining mana. This illustrates mana already spent, not another deduction.",
          keywords = { "mana", "mana bar", "cost", "resource" }, get = getK("showManaCost"), set = setK("showManaCost") },
        { id = "castpred.targetOverMouseover", pageId = PID, sectionId = "where", type = "checkbox", label = "Target beats mouseover",
          tooltip = "For packs of mobs with the same name. With the mouse over a second mob of the pack, the addon can't tell which of the two your spell goes to and hides the prediction. With this on, your target (or focus, or the soft target when nothing is targeted) wins over the mob under the mouse. (If you cast with @mouseover macros, the prediction could then show on the wrong mob.)",
          keywords = { "mouseover", "target", "macro" }, get = getK("targetOverMouseover"), set = setK("targetOverMouseover") },
        { id = "castpred.nameplateMode", pageId = PID, sectionId = "where", type = "dropdown", label = "Show on nameplates",
          disabled = markerOff,
          options = {
              { id = "off", label = "Off" },
              { id = "marker", label = "Marker only" },
              { id = "markerIcon", label = "Marker and kill icon" },
          },
          tooltip = "The target's own plate gets the same marker, with its own colors on the Nameplates tab; enemy bars are red.",
          keywords = { "nameplate", "plates", "kill icon" }, get = getK("nameplateMode"), set = setK("nameplateMode") },
    })

    -- Section 2: Casts, Channels & Outline
    Reg.RegisterSection({
        id = "marker", pageId = PID, title = "Casts, Channels & Outline", order = 2,
        note = "The marker covers health backwards from the current HP edge. At 60/100 HP, 20 damage covers 60 down to 40. Overkill is clipped inside the bar.",
        keywords = { "cast", "channel", "fill", "color", "opacity", "texture", "outline", "pulse", "particles" },
    })
    Reg.RegisterOptions({
        { id = "castpred.fillColor", pageId = PID, sectionId = "marker", type = "color", label = "Fill color",
          disabled = markerOff, options = colorSchool, tooltip = "Only your own cast is ever drawn on the bar.",
          keywords = { "color", "school", "cast" }, get = getK("fillColor"), set = setK("fillColor") },
        { id = "castpred.fillOpacity", pageId = PID, sectionId = "marker", type = "slider", label = "Fill opacity",
          disabled = markerOff, min = 0, max = 100, step = 5, suffix = "%",
          tooltip = "How strongly the fill covers the health bar.", keywords = { "opacity", "alpha" },
          get = getK("fillOpacity"), set = setK("fillOpacity") },
        { id = "castpred.castTexture", pageId = PID, sectionId = "marker", type = "dropdown", label = "Cast fill style",
          disabled = markerOff, options = texList,
          tooltip = "The fill of a cast in flight. Patterns, glass and bevel shadings, Blizzard's bar textures and every texture LibSharedMedia knows (ElvUI, Details, ...) are in the list; the fill color tints them.",
          keywords = { "cast", "texture", "fill" }, get = getK("castTexture"), set = setK("castTexture") },
        { id = "castpred.channelTexture", pageId = PID, sectionId = "marker", type = "dropdown", label = "Channel fill style",
          disabled = markerOff, options = texList,
          tooltip = "The fill of a channel (the damage that remains): a pattern shows it is a channel, not a single hit.",
          keywords = { "channel", "texture", "arcane missiles", "mind flay" }, get = getK("channelTexture"), set = setK("channelTexture") },
        { id = "castpred.outlineStyle", pageId = PID, sectionId = "marker", type = "dropdown", label = "Outline",
          disabled = markerOff, options = { { id = "solid", label = "Solid" }, { id = "none", label = "None" } },
          tooltip = "A hairline around the marker; it can pulse while the cast is in flight.",
          keywords = { "outline", "border" }, get = getK("outlineStyle"), set = setK("outlineStyle") },
        { id = "castpred.outlineColor", pageId = PID, sectionId = "marker", type = "color", indent = 1, label = "Outline color",
          disabled = outlineOff, keywords = { "outline", "color" }, get = getK("outlineColor"), set = setK("outlineColor") },
        { id = "castpred.outlineOpacity", pageId = PID, sectionId = "marker", type = "slider", indent = 1, label = "Outline opacity",
          disabled = outlineOff, min = 0, max = 100, step = 5, suffix = "%", keywords = { "outline", "opacity" },
          get = getK("outlineOpacity"), set = setK("outlineOpacity") },
        { id = "castpred.pulseOutline", pageId = PID, sectionId = "marker", type = "checkbox", indent = 1, label = "Pulse the outline",
          disabled = outlineOff, tooltip = "A soft breathing of the outline while the cast is in flight.",
          keywords = { "pulse", "outline", "animation" }, get = getK("pulseOutline"), set = setK("pulseOutline") },
        { id = "castpred.particlesFx", pageId = PID, sectionId = "marker", type = "checkbox", label = "School particles",
          disabled = function() local s = db(); return not (s.showMarker and (s.showTargetFrame ~= false or s.showFocusFrame ~= false or s.nameplateMode ~= "off")) end,
          tooltip = "Emits lightweight school particles (fire embers, frost crystals, shadow wisps, arcane sparks) on target, focus and nameplate cast markers.",
          keywords = { "particles", "embers", "frost", "shadow", "fx" }, get = getK("particlesFx"), set = setK("particlesFx") },
    })

    -- Section 3: Kill Icon
    Reg.RegisterSection({
        id = "kill_icon", pageId = PID, title = "Kill Icon", order = 3,
        note = "When DoTs already finish the target and DoTs' kill icon is active, CastPrediction's kill icon automatically hides so the two never overlap.",
        keywords = { "kill", "skull", "spell icon", "lethal", "size", "position", "offset" },
    })
    Reg.RegisterOptions({
        { id = "castpred.showKillIcon", pageId = PID, sectionId = "kill_icon", type = "checkbox", label = "Show kill icon",
          tooltip = "An icon when even the lowest end of the cast's range would finish the target. With secret health, native clipping can reveal part of the icon shortly before lethal.",
          keywords = { "kill", "skull", "lethal" }, get = getK("showKillIcon"), set = setK("showKillIcon") },
        { id = "castpred.showKillSpellIcon", pageId = PID, sectionId = "kill_icon", type = "checkbox", indent = 1, label = "Show killing spell icon",
          disabled = iconOff,
          tooltip = "Enabled by default. When a cast or finisher would kill, show its spell icon instead of the generic kill icon. The finisher preview uses the icon for the finisher that would kill.",
          keywords = { "spell icon", "killing spell", "finisher" }, get = getK("showKillSpellIcon"), set = setK("showKillSpellIcon") },
        { id = "castpred.killIcon", pageId = PID, sectionId = "kill_icon", type = "dropdown", indent = 1, label = "Fallback kill icon",
          disabled = iconOff, options = function() return BIT.Looks.KillIcons() end,
          tooltip = "Shown when the spell icon option is off or that spell's icon is unavailable.",
          keywords = { "fallback", "skull", "icon" }, get = getK("killIcon"), set = setK("killIcon") },
        { id = "castpred.killIconSize", pageId = PID, sectionId = "kill_icon", type = "slider", indent = 1, label = "Kill icon size",
          disabled = iconOff, min = 12, max = 128, step = 1, keywords = { "size", "kill icon" },
          get = getK("killIconSize"), set = setK("killIconSize") },
        { id = "castpred.killIconPosition", pageId = PID, sectionId = "kill_icon", type = "dropdown", indent = 1, label = "Kill icon position",
          disabled = iconOff,
          options = {
              { id = "portrait", label = "Portrait" },
              { id = "left", label = "Left of the bar" },
              { id = "right", label = "Right of the bar" },
              { id = "above", label = "Above the bar" },
              { id = "below", label = "Below the bar" },
          },
          keywords = { "position", "portrait" }, get = getK("killIconPosition"), set = setK("killIconPosition") },
        { id = "castpred.killIconOffsetX", pageId = PID, sectionId = "kill_icon", type = "slider", indent = 1, label = "Icon horizontal offset",
          disabled = iconOff, min = -120, max = 120, step = 1,
          tooltip = "Pixels right (+) or left (-) of the chosen position.", keywords = { "offset", "x" },
          get = getK("killIconOffsetX"), set = setK("killIconOffsetX") },
        { id = "castpred.killIconOffsetY", pageId = PID, sectionId = "kill_icon", type = "slider", indent = 1, label = "Icon vertical offset",
          disabled = iconOff, min = -120, max = 120, step = 1,
          tooltip = "Pixels up (+) or down (-) from the chosen position.", keywords = { "offset", "y" },
          get = getK("killIconOffsetY"), set = setK("killIconOffsetY") },
    })

    -- Section 4: Text Labels
    Reg.RegisterSection({
        id = "text", pageId = PID, title = "Text Labels", order = 4,
        keywords = { "text", "label", "damage", "range", "percent", "per cost", "dpm", "efficiency" },
    })
    Reg.RegisterOptions({
        { id = "castpred.showLabel", pageId = PID, sectionId = "text", type = "checkbox", label = "Show text",
          disabled = markerOff, tooltip = "The spell name and the number, at the spot picked below.",
          keywords = { "text", "label", "number" }, get = getK("showLabel"), set = setK("showLabel") },
        { id = "castpred.labelMode", pageId = PID, sectionId = "text", type = "dropdown", indent = 1, label = "Text shows",
          disabled = textOff,
          options = {
              { id = "amount", label = "Damage" },
              { id = "range", label = "Damage range" },
              { id = "percent", label = "Percent of the target's health" },
              { id = "percost", label = "Damage per cost (higher is better)" },
          },
          tooltip = "Damage is the single estimate picked on the Prediction tab; the range shows both ends; the percent needs a readable target health (out of combat in Forever); per cost divides the estimate by the spell's mana, rage, focus or energy cost.",
          keywords = { "mana", "efficiency", "dpm", "per cost", "percent", "range" },
          get = getK("labelMode"), set = setK("labelMode") },
        { id = "castpred.labelPosition", pageId = PID, sectionId = "text", type = "dropdown", indent = 1, label = "Text position",
          disabled = textOff,
          options = {
              { id = "left", label = "Left of the bar" },
              { id = "center", label = "Centered on the bar" },
              { id = "right", label = "Inside the bar, right end" },
          },
          keywords = { "position", "text" }, get = getK("labelPosition"), set = setK("labelPosition") },
        { id = "castpred.labelSize", pageId = PID, sectionId = "text", type = "slider", indent = 1, label = "Text size",
          disabled = textOff, min = 8, max = 20, step = 1, keywords = { "size", "font" },
          get = getK("labelSize"), set = setK("labelSize") },
        { id = "castpred.labelColor", pageId = PID, sectionId = "text", type = "color", indent = 1, label = "Text color",
          disabled = textOff, keywords = { "color", "text" }, get = getK("labelColor"), set = setK("labelColor") },
    })

    -- Section 5: Nameplates & Finisher Preview (collapsible)
    Reg.RegisterSection({
        id = "nameplates", pageId = PID, title = "Nameplates & Finisher Preview", order = 5,
        collapsible = true, collapsedByDefault = true,
        keywords = { "nameplate", "plate", "finisher", "eviscerate", "ferocious bite", "combo" },
    })
    Reg.RegisterOptions({
        { id = "castpred.plateFillColor", pageId = PID, sectionId = "nameplates", type = "color", label = "Fill color",
          disabled = platesOff, options = colorSchool, keywords = { "nameplate", "fill color" },
          get = getK("plateFillColor"), set = setK("plateFillColor") },
        { id = "castpred.plateFillOpacity", pageId = PID, sectionId = "nameplates", type = "slider", label = "Fill opacity",
          disabled = platesOff, min = 0, max = 100, step = 5, suffix = "%", keywords = { "nameplate", "opacity" },
          get = getK("plateFillOpacity"), set = setK("plateFillOpacity") },
        { id = "castpred.plateOutlineStyle", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "Outline",
          disabled = platesOff, options = { { id = "solid", label = "Solid" }, { id = "none", label = "None" } },
          keywords = { "nameplate", "outline" }, get = getK("plateOutlineStyle"), set = setK("plateOutlineStyle") },
        { id = "castpred.plateOutlineColor", pageId = PID, sectionId = "nameplates", type = "color", indent = 1, label = "Outline color",
          disabled = plateOutlineOff, keywords = { "nameplate", "outline color" },
          get = getK("plateOutlineColor"), set = setK("plateOutlineColor") },
        { id = "castpred.plateOutlineOpacity", pageId = PID, sectionId = "nameplates", type = "slider", indent = 1, label = "Outline opacity",
          disabled = plateOutlineOff, min = 0, max = 100, step = 5, suffix = "%", keywords = { "nameplate", "outline opacity" },
          get = getK("plateOutlineOpacity"), set = setK("plateOutlineOpacity") },
        { id = "castpred.plateIconSize", pageId = PID, sectionId = "nameplates", type = "slider", label = "Kill icon size",
          disabled = plateIconOff, min = 12, max = 128, step = 1, keywords = { "nameplate", "kill icon", "size" },
          get = getK("plateIconSize"), set = setK("plateIconSize") },
        { id = "castpred.plateIconPosition", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "Kill icon position",
          disabled = plateIconOff,
          options = {
              { id = "left", label = "Left of the bar" },
              { id = "right", label = "Right of the bar" },
              { id = "above", label = "Above the bar" },
              { id = "below", label = "Below the bar" },
          },
          keywords = { "nameplate", "kill icon", "position" }, get = getK("plateIconPosition"), set = setK("plateIconPosition") },
        { id = "castpred.plateIconOffsetX", pageId = PID, sectionId = "nameplates", type = "slider", label = "Icon horizontal offset",
          disabled = plateIconOff, min = -180, max = 180, step = 1, tooltip = "Pixels right (+) or left (-) of the chosen position.",
          keywords = { "nameplate", "offset", "x" }, get = getK("plateIconOffsetX"), set = setK("plateIconOffsetX") },
        { id = "castpred.plateIconOffsetY", pageId = PID, sectionId = "nameplates", type = "slider", label = "Icon vertical offset",
          disabled = plateIconOff, min = -120, max = 120, step = 1, tooltip = "Pixels up (+) or down (-) from the chosen position.",
          keywords = { "nameplate", "offset", "y" }, get = getK("plateIconOffsetY"), set = setK("plateIconOffsetY") },
        { id = "castpred.finisherTexture", pageId = PID, sectionId = "nameplates", type = "dropdown", label = "Preview fill style",
          disabled = finisherOff, options = texList,
          tooltip = "The fill of the finisher preview (Prediction tab), so it never reads as a real cast.",
          keywords = { "finisher", "texture", "combo" }, get = getK("finisherTexture"), set = setK("finisherTexture") },
        { id = "castpred.finisherColor", pageId = PID, sectionId = "nameplates", type = "color", label = "Preview fill color",
          disabled = finisherOff, options = colorSchool,
          tooltip = "Spell school, one of the colors, or a custom color from the picker. A fill style from the Colorful group (the default, Flame) has colors of its own and ignores this color; only its opacity applies.",
          keywords = { "finisher", "color" }, get = getK("finisherColor"), set = setK("finisherColor") },
        { id = "castpred.finisherOpacity", pageId = PID, sectionId = "nameplates", type = "slider", label = "Preview fill opacity",
          disabled = finisherOff, min = 0, max = 100, step = 5, suffix = "%",
          keywords = { "finisher", "opacity" }, get = getK("finisherOpacity"), set = setK("finisherOpacity") },
    })

    -- Section 6: Advanced Prediction, Talents & Auras
    Reg.RegisterSection({
        id = "prediction", pageId = PID, title = "Advanced: Prediction, Talents & Auras", order = 6,
        advanced = true,
        note = function()
            local retail = isRetail()
            local baked = statsInDescription() and not retail
            if retail then
                return BIT.L("The estimate is the description's own damage range: Retail descriptions already hold spell power, talents and your buffs. Critical strikes roll about double, so a crit can outrun the marker: the prediction is an honest estimate, never a promise. /upt castpred talents and /upt castpred auras print what the client answers.")
            elseif baked then
                return BIT.L("The estimate starts from the description's damage range (which on Forever already holds spell power and static talents), with target-dependent/weapon talents and readable auras applied on top. Critical strikes roll about double, so a crit can outrun the marker: the prediction is an honest estimate, never a promise. /upt castpred talents and /upt castpred auras print what the client answers.")
            end
            return BIT.L("The estimate is the description's own damage range plus your spell power through the spell's coefficient, the detected passive talents and the readable auras. Critical strikes roll about double, so a crit can outrun the marker: the prediction is an honest estimate, never a promise. /upt castpred talents and /upt castpred auras print what the client answers.")
        end,
        literalNote = true,
        keywords = { "estimate", "cast only", "finisher", "learn", "spell power", "talents", "auras", "arcane power", "scorch", "curse" },
        dynamicOptions = function()
            local dyn = {}
            local retail = isRetail()
            local bakedIn = statsInDescription() and not retail
            local pClass = ns.Talents and ns.Talents.PlayerClass and ns.Talents.PlayerClass() or nil
            if not retail and ns.Talents and ns.Talents.LIST then
                for i, entry in ipairs(ns.Talents.LIST) do
                    local staticBaked = bakedIn and not entry.dotCount and not entry.spells and not entry.spellIds and not entry.auraOnly
                    if entry.class == pClass and not staticBaked then
                        local e = entry
                        dyn[#dyn + 1] = {
                            id = "castpred.talent." .. e.key,
                            order = 100 + i,
                            type = "dropdown",
                            label = e.en,
                            literal = true,
                            options = TALENT_CHOICES,
                            tooltip = "Auto reads the talent's rank from the client's talent tree (C_Traits). Off skips it; Max rank applies it without asking. Static talent multipliers are in Forever's and Retail's descriptions.",
                            keywords = { "talent", e.en, e.key },
                            get = function()
                                local f = db().talentForce
                                return (f and f[e.key]) or "auto"
                            end,
                            set = function(id)
                                db().talentForce = db().talentForce or {}
                                db().talentForce[e.key] = (id ~= "auto") and id or nil
                                changed()
                            end,
                        }
                    end
                end
            end
            if ns.Auras and ns.Auras.LIST then
                for i, entry in ipairs(ns.Auras.LIST) do
                    if (entry.class == nil or entry.class == pClass) and not entry.verify and ns.Auras.AppliesHere(entry) then
                        local e = entry
                        dyn[#dyn + 1] = {
                            id = "castpred.aura." .. e.key,
                            order = 200 + i,
                            type = "dropdown",
                            indent = 1,
                            label = string.format("%s (%s)", e.en, e.unit),
                            literal = true,
                            options = AURA_CHOICES,
                            disabled = function() return not db().useAuras end,
                            tooltip = "Auto applies this while the client shows it. WoW: Forever hides auras in combat, so there it only ever applies out of combat; the hit calibration carries the rest. /upt castpred auras prints what is readable right now.",
                            keywords = { "aura", "buff", "debuff", e.en, e.key },
                            get = function()
                                local f = db().auraForce
                                return (f and f[e.key]) or "auto"
                            end,
                            set = function(id)
                                db().auraForce = db().auraForce or {}
                                db().auraForce[e.key] = (id ~= "auto") and id or nil
                                changed()
                            end,
                        }
                    end
                end
            end
            return dyn
        end,
    })
    Reg.RegisterOptions({
        { id = "castpred.estimate", pageId = PID, sectionId = "prediction", order = 1, type = "dropdown", label = "The marker shows",
          options = {
              { id = "average", label = "Average of the range" },
              { id = "min", label = "Lowest of the range" },
              { id = "max", label = "Highest of the range" },
          },
          tooltip = "The expected damage the description gives (plus spell power through coefficients on Classic Era only).",
          keywords = { "estimate", "average", "min", "max", "range" }, get = getK("estimate"), set = setK("estimate") },
        { id = "castpred.castOnly", pageId = PID, sectionId = "prediction", order = 2, type = "checkbox", label = "Only cast spells",
          tooltip = "Show casts and channels. Instant spells are hidden unless this option is switched off.",
          keywords = { "instant", "cast only", "channel" }, get = getK("castOnly"), set = setK("castOnly") },
        { id = "castpred.finisherPreview", pageId = PID, sectionId = "prediction", order = 3, type = "checkbox", label = "Finisher preview",
          tooltip = "Rogues and druids: while your target has combo points, show on its health bar and plate what your strongest damage finisher on the action bars (Eviscerate, Ferocious Bite, a rune's Between the Eyes) would deal at that count. On Forever the description's numbers leave out attack power, so the real hit is at least this much. Damage-over-time finishers (Rupture, Rip) and combo point builders are not shown. Needs SpellDamageInfo.",
          keywords = { "finisher", "eviscerate", "ferocious bite", "combo points", "rogue", "druid" },
          get = getK("finisherPreview"), set = setK("finisherPreview") },
        { id = "castpred.learn", pageId = PID, sectionId = "prediction", order = 4, type = "checkbox", label = "Learn from hits",
          tooltip = "Every non-crit hit that matches the cast bends the estimate toward what you actually deal. On Retail the description already holds your spell power, so only physical hits are learned there: the target's armor takes a share off them that the description does not say.",
          keywords = { "learn", "calibration", "armor", "hits" }, get = getK("learn"), set = setK("learn") },
        { id = "castpred.manualPower", pageId = PID, sectionId = "prediction", order = 5, type = "checkbox", label = "Manual spell power",
          disabled = function() return statsInDescription() end,
          tooltip = "Classic Era only (Forever and Retail descriptions already include your spell power): use your own number instead of the client's reading, for testing or when the client hides it.",
          keywords = { "manual", "spell power", "classic era" }, get = getK("manualPower"), set = setK("manualPower") },
        { id = "castpred.manualPowerValue", pageId = PID, sectionId = "prediction", order = 6, type = "slider", indent = 1, label = "Spell power",
          min = 0, max = 1200, step = 10,
          disabled = function() return statsInDescription() or not db().manualPower end,
          tooltip = "Applied through the spell's own coefficient (Classic Era only).",
          keywords = { "spell power", "value" }, get = getK("manualPowerValue"), set = setK("manualPowerValue") },
        { id = "castpred.resetLearned", pageId = PID, sectionId = "prediction", order = 7, type = "button", label = "Learned factors",
          buttonText = "Reset", tooltip = "Forget what earlier hits taught the estimate.",
          keywords = { "forget", "reset", "learned" },
          onClick = function() if ns.resetLearned then ns.resetLearned() end; changed() end },
        { id = "castpred.useAuras", pageId = PID, sectionId = "prediction", order = 199, type = "checkbox", label = "Include auras",
          disabled = function() return not hasApplicableAuras() end,
          tooltip = isRetail()
            and "Debuffs on the target that the description does not hold."
            or "Buffs on you and debuffs on the target that the description does not hold: Arcane Power, Power Infusion, Improved Scorch, Curse of the Elements.",
          keywords = { "auras", "buffs", "debuffs", "arcane power", "curse of the elements" },
          get = getK("useAuras"), set = setK("useAuras") },
    })
end
