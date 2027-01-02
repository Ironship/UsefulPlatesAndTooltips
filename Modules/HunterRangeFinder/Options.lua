-- UsefulPlatesAndTooltips module HunterRangeFinder: declarative settings page and live preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local M = BIT.Module("HunterRangeFinder")
local core = M._core
local CAPABILITIES, DEFAULTS, SAMPLE_BAND = core.CAPABILITIES, core.DEFAULTS, core.SAMPLE_BAND
local buildScene, finiteNum = core.buildScene, core.finiteNum
local hunterLegacy, renderScene, resetPosition, setLocked = core.hunterLegacy, core.renderScene, core.resetPosition, core.setLocked

local PREVIEW_WIDTH = 290
local PREVIEW_LAYOUT = { label = 80, control = 110 }

local BAND_ORDER = { "Y10", "Y15", "Y20", "Y25", "Y30", "Y35", "MAX", "MELEE", "DEAD" }
local BAND_SWITCH_TEXT = {
  Y10 = "8-10 yd", Y15 = "10-15 yd", Y20 = "15-20 yd",
  Y25 = "20-25 yd", Y30 = "25-30 yd", Y35 = "30-35 yd",
  MAX = "35+ yd", MELEE = "MELEE", DEAD = "DEAD",
}
local previewBand = SAMPLE_BAND
local previewBar
local sample
local previewRows = {}

local PRESETS = {
  { id = "minimal", label = "Minimal",
    values = { shape = "dots", thickness = 8, border = 0, gap = 5, length = 10, scale = 0.9, opacity = 0.85, reducedMotion = true } },
  { id = "classic", label = "Classic",
    values = { shape = "segments", thickness = 8, border = 1, gap = 3, length = 14, scale = 1, opacity = 1, reducedMotion = true } },
  { id = "juicy", label = "Juicy",
    values = { shape = "dots", thickness = 14, border = 2, gap = 3, length = 12, scale = 1, opacity = 1, reducedMotion = false } },
}

local function db()
  return M.settings or BIT.Settings(M.moduleName, DEFAULTS)
end

local function isHunterPlayer()
  local cls = BIT.PlayerClass and BIT.PlayerClass() or select(2, UnitClass("player"))
  return cls == "HUNTER"
end

local function refreshPreviewControls()
  for _, r in ipairs(previewRows) do
    if r.Refresh then r:Refresh() end
  end
end

local function seatPreviewRail()
  if not sample or not previewBar then return end
  local offset = finiteNum(tonumber(M.settings and M.settings.plateOffset), DEFAULTS.plateOffset)
  if offset < -140 then offset = -140 elseif offset > 80 then offset = 80 end
  local extraTop = sample.labelAboveHeight or 0
  sample:ClearAllPoints()
  sample:SetPoint("TOP", previewBar, "BOTTOM", 0, -offset + extraTop)
  local scene = sample:GetParent()
  local plate = scene and scene.hunterPlate or nil
  if plate and type(plate.frame) == "table" then
    local contentH = sample:GetHeight()
    local sceneH = select(2, pcall(scene.GetHeight, scene))
    sceneH = type(sceneH) == "number" and sceneH or 220
    local above = math.max(0, -(30 + offset - extraTop))
    local below = math.max(0, 30 + offset - extraTop + contentH - 36)
    plate.frame:ClearAllPoints()
    plate.frame:SetPoint("TOP", scene, "TOP", 0, -(sceneH / 2 - 18 + (above - below) / 2))
  end
end

local function renderPreview()
  if not sample then return end
  renderScene(sample, BIT.Style.Resolve(M.moduleName, hunterLegacy), previewBand, false)
  seatPreviewRail()
  if sample.hunterFx and type(sample.IsVisible) == "function" and sample:IsVisible() == false then
    sample.hunterFx:SetEnabled(false)
  end
end

local function refreshAll()
  renderPreview()
  core.redrawHud()
  refreshPreviewControls()
  if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
end

local function changed()
  core.reanchorHud()
  refreshAll()
end

local function bandIndex(name)
  for i = 1, #BAND_ORDER do
    if BAND_ORDER[i] == name then return i end
  end
end

local function bandText(name) return BIT.L(BAND_SWITCH_TEXT[name]) or name end

local function setPreviewBand(name)
  if not bandIndex(name) then return end
  previewBand = name
  renderPreview()
  refreshPreviewControls()
end

local function applyPreset(preset)
  for key, value in pairs(preset.values) do
    if BIT.Style and BIT.Style.Set then
      BIT.Style.Set(M.moduleName, key, value)
    end
  end
  local modVals = BIT.Presets and type(BIT.Presets.ModuleValues) == "function"
    and BIT.Presets.ModuleValues(preset.id, "HunterRangeFinder") or nil
  if type(modVals) == "table" and M.settings then
    for k, v in pairs(modVals) do M.settings[k] = v end
  end
  changed()
