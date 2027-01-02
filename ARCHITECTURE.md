# Architecture — UsefulPlatesAndTooltips (DoesItDiePlus)

A flat, zero-framework WoW addon made of independent modules loaded in TOC order. Each module can be disabled in `/upt` (takes effect on `/reload`).

## 1. Design Principles (DRY & KISS)

- **Flat modules, no OOP framework:** Every file starts with `local _, BIT = ...` and joins its module namespace via `local ns = BIT.Module("ModuleName")`.
- **Single source of truth for primitives (`Core/Init.lua`):** Secret-value guards (`BIT.IsSecret`), safe API calls (`BIT.SafeCall`, `BIT.SafeMethod`), combat checks (`BIT.InCombat`), `BIT.DeepCopy`, `BIT.Clamp`, `BIT.Trim`, and `BIT.PORTED_STORES` live once in `Core/Init.lua` instead of being reimplemented per file.
- **Lua 5.1 200-local rule:** WoW's Lua 5.1 compiler rejects any file with >200 top-level `local` variables. Keep files well below 170 top-level locals by splitting cohesive responsibilities (runtime vs `Options.lua`, `Tooltip.lua`, `ActionButtons.lua`, `Commands.lua`) and grouping tuning constants into a `local CFG = { ... }` table.
- **Taint & secret-value safety:** Never perform arithmetic, comparisons, or table indexing on potentially secret values without `BIT.IsSecret(v)` first. Never call protected functions (like `ReloadUI` or secure frame manipulation) during combat.

## 2. Two Client Builds (TOCs)

| TOC | Client | Modules |
|---|---|---|
| `UsefulPlatesAndTooltips.toc` | WoW: Forever (`16001`) | All 12 modules (`Aggro`, `IceHUD`, `SpellDamageInfo`, `CastPrediction`, `DoTInfo`, `StatsInfo`, `ResourceDing`, `Range`, `ShieldsInfo`, `HealPrediction`, `HunterRangeFinder`, `TriggerGlow`) |
| `UsefulPlatesAndTooltips_Mainline.toc` | WoW: Retail (`120100+`) | 10 Retail-compatible modules (`Aggro`, `IceHUD`, `SpellDamageInfo`, `CastPrediction`, `DoTInfo` + `Retail.lua`, `ResourceDing`, `Range`, `ShieldsInfo`, `HealPrediction`, `TriggerGlow`) |

Any new file added to `Core/` or to a Retail-shared module **must** be added in matching load order to **both** TOCs.

## 3. `Core/` Load Order & Responsibilities

1. **`Core/Init.lua`** — Module registry (`BIT.Module`, `BIT.ShouldRun`, `BIT.RegisterWaker`), SavedVariables & character/named profiles (`BIT.DB`, `BIT.GlobalDB`, `BIT.PortedDB`, `BIT.Profiles`), chat helpers (`BIT.Say`, `BIT.SayModule`), and shared primitives (`BIT.IsSecret`, `BIT.SafeCall`, `BIT.SafeMethod`, `BIT.InCombat`, `BIT.Clamp`, `BIT.Trim`, `BIT.DeepCopy`, `BIT.PORTED_STORES`).
2. **`Core/Trace.lua`**, **`Core/Perf.lua`**, **`Core/Meter.lua`** — Error/blocked-action capture, optional per-module CPU profiling, and combat-meter tick learning shared bridge.
3. **`Core/Locale.lua`** + **`Locales/{deDE,ruRU}/*.lua`** — `BIT.L(key)` translation table (keys are the English strings in code).
4. **`Core/TalentModsData.lua`**, **`Core/TalentMods.lua`** — Forever talent modifier tables (Forever TOC only).
5. **`Core/PlateLayout.lua`** + **`Core/Integrations/{ElvUI,HydraUI,DaylightUI}.lua`** — Nameplate & unit-frame health-bar discovery, bar insets, and third-party UI addon adapters.
6. **`Core/Orbs.lua`**, **`Core/Appearance.lua`**, **`Core/Gamepad.lua`** — Shared orb renderer, unified appearance/theme/art-style engine (`BIT.Style`, `BIT.Art`), and taint-free gamepad navigation (`BIT.GamePadUI`).
7. **`Core/UI.lua`** — Reusable plain-frame UI widgets & layout helpers (`BIT.UI.*`: buttons, checks, scroll columns, confirm dialog, `PlaceSection`, `PlaceNote`).
8. **`Core/Settings.lua`** — The `/upt` settings hub window, tab switching, module enable/reset, profile/language/art dropdowns.
9. **`Core/API.lua`** — Public addon API surface (`UsefulPlatesAndTooltips_API`).
10. **`Core/Looks.lua`**, **`Core/LookRows.lua`**, **`Core/Frames.lua`**, **`Core/Preview.lua`** — Shared look presets/palettes, standardized settings rows (`BIT.Looks.Rows.*`), custom frame picker (`/upt frame`, `/upt pick`), and shared preview bar helpers.
11. **`Core/ProfilesPage.lua`**, **`Core/FramesPage.lua`**, **`Core/Debug.lua`** — Tool tabs loaded last so they appear at the end of `/upt`.

