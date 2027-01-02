-- UsefulPlatesAndTooltips module ShieldsInfo: declarative settings (/upt shields) and live preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local M = BIT.Module("ShieldsInfo")
local Reg = BIT.SettingsRegistry
local core = M._core
local ALPHA_MAX, ALPHA_MIN = core.ALPHA_MAX, core.ALPHA_MIN
local CAPABILITIES, DEFAULTS = core.CAPABILITIES, core.DEFAULTS
local FILL_TEXTURES, PRESETS = core.FILL_TEXTURES, core.PRESETS
local SAMPLE_ABSORB, SAMPLE_MAX = core.SAMPLE_ABSORB, core.SAMPLE_MAX
local buildShieldsPreview, clampAlpha = core.buildShieldsPreview, core.clampAlpha
local paintNumber, renderShieldsPreview = core.paintNumber, core.renderShieldsPreview
local restyleOverlays, styleOverlay = core.restyleOverlays, core.styleOverlay

local PREVIEW_WIDTH = 290
local PREVIEW_LAYOUT = BIT.Looks.PREVIEW_LAYOUT

local preview = { frame = "target", health = 100, absorb = SAMPLE_ABSORB * 100 / SAMPLE_MAX }

local FRAME_MOCKS = {
  { id = "player", label = "Player", caption = "Your player frame", name = "You", width = 224, height = 18, x = 21 },
  { id = "target", label = "Target", caption = "Your target frame", name = "Murloc Raider", width = 224, height = 18, x = 21 },
  { id = "party", label = "Party", caption = "A party frame", name = "Kaya", width = 192, height = 15, x = 37 },
  { id = "nameplate", label = "Nameplate", caption = "An enemy nameplate", name = "Murloc Raider", width = 214, height = 12, x = 26 },
}

local function findMock(id)
  for i = 1, #FRAME_MOCKS do
    if FRAME_MOCKS[i].id == id then return FRAME_MOCKS[i] end
  end
  return FRAME_MOCKS[1]
end

local previewControls = {}
local scene
local refreshPreview

local function refreshPreviewControls()
  for i = 1, #previewControls do
    if previewControls[i].Refresh then previewControls[i]:Refresh() end
  end
end

local function applyLiveSwitch()
  if type(M.Update) == "function" and (not BIT.IsRunning or BIT.IsRunning("ShieldsInfo")) then
    pcall(M.Update)
  end
end

local function changed()
  refreshPreviewControls()
  pcall(restyleOverlays)
  if refreshPreview then refreshPreview() end
end

local function styleChanged()
  pcall(restyleOverlays)
  changed()
end

local function percentText(v) return math.floor((tonumber(v) or 0) + 0.5) .. "%" end

local function clampPercent(v)
  if type(v) ~= "number" or v ~= v then return 0 end
  if v < 0 then return 0 end
  if v > 100 then return 100 end
  return v
end

local function s() return M.settings or DEFAULTS end

local function resolvedStyle()
  if type(BIT.Style) == "table" and type(BIT.Style.Resolve) == "function" then
    local ok, st = pcall(BIT.Style.Resolve, "ShieldsInfo")
    if ok and type(st) == "table" then return st end
  end
  return nil
end

local function absorbColor()
  local st = resolvedStyle()
  local c = st and type(st.colors) == "table" and st.colors.absorb or nil
  if type(c) == "table" then return c end
  return { 0.45, 0.75, 1, 1 }
end

local function currentAbsorbColorId()
  local looks = BIT.Looks
  local c = absorbColor()
  for _, entry in ipairs(looks.Palette) do
    if math.abs(entry.rgb[1] - c[1]) < 0.02 and math.abs(entry.rgb[2] - c[2]) < 0.02 and math.abs(entry.rgb[3] - c[3]) < 0.02 then
      return entry.id
    end
  end
  return looks.Hex(c[1], c[2], c[3])
end

