-- UsefulPlatesAndTooltips: looks for the liquid engine (BIT.LiquidKit.Themes).
-- Ported from Smooth Animated Bars 1.20.0 (Themes.lua, and the DoT looks of Marker.lua), MIT License,
-- Copyright (c) 2026 Jordan; the full notice is in Core/LICENSE-SmoothAnimatedBars.txt.
--
-- A theme only needs the fields it changes; anything missing falls back to the default theme. Colours are { r, g, b }.
-- Besides colours a theme can set (see Engine.lua for the defaults):
--   physics   = { amplitude, stiffness, damping, coupling, slosh, ambient, crest }  how the liquid moves
--   swirl     = { texture, flow = { u, v }, alpha, pulse, pulseRate, rise }  the veins inside
--   clouds    = { texture, dark, light, scale }                           slow clouds behind the veins
--   core      = { alpha, pulseRate }                                      glow through the middle (glow colour)
--   shade     = { dark, color, hot, hotColor }                            dark from the top, hot light from the bottom
--   flicker   = { amount, rate }                                          the whole liquid brightening and dimming
--   crackle   = { rate, energyRate, alpha, glow, sheet, strokes, length, color }  lightning in the clouds
--   swirlC    = third vein colour for the clouds; defaults to swirlA turned a little round the colour wheel
--   bubbles   = { texture, blend, rate, energyRate, rise, size, alpha, drift, splash }
--   burst     = { texture, blend, mode = "throw" | "attract", buoyancy, drag, spin, twinkle, wander, orient }
--   ambient   = { { area, rate, energyRate, texture, blend, size, life, vx, vy, buoyancy, drag,
--                   spin, twinkle, wander, orient, grow, alpha, from, to, reach }, ... }  continuous particles
--   Resolve(self, unit, preview) -> theme   pick colours once the unit is known (class, faction); nil for none
--   Colors(self, t, frac)  -> fillA, fillB, accent   animate colours every frame
--   Animate(self, liquid, t, dt)   stir the liquid every frame (liquid:Warm, :Ripple); state goes on liquid

local _, BIT = ...
local ns = BIT and BIT.LiquidKit
if not ns then return end

local Themes = { list = {}, default = "luxthos" }
ns.Themes = Themes

function Themes.Register(key, theme)
    theme.key = key
    if key ~= Themes.default then
        setmetatable(theme, { __index = Themes.list[Themes.default] })
    end
    Themes.list[key] = theme
end

function Themes.Get(key)
    return Themes.list[key] or Themes.list[Themes.default]
end

local WHITE = { 1, 1, 1 }

local function Mix(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function Scale(c, k)
    return { c[1] * k, c[2] * k, c[3] * k }
end

-- A full colour set built from one base colour, for the game's bar colours, class and similar themes.
-- deep: for a nameplate's colour, which the game fills at full saturation (an enemy's measured (144, 0, 0) in game).
-- The white the unit frames' themes take toward the front and in the swirl greyed it out there, to (145, 45, 42), so
-- a deep theme takes no white at all, and keeps its clouds, lightning and particles to its own hue.
local function FromColor(c, template, deep)
    local t
    if deep then
        t = {
            -- Nearly flat along the bar, as the game's fill is (its shading runs top to bottom only).
            fillA = Scale(c, 0.9), fillB = c,
            -- The front line is added light: in the colour itself it saturated into a solid bright block ahead of
            -- whatever lies behind the health (a DoT liquid), so it is half as strong.
            tip = Scale(c, 0.5), glow = c, swirlA = c, swirlB = c, bubble = c, splashFrom = c, splashTo = c,
            -- The light clouds and dark pockets otherwise drift to hues round the wheel (orange and magenta from a
            -- red), which in game still greyed it to (119, 37, 36) with the white gone.
            swirlC = c, deepColor = c,
            -- Lightning's arc and bloom are otherwise drawn most of the way to white, and the default theme's own
            -- particles (inherited) have colours of their own. With the effects off the plate measured pure red
            -- in game, and with them on still grey, so on a deep theme every light is its colour.
            pureLight = true, ambient = false,
            crackle = { color = c },
        }
    else
        t = {
            fillA = Scale(c, 0.42), fillB = Mix(c, WHITE, 0.15),
            tip = Mix(c, WHITE, 0.75), glow = Mix(c, WHITE, 0.3),
            swirlA = Mix(c, WHITE, 0.55), swirlB = Mix(c, WHITE, 0.35), bubble = Mix(c, WHITE, 0.8),
            splashFrom = Mix(c, WHITE, 0.6), splashTo = c,
        }
    end
    return setmetatable(t, { __index = template })
