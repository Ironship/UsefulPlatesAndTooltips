-- DoesItDiePlus: what the talents of WoW: Forever add to the numbers of your spells.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- TalentModsData.lua (generated from the client's tables) lists every talent that raises damage or healing: for the
-- spell ids or schools it reaches and the percent each rank adds. This file turns that into one answer: the
-- percent your talents add to one spell's direct part or periodic part, read from the ranks the talent tree reports.
-- Retail gets 0 (its descriptions already hold the talents). Forever 1.60's descriptions hold them too (measured on
-- build 1.60.1), so SpellDamageInfo/CastPrediction stand down there as well and use this table only on Classic Era.
--
--   BIT.TalentMods.Percent(spellID, school, part, isHeal, skipSchool) -> fraction (0.1 = +10%), notes
--     part: "d" the direct damage or healing, "o" the damage or healing over time.
--     school: "fire", "shadow"..., for a damage spell; the school talents ("Moonfury") only reach damage.
--     skipSchool: true when character-sheet weapon damage already holds school-wide modifiers (e.g. Naturalist).
--   BIT.TalentMods.Invalidate() drops the cached answers (the talents changed).
--   BIT.TalentMods.RankProvider(talentSpellID, name) -> rank or nil: set by CastPrediction's tree reader.

local _, BIT = ...
BIT = BIT or {}

local TM = {}
BIT.TalentMods = TM

local SCHOOL_BIT = { physical = 1, holy = 2, fire = 4, nature = 8, frost = 16, shadow = 32, arcane = 64 }

local isSecret = BIT.IsSecret

-- Cached client/class helpers from Core/Init.lua.
local isRetail = BIT.IsRetail
local playerClass = BIT.PlayerClass

-- "769,779-780,9754" -> { [769] = true, [779] = true, [780] = true, [9754] = true }, built once per list.
local setCache = {}
local function idSet(list)
  local set = setCache[list]
  if set then return set end
  set = {}
  for token in list:gmatch("[^,]+") do
    local a, b = token:match("^(%d+)%-(%d+)$")
    if a then
      for id = tonumber(a), tonumber(b) do set[id] = true end
    else
      local id = tonumber(token)
      if id then set[id] = true end
    end
  end
  setCache[list] = set
  return set
end

-- A combined school takes what any of its parts takes.
local COMPOUND = {
  frostfire = { "fire", "frost" }, spellfire = { "arcane", "fire" }, spellfrost = { "arcane", "frost" },
  shadowfrost = { "shadow", "frost" }, shadowflame = { "shadow", "fire" }, chimeral = { "arcane", "fire", "frost" },
  chaos = { "physical", "holy", "fire", "nature", "frost", "shadow", "arcane" },
}

-- A mask holds the school: every power of two in `mask` is a school, `school` is a name ("frostfire" is two).
local function maskHas(mask, school)
  local function has(bitValue) return bitValue and math.floor(mask / bitValue) % 2 == 1 end
  local parts = COMPOUND[school]
  if not parts then return has(SCHOOL_BIT[school]) end
  for _, part in ipairs(parts) do
    if has(SCHOOL_BIT[part]) then return true end
  end
  return false
end

local answers = {}
local cachedActiveTalents
function TM.Invalidate()
  answers = {}
  cachedActiveTalents = nil
end

local function rankOf(talent)
  local provider = TM.RankProvider
  if type(provider) ~= "function" then return nil end
  local ok, rank = pcall(provider, talent.id, talent.en)
  if ok and type(rank) == "number" and not isSecret(rank) then return rank end
  return nil
end

