-- UsefulPlatesAndTooltips module SpellDamageInfo: declarative settings (/upt sdi, /sdi) and live preview.
-- Copyright (c) 2026 Ironship. MIT licence, see LICENSE.
-- Portions Copyright (c) 2026 Joe Greive, used under the MIT licence; his notice is in LICENSE.
--
-- Splits UX cleanly across Action Bars ("Button Numbers & Efficiency") and Tooltips ("Spell Tooltip Details")
-- while reading and writing the exact same BIT.PortedDB("SpellDamageInfo") store.

local _, BIT = ...
local ns = BIT.Module and BIT.Module("SpellDamageInfo") or BIT
local Reg = BIT.SettingsRegistry
local L, Estimate = ns.L, ns.Estimate

local WHITE = BIT.WHITE or "Interface\\Buttons\\WHITE8X8"
local PREVIEW_WIDTH = 290
local MOCK_SIZE = 36
local MOCK_SCALE = 1.5
local SIZE_STEP = 5

local SAMPLE_POWER = { [2] = 50, [3] = 50, [4] = 50, [5] = 50, [6] = 50, [7] = 50 }
local SAMPLE_WEAPON = { melee = 120, meleeSpeed = 2.6 }
local PER_ROW = 4
local CAPTION_WIDTH = (PREVIEW_WIDTH + MOCK_SIZE * MOCK_SCALE) / (PER_ROW + 1) - 4

local SAMPLES = {
  { name = "OPT_SAMPLE_1", icon = "Interface\\Icons\\Spell_Fire_Immolation", hotkey = "1", castTime = 2,
    spellID = 25309, cost = 100, isSpell = true,
    parsed = { school = "fire", direct = { min = 279, max = 279 }, dot = { total = 510, duration = 15 } } },
  { name = "OPT_SAMPLE_2", icon = "Interface\\Icons\\Ability_Hunter_Pet_Bat", hotkey = "2", castTime = 0,
    cost = 20, costType = 1, isSpell = true,
    parsed = { direct = { min = 26, max = 46 } },
    reduction = { amount = 100, percent = false, stat = "attackpower" } },
  { name = "OPT_SAMPLE_3", icon = "Interface\\Icons\\Spell_Shadow_CurseOfMannoroth", hotkey = "3",
    cost = 40, isSpell = true,
    reduction = { amount = 3, percent = false, stat = "damage" } },
  { name = "OPT_SAMPLE_4", icon = "Interface\\Icons\\Ability_Rogue_Ambush", hotkey = "4",
    cost = 15, costType = 1, isSpell = true,
    weapon = { kind = "next", bonus = 157 } },
  { name = "OPT_SAMPLE_5", icon = "Interface\\Icons\\Spell_Nature_RockBiter", hotkey = "5",
    cost = 20, isSpell = true,
    weapon = { kind = "ap", amount = 554 } },
  { name = "OPT_SAMPLE_6", icon = "Interface\\Icons\\Spell_Shadow_BurningSpirit", hotkey = "Mou...",
    isSpell = true,
    view = { healthCost = 58, manaGain = 58 } },
  { name = "OPT_SAMPLE_7", icon = "Interface\\Icons\\Spell_Shadow_LifeDrain02", hotkey = "7",
    cost = 100, isSpell = true,
    view = { transfer = true, direct = { min = 55, max = 55 }, heal = { min = 55, max = 55 } } },
  { name = "OPT_SAMPLE_8", icon = "Interface\\Icons\\Spell_Shadow_LifeDrain", hotkey = "8",
    isSpell = true,
    view = { healthCost = 58, petHeal = true } },
  { name = "OPT_SAMPLE_9", icon = "Interface\\Icons\\INV_Misc_Food_72", hotkey = "9",
    view = { hot = { total = 552, duration = 24 } } },
  { name = "OPT_SAMPLE_10", icon = "Interface\\Icons\\INV_Misc_Bandage_20", hotkey = "0",
    view = { heal = { min = 600, max = 600 } } },
  { name = "OPT_SAMPLE_11", icon = "Interface\\Icons\\INV_Drink_07", hotkey = "-",
    view = { manaOverTime = { total = 835, duration = 24 } } },
  { name = "OPT_SAMPLE_12", icon = "Interface\\Icons\\Spell_Shadow_ShadowBolt", hotkey = "=",
    cost = 100, isSpell = true,
    view = { history = { casts = 40 }, direct = { min = 412, max = 412, added = 0 }, castTime = 0 } },
}