end
Themes.FromColor = FromColor

-- The look of Smooth Experience Bar's default theme (after the Luxthos Experience Bar WeakAura).
Themes.Register("luxthos", {
    name = "Amethyst",

    fillA      = { 0.337, 0.388, 1.000 },   -- left edge of the fill gradient
    fillB      = { 0.776, 0.380, 1.000 },   -- colour at the liquid front
    tip        = { 1.00, 0.92, 1.00 },      -- bright line along the liquid front
    glow       = { 0.85, 0.70, 1.00 },      -- glow around the front
    swirlA     = { 0.85, 0.72, 1.00 },      -- magic veins, two layers
    swirlB     = { 0.55, 0.85, 1.00 },
    bubble     = { 1.00, 1.00, 1.00 },
    splashFrom = { 0.90, 0.75, 1.00 },      -- motes thrown off by changes fade between these
    splashTo   = { 1.00, 0.55, 0.95 },
})

Themes.Register("arcane", {
    name = "Arcane",
    crackle    = { rate = 0.2 },                               -- restless arcane energy
    fillA      = { 0.55, 0.10, 0.65 },
    fillB      = { 0.30, 0.85, 1.00 },
    tip        = { 0.90, 1.00, 1.00 },
    glow       = { 0.60, 0.90, 1.00 },
    swirlA     = { 1.00, 0.60, 1.00 },
    swirlB     = { 0.50, 1.00, 1.00 },
    bubble     = { 0.90, 0.90, 1.00 },
    splashFrom = { 1.00, 0.70, 1.00 },
    splashTo   = { 0.40, 0.90, 1.00 },
    burst      = { texture = "Star", twinkle = 6 },
})

Themes.Register("holy", {
    name = "Holy",
    fillA      = { 0.80, 0.50, 0.08 },
    fillB      = { 1.00, 0.92, 0.45 },
    tip        = { 1.00, 1.00, 0.90 },
    glow       = { 1.00, 0.90, 0.50 },
    swirlA     = { 1.00, 0.95, 0.70 },
    swirlB     = { 1.00, 0.85, 0.50 },
    bubble     = { 1.00, 1.00, 0.90 },
    splashFrom = { 1.00, 0.95, 0.70 },
    splashTo   = { 1.00, 0.80, 0.30 },
})

Themes.Register("blood", {
    name = "Blood",
    fillA      = { 0.38, 0.02, 0.05 },
    fillB      = { 0.95, 0.15, 0.15 },
    tip        = { 1.00, 0.80, 0.80 },
    glow       = { 1.00, 0.30, 0.30 },
    swirlA     = { 1.00, 0.50, 0.50 },
    swirlB     = { 1.00, 0.30, 0.40 },
    bubble     = { 1.00, 0.85, 0.85 },
    splashFrom = { 1.00, 0.60, 0.60 },
    splashTo   = { 0.90, 0.15, 0.20 },
})

Themes.Register("tidal", {
    name = "Tidal",
    fillA      = { 0.00, 0.22, 0.34 },
    fillB      = { 0.10, 0.80, 0.80 },
    tip        = { 0.95, 1.00, 1.00 },
    glow       = { 0.50, 1.00, 1.00 },
    swirlA     = { 0.70, 1.00, 1.00 },
    swirlB     = { 0.40, 0.90, 1.00 },
    bubble     = { 1.00, 1.00, 1.00 },
    splashFrom = { 0.90, 1.00, 1.00 },
    splashTo   = { 0.30, 0.90, 0.90 },
    physics    = { damping = 2.2, coupling = 1100, slosh = 0.25, ambient = 1.8 }, -- livelier waves
    swirl      = { texture = "Caustics", flow = { 1, 0.2 }, alpha = 1.2 },
    bubbles    = { rate = 1.5, energyRate = 20 },
})

