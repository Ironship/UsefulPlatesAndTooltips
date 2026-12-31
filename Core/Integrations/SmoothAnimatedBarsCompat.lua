-- UsefulPlatesAndTooltips: steps aside for Smooth Animated Bars (BIT.SABCompat).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
-- Smooth Animated Bars (MIT, Copyright (c) 2026 Jordan; see Core/LICENSE-SmoothAnimatedBars.txt) draws its own DoT,
-- heal, shield and mana cost markers on some bars. Where it already draws one, the modules can leave that kind to it
-- instead of drawing a second copy on top. Its settings are only read here, never written.
--
--   BIT.SABCompat.Loaded()                    Smooth Animated Bars is loaded (Forever only; false on Retail/Classic)
--   BIT.SABCompat.Draws(kind, surface[, bar]) it draws `kind` on `surface` AND the user lets it (Prefer() == "sab")
--   BIT.SABCompat.Raw(kind, surface[, bar])   it draws `kind` on `surface`, whatever the preference
--   BIT.SABCompat.Prefer() / SetPrefer("sab"|"ours"), OnChange(fn), Refresh(), Summary()
--   kinds: dots, heals, drink, shield, weakenedSoul, manaCost
--   surfaces: target, focus, player, party, raid, plate, external

local ADDON, BIT = ...
if not BIT then return end

local SABC = {}
BIT.SABCompat = SABC

local SAB_NAME = "SmoothAnimatedBars"

-- Smooth Animated Bars' own defaults for the keys read here (its SmoothAnimatedBars.lua DEFAULTS).
local DEFAULTS = {
    playerHealth = true, playerPower = true, targetHealth = true,
    dots = false, plateDots = false, plateHealth = false, heals = true, shield = true, weakenedSoul = true,
    manaCost = true, externalBars = true, partyHealth = true, raidHealth = false,
}

local KINDS = { "dots", "heals", "drink", "shield", "weakenedSoul", "manaCost" }
local SURFACES = { "target", "focus", "player", "party", "raid", "plate", "plateExternal", "external" }
local cache = { dots = {}, heals = {}, drink = {}, shield = {}, weakenedSoul = {}, manaCost = {} }

local loaded, stepAside, prefer = false, false, "sab"
local callbacks = {}
local hooked = false
local refreshing = false
local lastRefreshAt = -10
local isSecret = BIT.IsSecret or function(v)
    return type(issecretvalue) == "function" and issecretvalue(v) or false
end

local function addOnLoaded(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(fn) ~= "function" then return false end
    local ok, a = pcall(fn, name)
    return ok and a and true or false
end

-- Forever has no realms in names; the character's ruleset stands in for one (as SAB's RulesetName).
local function rulesetName()
    local active, rules = C_GameRules and C_GameRules.IsGameRuleActive, Enum and Enum.GameRule
    if not (active and rules) then return nil end
    local function on(rule)
        if rule == nil then return false end
        local ok, v = pcall(active, rule)
        return ok and v == true
    end
    if on(rules.HardcoreRuleset) then return "Hardcore" end
    local rp, pvp = on(rules.RPRuleset), on(rules.PvPRuleset)
    if rp and pvp then return "RP-PVP" end
    if rp then return "RP" end
    if pvp then return "PVP" end
    return "Normal"
end

