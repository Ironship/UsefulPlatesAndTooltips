-- UsefulPlatesAndTooltips: liquid fills for the modules' markers (BIT.LiquidFX).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
-- The way a liquid hangs on a bar whose length is secret (anchored to the fill's moving edge, cut by a clipping frame,
-- never measured) follows Smooth Animated Bars (Marker.lua), MIT License, Copyright (c) 2026 Jordan; the full notice
-- is in Core/LICENSE-SmoothAnimatedBars.txt.
--
-- One switch for the whole profile (db.liquid). While it is on, the modules hand their markers over here instead of
-- stacking a moving texture, a wave, particles and flashes on a flat fill.
--
--   BIT.LiquidFX.On()                 liquids are wanted (switched on, and motion is not reduced)
--   BIT.LiquidFX.SetOn(bool)
--   BIT.LiquidFX.Strength(), .SetStrength(0..100)   how strongly they swing and splash
--   BIT.LiquidFX.PlateLimit(), .SetPlateLimit(0..24)  how many may be on nameplates at once
--   BIT.LiquidFX.Sync(holder, key, o) shows or updates the liquid `key` of `holder`; false when there is none to spare
--        o.parent   frame it is made on             o.span      texture it fills (its width may be secret)
--        o.size     frame with the marker's size    o.front     "RIGHT" or "LEFT": the end that moves
--        o.layer    frame it is layered over        o.level     how many levels over it (default 1)
--        o.theme    from LiquidFX.Theme             o.alpha     0..1
--        o.maskBar  health bar whose shape cuts it  o.spill     px its particles may fly past the bar
--        o.mute     flat texture it stands in for   o.low       true: gives way when many are shown (nameplates)
--        o.preview  true: drawn although the switch is off
--        o.school   its school mask, for Splash   o.tuck     true: follows another liquid, which laps over it
--   BIT.LiquidFX.Drop(holder[, key])  takes one, or all, of a holder's liquids away
--   BIT.LiquidFX.Keep(holder, n)      takes away the numbered ones above n
--   BIT.LiquidFX.Splash(holder, strength[, crit[, school]])   school: only the liquids of that school
--   BIT.LiquidFX.Theme(school, rgb, spill[, look])

local _, BIT = ...
local Kit = BIT and BIT.LiquidKit
if not (Kit and Kit.Liquid and Kit.Themes) then return end

local Liquid, Themes = Kit.Liquid, Kit.Themes
local LiquidFX = {}
BIT.LiquidFX = LiquidFX

local ROOM = 16            -- px past the front for the waves
local GLOW = 14            -- px past those for the front's glow to fade out in
local TUCK = 10            -- px a liquid reaches back under the one before it, or the bar shows where that one's front ebbs
local MAX_UNITS = 24       -- liquids at once, everywhere
local DEFAULT_LOW = 16     -- of them on nameplates, unless the user picks another number
local IDLE_STEP = 1 / 30   -- a calm liquid only wobbles: half the updates
local FRAME_RATE = 60      -- a moving one never needs more
local LOST_AFTER = 5       -- seconds out of sight before a liquid nobody took away is taken back
local MAX_ERRORS = 3

local active = {} -- array of liquids in use

local isSecret = BIT.IsSecret or function(v)
    return type(issecretvalue) == "function" and issecretvalue(v) or false
end
local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame

Liquid.SetFrameRate(FRAME_RATE)

-- Everything a liquid can do is part of the look: no eight more checkboxes for it.
-- intensity (how far the front swings) is set per liquid, see swing().
local OPTIONS = {
    waves = true, swirl = true, bubbles = true, sparkles = true, ambient = true, lightning = true,
    intensity = 1, speed = 1,
}

-- At 100% the front swings as far as in Smooth Animated Bars, which is made for bars twice as high as ours.
local DEFAULT_STRENGTH = 35
local FULL_HEIGHT = 14 -- px; on a lower bar (nameplates) the waves shrink along

---------------------------------------------------------------------------------------------
-- The switch
---------------------------------------------------------------------------------------------

local broken = false

function LiquidFX.Wanted()
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    return type(db) == "table" and db.liquid == true
end

-- Liquids can be drawn at all: a preset card shows them before the switch is on.
function LiquidFX.Can()
    return not broken and not (BIT.GlobalReducedMotion and BIT.GlobalReducedMotion())
end

function LiquidFX.On()
    return LiquidFX.Can() and LiquidFX.Wanted()
end

-- How strongly the liquids swing and splash, 0..100.
function LiquidFX.Strength()
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    local value = type(db) == "table" and tonumber(db.liquidStrength) or DEFAULT_STRENGTH
    return math.max(0, math.min(100, value))
end

