-- UsefulPlatesAndTooltips module DoTInfo: execute / finisher kill icon.
-- Ported from DoesItDie PR #39, #44, #48, #53, #103 and 1241c54 by Joe Greive (MIT; see LICENSE-DoesItDie.txt).
--
-- Shows the player's execute ability (Execute, Hammer of Wrath, Shadow Word: Death, Shadowburn) or finisher
-- (Ferocious Bite, Eviscerate) beside the target frame and enemy nameplates when its estimated hit would kill.
-- Uses the clipped-StatusBar secret-HP trick so target/nameplate health is never read in Lua. Loaded on both clients.

local _, BIT = ...
local ns = BIT.Module("DoTInfo")

local BAR_LENGTH = 10000
local UPDATE_INTERVAL = 0.2
local clearTable = BIT.ClearMap or function(t)
    for k in pairs(t) do t[k] = nil end
end
local hitCache = {}
local LEARN_RATIO_MIN, LEARN_RATIO_MAX = 0.5, 3
local LEARN_WEIGHT_CAP = 10
local LEARN_PRIOR_WEIGHT = 3
local OUTCOME_DELAY = 0.4
local OUTCOME_LOOKBACK = 0.25
local CRIT_SEPARATION = 0.1
local LEARN_VERSION = 2
local HIT_RING = 32
local SPELL_CRIT_MULTIPLIER, MELEE_CRIT_MULTIPLIER = 1.5, 2
local RAGE, ENERGY = 1, 3
local POWER_NAMES = { [RAGE] = "rage", [ENERGY] = "energy" }

-- Per class: English name and Classic Era spell IDs (highest rank first; Forever renumbers some ranks, so
-- findAbility checks IDs, name and the spellbook and picks the strongest known rank). Ferocious Bite base cost
-- is 25 energy on Forever (overridden live by C_Spell.GetSpellPowerCost when readable).
local EXECUTES = {
    WARRIOR = { name = "Execute", ids = { 163201, 280735, 20662, 20661, 20660, 20658, 5308 }, melee = true, mask = 1, power = RAGE, cost = 15 },
    DRUID = { name = "Ferocious Bite", ids = { 31018, 22829, 22828, 22827, 22568 }, melee = true, mask = 1, finisher = true,
        rendAndTear = true, power = ENERGY, cost = 25 },
    ROGUE = { name = "Eviscerate", ids = { 196819, 31016, 11300, 11299, 8624, 8623, 6762, 6761, 6760, 2098 }, melee = true,
        mask = 1, finisher = true },
    PALADIN = { name = "Hammer of Wrath", ids = { 24239, 24274, 24275 }, school = 2, mask = 2, projectile = true },
    PRIEST = { name = "Shadow Word: Death", ids = { 32379 }, school = 6, mask = 32 },
    WARLOCK = { name = "Shadowburn", ids = { 18871, 18870, 18869, 18868, 18867, 17877 }, school = 6, mask = 32 },
}

local db

local isSecret = BIT.IsSecret

