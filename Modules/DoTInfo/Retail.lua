-- Retail predicts cast DoTs and readable poison applications; protected aura state is never read.
local _, BIT = ...
local ns = BIT.Module("DoTInfo")
local ok, version = pcall(GetBuildInfo)
if not ok or type(version) ~= "string" or (tonumber(version:match("^(%d+)")) or 0) < 10 then return end

local R = {}
ns.Retail = R

-- Proc, ground and channel effects have no reliable recipient in a player cast event.
R.spells = {
    [172] = { auraID = 146739, permanentWindow = 14 }, [980] = { agonyRamp = true }, -- Corruption, Agony
    [589] = {}, [34914] = {}, -- Shadow Word: Pain, Vampiric Touch
    [8921] = { auraID = 164812 }, [93402] = { auraID = 164815 }, [1822] = { auraID = 155722 }, [1079] = { finisher = true }, -- Moonfire, Sunfire, Rake, Rip
    [703] = {}, [1943] = { finisher = true }, -- Garrote, Rupture
    [385627] = { pandemic = false }, [360194] = { pandemic = false }, -- Kingsbane, Deathmark
    [188389] = {}, [772] = { auraID = 388539 }, -- Flame Shock, Rend
    [348] = { auraID = 157736 }, [335467] = { pandemic = false, rolling = true }, -- Immolate, Shadow Word: Madness (direct hit + DoT; recast rolls remaining damage)
    [63106] = {}, [445465] = { auraID = 445474, permanentWindow = 18 }, [445468] = { auraID = 445474, permanentWindow = 18 }, -- Siphon Life, Wither (passive + cast)
    [204197] = { auraID = 204213 }, [14914] = {}, -- Purge the Wicked, Holy Fire
    [202347] = {}, [44457] = { auraID = 217694 }, [217694] = {}, [271788] = {}, [204021] = { auraID = 207771 }, -- Stellar Flare, Living Bomb (cast 44457; 217694 variant), Serpent Sting, Fiery Brand
    -- Death knight diseases and evoker Living Flame: no Pandemic carry-over until checked in game (conservative).
    [55095] = { pandemic = false }, [55078] = { pandemic = false }, [191587] = { pandemic = false }, [1240996] = { pandemic = false }, -- Frost Fever, Blood Plague, Virulent Plague, Dread Plague
    [361469] = { pandemic = false }, -- Living Flame (361469; 356995 is Disintegrate, a channel CastPrediction handles)
    [27243] = { pandemic = false }, -- Seed of Corruption (the over-time part only; the explosion is not counted)
    [259495] = { pandemic = false, auraID = 269747 }, -- Wildfire Bomb (primary target only, like Sunfire)
    -- Added from the client data of 12.1.5 / 12.2.0 (SpellEffect: a periodic damage aura on the target of the cast, a description that
    -- reads "N damage over D sec"). Where a recast adds the rest to the new one or stacks, there is no Pandemic carry-over.
    [114923] = {}, -- Nether Tempest
    [1259790] = { pandemic = false, rolling = true }, [466930] = { pandemic = false, auraID = 468572 }, -- Unstable Affliction, Black Arrow (Dark Ranger)
    [217200] = { pandemic = false, rolling = true }, [274837] = { pandemic = false, auraID = 274838 }, -- Barbed Shot, Feral Frenzy
    [376103] = { pandemic = false }, [385408] = { pandemic = false }, [207407] = { pandemic = false }, -- Radiant Spark, Sepsis, Soul Carver
}

-- Aura IDs are deliberately separate: casting a weapon coating does not poison the target.
R.poisonSpells = { [2818] = { descriptionID = 2823 } }

