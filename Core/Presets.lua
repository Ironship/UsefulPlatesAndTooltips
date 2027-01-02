-- UsefulPlatesAndTooltips: unified Global Visual Presets (Minimal / Classic / Juicy)
-- and the first-run / on-demand Preset Picker with live animated previews for each option.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Design goals:
--   * Single source of truth for cross-module visual consistency: every module looks unmistakably
--     Minimal, Classic (Mr LiLi baseline), or Juicy (full animations, particles, shatter,
--     Weakened Soul).
--   * Non-destructive: applying a preset updates visual/animation keys only — never disables modules,
--     never wipes learned tick/damage history, never moves custom picked frames.
--   * Reversible: the settings a preset overwrites are backed up in the profile first, and the
--     picker's "Restore my previous settings" button or /upt preset undo puts them back.
--   * Appears by itself once on fresh installs only (presetPickerPending / presetPickerVersion,
--     stored account-wide in BIT.GlobalDB()), deferred out of combat if needed. Existing users
--     get one chat line instead: their look is theirs. Always reopenable via /upt preset or the
--     /upt header / Profiles page.

local ADDON, BIT = ...
if not BIT then return end

local Presets = {}
BIT.Presets = Presets

local PICKER_VERSION = 1
local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
local FILL_DIR = "Interface\\AddOns\\" .. (ADDON or "UsefulPlatesAndTooltips") .. "\\Core\\Textures\\Fill\\"
local DOT_DIR = "Interface\\AddOns\\" .. (ADDON or "UsefulPlatesAndTooltips") .. "\\Modules\\DoTInfo\\Textures\\"

---------------------------------------------------------------------------------------------
-- Unified Global Preset definitions (one coherent look across all 10 modules)
---------------------------------------------------------------------------------------------

Presets.ORDER = { "minimal", "classic", "juicy" }

Presets.DEFS = {
    minimal = {
        id = "minimal",
        label = "Minimal",
        tagline = "Clean, calm & distraction-free",
        badge = "Lowest CPU",
        bullets = {
            "Flat translucent bars across DoTs, Casts, Heals & Shields",
            "No particles, waves, flashes or screen clutter",
            "Subtle border TriggerGlow & compact stat tooltips",
            "Classic crisp icons; essential kill skulls only",
        },
        artStyle = "classic",
        globalReducedMotion = true,
        liquid = false,
        hunterStyle = { shape = "dots", thickness = 8, border = 0, gap = 5, length = 10, scale = 0.9, opacity = 0.85 },
        modules = {
            DoTInfo = {
                fillTexture = "flat", fillColor = "red", fillOpacity = 45, dotColors = "each",
                segmentDividers = false, outlineStyle = "none", pulseOutline = false,
                plateFillTexture = "flat", plateFillColor = "red", plateFillOpacity = 45,
                plateDotColors = "each", plateOutlineStyle = "none",
                smoothMotion = true, flashOnApply = false,
                showSpark = false, showGlow = false, showShine = false, scrollStripes = false,
                particlesFx = false, wavyFront = false,
                showSkull = true, skullIcon = "skull", skullSize = 48, skullPulse = false,
                plateIcon = "skull", nameplateMode = "markerIcon", showLabel = false, refreshCue = true,
                plateFlash = false,
            },
            CastPrediction = {
                fillColor = "school", fillOpacity = 45, castTexture = "flat", channelTexture = "flat",
                finisherTexture = "flat", finisherColor = "school", finisherOpacity = 45,
                outlineStyle = "none", pulseOutline = false,
                plateFillColor = "school", plateFillOpacity = 45, plateOutlineStyle = "none",
                nameplateMode = "marker", showLabel = false, showKillIcon = false, showKillSpellIcon = true,
                particlesFx = false,
            },
            HealPrediction = {
                fillTexture = "flat", otherTexture = "flat", hotTexture = "flat",
                fillOpacity = 40, otherOpacity = 30, hotOpacity = 35,
                overheal = false, overOpacity = 50, showText = false,
                particlesFx = false,
            },
            ShieldsInfo = {
                fillTexture = "flat", overlayAlpha = 0.35, showNumber = false,
                shieldFx = false, weakenedSoul = false,
            },
            TriggerGlow = {
                style = "border", size = 110, opacity = 80,
            },
            Range = {
                showIn = false, showOut = true, dimIcons = false, size = 18,
            },
            HunterRangeFinder = {
                showRangeText = false,
            },
            StatsInfo = {
                detail = "compact", icons = true, bagMarkers = true, bagSpecIcons = false,
                worldMarkers = true, questMarkers = true,
            },
            SpellDamageInfo = {
                button = "total", showEfficiency = false, size = 90,
            },
            ResourceDing = {
                fullSound = false, shardDiamonds = true, dots = true, shards = true, mana = false, animateMarks = false,
            },
            IceHUD = {
                incomingOpacity = 40, hotOpacity = 45, dotOpacity = 50, castOpacity = 50, skullSize = 20,
            },
        },
    },

    classic = {
        id = "classic",
        label = "Classic",
        tagline = "Crisp textured bars, the familiar look",
        badge = "Balanced",
        bullets = {
            "Stripes on DoTs & Shields, bevel casts, smooth heals",
            "Spark flare, dashed pulse outline & shine sweep on DoTs",
            "Full heal & shield numbers & Stylized 2D icons",
            "No particle emitters (steady classic feel)",
        },
        artStyle = "2d",
        globalReducedMotion = true,
        liquid = false,
        hunterStyle = { shape = "segments", thickness = 8, border = 1, gap = 3, length = 14, scale = 1, opacity = 1 },
        modules = {
            DoTInfo = {
                fillTexture = "stripes", fillColor = "red", fillOpacity = 100, dotColors = "each",
                segmentDividers = true, outlineStyle = "dashed", dashLength = 4, outlineThickness = 1,
                outlineColor = "red", outlineOpacity = 85, pulseOutline = true,
                plateFillTexture = "stripes", plateFillColor = "red", plateFillOpacity = 80,
                plateDotColors = "each", plateOutlineStyle = "dashed", plateOutlineColor = "gold",
                plateOutlineOpacity = 90, plateDashLength = 4, plateOutlineThickness = 1,
                smoothMotion = true, flashOnApply = true,
                showSpark = true, showGlow = true, glowSize = 7, showShine = true, shineInterval = 3,
                scrollStripes = true, particlesFx = false, wavyFront = false,
                showSkull = true, skullIcon = "skull2d", skullSize = 72, skullPulse = true,
                plateIcon = "skull2d", nameplateMode = "markerIcon", showLabel = false, refreshCue = true,
                plateFlash = false,
            },
            CastPrediction = {
                fillColor = "school", fillOpacity = 70, castTexture = "bevel", channelTexture = "dash_v",
                finisherTexture = "fire_v", finisherColor = "school", finisherOpacity = 70,
                outlineStyle = "none", outlineColor = "white", outlineOpacity = 100, pulseOutline = true,
                plateFillColor = "school", plateFillOpacity = 75, plateOutlineStyle = "none",
                nameplateMode = "marker", showLabel = false, labelMode = "amount", labelSize = 10,
                showKillIcon = false, showKillSpellIcon = true,
                particlesFx = false,
            },
            HealPrediction = {
                fillTexture = "smooth", otherTexture = "smooth", hotTexture = "smooth",
                fillOpacity = 55, otherOpacity = 40, hotOpacity = 40,
                overheal = false, overOpacity = 70, showText = true, textPosition = "outside", textSize = 10,
                particlesFx = false,
            },
            ShieldsInfo = {
                fillTexture = "stripes", overlayAlpha = 0.50, showNumber = true,
                numberPosition = "center", numberSize = 10,
                shieldFx = false, weakenedSoul = false,
            },
            TriggerGlow = {
                style = "blizzard", size = 140, opacity = 100,
            },
            Range = {
                showIn = false, showOut = true, dimIcons = true, size = 22,
            },
            HunterRangeFinder = {
                showRangeText = true,
            },
            StatsInfo = {
                detail = "full", icons = true, bagMarkers = true, bagSpecIcons = true,
                worldMarkers = true, questMarkers = true,
            },
            SpellDamageInfo = {
                button = "total", showEfficiency = true, size = 100,
            },
            ResourceDing = {
                fullSound = true, shardDiamonds = true, dots = true, shards = true, mana = true, animateMarks = false,
            },
            IceHUD = {
                incomingOpacity = 55, hotOpacity = 65, dotOpacity = 75, castOpacity = 75, skullSize = 22,
            },
        },
    },

    juicy = {
        id = "juicy",
        label = "Juicy",
        tagline = "Living liquid bars, feedback & 2D icons",
        badge = "New!",
        bullets = (BIT.IsRetail and BIT.IsRetail()) and {
            "DoTs, casts & heals flow as liquids: fire flickers, frost creeps, shadow smokes",
            "Every tick rocks the bar; bleeds beat like a heart and gush on a crit",
            "Animated combo dots & warlock shard crystals under target nameplates",
            "Shield absorb sparks & glass shatter when shields break",
        } or {
            "DoTs, casts & heals flow as liquids: fire flickers, frost creeps, shadow smokes",
            "Every tick rocks the bar; bleeds beat like a heart and gush on a crit",
            "Animated combo dots, warlock shard crystals & Hunter range alerts",
            "Shield absorb sparks, glass shatter & Weakened Soul recovery for priests",
        },
        artStyle = "2d",
        globalReducedMotion = false,
        liquid = true, -- Core/Liquid: DoTs, casts and heals as living liquids
        hunterStyle = { shape = "dots", thickness = 14, border = 2, gap = 3, length = 12, scale = 1, opacity = 1 },
        modules = {
            DoTInfo = {
                fillTexture = "fx_nebula", fillColor = "red", fillOpacity = 100, dotColors = "each",
                segmentDividers = true, outlineStyle = "none", dashLength = 4, outlineThickness = 1,
                outlineColor = "red", outlineOpacity = 85, pulseOutline = false,
                plateFillTexture = "fx_nebula", plateFillColor = "red", plateFillOpacity = 85,
                plateDotColors = "each", plateOutlineStyle = "none", plateOutlineColor = "gold",
                plateOutlineOpacity = 95, plateDashLength = 4, plateOutlineThickness = 1,
                smoothMotion = true, flashOnApply = true,
                showSpark = true, showGlow = true, glowSize = 7, showShine = true, shineInterval = 3,
                scrollStripes = false, particlesFx = true, wavyFront = false,
                showSkull = true, skullIcon = "skull2d", skullSize = 72, skullPulse = true,
                plateIcon = "skull2d", nameplateMode = "markerIcon", showLabel = false, refreshCue = true,
                plateFlash = true,
            },
            CastPrediction = {
                fillColor = "school", fillOpacity = 75, castTexture = "fx_flames", channelTexture = "fx_caustics",
                finisherTexture = "fire_v", finisherColor = "school", finisherOpacity = 75,
                outlineStyle = "none", outlineColor = "white", outlineOpacity = 95, pulseOutline = false,
                plateFillColor = "school", plateFillOpacity = 80, plateOutlineStyle = "none",
                plateOutlineColor = "white", plateOutlineOpacity = 90,
                nameplateMode = "marker", showLabel = false, labelMode = "amount", labelSize = 10,
                showKillIcon = false, showKillSpellIcon = true,
                particlesFx = true,
            },
            HealPrediction = {
                fillTexture = "fx_caustics", otherTexture = "fx_caustics", hotTexture = "fx_caustics",
                fillOpacity = 65, otherOpacity = 45, hotOpacity = 50,
                overheal = false, overOpacity = 75, showText = true, textPosition = "outside", textSize = 10,
                particlesFx = true,
            },
            ShieldsInfo = {
                fillTexture = "fx_cracks", overlayAlpha = 0.62, showNumber = true,
                numberPosition = "center", numberSize = 10,
                shieldFx = true, weakenedSoul = true,
            },
            TriggerGlow = {
                style = "blizzard", size = 140, opacity = 100,
            },
            Range = {
                showIn = true, showOut = true, dimIcons = true, size = 22,
            },
            HunterRangeFinder = {
                showRangeText = true,
            },
            StatsInfo = {
                detail = "full", icons = true, bagMarkers = true, bagSpecIcons = true,
                worldMarkers = true, questMarkers = true,
            },
            SpellDamageInfo = {
                button = "total", showEfficiency = true, size = 100,
            },
            ResourceDing = {
                fullSound = true, shardDiamonds = true, dots = true, shards = true, mana = true, animateMarks = true,
            },
            IceHUD = {
                incomingOpacity = 65, hotOpacity = 75, dotOpacity = 85, castOpacity = 85, skullSize = 26,
            },
        },
    },
}

