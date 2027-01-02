-- UsefulPlatesAndTooltips module CastPrediction: while a damage spell with a cast time is on its
-- way to the target, show the damage it is expected to deal as a marker on matching unit frames
-- and the target's nameplate -- the same idea as DoTInfo's remaining-DoT marker, for spells that
-- are not DoTs (Frostbolt, Fireball, Pyroblast, Shadow Bolt, Lightning Bolt, ...). Channels show
-- the damage remaining over their readable channel time; their ticks never calibrate a whole cast.
--
-- A prediction, not a promise: the cast's damage is a range (the description's own numbers plus
-- the player's spell power), and critical strikes, procs and partial resists cannot be predicted.
-- What stays readable on WoW: Forever (target health, player stats and auras are secret in
-- combat):
--   * our own casts (UNIT_SPELLCAST_START/STOP/SUCCEEDED) and the spell description -> the damage
--     range and the school (through the SpellDamageInfo module's parser and coefficient tables)
--   * UNIT_COMBAT amounts on units -> the hits that actually land, which calibrate the estimate
-- StatusBars accept secret values, so the "this cast would be lethal" comparison is done by the
-- widget, not by Lua (see the kill icon notes in the Display section).

local ADDON_NAME, BIT = ...
local ns = BIT.Module("CastPrediction")

local CFG = {
    UPDATE_INTERVAL = 0.1,
    MAX_PLATES = 40,
    CAST_MAX_SECONDS = 15,
    CAST_STOP_GRACE = 0.5,
    PROJECTILE_GRACE = 1.5,
    LANDED_GRACE = 0.35,
    RECHECK = 5,
    LEARN_TOLERANCE = 0.35,
    LEARN_FLOOR = 0.2,
    LEARN_SHRINK = 2,
    LEARN_SCHEMA = 2,
    LEARNED_LINES_MAX = 40,
    COMBAT_FRAME = 0.05,
    MAX_LOG = 500,
    AVOID_LOOKBACK = 0.25,
    HIDDEN_HIT_WINDOW = 0.25,
    KILL_BAR_LENGTH = 10000,
    DOT_GATE_LENGTH = 9999,
    FALLBACK_PLATE_LEVEL = 200,
    FINISHER_SCAN_EVERY = 5,
    CRIT_MIN_RATIO = 1.3,
    CRIT_MAX_RATIO = 2.3,
    LEARN_MIN_FACTOR = 0.25,
    LEARN_MAX_FACTOR = 4,
}

-- Calibration from UNIT_COMBAT hits: a hit is this spell's when its amount sits within the
-- predicted range with tolerance, or within the crit band of the prediction (crits still count
-- as "landed", they just never teach the estimate).
-- The learned factor of a spell is the running mean of what its hits say (each hit a sample of the true factor),
-- weighted 1/n until LEARN_FLOOR, so a long-lived factor still follows gear and buff changes (a smaller floor
-- steadies it, a larger one follows a change sooner: 0.2 is about nine hits' memory). LEARN_SHRINK is how many
-- samples' worth of "no information" (a factor of 1) a cast's number is pulled toward: one hit of a spell that rolls
-- 14-23 must not swing the estimate by the full roll.

-- School names (SpellDamageInfo's parser) to the bit the combat log/UNIT_COMBAT reports.
local SCHOOL_MASKS = {
    physical = 1, holy = 2, fire = 4, nature = 8, frost = 16, shadow = 32, arcane = 64,
    -- A combined school reports as one of its parts or as the whole; a hit on any of them was this cast's.
    frostfire = 4 + 16, spellfire = 64 + 4, spellfrost = 64 + 16, shadowfrost = 32 + 16, shadowflame = 32 + 4,
    chimeral = 64 + 4 + 16, chaos = 127,
    astral = 64 + 8, radiant = 2 + 4, plague = 8 + 32, cosmic = 64 + 2 + 8 + 32, elemental = 4 + 16 + 8,
}
ns.SCHOOL_MASKS = SCHOOL_MASKS

ns._const = {
    SCHOOL_BITS = { 1, 2, 4, 8, 16, 32, 64 },
    CHANNEL_AOE = { "target area", "nearby enemies", "all enemies", "zielgebiet", "umkreis" },
    UNITS = { "target", "focus", "mouseover", "softenemy" },
    UNITS_MO_LAST = { "target", "focus", "softenemy", "mouseover" },
    COMBO_CLASSES = { ROGUE = true, DRUID = true },
}

local isSecret = BIT.IsSecret or function(v) return type(issecretvalue) == "function" and issecretvalue(v) or false end

-- Only Rogue and Druid use combo-point direct finishers; skip finisher scanning/polling for all other classes.
-- Returns true when class is unknown (unit-test mocks).
function ns._usesComboPoints()
    if BIT.PlayerClass then
        local cls = BIT.PlayerClass()
        if type(cls) == "string" and cls ~= "" then return ns._const.COMBO_CLASSES[cls] == true end
    end
    if type(UnitClass) == "function" then
        local ok, _, cls = pcall(UnitClass, "player")
        if ok and not isSecret(cls) and type(cls) == "string" and cls ~= "" then
            return ns._const.COMBO_CLASSES[cls] == true
        end
    end
    return true
end

-- Is every school of the reported mask one of the expected cast's?
local function schoolMatches(expects, mask)
    local covered = 0
    local bits = ns._const.SCHOOL_BITS
    for i = 1, #bits do
        local bit = bits[i]
        if math.floor(mask / bit) % 2 == 1 and math.floor(expects / bit) % 2 == 1 then covered = covered + bit end
    end
    return covered > 0 and covered == mask
end

-- User options (edited in the module's settings tab, saved in UsefulPlatesAndTooltipsDB).
local DEFAULTS = {
    -- The marker on the target frame's health bar
    showMarker = true,
    showTargetFrame = true,
    showFocusFrame = true,
    targetOverMouseover = false, -- a same-named mob under the mouse doesn't blank a target cast (findRecipient)
    showPartyFrames = true,
    showRaidFrames = true,
    showNameplates = true,
    showManaCost = true,
    fillColor = "school",
    fillOpacity = 70,
    outlineStyle = "none",
    outlineColor = "white",
    outlineOpacity = 100,
    pulseOutline = true,
    showKillIcon = false,
    killIcon = "skull",
    showKillSpellIcon = true,
    killIconSize = 40,
    killIconPosition = "portrait",
    killIconOffsetX = 0,
    killIconOffsetY = 0,
    -- The label
    showLabel = false,
    labelMode = "amount",  -- amount | range | percent | percost
    labelPosition = "center",
    labelSize = 10,
    labelColor = "white",
    -- Nameplates: unified Juicy look + aligned side row (y=0; kill icon auto-hides when DoTInfo kills the mob).
    nameplateMode = "marker", -- off | marker | markerIcon
    plateFillColor = "school",
    plateFillOpacity = 75,
    plateOutlineStyle = "none",
    plateOutlineColor = "white",
    plateOutlineOpacity = 100,
    plateIconSize = 22,
    plateIconPosition = "left", -- aligned with DoTInfo kill icon on the left; level badge sits right on Forever plates
    plateIconOffsetX = 0,
    plateIconOffsetY = 0,
    -- The prediction itself
    estimate = "average", -- average | min | max
    learn = true,         -- calibrate the estimate from hits seen in combat
    useTalents = true,    -- multiply Forever casts by the detected passive talent percents
    useAuras = true,      -- multiply by readable buffs and target debuffs
    castOnly = true,      -- only spells that are actually cast (not instant casts)
    finisherPreview = true, -- show what the finisher on your action bars would deal at the current combo points
    -- Fill textures (the shared catalog, Core/Looks.lua): a cast, a channel, and the finisher preview each have their own
    castTexture = "bevel",
    channelTexture = "dash_v",
    finisherTexture = "fire_v", -- Flame (top to bottom): a texture with its own colours
    finisherColor = "school",
    finisherOpacity = 70,
    particlesFx = false,
    manualPower = false,  -- use manualPowerValue instead of the client's spell power reading
    manualPowerValue = 0,
    debug = false,
}

local COLOR_PRESETS = {
    { id = "purple", label = "Purple", rgb = { 0.7, 0.3, 1 } },
    { id = "gold",   label = "Gold",   rgb = { 1, 0.85, 0.1 } },
    { id = "white",  label = "White",  rgb = { 1, 1, 1 } },
    { id = "red",    label = "Red",    rgb = { 1, 0.2, 0.2 } },
    { id = "orange", label = "Orange", rgb = { 1, 0.55, 0.1 } },
    { id = "green",  label = "Green",  rgb = { 0.3, 1, 0.3 } },
    { id = "cyan",   label = "Cyan",   rgb = { 0.2, 0.9, 1 } },
    { id = "pink",   label = "Pink",   rgb = { 1, 0.45, 0.6 } },
    { id = "black",  label = "Black",  rgb = { 0, 0, 0 } },
}
local COLOR_BY_ID = {}
for _, preset in ipairs(COLOR_PRESETS) do COLOR_BY_ID[preset.id] = preset.rgb end
-- The shared palette (Core/Looks.lua) adds the colours these nine do not have; a saved "#rrggbb" id is read by colorOf.
do
    for _, preset in ipairs(BIT.Looks and BIT.Looks.Palette or {}) do
        if not COLOR_BY_ID[preset.id] then
            COLOR_PRESETS[#COLOR_PRESETS + 1] = preset
            COLOR_BY_ID[preset.id] = preset.rgb
        end
    end
end
local COLOR_LIST = {}
for _, preset in ipairs(COLOR_PRESETS) do COLOR_LIST[#COLOR_LIST + 1] = { id = preset.id, label = preset.label } end

local KILL_ICONS = (BIT.Looks and type(BIT.Looks.KillIcons) == "function") and BIT.Looks.KillIcons() or {
    { id = "skull",  label = "Raid skull",  path = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8" },
    { id = "cross",  label = "Red X",       path = "Interface\\RaidFrame\\ReadyCheck-NotReady" },
    { id = "impact", label = "Impact",      path = "Interface\\SpellShadow\\Spell_Shadow_Shadowfury" },
    kind = "icon",
}

local settings

local function print(msg)
    if BIT.SayModule then
        BIT.SayModule("CastPrediction", msg, "ffbb33")
    elseif DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffbb33CastPrediction|r: " .. tostring(msg))
    end
end

-- Always recorded to SavedVariables (settings.log) for diagnosing accuracy; echoed to chat with
-- /upt castpred debug, like DoTInfo does.
local function trace(msg)
    if not settings then return end
    local log = settings.log
    log[#log + 1] = string.format("%.1f %s", GetTime(), msg)
    if #log > CFG.MAX_LOG + 100 then
        local keep = {}
        for i = #log - CFG.MAX_LOG + 1, #log do keep[#keep + 1] = log[i] end
        settings.log = keep
    end
    if settings.debug then print("|cff888888" .. msg .. "|r") end
end
ns.trace = trace

local function number(v)
    return not isSecret(v) and type(v) == "number" and v or nil
end

local read = BIT.SafeCall or function(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok and not isSecret(value) then return value end
end

-- A plate keeps its key until removal, even if one token's GUID becomes hidden.
local plateKeys, plateSerial = {}, 0
local function plateToken(unit)
    if unit:match("^nameplate%d+$") then return unit end
    local plate = read(C_NamePlate and C_NamePlate.GetNamePlateForUnit, unit)
    if type(plate) == "table" then
        local token = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if not isSecret(token) and type(token) == "string" and token:match("^nameplate%d+$") then return token end
    end
    local visible = BIT.Plate and BIT.Plate.VisibleUnits
    if visible then
        for token in pairs(visible) do
            if read(UnitIsUnit, token, unit) == true then return token end
        end
    else
        for i = 1, 40 do
            local token = "nameplate" .. i
            if read(UnitIsUnit, token, unit) == true then return token end
        end
    end
end

local warnedSecretGuid = false
local unitKey -- memoised below (computeUnitKey calls it for the target)
local function computeUnitKey(unit)
    if isSecret(unit) or type(unit) ~= "string" or read(UnitExists, unit) ~= true then return end
    local guid = read(UnitGUID, unit)
    local token = plateToken(unit)
    if token then
        if not plateKeys[token] then
            local plateGUID = read(UnitGUID, token)
            if type(plateGUID) == "string" then
                plateKeys[token] = plateGUID
            elseif type(guid) == "string" then
                plateKeys[token] = guid
            else
                plateSerial = plateSerial + 1
                plateKeys[token] = "cast-plate:" .. plateSerial
            end
        end
        return plateKeys[token]
    end
    if type(guid) == "string" then return guid end
    if unit ~= "target" and read(UnitIsUnit, unit, "target") == true then return unitKey("target") end
    if unit ~= "target" then return nil end
    if not warnedSecretGuid then
        warnedSecretGuid = true
        trace("Target GUID is secret; the current target's own token is used as the key")
    end
    return "target"
end

-- A refresh asks for the key of the same unit up to four times (the preview, the marker, the plates, the recipient search) and
-- a key costs a scan of the 40 plates when the unit has none: the answer is kept for the frame it was read in, and dropped when
-- any event arrives (a new target, a plate coming or going), so it never outlives a change.
local keyMemo, keyMemoAt = {}, nil
unitKey = function(unit)
    if isSecret(unit) or type(unit) ~= "string" then return end
    local now = GetTime()
    if keyMemoAt ~= now then
        for k in pairs(keyMemo) do keyMemo[k] = nil end
        keyMemoAt = now
    end
    local hit = keyMemo[unit]
    if hit ~= nil then return hit or nil end
    local key = computeUnitKey(unit)
    keyMemo[unit] = key or false
    return key
end
ns.ForgetUnitKeys = function() keyMemoAt = nil end

local function targetIsDead()
    local ok, dead = pcall(UnitIsDead, "target")
    return ok and not isSecret(dead) and dead
end

---------------------------------------------------------------------------------------------
-- Spell data (through the SpellDamageInfo module: its parser, coefficients and spell power)
---------------------------------------------------------------------------------------------

local function sdi()
    local module = BIT.modules and BIT.modules.SpellDamageInfo
    if type(module) ~= "table" or type(module.Parser) ~= "table" or type(module.Estimate) ~= "table" then return nil end
    return module
end

local function isRetail()
    local module = sdi()
    return (module and type(module.IsRetail) == "function" and module.IsRetail()) and true or false
end

-- Retail's and Forever 1.60's spell descriptions already hold spell power and passive talents.
local function descriptionHasStats()
    if type(BIT.DescriptionHasStats) == "function" then return BIT.DescriptionHasStats() end
    if isRetail() then return true end
    local module = sdi()
    return (module and type(module.DescriptionHasStats) == "function" and module.DescriptionHasStats()) and true or false
end
ns.DescriptionHasStats = descriptionHasStats

local function spellName(spellID)
    local fn = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
    if type(fn) ~= "function" then return nil end
    local ok, name = pcall(fn, spellID)
    if ok and not isSecret(name) and type(name) == "string" then return name end
    return nil
end

local function spellTexture(spellID)
    if isSecret(spellID) or type(spellID) ~= "number" then return nil end
    local fn = C_Spell and C_Spell.GetSpellTexture
    if type(fn) == "function" then
        local ok, texture = pcall(fn, spellID)
        if ok and not isSecret(texture) and (type(texture) == "number" or type(texture) == "string") then
            return texture
        end
    end
    if type(GetSpellTexture) == "function" then
        local ok, texture = pcall(GetSpellTexture, spellID)
        if ok and not isSecret(texture) and (type(texture) == "number" or type(texture) == "string") then
            return texture
        end
    end
    return nil
end

local function getDescription(spellID)
    local fn = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
    if type(fn) ~= "function" then return nil end
    local ok, text = pcall(fn, spellID)
    if not ok or isSecret(text) or type(text) ~= "string" or text == "" then return nil end
    return text
end

local loadRequested = {}
local function requestLoad(spellID)
    if loadRequested[spellID] then return end
    loadRequested[spellID] = true
    if C_Spell and type(C_Spell.RequestLoadSpellData) == "function" then
        pcall(C_Spell.RequestLoadSpellData, spellID)
    elseif type(RequestLoadSpellData) == "function" then
        pcall(RequestLoadSpellData, spellID)
    end
end

local function getCastTime(spellID)
    if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        if ok and not isSecret(info) and type(info) == "table" then
            local ms = number(info.castTime)
            if ms and ms >= 0 then return ms / 1000 end
        end
    end
    if type(GetSpellInfo) == "function" then
        local ok, _, _, _, ms = pcall(GetSpellInfo, spellID)
        if ok then
            ms = number(ms)
            if ms and ms >= 0 then return ms / 1000 end
        end
    end
    return nil
end

-- Last readable spell power by school index (2..7). In combat the client may return secret
-- values; then the last value read out of combat stays in use (as SpellDamageInfo does).
local bonusDamage = {}
local bonusReadAt = 0
local function readBonus()
    local now = GetTime()
    if now - bonusReadAt < 1 and next(bonusDamage) then return end
    bonusReadAt = now
    if type(GetSpellBonusDamage) ~= "function" then return end
    for i = 2, 7 do
        local v = number(read(GetSpellBonusDamage, i))
        if v then bonusDamage[i] = v end
    end
end

-- Last readable melee/ranged weapon damage ranges and attack power. In combat WoW: Forever hides
-- character-sheet stats (secret values), so the last non-secret readings stay in use, mirroring
-- SpellDamageInfo/Core.lua while keeping exact min/max bounds for range labels, kill icons and calibration.
-- Stored on ns._weapon to avoid adding top-level locals in Lua 5.1.
ns._weapon = {
    stats = {},
    readAt = 0,
    -- Explicit single-cast ranged pulls whose descriptions hold no numbers (Throw, Shoot Bow/Gun/Crossbow).
    -- Auto Shot (75/413446), Attack (6603/88163) and Shoot wand (5019) stay out so repeating swings never spam.
    plainCasts = { [2764] = true, [2480] = true, [7918] = true, [7919] = true },
}

function ns._weapon.read(force)
    local now = GetTime()
    local stats = ns._weapon.stats
    if not force and now - ns._weapon.readAt < 1 and (stats.meleeMax or stats.rangedMax or stats.ap) then return stats end
    ns._weapon.readAt = now
    if type(UnitDamage) == "function" then
        local ok, lo, hi, olo, ohi = pcall(UnitDamage, "player")
        if ok then
            lo, hi, olo, ohi = number(lo), number(hi), number(olo), number(ohi)
            if lo and hi and hi > 0 then
                stats.meleeMin, stats.meleeMax = math.min(lo, hi), math.max(lo, hi)
            end
            if olo and ohi then
                if ohi > 0 then
                    stats.offhandMin, stats.offhandMax = math.min(olo, ohi), math.max(olo, ohi)
                else
                    stats.offhandMin, stats.offhandMax = nil, nil
                end
            end
        end
    end
    if type(UnitAttackSpeed) == "function" then
        local ok, speed = pcall(UnitAttackSpeed, "player")
        if ok then
            speed = number(speed)
            if speed and speed > 0 then stats.meleeSpeed = speed end
        end
    end
    if type(UnitRangedDamage) == "function" then
        local ok, speed, lo, hi = pcall(UnitRangedDamage, "player")
        if ok then
            speed, lo, hi = number(speed), number(lo), number(hi)
            if speed and lo and hi then
                if speed > 0 and hi > 0 then
                    stats.rangedMin, stats.rangedMax, stats.rangedSpeed = math.min(lo, hi), math.max(lo, hi), speed
                else
                    stats.rangedMin, stats.rangedMax, stats.rangedSpeed = nil, nil, nil
                end
            end
        end
    end
    if type(UnitAttackPower) == "function" then
        local ok, base, pos, neg = pcall(UnitAttackPower, "player")
        if ok then
            base, pos, neg = number(base), number(pos), number(neg)
            if base and pos and neg then stats.ap = base + pos + neg end
        end
    end
    if type(UnitRangedAttackPower) == "function" then
        local ok, base, pos, neg = pcall(UnitRangedAttackPower, "player")
        if ok then
            base, pos, neg = number(base), number(pos), number(neg)
            if base and pos and neg then stats.rangedAP = base + pos + neg end
        end
    end
    return stats
end

-- Direct weapon/AP damage range (min, max, school, sheet) for a SpellDamageInfo weapon reading.
-- Returns nil for buffs, seals, imbues, totems and procs (ap, stat, perhit, extra) or unreadable weapon stats.
function ns._weapon.range(w)
    if type(w) ~= "table" then return nil end
    local kind = w.kind
    local stats = ns._weapon.read()
    local min, max
    local sheet = true
    if kind == "next" or kind == "weapon" then
        local lo, hi
        if w.ranged then
            lo, hi = stats.rangedMin, stats.rangedMax
        elseif w.offhand then
            lo, hi = stats.offhandMin, stats.offhandMax
        else
            lo, hi = stats.meleeMin, stats.meleeMax
        end
        if not lo or not hi or hi <= 0 then return nil end
        local pct = (w.pct or 100) / 100
        local bLo = w.bonus or 0
        local bHi = w.bonusMax or bLo
        min, max = lo * pct + bLo, hi * pct + bHi
    elseif kind == "both" then
        local lo, hi = stats.meleeMin, stats.meleeMax
        if not lo or not hi or hi <= 0 then return nil end
        local pct = (w.pct or 100) / 100
        local bLo = w.bonus or 0
        local bHi = w.bonusMax or bLo
        min, max = lo * pct + bLo, hi * pct + bHi
        if stats.offhandMin and stats.offhandMax and stats.offhandMax > 0 then
            min = min + stats.offhandMin * pct + bLo
            max = max + stats.offhandMax * pct + bHi
        end
    elseif kind == "appct" then
        local ap = w.ranged and (stats.rangedAP or stats.ap) or stats.ap
        if not ap or ap <= 0 then return nil end
        local v = ap * (w.pct or 0) / 100 + (w.bonus or 0)
        min, max = v, v
        sheet = false
    elseif kind == "dps" then
        local lo, hi, speed = stats.meleeMin, stats.meleeMax, stats.meleeSpeed
        if not lo or not hi or hi <= 0 or not speed or speed <= 0 then return nil end
        local times = w.times or 1
        min, max = lo / speed * times, hi / speed * times
    else
        return nil
    end
    if not min or not max or min ~= min or max ~= max or max <= 0 or min > max then return nil end
    return min, max, w.school or "physical", sheet
end

-- The parsed view of a spell: { min, max, school, name, castTime, estimated, coefUsed } or false
-- when the spell has no direct damage in its description (a pure DoT, a heal, a utility spell).
-- Cached; a text that cannot be read now leaves the last reading in use.
local viewCache = {}
local function invalidateView()
    for _, cached in pairs(viewCache) do cached.checked = -math.huge end
    bonusReadAt = -math.huge
    ns._weapon.readAt = -math.huge
end
ns.InvalidateView = invalidateView

ns._viewCacheCount = 0
function ns._storeView(cacheKey, value)
    if viewCache[cacheKey] == nil then
        if ns._viewCacheCount >= 500 then
            for k in pairs(viewCache) do viewCache[k] = nil end
            ns._viewCacheCount = 0
        end
        ns._viewCacheCount = ns._viewCacheCount + 1
    end
    viewCache[cacheKey] = value
end

local function buildView(spellID, channel)
    if isSecret(spellID) or type(spellID) ~= "number" then return false end
    if isRetail() and C_Spell and type(C_Spell.GetOverrideSpell) == "function" then
        local ov = read(C_Spell.GetOverrideSpell, spellID)
        if type(ov) == "number" and ov > 0 then spellID = ov end
    end
    local cacheKey = channel and (spellID .. ":channel") or spellID
    local cached = viewCache[cacheKey]
    if cached and not isSecret(cached.checked) and GetTime() - cached.checked < CFG.RECHECK then
        return cached.view
    end
    local module = sdi()
    if not module then return false end
    if not channel and not isRetail() and ns._weapon.plainCasts[spellID] then
        local wMin, wMax, wSchool, wSheet = ns._weapon.range({ kind = "weapon", pct = 100, bonus = 0, ranged = true })
        if not wMin then return false end
        local view = {
            min = wMin, max = wMax, school = wSchool,
            name = spellName(spellID), castTime = getCastTime(spellID),
            estimated = true, weapon = true, weaponSheet = wSheet,
        }
        ns._storeView(cacheKey, { view = view, text = "", checked = GetTime() })
        trace(string.format("SPELL %s (id %d): %d-%d %s (from weapon)", tostring(view.name), spellID,
            math.floor(view.min + 0.5), math.floor(view.max + 0.5), tostring(view.school)))
        return view
    end
    local core = module._core
    local resolvedID = (core and type(core.resolveOverride) == "function" and core.resolveOverride(spellID)) or spellID
    local shared = core and core.parsedCache and core.parsedCache[resolvedID]
    local text = getDescription(spellID)
    if not text then
        requestLoad(spellID)
        -- SpellDamageInfo caches the same description text for its buttons; a spell first met
        -- in combat (its own text unreadable now) may already be readable there.
        text = (cached and cached.text) or (shared and shared.text)
        if not text then return false end
    end
    -- A selected enemy does not establish who stands inside a ground/area channel.
    if channel then
        local lower = string.lower(text)
        local phrases = ns._const.CHANNEL_AOE
        for i = 1, #phrases do
            if lower:find(phrases[i], 1, true) then
                ns._storeView(cacheKey, { view = false, text = text, checked = GetTime() })
                return false
            end
        end
    end
    local entry
    if shared and shared.text == text then
        entry = shared
    else
        local t0 = BIT.Perf and BIT.Perf.Begin()
        entry = module.Parser.Read(text, module.DescriptionLang and module.DescriptionLang() or nil, isRetail())
        if BIT.Perf then BIT.Perf.End("CastPrediction.parse", t0) end
    end
    if not entry or entry.isSeal or entry.proc or entry.empowered then
        ns._storeView(cacheKey, { view = false, text = text, checked = GetTime() })
        return false
    end
    local view = false
    local cacheable = true
    if entry.show == "weapon" and not channel and entry.weapon then
        local wMin, wMax, wSchool, wSheet = ns._weapon.range(entry.weapon)
        if wMin then
            view = {
                min = wMin, max = wMax, school = wSchool,
                name = spellName(spellID), castTime = getCastTime(spellID),
                estimated = true, weapon = true, weaponSheet = wSheet,
            }
        elseif entry.weapon.kind == "next" or entry.weapon.kind == "weapon"
            or entry.weapon.kind == "both" or entry.weapon.kind == "appct" or entry.weapon.kind == "dps" then
            cacheable = false -- weapon stats may not have loaded yet; retry next time instead of pinning false
        end
    elseif entry.show == "judgement" and not channel then
        local sealID = module.ActiveSeal and module.ActiveSeal() or nil
        local j = sealID and module.SealJudgement and module.SealJudgement(sealID) or nil
        if j and j.direct then
            local bonus
            if not descriptionHasStats() and settings and settings.manualPower then
                local perSchool = tonumber(settings.manualPowerValue)
                bonus = perSchool and perSchool > 0 and perSchool or nil
            elseif not descriptionHasStats() then
                readBonus()
                bonus = module.Estimate.DamageBonus(j.school, bonusDamage)
            end
            local applied = module.Estimate.Apply(j, 0, bonus, nil, nil, module.DownrankShareFor and module.DownrankShareFor(sealID) or 1)
            local direct = applied and applied.direct
            if direct then
                view = {
                    min = direct.min, max = direct.max,
                    school = j.school or applied.school,
                    name = spellName(spellID), castTime = 0,
                    estimated = applied.estimated and true or false,
                }
            end
        end
        cacheable = false -- active seal can change at any time
    else
        local parsed = entry.show == "special" and entry.special or entry.parsed
        -- A spell whose special reading is a percent self-heal (Victory Rush) keeps its direct damage in entry.parsed.
        if parsed and not parsed.direct and not (channel and parsed.dot) and entry.show == "special" and entry.parsed then
            parsed = entry.parsed
        end
        if parsed and (((parsed.hits and not channel and not parsed.hitTotal)) or parsed.perAttack or parsed.perBlock
            or parsed.perStrike or parsed.every or parsed.first) then
            ns._storeView(cacheKey, { view = false, text = text, checked = GetTime() })
            return false
        end
        if parsed and (parsed.direct or (channel and parsed.dot)) then
            local castTime = getCastTime(spellID)
            local coef = module.SpellCoefficientsFor and module.SpellCoefficientsFor(spellID) or nil
            local bonus
            if not descriptionHasStats() and settings and settings.manualPower then
                local perSchool = tonumber(settings.manualPowerValue)
                bonus = perSchool and perSchool > 0 and perSchool or nil
            elseif not descriptionHasStats() then
                readBonus()
                bonus = module.Estimate.DamageBonus(parsed.school, bonusDamage)
            end
            -- On Retail the description's numbers already hold the player's spell power.
            -- A scripted volley has no reliable cast-time coefficient for its triggered bolts.
            if parsed.hits and not coef then bonus = nil end
            local applied = module.Estimate.Apply(parsed, castTime, bonus, nil, coef, module.DownrankShareFor and module.DownrankShareFor(spellID) or 1)
            local direct = applied and applied.direct
            local periodic = channel and applied and applied.dot
            if direct or periodic then
                local total = periodic and periodic.total or 0
                view = {
                    min = (direct and direct.min or 0) + total,
                    max = (direct and direct.max or 0) + total,
                    school = parsed.school or applied.school,
                    name = spellName(spellID) or parsed.name,
                    castTime = castTime,
                    estimated = applied.estimated and true or false,
                    channelHits = channel and parsed.hits or nil,
                    dotDuration = (periodic and periodic.duration) or parsed.duration,
                    penanceStep = parsed.penanceStep and true or nil,
                }
            end
        end
    end
    if cacheable then
        ns._storeView(cacheKey, { view = view, text = text, checked = GetTime() })
    end
    if view then
        trace(string.format("SPELL %s (id %d): %d-%d %s%s", tostring(view.name), spellID, math.floor(view.min + 0.5),
            math.floor(view.max + 0.5), tostring(view.school),
            view.weapon and " (from weapon)" or (view.estimated and " (with spell power)" or "")))
    end
    return view
end

ns.BuildView = buildView

---------------------------------------------------------------------------------------------
-- Calibration: hits seen in combat adjust the estimate
---------------------------------------------------------------------------------------------

local function learnedEntry(spellID)
    local entry = settings.learned[spellID]
    if type(entry) ~= "table" then return nil end
    return entry
end

-- How many hits the factor of a spell rests on, nil when none (a spell only refused has an entry and no hits).
local function learnedSamples(spellID)
    local entry = learnedEntry(spellID)
    local samples = entry and tonumber(entry.samples)
    return samples and samples > 0 and samples or nil
end

local function clampFactor(factor)
    if factor < CFG.LEARN_MIN_FACTOR then return CFG.LEARN_MIN_FACTOR end
    if factor > CFG.LEARN_MAX_FACTOR then return CFG.LEARN_MAX_FACTOR end
    return factor
end

-- Whether this spell's hits teach its factor. Forever: every school. Retail: direct physical hits only. A Retail
-- description holds the player's own numbers (spell power, talents), not the armor of the target, which takes a share
-- off a direct physical hit and is not readable for an enemy: a hunter's Steady Shot read 86 and hit for 60, 61 and 60,
-- the next one read 101 and hit for 69, then 115 for 80 and 81 (a saved Retail log): 0.70 each time. Magic is not
-- reduced by armor, so there the description stays as it is.
local function learnsFrom(spellID)
    if not settings or not settings.learn then return false end
    if not isRetail() then return true end
    local cached = viewCache[spellID]
    local view = cached and cached.view
    return type(view) == "table" and view.school == "physical"
end

-- The factor one spell is scaled by: its own hits (a running mean, weighted as that many samples) pulled toward 1
-- by LEARN_SHRINK samples' worth.
local function factorFor(spellID)
    if not settings or not settings.learn then return 1 end
    local entry = learnedEntry(spellID)
    local own, samples = entry and tonumber(entry.factor), entry and tonumber(entry.samples) or 0
    if not own or samples <= 0 then return 1 end
    return clampFactor((own * samples + CFG.LEARN_SHRINK) / (samples + CFG.LEARN_SHRINK))
end

-- The prediction the marker shows: { min, max, value } scaled by what earlier hits taught, by
-- the passive talent percents the client reports (Forever only; Retail descriptions hold them),
-- and by readable buffs and target debuffs (Arcane Power, Improved Scorch,
-- ...; an aura the client will not show, or a Forever combat with hidden auras, adds nothing).
local function predictionFor(view, spellID)
    if not view then return nil end
    local factor = (not isRetail() or view.school == "physical") and factorFor(spellID) or 1
    local min, max = view.min * factor, view.max * factor
    local talentPercent = 0
    if ns.Talents and type(ns.Talents.MultiplierFor) == "function" then
        local okTalents, mult, percent = pcall(ns.Talents.MultiplierFor, view.name, view.school, nil, spellID, view.weaponSheet, false)
        if okTalents and type(mult) == "number" and mult > 0 then
            min, max = min * mult, max * mult
            talentPercent = type(percent) == "number" and percent or 0
        end
    end
    local auraPercent = 0
    if ns.Auras and type(ns.Auras.MultiplierFor) == "function" then
        local okAuras, amult, apercent = pcall(ns.Auras.MultiplierFor, view.name, view.school, nil, spellID, false)
        if okAuras and type(amult) == "number" and amult > 0 then
            min, max = min * amult, max * amult
            auraPercent = type(apercent) == "number" and apercent or 0
        end
    end
    local value
    if settings.estimate == "min" then
        value = min
    elseif settings.estimate == "max" then
        value = max
    else
        value = (min + max) / 2
    end
    return { min = min, max = max, value = value, factor = factor, talentPercent = talentPercent,
        auraPercent = auraPercent, samples = learnedSamples(spellID) }
end

-- What a cast of this spell is expected to do at once, { min, max, value, ... }, or nil for a heal, a pure DoT, a
-- utility spell or a text that is not read as plain direct damage. TriggerGlow compares it with the target's health.
function ns.PredictDirect(spellID)
    if not settings then return nil end
    local view = buildView(spellID, false)
    if not view then return nil end
    return predictionFor(view, spellID)
end

-- A cast the estimate cannot learn from: damage of its school landed within reach of the prediction, yet no hit
-- matched it (a factor too far from 1 for the window), or a hit matched but fell outside the window. Only counted,
-- so that /upt castpred learned can show a spell that never learns. A cast whose own hit did match is never counted
-- for the other damage of its school that lands meanwhile (a DoT's tick).
local function noteRefused(spellID)
    if not learnsFrom(spellID) then return end
    local entry = learnedEntry(spellID)
    if not entry then
        entry = { factor = 1, samples = 0, v = CFG.LEARN_SCHEMA }
        settings.learned[spellID] = entry
    end
    entry.refused = (tonumber(entry.refused) or 0) + 1
end

-- A non-crit hit of `amount` teaches the factor; a hit outside the window is refused (someone
-- else's damage, or a wildly different rank). Crits only prove the cast landed. expected is the middle of the
-- predicted range and applied the factor the prediction was scaled by: the hit says what the factor should have
-- been (ratio * applied), which is what the running mean takes in. (Blending the ratio itself into the factor,
-- as the first versions did, settles on the square root of the truth.)
local function noteHit(spellID, amount, isCrit, expected, applied)
    if not learnsFrom(spellID) then return end -- Retail: physical only, see learnsFrom
    local view = viewCache[spellID] and viewCache[spellID].view
    if type(amount) ~= "number" or amount <= 0 then return end
    if isCrit then return end
    expected = tonumber(expected) or (view and ((view.min + view.max) / 2)) or nil
    if not expected or expected <= 0 then return end
    local ratio = amount / expected
    -- Outside the window it is someone else's damage or a wildly different rank; refuse it
    -- (crits already left above: only the marked CRITICAL flag is trusted for those).
    if ratio < 1 - CFG.LEARN_TOLERANCE or ratio > 1 + CFG.LEARN_TOLERANCE then
        noteRefused(spellID)
        return
    end
    local entry = learnedEntry(spellID)
    if not entry then
        entry = { factor = 1, samples = 0, v = CFG.LEARN_SCHEMA }
        settings.learned[spellID] = entry
    end
    local target = clampFactor(ratio * (tonumber(applied) or 1))
    local samples = (tonumber(entry.samples) or 0) + 1
    local own = tonumber(entry.factor) or 1
    if samples == 1 then
        own = target
    else
        own = own + (target - own) * math.max(1 / samples, CFG.LEARN_FLOOR)
    end
    entry.factor = clampFactor(own)
    entry.samples = samples
    entry.v = CFG.LEARN_SCHEMA
    trace(string.format("LEARN %s: hit %d vs expected %d -> factor %.2f (%d sample(s))",
        spellName(spellID) or tostring(spellID), math.floor(amount + 0.5), math.floor(expected + 0.5),
        entry.factor, entry.samples))
end

-- What the hits have taught, one chat line per spell: the factor (a cast shows it pulled toward 1 by two hits'
-- worth), how many hits it rests on, and how many hits were too far from the estimate to learn from.
function ns.LearnedLines()
    local lines = {}
    if not settings or type(settings.learned) ~= "table" then return lines end
    local ids = {}
    for id, entry in pairs(settings.learned) do
        if type(entry) == "table" and type(id) == "number" then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for index, id in ipairs(ids) do
        if index > CFG.LEARNED_LINES_MAX then
            lines[#lines + 1] = string.format(BIT.L("... and %d more"), #ids - CFG.LEARNED_LINES_MAX)
            break
        end
        local entry = settings.learned[id]
        local refused = tonumber(entry.refused) or 0
        lines[#lines + 1] = string.format(BIT.L("%s (%d): x%.2f from %d hit(s)%s"), spellName(id) or "?", id,
            tonumber(entry.factor) or 1, tonumber(entry.samples) or 0,
            refused > 0 and string.format(BIT.L(", %d hit(s) too far from the estimate to learn from"), refused) or "")
    end
    if #lines == 0 then lines[1] = BIT.L("Nothing learned yet: cast damage spells at an enemy.") end
    return lines
end

function ns.resetLearned()
    if not settings then return end
    settings.learned = {}
    trace("learned factors cleared")
    print(BIT.L("Learned factors cleared."))
end

---------------------------------------------------------------------------------------------
-- The cast in progress
---------------------------------------------------------------------------------------------

-- One cast at a time (the player has one cast bar): { key, spellID, name, view, prediction,
-- startedAt, castGUID, stoppedAt, succeededAt, landedAt }
local castInProgress
local lastCombatAt, combatFrameHits = 0, {}

-- A finisher preview is not a cast: what the finisher on the action bars would deal to the target at the combo points
-- it has right now, drawn like a cast prediction. It is never matched against hits and never teaches the estimate
-- (see refreshFinisherPreview). The display code draws shownCast(), the cast logic keeps castInProgress.
local finisherPreview
local finisherScan = { at = -math.huge, dirty = true } -- the bars are re-read when they or the spellbook change
local function shownCast() return castInProgress or finisherPreview end

local function sameCast(cast, castGUID, spellID, forChannelStop)
    if not cast then return false end
    local readable = not isSecret(castGUID) and type(castGUID) == "string" and castGUID or nil
    if readable and type(cast.castGUID) == "string" then return readable == cast.castGUID end
    local plainID = number(spellID)
    if plainID then return cast.spellID == plainID end
    if cast.channel then
        if type(UnitChannelInfo) ~= "function" then return forChannelStop and true or false end
        local ok, name, _, _, _, _, _, _, id = pcall(UnitChannelInfo, "player")
        if not ok then return false end
        local barID = number(id)
        if forChannelStop then
            return name == nil or (barID ~= nil and barID ~= cast.spellID)
        end
        return name == nil or barID == nil or barID == cast.spellID
    end
    if cast.instant or cast.succeededAt then return false end
    if type(UnitCastingInfo) ~= "function" then return false end
    local ok, name = pcall(UnitCastingInfo, "player")
    return ok and name == nil
end

local function hostileTarget(unit)
    unit = unit or "target"
    return read(UnitExists, unit) == true and read(UnitCanAttack, "player", unit) == true
        and read(UnitIsDeadOrGhost, unit) ~= true
end

local function selectedEnemy()
    if hostileTarget("target") then return "target" end
    return hostileTarget("softenemy") and "softenemy" or nil
end

-- The units a cast can be aimed at decide: the hard target, or focus/mouseover through a macro (two of
-- them with the cast's name but different mobs = unknown). The soft enemy only counts without a hard
-- target. Nameplates are asked only when none of those has the name, and then just one may: other
-- mobs that merely share the name (a wolf pack) must not make an ordinary target cast unknown.
local function findRecipient(name)
    -- Blizzard's own Mouseover Cast: the mob under the mouse takes the cast, same-named target or not.
    local hovered = BIT.Plate and BIT.Plate.MouseoverCastUnit and BIT.Plate.MouseoverCastUnit(name)
    if hovered then return hovered end
    if isSecret(name) or type(name) ~= "string" or name == "" then return selectedEnemy() end
    local found
    local function consider(unit)
        if not hostileTarget(unit) or read(UnitName, unit) ~= name then return true end
        if found and read(UnitIsUnit, unit, found) ~= true then return false end
        found = found or unit
        return true
    end
    local hardTarget = hostileTarget("target")
    -- targetOverMouseover: the mouseover only counts when nothing else has the name.
    local mouseoverLast = settings and settings.targetOverMouseover
    local units = mouseoverLast and ns._const.UNITS_MO_LAST or ns._const.UNITS
    for i = 1, #units do
        local unit = units[i]
        if unit == "mouseover" and mouseoverLast and found then return found end
        if not (unit == "softenemy" and hardTarget) and not consider(unit) then return nil end
    end
    if found then return found end
    local visible = BIT.Plate and BIT.Plate.VisibleUnits
    if visible then
        for unit in pairs(visible) do
            if not consider(unit) then return nil end
        end
    else
        for i = 1, CFG.MAX_PLATES do
            if not consider("nameplate" .. i) then return nil end
        end
    end
    return found
end

local function unitMatchesKey(unit, key)
    if unitKey(unit) == key then return true end
    return key == "target" and read(UnitIsUnit, unit, "target") == true
end

local function findUnitByKey(key)
    if not key then return end
    local units = ns._const.UNITS
    for i = 1, #units do
        local unit = units[i]
        if read(UnitExists, unit) == true and unitMatchesKey(unit, key) then return unit end
    end
    local visible = BIT.Plate and BIT.Plate.VisibleUnits
    if visible then
        for unit in pairs(visible) do
            if read(UnitExists, unit) == true and unitMatchesKey(unit, key) then return unit end
        end
    else
        for i = 1, CFG.MAX_PLATES do
            local unit = "nameplate" .. i
            if read(UnitExists, unit) == true and unitMatchesKey(unit, key) then return unit end
        end
    end
end

local function castUnit()
    return castInProgress and findUnitByKey(castInProgress.key)
end

-- Only actual pending casts are public, not the finisher/settings preview or a landed hit.
function ns.apiCast()
    if not BIT.IsRunning("CastPrediction") or not castInProgress or castInProgress.landedAt then return nil end
    return castInProgress, castUnit()
end

function ns.apiAimedAt(unit)
    if isSecret(unit) or type(unit) ~= "string" or not BIT.IsRunning("CastPrediction") then return false end
    return castInProgress ~= nil and not castInProgress.landedAt and unitMatchesKey(unit, castInProgress.key)
end

-- The unit the shown prediction (a cast, or the finisher preview) is aimed at.
local function displayUnit()
    local shown = shownCast()
    return shown and findUnitByKey(shown.key)
end

local recipients = {}
local function castToken(castGUID, spellID)
    if not isSecret(castGUID) and type(castGUID) == "string" then return castGUID end
    return number(spellID)
end

local function recipientUnit(castGUID, spellID)
    local token = castToken(castGUID, spellID)
    local sent = token and recipients[token]
    if sent then return findUnitByKey(sent.key) end
    return selectedEnemy()
end

-- Snapshot SENT so a focus/mouseover macro or a selection change cannot mark the wrong mob.
local function onCastSent(targetName, castGUID, spellID)
    local token = castToken(castGUID, spellID)
    if not token then return end
    local unit = findRecipient(targetName)
    local key = unit and unitKey(unit) or nil
    if not unit then key = nil end
    local sid = number(spellID)
    local now = GetTime()
    for oldToken, sent in pairs(recipients) do
        if now - sent.at > CFG.CAST_MAX_SECONDS then recipients[oldToken] = nil end
    end
    recipients[token] = { key = key, spellID = sid, at = now }
end

local function targetsSelected(castGUID, spellID, unit)
    local token = castToken(castGUID, spellID)
    local sent = token and recipients[token]
    return not sent or (sent.key ~= nil and sent.key == unitKey(unit))
end

-- Channel times can be secret: never compare or calculate with them before checking.
local function channelTimes(spellID)
    if type(UnitChannelInfo) ~= "function" then return end
    local ok, _, _, _, startMS, endMS, _, _, id = pcall(UnitChannelInfo, "player")
    startMS, endMS, id = number(startMS), number(endMS), number(id)
    if not ok or (id and id ~= spellID) then return end
    if not startMS or not endMS or startMS ~= startMS or endMS ~= endMS
        or startMS == math.huge or endMS == math.huge or endMS <= startMS then return end
    return startMS / 1000, endMS / 1000
end

-- Empowered channels: the charge level decides the amount and Lua cannot read it, so they get
-- no marker. Only a readable true counts; an unreadable flag falls back to nominal timing.
local function channelEmpowered(spellID)
    if type(UnitChannelInfo) ~= "function" then return false end
    local ok, name, _, _, _, _, _, _, id, empowered = pcall(UnitChannelInfo, "player")
    if not ok or name == nil then return false end
    local chanID = number(id)
    return (chanID == nil or chanID == spellID) and not isSecret(empowered) and empowered == true
end

-- The spell on the player's cast bar right now, when the cast event's own spell id is withheld
-- (secret on Retail): the same reading the mana-cost segment and /upt castprobe use.
local function castingSpellID(channel)
    if channel and type(UnitChannelInfo) == "function" then
        local ok, _, _, _, _, _, _, _, spellID = pcall(UnitChannelInfo, "player")
        if ok then return number(spellID) end
    end
    if not channel and type(UnitCastingInfo) == "function" then
        local ok, _, _, _, _, _, _, _, _, spellID = pcall(UnitCastingInfo, "player")
        if ok then return number(spellID) end
    end
end

local function dropCast(reason)
    if not castInProgress then return end
    if reason then trace("CAST " .. tostring(castInProgress.name) .. " dropped: " .. reason) end
    castInProgress = nil
end

-- UNIT_SPELLCAST_START (player). Returns true when a marker now shows for the cast.
local function onCastStart(castGUID, spellID, channel)
    if ns._flushDirty then ns._flushDirty() end
    dropCast(nil)
    if isSecret(spellID) or type(spellID) ~= "number" then
        local token = castToken(castGUID)
        spellID = (token and recipients[token] and recipients[token].spellID) or castingSpellID(channel)
    end
    if isSecret(spellID) or type(spellID) ~= "number" then return end
    local unit = recipientUnit(castGUID, spellID)
    if not unit or not targetsSelected(castGUID, spellID, unit) then return end
    local key = unitKey(unit)
    if not key then return end
    local view = buildView(spellID, channel)
    if not view then return end
    local startedAt, endsAt
    if channel then
        if channelEmpowered(spellID) then return end
        startedAt, endsAt = channelTimes(spellID)
        if not startedAt then
            -- Times unreadable (secret in combat): fall back to the nominal channel length.
            -- Haste extensions are ignored, as with the proportional shrink itself.
            local span = (view.castTime and view.castTime > 0 and view.castTime) or view.dotDuration
            if not span or span <= 0 then return end
            startedAt, endsAt = GetTime(), GetTime() + span
        elseif endsAt <= GetTime() then
            -- Readable but already over: the channel ended (or a newer one took the bar).
            return
        end
    end
    local prediction = predictionFor(view, spellID)
    if not prediction then return end
    castInProgress = {
        key = key,
        spellID = spellID,
        name = view.name or spellName(spellID) or "?",
        view = view,
        prediction = prediction,
        startedAt = startedAt or GetTime(),
        channel = channel and true or nil,
        endsAt = endsAt,
        channelDuration = channel and (endsAt - startedAt) or nil,
        channelHits = view.channelHits,
        totalPrediction = channel and prediction or nil,
        castGUID = (not isSecret(castGUID) and type(castGUID) == "string") and castGUID or nil,
    }
    trace(string.format("CASTING %s: expected %d-%d (showing %d%s%s%s)", tostring(castInProgress.name),
        math.floor(prediction.min + 0.5), math.floor(prediction.max + 0.5), math.floor(prediction.value + 0.5),
        prediction.samples and (" , factor from " .. prediction.samples .. " hit(s)") or "",
        (prediction.talentPercent or 0) > 0 and string.format(", talents +%.0f%%", prediction.talentPercent * 100) or "",
        (prediction.auraPercent or 0) > 0 and string.format(", auras +%.0f%%", prediction.auraPercent * 100) or ""))
    return true
end

-- UNIT_SPELLCAST_SUCCEEDED also fires for a cast that is then resisted, missed, dodged or met an immunity: no hit
-- follows, and the marker used to hang on the mob for the whole projectile grace. UNIT_COMBAT reports the avoid
-- on the mob (it names no spell), in the frame of the cast's success or a hair before it, so an avoid there that
-- can be the cast's ends the marker at once. A dodge, parry or deflect is never a spell's, and an avoid reported
-- in another school is someone else's. Taking another's avoid for ours only ends a marker a moment early.
local AVOIDS = { MISS = true, RESIST = true, IMMUNE = true, REFLECT = true, EVADE = true,
    DODGE = true, PARRY = true, DEFLECT = true }
local lastAvoid -- { key, action, school, at }: the latest avoid on any mob, for a success that comes just after

local function avoidEndsCast(cast, avoid)
    if cast.channel or avoid.key ~= cast.key then return false end
    local expects = cast.view and cast.view.school and SCHOOL_MASKS[cast.view.school]
    local action = avoid.action
    if (action == "DODGE" or action == "PARRY" or action == "DEFLECT") and expects and expects ~= SCHOOL_MASKS.physical then
        return false
    end
    local mask = number(avoid.school)
    if mask and mask ~= 0 and expects and not schoolMatches(expects, mask) then return false end
    return true
end

-- UNIT_SPELLCAST_SUCCEEDED (player): the cast went through; the marker stays while the hit flies.
-- An instant cast (no START) shows briefly too, when the option allows it.
local function onCastSucceeded(castGUID, spellID)
    local avoided = lastAvoid and GetTime() - lastAvoid.at <= CFG.AVOID_LOOKBACK and lastAvoid or nil
    lastAvoid = nil
    if castInProgress and sameCast(castInProgress, castGUID, spellID) then
        if castInProgress.channel then return true end -- channels succeed at their start
        if avoided and avoidEndsCast(castInProgress, avoided) then
            dropCast(avoided.action .. " (just before the cast event)")
            return true
        end
        castInProgress.succeededAt = GetTime()
        return true
    end
    if settings.castOnly then return end
    if isSecret(spellID) or type(spellID) ~= "number" then
        local token = castToken(castGUID)
        local sentID = token and recipients[token] and recipients[token].spellID
        if sentID then
            spellID = sentID
        else
            -- Don't adopt the id of a cast that is already in progress (a withheld-id instant
            -- SUCCEEDED while another cast was started would replace that cast's marker).
            if castInProgress then return end
            spellID = castingSpellID(false)
        end
    end
    local view = buildView(spellID)
    local unit = recipientUnit(castGUID, spellID)
    if not view or not unit or not targetsSelected(castGUID, spellID, unit) then return end
    local key = unitKey(unit)
    if not key then return end
    local prediction = predictionFor(view, spellID)
    if not prediction then return end
    if avoided and avoidEndsCast({ key = key, view = view }, avoided) then return end
    castInProgress = {
        key = key,
        spellID = spellID,
        name = view.name or spellName(spellID) or "?",
        view = view,
        prediction = prediction,
        startedAt = GetTime(),
        succeededAt = GetTime(),
        castGUID = (not isSecret(castGUID) and type(castGUID) == "string") and castGUID or nil,
        instant = true,
    }
    return true
end

-- UNIT_SPELLCAST_STOP / FAILED / INTERRUPTED (player). Returns true when the marker was dropped.
local function onCastEnded(event, castGUID, spellID)
    if not castInProgress or not sameCast(castInProgress, castGUID, spellID) then return false end
    if event == "UNIT_SPELLCAST_STOP" then
        if castInProgress.channel then return false end
        castInProgress.stoppedAt = castInProgress.stoppedAt or GetTime()
        return false
    end
    dropCast(event == "UNIT_SPELLCAST_INTERRUPTED" and "interrupted" or "failed")
    return true
end

-- UNIT_COMBAT on any unit: a WOUND (or ABSORB) whose school matches the cast and whose amount
-- sits in the predicted band is this cast landing; it calibrates the estimate. Crits match the
-- band too (their ratio is inside the tolerated one) but never teach it.
local function onUnitCombat(unit, action, flag, amount, school)
    if isSecret(action) or isSecret(unit) or type(unit) ~= "string" then return end
    if not castInProgress and settings.castOnly then return end
    -- Filter out friendly raid/party/pet unit tokens BEFORE unitKey(unit) to avoid secret-GUID scans
    -- and per-avoid table churn on tank dodges/parries/misses in raid boss fights.
    if unit ~= "target" and unit ~= "focus" and unit ~= "softenemy" and unit ~= "mouseover" then
        local visible = BIT.Plate and BIT.Plate.VisibleUnits
        if not (visible and visible[unit]) and unit:sub(1, 9) ~= "nameplate" then return end
    end
    if AVOIDS[action] then
        local key = unitKey(unit)
        if not key then return end
        local avoid = ns._avoidScratch
        if not avoid then
            avoid = {}
            ns._avoidScratch = avoid
        end
        avoid.key, avoid.action, avoid.school, avoid.at = key, action, school, GetTime()
        local cast = castInProgress
        if cast and cast.succeededAt and not cast.landedAt and avoidEndsCast(cast, avoid) then
            dropCast(action)
            return "avoided"
        end
        -- The cast's success may be the next event: keep the avoid for it (onCastSucceeded).
        if cast and not cast.succeededAt and avoidEndsCast(cast, avoid) then lastAvoid = avoid end
        if not cast then lastAvoid = avoid end -- an instant cast has no marker until it succeeds
        return
    end
    if not castInProgress or castInProgress.channel or not castInProgress.succeededAt
        or castInProgress.landedAt then return end
    local absorbed = action == "ABSORB"
    if action ~= "WOUND" and not absorbed then return end
    local key = unitKey(unit)
    if not key or key ~= castInProgress.key then return end
    if isSecret(amount) then
        -- Forever hides the amount but not the school, so no hit ever matched there and a spell that lands with
        -- the cast event (Immolate) kept its marker for the whole projectile grace. A hit of the cast's school on
        -- its mob right on the cast's success is taken as the cast landing. Only right on it: later in the grace
        -- a tick of a DoT of the same school cannot be told from the projectile, and ending the marker on the
        -- wrong hit misleads more than a marker that waits. Nothing is learned from a hidden hit.
        if GetTime() - castInProgress.succeededAt > CFG.HIDDEN_HIT_WINDOW then return end
        local hiddenMask = number(school)
        local hiddenExpects = castInProgress.view and castInProgress.view.school and SCHOOL_MASKS[castInProgress.view.school]
        if not (hiddenMask and hiddenExpects and schoolMatches(hiddenExpects, hiddenMask)) then return end
        castInProgress.landedAt = GetTime()
        trace(string.format("HIT (amount hidden) school %d on %s taken as %s landing", hiddenMask, tostring(unit),
            tostring(castInProgress.name)))
        return true
    end
    amount = number(amount)
    if not amount then return end
    local nowHit = GetTime()
    if nowHit - lastCombatAt > CFG.COMBAT_FRAME then
        for k in pairs(combatFrameHits) do combatFrameHits[k] = nil end
        lastCombatAt = nowHit
    end
    local mask = number(school)
    local signature = castInProgress.spellID .. ":" .. amount .. ":" .. tostring(mask)
    if combatFrameHits[signature] then return end -- the same hit on another token
    combatFrameHits[signature] = true

    local expects = castInProgress.view and castInProgress.view.school and SCHOOL_MASKS[castInProgress.view.school]
    if mask and expects and not schoolMatches(expects, mask) then return end

    local isCrit = not isSecret(flag) and flag == "CRITICAL"
    local prediction = castInProgress.prediction
    local lo = prediction.min * (1 - CFG.LEARN_TOLERANCE)
    local hi = prediction.max * (1 + CFG.LEARN_TOLERANCE)
    local withinRange = amount >= lo and amount <= hi
    local withinCrit = amount >= prediction.value * CFG.CRIT_MIN_RATIO and amount <= prediction.value * CFG.CRIT_MAX_RATIO
    if absorbed then
        -- The shield ate the hit: this cast landed; nothing to learn from a 0 or a partial.
        castInProgress.landedAt = nowHit
        trace(string.format("HIT absorbed on %s; marker holds until it fades", tostring(unit)))
        return true
    end
    if not withinRange and not withinCrit then
        -- Kept for the end of the cast: it counts only if no hit of the cast matches (see housekeep).
        local middle = (prediction.min + prediction.max) / 2
        if middle > 0 and amount >= middle * 0.2 and amount <= middle * 3 then castInProgress.nearMiss = true end
        return
    end
    castInProgress.landedAt = nowHit
    -- Against the middle of the range, not the value the marker shows: with the "min" or "max" estimate that would
    -- teach every hit as a shift of the factor.
    if withinRange then
        noteHit(castInProgress.spellID, amount, isCrit, (prediction.min + prediction.max) / 2, prediction.factor)
    end
    trace(string.format("HIT %s %d%s matched to the cast (expected %d-%d)",
        tostring(castInProgress.name), math.floor(amount + 0.5), isCrit and " CRIT" or "",
        math.floor(castInProgress.prediction.min + 0.5), math.floor(castInProgress.prediction.max + 0.5)))
    return true
end

local function housekeep(now)
    if not castInProgress then return end
    if castInProgress.channel then
        local cast = castInProgress
        -- ponytail: channels without a known tick schedule use time; known schedules use discrete ticks.
        local remaining = math.min(1, math.max(0, (cast.endsAt - now) / cast.channelDuration))
        if remaining <= 0 then return dropCast("channel finished") end
        if cast.channelHits and cast.channelHits > 1 and cast.view and cast.view.penanceStep then
            -- Penance's first bolt lands at channel start; only the later scheduled bolts remain.
            remaining = math.ceil(remaining * (cast.channelHits - 1)) / cast.channelHits
        end
        local total = cast.totalPrediction
        local cp = cast.channelPrediction
        if not cp then
            cp = {}
            cast.channelPrediction = cp
        end
        cp.min, cp.max, cp.value = total.min * remaining, total.max * remaining, total.value * remaining
        cast.prediction = cp
    elseif castInProgress.landedAt then
        if now - castInProgress.landedAt > CFG.LANDED_GRACE then dropCast("impact faded") end
    elseif castInProgress.succeededAt then
        if now - castInProgress.succeededAt > CFG.PROJECTILE_GRACE then
            if castInProgress.nearMiss then noteRefused(castInProgress.spellID) end
            dropCast("no hit seen")
        end
    elseif castInProgress.stoppedAt then
        if now - castInProgress.stoppedAt > CFG.CAST_STOP_GRACE then dropCast("stopped without succeeding") end
    elseif now - castInProgress.startedAt > CFG.CAST_MAX_SECONDS then
        dropCast("never finished")
    end
end

---------------------------------------------------------------------------------------------
-- Display: the marker, its label and the kill icon; drawn while a cast is predicted
---------------------------------------------------------------------------------------------

local function colorOf(id, opacityPercent)
    if BIT.Looks and BIT.Looks.Rgba then return BIT.Looks.Rgba(id, opacityPercent, "white") end
    local rgb = COLOR_BY_ID[id] or COLOR_BY_ID.white
    return rgb[1], rgb[2], rgb[3], (opacityPercent or 100) / 100
end

-- Lightning / storm spells use electric blue & lightning FX instead of poison green & poison skulls.
ns._LIGHTNING_SPELLS = {
    -- Lightning Bolt (Classic/Forever/TBC/WotLK/Retail ranks)
    [403] = true, [529] = true, [548] = true, [915] = true, [943] = true,
    [6041] = true, [10391] = true, [10392] = true, [15207] = true, [15208] = true,
    [25448] = true, [25449] = true, [49237] = true, [49238] = true, [188196] = true,
    -- Chain Lightning (all ranks)
    [421] = true, [930] = true, [2860] = true, [10605] = true,
    [25439] = true, [25442] = true, [49270] = true, [49271] = true, [188443] = true,
    -- Other storm/lightning direct casts
    [17364] = true, [51490] = true, [117014] = true, [117952] = true, [305483] = true,
    [8042] = true, [8044] = true, [8045] = true, [8046] = true,
    [10412] = true, [10413] = true, [10414] = true, [25454] = true, [49230] = true, [49231] = true,
}
ns._LIGHTNING_RGB = { 0.28, 0.76, 1.00 }

function ns._isLightningSpell(state)
    if type(state) ~= "table" then return false end
    local sid = number(state.spellID)
    if sid and ns._LIGHTNING_SPELLS[sid] then return true end
    local sch = state.school
    if sch == 8 or sch == "nature" or sch == "lightning" or sch == "storm" or sch == "stormstrike" then
        if sch == "lightning" or sch == "storm" or sch == "stormstrike" then return true end
        local cls = BIT.PlayerClass and BIT.PlayerClass() or nil
        if cls == "SHAMAN" then return true end
    end
    return false
end

-- Resolves the BarFX tint color for a cast/channel/finisher: uses finisherColor on finisher previews
-- and real spell-school RGB (electric storm blue for lightning spells; falling back to BarFX's school
-- preset instead of white) for "school".
local function resolveFxColor(colorId, opacityPercent, state)
    if state and state.preview == true then
        colorId, opacityPercent = settings.finisherColor, settings.finisherOpacity
    end
    if colorId == "school" then
        if ns._isLightningSpell(state) then
            local c = ns._LIGHTNING_RGB
            return c[1], c[2], c[3], (opacityPercent or 75) / 100
        end
        local dot = BIT.modules and BIT.modules.DoTInfo
        if dot and type(dot.dotColor) == "function" then
            local school = state and state.school
            local rgb = dot.dotColor({ school = SCHOOL_MASKS[school] or number(school) }, "school")
            if type(rgb) == "table" and type(rgb[1]) == "number" then
                return rgb[1], rgb[2], rgb[3], (opacityPercent or 75) / 100
            end
        end
        return nil, nil, nil, (opacityPercent or 75) / 100
    end
    return colorOf(colorId, opacityPercent)
end

local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
local CHANNEL_PATTERN = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Modules\\DoTInfo\\Textures\\DashH2"
-- A finisher preview has its own fill: horizontal lines, so it reads differently from a cast (solid), a channel
-- (vertical dashes) and DoTInfo's DoTs (diagonal stripes) on the same health bar.
local PREVIEW_PATTERN = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Modules\\DoTInfo\\Textures\\DashV4"

local function paintDamage(texture, color, opacity, state)
    -- Which texture: a finisher preview, a channel and a cast each have their own (settings, shared catalog).
    local kind = (state and state.preview == true and "finisher") or (state and state.channel == true and "channel") or "cast"
    local entry = BIT.Looks and BIT.Looks.Texture(settings[kind .. "Texture"]) or nil
    local path = entry and entry.path or ((kind == "finisher" and PREVIEW_PATTERN) or (kind == "channel" and CHANNEL_PATTERN) or WHITE)
    local tiled = entry and entry.tiled or false
    if kind == "finisher" then color, opacity = settings.finisherColor, settings.finisherOpacity end
    local r, g, b, a = colorOf(color, opacity)
    local dot = BIT.modules and BIT.modules.DoTInfo
    if color == "school" then
        if ns._isLightningSpell(state) then
            local c = ns._LIGHTNING_RGB
            r, g, b = c[1], c[2], c[3]
        elseif dot and type(dot.dotColor) == "function" then
            local school = state and state.school
            local rgb = dot.dotColor({ school = SCHOOL_MASKS[school] or number(school) }, "school")
            r, g, b = rgb[1], rgb[2], rgb[3]
        end
    end
    -- Repainting a texture only when its look changed keeps the bar's shape mask on it between frames.
    local gradient, raw = entry and entry.gradient and true or false, entry and entry.raw and true or false
    local last = texture.uptPaint
    if last and last[1] == path and last[2] == tiled and last[3] == gradient and last[4] == raw
        and last[5] == r and last[6] == g and last[7] == b and last[8] == a then
        return
    end
    texture.uptPaint = { path, tiled, gradient, raw, r, g, b, a }
    texture:SetTexture(path, tiled and "REPEAT" or nil, tiled and "REPEAT" or nil)
    texture:SetHorizTile(tiled)
    texture:SetVertTile(tiled)
    if entry and entry.gradient and CreateColor then
        texture:SetVertexColor(1, 1, 1, 1)
        texture:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, a))
    elseif entry and entry.raw then
        texture:SetVertexColor(1, 1, 1, a) -- a texture with colours of its own
    else
        texture:SetVertexColor(r, g, b, a)
    end
    if BIT.UI and BIT.UI.BarMask then BIT.UI.BarMask.RefreshTexture(texture) end
end

-- The native health texture supplies the moving edge. Only public bar dimensions enter Lua;
-- health and maximum health stay in StatusBar setters, including when the client hides them.
local function layoutDamage(markerBar, clip, host)
    if not host then return false end
    local fill = read(host.GetStatusBarTexture, host)
    if markerBar._geoHost ~= host then
        clip:ClearAllPoints()
        clip:SetAllPoints(host)
    end
    -- The clip's dimensions use our parent scale even if the health widget has a different scale.
    local width, height = number(read(clip.GetWidth, clip)), number(read(clip.GetHeight, clip))
    if not fill or not width or not height or width <= 0 or height <= 0 then return false end
    local vertical = read(host.GetOrientation, host) == "VERTICAL"
    local reverse = read(host.GetReverseFill, host) == true
    if not reverse and BIT.Plate and type(BIT.Plate.FillsReversed) == "function" then
        reverse = BIT.Plate.FillsReversed(host) == true
    end
    local top, bottom = 0, 0
    if not vertical and BIT.Plate and BIT.Plate.BarInset then
        top, bottom = BIT.Plate.BarInset(host)
        if top ~= 0 or bottom ~= 0 then
            local hostScale = number(read(host.GetEffectiveScale, host))
            local ownScale = number(read(markerBar.GetEffectiveScale, markerBar))
            if hostScale and hostScale > 0 and hostScale < math.huge
                and ownScale and ownScale > 0 and ownScale < math.huge then
                local ratio = hostScale / ownScale
                top, bottom = top * ratio, bottom * ratio
            end
        end
    end
    if markerBar._geoHost == host and markerBar._geoFill == fill
        and markerBar._geoW == width and markerBar._geoH == height
        and markerBar._geoVert == vertical and markerBar._geoRev == reverse
        and markerBar._geoTop == top and markerBar._geoBot == bottom then
        return true
    end
    markerBar._geoHost, markerBar._geoFill = host, fill
    markerBar._geoW, markerBar._geoH = width, height
    markerBar._geoVert, markerBar._geoRev = vertical, reverse
    markerBar._geoTop, markerBar._geoBot = top, bottom
    markerBar:ClearAllPoints()
    markerBar:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
    markerBar:SetReverseFill(not reverse)
    if vertical then
        local edge = reverse and "BOTTOM" or "TOP"
        markerBar:SetPoint(edge .. "LEFT", fill, edge .. "LEFT")
        markerBar:SetPoint(edge .. "RIGHT", fill, edge .. "RIGHT")
        markerBar:SetHeight(height)
    else
        local edge = reverse and "LEFT" or "RIGHT"
        markerBar:SetPoint("TOP" .. edge, fill, "TOP" .. edge, 0, -top)
        markerBar:SetPoint("BOTTOM" .. edge, fill, "BOTTOM" .. edge, 0, bottom)
        markerBar:SetWidth(width)
    end
    return true
end

local function findById(list, id)
    for _, entry in ipairs(list) do
        if entry.id == id then return entry end
    end
    return list[1]
end

local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame
local coverSpan = BIT.CoverSpan or function(t, s)
    t:SetPoint("TOPLEFT", s, "TOPLEFT")
    t:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT")
end
local createSpanOutline = BIT.CreateSpanOutline or function(parent, s, thickness, subLevel)
    local out = {}
    local function edge(p1, p2, horiz)
        local tex = parent:CreateTexture(nil, "OVERLAY", nil, subLevel)
        tex:SetTexture(WHITE)
        tex:SetPoint(p1, s, p1)
        tex:SetPoint(p2, s, p2)
        if thickness then if horiz then tex:SetHeight(thickness) else tex:SetWidth(thickness) end end
        out[#out + 1] = tex
    end
    edge("TOPLEFT", "TOPRIGHT", true)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    edge("TOPLEFT", "BOTTOMLEFT", false)
    edge("TOPRIGHT", "BOTTOMRIGHT", false)
    return out
end
local createKillIcon = BIT.CreateKillIcon or function(parent, name, opts)
    local win = createOverlayFrame("Frame", name, parent)
    win:SetClipsChildren(true)
    local b = createOverlayFrame("StatusBar", nil, win)
    b:SetPoint("RIGHT", win, "RIGHT")
    b:SetStatusBarTexture(WHITE)
    b:SetStatusBarColor(0, 0, 0, 0)
    local ic = b:CreateTexture(nil, "OVERLAY")
    ic:SetPoint("RIGHT", b:GetStatusBarTexture(), "RIGHT")
    local pulse
    if type(opts) == "table" then
        pulse = ic:CreateAnimationGroup()
        pulse:SetLooping("BOUNCE")
        local a = pulse:CreateAnimation("Alpha")
        a:SetFromAlpha(opts.fromAlpha or 1)
        a:SetToAlpha(opts.toAlpha or 0.45)
        a:SetDuration(opts.duration or 0.7)
        if opts.smoothing then a:SetSmoothing(opts.smoothing) end
    end
    return win, b, ic, pulse
end
local anchorAroundBar = BIT.AnchorAroundBar or function(frame, bar, pos, ox, oy, pa, pb, pl, pr)
    ox, oy = ox or 0, oy or 0
    if pos == "above" then frame:SetPoint("BOTTOM", bar, "TOP", ox, (pa or 4) + oy)
    elseif pos == "below" then frame:SetPoint("TOP", bar, "BOTTOM", ox, -(pb or 4) + oy)
    elseif pos == "left" then frame:SetPoint("RIGHT", bar, "LEFT", -(pl or 4) + ox, oy)
    else frame:SetPoint("LEFT", bar, "RIGHT", (pr or 4) + ox, oy) end
end

-- Damage retreats from the current HP edge; clipping contains overkill within the health bar.
local markerClip = createOverlayFrame("Frame", nil, UIParent)
markerClip:SetClipsChildren(true)
-- DoTInfo's layer scan of the target frame leaves out marks of ours that sit on the bar (see DoTInfo/Core.lua).
BIT.OwnOverlays = BIT.OwnOverlays or setmetatable({}, { __mode = "k" })
BIT.OwnOverlays[markerClip] = true
local marker = createOverlayFrame("StatusBar", "UsefulPlatesAndTooltips_CastPredictionMarker", markerClip)
marker:SetStatusBarTexture(WHITE)
marker:SetStatusBarColor(0, 0, 0, 0)
marker:Hide()
local span = marker:GetStatusBarTexture()

local fillLayer = createOverlayFrame("Frame", nil, marker)
fillLayer:SetAllPoints()

local fillTex = fillLayer:CreateTexture(nil, "ARTWORK")
coverSpan(fillTex, span)

local flashTex = fillLayer:CreateTexture(nil, "OVERLAY")
coverSpan(flashTex, span)
flashTex:SetColorTexture(1, 1, 1, 1)
flashTex:SetBlendMode("ADD")
flashTex:SetAlpha(0)

local flashAnim = flashTex:CreateAnimationGroup()
local flashIn = flashAnim:CreateAnimation("Alpha")
flashIn:SetFromAlpha(0)
flashIn:SetToAlpha(0.8)
flashIn:SetDuration(0.08)
flashIn:SetOrder(1)
local flashOut = flashAnim:CreateAnimation("Alpha")
flashOut:SetFromAlpha(0.8)
flashOut:SetToAlpha(0)
flashOut:SetDuration(0.4)
flashOut:SetSmoothing("OUT")
flashOut:SetOrder(2)

-- The outline: four hairline edges on the span (solid only; no dash textures ship with this
-- module). The span's length is secret-driven, so the edges are anchored to it, never sized.
local outlineLayer = createOverlayFrame("Frame", nil, marker)
outlineLayer:SetAllPoints()
local edges = createSpanOutline(outlineLayer, span, 1, 7)

local outlinePulse = outlineLayer:CreateAnimationGroup()
outlinePulse:SetLooping("BOUNCE")
do
    local alpha = outlinePulse:CreateAnimation("Alpha")
    alpha:SetFromAlpha(1)
    alpha:SetToAlpha(0.45)
    alpha:SetDuration(0.7)
    alpha:SetSmoothing("IN_OUT")
end

-- The kill icon: addon code cannot compare the (secret) health with the prediction, but a
-- StatusBar can position it, but clipping alone reveals part of it before lethal.
-- Readable health gates visibility exactly; secret health retains the native clipping transition.
local killHealthUnavailableReported = false

-- Secret-safe suppression of CastPrediction's kill icon whenever DoTInfo's own kill icon is active
-- and lethal on the same unit: readable health gates alpha directly, while secret health uses a
-- CLAMPTOBLACKADDITIVE mask from dotGate's right edge to window's right edge (0 px wide once lethal).
local function applyDotKillSuppression(window, bar, icon, health, dotLethal)
    dotLethal = type(dotLethal) == "number" and dotLethal or 0
    local readableHealth = number(health)
    if dotLethal <= 0 then
        if icon._dotMasked and window._dotMask and type(icon.RemoveMaskTexture) == "function" then
            pcall(icon.RemoveMaskTexture, icon, window._dotMask)
            icon._dotMasked = false
        end
        return false
    end
    if readableHealth then
        if icon._dotMasked and window._dotMask and type(icon.RemoveMaskTexture) == "function" then
            pcall(icon.RemoveMaskTexture, icon, window._dotMask)
            icon._dotMasked = false
        end
        if readableHealth > 0 and dotLethal >= readableHealth then
            bar:SetAlpha(0)
            return true
        end
        return false
    end
    if type(icon.AddMaskTexture) ~= "function" or type(window.CreateMaskTexture) ~= "function" then
        return false
    end
    local gate = window._dotGate
    if not gate then
        gate = createOverlayFrame("StatusBar", nil, window)
        gate:SetPoint("TOPRIGHT", window, "TOPRIGHT")
        gate:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT")
        gate:SetWidth(CFG.DOT_GATE_LENGTH)
        gate:SetStatusBarTexture(WHITE)
        gate:SetStatusBarColor(0, 0, 0, 0)
        window._dotGate = gate
    end
    gate:SetMinMaxValues(0, health)
    gate:SetValue(dotLethal)
    local mask = window._dotMask
    if not mask then
        mask = window:CreateMaskTexture()
        mask:SetTexture(WHITE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetPoint("TOPLEFT", gate:GetStatusBarTexture(), "TOPRIGHT")
        mask:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", 1, 0)
        window._dotMask = mask
    end
    if not icon._dotMasked then
        pcall(icon.AddMaskTexture, icon, mask)
        icon._dotMasked = true
    end
    return false
end

local function setKillValue(bar, health, minimum, window, icon, dotLethal)
    bar:SetMinMaxValues(0, health)
    bar:SetValue(minimum)
    local readableHealth = number(health)
    if not readableHealth and not killHealthUnavailableReported then
        killHealthUnavailableReported = true
        trace("Kill icon uses native clipping for secret health; it may appear partially before lethal")
    end
    local lethal = not readableHealth or (readableHealth > 0 and minimum >= readableHealth)
    bar:SetAlpha(lethal and 1 or 0)
    if window and icon then
        if applyDotKillSuppression(window, bar, icon, health, dotLethal) then
            lethal = false
        end
    end
    return lethal, readableHealth ~= nil
end
local killWindow, killBar, killIcon, killPulse = createKillIcon(
    UIParent, "UsefulPlatesAndTooltips_CastPredictionKill",
    { fromAlpha = 1, toAlpha = 0.45, duration = 0.7, smoothing = "IN_OUT" })
killWindow:Hide()

local labelLayer = createOverlayFrame("Frame", nil, UIParent)
local label = labelLayer:CreateFontString(nil, "OVERLAY")
labelLayer:Hide()

-- Where the marker is attached: the target frame's health bar and portrait (live), or the
-- settings preview's mock frames. previewState is tried first: while the settings window is open
-- out of combat, the preview keeps the marker (see Options.lua).
local healthBar, skullAnchor, targetHost
local previewHost, previewState, previewPlate
local appliedSignature

local function updatePreviewHealth(host)
    if not (host and host.healthBar and previewState) then return end
    local health, maxHealth = number(previewState.health), number(previewState.maxHealth)
    if not health or not maxHealth or maxHealth <= 0 then return end
    host.healthBar:SetMinMaxValues(0, 100)
    host.healthBar:SetValue(math.max(0, math.min(100, health / maxHealth * 100)))
end

local function positionFrameKill(window, bar, portrait)
    window:ClearAllPoints()
    local position = settings.killIconPosition
    local x, y = settings.killIconOffsetX, settings.killIconOffsetY
    if bar and (position == "above" or position == "below" or position == "left" or position == "right") then
        anchorAroundBar(window, bar, position, x, y, 4, 4, 4, 4)
    else
        window:SetPoint("CENTER", portrait or bar or UIParent, "CENTER", x,
            y + ((not portrait and not bar) and 120 or 0))
    end
end

local function positionKill()
    if not killWindow then return end
    positionFrameKill(killWindow, healthBar, skullAnchor)
end

local layerCheckedAt, lastStrata, lastLevel = 0, nil, nil

function ns.setDisplayHost(host)
    previewHost = host
    if BIT.TextOverlay and healthBar then BIT.TextOverlay.Release(healthBar, "cast") end
    local bfx = ns._barFX
    if bfx then
        if bfx.particles then
            if bfx.particles.Stop then bfx.particles:Stop() else bfx.particles:SetEnabled(false) end
        end
        if bfx.scrollFx then bfx.scrollFx:SetEnabled(false) end
    end
    if fillTex._scrollMuted then fillTex._scrollMuted = false; fillTex:SetAlpha(1) end
    if BIT.BarFX and type(BIT.BarFX.CancelFade) == "function" then BIT.BarFX.CancelFade(markerClip) end
    if ns._fx and ns._fx.target then
        local st = ns._fx.target
        st._castShown, st._revealPending, st._easeActive, st._fadeScroll, st._clipAlpha = false, false, false, nil, 1
    end
    markerClip:SetAlpha(1)
    killWindow._wasLethal = false
    updatePreviewHealth(host)
    healthBar = host and host.healthBar or nil
    skullAnchor = host and (host.portrait or host.layerFrame) or nil
    targetHost = host and host.layerFrame or nil
    appliedSignature = nil
    marker._geoHost = nil
    -- Force an immediate layer resync on preview enter/exit so live casts never inherit FULLSCREEN strata.
    layerCheckedAt = 0
    lastStrata, lastLevel = nil, nil
    ns._layerDirty = true
    -- attach() parents the clip to the target bar, hidden with no target: the preview's own mock bar
    -- would then show no fill. Back on UIParent here; attach() moves it again once the preview ends.
    if host and markerClip:GetParent() ~= UIParent then pcall(markerClip.SetParent, markerClip, UIParent) end
    if not host then
        ns._displayShown = false
        marker:ClearAllPoints()
        marker:Hide()
        markerClip:Hide()
        labelLayer:Hide()
        killWindow:Hide()
    end
    positionKill()
    if host and ns._wakeDriver then ns._wakeDriver() end
end

-- state: { name, min, max, value, school, health (percent of max), samples } or nil.
function ns.setPreviewState(state)
    previewState = state
    updatePreviewHealth(previewHost)
    updatePreviewHealth(previewPlate)
    appliedSignature = nil
    if state and ns._wakeDriver then ns._wakeDriver() end
end

local function attach()
    local portrait, bar, frameHost
    if previewHost then
        portrait, bar = previewHost.portrait, previewHost.healthBar
        frameHost = previewHost.layerFrame
    elseif BIT.Plate and BIT.Plate.UnitFrame then
        frameHost, bar, portrait = BIT.Plate.UnitFrame("target")
    else
        local tf = TargetFrame
        frameHost = tf
        local main = tf and tf.TargetFrameContent and tf.TargetFrameContent.TargetFrameContentMain
        bar = (main and main.HealthBarsContainer and main.HealthBarsContainer.HealthBar)
            or (main and main.HealthBar) or TargetFrameHealthBar or (tf and tf.healthbar)
        local portraitHost = tf and tf.TargetFrameContainer
        portrait = (portraitHost and portraitHost.Portrait) or TargetFramePortrait or (tf and tf.portrait)
    end
    healthBar = bar
    targetHost = frameHost or bar
    skullAnchor = portrait or healthBar
    if healthBar then
        if not previewHost and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
            local parent = markerClip.GetParent and markerClip:GetParent()
            if parent ~= healthBar then
                local ok = pcall(markerClip.SetParent, markerClip, healthBar)
                if not ok then trace("ATTACH marker parent change failed") end
            end
        end
    end
    positionKill()
    appliedSignature = nil
    marker._geoHost = nil
    ns._layerDirty = true
    return healthBar ~= nil
end

-- Keeps our frames above everything on the target frame; Blizzard can re-layer it at any time.
local STRATA_RANK = BIT.STRATA_RANK or (BIT.Frames and BIT.Frames.STRATA_RANK) or {
    BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}
-- Highest strata/level of the frame and of what is shown under it. A hidden frame draws nothing, so it cannot cover our
-- marks, and counting it pulled them out of the unit frame's layer: Edit Mode keeps a hidden selection frame (MEDIUM,
-- level 1000) under every Blizzard unit frame whose own art is LOW, and the marks followed it into the strata of the
-- world map, above the map's art. The frame itself always counts, shown or not.
local function topLayerOf(frame)
    -- A missing custom unit frame must not expand the scan to the whole UI.
    if not frame or frame == UIParent then return end
    local strata, level, _, sawSecret = BIT.TopLayer(frame, 300, markerClip)
    return strata, level, sawSecret
end

local function updateLayering(now)
    if now - layerCheckedAt < 1 then return end
    layerCheckedAt = now
    if not previewHost and not previewState and BIT.Plate and BIT.Plate.UnitFrame then
        local host, bar = BIT.Plate.UnitFrame("target")
        if bar ~= healthBar or (host or bar) ~= targetHost then attach() end
    end
    -- attach() cannot reparent in combat; the marker then hangs on UIParent and would not follow the bar (its alpha,
    -- its scale, hiding with it). Once out of combat it moves onto the bar.
    if healthBar and not previewHost and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
        local parent = markerClip.GetParent and markerClip:GetParent()
        if parent ~= healthBar and pcall(markerClip.SetParent, markerClip, healthBar) then
            marker._geoHost = nil
            ns._layerDirty = true
        end
    end
    local strata, level, sawSecret
    if previewHost then
        -- One strata above the options window; dropdowns and tooltips sit higher still.
        strata, level = "FULLSCREEN", 1
    else
        local ok
        local host = targetHost or healthBar or TargetFrame
        ok, strata, level, sawSecret = pcall(topLayerOf, host)
        if not ok or not strata then
            if host and host ~= UIParent and read(host.IsShown, host) == true then layerCheckedAt = now - 0.75 end
            return
        end
        if BIT.Frames and BIT.Frames.BlizzardFloor then
            strata, level = BIT.Frames.BlizzardFloor(targetHost or healthBar or TargetFrame, strata, level)
        end
        if sawSecret then
            -- Secret strata/levels in Forever cannot be compared (DoesItDie PR #56): add a safe margin above them.
            if (STRATA_RANK[strata] or 0) < STRATA_RANK.HIGH then strata = "HIGH" end
            level = math.min(level + 1000, 9980)
        end
    end
    if strata ~= lastStrata or level ~= lastLevel or ns._layerDirty then
        ns._layerDirty = false
        local frames = ns._targetLayerFrames
        local offsets = ns._targetLayerOffsets
        if not frames then
            -- Spacing keeps fillLayer (+3), outlineLayer (+6), labelLayer (+7),
            -- bfx.particles (+8), and killWindow (+9) strictly separated and below DoTInfo (+11).
            frames = { markerClip, marker, fillLayer, outlineLayer, labelLayer, killWindow, killBar }
            offsets = { 1, 2, 3, 6, 7, 9, 10 }
            ns._targetLayerFrames = frames
            ns._targetLayerOffsets = offsets
        end
        for i = 1, #frames do
            local f = frames[i]
            f:SetFrameStrata(strata)
            f:SetFrameLevel(math.min(level + offsets[i], 9999))
        end
        if BIT.TextOverlay and healthBar and ns._displayShown and settings and settings.showMarker then
            BIT.TextOverlay.Hold(healthBar, "cast", strata, math.min(level + 8, 9998))
        end
        if strata ~= lastStrata or level ~= lastLevel then
            lastStrata, lastLevel = strata, level
            trace(string.format("LAYER target frame top is %s/%d%s", tostring(strata), tonumber(level) or 0,
                sawSecret and " (secret layer margin)" or ""))
        end
    end
end

-- The client's small font, with a plain path kept in reach for hosts (and tests) that answer
-- without a font object.
local function labelFontPath()
    if type(GameFontNormalSmall) == "table" and type(GameFontNormalSmall.GetFont) == "function" then
        local ok, path = pcall(GameFontNormalSmall.GetFont, GameFontNormalSmall)
        if ok and type(path) == "string" then return path end
    end
    return STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

ns._appliedLook = {}
local function applyAppearance(state)
    if not settings then return end
    local s = settings
    local school = state and state.school
    local chan = state and state.channel
    local prev = state and state.preview
    local sid = state and state.spellID
    local app = ns._appliedLook
    if appliedSignature ~= nil and fillTex.uptPaint ~= nil
        and app.fillColor == s.fillColor and app.fillOpacity == s.fillOpacity
        and app.outlineStyle == s.outlineStyle and app.outlineColor == s.outlineColor
        and app.outlineOpacity == s.outlineOpacity and app.pulseOutline == s.pulseOutline
        and app.showKillIcon == s.showKillIcon and app.killIcon == s.killIcon
        and app.showKillSpellIcon == s.showKillSpellIcon and app.showLabel == s.showLabel
        and app.labelMode == s.labelMode and app.labelPosition == s.labelPosition
        and app.labelSize == s.labelSize and app.labelColor == s.labelColor
        and app.killIconSize == s.killIconSize and app.killIconPosition == s.killIconPosition
        and app.killIconOffsetX == s.killIconOffsetX and app.killIconOffsetY == s.killIconOffsetY
        and app.castTexture == s.castTexture and app.channelTexture == s.channelTexture
        and app.finisherTexture == s.finisherTexture and app.finisherColor == s.finisherColor
        and app.finisherOpacity == s.finisherOpacity
        and app.particlesFx == s.particlesFx
        and app.school == school and app.chan == chan and app.prev == prev and app.sid == sid then
        return
    end
    appliedSignature = true
    app.fillColor, app.fillOpacity = s.fillColor, s.fillOpacity
    app.outlineStyle, app.outlineColor, app.outlineOpacity = s.outlineStyle, s.outlineColor, s.outlineOpacity
    app.pulseOutline = s.pulseOutline
    app.showKillIcon, app.killIcon, app.showKillSpellIcon = s.showKillIcon, s.killIcon, s.showKillSpellIcon
    app.showLabel, app.labelMode, app.labelPosition = s.showLabel, s.labelMode, s.labelPosition
    app.labelSize, app.labelColor = s.labelSize, s.labelColor
    app.killIconSize, app.killIconPosition = s.killIconSize, s.killIconPosition
    app.killIconOffsetX, app.killIconOffsetY = s.killIconOffsetX, s.killIconOffsetY
    app.castTexture, app.channelTexture = s.castTexture, s.channelTexture
    app.finisherTexture, app.finisherColor, app.finisherOpacity = s.finisherTexture, s.finisherColor, s.finisherOpacity
    app.particlesFx = s.particlesFx
    app.school, app.chan, app.prev, app.sid = school, chan, prev, sid

    paintDamage(fillTex, settings.fillColor, settings.fillOpacity, state)

    local or_, og, ob, oa = colorOf(settings.outlineColor, settings.outlineOpacity)
    for _, texture in ipairs(edges) do
        texture:SetVertexColor(or_, og, ob, oa)
        texture:SetShown(settings.outlineStyle ~= "none")
    end
    -- Blizzard's bar fill is cut to the frame's shape by a mask; ours is a plain rectangle and spilled over the border. Only
    -- the fill takes the mask: the 1 px outline lies on the bar's boundary, which a masked bar cuts away, so it would vanish.
    local barMask = BIT.UI and BIT.UI.BarMask
    if barMask and healthBar then barMask.Apply(fillTex, healthBar, true) end
    if settings.pulseOutline and settings.outlineStyle ~= "none" then
        outlinePulse:Play()
    else
        outlinePulse:Stop()
    end

    local icon = findById(KILL_ICONS, settings.killIcon)
    local spellIcon = settings.showKillSpellIcon and spellTexture(state and state.spellID)
    local size = settings.killIconSize
    killIcon:SetTexture(spellIcon or icon.path)
    killIcon:SetSize(size, size)
    killWindow:SetSize(size, size)
    killBar:SetSize(CFG.KILL_BAR_LENGTH, size)
    if settings.showKillIcon then killPulse:Play() else killPulse:Stop() end
    positionKill()

    local fontPath = labelFontPath()
    label:SetFont(fontPath, settings.labelSize, "OUTLINE")
    label:SetTextColor(colorOf(settings.labelColor))
    label:ClearAllPoints()
    if healthBar then
        if settings.labelPosition == "center" then
            label:SetPoint("CENTER", healthBar, "CENTER")
        elseif settings.labelPosition == "right" then
            label:SetPoint("RIGHT", healthBar, "RIGHT", -4, 0)
        else
            label:SetPoint("RIGHT", healthBar, "LEFT", -6, 0)
        end
    end
    label:SetShown(settings.showLabel)
end

-- The label of a cast: "Frostbolt 430", "Frostbolt 410-450", "Frostbolt 24%" of the target's
-- maximum health, or "Frostbolt 4.3/mana" (damage per point of the spell's resource cost, higher is
-- better). maxHealth may be secret in combat; then the percent mode falls back to damage.
function ns.SpellCost(spellID)
    if type(BIT.SpellCost) == "function" then return BIT.SpellCost(spellID) end
end

local function labelText(state, maxHealth)
    local name = state.name or "Cast"
    local value = math.floor((state.value or 0) + 0.5)
    if settings.labelMode == "range" then
        return string.format("%s %d-%d", name, math.floor((state.min or 0) + 0.5), math.floor((state.max or 0) + 0.5))
    end
    if settings.labelMode == "percent" then
        local readable = number(maxHealth)
        if readable and readable > 0 then
            return string.format("%s %.0f%%", name, math.min(999, (state.value or 0) / readable * 100))
        end
    end
    if settings.labelMode == "percost" then
        local cost, powerType = number(state.cost), state.costType
        if not cost then cost, powerType = ns.SpellCost(state.spellID) end
        if cost and cost > 0 then
            local rate = (state.value or 0) / cost
            local text = rate >= 10 and string.format("%.0f", rate) or string.format("%.1f", rate)
            return string.format("%s %s/%s", name, text, BIT.PowerWord(powerType))
        end
    end
    return string.format("%s %d", name, value)
end

-- Stored on ns._fx to keep top-level locals well below Lua 5.1's 200-local limit.
ns._fx = {
    target = { _clipAlpha = 1 },
    lastFlashAt = -math.huge,
    hasPending = false,
    speeds = {
        fx_flames   = {  0.14, -0.05 },
        fx_caustics = {  0.10,  0.03 },
        fx_nebula   = {  0.09,  0.02 },
        fx_blood    = {  0.11,  0.02 },
        fx_frost    = {  0.045, 0.015 },
        fx_cracks   = {  0.04,  0.01 },
        stripes     = {  0.18,  0.00 },
    },
}

function ns._fx.hasNativeSmooth()
    local interp = Enum and Enum.StatusBarInterpolation
    return interp ~= nil and interp.ExponentialEaseOut ~= nil
end

function ns._fx.setSmoothVal(bar, value, immediate)
    local interp = Enum and Enum.StatusBarInterpolation
    if interp and interp.ExponentialEaseOut then
        if immediate then
            if interp.Immediate ~= nil then bar:SetValue(value, interp.Immediate) else bar:SetValue(value) end
        else
            bar:SetValue(value, interp.ExponentialEaseOut)
        end
    else
        bar:SetValue(value)
    end
end

function ns._fx.flushReveal(st, bar, clip, holder)
    if st._revealPending then
        st._revealPending = false
        st._easeActive = false
        st._clipAlpha = 1
        clip:SetAlpha(1)
        if st._targetDamage ~= nil then
            ns._fx.setSmoothVal(bar, st._targetDamage, true)
            st._shownDamage = st._targetDamage
        end
        if holder and holder.scrollFx and type(holder.scrollFx.Wake) == "function" then
            holder.scrollFx:Wake()
        end
    end
end

function ns._fx.setMarkerDamage(st, bar, clip, damage, showOn, isPreview)
    local bfx = BIT.BarFX
    local clipShown = read(clip.IsShown, clip) == true
    local wasFading = bfx and type(bfx.IsFading) == "function" and bfx.IsFading(clip) or false
    local wasShown = clipShown and (st._castShown == true or wasFading)
    if bfx and type(bfx.CancelFade) == "function" then bfx.CancelFade(clip) end
    if wasFading then st._clipAlpha = 1; clip:SetAlpha(1) end
    st._fadeScroll = nil
    if not showOn then
        st._castShown, st._revealPending, st._easeActive = false, false, false
        st._targetDamage, st._shownDamage = 0, 0
        if st._clipAlpha ~= 1 then st._clipAlpha = 1; clip:SetAlpha(1) end
        ns._fx.setSmoothVal(bar, 0, true)
        return
    end
    st._castShown = true
    st._targetDamage = damage
    if isPreview or not bfx then
        st._revealPending, st._easeActive = false, false
        st._shownDamage = damage
        if st._clipAlpha ~= 1 then st._clipAlpha = 1; clip:SetAlpha(1) end
        ns._fx.setSmoothVal(bar, damage, true)
        return
    end
    local native = ns._fx.hasNativeSmooth()
    if not wasShown then
        st._revealPending = true
        st._clipAlpha = 0
        clip:SetAlpha(0)
        st._shownDamage = 0
        ns._fx.setSmoothVal(bar, 0, true)
        st._easeActive = not native
        ns._fx.hasPending = true
    elseif not st._revealPending then
        if st._clipAlpha ~= 1 then st._clipAlpha = 1; clip:SetAlpha(1) end
        if native then
            st._easeActive = false
            st._shownDamage = damage
            ns._fx.setSmoothVal(bar, damage, false)
        elseif type(bfx.Ease) == "function" and type(damage) == "number" then
            if st._shownDamage ~= damage then
                st._easeActive = true
                ns._fx.hasPending = true
            end
        else
            st._easeActive = false
            st._shownDamage = damage
            bar:SetValue(damage)
        end
    end
end

function ns._fx.stepOne(st, bar, clip, dt, holder)
    local active = false
    if st._fadeScroll then
        if BIT.BarFX and type(BIT.BarFX.IsFading) == "function" and BIT.BarFX.IsFading(clip) then
            active = true
        else
            st._fadeScroll:SetEnabled(false)
            st._fadeScroll = nil
        end
    end
    if not st._castShown then return active end
    if st._revealPending then
        st._revealPending = false
        st._clipAlpha = 1
        clip:SetAlpha(1)
        local target = st._targetDamage or 0
        if ns._fx.hasNativeSmooth() then
            st._easeActive = false
            st._shownDamage = target
            ns._fx.setSmoothVal(bar, target, false)
        elseif BIT.BarFX and type(BIT.BarFX.Ease) == "function" and type(target) == "number" then
            st._easeActive = true
        else
            st._easeActive = false
            st._shownDamage = target
            bar:SetValue(target)
        end
        if holder and holder.scrollFx and type(holder.scrollFx.Wake) == "function" then
            holder.scrollFx:Wake()
        end
    end
    if st._easeActive then
        -- Cap Classic-Era Lua easing fallback to 60 Hz so high-FPS monitors don't spam SetValue every frame.
        local acc = (st._easeAcc or 0) + (dt or 0)
        if acc < (1 / 60) then
            st._easeAcc = acc
            return true
        end
        st._easeAcc = 0
        local target = st._targetDamage or 0
        if BIT.BarFX and type(BIT.BarFX.Ease) == "function" and type(target) == "number" then
            local cur = BIT.BarFX.Ease(st._shownDamage or 0, target, acc, 14)
            st._shownDamage = cur
            bar:SetValue(cur)
            if cur ~= target then
                active = true
            else
                st._easeActive = false
            end
        else
            st._easeActive = false
            st._shownDamage = target
            bar:SetValue(target)
        end
    else
        st._easeAcc = 0
    end
    return active
end

function ns._fx.hideClip(st, bar, clip, holder, fillTexture, immediate, isPreview)
    st._castShown = false
    st._easeActive = false
    local bfx = BIT.BarFX
    if not immediate and not isPreview and bfx and type(bfx.FadeOut) == "function"
        and read(clip.IsShown, clip) == true then
        ns._fx.flushReveal(st, bar, clip, holder)
        if holder and holder.scrollFx and holder.scrollFx.enabled then
            st._fadeScroll = holder.scrollFx
            ns._fx.hasPending = true
        end
        bfx.FadeOut(clip, 0.2)
        return true
    end
    st._revealPending = false
    st._fadeScroll = nil
    st._clipAlpha = 1
    if bfx and type(bfx.CancelFade) == "function" then bfx.CancelFade(clip) end
    clip:SetAlpha(1)
    bar:Hide()
    clip:Hide()
    if BIT.LiquidFX then BIT.LiquidFX.Drop(holder) end
    if holder and holder.scrollFx then holder.scrollFx:SetEnabled(false) end
    if fillTexture and fillTexture._scrollMuted then
        fillTexture._scrollMuted = false
        -- paintDamage carries opacity in vertex alpha (SetVertexColor); region alpha stays 1.
        -- Keep fillTexture.uptPaint intact so cached style passes never fall back to WHITE8X8.
        fillTexture:SetAlpha(1)
    end
    return false
end

-- The cast as a liquid of its school, its front on the health bar's moving edge. A finisher preview keeps its pattern:
-- nothing is being cast yet. True when it is drawn.
ns._fx.liquidOpts = {}
function ns._fx.syncLiquid(holder, fillTexture, parentClip, layerHost, spanTex, maskBar, markerBar, state, on)
    local LiquidFX = BIT.LiquidFX
    if not LiquidFX then return false end
    local vertical, reversed = false, true
    if BIT.BarFX then vertical, reversed = BIT.BarFX.BarAxis(markerBar) end
    if not on or not state or state.preview == true or vertical or not LiquidFX.On() then
        LiquidFX.Drop(holder)
        return false
    end
    local isPlate = maskBar == nil
    local colorId = isPlate and settings.plateFillColor or settings.fillColor
    local opacity = isPlate and settings.plateFillOpacity or settings.fillOpacity
    local school = SCHOOL_MASKS[state.school] or number(state.school) or 0
    local o = ns._fx.liquidOpts
    local r, g, b, a = resolveFxColor(colorId, opacity, state)
    local rgb = r and { r, g, b } or nil
    if colorId ~= "school" then
        o.theme = LiquidFX.Theme(school, rgb, false)
    elseif ns._isLightningSpell(state) then
        o.theme = LiquidFX.Theme(school, rgb, false, "netherstorm")
    else
        o.theme = LiquidFX.SchoolTheme(school, rgb, false)
    end
    o.parent, o.layer, o.level, o.size, o.span, o.mute = parentClip, layerHost, 1, markerBar, spanTex, fillTexture
    o.front, o.alpha, o.maskBar, o.low = reversed and "RIGHT" or "LEFT", a or 0.75, maskBar, isPlate
    return LiquidFX.Sync(holder, "cast", o)
end

-- A liquid has sparks of its own: of the particles it keeps the school's icon (skull, flame, snowflake).
function ns._fx.iconsOnLiquid(holder, part, styleKey, spanTex)
    if BIT.LiquidFX and BIT.LiquidFX.Has(holder) then
        part:SetIcon(styleKey, spanTex)
    else
        part:ClearIcons()
    end
end

function ns._fx.syncScroll(holder, fillTexture, parentClip, layerHost, spanTex, barHost, maskBar, markerBar, state, on)
    if ns._fx.syncLiquid(holder, fillTexture, parentClip, layerHost, spanTex, maskBar, markerBar, state, on) then
        fillTexture._scrollMuted = false -- the liquid keeps the flat fill hidden now
        if holder.scrollFx then holder.scrollFx:SetEnabled(false) end
        return
    end
    local kind = (state and state.preview == true and "finisher")
        or (state and state.channel == true and "channel") or "cast"
    local texId = settings and settings[kind .. "Texture"]
    local isScrollTex = type(texId) == "string" and (texId:sub(1, 3) == "fx_" or texId == "stripes")
    local want = on and isScrollTex and barHost ~= nil
        and BIT.BarFX ~= nil and type(BIT.BarFX.AttachScroll) == "function"
        and not (BIT.GlobalReducedMotion and BIT.GlobalReducedMotion())
    if not want then
        if fillTexture and fillTexture._scrollMuted then
            fillTexture._scrollMuted = false
            fillTexture:SetAlpha(1)
        end
        if holder and holder.scrollFx then holder.scrollFx:SetEnabled(false) end
        return
    end
    local up = fillTexture and fillTexture.uptPaint
    local path, raw, r, g, b, a
    if up then
        path = up[1] or WHITE
        raw = up[4] or false
        r = raw and 1 or (up[5] or 1)
        g = raw and 1 or (up[6] or 1)
        b = raw and 1 or (up[7] or 1)
        a = up[8] or ((settings.fillOpacity or 75) / 100)
    else
        local entry = BIT.Looks and BIT.Looks.Texture(texId) or nil
        path = entry and entry.path or WHITE
        raw = entry and entry.raw and true or false
        local isPlate = maskBar == nil
        local fr, fg, fb, fa = resolveFxColor(
            isPlate and settings.plateFillColor or settings.fillColor,
            isPlate and settings.plateFillOpacity or settings.fillOpacity,
            state)
        r = raw and 1 or (fr or 1)
        g = raw and 1 or (fg or 1)
        b = raw and 1 or (fb or 1)
        a = fa or (((isPlate and settings.plateFillOpacity or settings.fillOpacity) or 75) / 100)
    end
    local _, rev = BIT.BarFX.BarAxis(markerBar)
    local sp = ns._fx.speeds[texId]
    local su = (sp and sp[1] or 0.10) * (rev and -1 or 1)
    local sv = sp and sp[2] or 0.02
    if not holder.scrollFx then
        local okS, sc = pcall(BIT.BarFX.AttachScroll, parentClip, spanTex, path, {
            layerHost = layerHost, barHost = barHost, maskBar = maskBar,
            blend = "BLEND", parallax = (maskBar ~= nil), speedU = su, speedV = sv, levelOffset = 1,
        })
        if okS then holder.scrollFx = sc end
    end
    local sc = holder.scrollFx
    if sc then
        sc:SetHost(parentClip, layerHost, barHost)
        sc:SetSpan(spanTex, barHost)
        if maskBar ~= nil then sc:SetMask(maskBar) end
        sc:SetTexture(path)
        sc:SetSpeed(su, sv)
        sc:SetColor(r, g, b, a)
        sc:SetEnabled(true)
        if fillTexture and not fillTexture._scrollMuted then
            fillTexture._scrollMuted = true
            fillTexture:SetAlpha(0)
        end
    end
end

function ns._fx.checkKillPop(window, wantShown, lethal, hasReadableHealth, isPreview)
    if not window then return end
    if not wantShown then
        window._wasLethal = false
        return
    end
    local nowLethal = hasReadableHealth and (lethal == true)
    if nowLethal and not window._wasLethal then
        window._wasLethal = true
        if not isPreview and BIT.BarFX and type(BIT.BarFX.PopIn) == "function"
            and not (BIT.GlobalReducedMotion and BIT.GlobalReducedMotion()) then
            BIT.BarFX.PopIn(window)
        end
    elseif not nowLethal then
        window._wasLethal = false
    end
end

local function playFlash()
    if settings and settings.showMarker then
        local now = GetTime()
        if now - ns._fx.lastFlashAt < 0.12 then return end
        ns._fx.lastFlashAt = now
        ns._fx.flushReveal(ns._fx.target, marker, markerClip, ns._barFX)
        local bfx = ns._barFX
        flashAnim:Stop()
        if BIT.LiquidFX and BIT.LiquidFX.Has(bfx) then
            BIT.LiquidFX.Splash(bfx, 0.8)
        else
            flashAnim:Play()
        end
        if bfx then
            if bfx.particles and (bfx.particles.enabled or ns._displayShown) then
                bfx.particles.oneShotUntil = math.max(bfx.particles.oneShotUntil or 0, 0.7)
                bfx.particles:Burst(7, 1.15)
            end
            if bfx.scrollFx and bfx.scrollFx.enabled then
                bfx.scrollFx:AddEnergy(0.5)
            end
        end
        ns._fx.burstOtherSurfaces()
        if ns._wakeDriver then ns._wakeDriver() end
    end
end
ns.playFlash = playFlash

function ns._syncBarFX(state)
    if not settings then return end
    local on = settings.showMarker == true
    local isPrev = previewHost ~= nil or previewState ~= nil
    if BIT.TextOverlay and healthBar then
        if on then
            BIT.TextOverlay.Hold(healthBar, "cast", lastStrata, lastLevel and math.min(lastLevel + 8, 9998) or ((read(fillLayer.GetFrameLevel, fillLayer) or 0) + 5))
        else
            BIT.TextOverlay.Release(healthBar, "cast")
        end
    end
    if not BIT.BarFX then return end
    local bfx = ns._barFX
    if not bfx then bfx = {}; ns._barFX = bfx end
    ns._fx.syncScroll(bfx, fillTex, markerClip, markerClip, span, healthBar, healthBar, marker, state, on)
    local wantPart = on and settings.particlesFx == true
    if not wantPart then
        if bfx.particles then bfx.particles:SetEnabled(false) end
        return
    end
    local vert, rev = BIT.BarFX.BarAxis(marker)
    local r, g, b = resolveFxColor(settings.fillColor, settings.fillOpacity, state)
    local dir = BIT.BarFX.Direction(vert, rev)
    local styleKey = ns._isLightningSpell(state) and "lightning"
        or BIT.BarFX.SchoolKey(state and state.school or nil, false, true)
    local visHost = (not isPrev) and healthBar or nil
    if not bfx.particles then
        -- Parent to UIParent (never hidden when labelLayer hides!) so landed oneShotUntil sparks survive cast end;
        -- sits at marker (+2) + 6 = +8: strictly above labelLayer (+7) and below killWindow (+9).
        bfx.particles = BIT.BarFX.AttachParticles(UIParent, { layerHost = marker, barHost = healthBar, visibilityHost = visHost, anchorTex = span, direction = dir, levelOffset = 6, preview = previewHost ~= nil, priority = 3 })
    end
    bfx.particles.preview = (previewHost ~= nil)
    if bfx.particles.SetPriority then bfx.particles:SetPriority(3) end
    bfx.particles:SetHost(UIParent, marker, healthBar, visHost)
    bfx.particles:SetAnchor(span, dir)
    bfx.particles:SetStyle(styleKey, r, g, b, 1)
    ns._fx.iconsOnLiquid(bfx, bfx.particles, styleKey, span)
    bfx.particles:SetEnabled(true)
end

ns._displayShown = true
local function hideAll(immediate)
    if not ns._displayShown then
        if immediate then
            ns._fx.hideClip(ns._fx.target, marker, markerClip, ns._barFX, fillTex, true, true)
            local bfx = ns._barFX
            if bfx and bfx.particles and bfx.particles.Stop then bfx.particles:Stop() end
        end
        return
    end
    ns._displayShown = false
    labelLayer:Hide()
    killWindow:Hide()
    killWindow._wasLethal = false
    if BIT.TextOverlay and healthBar then BIT.TextOverlay.Release(healthBar, "cast") end
    local isPrev = previewHost ~= nil or previewState ~= nil
    local bfx = ns._barFX
    if bfx and bfx.particles then
        if (immediate or isPrev) and bfx.particles.Stop then
            bfx.particles:Stop()
        else
            bfx.particles:SetEnabled(false)
        end
    end
    ns._fx.hideClip(ns._fx.target, marker, markerClip, bfx, fillTex, immediate, isPrev)
end

-- Draws one marker. damage may be plain (preview); maxHealth and health may be secret: they only
-- ever go into StatusBar min/max, never into Lua math. The kill icon compares the LOWEST end of
-- the range (a lethal cue must not lie: only damage the spell is certain to reach counts).
ns._drawState = {}
local function drawMarker(damage, maxHealth, health, state)
    local killValue = number(state.min) or damage
    if not layoutDamage(marker, markerClip, healthBar) then
        hideAll(true)
        return false
    end
    local isPrev = previewHost ~= nil or previewState ~= nil
    marker:SetMinMaxValues(0, maxHealth)
    ns._fx.setMarkerDamage(ns._fx.target, marker, markerClip, damage, settings.showMarker, isPrev)
    local dotLethal = state and state.dotLethal
    if dotLethal == nil and not previewState and BIT.Plate and type(BIT.Plate.DotKillDamage) == "function" then
        dotLethal = BIT.Plate.DotKillDamage("target", false)
    end
    local lethal, hasReadable = setKillValue(killBar, health, killValue, killWindow, killIcon, dotLethal or 0)
    applyAppearance(state)
    ns._displayShown = true
    markerClip:SetShown(settings.showMarker)
    marker:SetShown(settings.showMarker)
    labelLayer:SetShown(settings.showMarker)
    local wantKill = settings.showKillIcon and state.kill ~= false
    killWindow:SetShown(wantKill)
    ns._fx.checkKillPop(killWindow, wantKill, lethal, hasReadable, isPrev)
    ns._syncBarFX(state)
    if settings.showLabel then
        local text = labelText(state, maxHealth)
        if text ~= ns._lastLabelText then
            ns._lastLabelText = text
            label:SetText(text)
        end
    end
    return true
end

-- The target frame's health bar is the host; the preview host replaces it while its window is
-- open out of combat. Returns true when the marker shows.
local function updateMarker(now)
    if previewState then
        local state = previewState
        if not settings.showTargetFrame or not state.value or state.value <= 0
            or (state.health or 1) <= 0 then return hideAll(true) end
        updateLayering(now)
        local maxHealth = number(state.maxHealth) or math.max(state.health, 0.01)
        return drawMarker(state.value, maxHealth, math.max(state.health, 0.01), state)
    end
    local cast = shownCast()
    if not cast or not settings.showTargetFrame
        or not unitMatchesKey("target", cast.key) or not hostileTarget("target") then
        hideAll()
        return false
    end
    if BIT.Frames and BIT.Frames.CoveredByWorldMap
        and BIT.Frames.CoveredByWorldMap(targetHost or healthBar or TargetFrame, lastStrata) then
        hideAll(true)
        return false
    end
    if cast.landedAt then
        local prediction = cast.prediction
        local st = ns._drawState
        st.name, st.min, st.max, st.value = cast.name, prediction.min, prediction.max, prediction.value
        st.school, st.spellID, st.channel, st.preview, st.dotLethal, st.kill = cast.view.school, cast.spellID, nil, nil, nil, nil
        return drawMarker(prediction.value, UnitHealthMax("target"), UnitHealth("target"), st)
    end
    if read(UnitExists, "target") ~= true or targetIsDead() then
        hideAll()
        return false
    end
    if not healthBar then attach() end
    if not healthBar and not previewHost then
        hideAll(true)
        return false
    end
    local prevStrata = lastStrata
    updateLayering(now)
    if lastStrata ~= prevStrata and BIT.Frames and BIT.Frames.CoveredByWorldMap
        and BIT.Frames.CoveredByWorldMap(targetHost or healthBar or TargetFrame, lastStrata) then
        hideAll(true)
        return false
    end
    local prediction = cast.prediction
    local st = ns._drawState
    st.name, st.min, st.max, st.value = cast.name, prediction.min, prediction.max, prediction.value
    st.school, st.channel, st.preview, st.spellID, st.dotLethal, st.kill = cast.view.school, cast.channel, cast.preview, cast.spellID, nil, nil
    return drawMarker(prediction.value, UnitHealthMax("target"), UnitHealth("target"), st)
end

---------------------------------------------------------------------------------------------
-- Other unit frames: focus and group frames can show the same prediction when they represent
-- the cast's recipient. They own independent overlays so duplicate frames can be visible too.
---------------------------------------------------------------------------------------------

local frameWidgets = setmetatable({}, { __mode = "k" })
local function targetKnownDead(unit)
    return read(UnitIsDeadOrGhost, unit) == true
end

local function frameHealthBar(frame)
    if type(frame) ~= "table" then return nil end
    local container = frame.HealthBarContainer
    local bar = type(container) == "table" and container.HealthBar
    if type(bar) ~= "table" then bar = frame.HealthBar end
    if type(bar) ~= "table" then bar = frame.healthBar end
    if type(bar) ~= "table" then bar = frame.healthbar end
    return type(bar) == "table" and bar or nil
end

local function frameUnit(frame)
    if type(frame) ~= "table" then return nil end
    local unit = frame.displayedUnit
    if unit == nil then unit = frame.unit end
    return not isSecret(unit) and type(unit) == "string" and unit or nil
end

function ns._collectPoolEntry(out, candidate, unit)
    if type(candidate) ~= "table" then return end
    unit = unit or frameUnit(candidate)
    local bar = frameHealthBar(candidate)
    if unit and bar and (unit:match("^party%d+$") or unit:match("^raid%d+$")) then
        out[#out + 1] = { unit = unit, bar = bar, host = candidate }
    end
end

local function collectPool(pool, out)
    if type(pool) ~= "table" then return end
    if type(pool.EnumerateActive) == "function" then
        local ok, iter, state, seed = pcall(pool.EnumerateActive, pool)
        if ok and type(iter) == "function" then
            local guard = 0
            for candidate in iter, state, seed do
                guard = guard + 1
                if guard > 400 then break end
                ns._collectPoolEntry(out, candidate)
            end
        end
    end
    for _, key in ipairs({ "memberUnitFrames", "activeObjects", "flowFrames" }) do
        local objects = pool[key]
        if type(objects) == "table" then
            for k, v in pairs(objects) do
                local unit = type(v) == "table" and frameUnit(v)
                if unit then ns._collectPoolEntry(out, v, unit) else ns._collectPoolEntry(out, k) end
            end
        end
    end
end

ns._frameOverlayCache = {}
ns._frameOverlayCacheAt = nil
local function collectFrameOverlays(now)
    now = now or GetTime()
    if ns._frameOverlayCacheAt and now - ns._frameOverlayCacheAt < 1.5 then
        return ns._frameOverlayCache
    end
    ns._frameOverlayCacheAt = now
    local out = ns._frameOverlayCache
    for i = #out, 1, -1 do out[i] = nil end
    local host, bar, portrait
    if BIT.Plate and BIT.Plate.UnitFrame then
        host, bar, portrait = BIT.Plate.UnitFrame("focus")
    else
        host, bar, portrait = FocusFrame, FocusFrameHealthBar, FocusFramePortrait
    end
    if bar then out[#out + 1] = { unit = "focus", bar = bar, host = host or FocusFrame, portrait = portrait } end

    for i = 1, 4 do
        local frame = _G["PartyMemberFrame" .. i]
        local partyBar = frameHealthBar(frame) or _G["PartyMemberFrame" .. i .. "HealthBar"]
        if partyBar then
            out[#out + 1] = { unit = "party" .. i, bar = partyBar, host = frame or partyBar }
        end
    end
    local pf = _G.PartyFrame
    if type(pf) == "table" then
        collectPool(pf.PartyMemberFramePool, out)
        for i = 1, 4 do
            local m = pf["MemberFrame" .. i]
            if type(m) == "table" and read(m.IsVisible, m) ~= false then ns._collectPoolEntry(out, m) end
        end
    end
    collectPool(_G.CompactPartyFrame, out)
    for i = 1, 5 do
        local f = _G["CompactPartyFrameMember" .. i]
        if type(f) == "table" and read(f.IsVisible, f) ~= false then ns._collectPoolEntry(out, f) end
    end
    collectPool(_G.CompactRaidFrameContainer, out)
    if type(_G.CompactRaidFrame1) == "table" then
        for i = 1, 40 do
            local f = _G["CompactRaidFrame" .. i]
            if type(f) == "table" and read(f.IsVisible, f) ~= false then ns._collectPoolEntry(out, f) end
        end
    end
    for g = 1, 8 do
        if type(_G["CompactRaidGroup" .. g]) == "table" or type(_G["CompactRaidGroup" .. g .. "Member1"]) == "table" then
            for i = 1, 5 do
                local f = _G["CompactRaidGroup" .. g .. "Member" .. i]
                if type(f) == "table" and read(f.IsVisible, f) ~= false then ns._collectPoolEntry(out, f) end
            end
        end
    end

    if BIT.Plate and BIT.Plate.CollectGroupFrames then
        for _, entry in ipairs(BIT.Plate.CollectGroupFrames()) do
            if entry.unit:match("^party%d+$") or entry.unit:match("^raid%d+$") then
                out[#out + 1] = entry
            end
        end
    end
    local seenBars, writeIdx = {}, 0
    for i = 1, #out do
        local entry = out[i]
        if entry.bar and not seenBars[entry.bar] then
            seenBars[entry.bar] = true
            writeIdx = writeIdx + 1
            out[writeIdx] = entry
        end
    end
    for i = #out, writeIdx + 1, -1 do out[i] = nil end
    return out
end

local function initBarOverlay(w, parent)
    w.clip = createOverlayFrame("Frame", nil, parent)
    w.clip:SetClipsChildren(true)
    w.marker = createOverlayFrame("StatusBar", nil, w.clip)
    w.marker:SetStatusBarTexture(WHITE)
    w.marker:SetStatusBarColor(0, 0, 0, 0)
    w.span = w.marker:GetStatusBarTexture()
    w.fill = w.marker:CreateTexture(nil, "ARTWORK")
    coverSpan(w.fill, w.span)
    w.outlineLayer = createOverlayFrame("Frame", nil, w.clip)
    w.outlineLayer:SetAllPoints(w.marker)
    w.edges = createSpanOutline(w.outlineLayer, w.span, 1, 7)
end

local function createFrameWidgets(bar)
    local w = { layerAt = -math.huge }
    initBarOverlay(w, UIParent)
    BIT.OwnOverlays = BIT.OwnOverlays or setmetatable({}, { __mode = "k" })
    BIT.OwnOverlays[w.clip] = true -- the layer scans of the unit frames leave our own mark out (see DoTInfo/Core.lua)
    w.labelLayer = createOverlayFrame("Frame", nil, UIParent)
    w.label = w.labelLayer:CreateFontString(nil, "OVERLAY")
    w.labelLayer:Hide()
    w.killWindow, w.killBar, w.killIcon = createKillIcon(UIParent)
    w.clip:Hide()
    w.killWindow:Hide()
    frameWidgets[bar] = w
    return w
end

local function keepFrameWidgetsAbove(w, host, now)
    if now - w.layerAt < 1 and w.layerHost == host then return end
    w.layerAt, w.layerHost = now, host
    local ok, strata, level, sawSecret = pcall(topLayerOf, host)
    if not ok or not strata then
        if host and host ~= UIParent and read(host.IsShown, host) == true then w.layerAt = now - 0.75 end
        return
    end
    if BIT.Frames and BIT.Frames.BlizzardFloor then
        strata, level = BIT.Frames.BlizzardFloor(host, strata, level)
    end
    if sawSecret then
        if (STRATA_RANK[strata] or 0) < STRATA_RANK.HIGH then strata = "HIGH" end
        level = math.min(level + 1000, 9980)
    end
    if strata ~= w.layerStrata or level ~= w.layerLevel or w.layerDirty then
        w.layerDirty = false
        w.layerStrata, w.layerLevel = strata, level
        local frames = w.layerFrames
        local offsets = w.layerOffsets
        if not frames then
            -- Spacing keeps w.marker (+2), w.outlineLayer (+4), w.labelLayer (+5), and w.particlesFx (+6, below w.killWindow +7) separated.
            frames = { w.clip, w.marker, w.outlineLayer, w.labelLayer, w.killWindow, w.killBar }
            offsets = { 1, 2, 4, 5, 7, 8 }
            w.layerFrames = frames
            w.layerOffsets = offsets
        end
        for i = 1, #frames do
            local f = frames[i]
            f:SetFrameStrata(strata)
            f:SetFrameLevel(math.min(level + offsets[i], 9999))
        end
    end
end

local function hideFrameWidgets(w, immediate)
    if w.hidden then
        if immediate then
            ns._fx.hideClip(w, w.marker, w.clip, w, w.fill, true, true)
            if w.particlesFx and w.particlesFx.Stop then w.particlesFx:Stop() end
        end
        return
    end
    w.hidden = true
    w.labelLayer:Hide()
    w.killWindow:Hide()
    w.killWindow._wasLethal = false
    if BIT.TextOverlay and w._textBar then BIT.TextOverlay.Release(w._textBar, "cast_focus"); w._textBar = nil end
    if w.particlesFx then
        if immediate and w.particlesFx.Stop then w.particlesFx:Stop() else w.particlesFx:SetEnabled(false) end
    end
    ns._fx.hideClip(w, w.marker, w.clip, w, w.fill, immediate, false)
end

local function syncFocusCastFX(w, unit, bar, state)
    if not settings then return end
    local allow = unit == "focus" and settings.showMarker == true
    if BIT.TextOverlay and bar then
        if allow then
            w._textBar = bar
            BIT.TextOverlay.Hold(bar, "cast_focus", w.layerStrata, w.layerLevel and math.min(w.layerLevel + 6, 9998) or ((read(w.marker.GetFrameLevel, w.marker) or 0) + 4))
        else
            BIT.TextOverlay.Release(bar, "cast_focus")
            w._textBar = nil
        end
    end
    if not BIT.BarFX then return end
    ns._fx.syncScroll(w, w.fill, w.clip, w.marker, w.span, bar, bar, w.marker, state, allow)
    local wantPart = allow and settings.particlesFx == true
    if not wantPart then
        if w.particlesFx then w.particlesFx:SetEnabled(false) end
        return
    end
    local vert, rev = BIT.BarFX.BarAxis(w.marker)
    local r, g, b = resolveFxColor(settings.fillColor, settings.fillOpacity, state)
    local dir = BIT.BarFX.Direction(vert, rev)
    local styleKey = ns._isLightningSpell(state) and "lightning"
        or BIT.BarFX.SchoolKey(state and state.school or nil, false, true)
    if not w.particlesFx then
        -- Parent to non-protected UIParent (never protected FocusFrame bar, which throws in combat);
        -- layerHost = w.marker (+2) + 4 = +6 sits strictly above labelLayer (+5) and below killWindow (+7).
        local okP, part = pcall(BIT.BarFX.AttachParticles, UIParent, { layerHost = w.marker, barHost = bar, visibilityHost = bar, anchorTex = w.span, direction = dir, poolSize = 10, levelOffset = 4, priority = 3 })
        if okP then w.particlesFx = part end
    end
    if w.particlesFx then
        if w.particlesFx.SetPriority then w.particlesFx:SetPriority(3) end
        w.particlesFx:SetHost(UIParent, w.marker, bar, bar)
        w.particlesFx:SetAnchor(w.span, dir)
        w.particlesFx:SetStyle(styleKey, r, g, b, 1)
        ns._fx.iconsOnLiquid(w, w.particlesFx, styleKey, w.span)
        w.particlesFx:SetEnabled(true)
    end
end

ns._frameState = {}
local function drawFrameWidgets(w, entry, now)
    local unit, bar = entry.unit, entry.bar
    local cast = shownCast()
    local prediction = cast.prediction
    local state = ns._frameState
    state.name, state.min, state.max, state.value = cast.name, prediction.min, prediction.max, prediction.value
    state.school, state.channel, state.preview, state.spellID = cast.view.school, cast.channel, cast.preview, cast.spellID
    -- Hung on the bar itself, as the target marker is: a mark hung on the screen did not draw on the Forever client's unit
    -- frames. A bar cannot be reparented to in combat; the mark then waits on the screen for the end of it.
    if not (type(InCombatLockdown) == "function" and InCombatLockdown()) then
        local okParent, parent = pcall(w.clip.GetParent, w.clip)
        if okParent and parent ~= bar and pcall(w.clip.SetParent, w.clip, bar) then
            w.marker._geoHost = nil
            w.layerDirty = true
        end
    end
    if not layoutDamage(w.marker, w.clip, bar) then hideFrameWidgets(w, true); return end
    local barMask = BIT.UI and BIT.UI.BarMask
    if barMask and w.maskedBar ~= bar then
        w.maskedBar = bar
        barMask.Apply(w.fill, bar, true)
    end
    local prevStrata = w.layerStrata
    keepFrameWidgetsAbove(w, entry.host or bar, now)
    if w.layerStrata ~= prevStrata and BIT.Frames and BIT.Frames.CoveredByWorldMap
        and BIT.Frames.CoveredByWorldMap(entry.host or bar, w.layerStrata) then
        hideFrameWidgets(w, true)
        return
    end
    w.hidden = false
    local maxHP = UnitHealthMax(unit)
    w.marker:SetMinMaxValues(0, maxHP)
    ns._fx.setMarkerDamage(w, w.marker, w.clip, prediction.value, settings.showMarker, false)
    paintDamage(w.fill, settings.fillColor, settings.fillOpacity, state)
    local outlineOn = settings.outlineStyle ~= "none"
    local r, g, b, a = colorOf(settings.outlineColor, settings.outlineOpacity)
    if w.outR ~= r or w.outG ~= g or w.outB ~= b or w.outA ~= a or w.outOn ~= outlineOn then
        w.outR, w.outG, w.outB, w.outA, w.outOn = r, g, b, a, outlineOn
        for i = 1, #w.edges do
            local edgeTexture = w.edges[i]
            edgeTexture:SetVertexColor(r, g, b, a)
            edgeTexture:SetShown(outlineOn)
        end
    end
    w.clip:SetShown(settings.showMarker)
    w.marker:SetShown(settings.showMarker)
    if w.labelBar ~= bar or w.labelPos ~= settings.labelPosition
        or w.labelSize ~= settings.labelSize or w.labelColor ~= settings.labelColor then
        w.labelBar, w.labelPos = bar, settings.labelPosition
        w.labelSize, w.labelColor = settings.labelSize, settings.labelColor
        w.labelLayer:ClearAllPoints()
        w.labelLayer:SetAllPoints(bar)
        w.label:ClearAllPoints()
        w.label:SetFont(labelFontPath(), settings.labelSize, "OUTLINE")
        w.label:SetTextColor(colorOf(settings.labelColor))
        if settings.labelPosition == "center" then
            w.label:SetPoint("CENTER", bar, "CENTER")
        elseif settings.labelPosition == "right" then
            w.label:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
        else
            w.label:SetPoint("RIGHT", bar, "LEFT", -6, 0)
        end
    end
    if settings.showLabel then
        local text = labelText(state, maxHP)
        if text ~= w.lastLabelText then
            w.lastLabelText = text
            w.label:SetText(text)
        end
    end
    w.labelLayer:SetShown(settings.showMarker and settings.showLabel)

    local portraitAnchor = entry.portrait or entry.host
    if w.killBarRef ~= bar or w.killAnchor ~= portraitAnchor
        or w.killPos ~= settings.killIconPosition
        or w.killOX ~= settings.killIconOffsetX or w.killOY ~= settings.killIconOffsetY then
        w.killBarRef, w.killAnchor = bar, portraitAnchor
        w.killPos, w.killOX, w.killOY = settings.killIconPosition, settings.killIconOffsetX, settings.killIconOffsetY
        positionFrameKill(w.killWindow, bar, portraitAnchor)
    end
    local iconPath = (settings.showKillSpellIcon and spellTexture(cast.spellID)) or findById(KILL_ICONS, settings.killIcon).path
    if w.killIconPath ~= iconPath then
        w.killIconPath = iconPath
        w.killIcon:SetTexture(iconPath)
    end
    local size = settings.killIconSize
    if w.killSize ~= size then
        w.killSize = size
        w.killWindow:SetSize(size, size)
        w.killBar:SetSize(CFG.KILL_BAR_LENGTH, size)
        w.killIcon:SetSize(size, size)
    end
    local dotLethal = (unit == "focus" and BIT.Plate and type(BIT.Plate.DotKillDamage) == "function")
        and BIT.Plate.DotKillDamage(unit, false) or 0
    local lethal, hasReadable = setKillValue(w.killBar, UnitHealth(unit), number(state.min) or prediction.value, w.killWindow, w.killIcon, dotLethal)
    w.killWindow:SetShown(settings.showKillIcon)
    ns._fx.checkKillPop(w.killWindow, settings.showKillIcon, lethal, hasReadable, false)
    syncFocusCastFX(w, unit, bar, state)
end

ns._seenFrameBars = {}
ns._frameOverlaysShown = false
local function hideAllFrameOverlays(immediate)
    if not ns._frameOverlaysShown then
        if immediate then
            for _, w in pairs(frameWidgets) do hideFrameWidgets(w, true) end
        end
        return
    end
    ns._frameOverlaysShown = false
    for _, w in pairs(frameWidgets) do hideFrameWidgets(w, immediate) end
end

local function refreshFrameOverlays(now, recipient)
    if not settings.showFocusFrame and not settings.showPartyFrames and not settings.showRaidFrames then
        return hideAllFrameOverlays(true)
    end
    if previewHost or previewState then
        return hideAllFrameOverlays(true)
    end
    if not shownCast() or not recipient or targetKnownDead(recipient) then
        return hideAllFrameOverlays(false)
    end
    local seen = ns._seenFrameBars
    for k in pairs(seen) do seen[k] = nil end
    local anyShown = false
    local entries = collectFrameOverlays(now)
    for i = 1, #entries do
        local entry = entries[i]
        local unit = entry.unit
        local enabled = unit == "focus" and settings.showFocusFrame
            or unit:match("^raid%d+$") and settings.showRaidFrames
            or unit:match("^party%d+$") and settings.showPartyFrames
        if enabled and (not entry.host or read(entry.host.IsVisible, entry.host) ~= false)
            and read(UnitIsUnit, unit, recipient) == true
            and not (BIT.Frames and BIT.Frames.CoveredByWorldMap
                and BIT.Frames.CoveredByWorldMap(entry.host or entry.bar, frameWidgets[entry.bar] and frameWidgets[entry.bar].layerStrata)) then
            local w = frameWidgets[entry.bar] or createFrameWidgets(entry.bar)
            seen[entry.bar] = true
            anyShown = true
            drawFrameWidgets(w, entry, now)
        end
    end
    for bar, w in pairs(frameWidgets) do
        if not seen[bar] then hideFrameWidgets(w) end
    end
    ns._frameOverlaysShown = anyShown
end

---------------------------------------------------------------------------------------------
-- Nameplates: the same marker, drawn on the target's own plate
---------------------------------------------------------------------------------------------

local widgetsByPlate = setmetatable({}, { __mode = "k" })

local function createPlateWidgets(plate, healthBar)
    local host = BIT.Plate.WidgetHost(plate)
    local w = { plate = plate, healthBar = healthBar, host = host, signature = nil, displayDamage = 0 }
    initBarOverlay(w, host)
    w.iconWindow, w.iconBar, w.icon = createKillIcon(host)
    w.marker:Hide()
    w.iconWindow:Hide()
    widgetsByPlate[plate] = w
    return w
end

local function applyPlateStyle(w, state)
    local s = settings
    local school = state and state.school
    local chan = state and state.channel
    local prev = state and state.preview
    local sid = state and state.spellID
    if w.signature ~= nil and w.fill.uptPaint ~= nil
        and w.stFillColor == s.plateFillColor and w.stFillOp == s.plateFillOpacity
        and w.stOutStyle == s.plateOutlineStyle and w.stOutColor == s.plateOutlineColor
        and w.stOutOp == s.plateOutlineOpacity and w.stMode == s.nameplateMode
        and w.stIconSize == s.plateIconSize and w.stIconPos == s.plateIconPosition
        and w.stOX == s.plateIconOffsetX and w.stOY == s.plateIconOffsetY
        and w.stCastTex == s.castTexture and w.stSpellIcon == s.showKillSpellIcon
        and w.stKillIcon == s.killIcon and w.stChanTex == s.channelTexture
        and w.stFinTex == s.finisherTexture and w.stFinColor == s.finisherColor
        and w.stFinOp == s.finisherOpacity
        and w.stSchool == school and w.stChan == chan and w.stPrev == prev and w.stSid == sid then
        return
    end
    w.signature = true
    w.stFillColor, w.stFillOp = s.plateFillColor, s.plateFillOpacity
    w.stOutStyle, w.stOutColor, w.stOutOp = s.plateOutlineStyle, s.plateOutlineColor, s.plateOutlineOpacity
    w.stMode = s.nameplateMode
    w.stIconSize, w.stIconPos = s.plateIconSize, s.plateIconPosition
    w.stOX, w.stOY = s.plateIconOffsetX, s.plateIconOffsetY
    w.stCastTex, w.stSpellIcon, w.stKillIcon = s.castTexture, s.showKillSpellIcon, s.killIcon
    w.stChanTex, w.stFinTex = s.channelTexture, s.finisherTexture
    w.stFinColor, w.stFinOp = s.finisherColor, s.finisherOpacity
    w.stSchool, w.stChan, w.stPrev, w.stSid = school, chan, prev, sid
    paintDamage(w.fill, settings.plateFillColor, settings.plateFillOpacity, state)
    local or_, og, ob, oa = colorOf(settings.plateOutlineColor, settings.plateOutlineOpacity)
    for _, texture in ipairs(w.edges) do
        texture:SetVertexColor(or_, og, ob, oa)
        texture:SetShown(settings.plateOutlineStyle ~= "none")
    end
    local size = settings.plateIconSize
    w.iconWindow:SetSize(size, size)
    w.iconBar:SetSize(CFG.KILL_BAR_LENGTH, size)
    w.icon:SetSize(size, size)
    w.icon:SetTexture((settings.showKillSpellIcon and spellTexture(state and state.spellID))
        or findById(KILL_ICONS, settings.killIcon).path)
    w.iconWindow:ClearAllPoints()
    local pos = settings.plateIconPosition
    local rightPad = (pos ~= "left" and pos ~= "above" and pos ~= "below"
        and BIT.Plate and type(BIT.Plate.RightEdgeOffset) == "function")
        and BIT.Plate.RightEdgeOffset(w.plate, w.healthBar) or 4
    anchorAroundBar(w.iconWindow, w.healthBar, pos, settings.plateIconOffsetX, settings.plateIconOffsetY, 4, 4, 4, rightPad)
end

local function hidePlateWidgets(w, immediate)
    w.displayDamage = 0
    w.iconWindow:Hide()
    w.iconWindow._wasLethal = false
    if BIT.TextOverlay and w.healthBar then BIT.TextOverlay.Release(w.healthBar, "cast") end
    local isPrev = (previewPlate ~= nil and w.plate == previewPlate.plate) or previewState ~= nil
    if w.particlesFx then
        if (immediate or isPrev) and w.particlesFx.Stop then
            w.particlesFx:Stop()
        else
            w.particlesFx:SetEnabled(false)
        end
    end
    ns._fx.hideClip(w, w.marker, w.clip, w, w.fill, immediate, isPrev)
end

function ns._syncPlateBarFX(w, state)
    if not settings then return end
    local on = settings.showMarker == true
    local isPrev = (previewPlate ~= nil and w.plate == previewPlate.plate)
    if BIT.TextOverlay and w.healthBar then
        if on then
            BIT.TextOverlay.Hold(w.healthBar, "cast", w.barStrata, math.min((w.barLevel or CFG.FALLBACK_PLATE_LEVEL) + 35, 9999), w.plate)
        else
            BIT.TextOverlay.Release(w.healthBar, "cast")
        end
    end
    if not BIT.BarFX then return end
    -- NO maskBar on nameplates so Platynator's edgeMask/scaled mask is never copied onto plate overlays.
    ns._fx.syncScroll(w, w.fill, w.clip, w.marker, w.span, w.healthBar, nil, w.marker, state, on)
    local wantPart = on and settings.particlesFx == true
    if not wantPart then
        if w.particlesFx then w.particlesFx:SetEnabled(false) end
        return
    end
    local vert, rev = BIT.BarFX.BarAxis(w.marker)
    local r, g, b = resolveFxColor(settings.plateFillColor, settings.plateFillOpacity, state)
    local dir = BIT.BarFX.Direction(vert, rev)
    local styleKey = ns._isLightningSpell(state) and "lightning"
        or BIT.BarFX.SchoolKey(state and state.school or nil, false, true)
    local visHost = (not isPrev) and w.healthBar or nil
    if not w.particlesFx then
        -- Parent to unclipped plate widget host; marker (+5) + 3 = +8 sits strictly above outline (+7) and below DoTInfo (+9).
        w.particlesFx = BIT.BarFX.AttachParticles(w.host, { layerHost = w.marker, barHost = w.healthBar, visibilityHost = visHost, anchorTex = w.span, direction = dir, poolSize = 10, levelOffset = 3, preview = isPrev, priority = 3 })
    end
    w.particlesFx.preview = isPrev
    if w.particlesFx.SetPriority then w.particlesFx:SetPriority(3) end
    w.particlesFx:SetHost(w.host, w.marker, w.healthBar, visHost)
    w.particlesFx:SetAnchor(w.span, dir)
    w.particlesFx:SetStyle(styleKey, r, g, b, 1)
    ns._fx.iconsOnLiquid(w, w.particlesFx, styleKey, w.span)
    w.particlesFx:SetEnabled(true)
end

-- Above the plate's health bar, in its strata, on every draw: the client re-levels plates while
-- they live (the target's, overlapping ones) and can otherwise cover a marker levelled once. The
-- level can be secret on Forever; then a fixed high level.
local function keepPlateAbove(w)
    local healthBar = w.healthBar
    local ok, level = pcall(healthBar.GetFrameLevel, healthBar)
    if not ok or isSecret(level) or type(level) ~= "number" then level = CFG.FALLBACK_PLATE_LEVEL end
    local okStrata, strata = pcall(healthBar.GetFrameStrata, healthBar)
    if not okStrata or isSecret(strata) or type(strata) ~= "string" then strata = nil end
    if level == w.barLevel and strata == w.barStrata then return end
    w.barLevel, w.barStrata = level, strata
    if strata then
        w.clip:SetFrameStrata(strata)
        w.marker:SetFrameStrata(strata)
        if w.outlineLayer then w.outlineLayer:SetFrameStrata(strata) end
        w.iconWindow:SetFrameStrata(strata)
        w.iconBar:SetFrameStrata(strata)
    end
    -- Unified plate ladder: CastPrediction bar (+4..+8: clip +4, marker +5, outline +7, particles +8),
    -- DoTInfo (+9..+18), HealPrediction (+19..+31), Execute (+32/+33), ShieldsInfo edge (+34/+35),
    -- CastPrediction kill icon (+36/+37), DoTInfo kill icon (+38/+39).
    w.clip:SetFrameLevel(math.min(level + 4, 9999))
    w.marker:SetFrameLevel(math.min(level + 5, 9999))
    if w.outlineLayer then w.outlineLayer:SetFrameLevel(math.min(level + 7, 9999)) end
    w.iconWindow:SetFrameLevel(math.min(level + 36, 9999))
    w.iconBar:SetFrameLevel(math.min(level + 37, 9999))
end

local function drawPlate(w, damage, maxHealth, health, state)
    keepPlateAbove(w)
    applyPlateStyle(w, state)
    if not layoutDamage(w.marker, w.clip, w.healthBar) then
        hidePlateWidgets(w, true)
        return false
    end
    local isPrev = (previewPlate ~= nil and w.plate == previewPlate.plate) or previewState ~= nil
    w.marker:SetMinMaxValues(0, maxHealth)
    ns._fx.setMarkerDamage(w, w.marker, w.clip, damage, settings.showMarker, isPrev)
    w.marker:SetShown(settings.showMarker)
    w.clip:SetShown(settings.showMarker)
    w.displayDamage = settings.showMarker and damage or 0
    ns._syncPlateBarFX(w, state)
    local minimum = number(state and state.min) or damage
    local dotLethal = state and state.dotLethal or 0
    local lethal, hasReadable = setKillValue(w.iconBar, health, minimum, w.iconWindow, w.icon, dotLethal)
    local allowKill = settings.showKillIcon and (not state or state.kill ~= false)
    local wantKillWin = settings.showMarker and allowKill and settings.nameplateMode == "markerIcon"
    w.iconBar:SetShown(allowKill)
    w.iconWindow:SetShown(wantKillWin)
    ns._fx.checkKillPop(w.iconWindow, wantKillWin, lethal, hasReadable, isPrev)
    return true
end

local function widgetsFor(plate, healthBar)
    local w = widgetsByPlate[plate]
    if w then
        local host = BIT.Plate.WidgetHost(plate)
        if w.host ~= host then
            if BIT.BarFX and type(BIT.BarFX.CancelFade) == "function" then BIT.BarFX.CancelFade(w.clip) end
            w.host = host
            w.clip:SetParent(host)
            w.marker._geoHost = nil
            w.iconWindow:SetParent(host)
            w.barLevel, w.barStrata = nil, nil
        end
        if w.healthBar ~= healthBar then
            if BIT.BarFX and type(BIT.BarFX.CancelFade) == "function" then BIT.BarFX.CancelFade(w.clip) end
            if BIT.TextOverlay and w.healthBar then BIT.TextOverlay.Release(w.healthBar, "cast") end
            w.healthBar = healthBar
            w.marker._geoHost = nil
            w.signature = nil
            w.barLevel, w.barStrata = nil, nil
        end
        return w
    end
    return createPlateWidgets(plate, healthBar)
end

function ns.nameplateDamageBase(plate, bar)
    local w = widgetsByPlate[plate]
    return w and w.healthBar == bar and w.displayDamage or 0
end

-- The options window's mock nameplate: { plate, healthBar }, drawn by the same code as real
-- plates with plain numbers (see Options.lua).
function ns.setPlatePreview(host)
    local old = previewPlate
    previewPlate = host
    updatePreviewHealth(host)
    if old and old ~= host then
        local w = widgetsByPlate[old.plate]
        if w then hidePlateWidgets(w, true) end
    end
    if host and ns._wakeDriver then ns._wakeDriver() end
end

local seenPlates = {}

-- The target's own plate, if one is up: the target's plate via its token, else matched by key.
local function findTargetPlate(unit)
    if not (C_NamePlate and type(C_NamePlate.GetNamePlateForUnit) == "function") then return nil end
    local plate = read(C_NamePlate.GetNamePlateForUnit, unit)
    if type(plate) == "table" then
        local token = (type(unit) == "string" and unit:match("^nameplate%d+$")) and unit or nil
        if not token then
            local raw = read(function() return plate.namePlateUnitToken end)
            if type(raw) == "string" and raw:match("^nameplate%d+$") then token = raw end
        end
        return plate, token
    end
    local cast = shownCast()
    if not cast then return nil end
    local visible = BIT.Plate and BIT.Plate.VisibleUnits
    if visible then
        for token in pairs(visible) do
            if read(UnitExists, token) == true then
                local key = unitKey(token)
                if key and key == cast.key then
                    plate = read(C_NamePlate.GetNamePlateForUnit, token)
                    if type(plate) == "table" then return plate, token end
                end
            end
        end
    else
        for i = 1, CFG.MAX_PLATES do
            local token = "nameplate" .. i
            if read(UnitExists, token) == true then
                local key = unitKey(token)
                if key and key == cast.key then
                    plate = read(C_NamePlate.GetNamePlateForUnit, token)
                    if type(plate) == "table" then return plate, token end
                end
            end
        end
    end
    return nil
end

ns._plateState = {}
local function refreshPlates(now, unit)
    wipe(seenPlates)
    local cast = shownCast()
    -- The options preview keeps the plate marker; the real plates stay hidden then.
    if previewPlate then
        seenPlates[previewPlate.plate] = true
        local w = widgetsFor(previewPlate.plate, previewPlate.healthBar)
        if previewState and previewState.value and previewState.value > 0
            and settings.showNameplates and settings.nameplateMode ~= "off"
            and (previewState.health or 1) > 0 then
            drawPlate(w, previewState.value, number(previewState.maxHealth) or math.max(previewState.health, 0.01),
                math.max(previewState.health, 0.01), previewState)
        else
            hidePlateWidgets(w, true)
        end
    elseif settings.showNameplates and settings.nameplateMode ~= "off"
        and cast and not cast.landedAt
        and unit and not targetKnownDead(unit) then
        local plate, plateToken = findTargetPlate(unit)
        if plate then
            local forbidden = read(plate.IsForbidden, plate)
            if not forbidden then
                local plateUnit = plateToken or unit
                local healthBar = BIT.Plate and BIT.Plate.HealthBar and BIT.Plate.HealthBar(plate, plateUnit)
                local dotLethal = (BIT.Plate and type(BIT.Plate.DotKillDamage) == "function")
                    and BIT.Plate.DotKillDamage(unit, true) or 0
                local state = ns._plateState
                state.school, state.channel, state.preview = cast.view.school, cast.channel, cast.preview
                state.spellID, state.min, state.dotLethal = cast.spellID, cast.prediction.min, dotLethal
                if healthBar then
                    seenPlates[plate] = true
                    local pw = widgetsFor(plate, healthBar)
                    pw._plateToken = plateToken
                    local okMax, maxHp = pcall(UnitHealthMax, unit)
                    local okHp, curHp = pcall(UnitHealth, unit)
                    if okMax and okHp then
                        drawPlate(pw, cast.prediction.value, maxHp, curHp, state)
                    end
                end
                -- Platynator's fixed target display (DoesItDie 6101b81): the same cast marker and kill icon there too.
                if BIT.Plate and BIT.Plate.TargetDisplayBar then
                    local targetHost = BIT.Plate.TargetDisplayHost and BIT.Plate.TargetDisplayHost()
                    local displayBar = targetHost and BIT.Plate.TargetDisplayBar(plate, plateUnit)
                    if displayBar then
                        seenPlates[targetHost] = true
                        local tw = widgetsFor(targetHost, displayBar)
                        tw._plateToken = plateToken
                        local okMax, maxHp = pcall(UnitHealthMax, unit)
                        local okHp, curHp = pcall(UnitHealth, unit)
                        if okMax and okHp then
                            drawPlate(tw, cast.prediction.value, maxHp, curHp, state)
                        end
                    end
                end
            end
        end
    end
    local immHide = previewPlate ~= nil
    for plate, w in pairs(widgetsByPlate) do
        if not seenPlates[plate] and (w._castShown or (immHide and read(w.clip.IsShown, w.clip) == true)) then
            hidePlateWidgets(w, immHide)
        end
    end
end

function ns._fx.burstOtherSurfaces()
    for _, w in pairs(frameWidgets) do
        if not w.hidden then
            ns._fx.flushReveal(w, w.marker, w.clip, w)
            if w.particlesFx and w.particlesFx.enabled then
                w.particlesFx.oneShotUntil = math.max(w.particlesFx.oneShotUntil or 0, 0.7)
                w.particlesFx:Burst(7, 1.15)
            end
            if w.scrollFx and w.scrollFx.enabled then w.scrollFx:AddEnergy(0.5) end
            if BIT.LiquidFX then BIT.LiquidFX.Splash(w, 0.8) end
        end
    end
    for _, w in pairs(widgetsByPlate) do
        if w._castShown then
            ns._fx.flushReveal(w, w.marker, w.clip, w)
            if w.particlesFx and w.particlesFx.enabled then
                w.particlesFx.oneShotUntil = math.max(w.particlesFx.oneShotUntil or 0, 0.7)
                w.particlesFx:Burst(7, 1.15)
            end
            if w.scrollFx and w.scrollFx.enabled then w.scrollFx:AddEnergy(0.5) end
            if BIT.LiquidFX then BIT.LiquidFX.Splash(w, 0.8) end
        end
    end
end

function ns._fx.stepPending(dt)
    local any = ns._fx.stepOne(ns._fx.target, marker, markerClip, dt, ns._barFX)
    for _, w in pairs(frameWidgets) do
        if ns._fx.stepOne(w, w.marker, w.clip, dt, w) then any = true end
    end
    for _, w in pairs(widgetsByPlate) do
        if ns._fx.stepOne(w, w.marker, w.clip, dt, w) then any = true end
    end
    ns._fx.hasPending = any
end

---------------------------------------------------------------------------------------------
-- Finisher preview: what the finisher on your action bars would deal to the target right now
---------------------------------------------------------------------------------------------

local ACTION_SLOTS = 180

-- Every direct-damage finisher on the action bars (Eviscerate, Ferocious Bite, a rogue rune's Between the Eyes: any
-- description with a damage row per combo point), as a list of spell ids. Reads SpellDamageInfo's parsedCache
-- passively so unbudgeted Compute() calls never stall a frame; sets pendingParse if any bar spell isn't cached yet.
ns._finisherSeen = {}
local function scanFinishers(module)
    local ids, seen, sawSecret, sawMissing, sawBudgeted = {}, ns._finisherSeen, false, false, false
    for k in pairs(seen) do seen[k] = nil end
    local core = module._core
    local parsedCache = core and core.parsedCache
    local resolve = core and type(core.resolveOverride) == "function" and core.resolveOverride or nil
    local hasCompute = type(module.Compute) == "function"
    if not parsedCache and not hasCompute then return ids, sawSecret, false, false end
    local now = GetTime()
    local clock = type(debugprofilestop) == "function" and debugprofilestop or nil
    local started = clock and clock() or nil
    local budgetMs, computed = 1.5, 0
    local nextTry = finisherScan.nextTry
    if not nextTry then nextTry = {}; finisherScan.nextTry = nextTry end
    local function consider(id)
        if isSecret(id) then sawSecret = true; return end
        if type(id) ~= "number" or seen[id] then return end
        seen[id] = true
        if parsedCache then
            local resolved = (resolve and resolve(id)) or id
            local entry = parsedCache[resolved]
            if entry and entry.due ~= 0 then
                local finisher = entry.finisher
                if type(finisher) == "table" and finisher.kind == "direct" then ids[#ids + 1] = id end
            elseif hasCompute then
                if not nextTry[resolved] or now >= nextTry[resolved] then
                    if (clock and clock() - started < budgetMs) or (not clock and computed < 4) then
                        computed = computed + 1
                        local okView, view = pcall(module.Compute, id, false)
                        entry = parsedCache[resolved]
                        local finisher
                        if entry and entry.due ~= 0 then
                            finisher = entry.finisher
                        else
                            finisher = okView and type(view) == "table" and view.finisher
                            nextTry[resolved] = now + CFG.FINISHER_SCAN_EVERY
                            sawMissing = true
                        end
                        if type(finisher) == "table" and finisher.kind == "direct" then ids[#ids + 1] = id end
                    else
                        sawBudgeted = true
                    end
                else
                    sawMissing = true
                end
            else
                sawMissing = true
            end
        elseif (clock and clock() - started < budgetMs) or (not clock and computed < 4) then
            computed = computed + 1
            local okView, view = pcall(module.Compute, id, false)
            local finisher = okView and type(view) == "table" and view.finisher
            if type(finisher) == "table" and finisher.kind == "direct" then ids[#ids + 1] = id end
        else
            sawBudgeted = true
        end
    end
    if type(GetActionInfo) == "function" then
        for slot = 1, ACTION_SLOTS do
            local ok, kind, id, sub = pcall(GetActionInfo, slot)
            if not ok or isSecret(kind) or isSecret(id) or isSecret(sub) then
                sawSecret = true
            elseif kind == "spell" or (kind == "macro" and sub == "spell") then
                consider(id)
            end
        end
    end
    -- Buttons SpellDamageInfo collects from other bars (LibActionButton, AutoBar, EUI,
    -- DaylightUI): a finisher assigned only there is found too.
    local collected = module._buttons
    if collected and type(collected.spellIDs) == "function" then
        local ok, list, btnSecret = pcall(collected.spellIDs)
        if not ok or btnSecret then sawSecret = true end
        if ok and type(list) == "table" then
            for _, id in ipairs(list) do consider(id) end
        end
    end
    return ids, sawSecret, sawMissing, sawBudgeted
end

-- What one finisher would deal at the target's combo points now: min, max, or nil (no points, not priced).
local function finisherDamage(module, id)
    local ok, view = pcall(module.Compute, id, false)
    local at = ok and type(view) == "table" and view.finisherAt
    local direct = type(at) == "table" and at.known and (number(at.n) or 0) >= 1 and view.direct
    if type(direct) ~= "table" then return nil end
    local min, max = number(direct.min), number(direct.max)
    if not min or not max or max <= 0 or min > max then return nil end
    return min, max
end

local finisherState = { view = { school = "physical" }, prediction = {} }
ns._finisherCache = { valid = false, at = -math.huge }

-- Rebuilds finisherPreview when needed: set only while the option is on, no real cast is shown, a hostile target
-- carries combo points and SpellDamageInfo can price at least one finisher on the bars at that count.
local function refreshFinisherPreview(now)
    finisherPreview = nil
    if not settings.finisherPreview or not ns._usesComboPoints() or castInProgress or previewState or previewHost then return end
    local enemyUnit = selectedEnemy()
    if not enemyUnit then return end
    local module = sdi()
    if not module or type(module.Compute) ~= "function" then return end
    local sdiRun = module._lastButtonsRun
    if not finisherScan.dirty and module._buttons and type(module._buttons.changedAt) == "function" then
        local okChanged, changedAt = pcall(module._buttons.changedAt)
        if okChanged and type(changedAt) == "number" and changedAt > finisherScan.at then finisherScan.dirty = true end
    end
    local passiveReady = finisherScan.pendingParse and sdiRun ~= nil and sdiRun ~= finisherScan.lastSdiRun
    local budgetReady = finisherScan.budgetMore and (now - finisherScan.at >= 0.25)
    if finisherScan.dirty and (budgetReady or passiveReady or now - finisherScan.at >= CFG.FINISHER_SCAN_EVERY) then
        finisherScan.at = now
        finisherScan.lastSdiRun = sdiRun
        local ids, sawSecret, sawMissing, sawBudgeted = scanFinishers(module)
        if not sawBudgeted then
            finisherScan.budgetMore = false
            if #ids > 0 or not sawSecret or not finisherScan.ids then
                finisherScan.ids = ids
                ns._finisherCache.valid = nil
            end
            finisherScan.pendingParse = sawMissing
            finisherScan.dirty = sawMissing
        else
            finisherScan.budgetMore = true
            if #ids > 0 and (not finisherScan.ids or #finisherScan.ids == 0) then
                finisherScan.ids = ids
                ns._finisherCache.valid = nil
            end
            finisherScan.pendingParse = sawMissing
            finisherScan.dirty = true
        end
    end
    local ids = finisherScan.ids
    if not ids or #ids == 0 then return end
    local key = unitKey(enemyUnit)
    if not key then return end
    local cp = read(GetComboPoints, "player", "target")
    if cp == nil and Enum and Enum.PowerType then cp = read(UnitPower, "player", Enum.PowerType.ComboPoints) end
    local fc = ns._finisherCache
    local bestID, bestMin, bestMax, bestValue
    local cacheMatches = fc.valid and fc.key == key and fc.est == settings.estimate
        and fc.ids == ids and fc.sdiRun == sdiRun
        and ((cp ~= nil and fc.cp == cp) or (cp == nil and now - fc.at < 0.25))
    if cacheMatches then
        bestID, bestMin, bestMax, bestValue = fc.bestID, fc.bestMin, fc.bestMax, fc.bestValue
    else
        for i = 1, #ids do
            local id = ids[i]
            local min, max = finisherDamage(module, id)
            if min then
                local value = (settings.estimate == "min" and min) or (settings.estimate == "max" and max) or (min + max) / 2
                if not bestValue or value > bestValue then bestID, bestMin, bestMax, bestValue = id, min, max, value end
            end
        end
        fc.valid, fc.at, fc.key, fc.cp = true, now, key, cp
        fc.est, fc.ids, fc.sdiRun = settings.estimate, ids, sdiRun
        fc.bestID, fc.bestMin, fc.bestMax, fc.bestValue = bestID, bestMin, bestMax, bestValue
    end
    if not bestID then return end
    local name = spellName(bestID) or "?"
    local prediction = finisherState.prediction
    prediction.min, prediction.max, prediction.value = bestMin, bestMax, bestValue
    finisherState.key, finisherState.name, finisherState.spellID, finisherState.preview = key, name, bestID, true
    finisherState.view.name = name
    finisherPreview = finisherState
end

---------------------------------------------------------------------------------------------
-- Refresh loop (DoTInfo's pattern): the OnUpdate tick redraws; errors are reported once
---------------------------------------------------------------------------------------------

function ns._flushDirty()
    if ns._dirtyView then
        ns._dirtyView = false
        invalidateView()
    end
    if ns._dirtyWeapon then
        ns._dirtyWeapon = false
        ns._weapon.read(true)
    end
    if ns._dirtyTalents then
        ns._dirtyTalents = false
        if ns.Talents then ns.Talents.Invalidate() end
    end
    if ns._dirtyAuras then
        ns._dirtyAuras = false
        if ns.Auras and ns.Auras.Invalidate then ns.Auras.Invalidate() end
    end
end

local reportedErrors = {}
local function refresh()
    ns._flushDirty()
    local now = GetTime()
    housekeep(now)
    refreshFinisherPreview(now)
    local recipient = displayUnit()
    updateMarker(now)
    refreshFrameOverlays(now, recipient)
    refreshPlates(now, recipient)
end

local function safeRefresh()
    local ok, err = pcall(refresh)
    if not ok then
        dropCast("display error")
        local cleanupOK, cleanupError = pcall(function()
            hideAll(true)
            for _, w in pairs(frameWidgets) do hideFrameWidgets(w, true) end
            for _, w in pairs(widgetsByPlate) do hidePlateWidgets(w, true) end
        end)
        if not cleanupOK then err = tostring(err) .. "; cleanup: " .. tostring(cleanupError) end
        if not reportedErrors[err] then
            reportedErrors[err] = true
            trace("ERROR in display update: " .. tostring(err))
            print("Display error (logged): " .. tostring(err))
        end
    end
    if ns.afterRefresh then
        local apiOk, apiErr = pcall(ns.afterRefresh)
        if not apiOk and not reportedErrors[apiErr] then
            reportedErrors[apiErr] = true
            trace("ERROR in API update: " .. tostring(apiErr))
        end
    end
    if ns._wakeDriver then
        local wantFin = settings and settings.finisherPreview and ns._usesComboPoints()
            and (finisherScan.dirty or (finisherScan.ids and #finisherScan.ids > 0))
            and selectedEnemy() ~= nil
        if castInProgress or previewState or previewHost or previewPlate or wantFin
            or ns._fx.hasPending or ns._displayShown or ns._frameOverlaysShown or next(seenPlates) then
            ns._wakeDriver()
        end
    end
end

---------------------------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------------------------

function ns.ensureDB()
    settings = BIT.Settings("CastPrediction", DEFAULTS)
    if settings.killingSpellIconDefaultVersion ~= 1 then
        -- Legacy saves cannot distinguish the old default from a manually selected false.
        settings.showKillSpellIcon = true
        settings.killingSpellIconDefaultVersion = 1
    end
    -- Later changes of defaults (kill icon off, no outlines, no damage text, nameplate marker without the icon) are for
    -- new profiles only: an existing profile keeps the look it has. The stamps tell that it has been dealt with.
    settings.killIconDefaultVersion = 1
    settings.outlineDefaultVersion = 1
    settings.labelDefaultVersion = 1
    settings.nameplateModeDefaultVersion = 1
    if settings.markerStyleVersion ~= 2 then
        settings.fillColor, settings.plateFillColor = "school", "school"
        settings.markerStyleVersion = 2
    end
    -- "Nameplate style: Off" and the "Show on nameplates" box were two switches for one thing; the style is the one now.
    if settings.nameplatesOneSwitch ~= 1 then
        if settings.showNameplates == false then settings.nameplateMode = "off" end
        if settings.nameplateMode == "off" then settings.showNameplates = true end
        settings.nameplatesOneSwitch = 1
    end
    if type(settings.learned) ~= "table" then settings.learned = {} end
    -- Factors learned before the talent engine (0.9.91) made up for talents the prediction did not know; with the
    -- engine the same talents would count twice until the hits had taught the factor again.
    if settings.talentEngine ~= 1 then
        settings.learned = {}
        settings.talentEngine = 1
    end
    -- Factors learned while Forever predictions double-counted spell power and talents (~0.59 ratios
    -- against 2089 predictions) must not pull the corrected predictions down on load. Forever only:
    -- Classic Era and Retail descriptions did not change. Preserved across profile resets too.
    local sdiMod = sdi()
    local onForever = ((type(BIT.IsForever) == "function" and BIT.IsForever())
        or (sdiMod and type(sdiMod.IsForever) == "function" and sdiMod.IsForever())) and true or false
    if onForever and settings.bakedDescVersion ~= 1 then
        settings.learned = {}
        settings.bakedDescVersion = 1
    end
    -- Entries saved by the first versions (no `v`) hold the square root of the factor they were meant to find: the old
    -- update blended each hit's ratio to the already scaled prediction into the factor. Squared they are the factor,
    -- as far as it was learned, and worth a few hits only.
    for _, entry in pairs(settings.learned) do
        if type(entry) == "table" and entry.v == nil then
            local factor = tonumber(entry.factor)
            if factor then entry.factor = clampFactor(factor * factor) end
            entry.samples = math.min(tonumber(entry.samples) or 0, 5)
            entry.v = CFG.LEARN_SCHEMA
        end
    end
    if type(settings.log) ~= "table" then settings.log = {} end
    if type(settings.talentForce) ~= "table" then settings.talentForce = {} end
    if type(settings.auraForce) ~= "table" then settings.auraForce = {} end
    -- A number the settings want but a stale save holds as a string, nil, NaN or inf.
    local mpv = tonumber(settings.manualPowerValue)
    settings.manualPowerValue = (mpv and mpv == mpv and mpv >= 0 and mpv < math.huge) and mpv or 0
    if BIT.Clamp then
        local bounds = {
            fillOpacity = { 0, 100 }, outlineOpacity = { 0, 100 },
            killIconSize = { 12, 128 }, killIconOffsetX = { -120, 120 }, killIconOffsetY = { -120, 120 },
            labelSize = { 8, 20 }, plateFillOpacity = { 0, 100 }, plateOutlineOpacity = { 0, 100 },
            plateIconSize = { 12, 128 }, plateIconOffsetX = { -180, 180 }, plateIconOffsetY = { -120, 120 },
            finisherOpacity = { 0, 100 },
        }
        for k, b in pairs(bounds) do
            local n = tonumber(settings[k])
            settings[k] = (n and n == n and n > -math.huge and n < math.huge) and BIT.Clamp(n, b[1], b[2]) or DEFAULTS[k]
        end
    end
    ns.settings = settings
    return settings
end
ns.DEFAULTS = DEFAULTS

function ns.resetLog()
    if settings then settings.log = {} end
end

---------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("PLAYER_FOCUS_CHANGED")
pcall(frame.RegisterEvent, frame, "PLAYER_SOFT_ENEMY_CHANGED")
frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_UPDATE", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
frame:RegisterEvent("UNIT_COMBAT")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
frame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
pcall(frame.RegisterUnitEvent, frame, "UNIT_POWER_UPDATE", "player")
if not pcall(frame.RegisterUnitEvent, frame, "UNIT_AURA", "player", "target") then
    pcall(frame.RegisterEvent, frame, "UNIT_AURA")
end
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED",
    "SPELL_TEXT_UPDATE", "SPELL_DATA_LOAD_RESULT", "SPELLS_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
    "ACTIONBAR_SLOT_CHANGED", "UPDATE_SHAPESHIFT_FORM" }) do
    pcall(frame.RegisterEvent, frame, event)
end
pcall(frame.RegisterUnitEvent, frame, "UNIT_DAMAGE", "player")
pcall(frame.RegisterUnitEvent, frame, "UNIT_RANGEDDAMAGE", "player")
pcall(frame.RegisterUnitEvent, frame, "UNIT_ATTACK_SPEED", "player")
pcall(frame.RegisterUnitEvent, frame, "UNIT_ATTACK_POWER", "player")
pcall(frame.RegisterUnitEvent, frame, "UNIT_RANGED_ATTACK_POWER", "player")
-- Never register COMBAT_LOG_EVENT_UNFILTERED: Forever forbids it and shows a "blocked" popup.

frame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON_NAME then return end
        if BIT.ShouldRun and not BIT.ShouldRun("CastPrediction") then
            ns.off = true
            self:UnregisterAllEvents()
            self:SetScript("OnUpdate", nil)
            return
        end
        ns.ensureDB()
        trace("===== session start =====")
        attach()
        ns._weapon.read(true)
        self:UnregisterEvent("ADDON_LOADED")

    elseif not settings then
        return

    elseif event == "GROUP_ROSTER_UPDATE" then
        keyMemoAt = nil
        ns._frameOverlayCacheAt = nil

    elseif event == "PLAYER_ENTERING_WORLD" then
        keyMemoAt = nil
        ns._frameOverlayCacheAt = nil
        ns._finisherCache.valid = nil
        finisherScan.nextTry = nil
        dropCast("loading screen")
        wipe(recipients)
        wipe(plateKeys)
        ns._dirtyView, ns._dirtyWeapon, ns._dirtyTalents, ns._dirtyAuras = true, true, true, true
        hideAll(true)
        hideAllFrameOverlays(true)
        for _, w in pairs(widgetsByPlate) do hidePlateWidgets(w, true) end
        safeRefresh()

    elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
        ns._finisherCache.valid = nil
        finisherScan.nextTry = nil
        ns._dirtyView, ns._dirtyWeapon, ns._dirtyTalents, ns._dirtyAuras = true, true, true, true
        dropCast("specialization changed")
        hideAll(true)
        safeRefresh()

    elseif event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
        keyMemoAt = nil
        local token = ...
        if isSecret(token) or type(token) ~= "string" then return end
        local recycledPlate = C_NamePlate and type(C_NamePlate.GetNamePlateForUnit) == "function"
            and read(C_NamePlate.GetNamePlateForUnit, token) or nil
        if recycledPlate and widgetsByPlate[recycledPlate] then
            hidePlateWidgets(widgetsByPlate[recycledPlate], true)
        end
        for _, w in pairs(widgetsByPlate) do
            if w._plateToken == token then hidePlateWidgets(w, true) end
        end
        local old = plateKeys[token]
        plateKeys[token] = nil
        if old and old:match("^cast%-plate:") then
            for _, sent in pairs(recipients) do
                if sent.key == old then sent.key = nil end
            end
            if castInProgress and castInProgress.key == old then dropCast("nameplate recycled") end
        end
        safeRefresh()

    elseif event == "UNIT_POWER_UPDATE" then
        local _, powerType = ...
        if not isSecret(powerType) and powerType == "COMBO_POINTS" then
            ns._finisherCache.valid = false
            if settings.finisherPreview and ns._usesComboPoints() and ns._wakeDriver then ns._wakeDriver() end
        end

    elseif event == "UNIT_AURA" then
        local unit = ...
        if not isSecret(unit) and unit == "player" then
            ns._dirtyView = true
            ns._finisherCache.valid = nil
            if not (BIT.InCombat and BIT.InCombat()) then ns._dirtyWeapon = true end
            if ns.Auras and ns.Auras.Invalidate then ns.Auras.Invalidate("player") end
        elseif not isSecret(unit) and unit == "target" then
            ns._finisherCache.valid = nil
            if ns.Auras and ns.Auras.Invalidate then ns.Auras.Invalidate("target") end
        end

    elseif event == "UNIT_DAMAGE" or event == "UNIT_RANGEDDAMAGE" or event == "UNIT_ATTACK_SPEED"
        or event == "UNIT_ATTACK_POWER" or event == "UNIT_RANGED_ATTACK_POWER" then
        local unit = ...
        if not isSecret(unit) and unit == "player" then
            ns._dirtyView = true
            ns._dirtyWeapon = true
            if event == "UNIT_ATTACK_POWER" then ns._finisherCache.valid = nil end
        end

    elseif event == "ACTIONBAR_SLOT_CHANGED" then
        finisherScan.dirty = true
        if settings.finisherPreview and ns._usesComboPoints() and ns._wakeDriver then ns._wakeDriver() end

    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" or event == "PLAYER_REGEN_ENABLED"
        or event == "SPELL_TEXT_UPDATE" or event == "SPELL_DATA_LOAD_RESULT" or event == "SPELLS_CHANGED"
        or event == "PLAYER_TALENT_UPDATE" or event == "TRAIT_CONFIG_UPDATED" or event == "UPDATE_SHAPESHIFT_FORM" then
        if event == "PLAYER_REGEN_ENABLED" and not previewHost then attach() end
        ns._dirtyView = true
        if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_REGEN_ENABLED"
            or event == "UPDATE_SHAPESHIFT_FORM" then
            ns._dirtyWeapon = true
        end
        if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_TALENT_UPDATE"
            or event == "TRAIT_CONFIG_UPDATED" or event == "SPELLS_CHANGED"
            or event == "UPDATE_SHAPESHIFT_FORM" then
            ns._finisherCache.valid = nil
        end
        if event == "SPELL_TEXT_UPDATE" or event == "SPELL_DATA_LOAD_RESULT"
            or event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
            or event == "TRAIT_CONFIG_UPDATED" or event == "UPDATE_SHAPESHIFT_FORM" then
            finisherScan.nextTry = nil
        end
        finisherScan.dirty = true
        if event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
            or event == "TRAIT_CONFIG_UPDATED" then ns._dirtyTalents = true end
        if settings.finisherPreview and ns._usesComboPoints() and ns._wakeDriver then ns._wakeDriver() end

    elseif event == "PLAYER_TARGET_CHANGED" then
        keyMemoAt = nil
        ns._finisherCache.valid = false
        if ns.Auras and ns.Auras.Invalidate then ns.Auras.Invalidate("target") end
        if not previewHost and not (type(InCombatLockdown) == "function" and InCombatLockdown()) then attach() end
        dropCast("target changed")
        for _, sent in pairs(recipients) do
            if sent.key == "target" then sent.key = nil end
        end
        hideAll(true)
        safeRefresh()

    elseif event == "PLAYER_FOCUS_CHANGED" then
        keyMemoAt = nil
        ns._frameOverlayCacheAt = nil -- focus frames appear dynamically; drop the 1.5 s cache
        hideAllFrameOverlays(true)
        safeRefresh()

    elseif event == "PLAYER_SOFT_ENEMY_CHANGED" then
        keyMemoAt = nil
        ns._finisherCache.valid = false
        safeRefresh()

    elseif event == "UNIT_SPELLCAST_SENT" then
        local _, targetName, castGUID, spellID = ...
        onCastSent(targetName, castGUID, spellID)

    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        local _, castGUID, spellID = ...
        if onCastStart(castGUID, spellID, event == "UNIT_SPELLCAST_CHANNEL_START") then safeRefresh() end

    elseif event == "UNIT_SPELLCAST_CHANNEL_UPDATE" then
        local _, castGUID, spellID = ...
        if castInProgress and castInProgress.channel and sameCast(castInProgress, castGUID, spellID) then
            local startedAt, endsAt = channelTimes(castInProgress.spellID)
            if endsAt then
                castInProgress.startedAt, castInProgress.endsAt = startedAt, endsAt
                castInProgress.channelDuration = endsAt - startedAt
            end
            -- Unreadable times keep the nominal timing from the cast's start; the marker
            -- still ends at CHANNEL_STOP instead of vanishing here.
            safeRefresh()
        end

    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        local _, castGUID, spellID = ...
        if castInProgress and castInProgress.channel and sameCast(castInProgress, castGUID, spellID, true) then
            dropCast("channel stopped")
            safeRefresh()
        end

    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_FAILED"
        or event == "UNIT_SPELLCAST_INTERRUPTED" then
        local _, castGUID, spellID = ...
        if onCastEnded(event, castGUID, spellID) then safeRefresh() end

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, castGUID, spellID = ...
        local wasActiveCast = castInProgress ~= nil and not castInProgress.channel
            and sameCast(castInProgress, castGUID, spellID)
        if onCastSucceeded(castGUID, spellID) then
            if wasActiveCast and castInProgress and castInProgress.succeededAt then
                playFlash()
            end
            safeRefresh()
            if not wasActiveCast and castInProgress and castInProgress.instant then
                playFlash()
            end
        end

    elseif event == "UNIT_COMBAT" then
        local outcome = onUnitCombat(...)
        if outcome then
            if outcome ~= "avoided" then playFlash() end -- flash & burst BEFORE safeRefresh() may hide/fade
            safeRefresh()
        end
    end
end)

ns._wakeDriver = function()
    if ns.off then return end
    if type(frame.IsShown) ~= "function" or not frame:IsShown() then
        frame:Show()
    end
end

local sinceUpdate = 0
frame:SetScript("OnUpdate", function(self, elapsed)
    if not settings then return end
    if ns._fx.hasPending then ns._fx.stepPending(elapsed) end
    sinceUpdate = sinceUpdate + elapsed
    if sinceUpdate < CFG.UPDATE_INTERVAL then return end
    sinceUpdate = 0
    local wantFinisher = settings.finisherPreview and ns._usesComboPoints()
        and (finisherScan.dirty or (finisherScan.ids and #finisherScan.ids > 0))
        and selectedEnemy() ~= nil
    if not castInProgress and not previewState and not previewHost and not previewPlate and not wantFinisher
        and not ns._displayShown and not ns._frameOverlaysShown and not next(seenPlates) then
        -- Sleep OnUpdate when completely idle (events still fire on hidden frames and wake us immediately).
        if not ns._fx.hasPending and type(self.Hide) == "function" then self:Hide() end
        return
    end
    safeRefresh()
end)
if BIT.Perf then BIT.Perf.Watch(frame, "OnEvent", "CastPrediction") end
if BIT.Perf then BIT.Perf.Watch(frame, "OnUpdate", "CastPrediction") end


-- /upt castpred layers: what sits where on the target frame, for a report when the marker draws under Blizzard's bar.
function ns.dumpLayers()
    local function label(f)
        local name = read(f.GetName, f)
        if type(name) == "string" and name ~= "" then return name end
        local parent = read(f.GetParent, f)
        if type(parent) == "table" then
            local okKey, key = pcall(function()
                for k, v in pairs(parent) do
                    if v == f and type(k) == "string" then return k end
                end
            end)
            if okKey and key then return "." .. key end
        end
        return "<" .. tostring(read(f.GetObjectType, f)) .. ">"
    end
    local function info(f)
        return string.format("%s %s/%s shown=%s alpha=%.2f", label(f), tostring(read(f.GetFrameStrata, f)),
            tostring(read(f.GetFrameLevel, f)), tostring(read(f.IsShown, f)), number(read(f.GetEffectiveAlpha, f)) or -1)
    end
    local function say(text)
        trace("LAYERS " .. text)
        print(text)
    end
    if not healthBar then
        say("no target health bar attached yet (target something and let the marker show first)")
        return
    end
    say("bar: " .. info(healthBar))
    local chain, f = {}, healthBar
    for _ = 1, 6 do
        f = read(f.GetParent, f)
        if type(f) ~= "table" or f == UIParent then break end
        chain[#chain + 1] = info(f)
    end
    say("parents: " .. (#chain > 0 and table.concat(chain, " < ") or "none"))
    local parent = read(markerClip.GetParent, markerClip)
    say("marker clip parent: " .. (type(parent) == "table" and label(parent) or "none"))
    local maskLooks = BIT.UI and BIT.UI.BarMask
    local foundMask = maskLooks and maskLooks.Find(healthBar)
    local function masks(texture)
        local count = texture and read(texture.GetNumMaskTextures, texture)
        return tostring(number(count) or "?")
    end
    say("shape mask: bar's own mask " .. (foundMask and "found" or "NOT found") .. "; masks on our fill: " .. masks(fillTex)
        .. ", outline: " .. masks(edges[1]))
    say("ours: clip " .. info(markerClip) .. " | marker " .. info(marker) .. " | fill " .. info(fillLayer)
        .. " | outline " .. info(outlineLayer) .. " | label " .. info(labelLayer))
    local left, right = number(read(healthBar.GetLeft, healthBar)), number(read(healthBar.GetRight, healthBar))
    local top, bottom = number(read(healthBar.GetTop, healthBar)), number(read(healthBar.GetBottom, healthBar))
    local root = healthBar
    for _ = 1, 10 do
        local up = read(root.GetParent, root)
        if type(up) ~= "table" or up == UIParent then break end
        root = up
    end
    local found, visited = {}, 0
    local function visit(frame, depth)
        visited = visited + 1
        if visited > 400 or frame == markerClip then return end
        if read(frame.IsForbidden, frame) == true then return end
        if read(frame.IsShown, frame) == true and left then
            local l, r = number(read(frame.GetLeft, frame)), number(read(frame.GetRight, frame))
            local t, b = number(read(frame.GetTop, frame)), number(read(frame.GetBottom, frame))
            if l and r and t and b and l < right and r > left and b < top and t > bottom then
                found[#found + 1] = { frame = frame, rank = STRATA_RANK[read(frame.GetFrameStrata, frame)] or 0,
                    level = number(read(frame.GetFrameLevel, frame)) or 0 }
            end
        end
        if depth < 8 then
            local children = { pcall(frame.GetChildren, frame) }
            if children[1] then
                for i = 2, #children do visit(children[i], depth + 1) end
            end
        end
    end
    visit(root, 0)
    table.sort(found, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.level > b.level
    end)
    say(string.format("frames over the bar under %s (%d seen), highest first:", label(root), visited))
    for i = 1, math.min(12, #found) do say("  " .. info(found[i].frame)) end
end


-- Shared with the options, aura and talent modules.
ns._settings = function() return settings end
ns._colorList = function() return COLOR_LIST end
ns._defaults = function() return DEFAULTS end
ns._refresh = safeRefresh

if BIT.Art and type(BIT.Art.Subscribe) == "function" then
    BIT.Art.Subscribe(function(style)
        if settings and type(BIT.Art.MapKillIcon) == "function" and settings.killIcon then
            settings.killIcon = BIT.Art.MapKillIcon(settings.killIcon, style)
        end
        if settings then safeRefresh() end
    end)
end

if BIT.Style and type(BIT.Style.Subscribe) == "function" then
    BIT.Style.Subscribe("*", function()
        if settings then
            appliedSignature = nil
            safeRefresh()
        end
    end)
end

-- Shared internal table for CastPrediction/Commands.lua.
ns._core = {
    buildView = buildView, killIcon = killIcon, number = number,
    predictionFor = predictionFor, print = print, safeRefresh = safeRefresh, spellName = spellName,
}