local function readable(kind, fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if ok and not isSecret(v) and type(v) == kind then return v end
end

local function trace(msg)
    if ns.trace then ns.trace(msg) end
end

---------------------------------------------------------------------------
-- Ability discovery & estimate
---------------------------------------------------------------------------

local ability
local parseHit

local function knows(spellID)
    if type(IsPlayerSpell) == "function" then return readable("boolean", IsPlayerSpell, spellID) == true end
    return readable("boolean", IsSpellKnown, spellID) == true
end

local function spellbookIDs(names)
    local found = {}
    local SB = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or "spell"
    local future = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.FutureSpell
    for index = 1, 1000 do
        local id, name
        if SB and SB.GetSpellBookItemInfo then
            local info = readable("table", SB.GetSpellBookItemInfo, index, bank)
            if not info then break end
            if not isSecret(info.itemType) and info.itemType ~= "FUTURESPELL" and (not future or info.itemType ~= future)
                and (isSecret(info.isOffSpec) or info.isOffSpec ~= true) then
                id = not isSecret(info.spellID) and info.spellID or (not isSecret(info.actionID) and info.actionID or nil)
                name = not isSecret(info.name) and type(info.name) == "string" and info.name or nil
            end
        elseif GetSpellBookItemInfo then
            local ok, kind, spellID = pcall(GetSpellBookItemInfo, index, "spell")
            if not ok or isSecret(kind) or not kind then break end
            if kind == "SPELL" then id = spellID end
        else
            break
        end
        if type(id) == "number" and not isSecret(id) then
            name = name or readable("string", C_Spell and C_Spell.GetSpellName, id)
            if name and names[name] then found[#found + 1] = id end
        end
    end
    return found
end

local function findAbility()
    local _, class = UnitClass("player")
    local info = EXECUTES[class]
    if not info then return nil, nil, "class " .. tostring(class) .. " has none" end
    local names = { [info.name] = true }
    for _, id in ipairs(info.ids) do
        local name = readable("string", C_Spell and C_Spell.GetSpellName, id)
        if name then names[name] = true end
    end
    local candidates, seen = {}, {}
    local function add(id)
        if type(id) == "number" and not isSecret(id) and not seen[id] then
            seen[id] = true
            candidates[#candidates + 1] = id
        end
    end
    for _, id in ipairs(info.ids) do if knows(id) then add(id) end end
    for name in pairs(names) do
        local spell = C_Spell and C_Spell.GetSpellInfo and readable("table", C_Spell.GetSpellInfo, name)
        local id = spell and spell.spellID
        if type(id) == "number" and not isSecret(id) and knows(id) then add(id) end
    end
    local ok, fromBook = pcall(spellbookIDs, names)
    if ok then for _, id in ipairs(fromBook) do add(id) end end
    local best, bestHit, parts = nil, -1, {}
    for _, id in ipairs(candidates) do
        local low = parseHit(readable("string", C_Spell and C_Spell.GetSpellDescription, id), 5)
        parts[#parts + 1] = id .. "=" .. tostring(low)
        if (low or 0) > bestHit then best, bestHit = id, low or 0 end
    end
    if not best then return nil, nil, "none of " .. info.name .. "'s ranks known" end
    return best, info, table.concat(parts, " ")
end

local ABILITY_RETRY_SECONDS = 3
local lastAbilityTry, lastAbilityWhy = -math.huge, nil

local function updateAbility()
    lastAbilityTry = GetTime()
    local id, info, why = findAbility()
    if not id then
        ability = nil
        if why ~= lastAbilityWhy then
            lastAbilityWhy = why
            trace("EXEC no ability watched: " .. tostring(why))
        end
        return
    end
    if id == (ability and ability.spellID) then return end
    lastAbilityWhy = nil
    ability = { spellID = id, info = info,
        name = readable("string", C_Spell and C_Spell.GetSpellName, id) or info.name,
        icon = readable("number", C_Spell and C_Spell.GetSpellTexture, id)
            or readable("string", C_Spell and C_Spell.GetSpellTexture, id) or "Interface\\Icons\\INV_Sword_48" }
    trace(string.format("EXEC watching %s (%d); ranks known, low end at 5 points: %s", ability.name, id, why))
end

-- Strip thousands separators ("1,020", "1.020", "1 020", NBSP/NNBSP) and normalise decimal commas.
local function plainNumbers(desc)
    if ns.locale and ns.locale.plainNumbers then
        return ns.locale.plainNumbers(desc, "european")
    end
    local t = desc:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[A-Za-z0-9_]+:", ""):gsub("|r", "")
    t = t:gsub("\194\160", " "):gsub("\226\128\175", " ")
    local prev
    repeat
        prev = t
        t = t:gsub("%f[0-9]([1-9][0-9]*) ([0-9][0-9][0-9])%f[^0-9]", "%1%2")
        t = t:gsub("%f[0-9]([1-9][0-9]*)%.([0-9][0-9][0-9])%f[^0-9]", "%1%2")
        t = t:gsub("%f[0-9]([1-9][0-9]*),([0-9][0-9][0-9])%f[^0-9]", "%1%2")
    until t == prev
    return (t:gsub("([0-9]),([0-9])", "%1.%2"))
end

function parseHit(desc, points)
    if type(desc) ~= "string" or isSecret(desc) then return nil end
    desc = plainNumbers(desc)
    local perPower = desc:match("each extra point of %a+ into (%d+%.?%d*)")
    local rows, highest = {}, 0
    for line in desc:gmatch("[^\n]+") do
        local n, rowLow, rowHigh = line:match("(%d+)[^%d\n]-:%s*(%d+%.?%d*)%s*%-%s*(%d+%.?%d*)")
        if not n then n, rowLow, rowHigh = line:match("(%d+)[^%d\n]-:%s*(%d+%.?%d*)%s+to%s+(%d+%.?%d*)") end
        if not n then n, rowLow, rowHigh = line:match("(%d+)[^%d\n]-:%s*(%d+%.?%d*)%s+bis%s+(%d+%.?%d*)") end
        if not n then n, rowLow, rowHigh = line:match("(%d+)[^%d\n]-:%s*(%d+%.?%d*)%s+a%s+(%d+%.?%d*)") end
        if not n then n, rowLow, rowHigh = line:match("(%d+)[^%d\n]-:%s*(%d+%.?%d*)%s+à%s+(%d+%.?%d*)") end
        if not n then n, rowLow, rowHigh = line:match("(%d+)[^%d\n]-:%s*(%d+%.?%d*)%s+до%s+(%d+%.?%d*)") end
        if not n then n, rowLow = line:match("(%d+)[^%d\n]-:%s*(%d+%.?%d*)"); rowHigh = rowLow end
        n = tonumber(n)
        if n and rowLow then
            rows[n] = { tonumber(rowLow), tonumber(rowHigh) }
            highest = math.max(highest, n)
        end
    end
    if highest > 0 then
        local row = rows[math.max(1, math.min(points or 1, highest))] or rows[1] or rows[highest]
        return row[1], row[2], tonumber(perPower) or 0
    end
    local low, high = desc:match("(%d+%.?%d*) to (%d+%.?%d*)")
    if not low then low, high = desc:match("(%d+%.?%d*) bis (%d+%.?%d*)") end
    if not low then
        low = desc:match("(%d+%.?%d*)%s+%a+%s+damage") or desc:match("(%d+%.?%d*)%s+damage")
            or desc:match("(%d+%.?%d*)%s+[%a\195\164\182\188\132\150\156]*[Ss]chaden")
    end
    if not low then
        local plain = desc:gsub("%d+%.?%d*%s*%%", "")
        local _, firstEnd, firstNum = plain:find("(%d+%.?%d*)")
        if firstNum then
            low = firstNum
            local between, secondNum = plain:match("^([^%d%.]+)(%d+%.?%d*)", firstEnd + 1)
            if between and #between <= 8 then
                high = secondNum
            end
        end
    end
    low = tonumber(low)
    if not low then return nil end
    return low, tonumber(high) or low, tonumber(perPower) or 0
end

local function effectiveSpellID(spellID)
    local ov = readable("number", C_Spell and C_Spell.GetOverrideSpell, spellID)
    return (ov and ov > 0) and ov or spellID
end

local function hitOf(spellID, points)
    local eff = effectiveSpellID(spellID)
    local desc = readable("string", C_Spell and C_Spell.GetSpellDescription, eff)
    if not desc and eff ~= spellID then
        desc = readable("string", C_Spell and C_Spell.GetSpellDescription, spellID)
    end
    local ptsKey = points or 0
    local byPts = hitCache[eff]
    local cached = byPts and byPts[ptsKey]
    if cached and cached.desc == desc then
        return cached.low, cached.high, cached.perPower
    end
    local low, high, perPower = parseHit(desc, points)
    if not byPts then
        byPts = {}
        hitCache[eff] = byPts
    end
    byPts[ptsKey] = { desc = desc, low = low, high = high, perPower = perPower }
    return low, high, perPower
end

local function extraPower(spellID, info)
    if not info.power then return 0 end
    local power = readable("number", UnitPower, "player", info.power)
    if not power then return nil end
    local cost = info.cost or 0
    if type(BIT.SpellCostOfType) == "function" then
        local live = BIT.SpellCostOfType(spellID, info.power)
        if live ~= nil then cost = live end
    end
    return math.max(0, power - cost)
end

local function comboPoints()
    if type(ns.currentComboPoints) ~= "function" then return 1, false end
    local points, source = ns.currentComboPoints()
    if not points then return 1, false end
    return points, source == "read"
end

local function learnedRatio(spellID)
    local d = db or ns.db
    local saved = d and d.execRatios and d.execRatios[spellID]
    return saved and saved.ratio or 1
end

local function talentBonus(info, wantNames)
    if not (ns.Talents and ns.Talents.HitFactor) then return 1, "" end
    return ns.Talents.HitFactor("target", (ability and ability.name) or info.name, info.mask or 1, nil, wantNames and true or false)
end

-- PR #89/#93: rescale previously learned Ferocious Bite ratios once Rend and Tear's real rank is known.
local function rescaleOldRatios()
    local d = db or ns.db
    if not d or not ability or not ability.info.rendAndTear then return end
    if not (ns.Talents and ns.Talents.MigrateRendAndTear) then return end
    d.rendAndTearScaled = d.rendAndTearScaled or {}
    local by, entry = ns.Talents.MigrateRendAndTear(d.rendAndTearScaled.execute)
    if not by then return end
    d.rendAndTearScaled.execute = entry
    if by == 1 or not d.execRatios then return end
    local ids = { [ability.spellID] = true }
    for _, id in ipairs(ability.info.ids) do ids[id] = true end
    for id in pairs(ids) do
        local saved = d.execRatios[id]
        if saved and saved.ratio then
            trace(string.format("EXEC Rend and Tear: learned ratio %d %.3f -> %.3f", id, saved.ratio, saved.ratio * by))
            saved.ratio = math.floor(saved.ratio * by * 1000 + 0.5) / 1000
        end
    end
end

local function estimate(wantDesc)
    if not ability then return nil end
    local info, points = ability.info, nil
    if info.finisher then
        points = comboPoints()
        if points <= 0 then
            if wantDesc then
                return nil, string.format(BIT.L("%s: no combo points, so no icon."), ability.name)
            end
            return nil
        end
    end
    local low, _, perPower = hitOf(ability.spellID, points)
    if not low then
        if not wantDesc then
            local eff = effectiveSpellID(ability.spellID)
            if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, eff) end
            return nil
        end
        local eff = effectiveSpellID(ability.spellID)
        local okD, raw
        if C_Spell and C_Spell.GetSpellDescription then okD, raw = pcall(C_Spell.GetSpellDescription, eff) end
        local desc = okD and raw or nil
        if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, eff) end
        local shown = desc == nil and "nil" or isSecret(desc) and "secret"
            or (type(desc) == "string" and string.format("%q", desc:sub(1, 160)) or tostring(desc))
        return nil, string.format(BIT.L("%s: its tooltip has no damage number this addon can read."), ability.name)
            .. string.format(" (%d: %s)", eff, shown)
    end
    local extra = perPower > 0 and extraPower(ability.spellID, info) or 0
    rescaleOldRatios()
    local ratio = learnedRatio(ability.spellID)
    local bonus, bonusNames = talentBonus(info, wantDesc)
    local hit = (low + perPower * (extra or 0)) * ratio * bonus
    if not wantDesc then return hit end
    return hit, string.format("%s: %s%d%s x %.2f learned%s = %d", ability.name,
        points and string.format("%d point(s) ", points) or "", low,
        perPower > 0 and string.format(" + %d %s x %g", extra or 0, POWER_NAMES[info.power] or "power", perPower)
        or "", ratio, bonus ~= 1 and string.format(" x %.2f %s", bonus, bonusNames) or "", hit)
end

---------------------------------------------------------------------------
-- Learning from Blizzard's damage meter (Core/Meter.lua)
---------------------------------------------------------------------------

local tally = {}
local atSend = {}
-- Zero-GC ring buffer of recent Forever target hits in the ability's school (UNIT_COMBAT CRITICAL flag stays readable).
local hitAt, hitCrit, hitHead = {}, {}, 0

local function onTargetHit(action, flag, school)
    if ns.Retail or not ability or isSecret(action) or action ~= "WOUND" then return end
    if isSecret(school) or school ~= (ability.info.mask or 1) then return end
    local crit
    if not isSecret(flag) then
        if flag == "GLANCING" then return end
        crit = flag == "CRITICAL"
    end
    hitHead = (hitHead % HIT_RING) + 1
    hitAt[hitHead] = GetTime()
    hitCrit[hitHead] = crit
end

-- Whether the cast that succeeded at `at` crit, from the hit nearest to it (true/false), or nil when unclear/unseen.
local function critOfCastAt(at)
    local nearestIdx, nearestDist, window, parts = nil, nil, {}, {}
    for step = 1, HIT_RING do
        local i = ((hitHead + step - 1) % HIT_RING) + 1
        local t = hitAt[i]
        if t then
            local offset = t - at
            if offset >= -OUTCOME_LOOKBACK and offset <= OUTCOME_DELAY then
                window[#window + 1] = i
                local c = hitCrit[i]
                parts[#parts + 1] = string.format("%+.2f%s", offset, c == nil and " ?" or c and " crit" or "")
                local dist = math.abs(offset)
                if not nearestIdx or dist < nearestDist then nearestIdx, nearestDist = i, dist end
            end
        end
    end
    local seen = #parts > 0 and table.concat(parts, ", ") or "none"
    if not nearestIdx or hitCrit[nearestIdx] == nil then return nil, seen end
    local nearestCrit = hitCrit[nearestIdx]
    for _, j in ipairs(window) do
        if j ~= nearestIdx and hitCrit[j] ~= nearestCrit
            and math.abs(hitAt[j] - at) - nearestDist < CRIT_SEPARATION then
            return nil, seen
        end
    end
    return nearestCrit, seen
end

local function critMultiplier(info)
    if info.melee then return MELEE_CRIT_MULTIPLIER end
    return (ns.Retail or (BIT.IsRetail and BIT.IsRetail())) and 2 or SPELL_CRIT_MULTIPLIER
end

local function isAbilitySpell(spellID)
    if not ability or isSecret(spellID) or type(spellID) ~= "number" then return false end
    if spellID == ability.spellID or spellID == effectiveSpellID(ability.spellID) then return true end
    local base = readable("number", C_Spell and C_Spell.GetBaseSpell, spellID)
    return base ~= nil and base == ability.spellID
end

local function onCastSent(castGUID, spellID)
    if not isAbilitySpell(spellID) then return end
    if isSecret(castGUID) or type(castGUID) ~= "string" then return end
    local sent = { extra = extraPower(spellID, ability.info) or false, bonus = (talentBonus(ability.info)) }
    if ability.info.finisher then sent.points, sent.pointsRead = comboPoints() end
    atSend[castGUID] = sent
end

local function onCastSucceeded(castGUID, spellID)
    if not isAbilitySpell(spellID) then return end
    local sent = not isSecret(castGUID) and type(castGUID) == "string" and atSend[castGUID]
    if sent then atSend[castGUID] = nil end
    local info = ability.info
    local finisher = info.finisher
    local low, high, perPower = hitOf(spellID, sent and sent.points)
    if not low then return end
    local execID = ability.spellID
    local t = tally[execID] or { casts = 0, expected = 0 }
    tally[execID] = t
    t.casts = t.casts + 1
    local extra = sent and sent.extra
    -- Rage/energy unreadable at send (Forever hides it in combat): count none, as estimate() does, rather than
    -- skipping the fight. Finishers still require readable combo points (counted ones can undercount).
    if finisher and not (sent and sent.pointsRead and sent.points and sent.points > 0) then
        t.unclear = "combo points weren't readable at a cast (counted ones can be too few)"
    end
    local bonus = sent and sent.bonus or (talentBonus(info))
    local castExpected = ((low + high) / 2 + perPower * (extra or 0)) * bonus
    t.expected = t.expected + castExpected
    if not ns.Retail and C_Timer and type(C_Timer.After) == "function" then
        local at, name = GetTime(), ability.name
        local had = finisher and sent and sent.pointsRead and sent.points and sent.points > 1 and sent.points
        local mult = critMultiplier(info)
        C_Timer.After(OUTCOME_DELAY, function()
            if had then
                local nowCP = type(ns.liveApiComboPoints) == "function" and ns.liveApiComboPoints() or nil
                if nowCP and nowCP >= had then
                    t.casts = t.casts - 1
                    t.expected = t.expected - castExpected
                    t.missed = (t.missed or 0) + 1
                    trace(string.format("EXEC %s missed (still %d combo points): left out of learning", name, nowCP))
                    return
                end
            end
            local crit, seen = critOfCastAt(at)
            if crit == nil then
                if info.projectile and seen == "none" then
                    trace(string.format("EXEC %s: projectile still in flight (hits none), falling back to crit chance", name))
                    return
                end
                t.critUnclear = (t.critUnclear or 0) + 1
                t.unclear = t.unclear or "a cast's crit couldn't be told from the hits around it"
                trace(string.format("EXEC %s: crit or not unclear (hits %s), this fight won't be learned from", name, seen))
                return
            end
            t.knownBase = (t.knownBase or 0) + castExpected
            t.knownWithCrits = (t.knownWithCrits or 0) + castExpected * (crit and mult or 1)
            if crit then t.crits = (t.crits or 0) + 1 else t.normals = (t.normals or 0) + 1 end
            trace(string.format("EXEC %s %s (hits %s)", name, crit and "crit" or "hit, no crit", seen))
        end)
    end
end

local function critFactor(info)
    local chance
    if info.melee then
        chance = readable("number", GetCritChance)
    else
        chance = readable("number", GetSpellCritChance, info.school)
    end
    local multiplier = critMultiplier(info)
    return 1 + math.max(0, math.min(100, chance or 0)) / 100 * (multiplier - 1), chance
end

-- totals: { [spellID] = damage } from BIT.Meter.Totals (or array of { spellID, totalAmount } for tests).
local function learn(totalsOrSpells, counted)
    db = db or ns.db
    if not db then return 0 end
    db.execRatios = db.execRatios or {}
    local totals = {}
    if type(totalsOrSpells) == "table" then
        if #totalsOrSpells > 0 and type(totalsOrSpells[1]) == "table" then
            for _, sp in ipairs(totalsOrSpells) do
                if not isSecret(sp) and type(sp) == "table" and not isSecret(sp.spellID) and type(sp.spellID) == "number"
                    and not isSecret(sp.totalAmount) and type(sp.totalAmount) == "number" then
                    totals[sp.spellID] = sp.totalAmount
                end
            end
        else
            for id, amount in pairs(totalsOrSpells) do
                if type(id) == "number" and type(amount) == "number" and not isSecret(amount) then
                    totals[id] = amount
                end
            end
        end
    end
    local learned = 0
    for spellID, t in pairs(counted) do
        local name = readable("string", C_Spell and C_Spell.GetSpellName, spellID) or tostring(spellID)
        local total = totals[spellID]
        if t.unclear then
            trace(string.format("EXEC LEARN %s skipped: %s", name, t.unclear))
        elseif t.casts <= 0 then
            trace(string.format("EXEC LEARN %s skipped: every cast missed", name))
        elseif not total or total <= 0 then
            trace(string.format("EXEC LEARN %s skipped: no damage meter total (%d cast(s), all missed?)", name,
                t.casts))
        else
            local factor, chance = critFactor(ability and ability.info or {})
            local knownBase = t.knownBase or 0
            local denom = (t.knownWithCrits or 0) + math.max(0, t.expected - knownBase) * factor
            local ratio = denom > 0 and (total / denom) or 0
            if ratio < LEARN_RATIO_MIN or ratio > LEARN_RATIO_MAX then
                trace(string.format("EXEC LEARN %s skipped: meter %d over %d cast(s) is %.2fx the tooltip", name,
                    total, t.casts, ratio))
            else
                local old = db.execRatios[spellID]
                local base, weight = 1, LEARN_PRIOR_WEIGHT
                if old then base, weight = old.ratio or 1, math.min(old.weight or 0, LEARN_WEIGHT_CAP) end
                local blended = (base * weight + ratio * t.casts) / (weight + t.casts)
                db.execRatios[spellID] = { ratio = math.floor(blended * 1000 + 0.5) / 1000, weight = weight + t.casts }
                learned = learned + 1
                trace(string.format("EXEC LEARN %s: meter %d over %d cast(s)%s, %d crit, %d not, %d unclear "
                    .. "(at %s%%, x%.2f) = %.2fx the tooltip, saved %.3f", name, total, t.casts,
                    t.missed and string.format(" (%d missed, left out)", t.missed) or "", t.crits or 0,
                    t.normals or 0, t.critUnclear or 0, chance and string.format("%.1f", chance) or "?", factor,
                    ratio, db.execRatios[spellID].ratio))
            end
        end
    end
    return learned
end

local function learnAfterCombat(counted, triesLeft)
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        trace("EXEC LEARN skipped: a new fight started before the damage meter could be read")
        return
    end
    if not (BIT.Meter and type(BIT.Meter.Totals) == "function") then return end
    local damage, why = BIT.Meter.Totals(triesLeft <= 0)
    if not damage then
        if why == "wait" and triesLeft > 0 and C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(BIT.Meter.RETRY or 0.5, function() learnAfterCombat(counted, triesLeft - 1) end)
            return
        end
        trace("EXEC LEARN skipped: damage meter " .. (why == "wait" and "still empty or hidden" or tostring(why)))
        return
    end
    learn(damage, counted)
end

---------------------------------------------------------------------------
-- Target frame execute icon
---------------------------------------------------------------------------

local window, bar, icon, pulse = BIT.CreateKillIcon(
    UIParent, "UsefulPlatesAndTooltips_DoTInfoExecute",
    { fromAlpha = 1, toAlpha = 0.5, duration = 0.6, smoothing = "IN_OUT" })
window:SetFrameStrata("HIGH")
window:Hide()
if BIT.OwnOverlays then BIT.OwnOverlays[window] = true end

local testUntil
local lastAnchor, lastSize, lastX, lastY, lastIcon, lastPreview

local function place(anchor, preview)
    local size = db.execSize or 32
    local ox, oy = db.execOffsetX or 0, db.execOffsetY or 8
    if anchor == lastAnchor and size == lastSize and ox == lastX and oy == lastY
        and ability.icon == lastIcon and preview == lastPreview then
        return
    end
    lastAnchor, lastSize, lastX, lastY, lastIcon, lastPreview = anchor, size, ox, oy, ability.icon, preview
    window:SetFrameStrata(preview and "FULLSCREEN" or "HIGH")
    window:SetSize(size, size)
    bar:SetSize(BAR_LENGTH, size)
    icon:SetSize(size, size)
    icon:SetTexture(ability.icon)
    window:ClearAllPoints()
    window:SetPoint("BOTTOM", anchor, "TOP", ox, oy)
    pulse:Play()
end

local function targetDead()
    return readable("boolean", UnitIsDead, "target") == true
end

local function usable()
    if not (C_Spell and C_Spell.IsSpellUsable) then return true end
    return readable("boolean", C_Spell.IsSpellUsable, ability.spellID) ~= false
end

local function setBar(barObj, health, val)
    barObj:SetMinMaxValues(0, health)
    barObj:SetValue(val)
end

local lastTraced
local function update()
    if not ability and GetTime() - lastAbilityTry >= ABILITY_RETRY_SECONDS then updateAbility() end
    local anchor, visibilityFrame, preview
    if type(ns.killIconAnchor) == "function" then
        anchor, visibilityFrame, preview = ns.killIconAnchor()
    end
    if not (db.execShow and ability and anchor) then return window:Hide() end
    place(anchor, preview)
    if preview or (testUntil and GetTime() < testUntil) then
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(1)
        return window:Show()
    end
    if readable("boolean", UnitExists, "target") ~= true or targetDead() or readable("boolean", UnitCanAttack, "player", "target") == false then
        return window:Hide()
    end
    if visibilityFrame and readable("boolean", visibilityFrame.IsVisible, visibilityFrame) == false then
        return window:Hide()
    end
    if BIT.Frames then
        local covered
        if BIT.Frames.CoveredByWorldMap then
            local strata = type(window.GetFrameStrata) == "function" and readable("string", window.GetFrameStrata, window) or "MEDIUM"
            covered = BIT.Frames.CoveredByWorldMap(anchor or visibilityFrame, strata)
        elseif BIT.Frames.WorldMapOpen then
            covered = BIT.Frames.WorldMapOpen()
        end
        if covered then return window:Hide() end
    end
    local hit, how = estimate(db.debug)
    if not hit or not usable() then return window:Hide() end
    if how and how ~= lastTraced then
        lastTraced = how
        trace("EXEC estimate " .. how)
    end
    local ok = pcall(setBar, bar, UnitHealth("target"), hit)
    window:SetShown(ok)
end

---------------------------------------------------------------------------
-- Enemy nameplate execute icons
---------------------------------------------------------------------------

local PLATE_LEVEL_ABOVE, FALLBACK_LEVEL = 32, 200
local plateIcons = setmetatable({}, { __mode = "k" })
local shownHosts = {}
local spareHosts = {} -- swapped with shownHosts each pass to avoid per-pass table allocation
local EMPTY_PLATES = {}

local function plateIconFor(host, plate, healthBar, pooled)
    local p = plateIcons[host]
    if not p then
        local win, b, ic = BIT.CreateKillIcon(host)
        p = { window = win, bar = b, icon = ic }
        if pooled and type(host.HookScript) == "function" then
            host:HookScript("OnHide", function() p.window:Hide() end)
        end
        plateIcons[host] = p
    end
    if p.healthBar ~= healthBar then
        p.healthBar, p.layoutDirty = healthBar, true
        local strata = readable("string", healthBar.GetFrameStrata, healthBar)
        if strata then
            p.window:SetFrameStrata(strata)
            p.bar:SetFrameStrata(strata)
        end
        local level = readable("number", healthBar.GetFrameLevel, healthBar) or FALLBACK_LEVEL
        p.window:SetFrameLevel(math.min(level + PLATE_LEVEL_ABOVE, 9998))
        p.bar:SetFrameLevel(math.min(level + PLATE_LEVEL_ABOVE + 1, 9999))
    end
    local size = db.execPlateSize or 22
    local pos = db.execPlatePosition or "right"
    local ox, oy = db.execPlateOffsetX or 0, db.execPlateOffsetY or 0
    local rightPad = pos == "right" and BIT.Plate and type(BIT.Plate.RightEdgeOffset) == "function"
        and BIT.Plate.RightEdgeOffset(plate, healthBar) or 4
    if p.layoutDirty or p.size ~= size or p.pos ~= pos or p.ox ~= ox or p.oy ~= oy
        or p.rightPad ~= rightPad or p.texture ~= ability.icon then
        p.layoutDirty = false
        p.size, p.pos, p.ox, p.oy, p.rightPad, p.texture = size, pos, ox, oy, rightPad, ability.icon
        p.window:SetSize(size, size)
        p.bar:SetSize(BAR_LENGTH, size)
        p.icon:SetSize(size, size)
        p.icon:SetTexture(ability.icon)
        p.window:ClearAllPoints()
        if not pcall(BIT.AnchorAroundBar, p.window, healthBar, pos, ox, oy, 4, 4, 4, rightPad) then
            p.window:ClearAllPoints()
            pcall(BIT.AnchorAroundBar, p.window, host, pos, ox, oy, 4, 4, 4, 4)
        end
    end
    return p
end

local function drawPlateIcon(host, plate, healthBar, pooled, health, hit)
    local p = plateIconFor(host, plate, healthBar, pooled)
    local ok = pcall(setBar, p.bar, health, hit)
    p.window:SetShown(ok)
    shownHosts[host] = ok or nil
    if ok then
        local readableHealth = not isSecret(health) and type(health) == "number" and health or nil
        p.active = readableHealth ~= nil and readableHealth > 0 and hit >= readableHealth
    else
        p.active = false
    end
end

local function updatePlate(unit, plate, targetPlate, testing, sharedHit)
    if readable("boolean", UnitIsDead, unit) == true then return end
    if readable("boolean", UnitCanAttack, "player", unit) == false then return end
    local isTarget = not isSecret(plate) and not isSecret(targetPlate) and targetPlate ~= nil and plate == targetPlate
    if ability.info.finisher and not isTarget then return end
    local healthBar = ns.plateHealthBar(plate, unit)
    if not healthBar then return end
    local host = BIT.Plate and BIT.Plate.WidgetHost and BIT.Plate.WidgetHost(plate) or plate
    if testing then return drawPlateIcon(host, plate, healthBar, host ~= plate, 1, 1) end
    if not sharedHit or (isTarget and not usable()) then return end
    drawPlateIcon(host, plate, healthBar, host ~= plate, UnitHealth(unit), sharedHit)
end

local function updatePlates()
    local previousHosts = shownHosts
    clearTable(spareHosts)
    shownHosts = spareHosts
    spareHosts = previousHosts -- swap upfront so a pcall error below can't alias both tables
    if db.execShow and db.execPlates and ability and ns.plateHealthBar then
        local preview = ns.platePreview and ns.platePreview()
        if preview then drawPlateIcon(preview.plate, preview.plate, preview.healthBar, false, 1, 1) end
        if C_NamePlate and C_NamePlate.GetNamePlateForUnit and db.nameplateMode ~= "off" then
            local testing = testUntil and GetTime() < testUntil
            local sharedHit = not testing and estimate(false) or nil
            local okTarget, targetPlate = pcall(C_NamePlate.GetNamePlateForUnit, "target")
            if not okTarget or isSecret(targetPlate) or type(targetPlate) ~= "table" then targetPlate = nil end
            if testing or sharedHit then
                for unit in pairs(BIT.Plate and BIT.Plate.VisibleUnits or EMPTY_PLATES) do
                    if readable("boolean", UnitExists, unit) == true then
                        local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
                        if not ok or isSecret(plate) or type(plate) ~= "table" then plate = nil end
                        local forbidden = plate and (readable("boolean", plate.IsForbidden, plate) == true)
                        if plate and not forbidden then updatePlate(unit, plate, targetPlate, testing, sharedHit) end
                    end
                end
            end
        end
    end
    for host in pairs(previousHosts) do
        if not shownHosts[host] and plateIcons[host] then
            plateIcons[host].window:Hide()
            plateIcons[host].active = false
        end
    end
end

function ns.HasPlateExecute(plate)
    if not (db and db.execShow and db.execPlates and ability and type(plate) == "table") then return false, 0 end
    if (db.execPlatePosition or "right") ~= "right" then return false, 0 end
    local host = BIT.Plate and BIT.Plate.WidgetHost and BIT.Plate.WidgetHost(plate) or plate
    local p = plateIcons[host]
    if p and shownHosts[host] and p.active then
        return true, p.size or db.execPlateSize or 22
    end
    return false, 0
end

-- While DoTInfo sleeps (Core.lua idle), hide plate icons so frozen ones can't linger on recycled plates.
local function hidePlateIcons()
    for host in pairs(shownHosts) do
        if plateIcons[host] then
            plateIcons[host].window:Hide()
            plateIcons[host].active = false
        end
    end
    clearTable(shownHosts)
end

local events = CreateFrame("Frame")
local driver = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("SPELLS_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
if not ns.Retail then events:RegisterUnitEvent("UNIT_COMBAT", "target") end
events:SetScript("OnEvent", function(self, event, ...)
    if ns.off then
        self:UnregisterAllEvents()
        driver:SetScript("OnUpdate", nil)
        driver:Hide()
        window:Hide()
        return
    end
    db = ns.db
    if not db then return end
    if event == "UNIT_COMBAT" then
        local _, action, flag, _, school = ...
        onTargetHit(action, flag, school)
    elseif event == "PLAYER_LOGIN" or event == "SPELLS_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
        if not ns.Retail and (db.execLearnVersion or 1) < LEARN_VERSION then
            if db.execRatios and next(db.execRatios) then
                trace("EXEC learned ratios forgotten once: crits are now read cast by cast")
            end
            db.execRatios, db.execLearnVersion = {}, LEARN_VERSION
        end
        updateAbility()
    elseif event == "UNIT_SPELLCAST_SENT" then
        local _, _, castGUID, spellID = ...
        onCastSent(castGUID, spellID)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, castGUID, spellID = ...
        onCastSucceeded(castGUID, spellID)
    elseif event == "PLAYER_REGEN_ENABLED" then
        local counted = tally
        tally, atSend = {}, {}
        if next(counted) == nil then return end
        if C_Timer and type(C_Timer.After) == "function" then
            local retry = BIT.Meter and BIT.Meter.RETRY or 0.5
            local tries = BIT.Meter and BIT.Meter.TRIES or 20
            C_Timer.After(retry, function() learnAfterCombat(counted, tries) end)
        end
    end
end)

local sinceUpdate = 0
if ns.addDriver then ns.addDriver(driver) end
driver:SetScript("OnHide", hidePlateIcons)
driver:SetScript("OnUpdate", function(self, elapsed)
    if ns.off then
        events:UnregisterAllEvents()
        self:SetScript("OnUpdate", nil)
        self:Hide()
        window:Hide()
        return
    end
    sinceUpdate = sinceUpdate + elapsed
    if sinceUpdate < UPDATE_INTERVAL then return end
    sinceUpdate = 0
    db = ns.db
    if not db then return end
    if not db.execShow then
        if window:IsShown() then window:Hide() end
        if next(shownHosts) ~= nil then hidePlateIcons() end
        return
    end
    local ok, err = pcall(update)
    if ok then ok, err = pcall(updatePlates) end
    if not ok then
        window:Hide()
        local safeErr = (not isSecret(err) and (type(err) == "string" or type(err) == "number")) and err or "restricted"
        if safeErr ~= lastTraced then
            lastTraced = safeErr
            trace("EXEC error: " .. tostring(safeErr))
        end
    end
end)
if BIT.Perf then
    BIT.Perf.Watch(events, "OnEvent", "DoTInfo.exec")
    BIT.Perf.Watch(driver, "OnUpdate", "DoTInfo.exec")
end

-- /dotinfo exec: what's watched and estimated, and the icon shown for 5 seconds to check its position.
function ns.executeCommand()
    db = ns.db
    updateAbility()
    if not ability then
        ns.print(BIT.L("No execute ability found (Execute, Hammer of Wrath, Shadow Word: Death, Shadowburn, Ferocious Bite or Eviscerate)."))
        return
    end
    local hit, how = estimate(true)
    ns.print(how or BIT.L("No estimate."))
    if db and not db.execShow then ns.print(BIT.L("The execute icon is switched off (Kill icon tab).")) end
    testUntil = GetTime() + 5
    trace("EXEC test: " .. tostring(how))
end

function ns.forgetExecuteLearning()
    if ns.db and ns.db.execRatios then wipe(ns.db.execRatios) end
end

ns.execute = { plateIcons = plateIcons, parseHit = parseHit, learn = learn, estimate = estimate, updateAbility = updateAbility,
    takeTally = function() local t = tally; tally = {}; return t end }
