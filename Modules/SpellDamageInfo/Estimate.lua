-- UsefulPlatesAndTooltips module SpellDamageInfo: adapted from SpellDamageInfo/Estimate.lua at 8269edd.
-- Maintained directly in this module.
-- SpellDamageInfo: the optional spell-power estimate (the client's own shares, Classic's rules
-- where it has none) and the button value.
-- Copyright (c) 2026 Ironship. MIT licence, see LICENSE.
-- Pure Lua 5.1, no game API.

local _, BIT = ...
-- Inside UsefulPlatesAndTooltips its own namespace; loaded on its own, the addon's table as before.
local ns = BIT and BIT.Module and BIT.Module("SpellDamageInfo") or BIT or {}

local Estimate = {}
ns.Estimate = Estimate

-- Index of each school for GetSpellBonusDamage(school).
local SCHOOL_INDEX = { holy = 2, fire = 3, nature = 4, frost = 5, shadow = 6, arcane = 7 }
Estimate.SCHOOL_INDEX = SCHOOL_INDEX

-- The schools a combined school is made of; it takes the highest of their bonuses.
-- Chimeral is checked against Arcane, Fire and Frost (Balefire Bolt's description).
local COMPOUND = {
  frostfire = { 3, 5 }, spellfire = { 7, 3 }, spellfrost = { 7, 5 }, shadowfrost = { 6, 5 },
  shadowflame = { 6, 3 }, chimeral = { 7, 3, 5 }, chaos = { 2, 3, 4, 5, 6, 7 },
  astral = { 4, 7 }, radiant = { 2, 3 }, plague = { 4, 6 }, cosmic = { 2, 4, 6, 7 }, elemental = { 3, 4, 5 },
}

-- The spell-power bonus that applies to a school, from a table of GetSpellBonusDamage values
-- by index. A combined school (Frostfire, Spellfire, ...) takes the highest of its parts.
-- Physical damage (attack power) and unknown schools get none.
function Estimate.DamageBonus(school, bonusByIndex)
  if not school or not bonusByIndex then return nil end
  local parts = COMPOUND[school]
  if parts then
    local best
    for _, index in ipairs(parts) do
      local v = bonusByIndex[index]
      if v and (not best or v > best) then best = v end
    end
    return best
  end
  local index = SCHOOL_INDEX[school]
  return index and bonusByIndex[index] or nil
end

-- Classic's rules, for a spell SpellCoefficients does not have.
--   direct: cast time / 3.5, cast times under 1.5 sec (instants) count as 1.5, capped at 3.5 sec
--   over time: duration / 15, capped at 1
--   both in one spell: the two are split so the over-time part gets
--   b / (a + b) of the whole, i.e. direct a*a/(a+b), over time b*b/(a+b)
-- castTime and duration are in seconds. Returns the direct and over-time coefficients (or nil).
function Estimate.Coefficients(castTime, hasDirect, dotDuration)
  local a, b
  if hasDirect then
    local ct = castTime or 0
    if ct < 1.5 then ct = 1.5 end
    if ct > 3.5 then ct = 3.5 end
    a = ct / 3.5
  end
  if dotDuration and dotDuration > 0 then
    b = dotDuration / 15
    if b > 1 then b = 1 end
  end
  if a and b then
    return a * a / (a + b), b * b / (a + b)
  end
  return a, b
end

local function copyRange(r, add)
  return { min = r.min + add, max = r.max + add, added = add }
end

local function copyPeriodic(p, add)
  return { total = p.total + add, duration = p.duration, added = add }
end

-- The client's shares for a reading's two parts, from a SpellCoefficients entry (direct and over
-- time, keys dKey and oKey). A reading with one part takes the entry's one part whichever it is:
-- the text and the tables need not agree on which it is (Arcane Missiles reads as damage over time
-- and is a missile every second).
local function tableShares(coef, directPart, periodicPart, dKey, oKey)
  if type(coef) ~= "table" then return nil, nil end
  local d, o = coef[dKey], coef[oKey]
  if directPart and not periodicPart and d == nil and o ~= nil then return o, nil end
  if periodicPart and not directPart and o == nil and d ~= nil then return nil, d end
  return d, o
end

-- Numbers to show for a parsed description. castTime (seconds) may be nil when unknown; then
-- a part that needs it gets no estimate. damageBonus / healBonus nil or 0 means no estimate.
-- coef: the spell's entry in SpellCoefficients for the running client, or nil. With an entry the
-- shares are the entry's, and a part it has none for (damage an area trigger or a second spell
-- does, which the tables do not link) gets no estimate; without one, the rules above.
local function applyPair(view, parsed, castTime, coef, directPart, periodicPart, bonus, directKey, periodicKey, dKey, oKey)
  local usable = type(bonus) == "number" and bonus > 0
  local cDirect, cPeriodic
  if type(coef) == "table" then
    cDirect, cPeriodic = tableShares(coef, directPart, periodicPart, dKey, oKey)
    -- Generated coefficients sum distinct effects. Binding Heal has one heal per recipient,
    -- while the parsed range (and the tooltip/button value) is per recipient.
    if dKey == "h" and cDirect and parsed.healTargets then
      cDirect = cDirect / parsed.healTargets
    end
  elseif directPart and castTime == nil then
    usable = false
  elseif usable then
    cDirect, cPeriodic = Estimate.Coefficients(castTime, directPart ~= nil, periodicPart and periodicPart.duration)
  end
  if directPart then
    local add = (usable and cDirect) and bonus * cDirect or 0
    view[directKey] = copyRange(directPart, add)
    if add > 0 then view.estimated = true end
  end
  if periodicPart then
    local add = (usable and cPeriodic) and bonus * cPeriodic or 0
    view[periodicKey] = copyPeriodic(periodicPart, add)
    if add > 0 then view.estimated = true end
  end
