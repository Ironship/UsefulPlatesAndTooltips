-- UsefulPlatesAndTooltips module ShieldsInfo: the remaining absorb of a unit, as the client reports it
-- (UnitGetTotalAbsorbs), shown as an overlay on the unit's own health bar -- the player, the
-- target, the party (classic and compact party/raid frames) and every accessible nameplate.
-- There is no floating HUD: the shield dots beside the character are retired, and the
-- legacy hud/numbers/scale/mirror/preview/locked/x/y keys in saved settings are ignored
-- (never read, never cleaned).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- The absorb value the client returns is a secret in combat: it must never be compared,
-- added, formatted into a string of its own, stored in a table key or saved. Presence is
-- all Lua may learn (via type(), which cannot reveal a value); a reading that is present
-- flows raw into the native display calls only: StatusBar:SetMinMaxValues and
-- StatusBar:SetValue. Health and absorbs are never saved anywhere.
--
-- The overlay fill is the shared absorb colour (BIT.Style role "absorb") over a fill
-- texture the settings choose: the native Blizzard WHITE8X8 ("flat") or one of the
-- module's own textures. The settings sample paints the very same look from its own
-- fixed numbers; no game reading ever reaches it. The /upt tab shows that look live on a
-- mock bar (preview on the left, tabbed settings on the right, as in DoTInfo and
-- SpellDamageInfo), so the fill, its opacity and the absorb colour can be picked while the
-- same painter runs on the live overlays.

local _, BIT = ...
local M = BIT.Module("ShieldsInfo")

local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8" -- the native Blizzard fill (the shared style paints it)
local UPDATE_INTERVAL = 0.2
-- Unit events are registered unfiltered because RegisterUnitEvent takes at most two unit
-- tokens; onEvent checks each event's unit against this set.
local WATCHED_UNITS = {
  player = true, target = true, focus = true, targettarget = true,
  party1 = true, party2 = true, party3 = true, party4 = true,
}
for i = 1, 40 do WATCHED_UNITS["raid" .. i] = true end
for i = 1, 5 do WATCHED_UNITS["arena" .. i] = true end

