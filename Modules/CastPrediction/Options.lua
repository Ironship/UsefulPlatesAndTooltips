-- UsefulPlatesAndTooltips module CastPrediction: the settings tab (/upt castpred) with a live
-- preview. The window's left column holds the preview: the module's real marker drawn on mock
-- frames (Core/Preview.lua) and fed plain numbers, the same way DoTInfo's preview does; the right
-- column holds the settings, split into sub-tabs.
local _, BIT = ...

local ns = BIT.Module("CastPrediction")

local WINDOW_WIDTH, WINDOW_HEIGHT = 840, 560
local PREVIEW_WIDTH = 290
local ROW_HEIGHT = 26
local SIDE = 12
local HEALTH_SCALE = 10 -- the mock bars are 0..100; the marker works on a 0..1000 health scale

local window
local areas
local tabButtons
local controls = {}
local panel
local hostsSet = false
local preview = { health = 35, spell = 3 } -- TRY IT: a lethal Shadow Bolt by default, never settings

-- The sample casts the preview walks through, in the order of the button.
local SAMPLE_SPELLS = {
    { name = "Frostbolt",      spellID = 116,   min = 410, max = 450, school = 16, cost = 100 },
    { name = "Fireball",       spellID = 133,   min = 600, max = 760, school = 4, cost = 140 },
    { name = "Shadow Bolt",    spellID = 686,   min = 480, max = 540, school = 32, cost = 130 },
    { name = "Lightning Bolt", spellID = 403,   min = 430, max = 490, school = 8, cost = 105 },
    { name = "Pyroblast",      spellID = 11366, min = 780, max = 980, school = 4, cost = 170 },
    { name = "Aimed Shot",     spellID = 19434, min = 380, max = 440, school = 1, cost = 120 },
    { name = "Arcane Missiles (channel)", spellID = 5143, min = 280, max = 320, school = 64, cost = 85, channel = true },
    { name = "Eviscerate",     spellID = 2098,  min = 410, max = 500, school = 1, cost = 35, costType = 3, preview = true },
    { name = "Ferocious Bite", spellID = 22568, min = 520, max = 640, school = 1, cost = 35, costType = 3, preview = true },
}

local function db() return ns._settings() end

local function currentSpell()
    return SAMPLE_SPELLS[preview.spell] or SAMPLE_SPELLS[1]
end

-- The sample's range uses the selected estimate against a mock target on a 0..1000 scale.
local function previewState()
    local spell = currentSpell()
    local health = preview.health * HEALTH_SCALE
    local estimate = db().estimate
    local scale = preview.simScale
    local sMin = scale and math.floor(spell.min * scale + 0.5) or spell.min
    local sMax = scale and math.floor(spell.max * scale + 0.5) or spell.max
    return {
        name = spell.name,
        spellID = spell.spellID,
        min = sMin,
        max = sMax,
        value = estimate == "min" and sMin or estimate == "max" and sMax
            or (sMin + sMax) / 2,
        school = spell.school,
        channel = spell.channel,
        preview = spell.preview,
        health = health,
        maxHealth = 100 * HEALTH_SCALE,
        -- the sample's own cost, so the "per cost" label reads the same on any client
        cost = spell.cost,
        costType = spell.costType,
    }
end

local function refreshControls()
    for _, control in ipairs(controls) do
        if control.Refresh then control:Refresh() end
    end
end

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
    ns.InvalidateView()
    refreshControls()
    updatePreview()
end

local function releasePreview()
    ns.setPreviewState(nil)
    ns.setDisplayHost(nil)
    ns.setPlatePreview(nil)
end

-- The preview takes the display over out of combat; in combat the real target keeps it, exactly
-- like DoTInfo's preview.
local function syncDisplayHost()
    if not (panel and window and window:IsVisible()) then return end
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

---------------------------------------------------------------------------------------------
-- Row builders: the core's own widgets, placed in a column
---------------------------------------------------------------------------------------------

