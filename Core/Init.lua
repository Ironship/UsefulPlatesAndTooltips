-- UsefulPlatesAndTooltips: one addon made of parts (modules), each of which can be switched off.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Every module keeps its own namespace, BIT.Module(name), so two modules can both have a "db"
-- or an "L" without meeting. A module's code runs at load like any addon's; at ADDON_LOADED,
-- the first moment the saved settings can be read, it asks BIT.ShouldRun(name) and, when the
-- answer is no, unregisters its events and stays silent. Switching a module on or off takes
-- effect at the next /reload.

local ADDON, BIT = ...
BIT = BIT or {}
BIT.name = ADDON or "UsefulPlatesAndTooltips"
BIT.modules = {} -- name -> the module's namespace
BIT.order = {}   -- module names in the order their files load: the order of the settings tabs
BIT.state = {}   -- name -> "on" | "off", decided at ADDON_LOADED

function BIT.Module(name)
  local m = BIT.modules[name]
  if not m then
    m = { moduleName = name }
    BIT.modules[name] = m
    BIT.order[#BIT.order + 1] = name
  end
  return m
end

local function say(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cff66bbffDoesItDiePlus|r: " .. tostring(msg))
  elseif print then
    print("DoesItDiePlus: " .. tostring(msg))
  end
end
BIT.Say = say

-- Unified chat line for every module: consistent "|cff<hex><name>|r: <msg>" format.
function BIT.SayModule(name, msg, colorHex)
  local hex = (type(colorHex) == "string" and #colorHex == 6) and colorHex or "66bbff"
  local prefix = "|cff" .. hex .. tostring(name or "DoesItDiePlus") .. "|r: "
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage(prefix .. tostring(msg))
  elseif print then
    print(tostring(name or "DoesItDiePlus") .. ": " .. tostring(msg))
  end
end

---------------------------------------------------------------------------------------------
-- Saved settings and character profiles:
--   UsefulPlatesAndTooltipsDB (root / BIT.GlobalDB()):
--     language, window, perf, probes   -- account-wide, shared by every profile
--     modules, appearance, frames      -- the shared "Default" profile (kept in place for full
--                                         compatibility; ported modules keep their own globals
--                                         for "Default")
--     profileKeys[charKey] = name      -- per-character profile choice (missing => "Default")
--     profiles[name] = {               -- non-Default profiles (character or custom named)
--       modules    = { [moduleName] = { enabled = bool, ... } },
--       appearance = { ... },
--       frames     = { ... },
--       ported     = { SpellDamageInfo = {...}, DoTInfo = {...}, ResourceDing = {...} },
--     }
-- BIT.DB() returns the active profile table for this session (locked when the root DB is bound
-- at ADDON_LOADED so running modules never split-brain across two profiles before /reload).
-- BIT.PortedDB(name) returns the active profile's sub-table for a ported module.
---------------------------------------------------------------------------------------------

local DEFAULT_PROFILE = "Default"
local MAX_PROFILE_NAME = 48

local PORTED_LEGACY = {
  SpellDamageInfo = "UsefulPlatesAndTooltips_SpellDamageInfoDB",
  DoTInfo = "UsefulPlatesAndTooltips_DoTInfoDB",
  ResourceDing = "UsefulPlatesAndTooltips_ResourceDingDB",
}
BIT.PORTED_STORES = PORTED_LEGACY

-- Per-character learned/diagnostic keys stripped when copying one profile into another,
-- and preserved when resetting or overwriting a profile so learned ticks/history stay intact.
local TRANSIENT_MODULE_KEYS = {
  CastPrediction = { log = true, learned = true },
  TriggerGlow = { log = true, lethalOther = true },
  StatsInfo = { log = true },
  HealPrediction = { log = true },
}
local TRANSIENT_PORTED_KEYS = {
  DoTInfo = { log = true, ticks = true, tickWeights = true, intervals = true, chars = true, auras = true,
    rendAndTearScaled = true, firePowerRelearned = true, execRatios = true, execLearnVersion = true },
  SpellDamageInfo = { castHistory = true, misses = true, dump = true, dumpAll = true, dumpItems = true, interfaceLang = true },
}
local PRESERVED_MODULE_KEYS = {
  CastPrediction = { learned = true, talentEngine = true, bakedDescVersion = true },
}
local PRESERVED_PORTED_KEYS = {
  DoTInfo = { chars = true, ticks = true, tickWeights = true, intervals = true, version = true,
    rendAndTearScaled = true, firePowerRelearned = true, execRatios = true, execLearnVersion = true },
  SpellDamageInfo = { castHistory = true },
}

-- Shared low-level primitives used across Core/ and Modules/ (one canonical implementation).
local WHITE = "Interface\\Buttons\\WHITE8X8"

local function isSecret(v)
  local fn = issecretvalue
  return type(fn) == "function" and fn(v) == true
end

local function unpackOk(ok, ...)
  if ok then return ... end
  return nil
end

local function tryCall(fn, ...)
  if type(fn) ~= "function" then return nil end
  return unpackOk(pcall(fn, ...))
end

local function safeCall(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, value = pcall(fn, ...)
  if ok and not isSecret(value) then return value end
  return nil
end

local function usableFrame(frame)
  if isSecret(frame) or type(frame) ~= "table" then return nil end
  if type(frame.IsForbidden) == "function" then
    local ok, forbidden = pcall(frame.IsForbidden, frame)
    if not ok or isSecret(forbidden) or forbidden then return nil end
  end
  return frame
end

-- The target's non-forbidden nameplate frame, or nil. When `hostileLiving` is true, also
-- requires an existing, attackable, living target (shared by Range, Dots, Shards, PlateLayout).
local function targetPlate(hostileLiving)
  if hostileLiving then
    if safeCall(UnitExists, "target") ~= true then return nil end
    if safeCall(UnitCanAttack, "player", "target") == false then return nil end
    if safeCall(UnitIsDeadOrGhost, "target") == true then return nil end
  end
  if type(C_NamePlate) ~= "table" or type(C_NamePlate.GetNamePlateForUnit) ~= "function" then return nil end
  return usableFrame(safeCall(C_NamePlate.GetNamePlateForUnit, "target"))
end

local function callMethod(obj, method, ...)
  local isSec = type(issecretvalue) == "function" and issecretvalue or nil
  if isSec and isSec(obj) then return nil end
  if type(obj) ~= "table" and type(obj) ~= "userdata" then return nil end
  local fn = obj[method]
  if (isSec and isSec(fn)) or type(fn) ~= "function" then return nil end
  local value = fn(obj, ...)
  if isSec and isSec(value) then return nil end
  return value
end

local function safeMethod(obj, method, ...)
  local ok, value = pcall(callMethod, obj, method, ...)
  if ok then return value end
  return nil
end

local function inCombat()
  return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

local function clamp(value, lo, hi)
  if value < lo then return lo end
  if value > hi then return hi end
  return value
end

local function trim(text)
  if type(text) ~= "string" then return "" end
  if type(strtrim) == "function" then return strtrim(text) end
  return text:match("^%s*(.-)%s*$") or ""
end

local function deepCopy(value, skipKeys)
  if type(value) ~= "table" then return value end
  local out = {}
  for k, v in pairs(value) do
    if not (skipKeys and skipKeys[k]) then
      out[k] = deepCopy(v)
    end
  end
  return out
end

local function clearMap(t)
  for k in pairs(t) do t[k] = nil end
end

local function clearArray(t)
  for i = #t, 1, -1 do t[i] = nil end
end

-- Opts overlay frames into UntrustedLayoutScriptExecution when the client ships Blizzard's
-- template (Forever / Retail 12.x), so SetPoint/SetAllPoints/SetParent onto frames that carry
-- that aspect (e.g. Platynator/CustomAuraContainer health bars) is permitted without errors.
local LAYOUT_SAFE_TEMPLATE = "DisableUntrustedLayoutScriptsTemplate"
local cachedLayoutTemplateFn, cachedLayoutTemplate = false, nil
local function layoutSafeTemplate()
  local getInfo = type(C_XMLUtil) == "table" and C_XMLUtil.GetTemplateInfo or nil
  if cachedLayoutTemplateFn == getInfo then return cachedLayoutTemplate end
  cachedLayoutTemplateFn = getInfo
  if type(getInfo) == "function" then
    local ok, info = pcall(getInfo, LAYOUT_SAFE_TEMPLATE)
    cachedLayoutTemplate = (ok and not isSecret(info) and type(info) == "table") and LAYOUT_SAFE_TEMPLATE or nil
  else
    cachedLayoutTemplate = LAYOUT_SAFE_TEMPLATE
  end
  return cachedLayoutTemplate
end

local function createOverlayFrame(frameType, name, parent, inherits)
  local tmpl = layoutSafeTemplate()
  if tmpl then
    local merged = inherits
    if type(merged) == "string" and merged ~= "" then
      if not merged:find(tmpl, 1, true) then
        merged = merged .. ", " .. tmpl
      end
    else
      merged = tmpl
    end
    local ok, frame = pcall(CreateFrame, frameType, name, parent, merged)
    if ok and frame then return frame end
    if not (type(C_XMLUtil) == "table" and type(C_XMLUtil.GetTemplateInfo) == "function") then
      cachedLayoutTemplate = nil
    end
  end
  return CreateFrame(frameType, name, parent, inherits)
end

-- Native C-side StatusBar interpolation (WoW 12.x / Forever): smooths even combat-secret
-- values with zero per-frame Lua work. Falls back cleanly to plain SetValue on clients
-- without Enum.StatusBarInterpolation (Classic Era, offline test harnesses).
function BIT.HasSmoothBarInterpolation()
  local interp = Enum and Enum.StatusBarInterpolation
  return interp ~= nil and interp.ExponentialEaseOut ~= nil
end

function BIT.SetSmoothBarValue(bar, value, immediate)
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

local function coverSpan(texture, span)
  texture:SetPoint("TOPLEFT", span, "TOPLEFT")
  texture:SetPoint("BOTTOMRIGHT", span, "BOTTOMRIGHT")
end

-- Four hairline edge textures anchored to `span` (top, bottom, left, right), used by
-- bar outlines and marker borders so edges track secret-driven fill widths without layout scripts.
local function createSpanOutline(parent, span, thickness, subLevel)
  local edges = {}
  local function edge(p1, p2, horiz)
    local tex = parent:CreateTexture(nil, "OVERLAY", nil, subLevel)
    tex:SetTexture(WHITE)
    tex:SetPoint(p1, span, p1)
    tex:SetPoint(p2, span, p2)
    if thickness then
      if horiz then tex:SetHeight(thickness) else tex:SetWidth(thickness) end
    end
    edges[#edges + 1] = tex
  end
  edge("TOPLEFT", "TOPRIGHT", true)
  edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
  edge("TOPLEFT", "BOTTOMLEFT", false)
  edge("TOPRIGHT", "BOTTOMRIGHT", false)
  return edges
end

-- Clipped StatusBar kill-icon widget shared by DoTInfo, Execute and CastPrediction:
-- the icon rides the right edge of a wide invisible StatusBar inside a clipping window,
-- so feeding raw (possibly secret) current health as max and damage as value reveals the
-- icon natively once damage >= health.
local function createKillIcon(parent, name, pulseOpts)
  local window = createOverlayFrame("Frame", name, parent)
  window:SetClipsChildren(true)
  local bar = createOverlayFrame("StatusBar", nil, window)
  bar:SetPoint("RIGHT", window, "RIGHT")
  bar:SetStatusBarTexture(WHITE)
  bar:SetStatusBarColor(0, 0, 0, 0)
  local icon = bar:CreateTexture(nil, "OVERLAY")
  icon:SetPoint("RIGHT", bar:GetStatusBarTexture(), "RIGHT")
  local pulse, pulseAlpha
  if type(pulseOpts) == "table" then
    pulse = icon:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    pulseAlpha = pulse:CreateAnimation("Alpha")
    pulseAlpha:SetFromAlpha(pulseOpts.fromAlpha or 1)
    pulseAlpha:SetToAlpha(pulseOpts.toAlpha or 0.68)
    pulseAlpha:SetDuration(pulseOpts.duration or 0.7)
    if pulseOpts.smoothing then pulseAlpha:SetSmoothing(pulseOpts.smoothing) end
    -- Crisp 2D breathing pulse (scales 0.88..1.00 + gentle 0.9 px float so even 20 px icons stay inside the clipped window).
    local okS, scaleAnim = pcall(pulse.CreateAnimation, pulse, "Scale")
    if okS and type(scaleAnim) == "table" then
      if type(scaleAnim.SetScaleFrom) == "function" and type(scaleAnim.SetScaleTo) == "function" then
        pcall(scaleAnim.SetScaleFrom, scaleAnim, 1, 1)
        pcall(scaleAnim.SetScaleTo, scaleAnim, 0.88, 0.88)
      elseif type(scaleAnim.SetScale) == "function" then
        pcall(scaleAnim.SetScale, scaleAnim, 0.88, 0.88)
      end
      if type(scaleAnim.SetDuration) == "function" then pcall(scaleAnim.SetDuration, scaleAnim, pulseOpts.duration or 0.7) end
      if pulseOpts.smoothing and type(scaleAnim.SetSmoothing) == "function" then pcall(scaleAnim.SetSmoothing, scaleAnim, pulseOpts.smoothing) end
    end
    local okT, bobAnim = pcall(pulse.CreateAnimation, pulse, "Translation")
    if okT and type(bobAnim) == "table" and type(bobAnim.SetOffset) == "function" then
      pcall(bobAnim.SetOffset, bobAnim, 0, 0.9)
      if type(bobAnim.SetDuration) == "function" then pcall(bobAnim.SetDuration, bobAnim, pulseOpts.duration or 0.7) end
      if pulseOpts.smoothing and type(bobAnim.SetSmoothing) == "function" then pcall(bobAnim.SetSmoothing, bobAnim, pulseOpts.smoothing) end
    end
  end
  return window, bar, icon, pulse, pulseAlpha
end

-- Anchors `frame` on one of the four edges of `bar` ("above", "below", "left", "right").
local function anchorAroundBar(frame, bar, pos, ox, oy, padAbove, padBelow, padLeft, padRight)
  ox, oy = ox or 0, oy or 0
  if pos == "above" then
    frame:SetPoint("BOTTOM", bar, "TOP", ox, (padAbove or 4) + oy)
  elseif pos == "below" then
    frame:SetPoint("TOP", bar, "BOTTOM", ox, -(padBelow or 4) + oy)
  elseif pos == "left" then
    frame:SetPoint("RIGHT", bar, "LEFT", -(padLeft or 4) + ox, oy)
  else
    frame:SetPoint("LEFT", bar, "RIGHT", (padRight or 4) + ox, oy)
  end
end

local cachedPlayerClass, cachedUnitClassFn
local function playerClass()
  local fn = UnitClass
  if cachedPlayerClass and cachedUnitClassFn == fn then return cachedPlayerClass end
  if type(fn) ~= "function" then return nil end
  local ok, _, token = pcall(fn, "player")
  if ok and not isSecret(token) and type(token) == "string" and token ~= "" then
    cachedPlayerClass, cachedUnitClassFn = token, fn
    return token
  end
  return nil
end

local STRATA_RANK = {
  BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}

-- Highest strata/level of `root` and visible descendants (zero-closure, zero-table walk).
-- Hidden frames are skipped (depth > 0) so Edit Mode's hidden selection overlays don't lift marks above WorldMapFrame.
local layerState = { topStrata = "BACKGROUND", topLevel = 0, visited = 0, maxFrames = 300, sawSecret = false, skip = nil }
local visitLayerNode
local function visitLayerChildren(depth, ok, ...)
  if not ok then return end
  local n = select("#", ...)
  for i = 1, n do
    if layerState.visited > layerState.maxFrames then break end
    visitLayerNode(select(i, ...), depth + 1)
  end
end
visitLayerNode = function(frame, depth)
  if type(frame) ~= "table" or isSecret(frame) then return end
  if frame == layerState.skip or (BIT.OwnOverlays and BIT.OwnOverlays[frame]) then return end
  -- Count examined nodes before the visibility/forbidden filters so maxFrames stays a hard cap
  -- on traversal work (and callers' visited > maxFrames truncation check stays truthful).
  layerState.visited = layerState.visited + 1
  if layerState.visited > layerState.maxFrames then return end
  if depth > 0 and type(frame.IsShown) == "function" then
    local okShown, isShown = pcall(frame.IsShown, frame)
    if okShown and not isSecret(isShown) and isShown == false then return end
  end
  if type(frame.IsForbidden) == "function" then
    local okF, forbidden = pcall(frame.IsForbidden, frame)
    if not okF or isSecret(forbidden) or forbidden then return end
  end
  local okS, strata = pcall(frame.GetFrameStrata, frame)
  local okL, level = pcall(frame.GetFrameLevel, frame)
  if not okS or not okL then return end
  if not isSecret(strata) and not isSecret(level)
      and type(strata) == "string" and type(level) == "number" then
    local rank, topRank = STRATA_RANK[strata] or 0, STRATA_RANK[layerState.topStrata] or 0
    if rank > topRank then
      layerState.topStrata, layerState.topLevel = strata, level
    elseif rank == topRank and level > layerState.topLevel then
      layerState.topLevel = level
    end
  elseif isSecret(strata) or isSecret(level) then
    layerState.sawSecret = true
  end
  if depth < 6 and type(frame.GetChildren) == "function" then
    visitLayerChildren(depth, pcall(frame.GetChildren, frame))
  end
end

local function topLayer(root, maxFrames, skipFrame)
  if not root or root == UIParent then return nil end
  layerState.topStrata = "BACKGROUND"
  layerState.topLevel = 0
  layerState.visited = 0
  layerState.maxFrames = maxFrames or 300
  layerState.sawSecret = false
  layerState.skip = skipFrame
  visitLayerNode(root, 0)
  return layerState.topStrata, layerState.topLevel, layerState.visited, layerState.sawSecret
end

-- Value-by-value look-settings change check (zero allocations when unchanged).
-- Returns nil if `tbl`'s `keys` (plus optional extra1/extra2) match `applied`, else a snapshot to pass next time.
local function settingsChanged(applied, tbl, keys, extra1, extra2, extra3)
  if applied and applied.extra1 == extra1 and applied.extra2 == extra2 and applied.extra3 == extra3 then
    local prev = applied.values
    local same = true
    for i = 1, #keys do
      local key = keys[i]
      if prev[key] ~= tbl[key] then same = false; break end
    end
    if same then return nil end
  end
  local values = {}
  for i = 1, #keys do
    local key = keys[i]
    values[key] = tbl[key]
  end
  return { values = values, extra1 = extra1, extra2 = extra2, extra3 = extra3 }
end

-- The resource word for a power type: localized through L's POWER_* fields for the four
-- classic resources when L is given, English otherwise. The other resources (holy power,
-- soul shards, chi, ...) are named from Enum.PowerType at runtime, never by number, so a
-- per-cost label cannot call them "mana".
local POWER_WORDS
local function powerWords()
  if POWER_WORDS then return POWER_WORDS end
  POWER_WORDS = {}
  local words = { Mana = "mana", Rage = "rage", Focus = "focus", Energy = "energy",
    ComboPoints = "combo points", Runes = "runes", RunicPower = "runic power",
    SoulShards = "soul shards", HolyPower = "holy power", Maelstrom = "maelstrom",
    Chi = "chi", Insanity = "insanity", ArcaneCharges = "arcane charges",
    Fury = "fury", Pain = "pain", Essence = "essence", LunarPower = "lunar power" }
  local enum = Enum and Enum.PowerType
  if type(enum) == "table" then
    for name, word in pairs(words) do
      local value = enum[name]
      if type(value) == "number" then POWER_WORDS[value] = word end
    end
  end
  return POWER_WORDS
end

function BIT.PowerWord(powerType, L)
  local key = powerType == 1 and "POWER_RAGE" or powerType == 2 and "POWER_FOCUS"
    or powerType == 3 and "POWER_ENERGY" or powerType == 0 and "POWER_MANA" or nil
  if key and L and type(L[key]) == "string" then return L[key] end
  return powerWords()[powerType] or "mana"
end

-- The spell's own resource costs as the client states them, or nil when the spell id is not a number, the
-- client cannot say, or the values are hidden. One reader behind BIT.SpellCost (the player's current
-- resource) and BIT.SpellCostOfType (one named resource: the casting bar's mana segment, an execute's
-- rage or energy).
local function readCosts(spellID)
  if isSecret(spellID) or type(spellID) ~= "number" then return nil end
  local get = (C_Spell and type(C_Spell.GetSpellPowerCost) == "function" and C_Spell.GetSpellPowerCost)
    or (type(GetSpellPowerCost) == "function" and GetSpellPowerCost) or nil
  if type(get) ~= "function" then return nil end
  local ok, costs = pcall(get, spellID)
  if not ok or isSecret(costs) or type(costs) ~= "table" then return nil end
  return costs
end

local function readableCost(entry)
  if type(entry) ~= "table" or isSecret(entry) then return nil end
  local cost, pType = entry.cost, entry.type
  if isSecret(cost) or isSecret(pType) or type(cost) ~= "number" or cost < 0 or cost >= math.huge
    or type(pType) ~= "number" then return nil end
  return cost, pType
end

-- The spell's own resource cost as the client states it for the player: the cost in the player's current
-- resource (mana, rage, focus or energy) when the client lists one, else the first positive cost. Returns
-- amount, powerType (Enum.PowerType number: 0 mana, 1 rage, 2 focus, 3 energy), or nil when the spell is
-- free, the client cannot say, or the values are hidden. Shared by SpellDamageInfo's per-cost buttons and
-- tooltip efficiency line and CastPrediction's per-cost label.
local function spellCost(spellID)
  local costs = readCosts(spellID)
  if not costs then return nil end
  local want
  if type(UnitPowerType) == "function" then
    local okP, pType = pcall(UnitPowerType, "player")
    if okP and not isSecret(pType) and type(pType) == "number" then want = pType end
  end
  local fallbackCost, fallbackType
  for _, entry in ipairs(costs) do
    local cost, pType = readableCost(entry)
    if cost and cost > 0 then
      if want == nil or pType == want then return cost, pType end
      if not fallbackCost then fallbackCost, fallbackType = cost, pType end
    end
  end
  return fallbackCost, fallbackType
end

-- The spell's cost in one named resource (Enum.PowerType number), or nil when the client lists none for it.
-- A zero cost is returned as 0: the caller decides whether a free cast counts.
local function spellCostOfType(spellID, powerType)
  if type(powerType) ~= "number" then return nil end
  local costs = readCosts(spellID)
  if not costs then return nil end
  for _, entry in ipairs(costs) do
    local cost, pType = readableCost(entry)
    if cost and pType == powerType then return cost, pType end
  end
  return nil
end

BIT.IsSecret = isSecret
-- Retail or Forever/Era? Forever answers WOW_PROJECT_ID like Retail, so the client version
-- decides: Retail is 10 and up, Forever 1.60, Classic Era 1.15. Cached on the first readable
-- answer; a failed or secret read returns false uncached and retries on the next call. The
-- single implementation for every module (this file loads first in both TOCs).
local function clientVersion()
  if BIT._verFn == GetBuildInfo and BIT._verMajor ~= nil then return BIT._verMajor, BIT._verMinor end
  if type(GetBuildInfo) ~= "function" then return nil, nil end
  local ok, version = pcall(GetBuildInfo)
  if not ok or isSecret(version) or type(version) ~= "string" then return nil, nil end
  local major, minor = version:match("^(%d+)%.?(%d*)")
  major, minor = tonumber(major), tonumber(minor)
  if not major then return nil, nil end
  BIT._verFn = GetBuildInfo
  BIT._verMajor = major
  BIT._verMinor = minor or 0
  return BIT._verMajor, BIT._verMinor
end
BIT.IsRetail = function()
  local major = clientVersion()
  return major ~= nil and major >= 10
end
BIT.IsForever = function()
  local major, minor = clientVersion()
  return major == 1 and minor ~= nil and minor >= 60
end
BIT.DescriptionHasStats = function()
  return BIT.IsRetail() or BIT.IsForever()
end
BIT.WHITE = WHITE
BIT.TryCall = tryCall
BIT.SafeCall = safeCall
BIT.SafeMethod = safeMethod
BIT.UsableFrame = usableFrame
BIT.TargetPlate = targetPlate
BIT.CreateOverlayFrame = createOverlayFrame
BIT.CoverSpan = coverSpan
BIT.CreateSpanOutline = createSpanOutline
BIT.CreateKillIcon = createKillIcon
BIT.AnchorAroundBar = anchorAroundBar
BIT.InCombat = inCombat
BIT.Clamp = clamp
BIT.Trim = trim
BIT.DeepCopy = deepCopy
BIT.ClearMap = clearMap
BIT.ClearArray = clearArray
BIT.PlayerClass = playerClass
BIT.STRATA_RANK = STRATA_RANK
BIT.TopLayer = topLayer
BIT.OwnOverlays = BIT.OwnOverlays or setmetatable({}, { __mode = "k" })
BIT.SettingsChanged = settingsChanged
BIT.SpellCost = spellCost
BIT.SpellCostOfType = spellCostOfType

local function characterKey()
  if type(UnitName) ~= "function" then return nil end
  local okN, name = pcall(UnitName, "player")
  if not okN or isSecret(name) or type(name) ~= "string" or name == "" then return nil end
  if UNKNOWNOBJECT and name == UNKNOWNOBJECT then return nil end
  local realm
  if type(GetRealmName) == "function" then
    local okR, r = pcall(GetRealmName)
    if okR and not isSecret(r) and type(r) == "string" and r ~= "" then realm = r end
  end
  return realm and (name .. " - " .. realm) or name
end

local function ensureProfileShape(profile)
  if type(profile) ~= "table" then profile = {} end
  if type(profile.modules) ~= "table" then profile.modules = {} end
  if type(profile.ported) ~= "table" then profile.ported = {} end
  return profile
end

local function ensureLegacyPorted(name)
  local globalName = PORTED_LEGACY[name]
  if not globalName then return {} end
  local tbl = rawget(_G, globalName)
  if type(tbl) ~= "table" then
    tbl = {}
    _G[globalName] = tbl
  end
  return tbl
end

local function readProfileView(root, name)
  if name == DEFAULT_PROFILE then
    local ported = {}
    for modName, globalName in pairs(PORTED_LEGACY) do
      local tbl = rawget(_G, globalName)
      if type(tbl) == "table" then ported[modName] = tbl end
    end
    return {
      modules = type(root.modules) == "table" and root.modules or {},
      appearance = type(root.appearance) == "table" and root.appearance or nil,
      frames = type(root.frames) == "table" and root.frames or nil,
      artStyle = type(root.artStyle) == "string" and root.artStyle or nil,
      globalPreset = type(root.globalPreset) == "string" and root.globalPreset or nil,
      ported = ported,
    }
  end
  return type(root.profiles[name]) == "table" and root.profiles[name] or nil
end

local function writeProfileData(root, name, data)
  if name == DEFAULT_PROFILE then
    root.modules = type(data.modules) == "table" and data.modules or {}
    root.appearance = data.appearance
    root.frames = data.frames
    root.artStyle = type(data.artStyle) == "string" and data.artStyle or nil
    root.globalPreset = type(data.globalPreset) == "string" and data.globalPreset or nil
    for modName, globalName in pairs(PORTED_LEGACY) do
      local tbl = type(data.ported) == "table" and data.ported[modName] or nil
      _G[globalName] = type(tbl) == "table" and tbl or {}
    end
    return
  end
  root.profiles[name] = ensureProfileShape(data)
end

local boundRoot, activeProfileName, activeProfile, profileDirty

local function globalDB()
  if type(UsefulPlatesAndTooltipsDB) ~= "table" then UsefulPlatesAndTooltipsDB = {} end
  local root = UsefulPlatesAndTooltipsDB
  if boundRoot ~= root then
    if type(root.modules) ~= "table" then root.modules = {} end
    if type(root.profileKeys) ~= "table" then root.profileKeys = {} end
    if type(root.profiles) ~= "table" then root.profiles = {} end
    root.profiles[DEFAULT_PROFILE] = nil -- Default lives at root
    local key = characterKey()
    local wanted = key and type(root.profileKeys[key]) == "string" and root.profileKeys[key] or DEFAULT_PROFILE
    if wanted ~= DEFAULT_PROFILE and type(root.profiles[wanted]) ~= "table" then wanted = DEFAULT_PROFILE end
    activeProfileName = wanted
    if wanted == DEFAULT_PROFILE then
      activeProfile = root
    else
      activeProfile = ensureProfileShape(root.profiles[wanted])
      root.profiles[wanted] = activeProfile
    end
    -- Nothing saved yet: a new installation. Kept in the saved settings until the preset picker was answered, so a
    -- /reload before that does not turn it into an existing one.
    if root.presetPickerVersion == nil and next(root.modules) == nil and next(root.profiles) == nil then
      local fresh = true
      for _, globalName in pairs(PORTED_LEGACY) do
        local tbl = rawget(_G, globalName)
        if type(tbl) == "table" and next(tbl) ~= nil then fresh = false end
      end
      if fresh then root.presetPickerPending = true end
    end
    profileDirty = false
    boundRoot = root
  end
  return root
end
BIT.GlobalDB = globalDB

local function db()
  globalDB()
  if type(activeProfile.modules) ~= "table" then activeProfile.modules = {} end
  return activeProfile
end
BIT.DB = db

-- The settings table of a ported module (SpellDamageInfo, DoTInfo, ResourceDing) inside the active profile.
function BIT.PortedDB(name)
  globalDB()
  if activeProfileName == DEFAULT_PROFILE then
    return ensureLegacyPorted(name)
  end
  if type(activeProfile.ported) ~= "table" then activeProfile.ported = {} end
  if type(activeProfile.ported[name]) ~= "table" then activeProfile.ported[name] = {} end
  return activeProfile.ported[name]
end

-- Copy settings from `src` profile view into a fresh profile table, omitting per-character learned/log data,
-- and optionally preserving learned data already stored in `keepFrom`.
local function cloneProfileSettings(src, keepFrom)
  local dst = ensureProfileShape({})
  if type(src) == "table" then
    if type(src.modules) == "table" then
      for modName, modTbl in pairs(src.modules) do
        if type(modTbl) == "table" then
          local skip = TRANSIENT_MODULE_KEYS[modName] or { log = true }
          dst.modules[modName] = deepCopy(modTbl, skip)
        end
      end
    end
    if type(src.appearance) == "table" then dst.appearance = deepCopy(src.appearance) end
    if type(src.frames) == "table" then dst.frames = deepCopy(src.frames) end
    if type(src.artStyle) == "string" then dst.artStyle = src.artStyle end
    if type(src.globalPreset) == "string" then dst.globalPreset = src.globalPreset end
    if type(src.ported) == "table" then
      for modName, modTbl in pairs(src.ported) do
        if type(modTbl) == "table" then
          local skip = TRANSIENT_PORTED_KEYS[modName] or { log = true }
          dst.ported[modName] = deepCopy(modTbl, skip)
        end
      end
    end
  end
  if type(keepFrom) == "table" then
    if type(keepFrom.modules) == "table" then
      for modName, keys in pairs(PRESERVED_MODULE_KEYS) do
        local oldMod = keepFrom.modules[modName]
        if type(oldMod) == "table" then
          for k in pairs(keys) do
            if oldMod[k] ~= nil then
              dst.modules[modName] = dst.modules[modName] or {}
              dst.modules[modName][k] = deepCopy(oldMod[k])
            end
          end
        end
      end
    end
    if type(keepFrom.ported) == "table" then
      for modName, keys in pairs(PRESERVED_PORTED_KEYS) do
        local oldMod = keepFrom.ported[modName]
        if type(oldMod) == "table" then
          for k in pairs(keys) do
            if oldMod[k] ~= nil then
              dst.ported[modName] = dst.ported[modName] or {}
              dst.ported[modName][k] = deepCopy(oldMod[k])
            end
          end
        end
      end
    end
  end
  return dst
end

local Profiles = { DEFAULT = DEFAULT_PROFILE }
BIT.Profiles = Profiles

function Profiles.CharacterKey()
  return characterKey()
end

function Profiles.Active()
  globalDB()
  return activeProfileName or DEFAULT_PROFILE
end

function Profiles.Selected()
  local root = globalDB()
  local key = characterKey()
  local wanted = key and type(root.profileKeys[key]) == "string" and root.profileKeys[key] or DEFAULT_PROFILE
  if wanted ~= DEFAULT_PROFILE and type(root.profiles[wanted]) ~= "table" then return DEFAULT_PROFILE end
  return wanted
end

function Profiles.PendingReload()
  globalDB()
  return (Profiles.Selected() ~= Profiles.Active()) or (profileDirty == true)
end

function Profiles.SanitizeName(name)
  local s = trim(name)
  if s == "" then return nil end
  if #s > MAX_PROFILE_NAME then s = s:sub(1, MAX_PROFILE_NAME) end
  if s:lower() == DEFAULT_PROFILE:lower() then return DEFAULT_PROFILE end
  return s
end

function Profiles.Exists(name)
  local root = globalDB()
  if type(name) ~= "string" then return false end
  if name == DEFAULT_PROFILE then return true end
  return type(root.profiles[name]) == "table"
end

function Profiles.List()
  local root = globalDB()
  local names = {}
  for name, tbl in pairs(root.profiles) do
    if type(name) == "string" and type(tbl) == "table" and name ~= DEFAULT_PROFILE then
      names[#names + 1] = name
    end
  end
  table.sort(names, function(a, b) return a:lower() < b:lower() end)
  table.insert(names, 1, DEFAULT_PROFILE)
  return names
end

-- Create a profile (blank if sourceName is nil, else a clean copy of sourceName).
function Profiles.Create(name, sourceName)
  local clean = Profiles.SanitizeName(name)
  if not clean then return false, "empty" end
  local root = globalDB()
  if Profiles.Exists(clean) then return false, "exists" end
  if sourceName ~= nil then
    local src = readProfileView(root, sourceName)
    if type(src) ~= "table" then return false, "missing_source" end
    root.profiles[clean] = cloneProfileSettings(src, nil)
  else
    root.profiles[clean] = ensureProfileShape({})
  end
  return true, clean
end

-- Assign profile `name` to this character (takes effect on /reload; never swaps tables under running modules).
-- opts.create: create if missing; opts.copyFromCurrent: seed a newly created profile from the active profile.
function Profiles.Use(name, opts)
  local clean = Profiles.SanitizeName(name)
  if not clean then return false, "empty" end
  local key = characterKey()
  if not key then return false, "no_character" end
  local root = globalDB()
  local created = false
  if not Profiles.Exists(clean) then
    if not (opts and opts.create) then return false, "missing" end
    local src = (opts and opts.copyFromCurrent) and readProfileView(root, activeProfileName) or nil
    root.profiles[clean] = src and cloneProfileSettings(src, nil) or ensureProfileShape({})
    created = true
  end
  if clean == DEFAULT_PROFILE then
    root.profileKeys[key] = nil
  else
    root.profileKeys[key] = clean
  end
  return true, created
end

-- Overwrite the character's selected profile with settings copied from `sourceName` (learned data preserved).
function Profiles.CopyFrom(sourceName)
  local root = globalDB()
  local cleanSource = Profiles.SanitizeName(sourceName)
  local targetName = Profiles.Selected()
  if not cleanSource or cleanSource == targetName then return false, "same" end
  local src = readProfileView(root, cleanSource)
  if type(src) ~= "table" then return false, "missing" end
  local oldTarget = readProfileView(root, targetName)
  writeProfileData(root, targetName, cloneProfileSettings(src, oldTarget))
  if targetName == activeProfileName then profileDirty = true end
  return true, targetName
end

-- Reset `name` (defaults to this character's selected profile) back to defaults, keeping learned data.
function Profiles.Reset(name)
  local root = globalDB()
  local targetName = name ~= nil and Profiles.SanitizeName(name) or Profiles.Selected()
  if not targetName or not Profiles.Exists(targetName) then return false, "missing" end
  local oldTarget = readProfileView(root, targetName)
  writeProfileData(root, targetName, cloneProfileSettings(nil, oldTarget))
  if targetName == activeProfileName then profileDirty = true end
  return true, targetName
end

-- Delete a non-Default profile that is neither active nor selected by this character.
function Profiles.Delete(name)
  local root = globalDB()
  local clean = Profiles.SanitizeName(name)
  if not clean then return false, "missing" end
  if clean == DEFAULT_PROFILE then return false, "default" end
  if clean == Profiles.Active() or clean == Profiles.Selected() then return false, "in_use" end
  if type(root.profiles[clean]) ~= "table" then return false, "missing" end
  root.profiles[clean] = nil
  for charKey, assigned in pairs(root.profileKeys) do
    if assigned == clean then root.profileKeys[charKey] = nil end
  end
  return true
end

-- The settings table of one module in UsefulPlatesAndTooltipsDB, created with its defaults.
function BIT.Settings(name, defaults)
  local d = db()
  if type(d.modules[name]) ~= "table" then d.modules[name] = {} end
  local s = d.modules[name]
  for k, v in pairs(defaults or {}) do
    if type(s[k]) ~= type(v) or (type(v) == "number"
      and (s[k] ~= s[k] or s[k] == math.huge or s[k] == -math.huge)) then s[k] = v end
  end
  return s
end

-- Modules that stay off until they are ticked (name -> true, set as the module's file loads).
BIT.offByDefault = {}

function BIT.IsSwitchedOn(name)
  local s = db().modules[name]
  local enabled
  if type(s) == "table" then enabled = s.enabled end
  if enabled == nil then return BIT.offByDefault[name] ~= true end
  return enabled ~= false
end

function BIT.SetSwitchedOn(name, on)
  BIT.Settings(name).enabled = on and true or false
end

---------------------------------------------------------------------------------------------
-- Switching modules on and off
---------------------------------------------------------------------------------------------

-- Called by a module at ADDON_LOADED: should it run? Remembers the answer for the settings.
function BIT.ShouldRun(name)
  if not BIT.IsSwitchedOn(name) then
    BIT.state[name] = "off"
    return false
  end
  BIT.state[name] = "on"
  return true
end

function BIT.IsRunning(name) return BIT.state[name] == "on" end

-- A module's own slash command while the module is off.
function BIT.SayOff(name)
  say(string.format(BIT.L("%s is switched off. /upt opens the settings, where it can be switched on."), name))
end

---------------------------------------------------------------------------------------------
-- Settings tabs: a module registers how to build its settings into a tab (Core/Settings.lua).
---------------------------------------------------------------------------------------------

BIT.tabs = {} -- name -> { title, build = function(parent), onShow, onHide }

function BIT.RegisterTab(name, tab)
  BIT.Module(name) -- keeps the order of the files
  tab.name = name
  BIT.tabs[name] = tab
end

-- A waker fills a switched-off module's saved defaults so its settings page can be built
-- the moment Enable is ticked. It must not register events, collect buttons, or start
-- gameplay: that still waits for the next /reload. Opening a tab does not call it.
BIT.wakers = {}
BIT.woke = {}

function BIT.RegisterWaker(name, fn)
  BIT.wakers[name] = fn
end

function BIT.Wake(name)
  if BIT.woke[name] or BIT.IsRunning(name) then return true end
  local fn = BIT.wakers[name]
  if type(fn) ~= "function" then return false end
  local ok, err = pcall(fn)
  if not ok then
    say(name .. " settings could not be prepared: " .. tostring(err))
    return false
  end
  BIT.woke[name] = true
  return true
end

---------------------------------------------------------------------------------------------
-- The core's own start: the saved settings.
---------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == BIT.name then
    local root = globalDB()
    if BIT.Perf then BIT.Perf.Attach(root) end
    self:UnregisterEvent("ADDON_LOADED")
  end
end)
