-- CastPrediction: the estimated mana cost, shown on your own mana bar while you cast.
-- Copyright (c) 2026 Rogerio Camorim. GPL-3.0-or-later, see LICENSE.
--
-- From UNIT_SPELLCAST_START to its end, a segment marks the estimated cost. On Forever it
-- extends to the right of the current mana, illustrating mana already spent; on Retail it
-- extends back from the current mana, illustrating the cost yet to be paid.
--
-- The cost is the spell's own mana cost (GetSpellPowerCost), a plain number. The bar's maximum may be secret in
-- combat on WoW: Forever, so the segment is a StatusBar (it accepts secret values, no Lua math on them), anchored to
-- the mana bar's fill texture. Frames: ElvUI (ElvUF_Player.Power), EllesmereUI (.Power), then Blizzard's mana bar.
--
-- Instant spells and channels take their mana at once, so there is nothing to show before it goes.
local _, BIT = ...

local isRetail = BIT.IsRetail
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
local COLOR = { 0.95, 0.35, 0.2, 0.85 }

local overlay -- { clip, bar, host }

local isSecret = BIT.IsSecret
local read = BIT.SafeCall

local function enabled()
  if BIT.IsSwitchedOn and not BIT.IsSwitchedOn("CastPrediction") then return false end
  return BIT.Settings("CastPrediction").showManaCost ~= false
end

-- The spell's mana cost as a plain number, or nil (no mana cost, or the client won't say).
local function manaCost(spellID)
  if type(BIT.SpellCostOfType) ~= "function" then return nil end
  local cost = BIT.SpellCostOfType(spellID, MANA)
  if cost and cost > 0 then return cost end
end

local function usableBar(bar)
  return type(bar) == "table" and read(bar.IsForbidden, bar) ~= true and read(bar.IsVisible, bar) == true
    and read(bar.GetObjectType, bar) == "StatusBar"
end

-- The player's mana bar, from whichever unit frame is on screen (ElvUI, DaylightUI, EllesmereUI, Blizzard).
local function playerManaBar()
  if BIT.Plate and BIT.Plate.PowerBar then return BIT.Plate.PowerBar("player") end
  local frame = _G.PlayerFrame
  local content = type(frame) == "table" and frame.PlayerFrameContent
  local main = type(content) == "table" and content.PlayerFrameContentMain
  local area = type(main) == "table" and main.ManaBarArea
  local bar = type(area) == "table" and area.ManaBar
  if usableBar(bar) then return bar end
  if usableBar(_G.PlayerFrameManaBar) then return _G.PlayerFrameManaBar end
end

local function createOverlay(parent)
  local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame
  local clip = createOverlayFrame("Frame", nil, parent or UIParent)
  clip:SetClipsChildren(true)
  local bar = createOverlayFrame("StatusBar", nil, clip)
  bar:SetStatusBarTexture(WHITE)
  bar:SetStatusBarColor(COLOR[1], COLOR[2], COLOR[3], COLOR[4])
  bar:SetReverseFill(isRetail())
  clip:Hide()
  overlay = { clip = clip, bar = bar }
end

local function syncOverlayLayer(host)
  if not overlay then return end
  local strata = read(host.GetFrameStrata, host)
  local level = read(host.GetFrameLevel, host)
  if type(strata) == "string" and strata ~= overlay.layerStrata and overlay.clip.SetFrameStrata then
    overlay.clip:SetFrameStrata(strata)
    overlay.layerStrata = strata
  end
  if type(level) == "number" and level ~= overlay.layerLevel then
    -- Unified mana bar ladder: CastPrediction ManaCost (+2/+3/+4), HealPrediction Drink (+6/+7/+8/+9).
    overlay.clip:SetFrameLevel(math.min(level + 2, 9999))
    if overlay.bar and type(overlay.bar.SetFrameLevel) == "function" then
      overlay.bar:SetFrameLevel(math.min(level + 3, 9999))
    end
    overlay.layerLevel = level
  end
end

local function applyBuild(host, inCombat, protected)
  if not (inCombat and protected) then
    overlay.clip:SetParent(host)
  end
  overlay.clip:ClearAllPoints()
  overlay.clip:SetAllPoints(host)
  overlay.layerStrata, overlay.layerLevel = nil, nil
  syncOverlayLayer(host)
  if BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.ApplyToBar) == "function" then
    BIT.UI.BarMask.ApplyToBar(overlay.bar, host, true)
  end
