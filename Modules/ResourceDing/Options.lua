-- UsefulPlatesAndTooltips module ResourceDing: declarative settings page and docked live preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local Addon = BIT.Module("ResourceDing")

local PANE_WIDTH = 290
local PREVIEW_LAYOUT = { label = 112, control = 136 }
local MAX_POINTS = 5

local previewState = { points = 5, mode = nil }
local previewScene
local previewRows = {}
local updateLivePreview

local function clampNumber(value, low, high, fallback)
  value = tonumber(value)
  if value == nil or value ~= value then value = fallback end
  if value < low then value = low elseif value > high then value = high end
  return value
end

local function isWarlock()
  local cls = BIT.PlayerClass and BIT.PlayerClass() or nil
  return cls == "WARLOCK"
end

local function previewIsShards()
  if previewState.mode ~= nil then return previewState.mode == "shards" end
  return isWarlock()
end

local function previewOffsetKey()
  return previewIsShards() and "shardOffset" or "dotOffset"
end

local function soundList()
  local list = {}
  for _, key in ipairs(Addon.SOUND_ORDER or {}) do
    local s = Addon.SOUNDS and Addon.SOUNDS[key]
    if s then list[#list + 1] = { id = key, label = s.name } end
  end
  return list
end

local function refreshPreviewRows()
  for _, row in ipairs(previewRows) do
    if row.Refresh then row:Refresh() end
  end
end

local function refreshAll()
  refreshPreviewRows()
  if updateLivePreview then updateLivePreview() end
  if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
end

local function defaultFor(key)
  if key == "manaPercent" then
    return Addon.DefaultManaPercent and Addon.DefaultManaPercent() or 100
  end
  return Addon.defaults and Addon.defaults[key]
end

local function applySetting(key, value, quiet)
  local db = Addon.db
  if not db then return end
  if key == "enabled" then
    db.enabled = value
    Addon.ResetPowerState()
    Addon.RefreshMarks()
  elseif key == "combatOnly" then
    db.combatOnly = value
    Addon.ResetPowerState()
  elseif key == "fullSound" then
    db.fullSound = value
    Addon.ResetPowerState()
  elseif key == "sound" or key == "manaSound" then
    db[key] = value
    if not quiet then Addon.PlaySoundKey(value) end
  elseif key == "dots" then
    db.dots = value
    if not quiet then previewState.mode = "combo" end
    if Addon.RefreshDots then Addon.RefreshDots() end
  elseif key == "shards" then
    db.shards = value
    if not quiet then previewState.mode = "shards" end
  elseif key == "shardDiamonds" then
    db.shardDiamonds = value
    if not quiet then previewState.mode = "shards" end
    Addon.RefreshMarks()
  elseif key == "animateMarks" then
    db.animateMarks = value
    if Addon.RefreshDots then Addon.RefreshDots() end
    if Addon.RefreshShards then Addon.RefreshShards() end
  elseif key == "mana" then
    db.mana = value
    if Addon.ResetMana then Addon.ResetMana() end
  elseif key == "dotSize" then
    db.dotSize = clampNumber(value, 8, 24, 14)
    if Addon.RefreshDots then Addon.RefreshDots() end
    if Addon.RefreshShards then Addon.RefreshShards() end
  elseif key == "dotOffset" then
    db.dotOffset = clampNumber(value, -140, 80, -52)
    if not quiet then previewState.mode = "combo" end
    if Addon.RefreshDots then Addon.RefreshDots() end
  elseif key == "shardOffset" then
    db.shardOffset = clampNumber(value, -140, 80, -52)
    if not quiet then previewState.mode = "shards" end
    if Addon.RefreshShards then Addon.RefreshShards() end
  elseif key == "manaPercent" then
    db.manaPercent = value
    if type(db.manaLevels) ~= "table" then db.manaLevels = {} end
    if Addon.manaClass ~= nil then db.manaLevels[Addon.manaClass] = value end
    if Addon.ResetMana then Addon.ResetMana() end
  end
  if not quiet then refreshAll() end
end

local RESET_KEYS = {
  "enabled", "fullSound", "combatOnly", "sound",
  "dots", "dotSize", "dotOffset", "animateMarks",
  "shards", "shardDiamonds", "shardOffset",
  "mana", "manaPercent", "manaSound",
}

local function resetPage()
  if not Addon.db then return end
  for _, key in ipairs(RESET_KEYS) do
    applySetting(key, defaultFor(key), true)
  end
  if BIT.Style and BIT.Style.Reset then BIT.Style.Reset("ResourceDing") end
  refreshAll()
end

---------------------------------------------------------------------------
-- Live preview: mock enemy nameplate with live combo dots / shard diamonds
---------------------------------------------------------------------------

function updateLivePreview()
  local scene = previewScene
  if not scene or not Addon.db then return end
  scene.updates = (scene.updates or 0) + 1
  local db = Addon.db
  local size = clampNumber(db.dotSize, 8, 24, 14)
  local dotOffset = clampNumber(db.dotOffset, -140, 80, -52)
  local shardOffset = clampNumber(db.shardOffset, -140, 80, -52)
  local points = math.floor(tonumber(previewState.points) or MAX_POINTS)
  if points < 0 then points = 0 elseif points > MAX_POINTS then points = MAX_POINTS end

  local style
  if BIT.Style and type(BIT.Style.Resolve) == "function" then
    local ok, resolved = pcall(BIT.Style.Resolve, "ResourceDing")
    if ok and type(resolved) == "table" then style = resolved end
  end

  local shards = previewIsShards()
  local showDots = db.enabled and db.dots and points > 0 and not shards
  local showDiamonds = db.enabled and db.shardDiamonds and points > 0 and shards
  if scene.plate then
    local above, below = 0, 0
    if showDots then
      above = math.max(above, math.max(0, -(30 + dotOffset)))
      below = math.max(below, math.max(0, dotOffset + size - 6))
    end
    if showDiamonds then
      above = math.max(above, math.max(0, -(30 + shardOffset)))
      below = math.max(below, math.max(0, shardOffset + size - 6))
    end
    local sceneH = select(2, pcall(scene.GetHeight, scene))
    sceneH = type(sceneH) == "number" and sceneH or 126
    scene.plate.frame:ClearAllPoints()
    scene.plate.frame:SetPoint("TOP", scene, "TOP", 0, -(sceneH / 2 - 18 + (above - below) / 2))
  end

  local sceneVisible = type(scene.IsVisible) ~= "function" or scene:IsVisible() ~= false
  local animOn = sceneVisible and db.animateMarks == true and BIT.BarFX ~= nil
  if scene.dotFx and not (showDots and animOn) then scene.dotFx:SetEnabled(false) end
  if scene.shardFx and not (showDiamonds and animOn) then scene.shardFx:SetEnabled(false) end

  scene.dotsRow:SetShown(showDots)
  scene.dotsRow:ClearAllPoints()
  scene.dotsRow:SetPoint("TOP", scene.healthBar, "BOTTOM", 0, -dotOffset)
  local gap = math.max(2, math.floor(size / 4))
  scene.dotsRow:SetSize(MAX_POINTS * size + (MAX_POINTS - 1) * gap, size)
  for i = 1, MAX_POINTS do
    local dot = scene.dots[i]
    if not dot then
      dot = Addon.MakeCircleDot(scene.dotsRow, size)
      scene.dots[i] = dot
    end
    dot:SetShown(showDots)
    if dot.overlay then dot.overlay:SetShown(showDots) end
    if showDots then
      dot:SetSize(size, size)
      dot:ClearAllPoints()
      dot:SetPoint("LEFT", scene.dotsRow, "LEFT", (i - 1) * (size + gap), 0)
      Addon.LayoutCircleChrome(dot)
      dot:SetMinMaxValues(i - 1, i)
      dot:SetValue(points)
      if dot.overlay then
        dot.overlay:SetMinMaxValues(MAX_POINTS - 1, MAX_POINTS)
        dot.overlay:SetValue(points)
      end
      if dot.glow and dot.glow.SetShown and not animOn then dot.glow:SetShown(i == points) end
      Addon.PaintCircleDot(dot, style, i, MAX_POINTS, points >= MAX_POINTS)
    end
  end

  local shardStep = Addon.ShardStep and Addon.ShardStep(size) or size
  local shardSpan = points > 0 and ((points - 1) * shardStep + size) or size
  scene.shardsRow:SetShown(showDiamonds)
  scene.shardsRow:ClearAllPoints()
  scene.shardsRow:SetPoint("TOP", scene.healthBar, "BOTTOM", 0, -shardOffset)
  scene.shardsRow:SetSize(math.max(2, shardSpan), size)
  for i = 1, MAX_POINTS do
    local diamond = scene.diamonds[i]
    if showDiamonds and i <= points then
      if not diamond then
        diamond = Addon.CreateShard(scene.shardsRow)
        scene.diamonds[i] = diamond
      end
      Addon.LayoutShard(diamond, size)
      Addon.PaintShard(diamond, style, i == points)
      diamond:ClearAllPoints()
      diamond:SetPoint("LEFT", scene.shardsRow, "LEFT", (i - 1) * shardStep, 0)
      diamond:Show()
    elseif diamond then
      diamond:Hide()
    end
  end

  if BIT.BarFX then
    local op = (type(style) == "table" and type(style.opacity) == "number") and style.opacity or 1
    if showDots and animOn and type(BIT.BarFX.AttachDotFX) == "function" then
      if not scene.dotFx then
        scene.dotFx = BIT.BarFX.AttachDotFX(scene.dotsRow, scene.dots, { size = size, levelOffset = 4 })
      end
      if scene.dotFx.SetOpacity then scene.dotFx:SetOpacity(op) elseif scene.dotFx.frame then scene.dotFx.frame:SetAlpha(op) end
      scene.dotFx:SetState(MAX_POINTS, points, size, points >= MAX_POINTS)
      scene.dotFx:SetEnabled(true)
      if scene._prevDotPts ~= nil and points > scene._prevDotPts then
        scene.dotFx:TriggerGain(points, points >= MAX_POINTS)
      end
      scene._prevDotPts = points
    elseif scene.dotFx then
      scene.dotFx:SetEnabled(false)
      scene._prevDotPts = points
    end
    if showDiamonds and animOn and type(BIT.BarFX.AttachShardFX) == "function" then
      if not scene.shardFx then
        scene.shardFx = BIT.BarFX.AttachShardFX(scene.shardsRow, scene.diamonds, { size = size, levelOffset = 4 })
      end
      if scene.shardFx.SetOpacity then scene.shardFx:SetOpacity(op) elseif scene.shardFx.frame then scene.shardFx.frame:SetAlpha(op) end
      scene.shardFx:SetState(points, size)
      scene.shardFx:SetEnabled(true)
      if scene._prevShardPts ~= nil and points > scene._prevShardPts then
        scene.shardFx:TriggerGain(points)
      end
      scene._prevShardPts = points
    elseif scene.shardFx then
      scene.shardFx:SetEnabled(false)
      scene._prevShardPts = points
    end
  end

  local caption
  if shards then
    caption = points >= MAX_POINTS and BIT.L("Sample: %d of %d soul shards (full)") or BIT.L("Sample: %d of %d soul shards")
  else
    caption = points >= MAX_POINTS and BIT.L("Sample: %d of %d combo points (full)") or BIT.L("Sample: %d of %d combo points")
  end
  scene.caption:SetText(string.format(caption, points, MAX_POINTS))
  if scene.pointsControl then
    scene.pointsControl.label:SetText(shards and BIT.L("Soul shards") or BIT.L("Combo points"))
    if BIT.UI and BIT.UI.FitRow then BIT.UI.FitRow(scene.pointsControl, BIT.Looks.ROW_HEIGHT) end
  end
  if scene.diamondsControl then scene.diamondsControl:SetShown(shards) end
end

local MODE_CHOICES = {
  { id = "combo",  label = "Combo points" },
  { id = "shards", label = "Soul shards" },
}

local function buildDockedPreview(pane, host)
  previewRows = {}
  local Rows = BIT.Looks.Rows
  local function pOpts(tip)
    return {
      layout = PREVIEW_LAYOUT,
      tooltip = tip,
      settings = function() return Addon.db end,
      register = function(row) previewRows[#previewRows + 1] = row end,
    }
  end

  BIT.UI.PreviewHeader(pane, "Live preview", 12)

  local scene = BIT.UI.Preview.Scene(pane, PANE_WIDTH - 24, 126)
  scene:SetPoint("TOP", pane, "TOP", 0, -10)
  local plate = BIT.UI.Preview.Nameplate(scene, { width = 190, health = 62 })
  plate.frame:SetPoint("TOP", scene, "TOP", 0, -44)
  scene.plate = plate
  scene.healthBar = plate.bar
  scene.dotsRow = CreateFrame("Frame", nil, scene)
  scene.shardsRow = CreateFrame("Frame", nil, scene)
  scene.dots, scene.diamonds = {}, {}
  scene.caption = scene:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  scene.caption:SetPoint("BOTTOM", scene, "BOTTOM", 0, 5)
  scene.caption:SetWidth(PANE_WIDTH - 36)
  scene.caption:SetJustifyH("CENTER")
  previewScene = scene

  local tryIt = BIT.Looks.TryItHeader(pane, scene, 0, -8)
  local simulate

  local modeRow = Rows.Choice(pane, "Sample", MODE_CHOICES,
    function() return previewIsShards() and "shards" or "combo" end,
    function(v)
      if simulate and simulate.Stop then simulate:Stop() end
      previewState.mode = v
      refreshPreviewRows()
      updateLivePreview()
    end,
    pOpts("Switch the preview between combo point dots and warlock soul shard diamonds."))
  modeRow:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -4)

  local points = Rows.Slider(pane, "Combo points", 0, MAX_POINTS, 1,
    function() return previewState.points end,
    function(value)
      if simulate and simulate.Stop then simulate:Stop() end
      previewState.points = value
      updateLivePreview()
    end,
    pOpts("How many combo points or soul shards the sample shows."))
  scene.pointsControl = points
  points:SetPoint("TOPLEFT", modeRow, "BOTTOMLEFT", 0, 0)

  local size = Rows.Slider(pane, "Dot size (saved)", 8, 24, 1,
    function() return Addon.db and Addon.db.dotSize or 14 end,
    function(value)
      applySetting("dotSize", value)
      if host and host.refreshOptions then host.refreshOptions() end
    end,
    pOpts("Size of the combo points and soul shards. Changes the saved setting."))
  size:SetPoint("TOPLEFT", points, "BOTTOMLEFT", 0, 0)

  local offset = Rows.Slider(pane, "Height (saved)", -80, 140, 1,
    function() return 0 - ((Addon.db and Addon.db[previewOffsetKey()]) or 0) end,
    function(value)
      applySetting(previewOffsetKey(), 0 - value)
      if host and host.refreshOptions then host.refreshOptions() end
    end,
    pOpts("Height of the resource shown in the sample. Positive is up, negative is under the bar."))
  offset:SetPoint("TOPLEFT", size, "BOTTOMLEFT", 0, 0)

  local diamonds = Rows.Check(pane, "Shard diamonds",
    function() return Addon.db and Addon.db.shardDiamonds end,
    function(value)
      applySetting("shardDiamonds", value)
      if host and host.refreshOptions then host.refreshOptions() end
    end,
    pOpts("Purple diamonds under the target."))
  diamonds:SetPoint("TOPLEFT", offset, "BOTTOMLEFT", 0, 0)
  scene.diamondsControl = diamonds

  local savedPoints
  simulate = BIT.Looks.Simulate(pane, diamonds, {
    x = 6, y = -6, length = 8,
    text = "The points come in one by one, then the finisher spends them.",
    start = function() savedPoints = previewState.points end,
    frame = function(t)
      local step = math.floor(t / 1)
      previewState.points = step > MAX_POINTS and 0 or math.min(MAX_POINTS, step)
      if points.Refresh then points:Refresh() end
      updateLivePreview()
    end,
    finish = function()
      previewState.points = savedPoints
      refreshPreviewRows()
      updateLivePreview()
    end,
  })

  BIT.UI.PreviewHint(pane, "Hear a single cue when your class finisher resource reaches maximum. "
    .. "The preview is a silent sample drawn with the live dots and diamonds, not your target.", 12)
  updateLivePreview()

  return {
    refresh = function()
      refreshPreviewRows()
      updateLivePreview()
    end,
    onShow = function()
      refreshPreviewRows()
      updateLivePreview()
    end,
    onHide = function()
      if simulate and simulate.Stop then simulate:Stop() end
      if scene.dotFx then scene.dotFx:SetEnabled(false) end
      if scene.shardFx then scene.shardFx:SetEnabled(false) end
    end,
    stop = function()
      if simulate and simulate.Stop then simulate:Stop() end
    end,
  }
end

---------------------------------------------------------------------------
-- Compatibility entry points & pure OFF-page sample
---------------------------------------------------------------------------

Addon.settingsPanel = {
  refresh = function() refreshAll() end,
}

function Addon.CreateSettingsPanel()
  BIT.OpenSettings("ResourceDing")
end

function Addon.OpenSettings()
  BIT.OpenSettings("ResourceDing")
end

local PREVIEW_DOT_SIZE = 14
local PREVIEW_GAP = 4
local PREVIEW_X = 118
local PREVIEW_WIDTH = 560
local PREVIEW_TITLE_X = 12
local PREVIEW_TITLE_TOP = -4
local PREVIEW_LABEL_X = 12
local PREVIEW_ROW_GAP = 10
local PREVIEW_BOTTOM = 8
local PREVIEW_ROWS = {
  { label = "3 of 5", count = 3, total = 5 },
  { label = "5 of 5 (full)", count = 5, total = 5 },
}

local function previewTextHeight(fs, style)
  if fs ~= nil and type(fs.GetStringHeight) == "function" then
    local ok, h = pcall(fs.GetStringHeight, fs)
    if ok and type(h) == "number" and h > 0 then return h end
  end
  if style ~= nil and type(style.fontSize) == "number" then return style.fontSize end
  return 12
end

local function previewFixWidth(fs, width)
  if fs == nil then return end
  if type(fs.SetWidth) == "function" then fs:SetWidth(width) end
  if type(fs.SetWordWrap) == "function" then fs:SetWordWrap(true) end
  if type(fs.SetJustifyH) == "function" then fs:SetJustifyH("LEFT") end
end

local function layoutResourceDingPreview(scene, style)
  if scene == nil or scene.title == nil or scene.rows == nil then return end
  local y = PREVIEW_TITLE_TOP
  local size = clampNumber(Addon.db and Addon.db.dotSize, 8, 24, PREVIEW_DOT_SIZE)
  local gap = math.max(2, math.floor(size / 4))
  scene.title:ClearAllPoints()
  scene.title:SetPoint("TOPLEFT", PREVIEW_TITLE_X, y)
  y = y - previewTextHeight(scene.title, style) - 8
  for _, row in ipairs(scene.rows) do
    row.label:ClearAllPoints()
    row.label:SetPoint("TOPLEFT", PREVIEW_LABEL_X, y)
    local dotsTop = y - previewTextHeight(row.label, style) - 4
    for i, dot in ipairs(row.dots) do
      dot:SetSize(size, size)
      Addon.LayoutCircleChrome(dot)
      dot:ClearAllPoints()
      dot:SetPoint("TOPLEFT", scene, "TOPLEFT", PREVIEW_X + (i - 1) * (size + gap), dotsTop)
    end
    y = dotsTop - size - 2 - PREVIEW_ROW_GAP
  end
  local needed = -y + PREVIEW_BOTTOM
  if needed < 1 then needed = 1 end
  scene:SetSize(scene.previewWidth or PREVIEW_WIDTH, needed)
end

local function buildResourceDingPreview(parent)
  local scene = CreateFrame("Frame", nil, parent)
  local parentWidth = parent:GetWidth()
  scene.previewWidth = math.min(PREVIEW_WIDTH, math.max(1, parentWidth - 24))
  scene:SetSize(scene.previewWidth, 96)
  scene.title = scene:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  previewFixWidth(scene.title, scene.previewWidth - 24)
  scene.title:SetPoint("TOPLEFT", PREVIEW_TITLE_X, PREVIEW_TITLE_TOP)
  scene.title:SetText(BIT.L("ResourceDing sample (silent, not your target)"))
  scene.rows = {}
  for r, spec in ipairs(PREVIEW_ROWS) do
    local label = scene:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    previewFixWidth(label, scene.previewWidth - 24)
    label:SetPoint("TOPLEFT", PREVIEW_LABEL_X, -30 - (r - 1) * 30)
    label:SetText(BIT.L(spec.label))
    local row = { label = label, dots = {} }
    for i = 1, spec.total do
      local dot = Addon.MakeCircleDot(scene, PREVIEW_DOT_SIZE)
      dot:SetPoint("TOPLEFT", scene, "TOPLEFT", PREVIEW_X + (i - 1) * (PREVIEW_DOT_SIZE + PREVIEW_GAP), -32 - (r - 1) * 30)
      dot:SetMinMaxValues(i - 1, i)
      dot:SetValue(spec.count)
      if dot.overlay then
        dot.overlay:SetMinMaxValues(spec.total - 1, spec.total)
        dot.overlay:SetValue(spec.count)
      end
      row.dots[i] = dot
    end
    scene.rows[r] = row
  end
  return scene
end

local function renderResourceDingPreview(scene, style)
  BIT.Style.ApplyText(scene.title, style, "text")
  for r, row in ipairs(scene.rows) do
    local spec = PREVIEW_ROWS[r]
    BIT.Style.ApplyText(row.label, style, "text")
    local full = spec.count >= spec.total
    for i, dot in ipairs(row.dots) do
      dot:SetMinMaxValues(i - 1, i)
      dot:SetValue(spec.count)
      if dot.overlay then
        dot.overlay:SetMinMaxValues(spec.total - 1, spec.total)
        dot.overlay:SetValue(spec.count)
      end
      if dot.glow and dot.glow.SetShown then dot.glow:SetShown(i == spec.count) end
      Addon.PaintCircleDot(dot, style, i, spec.total, full)
    end
  end
  layoutResourceDingPreview(scene, style)
end

BIT.RegisterTab("ResourceDing", {
  defaults = Addon.defaults,
  buildPreview = buildResourceDingPreview,
  previewRender = renderResourceDingPreview,
  usesStyle = true,
  capabilities = { roles = Addon.DotStyleRoles or { "text" }, shapes = false,
    geometry = false, border = false, font = true, scale = false, opacity = true },
  title = "ResourceDing",
  summary = "A sound when your combo points are full, and the points as dots under the target; for "
    .. "casters a sound when mana climbs to a level, and for warlocks one on each Soul Shard.",
})
BIT.tabWords.ding = "ResourceDing"

---------------------------------------------------------------------------
-- Declarative Settings Registration
---------------------------------------------------------------------------

local Reg = BIT.SettingsRegistry
if Reg then
  local PID = "hud.resources"

  local function modOff() return not (Addon.db and Addon.db.enabled ~= false) end
  local function getK(key) return function() return Addon.db and Addon.db[key] end end
  local function setK(key) return function(v) applySetting(key, v) end end

  local function detectedResourceText()
    if type(Addon.GetResourceState) ~= "function" then return "" end
    local resource, current, maximum = Addon.GetResourceState()
    if resource and maximum > 0 and current == nil then
      return string.format(BIT.L("Detected: %s (count hidden by the game)"), BIT.L(resource.name))
    elseif resource and maximum > 0 then
      return string.format(BIT.L("Detected: %s (%d / %d)"), BIT.L(resource.name), current, maximum)
    elseif resource then
      return string.format(BIT.L("Detected: %s (inactive for this spec/form)"), BIT.L(resource.name))
    end
    return BIT.L("No finisher resource for this class")
  end

  local function supportedResourcesText()
    local names, seen = {}, {}
    for _, resource in pairs(Addon.RESOURCES or {}) do
      if not seen[resource.name] then
        seen[resource.name] = true
        names[#names + 1] = BIT.L(resource.name)
      end
    end
    table.sort(names)
    return string.format(BIT.L("Supported: %s. Classes without one of these get no finisher sound."),
      table.concat(names, ", "))
  end

  Reg.RegisterPage({
    id = PID,
    groupId = "hud",
    order = 1,
    title = "Resources & Audio Cues",
    subtitle = "A sound when combo points fill, dots and shard diamonds under the target, and mana cues.",
    moduleName = "ResourceDing",
    legacyTabName = "ResourceDing",
    tabWords = { "ding", "resources", "resourceding" },
    previewBuilder = buildDockedPreview,
    testAction = {
      label = "Test sound",
      tooltip = "Plays the selected finisher sound once.",
      run = function()
        if Addon.PlaySelectedSound then Addon.PlaySelectedSound() end
      end,
    },
    onReset = resetPage,
    resetConfirm = "Reset all Resources & Audio Cues settings (including its appearance override) to defaults?",
  })

  -- Card 1: Finisher & Audio Cues
  Reg.RegisterSection({
    id = "sound", pageId = PID, title = "Finisher & Audio Cues", order = 1,
    keywords = { "sound", "ding", "audio", "finisher", "combo", "combat" },
  })
  Reg.RegisterOptions({
    { id = "resourceding.detected", pageId = PID, sectionId = "sound", type = "note",
      getLabel = detectedResourceText },
    { id = "resourceding.enabled", pageId = PID, sectionId = "sound", type = "checkbox",
      label = "Sounds, dots and diamonds",
      tooltip = "The whole module: the finisher sound and the marks under the target.",
      keywords = { "enable", "sound", "dots", "diamonds" },
      get = getK("enabled"), set = setK("enabled") },
    { id = "resourceding.fullSound", pageId = PID, sectionId = "sound", type = "checkbox", indent = 1,
      label = "Sound when the bar fills", disabled = modOff,
      tooltip = "The cue at full combo points. Unchecked keeps the dots and diamonds and only mutes this sound.",
      keywords = { "full", "sound", "ding", "combo" },
      get = getK("fullSound"), set = setK("fullSound") },
    { id = "resourceding.combatOnly", pageId = PID, sectionId = "sound", type = "checkbox", indent = 1,
      label = "Only play while in combat", disabled = modOff,
      tooltip = "A full bar out of combat stays quiet; it dings the moment combat starts.",
      keywords = { "combat", "quiet", "sound" },
      get = getK("combatOnly"), set = setK("combatOnly") },
    { id = "resourceding.sound", pageId = PID, sectionId = "sound", type = "dropdown", indent = 1,
      label = "Sound", options = soundList,
      disabled = function() return modOff() or not (Addon.db.fullSound or (isWarlock() and Addon.db.shards)) end,
      tooltip = "Audio cue played when your finisher resource fills or a Soul Shard arrives.",
      keywords = { "sound", "chime", "ding", "audio" },
      get = getK("sound"), set = setK("sound") },
    { id = "resourceding.testSound", pageId = PID, sectionId = "sound", type = "button",
      label = "Hear it", buttonText = "Test sound",
      tooltip = "Plays the selected sound immediately.",
      keywords = { "test", "preview", "sound" },
      onClick = function() if Addon.PlaySelectedSound then Addon.PlaySelectedSound() end end },
    { id = "resourceding.supported", pageId = PID, sectionId = "sound", type = "note",
      getLabel = supportedResourcesText },
  })

  -- Card 2: Combo Points & Nameplate Dots
  Reg.RegisterSection({
    id = "combo", pageId = PID, title = "Combo Points & Nameplate Dots", order = 2,
    keywords = { "combo", "points", "dots", "nameplate", "orb", "animate", "size", "height" },
  })
  Reg.RegisterOptions({
    { id = "resourceding.dots", pageId = PID, sectionId = "combo", type = "checkbox",
      label = "Show the points as dots under the target's nameplate", disabled = modOff,
      tooltip = "Your class resource as circles below the target's health bar. On Retail, warlocks use these when shard diamonds are off; on Forever, warlock Soul Shards are bag items and use the Soul Shards section.",
      keywords = { "combo", "dots", "circles", "nameplate" },
      get = getK("dots"), set = setK("dots") },
    { id = "resourceding.dotSize", pageId = PID, sectionId = "combo", type = "slider",
      label = "Dot / diamond size", min = 8, max = 24, step = 1,
      disabled = function() return modOff() or not (Addon.db.dots or Addon.db.shardDiamonds) end,
      tooltip = "How big the circles and the shard diamonds are.",
      keywords = { "size", "dot", "diamond", "scale" },
      get = getK("dotSize"), set = setK("dotSize") },
    { id = "resourceding.dotOffset", pageId = PID, sectionId = "combo", type = "slider",
      label = "Dot height above the bar", min = -80, max = 140, step = 1,
      disabled = function() return modOff() or not Addon.db.dots end,
      tooltip = "How high the dots sit above the health bar. Positive is up, negative is under the bar. The same seat as the hunter rail.",
      keywords = { "height", "offset", "position", "dot" },
      get = function() return 0 - ((Addon.db and Addon.db.dotOffset) or 0) end,
      set = function(v) applySetting("dotOffset", 0 - v) end },
    { id = "resourceding.animateMarks", pageId = PID, sectionId = "combo", type = "checkbox",
      label = "Animate combo dots & shards",
      disabled = function() return modOff() or not (Addon.db.dots or Addon.db.shardDiamonds) end,
      tooltip = "Pops and sparks on each new combo point, celebratory surge at full points, and levitating shimmering crystals on warlock Soul Shards.",
      keywords = { "animate", "fx", "spark", "shimmer", "combo", "shards" },
      get = getK("animateMarks"), set = setK("animateMarks") },
    { id = "resourceding.plateClash", pageId = PID, sectionId = "combo", type = "note",
      getLabel = function()
        if BIT.Plate and type(BIT.Plate.ClashText) == "function" then return BIT.Plate.ClashText() end
        return BIT.L("Nameplate lanes")
      end },
  })

  -- Card 3: Warlock Soul Shards
  Reg.RegisterSection({
    id = "shards", pageId = PID, title = "Warlock Soul Shards", order = 3,
    keywords = { "warlock", "soul", "shard", "shards", "diamonds", "purple" },
  })
  Reg.RegisterOptions({
    { id = "resourceding.shards", pageId = PID, sectionId = "shards", type = "checkbox",
      label = "Sound when a shard comes in", disabled = modOff,
      tooltip = "One cue for a new whole Soul Shard: player power on Retail, bag items on Classic. This also announces the last shard when the bar fills.",
      keywords = { "shard", "sound", "warlock" },
      get = getK("shards"), set = setK("shards") },
    { id = "resourceding.shardDiamonds", pageId = PID, sectionId = "shards", type = "checkbox",
      label = "Purple diamonds under the target", disabled = modOff,
      tooltip = "Each Soul Shard as a purple diamond below the target's health bar.",
      keywords = { "shard", "diamond", "purple", "nameplate" },
      get = getK("shardDiamonds"), set = setK("shardDiamonds") },
    { id = "resourceding.shardOffset", pageId = PID, sectionId = "shards", type = "slider",
      label = "Shard height above the bar", min = -80, max = 140, step = 1,
      disabled = function() return modOff() or not Addon.db.shardDiamonds end,
      tooltip = "How high the diamonds sit above the target's health bar. Positive is up, negative is under the bar; they move independently of the dots.",
      keywords = { "shard", "height", "offset", "position" },
      get = function() return 0 - ((Addon.db and Addon.db.shardOffset) or 0) end,
      set = function(v) applySetting("shardOffset", 0 - v) end },
  })

  -- Card 4: Mana Threshold Alert
  Reg.RegisterSection({
    id = "mana", pageId = PID, title = "Mana Threshold Alert", order = 4,
    keywords = { "mana", "drink", "caster", "percent", "sound" },
  })
  Reg.RegisterOptions({
    { id = "resourceding.mana", pageId = PID, sectionId = "mana", type = "checkbox",
      label = "Sound when mana reaches the level", disabled = modOff,
      tooltip = "One cue when your mana climbs back to the level.",
      keywords = { "mana", "sound", "caster", "drinking" },
      get = getK("mana"), set = setK("mana") },
    { id = "resourceding.manaPercent", pageId = PID, sectionId = "mana", type = "slider", indent = 1,
      label = "Mana level, %", min = 50, max = 100, step = 5, suffix = "%",
      disabled = function() return modOff() or not Addon.db.mana end,
      tooltip = "Saved per class so Warlocks, Healers and Mages can each keep their own drinking cue.",
      keywords = { "mana", "percent", "threshold" },
      get = getK("manaPercent"), set = setK("manaPercent") },
    { id = "resourceding.manaSound", pageId = PID, sectionId = "mana", type = "dropdown", indent = 1,
      label = "Sound at the level", options = soundList,
      disabled = function() return modOff() or not Addon.db.mana end,
      tooltip = "Audio cue played when mana reaches the threshold.",
      keywords = { "mana", "sound", "audio" },
      get = getK("manaSound"), set = setK("manaSound") },
  })

  -- Card 5: Advanced Appearance
  Reg.RegisterSection({
    id = "appearance", pageId = PID, title = "Advanced: Appearance", order = 5,
    advanced = true,
    keywords = { "appearance", "colors", "palette", "font", "opacity", "override" },
  })
  Reg.RegisterOption({
    id = "resourceding.appearance",
    pageId = PID,
    sectionId = "appearance",
    type = "custom",
    label = "ResourceDing Appearance Override",
    tooltip = "Override combo dot colors and opacity for ResourceDing without changing global settings. Shard gems keep their purple art style; overflow text uses the client's small font.",
    keywords = { "appearance", "color", "font", "opacity", "style" },
    buildCustom = function(holder, innerW, api)
      local editor = BIT.UI.Appearance(holder, "ResourceDing", {
        roles = Addon.DotStyleRoles,
        font = true,
        opacity = true,
        width = math.max(360, innerW - 4),
        hideSample = true,
      }, updateLivePreview)
      editor:SetPoint("TOPLEFT", 0, 0)
      editor.onLayout = function()
        local h = (editor:GetHeight() or 200) + 8
        holder:SetHeight(h)
        if api and api.relayout then api.relayout() end
      end
      return (editor:GetHeight() or 200) + 8, function()
        return (editor:GetHeight() or 200) + 8
      end
    end,
  })
end

if BIT.Style and type(BIT.Style.Subscribe) == "function" then
  BIT.Style.Subscribe("ResourceDing", function()
    if updateLivePreview then updateLivePreview() end
  end)
end
if BIT.Art and type(BIT.Art.Subscribe) == "function" then
  BIT.Art.Subscribe(function()
    if updateLivePreview then updateLivePreview() end
  end)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
  BIT.Presets.Subscribe(function()
    refreshPreviewRows()
    if updateLivePreview then updateLivePreview() end
  end)
end