-- The one "Name - X" key this character was saved under, when exactly one exists (SAB's KnownKey, read-only).
local function knownKey(root, name)
    local found
    local prefix = name .. " - "
    for _, t in ipairs({ root.profiles, root.ownSettings }) do
        if type(t) == "table" then
            for key in pairs(t) do
                if type(key) == "string" and key ~= found and key:sub(1, #prefix) == prefix
                    and key:sub(#prefix + 1):match("%S") then
                    if found then return nil end
                    found = key
                end
            end
        end
    end
    return found
end

-- SAB's CharacterKey, without its one-off migration of old keys (we never write its settings).
local function characterKey(root)
    local okN, name, surname = pcall(UnitName, "player")
    if not okN or type(name) ~= "string" then name = "Unknown" end
    local okR, realm = pcall(GetRealmName)
    if not okR or type(realm) ~= "string" or not realm:match("%S") then realm = nil end
    local profiles = type(root.profiles) == "table" and root.profiles or {}
    local own = type(root.ownSettings) == "table" and root.ownSettings or {}
    if type(surname) ~= "string" or surname == "" then
        local key = realm and (name .. " - " .. realm)
        if key and (profiles[key] ~= nil or own[key] ~= nil) then return key end
        local known = knownKey(root, name)
        if known then return known end
        return key or (name .. " - " .. (rulesetName() or "Unknown"))
    end
    local consts = Constants and Constants.CharacterNameSeparatorConsts
    local sep = consts and consts.CHARACTERNAME_SURNAME_SEPARATOR or " "
    return name .. sep .. surname .. " - " .. (rulesetName() or realm or "Unknown")
end

-- The settings SAB uses for this character: its own profile when it asked for one, else the account-wide ones
-- (root.global; flat in the root on versions before profiles).
local function activeSettings()
    local root = _G.SmoothAnimatedBarsDB
    if type(root) ~= "table" then return nil end
    local global = type(root.global) == "table" and root.global or root
    local key = characterKey(root)
    if key and type(root.ownSettings) == "table" and root.ownSettings[key] == true
        and type(root.profiles) == "table" and type(root.profiles[key]) == "table" then
        return root.profiles[key]
    end
    return global
end

local function savedPrefer()
    local root = _G.UsefulPlatesAndTooltipsDB
    return (type(root) == "table" and root.sabPrefer == "ours") and "ours" or "sab"
end

local function fire()
    for i = 1, #callbacks do pcall(callbacks[i], prefer) end
end

local function put(kind, surface, value, changed)
    value = value and true or false
    local t = cache[kind]
    if t[surface] ~= value then
        t[surface] = value
        return true
    end
    return changed
end

-- Re-reads SAB's state and settings and our preference; tells OnChange listeners when anything changed.
function SABC.Refresh()
    if refreshing then return false end
    refreshing = true
    lastRefreshAt = type(GetTime) == "function" and GetTime() or 0
    local wasLoaded, wasPrefer = loaded, prefer
    loaded = addOnLoaded(SAB_NAME)
    -- SAB turns its DoT marker off while DoesItDie is loaded (Marker.lua, OtherAddOn).
    stepAside = addOnLoaded("DoesItDie")
    prefer = savedPrefer()
    local db = loaded and activeSettings() or nil
    local function get(key)
        if not db then return false end
        local v = db[key]
        if v == nil then v = DEFAULTS[key] end
        return v and true or false
    end
    local dots = get("dots") and not stepAside
    local plateDots = get("plateDots") and get("plateHealth") and not stepAside
    local ext = get("externalBars")
    local heals = get("heals")
    local pHealth, pPower, tHealth = get("playerHealth"), get("playerPower"), get("targetHealth")
    -- What SAB draws where (Marker.lua, HealMarker.lua, Shield.lua, Soul.lua, ManaCost.lua); anything else is false.
    local want = {
        dots = { target = dots and tHealth, external = dots and ext,
            plate = plateDots, plateExternal = plateDots and ext },
        heals = { player = heals and pHealth, party = heals and get("partyHealth"), raid = heals and get("raidHealth"),
            external = heals and ext },
        drink = { player = heals and pPower },
        shield = { player = get("shield") and pHealth },
        weakenedSoul = { player = get("weakenedSoul") and pHealth },
        manaCost = { player = get("manaCost") and pPower },
    }
    local changed = wasLoaded ~= loaded or wasPrefer ~= prefer
    for _, kind in ipairs(KINDS) do
        for _, surface in ipairs(SURFACES) do
            changed = put(kind, surface, want[kind][surface], changed)
        end
    end
    refreshing = false
    if changed then fire() end
    return changed
end

function SABC.Loaded()
    return loaded
end

local function sabOwnsExternalBar(bar)
    local api = _G.SmoothAnimatedBars
    if type(api) ~= "table" or type(bar) ~= "table" or isSecret(bar) then return nil end
    local okL, fnL = pcall(function() return api.IsLive end)
    if okL and type(fnL) == "function" then
        local ok, live = pcall(fnL, bar)
        if ok and type(live) == "boolean" then return live end
    end
    local okH, fnH = pcall(function() return api.HasBar end)
    if okH and type(fnH) == "function" then
        local ok, has = pcall(fnH, bar)
        if ok and type(has) == "boolean" then return has end
    end
    return nil
end

-- Checks whether `bar` belongs to Blizzard's own frame for `surface` (or SAB's own TallFrames replacement).
-- Returns nil when none of Blizzard's globals for that surface exist (minimal unit-test mocks), true when
-- `bar` is Blizzard's/SAB's, and false when `bar` belongs to a third-party unit-frame addon (ElvUI, SUF, HydraUI, ...).
local function isBlizzardSurfaceBar(surface, bar)
    if type(bar) ~= "table" or isSecret(bar) then return nil end
    if surface == "player" then
        local pf = _G.PlayerFrame
        local prd = _G.PersonalResourceDisplayFrame or _G.ClassNameplateManaBarFrame
        if not pf and not prd and not _G.PlayerFrameHealthBar and not _G.PlayerFrameManaBar then return nil end
        if bar == _G.PlayerFrameHealthBar or bar == _G.PlayerFrameManaBar then return true end
        local cur = bar
        for _ = 1, 10 do
            if cur == pf or (prd and cur == prd) then return true end
            if type(cur.GetName) == "function" then
                local okN, nm = pcall(cur.GetName, cur)
                if okN and not isSecret(nm) and type(nm) == "string"
                    and (nm:find("^PlayerFrame") or nm:find("^SmoothAnimatedBars") or nm:find("^SAB")) then
                    return true
                end
            end
            if type(cur.GetParent) ~= "function" then break end
            local okP, p = pcall(cur.GetParent, cur)
            if not okP or isSecret(p) or type(p) ~= "table" or p == _G.UIParent then break end
            cur = p
        end
        return false
    elseif surface == "target" then
        local tf = _G.TargetFrame
        if not tf and not _G.TargetFrameHealthBar then return nil end
        if bar == _G.TargetFrameHealthBar then return true end
        local cur = bar
        for _ = 1, 10 do
            if cur == tf then return true end
            if type(cur.GetName) == "function" then
                local okN, nm = pcall(cur.GetName, cur)
                if okN and not isSecret(nm) and type(nm) == "string"
                    and (nm:find("^TargetFrame") or nm:find("^SmoothAnimatedBars") or nm:find("^SAB")) then
                    return true
                end
            end
            if type(cur.GetParent) ~= "function" then break end
            local okP, p = pcall(cur.GetParent, cur)
            if not okP or isSecret(p) or type(p) ~= "table" or p == _G.UIParent then break end
            cur = p
        end
        return false
    elseif surface == "party" then
        local cur = bar
        for _ = 1, 10 do
            if (_G.PartyFrame and cur == _G.PartyFrame) then return true end
            if type(cur.GetName) == "function" then
                local okN, nm = pcall(cur.GetName, cur)
                if okN and not isSecret(nm) and type(nm) == "string"
                    and (nm:find("^PartyMemberFrame") or nm:find("^PartyFrame")) then
                    return true
                end
            end
            if type(cur.GetParent) ~= "function" then break end
            local okP, p = pcall(cur.GetParent, cur)
            if not okP or isSecret(p) or type(p) ~= "table" or p == _G.UIParent then break end
            cur = p
        end
        return false
    elseif surface == "raid" then
        local cur = bar
        for _ = 1, 10 do
            if (_G.CompactRaidFrameContainer and cur == _G.CompactRaidFrameContainer)
                or (_G.CompactPartyFrame and cur == _G.CompactPartyFrame) then
                return true
            end
            if type(cur.GetName) == "function" then
                local okN, nm = pcall(cur.GetName, cur)
                if okN and not isSecret(nm) and type(nm) == "string"
                    and (nm:find("^CompactRaid") or nm:find("^CompactParty")) then
                    return true
                end
            end
            if type(cur.GetParent) ~= "function" then break end
            local okP, p = pcall(cur.GetParent, cur)
            if not okP or isSecret(p) or type(p) ~= "table" or p == _G.UIParent then break end
            cur = p
        end
        return false
    end
    return nil
end

function SABC.Raw(kind, surface, bar)
    if not loaded then return false end
    local now = type(GetTime) == "function" and GetTime() or 0
    if not refreshing and now - lastRefreshAt >= 1.0 then
        SABC.Refresh()
        if not loaded then return false end
    end
    local t = cache[kind]
    if not t then return false end
    if bar ~= nil then
        local extLive = sabOwnsExternalBar(bar)
        if surface == "plateExternal" then
            return (extLive == true) and t.plateExternal == true or false
        end
        if surface == "external" then
            return (extLive == true or extLive == nil) and t.external == true or false
        end
        if extLive == true then
            -- SAB only draws external markers for target DoTs, external plate DoTs, and external player heals.
            if surface == "plate" then return t.plateExternal == true end
            if surface == "target" and kind == "dots" then return t.external == true end
            if surface == "player" and kind == "heals" then return t.external == true end
            return false
        end
        local blizz = isBlizzardSurfaceBar(surface, bar)
        if blizz == false then return false end
    elseif surface == "plateExternal" then
        return false
    end
    return t[surface] == true
end

function SABC.Draws(kind, surface, bar)
    if not loaded or prefer ~= "sab" then return false end
    return SABC.Raw(kind, surface, bar)
end

function SABC.Prefer()
    return prefer
end

function SABC.SetPrefer(v)
    v = (v == "ours") and "ours" or "sab"
    local root = (type(BIT.GlobalDB) == "function" and BIT.GlobalDB()) or nil
    if type(root) ~= "table" then
        if type(_G.UsefulPlatesAndTooltipsDB) ~= "table" then _G.UsefulPlatesAndTooltipsDB = {} end
        root = _G.UsefulPlatesAndTooltipsDB
    end
    root.sabPrefer = v
    if prefer ~= v then
        prefer = v
        fire()
    end
end

function SABC.OnChange(fn)
    if type(fn) ~= "function" then return end
    for i = 1, #callbacks do if callbacks[i] == fn then return end end
    callbacks[#callbacks + 1] = fn
end

-- Plain text of what SAB draws now, whatever the preference ("" when nothing or not loaded).
local KIND_LABEL = {
    dots = "DoTs", heals = "heals", drink = "drink mana", shield = "shields",
    weakenedSoul = "Weakened Soul", manaCost = "mana cost",
}
local SURFACE_LABEL = { target = "target", focus = "focus", player = "player", party = "party", raid = "raid",
    plate = "nameplates", plateExternal = "other addons' nameplates", external = "other addons' bars" }

function SABC.Summary()
    if not loaded then return "" end
    local L = BIT.L or function(s) return s end
    local parts = {}
    for _, kind in ipairs(KINDS) do
        local where = {}
        for _, surface in ipairs(SURFACES) do
            if cache[kind][surface] then where[#where + 1] = L(SURFACE_LABEL[surface]) end
        end
        if #where > 0 then parts[#parts + 1] = L(KIND_LABEL[kind]) .. " (" .. table.concat(where, ", ") .. ")" end
    end
    return table.concat(parts, "; ")
end

local function onSABEvent()
    SABC.Refresh()
end

local function hookSAB()
    if hooked or not loaded then return end
    local api = _G.SmoothAnimatedBars
    if type(api) ~= "table" then return end
    local ok, reg = pcall(function() return api.RegisterCallback end)
    if ok and type(reg) == "function" and pcall(reg, onSABEvent) then hooked = true end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= ADDON and name ~= SAB_NAME and name ~= "DoesItDie" then return end
    SABC.Refresh()
    hookSAB()
end)

SABC.Refresh()
