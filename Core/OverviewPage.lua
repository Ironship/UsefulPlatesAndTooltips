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

local FILL_DIR = "Interface\\AddOns\\UsefulPlatesAndTooltips\\Core\\Textures\\Fill\\"
local PRESET_CARDS = {
  {
    id = "minimal",
    label = "Minimal",
    tag = "Calm",
    desc = "Flat translucent fills, no pulses, subtle kill icons, low distraction.",
    overlay = { 0.63, 0.31, 0.90, 0.45 },
    tex = nil,
    edge = nil,
  },
  {
    id = "classic",
    label = "Classic",
    tag = "Crisp",
    desc = "Striped fills, dashed outlines, Blizzard-style bars and readable labels.",
    overlay = { 0.78, 0.30, 1.00, 0.90 },
    tex = FILL_DIR .. "Fill_stripes_wide",
    edge = { 1.00, 0.82, 0.23, 0.95 },
  },
  {
    id = "juicy",
    label = "Juicy",
    tag = "Expressive",
    desc = "Animated FX fills, school particles, sparks and expressive kill cues.",
    overlay = { 1.00, 0.48, 0.16, 0.95 },
    tex = FILL_DIR .. "Fill_fx_nebula",
    edge = { 1.00, 0.74, 0.20, 1.00 },
    glow = true,
  },
}

