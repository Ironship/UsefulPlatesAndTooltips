-- UsefulPlatesAndTooltips module Aggro: a thin frame around an enemy nameplate's health bar that says how the fight
-- for its attention stands. Off until it is switched on.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Two ways to read it, by role:
--   damage dealers and healers: nothing while safe, yellow when about to pull the mob, red while it is on them;
--   tanks: nothing while they hold it, yellow when someone catches up, red when they lost it.
-- The game gives both as a state from 0 to 3: UnitThreatSituation, and for a tank UnitThreatLeadSituation (how far
-- ahead of the second on the list; 3 while not first).
--
-- The client documents the state of the player against a nameplate as "generally not secret", so it can be a secret
-- value at times, and no addon may compare or colour by one. A StatusBar takes it, though: one that runs from
-- limit - 1 to limit is full from the limit up and empty below. Every edge of the frame (and the icon) is such a bar,
-- so the same drawing serves both cases. Only the sound needs a readable state.

local _, BIT = ...
local M = BIT.Module("Aggro")
local Plate = BIT.Plate
local isSecret = BIT.IsSecret

BIT.offByDefault.Aggro = true

local DEFAULTS = {
  role = "auto",          -- "auto" | "tank" | "damage"
  warnColor = "#ffd100",
  dangerColor = "#ff2020",
  thickness = 2,
  gap = 1,
  showWarn = true,        -- the yellow step
  otherTanks = true,      -- a tank: a mob on another tank of the group is fine
  soloPet = false,        -- without a group, while a pet is out
  showIcon = false,
  iconSize = 18,
  iconPosition = "left",
  sound = false,
}
local BOUNDS = { thickness = { 1, 5 }, gap = { 0, 6 }, iconSize = { 10, 40 } }
local ICON = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"
local WARN_AT = 1                            -- both roles: the first step
local DANGER_AT = { damage = 2, tank = 3 }   -- 2: it attacks the player though someone has more threat
local SOON, CALM = 0.1, 0.3                  -- seconds between two looks: after a threat event, and otherwise
local SOUND_GAP = 2
local TANK_FORMS = { [5] = true, [8] = true, [18] = true } -- bear, dire bear, defensive stance

local settings

-- The answer and whether it is a secret one. A call the client lacks or refuses answers nil.
local function ask(fn, ...)
  if type(fn) ~= "function" then return nil, false end
  local ok, value = pcall(fn, ...)
  if not ok then return nil, false end
  if isSecret(value) then return value, true end
  return value, false
end

local function isTrue(fn, ...)
  local value, hidden = ask(fn, ...)
  return not hidden and value == true
end

---------------------------------------------------------------------------------------------
-- What the game says
---------------------------------------------------------------------------------------------

local function inGroup() return isTrue(IsInGroup) end

local function isTank()
  if settings.role ~= "auto" then return settings.role == "tank" end
  if PlayerUtil and isTrue(PlayerUtil.IsPlayerEffectivelyTank) then return true end
  local role, hidden = ask(UnitGroupRolesAssigned, "player")
  if not hidden and (role == "TANK" or role == "DAMAGER" or role == "HEALER") then return role == "TANK" end
  if isTrue(GetPartyAssignment, "MAINTANK", "player") then return true end
  local form, formHidden = ask(GetShapeshiftFormID)
  return not formHidden and form ~= nil and TANK_FORMS[form] == true
end

-- Is the mob after someone of the group? Where the client hides whom it is after, a mob fighting inside the group's
-- own dungeon or raid counts.
local function fightsGroup(unit)
  local target, unsure = unit .. "target", false
  for _, fn in ipairs({ UnitPlayerOrPetInParty, UnitPlayerOrPetInRaid }) do
    local yes, hidden = ask(fn, target)
    if hidden then unsure = true elseif yes then return true end
  end
  if not unsure or not isTrue(UnitAffectingCombat, unit) then return false end
  if type(IsInInstance) ~= "function" then return false end
  local ok, inside, kind = pcall(IsInInstance)
  return ok and not isSecret(inside) and not isSecret(kind) and inside == true and (kind == "party" or kind == "raid")
end

local function onOtherTank(unit)
  local target = unit .. "target"
  local role, hidden = ask(UnitGroupRolesAssigned, target)
  local tank = not hidden and role == "TANK" or isTrue(GetPartyAssignment, "MAINTANK", target)
  if not tank then return false end
  local me, unsure = ask(UnitIsUnit, target, "player")
  return not unsure and me ~= true
end

-- The state to draw for a mob, nil for none, and whether it is secret.
local function stateOf(unit, tank)
  local hostile, unsure = ask(UnitCanAttack, "player", unit)
  if not unsure and hostile ~= true then return nil, false end
  if isTrue(UnitPlayerControlled, unit) or isTrue(UnitIsDead, unit) or isTrue(UnitIsTapDenied, unit) then
    return nil, false
  end
  local mine, hidden = ask(UnitThreatSituation, "player", unit)
  if not tank then return mine, hidden end
  if not hidden then
    if mine == nil and not fightsGroup(unit) then return nil, false end
    if (mine or 0) < 2 and settings.otherTanks and onOtherTank(unit) then return nil, false end
  end
  local lead, leadHidden = ask(UnitThreatLeadSituation, "player", unit)
  if leadHidden then return lead, true end
  if type(lead) == "number" then return lead, false end
  if hidden then return nil, false end
  return mine == 3 and 0 or mine == 2 and 1 or 3, false -- a client without the lead call
