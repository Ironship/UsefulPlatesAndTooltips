-- UsefulPlatesAndTooltips module Aggro: its settings page and the preview beside it.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local M = BIT.Module("Aggro")
local core = M._core
local DEFAULTS, BOUNDS = core.DEFAULTS, core.BOUNDS

local ROLES = {
  { id = "auto", label = "Automatic" },
  { id = "damage", label = "Damage dealer or healer" },
  { id = "tank", label = "Tank" },
}
local POSITIONS = {
  { id = "left", label = "Left of the bar" },
  { id = "right", label = "Right of the bar" },
  { id = "above", label = "Above the bar" },
  { id = "below", label = "Below the bar" },
}

---------------------------------------------------------------------------------------------
-- Preview: the three steps side by side, read as the chosen role
---------------------------------------------------------------------------------------------

local STEPS = {
  { state = 0, damage = "Safe: no frame", tank = "You hold it: no frame" },
  { state = 1, damage = "You are about to pull it", tank = "Someone is catching up" },
  { state = 3, damage = "It is attacking you", tank = "You lost it" },
}
local samples, asTank = {}, false

local function updatePreview()
  if not M.settings then return end
  local tank = asTank
  if M.settings.role ~= "auto" then tank = M.settings.role == "tank" end
  for _, s in ipairs(samples) do
    core.dress(s.mark, s.plate.bar)
    core.fill(s.mark, s.step.state, tank)
    s.note:SetText(BIT.L(tank and s.step.tank or s.step.damage))
  end
end

local function buildPreview(pane)
  local SIDE, WIDTH = 12, 266
  BIT.UI.PreviewHeader(pane, "Live preview", SIDE)
  local scene = BIT.UI.Preview.Scene(pane, WIDTH, 232)
  scene:SetPoint("TOP", pane, "TOP", 0, -10)
  samples = {}
  for i, step in ipairs(STEPS) do
    local plate = BIT.UI.Preview.Nameplate(scene, { width = 190, health = 90 - i * 15 })
    plate.frame:SetPoint("TOP", scene, "TOP", 0, -4 - (i - 1) * 74)
    plate.selected:Hide()
    local note = scene:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("TOP", plate.frame, "BOTTOM", 0, -4)
    note:SetWidth(WIDTH - 16)
    local mark = core.newMark(plate.frame)
    mark:SetFrameLevel(plate.bar:GetFrameLevel() + 4)
    samples[i] = { plate = plate, mark = mark, note = note, step = step }
  end

  local tryIt = BIT.Looks.TryItHeader(pane, scene, 0, -10)
  local toggle = BIT.Looks.Rows.Check(pane, "Try: as a tank",
    function() return asTank end,
    function(v) asTank = v; updatePreview() end,
    { layout = { label = 180, control = 40 }, settings = function() return M.settings end,
      tooltip = "The preview only: how a tank reads the same steps. With a role picked on the left the preview shows that one." })
  toggle:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -4)
  BIT.UI.PreviewHint(pane, "A sample only: in play the frame sits on the nameplates of enemies fighting your group.", SIDE)

  local function show()
    if toggle.Refresh then toggle:Refresh() end
    updatePreview()
  end
  show()
  return { refresh = show, onShow = show }
end

---------------------------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------------------------

local SUMMARY = "A thin frame around enemy nameplates: yellow when you are about to pull a mob, red while it is on you. For a tank the other way round."

BIT.RegisterTab("Aggro", { title = "Aggro", defaults = DEFAULTS, summary = SUMMARY })
BIT.tabWords.aggro = "Aggro"
BIT.tabWords.threat = "Aggro"

local Reg = BIT.SettingsRegistry
if not Reg then return end
local PID = "healthbars.aggro"

local function changed()
  updatePreview()
  M.Changed()
end

local function option(key, section, def)
  def.id, def.pageId, def.sectionId = "aggro." .. key, PID, section
  def.get = function() return M.settings and M.settings[key] end
  def.set = function(v)
    if not M.settings then return end
    M.settings[key] = v
    changed()
    if key == "sound" and v then M.PlaySound() end
  end
  if BOUNDS[key] then def.min, def.max, def.step = BOUNDS[key][1], BOUNDS[key][2], 1 end
  return def
