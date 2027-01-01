-- UsefulPlatesAndTooltips module HealPrediction: the heals over time you cast, which the client's own incoming-heal
-- projection leaves out (UnitGetIncomingHeals covers direct heals only). When a cast of yours that heals over time
-- succeeds, the amount the spell's description promises is remembered for the friendly it was cast on and handed to
-- the overlay as a second segment behind the direct heal: an estimate, drawn for the next few seconds of the effect
-- and then left to run out. Readable own buffs also recover existing effects and their actual expiry;
-- when aura data is hidden, the last known effect or cast estimate is retained.
local _, BIT = ...
local ns = BIT.Module("HealPrediction")

local Hots = {}
ns.Hots = Hots

local MAX_PENDING_SECONDS = 15 -- a SENT without its SUCCEEDED is forgotten after this

local isSecret = BIT.IsSecret or function(v) return type(issecretvalue) == "function" and issecretvalue(v) or false end

local function ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok or isSecret(a) then return nil end
    if isSecret(b) then return nil end
    return a, b
end

local function plainName(name)
    if isSecret(name) or type(name) ~= "string" or name == "" then return nil end
    return (name:gsub("%s+", ""))
end

local function fullName(unit)
    local fn = UnitFullName or UnitName
    if type(fn) ~= "function" then return nil end
    local ok, name, realm = pcall(fn, unit)
    if not ok or isSecret(name) then return nil end
    name = plainName(name)
    if not name then return nil end
    if name:find("-", 1, true) then return name end
    if isSecret(realm) then realm = nil end
    realm = plainName(realm) or plainName(ask(GetNormalizedRealmName)) or plainName(ask(GetRealmName))
    if realm then return name .. "-" .. realm end
    return name
end

local function isPlateToken(unit)
    return type(unit) == "string" and unit:sub(1, 9) == "nameplate" and unit:match("^nameplate%d+$") ~= nil
end

local function isGroupToken(unit)
    if type(unit) ~= "string" then return false end
    local c = unit:sub(1, 1)
    if c == "r" then return unit:match("^raid%d+$") ~= nil end
    if c == "p" then return unit:match("^party%d+$") ~= nil end
    return false
end

local function plateTokenFor(unit)
    if isSecret(unit) or type(unit) ~= "string" then return nil end
    if isPlateToken(unit) then return unit end
    if type(C_NamePlate) == "table" and type(C_NamePlate.GetNamePlateForUnit) == "function" then
        local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
        if ok and not isSecret(plate) and type(plate) == "table" then
            local tok = plate.namePlateUnitToken
            if (isSecret(tok) or not isPlateToken(tok))
                and not isSecret(plate.UnitFrame) and type(plate.UnitFrame) == "table" then
                tok = plate.UnitFrame.unit
            end
            if not isSecret(tok) and isPlateToken(tok) then
                return tok
            end
        end
    end
    return nil
end

local function unitIdentity(unit)
    local guid = ask(UnitGUID, unit)
    if type(guid) ~= "string" then guid = nil end
    local playerName = (unit == "player" or ask(UnitIsPlayer, unit) == true) and fullName(unit) or nil
    local plateToken = plateTokenFor(unit)
    if guid == nil and plateToken then
        local pg = ask(UnitGUID, plateToken)
        if type(pg) == "string" then guid = pg end
    end
    -- Only scan visible nameplates via UnitIsUnit for non-player, non-pet, non-plate, non-group
    -- tokens whose playerName and plate could not be resolved directly (never scan enemy plates
    -- for player, pet, raid1..40, or party1..4).
    if guid == nil and playerName == nil and plateToken == nil and not isSecret(unit) and type(unit) == "string"
        and unit ~= "player" and unit ~= "pet" and not isPlateToken(unit) and not isGroupToken(unit)
        and type(UnitIsUnit) == "function" then
        local visible = BIT.Plate and BIT.Plate.VisibleUnits
        if type(visible) == "table" then
            for plateUnit in pairs(visible) do
                if not isSecret(plateUnit) and type(plateUnit) == "string" and ask(UnitIsUnit, plateUnit, unit) == true then
                    local pg = ask(UnitGUID, plateUnit)
                    if type(pg) == "string" then guid = pg break end
                end
            end
        else
            for i = 1, 40 do
                local plateUnit = "nameplate" .. i
                if ask(UnitIsUnit, plateUnit, unit) == true then
                    local pg = ask(UnitGUID, plateUnit)
                    if type(pg) == "string" then guid = pg break end
                end
            end
        end
    end
    local plateKey = plateToken and ("plate:" .. plateToken) or nil
    local fallbackKey = (unit == "player" or unit == "pet") and unit or nil
    return guid or playerName or plateKey or fallbackKey, playerName, plateKey
end

local function debugValue(value)
    if isSecret(value) then return "SECRET" end
    return tostring(value)
end

local function debugIdentity(unit)
    local okName, name, realm = pcall(UnitName, unit)
    local okFull, full, fullRealm = pcall(UnitFullName, unit)
    local okGUID, guid = pcall(UnitGUID, unit)
    return string.format("%s: UnitName=%s/%s UnitFullName=%s/%s GUID=%s exists=%s",
        unit, okName and debugValue(name) or "error", debugValue(realm),
        okFull and debugValue(full) or "error", debugValue(fullRealm),
        okGUID and debugValue(guid) or "error", debugValue(ask(UnitExists, unit)))
end

local sent = {}    -- [castGUID or spellID] = { key, name (player alias, realm included), at }
local lastSent = "none"
local lastSentIdentity = "none"
local active = {}  -- [GUID or player full name] = { [spell name or ID] = { total, duration, expiresAt } }
local activeBandageUntil, activeBandageKey = 0, nil
local reportedErrors = {}
local function report(message)
    local db = ns._settings and ns._settings()
    if not db or db.debug ~= true then return end
    if reportedErrors[message] then return end
    reportedErrors[message] = true
    BIT.Say("HealPrediction: " .. message)
end

local function settings()
    return ns._settings and ns._settings() or nil
end

local function spellData()
    local module = BIT.modules and BIT.modules.SpellDamageInfo
    if type(module) ~= "table" or type(module.ComputeHot) ~= "function" then return nil end
    return module
end

local function plainPositive(v)
    return not isSecret(v) and type(v) == "number" and v > 0 and v < math.huge and v == v
end

-- Food, drink and bandages: the effect of an item ("Restores 59 health over 18 sec. Must remain seated while eating.",
-- "Restores 2% of your health per second for 25 sec.", "Heals 66 damage over 6 sec.") runs like a heal over time while
-- active. SpellDamageInfo reads such a text (ComputeConsumable), scaling percentage amounts to `unit`. An instant potion
-- has no over-time part and gives nothing here. Returns { total, duration, mana, manaDuration, consumable }, family, selfOnly.
local function consumable(module, spellID, unit)
    if type(module.ComputeConsumable) ~= "function" then return end
    local ok, view, name, selfOnly = pcall(module.ComputeConsumable, spellID, unit)
    if not ok or type(view) ~= "table" then return end
    local entry = { consumable = true }
    local hot, mana = view.hot, view.manaOverTime
    if type(hot) == "table" and plainPositive(hot.total) and plainPositive(hot.duration) then
        entry.total, entry.duration = hot.total, hot.duration
    end
    if type(mana) == "table" and plainPositive(mana.total) and plainPositive(mana.duration) then
        entry.mana, entry.manaDuration = mana.total, mana.duration
        entry.duration = math.max(entry.duration or 0, mana.duration)
    end
    if not entry.total and not entry.mana then return end
    local family = (not isSecret(name) and type(name) == "string" and name ~= "") and name or spellID
    return entry, family, selfOnly ~= false
