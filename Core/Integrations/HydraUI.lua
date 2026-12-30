-- HydraUI: gives the marks that sit on a health bar (DoT kill marks, shields, heals, combo dots) HydraUI's own unit
-- frames and nameplates. Hooks into Core/PlateLayout.lua.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- HydraUI's frames (from its source, version 3.02): a unit frame is the global "HydraUI Player" / "HydraUI Target" /
-- "HydraUI Focus" (names with a space; the target's frame also serves any other unit) with the bar at .Health, and
-- Blizzard's own frame is hidden. A nameplate keeps Blizzard's UnitFrame alive and visible, strips only its artwork,
-- and hangs HydraUI's own button, plate._unitFrame, on Blizzard's health bar: that button's bar (.Health) is the one
-- on screen, with its own width and height, so the marks go there and not on Blizzard's bar underneath.
local _, BIT = ...
local Plate = BIT.Plate
if not Plate then return end
local read = Plate.Read

local hydraLoaded, hydraCheckedAt = nil, -100
local function loaded()
  if hydraLoaded == true then return true end
  local now = GetTime and GetTime() or 0
  if hydraLoaded == false and now - hydraCheckedAt < 5 then return false end
  hydraCheckedAt = now
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  hydraLoaded = read(isLoaded, "HydraUI") == true
  return hydraLoaded
end

local PART = { player = "Player", focus = "Focus", target = "Target" }

Plate.RegisterUnitFrameSource("HydraUI", function(_, part)
  if PART[string.lower(part)] ~= part then return end
  local hydra = _G["HydraUI " .. part]
  if type(hydra) ~= "table" or not loaded() then return end
  if read(hydra.IsForbidden, hydra) == true or read(hydra.IsVisible, hydra) ~= true then return end
  local bar = read(function() return hydra.Health end)
  if type(bar) ~= "table" or read(bar.IsForbidden, bar) == true then return end
  return hydra, bar, nil
end)

Plate.RegisterPlateBarSource("HydraUI", function(plate)
  local hydra = type(plate) == "table" and read(function() return plate._unitFrame end)
  if type(hydra) ~= "table" or not loaded() then return end
  local bar = read(function() return hydra.Health end)
  if Plate.VisibleHealthBar(bar) then return bar, "HydraUI._unitFrame.Health" end
end)

local function addHydraGroupButton(out, btn, kind)
  if type(btn) ~= "table" or read(btn.IsForbidden, btn) == true or read(btn.IsVisible, btn) ~= true then return end
  local unit = read(function() return btn.unit end) or read(btn.GetAttribute, btn, "unit")
  if type(unit) ~= "string" then return end
  local bar = read(function() return btn.Health end)
  if type(bar) == "table" and read(bar.IsForbidden, bar) ~= true then
    out[#out + 1] = { unit = unit, bar = bar, host = btn, kind = kind }
  end
end

Plate.RegisterGroupFramesSource("HydraUI", function(out)
  if not loaded() then return end
  for i = 1, 5 do
    addHydraGroupButton(out, _G["HydraUI PartyUnitButton" .. i], "party")
    addHydraGroupButton(out, _G["HydraUI PartyGroup1UnitButton" .. i], "party")
  end
  if type(_G["HydraUI RaidUnitButton1"]) == "table" then
    for i = 1, 40 do addHydraGroupButton(out, _G["HydraUI RaidUnitButton" .. i], "raid") end
  end
  for g = 1, 8 do
    local gp = "HydraUI RaidGroup" .. g
    if type(_G[gp]) == "table" or type(_G[gp .. "UnitButton1"]) == "table" then
      for i = 1, 5 do addHydraGroupButton(out, _G[gp .. "UnitButton" .. i], "raid") end
    end
  end
end)
