-- UsefulPlatesAndTooltips: the short version of the big settings pages.
-- Copyright (c) 2026 Ironship. GPL-3.0-or-later, see LICENSE.
--
-- The pages below have 18 to 90 options; most people change a handful of them. Such a page opens with just those, in
-- the same order everywhere (where, what, how it looks, the kill icon), and a button shows the rest. Nothing is taken
-- away: search finds every option and opens the full page for one that is not listed here.
-- An option that does nothing at the moment (its parent is off, the client or class lacks it) is left out as well.

local _, BIT = ...
local Reg = BIT and BIT.SettingsRegistry
if not Reg then return end

-- One switch for the whole addon, so it lives with the shared look; the DoT, cast and heal pages show it too.
if BIT.LiquidFX then
  Reg.RegisterOption({
    id = "style.liquid",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "checkbox",
    label = "Liquid animations",
    tooltip = "DoTs, casts, incoming heals and absorb shields flow as living liquids in the look of their school: fire flickers, frost creeps, blood beats and gushes. Ticks and hits rock them. One switch for the target, focus and player frames and nameplates. It replaces the fill styles and the single effects (shine, spark, stripes), keeps the particles' icons (blood drops, skulls, flames, snowflakes, green pluses, shields), and stays still while reduced motion is on.",
    keywords = { "liquid", "fluid", "animation", "animated", "smooth animated bars", "wave", "juicy", "fx" },
    get = function() return BIT.LiquidFX.Wanted() end,
    set = function(v) BIT.LiquidFX.SetOn(v) end,
  })
  Reg.RegisterOption({
    id = "style.liquidStrength",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "slider",
    label = "Liquid wave strength",
    tooltip = "How far the front of a liquid swings and how hard ticks and hits rock it. At 0 it flows with a straight, calm front.",
    keywords = { "liquid", "wave", "strength", "calm", "splash", "intensity", "animation" },
    min = 0, max = 100, step = 5, suffix = "%", indent = 1,
    disabled = function() return not BIT.LiquidFX.On() end,
    get = function() return BIT.LiquidFX.Strength() end,
    set = function(v) BIT.LiquidFX.SetStrength(v) end,
  })
  Reg.RegisterOption({
    id = "style.liquidPlates",
    pageId = "overview.appearance",
    sectionId = "shared_basics",
    type = "slider",
    label = "Liquids on nameplates at once",
    tooltip = "Every DoT, cast, heal or shield on a nameplate is a liquid of its own. The ones over this number keep their flat fill. Lower it if many enemies cost you frames; your target, focus and own frame are not counted.",
    keywords = { "liquid", "nameplate", "limit", "performance", "fps", "animation" },
    min = 0, max = 24, step = 1, indent = 1,
    disabled = function() return not BIT.LiquidFX.On() end,
    get = function() return BIT.LiquidFX.PlateLimit() end,
    set = function(v) BIT.LiquidFX.SetPlateLimit(v) end,
  })
end

Reg.SetEssentials("healthbars.dots", {
  { title = "Where to Show", layout = "grid2",
    "dotinfo.showMarkers", "dotinfo.targetMarkers", "dotinfo.partyDots", "dotinfo.execShow",
    "dotinfo.nameplateMode", "dotinfo.focusMode" },
  { title = "Look & Animations",
    "style.liquid", "style.liquidStrength", "dotinfo.particlesFx", "dotinfo.fillTexture", "dotinfo.dotColors", "dotinfo.fillOpacity", "dotinfo.outlineStyle",
    "dotinfo.showLabel" },
  { title = "Kill Icon",
    "dotinfo.showSkull", "dotinfo.skullIcon", "dotinfo.skullSize", "dotinfo.killMargin",
    { "dotinfo.plateIcon", "Nameplate kill icon" }, { "dotinfo.nameplateIconSize", "Nameplate kill icon size" } },
})