Themes.Register("plague", {
    name = "Plague",
    fillA      = { 0.22, 0.28, 0.04 },
    fillB      = { 0.75, 0.85, 0.15 },
    tip        = { 0.95, 1.00, 0.70 },
    glow       = { 0.80, 1.00, 0.30 },
    swirlA     = { 0.80, 1.00, 0.30 },
    swirlB     = { 0.60, 0.80, 0.20 },
    bubble     = { 0.85, 1.00, 0.45 },
    splashFrom = { 0.90, 1.00, 0.50 },
    splashTo   = { 0.50, 0.70, 0.10 },
    swirl      = { texture = "Nebula", alpha = 1.3 },
    bubbles    = { rate = 1.2 },
    ambient    = {
        -- Toxic fumes rising off the front.
        { area = "vapour", rate = 3, energyRate = 3, texture = "Wisp", blend = "BLEND", size = { 14, 24 },
          life = { 1.8, 2.8 }, vx = { -3, 3 }, vy = { 6, 12 }, buoyancy = 3, drag = 0.6, spin = { -0.4, 0.4 },
          grow = true, alpha = 0.68, from = { 0.80, 0.90, 0.40 }, to = { 0.45, 0.50, 0.15 } },
    },
})

Themes.Register("netherstorm", {
    name = "Netherstorm",
    crackle    = { rate = 0.35, energyRate = 7 },              -- a storm in a bottle
    fillA      = { 0.22, 0.04, 0.42 },
    fillB      = { 0.65, 0.35, 1.00 },
    tip        = { 0.60, 1.00, 0.95 },
    glow       = { 0.40, 1.00, 0.90 },
    swirlA     = { 0.40, 1.00, 0.90 },
    swirlB     = { 0.60, 0.50, 1.00 },
    bubble     = { 0.70, 1.00, 0.95 },
    splashFrom = { 0.60, 1.00, 0.95 },
    splashTo   = { 0.60, 0.40, 1.00 },
    swirl      = { texture = "Tendrils", flow = { 1.5, 0 } }, -- crackling mana arcs
    burst      = { texture = "Star", twinkle = 8 },
})

Themes.Register("fire", {
    name = "Fire",
    fillA      = { 0.32, 0.02, 0.00 },
    fillB      = { 1.00, 0.44, 0.04 },
    tip        = { 1.00, 1.00, 0.85 },
    glow       = { 1.00, 0.60, 0.18 },
    -- Green stays well under red throughout: added light that takes both to 1 reads lemon, nearly green, by the
    -- orange, and anything dark laid over yellow reads olive.
    swirlA     = { 1.00, 0.70, 0.28 },
    swirlB     = { 1.00, 0.40, 0.04 },
    swirlC     = { 1.00, 0.42, 0.05 },
    splashFrom = { 1.00, 0.95, 0.60 },
    splashTo   = { 1.00, 0.25, 0.00 },
    -- Quick, jumpy and always flickering: flame tongues licking upward, a hot base and a smoky top.
    physics    = { stiffness = 150, damping = 2.4, coupling = 1250, slosh = 0.24, ambient = 2.4 },
    swirl      = { texture = "Flames", flow = { 0.05, -1 }, rise = 24, alpha = 2.4 },
    clouds     = { dark = 0.08, light = 0.25 }, -- the shade's dark top does the clouds' darkening
    shade      = { dark = 0.62, color = { 0.10, 0.01, 0.00 }, hot = 0.55, hotColor = { 1.00, 0.62, 0.18 } },
    flicker    = { amount = 0.22, rate = 7 },
    crackle    = { rate = 0, energyRate = 3, sheet = 1, glow = 0.8 }, -- flare-ups, never arcs
    bubbles    = { rate = 0, energyRate = 0, splash = 0 },
    burst      = { texture = "Spark", orient = true, wander = 90, buoyancy = 60, drag = 1.0 },
    ambient    = {
        -- Quick small sparks spat off the top of the fire, cooling from white-gold to deep red.
        { area = "surface", rate = 7, energyRate = 35, texture = "Spark", orient = true, wander = 140,
          size = { 7, 11 }, life = { 0.5, 1.1 }, vx = { -14, 14 }, vy = { 30, 65 }, buoyancy = 20, drag = 0.9,
          twinkle = 9, from = { 1.00, 0.95, 0.70 }, to = { 0.85, 0.12, 0.00 } },
        -- A few bigger, slower embers that drift higher and wander more.
        { area = "surface", rate = 1.2, energyRate = 5, texture = "Spark", orient = true, wander = 70,
          size = { 11, 15 }, life = { 1.1, 1.9 }, vx = { -8, 8 }, vy = { 14, 28 }, buoyancy = 6, drag = 0.4,
          twinkle = 4, from = { 1.00, 0.82, 0.45 }, to = { 0.70, 0.07, 0.00 } },
    },
})

