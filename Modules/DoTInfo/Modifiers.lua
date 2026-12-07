-- UsefulPlatesAndTooltips module DoTInfo: combat damage modifiers and per-mob immunity memory (WoW: Forever).
-- Ported from Does It Die (Joe Greive, MIT; see LICENSE-DoesItDie.txt):
--   * ns.Crit   — DoT tick crit tracking, character-sheet prior blend, and optional "Count crits" estimate factor.
--   * ns.Amps   — target damage-amplifying debuffs (Hemorrhage, Curse of the Elements and replacing Warlock curses),
--                 avoid filtering, 30s unseen early-forget, and meter-learning doubt checks.
--   * ns.Immune — per-NPC-ID immunity memory when a DoT repeatedly drops without ticking or reporting IMMUNE.
--
-- Kept out of Core.lua to preserve modularity and stay under Lua 5.1's 200-local limit. Forever only.

local _, BIT = ...
local ns = BIT.Module("DoTInfo")

local PHYSICAL_SCHOOL = 1
local AMP_UNSEEN_SECONDS = 30
local IMMUNE_DROPS = 2
local MELEE_ONLY_AVOIDS = { DODGE = true, PARRY = true, DEFLECT = true }

local wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end

local isSecret = BIT.IsSecret

local function trace(msg)
    if ns.trace then ns.trace(msg) end
end

local function playerClass()
    if type(UnitClass) ~= "function" then return nil end
    local ok, _, token = pcall(UnitClass, "player")
    if ok and not isSecret(token) and type(token) == "string" then return token end
    return nil
end

---------------------------------------------------------------------------
-- Crits (ns.Crit)
---------------------------------------------------------------------------

local Crit = {
    spellMultiplier = 1.5,
    physicalMultiplier = 2,
    priorTicks = 10,
    keepTicks = 200,
    sheet = {},
    sheetReadAt = {},
}
ns.Crit = Crit

-- Character sheet crit chance (0-1) for a school: melee for Physical, else spell school crit.
-- Cached for 5 s so the last readable out-of-combat value survives combat when stats turn secret.
function Crit.SheetChance(school)
    local index = 0
    if school ~= PHYSICAL_SCHOOL then
        index = 2
        if type(school) == "number" then
            for i = 1, 6 do
                if school % (2 ^ (i + 1)) >= 2 ^ i then index = i + 1; break end
            end
        end
    end
    local now = GetTime()
    if not Crit.sheetReadAt[index] or now - Crit.sheetReadAt[index] > 5 then
        Crit.sheetReadAt[index] = now
        local ok, chance
        if index == 0 and type(GetCritChance) == "function" then
            ok, chance = pcall(GetCritChance)
        elseif index > 0 and type(GetSpellCritChance) == "function" then
            ok, chance = pcall(GetSpellCritChance, index)
        end
        if ok and not isSecret(chance) and type(chance) == "number" then
            Crit.sheet[index] = math.max(0, math.min(100, chance)) / 100
        end
    end
    return Crit.sheet[index] or 0
end

function Crit.Multiplier(school)
    return school == PHYSICAL_SCHOOL and Crit.physicalMultiplier or Crit.spellMultiplier
end

-- Empirical crit rate (0-1) for `name`, smoothed toward the character sheet's crit chance.
function Crit.Rate(name, school)
    local db = ns.db
    local seen = db and db.crits and name and db.crits[name]
    local ticks = seen and seen.ticks or 0
    local crits = seen and seen.crits or 0
    local prior = Crit.priorTicks
    return (crits + prior * Crit.SheetChance(school)) / (ticks + prior)
end

-- Records whether a tick crit; isCrit == nil means the flag was unreadable and is skipped.
function Crit.Note(dot, isCrit)
    local db = ns.db
    if not db or isCrit == nil or not dot or not dot.name then return end
    db.crits = db.crits or {}
    local seen = db.crits[dot.name]
    if not seen then
        seen = { ticks = 0, crits = 0 }
        db.crits[dot.name] = seen
    end
    seen.ticks = seen.ticks + 1
    if isCrit then seen.crits = seen.crits + 1 end
    if seen.ticks > Crit.keepTicks then
        seen.ticks, seen.crits = seen.ticks / 2, seen.crits / 2
    end
end

-- Expected remaining-damage multiplier: 1 unless "Count crits" is enabled.
function Crit.Factor(dot)
    local db = ns.db
    if not db or not db.countCrits or not dot then return 1 end
    return 1 + Crit.Rate(dot.name, dot.school) * (Crit.Multiplier(dot.school) - 1)
end

function Crit.Reset()
    if ns.db and ns.db.crits then wipe(ns.db.crits) end
    wipe(Crit.sheet)
    wipe(Crit.sheetReadAt)
end

---------------------------------------------------------------------------
-- Damage Amplifiers (ns.Amps)
---------------------------------------------------------------------------

