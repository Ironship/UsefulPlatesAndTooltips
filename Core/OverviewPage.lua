-- UsefulPlatesAndTooltips: Overview & Quick Style + Global Bar Appearance pages.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Visual Quick Setup dashboard: 3 clickable Visual Preset cards (Minimal / Classic / Juicy) with
-- mini bar previews, segmented Art Style bar (Stylized 2D / Pixel Art / Classic), inline Reduced
-- Motion pill, 2-column Module Matrix tiles with Open -> jump links, and shared BIT.Style editor.

local _, BIT = ...
local Reg = BIT and BIT.SettingsRegistry
if not Reg then return end

local function anyModulePending()
  if type(BIT.HubModuleOrder) ~= "function" then return false end
  for _, name in ipairs(BIT.HubModuleOrder()) do
    if (BIT.state[name] == "on") ~= BIT.IsSwitchedOn(name) then return true end
  end
  return false
end

local function profilePending()
  return BIT.Profiles and type(BIT.Profiles.PendingReload) == "function" and BIT.Profiles.PendingReload() or false
end

local ART_PREVIEW_SLOTS = {
  { slot = "deadZoneSkull" },
  { slot = "rangeIn" },
  { slot = "rangeOut" },
  { slot = "arrowUp", flipUp = true },
  { slot = "arrowDown" },
  { slot = "comboOrb" },
}