Themes.Register("frost", {
    name = "Frost",
    fillA      = { 0.10, 0.32, 0.85 },
    fillB      = { 0.45, 0.90, 1.00 },
    tip        = { 0.90, 1.00, 1.00 },
    glow       = { 0.60, 0.90, 1.00 },
    swirlA     = { 0.80, 0.95, 1.00 },
    swirlB     = { 0.50, 0.80, 1.00 },
    splashFrom = { 0.85, 0.95, 1.00 },
    splashTo   = { 0.40, 0.80, 1.00 },
    -- Thick and slow, nearly frozen.
    physics    = { stiffness = 60, damping = 7, coupling = 500, slosh = 0.1, ambient = 0.3 },
    swirl      = { texture = "Frost", flow = { 0.3, 0 }, alpha = 1.1 },
    bubbles    = { rate = 0, energyRate = 0 },
    burst      = { texture = "Snow", buoyancy = -15, drag = 1.2, spin = { -2, 2 } },
    ambient    = {
        -- Ice crystals forming along the front.
        { area = "front", rate = 3, energyRate = 6, texture = "Crystal", size = { 8, 14 }, life = { 1.5, 3 },
          vx = { -2, 0 }, vy = { -1, 1 }, buoyancy = 0, drag = 3, grow = true, alpha = 0.8,
          from = { 0.90, 1.00, 1.00 }, to = { 0.60, 0.85, 1.00 } },
        -- Snow drifting down onto the bar.
        { area = "above", rate = 1.2, texture = "Snow", size = { 7, 12 }, life = { 2.5, 4 },
          vx = { 3, 10 }, vy = { -14, -8 }, buoyancy = 0, drag = 0.2, spin = { -1.5, 1.5 }, alpha = 0.8,
          from = { 1.00, 1.00, 1.00 }, to = { 0.70, 0.90, 1.00 } },
        -- Cold mist rising off the front.
        { area = "vapour", rate = 2, energyRate = 3, texture = "Wisp", blend = "BLEND", size = { 14, 24 },
          life = { 1.8, 2.8 }, vx = { -3, 3 }, vy = { 6, 12 }, buoyancy = 3, drag = 0.6, spin = { -0.4, 0.4 },
          grow = true, alpha = 0.51, from = { 0.95, 1.00, 1.00 }, to = { 0.70, 0.85, 1.00 } },
    },
})

-- Ours: an absorb shield. A taut, glassy field of light rather than a drink: it hardly moves until a hit lands on it,
-- and then it ripples and crackles.
Themes.Register("shield", {
    name = "Shield",
    fillA      = { 0.16, 0.40, 0.78 },
    fillB      = { 0.50, 0.82, 1.00 },
    tip        = { 0.95, 1.00, 1.00 },
    glow       = { 0.62, 0.90, 1.00 },
    swirlA     = { 0.85, 0.97, 1.00 },
    swirlB     = { 0.55, 0.85, 1.00 },
    splashFrom = { 1.00, 0.98, 0.88 },
    splashTo   = { 0.50, 0.84, 1.00 },
    physics    = { stiffness = 95, damping = 6.5, coupling = 700, slosh = 0.1, ambient = 0.35 },
    swirl      = { texture = "Caustics", flow = { 0.45, 0.12 }, alpha = 1.15 },
    crackle    = { rate = 0, energyRate = 4 },
    bubbles    = { rate = 0, energyRate = 0 },
    burst      = { texture = "Spark", drag = 2 },
    ambient    = {
        -- Glints that come and go in the glass.
        { area = "liquid", rate = 1.1, energyRate = 5, texture = "Star", size = { 5, 9 }, life = { 0.9, 1.6 },
          vx = { -2, 2 }, vy = { -1, 1 }, buoyancy = 0, drag = 1, twinkle = 3, alpha = 0.8,
          from = { 1.00, 1.00, 1.00 }, to = { 0.60, 0.88, 1.00 } },
    },
})

