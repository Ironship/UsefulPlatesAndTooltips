-- UsefulPlatesAndTooltips: the public CastPrediction API. See API.md.
local _, BIT = ...
local ns = BIT.Module("CastPrediction")
local bus = BIT.API
local EVENT = "CAST_PREDICTION_CHANGED"
local FIELDS = { "spellID", "name", "school", "damage", "min", "max", "channel", "instant", "startedAt", "endsAt", "unit" }
local api = { API_VERSION = 1 }
local lastCast, lastState, lastUnit

bus.DeclareEvent(EVENT, "CastPrediction", ns.trace)

local function snapshot(cast, unit)
    local prediction = cast.prediction
    return {
        spellID = cast.spellID,
        name = cast.name,
        school = ns.SCHOOL_MASKS[cast.view.school],
        damage = math.floor(prediction.value + 0.5),
        min = math.floor(prediction.min + 0.5),
        max = math.floor(prediction.max + 0.5),
        channel = cast.channel == true,
        instant = cast.instant == true,
        startedAt = cast.startedAt,
        endsAt = cast.endsAt,
        unit = unit,
    }
end

function api.GetCurrent()
    local cast, unit = ns.apiCast()
    if cast then return snapshot(cast, unit) end
end

function api.GetPredictedDamage(unit)
    if not ns.apiAimedAt(unit) then return 0, 0, 0 end
    local cast = ns.apiCast()
    if not cast then return 0, 0, 0 end
    local prediction = cast.prediction
    return math.floor(prediction.value + 0.5), math.floor(prediction.min + 0.5), math.floor(prediction.max + 0.5)
end

function ns.afterRefresh()
    if not bus.HasListeners(EVENT) then
        lastCast, lastState, lastUnit = nil, nil, nil
        return
    end
    local cast, unit = ns.apiCast()
    if not cast then
        if lastCast == nil then return end
        local prevUnit = lastUnit
        lastCast, lastState, lastUnit = nil, nil, nil
        bus.Fire(EVENT, prevUnit)
        return
    end
    local prediction = cast.prediction
    local school = ns.SCHOOL_MASKS[cast.view.school]
    local damage = math.floor(prediction.value + 0.5)
    local minDmg = math.floor(prediction.min + 0.5)
    local maxDmg = math.floor(prediction.max + 0.5)
    local isChannel = cast.channel == true
    local isInstant = cast.instant == true
    if cast == lastCast and lastState
        and lastState.spellID == cast.spellID
        and lastState.name == cast.name
        and lastState.school == school
        and lastState.damage == damage
        and lastState.min == minDmg
        and lastState.max == maxDmg
        and lastState.channel == isChannel
        and lastState.instant == isInstant
        and lastState.startedAt == cast.startedAt
        and lastState.endsAt == cast.endsAt
        and lastState.unit == unit then
        return
    end
    if not lastState then lastState = {} end
    lastState.spellID, lastState.name, lastState.school = cast.spellID, cast.name, school
    lastState.damage, lastState.min, lastState.max = damage, minDmg, maxDmg
    lastState.channel, lastState.instant = isChannel, isInstant
    lastState.startedAt, lastState.endsAt, lastState.unit = cast.startedAt, cast.endsAt, unit
    lastCast, lastUnit = cast, unit
    bus.Fire(EVENT, unit)
end

bus.Register("CastPrediction", api, { module = "CastPrediction" })
