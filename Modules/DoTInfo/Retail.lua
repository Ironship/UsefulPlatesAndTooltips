-- Retail predicts cast DoTs and readable poison applications; protected aura state is never read.
local _, BIT = ...
local ns = BIT.Module("DoTInfo")
local ok, version = pcall(GetBuildInfo)
if not ok or type(version) ~= "string" or (tonumber(version:match("^(%d+)")) or 0) < 10 then return end

local R = {}
ns.Retail = R

-- Proc, ground and channel effects have no reliable recipient in a player cast event.
R.spells = {
    [172] = {}, [980] = {}, -- Corruption, Agony
    [589] = {}, [34914] = {}, -- Shadow Word: Pain, Vampiric Touch
    [8921] = {}, [93402] = {}, [1822] = {}, [1079] = { finisher = true }, -- Moonfire, Sunfire, Rake, Rip
    [703] = {}, [1943] = { finisher = true }, -- Garrote, Rupture
    [385627] = { pandemic = false }, [360194] = { pandemic = false }, -- Kingsbane, Deathmark
    [188389] = {}, [772] = {}, -- Flame Shock, Rend
    [348] = {}, [335467] = {}, -- Immolate, Shadow Word: Madness: a direct hit and a DoT in one description (the last clause is read)
    [63106] = {}, [445465] = {}, -- Siphon Life, Wither (Hellcaller's Corruption)
    [204197] = {}, [14914] = {}, -- Purge the Wicked, Holy Fire
    [202347] = {}, [44457] = {}, [217694] = {}, [271788] = {}, [204021] = {}, -- Stellar Flare, Living Bomb (cast 44457; 217694 variant), Serpent Sting, Fiery Brand
    -- Death knight diseases and evoker Living Flame: no Pandemic carry-over until checked in game (conservative).
    [55095] = { pandemic = false }, [55078] = { pandemic = false }, [191587] = { pandemic = false }, -- Frost Fever, Blood Plague, Virulent Plague
    [361469] = { pandemic = false }, -- Living Flame (361469; 356995 is Disintegrate, a channel CastPrediction handles)
    [27243] = { pandemic = false }, -- Seed of Corruption (the over-time part only; the explosion is not counted)
    [259495] = { pandemic = false }, -- Wildfire Bomb (primary target only, like Sunfire)
    -- Added from the client data of 12.1.5 (SpellEffect: a periodic damage aura on the target of the cast, a description that
    -- reads "N damage over D sec"). Where a recast adds the rest to the new one or stacks, there is no Pandemic carry-over.
    [114923] = {}, -- Nether Tempest
    [1259790] = { pandemic = false }, [466930] = { pandemic = false }, -- Unstable Affliction, Black Arrow (Dark Ranger)
    [217200] = { pandemic = false }, [274837] = { pandemic = false }, -- Barbed Shot, Feral Frenzy
    [376103] = { pandemic = false }, [385408] = { pandemic = false }, [207407] = { pandemic = false }, -- Radiant Spark, Sepsis, Soul Carver
}

-- Aura IDs are deliberately separate: casting a weapon coating does not poison the target.
R.poisonSpells = { [2818] = { descriptionID = 2823 } }

-- Abilities that apply a listed disease to their target instead of casting it (the disease's
-- own description is the one read). Primary recipient only, like Sunfire's neighbours.
R.applies = {
    [49184] = 55095, -- Howling Blast -> Frost Fever
    [50842] = 55078, -- Blood Boil -> Blood Plague
    [77575] = 191587, -- Outbreak -> Virulent Plague
}

local secret = BIT.IsSecret

local ask = BIT.SafeCall

local function integer(value, minimum)
    return not secret(value) and type(value) == "number" and value == value
        and value < math.huge and value >= minimum and value == math.floor(value)
end

-- The cast event can name an override rather than the base spell in the supported list.
function R.SpellID(spellID)
    if not integer(spellID, 1) then return end
    if R.spells[spellID] then return spellID end
    local base = ask(C_Spell and C_Spell.GetBaseSpell, spellID)
    if integer(base, 1) and R.spells[base] then return base end
end

function R.IsFinisher(spellID)
    local base = R.SpellID(spellID)
    return base and R.spells[base].finisher
end

-- The listed disease an applying ability puts on its target (R.applies), or nil.
function R.AppliedDisease(spellID)
    if not integer(spellID, 1) then return end
    local disease = R.applies[spellID]
    if not disease then
        -- The event can name an override or base id for the applier, as R.SpellID allows for casts.
        local base = ask(C_Spell and C_Spell.GetBaseSpell, spellID)
        disease = integer(base, 1) and R.applies[base] or nil
    end
    if disease and R.spells[disease] then return disease end
end

function R.SpellDescription(spellID, readDescription)
    if not integer(spellID, 1) then return end
    local base = R.SpellID(spellID)
    if C_Spell and type(C_Spell.GetOverrideSpell) == "function" then
        local ok, override = pcall(C_Spell.GetOverrideSpell, base or spellID)
        -- A withheld override answer keeps the base spell's own description (read below)
        -- instead of dropping a DoT that would otherwise parse.
        if ok and integer(override, 1) then spellID = override end
    end
    return readDescription(spellID)
end

function R.ComboPoints()
    local power = (Enum and Enum.PowerType and Enum.PowerType.ComboPoints) or 4
    local points, maximum = ask(UnitPower, "player", power), ask(UnitPowerMax, "player", power)
    if integer(maximum, 1) and integer(points, 0) and points <= maximum then return points end
end

local plates, plateFrames, serial, targetKey = {}, {}, 0, nil
local function freshKey()
    serial = serial + 1
    return "retail-unit:" .. serial
end

local function plateFrameFor(unit)
    if not (C_NamePlate and type(C_NamePlate.GetNamePlateForUnit) == "function") then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if ok and not secret(plate) and type(plate) == "table" then return plate end
end

local function plainGUID(unit)
    local guid = ask(UnitGUID, unit)
    if type(guid) == "string" and guid ~= "" then return guid end
end

local function sameUnit(first, second)
    return ask(UnitIsUnit, first, second) == true
end

-- A corpse cannot be cast at: with a dead hard target the game falls back to the soft target.
-- An unreadable answer counts as alive, as before.
local function alive(unit)
    return ask(UnitIsDeadOrGhost, unit) ~= true
end

local function ephemeral(key)
    return type(key) == "string" and key:match("^retail%-unit:%d+$") ~= nil
end

function R.AddPlate(unit)
    if secret(unit) or type(unit) ~= "string" or not unit:match("^nameplate%d+$") then return end
    local old = plates[unit]
    local frame = plateFrameFor(unit)
    plateFrames[unit] = frame
    local isTarget = targetKey and (sameUnit(unit, "target") or (frame ~= nil and plateFrameFor("target") == frame))
    local key = (targetKey and isTarget and targetKey) or plainGUID(unit)
    plates[unit] = key or freshKey()
    if ephemeral(old) then return old end
end

function R.RemovePlate(unit)
    if secret(unit) or type(unit) ~= "string" then return end
    local key = plates[unit]
    plates[unit] = nil
    plateFrames[unit] = nil
    if ephemeral(key) then
        if key == targetKey then targetKey = nil end
        return key
    end
end

function R.SeedPlates()
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if not plates[unit] and ask(UnitExists, unit) == true then R.AddPlate(unit) end
    end
end

function R.Reset()
    plates, plateFrames, targetKey = {}, {}, nil
end

function R.UnitKey(unit)
    if secret(unit) or type(unit) ~= "string" then return end
    if unit:match("^nameplate%d+$") then return plates[unit] end
    local unitPlate = plateFrameFor(unit)
    for plateUnit, key in pairs(plates) do
        if (unitPlate and plateFrames[plateUnit] and plateFrames[plateUnit] == unitPlate)
            or sameUnit(plateUnit, unit) then
            if unit == "target" then targetKey = key end
            return key
        end
    end
    if unit == "target" then
        if ask(UnitExists, unit) ~= true then return end
        targetKey = targetKey or plainGUID(unit) or freshKey()
        return targetKey
    end
    if sameUnit(unit, "target") then return R.UnitKey("target") end
    return plainGUID(unit)
end

-- Only an unbacked target alias is forgotten on selection change. Active plates retain their keys.
function R.TargetChanged()
    local old = targetKey
    targetKey = nil
    for _, key in pairs(plates) do if key == old then return end end
    if ephemeral(old) then return old end
end

function R.Recipient(sentName, spellID)
    local default = ns._selectedEnemyKey()
    if secret(sentName) or type(sentName) ~= "string" or sentName == "" then
        -- Living Flame is the one damage/heal twin in the list: a hidden-name heal cast on a
        -- friendly must not default onto the selected enemy, so it needs a readable recipient.
        if R.SpellID(spellID) == 361469 then return end
        -- A hidden SENT name cannot distinguish a selected-target cast from a focus/mouseover macro.
        -- targetOverMouseover: only a mouseover with the selected enemy's own name (a pack) is passed
        -- over; one with another or a hidden name still makes the cast unknown, as without the option.
        local selectedName
        if default and ns.db and ns.db.targetOverMouseover then
            selectedName = ask(UnitName, R.UnitKey("target") == default and "target" or "softenemy")
        end
        for _, unit in ipairs({ "mouseover", "focus" }) do
            if not (unit == "mouseover" and selectedName ~= nil and ask(UnitName, "mouseover") == selectedName)
                and ask(UnitExists, unit) == true and ask(UnitCanAttack, "player", unit) ~= false then
                local key = R.UnitKey(unit)
                if not key or key ~= default then return end
            end
        end
        return default
    end
    -- A readable SENT name can identify a focus/mouseover cast, but identical NPC names are ambiguous.
    -- Two exceptions: a dead unit is never the recipient, and a living hard target beats the soft target
    -- (a pack of same-named mobs is the normal case with action targeting).
    local recipient, hardTarget
    -- targetOverMouseover: the mouseover only counts when nothing else has the name.
    local mouseoverLast = ns.db and ns.db.targetOverMouseover
    for _, unit in ipairs(mouseoverLast and { "target", "softenemy", "focus", "mouseover" }
        or { "target", "softenemy", "mouseover", "focus" }) do
        if unit == "mouseover" and mouseoverLast and recipient then return recipient end
        if not (unit == "softenemy" and hardTarget)
            and ask(UnitExists, unit) == true and ask(UnitCanAttack, "player", unit) == true
            and alive(unit) and ask(UnitName, unit) == sentName then
            local key = R.UnitKey(unit)
            if not key then return end
            if recipient and key ~= recipient then return end
            recipient = key
            if unit == "target" then hardTarget = true end
        end
    end
    return recipient
end

function R.Parse(spellID, desc, comboPoints, parseLegacy, auraConfig)
    spellID = (auraConfig and integer(spellID, 1) and spellID) or R.SpellID(spellID)
        or (integer(spellID, 1) and R.poisonSpells[spellID] and spellID)
    if not spellID or secret(desc) or type(desc) ~= "string" then return end
    local config = auraConfig or R.spells[spellID] or R.poisonSpells[spellID]
    local text = desc:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("\194\160", " "):gsub("\226\128\175", " ")
    -- Optional talent previews are not the current spell's amount; nested blocks are possible.
    local previous
    repeat
        previous = text
        text = text:gsub("%b[]", " ")
    until text == previous
    local locale = ask(GetLocale) or "enUS"
    local original = text
    local count = 1
    if locale == "enUS" or locale == "enGB" then
        while count > 0 do text, count = text:gsub("(%d),(%d)", "%1%2") end
    elseif locale == "deDE" then
        while count > 0 do text, count = text:gsub("(%d)%.(%d%d%d)%f[%D]", "%1%2") end
        text = text:gsub("(%d),(%d)", "%1.%2")
    end
    text = text:gsub("%d+%.?%d*%s*%%", "") -- AP/talent percentages are not flat damage amounts.
    local total, school, duration, interval
    local byPoints, hasRows = {}, false
    local function germanSchool(words)
        words = words:lower()
        for word, mask in pairs({ schatten = 32, feuer = 4, natur = 8, arkan = 64, heilig = 2, frost = 16 }) do
            if words:find(word, 1, true) then return mask end
        end
        return 1
    end
    if locale == "enUS" or locale == "enGB" then
        if config.finisher then
            hasRows = text:find("%d+ points?%s*:") ~= nil
            for count, amount, secs in text:gmatch("(%d+) points?%s*:%s*(%d+%.?%d*)%s*[^%d\n]-over (%d+%.?%d*) sec") do
                local points = tonumber(count)
                byPoints[points] = { total = tonumber(amount), duration = tonumber(secs) }
            end
        end
        if not hasRows then
            for amount, words, secs in text:gmatch("(%d+%.?%d*)%s*([%a ]-)%s*[Dd]amage over (%d+%.?%d*) sec") do
                total, duration = tonumber(amount), tonumber(secs)
                school = 1
                for word, mask in pairs({ Shadow = 32, Fire = 4, Nature = 8, Arcane = 64, Holy = 2, Frost = 16 }) do
                    if words:find(word, 1, true) then school = mask end
                end
            end
        end
    elseif locale == "deDE" then
        if config.finisher then
            hasRows = text:find("%d+ Punkte?%s*:") ~= nil
            for count, amount, words, secs in text:gmatch("(%d+) Punkte?%s*:%s*(%d+%.?%d*)%s+([^%d\n]-)(%d+%.?%d*) Sek") do
                if words:match("über%s*$") or words:match("im Verlauf von%s*$") then
                    byPoints[tonumber(count)] = { total = tonumber(amount), duration = tonumber(secs) }
                end
            end
        end
        if not hasRows then
            for _, pattern in ipairs({
                "(%d+%.?%d*)([^%d%.\n]-)[Ss]chaden%s+im Verlauf von (%d+%.?%d*) Sek",
                "(%d+%.?%d*)([^%d%.\n]-)[Ss]chaden%s+über (%d+%.?%d*) Sek",
            }) do
                for amount, words, secs in text:gmatch(pattern) do
                    total, school, duration = tonumber(amount), germanSchool(words), tonumber(secs)
                end
            end
            if not total then
                for _, pattern in ipairs({
                    "(%d+%.?%d*) Sek%a*%.? lang([^\n]*)",
                    "im Verlauf von (%d+%.?%d*) Sek%a*%.?([^\n]*)",
                    "über (%d+%.?%d*) Sek%a*%.?([^\n]*)",
                }) do
                    for secs, clause in text:gmatch(pattern) do
                        local amount, words = clause:match("(%d+%.?%d*)([^%d%.\n]-)[Ss]chaden")
                        if amount then total, school, duration = tonumber(amount), germanSchool(words), tonumber(secs) end
                    end
                end
            end
        end
    end
    if hasRows then
        -- A missing or unreadable point count is not a one-point cast; absent rows cannot be extrapolated.
        local entry = integer(comboPoints, 1) and byPoints[comboPoints]
        if not entry then return end
        total, school, duration = entry.total, 1, entry.duration
    elseif config.finisher and not integer(comboPoints, 1) then
        return
    elseif not total and type(parseLegacy) == "function" then
        total, school, duration, interval = parseLegacy(original, comboPoints)
    end
    -- Living Bomb: the tick clause is read above; its ending explosion ("...and then exploding
    -- to deal an additional Y damage") has no "over" and would be dropped. Count it in the
    -- total (it lands at the end, so the countdown overstates the middle a little).
    if total and (spellID == 44457 or spellID == 217694) then
        local at = text:find("explod")
        local extra = at and text:sub(at):match("additional%s+(%d+%.?%d*)")
        if extra then total = total + (tonumber(extra) or 0) end
    end
    if type(total) ~= "number" or type(duration) ~= "number" or total <= 0 or duration <= 0
        or total ~= total or duration ~= duration or total == math.huge or duration == math.huge then return end
    return total, school or 1, duration, interval
end

function R.Prepare(dot)
    dot.predictionOnly = true
    dot.tickKey, dot.learnedAtApply, dot.shape = nil, nil, nil
    local config = R.spells[R.SpellID(dot.spellID)]
    dot.noPandemic = config and config.pandemic == false or nil
end

-- Apply Pandemic only to effects that support it.
function R.ApplyRefresh(dot, previous, now)
    if dot.noPandemic then return end
    if previous and previous.predictionOnly then
        local carry = math.min(math.max(0, previous.expiresAt - now), dot.duration * 0.3)
        dot.expiresAt = dot.expiresAt + carry
    end
end

function R.RefreshDue(dot, now)
    if dot.poison or dot.noPandemic or dot.noRefreshCue then return false end
    local remaining = dot.expiresAt - now
    return remaining > 0 and remaining <= dot.duration * 0.3 + 0.001
end

function R.Remaining(dot, now)
    return dot.total * math.max(0, math.min((dot.poison or dot.noPandemic) and 1 or 1.3,
        (dot.expiresAt - now) / dot.duration))
end