local tabKeys -- the settings keys of the sub-tab being built, for its "Reset this tab"
local function note(key)
    if tabKeys and key then tabKeys[#tabKeys + 1] = key end
end

-- The rows are the shared ones (Core/LookRows.lua), the same widgets, geometry and wording in every module.
local function place(row, y, height)
    table.insert(controls, row)
    return BIT.UI.PlaceRow(row, y, row.standard and row:GetHeight() or height or ROW_HEIGHT)
end

-- Which rows only mean something while another switch is on: they dim (and ignore the mouse) otherwise, by setting key.
local function markerOn(s) return s.showMarker end
local function unitMarkerOn(s)
    return s.showMarker and (s.showTargetFrame ~= false or s.showFocusFrame ~= false or s.nameplateMode ~= "off")
end
-- the kill icon on the unit frames needs the frame switch too (Core.lua: no showTargetFrame, nothing is drawn), so these stay
-- live while either the marker or the kill icon is on
local function framesOn(s) return s.showMarker or s.showKillIcon end
local function iconOn(s) return s.showKillIcon end
local function outlineOn(s) return s.showMarker and s.outlineStyle ~= "none" end
local function textOn(s) return s.showMarker and s.showLabel end
local function platesOn(s) return s.showMarker and s.nameplateMode ~= "off" end
local function plateOutlineOn(s) return platesOn(s) and s.plateOutlineStyle ~= "none" end
-- the kill icon on the target frame is independent of the marker, the one on a nameplate is not (Core.lua)
local function plateIconOn(s) return s.showMarker and s.showKillIcon and s.nameplateMode == "markerIcon" end
local function finisherOn(s) return s.finisherPreview end
local function notRetail() return not (ns.Talents and ns.Talents.IsRetail and ns.Talents.IsRetail()) end
local function statsInDescription()
    if type(BIT.DescriptionHasStats) == "function" then return BIT.DescriptionHasStats() end
    if ns.DescriptionHasStats then return ns.DescriptionHasStats() and true or false end
    return not notRetail()
end
local function hasApplicableAuras()
    if not (ns.Auras and ns.Auras.LIST and type(ns.Auras.AppliesHere) == "function") then return false end
    local playerClass = ns.Talents and ns.Talents.PlayerClass and ns.Talents.PlayerClass() or nil
    for _, entry in ipairs(ns.Auras.LIST) do
        if (entry.class == nil or entry.class == playerClass) and not entry.verify and ns.Auras.AppliesHere(entry) then
            return true
        end
    end
    return false
end
local WHEN = {
    showTargetFrame = framesOn, showFocusFrame = framesOn, showPartyFrames = framesOn, showRaidFrames = framesOn,
    nameplateMode = markerOn,
    fillColor = markerOn, fillOpacity = markerOn, castTexture = markerOn, channelTexture = markerOn, outlineStyle = markerOn,
    outlineColor = outlineOn, outlineOpacity = outlineOn, pulseOutline = outlineOn,
    particlesFx = unitMarkerOn,
    showKillSpellIcon = iconOn, killIcon = iconOn, killIconSize = iconOn, killIconPosition = iconOn,
    killIconOffsetX = iconOn, killIconOffsetY = iconOn,
    showLabel = markerOn, labelMode = textOn, labelPosition = textOn, labelSize = textOn, labelColor = textOn,
    plateFillColor = platesOn, plateFillOpacity = platesOn, plateOutlineStyle = platesOn,
    plateOutlineColor = plateOutlineOn, plateOutlineOpacity = plateOutlineOn,
    plateIconSize = plateIconOn, plateIconPosition = plateIconOn, plateIconOffsetX = plateIconOn, plateIconOffsetY = plateIconOn,
    finisherTexture = finisherOn, finisherColor = finisherOn, finisherOpacity = finisherOn,
    manualPower = function() return not statsInDescription() end,
    manualPowerValue = function(s) return not statsInDescription() and s.manualPower end,
    useAuras = hasApplicableAuras,
}

local function checkRow(parent, labelText, key, tooltip)
    note(key)
    return BIT.Looks.Rows.Check(parent, labelText, function() return db()[key] end, function(value)
        db()[key] = value
        changed()
    end, { tooltip = tooltip, settings = db, enabledIf = WHEN[key] })
end

local function sliderRow(parent, labelText, key, min, max, step, format, tooltip)
    note(key)
    local opts = { tooltip = tooltip, settings = db, enabledIf = WHEN[key] }
    if type(format) == "function" then opts.display = format elseif key:find("Opacity$") then opts.suffix = "%" end
    return BIT.Looks.Rows.Slider(parent, labelText, min, max, step, function() return db()[key] end, function(value)
        db()[key] = value
        changed()
    end, opts)
end

-- A drop-down for colours (with a custom colour), textures, icons and plain lists alike.
local function choiceRow(parent, labelText, key, list, tooltip)
    note(key)
    return BIT.Looks.Rows.Choice(parent, labelText, list, function() return db()[key] end, function(id)
        db()[key] = id
        changed()
    end, { tooltip = tooltip, settings = db, enabledIf = WHEN[key] })
end

local function buttonRow(parent, labelText, buttonText, onClick, tooltip)
    return BIT.Looks.Rows.Button(parent, labelText, buttonText, function()
        onClick()
        changed()
    end, { tooltip = tooltip, settings = db })
end

-- A drop-down over a table of choices; get/set work on any value (Auto is the absence of a value).
local function forceRow(parent, labelText, choices, get, set, tooltip, enabledIf)
    return BIT.Looks.Rows.Choice(parent, labelText, choices, function() return get() or "auto" end, function(id)
        set(id ~= "auto" and id or nil)
        changed()
    end, { tooltip = tooltip, settings = db, enabledIf = enabledIf })
end

-- One curated talent of the player's class: Auto (the client's tree answers) / Off / Max rank.
-- The force lives in settings.talentForce[key]; Auto is the absence of a value.
local TALENT_CHOICES = {
    { id = "auto", label = "Auto (detect)" },
    { id = "off",  label = "Off" },
    { id = "max",  label = "Max rank" },
}
local function talentForceRow(parent, entry, tooltip)
    note("talentForce")
    return forceRow(parent, entry.en, TALENT_CHOICES,
        function()
            local force = db().talentForce
            return force and force[entry.key] or nil
        end,
        function(value)
            db().talentForce = db().talentForce or {}
            db().talentForce[entry.key] = value
        end, tooltip)