function Presets.Get()
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    local id = type(db) == "table" and db.globalPreset or nil
    if id and Presets.DEFS[id] then return id end
    return "classic"
end

-- The name of a preset, or of the look in use: "Custom" when the profile never took a preset.
function Presets.Label(id)
    if id == nil then
        local db = type(BIT.DB) == "function" and BIT.DB() or nil
        if type(db) == "table" and not Presets.DEFS[db.globalPreset or ""] then return BIT.L("Custom") end
    end
    local def = Presets.DEFS[id or Presets.Get()]
    return BIT.L(def and def.label or "Classic")
end

-- Returns the per-module value table for one global preset (used by module Options.lua PRESETS too).
function Presets.ModuleValues(presetId, moduleName)
    local def = Presets.DEFS[presetId]
    if not def or not def.modules then return nil end
    return def.modules[moduleName]
end

local function storeForModule(name)
    local storeName = BIT.PORTED_STORES and BIT.PORTED_STORES[name]
    if storeName then
        if type(BIT.PortedDB) == "function" then
            local s = BIT.PortedDB(name)
            if type(s) == "table" then return s end
        end
        if type(_G[storeName]) ~= "table" then _G[storeName] = {} end
        return _G[storeName]
    end
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    if type(db) ~= "table" then return nil end
    db.modules = type(db.modules) == "table" and db.modules or {}
    db.modules[name] = type(db.modules[name]) == "table" and db.modules[name] or {}
    return db.modules[name]
end

local function moduleAvailable(name)
    if type(BIT.tabs) == "table" and BIT.tabs[name] ~= nil then return true end
    if type(BIT.modules) == "table" and BIT.modules[name] ~= nil then return true end
    return false
end

local function isRunning(name)
    if type(BIT.IsRunning) == "function" then return BIT.IsRunning(name) end
    return true
end

