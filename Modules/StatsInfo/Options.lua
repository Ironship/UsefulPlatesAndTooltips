-- UsefulPlatesAndTooltips module StatsInfo: declarative settings (/upt stats, /upt upgrades) and static preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- Splits UX cleanly across "Item Comparison & Stat Weights" (tooltips.stats) and
-- "Upgrade Badges (Bags, Loot, Quests)" (tooltips.upgrades) while sharing BIT.DB().modules.StatsInfo.

local _, BIT = ...
local M = BIT.Module("StatsInfo")
local Reg = BIT.SettingsRegistry
local core = M._core
local DEFAULTS, DIVIDER, ICONS = core.DEFAULTS, core.DIVIDER, core.ICONS
local MAX_PERCENT, UP = core.MAX_PERCENT, core.UP
local WORTH_SHORT, WORTH_WORDS = core.WORTH_SHORT, core.WORTH_WORDS
local ask, charClass, gearLine, icon = core.ask, core.charClass, core.gearLine, core.icon
local ratingTemplate, tooltipWantsFull = core.ratingTemplate, core.tooltipWantsFull
local worthValue, worthWord = core.worthValue, core.worthWord

local SAMPLE = {
  title = "Embossed Leather Vest (sample)",
  itemLines = {
    { "Item Level 28", 0.5, 0.5, 0.5 },
    { "120 Armor", 1, 1, 1 },
    { "+3 Stamina", 1, 1, 1 },
    { "+3 Intellect", 1, 1, 1 },
  },
  against = "an empty slot",
  stats = {
    { stat = "+3 Stamina", value = 30, kind = "health" },
    { stat = "+3 Intellect", value = 45, kind = "mana" },
  },
  specs = {
    { icon = "Interface\\Icons\\Spell_Shadow_DeathCoil", name = "Affliction", number = ">300" },
    { icon = "Interface\\Icons\\Spell_Shadow_RainOfFire", name = "Destruction", number = "25" },
  },
}

local TIP_LINES = 20
local BAG_SLOT = 36
local SCENE_HEIGHT = 280
local MIN_FONT, MAX_FONT = 6, 24
local MIN_SCALE, MAX_SCALE = 0.5, 2

