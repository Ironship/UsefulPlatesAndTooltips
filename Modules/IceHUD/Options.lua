-- UsefulPlatesAndTooltips module IceHUD: declarative settings page (/upt icehud) & live vertical bar preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local M = BIT.Module("IceHUD")

local PREVIEW_WIDTH = 290
local SIDE = 12
local PREVIEW_LAYOUT = { label = 108, control = 148 }
local DEFAULTS = M.DEFAULTS

local previewControls = {}
local previewRefresh

local function settings()
  if type(M.EnsureSettings) == "function" then M.EnsureSettings() end
  return M._settings()
end

local function value(key)
  local s = settings()
  local v = s[key]
  if v == nil then v = DEFAULTS[key] end
  return v
end

local function refreshPreviewControls()
  for _, row in ipairs(previewControls) do
    if row.Refresh then row:Refresh() end
  end
end

local function changed()
  if type(M.Changed) == "function" then M.Changed() end
  refreshPreviewControls()
  if previewRefresh then previewRefresh() end
end

local function hexOf(s, key, fallbackId)
  local r, g, b = 0.5, 0.8, 1
  if M.ColorOf then r, g, b = M.ColorOf(s, key, fallbackId) end
  return string.format("|cff%02x%02x%02x",
    math.max(0, math.min(255, math.floor((r or 1) * 255 + 0.5))),
    math.max(0, math.min(255, math.floor((g or 1) * 255 + 0.5))),
    math.max(0, math.min(255, math.floor((b or 1) * 255 + 0.5))))
end