local function refreshRunningModules()
    local mods = BIT.modules or {}
    if isRunning("DoTInfo") and type(mods.DoTInfo) == "table" then
        if type(mods.DoTInfo.refresh) == "function" then pcall(mods.DoTInfo.refresh) end
    end
    if isRunning("CastPrediction") and type(mods.CastPrediction) == "table" then
        if type(mods.CastPrediction.InvalidateView) == "function" then pcall(mods.CastPrediction.InvalidateView) end
        if type(mods.CastPrediction._refresh) == "function" then pcall(mods.CastPrediction._refresh) end
    end
    if isRunning("HealPrediction") and type(mods.HealPrediction) == "table" then
        if type(mods.HealPrediction.UpdateAll) == "function" then pcall(mods.HealPrediction.UpdateAll) end
    end
    if isRunning("ShieldsInfo") and type(mods.ShieldsInfo) == "table" then
        if type(mods.ShieldsInfo._core) == "table" and type(mods.ShieldsInfo._core.restyleOverlays) == "function" then
            pcall(mods.ShieldsInfo._core.restyleOverlays)
        end
        if type(mods.ShieldsInfo.Update) == "function" then pcall(mods.ShieldsInfo.Update) end
    end
    if isRunning("Range") and type(mods.Range) == "table" then
        if type(mods.Range.Update) == "function" then pcall(mods.Range.Update) end
        if type(mods.Range.RefreshDimming) == "function" then pcall(mods.Range.RefreshDimming) end
    end
    if isRunning("TriggerGlow") and type(mods.TriggerGlow) == "table" then
        if type(mods.TriggerGlow.Apply) == "function" then pcall(mods.TriggerGlow.Apply) end
    end
    if isRunning("HunterRangeFinder") and type(mods.HunterRangeFinder) == "table" then
        local hc = mods.HunterRangeFinder._core
        if type(hc) == "table" then
            if type(hc.reanchorHud) == "function" then pcall(hc.reanchorHud) end
            if type(hc.redrawHud) == "function" then pcall(hc.redrawHud) end
        end
    end
    if isRunning("StatsInfo") and type(mods.StatsInfo) == "table" then
        local st = mods.StatsInfo
        local s = st.settings
        if type(s) == "table" then
            if s.bagMarkers and type(st.EnableBagMarkers) == "function" then pcall(st.EnableBagMarkers)
            elseif s.bagMarkers == false and type(st.DisableBagMarkers) == "function" then pcall(st.DisableBagMarkers) end
            if s.worldMarkers and type(st.EnableWorldMarkers) == "function" then pcall(st.EnableWorldMarkers)
            elseif s.worldMarkers == false and type(st.DisableWorldMarkers) == "function" then pcall(st.DisableWorldMarkers) end
            if s.questMarkers and type(st.EnableQuestMarkers) == "function" then pcall(st.EnableQuestMarkers)
            elseif s.questMarkers == false and type(st.DisableQuestMarkers) == "function" then pcall(st.DisableQuestMarkers) end
        end
        if type(st.RefreshBags) == "function" then pcall(st.RefreshBags, true) end
        if type(st.RefreshWorldMarkers) == "function" then pcall(st.RefreshWorldMarkers) end
    end
    if isRunning("SpellDamageInfo") and type(mods.SpellDamageInfo) == "table" then
        if type(mods.SpellDamageInfo.Refresh) == "function" then pcall(mods.SpellDamageInfo.Refresh) end
    end
    if isRunning("ResourceDing") and type(mods.ResourceDing) == "table" then
        local rd = mods.ResourceDing
        if type(rd.RefreshMarks) == "function" then pcall(rd.RefreshMarks) end
        if type(rd.ResetPowerState) == "function" then pcall(rd.ResetPowerState) end
        if type(rd.ResetMana) == "function" then pcall(rd.ResetMana) end
    end
    if isRunning("IceHUD") and type(mods.IceHUD) == "table" then
        if type(mods.IceHUD.Changed) == "function" then pcall(mods.IceHUD.Changed) end
    end
end

Presets.RefreshModules = refreshRunningModules

local listeners = {}
function Presets.Subscribe(fn)
    if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

local function stampMigrationRevs(modName, store)
    -- Prevent one-time legacy migrations from clobbering preset values if a disabled module is enabled later.
    if modName == "DoTInfo" or modName == "ShieldsInfo" then
        if (tonumber(store.defaultsRev) or 0) < 5 then store.defaultsRev = 5 end
    elseif modName == "HealPrediction" then
        store.heightDefaultVersion = 1
        store.textDefaultVersion = 1
        store.overhealDefaultVersion = 2
    elseif modName == "CastPrediction" then
        store.killingSpellIconDefaultVersion = 1
        store.killIconDefaultVersion = 1
        store.outlineDefaultVersion = 1
        store.labelDefaultVersion = 1
        store.nameplateModeDefaultVersion = 1
        if (tonumber(store.markerStyleVersion) or 0) < 2 then store.markerStyleVersion = 2 end
        store.nameplatesOneSwitch = 1
    elseif modName == "Range" then
        if (tonumber(store.version) or 0) < 4 then store.version = 4 end
    end
end

---------------------------------------------------------------------------------------------
-- Backup of the settings a preset overwrites (db.presetBackup, per profile)
---------------------------------------------------------------------------------------------

local presetKeys -- [module] = { [key] = true }: every setting any of the presets writes
local function keysOfPresets()
    if presetKeys then return presetKeys end
    presetKeys = { CastPrediction = { killIcon = true } } -- not in any preset, but swapped along with the art style
    for _, def in pairs(Presets.DEFS) do
        for modName, values in pairs(def.modules) do
            presetKeys[modName] = presetKeys[modName] or {}
            for k in pairs(values) do presetKeys[modName][k] = true end
        end
    end
    return presetKeys
end

local function captureLook(db)
    local snap = { modules = {}, artStyle = db.artStyle, globalPreset = db.globalPreset, liquid = db.liquid }
    for modName, keys in pairs(keysOfPresets()) do
        if moduleAvailable(modName) then
            local store, values = storeForModule(modName), {}
            for k in pairs(keys) do values[k] = BIT.DeepCopy(store[k]) end
            snap.modules[modName] = values
        end
    end
    local a = type(db.appearance) == "table" and db.appearance or {}
    if type(a.global) == "table" then snap.reducedMotion = a.global.reducedMotion end
    if type(a.modules) == "table" then snap.hunterStyle = BIT.DeepCopy(a.modules.HunterRangeFinder) end
    return snap
end

