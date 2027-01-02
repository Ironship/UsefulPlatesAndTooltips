-- UsefulPlatesAndTooltips: shared lightweight animation & visual FX engine (BIT.BarFX).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
-- Visual FX optimization patterns (dirty-check thresholds, faded-bar pause, pooled particles,
-- bleed heartbeat/gush, glass shatter, Weakened Soul, energy model) adapted from Smooth Animated Bars,
-- and the critically damped Spring() and glass glint sweep from Smooth Experience Bar
-- (both MIT License, Copyright (c) 2026 Jordan; see Core/LICENSE-SmoothAnimatedBars.txt).
--
-- Designed for low CPU and zero combat-loop allocations:
--   * One shared OnUpdate driver, capped at 60 FPS, hidden (0 CPU) when nothing active runs.
--   * Dirty-checked texture setters (COLOR_STEP = 0.5/255) avoid redundant C++ widget calls.
--   * Auto-pauses when a bar is hidden or faded out via SetAlpha(0) (effective alpha < 0.01).
--   * Combat-secret safe: every overlay anchors directly to StatusBar fill textures so WoW's
--     layout engine handles positioning without Lua ever reading secret health/mana numbers.
--   * Works identically on live unit frames and inside /upt + Preset Picker live previews.

local ADDON, BIT = ...
if not BIT then return end

local BarFX = {}
BIT.BarFX = BarFX

local abs, sin, cos, min, max, floor, random, pi =
    math.abs, math.sin, math.cos, math.min, math.max, math.floor, math.random, math.pi
local exp, sqrt = math.exp, math.sqrt
local band = bit and bit.band

local FX_DIR = "Interface\\AddOns\\" .. (ADDON or "UsefulPlatesAndTooltips") .. "\\Core\\Textures\\FX\\"
local FILL_DIR = "Interface\\AddOns\\" .. (ADDON or "UsefulPlatesAndTooltips") .. "\\Core\\Textures\\Fill\\"
local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"

local CFG = {
    FPS_CAP = 60,
    COLOR_STEP = 0.5 / 255,
    ALPHA_CUTOFF = 0.01,
    MAX_DT = 0.05,
    PARTICLE_POOL = 16,
    BEAT_EVERY = 1.05,
    BEAT_SECOND = 0.17,
    SOUL_SECONDS = 15,
    SOUL_FLASH = 0.9,
    SHATTER_STRAIN = 0.22,
    SHATTER_DONE = 1.15,
}

local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame
local isSecret = BIT.IsSecret or function(v)
    return type(issecretvalue) == "function" and issecretvalue(v) or false
end

---------------------------------------------------------------------------------------------
-- Safe widget & dirty-check helpers (zero closures on hot paths)
---------------------------------------------------------------------------------------------

local function safeShown(obj)
    if isSecret(obj) or type(obj) ~= "table" or type(obj.IsVisible) ~= "function" then return false end
    local ok, vis = pcall(obj.IsVisible, obj)
    if not ok or isSecret(vis) or not vis then return false end
    if type(obj.GetEffectiveAlpha) == "function" then
        local okA, a = pcall(obj.GetEffectiveAlpha, obj)
        if okA and not isSecret(a) and type(a) == "number" and a < CFG.ALPHA_CUTOFF then
            return false
        end
    end
    return true
end
BarFX.IsBarVisible = safeShown

local function safeSize(obj, fallbackW, fallbackH)
    if isSecret(obj) or type(obj) ~= "table" then return fallbackW, fallbackH, false, false end
    local w, h, wRead, hRead = fallbackW, fallbackH, false, false
    if type(obj.GetWidth) == "function" then
        local ok, v = pcall(obj.GetWidth, obj)
        if ok and not isSecret(v) and type(v) == "number" and v > 0 and v < 2000 then w, wRead = v, true end
    end
    if type(obj.GetHeight) == "function" then
        local ok, v = pcall(obj.GetHeight, obj)
        if ok and not isSecret(v) and type(v) == "number" and v > 0 and v < 500 then h, hRead = v, true end
    end
    return w, h, wRead, hRead
end

local function plainLevel(frame, fallback)
    if isSecret(frame) or type(frame) ~= "table" or type(frame.GetFrameLevel) ~= "function" then return fallback or 10 end
    local ok, lvl = pcall(frame.GetFrameLevel, frame)
    if ok and not isSecret(lvl) and type(lvl) == "number" then return lvl end
    return fallback or 10
end

local function safeOverlayParent(parentFrame)
    if type(InCombatLockdown) == "function" then
        local okC, locked = pcall(InCombatLockdown)
        if okC and locked == true and type(parentFrame) == "table" and type(parentFrame.IsProtected) == "function" then
            local okP, prot = pcall(parentFrame.IsProtected, parentFrame)
            if not okP or prot == true then
                return UIParent, true
            end
        end
    end
    return parentFrame, false
end

local function safeSetParent(child, parent)
    if isSecret(child) or type(child) ~= "table" or isSecret(parent) or type(parent) ~= "table" then return false end
    if type(InCombatLockdown) == "function" then
        local okC, locked = pcall(InCombatLockdown)
        if okC and locked == true and type(parent.IsProtected) == "function" then
            local okP, prot = pcall(parent.IsProtected, parent)
            if not okP or prot == true then return false end
        end
    end
    return pcall(child.SetParent, child, parent)
end

local function syncFrameLayer(child, host, offset)
    if isSecret(child) or type(child) ~= "table" or isSecret(host) or type(host) ~= "table" then return end
    if type(host.GetFrameStrata) == "function" and type(child.SetFrameStrata) == "function" then
        local okS, strata = pcall(host.GetFrameStrata, host)
        if okS and not isSecret(strata) and type(strata) == "string" and child._bfxStrata ~= strata then
            child._bfxStrata = strata
            pcall(child.SetFrameStrata, child, strata)
        end
    end
    local lvl = min(plainLevel(host, 10) + (offset or 1), 9999)
    if child._bfxLvl ~= lvl and type(child.SetFrameLevel) == "function" then
        child._bfxLvl = lvl
        if type(child.SetUsingParentLevel) == "function" then pcall(child.SetUsingParentLevel, child, false) end
        pcall(child.SetFrameLevel, child, lvl)
    end
end

local function setShown(t, on)
    local want = on and true or false
    if t._bfxShown ~= want then
        t._bfxShown = want
        if want then t:Show() else t:Hide() end
    end
end

local function setAlpha(t, a)
    if a < 0 then a = 0 elseif a > 1 then a = 1 end
    local prev = t._bfxA
    if not prev or abs(a - prev) > CFG.COLOR_STEP then
        t._bfxA = a
        t:SetAlpha(a)
    end
end

-- Always keep vertex alpha at 1 and drive opacity solely through SetAlpha so vertexAlpha * regionAlpha never compounds.
local function setLook(t, r, g, b, a)
    if a < 0 then a = 0 elseif a > 1 then a = 1 end
    local pr, pg, pb, pa = t._bfxR, t._bfxG, t._bfxB, t._bfxA
    if not pr or abs(r - pr) > CFG.COLOR_STEP or abs(g - pg) > CFG.COLOR_STEP or abs(b - pb) > CFG.COLOR_STEP then
        t._bfxR, t._bfxG, t._bfxB = r, g, b
        t:SetVertexColor(r, g, b, 1)
    end
    if not pa or abs(a - pa) > CFG.COLOR_STEP then
        t._bfxA = a
        t:SetAlpha(a)
    end
end

local function setCoords(t, l, r, top, bot)
    if t._bfxL ~= l or t._bfxR2 ~= r or t._bfxT ~= top or t._bfxB2 ~= bot then
        t._bfxL, t._bfxR2, t._bfxT, t._bfxB2 = l, r, top, bot
        t:SetTexCoord(l, r, top, bot)
    end
end

local function setWidth(t, w)
    if t._bfxW ~= w then
        t._bfxW = w
        t:SetWidth(w)
    end
end

local function setHeight(t, h)
    if t._bfxH ~= h then
        t._bfxH = h
        t:SetHeight(h)
    end
end

local function setSize(t, w, h)
    if t._bfxW ~= w or t._bfxH ~= h then
        t._bfxW, t._bfxH = w, h
        t:SetSize(w, h)
    end
end

-- Reusable ColorMixin endpoints (zero allocations inside 60 FPS gradient ticks).
local gradC1, gradC2
local function applyGradient(t, orientation, r, g, b, a1, a2)
    if type(CreateColor) == "function" and type(t.SetGradient) == "function" then
        if not gradC1 then
            gradC1 = CreateColor(r, g, b, a1)
            gradC2 = CreateColor(r, g, b, a2)
        elseif type(gradC1.SetRGBA) == "function" then
            gradC1:SetRGBA(r, g, b, a1)
            gradC2:SetRGBA(r, g, b, a2)
        else
            gradC1.r, gradC1.g, gradC1.b, gradC1.a = r, g, b, a1
            gradC2.r, gradC2.g, gradC2.b, gradC2.a = r, g, b, a2
        end
        t:SetVertexColor(1, 1, 1, 1)
        if pcall(t.SetGradient, t, orientation, gradC1, gradC2) then return end
    end
    t:SetVertexColor(r, g, b, (a1 + a2) * 0.5)
end

local function setGradientH(t, r, g, b, a1, a2)
    applyGradient(t, "HORIZONTAL", r, g, b, a1, a2)
end

local function setGradientV(t, r, g, b, aBottom, aTop)
    applyGradient(t, "VERTICAL", r, g, b, aBottom, aTop)
end

-- Returns (vertical, reversed) for any StatusBar (Blizzard, ElvUI, DaylightUI, HydraUI, EllesmereUI, X-Perl).
local function barAxis(bar)
    if isSecret(bar) or type(bar) ~= "table" then return false, false end
    local vertical = false
    if type(bar.GetOrientation) == "function" then
        local ok, ori = pcall(bar.GetOrientation, bar)
        if ok and not isSecret(ori) and ori == "VERTICAL" then vertical = true end
    end
    local reversed = false
    if BIT.Plate and type(BIT.Plate.FillsReversed) == "function" then
        local ok, rev = pcall(BIT.Plate.FillsReversed, bar)
        if ok and not isSecret(rev) and rev == true then reversed = true end
    elseif type(bar.GetReverseFill) == "function" then
        local ok, rev = pcall(bar.GetReverseFill, bar)
        if ok and not isSecret(rev) and rev == true then reversed = true end
    end
    return vertical, reversed
end
BarFX.BarAxis = barAxis

local VALID_DIRS = { left = true, right = true, top = true, bottom = true }
local EDGE_POINTS = { left = "LEFT", right = "RIGHT", top = "TOP", bottom = "BOTTOM" }

-- Convenience: returns the leading-edge direction ("right" | "left" | "top" | "bottom") for a bar.
function BarFX.Direction(vertical, reversed)
    if vertical then return reversed and "bottom" or "top" end
    return reversed and "left" or "right"
end

local function applyMask(tex, healthBar, on)
    if BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.Apply) == "function" then
        BIT.UI.BarMask.Apply(tex, healthBar, on)
    end
end

local function randRange(a, b)
    return a + (b - a) * random()
end

local function smoothstep(a, b, x)
    local k = (x - a) / (b - a)
    if k <= 0 then return 0 elseif k >= 1 then return 1 end
    return k * k * (3 - 2 * k)
end

local function mix3(c1, c2, t)
    return c1[1] + (c2[1] - c1[1]) * t, c1[2] + (c2[2] - c1[2]) * t, c1[3] + (c2[3] - c1[3]) * t
end

local function disableSnap(tex)
    if type(tex.SetSnapToPixelGrid) == "function" then
        pcall(tex.SetSnapToPixelGrid, tex, false)
        pcall(tex.SetTexelSnappingBias, tex, 0)
    end
end

local function isPixelArt()
    return BIT.Art ~= nil and type(BIT.Art.Get) == "function" and BIT.Art.Get() == "pixel"
end

---------------------------------------------------------------------------------------------
-- School / Effect presets (shared across DoTInfo, CastPrediction, HealPrediction, ShieldsInfo)
---------------------------------------------------------------------------------------------

local SCHOOL_STYLES = {
    physical_cast = {
        sprite = "Spark", altSprite = "Star", blend = "ADD", rate = 3.2, sizeMin = 4, sizeMax = 7, lifeMin = 0.35, lifeMax = 0.65,
        vxMin = -14, vxMax = 14, vyMin = 6, vyMax = 18, gravity = -18,
        from = { 1.00, 0.94, 0.72 }, to = { 0.95, 0.62, 0.22 },
    },
    bleed = {
        sprite = "Spark", blend = "ADD", rate = 2.6, sizeMin = 4, sizeMax = 7, lifeMin = 0.5, lifeMax = 0.95,
        vxMin = -6, vxMax = 6, vyMin = -18, vyMax = -8, gravity = -34, heartbeat = true,
        from = { 1.00, 0.36, 0.30 }, to = { 0.72, 0.04, 0.06 },
        critFrom = { 1.00, 0.68, 0.58 }, critTo = { 0.86, 0.05, 0.07 },
    },
    poison = {
        sprite = "Bubble", altSprite = "Mote", blend = "ADD", rate = 3.0, sizeMin = 4, sizeMax = 8, lifeMin = 0.7, lifeMax = 1.3,
        vxMin = -5, vxMax = 5, vyMin = 7, vyMax = 16, gravity = 6,
        poisonSkull = true, floatingSkull = "PoisonSkull2D",
        skullFrom = { 1.00, 1.00, 0.96 }, skullTo = { 0.52, 1.00, 0.34 },
        from = { 0.76, 1.00, 0.32 }, to = { 0.22, 0.76, 0.08 },
    },
    lightning = {
        sprite = "Spark", altSprite = "Star", blend = "ADD", rate = 4.6, sizeMin = 4, sizeMax = 8, lifeMin = 0.35, lifeMax = 0.72,
        vxMin = -18, vxMax = 18, vyMin = -12, vyMax = 20, gravity = 0,
        from = { 0.90, 0.98, 1.00 }, to = { 0.22, 0.66, 1.00 },
    },
    nature_cast = {
        sprite = "Spark", altSprite = "Leaf", blend = "ADD", rate = 3.2, sizeMin = 4, sizeMax = 8, lifeMin = 0.55, lifeMax = 1.05,
        vxMin = -10, vxMax = 10, vyMin = 6, vyMax = 18, gravity = 4,
        from = { 0.85, 1.00, 0.52 }, to = { 0.28, 0.86, 0.32 },
    },
    fire = {
        sprite = "Spark", altSprite = "Mote", blend = "ADD", rate = 4.2, sizeMin = 4, sizeMax = 8, lifeMin = 0.55, lifeMax = 1.05,
        vxMin = -8, vxMax = 8, vyMin = 12, vyMax = 24, gravity = 14,
        floatingIcon = "FireFlame2D", iconInterval = 1.9, iconSizeMin = 13, iconSizeMax = 17,
        iconVyMin = 14, iconVyMax = 21, iconGrav = 8, iconSpin = 0,
        iconFrom = { 1.00, 1.00, 0.96 }, iconTo = { 1.00, 0.44, 0.10 },
        from = { 1.00, 0.92, 0.55 }, to = { 1.00, 0.28, 0.04 },
    },
    shadow = {
        sprite = "Mote", blend = "ADD", rate = 3.4, sizeMin = 5, sizeMax = 9, lifeMin = 0.75, lifeMax = 1.35,
        vxMin = -10, vxMax = 10, vyMin = 4, vyMax = 12, gravity = 2,
        floatingSkull = "ShadowSkull2D",
        skullFrom = { 1.00, 0.96, 1.00 }, skullTo = { 0.66, 0.32, 1.00 },
        from = { 0.86, 0.52, 1.00 }, to = { 0.36, 0.08, 0.65 },
    },
    frost = {
        sprite = "Star", altSprite = "Mote", blend = "ADD", rate = 3.0, sizeMin = 4, sizeMax = 8, lifeMin = 0.7, lifeMax = 1.25,
        vxMin = -6, vxMax = 6, vyMin = -12, vyMax = -3, gravity = -8,
        floatingIcon = "FrostFlake2D", iconInterval = 1.9, iconSizeMin = 13, iconSizeMax = 17,
        iconVyMin = -13, iconVyMax = -7, iconGrav = -2, iconSpin = 1.5,
        iconFrom = { 1.00, 1.00, 1.00 }, iconTo = { 0.56, 0.88, 1.00 },
        from = { 0.88, 0.98, 1.00 }, to = { 0.34, 0.76, 1.00 },
    },
    holy = {
        sprite = "Star", altSprite = "Spark", blend = "ADD", rate = 3.0, sizeMin = 6, sizeMax = 11, lifeMin = 0.75, lifeMax = 1.35,
        vxMin = -6, vxMax = 6, vyMin = 10, vyMax = 20, gravity = 6,
        from = { 1.00, 0.98, 0.78 }, to = { 1.00, 0.78, 0.22 },
    },
    arcane = {
        sprite = "Star", altSprite = "Mote", blend = "ADD", rate = 3.4, sizeMin = 4, sizeMax = 8, lifeMin = 0.65, lifeMax = 1.2,
        vxMin = -9, vxMax = 9, vyMin = 5, vyMax = 14, gravity = 4,
        from = { 0.92, 0.82, 1.00 }, to = { 0.48, 0.72, 1.00 },
    },
    nature_heal = {
        sprite = "Leaf", altSprite = "Mote", blend = "BLEND", rate = 2.4, sizeMin = 7, sizeMax = 11, lifeMin = 0.85, lifeMax = 1.45,
        vxMin = -9, vxMax = 9, vyMin = 7, vyMax = 15, gravity = 4,
        from = { 0.62, 1.00, 0.48 }, to = { 0.24, 0.82, 0.34 },
    },
    bandage = {
        sprite = "Plus", blend = "BLEND", rate = 1.8, sizeMin = 7, sizeMax = 10, lifeMin = 0.85, lifeMax = 1.45,
        vxMin = -4, vxMax = 4, vyMin = 9, vyMax = 17, gravity = 5,
        from = { 0.48, 1.00, 0.40 }, to = { 0.82, 1.00, 0.64 },
    },
    food = {
        sprite = "Mote", blend = "ADD", rate = 1.2, sizeMin = 4, sizeMax = 7, lifeMin = 0.8, lifeMax = 1.3,
        vxMin = -4, vxMax = 4, vyMin = 7, vyMax = 14, gravity = 4,
        from = { 1.00, 0.88, 0.48 }, to = { 0.92, 0.62, 0.16 },
    },
    drink = {
        sprite = "Bubble", altSprite = "Mote", blend = "ADD", rate = 2.4, sizeMin = 4, sizeMax = 7, lifeMin = 0.8, lifeMax = 1.3,
        vxMin = -4, vxMax = 4, vyMin = 8, vyMax = 15, gravity = 5,
        from = { 0.62, 0.88, 1.00 }, to = { 0.24, 0.56, 1.00 },
    },
    water = {
        sprite = "Bubble", altSprite = "Mote", blend = "ADD", rate = 2.0, sizeMin = 4, sizeMax = 7, lifeMin = 0.75, lifeMax = 1.25,
        vxMin = -5, vxMax = 5, vyMin = 8, vyMax = 16, gravity = 5,
        from = { 0.72, 0.96, 1.00 }, to = { 0.18, 0.72, 1.00 },
    },
    shield = {
        -- No idle emission: a resting shield is calm; sparks only when it soaks a hit, shards when it breaks.
        sprite = "Mote", altSprite = "Spark", blend = "ADD", rate = 0, sizeMin = 4, sizeMax = 7, lifeMin = 0.7, lifeMax = 1.2,
        vxMin = -5, vxMax = 5, vyMin = 5, vyMax = 12, gravity = 4,
        from = { 1.00, 0.94, 0.72 }, to = { 0.52, 0.82, 1.00 },
    },
}