end

---------------------------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------------------------

local function newStep(parent, texture)
  local bar = BIT.CreateOverlayFrame("StatusBar", nil, parent)
  bar:SetStatusBarTexture(texture)
  bar:SetMinMaxValues(0, 1)
  bar:SetValue(0)
  return bar
end

local function newTier(parent)
  local top, bottom = newStep(parent, BIT.WHITE), newStep(parent, BIT.WHITE)
  local left, right = newStep(parent, BIT.WHITE), newStep(parent, BIT.WHITE)
  top:SetPoint("TOPLEFT")
  top:SetPoint("TOPRIGHT")
  bottom:SetPoint("BOTTOMLEFT")
  bottom:SetPoint("BOTTOMRIGHT")
  left:SetPoint("TOPLEFT")
  left:SetPoint("BOTTOMLEFT")
  right:SetPoint("TOPRIGHT")
  right:SetPoint("BOTTOMRIGHT")
  return { top, bottom, left, right }
end

local function newMark(parent)
  local w = BIT.CreateOverlayFrame("Frame", nil, parent)
  w:EnableMouse(false)
  if BIT.OwnOverlays then BIT.OwnOverlays[w] = true end
  w.warn, w.danger = newTier(w), newTier(w)
  return w
end

local styleRev = 0 -- counts the changes of the settings: a mark dressed for an older one is dressed again

local function dress(w, bar)
  local t, out = settings.thickness, settings.thickness + settings.gap
  w:ClearAllPoints()
  w:SetPoint("TOPLEFT", bar, "TOPLEFT", -out, out)
  w:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", out, -out)
  if settings.showIcon and not w.icon then
    w.icon = BIT.CreateOverlayFrame("Frame", nil, w)
    for _, tier in ipairs({ w.warn, w.danger }) do
      local icon = newStep(w.icon, ICON)
      icon:SetAllPoints(w.icon)
      tier.icon = icon
    end
  end
  if w.icon then
    w.icon:SetShown(settings.showIcon)
    w.icon:SetSize(settings.iconSize, settings.iconSize)
    w.icon:ClearAllPoints()
    BIT.AnchorAroundBar(w.icon, w, settings.iconPosition, 0, 0, 2, 2, 2, 2)
  end
  local level = ask(w.GetFrameLevel, w)
  level = not isSecret(level) and type(level) == "number" and level or 1
  for i, tier in ipairs({ w.warn, w.danger }) do
    local key = i == 1 and "warnColor" or "dangerColor"
    local r, g, b = BIT.Looks.Rgba(settings[key], 100, DEFAULTS[key])
    for k = 1, 4 do
      if k <= 2 then tier[k]:SetHeight(t) else tier[k]:SetWidth(t) end
      tier[k]:SetStatusBarColor(r, g, b, 1)
      tier[k]:SetFrameLevel(level + i)
    end
    if tier.icon then
      tier.icon:SetStatusBarColor(r, g, b, 1)
      tier.icon:SetFrameLevel(level + i)
    end
  end
  w.bar, w.rev = bar, styleRev
end

local function fillTier(tier, at, state)
  for k = 1, 4 do
    tier[k]:SetMinMaxValues(at - 1, at)
    tier[k]:SetValue(state)
  end
  if tier.icon then
    tier.icon:SetMinMaxValues(at - 1, at)
    tier.icon:SetValue(state)
  end
end

-- state may be secret: it only ever goes into the bars.
local function fill(w, state, tank)
  fillTier(w.warn, WARN_AT, settings.showWarn and state or 0)
  fillTier(w.danger, tank and DANGER_AT.tank or DANGER_AT.damage, state)
end

---------------------------------------------------------------------------------------------
-- The nameplates on screen
---------------------------------------------------------------------------------------------

local marks, spare = {}, {} -- unit token -> its mark; marks without a plate
local wasDanger = {}        -- unit token -> was the last readable state a red one; nil before the first look
local driver, soundAt
local since, soon = 0, false