local DEFAULTS = {
  player = true,      -- the player frame
  target = true,      -- the target frame
  focus = true,       -- the focus frame
  targettarget = true, -- the target-of-target frame (segment only, no number)
  party = true,       -- classic and compact party frames (Blizzard's own absorb bar is muted while enabled)
  raid = true,        -- compact raid frames (Blizzard's own absorb bar is muted while enabled)
  nameplates = true,  -- every accessible nameplate
  overlayAlpha = 0.5, -- Juicy: half-opacity stripes, opposite to DoT damage
  showNumber = true,        -- the remaining absorb as a number on the player, target and focus bars
  numberPosition = "center", -- where on the bar: "left", "center" or "right" (center clears TargetFrame HP %)
  numberSize = 10,          -- its font size
  fillTexture = "stripes", -- the fill art the overlay wears (FILL_TEXTURES below)
}
-- Retired keys (hud, numbers, scale, mirror, preview, locked, x, y) are not
-- defaults anymore: BIT.Settings leaves saved values untouched, and this
-- module never reads them, so an old profile loads without a crash or a wipe.

-- The fill art the overlay may wear, in the order the settings offer it. "flat" is the
-- native Blizzard fill the shared style paints; the rest are plain textures (the stripes
-- tile, REPEAT, so their pattern keeps its size on a bar of any width). A saved id that
-- is not on this list reads as "flat": nothing here ever rejects a write with an error.
local TEXTURE_DIR = "Interface\\AddOns\\UsefulPlatesAndTooltips\\Modules\\ShieldsInfo\\Textures\\"
local FILL_TEXTURES = {
  { id = "flat", label = "Flat", hint = "The native Blizzard fill: just the shared absorb colour.",
    path = WHITE },
  { id = "smooth", label = "Health bar", hint = "The game's own health bar texture.",
    path = "Interface\\TargetingFrame\\UI-StatusBar" },
  { id = "raid", label = "Raid bar", hint = "The raid frames' health bar texture.",
    path = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
  { id = "stripes", label = "Stripes", hint = "Backslash stripes, opposite to DoT damage, that keep their size on any bar.",
    path = TEXTURE_DIR .. "Stripes.tga", tiled = true },
  { id = "shield_aura", label = "Shield aura", hint = "The module's own shield aura art.",
    path = TEXTURE_DIR .. "shield_aura.tga" },
  { id = "shield_aura_mirrored", label = "Mirrored aura",
    hint = "The shield aura art, mirrored.",
    path = TEXTURE_DIR .. "shield_aura_mirrored.tga" },
}
-- Groups for the drop-down, and every texture of the shared catalog (Core/Looks.lua) as a fill too. A status bar's fill
-- cannot fade in by gradient, so DoTInfo's gradient entry stays out.
do
  local groups = { flat = "Basic", smooth = "Blizzard", raid = "Blizzard", stripes = "Patterns",
    shield_aura = "Shield art", shield_aura_mirrored = "Shield art" }
  for i = 1, #FILL_TEXTURES do FILL_TEXTURES[i].group = groups[FILL_TEXTURES[i].id] end
  if BIT.Looks then
    FILL_TEXTURES.kind, FILL_TEXTURES.noGradient = "texture", true
    BIT.Looks.Merge(FILL_TEXTURES)
  end
end

-- The style presets under the settings: they write only the fill art and its translucency
-- (plain style numbers), never the frame switches, so a preset cannot turn a frame off.
local PRESETS = {
  { label = "Minimal", values = { fillTexture = "flat", overlayAlpha = 0.35 } },
  { label = "Classic", values = { fillTexture = "smooth", overlayAlpha = 0.6 } },
  { label = "Juicy", values = { fillTexture = "stripes", overlayAlpha = 0.5 } },
}

local settings

-- A secret value is one the client marks with issecretvalue: every comparison or table
-- index on it raises. Asked inside a pcall (as in ResourceDing/Core.lua:179-184), so a
-- client whose own check raises reads as "not secret" here, never as an error out of a
-- handler.
local isSecret = BIT.IsSecret

-- The client's answer, or nil when the API is missing, errors, or has nothing to say.
-- A secret value is a value: it is returned untouched.
local function readAbsorb(unit)
  if type(UnitGetTotalAbsorbs) ~= "function" then return nil end
  local ok, v = pcall(UnitGetTotalAbsorbs, unit)
  if not ok then return nil end
  return v
end

local ask = BIT.TryCall
local plainAsk = BIT.SafeCall

---------------------------------------------------------------------------------------------
-- Overlays on the Blizzard unit frames
---------------------------------------------------------------------------------------------

-- healthBar -> { bar = StatusBar, unit = unit, plate = bool, party = bool, current = bool }
local overlays = setmetatable({}, { __mode = "k" })
local pendingSmooth = {}

local function setBarValue(bar, value, immediate)
  if BIT.SetSmoothBarValue then
    BIT.SetSmoothBarValue(bar, value, immediate)
  else
    bar:SetValue(value)
  end
end

local function hasNativeSmooth()
  return BIT.HasSmoothBarInterpolation and BIT.HasSmoothBarInterpolation() or false
end

-- Hide runs from the event handlers too, where the client refuses work on a protected
-- frame in combat: wrapped, so a refusal never takes a handler down (the tick hides the
-- overlay at the next pass anyway). Skip calling Hide (and creating closures) when already hidden.
local function hideOverlay(overlay)
  if not overlay then return end
  if overlay.healthBar then pendingSmooth[overlay.healthBar] = nil end
  if not overlay.shown then return end
  overlay.shown = false
  pcall(setBarValue, overlay.bar, 0, true)
  pcall(overlay.bar.Hide, overlay.bar)
end

-- The unit's health bar the module may draw on, or nil.
local usableBar = BIT.UsableFrame

---------------------------------------------------------------------------------------------
-- The shared absorb look: the chosen fill texture in the shared absorb
-- colour/opacity. Styling only: the bars' raw values and every saved setting
-- stay untouched, so a style write (even while the settings are closed) never
-- disturbs gameplay data. Secret-safe by construction: Resolve/Apply never
-- read the absorb.
---------------------------------------------------------------------------------------------
-- Paints one overlay bar in the shared absorb look. The shield translucency
-- multiplies on top of the shared style: only the absorb fill turns more
-- transparent, never the underlying unit bar and never any text. Styling only:
-- every value here is a style number, never the absorb.
local ALPHA_MIN, ALPHA_MAX = 0.2, 1.0

local function clampAlpha(v)
  if type(v) ~= "number" or v ~= v then return 1.0 end
  if v < ALPHA_MIN then return ALPHA_MIN end
  if v > ALPHA_MAX then return ALPHA_MAX end
  return v
end

-- The settings the look and the sample read: the live table while the module runs, the
-- saved one otherwise, so the OFF-page sample shows the player's own choices. Reading
-- only: a missing table falls back to the defaults above, nothing is ever written here.
local function currentSettings()
  if settings then return settings end
  if type(BIT.Settings) == "function" then
    local ok, s = pcall(BIT.Settings, "ShieldsInfo", DEFAULTS)
    if ok and type(s) == "table" then return s end
  end
  return DEFAULTS
end

local function overlayAlpha()
  return clampAlpha(currentSettings().overlayAlpha)
end

-- The chosen fill art (FILL_TEXTURES), or "flat" for anything unknown. A saved id the
-- client would refuse to compare (a secret can never be written there, but a comparison
-- that raises must still not escape a paint) reads as "flat" too.
local function findFillEntry(id)
  for i = 1, #FILL_TEXTURES do
    if FILL_TEXTURES[i].id == id then return FILL_TEXTURES[i] end
  end
end

local function chosenFill()
  local id = currentSettings().fillTexture
  if type(id) == "string" and id:sub(1, 4) == "lsm:" and BIT.Looks then
    return BIT.Looks.Texture(id)
  end
  if type(id) == "string" then
    local ok, entry = pcall(findFillEntry, id)
    if ok and type(entry) == "table" then return entry end
  end
  return FILL_TEXTURES[1]
end

local function setBarFill(bar, entry)
  bar:SetStatusBarTexture(entry.path)
  local tex = ask(bar.GetStatusBarTexture, bar)
  if tex ~= nil and (type(tex) == "table" or type(tex) == "userdata") then
    if entry.tiled then
      tex:SetTexture(entry.path, "REPEAT", "REPEAT")
      tex:SetHorizTile(true)
      tex:SetVertTile(true)
    else
      tex:SetHorizTile(false)
      tex:SetVertTile(false)
    end
  end
end

local function setBarColor(bar, style, entry)
  local colors = style.colors
  local c = type(colors) == "table" and (colors.absorb or colors.text) or nil
  if type(c) == "table" then
    local base = type(c[4]) == "number" and c[4] or 1
    local op = type(style.opacity) == "number" and style.opacity or 1
    if entry.raw then
      bar:SetStatusBarColor(1, 1, 1, base * op * overlayAlpha())
    else
      bar:SetStatusBarColor(c[1], c[2], c[3], base * op * overlayAlpha())
    end
  end
end

local function setBarTextureFallback(bar, path)
  bar:SetStatusBarTexture(path)
end

-- Paints one overlay bar in the shared absorb look. The shield translucency
-- multiplies on top of the shared style: only the absorb fill turns more
-- transparent, never the underlying unit bar and never any text. Styling only:
-- every value here is a style number, never the absorb.
local function paintShield(bar, style, entry)
  entry = entry or chosenFill()
  pcall(setBarFill, bar, entry)
  pcall(setBarColor, bar, style, entry)
  if BIT.UI and BIT.UI.BarMask then pcall(BIT.UI.BarMask.Refresh, bar) end
end

local function styleOverlay(bar, cachedStyle, cachedEntry)
  local style = cachedStyle
  if not style and type(BIT.Style) == "table" then
    local ok, resolved = pcall(BIT.Style.Resolve, "ShieldsInfo")
    if ok and type(resolved) == "table" then style = resolved end
  end
  local entry = cachedEntry or chosenFill()
  if type(style) == "table" then
    pcall(BIT.Style.ApplyBar, bar, style, "absorb")
    paintShield(bar, style, entry)
    return
  end
  pcall(setBarTextureFallback, bar, entry.path)
  if BIT.UI and BIT.UI.BarMask then pcall(BIT.UI.BarMask.Refresh, bar) end
end

-- Applies the resolved appearance style (font, outline, text color, opacity) and saved numberSize to an absorb label.
-- Touches styling only, never the text value, so it is safe to run during style callbacks even in combat.
local function styleNumber(text, cachedStyle)
  if type(text) ~= "table" then return end
  local s = settings or DEFAULTS
  local size = tonumber(s.numberSize) or DEFAULTS.numberSize
  if size ~= size or size < 8 then size = 8 elseif size > 18 then size = 18 end
  local style = cachedStyle
  if not style and type(BIT.Style) == "table" and type(BIT.Style.Resolve) == "function" then
    local okStyle, resolved = pcall(BIT.Style.Resolve, "ShieldsInfo")
    if okStyle and type(resolved) == "table" then style = resolved end
  end
  local font = (style and type(style.font) == "string" and style.font ~= "" and style.font)
    or (type(GameFontHighlightSmall) == "table" and GameFontHighlightSmall:GetFont())
    or "Fonts\\FRIZQT__.TTF"
  local flags = style and style.outline or "OUTLINE"
  if flags == "NONE" then flags = "" end
  local tc = style and type(style.colors) == "table" and style.colors.text or { 1, 1, 1, 1 }
  local op = (style and type(style.opacity) == "number") and style.opacity or 1
  text:SetFont(font, size, flags)
  text:SetTextColor(tc[1], tc[2], tc[3], (tc[4] or 1) * op)
end

-- Style writes restyle the live overlays even while the settings are closed. Resolve style & fill ONCE.
local styleRev = 0
local function restyleOverlays()
  styleRev = styleRev + 1
  local style
  if type(BIT.Style) == "table" and type(BIT.Style.Resolve) == "function" then
    local okStyle, resolved = pcall(BIT.Style.Resolve, "ShieldsInfo")
    if okStyle and type(resolved) == "table" then style = resolved end
  end
  local entry = chosenFill()
  for _, o in pairs(overlays) do
    if type(o) == "table" and type(o.bar) == "table" then
      styleOverlay(o.bar, style, entry)
      if type(o.number) == "table" then
        o.numStyleRev = nil
        pcall(styleNumber, o.number, style)
      end
    end
  end
end

local function onStyleChanged()
  pcall(restyleOverlays)
end

local function plateHostFor(plate, healthBar)
  if type(plate) ~= "table" then return healthBar end
  if BIT.Plate and type(BIT.Plate.TargetDisplayHost) == "function" and plate == BIT.Plate.TargetDisplayHost() then
    return plate
  end
  local host = BIT.Plate and type(BIT.Plate.WidgetHost) == "function" and BIT.Plate.WidgetHost(plate) or plate
  if usableBar(host) then return host end
  return healthBar
end

-- The overlay StatusBar on a health bar, created once and reused; nil when the bar is
-- protected or the client would not accept a child. Nameplate overlays are parented to the
-- plate's widget host (not the native StatusBar) so they stay visible and remain creatable
-- on plates in combat, matching HealPrediction.
local function overlayFor(healthBar, plate)
  if type(healthBar) ~= "table" then return nil end
  if not usableBar(healthBar) then return nil end
  local isPlate = type(plate) == "table"
  local parent = isPlate and plateHostFor(plate, healthBar) or healthBar
  local o = overlays[healthBar]
  if o then
    if isPlate then
      o.plate = true
      if o.parent ~= parent then
        pcall(o.bar.SetParent, o.bar, parent)
        o.parent = parent
        o.barLevel, o.barStrata, o.edgeMode = nil, nil, nil
      end
    end
    return o
  end
  if not isPlate and ask(InCombatLockdown) == true and ask(healthBar.IsProtected, healthBar) == true then return nil end
  local ok, bar = pcall(function()
    local createOverlayFrame = BIT.CreateOverlayFrame or CreateFrame
    local b = createOverlayFrame("StatusBar", nil, parent)
    b:SetAllPoints(healthBar)
    b:SetMinMaxValues(0, 1)
    b:SetValue(0)
    local level = ask(healthBar.GetFrameLevel, healthBar)
    -- type() cannot reveal a combat-secret number, so ask isSecret explicitly before + 1.
    if isSecret(level) or type(level) ~= "number" or level ~= level then level = 0 end
    b:SetFrameLevel(level + 1)
    styleOverlay(b)
    -- The frame's own HealthBarMask keeps the fill inside the visible bar.
    if BIT.UI and BIT.UI.BarMask then BIT.UI.BarMask.ApplyToBar(b, healthBar, true) end
    BIT.OwnOverlays = BIT.OwnOverlays or setmetatable({}, { __mode = "k" })
    BIT.OwnOverlays[b] = true
    b:Hide()
    return b
  end)
  if not ok or type(bar) ~= "table" then return nil end
  o = { bar = bar, parent = parent, healthBar = healthBar, unit = nil, plate = isPlate, party = false, current = false, edge = false, shown = false }
  overlays[healthBar] = o
  return o
end

-- The remaining absorb as a number (idea from Shield Aura Forever, MIT): the value goes straight from the
-- client into the font string, so it also shows in combat, where it is secret. Lua never reads, compares or
-- formats it itself. Only on the big frames: a party, raid or nameplate bar has no room for it.
local NUMBER_UNITS = { player = true, target = true, focus = true }

local function applyNumber(holder, bar, anchor, value)
  local text = holder.number
  if not text then
    text = bar:CreateFontString(nil, "OVERLAY")
    holder.number = text
  end
  local s = settings or DEFAULTS
  local pos, size = s.numberPosition, s.numberSize
  if holder.numStyleRev ~= styleRev or holder.numSize ~= size then
    styleNumber(text)
    holder.numStyleRev, holder.numSize = styleRev, size
  end
  if holder.numAnchor ~= anchor or holder.numPos ~= pos then
    text:ClearAllPoints()
    -- Against the health bar, not the overlay: next to a DoT marker the overlay is only a thin edge.
    if pos == "left" then text:SetPoint("LEFT", anchor, "LEFT", 3, 0)
    elseif pos == "center" then text:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    else text:SetPoint("RIGHT", anchor, "RIGHT", -3, 0) end
    holder.numAnchor, holder.numPos = anchor, pos
  end
  if C_StringUtil and type(C_StringUtil.TruncateWhenZero) == "function" then
    text:SetText(C_StringUtil.TruncateWhenZero(value))
  else
    text:SetFormattedText("%.0f", value)
  end
  if not holder.numShown then
    text:Show()
    holder.numShown = true
  end
end

local function paintNumber(holder, bar, anchor, value, wanted)
  if not wanted then
    if holder.number and holder.numShown ~= false then
      holder.numShown = false
      pcall(holder.number.Hide, holder.number)
    end
    return
  end
  pcall(applyNumber, holder, bar, anchor, value)
end

-- A DoT marker already paints the fill. The shield then keeps a thin edge along the top
-- so both stay readable. With no DoT marker the overlay covers the bar, as before.
local function applyOverlayMode(o, edge, vertical)
  edge = edge and true or false
  local mode = edge and (vertical and "edgeV" or "edgeH") or "full"
  if o.edgeMode == mode then return end
  local bar = o.bar
  local healthBar = o.healthBar or (type(bar.GetParent) == "function" and bar:GetParent() or nil)
  if type(healthBar) ~= "table" then return end
  bar:ClearAllPoints()
  if mode == "edgeV" then
    bar:SetPoint("TOPRIGHT", healthBar, "TOPRIGHT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", healthBar, "BOTTOMRIGHT", 0, 0)
    bar:SetWidth(BIT.Plate and BIT.Plate.SHIELD_EDGE or 4)
  elseif mode == "edgeH" then
    bar:SetPoint("TOPLEFT", healthBar, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", healthBar, "TOPRIGHT", 0, 0)
    bar:SetHeight(BIT.Plate and BIT.Plate.SHIELD_EDGE or 4)
  else
    bar:SetAllPoints(healthBar)
  end
  -- The thin edge sits on the frame's border art; only the full overlay takes the mask.
  if BIT.UI and BIT.UI.BarMask then BIT.UI.BarMask.ApplyToBar(bar, healthBar, mode == "full") end
  o.edge = edge
  o.edgeMode = mode
end

-- One unit's remaining absorb on one health bar. Raw values go to the native setters only;
-- a missing reading hides the overlay, never invents a value, and an overlay is
-- only ever created when there is a value to show. Presence is all Lua may learn:
-- type() cannot reveal a combat-secret value, so a secret absorb (or health pool)
-- flows on without one Lua comparison; only a proven-plain reading may be
-- compared, and a depleted plain shield hides like any missing one.
local function syncBarLayer(o, healthBar, isPlate, edge)
  local level = ask(healthBar.GetFrameLevel, healthBar)
  if isSecret(level) or type(level) ~= "number" or level ~= level then level = 200 end
  -- On plates: sit at +1 below DoT/Cast (+5..+9) and HealPrediction (+15..+25) in full mode,
  -- or at +26 above them (and below kill icons at +28..+31) when yielding to a 4 px top edge.
  local targetLevel = math.min(level + ((isPlate and edge) and 26 or 1), 9999)
  if isPlate then
    local strata = ask(healthBar.GetFrameStrata, healthBar)
    if not isSecret(strata) and type(strata) == "string" and o.barStrata ~= strata
        and type(o.bar.SetFrameStrata) == "function" then
      pcall(o.bar.SetFrameStrata, o.bar, strata)
      o.barStrata = strata
    end
  end
  if o.barLevel ~= targetLevel and type(o.bar.SetFrameLevel) == "function" then
    pcall(o.bar.SetFrameLevel, o.bar, targetLevel)
    o.barLevel = targetLevel
  end
end

local DIR_CACHE_TTL = 1.0

local function applyBar(o, unit, healthBar, absorb, maxHealth, plate)
  -- EUI can change fill direction on the same bar when its profile changes; cache for 1s or until styleRev changes.
  local now = GetTime()
  local orientation, reverse
  if o.dirCheckedAt and o.dirStyleRev == styleRev and (now - o.dirCheckedAt) < DIR_CACHE_TTL then
    orientation, reverse = o.orientation, o.reverse
  else
    orientation = ask(healthBar.GetOrientation, healthBar)
    if isSecret(orientation) or (orientation ~= "VERTICAL" and orientation ~= "HORIZONTAL") then
      orientation = "HORIZONTAL"
    end
    local rawRev = ask(healthBar.GetReverseFill, healthBar)
    if orientation == "VERTICAL" and (isSecret(rawRev) or type(rawRev) ~= "boolean") then
      reverse = true
    elseif BIT.Plate and type(BIT.Plate.FillsReversed) == "function" then
      reverse = BIT.Plate.FillsReversed(healthBar)
    else
      reverse = not isSecret(rawRev) and rawRev == true
    end
    if o.orientation ~= orientation then o.bar:SetOrientation(orientation); o.orientation = orientation end
    if o.reverse ~= reverse then o.bar:SetReverseFill(reverse); o.reverse = reverse end
    o.dirCheckedAt, o.dirStyleRev = now, styleRev
  end
  local isPlate = type(plate) == "table" or o.plate == true
  local dotOn = (isPlate or unit == "target" or unit == "focus")
    and BIT.Plate and type(BIT.Plate.DotOnUnit) == "function" and BIT.Plate.DotOnUnit(unit)
  local castOn = isPlate and BIT.Plate and type(BIT.Plate.CastOnUnit) == "function"
    and BIT.Plate.CastOnUnit(unit, plate, healthBar)
  local edge = (dotOn == true) or (castOn == true)
  o.healthBar = healthBar
  applyOverlayMode(o, edge, orientation == "VERTICAL")
  syncBarLayer(o, healthBar, isPlate, edge)
  local plateRef = type(plate) == "table" and plate or nil
  local immediate = o.snap == true or o.unit ~= unit or (plateRef ~= nil and o.plateRef ~= plateRef)
  o.bar:SetMinMaxValues(0, maxHealth)
  o.unit = unit
  o.plateRef = plateRef
  o.snap = false
  -- Show freshly appearing shields at 0 on frame 0 and glide to absorb on frame 1 so C++ interpolates visibly.
  if not o.shown and not immediate and hasNativeSmooth() then
    setBarValue(o.bar, 0, true)
    o.bar:Show()
    o.shown = true
    pendingSmooth[healthBar] = o
  else
    pendingSmooth[healthBar] = nil
    setBarValue(o.bar, absorb, immediate)
    if not o.shown then
      o.bar:Show()
      o.shown = true
    end
  end
  paintNumber(o, o.bar, healthBar, absorb, (settings or DEFAULTS).showNumber and NUMBER_UNITS[unit] or false)
end

local function updateBar(unit, healthBar, enabled, plate)
  local o = type(healthBar) == "table" and overlays[healthBar] or nil
  if not o and enabled and plate == nil and type(healthBar) == "table" and not isSecret(unit) and type(unit) == "string"
      and plainAsk(InCombatLockdown) ~= true then
    o = overlayFor(healthBar, plate)
  end
  if type(healthBar) ~= "table" or not enabled or isSecret(unit) or type(unit) ~= "string" then
    if o then o.snap = true end
    hideOverlay(o)
    return
  end
  if (unit == "target" or unit == "focus" or unit == "targettarget") and type(UnitExists) == "function"
      and plainAsk(UnitExists, unit) == false then
    if o then o.snap = true end
    hideOverlay(o)
    return
  end
  local absorb = readAbsorb(unit)
  if type(absorb) == "nil" then
    if o then
      o.unit = unit
      o.plateRef = type(plate) == "table" and plate or nil
      o.snap = false
    end
    hideOverlay(o)
    return
  end
  local plain = nil
  if not isSecret(absorb) then plain = absorb end
  if plain ~= nil and (type(plain) ~= "number" or plain <= 0) then
    if o then
      o.unit = unit
      o.plateRef = type(plate) == "table" and plate or nil
      o.snap = false
    end
    hideOverlay(o)
    return
  end
  local maxHealth = ask(UnitHealthMax, unit)
  if type(maxHealth) == "nil" then
    if o then o.snap = true end
    hideOverlay(o)
    return
  end
  if not o or (type(plate) == "table" and o.plateRef ~= plate) then
    o = overlayFor(healthBar, plate)
    if not o then return end
  end
  o.current = true
  o.lastEnabled = enabled and true or false
  if type(plate) == "table" then o.plate = true end
  local ok = pcall(applyBar, o, unit, healthBar, absorb, maxHealth, plate)
  if not ok then
    o.shown = true
    hideOverlay(o)
  end
end

-- Blizzard's native absorb bars (CompactUnitFrame totalAbsorb/totalAbsorbOverlay/overAbsorbGlow,
-- Player/Target/Focus/Party TotalAbsorbBar/TiledFillOverlay/OverAbsorbGlow, and classic
-- totalAbsorbBar/totalAbsorbBarOverlay). Muted via SetAlpha(0) (combat-safe, no Hide/Show on
-- secure frames) whenever ShieldsInfo is enabled for that Blizzard frame, and restored as soon
-- as that switch is turned off or the frame leaves the active set.
local BLIZZ_ABSORB_KEYS = {
  "TotalAbsorbBar",
  "TotalAbsorbBarOverlay",
  "totalAbsorb",
  "totalAbsorbOverlay",
  "totalAbsorbBar",
  "totalAbsorbBarOverlay",
}
local BLIZZ_GLOW_KEYS = {
  "OverAbsorbGlow",
  "overAbsorbGlow",
}

local mutedRegions = setmetatable({}, { __mode = "k" })
local mutedActive = setmetatable({}, { __mode = "k" })
local mutedGlow = setmetatable({}, { __mode = "k" })
local mutedUnit = setmetatable({}, { __mode = "k" })
local mutedOwner = setmetatable({}, { __mode = "k" })
local mutedFrames = setmetatable({}, { __mode = "k" })
local mutedFramesActive = setmetatable({}, { __mode = "k" })

local function readField(tbl, key)
  return tbl[key]
end

local function safeField(tbl, key)
  if isSecret(tbl) or type(tbl) ~= "table" then return nil end
  local ok, value = pcall(readField, tbl, key)
  if ok and not isSecret(value) then return value end
  return nil
end

local function validBlizzRegion(r)
  if isSecret(r) or type(r) ~= "table" then return false end
  if BIT.OwnOverlays and BIT.OwnOverlays[r] then return false end
  if plainAsk(r.IsForbidden, r) == true then return false end
  return type(r.SetAlpha) == "function"
end

local function muteRegion(region, isGlow, unit, owner)
  if not validBlizzRegion(region) then return end
  mutedRegions[region] = true
  mutedActive[region] = true
  mutedGlow[region] = isGlow
  if unit ~= nil then mutedUnit[region] = unit end
  mutedOwner[region] = owner
  pcall(region.SetAlpha, region, 0)
end

local function muteContainer(obj, unit, owner)
  if isSecret(obj) or type(obj) ~= "table" then return end
  for i = 1, #BLIZZ_ABSORB_KEYS do
    local r = safeField(obj, BLIZZ_ABSORB_KEYS[i])
    if r then
      muteRegion(r, false, unit, owner)
      local tiled = safeField(r, "TiledFillOverlay")
      if tiled then muteRegion(tiled, false, unit, owner) end
    end
  end
  for i = 1, #BLIZZ_GLOW_KEYS do
    local r = safeField(obj, BLIZZ_GLOW_KEYS[i])
    if r then muteRegion(r, true, unit, owner) end
  end
end

local function muteBlizzardShields(healthBar, blizzOwner, unit)
  if type(blizzOwner) ~= "table" then return end
  mutedFrames[blizzOwner] = type(healthBar) == "table" and healthBar or true
  mutedFramesActive[blizzOwner] = true
  if type(healthBar) == "table" then
    muteContainer(healthBar, unit, blizzOwner)
    local parent = ask(healthBar.GetParent, healthBar)
    if type(parent) == "table" and parent ~= blizzOwner and parent ~= _G.UIParent then
      muteContainer(parent, unit, blizzOwner)
    end
  end
  muteContainer(blizzOwner, unit, blizzOwner)
end

-- In 12.x / Forever, Blizzard keeps overAbsorbGlow shown and toggles it via SetAlphaFromBoolean,
-- so blindly restoring alpha to 1 would light up the glow on units with no overabsorb.
local function restoredGlowAlpha(region, unit)
  if type(region.SetAlphaFromBoolean) ~= "function" then return 1 end
  if type(unit) == "string" and not isSecret(unit) then
    local absorb = readAbsorb(unit)
    local health = ask(UnitHealth, unit)
    local maxHealth = ask(UnitHealthMax, unit)
    if absorb ~= nil and not isSecret(absorb) and type(absorb) == "number"
        and health ~= nil and not isSecret(health) and type(health) == "number"
        and maxHealth ~= nil and not isSecret(maxHealth) and type(maxHealth) == "number"
        and absorb > 0 and maxHealth > 0 and (health + absorb) >= maxHealth then
      return 1
    end
  end
  return 0
end

local function restoreRegion(region)
  local alpha = mutedGlow[region] and restoredGlowAlpha(region, mutedUnit[region]) or 1
  if validBlizzRegion(region) then
    pcall(region.SetAlpha, region, alpha)
  end
  mutedRegions[region] = nil
  mutedActive[region] = nil
  mutedGlow[region] = nil
  mutedUnit[region] = nil
  mutedOwner[region] = nil
end

local function unmuteBlizzardFrame(owner)
  mutedFrames[owner] = nil
  mutedFramesActive[owner] = nil
  for region, regOwner in pairs(mutedOwner) do
    if regOwner == owner then
      restoreRegion(region)
    end
  end
end

local function reclampBlizzardFrame(owner)
  local bar = mutedFrames[owner]
  if not bar then return end
  muteBlizzardShields(type(bar) == "table" and bar or nil, owner, nil)
end

local function sweepMutedBlizzardShields()
  for region in pairs(mutedRegions) do
    if not mutedActive[region] then
      restoreRegion(region)
    end
  end
  for owner in pairs(mutedFrames) do
    if not mutedFramesActive[owner] then
      mutedFrames[owner] = nil
    end
  end
end

-- The real primary layout (PlayerFrame.Content...HealthBarsContainer.HealthBar; the primary
-- frame XML nests the bar inside HealthBarsContainer, and PlayerFrameContainer is only a
-- sibling layer), then the old direct child, then the classic .HealthBar (Era/beta
-- parentKey="HealthBar"), then the legacy small key, then the global the vanilla
-- client keeps instead of a frame field.
local function playerBar()
  local pf = _G.PlayerFrame
  if BIT.Plate and BIT.Plate.UnitFrame then
    local host, bar = BIT.Plate.UnitFrame("player")
    return bar, (type(pf) == "table" and host == pf) and pf or nil
  end
  if type(pf) == "table" then
  if type(pf.PlayerFrameContent) == "table"
    and type(pf.PlayerFrameContent.PlayerFrameContentMain) == "table"
    and type(pf.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer) == "table"
    and type(pf.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer.HealthBar) == "table" then
    return pf.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer.HealthBar, pf
  end
  if type(pf.PlayerFrameContent) == "table"
    and type(pf.PlayerFrameContent.PlayerFrameContentMain) == "table"
    and type(pf.PlayerFrameContent.PlayerFrameContentMain.HealthBar) == "table" then
    return pf.PlayerFrameContent.PlayerFrameContentMain.HealthBar, pf
  end
  if type(pf.HealthBar) == "table" then return pf.HealthBar, pf end
  if type(pf.healthbar) == "table" then return pf.healthbar, pf end
  end
  if type(_G.PlayerFrameHealthBar) == "table" then
    return _G.PlayerFrameHealthBar, type(pf) == "table" and pf or nil
  end
  return nil, nil
end

-- The Forever target layout, then the classic .HealthBar (Era parentKey="HealthBar"),
-- then the legacy small key, then the global the vanilla client (no parentKey) keeps
-- instead of a frame field.
local function targetBar()
  local tf = _G.TargetFrame
  if BIT.Plate and BIT.Plate.UnitFrame then
    local host, bar = BIT.Plate.UnitFrame("target")
    return bar, (type(tf) == "table" and host == tf) and tf or nil
  end
  if type(tf) == "table" then
  if type(tf.TargetFrameContent) == "table"
    and type(tf.TargetFrameContent.TargetFrameContentMain) == "table"
    and type(tf.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer) == "table"
    and type(tf.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar) == "table" then
    return tf.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar, tf
  end

  if type(tf.HealthBar) == "table" then return tf.HealthBar, tf end
  if type(tf.healthbar) == "table" then return tf.healthbar, tf end
  end
  if type(_G.TargetFrameHealthBar) == "table" then
    return _G.TargetFrameHealthBar, type(tf) == "table" and tf or nil
  end
  return nil, nil
end

local function focusBar()
  local ff = _G.FocusFrame
  if BIT.Plate and BIT.Plate.UnitFrame then
    local host, bar = BIT.Plate.UnitFrame("focus")
    return bar, (type(ff) == "table" and host == ff) and ff or nil
  end
  return _G.FocusFrameHealthBar, type(ff) == "table" and ff or nil
end

local function targetTargetBar()
  local frame = _G.TargetFrameToT or (type(_G.TargetFrame) == "table" and _G.TargetFrame.totFrame)
  if BIT.Plate and BIT.Plate.UnitFrame then
    local host, bar = BIT.Plate.UnitFrame("targettarget")
    return bar, (type(frame) == "table" and host == frame) and frame or nil
  end
  if type(frame) == "table" then
    local bar = frame.HealthBar or frame.healthbar or frame.healthBar
    if type(bar) == "table" then return bar, frame end
  end
  if type(_G.TargetFrameToTHealthBar) == "table" then
    return _G.TargetFrameToTHealthBar, type(frame) == "table" and frame or nil
  end
  return nil, nil
end

-- Retail nests its party bar inside HealthBarContainer. Older clients expose
-- the bar directly, with several casings: the real
-- classic frames (Classic/PartyFrameTemplates.xml parentKey="HealthBar" on era and
-- beta) and the era pool members carry .HealthBar, the compact frames .healthBar.
local function partyBar(frame)
  if type(frame) ~= "table" then return nil end
  if type(frame.HealthBarContainer) == "table"
    and type(frame.HealthBarContainer.HealthBar) == "table" then
    return frame.HealthBarContainer.HealthBar
  end
  local bar = frame.HealthBar
  if type(bar) ~= "table" then bar = frame.healthBar end
  if type(bar) ~= "table" then bar = frame.healthbar end
  if type(bar) == "table" then return bar end
  return nil
end

-- The members of an era FramePool live in poolFrames below (pairs over the
-- hash activeObjects, frames as keys or values); this EnumerateActive-first
-- ipairs variant is retired.
-- One frame's health bar whichever key the client used: compact frames carry the small
-- .healthBar, classic templates the big parentKey .HealthBar.
local function partyBarOf(f)
  if type(f) ~= "table" then return nil end
  if type(f.HealthBarContainer) == "table"
    and type(f.HealthBarContainer.HealthBar) == "table" then
    return f.HealthBarContainer.HealthBar
  end
  if type(f.healthBar) == "table" then return f.healthBar end
  if type(f.HealthBar) == "table" then return f.HealthBar end
  if type(f.healthbar) == "table" then return f.healthbar end
  return nil
end

-- Compact frames can display a party member's vehicle instead of that member.
-- A present but hidden displayed token cannot safely fall back to a different unit.
local function memberUnit(frame)
  local unit = frame.displayedUnit
  if type(unit) == "nil" then unit = frame.unit end
  if not isSecret(unit) and type(unit) == "string" then return unit end
end

local partyPool, partyPoolUsed = {}, 0
local partyBarsDirty = true
local function pushPartyEntry(bars, unit, bar, owner)
  partyPoolUsed = partyPoolUsed + 1
  local entry = partyPool[partyPoolUsed]
  if not entry then
    entry = {}
    partyPool[partyPoolUsed] = entry
  end
  entry.unit, entry.bar, entry.kind, entry.owner = unit, bar, nil, owner
  bars[#bars + 1] = entry
end

-- One member frame into the bars list when it carries a unit and a health bar.
local function collectMember(f, bars)
  if type(f) == "table" then
    local unit = memberUnit(f)
    local bar = partyBarOf(f)
    if unit and bar then pushPartyEntry(bars, unit, bar, f) end
  end
end

-- Every frame a pool reports: EnumerateActive when it exists (Era Pools.lua iterates
-- pairs over the hash activeObjects, frame -> dummy), otherwise the activeObjects
-- table itself -- an array of frames in fixtures, a hash of frame -> dummy on the
-- client -- so pairs, never ipairs, and frames may be keys or values.
local function callEnumerateActive(pool)
  return pool:EnumerateActive()
end

local function poolFrames(pool, bars)
  if type(pool) ~= "table" then return end
  if type(pool.EnumerateActive) == "function" then
    local ok, iter, state, seed = pcall(callEnumerateActive, pool)
    if ok and type(iter) == "function" then
      local guard = 0
      for f in iter, state, seed do
        guard = guard + 1
        if guard > 400 then break end
        collectMember(f, bars)
      end
      return
    end
  end
  local objects = type(pool.activeObjects) == "table" and pool.activeObjects or pool
  for k, v in pairs(objects) do
    if type(v) == "table" and not isSecret(v.unit) and type(v.unit) == "string" then
      collectMember(v, bars)
    elseif type(k) == "table" and not isSecret(k.unit) and type(k.unit) == "string" then
      collectMember(k, bars)
    end
  end
  if type(pool.flowFrames) == "table" then
    for _, f in pairs(pool.flowFrames) do collectMember(f, bars) end
  end
end

-- The raid-style party view the classic tick used to miss: CompactPartyFrame's members
-- and CompactRaidFrameContainer's members (memberUnitFrames or EnumerateActive). The
-- compact hooks update the same frames between ticks; this is the plan B when a hook
-- never fired or a frame refreshed past them.
local compactFrames = setmetatable({}, { __mode = "k" })
local function compactGroup(frame)
  if isSecret(frame) or type(frame) ~= "table" or isSecret(frame.unit) or type(frame.unit) ~= "string" then return false end
  if plainAsk(frame.IsForbidden, frame) == true then return false end
  if plainAsk(frame.IsVisible, frame) == false then return false end
  return frame.unit == "player" or frame.unit:match("^party%d+$") or frame.unit:match("^raid%d+$") or frame.unit:match("^arena%d+$")
end

local function groupEnabled(unit, kind)
  if type(unit) ~= "string" then return false end
  if kind == "raid" or (kind == nil and unit:match("^raid%d+$")) then return settings and settings.raid end
  return settings and settings.party
end

local function compactBars(bars)
  -- Frames learned from Blizzard's hooks may belong to a nested raid pool or arena UI.
  for frame in pairs(compactFrames) do
    if compactGroup(frame) then collectMember(frame, bars) end
  end
  local cpf = _G.CompactPartyFrame
  if type(cpf) == "table" and type(cpf.memberUnitFrames) == "table" then
    for _, f in pairs(cpf.memberUnitFrames) do
      collectMember(f, bars)
    end
  end
  for i = 1, 5 do
    local f = _G["CompactPartyFrameMember" .. i]
    if type(f) == "table" and plainAsk(f.IsVisible, f) ~= false then
      collectMember(f, bars)
    end
  end
  local crc = _G.CompactRaidFrameContainer
  if type(crc) == "table" then
    if type(crc.memberUnitFrames) == "table" then
      for _, f in pairs(crc.memberUnitFrames) do
        collectMember(f, bars)
      end
    end
    poolFrames(crc, bars)
  end
  if type(_G.CompactRaidFrame1) == "table" then
    for i = 1, 40 do
      local f = _G["CompactRaidFrame" .. i]
      if type(f) == "table" and plainAsk(f.IsVisible, f) ~= false then
        collectMember(f, bars)
      end
    end
  end
  for g = 1, 8 do
    if type(_G["CompactRaidGroup" .. g]) == "table" or type(_G["CompactRaidGroup" .. g .. "Member1"]) == "table" then
      for i = 1, 5 do
        local f = _G["CompactRaidGroup" .. g .. "Member" .. i]
        if type(f) == "table" and plainAsk(f.IsVisible, f) ~= false then
          collectMember(f, bars)
        end
      end
    end
  end
end

-- The classic party frames, the compact pool of the modern party frame, and the
-- raid-style compact members: the same units, whichever representation the player
-- uses. A lone PartyMemberFrameNHealthBar global (the frame object itself gone)
-- still draws. One bar is listed once no matter how many owners report it.
local partyBarsScratch, partyOutScratch, partyDedupScratch = {}, {}, {}
local plateOutScratch, plateSeenScratch = {}, {}
local platePool, platePoolUsed = {}, 0
local clearArray = BIT.ClearArray or function(t)
  for i = #t, 1, -1 do t[i] = nil end
end
local clearMap = BIT.ClearMap or function(t)
  for k in pairs(t) do t[k] = nil end
end

local function blizzardPlateOwner(plate, bar)
  local uf = type(plate) == "table" and safeField(plate, "UnitFrame") or nil
  if type(uf) ~= "table" then return nil end
  if bar == safeField(uf, "healthBar") or bar == safeField(uf, "HealthBar") then return uf end
  local container = safeField(uf, "HealthBarsContainer")
  if type(container) == "table"
      and (bar == safeField(container, "healthBar") or bar == safeField(container, "HealthBar")) then
    return uf
  end
  return nil
end

local function pushPlateEntry(out, unit, bar, plate)
  platePoolUsed = platePoolUsed + 1
  local entry = platePool[platePoolUsed]
  if not entry then
    entry = {}
    platePool[platePoolUsed] = entry
  end
  entry.unit, entry.bar, entry.plate, entry.owner = unit, bar, plate, blizzardPlateOwner(plate, bar)
  out[#out + 1] = entry
end

local function partyBars(useCached)
  if useCached and not partyBarsDirty then return partyOutScratch end
  partyBarsDirty = false
  partyPoolUsed = 0
  clearArray(partyBarsScratch)
  clearArray(partyOutScratch)
  clearMap(partyDedupScratch)
  local bars = partyBarsScratch
  for i = 1, 4 do
    local name = "PartyMemberFrame" .. i
    local frame = _G[name]
    local bar = partyBar(frame)
    if type(bar) ~= "table" then
      local g = _G[name .. "HealthBar"]
      if type(g) == "table" then bar = g end
    end
    if type(bar) == "table" then
      pushPartyEntry(bars, "party" .. i, bar, type(frame) == "table" and frame or nil)
    end
  end
  local pf = _G.PartyFrame
  if type(pf) == "table" then
    poolFrames(pf.PartyMemberFramePool, bars)
    for i = 1, 4 do
      local m = pf["MemberFrame" .. i]
      if type(m) == "table" and plainAsk(m.IsVisible, m) ~= false then collectMember(m, bars) end
    end
  end
  compactBars(bars)
  if BIT.Plate and BIT.Plate.CollectGroupFrames then
    BIT.Plate.CollectGroupFrames(bars)
  end
  local seen, out = partyDedupScratch, partyOutScratch
  for _, b in ipairs(bars) do
    if not seen[b.bar] then
      seen[b.bar] = true
      out[#out + 1] = b
    end
  end
  return out
end

local function nameplateHealthBar(plate, unit)
  if type(BIT.Plate) == "table" and type(BIT.Plate.HealthBar) == "function" then
    return BIT.Plate.HealthBar(plate, unit)
  end
  local uf = plate.UnitFrame
  if type(uf) ~= "table" then return nil end
  local bar = uf.healthBar
  if type(bar) ~= "table" and type(uf.HealthBarsContainer) == "table" then
    bar = uf.HealthBarsContainer.healthBar
  end
  return bar
end

-- Every nameplate the client hands out, with its health bar; protected plates are skipped.
local function nameplateBars()
  local out, seenBars = plateOutScratch, plateSeenScratch
  platePoolUsed = 0
  clearArray(out)
  clearMap(seenBars)
  if type(C_NamePlate) ~= "table" then return out end
  local visible = BIT.Plate and BIT.Plate.VisibleUnits or nil
  if visible and type(C_NamePlate.GetNamePlateForUnit) == "function" then
    for unit in pairs(visible) do
      if type(UnitExists) ~= "function" or plainAsk(UnitExists, unit) == true then
        local plate = ask(C_NamePlate.GetNamePlateForUnit, unit)
        if usableBar(plate) then
          local bar = nameplateHealthBar(plate, unit)
          if type(bar) == "table" and not seenBars[bar] then
            seenBars[bar] = true
            pushPlateEntry(out, unit, bar, plate)
          end
        end
      end
    end
  elseif type(C_NamePlate.GetNamePlates) == "function" then
    local ok, list = pcall(C_NamePlate.GetNamePlates)
    if ok and type(list) == "table" then
      for _, plate in ipairs(list) do
        if usableBar(plate) then
          local unit = plate.namePlateUnitToken
          if isSecret(unit) or type(unit) ~= "string" then
            local uf = plate.UnitFrame
            unit = type(uf) == "table" and uf.unit or nil
          end
          if not isSecret(unit) and type(unit) == "string" then
            local bar = nameplateHealthBar(plate, unit)
            if type(bar) == "table" and not seenBars[bar] then
              seenBars[bar] = true
              pushPlateEntry(out, unit, bar, plate)
            end
          end
        end
      end
    end
  end
  -- Platynator's fixed target display (DoesItDie 6101b81): the absorb overlay on its bar too.
  if BIT.Plate and type(BIT.Plate.TargetDisplayBar) == "function" then
    local bar = BIT.Plate.TargetDisplayBar()
    local host = type(BIT.Plate.TargetDisplayHost) == "function" and BIT.Plate.TargetDisplayHost() or nil
    if usableBar(bar) and not seenBars[bar] then
      seenBars[bar] = true
      pushPlateEntry(out, "target", bar, host)
    end
  end
  return out
end

local partySeenScratch, plateSeenScratch = {}, {}
local dirtyUnits = {}
local dirtyCompactFrames = setmetatable({}, { __mode = "k" })
local hasDirtyUnits, hasDirtyCompact, plateDirty = false, false, false
local FULL_SWEEP_INTERVAL = 1.0

local function updateAll(incremental)
  if not settings then return end
  if not (settings.player or settings.target or settings.focus or settings.targettarget
      or settings.party or settings.raid or settings.nameplates) then
    for _, o in pairs(overlays) do hideOverlay(o) end
    clearMap(mutedActive)
    clearMap(mutedFramesActive)
    sweepMutedBlizzardShields()
    return
  end
  local full = not incremental
  if full then
    for _, o in pairs(overlays) do o.current = false end
    clearMap(mutedActive)
    clearMap(mutedFramesActive)
    partyBarsDirty = true
  end
  local pBar, pOwner = playerBar()
  local tBar, tOwner = targetBar()
  local fBar, fOwner = focusBar()
  local ttBar, ttOwner = targetTargetBar()
  if full or dirtyUnits.player then
    if settings.player and pOwner then muteBlizzardShields(pBar, pOwner, "player") end
    updateBar("player", pBar, settings.player)
  end
  if full or dirtyUnits.target then
    if settings.target and tOwner then muteBlizzardShields(tBar, tOwner, "target") end
    updateBar("target", tBar, settings.target)
  elseif type(tBar) == "table" then
    local o = overlays[tBar]
    if o and o.shown then
      local edge = BIT.Plate and type(BIT.Plate.DotOnUnit) == "function" and BIT.Plate.DotOnUnit("target") == true or false
      if edge ~= o.edge then pcall(applyOverlayMode, o, edge, o.orientation == "VERTICAL") end
    end
  end
  if full or dirtyUnits.focus then
    if settings.focus and fOwner then muteBlizzardShields(fBar, fOwner, "focus") end
    updateBar("focus", fBar, settings.focus)
  elseif type(fBar) == "table" then
    local o = overlays[fBar]
    if o and o.shown then
      local edge = BIT.Plate and type(BIT.Plate.DotOnUnit) == "function" and BIT.Plate.DotOnUnit("focus") == true or false
      if edge ~= o.edge then pcall(applyOverlayMode, o, edge, o.orientation == "VERTICAL") end
    end
  end
  if full or dirtyUnits.targettarget then
    if settings.targettarget and ttOwner then muteBlizzardShields(ttBar, ttOwner, "targettarget") end
    updateBar("targettarget", ttBar, settings.targettarget)
  end
  if full then
    if type(pBar) == "table" then local o = overlays[pBar]; if o then o.party = false end end
    if type(tBar) == "table" then local o = overlays[tBar]; if o then o.party = false end end
    if type(fBar) == "table" then local o = overlays[fBar]; if o then o.party = false end end
    if type(ttBar) == "table" then local o = overlays[ttBar]; if o then o.party = false end end
  end
  local partySeen = partySeenScratch
  if full then clearMap(partySeen) end
  local cpf = _G.CompactPartyFrame
  local soloPartyVisible = type(cpf) == "table" and plainAsk(cpf.IsVisible, cpf) == true
  if (settings.party or settings.raid) and (type(IsInGroup) ~= "function" or plainAsk(IsInGroup) ~= false or (IsInRaid and plainAsk(IsInRaid) == true) or next(compactFrames) ~= nil or soloPartyVisible) then
    if full then
      for _, pb in ipairs(partyBars(false)) do
        partySeen[pb.bar] = true
        local enabled = groupEnabled(pb.unit, pb.kind)
        if enabled and pb.owner then muteBlizzardShields(pb.bar, pb.owner, pb.unit) end
        updateBar(pb.unit, pb.bar, enabled)
        local o = overlays[pb.bar]
        if o then o.party = true; o.plate = false end
      end
    else
      if hasDirtyCompact then
        for frame in pairs(dirtyCompactFrames) do
          dirtyCompactFrames[frame] = nil
          if compactGroup(frame) then
            local unit = memberUnit(frame)
            local bar = partyBarOf(frame)
            if unit and bar then
              local enabled = groupEnabled(unit, nil)
              if enabled then muteBlizzardShields(bar, frame, unit) end
              updateBar(unit, bar, enabled)
              local o = overlays[bar]
              if o then o.party = true; o.plate = false end
              dirtyUnits[unit] = nil
            end
          end
        end
        hasDirtyCompact = false
      end
      if hasDirtyUnits then
        for _, pb in ipairs(partyBars(true)) do
          if dirtyUnits[pb.unit] then
            local enabled = groupEnabled(pb.unit, pb.kind)
            if enabled and pb.owner then muteBlizzardShields(pb.bar, pb.owner, pb.unit) end
            updateBar(pb.unit, pb.bar, enabled)
            local o = overlays[pb.bar]
            if o then o.party = true; o.plate = false end
          end
        end
      end
    end
  end
  local seen = plateSeenScratch
  if full then clearMap(seen) end
  if settings.nameplates then
    if full or plateDirty then
      for _, np in ipairs(nameplateBars()) do
        if full then seen[np.bar] = true end
        if np.owner then muteBlizzardShields(np.bar, np.owner, np.unit) end
        updateBar(np.unit, np.bar, settings.nameplates, np.plate)
        local o = overlays[np.bar]
        if o then o.plate = true; o.party = false end
      end
      plateDirty = false
    else
      for _, np in ipairs(nameplateBars()) do
        if dirtyUnits[np.unit] then
          if np.owner then muteBlizzardShields(np.bar, np.owner, np.unit) end
          updateBar(np.unit, np.bar, settings.nameplates, np.plate)
          local o = overlays[np.bar]
          if o then o.plate = true; o.party = false end
        else
          local o = overlays[np.bar]
          if o and o.shown then
            local dotOn = BIT.Plate and type(BIT.Plate.DotOnUnit) == "function" and BIT.Plate.DotOnUnit(np.unit)
            local castOn = BIT.Plate and type(BIT.Plate.CastOnUnit) == "function"
              and BIT.Plate.CastOnUnit(np.unit, np.plate, np.bar)
            local edge = (dotOn == true) or (castOn == true)
            if edge ~= o.edge then
              pcall(applyOverlayMode, o, edge, o.orientation == "VERTICAL")
              pcall(syncBarLayer, o, np.bar, true, edge)
            end
          end
        end
      end
    end
  end
  if hasDirtyUnits then
    clearMap(dirtyUnits)
    hasDirtyUnits = false
  end
  if full then
    if hasDirtyCompact then clearMap(dirtyCompactFrames); hasDirtyCompact = false end
    -- plates the client has handed back (recycled or gone): their overlays leave at once
    for bar, o in pairs(overlays) do
      if o.plate and not seen[bar] then hideOverlay(o) end
      if o.party and not partySeen[bar] then hideOverlay(o) end
      if not o.current then hideOverlay(o) end
    end
    sweepMutedBlizzardShields()
  end
end
M.Update = function() updateAll(false) end

---------------------------------------------------------------------------------------------
-- The compact party/raid frames: Blizzard keeps a pool of them and updates each via the
-- compact unit frame functions. The hooks are attached when those functions exist (usually
-- at PLAYER_LOGIN, sometimes later) and always pcall-guarded; on an unexpected failure the
-- frame's overlay is cleared, never left stale.
---------------------------------------------------------------------------------------------

local hookedUpdateAll, hookedHealPrediction, hookedUnitFrameHealPrediction = false, false, false
local dirty = false

local function compactUpdateInner(frame)
  if isSecret(frame) or type(frame) ~= "table" then return end
  if plainAsk(frame.IsForbidden, frame) == true then return end
  if compactGroup(frame) then
    if not compactFrames[frame] then
      compactFrames[frame] = true
      partyBarsDirty = true
    end
    local unit = memberUnit(frame)
    if settings and unit and groupEnabled(unit, nil) then
      muteBlizzardShields(partyBarOf(frame), frame, unit)
      dirtyCompactFrames[frame] = true
      hasDirtyCompact = true
      dirty = true
    elseif mutedFrames[frame] then
      unmuteBlizzardFrame(frame)
    end
    return
  end
  if mutedFrames[frame] then
    reclampBlizzardFrame(frame)
  end
end

local function compactUpdate(frame)
  if not pcall(compactUpdateInner, frame) and type(frame) == "table" then
    local bar = partyBarOf(frame)
    if bar then hideOverlay(overlays[bar]) end
  end
end

local function unitFrameHealPredictionInner(frame)
  if isSecret(frame) or type(frame) ~= "table" then return end
  if plainAsk(frame.IsForbidden, frame) == true then return end
  if mutedFrames[frame] then
    reclampBlizzardFrame(frame)
  end
end

local function unitFrameHealPrediction(frame)
  pcall(unitFrameHealPredictionInner, frame)
end

local function attachCompactHooks()
  if not hookedUpdateAll and type(CompactUnitFrame_UpdateAll) == "function" and settings then
    local ok = pcall(function() hooksecurefunc("CompactUnitFrame_UpdateAll", compactUpdate) end)
    hookedUpdateAll = ok
  end
  if not hookedHealPrediction and type(CompactUnitFrame_UpdateHealPrediction) == "function" and settings then
    local ok = pcall(function() hooksecurefunc("CompactUnitFrame_UpdateHealPrediction", compactUpdate) end)
    hookedHealPrediction = ok
  end
  if not hookedUnitFrameHealPrediction and type(UnitFrameHealPredictionBars_Update) == "function" and settings then
    local ok = pcall(function() hooksecurefunc("UnitFrameHealPredictionBars_Update", unitFrameHealPrediction) end)
    hookedUnitFrameHealPrediction = ok
  end
  return hookedUpdateAll, hookedHealPrediction
end

---------------------------------------------------------------------------------------------
-- The heartbeat: events make it responsive, the tick catches everything else (late frames,
-- roster changes, replaced frames, plates the events missed)
---------------------------------------------------------------------------------------------

local driver

-- The unit a unit event is about, safe to look up and drawn on by this module. A secret
-- unit token is neither a key nor a comparison (it would raise), so it is never watched.
local function isUnitWatched(unit)
  if type(unit) ~= "string" or isSecret(unit) then return false end
  if WATCHED_UNITS[unit] == true then return true end
  local visible = BIT.Plate and BIT.Plate.VisibleUnits
  return visible and visible[unit] == true or false
end

local UNIT_EVENTS = { UNIT_ABSORB_AMOUNT_CHANGED = true, UNIT_MAXHEALTH = true }

-- Unit and nameplate bursts only mark the affected units dirty; the driver's next frame at least
-- EVENT_GAP after the last pass runs an incremental update, with a full sweep every 1s.
local EVENT_GAP = 0.1

local function onEvent(_, event, arg1)
  if event == "PLAYER_LOGIN" then
    attachCompactHooks()
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    if type(C_NamePlate) == "table" and type(C_NamePlate.GetNamePlateForUnit) == "function"
        and not isSecret(arg1) and type(arg1) == "string" then
      local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, arg1)
      if ok and not isSecret(plate) and type(plate) == "table" then
        local bar = nameplateHealthBar(plate)
        local o = type(bar) == "table" and overlays[bar] or nil
        if o then o.snap = true end
      end
    end
    if settings and settings.nameplates then plateDirty = true; dirty = true end
    return
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    -- the client may still answer this unit's plate during the event: never leave a stale
    -- value on it, and do not let this event's own refresh put it back
    local cleared = false
    if type(C_NamePlate) == "table" and type(C_NamePlate.GetNamePlateForUnit) == "function" then
      local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, arg1)
      if ok and not isSecret(plate) and type(plate) == "table" then
        local bar = nameplateHealthBar(plate)
        local o = type(bar) == "table" and overlays[bar] or nil
        if o then o.snap = true; o.unit = nil; hideOverlay(o); cleared = true end
      end
    end
    if not cleared and settings and settings.nameplates then plateDirty = true; dirty = true end
    return
  elseif UNIT_EVENTS[event] then
    if isUnitWatched(arg1) then
      dirtyUnits[arg1] = true
      hasDirtyUnits = true
      dirty = true
    end
    return
  end
  if event == "PLAYER_TARGET_CHANGED" then
    local tBar = targetBar()
    if type(tBar) == "table" and overlays[tBar] then overlays[tBar].snap = true end
    local ttBar = targetTargetBar()
    if type(ttBar) == "table" and overlays[ttBar] then overlays[ttBar].snap = true end
  elseif event == "PLAYER_FOCUS_CHANGED" then
    local fBar = focusBar()
    if type(fBar) == "table" and overlays[fBar] then overlays[fBar].snap = true end
  elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
    partyBarsDirty = true
    for _, o in pairs(overlays) do o.snap = true end
  end
  updateAll(false)
end

local function start()
  -- shared-style writes restyle the live overlays even while the settings are
  -- closed; the callback touches styling only, never values or settings
  if type(BIT.Style) == "table" and type(BIT.Style.Subscribe) == "function" then
    pcall(BIT.Style.Subscribe, "ShieldsInfo", onStyleChanged)
  end
  driver = CreateFrame("Frame")
  driver:RegisterEvent("PLAYER_LOGIN")
  driver:RegisterEvent("PLAYER_ENTERING_WORLD")
  driver:RegisterEvent("PLAYER_TARGET_CHANGED")
  driver:RegisterEvent("PLAYER_FOCUS_CHANGED")
  driver:RegisterEvent("GROUP_ROSTER_UPDATE")
  driver:RegisterEvent("NAME_PLATE_UNIT_ADDED")
  driver:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
  -- The unit events are unfiltered because RegisterUnitEvent takes at most two unit tokens.
  driver:RegisterEvent("UNIT_ABSORB_AMOUNT_CHANGED")
  driver:RegisterEvent("UNIT_MAXHEALTH")
  driver:SetScript("OnEvent", onEvent)
  local since, sinceFull = 0, 0
  driver:SetScript("OnUpdate", function(_, elapsed)
    if next(pendingSmooth) ~= nil then
      for healthBar, o in pairs(pendingSmooth) do
        pendingSmooth[healthBar] = nil
        if o and o.shown and type(o.unit) == "string" then
          updateBar(o.unit, healthBar, o.lastEnabled ~= false, o.plateRef)
        end
      end
    end
    since = since + elapsed
    sinceFull = sinceFull + elapsed
    if since < UPDATE_INTERVAL and not (dirty and since >= EVENT_GAP) then return end
    local doFull = sinceFull >= FULL_SWEEP_INTERVAL
    since = 0
    dirty = false
    if doFull then sinceFull = 0 end
    attachCompactHooks()
    updateAll(not doFull)
  end)
  driver:Show()
  if BIT.Perf then BIT.Perf.Watch(driver, "OnEvent", "ShieldsInfo") end
  if BIT.Perf then BIT.Perf.Watch(driver, "OnUpdate", "ShieldsInfo") end
end

local function prepareShieldSettings()
  settings = BIT.Settings("ShieldsInfo", DEFAULTS)
  M.settings = settings
  -- Defaults changed in 0.9.128: the absorb number is on, at the left end of the bar. A saved value that is still what the
  -- old defaults gave follows them once.
  if (settings.defaultsRev or 0) < 1 then
    if settings.showNumber == false then settings.showNumber = true end
    if settings.numberPosition == "right" then settings.numberPosition = "left" end
    settings.defaultsRev = 1
  end
  -- Party and raid frames default to on (Blizzard's own compact absorb overlays are muted while enabled);
  -- existing profiles that inherited the earlier off default follow once.
  if (settings.defaultsRev or 0) < 4 then
    if settings.party == false then settings.party = true end
    if settings.raid == false then settings.raid = true end
    settings.defaultsRev = 4
  end
  -- Center the absorb number by default so it does not overlap TargetFrame's left-aligned health %.
  if (settings.defaultsRev or 0) < 5 then
    if settings.numberPosition == "left" then settings.numberPosition = "center" end
    settings.defaultsRev = 5
  end
  M.settings = settings
end
if BIT.RegisterWaker then BIT.RegisterWaker("ShieldsInfo", prepareShieldSettings) end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
  if name ~= BIT.name then return end
  self:UnregisterAllEvents()
  if not BIT.ShouldRun("ShieldsInfo") then return end
  prepareShieldSettings()
  start()
end)

-- BIT-only settings sample: a mock health bar with the shield overlay over it, fed the
-- module's own fixed numbers (SAMPLE_MAX/SAMPLE_ABSORB), independent of live bars. The
-- numbers are plain sample data and flow only into the native SetMinMaxValues/SetValue,
-- exactly like a live reading; no game API is read here and nothing is formatted into text.
local SAMPLE_MAX, SAMPLE_ABSORB = 10000, 6200

local function buildShieldsPreview(parent)
  local scene = CreateFrame("Frame", nil, parent)
  scene:SetSize(560, 120)
  scene.title = scene:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  scene.title:SetPoint("TOPLEFT", 12, -4)
  scene.title:SetText(BIT.L("Shields sample (fixed data)"))
  -- The mock health bar: a plain full bar the overlay lies on, like the live frames.
  scene.bar = CreateFrame("StatusBar", nil, scene)
  scene.bar:SetSize(180, 20)
  scene.bar:SetPoint("TOPLEFT", 12, -30)
  scene.bar:SetMinMaxValues(0, SAMPLE_MAX)
  scene.bar:SetValue(SAMPLE_MAX)
  -- The overlay, exactly as overlayFor builds it on a live bar: its own StatusBar
  -- covering the health bar, one frame level up so the fill draws over the bar's own,
  -- carrying the sample reading.
  scene.overlay = CreateFrame("StatusBar", nil, scene.bar)
  scene.overlay:SetAllPoints(scene.bar)
  scene.overlay:SetFrameLevel((scene.bar:GetFrameLevel() or 0) + 1)
  scene.overlay:SetMinMaxValues(0, SAMPLE_MAX)
  scene.overlay:SetValue(SAMPLE_ABSORB)
  return scene
end

local function renderShieldsPreview(scene, style)
  if type(scene) ~= "table" then return end
  BIT.Style.ApplyText(scene.title, style, "text")
  BIT.Style.ApplyBar(scene.bar, style, "muted")
  paintShield(scene.overlay, style)
  -- Native-Y min/max reflow: title depth, bar height and scene height all
  -- derive from the shared font size; widths stay fixed because this sample
  -- has no scale capability. The window is never resized.
  local fontSize = style.fontSize or 12
  local barH = math.max(20, fontSize + 6)
  local barDepth = 4 + fontSize + 8
  scene.bar:ClearAllPoints()
  scene.bar:SetPoint("TOPLEFT", 12, -barDepth)
  scene.bar:SetSize(180, barH)
  scene:SetSize(560, barDepth + barH + 12)
end

-- The palette roles the editor shows: "absorb" paints the overlay, "muted" the mock
-- health bar under it and "text" the sample title -- every role the module's look uses
-- (the Range.lua:451 contract).
local CAPABILITIES = { roles = { "absorb", "muted", "text" }, shapes = false,
  geometry = false, border = false, font = true, scale = false, opacity = true }


-- Shared internal table for Modules/ShieldsInfo/Options.lua.
M._core = {
  ALPHA_MAX = ALPHA_MAX, ALPHA_MIN = ALPHA_MIN,
  CAPABILITIES = CAPABILITIES, DEFAULTS = DEFAULTS,
  FILL_TEXTURES = FILL_TEXTURES, PRESETS = PRESETS,
  SAMPLE_ABSORB = SAMPLE_ABSORB, SAMPLE_MAX = SAMPLE_MAX,
  buildShieldsPreview = buildShieldsPreview, clampAlpha = clampAlpha,
  paintNumber = paintNumber, renderShieldsPreview = renderShieldsPreview,
  restyleOverlays = restyleOverlays, styleOverlay = styleOverlay,
}
