-- UsefulPlatesAndTooltips module SpellDamageInfo: action bar button discovery and number overlays.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.

local _, BIT = ...
local ns = BIT.Module("SpellDamageInfo")
local core = ns._core
local Estimate, Format, L, Parser = core.Estimate, core.Format, core.L, core.Parser
local PARSE_BUDGET, RECHECK = core.PARSE_BUDGET, core.RECHECK
local SHOW_KEYS, SIDE_POSITIONS = core.SHOW_KEYS, core.SIDE_POSITIONS
local activeSeal, clock, isRetail, isSecret = core.activeSeal, core.clock, core.isRetail, core.isSecret
local getDescription, itemUseSpell, itemUseText = core.getDescription, core.itemUseSpell, core.itemUseText
local parsedCache, readBonus, readWeapon = core.parsedCache, core.readBonus, core.readWeapon
local requestItemLoad, requestLoad, spellName, textClock = core.requestItemLoad, core.requestLoad, core.spellName, core.textClock

---------------------------------------------------------------------------------------------
-- Action buttons
---------------------------------------------------------------------------------------------

-- Blizzard's action bars on Classic Era and Forever (ActionButtonUtil lists them where it
-- exists); BonusActionButton is the old stance/stealth bar of earlier Classic clients, and
-- MultiCastActionButton Forever's Totem Bar, whose buttons are action buttons that ActionButtonUtil
-- does not list.
local BAR_PREFIXES = {
  "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarLeftButton",
  "MultiBarRightButton", "MultiBar5Button", "MultiBar6Button", "MultiBar7Button", "BonusActionButton",
  "MultiCastActionButton", "OverrideActionBarButton",
}

local buttons = {} -- list of Blizzard action buttons
local euiButtons = {} -- EUI's action slot lives in a secure attribute; never read its .action field.
local sourceSlots = {} -- [button] = slotResolver from BIT.Plate.CollectActionButtons (DaylightUI, Frames API, ...)
local gamepadButtons, gamepadHosts = {}, {}
local labels = {}  -- [button] = our FontString for the main number
-- [button] = what its labels were last drawn from (text, colours, layout, count, button size, the size and place settings):
-- a refresh that finds the same again leaves the labels alone. Redrawing every button on every refresh (about a dozen
-- client calls a label) was most of what the module cost; a refresh comes up to ten times a second in a fight.
-- Kept here, not on the button: a field written onto an action button from addon code is tainted state on it.
local drawn = setmetatable({}, { __mode = "k" })
-- [button] = { spellID, itemID, countShown, slot } last resolved content, for while the
-- button's identity is secret; [slot] = { spellID, itemID, countShown } bridges form/page
-- swaps whose new slot was already seen out of combat without replaying the old slot's spell.
local buttonMemo = setmetatable({}, { __mode = "k" })
local slotMemo = {}
local sideLabels = {} -- [button] = our smaller FontString for a reduction next to a damage number

-- Bars built on LibActionButton (Bartender4, ElvUI and others) keep their buttons in the library,
-- one registry per copy (ElvUI ships its own). [button] = true for the ones we draw on.
local labButtons, labHooked, labOwner = {}, {}, {}
local labSeen = false

-- AutoBar keeps secure buttons (items, spells, macros) in AutoBar.buttonList / AutoBar.barList,
-- and flyout choices under frame.popupHeader.popupButtonList. Never write fields onto those frames.
local autoBarButtons, autoBarHooked = {}, {}
local autoBarPopupButtons = setmetatable({}, { __mode = "k" })
local autoBarPopupHooked = setmetatable({}, { __mode = "k" })
local abSpellIdCache, abSpellIdCacheCount = {}, 0
local autoBarSeen = false
local collectDue, lastCollect = true, -100

local invalidateLabLibraries = BIT.Plate and BIT.Plate.InvalidateLabLibraries or function() end
local labLibraries = BIT.Plate and BIT.Plate.LabLibraries or function() return {} end
local barPrefixes = BIT.Plate and BIT.Plate.BarPrefixes or function() return {} end

local collectSeen = {}
local function addCollectedButton(b)
  if type(b) == "table" and not collectSeen[b] and type(b.CreateFontString) == "function" then
    collectSeen[b] = true
    buttons[#buttons + 1] = b
  end
end

local function onLabCreated()
  if ns.Refresh then ns.Refresh() end
end

local function onLabContentsChanged()
  ns._buttonsChangedAt = textClock()
  if ns.Refresh then ns.Refresh() end
end

local function onGamepadRefresh()
  if ns.Refresh then ns.Refresh() end
end

local function onAutoBarRefresh()
  collectDue = true
  ns._buttonsChangedAt = textClock()
  if ns.Refresh then ns.Refresh() end
end

local updateButton
local abPendingCountBtns = setmetatable({}, { __mode = "k" })
local abCountTimer = false
local function flushAutoBarCounts()
  abCountTimer = false
  if not ns.db or type(updateButton) ~= "function" then return end
  if core.beginSealMemo then core.beginSealMemo() end
  for btn in pairs(abPendingCountBtns) do
    abPendingCountBtns[btn] = nil
    if autoBarButtons[btn] then pcall(updateButton, btn, false) end
  end
  if core.endSealMemo then core.endSealMemo() end
end

local function onAutoBarUpdateCount(abObj)
  -- Ammo/consumable stack counts change on every shot/use: refresh only the affected AutoBar button
  -- instead of dirtying and walking all 100+ player action buttons.
  local btn = type(abObj) == "table" and abObj.frame or nil
  if type(btn) == "table" and autoBarButtons[btn] then
    abPendingCountBtns[btn] = true
    if not abCountTimer then
      abCountTimer = true
      if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0.15, flushAutoBarCounts)
      else
        flushAutoBarCounts()
      end
    end
    return
  end
  if ns.Refresh then ns.Refresh() end
end

local function onAutoBarPopupShow()
  if ns.Refresh then ns.Refresh() end
end

local function addAutoBarFrame(frame, isPopup)
  autoBarButtons[frame] = true
  if isPopup then autoBarPopupButtons[frame] = true end
  addCollectedButton(frame)
  if isPopup and not autoBarPopupHooked[frame] and type(frame.HookScript) == "function" then
    autoBarPopupHooked[frame] = true
    pcall(frame.HookScript, frame, "PostClick", onAutoBarRefresh)
    pcall(frame.HookScript, frame, "OnShow", onAutoBarPopupShow)
  end
end

local function onPlateCollect(b, getSlot)
  if type(b) == "table" then
    sourceSlots[b] = type(getSlot) == "function" and getSlot or nil
    addCollectedButton(b)
  end
end

local function collectButtons()
  local beforeCount = #buttons
  local prefixes = barPrefixes()
  for k in pairs(collectSeen) do collectSeen[k] = nil end
  for _, b in ipairs(buttons) do collectSeen[b] = true end
  for _, prefix in ipairs(prefixes) do
    for i = 1, 12 do
      addCollectedButton(_G[prefix .. i])
    end
  end
  if type(EllesmereUI) == "table" or type(EABButton1) == "table" then
    for i = 1, 180 do
      local b = _G["EABButton" .. i]
      if type(b) == "table" then euiButtons[b] = true; addCollectedButton(b) end
    end
  end
  if type(BIT.Plate) == "table" and type(BIT.Plate.CollectActionButtons) == "function" then
    BIT.Plate.CollectActionButtons(onPlateCollect)
  end
  for _, lib in ipairs(labLibraries()) do
    labSeen = true
    -- GetAllButtons answers a table keyed by button (current versions) or an iterator (older ones); the
    -- library's own registry is the fallback.
    local found
    if type(lib.GetAllButtons) == "function" then
      local ok, result, state, key = pcall(lib.GetAllButtons, lib)
      if ok and type(result) == "table" then
        found = result
      elseif ok and type(result) == "function" then
        found = {}
        for b in result, state, key do found[b] = true end
      end
    end
    if not found and type(lib.buttonRegistry) == "table" then found = lib.buttonRegistry end
    if found then
      for b in pairs(found) do
        if type(b) == "table" and not collectSeen[b] then
          labButtons[b] = true
          addCollectedButton(b)
        end
      end
    end
    -- New buttons and changed contents (a page switch, a drag) ask for a redraw; the work itself
    -- waits for the coalesced timer, so nothing of ours runs inside the library's secure update.
    if not labHooked[lib] and type(lib.RegisterCallback) == "function" then
      labHooked[lib] = true
      pcall(lib.RegisterCallback, labOwner, "OnButtonCreated", onLabCreated)
      pcall(lib.RegisterCallback, labOwner, "OnButtonContentsChanged", onLabContentsChanged)
    end
  end
  -- Forever's native crossbar stores its buttons in page units, outside ActionButton1..12.
  local host = GamepadMainActionBarFrame
  local page = type(host) == "table" and host.PageUnit
  local bars = type(page) == "table" and page.actionBars
  if type(bars) == "table" then
    for _, bar in pairs(bars) do
      if type(bar) == "table" and type(bar.actionButtons) == "table" then
        for _, b in ipairs(bar.actionButtons) do
          if type(b) == "table" and type(b.CalculateAction) == "function" then
            gamepadButtons[b] = true
            addCollectedButton(b)
          end
        end
      end
    end
    if not gamepadHosts[host] then
      -- Keep addon callbacks out of Blizzard's page-change table used by secure gamepad code.
      if type(hooksecurefunc) == "function" and type(page.OnPageChange) == "function" then
        pcall(hooksecurefunc, page, "OnPageChange", onGamepadRefresh)
      end
      if type(host.HookScript) == "function" then pcall(host.HookScript, host, "OnShow", onGamepadRefresh) end
      gamepadHosts[host] = true
    end
  end
  -- AutoBar: anchor buttons (food, water, potions, bandages, buffs, spells, macros) and popup buttons.
  local ab = _G.AutoBar
  if type(ab) == "table" then
    autoBarSeen = true
    if BIT.Plate and BIT.Plate.CollectAutoBarFrames then
      BIT.Plate.CollectAutoBarFrames(ab, addAutoBarFrame)
    end
    if type(hooksecurefunc) == "function" then
      if not autoBarHooked[ab] then
        autoBarHooked[ab] = true
        -- Never hook AutoBar.ABSchedulerTick: AutoBar passes it directly to C_Timer.After, which
        -- rejects hooksecurefunc wrappers on WoW 12.x/Forever. SetupButton/SetupPopups/UpdateCount
        -- cover every AutoBar update path instead.
        if type(ab.MoveButtonsModeOn) == "function" then pcall(hooksecurefunc, ab, "MoveButtonsModeOn", onAutoBarRefresh) end
        if type(ab.MoveButtonsModeOff) == "function" then pcall(hooksecurefunc, ab, "MoveButtonsModeOff", onAutoBarRefresh) end
      end
      local abBtn = _G.AutoBarButton
      if type(abBtn) == "table" and not autoBarHooked[abBtn] then
        autoBarHooked[abBtn] = true
        if type(abBtn.SetupButton) == "function" then pcall(hooksecurefunc, abBtn, "SetupButton", onAutoBarRefresh) end
        if type(abBtn.SetupPopups) == "function" then pcall(hooksecurefunc, abBtn, "SetupPopups", onAutoBarRefresh) end
      end
      local abClass = type(ab.Class) == "table" and ab.Class or nil
      local abClassBtn = type(abClass) == "table" and abClass.Button or nil
      if type(abClassBtn) == "table" and not autoBarHooked[abClassBtn] then
        autoBarHooked[abClassBtn] = true
        if type(abClassBtn.UpdateCount) == "function" then
          pcall(hooksecurefunc, abClassBtn, "UpdateCount", onAutoBarUpdateCount)
        end
      end
    end
  end
  for k in pairs(collectSeen) do collectSeen[k] = nil end
  if #buttons ~= beforeCount then ns._buttonsChangedAt = textClock() end