-- On a liquid (Core/Liquid) the emitter throws only the school's icon: the liquid has sparks and bubbles of its own.
local ICON_STYLES = {
    bleed = {
        floatingIcon = "BloodDrop2D", iconSizeMin = 11, iconSizeMax = 15, iconVyMin = -11, iconVyMax = -5, iconGrav = -16,
        iconFrom = { 1.00, 1.00, 1.00 }, iconTo = { 0.92, 0.72, 0.72 }, gush = true,
    },
    heal = {
        floatingIcon = "HealPlus2D", iconSizeMin = 11, iconSizeMax = 15, iconVyMin = 12, iconVyMax = 19, iconGrav = 5,
        iconFrom = { 1.00, 1.00, 1.00 }, iconTo = { 0.80, 1.00, 0.80 },
    },
    shield = { -- a resting shield is calm: one as it goes up, one for a hit it soaks
        floatingIcon = "Shield2D", iconSizeMin = 13, iconSizeMax = 16, iconVyMin = 11, iconVyMax = 16, iconGrav = 4,
        iconFrom = { 1.00, 1.00, 1.00 }, iconTo = { 0.78, 0.92, 1.00 }, onEvent = true,
    },
    poison = SCHOOL_STYLES.poison, shadow = SCHOOL_STYLES.shadow, fire = SCHOOL_STYLES.fire, frost = SCHOOL_STYLES.frost,
}
local ICON_EVERY = 2.0      -- seconds between two icons of one school
local ICON_GAP = 0.7        -- and between any two, however many schools there are
local ICON_TICK_GAP = 0.35  -- ticks closer than this share an icon

local STRING_SCHOOL_MAP = {
    physical = "bleed", bleed = "bleed", physical_cast = "physical_cast",
    holy = "holy", radiant = "holy", divine = "holy", holystrike = "holy",
    fire = "fire", firestorm = "fire", flamestrike = "fire", volcanic = "fire", elemental = "fire",
    nature = "poison", poison = "poison",
    lightning = "lightning", storm = "lightning", stormstrike = "lightning",
    nature_cast = "nature_cast",
    frost = "frost", frostfire = "frost", spellfrost = "frost",
    shadow = "shadow", shadowflame = "shadow", shadowfrost = "shadow", plague = "shadow", twilight = "shadow", chaos = "shadow",
    arcane = "arcane", spellfire = "arcane", astral = "arcane", cosmic = "arcane", chimeral = "arcane",
    nature_heal = "nature_heal", bandage = "bandage", food = "food", drink = "drink", water = "water", shield = "shield",
}

function BarFX.SchoolKey(school, isHeal, isCast)
    if isSecret(school) then return isHeal and "holy" or "shadow" end
    if type(school) == "string" then
        local key = STRING_SCHOOL_MAP[school:lower()]
        if key then
            if isHeal and key == "poison" then return "nature_heal" end
            if isCast and key == "poison" then return "nature_cast" end
            if isCast and key == "bleed" then return "physical_cast" end
            return key
        end
    elseif type(school) == "number" then
        if school == 1 then return isCast and "physical_cast" or "bleed" end
        if school == 2 or (band and band(school, 2) ~= 0) then return "holy" end
        if school == 4 or (band and band(school, 4) ~= 0) then return "fire" end
        if school == 8 or (band and band(school, 8) ~= 0) then
            if isHeal then return "nature_heal" end
            return isCast and "nature_cast" or "poison"
        end
        if school == 16 or (band and band(school, 16) ~= 0) then return "frost" end
        if school == 32 or (band and band(school, 32) ~= 0) then return "shadow" end
        if school == 64 or (band and band(school, 64) ~= 0) then return "arcane" end
    end
    return isHeal and "holy" or "shadow"
end

function BarFX.StylePreset(key)
    return SCHOOL_STYLES[key] or SCHOOL_STYLES.shadow
end

---------------------------------------------------------------------------------------------
-- Central FPS-capped, auto-sleeping OnUpdate driver
---------------------------------------------------------------------------------------------

local activeList = {}
local activeIndex = {}
local driver = CreateFrame("Frame")
driver:Hide()

local function registerActive(inst)
    if activeIndex[inst] then return end
    local n = #activeList + 1
    activeList[n] = inst
    activeIndex[inst] = n
    if n == 1 then driver:Show() end
end

local function unregisterActive(inst)
    local idx = activeIndex[inst]
    if not idx then return end
    local n = #activeList
    if idx ~= n then
        local last = activeList[n]
        activeList[idx] = last
        activeIndex[last] = idx
    end
    activeList[n] = nil
    activeIndex[inst] = nil
    if n == 1 then driver:Hide() end
end

local accum = 0
local stepPeriod = 1 / CFG.FPS_CAP
driver:SetScript("OnUpdate", function(_, elapsed)
    accum = accum + (elapsed or 0)
    if accum < stepPeriod then return end
    local dt = accum
    if dt > CFG.MAX_DT then dt = CFG.MAX_DT end
    accum = 0
    local i = 1
    while i <= #activeList do
        local inst = activeList[i]
        if inst then
            local keep = inst:_step(dt)
            if keep == false then
                unregisterActive(inst)
            else
                i = i + 1
            end
        else
            i = i + 1
        end
    end
end)
if BIT.Perf then BIT.Perf.Watch(driver, "OnUpdate", "BarFX") end

---------------------------------------------------------------------------------------------
-- Global ambient-particle budget: at most AMBIENT_BUDGET emitters emit idle particles at once.
-- Ranked by priority (3 player/target/focus, 2 party, 1 raid/nameplates), newest first; the rest
-- are paused (not destroyed) and resume as soon as the budget frees. Bursts/crits never wait.
---------------------------------------------------------------------------------------------

local AMBIENT_BUDGET = 12
local ambientList = {}
local ambientSeq = 0