local function buildQuickStyleCard(holder, innerW, ctx)
  local UI = BIT.UI
  local F = UI.SURFACE
  local Presets = BIT.Presets
  local order = (Presets and Presets.ORDER) or { "minimal", "classic", "juicy" }
  local cardGap = 10
  local cardW = math.max(220, math.floor((innerW - 2 * cardGap) / 3))
  local cardH = 282

  local presetCards = {}
  local artButtons = {}
  local artIcons = {}
  local motionPill, liquidPill

  local function paint()
    local activePreset = Presets and Presets.Get and Presets.Get() or "classic"
    for _, pf in ipairs(presetCards) do
      if type(pf.SetSelected) == "function" then
        pf:SetSelected(pf._presetId == activePreset)
      end
    end

    local activeArt = BIT.Art and BIT.Art.Get and BIT.Art.Get() or "2d"
    for _, ab in ipairs(artButtons) do
      ab:SetKind(ab.artId == activeArt and "active" or "subtle")
    end

    if BIT.Art and type(BIT.Art.Texture) == "function" then
      local flipUp = type(BIT.Art.ArrowFlipUp) == "function" and BIT.Art.ArrowFlipUp(activeArt) or false
      for _, entry in ipairs(artIcons) do
        local tex = BIT.Art.Texture(entry.slot, activeArt)
        if tex then
          entry.tex:SetTexture(tex)
          if entry.flipUp and flipUp then
            entry.tex:SetTexCoord(0, 1, 1, 0)
          else
            entry.tex:SetTexCoord(0, 1, 0, 1)
          end
          entry.tex:Show()
        else
          entry.tex:Hide()
        end
      end
    end

    if motionPill then
      motionPill:SetChecked(type(BIT.GlobalReducedMotion) == "function" and BIT.GlobalReducedMotion() == true)
    end
    if liquidPill then liquidPill:SetChecked(BIT.LiquidFX.Wanted()) end
  end

  local function applyPreset(id)
    if Presets and Presets.Apply then Presets.Apply(id) end
    paint()
    if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
  end

  for i, id in ipairs(order) do
    local x = (i - 1) * (cardW + cardGap)
    local pf
    if Presets and type(Presets.BuildCard) == "function" then
      pf = Presets.BuildCard(holder, id, x, cardW, cardH, applyPreset, nil, {
        yOffset = -2,
        flat = true,
        compact = true,
        activeBadge = true,
      })
    else
      pf = CreateFrame("Button", nil, holder)
      pf:SetSize(cardW, cardH)
      pf:SetPoint("TOPLEFT", holder, "TOPLEFT", x, -2)
      pf._presetId = id
    end
    presetCards[i] = pf
  end

  -- Drive live animated previews only while Overview is visible (stops on page switch or window hide).
  local animTick = 0
  local function setRunning(on)
    for i = 1, #presetCards do
      local c = presetCards[i]
      if type(c.SetAnimationsRunning) == "function" then pcall(c.SetAnimationsRunning, c, on) end
    end
  end
  holder:SetScript("OnUpdate", function(_, elapsed)
    animTick = animTick + (elapsed or 0)
    if animTick < 0.033 then return end
    local dt = math.min(animTick, 0.05)
    animTick = 0
    for i = 1, #presetCards do
      local c = presetCards[i]
      if type(c.StepPreview) == "function" then pcall(c.StepPreview, c, dt) end
    end
  end)
  holder:SetScript("OnShow", function()
    setRunning(true)
    paint()
  end)
  holder:SetScript("OnHide", function()
    setRunning(false)
  end)
  if holder:IsShown() then setRunning(true) end

  -- Bottom row: Segmented Art Style bar + live icon preview strip + inline Reduced Motion pill
  local rule = holder:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", 0, -(cardH + 12))
  rule:SetPoint("TOPRIGHT", 0, -(cardH + 12))
  rule:SetColorTexture(F.borderSoft[1], F.borderSoft[2], F.borderSoft[3], F.borderSoft[4])

  local bottomRow = CreateFrame("Frame", nil, holder)
  bottomRow:SetPoint("TOPLEFT", 0, -(cardH + 20))
  bottomRow:SetPoint("TOPRIGHT", 0, -(cardH + 20))
  bottomRow:SetHeight(28)

  local artLbl = bottomRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  artLbl:SetPoint("LEFT", 2, 0)
  artLbl:SetText(BIT.L("Art style"))

  local artList = (BIT.Art and type(BIT.Art.List) == "function" and BIT.Art.List()) or {
    { id = "2d", label = "Stylized 2D" },
    { id = "pixel", label = "Pixel Art" },
    { id = "classic", label = "Classic" },
  }
  local prevAnchor = artLbl
  for _, entry in ipairs(artList) do
    local ab = UI.FlatButton(bottomRow, entry.literal and entry.label or BIT.L(entry.label), 92, function()
      if BIT.Art and BIT.Art.Set then BIT.Art.Set(entry.id) end
      paint()
      if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
    end, { height = 24, kind = "subtle" })
    ab.artId = entry.id
    ab:Fit(72, 128)
    ab:SetPoint("LEFT", prevAnchor, "RIGHT", prevAnchor == artLbl and 10 or 4, 0)
    artButtons[#artButtons + 1] = ab
    prevAnchor = ab
  end

  local iconAnchor = prevAnchor
  for i, spec in ipairs(ART_PREVIEW_SLOTS) do
    local tex = bottomRow:CreateTexture(nil, "ARTWORK")
    tex:SetSize(18, 18)
    tex:SetPoint("LEFT", iconAnchor, "RIGHT", i == 1 and 12 or 5, 0)
    artIcons[i] = { tex = tex, slot = spec.slot, flipUp = spec.flipUp }
    iconAnchor = tex
  end

  motionPill = UI.TogglePill(bottomRow, function(_, on)
    if type(BIT.SetGlobalReducedMotion) == "function" then BIT.SetGlobalReducedMotion(on) end
  end)
  motionPill:SetPoint("RIGHT", bottomRow, "RIGHT", -2, 0)

  local motionLbl = bottomRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  motionLbl:SetPoint("RIGHT", motionPill, "LEFT", -8, 0)
  motionLbl:SetText(BIT.L("Global reduced motion (bar FX)"))

  local totalH = cardH + 54
  if BIT.LiquidFX then
    -- A row of its own: the switch people look for when they want the bars to move.
    local liquidRow = CreateFrame("Frame", nil, holder)
    liquidRow:SetPoint("TOPLEFT", bottomRow, "BOTTOMLEFT", 0, -4)
    liquidRow:SetPoint("TOPRIGHT", bottomRow, "BOTTOMRIGHT", 0, -4)
    liquidRow:SetHeight(24)
    liquidPill = UI.TogglePill(liquidRow, function(_, on)
      BIT.LiquidFX.SetOn(on)
      if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
    end)
    liquidPill:SetPoint("LEFT", liquidRow, "LEFT", 2, 0)
    local liquidLbl = liquidRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    liquidLbl:SetPoint("LEFT", liquidPill, "RIGHT", 8, 0)
    liquidLbl:SetText(BIT.L("Liquid animations"))
    local liquidTip = liquidRow:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    liquidTip:SetPoint("LEFT", liquidLbl, "RIGHT", 10, 0)
    liquidTip:SetPoint("RIGHT", liquidRow, "RIGHT", -2, 0)
    liquidTip:SetJustifyH("LEFT")
    liquidTip:SetWordWrap(false)
    liquidTip:SetText(BIT.L("DoTs, casts and heals flow as fire, frost, blood or shadow. Still while reduced motion is on."))
    totalH = totalH + 28
  end

  BIT._refreshOverviewStyle = paint
  paint()
  return totalH, function(w)
    if w and w > 240 then
      local nw = math.max(220, math.floor((w - 2 * cardGap) / 3))
      for i, pf in ipairs(presetCards) do
        pf:SetWidth(nw)
        pf:ClearAllPoints()
        pf:SetPoint("TOPLEFT", holder, "TOPLEFT", (i - 1) * (nw + cardGap), -2)
      end
    end
    paint()
    return totalH
  end
end

local function buildModuleMatrixCard(holder, innerW, ctx)
  local UI = BIT.UI
  local modNames = type(BIT.HubModuleOrder) == "function" and BIT.HubModuleOrder() or {}
  local gapX, gapY = 10, 5
  local tileH = 36
  local cols = 2
  local tileW = math.max(160, math.floor((innerW - gapX) / cols))
  local tiles = {}

  -- Compact top action bar inside matrix card so all 12 modules + actions fit with zero scrolling!
  local btnEnableAll = UI.FlatButton(holder, BIT.L("Enable all"), 84, function()
    if profilePending() then return end
    for _, modName in ipairs(modNames) do
      BIT.SetSwitchedOn(modName, true)
      if BIT.SyncModuleSwitch then BIT.SyncModuleSwitch(modName, true) end
    end
    if BIT._refreshOverviewModules then BIT._refreshOverviewModules() end
    if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
  end, { height = 20, kind = "ghost" })
  btnEnableAll:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)

  local btnDisableAll = UI.FlatButton(holder, BIT.L("Disable all"), 84, function()
    if profilePending() then return end
    for _, modName in ipairs(modNames) do
      BIT.SetSwitchedOn(modName, false)
      if BIT.SyncModuleSwitch then BIT.SyncModuleSwitch(modName, false) end
    end
    if BIT._refreshOverviewModules then BIT._refreshOverviewModules() end
    if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
  end, { height = 20, kind = "ghost" })
  btnDisableAll:SetPoint("LEFT", btnEnableAll, "RIGHT", 6, 0)

  local tipText = holder:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  tipText:SetPoint("LEFT", btnDisableAll, "RIGHT", 12, 0)
  tipText:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
  tipText:SetJustifyH("LEFT")
  tipText:SetWordWrap(false)
  tipText:SetText(BIT.L("Toggle switches take full effect after /reload."))

  local gridTop = 26

  local function refreshTiles()
    local locked = profilePending()
    for _, t in ipairs(tiles) do
      local on = BIT.IsSwitchedOn(t.modName)
      local running = BIT.state[t.modName] == "on"
      local pending = (on ~= running)
      t.pill:SetChecked(on)
      t.pill:SetEnabled(not locked)
      t.frame:SetAlpha(locked and 0.55 or (on and 1 or 0.72))
      if pending then
        t.desc:SetText("|cffffcb40" .. BIT.L("Changes take effect after a reload of the interface.") .. "|r")
      elseif not on then
        t.desc:SetText(BIT.L("Switched off."))
      else
        t.desc:SetText(t.summary)
      end
    end
  end

  for i, modName in ipairs(modNames) do
    local tab = BIT.tabs and BIT.tabs[modName] or {}
    local page = nil
    for _, p in ipairs(Reg.GetAllPages()) do
      if p.moduleName == modName then page = p; break end
    end
    local disp = page and (page.literalTitle and page.title or BIT.L(page.title))
      or (type(BIT.ModuleDisplayName) == "function" and BIT.ModuleDisplayName(modName) or modName)
    local rawSum = (page and page.subtitle) or tab.summary or ""
    local summary = rawSum ~= "" and BIT.L(rawSum) or ""

    local col = (i - 1) % cols
    local row = math.floor((i - 1) / cols)
    local f = CreateFrame("Frame", nil, holder, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(tileW, tileH)
    f:SetPoint("TOPLEFT", holder, "TOPLEFT", col * (tileW + gapX), -(gridTop + row * (tileH + gapY)))
    UI.Backdrop(f, nil, 0.5)

    local pill = UI.TogglePill(f, function(_, v)
      BIT.SetSwitchedOn(modName, v)
      if BIT.SyncModuleSwitch then BIT.SyncModuleSwitch(modName, v) end
      refreshTiles()
      if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
    end)
    pill:SetPoint("LEFT", 7, 0)

    local openBtn = UI.FlatButton(f, BIT.L("Open") .. " >", 58, function()
      if ctx and ctx.openPage then ctx.openPage(page and page.id or modName) end
    end, { height = 20, kind = "ghost" })
    openBtn:Fit(54, 78)
    openBtn:SetPoint("RIGHT", -8, 0)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", pill, "TOPRIGHT", 5, 1)
    title:SetPoint("RIGHT", openBtn, "LEFT", -8, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(disp)

    local desc = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    desc:SetPoint("BOTTOMLEFT", pill, "BOTTOMRIGHT", 5, -1)
    desc:SetPoint("RIGHT", openBtn, "LEFT", -8, 0)
    desc:SetJustifyH("LEFT")
    desc:SetWordWrap(false)
    desc:SetTextColor(0.6, 0.6, 0.6)
    desc:SetText(summary)

    tiles[i] = { frame = f, pill = pill, desc = desc, modName = modName, summary = summary }
  end

  local numRows = math.ceil(#modNames / cols)
  BIT._refreshOverviewModules = refreshTiles
  refreshTiles()
  local totalH = gridTop + numRows * (tileH + gapY) + 2
  return totalH, function(w)
    if w and w > 240 then
      local nw = math.max(160, math.floor((w - gapX) / cols))
      for i, t in ipairs(tiles) do
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        t.frame:SetWidth(nw)
        t.frame:ClearAllPoints()
        t.frame:SetPoint("TOPLEFT", holder, "TOPLEFT", col * (nw + gapX), -(gridTop + row * (tileH + gapY)))
      end
    end
    refreshTiles()
    return totalH
  end
end

BIT._refreshOverviewPage = function()
  if BIT._refreshOverviewStyle then BIT._refreshOverviewStyle() end
  if BIT._refreshOverviewModules then BIT._refreshOverviewModules() end
end

---------------------------------------------------------------------------------------------
-- Page 1.1: Overview & Quick Setup Dashboard
---------------------------------------------------------------------------------------------

Reg.RegisterPage({
  id = "overview.dashboard",
  groupId = "overview",
  title = "Quick Setup & Dashboard",
  subtitle = "Pick a global visual preset, switch icon art style, or enable and jump straight into any module.",
  order = 1,
  plain = true,
  tabWords = { "overview", "style", "home", "dashboard" },
  testAction = {
    label = "Preset gallery...",
    tooltip = "Compare Minimal, Classic and Juicy side by side with live animated unit frame and nameplate previews.",
    run = function()
      if BIT.Presets and BIT.Presets.OpenPicker then BIT.Presets.OpenPicker(false) end
    end,
  },
})

Reg.RegisterSection({
  id = "quick_style",
  pageId = "overview.dashboard",
  title = "Visual Preset & Art Style",
  order = 1,
  keywords = { "preset", "juicy", "minimal", "classic", "art", "pixel", "2d", "theme", "style", "reduced motion" },
})

Reg.RegisterOption({
  id = "overview.quickStyleCards",
  pageId = "overview.dashboard",
  sectionId = "quick_style",
  type = "custom",
  label = "Visual preset, Art style & Reduced motion",
  tooltip = "Choose Minimal, Classic or Juicy across all modules, switch 2D / Pixel / Classic art style, or toggle global reduced motion.",
  keywords = { "preset", "juicy", "minimal", "classic", "art style", "2d", "stylized", "pixel", "reduced motion", "theme" },
  buildCustom = buildQuickStyleCard,
})

Reg.RegisterSection({
  id = "module_matrix",
  pageId = "overview.dashboard",
  title = "Modules in This Profile",
  order = 2,
  note = function()
    if profilePending() then
      return BIT.L("Type /reload to edit the newly selected profile.")
    elseif anyModulePending() then
      return BIT.L("Changes take effect after a reload of the interface.")
    end
    return BIT.L("Tick which modules run in this profile.")
  end,
  literalNote = true,
  keywords = { "modules", "enable", "disable", "toggle", "matrix", "enable all", "disable all" },
})

Reg.RegisterOption({
  id = "overview.moduleMatrix",
  pageId = "overview.dashboard",
  sectionId = "module_matrix",
  type = "custom",
  label = "Enable or disable modules",
  tooltip = "Toggle any module on or off for this profile, or jump straight to its settings page.",
  keywords = { "modules", "enable all", "disable all", "toggle", "switch", "dotinfo", "cast", "heals", "shields", "glow", "range" },
  buildCustom = buildModuleMatrixCard,
})

---------------------------------------------------------------------------------------------
-- Page 1.2: Global Bar Appearance (shared BIT.Style scope "*")
---------------------------------------------------------------------------------------------

local function globalStyle()
  return BIT.Style and BIT.Style.Resolve(nil) or {}
end

local function setGlobalStyle(key, val)
  if BIT.Style and BIT.Style.Set then BIT.Style.Set("*", key, val) end
end

local OUTLINE_CHOICES = {
  { id = "NONE",         label = "None" },
  { id = "OUTLINE",      label = "Outline" },
  { id = "THICKOUTLINE", label = "Thick outline" },
}

local SHAPE_CHOICES = {
  { id = "segments", label = "Segments" },
  { id = "bar",      label = "Bar" },
  { id = "dots",     label = "Dots" },
  { id = "diamond",  label = "Diamond" },
}

Reg.RegisterPage({
  id = "overview.appearance",
  groupId = "overview",
  title = "Global Bar Appearance",
  subtitle = "Shared opacity, marker geometry, font, outline and palette inherited by modules unless overridden.",
  order = 2,
  plain = true,
  tabWords = { "appearance", "look", "looks" },
  resetLabel = "Reset shared appearance",
  resetConfirm = "Reset the shared global appearance (all modules) to product defaults? Per-module gameplay settings stay untouched.",
  onReset = function()
    if BIT.Style and BIT.Style.Reset then BIT.Style.Reset("*") end
  end,
})

Reg.RegisterSection({
  id = "shared_basics",
  pageId = "overview.appearance",
  title = "Shared Typography & Geometry",
  order = 1,
  note = "Modules that use the shared appearance layer (Shields, ResourceDing, Hunter Range, previews) inherit these defaults. Individual bar textures (77 fill patterns + LibSharedMedia) live on each Health Bars page.",
  keywords = { "appearance", "font", "outline", "opacity", "scale", "shape", "thickness", "gap", "border", "texture", "fill" },
})

Reg.RegisterOptions({
  {
    id = "overview.style.opacity",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "slider",
    label = "Opacity",
    tooltip = "How see-through shared overlays and markers are.",
    keywords = { "opacity", "alpha", "transparency", "global", "appearance" },
    min = 0, max = 1, step = 0.05,
    format = function(v) return math.floor(v * 100 + 0.5) .. "%" end,
    get = function() return globalStyle().opacity or 1 end,
    set = function(v) setGlobalStyle("opacity", v) end,
  },
  {
    id = "overview.style.shape",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "dropdown",
    label = "Shape",
    tooltip = "Default marker shape for shared marker displays.",
    keywords = { "shape", "segments", "dots", "diamond", "bar", "marker" },
    options = SHAPE_CHOICES,
    get = function() return globalStyle().shape or "segments" end,
    set = function(v) setGlobalStyle("shape", v) end,
  },
  {
    id = "overview.style.fontSize",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "slider",
    label = "Font size",
    tooltip = "Default font size in pixels for shared labels.",
    keywords = { "font", "font size", "text", "size", "typography" },
    min = 6, max = 48, step = 1, suffix = " px",
    get = function() return globalStyle().fontSize or 12 end,
    set = function(v) setGlobalStyle("fontSize", v) end,
  },
  {
    id = "overview.style.outline",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "dropdown",
    label = "Text outline",
    tooltip = "Outline weight for shared text labels.",
    keywords = { "outline", "font", "text", "shadow", "thick" },
    options = OUTLINE_CHOICES,
    get = function() return globalStyle().outline or "OUTLINE" end,
    set = function(v) setGlobalStyle("outline", v) end,
  },
  {
    id = "overview.style.scale",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "slider",
    label = "Scale",
    tooltip = "Global scale multiplier for shared markers.",
    keywords = { "scale", "size", "zoom", "appearance" },
    min = 0.5, max = 3, step = 0.05,
    format = function(v) return string.format("%.2fx", v) end,
    get = function() return globalStyle().scale or 1 end,
    set = function(v) setGlobalStyle("scale", v) end,
  },
  {
    id = "overview.style.reducedMotion",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "checkbox",
    label = "Reduced motion (markers & orbs)",
    tooltip = "Limits animations (pulses, glides, sweeps) for shared marker layers and Hunter Range dots. Bar FX animations use the toggle on Quick Setup & Dashboard.",
    keywords = { "reduced motion", "animation", "pulse", "glide", "calm" },
    get = function() return globalStyle().reducedMotion == true end,
    set = function(v) setGlobalStyle("reducedMotion", v) end,
  },
})

Reg.RegisterSection({
  id = "shared_geometry",
  pageId = "overview.appearance",
  title = "Advanced: Geometry, Font Path & Role Palette",
  order = 2,
  advanced = true,
  keywords = { "border", "thickness", "gap", "length", "font path", "palette", "rgb", "role colors", "minimal preset" },
})

Reg.RegisterOptions({
  {
    id = "overview.style.border",
    pageId = "overview.appearance",
    sectionId = "shared_geometry",
    type = "slider",
    label = "Border",
    keywords = { "border", "edge", "pixel" },
    min = 0, max = 16, step = 1, suffix = " px",
    get = function() return globalStyle().border or 1 end,
    set = function(v) setGlobalStyle("border", v) end,
  },
  {
    id = "overview.style.thickness",
    pageId = "overview.appearance",
    sectionId = "shared_geometry",
    type = "slider",
    label = "Thickness",
    keywords = { "thickness", "height", "marker" },
    min = 1, max = 64, step = 1, suffix = " px",
    get = function() return globalStyle().thickness or 4 end,
    set = function(v) setGlobalStyle("thickness", v) end,
  },
  {
    id = "overview.style.gap",
    pageId = "overview.appearance",
    sectionId = "shared_geometry",
    type = "slider",
    label = "Gap",
    keywords = { "gap", "spacing", "marker" },
    min = 0, max = 32, step = 1, suffix = " px",
    get = function() return globalStyle().gap or 3 end,
    set = function(v) setGlobalStyle("gap", v) end,
  },
  {
    id = "overview.style.length",
    pageId = "overview.appearance",
    sectionId = "shared_geometry",
    type = "slider",
    label = "Length",
    keywords = { "length", "width", "segment" },
    min = 1, max = 128, step = 1, suffix = " px",
    disabled = function()
      local sh = globalStyle().shape
      return sh ~= "segments" and sh ~= "bar"
    end,
    get = function() return globalStyle().length or 14 end,
    set = function(v) setGlobalStyle("length", v) end,
  },
  {
    id = "overview.style.fontPath",
    pageId = "overview.appearance",
    sectionId = "shared_geometry",
    type = "editbox",
    label = "Font path:",
    tooltip = "Custom WoW font path (e.g. Fonts\\FRIZQT__.TTF).",
    keywords = { "font", "font path", "ttf", "typography" },
    get = function() return globalStyle().font or "" end,
    set = function(v) if v ~= "" then setGlobalStyle("font", v) end end,
  },
  {
    id = "overview.style.paletteEditor",
    pageId = "overview.appearance",
    sectionId = "shared_geometry",
    type = "custom",
    label = "Shared role palette & live sample",
    tooltip = "Edit shared RGB role colors (accent, damage, heal, absorb, good, bad, resource, distance) and preview live sample widgets.",
    keywords = { "palette", "rgb", "color", "swatch", "sample", "appearance", "minimal preset" },
    buildCustom = function(holder, width, ctx)
      if type(BIT.UI.Appearance) ~= "function" then return 20 end
      local panel = BIT.UI.Appearance(holder, "*", {
        shapes = { "segments", "bar", "dots", "diamond" },
        font = true, geometry = true, border = true, scale = true, opacity = true,
        width = math.max(360, math.min(520, width)),
      })
      panel:SetPoint("TOPLEFT", 0, 0)
      panel.onLayout = function()
        holder:SetHeight(math.max(60, panel:GetHeight() or 200))
        if ctx and ctx.relayout then ctx.relayout() end
      end
      return math.max(60, panel:GetHeight() or 200), function()
        if panel.Refresh then panel:Refresh() end
        return math.max(60, panel:GetHeight() or 200)
      end
    end,
  },
})