end

-- One curated aura: Auto (read it when the client shows it) / Off.
local AURA_CHOICES = {
    { id = "auto", label = "Auto (read)" },
    { id = "off",  label = "Off" },
}
local function auraForceRow(parent, entry, tooltip)
    note("auraForce")
    return forceRow(parent, string.format("%s (%s)", entry.en, entry.unit), AURA_CHOICES,
        function()
            local force = db().auraForce
            return force and force[entry.key] or nil
        end,
        function(value)
            db().auraForce = db().auraForce or {}
            db().auraForce[entry.key] = value
        end, tooltip, function(s) return s.useAuras end)
end

local section = BIT.UI.PlaceSection
local noteRow = BIT.UI.PlaceNote

local function colorList(school)
    return BIT.Looks.ColorList(school and { { id = "school", label = "Spell school" } } or nil)
end

local function textureList()
    return BIT.Looks.Textures()
end

---------------------------------------------------------------------------------------------
-- The sub-tabs of the right column
---------------------------------------------------------------------------------------------

local function buildMarkerTab(parent)
    local y = section(parent, 0, "SHOW ON")
    y = place(checkRow(parent, "Show on target frame", "showTargetFrame",
        "Show the prediction on the Blizzard or configured target frame."), y)
    y = place(checkRow(parent, "Show on focus frame", "showFocusFrame",
        "Also show the prediction on the focus frame when it represents the cast's target."), y)
    y = place(checkRow(parent, "Show on party frames", "showPartyFrames",
        "Show the prediction only if a party frame represents the cast's recipient. Ordinary damage casts target enemies, not party members."), y)
    y = place(checkRow(parent, "Show on raid frames", "showRaidFrames",
        "Show the prediction only if a raid frame represents the cast's recipient. Ordinary damage casts target enemies, not raid members."), y)
    y = place(choiceRow(parent, "Show on nameplates", "nameplateMode", {
        { id = "off", label = "Off" },
        { id = "marker", label = "Marker only" },
        { id = "markerIcon", label = "Marker and kill icon" },
    }, "The target's own plate gets the same marker, with its own colors on the Nameplates tab; enemy bars are red."), y)
    y = section(parent, y, "BEHAVIOR")
    y = place(checkRow(parent, "Target beats mouseover", "targetOverMouseover",
        "For packs of mobs with the same name. With the mouse over a second mob of the pack, the addon "
        .. "can't tell which of the two your spell goes to and hides the prediction. With this on, your target "
        .. "(or focus, or the soft target when nothing is targeted) wins over the mob under the mouse. (If you cast with @mouseover macros, "
        .. "the prediction could then show on the wrong mob.)"), y)
    local retail = ns.Talents and ns.Talents.IsRetail and ns.Talents.IsRetail()
    y = section(parent, y, "MANA COST")
    y = place(checkRow(parent, "Show mana cost on your mana bar", "showManaCost",
        retail and "While you cast a spell with a cast time, marks its estimated mana cost on your mana bar."
        or "While you cast a spell with a cast time, marks its estimated cost to the right of your remaining mana. "
            .. "This illustrates mana already spent, not another deduction."), y)
    y = section(parent, y, "THE MARKER")
    y = place(checkRow(parent, "Show the marker", "showMarker",
        "The predicted damage, drawn across enabled health bars while a cast is in flight."), y)
    y = section(parent, y, "CASTS AND CHANNELS")
    y = place(choiceRow(parent, "Fill color", "fillColor", colorList(true),
        "Only your own cast is ever drawn on the bar."), y)
    y = place(sliderRow(parent, "Fill opacity", "fillOpacity", 0, 100, 5, nil,
        "How strongly the fill covers the health bar."), y, 40)
    y = place(choiceRow(parent, "Cast fill style", "castTexture", textureList(),
        "The fill of a cast in flight. Patterns, glass and bevel shadings, Blizzard's bar textures and every texture "
        .. "LibSharedMedia knows (ElvUI, Details, ...) are in the list; the fill color tints them."), y)
    y = place(choiceRow(parent, "Channel fill style", "channelTexture", textureList(),
        "The fill of a channel (the damage that remains): a pattern shows it is a channel, not a single hit."), y)
    y = place(choiceRow(parent, "Outline", "outlineStyle", {
        { id = "solid", label = "Solid" },
        { id = "none", label = "None" },
    }, "A hairline around the marker; it can pulse while the cast is in flight."), y)
    y = place(choiceRow(parent, "Outline color", "outlineColor", colorList(), nil), y)
    y = place(sliderRow(parent, "Outline opacity", "outlineOpacity", 0, 100, 5, nil, nil), y, 40)
    y = place(checkRow(parent, "Pulse the outline", "pulseOutline",
        "A soft breathing of the outline while the cast is in flight."), y)
    y = place(checkRow(parent, "School particles", "particlesFx",
        "Emits lightweight school particles (fire embers, frost crystals, shadow wisps, arcane sparks) on target, focus and nameplate cast markers."), y)
    y = place(checkRow(parent, "Show kill icon", "showKillIcon",
        "An icon when even the lowest end of the cast's range would finish the target. "
        .. "With secret health, native clipping can reveal part of the icon shortly before lethal."), y)
    y = place(checkRow(parent, "Show killing spell icon", "showKillSpellIcon",
        "Enabled by default. When a cast or finisher would kill, show its spell icon instead of the generic kill icon. "
        .. "The finisher preview uses the icon for the finisher that would kill."), y)
    y = place(choiceRow(parent, "Fallback kill icon", "killIcon", BIT.Looks.KillIcons(),
        "Shown when the spell icon option is off or that spell's icon is unavailable."), y)
    y = place(sliderRow(parent, "Kill icon size", "killIconSize", 12, 128, 1, nil, nil), y, 40)
    y = place(choiceRow(parent, "Kill icon position", "killIconPosition", {
        { id = "portrait", label = "Portrait" },
        { id = "left", label = "Left of the bar" },
        { id = "right", label = "Right of the bar" },
        { id = "above", label = "Above the bar" },
        { id = "below", label = "Below the bar" },
    }, nil), y)
    y = place(sliderRow(parent, "Icon horizontal offset", "killIconOffsetX", -120, 120, 1, nil, "Pixels right (+) or left (-) of the chosen position."), y, 40)
    y = place(sliderRow(parent, "Icon vertical offset", "killIconOffsetY", -120, 120, 1, nil, "Pixels up (+) or down (-) from the chosen position."), y, 40)
    y = noteRow(parent, y, "When DoTs already finish the target and DoTs' kill icon is active, CastPrediction's kill icon automatically hides so the two never overlap.")
    y = section(parent, y, "FINISHER PREVIEW")
    y = place(choiceRow(parent, "Preview fill style", "finisherTexture", textureList(),
        "The fill of the finisher preview (Prediction tab), so it never reads as a real cast."), y)
    y = place(choiceRow(parent, "Preview fill color", "finisherColor", colorList(true),
        "Spell school, one of the colors, or a custom color from the picker. A fill style from the Colorful group "
        .. "(the default, Flame) has colors of its own and ignores this color; only its opacity applies."), y)
    y = place(sliderRow(parent, "Preview fill opacity", "finisherOpacity", 0, 100, 5, nil, nil), y, 40)
    y = noteRow(parent, y, "The marker covers health backwards from the current HP edge. "
        .. "At 60/100 HP, 20 damage covers 60 down to 40. Overkill is clipped inside the bar.")
    return y
