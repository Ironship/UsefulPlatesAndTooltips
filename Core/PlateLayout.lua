-- UsefulPlatesAndTooltips: one owner for the marks that share a nameplate.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- The live seat, for the hunter rail and for ResourceDing's dots and diamonds, is
-- SetPoint("TOP", healthBar, "BOTTOM", 0, -offset). Positive offset moves the widget down.
-- In that frame (positive y up, origin on the health bar's bottom edge) the widget's top is
-- at y = -offset and its body occupies [top - height, top]. The previews use the same seat.
-- Range's check sits above the bar (BOTTOM to TOP) and is not part of this span.

local _, BIT = ...

local Plate = {}
BIT.Plate = Plate

-- Body heights of the live widgets. The hunter rail is the row of dots plus its icons;
-- the resource rows are one dot tall (ResourceDing's default dot size).
Plate.HUNTER_RAIL_HEIGHT = 16
Plate.HUNTER_LABEL_HEIGHT = 15
Plate.DOT_ROW_HEIGHT = 14
Plate.SHARD_ROW_HEIGHT = 14
Plate.SHIELD_EDGE = 4

local isSecret = BIT.IsSecret or function() return false end

local function field(tbl, key)
  return tbl[key]
end

local function readField(tbl, key)
  if isSecret(tbl) or (type(tbl) ~= "table" and type(tbl) ~= "userdata") then return nil end
  local ok, value = pcall(field, tbl, key)
  if ok and not isSecret(value) then return value end
end

local read = BIT.SafeCall or function(fn, ...)
  if type(fn) ~= "function" then return end
  local ok, value = pcall(fn, ...)
  if ok and not isSecret(value) then return value end
end

local safeMethod = BIT.SafeMethod or function(obj, method, ...)
  local fn = readField(obj, method)
  if type(fn) == "function" then return read(fn, obj, ...) end
end

-- The frame family of each unit, for EUI's global ("EllesmereUIUnitFrames_Focus") and Blizzard's
-- ("FocusFrameHealthBar"); any other unit is the target's. Blizzard's focus frame is built from the target
-- frame's template, so its bar and portrait sit at the target frame's paths.
local FRAME_PART = { player = "Player", focus = "Focus", targettarget = "TargetTarget" }

-- Hooks for other addons' frames (Core/Integrations/*.lua and public Frames API): each source returns
-- what it finds, or nothing. Every registration accepts either (fn) or (owner, fn) so external addons
-- can replace or unregister their own sources.
--   Plate.RegisterUnitFrameSource([owner,] function(unit, part) return host, bar, portrait end)
--   Plate.RegisterPlateBarSource([owner,] function(plate) return bar, path end)
--   Plate.RegisterGroupFramesSource([owner,] function(out) ... end) -- appends { unit, bar, host, kind }
--   Plate.RegisterPowerBarSource([owner,] function(unit) return bar end)
--   Plate.RegisterActionButtonSource([owner,] function(add) add(button, slotFn) end)
Plate.unitFrameSources, Plate.plateBarSources = {}, {}
Plate.groupFrameSources, Plate.powerBarSources, Plate.actionButtonSources = {}, {}, {}

local ALL_SOURCE_LISTS = {
  Plate.unitFrameSources,
  Plate.plateBarSources,
  Plate.groupFrameSources,
  Plate.powerBarSources,
  Plate.actionButtonSources,
}

local function registerSource(list, ownerOrFn, fn)
  local owner, callback
  if type(ownerOrFn) == "function" and fn == nil then
    owner, callback = ownerOrFn, ownerOrFn
  else
    assert(not isSecret(ownerOrFn) and ownerOrFn ~= nil, "Plate source registration requires an owner")
    assert(type(fn) == "function", "Plate source registration requires a function")
    owner, callback = ownerOrFn, fn
  end
  for _, entry in ipairs(list) do
    if entry.owner == owner then
      entry.fn = callback
      return
    end
  end
  list[#list + 1] = { owner = owner, fn = callback }
end

local function unregisterSource(list, owner)
  if isSecret(owner) or owner == nil then return end
  for i = #list, 1, -1 do
    if list[i].owner == owner then
      list[i].dead = true
      table.remove(list, i)
    end
  end
end

local clearPlateCaches
local actionButtonWatchers = {}

function Plate.OnActionButtonSourcesChanged(fn)
  if type(fn) == "function" then actionButtonWatchers[#actionButtonWatchers + 1] = fn end
end

local function notifyActionButtonWatchers()
  for _, fn in ipairs(actionButtonWatchers) do pcall(fn) end
end

function Plate.RegisterUnitFrameSource(ownerOrFn, fn)
  registerSource(Plate.unitFrameSources, ownerOrFn, fn)
  if clearPlateCaches then clearPlateCaches() end
end
function Plate.RegisterPlateBarSource(ownerOrFn, fn)
  registerSource(Plate.plateBarSources, ownerOrFn, fn)
  if clearPlateCaches then clearPlateCaches() end
end
function Plate.RegisterGroupFramesSource(ownerOrFn, fn) registerSource(Plate.groupFrameSources, ownerOrFn, fn) end
function Plate.RegisterPowerBarSource(ownerOrFn, fn) registerSource(Plate.powerBarSources, ownerOrFn, fn) end
function Plate.RegisterActionButtonSource(ownerOrFn, fn)
  registerSource(Plate.actionButtonSources, ownerOrFn, fn)
  notifyActionButtonWatchers()
end

function Plate.UnregisterSources(owner)
  if isSecret(owner) or owner == nil then return end
  local hadButtons = false
  for _, entry in ipairs(Plate.actionButtonSources) do
    if entry.owner == owner then hadButtons = true; break end
  end
  for _, list in ipairs(ALL_SOURCE_LISTS) do unregisterSource(list, owner) end
  if clearPlateCaches then clearPlateCaches() end
  if hadButtons then notifyActionButtonWatchers() end
end

-- EUI keeps Blizzard's frames alive but hidden, so follow the profile's active source.
local function unitFrameBase(unit)
  local part = FRAME_PART[unit] or "Target"
  -- A frame the player named (Core/Frames.lua: /upt frame, DoTInfo > Behavior) comes before everything else.
  local Frames = BIT.Frames
  if Frames then
    local key = FRAME_PART[unit] and string.lower(FRAME_PART[unit]) or "target"
    local path = Frames.Get(key)
    if path ~= "" then
      local bar = Frames.Resolve(path)
      -- a path saved from a pick that landed on an overlay bar of the same frame (TempMaxHealthLoss, absorb) means its health bar
      if bar and Frames.HealthBarOf then bar = Frames.HealthBarOf(bar) end
      if bar then
        -- A replacement frame that is hidden (no target, switched off) hides the marks with it.
        if not Frames.Shown(bar) then return end
        return Frames.Root(bar, unit), bar, nil
      end
    end
  end
  -- Enhance QoL's unit frames hard-hide Blizzard's (reparented under a hidden frame, flagged _eqolUFHidden) and draw
  -- their own: EQOLUF<Part>Frame with the bar EQOLUF<Part>Health. Marks go on that bar; while its frame is not
  -- shown (no target) there is nothing to mark, and Blizzard's hidden bar must not get them.
  local blizzard = unit ~= "targettarget"
    and ((unit == "player" and PlayerFrame) or (unit == "focus" and FocusFrame) or (unit ~= "player" and unit ~= "focus" and TargetFrame))
    or nil
  if type(blizzard) == "table" and readField(blizzard, "_eqolUFHidden") == true then
    local frame, bar = _G["EQOLUF" .. part .. "Frame"], _G["EQOLUF" .. part .. "Health"]
    if type(frame) ~= "table" or type(bar) ~= "table" or read(frame.IsForbidden, frame) == true
        or read(bar.IsForbidden, bar) == true or read(frame.IsVisible, frame) ~= true then return end
    return frame, bar, nil
  end
  -- X-Perl (and its forks, which keep the frame names) hides Blizzard's frames and draws XPerl_<Part>, with the bar
  -- at .statsFrame.healthBar and the portrait in .portraitFrame. It can be loaded with one frame type switched
  -- off, so its frame only counts while it is on screen or Blizzard's carries X-Perl's own "disabled" flag.
  local perl = unit ~= "targettarget" and _G["XPerl_" .. part] or nil
  if type(perl) == "table" and read(perl.IsForbidden, perl) ~= true and (read(perl.IsVisible, perl) == true
      or (type(blizzard) == "table" and readField(blizzard, "XPerlDisabled") == true)) then
    local stats = readField(perl, "statsFrame")
    local bar = type(stats) == "table" and readField(stats, "healthBar")
    if type(bar) ~= "table" then bar = _G["XPerl_" .. part .. "statsFramehealthBar"] end
    if type(bar) == "table" and read(bar.IsForbidden, bar) ~= true then
      local portrait = readField(perl, "portraitFrame")
      if type(portrait) ~= "table" then portrait = _G["XPerl_" .. part .. "portraitFrame"] end
      if type(portrait) ~= "table" or read(portrait.IsVisible, portrait) ~= true then portrait = nil end
      return perl, bar, portrait
    end
  end
  -- Frame addons registered in Core/Integrations (ElvUI, HydraUI, DaylightUI, ...) or via the public Frames API.
  for _, entry in ipairs(Plate.unitFrameSources) do
    local ok, host, bar, portrait = pcall(entry.fn, unit, part)
    if ok then
      if isSecret(host) or type(host) ~= "table" or read(host.IsForbidden, host) == true then host = nil end
      if isSecret(bar) or type(bar) ~= "table" or read(bar.IsForbidden, bar) == true then bar = nil end
      if isSecret(portrait) or type(portrait) ~= "table" or read(portrait.IsForbidden, portrait) == true then portrait = nil end
      if host or bar then return host, bar, portrait end
    end
  end
  if unit == "targettarget" then
    local tot = _G.TargetFrameToT or (type(TargetFrame) == "table" and TargetFrame.totFrame)
    local bar = type(tot) == "table" and (tot.HealthBar or tot.healthbar or tot.healthBar)
    if type(bar) ~= "table" then bar = _G.TargetFrameToTHealthBar end
    if type(bar) == "table" and read(bar.IsVisible, bar) == false and read(UnitExists, "targettarget") == true then return end
    return tot, bar, nil
  end
  local modules = type(EllesmereUI) == "table" and EllesmereUI._ModuleNS
  local eui = type(modules) == "table" and modules.EllesmereUIUnitFrames
  local source = type(eui) == "table" and read(eui.GetUnitFrameSource, unit)
  if source == "hidden" then return end
  local custom = _G["EllesmereUIUnitFrames_" .. part]
  if source == "eui" or (source ~= "blizzard" and type(custom) == "table"
      and read(custom.IsVisible, custom) == true) then
    if type(custom) ~= "table" or read(custom.IsForbidden, custom) == true then return end
    local bar, portrait = custom.Health, custom.Portrait
    if type(bar) ~= "table" or read(bar.IsForbidden, bar) == true then return end
    if type(portrait) ~= "table" or read(portrait.IsVisible, portrait) ~= true then portrait = nil end
    return custom, bar, portrait
  end
  local frame
  if unit == "player" then frame = PlayerFrame elseif unit == "focus" then frame = FocusFrame else frame = TargetFrame end
  local content = type(frame) == "table" and (unit == "player" and frame.PlayerFrameContent or frame.TargetFrameContent)
  local main = type(content) == "table" and (unit == "player" and content.PlayerFrameContentMain or content.TargetFrameContentMain)
  local container = type(main) == "table" and main.HealthBarsContainer
  local bar = type(container) == "table" and container.HealthBar
  if type(bar) ~= "table" then bar = type(main) == "table" and main.HealthBar end
  if type(bar) ~= "table" then bar = type(frame) == "table" and frame.HealthBar end
  if type(bar) ~= "table" then bar = type(frame) == "table" and frame.healthbar end
  if type(bar) ~= "table" then bar = _G[part .. "FrameHealthBar"] end
  -- BetterBlizzFrames hides the original bar when its larger target/focus mirror is active.
  if unit ~= "player" and type(BBF) == "table" and type(frame) == "table" then
    local mirror = read(BBF.HealthBar, frame)
    if type(mirror) == "table" then bar = mirror end
  end
  -- The unit is there but Blizzard's bar is not on screen: a unit frame addon this file does not know has hidden
  -- it. Marks laid over a hidden bar float wherever that bar was left, so there is nothing to mark (a frame
  -- named with /upt frame is used above). Without the unit the frame is merely hidden, and stays the answer.
  if type(bar) == "table" and read(bar.IsVisible, bar) == false
      and read(UnitExists, FRAME_PART[unit] and unit or "target") == true then return end
  local portraitHost = type(frame) == "table" and frame.TargetFrameContainer
  local portrait = type(portraitHost) == "table" and portraitHost.Portrait
  if type(portrait) ~= "table" then portrait = _G[part .. "FramePortrait"] end
  if type(portrait) ~= "table" then portrait = type(frame) == "table" and frame.portrait end
  return frame, bar, portrait
end

local reverseCache = setmetatable({}, { __mode = "k" })

-- Whether a health bar's fill runs right to left, so marks measured from "no health" start at its right edge:
-- a StatusBar with reverse fill (mirrored unit frames), or X-Perl's inverse bars, which fill with the health
-- that is missing and leave the health that remains at the right end.
function Plate.FillsReversed(bar)
  if isSecret(bar) or type(bar) ~= "table" then return false end
  local now, cached = GetTime(), reverseCache[bar]
  if cached and now - cached.at < 1.0 then return cached.value end
  local reverse = read(bar.GetReverseFill, bar) == true
  local name = read(bar.GetName, bar)
  if type(name) == "string" and name:find("^XPerl_") and type(XPerlDB) == "table" then
    local inverse = read(function() return XPerlDB.bar.inverse end)
    if inverse then reverse = not reverse end
  end
  if cached then
    cached.value, cached.at = reverse, now
  else
    reverseCache[bar] = { value = reverse, at = now }
  end
  return reverse
end

-- Blizzard's Camelot unit frames make the HealthBar frame taller than the bar the player sees: it starts 3 above its
-- container (HealthBarsContainer, 126 x 15) and ends 2 below it, and the container's HealthBarMask cuts the fill to the
-- container's shape. Marks laid over the whole frame stick out above and below the visible bar (an outline, a glow), so
-- they take the container's top and bottom. Returns how far the visible bar lies inside the frame at the top and at the
-- bottom, in the frame's own units: 0, 0 for any other frame (no mask-holding container of the same width, a container
-- that is not smaller) and whenever the numbers cannot be read.
local insetCache = setmetatable({}, { __mode = "k" })
local INSET_TTL = 1 -- the frame's layout does not change from one draw to the next: asked once a second per bar

function Plate.BarInset(bar)
  if isSecret(bar) or type(bar) ~= "table" then return 0, 0 end
  local now, cached = GetTime(), insetCache[bar]
  if cached and now - cached.at < INSET_TTL then return cached.top, cached.bottom end
  local top, bottom = Plate.ReadBarInset(bar)
  if cached then
    cached.top, cached.bottom, cached.at = top, bottom, now
  else
    insetCache[bar] = { top = top, bottom = bottom, at = now }
  end
  return top, bottom
end

-- Vertical top/bottom insets (in `bar`'s coordinate space) for a marker covering `heightPct`% (25..100)
-- of the bar's visible height, anchored at `anchor` ("bottom", "top", or "center").
-- Falls back to the full visible bar when heightPct >= 100 or bar:GetHeight() is unreadable/secret.
function Plate.MarkerInsets(bar, heightPct, anchor)
  local top, bottom = Plate.BarInset(bar)
  local pct = type(heightPct) == "number" and heightPct or 100
  if pct >= 100 or type(bar) ~= "table" then return top, bottom end
  if pct < 25 then pct = 25 end
  local barH = read(bar.GetHeight, bar)
  if type(barH) ~= "number" or barH <= 0 or barH >= math.huge then return top, bottom end
  local visibleH = barH - top - bottom
  if visibleH <= 0 then return top, bottom end
  local trim = visibleH * (1 - pct / 100)
  if anchor == "top" then
    return top, bottom + trim
  elseif anchor == "center" then
    local half = trim * 0.5
    return top + half, bottom + half
  end
  return top + trim, bottom
end

local function readBarInsetBody(bar)
  -- The settings previews' mock bars (Core/Preview.lua) say so themselves: their parent is the whole mock frame, not a
  -- container with a mask of the bar's width, so the measurement below finds nothing.
  local declared = bar.uptBarInset
  if type(declared) == "table" then return declared[1], declared[2] end
  local container = bar:GetParent()
  if type(container) ~= "table" or container.HealthBarMask == nil then
    if BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.UnmaskedInset) == "function" then
      return BIT.UI.BarMask.UnmaskedInset(bar)
    end
    return 0, 0
  end
  local barTop, barBottom, barLeft, barRight = bar:GetTop(), bar:GetBottom(), bar:GetLeft(), bar:GetRight()
  local boxTop, boxBottom, boxLeft, boxRight = container:GetTop(), container:GetBottom(), container:GetLeft(), container:GetRight()
  local sec = type(issecretvalue) == "function" and issecretvalue or nil
  if type(barTop) ~= "number" or type(barBottom) ~= "number" or type(barLeft) ~= "number" or type(barRight) ~= "number"
    or type(boxTop) ~= "number" or type(boxBottom) ~= "number" or type(boxLeft) ~= "number" or type(boxRight) ~= "number" then
    return 0, 0
  end
  if sec and (sec(barTop) or sec(barBottom) or sec(barLeft) or sec(barRight)
    or sec(boxTop) or sec(boxBottom) or sec(boxLeft) or sec(boxRight)) then
    return 0, 0
  end
  local insetTop, insetBottom = barTop - boxTop, boxBottom - barBottom
  if math.abs(barLeft - boxLeft) > 1 or math.abs(barRight - boxRight) > 1 then return 0, 0 end
  if insetTop < 0 or insetBottom < 0 or insetTop + insetBottom <= 0 or insetTop + insetBottom >= (barTop - barBottom) then
    return 0, 0
  end
  return insetTop, insetBottom
end

function Plate.ReadBarInset(bar)
  local ok, top, bottom = pcall(readBarInsetBody, bar)
  if ok and type(top) == "number" and type(bottom) == "number" then return top, bottom end
  return 0, 0
end

local unitFrameCache = {}
local UNIT_FRAME_TTL = 0.25

-- The frame, health bar and portrait of a unit's frame. The kill icon spot the player named (Core/Frames.lua) replaces
-- the portrait of the target frame, whichever frame the bar comes from.
-- Cached briefly (0.25s) per unit token because DoTInfo, HealPrediction, ShieldsInfo and Range all query it at 5-10 Hz;
-- invalidated immediately on target/focus/world/source changes or when a custom /upt frame path changes.
function Plate.UnitFrame(unit)
  local now = GetTime()
  local key = unit or "target"
  local Frames = BIT.Frames
  local customUnit = Frames and (FRAME_PART[unit] and string.lower(FRAME_PART[unit]) or "target") or nil
  local customPath = (Frames and customUnit) and Frames.Get(customUnit) or ""
  local iconPath = (Frames and unit ~= "player" and unit ~= "focus" and unit ~= "targettarget") and Frames.Get("icon") or ""
  local cached = unitFrameCache[key]
  if cached and now - cached.at < UNIT_FRAME_TTL
      and cached.customPath == customPath and cached.iconPath == iconPath then
    return cached.host, cached.bar, cached.portrait
  end
  local host, bar, portrait = unitFrameBase(unit)
  if Frames and (host or bar) and unit ~= "player" and unit ~= "focus" and unit ~= "targettarget" then
    local icon = Frames.Resolve(iconPath)
    if icon then portrait = icon end
  end
  if cached then
    cached.host, cached.bar, cached.portrait, cached.at = host, bar, portrait, now
    cached.customPath, cached.iconPath = customPath, iconPath
  else
    unitFrameCache[key] = {
      host = host, bar = bar, portrait = portrait, at = now,
      customPath = customPath, iconPath = iconPath,
    }
  end
  return host, bar, portrait
end

local function usablePowerBar(bar)
  return type(bar) == "table" and read(bar.IsForbidden, bar) ~= true and read(bar.IsVisible, bar) == true
    and read(bar.GetObjectType, bar) == "StatusBar"
end

-- The power/mana StatusBar for a unit ("player" by default), from registered integrations,
-- EllesmereUI, then Blizzard's PlayerFrame mana bar.
function Plate.PowerBar(unit)
  unit = unit or "player"
  for _, entry in ipairs(Plate.powerBarSources) do
    local ok, bar = pcall(entry.fn, unit)
    if ok and usablePowerBar(bar) then return bar end
  end
  if unit == "player" then
    local eui = _G.EllesmereUIUnitFrames_Player
    if type(eui) == "table" and usablePowerBar(eui.Power) then return eui.Power end
    local frame = _G.PlayerFrame
    local content = type(frame) == "table" and frame.PlayerFrameContent
    local main = type(content) == "table" and content.PlayerFrameContentMain
    local area = type(main) == "table" and main.ManaBarArea
    local bar = type(area) == "table" and area.ManaBar
    if usablePowerBar(bar) then return bar end
    if usablePowerBar(_G.PlayerFrameManaBar) then return _G.PlayerFrameManaBar end
  end
  return nil
end

local function validGroupUnit(unit)
  if isSecret(unit) or type(unit) ~= "string" then return false end
  return unit == "player" or unit:match("^party%d+$") ~= nil
    or unit:match("^raid%d+$") ~= nil or unit:match("^arena%d+$") ~= nil
end

local function appendGroupEntry(out, entry)
  if type(entry) ~= "table" then return end
  local unit, bar = entry.unit, entry.bar
  if not validGroupUnit(unit) or type(bar) ~= "table" or read(bar.IsForbidden, bar) == true then return end
  local host = type(entry.host) == "table" and read(entry.host.IsForbidden, entry.host) ~= true and entry.host or bar
  local kind = (entry.kind == "party" or entry.kind == "raid") and entry.kind or nil
  out[#out + 1] = { unit = unit, bar = bar, host = host, kind = kind }
end

local function collectEllesmereGroupFrames(out)
  local modules = type(EllesmereUI) == "table" and EllesmereUI._ModuleNS
  local eui = type(modules) == "table" and modules.EllesmereUIRaidFrames
  if type(eui) ~= "table" then return end
  local internals = type(eui._internals) == "table" and eui._internals
  local function addMembers(members)
    if type(members) ~= "table" then return end
    for unit, frame in pairs(members) do
      if not isSecret(unit) and type(unit) == "string" and (unit == "player"
          or unit:match("^party%d+$") or unit:match("^raid%d+$")) then
        local data = read(eui.GetFFD, frame)
        local current = type(frame) == "table" and read(frame.GetAttribute, frame, "unit")
        if current == unit and type(data) == "table" and type(data.health) == "table"
            and read(frame.IsVisible, frame) == true then
          appendGroupEntry(out, { unit = unit, bar = data.health, host = frame })
        end
      end
    end
  end
  addMembers(internals and internals.unitToButton)
  addMembers(eui._partyUnitToButton)
end

local function collectXPerlGroupFrames(out)
  if type(_G.XPerl_party1) ~= "table" and type(_G.XPerl_party2) ~= "table" then return end
  for i = 1, 4 do
    local frame = _G["XPerl_party" .. i]
    if type(frame) == "table" and read(frame.IsForbidden, frame) ~= true and read(frame.IsVisible, frame) == true then
      local stats = readField(frame, "statsFrame")
      local bar = type(stats) == "table" and readField(stats, "healthBar")
      if type(bar) ~= "table" then bar = _G["XPerl_party" .. i .. "statsFramehealthBar"] end
      if type(bar) == "table" then
        appendGroupEntry(out, { unit = "party" .. i, bar = bar, host = frame, kind = "party" })
      end
    end
  end
end

local function collectSUFGroupFrames(out)
  if type(_G.SUFHeaderparty) ~= "table" and type(_G.SUFHeaderraid) ~= "table"
      and type(_G.SUFHeaderraid1) ~= "table" then return end
  local function addBtn(btn, kind)
    if type(btn) ~= "table" or read(btn.IsForbidden, btn) == true or read(btn.IsVisible, btn) ~= true then return end
    local unit = readField(btn, "unit") or read(btn.GetAttribute, btn, "unit")
    local bar = readField(btn, "healthBar")
    if unit and type(bar) == "table" then
      appendGroupEntry(out, { unit = unit, bar = bar, host = btn, kind = kind })
    end
  end
  if type(_G.SUFHeaderparty) == "table" then
    for i = 1, 5 do addBtn(_G["SUFHeaderpartyUnitButton" .. i], "party") end
  end
  if type(_G.SUFHeaderraid) == "table" then
    for i = 1, 40 do addBtn(_G["SUFHeaderraidUnitButton" .. i], "raid") end
  end
  for g = 1, 8 do
    if type(_G["SUFHeaderraid" .. g]) == "table" then
      for i = 1, 5 do addBtn(_G["SUFHeaderraid" .. g .. "UnitButton" .. i], "raid") end
    end
  end
end

local function collectCellGroupFrames(out)
  if type(_G.Cell) ~= "table" then return end
  local function addBtn(btn, kind)
    if type(btn) ~= "table" or read(btn.IsForbidden, btn) == true or read(btn.IsVisible, btn) ~= true then return end
    local unit = readField(btn, "displayedUnit") or readField(btn, "unit") or read(btn.GetAttribute, btn, "unit")
    local widgets = readField(btn, "widgets")
    local bar = type(widgets) == "table" and readField(widgets, "healthBar")
    if unit and type(bar) == "table" then
      appendGroupEntry(out, { unit = unit, bar = bar, host = btn, kind = kind })
    end
  end
  addBtn(_G.CellSoloFramePlayer, "party")
  for i = 1, 5 do addBtn(_G["CellPartyFrameMember" .. i], "party") end
  for g = 0, 8 do
    if type(_G["CellRaidFrameHeader" .. g]) == "table" then
      for i = 1, 5 do addBtn(_G["CellRaidFrameHeader" .. g .. "UnitButton" .. i], "raid") end
    end
  end
end

local groupSourceScratch = {}

-- Addon group (party/raid) frames shared by HealPrediction, ShieldsInfo and CastPrediction:
-- EllesmereUI, X-Perl, SUF, Cell plus every source registered via Plate.RegisterGroupFramesSource
-- (ElvUI, HydraUI, DaylightUI, public Frames API, ...). Appends normalized { unit, bar, host, kind } entries to `out`.
function Plate.CollectGroupFrames(out)
  out = out or {}
  collectEllesmereGroupFrames(out)
  collectXPerlGroupFrames(out)
  collectSUFGroupFrames(out)
  collectCellGroupFrames(out)
  for _, entry in ipairs(Plate.groupFrameSources) do
    for k in pairs(groupSourceScratch) do groupSourceScratch[k] = nil end
    local ok, returned = pcall(entry.fn, groupSourceScratch)
    if ok then
      if type(returned) == "table" and returned ~= groupSourceScratch then
        for _, item in ipairs(returned) do appendGroupEntry(out, item) end
      end
      for _, item in ipairs(groupSourceScratch) do appendGroupEntry(out, item) end
    end
  end
  return out
end

-- Action buttons provided by registered integrations (DaylightUI, public Frames API, ...).
-- Calls add(button, slotResolver) for each valid non-forbidden button.
function Plate.CollectActionButtons(add)
  if type(add) ~= "function" then return end
  for _, entry in ipairs(Plate.actionButtonSources) do
    local current = entry
    pcall(current.fn, function(button, getSlot)
      if type(button) == "table" and read(button.IsForbidden, button) ~= true
          and type(button.GetObjectType) == "function" then
        local resolver
        if type(getSlot) == "function" then
          resolver = function(b)
            if current.dead then return nil end
            return getSlot(b)
          end
        end
        add(button, resolver)
      end
    end)
  end
end

-- Shared action-bar discovery primitives used by SpellDamageInfo and TriggerGlow (single source of truth).
Plate.BAR_PREFIXES = {
  "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarLeftButton",
  "MultiBarRightButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button", "BonusActionButton",
  "MultiCastActionButton", "OverrideActionBarButton",
}

local cachedLabLibs, cachedBarPrefixes

function Plate.InvalidateLabLibraries()
  cachedLabLibs = nil
end

function Plate.LabLibraries()
  if cachedLabLibs then return cachedLabLibs end
  local libs = {}
  if type(LibStub) == "table" and type(LibStub.IterateLibraries) == "function" then
    local ok, iter, state, key = pcall(LibStub.IterateLibraries, LibStub)
    if ok and type(iter) == "function" then
      for name, lib in iter, state, key do
        if type(name) == "string" and name:find("^LibActionButton%-1%.0") and type(lib) == "table" then
          libs[#libs + 1] = lib
        end
      end
    end
  end
  cachedLabLibs = libs
  return libs
end

function Plate.BarPrefixes()
  if cachedBarPrefixes then return cachedBarPrefixes end
  local prefixes, seenPrefix = {}, {}
  local function addPrefix(p)
    if type(p) == "string" and not seenPrefix[p] then
      seenPrefix[p] = true
      prefixes[#prefixes + 1] = p
    end
  end
  if type(ActionButtonUtil) == "table" and type(ActionButtonUtil.ActionBarButtonNames) == "table" then
    for _, p in ipairs(ActionButtonUtil.ActionBarButtonNames) do addPrefix(p) end
  end
  for _, p in ipairs(Plate.BAR_PREFIXES) do addPrefix(p) end
  cachedBarPrefixes = prefixes
  return prefixes
end

function Plate.ReadAttribute(button, key)
  local ok, v = pcall(button.GetAttribute, button, key)
  if not ok then return nil, false end
  if isSecret(v) then return nil, true end
  return v, false
end

local function visitAutoBarFrame(frame, isPopup, onFrame)
  if type(frame) ~= "table" then return end
  if type(frame.IsForbidden) == "function" then
    local okF, forb = pcall(frame.IsForbidden, frame)
    if okF and forb then return end
  end
  if type(frame.GetAttribute) ~= "function" then return end
  onFrame(frame, isPopup)
end

local function visitAutoBarButton(btn, onFrame)
  if type(btn) ~= "table" then return end
  local frame = rawget(btn, "frame")
  visitAutoBarFrame(frame, false, onFrame)
  local header = type(frame) == "table" and rawget(frame, "popupHeader") or nil
  local popups = type(header) == "table" and rawget(header, "popupButtonList") or nil
  if type(popups) == "table" then
    for _, popup in pairs(popups) do
      if type(popup) == "table" then visitAutoBarFrame(rawget(popup, "frame"), true, onFrame) end
    end
  end
end

function Plate.CollectAutoBarFrames(ab, onFrame)
  if type(ab) ~= "table" or type(onFrame) ~= "function" then return end
  if type(ab.buttonList) == "table" then
    for _, btn in pairs(ab.buttonList) do visitAutoBarButton(btn, onFrame) end
  end
  if type(ab.barList) == "table" then
    for _, bar in pairs(ab.barList) do
      local list = type(bar) == "table" and rawget(bar, "buttonList") or nil
      if type(list) == "table" then
        for _, btn in pairs(list) do visitAutoBarButton(btn, onFrame) end
      end
    end
  end
end

-- Single-pcall visibility check (replaces 3x safeMethod = 6 pcalls on every Plate.HealthBar cache hit).
local function visibleHealthBarBody(bar)
  local sec = type(issecretvalue) == "function" and issecretvalue or nil
  if sec and sec(bar) then return false end
  if type(bar) ~= "table" and type(bar) ~= "userdata" then return false end
  local isForb = bar.IsForbidden
  if type(isForb) == "function" then
    local f = isForb(bar)
    if (not sec or not sec(f)) and f == true then return false end
  end
  local isVis = bar.IsVisible
  if type(isVis) == "function" then
    local v = isVis(bar)
    if (not sec or not sec(v)) and v == false then return false end
  end
  local getAlpha = bar.GetEffectiveAlpha
  if type(getAlpha) == "function" then
    local a = getAlpha(bar)
    if (not sec or not sec(a)) and type(a) == "number" and a <= 0 then return false end
  end
  return true
end

local function visibleHealthBar(bar)
  if isSecret(bar) or (type(bar) ~= "table" and type(bar) ~= "userdata") then return false end
  local ok, vis = pcall(visibleHealthBarBody, bar)
  return ok and vis == true
end

-- For the integrations: Plate.Read is the pcall reader of this file, Plate.VisibleHealthBar its visibility test.
function Plate.Read(fn, ...) return read(fn, ...) end
function Plate.VisibleHealthBar(bar) return visibleHealthBar(bar) end

local function isUnder(frame, plate)
  for _ = 1, 12 do
    frame = read(frame.GetParent, frame)
    if type(frame) ~= "table" then return false end
    if frame == plate then return true end
  end
  return false
end

-- Adapted from Does It Die (Joe Greive, MIT); see Modules/DoTInfo/LICENSE-DoesItDie.txt.
local SEARCH_DEPTH, MAX_TABLE_ENTRIES, SEARCH_INTERVAL = 4, 200, 1
local searchCache = setmetatable({}, { __mode = "k" })

local function tableFields(container, plain)
  local ok, fields = pcall(function()
    local found, count = {}, 0
    for key, value in pairs(container) do
      count = count + 1
      if plain and count > MAX_TABLE_ENTRIES then return end
      if not isSecret(key) and not isSecret(value) and type(key) == "string" and type(value) == "table" then
        found[#found + 1] = { key, value }
      end
    end
    table.sort(found, function(a, b) return a[1] < b[1] end)
    return found
  end)
  if ok then return fields end
end

local function searchHealthBar(plate)
  local unitFrame = read(function() return plate.UnitFrame end)
  local queue = { { node = plate, path = "", depth = 0, plain = false } }
  local seen, head = { [plate] = true }, 1
  while queue[head] do
    local item = queue[head]
    head = head + 1
    local fields = tableFields(item.node, item.plain)
    if fields then
      for _, field in ipairs(fields) do
        local key, value = field[1], field[2]
        local ok, found = pcall(function()
          return key:lower():find("health", 1, true) and read(value.GetObjectType, value) == "StatusBar"
            and visibleHealthBar(value) and isUnder(value, plate)
        end)
        if ok and found then return value, "auto " .. item.path .. key end
      end
      if item.depth < SEARCH_DEPTH then
        for _, field in ipairs(fields) do
          local key, value = field[1], field[2]
          if not seen[value] and value ~= unitFrame then
            seen[value] = true
            -- A broken framework object must not stop the other branches.
            local ok, frame = pcall(function() return value:GetObjectType() end)
            frame = ok and type(frame) == "string"
            local visit = not frame or read(function()
              return read(value.IsForbidden, value) == false
                and read(value.GetObjectType, value) ~= "StatusBar" and isUnder(value, plate)
            end)
            if visit then
              queue[#queue + 1] = { node = value, path = item.path .. key .. ".",
                depth = item.depth + 1, plain = not frame }
            end
          end
        end
      end
    end
  end
end

-- A plate with no health bar to find (a name-only plate of a friendly NPC, say) was searched again every second, one
-- walk over the plate's whole frame tree each, for every such plate on screen. A search that finds nothing now waits
-- twice as long before the next one (1, 2, 4, then 8 seconds); a plate handed to another unit starts over (below).
local FAIL_BACKOFF_STEPS = 3
local function searchWait(cached) return SEARCH_INTERVAL * 2 ^ math.min(cached.fails or 0, FAIL_BACKOFF_STEPS) end

local function autoHealthBar(plate)
  local cached, now = searchCache[plate], GetTime()
  if cached and cached.bar and visibleHealthBar(cached.bar) and isUnder(cached.bar, plate) then
    return cached.bar, cached.path
  end
  if cached and now - cached.at < searchWait(cached) then return nil, "health bar search pending" end
  local ok, bar, path = pcall(searchHealthBar, plate)
  if not ok then bar, path = nil, "health bar search unavailable" end
  searchCache[plate] = { bar = bar, path = path, at = now, fails = bar and 0 or ((cached and cached.fails or 0) + 1) }
  return bar, path or "no visible health bar found"
end

-- Threat Plates parents its plate frame to WorldFrame, so the search above never reaches it: the plate only
-- references it as plate.TPFrame (Active while Threat Plates draws the unit), with the bar at .visual.Healthbar
-- (.healthbar in older versions). Adapted from Does It Die v0.8.4.
local function threatPlatesFrame(plate)
  local tp = readField(plate, "TPFrame")
  if type(tp) ~= "table" or read(tp.IsForbidden, tp) == true or readField(tp, "Active") ~= true then return nil end
  if read(tp.IsVisible, tp) == false then return nil end
  return tp
end

local function threatPlatesBar(plate)
  local tp = threatPlatesFrame(plate)
  local visual = tp and readField(tp, "visual")
  if type(visual) ~= "table" then return end
  local bar = readField(visual, "Healthbar")
  if not visibleHealthBar(bar) then bar = readField(visual, "healthbar") end
  if visibleHealthBar(bar) then return bar end
end

-- KuiNameplates parents plate.kui to WorldFrame in modern versions, so autoHealthBar's isUnder(bar, plate) skips it.
local function kuiNameplate(plate)
  local kui = readField(plate, "kui")
  if type(kui) ~= "table" or read(kui.IsForbidden, kui) == true or read(kui.IsShown, kui) ~= true
      or read(kui.IsVisible, kui) == false then return nil end
  local bar = readField(kui, "HealthBar")
  if not visibleHealthBar(bar) then bar = readField(kui, "healthBar") end
  if visibleHealthBar(bar) then return kui, bar end
end

-- NeatPlates / TidyPlates expose plate.extended (often parented to WorldFrame) with .bars.healthbar / .visual.healthbar.
local function tidyPlatesFrame(plate)
  local ext = readField(plate, "extended")
  if type(ext) ~= "table" or read(ext.IsForbidden, ext) == true or read(ext.IsShown, ext) ~= true
      or read(ext.IsVisible, ext) == false then return nil end
  local bars = readField(ext, "bars")
  local bar = type(bars) == "table" and (readField(bars, "healthbar") or readField(bars, "HealthBar")) or nil
  if not visibleHealthBar(bar) then
    local visual = readField(ext, "visual")
    bar = type(visual) == "table" and (readField(visual, "healthbar") or readField(visual, "HealthBar")) or nil
  end
  if visibleHealthBar(bar) then return ext, bar end
end

local hostCache = setmetatable({}, { __mode = "k" })
local LOOKUP_TTL = 1.0

-- The nameplate unit token behind a Blizzard plate frame, when the plate itself carries it. Callers that only
-- have the plate (most modules) still get exact Platynator display matching without each one repeating this.
local function plateUnit(plate)
  local unit = readField(plate, "namePlateUnitToken")
  if type(unit) == "string" and not isSecret(unit) then return unit end
  local uf = readField(plate, "UnitFrame")
  if type(uf) == "table" then
    unit = readField(uf, "unit") or readField(uf, "displayedUnit")
  end
  if type(unit) == "string" and not isSecret(unit) then return unit end
end

Plate.TargetPlate = BIT.TargetPlate

local function currentTargetPlate()
  return Plate.TargetPlate and Plate.TargetPlate(false) or nil
end

-- Plater (v664+): by default ("use_ui_parent") its unit frame hangs off UIParent rather than Blizzard's plate.
-- The plate keeps it at plate.unitFramePlater (or plate.unitFrame unless a script swapped it), with PlaterOnScreen
-- set while Plater draws this unit (PlateFrame == plate kept as fallback for older builds/tests without PlaterOnScreen).
local function platerUnitFrame(plate)
  local uf = readField(plate, "unitFramePlater") or readField(plate, "unitFrame")
  if type(uf) ~= "table" or uf == readField(plate, "UnitFrame") or read(uf.IsForbidden, uf) == true then return nil end
  local onScreen = readField(uf, "PlaterOnScreen")
  if onScreen == false then return nil end
  if onScreen == true or readField(uf, "PlateFrame") == plate then return uf end
end

local function findEllesmereChild(plate, ok, ...)
  if not ok then return nil end
  local n = select("#", ...)
  for i = 1, n do
    local child = select(i, ...)
    if not isSecret(child) and type(child) == "table" and safeMethod(child, "IsForbidden") ~= true
      and readField(child, "nameplate") == plate and type(readField(child, "health")) == "table"
      and safeMethod(child, "IsVisible") == true then
      return child
    end
  end
end

local function ellesmereChildFrame(plate)
  if type(EllesmereNameplates_NS) ~= "table" then return nil end
  return findEllesmereChild(plate, pcall(plate.GetChildren, plate))
end

-- Single-pcall, zero-closure fast host check for Plater, ThreatPlates, Kui, Tidy/NeatPlates, ElvUI and HydraUI
-- (replaces 12+ nested readField/read pcalls while staying live when PlaterOnScreen or TPFrame.Active flips).
local function fastNotForbidden(f, sec)
  local fn = f.IsForbidden
  if type(fn) ~= "function" then return true end
  local v = fn(f)
  return not ((not sec or not sec(v)) and v == true)
end

local function fastBoolMethod(f, method, sec)
  local fn = f[method]
  if type(fn) ~= "function" then return nil end
  local v = fn(f)
  if v ~= nil and (not sec or not sec(v)) then return v end
end

local function widgetHostFastBody(plate)
  local sec = type(issecretvalue) == "function" and issecretvalue or nil

  local blizzUF = plate.UnitFrame
  local uf = plate.unitFramePlater
  if uf == nil or (sec and sec(uf)) or type(uf) ~= "table" then uf = plate.unitFrame end
  if uf ~= nil and (not sec or not sec(uf)) and type(uf) == "table" and uf ~= blizzUF and fastNotForbidden(uf, sec) then
    local onScreen = uf.PlaterOnScreen
    if onScreen ~= nil and (not sec or not sec(onScreen)) and onScreen == true then return uf end
    if onScreen == nil then
      local pf = uf.PlateFrame
      if pf ~= nil and (not sec or not sec(pf)) and pf == plate then return uf end
    end
  end

  local tp = plate.TPFrame
  if tp ~= nil and (not sec or not sec(tp)) and type(tp) == "table" and fastNotForbidden(tp, sec) then
    local act = tp.Active
    if act ~= nil and (not sec or not sec(act)) and act == true and fastBoolMethod(tp, "IsVisible", sec) ~= false then
      return tp
    end
  end

  local kui = plate.kui
  if kui ~= nil and (not sec or not sec(kui)) and type(kui) == "table" and fastNotForbidden(kui, sec)
      and fastBoolMethod(kui, "IsShown", sec) == true and fastBoolMethod(kui, "IsVisible", sec) ~= false then
    local bar = kui.HealthBar
    if not visibleHealthBarBody(bar) then bar = kui.healthBar end
    if visibleHealthBarBody(bar) then return kui end
  end

  local ext = plate.extended
  if ext ~= nil and (not sec or not sec(ext)) and type(ext) == "table" and fastNotForbidden(ext, sec)
      and fastBoolMethod(ext, "IsShown", sec) == true and fastBoolMethod(ext, "IsVisible", sec) ~= false then
    local bars = ext.bars
    local bar = (bars ~= nil and (not sec or not sec(bars)) and type(bars) == "table") and (bars.healthbar or bars.HealthBar) or nil
    if not visibleHealthBarBody(bar) then
      local visual = ext.visual
      bar = (visual ~= nil and (not sec or not sec(visual)) and type(visual) == "table") and (visual.healthbar or visual.HealthBar) or nil
    end
    if visibleHealthBarBody(bar) then return ext end
  end

  if type(ElvUI) == "table" then
    local elv = plate.unitFrame
    if elv ~= nil and (not sec or not sec(elv)) and type(elv) == "table" then
      local uae = elv.UpdateAllElements
      if uae ~= nil and (not sec or not sec(uae)) and type(uae) == "function"
          and fastNotForbidden(elv, sec) and fastBoolMethod(elv, "IsVisible", sec) == true then
        return elv
      end
    end
  end

  local hydra = plate._unitFrame
  if hydra ~= nil and (not sec or not sec(hydra)) and type(hydra) == "table" then
    local hh = hydra.Health
    if hh ~= nil and (not sec or not sec(hh)) and type(hh) == "table"
        and fastNotForbidden(hydra, sec) and fastBoolMethod(hydra, "IsVisible", sec) == true then
      return hydra
    end
  end

  return nil
end

-- Prefer known integrations (Plater, ThreatPlates, Kui, Tidy/NeatPlates, ElvUI, HydraUI, EllesmereUI),
-- falling back to Blizzard's root nameplate frame (used by Blizzard, Platynator and DaylightUI).
function Plate.WidgetHost(plate)
  if type(plate) ~= "table" then return nil end
  local ok, host = pcall(widgetHostFastBody, plate)
  if ok and type(host) == "table" then return host end
  if type(EllesmereNameplates_NS) == "table" then
    local now, entry = GetTime(), hostCache[plate]
    if entry and now - entry.at < LOOKUP_TTL then
      local cached = entry.host
      if cached and readField(cached, "nameplate") == plate and read(cached.IsVisible, cached) == true then
        return cached
      elseif cached == false then
        return plate
      end
    end
    local child = ellesmereChildFrame(plate)
    if entry then
      entry.host, entry.at = child or false, now
    else
      hostCache[plate] = { host = child or false, at = now }
    end
    if child then return child end
  end
  return plate
end

-- Platynator (PR #92): on WoW: Forever its preallocated display frames may be parented to UIParent when NamePlate<i>
-- did not exist yet, and anchored to the mob's plate via SetPoint("CENTER", nameplate, ...). Scan both UIParent and
-- the plate (throttled), and only accept a display anchored to (or parented to) THIS plate so stale displays never
-- leave markers floating in space.
local platyDisplays = setmetatable({}, { __mode = "k" })
local platySeen = setmetatable({}, { __mode = "k" })
local platyContainers = setmetatable({}, { __mode = "k" })
local platyUIParentCount = -1
local platyLastScan = -math.huge
local platyTargetLastScan = -math.huge
local platyTargetFails = 0
local PLATY_RESCAN_INTERVAL = 2

-- Inspect one child inside a single pcall (replaces 3 separate read/readField pcalls per child).
local function inspectPlatyChildBody(child, checkContainer)
  local sec = type(issecretvalue) == "function" and issecretvalue or nil
  if sec and sec(child) then return false, false end
  local isForb = child.IsForbidden
  if type(isForb) == "function" then
    local f = isForb(child)
    if (not sec or not sec(f)) and f == true then return false, false end
  end
  local w = child.widgets
  local hasWidgets = w ~= nil and (not sec or not sec(w)) and type(w) == "table"
  local isContainer = false
  if checkContainer then
    local getName = child.GetName
    if type(getName) == "function" then
      local name = getName(child)
      if type(name) == "string" and (not sec or not sec(name)) and name:find("^Platynator") then
        isContainer = true
      end
    end
  end
  return hasWidgets, isContainer
end

local function addPlatyChildren(useSeen, trackContainers, ok, ...)
  if not ok then return false end
  local added = false
  local n = select("#", ...)
  for i = 1, n do
    local child = select(i, ...)
    if type(child) == "table" and not platyDisplays[child] and (not useSeen or not platySeen[child]) then
      local okC, hasWidgets, isContainer = pcall(inspectPlatyChildBody, child, trackContainers)
      if okC then
        if useSeen then platySeen[child] = true end
        if hasWidgets then
          platyDisplays[child] = true
          added = true
        end
        if isContainer and platyContainers[child] == nil then
          platyContainers[child] = -1
        end
      end
    end
  end
  return added
end

local function addPlatyDisplays(parent, useSeen, trackContainers)
  if type(parent) ~= "table" or type(parent.GetChildren) ~= "function" then return false end
  return addPlatyChildren(useSeen, trackContainers, pcall(parent.GetChildren, parent))
end

local function scanKnownPlatyContainers(force)
  local added = false
  for container, prevCount in pairs(platyContainers) do
    local cur = read(container.GetNumChildren, container)
    if force or cur == nil or cur ~= prevCount then
      platyContainers[container] = cur or -1
      if addPlatyDisplays(container, not force, false) then added = true end
    end
  end
  return added
end

-- deep: also looks inside UIParent frames named "Platynator...", in case its fixed target display hangs off a
-- container of its own (DoesItDie 6101b81). Skips UIParent:GetChildren() whenever GetNumChildren() is unchanged,
-- and inspects only unseen children in a single pcall when new frames appear.
local function scanPlatyDisplays(plate, deep, force)
  local t0 = BIT.Perf and BIT.Perf.Begin()
  if force then
    platyUIParentCount = -1
    for k in pairs(platySeen) do platySeen[k] = nil end
  end
  local added = false
  if type(UIParent) == "table" and type(UIParent.GetChildren) == "function" then
    local curCount = read(UIParent.GetNumChildren, UIParent)
    if force or curCount == nil or curCount ~= platyUIParentCount then
      if addPlatyDisplays(UIParent, not force, true) then added = true end
      if curCount ~= nil then platyUIParentCount = curCount end
    end
    if deep and scanKnownPlatyContainers(force) then added = true end
  end
  if addPlatyDisplays(plate, false, false) then added = true end
  if BIT.Perf then BIT.Perf.End("PlateLayout.scanPlaty", t0) end
  return added
end

local function platyOnPlate(display, plate)
  local ok, _, relativeTo = pcall(display.GetPoint, display, 1)
  if ok and not isSecret(relativeTo) and type(relativeTo) == "table" then
    return relativeTo == plate
  end
  return read(display.GetParent, display) == plate
end

local function platynatorChildBar(child)
  local widgets = readField(child, "widgets")
  if type(widgets) ~= "table" or read(child.IsShown, child) ~= true then return end
  for _, widget in ipairs(widgets) do
    local details = type(widget) == "table" and readField(widget, "details")
    local kind = type(details) == "table" and readField(details, "kind") or nil
    if (kind == "health" or kind == "healthFillText")
        and read(widget.IsShown, widget) ~= false then
      local bar = readField(widget, "statusBar")
      if visibleHealthBar(bar) then return bar end
    end
  end
end

local function platyBarFor(plate, unit)
  for display in pairs(platyDisplays) do
    if read(display.IsForbidden, display) ~= true
        and read(display.IsShown, display) == true
        and (not unit or readField(display, "unit") == unit)
        and platyOnPlate(display, plate) then
      local ok, bar = pcall(platynatorChildBar, display)
      if ok and type(bar) == "table" then return bar end
    end
  end
end

local function findPlatynatorBar(plate, unit)
  if type(Platynator) ~= "table" then return nil end
  local bar = platyBarFor(plate, unit)
  if bar then return bar end
  if addPlatyDisplays(plate, false) then
    bar = platyBarFor(plate, unit)
    if bar then return bar end
  end
  local now = GetTime()
  if now - platyLastScan < PLATY_RESCAN_INTERVAL then return nil end
  platyLastScan = now
  local added = scanPlatyDisplays(plate, false, false)
  if added then return platyBarFor(plate, unit) end
  return nil
end

local function isNameplateFrame(frame)
  if type(frame) ~= "table" then return false end
  if readField(frame, "namePlateUnitToken") ~= nil then return true end
  local name = read(frame.GetName, frame)
  return type(name) == "string" and not isSecret(name) and name:find("^NamePlate%d+$") ~= nil
end

local function platyOnOtherPlate(display, plate)
  local ok, _, relativeTo = pcall(display.GetPoint, display, 1)
  if ok and not isSecret(relativeTo) and type(relativeTo) == "table" then
    return relativeTo ~= plate and isNameplateFrame(relativeTo)
  end
  local parent = read(display.GetParent, display)
  return parent ~= plate and isNameplateFrame(parent)
end

-- Platynator's fixed target display (DoesItDie 6101b81): a shown display claiming the target's plate token (or
-- "target") that is anchored to neither this plate nor another nameplate, so an ordinary platyOnPlate match
-- rejects it. Only the target's own plate can return it, so a leftover display can't draw elsewhere on screen.
local function platyTargetBarFor(plate, unit)
  for display in pairs(platyDisplays) do
    local ok, bar = pcall(function()
      if read(display.IsForbidden, display) == true then return nil end
      local displayUnit = readField(display, "unit")
      if displayUnit ~= unit and displayUnit ~= "target" then return nil end
      if read(display.IsVisible, display) ~= true or platyOnPlate(display, plate) or platyOnOtherPlate(display, plate) then
        return nil
      end
      return platynatorChildBar(display)
    end)
    if ok and bar then return bar end
  end
end

local function findPlatyTargetBar(plate, unit, force)
  local bar = platyTargetBarFor(plate, unit)
  if bar then
    platyTargetFails = 0
    return bar
  end
  local now = GetTime()
  local wait = PLATY_RESCAN_INTERVAL * (2 ^ math.min(platyTargetFails, 3))
  if not force and now - platyTargetLastScan < wait then return nil end
  platyTargetLastScan = now
  scanPlatyDisplays(plate, true, force == true)
  bar = platyTargetBarFor(plate, unit)
  platyTargetFails = bar and 0 or (platyTargetFails + 1)
  return bar
end

-- The bar of Platynator's fixed target display for the current target. With no plate, finds the target's plate
-- itself; with one, that plate must be the target's. `force` ignores the rescan throttle (for /dotinfo plates).
function Plate.TargetDisplayBar(plate, unit, force)
  if type(Platynator) ~= "table" then return nil end
  local targetPlate = currentTargetPlate()
  if not targetPlate then return nil end
  if plate == nil then
    plate, unit = targetPlate, unit or plateUnit(targetPlate) or "target"
  end
  if type(plate) ~= "table" or plate ~= targetPlate then return nil end
  local ok, bar = pcall(findPlatyTargetBar, plate, unit or plateUnit(plate) or "target", force)
  if ok and type(bar) == "table" then return bar end
end

local displayHost

-- Shared host frame for widgets drawn on a fixed target display (the display isn't the plate's and Platynator
-- may reassign it, so marks hang off a frame of our own, like DoesItDie's platyTargetHost).
function Plate.TargetDisplayHost()
  if not displayHost then
    local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame
    displayHost = createOverlayFrame("Frame", nil, UIParent)
    displayHost:SetAllPoints(UIParent)
  end
  return displayHost
end

-- Diagnostic summary for /dotinfo plates when Platynator is loaded.
function Plate.PlatynatorProbe(plate, unit)
  if type(Platynator) ~= "table" or type(plate) ~= "table" then return nil end
  scanPlatyDisplays(plate, true, true)
  local out = {}
  for display in pairs(platyDisplays) do
    if read(display.IsForbidden, display) ~= true
        and ((unit and readField(display, "unit") == unit) or platyOnPlate(display, plate)) then
      local ok, point, relativeTo = pcall(display.GetPoint, display, 1)
      local plainPoint = (ok and not isSecret(point)) and point or "?"
      local plainRel = (ok and not isSecret(relativeTo)) and relativeTo or nil
      local where = (plainRel == plate) and "plate"
        or (plainRel == UIParent) and "UIParent"
        or (type(plainRel) == "table" and (read(plainRel.GetName, plainRel) or "other"))
        or (ok and isSecret(relativeTo) and "secret" or tostring(ok and plainRel or "err"))
      local parent = read(display.GetParent, display)
      local parentTag = parent == plate and "plate" or (parent == UIParent and "UIParent" or "other")
      out[#out + 1] = string.format("{unit=%s shown=%s parent=%s anchor=%s:%s onPlate=%s bar=%s}",
        tostring(readField(display, "unit")), tostring(read(display.IsShown, display)), parentTag,
        tostring(plainPoint), where, tostring(platyOnPlate(display, plate)),
        platynatorChildBar(display) and "yes" or "no")
    end
  end
  return #out > 0 and table.concat(out, " ") or "none"
end

local function blizzardPlateBar(plate)
  local unitFrame = readField(plate, "UnitFrame")
  if isSecret(unitFrame) or (type(unitFrame) ~= "table" and type(unitFrame) ~= "userdata") then return end
  local container = readField(unitFrame, "HealthBarsContainer")
  if not isSecret(container) and (type(container) == "table" or type(container) == "userdata") then
    local chb = readField(container, "healthBar")
    if visibleHealthBar(chb) then return chb, "UnitFrame.HealthBarsContainer.healthBar" end
    local cHb = readField(container, "HealthBar")
    if visibleHealthBar(cHb) then return cHb, "UnitFrame.HealthBarsContainer.HealthBar" end
  end
  local uhb = readField(unitFrame, "healthBar")
  if visibleHealthBar(uhb) then return uhb, "UnitFrame.healthBar" end
  local uHb = readField(unitFrame, "HealthBar")
  if visibleHealthBar(uHb) then return uHb, "UnitFrame.HealthBar" end
end

local function resolveHealthBar(plate, unit)
  if isSecret(plate) or (type(plate) ~= "table" and type(plate) ~= "userdata") then return nil, "no nameplate" end
  if safeMethod(plate, "IsForbidden") == true then return nil, "forbidden nameplate" end
  if type(unit) ~= "string" or isSecret(unit) or not unit:find("^nameplate%d+$") then
    unit = plateUnit(plate)
  end
  local Frames = BIT.Frames
  if Frames then
    local path = Frames.Get("plate")
    if path ~= "" then
      local bar = Frames.ResolveFromPlate(plate, path)
      if bar and visibleHealthBar(bar) then return bar, "custom " .. path end
    end
  end
  for _, entry in ipairs(Plate.plateBarSources) do
    local ok, bar, path = pcall(entry.fn, plate, unit)
    if ok and visibleHealthBar(bar) then
      return bar, (not isSecret(path) and type(path) == "string") and path or "custom source"
    end
  end
  local ellesmere = ellesmereChildFrame(plate)
  if ellesmere then
    local bar = readField(ellesmere, "health")
    if visibleHealthBar(bar) then
      local entry = hostCache[plate]
      if entry then entry.host, entry.at = ellesmere, GetTime()
      else hostCache[plate] = { host = ellesmere, at = GetTime() } end
      return bar, "EllesmereUINameplates.health"
    end
  end
  local platyOk, platyBar = pcall(findPlatynatorBar, plate, unit)
  if platyOk and type(platyBar) == "table" then
    return platyBar, "Platynator.widgets.health.statusBar"
  end
  local plater = platerUnitFrame(plate)
  if plater then
    local bar = readField(plater, "healthBar")
    if visibleHealthBar(bar) then return bar, "Plater.unitFrame.healthBar" end
  end
  local tpOk, tpBar = pcall(threatPlatesBar, plate)
  if tpOk and tpBar then return tpBar, "ThreatPlates.TPFrame.visual.Healthbar" end
  local kuiOk, _, kuiBar = pcall(kuiNameplate, plate)
  if kuiOk and kuiBar then return kuiBar, "KuiNameplates.kui.HealthBar" end
  local tidyOk, _, tidyBar = pcall(tidyPlatesFrame, plate)
  if tidyOk and tidyBar then return tidyBar, "TidyPlates.extended.healthbar" end
  local ok, bar, path = pcall(blizzardPlateBar, plate)
  if ok and bar then return bar, path end
  return autoHealthBar(plate)
end

-- Every module with something on a plate asks for its health bar, several of them on every tick (ShieldsInfo for every
-- plate on screen, the DoT markers, the cast marker, the range icon): the answer, a bar or none, is kept for a second
-- per plate, so the lookup above runs rarely however many ask. A plate that is handed to another unit forgets it at once.
local lookupCache = setmetatable({}, { __mode = "k" })
local rightEdgeCache = setmetatable({}, { __mode = "k" })

clearPlateCaches = function()
  for k in pairs(lookupCache) do lookupCache[k] = nil end
  for k in pairs(searchCache) do searchCache[k] = nil end
  for k in pairs(rightEdgeCache) do rightEdgeCache[k] = nil end
  for k in pairs(hostCache) do hostCache[k] = nil end
  for k in pairs(reverseCache) do reverseCache[k] = nil end
  for k in pairs(unitFrameCache) do unitFrameCache[k] = nil end
  platyLastScan = -math.huge
  platyTargetLastScan = -math.huge
  platyTargetFails = 0
  platyUIParentCount = -1
  for k in pairs(platySeen) do platySeen[k] = nil end
end

function Plate.HealthBar(plate, unit)
  if isSecret(plate) or (type(plate) ~= "table" and type(plate) ~= "userdata") then return nil, "no nameplate" end
  local entry, now = lookupCache[plate], GetTime()
  if entry then
    if entry.bar then
      if now - entry.at < LOOKUP_TTL and visibleHealthBar(entry.bar) then
        return entry.bar, entry.path
      end
    else
      local wait = math.min(LOOKUP_TTL, 0.05 * 2 ^ math.min((entry.fails or 1) - 1, 5))
      if now - entry.at < wait then return nil, entry.path end
    end
  end
  local bar, path = resolveHealthBar(plate, unit)
  local fails = bar and 0 or ((entry and entry.fails or 0) + 1)
  if entry then
    entry.bar, entry.path, entry.at, entry.fails = bar, path, now, fails
  else
    lookupCache[plate] = { bar = bar, path = path, at = now, fails = fails }
  end
  return bar, path
end

-- Live set of active nameplate tokens ("nameplate1".."nameplate40") maintained from events so modules
-- walk only the plates on screen instead of polling all 40 tokens every beat.
local visibleUnits = {}
Plate.VisibleUnits = visibleUnits

do
  local MAX_PLATES = 40
  local function seedVisibleUnits()
    for k in pairs(visibleUnits) do visibleUnits[k] = nil end
    if type(UnitExists) ~= "function" then return end
    for i = 1, MAX_PLATES do
      local unit = "nameplate" .. i
      if read(UnitExists, unit) == true then visibleUnits[unit] = true end
    end
  end
  seedVisibleUnits()

  local watcher = CreateFrame("Frame")
  watcher:RegisterEvent("NAME_PLATE_UNIT_ADDED")
  watcher:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
  watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
  watcher:RegisterEvent("PLAYER_FOCUS_CHANGED")
  watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
  watcher:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_ENTERING_WORLD" then
      seedVisibleUnits()
      for k in pairs(unitFrameCache) do unitFrameCache[k] = nil end
      for k in pairs(reverseCache) do reverseCache[k] = nil end
      platyLastScan = -math.huge
      platyTargetLastScan = -math.huge
      platyTargetFails = 0
      platyUIParentCount = -1
      return
    end
    if event == "PLAYER_FOCUS_CHANGED" then
      unitFrameCache.focus = nil
      return
    end
    if event == "PLAYER_TARGET_CHANGED" then
      unitFrameCache.target = nil
      unitFrameCache.targettarget = nil
      local targetPlate = currentTargetPlate()
      if type(targetPlate) == "table" then lookupCache[targetPlate] = nil end
      return
    end
    if type(unit) ~= "string" or isSecret(unit) then return end
    visibleUnits[unit] = (event == "NAME_PLATE_UNIT_ADDED") or nil
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if ok and not isSecret(plate) and type(plate) == "table" then
      lookupCache[plate] = nil
      searchCache[plate] = nil
      rightEdgeCache[plate] = nil
      hostCache[plate] = nil
    end
  end)
  if BIT.Perf then BIT.Perf.Watch(watcher, "OnEvent", "PlateLayout") end
end

-- Blizzard's own Mouseover Cast (Options > Combat, no macro): with it on and its key held (or none set), a cast
-- goes on the mob under the mouse whatever the target is. Names cannot tell that apart: in a pack every mob shares
-- the target's name. Returns "mouseover" when such a cast would land there: the option is plainly on, the unit is
-- attackable and alive, and the cast names no other mob (sentName unreadable or empty counts as no name).
-- Adapted from Does It Die v0.9.4 (Joe Greive, MIT).
function Plate.MouseoverCastUnit(sentName)
  local getBool = (C_CVar and C_CVar.GetCVarBool) or GetCVarBool
  if read(getBool, "enableMouseoverCast") ~= true then return nil end
  local key = read(GetModifiedClick, "MOUSEOVERCAST")
  if key ~= "NONE" and read(IsModifiedClick, "MOUSEOVERCAST") ~= true then return nil end
  if read(UnitExists, "mouseover") ~= true or read(UnitCanAttack, "player", "mouseover") ~= true
      or read(UnitIsDeadOrGhost, "mouseover") == true then return nil end
  local secret = type(issecretvalue) == "function" and issecretvalue(sentName)
  if not secret and type(sentName) == "string" and sentName ~= "" and read(UnitName, "mouseover") ~= sentName then
    return nil
  end
  return "mouseover"
end

-- Bottom and top of a widget seated with the live formula, positive y up.
function Plate.Span(offset, height)
  local top = -(tonumber(offset) or 0)
  local h = tonumber(height) or 0
  if h < 0 then h = 0 end
  return top - h, top
end

-- True when the two bodies share any vertical space. Touching edges do not count.
function Plate.Clash(offsetA, heightA, offsetB, heightB)
  local a0, a1 = Plate.Span(offsetA, heightA)
  local b0, b1 = Plate.Span(offsetB, heightB)
  return a0 < b1 and b0 < a1
end

local function moduleSettings(name)
  if type(BIT.DB) ~= "function" then return nil end
  local saved = BIT.DB()
  local modules = type(saved) == "table" and saved.modules or nil
  local s = type(modules) == "table" and modules[name] or nil
  if type(s) ~= "table" then return nil end
  return s
end

-- Hunter rail offset, combo-dot offset, shard offset. Missing saved values are the defaults.
function Plate.ReadOffsets()
  local hunter = -52
  local hs = moduleSettings("HunterRangeFinder")
  if hs and type(hs.plateOffset) == "number" then hunter = hs.plateOffset end
  local dots, shards = -52, -52
  local rd = (type(BIT.PortedDB) == "function" and BIT.PortedDB("ResourceDing")) or UsefulPlatesAndTooltips_ResourceDingDB
  if type(rd) == "table" then
    if type(rd.dotOffset) == "number" then dots = rd.dotOffset end
    if type(rd.shardOffset) == "number" then shards = rd.shardOffset end
  end
  return hunter, dots, shards
end

-- Inspect one child/region of a nameplate container inside a single pcall (avoids 5x pcall per SafeMethod).
local function readCandidateExtra(obj, healthBar, hr, ht, hb)
  if obj == healthBar or type(obj) ~= "table" then return 0 end
  local sec = type(issecretvalue) == "function" and issecretvalue or nil
  if sec and sec(obj) then return 0 end
  local isForb = obj.IsForbidden
  if type(isForb) == "function" and isForb(obj) == true then return 0 end
  local isShown = obj.IsShown
  if type(isShown) ~= "function" or isShown(obj) ~= true then return 0 end
  local isVis = obj.IsVisible
  if type(isVis) == "function" and isVis(obj) == false then return 0 end
  local l, r, t, b = obj:GetLeft(), obj:GetRight(), obj:GetTop(), obj:GetBottom()
  if type(l) ~= "number" or type(r) ~= "number" or type(t) ~= "number" or type(b) ~= "number" then return 0 end
  if sec and (sec(l) or sec(r) or sec(t) or sec(b)) then return 0 end
  if r > hr + 6 and l >= hr - 6 and (r - hr) < 60 and (r - l) <= 48 and (t - b) <= 36 then
    if type(ht) ~= "number" or type(hb) ~= "number" or (t > hb - 4 and b < ht + 4) then
      return math.floor(r - hr + 0.5)
    end
  end
  return 0
end

local function scanExtraList(healthBar, hr, ht, hb, maxExtra, ok, ...)
  if not ok then return maxExtra end
  local n = select("#", ...)
  for i = 1, n do
    local okC, e = pcall(readCandidateExtra, select(i, ...), healthBar, hr, ht, hb)
    if okC and type(e) == "number" and e > maxExtra then maxExtra = e end
  end
  return maxExtra
end

local function scanExtraContainer(c, healthBar, hr, ht, hb, maxExtra)
  if type(c) ~= "table" then return maxExtra end
  if type(c.GetChildren) == "function" then
    maxExtra = scanExtraList(healthBar, hr, ht, hb, maxExtra, pcall(c.GetChildren, c))
  end
  if type(c.GetRegions) == "function" then
    maxExtra = scanExtraList(healthBar, hr, ht, hb, maxExtra, pcall(c.GetRegions, c))
  end
  return maxExtra
end

-- Horizontal offset past healthBar's RIGHT edge for right-side nameplate icons so they clear
-- Blizzard's external level badge (e.g. Forever's [12] indicator) while sitting tight (+4) on
-- wide/custom plates (Plater, ElvUI, Threat Plates) that have no external right-side badge.
function Plate.RightEdgeOffset(plate, healthBar)
  if type(plate) ~= "table" or type(healthBar) ~= "table" then return 4 end
  local now = GetTime()
  local cached = rightEdgeCache[plate]
  if cached and cached.bar == healthBar and (now - cached.at) < INSET_TTL then
    return cached.value
  end
  local t0 = BIT.Perf and BIT.Perf.Begin()
  local hr = read(healthBar.GetRight, healthBar)
  local badge = plate.uptLevelBadge
  local uf = not badge and readField(plate, "UnitFrame") or nil
  if type(uf) == "table" and (read(uf.IsForbidden, uf) == true or read(uf.IsVisible, uf) == false) then
    uf = nil
  end
  if not badge and type(uf) == "table" then
    local hbc = readField(uf, "HealthBarsContainer")
    badge = readField(uf, "LevelFrame") or readField(uf, "levelFrame") or readField(uf, "LevelIndicator")
      or readField(uf, "Level") or readField(uf, "ClassificationFrame")
      or (type(hbc) == "table" and readField(hbc, "LevelFrame"))
  end
  local result
  if type(badge) == "table" and read(badge.IsShown, badge) == true and read(badge.IsVisible, badge) ~= false then
    local br = read(badge.GetRight, badge)
    if type(br) == "number" and type(hr) == "number" then
      local extra = math.floor(br - hr + 0.5)
      if extra > 0 and extra < 60 then result = extra + 4 end
    end
    result = result or (cached and cached.bar == healthBar and cached.value) or 36
  elseif type(hr) ~= "number" then
    if BIT.Perf then BIT.Perf.End("PlateLayout.rightEdge", t0) end
    return (cached and cached.bar == healthBar and cached.value) or 4
  else
    local ht = read(healthBar.GetTop, healthBar)
    local hb = read(healthBar.GetBottom, healthBar)
    local maxExtra = 0
    if type(uf) == "table" then
      maxExtra = scanExtraContainer(uf, healthBar, hr, ht, hb, maxExtra)
      local hbc = readField(uf, "HealthBarsContainer")
      if type(hbc) == "table" then maxExtra = scanExtraContainer(hbc, healthBar, hr, ht, hb, maxExtra) end
      local barParent = read(healthBar.GetParent, healthBar)
      if type(barParent) == "table" and barParent ~= plate and barParent ~= uf and barParent ~= hbc then
        maxExtra = scanExtraContainer(barParent, healthBar, hr, ht, hb, maxExtra)
      end
    end
    result = maxExtra > 0 and (maxExtra + 4) or 4
  end
  if cached then
    cached.bar, cached.value, cached.at = healthBar, result, now
  else
    rightEdgeCache[plate] = { bar = healthBar, value = result, at = now }
  end
  if BIT.Perf then BIT.Perf.End("PlateLayout.rightEdge", t0) end
  return result
end

-- DoTInfo's lethal DoT damage on this unit when DoTInfo is actively showing a kill icon for that
-- surface (target frame vs nameplate). Used by CastPrediction to hide its competing kill icon.
function Plate.DotKillDamage(unit, forPlate)
  if type(unit) ~= "string" then return 0 end
  if type(BIT.IsRunning) == "function" and not BIT.IsRunning("DoTInfo") then return 0 end
  local dot = BIT.modules and BIT.modules.DoTInfo
  if type(dot) ~= "table" or type(dot.LethalKillDamage) ~= "function" then return 0 end
  local ok, amount = pcall(dot.LethalKillDamage, unit, forPlate)
  if ok and type(amount) == "number" and amount > 0 then return amount end
  return 0
end

-- Whether DoTInfo's Execute/Finisher icon is currently occupying the right-hand slot on this plate.
-- Range uses this to dock cleanly beside Execute in the same horizontal row.
function Plate.ExecuteShownOnPlate(plate)
  if type(plate) ~= "table" then return false, 0 end
  if type(BIT.IsRunning) == "function" and not BIT.IsRunning("DoTInfo") then return false, 0 end
  local dot = BIT.modules and BIT.modules.DoTInfo
  if type(dot) ~= "table" or type(dot.HasPlateExecute) ~= "function" then return false, 0 end
  local ok, shown, size = pcall(dot.HasPlateExecute, plate)
  if ok and shown then
    local n = (not isSecret(size)) and tonumber(size) or nil
    return true, n or 22
  end
  return false, 0
end

-- The hunter rail is actually on the plate: the module is running, the player is a hunter,
-- and the rail is attached. A non-hunter keeps the Range check even if this module is on.
function Plate.HunterOwnsNameplate(plate)
  if plate then
    local hunter = BIT.modules and BIT.modules.HunterRangeFinder
    return hunter and type(hunter.OwnsNameplate) == "function" and hunter.OwnsNameplate(plate) or false
  end
  if type(BIT.IsRunning) ~= "function" or not BIT.IsRunning("HunterRangeFinder") then return false end
  local class
  if type(UnitClass) == "function" then
    class = select(2, UnitClass("player"))
  end
  if type(issecretvalue) == "function" and issecretvalue(class) then return false end
  if class ~= "HUNTER" then return false end
  local s = moduleSettings("HunterRangeFinder")
  if s and s.attachToPlate == false then return false end
  return true
end

-- Extra height of the hunter rail's zone text above its markers on a plate (or saved estimate when no plate).
function Plate.HunterLabelAboveHeight(plate)
  if plate then
    local hunter = BIT.modules and BIT.modules.HunterRangeFinder
    if hunter and type(hunter.LabelAboveHeight) == "function" then
      local ok, h = pcall(hunter.LabelAboveHeight, plate)
      if ok and not isSecret(h) and type(h) == "number" and h >= 0 then return h end
    end
    return 0
  end
  local hs = moduleSettings("HunterRangeFinder")
  if hs and hs.showRangeText == false then return 0 end
  return Plate.HUNTER_LABEL_HEIGHT
end

-- DoTInfo has a marker's worth of damage on this unit. Shields use it to yield the fill.
function Plate.DotOnUnit(unit)
  if type(unit) ~= "string" then return false end
  if type(BIT.IsRunning) ~= "function" or not BIT.IsRunning("DoTInfo") then return false end
  local dot = BIT.modules and BIT.modules.DoTInfo
  if type(dot) ~= "table" or type(dot.HasMarker) ~= "function" then return false end
  local ok, on = pcall(dot.HasMarker, unit)
  return ok and on == true
end

-- CastPrediction has a marker aimed at this unit or plate. Shields use it to yield the fill.
function Plate.CastOnUnit(unit, plate, bar)
  if type(BIT.IsRunning) == "function" and not BIT.IsRunning("CastPrediction") then return false end
  local cast = BIT.modules and BIT.modules.CastPrediction
  if type(cast) ~= "table" then return false end
  if type(plate) == "table" and type(bar) == "table" and type(cast.nameplateDamageBase) == "function" then
    local ok, dmg = pcall(cast.nameplateDamageBase, plate, bar)
    if ok and not isSecret(dmg) and type(dmg) == "number" and dmg > 0 then return true end
  end
  if type(unit) == "string" and not isSecret(unit) and type(cast.apiAimedAt) == "function" then
    local ok, on = pcall(cast.apiAimedAt, unit)
    if ok and on == true then return true end
  end
  return false
end

-- A refresh is due when time left is still positive and inside the largest of one tick,
-- three seconds, and a quarter of the duration.
function Plate.RefreshDue(remaining, duration, interval)
  remaining = tonumber(remaining)
  if not remaining or remaining <= 0 then return false end
  duration = tonumber(duration) or 0
  interval = tonumber(interval) or 0
  if interval < 0 then interval = 0 end
  local portion = duration > 0 and duration * 0.25 or 0
  local window = math.max(interval, 3, portion)
  return remaining <= window
end

local NOMINAL_BAR_HEIGHT = 13

local function iconRow(enabled, pos, size, oy, gapAbove, gapBelow)
  pos = pos or "right"
  size = tonumber(size) or 22
  oy = tonumber(oy) or 0
  local offset, side
  if pos == "above" then
    offset, side = -(NOMINAL_BAR_HEIGHT + (gapAbove or 4) + oy + size), "center"
  elseif pos == "below" then
    offset, side = (gapBelow or 4) - oy, "center"
  else
    offset, side = -(NOMINAL_BAR_HEIGHT / 2 + oy + size / 2), pos
  end
  return { on = enabled == true, offset = offset, height = size, position = pos, side = side }
end

-- Available indicator rows on this character, independent of whether a target
-- currently exists. These dimensions drive the settings overlap warnings.
function Plate.Rows()
  local function on(name)
    return BIT.IsRunning(name) or (BIT.woke and BIT.woke[name] == true)
  end
  local hunter, dots, shards = Plate.ReadOffsets()
  local rd = (type(BIT.PortedDB) == "function" and BIT.PortedDB("ResourceDing")) or UsefulPlatesAndTooltips_ResourceDingDB or {}
  local size = math.min(24, math.max(8, tonumber(rd.dotSize) or 14))
  local resource = BIT.modules and BIT.modules.ResourceDing
  local kind = resource and resource.GetResource and resource.GetResource()
  local hasPoints = false
  if kind and type(resource.GetResourceState) == "function" then
    local ok, _, _, maximum = pcall(resource.GetResourceState)
    hasPoints = ok and not isSecret(maximum) and type(maximum) == "number" and maximum > 0
  end
  local class = type(UnitClass) == "function" and select(2, UnitClass("player"))
  if isSecret(class) then class = nil end
  local catForm = false
  if class == "DRUID" and type(GetShapeshiftFormID) == "function" then
    local ok, form = pcall(GetShapeshiftFormID)
    if ok then
      local readable = true
      if type(issecretvalue) == "function" then
        local checked, secret = pcall(issecretvalue, form)
        readable = checked and not secret
      end
      catForm = readable and form == 1
    end
  end
  local classicShards = resource and type(resource.IsClassic) == "function" and resource.IsClassic()
  local hasDiamonds = on("ResourceDing") and rd.enabled ~= false and rd.shardDiamonds ~= false
    and class == "WARLOCK" and (classicShards or hasPoints)
  local hs = moduleSettings("HunterRangeFinder") or {}
  local hunterOn = on("HunterRangeFinder") and class == "HUNTER" and hs.attachToPlate ~= false
  local hunterLabelAbove = (hunterOn and hs.showRangeText ~= false) and Plate.HUNTER_LABEL_HEIGHT or 0
  local rs = moduleSettings("Range") or {}
  local rangeOn = on("Range") and rs.frameFirst ~= true and (rs.showIn ~= false or rs.showOut ~= false)
  local rangePos = rs.position or "right"
  local rangeOy = tonumber(rs.offset) or 0
  if rangeOn and hunterOn and rangePos == "above" then
    -- Mirror Range.lua's automatic lift above the hunter rail and its zone text.
    local minAbove = math.max(0, -hunter + hunterLabelAbove - NOMINAL_BAR_HEIGHT) + 6
    if rangeOy < minAbove then rangeOy = minAbove end
  end
  local dotDB = (type(BIT.PortedDB) == "function" and BIT.PortedDB("DoTInfo")) or UsefulPlatesAndTooltips_DoTInfoDB or {}
  local dotOn = on("DoTInfo") and dotDB.nameplateMode ~= "off"
  local execOn = dotOn and dotDB.execShow == true and dotDB.execPlates ~= false
  local dotIconOn = dotOn and (dotDB.nameplateMode == "markerIcon" or dotDB.nameplateMode == "iconOnly")
  return {
    hunter = { on = hunterOn,
      offset = hunter - hunterLabelAbove, height = Plate.HUNTER_RAIL_HEIGHT + hunterLabelAbove, side = "center" },
    dots = { on = on("ResourceDing") and rd.enabled ~= false and rd.dots ~= false and hasPoints
      and not hasDiamonds and (class ~= "DRUID" or catForm),
      offset = dots, height = size, side = "center" },
    shards = { on = hasDiamonds,
      offset = shards, height = size, side = "center" },
    range = iconRow(rangeOn, rangePos, rs.size or 22, rangeOy, 0, 4),
    execute = iconRow(execOn, dotDB.execPlatePosition or "right", dotDB.execPlateSize or 22, dotDB.execPlateOffsetY or 0, 4, 4),
    dotIcon = iconRow(dotIconOn, dotDB.nameplateIconPosition or "left", dotDB.nameplateIconSize or 22, dotDB.plateIconOffsetY or 0, 4, 4),
  }
end

function Plate.ClashText(rows)
  rows = rows or Plate.Rows()
  local parts = {}
  local function check(a, b, text)
    if not a or not b or not a.on or not b.on then return end
    if a.side and b.side and a.side ~= b.side then return end
    if Plate.Clash(a.offset, a.height, b.offset, b.height) then
      parts[#parts + 1] = text
    end
  end
  check(rows.hunter, rows.dots, BIT.L("Hunter rail overlaps combo dots."))
  check(rows.hunter, rows.shards, BIT.L("Hunter rail overlaps shard diamonds."))
  check(rows.dots, rows.shards, BIT.L("Combo dots overlap shard diamonds."))
  check(rows.range, rows.hunter, BIT.L("Range icon overlaps hunter rail."))
  check(rows.range, rows.dots, BIT.L("Range icon overlaps combo dots."))
  check(rows.range, rows.shards, BIT.L("Range icon overlaps shard diamonds."))
  check(rows.execute, rows.hunter, BIT.L("Execute icon overlaps hunter rail."))
  check(rows.execute, rows.dots, BIT.L("Execute icon overlaps combo dots."))
  check(rows.execute, rows.shards, BIT.L("Execute icon overlaps shard diamonds."))
  check(rows.dotIcon, rows.hunter, BIT.L("DoT icon overlaps hunter rail."))
  check(rows.dotIcon, rows.dots, BIT.L("DoT icon overlaps combo dots."))
  check(rows.dotIcon, rows.shards, BIT.L("DoT icon overlaps shard diamonds."))
  -- Range(right) automatically docks beside Execute(right) in Range.lua.
  if not (rows.range and rows.execute and rows.range.position == "right" and rows.execute.position == "right") then
    check(rows.range, rows.execute, BIT.L("Range icon overlaps execute icon."))
  end
  check(rows.range, rows.dotIcon, BIT.L("Range icon overlaps DoT icon."))
  check(rows.execute, rows.dotIcon, BIT.L("Execute icon overlaps DoT icon."))
  if #parts == 0 then return BIT.L("Nameplate lanes are clear.") end
  return table.concat(parts, " ")
end