local function sameValue(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not sameValue(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- Trying one preset after the other keeps the backup of the look the user had before the first of them; only a look
-- changed by hand since the last preset is backed up anew.
local function backupLook(db)
    local now = captureLook(db)
    if type(db.presetBackup) == "table" and sameValue(now, db.presetApplied) then return end
    db.presetBackup = now
end

local function restoreModules(snap)
    for modName, values in pairs(snap.modules) do
        local keys = keysOfPresets()[modName]
        if keys and type(values) == "table" and moduleAvailable(modName) then
            local store = storeForModule(modName)
            for k in pairs(keys) do
                -- A setting that had no value yet: only a module that is not running can do without one.
                if values[k] ~= nil or not isRunning(modName) then store[k] = BIT.DeepCopy(values[k]) end
            end
        end
    end
end

local function notifyChanged(id)
    refreshRunningModules()
    for i = 1, #listeners do pcall(listeners[i], id) end
    if BIT.RefreshSettingsChrome then pcall(BIT.RefreshSettingsChrome) end
end

function Presets.CanRestore()
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    local snap = type(db) == "table" and db.presetBackup or nil
    return type(snap) == "table" and type(snap.modules) == "table"
end

-- Puts back what the last preset overwrote. Settings no preset touches are left as they are now.
function Presets.Restore()
    if not Presets.CanRestore() then
        if BIT.Say then BIT.Say(BIT.L("There are no settings from before a preset to restore.")) end
        return false
    end
    local db = BIT.DB()
    local snap = db.presetBackup
    db.presetBackup, db.presetApplied = nil, nil
    db.globalPreset = snap.globalPreset
    db.liquid = snap.liquid
    restoreModules(snap)
    if BIT.Art and type(BIT.Art.Set) == "function" then
        db.artStyle = snap.artStyle
        pcall(BIT.Art.Set, BIT.Art.Get())
        db.artStyle = snap.artStyle
        restoreModules(snap) -- the art style's listeners swap the modules' kill icons
    end
    if BIT.Style and type(BIT.Style.Set) == "function" then
        local a = type(db.appearance) == "table" and db.appearance or nil
        if a and type(a.modules) == "table" then a.modules.HunterRangeFinder = BIT.DeepCopy(snap.hunterStyle) end
        local motion = snap.reducedMotion
        if motion == nil then motion = BIT.Style.Defaults.reducedMotion end
        pcall(BIT.Style.Set, "*", "reducedMotion", motion) -- tells every module to read its style again
        if snap.reducedMotion == nil and type(db.appearance) == "table" and type(db.appearance.global) == "table" then
            db.appearance.global.reducedMotion = nil
        end
    end
    notifyChanged(snap.globalPreset or "classic")
    if BIT.Say then BIT.Say(BIT.L("Your settings from before the preset are back.")) end
    return true
end

-- Applies a global preset live across all modules, updating module visual keys FIRST,
-- then art style, appearance motion, running overlays, and open settings UI.
function Presets.Apply(id, opts)
    local def = Presets.DEFS[id]
    if not def then return false end
    opts = opts or {}

    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    Presets.MarkSeen()
    if type(db) == "table" then
        backupLook(db)
        db.globalPreset = id
        db.liquid = def.liquid == true
    end

    -- Write per-module settings BEFORE Art.Set / Style.Set so their subscribers read the new preset values.
    for modName, values in pairs(def.modules) do
        if moduleAvailable(modName) then
            local store = storeForModule(modName)
            if type(store) == "table" then
                for k, v in pairs(values) do
                    store[k] = v
                end
                stampMigrationRevs(modName, store)
            end
        end
    end

    if def.artStyle and BIT.Art and type(BIT.Art.Set) == "function" then
        pcall(BIT.Art.Set, def.artStyle)
    end
    if BIT.Style and type(BIT.Style.Set) == "function" then
        -- Clear any stale per-module HunterRangeFinder reducedMotion override so it inherits global reducedMotion.
        if type(db) == "table" and type(db.appearance) == "table" and type(db.appearance.modules) == "table"
            and type(db.appearance.modules.HunterRangeFinder) == "table" then
            db.appearance.modules.HunterRangeFinder.reducedMotion = nil
        end
        pcall(BIT.Style.Set, "*", "reducedMotion", def.globalReducedMotion == true)
        if type(BIT.SetGlobalReducedMotion) == "function" then
            pcall(BIT.SetGlobalReducedMotion, def.globalReducedMotion == true)
        end
        if moduleAvailable("HunterRangeFinder") and type(def.hunterStyle) == "table" then
            for k, v in pairs(def.hunterStyle) do
                pcall(BIT.Style.Set, "HunterRangeFinder", k, v)
            end
        end
    end

    notifyChanged(id)
    if type(db) == "table" then db.presetApplied = captureLook(db) end
    if not opts.silent and BIT.Say then
        BIT.Say(string.format(BIT.L("Applied global preset: %s."), BIT.L(def.label)) .. " "
            .. BIT.L("/upt preset undo brings your previous settings back."))
    end
    return true
end

function Presets.MarkSeen()
    local gdb = type(BIT.GlobalDB) == "function" and BIT.GlobalDB() or nil
    if type(gdb) ~= "table" then return end
    if gdb.presetPickerPending then
        gdb.presetPickerPending = nil
        -- A new profile starts with the Classic look: name it so when the picker is closed without a choice.
        local db = type(BIT.DB) == "function" and BIT.DB() or nil
        if type(db) == "table" and db.globalPreset == nil then db.globalPreset = "classic" end
    end
    gdb.presetPickerVersion = PICKER_VERSION
end

---------------------------------------------------------------------------------------------
-- Live Animated Preset Picker Window (3 side-by-side cards with real animated previews)
---------------------------------------------------------------------------------------------

local picker
local selectedId = "juicy"

local function setTex(tex, path, tiled)
    if tiled then
        tex:SetTexture(path, "REPEAT", "REPEAT")
        tex:SetHorizTile(true)
        tex:SetVertTile(true)
    else
        tex:SetTexture(path)
        tex:SetHorizTile(false)
        tex:SetVertTile(false)
    end
end

-- Builds one interactive preset card with a live animated Enemy Target + Nameplate + Player HP/Mana preview.
-- Shared by the modal Preset Picker and the Overview dashboard (opts.yOffset, opts.flat, opts.compact, opts.activeBadge).
local function buildPresetCard(parent, id, xOffset, cardW, cardH, onSelect, onDouble, opts)
    opts = opts or {}
    local def = Presets.DEFS[id]
    local UI = BIT.UI
    local P = UI and UI.Preview
    local yOffset = opts.yOffset ~= nil and opts.yOffset or -68
    local isFlat = opts.flat == true
    local compact = opts.compact == true

    local card = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    card:SetSize(cardW, cardH)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", xOffset, yOffset)
    card._selected = false
    card._presetId = id

    UI.Backdrop(card, 0.08, isFlat and 0.5 or 0.96, true)
    local function applyCardChrome(selected, hovered)
        if type(card.SetBackdropBorderColor) ~= "function" then return end
        if hovered and not selected then card:SetBackdropBorderColor(0.75, 0.72, 0.55, 1)
        else card:SetBackdropBorderColor(0.5, 0.5, 0.5, 1) end
    end

    local selBorder = CreateFrame("Frame", nil, card, BackdropTemplateMixin and "BackdropTemplate" or nil)
    selBorder:SetAllPoints()
    if type(selBorder.SetBackdrop) == "function" then
        selBorder:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 })
        selBorder:SetBackdropBorderColor(1, 0.82, 0, 1)
    end
    selBorder:Hide()
    card.selBorder = selBorder

    local title = card:CreateFontString(nil, "OVERLAY", compact and "GameFontNormal" or "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, compact and -8 or -10)
    title:SetText(BIT.L(def.label))
    title:SetTextColor(1, 0.82, 0)

    local badge = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    badge:SetPoint("TOPRIGHT", -12, compact and -10 or -13)
    local function paintBadge(selected)
        if selected and opts.activeBadge then
            badge:SetText(BIT.L("Active"))
            badge:SetTextColor(1, 0.82, 0.23)
            return
        end
        badge:SetText(BIT.L(def.badge))
        if id == "juicy" then badge:SetTextColor(1, 0.65, 0.2)
        elseif id == "classic" then badge:SetTextColor(0.55, 0.82, 1)
        else badge:SetTextColor(0.65, 0.72, 0.68) end
    end
    paintBadge(false)

    local tagline = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tagline:SetPoint("TOPLEFT", 12, compact and -25 or -31)
    tagline:SetPoint("RIGHT", -12, 0)
    tagline:SetJustifyH("LEFT")
    tagline:SetWordWrap(false)
    tagline:SetText(BIT.L(def.tagline))
    tagline:SetTextColor(0.8, 0.8, 0.8)

    -- Live preview scene: Enemy Target + Enemy Nameplate + Player HP/Mana at native 1.0 scale.
    local sceneW = math.max(200, cardW - 20)
    local sceneH = 228
    local scene = P and P.Scene(card, sceneW, sceneH) or CreateFrame("Frame", nil, card)
    scene:SetSize(sceneW, sceneH)
    scene:SetPoint("TOP", card, "TOP", 0, compact and -44 or -50)
    -- Particles and crit gushes stay inside the scene box.
    if type(scene.SetClipsChildren) == "function" then scene:SetClipsChildren(true) end
    card.scene = scene

    local barMask = UI and UI.BarMask
    local function barInsets(bar)
        local ins = type(bar) == "table" and bar.uptBarInset
        if type(ins) == "table" then return ins[1] or 0, ins[2] or 0 end
        return 0, 0
    end
    local function maskTex(tex, hostBar)
        if barMask and type(barMask.Apply) == "function" and hostBar then barMask.Apply(tex, hostBar, true) end
    end
    local function maskBarFill(bar, hostBar)
        if barMask and type(barMask.ApplyToBar) == "function" and hostBar then barMask.ApplyToBar(bar, hostBar, true) end
    end
    local function makeDashedEdges(wrap, r, g, b, a)
        local f = CreateFrame("Frame", nil, wrap)
        f:SetAllPoints(wrap)
        local topEdge = f:CreateTexture(nil, "OVERLAY", nil, 2)
        topEdge:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, 0)
        topEdge:SetPoint("TOPRIGHT", wrap, "TOPRIGHT", 0, 0)
        topEdge:SetHeight(1)
        setTex(topEdge, DOT_DIR .. "DashH4", true)
        topEdge:SetVertexColor(r, g, b, a)
        local botEdge = f:CreateTexture(nil, "OVERLAY", nil, 2)
        botEdge:SetPoint("BOTTOMLEFT", wrap, "BOTTOMLEFT", 0, 0)
        botEdge:SetPoint("BOTTOMRIGHT", wrap, "BOTTOMRIGHT", 0, 0)
        botEdge:SetHeight(1)
        setTex(botEdge, DOT_DIR .. "DashH4", true)
        botEdge:SetVertexColor(r, g, b, a)
        return f
    end

    -- Bar texts above every overlay, as on the real frames (overlays are child frames, so they drew over them).
    local function raiseTexts(bar, ...)
        local layer = CreateFrame("Frame", nil, bar)
        layer:SetAllPoints(bar)
        layer:SetFrameLevel(bar:GetFrameLevel() + 12)
        for i = 1, select("#", ...) do
            local fs = select(i, ...)
            if type(fs) == "table" and type(fs.SetParent) == "function" then
                fs:SetParent(layer)
                if type(fs.SetDrawLayer) == "function" then fs:SetDrawLayer("OVERLAY", 7) end
            end
        end
    end

    local animHandles = {}
    local SHIELD_LIQUID = -1 -- no school: names the shield's liquid for Splash
    -- Juicy's bars: the liquids themselves, where they can be drawn; the textures and particles below are the fallback.
    local liquids = {}
    local function addLiquid(parent, tex, size, maskBar, level, school, look, rgb, alpha)
        liquids[#liquids + 1] = { parent = parent, layer = parent, span = tex, mute = tex, size = size, maskBar = maskBar,
            level = level, tuck = level < 3, front = "RIGHT", alpha = alpha or 0.95, preview = true,
            school = school, look = look, rgb = rgb }
    end
    local animState = { t = 0, critTimer = 0, shieldPhase = 0 }

    -- 1) Enemy Target Frame (DoTs + Cast + Skull)
    -- 52% health with DoTs + a cast that meet seamlessly and finish it: the kill skull on the portrait is earned.
    local targetKit = P and P.TargetFrame(scene, { name = "Murloc Raider", level = "12", health = 52 }) or nil
    local tBar = targetKit and targetKit.healthBar
    if targetKit then
        targetKit.frame:SetPoint("TOP", scene, "TOP", 0, 8)
    end

    local dotStrip, castStrip, dotOutline, dotShine, dotSkull, dotSkullPulse, bleedPart, castPart
    if tBar then
        local tTop, tBot = barInsets(tBar)
        local tFill = tBar:GetStatusBarTexture()
        -- DoT segment (Bleed + Shadow), inset to the visible bar interior and clipped by HealthBarMask.
        local dotWrap = CreateFrame("Frame", nil, tBar)
        dotWrap:SetPoint("TOPLEFT", tBar, "TOPLEFT", 2, -tTop)
        dotWrap:SetPoint("BOTTOMLEFT", tBar, "BOTTOMLEFT", 2, tBot)
        dotWrap:SetWidth(37)
        dotWrap:SetFrameLevel(tBar:GetFrameLevel() + 3)

        local bleedTex = dotWrap:CreateTexture(nil, "ARTWORK", nil, 1)
        bleedTex:SetPoint("TOPLEFT", dotWrap, "TOPLEFT", 0, 0)
        bleedTex:SetPoint("BOTTOMLEFT", dotWrap, "BOTTOMLEFT", 0, 0)
        bleedTex:SetWidth(18)

        local shadowTex = dotWrap:CreateTexture(nil, "ARTWORK", nil, 1)
        shadowTex:SetPoint("TOPLEFT", bleedTex, "TOPRIGHT", 0, 0)
        shadowTex:SetPoint("BOTTOMRIGHT", dotWrap, "BOTTOMRIGHT", 0, 0)
        dotStrip = { wrap = dotWrap, bleed = bleedTex, shadow = shadowTex }

        -- Cast segment (Fireball in flight), meeting DoTs cleanly with zero gap right up to the health edge.
        local castWrap = CreateFrame("Frame", nil, tBar)
        castWrap:SetPoint("TOPLEFT", dotWrap, "TOPRIGHT", 0, 0)
        castWrap:SetPoint("BOTTOMRIGHT", tFill, "BOTTOMRIGHT", 0, tBot)
        castWrap:SetFrameLevel(tBar:GetFrameLevel() + 3)
        local castTex = castWrap:CreateTexture(nil, "ARTWORK", nil, 1)
        castTex:SetAllPoints(castWrap)
        local castLbl = castWrap:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        castLbl:SetPoint("CENTER", castWrap, "CENTER", 0, 0)
        castLbl:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 8, "OUTLINE")
        castLbl:SetText("140")
        castStrip = { wrap = castWrap, tex = castTex, label = castLbl }

        -- Kill skull on portrait
        dotSkull = targetKit.frame:CreateTexture(nil, "OVERLAY", nil, 7)
        dotSkull:SetPoint("CENTER", targetKit.portrait, "CENTER", 0, 0)

        if id == "minimal" then
            setTex(bleedTex, WHITE, false)
            bleedTex:SetVertexColor(0.85, 0.22, 0.22, 0.45)
            setTex(shadowTex, WHITE, false)
            shadowTex:SetVertexColor(0.55, 0.28, 0.85, 0.45)
            setTex(castTex, WHITE, false)
            castTex:SetVertexColor(1.0, 0.48, 0.12, 0.45)
            castLbl:Hide()
            dotSkull:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
            dotSkull:SetSize(28, 28)
        elseif id == "classic" then
            setTex(bleedTex, DOT_DIR .. "Stripes", true)
            bleedTex:SetVertexColor(0.92, 0.18, 0.18, 0.95)
            setTex(shadowTex, DOT_DIR .. "Stripes", true)
            shadowTex:SetVertexColor(0.62, 0.28, 0.95, 0.95)
            setTex(castTex, FILL_DIR .. "Fill_bevel", false)
            castTex:SetVertexColor(1.0, 0.50, 0.12, 0.72)
            castLbl:Hide()
            dotSkull:SetTexture(DOT_DIR .. "KillSkull2D")
            dotSkull:SetSize(40, 40)

            dotOutline = makeDashedEdges(dotWrap, 1, 0.25, 0.25, 0.9)
            local shineClip = CreateFrame("Frame", nil, dotWrap)
            shineClip:SetAllPoints(dotWrap)
            shineClip:SetClipsChildren(true)
            dotShine = shineClip:CreateTexture(nil, "OVERLAY", nil, 3)
            dotShine:SetTexture(DOT_DIR .. "Shine")
            dotShine:SetBlendMode("ADD")
            dotShine:SetSize(18, 16)
            dotShine:SetPoint("LEFT", shineClip, "LEFT", -18, 0)
            maskTex(dotShine, tBar)
            dotSkullPulse = true
        else -- juicy
            setTex(bleedTex, FILL_DIR .. "Fill_fx_blood", true)
            bleedTex:SetVertexColor(0.95, 0.16, 0.18, 0.95)
            setTex(shadowTex, FILL_DIR .. "Fill_fx_nebula", true)
            shadowTex:SetVertexColor(0.48, 0.18, 0.82, 0.9)
            setTex(castTex, FILL_DIR .. "Fill_fx_flames", true)
            castTex:SetVertexColor(1.0, 0.50, 0.10, 0.82)
            castLbl:Hide()
            dotSkull:SetTexture(DOT_DIR .. "KillSkull2D")
            dotSkull:SetSize(42, 42)
            dotSkullPulse = true
            addLiquid(dotWrap, bleedTex, tBar, tBar, 3, 1)
            addLiquid(dotWrap, shadowTex, tBar, tBar, 2, 32)
            addLiquid(castWrap, castTex, tBar, tBar, 1, 4)

            if BIT.BarFX then
                -- Strictly separated preview FrameLevels (all strictly < raiseTexts at +12):
                -- dotWrap (+3), castWrap (+3), bleedPart (+9), castPart (+10).
                bleedPart = BIT.BarFX.AttachParticles(dotWrap, { anchorTex = dotWrap, direction = "right", style = "bleed", poolSize = 12, levelOffset = 6, preview = true })
                castPart = BIT.BarFX.AttachParticles(castWrap, { anchorTex = castWrap, direction = "left", style = "fire", poolSize = 10, levelOffset = 7, preview = true })
                bleedPart.cardIcons = { { "bleed", bleedTex }, { "shadow", shadowTex } }
                castPart.cardIcons = { { "fire", castTex } }
                animHandles[#animHandles + 1] = bleedPart
                animHandles[#animHandles + 1] = castPart
            end
        end
        maskTex(bleedTex, tBar)
        maskTex(shadowTex, tBar)
        maskTex(castTex, tBar)
    end

    -- 2) Enemy Nameplate (shows each preset's actual nameplate look: flat vs stripes + gold dashed outline + cast + skull)
    local plateKit = P and P.Nameplate(scene, { width = 190, name = "Murloc Raider", level = "12", health = 52 }) or nil
    local npBar = plateKit and plateKit.bar
    local npOutline, npSkull
    if plateKit and npBar then
        plateKit.frame:SetPoint("TOP", scene, "TOP", 0, -94)
        local npFill = npBar:GetStatusBarTexture()
        local npDotWrap = CreateFrame("Frame", nil, npBar)
        npDotWrap:SetPoint("TOPLEFT", npBar, "TOPLEFT", 0, 0)
        npDotWrap:SetPoint("BOTTOMLEFT", npBar, "BOTTOMLEFT", 0, 0)
        npDotWrap:SetWidth(42)
        npDotWrap:SetFrameLevel(npBar:GetFrameLevel() + 2)

        local npBleed = npDotWrap:CreateTexture(nil, "ARTWORK", nil, 1)
        npBleed:SetPoint("TOPLEFT", npDotWrap, "TOPLEFT", 0, 0)
        npBleed:SetPoint("BOTTOMLEFT", npDotWrap, "BOTTOMLEFT", 0, 0)
        npBleed:SetWidth(20)
        local npShadow = npDotWrap:CreateTexture(nil, "ARTWORK", nil, 1)
        npShadow:SetPoint("TOPLEFT", npBleed, "TOPRIGHT", 0, 0)
        npShadow:SetPoint("BOTTOMRIGHT", npDotWrap, "BOTTOMRIGHT", 0, 0)

        local npCastWrap = CreateFrame("Frame", nil, npBar)
        npCastWrap:SetPoint("TOPLEFT", npDotWrap, "TOPRIGHT", 0, 0)
        npCastWrap:SetPoint("BOTTOMRIGHT", npFill, "BOTTOMRIGHT", 0, 0)
        npCastWrap:SetFrameLevel(npBar:GetFrameLevel() + 2)
        local npCastTex = npCastWrap:CreateTexture(nil, "ARTWORK", nil, 1)
        npCastTex:SetAllPoints(npCastWrap)

        npSkull = plateKit.frame:CreateTexture(nil, "OVERLAY", nil, 7)
        if plateKit.levelBadge then
            npSkull:SetPoint("LEFT", plateKit.levelBadge, "RIGHT", 2, 0)
        else
            npSkull:SetPoint("LEFT", npBar, "RIGHT", 4, 0)
        end

        if id == "minimal" then
            setTex(npBleed, WHITE, false)
            npBleed:SetVertexColor(0.85, 0.22, 0.22, 0.45)
            setTex(npShadow, WHITE, false)
            npShadow:SetVertexColor(0.55, 0.28, 0.85, 0.45)
            setTex(npCastTex, WHITE, false)
            npCastTex:SetVertexColor(1.0, 0.48, 0.12, 0.45)
            npSkull:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
            npSkull:SetSize(16, 16)
        elseif id == "classic" then
            setTex(npBleed, DOT_DIR .. "Stripes", true)
            npBleed:SetVertexColor(0.92, 0.18, 0.18, 0.85)
            setTex(npShadow, DOT_DIR .. "Stripes", true)
            npShadow:SetVertexColor(0.62, 0.28, 0.95, 0.85)
            setTex(npCastTex, FILL_DIR .. "Fill_bevel", false)
            npCastTex:SetVertexColor(1.0, 0.50, 0.12, 0.75)
            npOutline = makeDashedEdges(npDotWrap, 1, 0.82, 0.15, 0.9)
            npSkull:SetTexture(DOT_DIR .. "KillSkull2D")
            npSkull:SetSize(20, 20)
        else -- juicy
            setTex(npBleed, FILL_DIR .. "Fill_fx_blood", true)
            npBleed:SetVertexColor(0.95, 0.16, 0.18, 0.92)
            setTex(npShadow, FILL_DIR .. "Fill_fx_nebula", true)
            npShadow:SetVertexColor(0.48, 0.18, 0.85, 0.9)
            setTex(npCastTex, FILL_DIR .. "Fill_fx_flames", true)
            npCastTex:SetVertexColor(1.0, 0.50, 0.10, 0.84)
            npSkull:SetTexture(DOT_DIR .. "KillSkull2D")
            npSkull:SetSize(22, 22)
            addLiquid(npDotWrap, npBleed, npBar, nil, 3, 1)
            addLiquid(npDotWrap, npShadow, npBar, nil, 2, 32)
            addLiquid(npCastWrap, npCastTex, npBar, nil, 1, 4)
            if BIT.BarFX then
                -- Nameplate preview levels: npDotWrap (+2), npCastWrap (+2), npCastPart (+8).
                local npCastPart = BIT.BarFX.AttachParticles(npCastWrap, { anchorTex = npCastWrap, direction = "left", style = "fire", poolSize = 6, levelOffset = 6, preview = true })
                npCastPart.cardIcons = { { "bleed", npBleed }, { "shadow", npShadow }, { "fire", npCastTex } }
                animHandles[#animHandles + 1] = npCastPart
            end
        end
    end

    -- 3) Player Frame (Incoming Heal / HoT + Shield + Weakened Soul)
    local playerKit = P and P.PlayerFrame(scene, { name = "You", health = 54, mana = 68 }) or nil
    local pBar = playerKit and playerKit.healthBar
    local healPart, healStyle, shieldBar, shieldNum, shieldPart, soulFx
    if playerKit and pBar then
        playerKit.frame:SetPoint("TOP", scene, "TOP", -4, -132)
        -- Your own face on the player frame, not the mock's murloc.
        if type(SetPortraitTexture) == "function" and playerKit.portrait
            and pcall(SetPortraitTexture, playerKit.portrait, "player") then
            playerKit.portrait:SetTexCoord(0, 1, 0, 1)
        end

        local pTop, pBot = barInsets(pBar)
        local pFill = pBar:GetStatusBarTexture()

        -- Incoming heal band inset strictly to the visible 14px bar interior & masked by HealthBarMask.
        local healWrap = CreateFrame("Frame", nil, pBar)
        healWrap:SetPoint("TOPLEFT", pFill, "TOPRIGHT", 0, -pTop)
        healWrap:SetPoint("BOTTOMLEFT", pFill, "BOTTOMRIGHT", 0, pBot)
        healWrap:SetWidth(34)
        healWrap:SetFrameLevel(pBar:GetFrameLevel() + 2)
        local healTex = healWrap:CreateTexture(nil, "ARTWORK", nil, 1)
        healTex:SetAllPoints(healWrap)
        local healNum = pBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        healNum:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 9, "OUTLINE")
        healNum:SetPoint("LEFT", pBar, "RIGHT", 4, -1)
        healNum:SetTextColor(0.35, 1, 0.45)
        healNum:SetText("+180")

        -- Shield bar inset to the visible bar interior & clipped by HealthBarMask (never bleeds into "You" or mana divider).
        shieldBar = CreateFrame("StatusBar", nil, pBar)
        shieldBar:SetPoint("TOPLEFT", pBar, "TOPLEFT", 0, -pTop)
        shieldBar:SetPoint("BOTTOMRIGHT", pBar, "BOTTOMRIGHT", 0, pBot)
        shieldBar:SetFrameLevel(pBar:GetFrameLevel() + 6)
        shieldBar:SetMinMaxValues(0, 100)
        shieldBar:SetValue(42)
        shieldNum = pBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        shieldNum:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 9, "OUTLINE")
        shieldNum:SetPoint("CENTER", pBar, "CENTER", 0, -1)
        shieldNum:SetText("420")

        if id == "minimal" then
            setTex(healTex, WHITE, false)
            healTex:SetVertexColor(0.3, 0.95, 0.4, 0.40)
            healNum:Hide()
            shieldBar:SetStatusBarTexture(WHITE)
            shieldBar:SetStatusBarColor(0.45, 0.75, 1.0, 0.35)
            shieldNum:Hide()
        elseif id == "classic" then
            setTex(healTex, "Interface\\TargetingFrame\\UI-StatusBar", false)
            healTex:SetVertexColor(0.3, 0.95, 0.4, 0.58)
            healNum:Show()
            shieldBar:SetStatusBarTexture(DOT_DIR .. "Stripes")
            local stex = shieldBar:GetStatusBarTexture()
            if stex then setTex(stex, DOT_DIR .. "Stripes", true) end
            shieldBar:SetStatusBarColor(0.45, 0.75, 1.0, 0.52)
            shieldNum:Show()
        else -- juicy
            setTex(healTex, FILL_DIR .. "Fill_fx_caustics", true)
            healTex:SetVertexColor(0.32, 0.98, 0.46, 0.68)
            healNum:Show()
            addLiquid(healWrap, healTex, pBar, pBar, 3, 0, "nature", { 0.32, 0.98, 0.46 })
            shieldBar:SetStatusBarTexture(FILL_DIR .. "Fill_fx_cracks")
            local stex = shieldBar:GetStatusBarTexture()
            if stex then setTex(stex, FILL_DIR .. "Fill_fx_cracks", true) end
            shieldBar:SetStatusBarColor(0.48, 0.80, 1.0, 0.64)
            addLiquid(shieldBar, stex, shieldBar, pBar, 1, SHIELD_LIQUID, "shield", { 0.48, 0.80, 1.0 }, 0.78)
            shieldNum:Show()

            if BIT.BarFX then
                -- Player preview levels (strictly < raiseTexts at +12):
                -- healWrap (+2), shieldBar (+6), shieldPart (+8), healPart (+9), soulFx (+10).
                local cls = BIT.PlayerClass and BIT.PlayerClass() or nil
                healStyle = (cls == "DRUID" or cls == "SHAMAN") and "nature_heal" or "holy"
                healPart = BIT.BarFX.AttachParticles(healWrap, { anchorTex = healTex, direction = "right", style = healStyle, poolSize = 10, levelOffset = 7, preview = true })
                healPart.cardIcons = { { "heal", healTex } }
                shieldPart = BIT.BarFX.AttachParticles(pBar, { anchorTex = stex, direction = "right", style = "shield", poolSize = 14, levelOffset = 8, preview = true })
                shieldPart.cardIcons = { { "shield", stex } }
                -- Weakened Soul is a priest's cue (when Power Word: Shield can go up again): shown to priests only.
                if BIT.PlayerClass and BIT.PlayerClass() == "PRIEST" then
                    soulFx = BIT.BarFX.AttachWeakenedSoul(pBar, { preview = true, levelOffset = 10 })
                end
                animHandles[#animHandles + 1] = shieldPart
            end
        end
        maskTex(healTex, pBar)
        maskBarFill(shieldBar, pBar)
    end

    if tBar then raiseTexts(tBar, targetKit.healthPercent, targetKit.healthValue) end
    if pBar then raiseTexts(pBar, playerKit.healthPercent, playerKit.healthValue, shieldNum) end

    -- Bullet list summarizing what this preset turns on (omitted in compact Overview cards)
    if not compact then
        local by = -286
        for _, line in ipairs(def.bullets) do
            local fs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("TOPLEFT", 14, by)
            fs:SetWidth(cardW - 26)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(true)
            fs:SetText("• " .. BIT.L(line))
            fs:SetTextColor(0.86, 0.88, 0.90)
            by = by - math.max(24, math.ceil((fs:GetStringHeight() or 20) + 6))
        end
    end

    function card:SetSelected(on)
        on = on == true
        self._selected = on
        selBorder:SetShown(on)
        self:SetAlpha(on and 1 or (compact and 0.90 or 0.86))
        title:SetTextColor(1, on and 0.90 or 0.84, on and 0.44 or 0.36)
        paintBadge(on)
        applyCardChrome(on, false)
    end

    -- On a liquid the particles are the schools' icons, as in play.
    local function iconsOnly(part, liquid)
        if not part then return end
        local icons = liquid and part.cardIcons
        if not icons then part:ClearIcons() return end
        part:SetIcon(nil)
        for _, icon in ipairs(icons) do part:AddIcon(icon[1], icon[2]) end
    end

    -- True when the liquids draw the bars.
    local function syncLiquids(on)
        local LiquidFX = BIT.LiquidFX
        if not LiquidFX or #liquids == 0 then return false end
        if not on or not LiquidFX.Can() then
            LiquidFX.Drop(liquids)
            return false
        end
        for i, o in ipairs(liquids) do
            o.theme = o.theme or LiquidFX.Theme(o.school, o.rgb, false, o.look)
            LiquidFX.Sync(liquids, i, o)
        end
        return LiquidFX.Has(liquids)
    end

    -- Card live animation loop (runs ONLY while picker is visible)
    function card:SetAnimationsRunning(on)
        animState.liquid = syncLiquids(on)
        animState.sync = 0
        for i = 1, #animHandles do
            local h = animHandles[i]
            iconsOnly(h, animState.liquid)
            if not on and type(h.Stop) == "function" then h:Stop() else h:SetEnabled(on) end
        end
        iconsOnly(healPart, animState.liquid)
        if healPart and not on then
            if type(healPart.Stop) == "function" then healPart:Stop() else healPart:SetEnabled(false) end
        end
        animState.hotOn = false
        if soulFx then soulFx:SetPreviewCycle(on) end
        if on then
            animState.t, animState.critTimer, animState.shieldPhase = 0, 1.6, 0
            if shieldBar then shieldBar:Show(); shieldBar:SetValue(42) end
            if shieldNum and id ~= "minimal" then shieldNum:SetText("420"); shieldNum:Show() end
        end
    end

    function card:StepPreview(dt)
        animState.t = animState.t + dt
        if dotSkull and dotSkullPulse then
            local base = id == "juicy" and 42 or 40
            local sc = 1 + 0.08 * math.sin(animState.t * 4.2)
            dotSkull:SetSize(base * sc, base * sc)
        end
        if dotShine then
            local cyc = animState.t % 2.8
            if cyc < 0.7 then
                dotShine:Show()
                dotShine:ClearAllPoints()
                dotShine:SetPoint("LEFT", dotStrip.wrap, "LEFT", -18 + (cyc / 0.7) * 96, 0)
            else
                dotShine:Hide()
            end
        end
        if dotOutline or npOutline then
            local a = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(animState.t * 3.5))
            if dotOutline then dotOutline:SetAlpha(a) end
            if npOutline then npOutline:SetAlpha(a) end
        end
        if npSkull and dotSkullPulse then
            local base = id == "juicy" and 22 or 20
            local sc = 1 + 0.08 * math.sin(animState.t * 4.2)
            npSkull:SetSize(base * sc, base * sc)
        end
        if #liquids > 0 then
            -- Again now and then: a card out of sight for a while loses its liquids, and reduced motion may change.
            animState.sync = (animState.sync or 0) + dt
            if animState.sync >= 0.5 then
                animState.sync = 0
                if syncLiquids(true) ~= animState.liquid then self:SetAnimationsRunning(true) end
            end
        end
        if id == "juicy" then
            -- A heal over time lands every 6 s: one burst, then particles rise for its few ticks and stop.
            if healPart then
                local hp = animState.t % 6.0
                local hotOn = hp >= 0.6 and hp < 3.6
                if hotOn ~= animState.hotOn then
                    animState.hotOn = hotOn
                    healPart:SetEnabled(hotOn)
                    if hotOn then
                        if animState.liquid then BIT.LiquidFX.Splash(liquids, 0.5, false, 0) end
                        healPart:Burst(5, 0.9)
                    end
                end
            end
            -- Periodic bleed crit gush every ~3.2s
            animState.critTimer = animState.critTimer + dt
            if animState.critTimer >= 3.2 then
                animState.critTimer = 0
                if animState.liquid then
                    BIT.LiquidFX.Splash(liquids, 0.6, true, 1)
                    if bleedPart then bleedPart:IconBurst("bleed", 4) end
                elseif bleedPart then
                    bleedPart:TriggerCrit()
                end
            end
            -- Periodic shield absorb hit -> shatter -> reform every 5.0s
            local sp = animState.t % 5.0
            if sp < 1.8 then
                if animState.shieldPhase ~= 1 then
                    animState.shieldPhase = 1
                    if shieldBar then shieldBar:Show(); shieldBar:SetValue(42) end
                    if shieldNum then shieldNum:SetText("420"); shieldNum:Show() end
                    if animState.liquid and shieldPart then shieldPart:IconBurst("shield", 1) end
                end
            elseif sp < 2.8 then
                if animState.shieldPhase ~= 2 then
                    animState.shieldPhase = 2
                    if shieldBar then shieldBar:SetValue(22) end
                    if shieldNum then shieldNum:SetText("220"); shieldNum:Show() end
                    if animState.liquid then BIT.LiquidFX.Splash(liquids, 0.7, false, SHIELD_LIQUID) end
                    if shieldPart then shieldPart:TriggerAbsorb() end
                end
            elseif sp < 4.2 then
                if animState.shieldPhase ~= 3 then
                    animState.shieldPhase = 3
                    if shieldBar then shieldBar:Hide() end
                    if shieldNum then shieldNum:Hide() end
                    if shieldPart then shieldPart:TriggerShatter() end
                end
            end
        end
    end

    local lastClickAt = 0
    card:SetScript("OnClick", function()
        local now = GetTime and GetTime() or 0
        if onSelect then onSelect(id) end
        if onDouble and now - lastClickAt < 0.35 then onDouble(id) end
        lastClickAt = now
    end)
    card:SetScript("OnEnter", function()
        if not card._selected then applyCardChrome(false, true) end
    end)
    card:SetScript("OnLeave", function()
        if not card._selected then applyCardChrome(false, false) end
    end)

    return card