Themes.Register("nature", {
    name = "Nature",
    crackle    = { rate = 0, energyRate = 0 },
    fillA      = { 0.10, 0.30, 0.05 },
    fillB      = { 0.45, 0.80, 0.20 },
    tip        = { 0.90, 1.00, 0.70 },
    glow       = { 0.70, 1.00, 0.40 },
    swirlA     = { 1.00, 1.00, 0.70 },
    swirlB     = { 0.70, 1.00, 0.40 },
    bubble     = { 0.90, 1.00, 0.80 },
    splashFrom = { 0.60, 0.90, 0.30 },
    splashTo   = { 0.90, 0.75, 0.20 },
    swirl      = { texture = "Caustics", alpha = 0.7, flow = { 0.4, 0.2 } }, -- dappled sunlight
    bubbles    = { rate = 0.3 },
    burst      = { texture = "Leaf", blend = "BLEND", buoyancy = -12, drag = 1.5, spin = { -3, 3 } },
    ambient    = {
        -- Leaves drifting down onto the bar.
        { area = "above", rate = 0.5, energyRate = 3, texture = "Leaf", blend = "BLEND", size = { 7, 11 },
          life = { 2.5, 4 }, vx = { 4, 12 }, vy = { -12, -6 }, buoyancy = 0, drag = 0.2, spin = { -2, 2 },
          from = { 0.60, 0.90, 0.30 }, to = { 0.90, 0.75, 0.20 } },
        -- Specks of pollen glinting in the liquid.
        { area = "liquid", rate = 1, texture = "Mote", size = { 6, 10 }, life = { 1, 2 },
          vx = { -3, 3 }, vy = { 2, 6 }, buoyancy = 0, drag = 1, twinkle = 2,
          from = { 1.00, 0.95, 0.60 }, to = { 1.00, 0.85, 0.30 } },
    },
})

-- Ink: nearly black and thick as tar. Smoke trails low off its surface, tar bubbles rise through it and burst, and
-- a violet light far down in it waxes and wanes.
--
-- The smoke is kept low: motes fly free of the bar's mask only as far as the clip frame (Bars.lua SPILL, 16 px
-- above the bar), which would cut a tall plume off flat. So it drifts back over the liquid rather than rising, and
-- fades out before it gets there. The bubbles are inside the mask, so they stay in the bar.
Themes.Register("shadow", {
    name = "Shadow",
    crackle    = { rate = 0.06, energyRate = 4, glow = 0.9, sheet = 0.6, color = { 0.70, 0.30, 1.00 } },
    fillA      = { 0.01, 0.00, 0.03 },
    fillB      = { 0.15, 0.04, 0.30 },
    tip        = { 0.80, 0.45, 1.00 },
    glow       = { 0.50, 0.15, 0.90 },
    swirlA     = { 0.55, 0.25, 0.95 },
    swirlB     = { 0.30, 0.10, 0.70 },
    bubble     = { 0.40, 0.12, 0.75 },
    splashFrom = { 0.22, 0.08, 0.38 },
    splashTo   = { 0.01, 0.00, 0.03 },
    physics    = { amplitude = 12, stiffness = 45, damping = 4.5, coupling = 400, slosh = 0.3, ambient = 0.8 },
    swirl      = { texture = "Tendrils", flow = { -0.3, 0.4 }, alpha = 1.6 },
    clouds     = { dark = 1.0, light = 0.15, scale = 0.4 },
    -- Darkness pressing down from the top, a violet light far down in it...
    shade      = { dark = 0.85, color = { 0.00, 0.00, 0.02 }, hot = 0.32, hotColor = { 0.45, 0.12, 0.80 } },
    -- ...that waxes and wanes slowly and unevenly, like something breathing down there.
    flicker    = { amount = 0.35, rate = 0.6 },
    -- Tar bubbles: few, slow and heavy, a faint violet rim, bursting at the surface.
    bubbles    = { texture = "Bubble", blend = "ADD", rate = 0.5, energyRate = 4, rise = { 4, 8 }, size = { 5, 9 },
                   alpha = 0.55, drift = 0.6 },
    -- A hit throws up a puff of black smoke that spreads out and settles rather than shooting up.
    burst      = { texture = "Smoke", blend = "BLEND", buoyancy = -12, drag = 6, spin = { -0.3, 0.3 }, alpha = 0.6 },
    ambient    = {
        -- Smoke trailing low off the whole surface and drifting back over the liquid, lit violet from below as it
        -- leaves and going black as it drifts off (the frame behind is nearly black, so only lit smoke reads
        -- there). Kept even: puffs much alike, long-lived so they fade softly, and hardly more of them after a hit,
        -- so the smoke is a steady haze rather than puffs popping up...
        { area = "surface", rate = 4, energyRate = 1, texture = "Smoke", blend = "BLEND", size = { 14, 18 },
          life = { 2.2, 3.2 }, vx = { -8, -3 }, vy = { 1.5, 4 }, buoyancy = 0.8, drag = 0.8, spin = { -0.15, 0.15 },
          grow = true, alpha = 0.55, from = { 0.30, 0.12, 0.52 }, to = { 0.04, 0.01, 0.08 } },
        -- ...a little thicker at the front, where it boils off.
        { area = "vapour", rate = 2, energyRate = 1.5, texture = "Smoke", blend = "BLEND", size = { 14, 20 },
          life = { 1.8, 2.6 }, vx = { -10, -4 }, vy = { 2, 5 }, buoyancy = 0.8, drag = 0.9, spin = { -0.2, 0.2 },
          grow = true, alpha = 0.6, from = { 0.40, 0.17, 0.68 }, to = { 0.05, 0.01, 0.10 } },
        -- Violet sparks sinking a little way into it and going out.
        { area = "liquid", rate = 2, energyRate = 6, texture = "Mote", size = { 4, 7 }, life = { 0.8, 1.4 },
          vx = { -2, 2 }, vy = { -5, -2 }, buoyancy = -2, drag = 0.8, twinkle = 2,
          from = { 0.90, 0.55, 1.00 }, to = { 0.30, 0.05, 0.60 } },
    },
    -- Now and then, never on a beat, a slow heavy swell rolls through the tar.
    Animate = function(self, liquid, t)
        if not liquid.nextSwell then liquid.nextSwell = t + 1 end
        if t >= liquid.nextSwell then
            liquid.nextSwell = t + 1.8 + 2.4 * math.random()
            liquid:Ripple(0.8)
        end
    end,
})