local function setAbsorbColorId(id)
  local rgb = BIT.Looks and BIT.Looks.Rgb(id)
  if rgb and type(BIT.Style) == "table" and type(BIT.Style.Set) == "function" then
    pcall(BIT.Style.Set, "ShieldsInfo", "colors", { absorb = { rgb[1], rgb[2], rgb[3], absorbColor()[4] or 1 } })
  end
  changed()
end

local function applyPreset(preset)
  local vals = (BIT.Presets and type(BIT.Presets.ModuleValues) == "function"
    and BIT.Presets.ModuleValues(preset.id, "ShieldsInfo")) or preset.values
  for k, v in pairs(vals) do M.settings[k] = v end
  styleChanged()
  applyLiveSwitch()
end

local RESET_KEYS = {
  "player", "target", "focus", "targettarget", "party", "raid", "nameplates",
  "showNumber", "numberPosition", "numberSize",
  "fillTexture", "overlayAlpha", "shieldFx", "weakenedSoul",
}

---------------------------------------------------------------------------------------------
-- Live preview pane (mounted in Settings Dock)
---------------------------------------------------------------------------------------------

local function labelWidth(parent, text)
  local probe = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  probe:SetText(text)
  local width = probe:GetStringWidth() or 0
  probe:Hide()
  return width
end

