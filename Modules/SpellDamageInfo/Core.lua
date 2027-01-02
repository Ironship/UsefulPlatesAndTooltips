-- UsefulPlatesAndTooltips module SpellDamageInfo: adapted from SpellDamageInfo/Core.lua at 8269edd.
-- Maintained directly in this module.
-- SpellDamageInfo: action button numbers, tooltip lines, settings and /sdi.
-- Copyright (c) 2026 Ironship. MIT licence, see LICENSE.
--
-- Everything here stays out of Blizzard's way: the numbers are FontStrings of our own on the
-- action buttons, tooltip lines are added through the tooltip post-call hook, and no Blizzard
-- global or function is replaced. Values the client may hand out as secret (WoW: Forever hides
-- spell power in combat) are checked with issecretvalue before any comparison or maths.

local ADDON, BIT = ...
-- Inside UsefulPlatesAndTooltips its own namespace; loaded on its own, the addon's table as before.
local ns = BIT.Module and BIT.Module("SpellDamageInfo") or BIT
local L, Parser, Estimate, Format = ns.L, ns.Parser, ns.Estimate, ns.Format

local DEFAULTS = {
  estimate = true, button = "total", tooltip = true,
  showEfficiency = true, -- tooltip line: damage/healing/absorb per point of the spell's resource cost (higher is better)
  reduction = true,     -- show by how much a debuff lowers the enemy's damage, in red
  size = 100,           -- button number size in percent of the default (SIZE_MIN..SIZE_MAX)
  position = "bottom",  -- where the number sits on the button: bottom, center or top
  sidePosition = "opposite", -- second line: opposite the number, or forced bottom / top
  skipUtilityBars = true,   -- no numbers on the stance bar or the pet bar
  interfaceLang = "auto",  -- interface language: "auto", "en", "de", "ru"
  weapon = true,        -- potential damage of weapon abilities and attack power spells, in blue
  talents = true,       -- add the percent your talents give a spell (Classic Era only; Forever's and Retail's descriptions already include them)
  -- which kinds of number the buttons show (weapon and reduction above are two more); all on by default
  showDamage = true,    -- the damage of one cast (what the spell is predicted to do)
  showDot = true,       -- damage over time
  showHeal = true,      -- healing
  showHot = true,       -- healing over time
  showMana = true,      -- mana a consumable or Life Tap gives
  showAbsorb = true,    -- the shield a spell puts up
  useHistory = true,    -- a spell the parser cannot read shows the average of your last 100 casts of it (History.lua)
}
-- The kinds of number that can be switched off (filterView), and every on/off setting (validSetting, loadSettings).
local SHOW_KEYS = { "showDamage", "showDot", "showHeal", "showHot", "showMana", "showAbsorb" }
local BOOLEAN_KEYS = { estimate = true, tooltip = true, showEfficiency = true, reduction = true, weapon = true,
  talents = true, useHistory = true, skipUtilityBars = true, showDamage = true, showDot = true, showHeal = true,
  showHot = true, showMana = true, showAbsorb = true }
local BUTTON_MODES = { total = true, direct = true, dps = true, percost = true, off = true }
local POSITIONS = { bottom = true, center = true, top = true }
local SIDE_POSITIONS = { opposite = true, bottom = true, top = true }
local SIZE_MIN, SIZE_MAX = 50, 200

local db = {}
for k, v in pairs(DEFAULTS) do db[k] = v end
ns.db = db

local isSecret = BIT.IsSecret or function(v) return type(issecretvalue) == "function" and issecretvalue(v) or false end

local function say(msg)
  if BIT and BIT.SayModule then
    BIT.SayModule("SpellDamageInfo", msg, "66ccff")
  elseif DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffSpellDamageInfo|r: " .. tostring(msg))
  end
end

---------------------------------------------------------------------------------------------
-- Spell data
---------------------------------------------------------------------------------------------

-- [spellID] = { parsed = table or false, reduction = table or false, weapon = table or false,
--               text = the description }
local parsedCache = {}
local overrideMemo = {} -- [base spellID] = the last readable override, while the client withholds it
local sealCast = { id = nil, at = 0, duration = 0, isSeal = {}, memoActive = false, memoId = 0, checkedAt = nil, cachedId = nil }

local function resolveOverride(spellID)
  if isSecret(spellID) or type(spellID) ~= "number" then return nil end
  if ns.IsRetail and ns.IsRetail() and C_Spell and type(C_Spell.GetOverrideSpell) == "function" then
    local ok, override = pcall(C_Spell.GetOverrideSpell, spellID)
    if ok and not isSecret(override) then
      if type(override) == "number" and override > 0 then
        overrideMemo[spellID] = override
        return override
      end
      -- A readable "no override" (0 or nil) forgets an old one (e.g. after a talent/form change).
      overrideMemo[spellID] = nil
    elseif overrideMemo[spellID] then
      -- Withheld now (failed or secret answer): fall through with the last readable override
      -- (or the base id) and its cache instead of blanking a spell whose entry we hold.
      return overrideMemo[spellID]
    end
  end
  return spellID
end

local function clearCache()
  for _, entry in pairs(parsedCache) do entry.due = 0 end
  for k in pairs(overrideMemo) do overrideMemo[k] = nil end
  for k in pairs(sealCast.isSeal) do sealCast.isSeal[k] = nil end
  sealCast.checkedAt = nil
  if ns._core and ns._core.itemViewMemo then
    for k in pairs(ns._core.itemViewMemo) do ns._core.itemViewMemo[k] = nil end
    ns._core.itemViewCount = 0
  end
  if ns._core and ns._core.itemTextMemo then
    for k in pairs(ns._core.itemTextMemo) do ns._core.itemTextMemo[k] = nil end
    ns._core.itemTextCount = 0
  end
  if ns._clearConsumables then ns._clearConsumables() end
  if ns._buttons and ns._buttons.clearSlotMemo then ns._buttons.clearSlotMemo() end
end

local function getDescription(spellID)
  local fn = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
  if type(fn) ~= "function" then return nil end
  local ok, text = pcall(fn, spellID)
  if not ok or isSecret(text) or type(text) ~= "string" or text == "" then return nil end
  return text
end

local loadRequested = {} -- [spellID] = true once the client was asked to load the spell's text

local function requestLoad(spellID)
  if loadRequested[spellID] then return end
  loadRequested[spellID] = true
  if C_Spell and type(C_Spell.RequestLoadSpellData) == "function" then
    pcall(C_Spell.RequestLoadSpellData, spellID)
  elseif type(RequestLoadSpellData) == "function" then
    -- the same request under its older name, on clients without the C_Spell table
    pcall(RequestLoadSpellData, spellID)
  end
end

local itemLoadRequested = {} -- [itemID] = true once the client was asked for the item's data

-- An item's data can arrive after its button was drawn (GetItemSpell answers nothing at
-- all until it does), so the item is asked for once and the bars are painted again when
-- it lands (GET_ITEM_INFO_RECEIVED / ITEM_DATA_LOAD_RESULT). The spelling is the
-- documented C_Item.RequestLoadItemDataByID, the one HunterRangeFinder already uses;
-- the older clients load an item's data simply by being asked for it.
local function requestItemLoad(itemID)
  if itemLoadRequested[itemID] then return end
  itemLoadRequested[itemID] = true
  if C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then
    pcall(C_Item.RequestLoadItemDataByID, itemID)
  elseif type(GetItemInfo) == "function" then
    pcall(GetItemInfo, itemID)
  elseif C_Item and type(C_Item.GetItemInfo) == "function" then
    pcall(C_Item.GetItemInfo, itemID)
  end
end

-- A spell's parsed description, read again when its text has changed, looked at about every
-- RECHECK seconds a spell (between half of it and one and a half times, see nextCheck). A text can change with no event saying so: after Resurrection Sickness only a
-- /reload brought the numbers back, and the one thing a /reload renews that nothing else did is this
-- cache. (That the sickness is in the text is not proven: no sick description has been read.) A text
-- that cannot be read now leaves the last one in use.
local RECHECK = 10
-- A refresh of the bars spends at most PARSE_BUDGET milliseconds on reading texts (each read costs about a
-- millisecond: on Retail a buff can change every one at once, and after a talent change or a loading screen the
-- cache is empty and every button's spell needs its first reading). A text over budget keeps its last reading, a spell
-- never read yet shows nothing for the moment, and the next refresh goes on from there. This used to count only the
-- changed texts of spells already read, ten a refresh, so a cleared cache was read in one go: a hitch of tens of
-- milliseconds. parseBudget is nil outside a refresh, so a tooltip is never held back.
local PARSE_BUDGET = 4
local clock = type(debugprofilestop) == "function" and debugprofilestop or nil -- without it a read counts as a millisecond
local parseBudget, parseDeferred = nil, false
local function textClock()
  local ok, t = pcall(GetTime)
  return ok and type(t) == "number" and t or 0
end
-- When a spell's text is looked at next, as the cache keeps it (entry.due). The due times lie on a grid of RECHECK
-- seconds, shifted by a share (0 to 1) that depends on the spell, and are at least half a RECHECK away: so the spells of
-- a bar come due in different refreshes however the refreshes fall (they were all stamped alike and came due together,
-- every RECHECK seconds the descriptions of the whole bar were asked for in one refresh). After a long pause every
-- text is overdue at once, once; the grid spreads them out again.
local function nextCheck(spellID)
  local phase = RECHECK * ((spellID % 20) / 20)
  local k = math.ceil((textClock() + RECHECK * 0.5 - phase) / RECHECK)
  return k * RECHECK + phase
end
-- Attacks whose description names no number because the hit is the weapon's own: Attack (the melee swing), Auto Shot, Shoot
-- with a wand / bow / gun / crossbow, Throw. Read as "100% of the weapon hit", from the character sheet like every weapon
-- ability (the ranged ones from the ranged slot, the wand and thrown weapons included). The ids are Forever's own
-- (DB2 SpellName, build 1.60.1): Attack 6603 and 88163, Auto Shot 75 and 413446, Shoot (wand) 5019, Shoot Bow 2480, Shoot Gun
-- 7918, Shoot Crossbow 7919, Throw 2764.
local function plainWeaponAttack(ranged)
  return { show = "weapon", healing = {}, weapon = { kind = "weapon", pct = 100, bonus = 0, ranged = ranged or nil } }
end
local PLAIN_WEAPON_ATTACKS = {
  [6603] = plainWeaponAttack(), [88163] = plainWeaponAttack(),
  [75] = plainWeaponAttack(true), [413446] = plainWeaponAttack(true), [5019] = plainWeaponAttack(true),
  [2480] = plainWeaponAttack(true), [7918] = plainWeaponAttack(true), [7919] = plainWeaponAttack(true),
  [2764] = plainWeaponAttack(true),
}

local function getEntry(spellID)
  if isSecret(spellID) or type(spellID) ~= "number" then return nil end
  if PLAIN_WEAPON_ATTACKS[spellID] then return PLAIN_WEAPON_ATTACKS[spellID], spellID end
  spellID = resolveOverride(spellID)
  if not spellID then return nil end
  if PLAIN_WEAPON_ATTACKS[spellID] then return PLAIN_WEAPON_ATTACKS[spellID], spellID end
  local entry = parsedCache[spellID]
  if entry and entry.due and entry.due > 0 and textClock() < entry.due then return entry, spellID end
  -- over budget: nothing is looked at until the next refresh (a text is not even asked for)
  if parseBudget and parseBudget <= 0 then
    parseDeferred = true
    if not entry and ns._core then ns._core.parseDeferCount = (ns._core.parseDeferCount or 0) + 1 end
    return entry, spellID
  end
  local t0 = BIT.Perf and BIT.Perf.Begin()
  local text = getDescription(spellID)
  if BIT.Perf then BIT.Perf.End("SpellDamageInfo.description", t0) end
  if entry and (text == nil or text == entry.text) then
    entry.due = nextCheck(spellID)
    return entry, spellID
  end
  if not text then -- not loaded yet; SPELL_TEXT_UPDATE will ask again
    requestLoad(spellID)
    if ns._core then ns._core.parseDeferCount = (ns._core.parseDeferCount or 0) + 1 end
    return nil
  end
  -- Parser.Read runs every reader and decides what is shown; see there.
  local started = parseBudget and clock and clock()
  local t1 = BIT.Perf and BIT.Perf.Begin()
  entry = Parser.Read(text, ns.DescriptionLang(), ns.IsRetail and ns.IsRetail())
  if BIT.Perf then BIT.Perf.End("SpellDamageInfo.parse", t1) end
  if parseBudget then parseBudget = parseBudget - (started and (clock() - started) or 1) end
  entry.text = text
  entry.due = nextCheck(spellID)
  parsedCache[spellID] = entry
  return entry, spellID
end

local function getParsed(spellID)
  local entry = getEntry(spellID)
  return entry and entry.parsed or nil
end

-- Cast time in seconds, or nil when the client does not say.
local function getCastTime(spellID)
  if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
    local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
    if ok and not isSecret(info) and type(info) == "table" then
      local ms = info.castTime
      if not isSecret(ms) and type(ms) == "number" then return ms / 1000 end
    end
  end
  if type(GetSpellInfo) == "function" then
    local ok, _, _, _, ms = pcall(GetSpellInfo, spellID)
    if ok and not isSecret(ms) and type(ms) == "number" then return ms / 1000 end
  end
  return nil
end

-- The spell's resource cost (Core/Init.lua's BIT.SpellCost, shared with CastPrediction's per-cost label).
local function spellCost(spellID)
  if type(BIT.SpellCost) == "function" then return BIT.SpellCost(resolveOverride(spellID) or spellID) end
end
ns.SpellCost = spellCost

-- Retail's descriptions already hold the player's spell power and attack power in their
-- numbers, so there the estimate and the weapon arithmetic would count them twice. The
-- client test itself is BIT.IsRetail in Core/Init.lua (loaded first); this only forwards.
local isRetail = BIT.IsRetail or function() return false end
ns.IsRetail = isRetail

-- The player's combo points, as the client says: a count within its resource cap and true,
-- or nil and false when the client cannot say (no API, a failed call, a secret value, or a
-- invalid count: NaN, infinite, negative, fractional). Classic/Forever keep 0..5 points on
-- the target: GetComboPoints("player", "target") is the authority, whatever the player's own
-- UnitPowerMax says (a zero combo bar must not gate the read, and no target GUID is looked at).
-- Retail keeps it on the player: UnitPower("player", combo points), and the target's
-- GetComboPoints is never asked there. The raw value is guarded with issecretvalue before any
-- comparison, arithmetic, formatting or use as a table key.
local COMBO_POWER_TYPE = (Enum and Enum.PowerType and Enum.PowerType.ComboPoints) or 4
-- The UNIT_POWER_UPDATE / UNIT_POWER_FREQUENT events hand the powerType over as a cstring,
-- and the combo resource's token is "COMBO_POINTS" (pinned UnitDocumentation.lua payload
-- tables; CombatText.lua compares data == "COMBO_POINTS"). COMBO_POWER_TYPE above is the
-- numeric Enum.PowerType.ComboPoints that the UnitPower API itself takes -- never the shape
-- an event payload arrives in.
local COMBO_EVENT_TOKEN = "COMBO_POINTS"