end

local function build(host)
  local inCombat = InCombatLockdown and InCombatLockdown()
  local protected = read(host.IsProtected, host) == true
  if overlay and overlay.host == host then
    local curParent = overlay.clip.GetParent and overlay.clip:GetParent() or nil
    if curParent == host or (inCombat and protected) then
      syncOverlayLayer(host)
      return overlay
    end
  end
  if not overlay then
    if inCombat then return nil end
    local parent = protected and UIParent or host
    createOverlay(parent)
  end
  if inCombat and protected and overlay.clip.GetParent and overlay.clip:GetParent() ~= UIParent then
    return nil
  end
  local ok = pcall(applyBuild, host, inCombat, protected)
  if not ok then return nil end
  overlay.host = host
  overlay.geoFill, overlay.geoOrient, overlay.geoHostRev, overlay.geoSegRev, overlay.geoSpan = nil, nil, nil, nil, nil
  return overlay
end

local function sabDrawsManaCost(host)
  return BIT.SABCompat ~= nil and type(BIT.SABCompat.Draws) == "function"
    and BIT.SABCompat.Draws("manaCost", "player", host) == true
end

local function hide(immediate)
  if not overlay then return end
  if not immediate and BIT.BarFX and type(BIT.BarFX.FadeOut) == "function"
    and read(overlay.clip.IsShown, overlay.clip) == true then
    BIT.BarFX.FadeOut(overlay.clip, 0.22)
    return
  end
  if BIT.BarFX and type(BIT.BarFX.CancelFade) == "function" then
    BIT.BarFX.CancelFade(overlay.clip)
  end
  overlay.clip:Hide()
end

local function applyOverlay(o, fill, orient, hostRev, segRev, spanSize, cost, topIn, botIn, wasShown)
  topIn, botIn = topIn or 0, botIn or 0
  if o.geoFill ~= fill or o.geoOrient ~= orient or o.geoHostRev ~= hostRev
    or o.geoSegRev ~= segRev or o.geoSpan ~= spanSize or o.geoTop ~= topIn or o.geoBot ~= botIn then
    o.geoFill, o.geoOrient, o.geoHostRev, o.geoSegRev, o.geoSpan = fill, orient, hostRev, segRev, spanSize
    o.geoTop, o.geoBot = topIn, botIn
    o.bar:ClearAllPoints()
    if o.bar.SetOrientation then o.bar:SetOrientation(orient) end
    if o.bar.SetReverseFill then o.bar:SetReverseFill(segRev) end
    if orient == "VERTICAL" then
      local fillEdge = hostRev and "BOTTOM" or "TOP"
      local barEdge = segRev and "TOP" or "BOTTOM"
      o.bar:SetPoint(barEdge .. "LEFT", fill, fillEdge .. "LEFT")
      o.bar:SetPoint(barEdge .. "RIGHT", fill, fillEdge .. "RIGHT")
      o.bar:SetHeight(spanSize)
    else
      local fillEdge = hostRev and "LEFT" or "RIGHT"
      local barEdge = segRev and "RIGHT" or "LEFT"
      o.bar:SetPoint("TOP" .. barEdge, fill, "TOP" .. fillEdge, 0, -topIn)
      o.bar:SetPoint("BOTTOM" .. barEdge, fill, "BOTTOM" .. fillEdge, 0, botIn)
      o.bar:SetWidth(spanSize)
    end
  end
  o.bar:SetMinMaxValues(0, UnitPowerMax("player", MANA))
  local interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
  if not wasShown then
    local imm = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate
    if imm ~= nil then o.bar:SetValue(0, imm) else o.bar:SetValue(0) end
    o.clip:Show()
  end
  if interp ~= nil then
    o.bar:SetValue(cost, interp)
  else
    o.bar:SetValue(cost)
  end
end