end

Presets.BuildCard = buildPresetCard

local function createPicker()
    local UI = BIT.UI
    local W, H = 860, 556
    local f = CreateFrame("Frame", "UsefulPlatesAndTooltipsPresetPicker", UIParent,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    if type(f.SetToplevel) == "function" then f:SetToplevel(true) end
    f:SetFrameLevel(40)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    UI.DialogBackdrop(f)

    local heading = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 18, -14)
    heading:SetText(BIT.L("DoesItDiePlus — Choose Your Visual Preset"))
    heading:SetTextColor(1, 0.82, 0)

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", 18, -38)
    sub:SetPoint("RIGHT", -44, 0)
    sub:SetJustifyH("LEFT")
    sub:SetText(BIT.L("Pick a consistent look across every module (DoTs, Casts, Heals, Shields, Glows & Tooltips). "
        .. "Your enabled modules and learned combat data stay untouched. Reopen anytime with /upt preset."))
    sub:SetTextColor(0.85, 0.85, 0.85)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function()
        Presets.MarkSeen()
        f:Hide()
    end)

    local cards = {}
    local applyBtn
    local function selectPreset(id)
        selectedId = id
        for cid, card in pairs(cards) do
            if type(card.SetSelected) == "function" then
                card:SetSelected(cid == id)
            else
                local on = cid == id
                card.selBorder:SetShown(on)
                card:SetAlpha(on and 1 or 0.86)
                if not on then UI.Backdrop(card, 0.08, 0.96, true) end
            end
        end
        if applyBtn then
            applyBtn:SetText(string.format(BIT.L("Apply %s"), BIT.L(Presets.DEFS[id].label)))
            local fs = applyBtn.GetFontString and applyBtn:GetFontString()
            local tw = fs and fs.GetStringWidth and fs:GetStringWidth() or 120
            applyBtn:SetWidth(math.max(150, math.ceil(tw) + 28))
        end
    end

    local function commitPreset(id)
        Presets.Apply(id or selectedId)
        f:Hide()
    end

    local gap = 12
    local margin = 16
    local cardW = math.floor((W - margin * 2 - gap * 2) / 3)
    local cardH = 428
    for idx, id in ipairs(Presets.ORDER) do
        local x = margin + (idx - 1) * (cardW + gap)
        cards[id] = buildPresetCard(f, id, x, cardW, cardH, selectPreset, commitPreset)
    end

    applyBtn = UI.Button(f, BIT.L("Apply Juicy"), 160, function() commitPreset(selectedId) end)
    applyBtn:SetHeight(28)
    applyBtn:SetPoint("BOTTOMRIGHT", -18, 16)

    local keepBtn = UI.Button(f, BIT.L("Keep current settings"), 170, function()
        Presets.MarkSeen()
        f:Hide()
    end)
    keepBtn:SetHeight(28)
    keepBtn:SetPoint("RIGHT", applyBtn, "LEFT", -10, 0)
    f.keepBtn = keepBtn

    local footerHint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerHint:SetPoint("BOTTOMLEFT", 18, 24)
    footerHint:SetText(BIT.L("Tip: You can still customize individual modules in /upt afterwards."))

    local restoreBtn = UI.Button(f, BIT.L("Restore my previous settings"), 220, function()
        Presets.Restore()
        f:Hide()
    end)
    restoreBtn:SetHeight(28)
    restoreBtn:SetPoint("BOTTOMLEFT", 18, 16)

    -- Single picker preview tick (stops automatically when hidden)
    local previewTick = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        previewTick = previewTick + (elapsed or 0)
        if previewTick < 0.033 then return end
        local dt = math.min(previewTick, 0.05)
        previewTick = 0
        for _, card in pairs(cards) do card:StepPreview(dt) end
    end)
    f:SetScript("OnShow", function(self)
        if UIParent and type(UIParent.GetWidth) == "function" then
            local uw, uh = UIParent:GetWidth() or 1200, UIParent:GetHeight() or 800
            if uw > 0 and uh > 0 then
                self:SetScale(math.min(1, (uw - 32) / W, (uh - 32) / H))
            end
        end
        local canRestore = Presets.CanRestore()
        restoreBtn:SetShown(canRestore)
        footerHint:SetShown(not canRestore)
        for _, card in pairs(cards) do card:SetAnimationsRunning(true) end
        selectPreset(selectedId)
    end)
    f:SetScript("OnHide", function()
        for _, card in pairs(cards) do card:SetAnimationsRunning(false) end
    end)

    if UI.CloseOnEscape then
        UI.CloseOnEscape(f, function()
            Presets.MarkSeen()
            f:Hide()
        end)
    end
    if BIT.GamePadUI then
        BIT.GamePadUI.Attach(f, function(self, key)
            if key == "PAD2" then
                Presets.MarkSeen()
                self:Hide()
                return true
            end
            return BIT.GamePadUI.Navigate(self, key)
        end)
    end

    f.selectPreset = selectPreset
    f:Hide()
    picker = f
    return f