local function buildLivePreview(pane)
  local SIDE = 12
  local CARD_WIDTH = PREVIEW_WIDTH - 2 * SIDE
  local SCENE_HEIGHT = 170
  local BAR_SEAT = 40
  previewControls = {}

  BIT.UI.PreviewHeader(pane, "Live preview", SIDE)

  scene = BIT.UI.Preview.Scene(pane, CARD_WIDTH, SCENE_HEIGHT)
  scene:SetPoint("TOP", pane, "TOP", 0, -10)
  scene.caption = scene:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  scene.kits = {
    player = BIT.UI.Preview.PlayerFrame(scene, { name = "You" }),
    target = BIT.UI.Preview.TargetFrame(scene, { name = "Murloc Raider" }),
    party = BIT.UI.Preview.PartyBar(scene, { name = "Kaya", width = 192 }),
    nameplate = BIT.UI.Preview.Nameplate(scene, { name = "Murloc Raider", width = 214 }),
  }
  for id, kit in pairs(scene.kits) do
    local m = findMock(id)
    kit.frame:SetPoint("BOTTOMLEFT", scene, "BOTTOMLEFT", m.x, BAR_SEAT)
    kit.frame:Hide()
  end
  scene.bar = scene.kits.target.bar
  scene.overlay = CreateFrame("StatusBar", nil, scene)
  scene.overlay:SetMinMaxValues(0, 100)
  scene.overlay:SetValue(clampPercent(preview.absorb))

  local function stopFX()
    if BIT.TextOverlay and scene._textBar then
      BIT.TextOverlay.Release(scene._textBar, "shield_preview")
      scene._textBar = nil
    end
    if BIT.LiquidFX then BIT.LiquidFX.Drop(scene) end
    if scene.scrollFx then scene.scrollFx:SetEnabled(false) end
    if scene.particlesFx then
      if scene.particlesFx.Stop then scene.particlesFx:Stop() else scene.particlesFx:SetEnabled(false) end
    end
    if scene.soulFx then scene.soulFx:SetPreviewCycle(false) end
  end

  local which = BIT.Looks.TryItHeader(pane, scene, 0, -12, "FRAME")
  local switch = CreateFrame("Frame", nil, pane)
  switch:SetSize(CARD_WIDTH, 22)
  switch:SetPoint("TOPLEFT", which, "BOTTOMLEFT", 0, -4)
  local switchButtons = {}
  local switchRow = {}
  local simulate
  local left = 0
  for i = 1, #FRAME_MOCKS do
    local m = FRAME_MOCKS[i]
    local label = BIT.L(m.label)
    local b = BIT.UI.Button(switch, label, 56, function()
      if simulate and simulate.Stop then simulate:Stop() end
      preview.frame = m.id
      changed()
    end)
    local width = math.max(56, math.ceil(labelWidth(switch, label)) + 18)
    b:SetSize(width, 20)
    b:SetPoint("TOPLEFT", switch, "TOPLEFT", left, 0)
    left = left + width + 3
    switchButtons[m.id] = b
  end
  function switchRow:Refresh()
    for id, b in pairs(switchButtons) do b:SetAlpha(id == preview.frame and 1 or 0.55) end
  end
  previewControls[#previewControls + 1] = switchRow

  local tryIt = BIT.Looks.TryItHeader(pane, switch, 0, -12)
  local health = BIT.Looks.Rows.Slider(pane, "Bar health", 0, 100, 1,
    function() return preview.health end,
    function(value)
      if simulate and simulate.Stop then simulate:Stop() end
      preview.health = value
      if refreshPreview then refreshPreview() end
    end,
    { layout = PREVIEW_LAYOUT, display = percentText,
      tooltip = "How full the mock health bar is, in % of its sample maximum.",
      register = function(r) previewControls[#previewControls + 1] = r end })
  health:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -6)

  local absorb = BIT.Looks.Rows.Slider(pane, "Shield absorb", 0, 100, 1,
    function() return preview.absorb end,
    function(value)
      if simulate and simulate.Stop then simulate:Stop() end
      preview.absorb = value
      if refreshPreview then refreshPreview() end
    end,
    { layout = PREVIEW_LAYOUT, display = percentText,
      tooltip = "How much of the bar the sample shield covers, in % of its sample maximum. The preview runs on this fixed sample number only.",
      register = function(r) previewControls[#previewControls + 1] = r end })
  absorb:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, 0)

  local saved, simHits, simShattered
  simulate = BIT.Looks.Simulate(pane, absorb, {
    x = 6, y = -8, length = 8,
    text = "Three hits land: the shield takes them first, then the health, and the shield breaks.",
    start = function()
      saved = { health = preview.health, absorb = preview.absorb }
      simHits, simShattered = 0, false
      if preview.frame == "player" and scene.soulFx and M.settings and M.settings.weakenedSoul then
        scene.soulFx:SetPreviewCycle(true)
      end
    end,
    frame = function(t)
      local hits = (t >= 1 and 1 or 0) + (t >= 2.5 and 1 or 0) + (t >= 4 and 1 or 0)
      local damage = hits * 15
      preview.absorb = math.max(0, 40 - damage)
      preview.health = math.max(0, 70 - math.max(0, damage - 40))
      refreshPreviewControls()
      if refreshPreview then refreshPreview() end
      if hits > simHits then
        simHits = hits
        if BIT.LiquidFX then BIT.LiquidFX.Splash(scene, 0.7) end
        local st = s()
        local frameKey = preview.frame == "nameplate" and "nameplates" or preview.frame
        if st[frameKey] ~= false and scene.particlesFx and st.shieldFx then
          if preview.absorb <= 0 and not simShattered then
            simShattered = true
            scene.particlesFx:TriggerShatter()
          else
            scene.particlesFx:TriggerAbsorb()
          end
        end
      end
    end,
    finish = function()
      if saved then preview.health, preview.absorb = saved.health, saved.absorb end
      if scene.soulFx and (preview.frame ~= "player" or not (M.settings and M.settings.weakenedSoul)) then
        scene.soulFx:SetPreviewCycle(false)
      end
      refreshPreviewControls()
      if refreshPreview then refreshPreview() end
    end,
  })

  BIT.UI.PreviewHint(pane, "The preview paints a fixed sample with the same painter as the live overlays; "
    .. "no live absorb is read here.", SIDE)

  refreshPreview = function()
    if type(scene) ~= "table" then return end
    pcall(function()
      local m = findMock(preview.frame)
      local kit = scene.kits[m.id] or scene.kits.target
      for id, other in pairs(scene.kits) do other.frame:SetShown(id == m.id) end
      scene.bar = kit.bar
      local hp = clampPercent(preview.health)
      local absPct = clampPercent(preview.absorb)
      kit.bar:SetMinMaxValues(0, 100)
      kit.bar:SetValue(hp)
      if kit.healthPercent then kit.healthPercent:SetText(string.format("%d%%", math.floor(hp + 0.5))) end
      if kit.healthValue then kit.healthValue:SetText(tostring(math.floor(hp * 10 + 0.5))) end
      scene.caption:SetText(BIT.L(m.caption))
      scene.caption:ClearAllPoints()
      scene.caption:SetPoint("TOPLEFT", kit.frame, "BOTTOMLEFT", 0, -6)
      scene.overlay:SetParent(kit.bar)
      scene.overlay:SetAllPoints(kit.bar)
      scene.overlay:SetFrameLevel((kit.bar:GetFrameLevel() or 0) + 1)
      BIT.UI.BarMask.ApplyToBar(scene.overlay, kit.bar, m.id ~= "nameplate")
      scene.overlay:SetMinMaxValues(0, 100)
      scene.overlay:SetValue(absPct)
      styleOverlay(scene.overlay)
      local st = s()
      local enabled = st[m.id == "nameplate" and "nameplates" or m.id] ~= false
      scene.overlay:SetShown(enabled)
      paintNumber(scene, scene.overlay, kit.bar, math.floor(absPct * 10 + 0.5),
        enabled and st.showNumber and (m.id == "player" or m.id == "target") or false)
      local sceneVisible = type(scene.IsVisible) ~= "function" or scene:IsVisible() == true
      local hasAbsorb = enabled and absPct > 0
      if BIT.TextOverlay then
        if scene._textBar and scene._textBar ~= kit.bar then
          BIT.TextOverlay.Release(scene._textBar, "shield_preview")
          scene._textBar = nil
        end
        if sceneVisible and hasAbsorb then
          local strata = type(kit.bar.GetFrameStrata) == "function" and kit.bar:GetFrameStrata() or nil
          BIT.TextOverlay.Hold(kit.bar, "shield_preview", strata, (kit.bar:GetFrameLevel() or 0) + 5)
          scene._textBar = kit.bar
        elseif scene._textBar then
          BIT.TextOverlay.Release(scene._textBar, "shield_preview")
          scene._textBar = nil
        end
      end
      if BIT.BarFX then
        if not sceneVisible then stopFX(); return end
        local fillTex = scene.overlay:GetStatusBarTexture()
        local texId = st.fillTexture or st.texture
        local maskTarget = m.id ~= "nameplate" and kit.bar or false
        local liquid = core.syncShieldLiquid(scene, scene.overlay, maskTarget or nil, hasAbsorb, false)
        local wantScroll = hasAbsorb and not liquid and type(texId) == "string" and texId:sub(1, 3) == "fx_"
          and not (BIT.GlobalReducedMotion and BIT.GlobalReducedMotion())
          and fillTex ~= nil and type(BIT.BarFX.AttachScroll) == "function"
        if wantScroll then
          local entry = core.chosenFill and core.chosenFill() or nil
          local path = (entry and type(entry.path) == "string" and entry.path) or (BIT.WHITE or "Interface\\Buttons\\WHITE8X8")
          local sr, sg, sb, baseAlpha = 0.55, 0.86, 1.0, 0.62
          if core.resolveShieldScrollColor then sr, sg, sb, baseAlpha = core.resolveShieldScrollColor(entry) end
          if not scene.scrollFx then
            local okS, sc = pcall(BIT.BarFX.AttachScroll, scene.overlay, fillTex, path, {
              layerHost = scene.overlay, barHost = kit.bar, maskBar = maskTarget or nil,
              blend = "ADD", parallax = true, speedU = 0.035, speedV = 0.01, levelOffset = 1,
            })
            if okS then scene.scrollFx = sc end
          end
          if scene.scrollFx then
            scene.scrollFx:SetHost(scene.overlay, scene.overlay, kit.bar)
            scene.scrollFx:SetSpan(fillTex, kit.bar)
            scene.scrollFx:SetMask(maskTarget or nil)
            scene.scrollFx:SetTexture(path)
            scene.scrollFx:SetSpeed(0.035, 0.01)
            scene.scrollFx:SetColor(sr, sg, sb, baseAlpha * 0.25)
            scene.scrollFx:SetEnabled(true)
          end
        elseif scene.scrollFx then
          scene.scrollFx:SetEnabled(false)
        end
        if st.shieldFx and fillTex then
          if not scene.particlesFx then
            scene.particlesFx = BIT.BarFX.AttachParticles(kit.bar, { barHost = kit.bar, maskBar = maskTarget or nil, anchorTex = fillTex, direction = "right", style = "shield", levelOffset = 4, preview = true })
          end
          scene.particlesFx:SetHost(kit.bar, nil, kit.bar, nil, maskTarget)
          scene.particlesFx:SetAnchor(fillTex, "right")
          if liquid then scene.particlesFx:SetIcon("shield", fillTex) else scene.particlesFx:ClearIcons() end
          scene.particlesFx:SetEnabled(hasAbsorb)
        elseif scene.particlesFx then
          scene.particlesFx:SetEnabled(false)
        end
        if st.weakenedSoul and m.id == "player" then
          if not scene.soulFx then
            scene.soulFx = BIT.BarFX.AttachWeakenedSoul(kit.bar, { preview = true, levelOffset = 5 })
          end
          if not scene.soulFx.previewCycle then scene.soulFx:SetPreviewCycle(true) end
        elseif scene.soulFx then
          scene.soulFx:SetPreviewCycle(false)
        end
      end
    end)
  end

  refreshPreviewControls()
  refreshPreview()

  return {
    refresh = function() refreshPreviewControls(); refreshPreview() end,
    onShow = function() refreshPreviewControls(); refreshPreview() end,
    onHide = function()
      if simulate and simulate.Stop then simulate:Stop() end
      stopFX()
    end,
    stop = function() if simulate and simulate.Stop then simulate:Stop() end end,
  }
end

---------------------------------------------------------------------------------------------
-- Hub metadata + Declarative Page & Option Registry
---------------------------------------------------------------------------------------------

if BIT.RegisterTab then
  BIT.RegisterTab("ShieldsInfo", {
    defaults = DEFAULTS,
    buildPreview = buildShieldsPreview,
    previewRender = renderShieldsPreview,
    usesStyle = true,
    capabilities = CAPABILITIES,
    title = "Shields",
    summary = "The remaining absorb of a shield on your frames and nameplates.",
  })
  BIT.tabWords.shields = "ShieldsInfo"
end

if type(BIT.Style) == "table" and type(BIT.Style.Subscribe) == "function" then
  pcall(BIT.Style.Subscribe, "ShieldsInfo", function() pcall(changed) end)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
  BIT.Presets.Subscribe(function() pcall(changed) end)
end

if Reg then
  local PID = "healthbars.shields"

  local function frameCheck(key, label, tooltip, kw)
    return {
      id = "shields." .. key, pageId = PID, sectionId = "where", type = "checkbox",
      label = label, tooltip = tooltip, keywords = kw,
      get = function() return s()[key] end,
      set = function(v) M.settings[key] = v; changed(); applyLiveSwitch() end,
    }
  end

  local function numberHostOn()
    local st = s()
    return st.player ~= false or st.target ~= false or st.focus ~= false
  end
  local function numberOn()
    return s().showNumber and numberHostOn()
  end
  local function primaryShieldOn()
    local st = s()
    return st.player ~= false or st.target ~= false or st.focus ~= false
      or st.party ~= false or st.raid ~= false or st.nameplates ~= false
  end

  Reg.RegisterPage({
    id = PID,
    groupId = "healthbars",
    title = "Absorb Shields",
    subtitle = "The remaining absorb of a shield on your unit frames and nameplates.",
    order = 4,
    moduleName = "ShieldsInfo",
    legacyTabName = "ShieldsInfo",
    tabWords = { "shields", "shieldsinfo", "absorb" },
    previewBuilder = buildLivePreview,
    presets = {
      list = PRESETS,
      tooltip = "Updates fill style, opacity, absorb number and shield animations; your frame switches stay.",
      apply = applyPreset,
    },
    resetLabel = "Reset section",
    onReset = function()
      for _, k in ipairs(RESET_KEYS) do M.settings[k] = DEFAULTS[k] end
      if type(BIT.Style) == "table" and type(BIT.Style.RemoveColor) == "function" then
        pcall(BIT.Style.RemoveColor, "ShieldsInfo", "absorb")
      end
      styleChanged()
      applyLiveSwitch()
    end,
  })

  -- Section 1: Where to Show (2-column grid)
  Reg.RegisterSection({
    id = "where",
    pageId = PID,
    title = "Where to Show",
    order = 1,
    layout = "grid2",
    keywords = { "shield", "absorb", "player", "target", "focus", "party", "raid", "nameplate", "where" },
  })
  Reg.RegisterOptions({
    frameCheck("player", "Show on player frame", "The shield over your own health bar.", { "player", "shield" }),
    frameCheck("target", "Show on target frame", "The shield over your target's health bar.", { "target", "shield" }),
    frameCheck("focus", "Show on focus frame", "The shield over your focus's health bar.", { "focus", "shield" }),
    frameCheck("targettarget", "Show on target of target frame", "The shield over Blizzard's small target-of-target health bar (no absorb number there).", { "target of target", "tot", "shield" }),
    frameCheck("party", "Show on party frames", "The shields over classic and compact party member frames.", { "party", "shield" }),
    frameCheck("raid", "Show on raid frames", "The shields over compact raid member frames.", { "raid", "shield" }),
    frameCheck("nameplates", "Show on nameplates", "The shields over every accessible nameplate.", { "nameplate", "plates", "shield" }),
  })

  -- Section 2: Fill, Color & Animations
  Reg.RegisterSection({
    id = "visuals",
    pageId = PID,
    title = "Fill, Color & Animations",
    order = 2,
    keywords = { "fill", "texture", "opacity", "alpha", "absorb color", "shatter", "sparks", "weakened soul", "priest" },
  })
  Reg.RegisterOptions({
    { id = "shields.fillTexture", pageId = PID, sectionId = "visuals", type = "dropdown", label = "Fill style",
      options = function() return FILL_TEXTURES end,
      tooltip = "The fill art of the shield overlay: patterns, glass and bevel shadings, Blizzard's bar textures, the shield art and every LibSharedMedia texture; the absorb color tints them.",
      keywords = { "fill", "texture", "shield", "cracks", "stripes" },
      get = function() return s().fillTexture end,
      set = function(id) M.settings.fillTexture = id; styleChanged() end },
    { id = "shields.overlayAlpha", pageId = PID, sectionId = "visuals", type = "slider", label = "Fill opacity",
      min = ALPHA_MIN, max = ALPHA_MAX, step = 0.05, format = function(v) return percentText(v * 100) end,
      tooltip = "How solid the shield fill is. 100% is solid; lower lets the health bar under it show through.",
      keywords = { "opacity", "alpha", "transparency", "shield" },
      get = function() return clampAlpha(s().overlayAlpha) end,
      set = function(v) M.settings.overlayAlpha = clampAlpha(v); styleChanged() end },
    { id = "shields.absorbColor", pageId = PID, sectionId = "visuals", type = "color", label = "Absorb color",
      tooltip = "The color of the shield fill: the shared appearance's absorb color.",
      keywords = { "color", "absorb", "shield" },
      get = currentAbsorbColorId, set = setAbsorbColorId },
    { id = "shields.shieldFx", pageId = PID, sectionId = "visuals", type = "checkbox", label = "Absorb spark flash & glass shatter",
      disabled = function() return not primaryShieldOn() end,
      tooltip = "Flashes the rim with sparks when the shield absorbs a hit and shatters into glass shards when it breaks (player, target, focus, party and nameplates).",
      keywords = { "fx", "shatter", "glass", "spark", "animation", "shield" },
      get = function() return s().shieldFx end,
      set = function(v) M.settings.shieldFx = v; changed(); applyLiveSwitch() end },
    { id = "shields.weakenedSoul", pageId = PID, sectionId = "visuals", type = "checkbox", label = "Weakened Soul 15s recovery (priests)",
      disabled = function()
        return s().player == false or (BIT.PlayerClass and BIT.PlayerClass() ~= "PRIEST") or (BIT.IsRetail and BIT.IsRetail()) or false
      end,
      tooltip = "Priests only: an ashen-to-gold 15-second recovery on your health bar after Power Word: Shield, flashing when you can be shielded again.",
      keywords = { "weakened soul", "priest", "power word shield", "pws", "recovery", "15s" },
      get = function() return s().weakenedSoul end,
      set = function(v) M.settings.weakenedSoul = v; changed(); applyLiveSwitch() end },
  })

  -- Section 3: Absorb Number
  Reg.RegisterSection({
    id = "numbers",
    pageId = PID,
    title = "Absorb Number",
    order = 3,
    keywords = { "number", "amount", "text", "size", "position", "absorb" },
  })
  Reg.RegisterOptions({
    { id = "shields.showNumber", pageId = PID, sectionId = "numbers", type = "checkbox", label = "Show the absorb number",
      disabled = function() return not numberHostOn() end,
      tooltip = "How much absorb is left, as a number on the player, target and focus health bars. It also shows in combat. Party, raid and nameplate bars are too small for it.",
      keywords = { "number", "absorb", "text", "combat" },
      get = function() return s().showNumber end,
      set = function(v) M.settings.showNumber = v; changed(); applyLiveSwitch() end },
    { id = "shields.numberPosition", pageId = PID, sectionId = "numbers", type = "dropdown", indent = 1, label = "Number position",
      disabled = function() return not numberOn() end,
      options = {
        { id = "left", label = "Left end of the bar" },
        { id = "center", label = "Middle of the bar" },
        { id = "right", label = "Right end of the bar" },
      },
      keywords = { "number position", "left", "center", "right" },
      get = function() return s().numberPosition end,
      set = function(id) M.settings.numberPosition = id; changed() end },
    { id = "shields.numberSize", pageId = PID, sectionId = "numbers", type = "slider", indent = 1, label = "Number size",
      min = 8, max = 18, step = 1, suffix = " px",
      disabled = function() return not numberOn() end,
      keywords = { "number size", "font size", "px" },
      get = function() return math.max(8, math.min(18, tonumber(s().numberSize) or DEFAULTS.numberSize)) end,
      set = function(v) M.settings.numberSize = math.max(8, math.min(18, tonumber(v) or DEFAULTS.numberSize)); changed() end },
  })

  -- Section 4: Advanced Shared Appearance Override
  Reg.RegisterSection({
    id = "appearance",
    pageId = PID,
    title = "Advanced: Shared Appearance",
    order = 4,
    advanced = true,
    note = "Shield fill style and animations are above. The shared appearance editor below overrides color, opacity, font family and outline; live shield number size uses the Number size slider above.",
    keywords = { "appearance", "font", "outline", "opacity", "palette", "rgb" },
  })
  Reg.RegisterOption({
    id = "shields.appearanceEditor",
    pageId = PID,
    sectionId = "appearance",
    type = "custom",
    label = "Shields appearance override (font, opacity, RGB)",
    tooltip = "Per-module override for ShieldsInfo opacity, font, outline and palette roles.",
    keywords = { "appearance", "font", "opacity", "palette", "rgb", "shield" },
    buildCustom = function(holder, width, ctx)
      if type(BIT.UI.Appearance) ~= "function" then return 20 end
      local caps = {
        roles = CAPABILITIES.roles, shapes = false, geometry = false, border = false,
        font = true, scale = false, opacity = true, width = math.max(360, width), hideSample = true,
      }
      local ok, editor = pcall(BIT.UI.Appearance, holder, "ShieldsInfo", caps, changed)
      if not ok or type(editor) ~= "table" then return 20 end
      editor:SetPoint("TOPLEFT", 0, 0)
      editor.onLayout = function()
        holder:SetHeight(math.max(40, editor:GetHeight() or 120))
        if ctx and ctx.relayout then ctx.relayout() end
      end
      return math.max(40, editor:GetHeight() or 120), function()
        if editor.Refresh then editor:Refresh() end
        return math.max(40, editor:GetHeight() or 120)
      end
    end,
  })
end