-- What the game's own combo point display shows: the count for a client that hands insecure code a secret one.
-- Forever's API documentation marks GetComboPoints SecretWhenUnitPowerRestricted, and ResourceDing saw it answer
-- with a secret during a fight (2026-09-19); a finisher's number needs exactly the count of a fight. The display is
-- drawn by secure code that may read the count, and what it keeps is plain state: Forever's ComboFrame (the
-- Camelot Blizzard_UnitFrame, since build 70291) holds RogueComboPointTemplate frames in ComboFrame.ComboPoints,
-- RogueComboPointMixin:Update stores isFull on each, and the frame hides itself at zero (ComboFrameMixin:Update).
-- Returns the number of lit points (0 while the frame is hidden), or nil when the display cannot be read: no
-- ComboFrame of that shape (a unit frame addon may have replaced it) or a value that is secret. Never a guess.
-- A field on ns: the main chunk of this file is close to Lua's limit of 200 local variables.
function ns.DisplayedComboPoints()
  local frame = _G and _G.ComboFrame
  if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return nil end
  local points = frame.ComboPoints
  if type(points) ~= "table" or #points == 0 then return nil end
  -- A unit frame addon that took the frame over has stopped its events (and may keep it hidden): what it holds is
  -- then not what the target has, and a hidden frame must not read as zero. It listens to this one from OnLoad on.
  if type(frame.IsEventRegistered) == "function" then
    local okEvent, listening = pcall(frame.IsEventRegistered, frame, "PLAYER_TARGET_CHANGED")
    if okEvent and not isSecret(listening) and listening == false then return nil end
  end
  local okShown, shown = pcall(frame.IsShown, frame)
  if not okShown or isSecret(shown) or type(shown) ~= "boolean" then return nil end
  if not shown then return 0 end
  local count = 0
  for index = 1, #points do
    local point = points[index]
    if type(point) ~= "table" or type(point.IsShown) ~= "function" then return nil end
    local okVisible, visible = pcall(point.IsShown, point)
    if not okVisible or isSecret(visible) then return nil end
    -- a point the frame does not draw (past the resource's maximum) is not lit, whatever it last held
    if visible == true then
      local lit = ns.ComboPointLit(point)
      if lit == nil then return nil end
      if lit then count = count + 1 end
    end
  end
  return count
end

-- Is this combo point frame lit? isFull is the answer when it is plain (nil: never drawn yet). It is itself a
-- secret if the client carries the secrecy through the comparison that set it, and then the point's own drawing is
-- the answer, plain state as ResourceDing found the classic frame's highlight alpha to be: a full point shows its
-- BGActive background (the RogueComboPointTemplate animations fade it to alpha 1, an empty point's to 0).
-- true, false, or nil when neither can be read.
function ns.ComboPointLit(point)
  local full = point.isFull
  if not isSecret(full) then
    if full == nil then return false end
    if type(full) == "boolean" then return full end
    return nil
  end
  local background = point.BGActive
  if type(background) ~= "table" or type(background.GetAlpha) ~= "function" then return nil end
  local ok, alpha = pcall(background.GetAlpha, background)
  if not ok or isSecret(alpha) or type(alpha) ~= "number" then return nil end
  return alpha > 0.5
end

-- The count, whether it is known, and where it came from ("display" when GetComboPoints would not say).
local function comboPoints()
  local raw, maximum, source = nil, 5, nil
  if isRetail() then
    if type(UnitPower) ~= "function" then return nil, false end
    local ok, value = pcall(UnitPower, "player", COMBO_POWER_TYPE)
    if not ok then return nil, false end
    raw = value
    if type(UnitPowerMax) ~= "function" then return nil, false end
    local okMax, cap = pcall(UnitPowerMax, "player", COMBO_POWER_TYPE)
    if not okMax or isSecret(cap) or type(cap) ~= "number"
        or cap ~= cap or cap <= 0 or cap == math.huge or cap % 1 ~= 0 then return nil, false end
    maximum = cap
  else
    -- Forever keeps the points on the target. A call that fails, or answers with a secret as it does in a fight,
    -- is not the end of it: the game's own display shows the same count (ns.DisplayedComboPoints).
    local ok, value = false, nil
    if type(GetComboPoints) == "function" then ok, value = pcall(GetComboPoints, "player", "target") end
    if ok and not isSecret(value) and type(value) == "number" then
      raw = value
    else
      raw, source = ns.DisplayedComboPoints(), "display"
      if raw == nil then return nil, false end
    end
  end
  if isSecret(raw) or type(raw) ~= "number" then return nil, false end
  if raw ~= raw or raw < 0 or raw > maximum or raw % 1 ~= 0 then return nil, false end
  return raw, true, source
end

-- For /sdi combo: what this client says about the combo points, and which source the numbers use.
function ns.DescribeCombo(say)
  local function show(v)
    if isSecret(v) then return "secret" end
    return tostring(v)
  end
  local ok, value = false, nil
  if type(GetComboPoints) == "function" then ok, value = pcall(GetComboPoints, "player", "target") end
  say("GetComboPoints(player, target): " .. (ok and show(value) or "not available"))
  local displayed = ns.DisplayedComboPoints()
  say("combo display (ComboFrame): " .. (displayed ~= nil and tostring(displayed) or "cannot be read"))
  local n, known, source = comboPoints()
  say("finishers use: " .. (known and (tostring(n) .. " from " .. (source or "GetComboPoints")) or "unknown (a ? on the button)"))
end

-- Which client's spell tables SpellCoefficients.lua holds for this one: "forever" (1.60),
-- "era" (1.15), or nil for any other client.
local function coefficientClient()
  if ns._coefFn == GetBuildInfo and ns._coefClient ~= nil then return ns._coefClient or nil end
  if type(GetBuildInfo) ~= "function" then return nil end
  local ok, version = pcall(GetBuildInfo)
  if not ok or isSecret(version) or type(version) ~= "string" then return nil end
  local major, minor = version:match("^(%d+)%.(%d+)")
  ns._coefFn = GetBuildInfo
  if tonumber(major) ~= 1 then
    ns._coefClient = false
    return nil
  end
  ns._coefClient = (tonumber(minor) >= 60) and "forever" or "era"
  return ns._coefClient
end

local function isForever()
  if type(BIT.IsForever) == "function" then return BIT.IsForever() end
  return coefficientClient() == "forever"
end

-- Retail's AND WoW: Forever 1.60's spell descriptions already bake in the player's spell/heal
-- power (and the level-gap downranking of it) and the talents that raise the spell. Measured on
-- Forever build 1.60.1: Renew r8 1225 = (510 base + 473 BH) x 1.10 x 1.10 x 1.03, dropping to 974
-- when 201 BH of gear comes off; PW: Shield 852 -> 832 (10% share); Greater Heal and Smite move by
-- their SP share too. Adding SP or talents again counted them twice (1225 -> 2089), so on both
-- clients the description's own numbers stand as written.
local function descriptionHasStats()
  if type(BIT.DescriptionHasStats) == "function" then return BIT.DescriptionHasStats() end
  return isRetail() or isForever()
end
ns.IsForever = isForever
ns.DescriptionHasStats = descriptionHasStats

-- The spell's entry in SpellCoefficients for the running client: a table of shares, false (a
-- totem or trap, whose own spell the tables do not name), or nil when the tables have nothing.
local function spellCoefficients(spellID)
  local all, client = ns.SpellCoefficients, coefficientClient()
  if type(all) ~= "table" or not client or type(spellID) ~= "number" then return nil end
  local byID = all[client]
  if type(byID) ~= "table" then return nil end
  return byID[spellID]
end
ns.SpellCoefficientsFor = spellCoefficients

-- The swing time of the form a shapeshift spell turns into (Cat Form 1.0 sec), or nil.
local function formSpeed(spellID)
  local all, client = ns.FormSpeeds, coefficientClient()
  if type(all) ~= "table" or not client or type(all[client]) ~= "table" then return nil end
  return all[client][spellID]
end

-- Last readable spell power by school index (2..7) and for healing. In combat the client may
-- return secret values; then the last value read out of combat stays in use.
local bonus = { damage = {}, heal = nil, level = nil, levelPin = nil }

local function readPlayerLevel()
  if type(UnitLevel) == "function" then
    local ok, v = pcall(UnitLevel, "player")
    if ok and not isSecret(v) and type(v) == "number" and v > 0 and v == v and v < math.huge then
      if bonus.levelPin then
        if v >= bonus.levelPin then
          bonus.levelPin = nil
          bonus.level = v
        else
          bonus.level = bonus.levelPin
        end
      else
        bonus.level = v
      end
    end
  end
  return bonus.level
end

-- WoW: Forever's level-gap downranking share for spell/healing power (1 on Classic Era / Retail).
function ns.DownrankShareFor(spellID)
  if coefficientClient() ~= "forever" or type(spellID) ~= "number" then return 1 end
  local levels = ns.SpellLevels and ns.SpellLevels.forever
  local spellLevel = levels and levels[spellID]
  if not spellLevel then return 1 end
  return Estimate.DownrankShare(spellLevel, readPlayerLevel())
end

local function readHealingBonus()
  if type(GetSpellBonusHealing) == "function" then
    local ok, v = pcall(GetSpellBonusHealing)
    if ok and not isSecret(v) and type(v) == "number" then bonus.heal = v end
  end
end
ns.RefreshHealingBonus = readHealingBonus
function ns.HealingBonus()
  readHealingBonus()
  return bonus.heal or 0
end

local function readBonus()
  if type(GetSpellBonusDamage) == "function" then
    for i = 2, 7 do
      local ok, v = pcall(GetSpellBonusDamage, i)
      if ok and not isSecret(v) and type(v) == "number" then bonus.damage[i] = v end
    end
  end
  readHealingBonus()
  readPlayerLevel()
end

-- The player's weapons and the stats the weapon abilities need, as the client reports them:
-- the average hit (the character sheet's damage, which already holds attack power and form) and
-- the time between swings for the main hand, the off hand and the ranged weapon, attack power,
-- maximum health, class and form. WoW: Forever hides attack power in combat and these come from
-- it, so in combat the last numbers read out of combat stay in use.
local weaponStats = {}

local function number(v) return not isSecret(v) and type(v) == "number" and v or nil end

local function readWeapon()
  if not weaponStats.class and type(UnitClass) == "function" then
    local ok, _, file = pcall(UnitClass, "player")
    if ok and not isSecret(file) and type(file) == "string" then weaponStats.class = file end
  end
  if type(UnitDamage) == "function" then
    local ok, lo, hi, olo, ohi = pcall(UnitDamage, "player")
    if ok then
      lo, hi, olo, ohi = number(lo), number(hi), number(olo), number(ohi)
      if lo and hi and hi > 0 then weaponStats.melee = (lo + hi) / 2 end
      -- a single weapon reports its off hand as nothing, or 0
      if olo and ohi then weaponStats.offhand = (ohi > 0) and (olo + ohi) / 2 or nil end
    end
  end
  if type(UnitAttackSpeed) == "function" then
    local ok, speed, off = pcall(UnitAttackSpeed, "player")
    if ok then
      local offSecret = isSecret(off)
      speed = number(speed)
      if speed and speed > 0 then
        weaponStats.meleeSpeed = speed
        -- the seal up while the speed was read: Seal of the Crusader's faster attacks are in it
        if weaponStats.class == nil or weaponStats.class == "PALADIN" then
          weaponStats.speedSeal = ns.ActiveSeal and ns.ActiveSeal() or nil
        else
          weaponStats.speedSeal = nil
        end
      end
      off = number(off)
      if not offSecret then weaponStats.offhandSpeed = (off and off > 0) and off or nil end
    end
  end
  if type(UnitRangedDamage) == "function" then
    local ok, speed, lo, hi = pcall(UnitRangedDamage, "player")
    if ok then
      speed, lo, hi = number(speed), number(lo), number(hi)
      if speed and lo and hi then
        if speed > 0 and hi > 0 then
          weaponStats.ranged, weaponStats.rangedSpeed = (lo + hi) / 2, speed
        else
          weaponStats.ranged, weaponStats.rangedSpeed = nil, nil
        end
      end
    end
  end
  if type(UnitAttackPower) == "function" then
    local ok, base, pos, neg = pcall(UnitAttackPower, "player")
    if ok then
      base, pos, neg = number(base), number(pos), number(neg)
      if base and pos and neg then weaponStats.ap = base + pos + neg end
    end
  end
  if type(UnitHealthMax) == "function" then
    local ok, v = pcall(UnitHealthMax, "player")
    v = ok and number(v) or nil
    if v and v > 0 then weaponStats.maxHealth = v end
  end
  if type(GetShapeshiftFormID) == "function" then
    local ok, form = pcall(GetShapeshiftFormID)
    if ok and not isSecret(form) then weaponStats.form = (type(form) == "number") and form or nil end
  end
end

-- The main hand's average weapon damage without attack power (the sheet's average minus AP / 14 x speed), or nil.
-- Deep Wounds (DoTInfo/ProcDots.lua) pays a share of it. Out of combat reads only: in combat the last ones stay.
function ns.MainHandAverage()
  local avg, speed, ap = weaponStats.melee, weaponStats.meleeSpeed, weaponStats.ap
  if not avg then return nil end
  if speed and ap then avg = avg - ap / 14 * speed end
  return avg > 0 and avg or nil
end

-- The average hit of the player's best weapon attack (melee swing, or wand / bow / gun shot), as the character
-- sheet reports it (attack power included), or nil. DoTInfo's "next hit kills" check adds it to the DoTs' damage.
function ns.SwingAverage()
  local best = math.max(weaponStats.melee or 0, weaponStats.ranged or 0)
  return best > 0 and best or nil
end

-- Whether SwingAverage's best hit is a ranged one (DoTInfo's weapon icon takes the picture of Auto Shot or Shoot then).
function ns.SwingIsRanged()
  return (weaponStats.ranged or 0) > (weaponStats.melee or 0)