end

local NOT_HOT = {}
local CONSUMABLE_HIT = {}
local estimateMemo, consumableMemo, petMemo, castMemo = {}, {}, {}, {}
local auraCache, dirtyAuras = {}, {}
local AURA_CACHE_TTL = 1.0

local clearMap = BIT.ClearMap or function(t)
    for k in pairs(t) do t[k] = nil end
end

local function clearEstimateMemo()
    clearMap(estimateMemo)
    clearMap(consumableMemo)
    clearMap(petMemo)
    clearMap(castMemo)
end

-- allowSelf: the player's own buffs and casts (self-only HoTs + self-only food/drink).
-- allowPet: the pet's own buffs and casts (Mend Pet).
-- unit: optional unit token so percentage consumables (e.g. Winter Veil Roast) scale to that unit's max HP.
-- Returns a read-only template (total, duration, consumable, mana, manaDuration),
-- its family, whether consumable, and fixed recipient ("self" | "pet" | nil).
local function estimate(spellID, allowSelf, allowPet, unit)
    local memo = (allowSelf and allowPet and castMemo)
        or (allowSelf and consumableMemo)
        or (allowPet and petMemo)
        or estimateMemo
    local hit = memo[spellID]
    if hit ~= nil then
        if hit == NOT_HOT then return nil end
        if hit == CONSUMABLE_HIT then
            local module = spellData()
            if not module then return nil end
            local entry, resolvedFamily, selfOnly = consumable(module, spellID, unit)
            if not entry or (selfOnly and not allowSelf) then return nil end
            return entry, resolvedFamily, true, selfOnly and "self" or nil
        end
        return hit[1], hit[2], hit[3], hit[4]
    end
    local module = spellData()
    if not module then return end
    local ok, hot, family, recipient = pcall(module.ComputeHot, spellID, allowSelf, allowPet)
    if not ok then report("HoT estimate failed for spell " .. spellID .. ": " .. tostring(hot)) return end
    local entry, resolvedFamily, isCons, fixedRecipient
    if type(hot) ~= "table" then
        local selfOnly
        entry, resolvedFamily, selfOnly = consumable(module, spellID, unit)
        if entry then
            memo[spellID] = CONSUMABLE_HIT
            if selfOnly and not allowSelf then return nil end
            return entry, resolvedFamily, true, selfOnly and "self" or nil
        end
    else
        if isSecret(hot.total) or isSecret(hot.duration) then return end
        local total, duration = tonumber(hot.total), tonumber(hot.duration)
        if not total or not duration or total <= 0 or duration <= 0
            or total ~= total or duration ~= duration or total == math.huge or duration == math.huge then
            report("Invalid HoT estimate for spell " .. spellID)
            memo[spellID] = NOT_HOT
            return
        end
        if isSecret(family) or type(family) ~= "string" or family == "" then family = spellID end
        local expiryHeal = plainPositive(hot.expiryHeal) and hot.expiryHeal or nil
        entry, resolvedFamily, isCons, fixedRecipient = { total = total, duration = duration, expiryHeal = expiryHeal }, family, false, recipient
    end
    if not entry then
        memo[spellID] = NOT_HOT
        return nil
    end
    memo[spellID] = { entry, resolvedFamily, isCons, fixedRecipient }
    return entry, resolvedFamily, isCons, fixedRecipient
end

local function cacheUnreadableAura(unit, cached, list, now)
    if not cached then
        cached = {}
        auraCache[unit] = cached
    end
    cached.spare = list
    cached.at = now
    cached.unreadable = true
end