local previewHost

local function db() return ns.GetSettings() end

local function say(msg)
  if BIT and BIT.SayModule then
    BIT.SayModule("SpellDamageInfo", msg, "66ccff")
  elseif DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffSpellDamageInfo|r: " .. tostring(msg))
  end
end

local function sampleText(sample)
  local view
  local bakedIn = ns.DescriptionHasStats and ns.DescriptionHasStats() or (ns.IsRetail and ns.IsRetail())
  if sample.view then
    view = sample.view
  elseif sample.weapon then
    local w = db().weapon and ns.WeaponView(sample.weapon, SAMPLE_WEAPON) or nil
    view = w and { weapon = w } or nil
  elseif sample.parsed then
    local bonus = db().estimate and not bakedIn and Estimate.DamageBonus(sample.parsed.school, SAMPLE_POWER) or nil
    local coef = sample.spellID and ns.SpellCoefficientsFor and ns.SpellCoefficientsFor(sample.spellID) or nil
    view = Estimate.Apply(sample.parsed, sample.castTime, bonus, nil, coef)
    if view then view.castTime = sample.castTime or 0 end
  end
  return ns.ButtonText(view, sample.reduction, sample.cost, sample.isSpell)
end

local function fitCaption(caption)
  if not caption or type(caption.GetFont) ~= "function" then return end
  local font, size, flags = caption:GetFont()
  if not caption.baseFontSize then caption.baseFontSize = size end
  if not (font and caption.baseFontSize) then return end
  caption:SetFont(font, caption.baseFontSize, flags)
  if caption.SetWordWrap then caption:SetWordWrap(false) end
  caption:SetWidth(0)
  local w = caption.GetUnboundedStringWidth and caption:GetUnboundedStringWidth()
    or (caption.GetStringWidth and caption:GetStringWidth() or 0)
  caption:SetWidth(CAPTION_WIDTH)
  if caption.SetWordWrap then caption:SetWordWrap(true) end
  if type(w) == "number" and w > CAPTION_WIDTH then
    caption:SetFont(font, math.max(6, caption.baseFontSize * CAPTION_WIDTH / w), flags)
  end
end

local function updatePreview()
  if not previewHost then return end
  if previewHost.title then previewHost.title:SetText(L.OPT_PREVIEW or BIT.L("Live preview")) end
  if previewHost.hint then previewHost.hint:SetText(L.OPT_PREVIEW_HINT or "") end
  if previewHost.offNote then previewHost.offNote:SetText(L.OPT_PREVIEW_OFF or "") end
  for _, mock in ipairs(previewHost.mocks or {}) do
    mock.caption:SetText(L[mock.sample.name] or mock.sample.name)
    fitCaption(mock.caption)
    local mainText, mainColor, sideText, sideColor, layout = sampleText(mock.sample)
    if db().button == "off" then mainText = nil end
    ns.DrawNumber(mock, mock.main, mock.side, mainText, mainColor, sideText, false, sideColor, layout)
  end
  if previewHost.offNote then previewHost.offNote:SetShown(db().button == "off") end
end

local function set(key, value)
  if key == "interfaceLang" then
    ns.SetSetting(key, value)
    ns.SetInterfaceAndRefreshL(value)
    say(L.OPT_LANG_CHANGED)
    if BIT.SetLanguageFromSDI then BIT.SetLanguageFromSDI(value) end
  else
    ns.SetSetting(key, value)
  end
  updatePreview()
