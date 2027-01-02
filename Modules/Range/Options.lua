-- UsefulPlatesAndTooltips module Range: declarative settings page, live preview & Action Bars cross-link.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local M = BIT.Module("Range")
local core = M._core
local DEFAULTS, POSITIONS = core.DEFAULTS, core.POSITIONS
local anchorOnPlate, buildRangePreview = core.anchorOnPlate, core.buildRangePreview
local rangeIcon, renderRangePreview, update = core.rangeIcon, core.renderRangePreview, core.update

local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
local PREVIEW_WIDTH = 290
local PREVIEW_LAYOUT = { label = 180, control = 40 }

local PRESETS = {
  { id = "minimal", label = "Minimal", values = { showIn = false, showOut = true, dimIcons = false, size = 18 } },
  { id = "classic", label = "Classic", values = { showIn = false, showOut = true, dimIcons = true,  size = 22 } },
  { id = "juicy",   label = "Juicy",   values = { showIn = true,  showOut = true, dimIcons = true,  size = 22 } },
  { id = "bare",    label = "Bare",    values = { showIn = false, showOut = false, dimIcons = false } },
}

local previewPane
local previewControls = {}
local preview = { out = false, noPlate = false }

local function refreshPreviewControls()
  for _, c in ipairs(previewControls) do
    if c.Refresh then c:Refresh() end
  end
end

local function updatePreview()
  local w = previewPane
  if not w or not w.previewIcon or not M.settings then return end
  local state = preview.out and "out" or "in"
  local on = (state == "in" and M.settings.showIn) or (state == "out" and M.settings.showOut)
  local mark = w.previewIcon
  mark:ClearAllPoints()
  local beside = M.settings.frameFirst or (preview.noPlate and M.settings.besideFrame)
  w.previewPlate.frame:SetShown(not beside and not preview.noPlate)
  w.previewTarget.frame:SetShown(beside or preview.noPlate)
  if beside or preview.noPlate then
    w.previewTarget.frame:ClearAllPoints()
    w.previewTarget.frame:SetPoint("CENTER", w.previewScene, "CENTER", -M.settings.size / 2, 0)
  else
    w.previewPlate.frame:ClearAllPoints()
    local pos = M.settings.position or "right"
    local plateY = pos == "above" and -122 or (pos == "below" and -58 or -92)
    local plateX = pos == "right" and -14 or (pos == "left" and 14 or 0)
    w.previewPlate.frame:SetPoint("TOP", w.previewScene, "TOP", plateX, plateY)
  end
  if beside then
    mark:SetPoint("LEFT", w.previewTarget.frame, "RIGHT", 2, 8)
  else
    anchorOnPlate(mark, w.previewPlate.frame, w.previewBar)
  end
  mark:SetSize(M.settings.size, M.settings.size)
  mark.texture:SetTexture(rangeIcon(state))
  mark:SetShown(on and (not preview.noPlate or beside) and true or false)
  local stateText = state == "in" and BIT.L("In range - the green checkmark") or BIT.L("Out of range - the red X")
  if preview.noPlate and not beside then
    stateText = BIT.L("No nameplate - marker hidden")
  elseif not on then
    stateText = string.format(BIT.L("%s (off on your target)"), stateText)
  end
  w.previewState:SetText(stateText)
  local dim = M.settings.dimIcons and state == "out"
  w.previewButtonIcon:SetDesaturated(dim)
  local tone = dim and 0.6 or 1
  w.previewButtonIcon:SetVertexColor(tone, tone, tone)
  w.previewButtonNote:SetText(dim and BIT.L("Grey and dim out of range")
    or (state == "out" and BIT.L("Left alone - the dimming is off") or BIT.L("Its own colours in range")))
end

local function previewChanged()
  refreshPreviewControls()
  updatePreview()
end

local function changed()
  previewChanged()
  if type(update) == "function" then update() end
  if type(M.RefreshDimming) == "function" then M.RefreshDimming() end
end

local function applyPreset(preset)
  if not M.settings then return end
  for key, value in pairs(preset.values) do M.settings[key] = value end
  changed()
  BIT.Say(string.format(BIT.L("%s preset applied."), BIT.L(preset.label)))
end

---------------------------------------------------------------------------------------------
-- Docked Live Preview: mock nameplate/target frame + mock dimmed action bar button
---------------------------------------------------------------------------------------------