end

local function buildLabelTab(parent)
    local y = section(parent, 0, "THE TEXT")
    y = place(checkRow(parent, "Show text", "showLabel",
        "The spell name and the number, at the spot picked below."), y)
    y = place(choiceRow(parent, "Text shows", "labelMode", {
        { id = "amount", label = "Damage" },
        { id = "range", label = "Damage range" },
        { id = "percent", label = "Percent of the target's health" },
        { id = "percost", label = "Damage per cost (higher is better)" },
    }, "Damage is the single estimate picked on the Prediction tab; the range shows both ends; "
        .. "the percent needs a readable target health (out of combat in Forever); per cost divides the "
        .. "estimate by the spell's mana, rage, focus or energy cost."), y)
    y = place(choiceRow(parent, "Text position", "labelPosition", {
        { id = "left", label = "Left of the bar" },
        { id = "center", label = "Centered on the bar" },
        { id = "right", label = "Inside the bar, right end" },
    }, nil), y)
    y = place(sliderRow(parent, "Text size", "labelSize", 8, 20, 1, nil, nil), y, 40)
    y = place(choiceRow(parent, "Text color", "labelColor", colorList(), nil), y)
    return y
end

local function buildNameplateTab(parent)
    local y = section(parent, 0, "NAMEPLATES")
    y = place(choiceRow(parent, "Fill color", "plateFillColor", colorList(true), nil), y)
    y = place(sliderRow(parent, "Fill opacity", "plateFillOpacity", 0, 100, 5, nil, nil), y, 40)
    y = place(choiceRow(parent, "Outline", "plateOutlineStyle", {
        { id = "solid", label = "Solid" },
        { id = "none", label = "None" },
    }, nil), y)
    y = place(choiceRow(parent, "Outline color", "plateOutlineColor", colorList(), nil), y)
    y = place(sliderRow(parent, "Outline opacity", "plateOutlineOpacity", 0, 100, 5, nil, nil), y, 40)
    y = place(sliderRow(parent, "Kill icon size", "plateIconSize", 12, 128, 1, nil, nil), y, 40)
    y = place(choiceRow(parent, "Kill icon position", "plateIconPosition", {
        { id = "left", label = "Left of the bar" },
        { id = "right", label = "Right of the bar" },
        { id = "above", label = "Above the bar" },
        { id = "below", label = "Below the bar" },
    }, nil), y)
    y = place(sliderRow(parent, "Icon horizontal offset", "plateIconOffsetX", -180, 180, 1, nil, "Pixels right (+) or left (-) of the chosen position."), y, 40)
    y = place(sliderRow(parent, "Icon vertical offset", "plateIconOffsetY", -120, 120, 1, nil, "Pixels up (+) or down (-) from the chosen position."), y, 40)
    return y