end

local function mockButton(pane, sample, x, y)
  local mock = CreateFrame("Frame", nil, pane, BackdropTemplateMixin and "BackdropTemplate" or nil)
  mock:SetSize(MOCK_SIZE, MOCK_SIZE)
  mock:SetScale(MOCK_SCALE)
  mock:SetPoint("TOPLEFT", pane, "TOPLEFT", x / MOCK_SCALE, -y / MOCK_SCALE)
  if type(mock.SetBackdrop) == "function" then
    mock:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
    mock:SetBackdropBorderColor(0, 0, 0, 1)
  end
  local icon = mock:CreateTexture(nil, "BACKGROUND")
  icon:SetPoint("TOPLEFT", 1, -1)
  icon:SetPoint("BOTTOMRIGHT", -1, 1)
  icon:SetTexture(sample.icon)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local hotkey = mock:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
  hotkey:SetPoint("TOPRIGHT", mock, "TOPRIGHT", -2, -2)
  hotkey:SetText(sample.hotkey)
  mock.main = ns.NewLabel(mock)
  mock.side = ns.NewLabel(mock)
  mock.sample = sample

  local caption = pane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  caption:SetPoint("TOP", mock, "BOTTOM", 0, -6)
  caption:SetWidth(CAPTION_WIDTH)
  caption:SetJustifyH("CENTER")
  caption:SetText(L[sample.name] or sample.name)
  fitCaption(caption)
  mock.caption = caption
  return mock
end