local function release(unit)
  local w = marks[unit]
  if not w then return end
  marks[unit] = nil
  w:Hide()
  w:ClearAllPoints()
  w:SetParent(UIParent)
  w.bar, w.host = nil, nil
  spare[#spare + 1] = w
end

local function releaseAll()
  for unit in pairs(marks) do release(unit) end
end

function M.PlaySound()
  if type(PlaySound) == "function" then pcall(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master") end
end

local function hear(unit, state, hidden, tank)
  if hidden then return end
  local danger = state ~= nil and state >= (tank and DANGER_AT.tank or DANGER_AT.damage)
  local before = wasDanger[unit]
  wasDanger[unit] = danger
  if not danger or before ~= false or not settings.sound then return end
  local now = GetTime()
  if soundAt and now - soundAt < SOUND_GAP then return end
  soundAt = now
  M.PlaySound()
end

local function draw(unit, state, tank)
  local plate, hidden = ask(C_NamePlate and C_NamePlate.GetNamePlateForUnit, unit)
  if hidden or type(plate) ~= "table" then return release(unit) end
  local bar = Plate.HealthBar(plate, unit)
  if not bar then return release(unit) end
  local host = Plate.WidgetHost(plate) or plate
  local w = marks[unit]
  if not w then
    w = table.remove(spare) or newMark(host)
    marks[unit] = w
  end
  if w.host ~= host then
    w:SetParent(host)
    w.host, w.bar = host, nil
  end
  if w.bar ~= bar or w.rev ~= styleRev then
    local strata, strataHidden = ask(bar.GetFrameStrata, bar)
    if not strataHidden and type(strata) == "string" then pcall(w.SetFrameStrata, w, strata) end
    local level, levelHidden = ask(bar.GetFrameLevel, bar)
    if not levelHidden and type(level) == "number" then w:SetFrameLevel(math.min(level + 8, 9990)) end
    dress(w, bar)
  end
  fill(w, state, tank)
  w:Show()
end

local function wanted()
  return inGroup() or (settings.soloPet and isTrue(UnitExists, "pet"))
end

local function updateAll()
  local tank = inGroup() and isTank()
  for unit in pairs(Plate.VisibleUnits) do
    local state, hidden = stateOf(unit, tank)
    hear(unit, state, hidden, tank)
    if hidden or (state ~= nil and state >= WARN_AT) then draw(unit, state, tank) else release(unit) end
  end
end

-- After a change of the settings or the group: starts or stops the clock and looks again at once.
local function refresh()
  if not driver then return end
  local on = wanted()
  driver.clock:SetShown(on)
  if on then
    updateAll()
  else
    releaseAll()
    for unit in pairs(wasDanger) do wasDanger[unit] = nil end
  end
end

function M.Changed()
  styleRev = styleRev + 1
  refresh()
end

local function start()
  driver = CreateFrame("Frame")
  driver.clock = CreateFrame("Frame")
  driver.clock:Hide()
  driver.clock:SetScript("OnUpdate", function(_, elapsed)
    since = since + elapsed
    if since < (soon and SOON or CALM) then return end
    since, soon = 0, false
    updateAll()
  end)
  for _, event in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "GROUP_ROSTER_UPDATE",
    "PLAYER_ENTERING_WORLD", "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "UNIT_PET",
    "PLAYER_ROLES_ASSIGNED", "UPDATE_SHAPESHIFT_FORM" }) do
    pcall(driver.RegisterEvent, driver, event)
  end
  driver:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_REMOVED" or event == "NAME_PLATE_UNIT_ADDED" then
      if not isSecret(unit) and type(unit) == "string" then
        release(unit)
        wasDanger[unit] = nil
      end
      soon = true
    elseif event == "UNIT_THREAT_LIST_UPDATE" or event == "UNIT_THREAT_SITUATION_UPDATE" then
      soon = true
    else
      refresh()
    end
  end)
  if BIT.Perf then
    BIT.Perf.Watch(driver, "OnEvent", "Aggro")
    BIT.Perf.Watch(driver.clock, "OnUpdate", "Aggro")
  end
  refresh()
end

-- /upt aggrocheck: what the client answers about the target, for a report.
BIT.RegisterCommand("aggrocheck", function()
  if not settings then return BIT.SayOff("Aggro") end
  local function show(fn, ...)
    if type(fn) ~= "function" then return "no such call" end
    local value, hidden = ask(fn, ...)
    return hidden and "secret" or tostring(value)
  end
  BIT.Say(("Aggro: running %s, in a group %s, as a tank %s, state %s, lead %s, target in combat %s"):format(
    tostring(driver ~= nil), tostring(inGroup()), tostring(isTank()),
    show(UnitThreatSituation, "player", "target"), show(UnitThreatLeadSituation, "player", "target"),
    show(UnitAffectingCombat, "target")))
end)

---------------------------------------------------------------------------------------------
-- Settings and start
---------------------------------------------------------------------------------------------

local function prepare()
  settings = BIT.Settings("Aggro", DEFAULTS)
  for key, b in pairs(BOUNDS) do settings[key] = BIT.Clamp(settings[key], b[1], b[2]) end
  M.settings = settings
end
BIT.RegisterWaker("Aggro", prepare)

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
  if name ~= BIT.name then return end
  self:UnregisterAllEvents()
  if not BIT.ShouldRun("Aggro") then return end
  prepare()
  start()
end)

-- For Modules/Aggro/Options.lua.
M._core = { DEFAULTS = DEFAULTS, BOUNDS = BOUNDS, newMark = newMark, dress = dress, fill = fill, marks = marks }