local function buildQuickStyleCard(holder, innerW, ctx)
  local UI = BIT.UI
  local F = UI.FLAT
  local white = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
  local cardGap = 10
  local cardW = math.max(120, math.floor((innerW - 2 * cardGap) / 3))
  local cardH = 88

  local presetFrames = {}
  local artButtons = {}
  local motionPill

  local function paint()
    local activePreset = BIT.Presets and BIT.Presets.Get and BIT.Presets.Get() or "classic"
    for _, pf in ipairs(presetFrames) do
      local isOn = (pf.id == activePreset)
      if type(pf.SetBackdropColor) == "function" then
        if isOn then
          pf:SetBackdropColor(0.145, 0.125, 0.078, 1)
          pf:SetBackdropBorderColor(0.84, 0.67, 0.22, 1)
        else
          pf:SetBackdropColor(0.063, 0.078, 0.110, 1)
          pf:SetBackdropBorderColor(F.border[1], F.border[2], F.border[3], 1)
        end
      end
      pf.title:SetTextColor(isOn and 1 or 0.95, isOn and 0.89 or 0.96, isOn and 0.48 or 0.98)
      pf.badge:SetText(isOn and ("|cffffd13b" .. BIT.L("Active") .. "|r") or ("|cff7e8a9f" .. BIT.L(pf.tag) .. "|r"))
    end

    local activeArt = BIT.Art and BIT.Art.Get and BIT.Art.Get() or "2d"
    for _, ab in ipairs(artButtons) do
      ab:SetKind(ab.artId == activeArt and "active" or "subtle")
    end

    if motionPill then
      motionPill:SetChecked(type(BIT.GlobalReducedMotion) == "function" and BIT.GlobalReducedMotion() == true)
    end
  end

  for i, spec in ipairs(PRESET_CARDS) do
    local pf = CreateFrame("Button", nil, holder, BackdropTemplateMixin and "BackdropTemplate" or nil)
    pf:SetSize(cardW, cardH)
    pf:SetPoint("TOPLEFT", holder, "TOPLEFT", (i - 1) * (cardW + cardGap), -2)
    if type(pf.SetBackdrop) == "function" then
      pf:SetBackdrop({ bgFile = white, edgeFile = white, edgeSize = 1 })
    end
    UI.RoundHighlight(pf, { 1, 1, 1, 0.04 })

    pf.id = spec.id
    pf.tag = spec.tag
    pf.title = pf:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pf.title:SetPoint("TOPLEFT", 10, -9)
    pf.title:SetText(BIT.L(spec.label))

    pf.badge = pf:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pf.badge:SetPoint("TOPRIGHT", -10, -11)

    local desc = pf:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    desc:SetPoint("TOPLEFT", 10, -28)
    desc:SetPoint("RIGHT", -10, 0)
    desc:SetJustifyH("LEFT")
    desc:SetWordWrap(true)
    desc:SetTextColor(0.56, 0.61, 0.69)
    desc:SetText(BIT.L(spec.desc))

    -- Mini health + DoT preview bar at bottom of card
    local barBg = pf:CreateTexture(nil, "BACKGROUND")
    barBg:SetHeight(10)
    barBg:SetPoint("BOTTOMLEFT", 10, 10)
    barBg:SetPoint("BOTTOMRIGHT", -10, 10)
    barBg:SetColorTexture(0.04, 0.05, 0.07, 1)

    local hp = pf:CreateTexture(nil, "ARTWORK")
    hp:SetHeight(8)
    hp:SetPoint("LEFT", barBg, "LEFT", 1, 0)
    hp:SetWidth(math.floor((cardW - 22) * 0.56))
    hp:SetColorTexture(0.80, 0.22, 0.19, 1)

    local ov = pf:CreateTexture(nil, "OVERLAY")
    ov:SetHeight(8)
    ov:SetPoint("RIGHT", hp, "RIGHT", 0, 0)
    ov:SetWidth(math.floor((cardW - 22) * 0.30))
    if spec.tex then
      ov:SetTexture(spec.tex)
      ov:SetVertexColor(spec.overlay[1], spec.overlay[2], spec.overlay[3], spec.overlay[4])
    else
      ov:SetColorTexture(spec.overlay[1], spec.overlay[2], spec.overlay[3], spec.overlay[4])
    end

    if spec.glow then
      local gl = pf:CreateTexture(nil, "OVERLAY", nil, 1)
      gl:SetSize(22, 16)
      gl:SetPoint("LEFT", ov, "LEFT", -11, 0)
      gl:SetTexture("Interface\\AddOns\\UsefulPlatesAndTooltips\\Core\\Textures\\FX\\Glow")
      gl:SetBlendMode("ADD")
      gl:SetVertexColor(1.0, 0.65, 0.20, 0.72)
    end

    if spec.edge then
      local ed = pf:CreateTexture(nil, "OVERLAY", nil, 2)
      ed:SetSize(2, 8)
      ed:SetPoint("LEFT", ov, "LEFT", 0, 0)
      ed:SetColorTexture(spec.edge[1], spec.edge[2], spec.edge[3], spec.edge[4])
    end

    pf:SetScript("OnClick", function()
      if BIT.Presets and BIT.Presets.Apply then BIT.Presets.Apply(spec.id) end
      paint()
      if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
    end)
    presetFrames[i] = pf
  end

  -- Bottom row: Segmented Art Style bar + inline Global Reduced Motion toggle pill
  local rule = holder:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", 0, -(cardH + 14))
  rule:SetPoint("TOPRIGHT", 0, -(cardH + 14))
  rule:SetColorTexture(F.borderSoft[1], F.borderSoft[2], F.borderSoft[3], 1)

  local bottomRow = CreateFrame("Frame", nil, holder)
  bottomRow:SetPoint("TOPLEFT", 0, -(cardH + 24))
  bottomRow:SetPoint("TOPRIGHT", 0, -(cardH + 24))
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

  motionPill = UI.TogglePill(bottomRow, function(_, on)
    if type(BIT.SetGlobalReducedMotion) == "function" then BIT.SetGlobalReducedMotion(on) end
  end)
  motionPill:SetPoint("RIGHT", bottomRow, "RIGHT", -2, 0)

  local motionLbl = bottomRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  motionLbl:SetPoint("RIGHT", motionPill, "LEFT", -8, 0)
  motionLbl:SetText(BIT.L("Global reduced motion (bar FX)"))

  BIT._refreshOverviewStyle = paint
  paint()
  local totalH = cardH + 60
  return totalH, function(w)
    if w and w > 240 then
      local nw = math.max(120, math.floor((w - 2 * cardGap) / 3))
      for i, pf in ipairs(presetFrames) do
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
  local F = UI.FLAT
  local white = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
  local modNames = type(BIT.HubModuleOrder) == "function" and BIT.HubModuleOrder() or {}
  local gapX, gapY = 10, 5
  local tileH = 36
  local cols = 2
  local tileW = math.max(160, math.floor((innerW - gapX) / cols))
  local tiles = {}

  -- Compact top action bar inside matrix card so all 11 modules + actions fit with zero scrolling!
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
    if type(f.SetBackdrop) == "function" then
      f:SetBackdrop({ bgFile = white, edgeFile = white, edgeSize = 1 })
      f:SetBackdropColor(0.066, 0.082, 0.114, 1)
      f:SetBackdropBorderColor(F.borderSoft[1], F.borderSoft[2], F.borderSoft[3], 1)
    end

    local pill = UI.TogglePill(f, function(_, v)
      BIT.SetSwitchedOn(modName, v)
      if BIT.SyncModuleSwitch then BIT.SyncModuleSwitch(modName, v) end
      refreshTiles()
      if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
    end)
    pill:SetPoint("LEFT", 10, 0)

    local openBtn = UI.FlatButton(f, BIT.L("Open") .. " >", 58, function()
      if ctx and ctx.openPage then ctx.openPage(page and page.id or modName) end
    end, { height = 20, kind = "ghost" })
    openBtn:Fit(54, 78)
    openBtn:SetPoint("RIGHT", -8, 0)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("TOPLEFT", pill, "TOPRIGHT", 10, 4)
    title:SetPoint("RIGHT", openBtn, "LEFT", -8, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(disp)

    local desc = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    desc:SetPoint("BOTTOMLEFT", pill, "BOTTOMRIGHT", 10, -4)
    desc:SetPoint("RIGHT", openBtn, "LEFT", -8, 0)
    desc:SetJustifyH("LEFT")
    desc:SetWordWrap(false)
    desc:SetTextColor(0.50, 0.54, 0.61)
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
    label = "Reduced motion",
    tooltip = "Limits the animations (pulses, glides, sweeps) to the calm ones.",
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