local function ambientCmp(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a._ambSince > b._ambSince
end

local function rebalanceAmbient()
    local n = #ambientList
    if n > AMBIENT_BUDGET then table.sort(ambientList, ambientCmp) end
    for i = 1, n do
        local e = ambientList[i]
        local paused = i > AMBIENT_BUDGET
        if e.budgetPaused ~= paused then
            e.budgetPaused = paused
            if not paused and e.enabled then
                setShown(e.frame, true)
                registerActive(e)
            end
        end
    end
end

-- Called whenever an emitter's enabled state, style or host visibility changes (never per frame).
local function trackAmbient(e)
    local st = e.style
    local want = e.enabled and not e.preview and not e._hostHidden
        and st ~= nil and ((st.rate or 0) > 0 or st.heartbeat == true) or false
    if e._ambOn == want then return end
    e._ambOn = want
    if want then
        ambientSeq = ambientSeq + 1
        e._ambSince = ambientSeq
        ambientList[#ambientList + 1] = e
    else
        for i = #ambientList, 1, -1 do
            if ambientList[i] == e then table.remove(ambientList, i) break end
        end
        e.budgetPaused = false
    end
    rebalanceAmbient()
end
BarFX.AMBIENT_BUDGET = AMBIENT_BUDGET
function BarFX.AmbientStats()
    local paused = 0
    for i = 1, #ambientList do if ambientList[i].budgetPaused then paused = paused + 1 end end
    return #ambientList, paused
end

---------------------------------------------------------------------------------------------
-- 2. Lightweight Pooled Particle Emitter (school FX, bleed heartbeat/gush, bandage pluses,
--    Nature leaves, Holy stars, Shield absorb flash & glass shatter — NO 3D models)
---------------------------------------------------------------------------------------------

local ParticleMT = {}
ParticleMT.__index = ParticleMT

function ParticleMT:SetHost(parentFrame, layerHost, barHost, visibilityHost, maskBar)
    local layerChanged = self.layerHost ~= layerHost
    self.layerHost = layerHost
    if barHost ~= nil and self.barHost ~= barHost then
        self.barHost = barHost
        self.crackTex:ClearAllPoints()
        self.crackTex:SetAllPoints(barHost)
    end
    if maskBar ~= nil then
        local target = maskBar ~= false and maskBar or nil
        if self.crackMaskBar ~= target then
            self.crackMaskBar = target
            applyMask(self.crackTex, target, target ~= nil)
        end
    end
    if visibilityHost ~= nil then self.visibilityHost = visibilityHost end
    if parentFrame and self.host ~= parentFrame then
        if safeSetParent(self.frame, parentFrame) then
            self.host = parentFrame
            self.frame:ClearAllPoints()
            self.frame:SetAllPoints(self.barHost or parentFrame)
            if not self.barHost then
                self.crackTex:ClearAllPoints()
                self.crackTex:SetAllPoints(self.frame)
            end
            layerChanged = true
        end
    end
    if layerChanged then
        self.frame._bfxStrata, self.frame._bfxLvl = nil, nil
        syncFrameLayer(self.frame, self.layerHost or self.host, self.levelOffset)
    end
end

function ParticleMT:SetAnchor(anchorTex, direction)
    if anchorTex then self.anchorTex = anchorTex end
    if direction and VALID_DIRS[direction] then self.direction = direction end
end

function ParticleMT:SetStyle(styleKey, r, g, b, alpha)
    self.styleKey = styleKey or "shadow"
    self.style = BarFX.StylePreset(self.styleKey)
    if not isSecret(r) and not isSecret(g) and not isSecret(b)
        and type(r) == "number" and type(g) == "number" and type(b) == "number" then
        self.customR, self.customG, self.customB = r, g, b
    else
        self.customR, self.customG, self.customB = nil, nil, nil
    end
    self.alphaScale = (not isSecret(alpha) and type(alpha) == "number") and alpha or 1
    -- If an event-only emitter (rate == 0) slept and switches to an ambient style, wake it immediately.
    if self.enabled and ((self.style.rate or 0) > 0 or self.style.heartbeat) then
        setShown(self.frame, true)
        registerActive(self)
    end
    trackAmbient(self)
end

-- Icons only. key: a school key, "heal" or "shield"; a school without an icon throws nothing. at: the texture they rise from.
function ParticleMT:AddIcon(key, at)
    if not ICON_STYLES[key] then return end
    local n = self.iconCount + 1
    self.iconCount = n
    self.iconKeys[n], self.iconAt[n] = key, at
    self.iconsOnEvent = ICON_STYLES[key].onEvent == true
end

function ParticleMT:SetIcon(key, at)
    if not self.iconKeys then self.iconKeys, self.iconAt = {}, {} end
    self.iconCount = 0
    self:AddIcon(key, at)
end

-- One per DoT, each from its own stretch of the marker; span: they share one fill.
function ParticleMT:SetDotIcons(entries, segments, span)
    self:SetIcon(nil)
    for i = 1, #entries do
        local segment = segments[i]
        if not span and not segment then break end
        self:AddIcon(BarFX.SchoolKey(entries[i].school, false), span or segment.texture)
    end
end

-- Back to the school's own particles.
function ParticleMT:ClearIcons()
    self.iconCount = nil
end

function ParticleMT:_spawnIcon(i, gush)
    local st, at = ICON_STYLES[self.iconKeys[i]], self.iconAt[i] or self.anchorTex or self.barHost or self.host
    local w, h, wRead, hRead = safeSize(at, 80, 16)
    local p = self:_spawnFloatingIcon(w, h, st, wRead, hRead, at)
    if gush then
        p.vx, p.vy, p.g = randRange(-26, 26), randRange(26, 50), -115
        p.life = randRange(0.8, 1.15)
    end
    self._iconAge = 0
end

-- A tick, a crit or a landing: icons of that school right away (nil: of whichever is next).
function ParticleMT:IconBurst(key, count)
    local n = self.iconCount or 0
    if n == 0 or not (self.enabled or self.oneShotUntil > 0) then return end
    count = count or 1
    if count == 1 and (self._iconAge or 1) < ICON_TICK_GAP then return end
    local pick
    for k = 1, n do
        local i = ((self._iconNext or 0) + k - 1) % n + 1
        if key == nil or self.iconKeys[i] == key then pick = i break end
    end
    if not pick then return end
    self._iconNext = pick
    for _ = 1, count do self:_spawnIcon(pick, count > 1 and ICON_STYLES[self.iconKeys[pick]].gush) end
    setShown(self.frame, true)
    registerActive(self)
end

-- Hit energy (SAB's model): decays 0.8/s, capped at 1.5. Raises the idle emit rate and lifts particle colour.
function ParticleMT:AddEnergy(x)
    if isSecret(x) or type(x) ~= "number" or x <= 0 then return end
    self.energy = min(1.5, (self.energy or 0) + x)
    if self.enabled then
        setShown(self.frame, true)
        registerActive(self)
    end
end

function ParticleMT:_spawn(x, y, vx, vy, gravity, size, life, sprite, blend, fr, fg, fb, tr, tg, tb, spin, sway, onBar)
    local p
    for i = 1, self.poolSize do
        local slot = self.pool[i]
        if slot.life <= 0 then p = slot break end
    end
    if not p then
        -- Recycle oldest particle so bursts never drop visible feedback
        local oldest = self.pool[1]
        for i = 2, self.poolSize do
            if self.pool[i].age > oldest.age then oldest = self.pool[i] end
        end
        p = oldest
    end
    p.x, p.y = x, y
    p.vx, p.vy = vx, vy
    p.g = gravity or 0
    p.size = size or 6
    p.age = 0
    p.life = life or 0.8
    p.spin = spin or 0
    p.sway = sway == true
    p.onBar = onBar == true
    p.phase = randRange(0, 6.283)
    p.rot = spin ~= 0 and randRange(0, 6.28) or 0
    p.fr, p.fg, p.fb = fr, fg, fb
    p.tr, p.tg, p.tb = tr, tg, tb
    p._anchor, p._relPt, p._px, p._py = nil, nil, nil, nil
    p.at = nil
    local tex = p.tex
    if p.sprite ~= sprite then
        p.sprite = sprite
        tex:SetTexture(FX_DIR .. sprite)
    end
    if p.blend ~= blend then
        p.blend = blend
        tex:SetBlendMode(blend)
    end
    if not p.sway and p.spin == 0 and type(tex.SetRotation) == "function" then
        tex:SetRotation(0)
    end
    p.burst = false
    setSize(tex, p.size, p.size)
    -- Defer showing until _step() positions SetPoint and sets alpha so recycled pool slots never flash 1 frame at stale coords.
    setShown(tex, false)
    return p
end

-- Visible intersection of anchorTex inside barHost along the fill axis (in anchorTex's edge-relative coords).
-- Returns lo, hi when readable and non-secret so overflowing heal/HoT bands never spawn particles outside the bar.
local function clampedAxisBounds(anchor, barHost, dir)
    if type(anchor) ~= "table" or type(barHost) ~= "table" then return nil end
    local vert = dir == "top" or dir == "bottom"
    local m1, m2 = vert and "GetBottom" or "GetLeft", vert and "GetTop" or "GetRight"
    if type(anchor[m1]) ~= "function" or type(anchor[m2]) ~= "function"
        or type(barHost[m1]) ~= "function" or type(barHost[m2]) ~= "function" then
        return nil
    end
    local ok1, a1 = pcall(anchor[m1], anchor)
    local ok2, a2 = pcall(anchor[m2], anchor)
    local ok3, b1 = pcall(barHost[m1], barHost)
    local ok4, b2 = pcall(barHost[m2], barHost)
    if not (ok1 and ok2 and ok3 and ok4)
        or isSecret(a1) or isSecret(a2) or isSecret(b1) or isSecret(b2)
        or type(a1) ~= "number" or type(a2) ~= "number" or type(b1) ~= "number" or type(b2) ~= "number" then
        return nil
    end
    local aScale, bScale = 1, 1
    if type(anchor.GetEffectiveScale) == "function" then
        local okS, s = pcall(anchor.GetEffectiveScale, anchor)
        if okS and not isSecret(s) and type(s) == "number" and s > 0 then aScale = s end
    end
    if type(barHost.GetEffectiveScale) == "function" then
        local okS, s = pcall(barHost.GetEffectiveScale, barHost)
        if okS and not isSecret(s) and type(s) == "number" and s > 0 then bScale = s end
    end
    local sa1, sa2 = a1 * aScale, a2 * aScale
    local sb1, sb2 = b1 * bScale, b2 * bScale
    local vis1, vis2 = max(sa1, sb1), min(sa2, sb2)
    if vis2 <= vis1 + 0.5 then return nil end
    local highEdge = (dir ~= "left" and dir ~= "bottom")
    local ref = highEdge and sa2 or sa1
    return (vis1 - ref) / aScale, (vis2 - ref) / aScale, highEdge
end

-- Crisp 2D stylized floating school icon (poison/shadow skull, frost snowflake, fire flame; zero 3D PlayerModel).
-- at: the texture it rises from instead of the emitter's anchor.
function ParticleMT:_spawnFloatingIcon(w, h, st, wRead, hRead, at)
    local dir = self.direction
    local vert = dir == "top" or dir == "bottom"
    local vyMin = (st and st.iconVyMin) or 12
    local vyMax = (st and st.iconVyMax) or 18
    local falling = vyMax < 0
    local x, y
    if vert then
        x = wRead == false and randRange(-2, 2) or randRange(-w * 0.25, w * 0.25)
        y = hRead == false and (dir == "top" and randRange(-4, 2) or randRange(-2, 4))
            or (dir == "top" and randRange(-min(h, 40) * 0.5, 2) or randRange(-2, min(h, 40) * 0.5))
    else
        local rightEdge = dir ~= "left"
        local cLo, cHi
        if self.clampToBar then
            cLo, cHi = clampedAxisBounds(at or self.anchorTex, self.barHost or self.host, dir)
        end
        if cLo then
            local lo = max(cLo, cHi - 36)
            local hi = min(cHi, cLo + 36)
            x = rightEdge and randRange(lo, cHi) or randRange(cLo, hi)
        elseif wRead == false then
            -- Secret fill width on live bars: stay pinned to the leading edge instead of using fallbackW=80 (floats off-bar).
            x = rightEdge and randRange(-4, 2) or randRange(-2, 4)
        else
            local span = max(8, min(w, 24))
            x = rightEdge and randRange(-span * 0.5, 2) or randRange(-2, span * 0.5)
        end
        y = falling and randRange(h * 0.20, max(6, h * 0.60)) or randRange(0, max(2, h * 0.35))
    end
    local sprite = (st and (st.floatingIcon or st.floatingSkull)) or "PoisonSkull2D"
    local sf = st and (st.iconFrom or st.skullFrom)
    local stTo = st and (st.iconTo or st.skullTo)
    local spin = (st and st.iconSpin) or 0
    if spin ~= 0 then spin = (random(0, 1) == 0) and spin or -spin end
    local p = self:_spawn(
        x, y,
        randRange(-3, 3), randRange(vyMin, vyMax), (st and st.iconGrav) or 2,
        randRange((st and st.iconSizeMin) or 14, (st and st.iconSizeMax) or 18),
        randRange(1.25, 1.65),
        sprite, "BLEND",
        sf and sf[1] or 1.00, sf and sf[2] or 1.00, sf and sf[3] or 0.96,
        stTo and stTo[1] or 0.52, stTo and stTo[2] or 1.00, stTo and stTo[3] or 0.34,
        spin, true
    )
    p.at = at
    return p
end

function ParticleMT:_spawnAmbient(st, w, h, fromEdge, wRead, hRead)
    local dir = self.direction
    local vert = dir == "top" or dir == "bottom"
    local x, y
    local cLo, cHi, cHigh
    if self.clampToBar then
        cLo, cHi, cHigh = clampedAxisBounds(self.anchorTex, self.barHost or self.host, dir)
    end
    if vert then
        x = wRead == false and randRange(-2, 2) or randRange(-w * 0.42, w * 0.42)
        if cLo then
            if fromEdge then
                y = cHigh and randRange(cHi - 4, cHi + 2) or randRange(cLo - 2, cLo + 4)
            else
                y = randRange(cLo, cHi)
            end
        elseif fromEdge then
            y = dir == "top" and randRange(-4, 2) or randRange(-2, 4)
        else
            local span = hRead == false and 8 or max(8, min(h, 120))
            y = dir == "top" and randRange(-span, 0) or randRange(0, span)
        end
    else
        local rightEdge = dir ~= "left"
        if cLo then
            if fromEdge then
                x = cHigh and randRange(cHi - 4, cHi + 2) or randRange(cLo - 2, cLo + 4)
            else
                x = randRange(cLo, cHi)
            end
        elseif fromEdge then
            x = rightEdge and randRange(-4, 2) or randRange(-2, 4)
        else
            local span = wRead == false and 8 or max(8, min(w, 120))
            x = rightEdge and randRange(-span, 0) or randRange(0, span)
        end
        y = hRead == false and randRange(-2, 2) or randRange(-h * 0.42, h * 0.42)
    end
    local sprite = st.sprite
    if st.altSprite and random() < 0.35 then sprite = st.altSprite end
    local fr, fg, fb = st.from[1], st.from[2], st.from[3]
    local tr, tg, tb = st.to[1], st.to[2], st.to[3]
    if self.customR and self.styleKey ~= "bandage" and self.styleKey ~= "bleed" then
        fr, fg, fb = min(1, self.customR * 0.65 + 0.35), min(1, self.customG * 0.65 + 0.35), min(1, self.customB * 0.65 + 0.35)
        tr, tg, tb = self.customR, self.customG, self.customB
    end
    self:_spawn(
        x, y,
        randRange(st.vxMin, st.vxMax),
        randRange(st.vyMin, st.vyMax),
        st.gravity,
        randRange(st.sizeMin, st.sizeMax),
        randRange(st.lifeMin, st.lifeMax),
        sprite, st.blend,
        fr, fg, fb, tr, tg, tb,
        sprite == "Leaf" and randRange(-2.2, 2.2) or 0
    )
end

function ParticleMT:Burst(count, strength)
    if self.iconCount then return self:IconBurst(nil, 1) end
    if not self.enabled and self.oneShotUntil <= 0 then return end
    local st = self.style or SCHOOL_STYLES.shadow
    local w, h, wRead, hRead = safeSize(self.anchorTex or self.barHost or self.host, 80, 16)
    local vert = self.direction == "top" or self.direction == "bottom"
    local cLo, cHi, cHigh
    if self.clampToBar then
        cLo, cHi, cHigh = clampedAxisBounds(self.anchorTex, self.barHost or self.host, self.direction)
    end
    local n = min(count or 5, self.poolSize)
    local mult = strength or 1
    for _ = 1, n do
        local x, y, vx, vy
        if vert then
            local topEdge = self.direction == "top"
            x = wRead == false and randRange(-2, 2) or randRange(-w * 0.35, w * 0.35)
            y = cLo and (cHigh and randRange(cHi - 6, cHi + 2) or randRange(cLo - 2, cLo + 6))
                or (topEdge and randRange(-6, 3) or randRange(-3, 6))
            vx = randRange(-24, 24) * mult
            vy = (topEdge and randRange(10, 32) or randRange(-32, -10)) * mult
        else
            local rightEdge = self.direction ~= "left"
            x = cLo and (cHigh and randRange(cHi - 6, cHi + 2) or randRange(cLo - 2, cLo + 6))
                or (rightEdge and randRange(-6, 3) or randRange(-3, 6))
            y = hRead == false and randRange(-2, 2) or randRange(-h * 0.35, h * 0.35)
            vx = randRange(-26, 26) * mult
            vy = randRange(12, 34) * mult
            if st.vyMax < 0 then vy = randRange(-24, 14) * mult end
        end
        local p = self:_spawn(
            x, y, vx, vy, st.gravity * 1.4,
            randRange(st.sizeMin, st.sizeMax + 1.5),
            randRange(0.45, 0.85),
            st.sprite, st.blend,
            st.from[1], st.from[2], st.from[3],
            st.to[1], st.to[2], st.to[3],
            0
        )
        p.burst = true
    end
    self.energy = min(1.5, (self.energy or 0) + 0.35 * mult)
    setShown(self.frame, true)
    registerActive(self)
end

function ParticleMT:TriggerCrit()
    if self.iconCount then return self:IconBurst(nil, 4) end
    local st = self.style or SCHOOL_STYLES.bleed
    local w, h, wRead, hRead = safeSize(self.anchorTex or self.barHost or self.host, 80, 16)
    local vert = self.direction == "top" or self.direction == "bottom"
    local dirSign = (self.direction == "left" or self.direction == "bottom") and -1 or 1
    local isBleed = self.styleKey == "bleed"
    local count = isBleed and 10 or 7
    local cf = st.critFrom or st.from
    local ct = st.critTo or st.to
    for _ = 1, count do
        local x, y, vx, vy
        if vert then
            local ang = randRange(-0.85, 0.85)
            local spd = randRange(38, 76)
            x, y = wRead == false and randRange(-2, 2) or randRange(-w * 0.30, w * 0.30), randRange(-2, 2)
            vx = sin(ang) * spd * 0.85
            vy = cos(ang) * spd * dirSign
        else
            local ang = randRange(0.45, 1.05)
            local spd = randRange(42, 82)
            x, y = randRange(-2, 2), hRead == false and randRange(-2, 2) or randRange(-h * 0.25, h * 0.25)
            vx = cos(ang) * spd * dirSign
            vy = sin(ang) * spd * (isBleed and 0.85 or 0.7)
        end
        local p = self:_spawn(
            x, y, vx, vy, isBleed and -165 or -45,
            randRange(4.5, 8.5),
            randRange(0.42, 0.78),
            "Spark", "ADD",
            cf[1], cf[2], cf[3], ct[1], ct[2], ct[3],
            0
        )
        p.burst = true
    end
    self.energy = min(1.5, (self.energy or 0) + 0.8)
    if st.floatingIcon or st.floatingSkull then
        self:_spawnFloatingIcon(w, h, st, wRead, hRead)
    end
    self.flashAlpha = 0.85
    self.flashR, self.flashG, self.flashB = cf[1], cf[2], cf[3]
    self.oneShotUntil = max(self.oneShotUntil, 0.9)
    setShown(self.frame, true)
    registerActive(self)
end

function ParticleMT:TriggerAbsorb()
    if self.iconCount then return self:IconBurst(nil, 1) end
    local w, h, wRead, hRead = safeSize(self.anchorTex or self.barHost or self.host, 120, 16)
    local vert = self.direction == "top" or self.direction == "bottom"
    for _ = 1, 8 do
        local ang = randRange(-1.1, 1.1)
        local spd = randRange(26, 64)
        local x, y = vert and (wRead == false and randRange(-2, 2) or randRange(-w * 0.4, w * 0.4)) or randRange(-3, 3),
            vert and randRange(-3, 3) or (hRead == false and randRange(-2, 2) or randRange(-h * 0.4, h * 0.4))
        local p = self:_spawn(
            x, y,
            cos(ang) * spd, sin(ang) * spd, -40,
            randRange(4, 8), randRange(0.35, 0.65),
            "Spark", "ADD",
            1.00, 0.97, 0.84, 0.55, 0.86, 1.00,
            0
        )
        p.burst = true
    end
    self.flashAlpha = 0.95
    self.flashR, self.flashG, self.flashB = 1.00, 0.94, 0.70
    self.oneShotUntil = max(self.oneShotUntil, 0.8)
    setShown(self.frame, true)
    registerActive(self)
end

function ParticleMT:TriggerShatter()
    self.shatterAge = 0.001
    self.shatterBurstDone = false
    self.oneShotUntil = max(self.oneShotUntil, CFG.SHATTER_DONE + 0.1)
    setShown(self.frame, true)
    registerActive(self)
end

-- Shatter shards anchor centered across barHost (the actual health bar) so they never scatter off-bar when a broken shield's fill collapses to 0 px.
function ParticleMT:_fireShatterShards()
    local w, h = safeSize(self.barHost or self.host, 120, 16)
    local dir = self.direction
    local vert = dir == "top" or dir == "bottom"
    for i = 1, min(14, self.poolSize) do
        local x, y
        if vert then
            local span = max(16, min(h, 160))
            x = randRange(-w * 0.45, w * 0.45)
            y = randRange(-span * 0.42, span * 0.42)
        else
            local span = max(20, min(w, 160))
            x = randRange(-span * 0.42, span * 0.42)
            y = randRange(-h * 0.45, h * 0.45)
        end
        local vx = randRange(-58, 68)
        local vy = randRange(18, 68)
        local isSpark = i > 10
        self:_spawn(
            x, y, vx, vy, -175,
            isSpark and randRange(4, 7) or randRange(6, 11),
            randRange(0.52, 0.92),
            isSpark and "Spark" or "Shard", "ADD",
            1.00, 0.96, 0.86, 0.48, 0.82, 1.00,
            isSpark and 0 or randRange(-7, 7), false, true
        )
    end
end

function ParticleMT:Stop()
    self.enabled = false
    trackAmbient(self)
    self:_clearAll()
    setShown(self.frame, false)
    unregisterActive(self)
end

function ParticleMT:SetEnabled(on)
    local want = on and true or false
    if self.enabled == want then return end
    self.enabled = want
    trackAmbient(self)
    if want then
        setShown(self.frame, true)
        registerActive(self)
    elseif self.preview or self.oneShotUntil <= 0 then
        self:_clearAll()
        setShown(self.frame, false)
        unregisterActive(self)
    end
end

function ParticleMT:SetPriority(p)
    if isSecret(p) or type(p) ~= "number" or self.priority == p then return end
    self.priority = p
    if self._ambOn then rebalanceAmbient() end
end

function ParticleMT:_clearAll()
    for i = 1, self.poolSize do
        local p = self.pool[i]
        p.life = 0
        setShown(p.tex, false)
    end
    setShown(self.flashRim, false)
    setShown(self.crackTex, false)
    self.flashAlpha = 0
    self.shatterAge = 0
    self.shatterBurstDone = false
    self.oneShotUntil = 0
    self.emitAcc = 0
    self.beatAge = 0
    self.beatSecondPending = false
    self.skullAge = 1.6
    self.energy = 0
end

function ParticleMT:_step(dt)
    local oneShot = self.oneShotUntil > 0
    if not self.enabled and not oneShot then
        self:_clearAll()
        setShown(self.frame, false)
        return false
    end
    if oneShot then
        self.oneShotUntil = max(0, self.oneShotUntil - dt)
    end
    local st = self.style or SCHOOL_STYLES.shadow
    if not safeShown(self.host)
        or (self.visibilityHost and not safeShown(self.visibilityHost))
        or (not oneShot and self.layerHost and not safeShown(self.layerHost)) then
        setShown(self.frame, false)
        if not self._hostHidden then
            self._hostHidden = true
            trackAmbient(self)
        end
        -- Event-only resting emitters (e.g. shield) clear & sleep immediately once hidden past any oneShot window.
        if not oneShot and (st.rate or 0) <= 0 and not st.heartbeat then
            self:_clearAll()
            return false
        end
        return true
    end
    if self._hostHidden then
        self._hostHidden = false
        trackAmbient(self)
    end
    syncFrameLayer(self.frame, self.layerHost or self.host, self.levelOffset)
    setShown(self.frame, true)

    local anchor = self.anchorTex or self.barHost or self.host
    local barAnchor = self.barHost or self.host
    local edgePoint = EDGE_POINTS[self.direction] or "RIGHT"
    local vert = self.direction == "top" or self.direction == "bottom"
    local w, h, wRead, hRead = safeSize(anchor, 80, 16)
    local energy = self.energy or 0
    if energy > 0 then
        energy = max(0, energy - 0.8 * dt)
        self.energy = energy
    end

    -- Ambient emission & bleed rhythmic heartbeat (paused while over the global ambient budget)
    if self.iconCount then
        self._iconAge = (self._iconAge or 1) + dt
        if self.enabled and not self.budgetPaused and self.iconCount > 0 and not self.iconsOnEvent then
            self.skullAge = self.skullAge + dt
            if self.skullAge >= max(ICON_GAP, ICON_EVERY / self.iconCount) then
                self.skullAge = 0
                self._iconNext = (self._iconNext or 0) % self.iconCount + 1
                self:_spawnIcon(self._iconNext)
            end
        end
    elseif self.enabled and not self.budgetPaused then
        self.emitAcc = self.emitAcc + dt * (st.rate or 2.8) * (1 + 1.5 * energy)
        while self.emitAcc >= 1 do
            self.emitAcc = self.emitAcc - 1
            self:_spawnAmbient(st, w, h, false, wRead, hRead)
        end
        if st.floatingIcon or st.floatingSkull then
            self.skullAge = self.skullAge + dt
            if self.skullAge >= (st.iconInterval or 2.6) then
                self.skullAge = 0
                self:_spawnFloatingIcon(w, h, st, wRead, hRead)
            end
        end
        if st.heartbeat then
            self.beatAge = self.beatAge + dt
            if self.beatAge >= CFG.BEAT_EVERY then
                self.beatAge = self.beatAge - CFG.BEAT_EVERY
                self.beatSecondPending = true
                -- Primary heartbeat pulse: tiny crimson jet off the wound
                self:_spawnAmbient(st, w, h, true, wRead, hRead)
                self:_spawnAmbient(st, w, h, true, wRead, hRead)
                self.flashAlpha = max(self.flashAlpha, 0.45)
                self.flashR, self.flashG, self.flashB = 1.0, 0.28, 0.24
            elseif self.beatSecondPending and self.beatAge >= CFG.BEAT_SECOND then
                self.beatSecondPending = false
                self:_spawnAmbient(st, w, h, true, wRead, hRead)
                self.flashAlpha = max(self.flashAlpha, 0.28)
            end
        end
    end

    -- Shatter strain (crack flash) -> glass shard burst
    if self.shatterAge > 0 then
        self.shatterAge = self.shatterAge + dt
        if self.shatterAge < CFG.SHATTER_STRAIN then
            local p = self.shatterAge / CFG.SHATTER_STRAIN
            setShown(self.crackTex, true)
            setLook(self.crackTex, 1.0, 0.96, 0.85, 0.35 + 0.65 * p)
        else
            setShown(self.crackTex, false)
            if not self.shatterBurstDone then
                self.shatterBurstDone = true
                self:_fireShatterShards()
                self.flashAlpha = 1.0
                self.flashR, self.flashG, self.flashB = 1.0, 0.97, 0.90
            end
            if self.shatterAge >= CFG.SHATTER_DONE then
                self.shatterAge = 0
            end
        end
    else
        setShown(self.crackTex, false)
    end

    -- Leading-edge flash rim (absorb / crit / heartbeat)
    if self.flashAlpha > 0.01 then
        self.flashAlpha = max(0, self.flashAlpha - dt * 2.6)
        if self._flashAnchor ~= anchor or self._flashPt ~= edgePoint then
            self._flashAnchor, self._flashPt = anchor, edgePoint
            self.flashRim:ClearAllPoints()
            self.flashRim:SetPoint("CENTER", anchor, edgePoint, 0, 0)
        end
        if vert then
            setSize(self.flashRim, max(14, w * 1.45), 14)
        else
            setSize(self.flashRim, 14, max(14, h * 1.45))
        end
        setShown(self.flashRim, true)
        setLook(self.flashRim, self.flashR, self.flashG, self.flashB, self.flashAlpha)
    else
        setShown(self.flashRim, false)
    end

    -- Integrate live particles
    local anyAlive = self.flashAlpha > 0.01 or self.shatterAge > 0
    local drag = exp(-2.4 * dt)
    -- Keep ADD energy white-lift modest so saturated school hues stay vivid instead of clipping to flat white.
    local lift = 0.15 * min(1, energy)
    local pixelMode = isPixelArt()
    for i = 1, self.poolSize do
        local p = self.pool[i]
        if p.life > 0 then
            p.age = p.age + dt
            if p.age >= p.life then
                p.life = 0
                setShown(p.tex, false)
            else
                anyAlive = true
                p.vy = p.vy + p.g * dt
                if p.burst then
                    p.vx = p.vx * drag
                    p.vy = p.vy * drag
                end
                p.x = p.x + p.vx * dt
                local phase = p.phase or 0
                if p.sway then
                    p.x = p.x + sin(p.age * 4.4 + phase) * 8 * dt
                elseif not p.burst and (p.sprite == "Bubble" or p.sprite == "Leaf" or p.sprite == "Mote" or p.sprite == "Star") then
                    p.x = p.x + sin(p.age * 3.4 + phase) * 4.5 * dt
                end
                p.y = p.y + p.vy * dt
                local prog = p.age / p.life
                local tex = p.tex
                local alpha
                if p.burst then
                    -- Quick 10% fade-in, then (1-p)^1.5 fall-off while shrinking to half size.
                    local inv = 1 - prog
                    alpha = (prog < 0.1 and prog / 0.1 or 1) * inv * sqrt(inv) * self.alphaScale
                    local s = pixelMode and max(2, floor(p.size * (1 - 0.5 * prog) + 0.5))
                        or (floor(p.size * (1 - 0.5 * prog) * 4 + 0.5) / 4)
                    setSize(tex, s, s)
                else
                    local fadeIn = prog < 0.15 and (prog / 0.15) or 1
                    local fadeOut = 1 - smoothstep(0.45, 1.0, prog)
                    alpha = fadeIn * fadeOut * self.alphaScale
                    if not pixelMode then
                        if p.sprite == "Bubble" then
                            local s = floor(p.size * (0.85 + 0.30 * prog) * 4 + 0.5) / 4
                            setSize(tex, s, s)
                        elseif p.sprite == "Spark" then
                            local s = floor(p.size * (1 - 0.42 * prog) * 4 + 0.5) / 4
                            setSize(tex, s, s)
                        end
                    end
                end
                local r = p.fr + (p.tr - p.fr) * prog
                local g = p.fg + (p.tg - p.fg) * prog
                local b = p.fb + (p.tb - p.fb) * prog
                if lift > 0 then
                    r, g, b = r + (1 - r) * lift, g + (1 - g) * lift, b + (1 - b) * lift
                end
                local tgtAnchor = p.onBar and barAnchor or p.at or anchor
                local relPt = p.onBar and "CENTER" or edgePoint
                local px = pixelMode and floor(p.x + 0.5) or (floor(p.x * 4 + 0.5) / 4)
                local py = pixelMode and floor(p.y + 0.5) or (floor(p.y * 4 + 0.5) / 4)
                if p._anchor ~= tgtAnchor or p._relPt ~= relPt then
                    p._anchor, p._relPt, p._px, p._py = tgtAnchor, relPt, px, py
                    tex:ClearAllPoints()
                    tex:SetPoint("CENTER", tgtAnchor, relPt, px, py)
                elseif p._px ~= px or p._py ~= py then
                    p._px, p._py = px, py
                    tex:SetPoint("CENTER", tgtAnchor, relPt, px, py)
                end
                if not pixelMode then
                    if p.spin ~= 0 and type(tex.SetRotation) == "function" then
                        p.rot = p.rot + p.spin * dt
                        tex:SetRotation(p.rot)
                    elseif p.sway and type(tex.SetRotation) == "function" then
                        tex:SetRotation(sin(p.age * 3.8 + phase) * 0.14)
                    end
                end
                setLook(tex, r, g, b, alpha)
                setShown(tex, true)
            end
        end
    end

    if not self.enabled and not anyAlive and self.oneShotUntil <= 0 then
        setShown(self.frame, false)
        return false
    end
    -- Paused by the ambient budget with nothing left to draw: sleep until rebalanceAmbient() or a burst wakes it.
    if self.budgetPaused and not anyAlive and self.oneShotUntil <= 0 then
        setShown(self.frame, false)
        return false
    end
    -- An event-only style (a resting shield) sleeps until its next absorb or shatter wakes it.
    if not anyAlive and self.oneShotUntil <= 0 and (st.rate or 0) <= 0 and not st.heartbeat then
        return false
    end
    return true
end

function BarFX.AttachParticles(parentFrame, opts)
    opts = opts or {}
    local layerHost = opts.layerHost or parentFrame
    local barHost = opts.barHost
    local actualParent, fellBack = safeOverlayParent(parentFrame)
    local fallbackVis = opts.visibilityHost
    if fellBack then fallbackVis = fallbackVis or barHost or parentFrame end
    local f = createOverlayFrame("Frame", nil, actualParent)
    f:SetAllPoints(barHost or parentFrame)
    if BIT.OwnOverlays then BIT.OwnOverlays[f] = true end
    local lvl = plainLevel(layerHost, 10) + (opts.levelOffset or 4)
    if type(f.SetUsingParentLevel) == "function" then pcall(f.SetUsingParentLevel, f, false) end
    if type(f.SetFrameLevel) == "function" then pcall(f.SetFrameLevel, f, min(lvl, 9999)) end
    setShown(f, false)

    local crackTex = f:CreateTexture(nil, "OVERLAY", nil, 5)
    crackTex:SetAllPoints(barHost or f)
    crackTex:SetTexture(FILL_DIR .. "Fill_fx_cracks", "REPEAT", "REPEAT")
    crackTex:SetBlendMode("ADD")
    if opts.maskBar then applyMask(crackTex, opts.maskBar, true) end
    setShown(crackTex, false)

    local flashRim = f:CreateTexture(nil, "OVERLAY", nil, 6)
    flashRim:SetTexture(FX_DIR .. "Glow")
    flashRim:SetBlendMode("ADD")
    setShown(flashRim, false)

    local poolSize = opts.poolSize or CFG.PARTICLE_POOL
    local pool = {}
    for i = 1, poolSize do
        local tex = f:CreateTexture(nil, "OVERLAY", nil, 7)
        tex:SetTexture(FX_DIR .. "Mote")
        tex:SetBlendMode("ADD")
        setShown(tex, false)
        disableSnap(tex)
        pool[i] = { tex = tex, life = 0, age = 0, x = 0, y = 0, vx = 0, vy = 0, g = 0, size = 6,
            spin = 0, rot = 0, onBar = false, sprite = "Mote", blend = "ADD", fr = 1, fg = 1, fb = 1, tr = 1, tg = 1, tb = 1 }
    end

    local inst = setmetatable({
        host = actualParent,
        layerHost = opts.layerHost,
        barHost = barHost,
        crackMaskBar = opts.maskBar,
        visibilityHost = fallbackVis,
        clampToBar = opts.clampToBar == true,
        frame = f,
        levelOffset = opts.levelOffset or 4,
        anchorTex = opts.anchorTex,
        direction = opts.direction or "right",
        preview = opts.preview == true,
        crackTex = crackTex,
        flashRim = flashRim,
        pool = pool,
        poolSize = poolSize,
        enabled = false,
        emitAcc = 0,
        beatAge = 0,
        beatSecondPending = false,
        skullAge = 1.6,
        shatterAge = 0,
        shatterBurstDone = false,
        flashAlpha = 0,
        flashR = 1, flashG = 1, flashB = 1,
        oneShotUntil = 0,
        alphaScale = 1,
        energy = 0,
        priority = (not isSecret(opts.priority) and type(opts.priority) == "number") and opts.priority or 2,
        budgetPaused = false,
        _ambOn = false,
        _ambSince = 0,
        _hostHidden = false,
    }, ParticleMT)
    inst:SetStyle(opts.style or "shadow")
    return inst
end

---------------------------------------------------------------------------------------------
-- 3. Weakened Soul Recovery FX (15 s ash -> ember -> gold -> white-hot shield-ready flash)
---------------------------------------------------------------------------------------------

local SOUL_ASH   = { 0.56, 0.54, 0.52 }
local SOUL_EMBER = { 0.94, 0.44, 0.16 }
local SOUL_GOLD  = { 1.00, 0.85, 0.46 }
local SOUL_WHITE = { 1.00, 0.97, 0.88 }

local SoulMT = {}
SoulMT.__index = SoulMT

function SoulMT:Start(remaining)
    local dur = (not isSecret(remaining) and type(remaining) == "number" and remaining > 0)
        and min(remaining, CFG.SOUL_SECONDS) or CFG.SOUL_SECONDS
    self.duration = CFG.SOUL_SECONDS
    self.elapsed = CFG.SOUL_SECONDS - dur
    self.flashAge = 0
    self.active = true
    if self.enabled then
        setShown(self.frame, true)
        registerActive(self)
    end
end

function SoulMT:Stop()
    self.active = false
    self.flashAge = 0
    self.previewCycle = false
    setShown(self.frame, false)
    unregisterActive(self)
end

function SoulMT:SetPreviewCycle(on)
    self.previewCycle = on and true or false
    if self.previewCycle then
        self.enabled = true
        self.active = true
        self.duration = 4.5 -- sped up for crisp live preview visibility
        self.elapsed = 0
        self.flashAge = 0
        setShown(self.frame, true)
        registerActive(self)
    else
        self:Stop()
    end
end

function SoulMT:SetEnabled(on)
    local want = on and true or false
    if self.enabled == want then return end
    self.enabled = want
    if not want then
        setShown(self.frame, false)
        unregisterActive(self)
    elseif self.active or self.flashAge > 0 then
        setShown(self.frame, true)
        registerActive(self)
    end
end

function SoulMT:SetHost(healthBar)
    if not healthBar or self.healthBar == healthBar then return end
    if not safeSetParent(self.frame, healthBar) then return end
    self.healthBar = healthBar
    self.frame:ClearAllPoints()
    self.frame:SetAllPoints(healthBar)
    self.frame._bfxStrata, self.frame._bfxLvl = nil, nil
    self.insetAt = nil
    self._axisAt, self._ashLay, self._rimLay, self._starAnchor, self._starPt = nil, nil, nil, nil, nil
    syncFrameLayer(self.frame, healthBar, self.levelOffset)
    applyMask(self.ashTex, healthBar, true)
    applyMask(self.rim, healthBar, true)
end

function SoulMT:_step(dt)
    if not self.enabled then return false end
    if not self.active and self.flashAge <= 0 then
        setShown(self.frame, false)
        return false
    end
    if not safeShown(self.healthBar) then
        setShown(self.frame, false)
        if not self.previewCycle then
            if self.active then
                self.elapsed = self.elapsed + dt
                if self.elapsed >= (self.duration or CFG.SOUL_SECONDS) then
                    self.active = false
                    self.flashAge = 0.001
                end
            elseif self.flashAge > 0 then
                self.flashAge = self.flashAge + dt
                if self.flashAge >= CFG.SOUL_FLASH then
                    self.flashAge = 0
                    return false
                end
            end
        end
        return true
    end
    syncFrameLayer(self.frame, self.healthBar, self.levelOffset)
    setShown(self.frame, true)
    local now = type(GetTime) == "function" and GetTime() or 0
    local fill, w, h, vert, rev, topIn, botIn
    if self._axisAt and (now - self._axisAt) < 0.5 and self._cachedFill then
        fill, w, h, vert, rev, topIn, botIn = self._cachedFill, self._cachedW, self._cachedH, self._cachedVert, self._cachedRev, self._cachedTop, self._cachedBot
    else
        fill = self.healthBar
        if type(self.healthBar.GetStatusBarTexture) == "function" then
            local okF, fTex = pcall(self.healthBar.GetStatusBarTexture, self.healthBar)
            if okF and not isSecret(fTex) and type(fTex) == "table" then fill = fTex end
        end
        w, h = safeSize(self.healthBar, 120, 18)
        vert, rev = barAxis(self.healthBar)
        topIn, botIn = 0, 0
        if not vert then
            if BIT.Plate and type(BIT.Plate.BarInset) == "function" then
                topIn, botIn = BIT.Plate.BarInset(self.healthBar)
            elseif type(self.healthBar.uptBarInset) == "table" then
                topIn, botIn = self.healthBar.uptBarInset[1] or 0, self.healthBar.uptBarInset[2] or 0
            end
            if topIn == 0 and botIn == 0 and BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.UnmaskedInset) == "function" then
                topIn, botIn = BIT.UI.BarMask.UnmaskedInset(self.healthBar)
            end
        end
        self._axisAt, self._cachedFill, self._cachedW, self._cachedH = now, fill, w, h
        self._cachedVert, self._cachedRev, self._cachedTop, self._cachedBot = vert, rev, topIn, botIn
    end
    local edgePt = vert and (rev and "BOTTOM" or "TOP") or (rev and "LEFT" or "RIGHT")
    local visH = max(4, h - topIn - botIn)
    local midY = (botIn - topIn) * 0.5

    if self.active then
        self.elapsed = self.elapsed + dt
        local p = self.elapsed / (self.duration or CFG.SOUL_SECONDS)
        if p >= 1 then
            self.active = false
            self.flashAge = 0.001
        else
            local r, g, b
            if p < 0.55 then
                r, g, b = mix3(SOUL_ASH, SOUL_EMBER, smoothstep(0.12, 0.55, p))
            else
                r, g, b = mix3(SOUL_EMBER, SOUL_GOLD, smoothstep(0.55, 1.0, p))
            end
            local ashA = 0.68 * (1 - p * 0.25)
            local ashSpan = min(24, vert and h or w)
            local ashKey = (vert and "V" or "H") .. (rev and "R" or "N") .. ":" .. topIn .. ":" .. botIn
            local ashReanchor = self._ashAnchor ~= fill or self._ashLay ~= ashKey
            if ashReanchor then
                self._ashAnchor, self._ashLay = fill, ashKey
                self.ashTex:ClearAllPoints()
            end
            if vert then
                if rev then
                    if ashReanchor then
                        self.ashTex:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT", 0, 0)
                        self.ashTex:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 0, 0)
                    end
                    setGradientV(self.ashTex, r, g, b, ashA, 0)
                else
                    if ashReanchor then
                        self.ashTex:SetPoint("TOPLEFT", fill, "TOPLEFT", 0, 0)
                        self.ashTex:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, 0)
                    end
                    setGradientV(self.ashTex, r, g, b, 0, ashA)
                end
                setHeight(self.ashTex, ashSpan)
            elseif rev then
                if ashReanchor then
                    self.ashTex:SetPoint("TOPLEFT", fill, "TOPLEFT", 0, -topIn)
                    self.ashTex:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT", 0, botIn)
                end
                setWidth(self.ashTex, ashSpan)
                setGradientH(self.ashTex, r, g, b, ashA, 0)
            else
                if ashReanchor then
                    self.ashTex:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, -topIn)
                    self.ashTex:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 0, botIn)
                end
                setWidth(self.ashTex, ashSpan)
                setGradientH(self.ashTex, r, g, b, 0, ashA)
            end
            setShown(self.ashTex, true)

            local pulseRate = 2.5 + p * 7.5
            local pulse = 0.5 + 0.5 * sin(self.elapsed * pulseRate)
            local rimKey = "A:" .. ashKey
            local rimReanchor = self._rimAnchor ~= fill or self._rimLay ~= rimKey
            if rimReanchor then
                self._rimAnchor, self._rimLay = fill, rimKey
                self.rim:ClearAllPoints()
                if vert then
                    self.rim._bfxL = nil
                    if rev then
                        self.rim:SetPoint("LEFT", fill, "BOTTOMLEFT", -1, 0)
                        self.rim:SetPoint("RIGHT", fill, "BOTTOMRIGHT", 1, 0)
                        self.rim:SetTexCoord(0, 0, 1, 0, 0, 1, 1, 1)
                    else
                        self.rim:SetPoint("LEFT", fill, "TOPLEFT", -1, 0)
                        self.rim:SetPoint("RIGHT", fill, "TOPRIGHT", 1, 0)
                        self.rim:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
                    end
                elseif rev then
                    self.rim:SetPoint("TOP", fill, "TOPLEFT", 0, 1 - topIn)
                    self.rim:SetPoint("BOTTOM", fill, "BOTTOMLEFT", 0, botIn - 1)
                    setCoords(self.rim, 1, 0, 0, 1)
                else
                    self.rim:SetPoint("TOP", fill, "TOPRIGHT", 0, 1 - topIn)
                    self.rim:SetPoint("BOTTOM", fill, "BOTTOMRIGHT", 0, botIn - 1)
                    setCoords(self.rim, 0, 1, 0, 1)
                end
            end
            local rimThick = floor((8 + p * 4) * 4 + 0.5) / 4
            if vert then setHeight(self.rim, rimThick) else setWidth(self.rim, rimThick) end
            setShown(self.rim, true)
            setLook(self.rim, r, g, b, (0.25 + 0.65 * p) * (0.65 + 0.35 * pulse))

            for i = 1, 4 do
                local sp = self.specks[i]
                local phase = (self.elapsed * (1.1 + i * 0.2) + i * 1.4) % 1
                local sx, sy
                if vert then
                    sx = ((i - 2.5) / 2.2) * (w * 0.38)
                    sy = (rev and 1 or -1) * min(20, h * 0.45) * (1 - phase)
                else
                    sx = (rev and 1 or -1) * min(20, w * 0.45) * (1 - phase)
                    sy = midY + ((i - 2.5) / 2.2) * (visH * 0.38)
                end
                sx, sy = floor(sx * 4 + 0.5) / 4, floor(sy * 4 + 0.5) / 4
                if sp._anchor ~= fill or sp._pt ~= edgePt then
                    sp._anchor, sp._pt = fill, edgePt
                    sp:ClearAllPoints()
                end
                sp:SetPoint("CENTER", fill, edgePt, sx, sy)
                local spSz = floor((4 + p * 2.5) * 4 + 0.5) / 4
                setSize(sp, spSz, spSz)
                setShown(sp, true)
                setLook(sp, r, g, b, sin(phase * pi) * (0.45 + 0.5 * p))
            end
            setShown(self.star, false)
            return true
        end
    end

    if self.flashAge > 0 then
        self.flashAge = self.flashAge + dt
        local fp = self.flashAge / CFG.SOUL_FLASH
        setShown(self.ashTex, false)
        for i = 1, 4 do setShown(self.specks[i], false) end
        if fp >= 1 then
            self.flashAge = 0
            setShown(self.rim, false)
            setShown(self.star, false)
            if self.previewCycle then
                self.active = true
                self.elapsed = 0
                return true
            end
            setShown(self.frame, false)
            return false
        end
        local a = (1 - fp) * (1 - fp)
        local rimKey = "F:" .. (vert and "V" or "H") .. (rev and "R" or "N") .. ":" .. topIn .. ":" .. botIn
        if self._rimAnchor ~= fill or self._rimLay ~= rimKey then
            self._rimAnchor, self._rimLay = fill, rimKey
            self.rim:ClearAllPoints()
            if vert then
                self.rim._bfxL = nil
                if rev then
                    self.rim:SetPoint("LEFT", fill, "BOTTOMLEFT", -2, 0)
                    self.rim:SetPoint("RIGHT", fill, "BOTTOMRIGHT", 2, 0)
                    self.rim:SetTexCoord(0, 0, 1, 0, 0, 1, 1, 1)
                else
                    self.rim:SetPoint("LEFT", fill, "TOPLEFT", -2, 0)
                    self.rim:SetPoint("RIGHT", fill, "TOPRIGHT", 2, 0)
                    self.rim:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
                end
            elseif rev then
                self.rim:SetPoint("TOP", fill, "TOPLEFT", 0, 2 - topIn)
                self.rim:SetPoint("BOTTOM", fill, "BOTTOMLEFT", 0, botIn - 2)
                setCoords(self.rim, 1, 0, 0, 1)
            else
                self.rim:SetPoint("TOP", fill, "TOPRIGHT", 0, 2 - topIn)
                self.rim:SetPoint("BOTTOM", fill, "BOTTOMRIGHT", 0, botIn - 2)
                setCoords(self.rim, 0, 1, 0, 1)
            end
        end
        local fThick = floor((10 + fp * 14) * 4 + 0.5) / 4
        if vert then setHeight(self.rim, fThick) else setWidth(self.rim, fThick) end
        setShown(self.rim, true)
        setLook(self.rim, SOUL_WHITE[1], SOUL_WHITE[2], SOUL_WHITE[3], a)

        local sy = vert and 0 or midY
        if self._starAnchor ~= fill or self._starPt ~= edgePt or self._starY ~= sy then
            self._starAnchor, self._starPt, self._starY = fill, edgePt, sy
            self.star:ClearAllPoints()
            self.star:SetPoint("CENTER", fill, edgePt, 0, sy)
        end
        local sz = floor((14 + fp * 22) * 2 + 0.5) / 2
        setSize(self.star, sz, sz)
        setShown(self.star, true)
        setLook(self.star, SOUL_WHITE[1], SOUL_WHITE[2], SOUL_WHITE[3], a)
    end
    return true