--------------------------------------------------------------------------------
-- DoT looks (Marker.lua)
--------------------------------------------------------------------------------

-- What a DoT liquid changes from its theme. Nature's, the poisons and stings, gives off the game's own poison skulls
-- (model frames, see Skulls below) amid glowing green motes, and the theme's own ambient particles (Plague's fumes)
-- stay alongside. Where no model frame can be made, the liquid throws up the addon's drawn skull (Skull.tga) itself:
-- its colours are its own, so the tint is near white, and it has no spin, as Liquid.lua starts a spinning mote at a
-- random angle and a skull stays upright.
local SKULL_FROM, SKULL_TO = { 1.00, 1.00, 1.00 }, { 0.80, 0.95, 0.60 }
local VENOM_FROM, VENOM_TO = { 0.80, 1.00, 0.40 }, { 0.30, 0.75, 0.10 }
-- Plague's own yellow-green is bright beside the health's green, so the DoT liquid takes a darker one.
local VENOM_DARK = {
    fillA = { 0.10, 0.15, 0.02 }, fillB = { 0.48, 0.60, 0.08 }, tip = { 0.78, 0.90, 0.40 }, glow = { 0.55, 0.80, 0.15 },
}
-- A bleed's liquid (Physical, Blood) bleeds like a cut artery, in the same glowing particles as the other themes: its
-- heart beats about once a second, a double pulse, and each pulse rocks the front and drives a jet of red sparks out
-- of the wound at its front, hard as the pulse starts and dying away, the second pulse's smaller. The jets arc up and
-- fall back under their weight. Between beats a few drops trickle off its underside, red motes sink through it, a
-- faint red haze seeps off the wound, and a tick spatters sparks that arc up and fall back. Particles are free of the
-- bar's mask, so they fly as far as the clip frame lets them (SPILL). Emitters marked spill only show outside the
-- bar, so a nameplate (no SPILL) leaves them out, and the jets too. A crit on the target (Dots says "crit") tears the
-- wound open: the liquid gushes at once, a longer, thicker and flatter jet with a spatter, and the heart beats on
-- from there.
-- Added light, so a particle's colour only shows bright: each starts a hot pink-red and cools to crimson, as Fire's
-- sparks start near white.
local BLOOD_HOT, BLOOD_DEEP = { 1.00, 0.62, 0.52 }, { 0.85, 0.06, 0.08 }
local BEAT_EVERY, BEAT_SECOND = 1.05, 0.17 -- seconds between heartbeats, and from the first pulse to the second
local JET = { texture = "Spark", blend = "ADD", orient = true, buoyancy = -260, drag = 0.5 }
local JET_RATE = 70 -- sparks a second at a pulse's strongest
-- The jets: seconds, strength (speed), density (sparks), and the angle up from straight ahead, radians. A gush flies
-- flatter, as a steep one that fast would leave the clip frame (SPILL) and be cut off flat.
local PULSES = {
    { length = 0.26, strength = 1, density = 1, angle = { 0.75, 1.05 } },     -- the heartbeat's first pulse
    { length = 0.16, strength = 0.6, density = 1, angle = { 0.75, 1.05 } },   -- and its second
    gush = { length = 0.4, strength = 1.15, density = 2.2, angle = { 0.5, 0.75 } },
}