end
local function iconOff() return not (M.settings and M.settings.showIcon) end
local function warnOff() return not (M.settings and M.settings.showWarn) end

Reg.RegisterPage({
  id = PID,
  groupId = "healthbars",
  title = "Aggro Warning",
  subtitle = SUMMARY,
  order = 5,
  moduleName = "Aggro",
  legacyTabName = "Aggro",
  tabWords = { "aggro", "threat" },
  previewBuilder = buildPreview,
  onReset = function()
    if not M.settings then return end
    for k, v in pairs(DEFAULTS) do M.settings[k] = v end
    changed()
  end,
  resetConfirm = "Reset all Aggro Warning settings to defaults?",
})

Reg.RegisterSection({
  id = "when", pageId = PID, title = "When to Warn", order = 1,
  note = "The game's own nameplates can show threat as well (Options > Nameplates). Use one of the two.",
  keywords = { "aggro", "threat", "tank", "role", "group", "pet" },
})
Reg.RegisterOptions({
  option("role", "when", { type = "dropdown", label = "Read it as", options = ROLES,
    tooltip = "Automatic takes your role in the group; without one, Bear Form and Defensive Stance count as a tank. As a tank red means you lost the mob, otherwise red means it is attacking you.",
    keywords = { "role", "tank", "healer", "damage", "automatic" } }),
  option("showWarn", "when", { type = "checkbox", label = "Warn early (yellow)",
    tooltip = "The yellow step before the red one: you are about to pull the mob, or as a tank about to lose it.",
    keywords = { "yellow", "early", "warning" } }),
  option("otherTanks", "when", { type = "checkbox", label = "As a tank: no warning for mobs on another tank",
    tooltip = "A mob that another tank of your group holds gets no frame.",
    keywords = { "off-tank", "main tank", "second tank" } }),
  option("soloPet", "when", { type = "checkbox", label = "Also alone with a pet",
    tooltip = "Without a group the frame stays away, as every mob is on you anyway. With a pet out it can tell you when a mob leaves the pet.",
    keywords = { "solo", "pet", "hunter", "warlock" } }),
})

Reg.RegisterSection({
  id = "look", pageId = PID, title = "Frame", order = 2,
  keywords = { "frame", "border", "color", "thickness", "yellow", "red" },
})
Reg.RegisterOptions({
  option("thickness", "look", { type = "slider", label = "Frame thickness",
    tooltip = "How thick the lines around the health bar are.", keywords = { "thickness", "border" } }),
  option("gap", "look", { type = "slider", label = "Distance from the bar",
    tooltip = "The space between the health bar and the frame around it.", keywords = { "gap", "distance" } }),
  option("warnColor", "look", { type = "color", label = "Early warning color", disabled = warnOff,
    tooltip = "The color of the early warning.", keywords = { "color", "yellow" } }),
  option("dangerColor", "look", { type = "color", label = "Alarm color",
    tooltip = "The color while the mob is on you, or as a tank while it is not.", keywords = { "color", "red" } }),
})

Reg.RegisterSection({
  id = "extras", pageId = PID, title = "Icon & Sound", order = 3,
  keywords = { "icon", "sound", "alert" },
})
Reg.RegisterOptions({
  option("showIcon", "extras", { type = "checkbox", label = "Warning sign beside the bar",
    tooltip = "A small warning sign in the color of the frame.", keywords = { "icon", "sign", "alert" } }),
  option("iconSize", "extras", { type = "slider", label = "Warning sign size", indent = 1, disabled = iconOff,
    tooltip = "The size of the warning sign in pixels.", keywords = { "icon", "size" } }),
  option("iconPosition", "extras", { type = "dropdown", label = "Warning sign position", indent = 1, options = POSITIONS,
    disabled = iconOff, tooltip = "Where the warning sign sits around the health bar.", keywords = { "icon", "position" } }),
  option("sound", "extras", { type = "checkbox", label = "Sound when it turns red",
    tooltip = "The raid warning sound, at most once every two seconds. Silent where the client keeps the threat state to itself.",
    keywords = { "sound", "audio", "alarm" } }),
})
