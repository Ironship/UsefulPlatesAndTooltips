-- UsefulPlatesAndTooltips: 3-Zone Settings Hub (/upt / /usefulplates).
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Zone A: Persistent Global Top Bar (title/version, Profile, Art Style, Preset, Language,
--         Global Search with 120ms debounce & Ctrl+F, Live Preview toggle, Pick Frame menu).
-- Zone B: Left 2-Level Collapsible Navigation Sidebar (6 user-centric groups + status dots).
-- Zone C: Sticky Page Header (Title, subtitle, Enable switch, standardized Presets/Test/Reset/Reload)
--         + Docked Live Preview slot + Pooled Declarative Card Scroll / Search Results.
--
-- Plain frames only (no secure templates, no protected calls): opens safely in combat & Gamepad Mode.

local _, BIT = ...

local UI = BIT.UI
local Reg = BIT.SettingsRegistry

local CFG = {
  WIN_WIDTH = 1024,
  WIN_HEIGHT = 650,
  MARGIN = 10,
  TITLE_BTN_H = 19,
  TITLE_BTN_Y = -3,
  UTIL_TOP = 28,
  UTIL_HEIGHT = 32,
  BODY_TOP = 64,
  SIDEBAR_W = 204,
  PREVIEW_W = 290,
  HEADER_H = 58,
  GAP = 8,
}

local SHORT_LABEL = {
  SpellDamageInfo = "Spells",
  CastPrediction = "Cast",
  DoTInfo = "DoTs",
  StatsInfo = "Stats",
  ResourceDing = "Points",
  Range = "Range",
  ShieldsInfo = "Shields",
  IceHUD = "IceHUD",
  HealPrediction = "Heals",
  HunterRangeFinder = "Hunter",
  TriggerGlow = "Glow",
}

local HUB_ORDER = {
  "SpellDamageInfo", "CastPrediction", "DoTInfo", "HealPrediction", "ShieldsInfo", "IceHUD", "TriggerGlow",
  "StatsInfo", "ResourceDing", "Range", "HunterRangeFinder",
}

local function pageName(name, tab)
  return BIT.L(SHORT_LABEL[name] or (tab and tab.title) or name)
end
BIT.ModuleDisplayName = function(name)
  return pageName(name, BIT.tabs and BIT.tabs[name])