local function swing(height)
    return LiquidFX.Strength() / 100 * math.min(1, height / FULL_HEIGHT)
end

function LiquidFX.SetOn(on)
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    if type(db) ~= "table" then return end
    db.liquid = on == true
    if BIT.Presets and type(BIT.Presets.RefreshModules) == "function" then BIT.Presets.RefreshModules() end
end

function LiquidFX.PlateLimit()
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    local value = type(db) == "table" and tonumber(db.liquidPlates) or DEFAULT_LOW
    return math.max(0, math.min(MAX_UNITS, value))
end

-- A marker that loses its liquid shows its flat fill again.
function LiquidFX.SetPlateLimit(value)
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    if type(db) ~= "table" then return end
    db.liquidPlates = math.max(0, math.min(MAX_UNITS, tonumber(value) or DEFAULT_LOW))
    LiquidFX.DropLow(db.liquidPlates)
end

function LiquidFX.SetStrength(value)
    local db = type(BIT.DB) == "function" and BIT.DB() or nil
    if type(db) ~= "table" then return end
    db.liquidStrength = math.max(0, math.min(100, tonumber(value) or DEFAULT_STRENGTH))
    for i = 1, #active do active[i].options.intensity = swing(active[i].h) end
end

---------------------------------------------------------------------------------------------
-- Looks
---------------------------------------------------------------------------------------------

-- By school mask. Forever's combined schools take the liquid of their stronger half and keep their own colour.
local SCHOOL_LOOK = {
    [1] = "blood", [2] = "holy", [4] = "fire", [8] = "plague", [16] = "frost", [20] = "frost", [32] = "shadow",
    [36] = "fire", [48] = "shadow", [64] = "arcane", [68] = "fire", [80] = "frost", [84] = "arcane", [127] = "arcane",
}
local PURE = { [1] = true, [2] = true, [4] = true, [8] = true, [16] = true, [32] = true, [64] = true }

local themeCache = {}

-- school: mask. rgb: a colour of its own, or nil for the school's. spill: particles may leave the bar.
-- look: a theme's key instead of the school's (healing, shields).
function LiquidFX.Theme(school, rgb, spill, look)
    if isSecret(school) or type(school) ~= "number" then school = 0 end
    local key = look or SCHOOL_LOOK[school] or "arcane"
    local r, g, b
    if type(rgb) == "table" then
        r, g, b = rgb[1], rgb[2], rgb[3]
        if isSecret(r) or isSecret(g) or isSecret(b) or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then
            r = nil
        end
    end
    local id = key .. (spill and "+" or "-")
    if r then id = string.format("%s%02x%02x%02x", id, math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)) end
    local theme = themeCache[id]
    if not theme then
        theme = Themes.Marker(key, r and { r, g, b } or nil, spill == true)
        themeCache[id] = theme
    end
    return theme
end

-- The school's own liquid where the marker is in the school's colour; a combined school has no liquid of its own.
function LiquidFX.SchoolTheme(school, schoolColor, spill)
    if not isSecret(school) and PURE[school] then return LiquidFX.Theme(school, nil, spill) end
    return LiquidFX.Theme(school, schoolColor, spill)
end

---------------------------------------------------------------------------------------------
-- One liquid on a marker
---------------------------------------------------------------------------------------------

local free = {}
local lowCount = 0
local errors = 0
local driver

local function plainSize(frame)
    if type(frame) ~= "table" then return nil end
    local ok, w, h = pcall(frame.GetSize, frame)
    if not ok or isSecret(w) or isSecret(h) or type(w) ~= "number" or type(h) ~= "number" then return nil end
    return w, h
end

local function plainLevel(frame)
    local ok, level = pcall(frame.GetFrameLevel, frame)
    if not ok or isSecret(level) or type(level) ~= "number" then return nil end
    return level
end

local function newUnit(parent, theme, w, h)
    local u = {}
    u.clip = createOverlayFrame("Frame", nil, parent)
    u.clip:SetClipsChildren(true)
    u.mover = createOverlayFrame("Frame", nil, u.clip)
    u.mover:SetSize(w, h)
    u.w, u.h, u.theme, u.parent = w, h, theme, parent
    u.options = {}
    for k, v in pairs(OPTIONS) do u.options[k] = v end
    u.options.intensity = swing(h)
    u.liquid = Liquid.New(u.mover, w + ROOM, h, theme, u.options)
    u.motes = {}
    for _, mote in ipairs(u.liquid.motes) do u.motes[mote.tex] = true end
    if BIT.OwnOverlays then
        BIT.OwnOverlays[u.clip] = true
        BIT.OwnOverlays[u.mover] = true
    end
    return u
end