end

-- The target's attack speed, for what a lower attack power takes off each of its hits: Classic's
-- rule, 14 attack power are 1 damage for each second of weapon speed (the rule WeaponView uses for
-- the player's own weapon). UnitAttackSpeed can be secret in combat (SecretWhenUnitStatsRestricted):
-- then the speed read before for the same unit, by its GUID when that is not secret too, or none, and
-- the reduction stays in attack power ("-50 AP").
local AP_PER_DPS = 14
local SPEEDS_KEPT = 500 -- GUIDs remembered; past that the list starts again
local targetSpeed
local speedByGUID, speedCount = {}, 0

local function readTargetSpeed()
  targetSpeed = nil
  if type(UnitExists) ~= "function" or type(UnitAttackSpeed) ~= "function" then return end
  local ok, exists = pcall(UnitExists, "target")
  if not ok or isSecret(exists) or not exists then return end
  if type(UnitCanAttack) == "function" then
    local okA, can = pcall(UnitCanAttack, "player", "target")
    if okA and not isSecret(can) and not can then return end -- a friend: no hits to take off
  end
  local guid
  if type(UnitGUID) == "function" then
    local okG, g = pcall(UnitGUID, "target")
    if okG and not isSecret(g) and type(g) == "string" then guid = g end
  end
  local okS, speed = pcall(UnitAttackSpeed, "target")
  speed = okS and number(speed) or nil
  if speed and speed > 0 then
    targetSpeed = speed
    if guid then
      if not speedByGUID[guid] then
        if speedCount >= SPEEDS_KEPT then speedByGUID, speedCount = {}, 0 end
        speedCount = speedCount + 1
      end
      speedByGUID[guid] = speed
    end
  elseif guid then
    targetSpeed = speedByGUID[guid]
  end
end
ns.ReadTargetSpeed = readTargetSpeed
function ns.TargetSpeed() return targetSpeed end

-- What a reduction of attack power takes off each hit of the target, or nil: no target speed, a
-- percentage, or a reduction of damage (per hit already).
function ns.ReductionPerHit(r)
  if isRetail() then return nil end -- 14 AP per DPS is a Classic rule
  if type(r) ~= "table" or r.stat ~= "attackpower" or r.percent or not targetSpeed then return nil end
  local v = r.amount * targetSpeed / AP_PER_DPS
  return v >= 0.5 and v or nil
end

-- Attack power a point of strength or agility gives, by class (Classic's rules). Agility gives
-- melee attack power only to rogues and hunters, and to a druid in Cat Form (form 1).
local STR_AP = { WARRIOR = 2, PALADIN = 2, SHAMAN = 2, DRUID = 2 }
local AGI_AP = { ROGUE = 1, HUNTER = 1 }
local CAT_FORM = 1

local function statToAP(stat, stats)
  if stat == "str" then return STR_AP[stats.class or ""] or 1 end
  if AGI_AP[stats.class or ""] then return 1 end
  if stats.class == "DRUID" and stats.form == CAT_FORM then return 1 end
  return 0
end

-- What a result of Parser.ParseWeapon is worth per hit with the weapon in stats: a hit
-- ({ value, ... }) or a gain added to every hit ({ gain, ... }), or nil while a number it needs
-- is not known. Classic's rule: 14 attack power add 1 damage for each second of weapon speed.
-- Two things make it an estimate, and the tooltip says so: the speed is the one the client
-- reports, which haste shortens, and instant attacks count attack power at a normalised weapon
-- speed rather than the real one; either moves the number by a few percent. Cat Form's
-- "plus Agility" is left out of the gain and named in the tooltip. formSpeed: the swing time of
-- the form the spell shifts into (Cat or Bear Form), which its attack power counts in whatever
-- form the player is in now. sealUp: the speed was read with this seal up, so its faster attacks
-- are already in it.
function ns.WeaponView(w, stats, formSpeed, sealUp)
  if type(w) ~= "table" or type(stats) ~= "table" then return nil end
  local hit, speed
  if w.ranged then
    hit, speed = stats.ranged, stats.rangedSpeed
  elseif w.offhand then
    hit, speed = stats.offhand, stats.offhandSpeed
  else
    hit, speed = stats.melee, stats.meleeSpeed
  end
  if w.kind == "ap" then
    if formSpeed then speed = formSpeed end
    if not speed then return nil end
    -- Seal of the Crusader: its hits come 40% faster, so each counts the attack power over a
    -- shorter swing; the client's speed has that in it already while the seal is up
    if w.faster and not sealUp then speed = speed / (1 + w.faster / 100) end
    return { gain = w.amount / 14 * speed, amount = w.amount, speed = speed, ranged = w.ranged, plusAgility = w.plusAgility,
      faster = w.faster }
  end
  if w.kind == "stat" then
    local factor = statToAP(w.stat, stats)
    if not speed or factor == 0 then return nil end
    return { gain = w.amount * factor / 14 * speed, stat = w.stat, amount = w.amount, factor = factor, speed = speed }
  end
  if w.kind == "perhit" then
    -- Where slower weapons do more per swing, a hit gains in proportion to the weapon's speed (a
    -- 4.0 sec weapon twice what a 2.0 sec one does, the Seal of Righteousness page says). The
    -- client's own text puts the range at base / 87 (or / 77) to base / 25, i.e. base x speed / 100
    -- from about 1.15 (1.3) sec to 4.0 sec, so the top of the range is the 4.0 sec weapon's.
    if w.bySpeed and stats.meleeSpeed then
      local gain = w.max * stats.meleeSpeed / 4
      if gain < w.min then gain = w.min end
      if gain > w.max then gain = w.max end
      return { gain = gain, perhit = true, min = w.min, max = w.max, school = w.school, speed = stats.meleeSpeed }
    end
    return { gain = (w.min + w.max) / 2, perhit = true, min = w.min, max = w.max, school = w.school }
  end
  if w.kind == "appct" then
    if not stats.ap then return nil end
    return { value = stats.ap * w.pct / 100 + (w.bonus or 0), appct = true, ap = stats.ap, pct = w.pct, bonus = w.bonus or 0 }
  end
  if not hit then return nil end
  -- Windfury: each extra attack is a normal swing with the extra attack power on top
  if w.kind == "extra" then
    if not speed then return nil end
    local each = hit + w.amount / 14 * speed
    return { value = w.attacks * each, extra = true, attacks = w.attacks, hit = hit, amount = w.amount, speed = speed }
  end
  if w.kind == "dps" then
    if not speed then return nil end
    local dps = hit / speed
    return { value = w.times * dps, times = w.times, dps = dps, school = w.school }
  end
  local pct = w.pct or 100
  local bonusAvg = w.bonusMax and (w.bonus + w.bonusMax) / 2 or w.bonus or 0
  if w.kind == "both" then
    local off = stats.offhand
    local value = hit * pct / 100 + bonusAvg + (off and (off * pct / 100 + bonusAvg) or 0)
    return { value = value, both = true, hit = hit, off = off, pct = pct, bonus = w.bonus or 0, school = w.school }
  end
  return { value = hit * pct / 100 + bonusAvg, hit = hit, pct = pct, bonus = w.bonus or 0, bonusMax = w.bonusMax,
    ranged = w.ranged, offhand = w.offhand, school = w.school }
end

-- The seal on the player now. The seal's buff has the seal's own spell id, so the player's buffs
-- are read and the first one whose description is a seal's is it. Where the client will not say
-- (a secret aura), the last seal the player cast stands in until it would have run out.

local function now()
  if type(GetTime) ~= "function" then return nil end
  local ok, t = pcall(GetTime)
  if ok and not isSecret(t) and type(t) == "number" then return t end
  return nil
end

local function buffSpellID(i)
  -- returns id (or nil), done, unreadable
  if C_UnitAuras and type(C_UnitAuras.GetBuffDataByIndex) == "function" then
    local ok, aura = pcall(C_UnitAuras.GetBuffDataByIndex, "player", i)
    if not ok then return nil, true, false end
    if isSecret(aura) then return nil, true, true end
    if type(aura) ~= "table" then return nil, true, false end
    local id = aura.spellId
    if isSecret(id) then return nil, false, true end
    return type(id) == "number" and id or nil, false, false
  end
  if type(UnitBuff) == "function" then
    local ok, name, _, _, _, _, _, _, _, _, id = pcall(UnitBuff, "player", i)
    if not ok then return nil, true, false end
    if isSecret(name) or isSecret(id) then return nil, false, true end
    if name == nil then return nil, true, false end
    return type(id) == "number" and id or nil, false, false
  end
  return nil, true, false
end

local function activeSeal()
  if sealCast.memoActive and sealCast.checkedAt == sealCast.memoId then
    return sealCast.cachedId
  end
  local unreadable = false
  local found
  for i = 1, 40 do
    local id, done, secret = buffSpellID(i)
    if secret then unreadable = true end
    if done then break end
    if id then
      local eff = resolveOverride(id) or id
      local isS = sealCast.isSeal[eff]
      if isS == nil then
        local entry = parsedCache[eff]
        if entry and entry.due and entry.due > 0 and textClock() < entry.due then
          isS = entry.isSeal and true or false
          sealCast.isSeal[eff] = isS
        elseif parseBudget and parseBudget <= 0 then
          if entry then
            isS = entry.isSeal and true or false
          else
            parseDeferred = true
          end
        else
          entry = getEntry(id)
          if entry then
            isS = entry.isSeal and true or false
            sealCast.isSeal[eff] = isS
          end
        end
      end
      if isS then found = id; break end
    end
  end
  if not found then
    local t = now()
    if unreadable and sealCast.id and t and t - sealCast.at < sealCast.duration then found = sealCast.id end
  end
  if sealCast.memoActive then
    sealCast.checkedAt = sealCast.memoId
    sealCast.cachedId = found
  end
  return found
end
ns.ActiveSeal = activeSeal

local function noteSealCast(spellID)
  local e = getEntry(spellID)
  if not e or not e.isSeal then return false end
  sealCast.id, sealCast.at, sealCast.duration = spellID, now() or 0, e.sealDuration or 30
  sealCast.checkedAt = nil
  return true
end

-- A spell name, or nil.
local function spellName(spellID)
  local fn = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
  if type(fn) ~= "function" then return nil end
  local ok, name = pcall(fn, spellID)
  if ok and not isSecret(name) and type(name) == "string" then return name end
  return nil
end

-- The talents of Classic Era (Core/TalentMods.lua): their percent on the direct and the over-time part of a view.
-- Classic Era's descriptions leave talents out; Retail's and Forever 1.60's already hold them, so there nothing is
-- added. The spell's numbers (base and spell power) are scaled together, as the game does with a "spell mod".
local function scaleRange(r, factor)
  if r then r.min, r.max = r.min * factor, r.max * factor; if r.added then r.added = r.added * factor end end
end
local function scalePeriodic(p, factor)
  if p then p.total = p.total * factor; if p.added then p.added = p.added * factor end end
end
local function applyTalents(view, spellID, pet)
  local mods = BIT.TalentMods
  if not view or pet or not db.talents or not mods or descriptionHasStats() or type(spellID) ~= "number" then return view end
  local dDirect, dPeriodic, hDirect, hPeriodic = 0, 0, 0, 0
  if view.direct then
    local ok, v = pcall(mods.Percent, spellID, view.school, "d", false)
    if not ok then return view end
    dDirect = v or 0
  end
  if view.dot then
    local ok, v = pcall(mods.Percent, spellID, view.school, "o", false)
    if not ok then return view end
    dPeriodic = v or 0
  end
  if view.heal then
    local ok, v = pcall(mods.Percent, spellID, nil, "d", true)
    if not ok then return view end
    hDirect = v or 0
  end
  if view.hot then
    local ok, v = pcall(mods.Percent, spellID, nil, "o", true)
    if not ok then return view end
    hPeriodic = v or 0
  end
  if view.direct and dDirect > 0 then scaleRange(view.direct, 1 + dDirect) end
  if view.dot and dPeriodic > 0 then scalePeriodic(view.dot, 1 + dPeriodic) end
  if view.heal and hDirect > 0 then scaleRange(view.heal, 1 + hDirect) end
  if view.hot and hPeriodic > 0 then scalePeriodic(view.hot, 1 + hPeriodic) end
  if dDirect > 0 or dPeriodic > 0 or hDirect > 0 or hPeriodic > 0 then
    view.talents = { direct = dDirect, dot = dPeriodic, heal = hDirect, hot = hPeriodic }
  end
  return view
end

-- The client's own share of spell power where SpellCoefficients has the spell, Classic's rules
-- otherwise. A totem or trap (false there) shows the description's own number, as a pet's spell
-- does. noBonus: a chance effect; the cast time rule would give it a share of spell power it does
-- not get, so without the tables' share for what it triggers it shows the description's number.
local function withEstimate(parsed, spellID, pet, castTime, noBonus, downrankID)
  -- (a tick without a duration is the description's own figure: no spell power added to a number of unknown share)
  if pet or not db.estimate or descriptionHasStats() or parsed.tickOnly then return applyTalents(Estimate.Apply(parsed, nil, nil, nil), spellID, pet) end
  local coef = spellCoefficients(spellID)
  if coef == false or (noBonus and not coef) then return applyTalents(Estimate.Apply(parsed, nil, nil, nil), spellID, pet) end
  if parsed.hits and not coef then return applyTalents(Estimate.Apply(parsed, nil, nil, nil), spellID, pet) end
  if castTime == nil then castTime = getCastTime(spellID) end
  return applyTalents(Estimate.Apply(parsed, castTime, Estimate.DamageBonus(parsed.school, bonus.damage), bonus.heal, coef, ns.DownrankShareFor(downrankID or spellID)), spellID, pet)
end

local function percentHealView(parsed, unit)
  local ok, maximum = pcall(UnitHealthMax, unit or "player")
  maximum = ok and number(maximum) or nil
  if maximum and maximum > 0 and maximum < math.huge then
    local amount = maximum * parsed.healPercent / 100
    if parsed.duration then
      local direct = parsed.directPercent and maximum * parsed.directPercent / 100 or 0
      return { hot = { total = amount - direct, duration = parsed.duration, added = 0 },
        heal = parsed.directPercent and { min = direct, max = direct, added = 0 } or nil }
    end
    return { heal = { min = amount, max = amount, added = 0 } }
  end
  -- A hidden maximum cannot safely be converted or replaced with stale cached HP.
  return { healPercent = parsed.healPercent, duration = parsed.duration, directPercent = parsed.directPercent }
end

-- A drink's share of maximum mana, added to a consumable's view: the amount where the maximum
-- can be read (a class without mana gets none), else the stated percentage itself.
function ns._percentMana(view, parsed)
  local pct = parsed.manaPercent
  if not pct then return view end
  local ok, maximum = pcall(UnitPowerMax, "player", 0)
  maximum = ok and number(maximum) or nil
  if maximum and maximum < math.huge then
    if maximum <= 0 then return view end
    local amount = maximum * pct / 100
    view = view or {}
    if parsed.duration then
      view.manaOverTime = { total = amount, duration = parsed.duration }
    else
      view.mana = { min = amount, max = amount, added = 0 }
    end
    return view
  end
  view = view or { duration = parsed.duration }
  view.manaPercent = pct
  return view
end

local function specialView(s, spellID, pet, noBonus)
  if s.healPercent then return not pet and percentHealView(s) or nil end
  if s.absorbPercent then
    -- Percent-of-maximum-health shield: sized on the caster's own maximum health (the
    -- player's, for the player's casts). No readable maximum, no number.
    local mh = weaponStats.maxHealth
    if pet or type(mh) ~= "number" or isSecret(mh) or mh <= 0 then return nil end
    return { absorb = mh * s.absorbPercent / 100 }
  end
  if s.absorb then
    -- Classic Era: a talent (Improved Power Word: Shield) raises the base amount, and the shield gets its share of
    -- spell power (Power Word: Shield 10%). Forever's and Retail's descriptions already hold both: as written.
    local amount = s.absorb
    if not pet and not descriptionHasStats() and type(spellID) == "number" then
      -- Rank 1 of Power Word: Shield (id 17) writes the talent into its own description, so it is already in the number.
      if db.talents and BIT.TalentMods and spellID ~= 17 then
        local ok, percent = pcall(BIT.TalentMods.Percent, spellID, nil, "a", true)
        if ok and type(percent) == "number" and percent > 0 then amount = amount * (1 + percent) end
      end
      local share = BIT.AbsorbShares and BIT.AbsorbShares[spellID]
      if db.estimate and share and type(bonus.heal) == "number" and bonus.heal > 0 then
        local dr = ns.DownrankShareFor(spellID)
        local added = bonus.heal * share * dr
        amount = amount + added
        return { absorb = amount, absorbAdded = added > 0 and added or nil,
          downrankShare = (added > 0 and dr < 1) and dr or nil }
      end
    end
    return { absorb = amount }
  end
  if s.healthCost then
    return { healthCost = s.healthCost, manaGain = s.manaGain, healthCostDuration = s.healthCostDuration }
  end
  if s.healMaxHealth then
    local mh = weaponStats.maxHealth
    if pet or not mh then return nil end
    return { heal = { min = mh, max = mh, added = 0 }, healMax = true }
  end
  local view = withEstimate(s, spellID, pet, nil, noBonus)
  if view then
    view.perAttack, view.perBlock, view.every, view.perRage, view.hits = s.perAttack, s.perBlock, s.every, s.perRage, s.hits
    view.perStrike, view.first, view.duration, view.penanceStep = s.perStrike, s.first, s.duration, s.penanceStep
  end
  return view
end

local function finisherView(f, spellID, pet)
  local top = f.points[f.top]
  if not top then return nil end
  -- The damage of a finisher belongs to the combo points the selected target has right now,
  -- not to the highest row the description lists: pick that exact parsed row. When there is no
  -- row for the count, or the client cannot say what the count is, no precise amount is shown:
  -- the tooltip then explains the parsed table as a static preview.
  local n, known, source = comboPoints()
  local picked = known and n >= 1 and n <= f.top and f.points[n]
  local view
  if picked then
    local parsed = { school = "physical" }
    if f.kind == "dot" then parsed.dot = picked else parsed.direct = picked end
    view = applyTalents(Estimate.Apply(parsed, nil, nil, nil), spellID, pet)
    if view then view.finisherAt = { n = n, known = true, source = source } end
  elseif known and n == 0 then
    -- zero combo points (or no selected target): the button hides the amount, the tooltip
    -- explains the table without pretending a count
    view = { finisherAt = { n = 0, known = true, source = source } }
  else
    -- secret, failed or invalid count, or a count the parsed rows do not reach: a neutral
    -- placeholder on the button, and an explicitly static preview in the tooltip -- never the
    -- top row pretending to be current
    view = { finisherAt = { n = nil, known = false } }
  end
  if view then view.finisher, view.finisherRetail = f, isRetail() end
  return view
end

-- Judgement: the active seal's Judgement damage, with the spell power estimate an instant spell
-- gets; nil without a seal, or with one whose Judgement does no damage.
local function judgementView(pet)
  if pet then return nil end
  local sealID = activeSeal()
  if not sealID then return nil end
  local seal = getEntry(sealID)
  if not seal or not seal.judgement then return nil end
  local view = withEstimate(seal.judgement, nil, false, 0, nil, sealID)
  if view then view.fromSeal, view.castTime = spellName(sealID) or tostring(sealID), 0 end
  return view
end

-- What to show for a spell: a view from Estimate.Apply, a weapon view ({ weapon = ... }), a
-- shield ({ absorb = n }), or nil. A pet's spell gets the description's numbers only: the pet
-- has its own spell power, and the player's would be wrong; the player's weapon means nothing to
-- it either.
function ns.Compute(spellID, pet)
  local entry, effectiveID = getEntry(spellID)
  if not entry then return nil end
  spellID = effectiveID or spellID
  local show, proc = entry.show, entry.proc
  local view
  -- An ability the parser reads as a weapon attack is shown that way or not at all: the number
  -- Parse finds in some of them ("causing 115 additional damage") is only the part on top.
  if show == "weapon" then
    if pet or not db.weapon then return nil end
    local w = ns.WeaponView(entry.weapon, weaponStats, formSpeed(spellID), weaponStats.speedSeal == spellID)
    view = w and { weapon = w } or nil
  elseif show == "judgement" then
    return judgementView(pet)
  elseif show == "special" then
    view = specialView(entry.special, spellID, pet, proc)
    if view and entry.special.healPercent and entry.parsed then
      local damage = withEstimate(entry.parsed, spellID, pet, nil, proc)
      view.direct, view.dot, view.school = damage.direct, damage.dot, damage.school
      view.downrankShare = damage.downrankShare
      view.percentSelfHeal = damage.direct ~= nil or damage.dot ~= nil
    end
  elseif show == "parsed" then
    view = withEstimate(entry.parsed, spellID, pet, nil, proc)
  elseif show == "finisher" then
    view = finisherView(entry.finisher, spellID, pet)
  end
  -- A hybrid (damage plus a shield): the absorb special lost to the parsed reading
  -- (specialWins), so carry its amount on the view for the lines that show it.
  if view and not view.absorb and entry.special and (entry.special.absorb or entry.special.absorbPercent) then
    local absorbed = specialView(entry.special, spellID, pet, proc)
    if absorbed and absorbed.absorb then
      view.absorb = absorbed.absorb
      view.absorbAdded = absorbed.absorbAdded
      if not view.downrankShare then view.downrankShare = absorbed.downrankShare end
    end
  end
  -- the cast time the per-second number divides by ("dps" on the buttons); an unreadable one counts as an instant cast
  if view and db.button == "dps" and not view.weapon and view.castTime == nil then
    view.castTime = getCastTime(spellID) or 0
  end
  -- a chance effect: the number is what one trigger does
  if view and proc then view.proc = proc end
  return view
end

-- ns.Compute, and for a spell the parser cannot read (its description loads but nothing in it is understood: another game
-- language, a wording the packs do not know) the average of your last casts of it (History.lua), marked as such. For the
-- buttons and the tooltip only: the plates and the kill markers keep asking ns.Compute for what the description says.
function ns.ComputeOrAverage(spellID, pet)
  local view = ns.Compute(spellID, pet)
  if view or pet or not db.useHistory or not ns.History then
    local eff = (not isSecret(spellID) and type(spellID) == "number") and (overrideMemo[spellID] or spellID) or spellID
    return view, eff
  end
  local entry, effectiveID = getEntry(spellID)
  if not entry or entry.show ~= nil then return nil, effectiveID end
  local id = effectiveID or spellID
  local average = ns.History.View(id)
  if average and db.button == "dps" then average.castTime = getCastTime(id) or 0 end
  return average, id
end

-- The damage of the part of a spell that lands at once, as its description states it (no spell power added): the average of
-- its range, 0 when the spell has none, nil when the text is not read as plain damage. DoTInfo's tick learning takes it off
-- the damage meter's total for the spell (MeterLearning.lua).
function ns.UpfrontDamage(spellID)
  local entry = getEntry(spellID)
  local parsed = entry and entry.show == "parsed" and entry.parsed
  if not parsed then return nil end
  if parsed.direct then return (parsed.direct.min + parsed.direct.max) / 2 end
  return 0
end

-- What a spell's description says one cast does in all (no spell power added): damage (the direct part and the damage over
-- time) and healing (the heal and the heal over time); nil when the text is not read as plain numbers. DoTInfo's list of
-- recorded casts puts it beside what the casts really did.
function ns.DescriptionTotals(spellID)
  local entry = getEntry(spellID)
  local parsed = entry and entry.show == "parsed" and entry.parsed
  if not parsed then return nil end
  local damage, heal = 0, 0
  if parsed.direct then damage = damage + (parsed.direct.min + parsed.direct.max) / 2 end
  if parsed.dot then damage = damage + parsed.dot.total end
  if parsed.heal then heal = heal + (parsed.heal.min + parsed.heal.max) / 2 end
  if parsed.hot then heal = heal + parsed.hot.total end
  return damage, heal