end

function BarFX.AttachWeakenedSoul(healthBar, opts)
    opts = opts or {}
    local f = createOverlayFrame("Frame", nil, healthBar)
    f:SetAllPoints(healthBar)
    local lvl = plainLevel(healthBar, 10) + (opts.levelOffset or 5)
    if type(f.SetFrameLevel) == "function" then pcall(f.SetFrameLevel, f, min(lvl, 9999)) end
    setShown(f, false)

    local ashTex = f:CreateTexture(nil, "OVERLAY", nil, 1)
    ashTex:SetTexture(WHITE)
    applyMask(ashTex, healthBar, true)

    local rim = f:CreateTexture(nil, "OVERLAY", nil, 3)
    rim:SetTexture(FX_DIR .. "Rim")
    rim:SetBlendMode("ADD")
    applyMask(rim, healthBar, true)

    local star = f:CreateTexture(nil, "OVERLAY", nil, 5)
    star:SetTexture(FX_DIR .. "Star")
    star:SetBlendMode("ADD")
    star:Hide()

    local specks = {}
    for i = 1, 4 do
        local sp = f:CreateTexture(nil, "OVERLAY", nil, 4)
        sp:SetTexture(FX_DIR .. "Mote")
        sp:SetBlendMode("ADD")
        sp:Hide()
        specks[i] = sp
    end

    return setmetatable({
        healthBar = healthBar,
        frame = f,
        levelOffset = opts.levelOffset or 5,
        ashTex = ashTex,
        rim = rim,
        star = star,
        specks = specks,
        preview = opts.preview == true,
        enabled = opts.enabled == true,
        active = false,
        duration = CFG.SOUL_SECONDS,
        elapsed = 0,
        flashAge = 0,
        previewCycle = false,
    }, SoulMT)
end

---------------------------------------------------------------------------------------------
-- 4. ResourceDing Warlock Soul Shard Crystal FX (levitation, aura breathing, facet glint & gain burst)
---------------------------------------------------------------------------------------------

local function newTinyPool(frame, count)
    local pool = {}
    for i = 1, count do
        local tex = frame:CreateTexture(nil, "OVERLAY", nil, 6)
        tex:SetTexture(FX_DIR .. "Spark")
        tex:SetBlendMode("ADD")
        disableSnap(tex)
        tex:Hide()
        pool[i] = { tex = tex, life = 0, age = 0, anchor = nil, x = 0, y = 0, vx = 0, vy = 0, g = 0, size = 5,
            spin = 0, rot = 0, sprite = "Spark", fr = 1, fg = 1, fb = 1, tr = 1, tg = 1, tb = 1 }
    end
    return pool
end

local function spawnTiny(pool, anchor, x, y, vx, vy, g, size, life, sprite, fr, fg, fb, tr, tg, tb, spin)
    local p
    for i = 1, #pool do
        if pool[i].life <= 0 then p = pool[i] break end
    end
    if not p then
        p = pool[1]
        for i = 2, #pool do if pool[i].age > p.age then p = pool[i] end end
    end
    p.anchor, p.x, p.y, p.vx, p.vy, p.g = anchor, x, y, vx, vy, g or 0
    p.size, p.age, p.life, p.spin = size or 5, 0, life or 0.55, spin or 0
    p.rot = spin and spin ~= 0 and randRange(0, 6.28) or 0
    p.fr, p.fg, p.fb, p.tr, p.tg, p.tb = fr, fg, fb, tr, tg, tb
    if p.sprite ~= sprite then p.sprite = sprite; p.tex:SetTexture(FX_DIR .. sprite) end
    if p.spin == 0 and type(p.tex.SetRotation) == "function" then p.tex:SetRotation(0) end
    setSize(p.tex, p.size, p.size)
    -- Defer showing until stepTinyPool() positions SetPoint and sets alpha so recycled slots never flash 1 frame at stale coords.
    setShown(p.tex, false)
