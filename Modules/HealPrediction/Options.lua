-- UsefulPlatesAndTooltips module HealPrediction: declarative settings (/upt heals) and live preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...

local ns = BIT.Module("HealPrediction")
local Reg = BIT.SettingsRegistry

local PREVIEW_WIDTH = 290
local SIDE = 12

local previewPanel

local function db() return ns._settings() end

local function value(key)
    local s = db()
    local v = s and s[key]
    if v == nil and ns._defaults then v = ns._defaults()[key] end
    return v
end

local function changed()
    if previewPanel and previewPanel.Refresh then previewPanel:Refresh() end
    if ns._updateAll then ns._updateAll() end
end

local function setKey(key)
    return function(v)
        db()[key] = v
        changed()
    end
end

local function getKey(key)
    return function() return value(key) end
end

-- Dependent control predicates
local function playerOn() return value("player") ~= false end
local function othersOn() return not value("allHealers") and value("showOthers") ~= false end
local function hotsOn() return value("showHots") ~= false end
local function overTimeOn()
    return value("showHots") ~= false or (playerOn() and (value("showFood") ~= false or value("showDrink") ~= false))
end
local function overhealOn() return value("overheal") == true end
local function primaryHealOn()
    return value("player") ~= false or value("target") ~= false or value("focus") ~= false
        or value("party") ~= false or value("nameplates") ~= false
end
local function hotParticlesOn()
    return primaryHealOn() and overTimeOn()
end
local function textOn() return value("showText") ~= false end

local PRESETS = {
    { id = "minimal", label = "Minimal", values = {
        fillTexture = "flat", otherTexture = "flat", hotTexture = "flat",
        fillOpacity = 40, otherOpacity = 30, hotOpacity = 35,
        overheal = false, overOpacity = 50, showText = false,
        particlesFx = false,
    } },
    { id = "classic", label = "Classic", values = {
        fillTexture = "smooth", otherTexture = "smooth", hotTexture = "smooth",
        fillOpacity = 55, otherOpacity = 40, hotOpacity = 40,
        overheal = false, overOpacity = 70, showText = true, textPosition = "outside", textSize = 10,
        particlesFx = false,
    } },
    { id = "juicy", label = "Juicy", values = {
        fillTexture = "fx_caustics", otherTexture = "fx_caustics", hotTexture = "fx_caustics",
        fillOpacity = 65, otherOpacity = 45, hotOpacity = 50,
        overheal = false, overOpacity = 75, showText = true, textPosition = "outside", textSize = 10,
        particlesFx = true,
    } },
}

local RESET_KEYS = {
    "player", "target", "focus", "targettarget", "pet", "party", "raid", "nameplates",
    "allHealers", "showOthers", "showHots", "showBloom", "showHolyBinding", "hotWhole",
    "showFood", "showDrink", "hotHorizon",
    "fillTexture", "fillColor", "fillOpacity",
    "otherTexture", "otherColor", "otherOpacity",
    "hotTexture", "hotColor", "hotOpacity",
    "heightPercent", "showText", "textPosition", "textColor", "textSize",
    "overheal", "overColor", "overOpacity", "particlesFx", "debug",
}

---------------------------------------------------------------------------------------------
-- Live preview pane (mounted in Settings Dock)
---------------------------------------------------------------------------------------------