end
BIT.HubModuleOrder = function()
  local list, seen = {}, {}
  for _, name in ipairs(HUB_ORDER) do
    local tab = BIT.tabs[name]
    if tab and not tab.plain then list[#list + 1] = name; seen[name] = true end
  end
  for _, name in ipairs(BIT.order) do
    local tab = BIT.tabs[name]
    if not seen[name] and tab and not tab.plain then list[#list + 1] = name; seen[name] = true end
  end
  return list
end

local window
local currentPageId
local activeSearch = ""
local groupCollapsed = {}
local sidebarItems = {}
local previewCache = {}
local legacyHosts = {}
local activeLegacyHost
local activePreview
local selectPage

local playerClass = BIT.PlayerClass

---------------------------------------------------------------------------------------------
-- Saved window geometry & Live Preview preference
---------------------------------------------------------------------------------------------

local WINDOW_POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true,
  RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }

local function savedWindowPoint()
  local getDB = type(BIT.GlobalDB) == "function" and BIT.GlobalDB or BIT.DB
  if type(getDB) ~= "function" then return nil end
  local saved = getDB()
  local p = type(saved) == "table" and saved.window or nil
  if type(p) ~= "table" or type(p.point) ~= "string" or not WINDOW_POINTS[p.point] then return nil end
  if type(p.x) ~= "number" or type(p.y) ~= "number" then return nil end
  if p.x ~= p.x or p.y ~= p.y or p.x == math.huge or p.x == -math.huge
      or p.y == math.huge or p.y == -math.huge then return nil end
  if type(p.relativePoint) == "string" and not WINDOW_POINTS[p.relativePoint] then p.relativePoint = nil end
  return p
end

local function applyWindowPoint()
  window:ClearAllPoints()
  local p = savedWindowPoint()
  if not p then window:SetPoint("CENTER"); return end
  window:SetPoint(p.point, UIParent, p.relativePoint or p.point, p.x, p.y)
end

local function rememberWindowPoint()
  if type(window.GetPoint) ~= "function" then return end
  local point, _, relativePoint, x, y = window:GetPoint(1)
  if type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then return end
  local getDB = type(BIT.GlobalDB) == "function" and BIT.GlobalDB or BIT.DB
  if type(getDB) ~= "function" then return end
  getDB().window = {
    point = point,
    relativePoint = type(relativePoint) == "string" and relativePoint or point,
    x = x,
    y = y,
  }
end

local function isPreviewEnabled()
  local getDB = type(BIT.GlobalDB) == "function" and BIT.GlobalDB or BIT.DB
  if type(getDB) ~= "function" then return true end
  local saved = getDB()
  return not (type(saved) == "table" and saved.windowPreview == false)
end

local function setPreviewEnabled(on)
  local getDB = type(BIT.GlobalDB) == "function" and BIT.GlobalDB or BIT.DB
  if type(getDB) ~= "function" then return end
  getDB().windowPreview = on and true or false
end

local function addonVersion()
  local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  if type(fn) ~= "function" then return "" end
  local ok, ver = pcall(fn, BIT.name or "UsefulPlatesAndTooltips", "Version")
  if ok and type(ver) == "string" and ver ~= "" then return "v" .. ver end
  return ""
end

---------------------------------------------------------------------------------------------
-- Module status & reset helpers
---------------------------------------------------------------------------------------------

local STATE_TEXT = { on = "Running.", off = "Switched off." }

local function stateText(name)
  local state = BIT.state[name]
  local wanted = BIT.IsSwitchedOn(name)
  if (state == "on") ~= wanted then
    return BIT.L(wanted and "Switched on after a reload of the interface." or "Switched off after a reload of the interface.")
  end
  return STATE_TEXT[state] and BIT.L(STATE_TEXT[state]) or ""
end

local function statusDotColor(modName)
  if not modName then return nil end
  local running = BIT.state[modName] == "on"
  local wanted = BIT.IsSwitchedOn(modName)
  if running ~= wanted then return 1.00, 0.78, 0.20, 1 end -- amber: pending /reload
  if running then return 0.28, 0.90, 0.35, 1 end           -- green: active
  return 0.45, 0.45, 0.48, 0.9                             -- gray: off
end

local function resetModule(name)
  local tab, module = BIT.tabs[name], BIT.modules[name]
  local defaults = tab and (tab.defaults or (module and (module.DEFAULTS or module.defaults)))
  if type(defaults) ~= "table" then
    BIT.Say(string.format(BIT.L("Cannot reset %s: defaults are unavailable."), name))
    return
  end
  local storeName = BIT.PORTED_STORES and BIT.PORTED_STORES[name]
  local store
  if storeName then
    store = (type(BIT.PortedDB) == "function" and BIT.PortedDB(name)) or _G[storeName]
  else
    store = BIT.DB().modules[name]
  end
  if store ~= nil and type(store) ~= "table" then
    BIT.Say(string.format(BIT.L("Cannot reset %s: its settings are invalid."), name))
    return
  end
  if store == nil then
    store = {}
    if storeName then _G[storeName] = store else BIT.DB().modules[name] = store end
  end
  if BIT.Style and BIT.Style.Reset then
    local ok, err = pcall(BIT.Style.Reset, name)
    if not ok then
      BIT.Say(string.format(BIT.L("Cannot reset %s appearance: %s"), name, tostring(err)))
      return
    end
  end
  local prevEnabled = store.enabled
  for key, value in pairs(defaults) do store[key] = BIT.DeepCopy(value) end
  if name == "ResourceDing" then
    if prevEnabled ~= nil then store.enabled = prevEnabled end
    local cls = playerClass()
    local rd = BIT.modules and BIT.modules.ResourceDing
    local defPct = (type(rd) == "table" and type(rd.DefaultManaPercent) == "function")
      and rd.DefaultManaPercent() or (cls == "WARLOCK" and 80 or 100)
    store.manaLevels = cls and { [cls] = defPct } or {}
    store.manaPercent = defPct
  elseif name == "CastPrediction" then
    store.talentForce, store.auraForce = {}, {}
  elseif name == "HunterRangeFinder" then
    store.plateScheme = 2
  end
  UI.RequestReload(string.format(BIT.L("%s settings reset to defaults. Type /reload to apply."), pageName(name, tab)))
end

local function confirmResetPage(page)
  if not page then return end
  local label = page.literalTitle and (page.title or "") or BIT.L(page.title or "Settings")
  if type(page.onReset) == "function" then
    local prompt = page.resetConfirm and BIT.L(page.resetConfirm)
      or string.format(BIT.L("Reset settings in \"%s\" to defaults?"), label)
    UI.Confirm(label, prompt, BIT.L(page.resetLabel or "Reset section"), function()
      page.onReset()
      if window and window.renderer then window.renderer:RefreshValues() end
      if activePreview and type(activePreview.refresh) == "function" then pcall(activePreview.refresh) end
    end)
    return
  end
  if page.moduleName then
    local mLabel = pageName(page.moduleName, BIT.tabs[page.moduleName])
    local text = string.format(
      BIT.L("Reset all settings for %s? Type /reload in chat afterwards to apply. Module enable state, learned data and shared settings are kept."),
      mLabel)
    UI.Confirm(mLabel, text, BIT.L("Reset module"), function() resetModule(page.moduleName) end)
  end
end

function BIT.SyncModuleSwitch(name, on)
  local tab = BIT.tabs[name]
  if tab and tab.plain then return end
  if not BIT.IsRunning(name) then
    if on then BIT.Wake(name)
    elseif BIT.woke then BIT.woke[name] = nil end
  end
  if window then
    if window.refreshSidebar then window.refreshSidebar() end
    local page = currentPageId and Reg.GetPage(currentPageId) or nil
    if page and page.moduleName == name then
      -- Rebuild legacy host if live/off changed, or re-render declarative page.
      if page.isLegacy then
        local host = legacyHosts[name]
        if host then host:Hide(); legacyHosts[name] = nil end
      end
      if activeSearch == "" then selectPage(currentPageId, true) end
    end
    if window.refreshHeader then window.refreshHeader() end
  end
end

---------------------------------------------------------------------------------------------
-- Legacy Compatibility Adapter (temporary during Phase 2-3 incremental migration)
---------------------------------------------------------------------------------------------

local function mountLegacyPage(page, parent)
  local name = page.legacyTabName
  local tab = BIT.tabs[name] or {}
  local wantLive = (tab.plain or Reg.IsModuleReady(name)) and type(tab.build) == "function"
  local host = legacyHosts[name]
  if host and host.builtLive == wantLive then
    host:SetParent(parent)
    host:ClearAllPoints()
    host:SetAllPoints(parent)
    host:Show()
    return host
  end
  if host then host:Hide() end
  host = CreateFrame("Frame", nil, parent)
  host:SetAllPoints(parent)
  host.builtLive = wantLive

  local col = UI.ScrollColumn(host)
  col:SetAllPoints(host)
  local content = col.content
  if wantLive then
    content:SetHeight(tab.height or 560)
    local ok, err = pcall(tab.build, content)
    if not ok and BIT.Say then
      BIT.Say("the " .. name .. " settings could not be built: " .. tostring(err))
    end
    col:Fit(math.max(tab.height or 560, content:GetHeight() or 560))
  else
    local note = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    note:SetPoint("TOPLEFT", 12, -12)
    note:SetPoint("RIGHT", -12, 0)
    note:SetJustifyH("LEFT")
    if tab.usesStyle then
      note:SetText((tab.summary and (BIT.L(tab.summary) .. "\n\n") or "")
        .. BIT.L("Its settings are here while it runs; its appearance and a sample preview are below"
        .. " -- they need no module runtime. Tick Enable to open the settings before the next reload."))
      local app = BIT.UI.Appearance(content, name, tab.capabilities, nil, tab.legacy)
      local function fitOff()
        local top = math.max(74, (note:GetStringHeight() or 54) + 20)
        app:SetPoint("TOPLEFT", 12, -top)
        col:Fit(top + (app:GetHeight() or 240) + 16)
      end
      app.onLayout = fitOff
      fitOff()
    else
      note:SetText((tab.summary and (BIT.L(tab.summary) .. "\n\n") or "")
        .. BIT.L("This module is switched off. Tick Enable above to open its settings and live preview before the next reload."))
      col:Fit(math.max(120, (note:GetStringHeight() or 54) + 32))
    end
  end
  legacyHosts[name] = host
  return host
end

---------------------------------------------------------------------------------------------
-- Window construction: 3-Zone Fixed Shell
---------------------------------------------------------------------------------------------

local function fitBtn(btn, minW, maxW)
  local fs = type(btn.GetFontString) == "function" and btn:GetFontString() or nil
  local tw = fs and type(fs.GetStringWidth) == "function" and fs:GetStringWidth() or 0
  local w = math.max(minW or 72, (type(tw) == "number" and math.ceil(tw) or 0) + 20)
  if maxW and w > maxW then w = maxW end
  btn:SetWidth(w)
  return btn
end

local function createWindow()
  window = CreateFrame("Frame", "UsefulPlatesAndTooltipsSettings", UIParent, "ButtonFrameTemplate")
  if type(ButtonFrameTemplate_HidePortrait) == "function" then ButtonFrameTemplate_HidePortrait(window) end
  if type(window.Inset) == "table" then window.Inset:Hide() end
  window:Hide()
  window:SetSize(CFG.WIN_WIDTH, CFG.WIN_HEIGHT)
  window:SetFrameStrata("DIALOG")
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:EnableMouse(true)
  window:SetMovable(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", function(self)
    if type(self.StopMovingOrSizing) == "function" then self:StopMovingOrSizing() end
    rememberWindowPoint()
  end)
  applyWindowPoint()

  local ver = addonVersion()
  window:SetTitle(ver ~= "" and ("DoesItDiePlus  " .. ver) or "DoesItDiePlus")
  local close = window.CloseButton
  if type(close) ~= "table" then
    close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
  end
  close:SetScript("OnClick", function() window:Hide() end)

  -- Keep title bar widgets above ButtonFrameTemplate's NineSlice / TitleContainer.
  local titleBarControls = {}
  local function liftTitleBarControls()
    local lvl = type(window.GetFrameLevel) == "function" and (window:GetFrameLevel() or 1) or 1
    if type(window.NineSlice) == "table" and type(window.NineSlice.GetFrameLevel) == "function" then
      lvl = math.max(lvl, window.NineSlice:GetFrameLevel() or 0)
    end
    if type(window.TitleContainer) == "table" and type(window.TitleContainer.GetFrameLevel) == "function" then
      lvl = math.max(lvl, window.TitleContainer:GetFrameLevel() or 0)
    end
    for _, ctrl in ipairs(titleBarControls) do
      if type(ctrl.SetFrameLevel) == "function" then ctrl:SetFrameLevel(lvl + 10) end
    end
  end
  window:HookScript("OnShow", liftTitleBarControls)

  -- Zone A (Row 1): Profile, Art Style, Preset, Language -----------------------------------
  local BTN_H, BTN_Y = CFG.TITLE_BTN_H, CFG.TITLE_BTN_Y

  if BIT.Profiles then
    local function truncateUtf8(str, maxChars)
      local chars, i, n = 0, 1, #str
      while i <= n do
        chars = chars + 1
        if chars > maxChars then return str:sub(1, i - 1) .. "..." end
        local b = str:byte(i)
        if b < 128 then i = i + 1
        elseif b < 224 then i = i + 2
        elseif b < 240 then i = i + 3
        else i = i + 4 end
      end
      return str
    end
    local function profileDisplay(name)
      return name == BIT.Profiles.DEFAULT and BIT.L("Default (shared)") or name
    end
    local function applyProfileButtonText(btn)
      local active = BIT.Profiles.Active()
      local raw = active == BIT.Profiles.DEFAULT and BIT.L("Default") or active
      local suffix = BIT.Profiles.PendingReload() and " *" or ""
      local fmt = BIT.L("Profile: %s")
      local maxChars = 14
      btn:SetLabel(string.format(fmt, truncateUtf8(raw, maxChars)) .. suffix)
      local lbl = btn.label
      local w = lbl and (lbl.GetUnboundedStringWidth and lbl:GetUnboundedStringWidth() or lbl:GetStringWidth()) or 0
      while type(w) == "number" and w > 144 and maxChars > 3 do
        maxChars = maxChars - 1
        btn:SetLabel(string.format(fmt, truncateUtf8(raw, maxChars)) .. suffix)
        w = lbl and (lbl.GetUnboundedStringWidth and lbl:GetUnboundedStringWidth() or lbl:GetStringWidth()) or 0
      end
      btn:SetWidth(math.min(180, math.max(136, math.ceil(type(w) == "number" and w or 0) + 32)))
    end
    local profileBtn = UI.DropdownButton(window, 146, function(self)
      if not (BIT.Looks and BIT.Looks.PickList) then
        selectPage(Reg.ResolvePageId("Profiles") or "system.profiles")
        return
      end
      local Profiles = BIT.Profiles
      local charKey = Profiles.CharacterKey()
      local list, seenChar = {}, false
      for _, name in ipairs(Profiles.List()) do
        if name == charKey then seenChar = true end
        list[#list + 1] = { id = name, label = profileDisplay(name), literal = true }
      end
      if charKey and not seenChar then
        table.insert(list, 2, {
          id = charKey,
          label = string.format(BIT.L("%s (new character profile)"), charKey),
          literal = true,
        })
      end
      list[#list + 1] = { id = "__manage__", label = BIT.L("Manage profiles..."), literal = true }
      BIT.Looks.PickList(self, list, Profiles.Selected(), function(chosen)
        if chosen == "__manage__" then
          selectPage(Reg.ResolvePageId("Profiles") or "system.profiles")
          return
        end
        if chosen == Profiles.Selected() then return end
        if chosen == Profiles.Active() then
          local ok = Profiles.Use(chosen)
          if ok and not Profiles.PendingReload() then
            if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
            return
          end
        end
        local isNew = not Profiles.Exists(chosen)
        local prompt = isNew
          and string.format(BIT.L("Create a separate profile for %s (copying current settings)? Type /reload afterwards to apply."), chosen)
          or string.format(BIT.L("Switch this character to profile \"%s\"? Type /reload afterwards to apply."), profileDisplay(chosen))
        UI.Confirm(BIT.L("Profiles"), prompt, BIT.L("Switch"), function()
          local ok, info = Profiles.Use(chosen, { create = true, copyFromCurrent = true })
          if not ok then
            BIT.Say(string.format(BIT.L("Could not switch profile (%s)."), tostring(info)))
            return
          end
          if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
          UI.RequestReload(string.format(BIT.L("Selected profile \"%s\". Use /reload to apply."), profileDisplay(chosen)))
        end)
      end)
    end)
    profileBtn:SetHeight(BTN_H)
    profileBtn:SetPoint("TOPLEFT", window, "TOPLEFT", 10, BTN_Y)
    applyProfileButtonText(profileBtn)
    profileBtn:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(BIT.L("Profiles"), 1, 0.82, 0)
      GameTooltip:AddLine(string.format(BIT.L("Active profile: %s"), profileDisplay(BIT.Profiles.Active())), 1, 1, 1, true)
      if BIT.Profiles.Selected() ~= BIT.Profiles.Active() then
        GameTooltip:AddLine(string.format(BIT.L("After reload: %s"), profileDisplay(BIT.Profiles.Selected())), 1, 0.82, 0.2, true)
      end
      GameTooltip:AddLine(BIT.L("Click to switch profile or manage character profiles."), 0.85, 0.85, 0.85, true)
      GameTooltip:Show()
    end)
    profileBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    window.profileButton = profileBtn
    window.refreshProfileButton = function() applyProfileButtonText(profileBtn) end
    titleBarControls[#titleBarControls + 1] = profileBtn
  end

  if BIT.Art and BIT.Looks and BIT.Looks.PickList then
    local function artText() return string.format(BIT.L("Style: %s"), BIT.Art.Label()) end
    local artBtn = UI.DropdownButton(window, 152, function(self)
      BIT.Looks.PickList(self, BIT.Art.List(), BIT.Art.Get(), function(id)
        BIT.Art.Set(id)
        self:SetLabel(artText())
      end)
    end)
    artBtn:SetHeight(BTN_H)
    if window.profileButton then
      artBtn:SetPoint("LEFT", window.profileButton, "RIGHT", 6, 0)
    else
      artBtn:SetPoint("TOPLEFT", window, "TOPLEFT", 10, BTN_Y)
    end
    artBtn:SetLabel(artText())
    artBtn:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(BIT.L("Art style"), 1, 0.82, 0)
      GameTooltip:AddLine(BIT.L("Switches Soul Shards, combo orbs, range marks, upgrade arrows and markers between Stylized 2D, Pixel Art and Classic. Takes effect at once."), 0.9, 0.9, 0.9, true)
      GameTooltip:Show()
    end)
    artBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    window.artButton = artBtn
    window.refreshArtButton = function() artBtn:SetLabel(artText()) end
    titleBarControls[#titleBarControls + 1] = artBtn
    BIT.Art.Subscribe(function()
      if window and window.refreshArtButton then window.refreshArtButton() end
    end)
  end

  local language = UI.DropdownButton(window, 152, function(self)
    if not (BIT.Looks and BIT.Looks.PickList) then return end
    BIT.Looks.PickList(self, BIT.LanguageList(), BIT.LanguageChoice(), function(id)
      BIT.SetLanguage(id)
      self:SetLabel("Language: " .. BIT.LanguageLabel())
      window.languageReload:Show()
    end)
  end)
  language:SetHeight(BTN_H)
  language:SetPoint("TOPRIGHT", window, "TOPRIGHT", -28, BTN_Y)
  language:SetLabel("Language: " .. BIT.LanguageLabel())
  language:HookScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Language", 1, 1, 1)
    GameTooltip:AddLine(BIT.L("The language of the settings, tooltips and chat lines of this addon. It changes after a "
      .. "reload. Auto follows the game's language."), 0.9, 0.9, 0.9, true)
    GameTooltip:Show()
  end)
  language:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  window.languageButton = language

  local langReload = UI.Button(window, BIT.L("Reload UI"), 86, function() UI.RequestReload() end)
  langReload:SetNormalFontObject("GameFontNormalSmall")
  langReload:SetHighlightFontObject("GameFontHighlightSmall")
  fitBtn(langReload, 86, 130)
  langReload:SetHeight(BTN_H)
  langReload:SetPoint("RIGHT", language, "LEFT", -6, 0)
  langReload:Hide()
  window.languageReload = langReload
  titleBarControls[#titleBarControls + 1] = language
  titleBarControls[#titleBarControls + 1] = langReload

  if BIT.Presets and type(BIT.Presets.OpenPicker) == "function" then
    local function presetText() return string.format(BIT.L("Preset: %s"), BIT.Presets.Label()) end
    local presetBtn = UI.Button(window, presetText(), 116, function() BIT.Presets.OpenPicker(false) end)
    presetBtn:SetNormalFontObject("GameFontNormalSmall")
    presetBtn:SetHighlightFontObject("GameFontHighlightSmall")
    presetBtn:SetHeight(BTN_H)
    presetBtn:SetPoint("RIGHT", language, "LEFT", -6, 0)
    local function fitPreset()
      presetBtn:SetText(presetText())
      fitBtn(presetBtn, 108, 140)
    end
    fitPreset()
    presetBtn:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(BIT.L("Visual preset"), 1, 0.82, 0)
      GameTooltip:AddLine(BIT.L("Choose Minimal, Classic or Juicy with live animated previews to style every module consistently."), 0.9, 0.9, 0.9, true)
      GameTooltip:Show()
    end)
    presetBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    langReload:HookScript("OnShow", function() presetBtn:Hide() end)
    langReload:HookScript("OnHide", function() presetBtn:Show() end)
    window.presetButton = presetBtn
    window.refreshPresetButton = fitPreset
    titleBarControls[#titleBarControls + 1] = presetBtn
    BIT.Presets.Subscribe(function()
      if window and window.refreshPresetButton then window.refreshPresetButton() end
      if window and window.renderer then window.renderer:RefreshValues() end
    end)
  end
  liftTitleBarControls()

  -- Zone A (Row 2): Global Utility & Live Search Strip -------------------------------------
  local topStrip = CreateFrame("Frame", nil, window)
  topStrip:SetPoint("TOPLEFT", window, "TOPLEFT", CFG.MARGIN, -CFG.UTIL_TOP)
  topStrip:SetPoint("TOPRIGHT", window, "TOPRIGHT", -CFG.MARGIN, -CFG.UTIL_TOP)
  topStrip:SetHeight(CFG.UTIL_HEIGHT)
  window.topStrip = topStrip

  local topDivider = window:CreateTexture(nil, "ARTWORK")
  local td = UI.COLOR.divider
  topDivider:SetColorTexture(td[1], td[2], td[3], td[4])
  topDivider:SetHeight(1)
  topDivider:SetPoint("TOPLEFT", CFG.MARGIN, -(CFG.BODY_TOP - 3))
  topDivider:SetPoint("TOPRIGHT", -CFG.MARGIN, -(CFG.BODY_TOP - 3))

  -- Utility buttons on the right of Zone A Row 2
  local pickFrameBtn = UI.Button(topStrip, BIT.L("Pick Frame"), 96, function(self)
    if not (BIT.Frames and BIT.Looks and BIT.Looks.PickList) then
      selectPage(Reg.ResolvePageId("Frames") or "system.frames")
      return
    end
    local items = {
      { id = "target", label = "Pick target health bar" },
      { id = "icon",   label = "Pick kill icon spot" },
      { id = "focus",  label = "Pick focus health bar" },
      { id = "player", label = "Pick player health bar" },
      { id = "__frames__", label = "Open Frames page..." },
    }
    BIT.Looks.PickList(self, items, nil, function(chosen)
      if chosen == "__frames__" then
        selectPage(Reg.ResolvePageId("Frames") or "system.frames")
        return
      end
      local kind = chosen == "icon" and "anchor" or "bar"
      BIT.Say(chosen == "icon"
        and BIT.L("Click the spot for the kill icon. Right-click cancels.")
        or string.format(BIT.L("Click the health bar of %s. Right-click cancels."), chosen))
      BIT.Frames.StartPick(kind, function(path)
        BIT.Frames.Set(chosen, path)
        BIT.Say(string.format(BIT.L("Picked %s for %s."), path, chosen))
        if window and window.renderer then window.renderer:RefreshValues() end
      end)
    end)
  end)
  pickFrameBtn:SetNormalFontObject("GameFontNormalSmall")
  pickFrameBtn:SetHighlightFontObject("GameFontHighlightSmall")
  pickFrameBtn:SetHeight(22)
  fitBtn(pickFrameBtn, 92, 136)
  pickFrameBtn:SetPoint("RIGHT", topStrip, "RIGHT", 0, 0)
  pickFrameBtn:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(BIT.L("Pick Frame"), 1, 0.82, 0)
    GameTooltip:AddLine(BIT.L("Click a health bar or portrait on screen to bind custom unit frames (ElvUI, Shadowed Unit Frames, etc.)."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  pickFrameBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

  local previewToggleBtn = UI.Button(topStrip, "", 118, function()
    setPreviewEnabled(not isPreviewEnabled())
    if window.applyLayout then window.applyLayout() end
  end)
  previewToggleBtn:SetNormalFontObject("GameFontNormalSmall")
  previewToggleBtn:SetHighlightFontObject("GameFontHighlightSmall")
  previewToggleBtn:SetHeight(22)
  previewToggleBtn:SetPoint("RIGHT", pickFrameBtn, "LEFT", -6, 0)
  previewToggleBtn:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(BIT.L("Live Preview"), 1, 0.82, 0)
    GameTooltip:AddLine(BIT.L("Shows or hides the interactive Live Preview panel beside settings that support it."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  previewToggleBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
  window.previewToggleBtn = previewToggleBtn

  local function updatePreviewButtonText()
    previewToggleBtn:SetText(isPreviewEnabled() and BIT.L("Live Preview: On") or BIT.L("Live Preview: Off"))
    fitBtn(previewToggleBtn, 118, 160)
  end
  updatePreviewButtonText()

  -- Global Search Box on left of Zone A Row 2
  local searchBox = UI.SearchBox(topStrip, 420, {
    placeholder = "Search all settings (Ctrl+F)...",
    debounce = 0.12,
    onSearch = function(q)
      activeSearch = BIT.Trim(q or "")
      if window.applySearch then window.applySearch() end
    end,
    onClear = function()
      activeSearch = ""
      if window.applySearch then window.applySearch() end
    end,
  })
  searchBox:SetPoint("LEFT", topStrip, "LEFT", 0, 0)
  searchBox:SetPoint("RIGHT", previewToggleBtn, "LEFT", -10, 0)
  window.searchBox = searchBox

  -- Zone B: Left 2-Level Navigation Sidebar ------------------------------------------------
  local sidebar = UI.Card(window, 0.96)
  sidebar:SetPoint("TOPLEFT", window, "TOPLEFT", CFG.MARGIN, -CFG.BODY_TOP)
  sidebar:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", CFG.MARGIN, CFG.MARGIN)
  sidebar:SetWidth(CFG.SIDEBAR_W)
  window.sidebar = sidebar

  local sidebarScroll = UI.ScrollColumn(sidebar)
  sidebarScroll:SetPoint("TOPLEFT", 4, -6)
  sidebarScroll:SetPoint("BOTTOMRIGHT", -4, 6)
  local sidebarContent = sidebarScroll.content

  local function rebuildSidebar()
    for i = 1, #sidebarItems do
      sidebarItems[i]:Hide()
      sidebarItems[i]:ClearAllPoints()
    end
    local idx = 0
    local y = 2
    local itemW = math.max(120, (sidebarScroll.scroll:GetWidth() or (CFG.SIDEBAR_W - 22)) - 4)

    local function nextBtn(isGroup)
      idx = idx + 1
      local btn = sidebarItems[idx]
      if not btn then
        btn = CreateFrame("Button", nil, sidebarContent)
        btn:SetHeight(24)
        UI.RoundHighlight(btn, { 1, 1, 1, 0.08 })
        btn.selBg = btn:CreateTexture(nil, "BACKGROUND")
        btn.selBg:SetAllPoints()
        btn.selBg:SetColorTexture(1, 0.82, 0.12, 0.16)
        btn.selBg:Hide()
        btn.selBar = btn:CreateTexture(nil, "OVERLAY")
        btn.selBar:SetWidth(3)
        btn.selBar:SetPoint("TOPLEFT", 0, -2)
        btn.selBar:SetPoint("BOTTOMLEFT", 0, 2)
        btn.selBar:SetColorTexture(1, 0.82, 0.12, 1)
        btn.selBar:Hide()
        btn.dot = btn:CreateTexture(nil, "ARTWORK")
        btn.dot:SetSize(7, 7)
        btn.dot:SetPoint("LEFT", 10, 0)
        btn.dot:SetTexture(BIT.WHITE or "Interface\\Buttons\\WHITE8X8")
        btn.chev = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.chev:SetPoint("LEFT", 4, 0)
        btn.chev:SetTextColor(1, 0.82, 0)
        btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        btn.label:SetJustifyH("LEFT")
        btn.label:SetWordWrap(false)
        sidebarItems[idx] = btn
      end
      btn:SetWidth(itemW)
      btn:Show()
      return btn
    end

    for _, group in ipairs(Reg.GetGroups()) do
      local gPages = Reg.GetPagesForGroup(group.id)
      if #gPages > 0 then
        local collapsed = groupCollapsed[group.id] == true
        local gBtn = nextBtn(true)
        gBtn:SetHeight(22)
        gBtn:SetPoint("TOPLEFT", sidebarContent, "TOPLEFT", 0, -y)
        gBtn.selBg:Hide()
        gBtn.selBar:Hide()
        gBtn.dot:Hide()
        gBtn.chev:SetText(collapsed and ">" or "v")
        gBtn.chev:Show()
        gBtn.label:ClearAllPoints()
        gBtn.label:SetPoint("LEFT", 16, 0)
        gBtn.label:SetPoint("RIGHT", -4, 0)
        gBtn.label:SetFontObject("GameFontNormalSmall")
        gBtn.label:SetTextColor(UI.COLOR.heading[1], UI.COLOR.heading[2], UI.COLOR.heading[3])
        gBtn.label:SetText(BIT.L(group.title))
        gBtn:SetScript("OnClick", function()
          groupCollapsed[group.id] = not collapsed
          rebuildSidebar()
        end)
        gBtn:SetScript("OnEnter", nil)
        gBtn:SetScript("OnLeave", nil)
        y = y + 23

        if not collapsed then
          for _, p in ipairs(gPages) do
            local pBtn = nextBtn(false)
            pBtn:SetHeight(23)
            pBtn:SetPoint("TOPLEFT", sidebarContent, "TOPLEFT", 0, -y)
            pBtn.chev:Hide()
            local isSel = (activeSearch == "" and currentPageId == p.id)
            pBtn.selBg:SetShown(isSel)
            pBtn.selBar:SetShown(isSel)

            local r, g, b, a = statusDotColor(p.moduleName)
            if r then
              pBtn.dot:SetColorTexture(r, g, b, a)
              pBtn.dot:Show()
            else
              pBtn.dot:Hide()
            end

            pBtn.label:ClearAllPoints()
            pBtn.label:SetPoint("LEFT", r and 22 or 12, 0)
            pBtn.label:SetPoint("RIGHT", -4, 0)
            pBtn.label:SetFontObject("GameFontHighlightSmall")
            local title = p.literalTitle and (p.title or "") or BIT.L(p.title or "")
            local irrelevant = p.classBadge and playerClass() ~= p.classBadge
            if irrelevant then
              title = title .. " |cff888877(" .. BIT.L("Hunter") .. ")|r"
            end
            pBtn.label:SetText(title)
            if isSel then
              pBtn.label:SetTextColor(1, 0.92, 0.45)
            elseif irrelevant then
              pBtn.label:SetTextColor(0.58, 0.58, 0.52)
            elseif p.moduleName and not BIT.IsSwitchedOn(p.moduleName) then
              pBtn.label:SetTextColor(0.58, 0.58, 0.62)
            else
              pBtn.label:SetTextColor(0.92, 0.92, 0.94)
            end

            pBtn:SetScript("OnClick", function()
              if activeSearch ~= "" then
                activeSearch = ""
                searchBox:ClearQuery()
              end
              selectPage(p.id)
            end)
            pBtn:SetScript("OnEnter", function(self)
              GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
              GameTooltip:SetText(p.literalTitle and (p.title or "") or BIT.L(p.title or ""), 1, 0.82, 0)
              if p.subtitle and p.subtitle ~= "" then
                GameTooltip:AddLine(BIT.L(p.subtitle), 1, 1, 1, true)
              end
              if p.moduleName then
                GameTooltip:AddLine(stateText(p.moduleName), 0.78, 0.82, 0.88, true)
              end
              if irrelevant then
                GameTooltip:AddLine(BIT.L("Hunter only. Settings are here for an alt."), 0.8, 0.8, 0.6, true)
              end
              GameTooltip:Show()
            end)
            pBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            y = y + 23
          end
        end
        y = y + 6
      end
    end
    sidebarScroll:Fit(y + 8)
  end
  window.refreshSidebar = rebuildSidebar

  -- Zone C: Main Content Pane + Sticky Header + Docked Preview + Scroll --------------------
  local mainPane = CreateFrame("Frame", nil, window)
  mainPane:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", CFG.GAP, 0)
  mainPane:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -CFG.MARGIN, CFG.MARGIN)
  window.mainPane = mainPane

  -- Sticky Page Header (uniform across every page!)
  local pageHeader = UI.Card(mainPane, 0.96)
  pageHeader:SetPoint("TOPLEFT", mainPane, "TOPLEFT", 0, 0)
  pageHeader:SetPoint("TOPRIGHT", mainPane, "TOPRIGHT", 0, 0)
  pageHeader:SetHeight(CFG.HEADER_H)
  window.pageHeader = pageHeader

  local hdrTitle = pageHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  hdrTitle:SetPoint("TOPLEFT", 12, -8)
  hdrTitle:SetJustifyH("LEFT")
  hdrTitle:SetTextColor(UI.COLOR.heading[1], UI.COLOR.heading[2], UI.COLOR.heading[3])

  local hdrSub = pageHeader:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hdrSub:SetPoint("TOPLEFT", 12, -30)
  hdrSub:SetHeight(14)
  hdrSub:SetJustifyH("LEFT")
  hdrSub:SetWordWrap(false)

  local hdrEnable = CreateFrame("CheckButton", nil, pageHeader)
  hdrEnable:SetSize(22, 22)
  hdrEnable:SetPoint("BOTTOMLEFT", 10, 4)
  UI.SkinCheck(hdrEnable)
  hdrEnable.label = hdrEnable:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hdrEnable.label:SetPoint("LEFT", hdrEnable, "RIGHT", 4, 0)
  local hdrState = pageHeader:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hdrState:SetPoint("LEFT", hdrEnable.label, "RIGHT", 10, 0)
  hdrState:SetJustifyH("LEFT")
  hdrState:SetWordWrap(false)

  -- Right-hand standardized action buttons in Sticky Page Header
  local hdrReload = UI.Button(pageHeader, BIT.L("Reload UI"), 88, function() UI.RequestReload() end)
  hdrReload:SetHeight(22)
  hdrReload:SetNormalFontObject("GameFontNormalSmall")
  hdrReload:SetHighlightFontObject("GameFontHighlightSmall")
  fitBtn(hdrReload, 86, 124)
  hdrReload:Hide()

  local hdrReset = UI.Button(pageHeader, BIT.L("Reset section"), 104, function()
    local page = currentPageId and Reg.GetPage(currentPageId) or nil
    confirmResetPage(page)
  end)
  hdrReset:SetHeight(22)
  hdrReset:SetNormalFontObject("GameFontNormalSmall")
  hdrReset:SetHighlightFontObject("GameFontHighlightSmall")
  hdrReset:Hide()

  local hdrTest = UI.Button(pageHeader, BIT.L("Test"), 82, nil)
  hdrTest:SetHeight(22)
  hdrTest:SetNormalFontObject("GameFontNormalSmall")
  hdrTest:SetHighlightFontObject("GameFontHighlightSmall")
  hdrTest:Hide()

  local hdrPreset = UI.Button(pageHeader, BIT.L("Look presets  v"), 118, nil)
  hdrPreset:SetHeight(22)
  hdrPreset:SetNormalFontObject("GameFontNormalSmall")
  hdrPreset:SetHighlightFontObject("GameFontHighlightSmall")
  hdrPreset:Hide()

  local hdrClearSearch = UI.Button(pageHeader, BIT.L("Clear search"), 102, function()
    activeSearch = ""
    searchBox:ClearQuery()
    if window.applySearch then window.applySearch() end
  end)
  hdrClearSearch:SetHeight(22)
  hdrClearSearch:SetNormalFontObject("GameFontNormalSmall")
  hdrClearSearch:SetHighlightFontObject("GameFontHighlightSmall")
  fitBtn(hdrClearSearch, 96, 136)
  hdrClearSearch:SetPoint("RIGHT", pageHeader, "RIGHT", -10, 0)
  hdrClearSearch:Hide()

  -- Workspace below Sticky Page Header: Docked Live Preview (left) + Content Scroll (right)
  local workspace = CreateFrame("Frame", nil, mainPane)
  workspace:SetPoint("TOPLEFT", pageHeader, "BOTTOMLEFT", 0, -CFG.GAP)
  workspace:SetPoint("BOTTOMRIGHT", mainPane, "BOTTOMRIGHT", 0, 0)
  window.workspace = workspace

  local previewDock = UI.Card(workspace, 0.94)
  previewDock:SetPoint("TOPLEFT", workspace, "TOPLEFT", 0, 0)
  previewDock:SetPoint("BOTTOMLEFT", workspace, "BOTTOMLEFT", 0, 0)
  previewDock:SetWidth(CFG.PREVIEW_W)
  previewDock:Hide()
  window.previewDock = previewDock

  local contentHolder = CreateFrame("Frame", nil, workspace)
  contentHolder:SetPoint("TOPLEFT", workspace, "TOPLEFT", 0, 0)
  contentHolder:SetPoint("BOTTOMRIGHT", workspace, "BOTTOMRIGHT", 0, 0)
  window.contentHolder = contentHolder

  local contentScroll = UI.ScrollColumn(contentHolder)
  contentScroll:SetAllPoints(contentHolder)
  window.contentScroll = contentScroll

  local legacyLayer = CreateFrame("Frame", nil, workspace)
  legacyLayer:SetAllPoints(workspace)
  legacyLayer:Hide()
  window.legacyLayer = legacyLayer

  local renderer
  local function jumpToOption(opt)
    if not opt or not opt.pageId then return end
    local targetPage = Reg.GetPage(opt.pageId)
    if not targetPage then return end
    activeSearch = ""
    searchBox:ClearQuery()
    groupCollapsed[targetPage.groupId] = false
    if opt.sectionId and renderer then
      renderer:SetAccordionOpen(opt.pageId, opt.sectionId, true)
    end
    selectPage(opt.pageId, true)
    if renderer and opt.id then
      local focusWidget = renderer:ScrollToOption(opt.id)
      if focusWidget and BIT.GamePadUI and BIT.GamePadUI.SelectedNode() then
        BIT.GamePadUI.FocusNode(window, focusWidget, "content")
      end
    end
  end

  renderer = Reg.CreateRenderer(contentScroll, {
    jumpToOption = jumpToOption,
    openPage = function(pid) selectPage(Reg.ResolvePageId(pid) or pid) end,
    onOptionChanged = function()
      if activePreview and type(activePreview.refresh) == "function" then
        pcall(activePreview.refresh)
      end
      if window.refreshSidebar then window.refreshSidebar() end
    end,
    onLayoutChanged = function()
      if BIT.GamePadUI then BIT.GamePadUI.Clear() end
    end,
  })
  window.renderer = renderer
  contentScroll.scroll:HookScript("OnSizeChanged", function()
    if window:IsShown() and renderer then renderer:CheckWidthChange() end
  end)

  -- Update Sticky Page Header for current page or active Search ----------------------------
  local function refreshHeader(searchShown, searchTotal)
    if activeSearch ~= "" then
      hdrTitle:SetText(BIT.L("Search Results"))
      hdrSub:ClearAllPoints()
      hdrSub:SetPoint("TOPLEFT", 12, -32)
      hdrSub:SetPoint("RIGHT", hdrClearSearch, "LEFT", -10, 0)
      local count = searchTotal or searchShown or 0
      hdrSub:SetText(string.format(BIT.L("%d matching settings for \"%s\""), count, UI.StripEscapes(activeSearch)))
      hdrSub:Show()
      hdrEnable:Hide()
      hdrState:Hide()
      hdrReload:Hide()
      hdrReset:Hide()
      hdrTest:Hide()
      hdrPreset:Hide()
      hdrClearSearch:Show()
      return
    end

    hdrClearSearch:Hide()
    local page = currentPageId and Reg.GetPage(currentPageId) or nil
    if not page then return end

    local title = page.literalTitle and (page.title or "") or BIT.L(page.title or "")
    if page.classBadge then
      title = title .. "  |cffaad372[" .. BIT.L("Hunter") .. "]|r"
    end
    hdrTitle:SetText(title)

    -- Right-to-left placement of standardized sticky actions
    local rightAnchor = pageHeader
    local rightOffset = -10
    local function placeRight(btn)
      btn:ClearAllPoints()
      if rightAnchor == pageHeader then
        btn:SetPoint("TOPRIGHT", pageHeader, "TOPRIGHT", rightOffset, -8)
      else
        btn:SetPoint("RIGHT", rightAnchor, "LEFT", -6, 0)
      end
      rightAnchor = btn
      rightOffset = 0
    end

    local modName = page.moduleName
    local pending = modName and ((BIT.state[modName] == "on") ~= BIT.IsSwitchedOn(modName)) or false
    if pending then
      hdrReload:Show()
      placeRight(hdrReload)
    else
      hdrReload:Hide()
    end

    local canReset = (type(page.onReset) == "function") or (modName ~= nil and not page.plain)
    if canReset then
      hdrReset:SetText(BIT.L(page.resetLabel or (page.onReset and "Reset section" or "Reset module")))
      fitBtn(hdrReset, 96, 140)
      hdrReset:Show()
      placeRight(hdrReset)
    else
      hdrReset:Hide()
    end

    if type(page.testAction) == "table" and (not modName or Reg.IsModuleReady(modName)) then
      local ta = page.testAction
      hdrTest:SetText(BIT.L(ta.label or "Test"))
      fitBtn(hdrTest, 74, 126)
      hdrTest:SetScript("OnClick", function()
        if ta.combatSafe == false and BIT.InCombat() then return end
        if type(ta.run) == "function" then ta.run() end
      end)
      if ta.tooltip then
        hdrTest:SetScript("OnEnter", function(self)
          GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
          GameTooltip:SetText(BIT.L(ta.label or "Test"), 1, 0.82, 0)
          GameTooltip:AddLine(BIT.L(ta.tooltip), 1, 1, 1, true)
          GameTooltip:Show()
        end)
        hdrTest:SetScript("OnLeave", function() GameTooltip:Hide() end)
      else
        hdrTest:SetScript("OnEnter", nil)
        hdrTest:SetScript("OnLeave", nil)
      end
      hdrTest:Show()
      placeRight(hdrTest)
    else
      hdrTest:Hide()
    end

    if type(page.presets) == "table" and (not modName or Reg.IsModuleReady(modName)) then
      local pr = page.presets
      hdrPreset:SetText(BIT.L(pr.buttonText or "Look presets  v"))
      fitBtn(hdrPreset, 114, 152)
      hdrPreset:SetScript("OnClick", function(self)
        if not (BIT.Looks and BIT.Looks.PickList) then return end
        local items = {}
        for _, p in ipairs(pr.list or {}) do
          items[#items + 1] = { id = p.id or p.label, label = p.label }
        end
        BIT.Looks.PickList(self, items, nil, function(id)
          for _, p in ipairs(pr.list or {}) do
            if (p.id or p.label) == id then
              if type(pr.apply) == "function" then pr.apply(p) end
              if window.renderer then window.renderer:RefreshValues() end
              if activePreview and type(activePreview.refresh) == "function" then pcall(activePreview.refresh) end
              break
            end
          end
        end)
      end)
      if pr.tooltip then
        hdrPreset:SetScript("OnEnter", function(self)
          GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
          GameTooltip:SetText(BIT.L("Look presets"), 1, 0.82, 0)
          GameTooltip:AddLine(BIT.L(pr.tooltip), 1, 1, 1, true)
          GameTooltip:Show()
        end)
        hdrPreset:SetScript("OnLeave", function() GameTooltip:Hide() end)
      else
        hdrPreset:SetScript("OnEnter", nil)
        hdrPreset:SetScript("OnLeave", nil)
      end
      hdrPreset:Show()
      placeRight(hdrPreset)
    else
      hdrPreset:Hide()
    end

    local leftRightBound = (rightAnchor ~= pageHeader) and rightAnchor or nil
    hdrTitle:ClearAllPoints()
    hdrTitle:SetPoint("TOPLEFT", 12, -7)
    if leftRightBound then
      hdrTitle:SetPoint("RIGHT", leftRightBound, "LEFT", -10, 0)
    else
      hdrTitle:SetPoint("RIGHT", pageHeader, "RIGHT", -12, 0)
    end

    if modName and not page.plain then
      hdrSub:Hide()
      hdrEnable:Show()
      hdrState:Show()
      hdrEnable.label:SetText(string.format(BIT.L("Enable %s"), pageName(modName, BIT.tabs[modName])))
      hdrEnable:SetChecked(BIT.IsSwitchedOn(modName))
      hdrEnable:SetScript("OnClick", function(self)
        local v = self:GetChecked() and true or false
        BIT.SetSwitchedOn(modName, v)
        BIT.SyncModuleSwitch(modName, v)
        if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
      end)
      hdrState:SetText(stateText(modName))
      hdrState:ClearAllPoints()
      hdrState:SetPoint("LEFT", hdrEnable.label, "RIGHT", 10, 0)
      hdrState:SetPoint("RIGHT", pageHeader, "RIGHT", -12, 0)
    else
      hdrEnable:Hide()
      hdrState:Hide()
      hdrSub:ClearAllPoints()
      hdrSub:SetPoint("TOPLEFT", 12, -32)
      hdrSub:SetPoint("RIGHT", pageHeader, "RIGHT", -12, 0)
      hdrSub:SetText(page.subtitle and BIT.L(page.subtitle) or "")
      hdrSub:Show()
    end
  end
  window.refreshHeader = refreshHeader

  -- Docked Live Preview management ---------------------------------------------------------
  local function hideActivePreview()
    if activePreview then
      if type(activePreview.onHide) == "function" then pcall(activePreview.onHide) end
      if type(activePreview.stop) == "function" then pcall(activePreview.stop) end
      if activePreview.frame then activePreview.frame:Hide() end
      activePreview = nil
    end
    previewDock:Hide()
  end

  local function syncWorkspaceLayout()
    updatePreviewButtonText()
    local page = currentPageId and Reg.GetPage(currentPageId) or nil
    local searching = activeSearch ~= ""

    if searching then
      hideActivePreview()
      if activeLegacyHost then activeLegacyHost:Hide(); activeLegacyHost = nil end
      legacyLayer:Hide()
      contentHolder:Show()
      contentHolder:ClearAllPoints()
      contentHolder:SetAllPoints(workspace)
      local shown, total = renderer:RenderSearch(activeSearch)
      refreshHeader(shown, total)
      return
    end

    if not page then return end

    -- Temporary legacy adapter path for not-yet-migrated modules
    if page.isLegacy then
      hideActivePreview()
      renderer:Clear()
      contentHolder:Hide()
      legacyLayer:Show()
      if activeLegacyHost then activeLegacyHost:Hide() end
      activeLegacyHost = mountLegacyPage(page, legacyLayer)
      refreshHeader()
      return
    end

    if activeLegacyHost then activeLegacyHost:Hide(); activeLegacyHost = nil end
    legacyLayer:Hide()
    contentHolder:Show()

    local canPreview = isPreviewEnabled() and type(page.previewBuilder) == "function"
      and (not page.moduleName or Reg.IsModuleReady(page.moduleName))

    if canPreview then
      local entry = previewCache[page.id]
      if not entry then
        local holder = CreateFrame("Frame", nil, previewDock)
        holder:SetAllPoints(previewDock)
        local ok, api = pcall(page.previewBuilder, holder, {
          refreshOptions = function()
            if renderer then renderer:RefreshValues() end
          end,
        })
        if ok then
          entry = type(api) == "table" and api or {}
          entry.frame = holder
          previewCache[page.id] = entry
        else
          holder:Hide()
          if BIT.Say then BIT.Say("Preview for " .. page.id .. " failed: " .. tostring(api)) end
        end
      end
      if entry then
        if activePreview and activePreview ~= entry then
          if type(activePreview.onHide) == "function" then pcall(activePreview.onHide) end
          if activePreview.frame then activePreview.frame:Hide() end
        end
        activePreview = entry
        entry.frame:Show()
        previewDock:Show()
        if type(entry.onShow) == "function" then pcall(entry.onShow) end
        if type(entry.refresh) == "function" then pcall(entry.refresh) end
        contentHolder:ClearAllPoints()
        contentHolder:SetPoint("TOPLEFT", previewDock, "TOPRIGHT", CFG.GAP, 0)
        contentHolder:SetPoint("BOTTOMRIGHT", workspace, "BOTTOMRIGHT", 0, 0)
      else
        hideActivePreview()
        contentHolder:ClearAllPoints()
        contentHolder:SetAllPoints(workspace)
      end
    else
      hideActivePreview()
      contentHolder:ClearAllPoints()
      contentHolder:SetAllPoints(workspace)
    end

    renderer:RenderPage(page.id)
    refreshHeader()
  end
  window.applyLayout = syncWorkspaceLayout
  window.applySearch = function()
    rebuildSidebar()
    syncWorkspaceLayout()
    if BIT.GamePadUI then BIT.GamePadUI.Clear() end
  end

  selectPage = function(pageId, force)
    local resolved = Reg.ResolvePageId(pageId) or pageId
    local page = Reg.GetPage(resolved)
    if not page then
      local all = Reg.GetAllPages()
      page = all[1]
      if not page then return end
    end
    if not force and activeSearch == "" and currentPageId == page.id and window:IsShown() then
      return
    end
    local prevPage = currentPageId and Reg.GetPage(currentPageId) or nil
    if prevPage and prevPage.id ~= page.id and type(prevPage.onHide) == "function" then
      pcall(prevPage.onHide)
    end
    currentPageId = page.id
    groupCollapsed[page.groupId] = false
    rebuildSidebar()
    syncWorkspaceLayout()
    if type(page.onShow) == "function" then pcall(page.onShow) end
    if BIT.GamePadUI then BIT.GamePadUI.Clear() end
    if type(window.refreshGamePadHints) == "function" then window.refreshGamePadHints() end
  end

  -- Keyboard Escape & Ctrl+F handling (combat-safe) ----------------------------------------
  UI.CloseOnEscape(window, function(self)
    if BIT.Looks and type(BIT.Looks.IsPickListShown) == "function" and BIT.Looks.IsPickListShown() then
      BIT.Looks.ClosePickList()
      return
    end
    if activeSearch ~= "" then
      activeSearch = ""
      searchBox:ClearQuery()
      window.applySearch()
      return
    end
    self:Hide()
  end, function(_, key)
    if key == "F" and type(IsControlKeyDown) == "function" and IsControlKeyDown() then
      searchBox:FocusSearch()
      return true
    end
    return false
  end)

  -- Responsive scaling + Gamepad bottom hint padding ---------------------------------------
  window.baseHeight = CFG.WIN_HEIGHT
  window.fit = function(extra)
    window:SetHeight(window.baseHeight + (extra or 0))
    local uw = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1280
    local uh = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 800
    window:SetScale(math.min(1, (uw - 24) / window:GetWidth(), (uh - 24) / window:GetHeight()))
  end
  window.fit(0)

  if BIT.GamePadUI then
    local pad = BIT.GamePadUI
    local topFrames = { topStrip }
    for _, ctrl in ipairs(titleBarControls) do topFrames[#topFrames + 1] = ctrl end
    pad.SetZones(window, {
      { id = "top",     frames = topFrames },
      { id = "sidebar", frame = sidebar },
      { id = "preview", frame = previewDock },
      { id = "content", frames = { pageHeader, contentHolder, legacyLayer } },
    })

    local hint = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("BOTTOMLEFT", 12, 3)
    hint:SetPoint("BOTTOMRIGHT", -12, 3)
    hint:SetJustifyH("LEFT")
    local function refreshHints()
      local enabled = C_GamePad and C_GamePad.IsEnabled and C_GamePad.IsEnabled()
        or GetCVarBool and GetCVarBool("GamePadEnable")
      hint:SetText(enabled and (pad.Hint() .. " · " .. string.format(BIT.L("%s/%s: switch pane"),
        pad.Key("PADLSHOULDER"), pad.Key("PADRSHOULDER"))) or "")
      hint:SetWordWrap(true)
      local padding = enabled and math.max(30, hint:GetStringHeight() + 8) or 0
      window.gamepadPadding = padding
      window.fit(padding)
      sidebar:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", CFG.MARGIN, CFG.MARGIN + padding)
      mainPane:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -CFG.MARGIN, CFG.MARGIN + padding)
    end
    window.refreshGamePadHints = refreshHints
    local events = CreateFrame("Frame", nil, window)
    for _, event in ipairs({ "UPDATE_BINDINGS", "CVAR_UPDATE", "GAME_PAD_ACTIVE_CHANGED", "GAME_PAD_CONFIGS_CHANGED" }) do
      pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", refreshHints)
    window:HookScript("OnShow", refreshHints)

    pad.Attach(window, function(self, key)
      local pickOpen = BIT.Looks and type(BIT.Looks.IsPickListShown) == "function" and BIT.Looks.IsPickListShown()
      if key == "PAD2" then
        if pickOpen then
          BIT.Looks.ClosePickList()
        elseif searchBox and type(searchBox.HasFocus) == "function" and searchBox:HasFocus() then
          searchBox:ClearFocus()
        elseif activeSearch ~= "" then
          activeSearch = ""
          searchBox:ClearQuery()
          window.applySearch()
        else
          self:Hide()
        end
        return true
      end
      if pickOpen and type(BIT.Looks.NavigatePickList) == "function"
          and (key == "PADDUP" or key == "PADDDOWN" or key == "PADDLEFT" or key == "PADDRIGHT" or key == "PAD1") then
        if BIT.Looks.NavigatePickList(key) then return true end
      end
      if key == "PADLSHOULDER" or key == "PADRSHOULDER" then
        return pad.SwitchZone(self, key == "PADLSHOULDER" and -1 or 1)
      end
      return pad.Navigate(self, key)
    end)
  end

  window:HookScript("OnShow", function()
    if type(window.refreshProfileButton) == "function" then window.refreshProfileButton() end
    if type(window.refreshArtButton) == "function" then window.refreshArtButton() end
    if type(window.refreshPresetButton) == "function" then window.refreshPresetButton() end
    rebuildSidebar()
    if activeSearch ~= "" then
      window.applySearch()
    else
      if currentPageId then syncWorkspaceLayout() end
    end
  end)

  window:HookScript("OnHide", function()
    if BIT.Looks and type(BIT.Looks.ClosePickList) == "function" then BIT.Looks.ClosePickList() end
    if activePreview and type(activePreview.onHide) == "function" then pcall(activePreview.onHide) end
    if activePreview and type(activePreview.stop) == "function" then pcall(activePreview.stop) end
    local page = currentPageId and Reg.GetPage(currentPageId) or nil
    if page and type(page.onHide) == "function" then pcall(page.onHide) end
  end)
end

---------------------------------------------------------------------------------------------
-- Public Settings API
---------------------------------------------------------------------------------------------

function BIT.RefreshSettingsChrome()
  if not window then return end
  if type(window.refreshProfileButton) == "function" then window.refreshProfileButton() end
  if type(window.refreshArtButton) == "function" then window.refreshArtButton() end
  if type(window.refreshPresetButton) == "function" then window.refreshPresetButton() end
  if type(window.refreshSidebar) == "function" then window.refreshSidebar() end
  if type(window.refreshHeader) == "function" and activeSearch == "" then window.refreshHeader() end
  if window.renderer and window:IsShown() then window.renderer:RefreshValues() end
  if BIT._refreshProfilesPage then BIT._refreshProfilesPage() end
  if BIT._refreshOverviewPage then BIT._refreshOverviewPage() end
end

function BIT.RelayoutSettings()
  if not window or not window:IsShown() or not window.renderer then return end
  window.renderer:Relayout()
end

function BIT.OpenSettings(nameOrPageId)
  if not window then createWindow() end
  if nameOrPageId then
    local pid = Reg.ResolvePageId(nameOrPageId)
    if pid then
      if window:IsShown() and activeSearch == "" and currentPageId == pid then
        window:Hide()
        return
      end
      if activeSearch ~= "" then
        activeSearch = ""
        window.searchBox:ClearQuery()
      end
      selectPage(pid, true)
      window:Show()
      return
    end
  end
  if window:IsShown() then
    window:Hide()
    return
  end
  if not currentPageId then
    local first = Reg.ResolvePageId("overview.dashboard") or (Reg.GetAllPages()[1] and Reg.GetAllPages()[1].id)
    if first then selectPage(first, true) end
  end
  window:Show()
end

function BIT.OpenSettingsSearch(query)
  if not window then createWindow() end
  window:Show()
  activeSearch = BIT.Trim(query or "")
  window.searchBox:SetQuery(activeSearch, true)
  if activeSearch == "" then window.searchBox:FocusSearch() end
end

---------------------------------------------------------------------------------------------
-- /upt and /usefulplates slash dispatcher & Blizzard Options > AddOns launcher
---------------------------------------------------------------------------------------------

BIT.commands = {}
function BIT.RegisterCommand(word, fn) BIT.commands[word] = fn end

BINDING_HEADER_USEFULPLATESANDTOOLTIPS = "DoesItDiePlus"
BINDING_NAME_USEFULPLATESANDTOOLTIPS_SETTINGS = "Open settings"
function UsefulPlatesAndTooltips_ToggleSettings() BIT.OpenSettings() end

BIT.RegisterCommand("art", function(rest)
  if not BIT.Art then return end
  local choice = type(rest) == "string" and rest:match("^%s*(%S+)") or nil
  choice = choice and choice:lower() or nil
  if choice == "2d" or choice == "3d" or choice == "pixel" or choice == "classic" then
    BIT.Art.Set(choice)
    BIT.Say(string.format(BIT.L("Art style: %s."), BIT.Art.Label()))
    return
  end
  BIT.Say(string.format(BIT.L("Art style: %s. /upt art 2d | pixel | classic"), BIT.Art.Label()))
end)

BIT.RegisterCommand("search", function(rest)
  BIT.OpenSettingsSearch(rest)
end)

BIT.tabWords = BIT.tabWords or {}

local function slash(msg)
  msg = type(msg) == "string" and msg or ""
  local word, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
  word = (word or ""):lower()
  if word == "" then BIT.OpenSettings() return end
  if BIT.commands[word] then BIT.commands[word](rest) return end
  local pid = Reg.ResolvePageId(word)
  if pid then BIT.OpenSettings(pid) return end
  local probeClause = BIT.commands and BIT.commands["probe"]
    and BIT.L("; /upt probe records what StatsInfo can read") or ""
  BIT.Say(string.format(BIT.L("/upt opens the settings; /upt <part> opens a part's tab (%s)%s; /upt lang sets the language."),
    table.concat(BIT.order, ", "), probeClause))
end

SLASH_USEFULPLATESANDTOOLTIPS1 = "/upt"
SLASH_USEFULPLATESANDTOOLTIPS2 = "/usefulplates"
if type(SlashCmdList) == "table" then SlashCmdList.USEFULPLATESANDTOOLTIPS = slash end

local function registerOptionsPage()
  local function openSettings()
    local function show()
      if not (window and window:IsShown()) then BIT.OpenSettings() end
    end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
      C_Timer.After(0, show)
    else
      show()
    end
  end
  if UI.RegisterSettingsLauncher("DoesItDiePlus",
      BIT.L("Open the settings window. You can also type /upt."), openSettings) then return end
  local panel = CreateFrame("Frame")
  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText("DoesItDiePlus")
  local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
  text:SetText(BIT.L("The settings have their own window. You can also type /upt."))
  local open = UI.Button(panel, BIT.L("Open settings"), 180, openSettings)
  open:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -14)
  if type(Settings) == "table" and type(Settings.RegisterCanvasLayoutCategory) == "function"
    and type(Settings.RegisterAddOnCategory) == "function" then
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, "DoesItDiePlus"))
  elseif type(InterfaceOptions_AddCategory) == "function" then
    panel.name = "DoesItDiePlus"
    InterfaceOptions_AddCategory(panel)
  end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
  BINDING_NAME_USEFULPLATESANDTOOLTIPS_SETTINGS = BIT.L("Open settings")
  local ok, err = pcall(registerOptionsPage)
  if not ok then BIT.Say("Options > AddOns page not added (" .. tostring(err) .. "); /upt still opens the settings.") end
  self:UnregisterAllEvents()
end)