local function buildDockedPreview(pane)
  previewPane = pane
  previewControls = {}
  local SIDE = 12
  local CARD_WIDTH = PREVIEW_WIDTH - 2 * SIDE
  local Rows = BIT.Looks.Rows

  local function pOpts(tip)
    return {
      layout = PREVIEW_LAYOUT, tooltip = tip,
      settings = function() return M.settings end,
      register = function(row) previewControls[#previewControls + 1] = row end,
    }
  end

  BIT.UI.PreviewHeader(pane, "Live preview", SIDE)

  local scene = BIT.UI.Preview.Scene(pane, CARD_WIDTH, 162)
  scene:SetPoint("TOP", pane, "TOP", 0, -10)
  local plate = BIT.UI.Preview.Nameplate(scene, { width = 190, health = 72 })
  plate.frame:SetPoint("TOP", scene, "TOP", 0, -122)
  local bar = plate.bar
  local target = BIT.UI.Preview.TargetFrame(scene, { name = "Murloc Raider", level = "12", health = 72 })
  target.frame:SetScale(0.7)
  target.frame:Hide()

  local mark = CreateFrame("Frame", nil, scene)
  mark:SetFrameLevel(plate.frame:GetFrameLevel() + 10)
  mark.texture = mark:CreateTexture(nil, "OVERLAY")
  mark.texture:SetAllPoints()
  mark.texture:SetTexture(rangeIcon("in"))
  pane.previewBar, pane.previewIcon = bar, mark
  pane.previewScene, pane.previewPlate, pane.previewTarget = scene, plate, target

  pane.previewState = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  pane.previewState:SetPoint("TOPLEFT", scene, "BOTTOMLEFT", 0, -6)
  pane.previewState:SetPoint("TOPRIGHT", scene, "BOTTOMRIGHT", 0, -6)
  pane.previewState:SetJustifyH("LEFT")

  local tryIt = BIT.Looks.TryItHeader(pane, pane.previewState, 0, -10)
  local simulate
  local toggle = Rows.Check(pane, "Try: out of range",
    function() return preview.out end,
    function(v)
      if simulate and simulate.Stop then simulate:Stop() end
      preview.out = v
      previewChanged()
    end,
    pOpts("The preview only: the red X while it is checked, the green checkmark while it is not."))
  toggle:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -4)

  local noPlate = Rows.Check(pane, "Try: no nameplate",
    function() return preview.noPlate end,
    function(v)
      if simulate and simulate.Stop then simulate:Stop() end
      preview.noPlate = v
      previewChanged()
    end,
    pOpts("Preview the target without a visible nameplate."))
  noPlate:SetPoint("TOPLEFT", toggle, "BOTTOMLEFT", 0, 0)

  local saved
  simulate = BIT.Looks.Simulate(pane, noPlate, {
    x = 6, y = -6, length = 7,
    text = "The target steps in and out of range, then loses its nameplate.",
    start = function() saved = { out = preview.out, noPlate = preview.noPlate } end,
    frame = function(t)
      preview.noPlate = t >= 5
      preview.out = t < 5 and math.floor(t / 1.25) % 2 == 1 or false
      previewChanged()
    end,
    finish = function()
      if saved then preview.out, preview.noPlate = saved.out, saved.noPlate end
      previewChanged()
    end,
  })

  local barCard = CreateFrame("Frame", nil, pane, BackdropTemplateMixin and "BackdropTemplate" or nil)
  barCard:SetSize(CARD_WIDTH, 52)
  barCard:SetPoint("TOPLEFT", simulate, "BOTTOMLEFT", 0, -8)
  BIT.UI.Backdrop(barCard, 0.07)
  local button = CreateFrame("Frame", nil, barCard, BackdropTemplateMixin and "BackdropTemplate" or nil)
  button:SetSize(34, 34)
  button:SetPoint("LEFT", barCard, "LEFT", 10, 0)
  if type(button.SetBackdrop) == "function" then
    button:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
    button:SetBackdropBorderColor(0, 0, 0, 1)
  end
  local buttonIcon = button:CreateTexture(nil, "BACKGROUND")
  buttonIcon:SetPoint("TOPLEFT", 1, -1)
  buttonIcon:SetPoint("BOTTOMRIGHT", -1, 1)
  buttonIcon:SetTexture("Interface\\Icons\\Spell_Fire_Immolation")
  buttonIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local hotkey = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
  hotkey:SetPoint("TOPRIGHT", button, "TOPRIGHT", -2, -2)
  hotkey:SetText("1")
  pane.previewButtonIcon = buttonIcon
  pane.previewButtonNote = barCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  pane.previewButtonNote:SetPoint("LEFT", button, "RIGHT", 10, 0)
  pane.previewButtonNote:SetPoint("RIGHT", barCard, "RIGHT", -8, 0)
  pane.previewButtonNote:SetJustifyH("LEFT")

  BIT.UI.PreviewHint(pane, "A sample only: the mark and the dimming happen on your own target and bars.", SIDE)
  updatePreview()

  return {
    refresh = function()
      refreshPreviewControls()
      updatePreview()
    end,
    onShow = function()
      refreshPreviewControls()
      updatePreview()
    end,
    onHide = function()
      if simulate and simulate.Stop then simulate:Stop() end
    end,
    stop = function()
      if simulate and simulate.Stop then simulate:Stop() end
    end,
  }