end

function Presets.OpenPicker(firstRun)
    if BIT.InCombat and BIT.InCombat() and firstRun then return false end
    local f = picker or createPicker()
    selectedId = firstRun and "juicy" or Presets.Get()
    if f.keepBtn then
        f.keepBtn:SetText(firstRun and BIT.L("Keep current settings") or BIT.L("Cancel"))
    end
    f.selectPreset(selectedId)
    f:Show()
    if type(f.Raise) == "function" then f:Raise() end
    return true
end

---------------------------------------------------------------------------------------------
-- Slash command (/upt preset [minimal|classic|juicy|undo]) & one-time auto-popup of a new installation
---------------------------------------------------------------------------------------------

if BIT.RegisterCommand then
    BIT.RegisterCommand("preset", function(rest)
        local word = type(rest) == "string" and rest:match("^%s*(%S+)") or nil
        word = word and word:lower() or nil
        if word and Presets.DEFS[word] then
            Presets.Apply(word)
            return
        end
        if word == "undo" or word == "restore" then
            Presets.Restore()
            return
        end
        Presets.OpenPicker(false)
    end)
    BIT.RegisterCommand("presets", function(rest)
        if BIT.commands and BIT.commands.preset then BIT.commands.preset(rest) end
    end)
end

local pendingAutoPopup = false
local bootFrame = CreateFrame("Frame")
bootFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
bootFrame:RegisterEvent("PLAYER_REGEN_ENABLED")