local HEMORRHAGE_AFFECTS = { ["Garrote"] = true, ["Rupture"] = true }
local DAMAGE_AMPLIFIERS = {
    ["Hemorrhage"] = { bonus = 0.40, duration = 15, affects = HEMORRHAGE_AFFECTS, class = "ROGUE" },
    -- Forever's Curse of the Elements raises all Magic damage taken; bonusByID covers non-English clients.
    ["Curse of the Elements"] = {
        bonus = 0.04, duration = 300, magic = true, slot = "Curse", class = "WARLOCK", school = 32,
        bonusByID = { [440892] = 0.04, [1311676] = 0.06, [1311677] = 0.08, [1311680] = 0.10 },
    },
    -- Only one Warlock Curse per mob: other Curses overwrite Curse of the Elements without adding a bonus.
    ["Curse of Weakness"] = { bonus = 0, duration = 120, slot = "Curse", class = "WARLOCK", school = 32 },
    ["Curse of Recklessness"] = { bonus = 0, duration = 120, slot = "Curse", class = "WARLOCK", school = 32 },
    ["Curse of Tongues"] = { bonus = 0, duration = 30, slot = "Curse", class = "WARLOCK", school = 32 },
    ["Curse of Exhaustion"] = { bonus = 0, duration = 12, slot = "Curse", class = "WARLOCK", school = 32 },
}

if ns.registerNameTable then
    ns.registerNameTable(HEMORRHAGE_AFFECTS)
    ns.registerNameTable(DAMAGE_AMPLIFIERS)
end

local Amps = {}
ns.Amps = Amps

local ampsByTarget = {} -- [targetKey] = { [slot] = { name, factor, affects, magic, school, appliedAt, expiresAt, ... } }
local lastAmpCast       -- { key, slot, amp, previous, at, landedAt }

local function ampCovers(amp, dot)
    if amp.magic then return type(dot.school) == "number" and dot.school ~= PHYSICAL_SCHOOL end
    return amp.affects ~= nil and dot.name ~= nil and amp.affects[dot.name] == true
end

local function parseAmplifier(desc, spec, spellID)
    local bonus, duration = spec.bonus, spec.duration
    if spec.bonusByID and spellID and not isSecret(spellID) and spec.bonusByID[spellID] then
        bonus = spec.bonusByID[spellID]
    end
    if type(desc) == "string" and not isSecret(desc) then
        local pct = tonumber(desc:match("(%d+)%%%s+increased")) or tonumber(desc:match("damage taken by (%d+)%%"))
        if pct and pct > 0 and pct <= 100 and spec.bonus > 0 then bonus = pct / 100 end
        local secs = tonumber(desc:match("[Ll]asts (%d+%.?%d*) sec"))
        local mins = tonumber(desc:match("for (%d+%.?%d*) min"))
        if not secs and mins then secs = mins * 60 end
        if secs and secs > 0 then duration = secs end
    end
    return 1 + bonus, duration
end

-- Whether an avoid on the mob can belong to an amplifier cast.
-- Melee amps (no school) take any avoid; spell amps ignore melee avoids and avoids in another known school.
function Amps.OwnsAvoid(spellSchool, action, school)
    if not spellSchool then return true end
    if MELEE_ONLY_AVOIDS[action] then return false end
    if type(school) == "number" and not isSecret(school) and school ~= spellSchool then return false end
    return true
end

function Amps.Has(key)
    return key ~= nil and ampsByTarget[key] ~= nil
end

function Amps.HasActive(now)
    if lastAmpCast and now - lastAmpCast.at < 2 then return true end
    for _, amps in pairs(ampsByTarget) do
        for _, amp in pairs(amps) do
            if not amp.forgotten and amp.expiresAt > now then return true end
        end
    end
    return false
end

function Amps.Factor(dot, when)
    local amps = dot and dot.targetKey and ampsByTarget[dot.targetKey]
    if not amps then return 1 end
    local at = when or GetTime()
    local factor = 1
    for _, amp in pairs(amps) do
        if not amp.forgotten and at <= amp.expiresAt and ampCovers(amp, dot) then
            factor = factor * amp.factor
        end
    end
    return factor
end

-- True when a bonus forgotten early (amp.forgotten) may still be active on this DoT's mob,
-- so ticks there must not teach unbuffed tick sizes until the debuff would have expired.
function Amps.Doubtful(dot)
    local amps = dot and dot.targetKey and ampsByTarget[dot.targetKey]
    if not amps then return false end
    for _, amp in pairs(amps) do
        if amp.forgotten and amp.factor ~= 1 and ampCovers(amp, dot) then return true end
    end
    return false
end