local function buildPreview(pane)
    local title = BIT.UI.PreviewHeader(pane, "Live preview", SIDE)
    local scene = BIT.UI.Preview.Scene(pane, PREVIEW_WIDTH - 2 * SIDE, 122)
    scene:SetPoint("TOP", pane, "TOP", 0, -10)

    local kits = {
        target = BIT.UI.Preview.TargetFrame(scene, { name = "Murloc Raider", level = "12", health = 45 }),
        player = BIT.UI.Preview.PlayerFrame(scene, { name = "You", health = 45 }),
        party = BIT.UI.Preview.PartyBar(scene, { name = "Kaya", width = 190, health = 45 }),
        nameplates = BIT.UI.Preview.Nameplate(scene, { name = "Kaya", level = "12", health = 45, hostile = false }),
    }
    local FRAMES = {
        { id = "target", label = "Target" },
        { id = "player", label = "Player" },
        { id = "party", label = "Party" },
        { id = "nameplates", label = "Nameplate" },
    }
    local which = "target"
    local mock = kits.target
    for id, kit in pairs(kits) do
        kit.frame:SetPoint("CENTER", scene, "CENTER", 0, 0)
        kit.bar:SetMinMaxValues(0, 100)
        kit.bar:SetValue(45)
        kit.frame:SetShown(id == which)
    end

    local TARGET_MAX_HEALTH, PLAYER_MAX_HEALTH = 142, 100
    local FRAME_HINT = {
        target = "Show on target frame",
        player = "Show on player frame",
        party = "Show on party frames",
        nameplates = "Show on nameplates",
    }
    local state = { health = 45, heal = 20, others = 10 }
    local sampleHotTotal, sampleHotDuration = 30, 12

    local statusBar = CreateFrame("Frame", nil, pane, BackdropTemplateMixin and "BackdropTemplate" or nil)
    statusBar:SetPoint("TOPLEFT", scene, "BOTTOMLEFT", 0, -8)
    statusBar:SetPoint("TOPRIGHT", scene, "BOTTOMRIGHT", 0, -8)
    statusBar:SetHeight(22)
    BIT.UI.Backdrop(statusBar, 0.06)
    local statusText = statusBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("LEFT", statusBar, "LEFT", 8, 0)
    statusText:SetPoint("RIGHT", statusBar, "RIGHT", -8, 0)
    statusText:SetJustifyH("CENTER")

    local hint
    local function hexOf(colorId)
        local r, g, b = 0.4, 1, 0.4
        if ns.ColorOf then r, g, b = ns.ColorOf(colorId, 100) end
        return string.format("|cff%02x%02x%02x",
            math.max(0, math.min(255, math.floor((r or 1) * 255 + 0.5))),
            math.max(0, math.min(255, math.floor((g or 1) * 255 + 0.5))),
            math.max(0, math.min(255, math.floor((b or 1) * 255 + 0.5))))
    end

    local function updateStatus(hot)
        local s = db()
        if s[which] == false then
            statusText:SetText("|cff888888" .. string.format(BIT.L("Hidden (%s is off)"), BIT.L(FRAME_HINT[which] or FRAME_HINT.target)) .. "|r")
            return
        end
        if state.simPhase then
            statusText:SetText("|cffffd24d" .. state.simPhase .. "|r")
            return
        end
        local parts = {}
        if s.allHealers then
            local all = (state.heal or 0) + (state.others or 0)
            if all > 0 then
                parts[#parts + 1] = hexOf(s.fillColor) .. BIT.L("All") .. " +" .. math.floor(all + 0.5) .. "%|r"
            end
        else
            if (state.heal or 0) > 0 then
                parts[#parts + 1] = hexOf(s.fillColor) .. BIT.L("Own") .. " +" .. math.floor(state.heal + 0.5) .. "%|r"
            end
            if s.showOthers ~= false and (state.others or 0) > 0 then
                parts[#parts + 1] = hexOf(s.otherColor) .. BIT.L("Others") .. " +" .. math.floor(state.others + 0.5) .. "%|r"
            end
        end
        if s.showHots ~= false and hot and hot > 0 then
            parts[#parts + 1] = hexOf(s.hotColor) .. BIT.L("HoT") .. " +" .. math.floor(hot + 0.5) .. "%|r"
        end
        statusText:SetText(#parts == 0 and ("|cff888888" .. BIT.L("No incoming heal") .. "|r")
            or table.concat(parts, "  |cff666666/|r  "))
    end

    local function updateHint()
        if not hint then return end
        local opt = BIT.L(FRAME_HINT[which] or FRAME_HINT.target)
        if db().overheal == true then
            hint:SetText(string.format(BIT.L("The %s option controls this sample; the other Show on options control live frames. "
                .. "The segment starts at the health edge (the green bar's end) and draws overheal past the bar's right end."), opt))
        else
            hint:SetText(string.format(BIT.L("The %s option controls this sample; the other Show on options control live frames. "
                .. "The segment starts at the health edge (the green bar's end) and is cropped at the bar's right end when the heal would overheal."), opt))
        end
    end

    local function redraw()
        if type(pane.IsVisible) == "function" and pane:IsVisible() == false then
            for _, kit in pairs(kits) do
                if ns.HideSample then ns.HideSample(kit.bar) end
            end
            return
        end
        mock.bar:SetValue(state.health)
        if mock.healthPercent then mock.healthPercent:SetText(string.format("%d%%", math.floor(state.health + 0.5))) end
        if mock.healthValue then
            local maxHp = which == "player" and PLAYER_MAX_HEALTH or TARGET_MAX_HEALTH
            mock.healthValue:SetText(tostring(math.floor(maxHp * state.health / 100 + 0.5)))
        end
        local horizon = ns.HotHorizon and ns.HotHorizon() or tonumber(db().hotHorizon) or 4
        local hot = sampleHotTotal * math.min(horizon, state.hotRemaining or sampleHotDuration) / sampleHotDuration
        ns.DrawSample(mock.bar, 100, state.heal, state.heal + state.others, hot, which)
        updateStatus(hot)
        updateHint()
    end

    local whichFrame = BIT.Looks.TryItHeader(pane, statusBar, 0, -10, "FRAME")
    local switch = CreateFrame("Frame", nil, pane)
    switch:SetSize(PREVIEW_WIDTH - 2 * SIDE, 22)
    switch:SetPoint("TOPLEFT", whichFrame, "BOTTOMLEFT", 0, -4)
    local switchButtons = {}
    local left = 0
    for _, entry in ipairs(FRAMES) do
        local label = BIT.L(entry.label)
        local button = BIT.UI.Button(switch, label, 54, function()
            if which == entry.id then return end
            if ns.HideSample then ns.HideSample(mock.bar) end
            kits[which].frame:Hide()
            which, mock = entry.id, kits[entry.id]
            mock.frame:Show()
            for id, b in pairs(switchButtons) do b:SetAlpha(id == which and 1 or 0.55) end
            redraw()
        end)
        local fs = button.GetFontString and button:GetFontString()
        local w = math.max(54, math.ceil(fs and fs.GetStringWidth and fs:GetStringWidth() or 0) + 14)
        button:SetSize(w, 20)
        button:SetPoint("TOPLEFT", switch, "TOPLEFT", left, 0)
        button:SetAlpha(entry.id == which and 1 or 0.55)
        switchButtons[entry.id] = button
        left = left + w + 3
    end

    local saved, sim
    local tryIt = BIT.Looks.TryItHeader(pane, switch)
    local healthSlider = BIT.Looks.PreviewSlider(pane, "Health", 1, 100,
        function() return state.health end,
        function(v)
            state.health = math.max(1, math.min(100, math.floor(v + 0.5)))
            if state.simulating and sim and sim.Stop then
                if saved then state.heal, state.others = saved.heal, saved.others end
                saved = nil
                sim.Stop()
                return
            end
            redraw()
        end)
    healthSlider:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -4)
    local healSlider = BIT.Looks.PreviewSlider(pane, "Incoming heal", 0, 100,
        function() return state.heal end,
        function(v)
            state.heal = math.max(0, math.min(100, math.floor(v + 0.5)))
            if state.simulating and sim and sim.Stop then
                if saved then state.health, state.others = saved.health, saved.others end
                saved = nil
                sim.Stop()
                return
            end
            redraw()
        end)
    healSlider:SetPoint("TOPLEFT", healthSlider, "BOTTOMLEFT", 0, 0)

    sim = BIT.Looks.Simulate(pane, healSlider, {
        x = 6, y = -10, length = 9.6,
        text = "A direct heal is cast, another healer joins, both land, and a heal over time ticks the target to full.",
        start = function()
            saved = { health = state.health, heal = state.heal, others = state.others }
            state.simulating = true
        end,
        frame = function(t)
            if t < 0.4 then
                state.health, state.heal, state.others, state.hotRemaining = 40, 0, 0, 0
                state.simPhase = BIT.L("Wounded (40% HP)")
            elseif t < 1.4 then
                state.health, state.heal, state.others, state.hotRemaining = 40, 20, 0, 0
                state.simPhase = BIT.L("Casting direct heal (+20%)")
            elseif t < 2.8 then
                state.health, state.heal, state.others, state.hotRemaining = 40, 20, 10, 0
                state.simPhase = BIT.L("Other healer joins (+10%)")
            else
                local since = t - 2.8
                local ticks = math.min(4, math.floor(since / 1.5))
                state.heal, state.others = 0, 0
                state.health = math.min(100, math.floor(70 + ticks * 7.5 + 0.5))
                state.hotRemaining = math.max(0, sampleHotDuration - ticks * 3)
                state.simPhase = ticks >= 4 and BIT.L("Full health")
                    or string.format(BIT.L("Heal landed - HoT tick %d/4"), ticks)
            end
            redraw()
            if healthSlider.Refresh then healthSlider:Refresh() end
            if healSlider.Refresh then healSlider:Refresh() end
        end,
        finish = function()
            state.simulating = false
            state.simPhase = nil
            state.hotRemaining = nil
            if saved then
                state.health, state.heal, state.others = saved.health, saved.heal, saved.others
                saved = nil
            end
            redraw()
            if healthSlider.Refresh then healthSlider:Refresh() end
            if healSlider.Refresh then healSlider:Refresh() end
        end,
    })

    hint = BIT.UI.PreviewHint(pane, "The Show on target frame option controls this sample; the other Show on options control live frames. "
        .. "The segment starts at the health edge (the green bar's end) and is cropped at the bar's right end when the heal would overheal.", SIDE)

    pane.title = title
    pane.Refresh = redraw
    previewPanel = pane
    redraw()

    return {
        refresh = redraw,
        onShow = redraw,
        onHide = function()
            if sim and sim.Stop then sim.Stop() end
            for _, kit in pairs(kits) do
                if ns.HideSample then ns.HideSample(kit.bar) end
            end
        end,
        stop = function()
            if sim and sim.Stop then sim.Stop() end
        end,
    }
end

local function renderPreview(sample, style)
    BIT.Style.ApplyText(sample.title, style, "text")
    BIT.Style.ApplyText(sample.label, style, "text")
end

---------------------------------------------------------------------------------------------
-- Hub metadata + Declarative Page & Option Registry
---------------------------------------------------------------------------------------------

if BIT.RegisterTab then
    BIT.RegisterTab("HealPrediction", {
        title = "Heal prediction",
        summary = "Incoming healing on player, target, focus, target-of-target, party, raid frames and nameplates "
            .. "(native direct heals and estimates for your own HoTs).",
        buildPreview = function(pane)
            local sample = CreateFrame("Frame", nil, pane)
            sample:SetSize(PREVIEW_WIDTH, 90)
            sample.title = sample:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            sample.title:SetPoint("TOPLEFT", 12, -8)
            sample.title:SetText(BIT.L("HealPrediction sample"))
            sample.label = sample:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            sample.label:SetPoint("TOPLEFT", 12, -34)
            sample.label:SetText(BIT.L("+25 incoming, from the health edge"))
            return sample
        end,
        previewRender = renderPreview,
        capabilities = { roles = { "text" }, shapes = false, geometry = false, border = false,
            font = true, scale = false, opacity = true },
    })
    BIT.tabWords.heals, BIT.tabWords.heal = "HealPrediction", "HealPrediction"
end

if BIT.Presets and BIT.Presets.Subscribe then
    BIT.Presets.Subscribe(function()
        if previewPanel and previewPanel:IsVisible() then changed() end
    end)
end

if Reg then
    local PID = "healthbars.heals"

    Reg.RegisterPage({
        id = PID,
        groupId = "healthbars",
        title = "Incoming Heals & HoTs",
        subtitle = "Incoming healing on player, target, focus, target-of-target, party, raid frames and nameplates.",
        order = 3,
        moduleName = "HealPrediction",
        legacyTabName = "HealPrediction",
        tabWords = { "heals", "heal", "healprediction" },
        previewBuilder = buildPreview,
        presets = {
            list = PRESETS,
            tooltip = "Applies Minimal, Classic or Juicy fill textures, opacities and heal animations while keeping your frame switches.",
            apply = function(preset)
                local vals = (BIT.Presets and type(BIT.Presets.ModuleValues) == "function"
                    and BIT.Presets.ModuleValues(preset.id, "HealPrediction")) or preset.values
                for k, v in pairs(vals) do db()[k] = v end
                changed()
            end,
        },
        resetLabel = "Reset section",
        onReset = function()
            local defs = ns._defaults and ns._defaults() or {}
            for _, k in ipairs(RESET_KEYS) do db()[k] = defs[k] end
            changed()
        end,
    })

    -- Section 1: Where to Show (compact 2-column grid)
    Reg.RegisterSection({
        id = "where",
        pageId = PID,
        title = "Where to Show",
        order = 1,
        layout = "grid2",
        keywords = { "frames", "player", "target", "focus", "party", "raid", "pet", "nameplate", "where" },
    })
    Reg.RegisterOptions({
        { id = "heals.player", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on player frame",
          tooltip = "Your own health bar.", keywords = { "player", "self", "heal", "frame" },
          get = getKey("player"), set = setKey("player") },
        { id = "heals.target", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on target frame",
          tooltip = "The segment starts where the target's green ends and reaches as far as the incoming heal will.",
          keywords = { "target", "heal", "frame" }, get = getKey("target"), set = setKey("target") },
        { id = "heals.focus", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on focus frame",
          tooltip = "Incoming heals and your HoTs on your focus.", keywords = { "focus", "heal", "frame" },
          get = getKey("focus"), set = setKey("focus") },
        { id = "heals.targettarget", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on target of target frame",
          tooltip = "Blizzard's small target-of-target health bar, including when it shows you.",
          keywords = { "target of target", "tot", "heal" }, get = getKey("targettarget"), set = setKey("targettarget") },
        { id = "heals.pet", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on pet frame",
          tooltip = "Direct incoming heals on your pet's frame, plus your own heals over time cast on the pet.",
          keywords = { "pet", "heal", "frame" }, get = getKey("pet"), set = setKey("pet") },
        { id = "heals.party", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on party frames",
          tooltip = "Blizzard's classic party frames and the compact party members.",
          keywords = { "party", "group", "heal" }, get = getKey("party"), set = setKey("party") },
        { id = "heals.raid", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on raid frames",
          tooltip = "The compact raid members (CompactRaidFrameContainer), including the EllesmereUI raid members.",
          keywords = { "raid", "ellesmere", "heal" }, get = getKey("raid"), set = setKey("raid") },
        { id = "heals.nameplates", pageId = PID, sectionId = "where", type = "checkbox", label = "Show on nameplates",
          tooltip = "Incoming heals and your HoTs on accessible nameplates.",
          keywords = { "nameplate", "plates", "heal" }, get = getKey("nameplates"), set = setKey("nameplates") },
    })

    -- Section 2: Heals, HoTs & Consumables
    Reg.RegisterSection({
        id = "behavior",
        pageId = PID,
        title = "Behavior & Heals Over Time",
        order = 2,
        keywords = { "healers", "hot", "rejuvenation", "renew", "food", "drink", "mana", "horizon", "bloom", "holy binding" },
    })
    Reg.RegisterOptions({
        { id = "heals.allHealers", pageId = PID, sectionId = "behavior", type = "checkbox", label = "All healers",
          tooltip = "Ask the client for its total incoming healing (every healer it tracks) instead of only your own. Where the client cannot tell the two apart, both read the same.",
          keywords = { "all healers", "incoming", "total" }, get = getKey("allHealers"), set = setKey("allHealers") },
        { id = "heals.showOthers", pageId = PID, sectionId = "behavior", type = "checkbox", indent = 1, label = "Other healers' share",
          tooltip = "A second band behind yours for the part of the client's total that is not yours. Where the client cannot tell healers apart the band simply stays hidden.",
          keywords = { "other healers", "share", "band" }, disabled = function() return value("allHealers") == true end,
          get = getKey("showOthers"), set = setKey("showOthers") },
        { id = "heals.showHots", pageId = PID, sectionId = "behavior", type = "checkbox", label = "My heals over time",
          tooltip = "Rejuvenation, Renew, Regrowth and Riptide are not part of the client's projection. After you cast one, the amount its description promises is drawn after your direct heal for the whole remaining effect, or only for the horizon below when that is switched off. Refreshing another rank replaces the old estimate. Wild Growth uses a linear estimate on readable buff recipients or its known primary cast target, not guessed party recipients. Channels, pet heals and triggered heals are not treated as target HoTs. Readable own buffs recover existing effects and removals; when aura data is hidden, the last known expiry is used.",
          keywords = { "hot", "heal over time", "rejuvenation", "renew", "regrowth", "riptide", "wild growth" },
          get = getKey("showHots"), set = setKey("showHots") },
        { id = "heals.showBloom", pageId = PID, sectionId = "behavior", type = "checkbox", indent = 1, label = "Bloom prediction",
          clientFilter = "forever",
          hidden = function() return BIT.PlayerClass() ~= "DRUID" end,
          disabled = function() return not hotsOn() end,
          tooltip = "Include the healing from the Bloom talent when Rejuvenation or Regrowth expires.",
          keywords = { "bloom", "druid", "rejuvenation", "regrowth", "talent" },
          get = getKey("showBloom"), set = setKey("showBloom") },
        { id = "heals.showHolyBinding", pageId = PID, sectionId = "behavior", type = "checkbox", indent = 1, label = "Holy Binding prediction",
          clientFilter = "forever",
          hidden = function() return BIT.PlayerClass() ~= "PRIEST" end,
          disabled = function() return not playerOn() end,
          tooltip = "Include the 50% self-heal on your frame when casting Flash Heal on another ally with the Holy Binding talent.",
          keywords = { "holy binding", "priest", "flash heal", "talent" },
          get = getKey("showHolyBinding"), set = setKey("showHolyBinding") },
        { id = "heals.hotWhole", pageId = PID, sectionId = "behavior", type = "checkbox", indent = 1, label = "Whole remaining effect",
          disabled = function() return not overTimeOn() end,
          tooltip = "Draw all the healing each of your heals over time still has to do, to its end, instead of only its next few seconds. A fresh Rejuvenation shows its full total, which runs down as the ticks land. The number shows the same total.",
          keywords = { "whole", "remaining", "hot", "full duration" }, get = getKey("hotWhole"), set = setKey("hotWhole") },
        { id = "heals.hotHorizon", pageId = PID, sectionId = "behavior", type = "slider", indent = 1, label = "Heal over time horizon",
          min = 1, max = 15, step = 1, format = function(v) return math.floor(v + 0.5) .. " s" end,
          disabled = function() return not (overTimeOn() and value("hotWhole") == false) end,
          tooltip = "How many seconds of each heal over time are drawn ahead. Used only when Whole remaining effect is off.",
          keywords = { "horizon", "seconds", "hot", "window" }, get = getKey("hotHorizon"), set = setKey("hotHorizon") },
        { id = "heals.showFood", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Food on my frame",
          disabled = function() return not playerOn() end,
          tooltip = "While you eat, the health the food still has to give is drawn on your own health bar, like a heal over time (food is an item's effect, not a heal you cast). A potion works at once and has nothing to show.",
          keywords = { "food", "eating", "regeneration", "consumable" }, get = getKey("showFood"), set = setKey("showFood") },
        { id = "heals.showDrink", pageId = PID, sectionId = "behavior", type = "checkbox", label = "Drinks on my mana bar",
          disabled = function() return not playerOn() end,
          tooltip = "While you drink, the mana the drink still has to give is drawn on your own mana bar, from the end of your current mana.",
          keywords = { "drink", "water", "mana bar", "consumable" }, get = getKey("showDrink"), set = setKey("showDrink") },
    })

    -- Section 3: Visuals, Overheal & Numbers
    Reg.RegisterSection({
        id = "visuals",
        pageId = PID,
        title = "Visuals, Overheal & Numbers",
        order = 3,
        keywords = { "fill", "texture", "color", "opacity", "height", "overheal", "number", "particles" },
    })
    Reg.RegisterOptions({
        { id = "heals.fillTexture", pageId = PID, sectionId = "visuals", type = "dropdown", label = "Fill style",
          options = function() return BIT.Looks.Textures() end,
          tooltip = "The fill of the incoming-heal segment: patterns, glass and bevel shadings, Blizzard's bar textures and every LibSharedMedia texture; the color tints them.",
          keywords = { "fill", "texture", "statusbar", "heal" }, get = getKey("fillTexture"), set = setKey("fillTexture") },
        { id = "heals.fillColor", pageId = PID, sectionId = "visuals", type = "color", label = "Fill color",
          tooltip = "The incoming-heal segment's own color, or Custom color... for any you like; absorbs keep ShieldsInfo's look.",
          keywords = { "color", "fill", "heal" }, get = getKey("fillColor"), set = setKey("fillColor") },
        { id = "heals.fillOpacity", pageId = PID, sectionId = "visuals", type = "slider", label = "Fill opacity",
          min = 0, max = 100, step = 5, suffix = "%",
          keywords = { "opacity", "alpha", "heal" }, get = getKey("fillOpacity"), set = setKey("fillOpacity") },
        { id = "heals.heightPercent", pageId = PID, sectionId = "visuals", type = "slider", label = "Height",
          min = 15, max = 100, step = 5, suffix = "%",
          tooltip = "How tall the segment is against the health bar; the top edge is the anchor.",
          keywords = { "height", "thickness", "bar" }, get = getKey("heightPercent"), set = setKey("heightPercent") },
        { id = "heals.showText", pageId = PID, sectionId = "visuals", type = "checkbox", label = "Show a number",
          tooltip = "A small ~ number for the direct heal plus your heals over time, when the amounts are readable.",
          keywords = { "number", "text", "label", "amount" }, get = getKey("showText"), set = setKey("showText") },
        { id = "heals.textPosition", pageId = PID, sectionId = "visuals", type = "dropdown", indent = 1, label = "Number position",
          disabled = function() return not textOn() end,
          options = {
              { id = "outside", label = "Outside the bar" },
              { id = "left", label = "Left of the bar" },
              { id = "right", label = "Right of the bar" },
              { id = "above", label = "Above the bar" },
              { id = "center", label = "Centered on the bar" },
              { id = "segment", label = "At the segment's end" },
          },
          tooltip = "Where the ~ heal number sits. Outside the bar places it past the clear end away from the portrait (right on player, pet and classic party frames; left on target, focus and nameplates; inside compact raid cells).",
          keywords = { "number position", "text position", "outside" }, get = getKey("textPosition"), set = setKey("textPosition") },
        { id = "heals.textColor", pageId = PID, sectionId = "visuals", type = "color", indent = 1, label = "Number color",
          disabled = function() return not textOn() end,
          tooltip = "The color of the ~ heal number, kept distinct from the white health bar text.",
          keywords = { "number color", "text color" }, get = getKey("textColor"), set = setKey("textColor") },
        { id = "heals.textSize", pageId = PID, sectionId = "visuals", type = "slider", indent = 1, label = "Number size",
          min = 8, max = 18, step = 1, format = function(v) return math.floor(v + 0.5) .. " px" end,
          disabled = function() return not textOn() end,
          tooltip = "The font size of the ~ heal number.",
          keywords = { "number size", "font size" }, get = getKey("textSize"), set = setKey("textSize") },
        { id = "heals.overheal", pageId = PID, sectionId = "visuals", type = "checkbox", label = "Show overheal outside the bar",
          tooltip = "Draws the part of the incoming heal that would go past full health outside the bar's far end, in its own color, so wasted healing is visible instead of cropped at the edge.",
          keywords = { "overheal", "overflow", "outside" }, get = getKey("overheal"), set = setKey("overheal") },
        { id = "heals.overColor", pageId = PID, sectionId = "visuals", type = "color", indent = 1, label = "Overheal color",
          disabled = function() return not overhealOn() end,
          tooltip = "The color of the overheal drawn past the bar's far end.",
          keywords = { "overheal color" }, get = getKey("overColor"), set = setKey("overColor") },
        { id = "heals.overOpacity", pageId = PID, sectionId = "visuals", type = "slider", indent = 1, label = "Overheal opacity",
          min = 0, max = 100, step = 5, suffix = "%",
          disabled = function() return not overhealOn() end,
          tooltip = "How strongly the overheal past the bar's far end covers what is behind it.",
          keywords = { "overheal opacity" }, get = getKey("overOpacity"), set = setKey("overOpacity") },
        { id = "heals.particlesFx", pageId = PID, sectionId = "visuals", type = "checkbox", label = "Heal-over-time particles",
          disabled = function() return not hotParticlesOn() end,
          tooltip = "Only while healing actually ticks on you: golden sparks for Holy heals over time, leaves for Nature ones, pluses for a bandage and motes while eating, with one burst as a heal over time lands. A heal still being cast and other healers' share never throw particles.",
          keywords = { "particles", "fx", "animation", "leaves", "sparks", "holy", "nature" },
          get = getKey("particlesFx"), set = setKey("particlesFx") },
    })

    -- Section 4: Other Healers & HoT Band Styles (collapsible)
    Reg.RegisterSection({
        id = "extra_bands",
        pageId = PID,
        title = "Other Healers & HoT Bar Styles",
        order = 4,
        collapsible = true,
        collapsedByDefault = true,
        keywords = { "other healers", "hot fill", "hot color", "hot opacity" },
    })
    Reg.RegisterOptions({
        { id = "heals.otherTexture", pageId = PID, sectionId = "extra_bands", type = "dropdown", label = "Other healers' fill style",
          disabled = function() return not othersOn() end,
          options = function() return BIT.Looks.Textures() end,
          tooltip = "The fill style of the band for the healing other healers have coming.",
          keywords = { "other healers", "texture", "fill" }, get = getKey("otherTexture"), set = setKey("otherTexture") },
        { id = "heals.otherColor", pageId = PID, sectionId = "extra_bands", type = "color", label = "Other healers' fill color",
          disabled = function() return not othersOn() end,
          tooltip = "The color of the band for the healing other healers have coming.",
          keywords = { "other healers", "color" }, get = getKey("otherColor"), set = setKey("otherColor") },
        { id = "heals.otherOpacity", pageId = PID, sectionId = "extra_bands", type = "slider", label = "Other healers' fill opacity",
          min = 0, max = 100, step = 5, suffix = "%",
          disabled = function() return not othersOn() end,
          tooltip = "How strongly the band for other healers' healing covers the bar.",
          keywords = { "other healers", "opacity" }, get = getKey("otherOpacity"), set = setKey("otherOpacity") },
        { id = "heals.hotTexture", pageId = PID, sectionId = "extra_bands", type = "dropdown", label = "Heal over time fill style",
          disabled = function() return not hotsOn() end,
          options = function() return BIT.Looks.Textures() end,
          tooltip = "The fill style of the segment for your heals over time.",
          keywords = { "hot", "texture", "fill" }, get = getKey("hotTexture"), set = setKey("hotTexture") },
        { id = "heals.hotColor", pageId = PID, sectionId = "extra_bands", type = "color", label = "Heal over time fill color",
          disabled = function() return not hotsOn() end,
          tooltip = "The color of the segment for your heals over time.",
          keywords = { "hot", "color" }, get = getKey("hotColor"), set = setKey("hotColor") },
        { id = "heals.hotOpacity", pageId = PID, sectionId = "extra_bands", type = "slider", label = "Heal over time fill opacity",
          min = 0, max = 100, step = 5, suffix = "%",
          disabled = function() return not hotsOn() end,
          tooltip = "How strongly the segment for your heals over time covers the bar.",
          keywords = { "hot", "opacity" }, get = getKey("hotOpacity"), set = setKey("hotOpacity") },
    })

    -- Section 5: Advanced & Diagnostics
    Reg.RegisterSection({
        id = "advanced",
        pageId = PID,
        title = "Advanced & Diagnostics",
        order = 5,
        advanced = true,
        note = "The number is the client's own incoming-heal projection (UnitGetIncomingHeals) - the same one Blizzard's raid frames use. This module only redraws direct heals; your own targeted HoTs are separate estimates from readable descriptions and spell power, independent of SpellDamageInfo's display settings. No crit guesses or addon messages. Hidden native values go unchanged to the bars. /upt healprobe prints what is readable.",
        keywords = { "probe", "healprobe", "debug", "diagnostics" },
    })
    Reg.RegisterOptions({
        { id = "heals.probe", pageId = PID, sectionId = "advanced", type = "button", label = "What the client says",
          buttonText = "Print", tooltip = "Prints UnitGetIncomingHeals for you and your group to chat.",
          keywords = { "healprobe", "probe", "print", "diagnostics" },
          onClick = function() if ns.Probe then ns.Probe() end end },
        { id = "heals.debug", pageId = PID, sectionId = "advanced", type = "checkbox", label = "Debug lines in chat",
          tooltip = "Echo the module's notes while it reads and draws.",
          keywords = { "debug", "chat", "log" }, get = getKey("debug"), set = setKey("debug") },
    })
end

ns.openOptions = function()
    if BIT.OpenSettings then BIT.OpenSettings("HealPrediction") end
end