end

local DOWNRANK_GRACE = 17
local DOWNRANK_STEP_PCT = 5
local DOWNRANK_FLOOR_PCT = 10

-- WoW: Forever downranking share for spell/healing power: full bonus for 0..17 levels after
-- learning a rank, -5% per level from 18 onward, down to a 10% floor at 35+ levels.
function Estimate.DownrankShare(spellLevel, playerLevel)
  if type(spellLevel) ~= "number" or type(playerLevel) ~= "number" then return 1 end
  if spellLevel ~= spellLevel or playerLevel ~= playerLevel then return 1 end
  if spellLevel <= 0 or playerLevel <= 0 or spellLevel == math.huge or playerLevel == math.huge then return 1 end
  local over = playerLevel - DOWNRANK_GRACE - spellLevel
  if over <= 0 then return 1 end
  local pct = 100 - over * DOWNRANK_STEP_PCT
  if pct < DOWNRANK_FLOOR_PCT then pct = DOWNRANK_FLOOR_PCT end
  return pct / 100
end

function Estimate.Apply(parsed, castTime, damageBonus, healBonus, coef, downrankShare)
  if not parsed then return nil end
  local view = { school = parsed.school, estimated = false }
  local scale = (type(downrankShare) == "number" and downrankShare > 0 and downrankShare < 1) and downrankShare or nil
  if scale then
    if type(damageBonus) == "number" then damageBonus = damageBonus * scale end
    if type(healBonus) == "number" then healBonus = healBonus * scale end
  end

  applyPair(view, parsed, castTime, coef, parsed.direct, parsed.dot, damageBonus, "direct", "dot", "d", "o")
  -- A transfer's two ends must stay equal (Drain Life damages and heals the same amount):
  -- the damage end gets no estimate (drain has no school), so the heal end gets none either.
  if parsed.transfer then
    if parsed.heal then view.heal = { min = parsed.heal.min, max = parsed.heal.max, added = 0 } end
    if parsed.hot then view.hot = { total = parsed.hot.total, duration = parsed.hot.duration, added = 0 } end
  else
    applyPair(view, parsed, castTime, coef, parsed.heal, parsed.hot, healBonus, "heal", "hot", "h", "ho")
  end
  -- A health cost and regeneration get no spell power: the description's own figures, as they
  -- are (a pet transfer's cost in healthCost, a transfer's flag beside its two ends)
  view.healthCost, view.petHeal, view.hp5, view.transfer = parsed.healthCost, parsed.petHeal, parsed.hp5, parsed.transfer
  view.healTargets = parsed.healTargets
  view.perTick = parsed.perTick
  if scale and view.estimated then view.downrankShare = scale end
  return view
end

-- The number for an action button. mode: "total" (average direct + everything over time),
-- "direct" (average direct only) or "off". ("dps" is the "total" sum of a view whose amounts Core's dpsView already
-- turned into rates, so it is not a mode here.) Damage wins over healing when a spell has both.
-- Returns value, "damage" | "heal"; or nil.
function Estimate.ButtonValue(view, mode)
  if not view or mode == "off" then return nil end
  if mode == "direct" then
    if view.direct then return (view.direct.min + view.direct.max) / 2, "damage" end
    if view.heal then return (view.heal.min + view.heal.max) / 2, "heal" end
    if view.mana then return (view.mana.min + view.mana.max) / 2, "mana" end
    return nil
  end
  if view.direct or view.dot then
    local v = 0
    if view.direct then v = v + (view.direct.min + view.direct.max) / 2 end
    if view.dot then v = v + view.dot.total end
    return v, "damage"
  end
  if view.heal or view.hot then
    local v = 0
    if view.heal then v = v + (view.heal.min + view.heal.max) / 2 end
    if view.hot then v = v + view.hot.total end
    return v, "heal"
  end
  -- A mana consumable's stated amount (average over a range, like healing).
  -- Damage and healing win over mana; a consumable view may still carry
  -- both amounts at once, and a spell may pair a health cost with a mana
  -- gain (Life Tap, read beside ButtonValue rather than through it).
  -- A drink's stated total over time counts like food's healing total.
  if view.mana or view.manaOverTime then
    local m, v = view.mana, nil
    if m and m.min and m.max then v = (m.min + m.max) / 2 end
    if view.manaOverTime then v = (v or 0) + view.manaOverTime.total end
    if v then return v, "mana" end
  end
  return nil
end

return Estimate