local function buildPreview(pane)
  local title = BIT.UI.PreviewHeader(pane, "Live preview", 12)
  local mocks = {}
  local span = MOCK_SIZE * MOCK_SCALE
  local gap = (PREVIEW_WIDTH - PER_ROW * span) / (PER_ROW + 1)
  for i, sample in ipairs(SAMPLES) do
    local row, col = math.floor((i - 1) / PER_ROW), (i - 1) % PER_ROW
    local inRow = math.min(PER_ROW, #SAMPLES - row * PER_ROW)
    local shift = (PER_ROW - inRow) * (span + gap) / 2
    mocks[i] = mockButton(pane, sample, gap + shift + col * (span + gap), 14 + row * (span + 56))
  end

  local hint, hintRule = BIT.UI.PreviewHint(pane, "", 12)
  local offNote = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  offNote:SetPoint("BOTTOMLEFT", hintRule, "TOPLEFT", 0, 12)
  offNote:SetPoint("BOTTOMRIGHT", hintRule, "TOPRIGHT", 0, 12)
  offNote:SetJustifyH("CENTER")
  offNote:SetWordWrap(true)
  offNote:Hide()

  previewHost = { pane = pane, title = title, hint = hint, offNote = offNote, mocks = mocks }
  updatePreview()
  return {
    refresh = updatePreview,
    onShow = updatePreview,
  }
end

---------------------------------------------------------------------------------------------
-- Public helpers, OFF-scene preview & Hub registration
---------------------------------------------------------------------------------------------

function ns.OpenOptions()
  if BIT.OpenSettings then BIT.OpenSettings("SpellDamageInfo") end
end

function ns.OptionsChanged()
  updatePreview()
  if BIT.RefreshSettingsChrome then BIT.RefreshSettingsChrome() end
end

function ns.RegisterOptions()
  if type(BIT.UI.RegisterSettingsLauncher) == "function" then
    return BIT.UI.RegisterSettingsLauncher("SpellDamageInfo", L.OPT_PANEL_TEXT, ns.OpenOptions) and "settings" or nil
  end
  return nil
end

local function buildSDIPreview(parent)
  if not L.OVER then
    local saved = (type(BIT.PortedDB) == "function" and BIT.PortedDB("SpellDamageInfo"))
      or (type(UsefulPlatesAndTooltips_SpellDamageInfoDB) == "table" and UsefulPlatesAndTooltips_SpellDamageInfoDB)
      or nil
    ns.InitInterfaceL(saved and saved.interfaceLang or "auto")
  end
  local scene = CreateFrame("Frame", nil, parent)
  scene:SetSize(560, 120)
  scene.title = scene:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  scene.title:SetPoint("TOPLEFT", 12, -4)
  scene.title:SetText(L.OPT_OFF_SAMPLE or "SpellDamageInfo sample")
  scene.main = scene:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  scene.main:SetPoint("TOPLEFT", 12, -30)
  scene.main:SetText("279")
  scene.main:SetHeight(14)
  scene.side = scene:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  scene.side:SetPoint("TOPLEFT", 12, -52)
  scene.side:SetText(string.format(L.OVER, "510", "15"))
  scene.side:SetHeight(14)
  return scene
end

local function renderSDIPreview(scene, style)
  scene.title:SetText(L.OPT_OFF_SAMPLE or "SpellDamageInfo sample")
  scene.side:SetText(string.format(L.OVER, "510", "15"))
  BIT.Style.ApplyText(scene.title, style, "text")
  BIT.Style.ApplyText(scene.main, style, "text")
  BIT.Style.ApplyText(scene.side, style, "text")
  local fontSize = style.fontSize or 12
  local mainDepth = 4 + fontSize + 8
  local sideDepth = mainDepth + fontSize + 4
  scene.main:ClearAllPoints()
  scene.main:SetPoint("TOPLEFT", 12, -mainDepth)
  scene.side:ClearAllPoints()
  scene.side:SetPoint("TOPLEFT", 12, -sideDepth)
  scene:SetSize(560, sideDepth + fontSize + 16)
end

if BIT.RegisterTab then
  BIT.RegisterTab("SpellDamageInfo", {
    title = "SpellDamageInfo",
    summary = "The damage and healing from each spell's description on your action buttons and in its tooltip.",
    buildPreview = buildSDIPreview,
    previewRender = renderSDIPreview,
    capabilities = { roles = { "text" }, shapes = false, geometry = false, border = false, font = true, scale = false, opacity = true },
  })
  BIT.tabWords.sdi = "SpellDamageInfo"
end

if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
  BIT.Presets.Subscribe(function() updatePreview() end)
end

---------------------------------------------------------------------------------------------
-- Declarative Pages: Action Bars (actionbars.numbers) + Spell Tooltips (tooltips.spells)
---------------------------------------------------------------------------------------------

if Reg then
  local BAR_PAGE = "actionbars.numbers"
  local TIP_PAGE = "tooltips.spells"

  local function getK(k) return function() return db()[k] end end
  local function setK(k) return function(v) set(k, v) end end
  local function numbersOff() return db().button == "off" end
  local function bakedIn()
    if ns.DescriptionHasStats then return ns.DescriptionHasStats() and true or false end
    return ns.IsRetail and ns.IsRetail() or false
  end
  local function sdiLabel(key, fallback)
    return function() return L[key] or BIT.L(fallback) end
  end
  local function sdiTip(labelKey, tipKey, retailNote)
    return function()
      local body = L[tipKey] or ""
      if retailNote then
        if ns.IsRetail and ns.IsRetail() and L.OPT_RETAIL then
          body = body .. " " .. L.OPT_RETAIL
        elseif ns.DescriptionHasStats and ns.DescriptionHasStats() and L.OPT_FOREVER then
          body = body .. " " .. L.OPT_FOREVER
        end
      end
      return L[labelKey] or "", body
    end
  end
  local function choiceLabel(entry)
    return (entry.localeKey and L[entry.localeKey]) or entry.label
  end

  -- Page 3.1: Action Bars -> Button Numbers & Efficiency
  Reg.RegisterPage({
    id = BAR_PAGE,
    groupId = "actionbars",
    title = "Button Numbers & Efficiency",
    subtitle = "Damage, healing and per-cost efficiency numbers directly on your action buttons.",
    order = 1,
    moduleName = "SpellDamageInfo",
    legacyTabName = "SpellDamageInfo",
    tabWords = { "sdi", "spelldamageinfo", "spells" },
    previewBuilder = buildPreview,
    resetLabel = "Reset section",
    onReset = function()
      local s, defs = db(), ns.DEFAULTS or {}
      local barKeys = {
        "button", "size", "position", "sidePosition", "skipUtilityBars",
        "showDamage", "showDot", "showHeal", "showHot", "showMana", "showAbsorb",
        "weapon", "reduction", "useHistory", "estimate", "talents",
      }
      for _, k in ipairs(barKeys) do
        if defs[k] ~= nil then s[k] = defs[k] end
      end
      if ns.RecollectButtons then ns.RecollectButtons() end
      if ns.Refresh then ns.Refresh() end
      updatePreview()
      say(L.OPT_RESET_DONE)
    end,
  })

  Reg.RegisterSection({
    id = "buttons", pageId = BAR_PAGE, title = "Numbers on Action Buttons", order = 1,
    keywords = { "action bar", "button", "number", "scale", "position", "dps", "per cost", "dpm", "stance", "pet" },
  })
  Reg.RegisterOptions({
    { id = "sdi.button", pageId = BAR_PAGE, sectionId = "buttons", type = "dropdown",
      label = "Number on buttons", getLabel = sdiLabel("OPT_BUTTON", "Number on buttons"),
      getTooltip = sdiTip("OPT_BUTTON", "OPT_BUTTON_TIP"),
      labelOf = choiceLabel,
      options = {
        { id = "total",   label = "Total",                      localeKey = "OPT_BUTTON_TOTAL" },
        { id = "direct",  label = "Direct only",                localeKey = "OPT_BUTTON_DIRECT" },
        { id = "dps",     label = "Per second",                 localeKey = "OPT_BUTTON_DPS" },
        { id = "percost", label = "Per cost (higher is better)", localeKey = "OPT_BUTTON_COST" },
        { id = "off",     label = "Off",                        localeKey = "OPT_BUTTON_OFF" },
      },
      keywords = { "button", "number", "total", "direct", "dps", "per cost", "efficiency", "mana" },
      get = getK("button"), set = setK("button") },
    { id = "sdi.size", pageId = BAR_PAGE, sectionId = "buttons", type = "slider", indent = 1,
      label = "Number scale", getLabel = sdiLabel("OPT_SIZE", "Number scale"),
      getTooltip = sdiTip("OPT_SIZE", "OPT_SIZE_TIP"),
      min = ns.SIZE_MIN or 50, max = ns.SIZE_MAX or 200, step = SIZE_STEP, suffix = "%",
      disabled = numbersOff, keywords = { "scale", "size", "font", "button" },
      get = getK("size"), set = setK("size") },
    { id = "sdi.position", pageId = BAR_PAGE, sectionId = "buttons", type = "dropdown", indent = 1,
      label = "Number position", getLabel = sdiLabel("OPT_POSITION", "Number position"),
      getTooltip = sdiTip("OPT_POSITION", "OPT_POSITION_TIP"),
      labelOf = choiceLabel,
      options = {
        { id = "bottom", label = "Bottom", localeKey = "OPT_POS_BOTTOM" },
        { id = "center", label = "Center", localeKey = "OPT_POS_CENTER" },
        { id = "top",    label = "Top",    localeKey = "OPT_POS_TOP" },
      },
      disabled = numbersOff, keywords = { "position", "top", "center", "bottom" },
      get = getK("position"), set = setK("position") },
    { id = "sdi.sidePosition", pageId = BAR_PAGE, sectionId = "buttons", type = "dropdown", indent = 1,
      label = "Second line", getLabel = sdiLabel("OPT_SIDE", "Second line"),
      getTooltip = sdiTip("OPT_SIDE", "OPT_SIDE_TIP"),
      labelOf = choiceLabel,
      options = {
        { id = "opposite", label = "Opposite the number", localeKey = "OPT_SIDE_OPPOSITE" },
        { id = "bottom",   label = "Bottom",              localeKey = "OPT_SIDE_BOTTOM" },
        { id = "top",      label = "Top",                 localeKey = "OPT_SIDE_TOP" },
      },
      disabled = numbersOff, keywords = { "second line", "side", "dot", "hot" },
      get = getK("sidePosition"), set = setK("sidePosition") },
    { id = "sdi.skipUtilityBars", pageId = BAR_PAGE, sectionId = "buttons", type = "checkbox", indent = 1,
      label = "Skip stance bar and pet bar", getLabel = sdiLabel("OPT_SKIP_BARS", "Skip stance bar and pet bar"),
      getTooltip = sdiTip("OPT_SKIP_BARS", "OPT_SKIP_BARS_TIP"),
      disabled = numbersOff, keywords = { "stance", "pet bar", "shapeshift", "utility" },
      get = getK("skipUtilityBars"), set = setK("skipUtilityBars") },
  })

  Reg.RegisterSection({
    id = "kinds", pageId = BAR_PAGE, title = "What to Show on Buttons", order = 2, layout = "grid2",
    keywords = { "damage", "dot", "heal", "hot", "mana", "shield", "absorb", "filter" },
  })
  Reg.RegisterOptions({
    { id = "sdi.showDamage", pageId = BAR_PAGE, sectionId = "kinds", type = "checkbox",
      label = "Show damage", getLabel = sdiLabel("OPT_SHOW_DAMAGE", "Show damage"),
      getTooltip = sdiTip("OPT_SHOW_DAMAGE", "OPT_SHOW_DAMAGE_TIP"),
      disabled = numbersOff, keywords = { "damage", "direct" }, get = getK("showDamage"), set = setK("showDamage") },
    { id = "sdi.showDot", pageId = BAR_PAGE, sectionId = "kinds", type = "checkbox",
      label = "Show damage over time", getLabel = sdiLabel("OPT_SHOW_DOT", "Show damage over time"),
      getTooltip = sdiTip("OPT_SHOW_DOT", "OPT_SHOW_DOT_TIP"),
      disabled = numbersOff, keywords = { "dot", "over time" }, get = getK("showDot"), set = setK("showDot") },
    { id = "sdi.showHeal", pageId = BAR_PAGE, sectionId = "kinds", type = "checkbox",
      label = "Show healing", getLabel = sdiLabel("OPT_SHOW_HEAL", "Show healing"),
      getTooltip = sdiTip("OPT_SHOW_HEAL", "OPT_SHOW_HEAL_TIP"),
      disabled = numbersOff, keywords = { "heal", "healing" }, get = getK("showHeal"), set = setK("showHeal") },
    { id = "sdi.showHot", pageId = BAR_PAGE, sectionId = "kinds", type = "checkbox",
      label = "Show healing over time", getLabel = sdiLabel("OPT_SHOW_HOT", "Show healing over time"),
      getTooltip = sdiTip("OPT_SHOW_HOT", "OPT_SHOW_HOT_TIP"),
      disabled = numbersOff, keywords = { "hot", "healing over time" }, get = getK("showHot"), set = setK("showHot") },
    { id = "sdi.showMana", pageId = BAR_PAGE, sectionId = "kinds", type = "checkbox",
      label = "Show mana", getLabel = sdiLabel("OPT_SHOW_MANA", "Show mana"),
      getTooltip = sdiTip("OPT_SHOW_MANA", "OPT_SHOW_MANA_TIP"),
      disabled = numbersOff, keywords = { "mana", "drink", "life tap" }, get = getK("showMana"), set = setK("showMana") },
    { id = "sdi.showAbsorb", pageId = BAR_PAGE, sectionId = "kinds", type = "checkbox",
      label = "Show shields", getLabel = sdiLabel("OPT_SHOW_ABSORB", "Show shields"),
      getTooltip = sdiTip("OPT_SHOW_ABSORB", "OPT_SHOW_ABSORB_TIP"),
      disabled = numbersOff, keywords = { "absorb", "shield" }, get = getK("showAbsorb"), set = setK("showAbsorb") },
  })

  Reg.RegisterSection({
    id = "estimate", pageId = BAR_PAGE, title = "Calculations & Cast History", order = 3,
    keywords = { "estimate", "spell power", "talents", "weapon", "attack power", "reduction", "history", "average" },
  })
  Reg.RegisterOptions({
    { id = "sdi.weapon", pageId = BAR_PAGE, sectionId = "estimate", type = "checkbox",
      label = "Weapon abilities and attack power", getLabel = sdiLabel("OPT_WEAPON", "Weapon abilities and attack power"),
      getTooltip = sdiTip("OPT_WEAPON", "OPT_WEAPON_TIP"),
      keywords = { "weapon", "attack power", "melee", "ranged" }, get = getK("weapon"), set = setK("weapon") },
    { id = "sdi.reduction", pageId = BAR_PAGE, sectionId = "estimate", type = "checkbox",
      label = "Enemy damage reductions in red", getLabel = sdiLabel("OPT_REDUCTION", "Enemy damage reductions in red"),
      getTooltip = sdiTip("OPT_REDUCTION", "OPT_REDUCTION_TIP"),
      keywords = { "reduction", "debuff", "curse of weakness", "screech", "red" }, get = getK("reduction"), set = setK("reduction") },
    { id = "sdi.useHistory", pageId = BAR_PAGE, sectionId = "estimate", type = "checkbox",
      label = "Average of recent casts", getLabel = sdiLabel("OPT_HISTORY", "Average of recent casts"),
      getTooltip = sdiTip("OPT_HISTORY", "OPT_HISTORY_TIP"),
      keywords = { "history", "average", "recent casts", "learned" }, get = getK("useHistory"), set = setK("useHistory") },
    { id = "sdi.historyClear", pageId = BAR_PAGE, sectionId = "estimate", type = "button", indent = 1,
      label = "Recorded casts", getLabel = sdiLabel("OPT_HISTORY_ROW", "Recorded casts"),
      buttonText = function() return L.OPT_HISTORY_CLEAR or BIT.L("Forget all") end,
      literalButton = true,
      getTooltip = sdiTip("OPT_HISTORY_ROW", "OPT_HISTORY_CLEAR_TIP"),
      keywords = { "clear history", "forget", "recorded casts" },
      onClick = function()
        if ns.History then ns.History.Clear() end
        ns.Refresh()
        say(L.HISTORY_CLEARED)
      end },
    { id = "sdi.estimate", pageId = BAR_PAGE, sectionId = "estimate", type = "checkbox",
      label = "Spell power estimate", getLabel = sdiLabel("OPT_ESTIMATE", "Spell power estimate"),
      getTooltip = sdiTip("OPT_ESTIMATE", "OPT_ESTIMATE_TIP", true),
      disabled = bakedIn, keywords = { "spell power", "estimate", "classic era" },
      get = getK("estimate"), set = setK("estimate") },
    { id = "sdi.talents", pageId = BAR_PAGE, sectionId = "estimate", type = "checkbox",
      label = "Include talents", getLabel = sdiLabel("OPT_TALENTS", "Include talents"),
      getTooltip = sdiTip("OPT_TALENTS", "OPT_TALENTS_TIP", true),
      disabled = bakedIn, keywords = { "talents", "estimate", "classic era" },
      get = getK("talents"), set = setK("talents") },
  })

  Reg.RegisterSection({
    id = "advanced", pageId = BAR_PAGE, title = "Advanced: Interface Language", order = 5,
    advanced = true,
    keywords = { "language", "locale", "english", "deutsch", "russian" },
  })
  Reg.RegisterOption({
    id = "sdi.interfaceLang", pageId = BAR_PAGE, sectionId = "advanced", type = "dropdown",
    label = "Language", getLabel = sdiLabel("OPT_LANGUAGE", "Language"),
    getTooltip = sdiTip("OPT_LANGUAGE", "OPT_LANGUAGE_TIP"),
    labelOf = choiceLabel,
    options = {
      { id = "auto", label = "Auto (game)", localeKey = "LANG_AUTO" },
      { id = "en",   label = "English",     localeKey = "LANG_EN" },
      { id = "de",   label = "Deutsch",     localeKey = "LANG_DE" },
      { id = "ru",   label = "Русский",     localeKey = "LANG_RU" },
    },
    keywords = { "language", "locale", "sdi lang", "deutsch", "russian" },
    get = getK("interfaceLang"),
    set = function(v)
      setK("interfaceLang")(v)
      if BIT.NotifyLanguageChanged then BIT.NotifyLanguageChanged() end
    end,
  })

  -- Page 4.3: Tooltips -> Spell Tooltip Details (shares SpellDamageInfo DB!)
  Reg.RegisterPage({
    id = TIP_PAGE,
    groupId = "tooltips",
    title = "Spell Tooltip Details",
    subtitle = "Damage/healing breakdown and per-cost efficiency line added to spell tooltips.",
    order = 3,
    moduleName = "SpellDamageInfo",
    tabWords = { "spelltooltip", "spelltooltips" },
    resetLabel = "Reset section",
    onReset = function()
      set("tooltip", true)
      set("showEfficiency", true)
    end,
  })

  Reg.RegisterSection({
    id = "spell_tooltip", pageId = TIP_PAGE, title = "Spell Tooltip Lines", order = 1,
    note = "Backed by SpellDamageInfo. Weapon, reduction and cast-history toggles on Action Bars > Button Numbers & Efficiency apply to spell tooltips as well.",
    keywords = { "spell tooltip", "tooltip", "efficiency", "per cost", "mana", "dpm", "breakdown" },
  })
  Reg.RegisterOptions({
    { id = "sdi.tooltip", pageId = TIP_PAGE, sectionId = "spell_tooltip", type = "checkbox",
      label = "Lines in the spell tooltip", getLabel = sdiLabel("OPT_TOOLTIP", "Lines in the spell tooltip"),
      getTooltip = sdiTip("OPT_TOOLTIP", "OPT_TOOLTIP_TIP"),
      keywords = { "spell tooltip", "tooltip", "lines", "damage", "healing" },
      get = getK("tooltip"), set = setK("tooltip") },
    { id = "sdi.showEfficiency", pageId = TIP_PAGE, sectionId = "spell_tooltip", type = "checkbox", indent = 1,
      label = "Efficiency line (per cost)", getLabel = sdiLabel("OPT_EFFICIENCY", "Efficiency line (per cost)"),
      getTooltip = sdiTip("OPT_EFFICIENCY", "OPT_EFFICIENCY_TIP"),
      disabled = function() return not db().tooltip end,
      keywords = { "efficiency", "per cost", "dpm", "mana", "energy", "rage", "tooltip" },
      get = getK("showEfficiency"), set = setK("showEfficiency") },
    { id = "sdi.openActionBars", pageId = TIP_PAGE, sectionId = "spell_tooltip", type = "button",
      label = "Action bar numbers & calculations", buttonText = "Open Button Numbers",
      tooltip = "Jump to Action Bars > Button Numbers & Efficiency to configure button overlays, weapon math and cast history.",
      keywords = { "action bar", "button numbers", "history", "weapon" },
      onClick = function() if BIT.OpenSettings then BIT.OpenSettings(BAR_PAGE) end end },
  })
end