-- A texture has one alpha, which its colour sets too: the strength its module gave it is put back, not 1.
local function mute(u)
    local ok, alpha = pcall(u.mute.GetAlpha, u.mute)
    if ok and not isSecret(alpha) and type(alpha) == "number" and alpha > 0 then u.muteAlpha = alpha end
    u.mute:SetAlpha(0)
end

local function unmute(u)
    if u.mute then u.mute:SetAlpha(u.muteAlpha or 1) end
    u.mute, u.muteAlpha = nil, nil
end

local function release(u)
    for i = #active, 1, -1 do
        if active[i] == u then table.remove(active, i) break end
    end
    if u.low then lowCount = lowCount - 1 end
    u.low = nil
    local of = u.holder and u.holder.liquids
    if of and of[u.key] == u then of[u.key] = nil end
    u.holder, u.key = nil, nil
    unmute(u)
    u.clip:Hide()
    u.liquid:Settle()
    u.liquid.jet, u.liquid.gush = nil, nil
    free[#free + 1] = u
end

local function acquire(o, w, h)
    if o.low and lowCount >= LiquidFX.PlateLimit() then return nil end
    if #active >= MAX_UNITS then
        if o.low then return nil end
        for i = 1, #active do
            if active[i].low then release(active[i]) break end
        end
        if #active >= MAX_UNITS then return nil end
    end
    local rows = Liquid.RowsFor(h)
    -- One with as many slices as this height takes; any other is stretched to fit only when no more may be made.
    for i = #free, 1, -1 do
        if free[i].liquid.n == rows then return table.remove(free, i) end
    end
    if #free + #active >= 2 * MAX_UNITS then return table.remove(free) end
    return newUnit(o.parent, o.theme, w, h)
end

local function place(u, o)
    local front = o.front == "LEFT" and "LEFT" or "RIGHT"
    local spill, tuck = o.spill or 0, o.tuck and TUCK or 0
    if u.span == o.span and u.front == front and u.spill == spill and u.tuck == tuck then return end
    u.span, u.front, u.spill, u.tuck = o.span, front, spill, tuck
    local ahead = ROOM + math.max(GLOW, spill)
    u.clip:ClearAllPoints()
    u.mover:ClearAllPoints()
    if front == "RIGHT" then
        u.clip:SetPoint("TOPLEFT", o.span, "TOPLEFT", -tuck, spill)
        u.clip:SetPoint("BOTTOMRIGHT", o.span, "BOTTOMRIGHT", ahead, -spill)
    else
        u.clip:SetPoint("TOPLEFT", o.span, "TOPLEFT", -ahead, spill)
        u.clip:SetPoint("BOTTOMRIGHT", o.span, "BOTTOMRIGHT", tuck, -spill)
    end
    -- As wide as the whole bar and hung on the moving end: how much of it shows is the clip's business, not Lua's.
    u.mover:SetPoint("TOP" .. front, o.span, "TOP" .. front)
    u.mover:SetPoint("BOTTOM" .. front, o.span, "BOTTOM" .. front)
    u.liquid:SetMirror(front == "LEFT")
end

local function applyMask(u, maskBar)
    local barMask = BIT.UI and BIT.UI.BarMask
    if u.maskBar == maskBar or not barMask then return end
    u.maskBar = maskBar
    for _, t in ipairs(u.liquid.textures) do
        -- Particles fly free of the bar's shape.
        if not u.motes[t] then barMask.Apply(t, maskBar, maskBar ~= nil) end
    end
end

local function applyLayer(u, o)
    local host = o.layer or o.parent
    local ok, strata = pcall(host.GetFrameStrata, host)
    if ok and not isSecret(strata) and type(strata) == "string" and strata ~= u.strata then
        u.strata = strata
        u.clip:SetFrameStrata(strata)
        u.mover:SetFrameStrata(strata)
    end
    local level = plainLevel(host)
    level = level and math.min(level + (o.level or 1), 9999)
    if level and level ~= u.levelNow then
        u.levelNow = level
        u.clip:SetFrameLevel(level)
        u.mover:SetFrameLevel(level)
    end
end

local function drive(_, elapsed)
    if #active == 0 then driver:Hide() return end
    Liquid.Tick(elapsed)
    local dt = elapsed < 0.1 and elapsed or 0.1
    for i = #active, 1, -1 do
        local u = active[i]
        local visible = u and u.clip:IsVisible()
        if u and not isSecret(visible) and not visible then
            u.lost = (u.lost or 0) + elapsed
            if u.lost > LOST_AFTER then release(u) end
        elseif u then
            local liquid = u.liquid
            if u.lost then
                u.lost = nil
                liquid:Settle()
                liquid:Snap(u.w)
            end
            local step
            if liquid:IsQuiet() then
                u.idle = (u.idle or 0) + dt
                if liquid:SlotDue(u.idle, IDLE_STEP) then step, u.idle = u.idle, 0 end
            else
                u.idle = 0
                step = liquid:Due(dt)
            end
            if step and step > 0 then
                local ok, err = pcall(liquid.Update, liquid, step, u.w)
                if not ok then
                    release(u)
                    errors = errors + 1
                    if errors >= MAX_ERRORS and not broken then
                        broken = true -- the flat fills take over on the next draw
                        for k = #active, 1, -1 do release(active[k]) end
                        if BIT.Say then BIT.Say("Liquid bars switched off until the next reload: " .. tostring(err)) end
                        return
                    end
                end
            end
        end
    end
end

driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", drive)
if BIT.Perf then BIT.Perf.Watch(driver, "OnUpdate", "Liquid") end

function LiquidFX.Sync(holder, key, o)
    if not (holder and o.parent and o.span and o.theme) or not (o.preview and LiquidFX.Can() or LiquidFX.On()) then
        LiquidFX.Drop(holder, key)
        return false
    end
    local of = holder.liquids
    if not of then of = {}; holder.liquids = of end
    local u = of[key]
    local w, h = plainSize(o.size)
    if not w or w < 4 then w = u and u.w or 150 end
    if not h or h < 2 then h = u and u.h or 14 end
    if not u then
        u = acquire(o, w, h)
        if not u then return false end
        u.holder, u.key, u.lost, u.idle = holder, key, nil, 0
        u.low = o.low and true or nil
        if u.low then lowCount = lowCount + 1 end
        active[#active + 1] = u
        of[key] = u
        u.fresh = true
    end
    if u.parent ~= o.parent then
        if not pcall(u.clip.SetParent, u.clip, o.parent) then
            release(u)
            return false
        end
        -- A new parent brings its own strata and level along.
        u.parent, u.strata, u.levelNow = o.parent, nil, nil
    end
    if math.abs(w - u.w) > 0.5 or math.abs(h - u.h) > 0.25 then
        u.w, u.h = w, h
        u.mover:SetWidth(w)
        u.liquid:SetSize(w + ROOM, h)
        u.fresh = true
    end
    if u.theme ~= o.theme then
        u.theme = o.theme
        u.liquid:SetTheme(o.theme)
        u.liquid.jet, u.liquid.gush = nil, nil
    end
    u.school = o.school
    u.options.intensity = swing(h)
    place(u, o)
    applyMask(u, o.maskBar)
    applyLayer(u, o)
    local alpha = o.alpha or 1
    if u.alpha ~= alpha then
        u.alpha = alpha
        u.clip:SetAlpha(alpha)
    end
    if u.mute ~= o.mute then
        unmute(u)
        u.mute = o.mute
    end
    if u.mute then mute(u) end
    if u.fresh then
        u.fresh = nil
        u.liquid:Snap(u.w)
        u.clip:Show()
        -- Drawn at once: a marker that has just appeared would be empty until the next frame.
        pcall(u.liquid.Update, u.liquid, 0.016, u.w)
        driver:Show()
    end
    return true
end

function LiquidFX.Drop(holder, key)
    local of = holder and holder.liquids
    if not of then return end
    if key ~= nil then
        if of[key] then release(of[key]) end
        return
    end
    local u = next(of) and select(2, next(of))
    while u do
        release(u)
        u = select(2, next(of))
    end
end

-- Takes the ones on nameplates away while there are more than `limit`.
function LiquidFX.DropLow(limit)
    for i = #active, 1, -1 do
        if lowCount <= limit then return end
        if active[i].low then release(active[i]) end
    end
end

function LiquidFX.Keep(holder, n)
    local of = holder and holder.liquids
    if not of then return end
    for key, u in pairs(of) do
        if type(key) == "number" and key > n then release(u) end -- clears of[key], which pairs allows
    end
end

-- A hit, a tick, a fresh DoT: the front rocks and throws sparks. crit: a bleed gushes.
function LiquidFX.Splash(holder, strength, crit, school)
    local of = holder and holder.liquids
    if not of then return end
    strength = strength * (0.2 + 0.8 * LiquidFX.Strength() / 100)
    for _, u in pairs(of) do
        if school == nil or u.school == school then
            if crit and u.theme.jets then u.liquid.gush = true end
            u.liquid:Splash(strength, u.w - 8, u.w)
        end
    end
end

function LiquidFX.Has(holder)
    return holder ~= nil and holder.liquids ~= nil and next(holder.liquids) ~= nil
end

-- For /upt perf and the headless checks.
function LiquidFX.Count() return #active, lowCount, #free end