end

local function buildPredictionTab(parent)
    local y = section(parent, 0, "THE PREDICTION")
    y = place(choiceRow(parent, "The marker shows", "estimate", {
        { id = "average", label = "Average of the range" },
        { id = "min", label = "Lowest of the range" },
        { id = "max", label = "Highest of the range" },
    }, "The expected damage the description gives (plus spell power through coefficients on Classic Era only)."), y)
    y = place(checkRow(parent, "Only cast spells", "castOnly",
        "Show casts and channels. Instant spells are hidden unless this option is switched off."), y)
    y = place(checkRow(parent, "Finisher preview", "finisherPreview",
        "Rogues and druids: while your target has combo points, show on its health bar and plate what your strongest "
        .. "damage finisher on the action bars (Eviscerate, Ferocious Bite, a rune's Between the Eyes) would deal at "
        .. "that count. On Forever the description's numbers leave out attack power, so the real hit is at least this "
        .. "much. Damage-over-time finishers (Rupture, Rip) and combo point builders are not shown. Needs SpellDamageInfo."), y)
    y = place(checkRow(parent, "Learn from hits", "learn",
        "Every non-crit hit that matches the cast bends the estimate toward what you actually deal. "
        .. "On Retail the description already holds your spell power, so only physical hits are learned there: "
        .. "the target's armor takes a share off them that the description does not say."), y)
    y = place(checkRow(parent, "Manual spell power", "manualPower",
        "Classic Era only (Forever and Retail descriptions already include your spell power): use your own number "
        .. "instead of the client's reading, for testing or when the client hides it."), y)
    y = place(sliderRow(parent, "Spell power", "manualPowerValue", 0, 1200, 10, nil,
        "Applied through the spell's own coefficient (Classic Era only)."), y, 40)
    y = place(buttonRow(parent, "Learned factors", "Reset", function()
        ns.resetLearned()
    end, "Forget what earlier hits taught the estimate."), y)
    y = section(parent, y, "TALENTS (FOREVER)")
    local retail = ns.Talents and ns.Talents.IsRetail and ns.Talents.IsRetail()
    local bakedIn = statsInDescription() and not retail
    local playerClass = ns.Talents and ns.Talents.PlayerClass and ns.Talents.PlayerClass() or nil
    local applicable = {}
    if ns.Talents and ns.Talents.LIST then
        for _, entry in ipairs(ns.Talents.LIST) do
            local staticBaked = bakedIn and not entry.dotCount and not entry.spells and not entry.spellIds
            if entry.class == playerClass and not staticBaked then applicable[#applicable + 1] = entry end
        end
    end
    if #applicable == 0 or retail then
        y = noteRow(parent, y, retail and "Retail descriptions already include talents, so no talent multipliers are added here."
            or "No dynamic talent multipliers apply to this class (Forever descriptions already hold static talents).")
    else
        if bakedIn then
            y = noteRow(parent, y, "Forever descriptions already hold static talent bonuses. Only talents depending on "
                .. "debuffs on the target and weapon talents on weapon damage are listed here.")
        end
        for _, entry in ipairs(applicable) do
            y = place(talentForceRow(parent, entry,
                "Auto reads the talent's rank from the client's talent tree (C_Traits). Off skips it; "
                .. "Max rank applies it without asking. Static talent multipliers are in Forever's and Retail's descriptions."), y)
        end
    end
    y = section(parent, y, "AURAS (READ WHEN VISIBLE)")
    y = place(checkRow(parent, "Include auras", "useAuras",
        retail and "Debuffs on the target that the description does not hold."
            or "Buffs on you and debuffs on the target that the description does not hold: Arcane Power, "
                .. "Power Infusion, Improved Scorch, Curse of the Elements."), y)
    if ns.Auras and ns.Auras.LIST then
        for _, entry in ipairs(ns.Auras.LIST) do
            if (entry.class == nil or entry.class == playerClass) and not entry.verify and ns.Auras.AppliesHere(entry) then
                y = place(auraForceRow(parent, entry,
                    "Auto applies this while the client shows it. WoW: Forever hides auras in combat, so there it "
                    .. "only ever applies out of combat; the hit calibration carries the rest. "
                    .. "/upt castpred auras prints what is readable right now."), y)
            end
        end
    end
    y = noteRow(parent, y, retail and "The estimate is the description's own damage range: Retail descriptions "
            .. "already hold spell power, talents and your buffs. Critical strikes roll about double, so a crit can "
            .. "outrun the marker: the prediction is an honest estimate, never a promise. "
            .. "/upt castpred talents and /upt castpred auras print what the client answers."
        or bakedIn and "The estimate starts from the description's damage range (which on Forever already holds spell "
            .. "power and static talents), with target-dependent/weapon talents and readable auras applied on top. "
            .. "Critical strikes roll about double, so a crit can outrun the marker: the prediction is an honest "
            .. "estimate, never a promise. /upt castpred talents and /upt castpred auras print what the client answers."
        or "The estimate is the description's own damage range plus your spell "
            .. "power through the spell's coefficient, the detected passive talents and the readable auras. "
            .. "Critical strikes roll about double, so a crit can outrun the marker: the prediction is an honest "
            .. "estimate, never a promise. /upt castpred talents and /upt castpred auras print what the client answers.")
    return y
end

local function buildTabs(parent, area)
    areas = {}
    tabButtons = {}
    local tabKeysByName, currentTab = {}, nil
    local function selectTab(name)
        currentTab = name
        for candidate, frame in pairs(areas) do
            frame:SetShown(candidate == name)
        end
        for candidate, button in pairs(tabButtons) do
            BIT.UI.TabSelected(button, candidate == name)
        end
    end
    local x = 8
    local builders = {
        Marker = buildMarkerTab, Text = buildLabelTab,
        Nameplates = buildNameplateTab, Prediction = buildPredictionTab,
    }
    for _, name in ipairs({ "Marker", "Text", "Nameplates", "Prediction" }) do
        -- Each sub-tab scrolls inside the column: the Prediction tab alone is taller than it.
        local frame = BIT.UI.ScrollColumn(area)
        frame:SetPoint("TOPLEFT", area, "TOPLEFT", 6, -40)
        frame:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -6, 40)
        frame:Hide()
        areas[name] = frame
        local button = CreateFrame("Button", nil, area, "PanelTopTabButtonTemplate")
        button:SetText(BIT.L(name))
        button.text = button:GetFontString()
        button:SetSize(BIT.UI.TabWidth(button.text), 26)
        button.text:SetPoint("CENTER")
        BIT.UI.SkinTabButton(button, button.text)
        button:SetPoint("TOPLEFT", x, -8)
        x = x + button:GetWidth() + BIT.UI.TAB_GAP
        button:SetScript("OnClick", function() selectTab(name) end)
        tabButtons[name] = button
        tabKeys = {}
        frame:Fit((builders[name](frame.content) or 0) + 12)
        tabKeysByName[name] = tabKeys
        tabKeys = nil
    end
    -- "Reset this tab": the same button, in the same place, as every other module; it resets the sub-tab that is open.
    local reset = BIT.Looks.ResetButton(area, function()
        local mapIcon = BIT.Art and type(BIT.Art.MapKillIcon) == "function" and BIT.Art.MapKillIcon or nil
        local style = mapIcon and BIT.Art.Get() or nil
        for _, key in ipairs(tabKeysByName[currentTab] or {}) do
            -- the per-talent and per-aura choices are tables of overrides: back to none (a fresh table, never the default's)
            if key == "talentForce" or key == "auraForce" then
                db()[key] = {}
            else
                local val = ns._defaults()[key]
                if mapIcon and key == "killIcon" then val = mapIcon(val, style) end
                db()[key] = val
            end
        end
        changed()
    end)
    reset:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -10, 10)
    selectTab("Marker")
    parent.castpredTabs = tabButtons
    parent.castpredAreas = areas
