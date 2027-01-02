-- UsefulPlatesAndTooltips module TriggerGlow: declarative settings (/upt glow) and live preview.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local ns = BIT.Module("TriggerGlow")
local Reg = BIT.SettingsRegistry

local PREVIEW_WIDTH = 290
local SIDE = 12
local isRetail = BIT.IsRetail or function() return false end
local isForever = BIT.IsForever or function() return false end

local sampleButtons = {}
local showAllLethalClasses = false

local function db() return ns._settings() end

local function value(key)
  local s = db()
  local v = s and s[key]
  if v == nil and ns._defaults then v = ns._defaults()[key] end
  return v
end

local function refreshSample()
  for _, s in ipairs(sampleButtons) do
    if ns.SampleGlow then ns.SampleGlow(s.frame, s.group, s.on, nil) end
  end
end
ns.RefreshSample = refreshSample

local function changed()
  if ns.Apply then ns.Apply() end
  refreshSample()
end

local function colorList()
  return BIT.Looks.ColorList({ { id = "native", label = "Blizzard gold (no tint)", rgb = { 1, 0.82, 0.3 } } })
end

local STYLES = {
  { id = "blizzard", label = "Blizzard proc glow" },
  { id = "border", label = "Pulsing border" },
}

local BASES = {
  { id = "min", label = "Low end of the damage range" },
  { id = "avg", label = "Middle of the damage range" },
}

local function classLabel(class)
  local name = type(LOCALIZED_CLASS_NAMES_MALE) == "table" and LOCALIZED_CLASS_NAMES_MALE[class]
  if type(name) ~= "string" then name = class:sub(1, 1) .. class:sub(2):lower() end
  local color = type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[class]
  local hex = color and color.colorStr
  if type(hex) == "string" and #hex == 8 then name = "|c" .. hex .. name .. "|r" end
  return name
end

local function setLethal(keys, on)
  if type(db().lethalOff) ~= "table" then db().lethalOff = {} end
  for _, key in ipairs(keys) do db().lethalOff[key] = (not on) or nil end
  changed()
end

local function anyLethalOff(keys)
  for _, key in ipairs(keys) do
    if not ns.LethalAllowed(key) then return true end
  end
  return false
end

---------------------------------------------------------------------------------------------
-- Live preview pane (mounted in Settings Dock)
---------------------------------------------------------------------------------------------

local SAMPLES = {
  { group = "hp",       icon = 5308,    fallback = "Interface\\Icons\\INV_Sword_48",               label = "Execute-type" },
  { group = "heal",     icon = 1277370, fallback = "Interface\\Icons\\Spell_Holy_PowerWordShield", label = "Heal" },
  { group = "reactive", icon = 7384,    fallback = "Interface\\Icons\\Ability_MeleeDamage",        label = "Reactive" },
  { group = "dispel",   icon = 527,     fallback = "Interface\\Icons\\Spell_Holy_DispelMagic",     label = "Dispel" },
  { group = "kill",     icon = 133,     fallback = "Interface\\Icons\\Spell_Fire_FlameBolt",       label = "Lethal" },
}

local function iconFor(sample)
  if type(C_Spell) == "table" and type(C_Spell.GetSpellTexture) == "function" then
    local ok, tex = pcall(C_Spell.GetSpellTexture, sample.icon)
    if ok and tex and not (type(issecretvalue) == "function" and issecretvalue(tex)) then return tex end
  end
  return sample.fallback
end

