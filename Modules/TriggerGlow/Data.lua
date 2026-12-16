-- UsefulPlatesAndTooltips module TriggerGlow: the spells that get a glow, and what opens the window for each.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- The ids are the ranks of Forever build 1.60.1 as the client's own spell descriptions list them (the
-- player's /sdi dump of every language; the wording is the source of each condition below). A rank that is
-- missing here is still found by its name (Core.lua matches the client's name of the first id), so a build
-- that adds a rank does not need a data change.
--
-- group "hp":       a target at or below a share of its health opens the window (Execute, Hammer of Wrath);
--                   "enemy" targets an attackable unit, the share is a setting (executePct, default 20).
-- group "heal":     a friendly target below a share of its health (Divine Grace, "below 50% Health", not on
--                   yourself); the share is a setting (healPct).
-- group "reactive": the game itself says when the spell can be cast (an Overpower after a dodge, a Revenge
--                   after a block, dodge or parry, a Victory Rush after a kill): C_Spell.IsSpellUsable.
--
-- group "dispel":   the target carries an effect this spell can remove (Dispel Magic, Cure Disease, Cleanse, Remove
--                   Curse, ...). The aura is not readable from addon code in a fight, so the game's own aura
--                   container does the matching (Core.lua, updateDispel): `dispel.friend` lists the dispel types
--                   (Magic, Curse, Disease, Poison) of the harmful effects on a friendly target, `dispel.enemy` those of
--                   the beneficial effects on an enemy (Dispel Magic and Purge take buffs off enemies).
--
-- group "kill":     not a rule of this table: any spell on a bar whose direct damage CastPrediction can price glows
--                   while the target's health is at or below that damage (Core.lua, updateKill). This is what a
--                   Shadow Word: Death (401955, 1309595, 1309633, 1309635, 1309636) gets: its description in this
--                   build has no health condition (damage, and a backlash when the target survives), so no rule.

local _, BIT = ...
local ns = BIT.Module("TriggerGlow")

ns.GROUPS = {
  { id = "hp", label = "Execute-type spells", colorKey = "hpColor", enableKey = "hp" },
  { id = "heal", label = "Heal for a low-health friend", colorKey = "healColor", enableKey = "heal" },
  { id = "reactive", label = "Reactive spells", colorKey = "reactiveColor", enableKey = "reactive" },
  { id = "dispel", label = "Dispel and cure", colorKey = "dispelColor", enableKey = "dispel" },
  { id = "kill", label = "Lethal damage", colorKey = "killColor", enableKey = "kill" },
}

local CLASSIC_RULES = {
  {
    key = "execute", group = "hp", label = "Execute", target = "enemy", pctKey = "executePct",
    ids = { 5308, 20658, 20660, 20661, 20662 },
    note = "Only usable on enemies that have 20% or less health.",
  },
  {
    key = "hammerOfWrath", group = "hp", label = "Hammer of Wrath", target = "enemy", pctKey = "executePct",
    ids = { 24239, 24274, 24275 },
    note = "Only usable on enemies that have 20% or less health.",
  },
  {
    key = "divineGrace", group = "heal", label = "Divine Grace", target = "friend", pctKey = "healPct", notSelf = true,
    ids = { 1277370, 1277371, 1277372, 1277374, 1277376, 1277377, 1277378 },
    note = "Heals a friendly target below 50% health; cannot be cast on yourself.",
  },
  {
    key = "overpower", group = "reactive", label = "Overpower",
    ids = { 7384, 7887, 11584, 11585 },
    note = "Only usable after the target dodges.",
  },
  {
    key = "revenge", group = "reactive", label = "Revenge",
    ids = { 6572, 6574, 7379, 11600, 11601, 25288 },
    note = "Only usable after you block, dodge or parry.",
  },
  {
    key = "mongooseBite", group = "reactive", label = "Mongoose Bite",
    ids = { 1495, 14269, 14270, 14271 },
    note = "Only usable after you dodge.",
  },
  {
    key = "counterattack", group = "reactive", label = "Counterattack",
    ids = { 19306, 20909, 20910, 1242634 },
    note = "Only usable after you parry.",
  },
  {
    key = "victoryRush", group = "reactive", label = "Victory Rush",
    ids = { 402927 },
    note = "Only usable within 20 seconds after you kill an enemy that gives experience or honor.",
  },
  {
    key = "dispelMagic", group = "dispel", label = "Dispel Magic", ids = { 527, 988 },
    dispel = { friend = { "Magic" }, enemy = { "Magic" } },
    note = "Glows while your friendly target has a Magic debuff, or your enemy target a Magic buff.",
  },
  {
    key = "purge", group = "dispel", label = "Purge", ids = { 370, 8012 },
    dispel = { enemy = { "Magic" } },
    note = "Glows while your enemy target has a Magic buff.",
  },
  {
    key = "cureDisease", group = "dispel", label = "Cure Disease / Abolish Disease", ids = { 528, 2870, 552 },
    dispel = { friend = { "Disease" } },
    note = "Glows while your friendly target has a disease.",
  },
  {
    key = "purify", group = "dispel", label = "Purify", ids = { 1152 },
    dispel = { friend = { "Disease", "Poison" } },
    note = "Glows while your friendly target has a disease or poison.",
  },
  {
    key = "cleanse", group = "dispel", label = "Cleanse", ids = { 4987 },
    dispel = { friend = { "Disease", "Poison", "Magic" } },
    note = "Glows while your friendly target has a disease, poison or Magic debuff.",
  },
  {
    key = "curePoison", group = "dispel", label = "Cure Poison / Abolish Poison", ids = { 526, 8946, 2893 },
    dispel = { friend = { "Poison" } },
    note = "Glows while your friendly target is poisoned.",
  },
  {
    key = "removeCurse", group = "dispel", label = "Remove Curse", ids = { 475, 2782 },
    dispel = { friend = { "Curse" } },
    note = "Glows while your friendly target has a curse.",
  },
}

local RETAIL_RULES = {
  {
    key = "execute", group = "hp", label = "Execute", target = "enemy", pctKey = "executePct",
    ids = { 5308, 163201, 280735 },
    note = "Only usable on enemies that have 20% or less health.",
  },
  {
    key = "hammerOfWrath", group = "hp", label = "Hammer of Wrath", target = "enemy", pctKey = "executePct",
    ids = { 24275 },
    note = "Only usable on enemies that have 20% or less health.",
  },
  {
    key = "killShot", group = "hp", label = "Kill Shot", target = "enemy", pctKey = "executePct",
    ids = { 53351 },
    note = "Only usable on enemies that have 20% or less health.",
  },
  {
    key = "victoryRush", group = "reactive", label = "Victory Rush",
    ids = { 34428 },
    note = "Only usable within 20 seconds after you kill an enemy.",
  },
  {
    key = "purify", group = "dispel", label = "Purify", ids = { 527 },
    dispel = { friend = { "Magic", "Disease" } },
    note = "Glows while your friendly target has a Magic debuff or disease.",
  },
  {
    key = "purifyDisease", group = "dispel", label = "Purify Disease", ids = { 213634 },
    dispel = { friend = { "Disease" } },
    note = "Glows while your friendly target has a disease.",
  },
  {
    key = "dispelMagic", group = "dispel", label = "Dispel Magic", ids = { 528 },
    dispel = { enemy = { "Magic" } },
    note = "Glows while your enemy target has a Magic buff.",
  },
  {
    key = "purge", group = "dispel", label = "Purge", ids = { 370, 378773 },
    dispel = { enemy = { "Magic" } },
    note = "Glows while your enemy target has a Magic buff.",
  },
  {
    key = "cleanseSpirit", group = "dispel", label = "Cleanse Spirit", ids = { 51886 },
    dispel = { friend = { "Curse" } },
    note = "Glows while your friendly target has a curse.",
  },
  {
    key = "purifySpirit", group = "dispel", label = "Purify Spirit", ids = { 77130 },
    dispel = { friend = { "Curse", "Magic" } },
    note = "Glows while your friendly target has a curse or Magic debuff.",
  },
  {
    key = "cleanse", group = "dispel", label = "Cleanse", ids = { 4987 },
    dispel = { friend = { "Disease", "Poison", "Magic" } },
    note = "Glows while your friendly target has a disease, poison or Magic debuff.",
  },
  {
    key = "cleanseToxins", group = "dispel", label = "Cleanse Toxins", ids = { 213644 },
    dispel = { friend = { "Disease", "Poison" } },
    note = "Glows while your friendly target has a disease or poison.",
  },
  {
    key = "naturesCure", group = "dispel", label = "Nature's Cure", ids = { 88423 },
    dispel = { friend = { "Curse", "Magic", "Poison" } },
    note = "Glows while your friendly target has a curse, poison or Magic debuff.",
  },
  {
    key = "removeCorruption", group = "dispel", label = "Remove Corruption", ids = { 2782 },
    dispel = { friend = { "Curse", "Poison" } },
    note = "Glows while your friendly target has a curse or poison.",
  },
  {
    key = "removeCurse", group = "dispel", label = "Remove Curse", ids = { 475 },
    dispel = { friend = { "Curse" } },
    note = "Glows while your friendly target has a curse.",
  },
  {
    key = "spellsteal", group = "dispel", label = "Spellsteal", ids = { 30449 },
    dispel = { enemy = { "Magic" } },
    note = "Glows while your enemy target has a Magic buff.",
  },
  {
    key = "detox", group = "dispel", label = "Detox", ids = { 218164 },
    dispel = { friend = { "Disease", "Poison" } },
    note = "Glows while your friendly target has a disease or poison.",
  },
  {
    key = "detoxMistweaver", group = "dispel", label = "Detox (Mistweaver)", ids = { 115450 },
    dispel = { friend = { "Disease", "Poison", "Magic" } },
    note = "Glows while your friendly target has a disease, poison or Magic debuff.",
  },
  {
    key = "naturalize", group = "dispel", label = "Naturalize", ids = { 360823 },
    dispel = { friend = { "Magic", "Poison" } },
    note = "Glows while your friendly target has a poison or Magic debuff.",
  },
  {
    key = "expunge", group = "dispel", label = "Expunge", ids = { 365585 },
    dispel = { friend = { "Poison" } },
    note = "Glows while your friendly target is poisoned.",
  },
  {
    key = "cauterizingFlame", group = "dispel", label = "Cauterizing Flame", ids = { 374251 },
    dispel = { friend = { "Disease", "Poison", "Curse" } },
    note = "Glows while your friendly target has a disease, poison or curse.",
  },
  {
    key = "consumeMagic", group = "dispel", label = "Consume Magic", ids = { 278326 },
    dispel = { enemy = { "Magic" } },
    note = "Glows while your enemy target has a Magic buff.",
  },
  {
    key = "tranquilizingShot", group = "dispel", label = "Tranquilizing Shot", ids = { 19801 },
    dispel = { enemy = { "Magic" } },
    note = "Glows while your enemy target has a Magic buff.",
  },
}

ns.RULES = (BIT.IsRetail and BIT.IsRetail()) and RETAIL_RULES or CLASSIC_RULES

-- id -> rule, and key -> rule.
ns.ById, ns.ByKey = {}, {}
for _, rule in ipairs(ns.RULES) do
  ns.ByKey[rule.key] = rule
  for _, id in ipairs(rule.ids) do ns.ById[id] = rule end
end