end

---------------------------------------------------------------------------------------------
-- The preview pane: mock target frame and nameplate, drawn by the real marker code
---------------------------------------------------------------------------------------------

local function buildPreview(pane)
    BIT.UI.Backdrop(pane, 0.09)

    local title = BIT.UI.PreviewHeader(pane, "Live preview", SIDE)

    local scene = BIT.UI.Preview.Scene(pane, PREVIEW_WIDTH - 2 * SIDE, 216)
    scene:SetPoint("TOP", pane, "TOP", 0, -44)

    local mock = BIT.UI.Preview.TargetFrame(scene, {
        name = "Murloc Raider", level = "12", health = preview.health, layerFrame = window,
    })
    mock.frame:SetPoint("TOP", scene, "TOP", 0, -6)
    pane.host = mock.host
    pane.mockFrame = mock.frame
    pane.targetHealthBar = mock.healthBar
    pane.healthPercent = mock.healthPercent
    pane.healthValue = mock.healthValue

    local plateMock = BIT.UI.Preview.Nameplate(scene, { name = "Murloc Raider", level = "12", health = preview.health })
    plateMock.frame:SetPoint("BOTTOM", scene, "BOTTOM", 0, 10)
    pane.mockPlate = plateMock.frame
    pane.plateHost = { plate = plateMock.frame, healthBar = plateMock.bar }
    pane.plateHealthBar = plateMock.bar

    -- While a fight is on, the marker is on the real target; the preview returns after combat.
    -- On its own raised layer above the mock frames so they never draw over the note.
    local noteLayer = CreateFrame("Frame", nil, scene)
    noteLayer:SetAllPoints(scene)
    noteLayer:SetFrameLevel(mock.frame:GetFrameLevel() + 10)
    pane.combatNote = noteLayer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pane.combatNote:SetPoint("CENTER", scene, "CENTER")
    pane.combatNote:SetWidth(PREVIEW_WIDTH - 60)
    pane.combatNote:SetJustifyH("CENTER")
    pane.combatNote:SetText(BIT.L("In combat: the marker is on your target. The preview resumes after combat."))
    pane.combatNote:Hide()

    -- TRY IT: the preview's own numbers, never settings.
    local tryIt = BIT.Looks.TryItHeader(pane, scene)
    local sim

    local healthSlider = BIT.Looks.PreviewSlider(pane, "Target health", 1, 100,
        function() return preview.health end,
        function(value)
            if sim and sim.Stop then sim:Stop() end
            preview.health = math.max(1, math.min(100, math.floor(value + 0.5)))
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

    -- SIMULATE: plays the selected Sample spell — non-lethal hit, then a lethal cast/channel showing the kill icon.
    local function estimateOf(spell)
        local estimate = db().estimate
        return (estimate == "min" and spell.min or estimate == "max" and spell.max or (spell.min + spell.max) / 2)
            / HEALTH_SCALE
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
                -- Channeled spell (e.g. Arcane Missiles): 5 waves tick remaining damage and HP down, then a lethal finish.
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
            if t < 2.2 then
                preview.health = startHp
                phase = 1
            elseif t < 3.0 then
                preview.health = startHp - (startHp - afterFirst) * ((t - 2.2) / 0.8)
                phase = 2
            elseif t < 5.8 then
                preview.health = afterFirst
                phase = 3
            elseif t < 6.6 then
                preview.health = afterFirst - (afterFirst - 1) * ((t - 5.8) / 0.8)
                phase = 4
            else
                preview.health = 1
                preview.simScale = 0
                phase = 5
            end
            preview.health = math.max(1, math.floor(preview.health + 0.5))
            updatePreview()
            if (phase == 2 or phase == 4) and lastPhase ~= phase and ns.playFlash then
                ns.playFlash()
            end
            lastPhase = phase
        end,
        finish = function()
            lastPhase, lastWave = nil, nil
            preview.simScale = nil
            if saved then preview.health, preview.spell = saved.health, saved.spell; saved = nil end
            updatePreview()
        end,
    })
    pane.simulate = sim

    local hint = BIT.UI.PreviewHint(pane, "Same marker on mock frames; sample damage is illustrative. Raise target health to hide "
        .. "the kill icon. While in combat, the marker returns to your target.", SIDE)

    pane.title = title
    pane.hint = hint

    local sinceCheck = 0
    pane:SetScript("OnUpdate", function(self, elapsed)
        sinceCheck = sinceCheck + elapsed
        if sinceCheck < 0.25 then return end
        sinceCheck = 0
        syncDisplayHost()
    end)