-- The talents the player has: { talent, rank } for every listed talent of the class with at least one rank.
-- Cached until TM.Invalidate() so cold spell lookups share one pass over the talent list.
local function activeTalents()
  if cachedActiveTalents then return cachedActiveTalents end
  local class = playerClass()
  local data = BIT.TalentModData and BIT.TalentModData[class]
  if not data then return {} end
  local list = {}
  local hasProvider = type(TM.RankProvider) == "function"
  for _, talent in ipairs(data) do
    local forced = BIT.TalentModForce and BIT.TalentModForce[talent.id]
    local rank = rankOf(talent)
    if forced == "off" then rank = 0 elseif forced == "max" then rank = talent.max end
    if rank and rank > 0 then list[#list + 1] = { talent = talent, rank = math.min(rank, talent.max) } end
  end
  -- Never freeze an empty read (transient provider failure or CastPrediction off: no talent
  -- events reach TM.Invalidate then); the per-spell answers cache still avoids repeated scans.
  if hasProvider and #list > 0 then cachedActiveTalents = list end
  return list
end

function TM.Percent(spellID, school, part, isHeal, skipSchool)
  if (BIT.DescriptionHasStats and BIT.DescriptionHasStats()) or isRetail() then return 0 end
  local key = tostring(spellID) .. "|" .. tostring(school) .. "|" .. tostring(part) .. "|" .. tostring(isHeal)
    .. (skipSchool and "|ns" or "")
  local hit = answers[key]
  if hit then return hit[1], hit[2] end
  -- Spell-mod damage/healing bonuses multiply with each other (10% x 10% x 3% = x1.10 x1.10 x1.03,
  -- not 1 + 0.10 + 0.10 + 0.03), matching the client's own tooltip stacking measured on Forever.
  local mult, notes = 1, {}
  for _, active in ipairs(activeTalents()) do
    local talent, rank = active.talent, active.rank
    for _, mod in ipairs(talent.mods) do
      local applies = false
      if mod.k == "s" then
        applies = not skipSchool and not isHeal and type(school) == "string" and maskHas(mod.m, school)
      elseif mod.k == part or mod.k == "b" then
        applies = type(spellID) == "number" and idSet(mod.ids)[spellID] or false
      end
      if applies then
        local percent = mod.p[math.min(rank, #mod.p)] or 0
        if percent ~= 0 then
          mult = mult * (1 + percent / 100)
          notes[#notes + 1] = string.format("%s %d/%d +%g%%", talent.en, rank, talent.max, percent)
        end
      end
    end
  end
  local total = math.floor((mult - 1) * 1000000 + 0.5) / 1000000
  local text = table.concat(notes, ", ")
  answers[key] = { total, text }
  return total, text
end

-- A short list of what is read for the class (for /upt probes): talent, rank and percent at that rank.
function TM.Describe()
  local lines = {}
  local class = playerClass()
  local data = BIT.TalentModData and BIT.TalentModData[class]
  if not data then return { "no talent data for class " .. tostring(class) } end
  for _, talent in ipairs(data) do
    local rank = rankOf(talent)
    lines[#lines + 1] = string.format("%s: rank %s/%d", talent.en, rank and tostring(rank) or "?", talent.max)
  end
  return lines
end

-- Invalidation must not depend on CastPrediction's frame: when CastPrediction is disabled, its
-- event frame is unregistered, and a frozen TM cache would serve stale talents to the rest.
do
  local ok, f = pcall(CreateFrame, "Frame")
  if ok and f and type(f.RegisterEvent) == "function" and type(f.SetScript) == "function" then
    for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_TALENT_UPDATE", "SPELLS_CHANGED", "TRAIT_CONFIG_UPDATED",
      "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_ENTERING_WORLD" }) do
      pcall(f.RegisterEvent, f, e)
    end
    local pruned = false
    f:SetScript("OnEvent", function(_, event)
      if not pruned and type(BIT.TalentModData) == "table" then
        local cls = playerClass()
        if type(cls) == "string" and BIT.TalentModData[cls] ~= nil then
          for k in pairs(BIT.TalentModData) do
            if k ~= cls then BIT.TalentModData[k] = nil end
          end
          pruned = true
        end
      end
      if event == "PLAYER_LOGIN" then return end
      TM.Invalidate()
      -- NodeRank (RankProvider) also memoizes the talent tree for 300 s; clear that snapshot too.
      local cns = type(BIT.Module) == "function" and BIT.Module("CastPrediction") or nil
      if cns and cns.Talents and type(cns.Talents.InvalidateTreeOnly) == "function" then
        cns.Talents.InvalidateTreeOnly()
      end
    end)
  end
end