local function measureNoteHeight(fs, width)
  local h = type(fs.GetStringHeight) == "function" and fs:GetStringHeight() or 0
  if type(h) == "number" and h >= 12 then return math.ceil(h) end
  local txt = type(fs.GetText) == "function" and fs:GetText() or ""
  local w = (type(width) == "number" and width > 60) and width or 460
  local charsPerLine = math.max(24, math.floor(w / 6.2))
  local lines = 0
  for line in (tostring(txt) .. "\n"):gmatch("([^\n]*)\n") do
    if line == "" then lines = lines + 1
    else lines = lines + math.max(1, math.ceil(#line / charsPerLine)) end
  end
  return math.max(14, lines * 14)
end

---------------------------------------------------------------------------------------------
-- Docked Live Preview: vertical IceHUD mock bar
---------------------------------------------------------------------------------------------

local BAR_CHOICES = {
  { id = "player",       label = "Player" },
  { id = "target",       label = "Target" },
  { id = "focus",        label = "Focus" },
  { id = "targettarget", label = "Target of target" },
}

local function buildDockedPreview(pane)
  previewControls = {}
  local Rows = BIT.Looks.Rows

  BIT.UI.PreviewHeader(pane, "Live preview", SIDE)

  local scene = BIT.UI.Preview.Scene(pane, PREVIEW_WIDTH - 2 * SIDE, 132)
  scene:SetPoint("TOP", pane, "TOP", 0, -10)

  local BAR_W, BAR_H = 24, 86
  local activeBar = CreateFrame("Frame", nil, scene)
  activeBar:SetSize(BAR_W, BAR_H)
  activeBar:SetPoint("CENTER", scene, "CENTER", 32, -4)
  activeBar:SetClipsChildren(true)

  local track = activeBar:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints(activeBar)
  track:SetColorTexture(0.06, 0.06, 0.08, 0.88)

  local border = CreateFrame("Frame", nil, scene, BackdropTemplateMixin and "BackdropTemplate" or nil)
  border:SetPoint("TOPLEFT", activeBar, "TOPLEFT", -1, 1)
  border:SetPoint("BOTTOMRIGHT", activeBar, "BOTTOMRIGHT", 1, -1)
  if type(border.SetBackdrop) == "function" then
    border:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    border:SetBackdropBorderColor(0.28, 0.28, 0.32, 0.9)
  end

  local healthFill = activeBar:CreateTexture(nil, "ARTWORK", nil, 0)
  healthFill:SetColorTexture(0.16, 0.78, 0.22, 0.95)

  local segs = {}
  for _, key in ipairs({ "hot", "incoming", "dot", "cast" }) do
    local tex = activeBar:CreateTexture(nil, "ARTWORK", nil, (key == "dot" or key == "cast") and 3 or 2)
    tex:Hide()
    segs[key] = tex
  end

  local skull = scene:CreateTexture(nil, "OVERLAY")
  skull:SetTexture(M.SkullTexture and M.SkullTexture() or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
  skull:Hide()

  local twinBar = CreateFrame("Frame", nil, scene)
  twinBar:SetSize(BAR_W - 6, BAR_H - 10)
  twinBar:SetPoint("CENTER", scene, "CENTER", -34, -4)
  local twinBg = twinBar:CreateTexture(nil, "BACKGROUND")
  twinBg:SetAllPoints(twinBar)
  twinBg:SetColorTexture(0.06, 0.06, 0.08, 0.55)
  local twinFill = twinBar:CreateTexture(nil, "ARTWORK")
  twinFill:SetPoint("BOTTOMLEFT", twinBar, "BOTTOMLEFT")
  twinFill:SetPoint("BOTTOMRIGHT", twinBar, "BOTTOMRIGHT")
  twinFill:SetHeight((BAR_H - 10) * 0.72)
  twinFill:SetColorTexture(0.18, 0.42, 0.85, 0.35)

  local barLabel = scene:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  barLabel:SetPoint("TOP", activeBar, "BOTTOM", 0, -3)
  barLabel:SetText(BIT.L("Target"))

  local hpLabel = scene:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hpLabel:SetPoint("RIGHT", activeBar, "LEFT", -6, 0)
  hpLabel:SetText("72%")

  local mock = {
    bar = activeBar, healthFill = healthFill, segs = segs,
    skull = skull, width = BAR_W, height = BAR_H,
  }

  local statusBar = CreateFrame("Frame", nil, pane, BackdropTemplateMixin and "BackdropTemplate" or nil)
  statusBar:SetPoint("TOPLEFT", scene, "BOTTOMLEFT", 0, -6)
  statusBar:SetPoint("TOPRIGHT", scene, "BOTTOMRIGHT", 0, -6)
  statusBar:SetHeight(22)
  BIT.UI.Backdrop(statusBar, 0.06)
  local statusText = statusBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statusText:SetPoint("LEFT", statusBar, "LEFT", 6, 0)
  statusText:SetPoint("RIGHT", statusBar, "RIGHT", -6, 0)
  statusText:SetJustifyH("CENTER")

  local state = { barKey = "target", health = 72, dot = 15, cast = 20, heal = 20 }
  local simPhase

  local function paint()
    local isPlayer = state.barKey == "player"
    activeBar:ClearAllPoints()
    activeBar:SetPoint("CENTER", scene, "CENTER", isPlayer and -32 or 32, -4)
    twinBar:ClearAllPoints()
    twinBar:SetPoint("CENTER", scene, "CENTER", isPlayer and 34 or -34, -4)
    hpLabel:ClearAllPoints()
    if isPlayer then
      hpLabel:SetPoint("LEFT", activeBar, "RIGHT", 6, 0)
      healthFill:SetColorTexture(0.16, 0.78, 0.22, 0.95)
    else
      hpLabel:SetPoint("RIGHT", activeBar, "LEFT", -6, 0)
      healthFill:SetColorTexture(0.82, 0.16, 0.16, 0.95)
    end
    barLabel:SetText(BIT.L(isPlayer and "Player"
      or state.barKey == "focus" and "Focus"
      or state.barKey == "targettarget" and "Target of target"
      or "Target"))
    hpLabel:SetText(string.format("%d%%", math.floor(state.health + 0.5)))

    local healHalf = state.heal * 0.5
    local sample = {
      health = state.health,
      dot = state.dot,
      cast = state.cast,
      hot = state.heal > 0 and math.max(1, healHalf * 1.2) or 0,
      incoming = state.heal > 0 and math.max(1, healHalf * 0.8) or 0,
    }
    local res = M.PaintSample(mock, state.barKey, sample, settings())

    if simPhase then
      statusText:SetText("|cffffd24d" .. simPhase .. "|r")
    elseif not res.barEnabled then
      statusText:SetText("|cff888888" .. BIT.L("Hidden (disabled for this bar)") .. "|r")
    elseif #res.shown == 0 and not res.lethal then
      statusText:SetText("|cff888888" .. BIT.L("No active overlays") .. "|r")
    else
      local parts = {}
      local s = settings()
      local tags = {
        { key = "hot",      label = "HoT",  fallback = "green" },
        { key = "incoming", label = "Heal", fallback = "cyan" },
        { key = "dot",      label = "DoT",  fallback = "purple" },
        { key = "cast",     label = "Cast", fallback = "orange" },
      }
      for _, t in ipairs(tags) do
        for _, k in ipairs(res.shown) do
          if k == t.key then
            parts[#parts + 1] = hexOf(s, k, t.fallback) .. BIT.L(t.label) .. "|r"
            break
          end
        end
      end
      if res.lethal then parts[#parts + 1] = "|cffff4444" .. BIT.L("Skull") .. "|r" end
      statusText:SetText(table.concat(parts, " |cff666666/|r "))
    end
  end
  previewRefresh = paint

  local tryIt = BIT.Looks.TryItHeader(pane, statusBar, 0, -8, "TRY IT")
  local function pOpts(tip, suffix)
    return {
      layout = PREVIEW_LAYOUT, tooltip = tip, suffix = suffix, settings = settings,
      register = function(row) previewControls[#previewControls + 1] = row end,
    }
  end
  local function placePreview(row, anchor, gap)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 2))
    row:SetPoint("RIGHT", pane, "RIGHT", -8, 0)
    return row
  end

  local sim
  local barChoice = placePreview(Rows.Choice(pane, "Bar", BAR_CHOICES,
    function() return state.barKey end,
    function(v)
      if sim and sim.Stop then sim:Stop() end
      state.barKey = v
      paint()
    end,
    pOpts("Choose which IceHUD vertical bar this sample represents.")), tryIt, 6)

  local healthRow = placePreview(Rows.Slider(pane, "Health", 10, 100, 1,
    function() return state.health end,
    function(v)
      if sim and sim.Stop then sim:Stop() end
      state.health = v
      paint()
    end,
    pOpts(nil, "%")), barChoice)

  local dotRow = placePreview(Rows.Slider(pane, "DoT", 0, 60, 1,
    function() return state.dot end,
    function(v)
      if sim and sim.Stop then sim:Stop() end
      state.dot = v
      paint()
    end,
    pOpts(nil, "%")), healthRow)

  local castRow = placePreview(Rows.Slider(pane, "Cast", 0, 60, 1,
    function() return state.cast end,
    function(v)
      if sim and sim.Stop then sim:Stop() end
      state.cast = v
      paint()
    end,
    pOpts(nil, "%")), dotRow)

  local healRow = placePreview(Rows.Slider(pane, "Heal / HoT", 0, 40, 1,
    function() return state.heal end,
    function(v)
      if sim and sim.Stop then sim:Stop() end
      state.heal = v
      paint()
    end,
    pOpts(nil, "%")), castRow)

  local saved
  sim = BIT.Looks.Simulate(pane, healRow, {
    x = 0, y = -8, length = 6,
    text = "Plays a short IceHUD bar sequence: DoT and cast damage grow down until the skull triggers, then heals rise above health.",
    start = function()
      saved = { barKey = state.barKey, health = state.health, dot = state.dot, cast = state.cast, heal = state.heal }
    end,
    frame = function(t)
      if t < 2 then
        simPhase = BIT.L("DoT + cast building")
        state.health, state.dot, state.cast, state.heal = math.floor(78 - t * 8 + 0.5), math.floor(12 + t * 8 + 0.5), 22, 0
      elseif t < 4 then
        simPhase = BIT.L("Lethal damage (skull)")
        state.health, state.dot, state.cast, state.heal = 42, 24, 24, 0
      else
        simPhase = BIT.L("Incoming heal + HoT")
        state.health, state.dot, state.cast, state.heal = 52, 8, 0, 32
      end
      refreshPreviewControls()
      paint()
    end,
    finish = function()
      simPhase = nil
      if saved then
        state.barKey, state.health, state.dot, state.cast, state.heal =
          saved.barKey, saved.health, saved.dot, saved.cast, saved.heal
        saved = nil
      end
      refreshPreviewControls()
      paint()
    end,
  })

  BIT.UI.PreviewHint(pane, "Sample vertical IceHUD bar using your current colors, skull size and offsets.", SIDE)
  paint()

  return {
    refresh = function()
      refreshPreviewControls()
      paint()
    end,
    onShow = function()
      refreshPreviewControls()
      paint()
    end,
    onHide = function()
      if sim and sim.Stop then sim:Stop() end
    end,
    stop = function()
      if sim and sim.Stop then sim:Stop() end
    end,
  }
end

---------------------------------------------------------------------------------------------
-- Presets & Tab Metadata
---------------------------------------------------------------------------------------------

local PRESETS = {
  { id = "minimal", label = "Minimal", values = {
    incomingOpacity = 40, hotOpacity = 45, dotOpacity = 50, castOpacity = 50, skullSize = 20,
  } },
  { id = "classic", label = "Classic", values = {
    incomingOpacity = 55, hotOpacity = 65, dotOpacity = 75, castOpacity = 75, skullSize = 22,
  } },
  { id = "juicy", label = "Juicy", values = {
    incomingOpacity = 65, hotOpacity = 75, dotOpacity = 85, castOpacity = 85, skullSize = 26,
  } },
}

if BIT.RegisterTab then
  BIT.RegisterTab("IceHUD", {
    title = "IceHUD",
    summary = "Shows DoesItDiePlus DoT damage, pending cast damage, kill icons and healing predictions on IceHUD's health bars.",
    defaults = DEFAULTS,
  })
end
BIT.tabWords.icehud = "IceHUD"

---------------------------------------------------------------------------------------------
-- Declarative Settings Registration
---------------------------------------------------------------------------------------------

local Reg = BIT.SettingsRegistry
if Reg then
  local PID = "hud.icehud"

  local function getK(key) return function() return value(key) end end
  local function getNum(key) return function() return tonumber(value(key)) or DEFAULTS[key] end end
  local function setK(key)
    return function(v)
      settings()[key] = v
      changed()
    end
  end
  local function barOff(barKey)
    return function() return not value(barKey .. "_enabled") end
  end
  local function colorList()
    return BIT.Looks and BIT.Looks.ColorList and BIT.Looks.ColorList() or {}
  end

  local function runIceHUDTest()
    if type(M.IsStandaloneBridgeLoaded) == "function" and M.IsStandaloneBridgeLoaded() then
      BIT.Say(BIT.L("IceHUD_DIDP_Bridge is loaded, so this built-in integration is standing down."))
    elseif M.IsIceHUDLoaded() and M.IsRunning() then
      M.StartPreview(10)
    else
      BIT.Say(BIT.L("IceHUD is not running right now."))
    end
  end

  Reg.RegisterPage({
    id = PID,
    groupId = "hud",
    order = 2,
    title = "Curved HUD (IceHUD)",
    subtitle = "Overlays on IceHUD's vertical health bars (uses DoTInfo, HealPrediction and CastPrediction as sources).",
    moduleName = "IceHUD",
    legacyTabName = "IceHUD",
    tabWords = { "icehud" },
    previewBuilder = buildDockedPreview,
    presets = {
      list = PRESETS,
      tooltip = "Applies Minimal, Classic or Juicy segment opacities and skull size.",
      apply = function(preset)
        local vals = (BIT.Presets and type(BIT.Presets.ModuleValues) == "function"
          and BIT.Presets.ModuleValues(preset.id, "IceHUD")) or preset.values
        local s = settings()
        for k, v in pairs(vals) do s[k] = v end
        changed()
      end,
    },
    testAction = {
      label = "Preview 10 s",
      tooltip = "Shows sample overlays on IceHUD bars that have a unit for 10 seconds. Does not save anything.",
      run = runIceHUDTest,
    },
    onReset = function()
      local s = settings()
      for k, v in pairs(DEFAULTS) do s[k] = BIT.DeepCopy(v) end
      changed()
    end,
    resetConfirm = "Reset all IceHUD overlay settings to defaults?",
  })

  -- Card 1: Player Bar
  Reg.RegisterSection({
    id = "bars_player", pageId = PID, title = "Player Bar", order = 1, layout = "grid2",
    note = "On the player bar, IceHUD can already draw direct incoming heals itself, so Incoming heals starts off there and HoT prediction starts on.",
    keywords = { "icehud", "player", "bar", "hot", "heal" },
  })
  Reg.RegisterOptions({
    { id = "icehud.player_enabled", pageId = PID, sectionId = "bars_player", type = "checkbox",
      label = "Show on IceHUD player bar",
      tooltip = "Draws overlays on IceHUD's PlayerHealth bar.",
      keywords = { "player", "bar", "enable" }, get = getK("player_enabled"), set = setK("player_enabled") },
    { id = "icehud.player_hot", pageId = PID, sectionId = "bars_player", type = "checkbox",
      label = "Player: HoT prediction", disabled = barOff("player"),
      tooltip = "Your heals over time still to come (plus food) above the health fill.",
      keywords = { "player", "hot", "heal" }, get = getK("player_hot"), set = setK("player_hot") },
    { id = "icehud.player_incoming", pageId = PID, sectionId = "bars_player", type = "checkbox",
      label = "Player: incoming heals", disabled = barOff("player"),
      tooltip = "Direct incoming heals above the health fill (IceHUD can draw these natively too).",
      keywords = { "player", "incoming", "heal" }, get = getK("player_incoming"), set = setK("player_incoming") },
  })

  -- Card 2: Target Bar
  Reg.RegisterSection({
    id = "bars_target", pageId = PID, title = "Target Bar", order = 2, layout = "grid2",
    keywords = { "icehud", "target", "bar", "dot", "cast", "skull", "heal", "hot" },
  })
  Reg.RegisterOptions({
    { id = "icehud.target_enabled", pageId = PID, sectionId = "bars_target", type = "checkbox",
      label = "Show on IceHUD target bar",
      tooltip = "Draws overlays on IceHUD's TargetHealth bar.",
      keywords = { "target", "bar", "enable" }, get = getK("target_enabled"), set = setK("target_enabled") },
    { id = "icehud.target_hot", pageId = PID, sectionId = "bars_target", type = "checkbox",
      label = "Target: HoT prediction", disabled = barOff("target"),
      tooltip = "Your heals over time on the target.",
      keywords = { "target", "hot" }, get = getK("target_hot"), set = setK("target_hot") },
    { id = "icehud.target_incoming", pageId = PID, sectionId = "bars_target", type = "checkbox",
      label = "Target: incoming heals", disabled = barOff("target"),
      tooltip = "Direct incoming heals above the health fill.",
      keywords = { "target", "incoming", "heal" }, get = getK("target_incoming"), set = setK("target_incoming") },
    { id = "icehud.target_dot", pageId = PID, sectionId = "bars_target", type = "checkbox",
      label = "Target: DoT damage", disabled = barOff("target"),
      tooltip = "Damage your tracked DoTs still have to deal, drawn over the health bar (counted downwards from the current health edge).",
      keywords = { "target", "dot", "damage" }, get = getK("target_dot"), set = setK("target_dot") },
    { id = "icehud.target_cast", pageId = PID, sectionId = "bars_target", type = "checkbox",
      label = "Target: cast damage", disabled = barOff("target"),
      tooltip = "Damage of the spell you are casting or channeling at the target, drawn after the DoT damage.",
      keywords = { "target", "cast", "damage" }, get = getK("target_cast"), set = setK("target_cast") },
    { id = "icehud.target_skull", pageId = PID, sectionId = "bars_target", type = "checkbox",
      label = "Target: kill icon", disabled = barOff("target"),
      tooltip = "Shows a skull when the counted DoT and cast damage would kill the target.",
      keywords = { "target", "skull", "kill" }, get = getK("target_skull"), set = setK("target_skull") },
  })

  -- Card 3: Focus Bar
  Reg.RegisterSection({
    id = "bars_focus", pageId = PID, title = "Focus Bar", order = 3, layout = "grid2",
    keywords = { "icehud", "focus", "bar", "dot", "cast", "skull", "heal", "hot" },
  })
  Reg.RegisterOptions({
    { id = "icehud.focus_enabled", pageId = PID, sectionId = "bars_focus", type = "checkbox",
      label = "Show on IceHUD focus bar",
      tooltip = "Draws overlays on IceHUD's FocusHealth bar.",
      keywords = { "focus", "bar", "enable" }, get = getK("focus_enabled"), set = setK("focus_enabled") },
    { id = "icehud.focus_hot", pageId = PID, sectionId = "bars_focus", type = "checkbox",
      label = "Focus: HoT prediction", disabled = barOff("focus"),
      tooltip = "Your heals over time on the focus.",
      keywords = { "focus", "hot" }, get = getK("focus_hot"), set = setK("focus_hot") },
    { id = "icehud.focus_incoming", pageId = PID, sectionId = "bars_focus", type = "checkbox",
      label = "Focus: incoming heals", disabled = barOff("focus"),
      tooltip = "Direct incoming heals on the focus.",
      keywords = { "focus", "incoming", "heal" }, get = getK("focus_incoming"), set = setK("focus_incoming") },
    { id = "icehud.focus_dot", pageId = PID, sectionId = "bars_focus", type = "checkbox",
      label = "Focus: DoT damage", disabled = barOff("focus"),
      tooltip = "Damage your tracked DoTs still have to deal to your focus.",
      keywords = { "focus", "dot", "damage" }, get = getK("focus_dot"), set = setK("focus_dot") },
    { id = "icehud.focus_cast", pageId = PID, sectionId = "bars_focus", type = "checkbox",
      label = "Focus: cast damage", disabled = barOff("focus"),
      tooltip = "Damage of your cast aimed at the focus.",
      keywords = { "focus", "cast", "damage" }, get = getK("focus_cast"), set = setK("focus_cast") },
    { id = "icehud.focus_skull", pageId = PID, sectionId = "bars_focus", type = "checkbox",
      label = "Focus: kill icon", disabled = barOff("focus"),
      tooltip = "Kill icon for the focus.",
      keywords = { "focus", "skull", "kill" }, get = getK("focus_skull"), set = setK("focus_skull") },
  })

  -- Card 4: Target of Target (Experimental, collapsible)
  Reg.RegisterSection({
    id = "bars_targettarget", pageId = PID, title = "Target of Target (Experimental)", order = 4,
    layout = "grid2", collapsible = true, collapsedByDefault = true,
    note = "DoT damage is not offered here because DoT tracking only follows target, focus and nameplates. This bar refreshes on a light timer.",
    keywords = { "icehud", "target of target", "tot", "experimental", "cast", "skull", "heal" },
  })
  Reg.RegisterOptions({
    { id = "icehud.targettarget_enabled", pageId = PID, sectionId = "bars_targettarget", type = "checkbox",
      label = "Show on IceHUD target-of-target bar",
      tooltip = "Off by default; draws on IceHUD's TargetTargetHealth bar.",
      keywords = { "target of target", "tot", "enable" }, get = getK("targettarget_enabled"), set = setK("targettarget_enabled") },
    { id = "icehud.targettarget_hot", pageId = PID, sectionId = "bars_targettarget", type = "checkbox",
      label = "Target of target: HoT prediction", disabled = barOff("targettarget"),
      tooltip = "Your heals over time on target of target.",
      keywords = { "target of target", "hot" }, get = getK("targettarget_hot"), set = setK("targettarget_hot") },
    { id = "icehud.targettarget_incoming", pageId = PID, sectionId = "bars_targettarget", type = "checkbox",
      label = "Target of target: incoming heals", disabled = barOff("targettarget"),
      tooltip = "Incoming heals on target of target.",
      keywords = { "target of target", "incoming", "heal" }, get = getK("targettarget_incoming"), set = setK("targettarget_incoming") },
    { id = "icehud.targettarget_cast", pageId = PID, sectionId = "bars_targettarget", type = "checkbox",
      label = "Target of target: cast damage", disabled = barOff("targettarget"),
      tooltip = "Damage of a cast aimed at target of target.",
      keywords = { "target of target", "cast" }, get = getK("targettarget_cast"), set = setK("targettarget_cast") },
    { id = "icehud.targettarget_skull", pageId = PID, sectionId = "bars_targettarget", type = "checkbox",
      label = "Target of target: kill icon", disabled = barOff("targettarget"),
      tooltip = "Kill icon on target of target.",
      keywords = { "target of target", "skull", "kill" }, get = getK("targettarget_skull"), set = setK("targettarget_skull") },
  })

  -- Card 5: Segment Colors & Opacity
  Reg.RegisterSection({
    id = "colors", pageId = PID, title = "Segment Colors & Opacity", order = 5,
    note = "Segments use IceHUD's own bar texture, tinted with these colors and opacities.",
    keywords = { "color", "opacity", "alpha", "incoming", "hot", "dot", "cast" },
  })
  Reg.RegisterOptions({
    { id = "icehud.incomingColor", pageId = PID, sectionId = "colors", type = "color",
      label = "Incoming heals color", options = colorList,
      tooltip = "Color of the direct incoming-heal segment.",
      keywords = { "incoming", "heal", "color" }, get = getK("incomingColor"), set = setK("incomingColor") },
    { id = "icehud.incomingOpacity", pageId = PID, sectionId = "colors", type = "slider",
      label = "Incoming heals opacity", min = 0, max = 100, step = 5, suffix = "%",
      tooltip = "How opaque the incoming-heal segment is.",
      keywords = { "incoming", "heal", "opacity" }, get = getNum("incomingOpacity"), set = setK("incomingOpacity") },
    { id = "icehud.hotColor", pageId = PID, sectionId = "colors", type = "color",
      label = "HoT color", options = colorList,
      tooltip = "Color of the heal-over-time segment.",
      keywords = { "hot", "color" }, get = getK("hotColor"), set = setK("hotColor") },
    { id = "icehud.hotOpacity", pageId = PID, sectionId = "colors", type = "slider",
      label = "HoT opacity", min = 0, max = 100, step = 5, suffix = "%",
      tooltip = "How opaque the heal-over-time segment is.",
      keywords = { "hot", "opacity" }, get = getNum("hotOpacity"), set = setK("hotOpacity") },
    { id = "icehud.dotColor", pageId = PID, sectionId = "colors", type = "color",
      label = "DoT color", options = colorList,
      tooltip = "Color of the remaining DoT damage segment.",
      keywords = { "dot", "color" }, get = getK("dotColor"), set = setK("dotColor") },
    { id = "icehud.dotOpacity", pageId = PID, sectionId = "colors", type = "slider",
      label = "DoT opacity", min = 0, max = 100, step = 5, suffix = "%",
      tooltip = "How opaque the remaining DoT damage segment is.",
      keywords = { "dot", "opacity" }, get = getNum("dotOpacity"), set = setK("dotOpacity") },
    { id = "icehud.castColor", pageId = PID, sectionId = "colors", type = "color",
      label = "Cast color", options = colorList,
      tooltip = "Color of the pending cast damage segment.",
      keywords = { "cast", "color" }, get = getK("castColor"), set = setK("castColor") },
    { id = "icehud.castOpacity", pageId = PID, sectionId = "colors", type = "slider",
      label = "Cast opacity", min = 0, max = 100, step = 5, suffix = "%",
      tooltip = "How opaque the pending cast damage segment is.",
      keywords = { "cast", "opacity" }, get = getNum("castOpacity"), set = setK("castOpacity") },
  })

  -- Card 6: Kill Icon
  Reg.RegisterSection({
    id = "skull", pageId = PID, title = "Kill Icon", order = 6,
    keywords = { "skull", "kill", "lethal", "size", "dot", "cast" },
  })
  Reg.RegisterOptions({
    { id = "icehud.skullSize", pageId = PID, sectionId = "skull", type = "slider",
      label = "Skull size", min = 12, max = 48, step = 1,
      display = function(v) return math.floor(v + 0.5) .. " px" end,
      tooltip = "Size of the kill icon in pixels (default 22).",
      keywords = { "skull", "size", "kill icon" }, get = getNum("skullSize"), set = setK("skullSize") },
    { id = "icehud.skullDot", pageId = PID, sectionId = "skull", type = "checkbox",
      label = "Count DoT damage for the kill icon",
      tooltip = "The kill icon appears when DoT damage (and optionally cast damage) reaches current health.",
      keywords = { "skull", "dot", "kill" }, get = getK("skullDot"), set = setK("skullDot") },
    { id = "icehud.skullCast", pageId = PID, sectionId = "skull", type = "checkbox",
      label = "Count cast damage for the kill icon",
      tooltip = "Include pending cast damage in the kill-icon check.",
      keywords = { "skull", "cast", "kill" }, get = getK("skullCast"), set = setK("skullCast") },
    { id = "icehud.testBtn", pageId = PID, sectionId = "skull", type = "button",
      label = "Test overlays", buttonText = "Preview for 10 s",
      tooltip = "Shows sample overlays on IceHUD bars that have a unit for 10 seconds. Does not save anything.",
      keywords = { "test", "preview", "icehud" }, onClick = runIceHUDTest },
  })

  -- Card 7: Advanced Kill Icon Position Offsets
  Reg.RegisterSection({
    id = "skull_offsets", pageId = PID, title = "Advanced: Kill Icon Position", order = 7,
    advanced = true,
    note = "Offsets of the kill icon from the top center of each bar, in pixels. Negative Y moves it down over the bar.",
    keywords = { "skull", "offset", "position", "x", "y", "target", "focus" },
  })
  do
    local offsetOpts = {}
    for _, spec in ipairs({
      { key = "target",       label = "Target" },
      { key = "focus",        label = "Focus" },
      { key = "targettarget", label = "Target of target" },
    }) do
      offsetOpts[#offsetOpts + 1] = {
        id = "icehud." .. spec.key .. "_skullX",
        pageId = PID, sectionId = "skull_offsets", type = "slider",
        label = spec.label .. " X offset", min = -200, max = 200, step = 1,
        disabled = barOff(spec.key),
        tooltip = "Horizontal offset of the kill icon.",
        keywords = { "skull", "offset", "x", spec.key },
        get = getNum(spec.key .. "_skullX"), set = setK(spec.key .. "_skullX"),
      }
      offsetOpts[#offsetOpts + 1] = {
        id = "icehud." .. spec.key .. "_skullY",
        pageId = PID, sectionId = "skull_offsets", type = "slider",
        label = spec.label .. " Y offset", min = -200, max = 200, step = 1,
        disabled = barOff(spec.key),
        tooltip = "Vertical offset of the kill icon.",
        keywords = { "skull", "offset", "y", spec.key },
        get = getNum(spec.key .. "_skullY"), set = setK(spec.key .. "_skullY"),
      }
    end
    Reg.RegisterOptions(offsetOpts)
  end

  -- Card 8: Advanced Status & Compatibility
  Reg.RegisterSection({
    id = "status", pageId = PID, title = "Advanced: Status & Compatibility", order = 8,
    advanced = true,
    keywords = { "status", "bridge", "compatibility", "rotated", "icehud" },
  })
  Reg.RegisterOptions({
    { id = "icehud.noteSupported", pageId = PID, sectionId = "status", type = "note",
      label = "Supported IceHUD bar settings: normal (not rotated) vertical bars with standard bottom-to-top fill. Bars with Rotate bar, inverse/expand/reverse fill or masked fill are skipped on purpose so predictions never draw on the wrong edge." },
    { id = "icehud.noteBridge", pageId = PID, sectionId = "status", type = "note",
      label = "If the separate addon IceHUD_DIDP_Bridge is enabled, this built-in integration stands down automatically so two overlays never draw on the same bar." },
    { id = "icehud.noteCommands", pageId = PID, sectionId = "status", type = "note",
      label = "Commands: /upt icehud opens this page, /upt icehud test shows sample overlays for 10 seconds, /upt icehud status prints the bar states in chat." },
    { id = "icehud.statusLines", pageId = PID, sectionId = "status", type = "custom",
      label = "Live IceHUD Bar Status",
      tooltip = "Shows the detected IceHUD bar modules and their current overlay status.",
      keywords = { "status", "bars", "detected", "icehud" },
      buildCustom = function(holder, innerW)
        local fs = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 4, -2)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(true)
        local function refresh(w)
          local width = math.max(120, (w or innerW or 460) - 8)
          fs:SetWidth(width)
          local lines = type(M.StatusLines) == "function" and M.StatusLines() or {}
          fs:SetText(table.concat(lines, "\n"))
          local h = measureNoteHeight(fs, width) + 8
          holder:SetHeight(h)
          return h
        end
        return refresh(innerW), refresh
      end },
  })
end

if BIT.Art and type(BIT.Art.Subscribe) == "function" then
  BIT.Art.Subscribe(function()
    refreshPreviewControls()
    if previewRefresh then previewRefresh() end
  end)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
  BIT.Presets.Subscribe(function()
    refreshPreviewControls()
    if previewRefresh then previewRefresh() end
  end)
end