end

-- The shared appearance pass the tab system runs on each rebuild.
local function renderPreview(sample, style)
    BIT.Style.ApplyText(sample.title, style, "text")
    BIT.Style.ApplyText(sample.label, style, "text")
end

---------------------------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------------------------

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

if BIT.RegisterTab then
    BIT.RegisterTab("CastPrediction", {
        title = "Cast prediction",
        summary = "The damage the spell you are casting should deal, drawn on enabled unit frames "
            .. "and the target's nameplate. Channels show estimated damage remaining until the channel ends. "
            .. "Crits, procs and resists cannot be predicted.",
        width = WINDOW_WIDTH, height = WINDOW_HEIGHT,
        build = function(parent)
            if window == parent then return end
            window = parent
            controls = {}
            local anchor = CreateFrame("Frame", nil, parent)
            anchor:SetSize(1, 22)
            anchor:SetPoint("TOPRIGHT", -10, -8)
            local presetButton = BIT.Looks.PresetButton(parent, PRESETS, function(preset)
                local vals = (BIT.Presets and type(BIT.Presets.ModuleValues) == "function"
                    and BIT.Presets.ModuleValues(preset.id, "CastPrediction")) or preset.values
                for key, value in pairs(vals) do db()[key] = value end
                changed()
            end)
            presetButton:SetPoint("RIGHT", anchor, "LEFT", -8, 0)
            local presetLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            presetLabel:SetPoint("RIGHT", presetButton, "LEFT", -8, 0)
            presetLabel:SetText(BIT.L("Both bars"))
            local summaryText = notRetail()
                and "The marker shows what the description and your spell power give; hits seen in combat tune it. Crits, procs and resists stay unpredictable."
                or "The marker shows what the description gives (it already includes your stats on Retail); hits seen in combat tune it. Crits, procs and resists stay unpredictable."
            BIT.UI.TabSummary(parent, BIT.L(summaryText), presetLabel)

            local pane, area = BIT.UI.SplitPane(parent, PREVIEW_WIDTH, { paneBackdrop = false })
            buildPreview(pane)
            panel = pane
            buildTabs(parent, area)

            refreshControls()
            updatePreview()
            syncDisplayHost()

            parent:SetScript("OnShow", function()
                refreshControls()
                updatePreview()
                syncDisplayHost()
            end)
            parent:SetScript("OnHide", function()
                -- The core keeps the built page and only hides it on a tab switch; the pane and the
                -- preview wiring must survive that, so only the display handover is released.
                hostsSet = false
                releasePreview()
            end)
            parent:RegisterEvent("PLAYER_REGEN_DISABLED")
            parent:RegisterEvent("PLAYER_REGEN_ENABLED")
            parent:SetScript("OnEvent", function() syncDisplayHost() end)
        end,
        buildPreview = function(pane)
            -- The core's OFF-scene sample: a static line naming the module, no live numbers.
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
        capabilities = { roles = { "text" }, shapes = false, geometry = false, border = false,
            font = true, scale = false, opacity = true },
    })
    BIT.tabWords.cast, BIT.tabWords.castpred = "CastPrediction", "CastPrediction"
end

if BIT.RegisterWaker then
    BIT.RegisterWaker("CastPrediction", function()
        ns.ensureDB()
    end)
end

ns.openOptions = function()
    if BIT.OpenSettings then BIT.OpenSettings("CastPrediction") end
end

if BIT.Art and type(BIT.Art.Subscribe) == "function" then
    BIT.Art.Subscribe(function()
        if window then
            refreshControls()
            updatePreview()
        end
    end)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
    BIT.Presets.Subscribe(function()
        if window then
            refreshControls()
            updatePreview()
        end
    end)
end