end

---------------------------------------------------------------------------------------------
-- Tab Metadata & Subscriptions
---------------------------------------------------------------------------------------------

if BIT.Art and type(BIT.Art.Subscribe) == "function" then
  BIT.Art.Subscribe(function()
    if type(update) == "function" then update() end
    updatePreview()
  end)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
  BIT.Presets.Subscribe(function()
    refreshPreviewControls()
    updatePreview()
  end)
end

BIT.RegisterTab("Range", {
  defaults = DEFAULTS,
  buildPreview = buildRangePreview,
  previewRender = renderRangePreview,
  capabilities = { roles = { "good", "bad", "muted", "text" }, shapes = false,
    geometry = false, border = false, font = true, scale = true, opacity = true },
  title = "Range",
  summary = "A red X over your target while it is out of range, a green checkmark while it is in range.",
})
BIT.tabWords.range = "Range"

---------------------------------------------------------------------------------------------
-- Declarative Settings Registration + Cross-Link into Action Bars
---------------------------------------------------------------------------------------------

local Reg = BIT.SettingsRegistry
if Reg then
  local PID = "hud.range"

  local function getK(key) return function() return M.settings and M.settings[key] end end
  local function setK(key)
    return function(v)
      if not M.settings then return end
      M.settings[key] = v
      changed()
    end
  end
  local function markHidden()
    return not (M.settings and (M.settings.showIn or M.settings.showOut))
  end

  Reg.RegisterPage({
    id = PID,
    groupId = "hud",
    order = 3,
    title = "Target Range Indicator",
    subtitle = "A red X over your target while it is out of range, a green checkmark while it is in range.",
    moduleName = "Range",
    legacyTabName = "Range",
    tabWords = { "range" },
    previewBuilder = buildDockedPreview,
    presets = {
      list = PRESETS,
      tooltip = "Sets checkmark, red X, action bar dimming and mark size.",
      apply = applyPreset,
    },
    onReset = function()
      if not M.settings then return end
      for k, v in pairs(DEFAULTS) do M.settings[k] = BIT.DeepCopy(v) end
      changed()
    end,
    resetConfirm = "Reset all Target Range Indicator settings to defaults?",
  })

  -- Card 1: Where to Show
  Reg.RegisterSection({
    id = "where", pageId = PID, title = "Where to Show", order = 1, layout = "grid2",
    keywords = { "range", "checkmark", "red x", "nameplate", "target frame", "show" },
  })
  Reg.RegisterOptions({
    { id = "range.showIn", pageId = PID, sectionId = "where", type = "checkbox",
      label = "Checkmark in range",
      tooltip = "The green checkmark over your target while one of the measuring spells reaches it.",
      keywords = { "checkmark", "green", "in range" }, get = getK("showIn"), set = setK("showIn") },
    { id = "range.showOut", pageId = PID, sectionId = "where", type = "checkbox",
      label = "Red X out of range",
      tooltip = "The red X over your target while none of the measuring spells reaches it.",
      keywords = { "red x", "cross", "out of range" }, get = getK("showOut"), set = setK("showOut") },
    { id = "range.frameFirst", pageId = PID, sectionId = "where", type = "checkbox",
      label = "Beside the target frame, even with a nameplate", disabled = markHidden,
      tooltip = "The mark sits beside the target frame instead of above the target's nameplate. Without a target frame on screen it stays above the nameplate.",
      keywords = { "target frame", "beside", "anchor" }, get = getK("frameFirst"), set = setK("frameFirst") },
    { id = "range.besideFrame", pageId = PID, sectionId = "where", type = "checkbox",
      label = "Beside the target frame without a nameplate", disabled = markHidden,
      tooltip = "Without a nameplate (nameplates off, the target off screen) the mark sits beside the target frame instead.",
      keywords = { "no nameplate", "fallback", "target frame" }, get = getK("besideFrame"), set = setK("besideFrame") },
  })

  -- Card 2: Mark Size & Position
  Reg.RegisterSection({
    id = "position", pageId = PID, title = "Mark Size & Position", order = 2,
    keywords = { "size", "position", "offset", "nameplate", "above", "below", "left", "right" },
  })
  Reg.RegisterOptions({
    { id = "range.size", pageId = PID, sectionId = "position", type = "slider",
      label = "Mark size", min = 12, max = 64, step = 2, disabled = markHidden,
      tooltip = "The mark's size in pixels.",
      keywords = { "size", "scale", "mark" }, get = getK("size"), set = setK("size") },
    { id = "range.position", pageId = PID, sectionId = "position", type = "dropdown",
      label = "Nameplate position", options = POSITIONS, disabled = markHidden,
      tooltip = "Where the range mark sits around the target's nameplate health bar.",
      keywords = { "position", "side", "above", "below", "left", "right" },
      get = getK("position"), set = setK("position") },
    { id = "range.offsetX", pageId = PID, sectionId = "position", type = "slider",
      label = "Horizontal offset", min = -180, max = 180, step = 1, disabled = markHidden,
      tooltip = "Pixels right (+) or left (-) of the chosen nameplate position.",
      keywords = { "horizontal", "offset", "x" }, get = getK("offsetX"), set = setK("offsetX") },
    { id = "range.offset", pageId = PID, sectionId = "position", type = "slider",
      label = "Vertical offset", min = -120, max = 140, step = 1, disabled = markHidden,
      tooltip = "Pixels up (+) or down (-) from the chosen nameplate position.",
      keywords = { "vertical", "offset", "y" }, get = getK("offset"), set = setK("offset") },
  })

  -- Card 3: Action Bar Out-of-Range Dimming
  Reg.RegisterSection({
    id = "actionbar", pageId = PID, title = "Action Bar Dimming", order = 3,
    keywords = { "action bar", "dim", "grey", "gray", "desaturate", "out of range" },
  })
  Reg.RegisterOption({
    id = "range.dimIcons", pageId = PID, sectionId = "actionbar", type = "checkbox",
    label = "Grey out action bar icons",
    tooltip = "While the target is out of an action's range its icon goes grey and dim, on top of the game's red key binding.",
    keywords = { "dim", "grey", "gray", "desaturate", "action bar", "out of range" },
    get = getK("dimIcons"), set = setK("dimIcons"),
  })

  -- Card 4: Measuring Spell
  Reg.RegisterSection({
    id = "spell", pageId = PID, title = "Measuring Spell", order = 4,
    keywords = { "spell", "measure", "custom", "id" },
  })
  Reg.RegisterOptions({
    { id = "range.spell", pageId = PID, sectionId = "spell", type = "editbox",
      label = "Measure by this spell",
      tooltip = "A spell name or id of your own to measure the range by; empty: your class's main attacks.",
      keywords = { "spell", "measure", "custom", "override" },
      get = getK("spell"), set = setK("spell") },
    { id = "range.spellsLine", pageId = PID, sectionId = "spell", type = "note",
      getLabel = function()
        local names = type(M.Spells) == "function" and table.concat(M.Spells(), ", ") or ""
        return string.format(BIT.L("Measured by: %s"), names ~= "" and names or BIT.L("no spell of this class"))
      end },
  })

  -- Cross-link into Action Bars -> Button Numbers & Efficiency so Action Bar users find out-of-range dimming immediately.
  if Reg.GetPage("actionbars.numbers") then
    Reg.RegisterSection({
      id = "actionbar_range",
      pageId = "actionbars.numbers",
      title = "Out-of-Range Dimming (Range)",
      order = 4,
      note = "Controlled by the Target Range Indicator module. Greys out action bar icons while your target is out of range.",
      keywords = { "range", "dim", "grey", "gray", "desaturate", "out of range", "action bar" },
    })
    Reg.RegisterOptions({
      { id = "actionbars.rangeDimIcons",
        pageId = "actionbars.numbers",
        sectionId = "actionbar_range",
        moduleName = "Range",
        type = "checkbox",
        label = "Grey out action bar icons",
        tooltip = "While the target is out of an action's range its icon goes grey and dim, on top of the game's red key binding.",
        keywords = { "range", "dim", "grey", "gray", "desaturate", "out of range", "action bar" },
        disabled = function() return not Reg.IsModuleReady("Range") end,
        get = function() return M.settings and M.settings.dimIcons end,
        set = function(v)
          if not M.settings then return end
          M.settings.dimIcons = v
          changed()
        end },
      { id = "actionbars.openRangePage",
        pageId = "actionbars.numbers",
        sectionId = "actionbar_range",
        moduleName = false,
        type = "button",
        label = "Target range mark settings",
        buttonText = "Open Target Range",
        tooltip = "Opens the Target Range Indicator page to configure nameplate checkmarks, red X marks and measuring spells.",
        keywords = { "range", "checkmark", "red x", "nameplate" },
        onClick = function() BIT.OpenSettings("hud.range") end },
    })
  end
end