end

-- HealPrediction consumes this independently of action-button options or the module's event loop.
-- allowSelf / allowPet opt into self-only HoTs (Frenzied Regeneration, Crimson Vial) and pet HoTs
-- (Mend Pet), returning a third value ("self" / "pet") so HealPrediction routes them to that unit
-- without misclassifying them as consumables.
function ns.ComputeHot(spellID, allowSelf, allowPet)
  local entry, effectiveID = getEntry(spellID)
  if not entry then return nil end
  spellID = effectiveID or spellID
  local retailLifebloom = isRetail() and (spellID == 33763 or spellID == 188550)
  -- Lifebloom's wording ("...expires") is classed stack-or-expiration instead of target;
  -- its base over-time heal starts on the friendly, and on Retail its expiry bloom is carried separately.
  local recipient
  if entry.healing.target or entry.healing.reason == "stack-or-expiration" or retailLifebloom then
    recipient = nil
  elseif allowSelf and entry.healing.reason == "self" then
    recipient = "self"
  elseif allowPet and entry.healing.reason == "pet" then
    recipient = "pet"
  else
    return nil
  end
  local parsed = entry.show == "special" and entry.special or (entry.show == "parsed" and entry.parsed)
  if not parsed or parsed.direct or parsed.dot or parsed.transfer or parsed.petHeal
    or parsed.hits or parsed.every or entry.proc then return nil end
  if parsed.healPercent then
    if recipient ~= "self" or parsed.manaPercent or not parsed.duration then return nil end
    local pv = percentHealView(parsed)
    return pv and pv.hot, spellName(spellID), recipient
  end
  if not parsed.hot then return nil end
  readHealingBonus()
  local coef = spellCoefficients(spellID)
  local view
  if descriptionHasStats() or coef == false then
    view = Estimate.Apply(parsed, nil, nil, nil)
  else
    view = Estimate.Apply(parsed, getCastTime(spellID), nil, bonus.heal, coef, ns.DownrankShareFor(spellID))
  end
  if view then view = applyTalents(view, spellID, false) end
  if view and view.hot and retailLifebloom and view.heal
    and type(view.heal.min) == "number" and type(view.heal.max) == "number" then
    local burst = (view.heal.min + view.heal.max) / 2
    if burst > 0 and burst < math.huge and burst == burst then
      view.hot.expiryHeal = burst
    end
  end
  return view and view.hot, spellName(spellID), recipient