end

-- The pet bar: PetActionButton1..10 on Classic Era and Forever (Forever's bar frame is
-- PetActionBar, as on Retail, and lists its buttons in actionButtons). [button] = pet action slot.
local petButtons = {}
local petSlots = {}

local function readID(button)
  if type(button.GetID) ~= "function" then return nil end
  local ok, id = pcall(button.GetID, button)
  if ok and not isSecret(id) and type(id) == "number" and id >= 1 then return id end
  return nil
end

local function collectPetButtons()
  local main = {}
  for _, b in ipairs(buttons) do main[b] = true end
  local function add(b, slot)
    if type(b) == "table" and not petSlots[b] and not main[b] and type(b.CreateFontString) == "function" and slot then
      petSlots[b] = slot
      petButtons[#petButtons + 1] = b
    end
  end
  local n = NUM_PET_ACTION_SLOTS
  if isSecret(n) or type(n) ~= "number" or n < 1 or n > 20 then n = 10 end
  for i = 1, n do
    local b = _G["PetActionButton" .. i]
    if type(b) == "table" then add(b, readID(b) or i) end
  end
  for i = 1, 2 do
    local bar = (i == 1) and PetActionBar or PetActionBarFrame
    if type(bar) == "table" and type(bar.actionButtons) == "table" then
      for j, b in ipairs(bar.actionButtons) do
        if type(b) == "table" then add(b, readID(b) or j) end
      end
    end
  end
end

-- The number is sized from the button: FONT_SHARE of its height at size 100%, with an outline.
local FONT_SHARE = 0.45
local SIDE_SHARE = 0.75 -- the reduction next to a damage number, relative to the main number
local SIDE_MAX_CHARS = 4 -- "-146", "-10%": longer ones are left out, the damage number wins
local MIN_FONT = 6

local function readNumber(obj, method)
  if type(obj[method]) ~= "function" then return nil end
  local ok, v = pcall(obj[method], obj)
  if ok and not isSecret(v) and type(v) == "number" and v > 0 then return v end
  return nil
end

local function fontFile()
  local obj = NumberFontNormal or NumberFontNormalSmall
  if type(obj) == "table" and type(obj.GetFont) == "function" then
    local ok, file = pcall(obj.GetFont, obj)
    if ok and not isSecret(file) and type(file) == "string" and file ~= "" then return file end
  end
  return "Fonts\\ARIALN.TTF"
end

-- Font size in points for a button: its height (Blizzard buttons are 36, some bars are
-- smaller or scaled), the share, and the size setting.
local function fontSize(button, share)
  local h = readNumber(button, "GetHeight") or 36
  local size = math.floor(h * FONT_SHARE * share * ns.db.size / 100 + 0.5)
  if size < MIN_FONT then size = MIN_FONT end
  return size
end

local fontSizes = {} -- [our FontString] = its current size

local function setFont(fs, size)
  fontSizes[fs] = size
  pcall(fs.SetFont, fs, fontFile(), size, "OUTLINE")
end

-- Shrink the text until it fits inside the button.
local function fitWidth(fs, button, countShown)
  local w = readNumber(button, "GetWidth")
  if not w or type(fs.GetStringWidth) ~= "function" then return end
  local available = w - 2
  if countShown then
    local count = rawget(button, "Count") or rawget(button, "count")
    local countWidth = type(count) == "table" and readNumber(count, "GetStringWidth") or nil
    available = math.max(MIN_FONT, available - (countWidth or 12) - 4)
  end
  local size, initialSize = fontSizes[fs], fontSizes[fs]
  for _ = 1, 10 do
    local sw = readNumber(fs, "GetStringWidth")
    if not sw or sw <= available then return end
    if size <= MIN_FONT then
      if countShown then
        -- A full cost/gain label cannot fit beside a count: put it just above that corner.
        fs:ClearAllPoints()
        fs:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, 14)
        setFont(fs, initialSize)
        fitWidth(fs, button, false)
      end
      return
    end
    size = math.max(MIN_FONT, math.min(size - 1, math.floor(size * available / sw)))
    setFont(fs, size)
  end
end

-- Does the button show a count (reagents, charges) in its bottom right corner? Blizzard's buttons
-- draw C_ActionBar.GetActionDisplayCount, "" when there is none; the global GetActionCount exists
-- on Forever and Classic Era only in a deprecation file that loads when a setting asks for it.
local function hasCount(slot)
  if isSecret(slot) or type(slot) ~= "number" then return false end
  local bar = type(C_ActionBar) == "table" and C_ActionBar or nil
  if bar and type(bar.GetActionDisplayCount) == "function" then
    local ok, text = pcall(bar.GetActionDisplayCount, slot)
    if ok and isSecret(text) then return false end
    if ok and type(text) == "string" then return text ~= "" end
  end
  local get = bar and bar.GetActionUseCount
  if type(get) ~= "function" then get = GetActionCount end
  if type(get) ~= "function" then return false end
  local ok, n = pcall(get, slot)
  return ok and not isSecret(n) and type(n) == "number" and n > 0
end

-- Hotkey text is top right and the count bottom right, so the number stays away from the right
-- edge when the count is shown.
local function placeMain(fs, button, countShown)
  fs:ClearAllPoints()
  if ns.db.position == "center" then
    fs:SetPoint("CENTER", button, "CENTER", 0, 0)
    fs:SetJustifyH("CENTER")
  elseif ns.db.position == "top" then
    fs:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
    fs:SetJustifyH("LEFT")
  elseif countShown then
    fs:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, 2)
    fs:SetJustifyH("LEFT")
  else
    fs:SetPoint("BOTTOM", button, "BOTTOM", 0, 2)
    fs:SetJustifyH("CENTER")
  end
end

-- The second line's corner. "opposite" keeps today's place: top when the number is not
-- already there. A choice that lands on the number's own end is nudged to the other end,
-- so Drain Life, Life Tap and a reduction never share the hotkey or the item count.
local function sideAnchor()
  local side = ns.db.sidePosition
  if not SIDE_POSITIONS[side] then side = "opposite" end
  local anchor
  if side == "opposite" then
    anchor = (ns.db.position == "top") and "bottom" or "top"
  else
    anchor = side
  end
  if anchor == ns.db.position then
    anchor = (ns.db.position == "top") and "bottom" or "top"
  end
  return anchor
end

local function placeSide(fs, button)
  fs:ClearAllPoints()
  if sideAnchor() == "bottom" then
    fs:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 2, 2)
  else
    fs:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
  end
  fs:SetJustifyH("LEFT")
end

local function newLabel(button)
  local template = NumberFontNormal and "NumberFontNormal" or "GameFontHighlight"
  -- A protected/LAB button collected in combat can refuse a new font string; skip this
  -- refresh instead of erroring out of the sliced button walk (retried next refresh).
  local ok, fs = pcall(function() return button:CreateFontString(nil, "OVERLAY", template) end)
  return ok and fs or nil
end

local function getLabel(button)
  local fs = labels[button]
  if not fs then
    fs = newLabel(button)
    labels[button] = fs
  end
  return fs
end

local function getSideLabel(button)
  local fs = sideLabels[button]
  if not fs then
    fs = newLabel(button)
    sideLabels[button] = fs
  end
  return fs
end

local function hide(fs)
  if fs then fs:SetText(""); fs:Hide() end
end

-- BonusActionButton is the main combat bar in forms/stealth on older clients,
-- not the stance selector. Keep its numbers; StanceButton is never collected.
-- Turning pet skip on drops collected buttons and hides their labels.
local function dropListed(list, pred, slots)
  local i = 1
  while list[i] do
    local button = list[i]
    if pred(button) then
      hide(labels[button])
      hide(sideLabels[button])
      drawn[button] = nil
      if slots then slots[button] = nil end
      table.remove(list, i)
    else
      i = i + 1
    end
  end
end

local function recollectButtons()
  collectButtons()
  ns._buttonsChangedAt = textClock()
  if ns.db.skipUtilityBars ~= false then
    dropListed(petButtons, function() return true end, petSlots)
  else
    collectPetButtons()
  end
end
ns.RecollectButtons = recollectButtons

if type(BIT.Plate) == "table" and type(BIT.Plate.OnActionButtonSourcesChanged) == "function" then
  BIT.Plate.OnActionButtonSourcesChanged(function()
    if ns.db and not ns.off then
      recollectButtons()
      if ns.Refresh then ns.Refresh() end
    end
  end)
end

-- Buttons of other addons that want the same numbers (the public SpellDamageInfo API, API.md). `button.action` is the action
-- slot the button shows, read like a Blizzard button's; the button is a frame that can make a FontString. The list is kept in
-- `buttons` with the rest, so a refresh draws them with the same rules and settings (the "Show" kinds, DPS mode, sizes).
local externalButtons = {}

