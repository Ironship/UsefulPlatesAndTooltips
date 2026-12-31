-- UsefulPlatesAndTooltips: Smooth Animated Bars compatibility & live data-provider bridge (BIT.SmoothBridge).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- When Smooth Animated Bars (https://github.com/Jordanburch101/smooth-animated-bars) is loaded alongside
-- DoesItDiePlus, this bridge lets DoesItDiePlus act as a live data provider via SAB's public
-- `SmoothAnimatedBars.AddBar(bar, unit, kind, options)` API:
--   * Zero changes required in Smooth Animated Bars.
--   * Uses dedicated mirror StatusBars owned by this bridge (never touches DoesItDiePlus's internal
--     invisible layout StatusBars, so toggling SAB off restores native fills with zero side effects).
--   * Passes unit = "none", kind = "power" so SAB never detaches its own nameplate health liquid,
--     never triggers Warrior Rage Fury, and never attaches duplicate SAB DoT/Heal markers on top.
--   * Supports up to 2 stacked DoT school bars (wavy SAB front meeting the second school cleanly),
--     plus CastPrediction, ManaCost, HealPrediction, Overheal water ("tidal"), and Drink water.
--   * Never mutates SmoothAnimatedBarsDB; only reads it defensively to report overlapping settings.

local _, BIT = ...
if not BIT then return end

local Bridge = {}
BIT.SmoothBridge = Bridge

local band = bit and bit.band
local min = math.min
local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame
local isSecret = BIT.IsSecret or function(v)
    return type(issecretvalue) == "function" and issecretvalue(v) or false
end

local MAX_SAB_PLATES = 8
local MAX_SAB_GROUP = 10

-- Weak-keyed owner -> { [slotKey] = entry }, plus active plate & group claim maps.
local owners = setmetatable({}, { __mode = "k" })
local allMirrors = {}
local plateClaims = setmetatable({}, { __mode = "k" })
local groupClaims = setmetatable({}, { __mode = "k" })
local refreshListeners = {}
local callbackRegistered = false
local cachedThemes = nil
local warnedOverlap = false

local function sabApi()
    local api = rawget(_G, "SmoothAnimatedBars")
    if type(api) == "table" and type(api.AddBar) == "function" and type(api.RemoveBar) == "function" then
        return api
    end
    return nil
end

function Bridge.IsInstalled()
    return sabApi() ~= nil
end

function Bridge.UserEnabled()
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    return not (type(db) == "table" and db.smoothBridge == false)
end

function Bridge.SetUserEnabled(on)
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    if type(db) == "table" then
        db.smoothBridge = on and true or false
    end
    if not Bridge.IsEnabled() then
        Bridge.ReleaseAll()
    end
    Bridge.NotifyRefresh()
end

function Bridge.IsExternalEnabled()
    local api = sabApi()
    if not api then return false end
    if type(api.IsEnabled) ~= "function" then return true end
    local ok, enabled = pcall(api.IsEnabled)
    return ok and enabled == true
end

function Bridge.IsEnabled()
    return Bridge.UserEnabled() and Bridge.IsExternalEnabled()
end

function Bridge.RegisterRefresh(fn)
    if type(fn) ~= "function" then return end
    for i = 1, #refreshListeners do
        if refreshListeners[i] == fn then return end
    end
    refreshListeners[#refreshListeners + 1] = fn
end

function Bridge.NotifyRefresh()
    for i = 1, #refreshListeners do
        pcall(refreshListeners[i])
    end
end

local function ensureCallback()
    if callbackRegistered then return end
    local api = sabApi()
    if not api or type(api.RegisterCallback) ~= "function" then return end
    local ok = pcall(api.RegisterCallback, function(ev, on)
        if ev == "enabled" then
            if not on then Bridge.ReleaseAll() end
            Bridge.NotifyRefresh()
        end
    end)
    if ok then callbackRegistered = true end
end

-- Returns a set of valid Smooth Animated Bars theme keys (cached once per session).
local function validThemes()
    if cachedThemes ~= nil then return cachedThemes end
    local api = sabApi()
    if not api or type(api.GetThemes) ~= "function" then return nil end
    local ok, list = pcall(api.GetThemes)
    if not ok or type(list) ~= "table" then return nil end
    local set = {}
    for i = 1, #list do
        if type(list[i]) == "string" then set[list[i]] = true end
    end
    cachedThemes = set
    return set
end

-- Maps a WoW spell school / special FX key to a Smooth Animated Bars theme key (validated against SAB).
function Bridge.ThemeForSchool(school, isHeal, isCast, isLightning)
    local key
    if isLightning then
        key = "netherstorm"
    elseif type(school) == "string" then
        local s = school:lower()
        if s == "water" or s == "overheal" or s == "mana" then key = "tidal"
        elseif s == "drink" then key = "nagrand"
        elseif s == "food" then key = "honey"
        elseif s == "bandage" or s == "nature_heal" then key = "nature"
        elseif s == "holy" then key = "holy"
        elseif s == "fire" then key = "fire"
        elseif s == "frost" then key = "frost"
        elseif s == "shadow" then key = "shadow"
        elseif s == "arcane" then key = "arcane"
        elseif s == "bleed" or s == "physical" then key = isCast and "spellfire" or "blood"
        elseif s == "poison" or s == "nature" then key = isHeal and "nature" or (isCast and "emerald" or "plague")
        elseif s == "lightning" then key = "netherstorm"
        end
    elseif type(school) == "number" and not isSecret(school) then
        if school == 1 then key = isCast and "spellfire" or "blood"
        elseif school == 2 or (band and band(school, 2) ~= 0) then key = "holy"
        elseif school == 4 or (band and band(school, 4) ~= 0) then key = "fire"
        elseif school == 8 or (band and band(school, 8) ~= 0) then
            key = isHeal and "nature" or (isCast and "emerald" or "plague")
        elseif school == 16 or (band and band(school, 16) ~= 0) then key = "frost"
        elseif school == 32 or (band and band(school, 32) ~= 0) then key = "shadow"
        elseif school == 64 or (band and band(school, 64) ~= 0) then key = "arcane"
        end
    end
    if not key then key = isHeal and "holy" or (isCast and "spellfire" or "shadow") end
    local set = validThemes()
    if set and not set[key] then return nil end
    return key
end

-- Rich contrasting secondary SAB theme for two same-school DoTs in "each" mode (avoids washed-out pastel RGB).
function Bridge.SecondaryThemeForSchool(school)
    local key
    if type(school) == "number" and not isSecret(school) then
        if school == 1 then key = "crimson"
        elseif school == 2 or (band and band(school, 2) ~= 0) then key = "honey"
        elseif school == 4 or (band and band(school, 4) ~= 0) then key = "lava"
        elseif school == 8 or (band and band(school, 8) ~= 0) then key = "fel"
        elseif school == 16 or (band and band(school, 16) ~= 0) then key = "tidal"
        elseif school == 32 or (band and band(school, 32) ~= 0) then key = "void"
        elseif school == 64 or (band and band(school, 64) ~= 0) then key = "netherstorm"
        end
    end
    if not key then return nil end
    local set = validThemes()
    if set and not set[key] then return nil end
    return key
end

local function claimBudget(map, maxCount, owner, isPriority, onEvict)
    if not owner or not Bridge.IsEnabled() then return false end
    local existing = map[owner]
    if existing then
        existing.active = true
        existing.priority = isPriority == true
        if onEvict then existing.onEvict = onEvict end
        return true
    end
    local count, victim, victimInfo = 0, nil, nil
    for other, info in pairs(map) do
        if not info.active then
            map[other] = nil
        else
            count = count + 1
            if not victim and not info.priority then victim, victimInfo = other, info end
        end
    end
    if count >= maxCount then
        if isPriority and victim then
            Bridge.ReleaseOwner(victim)
            if victimInfo and type(victimInfo.onEvict) == "function" then
                pcall(victimInfo.onEvict, victim)
            end
        else
            return false
        end
    end
    map[owner] = { active = true, priority = isPriority == true, onEvict = onEvict }
    return true
end

-- Caps concurrent SAB nameplate mirrors so large pulls stay smooth; the target's plate always wins a slot.
function Bridge.ClaimPlate(owner, isTarget, onEvict)
    return claimBudget(plateClaims, MAX_SAB_PLATES, owner, isTarget, onEvict)
end

-- Caps concurrent SAB party/raid mirrors so 40-man raids stay smooth while 5-man parties always fit.
function Bridge.ClaimGroup(owner, isPriority, onEvict)
    return claimBudget(groupClaims, MAX_SAB_GROUP, owner, isPriority, onEvict)
end

local function safeMask(maskBar)
    if not maskBar or not (BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.Find) == "function") then
        return nil
    end
    local ok, mask = pcall(BIT.UI.BarMask.Find, maskBar)
    if not ok or isSecret(mask) or type(mask) ~= "table" then return nil end
    if type(mask.GetObjectType) ~= "function" then return nil end
    local okT, t = pcall(mask.GetObjectType, mask)
    if not okT or isSecret(t) or t ~= "MaskTexture" then return nil end
    return mask
end

local function hideEntry(entry, removeFromSab)
    if not entry or not entry.bar then return end
    if entry.shown then
        entry.shown = false
        pcall(entry.bar.Hide, entry.bar)
    end
    if removeFromSab and entry.added then
        local api = sabApi()
        if api then pcall(api.RemoveBar, entry.bar) end
        entry.added = false
        entry.theme, entry.mask, entry.spill = nil, nil, nil
    end
end

-- Syncs one mirror StatusBar to Smooth Animated Bars. Returns true iff SAB is live and drawing its liquid.
function Bridge.SyncBar(owner, slotKey, spec)
    ensureCallback()
    local slots = owners[owner]
    local entry = slots and slots[slotKey]
    if not spec or not spec.active or not Bridge.IsEnabled() then
        if entry then hideEntry(entry, not Bridge.IsEnabled()) end
        return false
    end
    local alpha = spec.alpha
    if type(alpha) == "number" and not isSecret(alpha) and alpha <= 0.01 then
        if entry then hideEntry(entry, false) end
        return false
    end
    local api = sabApi()
    if not api then return false end
    local parent = spec.parent
    local anchorBar = spec.anchorBar
    if isSecret(parent) or type(parent) ~= "table" or isSecret(anchorBar) or type(anchorBar) ~= "table" then
        if entry then hideEntry(entry, false) end
        return false
    end
    -- Smooth Animated Bars only animates horizontal bars; decline vertical bars cleanly so native fills stay up.
    local vertical = spec.vertical == true
    if not vertical and type(anchorBar.GetOrientation) == "function" then
        local okO, orient = pcall(anchorBar.GetOrientation, anchorBar)
        if okO and not isSecret(orient) and orient == "VERTICAL" then vertical = true end
    end
    if vertical then
        if entry then hideEntry(entry, false) end
        return false
    end

    if not entry then
        local okNew, bar = pcall(createOverlayFrame, "StatusBar", nil, parent)
        if not okNew or type(bar) ~= "table" then return false end
        pcall(bar.SetStatusBarTexture, bar, WHITE)
        pcall(bar.SetMinMaxValues, bar, 0, 1)
        pcall(bar.SetValue, bar, 0)
        pcall(bar.Hide, bar)
        if BIT.OwnOverlays then BIT.OwnOverlays[bar] = true end
        entry = { bar = bar, parent = parent, anchorBar = anchorBar, shown = false, added = false }
        if not slots then
            slots = {}
            owners[owner] = slots
        end
        slots[slotKey] = entry
        allMirrors[#allMirrors + 1] = entry
        bar:SetAllPoints(anchorBar)
    else
        if entry.parent ~= parent then
            local blocked = false
            if type(InCombatLockdown) == "function" and InCombatLockdown() == true
                and type(parent.IsProtected) == "function" then
                local okP, prot = pcall(parent.IsProtected, parent)
                if not okP or prot == true then blocked = true end
            end
            if not blocked and pcall(entry.bar.SetParent, entry.bar, parent) then
                entry.parent = parent
                entry.strata, entry.level = nil, nil
            end
            if entry.parent ~= parent then
                hideEntry(entry, false)
                return false
            end
        end
        if entry.anchorBar ~= anchorBar then
            entry.bar:ClearAllPoints()
            entry.bar:SetAllPoints(anchorBar)
            entry.anchorBar = anchorBar
        end
    end

    local bar = entry.bar
    if spec.strata and type(spec.strata) == "string" and entry.strata ~= spec.strata then
        entry.strata = spec.strata
        pcall(bar.SetFrameStrata, bar, spec.strata)
    end
    if type(spec.level) == "number" and not isSecret(spec.level) then
        local lvl = min(spec.level, 9999)
        if entry.level ~= lvl then
            entry.level = lvl
            if type(bar.SetUsingParentLevel) == "function" then pcall(bar.SetUsingParentLevel, bar, false) end
            pcall(bar.SetFrameLevel, bar, lvl)
        end
    end
    local rev = spec.reverse == true
    if entry.reverse ~= rev and type(bar.SetReverseFill) == "function" then
        entry.reverse = rev
        pcall(bar.SetReverseFill, bar, rev)
    end
    local a = (type(alpha) == "number" and not isSecret(alpha)) and math.max(0.05, min(1, alpha)) or 1
    if entry.alpha ~= a then
        entry.alpha = a
        pcall(bar.SetAlpha, bar, a)
    end
    local r, g, b = spec.r or 1, spec.g or 1, spec.b or 1
    if not isSecret(r) and not isSecret(g) and not isSecret(b)
        and (entry.r ~= r or entry.g ~= g or entry.b ~= b) then
        entry.r, entry.g, entry.b = r, g, b
        pcall(bar.SetStatusBarColor, bar, r, g, b, 1)
    end
    local src = spec.copyFrom
    if type(src) == "table" then
        local okMM, mn, mx = pcall(src.GetMinMaxValues, src)
        if okMM and mx ~= nil then pcall(bar.SetMinMaxValues, bar, mn, mx) end
        local okV, v = pcall(src.GetValue, src)
        if okV and v ~= nil then pcall(bar.SetValue, bar, v) end
    else
        if spec.maxVal ~= nil then
            pcall(bar.SetMinMaxValues, bar, spec.minVal or 0, spec.maxVal)
        end
        if spec.value ~= nil then
            pcall(bar.SetValue, bar, spec.value)
        end
    end

    local mask = safeMask(spec.maskBar)
    local theme = spec.theme
    local spill = spec.spill == true
    if not entry.added or entry.theme ~= theme or entry.mask ~= mask or entry.spill ~= spill then
        local opts = { theme = theme, level = 0, mask = mask, spill = spill, name = "DoesItDiePlus" }
        local okAdd, taken = pcall(api.AddBar, bar, "none", "power", opts)
        if okAdd and taken == true then
            entry.added = true
            entry.theme, entry.mask, entry.spill = theme, mask, spill
        else
            hideEntry(entry, false)
            return false
        end
    end
    if not entry.shown then
        entry.shown = true
        pcall(bar.Show, bar)
    end
    local live = entry.added == true
    if type(api.IsLive) == "function" then
        local okLive, isLive = pcall(api.IsLive, bar)
        live = okLive and isLive == true
    end
    if not live then
        if type(api.HasBar) == "function" then
            local okHas, has = pcall(api.HasBar, bar)
            if okHas and has == false then
                entry.added = false
                entry.theme, entry.mask, entry.spill = nil, nil, nil
            end
        end
        hideEntry(entry, false)
        return false
    end
    return true
end

-- Shared DRY helper for DoTInfo (Target, Nameplates, Focus): renders 1 or 2 stacked SAB liquid bars
-- so the first DoT/school's wavy SAB front meets the second DoT/school cleanly inside the shared clip frame.
-- Returns true iff SAB is live and covering the DoT fill (so the caller can hide its static fill underneath).
local dotVisScratch = {}
local dotSpecScratch = {}
function Bridge.SyncDoTs(owner, spec)
    if not spec or not spec.active or not Bridge.IsEnabled()
        or type(spec.entries) ~= "table"
        or isSecret(spec.total) or type(spec.total) ~= "number" or spec.total <= 0 then
        Bridge.SyncBar(owner, "dot1", nil)
        Bridge.SyncBar(owner, "dot2", nil)
        return false
    end
    local entries = spec.entries
    local visCount = 0
    for i = 1, #entries do
        local e = entries[i]
        if e and (e.damage or 0) > 0 then
            visCount = visCount + 1
            dotVisScratch[visCount] = e
        end
    end
    if visCount == 0 then
        Bridge.SyncBar(owner, "dot1", nil)
        Bridge.SyncBar(owner, "dot2", nil)
        return false
    end
    local maxVal = spec.maxHealth
    if maxVal == nil and type(spec.anchorBar) == "table" and type(spec.anchorBar.GetMinMaxValues) == "function" then
        local okMM, _, mx = pcall(spec.anchorBar.GetMinMaxValues, spec.anchorBar)
        if okMM then maxVal = mx end
    end
    if maxVal == nil then
        Bridge.HideSlot(owner, "dot1")
        Bridge.HideSlot(owner, "dot2")
        return false
    end
    local dotColors = spec.dotColors or "each"
    local useSchoolThemes = dotColors ~= "single" and dotColors ~= "rainbow"
    local colorFn = spec.colorFn
    local baseLvl = spec.level
    local function pushSlot(slotKey, val, lvl, theme, r, g, b)
        local s = dotSpecScratch
        s.active = true
        s.parent = spec.parent
        s.anchorBar = spec.anchorBar
        s.copyFrom = nil
        s.minVal, s.maxVal, s.value = 0, maxVal, val
        s.reverse = spec.reverse == true
        s.vertical = false
        s.theme = theme
        s.r, s.g, s.b = r, g, b
        s.alpha = spec.alpha
        s.maskBar = spec.maskBar
        s.level = lvl
        s.strata = spec.strata
        s.spill = false
        return Bridge.SyncBar(owner, slotKey, s)
    end
    local firstE, lastE = dotVisScratch[1], dotVisScratch[visCount]
    if dotColors == "single" or visCount == 1 then
        Bridge.HideSlot(owner, "dot2")
        local r, g, b = spec.fillR or 1, spec.fillG or 0.2, spec.fillB or 0.2
        local theme = nil
        if dotColors ~= "single" then
            if colorFn then
                local c = colorFn(firstE)
                if type(c) == "table" then r, g, b = c[1], c[2], c[3] end
            end
            if useSchoolThemes then theme = Bridge.ThemeForSchool(firstE.school, false, false) end
        end
        return pushSlot("dot1", spec.total, baseLvl, theme, r, g, b)
    end
    -- Two stacked school/color bands: bottom bar ("dot2") spans 0..total, top bar ("dot1") spans 0..splitDmg.
    local splitIdx, splitDmg = nil, 0
    if dotColors == "school" then
        for i = visCount - 1, 1, -1 do
            if dotVisScratch[i].school ~= lastE.school then
                splitIdx = i
                break
            end
        end
        if not splitIdx then
            Bridge.HideSlot(owner, "dot2")
            local r, g, b = spec.fillR or 1, spec.fillG or 0.2, spec.fillB or 0.2
            if colorFn then
                local c = colorFn(lastE)
                if type(c) == "table" then r, g, b = c[1], c[2], c[3] end
            end
            return pushSlot("dot1", spec.total, baseLvl, Bridge.ThemeForSchool(lastE.school, false, false), r, g, b)
        end
        for i = 1, splitIdx do splitDmg = splitDmg + (dotVisScratch[i].damage or 0) end
    else
        splitIdx = visCount - 1
        splitDmg = spec.total - (lastE.damage or 0)
    end
    if splitDmg <= 0 or splitDmg >= spec.total then
        Bridge.HideSlot(owner, "dot2")
        local r, g, b = spec.fillR or 1, spec.fillG or 0.2, spec.fillB or 0.2
        if colorFn then
            local c = colorFn(lastE)
            if type(c) == "table" then r, g, b = c[1], c[2], c[3] end
        end
        local theme = useSchoolThemes and Bridge.ThemeForSchool(lastE.school, false, false) or nil
        return pushSlot("dot1", spec.total, baseLvl, theme, r, g, b)
    end
    local leadTop = dotVisScratch[splitIdx]
    local c1 = colorFn and colorFn(leadTop) or nil
    local c2 = colorFn and colorFn(lastE) or nil
    local r1, g1, b1 = (c1 and c1[1]) or spec.fillR or 1, (c1 and c1[2]) or spec.fillG or 0.2, (c1 and c1[3]) or spec.fillB or 0.2
    local r2, g2, b2 = (c2 and c2[1]) or spec.fillR or 1, (c2 and c2[2]) or spec.fillG or 0.2, (c2 and c2[3]) or spec.fillB or 0.2
    local sameSchool = leadTop.school == lastE.school
    local t1, t2
    if useSchoolThemes then
        t2 = Bridge.ThemeForSchool(lastE.school, false, false)
        t1 = sameSchool and Bridge.SecondaryThemeForSchool(leadTop.school)
            or Bridge.ThemeForSchool(leadTop.school, false, false)
    end
    local live2 = pushSlot("dot2", spec.total, baseLvl, t2, r2, g2, b2)
    local live1 = live2 and pushSlot("dot1", splitDmg, baseLvl and (baseLvl + 1) or nil, t1, r1, g1, b1) or false
    if live1 and live2 then return true end
    Bridge.HideSlot(owner, "dot1")
    Bridge.HideSlot(owner, "dot2")
    return false
end

function Bridge.HideSlot(owner, slotKey)
    local slots = owners[owner]
    local entry = slots and slots[slotKey]
    if entry then hideEntry(entry, false) end
end

function Bridge.HideOwner(owner)
    if plateClaims[owner] then plateClaims[owner].active = false end
    if groupClaims[owner] then groupClaims[owner].active = false end
    local slots = owners[owner]
    if not slots then return end
    for _, entry in pairs(slots) do
        hideEntry(entry, false)
    end
end

function Bridge.ReleaseOwner(owner)
    plateClaims[owner] = nil
    groupClaims[owner] = nil
    local slots = owners[owner]
    if not slots then return end
    for _, entry in pairs(slots) do
        hideEntry(entry, true)
    end
end

function Bridge.ReleaseAll()
    for owner in pairs(plateClaims) do plateClaims[owner] = nil end
    for owner in pairs(groupClaims) do groupClaims[owner] = nil end
    for i = 1, #allMirrors do
        hideEntry(allMirrors[i], true)
    end
end

-- Read-only inspection of SmoothAnimatedBarsDB for duplicate overlay warnings (NEVER writes to SAB's DB).
-- Upstream SAB stores account-wide settings in root.global and per-character overrides in root.profiles[key]
-- whenever root.ownSettings[key] == true (supporting both "Name - Realm" and Forever's "Name [Surname] - Ruleset").
local function readSabProfile()
    local root = rawget(_G, "SmoothAnimatedBarsDB")
    if type(root) ~= "table" then return nil end
    if type(root.profiles) == "table" and type(root.ownSettings) == "table" then
        local okN, name, surname = pcall(UnitName, "player")
        local okR, realm = pcall(GetRealmName)
        if okN and type(name) == "string" and name ~= "" then
            local full = (type(surname) == "string" and surname ~= "") and (name .. " " .. surname) or name
            if okR and type(realm) == "string" and realm:match("%S") then
                local key = full .. " - " .. realm
                if root.ownSettings[key] == true and type(root.profiles[key]) == "table" then
                    return root.profiles[key]
                end
            end
            local prefix = full .. " - "
            for key, own in pairs(root.ownSettings) do
                if own == true and type(key) == "string" and key:sub(1, #prefix) == prefix
                    and type(root.profiles[key]) == "table" then
                    return root.profiles[key]
                end
            end
        end
    end
    if type(root.global) == "table" then return root.global end
    if type(root.profiles) == "table" and type(root.profiles.account) == "table" then
        return root.profiles.account
    end
    return root
end

function Bridge.Conflicts()
    local out = {}
    if not Bridge.IsInstalled() then return out end
    if not Bridge.IsExternalEnabled() then
        out[#out + 1] = "Enable 'Other Addons' Bars' in /sab so DoesItDiePlus overlays render with Smooth Animated Bars."
    end
    local sabDb = readSabProfile()
    if type(sabDb) ~= "table" then return out end
    if sabDb.externalColors == true then
        out[#out + 1] = "Smooth Animated Bars' 'Your Colours on Their Bars' is enabled — disable it in /sab so DoesItDiePlus keeps spell-school colors on DoTs, Casts, and Heals."
    end
    local isOn = type(BIT.IsRunning) == "function" and BIT.IsRunning or BIT.IsSwitchedOn
    local dotOn = isOn and isOn("DoTInfo")
    local healOn = isOn and isOn("HealPrediction")
    local shieldOn = isOn and isOn("ShieldsInfo")
    if dotOn and (sabDb.dots == true or sabDb.plateDots == true) then
        out[#out + 1] = "Smooth Animated Bars' own DoT marker is also enabled — disable it in /sab to avoid overlapping DoesItDiePlus DoTs."
    end
    if healOn and sabDb.heals == true then
        out[#out + 1] = "Smooth Animated Bars' own Heal marker is also enabled — disable it in /sab to avoid overlapping DoesItDiePlus Heals."
    end
    if shieldOn and sabDb.shield == true then
        out[#out + 1] = "Smooth Animated Bars' own Shield overlay is also enabled — disable one of them so shield overlays do not double up."
    end
    return out
end

-- Register SAB callback & emit one-time overlap hint after login (if both addons are loaded).
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
loginFrame:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    if not Bridge.IsInstalled() then return end
    ensureCallback()
    if not warnedOverlap and Bridge.UserEnabled() then
        local conflicts = Bridge.Conflicts()
        if #conflicts > 0 and type(BIT.Say) == "function" then
            warnedOverlap = true
            BIT.Say("Smooth Animated Bars detected: " .. conflicts[1])
        end
    end
    Bridge.NotifyRefresh()
end)