local function StartJet(liquid, pulse)
    local p = PULSES[pulse]
    liquid.jet = { age = 0, acc = 1, length = p.length, strength = p.strength, density = p.density,
                   angle = p.angle[1] + (p.angle[2] - p.angle[1]) * math.random() }
end

-- One step of the jet: sparks thrown up and out of the front, fastest and thickest as the pulse starts.
local function Jet(liquid, dt)
    local j = liquid.jet
    j.age = j.age + dt
    local p = j.age / j.length
    if p >= 1 then
        liquid.jet = nil
        return
    end
    local push = j.strength * (1 - p) ^ 0.6
    j.acc = j.acc + dt * JET_RATE * j.density * (0.4 + 0.6 * push)
    local h, edge = liquid.height, liquid.edge
    while j.acc >= 1 do
        j.acc = j.acc - 1
        local speed = (45 + 75 * push) * (0.85 + 0.3 * math.random())
        local angle = j.angle + (math.random() - 0.5) * 0.35
        liquid:EmitMote(edge - 1, h * (0.45 + 0.3 * math.random()), math.cos(angle) * speed, math.sin(angle) * speed,
            0.35 + 0.3 * math.random(), (9 + 6 * math.random()) * (0.6 + 0.4 * push),
            liquid.theme.jetFrom or BLOOD_HOT, liquid.theme.jetTo or BLOOD_DEEP, JET, true)
    end
end