function ns.RegisterButton(button)
  if type(button) ~= "table" or type(button.CreateFontString) ~= "function" then return false end
  if externalButtons[button] then return true end
  externalButtons[button] = true
  local listed = false
  for _, known in ipairs(buttons) do
    if known == button then listed = true; break end
  end
  if not listed then
    buttons[#buttons + 1] = button
    ns._buttonsChangedAt = textClock()
  end
  if ns.RefreshButton then ns.RefreshButton(button)
  elseif ns.Refresh then ns.Refresh() end
  return true
end

function ns.UnregisterButton(button)
  if not externalButtons[button] then return end
  externalButtons[button] = nil
  dropListed(buttons, function(known) return known == button end)
  ns._buttonsChangedAt = textClock()
end

local function spellOnSlot(slot)
  if isSecret(slot) or type(slot) ~= "number" or type(GetActionInfo) ~= "function" then return nil end
  local ok, kind, id, sub = pcall(GetActionInfo, slot)
  if not ok or isSecret(kind) or isSecret(id) or isSecret(sub) then return nil end
  if kind == "spell" and type(id) == "number" then return id end
  -- SDI-MACRO: a /cast macro slot reports ("macro", spellID, "spell") - Blizzard reads
  -- the macro's spell from id (ActionButton.lua:1041), so the number belongs on the button.
  if kind == "macro" and sub == "spell" and type(id) == "number" then return id end
  return nil
end
ns.SpellOnSlot = spellOnSlot

-- The item on an action slot (a potion on the bar reports kind "item", a /use
-- macro reports ("macro", itemID, "item") just as a /cast macro reports
-- ("macro", spellID, "spell") above), or nil for anything else or anything the
-- client hides. Mirrors spellOnSlot: the raw values are guarded with
-- issecretvalue before any comparison.
local function itemOnSlot(slot)
  if isSecret(slot) or type(slot) ~= "number" or type(GetActionInfo) ~= "function" then return nil end
  local ok, kind, id, sub = pcall(GetActionInfo, slot)
  if not ok or isSecret(kind) or isSecret(id) or isSecret(sub) then return nil end
  if kind == "item" and type(id) == "number" then return id end
  -- SDI-MACRO-ITEM: a /use macro's item, same slot shape as /cast above.
  if kind == "macro" and sub == "item" and type(id) == "number" then return id end
  return nil
end
ns.ItemOnSlot = itemOnSlot

-- The spell on a pet action slot, or nil for an empty slot, a command (Attack, Follow, Stay and
-- the stances are tokens) or anything the client hides. GetPetActionInfo returns name, texture,
-- isToken, isActive, autoCastAllowed, autoCastEnabled, spellID.
local function petSpellOnSlot(slot)
  if isSecret(slot) or type(slot) ~= "number" or type(GetPetActionInfo) ~= "function" then return nil end
  local ok, name, _, isToken, _, _, _, spellID = pcall(GetPetActionInfo, slot)
  if not ok or isSecret(name) or name == nil or isSecret(isToken) or isToken then return nil end
  if isSecret(spellID) or type(spellID) ~= "number" or spellID <= 0 then return nil end
  return spellID
end
ns.PetSpellOnSlot = petSpellOnSlot

-- The view with the kinds of number the player switched off (Options: the "Show" checkboxes) taken away. A view is
-- only copied when something has to go; what is left decides the layout, so a spell with damage and healing whose
-- healing is off is an ordinary damage button, and nothing left means no number.
local function filterView(view)
  if not view then return nil end
  local any = false
  for i = 1, #SHOW_KEYS do
    if ns.db[SHOW_KEYS[i]] == false then any = true; break end
  end
  if not any then return view end
  local off = {}
  for i = 1, #SHOW_KEYS do
    local key = SHOW_KEYS[i]
    if ns.db[key] == false then off[key] = true end
  end
  local v = {}
  for k, x in pairs(view) do v[k] = x end
  if off.showDamage then v.direct = nil end
  if off.showDot then v.dot = nil end
  if off.showHeal then v.heal = nil end
  if off.showHot then v.hot, v.hp5 = nil, nil end
  if off.showMana then v.mana, v.manaOverTime, v.manaPercent, v.manaGain = nil, nil, nil, nil end
  if off.showAbsorb then v.absorb = nil end
  -- A share of maximum health (the maximum is hidden in combat) is a heal, or a heal over time when it has a duration.
  if v.healPercent and ((v.duration and off.showHot) or (not v.duration and off.showHeal)) then
    v.healPercent, v.directPercent, v.duration, v.percentSelfHeal = nil, nil, nil, nil
  end
  -- A finisher's number is the damage (or the damage over time) of its row; with that kind off it has nothing to say
  -- either, not even the "?" for a combo count the client cannot read.
  if v.finisher and ((v.finisher.kind == "dot" and off.showDot) or (v.finisher.kind ~= "dot" and off.showDamage)) then
    return nil
  end
  -- The two ends of a transfer (Drain Life) only mean something together.
  if v.transfer and not ((v.direct or v.dot) and (v.heal or v.hot)) then v.transfer = nil end
  return v
end

-- The "per second" number on the buttons (setting button = "dps"): the view with its amounts turned into rates, which the
-- ordinary "total" arithmetic then adds up. What lands at once (direct damage, a heal) is spread over the time the cast
-- takes, at least the global cooldown (1.5 s; 1 s for energy users: rogues, cats), because that is the time it costs in
-- a rotation; damage, healing and mana over time (a DoT, a HoT, food, a drink, a bandage) are spread over their own
-- duration. Only views of spells carry a castTime (Compute stamps it), so an item's instant amount (a potion), a weapon
-- hit or a shield stays what it is.
local DIRECT_KEYS = { "direct", "heal" }
local DPS_PERIODIC_KEYS = { "dot", "hot", "manaOverTime" }
local COST_PERIODIC_KEYS = { "dot", "hot" }
local refreshGcd = 1.5

local function readPlayerGcd()
  if type(UnitPowerType) == "function" then
    local ok, powerType = pcall(UnitPowerType, "player")
    if ok and not isSecret(powerType) and powerType == 3 then return 1 end
  end
  return 1.5
end

local function dpsView(view)
  if not view then return view end
  local v = {}
  for k, x in pairs(view) do v[k] = x end
  if view.castTime ~= nil then
    local gcd = ns._memoActive and refreshGcd or readPlayerGcd()
    local window = math.max(view.castTime, gcd)
    for i = 1, #DIRECT_KEYS do
      local key = DIRECT_KEYS[i]
      local r = view[key]
      if r then v[key] = { min = r.min / window, max = r.max / window, added = (r.added or 0) / window } end
    end
  end
  for i = 1, #DPS_PERIODIC_KEYS do
    local key = DPS_PERIODIC_KEYS[i]
    local p = view[key]
    -- a figure without a duration (a tick on its own) cannot be turned into a rate
    if p and p.duration and p.duration > 0 then
      v[key] = { total = p.total / p.duration, duration = p.duration, added = (p.added or 0) / p.duration }
    end
  end
  return v
end

-- The "per cost" number on the buttons (setting button = "percost"): the view with its amounts divided by the
-- spell's resource cost, so the ordinary "total" arithmetic adds up damage, healing or absorb per point of mana,
-- rage, focus or energy (higher is better). A figure without a cost stays what it is (an item on the bar).
local function perCostView(view, cost)
  if not view or not cost or cost <= 0 then return view end
  local v = {}
  for k, x in pairs(view) do v[k] = x end
  v.perCost = cost
  for i = 1, #DIRECT_KEYS do
    local key = DIRECT_KEYS[i]
    local r = view[key]
    if r then v[key] = { min = r.min / cost, max = r.max / cost, added = (r.added or 0) / cost } end
  end
  for i = 1, #COST_PERIODIC_KEYS do
    local key = COST_PERIODIC_KEYS[i]
    local p = view[key]
    if p then v[key] = { total = p.total / cost, duration = p.duration, added = (p.added or 0) / cost } end
  end
  if type(view.absorb) == "number" then v.absorb = view.absorb / cost end
  if view.weapon then
    local w = {}
    for k, x in pairs(view.weapon) do w[k] = x end
    if type(w.gain) == "number" then w.gain = w.gain / cost
    elseif type(w.value) == "number" then w.value = w.value / cost end
    v.weapon = w
  end
  return v
end

-- A number for a button: Format.Short, except that in "per second" and "per cost" modes a rate under 10 keeps one
-- decimal (food heals 3.2 a second, and "3" would hide that; 4.2 damage per mana says more than 4).
local function short(value)
  if ns.db.button == "dps" or ns.db.button == "percost" then
    local r = math.floor(value * 10 + 0.5) / 10
    if r < 10 then return string.format("%.1f", r) end
  end
  return Format.Short(value)
end

-- The text on a button for a view from ns.Compute and a reduction from ns.Reduction (either may
-- be nil), under the current settings: main text, its colour, and the smaller reduction text
-- next to it (or nil). The options window's preview draws its sample spells through this too.
local function buttonTextOf(view, reduction)
  if ns.db.button == "off" then return nil end
  -- Amounts under half a point round to 0 and stay hidden; a rate (per second, per cost) is shown to a
  -- tenth, so it stays visible down to 0.05 (0.2 damage per energy sells a level 4 Sinister Strike's 10
  -- damage over its 45 energy).
  local minShown = (ns.db.button == "dps" or ns.db.button == "percost") and 0.05 or 0.5
  if view and view.healPercent then
    local percent = view.healPercent
    if view.duration and ns.db.button == "direct" then
      if not view.directPercent then return nil end
      percent = view.directPercent
    end
    local fallback = tostring(percent) .. "% HP"
    if view.percentSelfHeal then
      local damage, kind = Estimate.ButtonValue(view, ns.db.button)
      if kind == "damage" and damage and damage >= minShown then
        return short(damage), Format.DAMAGE_COLOR, "+" .. fallback, Format.HEAL_COLOR
      end
    end
    if view.manaPercent then
      return fallback, Format.HEAL_COLOR, tostring(view.manaPercent) .. "% mana", Format.WEAPON_COLOR, "stacked"
    end
    return fallback, Format.HEAL_COLOR
  end
  -- A drink's percentage while the mana maximum is hidden: the stated share, in mana blue.
  if view and view.manaPercent and not (view.hot or view.heal or view.healPercent) then
    if view.duration and ns.db.button == "direct" then return nil end
    return tostring(view.manaPercent) .. "% mana", Format.WEAPON_COLOR
  end
  -- Life Tap: vertical dual-label, green -HP on top, blue +mana below.
  if view and view.healthCost then
    local mainText = "-" .. Format.Short(view.healthCost) .. " HP"
    local sideText
    if view.manaGain and view.manaGain >= 0.5 then
      sideText = "+" .. Format.Short(view.manaGain) .. " mana"
    end
    -- Health Funnel: the same cost, but it goes to the pet, so it is a red cost, not a heal
    local mainColor = view.petHeal and Format.REDUCTION_COLOR or Format.HEAL_COLOR
    return mainText, mainColor, sideText, Format.WEAPON_COLOR, "stacked"
  end
  -- Food that is also a drink: the health total in green above the mana total in blue.
  if view and view.manaOverTime and view.hot and ns.db.button ~= "direct"
      and view.hot.total >= minShown and view.manaOverTime.total >= minShown then
    return short(view.hot.total), Format.HEAL_COLOR,
      short(view.manaOverTime.total), Format.WEAPON_COLOR, "stacked"
  end
  -- A potion that restores both health and mana (Rejuvenation Potion): health in green above mana in blue.
  if view and view.mana and view.heal then
    local healVal = (view.heal.min + view.heal.max) / 2
    local manaVal = (view.mana.min + view.mana.max) / 2
    if healVal >= minShown and manaVal >= minShown then
      return short(healVal), Format.HEAL_COLOR,
        short(manaVal), Format.WEAPON_COLOR, "stacked"
    end
  end
  -- Two stacked labels: damage in gold, healing in green. Only simultaneous self-heals get "+".
  if view and (view.transfer or view.percentSelfHeal
      or ((view.direct or view.dot) and (view.heal or view.hot))) then
    local value = Estimate.ButtonValue(view, ns.db.button)
    if value and value >= minShown then
      local healValue
      if ns.db.button == "direct" then
        if view.heal then healValue = (view.heal.min + view.heal.max) / 2 end
      else
        healValue = (view.hot and view.hot.total or 0) + (view.heal and (view.heal.min + view.heal.max) / 2 or 0)
      end
      local prefix = (view.transfer or view.percentSelfHeal) and "+" or ""
      local sideText = (healValue and healValue >= minShown) and (prefix .. short(healValue)) or nil
      return short(value), Format.DAMAGE_COLOR, sideText, Format.HEAL_COLOR, "stacked"
    end
  end
  if not ns.db.reduction then reduction = nil end
  local value, kind = Estimate.ButtonValue(view, ns.db.button)
  if value and value < minShown then value = nil end

  local mainText, mainColor, sideText
  local w = view and view.weapon
  if w then
    value = w.gain or w.value
    if value and value < minShown then value = nil end
  end
  if value and w then
    -- per cost a weapon ability is an efficiency (damage per point of rage or mana), not a gain to a hit
    mainText = ns.db.button == "percost" and short(value) or ((w.gain and "+" or "") .. Format.Short(value))
    mainColor = Format.WEAPON_COLOR
    if reduction then
      local perHit = ns.ReductionPerHit(reduction)
      local t = perHit and Format.ReductionText(reduction, ns.L, perHit) or Format.ReductionAmount(reduction, ns.L)
      if #t <= SIDE_MAX_CHARS then sideText = t end
    end
  elseif value then
    mainText = short(value)
    -- Mana consumables read in the established mana blue (Life Tap's +mana);
    -- healing stays green, damage stays gold.
    if kind == "heal" then mainColor = Format.HEAL_COLOR
    elseif kind == "mana" then mainColor = Format.WEAPON_COLOR
    else mainColor = Format.DAMAGE_COLOR end
    if reduction then
      -- the small red number beside the damage: per hit where the target's speed is known, else the
      -- amount alone ("-100 AP" does not fit there)
      local perHit = ns.ReductionPerHit(reduction)
      local t = perHit and Format.ReductionText(reduction, ns.L, perHit) or Format.ReductionAmount(reduction, ns.L)
      if #t <= SIDE_MAX_CHARS then sideText = t end
    end
  elseif view and view.absorb and view.absorb >= minShown then
    mainText = short(view.absorb)
    mainColor = Format.ABSORB_COLOR
  elseif view and view.finisher and view.finisherAt and not view.finisherAt.known then
    -- the combo count the client cannot say: a neutral placeholder, never a precise amount
    mainText = "?"
    mainColor = Format.NOTE_COLOR
  elseif view and view.hp5 then
    -- Demon Skin's regeneration: "+5 HP/5s", green like healing
    mainText = "+" .. Format.Short(view.hp5) .. " " .. (ns.L.HP5 or "HP/5s")
    mainColor = Format.HEAL_COLOR
  elseif reduction then
    mainText = Format.ReductionText(reduction, ns.L, ns.ReductionPerHit(reduction))
    mainColor = Format.REDUCTION_COLOR
  end
  return mainText, mainColor, sideText
end

-- Filters the view by the "Show" checkboxes, then draws it; an average of past casts (History.lua) is marked with "~".
-- cost: the spell's resource cost for the "percost" mode; isSpell: a spell without a cost shows nothing in that
-- mode (an item or consumable without a cost keeps its own amount, like in the "per second" mode).
local function buttonText(view, reduction, cost, isSpell)
  view = filterView(view)
  if ns.db.button == "dps" then
    view = dpsView(view)
  elseif ns.db.button == "percost" then
    if cost and cost > 0 then view = perCostView(view, cost)
    elseif isSpell then return nil end
  end
  local mainText, mainColor, sideText, sideColor, layout = buttonTextOf(view, reduction)
  if mainText and view and view.history then
    mainText = "~" .. mainText
    if sideText and layout == "stacked" then sideText = "~" .. sideText end
  end
  return mainText, mainColor, sideText, sideColor, layout
end
ns.ButtonText = buttonText

-- Life Tap has two full labels, not a small reduction in the opposite corner. Keep both
-- below the hotkey even at 200% size; the health cost is always above the mana gained.
local function drawStacked(button, fs, side, mainText, mainColor, sideText, sideColor, countShown)
  local h = readNumber(button, "GetHeight") or 36
  local size = math.min(fontSize(button, SIDE_SHARE), math.max(MIN_FONT, math.floor((h - 18) / 2)))
  placeMain(fs, button, countShown)
  setFont(fs, size)
  fs:SetTextColor(mainColor[1], mainColor[2], mainColor[3])
  fs:SetText(mainText)
  fitWidth(fs, button, countShown and ns.db.position == "bottom")
  fs:Show()
  if side and sideText then
    placeSide(side, button)
    setFont(side, size)
    local c = sideColor or Format.WEAPON_COLOR
    side:SetTextColor(c[1], c[2], c[3])
    side:SetText(sideText)
    fitWidth(side, button, countShown and sideAnchor() == "bottom")
    side:Show()
  else
    hide(side)
  end
end

-- Draws the text from buttonText on a button: fs is the main FontString, side the reduction's
-- (may be nil when there is no sideText). countShown: the button shows a count bottom right.
local function drawNumber(button, fs, side, mainText, mainColor, sideText, countShown, sideColor, layout)
  if not mainText then
    hide(fs)
    hide(side)
    return
  end
  if not fs then hide(side) return end -- label creation refused this refresh (see newLabel)
  if layout == "stacked" then
    drawStacked(button, fs, side, mainText, mainColor, sideText, sideColor, countShown)
    return
  end
  placeMain(fs, button, countShown)
  setFont(fs, fontSize(button, 1))
  fs:SetTextColor(mainColor[1], mainColor[2], mainColor[3])
  fs:SetText(mainText)
  fitWidth(fs, button, countShown and ns.db.position == "bottom")
  fs:Show()

  if sideText and side then
    placeSide(side, button)
    setFont(side, fontSize(button, SIDE_SHARE))
    local c = sideColor or Format.REDUCTION_COLOR
    side:SetTextColor(c[1], c[2], c[3])
    side:SetText(sideText)
    fitWidth(side, button, countShown and sideAnchor() == "bottom")
    side:Show()
  else
    hide(side)
  end
end
ns.DrawNumber = drawNumber
ns.NewLabel = newLabel

-- Spells on the bars that give no number at all, each kept once, so the player's own client
-- can say which wordings are still not read (/sdi misses). Kept in the saved variables and
-- capped; /sdi misses clear empties the list. Utility spells land here too, which is fine:
-- the list is read by a person.
local MISSES_MAX = 200
local missSeen, missCount = {}, 0

local function noteMiss(spellID, effectiveID)
  local resolved = effectiveID or (core.resolveOverride and core.resolveOverride(spellID)) or spellID
  if missSeen[resolved] or missCount >= MISSES_MAX or type(ns.db.misses) ~= "table" then return end
  local entry = parsedCache[resolved]
  -- a seal with nothing per hit shows nothing on purpose: its Judgement is on Judgement's button
  if not entry or entry.show or entry.reduction or entry.isSeal then return end
  missSeen[resolved] = true
  missCount = missCount + 1
  local build
  if type(GetBuildInfo) == "function" then
    local ok, _, b = pcall(GetBuildInfo)
    if ok and not isSecret(b) then build = b end
  end
  ns.db.misses[#ns.db.misses + 1] = { id = resolved, name = spellName(resolved), text = entry.text,
    lang = ns.DescriptionLang(), build = build, unread = entry.unread, reason = entry.reason }
end

-- /sdi dump: every spell in the player's spellbook, with the description as this client shows
-- it and what the addon reads from it, into the saved variables (db.dump). Written to disk at
-- the next logout or /reload; for testing the parser against the game's own texts rather than
-- a website's. Spells whose text has not loaded yet are asked for and counted as missing: a
-- second /sdi dump a moment later has them. /sdi dump all does the same for every rank of every
-- class ability (SpellIDs.lua), known or not, into db.dumpAll: one character gives the client's
-- texts for all nine classes. The client holds only the player's own class's spells; the rest
-- arrive over the next seconds after they are asked for, so dump all reads again every 2 seconds
-- until no more arrive (ns.DumpAll).
local function spellbookIDs()
  local ids = {}
  if C_SpellBook and type(C_SpellBook.GetNumSpellBookSkillLines) == "function" then
    local bank = (type(Enum) == "table" and type(Enum.SpellBookSpellBank) == "table" and Enum.SpellBookSpellBank.Player) or 0
    local okN, n = pcall(C_SpellBook.GetNumSpellBookSkillLines)
    n = okN and not isSecret(n) and type(n) == "number" and n or 0
    for line = 1, n do
      local ok, info = pcall(C_SpellBook.GetSpellBookSkillLineInfo, line)
      if ok and type(info) == "table" and type(info.itemIndexOffset) == "number" and type(info.numSpellBookItems) == "number" then
        for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
          local ok2, item = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
          if ok2 and type(item) == "table" and not isSecret(item.spellID) and type(item.spellID) == "number" then
            ids[#ids + 1] = item.spellID
          end
        end
      end
    end
  elseif type(GetNumSpellTabs) == "function" and type(GetSpellTabInfo) == "function" and type(GetSpellBookItemInfo) == "function" then
    local okN, tabs = pcall(GetNumSpellTabs)
    for tab = 1, (okN and type(tabs) == "number" and tabs or 0) do
      local ok, _, _, offset, count = pcall(GetSpellTabInfo, tab)
      if ok and type(offset) == "number" and type(count) == "number" then
        for i = offset + 1, offset + count do
          local ok2, kind, id = pcall(GetSpellBookItemInfo, i, "spell")
          if ok2 and kind == "SPELL" and type(id) == "number" then ids[#ids + 1] = id end
        end
      end
    end
  end
  return ids
end

local function readsAs(entry)
  local parts = { "show=" .. tostring(entry.show), "lang=" .. tostring(entry.lang) }
  for _, k in ipairs({ "parsed", "reduction", "weapon", "special", "finisher", "judgement" }) do
    if entry[k] then parts[#parts + 1] = k end
  end
  if entry.isSeal then parts[#parts + 1] = "seal" end
  if entry.isJudgement then parts[#parts + 1] = "judgement-spell" end
  if entry.proc then parts[#parts + 1] = "proc=" .. tostring(entry.proc) end
  if entry.unread then parts[#parts + 1] = entry.unread .. ":" .. tostring(entry.reason) end
  return #parts > 0 and table.concat(parts, ",") or "nothing"
end

function ns.Dump(all)
  local build
  if type(GetBuildInfo) == "function" then
    local ok, v, b = pcall(GetBuildInfo)
    if ok and not isSecret(b) then build = tostring(v) .. "." .. tostring(b) end
  end
  local lang = ns.DescriptionLang()
  local out = { build = build, lang = lang, class = core.getWeaponStats().class, spells = {}, missing = 0 }
  local ids = {}
  if all then
    for id in string.gmatch(ns.AllSpellIDs or "", "%d+") do ids[#ids + 1] = tonumber(id) end
  else
    ids = spellbookIDs()
  end
  local seen = {}
  for _, id in ipairs(ids) do
    if not seen[id] then
      seen[id] = true
      -- read here rather than through getEntry: most of these are never on a button
      local text = getDescription(id)
      if text then
        local entry = Parser.Read(text, lang, isRetail())
        out.spells[#out.spells + 1] = { id = id, name = spellName(id), text = text, reads = readsAs(entry) }
      else
        -- asked again on every pass of dump all: a request the client dropped is not remembered
        if all and C_Spell and type(C_Spell.RequestLoadSpellData) == "function" then
          pcall(C_Spell.RequestLoadSpellData, id)
        else
          requestLoad(id)
        end
        out.missing = out.missing + 1
      end
    end
  end
  if all then ns.db.dumpAll = out else ns.db.dump = out end
  return out
end

-- /sdi dump items: every item with a use effect in the bags and on the action bars, with its
-- use spell's description, its own "Use:" line and what the addon reads from them, into the
-- saved variables (db.dumpItems). The item wordings (food, drinks, potions, bandages) differ
-- from spell wordings and from one client language to the next; this is how they get reported.
function ns.DumpItems()
  local lang = ns.DescriptionLang()
  local out = { lang = lang, items = {}, missing = 0 }
  local seen = {}
  local function add(itemID)
    if isSecret(itemID) or type(itemID) ~= "number" or seen[itemID] then return end
    seen[itemID] = true
    local spellID = itemUseSpell(itemID)
    local spellText = spellID and getDescription(spellID) or nil
    local useText = itemUseText(itemID)
    if not spellID and not useText then return end -- nothing to use, or not loaded at all yet
    if not spellText and not useText then
      requestLoad(spellID)
      requestItemLoad(itemID)
      out.missing = out.missing + 1
      return
    end
    local parsed, reason = Parser.ParseItemHeal(spellText or useText, lang)
    if not parsed and spellText and useText then parsed, reason = Parser.ParseItemHeal(useText, lang) end
    local reads
    if parsed then
      local keys = {}
      for k in pairs(parsed) do keys[#keys + 1] = tostring(k) end
      table.sort(keys)
      reads = table.concat(keys, ",")
    else
      local view = ns.ComputeItem(itemID)
      if view then
        local keys = {}
        for k in pairs(view) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        reads = table.concat(keys, ",")
      else
        reads = "unread:" .. tostring(reason)
      end
    end
    local name
    if C_Item and type(C_Item.GetItemNameByID) == "function" then
      local ok, n = pcall(C_Item.GetItemNameByID, itemID)
      if ok and not isSecret(n) and type(n) == "string" then name = n end
    end
    out.items[#out.items + 1] = { id = itemID, name = name, spell = spellID, spellText = spellText,
      useText = useText, reads = reads }
  end
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local slotItem = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
  if type(numSlots) == "function" and type(slotItem) == "function" then
    for bag = 0, 4 do
      local ok, n = pcall(numSlots, bag)
      n = ok and not isSecret(n) and type(n) == "number" and n or 0
      for slot = 1, n do
        local ok2, id = pcall(slotItem, bag, slot)
        if ok2 then add(id) end
      end
    end
  end
  for slot = 1, 180 do add(ns.ItemOnSlot(slot)) end
  ns.db.dumpItems = out
  return out
end

-- /sdi dump all: a pass every 2 seconds while spells keep arriving, at most 30; stops after three
-- passes that bring nothing new (spells the client does not have never arrive). Each pass writes
-- db.dumpAll, so a /reload in between keeps what was read so far. done(list) is called once.
local dumpAllRun = 0
function ns.DumpAll(done)
  dumpAllRun = dumpAllRun + 1
  local run = dumpAllRun
  local passes, still, last = 0, 0, nil
  local function pass()
    if run ~= dumpAllRun then return end -- a newer dump all took over
    passes = passes + 1
    local list = ns.Dump(true)
    if last and list.missing >= last then still = still + 1 else still = 0 end
    last = list.missing
    local timer = C_Timer and type(C_Timer.After) == "function"
    if list.missing == 0 or still >= 3 or passes >= 30 or not timer then
      done(list)
      return
    end
    C_Timer.After(2, pass)
  end
  pass()
end

-- A Blizzard button's action slot: its action field, or, where the client keeps that out of reach, what the
-- button itself calculates (the way the gamepad bar's buttons are read). Also returns whether a secret blocked it.
local function slotOf(button)
  local raw = button.action
  local sawSecret = isSecret(raw)
  if not sawSecret and type(raw) == "number" and raw > 0 then return raw, false end
  if type(button.CalculateAction) == "function" then
    local ok, value = pcall(button.CalculateAction, button)
    if ok then
      if isSecret(value) then
        sawSecret = true
      elseif type(value) == "number" and value > 0 then
        return value, false
      end
    end
  end
  if sawSecret then return nil, true end
  return raw, false
end

-- What a LibActionButton button holds in its current state: an action slot (read like Blizzard's),
-- or a spell, macro or item of its own that has no slot. Returns slot, spellID, itemID, countShown, secret.
local function labContent(button)
  if type(button.GetAction) ~= "function" then return nil end
  local ok, kind, action = pcall(button.GetAction, button)
  if not ok then return nil end
  if isSecret(kind) or isSecret(action) then return nil, nil, nil, nil, true end
  if kind == "action" then
    if type(action) == "number" and action > 0 then return action end
  elseif kind == "spell" then
    if type(action) == "number" then return nil, action end
  elseif kind == "macro" then
    if type(action) == "number" then
      if type(GetMacroSpell) == "function" then
        local okm, id = pcall(GetMacroSpell, action)
        if okm and isSecret(id) then return nil, nil, nil, nil, true end
        if okm and type(id) == "number" then return nil, id end
      end
      if type(GetMacroItem) == "function" then
        local okm, name, link = pcall(GetMacroItem, action)
        if okm and (isSecret(name) or isSecret(link)) then return nil, nil, nil, nil, true end
        if okm then
          local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
          if not id and type(name) == "string" and name ~= "" then
            local getInst = (type(C_Item) == "table" and C_Item.GetItemInfoInstant) or GetItemInfoInstant
            if type(getInst) == "function" then
              local oki, iid = pcall(getInst, name)
              if oki and not isSecret(iid) and type(iid) == "number" and iid > 0 then id = iid end
            end
          end
          if id then
            local get = type(C_Item) == "table" and C_Item.GetItemCount or GetItemCount
            local okc, n = false, nil
            if type(get) == "function" then okc, n = pcall(get, id) end
            return nil, nil, id, okc and not isSecret(n) and type(n) == "number" and n > 1
          end
        end
      end
    end
  elseif kind == "item" then
    local id = action
    if type(id) == "string" then id = tonumber(id) or tonumber(id:match("item:(%d+)")) end
    if type(id) == "number" then
      local get = type(C_Item) == "table" and C_Item.GetItemCount or GetItemCount
      local okc, n = false, nil
      if type(get) == "function" then okc, n = pcall(get, id) end
      return nil, nil, id, okc and not isSecret(n) and type(n) == "number" and n > 1
    end
  end
  return nil
end

-- What an AutoBar button (anchor or popup) holds via its secure attributes: an item, a spell,
-- an action slot, or a macro. Returns slot, spellID, itemID, countShown, secret (matching labContent).
local abSawSecret = false

local function abReadAttr(button, key)
  if BIT.Plate and BIT.Plate.ReadAttribute then
    local v, sec = BIT.Plate.ReadAttribute(button, key)
    if sec then abSawSecret = true end
    return v
  end
  local ok, v = pcall(button.GetAttribute, button, key)
  if ok then
    if isSecret(v) then abSawSecret = true; return nil end
    return v
  end
  return nil
end

local function abCountShown(button, itemID)
  local countFS = rawget(button, "count") or rawget(button, "Count")
  if type(countFS) == "table" and type(countFS.IsShown) == "function" and type(countFS.GetText) == "function" then
    local okS, shown = pcall(countFS.IsShown, countFS)
    if okS and not isSecret(shown) and shown then
      local okT, text = pcall(countFS.GetText, countFS)
      if okT and not isSecret(text) and type(text) == "string" and text ~= "" then return true end
    end
    return false
  end
  if type(itemID) == "number" then
    local get = type(C_Item) == "table" and C_Item.GetItemCount or GetItemCount
    if type(get) == "function" then
      local okc, n = pcall(get, itemID)
      return okc and not isSecret(n) and type(n) == "number" and n > 1
    end
  end
  return false
end

local function abResolveItemID(v)
  if type(v) == "number" and v > 0 then return v end
  if type(v) == "string" and v ~= "" then
    local num = tonumber(v)
    if num and num > 0 then return num end
    local fromLink = tonumber(v:match("item:(%d+)"))
    if fromLink and fromLink > 0 then return fromLink end
    local getInst = (type(C_Item) == "table" and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(getInst) == "function" then
      local ok, id = pcall(getInst, v)
      if ok and isSecret(id) then abSawSecret = true
      elseif ok and type(id) == "number" and id > 0 then return id end
    end
  end
  return nil
end

local function abCacheSpellID(name, id)
  if abSpellIdCacheCount >= 512 then
    for k in pairs(abSpellIdCache) do abSpellIdCache[k] = nil end
    abSpellIdCacheCount = 0
  end
  abSpellIdCache[name] = id
  abSpellIdCacheCount = abSpellIdCacheCount + 1
  return id
end

local function abResolveSpellID(button, v)
  if type(v) == "number" and v > 0 then return v end
  if type(v) == "string" and v ~= "" then
    local num = tonumber(v)
    if num and num > 0 then return num end
    local cached = abSpellIdCache[v]
    if cached ~= nil then return cached or nil end
    -- Ask the client first so Classic/Forever spell names always resolve to the highest known rank.
    if type(C_Spell) == "table" then
      if type(C_Spell.GetSpellInfo) == "function" then
        local ok, info = pcall(C_Spell.GetSpellInfo, v)
        if ok and (isSecret(info) or (type(info) == "table" and isSecret(info.spellID))) then
          abSawSecret = true
        elseif ok and type(info) == "table" and type(info.spellID) == "number" and info.spellID > 0 then
          return abCacheSpellID(v, info.spellID)
        end
      end
      if type(C_Spell.GetSpellIDForSpellIdentifier) == "function" then
        local ok, id = pcall(C_Spell.GetSpellIDForSpellIdentifier, v)
        if ok and isSecret(id) then abSawSecret = true
        elseif ok and type(id) == "number" and id > 0 then return abCacheSpellID(v, id) end
      end
    end
    if type(GetSpellInfo) == "function" then
      local ok, _, _, _, _, _, _, id = pcall(GetSpellInfo, v)
      if ok and isSecret(id) then abSawSecret = true
      elseif ok and type(id) == "number" and id > 0 then return abCacheSpellID(v, id) end
    end
    local link = abReadAttr(button, "itemLink")
    if type(link) == "string" then
      local id = tonumber(link:match("spell:(%d+)"))
      if id and id > 0 then return abCacheSpellID(v, id) end
    end
    local search = _G.AutoBarSearch
    if type(search) == "table" and type(search.GetRegisteredSpellInfo) == "function" then
      local ok, info = pcall(search.GetRegisteredSpellInfo, v)
      if ok and type(info) == "table" then
        if type(info.spell_link) == "string" then
          local id = tonumber(info.spell_link:match("spell:(%d+)"))
          if id and id > 0 then return abCacheSpellID(v, id) end
        end
        if not isSecret(info.spell_id) and type(info.spell_id) == "number" and info.spell_id > 0 then
          return abCacheSpellID(v, info.spell_id)
        end
      end
    end
  end
  return nil
end

local function autoBarContent(button)
  local ab = _G.AutoBar
  if type(ab) == "table" and ab.moveButtonsMode == true then return nil end
  if type(button.GetAttribute) ~= "function" then return nil end
  abSawSecret = false
  local kind = abReadAttr(button, "type") or abReadAttr(button, "type1") or abReadAttr(button, "abSavedType")
  if type(kind) ~= "string" or kind == "" then return nil, nil, nil, nil, abSawSecret end
  -- When an AutoBar item button runs out of items in show_empty_buttons/alwaysShow mode,
  -- AutoBarButton:SetupButton clears itemId to nil without clearing type or itemLink.
  -- Fallback castSpell buttons set type="spell" with spell/itemLink and itemId=nil.
  local rawItemId = abReadAttr(button, "itemId")
  local rawGuid = abReadAttr(button, "AutoBarGUID")
  local rawMacroId = abReadAttr(button, "macroId")
  if rawItemId == nil and rawGuid == nil and rawMacroId == nil and kind ~= "action" and kind ~= "spell" then
    return nil, nil, nil, nil, abSawSecret
  end

  if kind == "item" then
    if rawItemId == nil and rawGuid == nil then return nil, nil, nil, nil, abSawSecret end
    local id = abResolveItemID(rawItemId) or abResolveItemID(abReadAttr(button, "itemLink")) or abResolveItemID(abReadAttr(button, "item") or abReadAttr(button, "item1"))
    if not id then
      local bagslot = abReadAttr(button, "item")
      if type(bagslot) == "string" then
        local bag, bagSlot = bagslot:match("^(%d+)%s+(%d+)$")
        local getContainerID = (type(C_Container) == "table" and C_Container.GetContainerItemID) or GetContainerItemID
        if bag and bagSlot and type(getContainerID) == "function" then
          local ok, cid = pcall(getContainerID, tonumber(bag), tonumber(bagSlot))
          if ok and isSecret(cid) then abSawSecret = true
          elseif ok and type(cid) == "number" and cid > 0 then id = cid end
        end
      end
    end
    if id then return nil, nil, id, abCountShown(button, id), abSawSecret end
  elseif kind == "spell" then
    local id = abResolveSpellID(button, abReadAttr(button, "spell") or abReadAttr(button, "spell1"))
    if id then return nil, id, nil, abCountShown(button, nil), abSawSecret end
  elseif kind == "action" then
    local slot = tonumber(abReadAttr(button, "action") or abReadAttr(button, "action1"))
    if slot and slot > 0 then return slot, nil, nil, nil, abSawSecret end
  elseif kind == "macro" then
    local macro = abReadAttr(button, "macro")
    if macro ~= nil then
      if type(GetMacroSpell) == "function" then
        local okm, id = pcall(GetMacroSpell, macro)
        if okm and isSecret(id) then abSawSecret = true
        elseif okm and type(id) == "number" and id > 0 then return nil, id, nil, abCountShown(button, nil), abSawSecret end
      end
      if type(GetMacroItem) == "function" then
        local okm, name, link = pcall(GetMacroItem, macro)
        if okm and (isSecret(name) or isSecret(link)) then
          abSawSecret = true
        elseif okm then
          local id = abResolveItemID(link) or abResolveItemID(name)
          if id then return nil, nil, id, abCountShown(button, id), abSawSecret end
        end
      end
    end
    local link = abReadAttr(button, "itemLink")
    if type(link) == "string" then
      local sid = tonumber(link:match("spell:(%d+)"))
      if sid and sid > 0 then return nil, sid, nil, abCountShown(button, nil), abSawSecret end
      local iid = tonumber(link:match("item:(%d+)"))
      if iid and iid > 0 then return nil, nil, iid, abCountShown(button, iid), abSawSecret end
    end
    local target = abReadAttr(button, "macro_action")
    local preferItem = false
    if type(target) ~= "string" or target == "" then
      local body = abReadAttr(button, "macrotext") or abReadAttr(button, "macroBody")
      if type(body) == "string" and body ~= "" then
        local raw = body:match("#showtooltip[ \t]+([^\r\n]+)") or body:match("#show[ \t]+([^\r\n]+)")
          or body:match("/cast[ \t]+([^\r\n]+)")
        if not raw then
          raw = body:match("/use[ \t]+([^\r\n]+)")
          if raw then preferItem = true end
        end
        if raw then
          if type(SecureCmdOptionParse) == "function" then
            local okp, parsed = pcall(SecureCmdOptionParse, raw)
            if okp and isSecret(parsed) then abSawSecret = true
            elseif okp and type(parsed) == "string" then raw = parsed end
          end
          target = raw:match("^%s*(.-)%s*$")
        end
      end
    end
    if type(target) == "string" and target ~= "" then
      if preferItem then
        local iid = abResolveItemID(target)
        if iid then return nil, nil, iid, abCountShown(button, iid), abSawSecret end
      end
      local sid = abResolveSpellID(button, target)
      if sid then return nil, sid, nil, abCountShown(button, nil), abSawSecret end
      if not preferItem then
        local iid = abResolveItemID(target)
        if iid then return nil, nil, iid, abCountShown(button, iid), abSawSecret end
      end
    end
  end
  return nil, nil, nil, nil, abSawSecret
end

function ns._actionTarget(slot)
  if isSecret(slot) then return nil, nil, true end
  if type(slot) ~= "number" or type(GetActionInfo) ~= "function" then return nil, nil, false end
  local ok, kind, id, sub = pcall(GetActionInfo, slot)
  if not ok then return nil, nil, false end
  if isSecret(kind) or isSecret(id) or isSecret(sub) then return nil, nil, true end
  if type(id) ~= "number" then return nil, nil, false end
  if kind == "spell" or (kind == "macro" and sub == "spell") then return id, nil, false end
  if kind == "item" or (kind == "macro" and sub == "item") then return nil, id, false end
  return nil, nil, false
end

-- What a collected (non-pet) button holds right now: spellID, itemID, slot, countShown, and
-- whether resolution failed because an answer itself was secret. Shared by updateButton
-- (the numbers) and _buttons.spellIDs (CastPrediction's finisher scan).
local function resolveButton(button)
  local slot, labSpell, labItem, labCount, secret
  if gamepadButtons[button] then
    local ok, value = pcall(button.CalculateAction, button)
    if ok and isSecret(value) then secret = true elseif ok then slot = value end
  elseif euiButtons[button] then
    local ok, value = pcall(button.GetAttribute, button, "action")
    if ok and isSecret(value) then secret = true elseif ok and type(value) == "number" and value > 0 then slot = value end
  elseif sourceSlots[button] then
    local ok, value = pcall(sourceSlots[button], button)
    if ok and isSecret(value) then secret = true elseif ok and type(value) == "number" and value > 0 then slot = value end
  elseif labButtons[button] then
    slot, labSpell, labItem, labCount, secret = labContent(button)
  elseif autoBarButtons[button] then
    slot, labSpell, labItem, labCount, secret = autoBarContent(button)
  else
    slot, secret = slotOf(button)
  end
  local spellID, itemID
  if labSpell or labItem then
    spellID, itemID = labSpell, labItem
  elseif not secret and slot ~= nil then
    local targetSecret
    spellID, itemID, targetSecret = ns._actionTarget(slot)
    if targetSecret then secret = true end
  end
  return spellID, itemID, slot, labCount, secret
end

local function memoFallback(button, slot)
  if type(slot) == "number" and slot > 0 then
    local sm = slotMemo[slot]
    if sm then return sm[1], sm[2], sm[3] end
    local bm = buttonMemo[button]
    if bm and (bm[4] == nil or bm[4] == slot) then return bm[1], bm[2], bm[3] end
    return nil
  end
  local bm = buttonMemo[button]
  if bm then return bm[1], bm[2], bm[3] end
end

local hiddenBarHooked = setmetatable({}, { __mode = "k" })
local function onHiddenBarShow()
  if ns.Refresh then ns.Refresh() end
end

local function hookHiddenAncestor(button)
  if type(InCombatLockdown) == "function" then
    local okC, locked = pcall(InCombatLockdown)
    if okC and locked == true then return end
  end
  local cur = button
  for _ = 1, 5 do
    if type(cur) ~= "table" then return end
    if type(cur.IsShown) == "function" then
      local okS, shown = pcall(cur.IsShown, cur)
      if okS and not isSecret(shown) and shown == false then
        if not hiddenBarHooked[cur] and type(cur.HookScript) == "function" then
          hiddenBarHooked[cur] = true
          pcall(cur.HookScript, cur, "OnShow", onHiddenBarShow)
        end
        return
      end
    end
    if type(cur.GetParent) ~= "function" then return end
    local okP, parent = pcall(cur.GetParent, cur)
    if not okP or isSecret(parent) or type(parent) ~= "table" or parent == _G.UIParent then return end
    cur = parent
  end
end

updateButton = function(button, pet)
  -- Invisible buttons (closed AutoBar popups, hidden MultiBar5..7, OverrideActionBar, hidden gamepad pages)
  -- draw nothing: skip resolving/computing until their hidden bar or button shows again.
  if type(button.IsVisible) == "function" then
    local okV, vis = pcall(button.IsVisible, button)
    if okV and not isSecret(vis) and vis == false then
      if not pet and not autoBarPopupButtons[button] then
        hookHiddenAncestor(button)
      end
      return
    end
  end
  local slot, memoCount
  local spellID, itemID
  if pet then
    spellID = petSpellOnSlot(petSlots[button])
  else
    local labCount, secret
    spellID, itemID, slot, labCount, secret = resolveButton(button)
    if spellID or itemID then
      memoCount = (labCount or hasCount(slot)) and true or false
      local bm = buttonMemo[button]
      if not bm then bm = {}; buttonMemo[button] = bm end
      bm[1], bm[2], bm[3], bm[4], bm[5] = spellID, itemID, memoCount, slot, false
      if type(slot) == "number" and slot > 0 then
        local sm = slotMemo[slot]
        if not sm then sm = {}; slotMemo[slot] = sm end
        sm[1], sm[2], sm[3] = spellID, itemID, memoCount
      end
    elseif secret then
      -- The answer was withheld: replay the matching slot or same-slot button memo (never
      -- an older slot's spell after a bar page, stance/form or override switch).
      spellID, itemID, memoCount = memoFallback(button, slot)
      local bm = buttonMemo[button]
      if bm then
        bm[5] = true
      elseif spellID or itemID then
        buttonMemo[button] = { spellID, itemID, memoCount, slot, true }
      end
    else
      buttonMemo[button] = nil -- resolved plainly to empty: nothing to keep
      if type(slot) == "number" and slot > 0 then slotMemo[slot] = nil end
    end
  end
  local mainText, mainColor, sideText, sideColor, layout
  local transientNil = false
  local isPet = pet and true or false
  if ns.db.button ~= "off" then
    local memo = ns._memoActive and (not pet)
    if spellID then
      local cached = memo and ns._btnMemoSpell[spellID]
      if cached ~= nil then
        if cached then
          mainText, mainColor, sideText, sideColor, layout = cached[1], cached[2], cached[3], cached[4], cached[5]
        end
      else
        local deferBefore = core.getDeferCount and core.getDeferCount() or 0
        local view, effectiveID = ns.ComputeOrAverage(spellID, pet)
        local deferredRead = core.getDeferCount and core.getDeferCount() > deferBefore or false
        local reduction = ns.db.reduction and ns.Reduction(spellID) or nil
        if not view and not deferredRead then noteMiss(spellID, effectiveID) end
        local cost = ns.db.button == "percost" and core.spellCost(spellID) or nil
        mainText, mainColor, sideText, sideColor, layout = buttonText(view, reduction, cost, true)
        if not mainText and deferredRead then
          transientNil = true
        elseif memo then
          ns._btnMemoSpell[spellID] = mainText and { mainText, mainColor, sideText, sideColor, layout } or false
        end
      end
    elseif itemID and not pet then
      -- SDI-ITEM-HEAL / damage items: a usable item on the bar (kind "item", or a /use macro):
      -- healing, bandages, mana, weapon poisons, or direct/DoT damage (grenades, bombs, dynamite),
      -- through the same button text as spells (damage gold, healing green, mana blue). No
      -- reduction and no miss tracking: those read spell wordings only.
      local cached = memo and ns._btnMemoItem[itemID]
      if cached ~= nil then
        if cached then
          mainText, mainColor, sideText, sideColor, layout = cached[1], cached[2], cached[3], cached[4], cached[5]
        end
      else
        local view, unreadable = ns.ComputeItem(itemID)
        mainText, mainColor, sideText, sideColor, layout = buttonText(view, nil)
        if not mainText and unreadable then
          transientNil = true
        elseif memo then
          ns._btnMemoItem[itemID] = mainText and { mainText, mainColor, sideText, sideColor, layout } or false
        end
      end
    end
  end
  local d = drawn[button]
  if not d then
    d = {}
    drawn[button] = d
  end
  if not mainText then
    if transientNil and not d.blank and d.spellID == spellID and d.itemID == itemID and d.pet == isPet then
      return -- keep last drawn value until deferred/unreadable text resolves
    end
    if d.blank then return end -- already hidden
    d.blank, d.spellID, d.itemID, d.pet = true, nil, nil, nil
    hide(labels[button])
    hide(sideLabels[button])
    return
  end
  local countShown = (not pet and memoCount) and true or false
  local width, height = readNumber(button, "GetWidth"), readNumber(button, "GetHeight")
  if not d.blank and d.main == mainText and d.color == mainColor and d.side == sideText and d.sideColor == sideColor
    and d.layout == layout and d.count == countShown and d.width == width and d.height == height
    and d.size == ns.db.size and d.position == ns.db.position and d.sidePosition == ns.db.sidePosition then
    d.spellID, d.itemID, d.pet = spellID, itemID, isPet
    return -- the labels already show this
  end
  -- Get the labels before caching this state: a label refused this refresh (protected frame in
  -- combat) must be retried next refresh, not skipped forever by the unchanged-text early-out.
  local fs = getLabel(button)
  local side = sideText and getSideLabel(button) or sideLabels[button]
  if not fs then
    drawn[button] = nil
    return
  end
  if sideText and not side then
    -- Main label is writable even though the new side label was refused in combat: update
    -- the main number (never leave an older spell's stale number up) and retry next refresh.
    drawNumber(button, fs, nil, mainText, mainColor, nil, countShown, nil, layout)
    drawn[button] = nil
    return
  end
  d.blank, d.main, d.color, d.side, d.sideColor, d.layout = false, mainText, mainColor, sideText, sideColor, layout
  d.spellID, d.itemID, d.pet = spellID, itemID, isPet
  d.count, d.width, d.height, d.size, d.position, d.sidePosition = countShown, width, height, ns.db.size, ns.db.position, ns.db.sidePosition
  drawNumber(button, fs, side, mainText, mainColor, sideText, countShown, sideColor, layout)
end

-- Immediately refreshes a single registered button (e.g. a wheel slot whose .action just changed),
-- avoiding the 100-250 ms coalescing gap so stale numbers from another page never flash.
function ns.RefreshButton(button)
  if not ns.db or not externalButtons[button] then return false end
  return pcall(updateButton, button, false)
end

-- A refresh walks every button (a hundred on a full set of bars: the character's own bars and the crossbar's pages) and took
-- 5 ms on average, 17 at worst, which is a dropped frame. It now spends at most SLICE_MS at a time and goes on in the next
-- frame from the button it stopped at. Returns true while buttons are left.
local SLICE_MS = 3
local sliceFrom = 1
local function updateAllButtons()
  local main = #buttons
  local total = main + #petButtons
  local started = clock and clock()
  local i = sliceFrom
  if i > total then i = 1 end
  while i <= total do
    if i <= main then updateButton(buttons[i], false) else updateButton(petButtons[i - main], true) end
    i = i + 1
    if started and i <= total and clock() - started >= SLICE_MS then
      sliceFrom = i
      return true
    end
  end
  sliceFrom = 1
  return false
end

-- /sdi buttons: what the number on each collected button was made from (for a bar that shows none).
function ns.DescribeButtons(out)
  local lab, autoBarCount, plainCount = 0, 0, 0
  for _, b in ipairs(buttons) do
    if labButtons[b] then lab = lab + 1
    elseif autoBarButtons[b] then autoBarCount = autoBarCount + 1
    else plainCount = plainCount + 1 end
  end
  out(string.format("%d buttons (%d Blizzard/other, %d LibActionButton, %d AutoBar), %d pet; button mode %s, position %s",
    #buttons, plainCount, lab, autoBarCount, #petButtons, tostring(ns.db.button), tostring(ns.db.position)))
  local shown = 0
  for _, b in ipairs(buttons) do
    local slot, labSpell, labItem
    if gamepadButtons[b] then
      local ok, value = pcall(b.CalculateAction, b)
      if ok and not isSecret(value) then slot = value end
    elseif euiButtons[b] then
      local ok, value = pcall(b.GetAttribute, b, "action")
      if ok and not isSecret(value) then slot = value end
    elseif sourceSlots[b] then
      local ok, value = pcall(sourceSlots[b], b)
      if ok and not isSecret(value) then slot = value end
    elseif labButtons[b] then slot, labSpell, labItem = labContent(b)
    elseif autoBarButtons[b] then slot, labSpell, labItem = autoBarContent(b)
    else slot = slotOf(b) end
    local spellID = labSpell or spellOnSlot(slot)
    local itemID = labItem or (not spellID and itemOnSlot(slot) or nil)
    local name = "?"
    if type(b.GetName) == "function" then
      local ok, n = pcall(b.GetName, b)
      if ok and not isSecret(n) and n then name = tostring(n) end
    end
    local fs = labels[b]
    if spellID or itemID or (slot and shown < 6) then
      shown = shown + 1
      local view = spellID and ns.Compute(spellID, false) or (itemID and ns.ComputeItem(itemID) or nil)
      local value, kind = Estimate.ButtonValue(view, ns.db.button)
      local raw = ""
      if slot and type(GetActionInfo) == "function" then
        local ok, kindA, idA = pcall(GetActionInfo, slot)
        if ok and not isSecret(kindA) and not isSecret(idA) then raw = tostring(kindA) .. ":" .. tostring(idA) end
      elseif itemID then
        raw = "item:" .. tostring(itemID)
      end
      local okV, btnVisible = pcall(b.IsVisible, b)
      out(string.format("%s slot=%s action=%s spell=%s value=%s label=%s%s button=%s", name, tostring(slot), raw,
        tostring(spellID), value and string.format("%.0f %s", value, tostring(kind)) or "none",
        fs and ("'" .. tostring(fs:GetText()) .. "'") or "none", (fs and fs:IsShown()) and " shown" or " hidden",
        (okV and not isSecret(btnVisible)) and (btnVisible and "visible" or "HIDDEN") or "?"))
    end
    if shown >= 14 then break end
  end
  -- Where the first number really is: font, size, alpha, rectangle and layer of the label and its button.
  for _, b in ipairs(buttons) do
    local fs = labels[b]
    if fs and fs:IsShown() then
      local function plainCall(obj, method, ...)
        local ok, a1, a2, a3, a4 = pcall(obj[method], obj, ...)
        if not ok or isSecret(a1) then return "?" end
        local parts = {}
        for _, v in ipairs({ a1, a2, a3, a4 }) do
          if v ~= nil and not isSecret(v) then
            parts[#parts + 1] = type(v) == "number" and string.format("%.1f", v) or tostring(v)
          end
        end
        return table.concat(parts, ",")
      end
      out(string.format("first label: font=%s alpha=%s effAlpha=%s visible=%s size=%sx%s layer=%s",
        plainCall(fs, "GetFont"), plainCall(fs, "GetAlpha"), plainCall(fs, "GetEffectiveAlpha"),
        plainCall(fs, "IsVisible"), plainCall(fs, "GetWidth"), plainCall(fs, "GetHeight"),
        plainCall(fs, "GetDrawLayer")))
      out(string.format("  label center=%s | button center=%s size=%sx%s level=%s strata=%s scale=%s effScale=%s",
        plainCall(fs, "GetCenter"), plainCall(b, "GetCenter"), plainCall(b, "GetWidth"), plainCall(b, "GetHeight"),
        plainCall(b, "GetFrameLevel"), plainCall(b, "GetFrameStrata"), plainCall(b, "GetScale"),
        plainCall(b, "GetEffectiveScale")))
      out(string.format("  text color=%s", plainCall(fs, "GetTextColor")))
      break
    end
  end
end

-- /sdi where: after 4 seconds, which frame the mouse is over (point at an action button first), its chain of
-- parents, and whether this module has a number on it.
function ns.DescribeMouseFrame(out)
  out("Point the mouse at the action button now; reading in 4 seconds.")
  local function read()
    local focus
    if type(GetMouseFoci) == "function" then
      local ok, foci = pcall(GetMouseFoci)
      focus = ok and type(foci) == "table" and foci[1] or nil
    elseif type(GetMouseFocus) == "function" then
      local ok, f = pcall(GetMouseFocus)
      focus = ok and f or nil
    end
    if type(focus) ~= "table" then out("No frame under the mouse.") return end
    local function nameOf(f)
      if type(f) ~= "table" or type(f.GetDebugName) ~= "function" then return "?" end
      local ok, n = pcall(f.GetDebugName, f)
      return (ok and not isSecret(n) and n) and tostring(n) or "(unnamed)"
    end
    local chain, cur = {}, focus
    for _ = 1, 5 do
      chain[#chain + 1] = nameOf(cur)
      local ok, parent = pcall(cur.GetParent, cur)
      if not ok or isSecret(parent) or type(parent) ~= "table" or parent == UIParent then break end
      cur = parent
    end
    out("mouse frame: " .. table.concat(chain, " < "))
    local found
    for _, b in ipairs(buttons) do
      local cur2 = focus
      for _ = 1, 4 do
        if cur2 == b then found = b break end
        local ok, parent = pcall(cur2.GetParent, cur2)
        if not ok or isSecret(parent) or type(parent) ~= "table" then break end
        cur2 = parent
      end
      if found then break end
    end
    if found then
      local fs = labels[found]
      out("collected button " .. nameOf(found) .. " label=" .. (fs and ("'" .. tostring(fs:GetText()) .. "'" ..
        (fs:IsShown() and " shown" or " hidden")) or "none"))
    else
      local rawAction = rawget(focus, "action")
      out("this frame is NOT one of the collected buttons: its action field is "
        .. (isSecret(rawAction) and "secret" or tostring(rawAction)))
      for _, key in ipairs({ "action", "buttonType", "CalculateAction", "GetAction" }) do
        local v = focus[key]
        local shown = isSecret(v) and "secret"
          or ((type(v) == "number" or type(v) == "string") and tostring(v) or "")
        out("  field " .. key .. " = " .. (isSecret(v) and "secret" or type(v)) .. " " .. shown)
      end
    end
  end
  if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(4, read) else read() end
end

local pending = false
-- Bars that appear later (EUI, LibActionButton bars, Forever's crossbar) are looked for again at most this often, or at
-- once when an event says the bars changed (collectDue). It used to run before every refresh: a scan of every button
-- name of every bar, the libraries and the crossbar's pages, several times a second.
local COLLECT_EVERY = 20
-- Two refreshes are at least this far apart: the events that ask for one (every aura change, every cast, every
-- power or attack power tick of the player) came in bursts, and each refresh walks every button.
local REFRESH_GAP = 0.25
local lastRun = -100
local continuing = false -- a refresh was cut into slices and has buttons left
local again = false      -- a request that came in while it was being sliced: another full refresh follows it
local deferred = false   -- a text was left unread in some slice (parse budget): read on the next refresh
local recheckPending = false
local run, requestUpdate
local function schedule(delay)
  if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(delay, run) else run() end
end
ns._barsDirty = true
ns._btnMemoSpell = {}
ns._buttonsChangedAt = 0 -- textClock() of the last collect (finisher preview re-scans after it)
ns._btnMemoItem = {}
ns._lastStats = {}
ns._lastButtonsRun = -100

function ns._statsUnchanged()
  local prev = ns._lastStats
  if not prev.ready then return false end
  local dmg = core.getBonus().damage
  for i = 2, 7 do
    if prev[i] ~= dmg[i] then return false end
  end
  if prev.heal ~= core.getBonus().heal or prev.melee ~= core.getWeaponStats().melee or prev.offhand ~= core.getWeaponStats().offhand
    or prev.meleeSpeed ~= core.getWeaponStats().meleeSpeed or prev.speedSeal ~= core.getWeaponStats().speedSeal
    or prev.offhandSpeed ~= core.getWeaponStats().offhandSpeed or prev.ranged ~= core.getWeaponStats().ranged
    or prev.rangedSpeed ~= core.getWeaponStats().rangedSpeed or prev.ap ~= core.getWeaponStats().ap
    or prev.maxHealth ~= core.getWeaponStats().maxHealth or prev.form ~= core.getWeaponStats().form
    or prev.targetSpeed ~= core.getTargetSpeed() then
    return false
  end
  if core.getWeaponStats().class == "PALADIN" and prev.seal ~= activeSeal() then return false end
  return true
end

function ns._stampStats()
  local prev = ns._lastStats
  prev.ready = true
  local dmg = core.getBonus().damage
  for i = 2, 7 do prev[i] = dmg[i] end
  prev.heal = core.getBonus().heal
  prev.melee, prev.offhand = core.getWeaponStats().melee, core.getWeaponStats().offhand
  prev.meleeSpeed, prev.speedSeal, prev.offhandSpeed = core.getWeaponStats().meleeSpeed, core.getWeaponStats().speedSeal, core.getWeaponStats().offhandSpeed
  prev.ranged, prev.rangedSpeed = core.getWeaponStats().ranged, core.getWeaponStats().rangedSpeed
  prev.ap, prev.maxHealth, prev.form = core.getWeaponStats().ap, core.getWeaponStats().maxHealth, core.getWeaponStats().form
  prev.targetSpeed = core.getTargetSpeed()
  prev.seal = core.getWeaponStats().class == "PALADIN" and activeSeal() or nil
end

run = function()
  pending = false
  lastRun = textClock()
  core.lastRun = lastRun
  local runStart = BIT.Perf and BIT.Perf.Begin()
  if core.beginSealMemo then core.beginSealMemo() end
  if not continuing then
    -- EUI and AutoBar can create additional bars/popups after login or defer them until combat ends.
    if type(EllesmereUI) == "table" or type(EABButton1) == "table"
      or type(GamepadMainActionBarFrame) == "table" or labSeen or autoBarSeen or type(_G.AutoBar) == "table" then
      if collectDue or lastRun - lastCollect >= COLLECT_EVERY then
        collectDue, lastCollect = false, lastRun
        local prevMain, prevPet = #buttons, #petButtons
        local t0 = BIT.Perf and BIT.Perf.Begin()
        collectButtons()
        if BIT.Perf then BIT.Perf.End("SpellDamageInfo.collect", t0) end
        if #buttons ~= prevMain or #petButtons ~= prevPet then ns._barsDirty = true end
      end
    end
    readBonus()
    readWeapon()
    -- Retail included: its text reads are already throttled per spell (the due-cache in
    -- getEntry), every invalidating event sets _barsDirty (combo points included, via
    -- RefreshFinishers), and the skip only throttles aura/power stat updates (<= RECHECK stale).
    local elapsed = lastRun - ns._lastButtonsRun
    if not ns._barsDirty and ns._statsUnchanged() and elapsed < RECHECK then
      if core.endSealMemo then core.endSealMemo() end
      if BIT.Perf then BIT.Perf.End("SpellDamageInfo.refresh", runStart) end
      if isRetail() and not recheckPending and C_Timer and type(C_Timer.After) == "function" then
        recheckPending = true
        C_Timer.After(math.max(0.05, RECHECK - elapsed + 0.05), function()
          recheckPending = false
          if ns._requestStatUpdate then ns._requestStatUpdate() end
        end)
      end
      return
    end
    ns._barsDirty = false
    ns._stampStats()
    ns._lastButtonsRun = lastRun
    for k in pairs(ns._btnMemoSpell) do ns._btnMemoSpell[k] = nil end
    -- buttonMemo is per button, not per spell: it must survive the run to bridge a withheld
    -- slot identity mid-fight (each button updates or clears its own entry in updateButton).
    for k in pairs(ns._btnMemoItem) do ns._btnMemoItem[k] = nil end
  end
  refreshGcd = readPlayerGcd()
  core.resetParseBudget(PARSE_BUDGET)
  ns._memoActive = true
  local t1 = BIT.Perf and BIT.Perf.Begin()
  continuing = updateAllButtons()
  if BIT.Perf then BIT.Perf.End("SpellDamageInfo.buttons", t1) end
  ns._memoActive = false
  core.clearParseBudget()
  if core.endSealMemo then core.endSealMemo() end
  if core.isParseDeferred() then deferred = true end
  if BIT.Perf then BIT.Perf.End("SpellDamageInfo.refresh", runStart) end
  if continuing then
    pending = true
    schedule(0) -- the next frame
  elseif again or deferred then
    again, deferred = false, false
    requestUpdate()
  end
end
requestUpdate = function()
  ns._barsDirty = true
  if continuing then again = true end
  if pending then return end
  pending = true
  -- A short delay lets Blizzard's own handlers set button.action after a page change first.
  schedule(math.max(0.1, REFRESH_GAP - (textClock() - lastRun)))
end
function ns._requestStatUpdate()
  if continuing then again = true end
  if pending then return end
  pending = true
  schedule(math.max(0.1, REFRESH_GAP - (textClock() - lastRun)))
end
ns.Refresh = requestUpdate

ns._buttons = {
  collect = collectButtons,
  collectPet = collectPetButtons,
  clearPet = function() dropListed(petButtons, function() return true end, petSlots) end,
  markCollectDue = function() collectDue = true end,
  stampChanged = function() ns._buttonsChangedAt = textClock() end,
  clearSlotMemo = function(slot, force)
    if type(slot) == "number" then
      slotMemo[slot] = nil
      for btn, bm in pairs(buttonMemo) do
        if bm[4] == slot then buttonMemo[btn] = nil end
      end
      return
    end
    if not force and type(InCombatLockdown) == "function" and InCombatLockdown() == true then return end
    for k in pairs(slotMemo) do slotMemo[k] = nil end
    for k in pairs(buttonMemo) do buttonMemo[k] = nil end
    if abSpellIdCacheCount > 0 then
      for k in pairs(abSpellIdCache) do abSpellIdCache[k] = nil end
      abSpellIdCacheCount = 0
    end
  end,
  spellIDs = function()
    local ids, seen, sawSecret = {}, {}, false
    local useMemo = not ns._barsDirty and (textClock() - (ns._lastButtonsRun or -100) < RECHECK)
    for _, button in ipairs(buttons) do
      local spellID
      local bm = useMemo and buttonMemo[button] or nil
      if bm then
        spellID = bm[1]
        if bm[5] then sawSecret = true end
      else
        local slot, secret
        spellID, _, slot, _, secret = resolveButton(button)
        if not spellID and secret then
          sawSecret = true
          spellID = memoFallback(button, slot)
        end
      end
      if type(spellID) == "number" and not isSecret(spellID) and not seen[spellID] then
        seen[spellID] = true
        ids[#ids + 1] = spellID
      end
    end
    return ids, sawSecret
  end,
  changedAt = function() return ns._buttonsChangedAt or 0 end,
  labLibraries = labLibraries,
  invalidateLabLibraries = invalidateLabLibraries,
  petSlots = petSlots,
  petSpellOnSlot = petSpellOnSlot,
  resetMisses = function() missSeen, missCount = {}, 0 end,
  loadMisses = function(list)
    missSeen, missCount = {}, 0
    for i = #list, 1, -1 do
      local m = list[i]
      if type(m) ~= "table" or type(m.id) ~= "number" or missSeen[m.id] then
        table.remove(list, i)
      else
        missSeen[m.id] = true
        missCount = missCount + 1
      end
    end
  end,
}