local function sampleLines(iconSize)
  local s = M.settings or DEFAULTS
  local out = {}
  local function add(text, r, g, b, isDivider) out[#out + 1] = { text = text, r = r, g = g, b = b, divider = isDivider } end
  add(BIT.L(SAMPLE.title), 1, 1, 1)
  for _, l in ipairs(SAMPLE.itemLines) do add(BIT.L(l[1]), l[2], l[3], l[4]) end
  if not tooltipWantsFull() then
    if s.compare or s.specs then
      local best = SAMPLE.specs[1]
      add(gearLine({ percent = MAX_PERCENT, capped = true, noBaseline = true, kind = "damage" },
        best, { against = {} }), 1, 1, 1)
    end
    return out
  end
  if s.compare then
    add(DIVIDER, 1, 1, 1, true)
    local against = BIT.L(SAMPLE.against)
    if s.icons then
      add(string.format(BIT.L("Against %s"), against), 0.4, 0.73, 1)
      if s.worth then
        local row = {}
        for _, d in ipairs(SAMPLE.stats) do
          row[#row + 1] = icon(ICONS[d.kind], iconSize) .. " " .. UP .. worthValue(d.kind, d.value)
            .. " " .. BIT.L(WORTH_SHORT[d.kind]) .. "|r"
        end
        add(table.concat(row, "   "), 0.7, 0.7, 0.7)
      end
    else
      add(string.format(BIT.L("Against %s:"), against), 0.4, 0.73, 1)
      for _, d in ipairs(SAMPLE.stats) do
        if s.worth then
          add("  " .. UP .. BIT.L(d.stat) .. "|r: " .. UP .. worthWord(d.kind, d.value) .. "|r", 0.7, 0.7, 0.7)
        end
      end
    end
  end
  if s.specs then
    add(DIVIDER, 1, 1, 1, true)
    for _, r in ipairs(SAMPLE.specs) do
      local rating = string.format(ratingTemplate("damage", true), r.number)
      if s.icons then
        add(icon(r.icon, iconSize) .. " " .. BIT.L(r.name) .. ": " .. rating, 1, 1, 1)
      else
        add("  " .. BIT.L(r.name) .. ": " .. rating, 0.8, 0.8, 0.8)
      end
    end
  end
  return out
end

local function buildMockTooltip(scene)
  local tip = CreateFrame("Frame", nil, scene, BackdropTemplateMixin and "BackdropTemplate" or nil)
  BIT.UI.Backdrop(tip, 0.09, 0.98)
  scene.tip = tip
  scene.tipLines = {}
  scene.tipDividers = {}
  for i = 1, TIP_LINES do
    local line = tip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line:SetJustifyH("LEFT")
    line:SetWordWrap(true)
    scene.tipLines[i] = line
    local div = tip:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetColorTexture(1, 0.82, 0.23, 0.20)
    div:Hide()
    scene.tipDividers[i] = div
  end
  scene.bagSlots = {}
  local faces = { "Interface\\Icons\\INV_Chest_Leather_01", "Interface\\Icons\\INV_Boots_05",
    "Interface\\Icons\\INV_Gauntlets_04" }
  for i = 1, 3 do
    local slot = CreateFrame("Frame", nil, scene)
    slot:SetSize(BAG_SLOT, BAG_SLOT)
    local face = slot:CreateTexture(nil, "BACKGROUND")
    face:SetAllPoints()
    face:SetTexture(faces[i])
    face:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local badge = CreateFrame("Frame", nil, slot)
    badge:EnableMouse(false)
    badge:SetSize(24, 24)
    badge:SetPoint("TOPRIGHT", slot, "TOPRIGHT", -2, -2)
    slot.badge = badge
    scene.bagSlots[i] = slot
  end
  scene.bag = scene.bagSlots[1]
  local coin = scene.bag:CreateTexture(nil, "ARTWORK")
  coin:SetSize(14, 14)
  coin:SetPoint("TOPLEFT", scene.bag, "TOPLEFT", 1, -1)
  coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
  scene.junkCoin = coin
  scene.caption = scene:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  scene.caption:SetJustifyH("LEFT")
  scene.caption:SetText(BIT.L("Static sample. The coin stands for another addon's junk mark; the arrows "
    .. "follow the Upgrade Badges page. Live upgrades are rated against your gear."))
  local rewards = CreateFrame("Frame", nil, scene)
  rewards:SetSize(184, 48)
  scene.questRewardRow = rewards
  local rewardLabel = rewards:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  rewardLabel:SetJustifyH("LEFT")
  rewardLabel:SetText(BIT.L("Quest rewards (sample)"))
  scene.questRewardLabel = rewardLabel
  scene.questRewardIcons, scene.questRewardArrows, scene.questBestArrows = {}, {}, {}
  local rewardTextures = {
    "Interface\\Icons\\INV_Weapon_Shortblade_01",
    "Interface\\Icons\\INV_Staff_13",
    "Interface\\Icons\\INV_Misc_QuestionMark",
  }
  for i, texture in ipairs(rewardTextures) do
    local item = CreateFrame("Frame", nil, rewards)
    item:SetSize(32, 32)
    local itemIcon = item:CreateTexture(nil, "BACKGROUND")
    itemIcon:SetAllPoints()
    itemIcon:SetTexture(texture)
    scene.questRewardIcons[i] = item
    if i < 3 then
      local upTex = BIT and BIT.Art and BIT.Art.Texture("arrowUp")
        or "Interface\\AddOns\\UsefulPlatesAndTooltips\\Modules\\StatsInfo\\Textures\\ArrowUp"
      local flipUp = BIT and BIT.Art and BIT.Art.ArrowFlipUp and BIT.Art.ArrowFlipUp() or false
      local arrow = item:CreateTexture(nil, "OVERLAY")
      arrow:SetTexture(upTex)
      if flipUp then arrow:SetTexCoord(0, 1, 1, 0) else arrow:SetTexCoord(0, 1, 0, 1) end
      arrow:SetVertexColor(1, 1, 1, 1)
      scene.questRewardArrows[i] = arrow
      if i == 2 then
        local bestArrow = item:CreateTexture(nil, "OVERLAY")
        bestArrow:SetTexture(upTex)
        if flipUp then bestArrow:SetTexCoord(0, 1, 1, 0) else bestArrow:SetTexCoord(0, 1, 0, 1) end
        bestArrow:SetVertexColor(1, 1, 1, 1)
        scene.questBestArrows[i] = bestArrow
      end
    end
  end
end

local function sampleBagVerdicts()
  local first, second = SAMPLE.specs[1], SAMPLE.specs[2] or SAMPLE.specs[1]
  return {
    { verdict = "up", beneficiaries = { { spec = { icon = first.icon } }, { spec = { icon = second.icon } } } },
    { verdict = "up", beneficiaries = {} },
    { verdict = "down" },
  }
end

local function clamp(v, lo, hi)
  if type(v) ~= "number" then return lo end
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

local function renderMockTooltip(scene, style)
  style = type(style) == "table" and style or {}
  local rawFs = clamp(tonumber(style.fontSize) or 12, MIN_FONT, MAX_FONT)
  local scale = clamp(tonumber(style.scale) or 1, MIN_SCALE, MAX_SCALE)
  local opacity = clamp(tonumber(style.opacity) or 1, 0, 1)
  local font = type(style.font) == "string" and style.font or "Fonts\\FRIZQT__.TTF"
  local outline = (style.outline == "NONE" or type(style.outline) ~= "string") and "" or style.outline
  local width = tonumber(ask(scene.GetWidth, scene)) or 274
  local docked = scene._inDockPreview == true or width < 320
  local fs = rawFs
  local bodyOutline = outline
  if docked then
    local baseSize = 10
    if GameFontHighlightSmall and type(GameFontHighlightSmall.GetFont) == "function" then
      local okF, _, gfSize = pcall(GameFontHighlightSmall.GetFont, GameFontHighlightSmall)
      if okF and type(gfSize) == "number" and gfSize >= 6 and gfSize <= 18 then baseSize = gfSize end
    end
    fs = clamp(math.floor((rawFs / 12) * baseSize + 0.5), 7, 16)
    bodyOutline = (style.outline == "THICKOUTLINE") and "OUTLINE" or ""
  end
  scene:SetHeight(SCENE_HEIGHT)
  local function measure(slot, fallback)
    local h = tonumber(ask(slot.GetStringHeight, slot))
    if h and h > 0 then return h end
    return fallback
  end
  if scene.title then
    if BIT.Style and BIT.Style.ApplyText then pcall(BIT.Style.ApplyText, scene.title, style, "text") end
    if docked then
      scene.title:SetFontObject("GameFontNormalSmall")
      scene.title:SetTextColor(0.95, 0.78, 0.29, opacity)
      scene.title:SetWordWrap(false)
    else
      scene.title:SetFont(font, fs, outline)
    end
    scene.title:ClearAllPoints()
    scene.title:SetPoint("TOPLEFT", 8, -4)
    scene.title:SetPoint("RIGHT", scene, "RIGHT", -8, 0)
    scene.title:SetText(BIT.L("Preview: sample item"))
    scene.title:SetHeight(0)
  end
  local titleDepth = scene.title and (measure(scene.title, (docked and 12 or fs) + 4) + 8) or (fs + 16)
  local bagSize = clamp(math.floor(BAG_SLOT * scale + 0.5), 18, 54)
  local k = bagSize / BAG_SLOT
  local captionFont = docked and clamp(fs - 1, 8, 11) or clamp(fs - 2, 9, 14)
  local caption = scene.caption
  caption:ClearAllPoints()
  caption:SetPoint("BOTTOMLEFT", scene, "BOTTOMLEFT", 8, 6)
  caption:SetPoint("BOTTOMRIGHT", scene, "BOTTOMRIGHT", -8, 6)
  if docked then
    caption:SetFontObject("GameFontDisableSmall")
  else
    caption:SetFont(font, captionFont, bodyOutline)
  end
  caption:SetTextColor(0.68, 0.72, 0.78, opacity)
  if not scene.captionRule and BIT.UI and BIT.UI.COLOR then
    local rule = scene:CreateTexture(nil, "ARTWORK")
    local d = BIT.UI.COLOR.divider
    rule:SetColorTexture(d[1], d[2], d[3], d[4])
    rule:SetHeight(1)
    rule:SetPoint("BOTTOMLEFT", caption, "TOPLEFT", 0, 6)
    rule:SetPoint("RIGHT", scene, "RIGHT", -8, 0)
    scene.captionRule = rule
  end
  local captionH = measure(caption, captionFont + 2) + 8
  local rewardSize = math.max(18, math.floor(30 * scale + 0.5))
  local markerSize = math.max(14, math.floor(22 * scale + 0.5))
  local showQuestArrows = (M.settings or DEFAULTS).questMarkers ~= false
  local iconSize = clamp(math.floor((docked and 11 or 12) * scale + 0.5), 8, docked and 16 or 24)
  local lines = sampleLines(iconSize)
  local tip = scene.tip
  tip:ClearAllPoints()
  tip:SetPoint("TOPLEFT", 8, -titleDepth)
  local cardW = clamp(math.floor((docked and (width - 16) or 258) * scale + 0.5), 120, math.max(120, width - 16))
  tip:SetWidth(cardW)
  local rowBox = (fs + 3) * (docked and 1 or scale)
  local y = 8
  for i, slot in ipairs(scene.tipLines) do
    local entry = lines[i]
    local div = scene.tipDividers and scene.tipDividers[i]
    slot:ClearAllPoints()
    if entry and entry.divider and div then
      slot:SetText("")
      slot:Hide()
      div:ClearAllPoints()
      div:SetPoint("TOPLEFT", tip, "TOPLEFT", 8, -(y + 3))
      div:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -8, -(y + 3))
      div:SetAlpha(opacity)
      div:Show()
      y = y + 8
    elseif entry then
      if div then div:Hide() end
      slot:SetText(entry.text)
      if docked and font == (STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF") and rawFs == 12 and bodyOutline == "" then
        slot:SetFontObject("GameFontHighlightSmall")
      else
        slot:SetFont(font, fs, bodyOutline)
      end
      slot:SetTextColor(entry.r, entry.g, entry.b, opacity)
      slot:SetPoint("TOPLEFT", tip, "TOPLEFT", 8, -y)
      slot:SetPoint("RIGHT", tip, "RIGHT", -8, 0)
      local h = math.max(measure(slot, fs + 3), rowBox)
      slot:Show()
      y = y + h
    else
      if div then div:Hide() end
      slot:SetText("")
      slot:Hide()
    end
  end
  tip:SetHeight(y + 6)
  local bagTop = titleDepth + y + 12
  local showBagArrows = (M.settings or DEFAULTS).bagMarkers ~= false
  local verdicts = sampleBagVerdicts()
  for i, slot in ipairs(scene.bagSlots) do
    slot:SetScale(k)
    slot:SetAlpha(opacity)
    slot:ClearAllPoints()
    slot:SetPoint("TOPLEFT", scene, "TOPLEFT", (8 + (i - 1) * (bagSize + 8)) / k, -bagTop / k)
    if type(M.SeatMarker) == "function" then pcall(M.SeatMarker, slot.badge, slot) end
    if type(M.PaintVerdictMarker) == "function" then
      pcall(M.PaintVerdictMarker, slot.badge, showBagArrows and verdicts[i] or nil)
    end
  end
  local rewardTop = bagTop + bagSize + 10
  local rewardRow = scene.questRewardRow
  rewardRow:ClearAllPoints()
  rewardRow:SetPoint("TOPLEFT", scene, "TOPLEFT", 8, -rewardTop)
  rewardRow:SetSize(math.max(184, 3 * rewardSize + 16), captionFont + rewardSize + 8)
  rewardRow:SetAlpha(opacity)
  scene.questRewardLabel:ClearAllPoints()
  scene.questRewardLabel:SetPoint("TOPLEFT", rewardRow, "TOPLEFT", 0, 0)
  if docked then
    scene.questRewardLabel:SetFontObject("GameFontDisableSmall")
  else
    scene.questRewardLabel:SetFont(font, captionFont, bodyOutline)
  end
  scene.questRewardLabel:SetTextColor(0.68, 0.72, 0.78, opacity)
  local upTex = BIT and BIT.Art and BIT.Art.Texture("arrowUp")
    or "Interface\\AddOns\\UsefulPlatesAndTooltips\\Modules\\StatsInfo\\Textures\\ArrowUp"
  local flipUp = BIT and BIT.Art and BIT.Art.ArrowFlipUp and BIT.Art.ArrowFlipUp() or false
  for i, item in ipairs(scene.questRewardIcons) do
    item:ClearAllPoints()
    item:SetPoint("TOPLEFT", rewardRow, "TOPLEFT", (i - 1) * (rewardSize + 8), -captionFont - 4)
    item:SetSize(rewardSize, rewardSize)
    local arrow = scene.questRewardArrows[i]
    if arrow then
      arrow:SetTexture(upTex)
      if flipUp then arrow:SetTexCoord(0, 1, 1, 0) else arrow:SetTexCoord(0, 1, 0, 1) end
      arrow:SetSize(markerSize, markerSize)
      arrow:ClearAllPoints()
      arrow:SetPoint("TOPRIGHT", item, "TOPRIGHT", -1, -1)
      arrow:SetShown(showQuestArrows)
    end
    local bestArrow = scene.questBestArrows[i]
    if bestArrow then
      bestArrow:SetTexture(upTex)
      if flipUp then bestArrow:SetTexCoord(0, 1, 1, 0) else bestArrow:SetTexCoord(0, 1, 0, 1) end
      bestArrow:SetSize(math.floor(markerSize * 0.75), math.floor(markerSize * 0.75))
      bestArrow:ClearAllPoints()
      bestArrow:SetPoint("TOPRIGHT", item, "TOPRIGHT", -8, -8)
      bestArrow:SetShown(showQuestArrows)
    end
  end
  scene:SetHeight(rewardTop + captionFont + rewardSize + 8 + captionH + 14)
  if scene.onLayout then scene.onLayout() end
end

local function buildStatsPreview(parent)
  local scene = CreateFrame("Frame", nil, parent)
  scene:SetSize(560, SCENE_HEIGHT)
  scene.title = scene:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  scene.title:SetText(BIT.L("StatsInfo sample (not your gear)"))
  buildMockTooltip(scene)
  return scene
end

local function resolvedStyle()
  if BIT.Style and BIT.Style.Resolve then
    local ok, s = pcall(BIT.Style.Resolve, "StatsInfo")
    if ok and type(s) == "table" then return s end
  end
  return {}
end

local previewInstances = {}
local function renderAllPreviews()
  local st = resolvedStyle()
  for _, inst in ipairs(previewInstances) do
    if inst.scene then renderMockTooltip(inst.scene, st) end
    for _, sl in ipairs(inst.sliders or {}) do
      if type(sl.Refresh) == "function" then pcall(sl.Refresh, sl) end
    end
  end
end

local function styleGet(key, fallback)
  return function() return tonumber(resolvedStyle()[key]) or fallback end
end

local function styleSet(key)
  return function(v)
    if BIT.Style and BIT.Style.Set then pcall(BIT.Style.Set, "StatsInfo", key, v) end
    renderAllPreviews()
  end
end

local function buildDockedPreview(dock)
  local UI, Rows = BIT.UI, BIT.Looks.Rows
  UI.PreviewHeader(dock, "Live preview", 12)

  local col = UI.ScrollColumn(dock, { thin = true })
  col:SetPoint("TOPLEFT", dock, "TOPLEFT", 4, -6)
  col:SetPoint("BOTTOMRIGHT", dock, "BOTTOMRIGHT", -4, 6)
  local inner = col.content

  local pane = CreateFrame("Frame", nil, inner)
  pane._inDockPreview = true
  pane:SetPoint("TOPLEFT", inner, "TOPLEFT", 0, 0)
  pane:SetWidth(272)
  pane.title = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  buildMockTooltip(pane)

  local tryIt = BIT.Looks.TryItHeader(inner, pane, 4, -8)
  local tryLayout = BIT.Looks.PREVIEW_LAYOUT
  local fontSlider = Rows.Slider(inner, "Font size", MIN_FONT, MAX_FONT, 1,
    styleGet("fontSize", 12), styleSet("fontSize"),
    { layout = tryLayout, suffix = " px",
      tooltip = "Preview only: changes the font size of the sample card without touching the live game tooltip." })
  local scaleSlider = Rows.Slider(inner, "Scale", MIN_SCALE, MAX_SCALE, 0.05,
    styleGet("scale", 1), styleSet("scale"),
    { layout = tryLayout, display = function(v) return string.format("%.2fx", v) end,
      tooltip = "Preview only: zooms the sample tooltip and bag slots without touching the live game UI." })
  local opacitySlider = Rows.Slider(inner, "Opacity", 0, 1, 0.05,
    styleGet("opacity", 1), styleSet("opacity"),
    { layout = tryLayout, display = function(v) return math.floor(v * 100 + 0.5) .. "%" end,
      tooltip = "Preview only: adjusts the sample card's opacity without touching the live game UI." })
  fontSlider:SetPoint("TOPLEFT", tryIt, "BOTTOMLEFT", -6, -4)
  scaleSlider:SetPoint("TOPLEFT", fontSlider, "BOTTOMLEFT", 0, 0)
  opacitySlider:SetPoint("TOPLEFT", scaleSlider, "BOTTOMLEFT", 0, 0)

  pane.onLayout = function()
    local slidersH = (fontSlider:GetHeight() or 26) + (scaleSlider:GetHeight() or 26) + (opacitySlider:GetHeight() or 26)
    col:Fit((pane:GetHeight() or 280) + 32 + slidersH + 16)
  end

  local inst = { scene = pane, sliders = { fontSlider, scaleSlider, opacitySlider } }
  previewInstances[#previewInstances + 1] = inst

  pane:RegisterEvent("MODIFIER_STATE_CHANGED")
  pane:SetScript("OnEvent", function(_, _, key)
    if pane:IsVisible() and (key == "LSHIFT" or key == "RSHIFT") then renderAllPreviews() end
  end)

  renderAllPreviews()
  return { refresh = renderAllPreviews, onShow = renderAllPreviews }
end

---------------------------------------------------------------------------------------------
-- Subscriptions + Hub registration
---------------------------------------------------------------------------------------------

if BIT.Style and BIT.Style.Subscribe then
  pcall(BIT.Style.Subscribe, "StatsInfo", renderAllPreviews)
end
if BIT.Art and type(BIT.Art.Subscribe) == "function" then
  BIT.Art.Subscribe(renderAllPreviews)
end
if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
  BIT.Presets.Subscribe(renderAllPreviews)
end

BIT.RegisterTab("StatsInfo", {
  defaults = DEFAULTS,
  buildPreview = buildStatsPreview,
  previewRender = renderMockTooltip,
  capabilities = { roles = { "text" }, shapes = false, geometry = false, border = false, font = true, scale = true, opacity = true },
  title = "StatsInfo",
  summary = "In an item's tooltip: what its stats change against the item you wear in that slot.",
})
BIT.tabWords.stats = "StatsInfo"

---------------------------------------------------------------------------------------------
-- Declarative Pages: tooltips.stats + tooltips.upgrades (Forever only)
---------------------------------------------------------------------------------------------

if Reg then
  local STAT_PAGE = "tooltips.stats"
  local UPG_PAGE = "tooltips.upgrades"

  local function apply(key, value, quiet)
    M.settings[key] = value
    if key == "bagMarkers" then
      if value then M.EnableBagMarkers() else M.DisableBagMarkers() end
    elseif key == "questMarkers" then
      if value then M.EnableQuestMarkers() else M.DisableQuestMarkers() end
    elseif key == "worldMarkers" then
      if value and M.EnableWorldMarkers then M.EnableWorldMarkers()
      elseif not value and M.DisableWorldMarkers then M.DisableWorldMarkers() end
    end
    if quiet then return end
    if type(M.RefreshBags) == "function" then M.RefreshBags(true) end
    if type(M.RefreshWorldMarkers) == "function" then M.RefreshWorldMarkers() end
    if type(M.ScheduleQuestRefresh) == "function" then M.ScheduleQuestRefresh()
    elseif type(M.UpdateQuestRewards) == "function" then M.UpdateQuestRewards() end
    renderAllPreviews()
  end

  local function getK(k) return function() return (M.settings or DEFAULTS)[k] end end
  local function setK(k) return function(v) apply(k, v) end end
  local function manualOff() return (M.settings or DEFAULTS).specFilter ~= "manual" end
  local function arrowsOff()
    local s = M.settings or DEFAULTS
    return not (s.bagMarkers or s.worldMarkers)
  end

  local STAT_RESET_KEYS = {
    "compare", "worth", "specs", "icons", "caps", "effects", "consumables", "tankCaps",
    "specFilter", "specDamage", "specTank", "specHealing", "detail",
  }
  local UPG_RESET_KEYS = {
    "bagMarkers", "bagSpecIcons", "questMarkers", "worldMarkers",
    "bagArrowCorner", "bagArrowX", "bagArrowY", "bagArrowScale", "bagNativeUp",
  }

  -- Page 4.1: Item Comparison & Stat Weights
  Reg.RegisterPage({
    id = STAT_PAGE,
    groupId = "tooltips",
    title = "Item Comparison & Stat Weights",
    subtitle = "Stat deltas against equipped gear, hit/expertise caps, trinket effects, consumables and ForeverSim spec ratings.",
    order = 1,
    moduleName = "StatsInfo",
    clientFilter = "forever",
    legacyTabName = "StatsInfo",
    tabWords = { "stats", "statsinfo" },
    previewBuilder = buildDockedPreview,
    resetLabel = "Reset section",
    onReset = function()
      for _, k in ipairs(STAT_RESET_KEYS) do apply(k, DEFAULTS[k], true) end
      local cls = charClass()
      local specs = cls and M.SPECS and M.SPECS[cls]
      if specs then
        for _, sp in ipairs(specs) do apply("spec:" .. tostring(sp.name), nil, true) end
      end
      if type(M.RefreshBags) == "function" then M.RefreshBags(true) end
      if type(M.RefreshWorldMarkers) == "function" then M.RefreshWorldMarkers() end
      if type(M.ScheduleQuestRefresh) == "function" then M.ScheduleQuestRefresh()
      elseif type(M.UpdateQuestRewards) == "function" then M.UpdateQuestRewards() end
      renderAllPreviews()
    end,
  })

  Reg.RegisterSection({
    id = "tooltip_lines", pageId = STAT_PAGE, title = "In the Item's Tooltip", order = 1,
    note = "Hold Shift on an item tooltip for the full breakdown when compact mode is active.",
    keywords = { "tooltip", "compare", "stats", "caps", "hit", "expertise", "trinket", "set bonus", "consumables", "tank", "compact" },
  })
  Reg.RegisterOptions({
    { id = "stats.compare", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox",
      label = "Show what the item changes against the equipped one",
      tooltip = "The differences against the item you wear in that slot, in the item's tooltip.",
      keywords = { "compare", "equipped", "delta", "tooltip" }, get = getK("compare"), set = setK("compare") },
    { id = "stats.worth", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox", indent = 1,
      label = "Under each stat, what it gives you",
      disabled = function() return not (M.settings or DEFAULTS).compare end,
      tooltip = "Health, mana, armor, attack power, crit, hit and the rest, under each difference.",
      keywords = { "worth", "health", "mana", "crit", "armor" }, get = getK("worth"), set = setK("worth") },
    { id = "stats.specs", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox",
      label = "How each spec of your class rates the item",
      tooltip = "Shows ForeverSim stat weight percentage ratings per spec.",
      keywords = { "specs", "weights", "foreversim", "rating", "upgrade" }, get = getK("specs"), set = setK("specs") },
    { id = "stats.icons", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox",
      label = "Icons instead of words",
      tooltip = "Icons and one line each, instead of words.",
      keywords = { "icons", "compact", "words" }, get = getK("icons"), set = setK("icons") },
    { id = "stats.caps", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox",
      label = "Count hit and expertise only up to their caps",
      tooltip = "Spell hit counts up to 17%, melee and ranged hit up to 8% (dual-wield Rogues cap at 27%; Fury Warriors use a soft 8% / hard 27% cap), expertise up to 6.5%. Above a cap extra points lose value. Uses your current hit and expertise from the character sheet. Off: every point counts in full.",
      keywords = { "hit", "expertise", "cap", "17%", "8%", "6.5%" }, get = getK("caps"), set = setK("caps") },
    { id = "stats.effects", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox",
      label = "Count effects and set bonuses in the ratings",
      tooltip = "A trinket is mostly its use effect, a set piece its set's bonus: the ratings, the arrows and the quest reward marks count them (an effect that is up part of the time counts for that part). Damage, healing and stacking effects are not stats; such an item says it has one that is not rated.",
      keywords = { "trinket", "proc", "effects", "set bonus" }, get = getK("effects"), set = setK("effects") },
    { id = "stats.consumables", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox",
      label = "Rate elixirs, flasks, food, potions and scrolls",
      tooltip = "Under a consumable that gives stats, what its buff is worth to each spec, as a share of what your gear is worth.",
      keywords = { "consumables", "elixir", "flask", "food", "potion", "scroll" }, get = getK("consumables"), set = setK("consumables") },
    { id = "stats.tankCaps", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox",
      label = "Tank lines: uncrittable and avoidance",
      tooltip = "Under a tank's gear: how far the defense skill is from uncrittable (a boss three levels above you) and where avoidance stands against its cap. Off: both lines are left out and the tank ratings stay. They show only while a tank spec is rated (Specs to rate).",
      keywords = { "tank", "defense", "uncrittable", "avoidance", "dodge", "parry" }, get = getK("tankCaps"), set = setK("tankCaps") },
    { id = "stats.detail", pageId = STAT_PAGE, sectionId = "tooltip_lines", type = "checkbox",
      label = "Always show the full tooltip",
      tooltip = "Off: one line, the best spec and its arrow. Hold Shift for the full breakdown.",
      keywords = { "full", "compact", "shift", "detail" },
      get = function() return (M.settings or DEFAULTS).detail == "full" end,
      set = function(v) apply("detail", v and "full" or "compact") end },
  })

  Reg.RegisterSection({
    id = "specs", pageId = STAT_PAGE, title = "Specs to Rate", order = 2,
    note = "Also governs bag, loot, merchant and quest reward upgrade arrows and beneficiary spec icons.",
    keywords = { "spec", "talent", "damage", "tank", "healer", "filter", "role" },
    dynamicOptions = function()
      local out = {}
      local cls = charClass()
      local pickSpecs = cls and M.SPECS and M.SPECS[cls]
      if pickSpecs and #pickSpecs > 1 then
        for i, sp in ipairs(pickSpecs) do
          local key = "spec:" .. tostring(sp.name)
          out[#out + 1] = {
            id = "stats.spec." .. tostring(sp.name),
            order = 10 + i,
            type = "checkbox",
            indent = 1,
            label = sp.name,
            disabled = manualOff,
            tooltip = "Rate this spec. Off: its lines, arrows and quest marks are left out. Needs Manual.",
            keywords = { "spec", sp.name, cls },
            get = function() return (M.settings or DEFAULTS)[key] ~= false end,
            set = function(v) apply(key, v) end,
          }
        end
      end
      return out
    end,
  })
  Reg.RegisterOptions({
    { id = "stats.specFilter", pageId = STAT_PAGE, sectionId = "specs", order = 1, type = "dropdown",
      label = "Specs to rate",
      options = {
        { id = "all",    label = "All specs of the class" },
        { id = "auto",   label = "Automatic: my talent spec" },
        { id = "manual", label = "Manual: pick the roles" },
      },
      tooltip = "Which specs the tooltip rates, the arrows on bags, loot and quest rewards count, and the spec icon names. Automatic follows the talent tree you have your points in (all specs if the game does not say). Manual uses the boxes below.",
      keywords = { "spec filter", "automatic", "manual", "all specs" }, get = getK("specFilter"), set = setK("specFilter") },
    { id = "stats.specDamage", pageId = STAT_PAGE, sectionId = "specs", order = 2, type = "checkbox", indent = 1,
      label = "Damage specs", disabled = manualOff,
      tooltip = "Rate the damage specs of your class. Needs Manual.", keywords = { "damage", "dps", "role" },
      get = getK("specDamage"), set = setK("specDamage") },
    { id = "stats.specTank", pageId = STAT_PAGE, sectionId = "specs", order = 3, type = "checkbox", indent = 1,
      label = "Tank specs", disabled = manualOff,
      tooltip = "Rate the tank specs, and show the tank caps lines (uncrittable, avoidance). Needs Manual.",
      keywords = { "tank", "role" }, get = getK("specTank"), set = setK("specTank") },
    { id = "stats.specHealing", pageId = STAT_PAGE, sectionId = "specs", order = 4, type = "checkbox", indent = 1,
      label = "Healer specs", disabled = manualOff,
      tooltip = "Rate the healer specs (an approximate score). Needs Manual.", keywords = { "healer", "healing", "role" },
      get = getK("specHealing"), set = setK("specHealing") },
  })

  Reg.RegisterSection({
    id = "help", pageId = STAT_PAGE, title = "Advanced: Icon Legend, Weights & Diagnostics", order = 3,
    advanced = true,
    keywords = { "help", "legend", "icons", "weights", "probe", "foreversim", "healer" },
  })
  Reg.RegisterOptions({
    { id = "stats.iconLegend", pageId = STAT_PAGE, sectionId = "help", order = 1, type = "note",
      getLabel = function()
        local words = {}
        for _, kind in ipairs({ "armor", "ap", "crit", "hit", "haste", "expertise", "dodge", "parry", "block", "blockvalue", "defense",
          "health", "mana", "spellcrit", "regen", "hpregen", "healing", "spellpower" }) do
          words[#words + 1] = icon(ICONS[kind], 12) .. " " .. BIT.L(WORTH_WORDS[kind])
        end
        return table.concat(words, "    ")
      end },
    { id = "stats.helpSummary", pageId = STAT_PAGE, sectionId = "help", order = 2, type = "note",
      label = "Each spec of your class rates the item against what you wear using ForeverSim stat weights (healer specs use an approximate shared model marked \"(approx.)\"). Hit (17% spell / 8% melee & ranged) and expertise (6.5%) stop counting past cap. Green up arrows mean an outright upgrade for at least one rated spec with none worse; red down arrows mean strictly worse for every spec." },
    { id = "stats.probe", pageId = STAT_PAGE, sectionId = "help", order = 3, type = "button",
      label = "Character stat probe",
      getLabel = function()
        local g = type(BIT.GlobalDB) == "function" and BIT.GlobalDB() or BIT.DB()
        local n = type(g.probes) == "table" and #g.probes or 0
        return BIT.L("Record the probe") .. " (" .. string.format(BIT.L("%d recorded so far"), n) .. ")"
      end,
      buttonText = "Record the probe",
      tooltip = "Records what StatsInfo can currently read about your character (/upt probe).",
      keywords = { "probe", "diagnostics", "record" },
      onClick = function() if M.Probe then M.Probe() end end },
  })

  -- Page 4.2: Upgrade Badges (Bags, Loot, Quests)
  Reg.RegisterPage({
    id = UPG_PAGE,
    groupId = "tooltips",
    title = "Upgrade Badges (Bags, Loot, Quests)",
    sidebarTitle = "Upgrade Badges",
    subtitle = "Green upgrade arrows, red downgrade arrows and beneficiary spec icons on bags, loot, rolls, merchants and quests.",
    order = 2,
    moduleName = "StatsInfo",
    clientFilter = "forever",
    tabWords = { "upgrades", "arrows", "bagmarkers" },
    previewBuilder = buildDockedPreview,
    resetLabel = "Reset section",
    onReset = function()
      for _, k in ipairs(UPG_RESET_KEYS) do apply(k, DEFAULTS[k], true) end
      if type(M.RefreshBags) == "function" then M.RefreshBags(true) end
      if type(M.RefreshWorldMarkers) == "function" then M.RefreshWorldMarkers() end
      if type(M.ScheduleQuestRefresh) == "function" then M.ScheduleQuestRefresh()
      elseif type(M.UpdateQuestRewards) == "function" then M.UpdateQuestRewards() end
      renderAllPreviews()
    end,
  })

  Reg.RegisterSection({
    id = "where", pageId = UPG_PAGE, title = "Where Upgrade Badges Show", order = 1,
    keywords = { "bag", "arrows", "upgrade", "spec icon", "quest", "loot", "roll", "merchant", "blizzard" },
  })
  Reg.RegisterOptions({
    { id = "stats.bagMarkers", pageId = UPG_PAGE, sectionId = "where", type = "checkbox",
      label = "Arrows on bag items",
      tooltip = "Green up for an upgrade, red down only when every path is worse.",
      keywords = { "bags", "arrows", "upgrade", "baganator", "padbag" }, get = getK("bagMarkers"), set = setK("bagMarkers") },
    { id = "stats.bagSpecIcons", pageId = UPG_PAGE, sectionId = "where", type = "checkbox", indent = 1,
      label = "The beneficiary spec icon on an up arrow", disabled = arrowsOff,
      tooltip = "+N for the rest of the specs it is an upgrade for, ~ for the approximate healer score. Needs the arrows on.",
      keywords = { "spec icon", "beneficiary", "arrow" }, get = getK("bagSpecIcons"), set = setK("bagSpecIcons") },
    { id = "stats.questMarkers", pageId = UPG_PAGE, sectionId = "where", type = "checkbox",
      label = "Quest reward arrows",
      tooltip = "A green up arrow on every usable upgrade. The reward with the highest positive '% better' rating shown in its tooltip gets a second arrow. If nothing is an upgrade, a coin marks the choice with the highest vendor price.",
      keywords = { "quest", "rewards", "vendor", "coin", "arrow" }, get = getK("questMarkers"), set = setK("questMarkers") },
    { id = "stats.worldMarkers", pageId = UPG_PAGE, sectionId = "where", type = "checkbox",
      label = "Arrows on loot, rolls and merchants",
      tooltip = "The same bag verdict on loot slots, need/greed rolls and merchant buttons.",
      keywords = { "loot", "roll", "need", "greed", "merchant", "vendor" }, get = getK("worldMarkers"), set = setK("worldMarkers") },
    { id = "stats.bagNativeUp", pageId = UPG_PAGE, sectionId = "where", type = "checkbox",
      label = "Use the game's own upgrade arrow in Blizzard's bags",
      disabled = function() return not (M.settings or DEFAULTS).bagMarkers end,
      tooltip = "Blizzard's bag buttons have an upgrade arrow of their own, in a place the game chose. Checked: an upgrade lights that one. Unchecked: this addon's arrow is drawn instead, in the corner chosen below. Other bag addons always get this addon's arrow.",
      keywords = { "native", "blizzard bags", "upgrade arrow" }, get = getK("bagNativeUp"), set = setK("bagNativeUp") },
  })

  Reg.RegisterSection({
    id = "geometry", pageId = UPG_PAGE, title = "Corner, Nudge & Arrow Size", order = 2,
    keywords = { "corner", "nudge", "offset", "size", "scale", "arrow" },
  })
  Reg.RegisterOptions({
    { id = "stats.bagArrowCorner", pageId = UPG_PAGE, sectionId = "geometry", type = "dropdown",
      label = "Corner", disabled = arrowsOff,
      options = {
        { id = "topright",    label = "Top right" },
        { id = "topleft",     label = "Top left" },
        { id = "bottomright", label = "Bottom right" },
        { id = "bottomleft",  label = "Bottom left" },
      },
      tooltip = "The corner of the item the arrow and the spec icon sit in, for when another addon's mark (a junk coin, an item level) already uses one. Baganator places its corner marks itself: pick the same corner in its Icon Corners settings. Quest reward arrows keep their own place.",
      keywords = { "corner", "top right", "baganator", "junk" }, get = getK("bagArrowCorner"), set = setK("bagArrowCorner") },
    { id = "stats.bagArrowX", pageId = UPG_PAGE, sectionId = "geometry", type = "slider",
      label = "Horizontal nudge", disabled = arrowsOff, min = -20, max = 20, step = 1, suffix = " px",
      tooltip = "Pixels right (+) or left (-) of the corner.", keywords = { "nudge", "offset", "x" },
      get = getK("bagArrowX"), set = setK("bagArrowX") },
    { id = "stats.bagArrowY", pageId = UPG_PAGE, sectionId = "geometry", type = "slider",
      label = "Vertical nudge", disabled = arrowsOff, min = -20, max = 20, step = 1, suffix = " px",
      tooltip = "Pixels up (+) or down (-) from the corner.", keywords = { "nudge", "offset", "y" },
      get = getK("bagArrowY"), set = setK("bagArrowY") },
    { id = "stats.bagArrowScale", pageId = UPG_PAGE, sectionId = "geometry", type = "slider",
      label = "Arrow size", disabled = arrowsOff, min = 50, max = 150, step = 5, suffix = "%",
      tooltip = "The size of the arrow, the spec icon and the +N cue.", keywords = { "size", "scale", "arrow" },
      get = getK("bagArrowScale"), set = setK("bagArrowScale") },
  })
end