end

-- Channeled heals (Penance on ally, Forever Mend Pet, Health Funnel, Tranquility) are excluded
-- from ComputeHot because they end immediately if the channel is interrupted. HealPrediction
-- tracks the player's single active channel via UNIT_SPELLCAST_CHANNEL_START/STOP instead.
-- Returns { total, duration }, family, recipient ("pet" | "party" | nil for cast target).
ns._petChannelIDs = {
  [136] = true, [3111] = true, [3661] = true, [3662] = true, [13542] = true, [13543] = true, [13544] = true, -- Mend Pet
  [755] = true, [3698] = true, [3699] = true, [3700] = true, [11693] = true, [11694] = true, [11695] = true, -- Health Funnel
}
ns._partyChannelIDs = {
  [740] = true, [8918] = true, [9862] = true, [9863] = true, -- Tranquility
}
function ns.ComputeHealChannel(spellID)
  local entry, effectiveID = getEntry(spellID)
  if not entry then return nil end
  spellID = effectiveID or spellID
  local parsed = entry.show == "special" and entry.special or (entry.show == "parsed" and entry.parsed)
  if not parsed or entry.proc then return nil end
  local isPet = ns._petChannelIDs[spellID] == true
  local isParty = ns._partyChannelIDs[spellID] == true
  if not isPet and not isParty and entry.healing.reason ~= "channel" then return nil end
  -- Penance: tick 1 lands immediately at channel start; remaining (hits - 1) / hits land over `duration`.
  if parsed.penanceStep and parsed.heal and parsed.hits and parsed.hits > 1 and parsed.duration and parsed.duration > 0 then
    readHealingBonus()
    local coef = spellCoefficients(spellID)
    local view = (descriptionHasStats() or coef == false)
      and Estimate.Apply(parsed, nil, nil, nil)
      or Estimate.Apply(parsed, getCastTime(spellID), nil, bonus.heal, coef, ns.DownrankShareFor(spellID))
    if view then view = applyTalents(view, spellID, false) end
    if view and view.heal then
      local avg = (view.heal.min + view.heal.max) / 2
      local remaining = avg * (parsed.hits - 1) / parsed.hits
      if remaining > 0 and remaining < math.huge and remaining == remaining then
        return { total = remaining, duration = parsed.duration }, spellName(spellID), nil
      end
    end
    return nil
  end
  -- Health Funnel: parsed as petHeal + healthCost (total health transferred to pet over petHealDuration).
  if parsed.petHeal and parsed.healthCost and parsed.healthCost > 0 then
    return { total = parsed.healthCost, duration = parsed.petHealDuration or 10 }, spellName(spellID), "pet"
  end
  -- Mend Pet (Forever channel), Tranquility, or any other channeled periodic heal.
  if parsed.hot and not parsed.direct and not parsed.dot and not parsed.transfer then
    readHealingBonus()
    local coef = spellCoefficients(spellID)
    local view = (descriptionHasStats() or coef == false)
      and Estimate.Apply(parsed, nil, nil, nil)
      or Estimate.Apply(parsed, getCastTime(spellID), nil, bonus.heal, coef, ns.DownrankShareFor(spellID))
    if view then view = applyTalents(view, spellID, false) end
    if view and view.hot and view.hot.total and view.hot.duration then
      local recipient = isPet and "pet" or (isParty and "party" or nil)
      return view.hot, spellName(spellID), recipient
    end
  end
  -- Localized Mend Pet fallback when "jede Sekunde" parses as per-tick `every` + `heal` instead of `hot`.
  if isPet and parsed.every and parsed.every > 0 and parsed.heal and not parsed.direct and not parsed.dot then
    readHealingBonus()
    local coef = spellCoefficients(spellID)
    local view = (descriptionHasStats() or coef == false)
      and Estimate.Apply(parsed, nil, nil, nil)
      or Estimate.Apply(parsed, getCastTime(spellID), nil, bonus.heal, coef, ns.DownrankShareFor(spellID))
    if view then view = applyTalents(view, spellID, false) end
    if view and view.heal then
      local tickAvg = (view.heal.min + view.heal.max) / 2
      local dur = 5
      local total = tickAvg * math.floor(dur / parsed.every + 0.5)
      if total > 0 and total < math.huge and total == total then
        return { total = total, duration = dur }, spellName(spellID), "pet"
      end
    end
  end
  return nil
end

-- The use-effect spell of an item (a potion's "Use:" spell), or nil when the item
-- casts none or the client does not say. The client's own API documentation
-- (Blizzard_APIDocumentationGenerated/ItemDocumentation.lua) lists the lookup as
-- C_Item.GetItemSpell answering (name, spellID) and possibly nothing at all while the
-- item's data is still arriving (MayReturnNothing); the bare GetItemSpell is only the
-- deprecated alias of it, kept in a deprecation file some clients load on demand (the
-- same shelf as GetActionCount below), so the namespaced one is asked first. The raw
-- values are guarded with issecretvalue before anything is read from them.
local function itemUseSpell(itemID)
  if isSecret(itemID) or type(itemID) ~= "number" then return nil end
  local fn = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  if type(fn) ~= "function" then return nil end
  local ok, name, id = pcall(fn, itemID)
  if not ok then return nil end
  if not isSecret(id) and type(id) == "number" then return id end
  if not isSecret(name) and type(name) == "number" then return name end
  return nil
end

-- The "Use:" line of an item's own tooltip ("Use: Heals 611 damage over 6 sec." /
-- "Benutzen: Heilt 611 Schaden über 6 Sek."), for when the use spell's description
-- cannot be read: an item's amounts are stated on the item, and the spell behind them
-- need not be in the client's text cache at all. Read through C_TooltipInfo.GetHyperlink,
-- the accessor StatsInfo already reads enchant lines with; only the item's own use line
-- is taken (never requirements, flavour or price), and ParseItemHeal reads the amounts
-- out of it exactly as out of a spell description. Nil when the client has no tooltip
-- data or the item's data has not arrived yet (a tooltip with no use line). What a built
-- tooltip answered is kept (the use line of an item does not change); a tooltip that is
-- still on its way, or one holding a hidden line, is scanned again like the enchant scan.
local itemTextMemo = {} -- [itemID] = the use line, or "" when a built tooltip has none
-- The "Use:" label of every client language whose wordings the parser may one day read:
-- "Use:" (en), "Benutzen:" (de), "Utiliser :" (fr), "Usar:" (es/pt), "Usa:" (it),
-- "Использование:" (ru). A line starting with one is the item's own use text; an item whose
-- language is not read yet stays without a number instead of guessing.
local USE_PREFIXES = {
  "Use:", "use:", "Benutzen:", "benutzen:", "Utiliser :", "Utiliser:", "utiliser :", "utiliser:", "Utiliser\194\160:", "utiliser\194\160:",
  "Uso:", "uso:", "사용:", "사용 효과:", "使用:", "使用：", "Usar:", "usar:", "Usa:", "usa:",
  "\208\152\209\129\208\191\208\190\208\187\209\140\208\183\208\190\208\178\208\176\208\189\208\184\208\181:",
  "\208\184\209\129\208\191\208\190\208\187\209\140\208\183\208\190\208\178\208\176\208\189\208\184\208\181:",
}
-- A trailing cooldown clause is the item's cooldown, not a duration its amount ticks over:
-- "(2 Min Cooldown)" (en), "(2 Min. Abklingzeit)" (de), "(2 min de recharge)" (fr), "(2 min de reutilización)" (es), "(2 min de recarga)" (pt). ParseItemHeal would read the wording
-- as over-time for it. Stripped in every language whose wordings the parser reads.
local COOLDOWN_WORDS = { "Cooldown", "cooldown", "Abklingzeit", "abklingzeit",
  "Восстановление", "восстановление", "de recharge", "de reutilización", "de recarga", "대기시간", "冷却" }

local function stripCooldownClause(t)
  for _, word in ipairs(COOLDOWN_WORDS) do
    t = t:gsub("%s*%([^(]*" .. word .. "[^)]*%)%s*$", "")
  end
  return t
end

