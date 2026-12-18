-- UsefulPlatesAndTooltips module DoTInfo: a public API for other addons (unit frames, nameplates, UI suites), so they
-- can show the DoT estimate on their own frames. Adapted from Does It Die v0.9.0's API.lua by Joe Greive (MIT; issue
-- #24 there). The public global is UsefulPlatesAndTooltips_DoTAPI. DaylightUI compatibility may offer the legacy
-- DoesItDie name only when no standalone Does It Die API already owns it.
-- Usage and the StatusBar trick a consumer needs are in API.md at the repository root.
--
-- What it hands out is the tracking's own numbers: the remaining damage of the player's DoTs on the mob behind a
-- unit token. Those are plain numbers, but the mob's health is secret in Forever, so a consumer can't compare the
-- two either; it feeds both into a StatusBar, as the nameplate marker does.
--
-- Loaded last: Core.lua calls ns.afterRefresh after every refresh to notice changes.
-- Also exposed through UsefulPlatesAndTooltips_API.Get("DoT"); the older global stays compatible.

local ADDON_NAME, BIT = ...
local ns = BIT.Module("DoTInfo")

local API_VERSION = 2 -- Adds CanTrack and the shared callback bus.
local EVENT = "DOTS_CHANGED"
local bus = BIT.API
local Root = UsefulPlatesAndTooltips_API
-- Unit tokens watched while anyone is registered: target, focus, and visible nameplates.
local STATIC_WATCHED = { "target", "focus" }
local EMPTY_UNITS = {}

local api = {}
local lastSeen = {} -- unit token -> { key, ver, total, count } when last reported
local seenUnits = {} -- scratch set of currently checked units
local identityVersions = {} -- Forever's reusable fallback keys need their lifecycle too.
local clearTable = BIT.ClearMap or function(t)
    for k in pairs(t) do t[k] = nil end
end
bus.DeclareEvent(EVENT, "DoTInfo", ns.trace)

function ns.apiIdentityChanged(unit)
    if type(unit) ~= "string" or (type(issecretvalue) == "function" and issecretvalue(unit)) then return end
    local key = unit == "target" and unit or (unit:match("^nameplate%d+$") and ("plate:" .. unit))
    if key then identityVersions[key] = (identityVersions[key] or 0) + 1 end
end

local function trackedKey(unit)
    if (type(issecretvalue) == "function" and issecretvalue(unit))
        or type(unit) ~= "string" or not ns.db or not BIT.IsRunning("DoTInfo") then return nil end
    local ok, key = pcall(ns.Internals.unitKey, unit)
    if ok and type(key) == "string" then return key end
end

function api.CanTrack(unit)
    if not trackedKey(unit) then return false end
    local ok, exists = pcall(UnitExists, unit)
    return ok and not (type(issecretvalue) == "function" and issecretvalue(exists)) and exists == true
end

-- Total remaining damage of the player's DoTs on the mob behind `unit` (rounded), and how many DoTs that is.
-- With "Share DoTs with party" on, party members' DoTs on it count too. 0, 0 when there are none or the unit can't
-- be tracked.
function api.GetRemainingDamage(unit)
    if not trackedKey(unit) then return 0, 0 end
    local list, total = ns.dotBreakdownForUnit(unit)
    return math.floor(total + 0.5), #list
end

-- The player's DoTs on the mob behind `unit`, oldest first: a new list of new tables (safe to keep or change), each
-- { name, spellID, school (bit mask, 1 = Physical), damage (remaining), appliedAt, expiresAt (GetTime() seconds),
-- provisional (true while it's still being cast), remote (true for a party member's DoT, shared with "Share DoTs
-- with party"), sender (that party member's name, remote only) }. DoTs still waiting for their first tick aren't
-- in it.
function api.GetDoTs(unit)
    local result = {}
    if not trackedKey(unit) then return result end
    local list = ns.dotBreakdownForUnit(unit)
    for i, entry in ipairs(list) do
        result[i] = { name = entry.name, spellID = entry.spellID, school = entry.school,
            damage = math.floor(entry.damage + 0.5), appliedAt = entry.appliedAt, expiresAt = entry.expiresAt,
            provisional = entry.provisional or false, remote = entry.remote or false, sender = entry.sender }
    end
    table.sort(result, function(a, b)
        if a.appliedAt ~= b.appliedAt then return a.appliedAt < b.appliedAt end
        return a.name < b.name
    end)
    return result
end

-- func(event, unit) runs whenever the remaining damage on `unit` (target, focus or nameplateN) changes, or the unit
-- now shows another mob; event is "DOTS_CHANGED". One function per owner (any value, e.g. your addon's name or
-- frame): registering again replaces it.
function api.RegisterCallback(owner, func)
    Root.RegisterCallback(owner, EVENT, func)
end

function api.UnregisterCallback(owner)
    Root.UnregisterCallback(owner, EVENT)
end

local function fire(unit)
    bus.Fire(EVENT, unit)
end

local function checkWatchedUnit(unit)
    local key
    local ok, exists = pcall(UnitExists, unit)
    if ok and not (type(issecretvalue) == "function" and issecretvalue(exists)) and exists == true then
        key = trackedKey(unit)
    end
    local prev = lastSeen[unit]
    if key then
        local ver = identityVersions[key] or 0
        local list, total
        if ns.dotBreakdownForKey then
            list = ns.dotBreakdownForKey(key)
            total = 0
            for i = 1, #list do total = total + list[i].damage end
        else
            list, total = ns.dotBreakdownForUnit(unit)
        end
        total = math.floor(total + 0.5)
        local count = #list
        if not prev or prev.key ~= key or prev.ver ~= ver or prev.total ~= total or prev.count ~= count then
            if not prev then
                prev = {}
                lastSeen[unit] = prev
            end
            prev.key, prev.ver, prev.total, prev.count = key, ver, total, count
            fire(unit)
        end
    elseif prev then
        lastSeen[unit] = nil
        fire(unit)
    end
end

-- After every refresh (0.1s, and on casts and ticks): report each watched unit whose numbers or identity changed.
function ns.afterRefresh()
    if not bus.HasListeners(EVENT) then
        if next(lastSeen) then clearTable(lastSeen) end
        return
    end
    clearTable(seenUnits)
    for i = 1, #STATIC_WATCHED do
        local unit = STATIC_WATCHED[i]
        seenUnits[unit] = true
        checkWatchedUnit(unit)
    end
    local visible = (BIT.Plate and BIT.Plate.VisibleUnits) or EMPTY_UNITS
    for unit in pairs(visible) do
        seenUnits[unit] = true
        checkWatchedUnit(unit)
    end
    for unit in pairs(lastSeen) do
        if not seenUnits[unit] then
            lastSeen[unit] = nil
            fire(unit)
        end
    end
end

api.API_VERSION = API_VERSION
UsefulPlatesAndTooltips_DoTAPI = api
bus.Register("DoT", api, { module = "DoTInfo" })

local function offerDaylightCompatibility()
    if type(_G.DaylightUI) == "table" and _G.DoesItDie == nil and BIT.IsRunning("DoTInfo") then
        _G.DoesItDie = api
    end
end
ns.offerDaylightCompatibility = offerDaylightCompatibility

local compatibility = CreateFrame("Frame")
compatibility:RegisterEvent("ADDON_LOADED")
compatibility:SetScript("OnEvent", function(_, _, name)
    if type(issecretvalue) == "function" and issecretvalue(name) then return end
    if name == ADDON_NAME or name == "DaylightUI" then
        offerDaylightCompatibility()
    end
end)