local DOT_LOOKS = {
    blood = {
        splashFrom = BLOOD_HOT, splashTo = BLOOD_DEEP,
        burst = { texture = "Spark", orient = true, buoyancy = -120, drag = 1.0, wander = 30 },
        ambient = {
            -- Drips: sparks that hang a moment under the liquid, then streak down with their tails above them.
            { area = "drip", spill = true, rate = 2, energyRate = 6, reach = 50, texture = "Spark", orient = true,
              size = { 12, 17 }, life = { 0.4, 0.6 }, vx = { -1, 1 }, vy = { -18, -8 }, buoyancy = -200, drag = 0.2,
              from = BLOOD_HOT, to = BLOOD_DEEP },
            -- Glowing motes sinking slowly through the liquid and going out.
            { area = "liquid", rate = 3, energyRate = 6, texture = "Mote", size = { 5, 9 }, life = { 0.8, 1.5 },
              vx = { -2, 2 }, vy = { -5, -2 }, buoyancy = -2, drag = 0.8, twinkle = 2,
              from = { 1.00, 0.78, 0.68 }, to = { 0.90, 0.10, 0.12 } },
            -- A red haze seeping off the wound, kept low (SPILL).
            { area = "vapour", spill = true, rate = 0.8, energyRate = 1.5, texture = "Glow", size = { 10, 16 },
              life = { 1.0, 1.6 }, vx = { -4, 2 }, vy = { 2, 6 }, buoyancy = 1, drag = 0.8, grow = true, alpha = 0.3,
              from = { 1.00, 0.28, 0.22 }, to = { 0.50, 0.02, 0.05 } },
        },
        jets = true,
        Animate = function(self, liquid, t, dt)
            if not liquid.nextBeat then liquid.nextBeat = t + BEAT_EVERY * math.random() end
            local pulse
            if liquid.gush then
                liquid.gush = nil
                liquid.nextBeat = t + BEAT_EVERY * (0.93 + 0.14 * math.random())
                liquid.secondBeat = nil
                liquid:Splash(0.5, liquid.edge - 8, liquid.edge)
                pulse = "gush"
            elseif t >= liquid.nextBeat then
                liquid.nextBeat = t + BEAT_EVERY * (0.93 + 0.14 * math.random())
                liquid.secondBeat = t + BEAT_SECOND
                liquid:Ripple(0.3)
                pulse = 1
            elseif liquid.secondBeat and t >= liquid.secondBeat then
                liquid.secondBeat = nil
                liquid:Ripple(0.15)
                pulse = 2
            end
            if not self.jets then return end
            if pulse then StartJet(liquid, pulse) end
            if liquid.jet then Jet(liquid, dt) end
        end,
    },
    plague = {
        colors = VENOM_DARK,
        splashFrom = VENOM_FROM, splashTo = VENOM_TO,
        burst = { texture = "Glow", blend = "ADD", buoyancy = 18, drag = 1.6 },
        ambient = {
            { area = "liquid", rate = 2, energyRate = 4, texture = "Mote", blend = "ADD", size = { 5, 9 },
              life = { 1, 1.8 }, vx = { -3, 3 }, vy = { 6, 12 }, buoyancy = 4, drag = 0.5, twinkle = 3,
              from = VENOM_FROM, to = VENOM_TO },
        },
    },
}
local SPRITE_LOOKS = {
    plague = {
        colors = VENOM_DARK,
        splashFrom = SKULL_FROM, splashTo = SKULL_TO,
        burst = { texture = "Skull", blend = "BLEND", buoyancy = 12, drag = 2.2 },
        ambient = {
            { area = "liquid", rate = 1.3, energyRate = 3, texture = "Skull", blend = "BLEND", size = { 11, 15 },
              life = { 1.6, 2.4 }, vx = { -4, 4 }, vy = { 5, 10 }, buoyancy = 3, drag = 0.6, alpha = 0.9,
              from = SKULL_FROM, to = SKULL_TO },
        },
    },
}


-- A marker's theme: a built-in one with its DoT look's changes. rgb: in that colour instead of its own, moving as it
-- does. spill: its particles may leave the bar; without it the ones that only show outside are left out, and the jets.
function Themes.Marker(key, rgb, spill)
    local base = Themes.Get(key)
    local look = SPRITE_LOOKS[key] or DOT_LOOKS[key]
    local theme = setmetatable({}, { __index = base })
    for field, value in pairs(look or {}) do
        if field ~= "colors" then theme[field] = value end
    end
    for field, value in pairs(look and look.colors or {}) do theme[field] = value end
    local ambient = {}
    for _, list in ipairs({ base.ambient or {}, look and look.ambient or {} }) do
        for _, emitter in ipairs(list) do
            if spill or not (emitter.spill or emitter.area == "above") then ambient[#ambient + 1] = emitter end
        end
    end
    theme.ambient = ambient
    if not spill then theme.jets = false end
    if not rgb then return theme end

    -- Every hue from the one colour, particles included.
    local own = FromColor(rgb, theme)
    own.swirlC = Mix(rgb, WHITE, 0.2)
    own.deepColor = Scale(rgb, 0.5)
    own.crackle = { color = Mix(rgb, WHITE, 0.4) }
    for k, v in pairs(theme.crackle or {}) do
        if k ~= "color" then own.crackle[k] = v end
    end
    local shade = {}
    for k, v in pairs(theme.shade or {}) do shade[k] = v end
    if shade.color then shade.color = Scale(rgb, 0.1) end
    if shade.hotColor then shade.hotColor = Mix(rgb, WHITE, 0.25) end
    own.shade = shade
    own.ambient = {}
    for i, emitter in ipairs(ambient) do
        local copy = {}
        for k, v in pairs(emitter) do copy[k] = v end
        if copy.texture ~= "Skull" then copy.from, copy.to = Mix(rgb, WHITE, 0.6), rgb end
        own.ambient[i] = copy
    end
    own.jetFrom, own.jetTo = Mix(rgb, WHITE, 0.6), rgb
    return own
end