end

----------------------------------------------------------------------------------------------
-- Docked Live Preview: mock enemy nameplate under the real rail + band slider + Simulate
----------------------------------------------------------------------------------------------

local function buildDockedPreview(pane)
  previewRows = {}
  local SIDE = 12
  local CARD_WIDTH = PREVIEW_WIDTH - 2 * SIDE
  local Rows = BIT.Looks.Rows

  BIT.UI.PreviewHeader(pane, "Live preview", SIDE)

  local scene = BIT.UI.Preview.Scene(pane, CARD_WIDTH, 220)
  scene:SetPoint("TOP", pane, "TOP", 0, -10)

  local plate = BIT.UI.Preview.Nameplate(scene, { width = CARD_WIDTH - 24, health = 72 })
  plate.frame:SetPoint("BOTTOM", scene, "BOTTOM", 0, 14)
  scene.hunterPlate = plate
  previewBar = plate.bar

  sample = buildScene(scene)
  renderPreview()
  pane.hunterRail = sample

  local tryIt = BIT.Looks.TryItHeader(pane, scene, 0, -12)
  local simulate
  local bandRow = Rows.Slider(pane, "Target band", 1, #BAND_ORDER, 1,
    function() return bandIndex(previewBand) or 1 end,
    function(value)
      if simulate and simulate.Stop then simulate:Stop() end
      setPreviewBand(BAND_ORDER[value])
    end,
    {
      layout = PREVIEW_LAYOUT,
      settings = db,
      register = function(row) previewRows[#previewRows + 1] = row end,
      format = function(v) return bandText(BAND_ORDER[v] or "") end,
      tooltip = "Walks the mock target through every band the rail shows: Y10 to Y35, the 35+ yd "
        .. "seventh dot, MELEE and the dead zone.",
    })
  bandRow:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -6)
  pane.hunterBandRow = bandRow

  local savedBand
  simulate = BIT.Looks.Simulate(pane, bandRow, {
    x = 6, y = -8, length = 9,
    text = "The target runs in through every band, from 35+ yd to melee and the dead zone.",
    start = function() savedBand = previewBand end,
    frame = function(t)
      local index = math.min(#BAND_ORDER, math.floor(t) + 1)
      local walk = { "MAX", "Y35", "Y30", "Y25", "Y20", "Y15", "Y10", "DEAD", "MELEE" }
      setPreviewBand(walk[index])
    end,
    finish = function() setPreviewBand(savedBand or SAMPLE_BAND) end,
  })
  pane.hunterSimulate = simulate

  BIT.UI.PreviewHint(pane, "Drawn by the same code as the live HUD, on a mock enemy nameplate. Six dots by "
    .. "default; a seventh past 35 yd only with Hawk Eye.", SIDE)

  return {
    refresh = function()
      renderPreview()
      refreshPreviewControls()
    end,
    onShow = function()
      renderPreview()
      refreshPreviewControls()
    end,
    onHide = function()
      if simulate and simulate.Stop then simulate:Stop() end
      core.stopPreview()
      if sample and sample.hunterFx then sample.hunterFx:SetEnabled(false) end
    end,
    stop = function()
      if simulate and simulate.Stop then simulate:Stop() end
    end,
  }
end

----------------------------------------------------------------------------------------------
-- Pure OFF-page seam & Tab Metadata
----------------------------------------------------------------------------------------------

local function buildPreview(parent)
  return buildScene(parent)
end

local function previewRender(scene, style)
  if type(scene) ~= "table" then return end
  renderScene(scene, style, SAMPLE_BAND, false)
  if scene.hunterFx and type(scene.IsVisible) == "function" and scene:IsVisible() == false then
    scene.hunterFx:SetEnabled(false)
  end
end

BIT.RegisterTab("HunterRangeFinder", {
  defaults = DEFAULTS,
  title = "Hunter range",
  summary = "Six native dots tell a hunter the approximate range, 8-10 yd to 30-35 yd; a seventh past 35 yd with Hawk Eye.",
  usesStyle = true,
  capabilities = CAPABILITIES,
  legacy = hunterLegacy,
  buildPreview = buildPreview,
  previewRender = previewRender,
})
BIT.tabWords.hunter = "HunterRangeFinder"

core.setTabRefresh(function()
  refreshPreviewControls()
  if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
end)

if BIT.Art and type(BIT.Art.Subscribe) == "function" then
  BIT.Art.Subscribe(function()
    renderPreview()
    core.redrawHud()
  end)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
  BIT.Presets.Subscribe(function()
    renderPreview()
    core.redrawHud()
    refreshPreviewControls()
  end)
end

----------------------------------------------------------------------------------------------
-- Declarative Settings Registration
----------------------------------------------------------------------------------------------

local Reg = BIT.SettingsRegistry
if Reg then
  local PID = "hud.hunter"

  local function notHunter() return not isHunterPlayer() end
  local function getK(key)
    return function()
      local v = db()[key]
      if key == "longRange" then v = v or core.getDetectedLongRange() end
      return v
    end
  end
  local function setK(key)
    return function(v)
      db()[key] = v
      changed()
    end
  end

  Reg.RegisterPage({
    id = PID,
    groupId = "hud",
    order = 4,
    title = "Hunter Range Ladder",
    subtitle = "Six native dots tell a hunter the approximate range, 8-10 yd to 30-35 yd; a seventh past 35 yd with Hawk Eye.",
    moduleName = "HunterRangeFinder",
    clientFilter = "forever",
    classBadge = "HUNTER",
    legacyTabName = "HunterRangeFinder",
    tabWords = { "hunter", "hunterrange" },
    previewBuilder = buildDockedPreview,
    presets = {
      list = PRESETS,
      tooltip = "Sets rail shape, thickness, border, gap and scale without changing gameplay toggles.",
      apply = applyPreset,
    },
    onReset = function()
      local s = db()
      for k, v in pairs(DEFAULTS) do s[k] = BIT.DeepCopy(v) end
      setLocked(DEFAULTS.locked)
      if BIT.Style and BIT.Style.Reset then BIT.Style.Reset(M.moduleName) end
      changed()
    end,
    resetConfirm = "Reset all Hunter Range Ladder settings (including rail appearance) to defaults?",
    onHide = function()
      core.stopPreview()
      if sample and sample.hunterFx then sample.hunterFx:SetEnabled(false) end
    end,
  })

  -- Card 1: Position & Attachment
  Reg.RegisterSection({
    id = "position", pageId = PID, title = "Position & Attachment", order = 1,
    keywords = { "hunter", "rail", "ladder", "position", "unlock", "drag", "nameplate", "height", "offset" },
  })
  Reg.RegisterOptions({
    { id = "hunter.classNote", pageId = PID, sectionId = "position", type = "note",
      getLabel = function()
        return isHunterPlayer()
          and BIT.L("The rail rides above the target's nameplate while a living hostile target is selected; unlock to drag it to a screen spot of your own.")
          or BIT.L("The native range rail appears only on a Hunter. On another class these settings wait for the hunter alt; the preview and the appearance editor need no hunter and no target.")
      end },
    { id = "hunter.lock", pageId = PID, sectionId = "position", type = "button",
      label = "Position",
      buttonText = function() return db().locked and BIT.L("Unlock and move") or BIT.L("Lock position") end,
      disabled = notHunter,
      tooltip = "Unlock and drag the rail to a screen spot of your own. It locks when you leave this page.",
      keywords = { "unlock", "lock", "move", "drag", "position" },
      onClick = function() setLocked(not db().locked) end },
    { id = "hunter.resetPos", pageId = PID, sectionId = "position", type = "button",
      label = "Dragged position", buttonText = "Reset position", disabled = notHunter,
      tooltip = "Back to the requested centre offset.",
      keywords = { "reset", "position", "center" },
      onClick = function() resetPosition(); refreshAll() end },
    { id = "hunter.attachToPlate", pageId = PID, sectionId = "position", type = "checkbox",
      label = "Attach to target nameplate", disabled = notHunter,
      tooltip = "The rail rides above the target's nameplate, like the ResourceDing dots. It is hidden when that plate is not visible. Unchecked keeps the draggable screen position.",
      keywords = { "attach", "nameplate", "anchor" },
      get = getK("attachToPlate"), set = setK("attachToPlate") },
    { id = "hunter.plateOffset", pageId = PID, sectionId = "position", type = "slider", indent = 1,
      label = "Height above the bar", min = -80, max = 140, step = 1,
      disabled = function() return notHunter() or db().attachToPlate == false end,
      tooltip = "How high the rail sits above the plate's health bar. Positive is up, negative is under the bar. The same seat as the combo dots.",
      keywords = { "height", "offset", "nameplate", "bar" },
      get = function() return 0 - (tonumber(db().plateOffset) or 0) end,
      set = function(v) db().plateOffset = 0 - v; changed() end },
    { id = "hunter.plateClash", pageId = PID, sectionId = "position", type = "note",
      getLabel = function()
        if BIT.Plate and type(BIT.Plate.ClashText) == "function" then return BIT.Plate.ClashText() end
        return BIT.L("Nameplate lanes")
      end },
  })

  -- Card 2: Indicators
  Reg.RegisterSection({
    id = "indicators", pageId = PID, title = "Indicators", order = 2,
    keywords = { "range text", "dead zone", "skull", "melee", "sword", "icon" },
  })
  Reg.RegisterOptions({
    { id = "hunter.showRangeText", pageId = PID, sectionId = "indicators", type = "checkbox",
      label = "Show range text",
      tooltip = "The label above the rail (25-30 yd, MELEE, DEAD ZONE). Unchecked keeps only the coloured rail and the MELEE / Dead Zone icons.",
      keywords = { "range text", "label", "yards" },
      get = getK("showRangeText"), set = setK("showRangeText") },
    { id = "hunter.showDeadzoneIcon", pageId = PID, sectionId = "indicators", type = "checkbox",
      label = "Show Dead Zone skull (native)",
      tooltip = "Native Blizzard raid skull for the 5-8 yd dead zone. Unchecked hides it.",
      keywords = { "dead zone", "deadzone", "skull", "icon" },
      get = getK("showDeadzoneIcon"), set = setK("showDeadzoneIcon") },
    { id = "hunter.showMeleeIcon", pageId = PID, sectionId = "indicators", type = "checkbox",
      label = "Show Melee mark (native sword)",
      tooltip = "Native Blizzard sword glyph for melee reach. Unchecked hides it.",
      keywords = { "melee", "sword", "icon", "wing clip" },
      get = getK("showMeleeIcon"), set = setK("showMeleeIcon") },
  })

  -- Card 3: Range & Hawk Eye
  Reg.RegisterSection({
    id = "range", pageId = PID, title = "Range & Hawk Eye", order = 3,
    keywords = { "hawk eye", "35 yd", "auto shot", "long range", "probe", "hunterprobe" },
  })
  Reg.RegisterOptions({
    { id = "hunter.longRange", pageId = PID, sectionId = "range", type = "checkbox",
      label = "Extended range past 35 yd (Hawk Eye)",
      disabled = function() return notHunter() or core.getDetectedAutoMax() ~= nil end,
      tooltip = "Seven dots instead of six. Auto-detected from Auto Shot's reach when the spellbook answers; tick manually otherwise.",
      keywords = { "hawk eye", "35 yd", "41 yd", "seventh dot", "long range" },
      get = getK("longRange"), set = setK("longRange") },
    { id = "hunter.autoShotReach", pageId = PID, sectionId = "range", type = "note",
      getLabel = function()
        local val = core.getDetectedAutoMax()
          and string.format(BIT.L("%s yd"), tostring(core.getDetectedAutoMax()))
          or BIT.L("not answered by this client")
        return BIT.L("Auto Shot's reach reads") .. ": " .. val
      end },
    { id = "hunter.probeNote", pageId = PID, sectionId = "range", type = "note",
      label = "The bands are approximate item probes, never exact yards: 8-10, 10-15, 15-20, 20-25, 25-30 and 30-35 yd. MELEE is Wing Clip's reach; the 5-8 yd dead zone sits between melee and the first dot. /upt hunterprobe prints what the client answers for the probes." },
  })

  -- Card 4: Advanced Appearance Override
  Reg.RegisterSection({
    id = "appearance", pageId = PID, title = "Advanced: Rail Appearance", order = 4,
    advanced = true,
    keywords = { "appearance", "shape", "dots", "segments", "border", "font", "scale", "opacity", "color" },
  })
  Reg.RegisterOption({
    id = "hunter.appearance",
    pageId = PID,
    sectionId = "appearance",
    type = "custom",
    label = "Hunter Range Rail Appearance",
    tooltip = "Customize dot/segment shapes, thickness, border, colors, font, scale and opacity for the Hunter rail.",
    keywords = { "appearance", "shape", "color", "font", "scale", "opacity" },
    buildCustom = function(holder, innerW, api)
      local tabCaps = {}
      for k, v in pairs(CAPABILITIES) do tabCaps[k] = v end
      tabCaps.hideSample = true
      tabCaps.width = math.max(360, innerW - 4)
      local editor = BIT.UI.Appearance(holder, M.moduleName, tabCaps, refreshAll, hunterLegacy)
      editor:SetPoint("TOPLEFT", 0, 0)
      editor.onLayout = function()
        local h = (editor:GetHeight() or 220) + 8
        holder:SetHeight(h)
        if api and api.relayout then api.relayout() end
      end
      return (editor:GetHeight() or 220) + 8, function()
        return (editor:GetHeight() or 220) + 8
      end
    end,
  })
end