local function itemUseText(itemID, tooltipData)
  if isSecret(itemID) or type(itemID) ~= "number" then return nil end
  local memo = itemTextMemo[itemID]
  if memo ~= nil then return memo ~= "" and memo or nil end
  local data = (type(tooltipData) == "table" and not isSecret(tooltipData)
    and type(tooltipData.lines) == "table" and not isSecret(tooltipData.lines)) and tooltipData or nil
  local externalData = data ~= nil
  if not data then
    if type(C_TooltipInfo) ~= "table" or type(C_TooltipInfo.GetHyperlink) ~= "function" then return nil end
    local ok, fetched = pcall(C_TooltipInfo.GetHyperlink, "item:" .. tostring(itemID))
    if not ok or isSecret(fetched) or type(fetched) ~= "table" or isSecret(fetched.lines) or type(fetched.lines) ~= "table" then return nil end
    data = fetched
  end
  local out, cacheable, shown = {}, true, 0
  for _, line in ipairs(data.lines) do
    if type(line) ~= "table" or isSecret(line) then
      cacheable = false -- the hidden line may be the use line: not a final answer
    else
      shown = shown + 1
      local text = line.leftText
      if isSecret(text) then
        cacheable = false
      elseif type(text) == "string" then
        -- a trailing cooldown clause is the item's cooldown, not a duration its amount
        -- ticks over; ParseItemHeal would read the wording as over-time for it
        local t = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", "")
        t = stripCooldownClause(t)
        for _, prefix in ipairs(USE_PREFIXES) do
          if t:sub(1, #prefix) == prefix then
            out[#out + 1] = t
            break
          end
        end
      end
    end
  end
  local joined = table.concat(out, "\n")
  if joined ~= "" then
    if itemTextMemo[itemID] == nil and ns._core then
      local count = (ns._core.itemTextCount or 0) + 1
      if count > 500 then
        for k in pairs(itemTextMemo) do itemTextMemo[k] = nil end
        count = 1
      end
      ns._core.itemTextCount = count
    end
    itemTextMemo[itemID] = joined
    return joined
  end
  -- one line is the item's name alone: the tooltip has not built its text yet; never permanently cache "" from external tooltipData.
  if cacheable and not externalData and shown >= 2 then
    if itemTextMemo[itemID] == nil and ns._core then
      local count = (ns._core.itemTextCount or 0) + 1
      if count > 500 then
        for k in pairs(itemTextMemo) do itemTextMemo[k] = nil end
        count = 1
      end
      ns._core.itemTextCount = count
    end
    itemTextMemo[itemID] = ""
  end
  return nil
end

-- A weapon poison's per-proc reading from its own coating text: "Each strike has a 20% chance
-- of poisoning the enemy, causing 13 to 17 Nature damage." / "Bei jedem Schlag besteht eine
-- Chance von 20%, den Gegner zu vergiften und ihm sofort 13 bis 17 Naturschaden zuzufuegen."
-- (Deadly Poison's over-time wording reads as a dot.)
-- The stems are case-proof and stray-capital-proof ("Überzieht eine Waffe"): the leading
-- umlaut and the following noun's capital never sit inside the stem.
local COATING_WORDS = {
  "oats a weapon", "oats your weapon", "berzieht eine ", "berzieht eure ",
  "ubre un arma", "ubre tu arma", "ubre tus armas",
  "nduit une arme", "nduit votre arme", "nduit vos armes",
  "obre a arma", "obre uma arma", "obre sua arma", "obre suas armas",
  "мазать оружие", "독을 바릅니다", "武器浸毒", "武器塗毒",
}

local function coatingText(t)
  if type(t) ~= "string" then return nil end
  for _, word in ipairs(COATING_WORDS) do
    if string.find(t, word, 1, true) then return t end
  end
  return nil
end

local ITEM_CLASS_ENHANCEMENT = (type(Enum) == "table" and type(Enum.ItemClass) == "table" and Enum.ItemClass.ItemEnhancement) or 8
local ITEM_CLASS_RECIPE = (type(Enum) == "table" and type(Enum.ItemClass) == "table" and Enum.ItemClass.Recipe) or 9

local function itemClass(itemID)
  local fn = (type(C_Item) == "table" and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if type(fn) ~= "function" then return nil, nil end
  local ok, _, _, _, _, _, classID, subClassID = pcall(fn, itemID)
  if not ok or isSecret(classID) or isSecret(subClassID) then return nil, nil end
  return type(classID) == "number" and classID or nil, type(subClassID) == "number" and subClassID or nil
end

-- Permanent/temporary item enhancements (weapon enchants, shield spikes, sharpening stones,
-- weapon oils) describe bonuses applied to gear rather than instant combat damage from using
-- the item. Poisons are matched separately via COATING_WORDS before this guard runs.
local ITEM_ENHANCEMENT_WORDS = {
  "permanently enchant", "enchant a ", "enchant an ", "attaches a ", "attaches an ",
  "when applied to", "while applied to", "applied to target ",
  "auerhaft verzaubert", "erzaubert eine", "erzaubert einen", "efestigt eine", "efestigt einen",
  "auf eine waffe", "auf einen schild",
  "аложить чары", "ачаровывает", "рикрепляет", "нанесении на оружие", "нанесен на оружие",
  "enchante de fa\195\167on permanente", "enchante un", "fixe un", "appliqu\195\169 sur", "appliqu\195\169e sur",
  "encanta permanentemente", "encanta un", "coloca un", "al aplicarlo", "aplicado a ",
  "encanta um", "prende um", "aplicada a ",
  "\230\176\184\228\185\133\230\128\167\229\156\176\228\184\186", "\233\153\132\233\173\148", "\233\153\132\229\138\160", "\230\182\130\229\156\168",
  "\235\167\136\235\178\149\236\157\132 \235\182\128\236\151\172", "\235\182\128\236\176\169", "\235\176\148\235\165\180\235\169\180",
}

local function isEnhancementText(t)
  if type(t) ~= "string" then return false end
  local low = string.lower(t)
  for _, word in ipairs(ITEM_ENHANCEMENT_WORDS) do
    if string.find(low, word, 1, true) then return true end
  end
  return false
end

local function damageViewFromEntry(entry)
  local p = entry and entry.parsed
  if not p then return nil end
  local view
  if p.direct then
    view = { direct = { min = p.direct.min, max = p.direct.max, added = 0 } }
  end
  if p.dot then
    view = view or {}
    view.dot = { total = p.dot.total, duration = p.dot.duration, added = 0 }
  end
  if not view then return nil end
  if p.school then view.school = p.school end
  return view
end

local function poisonView(text)
  local t = coatingText(text)
  if not t then return nil end
  local entry = Parser.Read(t, ns.DescriptionLang(), ns.IsRetail and ns.IsRetail())
  local view = damageViewFromEntry(entry)
  if not view then return nil end
  if entry.proc then view.proc = entry.proc end
  return view
end

-- Offensive items (grenades, bombs, dynamite, sapper charges, mortars, crystal charges,
-- damage trinkets): read direct and over-time damage through the spell parser, cached by
-- description text so button refreshes stay allocation-free when the text has not changed.
local itemDamageMemo = {}
local function itemDamageView(text, classID, subClassID)
  if type(text) ~= "string" or text == "" then return nil end
  if classID == ITEM_CLASS_ENHANCEMENT or (classID == 0 and subClassID == 6) then return nil end
  if isEnhancementText(text) then return nil end
  local lang = ns.DescriptionLang()
  local memo = itemDamageMemo[text]
  if memo and memo.lang == lang then return memo.view or nil end
  local entry = Parser.Read(text, lang, true)
  local view
  if entry and entry.show == "parsed" and not entry.proc and not entry.empowered then
    view = damageViewFromEntry(entry)
  end
  if itemDamageMemo[text] == nil and ns._core then
    local count = (ns._core.itemDamageCount or 0) + 1
    if count > 300 then
      for k in pairs(itemDamageMemo) do itemDamageMemo[k] = nil end
      count = 1
    end
    ns._core.itemDamageCount = count
  end
  itemDamageMemo[text] = { lang = lang, view = view or false }
  return view
end

-- What to show for a usable item on the bar: its raw instant healing or mana,
-- a stated healing/mana total over time (bandages, food, drinks), a weapon
-- poison's per-trigger coating damage, or an offensive item's direct/DoT damage
-- (grenades, bombs, dynamite, sapper charges, damage trinkets). Fixed amounts
-- stay literal; percentage healing/mana uses the player's current maximum. The
-- text comes from the use spell's description where that can be read, else from
-- the item's own "Use:" line; when neither is readable yet nothing is guessed --
-- the item's data and the spell's text are asked for and the button is painted
-- again on GET_ITEM_INFO_RECEIVED / SPELL_TEXT_UPDATE.
-- The view of a consumable's parsed use text (Parser.ParseItemHeal): its healing, its mana, over time or at once.
local function consumableView(parsed, unit)
  local includeMana = unit == nil or unit == "player"
  if parsed.healPercent then
    local view = percentHealView(parsed, unit)
    return includeMana and ns._percentMana(view, parsed) or view
  end
  if parsed.manaPercent then
    return includeMana and ns._percentMana(nil, parsed) or nil
  end
  local view
  if parsed.heal then
    view = view or {}
    view.heal = { min = parsed.heal.min, max = parsed.heal.max, added = 0 }
  end
  if parsed.hot then
    view = view or {}
    view.hot = { total = parsed.hot.total, duration = parsed.hot.duration, added = 0 }
  end
  if includeMana and parsed.mana then
    view = view or {}
    view.mana = { min = parsed.mana.min, max = parsed.mana.max, added = 0 }
  end
  if includeMana and parsed.manaOverTime then
    view = view or {}
    view.manaOverTime = { total = parsed.manaOverTime.total, duration = parsed.manaOverTime.duration }
  end
  return view
end

local SELF_ONLY_CONSUMABLE_WORDS = {
  "remain seated", "while eating", "while drinking",
  "sitzen bleiben", "beim essen", "beim trinken",
  "permanecer sentado", "rester assis",
  "действует только пока вы сидите",
  "앉아 있어야", "保持坐姿",
}

local function isSelfOnlyConsumable(parsed, text)
  if not parsed then return true end
  if parsed.fills or parsed.mana or parsed.manaOverTime or parsed.manaPercent then return true end
  local lower = type(text) == "string" and text:lower() or ""
  for i = 1, #SELF_ONLY_CONSUMABLE_WORDS do
    if lower:find(SELF_ONLY_CONSUMABLE_WORDS[i], 1, true) then return true end
  end
  return false
end

-- What the effect spell of a consumable does as a buff or cast: food ("Restores 59 health over 18 sec. Must
-- remain seated while eating."), a drink (mana over time), a bandage's, a potion's ("Restores 70 to 90 health."):
-- the view ComputeItem makes of the item, read from the spell's own description, which is what the aura carries.
-- nil when the text states no such amount. HealPrediction draws food, drinks and bandages while they run (Hots.lua).
-- Parsed text is remembered for CONSUMABLE_MEMO seconds per spell; percentage amounts scale to `unit` (default "player")
-- live so party/friendly nameplates and HP buffs stay accurate. Third return is true for self-only food/drink, false
-- for targeted consumables such as bandages.
local consumableMemo = {}
local CONSUMABLE_MEMO = 30
function ns._clearConsumables()
  for k in pairs(consumableMemo) do consumableMemo[k] = nil end
  for k in pairs(itemDamageMemo) do itemDamageMemo[k] = nil end
  if ns._core then ns._core.consumableCount = 0; ns._core.itemDamageCount = 0 end
end
function ns.ComputeConsumable(spellID, unit)
  if isSecret(spellID) or type(spellID) ~= "number" then return nil end
  local now = textClock()
  local memo = consumableMemo[spellID]
  if memo and now - memo.at < CONSUMABLE_MEMO then
    return memo.parsed and consumableView(memo.parsed, unit) or nil, memo.name, memo.selfOnly
  end
  local text = getDescription(spellID)
  if not text then
    requestLoad(spellID)
    return nil
  end
  local parsed = Parser.ParseItemHeal(text, ns.DescriptionLang())
  local selfOnly = parsed and isSelfOnlyConsumable(parsed, text) or false
  local name = spellName(spellID)
  if consumableMemo[spellID] == nil and ns._core then
    local count = (ns._core.consumableCount or 0) + 1
    if count > 300 then
      for k in pairs(consumableMemo) do consumableMemo[k] = nil end
      count = 1
    end
    ns._core.consumableCount = count
  end
  consumableMemo[spellID] = { at = now, parsed = parsed or false, name = name, selfOnly = selfOnly }
  return parsed and consumableView(parsed, unit) or nil, name, selfOnly
end

function ns.ComputeItem(itemID)
  if isSecret(itemID) or type(itemID) ~= "number" then return nil, true end
  local classID, subClassID = itemClass(itemID)
  if classID == ITEM_CLASS_RECIPE then return nil, false end
  local lang = ns.DescriptionLang()
  local memoTbl = ns._core and ns._core.itemViewMemo
  local spellID = itemUseSpell(itemID)
  local spellText = spellID and getDescription(spellID) or nil
  local useText = (not spellText) and itemUseText(itemID) or nil
  local text = spellText or useText
  if not text then
    -- Preserve the last readable item reading across transient combat/API nil or secret returns
    -- (mirroring parsedCache for spells), scaling % consumables live.
    local saved = memoTbl and memoTbl[itemID]
    if saved and saved.lang == lang then
      if saved.parsed then return consumableView(saved.parsed), false end
      if saved.view then return saved.view, false end
    end
    if spellID then requestLoad(spellID) end
    requestItemLoad(itemID)
    return nil, true
  end
  local fallback, fallbackLoaded = nil, (spellText == nil)
  local function getFallback()
    if not fallbackLoaded then
      fallbackLoaded = true
      local u = itemUseText(itemID)
      if u and u ~= spellText then fallback = u end
    end
    return fallback
  end
  local function saveMemo(parsedVal, viewVal)
    if not memoTbl then return end
    if memoTbl[itemID] == nil then
      local count = (ns._core.itemViewCount or 0) + 1
      if count > 500 then
        for k in pairs(memoTbl) do memoTbl[k] = nil end
        count = 1
      end
      ns._core.itemViewCount = count
    end
    memoTbl[itemID] = { lang = lang, spellID = spellID, parsed = parsedVal, view = viewVal }
  end
  local parsed = Parser.ParseItemHeal(text, lang)
  if not parsed then
    local fb = getFallback()
    if fb then parsed = Parser.ParseItemHeal(fb, lang) end
  end
  if parsed then
    saveMemo(parsed, nil)
    return consumableView(parsed), false
  end
  local view = poisonView(text)
  if not view then
    local fb = getFallback()
    if fb then view = poisonView(fb) end
  end
  if view then
    saveMemo(nil, view)
    return view, false
  end
  view = itemDamageView(text, classID, subClassID)
  if not view then
    local fb = getFallback()
    if fb then view = itemDamageView(fb, classID, subClassID) end
  end
  if view then
    saveMemo(nil, view)
    return view, false
  end
  if memoTbl and memoTbl[itemID] ~= nil then
    memoTbl[itemID] = nil
    ns._core.itemViewCount = math.max(0, (ns._core.itemViewCount or 1) - 1)
  end
  return nil, false
end

-- A seal's Judgement damage, for the seal's own tooltip, or nil.
function ns.SealJudgement(spellID)
  local entry = getEntry(spellID)
  return entry and entry.judgement or nil
end

function ns.IsJudgementSpell(spellID)
  local entry = getEntry(spellID)
  return entry and entry.isJudgement or false
end

-- How much the spell lowers the enemy's damage or attack power (from Parser.ParseReduction), or nil.
function ns.Reduction(spellID)
  local entry = getEntry(spellID)
  return entry and entry.reduction or nil
end


-- Shared internal table for SpellDamageInfo's companion files (ActionButtons.lua, Tooltip.lua).
ns._core = {
  Estimate = Estimate, Format = Format, L = L, Parser = Parser,
  PARSE_BUDGET = PARSE_BUDGET, RECHECK = RECHECK,
  SHOW_KEYS = SHOW_KEYS, SIDE_POSITIONS = SIDE_POSITIONS,
  activeSeal = activeSeal, clock = clock, isRetail = isRetail, isSecret = isSecret,
  getDescription = getDescription, getEntry = getEntry,
  itemUseSpell = itemUseSpell, itemUseText = itemUseText,
  parsedCache = parsedCache, percentHealView = percentHealView, poisonView = poisonView,
  readBonus = readBonus, readWeapon = readWeapon, resolveOverride = resolveOverride, spellCost = spellCost,
  requestItemLoad = requestItemLoad, requestLoad = requestLoad,
  spellName = spellName, textClock = textClock,
  getBonus = function() return bonus end,
  getWeaponStats = function() return weaponStats end,
  getTargetSpeed = function() return targetSpeed end,
  resetParseBudget = function(n) parseBudget, parseDeferred = n, false end,
  clearParseBudget = function() parseBudget = nil end,
  itemTextMemo = itemTextMemo,
  itemTextCount = 0,
  itemViewMemo = {},
  itemViewCount = 0,
  parseDeferCount = 0,
  consumableCount = 0,
  itemDamageCount = 0,
  lastRun = -100,
  beginSealMemo = function()
    sealCast.memoActive = true
    sealCast.memoId = sealCast.memoId + 1
    sealCast.checkedAt = nil
  end,
  endSealMemo = function()
    sealCast.memoActive = false
    sealCast.checkedAt = nil
  end,
  isParseDeferred = function() return parseDeferred end,
  getDeferCount = function() return ns._core.parseDeferCount or 0 end,
}

---------------------------------------------------------------------------------------------
-- Settings and /sdi
---------------------------------------------------------------------------------------------

local function onOff(v) return v and L.ON or L.OFF end

local function toggleArg(arg, current)
  if arg == "on" or arg == "an" then return true end
  if arg == "off" or arg == "aus" then return false end
  if arg == nil or arg == "" then return not current end
  return nil
end

-- Is value valid for setting key? Used by the options window; the slash handler checks its own.
local function validSetting(key, value)
  if key == "button" then return BUTTON_MODES[value] == true end
  if key == "position" then return POSITIONS[value] == true end
  if key == "sidePosition" then return SIDE_POSITIONS[value] == true end
  -- (talents was missing here, so the options window's "Include talents" box wrote nothing)
  if BOOLEAN_KEYS[key] then return type(value) == "boolean" end
  if key == "size" then return type(value) == "number" and value >= SIZE_MIN and value <= SIZE_MAX end
  if key == "interfaceLang" then return value == "auto" or value == "en" or value == "de" or value == "ru" end
  return false
end

-- Settings changed from outside the options window (/sdi): the window, when open, shows them.
local function settingsChanged()
  if type(ns.OptionsChanged) == "function" then ns.OptionsChanged() end
end

-- For Options.lua: the live settings table (loadSettings replaces it), a checked write, and
-- a reset. Both writes refresh the buttons.
ns.DEFAULTS, ns.SIZE_MIN, ns.SIZE_MAX = DEFAULTS, SIZE_MIN, SIZE_MAX
function ns.GetSettings() return db end

function ns.SetSetting(key, value)
  if not validSetting(key, value) then return false end
  if key == "size" then value = math.floor(value + 0.5) end
  db[key] = value
  if key == "skipUtilityBars" and type(ns.RecollectButtons) == "function" then ns.RecollectButtons() end
  ns.Refresh()
  return true
end

function ns.ResetSettings()
  for k, v in pairs(DEFAULTS) do db[k] = v end
  ns.SetInterfaceAndRefreshL(DEFAULTS.interfaceLang)
  if BIT.SetLanguageFromSDI then BIT.SetLanguageFromSDI(DEFAULTS.interfaceLang) end
  -- Reset skips the pet bar again; the main bonus combat bar keeps its numbers.
  if type(ns.RecollectButtons) == "function" then ns.RecollectButtons() end
  ns.Refresh()
end

-- Is a bar addon built on LibActionButton (Bartender4, ElvUI and others) loaded? /sdi status says
-- how many of its buttons carry numbers.
local function barAddonLoaded()
  return ns._buttons and #ns._buttons.labLibraries() > 0 or false
end

local function langLabel(lang)
  if lang == "en" then return L.LANG_EN end
  if lang == "de" then return L.LANG_DE end
  if lang == "ru" then return L.LANG_RU end
  return L.LANG_AUTO
end

local function slash(msg)
  msg = type(msg) == "string" and msg:lower() or ""
  local cmd, arg = msg:match("^%s*(%S*)%s*(%S*)")
  if (cmd == "" or cmd == "options" or cmd == "config") and type(ns.OpenOptions) == "function" then
    ns.OpenOptions()
    return
  end
  if cmd == "" or cmd == "help" or cmd == "hilfe" then
    for _, line in ipairs(L.HELP) do say(line) end
    return
  end
  if cmd == "dump" and arg == "all" then
    say(L.DUMP_WORKING)
    ns.DumpAll(function(list) say(string.format(L.DUMP_ALL_DONE, #list.spells, list.missing)) end)
    return
  end
  if cmd == "dump" and arg == "items" then
    local list = ns.DumpItems()
    say(string.format(L.DUMP_ITEMS_DONE, #list.items, list.missing))
    return
  end
  if cmd == "dump" then
    local list = ns.Dump()
    say(string.format(L.DUMP_DONE, #list.spells, list.missing))
    return
  end
  if cmd == "misses" then
    if arg == "clear" then
      db.misses = {}
      if ns._buttons then ns._buttons.resetMisses() end
      say(L.MISSES_CLEARED)
      return
    end
    if #db.misses == 0 then say(L.MISSES_NONE) return end
    say(string.format(L.MISSES_HEAD, #db.misses))
    for _, m in ipairs(db.misses) do
      local text = type(m.text) == "string" and m.text:gsub("[\r\n]+", " ") or "?"
      say(tostring(m.id) .. " " .. tostring(m.name or "?") .. ": " .. text)
    end
    return
  end
  if cmd == "history" then
    if arg == "clear" then
      ns.History.Clear()
      ns.Refresh()
      say(L.HISTORY_CLEARED)
      return
    end
    if arg == "on" or arg == "off" then
      db.useHistory = arg == "on"
      ns.Refresh()
      settingsChanged()
    elseif arg ~= "" and arg ~= "list" then
      say(L.BAD_ARG)
      return
    end
    for _, line in ipairs(ns.History.Status()) do say(line) end
    if arg == "list" then
      for i, e in ipairs(ns.History.List()) do
        if i > 25 then break end
        say(string.format("%d %s: %d casts, damage %.0f, healing %.0f per cast", e.id, e.name or "?", e.casts, e.damage, e.healing))
      end
    end
    return
  end
  -- the kinds of number the buttons show (Options: the "Show" checkboxes)
  local showKey = ({ damage = "showDamage", dot = "showDot", heal = "showHeal", hot = "showHot", mana = "showMana",
    absorb = "showAbsorb" })[cmd]
  if showKey then
    local v = toggleArg(arg, db[showKey])
    if v == nil then say(L.BAD_ARG) return end
    db[showKey] = v
  elseif cmd == "estimate" or cmd == "tooltip" or cmd == "showEfficiency" or cmd == "efficiency"
    or cmd == "reduction" or cmd == "weapon" then
    if cmd == "efficiency" then cmd = "showEfficiency" end
    local v = toggleArg(arg, db[cmd])
    if v == nil then say(L.BAD_ARG) return end
    db[cmd] = v
  elseif cmd == "button" then
    if not BUTTON_MODES[arg] then say(L.BAD_ARG) return end
    db.button = arg
  elseif cmd == "size" then
    local v = tonumber(arg)
    if not v or v < SIZE_MIN or v > SIZE_MAX then say(L.BAD_ARG) return end
    db.size = math.floor(v + 0.5)
  elseif cmd == "position" then
    if not POSITIONS[arg] then say(L.BAD_ARG) return end
    db.position = arg
  elseif cmd == "buttons" then
    ns.DescribeButtons(say)
    return
  elseif cmd == "combo" then
    ns.DescribeCombo(say)
    return
  elseif cmd == "where" then
    ns.DescribeMouseFrame(say)
    return
  elseif cmd == "lang" then
    if arg == "ruru" then arg = "ru" end
    if not (arg == "auto" or arg == "en" or arg == "de" or arg == "ru") then say(L.BAD_ARG) return end
    db.interfaceLang = arg
    ns.SetInterfaceAndRefreshL(arg)
    if BIT.SetLanguageFromSDI then BIT.SetLanguageFromSDI(arg) end -- the rest of the addon follows (after /reload)
  elseif cmd ~= "status" then
    say(L.BAD_ARG)
    return
  end
  say(string.format(L.STATUS, onOff(db.estimate), db.button, onOff(db.tooltip), onOff(db.reduction), onOff(db.weapon),
    db.size, db.position, langLabel(db.interfaceLang)))
  say(string.format(L.STATUS_SHOWN, onOff(db.showDamage), onOff(db.showDot), onOff(db.showHeal), onOff(db.showHot),
    onOff(db.showMana), onOff(db.showAbsorb), onOff(db.useHistory)))
  if cmd == "status" and barAddonLoaded() then say(L.BAR_ADDON) end
  ns.Refresh()
  settingsChanged()
end

SLASH_SPELLDAMAGEINFO1 = "/sdi"
if type(SlashCmdList) == "table" then
  SlashCmdList["SPELLDAMAGEINFO"] = function(msg)
    if BIT.IsRunning and not BIT.IsRunning("SpellDamageInfo") then BIT.SayOff("SpellDamageInfo") return end
    slash(msg)
  end
end

local function loadSettings()
  if type(BIT.PortedDB) == "function" then
    db = BIT.PortedDB("SpellDamageInfo")
  else
    if type(UsefulPlatesAndTooltips_SpellDamageInfoDB) ~= "table" then UsefulPlatesAndTooltips_SpellDamageInfoDB = {} end
    db = UsefulPlatesAndTooltips_SpellDamageInfoDB
  end
  if db.interfaceLang == nil and type(BIT.LanguageChoice) == "function" then
    local choice = BIT.LanguageChoice()
    if choice == "auto" or choice == "en" then db.interfaceLang = choice
    elseif choice == "deDE" then db.interfaceLang = "de"
    elseif choice == "ruRU" then db.interfaceLang = "ru" end
  end
  for k, v in pairs(DEFAULTS) do
    if db[k] == nil then db[k] = v end
  end
  if not BUTTON_MODES[db.button] then db.button = DEFAULTS.button end
  if type(db.estimate) ~= "boolean" then db.estimate = DEFAULTS.estimate end
  if type(db.tooltip) ~= "boolean" then db.tooltip = DEFAULTS.tooltip end
  if type(db.showEfficiency) ~= "boolean" then db.showEfficiency = DEFAULTS.showEfficiency end
  if type(db.reduction) ~= "boolean" then db.reduction = DEFAULTS.reduction end
  if type(db.weapon) ~= "boolean" then db.weapon = DEFAULTS.weapon end
  if type(db.talents) ~= "boolean" then db.talents = DEFAULTS.talents end
  ns.db = db
  for _, key in ipairs(SHOW_KEYS) do
    if type(db[key]) ~= "boolean" then db[key] = DEFAULTS[key] end
  end
  if type(db.useHistory) ~= "boolean" then db.useHistory = DEFAULTS.useHistory end
  -- Not settings: Reset leaves them alone. The recorded casts (History.lua) first, then the lookup noteMiss uses.
  if ns.History then ns.History.Attach(db) end
  if type(db.misses) ~= "table" then db.misses = {} end
  if ns._buttons then ns._buttons.loadMisses(db.misses) end
  if not POSITIONS[db.position] then db.position = DEFAULTS.position end
  if not SIDE_POSITIONS[db.sidePosition] then db.sidePosition = DEFAULTS.sidePosition end
  if type(db.skipUtilityBars) ~= "boolean" then db.skipUtilityBars = DEFAULTS.skipUtilityBars end
  if db.interfaceLang ~= "auto" and db.interfaceLang ~= "en" and db.interfaceLang ~= "de" and db.interfaceLang ~= "ru" then
    db.interfaceLang = DEFAULTS.interfaceLang
  end
  if type(db.size) ~= "number" or db.size ~= db.size then
    db.size = DEFAULTS.size
  elseif db.size < SIZE_MIN then
    db.size = SIZE_MIN
  elseif db.size > SIZE_MAX then
    db.size = SIZE_MAX
  end
end

if BIT.RegisterWaker then
  BIT.RegisterWaker("SpellDamageInfo", function()
    if type(ns.DecideLangsAtLoad) == "function" then ns.DecideLangsAtLoad() end
    loadSettings()
    if type(ns.InitInterfaceL) == "function" then ns.InitInterfaceL(db.interfaceLang) end
  end)
end

---------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")

local UPDATE_EVENTS = {
  "PLAYER_ENTERING_WORLD", "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
  "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PET_BAR_UPDATE",
  -- an item's data can arrive after its button was drawn (a consumable dragged onto a
  -- bar): paint the numbers again once it is here
  "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT",
  "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_VEHICLE_ACTIONBAR",
}
local RESET_EVENTS = { "SPELLS_CHANGED", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE",
  "PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_UPDATED", "UPDATE_SHAPESHIFT_FORM" }

local function register(event)
  pcall(frame.RegisterEvent, frame, event) -- an event this client does not know is skipped
end

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")

local isReset = {}
for _, e in ipairs(RESET_EVENTS) do isReset[e] = true end

frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
  if event == "ADDON_LOADED" then
    if ns._buttons and ns._buttons.invalidateLabLibraries then ns._buttons.invalidateLabLibraries() end
    if arg1 == ADDON then
      -- Drop the non-matching client branch of SpellCoefficients / SpellLevels / FormSpeeds from GC heap.
      local activeClient = coefficientClient()
      if type(ns.SpellCoefficients) == "table" then
        for k in pairs(ns.SpellCoefficients) do
          if k ~= activeClient then ns.SpellCoefficients[k] = nil end
        end
      end
      if type(ns.FormSpeeds) == "table" then
        for k in pairs(ns.FormSpeeds) do
          if k ~= activeClient then ns.FormSpeeds[k] = nil end
        end
      end
      if type(ns.SpellLevels) == "table" and activeClient ~= "forever" then
        ns.SpellLevels.forever = nil
      end
      -- switched off in UsefulPlatesAndTooltips: silent
      if BIT.ShouldRun and not BIT.ShouldRun("SpellDamageInfo") then
        ns.SpellCoefficients, ns.SpellLevels, ns.FormSpeeds = nil, nil, nil
        frame:UnregisterAllEvents()
        return
      end
      ns.DecideLangsAtLoad()
      loadSettings()
      ns.InitInterfaceL(db.interfaceLang)
    elseif arg1 == "Blizzard_GamepadActionBars" or arg1 == "AutoBar" then
      if ns._buttons then ns._buttons.markCollectDue() end
      ns.Refresh()
    end
  elseif event == "PLAYER_LOGIN" then
    if ns._buttons then ns._buttons.collect() end
    if db.skipUtilityBars == false then if ns._buttons then ns._buttons.collectPet() end end
    if ns.HookTooltips then ns.HookTooltips() end
    for _, e in ipairs(UPDATE_EVENTS) do register(e) end
    for _, e in ipairs(RESET_EVENTS) do register(e) end
    register("SPELL_TEXT_UPDATE")
    -- The weapon's numbers change with gear, forms and buffs; these say so for the player.
    -- A seal cast says which seal Judgement unleashes where the buffs cannot be read.
    for _, e in ipairs({ "UNIT_AURA", "UNIT_PET", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_DAMAGE",
      "UNIT_ATTACK_SPEED", "UNIT_RANGEDDAMAGE", "UNIT_MAXHEALTH", "UNIT_SPELLCAST_SUCCEEDED",
      "UNIT_POWER_UPDATE", "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER" }) do
      if type(frame.RegisterUnitEvent) == "function" then
        -- the target's attack speed too, for a reduction of its attack power per hit
        pcall(frame.RegisterUnitEvent, frame, e, "player", e == "UNIT_ATTACK_SPEED" and "target" or nil)
      else
        register(e)
      end
    end
    for i = 1, 2 do
      local bar = (i == 1) and PetActionBar or PetActionBarFrame
      if type(bar) == "table" and type(bar.HookScript) == "function" then
        pcall(bar.HookScript, bar, "OnShow", function() ns.Refresh() end)
      end
    end
    register("PLAYER_TARGET_CHANGED")
    -- Shift/Ctrl/Alt can swap what a button holds (a modifier-driven bar page, a [mod:shift] macro) without any
    -- bar event: redraw on the key change, and once more when the swap has settled.
    register("MODIFIER_STATE_CHANGED")
    -- the selected target's combo points: the events that say they changed. On clients that
    -- fire a unit variant of COMBO_POINTS / COMBO_TARGET_CHANGED, RegisterEvent still receives
    -- the event name; the payload is guarded as secret before anything is read from it.
    register("COMBO_POINTS")
    register("COMBO_TARGET_CHANGED")
    readBonus()
    readWeapon()
    readTargetSpeed()
    ns.Refresh()
  elseif event == "PLAYER_TARGET_CHANGED" then
    readTargetSpeed()
    if ns.RefreshFinishers then ns.RefreshFinishers() end
  elseif event == "PLAYER_LEVEL_UP" then
    if not isSecret(arg1) and type(arg1) == "number" and arg1 > 0 and arg1 == arg1 and arg1 < math.huge then
      bonus.level = arg1
      bonus.levelPin = arg1
    end
    ns.Refresh()
  elseif event == "COMBO_POINTS" or event == "COMBO_TARGET_CHANGED" then
    if not isSecret(arg1) then if ns.RefreshFinishers then ns.RefreshFinishers() end end
  elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT" or event == "UNIT_MAXPOWER" then
    -- the payload's powerType is a cstring ("COMBO_POINTS"), never the numeric enum the
    -- UnitPower API takes; unreadable arguments are rejected before any comparison
    if not isSecret(arg1) and not isSecret(arg2) and arg1 == "player" and arg2 == COMBO_EVENT_TOKEN then
      if ns.RefreshFinishers then ns.RefreshFinishers() end
    end
  elseif event == "MODIFIER_STATE_CHANGED" then
    -- Ignore Shift/Ctrl/Alt pressed while typing in chat or an edit box.
    if type(GetCurrentKeyBoardFocus) == "function" then
      local okF, focus = pcall(GetCurrentKeyBoardFocus)
      if okF and not isSecret(focus) and focus ~= nil then return end
    end
    ns.Refresh()
    if C_Timer and type(C_Timer.After) == "function" and not frame._modPending then
      frame._modPending = true
      if not frame._modFn then
        frame._modFn = function()
          frame._modPending = false
          ns.Refresh()
        end
      end
      C_Timer.After(0.3, frame._modFn)
    end
  elseif event == "SPELL_TEXT_UPDATE" then
    if not isSecret(arg1) and type(arg1) == "number" then
      local e1 = parsedCache[arg1]
      if e1 then e1.due = 0 end
      consumableMemo[arg1] = nil -- do not keep a pre-load `false` consumable verdict for 30 s
      sealCast.isSeal[arg1] = nil
      local ov = overrideMemo[arg1]
      if ov then
        local e2 = parsedCache[ov]
        if e2 then e2.due = 0 end
        sealCast.isSeal[ov] = nil
      end
      if ns._core and ns._core.itemViewMemo then
        for id, saved in pairs(ns._core.itemViewMemo) do
          if saved.spellID == arg1 or (ov and saved.spellID == ov) then
            ns._core.itemViewMemo[id] = nil
            ns._core.itemViewCount = math.max(0, (ns._core.itemViewCount or 1) - 1)
          end
        end
      end
      sealCast.checkedAt = nil
    end
    ns.Refresh()
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if not isSecret(arg1) and arg1 == "player" and not isSecret(arg3) and type(arg3) == "number" then
      if noteSealCast(arg3) then
        ns.Refresh()
      else
        ns._requestStatUpdate()
      end
    end
  elseif event == "UNIT_PET" then
    if not isSecret(arg1) and arg1 == "player" then
      ns.Refresh()
    end
  elseif event == "UNIT_AURA" or event == "UNIT_ATTACK_POWER" or event == "UNIT_RANGED_ATTACK_POWER"
    or event == "UNIT_DAMAGE" or event == "UNIT_ATTACK_SPEED" or event == "UNIT_RANGEDDAMAGE" or event == "UNIT_MAXHEALTH" then
    if not isSecret(arg1) and arg1 == "player" then
      if event == "UNIT_AURA" then sealCast.checkedAt = nil end
      ns._requestStatUpdate()
    elseif event == "UNIT_ATTACK_SPEED" and not isSecret(arg1) and arg1 == "target" then
      readTargetSpeed()
      ns._requestStatUpdate()
    end
  elseif event == "PET_BAR_UPDATE" then
    -- collectPetButtons only grows. The skip has to drop a bar the event just found.
    if db and db.skipUtilityBars ~= false then
      if ns._buttons then ns._buttons.clearPet() end
    elseif db then
      if ns._buttons then ns._buttons.collectPet() end
    end
    ns.Refresh()
  else
    if event == "UPDATE_SHAPESHIFT_FORM" then
      weaponStats.form = nil
      for k in pairs(overrideMemo) do overrideMemo[k] = nil end
      for _, entry in pairs(parsedCache) do entry.due = 0 end
      sealCast.checkedAt = nil
      if ns._buttons and ns._buttons.clearSlotMemo then ns._buttons.clearSlotMemo() end
    elseif isReset[event] then
      clearCache()
    end
    if event == "UPDATE_OVERRIDE_ACTIONBAR" or event == "UPDATE_VEHICLE_ACTIONBAR" then
      if ns._buttons then ns._buttons.clearSlotMemo(nil, true); ns._buttons.collect(); ns._buttons.stampChanged() end
    elseif event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED" or event == "UPDATE_BONUS_ACTIONBAR" then
      if ns._buttons then
        if event == "ACTIONBAR_SLOT_CHANGED" then
          if not isSecret(arg1) and type(arg1) == "number" then ns._buttons.clearSlotMemo(arg1) end
        else
          ns._buttons.clearSlotMemo(nil, true)
        end
        ns._buttons.stampChanged()
      end
    end
    -- out of combat the target's speed can be read again, and bars that were put off until the fight ended exist
    if event == "PLAYER_REGEN_ENABLED" then readTargetSpeed(); if ns._buttons then ns._buttons.markCollectDue() end end
    if event == "PLAYER_ENTERING_WORLD" or event == "ACTIONBAR_PAGE_CHANGED" or event == "UPDATE_BONUS_ACTIONBAR" or event == "PET_BAR_UPDATE" then
      if ns._buttons then ns._buttons.markCollectDue() end
    end
    ns.Refresh()
  end
end)
if BIT.Perf then BIT.Perf.Watch(frame, "OnEvent", "SpellDamageInfo") end