local function maybeShowFirstRunPicker()
    if picker and picker:IsShown() then return end
    local gdb = type(BIT.GlobalDB) == "function" and BIT.GlobalDB() or nil
    if type(gdb) ~= "table" then return end
    if gdb.presetPickerVersion == PICKER_VERSION then
        pendingAutoPopup = false
        return
    end
    if not gdb.presetPickerPending then
        -- An existing user has a look already: say that presets exist, never put a dialog in front of it.
        Presets.MarkSeen()
        if BIT.Say then BIT.Say(BIT.L("New: ready-made visual presets. Your settings are unchanged; /upt preset shows them.")) end
        return
    end
    if BIT.InCombat and BIT.InCombat() then
        pendingAutoPopup = true
        return
    end
    pendingAutoPopup = false
    Presets.OpenPicker(true)
end

bootFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
        local gdb = type(BIT.GlobalDB) == "function" and BIT.GlobalDB() or nil
        if type(gdb) ~= "table" or gdb.presetPickerVersion == PICKER_VERSION then return end
        if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
            C_Timer.After(1.5, maybeShowFirstRunPicker)
        else
            maybeShowFirstRunPicker()
        end
    elseif event == "PLAYER_REGEN_ENABLED" and pendingAutoPopup then
        maybeShowFirstRunPicker()
    end
end)
