-- ElvUI: gives the marks that sit on a health bar (DoT kill marks, shields, heals) ElvUI's own
-- unit frames and nameplates, which replace Blizzard's. Hooks into Core/PlateLayout.lua.
-- Copyright (c) 2026 Rogerio Camorim. GPL-3.0-or-later, see LICENSE.
--
-- ElvUI's frames (from its source): ElvUF_Player / ElvUF_Target / ElvUF_Focus, with the bar at .Health and the
-- portrait at .Portrait3D or .Portrait2D; a nameplate is plate.unitFrame (it has UpdateAllElements, Plater's has
-- none) with the bar at .Health.
local _, BIT = ...
local Plate = BIT.Plate
if not Plate then return end
local read = Plate.Read

-- A unit frame only counts while it is on screen: without a target it is hidden, and Blizzard's frame answers.
Plate.RegisterUnitFrameSource("ElvUI", function(_, part)
  local elv = type(ElvUI) == "table" and _G["ElvUF_" .. part]
  if type(elv) ~= "table" or read(elv.IsForbidden, elv) == true or read(elv.IsVisible, elv) ~= true then return end
  local bar = read(function() return elv.Health end)
  if type(bar) ~= "table" or read(bar.IsForbidden, bar) == true then return end
  local portrait = read(function() return elv.Portrait3D end)
  if type(portrait) ~= "table" or read(portrait.IsVisible, portrait) ~= true then
    portrait = read(function() return elv.Portrait2D end)
  end
  if type(portrait) ~= "table" or read(portrait.IsVisible, portrait) ~= true then portrait = nil end
  return elv, bar, portrait
end)

local POWER_PART = { player = "Player", target = "Target", focus = "Focus", targettarget = "TargetTarget" }

Plate.RegisterPowerBarSource("ElvUI", function(unit)
  local part = POWER_PART[unit]
  local elv = part and type(ElvUI) == "table" and _G["ElvUF_" .. part]
  if type(elv) ~= "table" or read(elv.IsForbidden, elv) == true or read(elv.IsVisible, elv) ~= true then return end
  return read(function() return elv.Power end)
end)

Plate.RegisterPlateBarSource("ElvUI", function(plate)
  if type(ElvUI) ~= "table" then return end
  local elv = read(function() return plate.unitFrame end)
  if type(elv) ~= "table" or type(elv.UpdateAllElements) ~= "function" then return end
  local bar = read(function() return elv.Health end)
  if Plate.VisibleHealthBar(bar) then return bar, "ElvUI.unitFrame.Health" end
end)

local function addElvGroupButton(out, btn, kind)
  if type(btn) ~= "table" or read(btn.IsForbidden, btn) == true or read(btn.IsVisible, btn) ~= true then return end
  local unit = read(function() return btn.unit end) or read(btn.GetAttribute, btn, "unit")
  if type(unit) ~= "string" then return end
  local bar = read(function() return btn.Health end)
  if type(bar) == "table" and read(bar.IsForbidden, bar) ~= true then
    out[#out + 1] = { unit = unit, bar = bar, host = btn, kind = kind }
  end
end

local function scanElvGroupPrefix(out, prefix, kind)
  for g = 1, 8 do
    local gp = prefix .. "Group" .. g
    if type(_G[gp]) == "table" or type(_G[gp .. "UnitButton1"]) == "table" then
      for i = 1, 5 do
        addElvGroupButton(out, _G[gp .. "UnitButton" .. i], kind)
      end
    end
  end
end

Plate.RegisterGroupFramesSource("ElvUI", function(out)
  if type(ElvUI) ~= "table" then return end
  scanElvGroupPrefix(out, "ElvUF_Party", "party")
  scanElvGroupPrefix(out, "ElvUF_Raid", "raid")
  scanElvGroupPrefix(out, "ElvUF_Raid1", "raid")
  scanElvGroupPrefix(out, "ElvUF_Raid2", "raid")
  scanElvGroupPrefix(out, "ElvUF_Raid3", "raid")
end)