end

local function stepTinyPool(pool, dt)
    local any = false
    for i = 1, #pool do
        local p = pool[i]
        if p.life > 0 then
            p.age = p.age + dt
            if p.age >= p.life or not p.anchor then
                p.life = 0
                setShown(p.tex, false)
            else
                any = true
                p.vy = p.vy + p.g * dt
                p.x = p.x + p.vx * dt
                p.y = p.y + p.vy * dt
                local prog = p.age / p.life
                local fadeIn = prog < 0.14 and (prog / 0.14) or 1
                local fadeOut = 1 - smoothstep(0.4, 1.0, prog)
                local tex = p.tex
                tex:ClearAllPoints()
                tex:SetPoint("CENTER", p.anchor, "CENTER", p.x, p.y)
                if p.spin ~= 0 and type(tex.SetRotation) == "function" then
                    p.rot = p.rot + p.spin * dt
                    tex:SetRotation(p.rot)
                end
                setLook(tex, p.fr + (p.tr - p.fr) * prog, p.fg + (p.tg - p.fg) * prog, p.fb + (p.tb - p.fb) * prog, fadeIn * fadeOut)
                setShown(tex, true)
            end
        end
    end
    return any
end

local ShardFXMT = {}
ShardFXMT.__index = ShardFXMT

function ShardFXMT:_resetDiamonds()
    local size = self.size or 14
    local n = self.shown or 0
    for i = 1, #self.diamonds do
        local d = self.diamonds[i]
        if type(d) == "table" then
            if d.gem then
                d.gem:ClearAllPoints()
                d.gem:SetAllPoints(d)
            end
            if d.bezel then
                d.bezel:ClearAllPoints()
                d.bezel:SetAllPoints(d)
            end
            if d.glow then
                d.glow:ClearAllPoints()
                d.glow:SetPoint("CENTER", d, "CENTER", 0, 0)
                d.glow._bfxShown, d.glow._bfxW, d.glow._bfxH, d.glow._bfxA = nil, nil, nil, nil
                d.glow:SetSize(size * 2.0, size * 2.0)
                d.glow:SetAlpha(1)
                d.glow:SetShown(d._hasGlow == true and i == n and n > 0)
            end
            d._bfxDy, d._bfxSz, d._bfxGlowDy = nil, nil, nil
        end
    end
    for i = 1, #self.pool do self.pool[i].life = 0; setShown(self.pool[i].tex, false) end
    setShown(self.glint, false)
end

function ShardFXMT:SetEnabled(on)
    local want = on and true or false
    if self.enabled == want then return end
    self.enabled = want
    if want then
        setShown(self.frame, true)
        registerActive(self)
    else
        self:_resetDiamonds()
        setShown(self.frame, false)
        unregisterActive(self)
    end
end

function ShardFXMT:SetOpacity(alpha)
    local a = (not isSecret(alpha) and type(alpha) == "number") and alpha or 1
    if a < 0 then a = 0 elseif a > 1 then a = 1 end
    self.alphaScale = a
    if self.frame and type(self.frame.SetAlpha) == "function" then self.frame:SetAlpha(a) end
end

function ShardFXMT:SetState(shown, size)
    local s = (not isSecret(shown)) and tonumber(shown) or 0
    self.shown = max(0, floor(s))
    if not isSecret(size) and type(size) == "number" and size > 0 then self.size = size end
    if self.enabled and self.shown > 0 then
        setShown(self.frame, true)
        registerActive(self)
    end
end

function ShardFXMT:TriggerGain(idx)
    if not self.enabled or isSecret(idx) then return end
    local d = self.diamonds[idx]
    if type(d) ~= "table" then return end
    self.pops[idx] = 0.001
    for i = 1, 6 do
        local ang = randRange(0, 6.28)
        local spd = randRange(22, 46)
        local isShard = i <= 2
        spawnTiny(self.pool, d, 0, 0, cos(ang) * spd, sin(ang) * spd + 10, -45,
            isShard and randRange(5, 7) or randRange(4, 6.5), randRange(0.38, 0.68),
            isShard and "Shard" or "Spark",
            0.96, 0.72, 1.00, 0.56, 0.14, 0.96, isShard and randRange(-6, 6) or 0)
    end
    setShown(self.frame, true)
    registerActive(self)
end

function ShardFXMT:_step(dt)
    if not self.enabled then return false end
    if (self.shown or 0) <= 0 then
        setShown(self.frame, false)
        return stepTinyPool(self.pool, dt)
    end
    if not safeShown(self.row) then
        setShown(self.frame, false)
        return true
    end
    syncFrameLayer(self.frame, self.row, self.levelOffset)
    setShown(self.frame, true)
    self.t = self.t + dt
    local n = self.shown
    local base = self.size or 14
    local pixelMode = isPixelArt()

    for i = 1, n do
        local d = self.diamonds[i]
        if type(d) == "table" and safeShown(d) then
            local popAge = self.pops[i]
            local sc, popHop = 1, 0
            if popAge then
                popAge = popAge + dt
                if popAge >= 0.24 then
                    self.pops[i] = nil
                else
                    self.pops[i] = popAge
                    if pixelMode then
                        -- Integer-pixel hop (no fractional scaling mixels on pixel art).
                        popHop = popAge < 0.11 and 2 or 0
                    elseif popAge < 0.09 then
                        local u = popAge / 0.09
                        sc = 0.74 + 0.50 * (1 - (1 - u) * (1 - u))
                    else
                        local u = (popAge - 0.09) / 0.15
                        sc = 1.24 - 0.24 * smoothstep(0, 1, u)
                    end
                end
            end
            local bob = pixelMode
                and (floor(sin(self.t * 2.8 + i * 0.9) * 1.35 + 0.5) + popHop)
                or (floor(sin(self.t * 2.8 + i * 0.9) * 1.45 * 4 + 0.5) / 4)
            local sz = pixelMode and max(1, floor(base + 0.5)) or (floor(base * sc * 2 + 0.5) / 2)
            if d._bfxDy ~= bob or d._bfxSz ~= sz then
                d._bfxDy, d._bfxSz = bob, sz
                if d.gem then
                    d.gem:ClearAllPoints()
                    d.gem:SetPoint("CENTER", d, "CENTER", 0, bob)
                    d.gem:SetSize(sz, sz)
                end
                if d.bezel then
                    d.bezel:ClearAllPoints()
                    d.bezel:SetPoint("CENTER", d, "CENTER", 0, bob)
                    d.bezel:SetSize(sz, sz)
                end
            end
            if d.glow and d._hasGlow then
                local pulse = 0.5 + 0.5 * sin(self.t * 3.4 + i * 0.9)
                local newest = (i == n)
                if not d.glow:IsShown() then d.glow:Show() end
                if d._bfxGlowDy ~= bob then
                    d._bfxGlowDy = bob
                    d.glow:ClearAllPoints()
                    d.glow:SetPoint("CENTER", d, "CENTER", 0, bob)
                end
                local gs = pixelMode
                    and max(1, floor(base * (newest and 2.0 or 1.65) + 0.5))
                    or (base * ((newest and 2.05 or 1.65) + 0.28 * pulse) * sc)
                setSize(d.glow, gs, gs)
                local op = self.alphaScale or 1
                setAlpha(d.glow, ((newest and 0.65 or 0.32) + (newest and 0.35 or 0.22) * pulse) * op)
            end
        end
    end

    -- Periodic crystal facet glint star hopping across the lit shards
    local cyc = self.t % 1.35
    if cyc < 0.42 then
        local idx = (floor(self.t / 1.35) % n) + 1
        local d = self.diamonds[idx]
        if type(d) == "table" and safeShown(d) then
            local gp = cyc / 0.42
            local ga = sin(gp * pi)
            self.glint:ClearAllPoints()
            self.glint:SetPoint("CENTER", d, "CENTER", base * 0.16, (d._bfxDy or 0) + base * 0.20)
            local gsz = (base * 0.65) * (0.6 + 0.55 * ga)
            setSize(self.glint, gsz, gsz)
            setShown(self.glint, true)
            setLook(self.glint, 0.96, 0.80, 1.00, ga * 0.92)
        else
            setShown(self.glint, false)
        end
    else
        setShown(self.glint, false)
    end

    -- Gentle rising violet soul wisps from the newest shard
    self.wispAcc = self.wispAcc + dt * 2.2
    if self.wispAcc >= 1 then
        self.wispAcc = self.wispAcc - 1
        local newest = self.diamonds[n]
        if type(newest) == "table" and safeShown(newest) then
            spawnTiny(self.pool, newest, randRange(-base * 0.25, base * 0.25), randRange(0, base * 0.2),
                randRange(-5, 5), randRange(10, 18), 4, randRange(3.5, 5.5), randRange(0.55, 0.95),
                "Mote", 0.90, 0.55, 1.00, 0.46, 0.10, 0.88, 0)
        end
    end

    stepTinyPool(self.pool, dt)
    return true
end

function BarFX.AttachShardFX(row, diamonds, opts)
    opts = opts or {}
    local f = createOverlayFrame("Frame", nil, row)
    f:SetAllPoints(row)
    local lvl = plainLevel(row, 10) + (opts.levelOffset or 4)
    if type(f.SetFrameLevel) == "function" then pcall(f.SetFrameLevel, f, min(lvl, 9999)) end
    setShown(f, false)

    local glint = f:CreateTexture(nil, "OVERLAY", nil, 7)
    glint:SetTexture(FX_DIR .. "Star")
    glint:SetBlendMode("ADD")
    disableSnap(glint)
    glint:Hide()

    return setmetatable({
        row = row,
        diamonds = diamonds,
        frame = f,
        levelOffset = opts.levelOffset or 4,
        glint = glint,
        pool = newTinyPool(f, 12),
        pops = {},
        shown = 0,
        size = opts.size or 14,
        t = random() * 10,
        wispAcc = 0,
        enabled = false,
    }, ShardFXMT)
end

---------------------------------------------------------------------------------------------
-- 6. ResourceDing Combo Point Dot FX (gain pop & burst, full 5/5 finisher surge, secret-safe)
---------------------------------------------------------------------------------------------

local DotFXMT = {}
DotFXMT.__index = DotFXMT

-- Ensures each combo dot has a round native-fill-anchored glossy energy sheen (width 0 when empty, visible only when lit — 100% combat-secret safe).
local function ensureDotSheen(self, i, dot)
    local fill = type(dot.GetStatusBarTexture) == "function" and dot:GetStatusBarTexture() or nil
    if isSecret(fill) or type(fill) ~= "table" then return nil end
    local fullFill = type(dot.overlay) == "table" and type(dot.overlay.GetStatusBarTexture) == "function"
        and dot.overlay:GetStatusBarTexture() or nil
    if isSecret(fullFill) or type(fullFill) ~= "table" then fullFill = nil end
    local circleMask = type(dot.overlay) == "table" and type(dot.overlay.circleMask) == "table" and dot.overlay.circleMask or nil
    local entry = self.sheens[i]
    if entry and entry.dot == dot and entry.fill == fill and entry.fullFill == fullFill and entry.mask == circleMask then
        return entry
    end
    local tex = entry and entry.tex or self.frame:CreateTexture(nil, "OVERLAY", nil, 3)
    tex:SetTexture(FILL_DIR .. "Fill_fx_flames", "REPEAT", "REPEAT")
    tex:SetBlendMode("ADD")
    disableSnap(tex)
    tex:ClearAllPoints()
    tex:SetAllPoints(fill)
    if entry and entry.mask and type(tex.RemoveMaskTexture) == "function" then
        pcall(tex.RemoveMaskTexture, tex, entry.mask)
    end
    if circleMask and type(tex.AddMaskTexture) == "function" then
        pcall(tex.AddMaskTexture, tex, circleMask)
    end
    local fullTex = entry and entry.fullTex
    if fullFill then
        if not fullTex then
            fullTex = self.frame:CreateTexture(nil, "OVERLAY", nil, 4)
            fullTex:SetTexture(FILL_DIR .. "Fill_fx_caustics", "REPEAT", "REPEAT")
            fullTex:SetBlendMode("ADD")
            disableSnap(fullTex)
        end
        fullTex:ClearAllPoints()
        fullTex:SetAllPoints(fullFill)
        if entry and entry.mask and type(fullTex.RemoveMaskTexture) == "function" then
            pcall(fullTex.RemoveMaskTexture, fullTex, entry.mask)
        end
        if circleMask and type(fullTex.AddMaskTexture) == "function" then
            pcall(fullTex.AddMaskTexture, fullTex, circleMask)
        end
    end
    entry = { dot = dot, fill = fill, fullFill = fullFill, mask = circleMask, tex = tex, fullTex = fullTex }
    self.sheens[i] = entry
    return entry
end

function DotFXMT:_resetDots()
    local base = self.size or 14
    for i = 1, #self.dots do
        local dot = self.dots[i]
        if type(dot) == "table" then
            if dot.glow then
                dot.glow._bfxShown, dot.glow._bfxR, dot.glow._bfxG, dot.glow._bfxB, dot.glow._bfxA = nil, nil, nil, nil, nil
                dot.glow._bfxW, dot.glow._bfxH = nil, nil
                dot.glow:SetSize(base * 1.9, base * 1.9)
                dot.glow:SetVertexColor(1, 1, 1, 1)
                dot.glow:SetAlpha(1)
            end
            if dot.overlay then
                dot.overlay._bfxA = nil
                dot.overlay:SetAlpha(1)
            end
        end
    end
    for _, entry in pairs(self.sheens) do
        if entry.tex then setShown(entry.tex, false) end
        if entry.fullTex then setShown(entry.fullTex, false) end
    end
    for i = 1, #self.pool do self.pool[i].life = 0; setShown(self.pool[i].tex, false) end
    setShown(self.flashTex, false)
end

function DotFXMT:SetEnabled(on)
    local want = on and true or false
    if self.enabled == want then return end
    self.enabled = want
    if want then
        setShown(self.frame, true)
        registerActive(self)
    else
        self:_resetDots()
        setShown(self.frame, false)
        unregisterActive(self)
    end
end

function DotFXMT:SetOpacity(alpha)
    local a = (not isSecret(alpha) and type(alpha) == "number") and alpha or 1
    if a < 0 then a = 0 elseif a > 1 then a = 1 end
    self.alphaScale = a
    if self.frame and type(self.frame.SetAlpha) == "function" then self.frame:SetAlpha(a) end
end

-- Forget the cached glow look so the next tick re-applies it (call after repainting dot.glow outside BarFX, e.g. Orbs.Paint).
function DotFXMT:Invalidate()
    for i = 1, #self.dots do
        local dot = self.dots[i]
        if type(dot) == "table" and dot.glow then
            dot.glow._bfxR, dot.glow._bfxG, dot.glow._bfxB, dot.glow._bfxA, dot.glow._bfxShown = nil, nil, nil, nil, nil
        end
    end
end

-- count is nil when secret on Forever in combat (never compared in Lua).
function DotFXMT:SetState(total, count, size, full)
    local t = (not isSecret(total)) and tonumber(total) or 0
    local newTotal = max(0, floor(t))
    local newCount = (not isSecret(count) and type(count) == "number") and floor(count) or nil
    local newFull = full == true
    local newSize = (not isSecret(size) and type(size) == "number" and size > 0) and size or self.size
    -- Only a real change invalidates the glow caches (UNIT_POWER_FREQUENT calls this many times a second).
    local changed = self.total ~= newTotal or self.count ~= newCount or self.full ~= newFull or self.size ~= newSize
    self.total, self.count, self.full, self.size = newTotal, newCount, newFull, newSize
    if changed then self:Invalidate() end
    if self.enabled and self.total > 0 then
        setShown(self.frame, true)
        registerActive(self)
    end
end

function DotFXMT:TriggerGain(idx, isFull)
    if not self.enabled or isSecret(idx) then return end
    local dot = self.dots[idx]
    if type(dot) ~= "table" then return end
    self.pops[idx] = 0.001
    local fr, fg, fb = isFull and 0.65 or 1.00, isFull and 1.00 or 0.88, isFull and 0.45 or 0.34
    local tr, tg, tb = isFull and 0.22 or 1.00, isFull and 0.92 or 0.36, isFull and 0.28 or 0.12
    local n = isFull and 8 or 5
    for _ = 1, n do
        local ang = randRange(0, 6.28)
        local spd = randRange(20, isFull and 54 or 40)
        spawnTiny(self.pool, dot, 0, 0, cos(ang) * spd, sin(ang) * spd + 8, -45,
            randRange(4, isFull and 7 or 6), randRange(0.32, 0.58), "Spark",
            fr, fg, fb, tr, tg, tb, 0)
    end
    setShown(self.frame, true)
    registerActive(self)
end