-- Abilities that apply listed DoTs to their target instead of casting them (the DoT's
-- own description is the one read). Primary recipient only; spread copies use native aura segments.
R.applies = {
    [49184] = 55095,               -- Howling Blast -> Frost Fever
    [50842] = 55078,               -- Blood Boil -> Blood Plague
    [195292] = 55078,              -- Death's Caress -> Blood Plague
    [77575] = { 191587, 1240996 }, -- Outbreak -> Virulent Plague + Dread Plague (191587 first for backwards compat)
    [470057] = 188389,             -- Voltaic Blaze -> Flame Shock
    [6353] = 348,                  -- Soul Fire -> Immolate (overrides to Wither 445468 via GetOverrideSpell)
}

-- Spells that also apply an extra tracked DoT when a talent is known.
R.extraApplies = {
    [34914] = { { spellID = 589, talent = 238558 } }, -- Vampiric Touch + Misery -> Shadow Word: Pain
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

function R.IsKnown(id)
    if not integer(id, 1) then return false end
    -- The bare globals exist only while the client loads its deprecated functions.
    return ask(C_SpellBook and C_SpellBook.IsSpellKnown, id) == true
        or ask(IsPlayerSpell, id) == true or ask(IsSpellKnown, id) == true
        or ask(IsSpellKnownOrOverridesKnown, id) == true
end

function R.EffectiveSpellID(spellID)
    local base = R.SpellID(spellID)
    if not base then return end
    if C_Spell and type(C_Spell.GetOverrideSpell) == "function" then
        local ok, override = pcall(C_Spell.GetOverrideSpell, base)
        if ok and integer(override, 1) and R.spells[override] then return override end
    end
    return base
end

function R.AuraID(spellID)
    local eff = R.EffectiveSpellID(spellID)
    if eff and R.spells[eff] then return R.spells[eff].auraID or eff end
end

-- The first listed DoT an applying ability puts on its target (R.applies), or nil.
function R.AppliedDisease(spellID)
    if not integer(spellID, 1) then return end
    local entry = R.applies[spellID]
    if not entry then
        -- The event can name an override or base id for the applier, as R.SpellID allows for casts.
        local base = ask(C_Spell and C_Spell.GetBaseSpell, spellID)
        entry = integer(base, 1) and R.applies[base] or nil
    end
    local disease = type(entry) == "table" and entry[1] or entry
    if disease and R.spells[disease] then return disease end
end

-- All listed DoTs an applying ability puts on its target (R.applies), or nil.
function R.AppliedDots(spellID)
    if not integer(spellID, 1) then return end
    local entry = R.applies[spellID]
    if not entry then
        local base = ask(C_Spell and C_Spell.GetBaseSpell, spellID)
        entry = integer(base, 1) and R.applies[base] or nil
    end
    if not entry then return end
    local out = {}
    if type(entry) == "table" then
        for i = 1, #entry do
            local id = entry[i]
            if id and R.spells[id] then out[#out + 1] = id end
        end
    elseif R.spells[entry] then
        out[1] = entry
    end
    if #out > 0 then return out end
end

-- Extra tracked DoTs applied alongside a spell when their talent is known (R.extraApplies), or nil.
function R.ExtraApplied(spellID)
    if not integer(spellID, 1) then return end
    local entries = R.extraApplies[spellID]
    if not entries then
        local base = ask(C_Spell and C_Spell.GetBaseSpell, spellID)
        entries = integer(base, 1) and R.extraApplies[base] or nil
    end
    if not entries then return end
    local out
    for i = 1, #entries do
        local item = entries[i]
        if item and item.spellID and R.spells[item.spellID]
            and (not item.talent or R.IsKnown(item.talent)) then
            out = out or {}
            out[#out + 1] = item.spellID
        end
    end
    return out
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
    local effID = (not auraConfig) and R.EffectiveSpellID(spellID) or nil
    spellID = (auraConfig and integer(spellID, 1) and spellID) or effID or R.SpellID(spellID)
        or (integer(spellID, 1) and R.poisonSpells[spellID] and spellID)
    if not spellID or secret(desc) or type(desc) ~= "string" then return end
    local config = auraConfig or R.spells[spellID] or R.poisonSpells[spellID]
    local text = desc:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[A-Za-z0-9_]+:", ""):gsub("|r", "")
    text = text:gsub("\194\160", " "):gsub("\226\128\175", " ")
    -- Optional talent previews are not the current spell's amount; nested blocks are possible.
    local previous
    repeat
        previous = text
        text = text:gsub("%b[]", " ")
    until text == previous
    local textLocale = ask(C_CVar and C_CVar.GetCVar, "textLocale") or ask(GetCVar, "textLocale")
    local locale = (type(textLocale) == "string" and textLocale ~= "") and textLocale or ask(GetLocale) or "enUS"
    local original = text
    if locale == "enUS" or locale == "enGB" then
        if ns.locale and ns.locale.plainNumbers then
            text = ns.locale.plainNumbers(text, "comma")
        else
            local prev
            repeat prev = text; text = text:gsub("%f[0-9]([1-9][0-9]*),([0-9][0-9][0-9])%f[^0-9]", "%1%2") until text == prev
        end
    elseif locale == "deDE" then
        if ns.locale and ns.locale.plainNumbers then
            text = ns.locale.plainNumbers(text, "european")
        else
            local prev
            repeat
                prev = text
                text = text:gsub("%f[0-9]([1-9][0-9]*) ([0-9][0-9][0-9])%f[^0-9]", "%1%2")
                text = text:gsub("%f[0-9]([1-9][0-9]*)%.([0-9][0-9][0-9])%f[^0-9]", "%1%2")
                text = text:gsub("%f[0-9]([1-9][0-9]*),([0-9][0-9][0-9])%f[^0-9]", "%1%2")
            until text == prev
            text = text:gsub("([0-9]),([0-9])", "%1.%2")
        end
    end
    text = text:gsub("%d+%.?%d*%s*%%", "") -- AP/talent percentages are not flat damage amounts.
    local total, school, duration, interval, isPermanent
    local byPoints, hasRows = {}, false
    local function englishSchool(words)
        words = words:lower()
        if words:find("shadowflame", 1, true) then return 36 end
        for word, mask in pairs({
            volcanic = 4, astral = 72, radiant = 6, plague = 40,
            shadow = 32, fire = 4, nature = 8, arcane = 64, holy = 2, frost = 16,
        }) do
            if words:find(word, 1, true) then return mask end
        end
        return 1
    end
    local function germanSchool(words)
        words = words:lower()
        if words:find("schattenflammen", 1, true) then return 36 end
        for word, mask in pairs({
            vulkan = 4, astral = 72, strahlen = 6, seuchen = 40,
            schatten = 32, feuer = 4, natur = 8, arkan = 64, heilig = 2, frost = 16,
        }) do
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
                school = englishSchool(words)
            end
            if not total then
                -- Deathmark / shared-duration clauses: "dealing X Bleed damage and restoring Y Energy to you over D sec."
                for amount, words, middle, secs in text:gmatch("(%d+%.?%d*)%s*([%a ]-)%s*[Dd]amage%s+and%s+([^%.]-)%s+over%s+(%d+%.?%d*)%s*sec") do
                    local low = middle:lower()
                    if low:find("restoring", 1, true) or low:find("draining", 1, true) or low:find("generating", 1, true) then
                        total, duration, school = tonumber(amount), tonumber(secs), englishSchool(words)
                    end
                end
            end
            if not total then
                -- Blood Plague: "drains X health from the target over D sec."
                for amount, secs in text:gmatch("drains%s+(%d+%.?%d*)%s+health%s+from%s+[^%.]-over%s+(%d+%.?%d*)%s*sec") do
                    total, duration, school = tonumber(amount), tonumber(secs), 32
                end
            end
            if not total and config and config.permanentWindow then
                -- Absolute Corruption: "X Shadow damage every 2 sec." with no duration.
                for amount, words, every in text:gmatch("(%d+%.?%d*)%s*([%a ]-)%s*[Dd]amage every (%d+%.?%d*) sec") do
                    local tickAmt, tickIv = tonumber(amount), tonumber(every)
                    if tickAmt and tickIv and tickAmt > 0 and tickIv > 0 then
                        duration = config.permanentWindow
                        interval = tickIv
                        total = tickAmt * (duration / tickIv)
                        school = englishSchool(words)
                        isPermanent = true
                    end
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
            if not total then
                for secs, amount in text:gmatch("entzieht.-im Verlauf von (%d+%.?%d*) Sek%.?%s+(%d+%.?%d*)[^%d%.\n]-Gesundheit") do
                    total, school, duration = tonumber(amount), 32, tonumber(secs)
                end
                if not total then
                    for secs, amount in text:gmatch("im Verlauf von (%d+%.?%d*) Sek%.?%s+(%d+%.?%d*)[^%d%.\n]-Gesundheit%s+entzieht") do
                        total, school, duration = tonumber(amount), 32, tonumber(secs)
                    end
                end
                if not total then
                    for amount, secs in text:gmatch("entzieht.-(%d+%.?%d*)[^%d%.\n]-Gesundheit%s+im Verlauf von (%d+%.?%d*) Sek") do
                        total, school, duration = tonumber(amount), 32, tonumber(secs)
                    end
                end
                if not total then
                    for amount, secs in text:gmatch("(%d+%.?%d*)[^%d%.\n]-Gesundheit%s+im Verlauf von (%d+%.?%d*) Sek[^%.\n]-entzieht") do
                        total, school, duration = tonumber(amount), 32, tonumber(secs)
                    end
                end
                if not total then
                    for amount, secs in text:gmatch("entzieht.-(%d+%.?%d*)[^%d%.\n]-Gesundheit%s+über (%d+%.?%d*) Sek") do
                        total, school, duration = tonumber(amount), 32, tonumber(secs)
                    end
                end
                if not total then
                    for amount, secs in text:gmatch("(%d+%.?%d*)[^%d%.\n]-Gesundheit%s+über (%d+%.?%d*) Sek[^%.\n]-entzieht") do
                        total, school, duration = tonumber(amount), 32, tonumber(secs)
                    end
                end
            end
            if not total and config and config.permanentWindow then
                for every, amount, words in text:gmatch("alle (%d+%.?%d*) Sek%a*%.?%s*(%d+%.?%d*)([^%d%.\n]-)[Ss]chaden") do
                    local tickAmt, tickIv = tonumber(amount), tonumber(every)
                    if tickAmt and tickIv and tickAmt > 0 and tickIv > 0 then
                        duration, interval, total, school, isPermanent = config.permanentWindow, tickIv, tickAmt * (config.permanentWindow / tickIv), germanSchool(words), true
                    end
                end
                if not total then
                    for amount, words, every in text:gmatch("(%d+%.?%d*)([^%d%.\n]-)[Ss]chaden%s+alle (%d+%.?%d*) Sek") do
                        local tickAmt, tickIv = tonumber(amount), tonumber(every)
                        if tickAmt and tickIv and tickAmt > 0 and tickIv > 0 then
                            duration, interval, total, school, isPermanent = config.permanentWindow, tickIv, tickAmt * (config.permanentWindow / tickIv), germanSchool(words), true
                        end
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
    return total, school or 1, duration, interval, isPermanent
end

local function agonyMaxStacks()
    if C_Spell and type(C_Spell.GetSpellMaxCumulativeAuraApplications) == "function" then
        local v = ask(C_Spell.GetSpellMaxCumulativeAuraApplications, 980)
        if integer(v, 4) then return v end
    end
    return R.IsKnown(1329241) and 12 or 8 -- 12.2.0 Pure Agony adds +4 max stacks to base 8.
end

function R.AgonyStacksAt(dot, now)
    local iv = (dot.interval and dot.interval > 0) and dot.interval or 2
    local elapsed = math.max(0, now - (dot.appliedAt or now))
    return math.min(dot.maxStacks or 8, (dot.startStack or 1) + math.floor(elapsed / iv))
end

local function agonySumTicks(s0, n, maxS)
    if n <= 0 then return 0 end
    local r = math.min(n, math.max(0, maxS - s0))
    return r * s0 + r * (r - 1) * 0.5 + (n - r) * maxS
end

function R.Prepare(dot)
    dot.predictionOnly = true
    dot.tickKey, dot.learnedAtApply, dot.shape = nil, nil, nil
    local config = R.spells[R.EffectiveSpellID(dot.spellID) or R.SpellID(dot.spellID)]
    dot.noPandemic = config and config.pandemic == false or nil
    dot.rolling = config and config.rolling == true or nil
    dot.agonyRamp = config and config.agonyRamp == true or nil
    if config and config.permanentWindow and (dot.permanent or R.IsKnown(196103)) then
        dot.permanent = true
        dot.noPandemic = true
        dot.noRefreshCue = true
    end
    if dot.agonyRamp then
        dot.interval = (dot.interval and dot.interval > 0) and dot.interval or 2
        dot.maxStacks = agonyMaxStacks()
        dot.startStack = R.IsKnown(1260209) and 3 or 1 -- Sudden Onset starts Agony at 3 stacks.
    end
end

-- Apply Pandemic only to effects that support it; rolling DoTs add remaining damage to the new total.
function R.ApplyRefresh(dot, previous, now)
    if dot.rolling then
        if previous and previous.predictionOnly then
            local left = R.Remaining(previous, now)
            if left > 0 then dot.total = dot.total + left end
        end
        return
    end
    if dot.permanent or dot.noPandemic then return end
    if previous and previous.predictionOnly then
        local carry = math.min(math.max(0, previous.expiresAt - now), dot.duration * 0.3)
        dot.expiresAt = dot.expiresAt + carry
    end
    if dot.agonyRamp and previous and previous.predictionOnly and previous.agonyRamp then
        local carried = R.AgonyStacksAt(previous, now)
        if carried > (dot.startStack or 1) then dot.startStack = carried end
    end
end

-- What a fresh Agony (or any other DoT) does in all, for the segment of a copy no cast event announced.
function R.FreshTotal(spellID, total, duration, interval)
    if type(total) ~= "number" or total <= 0 or type(duration) ~= "number" or duration <= 0 then return total end
    local now = GetTime()
    local dot = { spellID = spellID, total = total, duration = duration, interval = interval,
        appliedAt = now, expiresAt = now + duration }
    R.Prepare(dot)
    return R.Remaining(dot, now)
end

function R.RefreshDue(dot, now)
    if dot.poison or dot.permanent or dot.noPandemic or dot.noRefreshCue then return false end
    local remaining = dot.expiresAt - now
    return remaining > 0 and remaining <= dot.duration * 0.3 + 0.001
end

function R.Remaining(dot, now)
    if dot.permanent then return dot.total end
    if dot.agonyRamp then
        local rem = math.max(0, math.min(dot.duration * 1.3, dot.expiresAt - now))
        if rem <= 0 then return 0 end
        local iv = (dot.interval and dot.interval > 0) and dot.interval or 2
        local maxS = dot.maxStacks or 8
        local totalTicks = math.max(1, dot.duration / iv)
        local perStackTick = dot.total / (totalTicks * maxS)
        local elapsed = math.max(0, now - (dot.appliedAt or now))
        local ticksElapsed = elapsed / iv
        local completed = math.floor(ticksElapsed)
        local inTick = ticksElapsed - completed
        local curStack = math.min(maxS, (dot.startStack or 1) + completed)
        local span = (rem / iv) + inTick
        local nFull = math.floor(span)
        local tail = span - nFull
        local stackTicks = agonySumTicks(curStack, nFull, maxS) + tail * math.min(maxS, curStack + nFull) - inTick * curStack
        return math.max(0, stackTicks * perStackTick)
    end
    return dot.total * math.max(0, math.min((dot.poison or dot.noPandemic) and 1 or 1.3,
        (dot.expiresAt - now) / dot.duration))
end