local function show(cost)
  local powerType = read(UnitPowerType, "player")
  if powerType ~= nil and powerType ~= MANA then return hide() end
  local host = playerManaBar()
  if not host then return hide() end
  if sabDrawsManaCost(host) then return hide(true) end
  local o = build(host)
  if not o then return hide() end
  local fill = read(host.GetStatusBarTexture, host)
  if not fill then return hide() end
  local orient = read(host.GetOrientation, host) == "VERTICAL" and "VERTICAL" or "HORIZONTAL"
  local hostRev = read(host.GetReverseFill, host) == true
  local segRev = (isRetail() ~= hostRev)
  local span = orient == "VERTICAL" and read(host.GetHeight, host) or read(host.GetWidth, host)
  local spanSize = type(span) == "number" and span > 0 and span < math.huge and span or 100
  local hostScale = read(host.GetEffectiveScale, host)
  local ownScale = read(o.bar.GetEffectiveScale, o.bar)
  if type(hostScale) == "number" and hostScale > 0 and hostScale < math.huge
    and type(ownScale) == "number" and ownScale > 0 and ownScale < math.huge then
    spanSize = spanSize * (hostScale / ownScale)
  end
  local topIn, botIn = 0, 0
  if orient ~= "VERTICAL" and BIT.UI and BIT.UI.BarMask and type(BIT.UI.BarMask.UnmaskedInset) == "function" then
    topIn, botIn = BIT.UI.BarMask.UnmaskedInset(host)
  end
  local wasFading = BIT.BarFX and type(BIT.BarFX.IsFading) == "function" and BIT.BarFX.IsFading(o.clip) or false
  local wasShown = (read(o.clip.IsShown, o.clip) == true) and not wasFading
  if BIT.BarFX and type(BIT.BarFX.CancelFade) == "function" then BIT.BarFX.CancelFade(o.clip) end
  local ok = pcall(applyOverlay, o, fill, orient, hostRev, segRev, spanSize, cost, topIn, botIn, wasShown)
  if ok then o.clip:Show() else hide(true) end
end

-- The spell on the cast bar, when the event's own spell id is withheld.
local function castingSpellID()
  if type(UnitCastingInfo) ~= "function" then return end
  local ok, _, _, _, _, _, _, _, _, spellID = pcall(UnitCastingInfo, "player")
  if ok and type(spellID) == "number" and not isSecret(spellID) then return spellID end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
for _, event in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_CHANNEL_START" }) do
  frame:RegisterUnitEvent(event, "player")
end
local shownCast -- the cast GUID the segment is shown for, when the client gives a readable one

frame:SetScript("OnEvent", function(_, event, _, castGUID, spellID)
  if event == "PLAYER_LOGIN" then
    BIT.Settings("CastPrediction", { showManaCost = true }) -- the option's default, before the settings tab reads it
    if not overlay and not (InCombatLockdown and InCombatLockdown()) then
      createOverlay(UIParent)
    end
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then
    if not (InCombatLockdown and InCombatLockdown()) then
      local host = playerManaBar()
      if host then build(host) elseif not overlay then createOverlay(UIParent) end
    end
    shownCast = nil
    return hide(true)
  end
  if type(castGUID) ~= "string" or isSecret(castGUID) then castGUID = nil end
  if event ~= "UNIT_SPELLCAST_START" then
    -- Pressing another spell during a cast fires FAILED (and an instant one SUCCEEDED) with its own cast GUID
    -- while the first cast goes on: only the end of the cast that is shown hides the segment.
    if shownCast and castGUID and castGUID ~= shownCast
      and (event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_FAILED"
        or event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_SUCCEEDED") then return end
    if event == "UNIT_SPELLCAST_FAILED" and not castGUID and type(UnitCastingInfo) == "function" then
      local ok, name = pcall(UnitCastingInfo, "player")
      if ok and name ~= nil then return end
    end
    shownCast = nil
    return hide()
  end
  if sabDrawsManaCost() then
    shownCast = nil
    return hide(true)
  end
  shownCast = castGUID
  if not enabled() then return hide(true) end
  if type(spellID) ~= "number" or isSecret(spellID) then spellID = castingSpellID() end
  local cost = spellID and manaCost(spellID)
  if cost then show(cost) else hide() end
end)

if BIT.SABCompat and type(BIT.SABCompat.OnChange) == "function" then
  BIT.SABCompat.OnChange(function()
    if sabDrawsManaCost() then
      shownCast = nil
      hide(true)
    elseif enabled() then
      local spellID = castingSpellID()
      local cost = spellID and manaCost(spellID)
      if cost then show(cost) end
    end
  end)
end