local function buildPreview(pane)
  BIT.UI.PreviewHeader(pane, "Live preview", SIDE)
  local cardW = PREVIEW_WIDTH - 2 * SIDE
  local scene = BIT.UI.Preview.Scene(pane, cardW, 236)
  scene:SetPoint("TOP", pane, "TOP", 0, -10)

  BIT.ClearArray(sampleButtons)
  local rows = isRetail() and { { 1, 3 }, { 4, 5 } } or { { 1, 2, 3 }, { 4, 5 } }
  for r, indices in ipairs(rows) do
    local slot = cardW / #indices
    local y = -28 - (r - 1) * 104
    for col, i in ipairs(indices) do
      local sample = SAMPLES[i]
      local f = CreateFrame("Frame", nil, scene, BackdropTemplateMixin and "BackdropTemplate" or nil)
      f:SetSize(44, 44)
      f:SetPoint("TOP", scene, "TOPLEFT", slot * (col - 0.5), y)
      if type(f.SetBackdrop) == "function" then
        f:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        f:SetBackdropBorderColor(0, 0, 0, 1)
      end
      local icon = f:CreateTexture(nil, "ARTWORK")
      icon:SetPoint("TOPLEFT", 1, -1)
      icon:SetPoint("BOTTOMRIGHT", -1, 1)
      icon:SetTexture(iconFor(sample))
      icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      local cap = scene:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      cap:SetPoint("TOP", f, "BOTTOM", 0, -24)
      cap:SetText(BIT.L(sample.label))
      sampleButtons[#sampleButtons + 1] = { frame = f, group = sample.group, on = true }
    end
  end

  local sim = CreateFrame("Frame", nil, pane)
  sim:SetPoint("TOPLEFT", scene, "BOTTOMLEFT", 0, -14)
  sim:SetPoint("RIGHT", pane, "RIGHT", -SIDE, 0)
  sim:SetHeight(24)
  local simHead = sim:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  simHead:SetPoint("LEFT", sim, "LEFT", 0, 0)
  simHead:SetText(BIT.L("SIMULATE"))
  local hc = BIT.UI.COLOR.heading
  simHead:SetTextColor(hc[1], hc[2], hc[3])
  local simBtn = BIT.UI.Button(sim, BIT.L("Glow 6 s"), 100, function() if ns.Test then ns.Test(6) end end)
  simBtn:SetHeight(20)
  simBtn:SetPoint("RIGHT", sim, "RIGHT", 0, 0)
  simBtn:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(BIT.L("Simulate on my bars"), 1, 0.82, 0)
    GameTooltip:AddLine(BIT.L("Every button that holds one of the spells glows for six seconds, whatever your target is, so the look can be judged without waiting for a low-health enemy."), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  simBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
  local simRule = sim:CreateTexture(nil, "ARTWORK")
  local dc = BIT.UI.COLOR.divider
  simRule:SetColorTexture(dc[1], dc[2], dc[3], dc[4])
  simRule:SetHeight(1)
  simRule:SetPoint("LEFT", simHead, "RIGHT", 8, 0)
  simRule:SetPoint("RIGHT", simBtn, "LEFT", -8, 0)

  BIT.UI.PreviewHint(pane, "The five buttons show the style, color, size and opacity as set. The glow on your action bars appears only while the spell's condition holds. \"Simulate on my bars\" shows it on the real buttons.", SIDE)

  refreshSample()
  return { refresh = refreshSample, onShow = refreshSample }
end

local function renderPreview(sample, style)
  BIT.Style.ApplyText(sample.title, style, "text")
  BIT.Style.ApplyText(sample.label, style, "text")
end

---------------------------------------------------------------------------------------------
-- Hub metadata + Declarative Page & Options
---------------------------------------------------------------------------------------------

if BIT.RegisterTab then
  BIT.RegisterTab("TriggerGlow", {
    title = "Trigger glow",
    summary = "A glow on the action bar button of a spell whose moment has come: Execute and Hammer of Wrath at low target health, Divine Grace for a hurt friend, Overpower, Revenge and the other reactive spells when the game says they can be cast, Dispel Magic and Cure Disease when the target has something to remove (experimental).",
    buildPreview = function(pane)
      local sample = CreateFrame("Frame", nil, pane)
      sample:SetSize(PREVIEW_WIDTH, 90)
      sample.title = sample:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      sample.title:SetPoint("TOPLEFT", 12, -8)
      sample.title:SetText(BIT.L("TriggerGlow sample"))
      sample.label = sample:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      sample.label:SetPoint("TOPLEFT", 12, -34)
      sample.label:SetText(BIT.L("A glow on an action button"))
      return sample
    end,
    previewRender = renderPreview,
    capabilities = { roles = { "text" }, shapes = false, geometry = false, border = false, font = true, scale = false, opacity = true },
  })
  BIT.tabWords.glow, BIT.tabWords.triggerglow = "TriggerGlow", "TriggerGlow"
end

if BIT.Presets and type(BIT.Presets.Subscribe) == "function" then
  BIT.Presets.Subscribe(function() refreshSample() end)
end

ns.openOptions = function()
  if BIT.OpenSettings then BIT.OpenSettings("TriggerGlow") end
end

if Reg then
  local PID = "actionbars.glow"
  local function getK(k) return function() return value(k) end end
  local function setK(k) return function(v) db()[k] = v; changed() end end
  local function grpOff(k) return function() return value(k) == false end end

  local RESET_KEYS = {
    "hp", "heal", "reactive", "dispel", "spells", "kill", "killBasis", "killSkipTrivial",
    "executePct", "healPct", "needResources", "combatOnly", "style",
    "hpColor", "healColor", "reactiveColor", "dispelColor", "killColor", "size", "opacity", "debug", "lethalOff",
  }

  local nTotalLethal = 0
  for _, class in ipairs(ns.LETHAL_CLASSES or {}) do
    nTotalLethal = nTotalLethal + #(ns.LETHAL[class] or {})
  end

  Reg.RegisterPage({
    id = PID,
    groupId = "actionbars",
    title = "Trigger & Lethal Glows",
    subtitle = "Glows action bar buttons for execute windows, reactive procs, dispels and lethal direct-damage spells.",
    order = 2,
    moduleName = "TriggerGlow",
    legacyTabName = "TriggerGlow",
    tabWords = { "glow", "triggerglow" },
    previewBuilder = buildPreview,
    testAction = {
      label = "Glow 6 s",
      tooltip = "Every button that holds one of the spells glows for six seconds, whatever your target is, so the look can be judged without waiting for a low-health enemy.",
      run = function() if ns.Test then ns.Test(6) end end,
    },
    resetLabel = "Reset section",
    onReset = function()
      local defs = ns._defaults and ns._defaults() or {}
      for _, k in ipairs(RESET_KEYS) do
        local d = defs[k]
        if type(d) == "table" then d = {} end
        db()[k] = d
      end
      changed()
    end,
  })

  -- Section 1: Trigger Groups & Windows
  Reg.RegisterSection({
    id = "groups", pageId = PID, title = "Trigger Groups & Thresholds", order = 1,
    keywords = { "execute", "hammer of wrath", "heal", "reactive", "overpower", "revenge", "dispel", "lethal", "combat", "resources" },
  })
  Reg.RegisterOptions({
    { id = "glow.hp", pageId = PID, sectionId = "groups", type = "checkbox", label = "Execute-type spells",
      tooltip = "Execute and Hammer of Wrath glow while your target is at or below the share of health set below. A hidden health value in a fight is no problem: the client compares it itself.",
      keywords = { "execute", "hammer of wrath", "kill shot", "hp", "window" }, get = getK("hp"), set = setK("hp") },
    { id = "glow.executePct", pageId = PID, sectionId = "groups", type = "slider", indent = 1, label = "Execute window",
      min = 5, max = 60, step = 1, suffix = "%", disabled = grpOff("hp"),
      tooltip = "The glow starts when the enemy target is at or below this share of its health. 20% is what Execute and Hammer of Wrath allow.",
      keywords = { "execute", "percent", "threshold", "20%" }, get = getK("executePct"), set = setK("executePct") },
    { id = "glow.heal", pageId = PID, sectionId = "groups", type = "checkbox", label = "Heal for a low-health friend",
      clientFilter = "forever", hidden = isRetail,
      tooltip = "Divine Grace glows while your friendly target (not you) is below the share of health set below.",
      keywords = { "divine grace", "friend", "heal" }, get = getK("heal"), set = setK("heal") },
    { id = "glow.healPct", pageId = PID, sectionId = "groups", type = "slider", indent = 1, label = "Friend heal window",
      clientFilter = "forever", hidden = isRetail, min = 10, max = 90, step = 1, suffix = "%", disabled = grpOff("heal"),
      tooltip = "Divine Grace glows while a friendly target is below this share of its health (the spell itself needs 50%).",
      keywords = { "divine grace", "heal", "percent", "threshold" }, get = getK("healPct"), set = setK("healPct") },
    { id = "glow.reactive", pageId = PID, sectionId = "groups", type = "checkbox", label = "Reactive spells",
      tooltip = "Overpower, Revenge, Mongoose Bite, Counterattack and Victory Rush glow while the game says they can be cast.",
      keywords = { "reactive", "overpower", "revenge", "mongoose bite", "counterattack", "victory rush" },
      get = getK("reactive"), set = setK("reactive") },
    { id = "glow.dispel", pageId = PID, sectionId = "groups", type = "checkbox", label = "Dispel and cure spells",
      tooltip = "Dispel Magic, Purge, Cure Disease, Purify, Cleanse, Cure Poison and Remove Curse glow while your target has an effect the spell can remove (a friend's debuff, or an enemy's Magic buff for Dispel Magic and Purge). The game's own aura list does the matching, so it works in a fight, where addons cannot read auras. It is always a pulsing border, whatever the style below says.",
      keywords = { "dispel", "cure", "purge", "cleanse", "remove curse", "decurse" },
      get = getK("dispel"), set = setK("dispel") },
    { id = "glow.kill", pageId = PID, sectionId = "groups", type = "checkbox", label = "Glow when a spell would kill",
      tooltip = "Any spell on your bars whose direct damage is priced (the same estimate as the kill icon on the target frame, so CastPrediction must be on) glows while the target's health is at or below that damage. The comparison is made by the client, which hides the health from addons. Shadow Word: Death and every other damage spell get it this way.",
      keywords = { "lethal", "kill", "shadow word death", "direct damage" }, get = getK("kill"), set = setK("kill") },
    { id = "glow.killBasis", pageId = PID, sectionId = "groups", type = "dropdown", indent = 1, label = "Damage counted",
      disabled = grpOff("kill"), options = BASES,
      tooltip = "The low end is what the spell is certain to deal, so a glow never lies; the middle glows a little earlier.",
      keywords = { "lethal", "min", "average", "range" }, get = getK("killBasis"), set = setK("killBasis") },
    { id = "glow.killSkipTrivial", pageId = PID, sectionId = "groups", type = "checkbox", indent = 1, label = "Only once the target is hurt",
      disabled = grpOff("kill"),
      tooltip = "The client hides the target's health and maximum health, so a weak enemy that any spell kills outright cannot be told from the percent alone. With this on, no glow while the target is at full health (on a weak enemy it glows from the first hit); off, a spell that kills glows even on a fresh target.",
      keywords = { "trivial", "hurt", "full health", "critter" }, get = getK("killSkipTrivial"), set = setK("killSkipTrivial") },
    { id = "glow.needResources", pageId = PID, sectionId = "groups", type = "checkbox", label = "Only when it can be cast",
      tooltip = "Also ask the game whether the spell is castable now, so a glow means enough rage or mana as well. Off, the glow shows as soon as the target is in the window, so you can save the rage for it.",
      keywords = { "resources", "mana", "rage", "castable" }, get = getK("needResources"), set = setK("needResources") },
    { id = "glow.combatOnly", pageId = PID, sectionId = "groups", type = "checkbox", label = "Only in combat",
      tooltip = "No glow while you are out of combat.",
      keywords = { "combat", "only in combat" }, get = getK("combatOnly"), set = setK("combatOnly") },
  })

  -- Section 2: Glow Appearance
  Reg.RegisterSection({
    id = "glow_style", pageId = PID, title = "Glow Style & Colors", order = 2,
    keywords = { "glow", "style", "blizzard", "border", "color", "size", "opacity" },
  })
  Reg.RegisterOptions({
    { id = "glow.style", pageId = PID, sectionId = "glow_style", type = "dropdown", label = "Style", options = STYLES,
      tooltip = "Blizzard proc glow is the animation the game draws for a proc. The pulsing border is a plain frame, for a client or a bar addon where the proc animation does not show.",
      keywords = { "style", "blizzard", "proc", "border", "pulsing" }, get = getK("style"), set = setK("style") },
    { id = "glow.hpColor", pageId = PID, sectionId = "glow_style", type = "color", label = "Execute-type color",
      options = colorList, disabled = grpOff("hp"),
      tooltip = "Tints the glow of Execute and Hammer of Wrath. Blizzard gold is the animation as the game draws it; other colors tint that gold.",
      keywords = { "color", "execute" }, get = getK("hpColor"), set = setK("hpColor") },
    { id = "glow.healColor", pageId = PID, sectionId = "glow_style", type = "color", label = "Heal color",
      clientFilter = "forever", hidden = isRetail, options = colorList, disabled = grpOff("heal"),
      tooltip = "Tints the glow of Divine Grace.", keywords = { "color", "heal" }, get = getK("healColor"), set = setK("healColor") },
    { id = "glow.reactiveColor", pageId = PID, sectionId = "glow_style", type = "color", label = "Reactive color",
      options = colorList, disabled = grpOff("reactive"),
      tooltip = "Tints the glow of Overpower, Revenge, Mongoose Bite, Counterattack and Victory Rush.",
      keywords = { "color", "reactive" }, get = getK("reactiveColor"), set = setK("reactiveColor") },
    { id = "glow.dispelColor", pageId = PID, sectionId = "glow_style", type = "color", label = "Dispel color",
      options = colorList, disabled = grpOff("dispel"),
      tooltip = "Tints the glow of the dispel and cure spells.", keywords = { "color", "dispel" },
      get = getK("dispelColor"), set = setK("dispelColor") },
    { id = "glow.killColor", pageId = PID, sectionId = "glow_style", type = "color", label = "Lethal damage color",
      options = colorList, disabled = grpOff("kill"),
      tooltip = "Tints the glow of a spell that would kill the target. Stacks with a spell's own window (such as Execute) in this kill color.",
      keywords = { "color", "lethal", "kill" }, get = getK("killColor"), set = setK("killColor") },
    { id = "glow.size", pageId = PID, sectionId = "glow_style", type = "slider", label = "Glow size",
      min = 100, max = 250, step = 5, suffix = "%",
      tooltip = "How big the glow is against the button. Blizzard's proc glow is 140%.",
      keywords = { "size", "scale", "glow" }, get = getK("size"), set = setK("size") },
    { id = "glow.opacity", pageId = PID, sectionId = "glow_style", type = "slider", label = "Opacity",
      min = 10, max = 100, step = 5, suffix = "%", keywords = { "opacity", "alpha" },
      get = getK("opacity"), set = setK("opacity") },
  })

  -- Section 3: Individual Trigger Rules (collapsible grid2)
  Reg.RegisterSection({
    id = "rules", pageId = PID, title = "Individual Trigger Rules", order = 3,
    collapsible = true, collapsedByDefault = true, layout = "grid2",
    keywords = { "rules", "execute", "hammer of wrath", "overpower", "revenge", "dispel", "purge", "cleanse", "remove curse" },
  })
  do
    local ruleOpts = {}
    for i, rule in ipairs(ns.RULES or {}) do
      local r = rule
      ruleOpts[#ruleOpts + 1] = {
        id = "glow.rule." .. r.key,
        pageId = PID,
        sectionId = "rules",
        order = i,
        type = "checkbox",
        label = r.label,
        tooltip = r.note,
        keywords = { "rule", "spell", r.key, r.label, r.group or "" },
        disabled = r.group and grpOff(r.group) or nil,
        get = function()
          local sp = db().spells
          return type(sp) ~= "table" or sp[r.key] ~= false
        end,
        set = function(v)
          if type(db().spells) ~= "table" then db().spells = {} end
          db().spells[r.key] = v and true or false
          changed()
        end,
      }
    end
    Reg.RegisterOptions(ruleOpts)
  end

  -- Section 4: Lethal Direct-Damage Spells (class-filtered by default + [Show all classes])
  Reg.RegisterSection({
    id = "lethal_spells",
    pageId = PID,
    title = string.format(BIT.L("Lethal spells (%d)"), nTotalLethal),
    literalTitle = true,
    order = 4,
    hidden = function() return not isForever() end,
    collapsible = true,
    collapsedByDefault = true,
    badge = function()
      if showAllLethalClasses then return BIT.L("All classes") end
      local cls = BIT.PlayerClass and BIT.PlayerClass() or nil
      if cls then return string.format(BIT.L("Class: %s"), classLabel(cls)) end
      return nil
    end,
    note = "Every spell the estimate can price as direct damage, filtered to your class by default. Tick Show all classes to edit other classes. Weapon attacks and finishers are not listed here.",
    keywords = { "lethal", "spells", "class", "kill", "direct damage", "all classes" },
    dynamicOptions = function()
      local out = {}
      local pClass = BIT.PlayerClass and BIT.PlayerClass() or nil
      local allKeys = {}
      for _, class in ipairs(ns.LETHAL_CLASSES or {}) do
        if showAllLethalClasses or not pClass or class == pClass then
          for _, rec in ipairs(ns.LETHAL[class] or {}) do allKeys[#allKeys + 1] = rec.name end
        end
      end
      local loInit = db().lethalOther
      local other = {}
      if type(loInit) == "table" then
        for key in pairs(loInit) do
          other[#other + 1] = key
          allKeys[#allKeys + 1] = key
        end
      end
      table.sort(other)
      local function killDisabled() return not db().kill end

      out[#out + 1] = {
        id = "glow.lethal.showAllClasses",
        order = 1,
        type = "checkbox",
        label = "Show all classes",
        disabled = killDisabled,
        tooltip = "Shows lethal spells for all 9 classes instead of filtering to your current character's class.",
        keywords = { "show all classes", "class filter", "lethal", "alts" },
        get = function() return showAllLethalClasses end,
        set = function(v) showAllLethalClasses = v and true or false end,
        onAfterChange = function()
          if BIT.RelayoutSettings then BIT.RelayoutSettings() end
        end,
      }
      out[#out + 1] = {
        id = "glow.lethal.allOn",
        order = 2,
        type = "button",
        label = "All spells on",
        buttonText = "Switch on",
        disabled = killDisabled,
        tooltip = "Turns the lethal glow on for every spell listed here.",
        keywords = { "all spells on", "lethal" },
        onClick = function() setLethal(allKeys, true) end,
      }
      out[#out + 1] = {
        id = "glow.lethal.allOff",
        order = 3,
        type = "button",
        label = "All spells off",
        buttonText = "Switch off",
        disabled = killDisabled,
        tooltip = "Turns the lethal glow off for every spell listed here.",
        keywords = { "all spells off", "lethal" },
        onClick = function() setLethal(allKeys, false) end,
      }

      local idx = 10
      local matchedAnyClass = false
      for _, class in ipairs(ns.LETHAL_CLASSES or {}) do
        if showAllLethalClasses or not pClass or class == pClass then
          local list = ns.LETHAL[class] or {}
          if #list > 0 then
            matchedAnyClass = true
            local classKeys = {}
            for _, rec in ipairs(list) do classKeys[#classKeys + 1] = rec.name end
            idx = idx + 1
            out[#out + 1] = {
              id = "glow.lethal.classToggle." .. class,
              order = idx,
              type = "button",
              disabled = killDisabled,
              label = classLabel(class) .. string.format("  (%d)", #list),
              literal = true,
              buttonText = "All on / all off",
              tooltip = "Switches every spell of the class on, or all of them off when none is off.",
              keywords = { "class", class, "lethal", "toggle" },
              onClick = function() setLethal(classKeys, anyLethalOff(classKeys)) end,
            }
            for _, rec in ipairs(list) do
              local r = rec
              local shown = (ns.SpellName and ns.SpellName(r.ids[1])) or r.name
              idx = idx + 1
              out[#out + 1] = {
                id = "glow.lethal.spell." .. r.name,
                order = idx,
                type = "checkbox",
                indent = 1,
                disabled = killDisabled,
                label = shown,
                literal = true,
                getTooltip = function()
                  return shown, string.format(BIT.L("Glows while the target's health is at or below the damage of this spell. %d ranks (spell ids %d to %d) share this switch. English name: %s."),
                    #r.ids, r.ids[1], r.ids[#r.ids], r.name)
                end,
                keywords = { "lethal", r.name, shown, class },
                get = function() return ns.LethalAllowed(r.name) end,
                set = function(v) setLethal({ r.name }, v) end,
              }
            end
          end
        end
      end

      if not matchedAnyClass and pClass then
        idx = idx + 1
        out[#out + 1] = {
          id = "glow.lethal.noStaticClass",
          order = idx,
          type = "note",
          label = "No static Forever spells are listed for this class; priced spells found on your action bars appear below. Tick Show all classes to browse other classes.",
        }
      end

      -- Runtime-discovered priced spells on the player's bars
      if #other > 0 then
        idx = idx + 1
        out[#out + 1] = {
          id = "glow.lethal.otherHeader",
          order = idx,
          type = "note",
          label = "OTHER SPELLS FOUND ON YOUR BARS",
        }
        for _, key in ipairs(other) do
          local k = key
          local id = tonumber(k:sub(2))
          local lbl = (id and ns.SpellName and ns.SpellName(id)) or k:sub(2)
          idx = idx + 1
          out[#out + 1] = {
            id = "glow.lethal.other." .. k,
            order = idx,
            type = "checkbox",
            indent = 1,
            disabled = killDisabled,
            label = lbl,
            literal = true,
            getTooltip = function()
              return lbl, BIT.L("Found on your action bars at run time; its damage is priced from the client's text.")
            end,
            keywords = { "lethal", "bar spell", lbl },
            get = function() return ns.LethalAllowed(k) end,
            set = function(v) setLethal({ k }, v) end,
          }
        end
      end

      return out
    end,
  })

  -- Section 5: Advanced Diagnostics
  Reg.RegisterSection({
    id = "advanced", pageId = PID, title = "Advanced: Diagnostics", order = 5,
    advanced = true,
    note = "Needs no setup: put one of the spells on a bar. Shadow Word: Death has no health condition in this build, so it has no window. An experimental module; /upt glowprobe prints what it sees.",
    keywords = { "probe", "glowprobe", "debug", "test" },
  })
  Reg.RegisterOptions({
    { id = "glow.testBtn", pageId = PID, sectionId = "advanced", type = "button", label = "Simulate on my bars",
      buttonText = "Glow 6 s",
      tooltip = "Every button that holds one of the spells glows for six seconds, whatever your target is, so the look can be judged without waiting for a low-health enemy.",
      keywords = { "simulate", "test", "glow 6 s", "glowtest" },
      onClick = function() if ns.Test then ns.Test(6) end end },
    { id = "glow.probeBtn", pageId = PID, sectionId = "advanced", type = "button", label = "What the game says",
      buttonText = "Print",
      tooltip = "Prints, for every button that holds one of the spells, what the client answers right now (castable, the health curve, the glow's state), and the same to /upt glowprobe.",
      keywords = { "probe", "glowprobe", "print" },
      onClick = function()
        if ns.Probe then for _, line in ipairs(ns.Probe()) do print(line) end end
      end },
    { id = "glow.debug", pageId = PID, sectionId = "advanced", type = "checkbox", label = "Debug lines in chat",
      tooltip = "Echo when a glow starts and stops, and what the module found on the bars. The last lines are kept in the saved settings either way.",
      keywords = { "debug", "chat", "log" }, get = getK("debug"), set = setK("debug") },
  })
end