Reg.SetEssentials("healthbars.cast", {
  { title = "Where to Show", layout = "grid2",
    "castpred.showMarker", "castpred.showTargetFrame", "castpred.showFocusFrame", "castpred.showPartyFrames",
    "castpred.showRaidFrames", "castpred.showManaCost", "castpred.nameplateMode" },
  { title = "Look & Animations",
    "style.liquid", "style.liquidStrength", "castpred.particlesFx", "castpred.castTexture", "castpred.fillColor", "castpred.fillOpacity", "castpred.outlineStyle",
    "castpred.showLabel" },
  { title = "Kill Icon",
    "castpred.showKillIcon", "castpred.killIconSize", "castpred.finisherPreview" },
})

Reg.SetEssentials("healthbars.heals", {
  { title = "Where to Show", layout = "grid2",
    "heals.player", "heals.target", "heals.party", "heals.raid", "heals.nameplates", "heals.focus" },
  { title = "Behavior & Heals Over Time", layout = "grid2",
    "heals.allHealers", "heals.showOthers", "heals.showHots", "heals.showFood", "heals.showDrink", "heals.overheal" },
  { title = "Look & Animations", flatOnly = { ["heals.fillTexture"] = true }, -- nameplates and groups still use it
    "style.liquid", "style.liquidStrength", "heals.particlesFx", "heals.fillTexture", "heals.fillColor", "heals.fillOpacity", "heals.showText" },
})

Reg.SetEssentials("healthbars.shields", {
  { title = "Where to Show", layout = "grid2",
    "shields.player", "shields.target", "shields.party", "shields.raid", "shields.nameplates", "shields.focus" },
  { title = "Look & Animations", flatOnly = { ["shields.fillTexture"] = true }, -- party and raid frames still use it
    "style.liquid", "style.liquidStrength", "shields.shieldFx", "shields.weakenedSoul", "shields.fillTexture", "shields.absorbColor", "shields.overlayAlpha",
    "shields.showNumber" },
})

Reg.SetEssentials("actionbars.numbers", {
  { title = "Numbers on Action Buttons",
    "sdi.button", "sdi.size", "sdi.position" },
  { title = "What to Show on Buttons", layout = "grid2",
    "sdi.showDamage", "sdi.showDot", "sdi.showHeal", "sdi.showHot", "sdi.showMana", "sdi.showAbsorb" },
  { title = "Calculations & Cast History",
    "sdi.weapon", "sdi.useHistory", "actionbars.rangeDimIcons" },
})

Reg.SetEssentials("actionbars.glow", {
  { title = "Trigger Groups & Thresholds", layout = "grid2",
    "glow.hp", "glow.heal", "glow.reactive", "glow.dispel", "glow.kill", "glow.combatOnly" },
  { title = "Glow Style & Colors",
    "glow.style", "glow.size", "glow.opacity" },
})

Reg.SetEssentials("tooltips.stats", {
  { title = "In the Item's Tooltip",
    "stats.compare", "stats.worth", "stats.specs", "stats.icons", "stats.detail" },
  { title = "Specs to Rate",
    "stats.specFilter" },
})

Reg.SetEssentials("hud.icehud", {
  { title = "Where to Show", layout = "grid2",
    "icehud.player_enabled", "icehud.target_enabled", "icehud.focus_enabled", "icehud.targettarget_enabled" },
  { title = "Target Bar", layout = "grid2",
    "icehud.target_dot", "icehud.target_cast", "icehud.target_skull", "icehud.target_incoming" },
  { title = "Kill Icon",
    "icehud.skullSize", "icehud.testBtn" },
})

-- What a liquid draws by itself. These stay as they are in the saved settings and come back when liquids are off.
Reg.SetLiquidReplaces({
  "dotinfo.fillTexture", "dotinfo.segmentDividers", "dotinfo.showSpark", "dotinfo.showShine", "dotinfo.shineInterval",
  "dotinfo.scrollStripes", "dotinfo.wavyFront", "dotinfo.plateFillTexture",
  "castpred.castTexture", "castpred.channelTexture",
})