function DotFXMT:TriggerSpend()
    if not self.enabled then return end
    local n = min(self.total or 0, #self.dots)
    for i = 1, n do
        local dot = self.dots[i]
        if type(dot) == "table" then
            spawnTiny(self.pool, dot, 0, 0, randRange(-18, 18), randRange(12, 28), -30,
                randRange(4, 6), randRange(0.30, 0.52), "Spark",
                0.75, 1.00, 0.65, 1.00, 0.82, 0.25, 0)
        end
    end
    setShown(self.frame, true)
    registerActive(self)
end

function DotFXMT:_step(dt)
    if not self.enabled then return false end
    local n = self.total or 0
    if n <= 0 then
        setShown(self.frame, false)
        return stepTinyPool(self.pool, dt)
    end
    if not safeShown(self.row) then
        setShown(self.frame, false)
        return true
    end
    syncFrameLayer(self.frame, self.row, self.levelOffset)
    setShown(self.frame, true)
    self.t = self.t + dt
    self.u = (self.u + dt * 0.38) % 1
    self.v = (self.v + dt * 0.22) % 1
    local base = self.size or 14
    local cnt = self.count
    local full = self.full

    -- Hide excess sheens when max combo points shrink (e.g. 6 -> 5) or a dot hides.
    for idx, sh in pairs(self.sheens) do
        local dot = idx <= n and self.dots[idx] or nil
        if type(dot) ~= "table" or not safeShown(dot) then
            if sh.tex then setShown(sh.tex, false) end
            if sh.fullTex then setShown(sh.fullTex, false) end
        end
    end

    -- Native-fill energy sheen inside every lit orb (works even when count is 100% secret on Forever!).
    for i = 1, n do
        local dot = self.dots[i]
        if type(dot) == "table" and safeShown(dot) then
            local sh = ensureDotSheen(self, i, dot)
            if sh then
                local wave = 0.5 + 0.5 * sin(self.t * 4.8 - i * 0.7)
                setCoords(sh.tex, self.u + i * 0.17, self.u + i * 0.17 + 0.85, self.v, self.v + 0.85)
                setShown(sh.tex, true)
                -- Restrained ADD sheen alphas prevent emerald/amber combo orbs from clipping to flat white.
                setLook(sh.tex, 1.00, 0.72, 0.34, 0.20 + 0.22 * wave)
                if sh.fullTex then
                    local fwave = 0.5 + 0.5 * sin(self.t * 6.2 - i * 0.65)
                    setCoords(sh.fullTex, -self.u + i * 0.21, -self.u + i * 0.21 + 0.9, self.v, self.v + 0.9)
                    setShown(sh.fullTex, true)
                    setLook(sh.fullTex, 0.48, 0.95, 0.38, 0.26 + 0.24 * fwave)
                end
            end
        end
    end

    if cnt == nil then
        -- Secret count: native-fill sheens above animate every lit orb (hide stale pre-combat dot.glow, keep bezel steady).
        for i = 1, n do
            local dot = self.dots[i]
            if type(dot) == "table" then
                if dot.glow and dot.glow:IsShown() then dot.glow:Hide() end
                if dot.overlay then setAlpha(dot.overlay, 1) end
            end
        end
        setShown(self.flashTex, false)
        stepTinyPool(self.pool, dt)
        return true
    end

    local flashIdx, flashPop = nil, 0
    for i = 1, n do
        local dot = self.dots[i]
        if type(dot) == "table" and safeShown(dot) then
            if dot.overlay then setAlpha(dot.overlay, 1) end
            local popAge = self.pops[i]
            local pop = 0
            if popAge then
                popAge = popAge + dt
                if popAge >= 0.30 then
                    self.pops[i] = nil
                else
                    self.pops[i] = popAge
                    local k = 1 - popAge / 0.30
                    pop = k * k
                    flashIdx, flashPop = i, pop
                end
            end
            if dot.glow then
                local op = self.alphaScale or 1
                if full then
                    local wave = 0.5 + 0.5 * sin(self.t * 5.6 - i * 0.65)
                    if not dot.glow:IsShown() then dot.glow:Show() end
                    local gs = base * (2.05 + 0.50 * wave + 0.65 * pop)
                    setSize(dot.glow, gs, gs)
                    setLook(dot.glow, 0.55, 1.00, 0.48, (0.58 + 0.42 * wave) * op)
                elseif i == cnt and cnt > 0 then
                    local wave = 0.5 + 0.5 * sin(self.t * 4.2)
                    if not dot.glow:IsShown() then dot.glow:Show() end
                    local gs = base * (1.95 + 0.38 * wave + 0.70 * pop)
                    setSize(dot.glow, gs, gs)
                    setLook(dot.glow, 1.00, 0.85, 0.42, (0.60 + 0.40 * wave) * op)
                elseif i < cnt then
                    if not dot.glow:IsShown() then dot.glow:Show() end
                    local gs = base * (1.60 + 0.45 * pop)
                    setSize(dot.glow, gs, gs)
                    setLook(dot.glow, 1.00, 0.65, 0.28, (0.30 + 0.35 * pop) * op)
                else
                    if dot.glow:IsShown() then dot.glow:Hide() end
                end
            end
        end
    end

    if flashIdx and flashPop > 0.02 and type(self.dots[flashIdx]) == "table" then
        self.flashTex:ClearAllPoints()
        self.flashTex:SetPoint("CENTER", self.dots[flashIdx], "CENTER", 0, 0)
        local fsz = base * (1.15 + 1.25 * (1 - flashPop))
        setSize(self.flashTex, fsz, fsz)
        setShown(self.flashTex, true)
        setLook(self.flashTex, full and 0.65 or 1.00, 1.00, full and 0.55 or 0.72, flashPop * 0.95)
    else
        setShown(self.flashTex, false)
    end

    -- At full combo points (5/5), emit crisp celebratory emerald-gold sparks along the row.
    if full and n >= 1 then
        self.sparkAcc = self.sparkAcc + dt * 5.2
        while self.sparkAcc >= 1 do
            self.sparkAcc = self.sparkAcc - 1
            local pick = self.dots[random(1, n)]
            if type(pick) == "table" and safeShown(pick) then
                spawnTiny(self.pool, pick, randRange(-base * 0.3, base * 0.3), randRange(-base * 0.1, base * 0.2),
                    randRange(-8, 8), randRange(12, 22), 6, randRange(3.5, 6), randRange(0.42, 0.75),
                    "Spark", 0.72, 1.00, 0.52, 0.22, 0.92, 0.24, 0)
            end
        end
    end

    stepTinyPool(self.pool, dt)
    return true
end

function BarFX.AttachDotFX(row, dots, opts)
    opts = opts or {}
    local f = createOverlayFrame("Frame", nil, row)
    f:SetAllPoints(row)
    local lvl = plainLevel(row, 10) + (opts.levelOffset or 4)
    if type(f.SetFrameLevel) == "function" then pcall(f.SetFrameLevel, f, min(lvl, 9999)) end
    setShown(f, false)

    local flashTex = f:CreateTexture(nil, "OVERLAY", nil, 7)
    flashTex:SetTexture(FX_DIR .. "Star")
    flashTex:SetBlendMode("ADD")
    disableSnap(flashTex)
    flashTex:Hide()

    return setmetatable({
        row = row,
        dots = dots,
        frame = f,
        levelOffset = opts.levelOffset or 4,
        flashTex = flashTex,
        sheens = {},
        pool = newTinyPool(f, 14),
        pops = {},
        total = 0,
        count = nil,
        full = false,
        size = opts.size or 14,
        t = random() * 10,
        u = 0, v = 0,
        sparkAcc = 0,
        enabled = false,
    }, DotFXMT)
end

---------------------------------------------------------------------------------------------
-- 7. HunterRangeFinder FX (bar wave sheen, active slot aura & band burst, Dead Zone & Melee alerts)
---------------------------------------------------------------------------------------------

local HunterFXMT = {}
HunterFXMT.__index = HunterFXMT

function HunterFXMT:_hideAll()
    setShown(self.halo, false)
    setShown(self.glint, false)
    setShown(self.caustic, false)
    setShown(self.rim, false)
    for i = 1, #self.pool do self.pool[i].life = 0; setShown(self.pool[i].tex, false) end
end

function HunterFXMT:SetEnabled(on)
    local want = on and true or false
    if self.enabled == want then return end
    self.enabled = want
    if want then
        self._visAt = nil
        setShown(self.frame, true)
        registerActive(self)
    else
        self.band = nil
        self._visAt = nil
        self:_hideAll()
        setShown(self.frame, false)
        unregisterActive(self)
    end
end

function HunterFXMT:SetState(bandName, shape, activeCount, totalSlots, scatter, r, g, b)
    if isSecret(bandName) then bandName = nil end
    local changedBand = self.band ~= nil and self.band ~= bandName
    self.band = bandName
    self.shape = (not isSecret(shape) and type(shape) == "string") and shape or "dots"
    self.activeCount = (not isSecret(activeCount) and tonumber(activeCount)) or 0
    self.totalSlots = (not isSecret(totalSlots) and tonumber(totalSlots)) or 6
    self.scatter = scatter == true
    self.r = (not isSecret(r) and type(r) == "number") and r or 1
    self.g = (not isSecret(g) and type(g) == "number") and g or 0.85
    self.b = (not isSecret(b) and type(b) == "number") and b or 0.3
    if self.enabled and bandName and bandName ~= "OOR" then
        if changedBand or not activeIndex[self] then self._visAt = nil end
        setShown(self.frame, true)
        registerActive(self)
    end
    if changedBand and self.enabled and bandName and bandName ~= "OOR" then
        self.flashAge = 0.001
        local target, ox = nil, 0
        if bandName == "DEAD" then target = self.scene.deadIcon
        elseif bandName == "MELEE" then target = self.scene.meleeIcon
        elseif self.shape == "bar" then
            target = self.scene.bar and self.scene.bar.markers and self.scene.bar.markers[1]
            if type(target) == "table" then
                local fw = safeSize(target, 60, 12)
                ox = fw * 0.5
            end
        else target = self.scene.slots and self.scene.slots[self.activeCount] end
        if type(target) == "table" and safeShown(target) then
            for _ = 1, 5 do
                local ang = randRange(0, 6.28)
                local spd = randRange(18, 42)
                spawnTiny(self.pool, target, ox, 0, cos(ang) * spd, sin(ang) * spd + 6, -35,
                    randRange(4, 6.5), randRange(0.32, 0.58), "Spark",
                    min(1, self.r + 0.3), min(1, self.g + 0.3), min(1, self.b + 0.3),
                    self.r, self.g, self.b, 0)
            end
        end
    end
end

function HunterFXMT:_step(dt)
    if not self.enabled then return false end
    if not self.band or self.band == "OOR" then
        self:_hideAll()
        setShown(self.frame, false)
        return stepTinyPool(self.pool, dt)
    end
    local now = type(GetTime) == "function" and GetTime() or 0
    if not self._visAt or (now - self._visAt) >= 0.25 then
        self._visAt = now
        self._sceneVis = safeShown(self.scene)
        if self._sceneVis then
            syncFrameLayer(self.frame, self.scene, self.levelOffset)
        end
    end
    if not self._sceneVis then
        setShown(self.frame, false)
        if not self.preview then
            self._visAt = nil
            return false -- sleep until OnShow / SetState wakes us
        end
        return true
    end
    setShown(self.frame, true)
    self.t = self.t + dt
    self.u = (self.u + dt * 0.36) % 1
    self.v = (self.v + dt * 0.14) % 1
    local flashBoost = 0
    if self.flashAge > 0 then
        self.flashAge = self.flashAge + dt
        if self.flashAge >= 0.32 then self.flashAge = 0
        else flashBoost = 1 - self.flashAge / 0.32 end
    end

    local function cachedSize(obj, fw, fh)
        if self._szObj == obj and self._szAt and (now - self._szAt) < 0.5 then
            return self._szW, self._szH
        end
        local w, h = safeSize(obj, fw, fh)
        self._szObj, self._szAt, self._szW, self._szH = obj, now, w, h
        return w, h
    end

    local band = self.band
    if band == "DEAD" then
        setShown(self.caustic, false)
        setShown(self.rim, false)
        local icon = self.scene.deadIcon
        if type(icon) == "table" and safeShown(icon) then
            local iw, ih = cachedSize(icon, 24, 24)
            local pulse = 0.5 + 0.5 * sin(self.t * 8.5)
            if self._haloAnchor ~= icon then
                self._haloAnchor = icon
                self.halo:ClearAllPoints()
                self.halo:SetPoint("CENTER", icon, "CENTER", 0, 0)
            end
            local hw = floor(iw * (1.45 + 0.38 * pulse) * 2 + 0.5) / 2
            local hh = floor(ih * (1.45 + 0.38 * pulse) * 2 + 0.5) / 2
            setSize(self.halo, hw, hh)
            setShown(self.halo, true)
            setLook(self.halo, 1.00, 0.18, 0.16, 0.38 + 0.45 * pulse)
            setShown(self.glint, false)
            self.emitAcc = self.emitAcc + dt * 4.5
            while self.emitAcc >= 1 do
                self.emitAcc = self.emitAcc - 1
                spawnTiny(self.pool, icon, randRange(-iw * 0.35, iw * 0.35), randRange(-ih * 0.2, ih * 0.2),
                    randRange(-12, 12), randRange(14, 26), 8, randRange(4, 7), randRange(0.42, 0.72),
                    "Spark", 1.00, 0.42, 0.24, 0.90, 0.08, 0.08, 0)
            end
        else
            setShown(self.halo, false)
            setShown(self.glint, false)
        end
    elseif band == "MELEE" then
        setShown(self.caustic, false)
        setShown(self.rim, false)
        local icon = self.scene.meleeIcon
        if type(icon) == "table" and safeShown(icon) then
            local iw, ih = cachedSize(icon, 24, 24)
            local pulse = 0.5 + 0.5 * sin(self.t * 4.6)
            if self._haloAnchor ~= icon then
                self._haloAnchor = icon
                self.halo:ClearAllPoints()
                self.halo:SetPoint("CENTER", icon, "CENTER", 0, 0)
            end
            local hw = floor(iw * (1.40 + 0.26 * pulse) * 2 + 0.5) / 2
            local hh = floor(ih * (1.40 + 0.26 * pulse) * 2 + 0.5) / 2
            setSize(self.halo, hw, hh)
            setShown(self.halo, true)
            setLook(self.halo, 0.30, 1.00, 0.48, 0.28 + 0.30 * pulse)
            local gx, gy = floor(iw * 0.22 * 2 + 0.5) / 2, floor(ih * 0.22 * 2 + 0.5) / 2
            if self._glintAnchor ~= icon or self._glintX ~= gx or self._glintY ~= gy then
                self._glintAnchor, self._glintX, self._glintY = icon, gx, gy
                self.glint:ClearAllPoints()
                self.glint:SetPoint("CENTER", icon, "CENTER", gx, gy)
            end
            local gsz = floor(iw * (0.45 + 0.35 * pulse) * 2 + 0.5) / 2
            setSize(self.glint, gsz, gsz)
            setShown(self.glint, true)
            setLook(self.glint, 0.85, 1.00, 0.88, 0.45 + 0.50 * pulse)
        else
            setShown(self.halo, false)
            setShown(self.glint, false)
        end
    elseif self.shape == "bar" then
        setShown(self.halo, false)
        setShown(self.glint, false)
        local fill = self.scene.bar and self.scene.bar.markers and self.scene.bar.markers[1]
        if type(fill) == "table" and safeShown(fill) then
            local fw, fh = cachedSize(fill, 60, 12)
            if self._causticAnchor ~= fill then
                self._causticAnchor = fill
                self.caustic:ClearAllPoints()
                self.caustic:SetAllPoints(fill)
            end
            setCoords(self.caustic, self.u, self.u + max(0.5, fw / 72), self.v, self.v + max(0.35, fh / 24))
            setShown(self.caustic, true)
            setLook(self.caustic, min(1, self.r + 0.2), min(1, self.g + 0.2), min(1, self.b + 0.2), 0.36 + 0.28 * flashBoost)
            local wob = floor(sin(self.t * 5.8) * 0.9 * 2 + 0.5) / 2
            if self._rimAnchor ~= fill or self._rimWob ~= wob then
                self._rimAnchor, self._rimWob = fill, wob
                self.rim:ClearAllPoints()
                self.rim:SetPoint("TOP", fill, "TOPRIGHT", wob, 1)
                self.rim:SetPoint("BOTTOM", fill, "BOTTOMRIGHT", wob, -1)
            end
            setWidth(self.rim, floor((6 + 3 * flashBoost) * 2 + 0.5) / 2)
            setShown(self.rim, true)
            setLook(self.rim, min(1, self.r + 0.35), min(1, self.g + 0.35), min(1, self.b + 0.35), 0.58 + 0.38 * flashBoost)
        else
            setShown(self.caustic, false)
            setShown(self.rim, false)
        end
    else
        setShown(self.caustic, false)
        setShown(self.rim, false)
        local slot = self.scene.slots and self.scene.slots[self.activeCount]
        if type(slot) == "table" and safeShown(slot) then
            local sw, sh = cachedSize(slot, 14, 14)
            local pulse = 0.5 + 0.5 * sin(self.t * (self.scatter and self.activeCount == 3 and 7.2 or 4.2))
            if self._haloAnchor ~= slot then
                self._haloAnchor = slot
                self.halo:ClearAllPoints()
                self.halo:SetPoint("CENTER", slot, "CENTER", 0, 0)
            end
            local scale = 1.65 + 0.35 * pulse + 0.55 * flashBoost
            setSize(self.halo, floor(sw * scale * 2 + 0.5) / 2, floor(sh * scale * 2 + 0.5) / 2)
            setShown(self.halo, true)
            setLook(self.halo, self.r, self.g, self.b, 0.32 + 0.36 * pulse + 0.32 * flashBoost)
            local gx, gy = floor(sw * 0.14 * 2 + 0.5) / 2, floor(sh * 0.16 * 2 + 0.5) / 2
            if self._glintAnchor ~= slot or self._glintX ~= gx or self._glintY ~= gy then
                self._glintAnchor, self._glintX, self._glintY = slot, gx, gy
                self.glint:ClearAllPoints()
                self.glint:SetPoint("CENTER", slot, "CENTER", gx, gy)
            end
            local gsz = floor(max(6, min(sw, sh) * (0.55 + 0.35 * pulse)) * 2 + 0.5) / 2
            setSize(self.glint, gsz, gsz)
            setShown(self.glint, true)
            setLook(self.glint, min(1, self.r + 0.35), min(1, self.g + 0.35), min(1, self.b + 0.35), (0.35 + 0.50 * pulse))
        else
            setShown(self.halo, false)
            setShown(self.glint, false)
        end
    end

    stepTinyPool(self.pool, dt)
    return true
end

function BarFX.AttachHunterFX(scene, opts)
    opts = opts or {}
    local f = createOverlayFrame("Frame", nil, scene)
    f:SetAllPoints(scene)
    local lvl = plainLevel(scene, 10) + (opts.levelOffset or 4)
    if type(f.SetFrameLevel) == "function" then pcall(f.SetFrameLevel, f, min(lvl, 9999)) end
    setShown(f, false)

    local halo = f:CreateTexture(nil, "OVERLAY", nil, 1)
    halo:SetTexture(FX_DIR .. "Glow")
    halo:SetBlendMode("ADD")
    disableSnap(halo)
    halo:Hide()

    local caustic = f:CreateTexture(nil, "OVERLAY", nil, 2)
    caustic:SetTexture(FILL_DIR .. "Fill_fx_caustics", "REPEAT", "REPEAT")
    caustic:SetBlendMode("ADD")
    disableSnap(caustic)
    caustic:Hide()

    local rim = f:CreateTexture(nil, "OVERLAY", nil, 3)
    rim:SetTexture(FX_DIR .. "Rim")
    rim:SetBlendMode("ADD")
    disableSnap(rim)
    rim:Hide()

    local glint = f:CreateTexture(nil, "OVERLAY", nil, 5)
    glint:SetTexture(FX_DIR .. "Star")
    glint:SetBlendMode("ADD")
    disableSnap(glint)
    glint:Hide()

    return setmetatable({
        scene = scene,
        frame = f,
        levelOffset = opts.levelOffset or 4,
        halo = halo,
        caustic = caustic,
        rim = rim,
        glint = glint,
        pool = newTinyPool(f, 12),
        band = nil,
        shape = "dots",
        activeCount = 0,
        totalSlots = 6,
        scatter = false,
        r = 1, g = 0.85, b = 0.3,
        t = random() * 10,
        u = 0, v = 0,
        flashAge = 0,
        emitAcc = 0,
        enabled = false,
    }, HunterFXMT)
end

---------------------------------------------------------------------------------------------
-- 8. Motion helpers: FPS-independent easing and a critically damped spring (pure functions)
--    Spring() adapted from Smooth Experience Bar (MIT, Copyright (c) 2026 Jordan).
---------------------------------------------------------------------------------------------

-- Exponential ease toward target, frame-rate independent. Plain (non-secret) numbers only.
function BarFX.Ease(shown, target, dt, rate)
    if isSecret(shown) or isSecret(target) or type(target) ~= "number" then return shown end
    if type(shown) ~= "number" then return target end
    local d = target - shown
    if abs(d) < max(0.05, abs(target) * 0.002) then return target end
    if not dt or dt <= 0 then return shown end
    if dt > 0.05 then dt = 0.05 end
    return shown + d * (1 - exp(-dt * (rate or 10)))
end

-- New target for a spring state; the spring holds still for `hold` seconds, then chases it.
function BarFX.SpringRetarget(st, target, hold)
    if type(st) ~= "table" or isSecret(target) or type(target) ~= "number" then return end
    st.target = target
    if st.pos == nil then st.pos, st.vel = target, 0 end
    st.holdLeft = (type(hold) == "number" and hold > 0) and hold or 0
end

-- Critically damped spring, exact for any dt (clamped to 0.1 s): speeds up from rest, eases in, never
-- overshoots (a retarget that would carry it past stops on the target). st = { pos, vel [, target, hold,
-- holdLeft, eps] }. With st.hold set, a new target goes through SpringRetarget (hold-then-chase). Returns st.pos.
-- Snaps when |pos - target| < st.eps (default max(0.05, |target| * 0.002); set st.eps for 0..1 fractions).
function BarFX.Spring(st, target, dt, omega)
    if type(st) ~= "table" then return nil end
    if target == nil then target = st.target end
    if isSecret(target) or type(target) ~= "number" then return st.pos end
    if st.pos == nil then
        st.pos, st.vel, st.target, st.holdLeft = target, 0, target, 0
        return target
    end
    if target ~= st.target then
        if st.hold then BarFX.SpringRetarget(st, target, st.hold) else st.target = target end
    end
    if not dt or dt <= 0 then return st.pos end
    if dt > 0.1 then dt = 0.1 end
    local hl = st.holdLeft
    if hl and hl > 0 then
        hl = hl - dt
        if hl > 0 then
            st.holdLeft = hl
            return st.pos
        end
        st.holdLeft = 0
        dt = -hl
        if dt <= 0 then return st.pos end
    end
    local w = omega or 12
    local vel = st.vel or 0
    local e = st.pos - target
    local eps = st.eps or max(0.05, abs(target) * 0.002)
    if abs(e) < eps and abs(vel) < eps * w then
        st.pos, st.vel = target, 0
        return target
    end
    local k = exp(-w * dt)
    local push = (vel + w * e) * dt
    local e2 = (e + push) * k
    if e2 * e < 0 then
        st.pos, st.vel = target, 0
        return target
    end
    st.pos, st.vel = target + e2, (vel - w * push) * k
    return st.pos
end

---------------------------------------------------------------------------------------------
-- 9. One-shot C++ animations (zero Lua per frame while playing): span punch, fade-out, pop-in
---------------------------------------------------------------------------------------------

local function plainSize(obj)
    if isSecret(obj) or type(obj) ~= "table" or type(obj.GetWidth) ~= "function" or type(obj.GetHeight) ~= "function" then
        return nil
    end
    local okW, w = pcall(obj.GetWidth, obj)
    local okH, h = pcall(obj.GetHeight, obj)
    if not okW or not okH or isSecret(w) or isSecret(h) or type(w) ~= "number" or type(h) ~= "number" then return nil end
    if w ~= w or h ~= h or w < 0 or h < 0 or w > 4000 or h > 4000 then return nil end
    return w, h
end

local function plainAlpha(region)
    if type(region.GetAlpha) ~= "function" then return 1 end
    local ok, a = pcall(region.GetAlpha, region)
    if ok and not isSecret(a) and type(a) == "number" and a >= 0 and a <= 1 then return a end
    return 1
end

-- Scale steps use SetScaleFrom/To on current clients, SetScale (relative) on older ones.
local function scaleAnim(group, fx, fy, tx, ty, duration, order, smoothing)
    local a = group:CreateAnimation("Scale")
    if type(a.SetScaleFrom) == "function" then
        a:SetScaleFrom(fx, fy)
        a:SetScaleTo(tx, ty)
    elseif type(a.SetScale) == "function" then
        a:SetScale(tx / fx, ty / fy)
    end
    a:SetDuration(duration)
    a:SetOrder(order or 1)
    if smoothing and type(a.SetSmoothing) == "function" then a:SetSmoothing(smoothing) end
    return a
end

local function alphaAnim(group, from, to, duration, order, smoothing)
    local a = group:CreateAnimation("Alpha")
    a:SetFromAlpha(from)
    a:SetToAlpha(to)
    a:SetDuration(duration)
    a:SetOrder(order or 1)
    if smoothing and type(a.SetSmoothing) == "function" then a:SetSmoothing(smoothing) end
    return a
end

local function plainRGB(r, g, b)
    if isSecret(r) or isSecret(g) or isSecret(b) or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then
        return 1, 1, 1
    end
    return r, g, b
end

local SpanPunchMT = {}
SpanPunchMT.__index = SpanPunchMT

-- Spark on the span's leading edge: right (left when reversed); top (bottom when reversed) for vertical bars.
function SpanPunchMT:SetReverse(reverse)
    reverse = reverse == true
    if self.reverse == reverse then return end
    self.reverse = reverse
    local spark, span, half = self.spark, self.span, self.sparkSize * 0.5
    spark:ClearAllPoints()
    if self.vertical then
        local edge = reverse and "BOTTOM" or "TOP"
        spark:SetPoint("LEFT", span, edge .. "LEFT", -half, 0)
        spark:SetPoint("RIGHT", span, edge .. "RIGHT", half, 0)
        spark:SetHeight(self.sparkSize)
    else
        local edge = reverse and "LEFT" or "RIGHT"
        spark:SetPoint("TOP", span, "TOP" .. edge, 0, half)
        spark:SetPoint("BOTTOM", span, "BOTTOM" .. edge, 0, -half)
        spark:SetWidth(self.sparkSize)
    end
end

function SpanPunchMT:Play(r, g, b)
    if isSecret(self.parent) or type(self.parent) ~= "table" then return end
    if type(self.parent.IsShown) == "function" then
        local ok, sh = pcall(self.parent.IsShown, self.parent)
        if ok and not isSecret(sh) and sh == false then return end
    end
    syncFrameLayer(self.frame, self.layerHost or self.parent, self.levelOffset)
    r, g, b = plainRGB(r, g, b)
    if self._r ~= r or self._g ~= g or self._b ~= b then
        self._r, self._g, self._b = r, g, b
        self.flash:SetVertexColor(r, g, b, 1)
        self.spark:SetVertexColor(r * 0.45 + 0.55, g * 0.45 + 0.55, b * 0.45 + 0.55, 1)
    end
    self.flashAnim:Stop()
    self.sparkAnim:Stop()
    self.flashAnim:Play()
    self.sparkAnim:Play()
end

function SpanPunchMT:SetHost(parent, layerHost)
    if parent and parent ~= self.parent and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
        if pcall(self.frame.SetParent, self.frame, parent) then
            self.parent = parent
            self.frame:ClearAllPoints()
            self.frame:SetAllPoints(parent)
        end
    end
    if layerHost ~= nil then self.layerHost = layerHost end
end

function SpanPunchMT:Stop()
    self.flashAnim:Stop()
    self.sparkAnim:Stop()
end

-- Flash (ADD fill over the span, 0 -> 0.55 -> 0 in 0.35 s) + spark punch on the leading edge.
-- Anchor-only (never reads the span's possibly secret width). opts: levelOffset (6), layerHost, reverse, vertical,
-- sparkSize (14), mask (MaskTexture for the flash), flashTexture, sparkTexture.
function BarFX.CreateSpanPunch(parent, spanTex, opts)
    opts = opts or {}
    local actualParent = safeOverlayParent(parent)
    local f = createOverlayFrame("Frame", nil, actualParent)
    f:SetAllPoints(parent)
    if BIT.OwnOverlays then BIT.OwnOverlays[f] = true end
    local layerHost = opts.layerHost or parent
    local off = opts.levelOffset or 6
    syncFrameLayer(f, layerHost, off)

    local flash = f:CreateTexture(nil, "OVERLAY", nil, 6)
    flash:SetTexture(opts.flashTexture or WHITE)
    flash:SetBlendMode("ADD")
    flash:SetPoint("TOPLEFT", spanTex, "TOPLEFT", 0, 0)
    flash:SetPoint("BOTTOMRIGHT", spanTex, "BOTTOMRIGHT", 0, 0)
    flash:SetAlpha(0)
    if opts.mask and type(flash.AddMaskTexture) == "function" then pcall(flash.AddMaskTexture, flash, opts.mask) end
    local flashAnim = flash:CreateAnimationGroup()
    alphaAnim(flashAnim, 0, 0.55, 0.07, 1)
    alphaAnim(flashAnim, 0.55, 0, 0.28, 2, "OUT")

    local spark = f:CreateTexture(nil, "OVERLAY", nil, 7)
    spark:SetTexture(opts.sparkTexture or (FX_DIR .. "Spark"))
    spark:SetBlendMode("ADD")
    disableSnap(spark)
    spark:SetAlpha(0)
    local sparkAnim = spark:CreateAnimationGroup()
    scaleAnim(sparkAnim, 1, 1, 1.9, 1.3, 0.08, 1)
    alphaAnim(sparkAnim, 0, 1, 0.08, 1)
    scaleAnim(sparkAnim, 1.9, 1.3, 1, 1, 0.45, 2, "OUT")
    alphaAnim(sparkAnim, 1, 0, 0.45, 2, "OUT")

    local obj = setmetatable({
        frame = f, parent = parent, layerHost = layerHost, span = spanTex, levelOffset = off,
        flash = flash, flashAnim = flashAnim, spark = spark, sparkAnim = sparkAnim,
        vertical = opts.vertical == true, sparkSize = opts.sparkSize or 14,
    }, SpanPunchMT)
    obj:SetReverse(opts.reverse == true)
    return obj
end

-- Fade-out: one cached AnimationGroup per region (weak keys). The region's alpha at the start is restored after
-- the fade (Hide happens first, so nothing flashes). Clears BarFX-style `_bfxShown`/`_bfxA` caches on the region.
local fadeGroups = setmetatable({}, { __mode = "k" })
local fadeBase = setmetatable({}, { __mode = "k" })

local function fadeFinished(group)
    local region = group._bfxRegion
    if not region then return end
    local base = fadeBase[region] or 1
    fadeBase[region] = nil
    region:Hide()
    if region._bfxShown ~= nil then region._bfxShown = false end
    region:SetAlpha(base)
    if region._bfxA ~= nil then region._bfxA = base end
end

local function regionShown(region)
    if isSecret(region) or type(region) ~= "table" or type(region.IsShown) ~= "function"
        or type(region.CreateAnimationGroup) ~= "function" then
        return false
    end
    local ok, shown = pcall(region.IsShown, region)
    return ok and not isSecret(shown) and shown == true
end

function BarFX.FadeOut(region, duration)
    if not regionShown(region) then return end
    local g = fadeGroups[region]
    if g and g:IsPlaying() then return end
    local base = plainAlpha(region)
    if base < CFG.ALPHA_CUTOFF then
        region:Hide()
        if region._bfxShown ~= nil then region._bfxShown = false end
        return
    end
    if not g then
        g = region:CreateAnimationGroup()
        g._bfxRegion = region
        g._bfxAlpha = g:CreateAnimation("Alpha")
        g._bfxAlpha:SetToAlpha(0)
        if type(g._bfxAlpha.SetSmoothing) == "function" then g._bfxAlpha:SetSmoothing("IN") end
        if type(g.SetToFinalAlpha) == "function" then g:SetToFinalAlpha(true) end
        if type(g.SetScript) == "function" then g:SetScript("OnFinished", fadeFinished) end
        fadeGroups[region] = g
    end
    fadeBase[region] = base
    g._bfxAlpha:SetFromAlpha(base)
    g._bfxAlpha:SetDuration((not isSecret(duration) and type(duration) == "number" and duration > 0) and duration or 0.25)
    g:Play()
end

function BarFX.CancelFade(region, hideNow)
    if isSecret(region) or type(region) ~= "table" then return end
    local g = fadeGroups[region]
    if g then
        if g:IsPlaying() then g:Stop() end
        local base = fadeBase[region]
        if base then
            fadeBase[region] = nil
            region:SetAlpha(base)
            if region._bfxA ~= nil then region._bfxA = base end
        end
    end
    if hideNow then
        pcall(region.Hide, region)
        if region._bfxShown ~= nil then region._bfxShown = false end
    end
end

function BarFX.IsFading(region)
    local g = not isSecret(region) and type(region) == "table" and fadeGroups[region] or nil
    return g ~= nil and g:IsPlaying() == true
end

-- Pop-in: 2-stage C++ overshoot (0.68 -> 1.18 -> 1.0) + Alpha fade in 2D/Classic, or a crisp
-- integer-pixel +2 px hop (zero fractional scaling mixels) when Pixel Art is active.
local popGroups = setmetatable({}, { __mode = "k" })
local popGroupsPx = setmetatable({}, { __mode = "k" })

function BarFX.PopIn(region, fromScale)
    if isSecret(region) or type(region) ~= "table" or type(region.CreateAnimationGroup) ~= "function" then return end
    BarFX.CancelFade(region)
    local targetAlpha = plainAlpha(region)
    if isPixelArt() then
        local old = popGroups[region]
        if old and old:IsPlaying() then old:Stop() end
        local gp = popGroupsPx[region]
        if not gp then
            gp = region:CreateAnimationGroup()
            local t1 = gp:CreateAnimation("Translation")
            if type(t1.SetOffset) == "function" then pcall(t1.SetOffset, t1, 0, 2) end
            t1:SetDuration(0.06)
            t1:SetOrder(1)
            local t2 = gp:CreateAnimation("Translation")
            if type(t2.SetOffset) == "function" then pcall(t2.SetOffset, t2, 0, -2) end
            t2:SetDuration(0.07)
            t2:SetOrder(2)
            gp._bfxAlpha = alphaAnim(gp, 0.55, 1, 0.06, 1)
            popGroupsPx[region] = gp
        end
        if gp:IsPlaying() then gp:Stop() end
        gp._bfxAlpha:SetToAlpha(targetAlpha)
        gp:Play()
        return
    end
    local oldPx = popGroupsPx[region]
    if oldPx and oldPx:IsPlaying() then oldPx:Stop() end
    local peak = (not isSecret(fromScale) and type(fromScale) == "number" and fromScale > 1.05 and fromScale <= 1.6)
        and min(1.22, 1 + (fromScale - 1) * 0.6) or 1.18
    local g = popGroups[region]
    if not g then
        g = region:CreateAnimationGroup()
        g._bfxS1 = scaleAnim(g, 0.68, 0.68, peak, peak, 0.085, 1, "OUT")
        g._bfxS2 = scaleAnim(g, peak, peak, 1, 1, 0.115, 2, "IN_OUT")
        g._bfxAlpha = alphaAnim(g, 0, 1, 0.085, 1, "OUT")
        g._bfxPeak = peak
        popGroups[region] = g
    elseif g._bfxPeak ~= peak then
        g._bfxPeak = peak
        if type(g._bfxS1.SetScaleFrom) == "function" then
            g._bfxS1:SetScaleFrom(0.68, 0.68)
            g._bfxS1:SetScaleTo(peak, peak)
            g._bfxS2:SetScaleFrom(peak, peak)
            g._bfxS2:SetScaleTo(1, 1)
        elseif type(g._bfxS1.SetScale) == "function" then
            g._bfxS1:SetScale(peak / 0.68, peak / 0.68)
            g._bfxS2:SetScale(1 / peak, 1 / peak)
        end
    end
    if g:IsPlaying() then g:Stop() end
    g._bfxAlpha:SetToAlpha(targetAlpha)
    g:Play()
end

---------------------------------------------------------------------------------------------
-- 10. Glint sweep (Smooth Experience Bar's glass glint): a soft band crossing the span in ~0.9 s,
--     smoothstep position, sin(pi*p) alpha. Secret/unknown width -> 0.4 s shimmer over the whole span.
---------------------------------------------------------------------------------------------

local GlintMT = {}
GlintMT.__index = GlintMT

function GlintMT:_hide()
    self.playing = false
    setShown(self.tex, false)
    setShown(self.clip, false)
end

function GlintMT:SetColor(r, g, b)
    self.r, self.g, self.b = plainRGB(r, g, b)
end

function GlintMT:Play(reverse)
    if not safeShown(self.span) or not safeShown(self.parent) then return end
    local w, h = plainSize(self.span)
    local len = w and (self.vertical and h or w) or nil
    self.reverse = reverse == true
    self.t = 0
    self._x = nil
    local tex = self.tex
    tex:ClearAllPoints()
    if len and len >= 1 then
        self.mode = "sweep"
        local across = self.vertical and w or h
        local band = max(10, min(40, across * 1.4))
        self.band = band
        if self.vertical then setSize(tex, across * 1.8 + 4, band) else setSize(tex, band, across * 1.8 + 4) end
    else
        self.mode = "shimmer"
        tex:SetAllPoints(self.clip)
        tex._bfxW, tex._bfxH = nil, nil
    end
    syncFrameLayer(self.clip, self.parent, self.levelOffset)
    setAlpha(tex, 0)
    setShown(self.clip, true)
    self.playing = true
    self:_step(0)
    registerActive(self)
end

function GlintMT:Stop()
    self:_hide()
    unregisterActive(self)
end

function GlintMT:_step(dt)
    if not self.playing then
        self:_hide()
        return false
    end
    if not safeShown(self.span) or not safeShown(self.parent) then
        self:_hide()
        return false
    end
    self.t = self.t + dt
    local sweep = self.mode == "sweep"
    local p = self.t / (sweep and self.duration or 0.4)
    if p >= 1 then
        self:_hide()
        return false
    end
    local tex = self.tex
    if sweep then
        local w, h = plainSize(self.span)
        local len = w and (self.vertical and h or w) or nil
        if not len or len < 1 then
            self:_hide()
            return false
        end
        local band = self.band or 16
        local x = -band * 0.5 + (len + band) * smoothstep(0, 1, p)
        if self.reverse then x = len - x end
        x = floor(x * 2 + 0.5) / 2
        if self._x ~= x then
            self._x = x
            tex:ClearAllPoints()
            if self.vertical then
                tex:SetPoint("CENTER", self.clip, "BOTTOM", 0, x)
            else
                tex:SetPoint("CENTER", self.clip, "LEFT", x, 0)
            end
        end
        setLook(tex, self.r, self.g, self.b, sin(pi * p) * self.alpha)
    else
        setLook(tex, self.r, self.g, self.b, sin(pi * p) * self.alpha * 0.55)
    end
    setShown(tex, true)
    return true
end

-- opts: levelOffset (5), vertical, alpha (0.85), duration (0.9), texture (FX Glow), mask.
function BarFX.CreateGlint(parent, spanTex, opts)
    opts = opts or {}
    local actualParent = safeOverlayParent(parent)
    local clip = createOverlayFrame("Frame", nil, actualParent)
    clip:SetPoint("TOPLEFT", spanTex, "TOPLEFT", 0, 0)
    clip:SetPoint("BOTTOMRIGHT", spanTex, "BOTTOMRIGHT", 0, 0)
    if type(clip.SetClipsChildren) == "function" then pcall(clip.SetClipsChildren, clip, true) end
    if BIT.OwnOverlays then BIT.OwnOverlays[clip] = true end
    local off = opts.levelOffset or 5
    syncFrameLayer(clip, parent, off)
    setShown(clip, false)
    local tex = clip:CreateTexture(nil, "OVERLAY", nil, 7)
    tex:SetTexture(opts.texture or (FX_DIR .. "Glow"))
    tex:SetBlendMode("ADD")
    disableSnap(tex)
    if opts.mask and type(tex.AddMaskTexture) == "function" then pcall(tex.AddMaskTexture, tex, opts.mask) end
    setShown(tex, false)
    return setmetatable({
        clip = clip, tex = tex, parent = parent, span = spanTex, levelOffset = off,
        vertical = opts.vertical == true, alpha = opts.alpha or 0.85, duration = opts.duration or 0.9,
        r = 1, g = 1, b = 1, t = 0, playing = false, reverse = false,
    }, GlintMT)
end

---------------------------------------------------------------------------------------------
-- 11. Scrolling fill on a live bar: a REPEAT-tiled texture clipped to the span, texcoords scrolled by the
--     shared driver (dirty-checked). Pauses while the span/parent is hidden or faded out.
---------------------------------------------------------------------------------------------

local ScrollMT = {}
ScrollMT.__index = ScrollMT

function ScrollMT:SetEnabled(on)
    local want = on and true or false
    if self.enabled == want then return end
    self.enabled = want
    if want then
        self._checkAt = nil
        registerActive(self)
    else
        self._checkAt = nil
        setShown(self.clip, false)
        unregisterActive(self)
    end
end

function ScrollMT:SetColor(r, g, b, a)
    r, g, b = plainRGB(r, g, b)
    if isSecret(a) or type(a) ~= "number" then a = 1 end
    self.alpha = a
    setLook(self.tex, r, g, b, a)
    if self.tex2 then
        -- Keep counter-scrolling parallax subtle so dual ADD layers never wash out to white.
        setLook(self.tex2, r * 0.82, g * 0.82, b * 0.82, a * 0.34)
    end
    if self.enabled and a >= CFG.ALPHA_CUTOFF then registerActive(self) end
end

function ScrollMT:SetTexture(path)
    if not path or path == self.path then return end
    self.path = path
    self.tex:SetTexture(path, "REPEAT", "REPEAT")
    self.tex._bfxL = nil -- re-apply texcoords next tick
    if self.tex2 then
        self.tex2:SetTexture(path, "REPEAT", "REPEAT")
        self.tex2._bfxL = nil
    end
    self._checkAt = nil
end

function ScrollMT:SetSpeed(u, v)
    if not isSecret(u) and type(u) == "number" then self.speedU = u end
    if not isSecret(v) and type(v) == "number" then self.speedV = v end
end

function ScrollMT:SetEnergy(x)
    if isSecret(x) or type(x) ~= "number" then return end
    self.energy = x < 0 and 0 or (x > 1.5 and 1.5 or x)
end

function ScrollMT:AddEnergy(x)
    if isSecret(x) or type(x) ~= "number" or x <= 0 then return end
    self.energy = min(1.5, (self.energy or 0) + x)
    self.energyDecay = true
    if self.enabled then registerActive(self) end
end

function ScrollMT:SetHost(parent, layerHost, barHost, visibilityHost)
    local changed = false
    if parent and parent ~= self.parent and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
        if pcall(self.clip.SetParent, self.clip, parent) then self.parent = parent; changed = true end
    end
    if layerHost ~= nil and layerHost ~= self.layerHost then self.layerHost = layerHost; changed = true end
    if visibilityHost ~= nil and visibilityHost ~= self.visibilityHost then self.visibilityHost = visibilityHost; changed = true end
    if barHost and barHost ~= self.barHost then
        self.barHost = barHost
        self.tex:ClearAllPoints()
        self.tex:SetAllPoints(barHost)
        self.tex._bfxL = nil
        if self.tex2 then
            self.tex2:ClearAllPoints()
            self.tex2:SetAllPoints(barHost)
            self.tex2._bfxL = nil
        end
        changed = true
    end
    if changed then self._checkAt = nil end
end

function ScrollMT:SetSpan(spanTex, barHost)
    local changed = false
    if spanTex and spanTex ~= self.span then
        self.span = spanTex
        self.clip:ClearAllPoints()
        self.clip:SetAllPoints(spanTex)
        changed = true
    end
    if barHost and barHost ~= self.barHost then
        self.barHost = barHost
        self.tex:ClearAllPoints()
        self.tex:SetAllPoints(barHost)
        self.tex._bfxL = nil
        if self.tex2 then
            self.tex2:ClearAllPoints()
            self.tex2:SetAllPoints(barHost)
            self.tex2._bfxL = nil
        end
        changed = true
    end
    if changed then self._checkAt = nil end
end

function ScrollMT:Wake()
    self._checkAt = nil
    if self.enabled then registerActive(self) end
end

function ScrollMT:SetMask(maskBar)
    if maskBar == self._maskedBar then return end
    self._maskedBar = maskBar
    if BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.Apply) == "function" then
        pcall(BIT.UI.BarMask.Apply, self.tex, maskBar, maskBar ~= nil)
        if self.tex2 then pcall(BIT.UI.BarMask.Apply, self.tex2, maskBar, maskBar ~= nil) end
    end
end

function ScrollMT:_step(dt)
    if not self.enabled then
        setShown(self.clip, false)
        return false
    end
    if (self.alpha or 1) < CFG.ALPHA_CUTOFF then
        setShown(self.clip, false)
        return false -- SetColor with a visible alpha wakes it
    end
    local now = type(GetTime) == "function" and GetTime() or 0
    local checkInterval = (self._visOk and self._spanZero) and 0.08 or 0.5
    if not self._checkAt or (now - self._checkAt) >= checkInterval then
        self._checkAt = now
        local vis = safeShown(self.parent) and safeShown(self.span)
            and (not self.visibilityHost or safeShown(self.visibilityHost))
        self._visOk = vis
        self._spanZero = false
        if vis then
            syncFrameLayer(self.clip, self.layerHost or self.parent, self.levelOffset)
            -- Skip UV updates on plain zero-sized bars (secret sizes keep scrolling).
            if self.vertical then
                if type(self.span.GetHeight) == "function" then
                    local okH, sh = pcall(self.span.GetHeight, self.span)
                    if okH and not isSecret(sh) and type(sh) == "number" and sh <= 0.5 then
                        self._spanZero = true
                    end
                end
            elseif type(self.span.GetWidth) == "function" then
                local okW, sw = pcall(self.span.GetWidth, self.span)
                if okW and not isSecret(sw) and type(sw) == "number" and sw <= 0.5 then
                    self._spanZero = true
                end
            end
            -- Read non-secret full barHost dimensions first so secret spanTex widths in combat never squish or swim!
            local w, h = plainSize(self.barHost)
            if not w then w, h = plainSize(self.span) end
            self._cachedW, self._cachedH = w, h
            self._pixelArt = isPixelArt()
        end
    end
    if not self._visOk or self._spanZero then
        setShown(self.clip, false)
        return true
    end
    if self.energyDecay and self.energy > 0 then
        self.energy = max(0, self.energy - 0.8 * dt)
    end
    local su, sv = 2.5, 0.35
    local w, h = self._cachedW, self._cachedH
    if w then
        su = max(1 / 64, floor(w / self.tile * 64 + 0.5) / 64)
        sv = max(1 / 64, floor(h / self.tileH * 64 + 0.5) / 64)
    end
    local mult = 1 + 2 * self.energy
    self.u = (self.u + self.speedU * mult * dt) % 1
    self.v = (self.v + self.speedV * mult * dt) % 1
    setCoords(self.tex, self.u, self.u + su, self.v, self.v + sv)
    if self.tex2 then
        -- Two-layer counter-drifting UV parallax (1.37x irrational scale ratio breaks wallpaper repetition).
        if self._pixelArt then
            setShown(self.tex2, false)
        else
            self.u2 = (self.u2 - self.speedU * 0.61 * mult * dt) % 1
            self.v2 = (self.v2 - self.speedV * 0.35 * mult * dt) % 1
            setCoords(self.tex2, self.u2, self.u2 + su * 1.37, self.v2, self.v2 + sv * 1.37)
            setShown(self.tex2, true)
        end
    end
    setShown(self.clip, true)
    return true
end

-- opts: barHost (full StatusBar/Frame so tile scale never stretches or goes secret!), layerHost, visibilityHost,
-- tile (64 px), tileH (= tile), speedU (0.12), speedV (0), levelOffset (1), blend ("BLEND"|"ADD"),
-- parallax (bool: second counter-drifting 1.37x UV layer for primary bars),
-- mask (MaskTexture), maskBar (StatusBar for BIT.UI.BarMask), layer ("ARTWORK"), subLevel (2).
function BarFX.AttachScroll(parent, spanTex, path, opts)
    opts = opts or {}
    local actualParent = safeOverlayParent(parent)
    local clip = createOverlayFrame("Frame", nil, actualParent)
    clip:SetAllPoints(spanTex)
    if type(clip.SetClipsChildren) == "function" then pcall(clip.SetClipsChildren, clip, true) end
    if BIT.OwnOverlays then BIT.OwnOverlays[clip] = true end
    local layerHost = opts.layerHost or parent
    local barHost = opts.barHost
    local off = opts.levelOffset or 1
    syncFrameLayer(clip, layerHost, off)
    setShown(clip, false)
    local layer = opts.layer or "ARTWORK"
    local subLevel = opts.subLevel or 2
    local tex = clip:CreateTexture(nil, layer, nil, subLevel)
    tex:SetAllPoints(barHost or clip)
    tex:SetTexture(path, "REPEAT", "REPEAT")
    tex:SetBlendMode(opts.blend == "ADD" and "ADD" or "BLEND")
    disableSnap(tex)
    if opts.mask and type(tex.AddMaskTexture) == "function" then pcall(tex.AddMaskTexture, tex, opts.mask) end
    local tex2
    if opts.parallax == true then
        tex2 = clip:CreateTexture(nil, layer, nil, min(7, subLevel + 1))
        tex2:SetAllPoints(barHost or clip)
        tex2:SetTexture(path, "REPEAT", "REPEAT")
        tex2:SetBlendMode("ADD")
        disableSnap(tex2)
        if opts.mask and type(tex2.AddMaskTexture) == "function" then pcall(tex2.AddMaskTexture, tex2, opts.mask) end
    end
    local tile = (type(opts.tile) == "number" and opts.tile > 0) and opts.tile or 64
    local obj = setmetatable({
        clip = clip, tex = tex, tex2 = tex2, parent = parent, layerHost = layerHost, barHost = barHost,
        visibilityHost = opts.visibilityHost, span = spanTex, path = path, levelOffset = off,
        vertical = opts.vertical == true,
        tile = tile, tileH = (type(opts.tileH) == "number" and opts.tileH > 0) and opts.tileH or tile,
        speedU = opts.speedU or 0.12, speedV = opts.speedV or 0,
        energy = 0, energyDecay = false, u = random(), v = 0, u2 = random(), v2 = random(), alpha = 1, enabled = false,
    }, ScrollMT)
    if opts.maskBar then obj:SetMask(opts.maskBar) end
    return obj
end

---------------------------------------------------------------------------------------------
-- 12. Optional 1D spring-chain wavy liquid front (Target & Focus only, off by default).
--     Spring-coupled horizontal slices + double-sine idle wobble + velocity-lit tips adapted
--     from Smooth Animated Bars (Liquid.lua, MIT License, Copyright (c) 2026 Jordan).
--     Anchor-only & combat-secret safe: never hides the underlying fill and never runs on plates.
---------------------------------------------------------------------------------------------

local WAVE_MAX_ROWS = 10
local WAVE_MIN_ROWS = 6
local WAVE_STEP = 1 / 120
local WAVE_BASE_PAD = 3.5
local WAVE_OUT_PAD = 8

local WaveFrontMT = {}
WaveFrontMT.__index = WaveFrontMT

function WaveFrontMT:_layout()
    local span = self.span
    if not span then return end
    local _, h = plainSize(self.heightHost)
    if not h or h < 2 then _, h = plainSize(self.barHost) end
    if not h or h < 2 then h = 18 end
    local n = max(WAVE_MIN_ROWS, min(WAVE_MAX_ROWS, floor(h / 1.7 + 0.5)))
    local rev = self.reverse == true
    if self._laySpan == span and self._layH == h and self._layN == n and self._layRev == rev then return end
    self._laySpan, self._layH, self._layN, self._layRev = span, h, n, rev
    self.n = n

    -- Trailing edge is clamped to spanTex's trailing edge so a tiny sliver (< WAVE_BASE_PAD) never leaks backward.
    local clip = self.clip
    clip:ClearAllPoints()
    if rev then
        clip:SetPoint("TOPLEFT", span, "TOPLEFT", -WAVE_OUT_PAD, 0)
        clip:SetPoint("BOTTOMRIGHT", span, "BOTTOMRIGHT", 0, 0)
    else
        clip:SetPoint("TOPLEFT", span, "TOPLEFT", 0, 0)
        clip:SetPoint("BOTTOMRIGHT", span, "BOTTOMRIGHT", WAVE_OUT_PAD, 0)
    end

    local sliceH = h / n
    self.sliceH = sliceH
    for i = 1, WAVE_MAX_ROWS do
        local row, tip = self.rows[i], self.tips[i]
        row:ClearAllPoints()
        tip:ClearAllPoints()
        if i <= n then
            local yTop = (i - 1) * sliceH
            local sh = (i < n) and (sliceH + 0.35) or (h - yTop)
            row._sh = sh
            if rev then
                row:SetPoint("TOPRIGHT", span, "TOPLEFT", WAVE_BASE_PAD, -yTop)
                tip:SetPoint("CENTER", row, "LEFT", 0.5, 0)
            else
                row:SetPoint("TOPLEFT", span, "TOPRIGHT", -WAVE_BASE_PAD, -yTop)
                tip:SetPoint("CENTER", row, "RIGHT", -0.5, 0)
            end
            row._bfxW, row._bfxH = nil, nil
            setSize(row, WAVE_BASE_PAD, sh)
            setSize(tip, 5, sh + 0.8)
        else
            setShown(row, false)
            setShown(tip, false)
        end
    end
end

function WaveFrontMT:SetReverse(reverse)
    reverse = reverse == true
    if self.reverse == reverse then return end
    self.reverse = reverse
    self._layRev = nil
    if self.enabled then self:_layout() end
end

function WaveFrontMT:SetHost(parent, layerHost, barHost, heightHost)
    if parent and parent ~= self.parent and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
        if pcall(self.clip.SetParent, self.clip, parent) then self.parent = parent end
    end
    if layerHost ~= nil then self.layerHost = layerHost end
    if barHost ~= nil then self.barHost = barHost end
    if heightHost ~= nil then self.heightHost = heightHost end
end

function WaveFrontMT:SetSpan(spanTex)
    if spanTex and spanTex ~= self.span then
        self.span = spanTex
        self._laySpan = nil
        if self.enabled then self:_layout() end
    end
end

function WaveFrontMT:SetMask(maskBar)
    if maskBar == self._maskedBar then return end
    self._maskedBar = maskBar
    if BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.Apply) == "function" then
        local on = maskBar ~= nil
        for i = 1, WAVE_MAX_ROWS do
            pcall(BIT.UI.BarMask.Apply, self.rows[i], maskBar, on)
            pcall(BIT.UI.BarMask.Apply, self.tips[i], maskBar, on)
        end
    end
end

function WaveFrontMT:SetColor(r, g, b, a)
    r, g, b = plainRGB(r, g, b)
    if isSecret(a) or type(a) ~= "number" then a = 0.9 end
    self.r, self.g, self.b, self.alpha = r, g, b, a
    local tr, tg, tb = r * 0.42 + 0.58, g * 0.42 + 0.58, b * 0.42 + 0.58
    for i = 1, WAVE_MAX_ROWS do
        setLook(self.rows[i], r, g, b, a)
        local tip = self.tips[i]
        if tip._bfxR ~= tr or tip._bfxG ~= tg or tip._bfxB ~= tb then
            tip._bfxR, tip._bfxG, tip._bfxB = tr, tg, tb
            tip:SetVertexColor(tr, tg, tb, 1)
        end
    end
    if self.enabled and a >= CFG.ALPHA_CUTOFF then registerActive(self) end
end

function WaveFrontMT:Ripple(intensity)
    if isSecret(intensity) or type(intensity) ~= "number" then intensity = 0.5 end
    if intensity < 0.05 then intensity = 0.05 elseif intensity > 1.5 then intensity = 1.5 end
    local n = self.n or 8
    local centre = random(1, n)
    local kick = 28 + 105 * intensity
    local sign = (random(0, 1) == 0) and 1 or -0.75
    for i = 1, n do
        local d = (i - centre) / n
        self.vel[i] = (self.vel[i] or 0) + sign * kick * exp(-d * d * 8)
    end
    if self.enabled then registerActive(self) end
end

function WaveFrontMT:Splash(intensity)
    if isSecret(intensity) or type(intensity) ~= "number" then intensity = 0.7 end
    self.energy = min(1.5, (self.energy or 0) + 0.5 * intensity)
    self:Ripple(intensity)
end

function WaveFrontMT:SetEnabled(on)
    local want = on and true or false
    if self.enabled == want then return end
    self.enabled = want
    if want then
        self:_layout()
        registerActive(self)
    else
        for i = 1, WAVE_MAX_ROWS do
            self.pos[i], self.vel[i] = 0, 0
            setShown(self.rows[i], false)
            setShown(self.tips[i], false)
        end
        self.energy, self.acc = 0, 0
        setShown(self.clip, false)
        unregisterActive(self)
    end
end

function WaveFrontMT:_step(dt)
    if not self.enabled or (self.alpha or 0) < CFG.ALPHA_CUTOFF then
        setShown(self.clip, false)
        return false
    end
    if not safeShown(self.parent) or not safeShown(self.span) then
        setShown(self.clip, false)
        return true
    end
    self:_layout()
    syncFrameLayer(self.clip, self.layerHost or self.parent, self.levelOffset)

    self.t = self.t + dt
    local energy = self.energy
    if energy > 0 then
        energy = max(0, energy - 0.8 * dt)
        self.energy = energy
    end

    -- 1D coupled spring chain at fixed 1/120 s steps (single pass, zero allocations).
    local n, pos, vel = self.n, self.pos, self.vel
    local k, d, c, limit = 90, 3.6, 880, 5.2
    local acc = min(self.acc + dt, WAVE_STEP * 12)
    while acc >= WAVE_STEP do
        acc = acc - WAVE_STEP
        local q = pos[1]
        local qa = q
        for i = 1, n do
            local qb = i < n and pos[i + 1] or q
            local v = vel[i] + (-k * q - d * vel[i] + c * (qa + qb - 2 * q)) * WAVE_STEP
            local p = pos[i] + v * WAVE_STEP
            if p > limit then p, v = limit, 0 elseif p < -limit then p, v = -limit, 0 end
            pos[i], vel[i] = p, v
            qa, q = q, qb
        end
    end
    self.acc = acc

    local t = self.t
    local wobble = 0.85 * (0.55 + 0.85 * min(1, energy))
    local baseTipA = (0.24 + 0.45 * min(1, energy)) * min(1, self.alpha + 0.15)
    for i = 1, n do
        local row, tip = self.rows[i], self.tips[i]
        local off = pos[i] + wobble * (sin(t * 2.3 + i * 0.6) + 0.5 * sin(t * 3.7 - i * 1.1))
        local rw = WAVE_BASE_PAD + off
        if rw < 0.5 then rw = 0.5 end
        rw = floor(rw * 4 + 0.5) / 4
        setSize(row, rw, row._sh or self.sliceH)
        setShown(row, true)
        local v = abs(vel[i])
        local ta = min(1, baseTipA + v * 0.01)
        setAlpha(tip, ta)
        setShown(tip, true)
    end
    setShown(self.clip, true)
    return true
end

-- opts: barHost, heightHost, layerHost, levelOffset (2), reverse, maskBar.
function BarFX.AttachWaveFront(parent, spanTex, opts)
    opts = opts or {}
    local actualParent = safeOverlayParent(parent)
    local clip = createOverlayFrame("Frame", nil, actualParent)
    if type(clip.SetClipsChildren) == "function" then pcall(clip.SetClipsChildren, clip, true) end
    if BIT.OwnOverlays then BIT.OwnOverlays[clip] = true end
    local layerHost = opts.layerHost or parent
    local off = opts.levelOffset or 2
    syncFrameLayer(clip, layerHost, off)
    setShown(clip, false)

    local rows, tips, pos, vel = {}, {}, {}, {}
    for i = 1, WAVE_MAX_ROWS do
        pos[i], vel[i] = 0, 0
        local row = clip:CreateTexture(nil, "ARTWORK", nil, 4)
        row:SetTexture(WHITE)
        disableSnap(row)
        setShown(row, false)
        rows[i] = row

        local tip = clip:CreateTexture(nil, "OVERLAY", nil, 6)
        tip:SetTexture(FX_DIR .. "Rim")
        tip:SetBlendMode("ADD")
        disableSnap(tip)
        setShown(tip, false)
        tips[i] = tip
    end

    local obj = setmetatable({
        clip = clip, parent = parent, layerHost = layerHost,
        barHost = opts.barHost, heightHost = opts.heightHost, span = spanTex,
        levelOffset = off, reverse = opts.reverse == true,
        rows = rows, tips = tips, pos = pos, vel = vel,
        n = 8, sliceH = 2, t = random() * 6.28, acc = 0, energy = 0,
        r = 1, g = 0.25, b = 0.25, alpha = 0.9, enabled = false,
    }, WaveFrontMT)
    if opts.maskBar then obj:SetMask(opts.maskBar) end
    return obj
end