function Amps.OnCast(key, spellID, name, desc, avoidedAction, avoidedSchool, targetKey)
    if not key or not name then return false end
    local spec = DAMAGE_AMPLIFIERS[name]
    if not spec then return false end
    if spec.class and playerClass() ~= spec.class then return false end
    if avoidedAction and Amps.OwnsAvoid(spec.school, avoidedAction, avoidedSchool) then
        trace(string.format("AVOID %s right before %s; skipped", avoidedAction, name))
        return true
    end
    local now = GetTime()
    local factor, duration = parseAmplifier(desc, spec, spellID)
    local slot = spec.slot or name
    ampsByTarget[key] = ampsByTarget[key] or {}
    local previous = ampsByTarget[key][slot]
    local amp = {
        name = name, factor = factor, affects = spec.affects, magic = spec.magic,
        school = spec.school, appliedAt = now, expiresAt = now + duration,
    }
    ampsByTarget[key][slot] = amp
    lastAmpCast = { key = key, slot = slot, amp = amp, previous = previous, at = now }
    trace(string.format("AMP %s (id %d): x%.2f for %gs%s", name, spellID, factor, duration,
        key ~= targetKey and (" on " .. tostring(key) .. ", the target when sent") or ""))
    return true
end

function Amps.OnAvoided(key, action, school, now, window)
    if not lastAmpCast or lastAmpCast.key ~= key then return end
    if now - lastAmpCast.at > window then
        lastAmpCast = nil
    elseif not lastAmpCast.landedAt and Amps.OwnsAvoid(lastAmpCast.amp.school, action, school) then
        local amps = ampsByTarget[key]
        if amps and amps[lastAmpCast.slot] == lastAmpCast.amp then
            amps[lastAmpCast.slot] = lastAmpCast.previous
            if next(amps) == nil then ampsByTarget[key] = nil end
            trace(string.format("AVOID %s (school %s) right after %s; %s", action, tostring(school),
                lastAmpCast.amp.name, lastAmpCast.previous and "keeping the earlier one" or "dropped"))
        end
        lastAmpCast = nil
    end
end

-- Spell amplifiers deal no damage, so a hit on the mob only confirms non-spell amps (e.g. Hemorrhage).
function Amps.OnHit(key, now)
    if lastAmpCast and lastAmpCast.key == key and not lastAmpCast.landedAt and not lastAmpCast.amp.school then
        lastAmpCast.landedAt = now
    end
end

function Amps.Housekeep(now, dotsByTarget, isObservable, matchWindow)
    for key, amps in pairs(ampsByTarget) do
        local idle = dotsByTarget[key] == nil
        for slot, amp in pairs(amps) do
            if now > amp.expiresAt + matchWindow then
                amps[slot] = nil
                trace("EXPIRE " .. amp.name)
            elseif amp.forgotten then
                -- Kept until expiry only so Amps.Doubtful blocks learning on that mob.
            elseif not idle then
                amp.seenAt = now
            elseif not amp.checkedAt or now - amp.checkedAt >= 1 then
                amp.checkedAt = now
                if isObservable(key) then
                    amp.seenAt = now
                elseif now - (amp.seenAt or amp.appliedAt) > AMP_UNSEEN_SECONDS then
                    amp.forgotten = true
                    trace(string.format("FORGET %s: no DoTs on its mob and not seen for %ds",
                        amp.name, AMP_UNSEEN_SECONDS))
                end
            end
        end
        if next(amps) == nil then ampsByTarget[key] = nil end
    end
end

function Amps.ClearKey(key)
    if key then ampsByTarget[key] = nil end
end

function Amps.ClearPending()
    lastAmpCast = nil
end

function Amps.Reset()
    wipe(ampsByTarget)
    lastAmpCast = nil
end

---------------------------------------------------------------------------
-- Per-NPC-Type Immunity Memory (ns.Immune)
---------------------------------------------------------------------------

local Immune = {}
ns.Immune = Immune

function Immune.Key(targetKey, name)
    if not name or type(ns.npcID) ~= "function" then return nil end
    local npc = ns.npcID(targetKey)
    return npc and (npc .. ":" .. name) or nil
end

function Immune.CheckOnCast(dot, targetKey, name)
    local db = ns.db
    if not db or not dot then return end
    local ik = Immune.Key(targetKey, name)
    dot.immuneKey = ik
    if ik and dot.ticksSeen == 0 and db.immune and (db.immune[ik] or 0) >= IMMUNE_DROPS then
        dot.doubtful = true
        trace(string.format("IMMUNE? %s never ticked on this creature type before (%s): waiting for its first tick",
            name, ik))
    end
end

function Immune.Forget(dot)
    local db = ns.db
    local ik = dot and dot.immuneKey
    if ik and db and db.immune and db.immune[ik] then
        db.immune[ik] = nil
        trace("IMMUNE forgotten: " .. ik .. " took a tick")
    end
end

function Immune.NoteDrop(dot)
    local db = ns.db
    local ik = dot and dot.immuneKey
    if ik and db and not dot.avoided then
        db.immune = db.immune or {}
        db.immune[ik] = (db.immune[ik] or 0) + 1
        trace(string.format("IMMUNE %s: %d of %d drops", ik, db.immune[ik], IMMUNE_DROPS))
    end
end

function Immune.Reset()
    if ns.db and ns.db.immune then wipe(ns.db.immune) end
end
