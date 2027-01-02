-- UsefulPlatesAndTooltips: Overview & Quick Style + Global Bar Appearance pages.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Centralizes cross-module visual presets (Minimal / Classic / Juicy), Art Style switcher
-- (Stylized 2D / Pixel Art / Classic — moved out of ProfilesPage), Global Reduced Motion,
-- the 1-click Module Matrix, and the shared BIT.Style Appearance editor.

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

---------------------------------------------------------------------------------------------
-- Page 1.1: Overview & Quick Setup Dashboard
---------------------------------------------------------------------------------------------

Reg.RegisterPage({
  id = "overview.dashboard",
  groupId = "overview",
  title = "Quick Setup & Dashboard",
  subtitle = "Apply a global visual preset, switch art style, or enable and disable modules for this profile.",
  order = 1,
  plain = true,
  tabWords = { "overview", "style", "home", "dashboard" },
})

Reg.RegisterSection({
  id = "quick_style",
  pageId = "overview.dashboard",
  title = "Quick Style & Art",
  order = 1,
  note = "Changes apply live across running modules without resetting your learned combat data or custom frame paths.",
  keywords = { "preset", "juicy", "minimal", "classic", "art", "pixel", "2d", "theme", "style", "reduced motion" },
})

local PRESET_LIST = {
  { id = "minimal", label = "Minimal" },
  { id = "classic", label = "Classic" },
  { id = "juicy",   label = "Juicy" },
}

Reg.RegisterOptions({
  {
    id = "overview.visualPreset",
    pageId = "overview.dashboard",
    sectionId = "quick_style",
    type = "dropdown",
    label = "Visual preset",
    tooltip = "Applies a unified Minimal, Classic or Juicy visual style across all modules at once.",
    keywords = { "preset", "juicy", "minimal", "classic", "theme", "global look", "visual" },
    options = PRESET_LIST,
    get = function() return BIT.Presets and BIT.Presets.Get() or "classic" end,
    set = function(id)
      if BIT.Presets and BIT.Presets.Apply then BIT.Presets.Apply(id) end
    end,
  },
  {
    id = "overview.presetGallery",
    pageId = "overview.dashboard",
    sectionId = "quick_style",
    type = "button",
    label = "Live animated preset picker",
    buttonText = "Open preset gallery...",
    tooltip = "Compare Minimal, Classic and Juicy side by side with live animated unit frame and nameplate previews.",
    keywords = { "preset", "gallery", "picker", "preview", "juicy", "minimal", "classic" },
    onClick = function()
      if BIT.Presets and BIT.Presets.OpenPicker then BIT.Presets.OpenPicker(false) end
    end,
  },
  {
    id = "overview.artStyle",
    pageId = "overview.dashboard",
    sectionId = "quick_style",
    type = "dropdown",
    label = "Art style",
    tooltip = "Switches Soul Shards, combo orbs, range marks, upgrade arrows and markers between Stylized 2D, Pixel Art and Classic. Takes effect at once.",
    keywords = { "art", "art style", "2d", "stylized", "pixel", "pixel art", "classic", "icons", "shards", "arrows" },
    options = function() return BIT.Art and BIT.Art.List() or {} end,
    get = function() return BIT.Art and BIT.Art.Get() or "2d" end,
    set = function(id)
      if BIT.Art and BIT.Art.Set then BIT.Art.Set(id) end
    end,
  },
  {
    id = "overview.globalReducedMotion",
    pageId = "overview.dashboard",
    sectionId = "quick_style",
    type = "checkbox",
    label = "Global reduced motion (bar FX)",
    tooltip = "Calms animated bar particle emitters and heavy motion effects across modules while keeping bars readable.",
    keywords = { "reduced motion", "animation", "particles", "fx", "cpu", "performance", "calm" },
    get = function() return type(BIT.GlobalReducedMotion) == "function" and BIT.GlobalReducedMotion() or false end,
    set = function(v)
      if type(BIT.SetGlobalReducedMotion) == "function" then BIT.SetGlobalReducedMotion(v) end
    end,
  },
})

Reg.RegisterSection({
  id = "module_matrix",
  pageId = "overview.dashboard",
  title = "Modules in This Profile",
  order = 2,
  layout = "grid2",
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
  dynamicOptions = function()
    local list = {}
    local modNames = type(BIT.HubModuleOrder) == "function" and BIT.HubModuleOrder() or {}
    local locked = profilePending()
    for i, modName in ipairs(modNames) do
      local tab = BIT.tabs and BIT.tabs[modName] or {}
      local disp = type(BIT.ModuleDisplayName) == "function" and BIT.ModuleDisplayName(modName) or modName
      list[#list + 1] = {
        id = "overview.mod." .. modName,
        pageId = "overview.dashboard",
        sectionId = "module_matrix",
        type = "checkbox",
        order = i,
        label = disp,
        literal = true,
        tooltip = tab.summary,
        keywords = { "enable", "disable", "module", modName, disp },
        disabled = function() return profilePending() end,
        get = function() return BIT.IsSwitchedOn(modName) end,
        set = function(v)
          BIT.SetSwitchedOn(modName, v)
          if BIT.SyncModuleSwitch then BIT.SyncModuleSwitch(modName, v) end
          if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
        end,
      }
    end
    list[#list + 1] = {
      id = "overview.mod.enableAll",
      pageId = "overview.dashboard",
      sectionId = "module_matrix",
      type = "button",
      order = 100,
      label = "All modules",
      buttonText = "Enable all",
      tooltip = "Switches every available module on in this profile (takes effect after /reload).",
      keywords = { "enable all", "modules", "all" },
      disabled = function() return locked or profilePending() end,
      onClick = function()
        for _, modName in ipairs(BIT.HubModuleOrder()) do
          BIT.SetSwitchedOn(modName, true)
          if BIT.SyncModuleSwitch then BIT.SyncModuleSwitch(modName, true) end
        end
        if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
      end,
    }
    list[#list + 1] = {
      id = "overview.mod.disableAll",
      pageId = "overview.dashboard",
      sectionId = "module_matrix",
      type = "button",
      order = 101,
      label = "Turn off all modules",
      buttonText = "Disable all",
      tooltip = "Switches every module off in this profile (takes effect after /reload).",
      keywords = { "disable all", "modules", "off" },
      disabled = function() return locked or profilePending() end,
      onClick = function()
        for _, modName in ipairs(BIT.HubModuleOrder()) do
          BIT.SetSwitchedOn(modName, false)
          if BIT.SyncModuleSwitch then BIT.SyncModuleSwitch(modName, false) end
        end
        if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
      end,
    }
    return list
  end,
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
        width = math.max(360, width),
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