-- Out-of-combat scan for another player's own food/bandage buffs on party, raid, target or
-- friendly nameplates so teammates eating food (e.g. Winter Veil Roast) show on their bars too.
-- Only reads consumables (never another healer's HoTs) and never invalidates the primary cache.
local function scanOtherConsumables(unit, fn, list, entryPool, now)
    local module = spellData()
    if not module or type(module.ComputeConsumable) ~= "function" then return entryPool end
    for i = 1, 40 do
        local id, source, duration, expires, applications
        if type(fn) == "function" then
            local ok, data = pcall(fn, unit, i, "HELPFUL")
            if not ok or isSecret(data) or data == nil or type(data) ~= "table" then break end
            id, source, duration, expires, applications =
                data.spellId, data.sourceUnit, data.duration, data.expirationTime, data.applications
        else
            local ok, name, _, count, _, dur, exp, src, _, _, sid = pcall(UnitBuff, unit, i)
            if not ok or isSecret(name) or name == nil then break end
            id, source, duration, expires, applications = sid, src, dur, exp, count
        end
        if not isSecret(id) and type(id) == "number" and not isSecret(source)
            and source ~= "player" and ask(UnitIsUnit, source, "player") ~= true
            and not isSecret(duration) and not isSecret(expires)
            and type(duration) == "number" and type(expires) == "number"
            and duration > 0 and duration < math.huge and expires < math.huge and expires > now then
            local tmpl, family = consumable(module, id, unit)
            if tmpl and tmpl.total and list[family] == nil then
                local total = tmpl.total
                if type(applications) == "number" and not isSecret(applications)
                    and applications > 1 and applications < math.huge then
                    total = total * applications
                end
                if not entryPool then entryPool = {} end
                local slot = entryPool[family]
                if not slot then slot = {}; entryPool[family] = slot end
                slot.total = total
                slot.duration = tmpl.duration
                slot.mana = nil
                slot.manaDuration = nil
                slot.consumable = true
                slot.expiresAt = expires
                list[family] = slot
            end
        end
    end
    return entryPool
end

local function isRetailClient()
    return BIT.IsRetail ~= nil and BIT.IsRetail() == true
end

local HEALER_CLASSES = {
    DRUID = true, PRIEST = true, SHAMAN = true, PALADIN = true, MONK = true, EVOKER = true,
}
-- Non-healer classes on Classic/Forever cannot cast HoT buffs on party/raid/other units during combat
-- (bandages and Mend Pet/Health Funnel are tracked via channels/pet). Retail keeps scanning for pet HoTs like Spirit Mend.
local function playerCanHealOthers()
    if isRetailClient() then return true end
    local cls = BIT.PlayerClass and BIT.PlayerClass() or nil
    if type(cls) ~= "string" or cls == "" then
        local _, c = ask(UnitClass, "player")
        cls = c
    end
    if type(cls) ~= "string" or cls == "" then return true end
    return HEALER_CLASSES[cls] == true
end

local function spellNameByID(spellID)
    local fn = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
    return ask(fn, spellID)
end

-- Forever active HoT buffs whose spell record carries an empty Description_lang (only an aura tooltip).
-- Live tooltip parsing runs first so talents/gear/buffs are captured; linked spells and DB2 base+coeff
-- serve as a secret-safe fallback when C_TooltipInfo is unavailable.
local AURA_ONLY_HOTS = {
    -- Disc Priest Contingency Plan triggered HoTs (5 ranks, 15s, 3s tick, 0.20 coeff/tick)
    [1277456] = { base = 25,  coeff = 0.20, tick = 3, duration = 15 },
    [1277457] = { base = 40,  coeff = 0.20, tick = 3, duration = 15 },
    [1277458] = { base = 56,  coeff = 0.20, tick = 3, duration = 15 },
    [1277459] = { base = 102, coeff = 0.20, tick = 3, duration = 15 },
    [1277460] = { base = 134, coeff = 0.20, tick = 3, duration = 15 },
    -- Priest Tier 2 (8pc) Greater Heal Renew (Rank 5 Renew equivalent, 15s, 3s tick)
    [22009]   = { linkedSpellID = 6078, base = 63, coeff = 0.20, tick = 3, duration = 15 },
    -- Priest Lightwell Renew (3 ranks, 10s, 2s tick, 0 coeff)
    [7001]    = { base = 160, coeff = 0,    tick = 2, duration = 10 },
    [27873]   = { base = 233, coeff = 0,    tick = 2, duration = 10 },
    [27874]   = { base = 320, coeff = 0,    tick = 2, duration = 10 },
}

local function normalizeAuraTooltip(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[A-Za-z0-9_]+:", ""):gsub("|r", "")
        :gsub("\194\160", " "):gsub("\226\128\175", " ")
    local prev
    repeat
        prev = text
        text = text:gsub("%f[0-9]([1-9][0-9]*) ([0-9][0-9][0-9])%f[^0-9]", "%1%2")
        text = text:gsub("%f[0-9]([1-9][0-9]*)%.([0-9][0-9][0-9])%f[^0-9]", "%1%2")
        text = text:gsub("%f[0-9]([1-9][0-9]*),([0-9][0-9][0-9])%f[^0-9]", "%1%2")
    until text == prev
    text = text:gsub("([0-9]),([0-9])", "%1.%2")
    return (text:gsub("%d+%.?%d*%s*%%", ""))
end

local function readAuraTickFromTooltip(unit, instanceID)
    local getter = C_TooltipInfo and C_TooltipInfo.GetUnitAuraByAuraInstanceID
    if type(getter) ~= "function" or not plainPositive(instanceID) then return nil end
    local ok, data = pcall(getter, unit, instanceID)
    if not ok or isSecret(data) or type(data) ~= "table" or isSecret(data.lines) or type(data.lines) ~= "table" then
        return nil
    end
    local lines = {}
    for _, line in ipairs(data.lines) do
        if isSecret(line) or type(line) ~= "table" or isSecret(line.leftText) then return nil end
        if type(line.leftText) == "string" then lines[#lines + 1] = line.leftText end
    end
    local text = normalizeAuraTooltip(table.concat(lines, "\n")):lower()
    local amt, iv = text:match("(%d+%.?%d*)[^%d\n]-every%s+(%d+%.?%d*)%s*sec")
    if not amt then
        iv, amt = text:match("alle%s+(%d+%.?%d*)%s*sek%.?[^%d\n]+(%d+%.?%d*)")
    end
    if not amt then
        amt, iv = text:match("(%d+%.?%d*)[^%d\n]-alle%s+(%d+%.?%d*)%s*sek")
    end
    if not amt then
        amt, iv = text:match("(%d+%.?%d*)[^%d\n]-раз в%s+(%d+%.?%d*)%s*сек")
    end
    amt, iv = tonumber(amt), tonumber(iv)
    if plainPositive(amt) and plainPositive(iv) then return amt, iv end
    return nil
end

local function auraOnlyEstimate(unit, id, aura, isSelf, isPet)
    if isRetailClient() then return nil end
    local spec = AURA_ONLY_HOTS[id]
    if not spec then return nil end
    local dur = (aura and plainPositive(aura.duration)) and aura.duration or spec.duration
    local family = spellNameByID(id)
    if type(family) ~= "string" or family == "" then family = id end
    local tickAmt, interval = readAuraTickFromTooltip(unit, aura and aura.auraInstanceID)
    if tickAmt and interval then
        local ticks = math.floor(dur / interval + 0.5)
        if ticks >= 1 then
            return { total = tickAmt * ticks, duration = dur }, family
        end
    end
    if spec.linkedSpellID then
        local linked = estimate(spec.linkedSpellID, isSelf, isPet, unit)
        if linked and linked.total and linked.duration then
            return { total = linked.total, duration = linked.duration }, family
        end
    end
    local ticks = math.floor(dur / spec.tick + 0.5)
    if ticks < 1 then return nil end
    local module = spellData()
    local bh = (module and type(module.HealingBonus) == "function" and ask(module.HealingBonus)) or 0
    local total = (spec.base + (plainPositive(bh) and bh or 0) * spec.coeff) * ticks
    if total > 0 and total < math.huge then
        return { total = total, duration = dur }, family
    end
    return nil
end

local function auraHots(unit)
    local fn = C_UnitAuras and (C_UnitAuras.GetBuffDataByIndex or C_UnitAuras.GetAuraDataByIndex)
    if type(fn) ~= "function" and type(UnitBuff) ~= "function" then return end
    local now = GetTime()
    local cached = auraCache[unit]
    if cached and not dirtyAuras[unit] and now - cached.at < AURA_CACHE_TTL then
        if cached.unreadable then return nil end
        if cached.list then return cached.list end
        return nil
    end
    dirtyAuras[unit] = nil
    local isSelf = unit == "player" or ask(UnitIsUnit, unit, "player") == true
    local isPet = not isSelf and (unit == "pet" or ask(UnitIsUnit, unit, "pet") == true)
    -- Skip 1..40 GetBuffDataByIndex AuraData allocations on allies in combat when this class has no ally HoTs.
    if not isSelf and not isPet and not playerCanHealOthers() and next(active) == nil
        and ask(InCombatLockdown) == true then
        local list = (cached and cached.list) or {}
        clearMap(list)
        if not cached then cached = {}; auraCache[unit] = cached end
        cached.list, cached.at, cached.unreadable = list, now, nil
        return list
    end
    -- Scan into a fresh table (reusing a spare buffer per unit) so any error/secret/truncated scan
    -- leaves the previously cached/active fallback table untouched.
    local list = (cached and cached.spare) or {}
    if cached and list == cached.list then list = {} end
    clearMap(list)
    local entryPool = cached and cached.entryPool
    for i = 1, 40 do
        local aura
        if type(fn) == "function" then
            local ok, data = pcall(fn, unit, i, "HELPFUL|PLAYER")
            if not ok or isSecret(data) then
                report("Aura data unavailable for " .. unit .. "; retaining the last HoT estimate")
                cacheUnreadableAura(unit, cached, list, now)
                return
            end
            if data == nil then
                local db = settings()
                if not isSelf and db and db.showFood ~= false and ask(InCombatLockdown) ~= true then
                    entryPool = scanOtherConsumables(unit, fn, list, entryPool, now)
                end
                if not cached then cached = {}; auraCache[unit] = cached end
                cached.spare = cached.list
                cached.list, cached.at, cached.unreadable = list, now, nil
                if entryPool then cached.entryPool = entryPool end
                return list
            end
            if type(data) ~= "table" then
                cacheUnreadableAura(unit, cached, list, now)
                return
            end
            aura = data
        else
            local ok, name, _, _, _, duration, expires, source, _, _, id = pcall(UnitBuff, unit, i, "PLAYER")
            if not ok or isSecret(name) then
                cacheUnreadableAura(unit, cached, list, now)
                return
            end
            if name == nil then
                local db = settings()
                if not isSelf and db and db.showFood ~= false and ask(InCombatLockdown) ~= true then
                    entryPool = scanOtherConsumables(unit, nil, list, entryPool, now)
                end
                if not cached then cached = {}; auraCache[unit] = cached end
                cached.spare = cached.list
                cached.list, cached.at, cached.unreadable = list, now, nil
                if entryPool then cached.entryPool = entryPool end
                return list
            end
            aura = { spellId = id, duration = duration, expirationTime = expires, sourceUnit = source }
        end
        local id, source, fromPlayer = aura.spellId, aura.sourceUnit, aura.isFromPlayerOrPlayerPet
        if isSecret(id) or isSecret(source) or (source == nil and isSecret(fromPlayer)) then
            cacheUnreadableAura(unit, cached, list, now)
            return
        end
        if type(id) == "number" and (source == "player" or ask(UnitIsUnit, source, "player") == true
            or (source == nil and fromPlayer ~= false)) then
            local tmpl, family = estimate(id, isSelf, isPet, unit)
            if not tmpl then
                tmpl, family = auraOnlyEstimate(unit, id, aura, isSelf, isPet)
            end
            if tmpl then
                local duration, expires = aura.duration, aura.expirationTime
                if isSecret(duration) or isSecret(expires)
                    or type(duration) ~= "number" or type(expires) ~= "number" then
                    cacheUnreadableAura(unit, cached, list, now)
                    return
                end
                if duration > 0 and duration < math.huge and expires < math.huge and expires > now then
                    -- Never mutate the memoized template; reuse per-unit entry table.
                    local total = tmpl.total
                    if total then
                        local applications = aura.applications
                        if type(applications) == "number" and not isSecret(applications)
                            and applications > 1 and applications < math.huge then
                            total = total * applications
                        end
                    end
                    if not entryPool then entryPool = {} end
                    local slot = entryPool[family]
                    if not slot then slot = {}; entryPool[family] = slot end
                    slot.total = total
                    slot.duration = tmpl.duration
                    slot.expiryHeal = tmpl.expiryHeal
                    slot.mana = tmpl.mana
                    slot.manaDuration = tmpl.manaDuration
                    slot.consumable = tmpl.consumable
                    slot.expiresAt = expires
                    list[family] = slot
                end
            end
        end
    end
    -- A full list without its terminator may be truncated: keep the last known effects.
    cacheUnreadableAura(unit, cached, list, now)
end

local function canAssistFast(unit, isGroup)
    if unit == "player" then return true, false end
    if isSecret(unit) or type(unit) ~= "string" then return false, false end
    local ok, v = pcall(UnitCanAssist, "player", unit)
    if not ok then return false, false end
    if not isSecret(v) then return v == true, false end
    if ask(UnitCanAttack, "player", unit) == true then return false, false end
    if isGroup or ask(UnitIsFriend, "player", unit) == true then return true, false end
    return false, true
end

local function canAssistPlayer(unit, hasKnownActive)
    local ok, needActive = canAssistFast(unit, isGroupToken(unit))
    if ok then return true end
    return needActive and hasKnownActive == true
end

-- Resolve bare names against known friendlies; same-name players on different realms are ambiguous.
local function recipientKey(targetName)
    if isSecret(targetName) then return end
    local named = plainName(targetName)
    if named then
        local found, alias, foundPlateKey, ambiguous
        local function consider(unit)
            if ask(UnitExists, unit) ~= true or not canAssistPlayer(unit, false) then return end
            local name = fullName(unit)
            local matched = name and (name == named or (not named:find("-", 1, true) and name:match("^[^-]+") == named))
            if not matched then
                -- Forever's SENT target joins the two UnitName results with a space.
                local first, second = ask(UnitName, unit)
                matched = type(first) == "string" and type(second) == "string" and second ~= ""
                    and targetName == first .. " " .. second
            end
            if matched then
                local key, playerName, plateKey = unitIdentity(unit)
                if not key and (unit:match("^party%d+$") or unit:match("^raid%d+$")) then
                    key = "group:" .. unit
                end
                if not key then ambiguous = true return end
                if found and found ~= key and (not alias or alias ~= playerName) then ambiguous = true end
                if not found or key ~= playerName then
                    found, alias, foundPlateKey = key, playerName, plateKey or foundPlateKey
                elseif plateKey and not foundPlateKey then
                    foundPlateKey = plateKey
                end
            end
        end
        for _, unit in ipairs({ "player", "pet", "target", "focus", "targettarget", "mouseover" }) do consider(unit) end
        for i = 1, 4 do consider("party" .. i) end
        for i = 1, 40 do consider("raid" .. i) end
        if not found and not ambiguous then
            for i = 1, 40 do consider("nameplate" .. i) end
        end
        if ambiguous then return end
        if found then return found, alias, foundPlateKey end
        if named:find("-", 1, true) then return named, named end
        return
    end
    -- ponytail: an unnamed cast uses the game's default target/self assumption, not a macro parser.
    if ask(UnitExists, "target") == true then
        local ok, assist = pcall(UnitCanAssist, "player", "target")
        if ok and isSecret(assist) then
            if ask(UnitCanAttack, "player", "target") ~= true then return nil end
        elseif ok and assist == true then
            return unitIdentity("target")
        end
    end
    return unitIdentity("player")
end

local function token(castGUID, spellID)
    if not isSecret(castGUID) and type(castGUID) == "string" then return castGUID end
    if not isSecret(spellID) and type(spellID) == "number" then return spellID end
end

-- Whether anything of ours is drawn at all: heals over time, food, drink.
local function anyOn(db)
    return db.showHots ~= false or db.showFood ~= false or db.showDrink ~= false
end

local function isForeverClass(cls)
    return not isRetailClient() and BIT.PlayerClass ~= nil and BIT.PlayerClass() == cls
end

local lastSucceededSent
local activeChannel     -- { key, name, plateKey, recipient, total, duration, endsAt, spellID }
local holyBindingCast   -- { key, amount, endsAt }

function Hots.OnSent(targetName, castGUID, spellID)
    local db = settings()
    if ns.off or not db or (not anyOn(db) and not (isForeverClass("PRIEST") and db.showHolyBinding ~= false)) then return end
    local key = token(castGUID, spellID)
    if not key then return end
    local now = GetTime()
    for old, entry in pairs(sent) do
        if now - entry.at > MAX_PENDING_SECONDS then sent[old] = nil end
    end
    if type(key) == "number" and sent[key] then
        sent[key].ambiguous = true
        return
    end
    local recipient, name, plateKey = recipientKey(targetName)
    sent[key] = { key = recipient, name = name, plateKey = plateKey, at = now }
    lastSent = string.format("%s target=%s -> %s", debugValue(spellID), debugValue(targetName), debugValue(recipient))
    lastSentIdentity = debugIdentity("player")
end

local lastCast = "none"

function Hots.OnSucceeded(castGUID, spellID)
    local key = token(castGUID, spellID)
    local entry = key and sent[key]
    if key then sent[key] = nil end
    local now = GetTime()
    if entry then
        lastSucceededSent = { key = key, spellID = spellID, entry = entry, at = now }
    end
    if holyBindingCast then
        holyBindingCast = nil
        if ns.MarkUnitDirty then ns.MarkUnitDirty("player") end
    end
    local db = settings()
    if ns.off or not db or not anyOn(db) or isSecret(spellID) or type(spellID) ~= "number" then return end
    local hot, family, own, fixedRecipient = estimate(spellID, true, true, "player")
    if hot and fixedRecipient == "self" then
        -- Food, drink and self-only HoTs (Frenzied Regeneration, Crimson Vial) are always the player's own.
        local ownKey, ownName, ownPlateKey = unitIdentity("player")
        entry = { key = ownKey, name = ownName, plateKey = ownPlateKey, at = now }
    elseif hot and fixedRecipient == "pet" then
        -- A pet-only HoT (Mend Pet) always belongs to the pet, whoever is targeted.
        local petKey, petName, petPlateKey = unitIdentity("pet")
        entry = { key = petKey or "pet", name = petName, plateKey = petPlateKey, at = now }
    elseif hot and own and (not entry or entry.ambiguous or now - entry.at > MAX_PENDING_SECONDS) then
        -- A targeted consumable (bandage) without a matching SENT falls back to the player's own frame.
        local ownKey, ownName, ownPlateKey = unitIdentity("player")
        entry = { key = ownKey, name = ownName, plateKey = ownPlateKey, at = now }
    elseif not entry or entry.ambiguous or now - entry.at > MAX_PENDING_SECONDS then
        lastCast = spellID .. ": no matching SENT (key " .. tostring(key) .. ")"
        return
    end
    if not hot then lastCast = spellID .. ": not a HoT / no estimate" return end
    if not entry.key then
        lastCast = spellID .. ": recipient unavailable"
        report("HoT recipient unavailable or ambiguous for spell " .. spellID)
        return
    end
    lastCast = spellID .. ": " .. string.format("%.0f", hot.total or hot.mana or 0) .. " on " .. tostring(entry.key)
    local list = active[entry.key]
        or (entry.name and active[entry.name])
        or (entry.plateKey and active[entry.plateKey])
        or {}
    active[entry.key] = list
    -- Never mutate the memoized template returned by estimate(); copy per cast/recipient.
    list[family] = {
        total = hot.total,
        duration = hot.duration,
        expiryHeal = hot.expiryHeal,
        mana = hot.mana,
        manaDuration = hot.manaDuration,
        consumable = hot.consumable,
        expiresAt = now + hot.duration,
        castAt = now,
        seenInAura = false,
        seenOnPlate = false,
    }
    if entry.name then active[entry.name] = list end
    if entry.plateKey then active[entry.plateKey] = list end
    for u in pairs(auraCache) do dirtyAuras[u] = true end
    if ns.MarkHotDirty then ns.MarkHotDirty() end
    if ns.afterRefresh then pcall(ns.afterRefresh) end
end

function Hots.HasAnyActive()
    return next(active) ~= nil or activeChannel ~= nil or holyBindingCast ~= nil
end

local function dropActiveList(list)
    if next(active) == nil then return end
    for alias, value in pairs(active) do
        if value == list then active[alias] = nil end
    end
end

-- The unit's running effects, from its readable own buffs, else the last known ones; nil when there are none.
local function listFor(unit)
    if isSecret(unit) or type(unit) ~= "string" then return nil end
    local isPlate = isPlateToken(unit)
    local isGroup = not isPlate and isGroupToken(unit)
    local assistOk, needActive = canAssistFast(unit, isGroup)
    if not assistOk and not needActive then return nil end
    if unit ~= "player" and not isPlate and ask(UnitIsUnit, unit, "player") == true then
        unit = "player"
        isGroup = false
    end
    local hasActive = next(active) ~= nil
    if not hasActive then
        if needActive then return nil end
        local scanned = auraHots(unit)
        if scanned == nil or next(scanned) == nil then return nil end
        local key, name, plateKey = unitIdentity(unit)
        local existing = {}
        for family, s in pairs(scanned) do
            existing[family] = {
                total = s.total,
                duration = s.duration,
                expiryHeal = s.expiryHeal,
                mana = s.mana,
                manaDuration = s.manaDuration,
                consumable = s.consumable,
                expiresAt = s.expiresAt,
                castAt = nil,
                seenInAura = true,
                seenOnPlate = isPlate,
            }
        end
        if key then active[key] = existing end
        if name then active[name] = existing end
        if plateKey then active[plateKey] = existing end
        return existing, unit
    end
    local key, name, plateKey = unitIdentity(unit)
    local existing = (key and active[key]) or (name and active[name]) or (plateKey and active[plateKey])
        or (isGroup and active["group:" .. unit]) or nil
    if not existing and isPlate and type(UnitIsUnit) == "function" then
        for alias, list in pairs(active) do
            if type(alias) == "string" then
                local groupUnit = alias:match("^group:(.+)$")
                if groupUnit and ask(UnitIsUnit, groupUnit, unit) == true then
                    existing = list
                    break
                end
            end
        end
    end
    if needActive and existing == nil then return nil end
    local scanned = auraHots(unit)
    if scanned == nil then return existing, unit end
    local now = GetTime()
    if not existing and next(scanned) ~= nil then
        existing = {}
    end
    if existing then
        for family, s in pairs(scanned) do
            local prev = existing[family]
            if prev then
                prev.total = s.total
                prev.duration = s.duration
                prev.expiryHeal = s.expiryHeal
                prev.mana = s.mana
                prev.manaDuration = s.manaDuration
                prev.consumable = s.consumable
                prev.expiresAt = s.expiresAt
                prev.seenInAura = true
                prev.seenOnPlate = prev.seenOnPlate or isPlate
            else
                existing[family] = {
                    total = s.total,
                    duration = s.duration,
                    expiryHeal = s.expiryHeal,
                    mana = s.mana,
                    manaDuration = s.manaDuration,
                    consumable = s.consumable,
                    expiresAt = s.expiresAt,
                    castAt = nil,
                    seenInAura = true,
                    seenOnPlate = isPlate,
                }
            end
        end
        for family, old in pairs(existing) do
            if scanned[family] == nil then
                local keepPending = not old.seenInAura and old.castAt and (now - old.castAt) < 1.5
                local keepNonPlate = isPlate and not old.seenOnPlate
                if not keepPending and not keepNonPlate then
                    existing[family] = nil
                end
            end
        end
        if next(existing) ~= nil then
            if key then active[key] = existing end
            if name then active[name] = existing end
            if plateKey then active[plateKey] = existing end
        else
            dropActiveList(existing)
            existing = nil
        end
    end
    return existing, unit
end

-- Keep the last readable Spirit when combat hides unit stats, refreshed out of combat on
-- login, gear, regen and player aura/stat updates (zero pcall overhead on the hot AmountFor path).
local lastSpirit = 0
local function refreshSpirit()
    if not isForeverClass("DRUID") then return lastSpirit end
    local _, spirit = ask(UnitStat, "player", 5)
    if plainPositive(spirit) then lastSpirit = spirit end
    return lastSpirit
end

local bloomActive, holyBindingActive
local function invalidateTalents()
    bloomActive = nil
    holyBindingActive = nil
end

local function hasBloomTalent()
    if not isForeverClass("DRUID") then return false end
    if bloomActive ~= nil then return bloomActive end
    local rank = ask(BIT.TalentMods and BIT.TalentMods.RankProvider, 1328621, "Bloom")
    if type(rank) == "number" and not isSecret(rank) then
        bloomActive = rank > 0
        if bloomActive and lastSpirit == 0 then refreshSpirit() end
        return bloomActive
    end
    return false
end

local rejuvenation, regrowth
local function bloomHealing(family)
    if not isForeverClass("DRUID") then return 0 end
    -- HoT families use the localized spell name across all ranks.
    rejuvenation = rejuvenation or spellNameByID(774)
    regrowth = regrowth or spellNameByID(8936)
    if family ~= rejuvenation and family ~= regrowth then return 0 end
    if not hasBloomTalent() then return 0 end
    return lastSpirit > 0 and lastSpirit or refreshSpirit()
end

-- Forever Priest Holy Binding (1328569): casting Flash Heal on another ally heals you for 50% as much.
local FLASH_HEAL_IDS = {
    [2061] = true, [9472] = true, [9473] = true, [9474] = true,
    [10915] = true, [10916] = true, [10917] = true,
}
local flashHealName
local function isFlashHeal(spellID)
    if FLASH_HEAL_IDS[spellID] then return true end
    flashHealName = flashHealName or spellNameByID(2061)
    if type(flashHealName) == "string" and flashHealName ~= "" then
        return spellNameByID(spellID) == flashHealName
    end
    return false
end

local function hasHolyBindingTalent()
    if not isForeverClass("PRIEST") then return false end
    if holyBindingActive ~= nil then return holyBindingActive end
    local rank = ask(BIT.TalentMods and BIT.TalentMods.RankProvider, 1328569, "Holy Binding")
    if type(rank) == "number" and not isSecret(rank) then
        holyBindingActive = rank > 0
        return holyBindingActive
    end
    return false
end

local function readTimingEnd(fn, fallbackDuration, now)
    if type(fn) == "function" then
        local ok, _, _, _, startMS, endMS = pcall(fn, "player")
        if ok and plainPositive(startMS) and plainPositive(endMS) and endMS > startMS then
            local dur = (endMS - startMS) / 1000
            local endsAt = endMS / 1000
            if dur > 0 and dur < 60 and endsAt > now then
                return endsAt, dur
            end
        end
    end
    return now + fallbackDuration, fallbackDuration
end

local function onCastStart(castGUID, spellID)
    holyBindingCast = nil
    local db = settings()
    if ns.off or not db or db.showHolyBinding == false or isSecret(spellID) or type(spellID) ~= "number" then return end
    if not isForeverClass("PRIEST") or not isFlashHeal(spellID) or not hasHolyBindingTalent() then return end
    local key = token(castGUID, spellID)
    local entry = key and sent[key]
    local now = GetTime()
    if not entry or entry.ambiguous or not entry.key or now - entry.at > MAX_PENDING_SECONDS then return end
    local ownKey, ownName = unitIdentity("player")
    if (ownKey and entry.key == ownKey) or (ownName and entry.name == ownName) then return end
    local module = spellData()
    if not module or type(module.Compute) ~= "function" then return end
    local ok, view = pcall(module.Compute, spellID, false)
    if not ok or type(view) ~= "table" or type(view.heal) ~= "table" then return end
    local lo, hi = view.heal.min, view.heal.max
    if not plainPositive(lo) or not plainPositive(hi) then return end
    local selfHeal = ((lo + hi) * 0.5) * 0.5
    if not plainPositive(selfHeal) then return end
    local endsAt = readTimingEnd(UnitCastingInfo or CastingInfo, 2.0, now)
    holyBindingCast = { key = key, amount = selfHeal, endsAt = endsAt }
    if ns.MarkUnitDirty then ns.MarkUnitDirty("player") end
    if ns.MarkHotDirty then ns.MarkHotDirty() end
end

local function clearHolyBinding()
    if not holyBindingCast then return end
    holyBindingCast = nil
    if ns.MarkUnitDirty then ns.MarkUnitDirty("player") end
    if ns.MarkHotDirty then ns.MarkHotDirty() end
end

-- Direct self-heal bonus on the player frame from an in-flight Flash Heal with Holy Binding.
function Hots.DirectSelfHealFor(unit)
    if not holyBindingCast then return nil end
    local db = settings()
    if ns.off or not db or db.showHolyBinding == false then return nil end
    if unit ~= "player" and ask(UnitIsUnit, unit, "player") ~= true then return nil end
    if holyBindingCast.endsAt <= GetTime() then
        holyBindingCast = nil
        return nil
    end
    return holyBindingCast.amount
end

local function channelMatchesUnit(ch, unit)
    if isSecret(unit) or type(unit) ~= "string" then return false end
    if ch.recipient == "pet" then
        return unit == "pet" or ask(UnitIsUnit, unit, "pet") == true
    end
    if ch.recipient == "party" then
        if unit == "player" or ask(UnitIsUnit, unit, "player") == true then return true end
        local function inRangeParty(u)
            if ask(UnitExists, u) ~= true then return false end
            if type(UnitInRange) == "function" then
                local okR, inRange, checked = pcall(UnitInRange, u)
                if okR and not isSecret(inRange) and (isSecret(checked) or checked ~= false) and inRange == false then
                    return false
                end
            end
            return true
        end
        if unit:match("^party%d+$") then return inRangeParty(unit) end
        for i = 1, 4 do
            local pu = "party" .. i
            if ask(UnitIsUnit, unit, pu) == true then return inRangeParty(pu) end
        end
        return false
    end
    if not canAssistPlayer(unit, true) then return false end
    local key, name, plateKey = unitIdentity(unit)
    if key and ch.key and key == ch.key then return true end
    if name and ch.name and name == ch.name then return true end
    if plateKey and ch.plateKey and plateKey == ch.plateKey then return true end
    if isGroupToken(unit) and ch.key == ("group:" .. unit) then return true end
    return false
end

local function onChannelStart(castGUID, spellID)
    activeChannel = nil
    local db = settings()
    if ns.off or not db or db.showHots == false or isSecret(spellID) or type(spellID) ~= "number" then return end
    local module = spellData()
    if not module or type(module.ComputeHealChannel) ~= "function" then return end
    local ok, chan, _, fixedRecipient = pcall(module.ComputeHealChannel, spellID)
    if not ok or type(chan) ~= "table" or not plainPositive(chan.total) or not plainPositive(chan.duration) then return end
    local now = GetTime()
    local endsAt, dur = readTimingEnd(UnitChannelInfo or ChannelInfo, chan.duration, now)
    if fixedRecipient == "pet" or fixedRecipient == "party" then
        activeChannel = {
            recipient = fixedRecipient,
            total = chan.total,
            duration = dur,
            endsAt = endsAt,
            spellID = spellID,
        }
        if ns.MarkHotDirty then ns.MarkHotDirty() end
        return
    end
    -- Targeted friendly channel (e.g. Penance): match the SENT record (which SUCCEEDED may have
    -- moved into lastSucceededSent right before CHANNEL_START), else a friendly selected target.
    local key = token(castGUID, spellID)
    local entry = key and sent[key]
    if key then sent[key] = nil end
    if not entry and lastSucceededSent and (now - lastSucceededSent.at) < 1.5
        and (lastSucceededSent.key == key or lastSucceededSent.spellID == spellID) then
        entry = lastSucceededSent.entry
    end
    local rKey, rName, rPlate
    if entry then
        if not entry.ambiguous and entry.key and (now - entry.at) <= MAX_PENDING_SECONDS then
            rKey, rName, rPlate = entry.key, entry.name, entry.plateKey
        end
    elseif ask(UnitExists, "target") == true and canAssistPlayer("target", false) then
        rKey, rName, rPlate = unitIdentity("target")
    end
    if not rKey and not rName and not rPlate then return end
    activeChannel = {
        key = rKey,
        name = rName,
        plateKey = rPlate,
        total = chan.total,
        duration = dur,
        endsAt = endsAt,
        spellID = spellID,
    }
    if ns.MarkHotDirty then ns.MarkHotDirty() end
end

local function onChannelUpdate()
    if not activeChannel then return end
    local now = GetTime()
    local endsAt = readTimingEnd(UnitChannelInfo or ChannelInfo, activeChannel.duration, now)
    if endsAt > now then activeChannel.endsAt = endsAt end
end

-- The healing still to come from your own heals over time on this unit's frame, over the next
-- `horizon` seconds of each effect (math.huge: all that is left of it, so a fresh Rejuvenation is
-- its whole total and the figure runs down as the ticks land); nil when there is none. On the player's
-- own frame food counts too (an effect of an item you use, Hots' consumable), as its own setting.
function Hots.AmountFor(unit, horizon)
    local db = settings()
    if ns.off or not db or not anyOn(db) then return nil end
    local origUnit = unit
    local list
    list, unit = listFor(unit)
    horizon = tonumber(horizon) or 4
    local now, sum = GetTime(), 0
    if list then
        for family, hot in pairs(list) do
            local left = hot.expiresAt - now
            if left <= 0 then
                list[family] = nil
            elseif hot.total then
                local shown = hot.consumable and db.showFood ~= false or (not hot.consumable and db.showHots ~= false)
                if shown then
                    sum = sum + hot.total * math.min(left, horizon) / hot.duration
                    -- Expiry blooms (Retail Lifebloom, Forever Druid Bloom talent) land in full at expiry.
                    if not hot.consumable and left <= horizon then
                        if hot.expiryHeal then
                            sum = sum + hot.expiryHeal
                        elseif db.showBloom ~= false then
                            sum = sum + bloomHealing(family)
                        end
                    end
                end
            end
        end
        if next(list) == nil then dropActiveList(list) end
    end
    if activeChannel and db.showHots ~= false then
        local left = activeChannel.endsAt - now
        if left <= 0 then
            activeChannel = nil
        elseif channelMatchesUnit(activeChannel, unit or origUnit) then
            sum = sum + activeChannel.total * math.min(left, horizon) / activeChannel.duration
        end
    end
    if sum <= 0 then return nil end
    return sum
end

-- The mana a drink still has to give on the player's mana bar, over the next `horizon` seconds of it; nil when there is none.
function Hots.ManaFor(unit, horizon)
    local db = settings()
    if ns.off or not db or db.showDrink == false then return nil end
    local list
    list, unit = listFor(unit)
    if unit ~= "player" or not list then return nil end
    horizon = tonumber(horizon) or 4
    local now, sum = GetTime(), 0
    for family, hot in pairs(list) do
        local left = hot.expiresAt - now
        if left <= 0 then
            list[family] = nil
        elseif hot.mana and hot.manaDuration then
            sum = sum + hot.mana * math.min(left, horizon) / hot.manaDuration
        end
    end
    if next(list) == nil then dropActiveList(list) end
    if sum <= 0 then return nil end
    return sum
end

function Hots.Reset()
    sent, active = {}, {}
    lastSucceededSent, activeChannel, holyBindingCast = nil, nil, nil
    invalidateTalents()
    clearMap(auraCache)
    clearMap(dirtyAuras)
    clearEstimateMemo()
end

-- ponytail: temporary /upt healdebug lines; remove once the in-game HoT overlay is confirmed.
function Hots.Debug(unit)
    unit = unit or "player"
    if unit ~= "player" and ask(UnitIsUnit, unit, "player") == true then unit = "player" end
    local s = debugValue
    local lines = {}
    local db = settings()
    lines[#lines + 1] = string.format("HoT %s: showHots=%s off=%s GetBuffDataByIndex=%s GetAuraDataByIndex=%s UnitBuff=%s ComputeHot=%s",
        unit, s(db and db.showHots), s(ns.off), type(C_UnitAuras and C_UnitAuras.GetBuffDataByIndex),
        type(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex), type(UnitBuff), type(spellData() and spellData().ComputeHot))
    local fn = C_UnitAuras and (C_UnitAuras.GetBuffDataByIndex or C_UnitAuras.GetAuraDataByIndex)
    for i = 1, 40 do
        local ok, d, src, id, dur, exp
        if type(fn) == "function" then
            ok, d = pcall(fn, unit, i, "HELPFUL|PLAYER")
            if not ok then lines[#lines + 1] = "aura " .. i .. " error: " .. s(d) break end
            if isSecret(d) then lines[#lines + 1] = "aura " .. i .. ": SECRET table" break end
            if type(d) ~= "table" then break end
            src, id, dur, exp = d.sourceUnit, d.spellId, d.duration, d.expirationTime
        elseif type(UnitBuff) == "function" then
            local name, _
            ok, name, _, _, _, dur, exp, src, _, _, id = pcall(UnitBuff, unit, i, "PLAYER")
            if not ok or isSecret(name) or name == nil then break end
        else
            break
        end
        local dbgSelf = unit == "player" or ask(UnitIsUnit, unit, "player") == true
        local dbgPet = not dbgSelf and (unit == "pet" or ask(UnitIsUnit, unit, "pet") == true)
        local hot = (not isSecret(id) and type(id) == "number") and estimate(id, dbgSelf, dbgPet, unit) or nil
        local remaining = s(exp)
        if not isSecret(exp) and type(exp) == "number" then
            remaining = string.format("%.1f", exp - GetTime())
        end
        lines[#lines + 1] = string.format("aura %d: id=%s src=%s dur=%s exp=%s est=%s", i, s(id), s(src), s(dur),
            remaining,
            hot and string.format("%.0f/%ss", hot.total or hot.mana or 0, hot.duration) or "nil")
    end
    local list = auraHots(unit)
    local n = 0
    if list then for _ in pairs(list) do n = n + 1 end end
    local rejuv = estimate(774)
    local idKey, idName, idPlateKey = unitIdentity(unit)
    lines[#lines + 1] = string.format("identity: key=%s name=%s plateKey=%s", s(idKey), s(idName), s(idPlateKey))
    lines[#lines + 1] = "own HoTs from auras: " .. (list and n or "nil (unreadable)") .. "; last cast: " .. lastCast
        .. "; Rejuv(774) estimate: " .. (rejuv and string.format("%.0f", rejuv.total) or "nil")
    lines[#lines + 1] = "last sent: " .. lastSent
    lines[#lines + 1] = "at SENT " .. lastSentIdentity
    lines[#lines + 1] = "now " .. debugIdentity(unit)
    lines[#lines + 1] = "AmountFor: " .. s(Hots.AmountFor(unit, ns.HotHorizon and ns.HotHorizon() or (db and db.hotHorizon)))
    return lines
end

local frame = CreateFrame("Frame")
for _, event in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_STATS" }) do
    if type(frame.RegisterUnitEvent) == "function" then
        pcall(frame.RegisterUnitEvent, frame, event, "player")
    else
        pcall(frame.RegisterEvent, frame, event)
    end
end
-- Returns the FX style key for a unit's active HoT / bandage / food ("bandage" | "food" | "nature_heal" | "holy").
function Hots.StyleFor(unit)
    local now = GetTime()
    local key = unitIdentity(unit)
    if activeBandageUntil and now < activeBandageUntil and (not activeBandageKey or activeBandageKey == key or unit == "player") then
        return "bandage"
    end
    local bucket = key and active[key]
    if type(bucket) == "table" then
        for _, entry in pairs(bucket) do
            if type(entry) == "table" and entry.expiresAt and entry.expiresAt > now then
                if entry.consumable and entry.total then return "food" end
            end
        end
    end
    local cls = BIT.PlayerClass and BIT.PlayerClass() or nil
    if cls == "DRUID" or cls == "SHAMAN" then return "nature_heal" end
    return "holy"
end

for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_REGEN_ENABLED", "UNIT_AURA", "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED",
    "SPELL_TEXT_UPDATE", "GROUP_ROSTER_UPDATE", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
    "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "SPELLS_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED" }) do
    pcall(frame.RegisterEvent, frame, event)
end
for _, event in ipairs({ "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE",
    "UNIT_SPELLCAST_CHANNEL_STOP" }) do
    if type(frame.RegisterUnitEvent) == "function" then
        pcall(frame.RegisterUnitEvent, frame, event, "player")
    else
        pcall(frame.RegisterEvent, frame, event)
    end
end
function Hots.Disable()
    if frame and type(frame.UnregisterAllEvents) == "function" then
        frame:UnregisterAllEvents()
    end
    Hots.Reset()
end
frame:SetScript("OnEvent", function(_, event, unit, arg2, arg3, arg4)
    if event == "UNIT_AURA" then
        if not isSecret(unit) and type(unit) == "string" then
            if auraCache[unit] then dirtyAuras[unit] = true end
            if ns.MarkUnitDirty and not ns.off then
                if unit == "player" or unit == "pet" then
                    ns.MarkUnitDirty(unit)
                elseif (unit == "target" or unit == "focus" or isGroupToken(unit)
                    or (isPlateToken(unit) and (auraCache[unit] ~= nil or ask(InCombatLockdown) ~= true)))
                    and (type(UnitCanAssist) ~= "function" or ask(UnitCanAssist, "player", unit) ~= false) then
                    -- Never wake 20 Hz heal updates for enemy debuffs or non-healer combat party aura bursts.
                    if playerCanHealOthers() or Hots.HasAnyActive() or ask(InCombatLockdown) ~= true then
                        ns.MarkUnitDirty(unit)
                    end
                end
            end
            if unit == "player" then
                refreshSpirit()
                clearEstimateMemo()
                local db = settings()
                local module = spellData()
                if not ns.off and db and db.showHots ~= false and module and module.RefreshHealingBonus then
                    module.RefreshHealingBonus()
                end
            end
        end
        return
    end
    if event == "UNIT_STATS" then
        if not isSecret(unit) and unit == "player" then refreshSpirit() end
        return
    end
    if event == "TRAIT_CONFIG_UPDATED" or event == "PLAYER_TALENT_UPDATE"
        or event == "SPELLS_CHANGED" or event == "ACTIVE_TALENT_GROUP_CHANGED" then
        invalidateTalents()
        clearEstimateMemo()
        if ns.MarkHotDirty then ns.MarkHotDirty() end
        return
    end
    if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
        if not isSecret(unit) and type(unit) == "string" and unit:match("^nameplate%d+$") then
            auraCache[unit] = nil
            dirtyAuras[unit] = true
            local pk = "plate:" .. unit
            active[pk] = nil
            for _, entry in pairs(sent) do
                if entry.key == pk or entry.plateKey == pk then
                    entry.ambiguous = true
                    entry.plateKey = nil
                end
            end
        end
        return
    end
    if event == "SPELL_TEXT_UPDATE" then
        clearEstimateMemo() -- descriptions finished loading
        for u in pairs(auraCache) do dirtyAuras[u] = true end
        if ns.MarkHotDirty then ns.MarkHotDirty() end
        return
    end
    if event == "PLAYER_TARGET_CHANGED" then
        dirtyAuras["target"] = true
        dirtyAuras["targettarget"] = true
        return
    end
    if event == "PLAYER_FOCUS_CHANGED" then dirtyAuras["focus"] = true; return end
    if event == "GROUP_ROSTER_UPDATE" then
        clearMap(auraCache)
        clearMap(dirtyAuras)
        for alias in pairs(active) do
            if type(alias) == "string" and alias:match("^group:") then
                active[alias] = nil
            end
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_DEAD" then
        Hots.Reset()
    end
    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_EQUIPMENT_CHANGED"
        or event == "PLAYER_REGEN_ENABLED" then
        refreshSpirit()
        clearEstimateMemo()
        if event == "PLAYER_REGEN_ENABLED" then
            for u in pairs(auraCache) do dirtyAuras[u] = true end
            if ns.MarkHotDirty then ns.MarkHotDirty() end
        end
        local db = settings()
        local module = spellData()
        if not ns.off and db and db.showHots ~= false and module and module.RefreshHealingBonus then
            module.RefreshHealingBonus()
        end
    elseif isSecret(unit) or unit ~= "player" then
        return
    elseif event == "UNIT_SPELLCAST_SENT" then
        Hots.OnSent(arg2, arg3, arg4) -- unit, target, castGUID, spellID
    elseif event == "UNIT_SPELLCAST_START" then
        onCastStart(arg2, arg3) -- unit, castGUID, spellID
    elseif event == "UNIT_SPELLCAST_STOP" then
        clearHolyBinding()
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        local spellID = arg3
        if not isSecret(spellID) and type(spellID) == "number" then
            local name = C_Spell and C_Spell.GetSpellName and ask(C_Spell.GetSpellName, spellID)
                or (GetSpellInfo and ask(GetSpellInfo, spellID))
            local desc = C_Spell and C_Spell.GetSpellDescription and ask(C_Spell.GetSpellDescription, spellID)
                or (GetSpellDescription and ask(GetSpellDescription, spellID))
            local isBandage = (type(name) == "string" and name:lower():find("bandage", 1, true) ~= nil)
                or (type(desc) == "string" and desc:lower():find("bandage", 1, true) ~= nil)
                or (type(desc) == "string" and desc:lower():find("heals ", 1, true) ~= nil and desc:lower():find(" over ", 1, true) ~= nil and type(name) == "string" and name:lower():find("first aid", 1, true) ~= nil)
            if isBandage then
                activeBandageUntil = GetTime() + 8.5
                activeBandageKey = unitIdentity("target") or unitIdentity("player")
                if ns.MarkHotDirty then ns.MarkHotDirty() end
            else
                onChannelStart(arg2, spellID)
            end
        end
    elseif event == "UNIT_SPELLCAST_CHANNEL_UPDATE" then
        onChannelUpdate()
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        activeBandageUntil, activeBandageKey = 0, nil
        if activeChannel then
            activeChannel = nil
            if ns.MarkHotDirty then ns.MarkHotDirty() end
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        Hots.OnSucceeded(arg2, arg3)  -- unit, castGUID, spellID
    else
        clearHolyBinding()
        local key = token(arg2, arg3)
        if key then sent[key] = nil end
    end
end)
if BIT.Perf then BIT.Perf.Watch(frame, "OnEvent", "HealPrediction.Hots") end