## 4. Standard Module Layout (`Modules/<Name>/`)

Every module separates runtime logic from its `/upt` settings UI:

- **Runtime entry:** `Core.lua` (or `<ModuleName>.lua` for single-runtime modules: `StatsInfo.lua`, `Range.lua`, `ShieldsInfo.lua`, `HunterRangeFinder.lua`). Handles events, state, `BIT.ShouldRun`, `BIT.RegisterWaker`, and exposes an internal bridge table (`ns._core` / `M._core`) for sibling files.
- **Settings UI & preview:** `Options.lua` across all 10 modules. Registers the `/upt` tab via `BIT.RegisterTab(...)` using `BIT.UI.*` (including `BIT.UI.SubTabs`) and `BIT.Looks.Rows.*`.
- **Cohesive sub-files (only when a module grows large):**
  - `SpellDamageInfo`: `Parser*.lua`, `Estimate.lua`, `History.lua`, `Core.lua`, `ActionButtons.lua`, `Tooltip.lua`, `API.lua`, `Options.lua`
  - `CastPrediction`: `Auras.lua`, `Talents.lua`, `Core.lua`, `ManaCost.lua`, `Options.lua`, `Commands.lua`, `API.lua`
  - `DoTInfo`: `Locale*.lua`, `Core.lua`, `Modifiers.lua`, `KillCheck.lua`, `SwingIcon.lua`, `MeterLearning.lua`, `ProcDots.lua`, `DeathMark.lua`, `RogueEffects.lua`, `NativeAuraIDs.lua`, `RogueAuras.lua`, `Nameplates.lua`, `Focus.lua`, `Party.lua`, `Execute.lua`, `ParseCheck.lua`, `TickViewer.lua`, `Options.lua`, `API.lua`
  - `StatsInfo`: `Weights.lua`, `EffectData.lua`, `Effects.lua`, `StatsInfo.lua`, `Enchants.lua`, `Options.lua`, `BagMarkers.lua`, `WorldMarkers.lua`, `QuestMarkers.lua`
  - `HealPrediction`: `Core.lua`, `Hots.lua`, `Options.lua`, `API.lua`
  - `Aggro` (off until ticked, `BIT.offByDefault`), `Range`, `ShieldsInfo`, `HunterRangeFinder`: `<ModuleName>.lua` + `Options.lua`
  - `TriggerGlow`: `Data.lua`, `Spells.lua`, `Core.lua`, `Options.lua`

## 5. SavedVariables & Profiles

- `UsefulPlatesAndTooltipsDB` is the root store (`BIT.GlobalDB()`). Account-wide keys (`language`, `window`, `perf`, `probes`) live at the root; active profile settings (`modules`, `appearance`, `frames`, `artStyle`) are returned by `BIT.DB()`.
- The three legacy ported stores (`UsefulPlatesAndTooltips_SpellDamageInfoDB`, `UsefulPlatesAndTooltips_DoTInfoDB`, `UsefulPlatesAndTooltips_ResourceDingDB`) are declared once in `BIT.PORTED_STORES` and accessed through `BIT.PortedDB(name)`.

## 6. Verification Checklist

Before committing structural changes:
1. Compile every `.lua` file in real **Lua 5.1** (`loadstring`) and confirm top-level local headroom (<170/200).
2. Boot-test both `UsefulPlatesAndTooltips.toc` and `UsefulPlatesAndTooltips_Mainline.toc` in Lua 5.1 (`ADDON_LOADED` → `PLAYER_LOGIN` → `PLAYER_ENTERING_WORLD`).
3. Run existing regression checks in `tools/check_*.lua`.
4. Verify `python tools/build_zip.py` and `python tools/build_zip.py --retail` package every TOC member cleanly.
