![DoesItDiePlus Hero Banner](docs/images/hero-banner.png)

# DoesItDiePlus

_Formerly known as **Useful Plates and Tooltips**._

**DoesItDiePlus** is a standalone, modular combat HUD and tooltip suite built on top of the original [Does It Die](https://www.curseforge.com/wow/addons/does-it-die), expanded with cast and healing predictions, animated school-themed bar & resource FX, action bar numbers, reactive/lethal button glows, item upgrade evaluation, class resource & range tools, live art styles & style presets, and broad UI compatibility for **WoW: Forever** — plus an experimental **Retail (12.1.x / 12.2.x)** test build (see [RETAIL.md](RETAIL.md)).

Every module can be toggled independently and configured live from `/upt` (or `/usefulplates`).

> **Active development & bug fixes:** Many bugs fixed continuously — if something does not work as expected, just ask or open an issue!

***

![Combat Predictions and DoTs](docs/images/sec-predictions.png)

## Cast & Channel Prediction (`CastPrediction`)

Live damage markers on target, focus, party, raid, and nameplate health bars for direct casts and channeled damage spells across Mages, Warlocks, Balance Druids, Priests, Shamans, Hunters, and more:

*   Spell-power, talent tree, and aura-aware damage ranges with automatic non-crit hit calibration.
*   Shrinking real-time channel bar overlays (e.g., *Arcane Missiles*, *Mind Flay*), Rogue/Druid combo-point finisher previews, mana-cost bar segments, action-targeting (`softenemy`) support, **will-kill** skull/icon indicators, and automatic DoT-to-Cast kill suppression.
*   Smooth charge-up/fade-out transitions, landed cast flashes with school-themed spark bursts, and label modes for damage, range, percent of target health, or **damage per cost** (per mana, rage, focus or energy; higher is better).

![Cast Prediction and Action Bar Details](https://media.forgecdn.net/attachments/description/1724766/description_258418bc-5df1-4848-8310-e38a9258c9d9.png)

## DoTs, Bleeds & Poisons (`DoTInfo`)

Tracks your active DoTs on enemy nameplates and unit frames with remaining damage markers, kill indicators, and unified nameplate icon lanes:

*   **Rogues & Feral/Guardian Druids:** Tracks *Garrote*, *Rupture*, *Rake*, *Rip*, native **Lacerate** stacks, and all 5 ranks of *Deadly Poison* (plus Retail native poison/bleed aura overlays).

![Bleed and Poison Support](https://media.forgecdn.net/attachments/description/1724766/description_ea42d362-7036-453b-9129-33e09742c393.png)

*   **Hunters & Priests:** Improved DoT tracking for Hunter traps and shots alongside native **Devouring Plague** segments for Priests.

![Hunter Traps and Shots DoT Support](https://media.forgecdn.net/attachments/description/1724766/description_f9f92fcd-4bc0-4b4c-9e89-5dfc795f1dc3.png)

*   **Customizable Looks & Animations:** Switch globally between **Minimal**, **Classic**, and **Juicy** presets, **By effect type** / **Rainbow** / single-color DoT modes, and **80+ built-in bar fill patterns** (including live parallax-scrolling `fx_*` textures, Blizzard bar textures, and `LibSharedMedia-3.0`), plus school-themed 2D particles & floating icons, apply flashes/glint sweeps, optional spring-wave liquid front, secret-safe crisp bar text layering, and optional party DoT sharing.

## Shields & Incoming Heal Prediction (`ShieldsInfo` & `HealPrediction`)

*   **Shield Overlays (`ShieldsInfo`):** Remaining absorb amounts and centered absorb numbers across player, target, focus, target-of-target, party, raid, and nameplate health bars (combat-safe with secret HP/absorb values), plus absorb rim flashes, glass-shatter break shards, and a 15 s Priest **Weakened Soul** recovery bar on Classic/Forever.
*   **Incoming Heals (`HealPrediction`):** Client incoming-heal projection (`UnitGetIncomingHeals`), optional **All healers** band, targeted HoTs — including **Restoration Druid Bloom** (Forever) and **Lifebloom** expiry bloom (Retail), **Priest Holy Binding** self-heal prediction (Forever), **channeled heals** (*Penance*, *Mend Pet*, *Health Funnel*, *Tranquility*), and **aura-only HoTs** (*Contingency Plan*, Priest T2 8pc *Greater Heal Renew*, *Lightwell Renew*, *Rotmending*) — plus active **food/drink** (including percentage food in EN/DE/RU) health and mana projections across unit frames, pet, party, raid, and nameplates.

![Shields and Heals on Nameplates](https://media.forgecdn.net/attachments/description/1724766/description_907b1f29-ed5f-4c90-92a7-c1178a630c92.png)

![Shields and Heals on Unit Frames](https://media.forgecdn.net/attachments/description/1724766/description_8a7e0454-28a3-4795-9811-17b6800d5e87.png)

***

![Trigger Glow and Action Bars](docs/images/sec-glow.png)

## Action Bar Numbers & Tooltip Details (`SpellDamageInfo`)

Displays predicted direct damage, DoT totals, healing, HoTs, absorbs, mana gains, percentage self-heals, and usable damage/healing items (grenades, bombs, dynamite, sapper charges, potions, bandages, damage trinkets, and `/use` macros) directly on Blizzard, ElvUI, EllesmereUI, DaylightUI, Bartender4, AutoBar, and WoW: Forever native gamepad action bars — alongside tooltip breakdowns. Button modes include total, direct, per second, and **per cost** (damage, healing or absorb per point of mana, rage, focus or energy; higher is better), and spell tooltips can show an **efficiency** line (per cost) to compare spells.

![Damage Prediction](https://i.imgur.com/ySumj4S.png) ![Healing Prediction](https://i.imgur.com/xvGpoTg.png)

## Trigger Glow (`TriggerGlow`)

Lights up action bar buttons (Blizzard proc glow or pulsing border) at the right moment to execute a weakened target, heal an injured ally, react to a dodge/parry/block/kill, dispel/cure an effect, or land a lethal blow.

![Trigger Glow on Action Bar](https://media.forgecdn.net/attachments/description/1724766/description_2a7c1a10-dd3a-422b-8fb8-87f663dd8ead.png)

### Supported spells with their own rule

| Spell | Class | Type | Lit when |
| --- | --- | --- | --- |
| Execute | Warrior | Target health | Target at 20% health or less (adjustable) |
| Hammer of Wrath | Paladin | Target health | Target at 20% health or less (adjustable) |
| Divine Grace | Priest | Target health | Friendly target (not yourself) below 50% health (adjustable) |
| Overpower | Warrior | Reactive | After the target dodges |
| Revenge | Warrior | Reactive | After you block, dodge or parry |
| Victory Rush | Warrior | Reactive | Within 20 seconds after you kill an enemy that gives experience or honor |
| Mongoose Bite | Hunter | Reactive | After you dodge |
| Counterattack | Hunter | Reactive | After you parry |
| Dispel Magic | Priest | Dispel & cure | Friendly target has a Magic debuff, or enemy target has a Magic buff |
| Purge | Shaman | Dispel & cure | Enemy target has a Magic buff |
| Cure Disease / Abolish Disease | Priest / Shaman | Dispel & cure | Friendly target has a disease |
| Purify | Paladin | Dispel & cure | Friendly target has a disease or poison |
| Cleanse | Paladin | Dispel & cure | Friendly target has a disease, poison, or Magic debuff |
| Cure Poison / Abolish Poison | Druid / Shaman | Dispel & cure | Friendly target is poisoned |
| Remove Curse | Mage / Druid | Dispel & cure | Friendly target has a curse |

### Lethal damage: 65 spells

Lit while the spell's estimated damage is at least the target's current health. Uses the same damage estimate as the kill icon (*Cast prediction* must be on). All ranks of a spell share one switch.

| Class | Spells | Count |
| --- | --- | --- |
| Warrior | Execute, Hamstring, Intercept, Mocking Blow, Pummel, Shield Bash, Shield Slam, Thunder Clap | 8 |
| Paladin | Exorcism, Hammer of Wrath, Holy Shock, Holy Wrath | 4 |
| Hunter | Arcane Shot, Explosive Trap, Wing Clip | 3 |
| Rogue | Gouge, Kick | 2 |
| Priest | Chastise, Holy Fire, Holy Nova, Mind Blast, Mind Spike, Shadow Word: Death, Smite | 7 |
| Shaman | Chain Lightning, Earth Shock, Fire Nova, Flame Shock, Frost Shock, Lava Burst, Lightning Bolt | 7 |
| Mage | Arcane Barrage, Arcane Blast, Arcane Explosion, Arcane Surge, Arcane Wrath, Balefire Bolt, Blast Wave, Fire Blast, Fireball, Flamestrike, Frostfire Bolt, Ice Lance, Living Bomb, Pyroblast, Scorch, Spellfrost Bolt | 16 |
| Warlock | Chaos Bolt, Conflagrate, Death Coil, Immolate, Incinerate, Inferno, Searing Pain, Shadow Bolt, Shadowburn, Shadowflame, Soul Fire | 11 |
| Druid | Moonfire, Rake, Starfire, Starsurge, Sunfire, Swipe, Wrath | 7 |

Weapon attacks (Heroic Strike, Sinister Strike), finishers and spells whose tooltip the estimate cannot read have no damage estimate, so they are not listed. Priced spells the list does not know appear under *"Other spells found on your bars"* in the settings.

***

![Stats and Upgrade Tooltips](docs/images/sec-stats.png)

## Stats Comparison & Upgrade Arrows (`StatsInfo`)

*   **Detailed Tooltip Comparison:** Stat deltas against equipped gear, derived character gains (crit, hit, AP, spell power, etc.), ForeverSim-based spec ratings (**All**, **Automatic** by talent tree, or **Manual** role filters), item effects/procs, set bonuses, consumables (elixirs, flasks, food, potions, scrolls), hit/expertise caps, and optional Tank uncrittable/avoidance lines.
*   **Upgrade Badges Everywhere:** Green upgrade and red downgrade arrows across **bags & banks** (Blizzard, Baganator, Syndicator, EllesmereUI, PadBag/PadBank — with beneficiary spec icons), **loot / need-greed rolls / merchants**, and **quest rewards** (double arrow on the strongest upgrade, or a coin on the highest vendor sell choice when nothing upgrades).

![Stats Comparison](https://i.imgur.com/wXVwDG6.png) ![Another Look on Item](https://i.imgur.com/RIdkm9d.png)

***

![Class Tools and Art Styles](docs/images/sec-tools.png)

## Art Style Switcher & Global Presets (`Stylized 2D` / `Pixel Art` / `Classic`)

Switch live anytime between **Stylized 2D**, **16-bit Pixel Art** (with crisp whole-pixel snapping and integer pop animations), and **Classic** visuals for kill icons, Soul Shards, combo orbs, range medallions, upgrade arrows, and Hunter melee swords right in `/upt` → **Profiles** or via `/upt art 2d | pixel | classic`, and switch overall visual intensity with `/upt preset` (**Minimal**, **Classic**, or **Juicy**).

![Art Style Showcase](docs/images/art-styles-showcase.png)

## Class-Specific Tools

*   **Resource Tracker (`ResourceDing`):** Visual trackers and customizable sounds for Rogue & Druid Combo Points, Warlock Soul Shards (Stylized 2D crystals, 16-bit Pixel Art gems, or Classic diamonds), plus Retail Holy Power, Chi, Arcane Charges, and Essence.
*   **Aggro Warning (`Aggro`, off by default):** A thin frame around enemy nameplates while you are in a group: yellow when you are about to pull a mob, red while it is on you. Tanks read it the other way round (red: you lost it). Optional warning sign and sound.
*   **Range Indicator (`Range`):** In-range checkmark and out-of-range cross on nameplates/target frames, with optional action bar icon desaturation while out of range.
*   **Hunter Range Finder (`HunterRangeFinder`):** Dedicated 7-segment Hunter distance ladder covering melee range, dead zone warnings, and ranged distance bands.

![Warlock Shards](https://i.imgur.com/tVzNFEL.png)

![Hunter Range Indicator](https://media.forgecdn.net/attachments/description/1724766/description_66bb7942-9113-4454-9ea9-10cdc87c8104.png) ![Range Indicator](https://i.imgur.com/AGTwBqF.gif) ![Range in Game](https://i.imgur.com/gON8KAq.gif)

***

![Compatibility, Profiles and API](docs/images/sec-compat.png)

![Gamepad and UI Compatibility](docs/images/gamepad-compat-banner.png)

*   **Extensive UI Support:** Built-in integrations for *ElvUI, DaylightUI, HydraUI, EllesmereUI, Platynator, Plater, KuiNameplates, NeatPlates/TidyPlates, Threat Plates, X-Perl, Shadowed Unit Frames (SUF), Cell, Bartender4, AutoBar, Baganator, Syndicator, PadBag/PadBank*, and *IceHUD* (DoT, cast, HoT, and incoming-heal overlays plus kill icons on IceHUD's vertical health bars, configured under `/upt icehud`), plus automatic **Smooth Animated Bars** cooperation (steps aside automatically where SAB already draws DoTs, heals, shields, Weakened Soul, or mana cost) and an interactive frame picker (`/upt frame` / `/upt pick`) for custom unit frames and nameplates.
*   **Taint-Free Gamepad Support:** Fully tested and designed for gamepad players (the author plays primarily on a gamepad!).
*   **High-FPS & Low-Overhead Runtime:** 60 Hz animation capping with a global emitter budget, idle-sleeping drivers, cached layout/aura lookups, and a built-in opt-in profiler (`/upt perf`).
*   **Character & Named Profiles (`/upt profile`):** Use the shared *Default* profile, per-character profiles, or named profiles while keeping learned combat data and language intact.
*   **Multi-Language Support:** Interface available in English, German (`deDE`), and Russian (`ruRU`), with spell/DoT tooltip parsing across 8 client languages (`enUS`, `deDE`, `ruRU`, `frFR`, `esES`, `ptBR`, `zhCN`, `koKR`).
*   **Public Developer API ([API.md](API.md)):** Exposes `UsefulPlatesAndTooltips_API` (`DoT`, `CastPrediction`, `HealPrediction`, `SpellDamageInfo`, and `Frames` sources) so unit frame and nameplate addons can integrate seamlessly.

### Quick Slash Commands

*   `/upt` (or `/usefulplates`) — Toggle the settings window
*   `/upt art 2d | pixel | classic` — Switch icon & HUD art style live
*   `/upt preset` — Switch global style preset (`minimal`, `classic`, `juicy`); `/upt preset undo` brings your previous settings back
*   `/upt profile` — Open Profiles or switch profiles (`list`, `char`, `default`, `use <name>`)
*   `/upt frame` / `/upt pick` — Inspect or interactively pick custom unit/plate frames
*   `/upt cast` · `/upt dot` · `/upt heals` · `/upt glow` · `/upt stats` · `/upt hunter` · `/upt icehud` — Jump directly to module tabs
*   `/upt perf` — Toggle the built-in opt-in CPU/memory profiler (`slow`, `reset`, `off`)
*   `/upt api` — Print public API versions and listener counts

***

## Video Showcase

[![DoesItDiePlus Video Showcase](https://img.youtube.com/vi/FxEzVlXWftI/hqdefault.jpg)](https://www.youtube.com/watch?v=FxEzVlXWftI&t=1276s)

***

## 📜 License

This project is licensed under **GPL-3.0-or-later**. See the [LICENSE](LICENSE) file for full details.

### Third-Party Credits

Certain modules use code from other fantastic projects and retain their original MIT notices:

*   **DoTInfo:** Based on [Does It Die](https://www.curseforge.com/wow/addons/does-it-die) by Joe Greive, featuring my custom updates and fixes (some ported back to the main project). _See `Modules/DoTInfo/LICENSE-DoesItDie.txt`._
*   **ShieldsInfo:** Adapted from [Shield Aura Forever](https://github.com/JasonEcks/ShieldAuraForever) by JasonEcks and contributors. _See `Modules/ShieldsInfo/LICENSE-ShieldAuraForever.txt`._
*   **SpellDamageInfo:** Options window adapted from _Does It Die_ by Joe Greive. _See `Modules/SpellDamageInfo/LICENSE-SpellDamageInfo.txt`._
*   **StatsInfo:** Stat weights derived from [ForeverSim](https://github.com/laurencestokes/foreversim) (MIT), built on [WoWSims](https://github.com/wowsims/forever) and Elliot Wood's Forever sim. _See `Modules/StatsInfo/LICENSE-ForeverSim.txt`._
*   **BarFX & Animations:** Visual FX patterns, critically damped spring, and wave front adapted from, and the liquid bars (`Core/Liquid`, `Core/Textures/Liquid`) ported from [Smooth Animated Bars](https://www.curseforge.com/wow/addons/smooth-animated-bars) and _Smooth Experience Bar_ by Jordan (MIT). _See `Core/LICENSE-SmoothAnimatedBars.txt`._
*   **Resource Tracker & Range Indicator:** Integrated from my legacy addons.
